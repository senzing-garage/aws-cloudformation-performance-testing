# Consumer-log capture for Brian — 25M distsql re-run on PR #3220

**Purpose:** regression re-test of the two abandoned-reevaluation bugs behind the
first distsql run's 553 ABANDONING reevaluations + 25 DLQ records, now that engine
**PR #3220 (GDEV-5465, `bem_distsql_reeval_abandon`)** is in a build.

**This run:** `perf-25m-v5-distsql`, Senzing **5.0.0.26362** (first build containing #3220),
distsql aggregate store port, Aurora PG `db.r6i.8xlarge` single writer, advisory lock mode,
combined consumer/redoer driver (same driver commit `82ca2b3f` as the 26357 first run — only
the engine changed).

**apiVersion proof (from the running consumer under load):**
`"apiVersion":"5.0.0.26362"` — logged in every `Engine stats` line (`"writePool":{"kind":"distsql"}`),
first seen 2026-12-28T20:06:09Z.

---

## Headline: the abandonment + DLQ symptoms are GONE

Scanned the full retained consumer logs over the run window
(2026-12-28 20:00Z → 2026-12-29 00:45Z, CloudWatch group `/senzing/perf-prov/perf-25m-v5-distsql`):

| signal | query (CloudWatch filter-pattern) | 26357 (pre-#3220) | **26362 (#3220)** |
|---|---|---:|---:|
| ABANDONING reevaluation | `"ABANDONING"` / `"ABANDONING reevaluation"` | 553 | **0** |
| DLQ records | DLQ `NumberOfMessagesSent` (lifetime) | 25 | **0** |
| SENZ0010 / retry-timeout | `"SENZ0010"`, `"retry timeout"` | 25 | **0** |
| REJECTING | `"REJECTING"` | 25 | **0** |
| CORRUPTION_FOUND | `"CORRUPTION"` | 0 | **0** |

- **DLQ was never touched.** `AWS/SQS NumberOfMessagesSent` for
  `perf-25m-v5-distsql-sqs-dead-letter` emitted **no datapoints** over the whole run
  (blank = zero traffic); live depth stayed `0/0` start to finish.
- The only `"dead-letter"` log hits (77) are each consumer task logging its configured
  DLQ URL once at startup (`DeadLetter: https://…-sqs-dead-letter`) — not rejects.

## Redo behavior

- Redo ran normally and **all of it resolved** — 25,969 `redo` log lines, 7,260
  `reevaluat*` lines, **0 abandonments**.
- **`sys_eval_queue` exact_rows = 0** at end of run (final-capture) — engine redo queue
  fully drained.
- Engine-stats sampled after input drain: 141 samples / 6 min with
  `active_threads=0, reevaluations=0, addedRecords=0` — fleet fully idle, no stuck redo.
- No `requeue` / `attempt`-counter log lines surfaced; nothing observed reaching a
  later-attempt / abandon path.

## Retryable DB contention (handled, 0 loss)

All non-fatal, all retried, confirmed 0 data loss (0 DLQ + 0-row integrity checks):

| | count |
|---|---:|
| 55P03 advisory-lock timeouts | 236  (26357 had 300) |
| deadlocks | 11 |
| ERROR log lines | 365 — **all one class:** `Pipelined statement N/N failed [ … canceling statement due to lock/statement timeout]` + `Connection found in aborted-transaction state (PQTRANS_INERROR)`. These are the log face of the 236+11 retryable timeouts/deadlocks. |
| WARN log lines | 3 — benign: `Redo fetcher stopping: shutdown requested or worker channel disconnected` (23:14:37Z, consumer shutdown) |

## Integrity (final-capture-distsql + validate-distsql)

- `validate-distsql.sql`: **both checks returned 0 rows** (no orphaned records, no orphaned entities).
- End-of-run counts: dsrc_record 25,000,000 · obs 24,999,937 · entity 21,124,120 ·
  relate 11,762,041 · sys_eval_queue 0 · candidate_key 506,811,963 · lib_feat 413,956,082.
- Throughput: 20:06:09→22:56:49, 25,000,000 records, **146,492 erpm / 2,441 rec/s**.

## One thing to look at: `entity_active (ent_state<>0) = 5`

Final-capture NOTICE reported **5** entities with `ent_state <> 0` while `sys_eval_queue = 0`.
Tiny (5 of 21.1M), nothing abandoned or dead-lettered, redo queue drained — but since
`ENT_STATE` flag handling is exactly what #3220 changes (bug #1: an abandoned entity had its
flag cleared as if reevaluated; the 26357 fragments showed `ENT_STATE left SET`), flagging
these 5 for Brian in case they're a residual worth a look rather than normal end-state.

## Full logs

Full consumer logs for the run were exported from CloudWatch before teardown:
`consumer-logs-26362.txt.gz` (all `service/consumer/*` streams, 2026-12-28 19:30Z → 2026-12-29 00:45Z).
