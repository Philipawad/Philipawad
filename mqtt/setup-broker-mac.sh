#!/usr/bin/env bash
# Sets up the MQTT broker NATIVELY on a Mac (made for the Mac mini).
# No Docker, no containers - real Mosquitto via Homebrew, registered as a
# system service so it starts automatically at every reboot (before login).
#
# Run it once on the Mac mini:
#   cd mqtt && ./setup-broker-mac.sh
#
# Your username/password are saved in mqtt/.env (kept out of git).

set -euo pipefail
cd "$(dirname "$0")"

if [ "$(uname)" != "Darwin" ]; then
    echo "This script is for macOS. On Linux use ./setup-broker.sh instead." >&2
    exit 1
fi

if ! command -v brew >/dev/null 2>&1; then
    cat >&2 <<'NOBREW'
ERROR: Homebrew is not installed. Install it first with:

  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

then run this script again.
NOBREW
    exit 1
fi

ENV_FILE=".env"
MQTT_PORT=1883

# ---------- credentials ----------
if [ -f "$ENV_FILE" ]; then
    # shellcheck disable=SC1090
    . "$ENV_FILE"
    echo "Using existing credentials from $ENV_FILE"
fi
MQTT_USER="${MQTT_USER:-machines}"
if [ -z "${MQTT_PASS:-}" ]; then
    MQTT_PASS="$(openssl rand -hex 10)"
fi

# ---------- install mosquitto ----------
echo "==> Installing Mosquitto with Homebrew..."
brew list mosquitto >/dev/null 2>&1 || brew install mosquitto

BREW_PREFIX="$(brew --prefix)"
CONF_DIR="$BREW_PREFIX/etc/mosquitto"
CONF="$CONF_DIR/mosquitto.conf"
PASSWD="$CONF_DIR/passwd"
MOSQUITTO_BIN="$BREW_PREFIX/opt/mosquitto/sbin/mosquitto"

# ---------- configuration ----------
echo "==> Writing broker configuration..."
mkdir -p "$CONF_DIR" "$BREW_PREFIX/var/lib/mosquitto" "$BREW_PREFIX/var/log"
if [ -f "$CONF" ] && [ ! -f "$CONF.backup" ]; then
    cp "$CONF" "$CONF.backup"
fi
cat > "$CONF" <<CONF_EOF
# Written by setup-broker-mac.sh (original saved as mosquitto.conf.backup)

# Normal MQTT, reachable from the whole network
listener 1883 0.0.0.0
protocol mqtt

# MQTT over WebSockets (for web pages / dashboards)
listener 9001 0.0.0.0
protocol websockets

# Remember retained messages across restarts and reboots
persistence true
persistence_location $BREW_PREFIX/var/lib/mosquitto/

log_dest file $BREW_PREFIX/var/log/mosquitto.log
log_type warning
log_type notice

# Require username + password
allow_anonymous false
password_file $PASSWD
CONF_EOF

touch "$PASSWD"
mosquitto_passwd -b "$PASSWD" "$MQTT_USER" "$MQTT_PASS" 2>/dev/null \
    || "$BREW_PREFIX/opt/mosquitto/bin/mosquitto_passwd" -b "$PASSWD" "$MQTT_USER" "$MQTT_PASS"
chmod 700 "$PASSWD" 2>/dev/null || true

# ---------- start now + at every boot ----------
# "sudo brew services start" registers a SYSTEM LaunchDaemon:
# it starts at boot, before anyone logs in, and restarts if it crashes.
echo "==> Registering Mosquitto to start at every boot (needs your password)..."
brew services stop mosquitto >/dev/null 2>&1 || true
if sudo brew services start mosquitto; then
    START_MODE="system service (starts at every boot)"
else
    # Fallback: write our own system LaunchDaemon so it still survives reboots
    echo "==> 'sudo brew services' failed, creating the LaunchDaemon directly..."
    sudo tee /Library/LaunchDaemons/com.machines.mosquitto.plist >/dev/null <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>com.machines.mosquitto</string>
    <key>ProgramArguments</key>
    <array>
        <string>$MOSQUITTO_BIN</string>
        <string>-c</string>
        <string>$CONF</string>
    </array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
</dict>
</plist>
PLIST
    sudo chown root:wheel /Library/LaunchDaemons/com.machines.mosquitto.plist
    sudo chmod 644 /Library/LaunchDaemons/com.machines.mosquitto.plist
    sudo launchctl bootout system/com.machines.mosquitto 2>/dev/null || true
    sudo launchctl bootstrap system /Library/LaunchDaemons/com.machines.mosquitto.plist \
        || sudo launchctl load -w /Library/LaunchDaemons/com.machines.mosquitto.plist
    START_MODE="LaunchDaemon (starts at every boot)"
fi

# ---------- macOS firewall: allow mosquitto if the firewall is on ----------
FW=/usr/libexec/ApplicationFirewall/socketfilterfw
if [ -x "$FW" ] && sudo "$FW" --getglobalstate 2>/dev/null | grep -qi "enabled"; then
    echo "==> Allowing Mosquitto through the macOS firewall..."
    sudo "$FW" --add "$MOSQUITTO_BIN" >/dev/null 2>&1 || true
    sudo "$FW" --unblockapp "$MOSQUITTO_BIN" >/dev/null 2>&1 || true
fi

# ---------- test ----------
echo "==> Testing the broker..."
sleep 2
MOSQ_PUB="$BREW_PREFIX/opt/mosquitto/bin/mosquitto_pub"
command -v mosquitto_pub >/dev/null 2>&1 && MOSQ_PUB=mosquitto_pub
"$MOSQ_PUB" -h localhost -u "$MQTT_USER" -P "$MQTT_PASS" \
    -t "machines/broker/test" -m "hello from the mac mini"

# ---------- find this Mac's LAN IP ----------
LAN_IP=""
for IFACE in en0 en1 en2; do
    LAN_IP="$(ipconfig getifaddr "$IFACE" 2>/dev/null || true)"
    [ -n "$LAN_IP" ] && break
done
[ -n "$LAN_IP" ] || LAN_IP="<this-macs-ip>"

# ---------- save credentials ----------
cat > "$ENV_FILE" <<ENV
# MQTT broker credentials - keep this file private (it is ignored by git)
MQTT_HOST=$LAN_IP
MQTT_PORT=$MQTT_PORT
MQTT_USER=$MQTT_USER
MQTT_PASS=$MQTT_PASS
ENV
chmod 600 "$ENV_FILE"

cat <<DONE

=========================================================
  MQTT BROKER IS RUNNING NATIVELY ON THIS MAC
  Mode: $START_MODE
  It will start again automatically after every reboot.
=========================================================
  Address:   $LAN_IP
  Port:      $MQTT_PORT   (websockets: 9001)
  Username:  $MQTT_USER
  Password:  $MQTT_PASS

  Credentials saved to: mqtt/.env

  NEXT STEP - connect your machines:
    this Mac:        sudo ./setup-machine-mac.sh
    Linux machines:  sudo ./setup-machine.sh $LAN_IP $MQTT_USER $MQTT_PASS

  Watch everything live:   python3 monitor.py
  Check the service:       sudo brew services list
  Broker log:              $BREW_PREFIX/var/log/mosquitto.log
=========================================================
DONE
