# cockpit backup : instantanés autonomes de ce que Cockpit modifie hors de ses dépôts.
# Chaque instantané ($BACKUP_ROOT/<AAAAMMJJ-HHMMSS>-<motif>/) contient sa propre copie de
# templates/restaurer.sh, chemins écrits en dur, qui capture puis sait tout remettre.
# Les dossiers sans manifest.json sont les anciennes sauvegardes de link : jamais touchés.
# shellcheck shell=bash

BACKUP_KEEP=20
BACKUP_KEEP_DAYS=30
BACKUP_LAST=""

_backup_template() {
  printf '%s/templates/restaurer.sh\n' "$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
}

# _backup_script <instantané> : le modèle, chemins remplacés par des valeurs citées (printf %q).
_backup_script() {
  local snap="$1" machine line name value
  machine="$(cockpit_machine 2>/dev/null)" || machine=""
  while IFS= read -r line || [ -n "$line" ]; do
    name="${line%%=*}"
    case "$line" in
      SNAP=|H=|ROOT=|PROFILE=|STATE=|PLIST=|BACKUP_ROOT=|MACHINE=|OS=)
        case "$name" in
          SNAP) value="$snap" ;;
          H) value="$HOME" ;;
          ROOT) value="$(cockpit_root)" ;;
          PROFILE) value="$(profile_dir)" ;;
          STATE) value="$COCKPIT_STATE_DIR" ;;
          PLIST) value="$(os_schedule_file)" ;;
          BACKUP_ROOT) value="$BACKUP_ROOT" ;;
          MACHINE) value="$machine" ;;
          OS) value="$(os_name)" ;;
        esac
        printf '%s=%q\n' "$name" "$value" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < "$(_backup_template)"
}

# _backup_motif_ok <motif> : lettres minuscules, chiffres et tirets, sinon message et code 2.
_backup_motif_ok() {
  case "${1:-}" in
    ""|*[!abcdefghijklmnopqrstuvwxyz0123456789-]*)
      say_err "Motif invalide : « ${1:-} » (lettres minuscules, chiffres et tirets)."
      return 2 ;;
  esac
}

# backup_take <motif> [--garder] : prend un instantané, met à jour dernier, fait le ménage.
backup_take() {
  local motif="${1:-}" garder="" stamp name snap i=2
  _backup_motif_ok "$motif" || return
  case "${2:-}" in
    --garder) garder=--garder ;;
    "") ;;
    *) say_err "Option inconnue : $2"; return 2 ;;
  esac
  if [ ! -d "$BACKUP_ROOT" ]; then
    mkdir -p "$BACKUP_ROOT"
    chmod 700 "$BACKUP_ROOT"
  fi
  stamp="$(date +%Y%m%d-%H%M%S)"
  name="$stamp-$motif"
  # mkdir réserve le nom : deux instantanés dans la même seconde ne se mélangent pas.
  until (umask 077; mkdir "$BACKUP_ROOT/$name") 2>/dev/null; do
    [ "$i" -le 99 ] || { say_err "Impossible de créer l'instantané dans $BACKUP_ROOT."; return 1; }
    name="$stamp-$motif-$i"
    i=$((i + 1))
  done
  snap="$BACKUP_ROOT/$name"
  _backup_script "$snap" > "$snap/restaurer.sh"
  chmod 700 "$snap/restaurer.sh"
  if ! bash "$snap/restaurer.sh" --capturer "$motif" $garder; then
    rm -rf "$snap"
    say_err "Instantané impossible : rien n'a été gardé."
    return 1
  fi
  os_backup_mark_last "$name"
  BACKUP_LAST="$snap"
  backup_prune
  say_ok "Instantané pris : $snap"
}

# backup_state_print [restaurer.sh] : empreinte de l'état géré, par le restaurer.sh donné ou
# par une copie temporaire du modèle. Mêmes chemins que la capture, sans rien copier.
backup_state_print() {
  local tmp rc=0
  if [ -n "${1:-}" ]; then
    bash "$1" --empreinte
    return
  fi
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/cockpit-empreinte.XXXXXX")"
  _backup_script "$tmp" > "$tmp/restaurer.sh"
  bash "$tmp/restaurer.sh" --empreinte || rc=$?
  rm -rf "$tmp"
  return "$rc"
}

