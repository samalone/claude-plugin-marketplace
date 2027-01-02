# Platform and library support

**Status markers:**
- **[model]**: from Claude's training data (cutoff around June 2026). Usually
  right, but verify against the installed version before relying on it.
- **[verified YYYY-MM-DD, where]**: confirmed by a session against real docs or
  code. Replace `[model]` with this marker when you confirm an entry.
- **[unknown]**: nobody has checked. Find out and report.

The policy is in [decisions.md](decisions.md) (D-1): hybrid `X25519MLKEM768` for
key exchange, ML-DSA-65 for signatures.

## Protocols

- **TLS 1.3:**
  - `X25519MLKEM768` (codepoint 0x11EC) is the deployed hybrid group.
  - Chrome, Firefox, Cloudflare and other major CDNs negotiate it by default.
    [model]
  - Needs TLS 1.3. Anything still on TLS 1.2 has to move to 1.3 first.
  - **RFC 10024** standardizes it. Title: "Post-Quantum Traditional (PQ/T)
    Hybrid Key Agreement Mechanisms for TLS 1.3". Proposed Standard, August
    2026, from draft-ietf-tls-ecdhe-mlkem, applying the RFC 9954 hybrid
    framework. It defines three groups:

    | Group | Codepoint | IANA "Recommended" | Client / server share (bytes) |
    |---|---|---|---|
    | `X25519MLKEM768` | 0x11EC | **Y** | 1216 / 1120 |
    | `SecP256r1MLKEM768` | 0x11EB | N | 1249 / 1153 |
    | `SecP384r1MLKEM1024` | 0x11ED | N | 1665 / 1665 |

    It obsoletes the pre-standard `X25519Kyber768Draft00` (0x6399) and
    `SecP256r1Kyber768Draft00`. Configs still naming those need updating. NSA's
    December 2026 advisory cites this RFC for hybrid TLS. [verified 2026-12-06,
    rfc-editor.org/rfc/rfc10024]
  - For NSS, the CNSA 2.0 TLS 1.3 profile is
    draft-becker-cnsa2-tls-profile. It isn't binding on my projects.
- **WebPKI certificates:** public CAs don't issue ML-DSA certificates, so
  server authentication stays classical until the ecosystem moves. This is
  third-party blocked: track it, don't try to work around it. [model; current
  status unknown]
