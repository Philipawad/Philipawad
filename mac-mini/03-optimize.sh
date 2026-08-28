#!/bin/bash
# 03-optimize.sh – Ställer in Mac mini:n som en snabb, alltid-på hemmaserver.
#
#   ./03-optimize.sh                 # rekommenderade inställningar
#   ./03-optimize.sh --spotlight-av  # stäng även av Spotlight-indexering
#
# Skriptet frågar innan varje känslig ändring, och en ångra-lathund skrivs ut
# längst ner (den täcker alla ändringar skriptet gör).

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

require_macos

if [ "$DRY_RUN" = "1" ]; then
  err "03-optimize.sh stöder inte torrkörning (DRY_RUN) – skriptet frågar i stället innan varje känslig ändring."
  exit 1
fi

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
  warn "OBS: det gäller ALLA anslutna volymer, även externa diskar och Time Machine-diskar."
  if confirm "Stäng av Spotlight på alla volymer?"; then
    sudo mdutil -a -i off >/dev/null && info "Spotlight av – sparar CPU och disk. Slå på igen: sudo mdutil -a -i on"
  fi
else
  log "4. Spotlight lämnas på (kör med --spotlight-av om du aldrig söker filer på den här datorn)"
fi
echo

# --- 5. Startprogram – stäng av sådant du inte behöver -----------------------
log "5. Program som startar automatiskt"

info "Inloggningsobjekt just nu:"
if OBJEKT="$(osascript -e 'tell application "System Events" to get the name of every login item' 2>/dev/null)"; then
  if [ -n "$OBJEKT" ]; then
    printf '%s\n' "$OBJEKT" | sed 's/^/    /'
  else
    info "    (inga)"
  fi
else
  warn "Kunde inte läsa listan (kräver Automation-behörighet; fungerar inte över SSH)."
  info "  Titta själv i Systeminställningar > Allmänt > Inloggningsobjekt."
fi
info "Ta bort ett: Systeminställningar > Allmänt > Inloggningsobjekt, eller be Claude."
echo

BACKUP_DIR="$HOME/macmini-avstangda-startprogram"

