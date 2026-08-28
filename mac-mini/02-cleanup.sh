#!/bin/bash
# 02-cleanup.sh – Städar bort skräp som tar plats och drar ner prestandan.
#
# SÄKERT SOM STANDARD: utan flaggor körs en TORRKÖRNING som bara visar vad som
# skulle tas bort. Kör med --kör för att städa på riktigt. Varje steg frågar
# innan något raderas, och skriptet rör ALDRIG dokument, bilder eller filer du
# behållit – med ett enda undantag: steg 4 kan tömma papperskorgen, och bara
# om du uttryckligen svarar ja.
#
#   ./02-cleanup.sh          # torrkörning – visar bara
#   ./02-cleanup.sh --kör    # städar på riktigt (frågar per steg)

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

case "${1:-}" in
  --kör|--kor|--run) DRY_RUN=0 ;;
  "") DRY_RUN=1 ;;
  *) echo "Okänd flagga: $1  (använd --kör för att städa på riktigt)"; exit 1 ;;
esac
export DRY_RUN

. "$SCRIPT_DIR/lib/common.sh"

require_macos

if [ "$DRY_RUN" = "1" ]; then
  warn "TORRKÖRNING – ingenting tas bort. Kör './02-cleanup.sh --kör' när du är redo."
fi
echo

# --- 1. Homebrew -------------------------------------------------------------
if have brew; then
  log "1. Homebrew: rensar gamla versioner och nedladdningar"
  SAMMANFATTNING="$(brew cleanup -n 2>/dev/null | tail -1)"
  info "Att rensa: ${SAMMANFATTNING:-ingenting – redan rent}"
  if confirm "Kör 'brew cleanup' och 'brew autoremove'?"; then
    run brew cleanup --prune=all
    run brew autoremove
  fi
else
  log "1. Homebrew är inte installerat – hoppar över (05-stack.sh installerar det)."
fi
echo

# --- 2. Användarens cachar ---------------------------------------------------
log "2. Cachefiler (byggs upp igen automatiskt, säkra att ta bort)"
info "~/Library/Caches: $(dir_size "$HOME/Library/Caches")"
if confirm "Töm ~/Library/Caches?"; then
  # Töm innehållet, inte själva katalogen. Program som kör kan skapa nya filer
  # direkt – det är väntat och ofarligt.
  run /bin/sh -c 'rm -rf "$HOME/Library/Caches/"* 2>/dev/null; true'
fi
echo

# --- 3. Gamla loggar ---------------------------------------------------------
log "3. Loggfiler"
info "~/Library/Logs: $(dir_size "$HOME/Library/Logs")"
if confirm "Töm ~/Library/Logs?"; then
  run /bin/sh -c 'rm -rf "$HOME/Library/Logs/"* 2>/dev/null; true'
fi
echo

# --- 4. Papperskorgen --------------------------------------------------------
log "4. Papperskorgen"
if ! ls -A "$HOME/.Trash" >/dev/null 2>&1; then
  warn "Terminalen får inte läsa papperskorgen (macOS-skydd)."
  info "  Töm den via Finder i stället, eller ge Terminal 'Full diskåtkomst'"
  info "  (Systeminställningar > Integritet och säkerhet) och kör om skriptet."
elif [ -z "$(ls -A "$HOME/.Trash" 2>/dev/null)" ]; then
  info "Papperskorgen är redan tom."
else
  info "~/.Trash: $(dir_size "$HOME/.Trash")"
  if confirm "Töm papperskorgen? (går INTE att ångra)"; then
    # Finder tömmer med sina egna rättigheter och tar även dolda filer.
    # Första gången frågar macOS om Terminal får styra Finder – svara Tillåt.
    if ! run osascript -e 'tell application "Finder" to empty trash'; then
      warn "Gick inte (kör du över SSH utan inloggad skärm? Töm via Skärmdelning eller Finder)."
    fi
  fi
fi
echo

# --- 5. Time Machine – lokala ögonblicksbilder ------------------------------
log "5. Lokala Time Machine-ögonblicksbilder (kan uppta många GB 'renande' utrymme)"
snap_count="$(tmutil listlocalsnapshots / 2>/dev/null | grep -c com.apple)"
info "Antal ögonblicksbilder: ${snap_count:-0}"
if [ "${snap_count:-0}" -gt 0 ] && confirm "Gallra lokala ögonblicksbilder? (påverkar inte backuper på extern disk)"; then
  run sudo tmutil thinlocalsnapshots / 999999999999 4
fi
echo

# --- 6. Utvecklarskräp -------------------------------------------------------
log "6. Utvecklarskräp (Xcode med mera)"
XCODE_DD="$HOME/Library/Developer/Xcode/DerivedData"
if [ -d "$XCODE_DD" ]; then
  info "Xcode DerivedData: $(dir_size "$XCODE_DD")"
  if confirm "Töm Xcode DerivedData? (byggs om vid behov)"; then
    run /bin/sh -c 'rm -rf "$HOME/Library/Developer/Xcode/DerivedData/"* 2>/dev/null; true'
  fi
else
  info "Ingen Xcode DerivedData hittades – bra."
fi

for rad in \
  "npm|npm cache clean --force" \
  "pip3|pip3 cache purge" \
  "uv|uv cache clean"
do
  verktyg="${rad%%|*}"
  kommando="${rad#*|}"
  # Apples pip3-skal utan kommandoradsverktyg skulle öppna en installationsruta.
  if [ "$verktyg" = "pip3" ] && [ "$(command -v pip3)" = "/usr/bin/pip3" ] && ! xcode-select -p >/dev/null 2>&1; then
    continue
  fi
  if have "$verktyg"; then
    if confirm "Rensa ${verktyg}-cachen? ($kommando)"; then
      run /bin/sh -c "$kommando"
    fi
  fi
done
echo

# --- 7. Docker ---------------------------------------------------------------
if have docker && docker info >/dev/null 2>&1; then
  log "7. Docker: oanvända avbilder och byggcache"
  if confirm "Rensa oanvända Docker-avbilder och byggcache? (rör aldrig containrar, t.ex. Home Assistant)"; then
    run docker image prune -f
    run docker builder prune -f
  fi
else
  log "7. Docker kör inte just nu – hoppar över."
fi
echo

# --- 8. Sådant du bör titta på själv (tas ALDRIG bort automatiskt) -----------
log "8. Manuell översyn – det här tar skriptet ALDRIG bort åt dig:"

IOS_BACKUP="$HOME/Library/Application Support/MobileSync/Backup"
if [ -d "$IOS_BACKUP" ] && [ -n "$(ls -A "$IOS_BACKUP" 2>/dev/null)" ]; then
  warn "Gamla iPhone/iPad-backuper: $(dir_size "$IOS_BACKUP")"
  info "  Ta bort via Finder: klicka på din enhet > Hantera backuper. Eller titta i:"
  info "  $IOS_BACKUP"
fi

if [ -d "$HOME/Downloads" ]; then
  info "Största filerna i Hämtade filer:"
  du -sh "$HOME/Downloads"/* 2>/dev/null | sort -rh | head -10 | sed 's/^/    /'
fi

echo
info "Stora program du kanske inte behöver (ta bort genom att dra till papperskorgen):"
du -sh /Applications/*.app 2>/dev/null | sort -rh | head -15 | sed 's/^/    /'
warn "Ta INTE bort appar du är osäker på – fråga Claude först!"

echo
log "Städning klar."
info "Ledigt på disken nu: $(df -h / | awk 'NR==2 {print $4}')"
info "Nästa steg: kör ./03-optimize.sh för att snabba upp och serveranpassa datorn."