- **SSH:**
  - OpenSSH 9.9 added `mlkem768x25519-sha256`, and 10.0 (April 2025) made it the
    default KEX. `sntrup761x25519-sha512` (the default since 9.0) is also
    post-quantum hybrid. [model]
  - **Hybrid PQ keys:** `ssh-mldsa44-ed25519` is final in **OpenSSH 10.6+**.
    10.5 shipped an `@openssh.com` variant, and keys made with it would need
    regenerating. **GitHub doesn't accept ML-DSA keys** yet, for authentication
    or commit signing. [verified 2026-12-06, maintenance; again 2026-12-15:
    GitHub negotiates `mlkem768x25519-sha256` but its `server-sig-algs`
    doesn't list ML-DSA]
  - **macOS 27.3 ships Apple OpenSSH 10.6p1** (LibreSSL 3.3.6): `ssh-keygen`
    makes `ssh-mldsa44-ed25519` keys under the final name, and `ssh -Q kex`
    lists `mlkem768x25519-sha256`. A Mac on 27.3 also accepts ML-DSA user
    keys as an SSH server. It also lists `mlkem768nistp256-sha256`, a P-256
    hybrid: keep the X25519 one first (D-9). [verified 2026-12-15,
    maintenance and here] **macOS 15.8.3** (Intel Macs, which may not get
    27.x) ships OpenSSH 9.9p2: hybrid key exchange, but no ML-DSA keys
    [maintenance, 2026-12-15].
  - **1Password can't hold an ML-DSA SSH key yet.** 1Password 8.12.50 (beta)
    refuses to import one ("unsupported key type: ssh-mldsa44-ed25519"), and
    `op` 2.40.0's `--ssh-generate-key` offers only Ed25519 and RSA. Gotcha:
    `op item create --template` with an SSHKEY field "succeeds" for any key,
    but stores it as unparsed text with no public key, fingerprint or type,
    and the agent never loads it. That isn't a workaround. So on a Mac, a
    hybrid SSH login key has to be a file on disk or live in Apple's
    ssh-agent for now. [maintenance and user, 2026-12-15; `op` options
    verified here]
  - **Probe a server's ML-DSA support without logging in:** run `ssh -vv`
    with every authentication method off, `ControlPath=none` and
    `IdentityAgent=none`, and read `server-sig-algs` from the debug output.
    Vigilant now does this for registered hosts [vigilant: pzp].

## Libraries

| Stack | KEM / hybrid TLS | ML-DSA | Notes |
|---|---|---|---|
| OpenSSL [vigilant: kr9] | 3.5+ (April 2025): ML-KEM, with `X25519MLKEM768` in the default TLS groups [model] | 3.5+, along with SLH-DSA [model] | Check what the distro or base image ships. Debian/Ubuntu LTS may be older. |
| BoringSSL / AWS-LC | `X25519MLKEM768` [model] | AWS-LC has ML-DSA [model] | |
| swift-nio-ssl / AsyncHTTPClient (vendored BoringSSL) [vigilant: kr9] | **X25519MLKEM768 first in the default groups since 2.37.1** (`Sources/NIOSSL/SSLContext.swift`: hybrid, X25519, P-256, P-384); 2.37.0 and earlier offer no hybrid by default. An explicit `TLSConfiguration.curves` replaces the default list, so it must include the hybrid [verified 2026-12-07 against tags 2.34.0–2.37.8; ProperCourse. An earlier report that the hybrid needs explicit configuration was wrong] | n/a | Independent of the image's OpenSSL. Covers outbound AsyncHTTPClient calls and MySQLNIO/PostgresNIO TLS. |
| Go [vigilant: kr9] | 1.24+: `crypto/mlkem`, with `X25519MLKEM768` on by default in `crypto/tls` [model; default behaviour seen again by maintenance 2026-12-06]. **Kubernetes components and other Go binaries inherit their build's Go version**, so check what they were built with, not the host | **1.27+ (2026-08-19):** `crypto/mldsa`, ML-DSA keys and signatures in `crypto/x509`, and ML-DSA signatures in `crypto/tls` for TLS 1.3, listed first in the default signature algorithms. 1.26 and older can't load an ML-DSA key [Go 1.27 release notes and go1.27.5 source, 2027-01-02] | Setting `tls.Config.CurvePreferences` explicitly can turn the hybrid off: check for it. **Since 1.27.5 and 1.26.12 (2026-12-08) the default classical order is P-384, P-521, X25519, P-256**, as D-12 wants, and clients send a P-384 key share beside the hybrid instead of X25519; `GODEBUG=tlsdemote256ecc=0` undoes it. A Go server still picks a group the client sent a key share for before its own order, so an X25519-only key share still gets X25519 [source, 2027-01-02]. **Go rejects OpenSSL's default ML-DSA key file** (seed plus expanded key): generate it with `openssl genpkey -algorithm ML-DSA-65 -provparam ml-dsa.output_formats=seed-only` [tested 2027-01-02] |
| Kubernetes | Go's TLS defaults, per the build's Go version (1.38 builds with Go 1.27) | **v1.38.0 (2026-12-16):** ML-DSA ServiceAccount token signing, pod certificates and CSRs, each behind a Beta gate that is **off on a stock server**, whatever the changelog and release blog say (checklist 42). ML-DSA client and serving certificates work on a stock API server, with no gate. Kubelet certificate keys can be ML-DSA (default still ECDSA P-256). kubeadm `encryptionAlgorithm` accepts it, but etcd 3.7.5 can't load an ML-DSA key [changelog read 2026-12-17; source read and binaries tested 2027-01-02] | Managed control planes decide token-signing and CA keys; watch the provider, not upstream (checklist 42). |
| swift-crypto (Apple's cross-platform CryptoKit) | [unknown] | ML-DSA-65 and ML-DSA-87, **but not ML-DSA-44** [verified 2026-12-06, swift-webauthn] | Check the parameter set you need actually exists before designing around it. |
| Apple (CryptoKit, Network.framework, URLSession) | iOS/macOS 26: `MLKEM768`/`MLKEM1024`, X-Wing HPKE, and hybrid TLS in URLSession/Network.framework [model] | `MLDSA65`/`MLDSA87` in CryptoKit, OS 26+ [model]. **Also in the Secure Enclave:** `SecureEnclave.MLDSA65`/`MLDSA87` (and `MLKEM768`/`MLKEM1024`), OS 26.0+ [verified 2026-12-08, Apple CryptoKit docs] | The deployment target decides availability. Older OS versions need a fallback path. |
| Java | JDK 24: ML-KEM (JEP 496) and ML-DSA (JEP 497) [model] | yes [model] | |
| rustls | supports `X25519MLKEM768` [model] | [unknown] | |
| Python `cryptography` | [unknown] | [unknown] | |
| Node.js | **22+: `X25519MLKEM768` by default**, with no code change (`tls.DEFAULT_ECDH_CURVE` is `auto`); covers `fetch` and `https`. Node bundles its own OpenSSL: 22.23.5 and 24.23.0 ship 3.5.9 and negotiate the hybrid; **20.20.2 ships 3.0.19 and gets X25519 only** [verified 2026-12-08, eyc-weather and local probes against Cloudflare's trace page] | [unknown] | Check `process.versions.openssl`, not the image's OpenSSL. **Gotcha on Node 22:** `tlsSocket.getEphemeralKeyInfo()` returns `{}` when the hybrid is negotiated, so it can't confirm it; 24+ returns `{type:'TLSGroup', name:'X25519MLKEM768'}`. Confirm with `https://www.cloudflare.com/cdn-cgi/trace` (`kex=`) or `openssl s_client` [verified 2026-12-08] |
| Envoy / Envoy Gateway | Capable, but **doesn't offer the hybrid unless it is listed**: it picked X25519 over a client's `X25519MLKEM768`. Fix: `ClientTrafficPolicy` `spec.tls.ecdhCurves`, listing the hybrid first [verified 2026-12-06, ess-kubernetes]; order `[X25519MLKEM768, P-384, X25519]` (D-12, checklist 1) | n/a | |
| PHP (official images) | Images built on OpenSSL 3.0 have no ML-KEM [verified 2026-12-06, ess-kubernetes] | n/a | Needs a base image with OpenSSL 3.5+. |
| Swift on Linux | URLSession uses libcurl and the system OpenSSL. Ubuntu 24.04 (noble) ships OpenSSL 3.0.13, so no ML-KEM [verified 2026-12-06, ess-kubernetes]. **Fix: Swift 6.4 images on a newer base, with no code change.** `swift:6.4-resolute-slim` (Ubuntu 26.04.1) ships libssl3t64 3.5.5 and libcurl 8.18.0, and its curl negotiated X25519MLKEM768 by default. `swift:6.4-trixie` ships OpenSSL 3.5.9, also hybrid by default. Swift 6.3 images exist only on noble, jammy and bookworm [verified 2026-12-07, registrar] | n/a | Apple platforms are different; see the Apple row. |
| Go tools from distro packages | Built with Go before 1.24, they offer only the pre-standard Kyber draft and fall back to X25519 (for example apt's `rclone`) [verified 2026-12-06, ess-kubernetes] | n/a | Use upstream releases. |
| nginx / ingress-nginx | `ssl_ecdh_curve X25519MLKEM768:secp384r1:X25519;` (order from D-12) when built against OpenSSL 3.5+; the ingress-nginx ConfigMap key is `ssl-ecdh-curve` [model] | n/a | Check the controller image's OpenSSL version. |
| Windows SChannel (the TLS stack for .NET Framework, and for .NET on Windows) | Hybrid groups via KB5089573 (Windows 11 24H2/25H2) and KB5095091 (26H1), **off by default**. Default client groups on build 26300.9974: x25519, secp256r1, secp384r1 [verified 2026-12-06, antigen-plus, local `s_server` test]. Exact enablement policy [unknown]. Sources: Microsoft's [Windows TLS 1.3 and PQC FAQ](https://techcommunity.microsoft.com/blog/post-quantum-crypto-tech-blog/windows-tls-1-3-and-post-quantum-crypto-faq/4556389) and [TLS supported groups](https://learn.microsoft.com/en-us/windows/win32/secauthn/tls-supported-groups-in-windows-11-24h2-and-later) | n/a | .NET Framework 4.x and .NET 10 (pwsh) both inherit it [verified 2026-12-06, antigen-plus] |
| Windows CNG | ML-KEM and Composite-ML-KEM, listed only under operation class `0x80` [verified 2026-12-06, antigen-plus] | ML-DSA, Composite-ML-DSA [verified 2026-12-06, antigen-plus] | |
| .NET | .NET Framework 4.x: no PQC types. .NET 10: `MLKem`, `SlhDsa`, `CompositeMLDsa`; CNG-backed on Windows; reportedly not on macOS [docs: [What's new in .NET 10](https://learn.microsoft.com/dotnet/core/whats-new/dotnet-10/libraries)]. **TLS (`SslStream`, `HttpClient`) follows the OS stack:** SChannel on Windows (row above); the system OpenSSL on Linux, so Azure App Service's Linux `DOTNETCORE\|10.0` stack (Ubuntu 24.04.5, OpenSSL 3.0.13) is classical outbound [observed 2026-12-18, providence]; .NET 10.0.13 on macOS 27.3 completed a handshake with a hybrid-only `openssl s_server` [observed 2026-12-18, providence] | .NET 10: `MLDsa` [docs] | Check `IsSupported` at run time. Checklist 54 and 60. |
| IIS 10 | Negotiates `X25519MLKEM768` on TLS 1.3 [verified 2026-12-06, antigen-plus probe] | n/a | Other hosts on the same domain may not (checklist 60) |
| Browsers / WebAuthn | n/a | Passkeys are classical (ES256 −7, EdDSA −8, RS256 −257), with no PQC passkeys [model]. COSE ML-DSA is **RFC 9964**: key type AKP = 7, and alg −48/−49/−50 for ML-DSA-44/65/87 [verified 2026-12-06, swift-webauthn, against the IANA registries] | Platform blocked. Some server libraries' defaults still include RS1 (−65535) [verified 2026-12-06, registrar]. See checklist.md §F. |
| Chrome (WebPKI) | Hybrid key exchange since 2024 | **Distrusts ECDSA P-256 CA keys from 2027-03-15** (Chrome 164+): full-page warning for any chain containing one, whatever the certificate's issue date; the date may move earlier [Chrome Root Program notice, 2026-12-03, read 2026-12-09]. Leaf keys are not covered, but Google encourages moving them off P-256. Plans Merkle Tree Certificates for PQ authentication from early 2027 [Google, 2026-12-03] | Check chains now (checklist item 65). |
| Google Trust Services (public CA, ACME) | n/a | **Retiring its P-256 ECDSA intermediates** (WE1 to WE5): issuance stops by 2027-01-11, revocation planned for 2027-03-15, their ECDSA certificates capped at 60 days. P-384 replacements WE6 to WE9 (GTS Root R4) and WE10 (R3); Google Public CA offers WE6, its default ECDSA intermediate since 2026-12-18, requested with `?chain_attributes=ecc` (RSA stays the overall default issuer). RSA: 2048-bit intermediates WR1 to WR4, most to be replaced by RSA-4096 WR6 to WR9; WR6 becomes Google Public CA's RSA default in January 2027 (`?issuer_tag=wr6` sooner); 3072- and 4096-bit leaf keys accepted. Merkle Tree Certificate test endpoint planned for January 2027 [GTS notices, 2026-12-03 to 12-18, read 2026-12-12 and 12-21; Mozilla bug 2104141, read 2026-12-18] | Request an RSA-3072 leaf key at the next renewal, and check it left WE1 to WE5 (checklist item 65). |
| Cloudflare (proxy, Tunnel) | PQ key exchange to visitors since 2022, and to origins | Plans: MTC/PQ certificates for proxied hostnames in Q1 2027, PQ JWT and PQ-authenticated TLS and SSH in Q2 2027, fully PQ in 2027 [Cloudflare, 2026-12-03] | A proxied site gets PQ certificates without its own CA; an origin not ready can sit behind Tunnel. |
| Apple Root Program (Safari, Mail, Apple OSes) | n/a | **Blocks every CA certificate in the program with a P-256 key on 2027-03-15, for every trust purpose** (TLS, S/MIME, client auth, time stamping, VMC). Since 2026-12-10 CAs may not sign P-256 subordinate CAs or cross-certificates; from 2027-01-15 they may not sign subscriber certificates with a P-256 key. Leaf keys not restricted; no grandfathering stated [Apple Root Program policy 2.1, effective 2026-12-10, read 2026-12-16] | Check chains now, including client and S/MIME certificates (checklist item 65). |
| Firefox | X25519MLKEM768 preferred, used in about half of Firefox's handshakes | **Distrusts P-256 root and intermediate certificates from 2027-03-15**, matching Chrome; leaf keys exempt. Grandfathering unstated either way. Affected CAs report progress in Bugzilla every two weeks from 2027-01-01 [Mozilla dev-security-policy, Ben Wilson, 2026-12-10, read 2026-12-16]. MTC support aimed for Q1 2027. When the hybrid is unavailable it will rank P-384 ahead of X25519 and P-256, so servers should enable P-384 as a fallback. PQ certificate authentication shipped for private PKI only (2026-11) [Mozilla, 2026-12-03] | Check chains now (checklist item 65). Watch for Mozilla's PQ authentication roadmap and its Post-Quantum Root Store policy draft. |
| Tailscale | **1.106.3+** (2026-12-02): ML-KEM-768 in the WireGuard handshake between peers (Noise IKhfs), when both run 1.106+. 1.106.4 shows `hybrid-pq` in `tailscale status --verbose` [verified 2026-12-08, changelog] | n/a | Coordination connection, Tailnet Lock and `tailscale cert` reported classical [unverified]. Plain WireGuard is still X25519 only |

## Third parties, probed

The negotiated group as of the date given. Re-probe before relying on an entry.

| Endpoint | Result | Source |
|---|---|---|
| LKE API server | ML-KEM negotiated; RSA-2048 serving certificate (again on 2027-01-02, two clusters) | 2026-12-06, ess-kubernetes; 2027-01-02, reported by maintenance |
| Linode Object Storage | ML-KEM negotiated | 2026-12-06, ess-kubernetes |
| GitHub SSH | ML-KEM negotiated | 2026-12-06, ess-kubernetes |
| Gmail SMTP | ML-KEM negotiated | 2026-12-06, ess-kubernetes |
| api.stripe.com | X25519 only, no PQ (again on 2026-12-07) | 2026-12-06, ess-kubernetes |
| api.nuget.org | ML-KEM negotiated | 2026-12-06, antigen-plus |
| github.com (HTTPS), nuget.pkg.github.com, ghcr.io | X25519 only, no PQ | 2026-12-06, antigen-plus |
| login.microsoftonline.com, management.azure.com | **NIST curves only, no PQ:** pick secp384r1 when offered `X25519MLKEM768:X25519:P-384:P-256`, and reset the connection when offered only the hybrid and/or X25519 (which is why the earlier probe was inconclusive) | 2026-12-18, providence; reset behaviour verified here |
| \*.vault.azure.net, \*.in.applicationinsights.azure.com, \*.livediagnostics.monitor.azure.com | secp384r1, no PQ (Application Insights ingestion also resets an X25519-only hello) | 2026-12-18, providence; Application Insights re-probed here |
| Azure SQL (\*.database.windows.net:1433, TDS 8) | TLS 1.3, secp384r1, no PQ (recipe in checklist 54) | 2026-12-18, providence |
| Azure VPN Gateway (documentation, not a probe) | **No documented PQC:** its overview, policy, FAQ, device and what's-new pages mention no ML-KEM, RFC 9370 or RFC 8784. The strongest custom DH/PFS group is ECP384. Defaults are weak: site-to-site IKE phase 1 is DH group 2 (1024-bit), and point-to-site IKEv2 includes `GROUP_24` (checklist 68). Set ECP384 explicitly: a [custom policy](https://learn.microsoft.com/en-us/azure/vpn-gateway/ipsec-ike-policy-howto) for site-to-site, [`New-AzVpnClientIpsecParameter`](https://learn.microsoft.com/en-us/powershell/module/az.network/new-azvpnclientipsecparameter) for point-to-site. OpenVPN and SSTP modes weren't checked | 2026-12-31, antigen-plus; pages re-read here |
| Azure App Service front ends (\*.azurewebsites.net, scm, custom domains with managed certificates) | ML-KEM negotiated (inbound only: see checklist 60 for outbound) | 2026-12-18, providence; re-probed here |
| api.cloudflare.com, api.notion.com, api.pushover.net, pushover.net, api.anthropic.com | ML-KEM negotiated | 2026-12-18, providence; re-probed here |
| mail.s430.sureserver.com:993 (ICDSoft IMAP) | X25519 only, no PQ | 2026-12-18, providence; re-probed here |
| oauth2, www, admin and sheets.googleapis.com | ML-KEM negotiated | 2026-12-07, drupal6-docker |
| api.getmaintainx.com, api.givebutter.com | ML-KEM negotiated | 2026-12-07, drupal6-docker, registrar |
| apis.usps.com, secure.shippingapis.com | ML-KEM negotiated | 2026-12-07, drupal6-docker |
| esignatures.io, api.eversign.com | X25519 only, no PQ | 2026-12-07, drupal6-docker |
| api.mailgun.net | **TLS 1.2 only**: rejects TLS 1.3 with alert 70, so no hybrid is possible (unchanged 2026-12-18) | 2026-12-07, drupal6-docker, registrar; 2026-12-18, providence and here |
| auth.passage.id | handshake failed, cause unknown: re-probe | 2026-12-07, drupal6-docker |
| api.clockify.me, app.clockify.me, www.expensify.com | ML-KEM negotiated | 2026-12-07, registrar |
| integrations.expensify.com | X25519 only, no PQ (unlike www.expensify.com) | 2026-12-07, registrar |
| us-east-1.linodeobjects.com, hc-ping.com | ML-KEM negotiated (with rclone 1.76.0) | 2026-12-07, ess-prune |
| api.weather.gov (NWS), api.weather.com (The Weather Company) | ML-KEM negotiated | 2026-12-08, eyc-weather; re-probed here |
| api.tidesandcurrents.noaa.gov (NOAA CO-OPS) | X25519 only, no PQ | 2026-12-08, eyc-weather; re-probed here |
| api.open-meteo.com, air-quality-api.open-meteo.com (Open-Meteo) | TLS 1.3, X25519 only, no PQ | 2026-12-09, prospero via maintenance; re-probed here |
| gis.charttools.noaa.gov (NOAA chart tools) | **TLS 1.2 only** (X25519): a TLS 1.3-only handshake fails, so no hybrid is possible | 2026-12-09, ProperCourse via maintenance; re-probed here |
