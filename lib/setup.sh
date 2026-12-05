# cockpit setup / renew : installation de Cockpit et identité machine du fournisseur de secrets.
# Les questions sont posées sur la sortie d'erreur et lues sur l'entrée standard.
# shellcheck shell=bash

SETUP_REPO_NAME="cockpit-profil"

_install_tools() {
  local missing="" tool
  for tool in jq:jq rg:ripgrep fd:fd bats:bats-core; do
    command -v "${tool%%:*}" >/dev/null 2>&1 || missing="$missing ${tool#*:}"
  done
  # shellcheck disable=SC2086
  [ -z "$missing" ] || brew install $missing
}

# _setup_ask <question> : affiche la question, puis la réponse lue (vide si rien n'est lu).
_setup_ask() {
  local answer=""
  printf '%s' "$1" >&2
  IFS= read -r answer || answer=""
  printf '%s\n' "$answer"
}

# _setup_yes <réponse> : oui seulement si la réponse le dit explicitement.
_setup_yes() {
  case "$1" in
    o|O|oui|Oui|OUI|y|Y|yes|Yes) return 0 ;;
  esac
  return 1
}

_setup_engine() { (cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd); }

# --- Profil -------------------------------------------------------------------

# _setup_undo_profile <dossier> <créé> : retire ce que cette exécution a mis dans le dossier
# du profil, pour qu'une relance reparte proprement. Le dossier lui-même n'est retiré que si
# cette exécution l'a créé (sinon il était vide et le reste).
_setup_undo_profile() {
  rm -rf "$1"
  [ -n "$2" ] || mkdir -p "$1"
}

_setup_clone_profile() {
  local dir="$1" url created=""
  url="$(_setup_ask "URL du dépôt du profil : ")"
  case "$url" in
    "") say_err "URL vide : aucun profil n'a été cloné."; return 2 ;;
    -*) say_err "URL refusée (elle commence par un tiret) : aucun profil n'a été cloné."; return 2 ;;
  esac
  [ -e "$dir" ] || created=1
  git clone -q -- "$url" "$dir" || { say_err "Clonage du profil impossible : vérifie l'URL et tes accès."; return 1; }
  if [ ! -f "$dir/cockpit.json" ]; then
    _setup_undo_profile "$dir" "$created"
    say_err "Le dépôt cloné n'a pas de cockpit.json : ce n'est pas un profil Cockpit. Il a été retiré de $dir."
    return 3
  fi
  say_ok "Profil cloné dans $dir."
}

_setup_offer_remote() {
  local dir="$1" name
  if ! _setup_yes "$(_setup_ask "Créer un dépôt GitHub privé pour sauvegarder le profil (gh repo create, action externe) ? [o/N] ")"; then
    say_warn "Profil sans dépôt distant : \`cockpit doctor\` restera rouge tant qu'il n'est pas sauvegardé (git -C \"$dir\" remote add origin <url>, puis \`cockpit sync\`)."
    return 0
  fi
  name="$(_setup_ask "Nom du dépôt [$SETUP_REPO_NAME] : ")"
  [ -n "$name" ] || name="$SETUP_REPO_NAME"
  case "$name" in
    -*|*[!A-Za-z0-9._-]*) say_err "Nom de dépôt invalide : $name. Aucun dépôt créé."; return 0 ;;
  esac
  if ! command -v gh >/dev/null 2>&1; then
    say_warn "gh absent : installe-le (brew install gh, puis gh auth login) et crée le dépôt toi-même."
    return 0
  fi
  if gh repo create "$name" --private --source "$dir" --push; then
    say_ok "Dépôt privé $name créé et profil poussé."
  else
    say_warn "Création du dépôt $name impossible (gh auth login ?). Le profil reste local."
  fi
}

# _setup_create_profile_steps <dossier> <propriétaire> : chaque étape contrôlée (la fonction
# est appelée dans un « || », où set -e ne joue pas).
_setup_create_profile_steps() {
  local dir="$1" owner="$2"
  mkdir -p "$dir" || { say_err "Création du dossier $dir impossible."; return 1; }
  cp -R "$(_setup_engine)/templates/profile/." "$dir/" || { say_err "Copie du modèle de profil impossible."; return 1; }
  profile_update '.owner.name = $n' --arg n "$owner" || return 1
  git -C "$dir" init -q -b main || { say_err "git init du profil impossible."; return 1; }
  git -C "$dir" add -A || { say_err "git add du profil impossible."; return 1; }
  git -C "$dir" commit -qm "chore: profil initial" || { say_err "Premier commit du profil impossible."; return 1; }
}

_setup_create_profile() {
  local dir="$1" owner created=""
  owner="$(_setup_ask "Ton nom (propriétaire du profil) : ")"
  [ -n "$owner" ] || { say_err "Nom vide : aucun profil n'a été créé."; return 2; }
  if [ -z "$(git config --get user.name 2>/dev/null)" ] || [ -z "$(git config --get user.email 2>/dev/null)" ]; then
    say_err "Identité git absente : lance git config --global user.name \"<nom>\" et git config --global user.email \"<adresse>\", puis relance \`cockpit setup\`."
    return 1
  fi
  [ -e "$dir" ] || created=1
  if ! _setup_create_profile_steps "$dir" "$owner"; then
    _setup_undo_profile "$dir" "$created"
    say_err "Aucun profil n'a été créé : corrige la cause ci-dessus, puis relance \`cockpit setup\`."
    return 1
  fi
  say_ok "Profil créé dans $dir."
  _setup_offer_remote "$dir"
}

