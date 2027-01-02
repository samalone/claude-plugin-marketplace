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
     `ClientTrafficPolicy` `spec.tls.ecdhCurves: [X25519MLKEM768, P-384,
     X25519]`, plus P-256 last only if old clients need it. P-384 goes before
     X25519 since D-12; an endpoint set up earlier with X25519 second needs
     reordering. The same four groups in the older order (X25519 before
     P-384) were verified on the wire with Envoy Gateway 1.9.4: the hybrid is
     negotiated, and X25519, P-384, P-256 and TLS 1.2 are still accepted. *(ess-kubernetes, 2026-12-07)*
   - Check **every public hostname**; don't assume one ingress setting covers
     them all. Probe with the commands in "Probing on the wire" below.
   - Also check the legs that aren't public: CDN to origin (often opt-in),
     internal service-to-service TLS, and outbound clients. *(seen again in
     maintenance)*
2. **TLS 1.2 is still allowed.** Hybrid key exchange exists only in TLS 1.3, so
   1.2 clients stay classical. Policy (D-5): require 1.3 where we control every
   client; on public endpoints, log first (item 3) and decide per endpoint
   with me. *(ess-kubernetes)*
3. **Nobody knows how many clients actually get PQ.** Add the TLS version, and
   the negotiated group if the proxy exposes it, to access logs **before**
   deciding item 2. *(ess-kubernetes)*
   - In Envoy, use the access-log operators `%DOWNSTREAM_TLS_VERSION%` and
     `%DOWNSTREAM_TLS_CIPHER%`. *(ess-kubernetes, 2026-12-07)*
4. **The certificate is RSA or ECDSA** (often RSA-2048). *(seen again in
   maintenance: inventory key type, expiry and renewal automation, since this
   is about agility, not an immediate swap; seen again in propercourse)*
   - No browser-trusted PQ certificates exist yet, so defer the PQ move.
     Short-lived ACME certificates make a later switch quick.
     *(ess-kubernetes)*
   - **Don't switch RSA to ECDSA, or ECDSA to RSA, on speculation** (D-4).
     The exceptions: P-256 (item 65; NIST disallows it after 2027-12-31), and
     an ECDSA ACME leaf key, which moves to RSA-3072 at its next renewal where
     that's cheap (D-10, D-12). A **new**
     certificate is RSA-3072+ (D-10).
   - **Make sure renewal also rotates the private key**, so a key that is ever
     recovered ages out at the next renewal. In cert-manager that is
     `privateKey.rotationPolicy: Always`, which is the default only from 1.18:
     check older installs. *(propercourse, 2026-12-06)*