# _backup_refs <instantané> <ancien nom> [nouveau nom] : renomme (ou retire, sans nouveau
# nom) les références refs/cockpit/<ancien nom> et <ancien nom>-tete du profil et du moteur.
_backup_refs() {
  local snap="$1" old="$2" new="${3:-}" repo suffix sha
  while IFS= read -r repo; do
    [ -n "$repo" ] && own_repo "$repo" || continue
    for suffix in "" -tete; do
      sha="$(git -C "$repo" rev-parse -q --verify "refs/cockpit/$old$suffix" 2>/dev/null)" || continue
      if [ -n "$new" ]; then
        git -C "$repo" update-ref "refs/cockpit/$new$suffix" "$sha" >/dev/null 2>&1 || continue
      fi
      git -C "$repo" update-ref -d "refs/cockpit/$old$suffix" >/dev/null 2>&1 || true
    done
  done < <(_backup_repos "$snap")
}

# _backup_repos <instantané> : dépôts où la capture a pu créer des références, d'après le
# manifeste, ou le moteur et le profil actuels si la capture n'a pas fini.
_backup_repos() {
  if [ -f "$1/manifest.json" ]; then
    jq -r '.profil.chemin // empty, .moteur.chemin // empty' "$1/manifest.json" 2>/dev/null || true
  else
    profile_dir
    cockpit_root
  fi
}

# _backup_promote <dossier temporaire> <horodatage> <motif> : en fait un instantané normal,
# <horodatage>-<motif>, comme backup_take. restaurer.sh est réécrit avec le chemin final
# (même réécriture que l'instantané avant-restauration), les références suivent.
_backup_promote() {
  local stage="$1" stamp="$2" motif="$3" name snap line i=2 old
  name="$stamp-$motif"
  until (umask 077; mkdir "$BACKUP_ROOT/$name") 2>/dev/null; do
    [ "$i" -le 99 ] || { say_err "Impossible de nommer l'instantané, il reste dans $stage."; return 1; }
    name="$stamp-$motif-$i"
    i=$((i + 1))
  done
  snap="$BACKUP_ROOT/$name"
  # Le nom est réservé par mkdir, le dossier temporaire prend sa place.
  rmdir "$snap"
  mv "$stage" "$snap" || { say_err "Impossible de nommer l'instantané, il reste dans $stage."; return 1; }
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      SNAP=*) printf 'SNAP=%q\n' "$snap" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < "$snap/restaurer.sh" > "$snap/restaurer.sh.tmp"
  chmod 700 "$snap/restaurer.sh.tmp"
  mv "$snap/restaurer.sh.tmp" "$snap/restaurer.sh"
  old="${stage##*/}"
  _backup_refs "$snap" "${old#.}" "$name"
  os_backup_mark_last "$name"
  BACKUP_LAST="$snap"
  backup_prune
  say_ok "Instantané d'avant $motif : $snap"
}

# _backup_discard <dossier temporaire> : retire l'instantané temporaire et ses références.
_backup_discard() {
  local old="${1##*/}"
  _backup_refs "$1" "${old#.}"
  rm -rf "$1"
}

