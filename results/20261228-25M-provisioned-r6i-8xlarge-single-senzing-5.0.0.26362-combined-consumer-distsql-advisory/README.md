# senzing-test-results-20261228-25M-provisioned-r6i-8xlarge-single-senzing-5.0.0.26362-combined-consumer-distsql-advisory

> ✅ **COMPLETE — 2026-12-28, stack `perf-25m-v5-distsql`.** distsql 25M **re-run on build 5.0.0.26362**, which includes engine
> **PR #3220 / GDEV-5465** ("Abandoned reevaluations keep their flag; generic redos start at the first attempt"). Apples-to-apples with the
> [first distsql run](../20261225-25M-provisioned-r6i-8xlarge-single-senzing-5.0.0.26357-combined-consumer-distsql-advisory/) (build 5.0.0.26357,
> same 25M / combined / advisory / `db.r6i.8xlarge`, same driver commit `82ca2b3f`). **Only the engine changed (26357 → 26362).**
>
> **Why this run:** the first distsql run flagged **553 abandoned (non-converging) reevaluations** and **25 super-entity DLQ retry-timeouts**; its
> consumer logs were lost at teardown. Brian (engine) traced the abandonments to two bugs — an abandoned entity's flag cleared as if reevaluated,
> and entities abandoned without ever being tried — fixed in #3220 (in their 2M load, no redo got past the first attempt with it). This run exists
> to (1) see whether #3220 collapses the 553 abandonments, (2) re-observe the 25 DLQ records, and (3) **capture the FULL consumer logs** for Brian.
>
> **RESULT: both symptoms are gone.** **0 ABANDONING reevaluations** (was 553) and **0 DLQ records** (was 25), at equal integrity and throughput.
> Full consumer logs captured. The one residual to eyeball: **5 entities with `ent_state<>0`** at capture while the redo queue is drained — see
> `data/CAPTURE-for-brian-pr3220.md`.
>
> **Key operational change vs the first run:** `LogsLogGroupMain` is now `DeletionPolicy: Retain` (was `Delete`) so the consumer logs survived
> teardown. Full logs exported to `data/consumer-logs-26362.txt.gz` (all 77 consumer streams) before teardown; retained log group deleted by hand afterward.
>
> **Build/run facts:**
> - ✅ **Build 5.0.0.26362** contains #3220 (merged into senzing/g2 SenzingV5, commit `5671dd22`, 2026-12-27 17:01:50Z; build 26361 was the first to include it, 26362 current).
> - ✅ **3 images rebuilt + pushed to private ECR** (perf acct 511635769224 / us-east-2): runtime `@sha256:6cfa053b…`, tools `@sha256:323c0488…`, driver `sz_sqs_combined_consumer-v5 @sha256:c886db7a…`. Driver = same commit as the 26357 run (only the engine .deb changed).
> - ✅ **CFT** `cloudformationAuroraProvisionedSingleDB-combined-v5-distsql.yaml` (26362 digests; `distsql+postgresql://` scheme; log group Retain; cfn-lint clean).
> - ✅ **Init clean** — distsql aggregate schema psql-applied → `sz_setup_config --auto` → `Configuration successfully added`.
> - ✅ **Baseline** (Ron, idle DB, pre-consumers). ✅ **Consumers seeded** after baseline. ✅ **apiVersion 5.0.0.26362 confirmed under load** (`"writePool":{"kind":"distsql"}`).

