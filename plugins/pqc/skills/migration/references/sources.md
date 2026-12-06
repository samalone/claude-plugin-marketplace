# Sources

Newest first. Each entry separates **what the source says** (quoted where it
matters) from interpretation, which belongs in `decisions.md`. Add new sources at
the top, with the date read.

---

## Anthropic & OpenAI: "Joint statement on recent advances in cryptography"

- **Published:** 2026-12-05. **Read:** 2026-12-06.
- **URL:** https://www.anthropic.com/news/joint-statement-cryptography
- **Says:**
  - "In recent months, while testing unreleased models, researchers at Anthropic
    and OpenAI separately found weaknesses in some of the cryptography that
    protects the internet. The weaknesses are in the underlying mathematics and
    have always existed."
  - The findings "do not affect NIST's post-quantum standards and they aren't an
    immediate threat to the public."
  - They are "unrelated to Anthropic's recent papers on lattice cryptography"
    (https://github.com/anthropics/formal-math/tree/main/lattices).
  - "Anthropic and OpenAI are aggressively bringing forward the migration of our
    own systems from several years out to the first half of 2027, with critical
    systems finishing migration earlier."
  - "We strongly support the government's call to speed up the move to
    post-quantum cryptography—the new standards rely on different math
    principles that do not share the same weaknesses."
  - The companies won't publish their methods or exact discovery timelines. They
    have restricted access to the findings and tightened safeguards so their
    models don't help develop new attacks on widely used cryptography.
- **Doesn't say:** which algorithms are affected, key sizes, per-protocol
  guidance, or anything about symmetric cryptography or hashes.

## NSA: "NSA Advises Immediate Transition to Post-Quantum Cryptography to Protect National Security Systems"

- **Published:** 2026-12-02. **Read:** 2026-12-06. The text was supplied by the
  user, because nsa.gov returned HTTP 403 to automated fetches.
- **URL:** https://www.nsa.gov/Press-Room/Press-Releases-Statements/Press-Release-View/Article/4662430/nsa-advises-immediate-transition-to-post-quantum-cryptography-to-protect-nation/
- **Says:**
  - It advises NSS owners, operators and vendors to "immediately accelerate the
    transition to post-quantum cryptography (PQC)."
  - "Frontier SI companies have engaged with the U.S. government to responsibly
    disclose recent discoveries that impact the security of some cryptographic
    systems currently in use. This threat, alongside the existing concerns about
    quantum computing, presents a significant threat…"
  - "Adversaries are already collecting encrypted information to decrypt once
    the capabilities become available."
  - "Firmware signatures and hardware roots of trust present additional
    challenges because their cryptographic algorithms may be difficult to update
    throughout a device's operational lifetime."
  - NSS must prioritize **CNSA 2.0**, identify quantum-vulnerable dependencies,
    and plan modernization.
  - Priority actions:
    - inventory cryptographic dependencies, including public-key algorithms,
      digital signatures and firmware validation;
    - prioritize quantum-resistant firmware signatures and hardware roots of
      trust;
    - specify CNSA 2.0 in acquisitions;
    - plan for fielded equipment, including replacing hardware;
    - ensure **cryptographic agility**: "sufficient processing power, memory,
      and capacity for future algorithm updates";
    - track and report quantum-vulnerable systems.
  - Next steps: "Step 1: Inventory your cryptographic dependencies. Step 2:
    Assess risk. Step 3: Triage and implement."
- **Refers to, not yet read:** the NSA advisory *"Immediate Actions to Push
  Toward Post-Quantum"*. **Obtaining it is an open item.**
- **Background (model knowledge, not from this release):** CNSA 2.0 (NSA, 2022)
  specifies ML-KEM-1024, ML-DSA-87, LMS/XMSS for firmware and software signing,
  AES-256, and SHA-384/SHA-512.

## ONCD / NSA / CISA: "Joint Statement on Recent Advances in Cryptographic and Cybersecurity Capabilities"

- **Published:** 2026-12-02. **Read:** 2026-12-06.
- **URL:** https://www.cisa.gov/news-events/news/joint-statement-recent-advances-cryptographic-and-cybersecurity-capabilities
- **Says:**
  - Frontier "Super Intelligence (SI)" models "have demonstrated the capability
    to solve some of the most complex and previously unsolved problems in the
    field of mathematics." SI companies "have disclosed discoveries that impact
    the security of some cryptography currently in use."
  - "Our current assessment, in consultation with these technology companies, is
    that recent SI advances do not present an immediate and widespread threat to
    that cryptography."
  - Industry and government should "expeditiously upgrade our digital
    infrastructure."
  - It cites Executive Order 14412, "Securing the Nation Against Advanced
    Cryptographic Attacks" (signed June 2026), which the Administration has
    "further accelerated."
- **Doesn't say:** which algorithms, deadlines, or technical steps.

## NIST IR 8547: "Transition to Post-Quantum Cryptography Standards" (final)

- **Published:** October 2026, approved 2026-10-21. **Read:** 2026-12-06.
  It predates the December disclosures and is framed entirely around quantum
  computing.
- **URL:** https://nvlpubs.nist.gov/nistpubs/ir/2026/NIST.IR.8547.pdf
- **Federal deadlines (EO 14412, OMB M-26-15):**
  - high-value and high-impact systems: PQC for key establishment by
    **2030-12-31**, and for signatures by **2031-12-31**;
  - TLS 1.3 support required by **2030-01-02**;
  - overall federal target, from NSM-10: **2035**.
- **Quantum-vulnerable algorithms, at all security strengths (112 and 128
  bit):**
  - RSA (signatures and key transport);
  - ECDSA and EdDSA;
  - finite-field DH/MQV and EC DH/MQV.

  All are **deprecated after 2030 and disallowed after 2035**. This replaces
  SP 800-57's earlier plan to disallow 112-bit schemes on 2031-01-01.
- **Approved post-quantum algorithms:**

  | Family | Parameter sets | Category |
  |---|---|---|
  | ML-KEM (FIPS 203) | 512 / **768** / 1024 | 1 / 3 / 5 |
  | ML-DSA (FIPS 204) | 44 / 65 / 87 | 2 / 3 / 5 |
  | SLH-DSA (FIPS 205) | SHA2/SHAKE-128/192/256 [s/f] | 1 / 3 / 5 |
  | LMS/HSS, XMSS/XMSS^MT (SP 800-208) | SHA-256/192, SHAKE256/192, SHA-256, SHAKE256 | 3 / 5 |

  - "NIST recommends using ML-KEM-768 as the default parameter set."
  - HQC will become an approved alternative KEM once it is published.
  - No further non-PQC public-key schemes will be standardized.
  - Pre-hash ML-DSA and SLH-DSA need a digest at least as strong as the
    parameter set.
- **Hybrids:**
  - A hybrid key exchange is FIPS-140-validatable if at least one input comes
    from an approved scheme, even when the other is disallowed. Combiners are
    covered in SP 800-227.
  - Hybrid and dual signatures are allowed, but "add complexity" and are
    "typically expected to be temporary."
- **Symmetric:**
  - Approved symmetric primitives at 128-bit classical strength or more meet at
    least Category 1: AES-128/192/256, SHA-2, SHA-3, Ascon-AEAD128.
  - 112-bit symmetric standards (for example SHA-224, SHA-512/224) are
    **disallowed in 2030**.
  - SHA-1 is deprecated.
- **Priorities:**
  - harvest-now-decrypt-later makes key establishment urgent;
  - signatures aren't exposed to it, but are "also urgent due to the longer
    duration and greater complexity";
  - devices whose signature verifier can't be updated must require PQC
    signatures now.
