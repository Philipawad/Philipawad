#!/usr/bin/env bash
# Installs the machine agent NATIVELY on a Mac so it can talk and be seen.
# It runs as a system LaunchDaemon: starts at every boot (before login) and
# restarts automatically if it stops. No containers.
#
#   sudo ./setup-machine-mac.sh <broker-ip> <username> <password>
#
# On the broker Mac itself (where mqtt/.env exists) you can just run:
#   sudo ./setup-machine-mac.sh

set -euo pipefail
cd "$(dirname "$0")"

if [ "$(uname)" != "Darwin" ]; then
    echo "This script is for macOS. On Linux use ./setup-machine.sh instead." >&2
    exit 1
fi
if [ "$(id -u)" -ne 0 ]; then
    echo "Please run with sudo:  sudo ./setup-machine-mac.sh <broker-ip> <username> <password>" >&2
    exit 1
fi

MQTT_HOST="${1:-}"
MQTT_USER="${2:-}"
MQTT_PASS="${3:-}"
MQTT_PORT="${MQTT_PORT:-1883}"

# fill in anything missing from mqtt/.env (created by setup-broker-mac.sh)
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

# if the broker runs on THIS machine, talk to it on localhost so it also
# works when the LAN IP changes
for IFACE in en0 en1 en2; do
    MY_IP="$(ipconfig getifaddr "$IFACE" 2>/dev/null || true)"
    if [ -n "$MY_IP" ] && [ "$MY_IP" = "$MQTT_HOST" ]; then
        MQTT_HOST=127.0.0.1
        break
    fi
done

INSTALL_DIR=/opt/machine-agent

echo "==> Checking Python 3..."
PYTHON3="$(command -v python3 || true)"
if [ -z "$PYTHON3" ]; then
    echo "ERROR: python3 not found. Install it with 'brew install python' and run again." >&2
    exit 1
fi

echo "==> Installing the agent to $INSTALL_DIR..."
mkdir -p "$INSTALL_DIR"
cp agent/machine_agent.py agent/requirements.txt "$INSTALL_DIR/"
if [ ! -d "$INSTALL_DIR/venv" ]; then
    "$PYTHON3" -m venv "$INSTALL_DIR/venv"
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

echo "==> Creating the LaunchDaemon (auto-start at every boot)..."
PLIST=/Library/LaunchDaemons/com.machines.agent.plist
cat > "$PLIST" <<'PLIST_EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>com.machines.agent</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/sh</string>
        <string>-c</string>
        <string>set -a; . /etc/machine-agent.env; exec /opt/machine-agent/venv/bin/python /opt/machine-agent/machine_agent.py</string>
    </array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>StandardOutPath</key><string>/var/log/machine-agent.log</string>
    <key>StandardErrorPath</key><string>/var/log/machine-agent.log</string>
</dict>
</plist>
PLIST_EOF
chown root:wheel "$PLIST"
chmod 644 "$PLIST"

launchctl bootout system/com.machines.agent 2>/dev/null || true
launchctl bootstrap system "$PLIST" 2>/dev/null || launchctl load -w "$PLIST"
sleep 3

if launchctl print system/com.machines.agent 2>/dev/null | grep -q "state = running"; then
    STATUS_LINE="service is running"
else
    STATUS_LINE="service registered - check /var/log/machine-agent.log if it does not appear"
fi

cat <<DONE

=========================================================
  DONE - this Mac ($(hostname)) is now connected!
  ($STATUS_LINE)
=========================================================
  It reports to broker $MQTT_HOST every 30 seconds,
  starts automatically at every boot, and will show up
  as online/offline everywhere.

  Check it:   sudo launchctl print system/com.machines.agent
  See logs:   tail -f /var/log/machine-agent.log
=========================================================
DONE
