<p align="center">
  <img src="assets/banner.jpg" alt="exit-balancer — Self-Hosted Multi-Exit Proxy Load Balancer & Router Gateway" width="100%">
</p>

# exit-balancer

**Self-hosted multi-upstream proxy load balancer & Linux gateway in a single static Go binary — with automatic 64 KiB TCP / 1st-datagram UDP failover, per-destination routing policies, zero-downtime hot-reload, and built-in pure-Go ML.**

Instead of manually switching between dozens or hundreds of upstream proxy nodes, point your apps, scrapers, bots, workstations, or Linux gateway to **one entry** (`:20000` SOCKS5 TCP+UDP / HTTP proxy, `:20443` encrypted HTTPS Proxy over TLS, or `:20001` Linux TCP+UDP `TPROXY`/`REDIRECT`) and let `exit-balancer` continuously pick the fastest, healthiest upstream for every destination.

---

## Why `exit-balancer`?

Standard proxy managers rely on round-robin or global ping tests. In practice, an upstream node with 35 ms ping can still be rate-limited on a specific API, throttled on a CDN, or silently stall right after TLS `ClientHello`.

`exit-balancer` solves this continuously from real traffic:

- **Zero-drop TCP & UDP startup failover:** Buffers up to 64 KiB of the client's opening TCP bytes (`ClientHello` / HTTP request) until the destination's first byte arrives, and retains the opening UDP datagram (`2s` silence retry). If an upstream stalls or drops early, it seamlessly retries another server without the client noticing.
- **Per-group routing policies & split-tunneling (`groups.json`):** Define per-group `mode` (`"proxy"`, `"direct"` to route local/internal domains straight from the host, or `"block"` to reject unwanted domains without dialing) and per-group country filters (`only` / `except` ISO country codes) enforced uniformly across TCP and UDP entries.
- **Per-destination health & grouping:** Tracks speed, TTFB, and failure rates per `(server, destination group)` rather than a single global ping, automatically avoiding servers that fail reachability checks for specific groups.
- **Built-in pure-Go ML (Pro):** Online SGD (`continuous`), stratified baselines (`levels`), and a zero-dependency **Gradient Boosted Decision Trees (`daily` GBDT)** trainer that learns directly from your local measurement journal — no Python, no PyTorch, no cloud API. Every adviser competes in shadow mode against the deterministic formula over a 7-day window and **only enters routing when it measurably beats the baseline**.
- **Native TCP + UDP across all engines + Prometheus UDP telemetry:** Full SOCKS5 `UDP ASSOCIATE` (RFC 1928) on `:20000` and per-exit ports, plus Linux **`UDP TPROXY`** on `:20001` — supporting HTTP/3 (QUIC), DNS, VoIP, and real-time UDP workloads with evaluator event reporting and low-cardinality Prometheus/Grafana UDP metrics.
- **Native Linux gateway mode + QUIC SNI & DNS snooping:** Built-in `TPROXY` / `REDIRECT` (`SO_ORIGINAL_DST`) listener with non-blocking TLS SNI, HTTP `Host`, and **QUIC v1/v2 Initial SNI** sniffing, plus an optional built-in **DNS forwarder (`BALANCER_DNS`)** with in-memory `IP → domain` snooping so non-TLS TCP/UDP flows route by domain group.
- **Multi-user auth, encrypted TLS entry & zero-downtime hot-reload:** Supports up to 256 hashed credentials in `BALANCER_AUTO_AUTH_FILE` (full-table constant-time SHA-256 verification, per-user salted sticky sessions across roaming IPs), TLS 1.2/1.3 HTTPS Proxy / SOCKS5-over-TLS (`BALANCER_AUTO_TLS` with automatic `GetCertificate` cert rotation every 30s), and atomic all-or-nothing live reload of `groups.json`, auth files, and TLS certs via Unix `SIGHUP` or `POST /v1/reload`.
- **Privacy & security by design:** Zero telemetry, zero phone-home, no destination domains or credentials in logs, strict certificate verification (`allowInsecure` is never silently enabled), non-root `scratch` container (`UID 65532`).

---

## How It Works Visually

### Zero-Drop 64 KiB Startup Failover
<p align="center">
  <img src="assets/failover.jpg" alt="Zero-Drop 64 KiB Startup Failover" width="100%">
