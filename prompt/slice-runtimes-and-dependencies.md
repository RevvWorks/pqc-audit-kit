# Slice: runtimes, dependencies, code host and CI (Layers 1 and 3)

Follow [rules.md](rules.md). Rate findings with [rubric.md](rubric.md) and the chosen policy. Read `work/network-facts.md` first: it says what each server supports and which TLS library production runs.

## Layer 1: runtimes and images

1. For each base image and OS version, record the OpenSSL or other TLS library it ships. Pin each to a digest or tag you can cite.
2. For each language runtime, record its version and the crypto library it links. For serverless or edge code, record the platform runtime, its compatibility date or flags, and who owns the TLS stack.
3. Look up in release notes which versions add ML-KEM and ML-DSA and the X25519MLKEM768 and SecP384r1MLKEM1024 TLS groups, and what upgrade each runtime needs. Cite the URL and its date.
4. For each HTTP client and database driver, record its TLS backend, whether it negotiates the hybrid groups, and whether the runtime lets the app set groups explicitly.
5. The runtime and base image are often the single reason every outbound link is classical while the peers already offer ML-KEM. Say so when that is the case, and name the one change that fixes it.
6. Check each client's TLS defaults against [reference/library-defaults.md](reference/library-defaults.md). When code sets nothing, the default applies, and some defaults are unsafe (for example libpq's `sslmode=prefer`, which neither verifies nor prevents a downgrade).

## Layer 3: dependencies, trust stores and the code host

7. Lockfiles: list the crypto, TLS, JWT/OIDC/SAML, session and encryption-at-rest libraries, with versions. Include any third-party SDK that signs requests (for example service-account JWTs), and mark the algorithms the third party fixes as vendor-controlled.
8. Run the package manager's audit without installing global tools, and record the counts by severity.
9. Trust stores: list every client that trusts a default WebPKI store and so accepts P-256 certificate chains, and every client given a private CA. A certificate forged with a broken CA key may never appear in Certificate Transparency logs. Record CT monitoring as a weak control, never as a fix.
10. Code host, with GET requests only: org 2FA requirement, branch protection and rulesets, allowed actions and workflow permissions, installed apps and webhooks (repo scope, age, still used?), deploy keys, dependency alerting, secret names (never values), environments and their reviewers. A `403` that asks for a paid plan is the finding ([rules.md](rules.md) 19).
11. CI/CD: action pinning per workflow file and line (by commit SHA or by tag), how deploys authenticate, stale deploy tokens, leftover template workflows, and artifact or image signing (a candidate for SLH-DSA or LMS).
12. Git: the object format (SHA-1 or SHA-256), commit signing on recent commits, and the signing key types.
13. SSH to the code host: the key exchange negotiated (`ssh -v`), the host key type, and the key types and ages on the code-host account (on GitHub, `gh api user/keys`, which needs the Git SSH keys read permission). The developer's other SSH keys are out of scope ([slice-code-and-secrets.md](slice-code-and-secrets.md), Layer 5).

## Output

14. Write `work/slice-runtimes-and-dependencies.md` with three parts:
    - CBOM rows, as a table with the columns of `cbom.csv` ([deliverables.md](deliverables.md));
    - other security findings, with severity;
    - what you couldn't inspect, why, and what access would close the gap.
    Return a summary of at most 15 lines, and flag anything the code-and-secrets slice needs.
