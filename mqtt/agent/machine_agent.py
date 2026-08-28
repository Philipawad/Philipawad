#!/usr/bin/env python3
"""MQTT machine agent.

Runs on every machine. It connects to your MQTT broker and:
  * says "online" when it starts, and the broker says "offline" for it if it dies
    (Last Will) -> every machine can always be seen
  * publishes stats every INTERVAL seconds (CPU, memory, disk, IP, uptime)
  * announces itself to Home Assistant (MQTT discovery), so each machine shows
    up there automatically as a device with sensors
  * answers "ping" on machines/<name>/cmd with "pong" on machines/<name>/reply

Configuration comes from environment variables (setup-machine.sh writes them
to /etc/machine-agent.env for the systemd service):
  MQTT_HOST      broker address (required)
  MQTT_PORT      default 1883
  MQTT_USER      broker username
  MQTT_PASS      broker password
  INTERVAL       seconds between stats updates, default 30
  MACHINE_NAME   default: this machine's hostname
  HA_DISCOVERY   "0" to turn Home Assistant discovery off, default on
  HA_PREFIX      Home Assistant discovery prefix, default "homeassistant"
"""

import json
import os
import platform
import re
import socket
import sys
import time
from datetime import datetime, timezone

import paho.mqtt.client as mqtt

try:
    import psutil
except ImportError:  # stats become minimal, but presence still works
    psutil = None

AGENT_VERSION = "1.0.0"

MQTT_HOST = os.environ.get("MQTT_HOST", "")
MQTT_PORT = int(os.environ.get("MQTT_PORT", "1883"))
MQTT_USER = os.environ.get("MQTT_USER", "")
MQTT_PASS = os.environ.get("MQTT_PASS", "")
INTERVAL = max(5, int(os.environ.get("INTERVAL", "30")))
HA_DISCOVERY = os.environ.get("HA_DISCOVERY", "1") != "0"
HA_PREFIX = os.environ.get("HA_PREFIX", "homeassistant")

RAW_NAME = os.environ.get("MACHINE_NAME") or socket.gethostname()
# safe id for use inside MQTT topics and Home Assistant unique_ids
MACHINE_ID = re.sub(r"[^a-z0-9_-]+", "_", RAW_NAME.lower()).strip("_") or "machine"

BASE = f"machines/{MACHINE_ID}"
TOPIC_AVAILABILITY = f"{BASE}/availability"
TOPIC_STATS = f"{BASE}/stats"
TOPIC_INFO = f"{BASE}/info"
TOPIC_CMD = f"{BASE}/cmd"
TOPIC_REPLY = f"{BASE}/reply"

STARTED = time.time()


