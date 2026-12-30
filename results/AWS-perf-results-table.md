20261230  --  25M distsql READ-OFFLOAD run 1 on 5.0.0.26364 (engine PR #3271 / GDEV-5432) vs writer-only distsql 5.0.0.26362: read-offload works on Aurora
======================================================================================================================
Build:                          |  5.0.0.26362   |  5.0.0.26364   |
Store port:                     |    distsql     |  distsql +RO   |
Driver:                         | combined (20%) | combined (20%) |
Number of records:              |      25 M      |      25 M      |
Peak:                           |      3924      |      4015      |
Average over entire run:        |    2441 (*)    |    3060 (*)    |
Time to load:                   |   2.84 hours   |   2.27 hours   |
Redo tail after input empty:    |    ~10 min     |    ~22 min     |
Total (start -> redo empty):    |  ~3.00 hours   |  ~2.64 hours   |
Records in dead-letter queue:   |       0        |       0        |
Unresolved (orphans):           |       0        |       0        |
Total Billed read RW IOPS:      |   2,324,620    |  496,888 (W)   |
Total Billed write IOPS:        |   66,650,733   |   64,812,088   |
Max loader / redoer tasks:      |  77 combined   |  112 combined  |
Notes:                          | db.r6i.8xlarge | db.r6i.8xlarge |
                                | advisory lock  | advisory lock  |
                                | read-offld OFF | READ-OFFLD ON  |
                                | distsql #3220  | #3271 GDEV5432 |
======================================================================================================================
(*) the combined pool also ran redo during the load (effective share ~0.19), so its add rate is lower and its load phase longer.
(W) writer read IOPS; the two Aurora readers ADDITIONALLY served 258,308 Sigma/min (Core1 127,788 + Core3 130,520), zero writes --
    so writer read IOPS fell -79% as reads moved off the writer to the replicas.
GDEV-5432 MAKES DISTSQL READ-OFFLOAD WORK ON AURORA. The 26362 read-offload attempt crash-looped every consumer (SENZ1001 on the pre-PG10
pg_last_xlog_receive_location lag probe); 26364 (distsql+aurorapostgresql:// scheme, Aurora CLUSTER endpoint alone, 2 steady readers) ran
clean. replicaReadsServed 145,528,000, replicaReadsLagGated 9,500 (~0.0065%), standbyVerdict "standby" throughout, 0 crashes, 0
standby/lag-check warning lines. Integrity clean: validate-distsql q1/q2 = 0/0, dsrc_record 25,000,000, obs 24,999,937, entity 21,124,363,
relate 11,875,693, sys_eval_queue 0. I/O SHIFT (the clean, attributable result): writer read IOPS -79% (2,324,620 -> 496,888 Sigma/min)
while the two readers took 258,308 Sigma/min, balanced (127,788 / 130,520), zero writes; writer write IOPS ~unchanged (66.65M -> 64.81M) --
no write-side regression. lagcheck non-master role: writer 0 / reader 129ms from aurora_replica_status(), no permission error. Throughput
FASTER (avg 3,060 vs 2,441, +25%; peak 4,015 vs 3,924) BUT the engine build also changed (26362->26364), so NOT attributed to read-offload
alone. TWO RESIDUALS flagged to Brian (both zero-loss): entity ENT_STATE<>0 at capture 5 -> 22; transaction churn up (db.deadlocks 11 -> 42,
xact_rollback 15,733 -> 83,219, all retried). CORRUPTION_FOUND 0, SENZ0010 0, CRITICAL/FATAL 0; 55P03 795; cache hit 99.69%. apiVersion
5.0.0.26364, writePool.kind=distsql. Run 2 (add/remove reader + failover) next.
  Full detail: results/20261230-25M-provisioned-r6i-8xlarge-single-senzing-5.0.0.26364-combined-consumer-distsql-readoffload-advisory/.


20261228  --  25M distsql RE-RUN on 5.0.0.26362 (engine PR #3220 / GDEV-5465) vs the 20261226 distsql 5.0.0.26357 run: abandoned-reeval fix
======================================================================================================================
Build:                          |  5.0.0.26357   |  5.0.0.26362   |
Store port:                     |  distsql       |  distsql #3220 |
Driver:                         | combined (20%) | combined (20%) |
Number of records:              |    25 M        |    25 M        |
Peak:                           |  3567          |  3924          |
Average over entire run:        |  2572 (*)      |  2441 (*)      |
Time to load:                   |     2.69 hours |     2.84 hours |
Redo tail after input empty:    |    ~30 min     |    ~10 min     |
Total (start -> redo empty):    |    ~3.19 hours |    ~3.00 hours |
Records in dead-letter queue:   |    25          |     0          |
Unresolved (orphans):           |     0          |     0          |
Total Billed read RW IOPS:      |   1,789,229    |   2,324,620    |
Total Billed write IOPS:        |  66,137,241    |  66,650,733    |
Max loader / redoer tasks:      |   84 combined  |   77 combined  |
Notes:                          | db.r6i.8xlarge | db.r6i.8xlarge |
                                | advisory lock  | advisory lock  |
                                | v5/G8 distsql  | + engine #3220 |
======================================================================================================================
(*) the combined pool also ran redo during the load (effective share ~0.19), so its add rate is lower and its load phase longer.
PR #3220 (GDEV-5465) LANDS THE FIX AT SCALE. The first distsql run's two engine flags are GONE: ABANDONING reevaluations 553 -> 0, and the
25 super-entity DLQ retry-timeouts (SENZ0010) -> 0. Equal integrity: validate-distsql q1/q2 = 0/0, dsrc_record 25,000,000, entity 21,124,120
(26357: 21,124,135), relate 11,762,041 (11,786,297). Transaction churn dropped sharply: xact_rollback 112,350 -> 15,733 (7x), db.deadlocks
27 -> 11, client-visible 55P03 300 -> 236; redo tail shortened ~30 -> ~10 min; ~6.54M redos processed, none abandoned; sys_eval_queue 0.
CORRUPTION_FOUND 0, CRITICAL/FATAL 0, SENZ0010 0; cache hit 99.67%. Throughput within run-to-run variance (avg 2,441 vs 2,572, -5%; peak
HIGHER 3,924 vs 3,567); writes essentially identical (66.65M vs 66.14M Sigma/min) while read IOPS ran ~30% higher (2.32M vs 1.79M). ONE
RESIDUAL to watch (flagged to Brian): 5 entities with ENT_STATE<>0 at capture (26357: 6) while the redo queue is drained -- tiny, nothing
abandoned, but ENT_STATE handling is the #3220 code path. Same driver commit 82ca2b3f as 26357 (only the engine .deb changed); apiVersion
5.0.0.26362 confirmed under load, writePool.kind=distsql. Full consumer logs captured this time (log group DeletionPolicy Retain):
data/consumer-logs-26362.txt.gz + data/CAPTURE-for-brian-pr3220.md.
  Full detail: results/20261228-25M-provisioned-r6i-8xlarge-single-senzing-5.0.0.26362-combined-consumer-distsql-advisory/.


20261225/26  --  FIRST v5 (G8 / 5.0.0.26357) 25M single DB: legacysql vs distsql store ports, COMBINED driver, vs 4.5 (4.5.0.26288) / 4.6 (4.6.0.26357)
======================================================================================================================
Build:                          |  4.5.0.26288   |  4.6.0.26357   |  5.0.0.26357   |  5.0.0.26357   |
Store port:                     |  (normalized)  |  (normalized)  |  legacysql     |  distsql       |
Driver:                         | combined (20%) | combined (20%) | combined (20%) | combined (20%) |
Number of records:              |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2423          |  2408          |  2513          |  3567          |
Average over entire run:        |  1848 (*)      |  1762 (*)      |  1835 (*)      |  2572 (*)      |
Time to load:                   |     3.76 hours |     3.94 hours |     3.76 hours |     2.69 hours |
Redo tail after input empty:    |    ~12 min     |    ~9 min      |    ~7 min      |    ~30 min     |
Total (start -> redo empty):    |    ~3.97 hours |    ~4.08 hours |    ~3.88 hours |    ~3.19 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |    25          |
Unresolved (orphans):           |     0          |     0          |     0          |     0 (**)     |
Total Billed read RW IOPS:      |   2,060,554    |   1,890,767    |   1,822,090    |   1,789,229    |
Total Billed write IOPS:        |  114,814,424   |  112,936,713   |  109,419,233   |  66,137,241    |
Max loader / redoer tasks:      |   54 combined  |   92 combined  |   69 combined  |   84 combined  |
Notes:                          | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                | advisory lock  | advisory lock  | advisory lock  | advisory lock  |
                                | v4 engine      | v4 engine      | v5/G8 engine   | v5/G8 distsql  |
======================================================================================================================
(*) the combined pool also ran redo during the load (effective share ~0.19), so its add rate is lower and its load phase longer.
(**) distsql integrity confirmed: validate-distsql.sql q1/q2 = 0/0 rows (0 orphans, 0 dangling membership); obs all homed, sys_eval_queue 0, 25 DLQ accounted 1:1.
FIRST v5/G8 PASS, and a CLEAN one: on the identical combined/advisory/db.r6i.8xlarge config, 5.0.0.26357 legacysql tracks the 4.5/4.6 family
and slightly BEATS 4.6 (avg +4.1%, peak +4.4%, load -11 min) with lower IOPS. validate q1/q2 = 0/0 (obs_ent = res_ent_okey = 24,999,937, 0
orphans), DLQ 0, dsrc_record 25,000,000. CORRUPTION_FOUND 0 (0 raw -- 4.6 had 34 stats-key false hits), SzRetryTimeoutExceeded 0, SENZ0010 0,
value-too-long 0, CRITICAL/FATAL 0, SENZ1019 0. blks_hit 38.86B / blks_read 110.2M = 99.72% cache hit. res_ent 21,123,818 (4.6: 21,149,380),
res_relate 12,071,953 (4.6: 11,419,578), res_ent_active at capture 2 (4.6: 0). THE ONE MATERIAL DELTA (flag to engine team): the advisory-lock
contention mechanism changed. db.deadlocks collapsed to 21 (4.5: 909; 4.6: 1,475) but v5 logged 2,084 advisory-lock timeouts (55P03) instead;
21 + 2,084 = 2,105 = xact_rollback exactly, every rollback an abort-retry, all resolved with 0 record loss. So v5 legacysql resolves advisory
contention via lock_timeout rather than PG deadlock detection -- same clean outcome, different path. Engine ran the PRIVATE-ECR v5 image
(sz_sqs_combined_consumer-v5@sha256:a349...; stats stream apiVersion 5.0.0.26357 at t0); DB created by the v5 tools image (sz_dbtool create
--apply). NB: the sshd SIDECAR is the public v4 image, so szBuildVersion.json inside it reads 4.5.0.26288 -- that is NOT the engine version.
distsql variant (same Aurora PG, distsql aggregate store) added as the 4th column (ran 2026-12-26, stack perf-25m-v5-distsql).
  Full detail: results/20261225-25M-provisioned-r6i-8xlarge-single-senzing-5.0.0.26357-combined-consumer-legacysql-advisory/.

DISTSQL vs LEGACYSQL (4th vs 3rd column, the apples-to-apples store-port comparison, identical build/driver/hardware):
distsql resolves 25M ~40% FASTER (avg 2,572 vs 1,835 rec/s; peak 3,567 vs 2,513; load 2.69 h vs 3.76 h) WHILE DOING ~30% LESS WRITE WORK
(tup_inserted 1.06B vs 1.50B = -29%; write IOPS 66.1M vs 109.4M = -40%) -- the aggregate wide-ENTITY schema (12 tables, one row per entity)
paying off in fewer tuple writes + index maintenance. Final counts match legacysql near-exactly: entity 21,124,135 (vs res_ent 21,123,818, +317),
relate 11,786,297 (vs res_relate 12,071,953, -2.4%); dsrc_record 24,999,975 (= 25M - 25 DLQ). Store port provably distsql (writePool.kind=distsql;
DB holds only the 12 aggregate tables). Clean: CORRUPTION_FOUND 0, CRITICAL/FATAL 0, cache hit 99.67%. TWO ENGINE-TEAM FLAGS (legacysql had
neither): (1) 553 reevaluations ABANDONED as non-converging after 5 attempts (entity left ENT_STATE SET -> heals on next touch; 6 still flagged
at capture) -- engine itself calls this "a defect in its own right"; (2) 25 records REJECTED to DLQ on SENZ0010 90s super-entity retry-timeouts
(locklists of 3-6 resolved entities at once) -- well-formed records, re-drivable, 0 silent loss. CONTENTION PATH ALSO DIFFERS: distsql surfaces
FEWER client-visible 55P03 (300 vs 2,084) but logs xact_rollback 112,350 -- the bulk are the engine's INTERNAL optimistic-concurrency retries
(entity CAS / pipeline aborts), not lock-timeouts reaching the consumer. Net: distsql is markedly faster and more write-efficient at equal
integrity, but puts more convergence stress on super-entities. Read-offload (reader endpoint) is a separate run #2.
  Full detail: results/20261225-25M-provisioned-r6i-8xlarge-single-senzing-5.0.0.26357-combined-consumer-distsql-advisory/.


20261224  --  25M single DB, regular run on the NEW 4.6.0.26357 build with the COMBINED driver vs the 20261223 4.4.5.26357 combined baseline
======================================================================================================================
Build:                          |  4.4.5.26357   |  4.6.0.26357   |
Driver:                         |  combined (20%)|  combined (20%)|
Number of records:              |  25 M          |  25 M          |
Peak:                           |  2440          |  2408          |
Average over entire run:        |  1836 (*)      |  1762 (*)      |
Time to load:                   |  3.78 hours    |  3.94 hours    |
Redo tail after input empty:    |  ~12 min       |  ~9 min        |
Total (start -> redo empty):    |  ~4.01 hours   |  ~4.08 hours   |
Records in dead-letter queue:   |  0             |  0             |
Unresolved (orphans):           |  0             |  0             |
Total Billed read RW IOPS:      |  1,992,349     |  1,890,767     |
Total Billed write IOPS:        |  114,202,466   |  112,936,713   |
Max loader / redoer tasks:      |  58 combined   |  92 combined   |
Notes:                          |  db.r6i.8xlarge|  db.r6i.8xlarge|
                                |  advisory lock |  advisory lock |
======================================================================================================================
(*) the combined pool also ran redo during the load (effective share ~0.19), so its add rate is lower and its load phase longer.
CLEAN PASS on the new 4.6.0.26357 build vs the 4.4.5.26357 baseline — tracks on timing (load +~11 min, redo tail -3 min), avg -4.0%,
peak -1.3%. obs_ent = res_ent_okey = 24,999,937 (0 orphans), DLQ 0, 0 real CORRUPTION_FOUND (34 raw = stats-JSON key), SzRetryTimeoutExceeded 0,
SENZ0010 0, 0 CRITICAL/FATAL. blks_hit 35.37B / blks_read 113M = 99.68% cache hit. res_ent 21,149,380, res_relate 11,419,578. res_ent_active
at capture = 0 (baseline 1). TWO DELTAS TO FLAG: (1) throughput slightly lower on MORE tasks (92 vs 58) with a front-loaded peak (17:07,
6 min after t0) — per-task efficiency dipped as the dataset grew; (2) engine self-repair counters non-zero (repairedEntities /
corruptionFixedEntities > 0 in the stats stream, baseline 0) — benign (0 DLQ, 0 orphans) but new in 4.6. db.deadlocks 1,475 (baseline
1,442, +2.3%; = xact_rollback = consumer-log deadlock lines, all three agree, all abort-retry resolved). AZ forced to us-east-2b (2a out of
db.r6i.8xlarge capacity). Both legacy standalone 4.6 images (sz_sqs_consumer-v4, sz_simple_redoer-v4) failed to BUILD on 4.6 but neither is
deployed in the combined topology — flag to engine team.
  Full detail: results/20261224-25M-provisioned-r6i-8xlarge-single-senzing-4.6.0.26357-combined-consumer-advisory/.


20261223  --  25M single DB, regular run on the NEW 4.4.5.26357 build with the COMBINED driver vs the 20261020 4.5.0.26288 combined baseline
======================================================================================================================
Build:                          |  4.5.0.26288   |  4.4.5.26357   |
Driver:                         | combined (20%) | combined (20%) |
Number of records:              |    25 M        |    25 M        |
Peak:                           |  2423          |  2440          |
Average over entire run:        |  1848 (*)      |  1836 (*)      |
Time to load:                   |     3.76 hours |     3.78 hours |
Redo tail after input empty:    |    ~12 min     |    ~12 min     |
Total (start -> redo empty):    |    ~3.97 hours |    ~4.01 hours |
Records in dead-letter queue:   |     0          |     0          |
Unresolved (orphans):           |     0          |     0          |
Total Billed read RW IOPS:      |   2,060,554    |   1,992,349    |
Total Billed write IOPS:        |  114,814,424   |  114,202,466   |
Max loader / redoer tasks:      |   54 combined  |   58 combined  |
Notes:                          | db.r6i.8xlarge | db.r6i.8xlarge |
                                | advisory lock  | advisory lock  |
======================================================================================================================
(*) the combined pool also ran redo during the load (effective share ~0.19), so its add rate is lower and its load phase longer.
CLEAN PASS on the new 4.4.5.26357 build — tracks the baseline within noise on every throughput/timing metric (avg -0.6%, peak +0.7%,
load +1 min, redo tail identical ~12 min). validate 0/0 (obs_ent = res_ent_okey = 24,999,937), DLQ 0, 0 orphans, 0 real CORRUPTION_FOUND,
SzRetryTimeoutExceeded 0, SENZ0010 0, 0 CRITICAL/FATAL. blks_hit 35.7B / blks_read 120M = 99.66% cache hit. res_ent 21,110,382, res_relate
12,005,490. res_ent_active at capture = 1 (baseline 3,775 — markedly quieter). ONE DELTA TO FLAG: db.deadlocks 1,442 vs the baseline's 909
(+59%, same pg_stat_database counter; = xact_rollback, every rollback a deadlock-abort) — the advisory abort-retry tradeoff, all resolved with
no record loss. (NB the RDS CloudWatch Deadlocks metric undercounts badly, ~24; pg_stat_database is authoritative.) Combined driver is now the
standard 25M config going forward (Ron, 2026-12-23). CombinedRedoPercent kept at 20 (Brian).
  Full detail: results/20261223-25M-provisioned-r6i-8xlarge-single-senzing-4.4.5.26357-combined-consumer-advisory/.


20261112  --  4.5.0.26316 100M CLUSTERED (HYBRID) with the COMBINED load+redo driver vs 4.4.3.26292 split (PG 18.6, FEATURES, advisory)
======================================================================================================================
Build:                          |  4.4.3.26292   |  4.5.0.26316   |
Driver:                         | split cons+redo| combined (20%) |
Number of records:              |   100 M        |   100 M        |
Peak:                           |  11042         |  10797         |
Average over entire run:        |  8484          |  7783 (*)      |
Time to load:                   |     3.27 hours |     3.57 hours |
Redo tail after input empty:    |   ~77 min      |    27 min      |
Total (start -> redo empty):    |    ~4.57 hours |    ~3.89 hours |
Records in dead-letter queue:   |      0         |      0         |
Unresolved (orphans):           |      0         |      0         |
Total Billed read RW IOPS:      |          62+   |          60+   |
Total Billed write IOPS:        |  475,394,018+  |  466,624,119+  |
Max loader / redoer tasks:      |   200 / 200    |  200 combined  |
Notes:                          | 3 DB clusters  | 3 DB clusters  |
                                | 3x r6i.24xlarge| 3x r6i.24xlarge|
                                |    IO opt      |    IO opt      |
                                | PG 18.6        | PG 18.6        |
                                | adv + FEATURES | adv + FEATURES |
                                | full pre-load  | full pre-load  |
======================================================================================================================
+ summed over the 3 writers.  (*) the combined pool also ran redo during the load (4 of 20 threads per task), so its add rate is lower.
Two changes vs 20261019: build line (4.4.3 -> 4.5.0) and driver (split -> combined); half the tasks (200 vs up to 200 + 200). The redo
backlog grew through the whole load (~1,400/s from ~21:15 UTC) to 11,590,752 at the drain (00:09); with every thread on redo it cleared in
27 min (~7,700/s). validate q1/q2 = 0/0 (obs_ent = res_ent_okey = 99,998,927); DLQ 0, SENZ0010 0, SENZ1019 0, 55P03 0, REJECTING 0,
0 redo dropped, 0 errors; no DB restarts. Lock watcher 2,242 checks, >= 40 waiters on 11 single checks, 0% persistence. db.deadlocks 1,176
(CORE) vs 736, higher with the combined driver again (25M: 909 vs 106); CORRUPTION_FOUND 100, INFINITE 8, ABANDONING 26; GDEV-4734 0.
FEATURES 97.6% from the blob. Hot rows: RES_FEAT_STAT += 1.4 ms, RES_ENT ENT_STATE 1.4 ms (0.7 in 20261019).
  Full detail: results/20261112-100M-provisioned-r6i-24xlarge-clustered-pg18-senzing-4.5.0.26316-features-advisory-combined/.


20261020  --  25M single DB with the COMBINED load+redo driver (sz_queue_combined_consumer v0.5.0, 20% redo) vs the split baseline
======================================================================================================================
Build:                          |  4.5.0.26268   |  4.5.0.26288   |
Driver:                         | split cons+redo| combined       |
Number of records:              |    25 M        |    25 M        |
Peak:                           |  2573          |  2423          |
Average over entire run:        |  1994          |  1848 (*)      |
Time to load:                   |     3.48 hours |     3.76 hours |
Redo tail after input empty:    |    ~63 min     |    ~12 min     |
Total (start -> redo empty):    |    ~4.60 hours |    ~3.97 hours |
Records in dead-letter queue:   |     1          |     0          |
Unresolved (orphans):           |     1          |     0          |
Total Billed read RW IOPS:      |   2,833,836    |   2,060,554    |
Total Billed write IOPS:        |  113,925,340   |  114,814,424   |
Max loader / redoer tasks:      |   61 / 47      |   54 combined  |
Notes:                          | db.r6i.8xlarge | db.r6i.8xlarge |
                                | advisory lock  | advisory lock  |
======================================================================================================================
(*) the combined pool also ran redo during the load (effective share 0.19), so its add rate is lower and its load phase longer.
The redo backlog stayed flat until ~20:10 UTC, then grew to 1,179,144 by the time the queue drained. With every worker on redo after the drain, it cleared in ~11 min (~1,650/s). validate 0/0, 0 rejected,
0 redo dropped, 0 errors. Higher than the baseline (build differs, not explained yet): db.deadlocks 909 vs 106, res_ent_active 3,775
vs 57. COMBINED RUNS: keep CombinedRedoPercent at 20
(2026-10-21, Brian; supersedes 30-35): a higher share only moves redo from the tail into the load phase. A same-build split run would
isolate the driver if needed.
  Full detail: results/20261020-25M-provisioned-r6i-8xlarge-single-senzing-4.5.0.26288-combined-consumer-advisory/.


20261019  --  4.4.3.26292 100M CLUSTERED (HYBRID) on Aurora PG 18.6 + FEATURES + advisory: cross-node deadlock FIXED
======================================================================================================================
Build:                          |  4.4.3.26285   |  4.4.3.26287   |  4.4.3.26292   |
Number of records:              |   100 M        |   100 M (*)    |   100 M        |
Peak:                           |  10418         |  11119         |  11042         |
Average over entire run:        |  6483          |  4890 (*)      |  8484          |
Time to load:                   |     4.29 hours |     5.68 hours |     3.27 hours |
Records in dead-letter queue:   |   1891         |   4537         |      0         |
Unresolved (orphans):           |   1804         |   5186 (*)     |      0         |
Silent orphans (no log/DLQ):    |      0         |    340 (*)     |      0         |
Total Billed read RW IOPS:      |   4,125,186+   |     227,964+   |          62+   |
Total Billed read RO IOPS:      |       n/a      |       n/a      |       n/a      |
Total Billed write IOPS:        |  482,581,886+  |  450,070,024+  |  475,394,018+  |
Max loader tasks:               |    200         |    200         |    200         |
Max redoer tasks:               |     86         |     59         |    200         |
Notes:                          | 3 DB clusters  | 3 DB clusters  | 3 DB clusters  |
                                | 3x r6i.24xlarge| 3x r6i.24xlarge| 3x r6i.24xlarge|
                                |    IO opt      |    IO opt      |    IO opt      |
                                | PG 17.5        | PG 18.6        | PG 18.6        |
                                | adv + FEATURES | adv + FEATURES | adv + FEATURES |
                                | full pre-load  | full pre-load  | full pre-load  |
======================================================================================================================
+ summed over the 3 writers.  (*) 20261015 was not a valid measurement (deadlock stall, manual session kills, redo undrained).
Same parameters as 20261015; only the build changed. No stall and no wedge: input drained ~01:57 UTC with 0 in flight, redo done ~03:00
(sys_eval_queue 0, res_ent_active 36). Lock watcher on from before the first consumer: 1,894 checks, >= 40 heavyweight-lock waiters on only
10 single 30-second checks; the 9 snapshots taken then show 0 blocked sessions (2 once) and 0% persistence (20261015: ~100% for ~2 h).
validate q1/q2 = 0/0 (obs_ent = res_ent_okey = 99,998,927); DLQ 0, SENZ0010 0, 55P03 0, stuck records 0, redoer KeyError 0, SENZ1019 0.
Hot-row updates back to single-DB speed: RES_FEAT_STAT += 2.0 ms (was 150), RES_ENT ENT_STATE 0.6 ms (was 263). Still: 736 detected-and-
retried deadlocks, CORRUPTION_FOUND 414, INFINITE 16, ABANDONING 56; GDEV-4734 lines 0. FEATURES 98.7% from the blob. No DB restarts.
  Full detail: results/20261019-100M-provisioned-r6i-24xlarge-clustered-pg18-senzing-4.4.3.26292-features-advisory/.

20261019  --  Combined load+redo driver validation (sz_queue_combined_consumer v0.5.0, SQS), 4.5.0.26288, 5M, single db.r6i.8xlarge
  Functional check, not a perf comparison: 5,000,000 loaded in 43 m 49 s (avg 1,902/s, peak 2,066/s) by up to 40 tasks (capped); redo ran
  during load (share 0.19 of 0.20) and took over when the queue drained; validate 0/0, DLQ 0, 0 rejected, 0 errors; scale-to-zero stopped all
  40 tasks cleanly in 14 s. Template: cloudformationAuroraProvisionedSingleDB-combined.yaml.
  Full detail: results/20261019-5M-provisioned-r6i-8xlarge-single-senzing-4.5.0.26288-combined-consumer-validation/.


20261015  --  4.4.3.26287 100M CLUSTERED (HYBRID) on Aurora PostgreSQL 18.6 + FEATURES + advisory: wedged by a cross-node lock deadlock
======================================================================================================================
Build:                          |  4.4.0.26204   |  4.4.3.26285   |  4.4.3.26287   |
Number of records:              |   100 M        |   100 M        |   100 M (*)    |
Peak:                           |  5814          |  10418         |  11119         |
Average over entire run:        |  3262          |  6483          |  4890 (*)      |
Time to load:                   |     8.52 hours |     4.29 hours |     5.68 hours |
Records in dead-letter queue:   |     0          |   1891         |   4537         |
Unresolved (orphans):           |     30         |   1804         |   5186 (*)     |
Silent orphans (no log/DLQ):    |     26         |      0         |    340 (*)     |
Total Billed read RW IOPS:      |   40,413,738   |   4,125,186+   |     227,964+   |
Total Billed read RO IOPS:      |       n/a      |       n/a      |       n/a      |
Total Billed write IOPS:        |  446,299,279   |  482,581,886+  |  450,070,024+  |
Max loader tasks:               |    169         |    200         |    200         |
Max redoer tasks:               |    106         |     86         |     59         |
Notes:                          | single DB inst | 3 DB clusters  | 3 DB clusters  |
                                | db.r6i.24xlarge| 3x r6i.24xlarge| 3x r6i.24xlarge|
                                |    IO opt      |    IO opt      |    IO opt      |
                                | PG 17          | PG 17.5        | PG 18.6        |
                                | adv + FEATURES | adv + FEATURES | adv + FEATURES |
                                |                | full pre-load  | full pre-load  |
======================================================================================================================
+ summed over the 3 writers.  (*) NOT a valid perf / integrity measurement: the load stalled ~2 h (17:05-19:15 UTC) and the tail
wedged from ~21:00; a mid-run DB parameter change (idle_in_transaction_session_timeout 5 min, client_connection_check_interval 10 s,
21:17 UTC) had no effect on the stuck sessions; 3,063 sessions were killed by hand (~23:05) and the run was stopped at 23:10 with the
redo backlog undrained (sys_eval_queue 16.6M, res_ent_active 16.2M). Averages include the stall; orphan counts reflect a half-resolved
state (340 "silent" = no SENZ0010/DLQ log line, likely in-flight work of killed tasks whose stdout was lost).
Root cause, from live pg_locks/pg_stat_activity on all 3 nodes: an AB-BA lock-order inversion ACROSS nodes. Transactions holding RES_ENT
rows on CORE wait on RES at UPDATE RES_FEAT_STAT ... NUM_RES_ENT+=; transactions holding those RES_FEAT_STAT rows wait on CORE at
UPDATE RES_ENT SET ENT_STATE/FEATURES/LOCKING_ID. Neither Postgres sees the cycle, so nothing detects or times it out; hot counter rows
(one RES_FEAT_STAT row had 415 waiters) amplify it. Unchanged for ~2 h; only cleared when tasks or sessions were killed.
PG 18.6 itself worked. 0 SENZ1019; FEATURES 98.9% from the blob. GDEV-4734 messages 0. App bug: sz_simple_redoer crashes (KeyError
'DATA_SOURCE') when a REPAIR_ENTITY redo hits SENZ0010 (171x). No DB writer restarts.
  Full detail: results/20261015-100M-provisioned-r6i-24xlarge-clustered-pg18-senzing-4.4.3.26287-features-advisory/.


20261013  --  4.4.3.26285 100M CLUSTERED (HYBRID CORE/RES/LIBFEAT) + FEATURES + advisory (GDEV-4738) vs single-DB 100M runs
======================================================================================================================
Build:                          |  4.4.0.26204   |  4.5.0.26275   |  4.4.3.26285   |
Number of records:              |   100 M        |   100 M        |   100 M        |
Peak:                           |  5814          |  6109          |  10418         |
Average over entire run:        |  3262          |  3327          |  6483          |
Time to load:                   |     8.52 hours |     8.35 hours |     4.29 hours |
Records in dead-letter queue:   |     0          |      0         |   1891         |
Unresolved (orphans):           |     30         |      0         |   1804         |
Silent orphans (no log/DLQ):    |     26         |      0         |      0         |
Total Billed read RW IOPS:      |   40,413,738   |   40,000,015   |   4,125,186*  |
Total Billed read RO IOPS:      |       n/a      |       n/a      |       n/a      |
Total Billed write IOPS:        |  446,299,279   |  443,294,484   |  482,581,886* |
Max loader tasks:               |    169         |    175         |    200         |
Max redoer tasks:               |    106         |    122         |     86         |
Notes:                          | single DB inst | single DB inst | 3 DB clusters  |
                                | db.r6i.24xlarge| db.r6i.24xlarge| 3x r6i.24xlarge|
                                |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | w/o RO conn.   | w/o RO conn.   | w/o RO conn.   |
                                | small consumers| small consumers| small consumers|
                                | adv + FEATURES | advisory lock  | adv + FEATURES |
                                |                | full pre-load  | full pre-load  |
======================================================================================================================
* IOPS summed over the 3 writers: CORE 4,122,283 / 116,846,202, RES 2,898 / 265,756,995, LIBFEAT 5 / 99,978,689 (read / write).
GDEV-4738: 0 SENZ1019 / "does not exist" with RES_FEAT_EKEY dropped from CORE; resEntFeaturesServedFromBlob 43,965,776 vs FromEKey
933,782 (97.9% blob); RES_ENT.FEATURES on 61,213,285 / 61,213,765. Delete+reevaluate verification pending. Throughput ~2x single DB
(LIB_FEAT inserts 6.4 ms vs 50 ms). BUT 1,804 orphans (1,797 logged SENZ0010, 1,795 dead-lettered; 7 in hung add_record calls; 0 silent),
DLQ 1,891, CORRUPTION_FOUND 3,576, db.deadlocks 1,239, 55P03 8,931. RES writer restarted twice unplanned (23:08, 23:51; 400 consumers
died with SENZ1001). Hung add_record calls (up to 344 min, no DB session) + sz_sqs_consumer's 12 h visibility limit / blocking shutdown
gave a ~16 h tail. Hot updates are much slower under HYBRID (RES_FEAT_STAT += 152 ms vs 1.7 ms, RES_ENT ENT_STATE 352 ms vs 0.3 ms on
single-DB 4.5). Clustering vs build not separable; a single-DB 4.4.3 run is the control. SYS_VARS must stay on every node.
  Full detail: results/20261013-100M-provisioned-r6i-24xlarge-clustered-senzing-4.4.3.26285-features-advisory/.


20261005  --  4.5.0.26275 100M (GDEV-4734 fix validation) vs the 4.5.0.26268 / 4.4 100M runs; db.r6i.24xlarge IO-opt
======================================================================================================================
Build:                          |  4.4.0.26167   |  4.4.0.26204   |  4.5.0.26268   |  4.5.0.26275   |
Number of records:              |   100 M        |   100 M        |  97.6 M        |   100 M        |
Peak:                           |  6074          |  5814          |  6037          |  6109          |
Average over entire run:        |  3365          |  3262          |  3715          |  3327          |
Time to load:                   |     8.25 hours |     8.52 hours |     7.30 hours |     8.35 hours |
Records in dead-letter queue:   |     0          |     0          |     17         |      0         |
Unresolved (orphans):           |     40         |     30         |     17         |      0         |
Silent orphans (no log/DLQ):    |     30         |     26         |      0         |      0         |
Total Billed read RW IOPS:      |   33,226,016   |   40,413,738   |   38,293,933   |   40,000,015   |
Total Billed read RO IOPS:      |       n/a      |       n/a      |       n/a      |       n/a      |
Total Billed write IOPS:        |  419,688,438   |  446,299,279   |  431,127,842   |  443,294,484   |
Max loader tasks:               |    165         |    169         |    188         |    175         |
Max redoer tasks:               |    157         |    106         |    116         |    122         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge|
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | w/o RO conn.   | w/o RO conn.   | w/o RO conn.   | w/o RO conn.   |
                                | small consumers| small consumers| small consumers| small consumers|
                                | advisory lock  | adv + FEATURES | advisory lock  | advisory lock  |
                                |                |                | mid-fill start | full pre-load  |
======================================================================================================================
0 orphans: validate.sql q1/q2 = 0 rows; obs_ent = res_ent_okey = 99,998,927; dsrc_record = 100,000,000. 0 guard livelocks
(26268: 13,126 hits), 0 SENZ0010, 0 DLQ. The GDEV-4734 fix fired 18x ("AMBIGUOUS-BRIDGE ORPHAN HEALED") plus 6x #2087
"RES_ENT_OKEY ORPHAN REPAIRED"; the DB confirms all 24 have an OKEY. 6 of the 18 are records that orphaned on 26268 (incl. Jae's
reproduced 568258238), healed this time. 1 "ABANDONING a redo" (entity 42343700, ENT_STATE left 1, record resolved).
CORRUPTION_FOUND 203 (26268: 172), INFINITE 28 (10), db.deadlocks 830 (621), res_ent_active 311 (262): up vs 26268, partly
because of 100M vs 97.6M. Clean load: full pre-load verified by SQS NumberOfMessagesSent = 100,000,000; producer watchdog, no
restarts needed. First create rolled back on 24xlarge capacity in us-east-2; the retry 13 min later succeeded in the same region.
  Full detail: results/20261005-100M-provisioned-r6i-24xlarge-single-senzing-4.5.0.26275/.


20260929  --  4.5.0.26268 100M (97.6M loaded) OKEY-orphan test vs the 4.4 / 4.3.3 100M runs; db.r6i.24xlarge IO-opt
======================================================================================================================
Build:                          |  4.4.0.26167   |  4.4.0.26204   |  4.3.3         |  4.5.0.26268   |
Number of records:              |   100 M        |   100 M        |   100 M        |  97.6 M (*)    |
Peak:                           |  6074          |  5814          |  5518          |  6037          |
Average over entire run:        |  3365          |  3262          |  3199          |  3715          |
Time to load:                   |     8.25 hours |     8.52 hours |     8.68 hours |     7.30 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     17         |
Unresolved (orphans):           |     40         |     30         |      0         |     17         |
Silent orphans (no log/DLQ):    |     30         |     26         |      0         |      0         |
Total Billed read RW IOPS:      |   33,226,016   |   40,413,738   |   34,413,817   |   38,293,933   |
Total Billed read RO IOPS:      |       n/a      |       n/a      |       n/a      |       n/a      |
Total Billed write IOPS:        |  419,688,438   |  446,299,279   |  478,419,741   |  431,127,842   |
Max loader tasks:               |    165         |    169         |    172         |    188         |
Max redoer tasks:               |    157         |    106         |    174         |    116         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge|
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | w/o RO conn.   | w/o RO conn.   | w/o RO conn.   | w/o RO conn.   |
                                | small consumers| small consumers| small consumers| small consumers|
                                | advisory lock  | adv + FEATURES | advisory OFF   | advisory lock  |
======================================================================================================================
(*) One of 10 stream-producer tasks hit EOFError (truncated S3 gzip stream) at file line 47,626,325 and hung in RUNNING
instead of exiting, so 2,373,676 records were never enqueued. SQS received 97,626,220 = dsrc_record exactly. Consumers had
been started mid-fill, which hid it. Lesson: pre-load fully and verify queue == RecordMax before starting consumers.
Throughput ~on par or better than 4.4 (not strictly like-for-like: 2.4% fewer records, consumers started mid-fill).
Orphans: all 17 were caught by the new 4.5 guard "OKEY FLUSH ASSERTION FAILED ... would commit with no RES_ENT_OKEY row"
(13,126 hits on 18 obs_ents; 1 converged in 20 s, 17 retried for the full 300 s), hit SENZ0010, and went to the DLQ. 0 silent
(4.4: 30 / 26 silent). So the silent regression is fixed, but the orphans are not: obs_ent stays committed with no OKEY. The guard
first fired ~2.5 h / ~35M records in. CORRUPTION_FOUND 172 (179 RES_ENT_OKEY_NOT_FOUND entries, auto-repaired); INFINITE 10;
55P03 0; db.deadlocks 621; res_ent_active 262 (4.4: 457 / 329).
  Full detail: results/20260929-100M-provisioned-r6i-24xlarge-single-senzing-4.5.0.26268/.


20260928  --  4.5.0.26268 25M (OKEY-orphan regression smoke test) vs the 25M advisory baselines; same db.r6i.8xlarge IO-opt
======================================================================================================================
Build:                          |  4.4.0.26167   |  4.3.2.26162   |  4.5.0.26268   |
Number of records:              |    25 M        |    25 M        |    25 M        |
Peak:                           |  2594          |  2579          |  2573          |
Average over entire run:        |  2042          |  1965          |  1994          |
Time to load 25M:               |     3.38 hours |     3.53 hours |     3.48 hours |
Records in dead-letter queue:   |     0          |     0          |     1          |
Unresolved (orphans):           |     0          |     0          |     1          |
Total Billed read RW IOPS:      |    1,987,682   |    2,141,584   |    2,833,836   |
Total Billed read RO IOPS:      |       n/a      |       n/a      |       n/a      |
Total Billed write IOPS:        |  110,278,324   |  118,455,414   |  113,925,340   |
Max loader tasks:               |     61         |     61         |     61         |
Max redoer tasks:               |     59         |     61         |     47         |
Notes:                          | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off| sync commit dflt|
                                | w/o RO conn.   | w/o RO conn.   | w/o RO conn.   |
                                | small consumers| small consumers| small consumers|
                                | advisory lock  | advisory lock  | advisory lock  |
======================================================================================================================
Throughput on par with 4.4 (avg -2%, +0.1 h). 1 orphan vs 0: TEST 580095239 / obs_ent 26600025. The new 4.5 guard
"OKEY FLUSH ASSERTION FAILED ... would commit with no RES_ENT_OKEY row. Rolling back and retrying" fired 178x on that one
obs_ent, never converged, timed out after 300s (SENZ0010), and sent the record to the DLQ, leaving obs_ent committed with no OKEY. So the
orphan is loud (logged + DLQ) instead of 4.4's silent kind, but it is still an orphan. CORRUPTION_FOUND 5 (all
RES_ENT_OKEY_NOT_FOUND, auto-repaired) vs 1 / 2. db.deadlocks 106 (4.4: 109). 25M can't confirm the 100M fix (4.4 @100M
had 40 / 30 silent orphans); a 100M 4.5 run is next. "sync commit dflt": synchronous_commit is commented out in all three
CFTs, so the "sync commit off" label on the older columns is inherited text; the config is the same.
  Full detail: results/20260928-25M-provisioned-r6i-8xlarge-single-senzing-4.5.0.26268/.


20260828  --  EMBEDDING LOAD-ONLY: HNSW-ON vs HNSW-OFF (1M) — realistic index-maintenance cost; same db.r6i.8xlarge IO-opt
==========================================================================================================
                                | LOADONLY HNSW off | LOADONLY HNSW ON |
Build:                          |  4.4.0.26232   |  4.4.0.26232   |
Number of records:              |    1 M (embed) |    1 M (embed) |
Number of records loaded:       |    995,744     |    995,744     |
Peak:                           |  2093          |  2051          |
Average over entire run:        |   922          |   830          |
Time to load:                   |  0.30 h insert |  0.33 h insert |
Records in dead-letter queue:   |     5          |     34         |
Total Billed read RW IOPS:      |     1.4        |     0.9        |
Total Billed write IOPS:        |   7,175,401    |   7,505,447    |
Max loader tasks:               |     70         |     48         |
Max redoer tasks:               |     40         |     32         |
Notes:                          | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader |
                                | EMBED loadonly | EMBED loadonly |
                                | advisory=false | advisory=false |
                                |   HNSW OFF      |   HNSW ON       |
==========================================================================================================
HNSW-ON = HNSW indexes (m=16, ef_construction=100, vector_cosine_ops) built BEFORE the load, so embedding inserts pay
graph-maintenance cost — the realistic "load into an already-indexed table" number (empty-table HNSW-off overstates it).
Indexes verified built+valid: name_embedding_hnsw 1711 MB (657K vecs), semantic_value_hnsw 280 MB (107K), bizname 16 kB.
vs HNSW-off (017):
  - Throughput cost MODEST: avg 922 -> 830 (-10%), erps 951 -> 865; peak ~same. Write IOPS +5% (7.18M -> 7.51M);
    logical reads ~2x (DB blks_hit 2.22B -> 4.7B, HNSW graph traversal per insert). Storage reads still ~0 (cached).
  - Contention cost LARGE: HNSW lengthens each add_record txn -> entity locks held longer -> super-entity contention
    explodes. DLQ 5 -> 34 (33 SzRetryTimeoutExceeded + 1 varchar); OKEY-orphans 4 -> 33 (8x); deadlocks 175 -> 409.
  - TAKEAWAY: HNSW-on load is only ~10% slower but leaves 8x more records unresolved (advisory=false). HNSW-on load
    likely NEEDS advisory lock mode to be viable at scale (advisory killed contention in 016). NEXT: HNSW-on + advisory.
  Full detail: results/20260828-1M-provisioned-r6i-8xlarge-single-senzing-4.4.0.26232-embeddings-loadonly-hnsw/.
  IOPS = sum of per-minute Read/WriteIOPS (no x60), same basis as all rows.
==========================================================================================================


20260828  --  EMBEDDING LOAD-ONLY (1M) vs scoring-on embedding + 25M non-embedding; same db.r6i.8xlarge IO-opt
==========================================================================================================
                                | 25M NON-EMBED  | 1M EMBED SCORE | 1M EMBED LOAD  |
Build:                          |  4.4.0.26167   |  4.4.0.26232   |  4.4.0.26232   |
Number of records:              |    25 M        |    1 M         |    1 M         |
Number of records loaded:       |  ~25 M         |    995,744     |    995,744     |
Peak:                           |  2600          |  2077          |  2093          |
Average over entire run:        |  2012          |   790          |   922          |
Time to load:                   |  3.45 hours    |  0.33 h insert |  0.30 h insert |
Records in dead-letter queue:   |     0          |     7          |     5          |
Total Billed read RW IOPS:      |    1,987,873   |     0.7        |     1.4        |
Total Billed write IOPS:        |  114,252,104   |   7,224,994    |   7,175,401    |
Max loader tasks:               |     61         |     48         |     70         |
Max redoer tasks:               |     59         |     39         |     40         |
Notes:                          | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | non-embedding  | EMBED scoring  | EMBED loadonly |
                                | 4.4 baseline   | advisory=false | advisory=false |
==========================================================================================================
LOAD-ONLY (017) = the intended embedding load config: built-in SEMANTIC_VALUE reconfigured to candidates:No + NULL_COMP
(PR #143), so embeddings are STORED but not used for candidate-gen or scoring. vs the 20260826/27 "scoring-on" runs:
  - Avg throughput 790 -> 922 (+17%), erps 829 -> 951; peak ~same. Input SQS drained ~3x faster (~18 vs ~54 min).
  - SEMANTIC_VALUE-assisted matches 3,074 -> 0 (embeddings stored, not matched); total non-singleton matches 10,985 -> 8,612.
  - Contention reduced: SzRetryTimeoutExceeded 7 -> 4, deadlocks 257 -> 175; OKEY-orphans 6 -> 4 (the 4 remaining are
    name/address super-entity records, advisory=false — would resolve under advisory, cf. 016). DLQ 7 -> 5 (4 contention + 1 varchar).
  - Write IOPS ~unchanged (embeddings still stored); read ~0 (fully cached).
  vs 25M non-embedding: ~46% of the non-embedding rate (922 vs 2012) — residual cost of storing the 512-dim vectors.
  Full detail: results/20260828-1M-provisioned-r6i-8xlarge-single-senzing-4.4.0.26232-embeddings-loadonly/.
  IOPS = sum of per-minute Read/WriteIOPS (no x60), same basis as all rows.
==========================================================================================================


20260827  --  EMBEDDING ADVISORY A/B (1M) + 25M non-embedding reference; same db.r6i.8xlarge IO-opt
==========================================================================================================
                                | 25M NON-EMBED  | 1M EMBEDDING   | 1M EMBEDDING   |
Build:                          |  4.4.0.26167   |  4.4.0.26232   |  4.4.0.26232   |
Number of records:              |    25 M        |    1 M         |    1 M         |
Number of records loaded:       |  ~25 M         |    995,744     |    995,744     |
Peak:                           |  2600          |  2077          |  2252          |
Average over entire run:        |  2012          |   790          |   873          |
Time to load:                   |  3.45 hours    |  0.33 h insert |  0.30 h insert |
Records in dead-letter queue:   |     0          |     7          |     1          |
Total Billed read RW IOPS:      |    1,987,873   |     0.7        |     0.6        |
Total Billed write IOPS:        |  114,252,104   |   7,224,994    |   7,198,962    |
Max loader tasks:               |     61         |     48         |     59         |
Max redoer tasks:               |     59         |     39         |     43         |
Notes:                          | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | non-embedding  | EMBEDDINGS     | EMBEDDINGS     |
                                | 4.4 baseline   | advisory=false | advisory=TRUE  |
==========================================================================================================
Non-embedding reference: the 20260622 4.4.0.26167 25M run (see 20260826 block + older blocks).
  Record counts differ (25M vs 1M), so ABSOLUTE totals (write IOPS, time-to-load) are NOT directly comparable
  across columns; the RATES are: embedding load runs at ~40% of non-embedding throughput (avg 790-873 vs 2012
  rec/s) — the cost of embedding features (512-dim vector writes + semantic matching). Read IOPS ~0 on the 1M
  runs = working set fully cached in 256GB RAM; the 25M DB spills cache (~2M read IOPS).
A/B (embedding advisory=true vs advisory=false baseline; same 1M dataset + DB):
  - Eliminated all 6 super-entity contention DLQs (SzRetryTimeoutExceeded 7->0); DLQ 7->1 (only the varchar poison left).
  - Recovered the 6 OKEY-orphans: res_ent_okey 995,738 -> 995,744 (all records resolved).
  - ~10% HIGHER throughput (avg 790->873, erpm 829->915, peak 2077->2252) DESPITE ~5x more deadlocks (257->1238):
    PG abort-and-retry resolves faster than the baseline's 300 s contention timeouts; less blocking -> autoscaler
    pushed higher (59/43 vs 48/39 tasks).
  - Cost: MVCC churn (dsrc_record dead tuples 508 -> 55,592). Net write IOPS ~unchanged (7.22M -> 7.20M); read ~0 (cached).
  - CMV fix (PR #140) held: 0 AccessDenied consumer crashes (baseline had 2).
  Full detail: results/20260827-1M-provisioned-r6i-8xlarge-single-senzing-4.4.0.26232-embeddings-advisory/.
  IOPS = sum of per-minute Read/WriteIOPS (no x60), same basis as all rows.
==========================================================================================================


20260826  --  FIRST EMBEDDING PERF RUN (1M) vs recent 25M non-embedding baseline; same db.r6i.8xlarge IO-opt
============================================================================================
Build:                          |  4.4.0.26167   |  4.4.0.26232   |
Number of records:              |    25 M        |    1 M (embed) |
Number of records loaded:       |    25 M        |    995,744     |
Peak:                           |  2600          |    2077        |
Average over entire run:        |  2012          |     790        |
Time to load:                   |     3.45 hours |  0.33 h insert |
Records in dead-letter queue:   |     0          |     7          |
Total Billed read RW IOPS:      |    1,987,873   |     0.7 *      |
Total Billed write IOPS:        |  114,252,104   |   7,224,994    |
Max loader tasks:               |     61         |     48         |
Max redoer tasks:               |     59         |     39         |
Notes:                          | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off|
                                | non-embedding  | EMBEDDINGS     |
                                | 4.4 baseline   | advisory=false |
============================================================================================
Embedding avg over entire run = 790 rec/s (engine erpm 829); mean(ipm)/60 basis. Full detail:
results/20260826-1M-provisioned-r6i-8xlarge-single-senzing-4.4.0.26232-embeddings/ (README; engine findings sent to the team separately).
Comparison notes:
  - Embedding load sustains ~39% of the non-embedding average throughput (790 vs 2012 rec/s), though
    PEAK is comparable (2077 vs 2600 = 80%): embeddings reach a similar top rate but can't hold it —
    entity-resolution + write-I/O + lock contention drag the sustained average down.
  - Record INSERT was fast (~20 min for 995,744) but the ER + redo tail ran to ~2.3 h total (full window 02:19).
  - Embeddings do contribute to resolution: 3,074 of 10,985 matches (28%) used SEMANTIC_VALUE.
  - DLQ 7 = 6 lock-contention (SzRetryTimeoutExceeded) + 1 varchar(255) overflow crash (engine findings reported to the team separately).
  - Records loaded 995,744 = 1,001,435 total - 5,690 oversized (>256KB SQS limit) - 1 varchar-crash.
* IOPS = sum of per-minute Read/WriteIOPS datapoints across the run (same historical basis as every row).
  write 7,224,994 = ~7.3 write-IOPS/record vs ~4.6/record for the 25M runs -> embeddings ~1.6x write I/O per record.
  read 0.7 (~0) is REAL, not a glitch: the 1M working set fit entirely in the 256 GB buffer cache, so effectively
  NO storage reads (DB-side confirms: 151 physical block reads total vs 2.34B cache hits). The 25M runs show
  ~1-2M read IOPS because that DB (~25x larger) spills the cache. Aurora IO-opt emits no VolumeRead/WriteIOPs;
  instance WriteIOPS peaked ~594,697/s (1-min) during the 20-min insert. Raw series: data/rds_metrics.csv.
============================================================================================


20260622
======================================================================================================================
Build:                          |  4.4.0.26163   |  4.4.0.26167   |  4.4.0.26167   |  4.4.0.26167   |  4.3.2.26162   |
Number of records:              |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2120          |  2496          |  2600          |  2594          |  2579          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1642          |  1960          |  2012          |  2042          |  1965          |
Time to load 25M:               |     4.23 hours |     3.53 hours |     3.45 hours |     3.38 hours |     3.53 hours |
Records in dead-letter queue:   |     0          |     15         |      0         |     0          |     0          |
Total Billed read RW IOPS:      |    1,417,215   |      581,747   |    1,987,873   |    1,987,682   |    2,141,584   |
Total Billed read RO IOPS:      |      149,903   |       87,959   |       n/a      |       n/a      |       n/a      |
Total Billed write IOPS:        |  144,678,171   |  115,035,913   |  114,252,104   |  110,278,324   |  118,455,414   |
Max loader tasks:               |     56         |     62         |     61         |     61         |     61         |
Max redoer tasks:               |     69         |     68         |     59         |     59         |     61         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off| sync commit off| sync commit off| sync commit off|
                                |  w/ RO conn.   |  w/ RO conn.   | w/o RO conn.   | w/o RO conn.   | w/o RO conn.   |
                                | small consumers| small consumers| small consumers| small consumers| small consumers|
                                |                |                |                | advisory lock  | advisory lock  |
======================================================================================================================


20260619
======================================================================================================================
Build:                          |  4.3.0.26135   |  4.4.0.26163   |  4.4.0.26167   |  4.4.0.26167   |  4.4.0.26167   |
Number of records:              |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2493          |  2120          |  2496          |  2600          |  2594          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1919          |  1642          |  1960          |  2012          |  2042          |
Time to load 25M:               |     3.62 hours |     4.23 hours |     3.53 hours |     3.45 hours |     3.38 hours |
Records in dead-letter queue:   |     0          |     0          |     15         |      0         |     0          |
Total Billed read RW IOPS:      |      770,680   |    1,417,215   |      581,747   |    1,987,873   |    1,987,682   |
Total Billed read RO IOPS:      |        ???     |      149,903   |       87,959   |       n/a      |       n/a      |
Total Billed write IOPS:        |  119,071,592   |  144,678,171   |  115,035,913   |  114,252,104   |  110,278,324   |
Max loader tasks:               |     71         |     56         |     62         |     61         |     61         |
Max redoer tasks:               |     63         |     69         |     68         |     59         |     59         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off| sync commit off| sync commit off| sync commit off|
                                |  w/ RO conn.   |  w/ RO conn.   |  w/ RO conn.   | w/o RO conn.   | w/o RO conn.   |
                                | small consumers| small consumers| small consumers| small consumers| small consumers|
                                |                |                |                |                | advisory lock  |
======================================================================================================================


20260618
======================================================================================================================
Build:                          |  4.3.0.26135   |  4.3.0.26135   |  4.4.0.26163   |  4.4.0.26167   |  4.4.0.26167   |
Number of records:              |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2427          |  2493          |  2120          |  2496          |  2600          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1977          |  1919          |  1642          |  1960          |  2012          |
Time to load 25M:               |     3.5 hours  |     3.62 hours |     4.23 hours |     3.53 hours |     3.45 hours |
Records in dead-letter queue:   |     2          |     0          |     0          |     15         |      0         |
Total Billed read RW IOPS:      |      604,047   |      770,680   |    1,417,215   |      581,747   |    1,987,873   |
Total Billed read RO IOPS:      |       ???      |        ???     |      149,903   |       87,959   |       n/a      |
Total Billed write IOPS:        |  116,257,403   |  119,071,592   |  144,678,171   |  115,035,913   |  114,252,104   |
Max loader tasks:               |     31         |     71         |     56         |     62         |     61         |
Max redoer tasks:               |     39         |     63         |     69         |     68         |     59         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off| sync commit off| sync commit off| sync commit off|
                                |  w/ RO conn.   |  w/ RO conn.   |  w/ RO conn.   |  w/ RO conn.   | w/o RO conn.   |
                                |                | small consumers| small consumers| small consumers| small consumers|
======================================================================================================================


20260617
======================================================================================================================
Build:                          |  4.3.0.26126   |  4.3.0.26135   |  4.3.0.26135   |  4.4.0.26163   |  4.4.0.26167   |
Number of records:              |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2471          |  2427          |  2493          |  2120          |  2496          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1973          |  1977          |  1919          |  1642          |  1960          |
Time to load 25M:               |     3.52 hours |     3.5 hours  |     3.62 hours |     4.23 hours |     3.53 hours |
Records in dead-letter queue:   |     0          |     2          |     0          |     0          |     15         |
Total Billed read RW IOPS:      |      697,521   |      604,047   |      770,680   |    1,417,215   |      581,747   |
Total Billed read RO IOPS:      |        ???     |       ???      |        ???     |      149,903   |       87,959   |
Total Billed write IOPS:        |  119,463,075   |  116,257,403   |  119,071,592   |  144,678,171   |  115,035,913   |
Max loader tasks:               |     30         |     31         |     71         |     56         |     62         |
Max redoer tasks:               |     37         |     39         |     63         |     69         |     68         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off| sync commit off| sync commit off| sync commit off|
                                | w/ RO conn.    |  w/ RO conn.   |  w/ RO conn.   |  w/ RO conn.   |  w/ RO conn.   |
                                |                |                | small consumers| small consumers| small consumers|
======================================================================================================================

20260612
=====================================================================================================
Build:                          |  4.3.0.26126   |  4.3.0.26135   |  4.3.0.26135   |  4.4.0.26163   |
Number of records:              |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2471          |  2427          |  2493          |  2120          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1973          |  1977          |  1919          |  1642          |
Time to load 25M:               |     3.52 hours |     3.5 hours  |     3.62 hours |     4.23 hours |
Records in dead-letter queue:   |     0          |     2          |     0          |     0          |
Total Billed read RW IOPS:      |      697,521   |      604,047   |      770,680   |    1,417,215   |
Total Billed read RO IOPS:      |        ???     |       ???      |        ???     |      149,903   |
Total Billed write IOPS:        |  119,463,075   |  116,257,403   |  119,071,592   |  144,678,171   |
Max loader tasks:               |     30         |     31         |     71         |     56         |
Max redoer tasks:               |     37         |     39         |     63         |     69         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off| sync commit off| sync commit off|
                                | w/ RO conn.    |  w/ RO conn.   |  w/ RO conn.   |  w/ RO conn.   |
                                |                |                | small consumers| small consumers|
=====================================================================================================

20260520
=======================================================================================================================================
Build:                          |  4.2.4.26098   |  4.3.0.26111   |  4.3.0.26126   |  4.3.0.26126   |  4.3.0.26135   |  4.3.0.26135   |
Number of records:              |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2254          |  2590          |  2358          |  2471          |  2427          |  2493          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1779          |  2022          |  1915          |  1973          |  1977          |  1919          |
Time to load 25M:               |     3.92 hours |     3.43 hours |     3.63 hours |     3.52 hours |     3.5 hours  |     3.62 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     2          |     0          |
Total Billed read IOPS:         |    1,998,816   |    1,663,817   |    1,997,747   |      697,521   |      604,047   |      770,680   |
Total Billed write IOPS:        |  118,448,552   |  115,240,044   |  118,341,704   |  119,463,075   |  116,257,403   |  119,071,592   |
Max loader tasks:               |     26         |     30         |     29         |     30         |     31         |     71         |
Max redoer tasks:               |     31         |     35         |     31         |     37         |     39         |     63         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off| sync commit off| sync commit off| sync commit off| sync commit off|
                                |                |                |                | w/ RO conn.    |  w/ RO conn.   |  w/ RO conn.   |
                                |                |                |                |                |                | small consumers|
=======================================================================================================================================

20260518
======================================================================================================================
Build:                          |  4.2.4.26098   |  4.3.0.26111   |  4.3.0.26126   |  4.3.0.26126   |  4.3.0.26135   |
Number of records:              |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2254          |  2590          |  2358          |  2471          |  2427          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1779          |  2022          |  1915          |  1973          |  1977          |
Time to load 25M:               |     3.92 hours |     3.43 hours |     3.63 hours |     3.52 hours |     3.5 hours  |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     2          |
Total Billed read IOPS:         |    1,998,816   |    1,663,817   |    1,997,747   |      697,521   |      604,047   |
Total Billed write IOPS:        |  118,448,552   |  115,240,044   |  118,341,704   |  119,463,075   |  116,257,403   |
Max loader tasks:               |     26         |     30         |     29         |     30         |     31         |
Max redoer tasks:               |     31         |     35         |     31         |     37         |     39         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off| sync commit off| sync commit off| sync commit off|
                                |                |                |                | w/ RO conn.    |  w/ RO conn.   |
======================================================================================================================

20260512
=======================================================================================================================================
Build:                          |  4.2.2.26075   |  4.2.3.26092   |  4.2.4.26098   |  4.3.0.26111   |  4.3.0.26126   |  4.3.0.26126   |
Number of records:              |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2256          |  2123          |  2254          |  2590          |  2358          |  2471          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1791          |  1594          |  1779          |  2022          |  1915          |  1973          |
Time to load 25M:               |     3.88 hours |     4.35 hours |     3.92 hours |     3.43 hours |     3.63 hours |     3.52 hours |
Records in dead-letter queue:   |     2          |     2          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |    2,002,329   |    1,963,438   |    1,998,816   |    1,663,817   |    1,997,747   |      697,521   |
Total Billed write IOPS:        |  118,556,285   |  118,888,575   |  118,448,552   |  115,240,044   |  118,341,704   |  119,463,075   |
Max loader tasks:               |     27         |     25         |     26         |     30         |     29         |     30         |
Max redoer tasks:               |     33         |     28         |     31         |     35         |     31         |     37         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off| sync commit off| sync commit off| sync commit off| sync commit off|
                                |                |                |                |                |                | w/ RO conn.    |
=======================================================================================================================================

20260507
=======================================================================================================================================
Build:                          |  4.2.0.26011   |  4.2.2.26075   |  4.2.3.26092   |  4.2.4.26098   |  4.3.0.26111   |  4.3.0.26126   |
Number of records:              |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2286          |  2256          |  2123          |  2254          |  2590          |  2358          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1797          |  1791          |  1594          |  1779          |  2022          |  1915          |
Time to load 25M:               |     3.87 hours |     3.88 hours |     4.35 hours |     3.92 hours |     3.43 hours |     3.63 hours |
Records in dead-letter queue:   |     0          |     2          |     2          |     0          |     0          |     0          |
Total Billed read IOPS:         |    1,968,068   |    2,002,329   |    1,963,438   |    1,998,816   |    1,663,817   |    1,997,747   |
Total Billed write IOPS:        |  118,214,667   |  118,556,285   |  118,888,575   |  118,448,552   |  115,240,044   |  118,341,704   |
Max loader tasks:               |     25         |     27         |     25         |     26         |     30         |     29         |
Max redoer tasks:               |     31         |     33         |     28         |     31         |     35         |     31         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off| sync commit off| sync commit off| sync commit off| sync commit off|
=======================================================================================================================================

20260422
======================================================================================================================
Build:                          |  4.2.0.26011   |  4.2.2.26075   |  4.2.3.26092   |  4.2.4.26098   |  4.3.0.26111   |
Number of records:              |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2286          |  2256          |  2123          |  2254          |  2590          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1797          |  1791          |  1594          |  1779          |  2022          |
Time to load 25M:               |     3.87 hours |     3.88 hours |     4.35 hours |     3.92 hours |     3.43 hours |
Records in dead-letter queue:   |     0          |     2          |     2          |     0          |     0          |
Total Billed read IOPS:         |    1,968,068   |    2,002,329   |    1,963,438   |    1,998,816   |    1,663,817   |
Total Billed write IOPS:        |  118,214,667   |  118,556,285   |  118,888,575   |  118,448,552   |  115,240,044   |
Max loader tasks:               |     25         |     27         |     25         |     26         |     30        |
Max redoer tasks:               |     31         |     33         |     28         |     31         |     35         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off| sync commit off| sync commit off| sync commit off|
======================================================================================================================

20260408
======================================================================================================================
Build:                          |  4.1.0.25254   |  4.2.0.26011   |  4.2.2.26075   |  4.2.3.26092   |  4.2.4.26098   |
Number of records:              |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2348          |  2286          |  2256          |  2123          |  2254          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1793          |  1797          |  1791          |  1594          |  1779          |
Time to load 25M:               |     3.87 hours |     3.87 hours |     3.88 hours |     4.35 hours |     3.92 hours |
Records in dead-letter queue:   |     0          |     0          |     2          |     2          |     0          |
Total Billed read IOPS:         |    2,065,745   |    1,968,068   |    2,002,329   |    1,963,438   |    1,998,816   |
Total Billed write IOPS:        |  118,358,915   |  118,214,667   |  118,556,285   |  118,888,575   |  118,448,552   |
Max loader tasks:               |     37         |     25         |     27         |     25         |     26         |
Max redoer tasks:               |     37         |     31         |     33         |     28         |     31         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off| sync commit off| sync commit off| sync commit off|
======================================================================================================================

20260407
======================================================================================================================
Build:                          |  4.0.0.25224   |  4.1.0.25254   |  4.2.0.26011   |  4.2.2.26075   |  4.2.3.26092   |
Number of records:              |    25 M        |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2363          |  2348          |  2286          |  2256          |  2123          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1781          |  1793          |  1797          |  1791          |  1594          |
Time to load 25M:               |     3.9 hours  |     3.87 hours |     3.87 hours |     3.88 hours |     4.35 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     2          |     2          |
Total Billed read IOPS:         |    1,686,563   |    2,065,745   |    1,968,068   |    2,002,329   |    1,963,438   |
Total Billed write IOPS:        |  115,298,381   |  118,358,915   |  118,214,667   |  118,556,285   |  118,888,575   |
Max loader tasks:               |     39         |     37         |     25         |     27         |     25         |
Max redoer tasks:               |     39         |     37         |     31         |     33         |     28         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | sync commit off| sync commit off| sync commit off| sync commit off| sync commit off|
======================================================================================================================

20260112
======================================================================================================================
Build:                          |  3.10.3-24159  |  4.0.0.25224   |  4.1.0.25254   |  4.2.0.25317   |  4.2.0.26011   |
Number of records:              |    21ish M     |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2444          |  2363          |  2348          |  2164          |  2286          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1937          |  1781          |  1793          |  1717          |  1797          |
Time to load 25M:               |adj  3.58 hours |     3.9 hours  |     3.87 hours |     4.05 hours |     3.87 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |adj     956,488 |    1,686,563   |    2,065,745   |    2,001,818   |    1,968,068   |
Total Billed write IOPS:        |adj 109,449,993 |  115,298,381   |  118,358,915   |  118,573,811   |  118,214,667   |
Max loader tasks:               |     44         |     39         |     37         |     33         |     25         |
Max redoer tasks:               |     38         |     39         |     37         |     35         |     31         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                | IO opt - AMD   |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                |                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                |                | sync commit off| sync commit off| sync commit off| sync commit off|
======================================================================================================================


20251122
======================================================================================================================
Build:                          |  3.10.3-24159  |  4.0.0.25224   |  4.1.0.25254   |  4.2.0.25317   |  4.2.0.25325   |
Number of records:              |    21ish M     |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2444          |  2363          |  2348          |  2164          |  2295          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1937          |  1781          |  1793          |  1717          |  1726          |
Time to load 25M:               |adj  3.58 hours |     3.9 hours  |     3.87 hours |     4.05 hours |     4.02 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |adj     956,488 |    1,686,563   |    2,065,745   |    2,001,818   |    1,905,801   |
Total Billed write IOPS:        |adj 109,449,993 |  115,298,381   |  118,358,915   |  118,573,811   |  117,781,128   |
Max loader tasks:               |     44         |     39         |     37         |     33         |     31        |
Max redoer tasks:               |     38         |     39         |     37         |     35         |     35         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                | IO opt - AMD   |    IO opt      |    IO opt      |    IO opt      |  IAM - IO opt  |
                                |                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                |                | sync commit off| sync commit off| sync commit off| sync commit off|
======================================================================================================================

20251111
=====================================================================================================
Build:                          |  3.10.3-24159  |  4.0.0.25224   |  4.1.0.25254   |  4.2.0.25317   |
Number of records:              |    21ish M     |    25 M        |    25 M        |    25 M        |
Peak:                           |  2444          |  2363          |  2348          |  2164          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1937          |  1781          |  1793          |  1717          |
Time to load 25M:               |adj  3.58 hours |     3.9 hours  |     3.87 hours |     4.05 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |adj     956,488 |    1,686,563   |    2,065,745   |    2,001,818   |
Total Billed write IOPS:        |adj 109,449,993 |  115,298,381   |  118,358,915   |  118,573,811   |
Max loader tasks:               |     44         |     39         |     37         |     33         |
Max redoer tasks:               |     38         |     39         |     37         |     35         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                | IO opt - AMD   |    IO opt      |    IO opt      |    IO opt      |
                                |                | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                |                | sync commit off| sync commit off| sync commit off|
=====================================================================================================


20250915
====================================================================================
Build:                          |  3.10.3-24159  |  4.0.0.25224   |  4.1.0.25254   |
Number of records:              |    21ish M     |    25 M        |    25 M        |
Peak:                           |  2444          |  2363          |  2348          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1937          |  1781          |  1793          |
Time to load 25M:               |adj  3.58 hours |     3.9 hours  |     3.87 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |
Total Billed read IOPS:         |adj     956,488 |    1,686,563   |    2,065,745   |
Total Billed write IOPS:        |adj 109,449,993 |  115,298,381   |  118,358,915   |
Max loader tasks:               |     44         |     39         |     37         |
Max redoer tasks:               |     38         |     39         |     37         |
Notes:                          | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                | IO opt - AMD   |    IO opt      |    IO opt      |
                                |                | 25% CPU loader | 25% CPU loader |
                                |                | sync commit off| sync commit off|
====================================================================================

20250813
=======================================================================================================================================
Build:                          |  3.10.3-24159  |  3.12.3.24323  |  4.0.0.25132   |  4.0.0.25160   |  4.0.0.25160   |  4.0.0.25224   |
Number of records:              |    21ish M     |    21ish M     |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2444          |  2015          |  2427          |  2478          |  2467          |  2363          |
Warm-up:                        |     0 mins     |    29 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |  1749          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1937          |  1582          |  1727          |  1920          |  1920          |  1781          |
Time to load 25M:               |adj  3.58 hours |adj  4.38 hours |     4 hours    |     3.62 hours |     3.62 hours |     3.9 hours  |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |adj     956,488 |adj    652,299  |    2,391,877   |    2,203,875   |    1,857,300   |    1,686,563   |
Total Billed write IOPS:        |adj 109,449,993 |adj 114,957,667 |  128,618,481   |  119,148,514   |  116,793,455   |  115,298,381   |
Max loader tasks:               |     44         |     40         |     30         |     37         |     38         |     39         |
Max redoer tasks:               |     38         |     40         |     43         |     43         |     44         |     39         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge |   serverless   | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                | IO opt - AMD   |                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                |                |                |                | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                |                |                |                | sync commit off| sync commit off| sync commit off|
=======================================================================================================================================

20250612
======================================================================================================================
Build:                          |  3.10.3-24159  |  3.12.3.24323  |  4.0.0.25132   |  4.0.0.25160   |  4.0.0.25160   |
Number of records:              |    21ish M     |    21ish M     |    25 M        |    25 M        |    25 M        |
Peak:                           |  2444          |  2015          |  2427          |  2478          |  2467          |
Warm-up:                        |     0 mins     |    29 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |  1749          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1937          |  1582          |  1727          |  1920          |  1920          |
Time to load 25M:               |adj  3.58 hours |adj  4.38 hours |     4 hours    |   3.62 hours   |   3.62 hours   |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |adj     956,488 |adj    652,299  |    2,391,877   |    2,203,875   |    1,857,300   |
Total Billed write IOPS:        |adj 109,449,993 |adj 114,957,667 |  128,618,481   |  119,148,514   |  116,793,455   |
Max loader tasks:               |     44         |     40         |     30         |     37         |     38         |
Max redoer tasks:               |     38         |     40         |     43         |     43         |     44         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge |   serverless   | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                | IO opt - AMD   |                |    IO opt      |    IO opt      |    IO opt      |
                                |                |                |                | 25% CPU loader | 25% CPU loader |
                                |                |                |                | sync commit off| sync commit off|
======================================================================================================================

20250610
=======================================================================================================================================
Build:                          |  3.10.3-24159  |  3.12.3.24323  |  4.0.0.25132   |  4.0.0.25132   |  4.0.0.25132   |  4.0.0.25160   |
Number of records:              |    21ish M     |    21ish M     |    25 M        |    25 M        |    25 M        |    25 M        |
Peak:                           |  2444          |  2015          |  2427          |  2499          |  2483          |  2478          |
Warm-up:                        |     0 mins     |    29 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |  1749          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1937          |  1582          |  1727          |  1820          |  1772          |  1920          |
Time to load 20M:               |     3.1 hours  |     3.67 hours |     4 hours    |   3.8 hours    |   3.9 hours    |   3.62 hours   |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |      828,136   |      546,056   |    2,391,877   |    2,496,854   |    2,458,397   |    2,203,875   |
Total Billed write IOPS:        |   94,762,780   |   96,234,006   |  128,618,481   |  128,271,910   |  128,175,673   |  119,148,514   |
Max loader tasks:               |     44         |     40         |     30         |     36         |     36         |     37         |
Max redoer tasks:               |     38         |     40         |     43         |     43         |     39         |     43         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge |   serverless   | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                | IO opt - AMD   |                |    IO opt      |    IO opt      |    IO opt      |    IO opt      |
                                |                |                |                | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                |                |                |                |                | sync commit off| sync commit off|
=======================================================================================================================================

20250515
======================================================================================================================
Build:                          |  3.10.3-24159  |  3.12.3.24323  |  4.0.0.25132   |  4.0.0.25132   |  4.0.0.25132   |
Number of records:              |    25 M        |    24ish M     |    25 M        |    25 M        |    25 M        |
Peak:                           |  2444          |  2015          |  2427          |  2499          |  2483          |
Warm-up:                        |     0 mins     |    29 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |  1749          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1937          |  1582          |  1727          |  1820          |  1772          |
Time to load 20M:               |     3.1 hours  |     3.67 hours |     4 hours    |   3.8 hours    |   3.9 hours    |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |      828,136   |      546,056   |    2,391,877   |    2,496,854   |    2,458,397   |
Total Billed write IOPS:        |   94,762,780   |   96,234,006   |  128,618,481   |  128,271,910   |  128,175,673   |
Max loader tasks:               |     44         |     40         |     30         |     36         |     36         |
Max redoer tasks:               |     38         |     40         |     43         |     43         |     39         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge |   serverless   | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                | IO opt - AMD   |                |    IO opt      |    IO opt      |    IO opt      |
                                |                |                |                | 25% CPU loader | 25% CPU loader |
                                |                |                |                |                | sync commit off|
======================================================================================================================

20250514
======================================================================================================================
Build:                          |  3.8.0-23303   |  3.10.3-24159  |  3.12.3.24323  |  4.0.0.25064   |  4.0.0.25132   |
Number of records:              |   20M          |    25 M        |    24ish M     |    25 M        |    25 M        |
Peak:                           |  5222          |  2444          |  2015          |  4266          |  2427          |
Warm-up:                        |     0 mins     |     0 mins     |    29 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |  1749          |   n/a          |   n/a          |
Average over entire run:        |  4597          |  1937          |  1582          |  3521          |  1727          |
Time to load 20M:               |    1.22 hours  |     3.1 hours  |     3.67 hours |     1.97 hours |     4 hours    |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |           31   |      828,136   |      546,056   |           44   |    2,391,877   |
Total Billed write IOPS:        |   80,844,597   |   94,762,780   |   96,234,006   |  121,551,476   |  128,618,481   |
Max loader tasks:               |     64         |     44         |     40         |     78         |     30         |
Max redoer tasks:               |     31         |     38         |     40         |    143         |     43         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |
                                |db.r6id.24xlarge| db.r6i.8xlarge |   serverless   | db.r6i.24xlarge| db.r6i.8xlarge |
                                |     IO opt     | IO opt - AMD   |                | IO opt - AMD   |    IO opt      |
======================================================================================================================

20250306
=====================================================================================================
Build:                          |  3.8.0-23303   |  3.10.3-24159  |  3.12.3.24323  |  4.0.0.25064   |
Number of records:              |   20M          |    25 M        |    24ish M     |    25 M        |
Peak:                           |  5222          |  2444          |  2015          |  4266          |
Warm-up:                        |     0 mins     |     0 mins     |    29 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |  1749          |   n/a          |
Average over entire run:        |  4597          |  1937          |  1582          |  3521          |
Time to load 20M:               |    1.22 hours  |     3.1 hours  |     3.67 hours |     1.97 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |           31   |      828,136   |      546,056   |           44   | <-odd
Total Billed write IOPS:        |   80,844,597   |   94,762,780   |   96,234,006   |  121,551,476   |
Max loader tasks:               |     64         |     44         |     40         |     78         | <-lots of processes
Max redoer tasks:               |     31         |     38         |     40         |    143         | <-lots of processes
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst |
                                |db.r6id.24xlarge| db.r6i.8xlarge |   serverless   | db.r6i.24xlarge|
                                |     IO opt     | IO opt - AMD   |                | IO opt - AMD   |
=====================================================================================================

==================================================================
Build:                          |  2.8.2-21243  |  3.8.0-23258   |
Peak:                           |  2635         |  5565          |
Average over entire run:        |  1401         |  3141          |
Time to load 20M:               |     4.0 hours |  1.77 hours    |
==================================================================

20241120
=====================================================================================================
Build:                          |  3.8.3-24043   |  3.10.4-24184  |  3.12.1.24295  |  3.12.3.24323  |
Number of records:              |    20 M        |    25 M        |    25 M        |    24ish M     |
Number of records loaded:       | 20000000       | 21645223       | 21645223       | 20928140       |
Peak:                           |  6004          |  2382          |  2049          |  2015          |
Warm-up:                        |    10 mins     |    31 mins     |    15 mins     |    29 mins     |
Average after warm-up:          |  4116          |  2025          |  1690          |  1749          |
Average over entire run:        |  3758          |  1776          |  1612          |  1582          |
Time to load 20M:               |     1.47 hours |     3.4 hours  |     3.73 hours |     3.67 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |      669,101   |       18,904   |      574,897   |      546,056   |
Total Billed write IOPS:        |   81,852,443   |   96,558,504   |   99,307,108   |   96,234,006   |
Max loader tasks:               |     83         |     42         |     36         |     40         |
Max redoer tasks:               |     56         |     43         |     37         |     40         |
Notes:                          | multi DB inst  | single DB inst | single DB inst | single DB inst |
                                |   serverless   |   serverless   |   serverless   |   serverless   |
=====================================================================================================


20241021
======================================================================================================================
Build:                          |  3.8.3-24043   |  3.10.3-24159  |  3.10.4-24184  |  3.12.1-24281  |  3.12.1.24295  |
Number of records:              |    20 M        |    25 M        |    25 M        |    25 M        |    25 M        |
Number of records loaded:       | 20000000       | 21645223       | 21645223       | 21645223       | 21645223       |
Peak:                           |  6004          |  5309          |  2382          |  2049          |  2049          |
Warm-up:                        |    10 mins     |    25 mins     |    31 mins     |    29 mins     |    15 mins     |
Average after warm-up:          |  4116          |  4492          |  2025          |  1816          |  1690          |
Average over entire run:        |  3758          |  3530          |  1776          |  1659          |  1612          |
Time to load 20M:               |     1.47 hours |     1.7 hours  |     3.4 hours  |     3.62 hours |     3.73 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |      669,101   |      508,216   |       18,904   |      576,546   |      574,897   |
Total Billed write IOPS:        |   81,852,443   |  100,824,689   |   96,558,504   |   98,743,472   |   99,307,108   |
Max loader tasks:               |     83         |    100         |     42         |     38         |     36         |
Max redoer tasks:               |     56         |     76         |     43         |     38         |     37         |
Notes:                          | multi DB inst  | multi DB inst  | single DB inst | single DB inst | single DB inst |
                                |   serverless   |   serverless   |   serverless   |   serverless   |   serverless   |
======================================================================================================================

20241007
=====================================================================================================
Build:                          |  3.8.3-24043   |  3.10.3-24159  |  3.10.4-24184  |  3.12.1-24281  |
Number of records:              |    20 M        |    25 M        |    25 M        |    25 M        |
Number of records loaded:       | 20000000       | 21645223       | 21645223       | 21645223       |
Peak:                           |  6004          |  5309          |  2382          |  2049          |
Warm-up:                        |    10 mins     |    25 mins     |    31 mins     |    29 mins     |
Average after warm-up:          |  4116          |  4492          |  2025          |  1816          |
Average over entire run:        |  3758          |  3530          |  1776          |  1659          |
Time to load 20M:               |     1.47 hours |     1.7 hours  |     3.4 hours  |     3.62 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |      669,101   |      508,216   |       18,904   |      576,546   |
Total Billed write IOPS:        |   81,852,443   |  100,824,689   |   96,558,504   |   98,743,472   |
Max loader tasks:               |     83         |    100         |     42         |     38         |
Max redoer tasks:               |     56         |     76         |     43         |     38         |
Notes:                          | multi DB inst  | multi DB inst  | single DB inst | single DB inst |
                                |   serverless   |   serverless   |   serverless   |   serverless   |
=====================================================================================================

Diagnostic runs:
20240702
====================================================================================
Build:                          |  3.10.1.24135  |  3.10.3-24163  |  3.10.4-24184  |
Number of records:              |    25 M        |    25 M        |    25 M        |
Peak:                           |  2501          |  2404          |  2382          |
Warm-up:                        |    25 mins     |    29 mins     |    31 mins     |
Average after warm-up:          |  2197          |  2139          |  2025          |
Average over entire run:        |  1937          |  1896          |  1776          |
Time to load 20M:               |     3.1 hours  |     3.2 hours  |     3.4 hours  |
Records in dead-letter queue:   |     0          |     0          |     0          |
Total Billed read IOPS:         |      607,778   |      149,894   |       18,904   |
Total Billed write IOPS:        |   99,726,985   |   96,757,579   |   96,558,504   |
Max loader tasks:               |     45         |     44         |     42         |
Max redoer tasks:               |     43         |     43         |     43         |
Notes:                          | single DB inst | single DB inst | single DB inst |
                                |   serverless   |   serverless   |   serverless   |
====================================================================================


2x M perf test run:
20240610
===================================================================
Build:                          |  3.8.3-24043   |  3.10.3-24159  |
Number of records:              |    20 M        |    25 M        |
Peak:                           |  6004          |  5309          |
Warm-up:                        |    10 mins     |    25 mins     |
Average after warm-up:          |  4116          |  4492          |
Average over entire run:        |  3758          |  3530          |
Time to load 20M:               |     1.47 hours |     1.7 hours  |
Records in dead-letter queue:   |     0          |     0          |
Total Billed read IOPS:         |      669,101   |      508,216   |
Total Billed write IOPS:        |   81,852,443   |  100,824,689   |
Max loader tasks:               |     83         |    100         |
Max redoer tasks:               |     56         |     76         |
Notes:                          | multi DB inst  | multi DB inst  |
                                |   serverless   |   serverless   |
===================================================================

2x M perf test run:
20240607
===================================================================
Build:                          |  3.10.0-24115  |  3.10.3-24159  |
Number of records:              |    20 M        |    25 M        |
Peak:                           |  2627          |  2444          |
Warm-up:                        |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |
Average over entire run:        |  2314          |  1937          |
Time to load 20M:               |     2.4 hours  |     3.1 hours  |
Records in dead-letter queue:   |     0          |     0          |
Total Billed read IOPS:         |      672,562   |      828,136   |
Total Billed write IOPS:        |   84,355,485   |   94,762,780   |
Max loader tasks:               |     30         |     44         |
Max redoer tasks:               |     40         |     38         |
Notes:                          | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge |
                                | IO opt - AMD   | IO opt - AMD   |
===================================================================


20M perf test run:
20240425
=======================================================================================================================================
Build:                          |  3.8.2-24009   |  3.8.3-24043   |  3.8.3-24043   |  3.9.0-24058   |  3.9.1-24074   |  3.10.0-24115  |
Peak:                           |  2704          |  2955          |  6004          |  2736          |  2679          |  2627          |
Warm-up:                        |     0 mins     |    12 mins     |    10 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |  2665          |  4116          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  2640          |  2499          |  3758          |  2350          |  2321          |  2314          |
Time to load 20M:               |     2.1 hours  |     2.21 hours |     1.47 hours |     2.35 hours |     2.38 hours |     2.4 hours  |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |      308,590   |      498,257   |      669,101   |      167,371   |      724,890   |      672,562   |
Total Billed write IOPS:        |   78,831,249   |   87,776,206   |   81,852,443   |   74,908,026   |   84,475,715   |   84,355,485   |
Max loader tasks:               |     40         |     41         |     83         |     42         |     30         |     30         |
Max redoer tasks:               |     43         |     42         |     56         |     40         |     31         |     40         |
Notes:                          | single DB inst | single DB inst | multi DB inst  | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge |   serverless   |   serverless   | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                | IO opt - AMD   |                |                | IO opt - AMD   | IO opt - AMD   | IO opt - AMD   |
=======================================================================================================================================


20240315
======================================================================================================================
Build:                          |  3.8.2-24009   |  3.8.3-24043   |  3.8.3-24043   |  3.9.0-24058   |  3.9.1-24074   |
Peak:                           |  2704          |  2955          |  6004          |  2736          |  2679          |
Warm-up:                        |     0 mins     |    12 mins     |    10 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |  2665          |  4116          |   n/a          |   n/a          |
Average over entire run:        |  2640          |  2499          |  3758          |  2350          |  2321          |
Time to load 20M:               |     2.1 hours  |     2.21 hours |     1.47 hours |     2.35 hours |     2.38 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |      308,590   |      498,257   |      669,101   |      167,371   |      724,890   |
Total Billed write IOPS:        |   78,831,249   |   87,776,206   |   81,852,443   |   74,908,026   |   84,475,715   |
Max loader tasks:               |     40         |     41         |     83         |     42         |     30         |
Max redoer tasks:               |     43         |     42         |     56         |     40         |     31         |
Notes:                          | single DB inst | single DB inst | multi DB inst  | single DB inst | single DB inst |
                                | db.r6i.8xlarge |   serverless   |   serverless   | db.r6i.8xlarge | db.r6i.8xlarge |
                                | IO opt - AMD   |                |                | IO opt - AMD   | IO opt - AMD   |
======================================================================================================================



20240228
======================================================================================================================
Build:                          |  3.8.2-24009   |  3.8.2-24011   |  3.8.3-24043   |  3.8.3-24043   |  3.9.0-24058   |
Peak:                           |  2704          |  2708          |  2955          |  6004          |  2736          |
Warm-up:                        |     0 mins     |     0 mins     |    12 mins     |    10 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |  2665          |  4116          |   n/a          |
Average over entire run:        |  2640          |  2355          |  2499          |  3758          |  2350          |
Time to load 20M:               |     2.1 hours  |     2.35 hours |     2.21 hours |     1.47 hours |     2.35 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |      308,590   |      689,234   |      498,257   |      669,101   |      167,371   |
Total Billed write IOPS:        |   78,831,249   |   84,635,912   |   87,776,206   |   81,852,443   |   74,908,026   |
Max loader tasks:               |     40         |     35         |     41         |     83         |     42         |
Max redoer tasks:               |     43         |     37         |     42         |     56         |     40         |
Notes:                          | single DB inst | single DB inst | single DB inst | multi DB inst  | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge |   serverless   |   serverless   | db.r6i.8xlarge |
                                | IO opt - AMD   | IO opt - ARM   |                |                | IO opt - AMD   |
======================================================================================================================


20240213
=======================================================================================================================================
Build:                          |  3.8.0-23258   |  3.8.2-24009   |  3.8.2-24011   |  3.8.0-23258   |  3.8.3-24043   |  3.8.3-24043   |
Peak:                           |  2724          |  2704          |  2708          |  3010          |  2955          |  6004          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |    13 mins     |    12 mins     |    10 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |  2638          |  2665          |  4116          |
Average over entire run:        |  2393          |  2640          |  2355          |  2493          |  2499          |  3758          |
Time to load 20M:               |    2.32 hours  |     2.1 hours  |     2.35 hours |     2.23 hours |     2.21 hours |     1.47 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |      192,839   |      308,590   |      689,234   |      229,730   |      498,257   |      669,101   |
Total Billed write IOPS:        |   74,549,743   |   78,831,249   |   84,635,912   |   85,411,348   |   87,776,206   |   81,852,443   |
Max loader tasks:               |     40         |     40         |     35         |     45         |     41         |     83         |
Max redoer tasks:               |     23         |     43         |     37         |     25         |     42         |     56         |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst | multi DB inst  |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |   serverless   |   serverless   |   serverless   |
                                |     IO opt     | IO opt - AMD   | IO opt - ARM   |                |                |                |
=======================================================================================================================================



20240112
====================================================================================
Build:                          |  3.8.0-23258   |  3.8.2-24009   |  3.8.2-24011   |
Peak:                           |  2724          |  2704          |  2708          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  2393          |  2640          |  2355          |
Time to load 20M:               |    2.32 hours  |     2.1 hours  |     2.35 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |
Total Billed read IOPS:         |      192,839   |      308,590   |      689,234   |
Total Billed write IOPS:        |   74,549,743   |   78,831,249   |   84,635,912   |
Max loader tasks:               |     40         |     40         |     35         |
Max redoer tasks:               |     23         |     43         |     37         |
Notes:                          | single DB inst | single DB inst | single DB inst |
                                | db.r6i.8xlarge | db.r6i.8xlarge | db.r6i.8xlarge |
                                |     IO opt     | IO opt - AMD   | IO opt - ARM   |
====================================================================================

20231219
=====================================================================================================
Build:                          |  3.8.0-23284   |  3.8.0-23284   |  3.8.0-23303   |  3.8.0-23303   |
Peak:                           |  3447          |  3916          |  3900          |  3001          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  2999          |  3231          |  3413          |  2665          |
Time to load 20M:               |     1.85 hours |     1.73 hours |     1.63 hours |     2.08 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |           72   |            6   |            6   |           32   |
Total Billed write IOPS:        |  143,587,589   |   61,417,763   |   63,067,972   |   71,227,988   |
Max loader tasks:               |     40         |     52         |           46   |           36   |
Max redoer tasks:               |     13         |     13         |           15   |           12   |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst |
  r7g - graviton3               | db.r7g.12xlarge| db.r7g.16xlarge|db.r6gd.16xlarge|db.r6gd.12xlarge|
  r6g - graviton2               |     IO opt     |     IO opt     |     IO opt     |     IO opt     |
=====================================================================================================

20231218
======================================================================================================================
Build:                          |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23303   |  3.8.0-23258   |  3.8.0-23303   |
Peak:                           |  5216          |  8597          |  5301          |  5392          |  5222          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  4662          |  6962          |  4613          |  4553          |  4597          |
Time to load 20M:               |    1.20 hours  |    48 Mins     |     1.2  hours |    1.22 hours  |    1.22 hours  |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |           35   |           23   |           32   |           13   |           31   |
Total Billed write IOPS:        |   75,637,378   |   38,441,895   |   80,968,617   |   58,882,169   |   80,844,597   |
Max loader tasks:               |     77         |     125        |           68   |     75         |     64         |
Max redoer tasks:               |     20         |      28        |           17   |     14         |     31         |
Notes:                          | single DB inst |    multi DB    | single DB inst | single DB inst | single DB inst |
                                | db.r6i.32xlarge| db.r6i.32xlarge|db.r6id.32xlarge| db.r6i.24xlarge|db.r6id.24xlarge|
                                |     IO opt     |     IO opt     |     IO opt     |     IO opt     |     IO opt     |
======================================================================================================================


====================================================================================
Build:                          |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23284   | <----
Peak:                           |  3326          |  4578          |  4618          | This is a
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     | hybrid install
Average after warm-up:          |   n/a          |   n/a          |   n/a          | the database
Average over entire run:        |  2893          |  3871          |  3864          | was intel, but
Time to load 20M:               |    1.92 hours  |    1.45 hours  |    1.43 hours  | loaders and
Records in dead-letter queue:   |     0          |     0          |     0          | redoers were
Total Billed read IOPS:         |            9   |           45   |            6   | graviton
Total Billed write IOPS:        |   32,287,062   |   80,902,551   |   65,678,413   |
Max loader tasks:               |     44         |     59         |     51         |
Max redoer tasks:               |     14         |     14         |     18         |
Notes:                          | single DB inst | single DB inst | single DB inst |
                                | db.r6i.12xlarge| db.r6i.16xlarge| db.r6i.16xlarge|
                                |     IO opt     |     IO opt     |     IO opt     |
====================================================================================
Build:                          |  3.8.0-23284   |  3.8.0-23284   |  3.8.0-23284   |
Peak:                           |  3447          |  3872          |  3916          |
Warm-up:                        |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  2999          |  3159          |  3231          |
Time to load 20M:               |     1.85 hours |     1.77 hours |     1.73 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |
Total Billed read IOPS:         |           72   |           32   |            6   |
Total Billed write IOPS:        |  143,587,589   |   80,455,417   |   61,417,763   |
Max loader tasks:               |     40         |     52         |     52         |
Max redoer tasks:               |     13         |     13         |     13         |
Notes:                          | single DB inst | single DB inst | single DB inst |
                                | db.r7g.12xlarge| db.r7g.16xlarge| db.r7g.16xlarge|
                                |     IO opt     |     IO opt     |     IO opt     |
====================================================================================



========================================================================================================================================================
Build:                          |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |
Peak:                           |  5845          |  2724          |  3326          |  4578          |  5392          |  5216          |  8597          |
Warm-up:                        |     0.13 hours |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |  3800          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  3579          |  2393          |  2893          |  3871          |  4553          |  4662          |  6962          |
Time to load 20M:               |     1.55 hours |    2.32 hours  |    1.92 hours  |    1.45 hours  |    1.22 hours  |    1.20 hours  |    48 Mins     |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |    1,140,226   |      192,839   |            9   |           45   |           13   |           35   |           23   |
Total Billed write IOPS:        |  153,285,668   |   74,549,743   |   32,287,062   |   80,902,551   |   58,882,169   |   75,637,378   |   38,441,895   |
Max loader tasks:               |     78         |     40         |     44         |     59         |     75         |     77         |     125        |
Max redoer tasks:               |     27         |     23         |     14         |     14         |     14         |     20         |      28        |
Notes:                          | 30% loader cpu | single DB inst | single DB inst | single DB inst | single DB inst | single DB inst |    multi DB    |
                                |V1 DB 2-192 ACU | db.r6i.8xlarge | db.r6i.12xlarge| db.r6i.16xlarge| db.r6i.24xlarge| db.r6i.32xlarge| db.r6i.32xlarge|
                                |                |     IO opt     |     IO opt     |     IO opt     |     IO opt     |     IO opt     |     IO opt     |
========================================================================================================================================================
Build:                          |                |  3.8.0-23284   |  3.8.0-23284   |  3.8.0-23284   |
Peak:                           |                |  2962          |  3447          |  3872          |
Warm-up:                        |                |     0 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |                |   n/a          |   n/a          |   n/a          |
Average over entire run:        |                |  2640          |  2999          |  3159          |
Time to load 20M:               |                |     2.1 hours  |     1.85 hours |     1.77 hours |
Records in dead-letter queue:   |                |     0          |     0          |     0          |
Total Billed read IOPS:         |                |      371,525   |           72   |           32   |
Total Billed write IOPS:        |                |   79,550,498   |  143,587,589   |   80,455,417   |
Max loader tasks:               |                |     38         |     40         |     52         |
Max redoer tasks:               |                |     25         |     13         |     13         |
Notes:                          |                | single DB inst | single DB inst | single DB inst |
                                |                | db.r7g.8xlarge | db.r7g.12xlarge| db.r7g.16xlarge|
                                |                |     IO opt     |     IO opt     |     IO opt     |
=====================================================================================================


=======================================================================================================================================
Build:                          |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |
Peak:                           |  5845          |  8847          |  4309          |  2511          |  3326          |  4578          |
Warm-up:                        |     0.13 hours |     0 mins     |     0 mins     |     1 mins     |     0 mins     |     0 mins     |
Average after warm-up:          |  3800          |   n/a          |   n/a          |  2263          |   n/a          |   n/a          |
Average over entire run:        |  3579          |  6872          |  3151          |  2271          |  2893          |  3871          |
Time to load 20M:               |     1.55 hours |    48 Mins     |    1.77 hours  |    2.45 hours  |    1.92 hours  |    1.45 hours  |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |    1,140,226   |           21   |      138,795   |      383,053   |            9   |           45   |
Total Billed write IOPS:        |  153,285,668   |   43,889,497   |   81,025,325   |   80,747,403   |   32,287,062   |   80,902,551   |
Max loader tasks:               |     78         |     123        |     52         |     37         |     44         |     59         |
Max redoer tasks:               |     27         |      18        |      9         |     14         |     14         |     14         |
Notes:                          | 30% loader cpu |pre-loaded queue|pre-loaded queue|   single DB    | single DB inst | single DB inst |
                                |V1 DB 2-192 ACU | db.r6i.32xlarge| db.r6i.4xlarge | db.r6i.8xlarge | db.r6i.12xlarge| db.r6i.16xlarge|
                                |                |     IO opt     |     IO opt     |     IO opt     |     IO opt     |     IO opt     |
=======================================================================================================================================


==========================================================================================================================================================================================
Build:                          |  3.7.0-23235   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |
Peak:                           |  4132          |  5845          |  5565          |  6489          |  8847          |  7798          |  4309          |  7798          |  4262          |
Warm-up:                        |     0.6  hours |     0.13 hours |     0.18 hours |     0.00 hours |     0.00 hours |     0.07 hours |     0 hours    |     0.07 hours |     3 mins     |
Average after warm-up:          |  3327          |  3800          |  3527          |  N/A           |  N/A           |  6162          |   n/a          |  6162          |  3128          |
Average over entire run:        |  2938          |  3579          |  3141          |  3791          |  6872          |  5851          |  3151          |  5851          |  2852          |
Time to load 20M:               |     1.88 hours |     1.55 hours |     1.77 hours |     1.47 hours |    48 Mins     |    57 Mins     |    1.77 hours  |    57 Mins     |    1.95 hours  |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |      270,154   |    1,140,226   |    1,292,359   |           21   |           21   |           19   |      138,795   |           19   |       67,497   |
Total Billed write IOPS:        |   89,706,883   |  153,285,668   |   69,182,119   |   67,048,111   |   43,889,497   |   81,479,603   |   81,025,325   |   81,479,603   |   78,283,087   |
Max loader tasks:               |     60         |     78         |     84         |     55         |     123        |    113         |     52         |    113         |     49         |
Max redoer tasks:               |     13         |     27         |     30         |     14         |      18        |     20         |      9         |     20         |      7         |
Notes:                          | sz_sqs_consumer| 30% loader cpu | 30% loader cpu | provisioned    |pre-loaded queue|pre-loaded queue|pre-loaded queue|pre-loaded queue|pre-loaded queue|
                                |sz_simple_redoer|V1 DB 2-192 ACU |V1 DB 2-192 ACU | db.r6i.32xlarge| db.r6i.32xlarge| db.r6i.32xlarge| db.r6i.4xlarge | db.r6i.32xlarge| db.r6i.4xlarge |
                                |                |                |                |     IO opt     |     IO opt     |   no IO opt    |     IO opt     |   no IO opt    |   no IO opt    |
==========================================================================================================================================================================================

=======================================================================================================================================
Build:                          |  3.5.0.23044   |  3.6.0.23160   |  3.6.0.23160   |  3.8.0-23258   |  3.8.0-23258   |  3.8.0-23258   |
Peak:                           |  3430          |  4231          |  4266          |  3495          |  3020          |  3010          |
Warm-up:                        |     0.45 hours |     0.35 hours |     0.48 hours |     0.02 hours |     0.23 hours |     0.22 hours |
Average after warm-up:          |  2741          |  2802          |  3559          |  2760          |  2375          |  2638          |
Average over entire run:        |  2415          |  2488          |  3137          |  2760          |  2240          |  2493          |
Time to load 20M:               |     2.33 hours |     2.22 hours |     1.77 hours |     2.0  hours |     2.48 hours |     2.23 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |   21,704,226   |     73,021,926 |    7,958,177   |      166,939   |      846,564   |      229,730   |<- changed to volume read IOPS
Total Billed write IOPS:        |   69,134,272   |     94,894,153 |   48,696,085   |   84,804,069   |   67,755,672   |   85,411,348   |<- changed to volume write IOPS
Max loader tasks:               |    65          |    54          |     62         |     42         |     70         |     45         |(AWS doesn't have "Billed" IOPS
Max redoer tasks:               |    11          |     9          |     12         |     25         |     28         |     25         | stat available any more)
Notes:                          | sz_sqs_consumer|    go-load     | sz_sqs_consumer| 30% loader cpu | 20% loader cpu | 30% loader cpu |
                                |sz_simple_redoer|sz_simple_redoer|sz_simple_redoer|  DB 64-64 ACU  |  DB 2-128 ACU  |  DB 2-128 ACU  |
=======================================================================================================================================


=======================================================================================================================================================
Build:                          |  2.8.2-21243  |  2.8.8-22088   |  3.0.0-22119   |  3.2.0-22229   |  3.3.0.22245   |  3.4.0.22352   |  3.4.0.23002   |
Peak:                           |  2635         |  2588          |  2868          |  3235          |  3165          |  2887          |  2944          |
Warm-up:                        |     2 hours   |     1.62 hours |     0.67 hours |     0.48 hours |     0.5  hours |     0.58 hours |     0.43 hours |
Average after warm-up:          |  2204         |  2303          |  1967          |  2745          |  2614          |  2438          |  2529          |
Average over entire run:        |  1401         |  1572          |  1667          |  2331          |  2222          |  2083          |  2208          |
Time to load 20M:               |     4.0 hours |     3.5 hours  |     3.32 hours |     2.37 hours |     2.48 hours |     2.65 hours |     2.5  hours |
Records in dead-letter queue:   |     0         |     0          |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |               |                |   87,380,092   |    8,075,496   |   19,287,696   |   34,298,747   |   7,456,800    |
Total Billed write IOPS:        |               |                |  148,886,718   |  116,664,154   |   94,608,757   |  103,727,910   |  64,280,349    |
Notes:                          |               |                |                | embedded       | embedded       | embedded       | embedded       |
                                |               |                |                | senzing        | senzing        | senzing        | senzing        |
=======================================================================================================================================================

=======================================================================================================================================
Build:                          |  3.4.0.23002   |  3.4.0.23002   |  3.4.0.23005   |  3.4.0.23005   |  3.5.0.23044   |  3.4.0.23005   |
Peak:                           |  2944          |  2992          |  3609          |  3579          |  3430          |  4278          |
Warm-up:                        |     0.43 hours |     0.37 hours |     0.38 hours |     0.38 hours |     0.45 hours |     0.02 hours |
Average after warm-up:          |  2529          |  2513          |  3056          |  3128          |  2741          |  3113          |
Average over entire run:        |  2208          |  2278          |  2653          |  2729          |  2415          |  3086          |
Time to load 20M:               |     2.5  hours |     2.43 hours |     2.08 hours |     2.03 hours |     2.33 hours |     1.92 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |   7,456,800    |   33,650,705   |   24,320,628   |    8,524,304   |   21,704,226   |  not recorded  |
Total Billed write IOPS:        |  64,280,349    |   89,414,998   |   64,445,602   |   65,619,220   |   69,134,272   |  not recorded  |
Max loader tasks:               |                |                |    68          |    63          |    65          |    58          |
Max redoer tasks:               |                |                |     8          |    12          |    11          |    10          |
Notes:                          | embedded       | sz_sqs_consumer| sz_sqs_consumer|sz_simple_redoer| sz_sqs_consumer| sz_sqs_consumer|
                                | senzing        |prefetch=threads|   2-384 ACU    |                |sz_simple_redoer|sz_simple_redoer|
=======================================================================================================================================


======================================================================================================================
Build:                          |  3.4.0.23002   |  3.4.0.23002   |  3.4.0.23002   |  3.4.0.23002   |  3.4.0.23005   |
Peak:                           |  2944          |  2870          |  2992          |  2922          |  2284          |
Warm-up:                        |     0.43 hours |     0.58 hours |     0.37 hours |     0.3  hours |     0.5  hours |
Average after warm-up:          |  2529          |  2378          |  2513          |  2276          |  2053          |
Average over entire run:        |  2208          |  2070          |  2278          |  2089          |  1859          |
Time to load 20M:               |     2.5  hours |     2.67 hours |     2.43 hours |     2.39 hours |     2.98 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS:         |   7,456,800    |   34,812,188   |   33,650,705   |   36,419,618   |   2,740,754    |
Total Billed write IOPS:        |  64,280,349    |  113,205,429   |   89,414,998   |   74,157,822   |  60,978,671    |
Notes:                          | embedded       | sz_sqs_consumer| sz_sqs_consumer| sz_sqs_consumer| sz_sqs_consumer|
                                | senzing        |                |prefetch=threads|      40 threads| 1 db, 384 ACU  |
======================================================================================================================

==================================================
Build:                          |  3.4.0.22352   |
Peak:                           |  1353          |
Warm-up:                        |  never         | <- (we never reached 100000/min)
Average after warm-up:          |  n/a           |
Average over entire run:        |  1145          |
Time to load 20M:               |     4.83 hours |
Records in dead-letter queue:   |     0          |
Total Billed read IOPS:         |    1,800,853   | <- (none recorded for res)
Total Billed write IOPS:        |   72,894,806   | <- (none recorded for res)
Notes:                          | serverless v2  |
                                | postgres 14.5  |
==================================================

===================================================================
Build:                          |  3.4.0.22352   |  3.4.0.22352   |
Peak:                           |  2915          |  2092          |
Warm-up:                        |  0.45 hours    |  0.42 hours    |
Average after warm-up:          |  2691          |  1893          |
Average over entire run:        |  2364          |  1783          |
Time to load 20M:               |     2.33 hours |     3.1 hours  |
Records in dead-letter queue:   |     0          |     0          |
Total Billed read IOPS:         |        20,641  |       13,678   | <- (none recorded for v2 libfeat)
Total Billed write IOPS:        |   105,543,679  |   79,479,639   | <- (none recorded for v2 libfeat)
Notes:                          | serverless v1  | serverless v2  |
                                | postgres 11.23 | postgres 14.5  |
===================================================================

20M serverless v1 vs v2 at 64 ACU each:
===================================================================
Build:                          |  3.4.0.22352   |  3.4.0.22352   |
Peak:                           |  1405          |  1216          |
Warm-up:                        |   0.37 hours   |  0.37 hours    |
Average after warm-up:          |  1203          |  1059          |
Average over entire run:        |  1170          |  1042          |
Time to load 20M:               |     4.73 hours |     5.32 hours |
Records in dead-letter queue:   |     0          |     0          |
Total Billed read IOPS:         |     4,326,489  |    2,789,287   | <- (none recorded for v2 core)
Total Billed write IOPS:        |   146,430,085  |   99,698,417   | <- (none recorded for v2 core)
Notes:                          | serverless v1  | serverless v2  |
                                | postgres 11.23 | postgres 14.5  |
===================================================================



=======================================================================================================================================================
Build:                          |  2.8.2-21243  |  2.8.8-22088   |  3.2.0-22229   |  3.3.0.22245   |  3.4.0.22343   |  3.4.0.22343   |  3.4.0.22348   |
Peak:                           |  2635         |  2588          |  3235          |  3165          |  2891          |  2864          |  2873          |
Warm-up:                        |     2 hours   |     1.62 hours |     0.48 hours |     0.5  hours |     0.55 hours |     0.48 hours |     0.48 hours |
Average after warm-up:          |  2204         |  2303          |  2745          |  2614          |  2450          |  2473          |  2505          |
Average over entire run:        |  1401         |  1572          |  2331          |  2222          |  2096          |  2137          |  2151          |
Time to load 20M:               |     4.0 hours |     3.5 hours  |     2.37 hours |     2.48 hours |     2.63 hours |     2.58 hours |     2.57 hours |
Records in dead-letter queue:   |     0         |     0          |     0          |     0          |     1          |     3          |     0          |
Total Billed read IOPS:         |               |                |    8,075,496   |   19,287,696   |  27,556,292    |   25,631,592   |   25,591,272   |
Total Billed write IOPS:        |               |                |  116,664,154   |   94,608,757   |  57,402,959    |  106,383,644   |  106,162,689   |
Notes:                          |               |                | embedded       | embedded       | embedded       | embedded       | embedded       |
                                |               |                | senzing        | senzing        | senzing        | senzing        | senzing        |
=======================================================================================================================================================





=====================================================================================================================
Build:                          |  2.8.2-21243  |  2.8.8-22088   |  3.0.0-22119   |  3.1.0-22152   |  3.2.0-22201   |
Peak:                           |  2635         |  2588          |  2868          |  2736          |  2872          |
Warm-up:                        |     2 hours   |     1.62 hours |     0.75 hours |     0.9  hours |     0.9  hours |
Average after warm-up:          |  2204         |  2303          |  1967          |  2413          |  2468          |
Average over entire run:        |  1401         |  1572          |  1667          |  1862          |  1873          |
Time to load 20M:               |     4.0 hours |     3.5 hours  |     3.32 hours |     2.97 hours |     2.95 hours |
Records in dead-letter queue:   |     0         |     0          |     0          |     0          |     0          |
StreamLoader withinfo->ouputQ:  |   YES         |    NO          |    NO          |    NO          |    NO          |
Total Billed read IOPS          |               |                |   87,380,092   |   19,850,407   |   20,346,195   |
Total Billed write IOPS         |               |                |  148,886,718   |  120,464,308   |   93,738,844   |


=====================================================================================================================



=====================================================================================================================
=====================================================================================================================
=====================================================================================================================
=====================================================================================================================
=====================================================================================================================
100M perf test run:
=====================================================================================================================
=====================================================================================================================
=====================================================================================================================
=====================================================================================================================
=====================================================================================================================

20260723  4.4.0.26204 + RES_ENT.FEATURES (advisory ON) vs 4.4.0.26167 (advisory, no FEATURES).
          FEATURES did NOT fix the OKEY-split silent-orphan regression: 30 unresolved (vs
          40) — same mechanism (4 logged OKEY-orphans + 26 silent). FEATURES populated
          (61.1M/61.1M res_ent), ~no throughput cost. Clean comparators: 4.3.3.26191 / 3.13.1.
          Images self-built + immutable-tagged (:4.4.0-26204) — ends the tag-drift saga.
=====================================================================================================
Build:                          |  4.4.0.26167   |  4.3.3.26191   |  3.13.1.25323  |  4.4.0.26204   |
Peak:                           |  6074          |  5518          |  4639          |  5814          |
Average over entire run:        |  3365          |  3199          |  2529          |  3262          |
Time to load 100M:              |     8.25 hours |     8.68 hours |    10.98 hours |     8.52 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |
Volume read IOPS                |   33,226,016   |   34,413,817   |   45,951,166   |   40,413,738   |
Volume write IOPS               |  419,688,438   |  478,419,741   |  411,894,337   |  446,299,279   |
Max loader tasks:               |   165          |   172          |    96          |   169          |
Max redoer tasks:               |   157          |   174          |    66          |   106          |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge|
                                |   IO opt       |   IO opt       |   IO opt       |   IO opt       |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                | advisory ON    | advisory OFF   | advisory N/A   | advisory ON    |
                                | 2 vCPU/4 GB    | 2 vCPU/4 GB    | 4 vCPU/30 GB   | 2 vCPU/4 GB    |
                                |                |                |                | +RES_ENT.      |
                                |                |                |                | FEATURES(61.1M)|
                                | 40 unresolved  | 0 unresolved   | 0 unresolved ✅| 30 unresolved  |
                                | (silent OKEY   | (clean)        | (clean)        | (OKEY-split    |
                                |  orphan)       |                |                | PERSISTS: 4    |
                                |                |                |                | logged+26 sil.;|
                                |                |                |                | FEATURES≠fix)  |
                                |                |                |                | self-built,    |
                                |                |                |                | immutable tag  |
=====================================================================================================

20260722  GENUINE 3.13.1.25323 (3.x baseline, advisory N/A) vs the two genuine 4.x runs.
          3.x = cleanest correctness, slowest throughput. NB task sizing differs (3.x =
          4 vCPU/30 GB → 96 consumers; 4.x = 2 vCPU → ~165), so records/sec not
          task-size-matched. IOPS = ReadIOPS/WriteIOPS (per-instance), Sum.
=====================================================================================================
Build:                          |  4.1.0.25254   |  4.4.0.26167   |  4.3.3.26191   |  3.13.1.25323  |
Peak:                           |  4688          |  6074          |  5518          |  4639          |
Average over entire run:        |  2969          |  3365          |  3199          |  2529          |
Time to load 100M:              |     9.35 hours |     8.25 hours |     8.68 hours |    10.98 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |
Volume read IOPS                |   33,886,974   |   33,226,016   |   34,413,817   |   45,951,166   |
Volume write IOPS               |  473,285,471   |  419,688,438   |  478,419,741   |  411,894,337   |
Max loader tasks:               |    97          |   165          |   172          |    96          |
Max redoer tasks:               |    99          |   157          |   174          |    66          |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge|
                                |   IO opt       |   IO opt       |   IO opt       |   IO opt       |
                                | 25% CPU loader | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                |                | advisory ON    | advisory OFF   | advisory N/A   |
                                |                |                |                | (3.x)          |
                                |                |                |                | 4 vCPU/30 GB   |
                                |                |                |                | tasks          |
                                |                | 40 unresolved  | 0 unresolved   | 0 unresolved ✅|
                                |                | (silent OKEY   | (8k UNHANDLED, | CLEANEST:      |
                                |                |  orphan)       | 184k rollback) | deadlk 3,      |
                                |                |                |                | rollbk 241,    |
                                |                |                |                | 1 UNHANDLED;   |
                                |                |                |                | genuine, us-w-2|
=====================================================================================================

20260720  GENUINE 4.3.3.26191 (advisory OFF) vs 4.4.0.26167 (advisory ON). Both images
          verified 4.3.3.26191 (running-task digests). NB not a clean advisory A/B —
          version AND lock-mode differ. Supersedes the INVALID 20260716 "4.3.3" (hybrid).
=====================================================================================================
Build:                          |  4.0.0.25224   |  4.1.0.25254   |  4.4.0.26167   |  4.3.3.26191   |
Peak:                           |  4829          |  4688          |  6074          |  5518          |
Average over entire run:        |  2877          |  2969          |  3365          |  3199          |
Time to load 100M:              |     9.65 hours |     9.35 hours |     8.25 hours |     8.68 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |
Volume read IOPS                |   38,951,128   |   33,886,974   |   33,226,016   |   34,413,817   |
Volume write IOPS               |  474,989,850   |  473,285,471   |  419,688,438   |  478,419,741   |
Max loader tasks:               |    117         |    97          |   165          |   172          |
Max redoer tasks:               |    112         |    99          |   157          |   174          |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge|
                                |   IO opt       |   IO opt       |   IO opt       |   IO opt       |
                                |                | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                |                |                | advisory ON    | advisory OFF   |
                                |                |                | max_conn 10000 | max_conn 10000 |
                                |                |                |                | GENUINE 4.3.3  |
                                |                |                |                | (verified)     |
                                |                |                | 40 unresolved  | 0 unresolved ✅|
                                |                |                | (silent OKEY   | 0 advisory-lock|
                                |                |                |  orphan)       | errors; clean  |
                                |                |                |                | (8k UNHANDLED, |
                                |                |                |                | 184k rollback, |
                                |                |                |                | lost 0 records)|
=====================================================================================================

20260716  ⚠️ INVALID — the "4.3.3" column was a HYBRID (genuine 4.3.3.26191 consumer +
          MISLABELED 4.4.0.26196 redoer). Its numbers do NOT represent 4.3.3; ignore
          the 4.3.3 column for version comparison. Genuine 4.3.3 run pending a corrected
          image. (4.4.0.26167 column stands as a 4.4 run.) See run READMEs.
=====================================================================================================
Build:                          |  4.0.0.25224   |  4.1.0.25254   |  4.4.0.26167   |  4.3.3         |
Peak:                           |  4829          |  4688          |  6074          |  5613          |
Average over entire run:        |  2877          |  2969          |  3365          |  3255          |
Time to load 100M:              |     9.65 hours |     9.35 hours |     8.25 hours |     8.51 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |
Volume read IOPS                |   38,951,128   |   33,886,974   |   33,226,016   |   39,627,193   |
Volume write IOPS               |  474,989,850   |  473,285,471   |  419,688,438   |  467,163,158   |
Max loader tasks:               |    117         |    97          |   165          |   187          |
Max redoer tasks:               |    112         |    99          |   157          |   138          |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge|
                                |   IO opt       |   IO opt       |   IO opt       |   IO opt       |
                                |                | 25% CPU loader | 25% CPU loader | 25% CPU loader |
                                |                |                | advisory mode  | ⚠️ HYBRID/INVALID|
                                |                |                | (feature ON)   | 4.3.3 consumer +|
                                |                |                | max_conn 10000 | 4.4.0.26196     |
                                |                |                |                | redoer (mislbl) |
                                |                |                | 40 unresolved  | numbers NOT     |
                                |                |                | (silent OKEY   | valid for 4.3.3;|
                                |                |                |  orphan; clean | ignore column   |
                                |                |                |  err logs)     | (was: 12 unres, |
                                |                |                |                | 2.08M rollbacks)|
                                |                |                | confounded A/B: version + lock-mode both differ |
=====================================================================================================

20260715
=====================================================================================================
Build:                          |  3.9.1.24074   |  4.0.0.25224   |  4.1.0.25254   |  4.4.0.26167   |
Peak:                           |  5053          |  4829          |  4688          |  6074          |
Average over entire run:        |  2067          |  2877          |  2969          |  3365          |
Time to load 100M:              |    13.43 hours |     9.65 hours |     9.35 hours |     8.25 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |
Volume read IOPS                |   46,846,823   |   38,951,128   |   33,886,974   |   33,226,016   |
Volume write IOPS               |  413,350,943   |  474,989,850   |  473,285,471   |  419,688,438   |
Max loader tasks:               |           53   |    117         |    97          |   165          |
Max redoer tasks:               |           75   |    112         |    99          |   157          |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst |
                                | db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge|
                                |                |                | 25% CPU loader | 25% CPU loader |
                                |   IO opt       |   IO opt       |   IO opt       |   IO opt       |
                                |                |                |                | advisory lock  |
                                |                |                |                | max_conn 10000 |
                                |                |                |                | 40 unresolved  |
=====================================================================================================

20250916
=====================================================================================================
Build:                          |  3.8.0.23303   |  3.9.1.24074   |  4.0.0.25224   |  4.1.0.25254   |
Peak:                           |  5358          |  5053          |  4829          |  4688          |
Warm-up:                        |     0.0  hours |     0.0  hours |     0.0  hours |     0.0  hours |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1856          |  2067          |  2877          |  2969          |
Time to load 100M:              |    14.97 hours |    13.43 hours |     9.65 hours |     9.35 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |
Volume read IOPS                |   23,253,554   |   46,846,823   |   38,951,128   |   33,886,974   |
Volume write IOPS               |  389,707,354   |  413,350,943   |  474,989,850   |  473,285,471   |
Max loader tasks:               |           69   |           53   |    117         |    97          |
Max redoer tasks:               |           60   |           75   |    112         |    99          |
Notes:                          | single DB inst | single DB inst | single DB inst | single DB inst |
                                |db.r6id.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge|
                                |                |                |                | 25% CPU loader |
                                |   IO opt       |   IO opt       |   IO opt       |   IO opt       |
=====================================================================================================

20250813
====================================================================================
Build:                          |  3.8.0.23303   |  3.9.1.24074   |  4.0.0.25224   |
Peak:                           |  5358          |  5053          |  4829          |
Warm-up:                        |     0.0  hours |     0.0  hours |     0.0  hours |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1856          |  2067          |  2877          |
Time to load 100M:              |    14.97 hours |    13.43 hours |     9.65 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |
Volume read IOPS                |   23,253,554   |   46,846,823   |   38,951,128   |
Volume write IOPS               |  389,707,354   |  413,350,943   |  474,989,850   |
Max loader tasks:               |           69   |           53   |   117          |
Max redoer tasks:               |           60   |           75   |   112          |
Notes:                          | single DB inst | single DB inst | single DB inst |
                                |db.r6id.24xlarge| db.r6i.24xlarge| db.r6i.24xlarge|
                                |   IO opt       |   IO opt       |   IO opt       |
====================================================================================

20250307
====================================================================================
Build:                          |  3.8.0.23303   |  3.9.1.24074   |  4.0.0.25065   |
Peak:                           |  5358          |  5053          |  2483          |
Warm-up:                        |     0.0  hours |     0.0  hours |     0.0  hours |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  1856          |  2067          |   788          |
Time to load 100M:              |    14.97 hours |    13.43 hours |    35.25 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |
Volume read IOPS                |   23,253,554   |   46,846,823   |  205,865,075   |
Volume write IOPS               |  389,707,354   |  413,350,943   |  606,453,122   |
Max loader tasks:               |           69   |           53   |    33          |
Max redoer tasks:               |           60   |           75   |    30          |
Notes:                          | single DB inst | single DB inst | single DB inst |
                                |db.r6id.24xlarge| db.r6i.24xlarge| db.r6i.8xlarge | <-- note small database
                                |   IO opt       |   IO opt       |   IO opt       |
====================================================================================


20240315
====================================================================================
Build:                          |  3.8.0.23303   |  3.8.0.23303   |  3.9.1.24074   |
Peak:                           |  5268          |  5358          |  5053          |
Warm-up:                        |     0.0  hours |     0.0  hours |     0.0  hours |
Average after warm-up:          |   n/a          |   n/a          |   n/a          |
Average over entire run:        |  2440          |  1856          |  2067          |
Time to load 100M:              |    11.37 hours |    14.97 hours |    13.43 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |
Volume read IOPS                |   10,132,919   |   23,253,554   |   46,846,823   |
Volume write IOPS               |   64,709,674   |  389,707,354   |  413,350,943   |
Max loader tasks:               |    83          |           69   |           53   |
Max redoer tasks:               |   124          |           60   |           75   |
Notes:                          | single DB inst | single DB inst | single DB inst |
                                | db.r6i.32xlarge|db.r6id.24xlarge| db.r6i.24xlarge|
                                |   IO opt       |   IO opt       |   IO opt       |
====================================================================================

20231220
===================================================================
Build:                          |  3.8.0.23303   |  3.8.0.23303   |
Peak:                           |  5268          |  5358          |
Warm-up:                        |     0.0  hours |     0.0  hours |
Average after warm-up:          |   n/a          |   n/a          |
Average over entire run:        |  2440          |  1856          |
Time to load 100M:              |    11.37 hours |    14.97 hours |
Records in dead-letter queue:   |     0          |     0          |
Volume read IOPS                |   10,132,919   |   23,253,554   |
Volume write IOPS               |   64,709,674   |  389,707,354   |
Max loader tasks:               |    83          |           69   |
Max redoer tasks:               |   124          |           60   |
Notes:                          | single DB inst | single DB inst |
                                | db.r6i.32xlarge|db.r6id.24xlarge|
                                |   IO opt       |   IO opt       |
===================================================================


======================================================================================================================
Build:                          |  3.5.0-23044   |  3.6.0.23160   |  3.7.0.23235   |  3.8.0.23303   |  3.8.0.23303   |
Peak:                           |  3426          |  4274          |  4039          |  5840          |  5268          |
Warm-up:                        |    0.33 hours  |     0.25 hours |     0.35 hours |     0.15 hours |     0.0  hours |
Average after warm-up:          |  1238          |  1543          |  1254          |  1448          |   n/a          |
Average over entire run:        |  1232          |  1533          |  1246          |  1452          |  2440          |
Time to load 100M:              |    22.53 hours |    18.12 hours |    22.27 hours |    19.25 hours |    11.37 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |
Volume read IOPS                |   882,035,913  |  834,099,266   |   52,810,611   |   51,285,770   |   10,132,919   |
Volume write IOPS               |   455,594,372  |  630,115,766   |  440,730,877   |  411,956,606   |   64,709,674   |
Max loader tasks:               |    60          |    63          |    59          |    99          |    83          |
Max redoer tasks:               |    19          |    20          |    18          |    46          |   124          |
Notes:                          | sz_sqs_consumer|                |                |                | single DB inst |
                                |sz_simple_redoer|                |                |                | db.r6i.32xlarge|
                                |                |                |                |                |   IO opt       |
======================================================================================================================


========================================================================================================================================================
Build:                          |  2.8.8-22088   |  3.0.0-22102   |  3.0.0-22110   |  3.4.0-22350   |  3.4.0-23002   |  3.5.0-23044   |  3.5.0-23084   |
Peak:                           |  2665          |  2745          |  2858          |  3017          |  2967          |  3426          | not collected  |
Warm-up:                        |     1.13 hours |     1.45 hours |    0.92 hours  |    0.47 hours  |    0.47 hours  |    0.33 hours  | not collected  |
Average after warm-up:          |  1548          |  1665          |  1797          |  1630          |  1439          |  1238          | not collected  |
Average over entire run:        |  1497          |  1575          |  1727          |  1606          |  1421          |  1232          |  1345          |
Time to load 100M:              |    23.12 hours |    17.67 hours |    16.07 hours |    17.28 hours |    19.53 hours |    22.53 hours |    20.65 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS          |                |                |                |  768,870,955   | 1,199,978,286  |   882,035,913  | not collected  |
Total Billed write IOPS         |                |                |                |  656,884,630   |   672,190,198  |   455,594,372  | not collected  |
Max loader tasks:               |                |                |    68          |    63          |    65          |    60          |    62          |
Max redoer tasks:               |                |                |     8          |    12          |    11          |    19          |    21          |
Notes:                          |                |                |                |                |                | sz_sqs_consumer|                |
                                |                |                |                |                |                |sz_simple_redoer|                |
========================================================================================================================================================


========================================================================================================================================================
Build:                          |  2.8.8-22088   |  3.0.0-22102   |  3.0.0-22110   |  3.4.0-22350   |  3.4.0-23002   |  3.5.0-23044   |  3.5.0-23044   |
Peak:                           |  2665          |  2745          |  2858          |  3017          |  2967          |  3400          |  3426          |
Warm-up:                        |     1.13 hours |     1.45 hours |    0.92 hours  |    0.47 hours  |    0.47 hours  |    0.32 hours  |    0.33 hours  |
Average after warm-up:          |  1548          |  1665          |  1797          |  1630          |  1439          |  1259          |  1238          |
Average over entire run:        |  1497          |  1575          |  1727          |  1606          |  1421          |  1254          |  1232          |
Time to load 100M:              |    23.12 hours |    17.67 hours |    16.07 hours |    17.28 hours |    19.53 hours |    22.13 hours |    22.53 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |     0          |     0          |
Total Billed read IOPS          |                |                |                |  768,870,955   | 1,199,978,286  |   799,229,585  |   882,035,913  |
Total Billed write IOPS         |                |                |                |  656,884,630   |   672,190,198  |   471,872,715  |   455,594,372  |
Max loader tasks:               |                |                |    68          |    63          |    65          |    66          |    60          |
Max redoer tasks:               |                |                |     8          |    12          |    11          |    18          |    19          |
Notes:                          |                |                |                |                |                | sz_sqs_consumer| sz_sqs_consumer|
                                |                |                |                |                |                |sz_simple_redoer|sz_simple_redoer|
========================================================================================================================================================

100M perf test run (old):
======================================================================================================================
Build:                          |  2.8.8-22088   |  3.0.0-22102   |  3.0.0-22110   |  3.4.0-22350   |  3.4.0-23002   |
Peak:                           |  2665          |  2745          |  2858          |  3017          |  2967          |
Warm-up:                        |     1.13 hours |     1.45 hours |    0.92 hours  |    0.47 hours  |    0.47 hours  |
Average after warm-up:          |  1548          |  1665          |  1797          |  1630          |  1439          |
Average over entire run:        |  1497          |  1575          |  1727          |  1606          |  1421          |
Time to load 100M:              |    23.12 hours |    17.67 hours |    16.07 hours |    17.28 hours |    19.53 hours |
Records in dead-letter queue:   |     0          |     0          |     0          |     0          |     0          |
StreamLoader withinfo->ouputQ:  |    NO          |    NO          |    NO          |    NO          |    NO          |
Redoer withinfo->ouputQ:        |   YES          |   YES          |    NO          |    NO          |    NO          |
Total Billed read IOPS          |                |                |                |  768,870,955   | 1,199,978,286  |
Total Billed write IOPS         |                |                |                |  656,884,630   |   672,190,198  |
======================================================================================================================

