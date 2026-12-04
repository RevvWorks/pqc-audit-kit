# Deliverables

Deliver separate files. Each file stands on its own, so it can go to whoever owns that area.

## Files

| File | What it holds |
|---|---|
| `README.md` | The summary. Read it first. |
| `glossary.md` | Every algorithm, protocol, term and rating label the report uses. |
| `cbom.csv` | The Cryptographic Bill of Materials, every column. The source of truth for the CBOM. |
| `cbom.md` | A readable six-column view of the CBOM, generated from the CSV. |
| `secrets-inventory.md` | Every secret, where it lives, how it got there, whether to treat it as exposed, and the rotation order. |
| `other-findings.md` | The security findings outside the policy, with severity. |
| `not-inspected.md` | What the audit couldn't see, why, and what access would close the gap. |
| `exposure-report.md` | What has crossed classical links, and what would break if fixed carelessly ([exposure-and-remediation.md](exposure-and-remediation.md)). |
| `remediation-plan.md` | The recommended steps, in order ([exposure-and-remediation.md](exposure-and-remediation.md)). |
| `work/` | Raw probe output, query files and slice notes: the evidence. |

## Format

1. Write GitHub-flavored Markdown that renders the same in VS Code's preview and on GitHub. Use no raw HTML for styling; GitHub strips `style` attributes.
2. Start each file with a navigation line that links every file in the set, the current one in bold:
   `**README** · [Glossary](glossary.md) · [CBOM](cbom.md) · [Secrets inventory](secrets-inventory.md) · [Other findings](other-findings.md) · [Not inspected](not-inspected.md) · [Exposure Report](exposure-report.md) · [Remediation Plan](remediation-plan.md)`
3. Write every mention of another file as a relative link. Give everything other files link to an explicit anchor (`<a id="o3"></a>` before other finding O3, `<a id="s1"></a>` before plan step 1), and link to it as `other-findings.md#o3`.
4. Mark every rating with its emoji ([rubric.md](rubric.md)): 🔴 🟠 🟡 🟢. The markers show in GitHub, editors, Linear and Slack. Keep `cbom.csv` plain so it sorts.
5. Number findings and plan steps, so readers can tick them off and agents can cite them.
6. Write dates as yyyy-mm-dd, and give relative times ("since the upgrade") a date.

## README.md

7. A title with the app name and the date.
8. **In short**: at most five sentences on what matters most and what to do first.
9. The read-only statement: this assessment recommends changes and made none.
10. **Scope**: what is in scope and out of scope, and why (update it when the owner narrows the scope, so findings for a dropped domain don't read as open work); the deployed commit audited; the policy chosen; the token reach beyond scope.
11. **Threat model**: the policy in plain words, and whether its reading is confirmed. Then the rating labels, each defined in one plain sentence.
12. **Top findings**: the 5 to 10 most urgent items from any file, the other findings included. Each gives the effect in plain words, the fix, who can make it (the team's code, a provider setting, or the vendor), and a link to its detail.
13. **Assumptions**: everything marked `[assumed]` or `[inferred]`.
14. **Files**: an index of the other files.

## glossary.md

15. Every algorithm, protocol and term the report uses, in one or two plain sentences each:
    - what it is;
    - where the developer meets it (browser padlock, DNS records, email headers, SSH keys, login settings);
    - its rating under the policy.
    For example: X25519MLKEM768, P-256, Ed25519, RSA-2048, HMAC, DKIM, DNSSEC algorithm 13, MTA-STS, HSTS, OIDC, WireGuard, plus each rating label.

## The CBOM

16. `cbom.csv` has these columns:
    `Fix group,Layer,Location,Algorithm,Key size / mode,Usage,What this means,Data class,Client,Server,Conf.,Auth.,Control,Fix,Target / stopgap`
    - **Layer** is 1 (runtimes and images), 2 (network, edge, DNS and mail), 3 (dependencies, code host and CI), 4 (application code) or 5 (secrets and admin plane).
    - **Fix group** names the fix that resolves the row (for example "A. CDN zone settings (toggle)"). Rows that share a fix share a group.
    - **Location** cites `file:line`, or the exact command and the relevant line of its output.
    - **What this means** is one plain sentence about the row's risk, for example "Someone who recorded this traffic could read the form data later."
    - **Client** and **Server** are separate capabilities; the fix belongs to the side that lacks the hybrid group.
    - **Control** is `we` (code or config the team owns), `toggle` (a provider setting the team can change) or `vendor` (only the provider decides).
    - A row may say `n/a` with the reason (for example "no separate origin").
17. `cbom.md` holds a short legend (markers, Conf., Auth., the control words), then the lines `<!-- cbom:begin -->` and `<!-- cbom:end -->`. Fill them with `tools/cbom/cbom_render.py cbom.csv --in-place cbom.md`. The tables have six columns (Algorithm, What this means with the data class, Conf., Auth., Fix with its control, Evidence), grouped by fix.
18. When the CBOM runs past about 40 rows, add a second view sorted by data class and then risk, so the link that carries the most sensitive data comes first: add `<!-- cbom-by-class:begin -->` and `<!-- cbom-by-class:end -->` lines, and run `cbom_render.py cbom.csv --sort data-class --class-order "<classes as written in the CSV, most sensitive first>" --marker cbom-by-class --in-place cbom.md`.
19. On a small system, fold repeated rows into a note.

## secrets-inventory.md, other-findings.md, not-inspected.md

20. `secrets-inventory.md` starts with a "Rotation order" section (anchor `rotation-order`), then a table with one row per secret, each with an ID (K1, K2, …) and an anchor: the secret's name, what it unlocks, where it is stored, how it was delivered, which environments receive it, and whether to treat it as exposed. Never write a secret's value.
21. `other-findings.md` has one entry per finding, each with:
    - an ID and anchor (O1, O2, …) and the severity marker;
    - what an attacker could do, in plain words;
    - the fix;
    - the evidence (`file:line`).
22. `not-inspected.md` has one row per gap: the item, why it couldn't be inspected, and how to close it. Tokens whose scopes couldn't be verified go here.

## Reviewing and sharing

23. Tell the owner to review the Markdown in VS Code's side-by-side preview (`Cmd+K V` on macOS, `Ctrl+K V` elsewhere), where links between files work. The CSV opens in a spreadsheet.
24. The report describes unfixed vulnerabilities. Say in the README that it should be shared only through a private repository or a private channel, never a public or hosted link, until the 🔴 items are fixed.
