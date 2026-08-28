#!/bin/bash
# 05-stack.sh – Installerar allt datorn ska köra: Claude Code, Home Assistant
# (i Docker via Colima) och en riktig Python-miljö. Skriptet är idempotent –
# det går bra att köra flera gånger, redan installerade saker hoppas över.
# Misslyckas ett steg avbryter skriptet med ett tydligt fel (det låtsas aldrig
# att allt gick bra).
#
#   ./05-stack.sh

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

require_macos

if [ "$DRY_RUN" = "1" ]; then
  warn "05-stack.sh har ingen torrkörning – inga ändringar gjorda."
  exit 0
fi

set -e
set -o pipefail
trap 'err "Ett steg misslyckades – se felet ovan. Skriptet är ofarligt att köra igen."' ERR

HA_DIR="$HOME/homeassistant"

need_sudo

# --- 1. Kommandoradsverktyg och Homebrew ------------------------------------
log "1. Grundverktyg"

if ! xcode-select -p >/dev/null 2>&1; then
  info "Installerar Apples kommandoradsverktyg ..."
  if [ -n "${SSH_CONNECTION:-}" ] || [ -n "${SSH_TTY:-}" ]; then
    # Över SSH kan ingen klicka i rutan på Macens skärm – installera utan ruta.
    touch /tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
    CLT_LABEL="$(softwareupdate -l 2>/dev/null | awk -F'Label: ' '/Command Line Tools/ {print $2; exit}' || true)"
    if [ -z "$CLT_LABEL" ] || ! sudo softwareupdate -i "$CLT_LABEL" --verbose; then
      rm -f /tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
      err "Kunde inte installera kommandoradsverktygen över SSH."
      err "Kör 'xcode-select --install' vid datorn (eller via Skärmdelning) och kör sedan om skriptet."
      exit 1
    fi
    rm -f /tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
  else
    if ! xcode-select --install; then
      warn "Kunde inte begära installationen – om ingen ruta syns, kör 'xcode-select --install' själv."
    fi
    info "En installationsruta visas på Macens egen skärm – klicka Installera där."
    VANTAT=0
    until xcode-select -p >/dev/null 2>&1; do
      VANTAT=$((VANTAT+1))
      if [ "$VANTAT" -gt 120 ]; then
        err "Gav upp efter 60 minuter. Stängde du rutan? Kör om skriptet när verktygen är installerade."
        exit 1
      fi
      info "Väntar på att installationen ska bli klar ... (avbryt med Ctrl+C; stängde du rutan? kör: xcode-select --install)"
      sleep 30
    done
  fi
fi
info "Kommandoradsverktyg: OK"

if ! have brew; then
  info "Installerar Homebrew (paketchef för Mac) ..."
  HB_INSTALLER="$(mktemp)"
  if ! curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh -o "$HB_INSTALLER"; then
    rm -f "$HB_INSTALLER"
    err "Kunde inte ladda ner Homebrew-installeraren – kontrollera nätverket och kör igen."
    exit 1
  fi
  /bin/bash "$HB_INSTALLER"
  rm -f "$HB_INSTALLER"
fi
BREW="$(brew_prefix)/bin/brew"
if [ ! -x "$BREW" ]; then
  err "Homebrew-installationen misslyckades eller avbröts – kör skriptet igen och tryck RETUR när installeraren frågar."
  exit 1
fi
eval "$("$BREW" shellenv)"
# Se till att brew alltid finns i PATH i framtida terminaler (och laga en
# eventuell gammal rad som pekar på fel plats).
BREW_LINE="eval \"\$($BREW shellenv)\""
touch "$HOME/.zprofile"
if ! grep -qxF "$BREW_LINE" "$HOME/.zprofile"; then
  grep -v 'bin/brew shellenv' "$HOME/.zprofile" > "$HOME/.zprofile.tmp" || true
  mv "$HOME/.zprofile.tmp" "$HOME/.zprofile"
  printf '%s\n' "$BREW_LINE" >> "$HOME/.zprofile"
fi
info "Homebrew: $(brew --version | head -1)"
echo

# --- 2. Paket ----------------------------------------------------------------
log "2. Installerar paket (git, python, uv, node, tmux, docker/colima m.m.)"
brew update
for paket in git python uv node tmux mosh htop colima docker docker-compose; do
  if brew list --formula "$paket" >/dev/null 2>&1; then
    info "$paket: redan installerat"
  else
    info "Installerar $paket ..."
    brew install "$paket"
  fi
done
echo

# --- 3. Claude Code ----------------------------------------------------------
log "3. Claude Code"
if have claude; then
  info "Claude Code finns redan: $(claude --version 2>/dev/null | head -1)"
