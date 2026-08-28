#!/usr/bin/env bash
# Installs the machine agent on THIS machine so it can talk and be seen.
# Run it on every Linux machine (the broker computer too, if you want it visible):
#   sudo ./setup-machine.sh <broker-ip> <username> <password>
#
# If you run it inside the repo on the broker computer, it reads mqtt/.env
# automatically and you can just do:  sudo ./setup-machine.sh
#
# It installs the agent to /opt/machine-agent and starts it as a systemd
# service, so it survives reboots.

set -euo pipefail
cd "$(dirname "$0")"

if [ "$(id -u)" -ne 0 ]; then
    echo "Please run with sudo:  sudo ./setup-machine.sh <broker-ip> <username> <password>" >&2
    exit 1
fi

MQTT_HOST="${1:-}"
MQTT_USER="${2:-}"
MQTT_PASS="${3:-}"
MQTT_PORT="${MQTT_PORT:-1883}"

# fill in anything missing from mqtt/.env (created by setup-broker.sh)
if [ -f ".env" ]; then
    # shellcheck disable=SC1091
    . ./.env 2>/dev/null || true
    MQTT_HOST="${1:-$MQTT_HOST}"
    MQTT_USER="${2:-$MQTT_USER}"
    MQTT_PASS="${3:-$MQTT_PASS}"
fi

if [ -z "$MQTT_HOST" ]; then
    read -rp "Broker address (IP of the broker computer): " MQTT_HOST
fi
if [ -z "$MQTT_USER" ]; then
    read -rp "Broker username: " MQTT_USER
fi
if [ -z "$MQTT_PASS" ]; then
    read -rsp "Broker password: " MQTT_PASS; echo
fi

INSTALL_DIR=/opt/machine-agent

echo "==> Making sure Python 3 is installed..."
if ! command -v python3 >/dev/null 2>&1; then
    if command -v apt-get >/dev/null 2>&1; then
        apt-get update -qq && apt-get install -y -qq python3 python3-venv
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y -q python3
    else
        echo "ERROR: python3 not found and I don't know how to install it here." >&2
        exit 1
    fi
fi
# Debian/Ubuntu ship venv separately
if ! python3 -m venv --help >/dev/null 2>&1; then
    if command -v apt-get >/dev/null 2>&1; then
        apt-get update -qq && apt-get install -y -qq python3-venv
    fi
fi

echo "==> Installing the agent to $INSTALL_DIR..."
mkdir -p "$INSTALL_DIR"
cp agent/machine_agent.py agent/requirements.txt "$INSTALL_DIR/"
if [ ! -d "$INSTALL_DIR/venv" ]; then
    python3 -m venv "$INSTALL_DIR/venv"
fi
"$INSTALL_DIR/venv/bin/pip" install --quiet --upgrade pip
"$INSTALL_DIR/venv/bin/pip" install --quiet -r "$INSTALL_DIR/requirements.txt"

echo "==> Saving connection settings to /etc/machine-agent.env..."
cat > /etc/machine-agent.env <<ENV
MQTT_HOST=$MQTT_HOST
MQTT_PORT=$MQTT_PORT
MQTT_USER=$MQTT_USER
MQTT_PASS=$MQTT_PASS
INTERVAL=30
ENV
chmod 600 /etc/machine-agent.env

echo "==> Creating the systemd service..."
cat > /etc/systemd/system/machine-agent.service <<'UNIT'
[Unit]
Description=MQTT machine agent (presence + stats)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
EnvironmentFile=/etc/machine-agent.env
ExecStart=/opt/machine-agent/venv/bin/python /opt/machine-agent/machine_agent.py
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable machine-agent >/dev/null 2>&1
systemctl restart machine-agent
sleep 3

if systemctl is-active --quiet machine-agent; then
    cat <<DONE

=========================================================
  DONE - this machine ($(hostname)) is now connected!
=========================================================
  It reports to broker $MQTT_HOST every 30 seconds and
  will show up as online/offline everywhere.

  Check it:    systemctl status machine-agent
  See logs:    journalctl -u machine-agent -f
=========================================================
DONE
else
    echo "Something went wrong - check the logs with:  journalctl -u machine-agent -n 30" >&2
    exit 1
fi
