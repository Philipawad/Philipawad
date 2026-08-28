#!/bin/bash
# 04-network.sh – Gör Mac mini:n synlig och nåbar i hemmanätverket.
#
#   ./04-network.sh              # använder namnet "macmini"
#   ./04-network.sh mittnamn     # välj eget namn (blir mittnamn.local)
#
# Efteråt når du datorn från alla datorer och din Pi som:  macmini.local

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

require_macos

NAMN="${1:-macmini}"
case "$NAMN" in
  *[!a-zA-Z0-9-]*)
    err "Namnet får bara innehålla bokstäver a-z, siffror och bindestreck (inga å/ä/ö eller mellanslag)."
    exit 1
    ;;
esac

need_sudo

# --- 1. Datornamn (Bonjour/mDNS gör resten automatiskt) ----------------------
log "1. Sätter datorns namn till '$NAMN'"
sudo scutil --set ComputerName "$NAMN"
sudo scutil --set LocalHostName "$NAMN"
sudo scutil --set HostName "$NAMN"
sudo dscacheutil -flushcache
info "Datorn heter nu '$NAMN' och syns i nätverket som:  ${BOLD}${NAMN}.local${NC}"
info "(mDNS/Bonjour är alltid på i macOS – Linux-datorer och Pi hittar den via Avahi.)"
echo

# --- 2. SSH (fjärrinloggning) ------------------------------------------------
log "2. Slår på SSH så att du kan logga in från andra datorer"
if sudo systemsetup -setremotelogin on 2>/dev/null; then
  info "SSH är på. Testa från en annan dator:  ssh $USER@${NAMN}.local"
else
  warn "macOS blockerade kommandot (kräver 'Full diskåtkomst' för Terminal)."
  warn "Gör så här i stället (30 sekunder):"
  info "  Systeminställningar > Allmänt > Delning > slå på 'Fjärrinloggning'"
  info "  eller ge Terminal Full diskåtkomst (Integritet och säkerhet) och kör om skriptet."
fi
echo

# --- 3. Skärmdelning ---------------------------------------------------------
log "3. Slår på Skärmdelning (styr minin med skärm från en annan Mac/VNC)"
if sudo launchctl print system/com.apple.screensharing >/dev/null 2>&1; then
  info "Skärmdelning är redan på."
elif sudo launchctl enable system/com.apple.screensharing 2>/dev/null \
  && sudo launchctl bootstrap system /System/Library/LaunchDaemons/com.apple.screensharing.plist 2>/dev/null; then
  info "Skärmdelning på. Från en Mac: Finder > Gå > Anslut till server > vnc://${NAMN}.local"
else
  warn "Kunde inte slås på via terminalen på den här macOS-versionen."
  info "  Slå på i Systeminställningar > Allmänt > Delning > 'Skärmdelning'."
fi
echo

# --- 4. Fildelning -----------------------------------------------------------
log "4. Filåtkomst mellan datorerna"
info "SFTP följer med SSH automatiskt – i Finder/FileZilla/Cyberduck: sftp://$USER@${NAMN}.local"
info "Vill du ha klassisk fildelning (SMB) som syns i Finders sidofält:"
info "  Systeminställningar > Allmänt > Delning > 'Fildelning' (bocka i din användare under 'Alternativ' > SMB)"
echo

# --- 5. Brandvägg ------------------------------------------------------------
log "5. Slår på brandväggen (släpper igenom signerade tjänster som SSH/Skärmdelning)"
FW=/usr/libexec/ApplicationFirewall/socketfilterfw
sudo "$FW" --setglobalstate on >/dev/null && info "Brandvägg på"
sudo "$FW" --setallowsigned on >/dev/null
sudo "$FW" --setallowsignedapp on >/dev/null
info "Home Assistant (port 8123) släpps igenom automatiskt första gången – klicka 'Tillåt' om en fråga dyker upp."
echo

# --- 6. Visa adresser och råd ------------------------------------------------
log "6. Sammanfattning"
for iface in en0 en1; do
  ip="$(ipconfig getifaddr "$iface" 2>/dev/null)"
  [ -n "$ip" ] && info "IP-adress ($iface): $ip"
done
info "Nätverksnamn: ${NAMN}.local"
echo
warn "TIPS: Ge minin en fast IP-adress i routern (kallas 'DHCP-reservation' eller"
warn "'statisk lease') så att adressen aldrig ändras. Leta upp datorns MAC-adress:"
info "  $(ifconfig en0 2>/dev/null | awk '/ether/ {print $2}')  (Ethernet en0)"
echo
log "Klart! Testa från en annan dator eller din Pi:"
info "  ping ${NAMN}.local"
info "  ssh $USER@${NAMN}.local"
info "Nästa steg: ./05-stack.sh installerar Claude, Home Assistant och Python."
