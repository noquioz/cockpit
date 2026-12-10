# cockpit sync "<message>" : publie le profil et récupère les changements de l'autre machine.
# cockpit sync --moteur "<message>" : même chose pour le moteur.
# shellcheck shell=bash

# Vrai si un rebase ou une fusion est en cours.
_git_busy() {
  local dir
  dir="$(git -C "$1" rev-parse --absolute-git-dir)"
  [ -d "$dir/rebase-merge" ] || [ -d "$dir/rebase-apply" ] || [ -f "$dir/MERGE_HEAD" ]
}

# own_repo <dossier> : vrai si le dossier est la racine de son propre dépôt git. Un profil
# sans .git ferait sinon agir git sur le dépôt du moteur qui le contient.
own_repo() {
  local dir top
  [ -d "$1" ] || return 1
  dir="$(cd "$1" && pwd -P)" || return 1
  top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || return 1
  [ "$(cd "$top" && pwd -P)" = "$dir" ]
}

# Libellé affiché : Moteur ou Profil.
_sync_title() {
  case "$1" in
    moteur) echo "Moteur" ;;
    *) echo "Profil" ;;
  esac
}

# Commande qui publie ce dépôt.
_sync_cmd() {
  case "$1" in
    moteur) echo "cockpit sync --moteur" ;;
    *) echo "cockpit sync" ;;
  esac
}

# _sync_repo <racine> <message> <libellé> : commit, rebase sur le distant, scan, push.
# Code 0 publié ou à jour, 1 échec (rien n'est publié), 2 message manquant.
# _sync_personal <titre> <racine> [plage] : refuse (code 1) si une donnée personnelle est
# dans les fichiers suivis ou, avec une plage, dans un commit non publié. Erreur du contrôle = refus.
_sync_personal() {
  local title="$1" root="$2" range="${3:-}" hits rc=0
  hits="$(scan_personal "$root")" || rc=$?
  if [ "$rc" -eq 0 ] && [ -n "$range" ]; then
    hits="$(scan_personal_outgoing "$root" "$range")" || rc=$?
  fi
  case "$rc" in
    0) return 0 ;;
    1) say_err "$title : publication refusée, donnée personnelle dans $(echo "$hits" | tr '\n' ' '). Retire-la du moteur et de l'historique non publié, elle va dans profile/." ;;
    *) say_err "$title : publication refusée, le contrôle de neutralité a échoué (voir ci-dessus)." ;;
  esac
  return 1
}

