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

10. **Pods mount service-account tokens they never use.**
    - The default is `automountServiceAccountToken: true`. A mounted token lets
      the pod reach the API server, and the issuer's JWKS (the signing public
      key) is often readable by `system:serviceaccounts`.
    - Set `automountServiceAccountToken: false` on app workloads with no RBAC
      and no API calls.
    - Keep tokens for controllers, operators, cert-manager, gateways, CSI
      drivers and log agents.
    - Check **running pods**, not just manifests.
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

## F. Already fine: exclude these from the work list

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
