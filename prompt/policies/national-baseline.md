# Policy: national-baseline

> **Not yet used in an audit run.** This policy was written for the kit and hasn't been tested on a real audit. Its pointers to standards and dates are a starting point: verify each one before relying on it.

For teams that want to rate against their own national cyber agency's current guidance instead of the cautious reading. These agencies still accept 256-bit elliptic curves today and plan to phase them out over the next decade. The `cautious-2026-12` policy is stricter than all of them.

1. Pick the agency for the jurisdiction where the data lives or the customers are:
   - Canada: Canadian Centre for Cyber Security, [ITSP.40.111](https://www.cyber.gc.ca/en/guidance/cryptographic-algorithms-unclassified-protected-protected-b-information-itsp40111) (cryptographic algorithms) and [ITSM.40.001](https://www.cyber.gc.ca/en/guidance/roadmap-migration-post-quantum-cryptography-government-canada-itsm40001) (PQC migration roadmap).
   - United Kingdom: NCSC, its [migration advice](https://www.ncsc.gov.uk/news/ncsc-advises-urgent-action-on-migration-to-post-quantum-cryptography) and [TLS guidance](https://www.ncsc.gov.uk/blogs/post-quantum-updates-to-our-tls-guidance).
   - Germany: BSI TR-02102 (parts 1 to 4).
   - France: ANSSI's position papers on post-quantum migration (hybrid key exchange recommended).
   - European Union: the Commission's coordinated PQC implementation roadmap.
   - Australia: ASD's Information Security Manual, cryptography chapter.
   - United States, non-national-security systems: [NIST IR 8547](https://www.nist.gov/news-events/news/2026/10/nist-report-provides-guidelines-transition-post-quantum-cryptography) (transition to PQC standards).
2. Read the current version of that guidance and cite its title, version and date in the README. Don't rely on versions remembered from training.
3. Classify with the [rubric](../rubric.md)'s labels:
   - 🔴 **CRITICAL**: what the agency says to stop using now.
   - 🟡 **Stopgap**: what it allows until a stated date.
   - 🟢 **Target**: what it recommends for new systems.
   - 🟢 **Not at risk**: what it doesn't expect to change.
   - 🟡 **Below target** and 🟠 **CRITICAL – vendor-blocked**: as the rubric defines them.
4. Keep the [rubric](../rubric.md) rules that don't depend on the policy: symmetric primitives, fingerprints, vendor-blocked rows, and rating confidentiality and authenticity separately.
5. Even under a national baseline, record "harvest now, decrypt later" exposure: data that must stay confidential for ten years or more, sent today over classical key exchange.
