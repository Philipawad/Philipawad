#!/bin/bash
# Gemensamma funktioner för alla mac-mini-skript.
# Skrivet för macOS inbyggda bash 3.2 – använd inga bash 4-finesser här.

set -u

# Säkerhetsspärr: städskripten använder $HOME i rm-kommandon – vägra köra om
# den mot förmodan skulle vara tom.
: "${HOME:?HOME är inte satt – avbryter av säkerhetsskäl}"

RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[0;33m'
BLUE=$'\033[0;34m'
BOLD=$'\033[1m'
NC=$'\033[0m'

log()  { printf '%s\n' "${GREEN}==>${NC} ${BOLD}$*${NC}"; }
info() { printf '%s\n' "${BLUE}  .${NC} $*"; }
warn() { printf '%s\n' "${YELLOW}  !${NC} $*"; }
err()  { printf '%s\n' "${RED}  x${NC} $*" >&2; }

require_macos() {
  if [ "$(uname -s)" != "Darwin" ]; then
    err "Det här skriptet ska köras på Mac mini:n (macOS)."
    exit 1
  fi
}

# DRY_RUN=1 → visa bara vad som skulle göras, ändra ingenting.
# (Stöds fullt ut av 02-cleanup.sh. Övriga skript ändrar på riktigt och vägrar
#  därför hellre köra med DRY_RUN=1 än att låtsas – de kontrollerar det själva.)
DRY_RUN="${DRY_RUN:-0}"

run() {
  if [ "$DRY_RUN" = "1" ]; then
    printf '%s %s\n' "${YELLOW}[torrkörning]${NC}" "$*"
    return 0
  fi
  "$@"
}

# confirm "Fråga?" → returnerar 0 vid ja. Vid dry-run svaras alltid nej.
confirm() {
  local svar
  if [ "$DRY_RUN" = "1" ]; then
    printf '%s %s [j/N] (torrkörning: hoppar över)\n' "${YELLOW}?${NC}" "$1"
    return 1
  fi
  printf '%s [j/N] ' "${BOLD}$1${NC}"
  read -r svar
  case "$svar" in
    j|J|ja|Ja|JA|y|Y|yes) return 0 ;;
    *) return 1 ;;
  esac
}

brew_prefix() {
  if [ -d /opt/homebrew ]; then
    echo /opt/homebrew
  else
    echo /usr/local
  fi
}

have() { command -v "$1" >/dev/null 2>&1; }

dir_size() {
  # Storlek på en katalog, "0B" om den inte finns.
  if [ -d "$1" ]; then
    du -sh "$1" 2>/dev/null | awk '{print $1}'
  else
    echo "0B"
  fi
}

# Be om sudo en gång och håll det vid liv medan skriptet kör.
need_sudo() {
  log "Vissa steg behöver administratörsrättigheter (sudo)."
  sudo -v || { err "Kunde inte få sudo-rättigheter."; exit 1; }
  # Håll sudo vid liv i bakgrunden tills skriptet avslutas.
  ( while true; do sudo -n true 2>/dev/null; sleep 50; kill -0 "$$" 2>/dev/null || exit; done ) &
  SUDO_KEEPALIVE_PID=$!
  trap 'kill "$SUDO_KEEPALIVE_PID" 2>/dev/null' EXIT
}
