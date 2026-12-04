# Slice: network, edge, DNS and mail (Layer 2)

Run this slice first. The other slices depend on its facts. Follow [rules.md](rules.md), rate with [rubric.md](rubric.md) and the chosen policy, and use the tools in `tools/`: hand-written probes misparse `openssl s_client` output. [reference/platform-notes.md](reference/platform-notes.md) has the provider-specific commands.

## Hostnames and edge

1. List every public hostname in scope, including platform default hostnames and preview deployments. Run `tools/tlsprobe.sh HOST` on each and save the output in `work/probe-<host>.txt`. It records:
   - the TLS 1.3 groups accepted (hybrid and classical);
   - TLS 1.2 key exchange, probed with the certificate's curve in the offer, so a server with a P-256 certificate isn't misreported;
   - the TLS versions accepted, down to 1.0;
   - the certificate chain's key types, and any RSA fallback certificate;
   - the `alt-svc` header.
2. When a hostname advertises HTTP/3 (`alt-svc: h3`), browsers reach it over QUIC, which is always TLS 1.3, even when TCP is limited to TLS 1.2. The probe measures what the server can do. The CDN's analytics (step 4) measure what clients get. Report both, and treat the analytics as the measurement of record.
3. Proxied paths have two legs: visitor to CDN, and CDN to origin. Probe both. Check whether the origin answers directly, bypassing the CDN and its settings (`tools/headers.sh --origin URL`). Record the CDN's origin TLS mode, and whether it verifies the origin's certificate.
4. With CDN access, query the per-request analytics by negotiated key-exchange group and TLS version. Break them down by hostname, by user agent, and by path with user agent (`tools/cloudflare/cf-graphql.sh`: run `queries/limits.graphql` first for the plan's window, then the three `queries/tls-*.graphql` files). Use the longest window the plan allows, a week if possible. Run this right after the probes. The analytics:
   - measures the share of hybrid handshakes;
   - shows whether any real client still uses old TLS, which decides whether raising the minimum is safe;
   - names the classical-only clients, often the team's own uptime monitor and vendor webhooks.
5. Record the CDN settings: minimum TLS version, TLS 1.3, post-quantum key exchange to visitors and to origin, origin TLS mode, edge and origin certificate key types, HTTP/3, and edge function code that signs, hashes or holds secrets (`tools/cloudflare/cf-zone-report.sh` on Cloudflare). Report each setting next to the probe that shows its effect per hostname ([rules.md](rules.md) 17).
6. Hosting provider ingress: which side terminates TLS, the certificate key type, and what the provider lets you configure. Say plainly where the setting is the vendor's.
7. Platform default hostnames and preview deployments: for each, record:
   - whether it is public;
   - whether it skips the zone's firewall, headers and TLS settings;
   - whether it runs with production secrets;
   - whether bot checks, auth or rate limits are relaxed there.
8. Security headers on every hostname (`tools/headers.sh`): HSTS (max-age, includeSubDomains, preload), CSP (enforced or report-only), and the HTTP-to-HTTPS redirect. Record which layer sets each header (application, server, worker or CDN setting), and flag a header set in two places.

## Data stores and private links

9. Database and other data stores. Answer three questions separately, in this order:
   1. **Is the link verified?** Does the client check the server's certificate and hostname? Database providers often use a private CA that isn't in the system trust store, so a default client either fails verification or, more often, doesn't verify at all (libpq's `sslmode=prefer` and `require` don't). An unverified link can be intercepted today, whatever the key exchange.
   2. **What does it negotiate?** Run `tools/tlsprobe.sh --starttls postgres HOST PORT` (or `tools/pgprobe.py`) for the TLS version, group and chain. Pass `--cafile` with the provider's CA when it publishes one.
   3. **What can reach it?** Is the path public internet, private network or tunnel, and what is the network allow list? A database open to `0.0.0.0/0` changes the containment plan.
   Assess first the link that carries the most customer data. When the database is reachable only over IPv6 or only from the hosting network, probe from inside production (step 11).
10. Private networks and VPNs: WireGuard or other meshes, whether a pre-shared key is in use or possible, and stale peers.

## Production runtime

11. If the owner allowed a production shell, run `tools/inprod/runtime_check.py` inside a production machine or container ([reference/platform-notes.md](reference/platform-notes.md) shows how to pipe it in per platform). It prints:
    - the runtime's TLS library version;
    - the values of the boolean and mode flags you name, never secrets. Choose the names from the environment variable list: anything named like `*_DISABLED`, `*_BYPASS`, `*_VALIDATION*`, `FAKE_*`, `*_ENCRYPTED`, `*_MODE`, `DEBUG`, or an environment name. A secret's name says a flag exists; only its value says whether a webhook check is switched off in production;
    - a verified database handshake per database URL variable (host and port only);
    - the key exchange that runtime gets from a known hybrid endpoint.
    For a runtime other than Python, run the equivalent one-liners from [reference/platform-notes.md](reference/platform-notes.md).
12. For third-party API hosts the app calls, run `tools/tlsprobe.sh --third-party HOST` once each, with the owner's permission ([rules.md](rules.md) 13).

## DNS and mail

13. DNS: the DNSSEC algorithm and CAA records for each zone.
14. Email, per sending domain and subdomain:
    - the DMARC policy (`p=`), including what subdomains inherit;
    - SPF includes for providers no longer used;
    - DKIM key type and size for each selector in use (look up the selectors the providers document, and leftover ones);
    - MTA-STS and TLS-RPT;
    - the TLS the provider uses to send mail.
    Mail domains that the app doesn't send from are out of scope unless the owner says otherwise. Note them in the README's Scope section if they hold admin logins.

## Output

15. Write `work/network-facts.md` first, as short facts the other slices can use: each server's capability, the production TLS library, the flag values, the database link's verification, the origins that answer directly, and the preview deployments that hold production secrets.
16. Then write `work/slice-network.md` with three parts:
    - CBOM rows, as a table with the columns of `cbom.csv` ([deliverables.md](deliverables.md));
    - other security findings, with severity;
    - what you couldn't inspect, why, and what access would close the gap.
    Return a summary of at most 15 lines.
