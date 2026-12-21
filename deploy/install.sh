#!/usr/bin/env bash
# Standalone Linux installer & upgrader for exit-balancer (systemd).
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/Vikquick/exit-balancer/main/deploy/install.sh | sudo bash
#   VERSION=v1.2.2 curl -fsSL https://raw.githubusercontent.com/Vikquick/exit-balancer/main/deploy/install.sh | sudo -E bash
#
# Re-running upgrades /usr/local/bin/exit-balancer while preserving existing
# /etc/exit-balancer/{admin.key,groups.json,env} and /var/lib/exit-balancer.
set -euo pipefail

REPO="Vikquick/exit-balancer"
VERSION="${VERSION:-v1.2.2}"
BIN_PATH="/usr/local/bin/exit-balancer"
ETC_DIR="/etc/exit-balancer"
STATE_DIR="/var/lib/exit-balancer"
JOURNAL_DIR="/var/lib/exit-balancer-journal"
UNIT_PATH="/etc/systemd/system/exit-balancer.service"
SVC_USER="exit-balancer"

if [ "$(id -u)" -ne 0 ]; then
	echo "error: run this installer as root (e.g. with sudo)" >&2
	exit 1
fi

for cmd in curl sha256sum openssl; do
	if ! command -v "$cmd" >/dev/null 2>&1; then
		echo "error: required command '$cmd' not found" >&2
		exit 1
	fi
done

case "$(uname -m)" in
x86_64 | amd64) ARCH="amd64" ;;
aarch64 | arm64) ARCH="arm64" ;;
armv7l | armv7 | armhf) ARCH="arm" ;;
*)
	echo "error: unsupported architecture '$(uname -m)' (supported: amd64, arm64, armv7)" >&2
	exit 1
	;;
esac

if ! printf '%s' "$VERSION" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'; then
	echo "error: invalid VERSION='$VERSION' (expected e.g. v1.2.0)" >&2
	exit 1
fi

TMP="$(mktemp -d /tmp/exit-balancer-install-XXXXXX)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

BASE_RELEASE="https://github.com/${REPO}/releases/download/${VERSION}"
BASE_RAW="https://raw.githubusercontent.com/${REPO}/main/deploy"
BIN_NAME="exit-balancer-linux-${ARCH}"

echo "== Downloading ${BIN_NAME} (${VERSION}) and SHA256SUMS.txt"
curl -fsSL "${BASE_RELEASE}/${BIN_NAME}" -o "${TMP}/${BIN_NAME}"
curl -fsSL "${BASE_RELEASE}/SHA256SUMS.txt" -o "${TMP}/SHA256SUMS.txt"

echo "== Verifying SHA256 checksum"
(cd "$TMP" && grep " ${BIN_NAME}\$" SHA256SUMS.txt | sha256sum -c -)

echo "== Ensuring system user '${SVC_USER}' and directories"
if ! id -u "$SVC_USER" >/dev/null 2>&1; then
	useradd --system --no-create-home --shell /usr/sbin/nologin "$SVC_USER"
fi

install -d -m 0750 -o root -g "$SVC_USER" "$ETC_DIR"
install -d -m 0700 -o "$SVC_USER" -g "$SVC_USER" "$STATE_DIR" "$JOURNAL_DIR"

SCRIPT_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
	SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

fetch_deploy_file() {
	local name="$1" dest="$2"
	if [ -n "$SCRIPT_DIR" ] && [ -f "${SCRIPT_DIR}/${name}" ]; then
		cp "${SCRIPT_DIR}/${name}" "$dest"
	else
		curl -fsSL "${BASE_RAW}/${name}" -o "$dest"
	fi
}

if [ ! -f "${ETC_DIR}/groups.json" ]; then
	echo "== Installing default ${ETC_DIR}/groups.json"
	fetch_deploy_file "groups.json" "${TMP}/groups.json"
	install -m 0640 -o root -g "$SVC_USER" "${TMP}/groups.json" "${ETC_DIR}/groups.json"
