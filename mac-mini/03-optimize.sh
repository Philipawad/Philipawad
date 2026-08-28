#!/bin/bash
# 03-optimize.sh – Ställer in Mac mini:n som en snabb, alltid-på hemmaserver.
#
#   ./03-optimize.sh                 # rekommenderade inställningar
#   ./03-optimize.sh --spotlight-av  # stäng även av Spotlight-indexering
#
# Allt som görs här går att ångra – längst ner i skriptet står hur.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

require_macos

SPOTLIGHT_AV=0
case "${1:-}" in
  --spotlight-av) SPOTLIGHT_AV=1 ;;
  "") ;;
  *) echo "Okänd flagga: $1"; exit 1 ;;
esac

need_sudo

# --- 1. Energi: aldrig sova, alltid komma tillbaka --------------------------
log "1. Energiinställningar för serverdrift"
sudo pmset -a sleep 0            && info "Datorn somnar aldrig"
sudo pmset -a disksleep 0        && info "Hårddisken somnar aldrig"
sudo pmset -a displaysleep 10    && info "Skärmen (om inkopplad) släcks efter 10 min – påverkar inget annat"
sudo pmset -a womp 1             && info "Wake on LAN på – datorn kan väckas via nätverket"
sudo pmset -a autorestart 1      && info "Startar om automatiskt efter strömavbrott"
sudo pmset -a powernap 0 2>/dev/null && info "Power Nap av (behövs inte när datorn aldrig sover)"
echo

# --- 2. Automatiska säkerhetsuppdateringar ----------------------------------
log "2. Säkerhetsuppdateringar installeras automatiskt"
sudo defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticCheckEnabled -bool true
sudo defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticDownload -bool true
sudo defaults write /Library/Preferences/com.apple.SoftwareUpdate CriticalUpdateInstall -bool true
sudo defaults write /Library/Preferences/com.apple.SoftwareUpdate ConfigDataInstall -bool true
info "macOS håller sig själv säker utan att du behöver logga in."
echo

# --- 3. Snabbare gränssnitt, mindre bakgrundsarbete -------------------------
log "3. Stänger av visuellt lull-lull och onödigt bakgrundsarbete"

defaults write NSGlobalDomain NSAppSleepDisabled -bool true
info "App Nap av – bakgrundsprogram (som Home Assistant-verktyg) stryps inte"

defaults write NSGlobalDomain NSAutomaticWindowAnimationsEnabled -bool false
defaults write com.apple.dock autohide -bool true
defaults write com.apple.dock launchanim -bool false
defaults write com.apple.dock expose-animation-duration -float 0.1
info "Dock och fönsteranimationer avstängda/snabbade"

defaults write com.apple.CrashReporter DialogType none
info "Kraschrapport-rutor visas inte (viktigt när ingen sitter vid datorn)"

# De här två kan kräva att Terminal har Full diskåtkomst; ofarligt om de misslyckas.
defaults write com.apple.universalaccess reduceMotion -bool true 2>/dev/null \
  && info "Rörelseeffekter av" \
  || warn "Kunde inte stänga av rörelseeffekter – gör det i Systeminställningar > Hjälpmedel > Skärm (valfritt)"
defaults write com.apple.universalaccess reduceTransparency -bool true 2>/dev/null \
  || true

killall Dock 2>/dev/null
echo

# --- 4. Spotlight (valfritt) -------------------------------------------------
if [ "$SPOTLIGHT_AV" = "1" ]; then
  log "4. Stänger av Spotlight-indexering (du valde --spotlight-av)"
  sudo mdutil -a -i off >/dev/null && info "Spotlight av – sparar CPU och disk. Slå på igen: sudo mdutil -a -i on"
else
  log "4. Spotlight lämnas på (kör med --spotlight-av om du aldrig söker filer på den här datorn)"
fi
echo

# --- 5. Startprogram – stäng av sådant du inte behöver -----------------------
log "5. Program som startar automatiskt"

info "Inloggningsobjekt just nu:"
osascript -e 'tell application "System Events" to get the name of every login item' 2>/dev/null | sed 's/^/    /'
info "Ta bort ett: Systeminställningar > Allmänt > Inloggningsobjekt, eller be Claude."
echo

BACKUP_DIR="$HOME/macmini-avstangda-startprogram"
granska_katalog() {
  # $1 = katalog, $2 = "user" (din användare), "sysagent" (alla användare)
  #      eller "daemon" (systemtjänst)
  local katalog="$1" typ="$2" plist etikett
  [ -d "$katalog" ] || return 0
  for plist in "$katalog"/*.plist; do
    [ -e "$plist" ] || continue
    etikett="$(basename "$plist" .plist)"
    case "$etikett" in
      com.apple.*) continue ;;  # rör aldrig Apples egna
      homebrew.*|com.anthropic.*|org.homeassistant.*|com.philipawad.*) continue ;;  # våra egna tjänster
    esac
    if confirm "Stäng av startprogrammet '$etikett'? (säkerhetskopieras, går att ångra)"; then
      mkdir -p "$BACKUP_DIR"
      case "$typ" in
        user)
          launchctl bootout "gui/$(id -u)" "$plist" 2>/dev/null
          mv "$plist" "$BACKUP_DIR/" && info "Avstängd. Kopia i $BACKUP_DIR"
          ;;
        sysagent)
          launchctl bootout "gui/$(id -u)" "$plist" 2>/dev/null
          sudo mv "$plist" "$BACKUP_DIR/" && info "Avstängd. Kopia i $BACKUP_DIR"
          ;;
        daemon)
          sudo launchctl bootout system "$plist" 2>/dev/null
          sudo mv "$plist" "$BACKUP_DIR/" && info "Avstängd. Kopia i $BACKUP_DIR"
          ;;
      esac
    fi
  done
}

info "Nu går vi igenom tredjeparts-startprogram ett i taget (svara N om du är osäker):"
granska_katalog "$HOME/Library/LaunchAgents" user
granska_katalog "/Library/LaunchAgents" sysagent
granska_katalog "/Library/LaunchDaemons" daemon
info "Ångra: flytta tillbaka filen från $BACKUP_DIR och starta om datorn."
echo

# --- 6. Sådant som måste göras i Systeminställningar ------------------------
log "6. Två saker att göra själv (engångsgrej, i Systeminställningar):"
warn "AUTOMATISK INLOGGNING: Allmänt > Användare och grupper > Logga in automatiskt."
info "  Utan den startar inte dina program (Home Assistant m.m.) förrän någon loggat in efter omstart."
warn "FILEVAULT: bör vara AV på en huvudlös server (Integritet och säkerhet > FileVault)."
info "  Med FileVault på stannar datorn på lösenordsskärmen efter strömavbrott."
echo

log "Optimering klar! Starta om datorn när du är klar med alla skript."
info "Nästa steg: ./04-network.sh gör datorn synlig och nåbar i nätverket."
echo
info "ÅNGRA-LATHUND:"
info "  Sömn på igen:        sudo pmset -a sleep 10"
info "  Spotlight på igen:   sudo mdutil -a -i on"
info "  Dock-animationer:    defaults delete com.apple.dock autohide; killall Dock"
info "  Startprogram:        flytta tillbaka från $BACKUP_DIR"
