#!/usr/bin/env bash
# headers.sh: read-only HTTP security header check.
#
# Usage:
#   headers.sh [options] HOST...
#
# Per host: the status of http://HOST/ and where it redirects, then from
# https://HOST/: HSTS, CSP (enforced or report-only), X-Frame-Options,
# X-Content-Type-Options, Referrer-Policy, alt-svc and server.
#
# Options:
#   --origin URL      Check whether an origin answers directly (repeatable).
#   --http-port N     Port for the plain HTTP request (default 80).
#   --https-port N    Port for the HTTPS request (default 443).
#   --cafile FILE     Verify HTTPS against FILE.
#   --timeout N       Seconds per request (default 10).
#
# Sends GET requests only, follows no redirects and sends no cookies or
# credentials.

set -o pipefail
set +x

TIMEOUT=10
HTTP_PORT=80
HTTPS_PORT=443
CAFILE=""
HOSTS=()
ORIGINS=()

die() { printf 'headers: %s\n' "$*" >&2; exit 2; }

while [ $# -gt 0 ]; do
  case $1 in
    --origin) ORIGINS+=("${2:?}"); shift ;;
    --http-port) HTTP_PORT=${2:?}; shift ;;
    --https-port) HTTPS_PORT=${2:?}; shift ;;
    --cafile) CAFILE=${2:?}; shift ;;
    --timeout) TIMEOUT=${2:?}; shift ;;
    -h | --help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
    -*) die "unknown option $1" ;;
    *) HOSTS+=("$1") ;;
  esac
  shift
done
[ ${#HOSTS[@]} -gt 0 ] || [ ${#ORIGINS[@]} -gt 0 ] || die "give at least one HOST or --origin URL"

CURL=(curl -s -m "$TIMEOUT" -o /dev/null)
[ -n "$CAFILE" ] && CURL+=(--cacert "$CAFILE")

port_suffix() { [ "$1" = "$2" ] || printf ':%s' "$1"; }

# header NAME HEADERS: the first value of NAME, or "none".
header() {
  local v
  v=$(awk -v n="$1" 'BEGIN { n = tolower(n) } { i = index($0, ":"); if (i && tolower(substr($0, 1, i - 1)) == n) { print substr($0, i + 1); exit } }' <<<"$2" | sed 's/^ *//; s/ *$//')
  printf '%s\n' "${v:-none}"
}

for h in "${HOSTS[@]}"; do
  printf 'host: %s\n' "$h"
  r=$("${CURL[@]}" -w '%{http_code} %{redirect_url}' "http://$h$(port_suffix "$HTTP_PORT" 80)/")
  rc=$?
  if [ $rc -ne 0 ] && [ "${r%% *}" = 000 ]; then
    printf 'http_redirect: no answer (curl exit %s)\n' "$rc"
  else
    code=${r%% *}
    loc=${r#* }
    case $loc in
      https://*) printf 'http_redirect: %s -> %s\n' "$code" "$loc" ;;
      "") printf 'http_redirect: none (status %s)\n' "$code" ;;
      *) printf 'http_redirect: %s -> %s (not https)\n' "$code" "$loc" ;;
    esac
  fi

  hdrs=$("${CURL[@]}" -D - "https://$h$(port_suffix "$HTTPS_PORT" 443)/" | tr -d '\r')
  rc=$?
  if [ -z "$hdrs" ]; then
    printf 'https: no answer (curl exit %s)\n\n' "$rc"
    continue
  fi
  printf 'https_status: %s\n' "$(head -1 <<<"$hdrs" | cut -d' ' -f2)"
  printf 'hsts: %s\n' "$(header strict-transport-security "$hdrs")"
  csp=$(header content-security-policy "$hdrs")
  cspro=$(header content-security-policy-report-only "$hdrs")
  if [ "$csp" != none ]; then
    printf 'csp: enforced (%s)\n' "$(cut -c1-100 <<<"$csp")"
  elif [ "$cspro" != none ]; then
    printf 'csp: report-only (%s)\n' "$(cut -c1-100 <<<"$cspro")"
  else
    printf 'csp: none\n'
  fi
  printf 'x_frame_options: %s\n' "$(header x-frame-options "$hdrs")"
  printf 'x_content_type_options: %s\n' "$(header x-content-type-options "$hdrs")"
  printf 'referrer_policy: %s\n' "$(header referrer-policy "$hdrs")"
  printf 'alt_svc: %s\n' "$(header alt-svc "$hdrs")"
  printf 'server: %s\n\n' "$(header server "$hdrs")"
done

for o in "${ORIGINS[@]}"; do
  r=$("${CURL[@]}" -D - -w '\n%{http_code}' "$o" | tr -d '\r')
  rc=$?
  code=$(tail -1 <<<"$r")
  if [ "$code" = 000 ] || [ -z "$code" ]; then
    printf 'origin: %s no answer (curl exit %s)\n' "$o" "$rc"
  else
    printf 'origin: %s answers %s (server: %s)\n' "$o" "$code" "$(header server "$r")"
  fi
done
exit 0
