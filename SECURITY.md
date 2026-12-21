# Security Policy & Architecture

## Security Model

`exit-balancer` is built for self-hosted infrastructure and follows a strict least-privilege, zero-telemetry design:

- **Zero telemetry & zero phone-home:** The binary never sends analytics, crash reports, usage metrics, or license checks to any external server. Pro licenses (`EXB1.<payload>.<sig>`) are verified 100% offline against an embedded Ed25519 public key.
- **Minimal, auditable network surface:** The only outbound network connections `exit-balancer` initiates are:
  1. Your configured upstream proxy nodes and subscription feeds (`POST /v1/sources`).
  2. Client traffic routed through the proxy entries (`:20000`, `:20443`, `:20001`).
  3. Periodic reachability & throughput checks (`BALANCER_TRACE_URL`, `BALANCER_SPEED_URL`) used by the evaluator — both URLs are configurable and background checks can be disabled (`BALANCER_SPEED=off`, `BALANCER_DESTCHECK=off`, `BALANCER_NETWATCH=off`).
  4. Optional upstream DNS queries (`BALANCER_DNS_UPSTREAM`) only when `BALANCER_DNS` is explicitly enabled.
- **Minimal container footprint:** Official GHCR images (`ghcr.io/vikquick/exit-balancer`) use `FROM scratch` running as non-root `UID 65532:65532` with no shell, package manager, or runtime utilities inside the container.
- **Safe network defaults:** `deploy/compose.quickstart.yaml` binds all ports strictly to `127.0.0.1` (`:8080`, `:8081`, `:20000`, `:9090`, `:3000`). Do not expose `:8080` (API) or `:8081` (Admin UI) directly to the public internet; keep them behind loopback, SSH tunneling, or a private network.
- **Authentication & transport hardening:**
  - Admin API key verification uses constant-time comparison.
  - Multi-user proxy authentication (`BALANCER_AUTO_AUTH_FILE`, up to 256 users) uses full-table constant-time SHA-256 verification.
  - Remote encrypted proxy entry (`BALANCER_AUTO_TLS`) enforces TLS 1.2+ and fails closed unless proxy authentication is configured.
  - Upstream TLS certificate verification is enforced strictly (`allowInsecure` is never silently enabled).
- **Privacy in logs & metrics:** Destination hostnames, request paths, credentials, admin keys, and license tokens are never written to logs or Prometheus `/metrics` (strict low-cardinality labels only).

## Binary Open-Core Distribution & Verification

`exit-balancer` is distributed as prebuilt static Linux binaries and OCI container images (Open-Core: the Community tier is permanently free with no time limit; Pro features unlock via offline Ed25519 keys).

To verify integrity and inspect runtime behavior independently:

1. **Checksum verification:** Every GitHub Release includes `SHA256SUMS.txt`. Verify downloaded binaries with `sha256sum -c --ignore-missing SHA256SUMS.txt`.
2. **Transparent container packaging:** The GHCR multi-arch image is built directly from this repository's [`deploy/Dockerfile.release`](deploy/Dockerfile.release) via [`.github/workflows/docker.yml`](.github/workflows/docker.yml), verifying `SHA256SUMS.txt` during the build.
3. **Egress verification:** Because `exit-balancer` runs cleanly inside an isolated Docker network or dedicated Linux user, you can audit every outbound packet with `tcpdump`, `nftables`, or Docker network policies.

## Reporting a Vulnerability

Please report security issues privately using **GitHub Security Advisories**:

- https://github.com/Vikquick/exit-balancer/security/advisories/new

Please include the `exit-balancer` version (`GET /v1/service`), deployment environment (Docker / standalone Linux / router), and reproduction steps. Avoid including real upstream credentials or private keys in reports.
