#!/usr/bin/env bash
# =============================================================================
# top-sql-by-cpu.sh -- Performance Insights "Top SQL by CPU" (+ wait-type split)
# for every instance in an Aurora cluster over a run window. Part of the standard
# perf run report (run it alongside final-capture; drop the output in data/).
#
# PI requires the 'admin' SSO profile -- the day-to-day 'ron' role lacks pi:*.
# Identifiers are the instances' DbiResourceId (not the DBInstanceIdentifier).
#
# Usage:
#   scripts/aurora-pg/top-sql-by-cpu.sh <cluster-id> <start-ISO8601Z> <end-ISO8601Z> [out-file]
# Example (run 1 window):
#   scripts/aurora-pg/top-sql-by-cpu.sh perf-dsql-ro1-aurora-senzing-core-cluster \
#     2026-12-30T17:09:00Z 2026-12-30T19:48:00Z \
#     results/<run-dir>/data/top-sql-by-cpu.txt
#
# Env overrides: AWS_PROFILE_PI (default admin), AWS_REGION_PI (default us-east-2),
#                TOPN (default 10).
# =============================================================================
set -euo pipefail
CID="${1:?cluster-id required}"
START="${2:?start time (ISO8601Z) required}"
END="${3:?end time (ISO8601Z) required}"
OUT="${4:-/dev/stdout}"
PROFILE="${AWS_PROFILE_PI:-admin}"
REGION="${AWS_REGION_PI:-us-east-2}"
TOPN="${TOPN:-10}"

pi() {  # $1 = DbiResourceId; remaining args appended (group-by / filter)
  aws pi describe-dimension-keys --service-type RDS --identifier "$1" \
    --start-time "$START" --end-time "$END" --metric db.load.avg "${@:2}" \
    --profile "$PROFILE" --region "$REGION"
}

fmt_sql() {
  python3 -I -c '
import sys, json
d = json.load(sys.stdin)
for i, k in enumerate(d.get("Keys", []), 1):
    s = " ".join(k["Dimensions"]["db.sql_tokenized.statement"].split())
    if len(s) > 120:
        s = s[:120] + "..."
    print("%2d. %7.2f  %s" % (i, k["Total"], s))
'
}

fmt_wait() {
  python3 -I -c '
import sys, json
d = json.load(sys.stdin)
print("  " + "  ".join("%s=%.1f" % (k["Dimensions"]["db.wait_event_type.name"], k["Total"]) for k in d["Keys"]))
'
}

{
  echo "# Top SQL by CPU -- Performance Insights (metric=db.load.avg, avg active sessions)"
  echo "# cluster = $CID"
  echo "# window  = $START .. $END"
  echo
  # Writer first (IsClusterWriter True sorts before False), then readers.
  while read -r inst isw; do
    [ -z "$inst" ] && continue
    role=$([ "$isw" = "True" ] && echo WRITER || echo READER)
    resid=$(aws rds describe-db-instances --db-instance-identifier "$inst" \
      --query "DBInstances[0].DbiResourceId" --output text --profile "$PROFILE" --region "$REGION")
    echo "==== $role  $inst  ($resid) ===="
    printf 'wait-type AAS:'
    pi "$resid" --group-by '{"Group":"db.wait_event_type","Limit":8}' | fmt_wait
    echo "top $TOPN SQL by CPU (AAS):"
    pi "$resid" --group-by "{\"Group\":\"db.sql_tokenized\",\"Limit\":$TOPN}" \
      --filter '{"db.wait_event_type.name":"CPU"}' | fmt_sql
    echo
  done < <(aws rds describe-db-clusters --db-cluster-identifier "$CID" \
            --query "DBClusters[0].DBClusterMembers[].[DBInstanceIdentifier,IsClusterWriter]" \
            --output text --profile "$PROFILE" --region "$REGION" | sort -k2 -r)
} | tee "$OUT"
