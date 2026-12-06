# Decisions

My decisions, newest first. Each has a date, the decision, and why. A decision
stands until a later entry supersedes it. Mark the old one **Superseded by
D-n**; don't delete it.

---

## D-8 · 2026-12-06 · AES-256 for new symmetric encryption

New code uses AES-256 (or ChaCha20-Poly1305). Existing AES-128 is **not**
churned for this.

**Why:** the cost is negligible, and it matches CNSA 2.0. NIST accepts
AES-128, so replacing it buys nothing urgent.

## D-7 · 2026-12-06 · Hybrid signatures only where a standard hybrid exists

- Use a hybrid signature where the platform has a **standardized** one. For
  example, OpenSSH's `ssh-mldsa44-ed25519` (OpenSSH 10.6+).
- Everywhere else, sign with **ML-DSA alone, in a parallel chain** beside the
  classical one, as NSA advises for PKI: new credentials from the new chain,
  dual credentials during the overlap.
- No home-made composites, and no composite certificates.

**Why:** the sources split. The maintenance session wanted hybrids
everywhere, as a hedge; NSA and swift-webauthn advised against them, citing
complexity and identifiers that are still settling. Standard hybrids get the
hedge without inventing formats.

## D-6 · 2026-12-06 · Staged deadlines for my projects

| By | What |
|---|---|
| **2027-03-31** | Hybrid key exchange (`X25519MLKEM768`, `mlkem768x25519-sha256`) on everything we control: public and internal TLS endpoints, our outbound clients, SSH. |
| **2027-06-30** | Everything else we control: data encrypted to public keys, signing and verification code, certificates and keys we issue, credential-exposure fixes. |
| *no date* | Items blocked on a vendor, provider or platform. These are tracked in Vigilant and Duet instead (D-3). |

**Why:** key exchange is the harvest-now exposure, and is mostly
configuration, so it goes first. June 2027 matches Anthropic's and OpenAI's own
target. NIST's 2030/2035 dates are too late given the disclosures.

**Revisit if:** NIST publishes its reported faster timeline, or the weak family
is named.

## D-5 · 2026-12-06 · Drop classical fallbacks only where we control every client

- **Endpoints where we control every client** (internal services, APIs only our
  own apps call): once the hybrid is verified on the wire, require TLS 1.3 and
  offer only hybrid groups.
- **Public endpoints:** keep a classical fallback (X25519) after the hybrid. Log
  the TLS version and negotiated group first, then decide per endpoint whether
  to require TLS 1.3, from the data.

**Why:** NSA advises "exclusively" the approved profile, but public sites have
old clients we can't upgrade. The logging step comes from ess-kubernetes.

## D-4 · 2026-12-06 · Classical stopgap: the platform default, built for agility

When new code has to use classical public-key crypto because no PQC option
exists yet (JWT libraries without ML-DSA, passkeys, public TLS certificates):

- use the platform's mainstream choice: Ed25519/X25519, ES256, or the CA's
  default key type;
- carry algorithm identifiers, and leave room for PQC sizes, so it can be
  swapped later;
- **don't** migrate existing classical crypto to a different classical
  algorithm on speculation: no RSA→ECDSA, no X25519→P-384.

**Not adopted:** NSA's CNSA 1.0 interim profile (P-384, RSA-3072+).

**Why:** the weak family is unknown. P-384 hedges nothing over Ed25519 if
elliptic curves are the problem, and RSA is a guess the other way. Agility is
what makes the eventual move cheap.

**Revisit when the weak family is named:** certificate key types, the edge's
fallback group (X25519 vs P-256), SSH host and user keys, and DKIM keys
(ess-kubernetes's list).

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
  for the revised deprecation dates. When it lands, revisit D-6.
- **When the weak family is named:** revisit D-1, D-4 and D-7, and re-triage
  audits by their RSA/EC tags.
- **Third parties we can't migrate ourselves** (Let's Encrypt and WebPKI
  certificates, APNs, OAuth providers, cluster providers): track their roadmaps
  (D-3).
