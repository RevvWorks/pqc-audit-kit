# Policy: cnsa-2.0

> **Not yet used in an audit run.** This policy was written for the kit and hasn't been tested on a real audit. Its pointers to standards and dates are a starting point: verify each one before relying on it.

For systems that must meet the NSA's Commercial National Security Algorithm Suite 2.0 (US national security systems and their suppliers). It doesn't assume a classical break of 256-bit curves. It sets the algorithms and the dates by which they must be in use.

## Classification

1. **🔴 CRITICAL**: anything outside CNSA 2.0 on a system already past its deadline. This includes RSA, finite-field Diffie-Hellman and elliptic curves used alone after the transition date, SHA-1, MD5, 3DES, RC4, and TLS below 1.3.
2. **🟢 Target**: ML-KEM-1024 for key establishment; ML-DSA-87 for signatures; LMS or XMSS for firmware and software signing; AES-256; SHA-384 or SHA-512.
3. **🟡 Stopgap**, before the deadline: P-384 ECDH and ECDSA, RSA-3072+, and hybrid groups such as SecP384r1MLKEM1024. X25519MLKEM768 is a stopgap under this policy, not the target, because ML-KEM-768 is below the CNSA 2.0 parameter set.

## Dates

Check the current NSA CNSA 2.0 FAQ for the deadlines that apply to each system type (software and firmware signing, web browsers and servers, networking equipment, operating systems, custom and legacy applications). Cite the document and its date in the README. Don't rely on dates remembered from training.

The rest of the method, including the [rubric](../rubric.md) rules for symmetric primitives, fingerprints and vendor-blocked rows, applies unchanged.
