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
}

# os_git_tune <dépôt> : pas de conversion CRLF (bash refuse les « \r ») ni de bit exécutable lu
# sur le disque. Un dépôt propre déjà converti en CRLF est réécrit en LF. Un dépôt avec des
# changements n'est jamais touché.
os_git_tune() {
  local repo="$1" clean=""
  git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || return 0
  # Propreté lue avant de couper la conversion : ensuite, chaque fichier CRLF paraîtrait modifié.
  [ -n "$(git -C "$repo" status --porcelain 2>/dev/null)" ] || clean=1
  git -C "$repo" config core.autocrlf false
  git -C "$repo" config core.fileMode false
  [ -n "$clean" ] || return 0
  # Fichiers suivis convertis en CRLF : supprimés puis extraits de nouveau, sans conversion.
  git -C "$repo" ls-files --eol 2>/dev/null | awk -F'\t' '$1 ~ /w\/crlf/ { print $2 }' \
    | while IFS= read -r f; do
        rm -f "$repo/$f" && git -C "$repo" checkout -q -- "$f" \
          || say_warn "Fins de ligne de $repo/$f non corrigées : lance git -C \"$repo\" checkout -- \"$f\"."
      done
}
