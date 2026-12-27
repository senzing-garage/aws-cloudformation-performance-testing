# senzing-test-results-20261225-25M-provisioned-r6i-8xlarge-single-senzing-5.0.0.26357-combined-consumer-distsql-advisory

> 🟢 **COMPLETE — CLEAN PASS (ran 2026-12-26, stack `perf-25m-v5-distsql`).** Second v5 run: the **distsql** store-port variant, apples-to-apples with the
> [legacysql run](../20261225-25M-provisioned-r6i-8xlarge-single-senzing-5.0.0.26357-combined-consumer-legacysql-advisory/) (same engine
> 5.0.0.26357, same 25M / combined / advisory / `db.r6i.8xlarge`). **Headline: distsql resolves 25M ~40% faster than legacysql (avg 2,572 vs
> 1,835 rec/s) while doing ~30% less write work** (tup_inserted −29%, write IOPS −40%). Integrity matches legacysql; two engine-team flags —
> 553 non-converging reevaluations abandoned + 25 super-entity DLQ retry-timeouts (legacysql had 0 of each). See **§Results**.
> _(Dir name keeps the 20261225 legacysql-sibling date for pairing; actual run date 2026-12-26.)_
>
> **Build/run facts:**
> - ✅ **CFT** `cloudformationAuroraProvisionedSingleDB-combined-v5-distsql.yaml` (cfn-lint clean; config-JSON = `distsql+postgresql://` scheme). Tools image `sha256:e2976e25…` (psql 17.12 for the distsql schema apply).
> - ✅ **Init clean** — distsql aggregate schema psql-applied (12 tables) → `sz_setup_config --auto` → `Configuration successfully added`. Store port provably distsql (`writePool.kind="distsql"`; DB holds only the aggregate tables).
> - ✅ **1M smoke** (2026-12-25, `perf-1m-v5-distsql`, deleted) passed first; then this 25M.
> - ⏭️ **Run #2 (later):** read-offload with `EnableReadOnlyConnection=true` (reader endpoint, `preferReadReplica`).

> **25M, single Aurora PG `db.r6i.8xlarge`, advisory lock ON, Senzing 5.0.0.26357 (v5/G8), combined driver, STORE = distsql.**
> Purpose: measure the **distsql aggregate store port** vs **legacysql** (normalized szcore) on identical hardware/driver/settings — becomes
> the 4th column in `results/AWS-perf-results-table.md`.

## What distsql is (confirmed from the shipped v5 artifacts)
Extracted from `senzingsdk-runtime_5.0.0-26357_amd64.deb` (engine `libSz.so` + `libszstoreport_distsql.so`) and the setup deb schema set —
**not** from training data (distsql is unreleased and absent from the public v4 docs):

- **Aggregate data model, one wide row per entity.** distsql collapses the normalized `RES_*`/`OBS_ENT` tables into an `ENTITY` aggregate
  (`RES_ENT_ID` PK + version/state + `FEATURES`/`MEMBER` TEXT). Schema = **`distsql-schema-postgresql-create.sql`** (12 tables) instead of
  szcore's 16. Both run on the **same single ordinary PostgreSQL** — "distributed" = the aggregate model, not sharding (it even ships for a
  single SQLite file). See the legacysql run's caveats for the full legacysql-vs-distsql write-up.
