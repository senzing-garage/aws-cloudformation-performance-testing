# senzing-test-results-20261225-25M-provisioned-r6i-8xlarge-single-senzing-5.0.0.26357-combined-consumer-legacysql-advisory

> ✅ **RUN COMPLETE — 2026-12-25. CLEAN PASS.** First v5 (G8 / 5.0.0.26357) run; **legacysql** store, 25M combined/advisory on a single
> Aurora `db.r6i.8xlarge`. Stack `perf-25m-v5-26357` (us-east-2), CREATE_COMPLETE 12:23:32Z, t0 13:43:52Z (engine `apiVersion 5.0.0.26357`
> confirmed in the consumer stats stream at t0). **0 orphans** (validate 0/0), **DLQ 0**, **0 CORRUPTION_FOUND**, 0 SENZ0010 / SzRetryTimeoutExceeded
> / CRITICAL / FATAL. Avg **1,835 rec/s**, peak **2,513 rec/s**, load **3.76 h**, redo tail **~7 min**; `res_ent` 21,123,818.
> Throughput ~matches the latest 4.5 and slightly beats 4.6. **Headline v5 delta:** the contention profile shifted — only **21 deadlocks**
> (4.6 had 1,475) but **2,084 advisory-lock timeouts (`55P03`)**; 21 + 2,084 = 2,105 = DB `xact_rollback`, all abort-retry resolved with 0 record loss.

