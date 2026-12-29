# Follow-up visibility diagnostics — findings (GDEV-5432, round 2)

Captured 2026-12-29 on `perf-dsql-ro-diag` (Aurora PostgreSQL 17.5), idle DB, as DB user `senzing`.
Each statement autocommit (no BEGIN). Raw: `aurora-diag2-results.txt`.

## Check 1 — the new lag query works on Aurora
`CASE WHEN session_id='MASTER_SESSION_ID' THEN 0 ELSE replica_lag_in_msec ... FROM aurora_replica_status()
WHERE server_id = aurora_db_instance_identifier()` returns **0 on the writer, 5 (ms) on the reader**.
Clean, no errors, both endpoints — the Aurora-native lag check is viable.

## Checks 2 & 3 — writer→reader transaction visibility
Snapshot format is `xmin:xmax:xip_list`; here `xmin==xmax`, empty xip → nothing in flight, every xid
below xmax is committed/visible.

- **At rest (check 2):** writer and reader snapshots are identical (`12837:12837:`).
- **After a writer txn (check 3):** the reader's snapshot immediately sits **ahead of** the id the
  writer just assigned, so the reader can already see that commit:

  | round | writer `pg_current_xact_id()` | reader snap (now) | reader snap (+1s) |
  |-------|-------------------------------|-------------------|-------------------|
  | 1     | 12837                         | 12838:12838:      | 12839:12839:      |
  | 2     | 12839                         | 12840:12840:      | 12842:12842:      |
  | 3     | 12842                         | 12843:12843:      | 12846:12846:      |

### What this says
1. **Single, shared transaction-id space across the cluster.** The writer's next `xact_id` continues
   from where the reader's snapshot left off (round 2's writer id 12839 == round 1's reader +1s xmax).
   Consistent with Aurora shared storage — not independent per-instance counters.
2. **The reader observes the writer's commits essentially immediately** (reader xmax > the just-assigned
   writer xid every round; `replica_lag_in_msec`=5). So a read-your-writes gate based on comparing the
   writer's xid to the reader's snapshot is feasible.
3. **The xid counter advances on its own** even though we issued one explicit writer txn per round
   (e.g. reader 12840→12842 and 12843→12846 across ~1s). Light background/system transactions are
   consuming xids cluster-wide. Implication for the engine: a "has the reader seen xid N" check must
   test N against the reader snapshot's **xmax / xip_list visibility**, not equality with the counter.

## Scope note
This is the controlled, idle, single-transaction probe Brian specified ("uses up one transaction id
each time, changes no data"). If he later wants the same visibility behavior under real write load
(reader keeping up while the writer commits thousands/sec), that's a separate run — seed a consumer or
a write loop — but it was not part of this request.
