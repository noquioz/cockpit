# Couche OS : Windows, dans Git Bash (Git for Windows). Voir lib/os/os.sh pour l'interface.
# shellcheck shell=bash

os_name() { printf 'windows\n'; }

if [ -z "${LOCALAPPDATA:-}" ]; then
  say_err "LOCALAPPDATA est vide : lance Cockpit depuis une session Windows ordinaire."
  return 1
fi
_OS_LOCALAPPDATA="$(cygpath -u "$LOCALAPPDATA")"
COCKPIT_STATE_DIR="$_OS_LOCALAPPDATA/cockpit"
LOG_DIR="$COCKPIT_STATE_DIR/logs"

os_machine() {
  if [ -z "${COMPUTERNAME:-}" ]; then
    printf '❌ Impossible de lire le nom de cette machine (COMPUTERNAME est vide).\n' >&2
    return 1
  fi
  printf '%s\n' "$COMPUTERNAME" | tr '[:upper:]' '[:lower:]'
}

os_path_win() { cygpath -w "$1"; }

# bash.exe de Git (dossier bin de l'installation) : il prépare lui-même le PATH de Git Bash.
os_bash_path() {
  if [ -n "${COCKPIT_GIT_BASH:-}" ]; then
    printf '%s\n' "$COCKPIT_GIT_BASH"
    return
  fi
  local root
  root="$(cygpath -w /)"
  root="${root%\\}"
  printf '%s\\bin\\bash.exe\n' "$root"
}

# Dossiers où winget et Cockpit posent leurs outils, absents d'un shell ouvert avant l'installation.
os_add_tool_paths() {
  _os_append_paths "${COCKPIT_WIN_TOOL_PATH-$_OS_LOCALAPPDATA/Microsoft/WinGet/Links:$COCKPIT_STATE_DIR/bin:/c/Program Files/GitHub CLI}"
  # jq.exe convertit sinon les sauts de ligne en CRLF, y compris dans les pipes.
  # Seulement si ce jq accepte --binary (jq.exe), sans masquer un jq absent aux prérequis.
  if command jq --binary -n 1 >/dev/null 2>&1; then
    jq() { command jq --binary "$@"; }
  fi
}

# os_git_tune <dépôt> : pas de conversion CRLF (bash refuse les « \r ») ni de bit exécutable lu
# sur le disque. Un dépôt propre déjà converti en CRLF est réécrit en LF. Un dépôt avec des
# changements n'est jamais touché, sauf les fichiers que git voit inchangés (git_eol_refresh).
os_git_tune() {
  local repo="$1" clean=""
  git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || return 0
  # Propreté lue avant de couper la conversion : ensuite, chaque fichier CRLF paraîtrait modifié.
  [ -n "$(git -C "$repo" status --porcelain 2>/dev/null)" ] || clean=1
  git -C "$repo" config core.autocrlf false
  git -C "$repo" config core.fileMode false
  # Fichiers suivis convertis en CRLF : supprimés puis extraits de nouveau, sans conversion.
  git_eol_refresh "$repo" "$clean"
}

# --- Liens --------------------------------------------------------------------
# Symlink natif si Windows le permet (mode développeur), sinon jonction pour un dossier et
# copie pour un fichier. Les copies sont notées dans copies.list : « lien TAB cible TAB cksum ».
_OS_COPIES="$COCKPIT_STATE_DIR/copies.list"

_os_copies_drop() {
  local tmp
  [ -f "$_OS_COPIES" ] || return 0
  tmp="$(mktemp "$_OS_COPIES.XXXXXX")"
  awk -F'\t' -v l="$1" '$1 != l' "$_OS_COPIES" > "$tmp"
  mv "$tmp" "$_OS_COPIES"
}

_os_copy_field() {
  [ -f "$_OS_COPIES" ] || return 1
  awk -F'\t' -v l="$1" -v n="$2" '$1 == l { v = $n; f = 1 } END { if (f) print v; else exit 1 }' "$_OS_COPIES"
}

_os_cksum() { cksum < "$1" | awk '{ print $1 "-" $2 }'; }

