# GDEV-5432 read-offload — RUN 1 capture for Brian (build 5.0.0.26364)

**Run:** 25M, single Aurora PG cluster `db.r6i.8xlarge` (1 writer + **2 steady readers**), advisory lock on, combined driver,
distsql store, `EnableReadOnlyConnection=true` / `ReadOnlyConnections=8`. Stack `perf-dsql-ro1`, us-east-2. 2026-12-30.
This is **run 1** of your two-run plan (plain load, two steady readers). Run 2 (add/remove reader + failover) is separate.

**Connection string the engine actually got** (from the engine-config secret, pw masked):
`distsql+aurorapostgresql://senzing:****@perf-dsql-ro1-…cluster-cpxzlu10bixk…:5432/G2?preferReadReplica=true`
— cluster endpoint alone, scheme switched on. Topology at engine start: 1 writer (Core2) + 2 readers (Core1, Core3), both `available`.

## The fields you asked for
- **`replicaReadsServed` (run total): 145,528,000.** Counter is a **per-interval delta** in engine-stats, so this is the sum over all
  6,013 stats intervals across all 112 consumer tasks (per-task max would undercount massively).
- **`replicaReadsLagGated` (run total): 9,500** (~0.0065% of served) — reads where the lag check gated → fell back to the writer.
- **`writePool.readers.standbyVerdict`: `"standby"`** on 5,901 stats lines; `"unknown"` on 112 — exactly one per task's **first**
  emission (startup transient before the first lag check completes), then `"standby"` for the rest of that task's life.
- **`"standby"` / `"lag check"` log lines of concern: none.** 0 literal `lag check` lines; 0 `standby` *messages* (the only hits are the
  `standbyVerdict` stats field). Read-offload logged clean — no warnings, no fallbacks-as-errors.
- **No crashes:** `SENZ1001` 0, CRITICAL/FATAL 0. (The 26362 attempt crash-looped every task on `pg_last_xlog_receive_location()`; gone.)

## Integrity
- `validate-distsql.sql` q1 (unresolved/unhomed) **0 rows**, q2 (dangling membership) **0 rows**.
- `dsrc_record` 25,000,000 · `obs` 24,999,937 · `entity` 21,124,363 · `relate` 11,875,693 · `sys_eval_queue` 0 (redo fully drained) · DLQ 0.
- `entity` with `ENT_STATE<>0` at capture (redo drained): **22**. (Writer-only 26362 run was 5.) Tiny vs 21.1M, nothing abandoned, but
  flagging since ENT_STATE is in the changed path — happy to pull the 22 if useful.

## I/O shift (the clean, attributable result — reads moved off the writer)
CloudWatch ReadIOPS/WriteIOPS Σ-per-minute over the load window (17:09–19:26Z):
| instance | read IOPS Σ/min | write IOPS Σ/min |
|---|---|---|
| writer (Core2) | **496,888** (writer-only run was 2,324,620 → **−79%**) | 64,812,088 (writer-only 66,650,733 — ~unchanged) |
| reader Core1 | 127,788 | 0 |
| reader Core3 | 130,520 | 0 |
| **readers total** | **258,308** (balanced ~50/50) | 0 |

So the readers took real read load, evenly split, zero writes; the writer's read IOPS dropped ~79% with no write-side regression.

## lagcheck non-master role pre-check (your extra ask, bundled into run 1)
Plain `lagcheck` LOGIN role, no special grants, ran
`SELECT CASE WHEN session_id='MASTER_SESSION_ID' THEN 0 ELSE COALESCE(CAST(replica_lag_in_msec AS BIGINT),-1) END FROM aurora_replica_status() WHERE server_id=aurora_db_instance_identifier();`
- **WRITER endpoint → `0`** (it is the master session)
- **READER endpoint → `129`** (ms lag, returned fine)
No permission error on either. A non-privileged role can read `aurora_replica_status()`. Role created/dropped clean.

## Throughput (context, not a controlled result)
Peak 4,015/s, avg 3,060/s, erpm 183,576, load 2h16m — faster than the writer-only 26362 run (2,441/s, 2h50m). **But two variables
changed** (engine build 26362→26364 *and* read-offload off→on), so I'm not attributing the speedup to read-offload. Transaction churn rose:
deadlocks 11→42, `xact_rollback` 15,733→83,219 — **zero data loss** (all retried; integrity clean), plausibly replica-read retries and/or
the build; flagging it.

## Artifacts (in this run dir)
`data/final-capture.txt`, `data/final-deltas.txt`, match-key dists, `data/pg_stat_io.csv`, `data/pg_stat_statements.csv`,
`data/consumer-logs-26364.txt.gz` (full consumer logs, all 112 streams, credentials scrubbed), writer CloudWatch panels in `images/`.