</p>

### Built-In Pure-Go ML Advisers & Grafana Observability (Pro)
<p align="center">
  <img src="assets/ml_dashboard.jpg" alt="exit-balancer Prometheus /metrics and ML Advisers vs Formula" width="100%">
</p>

### Transparent Linux Gateway Mode (`TPROXY` / `REDIRECT`)
<p align="center">
  <img src="assets/router_tproxy.jpg" alt="Transparent Linux Gateway Mode TPROXY / REDIRECT" width="100%">
</p>

---

## Real Numbers (Measured in Production & 60-Day Benchmarks)

| Metric | Measured Result |
|---|---|
| Slim Docker image (`scratch`, UID `65532`) | **~55 MB** |
| Static Linux binary (`amd64` / `arm64` / `arm`) | **~39–42 MB** |
| Production homelab pool (single feed) | **847 working exits** across **79 servers** |
| Routing decision latency (`Choose` over 100 servers × 5,000 groups) | **215 µs median** (`798 µs` p99) |
| Daily GBDT training on 60 full days (~600k records, pure Go) | **6.1 s**, **84 MB** peak heap |
| Prometheus `/metrics` external dependencies | **0** (strict low cardinality) |

---

## Supported Protocols & Formats

- **Upstream protocols (TCP + UDP):** SOCKS5, HTTP, Direct, WireGuard, AmneziaWG, OpenVPN, Hysteria2 (`salamander` + port hopping `mport`/`ports`), TUIC, Trojan, VMess (AEAD), Shadowsocks, VLESS, ShadowTLS v3, AnyTLS.
- **Inbounds:** SOCKS5 (`CONNECT` + `UDP ASSOCIATE`), HTTP `CONNECT` + plain HTTP/1.1 forward proxy, TLS remote HTTPS Proxy / SOCKS5-over-TLS (`BALANCER_AUTO_TLS`), Linux `TPROXY`/`REDIRECT` (TCP+UDP with TLS/HTTP/QUIC SNI sniffing), optional DNS forwarder with snooping (`BALANCER_DNS`).
- **Import formats:** Feed/subscription URLs, single share links, Base64 link lists, `wg-quick` (`.conf`), Xray JSON, sing-box JSON, Clash/mihomo YAML.

---

## Quick Start (2 Minutes)

### Option A — Docker Compose (Recommended)

```bash
git clone https://github.com/Vikquick/exit-balancer.git
cd exit-balancer

# 1. Create an admin key readable by container UID 65532
mkdir -p deploy/secrets
openssl rand -hex 32 > deploy/secrets/admin.key
chmod 755 deploy/secrets && chmod 644 deploy/secrets/admin.key
# Multi-user server hardening (optional):
# sudo chgrp -R 65532 deploy/secrets && chmod 750 deploy/secrets && chmod 640 deploy/secrets/*

# 2. Start the official multi-arch scratch image from GHCR (amd64 / arm64 / arm/v7)
docker compose -f deploy/compose.quickstart.yaml up -d

# 3. Open the built-in Admin Web UI (9 languages, English default) to add sources, edit routing groups, & manage keys:
#    http://127.0.0.1:8081/   (sign in with deploy/secrets/admin.key)

# Or use the HTTP API directly:
curl -sS http://127.0.0.1:8080/healthz
curl -sS http://127.0.0.1:8080/v1/service

# 4. Add an upstream proxy source
KEY="$(cat deploy/secrets/admin.key)"
curl -sS -X POST http://127.0.0.1:8080/v1/sources \
  -H "Authorization: Bearer ${KEY}" \
  -H "Content-Type: application/json" \
  -d '{"kind":"subscription","url":"https://example.com/your-proxy-list"}'

# 5. Route traffic through the single common entry (SOCKS5 or HTTP CONNECT)
curl -sS --proxy socks5h://127.0.0.1:20000 https://www.cloudflare.com/cdn-cgi/trace
```

Launch with pre-provisioned **Prometheus + Grafana** (25-panel dashboard covering pool, TCP/UDP failover, traffic budget, and ML vs Formula MSE):

```bash
docker compose -f deploy/compose.quickstart.yaml --profile monitoring up -d
# Grafana → http://127.0.0.1:3000 (admin / admin)
```

