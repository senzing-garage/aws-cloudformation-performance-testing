-- =============================================================================
-- final-capture-distsql.sql  —  EXACT end-of-run counts + throughput/erpm for
-- the report, adapted for the v5 DISTSQL store schema. Run ONCE, only after the
-- load is VERIFIED complete (input queue drained AND redo tail drained) and
-- AFTER the IO-metrics harness has taken its 20-final.sql snapshot, so these
-- full scans land OUTSIDE the measured window.
--
-- distsql schema notes (vs szcore/legacysql):
--   * Tables: ENTITY (was RES_ENT), OBS (was OBS_ENT), DSRC_RECORD, RELATE
--     (was RES_RELATE), SYS_EVAL_QUEUE (redo queue), CANDIDATE_KEY, LIB_FEAT,
--     REL_EKEY. No RES_ENT_OKEY (membership folded onto OBS.RES_ENT_ID).
--   * ENTITY.ENT_STATE <> 0 = flagged/active (was RES_ENT.ENT_STATE).
--   * DSRC_RECORD.FIRST_SEEN_DT is BIGINT epoch; unit auto-detected for erpm.
-- =============================================================================
\set ON_ERROR_STOP on
\timing on

-- --- Step 0a: OWNERSHIP ASSERTION (hard error, respects ON_ERROR_STOP) --------
DO $$
DECLARE
    bad text;
BEGIN
    SELECT string_agg(c.relname, ', ')
      INTO bad
      FROM pg_class c
     WHERE c.relname IN ('dsrc_record','obs','entity','relate',
                         'sys_eval_queue','candidate_key','lib_feat','rel_ekey')
       AND NOT ( pg_has_role(current_user, c.relowner, 'USAGE')
                 OR pg_has_role(current_user, 'pg_maintain', 'USAGE') );
    IF bad IS NOT NULL THEN
        RAISE EXCEPTION
          'final-capture aborted: current_user (%) cannot VACUUM: % — run as the Senzing table owner or a role in pg_maintain so VACUUM is not silently skipped (or comment out Steps 0a+0b).',
          current_user, bad;
    END IF;
END $$;

-- --- Step 0b: strip dead-tuple bloat + refresh reltuples ----------------------
-- VACUUM cannot run inside a transaction block -> top-level autocommit, one per
-- line. sys_eval_queue (redo delete-storm churn) needs it most.
VACUUM (ANALYZE) sys_eval_queue;
VACUUM (ANALYZE) dsrc_record;
VACUUM (ANALYZE) obs;
VACUUM (ANALYZE) entity;
VACUUM (ANALYZE) relate;
VACUUM (ANALYZE) candidate_key;
VACUUM (ANALYZE) lib_feat;

-- --- Step 1: FORCE a plain heap seq scan for count(*) in THIS session ----------
SET enable_seqscan       = on;
SET enable_indexonlyscan = off;
SET enable_indexscan     = off;
SET enable_bitmapscan    = off;

-- Each count is its own short statement.
SELECT now() AS at, 'dsrc_record'    AS relname, count(*) AS exact_rows FROM dsrc_record;
SELECT now() AS at, 'obs'            AS relname, count(*) AS exact_rows FROM obs;
SELECT now() AS at, 'entity'         AS relname, count(*) AS exact_rows FROM entity;
SELECT now() AS at, 'relate'         AS relname, count(*) AS exact_rows FROM relate;
SELECT now() AS at, 'sys_eval_queue' AS relname, count(*) AS exact_rows FROM sys_eval_queue;  -- expect ~0
SELECT now() AS at, 'candidate_key'  AS relname, count(*) AS exact_rows FROM candidate_key;
SELECT now() AS at, 'lib_feat'       AS relname, count(*) AS exact_rows FROM lib_feat;

-- entity_active: flagged/active entities (ENT_STATE <> 0). Dynamic + degrade to
-- n/a on any schema mismatch so it can't abort the rest of the capture.
DO $$
DECLARE n bigint;
BEGIN
  EXECUTE 'SELECT count(*) FROM entity WHERE ent_state <> 0' INTO n;
  RAISE NOTICE 'entity_active (ent_state<>0) exact_rows = %', n;
EXCEPTION WHEN others THEN
  RAISE NOTICE 'entity_active = n/a (not available on this schema: % %)', SQLSTATE, SQLERRM;
END $$;

-- --- Step 2: overall throughput / entity-resolutions per minute ---------------
-- FIRST_SEEN_DT is BIGINT epoch; auto-detect unit (s / ms / us) -> seconds.
WITH u AS (
  SELECT CASE WHEN max(first_seen_dt) > 1e15 THEN 1000000
              WHEN max(first_seen_dt) > 1e12 THEN 1000
              ELSE 1 END AS div,
         min(first_seen_dt) AS mn, max(first_seen_dt) AS mx, count(*) AS total
  FROM dsrc_record
)
SELECT to_timestamp(mn / div)                         AS load_start,
       to_timestamp(mx / div)                         AS load_end,
       (mx - mn) / div                                AS duration_s,
       total,
       total / (((mx - mn)::numeric / div) / 60)      AS erpm,
       (total / (((mx - mn)::numeric / div) / 60)) / 60 AS avg_erps
FROM u;

-- --- Restore planner defaults for this session --------------------------------
RESET enable_seqscan;
RESET enable_indexonlyscan;
RESET enable_indexscan;
RESET enable_bitmapscan;
