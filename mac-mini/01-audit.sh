#!/bin/bash
# 01-audit.sh – Inventering av Mac mini:n. Helt läsande, ändrar INGENTING.
# Skapar en rapportfil i din hemkatalog och skriver en sammanfattning i terminalen.
#
# Körs så här:   ./01-audit.sh

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

require_macos

RAPPORT="$HOME/macmini-rapport-$(date +%Y%m%d-%H%M).txt"

section() {
  printf '\n============================================================\n%s\n============================================================\n' "$1" >> "$RAPPORT"
}

log "Inventerar datorn. Rapporten sparas i: $RAPPORT"
: > "$RAPPORT"

# --- Hårdvara och OS ---------------------------------------------------------
section "HÅRDVARA"
system_profiler SPHardwareDataType 2>/dev/null >> "$RAPPORT"

section "MACOS-VERSION OCH DRIFTTID"
{
  sw_vers
  echo
  uptime
} >> "$RAPPORT"

# --- Disk --------------------------------------------------------------------
section "DISKANVÄNDNING"
df -h / >> "$RAPPORT" 2>/dev/null

section "STÖRSTA KATALOGERNA (kan ta någon minut)"
info "Mäter stora kataloger – det här är oftast det långsammaste steget ..."
{
  for d in \
    "$HOME/Library/Caches" \
    "$HOME/Library/Logs" \
    "$HOME/Library/Application Support" \
    "$HOME/Library/Developer" \
    "$HOME/Library/Application Support/MobileSync/Backup" \
    "$HOME/Downloads" \
    "$HOME/Documents" \
    "$HOME/Desktop" \
    "$HOME/Movies" \
    "$HOME/Music" \
    "$HOME/Pictures" \
    "/Applications" \
    "/Library/Caches"
  do
    [ -d "$d" ] && printf '%-8s %s\n' "$(dir_size "$d")" "$d"
  done
} >> "$RAPPORT"

section "STÖRSTA PROGRAMMEN I /Applications"
du -sh /Applications/*.app 2>/dev/null | sort -rh | head -25 >> "$RAPPORT"

section "TIME MACHINE – LOKALA ÖGONBLICKSBILDER"
tmutil listlocalsnapshots / >> "$RAPPORT" 2>&1

# --- Minne och processer -----------------------------------------------------
section "MINNESTRYCK"
memory_pressure 2>/dev/null | head -30 >> "$RAPPORT"

section "PROCESSER SOM DRAR MEST CPU JUST NU"
ps -Ao pid,pcpu,pmem,comm -r 2>/dev/null | head -20 >> "$RAPPORT"

section "PROCESSER SOM DRAR MEST MINNE JUST NU"
ps -Ao pid,pmem,pcpu,comm -m 2>/dev/null | head -20 >> "$RAPPORT"

# --- Sådant som startar automatiskt -----------------------------------------
section "INLOGGNINGSOBJEKT (program som startar vid inloggning)"
if OBJEKT="$(osascript -e 'tell application "System Events" to get the name of every login item' 2>/dev/null)"; then
  if [ -n "$OBJEKT" ]; then
    printf '%s\n' "$OBJEKT" >> "$RAPPORT"
  else
    echo "Inga inloggningsobjekt hittades." >> "$RAPPORT"
  fi
else
  {
    echo "Kunde inte läsa inloggningsobjekt (kräver Automation-behörighet i"
    echo "Systeminställningar > Integritet och säkerhet > Automation; fungerar inte över SSH)."
    echo "Kolla i stället Systeminställningar > Allmänt > Inloggningsobjekt."
    echo "Nästa avsnitt (TREDJEPARTS-STARTPROGRAM) listar ändå det mesta som startar automatiskt."
  } >> "$RAPPORT"
fi

section "TREDJEPARTS-STARTPROGRAM (launch agents/daemons, ej Apples egna)"
{
  echo "--- $HOME/Library/LaunchAgents ---"
  ls -1 "$HOME/Library/LaunchAgents" 2>/dev/null
  echo
  echo "--- /Library/LaunchAgents ---"
  ls -1 /Library/LaunchAgents 2>/dev/null
  echo
  echo "--- /Library/LaunchDaemons ---"
  ls -1 /Library/LaunchDaemons 2>/dev/null
} >> "$RAPPORT"

# --- Verktyg och tjänster ----------------------------------------------------
section "HOMEBREW"
if have brew; then
  {
    brew --version | head -1
    echo
    echo "--- Installerade formulae ---"
    brew list --formula 2>/dev/null
    echo
    echo "--- Installerade appar (casks) ---"
    brew list --cask 2>/dev/null
  } >> "$RAPPORT"
else
  echo "Homebrew är inte installerat." >> "$RAPPORT"
fi

section "DOCKER / COLIMA"
if have docker; then
  docker ps -a >> "$RAPPORT" 2>&1
else
  echo "Docker är inte installerat." >> "$RAPPORT"
fi
if have colima; then
  colima status >> "$RAPPORT" 2>&1
fi

# --- Nätverk -----------------------------------------------------------------
section "NÄTVERK"
{
  echo "Datornamn:       $(scutil --get ComputerName 2>/dev/null)"
  echo "Bonjour-namn:    $(scutil --get LocalHostName 2>/dev/null).local"
  echo
  for iface in en0 en1; do
    ip="$(ipconfig getifaddr "$iface" 2>/dev/null)"
    [ -n "$ip" ] && echo "IP-adress ($iface): $ip"
  done
  echo
  echo "--- Portar som lyssnar (tjänster på datorn) ---"
  netstat -an -f inet 2>/dev/null | grep LISTEN | head -20
} >> "$RAPPORT"

section "DELNINGSTJÄNSTER"
{
  if launchctl print system/com.openssh.sshd >/dev/null 2>&1; then
    echo "Fjärrinloggning (SSH): på"
  else
    echo "Fjärrinloggning (SSH): av (eller okänt)"
  fi
  if launchctl print system/com.apple.screensharing >/dev/null 2>&1; then
    echo "Skärmdelning: på"
  else
    echo "Skärmdelning: av (eller okänt)"
  fi
} >> "$RAPPORT"

# --- Energiinställningar -----------------------------------------------------
section "ENERGIINSTÄLLNINGAR (viktigt för en server)"
pmset -g custom >> "$RAPPORT" 2>&1

# --- Sammanfattning i terminalen --------------------------------------------
echo
log "Klart! Snabb sammanfattning:"
info "macOS: $(sw_vers -productVersion)  |  Modell: $(sysctl -n hw.model 2>/dev/null)"
info "Ledigt på disken: $(df -h / | awk 'NR==2 {print $4}')"
info "Cache-storlek: $(dir_size "$HOME/Library/Caches")  |  Loggar: $(dir_size "$HOME/Library/Logs")"
snap_count="$(tmutil listlocalsnapshots / 2>/dev/null | grep -c com.apple)"
info "Lokala Time Machine-ögonblicksbilder: ${snap_count:-0} st"
echo
log "Öppna rapporten och leta efter:"
info "1. Stora program du inte använder (avsnittet STÖRSTA PROGRAMMEN)"
info "2. Startprogram du inte känner igen (INLOGGNINGSOBJEKT + TREDJEPARTS-STARTPROGRAM)"
info "3. Stora kataloger (STÖRSTA KATALOGERNA)"
echo
info "Nästa steg: kör ./02-cleanup.sh för att städa (den frågar innan den tar bort något)."
