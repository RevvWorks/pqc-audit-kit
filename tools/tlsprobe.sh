#!/usr/bin/env bash
# tlsprobe.sh: read-only TLS and post-quantum key exchange probe.
#
# Usage:
#   tlsprobe.sh [options] HOST[:PORT] [PORT...] [HOST[:PORT] ...]
#
# Modes:
#   (default)        Full sweep of one of your own hosts: TLS 1.3 groups, TLS 1.2
#                    key exchange, version acceptance, chain, RSA-fallback
#                    certificate, verify code and the alt-svc header.
#   --third-party    One handshake per target. Records the negotiated group,
#                    protocol, leaf key, issuer and verify code.
#
# Options:
#   --starttls PROTO  Wrap every handshake in s_client -starttls PROTO
#                     (postgres, smtp, imap, pop3, ftp, xmpp, ldap, mysql, ...).
#   --cafile FILE     Verify against FILE (for example a provider's private CA).
#   --timeout N       Seconds per handshake (default 10, or $TLSPROBE_TIMEOUT).
#   --json            Print a JSON array instead of key: value blocks (needs jq).
#
# A bare number after a host is another port on that host:
#   tlsprobe.sh --starttls postgres db.example.net 5432 6543
#
# OpenSSL: $OPENSSL, else the first OpenSSL >= 3.5 in PATH or the Homebrew
# paths. LibreSSL is refused because it cannot offer hybrid PQ groups, so a
# classical result from it would describe the client.
#
# The probe only performs handshakes and one HTTP HEAD request per host
# (default mode). It sends no application data.

set -o pipefail
set +x

TIMEOUT=${TLSPROBE_TIMEOUT:-10}
MODE=full
STARTTLS=""
CAFILE=""
JSON=0
HOSTS=()
PORTS=()

die() { printf 'tlsprobe: %s\n' "$*" >&2; exit 2; }
usage() { sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; }

# ── OpenSSL selection ──