# _backup_orphans : dossiers .en-cours-<pid> laissés par un processus arrêté net (kill -9,
# panne). Capture complète : gardée sous son motif, avec un avertissement. Sinon retirée,
# références comprises. Ceux d'un processus vivant ne sont pas touchés.
_backup_orphans() {
  local dir base pid motif stamp
  for dir in "$BACKUP_ROOT"/.en-cours-*; do
    [ -d "$dir" ] && [ ! -L "$dir" ] || continue
    base="${dir##*/.en-cours-}"
    pid="${base%%-*}"
    case "$pid" in ""|*[!0-9]*) continue ;; esac
    ! kill -0 "$pid" 2>/dev/null || continue
    if [ -f "$dir/manifest.json" ] && [ -f "$dir/restaurer.sh" ]; then
      motif="$(jq -r '.motif // empty' "$dir/manifest.json" 2>/dev/null)" || motif=""
      _backup_motif_ok "$motif" 2>/dev/null || motif=interrompu
      stamp="$(jq -r '.date // "" | .[0:19] | gsub("[-:]"; "") | sub("T"; "-")' "$dir/manifest.json" 2>/dev/null)" || stamp=""
      case "$stamp" in
        [0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9]) ;;
        *) stamp="$(date +%Y%m%d-%H%M%S)" ;;
      esac
      say_warn "Instantané d'avant $motif interrompu (processus $pid arrêté) : il est gardé."
      _backup_promote "$dir" "$stamp" "$motif" || true
    else
      _backup_discard "$dir"
    fi
  done
}

# État de l'instantané temporaire de backup_around, pour le piège d'interruption.
_BACKUP_STAGE=""
_BACKUP_STAMP_AROUND=""
_BACKUP_MOTIF=""
_BACKUP_AVANT=""
# Lus par l'appelant après backup_around : cause courte si l'instantané n'a pas pu être pris
# (la commande n'a alors pas été lancée), 1 si l'empreinte a manqué (instantané gardé).
BACKUP_FAILURE=""
BACKUP_FINGERPRINT_FAILED=""

# _backup_cause <fichier d'erreurs> : dernière ligne d'erreur, sans pictogramme ni redite.
_backup_cause() {
  local line
  line="$(grep -v '^[[:space:]]*$' "$1" 2>/dev/null | tail -n 1)" || line=""
  line="${line#"❌ "}"
  line="${line#"⚠️  "}"
  line="${line% : instantané impossible.}"
  line="${line%.}"
  [ -n "$line" ] || line="capture en échec"
  printf '%s\n' "$line"
}

# _backup_settle : garde l'instantané temporaire si l'état a changé, le retire sinon.
# Sans effet s'il n'y en a pas (appelé une seule fois, par la fin normale ou le piège).
_backup_settle() {
  local stage="$_BACKUP_STAGE" apres=""
  [ -n "$stage" ] || return 0
  _BACKUP_STAGE=""
  [ -d "$stage" ] || return 0
  if [ -f "$stage/manifest.json" ]; then
    apres="$(backup_state_print "$stage/restaurer.sh" 2>/dev/null)" || apres=""
    # Empreinte illisible avant ou après : gardé, par prudence, et dit.
    if [ -z "$_BACKUP_AVANT" ] || [ -z "$apres" ]; then
      BACKUP_FINGERPRINT_FAILED=1
      say_warn "Empreinte de l'état impossible : l'instantané d'avant $_BACKUP_MOTIF est gardé par prudence."
    fi
    if [ -z "$_BACKUP_AVANT" ] || [ -z "$apres" ] || [ "$apres" != "$_BACKUP_AVANT" ]; then
      _backup_promote "$stage" "$_BACKUP_STAMP_AROUND" "$_BACKUP_MOTIF" || true
      return 0
    fi
  fi
  _backup_discard "$stage"
}

