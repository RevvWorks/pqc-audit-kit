#!/usr/bin/env bash
# cf-zone-report.sh: read-only summary of a zone's TLS, HTTPS and DNSSEC settings.
#
# Usage:
#   cf-zone-report.sh [token options] ZONE_ID
#
# Token options (see cf-lib.sh): --token-file FILE, or --env-file FILE
# --env-var NAME, or $CF_API_TOKEN.
#
# Prints one "key: value" line per setting: min_tls_version, tls_1_3, ssl,
# always_use_https, http3, 0rtt, origin_pqe (origin post-quantum
# encryption), dnssec and hsts. A setting the token cannot read prints
# "unavailable (reason)". GET requests only.

set -o pipefail
set +x
# shellcheck source-path=SCRIPTDIR source=cf-lib.sh
. "$(dirname "$0")/cf-lib.sh"

case "${1:-}" in -h | --help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac
cf_load_token "$@"
[ ${#CF_ARGS[@]} -eq 1 ] || { sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 2; }
Z=${CF_ARGS[0]}
[[ $Z =~ ^[0-9a-f]{32}$ ]] || cf_die "ZONE_ID must be 32 hex characters"
command -v jq >/dev/null || cf_die "needs jq"

# get PATH JQ_FILTER: the filter's output, or "unavailable (first API error)".
get() {
  local body
  body=$(cf_get "$1") || { echo "unavailable (request failed)"; return; }
  if jq -e '.success == true' <<<"$body" >/dev/null 2>&1; then
    jq -r "$2" <<<"$body"
  else
    echo "unavailable ($(jq -r '[.errors[]?.message] | first // "no details"' <<<"$body" 2>/dev/null))"
  fi
}

zone=$(get "/zones/$Z" '"\(.result.name) plan=\(.result.plan.name)"')
printf 'zone: %s\n' "$zone"

settings=$(cf_get "/zones/$Z/settings")
if jq -e '.success == true' <<<"$settings" >/dev/null 2>&1; then
  for s in min_tls_version tls_1_3 ssl always_use_https http3 0rtt; do
    printf '%s: %s\n' "$s" "$(jq -r --arg s "$s" '[.result[] | select(.id == $s) | .value] | first // "not listed" | tostring' <<<"$settings")"
  done
  printf 'hsts: %s\n' "$(jq -r '[.result[] | select(.id == "security_header") | .value.strict_transport_security] | first
    | if . == null then "not listed" else "enabled=\(.enabled) max_age=\(.max_age) include_subdomains=\(.include_subdomains) preload=\(.preload) nosniff=\(.nosniff)" end' <<<"$settings")"
else
  printf 'settings: unavailable (%s)\n' "$(jq -r '[.errors[]?.message] | first // "no details"' <<<"$settings" 2>/dev/null)"
fi

# Cloudflare replaced this setting with automatic key exchange to the origin;
# the legacy value is shown for reference. Check the dashboard for whether
# post-quantum hybrid to the origin is required.
printf 'origin_pqe_legacy: %s\n' "$(get "/zones/$Z/cache/origin_post_quantum_encryption" '.result.value // "not exposed"')"
printf 'dnssec: %s\n' "$(get "/zones/$Z/dnssec" '"\(.result.status) algorithm=\(.result.algorithm // "none") digest_type=\(.result.digest_type // "none")"')"
