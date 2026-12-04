#!/usr/bin/env bash
# cf-api.sh: read-only Cloudflare API GET with pagination.
#
# Usage:
#   cf-api.sh [token options] [--quiet-count] PATH
#
#   PATH             API path after /client/v4, such as /zones or
#                    "/zones/ZONE_ID/dns_records?per_page=100".
#   --quiet-count    Skip the completeness warning (for non-list endpoints
#                    that return an array without result_info).
#
# Token options (see cf-lib.sh): --token-file FILE, or --env-file FILE
# --env-var NAME, or $CF_API_TOKEN.
#
# GET only: any other option is refused. List endpoints are followed through
# result_info.total_pages (or result_info.cursor) and the .result arrays are
# merged. A warning goes to stderr when result_info.total_count is missing or
# larger than the rows returned, since list endpoints have returned partial
# sets without saying so.

set -o pipefail
set +x
# shellcheck source-path=SCRIPTDIR source=cf-lib.sh
. "$(dirname "$0")/cf-lib.sh"

case "${1:-}" in -h | --help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac
cf_load_token "$@"
QUIET=0
path=""
for a in "${CF_ARGS[@]}"; do
  case $a in
    -h | --help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
    --quiet-count) QUIET=1 ;;
    -*) cf_die "GET only; refusing option $a" ;;
    *) [ -z "$path" ] || cf_die "give one PATH"; path=$a ;;
  esac
done
case $path in /*) ;; *) cf_die "PATH must start with /" ;; esac
command -v jq >/dev/null || cf_die "needs jq"

# with_param URL NAME VALUE: URL with NAME=VALUE set, replacing any earlier value.
with_param() {
  local base
  base=$(sed -E "s/([?&])$2=[^&]*&?/\1/; s/[?&]\$//" <<<"$1")
  case $base in *\?*) printf '%s&%s=%s' "$base" "$2" "$3" ;; *) printf '%s?%s=%s' "$base" "$2" "$3" ;; esac
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

n=1
p=$path
while :; do
  f=$tmp/$(printf 'p%04d.json' "$n")
  cf_get "$p" >"$f" || cf_die "request failed for $p"
  jq -e . "$f" >/dev/null 2>&1 || cf_die "response for $p is not JSON"
  [ "$(jq -r '.result | type' "$f")" = array ] || break
  pages=$(jq -r '.result_info.total_pages // empty' "$f")
  cursor=$(jq -r '(.result_info.cursor // .result_info.cursors.after // empty) | @uri' "$f")
  if [ -n "$pages" ] && [ "$n" -lt "$pages" ]; then
    p=$(with_param "$path" page $((n + 1)))
  elif [ -n "$cursor" ] && [ "$(jq '.result | length' "$f")" -gt 0 ]; then
    p=$(with_param "$path" cursor "$cursor")
  else
    break
  fi
  n=$((n + 1))
  [ "$n" -le 200 ] || { cf_warn "stopped after 200 pages"; break; }
done

merged=$(jq -s '
  .[0] + {
    success: all(.[]; .success == true),
    errors: [.[].errors[]?],
    result: (if (.[0].result | type) == "array" then [.[].result[]] else .[0].result end)
  }' "$tmp"/p*.json)
printf '%s\n' "$merged"

if [ "$(jq -r '.result | type' <<<"$merged")" = array ] && [ "$QUIET" = 0 ]; then
  rows=$(jq '.result | length' <<<"$merged")
  total=$(jq -r '.result_info.total_count // empty' <<<"$merged")
  if [ -z "$total" ]; then
    cf_warn "no result_info.total_count; cannot confirm that all $rows rows were returned"
  elif [ "$total" -gt "$rows" ]; then
    cf_warn "result_info.total_count is $total but $rows rows were returned; the list is partial"
  fi
fi
if [ "$(jq -r '.success' <<<"$merged")" != true ]; then
  cf_warn "API reported errors: $(jq -c '.errors' <<<"$merged")"
  exit 1
fi
