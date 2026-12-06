# Audit checklist: findings from real projects

Each item is something an audit of one of my projects actually found,
generalized so other projects can check for it. Every item names the project
and date it came from. Add new items, with provenance, as audits report them,
and mark an item **seen again in <project>** when it repeats.

The order follows the policy: **key exchange first** (harvest now, decrypt
later), then signatures and certificates (forging one needs a live attack).
The preference is hybrid `X25519MLKEM768`, which stays secure if either half
holds.

---

## A. Inbound TLS (servers we run)

1. **The edge offers no hybrid group, even though it could.** *(ess-kubernetes,
   2026-12-06)*
   - Envoy / Envoy Gateway picked X25519 even when the client offered
     `X25519MLKEM768`. Envoy 1.39's default curves are X25519 and P-256.
     *(seen again in propercourse)*
   - Look for the same gap in nginx, HAProxy, Caddy, cloud load balancers and
     CDNs.
   - Fix: list the groups explicitly. For Envoy Gateway that is
     `ClientTrafficPolicy` `spec.tls.ecdhCurves: [X25519MLKEM768, X25519, P-256]`.
   - Check **every public hostname**; don't assume one ingress setting covers
     them all. Probe with the commands in "Probing on the wire" below.
   - Also check the legs that aren't public: CDN to origin (often opt-in),
     internal service-to-service TLS, and outbound clients. *(seen again in
     maintenance)*
2. **TLS 1.2 is still allowed.** Hybrid key exchange exists only in TLS 1.3, so
   1.2 clients stay classical. Whether to require 1.3 depends on how old the
   client devices are: it's a decision, so ask me (see "Dropping classical
   fallbacks" in decisions.md). *(ess-kubernetes)*
3. **Nobody knows how many clients actually get PQ.** Add the TLS version, and
   the negotiated group if the proxy exposes it, to access logs **before**
   deciding item 2. *(ess-kubernetes)*
4. **The certificate is RSA or ECDSA** (often RSA-2048). *(seen again in
   maintenance: inventory key type, expiry and renewal automation, since this
   is about agility, not an immediate swap; seen again in propercourse)*
   - **Make sure renewal also rotates the private key**, so a key that is ever
     recovered ages out at the next renewal. In cert-manager that is
     `privateKey.rotationPolicy: Always`, which is the default only from 1.18:
     check older installs. *(propercourse, 2026-12-06)* No browser-trusted PQ certificates exist
   yet, so defer this. **Don't switch RSA to ECDSA on speculation** while the
   affected algorithms are unnamed. Short-lived ACME certificates make a later
   switch quick. *(ess-kubernetes)*

## B. Outbound TLS (our code as the client)

5. **The app runtime links an old TLS library.** OpenSSL before 3.5 has no
   ML-KEM. Seen in *(ess-kubernetes)*:
   - PHP images on OpenSSL 3.0;
   - Swift on Linux, where URLSession goes through libcurl and the system
     OpenSSL (Ubuntu 24.04 ships 3.0.13).

   The usual fix is a newer base image. Track the wait in Vigilant and Duet
   (see SKILL.md, "Tracking what you can't update yet").
6. **Go binaries built before Go 1.24** offer only the pre-standard Kyber draft,
   so they fall back to X25519. Distro-packaged Go tools (for example apt's
   `rclone`) are the usual culprits. Install current upstream releases instead.
   *(ess-kubernetes)*
7. **Sidecars and agents make outbound TLS too:** log shippers such as Vector,
   backup tools, metrics agents. Check which TLS stack each one is built on.
   *(ess-kubernetes)*
8. **The third-party upstream doesn't support it yet.** For example,
   `api.stripe.com` offered only X25519 on 2026-12-06. There's nothing to fix
   locally:
   - record it;
   - ask me for a Duet monitor;
   - prioritize by how sensitive the data sent there is.

   *(ess-kubernetes)*

## C. Data at rest and beyond TLS

9. **Backups protected only by TLS plus the provider's encryption at rest.**
   *(ess-kubernetes)*
   - Client-side symmetric encryption (for example `rclone crypt`) is
     unaffected by public-key breaks.
   - The tradeoff is key custody: lose the key, lose every backup. Where the
     key lives is a decision for me.