os_link() {
  local target="$1" dest="$2"
  if MSYS=winsymlinks:nativestrict ln -s "$target" "$dest" 2>/dev/null; then
    _os_copies_drop "$dest"
    return 0
  fi
  if [ -d "$target" ]; then
    cmd //c mklink //J "$(cygpath -w "$dest")" "$(cygpath -w "$target")" >/dev/null 2>&1 && return 0
    say_err "Impossible de lier $dest (ni lien ni jonction)."
    return 1
  fi
  cp "$target" "$dest" || return 1
  _os_copies_drop "$dest"
  mkdir -p "$(dirname "$_OS_COPIES")"
  printf '%s\t%s\t%s\n' "$dest" "$target" "$(_os_cksum "$dest")" >> "$_OS_COPIES"
}

os_link_target() {
  if [ -L "$1" ]; then
    readlink "$1"
    return
  fi
  [ -f "$1" ] || return 1
  _os_copy_field "$1" 2
}

os_link_state() {
  local dest="$1" target="$2" sum
  if [ -L "$dest" ] || cmp -s "$dest" "$target"; then
    printf 'ok\n'
    return
  fi
  sum="$(_os_copy_field "$dest" 3)" || sum=""
  if [ "$sum" = "$(_os_cksum "$dest")" ]; then printf 'stale\n'; else printf 'edited\n'; fi
}

# Une jonction se retire par rmdir : rm pourrait vider le dossier visé.
os_link_remove() {
  if [ -L "$1" ]; then
    cmd //c rmdir "$(cygpath -w "$1")" >/dev/null 2>&1 || rm -f "$1"
  else
    rm -f "$1"
  fi
  _os_copies_drop "$1"
}

# --- Tâche horaire (Planificateur de tâches) ----------------------------------
_OS_TASK='Cockpit\pull'
_OS_VBS="$COCKPIT_STATE_DIR/pull.vbs"

os_schedule_label() { printf 'Planificateur de tâches\n'; }

os_schedule_file() { printf '%s\n' "$_OS_VBS"; }

# Le lanceur .vbs (sans fenêtre) appelle bash.exe de Git avec cockpit pull. Chemins entre
# apostrophes dans la commande bash : un chemin qui en contient une est refusé.
os_schedule_install() {
  local root template content
  root="$(cockpit_root)"
  case "$root$LOG_DIR" in
    *"'"*|*'"'*) say_err "Chemin avec une apostrophe ou un guillemet ($root) : tâche horaire non installée."; return 1 ;;
  esac
  template="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)/windows/pull.vbs.template"
  content="$(cat "$template")"
  # bash 5.2 et plus lirait « & » du remplacement comme le motif trouvé (sans effet en 3.2).
  shopt -u patsub_replacement 2>/dev/null || true
  local bash_exe cockpit="$root/bin/cockpit" log="$LOG_DIR/pull-tache.log"
  bash_exe="$(os_bash_path)"
  content="${content//__BASH__/$bash_exe}"
  content="${content//__ROOT__/$root}"
  content="${content//__COCKPIT__/$cockpit}"
  content="${content//__LOG__/$log}"
  mkdir -p "$COCKPIT_STATE_DIR" "$LOG_DIR"
  # UTF-16LE avec BOM : sans BOM, WSH lit le .vbs dans la page de code ANSI (chemin accentué).
  { printf '\377\376'; printf '%s\n' "$content" | sed 's/$/\r/' | iconv -f UTF-8 -t UTF-16LE; } > "$_OS_VBS"
  if schtasks //Create //F //SC HOURLY //TN "$_OS_TASK" //TR "wscript.exe \"$(cygpath -w "$_OS_VBS")\"" >/dev/null 2>&1; then
    say_ok "Synchronisation horaire installée (Planificateur de tâches)."
    return 0
  fi
  say_err "Le Planificateur de tâches refuse la tâche $_OS_TASK : lance schtasks /Create /SC HOURLY /TN $_OS_TASK /TR \"wscript.exe $(cygpath -w "$_OS_VBS")\" dans PowerShell."
  return 1
}