else
	echo "== Keeping existing ${ETC_DIR}/groups.json"
fi

if [ ! -f "${ETC_DIR}/admin.key" ]; then
	echo "== Generating ${ETC_DIR}/admin.key (0640 root:${SVC_USER})"
	(umask 077 && openssl rand -hex 32 > "${TMP}/admin.key")
	install -m 0640 -o root -g "$SVC_USER" "${TMP}/admin.key" "${ETC_DIR}/admin.key"
else
	echo "== Keeping existing ${ETC_DIR}/admin.key"
fi

if [ ! -f "${ETC_DIR}/env" ]; then
	cat > "${TMP}/env" <<'EOF'
# Optional exit-balancer overrides (read by exit-balancer.service).
# Uncomment and reload/restart the service after editing:
#   sudo systemctl restart exit-balancer
#
# Pro license (or activate in 1 click inside http://127.0.0.1:8081/ -> Status & License):
# BALANCER_LICENSE_FILE=/etc/exit-balancer/license.key
#
# Multi-user proxy auth (up to 256 user:pass lines, hot-reloadable):
# BALANCER_AUTO_AUTH_FILE=/etc/exit-balancer/auto.auth
#
# Encrypted remote HTTPS Proxy / SOCKS5-over-TLS (requires auth + Pro):
# BALANCER_AUTO_TLS=:20443
# BALANCER_AUTO_TLS_CERT=/etc/exit-balancer/tls.crt
# BALANCER_AUTO_TLS_KEY=/etc/exit-balancer/tls.key
#
# Linux transparent gateway mode (also enable CAP_NET_ADMIN in unit):
# BALANCER_TRANSPARENT=:20001
# BALANCER_DNS=127.0.0.1:20053
EOF
	install -m 0640 -o root -g "$SVC_USER" "${TMP}/env" "${ETC_DIR}/env"
else
	echo "== Keeping existing ${ETC_DIR}/env"
fi

echo "== Installing ${BIN_PATH}"
install -m 0755 -o root -g root "${TMP}/${BIN_NAME}" "$BIN_PATH"

if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
	echo "== Installing and starting systemd unit (${UNIT_PATH})"
	fetch_deploy_file "exit-balancer.service" "${TMP}/exit-balancer.service"
	install -m 0644 -o root -g root "${TMP}/exit-balancer.service" "$UNIT_PATH"
	systemctl daemon-reload
	systemctl enable exit-balancer >/dev/null 2>&1 || true
	systemctl restart exit-balancer

	echo "== Waiting for http://127.0.0.1:8080/healthz"
	ready=0
	for _ in $(seq 1 30); do
		if curl -sf http://127.0.0.1:8080/healthz >/dev/null 2>&1; then
			ready=1
			break
		fi
		sleep 0.5
	done
	if [ "$ready" -eq 1 ]; then
		echo "== exit-balancer ${VERSION} is up and healthy!"
	else
		echo "warning: service started but /healthz did not answer within 15s; check: journalctl -u exit-balancer -n 50" >&2
	fi
else
	echo "== systemd not detected; binary installed at ${BIN_PATH}"
fi

cat <<EOF

Next steps:
  1. Open Admin Web UI: http://127.0.0.1:8081/ (sign in with key from ${ETC_DIR}/admin.key)
  2. Check status:      curl -sS http://127.0.0.1:8080/v1/service
  3. Add via CLI:
       KEY="\$(sudo cat ${ETC_DIR}/admin.key)"
       curl -sS -X POST http://127.0.0.1:8080/v1/sources \\
         -H "Authorization: Bearer \${KEY}" \\
         -H "Content-Type: application/json" \\
         -d '{"kind":"subscription","url":"https://example.com/sub"}'
  4. Test entry:        curl -sS --proxy socks5h://127.0.0.1:20000 https://www.cloudflare.com/cdn-cgi/trace
  5. Live reload:       sudo systemctl reload exit-balancer
EOF
