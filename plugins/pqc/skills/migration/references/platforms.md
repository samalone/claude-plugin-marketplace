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
  - Host and user keys (ssh-ed25519, ssh-rsa) are still classical, with no
    PQC signature key type in OpenSSH. [model; check current release]

## Libraries

| Stack | KEM / hybrid TLS | ML-DSA | Notes |
|---|---|---|---|
| OpenSSL | 3.5+ (April 2025): ML-KEM, with `X25519MLKEM768` in the default TLS groups [model] | 3.5+, along with SLH-DSA [model] | Check what the distro or base image ships. Debian/Ubuntu LTS may be older. |
| BoringSSL / AWS-LC | `X25519MLKEM768` [model] | AWS-LC has ML-DSA [model] | |
| Go | 1.24+: `crypto/mlkem`, with `X25519MLKEM768` on by default in `crypto/tls` [model] | Not in the standard library as of model knowledge [unknown since] | Setting `tls.Config.CurvePreferences` explicitly can turn the hybrid off: check for it. |
| Apple (CryptoKit, Network.framework, URLSession) | iOS/macOS 26: `MLKEM768`/`MLKEM1024`, X-Wing HPKE, and hybrid TLS in URLSession/Network.framework [model] | `MLDSA65`/`MLDSA87` in CryptoKit, OS 26+ [model] | The deployment target decides availability. Older OS versions need a fallback path. |
| Java | JDK 24: ML-KEM (JEP 496) and ML-DSA (JEP 497) [model] | yes [model] | |
| rustls | supports `X25519MLKEM768` [model] | [unknown] | |
| Python `cryptography` | [unknown] | [unknown] | |
| Node.js | [unknown] (depends on its bundled OpenSSL version) | [unknown] | |
| nginx / ingress-nginx | `ssl_ecdh_curve X25519MLKEM768:X25519;` when built against OpenSSL 3.5+; the ingress-nginx ConfigMap key is `ssl-ecdh-curve` [model] | n/a | Check the controller image's OpenSSL version. |
| Browsers / WebAuthn | n/a | Passkeys are classical (ES256/EdDSA), with no PQC passkeys [model] | Platform blocked. |