# _setup_profile : profil présent, cloné ou créé. Code 3 si un dossier profile/ sans
# cockpit.json est déjà là (rien n'y est écrit).
_setup_profile() {
  local dir choice
  dir="$(profile_dir)"
  [ -f "$dir/cockpit.json" ] && return 0
  if [ -e "$dir" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ]; then
    say_err "$dir existe mais n'a pas de cockpit.json : range-le ailleurs, puis relance \`cockpit setup\`."
    return 3
  fi
  printf '%s\n' "Aucun profil Cockpit sur ce Mac." "  1) Cloner un profil existant (URL d'un dépôt git)" "  2) Créer un profil" >&2
  choice="$(_setup_ask "Choix [1/2] : ")"
  case "$choice" in
    1) _setup_clone_profile "$dir" ;;
    2) _setup_create_profile "$dir" ;;
    *) say_err "Choix invalide : aucun profil n'a été créé. Relance \`cockpit setup\`."; return 2 ;;
  esac
}

# --- Fournisseur --------------------------------------------------------------

# _setup_recommend_provider : fournisseur conseillé d'après les apps (COCKPIT_APPS_DIRS)
# et les CLI présents.
_setup_recommend_provider() {
  local apps
  apps="$(_disc_apps)"
  if printf '%s\n' "$apps" | grep -qE '^1Password( [0-9]+)?$' && command -v op >/dev/null 2>&1; then
    echo onepassword
  elif printf '%s\n' "$apps" | grep -qx 'Proton Pass'; then
    echo proton
  elif printf '%s\n' "$apps" | grep -qx 'Bitwarden'; then
    echo bitwarden
  else
    echo keychain
  fi
}

_setup_provider() {
  local current reco choice n type label default=1
  local types="onepassword proton bitwarden keychain"
  current="$(jq -r '.provider.type // "" | strings' "$(profile_dir)/cockpit.json" 2>/dev/null)" || current=""
  [ -z "$current" ] || return 0
  reco="$(_setup_recommend_provider)"
  printf '%s\n' "Fournisseur de secrets :" >&2
  n=0
  for type in $types; do
    n=$((n + 1))
    case "$type" in
      onepassword) label="1Password" ;;
      proton) label="Proton Pass" ;;
      bitwarden) label="Bitwarden Secrets Manager" ;;
      keychain) label="Trousseau macOS" ;;
    esac
    if [ "$type" = "$reco" ]; then
      label="$label (recommandé)"
      default="$n"
    fi
    [ "$type" != keychain ] || label="$label, un seul Mac et sans journal d'audit"
    printf '  %s) %s\n' "$n" "$label" >&2
  done
  choice="$(_setup_ask "Choix [$default] : ")"
  [ -n "$choice" ] || choice="$default"
  case "$choice" in
    1|2|3|4) ;;
    *) say_err "Choix invalide : aucun fournisseur n'a été enregistré. Relance \`cockpit setup\`."; return 2 ;;
  esac
  # shellcheck disable=SC2086
  set -- $types
  shift $((choice - 1))
  profile_update '.provider.type = $t' --arg t "$1" || return 1
  say_ok "Fournisseur $1 enregistré dans profile/cockpit.json."
  profile_commit_json "chore(profil): fournisseur $1" "Choix du fournisseur"
}

# --- Commandes ----------------------------------------------------------------

cmd_setup() {
  if [ "${CODEX_SANDBOX:-}" = seatbelt ]; then
    say_err "Commande lancée dans le bac à sable de Codex : relance-la avec un accès complet (demande d'élévation)."
    return 6
  fi
  local rc
  # Outils d'abord : la lecture du profil et l'instantané exigent jq.
  _install_tools
  # Hors d'un « || » pour que set -e reste actif dans _setup_apply (voir backup_around).
  set +e
  backup_around setup --garder _setup_apply
  rc=$?
  set -e
  # Dernière ligne, après le message de l'instantané, seulement si l'installation est allée
  # jusqu'au doctor.
  case "$rc" in
    0|"$SETUP_DOCTOR_RED")
      printf '\n%s\n' "Ouvre ton agent et tape /cockpit onboard : Cockpit y détecte tes outils et te recommande des intégrations." ;;
  esac
  [ "$rc" -ne "$SETUP_DOCTOR_RED" ] || rc=1
  return "$rc"
}

# Code interne de _setup_apply : installation complète, doctor rouge. cmd_setup le rend en 1.
SETUP_DOCTOR_RED=90

# _setup_apply : l'installation, dans l'instantané gardé de cmd_setup.
_setup_apply() {
  local rc=0
  _setup_profile || return
  _setup_provider || return
  provider_load || return
  provider_install || return
  provider_setup || return
  _link_apply
  if [ -n "${COCKPIT_SKIP_LAUNCHD:-}" ]; then
    say_warn "Synchronisation horaire non installée (COCKPIT_SKIP_LAUNCHD)."
  else
    install_launchd
  fi
  cmd_doctor || rc="$SETUP_DOCTOR_RED"
  return "$rc"
}

cmd_renew() {
  provider_load || return
  provider_renew
}