granska_katalog() {
  # $1 = katalog, $2 = "user" (din användare), "sysagent" (alla användare)
  #      eller "daemon" (systemtjänst – stängs av utan att flytta filen)
  local katalog="$1" typ="$2" plist etikett dest etikett_i_fil
  [ -d "$katalog" ] || return 0
  for plist in "$katalog"/*.plist; do
    [ -e "$plist" ] || continue
    etikett="$(basename "$plist" .plist)"
    case "$etikett" in
      com.apple.*) continue ;;  # rör aldrig Apples egna
      homebrew.*|com.anthropic.*|org.homeassistant.*|com.philipawad.*) continue ;;  # våra egna tjänster
      com.tailscale.*|com.zerotier.*|com.teamviewer.*|com.anydesk.*|net.openvpn.*|com.wireguard.*|com.logmein.*)
        warn "Hoppar över '$etikett' – fjärråtkomst/VPN, stäng inte av den härifrån."
        continue ;;
    esac

    info "Startprogram: $etikett"
    info "  Fil: $plist"
    info "  Kör:"
    { defaults read "$plist" Program 2>/dev/null || defaults read "$plist" ProgramArguments 2>/dev/null; } | head -5 | sed 's/^/    /'

    if [ "$typ" = "daemon" ]; then
      warn "  Detta är en systemtjänst. Är det ett VPN- eller fjärrstyrningsprogram"
      warn "  och du är ansluten på distans just nu: svara N."
      if confirm "Stäng av '$etikett' från och med nästa omstart? (ångras med launchctl enable)"; then
        etikett_i_fil="$(defaults read "$plist" Label 2>/dev/null || echo "$etikett")"
        sudo launchctl disable "system/$etikett_i_fil"
        info "Avstängd från nästa omstart. Tjänsten som kör nu påverkas inte."
        info "Ångra: sudo launchctl enable system/$etikett_i_fil"
      fi
      continue
    fi

    # user/sysagent: stäng av nu och flytta undan filen (säkerhetskopieras per källa)
    if [ "$typ" = "user" ]; then
      dest="$BACKUP_DIR/user-agents"
    else
      dest="$BACKUP_DIR/library-agents"
    fi
    if [ -e "$dest/$(basename "$plist")" ]; then
      warn "Hoppar över '$etikett' – det finns redan en säkerhetskopia i $dest. Flytta undan den först."
      continue
    fi
    if confirm "Stäng av startprogrammet '$etikett'? (säkerhetskopieras, går att ångra)"; then
      mkdir -p "$dest"
      launchctl bootout "gui/$(id -u)" "$plist" 2>/dev/null
      if [ "$typ" = "user" ]; then
        mv "$plist" "$dest/" && info "Avstängd. Ångra: mv '$dest/$(basename "$plist")' '$katalog/' och starta om."
      else
        sudo mv "$plist" "$dest/" && info "Avstängd. Ångra: sudo mv '$dest/$(basename "$plist")' '$katalog/' och starta om."
      fi
    fi
  done
}

info "Nu går vi igenom tredjeparts-startprogram ett i taget (svara N om du är osäker):"
granska_katalog "$HOME/Library/LaunchAgents" user
granska_katalog "/Library/LaunchAgents" sysagent
granska_katalog "/Library/LaunchDaemons" daemon
echo

# --- 6. Sådant som måste göras i Systeminställningar ------------------------
log "6. Två saker att göra själv (engångsgrej, i Systeminställningar):"
warn "FILEVAULT AV FÖRST: Integritet och säkerhet > FileVault > Stäng av."
info "  Med FileVault på stannar datorn på lösenordsskärmen efter strömavbrott,"
info "  och automatisk inloggning är utgråad tills FileVault är av."
warn "AUTOMATISK INLOGGNING: Användare och grupper > 'Logga in automatiskt som' > välj din användare."
info "  Utan den startar inte dina program (Home Assistant m.m.) förrän någon loggat in efter omstart."
echo

log "Optimering klar! Starta om datorn när du är klar med alla skript."
info "Nästa steg: ./04-network.sh gör datorn synlig och nåbar i nätverket."
echo
info "ÅNGRA-LATHUND (defaults delete kan klaga om en nyckel aldrig sattes – ofarligt):"
info "  Energi (sömn, Wake on LAN, autostart m.m.) till standard:"
info "      sudo pmset restoredefaults"
info "  Auto-uppdateringar av igen (en rad per nyckel):"
info "      sudo defaults delete /Library/Preferences/com.apple.SoftwareUpdate AutomaticCheckEnabled"
info "      (samma för AutomaticDownload, CriticalUpdateInstall, ConfigDataInstall)"
info "  Animationer och App Nap på igen:"
info "      defaults delete com.apple.dock launchanim"
info "      defaults delete com.apple.dock expose-animation-duration"
info "      defaults delete NSGlobalDomain NSAutomaticWindowAnimationsEnabled"
info "      defaults delete NSGlobalDomain NSAppSleepDisabled; killall Dock"
info "  Dock alltid synlig igen:  defaults delete com.apple.dock autohide; killall Dock"
info "  Kraschrutor på igen:      defaults delete com.apple.CrashReporter DialogType"
info "  Rörelse/genomskinlighet:  defaults delete com.apple.universalaccess reduceMotion"
info "                            defaults delete com.apple.universalaccess reduceTransparency"
info "  Spotlight på igen (alla volymer):  sudo mdutil -a -i on"
info "  Startprogram (agenter): flytta tillbaka från $BACKUP_DIR"
info "      user-agents/    → ~/Library/LaunchAgents/          (vanlig mv)"
info "      library-agents/ → /Library/LaunchAgents/           (kräver sudo mv)"
info "      ... och starta om datorn."
info "  Systemtjänster (daemons): sudo launchctl enable system/<namn> och starta om."