40. **Data encrypted to public keys** is exposed to harvest-now-decrypt-later
    just as traffic is. Look for:
    - RSA-OAEP and ECIES key wrapping;
    - age/X25519 recipients, including sops files;
    - GPG-encrypted files;
    - envelope encryption whose key-encryption key is asymmetric.

    *(maintenance, 2026-12-06)*
41. **Plaintext services relying on a VPN or overlay for confidentiality.**
    WireGuard and Tailscale use X25519 key exchange, so anything sent in the
    clear inside the tunnel is exposed to harvest-now-decrypt-later. Prefer TLS
    with the hybrid group inside the tunnel for sensitive traffic, or
    WireGuard's pre-shared-key option where you control both peers.
    *(maintenance)*

## D. Kubernetes credentials

Service-account tokens are RSA-signed (RS256) by default. These items reduce
exposure; they don't migrate the crypto. *(ess-kubernetes)*

10. **Pods mount service-account tokens they never use.** *(ess-kubernetes;
    seen again in registrar)*
    - The default is `automountServiceAccountToken: true`. A mounted token lets
      the pod reach the API server, and the issuer's JWKS (the signing public
      key) is often readable by `system:serviceaccounts`.
    - Set `automountServiceAccountToken: false` on app workloads with no RBAC
      and no API calls.
    - Keep tokens for controllers, operators, cert-manager, gateways, CSI
      drivers and log agents.
    - Before turning it off, confirm that nothing in the pod reads
      `/var/run/secrets/kubernetes.io/serviceaccount` or calls the API.
      *(registrar)*
    - Check the RBAC bound to each namespace's `default` service account too.
      *(registrar)*
    - Check **running pods**, not just manifests.
    - On managed clusters the issuer's JWKS discovery is often readable by all
      service accounts, so removing tokens also hides the signing key from
      those pods. *(maintenance)*
    - This only reduces exposure, and only so far: with RSA, **any two genuine
      tokens let an attacker recover the public key**. The real fix is a
      signing-key change by the cluster provider, so ask me for a Duet monitor
      on it. *(maintenance)*
11. **Legacy non-expiring token Secrets** (`kubernetes.io/service-account-token`),
    especially copies taken outside the cluster for scanners or CI. Rotate
    them, or move to short-lived `kubectl create token`. Expiry doesn't help
    against a broken signing key, but it ends "a leaked copy works forever".
    *(seen again in maintenance)*
12. **A static, never-expiring cluster-admin credential** (for example LKE's
    `lke-admin` kubeconfig). Regenerating it is cleanup, not a fix.
    **Inventory its copies first:**
    - kubeconfigs on the `KUBECONFIG` path;
    - stray copies in Downloads;
    - AI-agent session logs;
    - CI secrets and GitHub Actions secrets;
    - deploy scripts and tools that bootstrap from it;
    - other machines;
    - `KUBECONFIG` set in shell profiles, where one file can quietly feed every
      repo's scripts; password managers; monitoring tools *(propercourse)*.

    While inventorying, delete or fix stale scripts and configs that point at
    the credential, or at resources that no longer exist. *(propercourse)*

    A reset often just issues another non-expiring token. *(seen again in
    maintenance)*
13. **The API server is reachable from the whole internet** (the LKE ACL is
    disabled). An allow-list conflicts with laptops that roam unless traffic
    leaves from a fixed address (for example a Tailscale exit node). This is a
    decision for me. *(seen again in maintenance and propercourse)*
    - While the provider can't change the underlying keys, restricting source
      IPs is often **the strongest mitigation within our own control**: it
      limits who can use a forged credential. *(propercourse)*
    - Before enabling it, check what else needs access (nodes and kubelets, CI,
      monitoring), and keep a way back in (the provider's CLI or console).
      *(propercourse)*
42. **Crypto the cluster provider controls:** the cluster CA, API serving
    certificates and token-signing keys on managed control planes. These are
    the provider's to rotate, and neither Kubernetes nor the managed providers
    support ML-DSA yet. They go on the watch list (a Duet monitor), not the
    project's task list. *(maintenance; seen again in propercourse, where the
    cluster CA and API server certificates had lifetimes of 7+ years)*

