# tools

Deterministic helpers that the audit prompts call. Each one reads; none of
them changes a host, a zone, a database or an account.

The read-only promise:

- Network tools perform TLS handshakes, HTTP GET or HEAD requests and
  Cloudflare API GETs and GraphQL queries. They send no application data,
  no credentials other than the Cloudflare token, and no writes.
- No tool prints a secret. Tokens are read from a file or the environment and
  passed to curl through a process substitution, never on a command line.
- Output is plain `key: value` lines, so a finding can cite the exact line.

Requirements: the table in the [main README](../README.md#requirements). Run
`doctor.sh` to check them.

## doctor.sh

Checks that every tool the kit needs is present at a working version (bash, curl, perl, python3 3.9+, jq, OpenSSL 3.5+, and optionally shellcheck) and says how to install what's missing. It changes nothing. Exit status 0 means ready.

```sh
tools/doctor.sh
```

## Tests

```
bash tools/tests/run.sh
```

Offline and deterministic. It generates throwaway certificates, starts local
fixtures (three `openssl s_server` configurations, a fake Postgres, an
HTTP/HTTPS header server) on free localhost ports, asserts each tool's
output, runs ShellCheck on every `.sh`, then kills the fixtures by PID and
waits for them.

## tlsprobe.sh

TLS and post-quantum key exchange probe for a host, using OpenSSL `s_client`.

```
tools/tlsprobe.sh www.example.com
tools/tlsprobe.sh --third-party api.example.net
tools/tlsprobe.sh --starttls postgres --cafile provider-ca.pem db.example.net 5432 6543
```

The default mode is for the audited system's own hosts: TLS 1.3 groups (X25519MLKEM768,
SecP384r1MLKEM1024, X25519, P-256, P-384, each with `-tls1_3`), TLS 1.2 key
exchange with the leaf certificate's curve added to the offered list,
versions 1.3 to 1.0 (1.0 and 1.1 at `SECLEVEL=0`, so a refusal is the
server's), the chain, an RSA-fallback certificate, the verify code and the
`alt-svc` header. `--third-party` makes one handshake per host. `--json`,
`--timeout N` and `--cafile FILE` apply to both modes.

```
host: www.example.com
port: 443
mode: full
handshake: accepted
protocol: TLSv1.3
negotiated_group: X25519MLKEM768
pq_hybrid: yes
leaf_key: EC P-256
verify: 0 (ok)
tls13.group.X25519MLKEM768: accepted (TLSv1.3, X25519MLKEM768, TLS_AES_128_GCM_SHA256)
tls12.kex.X25519: accepted (temp key X25519)
version.tls1_0: refused (tlsv1 alert protocol version)
rsa_fallback_cert: present (RSA 2048)
alt_svc: h3=":443"; ma=86400
http3_advertised: yes
```

A TCP result with `pq_hybrid: no` and `http3_advertised: yes` needs a note:
browsers that use HTTP/3 run QUIC, which is always TLS 1.3 and may negotiate a
hybrid group that the TCP listener does not.

Never: uses LibreSSL (macOS `/usr/bin/openssl`), since it cannot offer hybrid
groups and its classical result would describe the client; makes more than
one handshake per host in `--third-party` mode; sends application data.

## pgprobe.py

Postgres TLS probe: SSLRequest, then a TLS handshake. Standard library only.

```
tools/pgprobe.py db.example.net 5432 --cafile provider-ca.pem
```

```
pg_target: db.example.net:5432
pg_protocol: TLSv1.3
pg_cipher: TLS_AES_256_GCM_SHA384
pg_group: X25519MLKEM768
pg_verify: ok (--cafile)
pg_issuer_org: Example Provider
```

`pg_group` needs a Python whose `ssl.SSLSocket` has `group()`; older ones
print `n/a`. When verification fails, a second, unverified handshake
reports the protocol and issuer.

Never: takes a URL (so credentials stay off the command line), sends a
startup message or a query.

## inprod/runtime_check.py

Runs inside a production machine or container. Standard library only, one
file, piped in on stdin (the header has docker, kubectl and fly examples).

```
python3 - --flags APP_ENV FEATURE_X --db-vars DATABASE_URL < runtime_check.py
```

```
python: 3.12.3
openssl_lib: OpenSSL 3.0.13 30 Jan 2024
has_set_groups: no
flag.APP_ENV: production
flag.FEATURE_X: <set, value not shown>
db.DATABASE_URL: host=db.example.net port=5432 sslmode=require
db.DATABASE_URL.pg_verify: ok (system store)
cf_trace: kex=X25519 tls=TLSv1.3
```

Never: prints a flag value that is not boolean-like (true, false, 0, 1, yes,
no, on, off) or a lowercase word on its allow-list (production, staging,
development, test, disabled, enabled and a few more; `--allow-word` extends
it); prints a database URL's user, password or query values other than
`sslmode`.

## headers.sh

HTTP security headers per host, and whether an origin answers directly.

```
tools/headers.sh www.example.com api.example.com --origin https://origin.example.net/
```

```
host: www.example.com
http_redirect: 301 -> https://www.example.com/
https_status: 200
hsts: max-age=31536000; includeSubDomains
csp: report-only (default-src 'self')
x_frame_options: DENY
x_content_type_options: nosniff
referrer_policy: none
alt_svc: h3=":443"; ma=86400
server: cloudflare

origin: https://origin.example.net/ answers 200 (server: nginx)
```

Never: follows redirects, sends cookies or credentials.

## cloudflare/

Read-only Cloudflare API and GraphQL Analytics. All three scripts take the
token the same way, and never print it:

- `--token-file FILE`: a file that holds only the token.
- `--env-file FILE --env-var NAME`: sources FILE in a subshell and keeps only
  NAME, for projects whose hooks block reading `.env` files directly.
- `$CF_API_TOKEN` already in the environment.

`cf-api.sh PATH` makes GET requests only and refuses any other option.
It follows `result_info` pagination, merges the `.result` arrays and warns on
stderr when `result_info.total_count` is missing or larger than the rows
returned.

```
tools/cloudflare/cf-api.sh --token-file ~/.config/cf-token '/zones?name=example.com'
```

`cf-graphql.sh QUERYFILE --vars JSON` sends the query unchanged with
variables. A range longer than `--window-hours` (default 24) runs once per
window, and the counts of identical dimension sets are summed. Mutations are
refused.

```
tools/cloudflare/cf-graphql.sh --token-file ~/.config/cf-token \
  tools/cloudflare/queries/tls-by-client.graphql \
  --vars '{"zone":"ZONE_ID","from":"2026-01-01T00:00:00Z","to":"2026-01-03T00:00:00Z","host":"www.example.com"}'
```

Queries in `queries/`, all over `httpRequestsAdaptiveGroups`:

- `tls-by-host.graphql`: host × TLS version × key exchange group × HTTP version.
- `tls-by-client.graphql`: browser × OS × the same TLS dimensions, one host.
- `tls-by-path-ua.graphql`: path × user agent × TLS dimensions, one host.
  Rows with a classical group name the clients that cannot do hybrid key
  exchange.
- `limits.graphql`: the zone's own limits for that dataset
  (`maxDuration`, `notOlderThan`, in seconds). Run it before choosing a
  range. Plan limits differ and have changed over time: some plans have
  been limited to about one day per query and about eight days of
  retention. A query past a limit fails with an error that names it, so
  read the error before narrowing the range.

`cf-zone-report.sh ZONE_ID` prints the zone's TLS and HTTPS settings:

```
zone: example.com plan=Pro Website
min_tls_version: 1.0
tls_1_3: on
ssl: full
always_use_https: off
http3: off
0rtt: off
hsts: enabled=true max_age=15552000 include_subdomains=true preload=false nosniff=true
origin_pqe_legacy: off
dnssec: disabled algorithm=none digest_type=none
```

Never: sends a request other than GET to the REST API, sends a mutation,
prints the token, or puts it in a process argument.

## cbom/cbom_render.py

Renders `cbom.csv`, the source of truth, into the Markdown view.

```
tools/cbom/cbom_render.py cbom.csv --in-place cbom.md
tools/cbom/cbom_render.py cbom.csv --sort data-class --class-order "credentials,customer personal,customer business,internal,public" \
  --marker cbom-by-class --in-place cbom.md
```

Columns of `cbom.csv`: `Fix group, Layer, Location, Algorithm, Key size / mode,
Usage, What this means, Data class, Client, Server, Conf., Auth., Control,
Fix, Target / stopgap`. The view has six columns (Algorithm, What this means
with *Data: class.*, Conf., Auth., Fix (control), Evidence), one
`## <Fix group>` heading per group with an `<a id>` anchor, and rating
markers: 🔴 CRITICAL or High, 🟠 CRITICAL – vendor-blocked, 🟡 stopgap, below
target or Medium, 🟢 not at risk or Low. `--in-place` replaces the text
between `<!-- cbom:begin -->` and `<!-- cbom:end -->` (the name is
`--marker`).

```
<a id="edge-tls"></a>

## Edge TLS

| Algorithm | What this means | Conf. | Auth. | Fix (control) | Evidence |
|---|---|---|---|---|---|
| ECDHE X25519 | Recorded traffic can be decrypted later *Data: customer personal.* | 🔴 CRITICAL | 🟢 not at risk | Turn on hybrid key exchange | dns: www.example.com |
```

Never: edits `cbom.csv`, or anything in the Markdown file outside the marked
region.
