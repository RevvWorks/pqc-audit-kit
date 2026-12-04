# Before you start: what the owner decides and provides

**The owner** is the person running the audit who can grant access to the systems. Every prompt in this kit uses the word in that sense. Where the repository's agent instructions or an organization's policy say something different from the owner, the owner decides and the report records it.

The agent asks these questions once, at the start, all together. Each item has a default; the agent proposes it and moves on if the owner accepts.

1. **Report folder.** Default: `../security-audits/<yyyy-mm-dd>-<repo>-pqc/`, outside the repository, with a `work/` subfolder for raw probe output. The report describes unfixed vulnerabilities, so it never goes into the audited repository or anywhere public.
2. **Scope.** Which domains, DNS zones, hosting apps, databases and cloud projects belong to this app. Default: those the repository's deployment config and environment variable names point to. Everything else a token can reach is out of scope (see 5).
3. **Policy.** Which rubric to rate against: `cautious-2026-12` (default), `cnsa-2.0`, or `national-baseline`, all in [policies/](policies/). The policy changes the ratings; the method stays the same.
4. **Which data is most sensitive.** The audit uses this only to decide which links to fix first. Default: the project's own data classification if it has one, otherwise `credentials, customer personal, customer business, internal, public`, most sensitive first.
5. **Read-only tokens, one per provider.** Give each as a file path, or as an env file plus the variable name. The agent loads it at call time and never prints it. Suggested scopes:
   - Cloudflare: one API token limited to the in-scope zones, with Zone Read, Zone Settings Read, DNS Read, Analytics Read, and Pages Read or Workers Scripts Read if the app uses them.
   - GitHub: a fine-grained token with read-only Administration, Metadata, Actions, Secrets (names only), Webhooks and Dependabot alerts on the repo; organization Administration and Members (read) for org settings; and the account's Git SSH keys (read). Or the `gh` CLI login, used for GET requests only.
   - Fly.io: `fly tokens create readonly`.
   - Render, Supabase and other providers: the provider's read-only token or role, where one exists. Where none exists, the owner's CLI login, used for GET requests only; the agent records that in `not-inspected.md`.
   - Email provider (for DKIM key sizes and inbound authentication results): read-only API key, if offered.
6. **Third-party probes.** Permission to open one TLS handshake to each third-party API host the app calls (for example a payment or LLM provider), to learn whether it supports post-quantum key exchange. Default: yes, one handshake each, no requests.
7. **Production shell.** Whether the agent may open a read-only shell or exec in a production machine or container to read the runtime's TLS library version, the values of boolean and mode flags (never secrets), and a handshake from inside. Default: yes, if the platform offers one.
8. **The admin-plane boundary.** The agent inspects only credentials that can reach this app's systems (see the [code and secrets slice](slice-code-and-secrets.md), Layer 5). Default: other projects' keys and tokens on the developer machine are out of scope; if the owner opts in, the agent lists them as counts only.
9. **Earlier scans.** Where any earlier security scan, penetration test or data inventory lives. Default: none.
10. **What is deployed.** The production branch, and how to tell which commit or image is live (a deploy log, a `/version` endpoint, the platform's release list). Default: the remote default branch.

The agent writes the answers into the README's Scope and Assumptions sections. An item the owner can't answer becomes an assumption marked `[assumed]`.

## The owner's time

This checklist, a few answers during the run, and reading the report. The agent's time depends on the number of services, hostnames and providers in scope.