65. **P-256 in the certificate chain.** *(Chrome and Mozilla, 2026-12-03;
    Mozilla date, 2026-12-10; D-9)*
    Vigilant's TLS probes record the certificate key [vigilant: 79b].
    - **A CA key (intermediate, root or cross-certificate) on P-256 is a hard
      deadline:** Chrome 164+ blocks such chains from **00:00 UTC on
      2027-03-15**, and **nothing is grandfathered**: a certificate issued
      before the date stops working on it. A 90-day certificate from a P-256
      CA issued on or after **2026-12-15** fails before it expires. Chrome
      says the date may move earlier with less notice than usual (sources.md,
      Chrome Root Program notice). **Windows is earlier for roots:** Microsoft
      removes trust in P-256 *roots* from the Windows root store on
      **2027-02-23**, which reaches every client on that store (SChannel,
      .NET, WinHTTP), not just browsers. What Windows does with a P-256
      intermediate under another root isn't stated. Edge and WebView2 follow
      Chrome's rule and date (sources.md, Microsoft). **Firefox distrusts
      P-256 roots and intermediates on the same day, 2027-03-15**; leaf keys
      are exempt. Mozilla doesn't say whether certificates issued earlier
      are grandfathered, so treat them as not (sources.md, Mozilla
      dev-security-policy). **Apple blocks every P-256 CA certificate in its
      root program on 2027-03-15 too, for every trust purpose** (TLS,
      S/MIME, client authentication, time stamping), so a P-256 CA behind a
      client or S/MIME certificate counts as well, not only served TLS
      chains (sources.md, Apple Root Program). Check each served
      chain, for example with
      `openssl s_client -connect host:443 -showcerts </dev/null` and then
      `openssl x509 -noout -text`, reading each issuer's
      `Public-Key`/`ASN1 OID`.
    - **The deadline is for publicly trusted CAs.** Chrome's block covers
      only chains to "a root in the Chrome Root Store", and Chrome "will not
      block P-256 root or intermediate CAs in locally trusted private PKIs as
      a part of this change" (blog update, 2026-12-11). Apple blocks CA
      certificates "currently in the Apple Root Program", Mozilla speaks of
      "publicly trusted certificate chains", and Microsoft of roots in its
      Trusted Root Program; none of those three mentions roots a user, MDM
      profile or enterprise installs. So a **private CA** (a cluster CA
      behind kubeconfig client certificates, Tailscale, in-cluster mTLS)
      isn't on this deadline. A P-256 private CA falls under D-9 instead:
      don't create one in new work.
    - **Google Trust Services WE1 and WE2 are P-256 intermediates**
      (verified on the wire 2026-12-08: givebutter.com chains through WE1,
      www.google.com through WE2, both under GTS Root R4 (P-384), both valid
      until 2029-02-20). *(reported by vigilant via maintenance, 2026-12-08)*
      **Google gets no exemption: GTS is retiring them itself.** Its notices
      name no intermediate, but cover every GTS P-256 one (sources.md, Google
      Trust Services). *(via Duet, 2026-12-12)* Its transition plan in
      Mozilla bug 2104141 names them: **WE1 to WE5**, all P-256 (WE1 to WE4
      under GTS Root R4, WE5 under R3). *(via Duet, 2026-12-18)*
      - **The schedule** (bug 2104141, 2026-12-14): new **P-384**
        intermediates **WE6 to WE9** (under GTS Root R4) replace WE1 to WE4,
        and **WE10** (under R3) replaces WE5. Their certificates were due on
        2026-12-15, to become "the default issuers on or around 2026-12-18",
        with "production deployment ... in late December 2026". **WE6 is
        now the default:** GTS's 2026-12-18 update says the P-384
        intermediates "are now the default for ECDSA chains in production",
        with WE6 replacing WE1 for Google Public CA. *(via Duet,
        2026-12-21)* Google Public CA's ACME offers only **WE6** (ECDSA) and
        **WR6** (RSA); WE7 to WE9 and WR7 to WR9 serve Google's own sites,
        and WE10 sits under GTS Root R3. Issuance
        from WE1 to WE5 stops "no later than 2027-01-11" (the same comment's
        burndown table says 2027-01-14; plan for the earlier date).
        Revocation is planned for **2027-03-15**, and GTS counts no
        certificate under them valid past that date.
      - **Make sure the next renewal leaves WE1 to WE5,** and check the
        served chain afterwards. A certificate under them expires before
        2027-03-15 anyway (60 days from a 2027-01-11 stop at most), so the
        risk is a renewal that fails or lands on a P-256 intermediate again,
        not the old certificate itself. Renewing early, once GTS's new
        intermediates are the default, settles it. GTS doesn't say which
        clients reject a certificate once its intermediate is revoked: treat
        2027-03-15 as the day anything left stops working.
      - **The GlobalSign cross-signs go.** WE1 to WE4 are also cross-signed
        under GlobalSign ECC Root CA - R4, a P-256 root; GTS won't replace
        those cross-signs and will discontinue that root, and since
        2026-12-18 it no longer distributes chains up to it. A chain that
        reaches GTS through GlobalSign R4 rather than GTS Root R4 must stop
        doing so, and an ACME client must not expect one. The new default
        chain is leaf ← WE6 ← GTS Root R4 ← GlobalSign Root CA (R1, an
        RSA-2048 cross-sign), with leaf ← WE6 ← GTS Root R4 as the alternate.
        Both are fine under Chrome's rule.
      - **SHA-384 signatures:** WE6 and WR6 sign with `ecdsa-with-SHA384`
        and `sha384WithRSAEncryption`. GTS asks subscribers to confirm their
        servers, load balancers, middleboxes and clients accept both.
      - **Their ECDSA certificates are capped at 60 days, not 90,** due
        "before December 12, 2026". An ACME order that asks for more than
        60 days is rejected, so remove any explicit 90-day request (in
        cert-manager, `duration` reaches the CA only with the issuer's
        `enableDurationFeature` [model]). A renewal timer sized for 90-day
        certificates, such as a fixed 60 days, now fires at expiry: renew
        from the certificate's real validity, with ARI or at about day 40.
        Not seen on the wire yet: on 2026-12-12 givebutter.com's WE1
        certificate, issued 2026-12-07, still ran 90 days.
      - **Two ways off.** For Google Public CA, "RSA remains the overall
        default issuer"; an ECDSA (WE6) chain is requested by adding
        `?chain_attributes=ecc` to the ACME directory URL
        (`https://dv.acme-v02.api.pki.goog/directory?chain_attributes=ecc`).
        GTS doesn't say what an ECDSA leaf key gets from the plain
        directory, so don't assume the key type picks the intermediate: an
        ECDSA setup that wants an ECDSA chain sets the parameter, and checks
        the served chain either way. D-10 still prefers an **RSA-3072 leaf
        key** at renewal: GTS's RSA lifetimes are unchanged and it issues
        for 3072- and 4096-bit leaf keys. Its RSA intermediates WR1 to WR4
        are 2048-bit, which Chrome's rule doesn't touch; GTS replaces "most"
        of them with RSA-4096 ones (WR6 to WR9, under GTS Root R1). **WR6
        becomes Google Public CA's RSA default in January 2027** (no day
        given); request it sooner with `?issuer_tag=wr6`, as GTS encourages
        WR1 subscribers to. Don't pin intermediates either way, and don't
        hardcode WE1 or WR1 as the expected issuer in an ACME client.
      - **An ECDSA pause:** the 2026-12-03 notice said GTS "may temporarily
        stop ECDSA issuance" until P-384+ intermediates exist. The
        transition plan mentions no pause and gives no date for one, nor
        for ECDSA issuance resuming if one happens. A setup that can only
        request ECDSA from GTS may fail to renew during one: watch the
        renewal.
      - Where a platform gets the GTS certificate for you, such as a CDN or a
        managed load balancer [model], you can't change the key type: check
        the served chain, and ask the provider what it will do and when.
    - Other issuers reported as using P-256 intermediates: Amazon Trust Services (most of the
      affected certificates still valid past the date), some Cloudflare,
      ZeroSSL and Sectigo ECC intermediates. Let's Encrypt's ECDSA
      intermediates are P-384, and its RSA chain is unaffected. [secondary
      reports, 2026-12-04..06; verify the actual chain]
    - **Replacing a P-256 CA:** Chrome *recommends* P-384 or RSA-3072+ for
      the new CA key (CNSA 1.0). It's a recommendation, not a requirement, and
      RSA-2048 chains such as Let's Encrypt YR1/YR2 are unaffected.
    - **A P-256 leaf key** under an RSA or P-384 CA keeps working "at this
      time". Chrome has reserved the right to restrict subscriber keys too, at
      short notice. Per D-9 and D-10, change it at the next renewal if
      that's cheap: RSA-3072, or P-384 where RSA isn't practical. Defaults
      to check:
      - cert-manager `privateKey.algorithm: ECDSA` without a `size` (256);
      - Caddy, whose default is a P-256 key;
      - Traefik, certbot and lego `--key-type`;
      - cloud-managed certificates (ACM, GCP).
    - *Observed in maintenance (2026-12-07):* all 16 TLS secrets on the pc and
      ess LKE clusters are RSA-2048 from Let's Encrypt's RSA chain, so they are
      not affected.
      The ess chain, verified 2026-12-07, is all RSA: Let's Encrypt YR2, then
      Root YR, then ISRG Root X1. *(ess-kubernetes)*

