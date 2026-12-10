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

# os_git_tune <dépôt> : réglages git propres au système. Sous macOS, aucun réglage, seulement
# les fichiers extraits en CRLF par erreur, réécrits en LF (git_eol_refresh).
os_git_tune() { git_eol_refresh "$1"; }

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

# --- Coffre local (trousseau macOS) -------------------------------------------
# Jetons machine des fournisseurs et secrets du fournisseur « keychain ».
# _security <arguments…> : unique point d'appel à « security ». Si COCKPIT_KEYCHAIN est défini
# (essai isolé), le chemin de ce trousseau est ajouté en dernier argument des commandes
# find, add et delete-generic-password, et à la ligne reçue par « security -i ». Le trousseau de la
# session n'est alors jamais touché. La ligne de « -i » peut contenir une valeur : elle ne
# transite que par l'entrée standard.
_security() {
  local kc="${COCKPIT_KEYCHAIN:-}" line=""
  if [ -n "$kc" ]; then
    case "$kc" in
      *[\"\\]*) say_err "COCKPIT_KEYCHAIN contient un guillemet ou une barre oblique inverse : chemin refusé."; return 2 ;;
    esac
    case "${1:-}" in
      -i)
        IFS= read -r line || true
        printf '%s "%s"\n' "$line" "$kc" | security -i
        return ;;
      find-generic-password|add-generic-password|delete-generic-password)
        security "$@" "$kc"
        return ;;
    esac
  fi
  security "$@"
}

# os_secret_put <service> <compte> : range la valeur lue sur l'entrée standard.
# Elle passe par l'entrée standard de « security -i » (printf est interne au shell) :
# elle n'apparaît dans aucun argument de processus.
os_secret_put() {
  local service="$1" account="$2" value
  value="$(cat)"
  case "$service$account" in
    *[\"\\]*|"") say_err "Nom d'entrée de trousseau invalide."; return 2 ;;
  esac
  # « security -i » lit une ligne et interprète guillemets et barres obliques.
  case "$value" in
    ""|*[\"\\]*|*$'\n'*|*$'\r'*) say_err "Valeur au format inattendu pour le trousseau : rien n'a été enregistré."; return 2 ;;
  esac
  # Sorties jetées, erreurs comprises : security pourrait recopier la ligne reçue.
  printf 'add-generic-password -U -s "%s" -a "%s" -w "%s"\n' "$service" "$account" "$value" \
    | _security -i >/dev/null 2>&1
  # « security -i » sort en 0 même en cas d'échec : on relit.
  if [ "$(_security find-generic-password -s "$service" -a "$account" -w 2>/dev/null)" != "$value" ]; then
    say_err "L'entrée $service ($account) n'a pas pu être enregistrée dans le trousseau."
    return 1
  fi
}

# os_secret_get <service> <compte> : affiche la valeur. Code 3 si absente,
# 36 (avec message) si le trousseau est verrouillé.
os_secret_get() {
  local rc=0
  _security find-generic-password -s "$1" -a "$2" -w 2>/dev/null || rc=$?
  case "$rc" in
    0) return 0 ;;
    36) say_err "Trousseau verrouillé : ouvre la session macOS (en SSH : security unlock-keychain), puis réessaie."
        return 36 ;;
    *) return 3 ;;
  esac
}

# os_secret_has <service> <compte> : l'entrée existe-t-elle ? (sans lire la valeur) Code 36 si
# le trousseau est verrouillé.
os_secret_has() {
  local rc=0
  _security find-generic-password -s "$1" -a "$2" >/dev/null 2>&1 || rc=$?
  case "$rc" in
    0|36) return "$rc" ;;
    *) return 1 ;;
  esac
}

# os_secret_del <service> <compte> : retire l'entrée (code 0 même si elle n'existait pas).
os_secret_del() { _security delete-generic-password -s "$1" -a "$2" >/dev/null 2>&1 || true; }

# os_secret_probe : coffre local utilisable ? 0 oui, 3 absent, 36 verrouillé (message affiché).
os_secret_probe() {
  local rc=0
  if ! command -v security >/dev/null 2>&1; then
    say_err "Commande security introuvable : le trousseau de macOS est inaccessible."
    return 3
  fi
  # Entrée volontairement absente : 44 = trousseau ouvert, 36 = verrouillé.
  _security find-generic-password -s cockpit-secret -a cockpit-sonde >/dev/null 2>&1 || rc=$?
  if [ "$rc" -eq 36 ]; then
    say_err "Trousseau verrouillé : ouvre la session macOS (en SSH : security unlock-keychain), puis réessaie."
    return 36
  fi
  return 0
}

