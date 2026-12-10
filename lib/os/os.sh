# Couche OS : choisit lib/os/macos.sh ou lib/os/windows.sh. Chargé par lib/common.sh.
# COCKPIT_OS (macos ou windows) force le choix, sinon uname -s le donne.
# Chaque fichier d'OS définit la même interface :
#   os_name                       macos ou windows
#   COCKPIT_STATE_DIR, LOG_DIR    dossiers d'état et de journaux
#   os_machine                    nom de cette machine en minuscules (code 1 et message sinon)
#   os_path_win <chemin>          chemin au format Windows (identité sous macOS)
#   os_bash_path                  bash à lancer depuis l'extérieur (tâche planifiée, lanceurs)
#   os_add_tool_paths             dossiers d'outils connus ajoutés en fin de PATH
# shellcheck shell=bash

_os_detect() {
  local s
  case "${COCKPIT_OS:-}" in
    macos|windows) printf '%s\n' "$COCKPIT_OS"; return 0 ;;
    "") ;;
    *) say_err "Système non pris en charge : COCKPIT_OS=$COCKPIT_OS (macos ou windows)."; return 1 ;;
  esac
  s="$(uname -s 2>/dev/null || true)"
  case "$s" in
    Darwin) printf 'macos\n' ;;
    MINGW*|MSYS*|CYGWIN*) printf 'windows\n' ;;
    *) say_err "Système non pris en charge : ${s:-inconnu}. Cockpit tourne sous macOS, et sous Windows dans Git Bash."
       return 1 ;;
  esac
}

COCKPIT_OS="$(_os_detect)" || return 1
export COCKPIT_OS
# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$COCKPIT_OS.sh" || return 1
os_add_tool_paths