else
  info "Installerar Claude Code ..."
  CC_INSTALLER="$(mktemp)"
  if curl -fsSL https://claude.ai/install.sh -o "$CC_INSTALLER"; then
    bash "$CC_INSTALLER" || warn "Claude Code-installeraren misslyckades."
  else
    warn "Kunde inte ladda ner Claude Code-installeraren."
  fi
  rm -f "$CC_INSTALLER"
  # Installeraren lägger claude i ~/.local/bin
  export PATH="$HOME/.local/bin:$PATH"
fi
if ! grep -q '.local/bin' "$HOME/.zprofile" 2>/dev/null; then
  echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.zprofile"
fi
if have claude; then
  info "Logga in första gången med:  claude   (öppnar webbläsaren)"
else
  warn "Claude Code kunde inte installeras just nu – resten av stacken fortsätter. Kör skriptet igen senare."
fi
echo

# --- 4. Docker-motor (Colima) ------------------------------------------------
log "4. Startar Docker-motorn (Colima – lättviktig, ingen Docker Desktop behövs)"

# Lima (Colimas motor) binder portar till 127.0.0.1 som standard – då når inga
# andra enheter Home Assistant. Den här filen öppnar port 8123 för hela nätet.
LIMA_OVR_DIR="$HOME/.colima/_lima/_config"
LIMA_OVR="$LIMA_OVR_DIR/override.yaml"
NY_OVERRIDE=0
if [ ! -f "$LIMA_OVR" ]; then
  mkdir -p "$LIMA_OVR_DIR"
  cat > "$LIMA_OVR" <<'EOF'
# Skapad av 05-stack.sh (mac-mini-verktygslådan).
# Gör Home Assistants port nåbar från andra enheter i nätverket, inte bara
# från den här datorn. Lägger du till fler portar i docker-compose.yml behöver
# de en egen regel här (samma mönster) + "colima restart".
portForwards:
- guestPort: 8123
  hostIP: "0.0.0.0"
EOF
  NY_OVERRIDE=1
  info "Nätverksregel för port 8123 skapad ($LIMA_OVR)"
elif ! grep -q 'guestPort: 8123' "$LIMA_OVR"; then
  warn "Du har en egen $LIMA_OVR utan regel för port 8123."
  warn "Lägg till 'portForwards: [{guestPort: 8123, hostIP: \"0.0.0.0\"}]' där, annars"
  warn "nås Home Assistant bara från den här datorn."
fi

# Autostart sköts av brew services (startar Colima vid inloggning). Undvik
# dubbelkommando: har brew services redan hand om Colima rör vi den inte.
SVC_STATUS="$(brew services info colima 2>/dev/null || true)"
case "$SVC_STATUS" in
  *"Running: true"*)
    info "Colima kör redan via brew services."
    if [ "$NY_OVERRIDE" = "1" ]; then
      info "Startar om Colima så att nätverksregeln börjar gälla ..."
      brew services restart colima
    fi
    ;;
  *)
    if colima status >/dev/null 2>&1; then
      # Startad manuellt – lämna över driften till brew services.
      colima stop
    else
      # Första start: skriver inställningarna (4 CPU / 6 GB / 40 GB disk) till
      # ~/.colima så att brew services återanvänder dem. Har din mini mindre
      # minne: ändra med "colima start --edit" efteråt.
      colima start --cpu 4 --memory 6 --disk 40
      colima stop
    fi
    brew services start colima
    ;;
esac

info "Väntar på att Docker-motorn ska svara ..."
VANTAT=0
until docker info >/dev/null 2>&1; do
  VANTAT=$((VANTAT+1))
  if [ "$VANTAT" -gt 60 ]; then
    err "Docker-motorn startade inte inom 2 minuter. Prova: brew services restart colima"
    exit 1
  fi
  sleep 2
done
info "Docker-motorn är igång och startar automatiskt vid inloggning."

# Brandväggen: värdprocessen som lyssnar på 8123 är Limas 'limactl' (inte
# Apple-signerad), så vi godkänner den permanent i stället för att en
# 'Tillåt'-fråga ska fastna obesvarad på en skärmlös dator.
FW=/usr/libexec/ApplicationFirewall/socketfilterfw
LIMACTL="$(readlink -f "$(brew_prefix)/bin/limactl" 2>/dev/null || echo "$(brew_prefix)/bin/limactl")"
if [ -x "$LIMACTL" ]; then
  sudo "$FW" --remove "$LIMACTL" >/dev/null 2>&1 || true
  sudo "$FW" --add "$LIMACTL" >/dev/null 2>&1 || true
  sudo "$FW" --unblockapp "$LIMACTL" >/dev/null 2>&1 || true
  info "Brandväggen godkänner Colimas portlyssnare (limactl)."
fi
echo

# --- 5. Home Assistant -------------------------------------------------------
log "5. Home Assistant (container)"
mkdir -p "$HA_DIR/config"
if [ ! -f "$HA_DIR/docker-compose.yml" ]; then
  cp "$SCRIPT_DIR/homeassistant/docker-compose.yml" "$HA_DIR/docker-compose.yml"
  info "Skapade $HA_DIR/docker-compose.yml"
