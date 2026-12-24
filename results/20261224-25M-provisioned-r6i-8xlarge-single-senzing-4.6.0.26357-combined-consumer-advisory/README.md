# senzing-test-results-20261224-25M-provisioned-r6i-8xlarge-single-senzing-4.6.0.26357-combined-consumer-advisory

> **25M, single Aurora PG 17.5 `db.r6i.8xlarge`, advisory lock ON, Senzing 4.6.0.26357, combined load+redo driver**
> ([brianmacy/sz_queue_combined_consumer](https://github.com/brianmacy/sz_queue_combined_consumer), image `sz_sqs_combined_consumer-v4`,
> SQS binary) — the regular 25M run on the new **4.6.0-26357** build, combined driver as the standard. Redo share 20 %, 20 threads per task.
>
> 🎯 **Primary purpose:** new-build validation + perf comparison. Closest prior baseline:
> [20261223](../20261223-25M-provisioned-r6i-8xlarge-single-senzing-4.4.5.26357-combined-consumer-advisory/) (4.4.5.26357, same combined
> driver, same DB + settings). Build differs (4.4.5.26357 → **4.6.0.26357**); driver + all other settings identical, so this isolates the build.
>
> **RESULT: ✅ clean pass.** The 4.6.0 build validates clean — **DLQ 0, 0 orphans, `res_ent_active` 0 at capture, `sys_eval_queue` 0 (redo fully
> drained), 0 real CORRUPTION_FOUND, 0 `SzRetryTimeoutExceeded`/`SENZ0010`/CRITICAL/FATAL**. Avg **1,762/s** (baseline 1,836, −4.0 %), peak
> **2,408/s** (baseline 2,440, −1.3 %), load **3h 56m**, redo tail **~9 min**, total **~4h 05m**. Deadlocks **1,475** (baseline 1,442, +2.3 %) —
> the advisory abort-retry tradeoff, all resolved with no record loss. Two deltas to flag to the engine team: throughput ran slightly lower despite a
> **higher max task count (92 vs 58)** and a front-loaded profile (peak at 17:07, early), and the engine **self-repair counters were non-zero this run**
> (`repairedEntities`/`corruptionFixedEntities` > 0 in the stats stream, vs the baseline's 0) — benign here (0 DLQ, 0 orphans) but new.

## Contents
1. Overview
2. Caveats
3. Results (Observations / comparison / Final metrics)
4. Methods

## Overview
1. **Performed:** 2026-12-24. Stack **`perf-25m-460-26357`** (us-east-2, **writer in us-east-2b** — us-east-2a was out of `db.r6i.8xlarge`
   Aurora capacity, so all four subnets' AZ indices were flipped to land the DB + co-located compute in 2b). create 15:27:20 →
   **CREATE_COMPLETE 15:38:26 UTC**. Full pre-load: 3 producers exited with no restarts; SQS depth **25,000,002** / in-flight 0.
   `00-setup` + `10-baseline` captured (baseline 17:00:22 UTC). Consumers → 8 at **17:00:46 UTC** (t0; autoscaling min 0 / max 200).
   Engine load window (`dsrc_record`) **17:01:17 → 20:57:44 UTC** (236 min). Input queue empty **~20:57 UTC**; combined driver's in-process redo
   drained inline — consumer fleet CPU fell to idle (~0.24 %) by **~21:06 UTC**; `sys_eval_queue` 0, DB confirmed idle (no active client backends)
   by capture. **Peak combined-consumer tasks: 92.** Capture 21:23–21:26 UTC (`20-final`, `final-capture`).
2. **Senzing version:** **4.6.0-26357** (engine `apiVersion` 4.6.0.26357, confirmed in stats stream). Images pinned by DIGEST
   (verified 2026-12-24 via public ECR registry API):
   | Image | Digest |
   |---|---|
   | `sz_sqs_combined_consumer-v4:4.6.0-26357` (combined driver) | `sha256:3f54cbc63b1621ab0b63cbbac8a0c1dc61338607b7de6334731b12899a0edf8d` |
   | `senzingsdk-tools:4.6.0-26357` | `sha256:41fdc5a412e270aeb6599debf7be18f5c7d416611e26f73b38dcf90a8ba7bc29` |
   | `sshd:4.6.0-26357` | `sha256:dcd1f0a975f598a803d4e3f9e008d2b385d91e226291df0068aeac584271d90d` |
   | `sz_simple_redoer-v4` (NOT deployed; combined driver handles redo in-process) | 4.5.0 digest `sha256:7ea3458d91b72abd407c3ff6f5c957456cb3ae863684ebf3d5b85db07999b115` |

   **Deploy-time check (§1.5, verified):** running task `imageDigest`s matched the above; consumer task def = combined image, `StopTimeout` 30;
   engine config `ENTITY_LOCK_MODE: ADVISORY`, `SENZING_REDO_PERCENT` 20, `SENZING_THREADS_PER_PROCESS` 20; consumer held at 0/0 before t0;
   DB `db.r6i.8xlarge`, PG 17.5.
3. **Instructions:** repo root README + `docs/performance-test-runbook.md`; exact CFT copy in this dir.
4. **Template:** [`cloudformationAuroraProvisionedSingleDB-combined.yaml`](./cloudformationAuroraProvisionedSingleDB-combined.yaml) with
   `RecordMax=25M`, `DatabaseInstanceClass=db.r6i.8xlarge`, `CombinedRedoPercent=20`, `CombinedThreadsPerProcess=20`,
   `EnableEntityLockModeAdvisory=true`. License: 100M Advanced-Features (covers 25M).

## Caveats
- Build differs from the 20261223 baseline (4.4.5.26357 → 4.6.0.26357); driver + all other settings identical, so this isolates the build.
- **AZ moved to us-east-2b** (capacity-forced). Same instance class + PG version; AZ change is not expected to affect single-writer perf, noted for completeness.
- **Throughput slightly lower on more tasks:** avg −4.0 % / peak −1.3 % vs baseline while the autoscaler used **92** max tasks (baseline 58), and the
  profile was front-loaded (peak 2,408/s in the 17:07 bucket, 6 min after t0, then declining) rather than late-peaking. Net per-task efficiency dipped
  as the dataset/contention grew — worth a glance, within run-to-run timing variance.
- **Engine self-repair counters non-zero this run:** the periodic `Engine stats:` JSON shows `repairedEntities` and `corruptionFixedEntities` > 0
  (baseline reported 0). Benign — **0 DLQ, 0 OKEY-orphans, `res_ent_active` 0** — i.e. the engine self-healed transient inconsistencies under advisory
  contention with no record loss, but it's a new signal vs 4.4.5. Flag to the engine team; exact run totals can be summed from the stats stream on request.
- **Deadlocks:** `pg_stat_database.deadlocks` = **1,475** = `xact_rollback` = consumer-log `deadlock` lines (1,475, all three agree exactly → every
  rollback was a deadlock-abort, no other failures). All resolved via abort-retry: 0 DLQ, 0 orphans. Comparable to the baseline's 1,442 (+2.3 %).

## Results
### Observations
Inserts per minute from `data/dsrc_record.csv`; counts/erpm from `data/final-capture.txt`; deltas from `data/final-deltas.txt`.
- **Peak:** **2,408** /second (144,469 inserts in the 17:07 bucket)
- **Average over run:** **1,762** /second (erpm **105,728.56**/min; engine load window 03:56:27.27 over 25,000,000)
- **Load time (consumers start → input queue empty):** **3h 56m** (17:01 → 20:57 UTC) · **Redo tail:** **~9 min** (→ ~21:06 UTC, fleet idle)
- **Total (consumers start → all redo done):** **~4h 05m**
- **Records in dead-letter queue:** **0** · **Records loaded (`dsrc_record`):** **25,000,000**
- **Total read IOPS / write IOPS (writer, Σ per-minute from CloudWatch):** **1,890,767** / **112,936,713** (reads ~nil — fully cached) · **Max combined-consumer tasks:** **92**
- **Integrity (clean):** `obs_ent` = `res_ent_okey` = **24,999,937** (**0 OKEY-orphans**); `res_ent` **21,149,380**; `res_relate` **11,419,578**;
  `res_ent_active` @ capture **0**; `sys_eval_queue` **0** (redo fully drained).
- **DB counters (`pg_stat_database` deltas, G2):** `deadlocks` **1,475** (= `xact_rollback` — all deadlock-aborts), `xact_commit` **1,282,170,816**,
  `tup_inserted` 1,503,854,677, `tup_updated` 220,064,213, `tup_deleted` 38,645,317, `blks_hit` **35,365,885,152** (35.37B), `blks_read` **113,104,718**
  — cache hit ratio **99.68 %**. (`pg_stat_io` client-backend normal: 89.6M reads, 35.1B hits.)
- **Errors (consumer logs, engine-stats JSON lines excluded):** `SzRetryTimeoutExceeded` **0**, `SENZ0010` **0**, `value too long` **0**,
  **CORRUPTION_FOUND 0** (34 raw hits are all the stats-JSON counter key, not incidents), CRITICAL/FATAL **0**; `deadlock` **1,475** (all abort-retry resolved).

### Comparison
| Metric | 20261223 (4.4.5.26357, combined) | **This run (4.6.0.26357, combined)** |
|---|---|---|
| Peak /s | 2,440 | **2,408** (−1.3 %) |
| Avg /s | 1,836 | **1,762** (−4.0 %) |
| Load time | 3 h 47 m | **3 h 56 m** |
| Redo tail | ~12 min | **~9 min** |
| Total | ~4 h 1 m | **~4 h 05 m** |
| DLQ | 0 | **0** |
| OKEY-orphans | 0 | **0** |
| CORRUPTION_FOUND (real) | 0 | **0** |
| deadlocks (`pg_stat_database`) | 1,442 | **1,475** (+2.3 %; all resolved) |
| `res_ent_active` @ capture | 1 | **0** |
| `res_ent` | 21,110,382 | **21,149,380** |
| `res_relate` | 12,005,490 | **11,419,578** |
| Max combined tasks | 58 | **92** |
| self-repair counters | 0 | **> 0 (new)** |

The build is a clean pass: it tracks the baseline on timing (load +9 min, redo tail −3 min), is cleaner post-run (`res_ent_active` 0 vs 1), and
stays within noise on deadlocks. The two things to watch are the slightly lower throughput on a higher max-task count and the newly non-zero
engine self-repair counters.

### Final metrics
#### SQS input queue
![SQS input metrics 1](images/sqs-input-metrics-1.jpg "SQS input metrics 1")
#### ECS — combined consumer
![Combined Consumer CPU Utilization](images/stream-loader-CPU-Utilization.jpg "Combined Consumer CPU Utilization")
![Combined Consumer Memory Utilization](images/stream-loader-Memory-Utilization.jpg "Combined Consumer Memory Utilization")
#### RDS writer — read IOPS **1,890,767** / write IOPS **112,936,713** (Σ per-minute); `data/pg_stat_io.csv`, `data/pg_stat_statements.csv`
![Database metrics 1](images/database-metrics-core-1.jpg "Database metrics 1")
![Database metrics 2](images/database-metrics-core-2.jpg "Database metrics 2")
![Database metrics 3](images/database-metrics-core-3.jpg "Database metrics 3")
![Database metrics 4](images/database-metrics-core-4.jpg "Database metrics 4")
![Database metrics 5](images/database-metrics-core-5.jpg "Database metrics 5")
![Database metrics 6](images/database-metrics-core-6.jpg "Database metrics 6")
![Database metrics 7](images/database-metrics-core-7.jpg "Database metrics 7")
#### Logs `data/final-capture.txt`, `data/final-deltas.txt` · match-key distributions `data/match_key_ent.csv`, `data/match_key_rel.csv`
#### Errors `SzRetryTimeoutExceeded` 0 · `SENZ0010` 0 · CORRUPTION_FOUND 0 real · `value too long` 0 · deadlock 1,475 · CRITICAL/FATAL 0

## Methods
Per `docs/performance-test-runbook.md` and `scripts/aurora-pg/`: §1.5 pre-load verify (image digests + `ENTITY_LOCK_MODE: ADVISORY` +
combined `StopTimeout`) → full preload (producers exit, SQS depth 25,000,002) BEFORE consumers → `00-setup` → `10-baseline` → consumers → 8 →
input empty → in-process redo drains (consumer fleet idle, `sys_eval_queue` 0) → `20-final` → `final-capture`. Redo tail = input queue empty →
consumer fleet idle. IOPS = Σ per-minute Read/WriteIOPS from CloudWatch AWS/RDS (Average stat, period 60, summed — no ×60) over the writer
`...rdsdbinstancecore1...`. Error counts from CloudWatch Logs Insights over `/senzing/perf-prov/perf-25m-460-26357` (engine-stats JSON lines
excluded so counter-key names don't inflate event counts; the 34 raw `CORRUPTION_FOUND` hits were all `Engine stats:` JSON and verified non-incident).
