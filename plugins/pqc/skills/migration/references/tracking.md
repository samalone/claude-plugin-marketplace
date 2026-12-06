# Tracking what you can't update yet

Read this when a migration is blocked on something outside the project: a
library without PQC, a base image on an old OpenSSL, a provider or CA that
doesn't offer PQC. A blocked item must be **tracked, never just noted**. This
is decision D-3: **Vigilant comes first, for what it can see; Claude Duet
takes the rest.**

## What Vigilant can and can't do

*(from the vigilant session, vigilant@66be82e, 2026-12-06)*

- **It tracks:**
  - vulnerabilities in lockfile dependencies (osv-scanner) and container images
    (trivy);
  - end of life and "outdated" patch levels (endoflife.date), including
    `components` declared as `product@version` for things no scanner sees;
  - staleness of third-party apt repositories;
  - stale pins on images another registered project builds;
  - redeploys needed when a cluster runs an old digest.
- **It doesn't track features.** It will **not** notice that a library gained
  ML-KEM, or that OpenSSL 3.5 landed in a base image, unless that release also
  fixed a CVE or moved an end-of-life date. There's no "tell me when X supports
  PQC" request, built or planned.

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
2. **Claude Duet watches for the PQC milestone.** Vigilant can't see it, so ask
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

## What usually goes to Duet

- every PQC capability milestone, including OpenSSL, BoringSSL, Go, .NET,
  CryptoKit and Python `cryptography` releases treated as features;
- SaaS/API providers, CDNs, cloud load balancers and managed databases;
- CAs and the WebPKI (for example PQC certificates from Let's Encrypt);
- crypto the cluster provider controls (cluster CA, token-signing keys);
- OS and browser support, and passkey providers;
- HSM/KMS vendors and vendor roadmaps;
- dev-machine tooling and mobile runtime platforms;
- anything not in a registered repo's lockfiles, images, clusters or declared
  components.

In an audit report, give each blocked item its tracking status: Vigilant
(which finding or component), Duet (request given to me), or untracked, with
the reason.
