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
     `X25519MLKEM768`.
   - Fix: list the groups explicitly. For Envoy Gateway that is
     `ClientTrafficPolicy` `spec.tls.ecdhCurves: [X25519MLKEM768, X25519, P-256]`.
   - Check **every public hostname**; don't assume one ingress setting covers
     them all. Probe with the commands in "Probing on the wire" below.
2. **TLS 1.2 is still allowed.** Hybrid key exchange exists only in TLS 1.3, so
   1.2 clients stay classical. Whether to require 1.3 depends on how old the
   client devices are: it's a decision, so ask me (see "Dropping classical
   fallbacks" in decisions.md). *(ess-kubernetes)*
3. **Nobody knows how many clients actually get PQ.** Add the TLS version, and
   the negotiated group if the proxy exposes it, to access logs **before**
   deciding item 2. *(ess-kubernetes)*
4. **The certificate is RSA or ECDSA.** No browser-trusted PQ certificates exist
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
    - This only reduces exposure. The real fix is a signing-key change by the
      cluster provider, so ask me for a Duet monitor on it.
11. **Legacy non-expiring token Secrets** (`kubernetes.io/service-account-token`),
    especially copies taken outside the cluster for scanners or CI. Rotate
    them, or move to short-lived `kubectl create token`.
12. **A static, never-expiring cluster-admin credential** (for example LKE's
    `lke-admin` kubeconfig). Regenerating it is cleanup, not a fix.
    **Inventory its copies first:**
    - kubeconfigs on the `KUBECONFIG` path;
    - stray copies in Downloads;
    - AI-agent session logs;
    - CI secrets;
    - other machines.
13. **The API server is reachable from the whole internet** (the LKE ACL is
    disabled). An allow-list conflicts with laptops that roam unless traffic
    leaves from a fixed address (for example a Tailscale exit node). This is a
    decision for me.

## E. Keys and signing outside TLS

14. **Leftover RSA SSH keys** (`~/.ssh/id_rsa`) still authorized on GitHub,
    cloud providers or servers. Retire unused ones. SSH *key exchange* is often
    already PQ (`mlkem768x25519-sha256`); confirm with `ssh -vv`.
    *(ess-kubernetes)*
15. **Revisit once the affected algorithms are disclosed:** *(ess-kubernetes)*
    - certificate key type;
    - the edge's classical fallback group (X25519 vs P-256);
    - SSH host and user keys;
    - DKIM keys.

## F. Passkeys / WebAuthn

*(registrar, 2026-12-06)* Passkeys are classical today (no authenticator does
ML-DSA yet). The work now is removing legacy algorithms and getting ready for
agility.

16. **The library's default algorithm list includes weak legacy entries.** A
    server that advertises its WebAuthn library's defaults in
    `pubKeyCredParams` inherits whatever is in them; registrar's included
    **RS1** (RSA with SHA-1, COSE −65535). Set the list explicitly.
17. **Inventory stored credentials before dropping an algorithm.**
    - The algorithm usually isn't a column. It sits inside the stored COSE
      public key, at CBOR map label 3.
    - Decode a key prefix to audit it. For example `pQECAyYg…` decodes to
      `A5 01 02 03 26`: kty 2 (EC2), alg −7 (ES256).
    - Common values: −7 ES256, −8 EdDSA, −257 RS256, −65535 RS1.
    - Gotcha: keys are often stored as **unpadded base64url**, which SQL
      `FROM_BASE64` returns as NULL. Decode in code, or pad and translate
      first.
18. **Nothing records which algorithm was used.** Without a per-credential or
    per-session record, the app can't enforce a policy such as "admins must
    use a quantum-resistant algorithm." When you add one, take the algorithm
    from **signature verification**. Don't use credential metadata the client
    declared; under `none` attestation it is unverified.
19. **No algorithm agility.**
    - Can the app restrict allowed algorithms per ceremony or per role?
    - Can its library take ML-DSA once authenticators support it?
    - Usually the library has to change first. Track that wait in Vigilant and
      Duet.
20. **Client code that edits the algorithm list.** Look in browser or app code
    that builds WebAuthn requests for hard-coded, filtered or reordered lists.
    Passing the server's list through untouched is the good case.
21. **Exhaustive switches over algorithm enums.** These can break, or silently
    mishandle new values, when a library adds PQC identifiers. Give them a safe
    default branch.
22. **No end-to-end ceremony tests.** Unit tests rarely run a real
    registration or assertion. After any crypto library change, the real check
    is a manual sign-in with an **existing** credential and with a **newly
    registered** one.
    - Gotcha: some password managers (1Password) keep one passkey per account
      per site, so registering a new one replaces the old one.
23. **Check the RP ID and origin before calling a failure a crypto
    regression.** Passkeys are bound to their RP ID, so a test from the wrong
    hostname fails in a way that looks like breakage.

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
    `find_dependents` helps across projects. *(registrar)*

## H. Already fine: exclude these from the work list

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
