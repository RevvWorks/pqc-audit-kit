# Rules for the whole audit

Paths that start with `tools/` are relative to the kit's folder (for example `../pqc-audit-kit/tools/`), not to the audited repository.

The coordinator and every slice agent follow these rules. They hold from the first command to the last.

## Read-only

1. Change no files except the report files, which go in the report folder the owner named, outside the repository.
2. Change no git refs, branches or checkouts in the owner's repository. To audit the deployed branch, shallow-clone it into the report's `work/` folder, or a scratch folder, and audit that clone (`git clone --depth 1 --branch <default> <remote-url> <dir>`). `git fetch` in the owner's checkout counts as a change, because it moves `origin/*`.
3. Rotate no secrets, open no issues or pull requests, and send no messages.
4. Run no write commands against any provider: cloud, hosting, DNS/CDN, database host, email provider or code host. Use GET or HEAD requests only. Call no endpoint that changes state, files a report or sends mail.
5. In a production shell, run only commands that read: versions, the values of boolean and mode flags, and outbound handshakes. Change nothing there and restart nothing.

## Secrets and tokens

6. Never print, grep, `cat` or copy a secret file, private key or token store. List such files by path, size, date and permission bits only.
7. To use a token the owner named, load it inside a subshell at call time and pass it straight to the command, without printing it:
   - from a file holding only the token: `TOK=$(cat "$FILE")`;
   - from an env file: `TOK=$(set -a; . "$ENV_FILE" >/dev/null 2>&1; printf %s "$VAR_NAME")`.
   Many repositories have hooks that block reading `.env` files with grep; sourcing in a subshell is the approach that works and never echoes the file. Never run with `set -x` while a token is in a variable.
8. Try to confirm each token is read-only with the provider's token-verify endpoint. Some providers don't show a token's scopes there (Cloudflare's verify endpoint reports only "active"). In that case record "scopes unknown" in `not-inspected.md`, and keep to GET and HEAD requests.
9. Some account-owned tokens verify at an account endpoint rather than the user endpoint, so a "token invalid" result may mean the wrong endpoint.
10. Limit API calls to the zones, projects and apps in scope. When a token reaches more than that, record its extra reach as a least-privilege finding (for example "this token can read N zones; 1 is in scope") and don't inspect the others.
11. Don't print account emails, personal names or customer data in the report. Name a person by role.

## Probing

12. Probe the system's own hostnames freely with ordinary handshakes and GET requests.
13. Probe a third-party API host only with the owner's permission, with one handshake that offers every group at once (`tools/tlsprobe.sh --third-party HOST`), and record the negotiated group. Without permission, record the server's capability as unknown and treat the link as classical.
14. Use a client that can offer the hybrid groups (OpenSSL 3.5 or later). On macOS, `/usr/bin/openssl` and `/usr/bin/curl` are LibreSSL and can't. With a weaker client, a "classical" result is the client's limit, and the CBOM must say so.
15. Use bash for scripts and loops; zsh doesn't split words in unquoted variables.

## Evidence

16. Every finding cites its evidence: `file:line` in the deployed code, or the exact command and the relevant line of its output, so the owner can re-run it. Save raw command output in `work/`.
17. Settings show intent; probes show behavior. A provider setting can apply to some hostnames and not others (for example a CDN zone setting that doesn't reach a hosted-pages custom domain on the same zone). Report behavior per hostname, from probes, and cite the setting as the cause.
18. List endpoints can silently return a partial set. Before concluding that a resource is missing or outside the account, look it up by name. Treat a list result as incomplete unless its pagination fields show it is complete.
19. A `403` that says the feature needs a paid plan (for example branch protection on a private repository on GitHub Free) is itself the finding: the control isn't available. Record it that way.
20. Some facts can't be observed, such as how a secret was delivered or which links it crossed. Infer them from templates, scripts and docs, and mark them `[inferred]`.
21. If the code has none of the things an item asks about, say so in one line, cite the search you ran, and move on.