os_schedule_status() { schtasks //Query //TN "$_OS_TASK" >/dev/null 2>&1; }

os_schedule_missing_msg() { printf 'Tâche planifiée %s absente : lance `cockpit setup`.\n' "$_OS_TASK"; }

os_schedule_remove() {
  if [ -z "${COCKPIT_SKIP_SCHEDULE:-}${COCKPIT_SKIP_LAUNCHD:-}" ]; then
    schtasks //Delete //F //TN "$_OS_TASK" >/dev/null 2>&1 || true
  fi
  rm -f "$_OS_VBS"
}

# --- PowerShell ---------------------------------------------------------------
# os_powershell <script de lib/os/windows> [arguments…] : lance un script fixe du moteur, sans
# profil ni changement de la stratégie d'exécution de la machine.
os_powershell() {
  local script="$1"
  shift
  if ! command -v powershell.exe >/dev/null 2>&1; then
    say_err "PowerShell introuvable (powershell.exe) : il est fourni avec Windows, vérifie le PATH."
    return 1
  fi
  powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass \
    -File "$(cygpath -w "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)/windows/$script")" "$@"
}

# --- Paquets (winget) ---------------------------------------------------------
BATS_VERSION_WIN=v1.11.1

_os_winget_id() {
  case "$1" in
    jq) echo jqlang.jq ;;
    rg) echo BurntSushi.ripgrep.MSVC ;;
    fd) echo sharkdp.fd ;;
    gh) echo GitHub.cli ;;
    git) echo Git.Git ;;
    pass-cli) echo Proton.ProtonPass.CLI ;;
    op) echo AgileBits.1Password.CLI ;;
    python) echo Python.Python.3.13 ;;
    *) say_err "Outil inconnu pour l'installation : $1."; return 2 ;;
  esac
}

# bats n'est pas sur winget : clone de la version épinglée, lien dans le dossier des lanceurs.
_os_install_bats() {
  local dir="$COCKPIT_STATE_DIR/bats"
  [ -x "$dir/bin/bats" ] || [ -f "$dir/bin/bats" ] \
    || git clone -q --depth 1 --branch "$BATS_VERSION_WIN" https://github.com/bats-core/bats-core "$dir" \
    || { say_err "Clonage de bats impossible."; return 1; }
  mkdir -p "$COCKPIT_STATE_DIR/bin"
  printf '#!/usr/bin/env bash\nexec "%s/bin/bats" "$@"\n' "$dir" > "$COCKPIT_STATE_DIR/bin/bats"
  chmod +x "$COCKPIT_STATE_DIR/bin/bats"
}

os_pkg_install() {
  local t id
  for t in "$@"; do
    if [ "$t" = bats ]; then
      _os_install_bats || return
      continue
    fi
    id="$(_os_winget_id "$t")" || return
    if ! command -v winget >/dev/null 2>&1; then
      say_err "winget est absent : installe « App Installer » depuis le Microsoft Store, puis relance."
      return 1
    fi
    winget install -e --id "$id" --accept-source-agreements --accept-package-agreements \
      || { say_err "winget n'a pas pu installer $id."; return 1; }
  done
  os_add_tool_paths
}

os_pkg_hint() {
  local id
  id="$(_os_winget_id "$1")" || return
  printf 'winget install -e --id %s\n' "$id"
}

# --- Lanceurs pour PowerShell -------------------------------------------------
_OS_LAUNCH_DIR="$COCKPIT_STATE_DIR/bin"

# _os_cmd <fichier> <ligne de commande> : lanceur .cmd en CRLF. cmd lit un .cmd dans la page
# de code OEM : une ligne non ASCII (chemin accentué) est précédée d'un passage en UTF-8
# (chcp 65001), puis la page de code et le code de sortie sont rendus.
_os_cmd() {
  if ! printf '%s' "$2" | LC_ALL=C grep -q '[^ -~]'; then
    printf '@echo off\r\n%s\r\n' "$2" > "$1"
    return
  fi
  printf '%s\r\n' '@echo off' 'setlocal' \
    "for /f \"tokens=2 delims=:.\" %%a in ('chcp') do set \"_cp=%%a\"" \
    'chcp 65001 >nul' "$2" 'set "_rc=%errorlevel%"' 'chcp %_cp% >nul' 'exit /b %_rc%' > "$1"
}

