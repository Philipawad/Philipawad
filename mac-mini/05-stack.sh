#!/bin/bash
# 05-stack.sh – Installerar allt datorn ska köra: Claude Code, Home Assistant
# (i Docker via Colima) och en riktig Python-miljö. Skriptet är idempotent –
# det går bra att köra flera gånger, redan installerade saker hoppas över.
#
#   ./05-stack.sh

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

require_macos

HA_DIR="$HOME/homeassistant"

# --- 1. Kommandoradsverktyg och Homebrew ------------------------------------
log "1. Grundverktyg"

if ! xcode-select -p >/dev/null 2>&1; then
  info "Installerar Apples kommandoradsverktyg (en ruta dyker upp – klicka Installera) ..."
  xcode-select --install 2>/dev/null
  until xcode-select -p >/dev/null 2>&1; do sleep 15; done
fi
info "Kommandoradsverktyg: OK"

if ! have brew; then
  info "Installerar Homebrew (paketchef för Mac) ..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi
BREW="$(brew_prefix)/bin/brew"
eval "$("$BREW" shellenv)"
# Se till att brew alltid finns i PATH i framtida terminaler.
if ! grep -q 'brew shellenv' "$HOME/.zprofile" 2>/dev/null; then
  echo "eval \"\$($BREW shellenv)\"" >> "$HOME/.zprofile"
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
  curl -fsSL https://claude.ai/install.sh | bash
  # Installeraren lägger claude i ~/.local/bin
  export PATH="$HOME/.local/bin:$PATH"
fi
if ! grep -q '.local/bin' "$HOME/.zprofile" 2>/dev/null; then
  echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.zprofile"
fi
info "Logga in första gången med:  claude   (öppnar webbläsaren)"
echo

# --- 4. Docker-motor (Colima) ------------------------------------------------
log "4. Startar Docker-motorn (Colima – lättviktig, ingen Docker Desktop behövs)"
if colima status >/dev/null 2>&1; then
  info "Colima kör redan."
else
  # 4 CPU / 6 GB RAM räcker gott till Home Assistant + lite till.
  # Ändra siffrorna om din mini har mindre minne: colima start --edit
  colima start --cpu 4 --memory 6 --disk 40
fi
info "Colima startar automatiskt vid inloggning:"
brew services start colima >/dev/null 2>&1 && info "  brew services: colima registrerad" || warn "  Kunde inte registrera autostart – kör 'brew services start colima' manuellt."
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

info "Laddar ner och startar Home Assistant (första gången tar det några minuter) ..."
if docker compose version >/dev/null 2>&1; then
  (cd "$HA_DIR" && docker compose up -d)
else
  (cd "$HA_DIR" && docker-compose up -d)
fi
info "Home Assistant startar om automatiskt vid omstart (restart: unless-stopped)."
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
info "Home Assistant:  http://${NAMN}.local:8123  (skapa konto vid första besöket)"
info "Claude Code:     ssh:a in och kör 'claude' i valfri mapp"
info "Python:          ~/python-projekt"
echo
warn "Har du redan ett Home Assistant på din Pi? Flytta över allt så här:"
info "  Gamla HA: Inställningar > System > Säkerhetskopior > skapa och ladda ner"
info "  Nya HA:   vid första start-skärmen, välj 'Återställ från säkerhetskopia'"
echo
info "Sista steget: läs 06-remote.md för att jobba smidigt mellan alla datorer och din Pi."
