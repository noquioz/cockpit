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

# --- Liens --------------------------------------------------------------------
# os_link <cible> <lien> : crée le lien (le parent existe, le lien n'existe pas).
os_link() { ln -s "$1" "$2"; }

# os_link_target <lien> : cible d'un lien posé par os_link, code 1 si ce n'en est pas un.
os_link_target() {
  [ -L "$1" ] || return 1
  readlink "$1"
}

# os_link_state <lien> <cible> : « ok » à jour, « stale » copie périmée intacte, « edited » copie
# modifiée à la main. Toujours « ok » sous macOS (liens symboliques).
os_link_state() { printf 'ok\n'; }

# os_link_remove <lien> : retire le lien, jamais ce vers quoi il pointe.
os_link_remove() { rm -f "$1"; }