os_install_launchers() {
  local bash root
  bash="$(os_bash_path)"
  root="$(cockpit_root)"
  mkdir -p "$_OS_LAUNCH_DIR"
  _os_cmd "$_OS_LAUNCH_DIR/cockpit.cmd" "\"$bash\" \"$root/bin/cockpit\" %*"
  _os_cmd "$_OS_LAUNCH_DIR/with-secrets.cmd" "\"$bash\" \"$root/skills/secrets/scripts/with-secrets\" %*"
  _os_cmd "$_OS_LAUNCH_DIR/cockpit-bash.cmd" "\"$bash\" -c %*"
  os_powershell path.ps1 add "$(cygpath -w "$_OS_LAUNCH_DIR")" </dev/null \
    || say_warn "Dossier des lanceurs non ajouté au PATH : ajoute $(cygpath -w "$_OS_LAUNCH_DIR") à ton PATH."
}

os_remove_launchers() {
  rm -f "$_OS_LAUNCH_DIR/cockpit.cmd" "$_OS_LAUNCH_DIR/with-secrets.cmd" "$_OS_LAUNCH_DIR/cockpit-bash.cmd"
  os_powershell path.ps1 remove "$(cygpath -w "$_OS_LAUNCH_DIR")" </dev/null >/dev/null 2>&1 || true
}

# --- Coffre local (Gestionnaire d'identifiants) -------------------------------
# Cible « <préfixe>:<service>:<compte> », préfixe cockpit (COCKPIT_CREDMAN_PREFIX pour un essai).
# La valeur passe par l'entrée et la sortie standard de credman.ps1, jamais en argument.
# Hors put, l'entrée standard est fermée (</dev/null) : powershell.exe lirait celle d'une boucle.
_os_cred_target() {
  case "$1$2" in
    ""|*[\"\']*) say_err "Nom d'entrée invalide pour le Gestionnaire d'identifiants."; return 2 ;;
  esac
  printf '%s:%s:%s\n' "${COCKPIT_CREDMAN_PREFIX:-cockpit}" "$1" "$2"
}

_os_need_powershell() {
  command -v powershell.exe >/dev/null 2>&1 && return 0
  say_err "PowerShell introuvable (powershell.exe) : le Gestionnaire d'identifiants est inaccessible."
  return 1
}

os_secret_put() {
  local target value
  target="$(_os_cred_target "$1" "$2")" || return
  value="$(cat)"
  [ -n "$value" ] || { say_err "Valeur vide : rien n'a été enregistré."; return 2; }
  # Limite de Windows pour une entrée (CRED_MAX_CREDENTIAL_BLOB_SIZE), valeur encodée comprise.
  if [ "$(printf '%s' "$value" | wc -c | tr -d ' ')" -gt 2560 ]; then
    say_err "Valeur trop longue pour le Gestionnaire d'identifiants (2560 octets au plus, encodage compris) : range-la plutôt chez Proton Pass, 1Password ou Bitwarden."
    return 2
  fi
  _os_need_powershell || return 1
  # Sorties jetées : une erreur de PowerShell ne doit rien recopier.
  if ! printf '%s' "$value" | os_powershell credman.ps1 put "$target" >/dev/null 2>&1 \
    || [ "$(os_powershell credman.ps1 get "$target" </dev/null 2>/dev/null)" != "$value" ]; then
    say_err "L'entrée $1 ($2) n'a pas pu être enregistrée dans le Gestionnaire d'identifiants."
    return 1
  fi
}

os_secret_get() {
  local target rc=0
  target="$(_os_cred_target "$1" "$2")" || return
  _os_need_powershell || return 1
  os_powershell credman.ps1 get "$target" </dev/null 2>/dev/null || rc=$?
  case "$rc" in
    0) return 0 ;;
    3) return 3 ;;
    *) say_err "Gestionnaire d'identifiants illisible pour $1 ($2)."; return 1 ;;
  esac
}

os_secret_has() {
  local target
  target="$(_os_cred_target "$1" "$2")" || return
  command -v powershell.exe >/dev/null 2>&1 || return 1
  os_powershell credman.ps1 has "$target" </dev/null >/dev/null 2>&1
}

