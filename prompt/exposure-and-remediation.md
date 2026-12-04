# Exposure Report and Remediation Plan

The coordinator writes these two files after the slices are merged. Both are recommendations for the owner: apply none of them.

## exposure-report.md

Before recommending any change, assess:

1. **Exposure.** Using the secrets inventory and the CBOM, list which secrets and which data have crossed a classical-only or unverified link, as a table (link, what crossed it, data classes at risk). An unverified link (one where the client doesn't check the certificate) is interceptable today, whatever the policy; say so. List the secrets to rotate once their delivery channel is post-quantum or verified.
2. **Hardcoded algorithms** that should sit behind one config-driven, versioned interface: token formats, cipher tags, hash choices, TLS options. Name the files.
3. **Size limits that ML-DSA would break.** ML-DSA-65 signatures are about 3.3 KB and its public keys about 2 KB. Check:
   - the cookie size limit (4 KB);
   - URL length for emailed links;
   - JWTs in headers;
   - database column widths and fixed buffers.
   Changing a stored hash (MD5 or SHA-1 to SHA-384) changes column widths and any keys derived from it, and needs a backfill. Say which applies, and skip what doesn't.
4. **Handshake size.** Larger hybrid ClientHellos break some middleboxes and old clients. Name the clients and paths at risk, from the analytics.
5. **Settings that would break things if changed now.** Before recommending a provider setting, record what fails if it is turned on today, and order it after the fix it depends on. For example:
   - a CDN setting that requires post-quantum key exchange to the origin (on Cloudflare, the "post-quantum hybrid" requirement) fails while the origin can't negotiate ML-KEM;
   - DMARC `p=reject` before every sender is aligned drops mail;
   - raising the minimum TLS version cuts off the clients the analytics named.
   When recommending HSTS `includeSubDomains` or `preload`, list every subdomain from DNS and say whether each serves valid HTTPS. Preload is slow to undo.
6. **Trust that never expires:** verifiers that accept old keys or algorithms indefinitely, and secrets with no rotation path.
7. **Data minimization:** stored data, logs, backups and token lifetimes longer than needed. Each one widens the exposure.

## remediation-plan.md

8. Open with: "This is a recommendation; none of it has been applied." Then say that each change should go through the repository's normal review flow (issue, branch, pull request, tests), following its contribution rules.
9. Tag each item:
   - **[code]**: a code change, with the files;
   - **[toggle]**: a provider setting, with the dashboard path or CLI command;
   - **[vendor]**: depends on the provider, with the vendor's published status and a link.
   Every stopgap carries `TODO(pqc-migration)`.
10. For each item, link the CBOM fix group (`cbom.md#<group anchor>`), other findings (`other-findings.md#o3`) or secrets (`secrets-inventory.md#k2`) it resolves, and say how to verify it from outside afterward (the probe, header or query that shows it worked). A provider's API reports the setting, not what clients get.
11. Recommend the steps in this order, each with an anchor (`s1` … `s10`):
    1. **Containment, most sensitive data first.**
       - Rule out ongoing abuse of any High other finding with read-only queries, then fix it.
       - Make the link that carries the most sensitive data verified and post-quantum: often app to database, with verified TLS and the hybrid group if both ends support it, otherwise a tunnel or WireGuard with a pre-shared key. Restrict that link's allow list.
       - Upgrade the runtime and base image that the hybrid groups need.
       - Set TLS 1.3 minimums and hybrid key exchange at the edge, at the origin and on outbound clients.
       - Close direct access to the origin and to public preview deployments.
       - Prune stale access.
       - Decide whether to refuse classical-only visitors.
    2. **Rotate secrets**, in this order: fix the delivery channel, deliver the new secret over it (or out of band), switch the system to it, then revoke the old one. Start with the secrets that unlock the most data. Move plaintext secret files into a secret manager. Shorten token lifetimes, and delete stored data, logs and backups that aren't needed.
    3. **Fix the other security findings** not already in step 1.
    4. **Authenticity.**
       - P-384 or RSA-3072+ certificates.
       - DNSSEC algorithm 14.
       - The largest DKIM key the provider offers, DMARC enforcement, MTA-STS and CAA.
       - SSH key and key-exchange changes.
       - Admin-login and code-host 2FA changes, per vendor support.
       - Where the app trusts inbound email, forms or webhooks, a check that doesn't rely on a CRITICAL algorithm, or a narrower scope for what that input can do.
    5. **Compensating controls** where a vendor can't fix a link: application-layer AES-256-GCM encryption of the most sensitive fields, with keys delivered out of band; HMAC with pre-shared keys for service-to-service calls the team owns.
    6. **Agility and signing.** Put token, encryption, hash and TLS formats behind versioned config. Migrate signing the team owns to ML-DSA where the runtime supports it, otherwise to a stopgap.
    7. **Gates, so fixed items stay fixed:**
       - a lint rule that bans MD5, SHA-1, non-cryptographic random sources for secrets, and classical-only TLS options in new code;
       - tests that assert the TLS options passed to each HTTP and database client;
       - dependency alerting;
       - a scheduled live probe in CI (`tools/tlsprobe.sh` with a capable OpenSSL) that records the TLS versions, negotiated group and certificate key type on each production hostname, and fails on a CRITICAL result or a public preview hostname.
    8. **Rollout.** Stage each change: edge, then origin, then outbound clients, then database. Give each stage a rollback toggle, and watch error rates and handshake failures after each. Verify each step from outside after the change.
    9. **Vendor tracking.** One tracked issue per vendor-blocked or vendor-controlled CRITICAL row, holding the vendor's published status, the compensating control and a date to check again.
    10. **Decommissioning.** Telemetry that shows which algorithm each connection, token and login used, then removal of the legacy algorithms, keys and trust.
