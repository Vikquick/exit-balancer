# Deployment & Monitoring Guide

## 1. Quick Start (Docker Compose)

1. Create the secrets directory and an admin key (note: the container runs as non-root **UID `65532`**, so files in `deploy/secrets` must be readable by `65532`):

```bash
mkdir -p deploy/secrets
openssl rand -hex 32 > deploy/secrets/admin.key
chmod 755 deploy/secrets && chmod 644 deploy/secrets/admin.key
# Optional hardening on multi-user Linux servers (keeps files unreadable to other local users):
# sudo chgrp -R 65532 deploy/secrets && chmod 750 deploy/secrets && chmod 640 deploy/secrets/*
```

2. Start `exit-balancer` (pulls the official multi-arch `ghcr.io/vikquick/exit-balancer:v1.2.0` `scratch` image for `amd64`, `arm64`, or `arm/v7` — built automatically from the verified Release binary + `SHA256SUMS.txt`):

```bash
docker compose -f deploy/compose.quickstart.yaml up -d
```

3. Verify status:

```bash
curl -sS http://127.0.0.1:8080/healthz
curl -sS http://127.0.0.1:8080/v1/service
```

4. Add your first subscription or share link:

```bash
KEY="$(cat deploy/secrets/admin.key)"
curl -sS -X POST http://127.0.0.1:8080/v1/sources \
  -H "Authorization: Bearer ${KEY}" \
  -H "Content-Type: application/json" \
  -d '{"kind":"subscription","url":"https://example.com/sub"}'
```

5. Test the common entry (`:20000`, supports SOCKS5 TCP+UDP and HTTP CONNECT):

```bash
curl -sS --proxy socks5h://127.0.0.1:20000 https://www.cloudflare.com/cdn-cgi/trace
```

> **Note on SOCKS5 UDP (`UDP ASSOCIATE`) in Docker:** RFC 1928 allocates an ephemeral UDP relay port per session. Other containers on the same Docker network can use UDP out of the box; to use SOCKS5 UDP from the host machine, run with `network_mode: host` or use the standalone static binary ([`exit-balancer.service`](exit-balancer.service)).

## 2. Activating Pro Edition

1. Get an offline Ed25519 Pro license key (`EXB1...`) 24/7 via [@exitbalancer_bot](https://t.me/exitbalancer_bot).
2. Save the key to `deploy/secrets/license.key`.
3. *(Optional, recommended for public VPS)* Create `deploy/secrets/auto.auth` with one or more `username:password` lines (up to 256 users; blank lines and `#` comments supported) to protect `:20000` and `:20443` with constant-time SOCKS5 RFC 1929 / HTTP 407 authentication and per-user sticky exit affinity.
4. Uncomment the Pro lines in `deploy/compose.quickstart.yaml`:
   - `BALANCER_LICENSE_FILE: "/run/secrets/license.key"`
   - `BALANCER_ADMIN_LISTEN: ":8081"`
   - `BALANCER_AUTO_AUTH_FILE: "/run/secrets/auto.auth"`
5. Restart:

```bash
docker compose -f deploy/compose.quickstart.yaml up -d
```

## 3. Prometheus + Grafana (One Command)

```bash
docker compose -f deploy/compose.quickstart.yaml --profile monitoring up -d
```

- **Grafana:** `http://127.0.0.1:3000` (`admin` / `admin` — override via `GRAFANA_USER` / `GRAFANA_PASSWORD` before exposing beyond localhost) — the 25-panel **exit-balancer** dashboard (including TCP + UDP/QUIC telemetry and ML vs Formula MSE) loads automatically on the home screen.
- **Prometheus:** `http://127.0.0.1:9090` scraping `GET /metrics` every 15s.

To import into an existing Grafana instance, upload [grafana/exit-balancer-dashboard.json](grafana/exit-balancer-dashboard.json) (`Dashboards → New → Import`).

## 4. Zero-Downtime Hot Reload (`SIGHUP` / `POST /v1/reload`)

You can update `groups.json` (per-group `mode: "direct" | "block" | "proxy"` and `only`/`except` country filters), `BALANCER_AUTO_AUTH_FILE` users, and `BALANCER_AUTO_TLS` certificates without dropping active connections:

```bash
# Via HTTP API (requires admin key)
KEY="$(cat deploy/secrets/admin.key)"
curl -sS -X POST http://127.0.0.1:8080/v1/reload \
  -H "Authorization: Bearer ${KEY}"

# Or send SIGHUP directly to the container / process
docker compose -f deploy/compose.quickstart.yaml kill -s HUP balancer
```

Reloads are atomic all-or-nothing: if any file is malformed, `exit-balancer` returns HTTP `400` and keeps the previous settings active. TLS certificates on `BALANCER_AUTO_TLS` are also polled automatically every 30 seconds for seamless Let's Encrypt renewals.

## 5. Standalone Linux / systemd & Transparent Gateway Mode (`BALANCER_TRANSPARENT`)

For VPS or Linux router deployments without Docker, use the hardened systemd unit [`deploy/exit-balancer.service`](exit-balancer.service) (runs as a dedicated unprivileged `exit-balancer` user with `systemctl reload exit-balancer` mapped to `SIGHUP` hot-reload).

For transparent LAN routing on a Linux gateway (`arm64` for ARM64 routers/SBCs, `amd64` for x86 OpenWrt/Debian, `arm` for ARMv7), enable `BALANCER_TRANSPARENT=:20001` (and `CAP_NET_ADMIN` for `TPROXY`):

```bash
BALANCER_STATE=/var/lib/balancer \
BALANCER_JOURNAL=/tmp/balancer-journal \
BALANCER_JOURNAL_MB=20 \
BALANCER_AUTO=:20000 \
BALANCER_TRANSPARENT=:20001 \
  ./exit-balancer-linux-arm64
```

Redirect LAN TCP/UDP traffic with `iptables` (`REDIRECT --to-ports 20001` / `TPROXY --on-port 20001`) or `nftables` (`tproxy to :20001`). `exit-balancer` sniffs TLS SNI, HTTP `Host`, and QUIC Initial SNI non-blockingly (up to 200 ms), and optional `BALANCER_DNS` provides in-memory `IP → domain` snooping so per-domain routing policies and ML routing work transparently across TCP and UDP flows.
