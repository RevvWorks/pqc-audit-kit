# cf-lib.sh: token loading and GET helper shared by the Cloudflare scripts.
# Sourced, not run. The token is never printed, echoed or put on a command
# line: curl reads the Authorization header from a process substitution.
# shellcheck shell=bash

set +x
CF_API=https://api.cloudflare.com/client/v4

cf_die() { printf '%s: %s\n' "${0##*/}" "$*" >&2; exit 2; }
cf_warn() { printf '%s: warning: %s\n' "${0##*/}" "$*" >&2; }

# cf_load_token ARGS...: consumes --token-file, --env-file and --env-var,
# sets CF_TOKEN and leaves the other arguments in CF_ARGS.
# Order of precedence: --token-file, then --env-file/--env-var, then $CF_API_TOKEN.
cf_load_token() {
  local token_file="" env_file="" env_var=""
  CF_ARGS=()
  while [ $# -gt 0 ]; do
    case $1 in
      --token-file) token_file=${2:?--token-file needs a path}; shift ;;
      --env-file) env_file=${2:?--env-file needs a path}; shift ;;
      --env-var) env_var=${2:?--env-var needs a name}; shift ;;
      *) CF_ARGS+=("$1") ;;
    esac
    shift
  done
  if [ -n "$token_file" ]; then
    [ -r "$token_file" ] || cf_die "cannot read the --token-file"
    CF_TOKEN=$(tr -d ' \t\r\n' <"$token_file")
  elif [ -n "$env_file" ]; then
    [ -n "$env_var" ] || cf_die "--env-file needs --env-var NAME"
    [[ $env_var =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || cf_die "--env-var must be a variable name"
    [ -r "$env_file" ] || cf_die "cannot read the --env-file"
    case $env_file in */*) ;; *) env_file=./$env_file ;; esac
    # Sourced in a subshell, so nothing from the file reaches this shell
    # except the one value.
    # shellcheck source=/dev/null
    CF_TOKEN=$(set +x; set -a; . "$env_file" >/dev/null 2>&1; printf %s "${!env_var}")
  else
    CF_TOKEN=${CF_API_TOKEN:-}
  fi
  [ -n "$CF_TOKEN" ] || cf_die "no token: use --token-file FILE, --env-file FILE --env-var NAME, or CF_API_TOKEN"
}

# cf_curl CURL_ARGS...: curl with the bearer token and a 30-second limit.
cf_curl() {
  curl -sS -m 30 -H @<(printf 'Authorization: Bearer %s\n' "$CF_TOKEN") "$@"
}

# cf_get PATH: one GET of an API path; prints the JSON body.
cf_get() {
  cf_curl -X GET "$CF_API$1"
}
