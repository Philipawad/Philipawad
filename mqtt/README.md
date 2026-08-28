# 🏠 MQTT for all your machines

This folder makes all your machines **talk to each other** and **be seen** — who is
online, who is offline, CPU, memory, disk, IP — and they show up in **Home Assistant**
automatically.

How it works, in one picture:

```
                    ┌─────────────────────┐
   office-pc  ────► │                     │ ◄────  laptop
                    │    MQTT BROKER      │
   server     ────► │   (the post office) │ ◄────  raspberry-pi
                    │                     │
                    └──────────┬──────────┘
                               │
              Home Assistant / monitor.py see everything
```

- **The broker** is the post office. It runs on ONE computer that is always on.
- **The agent** is a tiny program on EVERY machine. It says *"I'm here!"* and sends
  its stats every 30 seconds. If a machine dies, the broker marks it **offline**
  automatically (Last Will) — so you always see the truth.

---

## Step 1 — Set up the broker (one computer, one time)

Pick one computer that is always on. Copy this repo onto it, then:

**On a Mac (like the Mac mini) — native install, no Docker:**

```bash
cd mqtt
./setup-broker-mac.sh
```

It installs the real Mosquitto with Homebrew and registers it as a **system
service that starts automatically at every reboot** (before anyone logs in).

**On a Linux computer / server:**

```bash
cd mqtt
./setup-broker.sh
```

It uses Docker if you have it (otherwise it installs Mosquitto with apt) and
also starts automatically at every reboot.

Both create a username + password and print them at the end. **The password is
saved in `mqtt/.env`** so you don't need to remember it.

## Step 2 — Connect every machine

On **each** machine (also the broker computer itself, so it is visible too),
copy this repo and run the command that Step 1 printed:

```bash
# Mac:
cd mqtt
sudo ./setup-machine-mac.sh <broker-ip> <username> <password>

# Linux:
cd mqtt
sudo ./setup-machine.sh <broker-ip> <username> <password>
```

That's it. The agent installs itself as a service, **starts on every boot**, and
reconnects by itself if the network drops. On the broker computer you can even
skip the three values — it reads them from `mqtt/.env`.

**Windows / Mac machine?** No service script yet, but the agent runs anywhere Python runs:

```bash
pip install paho-mqtt psutil
set MQTT_HOST=<broker-ip>          # Mac/Linux: export MQTT_HOST=<broker-ip>
set MQTT_USER=<username>
set MQTT_PASS=<password>
python agent/machine_agent.py
```

## Step 3 — See all your machines

**In the terminal** (from the `mqtt` folder, on any machine):

```bash
python3 monitor.py
```

```
  YOUR MACHINES  (broker: 192.168.1.10, 18:32:05)   online: 2/3
  ----------------------------------------------------------------------------
  MACHINE            STATUS    IP               CPU%  MEM%  DISK%   UPDATED
  ----------------------------------------------------------------------------
  office-pc          ● online  192.168.1.23       12    45     71   8s ago
  raspberry-pi       ● online  192.168.1.40        3    22     38   14s ago
  old-laptop         ● offline 192.168.1.51        -     -      -   2h ago
```

**In Home Assistant:** Settings → Devices & services → Add integration → **MQTT** →
enter the broker IP, username and password from Step 1. Every machine then appears
by itself as a device with *Online*, *CPU*, *Memory*, *Disk* and *IP* sensors —
ready for dashboards and automations ("if the server goes offline, notify me").

**With an app:** [MQTT Explorer](https://mqtt-explorer.com/) is a nice free program
to look at everything flowing through the broker.

---

## How machines talk (topics)

| Topic | What it is |
|---|---|
| `machines/<name>/availability` | `online` / `offline` (automatic) |
| `machines/<name>/stats` | JSON with CPU, memory, disk, IP, uptime |
| `machines/<name>/info` | hostname, OS, agent version |
| `machines/<name>/cmd` | send `ping` here... |
| `machines/<name>/reply` | ...and the machine answers `pong` here |

Try it from any machine (uses `mosquitto-clients`):

```bash
# listen to everything
mosquitto_sub -h <broker-ip> -u <user> -P <pass> -t 'machines/#' -v

# poke a machine
mosquitto_pub -h <broker-ip> -u <user> -P <pass> -t 'machines/office-pc/cmd' -m ping

# send your own messages between machines on any topic you like
mosquitto_pub -h <broker-ip> -u <user> -P <pass> -t 'chat/kitchen' -m "dinner is ready"
```

## If something doesn't work

| Problem | Fix |
|---|---|
| Machine can't connect | Is port 1883 open on the broker? Linux: `sudo ufw allow 1883/tcp` |
| "Connection refused: not authorised" | Wrong username/password — check `mqtt/.env` on the broker |
| Agent not running (Linux) | `systemctl status machine-agent` and `journalctl -u machine-agent -f` |
| Agent not running (Mac) | `sudo launchctl print system/com.machines.agent` and `tail -f /var/log/machine-agent.log` |
| Broker not running (Mac) | `sudo brew services list` and look in `$(brew --prefix)/var/log/mosquitto.log` |
| Broker not running (Docker) | `docker ps`, `docker logs mqtt-broker` |
| Broker not running (apt) | `systemctl status mosquitto` |
| Machine shows offline but is on | Restart the agent — Linux: `sudo systemctl restart machine-agent`, Mac: `sudo launchctl kickstart -k system/com.machines.agent` |

## Good to know

- Passwords live only in `mqtt/.env` (broker) and `/etc/machine-agent.env` (machines).
  They are **not** committed to git.
- The broker keeps the last message of each machine (*retained*), so even machines
  that are offline right now still show up in lists.
- Port `1883` is normal MQTT, port `9001` is MQTT over WebSockets (for web pages).
- This is made for your home network. Don't open these ports to the internet —
  if you need remote access, use a VPN (WireGuard/Tailscale).