- **Store port = a separate engine backend library:** `libszstoreport_distsql.so` (legacysql = `libszstoreport_sql.so`). The engine picks a
  store port at a backend-selection site (`registerBuiltinStoreProviders()`); the distsql backend then *verifies* the aggregate `ENTITY` table
  is present (`DistSqlResolutionBackend::verifySchemaAndGetOps`; errors "distsql aggregate ENTITY table absent", "distsql schema is an older
  shape … wipe and re-apply").
- **Built-in read-replica offload (this is the big operational difference).** distsql can offload *consulted reads* to an Aurora **read
  replica**: driven by `STORE.READ_REPLICAS` (Y default / N primary-only), a multi-host `SQL.CONNECTION` URI, the `preferReadReplica` URI
  param, and `SZ_DISTSQL_REPLICA_REWRITE` (explicit `<from>=<to>` replica, PostgreSQL/SQLite only). "the read connection landed on the PRIMARY
  (no standby reachable or none listed in SQL.CONNECTION); consulted reads are NOT offloaded" → **the CFT must add an Aurora reader endpoint**
  and list it in the connection for the offload to actually engage.
- **distsql STORE/env knobs seen in the engine:** `STORE.READ_REPLICAS`, `STORE.POOL_ENABLE`, `STORE.POOL_MAX`, `STORE.LOCK_WAIT_MIN_MS`
  (advisory: must exceed PostgreSQL `deadlock_timeout`), `SZ_DISTSQL_PIPELINE_WINDOW`, `SZ_DISTSQL_SQL_PIPELINING`, `SZ_DISTSQL_SQL_CATALOG`,
  `SZ_DISTSQL_RT_PROBE`, `SZ_DISTSQL_REPLICA_REWRITE`.
- **Setup prerequisite (explicit in the engine):** *"apply `distsql-schema-<dialect>-create.sql` as a setup pre-requisite before init."*

## Store-port selection (RESOLVED — 2026-12-25)
Resolved by extracting the engine (`libSz.so`), `sz_dbtool`, the store-port CI archives (`th5_distsql-distsqlpg-…` / `th5_sql-postgresql-…`,
which ship **295 real `engine-init.json` configs**), and the setup-deb schemas from the v5 build. **The store port is selected by the
`SQL.CONNECTION` URI scheme — nothing else:**

| | legacysql (szcore) | distsql (aggregate) |
|---|---|---|
| **CONNECTION scheme** | `postgresql://…` | **`distsql+postgresql://…`** |
| CONNECTION form (tested) | `postgresql://user:pass@host:port:dbname` (legacy colon form) | `distsql+postgresql://user:pass@writer:port[,reader:port]/dbname[?preferReadReplica=true]` (modern path+query form) |
| `"BACKEND"` key | `"SQL"` (legacy field) | **omitted** — every CI config omits it; backend is bound by scheme (`SqlResolutionBackend` vs `DistSqlResolutionBackend`) |
| Schema | `szcore-schema-postgresql-create.sql` (16 tables) | `distsql-schema-postgresql-create.sql` (12 tables: aggregate `ENTITY` + `OBS`/`RELATE`/`REL_EKEY`/`CANDIDATE_KEY`; **same** `SYS_CFG`/`SYS_VARS`/… config tables) |
| Entity locking | advisory (always, in V5) | advisory (native `DistSqlLockAdapter`) |

Corollaries confirmed from the binaries:
- **`ENTITY_LOCK_MODE` is removed/ignored in V5** — *"ignored: removed in V5 (legacy SQL always uses write-free advisory entity locks)."* Our
  legacysql run's `ER.ENTITY_LOCK_MODE:ADVISORY` block was a harmless no-op; distsql uses its own advisory locks. **Lock mode is NOT a variable
  between the two ports** — both advisory. Good for apples-to-apples.
- **Read-replica offload is native and keys off host count:** *"the URI lists more than one host and preferReadReplica defaults to ON."* One
  host ⇒ no offload (reads on primary) — a **valid single-host first run** that isolates the store-port change from the replica variable.
  Gated by `STORE.READ_REPLICAS` (Y default / N), lag-gated by the `replicaMaxLagMs` URI param (counters `replicaReadsServed` /
  `replicaReadsLagGated`); `SZ_DISTSQL_REPLICA_REWRITE=<from>=<to>` for an explicit replica.
- **`testCandidateKeysOnPrimary` / `testStatsOnPrimary` in the CI URIs are TEST-only** (force reads to the primary for deterministic
  validation) — **omit** them in a real perf run.
- **distsql refuses at-rest encryption** (*"the distributed-SQL (aggregate) backend does not support at-rest encryption … init-time refusal
  should have fired first"*). The Single-DB branch already never encrypts — keep `DataEncryption` off. Hard constraint.
- **`sz_dbtool` has ZERO distsql awareness** (0 occurrences of "distsql"; it only knows `szcore-schema-*`). So **`sz_dbtool create --apply`
  would apply the WRONG (szcore) schema.** The distsql schema must be applied **directly** (psql `-f`), matching the engine's "setup
  pre-requisite before init" wording. `sz_setup_config --auto` then works because the distsql schema carries the same `SYS_CFG`/`SYS_VARS` tables.

## Planned CFT — `cloudformationAuroraProvisionedSingleDB-combined-v5-distsql.yaml`
Derived from the legacysql CFT; surgical deltas, all now fully specified:
1. **Engine-config Lambda:** `SQL.CONNECTION` → `distsql+postgresql://{user}:{pass}@{host}:{port}/{db}` (path form). **Drop** `"BACKEND":"SQL"`
   and **drop** the `ER` block. First run = **single host (no reader)** for a clean store-port-only comparison with the legacysql 25M.
2. **Init task:** replace `sz_dbtool create --apply` with a **psql apply of `distsql-schema-postgresql-create.sql`**, then keep
   `sz_setup_config --auto`. The tools image bundles the schema file (all three debs are installed) but has **`libpq5` only, not the `psql`
   binary** — so the schema step needs psql. Cleanest fix: **add `postgresql-client` to the tools image** (one line in `tools-ctx/Dockerfile`,
   rebuild via the existing amd64 builder) and run `psql "postgresql://{user}:{pass}@{host}:{port}/{db}" -f
   /opt/senzing/er/resources/schema/distsql-schema-postgresql-create.sql`. (Alternatives: a stock-`postgres` psql sidecar container, or a
   runtime `apt-get install postgresql-client` — both messier; the Dockerfile line is the clean long-term answer.)
3. **Later read-offload run (optional, run #2):** add an Aurora reader instance (the CFT already has `RdsDbInstanceCore2` +
   `EnableReadOnlyConnection`); build the multi-host URI `…@{writer}:{port},{reader}:{port}/{db}?preferReadReplica=true` and set
   `STORE.READ_REPLICAS=Y`. Keep this **separate** from run #1 so the store-port effect and the replica effect don't confound each other.
4. Advisory tuning available if needed: `STORE.LOCK_WAIT_MIN_MS` > DB `deadlock_timeout` (relevant to the 55P03 behaviour on legacysql).
5. Everything else identical to legacysql (RecordMax 25M, `db.r6i.8xlarge`, combined 20%/20, advisory) for apples-to-apples.

## Recommendation
- **Smoke-test 1M first**, exactly as we did for the first legacysql run — a first distsql run is a shakeout (new schema, new store port, new
  init path). Validate init + schema + a clean load on 1M single-host before the 25M.
- Do **run #1 single-host** (store-port comparison only); add the reader in a **run #2** to measure read-offload separately.

## Results

### Observations
_Method matches the legacysql/4.6 runs: inserts/min from `data/dsrc_record.csv`; counts/erpm from `data/final-capture.txt`; deltas from `data/final-deltas.txt`; IOPS Σ-per-minute from CloudWatch `ReadIOPS`/`WriteIOPS` on the writer._
- **Store port: distsql (confirmed under load)** — engine stats `writePool.kind="distsql"`; the DB holds only the 12 aggregate tables (`ENTITY`/`OBS`/`RELATE`/…), no normalized `OBS_ENT`/`RES_ENT_OKEY`. Engine `apiVersion 5.0.0.26357`.
- **Peak:** **3,567** /second (214,020/min at 20:14Z, ~8 min after t0 — front-loaded, like legacysql/4.6).
- **Average over run:** **2,572** /second (mean(ipm)/60; engine erpm **154,996**/min, avg **2,583** rec/s over the **2 h 41 m 17 s** load window, 24,999,975).
- **Load time (consumers start → input queue empty):** **2.69 h** (20:06:14→22:47:32Z) · **Redo tail:** **~30 min** (combined driver, redos drained ~23:17Z).
- **Total (consumers start → all redo done):** **~3.19 h** (t0 20:05:45Z → redo empty ~23:17Z).
- **Records in dead-letter queue:** **25** · **Records loaded (`dsrc_record`):** **24,999,975** (= 25,000,000 − 25 DLQ).
- **Total read IOPS / write IOPS (writer, Σ per-minute from CloudWatch, 195 min):** **1,789,229** / **66,137,241** (≈9,176/s read, ≈339,165/s write) · **Max combined-consumer tasks:** **84**.
- **Integrity:** `obs` **24,999,912** (= 25M − 63 content-dup observations collapsed by K-OBS − 25 DLQ); `entity` **21,124,135**; `relate` **11,786,297**; `entity_active` (ENT_STATE≠0) @ capture **6**; `sys_eval_queue` **0**; `candidate_key` 506,820,617; `lib_feat` 413,955,810. **`validate-distsql.sql` q1/q2 = 0 / 0 rows** (0 orphans, 0 dangling membership).
- **DB counters (`pg_stat_database` deltas):** `deadlocks` **27**, `xact_commit` 637,007,133, `xact_rollback` **112,350**, `tup_inserted` **1,061,152,313**, `blks_hit` 32,899,336,480, `blks_read` 108,218,418 — cache hit ratio **99.67%**. (Unlike legacysql, `xact_rollback` ≫ client-visible `55P03` — the bulk are the engine's internal optimistic-concurrency retries (entity CAS / pipeline aborts), not lock-timeouts surfaced to the consumer.)
- **DLQ root cause:** all **25** are `SENZ0010 | Retry timeout exceeded` (`WORK_RETRY_TIMEOUT=90s`) on multi-entity lock lists (super-entity contention, e.g. 6 resolved entities at once) → consumer `REJECTING` → DLQ. Well-formed `TEST` records, not bad data; re-drivable, **0 silent loss** (25 rejections ↔ 25 DLQ, 1:1).
- **Errors (consumer logs, engine-stats JSON lines excluded):** `SzRetryTimeoutExceeded`/SENZ0010 **25** (→DLQ), **CORRUPTION_FOUND 0**, CRITICAL/FATAL **0**, `does not exist` **0**, `panic` **0**; `deadlock detected` **27**, `55P03` advisory-lock timeouts **300**; **ABANDONING reevaluation (non-convergence after 5 attempts) 553** — entity left `ENT_STATE` SET (heals on next touch); only **6** still flagged at capture (converges down).

### Comparison
Apples-to-apples with the first-v5 **legacysql** 25M (same build 5.0.0.26357, combined/advisory, `db.r6i.8xlarge`, single-host):

| Metric | legacysql (5.0.0.26357) | **This run (5.0.0.26357, distsql)** |
|---|---|---|
| Peak /s | 2,513 | **3,567** (+42%) |
| Avg /s | 1,835 | **2,572** (+40%) |
| Engine erpm | 110,859 | **154,996** (+40%) |
| Load time | 3 h 45 m | **2 h 41 m** (−1 h 04 m) |
| Redo tail | ~7 min | **~30 min** |
| Total | ~3 h 53 m | **~3 h 11 m** |
| Max combined tasks | 69 | **84** |
| `dsrc_record` | 25,000,000 | **24,999,975** (−25 DLQ) |
| Resolved entities | 21,123,818 (`res_ent`) | **21,124,135** (`entity`, +317) |
| Relationships | 12,071,953 (`res_relate`) | **11,786,297** (`relate`, −2.4%) |
| DLQ | 0 | **25** (SENZ0010 super-entity retry-timeout) |
| CORRUPTION_FOUND (real) | 0 | **0** |
| deadlocks | 21 | **27** |
| `55P03` (client-visible) | 2,084 | **300** (−86%) |
| `xact_rollback` | 2,105 | **112,350** (internal CAS/pipeline retries) |
| ABANDONING reevaluation | n/a | **553** (6 flagged @ capture) |
| `tup_inserted` | 1,497,848,296 | **1,061,152,313** (−29%) |
| read IOPS / write IOPS (Σ/min) | 1,822,090 / 109,419,233 | **1,789,229 / 66,137,241** (write −40%) |

**Summary.** On identical hardware and config, **distsql resolves 25M ~40% faster than legacysql** (avg 2,572 vs 1,835 rec/s; load 2 h 41 m vs 3 h 45 m) **while doing ~30% less write work** (tup_inserted −29%, write IOPS −40%) — the aggregate wide-`ENTITY` schema (12 tables vs 16, one row per entity) paying off in fewer tuple writes and index maintenance. Final entity/record counts match legacysql almost exactly (resolved entities +317; relationships −2.4%). Two behavioural differences stand out for the engine team: (1) distsql's concurrency model generates a large `xact_rollback` count (112,350) from **internal** optimistic-concurrency retries while surfacing **fewer** client-visible `55P03` lock-timeouts (300 vs 2,084); and (2) distsql hit **super-entity convergence stress** that legacysql did not — **553** reevaluations abandoned as non-converging (engine calls this "a defect in its own right") and **25** records rejected to the DLQ on 90 s super-entity lock-timeouts (legacysql: 0 and 0). No corruption, no fatal errors, no silent loss.

### Final metrics
#### SQS input queue
![SQS input metrics 1](images/sqs-input-metrics-1.jpg "SQS input metrics 1")
#### ECS — combined consumer
![Combined Consumer CPU Utilization](images/stream-loader-CPU-Utilization.jpg "Combined Consumer CPU Utilization")
![Combined Consumer Memory Utilization](images/stream-loader-Memory-Utilization.jpg "Combined Consumer Memory Utilization")
#### RDS writer — read IOPS **1,789,229** / write IOPS **66,137,241** (Σ per-minute, 195 min); `data/pg_stat_io.csv`, `data/pg_stat_statements.csv`
![Database metrics 1](images/database-metrics-core-1.jpg "Database metrics 1")
![Database metrics 2](images/database-metrics-core-2.jpg "Database metrics 2")
![Database metrics 3](images/database-metrics-core-3.jpg "Database metrics 3")
![Database metrics 4](images/database-metrics-core-4.jpg "Database metrics 4")
![Database metrics 5](images/database-metrics-core-5.jpg "Database metrics 5")
![Database metrics 6](images/database-metrics-core-6.jpg "Database metrics 6")
![Database metrics 7](images/database-metrics-core-7.jpg "Database metrics 7")
#### Logs `data/final-capture.txt`, `data/final-deltas.txt` · match-key distributions `data/match_key_ent.csv`, `data/match_key_rel.csv`
#### Errors `SENZ0010`/`SzRetryTimeoutExceeded` **25** (→DLQ, super-entity 90 s retry-timeout) · CORRUPTION_FOUND **0** real (0 raw) · `does not exist` **0** · `deadlock detected` **27** · `55P03` advisory-lock timeouts **300** · ABANDONING reevaluation (non-convergence) **553** (6 flagged @ capture) · CRITICAL/FATAL **0**
