#!/usr/bin/env bash
# cf-graphql.sh: read-only Cloudflare GraphQL Analytics query.
#
# Usage:
#   cf-graphql.sh [token options] QUERYFILE --vars JSON [--window-hours N]
#
#   QUERYFILE         A query file, such as queries/tls-by-host.graphql.
#   --vars JSON       GraphQL variables, such as
#                     '{"zone":"ZONE_ID","from":"2026-01-01T00:00:00Z","to":"2026-01-03T00:00:00Z","host":"www.example.com"}'
#                     The query text is sent unchanged; values travel only as variables.
#   --window-hours N  Window size when splitting (default 24).
#
# Token options (see cf-lib.sh): --token-file FILE, or --env-file FILE
# --env-var NAME, or $CF_API_TOKEN.
#
# When the variables carry "from" and "to" (format 2026-01-01T00:00:00Z) and
# the range is longer than one window, the query runs once per window and
# the output is {"windows": N, "errors": [...], "groups": [...]}, with the
# count of identical dimension sets summed across windows. Each window keeps
# its own limit, so a merged top list can miss rows that were below the limit
# in every window. A single-window run prints the raw response.
#
# Queries only; GraphQL mutations are refused.

set -o pipefail
set +x
# shellcheck source-path=SCRIPTDIR source=cf-lib.sh
. "$(dirname "$0")/cf-lib.sh"

case "${1:-}" in -h | --help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac
cf_load_token "$@"
set -- "${CF_ARGS[@]}"
QF=""
VARS='{}'
HOURS=24
while [ $# -gt 0 ]; do
  case $1 in
    -h | --help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
    --vars) VARS=${2:?}; shift ;;
    --window-hours) HOURS=${2:?}; shift ;;
    -*) cf_die "unknown option $1" ;;
    *) [ -z "$QF" ] || cf_die "give one QUERYFILE"; QF=$1 ;;
  esac
  shift
done
[ -r "$QF" ] || cf_die "cannot read QUERYFILE"
command -v jq >/dev/null || cf_die "needs jq"
jq -e 'type == "object"' <<<"$VARS" >/dev/null 2>&1 || cf_die "--vars must be a JSON object"
grep -qiE '^[[:space:]]*mutation' "$QF" && cf_die "refusing a mutation"

post() { # post VARS_JSON: one query; prints the response
  jq -n --rawfile q "$QF" --argjson v "$1" '{query: $q, variables: $v}' |
    cf_curl -X POST -H 'Content-Type: application/json' --data @- "$CF_API/graphql"
}

windows=$(jq -r --argjson h "$HOURS" '
  if has("from") and has("to") then
    (.from | fromdateiso8601) as $f | (.to | fromdateiso8601) as $t | ($h * 3600) as $w
    | if $t - $f > $w then range($f; $t; $w) | [todate, ([. + $w, $t] | min | todate)] | @tsv else empty end
  else empty end' <<<"$VARS") || cf_die "from/to must look like 2026-01-01T00:00:00Z"

if [ -z "$windows" ]; then
  out=$(post "$VARS") || cf_die "request failed"
  printf '%s\n' "$out"
  if jq -e '.errors | length > 0' <<<"$out" >/dev/null 2>&1; then exit 1; fi
  exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
i=0
while IFS=$'\t' read -r from to; do
  i=$((i + 1))
  v=$(jq -c --arg f "$from" --arg t "$to" '.from = $f | .to = $t' <<<"$VARS")
  post "$v" | jq -c --arg f "$from" --arg t "$to" '. + {window: {from: $f, to: $t}}' >"$tmp/$(printf 'w%04d.json' "$i")" ||
    cf_die "request failed for window $from"
done <<<"$windows"

jq -s '{
  windows: length,
  errors: [.[] | select((.errors | length) > 0) | {window, errors}],
  groups: ([.[] | .. | objects | select(has("count") and has("dimensions"))]
    | group_by(.dimensions)
    | map({count: (map(.count) | add), dimensions: .[0].dimensions})
    | sort_by(-.count))
}' "$tmp"/w*.json
