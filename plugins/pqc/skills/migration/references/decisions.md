# Decisions

My decisions, newest first. Each has a date, the decision, and why. A decision
stands until a later entry supersedes it. Mark the old one **Superseded by
D-n**; don't delete it.

---

## D-12 · 2026-12-30 · 256-bit curves out by the end of 2027; named algorithms out now (amends D-4, D-5, D-6, D-10, D-11)

On 2026-12-30 five US agencies named the algorithms to migrate first, and NIST
replaced its 2030/2035 dates (sources.md). Curves under 384 bits, including
P-256 and Ed25519, are deprecated now and disallowed after 2027-12-31.
RSA-2048+ and P-384/P-521 are acceptable through 2028 and planned to be
disallowed after 2032.

- **DSA, the deprecated DH groups (IKE 22, 23, 24, and any DH with FIPS
  186-type parameters) and pairing-based cryptography:** remove as soon as an
  audit finds them. Where that isn't possible at once, cut the exposure or
  add a layer, and tell me. This outranks the usual priority order.
- **Existing 256-bit curve signing, certificate and key-agreement keys:**
  1. to PQC as soon as it exists for that use (unchanged from D-11);
  2. otherwise to **RSA-3072+**, else **P-384**, at any **cheap rotation**
     (an ACME renewal, a key that is being replaced anyway). For key
     agreement and encryption that means P-384, not RSA key transport;
  3. whatever still has no PQC path on **2027-06-30** is swapped as well,
     finishing before **2027-12-31**.

  A key that can't be swapped classically either (X25519-only protocols such
  as WireGuard) is raised with me, not left.
- **Hardware-forced P-256** (D-9's test: passkeys, App Attest, StrongBox,
  Secure Enclave below OS 26) is **exempt** and tracked (D-3).
- **Public TLS fallbacks:** list `X25519MLKEM768`, then **P-384**, then
  X25519, with P-256 last or absent. Drop X25519 and P-256 by **2027-12-31**,
  from the logged data (D-5).
- **Unchanged:** the hybrid (D-1), whose X25519 half is carried by ML-KEM;
  D-6's 2027-03-31 and 2027-06-30 dates, which are ahead of NIST's; no
  classical swaps for existing RSA or P-384 keys (D-4).

**Why:** the agencies now say officially what D-11 had from an unvalidated BSI
notice, with a date. Waiting until mid-2027 avoids rotating most keys twice,
because PQC support is arriving quickly; the backstop keeps the wait from
becoming permanent. NIST's dates bind federal systems, not these projects, so
adopting the 2027 one is a choice. RSA stays ahead of P-384 because the BSI
puts 384-bit curves at risk and nobody has said that of RSA. In TLS, P-384
first means recorded fallback traffic isn't protected only by a curve on the
list. The cost is an extra round trip for clients that guess X25519, and more
CPU.

**Not adopted:** swapping every 256-bit key now (two rotations for most), or
dropping the X25519 fallback now (cuts off clients with neither the hybrid nor
P-384).

**Revisit when:** the agencies or the labs publish attack costs, RSA or P-384
is named, NIST moves a date, or a browser or OS distrusts 256-bit leaf keys.

---

## D-11 · 2026-12-22 · No 256-bit curves in new work; existing EC keys go to PQC first (amends D-4, D-9, D-10)

*Amended by D-12: existing 256-bit curve keys no longer stay put indefinitely;
they are swapped to RSA-3072+ or P-384 before 2027-12-31 if PQC hasn't
arrived.*

On 2026-12-18 Germany's **BSI** became the first official source to name the
family: elliptic-curve cryptography "steht aktuell im Fokus der KI-gestützten
Kryptoanalyse" (is currently the focus of AI-assisted cryptanalysis). If the
results are confirmed, **256-bit and 384-bit curves** could fall below its
120-bit target. The results aren't validated, the BSI sees no acute threat,
and it thinks the attacks impractical even for very well-resourced attackers
(sources.md). Its interim advice: move to PQC promptly, and where that isn't
possible soon, replace 256-bit curves with curves of **at least 384 bits**.
It says nothing about RSA beyond quantum computers.

