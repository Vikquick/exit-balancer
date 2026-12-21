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

2. Start `exit-balancer` (pulls the official multi-arch `ghcr.io/vikquick/exit-balancer:v1.2.3` `scratch` image for `amd64`, `arm64`, or `arm/v7` — built automatically from the verified Release binary + `SHA256SUMS.txt`):

```bash
docker compose -f deploy/compose.quickstart.yaml up -d
```

3. Open the **Admin Web UI** (included free in Community & Pro, 9 languages with English default) at **`http://127.0.0.1:8081/`**, sign in with `deploy/secrets/admin.key`, add your upstream sources (subscription URL, pasted links, WireGuard/OpenVPN `.conf`, Clash/Xray/sing-box), and edit domain/CIDR routing groups (`proxy` / `direct` / `block` / country filters) visually in the **Groups** tab — or use the CLI:

```bash
curl -sS http://127.0.0.1:8080/healthz
curl -sS http://127.0.0.1:8080/v1/service
```

4. *(CLI alternative)* Add your first subscription or share link via API:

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

1. Get a **free 7-day Pro trial** or offline Ed25519 Pro license key (`EXB1...`) 24/7 via [@exitbalancer_bot](https://t.me/exitbalancer_bot) ($1 / month, $8 / year, or $15 Lifetime via Telegram Stars / CryptoBot).
2. **Option A — 1-click activation in the Admin Web UI (easiest):**
   - Open **`http://127.0.0.1:8081/`** → **Status & License** (for remote servers, tunnel securely via `ssh -N -L 8081:127.0.0.1:8081 user@your-server`).
   - Paste your `EXB1...` key and click **Activate key**.
   - The key is verified offline and saved automatically to `/var/lib/balancer/license.key` (`0600`) inside the state volume — surviving restarts and upgrades without editing compose files. Working exit limits and `/metrics` unlock immediately; restart once to start ML advisers and Pro proxy auth.
3. **Option B — Key file (`deploy/secrets/license.key`) + optional multi-user auth (`auto.auth`):**
   - Save the key to `deploy/secrets/license.key` and optionally create `deploy/secrets/auto.auth` with one or more `username:password` lines (up to 256 users; blank lines and `#` comments supported).
   - Make the secret files readable by container **UID `65532`**:

```bash
chmod 644 deploy/secrets/license.key deploy/secrets/auto.auth
# Or on multi-user Linux servers:
# sudo chgrp 65532 deploy/secrets/license.key deploy/secrets/auto.auth && chmod 640 deploy/secrets/license.key deploy/secrets/auto.auth
```

   - Uncomment `BALANCER_LICENSE_FILE` / `BALANCER_AUTO_AUTH_FILE` in `deploy/compose.quickstart.yaml` and restart:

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

### One-command Linux / VPS install (`systemd`)

For Debian/Ubuntu/Linux servers without Docker, inspect and run [`deploy/install.sh`](install.sh) — it auto-detects `amd64`/`arm64`/`arm`, verifies `SHA256SUMS.txt`, creates an unprivileged `exit-balancer` system user, generates `/etc/exit-balancer/admin.key`, and enables [`deploy/exit-balancer.service`](exit-balancer.service):

```bash
curl -fsSL https://raw.githubusercontent.com/Vikquick/exit-balancer/main/deploy/install.sh | sudo bash
```

Zero-downtime reload after editing `/etc/exit-balancer/groups.json`, `auto.auth`, or TLS certs:

```bash
sudo systemctl reload exit-balancer
```

### Transparent LAN Gateway (`TPROXY` TCP + UDP)

For transparent LAN routing on a Linux gateway (`arm64` for ARM64 routers/SBCs, `amd64` for x86 OpenWrt/Debian, `arm` for ARMv7), set `BALANCER_TRANSPARENT=:20001` (and uncomment `CAP_NET_ADMIN` in `exit-balancer.service` if running via systemd):

```bash
BALANCER_STATE=/var/lib/balancer \
BALANCER_JOURNAL=/tmp/balancer-journal \
BALANCER_JOURNAL_MB=20 \
BALANCER_AUTO=:20000 \
BALANCER_TRANSPARENT=:20001 \
  ./exit-balancer-linux-arm64
```

Minimal Linux `TPROXY` policy routing + `nftables` setup (replace `eth1` with your LAN interface):

```bash
# 1. Policy routing for marked TPROXY packets (TCP + UDP)
sudo ip rule add fwmark 1 lookup 100
sudo ip route add local 0.0.0.0/0 dev lo table 100

# 2. nftables prerouting rules (skip local/RFC1918 subnets, send LAN TCP+UDP to :20001)
sudo nft -f - <<'EOF'
table ip exit_balancer {
  chain prerouting {
    type filter hook prerouting priority mangle; policy accept;
    iifname != "eth1" return
    ip daddr { 0.0.0.0/8, 10.0.0.0/8, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/4, 240.0.0.0/4 } return
    meta l4proto { tcp, udp } tproxy to :20001 meta mark set 1 accept
  }
}
EOF
```

`exit-balancer` sniffs TLS SNI, HTTP `Host`, and QUIC Initial SNI non-blockingly (up to 200 ms), and optional `BALANCER_DNS` provides in-memory `IP → domain` snooping so per-domain routing policies and ML routing work transparently across TCP and UDP flows.

## 6. Upgrading

**Docker Compose:**

```bash
# Update BALANCER_VERSION (or pull latest tag) and recreate the container — state volumes are preserved:
docker compose -f deploy/compose.quickstart.yaml pull
docker compose -f deploy/compose.quickstart.yaml up -d
```

**Standalone Linux (`install.sh`):**

```bash
# Preserves /etc/exit-balancer/{admin.key,groups.json,env} and /var/lib/exit-balancer:
VERSION=v1.2.3 curl -fsSL https://raw.githubusercontent.com/Vikquick/exit-balancer/main/deploy/install.sh | sudo -E bash
```

## 7. Support & Feedback

- **Bug reports & feature requests:** [GitHub Issues](https://github.com/Vikquick/exit-balancer/issues)
- **Telegram support & license help:** [@exitbalancer_support_bot](https://t.me/exitbalancer_support_bot)
- **Security disclosures:** see [SECURITY.md](../SECURITY.md)