### Option B — Standalone Static Binary (Linux Server / VPS / OpenWrt Gateway)

One-command hardened `systemd` install (auto-detects `amd64`/`arm64`/`arm`, verifies `SHA256SUMS.txt`, creates an unprivileged `exit-balancer` user):

```bash
curl -fsSL https://raw.githubusercontent.com/Vikquick/exit-balancer/main/deploy/install.sh | sudo bash
```

Or download manually from [Releases](https://github.com/Vikquick/exit-balancer/releases/latest) (`exit-balancer-linux-amd64`, `arm64`, or `arm`) and verify `SHA256SUMS.txt`:

```bash
curl -fsSLO https://github.com/Vikquick/exit-balancer/releases/download/v1.2.3/exit-balancer-linux-amd64
curl -fsSLO https://github.com/Vikquick/exit-balancer/releases/download/v1.2.3/SHA256SUMS.txt
sha256sum -c --ignore-missing SHA256SUMS.txt
chmod +x exit-balancer-linux-amd64

BALANCER_STATE=./state BALANCER_JOURNAL=./journal BALANCER_AUTO=:20000 \
  ./exit-balancer-linux-amd64
```

See [deploy/README.md](deploy/README.md) for Pro activation, Admin Web UI (`http://127.0.0.1:8081/`), multi-user proxy auth, hot-reload (`SIGHUP` / `POST /v1/reload`), `nftables` `TPROXY` gateway rules, upgrades, and Grafana import instructions.

For security architecture, zero-telemetry guarantees, checksum verification, and vulnerability reporting, see [SECURITY.md](SECURITY.md).

---

## Community vs Pro (100% Offline Ed25519 Licensing)

`exit-balancer` uses **completely offline Ed25519 license tokens (`EXB1.<payload>.<sig>`)** — the binary never phones home or contacts any license server.

| Capability | Community (Free) | Pro |
|---|---|---|
| SOCKS5 (TCP + UDP) / HTTP CONNECT & Plain HTTP entry (`:20000`) | Yes | Yes |
| Per-group split-tunneling (`direct`, `block`, `only`/`except`) & hot-reload (`SIGHUP` / `POST /v1/reload`) | Yes | Yes |
| Native Linux transparent gateway (`TPROXY` TCP+UDP, QUIC SNI, `BALANCER_DNS`) | Yes | Yes |
| Automatic 64 KiB TCP & 1st-datagram UDP startup failover | Yes | Yes |
| Multilingual Admin Web UI (`:8081`, 9 languages, English default) with visual Groups/Routing editor & 1-click Pro key activation | Yes | Yes |
| Working exits limit | Up to **100** | **Unlimited** |
| Routing engine | Deterministic formula | Formula + **ML Advisers (`continuous`, `daily` GBDT, `levels`)** |
| Multi-user auth (`BALANCER_AUTO_AUTH_FILE`, up to 256 users + sticky affinity) & Encrypted TLS entry (`BALANCER_AUTO_TLS` with auto-reloading certs) | — | Yes |
| Native Prometheus `GET /metrics` (TCP + UDP) + Grafana dashboard | — | Yes |
| License verification | — | 100% offline Ed25519 (zero phone-home) |

> **Try Pro free for 7 days** (no card required), then **$1 / month** (`50 ⭐`) · **$8 / year** (`400 ⭐`) · **$15 Lifetime** (`750 ⭐`).
> Instant 24/7 delivery via Telegram Stars or USDT / TON / BTC / ETH (CryptoBot): **[@exitbalancer_bot](https://t.me/exitbalancer_bot)**
>
> Paste the issued `EXB1...` token directly in the Admin Web UI (`http://127.0.0.1:8081/` → **Status & License** → **Activate key**), or save it to `deploy/secrets/license.key`.

---

## Support & Feedback

- **Bug reports & feature requests:** [GitHub Issues](https://github.com/Vikquick/exit-balancer/issues)
- **Direct support & Pro key help (Telegram):** [@exitbalancer_support_bot](https://t.me/exitbalancer_support_bot)
- **Security disclosures:** See [SECURITY.md](SECURITY.md)

---

## License

See [LICENSE](LICENSE).