os_secret_del() {
  local target
  target="$(_os_cred_target "$1" "$2")" || return
  os_powershell credman.ps1 del "$target" </dev/null >/dev/null 2>&1 || true
}

os_secret_probe() { _os_need_powershell || return 3; }

os_secret_label() { printf "Gestionnaire d'identifiants Windows\n"; }

# --- Outils GNU (Git Bash) ----------------------------------------------------
os_base64_decode() { base64 -d; }
os_sha256() { sha256sum "$1" | cut -d' ' -f1; }
# Les formats de Cockpit (%Y-%m-%d, %Y-%m-%dT%H:%M:%S, avec %z) sont lus par date -d.
os_epoch() { date -d "$2" +%s 2>/dev/null; }
os_mtime() { date -r "$1" +%s.%N; }

# --- Fenêtre de saisie et navigateur ------------------------------------------
# explorer.exe ouvre l'adresse dans le navigateur par défaut, sans passer par cmd (qui lirait
# les « & » de l'adresse).
os_open_url() { explorer.exe "$1" >/dev/null 2>&1 || true; }

# os_secret_dialog <titre> <lien> : fenêtre à champ masqué (dialog.ps1). Elle répond
# « T<valeur> », « L » (ouvrir la page) ou « C » (annulée). La valeur va dans SECRET_VALUE.
os_secret_dialog() {
  local titre="$1" lien="$2" out="" rc
  if ! command -v powershell.exe >/dev/null 2>&1; then
    say_err "Fenêtre de saisie impossible : crée plutôt l'élément dans l'app du gestionnaire de secrets."
    return 1
  fi
  while :; do
    rc=0
    out="$(os_powershell dialog.ps1 -Titre "$titre" -Lien "$lien" </dev/null 2>/dev/null)" || rc=$?
    case "$rc:$out" in
      0:T*) SECRET_VALUE="${out#T}"; out=""; return 0 ;;
      0:L) os_open_url "$lien" ;;
      0:C) say_err "Saisie annulée : rien n'a été enregistré."; return 1 ;;
      *) say_err "Fenêtre de saisie impossible (pas de session graphique ?) : crée plutôt l'élément dans l'app du gestionnaire de secrets."
         return 1 ;;
    esac
  done
}

# os_backup_mark_last <nom> : ~/.cockpit-backup/dernier, jonction vers cet instantané, pour que
# « bash ~/.cockpit-backup/dernier/restaurer.sh » marche aussi sous Windows.
os_backup_mark_last() {
  local d="$BACKUP_ROOT/dernier"
  if [ -L "$d" ] || [ -e "$d" ]; then os_link_remove "$d"; fi
  os_link "$BACKUP_ROOT/$1" "$d" || say_warn "Raccourci $d non mis à jour."
}

# os_list_apps : noms des raccourcis du menu Démarrer (utilisateur et machine), sur deux niveaux.
os_list_apps() {
  local dirs="${COCKPIT_APPS_DIRS:-}" dir app sub
  if [ -z "$dirs" ]; then
    [ -z "${APPDATA:-}" ] || dirs="$(cygpath -u "$APPDATA")/Microsoft/Windows/Start Menu/Programs"
    [ -z "${PROGRAMDATA:-}" ] || dirs="$dirs:$(cygpath -u "$PROGRAMDATA")/Microsoft/Windows/Start Menu/Programs"
  fi
  local IFS=:
  for dir in $dirs; do
    [ -d "$dir" ] || continue
    for app in "$dir"/*.lnk "$dir"/*/*.lnk; do
      [ -e "$app" ] || continue
      sub="${app##*/}"
      printf '%s\n' "${sub%.lnk}"
    done
  done
}

# os_list_packages : identifiants des paquets winget installés, en tableau JSON.
os_list_packages() {
  local tmp
  command -v winget >/dev/null 2>&1 || { echo '[]'; return 0; }
  tmp="$(mktemp)"
  if winget export -o "$(cygpath -w "$tmp")" --accept-source-agreements >/dev/null 2>&1; then
    jq -c '[(.Sources // [])[] | (.Packages // [])[] | .PackageIdentifier] | unique' "$tmp" 2>/dev/null || echo '[]'
  else
    echo '[]'
  fi
  rm -f "$tmp"
}
