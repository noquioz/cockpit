# cockpit pull : récupère les nouveautés du moteur puis du profil, en fast-forward
# uniquement. Un échec sur l'un n'empêche pas l'autre et est journalisé à part.
# Journal pull.log : « <date> <libellé> OK <sha> » ou « <date> <libellé> ERREUR <message> »,
# libellés moteur et profil.
# shellcheck shell=bash

# _pull_log <libellé> <texte>
_pull_log() {
  mkdir -p "$LOG_DIR"
  printf '%s %s %s\n' "$(date +%Y-%m-%dT%H:%M:%S)" "$1" "$2" >> "$LOG_DIR/pull.log"
}

# _pull_fail <libellé> <message>
_pull_fail() {
  _pull_log "$1" "ERREUR $2"
  say_err "$(_sync_title "$1") : $2"
  return 1
}

# _pull_repo <racine> <libellé> : avance le dépôt en fast-forward et journalise le résultat.
# Marque link.pending si HEAD a bougé.
_pull_repo() {
  local root="$1" label="$2" before
  if [ -n "$(git -C "$root" status --porcelain)" ]; then
    _pull_fail "$label" "dépôt modifié localement : publie avec \`$(_sync_cmd "$label")\`"
    return 1
  fi
  if ! git -C "$root" rev-parse '@{u}' >/dev/null 2>&1; then
    _pull_log "$label" "OK $(git -C "$root" rev-parse --short HEAD) (sans dépôt distant)"
    return 0
  fi
  git -C "$root" fetch -q 2>/dev/null \
    || { _pull_fail "$label" "récupération impossible depuis le dépôt distant"; return 1; }
  before="$(git -C "$root" rev-parse HEAD)"
  if ! git -C "$root" merge-base --is-ancestor HEAD '@{u}'; then
    if git -C "$root" merge-base --is-ancestor '@{u}' HEAD; then
      _pull_log "$label" "OK $(git -C "$root" rev-parse --short HEAD) (commits locaux à publier)"
      return 0
    fi
    _pull_fail "$label" "historique divergé avec le dépôt distant : lance \`$(_sync_cmd "$label")\`"
    return 1
  fi
  git -C "$root" merge -q --ff-only '@{u}' >/dev/null 2>&1 \
    || { _pull_fail "$label" "avance impossible (git merge) : vérifie l'état de $root"; return 1; }
  if [ "$(git -C "$root" rev-parse HEAD)" != "$before" ]; then
    mkdir -p "$LOG_DIR"
    : > "$LOG_DIR/link.pending"
  fi
  _pull_log "$label" "OK $(git -C "$root" rev-parse --short HEAD)"
}

# Après un retour arrière, ce fichier empêche le pull de refaire avancer le moteur.
PULL_SUSPENDED="$COCKPIT_STATE_DIR/pull.suspendu"

cmd_pull() {
  # Avant tout le reste : un pull suspendu ne fait rien d'autre que le journaliser.
  case "${1:-}" in
    --reprendre)
      rm -f "$PULL_SUSPENDED"
      say_ok "Mises à jour automatiques reprises." ;;
    "") ;;
    *) say_err "Usage : cockpit pull [--reprendre]"; return 2 ;;
  esac
  if [ -e "$PULL_SUSPENDED" ]; then
    _pull_log moteur SUSPENDU
    _pull_log profil SUSPENDU
    say_warn "Mises à jour suspendues depuis un retour arrière : cockpit pull --reprendre"
    return 0
  fi
  local rc
  # Hors d'un « || » pour que set -e reste actif dans _pull_apply (voir backup_around).
  set +e
  backup_around pull _pull_apply
  rc=$?
  set -e
  if [ -n "$BACKUP_FAILURE" ]; then
    # Pas de mise à jour sans point de retour. Journalisé en erreur pour que doctor le montre.
    _pull_fail moteur "instantané impossible : $BACKUP_FAILURE" || true
    _pull_fail profil "instantané impossible : $BACKUP_FAILURE" || true
    return 1
  fi
  if [ -n "$BACKUP_FINGERPRINT_FAILED" ]; then
    _pull_log instantane "AVERTISSEMENT empreinte impossible, instantané gardé par prudence : $BACKUP_LAST"
  fi
  return "$rc"
}

# _pull_apply : le pull lui-même, dans l'instantané de cmd_pull (gardé seulement si le moteur,
# le profil ou ce que link écrit a changé).
_pull_apply() {
  local profile pending rc failed=0
  pending="$LOG_DIR/link.pending"
  _pull_repo "$(cockpit_root)" moteur || failed=1
  profile="$(profile_dir)"
  if [ ! -f "$profile/cockpit.json" ]; then
    # Sans profil, link ne peut rien faire : link.pending reste pour le prochain passage.
    _pull_fail profil "profil absent ($profile) : lance \`cockpit setup\`" || true
    return 1
  fi
  if own_repo "$profile"; then
    _pull_repo "$profile" profil || failed=1
  else
    _pull_fail profil "le profil n'est pas un dépôt git, rien n'est récupéré ni sauvegardé : lance \`cockpit setup\`" || true
    failed=1
  fi
  # link.pending ne suffit pas : le premier pull après une mise à jour du moteur tourne avec
  # l'ancien code, qui a pu lancer l'ancien link puis effacer link.pending (voir link_due).
  if [ -e "$pending" ] || link_due; then
    # Hors d'un « || » pour que set -e reste actif dans le link. _link_apply et non cmd_link :
    # l'instantané du pull couvre ce link.
    set +e
    (set -e; _link_apply) >/dev/null 2>&1
    rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
      rm -f "$pending"
    else
      _pull_fail profil "link a échoué après la mise à jour, nouvel essai au prochain passage ou lance \`cockpit link\`" || true
      failed=1
    fi
  fi
  return "$failed"
}
