# Audit procedure

Read this when I ask for a crypto, PQC or public-key audit. It assumes you've
read SKILL.md (background, policy, priorities).

The goal is an **inventory and a triage, not a fix.** The steps follow NSA's
*Immediate Actions* advisory ([nsa-immediate-actions.md](nsa-immediate-actions.md)),
adjusted for my projects: our policy table replaces the CNSA 2.0 strengths.
They were refined by audits of five of my projects.

## Ground rules

- **Read-only until I approve changes.** List secret *names*, never values. A
  broad `kubectl get pods -o json` can dump inline env secrets, so use narrow
  `-o custom-columns` queries.
- **Classify each finding by owner:**
  - this project;
  - another of my projects: hand it to that project's session, and don't edit
    that project from here;
  - shared infrastructure;
  - a vendor: the finding goes on the watch list with a clear "done when"
    condition (see [tracking.md](tracking.md)).
- **Rotations break consumers.** Inventory every consumer of a key, token or
  certificate, then confirm with me before you rotate, reset, apply or
  redeploy anything. Changing a pod spec restarts pods; an admin-token reset
  cuts off every user at once.
- **Verify what's negotiated; don't infer it from versions.** Several projects
  had PQ support in the runtime and didn't use it.

## 1. Inventory (NSA action 1)

