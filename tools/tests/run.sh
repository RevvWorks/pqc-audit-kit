#!/usr/bin/env bash
# tests/run.sh: offline tests for every tool under tools/.
#
# Usage: bash tools/tests/run.sh
#
# Generates throwaway certificates in a temp dir, starts local fixtures
# (openssl s_server, a fake Postgres, an HTTP/HTTPS header server) on free
# localhost ports, asserts each tool's output, runs shellcheck on every .sh,
# then kills the fixtures it started and waits for them.
#
# Needs OpenSSL >= 3.5 (via $OPENSSL or Homebrew), python3, jq, curl and
# ShellCheck.

set -o pipefail
set +x

TOOLS=$(cd "$(dirname "$0")/.." && pwd)
FIX=$TOOLS/tests/fixtures
TMP=$(mktemp -d)
PIDS=()
PASS=0
FAIL=0

cleanup() {
  if [ ${#PIDS[@]} -gt 0 ]; then
    kill "${PIDS[@]}" 2>/dev/null
    wait "${PIDS[@]}" 2>/dev/null
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT

ok() { PASS=$((PASS + 1)); printf 'ok    %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n' "$1"; }

# has NAME OUTPUT REGEX: OUTPUT has a line matching REGEX.
has() { if grep -qE -- "$3" <<<"$2"; then ok "$1"; else bad "$1 (no line matching: $3)"; fi; }
# lacks NAME OUTPUT REGEX: no line of OUTPUT matches REGEX.
lacks() { if grep -qE -- "$3" <<<"$2"; then bad "$1 (found: $3)"; else ok "$1"; fi; }

free_ports() { # free_ports N: N free localhost ports, one per line
  python3 -c 'import socket,sys
socks=[socket.socket() for _ in range(int(sys.argv[1]))]
for s in socks: s.bind(("127.0.0.1",0))
print("\n".join(str(s.getsockname()[1]) for s in socks))' "$1"
}

wait_port() { # wait_port PORT: up to 10 s for a listener
  perl -MIO::Socket::INET -e 'for (1..100) { exit 0 if IO::Socket::INET->new(PeerAddr => "127.0.0.1:$ARGV[0]"); select(undef, undef, undef, 0.1) } exit 1' "$1"
}

start() { # start PORT CMD...: run CMD in the background and wait for PORT
  local port=$1
  shift
  "$@" >"$TMP/fixture-$port.log" 2>&1 &
  PIDS+=($!)
  wait_port "$port" || { bad "fixture on port $port did not start: $*"; exit 1; }
}

# ── Certificates ──

OPENSSL=${OPENSSL:-}
for c in "$OPENSSL" /opt/homebrew/bin/openssl /usr/local/bin/openssl "$(command -v openssl)"; do
  [ -n "$c" ] && [ -x "$c" ] && "$c" version | grep -qE '^OpenSSL ([4-9]|3\.([5-9]|[1-9][0-9]))' && { OPENSSL=$c; break; }
done
export OPENSSL
O=$OPENSSL
[ -n "$O" ] || { echo "needs OpenSSL >= 3.5"; exit 1; }

cd "$TMP" || exit 1
# Python's default context verifies strictly: the CA needs key usage and the
# leaves an authority key ID.
printf '%s\n' 'subjectAltName=DNS:localhost,IP:127.0.0.1' 'basicConstraints=CA:FALSE' \
  'authorityKeyIdentifier=keyid' 'subjectKeyIdentifier=hash' >leaf.ext
$O req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout ca.key -out ca.crt -subj /CN=Test-CA -days 2 \
  -addext keyUsage=critical,keyCertSign,cRLSign 2>/dev/null
$O req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout ec.key -subj /CN=localhost 2>/dev/null |
  $O x509 -req -CA ca.crt -CAkey ca.key -days 2 -extfile leaf.ext -out ec.crt 2>/dev/null
$O req -new -newkey rsa:2048 -nodes -keyout rsa.key -subj /CN=localhost 2>/dev/null |
  $O x509 -req -CA ca.crt -CAkey ca.key -days 2 -extfile leaf.ext -out rsa.crt 2>/dev/null
if [ -s ec.crt ] && [ -s rsa.crt ]; then ok "certificates generated"; else bad "certificate generation"; exit 1; fi

# ── Fixtures ──

read -r P_PQ P_T12 P_CLASSIC P_PG P_HTTP P_HTTPS <<<"$(free_ports 6 | tr '\n' ' ')"
start "$P_PQ" "$O" s_server -accept "127.0.0.1:$P_PQ" -cert ec.crt -key ec.key -dcert rsa.crt -dkey rsa.key \
  -tls1_3 -groups X25519MLKEM768:X25519 -www -quiet
start "$P_T12" "$O" s_server -accept "127.0.0.1:$P_T12" -cert ec.crt -key ec.key -tls1_2 -www -quiet
start "$P_CLASSIC" "$O" s_server -accept "127.0.0.1:$P_CLASSIC" -cert ec.crt -key ec.key -tls1_3 -groups X25519 -www -quiet
start "$P_PG" python3 "$FIX/fake_postgres.py" "$P_PG" ec.crt ec.key
start "$P_HTTPS" python3 "$FIX/http_fixture.py" "$P_HTTP" "$P_HTTPS" ec.crt ec.key
wait_port "$P_HTTP" || bad "HTTP fixture port"

TP=("$TOOLS/tlsprobe.sh" --timeout 3)

# ── tlsprobe.sh ──

out=$(bash "${TP[@]}" --cafile ca.crt "localhost:$P_PQ")
has "pq: hybrid group accepted" "$out" '^tls13\.group\.X25519MLKEM768: accepted .*X25519MLKEM768'
has "pq: default handshake is hybrid" "$out" '^pq_hybrid: yes$'
has "pq: P-256 refused by the server" "$out" '^tls13\.group\.P-256: refused'
has "pq: TLS 1.0 refused by the server" "$out" '^version\.tls1_0: refused \(.*alert protocol version'
has "pq: verify ok with --cafile" "$out" '^verify: 0 \(ok\)$'
has "pq: chain key type" "$out" '^chain\.0: key=EC P-256 '
has "pq: leaf key" "$out" '^leaf_key: EC P-256$'
lacks "pq: no RSA fallback over TLS 1.3 only" "$out" '^rsa_fallback_cert: present'

out=$(bash "${TP[@]}" --cafile ca.crt "localhost:$P_T12")
has "tls12: X25519 key exchange accepted with a P-256 cert" "$out" '^tls12\.kex\.X25519: accepted \(temp key X25519\)$'
has "tls12: P-384 key exchange accepted" "$out" '^tls12\.kex\.P-384: accepted'
has "tls12: TLS 1.3 refused" "$out" '^version\.tls1_3: refused'
has "tls12: TLS 1.2 accepted" "$out" '^version\.tls1_2: accepted'
has "tls12: no RSA certificate" "$out" '^rsa_fallback_cert: absent'

out=$(bash "${TP[@]}" "localhost:$P_CLASSIC")
has "classic: hybrid group refused" "$out" '^tls13\.group\.X25519MLKEM768: refused'
has "classic: X25519 accepted" "$out" '^tls13\.group\.X25519: accepted'
has "classic: verify fails without --cafile" "$out" '^verify: [1-9][0-9]* '
has "classic: not hybrid" "$out" '^pq_hybrid: no$'

out=$(bash "${TP[@]}" --third-party "localhost:$P_CLASSIC" "localhost:$P_PQ")
has "third-party: classical group recorded" "$out" '^negotiated_group: X25519$'
has "third-party: hybrid group recorded" "$out" '^negotiated_group: X25519MLKEM768$'
has "third-party: issuer recorded" "$out" '^issuer: CN=Test-CA$'
lacks "third-party: no sweep lines" "$out" '^(tls13|tls12|version)\.'

out=$(bash "${TP[@]}" --third-party --json "localhost:$P_PQ")
has "json: parses with the group" "$(jq -r '.[0].negotiated_group' <<<"$out")" '^X25519MLKEM768$'

out=$(bash "${TP[@]}" --cafile ca.crt "localhost:$P_HTTPS")
has "alt-svc: h3 advertised" "$out" '^http3_advertised: yes$'

out=$(bash "${TP[@]}" --third-party --starttls postgres localhost "$P_PG")
has "starttls postgres: handshake" "$out" '^handshake: accepted$'
has "starttls postgres: verify fails without CA" "$out" '^verify: [1-9][0-9]* '
out=$(bash "${TP[@]}" --third-party --starttls postgres --cafile ca.crt localhost "$P_PG")
has "starttls postgres: verify ok with --cafile" "$out" '^verify: 0 \(ok\)$'

out=$(OPENSSL=/usr/bin/false bash "$TOOLS/tlsprobe.sh" example.com 2>&1)
has "openssl: a non-OpenSSL binary is refused" "$out" 'is not OpenSSL'

# ── pgprobe.py ──

out=$(python3 "$TOOLS/pgprobe.py" localhost "$P_PG")
has "pgprobe: verify fails without --cafile" "$out" '^pg_verify: failed'
has "pgprobe: protocol still reported" "$out" '^pg_protocol: TLSv1\.[23]$'
out=$(python3 "$TOOLS/pgprobe.py" localhost "$P_PG" --cafile ca.crt)
has "pgprobe: verify ok with --cafile" "$out" '^pg_verify: ok \(--cafile\)$'
has "pgprobe: issuer" "$out" '^pg_issuer_org: CN=Test-CA$'
out=$(python3 "$TOOLS/pgprobe.py" 'postgres://u:p@localhost' 2>&1)
has "pgprobe: refuses a URL" "$out" 'not a URL'

# ── runtime_check.py ──

out=$(env APP_DEBUG=true APP_MODE=production APP_SECRET=sk_live_abc123def456 APP_UPPER=Production \
  DATABASE_URL="postgresql://dbuser:hunter2pass@localhost:$P_PG/app?sslmode=require&password=qsecret" \
  python3 "$TOOLS/inprod/runtime_check.py" --flags APP_DEBUG APP_MODE APP_SECRET APP_UPPER APP_MISSING \
  --db-vars DATABASE_URL --cafile ca.crt --no-trace)
has "runtime: boolean shown" "$out" '^flag\.APP_DEBUG: true$'
has "runtime: mode shown" "$out" '^flag\.APP_MODE: production$'
has "runtime: secret hidden" "$out" '^flag\.APP_SECRET: <set, value not shown>$'
has "runtime: non-lowercase mode hidden" "$out" '^flag\.APP_UPPER: <set, value not shown>$'
has "runtime: unset" "$out" '^flag\.APP_MISSING: <unset>$'
lacks "runtime: secret never printed" "$out" 'sk_live|hunter2pass|dbuser|qsecret'
has "runtime: db host, port and sslmode" "$out" "^db\.DATABASE_URL: host=localhost port=$P_PG sslmode=require$"
has "runtime: db probe from inside" "$out" '^db\.DATABASE_URL\.pg_verify: ok'
has "runtime: set_groups reported" "$out" '^has_set_groups: (yes|no)$'

# ── headers.sh ──

out=$(bash "$TOOLS/headers.sh" --http-port "$P_HTTP" --https-port "$P_HTTPS" --cafile ca.crt --timeout 3 \
  --origin "https://localhost:$P_HTTPS/" localhost)
has "headers: redirect" "$out" "^http_redirect: 301 -> https://localhost:$P_HTTPS/$"
has "headers: HSTS" "$out" '^hsts: max-age=31536000'
has "headers: CSP report-only" "$out" '^csp: report-only'
has "headers: alt-svc" "$out" '^alt_svc: h3='
has "headers: missing referrer policy" "$out" '^referrer_policy: none$'
has "headers: origin answers" "$out" '^origin: https://localhost:[0-9]+/ answers 200'

# ── Cloudflare scripts (offline checks only) ──

out=$(CF_API_TOKEN=x bash "$TOOLS/cloudflare/cf-api.sh" -X DELETE /zones 2>&1)
has "cf-api: refuses a method flag" "$out" 'GET only; refusing option -X'
out=$(CF_API_TOKEN=x bash "$TOOLS/cloudflare/cf-api.sh" --data x /zones 2>&1)
has "cf-api: refuses a data flag" "$out" 'GET only; refusing option --data'
out=$(env -u CF_API_TOKEN bash "$TOOLS/cloudflare/cf-api.sh" /zones 2>&1)
has "cf-api: needs a token" "$out" 'no token'
printf 'mutation { x }\n' >mut.graphql
out=$(CF_API_TOKEN=x bash "$TOOLS/cloudflare/cf-graphql.sh" mut.graphql 2>&1)
has "cf-graphql: refuses a mutation" "$out" 'refusing a mutation'

# ── cbom_render.py ──

out=$(python3 "$TOOLS/cbom/cbom_render.py" "$FIX/cbom.csv")
has "cbom: group heading" "$out" '^## Edge TLS$'
has "cbom: anchor" "$out" '^<a id="edge-tls"></a>$'
has "cbom: six columns" "$out" '^\| Algorithm \| What this means \| Conf\. \| Auth\. \| Fix \(control\) \| Evidence \|$'
has "cbom: pipe escaped" "$out" 'decrypted later \\\| by a quantum'
has "cbom: critical is red" "$out" '\| 🔴 CRITICAL \|'
has "cbom: vendor-blocked is orange" "$out" '\| 🟠 CRITICAL – vendor-blocked \|'
has "cbom: stopgap is yellow" "$out" '\| 🟡 stopgap \|'
has "cbom: not at risk is green" "$out" '\| 🟢 not at risk \|'
has "cbom: data class and control" "$out" '\*Data: credentials\.\* \| .* \| Wait for SDK release \(Vendor SDK\) \|'
out=$(python3 "$TOOLS/cbom/cbom_render.py" "$FIX/cbom.csv" --sort data-class --class-order "credentials,customer personal,internal")
first=$(grep -m1 '^## ' <<<"$out")
if [ "$first" = "## credentials" ]; then ok "cbom: data-class order"; else bad "cbom: data-class order (first heading: $first)"; fi
first_row=$(grep -m1 '^| ECDHE\|^| TLS' <<<"$out" | cut -d'|' -f2)
if [ "$first_row" = " ECDHE P-256 " ]; then ok "cbom: riskier row first"; else bad "cbom: riskier row first (got:$first_row)"; fi
cp "$FIX/cbom.md" cbom.md
python3 "$TOOLS/cbom/cbom_render.py" "$FIX/cbom.csv" --in-place cbom.md
out=$(cat cbom.md)
has "cbom: region replaced" "$out" '^## Database$'
lacks "cbom: old region gone" "$out" '^old table$'
has "cbom: markers kept" "$out" '^<!-- cbom:end -->$'

# ── shellcheck ──

if command -v shellcheck >/dev/null; then
  while IFS= read -r f; do
    if shellcheck -x "$f" >"$TMP/sc.log" 2>&1; then ok "shellcheck ${f#"$TOOLS"/}"; else bad "shellcheck ${f#"$TOOLS"/}: $(head -3 "$TMP/sc.log")"; fi
  done < <(find "$TOOLS" -name '*.sh' | sort)
else
  bad "shellcheck not installed"
fi

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
