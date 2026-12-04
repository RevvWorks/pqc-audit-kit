# Platform notes

Provider-specific commands and traps, kept out of the method. These notes cover the platforms the kit was used with; for others, read the provider's docs for the same questions (read-only tokens, default hostnames and previews, database TLS and CA, network allow lists). Each note is a starting point. Check each command against the provider's current docs, and cite them with a date. All commands here are read-only.

## Cloudflare

1. Use `tools/cloudflare/cf-api.sh` for REST GET requests. It follows pagination and warns about partial lists.
2. Use `tools/cloudflare/cf-zone-report.sh ZONE_ID` for the zone's TLS settings, HTTP/3, DNSSEC and HSTS.
3. Analytics: GraphQL dataset `httpRequestsAdaptiveGroups`. The dimensions are `clientTLSKeyExchangeGroup`, `clientSSLProtocol`, `clientRequestHTTPProtocol`, `clientRequestHTTPHost`, `clientRequestPath` and `userAgent`. Plans limit how far back and how wide one query can go: `tools/cloudflare/queries/limits.graphql` reads the zone's own limits, and `tools/cloudflare/cf-graphql.sh` splits a longer range into windows.
4. Zone settings don't always reach every hostname. Pages and Workers custom domains on the same zone can behave differently from proxied DNS records. Probe each hostname.
5. A Pages project list has returned a partial set. Look projects up by name: `/accounts/<id>/pages/projects/<name>`.
6. Origin key exchange: automatic key exchange uses the hybrid group when the origin supports it, else classical. Requiring post-quantum hybrid fails connections to origins without ML-KEM. Check the current setting name in Cloudflare's docs.
7. SSL mode "Full" doesn't verify the origin certificate; "Full (strict)" does.
8. Wrangler keeps its login in its config directory (for example `~/Library/Preferences/.wrangler` on macOS, `~/.config/.wrangler` on Linux). List it by path and mode only.

## Fly.io

9. Read-only token: `fly tokens create readonly`.
10. Run the runtime check inside a machine without copying a file:
    `base64 < tools/inprod/runtime_check.py | fly ssh console -a APP -C "sh -c 'base64 -d | python3 - --flags NAME1 NAME2 --db-vars DATABASE_URL'"`.
    Add `--select` to choose a machine.
11. `fly secrets list` shows names and digests. A digest can't be matched against candidate values, so read flag values with the runtime check.
12. Fly's proxy terminates TLS for `*.fly.dev` and custom certificates. Check what it negotiates with `tools/tlsprobe.sh`.
13. The private network is WireGuard: `fly wireguard list` shows the peers.
14. Machines can reach Postgres over the private network (`.internal`) or the public internet; record which.

## Render

15. Use the `render` CLI or the API with an API key; there is no read-only key, so use GET requests only and record that.
16. Render Postgres has an IP allow list. `0.0.0.0/0` means open to the internet.
17. Run the runtime check through the service's shell, where the plan includes one.


## Supabase

18. The Postgres server certificate chains to Supabase's own root CA, which isn't in system trust stores. Download it from the project's database settings and pass it to the probe with `--cafile`.
19. The direct connection host may be IPv6-only. The pooler hosts (ports 5432 and 6543) support IPv4. Probe from inside production when the laptop has no IPv6.
20. "Enforce SSL" and network restrictions are project settings.


## GitHub

21. Branch protection and rulesets on private repositories need a paid plan, and environment required reviewers may need a higher tier; check GitHub's plan docs. The `403` "upgrade" response is the finding.
22. `gh api repos/OWNER/REPO/actions/secrets` lists secret names only. `gh api user/keys` lists the account's SSH public keys with their creation dates.
23. Read the SSH key exchange from `ssh -v -T git@github.com 2>&1 | grep kex`.

## Runtimes other than Python

24. For a runtime check where Python isn't in the image, run the equivalent one-liners in the production shell:
    - **Node:** `node -p process.versions.openssl`, and `node -e "require('https').get('https://www.cloudflare.com/cdn-cgi/trace',r=>r.pipe(process.stdout))"` for `kex=`.
    - **Erlang/Elixir:** `:crypto.info_lib()` and `:ssl.groups(:default)`, in a remote console.
    - **Go:** the binary's Go version (`go version -m BINARY`) decides the default groups.
    - **Any image with OpenSSL:** `openssl version`, and `openssl s_client -connect HOST:443 -brief </dev/null`.
    - **Flag values:** print only the named boolean and mode variables, never `env` in full.