> **25M, single Aurora PG `db.r6i.8xlarge`, advisory lock ON, Senzing 5.0.0.26357 (v5/G8), combined load+redo driver**
> ([brianmacy/sz_queue_combined_consumer](https://github.com/brianmacy/sz_queue_combined_consumer), image `sz_sqs_combined_consumer-v5`,
> SQS binary) — the first **v5** run, **legacysql** store port, combined driver. Redo share 20 %, 20 threads per task.
>
> 🎯 **Primary purpose:** bring up v5/G8 end-to-end on the perf harness (new DB-init path, private-ECR images, v5 driver) and
> get a first clean 25M pass on **legacysql**. Closest prior baseline for perf comparison:
> [20261224 (4.6.0.26357, combined)](../20261224-25M-provisioned-r6i-8xlarge-single-senzing-4.6.0.26357-combined-consumer-advisory/)
> — same combined driver, same DB + settings; the only intended difference is the **engine major version (4.6 → 5.0 / G8)** and the
> **store port is explicitly legacysql**. This isolates "does v5 work and how does it compare" on the normalized SQL store.
>
> **RESULT: CLEAN PASS.** DLQ 0 · orphans 0 (validate 0/0) · `res_ent_active` @ capture 2 · `sys_eval_queue` 0 · CORRUPTION_FOUND 0 ·
> SzRetryTimeoutExceeded/SENZ0010/CRITICAL/FATAL/SENZ1019 all 0. Avg 1,835 rec/s · peak 2,513 rec/s · load 3.76 h · redo tail ~7 min ·
> total ~3.88 h · `dsrc_record` 25,000,000. **v5-specific deltas:** 21 deadlocks (↓ from 4.6's 1,475) but 2,084 `55P03` advisory-lock
> timeouts (new-dominant contention mode); IOPS slightly lower than 4.6; everything resolved with no loss.

## Contents
1. Overview
2. Caveats
3. Results (Observations / comparison / Final metrics)
4. Methods

## Overview
1. **Performed:** 2026-12-25. Stack **`perf-25m-v5-26357`** (us-east-2). Stack create → CREATE_COMPLETE **12:23:32Z** (~11 min).
   v5 init clean (see §v5 DB init). Full pre-load: producers exit with no restarts; SQS input depth **25,000,000** / in-flight 0 before consumers.
   `00-setup` + `10-baseline` captured (track_io_timing on; pg_stat_wal gracefully skipped — Aurora). Consumers → 8 at **t0 13:43:20Z**
   (autoscaling min 0 / max 200); engine apiVersion **5.0.0.26357** confirmed, 20 threads/task (16 load / 4 redo, redo% 20), advisory lock active.
   Engine load window (`dsrc_record`) **13:43:52 → 17:29:23Z = 3 h 45 m 31 s** (erpm 110,859; engine avg 1,847.6 rec/s). Input queue empty **~17:29Z**;
   combined driver's in-process redo drains inline (first fleet-wide "No redo records available" **17:36:33Z**, ~7 min tail; consumer fleet CPU → idle);
   `sys_eval_queue` 0, DB idle by capture. **Peak combined-consumer tasks: 69** (ramp 8→30→67→69; target-tracking, no scale-in until backlog cleared).
   Capture via `20-final` / `final-capture` (baseline 13:42:55Z → final 19:03:29Z).
2. **Senzing version:** **5.0.0-26357 (v5 / G8)**. Images pinned by DIGEST, **PRIVATE ECR, perf account 511635769224 / us-east-2**
   (v5 must stay private — no public ECR; built + pushed 2026-12-24):
   | Image | Digest |
   |---|---|
   | `sz_sqs_combined_consumer-v5:5.0.0-26357` (combined driver) | `sha256:a34921656113e75658955b5fc92b20ea699f47cbaf1895bb3d178bf3e04db4cf` |
   | `senzingsdk-tools:5.0.0-26357` (also the init image) | `sha256:247a5dd8bbd9076ea27272a84a1a187be188d7f8b95930283ebef9eebe344b09` |
   | `senzingsdk-runtime:5.0.0-26357` (build base — not deployed directly) | `sha256:339a9ef9d6ee6700252ac95eeeb49ab6c65f5ac955c1812ba182caf4ab97ed08` |
   | `sshd` (public v4 image, version-agnostic sidecar) | `sha256:d074a31eab5a6583b03c9a6a4066dde82ede8d2b25ec0b56be9e68b65f4e3ae4` |

   **Deploy-time check (§1.5, verify at run):** running task `imageDigest`s match the above; consumer task def = v5 combined image, `StopTimeout` 30;
   engine config `ENTITY_LOCK_MODE: ADVISORY`, `SENZING_REDO_PERCENT` 20, `SENZING_THREADS_PER_PROCESS` 20; consumer held at 0/0 before t0;
   DB `db.r6i.8xlarge`. **Also verify the init task succeeded** (see §v5 DB init below) and the private-ECR pulls worked on all three v5-image tasks.
3. **v5 DB init (NEW — this is the key v5 difference):** the v4 `init-database` image (4.4.1 schema) cannot init a v5/G8 database (schema differs;
   the engine no longer auto-creates tables). The init task runs the **v5 tools image** and executes, in order (both read `SENZING_ENGINE_CONFIGURATION_JSON`):
   - `sz_dbtool create --apply` — applies `szcore-schema-postgresql-create.sql` (auto-picks the postgres variant; `--apply` executes vs dry-run).
   - `sz_setup_config --auto` — installs the default ER config as the default config id. **`--auto` (`-a`) is required** — without it the
     tool prompts for confirmation and would hang in the no-TTY ECS init task.

   **✅ Init CLI verified** via `--help` on the amd64 v5 tools image (2026-12-24): both tools default to reading `SENZING_ENGINE_CONFIGURATION_JSON`;
   `sz_dbtool` subcommands are `create`/`upgrade`/`analyze`; `sz_setup_config` is *"Install or replace the datastore's default Senzing configuration"*.
4. **Instructions:** repo root README + `docs/performance-test-runbook.md`; exact CFT copy in this dir.
5. **Template:** [`cloudformationAuroraProvisionedSingleDB-combined-v5-legacysql.yaml`](./cloudformationAuroraProvisionedSingleDB-combined-v5-legacysql.yaml)
   with `RecordMax=25M`, `DatabaseInstanceClass=db.r6i.8xlarge`, `CombinedRedoPercent=20`, `CombinedThreadsPerProcess=20`,
   `EnableEntityLockModeAdvisory=true`. License: 100M Advanced-Features (covers 25M). **Engine config JSON unchanged from v4.6** — the v5 driver
   reads the same `SENZING_ENGINE_CONFIGURATION_JSON` and tiers it internally (`settings_tiers.json`: runtime vs session groups). STORE = **legacysql**.

## Caveats
- **FIRST v5 run / shakeout.** Expect to iterate: smoke-test **1M first** to validate the init path + private-ECR pulls + v5 driver before the 25M.
- **Major version differs** from the 20261224 4.6.0.26357 baseline (4.6 → 5.0 / G8). Driver model, DB, and all other settings are intended identical,
  so this isolates the engine major version on the legacysql store. (This is a bigger jump than a point-build bump — treat perf deltas as v4-vs-v5, not noise.)
- **Store port = legacysql** (normalized SQL store, `szcore-schema-postgresql-create.sql`). **distsql is a separate later variant** (adds an Aurora
  reader + `distsql-schema-postgresql-create.sql` + STORE distsql config); do not conflate the two.
  - **What the two store ports actually are** (from the shipped DDL, `senzingsdk-setup_5.0.0-26357`; header calls distsql the *"Aggregate-SQL store port"*):
    both run on the **same single ordinary PostgreSQL** — a store port is the engine's on-disk **data model**, not a DB product and **not** a deployment topology.
    - **legacysql / szcore** = normalized relational store (16 tables, same family as v3/v4): resolved-entity data split across `RES_ENT`, `RES_ENT_OKEY`,
      `RES_FEAT_EKEY`, `RES_FEAT_STAT`, `RES_RELATE`, `RES_REL_EKEY`, `OBS_ENT`. **This run uses legacysql** → apples-to-apples vs the 4.6 baseline.
    - **distsql** = denormalized **aggregate** store (12 tables): collapses those six `RES_*`/`OBS_ENT` tables into one wide row per entity —
      `ENTITY(RES_ENT_ID PK, ENT_VERSION, ENT_STATE, FEATURES TEXT, MEMBER TEXT)` (features + members folded into TEXT; document-like). Fewer tables, fewer joins.
      A distsql deploy applies **only** `distsql-schema-*` (no szcore). **distsql is NOT sharding** — it even ships for a single SQLite file
      (`distsql-schema-sqlite-create.sql`), so "distributed" means the aggregate data model, not multiple nodes.
  - **≠ our old HYBRID/clustered runs**, which were *manual* sharding of the *normalized* szcore tables (CORE/RES/LIBFEAT) across multiple Postgres **writer**
    nodes (a deployment topology; source of the cross-node deadlock work). distsql is engine-native storage on **one** DB. (Inference, not in DDL: the distsql
    CFT variant adds an Aurora **reader** for read-splitting; the aggregate model is the proven essence.)
- **Private ECR:** v5 images are pulled from private ECR in the perf account; the CFT adds `IamPolicyEcrPull` to the three roles that pull them
  (InitPostgres, StreamLoader, G2ConfigTool). If a task fails to start with an image-pull/auth error, check that policy first.
- **⚠️ Do NOT read the Senzing version from the `sshd` container.** `cat /opt/senzing/er/szBuildVersion.json` inside the sshd bastion reports
  **4.5.0.26288** — that is the *public v4 sshd sidecar image* (`public.ecr.aws/senzing/sshd@sha256:d074…`), a version-agnostic container that only
  provides SSH/psql access and does **zero** entity resolution. It is **not** the engine. The engine version is whatever the **`consumer`** tasks run.
  To verify the real version: (1) consumer task-def image = `sz_sqs_combined_consumer-v5@sha256:a349…` (private v5 ECR); (2) the consumer stats
  stream logs `"apiVersion":"5.0.0.26357"` at t0; (3) the DB was created by the v5 tools image (`sz_dbtool create --apply`, which a v4 image cannot do).
  All three confirm this run's ER was **5.0.0.26357**. (Flagged after a real mid-run scare — the sidecar version is a known trap.)
- **Contention profile changed vs v4 (the key v5 finding).** Same advisory-lock config, but the resolution *mechanism* shifted: only **21 PG
  deadlocks** (`deadlock detected`; = DB `db.deadlocks`) where 4.6 had 1,475, replaced by **2,084 advisory-lock timeouts (`55P03`)**. The two sum to
  **2,105 = DB `xact_rollback`** exactly — every rollback is one or the other, all abort-retry resolved (DLQ 0, 0 orphans, 0 loss). Worth an engine-team
  note: v5 legacysql favours `lock_timeout`-based advisory abort over deadlock detection.
- **No engine self-repair fired:** `CORRUPTION_FOUND` 0 (even raw — 4.6 showed 34 stats-key false positives; the v5 stats key no longer trips the
  substring match), `repairedEntities`/`corruptionFixedEntities` 0 in the stats stream. Cleaner than 4.6 on this axis.

## Results
### Observations
_Fill from `data/` after the run (same method as the 4.6 run): inserts/min from `data/dsrc_record.csv`; counts/erpm from `data/final-capture.txt`;
deltas from `data/final-deltas.txt`._
- **Peak:** **2,513** /second (at 13:58Z, ~15 min after t0 — front-loaded, like 4.6)
- **Average over run:** **1,835** /second (mean(ipm)/60; engine erpm 110,859/min, avg 1,847.6 rec/s over the 3 h 45 m 31 s load window, 25,000,000)
- **Load time (consumers start → input queue empty):** **3.76 h** (3 h 45 m 31 s) · **Redo tail:** **~7 min** (combined driver drains redo inline)
- **Total (consumers start → all redo done):** **~3.88 h** (t0 13:43:52Z → redo empty ~17:36:33Z)
- **Records in dead-letter queue:** **0** (visible + in-flight) · **Records loaded (`dsrc_record`):** **25,000,000**
- **Total read IOPS / write IOPS (writer, Σ per-minute from CloudWatch):** **1,822,090** / **109,419,233** · **Max combined-consumer tasks:** **69**
- **Integrity:** `obs_ent` = `res_ent_okey` = **24,999,937** (**0 OKEY-orphans**; `validate.sql` q1/q2 = 0 rows); `res_ent` **21,123,818**;
  `res_relate` **12,071,953**; `res_ent_active` @ capture **2**; `sys_eval_queue` **0**. (`obs_ent` 24,999,937 = 25M − 63 exact-dup records collapsed.)
- **DB counters (`pg_stat_database` deltas, G2):** `deadlocks` **21**, `xact_commit` 1,095,644,483, `xact_rollback` **2,105** (= 21 deadlocks + 2,084
  `55P03` lock-timeouts), `tup_inserted` 1,497,848,296, `blks_hit` 38,862,315,169, `blks_read` 110,242,970 — cache hit ratio **99.72%**.
  `temp_bytes` 10.4 GB over 9,204 temp files.
- **Errors (consumer logs, engine-stats JSON lines excluded):** `SzRetryTimeoutExceeded` **0**, `SENZ0010` **0**, `value too long` **0**,
  **CORRUPTION_FOUND 0** (0 raw), CRITICAL/FATAL **0**, SENZ1019 **0**; `deadlock detected` **21**, `55P03` advisory-lock timeouts **2,084**
  (`ExclusiveLock on advisory lock` phrasing on 13 of them) — all abort-retry resolved, 0 record loss.

### Comparison
| Metric | 20261224 (4.6.0.26357, combined) | **This run (5.0.0.26357 v5, legacysql)** |
|---|---|---|
| Peak /s | 2,408 | **2,513** (+4.4%) |
| Avg /s | 1,762 | **1,835** (+4.1%) |
| Load time | 3 h 56 m | **3 h 45 m** (−11 min) |
| Redo tail | ~9 min | **~7 min** |
| Total | ~4 h 05 m | **~3 h 53 m** |
| DLQ | 0 | **0** |
| OKEY-orphans | 0 | **0** |
| CORRUPTION_FOUND (real) | 0 | **0** |
| deadlocks (`pg_stat_database`) | 1,475 | **21** (↓98.6%) |
| `55P03` advisory-lock timeouts | (not tracked) | **2,084** (new-dominant) |
| `xact_rollback` | ~1,475 | **2,105** (= 21 + 2,084) |
| `res_ent_active` @ capture | 0 | **2** |
| `res_ent` | 21,149,380 | **21,123,818** |
| `res_relate` | 11,419,578 | **12,071,953** |
| read IOPS / write IOPS | 1,890,767 / 112,936,713 | **1,822,090 / 109,419,233** |
| Max combined tasks | 92 | **69** |

**Summary.** First v5/G8 (5.0.0.26357) legacysql pass is a **clean pass that slightly beats 4.6 on throughput** (avg +4.1%, peak +4.4%, load
−11 min) on the same combined/advisory/`db.r6i.8xlarge` config, with lower IOPS. Integrity is pristine (0 orphans, DLQ 0, 0 CORRUPTION_FOUND).
The one material behavioural change is the **contention profile**: v5 collapses PG deadlocks (1,475 → 21) but introduces 2,084 `55P03`
advisory-lock timeouts; the two together (2,105) equal `xact_rollback` exactly, and all resolve via abort-retry with no record loss. Net:
v5 legacysql is at least as fast and as clean as 4.6, resolving advisory contention through `lock_timeout` rather than deadlock detection.

### Final metrics
#### SQS input queue
![SQS input metrics 1](images/sqs-input-metrics-1.jpg "SQS input metrics 1")
#### ECS — combined consumer
![Combined Consumer CPU Utilization](images/stream-loader-CPU-Utilization.jpg "Combined Consumer CPU Utilization")
![Combined Consumer Memory Utilization](images/stream-loader-Memory-Utilization.jpg "Combined Consumer Memory Utilization")
#### RDS writer — read IOPS **1,822,090** / write IOPS **109,419,233** (Σ per-minute); `data/pg_stat_io.csv`, `data/pg_stat_statements.csv`
![Database metrics 1](images/database-metrics-core-1.jpg "Database metrics 1")
![Database metrics 2](images/database-metrics-core-2.jpg "Database metrics 2")
![Database metrics 3](images/database-metrics-core-3.jpg "Database metrics 3")
![Database metrics 4](images/database-metrics-core-4.jpg "Database metrics 4")
![Database metrics 5](images/database-metrics-core-5.jpg "Database metrics 5")
![Database metrics 6](images/database-metrics-core-6.jpg "Database metrics 6")
![Database metrics 7](images/database-metrics-core-7.jpg "Database metrics 7")
#### Logs `data/final-capture.txt`, `data/final-deltas.txt` · match-key distributions `data/match_key_ent.csv`, `data/match_key_rel.csv`
#### Errors `SzRetryTimeoutExceeded` 0 · `SENZ0010` 0 · CORRUPTION_FOUND 0 real (0 raw) · `value too long` 0 · `deadlock detected` 21 · `55P03` advisory-lock timeouts 2,084 · CRITICAL/FATAL 0 · SENZ1019 0

## Methods
Per `docs/performance-test-runbook.md` and `scripts/aurora-pg/`, with the **v5 init change**: §1.5 pre-load verify (image digests + `ENTITY_LOCK_MODE: ADVISORY`
+ combined `StopTimeout`) → **v5 DB init via the tools image (`sz_dbtool create --apply` → `sz_setup_config`)** → full preload (producers exit, SQS depth
25,000,002) BEFORE consumers → `00-setup` → `10-baseline` → consumers → 8 → input empty → in-process redo drains (consumer fleet idle, `sys_eval_queue` 0)
→ `20-final` → `final-capture`. Redo tail = input queue empty → consumer fleet idle. IOPS = Σ per-minute Read/WriteIOPS from CloudWatch AWS/RDS
(Average stat, period 60, summed — no ×60) over the writer `...rdsdbinstancecore1...`. Error counts from CloudWatch Logs Insights over the stack's
log group (engine-stats JSON lines excluded so counter-key names don't inflate event counts).