## B. Outbound TLS (our code as the client)

5. **The app runtime links an old TLS library.** [vigilant: kr9] OpenSSL before 3.5 has no
   ML-KEM. Seen in *(ess-kubernetes)*:
   - PHP images on OpenSSL 3.0;
   - Swift on Linux, where URLSession goes through libcurl and the system
     OpenSSL (Ubuntu 24.04 ships 3.0.13).
     The fix is a Swift 6.4 image on resolute or trixie, which needs no code
     change (platforms.md). Swift 6.4 brings its own build changes, though:
     the products directory moved, and resource bundles are now `*.bundle`.
     *(registrar, 2026-12-07)*
   - **Swift NIO clients** (AsyncHTTPClient, MySQLNIO, PostgresNIO) use
     swift-nio-ssl's vendored BoringSSL, which offers the hybrid by default
     from **2.37.1**. Check the resolved version in `Package.resolved`, and
     that no explicit `TLSConfiguration.curves` leaves the hybrid out.
     *(ProperCourse; verified against the source, 2026-12-07)*

   **One image can hold several TLS stacks.** Judge each outbound call by
   the client library it actually uses, not by the image's OpenSSL. On a
   noble image with OpenSSL 3.0, Swift's URLSession (libcurl and the system
   OpenSSL) can't offer the hybrid, while AsyncHTTPClient (bundled BoringSSL)
   already does. Go, Rust/rustls and Java also carry their own stacks. A
   scanner that reads only the base image's OpenSSL both over-reports and
   under-reports. And a capable client gains nothing if the far end can't
   do the hybrid, so probe the server too (item 8). *(ProperCourse,
   2026-12-07)*

   **Check the version before planning work:** an image may already ship
   OpenSSL 3.5 or later and need nothing (weasyprint's has 3.5.10).
   *(ess-kubernetes, 2026-12-07)* Otherwise, the usual fix is a newer base
   image. Track the wait in Vigilant and Duet
   (see [tracking.md](tracking.md)).

   **Check the payoff before proposing the upgrade.** First list the outbound
   calls that actually run in production through that library (not test
   code, and not calls you assume exist). Then probe each far end for TLS 1.3
   and `X25519MLKEM768` (item 8). If none of them can negotiate the hybrid,
   the upgrade has no PQ payoff yet: record the far ends as blocked (D-3)
   and keep the upgrade for when one of them moves. ProperCourse nearly moved
   a server's base image for this. Its only production libcurl call went to a
   TLS 1.2-only host, and a provider call it had counted didn't exist in
   production code. *(ProperCourse via maintenance, 2026-12-09)*
   - **Moving to ubuntu:26.04 also swaps coreutils** for uutils (the Rust
     rewrite; 0.10.0 there). Common `date` parsing worked in ess-prune, but
     scripts that rely on GNU-only behaviour (`date -d` relative phrases,
     odd formats, other GNU flags) can change meaning silently. After the
     move, run the image's scripts under the new base, or install GNU
     coreutils explicitly (Ubuntu packages them as an alternative). Debian
     trixie keeps GNU coreutils. *(ess-prune via maintenance, 2026-12-07)*
   - **Legacy PHP 7.4 has a route** that needs no OpenSSL build: move from
     Debian bookworm to **trixie**. Sury publishes PHP 7.4.33 for trixie, and
     trixie ships libssl3t64 3.5.9 and libcurl 8.14.1.
     *(drupal6-docker, 2026-12-07)*
   - **Add a build-time guard** so a base-image regression fails the build,
     for example `RUN openssl version | awk '{split($2,v,"."); exit !(v[1]>3
     || (v[1]==3 && v[2]>=5))}'`, or the same check against the library the
     runtime actually links (`php -r 'echo OPENSSL_VERSION_TEXT;'`).
     *(drupal6-docker)*
6. **Go binaries built before Go 1.24** [vigilant: kr9] offer only the pre-standard Kyber draft,
   so they fall back to X25519. Distro-packaged Go tools (for example apt's
   `rclone`) are the usual culprits. Install current upstream releases instead.
   *(ess-kubernetes)*
   - **Attribute the Go version per binary**, never per image. One image can
     hold several Go binaries built with different toolchains, and scanners
     misattribute them. In ess-backup, a scanner reported Go 1.26, which came
     from kubectl, while the TLS client that mattered (apt rclone 1.60.1) was
     built with go1.23.2. In ess-prune, trivy listed no Go stdlib at all:
     its default "precise" mode skips Go binaries owned by OS packages
     (Vigilant now scans in comprehensive mode, vigilant-kr9).
     Check each TLS client with `go version -m <path>` or `<binary> version`.
     Debian 13 and Ubuntu 24.04 both ship rclone 1.60.1. *(ess-kubernetes,
     2026-12-07)*
   - Fix used in ess-backup (e6b46b9): install upstream's `.deb`, pinned by
     SHA-256. (Gotcha: rclone reads every `RCLONE_*` environment variable as
     a flag, so a Docker `ARG RCLONE_VERSION` breaks `RUN rclone version`.)
   - Upstream rclone v1.76.0 (go1.27.3) negotiates X25519MLKEM768 with Linode
     Object Storage and hc-ping.com; Debian's rclone 1.60.1 doesn't.
     *(ess-prune, 2026-12-07)*
7. **Sidecars and agents make outbound TLS too:** log shippers such as Vector,
   backup tools, metrics agents. Check which TLS stack each one is built on.
   *(ess-kubernetes)*
45. **"The server negotiates the hybrid" doesn't mean our clients get it.** An
    IIS server negotiated `X25519MLKEM768` with `openssl s_client`, while the
    app's own client stack could only do X25519. **Probe from the real client
    stack** as well as from OpenSSL. *(antigen-plus, 2026-12-06)*
46. **Shipped clients that pin server public keys** (desktop and mobile apps,
    agents). Inventory where the key is set, whether it can be replaced in the
    field, and the version spread of the installed base. Old clients force the
    server to keep classical keys and signatures, so treat shipped clients as
    close to priority tier 1. *(antigen-plus)*
8. **The third-party upstream doesn't support it yet.** For example,
   `api.stripe.com` offered only X25519 on 2026-12-06. There's nothing to fix
   locally:
   - record it;
   - ask me for a Duet monitor;
   - prioritize by how sensitive the data sent there is.

   **Probe every hostname the project calls, not just the vendor's main
   domain:** one vendor can differ by host. On 2026-12-07 www.expensify.com
   negotiated the hybrid while integrations.expensify.com did not.
   *(ess-kubernetes; registrar)*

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
47. **A key pair used only as a shared secret.** If the private key goes to
    every party, and only private-key holders ever encrypt to the public key,
    the asymmetric crypto adds nothing. A symmetric AES-256 key wrap removes
    the PQC exposure **without any PQC library**, which matters most on
    runtimes that have none. *(antigen-plus)*
48. **A data key wrapped with RSA and stored in the database itself.** Every
    backup is then a harvest-now copy: on managed platforms that includes
    automated backups, long-term retention (Azure: up to 10 years),
    geo-replicas and exports. Re-wrapping doesn't fix copies already taken, so
    move early when the data is long-lived. *(antigen-plus)*
41. **Plaintext services relying on a VPN or overlay for confidentiality.**
    Plain WireGuard uses X25519 key exchange, so anything sent in the clear
    inside the tunnel is exposed to harvest-now-decrypt-later. Prefer TLS with
    the hybrid group inside the tunnel for sensitive traffic, or WireGuard's
    pre-shared-key option where you control both peers. *(maintenance)*
    - **Tailscale 1.106.3 and later** (2026-12-02) add ML-KEM-768 to the
      WireGuard handshake between peers (Noise IKhfs). Both peers need 1.106+;
      the changelog implies this without saying it. From 1.106.4,
      `tailscale status --verbose` shows `hybrid-pq` (and `--json` reports
      `"Protocol": "wg-v1-ts-pqh-v1"`) for a connection that uses it: check
      each peer, including nodes on old clients, subnet routers and exit
      nodes. [verified 2026-12-08 against the changelog]
    - Reported but **unverified**: Tailscale's coordination connection,
      Tailnet Lock and `tailscale cert` stay classical. The changelog says
      nothing either way. *(maintenance, 2026-12-08)*
    - **A VPN is a PQC fix for a classical-only client only if the tunnel's
      own key exchange is post-quantum.** Otherwise it adds a second classical
      layer, and recorded traffic is still exposed. It also protects only the
      path between the tunnel's endpoints. Azure's managed VPN Gateway doesn't
      qualify (platforms.md). For something like Azure SQL, that leaves a
      self-run PQC endpoint in the VNet (Tailscale 1.106.3+, or IKEv2 with
      ML-KEM) in front of a private endpoint: an **untested** design
      [inference]. *(antigen-plus, 2026-12-31)*
66. **Database connections without TLS at all.** Check, don't assume: the ESS
    production MariaDB reported `have_ssl=DISABLED`, so its in-cluster traffic
    is plaintext. That's a separate finding from PQ key exchange, and comes
    before it. Report it, and decide with me whether the network path
    (cluster network, overlay) is an acceptable boundary. Check
    `SHOW VARIABLES LIKE 'have_ssl'` (MySQL/MariaDB), `SHOW ssl` and
    `pg_stat_ssl` (PostgreSQL), and the client's `sslmode` or `ssl-mode`.
    *(registrar, 2026-12-07)*

## D. Kubernetes credentials

Service-account tokens are RSA-signed (RS256) by default. These items reduce
exposure; they don't migrate the crypto. *(ess-kubernetes)* Upstream
Kubernetes can sign them with ML-DSA from **v1.38.0** (item 42), but only
where the cluster's operator turns on a feature gate and configures an ML-DSA
signing key.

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
    - **Cap the lifetime on the client.** LKE's TokenRequest has no
      server-side maximum (measured), so `kubectl create token` without
      `--duration`, or a client asking for years, gets what it asks for.
      *(ess-kubernetes via maintenance, 2026-12-08)*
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
    the provider's to rotate. They go on the watch list (a Duet monitor), not
    the project's task list.
    - **Upstream Kubernetes v1.38.0 (2026-12-16) added ML-DSA**
      (sources.md, Kubernetes v1.38.0):
      - **Three Beta gates, all off on a stock 1.38 server:**
        `ServiceAccountTokenMLDSA` (ServiceAccount tokens),
        `PodCertificateMLDSA` (pod certificates) and
        `CertificateSigningRequestMLDSA` (CSRs). The changelog says the first
        is "enabled by default" and the release blog says it of the third, but
        they default to true only with `--min-compatibility-version=1.38`, and
        a 1.38 server's default is 1.37. Set
        `--feature-gates=<Gate>=true` or that flag.
        *(found by maintenance in the source; confirmed here with the 1.38.0
        binary, 2027-01-02)*
      - The token gate only allows ML-DSA: tokens stay RSA until the API
        server's signing key is ML-DSA, and with the gate off a server given
        such a key won't start. The JWT/OIDC authenticators also accept
        ML-DSA-signed tokens.
      - kubelet client and server certificates can request ML-DSA keys
        (`clientCertificateKeyAlgorithm`, `serverCertificateKeyAlgorithm`),
        which needs the CSR gate; **the default is still ECDSA P-256**. The
        release blog suggests `ECDSA-P384` for both meanwhile.
      - **ML-DSA client and serving certificates need no gate.** kubectl 1.38.0
        logged in to a stock 1.38.0 API server with an ML-DSA-65 client
        certificate, issued by either an ECDSA or an ML-DSA CA, and an ML-DSA-65
        serving certificate worked. *(reported by maintenance; reproduced here
        2027-01-02 with one API server and etcd over plain HTTP, not a full
        cluster)*
      - **An ML-DSA leaf alone isn't protection.** While a classical CA stays in
        `--client-ca-file`, whoever breaks that CA's key can issue an admin
        certificate, and the server accepts it beside the ML-DSA ones. The
        classical CA has to leave the bundle.
      - kubeadm's `encryptionAlgorithm` accepts ML-DSA-44/65/87 for new
        clusters, but the changelog warns that a default setup using it can
        fail. etcd is one blocker: 3.7.5 is built with Go 1.26 and can't load
        an ML-DSA key (tested 2027-01-02). Don't move a cluster CA to ML-DSA
        yet.
    - **Managed providers (LKE included) haven't moved.** LKE's newest version
      is 1.37, available since 2026-11-02 (Akamai's version page, updated
      2026-12-21, read 2027-01-02). The watch item now is the provider offering
      1.38, turning the gates on *and* switching its token-signing key and
      cluster CA, not Kubernetes itself. On a self-managed cluster, moving the
      kubelet's certificate keys off P-256 is ours to do (D-9).
      *(maintenance; seen again in propercourse, where the cluster CA and API
      server certificates had lifetimes of 7+ years)*
    Vigilant probes cluster API servers' key exchange and certificate
    [vigilant: f7p].
67. **A proxy in front of the API server that terminates TLS.** The Tailscale
    Kubernetes operator's API-server proxy ends kubectl's TLS in the proxy pod
    and starts a new connection, so bearer tokens are in the clear there, and
    the client-facing leg uses the proxy's `ts.net` certificate (reported as
    ECDSA P-256 in Tailscale's PQC docs; **unverified**, and Tailscale's
    operator docs don't state a key type). Prefer IP-level routing (an app
    connector or subnet router), which keeps kubectl's TLS end to end to the
    API server. *(ess-kubernetes, ess-8no.17, via maintenance, 2026-12-08)*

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
15. **Existing 256-bit curve keys, which have an end date (D-12).**
    *(ess-kubernetes; US agencies and NIST, 2026-12-30)* P-256 and Ed25519
    keys go to PQC where it exists. Otherwise they go to RSA-3072+ (else
    P-384) at any cheap rotation, and all before 2027-12-31. Record the PQC
    path and the next natural rotation for each:
    - certificate key type;
    - the edge's classical fallback group (P-384 before X25519, item 1);
    - SSH host and user keys;
    - DKIM keys.
    - **For P-256, look for:**
      ES256 JWTs, `ecdsa-sha2-nistp256` SSH host and user keys, P-256 in TLS
      group lists, cosign and other ECDSA signing keys, Apple Secure Enclave
      and App Attest keys, Android StrongBox and AndroidKeyStore keys, and
      passkeys (ES256). Record where each key is **generated**: only a
      hardware key with no other option is platform-blocked (D-9). A software
      or iCloud-synced P-256 key is ordinary new-work P-256, and a Secure
      Enclave key can move to ML-DSA once the deployment target is OS 26.
    - Passkey public keys are held only by the relying party, so forging an
      assertion needs our database. That makes them less urgent than
      certificates, whose public keys are published. *(maintenance,
      2026-12-07)*