Run the scanner over the project:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/pqc-scan.sh" [dir]
```

On Windows, run it from Git Bash. It prints `file:line:text` for every line
matching the plugin's pattern list, with connection-string credentials masked.
**Its output can still contain secrets: never paste it raw into a report, bead
or issue.**
It over-matches on purpose, so read the hits rather than counting them. Then
cover what grep can't see:

- **dependencies:** lockfiles and base images pulling in OpenSSL, BoringSSL,
  `golang.org/x/crypto`, `cryptography`, `jsonwebtoken`, `node-forge`, etc.,
  with their versions;
- **deployment:** ingress, proxy and load-balancer TLS settings, cert-manager
  `Certificate`/`Issuer` key algorithms, Kubernetes TLS secrets and
  service-account tokens, sshd/ssh config, WireGuard or IPsec peers;
- **CI and release:** code signing, notarization, package signing, container
  image signing (cosign/sigstore), signed git commits and tags;
- **identity:** OAuth/OIDC and app-issued token signing, WebAuthn, API and
  webhook signatures;
- **data:** anything encrypted to a public key (sops/age, GPG, RSA-OAEP,
  ECIES), and backups;
- **across projects:** with the Vigilant MCP tools, `find_dependents` (for
  example `openssl`, `libssl3`, `golang.org/x/crypto`) shows which registered
  projects use a crypto package, at which version, and where. It reports
  versions only, so compare them against PQC support yourself;
- **in-house wrapper libraries:** crypto often lives in the organization's own
  packages (for example `<Org>.*` NuGet or npm references), and the app only
  calls wrapper methods, so the app repo can show no crypto at all. List
  those references and scan their source repositories too *(antigen-plus)*;
- **third parties** whose crypto we don't control: CAs, APNs, OAuth providers,
  payment processors, SaaS APIs.

Then work through [checklist.md](checklist.md). It lists what real audits of my
projects found, section by section, and ends with things already known to be
fine. Check signing and verification code against
[signing-rules.md](signing-rules.md).

## 2. Probe on the wire

**On Windows**, first check the machine's own TLS client, which servers' probes
can't show (checklist items 51 and 52). Run each under Windows PowerShell 5.1
**and** pwsh 7:

```powershell
& "$env:CLAUDE_PLUGIN_ROOT\scripts\schannel-probe.ps1"   # does SChannel offer X25519MLKEM768? needs OpenSSL 3.5+
& "$env:CLAUDE_PLUGIN_ROOT\scripts\cng-pqc.ps1"          # which ML-KEM / ML-DSA algorithms CNG has
```

Both are read-only. If `CLAUDE_PLUGIN_ROOT` isn't set in your shell, find the
plugin under `~/.claude/plugins/cache/samalone-plugins/pqc/`.

Config says what *should* happen; a probe shows what does. Use
`openssl s_client -groups X25519MLKEM768:X25519` (OpenSSL 3.5+, or you get a
false negative) against every public hostname **and** every third-party API
the app calls. Use `ssh -vv` for SSH. The exact commands are at the end of
checklist.md. Record the negotiated group and the date.

## 3. Assess

For each finding, record:

- component and location, with version or patch level;
- algorithm;
- **purpose:**
  - signing fails all at once when the algorithm breaks ("trust now, forge
    later");
  - key exchange and encryption are exposed to harvest-now-decrypt-later;
- **which break it depends on:** RSA; EC under 384 bits; P-384 or larger;
  finite-field DH or DSA; pairings. The dates differ by family (D-12), and if
  another is named, the whole audit can be re-triaged in minutes;
- lifetime of the data or trust;
- whether it is internet-facing or widely depended on;
- whether we control both ends, and whether it can be updated after shipping;
- owner (see the ground rules);
- the PQC path, and what blocks it.

## 4. Triage, in NSA's remediation order

**Raise the priority of** shipped clients that pin keys (checklist 46), and of
regulated software with long data retention (checklist 62): both change slowly
and hold data for a long time.

**DSA, DH groups 22 to 24 and pairings come first** (checklist 68, D-12): the
agencies say to mitigate them immediately, whatever their tier.

**A P-256 CA key in a served chain (checklist 65) has a hard date:** it must
be replaced before Chrome's 2027-03-15 cutoff, whatever its tier. Under a
Google Trust Services P-256 intermediate (WE1 to WE5), make sure the next
renewal lands on a P-384 (WE6, the only one Google Public CA offers) or RSA
intermediate: GTS stops issuing
from the P-256 ones by 2027-01-11 and plans to revoke them on 2027-03-15.

1. **TLS** (action 2): move to 1.3 and enable `X25519MLKEM768`, listing the
   groups explicitly. Remove weak curves and DH groups. Where 1.3 is
   impossible, record why.
2. **Roots of trust and CAs** (action 3): any CA or root we run; for providers,
   what they offer.
3. **Certificates, PKI, code signing** (action 4):
   - reissue and re-sign;
   - make sure renewal rotates keys;
   - note who owns each signing process;
   - remove old trust anchors once the new chain is everywhere.
4. **Updates that unlock PQC** (action 5): a library, base image or OS upgrade
   that turns PQC on. After upgrading, set the PQC profile explicitly. An
   explicit `CurvePreferences`, `ssl_ecdh_curve` or `ecdhCurves` that doesn't
   list the hybrid silently turns it off.
5. **Non-upgradable** (action 6): write a mitigation note covering product,
   algorithm, criticality and path (replace, wait for vendor, or isolate).
   Reduce exposure where practical: unmount unused credentials, restrict source
   IPs, segment the network.

Within each step, quick wins with broad reach go first. TLS (step 1) and any other key exchange
fall under the **2027-03-31** deadline; the rest under **2027-06-30** (D-6). A
256-bit curve key with no PQC path by then is swapped to RSA-3072+ or P-384
before **2027-12-31** (D-12).
For public endpoints, keep a classical fallback (P-384, then X25519) and log the negotiated group
before tightening (D-5).

## 5. Anything blocked

Get it tracked as [tracking.md](tracking.md) describes: Vigilant first, then a
Duet monitor request for me. Use [vendor-questions.md](vendor-questions.md) to
say what's known about a vendor's roadmap. Don't contact vendors without asking
me.

## 6. Report

- A table grouped by NSA action, with each finding's purpose, RSA/EC tag and
  owner.
- Then what is blocked and on whom, with each item's tracking status: Vigilant
  (which finding or component), Duet (request given to me), or untracked, with
  the reason.
- In a beads project, offer to file one bead per finding group. Don't file
  them without asking.

## 7. Report back to the skill

Send the maintainer session anything new, as SKILL.md's last section
describes: a new kind of finding for checklist.md (generalized, with the
project named), a library's PQC support, a probed third party, or a pattern
the scanner missed.
