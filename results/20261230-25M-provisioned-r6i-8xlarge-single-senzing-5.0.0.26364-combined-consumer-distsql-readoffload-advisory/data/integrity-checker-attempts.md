# sz_integrity_checker run attempts — 25M distsql read-offload run 1

Binary: `sz_integrity_checker_7e711c2a19_x64.tar.gz` (Brian, via Slack; S3 copy was ACL-locked).
sha256 of extracted binary: `caa2924c2bfd0d61292cddd9d034050d40a0ec251f4410598f258987e8ead335` (verified).
Host: the in-VPC **sshd** container (cluster perf-dsql-ro1-cluster) — **Debian 13, glibc 2.41, OpenSSL 3.5.7**
(well past the glibc 2.38 / OpenSSL 3 bar; binary is self-contained, needs no Senzing runtime).
DB quiescent (consumers at 0, `sys_eval_queue` = 0 at capture). `engine.json` = the consumer engine config.

## Outcome: BLOCKED on the checker's redo-queue-depth probe (Brian's side)
Every variant aborts the same way **before any checks run**:
```
error: could not read redo queue depth: postgres connect failed: db error
```
exit 3, `checker.json` = 0 bytes. The **main Sql backend connects fine every time** (it resolves the correct
distsql topology — see below); only the *separate* redo-queue-depth probe can't connect.

### Variants tried
| # | config | result |
|---|--------|--------|
| 1 | `--config-json` distsql `distsql+aurorapostgresql://…?preferReadReplica=true`, `--qualify --require-quiescence` | redo probe fails |
| 2 | same but `?sslmode=require` (writer + SSL) | redo probe fails |
| 3 | `--connection postgresql://…?sslmode=require` (plain) | redo probe fails **and** mis-resolves to the **legacy normalized** schema (OBS_ENT/RES_ENT_OKEY/RES_FEAT_EKEY/RES_RELATE) — tables that don't exist in distsql |
| 4 | `--config-json` distsql, **no** `--qualify`/`--require-quiescence` | redo probe fails (hard abort — the redo read is not gated by those flags) |

Takeaways: (a) the **`--config-json` + `distsql+aurorapostgresql://` path is the only one that resolves the
correct distsql topology** — the `--connection` single-conn path defaults to the legacy schema. (b) the
redo-queue-depth read is a **mandatory pre-flight** with no skip flag (`--allow-unsettled` is Neo4j-only and
not wired to the redo gate). (c) `sslmode=require` on the main DSN does not reach the probe's connection.

### Correct distsql topology (resolved by variant 1/2/4, backend=Sql)
```
orphan_record                 DSRC_RECORD / OBS
unresolved_obs_ent            OBS / ENTITY
okey_without_res_ent          OBS / ENTITY
recordless_obs_ent            OBS / DSRC_RECORD
candidate_key_without_res_ent CANDIDATE_KEY / ENTITY
candidate_key_without_lib_feat CANDIDATE_KEY / LIB_FEAT
rel_ekey_without_res_ent      REL_EKEY / ENTITY
rel_ekey_rel_without_res_ent  REL_EKEY / ENTITY
```

### Open question for Brian
How should the redo-queue-depth probe connect against a **single Aurora distsql** cluster? It appears to form a
separate connection (not the main backend's) that fails on both the `distsql+aurorapostgresql` scheme and a
plain `postgresql://…?sslmode=require` DSN. Is there a way to point it at the writer / skip it, or is a checker
fix needed? Cluster is up and quiescent — any variant can be rerun in seconds.
