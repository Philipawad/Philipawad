#!/usr/bin/env python3
"""Live view of all your machines.

Run from the mqtt folder on any machine that can reach the broker:
    python3 monitor.py                     (reads mqtt/.env if it exists)
    python3 monitor.py --host 192.168.1.10 --user machines --password secret

Shows every machine that has ever connected, whether it is online right now,
its IP and its latest stats. Press Ctrl+C to quit.

Needs: pip install paho-mqtt
"""

import argparse
import json
import os
import sys
import time
from datetime import datetime, timezone

import paho.mqtt.client as mqtt

machines = {}  # id -> {"status": ..., "stats": {...}, "last_seen": epoch}


def load_env_file(path):
    values = {}
    try:
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    key, _, value = line.partition("=")
                    values[key.strip()] = value.strip()
    except OSError:
        pass
    return values


def parse_args():
    env_file = load_env_file(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".env"))
    parser = argparse.ArgumentParser(description="Watch all machines on the MQTT broker.")
    parser.add_argument("--host", default=os.environ.get("MQTT_HOST") or env_file.get("MQTT_HOST"))
    parser.add_argument("--port", type=int,
                        default=int(os.environ.get("MQTT_PORT") or env_file.get("MQTT_PORT") or 1883))
    parser.add_argument("--user", default=os.environ.get("MQTT_USER") or env_file.get("MQTT_USER"))
    parser.add_argument("--password", default=os.environ.get("MQTT_PASS") or env_file.get("MQTT_PASS"))
    args = parser.parse_args()
    if not args.host:
        parser.error("no broker address: use --host, or run from the folder that has mqtt/.env")
    return args


def on_message(client, userdata, msg):
    parts = msg.topic.split("/")
    if len(parts) < 3:
        return
    machine_id, kind = parts[1], parts[2]
    entry = machines.setdefault(machine_id, {"status": "?", "stats": {}})
    if kind == "availability":
        entry["status"] = msg.payload.decode("utf-8", "replace")
    elif kind == "stats":
        try:
            entry["stats"] = json.loads(msg.payload.decode("utf-8", "replace"))
            entry["last_seen"] = time.time()
        except ValueError:
            pass


def age_text(entry):
    last = entry.get("last_seen")
    if last is None:
        stats_time = entry.get("stats", {}).get("time", "")
        return stats_time[:16].replace("T", " ") if stats_time else "-"
    seconds = int(time.time() - last)
    if seconds < 60:
        return f"{seconds}s ago"
    if seconds < 3600:
        return f"{seconds // 60}m ago"
    return f"{seconds // 3600}h ago"


def draw(host):
    print("\033[2J\033[H", end="")
    now = datetime.now(timezone.utc).astimezone().strftime("%H:%M:%S")
    online = sum(1 for m in machines.values() if m["status"] == "online")
    print(f"  YOUR MACHINES  (broker: {host}, {now})   online: {online}/{len(machines)}")
    print("  " + "-" * 76)
    header = f"  {'MACHINE':<18} {'STATUS':<9} {'IP':<15} {'CPU%':>5} {'MEM%':>5} {'DISK%':>6}  {'UPDATED':<9}"
    print(header)
    print("  " + "-" * 76)
    if not machines:
        print("  (no machines yet - run setup-machine.sh on them)")
    for machine_id in sorted(machines):
        entry = machines[machine_id]
        stats = entry.get("stats", {})
        status = entry["status"]
        dot = "\033[32m● online \033[0m" if status == "online" else "\033[31m● offline\033[0m"

        def num(field):
            value = stats.get(field)
            return f"{value:.0f}" if isinstance(value, (int, float)) else "-"

        name = stats.get("host", machine_id)
        print(f"  {name:<18} {dot} {stats.get('ip', '-'):<15} "
              f"{num('cpu_percent'):>5} {num('mem_percent'):>5} {num('disk_percent'):>6}  {age_text(entry):<9}")
    print("  " + "-" * 76)
    print("  Ctrl+C to quit")
    sys.stdout.flush()


def main():
    args = parse_args()
    try:  # paho-mqtt 2.x
        client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="monitor-%d" % os.getpid())
    except (AttributeError, TypeError):  # paho-mqtt 1.x
        client = mqtt.Client(client_id="monitor-%d" % os.getpid())
    if args.user:
        client.username_pw_set(args.user, args.password or "")
    client.on_message = on_message
    try:
        client.connect(args.host, args.port, keepalive=30)
    except OSError as exc:
        print(f"Could not reach broker {args.host}:{args.port} ({exc})", file=sys.stderr)
        sys.exit(1)
    client.subscribe("machines/+/availability")
    client.subscribe("machines/+/stats")
    client.loop_start()
    try:
        while True:
            draw(args.host)
            time.sleep(1)
    except KeyboardInterrupt:
        print()
    finally:
        client.loop_stop()
        client.disconnect()


if __name__ == "__main__":
    main()
