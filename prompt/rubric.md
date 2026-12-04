# Rubric: how to rate a finding

The [policy](policies/) decides which algorithms fall under which label. This file defines the labels and the rules that hold under every policy.

## Labels

Define each label in plain words in the README and the glossary, where the reader first meets it. Use the emoji marker with the label everywhere except `cbom.csv`, which stays plain so it sorts.

| Marker | Label | Meaning |
|---|---|---|
| 🔴 | **CRITICAL** | Replace it. Under the policy, someone could read this traffic or forge this signature. |
| 🟠 | **CRITICAL – vendor-blocked** | CRITICAL, but only the provider can fix it. Write the provider's maximum, as in "CRITICAL – vendor-blocked (provider maximum RSA-2048)". Track the vendor and add a compensating control. |
| 🟡 | **Stopgap** | Acceptable until the target is available; carries `TODO(pqc-migration)`. |
| 🟡 | **Below target** | Not at risk from the assumed weakness, but weaker than the target (a shorter hash or key). Fix it when the code is next touched. |
| 🟢 | **Target** | The post-quantum or hybrid algorithm the policy recommends. |
| 🟢 | **Not at risk** | The weakness this audit assumes doesn't affect it. It still has to be used correctly. |

For the other security findings, which the policy doesn't classify, use severity instead: 🔴 **High** (exploitable now, or exposes customer data), 🟡 **Medium**, 🟢 **Low**.

Always write the label next to its marker: 🟡 and 🟢 each cover more than one label.

## Rules

1. Rate every finding twice:
   - **confidentiality**: whether traffic or data could be read, including traffic recorded now and read later;
   - **authenticity**: whether a peer, certificate, token, email or webhook could be forged.

   "Classical" means protected only by pre-quantum public-key algorithms (RSA, elliptic curves). Traffic recorded today over a classical link may be decrypted later ("harvest now, decrypt later").
2. A link is classical when either side can't negotiate the hybrid group. Record client capability and server capability separately; the fix belongs to the side that lacks it.
3. Symmetric primitives the app owns (HMAC-SHA256 tokens and JWTs, AES-GCM, ChaCha20/XChaCha20) are 🟢 not at risk, or 🟡 below target where the key or hash is shorter than the target. They are never CRITICAL. Symmetric keys delivered out of band are the fallback where a link can't be fixed. The one exception is HMAC-SHA1 (rule 6).
4. Where the provider's maximum is below the stopgap (DKIM capped at RSA-2048, DNSSEC offered only as algorithm 13, git's SHA-1 object IDs), rate the row 🟠 CRITICAL – vendor-blocked. These rows go to vendor tracking. 🟠 is as serious as 🔴; only the provider can fix it.
5. MD5 and SHA-1:
   - Each row records whether the use protects integrity or authenticity, or is only a fingerprint, dedup key or cache key.
   - It also names what breaks if the hash changes (column widths, dedup keys, downstream warehouses or exports), because that decides the backfill.
   - A fingerprint-only use is CRITICAL by name and harmless in use. Leave it out of containment; fix it the next time the code changes.
6. HMAC-SHA1 (for example a signed-cookie library's default) is CRITICAL by policy, but forging it is not practical. Leave it out of containment; fix it with the next change to that code.
7. SHA-256 used only as a fingerprint is 🟡 below target. Summarize all such uses in one row, unless one feeds a pseudonym, an identifier shown to others, or a security decision.
8. The data class a link carries decides its order in the plan. Use the project's data classification if it has one. Otherwise propose a short one (for example credentials, customer personal, customer business, internal, public).
