# senzing-test-results-20261230-25M-provisioned-r6i-8xlarge-single-senzing-5.0.0.26364-combined-consumer-distsql-readoffload-advisory

> ✅ **COMPLETE — 2026-12-30, stack `perf-dsql-ro1`.** First **working** distsql **read-offload** run on Aurora PostgreSQL, on build
> **5.0.0.26364** which carries engine **PR #3271 / GDEV-5432** ("distsql: on Aurora PostgreSQL, find and use the readers from the cluster
> host alone"). This is **RUN 1** of Brian's two-run plan: a plain 25M load against a cluster with **two steady readers**. (Run 2 — add/remove
> a reader + failover — is kept separate.)
>
> **Why this run:** the earlier read-offload attempt on 26362 ([BLOCKED run](../20261229-25M-provisioned-r6i-8xlarge-single-senzing-5.0.0.26362-combined-consumer-distsql-readoffload-BLOCKED/))
> crash-looped every consumer: with `EnableReadOnlyConnection=true` the engine's replica-lag probe issued the pre-PG10
> `pg_last_xlog_receive_location()`, which Aurora rejects (SQLSTATE `0A000`) → `SENZ1001` → container exit 255. Engine fix = GDEV-5432: a new
> **`distsql+aurorapostgresql://`** scheme that discovers the Aurora readers from the **cluster endpoint alone** (via `aurora_replica_status()`),
> spreads reads across them, and **falls back to the writer** when a lag check fails instead of dying. This run exists to **prove read-offload now
> works on Aurora** — not to win throughput (Brian: a reader won't speed a 25M load; any benefit may only show at 100M+).
>
> **RESULT: read-offload works.** **145,528,000 reads served from the replicas**, only **9,500 lag-gated** fallbacks to the writer (~0.0065%),
> `standbyVerdict="standby"` throughout, **zero crashes**. The BLOCKED run's SENZ1001 crash-loop is gone.
>
> **Build/run facts:**
> - ✅ **Build 5.0.0.26364** contains engine **PR #3271 / GDEV-5432**. CFT change merged in **PR #168** (main @ `2dbce4a`).
> - ✅ **Images (private ECR, perf acct 511635769224 / us-east-2):** tools `@sha256:c172e01f…`, driver `sz_sqs_combined_consumer-v5 @sha256:0e98c1dd…`, runtime (base) `@sha256:8add9c5f…`.
> - ✅ **CFT** `cloudformationAuroraProvisionedSingleDB-combined-v5-distsql.yaml` — read-offload now emits
>   `distsql+aurorapostgresql://…@<cluster endpoint>…?preferReadReplica=true` (cluster endpoint **alone**); added a **second reader**
>   (`RdsDbInstanceCore3`) so the cluster has ≥2 readers; config waits for both. cfn-lint clean.
> - ✅ **Connection string verified** from the engine-config secret: `distsql+aurorapostgresql://senzing:****@perf-dsql-ro1-…cluster-cpxzlu10bixk…:5432/G2?preferReadReplica=true`.
> - ✅ **Topology:** 1 writer (Core2) + **2 readers (Core1, Core3), both `available`** before the engine started.
> - ✅ **Baseline** (Ron, idle DB, pre-consumers; pg_stat_statements + track_io_timing on; WAL skipped gracefully on Aurora).
>   ✅ **Consumers seeded** 17:08:59Z after baseline. ✅ **apiVersion 5.0.0.26364 confirmed under load.**

> **25M, single Aurora PG cluster `db.r6i.8xlarge` (1 writer + 2 readers), advisory lock ON, Senzing 5.0.0.26364 (v5/G8, incl. #3271), combined driver, STORE = distsql, READ-OFFLOAD ON (`EnableReadOnlyConnection=true`, `ReadOnlyConnections=8`).**

## Purpose
Prove that distsql read-offload runs clean on Aurora PostgreSQL on the GDEV-5432 build — readers are discovered from the cluster endpoint,
reads are served from the replicas, lag checks fall back to the writer instead of crashing, and integrity is unaffected. Apples-to-apples with the
[writer-only distsql run](../20261228-25M-provisioned-r6i-8xlarge-single-senzing-5.0.0.26362-combined-consumer-distsql-advisory/) (same 25M /
combined / advisory / `db.r6i.8xlarge`, distsql store); the variables are the engine build (26362 → 26364) **and** read-offload on vs off.

## Read-offload validation (the deliverable for Brian — #perf GDEV-5432 thread)
The read-offload counters in engine-stats are **per-interval deltas**, so run totals are the **sum over all 6,013 stats intervals across all 112 tasks**:

| metric | value |
|---|---|
| **`replicaReadsServed`** (run total) | **145,528,000** |
| **`replicaReadsLagGated`** (lag check failed → writer fallback) | **9,500** (~0.0065%) |
| peak single-interval replica reads | 164,003 |
| `writePool.readers.standbyVerdict` | **`"standby"`** on 5,901 lines; `"unknown"` on 112 (= one per task's first emission, a startup transient before the first lag check) |
| consumer crashes / SENZ1001 | **0** (vs the BLOCKED run's crash-loop) |
| `"standby"` / `"lag check"` log lines of concern | **none** — 0 literal `lag check` lines, 0 `standby` *messages* (only the normal `standbyVerdict` stats field); read-offload logged clean, no warnings |

**lagcheck non-master role pre-check** (Brian's extra ask, bundled into run 1): a plain `lagcheck` LOGIN role with **no special grants** ran
`SELECT CASE WHEN session_id='MASTER_SESSION_ID' THEN 0 ELSE COALESCE(CAST(replica_lag_in_msec AS BIGINT),-1) END FROM aurora_replica_status() WHERE server_id=aurora_db_instance_identifier();`
→ **`0` on the WRITER** (it is the master session) and **`129` (ms) on the READER** — a valid lag value, **no permission error**. Confirms the
engine's lag check can run under a non-privileged role. Role created/dropped cleanly.

## Results

### Observations
_Method matches the prior distsql runs: inserts/min from `data/dsrc_record.csv`; counts/erpm from `data/final-capture.txt`; deltas from `data/final-deltas.txt`; IOPS Σ-per-minute from CloudWatch `ReadIOPS`/`WriteIOPS` on the writer **and the two readers**; read-offload counters summed from engine-stats._
- **Store port:** distsql confirmed — engine `apiVersion 5.0.0.26364`, read-offload on (`distsql+aurorapostgresql://`).
- **Read-offload:** `replicaReadsServed` **145,528,000** · `replicaReadsLagGated` **9,500** (~0.0065%) · `standbyVerdict="standby"`.
- **Peak:** 4,015 /second (240,886 inserts/min).
- **Average over run:** 3,060 /second (engine erpm 183,576).
- **Load time (consumers start → input empty):** 2 h 16 m (17:09:28 → 19:25:39Z) · **Redo tail:** ~22 min (last redo line 19:48:00Z; `sys_eval_queue`=0 at capture).
- **Records in dead-letter queue:** **0** · **Records loaded (`dsrc_record`):** 25,000,000.
- **Writer read/write IOPS (Σ per-minute):** 496,888 / 64,812,088 · **Reader read IOPS (Σ per-minute, both readers):** 258,308 (Core1 127,788 + Core3 130,520), 0 writes · **Max combined-consumer tasks:** 112.
- **Integrity:** `obs` 24,999,937; `entity` 21,124,363; `relate` 11,875,693; `entity_active` (ENT_STATE≠0) @ capture **22**; `validate-distsql.sql` q1/q2 **0 / 0 rows**.
- **DB counters (`pg_stat_database` deltas):** `deadlocks` 42, `xact_rollback` 83,219, `tup_inserted` 1,061,390,933, cache hit ratio 99.69%.
- **Errors (consumer logs, engine-stats lines excluded):** SENZ0010 **0**, CORRUPTION_FOUND **0**, deadlock 42, 55P03 795 (all retried, 0 loss), CRITICAL/FATAL/SENZ1001 **0**.

### Integrity checker (full `sz_integrity_checker` pass)
Brian's full checker (binary `caa2924…ead335`) run 2026-12-31 against this read-offload DB via an `stunnel` TLS tunnel (the checker can't make encrypted PG connections itself) on a throwaway Ubuntu 24.04 EC2. 2 h 20 m wall, peak RSS **~42.8 GB**. Outputs: `data/integrity-checker.{json,err,time,exit}` (+ `integrity-checker-run.log`, `integrity-checker-stunnel.log`); earlier blocked attempts in `data/integrity-checker-attempts.md`.

**exit 1** — `--qualify` FAIL on WARNING/INFO findings only; **every CRITICAL check clean (0 violations):**
- `orphan_record` 0 / 25,000,000 · `unresolved_obs_ent` 0 · `okey_without_res_ent` 0 · `membership_coherence` 0 / 46,124,300 · `blob_encoding_validity` 0 · **`feat_backing_missing` 0 / 506,862,874 — no feature loss** · `store_nonempty` 0.
- **Gating findings (all WARNING/INFO):** **18 leftover relationship findings** = 9 dangling `REL_EKEY` edges (reported from both endpoints) pointing at an absent ENTITY; `feat_backing_extra` **8,778** (over-retention, `FTYPE_ID=58`-heavy); `res_feat_stat_residue` 48,624 + `lib_feat_unreferenced` 2 (designed residue, non-gating).
- **Caveat:** run without `--g2-config`, so engine-marker ftypes (likely incl. `FTYPE_ID=58`) and generic candidate keys were **not excluded** → `feat_backing_extra` is likely overstated. The dangling relationships + over-retention read as consistent with the 22 interrupted reevaluations (`ENT_STATE≠0`) rather than read-offload itself (unproven). Full result + files sent to Brian on the GDEV-5432 thread.

### Comparison
Apples-to-apples-ish with the **writer-only distsql** 25M (build 5.0.0.26362, same driver/config, read-offload OFF). **Two variables changed** —
the engine build (#3220 → #3271) **and** read-offload (off → on) — so throughput deltas are not a clean isolation of read-offload. The cleanly
attributable result is the **I/O shift**: writer read IOPS fell ~79% while the two replicas absorbed the reads.

| Metric | writer-only (26362) | **This run (26364, read-offload ON)** |
|---|---|---|
| Peak /s | 3,924 | **4,015** |
| Avg /s | 2,441 | **3,060** |
| Engine erpm | 146,492 | **183,576** |
| Load time | 2 h 50 m | **2 h 16 m** |
| Redo tail | ~10 min | ~22 min |
| `dsrc_record` | 25,000,000 | 25,000,000 |
| Resolved entities (`entity`) | 21,124,120 | 21,124,363 |
| Relationships (`relate`) | 11,762,041 | 11,875,693 |
| `entity` ENT_STATE≠0 @ capture | 5 | 22 |
| `validate-distsql` q1 / q2 | 0 / 0 | **0 / 0** |
| deadlocks | 11 | 42 |
| `xact_rollback` | 15,733 | 83,219 |
| **writer read IOPS** (Σ/min) | 2,324,620 | **496,888** (−79%) |
| writer write IOPS (Σ/min) | 66,650,733 | 64,812,088 |
| **reader read IOPS** (Σ/min) | n/a (no readers used) | **258,308** (127,788 + 130,520, balanced) |
| **replicaReadsServed** | n/a | **145,528,000** |
| **replicaReadsLagGated** | n/a | **9,500** |

**Summary.** **GDEV-5432 makes distsql read-offload work on Aurora.** The 26362 attempt crash-looped every consumer (`SENZ1001`); this 26364 run ran
clean to completion — 25M loaded, DLQ 0, **integrity spotless** (`validate` 0/0, counts in line with the writer-only run). The engine served
**145,528,000 reads from the two replicas** with only **9,500 lag-gated** fallbacks to the writer (~0.0065%) and `standbyVerdict="standby"` throughout.
The cleanly attributable effect is the **I/O shift**: **writer read IOPS dropped ~79%** (2,324,620 → 496,888 Σ/min) while the two readers took
**258,308 Σ/min**, evenly split (127,788 / 130,520) with zero writes — reads genuinely moved off the writer. Writer write IOPS was essentially
unchanged (64.8M vs 66.65M), so no write-side regression. Throughput was higher (avg 3,060 vs 2,441 /s; load 2 h 16 m vs 2 h 50 m), **but the engine
build also changed**, so that gain can't be pinned on read-offload alone. **Two things to flag for Brian:** (1) `entity` ENT_STATE≠0 at capture rose
5 → 22 (still vanishingly small against 21.1M entities, redo fully drained, integrity clean) — worth an eyeball since ENT_STATE is in the changed
code path; (2) transaction churn rose — deadlocks 11 → 42, `xact_rollback` 15,733 → 83,219 — with **zero data loss** (all retried; integrity clean),
plausibly replica-read retries and/or the build change, but noting it.

### Top SQL by CPU
_Performance Insights (metric = `db.load.avg`, avg active sessions on CPU), load+redo window 17:09–19:48Z. Full dump: `data/top-sql-by-cpu.txt` (writer + both readers, generated by `scripts/aurora-pg/top-sql-by-cpu.sh`)._
- **Writer (Core2)** — CPU is a minor slice of its load (**LWLock 409 / Lock 199 / IO 162 / CPU 56** AAS); the writer is **latch/lock-contention bound**, not CPU bound. Top CPU SQL: `SELECT … FROM LIB_FEAT` feature lookups (3.05), `UPDATE LIB_FEAT` counters (2.00), `INSERT INTO OBS` (1.51), more `LIB_FEAT` select/insert, `INSERT INTO ENTITY` (0.76), `SELECT DISTINCT O.RES_ENT_ID FROM OBS` homing (0.69).
- **Readers (Core1 ≈ Core3)** — each ~**CPU 2.1 / IO 1.4 / ~0 lock**; purely the offloaded reads: `SELECT … FROM LIB_FEAT` feature lookups and `SELECT … FROM CANDIDATE_KEY` candidate lookups, plus `SELECT … FROM ENTITY`.
- **Takeaway:** cluster-wide the CPU-heaviest SQL is the `LIB_FEAT` feature lookups + `CANDIDATE_KEY` candidate lookups — those SELECTs now split across the readers; the writer keeps only the reads it can't offload (read-your-writes inside a write txn / lag-gated). The writer's ceiling is lock/latch contention, not CPU.

### Final metrics
#### SQS input queue
![SQS input metrics 1](images/sqs-input-metrics-1.jpg "SQS input metrics 1")
#### ECS — combined consumer
![Combined Consumer CPU Utilization](images/stream-loader-CPU-Utilization.jpg "Combined Consumer CPU Utilization")
![Combined Consumer Memory Utilization](images/stream-loader-Memory-Utilization.jpg "Combined Consumer Memory Utilization")
#### RDS — writer read IOPS **496,888** / write IOPS **64,812,088**; readers read IOPS **258,308** (Core1 127,788 + Core3 130,520, 0 writes) (Σ per-minute); `data/pg_stat_io.csv`, `data/pg_stat_statements.csv`
![Database metrics 1](images/database-metrics-core-1.jpg "Database metrics 1")
![Database metrics 2](images/database-metrics-core-2.jpg "Database metrics 2")
![Database metrics 3](images/database-metrics-core-3.jpg "Database metrics 3")
![Database metrics 4](images/database-metrics-core-4.jpg "Database metrics 4")
![Database metrics 5](images/database-metrics-core-5.jpg "Database metrics 5")
![Database metrics 6](images/database-metrics-core-6.jpg "Database metrics 6")
![Database metrics 7](images/database-metrics-core-7.jpg "Database metrics 7")
#### Logs `data/final-capture.txt`, `data/final-deltas.txt` · match-key distributions `data/match_key_ent.csv`, `data/match_key_rel.csv`
#### Errors 0 SENZ0010 · 0 CORRUPTION · 42 deadlock · 795 55P03 (all retried, 0 loss) · 0 DLQ · 0 crashes · read-offload: 145,528,000 served / 9,500 lag-gated