# backup_around <motif> [--garder] <commande…> : prend un instantané dans
# $BACKUP_ROOT/.en-cours-<pid> (ignoré par la rétention, restore et dernier), lance la
# commande, puis garde l'instantané seulement si l'empreinte de l'état géré a changé
# (commits du moteur et du profil compris). Renvoie le code de la commande. Si l'instantané
# ne peut pas être pris, la commande n'est pas lancée.
backup_around() {
  local motif="${1:-}" garder="" stage stamp rc errexit="" i=2 errors
  BACKUP_FAILURE=""
  BACKUP_FINGERPRINT_FAILED=""
  _backup_motif_ok "$motif" || return
  shift
  if [ "${1:-}" = --garder ]; then garder=--garder; shift; fi
  [ $# -gt 0 ] || { say_err "Usage : backup_around <motif> [--garder] <commande…>"; return 2; }
  if [ ! -d "$BACKUP_ROOT" ]; then
    if ! mkdir -p "$BACKUP_ROOT" 2>/dev/null; then
      BACKUP_FAILURE="dossier $BACKUP_ROOT impossible à créer"
      say_err "Instantané d'avant $motif impossible ($BACKUP_FAILURE) : rien n'a été modifié."
      return 1
    fi
    chmod 700 "$BACKUP_ROOT"
  fi
  _backup_orphans
  stamp="$(date +%Y%m%d-%H%M%S)"
  stage="$BACKUP_ROOT/.en-cours-$$"
  # Un dossier d'un processus mort au même numéro n'est jamais écrasé.
  until (umask 077; mkdir "$stage") 2>/dev/null; do
    if [ "$i" -gt 99 ]; then
      BACKUP_FAILURE="dossier temporaire impossible à créer dans $BACKUP_ROOT"
      say_err "Instantané d'avant $motif impossible ($BACKUP_FAILURE) : rien n'a été modifié."
      return 1
    fi
    stage="$BACKUP_ROOT/.en-cours-$$-$i"
    i=$((i + 1))
  done
  # Piège posé dès la création du dossier : une interruption ne laisse rien en cours (capture
  # incomplète retirée, instantané gardé si la commande a déjà changé quelque chose).
  _BACKUP_STAGE="$stage"
  _BACKUP_STAMP_AROUND="$stamp"
  _BACKUP_MOTIF="$motif"
  _BACKUP_AVANT=""
  trap '_backup_settle || true; exit 130' INT
  trap '_backup_settle || true; exit 143' TERM
  trap '_backup_settle || true; exit 129' HUP
  trap '_backup_settle || true' EXIT
  _backup_script "$stage" > "$stage/restaurer.sh"
  chmod 700 "$stage/restaurer.sh"
  # Erreurs de la capture gardées pour en donner la cause à l'appelant (journal du pull).
  errors="$(mktemp "${TMPDIR:-/tmp}/cockpit-capture.XXXXXX")"
  if ! bash "$stage/restaurer.sh" --capturer "$motif" $garder 2>"$errors"; then
    cat "$errors" >&2
    BACKUP_FAILURE="$(_backup_cause "$errors")"
    rm -f "$errors"
    trap - INT TERM HUP EXIT
    _BACKUP_STAGE=""
    rm -rf "$stage"
    say_err "Instantané d'avant $motif impossible : rien n'a été modifié."
    return 1
  fi
  cat "$errors" >&2
  rm -f "$errors"
  _BACKUP_AVANT="$(backup_state_print "$stage/restaurer.sh" 2>/dev/null)" || _BACKUP_AVANT=""
  # Sous-shell hors d'un « || » : set -e reste actif dans la commande.
  case "$-" in *e*) errexit=1 ;; esac
  set +e
  (set -e; "$@")
  rc=$?
  [ -z "$errexit" ] || set -e
  trap - INT TERM HUP EXIT
  _backup_settle || true
  return "$rc"
}

# _backup_epoch <date du manifeste> : secondes depuis 1970, rien si illisible.
_backup_epoch() {
  os_epoch %Y-%m-%dT%H:%M:%S%z "$1" || true
}

# _backup_names : noms des instantanés (dossiers avec manifest.json), du plus récent au plus
# ancien. Dans la même seconde, le manifeste écrit en dernier passe devant.
_backup_names() {
  local dir name
  [ -d "$BACKUP_ROOT" ] || return 0
  for dir in "$BACKUP_ROOT"/*; do
    name="${dir##*/}"
    [ -d "$dir" ] && [ ! -L "$dir" ] && [ -f "$dir/manifest.json" ] || continue
    printf '%s\t%s\t%s\n' "${name:0:15}" "$(os_mtime "$dir/manifest.json")" "$name"
  done | sort -t "$(printf '\t')" -k1,1r -k2,2gr | cut -f3
}