43. **Signing and supply chain:**
    - git commit and tag signing policy;
    - release artifact signing;
    - container image signing (cosign keys are usually ECDSA);
    - package signing.

    Signatures made and recorded before a break keep their value (for example
    GitHub's push-time verification record), so **sign now** wherever
    tamper-evidence matters, and plan the move to hybrid keys when the
    platforms accept them. *(maintenance)*
    - **Upstream releases we verify by a classical signature.** rclone's
      `SHA256SUMS` is PGP-signed with a DSA key and a `Hash: SHA1` header,
      which is classical and weak (DSA is among the "most vulnerable", and NIST
      disallows signing with it: item 68). Pinning the downloaded artifact by SHA-256
      in the Dockerfile doesn't depend on that signature after the pin is
      made, so prefer hash pins, checked once against the signature when you
      update them. Track the upstream's signing scheme (D-3) when the
      signature is the only check. *(ess-backup, 2026-12-07)*
49. **One key used for both signing and encryption** (for example, an RSA key
    that signs API requests and also wraps data keys). Split the roles before
    migrating; the PQC replacements are different algorithms (ML-DSA vs
    ML-KEM). *(antigen-plus)*
50. **Keys stored without an algorithm identifier**, such as .NET
    `<RSAKeyValue>` XML in config, settings defaults, database columns or
    constants in a package. A setting typed as an RSA-only class can't hold
    anything else. Flag it as an agility finding. *(antigen-plus)*
44. **SHA-1 in git object IDs.** Low priority. Nothing announced implicates it,
    and quantum attacks barely weaken hashes. Note it; don't chase it.
    *(maintenance)*

68. **DSA, DH groups 22 to 24, or pairing-based cryptography.** *(US agencies,
    2026-12-30; D-12)* The agencies call these "the most vulnerable" and say to
    mitigate them immediately. Fix them before anything else in this list,
    without waiting for PQC. Where to look [model, except as marked]:
    - **DSA:** `ssh-dss` keys and `authorized_keys` entries; old GPG primary
      keys (`gpg --list-keys` shows `dsa1024`, `dsa2048` or `dsa3072`) and
      upstream releases signed with one (item 43); Sparkle's legacy
      `sparkle:dsaSignature` and `SUPublicDSAKeyFile` (Sparkle 2's `edSignature`
      is Ed25519, so it falls under item 15); .NET `DSACryptoServiceProvider`;
      XML signatures using `dsa-sha1`. Verifying old signatures is still
      allowed, but a verifier that **accepts** a DSA key for new input is the
      exposure: remove the key.
    - **DH groups 22, 23, 24** (RFC 5114): IPsec and IKE proposals, written
      `modp1024s160`, `modp2048s224`, `modp2048s256` in strongSwan, and
      `DHGroup24` or `PFS24` in Azure VPN. **Azure VPN Gateway's default
      point-to-site IKEv2 policies include `GROUP_24`**, so a gateway nobody
      configured can still offer it [verified 2026-12-31, Microsoft Learn;
      antigen-plus]. Use a hybrid ML-KEM proposal if both
      ends have one; else group 20 (P-384), or a safe-prime group (15 or 16).
    - **Custom TLS DH parameters** (`ssl_dhparam`): NIST disallows FIPS 186-type
      parameters at any size, which is what `openssl dhparam -dsaparam` makes.
      The RFC 7919 `ffdhe` groups and a plain `openssl dhparam` are safe
      primes. Simplest is to drop DHE suites: TLS 1.3 doesn't need them.
    - **Pairings:** BLS signatures and BLS12-381 or BN254 (`alt_bn128`) curves,
      zk-SNARKs such as Groth16, KZG commitments, BBS credentials, and
      identity- or attribute-based encryption, including drand timelock. They
      usually arrive through a dependency, so check the lockfile too.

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

Items 28–38 moved to [signing-rules.md](signing-rules.md), because they are
needed whenever such code is **edited**, not only during audits. In an audit,
check the project's signing and verification code against them.

## I. Already fine: exclude these from the work list

These negotiated ML-KEM on 2026-12-06 *(ess-kubernetes)*:

- the LKE (Linode Kubernetes Engine) API server;
- Linode Object Storage;
- GitHub SSH;
- Gmail SMTP.

Traffic that stays inside the cluster behind a NetworkPolicy (for example to
MariaDB) is lower priority.


## J. Windows, .NET and Azure

*(antigen-plus, 2026-12-06: a .NET Framework 4.7.2 desktop app with SQL
Server/Azure SQL, an IIS API and an MSI installer, audited on Windows 11)*

51. **On Windows, the TLS client is SChannel**, for .NET Framework **and**
    modern .NET (pwsh on .NET 10 behaved the same). Hybrid groups arrive via
    Windows updates but are **off by default**; the default client groups are
    x25519, secp256r1 and secp384r1 (`Get-TlsEccCurve`). .NET Framework has no
    per-connection groups API, so an app can't turn the hybrid on: it's
    machine policy, and belongs in guidance for customers' IT. See
    platforms.md for the sources; the exact enablement steps aren't verified.
    Check a machine with `scripts/schannel-probe.ps1`.
52. **CNG has PQC primitives even where SChannel doesn't use them.**
    `BCryptEnumAlgorithms` lists ML-KEM and Composite-ML-KEM **only** under
    operation class `0x80` (key encapsulation); the usual `0x7F` mask hides
    them. ML-DSA and Composite-ML-DSA appear under signatures.
    `scripts/cng-pqc.ps1` lists them per class.
53. **.NET Framework 4.x has no PQC types.** The paths are .NET 10
    (`MLKem`, `MLDsa`, `SlhDsa`; check `IsSupported`), CNG via P/Invoke, or
    BouncyCastle. For a net4x app, a runtime migration is part of the PQC plan.
54. **SQL Server and Azure SQL connections:**
    - `System.Data.SqlClient` defaults to `Encrypt=False`;
      `Microsoft.Data.SqlClient` 4+ defaults to mandatory.
    - EF6 up to 6.4 is tied to `System.Data.SqlClient`; EF 6.5 adds a
      `Microsoft.Data.SqlClient` provider.
    - **TDS 7.x tops out at TLS 1.2**, so only TDS 8 (`Encrypt=Strict`, direct
      TLS) can ever carry a hybrid group. **`System.Data.SqlClient` supports
      neither TDS 8 nor TLS 1.3**, on .NET Framework or as the NuGet package,
      so an app on it stays classical until it moves to
      `Microsoft.Data.SqlClient` 5.1+ (which runs on .NET Framework 4.6.2+).
      The OS matters too: on Windows 10 and Server 2016/2019, `Strict` still
      gets only TLS 1.2. [verified 2026-12-31, Microsoft Learn:
      [TDS 8](https://learn.microsoft.com/en-us/sql/relational-databases/security/networking/tds-8),
      [driver matrix](https://learn.microsoft.com/en-us/sql/connect/driver-feature-matrix)]
      Microsoft reportedly says these features aren't coming to
      `System.Data.SqlClient` (its
      [migration post](https://techcommunity.microsoft.com/blog/sqlserver/upgrade-to-microsoft-data-sqlclient-without-stopping-feature-work/4582069),
      not re-read here: HTTP 403). *(antigen-plus)*
    - Check code that "normalizes" connection strings by server type: one app
      forced `Encrypt` only for `*.database.windows.net`, leaving on-premises
      traffic in the clear after login.
    - Components in one app can use different SqlClients with different
      defaults (EF on one, a backup tool on the other).
    - **Probe recipe (Azure SQL):** `openssl s_client -connect
      X.database.windows.net:1433 -servername X -alpn tds/8.0` (OpenSSL 4.1)
      completes TLS 1.3 and returns ALPN `tds/8.0`; the SNI must be given. It
      negotiated secp384r1, not the hybrid, so Azure SQL is classical on the
      wire even over TDS 8 *(providence, 2026-12-18; corrects an earlier "got
      EOF")*.
55. **CAPI keys and RSA-OAEP with SHA-1.**
    `RSACryptoServiceProvider.Encrypt(data, true)` is OAEP with SHA-1. CAPI
    (`CspParameters`) key containers will never get PQC. Check machine-key
    container ACLs (`CryptoKeySecurity`: one allowed any local user to read
    the private key) and the exportable / archivable flags.
56. **jose-jwt and similar .NET JWT libraries:** `JWT.Decode(token, key)`
    without the algorithm argument trusts the token's `alg` (signing-rules
    item 30). Also look for a signer's public key carried in the request
    itself (a custom header the server then verifies against).
57. **Authenticode:**
    - inventory **which** files are signed: signing only the MSI leaves the
      installed EXEs and DLLs unsigned;
    - record the certificate algorithm and size, the timestamp authority (its
      RFC 3161 signature is classical too), and the signing hardware (eToken,
      YubiHSM) and whether it can do ML-DSA;
    - `Get-AuthenticodeSignature`, `signtool verify /pa /v`;
    - stale signing steps: an old `signtool sign /a` with no `/fd` (in, say,
      an MSBuild `BeforePublish` target) picks a certificate automatically
      and defaults to a SHA-1 file digest.
58. **Committed `*_TemporaryKey.pfx`** (ClickOnce leftovers), often
    password-less: `certutil -dump -p "" file.pfx`. Also `.snk` strong-name
    keys, and whether any project still references them.
59. **Private NuGet feeds and registries:** are packages signed
    (`dotnet nuget verify`), are lock files enforced (`RestoreLockedMode`,
    `packages.lock.json`), and is the transport hybrid? See platforms.md for
    probed hosts.
60. **IIS and Azure App Service:** TLS 1.2 is often still accepted beside the
    1.3 hybrid, and hosts on one domain can differ (the API host was PQ, the
    www host X25519 only). Probe each hostname.
    - **Inbound and outbound differ on App Service.** Its front ends
      (`*.azurewebsites.net`, `scm`, custom domains with managed certificates)
      negotiate the hybrid, but an app's *outbound* calls use the container's
      TLS library. The Linux built-in stack `DOTNETCORE|10.0` is Ubuntu 24.04.5
      with OpenSSL 3.0.13: no ML-KEM, so every outbound .NET call is classical,
      even to hybrid-capable servers. Check inside the container
      (`az webapp create-remote-connection`, then ssh; `openssl version`), not
      on the front end. A custom container on an OpenSSL 3.5+ base is the fix
      to evaluate. *(providence, 2026-12-18)*
    - The App Service managed certificate chain is RSA-2048 (GeoTrust TLS RSA
      CA G1 under DigiCert Global Root G2), so item 65's P-256 CA deadline
      doesn't touch it *(providence, 2026-12-18)*.
    - **Azure's own endpoints are classical.** login.microsoftonline.com,
      management.azure.com, Key Vault, Application Insights ingestion and live
      metrics all picked secp384r1 when offered the hybrid; the first two
      *reset* a TLS 1.3 hello offering only X25519MLKEM768 and X25519, so a
      client restricted to those groups can't reach them. See platforms.md.
61. **Azure, in infrastructure repos:** TDE protector (service-managed AES vs
    a customer-managed RSA key in Key Vault), Always Encrypted column master
    keys (RSA-OAEP), Key Vault key types, App Service and Front Door minimum
    TLS, Entra ID token signing (RS256, vendor-controlled).
62. **Regulated software** (FDA SaMD, IEC 62304, 21 CFR Part 11): every crypto
    change is a design change needing a change request and verification;
    validated installed bases upgrade slowly; PHI retention of decades puts
    data-at-rest harvest-now risk first.
    - **Selling to the federal government:** EO 14412 directs FAR rules
      requiring covered contractors to meet NIST FIPS, including PQC, by
      2030-12-31, and to cover cryptographic weaknesses in their
      vulnerability-disclosure programs. The proposed rules are due by
      2026-12-19 and 2027-03-19, so check whether they've been published
      before advising.
      FIPS 140-3-validated modules matter here. *(EO 14412, read 2026-12-07)*
63. **Telemetry and crash uploaders** with static shared secrets, sending logs
    that can contain personal or patient identifiers over classical client
    TLS.
64. **Plaintext device links** (lab instruments, ASTM over serial or TCP): out
    of PQC scope, but record them as "relies on network isolation" (compare
    item 41).

---

## Probing on the wire

Code and config tell you what *should* be negotiated. Probes tell you what
*is*.

**Check the probing client first.** OpenSSL before 3.5 can't offer ML-KEM,
so it gives a false negative: everything looks classical. *(propercourse)*
The negotiated group also appears as "Peer Temp Key" in `s_client` output.
**Git for Windows ships OpenSSL 3.2**, so it gives that false negative; an
MSYS2 ucrt64 OpenSSL is current. MSYS also rewrites arguments such as
`-subj /CN=localhost` into Windows paths, so set `MSYS_NO_PATHCONV=1`.
*(antigen-plus)*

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

**Test the clients inside an image against a hybrid-only local server.** This
checks the real binary and its configuration, including any group pinning,
without credentials or a vendor endpoint. *(ess-kubernetes, 2026-12-07)*

```bash
# on the host (OpenSSL 3.5+), with any throwaway cert/key
openssl s_server -accept 8443 -cert c.pem -key k.pem -groups X25519MLKEM768 -www
# control, from the host
openssl s_client -connect localhost:8443 -groups X25519MLKEM768 </dev/null
# from the image, with each TLS client it actually uses
docker run --rm IMAGE curl -sk https://host.docker.internal:8443/ >/dev/null && echo hybrid
docker run --rm IMAGE rclone lsd --no-check-certificate --http-url https://host.docker.internal:8443/ :http:
#   a completed handshake proves hybrid support; "handshake failure"
#   (server log: "no suitable key share") proves it's absent
```

On Linux without Docker Desktop, add `--add-host=host.docker.internal:host-gateway`.
For example, in ess-backup 0.3.5 rclone (go1.23.2) fails while curl (OpenSSL
3.5.9) passes; in ess-prune 0.2.3 both fail. On Windows, `schannel-probe.ps1`
applies the same method to SChannel.