openssl_ok() { # openssl_ok BIN: 0 if OpenSSL >= 3.5, 1 if too old, 2 if not OpenSSL
  local v maj min
  v=$("$1" version 2>/dev/null) || return 2
  case $v in OpenSSL\ *) ;; *) return 2 ;; esac
  v=${v#OpenSSL }
  maj=${v%%.*}
  min=${v#*.}
  min=${min%%.*}
  if [ "$maj" -gt 3 ] || { [ "$maj" -eq 3 ] && [ "$min" -ge 5 ]; }; then return 0; fi
  return 1
}

find_openssl() {
  local c rc
  if [ -n "$OPENSSL" ]; then
    openssl_ok "$OPENSSL"
    rc=$?
    [ $rc -eq 0 ] && { printf '%s\n' "$OPENSSL"; return 0; }
    [ $rc -eq 2 ] && die "\$OPENSSL ($OPENSSL) is not OpenSSL (LibreSSL cannot offer hybrid PQ groups, so a classical result would be the client's limit). Install OpenSSL >= 3.5."
    die "\$OPENSSL ($OPENSSL) is older than OpenSSL 3.5 and cannot offer X25519MLKEM768."
  fi
  while IFS= read -r c; do
    [ -x "$c" ] || continue
    if openssl_ok "$c"; then printf '%s\n' "$c"; return 0; fi
  done <<EOF
$(type -ap openssl)
/opt/homebrew/bin/openssl
/opt/homebrew/opt/openssl@3/bin/openssl
/usr/local/bin/openssl
/usr/local/opt/openssl@3/bin/openssl
EOF
  die "no OpenSSL >= 3.5 found. macOS /usr/bin/openssl is LibreSSL and cannot offer hybrid PQ groups. Install one (brew install openssl) or set OPENSSL=/path/to/openssl."
}

# ── Handshake and parsing ──

is_ip() { [[ $1 == *:* || $1 =~ ^[0-9.]+$ ]]; }

# sc HOST PORT S_CLIENT_ARGS...: one handshake; prints s_client output, returns its status.
sc() {
  local h=$1 p=$2 addr extra=()
  shift 2
  addr="$h:$p"
  [[ $h == *:* ]] && addr="[$h]:$p"
  [ -n "$STARTTLS" ] && extra+=(-starttls "$STARTTLS")
  [ -n "$CAFILE" ] && extra+=(-CAfile "$CAFILE")
  is_ip "$h" || extra+=(-servername "$h" -verify_hostname "$h")
  perl -e 'alarm shift; exec @ARGV or die "exec failed: $!\n"' "$TIMEOUT" \
    "$OSSL" s_client -connect "$addr" "${extra[@]}" "$@" </dev/null 2>&1
}

norm_group() {
  sed -E 's/^ECDH, //; s/, [0-9]+ bits$//; s/^(prime256v1|secp256r1)$/P-256/; s/^secp384r1$/P-384/; s/^secp521r1$/P-521/; s/^x25519$/X25519/'
}

# parse RC OUTPUT: sets result proto cipher group verify reason.
parse() {
  local rc=$1 out=$2
  result="" proto="" cipher="" group="" verify="" reason=""
  if [ "$rc" = 142 ]; then result=timeout; reason="no answer in ${TIMEOUT}s"; return; fi
  proto=$(sed -n -E -e 's/^Protocol version: //p' -e 's/^New, (TLSv[0-9.]+), Cipher is .*/\1/p' <<<"$out" | head -1)
  cipher=$(sed -n -E -e 's/^Ciphersuite: //p' -e 's/^New, TLSv[0-9.]+, Cipher is //p' <<<"$out" | head -1)
  group=$(sed -n -E -e 's/^Negotiated TLS1.3 group: //p' -e 's/^(Peer|Server) Temp Key: //p' <<<"$out" | head -1 | norm_group)
  verify=$(sed -n -E 's/^ *Verify return code: //p' <<<"$out" | head -1)
  if [ -n "$proto" ]; then result=accepted; return; fi
  reason=$(grep -m1 -oE 'Connection refused|Operation timed out|No route to host|nodename nor servname[^:]*|Name or service not known|connect:errno=[0-9]+' <<<"$out")
  if [ -n "$reason" ]; then result=unreachable; return; fi
  result=refused
  reason=$(grep -m1 -oE 'SSL routines:[^:]*:[^:]+' <<<"$out" | sed 's/.*://')
  [ -z "$reason" ] && reason=$(grep -m1 -iE 'error|alert|didn.t' <<<"$out" | cut -c1-80)
  [ -z "$reason" ] && reason="no handshake (exit $rc)"
}

# probe LABEL HOST PORT ARGS...: one -brief handshake, prints "LABEL: outcome".
probe() {
  local label=$1 h=$2 p=$3 out rc
  shift 3
  out=$(sc "$h" "$p" -brief "$@")
  rc=$?
  parse "$rc" "$out"
  if [ "$result" = accepted ]; then
    emit "$label" "accepted ($proto, ${group:-no group}, $cipher)"
  else
    emit "$label" "$result ($reason)"
  fi
}

emit() { printf '%s: %s\n' "$1" "$2"; }

chain_lines() { # chain_lines OUTPUT: "chain.N: key=... sigalg=... subject=... issuer=..."
  awk '
    /^ *[0-9]+ s:/ { n = $1; s = $0; sub(/^ *[0-9]+ s:/, "", s) }
    /^ +i:/ { i = $0; sub(/^ +i:/, "", i) }
    /^ +a:PKEY:/ {
      a = $0; sub(/^ +a:PKEY: /, "", a)
      split(a, parts, "; sigalg: "); k = parts[1]
      gsub(/[(),]/, "", k); sub(/ bit$/, "", k)
      printf "chain.%s: key=%s sigalg=%s subject=%s issuer=%s\n", n, k, parts[2], s, i
    }' <<<"$1" | sed -E 's/(prime256v1|secp256r1)/P-256/; s/secp384r1/P-384/; s/secp521r1/P-521/'
}

# handshake_summary OUTPUT: protocol, group, leaf, issuer and verify lines.
handshake_summary() {
  local chain leaf
  emit protocol "${proto:-none}"
  emit cipher "${cipher:-none}"
  emit negotiated_group "${group:-none}"
  case $group in *MLKEM*) emit pq_hybrid yes ;; *) emit pq_hybrid no ;; esac
  chain=$(chain_lines "$1")
  leaf=$(sed -n 's/^chain\.0: key=\([^ ]* *[^ ]*\) sigalg=.*/\1/p' <<<"$chain")
  emit leaf_key "${leaf:-unknown}"
  emit issuer "$(sed -n 's/^chain\.0: .* issuer=//p' <<<"$chain")"
  emit verify "${verify:-none}"
  [ "$MODE" = full ] && [ -n "$chain" ] && printf '%s\n' "$chain"
}

# ── Modes ──

third_party() {
  local h=$1 p=$2 out rc
  out=$(sc "$h" "$p" -showcerts -groups X25519MLKEM768:X25519:P-256:P-384)
  rc=$?
  parse "$rc" "$out"
  emit handshake "$result${reason:+ ($reason)}"
  [ "$result" = accepted ] && handshake_summary "$out"
}

