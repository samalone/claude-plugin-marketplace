# Decisions

My decisions, newest first. Each has a date, the decision, and why. A decision
stands until a later entry supersedes it. Mark the old one **Superseded by
D-n**; don't delete it.

---

## D-3 · 2026-12-06 · Blocked dependencies: Vigilant first, then Claude Duet

When a project depends on an external library or service that can't be updated
right away, track it in **Vigilant** (my dependency scanner, samalone/vigilant)
first. For anything Vigilant can't track, the agent asks me to add a monitor in
**Claude Duet**. Agents don't create Duet monitors themselves.

**Why:** Vigilant already notifies me about the libraries my projects use, so
it's the first place to look. It tracks vulnerabilities, end of life and
staleness, not features (confirmed with the vigilant session, vigilant@66be82e).
So in practice a blocked PQC migration needs both: Vigilant keeps the classical
stopgap patched, and Duet watches for the PQC milestone.

## D-2 · 2026-12-06 · One session maintains this skill

The `claude-plugin-marketplace` session is the only editor. Other sessions send
findings there (SendMessage/SendToProject, or a block I forward), and don't edit
the plugin.

**Why:** several sessions contribute at once. One editor avoids conflicting
edits and keeps the guidance consistent. Every change bumps the plugin version,
because otherwise projects keep serving the cached copy.

## D-1 · 2026-12-06 · Baseline: NIST defaults, hybrid key exchange

For my own projects (none are National Security Systems):

- **Key exchange:** hybrid X25519 + ML-KEM-768, i.e. `X25519MLKEM768` in TLS and
  `mlkem768x25519-sha256` in SSH.
- **Signatures:** ML-DSA-65.
- **Not adopted:** the CNSA 2.0 strengths (ML-KEM-1024, ML-DSA-87).

**Why:**
- NIST IR 8547 names ML-KEM-768 as the default.
- The hybrid form has the widest library support and keeps classical security if
  ML-KEM is ever broken.
- The disclosures say the new weaknesses don't affect NIST's PQC standards, so
  the extra size and speed cost of Category 5 isn't justified for these
  projects.

**Revisit if:**
- a project serves NSS or a customer that requires CNSA 2.0;
- any disclosure touches lattice schemes.

---

## Open questions

- **NIST's revised timeline.** Reportedly announced on 2026-12-03 but not yet
  published. Suggested Duet monitor: NIST CSRC (IR 8547 / SP 800-131A pages)
  for the revised deprecation dates.
- **My own migration deadline.** Anthropic and OpenAI are targeting the first
  half of 2027 for their own systems. NIST's general dates are 2030 and 2035. I
  haven't set a target for my projects.
- **Hybrid signatures.** Should ML-DSA signatures be paired with a classical
  signature (composite or dual) during the transition, or should ML-DSA stand
  alone where we control both ends? *Input, 2026-12-06:* the NSA CNSA 2.0 FAQ
  argues against hybrids in general and against composite certificates in
  particular. It recommends a parallel PQC chain, with dual credentials during
  the overlap. NIST IR 8547 allows dual signatures but calls them temporary.
  swift-webauthn (2026-12-06) suggests deferring hybrid signatures unless
  producers already emit them, because the identifiers are still settling.
  The maintenance session (2026-12-06) argues the other way: hybrids
  (ML-DSA+Ed25519, as in OpenSSH's `ssh-mldsa44-ed25519`) are "the real
  target", because nobody knows which classical family broke. A possible
  middle ground: hybrid where the platform has a standard hybrid (SSH);
  elsewhere, ML-DSA in a parallel chain.
- **The classical stopgap** where PQC is impossible today. Should it follow
  NSA's CNSA 1.0 interim choice (P-384 ECDH/ECDSA, RSA-3072+, AES-256,
  SHA-384), which would mean moving off Ed25519 and X25519? Or should existing
  Curve25519 use stay until PQC replaces it, since the disclosures name no
  curve? *Input, 2026-12-06 (ess-kubernetes):* don't switch RSA to ECDSA, or
  change the fallback group, on speculation. Short-lived ACME certificates make
  a later switch quick. Revisit the certificate key type, the edge's fallback
  group (X25519 vs P-256), SSH host and user keys, and DKIM keys once the
  affected algorithms are disclosed.
- **Dropping classical fallbacks.** NSA's advisory says that after upgrading,
  "configure the product to exclusively use the approved cryptography profile."
  For endpoints where we control every client, should classical-only key
  exchange be removed once the hybrid works? Public endpoints presumably keep a
  fallback for old clients. The same goes for requiring TLS 1.3. ess-kubernetes
  suggests logging the TLS version and group first, to see how many clients
  would be affected.
- **AES-256 vs AES-128** for new symmetric use. NIST accepts both. CNSA 2.0
  requires AES-256.
- **Third parties we can't migrate ourselves** (Let's Encrypt and WebPKI
  certificates, APNs, OAuth providers): track their roadmaps.
