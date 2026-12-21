<p align="center">
  <img src="assets/banner.jpg" alt="exit-balancer — Self-Hosted Multi-Exit Proxy & Router Gateway" width="100%">
</p>

# exit-balancer

**Self-hosted multi-exit proxy & Linux router gateway in a single static Go binary — with automatic 64 KiB failover, per-destination routing, and built-in pure-Go ML.**

Instead of manually switching between dozens of VLESS / Trojan / VMess / Shadowsocks / Hysteria2 / WireGuard / AmneziaWG nodes, point your apps, games, bots, phones, or Linux router to **one entry** (`:20000` SOCKS5 TCP+UDP / HTTP proxy, `:20443` encrypted HTTPS Proxy over TLS, or `:20001` Linux TCP+UDP `TPROXY`/`REDIRECT`) and let `exit-balancer` pick the fastest, healthiest server for every destination.

---

## Why `exit-balancer`?

Standard proxy managers rely on round-robin or global ping tests. In practice, a server with 35 ms ping can still be throttled on YouTube, blocked by Telegram, or silently stall right after TLS `ClientHello`.

`exit-balancer` solves this continuously from real traffic:

- **Zero-drop startup failover:** Buffers up to 64 KiB of the client's opening bytes (`ClientHello` / HTTP request) until the destination's first byte arrives. If an exit stalls or drops early, it seamlessly retries another server without the client noticing.
- **Per-destination grouping & health:** Tracks speed, TTFB, and failure rates per `(server, destination group)` rather than a single global ping. Automatically avoids servers that fail reachability checks for specific groups.
- **Built-in pure-Go ML (Pro):** Online SGD (`continuous`), stratified baselines (`levels`), and a zero-dependency **Gradient Boosted Decision Trees (`daily` GBDT)** trainer that learns directly from your local measurement journal — no Python, no PyTorch, no cloud API. Every adviser competes in shadow mode against the deterministic formula over a 7-day window and **only enters routing when it measurably beats the baseline**.
- **Native TCP + UDP across all engines:** Full SOCKS5 `UDP ASSOCIATE` (RFC 1928) on `:20000` and per-exit ports, plus Linux **`UDP TPROXY`** on `:20001` — enabling Discord Voice, HTTP/3 (QUIC), DNS, and online games through `xray`, `awg`, and `sing-box` exits.
- **Native Linux router mode + QUIC SNI & DNS snooping:** Built-in `TPROXY` / `REDIRECT` (`SO_ORIGINAL_DST`) listener with non-blocking TLS SNI, HTTP `Host`, and **QUIC v1/v2 Initial SNI** sniffing, plus an optional built-in **DNS forwarder (`BALANCER_DNS`)** with in-memory `IP → domain` snooping so even non-TLS games and voice flows route by domain group.
- **Encrypted remote VPS entry (`BALANCER_AUTO_TLS`):** Optional TLS 1.2/1.3 HTTPS Proxy & SOCKS5-over-TLS inbound with mandatory fail-closed authentication for direct connections from mobile clients (Shadowrocket, Happ, Clash, Surge) and laptops.
- **Privacy & security by design:** Zero telemetry, zero phone-home, no destination domains or credentials in logs, constant-time SHA-256 auth, strict certificate verification (`allowInsecure` is never silently enabled), non-root `scratch` container (`UID 65532`).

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

### Transparent Linux Router Mode (`TPROXY` / `REDIRECT`)
<p align="center">
  <img src="assets/router_tproxy.jpg" alt="Transparent Linux Router Mode TPROXY / REDIRECT" width="100%">
</p>

---

## Real Numbers (Measured in Production & 60-Day Benchmarks)

| Metric | Measured Result |
|---|---|
| Slim Docker image (`Xray` + `AmneziaWG`, `scratch`, UID `65532`) | **~55 MB** |
| Static Linux binary (`amd64` / `arm64` / `arm`) | **~39–42 MB** |
| Production homelab pool (single subscription) | **847 working exits** across **79 servers** |
| Routing decision latency (`Choose` over 100 servers × 5,000 groups) | **215 µs median** (`798 µs` p99) |
| Daily GBDT training on 60 full days (~600k records, pure Go) | **6.1 s**, **84 MB** peak heap |
| Prometheus `/metrics` external dependencies | **0** (strict low cardinality) |

---

## Supported Protocols & Formats

- **Protocols (TCP + UDP):** VLESS (TCP/RAW, WS, HTTPUpgrade, gRPC, XHTTP; TLS & REALITY), VMess (AEAD), Trojan, Shadowsocks, Hysteria2 (`salamander` + port hopping `mport`/`ports`), WireGuard, AmneziaWG, TUIC, ShadowTLS v3, AnyTLS, OpenVPN, SOCKS5, HTTP, Direct.
- **Inbounds:** SOCKS5 (`CONNECT` + `UDP ASSOCIATE`), HTTP `CONNECT` + plain HTTP/1.1 forward proxy, TLS remote HTTPS Proxy (`BALANCER_AUTO_TLS`), Linux `TPROXY`/`REDIRECT` (TCP+UDP with TLS/HTTP/QUIC SNI sniffing), optional DNS forwarder with snooping (`BALANCER_DNS`).
- **Import formats:** Subscription URLs, single share links, Base64 link lists, `wg-quick` (`.conf`), Amnezia (`vpn://`), Xray JSON, sing-box JSON, Clash/mihomo YAML.