os_secret_label() { printf 'Trousseau macOS\n'; }

# --- Outils BSD ---------------------------------------------------------------
# os_base64_decode : décode l'entrée standard.
os_base64_decode() { base64 -D; }
# os_sha256 <fichier> : empreinte SHA-256 en hexadécimal (entrée standard si « - »).
os_sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
# os_epoch <format strftime> <date> : secondes depuis 1970, code non nul si illisible.
os_epoch() { date -j -f "$1" "$2" +%s 2>/dev/null; }
# os_mtime <fichier> : date de modification en secondes, avec décimales si possible.
os_mtime() { /usr/bin/stat -f %Fm "$1"; }

# --- Fenêtre de saisie et navigateur ------------------------------------------
os_open_url() { open "$1" >/dev/null 2>&1; }

# Script AppleScript fixe : titre et lien arrivent en arguments (argv), jamais interpolés dans
# le code. Les arguments gardent l'UTF-8 (accents, guillemets), contrairement à system attribute
# qui le lit comme du MacRoman. Ils ne sont ni secrets ni interprétés.
# Renvoie « T » suivi de la valeur saisie, ou « L » si on a cliqué sur Ouvrir la page.
_SECRET_APPLESCRIPT='on run argv
set titre to item 1 of argv
set lien to item 2 of argv
if lien is "" then
  set boutons to {"Annuler", "Enregistrer"}
else
  set boutons to {"Annuler", "Ouvrir la page", "Enregistrer"}
end if
set reponse to display dialog titre default answer "" with hidden answer buttons boutons default button "Enregistrer" cancel button "Annuler"
if button returned of reponse is "Ouvrir la page" then return "L"
return "T" & (text returned of reponse)
end run'

# os_secret_dialog <titre> <lien> : met la valeur saisie dans SECRET_VALUE (variable du shell,
# jamais un argument). Codes : 0 saisie, 1 annulée ou fenêtre impossible (message déjà affiché).
os_secret_dialog() {
  local titre="$1" lien="$2" out="" errf rc err
  errf="$(mktemp)" || { say_err "Fenêtre de saisie impossible : crée plutôt l'élément dans l'app du gestionnaire de secrets."; return 1; }
  command -v osascript >/dev/null 2>&1 || {
    rm -f "$errf"
    say_err "Fenêtre de saisie impossible : crée plutôt l'élément dans l'app du gestionnaire de secrets."
    return 1
  }
  while :; do
    rc=0
    # « -- » : un titre qui commence par un tiret reste un argument, pas une option d'osascript.
    out="$(osascript -e "$_SECRET_APPLESCRIPT" -- "$titre" "$lien" 2>"$errf")" || rc=$?
    if [ "$rc" -ne 0 ]; then
      err="$(cat "$errf")"
      rm -f "$errf"
      case "$err" in
        *"User canceled"*|*"-128"*) say_err "Saisie annulée : rien n'a été enregistré." ;;
        *) say_err "Fenêtre de saisie impossible (pas de session graphique ?) : crée plutôt l'élément dans l'app du gestionnaire de secrets." ;;
      esac
      return 1
    fi
    case "$out" in
      L*) os_open_url "$lien" || say_warn "Impossible d'ouvrir la page : $lien" ;;
      T*) rm -f "$errf"; SECRET_VALUE="${out#T}"; out=""; return 0 ;;
      *) rm -f "$errf"; say_err "Fenêtre de saisie impossible : crée plutôt l'élément dans l'app du gestionnaire de secrets."; return 1 ;;
    esac
  done
}

# os_backup_mark_last <nom> : ~/.cockpit-backup/dernier désigne cet instantané.
os_backup_mark_last() { ln -sfn "$1" "$BACKUP_ROOT/dernier"; }

# os_list_apps : noms des .app de COCKPIT_APPS_DIRS (dossiers séparés par « : »).
os_list_apps() {
  local dirs="${COCKPIT_APPS_DIRS:-/Applications:$HOME/Applications}" dir app
  local IFS=:
  for dir in $dirs; do
    [ -d "$dir" ] || continue
    for app in "$dir"/*.app; do
      [ -e "$app" ] || continue
      basename "$app" .app
    done
  done
}

# os_list_packages : identifiants winget en tableau JSON, toujours vide sous macOS (Homebrew est
# lu à part par discover).
os_list_packages() { echo '[]'; }
