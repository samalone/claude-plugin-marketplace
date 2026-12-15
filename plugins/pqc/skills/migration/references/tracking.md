# Tracking what you can't update yet

Read this when a migration is blocked on something outside the project: a
library without PQC, a base image on an old OpenSSL, a provider or CA that
doesn't offer PQC. A blocked item must be **tracked, never just noted**. This
is decision D-3: **Vigilant comes first, for what it can see; Claude Duet
takes the rest.** Since 2026-12-08 Vigilant sees some PQC milestones itself.

## What Vigilant can and can't do

*(from maintenance, vigilant main 1dda398, released 2026-12-08)*

- **It tracks, across registered GitHub projects, every few hours:**
  - vulnerabilities in lockfile dependencies (osv-scanner) and container images
    (trivy, in comprehensive mode, so OS-package Go binaries count);
  - repository-only GitHub advisories, published only in a repo's security tab
    and so missed by osv-scanner and Dependabot, matched against branch or
    revision pins (vigilant-316);
  - end of life and "outdated" patch levels (endoflife.date), including
    `components` declared as `product@version` for things no scanner sees;
  - staleness of third-party apt repositories;
  - stale pins on images another registered project builds;
  - redeploys needed when a cluster runs an old digest.
- **PQC features it now sees** (new 2026-12-08):
  - **TLS endpoint probes** (vigilant-79b, f7p): for hosts registered with
    `--tls-endpoint` (someone else's) or `--tls-served` (ours), plus cluster
    API servers, it records the negotiated group (`X25519MLKEM768` or
    classical), the TLS version and the certificate key and expiry. It
    **alerts when a vendor turns the hybrid on, or regresses.**
  - **TLS-library minimums in images** (vigilant-kr9): it flags images whose
    TLS stack can't do the hybrid: OpenSSL before 3.5, a Go binary built before
    1.24 (per binary, OS-package binaries included), swift-nio-ssl before
    2.37.1. Declaring `--builds <image>` softens the wording where a bundled
    stack (swift-nio-ssl 2.37.1+, BoringSSL) is hybrid by default.
  - **Named checks** (vigilant-e9l, ua9): `--check credentials:<file>` (expiry
    warnings 14 days ahead, from a credentials inventory), `macos-openssh`,
    `github-ssh-hostkey`.
  - **SSH servers** (vigilant-pzp, from 2026-12-15): the negotiated key
    exchange and whether `server-sig-algs` accepts ML-DSA user keys, probed
    without logging in.
- **It doesn't track:** TLS between pods inside a cluster, token hygiene (vigilant-7nw, filed
  only), or a library *gaining* a PQC feature in a release. That last one, and
  anything not reachable as an endpoint, image or declared component, still
  goes to Duet.

## Facts this skill shares with Vigilant

This skill owns the crypto-landscape knowledge; Vigilant owns the checks and
their tables (the user's design, 2026-12-07). A fact that a Vigilant check
mirrors is tagged here, for example **[vigilant: kr9]**. Each Vigilant table row
cites the pqc version and section, the date and the primary source.

- **When a tagged fact changes**, the skill's maintainer tells the
  `maintenance` session, which files a bead and forwards it to vigilant. The
  user approves the change there.
- **When Vigilant discovers a landscape fact**, it reaches this skill through
  maintenance, like any other finding.

## For each blocked dependency, do both

1. **Vigilant keeps the stopgap safe.** The classical version you're stuck on
   still needs security fixes and an end-of-life warning. Call
   `project_status` with the working directory as `path`.
   - If the project isn't registered, or the dependency isn't covered, propose
     a `register_project` call to me, covering whichever applies: `images`,
     `kustomize`, `builds`, `components` such as `"openssl@3.0"`, `apt_repos`.
   - Ask me for `tier` and `deployed`; don't guess them. Then run
     `scan_project`.
   - `record_resolution` with `waiting-upstream` applies only to an existing
     finding in someone else's image. Use it only with a reason I agree to.
   - If the Vigilant MCP tools aren't available in this session, say so.
2. **Watch for the PQC milestone.**
   - **If Vigilant can see it**, ask me to register it: a vendor endpoint as
     `--tls-endpoint`, one of ours as `--tls-served`, an image whose TLS
     library is too old (kr9 flags it once the image is registered). Vigilant
     then alerts when the hybrid appears.
   - **Otherwise, Claude Duet.** Ask me to add a monitor; you can't add it
     yourself. Give me a ready-to-paste request:

     ```text
     Monitor request (from <project>, <date>)
     Watch:      <library / service / CA / platform> for <the specific capability,
                 e.g. "ML-KEM / X25519MLKEM768 in TLS">
     Where:      <release notes, changelog, roadmap or status URL>
     Fires when: <the observable condition, e.g. "a release whose notes mention ML-KEM">
     Unblocks:   <project> — <file or component> — <what we will change>
     Until then: <stopgap in place; Vigilant coverage: yes/no>
     ```

## What usually goes to Duet

- every PQC capability milestone, including OpenSSL, BoringSSL, Go, .NET,
  CryptoKit and Python `cryptography` releases treated as features;
- SaaS/API providers, CDNs, cloud load balancers and managed databases,
  **except** what a Vigilant TLS endpoint probe can see (an HTTPS endpoint's
  negotiated group): register that with Vigilant instead;
- CAs and the WebPKI (for example PQC certificates from Let's Encrypt);
- crypto the cluster provider controls (cluster CA, token-signing keys);
- OS and browser support, and passkey providers;
- HSM/KMS vendors and vendor roadmaps;
- dev-machine tooling and mobile runtime platforms;
- anything not in a registered repo's lockfiles, images, clusters or declared
  components.

In an audit report, give each blocked item its tracking status: Vigilant
(which finding, component, endpoint or check), Duet (request given to me), or untracked, with
the reason.
