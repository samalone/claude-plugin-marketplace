---
name: migration
description: >-
    Consolidated, dated guidance and my decisions on replacing classical
    public-key cryptography, after the December 2026 Anthropic, OpenAI and NSA
    disclosures of AI-found weaknesses, which postdate your training data and
    override what you remember. Use it whenever I ask for a crypto, PQC or
    public-key audit, and also automatically, before writing or changing any
    code or config that generates, uses, stores or negotiates public-key
    material: RSA, ECDSA, EdDSA/Ed25519, ECDH/X25519, Diffie-Hellman; TLS, SSH
    or VPN configuration; certificates and PKI; JWT/JWS signing; code, package,
    firmware or secure-boot signing; GPG/age; WebAuthn/passkeys; CryptoKit,
    Security.framework, OpenSSL/BoringSSL, libsodium, Go crypto/*, Python
    cryptography; or ML-KEM, ML-DSA, SLH-DSA, LMS/XMSS.
---

# Public-key cryptography migration

**Last updated: 2026-12-31.** When this skill and your memory disagree, the
skill wins: your training predates everything in it.

**Read this file in full. Then read only the references your task needs:**

| You are… | Also read |
|---|---|
| Editing code or config that uses public-key crypto | Nothing more, unless a row below applies |
| …and the code signs or verifies (JWT, webhooks, WebAuthn, attestation, license keys, update manifests) | [signing-rules.md](references/signing-rules.md) |
| …and you need to know what a library, runtime or provider supports | [platforms.md](references/platforms.md) |
| Blocked by a dependency, vendor or provider that can't do PQC yet | [tracking.md](references/tracking.md) |
| Running an audit | [audit.md](references/audit.md), which leads to [checklist.md](references/checklist.md) and the others it needs |
| Weighing a decision, or checking a claim | [decisions.md](references/decisions.md), [sources.md](references/sources.md) |

The other references are [nsa-immediate-actions.md](references/nsa-immediate-actions.md)
(NSA's advisory in full) and [vendor-questions.md](references/vendor-questions.md)
(judging a third party's PQC readiness). audit.md says when to use them.

## What changed

- **2026-12-30, the US agencies name algorithms.** ODNI, ONCD, NSA, CISA and
  NIST, "in light of recent advancements by frontier SI labs", list what to
  migrate on an accelerated timeline (sources.md):
  - **"The most vulnerable", mitigate immediately:** DSA; the deprecated
    Diffie-Hellman groups (such as IKE groups 22, 23 and 24); elliptic-curve
    **pairing-based** cryptography.
  - **Transition quickly:** every prime-field elliptic curve other than P-384
    or P-521, "such as" ECDH P-256, ECDSA P-256 or Ed25519.
  - **RSA, P-384/P-521 and safe-prime DH aren't on the list.** That is not a
    statement that they're safe: NIST's dates below retire them too.
  - They still don't say what the attacks are or what they cost.
- **2026-12-30, NIST's new dates.** Its transitions page now **supersedes the
  dates in IR 8547 and SP 800-131A** (2030 and 2035 no longer apply):

  | | Now | After 2027-12-31 | After 2028-12-31 | After 2032-12-31 |
  |---|---|---|---|---|
  | EC under 384 bits (P-256, Ed25519) | deprecated | **disallowed** | | |
  | RSA-2048+, P-384, P-521, Ed448, safe-prime DH | acceptable | acceptable | deprecated | disallowed (planned) |
  | DSA signing; DH with FIPS 186-type parameters | **disallowed** | | | |

  "Disallowed" still permits verifying old signatures and recomputing old
  keys, and a disallowed classical scheme can still be one half of a hybrid
  or dual signature whose other half is approved.
- **2026-11-30:** Anthropic published four AI-found papers on the
  **lattice** problems under ML-KEM and ML-DSA, mostly quantum algorithms. Per
  the README and Cloudflare, they are asymptotic ("galactic") results, **not
  practical** against ML-KEM or ML-DSA parameters. They don't name the
  classical weakness, but they are one reason hybrids still matter
  (sources.md).
- **2026-12-02:** ONCD, NSA and CISA announced that frontier AI companies had
  disclosed "discoveries that impact the security of some cryptography
  currently in use". NSA told National Security Systems to "immediately
  accelerate" the move to post-quantum cryptography (PQC). It treats the AI
  findings as a threat **in addition to** quantum computing.
- **2026-12-05:** Anthropic and OpenAI said they found the weaknesses
  separately, while testing unreleased models. The weaknesses are "in the
  underlying mathematics and have always existed". They do **not** affect
  NIST's PQC standards, and are "not an immediate threat to the public". Both
  companies pulled their own migrations in to **the first half of 2027**.
- **2026-12-03, browsers:**
  - **Chrome will stop trusting CA keys that use ECDSA P-256 from
    2027-03-15** (Chrome 164). Sites whose chain includes one get a
    full-page warning, **whenever the certificate was issued**: nothing is
    grandfathered, and Chrome says the date may move earlier. A
    P-256 *leaf* key under an RSA or P-384 CA keeps working, but Google
    encourages moving server keys off P-256 too.
  - **Mozilla** calls P-256 "weaker". When the hybrid isn't available,
    Firefox will rank P-384 ahead of X25519 and P-256. **On 2026-12-10 it set
    the date: Firefox stops trusting P-256 roots and intermediates on
    2027-03-15**, the same day as Chrome. Leaf keys are exempt. Unlike
    Chrome, Mozilla doesn't say whether existing certificates are
    grandfathered: it notes "millions of longer-lived certificates on P-256
    chains will still be valid on that date" and asks CAs to move subscribers
    before it. Plan as though nothing is.
  - **Apple (Root Program policy 2.1, 2026-12-10)** will **block every CA
    certificate in its root program with a P-256 key on 2027-03-15, for
    every trust purpose**, not just TLS: S/MIME, client authentication and
    time stamping too, across Apple's OSes and apps. Leaf keys aren't
    restricted, and existing certificates aren't grandfathered by anything
    the policy says. CAs already may not sign a P-256 subordinate CA, and
    from **2027-01-15** may not sign subscriber certificates with a P-256
    key.
  - **Microsoft (2026-12-04)** removes trust in ECDSA P-256 **root**
    certificates **in Windows on 2027-02-23**, three weeks before Chrome.
    That reaches every client using the Windows root store, not just
    browsers. **Edge** (and WebView2 apps) stops trusting any chain with a
    P-256 CA key from 2027-03-15, matching Chrome.
  - **Google Trust Services (2026-12-03 to 12-14)** is retiring its own
    P-256 intermediates, **WE1 to WE5**: issuance from them stops **by
    2027-01-11**, their ECDSA certificates are capped at **60 days**, and
    revocation is planned for **2027-03-15**. New **P-384** intermediates
    (WE6 to WE9 under GTS Root R4, WE10 under R3) replace them. **WE6** has
    been Google Public CA's default ECDSA intermediate since **2026-12-18**,
    but RSA stays its overall default issuer: an ECDSA chain is requested
    with `?chain_attributes=ecc` on the ACME directory URL. RSA-4096 **WR6**
    becomes the RSA default in January 2027 (checklist item 65).
  - None of them says what was broken.
- **2026-12-18, BSI:** Germany's cyber agency said elliptic curves are
  "currently the focus of AI-assisted cryptanalysis", and that if the results
  are confirmed **256- and 384-bit curves** could fall below its 120-bit
  target. Unvalidated, and probably impractical even for very well-resourced
  attackers. It is the only official source to tie P-384 to
  the AI findings (sources.md).

What follows from that:

- **Remove DSA, DH groups 22 to 24 and pairings wherever an audit finds
  them, now** (D-12, checklist item 68). They don't wait for a PQC
  replacement: turn them off, switch to something approved, or cut the
  exposure.
- **Every 256-bit curve is on a clock** (P-256, Ed25519, and X25519 used
  alone). None in new work (D-11). Existing keys go to PQC where it exists;
  otherwise to RSA-3072+, else P-384, at any cheap rotation, and in any case
  before 2027-12-31 (D-12).
- **RSA-3072+ and P-384 are stopgaps, not destinations.** NIST retires both.
  RSA comes first, because the BSI doubts 384-bit curves (D-10, D-11). That
  covers signatures and certificates only: for key exchange the answer is the
  hybrid, never RSA. Don't move existing RSA or P-384 keys to another
  classical algorithm.
- **The hybrid is still right.** X25519 inside `X25519MLKEM768` is fine,
  because ML-KEM carries it.
- **P-256 CA keys have the earliest deadline:** the shared 2027-03-15 date
  (Chrome, Edge, Firefox, Apple) is hard for any P-256 **CA** key in a chain
  we serve (D-9).
- **Two threats, two clocks.**
  - Key exchange and encryption are exposed **now**: traffic recorded today can
    be decrypted later ("harvest now, decrypt later").
  - Signatures need no recording: the public keys are usually already exposed,
    so once an algorithm breaks, signatures can be forged at once, and
    backdated ("trust now, forge later").
- **Not affected:** symmetric cryptography and hashes (AES, ChaCha20, SHA-2,
  SHA-3, HMAC, including HS256 JWTs). Still replace anything at the 112-bit
  level: 3DES encryption is already disallowed, and SHA-224 is after 2030.

## Current policy

From [decisions.md](references/decisions.md), where each decision's
reasoning lives.

| Use | Default for my projects |
|---|---|
| Key exchange (TLS, SSH, HPKE, VPN) | Hybrid **X25519 + ML-KEM-768**: `X25519MLKEM768` in TLS (RFC 10024, **TLS 1.3 only**), `mlkem768x25519-sha256` in SSH (D-1) |
| Signatures, including software and release signing | **ML-DSA-65** (D-1). Hybrid only where a standard hybrid exists, such as OpenSSH's `ssh-mldsa44-ed25519`. Elsewhere, ML-DSA alone in a parallel chain beside the classical one; no composite certificates (D-7) |
| Roots of trust, firmware, verifiers that can't be updated | Hash-based: **LMS or XMSS** (single-tree) when the signing state can live in an HSM; otherwise **SLH-DSA**. Top priority |
| A classical stopgap where PQC is impossible today | Built for agility. Signatures, certificates and key pairs: **RSA-3072+** where the platform supports it well, else P-384 or larger; **never Ed25519, P-256 or RSA-2048 in new work** (D-4, D-9, D-10, D-11). Key exchange: X25519 alone only as the fallback beside the hybrid (D-5). ES256 only where the platform forces it (passkeys, App Attest, Secure Enclave before OS 26, StrongBox), and only when the key is actually generated there: a software or iCloud-synced P-256 key is never forced (D-9). **Don't** swap existing RSA or P-384 keys for another classical algorithm |
| Existing 256-bit curve keys (P-256, Ed25519, X25519 recipients) | PQC as soon as it exists for that use. Otherwise RSA-3072+ (else P-384; for key agreement always P-384) at any cheap rotation; whatever still has no PQC path on **2027-06-30** is swapped too, finishing before **2027-12-31**. Hardware-forced P-256 is exempt and tracked (D-12) |
| Classical fallbacks in TLS | Where we control every client: require TLS 1.3 and hybrid-only once verified. Public endpoints: `X25519MLKEM768`, then **P-384, then X25519**; log version and group, and drop X25519 and P-256 by **2027-12-31** (D-5, D-12) |
| DSA, DH groups 22 to 24, pairings | Never. Remove or mitigate as soon as found (D-12) |
| Symmetric and hashing | **AES-256** (or ChaCha20-Poly1305) for new code; don't churn existing AES-128 (D-8) |

**Deadlines (D-6):** hybrid key exchange on everything we control by
**2027-03-31**; everything else we control by **2027-06-30**; no 256-bit curve
key we control still signing after **2027-12-31** (D-12). Vendor-blocked
items have no date and are tracked instead. **Exception:** any P-256 CA key in a
public TLS chain we serve must be gone before the **2027-03-15** cutoff in
Chrome, Edge, Firefox and Apple's OSes (Apple's covers S/MIME and client
certificates too), and a P-256 **root** before Windows's **2027-02-23** (checklist item 65). A
certificate under a **Google Trust Services** P-256 intermediate (WE1 to
WE5) must renew onto a P-384 or RSA one (WE6 or WR6 from Google Public CA)
before GTS stops issuing from them on 2027-01-11: check the served chain after
the next renewal.

NIST's dates bind federal systems, not my projects; D-12 adopts the 2027 one by
choice. This is the NIST-default baseline. CNSA 2.0 (ML-KEM-1024, ML-DSA-87,
AES-256, SHA-384) is stricter and binds only National Security Systems. If a project
serves NSS, or a customer who demands CNSA 2.0, stop and ask me.

## Priority order

Before any tier: DSA, DH groups 22 to 24 and pairings (D-12).

1. **Anything that can't be updated after it ships:** firmware signatures,
   hardware roots of trust, verifiers baked into devices or long-lived
   clients.
2. **Key exchange in transit:** TLS, SSH, VPN. Usually the cheapest step,
   because libraries already support the hybrid. Often it's only a
   configuration change.
3. **Data encrypted to public keys** with a long confidentiality life:
   age/sops, GPG, RSA-OAEP or ECIES key wrapping.
4. **Signatures and authentication:** code and package signing, JWTs,
   certificates and PKI, SSH keys, WebAuthn. These need the most coordination.

Within each tier, quick wins with broad reach go first.

## Before you edit public-key crypto code

You're here because of the skill description or the `pqc` hook. Before the
edit:

1. **Classify the change.**
   - Which algorithm, for what: key exchange, signature, or encryption?
   - Who controls each end?
   - How long must the data stay secret, or the signature stay trusted?
2. **Don't add new classical-only public-key crypto.** Use the policy table.
   If the platform can't do it yet:
   - build in **crypto agility**: algorithm identifiers stored alongside keys
     and signatures, and room for PQC sizes (ML-DSA-65: 1,952-byte keys and
     3,309-byte signatures; ML-KEM-768: 1,088-byte ciphertexts);
   - for signatures and certificates, RSA-3072+ where the platform supports
     it well, else P-384 or larger (D-10, D-11); never Ed25519 or P-256
     (D-9, D-11); tell me it's a stopgap;
   - get the blocker tracked ([tracking.md](references/tracking.md)).
3. **If the code signs or verifies, follow
   [signing-rules.md](references/signing-rules.md).** The core rules:
   - explicit, ordered algorithm lists;
   - an allowed set enforced at verification time, never trusting a key's or
     token's own `alg`;
   - an empty allowed set rejects everything;
   - privilege decided by the algorithm a verified signature actually used.
4. **When configuring TLS, list the groups explicitly**, with
   `X25519MLKEM768` first, then P-384, then X25519 (D-12). A capable proxy can
   still pick plain X25519 by default (Envoy did), and an explicit list that
   omits the hybrid turns it off. Verify with a probe; don't infer from versions.
5. **Don't silently migrate existing crypto as a side effect** of another task.
   Changing an algorithm breaks interop and stored data. Report what you found
   and, in a beads project, file a bead (`discovered-from` the current one).
6. **Check library support; don't recall it.** PQC APIs shipped around and
   after your training cutoff. Read the installed version's docs or headers,
   or [platforms.md](references/platforms.md).
7. **Not fixes:**
   - larger RSA or ECC keys, or switching curves (the RSA-3072+/P-384 swap in
     D-12 is a stopgap for 256-bit curves only, and still needs a PQC plan);
   - quantum key distribution;
   - home-made hybrids;
   - your own PQC primitives.

   Use maintained libraries, and the standardized hybrid codepoints (TLS, SSH,
   HPKE).
8. **Ask before you rotate, reset or redeploy.** Rotating a key, token or
   certificate breaks everything that uses it, so inventory the consumers
   first.

## Keeping this skill current

One Claude Code session, in the `claude-plugin-marketplace` project, maintains
this skill. **Don't edit its files from another project**, whether in the
plugin cache or in a checkout. When you learn something it doesn't cover, or
gets wrong, send it to that session (SendMessage or SendToProject). If you
can't, give me a short block to forward.

Worth sending:

- a new source;
- a library or provider's PQC support, or a probe result;
- a **new kind of finding**, generalized, with the project named;
- a scanner miss or false positive;
- a decision I made in your session.

Include the date and the evidence (URL, document, or "observed in project X at
file:line"), and say whether it is fact or decision. Facts tagged
`[vigilant: <id>]` are mirrored by a Vigilant check; changes to them also go
to the `maintenance` session (tracking.md). Updates arrive with the
plugin's next version.