- **New work** that needs a classical signature, certificate or key pair as
  a stopgap: **RSA-3072 or larger** first (D-10). Where RSA is unavailable or
  awkward, **P-384 or larger** (ES384, `ecdsa-sha2-nistp384`). **Ed25519 is
  out** of new work, as P-256 already is (D-9): both are 256-bit curves.
  Platform-forced ES256 (D-9) is unchanged.
- **Key exchange is unchanged** (D-10): the hybrid `X25519MLKEM768` is the
  fix, X25519 inside it is fine because ML-KEM carries it, and the classical
  fallback beside it stays as D-5 sets it.
- **Existing 256-bit curve keys** (Ed25519, P-256, X25519-only key
  agreement such as age recipients) **move to PQC as soon as a replacement
  exists for that use**, ahead of other classical keys: for example SSH
  user and host keys to `ssh-mldsa44-ed25519` on OpenSSH 10.6+ (macOS 27.3),
  wherever the servers and clients involved accept it. Where no PQC
  replacement exists yet, they **stay put**: no classical-to-classical swap
  on the strength of unvalidated results (D-4), except where D-9 or D-10
  already moves them (P-256 CA keys, ECDSA ACME leaf keys at renewal).
- **P-384 is a stopgap, not a fix:** the BSI puts 384-bit curves at risk
  too, so it's second to RSA-3072+ and never a reason to move an existing key.

**Why:** an official source now says what the anonymous reports did, so
D-10's lean becomes a rule for new work, where it costs almost nothing. The
BSI's own stopgap (256→384-bit) stays out for existing keys: the BSI calls
the results unvalidated and not acute, and P-384 is itself in its risk
statement, so swapping buys little margin for real work. Moving straight to
PQC where it exists does both jobs at once.

**Revisit when:** the results are validated or refuted, Anthropic, OpenAI or
the US agencies name the family, RSA is reported affected, or a browser or
OS extends its distrust to 256-bit leaf keys or Ed25519.

---

## D-10 · 2026-12-10 · New classical signing stopgaps lean to RSA-3072+ (amends D-4, D-9)

*Amended by D-11: the BSI has since named elliptic curves officially, so
Ed25519 is out of new work and P-384 is the only EC fallback. Amended by
D-12: existing 256-bit curve keys now move too. NIST has since dropped the
2030 date for RSA-2048 cited below; RSA-3072+ still stands for new work.*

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

*Amended by D-11: Ed25519 is out of new work too; the alternatives below are
RSA-3072+ or P-384.*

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

*Checked against NIST's faster timeline on 2026-12-30: the dates hold, and
D-12 adds 2027-12-31 for 256-bit curve keys.*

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

*Amended by D-12: on public endpoints P-384 comes before X25519, and X25519
goes by 2027-12-31.*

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
signing stopgaps prefer RSA-3072+. Amended by D-11: no Ed25519 in new work,
and existing 256-bit curve keys move to PQC as soon as it exists for them.
Amended by D-12: 256-bit curve keys PQC doesn't reach in time are swapped to
RSA-3072+ or P-384.*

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

- **NIST's revised timeline:** answered 2026-12-30 (D-12). The page says it
  will change as results are assessed, so re-read it when advising on dates.
  Its Duet monitor (as of 2026-12-06) should now watch that page.
- **The attacks themselves:** the agencies named algorithms, not methods or
  costs. If RSA, P-384 or safe-prime DH is ever named, revisit D-10 to D-12
  and re-triage audits by their RSA/EC tags.
- **EO 14412 follow-ups:** the FAR rules for contractors (proposed rule due
  2026-12-19 and 2027-03-19) and CISA's CBOM minimum elements (due
  2027-03-19). They matter if a project sells to the government or is asked
  for a CBOM. There's no monitor yet: ask me before requesting one.
- **Third parties we can't migrate ourselves** (Let's Encrypt and WebPKI
  certificates, APNs, OAuth providers, cluster providers): track their roadmaps
  (D-3).
