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

# --- Tâche horaire (launchd) --------------------------------------------------
_OS_PLIST="$HOME/Library/LaunchAgents/ch.cockpit.pull.plist"

os_schedule_label() { printf 'launchd\n'; }

# os_schedule_file : fichier qui décrit la tâche (sauvegardé dans les instantanés).
os_schedule_file() { printf '%s\n' "$_OS_PLIST"; }

os_schedule_install() {
  local root template content domain try
  root="$(cockpit_root)"
  template="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/launchd/ch.cockpit.pull.plist.template"
  domain="gui/$(id -u)"
  content="$(cat "$template")"
  content="${content//__COCKPIT_ROOT__/$root}"
  content="${content//__LOG_DIR__/$LOG_DIR}"
  content="${content//__HOME__/$HOME}"
  mkdir -p "$(dirname "$_OS_PLIST")" "$LOG_DIR"
  printf '%s\n' "$content" > "$_OS_PLIST"
  launchctl bootout "$domain/ch.cockpit.pull" >/dev/null 2>&1 || true
  # bootout est asynchrone : bootstrap peut échouer un court instant (« Bootstrap failed: 5 »).
  for try in 1 2 3 4 5; do
    if launchctl bootstrap "$domain" "$_OS_PLIST" 2>/dev/null; then
      say_ok "Synchronisation horaire installée."
      return 0
    fi
    sleep 1
  done
  say_err "launchd refuse de charger ch.cockpit.pull, essaie : launchctl bootstrap $domain \"$_OS_PLIST\""
  return 1
}

os_schedule_status() { launchctl list ch.cockpit.pull >/dev/null 2>&1; }

os_schedule_missing_msg() { printf 'Tâche launchd ch.cockpit.pull absente : lance `cockpit setup`.\n'; }

os_schedule_remove() {
  if [ -z "${COCKPIT_SKIP_SCHEDULE:-}${COCKPIT_SKIP_LAUNCHD:-}" ]; then
    launchctl bootout "gui/$(id -u)/ch.cockpit.pull" >/dev/null 2>&1 || true
  fi
  rm -f "$_OS_PLIST"
}

# --- Paquets (Homebrew) -------------------------------------------------------
# _os_brew_name <outil> : « formule » ou « --cask nom ». Code 2 si l'outil est inconnu.
_os_brew_name() {
  case "$1" in
    jq|fd|gh|git) printf '%s\n' "$1" ;;
    rg) echo ripgrep ;;
    bats) echo bats-core ;;
    pass-cli) echo proton-pass-cli ;;
    op) echo "--cask 1password-cli" ;;
    *) say_err "Outil inconnu pour l'installation : $1."; return 2 ;;
  esac
}

# os_pkg_install <outil…> : installe les outils (noms de Cockpit : jq rg fd bats gh git pass-cli op).
# Les formules partent en une seule commande, chaque cask à part.
os_pkg_install() {
  local t n formulas=""
  for t in "$@"; do
    n="$(_os_brew_name "$t")" || return
    case "$n" in
      --cask*) brew install $n || return ;;
      *) formulas="$formulas $n" ;;
    esac
  done
  # shellcheck disable=SC2086
  [ -z "$formulas" ] || brew install $formulas
}

# os_pkg_hint <outil> : commande à proposer à l'utilisateur.
os_pkg_hint() { printf 'brew install %s\n' "$(_os_brew_name "$1")"; }

# os_install_launchers / os_remove_launchers : lanceurs pour PowerShell, rien sous macOS.
os_install_launchers() { :; }
os_remove_launchers() { :; }