# backup_prune : garde les BACKUP_KEEP plus récents, ceux de moins de BACKUP_KEEP_DAYS jours
# et ceux marqués garder. Ne regarde que les dossiers qui ont un manifest.json.
backup_prune() {
  local name dir n=0 now epoch repo
  now="$(date +%s)"
  while IFS= read -r name; do
    dir="$BACKUP_ROOT/$name"
    n=$((n + 1))
    [ "$n" -gt "$BACKUP_KEEP" ] || continue
    # Manifeste illisible : gardé, par prudence.
    jq -e '.garder == false' "$dir/manifest.json" >/dev/null 2>&1 || continue
    epoch="$(_backup_epoch "$(jq -r '.date // empty' "$dir/manifest.json")")"
    [ -n "$epoch" ] || continue
    [ $((now - epoch)) -ge $((BACKUP_KEEP_DAYS * 86400)) ] || continue
    # Références de l'instantané (stash et têtes) dans le profil et le moteur.
    while IFS= read -r repo; do
      [ -n "$repo" ] && own_repo "$repo" || continue
      git -C "$repo" update-ref -d "refs/cockpit/$name" >/dev/null 2>&1 || true
      git -C "$repo" update-ref -d "refs/cockpit/$name-tete" >/dev/null 2>&1 || true
    done < <(jq -r '.profil.chemin // empty, .moteur.chemin // empty' "$dir/manifest.json")
    rm -rf "$dir"
  done < <(_backup_names)
}

cmd_backup() {
  local motif=manuel garder=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --motif) [ $# -ge 2 ] || { say_err "Usage : cockpit backup [--motif <motif>] [--garder]"; return 2; }
               motif="$2"; shift ;;
      --garder) garder=--garder ;;
      *) say_err "Usage : cockpit backup [--motif <motif>] [--garder]"; return 2 ;;
    esac
    shift
  done
  backup_take "$motif" $garder
}

# _restore_list : un instantané par ligne, du plus récent au plus ancien.
_restore_list() {
  local name n=0
  while IFS= read -r name; do
    n=$((n + 1))
    jq -r --arg n "$name" '"\($n)  \(.date // "?")  \(.motif // "?")\(if .garder then "  gardé" else "" end)  moteur \(.moteur.commit // "inconnu" | .[0:7])"' \
      "$BACKUP_ROOT/$name/manifest.json" 2>/dev/null || printf '%s  manifeste illisible\n' "$name"
  done < <(_backup_names)
  [ "$n" -gt 0 ] || echo "Aucun instantané dans $BACKUP_ROOT."
}

# cockpit restore [--liste | <instantané>] [--oui] : lance le restaurer.sh de l'instantané,
# qui ne dépend pas du moteur.
cmd_restore() {
  local oui="" name="" liste="" snap
  while [ $# -gt 0 ]; do
    case "$1" in
      --oui) oui=--oui ;;
      --liste) liste=1 ;;
      -*) say_err "Usage : cockpit restore [--liste | <instantané>] [--oui]"; return 2 ;;
      *) [ -z "$name" ] || { say_err "Usage : cockpit restore [--liste | <instantané>] [--oui]"; return 2; }
         name="$1" ;;
    esac
    shift
  done
  if [ -n "$liste" ]; then
    _restore_list
    return 0
  fi
  if [ -z "$name" ]; then
    if [ ! -L "$BACKUP_ROOT/dernier" ] && [ ! -d "$BACKUP_ROOT/dernier" ]; then
      say_err "Aucun instantané à restaurer : lance \`cockpit backup\` pour en prendre un."
      return 2
    fi
    snap="$BACKUP_ROOT/dernier"
  else
    case "$name" in
      */*|.*) say_err "Instantané inconnu : $name (voir \`cockpit restore --liste\`)."; return 2 ;;
    esac
    snap="$BACKUP_ROOT/$name"
  fi
  if [ ! -f "$snap/manifest.json" ] || [ ! -f "$snap/restaurer.sh" ]; then
    say_err "Instantané inconnu : ${name:-dernier} (voir \`cockpit restore --liste\`)."
    return 2
  fi
  # exec : le moteur peut être remis à un autre commit, voire déplacé, pendant la restauration.
  exec bash "$snap/restaurer.sh" $oui
}
