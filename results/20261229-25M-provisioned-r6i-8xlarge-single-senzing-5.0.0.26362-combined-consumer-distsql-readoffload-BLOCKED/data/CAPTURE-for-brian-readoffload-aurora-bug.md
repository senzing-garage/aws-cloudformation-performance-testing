# Read-offload on Aurora crash-loops the combined consumer (build 5.0.0.26362)

**For:** Brian (engine)  **From:** Ron (perf)  **Date:** 2026-12-29
**Stack:** `perf-25m-v5-dsql-ro` (us-east-2)  **Build:** 5.0.0.26362 (the PR #3220 build)
**Status:** BLOCKED — read-offload is non-functional on Aurora; run aborted before any real load.

---

## TL;DR

Turning on distsql read-offload (`EnableReadOnlyConnection=true` → two-host CONNECTION with
`?preferReadReplica=true`) makes **every** combined-consumer task crash after ~39 records with a
fatal `SENZ1001`. The engine's replica-lag / standby-verdict probe issues the **pre-PostgreSQL-10**
function `pg_last_xlog_receive_location()`, which Aurora rejects (`0A000`, "currently not supported
for Aurora"). ECS restarts the task; it dies again → crash loop. The input queue never drained
(25,000,000 → 24,999,444). Monday's **writer-only** run on the same build was pristine — this code
path only runs with read-offload enabled.

This is the same class of Aurora-unsupported-function issue as `pg_stat_get_wal()` (which the perf
harness already guards around).

---

## Environment / topology

- 25M record load, combined consumer+redoer (`sz_queue_combined_consumer`), distsql store port.
- Single Aurora PostgreSQL **provisioned** cluster, 2 instances, both `db.r6i.8xlarge`,
  **both in us-east-2a** (writer + reader co-located — deliberately same-AZ to avoid the documented
  Aurora cross-AZ synchronous-commit penalty).
  - writer: `...-rdsdbinstancecore1-fxkkony1oefj`
  - reader: `...-rdsdbinstancecore2-i8wpobks8tmw` (IsClusterWriter=false, status `available`)
- Advisory entity locks, redo 20%, 20 threads/proc. Identical to the Monday writer-only run except
  the reader + read-offload.

## Engine configuration (SENZING_ENGINE_CONFIGURATION_JSON, redacted)

Built by the stack's config Lambda. Read-offload = the **distsql-native two-host** form:

```json
"SQL": {
  "CONNECTION": "distsql+postgresql://senzing:<REDACTED>@<writer>:5432,<reader>:5432/G2?preferReadReplica=true"
}
```

(Writer-only run omits the reader host and the `?preferReadReplica=true` query — single host.)
Per the CFT's design note: `>1 host ⇒ preferReadReplica defaults ON, STORE.READ_REPLICAS defaults Y`;
this is the distsql-native read-offload path, **not** the v4 `READ_ONLY_CONNECTION` key.

## Symptom (crash-loop metrics)

- 16 consumer tasks started and died in ~8 minutes (see attached logs).
- Each task: logs init, emits ONE "Engine stats" line, processes ~39 adds, then faults on the
  lag probe and shuts down. Container exit code **255** ("EssentialContainerExited").
- Input queue effectively untouched: 25,000,000 → 24,999,444.
- Writer **and** reader CPU ~0.55% (idle) throughout — no real work ever happened.
- Engine-stats read-offload counters never advance: `replicaReadsServed=0`,
  `replicaReadsLagGated=0`, `writePool.readers.open=0`, `writePool.readers.standbyVerdict="unknown"`.

## Root cause (verbatim from the crashed-task logs)

```
ERR: PQresultStatus returned [(7:0:ERROR:  Function pg_last_xlog_receive_location() is currently
not supported for Aurora; ;0A000)] executing:
SELECT CASE WHEN NOT pg_is_in_recovery() THEN 0
  WHEN pg_last_wal_receive_lsn() IS NOT NULL
       AND pg_last_wal_receive_lsn() = pg_last_wal_replay_lsn() THEN 0
  WHEN EXISTS (SELECT 1 FROM pg_stat_activity
       WHERE backend_type = 'startup' AND wait_event = 'RecoveryWalStream') THEN 0
  ELSE COALESCE(CAST(EXTRACT(EPOCH FROM
       (clock_timestamp() - pg_last_xact_replay_timestamp())) * 1000 AS BIGINT), -1) END

ERR: SzEngine_addRecord failed (SzException): ERROR:  Function pg_last_xlog_receive_location()
is currently not supported for Aurora; ;0A000
ERROR fatal engine error on TEST : 212442489 -> Database error: session [sz_sqs_combined_consumer]:
SENZ1001|Critical Database Error '(7:ERROR:  Function pg_last_xlog_receive_location() is currently
not supported for Aurora; ;0A000)' (code: 1001)
Shutting down due to error ... Senzing environment destroyed; exiting cleanly
```

`pg_last_xlog_receive_location()` was renamed `pg_last_wal_receive_lsn()` in PostgreSQL 10; Aurora
keeps the legacy name on its unsupported-function blocklist.

### One thing worth your eye

The **displayed** SELECT uses only modern, Aurora-supported names (`pg_last_wal_receive_lsn`,
`pg_last_wal_replay_lsn`, `pg_last_xact_replay_timestamp`), yet the **error** names the legacy
`pg_last_xlog_receive_location()`. So either Aurora is resolving one of the modern calls back to the
legacy symbol internally on this path, or the engine issues a **separate** legacy probe that isn't the
logged statement. Either way the fault is deterministic and fires on the first `addRecord`.

## Fix direction (your call)

- Use PG10+ WAL function names in the replica-lag / standby-verdict probe, **or** version-guard the
  legacy call behind a `server_version_num` check, **or** expose a config to skip lag-gating when the
  caller accepts stale reads. (Mirror of the existing `pg_stat_get_wal()` Aurora handling.)

## Two scoping questions before a re-run is worth it

1. **Is the distsql `preferReadReplica` two-host form the intended read-offload mechanism?** Senzing's
   published guidance documents a *different* path — `READ_ONLY_CONNECTION` on the LIB_FEAT datastore +
   `target_session_attrs=prefer-standby` on the URI (or `READONLY:Y` for a query-only engine). Want to
   confirm we're exercising the right knob for G8/distsql.
2. **Does read-offload help a load at all?** Senzing's own `postgresql-performance-v4` guidance says a
   replica can't speed a load: the write path stays on the primary, most load reads are write-driven
   (index-leaf-before-insert, unique checks, `RES_FEAT_STAT` read-then-update), and the engine needs
   read-your-writes for feature dedup/stats, so a lagging replica returns stale answers. If the distsql
   "offload consulted reads" path genuinely changes that, great — but it's worth stating the expected
   win (load throughput vs. query/search fan-out) before we spend another 25M run on it.

## Attached logs

`consumer-logs-readoffload-crash.txt.gz` — all 16 crashed consumer streams, full run window
(~15:50–15:58Z 2026-12-29), DB password + connection creds scrubbed. Format: `timestamp  stream  message`.

Useful filters:
```
gzip -dc consumer-logs-readoffload-crash.txt.gz | grep pg_last_xlog_receive_location   # 64 hits
gzip -dc consumer-logs-readoffload-crash.txt.gz | grep SENZ1001                        # 32 hits
gzip -dc consumer-logs-readoffload-crash.txt.gz | grep '"Engine stats"'                # 16 (one per task, read-offload counters all 0)
```

## Reproduce

Deploy the distsql combined CFT with `EnableReadOnlyConnection=true` against Aurora PostgreSQL, load
the queue, seed one consumer. It crashes on the first batch. (Writer-only — `EnableReadOnlyConnection=false`
— is clean, cf. the 2026-12-28 run.)