> **25M, single Aurora PG `db.r6i.8xlarge`, advisory lock ON, Senzing 5.0.0.26362 (v5/G8, incl. #3220), combined driver, STORE = distsql, single-host (no read offload).**

## Purpose
Re-run the first distsql 25M on the #3220 build to confirm the abandoned-reevaluation fix under production-scale load, and to deliver Brian the
full consumer-log evidence the first run couldn't (logs were deleted with the stack). The store-port physics (distsql vs legacysql) were already
established by the first run; this is an **engine-fix regression check + log-capture run**, not a new store-port comparison.

## What was captured for Brian (the deliverable)
In `data/` (log group was retained so nothing was lost) — see **`data/CAPTURE-for-brian-pr3220.md`** for the full write-up + reproducing queries:
1. **ABANDONING-reevaluation lines: 0** (full-run scan of all 77 consumer streams) — collapsed from 553.
2. **Redo behavior:** 25,969 redo / 7,260 reevaluation log lines, all resolved; `sys_eval_queue=0` at end; ~6.54M redos processed, none abandoned.
3. **DLQ: 0** — `NumberOfMessagesSent` emitted no datapoints all run; the 77 `dead-letter` log hits are startup URL logging, not rejects.
4. **apiVersion `5.0.0.26362`** confirmed in every engine-stats line (7,331 lines), `writePool.kind="distsql"`.
5. **`data/consumer-logs-26362.txt.gz`** — full consumer logs, all 77 streams, 20:06:09Z→00:34:38Z, for independent verification.

## Results

### Observations
_Method matches the first distsql / legacysql / 4.6 runs: inserts/min from `data/dsrc_record.csv`; counts/erpm from `data/final-capture.txt`; deltas from `data/final-deltas.txt`; IOPS Σ-per-minute from CloudWatch `ReadIOPS`/`WriteIOPS` on the writer._
- **Store port:** distsql confirmed — `writePool.kind="distsql"`, 12 aggregate tables, engine `apiVersion 5.0.0.26362`.
- **Peak:** 3,924 /second.
- **Average over run:** 2,441 /second (engine erpm 146,492).
- **Load time (consumers start → input empty):** 2 h 50 m (20:06:09→22:56:49Z) · **Redo tail:** ~10 min (engine idle by ~23:07; `sys_eval_queue=0`).
- **Records in dead-letter queue:** 0 · **Records loaded (`dsrc_record`):** 25,000,000.
- **Total read/write IOPS (writer, Σ per-minute):** 2,324,620 / 66,650,733 · **Max combined-consumer tasks:** 77.
- **Integrity:** `obs` 24,999,937; `entity` 21,124,120; `relate` 11,762,041; `entity_active` (ENT_STATE≠0) @ capture **5**; `validate-distsql.sql` q1/q2 **0 / 0 rows**.
- **DB counters (`pg_stat_database` deltas):** `deadlocks` 11, `xact_rollback` 15,733, `tup_inserted` 1,061,134,505, cache hit ratio 99.67%.
- **★ ABANDONING reevaluation (the #3220 headline):** **0** — vs 553 on 26357. **Collapse = fix confirmed at scale.**
- **★ DLQ root cause:** **0** — vs 25 SENZ0010 super-entity retry-timeouts on 26357. **Gone.**
- **Errors (consumer logs, engine-stats lines excluded):** SENZ0010 **0**, CORRUPTION_FOUND **0**, deadlock 11, 55P03 236, CRITICAL/FATAL 0 (365 ERROR lines = the retryable 55P03+deadlock statement-cancels; 3 WARN = benign shutdown).

### Comparison
Apples-to-apples with the **first distsql** 25M (build 5.0.0.26357, same driver/config); the only variable is the engine build (#3220).

| Metric | first distsql (26357) | **This run (26362, incl. #3220)** |
|---|---|---|
| Peak /s | 3,567 | **3,924** |
| Avg /s | 2,572 | 2,441 |
| Engine erpm | 154,996 | 146,492 |
| Load time | 2 h 41 m | 2 h 50 m |
| Redo tail | ~30 min | **~10 min** |
| `dsrc_record` | 24,999,975 | 25,000,000 |
| Resolved entities (`entity`) | 21,124,135 | 21,124,120 |
| Relationships (`relate`) | 11,786,297 | 11,762,041 |
| DLQ | 25 | **0** |
| **ABANDONING reevaluation** | **553** (6 flagged @ capture) | **0** (5 flagged @ capture) |
| deadlocks | 27 | 11 |
| `55P03` (client-visible) | 300 | 236 |
| `xact_rollback` | 112,350 | **15,733** |
| `tup_inserted` | 1,061,152,313 | 1,061,134,505 |
| read IOPS / write IOPS (Σ/min) | 1,789,229 / 66,137,241 | 2,324,620 / 66,650,733 |

**Summary.** **PR #3220 lands the fix at 25M scale.** The 553 abandoned reevaluations and all 25 super-entity DLQ retry-timeouts of the first
distsql run drop to **0 / 0**, with identical record/entity/relationship counts and clean integrity checks (both validate-distsql queries 0 rows).
Transaction churn improved markedly — `xact_rollback` fell 7× (112,350 → 15,733), deadlocks 27 → 11, 55P03 300 → 236, and the redo tail shortened
(~30 → ~10 min). Throughput is within run-to-run variance (avg 2,441 vs 2,572 /s, ~5% lower; peak actually higher at 3,924 vs 3,567); writes are
essentially identical (66.65M vs 66.14M Σ/min) while read IOPS ran ~30% higher (2.32M vs 1.79M Σ/min) — no write-side regression. One residual to
watch: **5 entities with `ent_state<>0`** at end-of-run while the redo queue is drained (down from 6 on 26357); tiny and nothing abandoned, but
flagged for Brian since `ENT_STATE` handling is the #3220 code path. Full consumer logs delivered (`data/consumer-logs-26362.txt.gz`).

### Final metrics
#### SQS input queue
![SQS input metrics 1](images/sqs-input-metrics-1.jpg "SQS input metrics 1")
#### ECS — combined consumer
![Combined Consumer CPU Utilization](images/stream-loader-CPU-Utilization.jpg "Combined Consumer CPU Utilization")
![Combined Consumer Memory Utilization](images/stream-loader-Memory-Utilization.jpg "Combined Consumer Memory Utilization")
#### RDS writer — read IOPS **2,324,620** / write IOPS **66,650,733** (Σ per-minute); `data/pg_stat_io.csv`, `data/pg_stat_statements.csv`
![Database metrics 1](images/database-metrics-core-1.jpg "Database metrics 1")
![Database metrics 2](images/database-metrics-core-2.jpg "Database metrics 2")
![Database metrics 3](images/database-metrics-core-3.jpg "Database metrics 3")
![Database metrics 4](images/database-metrics-core-4.jpg "Database metrics 4")
![Database metrics 5](images/database-metrics-core-5.jpg "Database metrics 5")
![Database metrics 6](images/database-metrics-core-6.jpg "Database metrics 6")
![Database metrics 7](images/database-metrics-core-7.jpg "Database metrics 7")
#### Logs `data/final-capture.txt`, `data/final-deltas.txt` · Brian capture `data/CAPTURE-for-brian-pr3220.md` + full logs `data/consumer-logs-26362.txt.gz` · match-key distributions `data/match_key_ent.csv`, `data/match_key_rel.csv`
#### Errors 0 SENZ0010 · 0 CORRUPTION · 0 DLQ · 11 deadlock · 236 55P03 (all retried, 0 loss)
