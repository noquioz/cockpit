# Couche OS : macOS. Voir lib/os/os.sh pour l'interface.
# shellcheck shell=bash

os_name() { printf 'macos\n'; }

COCKPIT_STATE_DIR="$HOME/Library/Application Support/cockpit"
LOG_DIR="$HOME/Library/Logs/cockpit"

os_machine() {
  local name="" scutil
  # /usr/sbin manque dans les environnements réduits (launchd, SSH).
  scutil="$(command -v scutil || echo /usr/sbin/scutil)"
  name="$("$scutil" --get LocalHostName 2>/dev/null)" || name=""
  if [ -z "$name" ]; then
    printf '❌ Impossible de lire le nom de cette machine (scutil --get LocalHostName).\n' >&2
    return 1
  fi
  printf '%s\n' "$name" | tr '[:upper:]' '[:lower:]'
}

os_path_win() { printf '%s\n' "$1"; }

os_bash_path() { printf '/bin/bash\n'; }

# Homebrew neuf (Apple Silicon) n'est dans aucun profil de shell : sans lui, jq, pass-cli ou op
# manquent dans chaque nouvelle conversation d'un agent, sous launchd ou dans un MCP. Ses dossiers
# (COCKPIT_BREW_PATH, séparés par « : ») sont ajoutés en fin de PATH s'ils existent et manquent.
os_add_tool_paths() {
  _os_append_paths "${COCKPIT_BREW_PATH-/opt/homebrew/bin:/usr/local/bin}"
}

# os_git_tune <dépôt> : réglages git propres au système. Rien sous macOS.
os_git_tune() { :; }
