# Aurora lag-probe diagnostics — findings (GDEV-5432)

Captured 2026-12-29 on throwaway stack `perf-dsql-ro-diag`. **Aurora PostgreSQL 17.5** (`aurora_version` 17.5.7),
single cluster, writer (core1) + one reader (core2), both same-AZ. Queries run as DB user `senzing` on each
instance endpoint. Raw output: `aurora-diag-results.txt`.

## Headline: Brian's hypothesis is confirmed — renaming the functions won't fix it

Calling the **modern** names still errors with the **legacy** names:

| Called (modern)                   | Aurora error names (legacy)                              | Supported? |
|-----------------------------------|----------------------------------------------------------|------------|
| `pg_last_wal_receive_lsn()`       | `pg_last_xlog_receive_location() ... not supported`      | ❌ no |
| `pg_last_wal_replay_lsn()`        | `pg_last_xlog_replay_location() ... not supported`       | ❌ no |
| `pg_last_xact_replay_timestamp()` | `pg_last_xact_replay_timestamp() ... not supported`      | ❌ no |

Aurora aliases the renamed functions back to their pre-PG10 names and reports the old name in the error, so
the engine issuing modern names changes nothing — **all three replication-inspection functions the lag query
depends on are simply unsupported on Aurora**, by either name. Identical on writer and reader.

## What DOES work on Aurora (the fix's path)

- **`aurora_replica_status()`** works from both endpoints and returns real lag data:
  `replica_lag_in_msec` = **16** for the reader, plus `durable_lsn` / `highest_lsn_rcvd` / `current_read_lsn` /
  `cur_replay_latency_in_usec` per member. This is the Aurora-native lag source to gate read-offload on
  (matches "on Aurora we'll use Aurora's own lag figures"). It needs the `distsql+aurorapostgresql://` scheme
  so the engine knows to use it.
- **`pg_is_in_recovery()`** works: `f` on the writer, `t` on the reader — fine for "am I a standby" detection.
- `aurora_db_instance_identifier()`, `version()`, `aurora_version()`, `inet_server_addr()` all work.

## Supplementary (not part of the lag query, but noted)

- `pg_current_wal_insert_lsn()` on the **writer** → `ERROR: wal_level must be set to 'logical'` — this Aurora
  writer runs `wal_level < logical` (consistent with the `writeforward` preload lib seen in the cluster). On the
  **reader** it's blocked by `recovery is in progress`. So standard WAL-control functions aren't an option here
  either; `aurora_replica_status()` is the clean path.

## Net

The lag probe can't use any standard PostgreSQL replication function on Aurora — confirmed empirically, by both
names. `aurora_replica_status().replica_lag_in_msec` is the working substitute (16ms observed, same-AZ). And per
the agreed fix, a failed/unsupported lag check should fall back to the writer rather than kill the load.
