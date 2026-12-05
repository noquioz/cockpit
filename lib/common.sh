# Fonctions et constantes partagées par bin/cockpit et les scripts de skills.
# shellcheck shell=bash

BACKUP_ROOT="$HOME/.cockpit-backup"
LOG_DIR="$HOME/Library/Logs/cockpit"
COCKPIT_STATE_DIR="$HOME/Library/Application Support/cockpit"

# Homebrew neuf (Apple Silicon) n'est dans aucun profil de shell : sans lui, jq, pass-cli ou op
# manquent dans chaque nouvelle conversation d'un agent, sous launchd ou dans un MCP. Ses dossiers
# (COCKPIT_BREW_PATH, séparés par « : ») sont ajoutés en fin de PATH s'ils existent et manquent.
_cockpit_brew_path() {
  local rest="${COCKPIT_BREW_PATH-/opt/homebrew/bin:/usr/local/bin}" d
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
_cockpit_brew_path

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