_sync_repo() {
  local root="$1" msg="$2" label="$3" title hits conflicts published=0 pcheck=0
  title="$(_sync_title "$label")"
  # Neutralité : réservée au moteur. Un fichier de motifs absent ou vide n'avertit qu'ici, une fois.
  if [ "$label" = moteur ]; then
    if neutral_regex "$(profile_dir)/neutralite.txt" >/dev/null; then
      pcheck=1
    else
      say_warn "$title : pas de motif personnel dans profile/neutralite.txt, neutralité du moteur non vérifiée."
    fi
  fi
  if [ -n "$(git -C "$root" diff --name-only --diff-filter=U)" ] || _git_busy "$root"; then
    say_err "$title : un conflit ou une opération Git est en cours dans $root. Termine-la à la main, rien n'a été publié."
    return 1
  fi
  if [ -n "$(git -C "$root" status --porcelain)" ]; then
    if [ -z "$msg" ]; then
      say_err "$title : des changements locaux existent, donne un message, ex. $(_sync_cmd "$label") \"feat(bexio): …\""
      return 2
    fi
    git -C "$root" status --short
    git -C "$root" add -A
    hits="$(scan_secrets "$root" || true; [ "$label" = moteur ] || scan_secret_envs "$root" || true)"
    if [ -n "$hits" ]; then
      git -C "$root" reset -q
      say_err "$title : publication refusée, secret probable en clair dans $(echo "$hits" | tr '\n' ' ')"
      return 1
    fi
    if [ "$pcheck" -eq 1 ] && ! _sync_personal "$title" "$root"; then
      git -C "$root" reset -q
      return 1
    fi
    git -C "$root" commit -qm "$msg"
    published=1
  fi
  if ! git -C "$root" rev-parse '@{u}' >/dev/null 2>&1; then
    say_warn "$title sans dépôt distant : changements gardés sur cette machine, rien n'est sauvegardé ailleurs."
    say_ok "$title : enregistré localement."
    return 0
  fi
  if ! git -C "$root" fetch -q 2>/dev/null; then
    say_err "$title : dépôt distant injoignable (réseau ou accès), changements gardés localement. Relance plus tard."
    return 1
  fi
  if ! git -C "$root" pull -q --rebase 2>/dev/null; then
    if _git_busy "$root"; then
      conflicts="$(git -C "$root" diff --name-only --diff-filter=U | tr '\n' ' ' | sed 's/ $//')"
      git -C "$root" rebase --abort
      say_err "$title : conflit avec les changements de l'autre machine sur : ${conflicts}. Rien n'a été publié, à résoudre à la main."
    else
      say_err "$title : mise à jour depuis le dépôt distant impossible, rien n'a été publié."
    fi
    return 1
  fi
  if [ "$(git -C "$root" rev-list --count '@{u}..HEAD')" -gt 0 ]; then
    if ! hits="$(scan_outgoing "$root" '@{u}..HEAD')"; then
      say_err "$title : publication refusée, un commit non publié contient un secret probable ($(echo "$hits" | tr '\n' ' ')). Retire-le de l'historique avant de publier."
      return 1
    fi
    if [ "$label" = moteur ]; then
      if [ "$pcheck" -eq 1 ] && ! _sync_personal "$title" "$root" '@{u}..HEAD'; then
        return 1
      fi
    fi
    if ! git -C "$root" push -q 2>/dev/null; then
      if [ "$label" = moteur ]; then
        say_err "Moteur : push refusé par le dépôt distant (pas de droits d'écriture). Le commit reste sur cette machine. Pour proposer ce changement, crée un fork du moteur (gh repo fork --remote), pousse dessus puis ouvre une pull request (gh pr create)."
      else
        say_err "Profil : push refusé par le dépôt distant. Le commit reste sur cette machine, vérifie tes droits sur ce dépôt."
      fi
      return 1
    fi
    published=1
  fi
  if [ "$published" -eq 1 ]; then say_ok "$title : publié et à jour."; else say_ok "$title : rien à publier, déjà à jour."; fi
}

cmd_sync() {
  local label=profil root rc=0
  if [ "${1:-}" = "--moteur" ]; then
    label=moteur
    shift
  fi
  if [ "$label" = moteur ]; then
    root="$(cockpit_root)"
    if ! own_repo "$root"; then
      say_err "Le moteur $root n'est pas un dépôt git : réinstalle-le avec git clone."
      return 3
    fi
  else
    root="$(profile_dir)"
    if [ ! -f "$root/cockpit.json" ]; then
      say_err "Profil absent ($root) : lance \`cockpit setup\`."
      return 3
    fi
    if ! own_repo "$root"; then
      say_err "Le profil $root n'est pas un dépôt git : lance \`cockpit setup\` pour le créer ou le cloner."
      return 3
    fi
  fi
  _sync_repo "$root" "${1:-}" "$label" || rc=$?
  if [ "$label" = profil ] && own_repo "$(cockpit_root)" \
    && [ -n "$(git -C "$(cockpit_root)" status --porcelain 2>/dev/null)" ]; then
    say_warn "Le moteur a aussi des changements locaux : ils ne sont publiés qu'avec \`cockpit sync --moteur \"<message>\"\`."
  fi
  [ "$rc" -eq 0 ] || return "$rc"
  # Le link qui suit le pull --rebase change la machine : instantané gardé s'il change quelque chose.
  backup_around sync _sync_link
}

# _sync_link : _link_apply sans ses lignes de réussite (sync a déjà dit l'essentiel).
_sync_link() {
  _link_apply >/dev/null
}
