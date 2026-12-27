-- =============================================================================
-- validate-distsql.sql  —  data-integrity sanity checks after a load completes,
-- adapted for the v5 DISTSQL (Aggregate-SQL) store schema.
-- BOTH queries should return ZERO rows. Any rows = records that didn't resolve
-- cleanly (orphans / dangling membership) — investigate before trusting the run.
--
-- distsql schema notes (vs szcore/legacysql):
--   * No OBS_ENT / RES_ENT_OKEY / RES_ENT tables. Membership lives on OBS:
--       OBS(ENT_SRC_KEY,DSRC_ID) PK, OBS.RES_ENT_ID = homed entity (NULL = unhomed).
--   * Resolved entity is ENTITY(RES_ENT_ID PK).
--   * DSRC_RECORD links to OBS by (ENT_SRC_KEY, DSRC_ID).
-- =============================================================================
\set ON_ERROR_STOP on
\timing on

-- 1) DSRC_RECORDs that never resolved cleanly: no OBS row, or OBS left unhomed.
SELECT dr.record_id, dr.dsrc_id, o.res_ent_id
FROM   dsrc_record dr
LEFT JOIN obs o ON o.ent_src_key = dr.ent_src_key AND o.dsrc_id = dr.dsrc_id
WHERE  o.ent_src_key IS NULL        -- loaded record with no observation
   OR  o.res_ent_id IS NULL;        -- observation not homed to any entity (orphan)

-- 2) OBS rows homed to a RES_ENT_ID that has no ENTITY row (dangling membership):
SELECT o.ent_src_key, o.dsrc_id, o.res_ent_id
FROM   obs o
LEFT JOIN entity e ON e.res_ent_id = o.res_ent_id
WHERE  o.res_ent_id IS NOT NULL
  AND  e.res_ent_id IS NULL;
