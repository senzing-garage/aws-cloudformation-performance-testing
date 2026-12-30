# Writer-node load analysis — 25M distsql read-offload run 1 (5.0.0.26364)

Window: 2026-12-30 17:09–19:48Z (load + redo tail). Writer = Core2
(`db-Q4X5XXKQKZEM46HFSECB5UPDAQ`). Sources: Performance Insights (`db.load.avg`) +
`pg_stat_statements` (`data/pg_stat_statements.csv`). Reproduce the PI slice with
`scripts/aurora-pg/top-sql-by-cpu.sh`.

## Headline
**The writer is NOT CPU-bound — it's write-contention bound.** Of ~915 avg active
sessions, CPU is only **56** (6%). The load is dominated by lock/latch contention
from the insert firehose. "Reduce CPU" is better framed as **reduce write
contention + buffer churn**.

## Where the writer actually spends time — PI wait events (avg active sessions)
```
 317.47  LWLock:BufferContent          <- concurrent writers hitting the same hot heap/index pages
 188.92  Lock:Extend                   <- relation-extension serialization (many backends INSERTing same tables)
 104.16  IO:DataFileRead
  58.09  IO:AuroraStorageLogAllocate
  56.43  CPU
  48.18  LWLock:BufferMapping
  41.00  LWLock:LockManager            <- lots of locks taken (advisory + row)
  40.25  IPC:ProcarrayGroupUpdate      <- commit / group-commit
   7.71  Lock:Tuple
```
Wait-type rollup: LWLock 409 / Lock 199 / IO 162 / CPU 56 / IPC 41.

## Top SQL by TOTAL DB load (PI, all wait types) — AAS
```
 64.22  INSERT INTO ENTITY(...)
 47.21  INSERT INTO OBS(...)
 46.87  COMMIT; SELECT pg_advisory_unlock_all()
 36.30  INSERT INTO LIB_FEAT AS T(...)
 30.28  UPDATE ENTITY SET ENT_VERSION=..., ENT_STATE=(ENT_STATE & ..) | .. WHERE RES_ENT_ID=..
 23.53  UPDATE LIB_FEAT SET NUM_RES_ENT=NUM_RES_ENT+.. WHERE FEAT_HASH=.. AND FTYPE_ID=..
 16.3   INSERT INTO CANDIDATE_KEY(...)   (several partitions of the same stmt)
```

## What drives the contention
- **Lock:Extend (189 AAS)** — top statements waiting: the `CANDIDATE_KEY` multi-row
  inserts and `UPDATE SYS_SEQUENCE`. The big append-only tables (ENTITY, OBS,
  DSRC_RECORD, CANDIDATE_KEY, LIB_FEAT) serialize on relation extension at this
  insert rate.
- **LWLock:BufferContent (317 AAS)** — top statements: `INSERT ENTITY` (61),
  `INSERT OBS` (42), `INSERT LIB_FEAT` (33), `UPDATE ENTITY` (28). Hot-page
  contention on the same tables/indexes.
- **Lock (advisory, 199 AAS)** — `CANDIDATE_KEY` inserts + **`UPDATE SYS_SEQUENCE`**
  (sequence table, a serialization hotspot — see below).

## Biggest logical-read (buffer-gets ≈ CPU) consumers — pg_stat_statements
_(buffer gets are the real CPU driver; `total_exec_time` includes lock waits so treat
PI's CPU=56 as the true CPU figure)_
```
 703M gets  6.7M calls  DELETE FROM SYS_EVAL_QUEUE WHERE MSG_ID=(SELECT MSG_ID FROM SYS_EVAL_QUEUE WHERE MSG_ID>=.. )
 648M gets  4.8M calls  SELECT ... FROM LIB_FEAT WHERE NUM_RES_ENT ...          (feature lookups)
 591M gets  2.2M calls  SELECT ... FROM LIB_FEAT WHERE (FEAT_HASH,FTYPE_ID) IN (...)
 420M gets  3.2M calls  SELECT ... FROM CANDIDATE_KEY WHERE (FEAT_HASH,FTYPE_ID) IN (...)
 403M gets 57.8M calls  UPDATE LIB_FEAT SET NUM_RES_ENT=NUM_RES_ENT+.. WHERE FEAT_HASH=.. AND FTYPE_ID=..
 386M gets 25.0M calls  INSERT INTO OBS(...)
```
Most of the `LIB_FEAT`/`CANDIDATE_KEY` SELECT buffer-gets now land on the **readers**
(read-offload working); the writer keeps the reads it can't offload.

## Serialization hotspot worth a look
`UPDATE SYS_SEQUENCE SET NEXT_SEQUENCE=.. WHERE SEQUENCE_NAME=.. AND NEXT_SEQUENCE=..`
— only **38,283 calls but 302,000 s total exec (~7.9 s/call)**. Nearly all of that is
lock wait on the sequence row; it shows up in PI's Lock bucket. Every backend
bottlenecks here when drawing sequence blocks.

## Levers this suggests (for engine-team discussion — not changes we'd make in the harness)
1. **Relation-extension / buffer-content contention** is the ceiling. Options: larger
   sequence-block grabs (fewer SYS_SEQUENCE updates), batching inserts, hot-table
   fillfactor, or partitioning the big append tables.
2. **SYS_EVAL_QUEUE dequeue** (703M buffer gets) is the single heaviest buffer
   consumer — a cheaper dequeue pattern / index would cut writer CPU directly.
3. **UPDATE LIB_FEAT counter** (57.8M calls) — enormous call volume maintaining
   NUM_RES_ENT; worth asking whether it can be deferred/batched.

## Dumps I can generate on request
- PI "Top SQL by CPU / by any wait event / top wait events" for writer + readers over
  any window (`scripts/aurora-pg/top-sql-by-cpu.sh`, extendable).
- `pg_stat_statements` ranked by exec time, buffer gets, calls, per-call cost
  (`data/writer-pg-stat-statements-ranked.txt`).
- Per-table/index hotspots (`pg_stat_user_tables` / `pg_statio_user_tables`) if useful.
