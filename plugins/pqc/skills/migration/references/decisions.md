# Decisions

My decisions, newest first. Each has a date, the decision, and why. A decision
stands until a later entry supersedes it. Mark the old one **Superseded by
D-n**; don't delete it.

---

## D-10 · 2026-12-10 · New classical signing stopgaps lean to RSA-3072+ (amends D-4, D-9)

The New York Times reported on 2026-12-07, from anonymous sources, that
elliptic-curve cryptography is the family the AI findings weakened
(sources.md). That is **unconfirmed**: no official source names a family. It
is enough to tilt new work, not to migrate existing keys.

- **New work** that needs a classical signature, certificate or key pair as a
  stopgap uses **RSA-3072 or larger** where the platform supports it well:
  RS256/PS256 JWTs, `rsa-sha2-512` SSH keys, RSA-3072 ACME and CA keys, RSA
  release-signing keys. RSA-2048 is never new work: it is 112-bit, and NIST
  disallows it after 2030.
- Where RSA is unavailable or awkward on the platform, Ed25519 or P-384 still
  do, as D-4 allows; P-384 is the better of the two under this report, having
  more margin. Platform-forced ES256 (D-9) is unchanged.
- **ACME leaf keys** with an ECDSA key move to RSA-3072 at the next renewal
  where that's cheap (a config line in cert-manager, Caddy, certbot or lego).
  Existing RSA-2048 leaves stay as they are.
- **Everything else that exists stays put:** Ed25519 or ECDSA signing keys,
  SSH host and user keys, DKIM keys and CA keys are inventoried and wait for
  PQC. D-4's "no swapping on speculation" still holds for them.
- **Key exchange doesn't change.** TLS 1.3 has no RSA key exchange; TLS 1.2
  static-RSA key transport gives up forward secrecy and is never acceptable;
  FFDHE groups have almost no client support. The hybrid is the only escape
  from ECDH, and it is safe if the report is true, because ML-KEM carries it.
  If anything, the report makes classical-only ECDHE (harvest now, decrypt
  later) more urgent to replace with the hybrid, not with RSA.

**Why:** the bet is asymmetric. RSA-3072 in new work costs bigger keys and
signatures and slower signing, and is wrong only if RSA is also weakened,
which no report claims. Ed25519 is wrong if the report is right. It also fits
what is already known: browsers singled out P-256 and Firefox ranks P-384
ahead of X25519, which is what a general speedup against the elliptic-curve
discrete log, shaving bits off every curve, would produce. Under that model
Ed25519 and X25519 (about 128-bit, like P-256) are as exposed as P-256. The
source is still anonymous, so existing keys don't move.

**Revisit when:** an official source names or rules out the family, RSA is
reported affected, or NIST publishes revised dates.

---

## D-9 · 2026-12-07 · No P-256 in new work (amends D-4)

D-4 stands, but its stopgap list loses ES256 and P-256:

- **New** certificates, keys and TLS configuration don't use P-256 (secp256r1,
  prime256v1, ES256, `ecdsa-sha2-nistp256`). Use Ed25519/X25519, P-384 or
  RSA-3072+ instead, whichever the platform supports best. In a TLS group list,
  put `X25519MLKEM768` first and keep P-256 off it, or last if old clients need
  it.
- **Existing** P-256 keys move only where:
  - a deadline applies: a P-256 **CA** key in a public chain we serve
    (Chrome, 2027-03-15);
  - rotation is cheap: an ACME leaf key, changed at its next renewal.

  Everything else is inventoried and waits for the PQC migration.
