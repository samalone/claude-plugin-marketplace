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

**Last updated: 2026-12-06.** Each claim below has a date and a source. When
this file and your memory disagree, this file wins. Your training predates
everything in it.

## What changed

- **2026-12-02:** ONCD, NSA and CISA announced that frontier AI companies had
  disclosed "discoveries that impact the security of some cryptography
  currently in use". NSA told National Security Systems to "immediately
  accelerate" the move to post-quantum cryptography (PQC). It treats the AI
  findings as a threat **in addition to** quantum computing, not a version of it.
- **2026-12-05:** Anthropic and OpenAI confirmed that they found the weaknesses
  separately, while testing unreleased models. The weaknesses are "in the
  underlying mathematics and have always existed". They do **not** affect NIST's
  PQC standards and are "not an immediate threat to the public". Both companies
  pulled their own migration in from "several years out" to **the first half of
  2027**, with critical systems finishing earlier.
- **No public source names the affected algorithms.** The methods are being
  withheld. Treat **all** classical public-key cryptography as suspect: RSA,
  finite-field DH, and every elliptic-curve scheme (ECDSA, EdDSA, ECDH, X25519).
  Don't reason about which curve might be safe.
- **Not affected:** symmetric cryptography and hashes, meaning AES, ChaCha20,
  SHA-2, SHA-3 and HMAC. Nothing in the disclosures touches them, and NIST IR
  8547 (October 2026) keeps them. Replace anything at the 112-bit level
  (3DES, SHA-224) anyway, because NIST disallows those in 2030.

The full source summaries, with quotes and NIST's tables, are in
[references/sources.md](references/sources.md). My decisions and open questions
are in [references/decisions.md](references/decisions.md). Library and protocol
support notes are in [references/platforms.md](references/platforms.md).

## Current policy (summary of decisions.md)

| Use | Default for my projects |
|---|---|
| Key exchange (TLS, SSH, HPKE, VPN) | Hybrid **X25519 + ML-KEM-768** (`X25519MLKEM768` in TLS, `mlkem768x25519-sha256` in SSH) |
| Signatures | **ML-DSA-65**. Whether to also sign classically (hybrid/dual) is still open: see decisions.md |
| Long-lived roots of trust, firmware, verifiers that can't be updated | Hash-based: **SLH-DSA**, or LMS/XMSS where state can be managed safely. Treat as top priority |
| Symmetric / hashing | Unchanged. AES-256 vs AES-128 is still open; don't churn existing AES-128 for it |

This is the NIST-default baseline (NIST IR 8547 names ML-KEM-768 the default).
It is weaker than CNSA 2.0 (ML-KEM-1024, ML-DSA-87, AES-256, SHA-384), which
binds only National Security Systems. If a project serves NSS or a customer who
demands CNSA 2.0, stop and ask me.

## Priority order

Taken from NSA (2026-12-02) and NIST IR 8547 §3:

1. **Anything that can't be updated after it ships:** firmware signatures,
   hardware roots of trust, signature verifiers baked into devices or
   long-lived clients.
2. **Key exchange for data in transit:** TLS, SSH, VPN. Adversaries are already
   recording traffic to decrypt later ("harvest now, decrypt later"). This is
   usually the cheapest step, because the libraries already support hybrids.
3. **Encryption at rest under public keys with a long confidentiality life:**
   age/GPG recipients, RSA-OAEP or ECIES key wrapping, sealed backups.
4. **Signatures and authentication:** code and package signing, JWT/JWS,
   certificates and internal PKI, SSH user and host keys, WebAuthn. These aren't
   exposed to harvest-now-decrypt-later, but they need the most coordination.

## When you are about to edit public-key crypto code

You're here because of the skill description or the `pqc` PreToolUse hook. Before
you make the edit:

1. **Classify the change.** Which algorithm? What is it for: key exchange,
   signature, or encryption? Who controls each end? How long must the protected
   data stay secret, or the signature stay trusted?
2. **Don't add new classical-only public-key cryptography.** New code uses the
   policy table above. If the platform can't do it yet, build in **crypto
   agility** (NSA's term) instead:
   - algorithm identifiers carried alongside keys and signatures;
   - no hard-coded key or signature sizes (ML-DSA-65 signatures are 3,309 bytes,
     ML-KEM-768 ciphertexts 1,088 bytes);
   - storage columns, headers and buffers with room for them.

   Tell me that the classical algorithm is a stopgap.
3. **Don't silently migrate existing crypto as a side effect** of an unrelated
   task. Changing an algorithm breaks interop and stored data. Say what you
   found and, in a beads project, file a bead for it (`discovered-from` the
   current one). Migrate in place only if that is the task.
4. **Check library support; don't recall it.** PQC APIs shipped around and after
   your training cutoff. Read the installed version's docs or headers, or check
   [references/platforms.md](references/platforms.md), before writing calls.
5. **Never write your own PQC primitives.** Use the platform or a maintained
   library. Hybrids use the standardized combiners (TLS/SSH codepoints, HPKE),
   not an ad-hoc concatenation.

## When I ask for an audit

The goal is an inventory and a triage, not a fix. NSA's steps are: inventory,
assess risk, triage and implement.

1. **Inventory.** Run the scanner over the project:

   ```bash
   "${CLAUDE_PLUGIN_ROOT}/scripts/pqc-scan.sh" [dir]
   ```

   It prints `file:line:text` for every line that matches the plugin's pattern
   list. It over-matches on purpose, so read the hits rather than counting them.
   Then look at what grep can't see:
   - **dependencies:** lockfiles pulling in OpenSSL, BoringSSL,
     `golang.org/x/crypto`, `cryptography`, `jsonwebtoken`, `node-forge`, etc.,
     and their versions;
   - **deployment:** ingress and nginx TLS settings, cert-manager `Certificate`
     and `Issuer` key algorithms, Kubernetes TLS secrets, sshd/ssh config,
     WireGuard or VPN peers;
   - **CI and release:** code signing, notarization, package signing, container
     image signing (cosign/sigstore), GPG-signed tags;
   - **external services** whose crypto you don't control (Let's Encrypt, APNs,
     OAuth providers, payment processors).
2. **Assess** each finding, and record:
   - component and location;
   - algorithm;
   - purpose (key exchange, signature, or encryption);
   - lifetime of the data or trust;
   - whether we control both ends;
   - whether it can be updated after shipping;
   - the PQC path;
   - what blocks it (often a dependency or a third party).
3. **Triage** by the priority order above. Items with a ready path (for example
   "enable `X25519MLKEM768` in the ingress") go first, even when they're lower
   priority, because they're cheap.
4. **Report** as a table grouped by priority, then a short list of what is
   blocked and on whom. In a beads project, offer to file one bead per finding
   group. Don't file them without asking.
5. **Send what's new to the maintainer session** (see below): anything the
   references don't cover yet, such as a library's PQC support, a third party's
   roadmap, or a pattern the scanner missed.

## Keeping this skill current

This skill is maintained by **one** Claude Code session, in the
`claude-plugin-marketplace` project. **Don't edit this skill's files from
another project,** whether in the plugin cache or in a checkout. Instead, when
you learn something the skill doesn't cover or gets wrong:

- **New facts:** a source, a library version with PQC support, a vendor's
  timeline, a pattern the scanner misses or a false positive it hits.
- **Decisions I make in your session.**

Send it to that session with SendMessage/SendToProject if one is available.
Otherwise give me a short block I can forward. Include the date, the source
(URL, doc, or "observed in project X at file:line"), and whether it is fact or
decision. Updates arrive with the plugin's next version.
