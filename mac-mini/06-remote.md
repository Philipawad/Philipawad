# Jobba mellan alla datorer och din Pi

När skript 01–05 är körda är minin nåbar som `macmini.local`. Så här knyter du
ihop alla maskiner så att du kan sitta var som helst och jobba mot vilken som
helst av dem.

## 1. SSH-nycklar – logga in utan lösenord (gör detta först)

Kör på **varje dator du sitter vid** (Mac, PC med WSL/Git Bash, eller Pi):

```bash
# Skapa en nyckel om du inte redan har en (tryck bara Enter på frågorna)
ssh-keygen -t ed25519

# Kopiera nyckeln till minin och till din Pi
ssh-copy-id philip@macmini.local
ssh-copy-id pi@raspberrypi.local        # byt användare/namn om din Pi heter annat
```

Byt `philip` mot ditt användarnamn på minin (kör `whoami` på den om du är osäker).

## 2. ~/.ssh/config – korta smeknamn

Lägg detta i filen `~/.ssh/config` på datorerna du sitter vid:

```
Host mini
    HostName macmini.local
    User philip

Host pi
    HostName raspberrypi.local
    User pi
```

Nu räcker det med `ssh mini` eller `ssh pi`. Alla verktyg nedan förstår också
smeknamnen.

## 3. Claude Code på minin – från vilken dator som helst

```bash
ssh mini
claude          # kör Claude direkt på minin
```

Tips: kör Claude i **tmux** så överlever sessionen att du stänger locket på
laptopen eller tappar Wi-Fi:

```bash
ssh mini
tmux new -s claude     # starta (eller: tmux attach -t claude för att återuppta)
claude
# Koppla från utan att stoppa något: tryck  Ctrl+B  och sedan  D
```

## 4. Redigera minins filer i VS Code (känns som lokalt)

1. Installera tillägget **Remote – SSH** i VS Code på din vanliga dator.
2. Klicka på den gröna knappen längst ner till vänster → *Connect to Host* → `mini`.
3. Öppna t.ex. `~/python-projekt` eller `~/homeassistant/config`.

Samma sak funkar mot `pi`.

## 5. Filer mellan maskinerna

| Behov | Lösning |
|---|---|
| Slänga över en fil snabbt | `scp fil.txt mini:` (eller dra-och-släpp i Finder → Gå → Anslut till server → `sftp://macmini.local`) |
| Mappar som alltid är synkade överallt | **Syncthing** – `brew install syncthing && brew services start syncthing` på Mac, `sudo apt install syncthing` på Pi. Öppna http://localhost:8384 och para ihop enheterna. |
| Kod | **Git + GitHub** – pusha från en dator, `git pull` på nästa. Claude hjälper dig med kommandona. |

## 6. Se minins skärm

- **Från en Mac:** Finder → Gå → Anslut till server → `vnc://macmini.local`
- **Från PC/Linux:** valfri VNC-klient mot `macmini.local`
  (Skärmdelning slogs på av `04-network.sh`.)

## 7. Home Assistant från alla enheter

- Webben: `http://macmini.local:8123`
- Mobilappen: lägg till servern med samma adress när du är hemma.
- Utanför hemmet: enklast med [Home Assistant Cloud (Nabu Casa)](https://www.nabucasa.com/)
  – eller fråga Claude om WireGuard/Tailscale om du hellre kör gratis-VPN.

## 8. Din Pi i samma nätverk

Pi:n hittar minin som `macmini.local` (Avahi är förinstallerat på Raspberry Pi OS).
Exempel – kör ett skript på minin från Pi:n:

```bash
ssh mini 'cd ~/python-projekt/mitt-projekt && uv run python main.py'
```

Och åt andra hållet, från minin: `ssh pi '...'`.

---

**Strular något?** Kör `ping macmini.local` först. Svarar den inte: kolla att
båda maskinerna är på samma nät (inte gäst-Wi-Fi) och att minin är vaken
(`04-network.sh` slog på Wake on LAN – väck den med t.ex. `wakeonlan <MAC-adress>`
från Pi:n).
