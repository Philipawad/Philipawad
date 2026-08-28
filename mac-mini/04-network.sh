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

if [ "$DRY_RUN" = "1" ]; then
  warn "04-network.sh har ingen torrkörning – inga ändringar gjorda."
  exit 0
fi

NAMN="${1:-macmini}"
case "$NAMN" in
  *[!a-zA-Z0-9-]*|-*|*-)
    err "Namnet får bara innehålla bokstäver a-z, siffror och bindestreck (inte först/sist, inga å/ä/ö eller mellanslag)."
    exit 1
    ;;
esac
if [ "${#NAMN}" -gt 63 ]; then
  err "Namnet får vara högst 63 tecken."
  exit 1
fi

need_sudo

# --- 1. Datornamn (Bonjour/mDNS gör resten automatiskt) ----------------------
log "1. Sätter datorns namn till '$NAMN'"
sudo scutil --set LocalHostName "$NAMN" || { err "Kunde inte sätta namnet."; exit 1; }
sudo scutil --set ComputerName "$NAMN"
sudo scutil --set HostName "$NAMN"
sudo dscacheutil -flushcache
info "Datorn heter nu '$NAMN' och syns i nätverket som:  ${BOLD}${NAMN}.local${NC}"
info "(mDNS/Bonjour är alltid på i macOS – Linux-datorer och Pi hittar den via Avahi.)"
echo

# --- 2. SSH (fjärrinloggning) ------------------------------------------------
log "2. Slår på SSH så att du kan logga in från andra datorer"
# systemsetup ljuger om sin exit-status, så vi kontrollerar att sshd verkligen kör.
sudo systemsetup -setremotelogin on >/dev/null 2>&1
if sudo systemsetup -getremotelogin 2>/dev/null | grep -q ': On' \
   || sudo launchctl print system/com.openssh.sshd >/dev/null 2>&1; then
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

# --- 4. Wake on LAN ----------------------------------------------------------
log "4. Wake on LAN – datorn kan väckas via nätverket"
sudo pmset -a womp 1 && info "På. Väck den t.ex. från din Pi:  wakeonlan <MAC-adress>  (adressen står nedan)"
echo

# --- 5. Fildelning -----------------------------------------------------------
log "5. Filåtkomst mellan datorerna"
info "SFTP följer med SSH automatiskt – anslut med Cyberduck/FileZilla: sftp://$USER@${NAMN}.local"
info "  (Finders 'Anslut till server' klarar INTE sftp:// – använd SMB nedan för Finder.)"
info "Vill du ha klassisk fildelning (SMB) som syns i Finders sidofält:"
info "  Systeminställningar > Allmänt > Delning > 'Fildelning' (bocka i din användare under 'Alternativ' > SMB)"
echo

# --- 6. Brandvägg ------------------------------------------------------------
log "6. Slår på brandväggen"
FW=/usr/libexec/ApplicationFirewall/socketfilterfw
sudo "$FW" --setglobalstate on >/dev/null && info "Brandvägg på"
sudo "$FW" --setallowsigned on >/dev/null
sudo "$FW" --setallowsignedapp on >/dev/null
info "SSH och Skärmdelning (Apples egna tjänster) släpps alltid igenom."
warn "Home Assistants port (8123) serveras av Colima – macOS kan visa en 'Tillåt'-fråga"
warn "för 'limactl' på Macens EGEN skärm när Colima startar första gången. Svara Tillåt"
warn "(via skärmen eller Skärmdelning). 05-stack.sh godkänner den dessutom permanent."
echo

# --- 7. Visa adresser och råd ------------------------------------------------
log "7. Sammanfattning"
HITTADE_IP=0
for iface in en0 en1; do
  ip="$(ipconfig getifaddr "$iface" 2>/dev/null)"
  [ -n "$ip" ] || continue
  HITTADE_IP=1
  mac="$(ifconfig "$iface" 2>/dev/null | awk '/ether/ {print $2; exit}')"
  info "IP-adress ($iface): $ip   MAC-adress: $mac"
done
if [ "$HITTADE_IP" = "0" ]; then
  warn "Ingen aktiv nätverksanslutning hittades – koppla in nätverkskabel eller Wi-Fi."
fi
info "Nätverksnamn: ${NAMN}.local"
echo
warn "TIPS: Ge minin en fast IP-adress i routern (kallas 'DHCP-reservation' eller"
warn "'statisk lease'). Reservera MAC-adressen för det gränssnitt som har din IP (ovan)."
info "Använder du Wi-Fi: stäng av 'Privat Wi-Fi-adress'-rotation för hemmanätet"
info "(Systeminställningar > Wi-Fi > Detaljer), annars ändras MAC-adressen."
echo
log "Klart! Testa från en annan dator eller din Pi:"
info "  ping ${NAMN}.local"
info "  ssh $USER@${NAMN}.local"
info "Nästa steg: ./05-stack.sh installerar Claude, Home Assistant och Python."
