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
- **Which math broke is unknown, so don't bet on one family.** A system that is
  all-RSA and one that is all-elliptic-curve fail under different scenarios.
  Swapping RSA for Ed25519 is a coin flip, not a fix. Hybrids pairing a PQC
  algorithm with a classical one hedge both. For key exchange that is policy
  (D-1). For signatures it's still an open question (decisions.md).
- **Signatures need no recording.** The public keys involved are usually
  already exposed, so once an algorithm breaks, signatures can be forged at
  once, and backdated.
- **2026-12-03, reported but not confirmed:** NIST is said to have announced a
  "revised and more aggressive deprecation timeline" to come. No new dates are
  published; IR 8547's 2030/2035 stands until they are. See sources.md.
- **Not affected:** symmetric cryptography and hashes, meaning AES, ChaCha20,
  SHA-2, SHA-3 and HMAC. Nothing in the disclosures touches them, and NIST IR
  8547 (October 2026) keeps them. Replace anything at the 112-bit level
  (3DES, SHA-224) anyway, because NIST disallows those in 2030.

References, loaded as needed:

- [references/sources.md](references/sources.md): every source, dated, with
  quotes, NIST's tables and a summary of the CNSA 2.0 FAQ.
- [references/decisions.md](references/decisions.md): my decisions and open
  questions.
- [references/nsa-immediate-actions.md](references/nsa-immediate-actions.md):
  NSA's December 2026 advisory in full. The audit procedure below follows it.
- [references/checklist.md](references/checklist.md): things real audits of my
  projects have found, with probe commands. Work through it in every audit.
- [references/vendor-questions.md](references/vendor-questions.md): questions
  for judging whether a library, provider or platform will be PQC-ready.
- [references/platforms.md](references/platforms.md): library and protocol
  support notes.

## Current policy (summary of decisions.md)

| Use | Default for my projects |
|---|---|
| Key exchange (TLS, SSH, HPKE, VPN) | Hybrid **X25519 + ML-KEM-768** (`X25519MLKEM768` in TLS, `mlkem768x25519-sha256` in SSH). Needs **TLS 1.3**: hybrid TLS is specified for 1.3 only (RFC 10024) |
| Signatures, including software and release signing | **ML-DSA-65**. Whether to also sign classically during the transition is still open (see decisions.md). For PKI, NSA's advice is a parallel PQC chain, not composite certificates |
| Long-lived roots of trust, firmware, verifiers that can't be updated | Hash-based. **LMS or XMSS** (single-tree; LMS SHA-256/192 is NSA's preference) when signing state can live in an HSM. **SLH-DSA** (stateless; NIST-approved, not in CNSA) when it can't. Treat as top priority |
| A classical stopgap, where PQC is impossible today | Not decided. NSA's interim choice is CNSA 1.0 (P-384, RSA-3072+, AES-256, SHA-384), which excludes Ed25519 and X25519. See decisions.md |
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
   certificates and internal PKI, SSH user and host keys, WebAuthn. NSA calls
   the threat here "trust now, forge later". There's no harvest window, but
   these need the most coordination.

Within each tier, do the quick wins with the broadest reach first. Moving a TLS
endpoint to 1.3 with the hybrid group is usually just a configuration change,
and NSA puts it right after inventory.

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

   Tell me that the classical algorithm is a stopgap, and get the blocking
   dependency tracked (see the next section).
3. **If the code signs or verifies, follow the algorithm-policy rules** in
   [checklist.md §H](references/checklist.md). In short:
   - explicit, ordered algorithm lists, never "everything the library knows";
   - an allowed set checked at **verification** time, never trusting the
     key's or token's own `alg`;
   - an empty allowed set rejects everything;
   - policy settable per account, with privilege decided only by the algorithm
     a verified signature actually used;
   - switches that classify algorithms are exhaustive, with no default;
   - room for ML-DSA sizes;
   - independent test vectors for each algorithm;
   - finish with mutation tests and a security review.
4. **Don't silently migrate existing crypto as a side effect** of an unrelated
   task. Changing an algorithm breaks interop and stored data. Say what you
   found and, in a beads project, file a bead for it (`discovered-from` the
   current one). Migrate in place only if that is the task.
5. **Check library support; don't recall it.** PQC APIs shipped around and after
   your training cutoff. Read the installed version's docs or headers, or check
   [references/platforms.md](references/platforms.md), before writing calls.
