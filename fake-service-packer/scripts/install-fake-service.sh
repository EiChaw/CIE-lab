#!/usr/bin/env bash
# Runs as root on the Packer build instance (see execute_command).
set -euo pipefail

: "${FAKE_SERVICE_VERSION:?}" "${SERVICE_NAME:?}" "${SERVICE_MESSAGE:?}" "${LISTEN_PORT:?}"
UPSTREAM_URIS="${UPSTREAM_URIS:-}"

echo ">>> Building AMI for ${SERVICE_NAME} (port ${LISTEN_PORT}, upstream '${UPSTREAM_URIS}')"

# Wait for cloud-init so apt is not locked
cloud-init status --wait >/dev/null || true

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y --no-install-recommends unzip curl ca-certificates
apt-get upgrade -y

# --- SSM agent check (Ubuntu ships it as a snap; fail the build if missing) ---
if ! snap list amazon-ssm-agent >/dev/null 2>&1; then
  echo ">>> ERROR: amazon-ssm-agent snap is not installed" >&2
  exit 1
fi
if ! snap services amazon-ssm-agent | grep -q 'enabled'; then
  echo ">>> ERROR: amazon-ssm-agent is installed but not enabled at boot" >&2
  exit 1
fi
echo ">>> amazon-ssm-agent present: $(snap list amazon-ssm-agent | awk 'NR==2 {print $2}')"

# --- binary ------------------------------------------------------------------
tmp="$(mktemp -d)"
curl -fsSL -o "${tmp}/fake-service.zip" \
  "https://github.com/nicholasjackson/fake-service/releases/download/v${FAKE_SERVICE_VERSION}/fake_service_linux_amd64.zip"
unzip -o "${tmp}/fake-service.zip" -d "${tmp}"
install -m 0755 "${tmp}/fake-service" /usr/local/bin/fake-service
rm -rf "${tmp}"

# --- service user ------------------------------------------------------------
id fake-service >/dev/null 2>&1 || \
  useradd --system --no-create-home --shell /usr/sbin/nologin fake-service

# --- per-service config ------------------------------------------------------
install -d -m 0755 /etc/fake-service
cat > /etc/fake-service/fake-service.env <<EOF
NAME=${SERVICE_NAME}
MESSAGE=${SERVICE_MESSAGE}
LISTEN_ADDR=0.0.0.0:${LISTEN_PORT}
UPSTREAM_URIS=${UPSTREAM_URIS}
LOG_FORMAT=text
EOF
chmod 0644 /etc/fake-service/fake-service.env

# --- systemd -----------------------------------------------------------------
install -m 0644 /tmp/fake-service.service /etc/systemd/system/fake-service.service
rm -f /tmp/fake-service.service
systemctl daemon-reload
systemctl enable fake-service
systemctl restart fake-service

# --- smoke test (fails the build if the service doesn't come up) ---------------
for i in $(seq 1 15); do
  if curl -fsS "http://127.0.0.1:${LISTEN_PORT}/health"; then
    echo; echo ">>> ${SERVICE_NAME} healthy"
    break
  fi
  [ "$i" -eq 15 ] && { journalctl -u fake-service --no-pager | tail -50; exit 1; }
  sleep 2
done

# --- clean up before snapshot ------------------------------------------------
systemctl stop fake-service
apt-get clean
rm -rf /var/lib/apt/lists/*
cloud-init clean --logs || true