else
  info "Behåller din befintliga $HA_DIR/docker-compose.yml"
fi

if docker compose version >/dev/null 2>&1; then
  COMPOSE="docker compose"
else
  COMPOSE="docker-compose"
fi
info "Laddar ner och startar Home Assistant (första gången tar det några minuter) ..."
(cd "$HA_DIR" && $COMPOSE up -d)

info "Väntar på att Home Assistant ska svara ..."
VANTAT=0
until curl -sf -m 5 -o /dev/null "http://127.0.0.1:8123"; do
  VANTAT=$((VANTAT+1))
  if [ "$VANTAT" -gt 36 ]; then break; fi
  sleep 5
done

IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)"
HA_LAN=0
if ! curl -sf -m 5 -o /dev/null "http://127.0.0.1:8123"; then
  warn "Home Assistant svarar inte ännu – ge den några minuter och öppna sedan http://localhost:8123 på minin."
elif [ -n "$IP" ] && curl -sf -m 5 -o /dev/null "http://$IP:8123"; then
  info "Home Assistant är igång och nåbar från hela nätverket."
  HA_LAN=1
else
  warn "Home Assistant kör, men verkar bara nåbar från den här datorn (http://localhost:8123)."
  warn "Kolla om en 'Tillåt'-fråga väntar på Macens skärm, och prova: brew services restart colima"
fi
info "Home Assistant startar om automatiskt så länge Colima kör (restart: unless-stopped)."
info "Efter en omstart av datorn krävs inloggning innan Colima/HA startar – slå på"
info "automatisk inloggning (och FileVault av), se README: 'Tre saker skripten inte kan göra åt dig'."
echo

# --- 6. Python-miljö för dina program ---------------------------------------
log "6. Python-arbetsyta för dina egna program"
PY_DIR="$HOME/python-projekt"
mkdir -p "$PY_DIR"
if [ ! -f "$PY_DIR/README.txt" ]; then
  cat > "$PY_DIR/README.txt" <<'EOF'
Dina Python-program bor här. Så här startar du ett nytt projekt med uv:

  cd ~/python-projekt
  uv init mitt-projekt          # skapar projektmapp med virtuell miljö
  cd mitt-projekt
  uv add requests               # lägg till paket
  uv run python main.py         # kör programmet

Vill du att ett program ska starta automatiskt och köra hela tiden?
Be Claude: "gör en launchd-tjänst av ~/python-projekt/mitt-projekt"
(mall finns i mac-mini/launchd/ i Philipawad-repot)
EOF
fi
info "Klart: $PY_DIR (läs README.txt där för att komma igång med uv)"
echo

# --- 7. Veckounderhåll -------------------------------------------------------
log "7. Automatiskt veckounderhåll"
if confirm "Installera veckostädning? (uppdaterar Homebrew + rensar skräp varje söndag 04:00)"; then
  "$SCRIPT_DIR/07-maintenance.sh" --installera
fi
echo

# --- Sammanfattning ----------------------------------------------------------
NAMN="$(scutil --get LocalHostName 2>/dev/null || echo macmini)"
log "Allt är installerat! Så här når du tjänsterna:"
if [ "$HA_LAN" = "1" ]; then
  info "Home Assistant:  http://${NAMN}.local:8123  (skapa konto vid första besöket)"
else
  info "Home Assistant:  http://localhost:8123 på minin (se varningen ovan för nätverksåtkomst)"
fi
info "Claude Code:     ssh:a in och kör 'claude' i valfri mapp"
info "Python:          ~/python-projekt"
echo
warn "Har du redan ett Home Assistant på din Pi? Läs detta INNAN du flyttar:"
info "  1. Säkerhetskopian flyttar konfiguration, automationer och historik –"
info "     men INTE tillägg/add-ons (Zigbee2MQTT, Mosquitto, Node-RED m.fl.)."
info "     De körs som egna containrar här i stället – be Claude om hjälp."
info "  2. USB-stickor (Zigbee/Z-Wave) kan INTE kopplas till Mac-containern"
info "     (Colima saknar USB-stöd). Låt radion sitta kvar i Pi:n och dela den"
info "     över nätverket (ser2net/Zigbee2MQTT på Pi:n), eller köp en nätverks-"
info "     ansluten koordinator."
info "  3. Rensa INTE Pi:n förrän allt bevisligen fungerar på minin."
info "  Flytten: gamla HA: Inställningar > System > Säkerhetskopior > skapa och"
info "  ladda ner. Nya HA: välj 'Återställ från säkerhetskopia' vid första starten."
echo
info "Sista steget: läs 06-remote.md för att jobba smidigt mellan alla datorer och din Pi."
