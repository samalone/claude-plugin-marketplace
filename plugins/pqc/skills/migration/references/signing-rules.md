# Rules for code that signs or verifies

Read this before editing any code that **verifies or produces signatures**:
JWT and session tokens, API request signing, webhooks, WebAuthn, attestation
chains, license keys, update manifests. Most rules came from moving a WebAuthn
library (swift-webauthn) to PQ readiness, and were confirmed by other audits.
Item numbers continue the audit checklist's numbering (checklist.md), so a
finding can cite "item 30" from either file.

*(swift-webauthn, 2026-12-06, unless marked otherwise)*

Also see checklist.md item 21: switches that classify algorithms have no
default branch, and code that handles an algorithm enum from a library rejects
unknown values (with `@unknown default` where the language has one).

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
    `alg` header", or "restrict at registration only". (In .NET, jose-jwt's
    `JWT.Decode(token, key)` without its algorithm argument; checklist item
    56.) That leaves no kill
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
    one component is approved, but the identifiers are still settling.
    **Policy (D-7):** use a hybrid only where a standard one exists (such as
    OpenSSH's `ssh-mldsa44-ed25519`); otherwise sign with ML-DSA alone in a
    parallel chain. No home-made composites.
38. **Process for changes to verification code:**
    - mutation-test each new check (remove it and confirm a test fails);
    - run a security review on any branch that touches verification;
    - finish with real end-to-end ceremonies using an existing credential and a
      newly registered one.