full_sweep() {
  local h=$1 p=$2 out rc leaf g list got alt
  out=$(sc "$h" "$p" -showcerts)
  rc=$?
  parse "$rc" "$out"
  emit handshake "$result${reason:+ ($reason)}"
  [ "$result" = accepted ] && handshake_summary "$out"
  leaf=$(chain_lines "$out" | sed -n 's/^chain\.0: key=EC \(P-[0-9]*\) .*/\1/p')

  for g in X25519MLKEM768 SecP384r1MLKEM1024 X25519 P-256 P-384; do
    probe "tls13.group.$g" "$h" "$p" -tls1_3 -groups "$g"
  done

  # In TLS 1.2 the group list also limits the certificate curves the client
  # accepts, so the leaf's curve is offered after the group under test.
  for g in X25519 P-256 P-384; do
    list=$g
    [ -n "$leaf" ] && [ "$leaf" != "$g" ] && list="$g:$leaf"
    out=$(sc "$h" "$p" -brief -tls1_2 -groups "$list")
    rc=$?
    parse "$rc" "$out"
    got=$group
    if [ "$result" != accepted ]; then
      emit "tls12.kex.$g" "$result ($reason)"
    elif [ "$got" = "$g" ]; then
      emit "tls12.kex.$g" "accepted (temp key $got)"
    else
      emit "tls12.kex.$g" "not-chosen (offered $list, server chose ${got:-none})"
    fi
  done

  probe version.tls1_3 "$h" "$p" -tls1_3
  probe version.tls1_2 "$h" "$p" -tls1_2
  probe version.tls1_1 "$h" "$p" -tls1_1 -cipher 'DEFAULT@SECLEVEL=0'
  probe version.tls1_0 "$h" "$p" -tls1 -cipher 'DEFAULT@SECLEVEL=0'

  out=$(sc "$h" "$p" -tls1_2 -sigalgs 'RSA+SHA256:RSA+SHA384')
  rc=$?
  parse "$rc" "$out"
  if [ "$result" = accepted ]; then
    emit rsa_fallback_cert "present ($(chain_lines "$out" | sed -n 's/^chain\.0: key=\([^ ]* [^ ]*\) .*/\1/p'))"
  else
    emit rsa_fallback_cert "absent ($result: $reason)"
  fi

  [ -n "$STARTTLS" ] && return
  local cacert=() hdrs crc
  [ -n "$CAFILE" ] && cacert=(--cacert "$CAFILE")
  hdrs=$(curl -sI -m "$TIMEOUT" "${cacert[@]}" "https://$h:$p/" 2>/dev/null)
  crc=$?
  if [ -z "$hdrs" ]; then
    emit alt_svc "unknown (curl exit $crc)"
    emit http3_advertised unknown
    return
  fi
  alt=$(tr -d '\r' <<<"$hdrs" | sed -n 's/^[Aa]lt-[Ss]vc: *//p' | head -1)
  emit alt_svc "${alt:-none}"
  case $alt in *h3=* | *h3-*) emit http3_advertised yes ;; *) emit http3_advertised no ;; esac
}

default_port() {
  case $STARTTLS in
    "") echo 443 ;; postgres) echo 5432 ;; smtp) echo 25 ;; imap) echo 143 ;;
    pop3) echo 110 ;; ftp) echo 21 ;; xmpp) echo 5222 ;; ldap) echo 389 ;; mysql) echo 3306 ;;
    *) die "give a port for --starttls $STARTTLS" ;;
  esac
}

# ── Main ──

while [ $# -gt 0 ]; do
  case $1 in
    --third-party) MODE=third-party ;;
    --starttls) STARTTLS=${2:?}; shift ;;
    --cafile) CAFILE=${2:?}; shift ;;
    --timeout) TIMEOUT=${2:?}; shift ;;
    --json) JSON=1 ;;
    -h | --help) usage; exit 0 ;;
    -*) die "unknown option $1" ;;
    *[!0-9]*)
      t=$1 port=""
      case $t in
        \[*\]:*) port=${t##*]:}; t=${t#[}; t=${t%%]*} ;;
        \[*\]) t=${t#[}; t=${t%]} ;;
        *:*:*) ;;
        *:*) port=${t##*:}; t=${t%:*} ;;
      esac
      HOSTS+=("$t"); PORTS+=("$port") ;;
    *)
      [ ${#HOSTS[@]} -gt 0 ] || die "port $1 given before any host"
      last=$((${#HOSTS[@]} - 1))
      if [ -z "${PORTS[$last]}" ]; then PORTS[last]=$1; else HOSTS+=("${HOSTS[$last]}"); PORTS+=("$1"); fi ;;
  esac
  shift
done
[ ${#HOSTS[@]} -gt 0 ] || { usage; exit 2; }
[ -z "$CAFILE" ] || [ -r "$CAFILE" ] || die "cannot read --cafile $CAFILE"
[ "$JSON" = 0 ] || command -v jq >/dev/null || die "--json needs jq"
OSSL=$(find_openssl) || exit 2

blocks=()
for i in "${!HOSTS[@]}"; do
  h=${HOSTS[$i]}
  p=${PORTS[$i]:-$(default_port)}
  block=$(
    emit host "$h"
    emit port "$p"
    emit mode "$MODE${STARTTLS:+ starttls=$STARTTLS}"
    emit openssl "$("$OSSL" version | cut -d' ' -f1-2)"
    if [ "$MODE" = third-party ]; then third_party "$h" "$p"; else full_sweep "$h" "$p"; fi
  )
  if [ "$JSON" = 1 ]; then
    blocks+=("$(jq -R -s 'split("\n") | map(select(length > 0) | capture("^(?<key>[^:]+): (?<value>.*)$")) | from_entries' <<<"$block")")
  else
    printf '%s\n\n' "$block"
  fi
done
[ "$JSON" = 1 ] && printf '%s\n' "${blocks[@]}" | jq -s .
exit 0
