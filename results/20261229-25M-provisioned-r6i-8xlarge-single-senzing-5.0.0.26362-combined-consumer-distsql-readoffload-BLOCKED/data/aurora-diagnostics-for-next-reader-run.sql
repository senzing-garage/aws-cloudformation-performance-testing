-- Aurora lag-reporting diagnostics requested by Brian (GDEV-5432), 2026-12-29.
-- Capture on the NEXT reader run that reaches CREATE_COMPLETE: run EACH statement one at a
-- time on BOTH the writer and the reader endpoint, as the engine DB user (senzing), and keep
-- every result AND any error verbatim. All read-only. Goal: confirm how Aurora reports the
-- WAL/replay functions (Brian suspects Aurora returns the legacy name for pg_last_wal_receive_lsn()).
-- Could not be captured on the 2026-12-29 run: the reader was already deleted before the request arrived.

SELECT version(), aurora_version();
SELECT aurora_db_instance_identifier();
SELECT * FROM aurora_replica_status();
SELECT pg_is_in_recovery();
SELECT inet_server_addr(), inet_server_port();
SELECT pg_last_wal_receive_lsn();
SELECT pg_last_wal_replay_lsn();
SELECT pg_last_xact_replay_timestamp();
SELECT pg_current_wal_insert_lsn();