6. **Some things that look like fixes aren't:**
   - larger RSA or ECC keys ("No. RSA and ECC are the main algorithms that need
     to be replaced", per the NSA FAQ);
   - switching between classical curves;
   - quantum key distribution (NSA doesn't recommend it);
   - home-made "hybrid" constructions.
7. **Never write your own PQC primitives.** Use the platform or a maintained
   library. Hybrids use the standardized combiners (TLS/SSH codepoints, HPKE),
   not an ad-hoc concatenation.

## When I ask for an audit

The goal is an inventory and a triage, not a fix. The steps follow NSA's
*Immediate Actions* advisory
([nsa-immediate-actions.md](references/nsa-immediate-actions.md)), adjusted for
my projects: the CNSA 2.0 strengths are replaced by the policy table above.

**Ground rules** (from the maintenance session's cross-project audit):

- **Read-only first.** List secret *names*, never values. A broad
  `kubectl get pods -o json` can dump inline env secrets, so use narrow
  `-o custom-columns` queries.
- **Classify each finding by owner:** this project, another of my projects
  (hand it to that project's session; don't edit it from here), shared
  infrastructure, or a vendor. Vendor-blocked items go on the watch list with
  a clear "done when" condition.
- **Rotations break consumers.** Inventory every consumer of a key, token or
  certificate, then confirm with me before you rotate, reset, apply or
  redeploy anything. Changing a pod spec restarts pods, and an admin-token
  reset cuts off every user at once.
- **Verify what's negotiated; don't infer it from versions.** Several places
  had PQ support in the runtime and didn't use it.

1. **Inventory** (NSA action 1). Run the scanner over the project:

   ```bash
   "${CLAUDE_PLUGIN_ROOT}/scripts/pqc-scan.sh" [dir]
   ```

   It prints `file:line:text` for every line that matches the plugin's pattern
   list. It over-matches on purpose, so read the hits rather than counting them.
   Then cover what grep can't see. NSA's list is TLS, IPsec, SSH,
   PKI/certificates, code signing, Wi-Fi and identity credentials. For my
   projects that means:
   - **dependencies:** lockfiles and base images pulling in OpenSSL, BoringSSL,
     `golang.org/x/crypto`, `cryptography`, `jsonwebtoken`, `node-forge`, etc.,
     with their versions;
   - **deployment:** ingress, nginx and load-balancer TLS settings,
     cert-manager `Certificate`/`Issuer` key algorithms, Kubernetes TLS secrets,
     sshd/ssh config, WireGuard or IPsec peers;
   - **CI and release:** code signing, notarization, package signing, container
     image signing (cosign/sigstore), GPG-signed tags;
   - **identity:** OAuth/OIDC token signing, WebAuthn, API keys signed with
     JWTs;
   - **across projects:** if the Vigilant MCP tools are available, use
     `find_dependents` (for example `openssl`, `libssl3`,
     `golang.org/x/crypto`) to see which registered projects use a crypto
     package, at which version, and where (lockfile or image). It reports
     versions only, so you have to compare them against PQC support yourself;
   - **third parties** whose crypto we don't control (Let's Encrypt, APNs, OAuth
     providers, payment processors, SaaS APIs).
   Then work through [checklist.md](references/checklist.md): inbound TLS,
   outbound TLS, backups, Kubernetes credentials, SSH keys, passkeys/WebAuthn,
   how crypto libraries are pinned, the algorithm policy of code that signs or
   verifies, and its list of things already known to be fine. For each use,
   note whether it is **signing** (fails all at once when the algorithm
   breaks: "trust now, forge later") or **key exchange** (exposed to harvest
   now, decrypt later).
2. **Probe on the wire.** Config says what *should* happen; a probe shows what
   does. Use `openssl s_client -groups X25519MLKEM768:X25519` (OpenSSL 3.5+)
   against every public hostname **and** every third-party API the app calls,
   and `ssh -vv` for SSH. The exact commands are at the end of checklist.md.
   Record the negotiated group and the date.
3. **Assess** each finding, and record:
   - component and location, with version or patch level;
   - algorithm;
   - purpose (key exchange, signature, or encryption);
   - lifetime of the data or trust;
   - **which break it depends on: RSA, EC, or both.** The advisories haven't
     named the weak family, so tag each finding with it. Once they do, the
     whole audit can be re-triaged in minutes. For example, a cluster whose
     only exposure is RSA token signing is barely affected if EC is the weak
     one. *(propercourse)*
   - whether it is internet-facing or widely depended on;
   - whether we control both ends;
   - whether it can be updated after shipping;
   - the PQC path;
   - what blocks it.
4. **Triage into NSA's remediation order:**
   - **TLS** (action 2): move to 1.3 and enable `X25519MLKEM768`. Remove weak
     curves and DH groups. Where 1.3 is impossible, record why.
   - **Roots of trust and CAs** (action 3): any CA or root we run; for
     providers, what they offer.
   - **Certificates, PKI, code signing** (action 4): reissue and re-sign, note
     who owns each signing process, and remove old trust anchors once the new
     chain is everywhere.
   - **Updates that unlock PQC** (action 5): a library, base image or OS
     upgrade that turns PQC on. After upgrading, set the PQC profile explicitly
     rather than trusting defaults, because an explicit `CurvePreferences` or
     `ssl_ecdh_curve` can silently turn the hybrid off.
   - **Non-upgradable** (action 6): write a mitigation note covering product,
     algorithm, criticality and path (replace, wait for vendor, or isolate).
     Isolate where practical.
5. **Anything blocked:** get it tracked, following [Tracking what you can't
   update yet](#tracking-what-you-cant-update-yet). Use
   [vendor-questions.md](references/vendor-questions.md) to say what's known
   about a vendor's roadmap. Don't contact vendors without asking me.
6. **Report** as a table grouped by NSA action, then a short list of what is
   blocked and on whom. In a beads project, offer to file one bead per finding
   group. Don't file them without asking.
7. **Send what's new to the maintainer session** (see below): anything the
   references don't cover yet, such as a library's PQC support, a vendor's
   roadmap, a pattern the scanner missed, or a **new kind of finding** for
   checklist.md, generalized and with the project named.

## Tracking what you can't update yet

When a migration is blocked on something outside the project (a library
without PQC, a base image on an old OpenSSL, a provider or CA that doesn't
offer PQC), it must be tracked, never just noted. This is decision D-3.
**Vigilant comes first, for what it can see. Claude Duet takes the rest.**

**What Vigilant can and can't do** (from the vigilant session, vigilant@66be82e,
2026-12-06):

- **It tracks:**
  - vulnerabilities in lockfile dependencies (osv-scanner) and container images
    (trivy);
  - end of life and "outdated" patch levels (endoflife.date), including
    `components` declared as `product@version` for things no scanner sees;
  - staleness of third-party apt repositories;
  - stale pins on images another registered project builds;
  - redeploys needed when a cluster runs an old digest.
- **It doesn't track features.** It will **not** notice that a library gained
  ML-KEM, or that OpenSSL 3.5 landed in a base image, unless that release
  also fixed a CVE or moved an end-of-life date. There's no "tell me when X
  supports PQC" request, built or planned.

**So, for each blocked dependency, do both of these:**

1. **Vigilant: keep the stopgap safe.** The classical version you're stuck on
   still needs security fixes and an end-of-life warning. Call `project_status`
   with the working directory as `path`.
   - If the project isn't registered, or the dependency isn't covered, propose
     a `register_project` call to me, covering whichever applies: `images`,
     `kustomize`, `builds`, `components` such as `"openssl@3.0"`, `apt_repos`.
   - Ask me for `tier` and `deployed`; don't guess them. Then run
     `scan_project`.
   - `record_resolution` with `waiting-upstream` applies only to an existing
     finding in someone else's image. Use it only with a reason I agree to.
   - If the Vigilant MCP tools aren't available in this session, say so.
2. **Claude Duet: watch for the PQC milestone.** Vigilant can't see it, so ask
   me to add a monitor in Claude Duet. You can't add it yourself. Give me a
   ready-to-paste request:

   ```text
   Monitor request (from <project>, <date>)
   Watch:      <library / service / CA / platform> for <the specific capability,
               e.g. "ML-KEM / X25519MLKEM768 in TLS">
   Where:      <release notes, changelog, roadmap or status URL>
   Fires when: <the observable condition, e.g. "a release whose notes mention ML-KEM">
   Unblocks:   <project> — <file or component> — <what we will change>
   Until then: <stopgap in place; Vigilant coverage: yes/no>
   ```

**What usually goes to Duet:** every PQC capability milestone, including
OpenSSL, BoringSSL, Go, .NET, CryptoKit and Python `cryptography` releases
treated as features; SaaS/API providers, CDNs, cloud load balancers and managed
databases; CAs and the WebPKI (for example PQC certificates from Let's
Encrypt); OS and browser support; HSM/KMS vendors; vendor roadmaps; dev-machine
tooling; mobile runtime platforms; anything not in a registered repo's
lockfiles, images, clusters or declared components.

In the audit report, give each blocked item its tracking status: Vigilant
(registered, and which finding or component), Duet (request given to me), or
untracked, with the reason.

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
