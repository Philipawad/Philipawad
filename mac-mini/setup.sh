#!/bin/bash
# setup.sh – Huvudmeny för Mac mini-optimeringen. Kör den här så guidas du
# genom alla steg i rätt ordning.
#
#   ./setup.sh

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/lib/common.sh"

require_macos

while true; do
  echo
  printf '%s\n' "${BOLD}=== Mac mini – hemmaserver för Claude, Home Assistant och Python ===${NC}"
  echo
  echo "  1) Inventera datorn            (01-audit.sh – ändrar inget)"
  echo "  2) Städa bort skräp            (02-cleanup.sh – frågar innan allt)"
  echo "  3) Optimera för serverdrift    (03-optimize.sh)"
  echo "  4) Nätverk: synlig och nåbar   (04-network.sh)"
  echo "  5) Installera Claude/HA/Python (05-stack.sh)"
  echo "  6) Kör underhåll nu            (07-maintenance.sh)"
  echo
  echo "  a) Kör hela flödet 1→5 i ordning"
  echo "  q) Avsluta"
  echo
  printf 'Välj: '
  read -r val || { echo; exit 0; }

  case "$val" in
    1) "$SCRIPT_DIR/01-audit.sh" ;;
    2)
      "$SCRIPT_DIR/02-cleanup.sh"
      if confirm "Det där var en torrkörning. Vill du städa på riktigt nu?"; then
        "$SCRIPT_DIR/02-cleanup.sh" --kör
      fi
      ;;
    3) "$SCRIPT_DIR/03-optimize.sh" ;;
    4)
      printf 'Vilket namn ska datorn ha i nätverket? [macmini] '
      read -r namn
      "$SCRIPT_DIR/04-network.sh" "${namn:-macmini}"
      ;;
    5) "$SCRIPT_DIR/05-stack.sh" ;;
    6) "$SCRIPT_DIR/07-maintenance.sh" ;;
    a|A)
      if ! "$SCRIPT_DIR/01-audit.sh"; then
        err "Steg 1 (inventering) misslyckades – åtgärda felet ovan och försök igen."
        continue
      fi
      "$SCRIPT_DIR/02-cleanup.sh"
      if confirm "Det där var en torrkörning. Städa på riktigt nu?"; then
        "$SCRIPT_DIR/02-cleanup.sh" --kör
      fi
      if ! "$SCRIPT_DIR/03-optimize.sh"; then
        err "Steg 3 (optimering) misslyckades – åtgärda felet ovan och kör steget igen från menyn."
        continue
      fi
      printf 'Vilket namn ska datorn ha i nätverket? [macmini] '
      read -r namn
      if ! "$SCRIPT_DIR/04-network.sh" "${namn:-macmini}"; then
        err "Steg 4 (nätverk) misslyckades – åtgärda felet ovan och kör steget igen från menyn."
        continue
      fi
      if ! "$SCRIPT_DIR/05-stack.sh"; then
        err "Steg 5 (installation) misslyckades – åtgärda felet ovan och kör steget igen från menyn."
        continue
      fi
      echo
      log "Hela flödet är klart! Starta om datorn och läs sedan 06-remote.md."
      ;;
    q|Q) exit 0 ;;
    *) warn "Välj 1-6, a eller q." ;;
  esac
done