def now_iso():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def local_ip():
    """Find this machine's LAN IP (no traffic is actually sent)."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("8.8.8.8", 53))
        return s.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        s.close()


def collect_stats():
    stats = {
        "host": RAW_NAME,
        "ip": local_ip(),
        "os": f"{platform.system()} {platform.release()}",
        "agent_version": AGENT_VERSION,
        "time": now_iso(),
    }
    if psutil is not None:
        stats["cpu_percent"] = psutil.cpu_percent(interval=None)
        stats["mem_percent"] = psutil.virtual_memory().percent
        stats["disk_percent"] = psutil.disk_usage("/").percent
        stats["uptime_hours"] = round((time.time() - psutil.boot_time()) / 3600, 1)
    stats["agent_uptime_hours"] = round((time.time() - STARTED) / 3600, 2)
    return stats


def device_block():
    return {
        "identifiers": [f"machine_{MACHINE_ID}"],
        "name": RAW_NAME,
        "manufacturer": "Machine Agent",
        "model": "MQTT Machine Agent",
        "sw_version": AGENT_VERSION,
    }


def publish_ha_discovery(client):
    """Tell Home Assistant about this machine (retained config messages)."""
    device = device_block()

    configs = {
        f"{HA_PREFIX}/binary_sensor/{MACHINE_ID}_online/config": {
            "name": "Online",
            "unique_id": f"{MACHINE_ID}_online",
            "state_topic": TOPIC_AVAILABILITY,
            "payload_on": "online",
            "payload_off": "offline",
            "device_class": "connectivity",
            "device": device,
        }
    }

    sensors = [
        ("cpu", "CPU", "cpu_percent", "%", "mdi:cpu-64-bit"),
        ("mem", "Memory", "mem_percent", "%", "mdi:memory"),
        ("disk", "Disk", "disk_percent", "%", "mdi:harddisk"),
        ("ip", "IP address", "ip", None, "mdi:ip-network"),
    ]
    for key, label, field, unit, icon in sensors:
        cfg = {
            "name": label,
            "unique_id": f"{MACHINE_ID}_{key}",
            "state_topic": TOPIC_STATS,
            "value_template": "{{ value_json.%s }}" % field,
            "availability_topic": TOPIC_AVAILABILITY,
            "icon": icon,
            "device": device,
        }
        if unit:
            cfg["unit_of_measurement"] = unit
            cfg["state_class"] = "measurement"
        configs[f"{HA_PREFIX}/sensor/{MACHINE_ID}_{key}/config"] = cfg

    for topic, cfg in configs.items():
        client.publish(topic, json.dumps(cfg), qos=1, retain=True)


def on_connect(client, userdata, flags, reason_code, properties=None):
    print(f"[agent] connected to {MQTT_HOST}:{MQTT_PORT} as '{MACHINE_ID}'", flush=True)
    client.publish(TOPIC_AVAILABILITY, "online", qos=1, retain=True)
    info = {
        "host": RAW_NAME,
        "ip": local_ip(),
        "os": f"{platform.system()} {platform.release()} ({platform.machine()})",
        "agent_version": AGENT_VERSION,
        "started": now_iso(),
    }
    client.publish(TOPIC_INFO, json.dumps(info), qos=1, retain=True)
    if HA_DISCOVERY:
        publish_ha_discovery(client)
    client.subscribe(TOPIC_CMD, qos=1)
    client.publish(TOPIC_STATS, json.dumps(collect_stats()), qos=0, retain=True)


def on_message(client, userdata, msg):
    command = msg.payload.decode("utf-8", "replace").strip().lower()
    if command == "ping":
        reply = {"reply": "pong", "host": RAW_NAME, "time": now_iso()}
    else:
        reply = {"reply": f"unknown command: {command}", "host": RAW_NAME, "time": now_iso()}
    client.publish(TOPIC_REPLY, json.dumps(reply), qos=1)


def make_client():
    client_id = f"agent-{MACHINE_ID}"
    try:  # paho-mqtt 2.x
        client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id=client_id)
    except (AttributeError, TypeError):  # paho-mqtt 1.x
        client = mqtt.Client(client_id=client_id)
    if MQTT_USER:
        client.username_pw_set(MQTT_USER, MQTT_PASS)
    # Last Will: if this machine dies, the broker marks it offline for us
    client.will_set(TOPIC_AVAILABILITY, "offline", qos=1, retain=True)
    client.on_connect = on_connect
    client.on_message = on_message
    client.reconnect_delay_set(min_delay=1, max_delay=60)
    return client


def main():
    if not MQTT_HOST:
        print("[agent] ERROR: MQTT_HOST is not set", file=sys.stderr)
        sys.exit(1)

    client = make_client()

    # keep trying until the broker is reachable
    while True:
        try:
            client.connect(MQTT_HOST, MQTT_PORT, keepalive=30)
            break
        except OSError as exc:
            print(f"[agent] broker not reachable ({exc}), retrying in 10s", flush=True)
            time.sleep(10)

    client.loop_start()
    if psutil is not None:
        psutil.cpu_percent(interval=None)  # first call just starts the measurement
    try:
        while True:
            time.sleep(INTERVAL)
            client.publish(TOPIC_STATS, json.dumps(collect_stats()), qos=0, retain=True)
    except KeyboardInterrupt:
        pass
    finally:
        client.publish(TOPIC_AVAILABILITY, "offline", qos=1, retain=True)
        time.sleep(0.5)
        client.loop_stop()
        client.disconnect()


if __name__ == "__main__":
    main()
