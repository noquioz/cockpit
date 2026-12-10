# Fonctions et constantes partagées par bin/cockpit et les scripts de skills.
# shellcheck shell=bash

BACKUP_ROOT="$HOME/.cockpit-backup"

say_ok()   { printf '✅ %s\n' "$*"; }
say_warn() { printf '⚠️  %s\n' "$*" >&2; }
say_err()  { printf '❌ %s\n' "$*" >&2; }

# _os_append_paths <dossiers séparés par « : »> : ajoute en fin de PATH ceux qui existent et
# manquent.
_os_append_paths() {
  local rest="$1" d
  while [ -n "$rest" ]; do
    d="${rest%%:*}"
    case "$rest" in
      *:*) rest="${rest#*:}" ;;
      *) rest="" ;;
    esac
    { [ -n "$d" ] && [ -d "$d" ]; } || continue
    case ":$PATH:" in
      *":$d:"*) ;;
      *) PATH="$PATH:$d" ;;
    esac
  done
  export PATH
}

# Couche OS : COCKPIT_OS, COCKPIT_STATE_DIR, LOG_DIR et les fonctions os_*.
# shellcheck source=os/os.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/os/os.sh" || { return 1 2>/dev/null || exit 1; }

cockpit_root() { printf '%s\n' "${COCKPIT_ROOT:-$HOME/Cockpit}"; }

cockpit_machine() {
  if [ -n "${COCKPIT_MACHINE:-}" ]; then
    printf '%s\n' "$COCKPIT_MACHINE" | tr '[:upper:]' '[:lower:]'
    return
  fi
  os_machine
}

agent_name() {
  local machine
  machine="$(cockpit_machine)" || return 1
  printf 'cockpit-%s\n' "$machine"
}

