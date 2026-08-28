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

PLIST_MALL="$SCRIPT_DIR/launchd/com.philipawad.maintenance.plist"
PLIST_MAL="$HOME/Library/LaunchAgents/com.philipawad.maintenance.plist"
LOGG="$HOME/Library/Logs/macmini-underhall.log"

case "${1:-}" in
  --installera)
    mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
    # Fyll i rätt sökvägar i mallen.
    sed -e "s|__SCRIPT__|$SCRIPT_DIR/07-maintenance.sh|g" \
        -e "s|__LOGG__|$LOGG|g" \
        "$PLIST_MALL" > "$PLIST_MAL"
    launchctl bootout "gui/$(id -u)" "$PLIST_MAL" 2>/dev/null
    launchctl bootstrap "gui/$(id -u)" "$PLIST_MAL"
    log "Veckounderhåll schemalagt: söndagar 04:00. Logg: $LOGG"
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

if have brew; then
  eval "$("$(brew_prefix)/bin/brew" shellenv)"
  echo "-- Homebrew: uppdaterar och städar"
  brew update  || true
  brew upgrade || true
  brew cleanup --prune=all || true
  brew autoremove || true
fi

echo "-- Rensar användarcache äldre än 30 dagar"
find "$HOME/Library/Caches" -type f -mtime +30 -delete 2>/dev/null || true

echo "-- Rensar loggar äldre än 30 dagar"
find "$HOME/Library/Logs" -type f -mtime +30 -delete 2>/dev/null || true

if have docker && docker info >/dev/null 2>&1; then
  echo "-- Docker: tar bort oanvända avbilder/byggcache"
  docker system prune -f || true
  echo "-- Home Assistant: hämtar senaste versionen"
  if [ -f "$HOME/homeassistant/docker-compose.yml" ]; then
    ( cd "$HOME/homeassistant" && \
      { docker compose pull || docker-compose pull; } && \
      { docker compose up -d || docker-compose up -d; } ) || true
  fi
fi

echo "-- Ledigt diskutrymme: $(df -h / | awk 'NR==2 {print $4}')"
echo "===== Underhåll klart $(date) ====="
