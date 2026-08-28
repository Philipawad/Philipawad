#!/bin/bash
# 07-maintenance.sh – Automatiskt veckounderhåll som håller minin snabb.
# Körs normalt av launchd varje söndag kl 04:00 (installeras av 05-stack.sh
# eller med --installera nedan). Går också att köra för hand.
#
#   ./07-maintenance.sh               # kör underhållet nu
#   ./07-maintenance.sh --installera  # schemalägg varje söndag 04:00
#   ./07-maintenance.sh --avinstallera

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

require_macos

if [ "$DRY_RUN" = "1" ]; then
  warn "07-maintenance.sh har ingen torrkörning – inga ändringar gjorda."
  exit 0
fi

PLIST_MALL="$SCRIPT_DIR/launchd/com.philipawad.maintenance.plist"
PLIST_MAL="$HOME/Library/LaunchAgents/com.philipawad.maintenance.plist"
LOGG="$HOME/Library/Logs/macmini-underhall.log"

case "${1:-}" in
  --installera)
    # Specialtecken i sökvägen skulle förstöra både sed-utbytet och plist-XML:en.
    case "$SCRIPT_DIR" in
      *[\&\|\<\>]*|*\\*)
        err "Verktygslådans mapp innehåller specialtecken (& | \\ < >):"
        err "  $SCRIPT_DIR"
        err "Flytta mappen till en enklare sökväg, t.ex. ~/Philipawad, och kör igen."
        exit 1
        ;;
    esac
    mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
    # Fyll i rätt sökvägar i mallen.
    sed -e "s|__SCRIPT__|$SCRIPT_DIR/07-maintenance.sh|g" \
        -e "s|__LOGG__|$LOGG|g" \
        "$PLIST_MALL" > "$PLIST_MAL"
    launchctl bootout "gui/$(id -u)" "$PLIST_MAL" 2>/dev/null
    launchctl bootstrap "gui/$(id -u)" "$PLIST_MAL" 2>/dev/null \
      || { sleep 2; launchctl bootstrap "gui/$(id -u)" "$PLIST_MAL" 2>/dev/null; }
    if launchctl print "gui/$(id -u)/com.philipawad.maintenance" >/dev/null 2>&1; then
      log "Veckounderhåll schemalagt: söndagar 04:00. Logg: $LOGG"
    else
      warn "Kunde inte aktivera schemat direkt (vanligt över SSH utan inloggad session på Macens skärm)."
      info "Filen är ändå installerad i ~/Library/LaunchAgents och laddas automatiskt"
      info "nästa gång du loggar in på minin (eller efter omstart med automatisk"
      info "inloggning på – se README, punkt 1)."
    fi
    exit 0
    ;;
  --avinstallera)
    launchctl bootout "gui/$(id -u)" "$PLIST_MAL" 2>/dev/null
    rm -f "$PLIST_MAL"
    log "Veckounderhållet är avstängt."
    exit 0
    ;;
  "") ;;
  *) echo "Okänd flagga: $1"; exit 1 ;;
esac

# --- Själva underhållet (medvetet försiktigt – inga frågor, inga risker) -----
echo "===== Underhåll startade $(date) ====="

# launchd kör med minimal PATH – peka ut Homebrew med absolut sökväg.
BREW="$(brew_prefix)/bin/brew"
if [ -x "$BREW" ]; then
  eval "$("$BREW" shellenv)"
  echo "-- Homebrew: uppdaterar och städar"
  brew update  || true
  brew upgrade || true
  brew cleanup --prune=all || true
  brew autoremove || true
else
  echo "-- Hoppar över Homebrew (hittades inte i $(brew_prefix)/bin)"
fi

echo "-- Rensar användarcache äldre än 30 dagar"
find "$HOME/Library/Caches" -type f -mtime +30 -delete 2>/dev/null || true

echo "-- Rensar loggar äldre än 30 dagar"
find "$HOME/Library/Logs" -type f -mtime +30 -delete 2>/dev/null || true

if have docker && docker info >/dev/null 2>&1; then
  echo "-- Docker: tar bort oanvända avbilder och byggcache (rör aldrig containrar)"
  docker image prune -f || true
  docker builder prune -f || true
  echo "-- Home Assistant: hämtar senaste versionen"
  if [ -f "$HOME/homeassistant/docker-compose.yml" ]; then
    ( cd "$HOME/homeassistant" && \
      { docker compose pull || docker-compose pull; } && \
      { docker compose up -d || docker-compose up -d; } ) || true
  fi
else
  echo "-- Hoppar över Docker/Home Assistant (docker saknas eller motorn kör inte)"
fi

echo "-- Ledigt diskutrymme: $(df -h / | awk 'NR==2 {print $4}')"
echo "===== Underhåll klart $(date) ====="
