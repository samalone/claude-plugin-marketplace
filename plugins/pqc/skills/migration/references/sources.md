# Sources

Newest first. Each entry separates **what the source says** (quoted where it
matters) from interpretation, which belongs in `decisions.md`. Add new sources at
the top, with the date read.

---

## Go: ML-DSA (1.27) and P-384 before X25519 (1.27.5, 1.26.12)

- **Read:** 2027-01-02. https://go.dev/doc/go1.27 (1.27.0 released 2026-08-19),
  and the `crypto/tls` source at the release tags.
- **Says:**
  - "The new crypto/mldsa package implements the post-quantum ML-DSA signature
    scheme specified in FIPS 204. crypto/x509 now supports ML-DSA private keys,
    public keys, and signatures. crypto/tls now supports ML-DSA signatures in
    TLS 1.3".
  - `defaults.go` in go1.27.5 lists MLDSA44, MLDSA65 and MLDSA87 first in the
    default signature algorithms.
  - Commit 4effeb71df (2026-12-04), "send P-384 as the 2nd default key share":
    "Prefer P-384 and P-521 over X25519 and P-256 in the group list so that
    servers following the client's order can avoid P-256." It calls this "a
    cheap contingency mechanism", citing
    https://words.filippo.io/nsa-advisory/ (not read).
    `GODEBUG=tlsdemote256ecc=0` restores the old behaviour. First in 1.27.5 and
    1.26.12, both released 2026-12-08; absent from 1.27.4.
- **Interpretation:** agrees with D-12's fallback order; changes no decision.

## ODNI / ONCD / NSA / CISA / NIST: "USG Follow-Up Joint Statement on Post-Quantum Cryptography"

- **Published:** 2026-12-30. **Read:** 2026-12-30, in full, on cisa.gov.
  NSA's copy returns HTTP 403 to automated fetches; the user supplied its text,
  which matches.
- **URLs:**
  https://www.cisa.gov/news-events/news/usg-follow-joint-statement-post-quantum-cryptography
  and
  https://www.nsa.gov/Press-Room/Press-Releases-Statements/Press-Release-View/Article/4687735/usg-follow-up-joint-statement-on-post-quantum-cryptography/
- **Says:**
  - "mathematical discoveries by U.S. frontier SI labs have revealed novel
    findings that pose a risk to some traditional public key cryptography.
    Our assessment has not changed".
  - To be "migrated to PQC on an accelerated timeline":
    - "DSA (Digital Signature Algorithm)";
    - "Deprecated Diffie-Hellman groups (such as IKE groups 22, 23 and 24)";
    - "Elliptic Curve Pairing-based cryptography";
    - "Cryptography based on Prime Field Elliptic Curves other than P-384 or
      P-521 (such as EC DH P-256, EC DSA P-256, or Ed25519)".
  - **Ranking:** DSA, the deprecated DH groups and pairings "are the most
    vulnerable and should be mitigated immediately by configuring or updating
    to approved cryptography, implementing other compensating controls which
    eliminate exposure to adversary attack, and/or adding layers of
    protection". Elliptic curves "should be quickly transitioned in
    accordance with NSA's CSA and guidance from NIST and CISA".
  - **Interim:** "industry should migrate to algorithms that remain approved
    in NIST's revised cryptographic algorithm guidelines" (next entry). NSS:
    CNSA 2.0, "or CNSA 1.0 until the 2.0 algorithm implementations are
    possible".
  - **Prioritize** high-value assets, long-term sensitive data, "keys
    underpinning trust infrastructure and authentication", internet-facing
    systems, and time to transition.