## E. Keys and signing outside TLS

14. **Leftover RSA SSH keys** (`~/.ssh/id_rsa`) still authorized on GitHub,
    cloud providers or servers. Retire unused ones. SSH *key exchange* is often
    already PQ (`mlkem768x25519-sha256`); confirm with `ssh -vv`.
    *(ess-kubernetes; seen again in maintenance)*
    - Cover every SSH use, not just interactive logins: deploy scripts, CI,
      Docker contexts and buildx over SSH, git over SSH, deploy keys, CI keys,
      `authorized_keys`, host key types, and the server's OpenSSH version.
    - **Hybrid PQ SSH keys** (`ssh-mldsa44-ed25519`) need **OpenSSH 10.6 or
      later**, which finalized the name. Keys made with 10.5's `@openssh.com`
      variant would need regenerating. GitHub doesn't accept ML-DSA keys yet,
      for authentication or signing. *(maintenance, 2026-12-06)*
15. **Revisit once the affected algorithms are disclosed:** *(ess-kubernetes)*
    - certificate key type;
    - the edge's classical fallback group (X25519 vs P-256);
    - SSH host and user keys;
    - DKIM keys.
43. **Signing and supply chain:**
    - git commit and tag signing policy;
    - release artifact signing;
    - container image signing (cosign keys are usually ECDSA);
    - package signing.

    Signatures made and recorded before a break keep their value (for example
    GitHub's push-time verification record), so **sign now** wherever
    tamper-evidence matters, and plan the move to hybrid keys when the
    platforms accept them. *(maintenance)*
44. **SHA-1 in git object IDs.** Low priority. Nothing announced implicates it,
    and quantum attacks barely weaken hashes. Note it; don't chase it.
    *(maintenance)*

## F. Passkeys / WebAuthn

*(registrar, 2026-12-06)* Passkeys are classical today (no authenticator does
ML-DSA yet). The work now is removing legacy algorithms and getting ready for
agility.

16. **The library's default algorithm list includes weak legacy entries.** A
    server that advertises its WebAuthn library's defaults in
    `pubKeyCredParams` inherits whatever is in them; registrar's included
    **RS1** (RSA with SHA-1, COSE −65535). Set the list explicitly.
17. **Inventory stored credentials before dropping an algorithm.** *(registrar;
    seen again in swift-webauthn, which applies it to stored tokens too)*
    - The algorithm usually isn't a column. It sits inside the stored COSE
      public key, at CBOR map label 3.
    - Decode a key prefix to audit it. For example `pQECAyYg…` decodes to
      `A5 01 02 03 26`: kty 2 (EC2), alg −7 (ES256).
    - Common values: −7 ES256, −8 EdDSA, −257 RS256, −65535 RS1.
    - Gotcha: keys are often stored as **unpadded base64url**, which SQL
      `FROM_BASE64` returns as NULL. Decode in code, or pad and translate
      first.
18. **Nothing records which algorithm was used.** *(seen again in
    swift-webauthn: results must expose the algorithm, so apps can record "PQ
    session", require step-up and show users which keys are PQ)* Without a per-credential or
    per-session record, the app can't enforce a policy such as "admins must
    use a quantum-resistant algorithm." When you add one, take the algorithm
    from **signature verification**. Don't use credential metadata the client
    declared; under `none` attestation it is unverified.
19. **No algorithm agility.** *(seen again in swift-webauthn: policy must be
    settable per call or per account, so admins move first)*
    - Can the app restrict allowed algorithms per ceremony or per role?
    - Can its library take ML-DSA once authenticators support it?
    - Usually the library has to change first. Track that wait in Vigilant and
      Duet.
20. **Client code that edits the algorithm list.** Look in browser or app code
    that builds WebAuthn requests for hard-coded, filtered or reordered lists.
    Passing the server's list through untouched is the good case.
21. **Switches over algorithm enums.** *(registrar; swift-webauthn)* Two
    rules, depending on what the switch does:
    - **Classifying** (is this algorithm quantum-resistant? deprecated?): make
      the switch exhaustive with **no default branch**, so a new algorithm
      fails the build until someone decides how to classify it.
    - **Handling** an enum from a library you don't control, which may gain
      cases: treat unknown values as **reject**, never as a silent fall-through
      to some other algorithm's code path.
      Where the language has a "future cases" catch-all, use it: for example
      Swift's `@unknown default: reject`, rather than a plain `default`. It
      still rejects at runtime, and the compiler warns when the library adds a
      case, so classifying it still gets a human decision. Where the language
      has nothing like that, use a plain `default` that rejects, plus a test
      that lists every currently known algorithm explicitly. *(swift-webauthn,
      confirmed 2026-12-06)*
22. **No end-to-end ceremony tests.** Unit tests rarely run a real
    registration or assertion. After any crypto library change, the real check
    is a manual sign-in with an **existing** credential and with a **newly
    registered** one.
    - Gotcha: some password managers (1Password) keep one passkey per account
      per site, so registering a new one replaces the old one.
23. **Check the RP ID and origin before calling a failure a crypto
    regression.** Passkeys are bound to their RP ID, so a test from the wrong
    hostname fails in a way that looks like breakage.

39. **Signers have to move first.** *(swift-webauthn)* A verifier can't go PQ
    until its producers do: authenticators and passkey providers, IdPs,
    clients. Plan for:
    - several credentials per user;
    - re-enrollment flows;
    - account recovery, which becomes the real security boundary the day a
      classical algorithm is switched off.

    Don't enforce PQ-only before producers support it, or users get locked out.

## G. Crypto libraries in the supply chain

24. **A crypto library is tracked on a moving branch, or on a pre-release.**
    - Pin it exactly, to a tag or to a fork we own, so upstream API changes
      (for example credential-ID type changes sitting in open PRs) can't
      arrive through a routine package update.
    - Then every crypto fix becomes an explicit pin bump that gets tested.

    *(registrar)*
25. **Transitive consumers.** Projects that get a crypto library through an
    intermediate package (an auth middleware, say) need that package updated
    too. Find every consumer, not just the direct dependents. Vigilant's
    `find_dependents` helps across projects. *(registrar; seen again in
    swift-webauthn)*
26. **A renamed or redirected repository referenced by both URLs.** Package
    managers treat the two as different packages exporting the same module.
    Settle on one URL everywhere. *(swift-webauthn)*
27. **A crypto library upgrade drags in toolchain bumps:** language-version
    minimums, Docker base images, OS deployment targets. Make them in the same
    change. *(swift-webauthn)*

## H. Code that signs or verifies: algorithm policy

*(swift-webauthn, 2026-12-06)* These come from moving a WebAuthn library to PQ
readiness, but they apply to any code that verifies signatures: JWT and
session tokens, API request signing, webhooks, attestation chains, license
keys, update manifests. SKILL.md's editing procedure points here.

28. **Deprecated classical algorithms still enabled, PQC aside:** SHA-1
    signatures (COSE RS1, JWT `RS1`), MD5, RSA below 2048 bits. They hide in
    default lists. Remove them now.
29. **Default lists built from "everything the library knows"** (`allCases`, a
    registry dump). Every new algorithm, and every weak one, is then advertised
    and accepted automatically. Use **explicit, ordered lists**, and pin the
    default in a test so changing it has to be deliberate.
30. **No algorithm policy at verification time.** *(swift-webauthn; seen again
    in maintenance for app-issued JWTs, webhook signatures, session and API
    tokens and license keys, which should also be short-lived rather than
    non-expiring)*
    - Usually one key signs every token. If its algorithm falls, a couple of
      genuine tokens, or the published public key or JWKS, may be enough to
      forge new ones. *(propercourse)*
    - **HS256 and the other HMAC JWT algorithms are symmetric, so they are not
      affected.** Don't migrate them for PQC reasons. *(propercourse)* The verifier accepts
    whatever algorithm the stored key or token declares: JWT-style "trust the
    `alg` header", or "restrict at registration only". That leaves no kill
    switch for algorithms already in use. Check every verification against an
    **explicit allowed set**.
31. **Policy only global.** Privileged accounts must be able to move to
    stricter rules first. Base privilege decisions on the account, or on the
    algorithm a verified signature actually used. **Never** base them on which
    login path or page was used, or on values the client merely declared.
32. **Empty-list semantics.**
    - An empty allowed set must mean **reject everything**, not "no
      restriction". Test it.
    - An empty *negotiation* list can make the other side fall back to its own
      defaults, which fails open. For example, an empty WebAuthn
      `pubKeyCredParams` makes clients substitute ES256 and RS256.
    - Don't ship a "PQ-only" list until the library actually implements those
      algorithms.
33. **Named policy sets defined by moving targets** ("recommended",
    "default"). A set that shrinks on upgrade locks users out; one that grows
    silently widens what is accepted.
    - Define sets by stable properties ("quantum-resistant", "deprecated"), and
      treat any change to a set as a breaking change.
    - An algorithm stays in a "quantum-resistant" set even after it is
      deprecated, so the useful policy is **quantum-resistant minus
      deprecated**.
34. **Size assumptions.** An ML-DSA-65 public key is 1,952 bytes and a
    signature 3,309 bytes, against 64 bytes for a raw P-256 key and signature.
    Check:
    - fixed-size database columns;
    - request body limits;
    - cookie, header and token size limits;
    - QR codes and URLs that embed keys or signatures.
35. **Wrong-digest verification.** Convenience APIs that hash internally with a
    fixed digest (for example an RSA verify overload that always uses SHA-256)
    silently mismatch the declared algorithm (RS384/512, PS384/512, RS1).
    Fixtures signed through the same convenience API hide the bug, so test each
    algorithm against **independent test vectors**.
36. **API compatibility.**
    - Adding error cases or policy parameters gets flagged by API-breakage
      tools even when it is safe (non-exhaustive enums, defaulted parameters).
    - Changing a default to refuse weak algorithms is a deliberate behaviour
      break: document it in release notes.
37. **Hybrid or composite signatures.** NIST allows dual signatures as long as
    one component is approved, but the identifiers are still settling. Defer
    unless producers already emit them. This is input to the open question in
    decisions.md.
38. **Process for changes to verification code:**
    - mutation-test each new check (remove it and confirm a test fails);
    - run a security review on any branch that touches verification;
    - finish with real end-to-end ceremonies using an existing credential and a
      newly registered one.

## I. Already fine: exclude these from the work list

These negotiated ML-KEM on 2026-12-06 *(ess-kubernetes)*:

- the LKE (Linode Kubernetes Engine) API server;
- Linode Object Storage;
- GitHub SSH;
- Gmail SMTP.

Traffic that stays inside the cluster behind a NetworkPolicy (for example to
MariaDB) is lower priority.

---

## Probing on the wire

Code and config tell you what *should* be negotiated. Probes tell you what
*is*.

**Check the probing client first.** OpenSSL before 3.5 can't offer ML-KEM,
so it gives a false negative: everything looks classical. *(propercourse)*
The negotiated group also appears as "Peer Temp Key" in `s_client` output.

```bash
# TLS: needs a client with OpenSSL 3.5+ (check: openssl version)
openssl s_client -groups X25519MLKEM768:X25519 -connect HOST:443 -servername HOST </dev/null 2>&1 | grep -i 'group'
#   want:   "Negotiated TLS1.3 group: X25519MLKEM768"
openssl s_client -groups X25519MLKEM768 -connect HOST:443 -servername HOST </dev/null
#   offering only the hybrid group should not fail

# SSH key exchange
ssh -vv -o BatchMode=yes HOST true 2>&1 | grep -i 'kex: algorithm'
#   want:   mlkem768x25519-sha256 (or sntrup761x25519-sha512)
```

Probe inbound (every public hostname) **and** outbound (every third-party API
the app calls), and record the date: the results change as providers upgrade.
