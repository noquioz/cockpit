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

# _git_crlf_files <dépôt> : fichiers suivis extraits en CRLF alors que leurs attributs ne le
# demandent pas (les .ps1, .cmd et .vbs sont voulus en CRLF).
_git_crlf_files() {
  git -C "$1" -c core.quotePath=false ls-files --eol 2>/dev/null \
    | awk -F'\t' '$1 ~ /w\/crlf/ && $1 !~ /eol=crlf/ { print $2 }'
}

# git_eol_refresh <dépôt> [tous] : réécrit depuis l'index les fichiers extraits en CRLF sans
# raison. Seuls ceux que git voit inchangés (la conversion de .gitattributes rend le CRLF
# invisible) sont touchés, sauf avec « tous » (dépôt propre avant que la conversion soit coupée).
# L'index n'est jamais modifié.
git_eol_refresh() {
  local repo="$1" all="${2:-}" f
  git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || return 0
  _git_crlf_files "$repo" | while IFS= read -r f; do
    [ -n "$all" ] || git -C "$repo" diff --quiet -- "$f" 2>/dev/null || continue
    rm -f "$repo/$f" && git -C "$repo" checkout -q -- "$f" \
      || say_warn "Fins de ligne de $repo/$f non corrigées : lance git -C \"$repo\" checkout -- \"$f\"."
  done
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