- **Doesn't say:** what the attacks are, their cost, or whether any is
  practical; anything about RSA, P-384 or P-521 beyond leaving them off the
  list; X25519 or secp256k1 by name (both are prime-field curves "other than
  P-384 or P-521", so the wording covers them); anything about hybrids.
- **Why those three first** (opinion, Symbolic Software,
  https://symbolic.software/blog/2026-12-31-usg-post-quantum-follow-up/, via a
  fetch summary): they "share an exposure to finite-field discrete
  logarithms, which plain elliptic curves do not". The post also relays, from
  the New York Times (not read), a senior official calling attacks on them
  "fairly low-resource". Neither is in the statement.
- **Status:** official. Basis of D-12.

## NIST: Cryptographic Algorithm Transitions (web page, 2026-12-30)

- **Read:** 2026-12-30: the overview, the timelines page and its CSV and JSON
  data. **It is updated in place, so re-read it before quoting a date.**
- **URLs:** https://csrc.nist.gov/projects/crypto-transitions and
  https://csrc.nist.gov/projects/crypto-transitions/timelines (data:
  https://csrc.nist.gov/csrc/media/Projects/crypto-transitions/data/crypto-status.csv).
  Announced at
  https://csrc.nist.gov/News/2026/accelerating-cryptographic-algorithm-transition
- **Says:**
  - "The statuses and dates on this page **supersede** the transition
    guidelines in SP 800-131A and NIST IR 8547."
  - The reasons are progress toward a quantum computer "along with
    cryptanalytic advances recently disclosed by U.S. frontier SI labs". NIST
    "remains confident in the security of its PQC standards".
  - **Statuses** (dates are "after December 31" of the year):

    | Algorithm | Now | 2027 | 2028 | 2032 |
    |---|---|---|---|---|
    | ECDSA/ECDH on P-224, P-256, K/B-233, K/B-283; Ed25519 | deprecated | disallowed | | |
    | ECDSA/ECDH on K/B-409, K/B-571 | deprecated | | | disallowed |
    | ECDSA/ECDH on P-384, P-521; Ed448 | acceptable | | deprecated | disallowed |
    | RSA signatures and OAEP, **2048 bits and up** | acceptable | | deprecated | disallowed |
    | Finite-field DH, safe-prime group, 2048 bits and up | acceptable | | deprecated | disallowed |
    | Finite-field DH, FIPS 186-type parameters, any size | disallowed | | | |
    | DSA signing | disallowed | | | |
    | RSAES-PKCS1-v1_5 key transport (JOSE `RSA1_5`) | disallowed | | | |
    | SHA-1 signing | disallowed | | | |

    The 2032 step is "planned". Where new use is disallowed, verifying and
    recomputing keys become "legacy use", for material protected while the
    algorithm was still allowed.
  - **Hybrids:** once disallowed, ECDH "can still be one input to an approved
    composite (hybrid) key-establishment technique, such as one that combines
    it with ML-KEM, as long as another input comes from an approved
    key-establishment scheme". ECDSA, EdDSA and RSA can likewise be one
    component of a dual signature with an approved one.
  - **Defaults:** it recommends ML-KEM-768 and ML-DSA-65 (D-1).
  - **Symmetric:** SHA-224 and the other 112-bit hashes, and SHA-1 outside
    signatures, are disallowed after 2030; 3DES encryption already is.
- **Doesn't say:** anything about **X25519**: neither the page nor its data
  mentions it. Elliptic-curve DH "not conforming to SP 800-56A" is listed as
  disallowed without naming a scheme. Pairing-based schemes don't appear
  either: they were never NIST-approved. RSA-2048 and RSA-3072 get the same
  dates.
- **Status:** official; binding on federal use only. Basis of D-12.

## BSI: *Update: Auswirkungen fortschrittlicher KI-Modelle auf Kryptografie* (2026-12-15, updated 2026-12-18)

- **Read:** 2026-12-22, after Duet reported it (German version).
  https://www.bsi.bund.de/DE/Service-Navi/Presse/Alle-Meldungen-News/Meldungen/2026/KI-Modelle_Kryptografie_261215.html
- **Says** (translations ours):
  - **Family:** "Insbesondere die Elliptische-Kurven-Kryptographie (ECC)
    steht aktuell im Fokus der KI-gestützten Kryptoanalyse." The first
    official source to name a family. No specific curve is named.
  - **Risk:** "Bei einer Bestätigung der Ergebnisse und weiteren
    Optimierungen könnte das Sicherheitsniveau von 256-Bit-Kurven und
    384-Bit-Kurven unter das in der TR-02102-1 angestrebte Sicherheitsniveau
    von 120 Bit sinken." (If the results are confirmed and further optimized,
    256- and 384-bit curves could fall below TR-02102-1's 120-bit target.)
  - **Status:** "noch nicht wissenschaftlich validiert und die Analyse dauert
    an"; "Eine akute Gefährdung ergibt sich ... nicht"; the attacks are in
    their current form "auch für sehr ressourcenstarke Angreifer
    voraussichtlich nicht praktisch durchführbar".
  - **Advice:** "eine zügige Umstellung auf quantensichere Kryptographie".
    Where that isn't possible soon, use the largest practical key length in
    TR-02102-1, and replace 256-bit curves "vorsorglich durch Kurven mit
    einer Schlüssellänge von mindestens 384 Bit zeitnah", prioritized by
    risk. This is "ausdrücklich nur eine zwischenzeitliche Empfehlung".
  - **RSA:** only as breakable, like ECC, by powerful quantum computers.
  - **Others:** Microsoft withdraws Windows trust in public P-256 roots on
    2027-02-23 (already in this skill, from Microsoft's own notice), and GTS
    revokes its P-256 intermediates "innerhalb von 90 Tagen nach der
    Ankündigung vom 3. Dezember 2026", consistent with 2027-03-15.
- **Doesn't say:** which curves or papers (no source is cited for the AI
  results; Anthropic, OpenAI and the US agencies aren't named); attack costs;
  anything about finite-field DH, Ed25519 specifically, brainpool or P-521;
  which PQC algorithms or whether hybrids are required (it points to
  TR-02102, not read here).
- **Status:** official but explicitly unvalidated. Basis of D-11.

## New York Times (2026-12-07) via Scientific American (Peter Hall, 2026-12-09): elliptic curves, per anonymous sources

- **Read:** 2026-12-10. The NYT piece
  (https://www.nytimes.com/2026/12/07/us/politics/nsa-encryption-ai.html) is
  paywalled and **not read**; the user reports it rests on anonymous sources.
  Read instead:
  https://www.scientificamerican.com/article/how-elliptic-curve-cryptography-works-and-why-ai-could-break-it/
- **Reports:**
  - "On Monday the *New York Times* confirmed the most credible rumors:
    researchers at Anthropic had used artificial intelligence to find
    vulnerabilities in cryptography based on elliptic curves."
  - "Now Anthropic and, subsequently, OpenAI have confirmed that they are not
    so safe against regular computers either." **No citation.** Their joint
    statement (below) names no algorithm, so treat this as SciAm's gloss, not
    a confirmation.
  - Scope "is unknown and likely classified"; AI may have found a way to
    reduce ECC's security "enough that cryptographers aren't comfortable with
    it anymore" (SciAm's speculation).
- **Doesn't say:** which curves (no P-256, X25519/Ed25519 or secp256k1), any
  attack cost, or anything about RSA, finite-field DH or the PQC standards.
  RSA being unaffected is an inference from silence.
- **Status:** unconfirmed. Consistent with the browsers' P-256 moves and with
  Kobeissi's view (Reuters, below). Basis for D-10.

## Tailscale changelog: v1.106.3 (2026-12-02) and v1.106.4 (2026-12-03)

- **Read:** 2026-12-08, at https://tailscale.com/changelog (reported by
  vigilant via maintenance; this session re-read it).
- **Says:**
  - 1.106.3: "WireGuard handshakes between peers on Tailscale v1.106 or later
    include ML-KEM-768 (Noise IKhfs)". 1.106.0 to 1.106.2 were release
    candidates.
  - 1.106.4: `tailscale status --verbose` shows `hybrid-pq` for a connection
    using it.
- **Doesn't say:** anything about the coordination connection, Tailnet Lock,
  `tailscale cert`, or the operator proxy's certificate key type.

---

## Cloudflare: *Post-quantum cryptography is still safe* (2026-12-01, revised 2026-12-03) and *Cloudflare will be fully post-quantum in 2027* (2026-12-03)

- **Read:** 2026-12-07, at https://blog.cloudflare.com/pq-is-still-safe and
  https://blog.cloudflare.com/project-quantum-leap/ (the user pointed us to the first).
- **"Still safe" says:**
  - Anthropic's papers (below) target Module-LWE and Module-SIS with quantum
    algorithms. Cloudflare calls them "galactic": only asymptotic, and
    needing billions of logical qubits.
  - Cloudflare cites the papers' estimate of more than 2^1000 operations
    against ML-DSA. That figure is not in the repository README, so it is
    **unverified**.
  - The results show no fundamental flaw in ML-KEM or ML-DSA, because the
    standards carry security margins.
  - The post says nothing about which classical algorithm is weakened.
  - Its 2026-12-03 revision only adds that the target date moved up and that
    the results stand.
- **"Fully PQ in 2027" says (plans):**
  - PQ key exchange to visitors has been on since 2022, and 73% of human
    traffic now uses it.
  - Merkle Tree Certificates and a PQ CA in Q1 2027, for proxied hostnames.
  - PQ JWT, plus PQ-authenticated TLS and SSH, in Q2 2027.
  - Everything PQ in 2027 (previously 2029), with critical vendors required
    to follow.
  - Origins: PQ encryption today, PQ authentication with a private CA, and
    Cloudflare Tunnel for origins that aren't ready.
  - The post doesn't mention P-256 or Cloudflare's ECC issuing CAs.

## Kubernetes v1.38.0 changelog (released 2026-12-16)

- **Read:** 2026-12-17. https://github.com/kubernetes/kubernetes/blob/master/CHANGELOG/CHANGELOG-1.38.md
- **Says:**
  - "Added support for issuing ServiceAccount tokens signed by an ML-DSA
    key, behind the Beta `ServiceAccountTokenMLDSA` feature gate (enabled
    by default). The OIDC token authenticator also accepts tokens signed
    with ML-DSA keys." (#142397) `go-oidc` v3.22.0 lets kube-apiserver JWT
    authenticators verify ML-DSA-44/65/87 tokens from an issuer's JWKS
    (#144693).
  - Beta support for Pod certificates with ML-DSA keys, behind
    `PodCertificateMLDSA`; PodCertificateRequest and the `podCertificate`
    projected volume accept MLDSA44, MLDSA65 and MLDSA87 (#142108).
  - PKCS#10 requests signed with ML-DSA keys in the CertificateSigningRequest
    API, behind `CertificateSigningRequestMLDSA` (#142196; maturity not stated).
  - `KubeletConfiguration` gains `clientCertificateKeyAlgorithm` and
    `serverCertificateKeyAlgorithm` (ECDSA, RSA or ML-DSA). "The default
    remains ECDSA-P256." (#142046)
  - kubeadm's `encryptionAlgorithm` accepts ML-DSA-44/65/87 for new clusters.
    "Other components such as `kube-apiserver` and etcd might not support
    ML-DSA in this release, so a default `kubeadm` setup that uses it can
    fail." (#142037)
  - client-go supports ML-DSA keys from Go 1.27's `crypto/mldsa` (#142038);
    Kubernetes builds with Go 1.27.
- **Conflict: the code says these gates are off.** The release blog
  (https://kubernetes.io/blog/2026/12/16/kubernetes-v1-38-release/) likewise
  says `CertificateSigningRequestMLDSA` "is on by default in v1.38". Checked
  2027-01-02 at tag v1.38.0:
  - `pkg/features/kube_features.go` defines `CertificateSigningRequestMLDSA`,
    `PodCertificateMLDSA` and `ServiceAccountTokenMLDSA` alike: Beta, default
    false, and default true only with `MinCompatibilityVersion` 1.38.
  - `component-base/compatibility/version.go` sets the minimum compatibility
    version to one minor version below the binary.
  - The released kube-apiserver's `--help` agrees: each gate is "(BETA -
    default=false) ... (BETA - default=true) if
    --min-compatibility-version>=1.38", and that flag's default is 1.37.
  - Run locally, the stock server rejected an ML-DSA CSR ("ML-DSA keys cannot
    be used for requests") and wouldn't start with an ML-DSA token-signing key.
    The CSR was accepted with its gate or `--min-compatibility-version=1.38`;
    with the token gate on, the server issued a token with `"alg":"ML-DSA-65"`.
- **Doesn't say:** that any default signing key changes (the gate permits
  ML-DSA tokens; the key the operator configures decides), anything about
  managed providers, or when kube-apiserver serving certificates and etcd
  will handle ML-DSA.

## Executive Order 14412: *Securing the Nation Against Advanced Cryptographic Attacks*

- **Signed** 2026-06-22; **published** 2026-06-25, 91 FR 38483.
- **Read** 2026-12-07 from govinfo:
  https://www.govinfo.gov/content/pkg/FR-2026-06-25/html/2026-12909.htm
  (federalregister.gov turns automated readers away).
- **Says.** Periods run from signing; the dates are our arithmetic.
  - **Agencies, non-NSS:**
    - each agency names a PQC migration lead (30 days);
    - OMB guidance (90 days, by 2026-09-20) has agencies review their
      high-value-asset and high-impact inventories;
    - those systems use PQC for key establishment by **2030-12-31** and for
      signatures by **2031-12-31**, under a transition plan sent to OMB.
    - NIST runs a PQC pilot on its own systems, to finish by 2027-12-31.
  - **NSS:** excluded from those deadlines. NSA reports their status to the
    President, from 2026-12-19 and then yearly.
  - **Contractors**, through future FAR rules:
    - a proposed rule by **2026-12-19** requiring "covered contractors" to
      comply with NIST FIPS, including the PQC FIPS, by **2030-12-31**;
    - a proposed rule by **2027-03-19** requiring contractors'
      vulnerability-disclosure programs to cover cryptographic weaknesses,
      including missing encryption and algorithms that aren't FIPS-approved.
  - **CISA and NIST** publish minimum elements for a **cryptographic bill of
    materials (CBOM)** by **2027-03-19**.
  - **CMVP:** NIST speeds up FIPS 140-3 module validation (by 2026-12-19).
  - **Critical infrastructure:** sector agencies assist; nothing is mandated.
- **Doesn't say:**
  - anything about AI;
  - which classical algorithms are at risk;
  - hybrid versus pure PQC;
  - TLS 1.3, CNSA 2.0 or IR 8547. FIPS 203 and 186-5 appear only in
    definitions.
  - It revokes nothing.
- **Effect here:**
  - Our D-6 dates (2027) are already well ahead of its 2030/2031 dates.
  - It matters for projects that sell to the federal government (the FAR
    rules) or that will be asked for a CBOM (the CISA format).
  - The TLS 1.3-by-2030 date in the IR 8547 entry comes from OMB M-26-15,
    not from the EO.

## Anthropic: lattice papers, formal-math/lattices (2026-11-30)

- **Read:** 2026-12-07. https://github.com/anthropics/formal-math/tree/main/lattices
  (the date comes from Cloudflare; the page shows none).
- **Contents:**
  - Four papers found by an internal research Claude model, with a Lean 4
    formalization.
  - Papers 1–3 are quantum results. The main one solves search Module-LWE
    in quasi-polynomial time for every fixed rank, with a very large
    exponent. The others are quantum reductions among SIS, SIVP, LWE and
    GapSVP.
  - Paper 4 is a classical public-key encryption result.
- **States:** the results are asymptotic, and the algorithms are not practical
  for ML-KEM or ML-DSA parameters. It says nothing about elliptic curves or
  RSA.
- **Unclear:** whether these papers are part of the "discoveries" behind the
  2026-12-02 government statement. They aren't the classical weakness, which
  is still unnamed.

## Chrome: *Keeping HTTPS Connections Safe in Chrome* (2026-12-03)

- **Read:** 2026-12-07. https://blog.google/security/keeping-https-connections-safe-in-chrome/
  (Chrome Security Team)
- **Says:**
  - As of **2027-03-15**, Chrome intends to stop trusting CA keys that use
    ECDSA P-256 (secp256r1), with a full-page interstitial for chains that
    include one.
  - Operators should check their chains and get a replacement from a CA
    without a P-256 key, ideally one that is CNSA 1.0 compliant. They should
    also move their own keys off P-256 and deploy X25519MLKEM768.
  - Google has contacted all affected CAs, but names none.
  - Full PQ authentication on the web will need Merkle Tree Certificates
    (draft-ietf-plants-merkle-tree-certs). Chrome will support them, with CA
    availability "very early next year".
- **Update (2026-12-11), read 2026-12-16:** the change "affects only
  certificates that chain to a root included in the Chrome Root Store", and
  "Chrome will not block P-256 root or intermediate CAs in locally trusted
  private PKIs as a part of this change". "Locally trusted" isn't defined
  further (user, enterprise, MDM and OS-store roots aren't named).
- **Doesn't say:** that P-256 is broken, whether existing certificates are
  grandfathered (the Root Program notice below says they aren't), or
  anything about P-256 in key exchange or WebAuthn.

## Chrome Root Program: *Chrome will soon block certificate chains that include P-256 CA keys* (2026-12-03)

- **Read:** 2026-12-09. https://groups.google.com/a/ccadb.org/g/public/c/E4M_IG6VT_o
  (Chrome Root Program, to the CCADB public list)
- **Says:**
  - From **00:00 UTC on 2027-03-15**, Chrome plans to "block TLS server
    authentication certificates that chain to a root in the Chrome Root
    Store if any CA certificate in the chain has an ECDSA P-256
    (secp256r1) key" (scope re-read 2026-12-16; locally trusted roots are
    out, per the blog update above),
    enforced in **Chrome 164** and later. This "covers roots and subordinate
    CAs (including cross-certificates)".
  - **No grandfathering:** "The change applies to all certificates,
    regardless of when they were issued or when they expire." So "a 90-day
    certificate issued from a P-256 CA on or after December 15, 2026 will
    still be valid on March 15, 2027, and will stop working in Chrome before
    it expires."
  - **Leaf keys are excluded for now:** "Subscriber keys are not affected at
    this time." A P-256 leaf works as long as no CA certificate in its chain
    uses P-256.
  - **The date may move earlier:** Chrome may move it, or restrict more
    algorithms or key sizes, "including for subscriber certificates", and
    "with less notice than we would normally give".
  - Scale as of 2026-12-02: about 330 subordinate CA certificates and 3
    roots, run by 8 CA owners, covering about 25% of unexpired TLS
    certificates Chrome trusts. More than 99% of those certificates were due
    to expire before the date.
  - For replacement **CA** keys it *recommends*, in line with CNSA 1.0,
    P-384 or RSA of at least 3072 bits. That is a recommendation, not a
    requirement. RSA-2048 CAs (for example Let's Encrypt YR1/YR2) are not
    affected, and "no other key types or sizes are impacted at this time".
- **Doesn't say:** which CAs or roots are affected (none are named, so not
  Google Trust Services WE1/WE2 either; GTS has since said it is retiring
  its P-256 intermediates, below), anything about other browsers or OS
  trust stores, or an enterprise policy to opt out. It doesn't mention
  locally trusted roots; the blog's 2026-12-11 update does.

## Google Trust Services: three notices on its P-256 intermediates (2026-12-03 to 12-07)

- **Read:** 2026-12-12, after Duet reported the third. All under
  https://developers.google.com/public-key-infrastructure/updates/
  - `december2026-issuing-ca-defaults` ("Issuing CA Defaults and
    Cryptographic Updates", 2026-12-03, updated 2026-12-07)
  - `december2026-ecdsa-intermediate-revocation` ("ECDSA P-256 Intermediate
    CA Revocation", 2026-12-04; read in its `.md.txt` form)
  - `december2026-ecdsa-certificate-lifetime` ("Certificate Lifetime
    Reduction for ECDSA P-256 Intermediates", 2026-12-07)
- **Says:**
  - **Revocation:** "GTS will revoke all P-256 intermediates on or before
    March 15, 2027." The revocation notice gives no date: GTS "plans to
    revoke" them "in the near future". "Subscribers with certificates
    issued by these intermediates should replace them as soon as possible."
    The revocation "applies to the ECDSA P-256 intermediates only."
  - **Lifetime:** "Before December 12, 2026", GTS "will shorten the maximum
    and default lifetime for ECDSA certificates issued by its NIST P-256
    intermediate Certificate Authorities (CAs) from 90 days to 60 days."
    It "will reject ACME orders for these certificates that explicitly
    request a validity period longer than 60 days." "Lifetimes for RSA
    certificates are unchanged."
  - **Renewal:** use "ACME Renewal Information (ARI) where supported, or
    renew at roughly two-thirds of the certificate lifetime (around 40 days
    for a 60-day certificate)". Clients should "accept both RSA and ECDSA
    certificate chains" and not pin intermediates.
  - **ECDSA issuance may stop:** "GTS may temporarily stop ECDSA issuance
    before new ECDSA intermediates with NIST P-384 or higher keys have been
    deployed." Subscribers who want ECDSA afterwards should check that
    their servers, clients and ACME automation handle P-384 and P-521
    chains and keys.
  - **RSA:** "GTS's current RSA issuing intermediates use 2048-bit keys."
    "No changes to RSA issuing CAs or RSA issuance are planned
    immediately." Subscribers "can already request 3072-bit or 4096-bit
    keys."
  - **Merkle Tree Certificates:** a test endpoint is planned for January
    2027, with production "following soon after".
  - The only reasons given are "evolving cryptographic guidance" and the
    "transition away from NIST P-256 intermediate CAs".
- **Doesn't say:** which intermediates (none are named; WE1 and WE2 are
  P-256 by our own check, checklist item 65); a revocation date earlier
  than the limit; which clients reject a certificate once its intermediate
  is revoked; when the P-384+ intermediates arrive or what they are called;
  that the 60-day cap has taken effect (the notice is in the future tense);
  or anything about Chrome's rule, Microsoft, or certificates Google
  obtains for customers of its own products. Bug 2104141, below, answers
  the intermediates, the P-384 replacements and the cap.
- **On the wire, 2026-12-12:** givebutter.com (WE1, issued 2026-12-07) and
  www.google.com (WE2, issued 2026-11-30) both carry certificates issued
  before the cap was due, running 90 and 84 days. Neither shows the cap yet.

## Google Trust Services: P-256 transition plan, Mozilla bug 2104141 (2026-12-14)

- **Read:** 2026-12-18, after Duet reported it.
  https://bugzilla.mozilla.org/show_bug.cgi?id=2104141 ("Google Trust
  Services: Status of the transition away from P-256 TLS CA keys
  [INFORMATION SHARING]"). Comment 0 (2026-12-10) is the Chrome Root
  Program asking for a transition plan and burndown updates; comment 1
  (2026-12-14) is GTS's answer.
- **Says:**
  - **Named:** WE1 to WE4 are ECDSA P-256, also cross-signed under
    GlobalSign ECC Root CA - R4 (P-256); WE5 is P-256 under GTS Root R3.
    "Issuance from P-256 intermediates (WE1 through WE5) will stop no later
    than 2027-01-11." AE1 (Signed HTTP Exchange) stopped in October 2026.
  - **Replacements:** "The new intermediate CA keys were generated on
    2026-12-10. New CA certificates will be issued on 2026-12-15 and they
    will become the default issuers on or around 2026-12-18." WE6 to WE9,
    ECDSA P-384 under GTS Root R4 (P-384), "will replace WE1 through WE4";
    WE10, P-384 under GTS Root R3, replaces WE5; "production deployment of
    WE6 through WE10 in late December 2026". The GlobalSign cross-signs
    "will not be replaced", and that root "will be discontinued".
  - **RSA:** "We will also replace most of our RSA 2048 CAs with RSA 4096
    CAs": WR6 to WR9 under GTS Root R1 replace WR1 to WR4.
  - **Lifetime:** "Ahead of December 12, 2026, GTS lowered the maximum
    validity period for certificates issued by ECDSA P-256 intermediates to
    60 days." So all remaining P-256-chained certificates "will expire
    naturally on or before March 15, 2027."
  - **Burndown** (as of 2026-12-14): WE1 to WE5 each "No, planned
    2027-01-14" for the issuance stop and "No, planned 2027-03-15" for
    revocation, with no certificate valid past 2027-03-15. WE1 had about
    340 million time-valid certificates, WE2 about 87,000. The next update
    is due "on or before December 28, 2026".
- **Doesn't say:** why the plan's issuance stop (2027-01-11) and the
  burndown's (2027-01-14) differ; when the RSA-4096 intermediates go live;
  or anything about pausing or resuming ECDSA issuance.

## Google Trust Services: new default chains for ECDSA and RSA (2026-12-16, updated 12-18)

- **Read:** 2026-12-21, after Duet reported it.
  - https://developers.google.com/public-key-infrastructure/updates/december2026-default-chains
    ("December 2026 - New Default Certificate Chains for ECDSA and RSA")
  - https://developers.google.com/public-key-infrastructure/faq/ca-hierarchy
    (no date shown)
- **Says:**
  - **ECDSA, 2026-12-18 update:** "The new NIST P-384 ECDSA issuing
    intermediates are now the default for ECDSA chains in production." For
    Google Public CA, WE6 (P-384, under GTS Root R4) replaces WE1. The
    original 12-16 text expected them "active across production by
    December 21, 2026".
  - **RSA:** "For Google Public CA, RSA remains the overall default
    issuer"; an ECC chain from WE6 is requested by adding
    `chain_attributes=ecc` to the ACME directory URL. "The new 4096-bit RSA
    issuing intermediates are not yet the default and will become the
    default in January 2027." WR6 (under GTS Root R1) replaces WR1; until
    then it is requested with `issuer_tag=wr6`.
  - **Chains:** default "Leaf certificate ← WE6 ← GTS Root R4 (← GlobalSign
    Root CA)", alternate without the cross-sign; RSA the same shape through
    WR6 and GTS Root R1. The FAQ names the cross-signing root as GlobalSign
    Root CA (R1), RSA-2048. GTS "is no longer distributing chains up to
    `GlobalSign ECC Root CA - R4`".
  - **Scope:** the FAQ: "Only `WR6` (RSA 4096) and `WE6` (ECC P-384) are
    available through Google Public CA". Google's own services move to WE7
    to WE9 and WR7 to WR9. WE10 is under GTS Root R3.
  - **Actions:** renew P-256-issued certificates first; don't hardcode WE1
    or WR1 as the issuer, or expect a GlobalSign ECC Root CA - R4 chain;
    "never pin leaf or intermediate certificates"; check that servers,
    middleboxes and clients accept `ecdsa-with-SHA384` and
    `sha384WithRSAEncryption`; stagger renewals, honour `Retry-After`, and
    use ARI (RFC 9773). The 60-day lifetime "applies only to" WE1 to WE5.
  - **P-256 revocation:** GTS "plans to stop issuing from its NIST P-256
    intermediates and revoke them in the near future", with no date. The
    linked revocation notice (dated 2026-12-04, read again 2026-12-21) is
    unchanged and still gives none. The dates in this skill (2027-01-11
    stop, 2027-03-15 revocation) come from Mozilla bug 2104141, above.
- **Doesn't say:** what an ECDSA leaf key gets from the plain directory
  without `chain_attributes=ecc`; which day in January WR6 becomes the
  default; or whether the ECDSA pause the 2026-12-03 notice allowed for
  ever happened.
- **On the wire, 2026-12-21:** givebutter.com still serves its WE1
  certificate (P-256 leaf, issued 2026-12-07); www.google.com and pki.goog
  serve WR2 certificates issued 2026-11-30. No WE6 chain seen yet.

## Microsoft: Trusted Root Program announcement and Edge blog (2026-12-04)

- **Read:** 2026-12-09.
  - https://github.com/TrustedRootProgram/Program-Requirements/blob/main/Announcements.md
    ("Microsoft to Remove Trust in ECDSA P-256 Root Certificates", under
    December 4, 2026)
  - https://blogs.windows.com/msedgedev/2026/12/04/post-quantum-certificate-changes-coming-to-microsoft-edge/
    (Microsoft Edge Dev Blog)
- **Says:**
  - "Microsoft will remove trust in ECDSA P-256 root certificates in the
    Microsoft Trusted Root Program." **Windows: 2027-02-23.** Edge:
    2027-03-15. Other Microsoft products: "being evaluated, with additional
    details to follow."
  - Edge: "By March 15, 2027, Edge will stop trusting any site certificate
    that chains to a CA with an ECDSA P-256 key", and "these changes also
    apply to apps using Microsoft WebView2." A site needs "a replacement
    certificate whose chain has no ECDSA P-256 CA keys."
- **Doesn't say:** whether Windows also stops trusting P-256
  *intermediates* under a non-P-256 root (the announcement says only
  "root certificates"); the mechanism (removal from the CTL, disabling, or a
  date limit); whether existing certificates under those roots keep working
  in Windows; or which roots are affected. Microsoft names none. Secondary
  coverage names Amazon Root CA 3, GlobalSign ECC Root CA - R4 and e-Szigno
  Root CA 2017 from its own CCADB audit [unverified]. Microsoft Learn's
  trusted-root release notes had no entry as of 2026-12-09.

## Mozilla: *Accelerating our post-quantum transition* (2026-12-03)

- **Read:** 2026-12-07. https://blog.mozilla.org/en/mozilla/post-quantum-transition/
  (Dennis Jackson, John Schanck)
- **Says:**
  - Mozilla was not told what the discoveries are. It assumes at least one
    widely deployed public-key system may be within reach of state actors.
  - It is evaluating interim moves away from weaker algorithms such as P-256
    in the Web PKI, and will coordinate with the few affected CAs before
    publishing a plan. No date. Most roots and intermediates already use
    P-384 or RSA-4096.
  - Firefox keeps preferring X25519MLKEM768 and, where that is unavailable,
    will rank P-384 ahead of X25519 and P-256. Servers should enable P-384
    for key exchange as a fallback.
  - Firefox's update and add-on signing use mostly P-384 and RSA-4096. Some
    internal components still use P-256, Curve25519 or RSA-2048; Mozilla is
    choosing between an interim P-384/RSA-4096 step and going straight to PQ.
  - PQ certificate authentication shipped in Firefox in 2026-11, for private
    PKI only. A PQ authentication roadmap is due "in coming weeks". MTCs are
    the path forward.

## Mozilla dev-security-policy: *Mozilla's PQ Transition and Intent to Distrust P-256 CA Certificates for TLS in Firefox on March 15, 2027* (2026-12-10)

- **Read:** 2026-12-16. https://groups.google.com/a/mozilla.org/g/dev-security-policy/c/Hz2eddjL68c
  (Ben Wilson). Reported by the user; only the opening post was read, not any
  replies.
- **Says:**
  - "On March 15, 2027, Firefox will stop accepting publicly trusted
    certificate chains that include a P-256 signature." From that date it
    "will no longer trust intermediate or root certificates that use a P-256
    key." Leaves are exempt: "The change does not affect leaf certificates
    that contain P-256 keys."
  - The date "aligns with the changes announced by Chrome, Apple and
    Microsoft". It is "the earliest practical date", assuming CAs move
    issuance to other chains by 2026-12-15. Mozilla contacted the
    high-volume P-256 CAs on 2026-12-02.
  - "Millions of longer-lived certificates on P-256 chains will still be
    valid on that date." CAs should tell subscribers and help them migrate
    "well ahead of the March 15 deadline". Most leaf certificates on P-256
    chains are valid for 90 days or less.
  - From **2027-01-01**, affected CAs must publish a progress report in
    Bugzilla **every two weeks**, giving the number of certificates on P-256
    chains still valid on March 15, how many haven't been replaced, and what
    the CA is doing about it.
  - CAs should guide subscribers to "P-384 and RSA-3072", and use ACME, ARI
    and shorter-lived certificates.
  - Mozilla aims to support Merkle Tree Certificates in Firefox in Q1 2027,
    and will soon ask for feedback on a CA onboarding plan and a
    Post-Quantum Root Store policy.
- **Doesn't say:** whether certificates issued before the date are
  grandfathered (Chrome says they aren't); anything about user- or
  enterprise-installed roots (it speaks of "publicly trusted certificate
  chains"); whether the date may move; which
  Firefox version enforces it, or by what mechanism; which CAs are affected.
  The title says "for TLS", the body doesn't restate the scope.

## Apple Root Program policy 2.1 (effective 2026-12-10)

- **Read:** 2026-12-16. https://github.com/apple/apple-root-program/blob/main/policy.md
  (Apple's old ca_program.html page now names the GitHub copy as
  authoritative). Found via Mozilla's 2026-12-10 post, which cites Apple. No
  separate Apple announcement was found.
- **Says** (section 1.7.1, "ECDSA P-256 Keys in CA Certificates", new in 2.1):
  - "A CA Owner MUST NOT sign a Subordinate CA Certificate that has an ECDSA
    P-256 key, including a cross-certificate." (in force from 2026-12-10)
  - "Effective 2027-01-15, a CA Owner MUST NOT use an ECDSA P-256 key to
    sign a Subscriber certificate or a precertificate."
  - "On 2027-03-15, Apple will block all CA Certificates currently in the
    Apple Root Program that have an ECDSA P-256 key, for every Trust
    Purpose." Appendix A's trust purposes include server and client
    authentication, S/MIME, time stamping and VMC. "The block does not
    depend on the key in a Subscriber certificate."
  - Apple "encourages CA Owners to immediately stop issuing Subscriber
    certificates that have an ECDSA P-256 key."
  - The root store is shared by "Apple operating systems and applications
    (such as Safari and Mail)".
- **Doesn't say:** why; which OS versions enforce it; anything about roots a
  user, MDM profile or enterprise installs (the block names only CA
  certificates "currently in the Apple Root Program"); whether certificates
  issued earlier are grandfathered (section 5.1 allows date-based
  constraints, but doesn't apply one here); which CAs are affected.

## Reuters: Google, Mozilla move to ditch P-256 (Raphael Satter, 2026-12-04, updated 2026-12-05)

- **Read:** by the maintenance session from text the user pasted (2026-12-07).
  reuters.com refuses automated fetches.
- **Reports, beyond the two posts above:**
  - NSA, OpenAI and Anthropic still name no algorithm.
  - **Speculation, not fact:**
    - Menezes (Waterloo) and Valsorda (Geomys) point to P-256.
    - Kobeissi (Symbolic Software) thinks a wider elliptic-curve family is
      partially weakened, though not practically broken today.
  - Per CTLogs.dev, as cited by Netwrix's CTO: about half of last month's
    certificates had P-256 keys, and more than 60 CAs use P-256.

## NIST statement on cryptographic security research (2026-12-03): reported, not confirmed

- **Reported by:** the maintenance session, which got it from a web-search
  summary built on secondary blogs and aggregators; it never saw a nist.gov
  page. The only source this session found is CASRAI, also secondary:
  https://casrai.org/news/nist-evaluates-accelerated-post-quantum-cryptography-deprecation-timeline-2026
  (found 2026-12-06).
- **Reportedly says:** NIST reaffirms confidence in its finalized PQC standards
  and "will soon release a revised and more aggressive deprecation timeline
  that emphasizes PQC deployment."
- **Not yet found:** a NIST primary page, or any revised dates. Until NIST
  publishes them, IR 8547's 2030/2035 dates stand. Replace this entry with the
  primary source when one turns up.

## NSA Post-Quantum Cryptography Resource Hub

- **Read:** 2026-12-06, through Chrome, because nsa.gov and media.defense.gov
  refuse automated fetches.
- **URL:** https://www.nsa.gov/Cybersecurity/Post-Quantum-Cryptography-Resource-Hub/
- **Hub page says:** "NSA requires that all new commercial NSS support
  quantum-resistant algorithms by 2027, with legacy systems to be phased out by
  2030." It cites EO 14412 and CNSA 2.0.
- **Documents listed:**

  | Date | Document | Where it lives here |
  |---|---|---|
  | 2026-12-02 | CSA: *Immediate Actions to Push Toward Post-Quantum* | Converted in full: [nsa-immediate-actions.md](nsa-immediate-actions.md) |
  | 2026-11-04 | CSI: *Post-quantum questions to ask your vendors* and its quick-reference list (authored by ASD's ACSC with CISA and NSA) | Summarized: [vendor-questions.md](vendor-questions.md) |
  | 2026-10-13 | CSI: *CNSA 2.0 and Quantum Computing FAQ*, v2.2 | Summarized below |
  | 2023-08-21 | CSI: *Quantum-Readiness: Migration to Post-Quantum Cryptography* (CISA/NSA/NIST) | Not used. It is a 3-page call to build a roadmap, inventory and engage vendors, from before the NIST standards existed. Later documents supersede it. https://media.defense.gov/2023/Aug/21/2003284212/-1/-1/0/CSI-QUANTUM-READINESS.PDF |

- **Articles** (all dated 2026-10-01):
  - *Quantum Cryptographic Solutions are Limited Compared to Post-Quantum
    Algorithms*: NSA does not recommend quantum key distribution (QKD) or
    quantum cryptography for NSS. QKD doesn't authenticate the source, needs
    special hardware and trusted relays, has a record of real implementation
    attacks, and is easy to deny service to. PQC is the answer. **If anyone
    proposes QKD, the answer is no.**
  - *Post-Quantum Cryptography: Primer*: an explainer covering lattices (ML-KEM,
    ML-DSA) and hash-based signatures (LMS, suited to long-term hardware roots
    of trust where state can be managed; XMSS). Nothing new.
  - *Post-Quantum Cryptography: A Digital Armor*: adds the term **"Trust Now,
    Forge Later" (TNFL)**, the signature-side counterpart of harvest-now,
    decrypt-later. Signatures and certificates trusted today can be forged once
    the algorithms fall.

### CNSA 2.0 and Quantum Computing FAQ, v2.2 (October 2026): summary

https://media.defense.gov/2022/Sep/07/2003071836/-1/-1/0/CSI_CNSA_2.0__FAQ_v2.2.PDF
(the URL path still says 2022; the content is the October 2026 update)

Binding only on National Security Systems, but its reasoning carries over:

- **Bigger classical keys don't help.** Asked whether larger RSA or ECC sizes
  would do: "No. RSA and ECC are the main algorithms that need to be replaced."
- **NSS dates (CNSSP 15):**
  - CNSA 2.0 required in all new NSS acquisitions from **2027-01-01**;
  - equipment that can't support CNSA 2.0 phased out by **2030-12-31**, which is
    also when NSA expects encryption to be "broadly QR by default";
  - CNSA 2.0 mandatory, giving full quantum resistance, by **2031-12-31**.
  - EO 14412 applies to non-NSS federal **high-value assets and high-impact
    systems**: PQC key establishment by end of 2030, and signatures by end of
    2031 (see the EO 14412 entry).
- **Rollout:** set every component to *prefer* CNSA 2.0, and later to *accept
  only* CNSA 2.0 as products mature.
  - Firmware-update mechanisms "likely cannot be transitioned after purchase":
    buy them quantum-resistant.
  - Cryptographic agility means enough memory and CPU for new algorithms, so the
    move can be a software update.
- **Signatures:**
  - LMS and XMSS (SP 800-208) for firmware and software signing, with LMS
    SHA-256/192 preferred. The multi-tree variants HSS and XMSS^MT are **not**
    allowed.
  - Signing and state management belong in hardware (an HSM), and backups must
    prevent state reuse.
  - **SLH-DSA is not part of CNSA**, though NIST approves it.
  - ML-DSA is approved for all signing, and suits software signing that needs
    more signatures than one LMS/XMSS key allows, or that is distributed.
  - HashML-DSA (pre-hash) is not allowed. FN-DSA (Falcon) won't be added: it
    "seems more susceptible to implementation errors."
- **Hybrids:**
  - NSA "will not require" hybrids. It warns that they add complexity, interop
    problems and a second transition later, and that "something marketed as
    hybrid or composite does not necessarily make it quantum resistant."
  - It accepts hybrids where protocol constraints force them. Its example is
    IKEv2, where large ML-KEM-1024 keys don't fit in the unencrypted messages.
- **PKI:**
  - Use a **parallel PKI**, not composite certificates. Stand up new
    PQC-algorithm chains alongside the old, using existing formats, and
    transition as credentials are reissued.
  - Some devices will carry two credentials, one from each chain, during the
    overlap.
  - NSS "should not use novel mechanisms to support multiple algorithms within a
    single certificate."
- **Symmetric:** AES-256 and SHA-384/512 are quantum-resistant. CNSA 2.0's
  symmetric choices are essentially unchanged from CNSA 1.0.
- **Pre-shared keys** can mitigate the threat in some protocols, but are
  complex. NSA says to consult it for long-lived or low-power systems.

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
- **Refers to:** the NSA advisory *"Immediate Actions to Push Toward
  Post-Quantum"*, now converted in full in
  [nsa-immediate-actions.md](nsa-immediate-actions.md).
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

- **Its deprecation dates are superseded** by NIST's transitions page
  (2026-12-30, above). The rest (approved algorithms, hybrids, priorities)
  still stands.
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
