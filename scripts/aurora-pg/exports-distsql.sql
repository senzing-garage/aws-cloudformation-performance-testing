-- =============================================================================
-- exports-distsql.sql  —  detail CSVs to /tmp on the shell host, adapted for the
-- v5 DISTSQL store schema. \copy writes to the machine running psql (the sshd
-- shell), NOT the DB server. scp the files back to results/<run>/data afterward.
--
-- distsql schema notes (vs szcore/legacysql):
--   * DSRC_RECORD.FIRST_SEEN_DT is BIGINT epoch (NOT a timestamp). Unit is
--     auto-detected (s / ms / us) so the per-minute bucketing is correct.
--   * Per-observation match key lives on OBS.MATCH_KEY (was RES_ENT_OKEY.MATCH_KEY).
--   * Relationship match key lives on RELATE.MATCH_KEY (was RES_RELATE.MATCH_KEY).
-- =============================================================================
\set ON_ERROR_STOP on

-- Inserts per minute over the whole run (load-rate curve). File name kept as
-- dsrc_record.csv to match the results/ convention. FIRST_SEEN_DT epoch unit is
-- auto-detected from the max value (s<1e12, ms<1e15, else us).
\copy (WITH u AS (SELECT CASE WHEN max(first_seen_dt) > 1e15 THEN 1000000 WHEN max(first_seen_dt) > 1e12 THEN 1000 ELSE 1 END AS div FROM dsrc_record) SELECT date_trunc('minute', to_timestamp(dr.first_seen_dt / u.div)) AS time, count(*) AS inserts_per_minute FROM dsrc_record dr CROSS JOIN u GROUP BY 1 ORDER BY 1 DESC) TO '/tmp/dsrc_record.csv' WITH CSV HEADER

-- Match-key distribution — resolved entities (per-observation homing key) and
-- relationships:
\copy (SELECT match_key, count(*) FROM obs    GROUP BY match_key ORDER BY 2 DESC) TO '/tmp/match_key_ent.csv' WITH CSV HEADER
\copy (SELECT match_key, count(*) FROM relate GROUP BY match_key ORDER BY 2 DESC) TO '/tmp/match_key_rel.csv' WITH CSV HEADER

-- Raw stat sources (cumulative-since-epoch dumps, not deltas — for honest
-- cross-run IO numbers use the 10-baseline / 20-final harness). pg_stat_io is PG16+.
\copy (SELECT * FROM pg_stat_io WHERE reads <> 0 OR writes <> 0 OR extends <> 0) TO '/tmp/pg_stat_io.csv' WITH CSV HEADER
\copy (SELECT * FROM pg_stat_statements) TO '/tmp/pg_stat_statements.csv' WITH CSV HEADER

\echo 'Exports written to /tmp/*.csv on this host. scp them back to results/<run>/data.'
