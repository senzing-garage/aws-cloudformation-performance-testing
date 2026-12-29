# 25M distsql read-offload (read replica) — 5.0.0.26362 — ⛔ BLOCKED

**Date:** 2026-12-29  **Stack:** `perf-25m-v5-dsql-ro`  **Build:** 5.0.0.26362 (PR #3220)
**Intent:** A/B follow-up to the 2026-12-28 writer-only distsql run — same 25M load with
`EnableReadOnlyConnection=true` (Aurora reader + distsql `preferReadReplica` read-offload).

## Result: BLOCKED by an engine bug on Aurora

Read-offload crash-loops the combined consumer. The engine's replica-lag probe calls the
pre-PostgreSQL-10 function `pg_last_xlog_receive_location()`, which Aurora rejects
(`0A000`) → `SENZ1001` fatal → container exit 255. Every task died after ~39 records; the
25M queue never drained; writer/reader both idle (~0.55% CPU). No performance data was
produced. The writer-only run on the same build (2026-12-28) was clean — this path only
runs with read-offload on.

Full analysis + fix direction + scoping questions for the engine team:
**`data/CAPTURE-for-brian-readoffload-aurora-bug.md`**

## Topology (as deployed)

- Single Aurora PostgreSQL provisioned cluster, 2× `db.r6i.8xlarge`, both us-east-2a
  (writer + reader co-located, so no Aurora cross-AZ synchronous-commit penalty).
- distsql store port; advisory locks; redo 20%; 20 threads/proc.
- Read-offload = two-host CONNECTION + `?preferReadReplica=true`.

## Artifacts

- `data/CAPTURE-for-brian-readoffload-aurora-bug.md` — the write-up for Brian.
- `data/consumer-logs-readoffload-crash.txt.gz` — all 16 crashed consumer streams
  (~15:50–15:58Z), credentials scrubbed. 64× `pg_last_xlog_receive_location`, 32× `SENZ1001`.

## Status / next steps

- Consumers scaled to 0, crash loop halted. DB dirtied (~hundreds of partial records) — no
  clean A/B salvageable on this stack. Stack pending teardown (Ron).
- Engine fix needed before any re-run; re-scope the read-offload-during-load goal with Brian
  first (see the two questions in the capture doc).
