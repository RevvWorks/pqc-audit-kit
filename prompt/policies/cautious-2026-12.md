# Policy: cautious-2026-12 (default)

This policy takes a cautious reading of the NSA advisory of 2026-12-02 on moving to post-quantum cryptography (https://www.nsa.gov/Press-Room/Press-Releases-Statements/Press-Release-View/Article/4662430/nsa-advises-immediate-transition-to-post-quantum-cryptography-to-protect-nation/). The advisory lists "elliptic curves other than P-384 or P-521 for ECDH or ECDSA, EdDSA" for replacement. Filippo Valsorda reads that as a classical break of 256-bit curves (https://words.filippo.io/nsa-advisory/). Under this reading, traffic and signatures protected only by a 256-bit curve may be readable or forgeable now, so the plan includes containment as well as migration.

The README must say this reading is not confirmed: the advisory names no curve, and the US agencies' [joint statement](https://www.cisa.gov/news-events/news/joint-statement-recent-advances-cryptographic-and-cybersecurity-capabilities) says the findings are not an immediate and widespread threat. This policy is stricter than every national baseline in [national-baseline.md](national-baseline.md).

## Classification

1. **🔴 CRITICAL**: any 256-bit elliptic curve used alone for key exchange, signatures or certificates: P-256 (secp256r1, prime256v1), Curve25519, X25519, Ed25519 and secp256k1. Also RSA below 3072 bits, SHA-1, MD5, 3DES, RC4, CBC mode without encrypt-then-MAC, and TLS below 1.3.
2. **🟢 Target**:
   - Key exchange: ML-KEM (FIPS 203). For TLS 1.3, the hybrid groups X25519MLKEM768 or SecP384r1MLKEM1024 (RFC 10024; check the RFC for the full list of groups). ML-KEM-1024 where CNSA 2.0 applies.
   - Signatures: ML-DSA (FIPS 204; ML-DSA-65 or ML-DSA-87). For firmware, boot and code signing, hash-based signatures (SLH-DSA, FIPS 205; LMS or XMSS).
   - Symmetric and hashing: AES-256-GCM, ChaCha20-Poly1305, SHA-384, SHA-512, SHA3-256 and up.
3. **🟡 Stopgap**, only where the runtime or vendor doesn't support the target yet: P-384 (secp384r1) or RSA-3072+ for PKI roots, leaf certificates, JWTs, DNSSEC, DKIM and SSH. RSA-2048 is never a stopgap; where the provider can't go higher, rate it 🟠 CRITICAL – vendor-blocked ([rubric](../rubric.md) rule 4). Every stopgap carries `TODO(pqc-migration)` in the plan so its removal is tracked.

## Rules this policy adds to the [rubric](../rubric.md)

1. X25519 inside a hybrid group (X25519MLKEM768) is the target. X25519 alone is CRITICAL.
2. WireGuard (Curve25519) is CRITICAL unless a pre-shared symmetric key is configured.
3. DNSSEC algorithm 13 (ECDSA P-256) is CRITICAL; algorithm 14 (P-384) is the stopgap.
4. DKIM: RSA-1024 and RSA-2048 are both CRITICAL. RSA-3072+ is the stopgap where the provider offers it; many offer only 1024 and 2048.
5. SSH: Ed25519 and ECDSA P-256 keys are CRITICAL. OpenSSH 10.0+ uses `mlkem768x25519-sha256` key exchange by default (target). Newer OpenSSH releases add `ssh-mldsa44-ed25519` signature keys; check the release notes for the version that enables them by default.
6. Passkeys and FIDO2 security keys (ES256, P-256) are CRITICAL by policy, and almost always vendor-blocked. They still stop phishing; the report says to keep using them.
