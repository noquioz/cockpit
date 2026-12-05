# Fonctions et constantes partagées par bin/cockpit et les scripts de skills.
# shellcheck shell=bash

BACKUP_ROOT="$HOME/.cockpit-backup"
LOG_DIR="$HOME/Library/Logs/cockpit"
COCKPIT_STATE_DIR="$HOME/Library/Application Support/cockpit"

cockpit_root() { printf '%s\n' "${COCKPIT_ROOT:-$HOME/Cockpit}"; }

cockpit_machine() {
  local name="${COCKPIT_MACHINE:-}" scutil
  if [ -z "$name" ]; then
    # /usr/sbin manque dans les environnements réduits (launchd, SSH).
    scutil="$(command -v scutil || echo /usr/sbin/scutil)"
    name="$("$scutil" --get LocalHostName 2>/dev/null)" || name=""
  fi
  if [ -z "$name" ]; then
    printf '❌ Impossible de lire le nom de ce Mac (scutil --get LocalHostName).\n' >&2
    return 1
  fi
  printf '%s\n' "$name" | tr '[:upper:]' '[:lower:]'
}

agent_name() {
  local machine
  machine="$(cockpit_machine)" || return 1
  printf 'cockpit-%s\n' "$machine"
}

say_ok()   { printf '✅ %s\n' "$*"; }
say_warn() { printf '⚠️  %s\n' "$*" >&2; }
say_err()  { printf '❌ %s\n' "$*" >&2; }
