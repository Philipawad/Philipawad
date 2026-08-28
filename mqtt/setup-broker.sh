#!/usr/bin/env bash
# Sets up the MQTT broker (Mosquitto) on THIS computer.
# Run it once, on the one computer that will be the "post office" for all machines:
#   cd mqtt && ./setup-broker.sh
#
# It uses Docker if you have it, otherwise it installs Mosquitto with apt.
# Your username/password are saved in mqtt/.env (kept out of git).

set -euo pipefail
cd "$(dirname "$0")"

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
    if command -v openssl >/dev/null 2>&1; then
        MQTT_PASS="$(openssl rand -hex 10)"
    else
        MQTT_PASS="$(tr -dc 'a-z0-9' < /dev/urandom | head -c 20)"
    fi
fi

# ---------- find this computer's LAN IP ----------
LAN_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
[ -n "$LAN_IP" ] || LAN_IP="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{print $7; exit}')"
[ -n "$LAN_IP" ] || LAN_IP="<this-computers-ip>"

MODE=""
SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO="sudo"

if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    # ---------- Docker path ----------
    MODE="docker"
    if docker compose version >/dev/null 2>&1; then
        COMPOSE="docker compose"
    elif command -v docker-compose >/dev/null 2>&1; then
        COMPOSE="docker-compose"
    else
        echo "ERROR: Docker is installed but 'docker compose' is missing." >&2
        exit 1
    fi

    echo "==> Creating broker password file..."
    docker run --rm -v "$PWD/mosquitto/config:/mosquitto/config" eclipse-mosquitto:2 \
        mosquitto_passwd -c -b /mosquitto/config/passwd "$MQTT_USER" "$MQTT_PASS"
    chmod 644 mosquitto/config/passwd 2>/dev/null || $SUDO chmod 644 mosquitto/config/passwd

    echo "==> Starting the broker..."
    $COMPOSE up -d
    sleep 3

    echo "==> Testing the broker..."
    docker exec mqtt-broker mosquitto_pub -h localhost -u "$MQTT_USER" -P "$MQTT_PASS" \
        -t "machines/broker/test" -m "hello from the broker"

elif command -v apt-get >/dev/null 2>&1; then
    # ---------- plain Linux path (no Docker) ----------
    MODE="apt"
    echo "==> Installing Mosquitto with apt..."
    $SUDO apt-get update -qq
    $SUDO apt-get install -y -qq mosquitto mosquitto-clients

    echo "==> Writing broker configuration..."
    $SUDO tee /etc/mosquitto/conf.d/machines.conf >/dev/null <<CONF
listener 1883 0.0.0.0
protocol mqtt

listener 9001 0.0.0.0
protocol websockets

allow_anonymous false
password_file /etc/mosquitto/passwd
CONF
    $SUDO touch /etc/mosquitto/passwd
    $SUDO mosquitto_passwd -b /etc/mosquitto/passwd "$MQTT_USER" "$MQTT_PASS"
    $SUDO chown mosquitto: /etc/mosquitto/passwd 2>/dev/null || true
    $SUDO chmod 640 /etc/mosquitto/passwd

    echo "==> Starting the broker..."
    $SUDO systemctl enable mosquitto >/dev/null 2>&1 || true
    $SUDO systemctl restart mosquitto
    sleep 2

    echo "==> Testing the broker..."
    mosquitto_pub -h localhost -u "$MQTT_USER" -P "$MQTT_PASS" \
        -t "machines/broker/test" -m "hello from the broker"
else
    echo "ERROR: neither Docker nor apt found. Install Docker and run this again." >&2
    exit 1
fi

# ---------- save credentials ----------
cat > "$ENV_FILE" <<ENV
# MQTT broker credentials - keep this file private (it is ignored by git)
MQTT_HOST=$LAN_IP
MQTT_PORT=$MQTT_PORT
MQTT_USER=$MQTT_USER
MQTT_PASS=$MQTT_PASS
ENV
chmod 600 "$ENV_FILE"

# ---------- open firewall if ufw is active ----------
if command -v ufw >/dev/null 2>&1 && $SUDO ufw status 2>/dev/null | grep -q "Status: active"; then
    echo "==> Opening firewall ports 1883 and 9001..."
    $SUDO ufw allow 1883/tcp >/dev/null
    $SUDO ufw allow 9001/tcp >/dev/null
fi

cat <<DONE

=========================================================
  MQTT BROKER IS RUNNING  (mode: $MODE)
=========================================================
  Address:   $LAN_IP
  Port:      $MQTT_PORT   (websockets: 9001)
  Username:  $MQTT_USER
  Password:  $MQTT_PASS

  Credentials saved to: mqtt/.env

  NEXT STEP - on EVERY machine you want to connect, copy
  this repo (or just the mqtt folder) and run:

    sudo ./setup-machine.sh $LAN_IP $MQTT_USER $MQTT_PASS

  Then watch all your machines live with:

    python3 monitor.py
=========================================================
DONE