---

## Quick Start (2 Minutes)

### Option A — Docker Compose (Recommended)

```bash
git clone https://github.com/Vikquick/exit-balancer.git
cd exit-balancer

# 1. Create an admin key for managing sources
mkdir -p deploy/secrets && chmod 700 deploy/secrets
openssl rand -hex 32 > deploy/secrets/admin.key && chmod 600 deploy/secrets/admin.key

# 2. Build & start the verified scratch container (downloads v1.1.0 binary + checks SHA256)
docker compose -f deploy/compose.quickstart.yaml up -d --build

# 3. Verify health & edition status
curl -sS http://127.0.0.1:8080/healthz
curl -sS http://127.0.0.1:8080/v1/service

# 4. Add a subscription or share link
KEY="$(cat deploy/secrets/admin.key)"
curl -sS -X POST http://127.0.0.1:8080/v1/sources \
  -H "Authorization: Bearer ${KEY}" \
  -H "Content-Type: application/json" \
  -d '{"kind":"subscription","url":"https://example.com/your-sub"}'

# 5. Route traffic through the single common entry (SOCKS5 or HTTP CONNECT)
curl -sS --proxy socks5h://127.0.0.1:20000 https://www.cloudflare.com/cdn-cgi/trace
```

Launch with pre-provisioned **Prometheus + Grafana** (23-panel dashboard covering pool, failover, traffic budget, and ML vs Formula MSE):

```bash
docker compose -f deploy/compose.quickstart.yaml --profile monitoring up -d --build
# Grafana → http://127.0.0.1:3000 (admin / admin)
```

### Option B — Standalone Static Binary (VPS / OpenWrt / Debian Router)

Download from [Releases](https://github.com/Vikquick/exit-balancer/releases/latest) (`exit-balancer-linux-amd64`, `arm64`, or `arm`) and verify `SHA256SUMS.txt`:

```bash
curl -fsSLO https://github.com/Vikquick/exit-balancer/releases/download/v1.1.0/exit-balancer-linux-amd64
curl -fsSLO https://github.com/Vikquick/exit-balancer/releases/download/v1.1.0/SHA256SUMS.txt
sha256sum -c --ignore-missing SHA256SUMS.txt
chmod +x exit-balancer-linux-amd64

BALANCER_STATE=./state BALANCER_JOURNAL=./journal BALANCER_AUTO=:20000 \
  ./exit-balancer-linux-amd64
```

See [deploy/README.md](deploy/README.md) for Pro activation, VPS proxy auth, router `TPROXY`/`REDIRECT`, and Grafana import instructions.

---

## Community vs Pro (100% Offline Ed25519 Licensing)

`exit-balancer` uses **completely offline Ed25519 license tokens (`EXB1.<payload>.<sig>`)** — the binary never phones home or contacts any license server.

| Capability | Community (Free) | Pro |
|---|---|---|
| SOCKS5 (TCP + UDP) / HTTP CONNECT & Plain HTTP entry (`:20000`) | Yes | Yes |
| Native Linux transparent router (`TPROXY` TCP+UDP, QUIC SNI, `BALANCER_DNS`) | Yes | Yes |
| Automatic 64 KiB startup retry & per-group health | Yes | Yes |
| Working exits limit | Up to **100** | **Unlimited** |
| Routing engine | Deterministic formula | Formula + **ML Advisers (`continuous`, `daily` GBDT, `levels`)** |
| Admin Web UI (`BALANCER_ADMIN_LISTEN`) | — | Yes |
| Common-entry auth (`BALANCER_AUTO_AUTH`) & Encrypted TLS entry (`BALANCER_AUTO_TLS`) | — | Yes |
| Native Prometheus `GET /metrics` + Grafana dashboard | — | Yes |
| License verification | — | 100% offline Ed25519 (zero phone-home) |

> **Get a Pro key automatically 24/7** (Telegram Stars or USDT / TON / BTC / ETH via CryptoBot): **[@exitbalancer_bot](https://t.me/exitbalancer_bot)**
>
> Early Bird v1.0 pricing: **$9 / month** (`450 ⭐`) · **$69 / year** (`3500 ⭐`) · **$129 Lifetime** (`6500 ⭐`).
> Save the issued `EXB1...` token into `deploy/secrets/license.key`, uncomment `BALANCER_LICENSE_FILE` in `deploy/compose.quickstart.yaml`, and restart.

---

## License

See [LICENSE](LICENSE).
