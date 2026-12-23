# senzing-test-results-20261223-25M-provisioned-r6i-8xlarge-single-senzing-4.4.5.26357-combined-consumer-advisory

> **25M, single Aurora PG 17.5 `db.r6i.8xlarge`, advisory lock ON, Senzing 4.4.5.26357, combined load+redo driver**
> ([brianmacy/sz_queue_combined_consumer](https://github.com/brianmacy/sz_queue_combined_consumer), image `sz_sqs_combined_consumer-v4`,
> SQS binary) — the regular 25M run on the new **4.4.5-26357** build, now using the combined driver as the standard going forward
> (Ron, 2026-12-23). Redo share 20 %, 20 threads per task.
>
> 🎯 **Primary purpose:** new-build validation + perf comparison. Closest prior baseline:
> [20261020](../20261020-25M-provisioned-r6i-8xlarge-single-senzing-4.5.0.26288-combined-consumer-advisory/) (4.5.0.26288, same combined
> driver, same DB + settings). Build differs (4.5.0.26288 → **4.4.5.26357**); driver + all other settings identical, so this isolates the build.
>
> **RESULT: ✅ clean pass.** The new 4.4.5 build tracks the baseline on throughput and timing with **DLQ 0, 0 orphans, `validate` 0/0, and
> 0 real CORRUPTION_FOUND events**. Avg 1,836/s (baseline 1,848), peak 2,440/s (baseline 2,423), load 3h 47m, redo tail ~12 min, total ~4h 1m.
> `res_ent_active` at capture = **1** (baseline 3,775 — markedly quieter). The one notable delta is deadlock churn: `pg_stat_database.deadlocks`
> **1,442 vs the baseline's 909 (+59 %)** — the advisory abort-retry tradeoff, all resolved with no record loss (worth a flag to the engine team).

## Contents
1. Overview
2. Caveats
3. Results (Observations / comparison / Final metrics)
4. Methods

## Overview
1. **Performed:** 2026-12-23. Stack **`perf-25m-445-26357`** (us-east-2, writer in us-east-2a). create 15:33 → **CREATE_COMPLETE 15:45:47 UTC**.
   Full pre-load: 3 producers exited **17:14:36 UTC**, no restarts; SQS `NumberOfMessagesSent` = **25,000,000** (depth 25,000,000 / in-flight 0).
   `00-setup` + `10-baseline` captured. Consumers → 8 at **17:35:21 UTC** (t0; autoscaling max 200). `dsrc_record` insert window
   **17:35:52 → 21:22:48 UTC** (228 min buckets). Input queue empty **21:23:58 UTC**; combined driver flipped all workers to redo;
   `sys_eval_queue` 0 (drain-check gates `active_client_backends=0` + `sys_eval_queue_has_rows=f`) at **21:36:06 UTC**. Capture 21:45 UTC
   (`20-final`, `validate`, `exports`, `final-capture`).
2. **Senzing version:** **4.4.5-26357**. Images pinned by DIGEST (verified 2026-12-23 via public ECR registry API):
   | Image | Digest |
   |---|---|
   | `sz_sqs_combined_consumer-v4:4.4.5-26357` (combined driver) | `sha256:e60b2c786dfdfcae88da7558ba25013202ed5d9ddeb67a67051c7d125c699b31` |
   | `senzingsdk-tools:4.4.5-26357` | `sha256:692a25a332344146401d4f052bdbdb5507cf743d41a30f825cc03b9b84d80f54` |
   | `sshd:4.4.5-26357` | `sha256:a271f9262f3f2fa811a0a13e45823d209a724931cd0ad50e0f49e263d06b1254` |
   | `sz_simple_redoer-v4:4.4.5-26357` (not deployed; version-output only) | `sha256:e93f8ccd65e850a72d42d28ad2b45aae56d1c34c8305f9e74ddbddf8992b3925` |

   **Deploy-time check (§1.5):** running task `imageDigest`s matched the above; consumer task def = combined image, `StopTimeout` 30;
   engine config `ENTITY_LOCK_MODE: ADVISORY`, `SENZING_REDO_PERCENT` 20; DB `db.r6i.8xlarge`, PG 17.5. engine `apiVersion` 4.4.5.26357.
3. **Instructions:** repo root README + `docs/performance-test-runbook.md`; exact CFT copy in this dir.
4. **Template:** [`cloudformationAuroraProvisionedSingleDB-combined.yaml`](./cloudformationAuroraProvisionedSingleDB-combined.yaml) with
   `RecordMax=25M`, `DatabaseInstanceClass=db.r6i.8xlarge`, `CombinedRedoPercent=20`, `CombinedThreadsPerProcess=20`,
   `EnableEntityLockModeAdvisory=true`. License: 100M Advanced-Features (covers 25M).

## Caveats
- Build differs from the 20261020 baseline (4.5.0.26288 → 4.4.5.26357); driver + all other settings identical, so this isolates the build.
- **Deadlocks higher than baseline (same source, comparable):** `pg_stat_database.deadlocks` = **1,442** vs the baseline's **909** (+59 %) —
  both the PG counter, directly comparable. The consumer-log "deadlock" count agrees exactly (1,442 = `xact_rollback`; every rollback was a
  deadlock-abort, no other failures), so there's no overcount. The RDS CloudWatch `Deadlocks` metric is unreliable for totals (it summed to ~24) —
  `pg_stat_database` is authoritative. All deadlocks resolved via abort-retry: **0 DLQ, 0 orphans, `validate` 0/0**. Flag the +59 % to the engine team.

## Results
### Observations
Inserts per second (from `data/dsrc_record.csv`; cross-checked vs the erpm query):
- **Peak:** **2,440** /second (146,414 inserts in the 21:21 bucket)
- **Average over run:** **1,836** /second (erpm **110,167**/min; engine load window 03:46:55.71 over 25,000,000)
- **Load time (consumers start → input queue empty):** **3h 47m** (17:35 → 21:23 UTC) · **Redo tail:** **~12 min** (→ 21:36)
- **Total (consumers start → all redo done):** **~4h 1m**
- **Records in dead-letter queue:** **0** · **Records loaded (`dsrc_record`):** **25,000,000**
- **Total read IOPS / write IOPS (writer, Σ per-minute):** **1,992,349** / **114,202,466** (reads ~nil — fully cached) · **Max combined-consumer tasks:** **58**
- **Integrity (clean):** `validate` **0 / 0**; `obs_ent` = `res_ent_okey` = **24,999,937** (0 orphans); `res_ent` 21,110,382; `res_relate` 12,005,490;
  `res_ent_active` @ capture **1**; dead tuples 1,357,182.
- **DB counters (`pg_stat_database`, G2):** `deadlocks` **1,442** (= `xact_rollback` — all deadlock-aborts, no other rollbacks),
  `xact_commit` 1,282,732,496, `blks_hit` 35,692,380,832 (35.7B), `blks_read` 120,142,685 — cache hit ratio **99.66 %**.
- **Errors (consumer logs, engine-stats lines excluded):** `SzRetryTimeoutExceeded` **0**, `SENZ0010` **0**, `value too long` **0**,
  **CORRUPTION_FOUND 0** (real events — the stats-JSON counter key is not an incident), CRITICAL/FATAL **0**; `deadlock` **1,442** (all abort-retry
  resolved); `ERR:` 3,073 lines (dominated by the deadlock-retry noise). Per-task contention counters (governor/dataLatch/obsEnt/resEnt) all 0;
  `repairedEntities` 0, `corruptionFixedEntities` 0, `abandonedObsReDrivenOnRetry` 0.

### Comparison
| Metric | 20261020 (4.5.0.26288, combined) | **This run (4.4.5.26357, combined)** |
|---|---|---|
| Peak /s | 2,423 | **2,440** |
| Avg /s | 1,848 | **1,836** (−0.6 %) |
| Load time | 3 h 45 m | **3 h 47 m** |
| Redo tail | ~12 min | **~12 min** |
| Total | ~3 h 58 m | **~4 h 1 m** |
| DLQ | 0 | **0** |
| OKEY-orphans | 0 | **0** |
| `validate` | 0 / 0 | **0 / 0** |
| CORRUPTION_FOUND | n/r | **0** |
| deadlocks (`pg_stat_database`) | 909 | **1,442** (+59 %; all resolved) |
| `res_ent_active` @ capture | 3,775 | **1** |
| Max combined tasks | 52–54 | **58** |

The build tracks the baseline within noise on every throughput/timing metric, and is cleaner on post-run active entities. No regression.

### Final metrics
#### SQS input queue
![SQS input metrics 1](images/sqs-input-metrics-1.jpg "SQS input metrics 1")
#### ECS — combined consumer
![Combined Consumer CPU Utilization](images/stream-loader-CPU-Utilization.jpg "Combined Consumer CPU Utilization")
![Combined Consumer Memory Utilization](images/stream-loader-Memory-Utilization.jpg "Combined Consumer Memory Utilization")
#### RDS writer — read IOPS **1,992,349** / write IOPS **114,202,466** (Σ per-minute); `data/pg_stat_io.csv` (client-backend normal: 92.4M reads, 35.3B hits), `data/pg_stat_statements.csv`
![Database metrics 1](images/database-metrics-core-1.jpg "Database metrics 1")
![Database metrics 2](images/database-metrics-core-2.jpg "Database metrics 2")
![Database metrics 3](images/database-metrics-core-3.jpg "Database metrics 3")
![Database metrics 4](images/database-metrics-core-4.jpg "Database metrics 4")
![Database metrics 5](images/database-metrics-core-5.jpg "Database metrics 5")
![Database metrics 6](images/database-metrics-core-6.jpg "Database metrics 6")
![Database metrics 7](images/database-metrics-core-7.jpg "Database metrics 7")
#### Logs `data/final-capture.txt` · match-key distributions `data/match_key_ent.csv`, `data/match_key_rel.csv`
#### Errors `SzRetryTimeoutExceeded` 0 · `SENZ0010` 0 · CORRUPTION_FOUND 0 · `value too long` 0 · deadlock 1,442 · CRITICAL/FATAL 0

## Methods
Per `docs/performance-test-runbook.md` and `scripts/aurora-pg/`: §1.5 pre-load verify (image digests + `ENTITY_LOCK_MODE: ADVISORY` +
combined `StopTimeout`) → full preload (producers exit, SQS sent = 25,000,000) BEFORE consumers → `00-setup` → `10-baseline` → consumers → 8 →
input empty + `sys_eval_queue` 0 → `drain-check` (gates `active_client_backends=0`, `sys_eval_queue_has_rows=f`) → `20-final` → `validate` →
`exports` → `final-capture`. Redo tail = input queue empty → `sys_eval_queue` 0. IOPS = Σ per-minute Read/WriteIOPS from CloudWatch AWS/RDS
(Average stat, period 60, summed — no ×60). Error counts from CloudWatch Logs Insights over `/senzing/perf-prov/perf-25m-445-26357`
(engine-stats JSON lines excluded so counter-key names don't inflate event counts).
