# Slice: application code, access control and secrets (Layers 4 and 5)

Follow [rules.md](rules.md). Rate findings with [rubric.md](rubric.md) and the chosen policy. Before you start, read the repository's security, auth, credential-rotation, webhook, logging and deployment docs, and `work/network-facts.md` (production flag values, database link verification, origins that answer directly).

Authentication and authorization gaps are often more urgent than the cryptography. Give items 1 and 2 the same care.

## Layer 4: application code and inbound trust

1. **Authentication, end to end.** For each way in (browser sessions, API tokens, CLI tokens, OAuth or OIDC logins, magic links, webhooks, inbound email, internal service calls), trace the request from the edge to the data and answer:
   - What proves who the caller is?
   - What happens when that proof is missing, expired or wrong?
   - Does a missing secret or a debug flag make the check fail open (let the request through unchecked)?
   For OIDC and SSO logins, check the issuer, the audience, the accepted algorithms and the tenant: a multi-tenant identity provider accepts accounts from every tenant unless the app checks.
2. **Authorization, end to end.** For each resource that holds customer data, find where the app decides that this caller may read or change this record:
   - Does every query carry the tenant or owner?
   - Can an ID from another tenant be passed in?
   - Do admin and internal routes check the role, or only that someone signed in?
   Cite the policy or query by file and line. Record a route with no check as High.
3. **Crypto calls.** Find every crypto, hash and random call (for example hashlib, hmac, secrets, random, uuid, itsdangerous, jwt, cryptography, crypto.subtle, Math.random, :crypto, :rand, Enum.random, SecureRandom), and record what each one protects.
4. **Sessions and tokens:**
   - session, cookie and CSRF signing and encryption;
   - auth tokens: the JWT algorithm, the signing key's source, lifetime and revocation;
   - magic links and password-reset tokens: format, lifetime, single use, rate limit;
   - unsubscribe and invitation tokens;
   - API and CLI token hashing and comparison.
   Check the library defaults in [reference/library-defaults.md](reference/library-defaults.md); code that sets nothing gets the default.
5. **TLS options in code:** what is passed to the database driver (`sslmode`, verification, CA file) and to each HTTP client (any `verify=False`, `rejectUnauthorized: false` or `verify_none`).
6. **Encryption at rest in the app:** ciphers, modes (flag CBC without encrypt-then-MAC), key length, key rotation, and which fields each one protects, stored OAuth tokens among them.
7. **Inbound trust:**
   - Webhook signature verification: is the comparison constant-time, and does it fail open when the secret is unset?
   - OAuth `state` and PKCE.
   - Bot checks on forms.
   - File uploads and feeds the app treats as authentic.
   - Certificate pinning.
8. **Inbound email.** Record what authenticates the sender (a DKIM, SPF, DMARC or ARC verdict read from the provider, or nothing) separately from what authenticates the provider's webhook to the app. Record what an attacker who can forge DKIM, a TLS peer or a webhook signature could inject.
9. **Browser assets:** third-party scripts and styles, whether each carries subresource integrity, the CSP, and CORS.
10. **Data at rest outside the app:**
    - object storage keys (provider-managed or customer-managed);
    - database disk encryption;
    - backups and their retention;
    - logs and error reporters, and whether they capture personal data, request bodies or raw third-party error bodies;
    - anything stored with an asymmetric key wrap.

## Layer 5: secrets and the admin plane

11. **The boundary.** Inspect only the credentials that can reach this app's systems:
    - the code-host account and its keys;
    - the logins for hosting, DNS/CDN, the database and email;
    - the app's own env files and secret stores;
    - its vendors' API keys.
    Other projects' keys and tokens on the developer machine are out of scope. If the owner opted in, count them by type and age; don't list them.
12. **Secrets inventory.** Build it from the env var names, sample env files, deploy config, rotation docs and code. For each secret, record:
    - what it unlocks;
    - where it is stored;
    - how it was delivered (CLI, dashboard, env file, CI secret; mark `[inferred]` when you can't observe it);
    - which environments receive it, preview deployments included;
    - which links it has crossed, using `work/network-facts.md`;
    - whether to treat it as exposed.
13. **Plaintext secret files** for this app: in the repository, its worktrees, and the config directories of the CLIs that manage its providers. List each by path, size, date and permission bits; never open one. Before you rate a file's permissions, check whether the machine has other human accounts. On a single-user Mac, mode 644 means readable by the owner's own processes, not by other people.
14. **Admin logins** for each in-scope provider and the code host: passkeys and FIDO2 keys, TOTP, SSO. Record what each vendor supports instead. Which method an account actually uses usually needs the dashboard; when you can't see it, list it in not-inspected.
15. **Stale access:** VPN and WireGuard peers, code-host SSH and deploy keys, API and deploy tokens, code-host apps and webhooks, and accounts nobody uses. Pruning them is cheap containment.

## Other security findings

16. List everything exploitable that the rubric doesn't classify, with severity. Don't drop any. Look in particular for:
    - the authentication and authorization gaps from items 1 and 2;
    - non-production builds or preview deployments that relax auth, bot checks or rate limits while holding production secrets;
    - debug, test or temporary endpoints in the deployed build, and dev-bypass flags, with how production blocks them;
    - webhook, signature or bot-check verification that fails open when its secret is unset;
    - tokens, codes or identifiers from a non-cryptographic random source;
    - secrets compared with `==` instead of a constant-time comparison;
    - inbound email trusted on the From: header alone, and inbound addresses that act as bearer secrets;
    - web forms that put unvalidated input into email headers, subjects or reply-to addresses;
    - logs and error reporters that capture personal data or raw third-party error bodies;
    - third-party browser scripts without subresource integrity, and CSP left in report-only mode.

## Output

17. Write `work/slice-code-and-secrets.md` with four parts:
    - CBOM rows, as a table with the columns of `cbom.csv` ([deliverables.md](deliverables.md));
    - the secrets inventory;
    - other security findings, with severity;
    - what you couldn't inspect, why, and what access would close the gap.
    Return a summary of at most 15 lines.