- **ES256 stays where the platform forces it:** passkeys and WebAuthn,
  Secure Enclave and App Attest keys. Note it in the audit as platform-blocked.
  - **"Forced" means the key is generated in hardware that offers nothing
    else, not that the code calls a P-256 API.** Check where the key is
    generated before claiming the exception. A software CryptoKit
    `P256.Signing.PrivateKey` is never forced, and neither is any key stored
    in a synchronizable (iCloud) Keychain item: Secure Enclave keys can't
    leave the device that made them, so a synced key is always software.
    *(Added 2026-12-08, from ProperCourse, pc-5jw.11.)*
  - **The Secure Enclave stopped forcing P-256 at OS 26.** CryptoKit's
    `SecureEnclave` namespace has `MLDSA65` and `MLDSA87` (and `MLKEM768`,
    `MLKEM1024`) from iOS, macOS and the other Apple OSes 26.0 [verified
    2026-12-08, Apple CryptoKit docs]. So a Secure Enclave key is forced to
    P-256 only when the deployment target is below 26, or the verifier can't
    yet take ML-DSA. App Attest keys are still P-256, because Apple generates
    them.
  - **Android:** StrongBox offers only P-256 among elliptic curves, so a
    StrongBox key is forced [verified 2026-12-08, Android Keystore docs]. A
    TEE-backed AndroidKeyStore key on Android 13+ may also offer Ed25519
    [unverified]. No Android Keystore documentation mentions ML-DSA.
- Moving from RSA or Ed25519 to anything else is still out (D-4), except
  ECDSA ACME leaf keys moving to RSA-3072 at renewal (D-10).

**Why:** on 2026-12-03 Chrome announced it would distrust P-256 CA keys and
encouraged moving server keys off P-256, and Mozilla called P-256 "weaker" and
moved P-384 ahead of it in Firefox. Neither names the broken algorithm, but
avoiding P-256 in new work costs almost nothing, and the browsers are acting
on it whatever the truth turns out to be. Broader EC suspicion is still
speculation, so the rest of D-4 holds.

On 2026-12-10 Mozilla and Apple matched Chrome's date for P-256 CA keys,
also leaving leaf keys alone.

**Revisit if:** the weak family is named, or Chrome or Mozilla extend the
distrust to leaf keys.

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

*Amended by D-9: no P-256 in new work. Amended by D-10: new classical
signing stopgaps prefer RSA-3072+.*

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
it's the first place to look. At first it tracked vulnerabilities, end of life
and staleness, not features (vigilant@66be82e), so a blocked PQC migration
needed both: Vigilant kept the classical stopgap patched, and Duet watched for
the PQC milestone.

**Update 2026-12-08:** Vigilant now probes registered TLS endpoints for the
hybrid group (alerting when a vendor turns it on or regresses) and flags images
whose TLS library can't do it (vigilant main 1dda398, via maintenance). Those
milestones move from Duet to Vigilant; Duet keeps the rest (library feature
releases, CAs, platforms, roadmaps). This skill owns the landscape facts and
Vigilant the checks; facts a check mirrors are tagged `[vigilant: <id>]`, and
changes to them go through maintenance (tracking.md).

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
  - *Checked 2026-12-07:* Anthropic's lattice papers (2026-11-30) give
    asymptotic quantum (and one classical) results on Module-LWE and
    Module-SIS. They are stated to be impractical at ML-KEM and ML-DSA
    parameters. D-1 holds. The papers strengthen the case for hybrid key
    exchange, for standard hybrid signatures where they exist (D-7), and for
    hash-based signatures on roots of trust. Re-check if a follow-up
    reports concrete costs near deployed parameters.

---

## Open questions

- **NIST's revised timeline.** Reportedly announced on 2026-12-03 but not yet
  published. **Already monitored in Claude Duet** (as of 2026-12-06), so don't
  request another monitor. When it lands, revisit D-6.
- **When the weak family is named:** revisit D-1, D-4 and D-7, and re-triage
  audits by their RSA/EC tags.
  Partial signal so far: browsers single out P-256 (D-9); nothing official
  on other curves or RSA.
- **EO 14412 follow-ups:** the FAR rules for contractors (proposed rule due
  2026-12-19 and 2027-03-19) and CISA's CBOM minimum elements (due
  2027-03-19). They matter if a project sells to the government or is asked
  for a CBOM. There's no monitor yet: ask me before requesting one.
- **Third parties we can't migrate ourselves** (Let's Encrypt and WebPKI
  certificates, APNs, OAuth providers, cluster providers): track their roadmaps
  (D-3).
