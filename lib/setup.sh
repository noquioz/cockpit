# cockpit setup / renew / connexion : installation de Cockpit et identité machine du fournisseur
# de secrets. En mode Terminal, les questions sont posées sur la sortie d'erreur et lues sur
# l'entrée standard. En mode sans clavier (une option de réponse ou --sans-questions), les
# réponses viennent des options et rien n'est lu : une réponse absente donne le code 2.
# setup --questions donne la question suivante en JSON (lib/setup-questions.sh).
# shellcheck shell=bash

SETUP_REPO_NAME="cockpit-profil"

# Réponses possibles, une option chacune (--nom-depot → SETUP_A_NOM_DEPOT).
SETUP_ANSWERS="profil url-profil nom git-nom git-email fournisseur depot-github nom-depot op-ecriture bws-jeton-fichier bws-projet"
# Mode sans clavier : posé seulement par _setup_parse (jamais repris de l'environnement).
SETUP_AGENT=""
SETUP_QUESTIONS=""

# _setup_var <option> : nom de la variable de la réponse.
_setup_var() { printf 'SETUP_A_%s\n' "$(printf '%s' "$1" | tr 'a-z-' 'A-Z_')"; }

# _setup_has <option> : la réponse a-t-elle été donnée ?
_setup_has() {
  local v
  v="$(_setup_var "$1")"
  [ -n "${!v+x}" ]
}

# setup_answer <option> : affiche la réponse donnée, sinon code 2 et l'option attendue.
setup_answer() {
  local v
  v="$(_setup_var "$1")"
  if [ -z "${!v+x}" ]; then
    say_err "Réponse manquante : --$1."
    return 2
  fi
  printf '%s\n' "${!v}"
}

# _setup_provider_type <réponse> : 1password → onepassword, trousseau → keychain.
_setup_provider_type() {
  case "$1" in
    1password) echo onepassword ;;
    trousseau) echo keychain ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# _setup_provider_value <type> : l'inverse, pour les réponses.
_setup_provider_value() {
  case "$1" in
    onepassword) echo 1password ;;
    keychain) echo trousseau ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# _setup_check_value <option> <valeur> <valeurs admises…> : code 2 si la valeur n'en est pas une.
_setup_check_value() {
  local opt="$1" value="$2" ok
  shift 2
  for ok in "$@"; do
    [ "$value" != "$ok" ] || return 0
  done
  say_err "Valeur invalide pour --$opt : $value (attendu : $*)."
  return 2
}

# _setup_parse [options…] : --questions, --sans-questions et options de réponse. Code 2 pour
# une option inconnue, une valeur manquante ou invalide.
_setup_parse() {
  local opt v
  SETUP_AGENT=""
  SETUP_QUESTIONS=""
  for opt in $SETUP_ANSWERS; do unset "$(_setup_var "$opt")"; done
  while [ $# -gt 0 ]; do
    case "$1" in
      --questions) SETUP_QUESTIONS=1; shift; continue ;;
      --sans-questions) SETUP_AGENT=1; shift; continue ;;
      --?*) opt="${1#--}" ;;
      *) say_err "Argument inconnu : $1 (voir \`cockpit help\`)."; return 2 ;;
    esac
    case " $SETUP_ANSWERS " in
      *" $opt "*) ;;
      *) say_err "Option inconnue : $1 (voir \`cockpit help\`)."; return 2 ;;
    esac
    [ $# -ge 2 ] || { say_err "Valeur manquante après $1."; return 2; }
    v="$(_setup_var "$opt")"
    printf -v "$v" '%s' "$2"
    SETUP_AGENT=1
    shift 2
  done
  ! _setup_has profil || _setup_check_value profil "$SETUP_A_PROFIL" nouveau cloner || return
  ! _setup_has fournisseur || _setup_check_value fournisseur "$SETUP_A_FOURNISSEUR" 1password proton bitwarden trousseau || return
  ! _setup_has depot-github || _setup_check_value depot-github "$SETUP_A_DEPOT_GITHUB" oui non || return
  ! _setup_has op-ecriture || _setup_check_value op-ecriture "$SETUP_A_OP_ECRITURE" oui non || return
  if _setup_has nom-depot; then
    case "$SETUP_A_NOM_DEPOT" in
      ""|-*|*[!A-Za-z0-9._-]*) say_err "Nom de dépôt invalide pour --nom-depot : $SETUP_A_NOM_DEPOT."; return 2 ;;
    esac
  fi
  return 0
}

_install_tools() {
  local missing="" tool
  for tool in jq:jq rg:ripgrep fd:fd bats:bats-core; do
    command -v "${tool%%:*}" >/dev/null 2>&1 || missing="$missing ${tool#*:}"
  done
  # shellcheck disable=SC2086
  [ -z "$missing" ] || brew install $missing
}

# _setup_ask [option] <question> : affiche la question, puis la réponse lue (vide si rien n'est
# lu). Sans clavier : la réponse donnée par l'option, code 2 si elle manque. Sans option (par
# exemple uninstall), toujours au clavier.
_setup_ask() {
  local answer=""
  if [ $# -ge 2 ] && [ -n "$SETUP_AGENT" ]; then
    setup_answer "$1"
    return
  fi
  [ $# -lt 2 ] || shift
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
  url="$(_setup_ask url-profil "URL du dépôt du profil : ")" || return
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
  local dir="$1" name answer
  answer="$(_setup_ask depot-github "Créer un dépôt GitHub privé pour sauvegarder le profil (gh repo create, action externe) ? [o/N] ")" || return
  if ! _setup_yes "$answer"; then
    say_warn "Profil sans dépôt distant : \`cockpit doctor\` restera rouge tant qu'il n'est pas sauvegardé (git -C \"$dir\" remote add origin <url>, puis \`cockpit sync\`)."
    return 0
  fi
  name="$(_setup_ask nom-depot "Nom du dépôt [$SETUP_REPO_NAME] : ")" || return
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

# _setup_git_identity : sans clavier, écrit l'identité git absente d'après --git-nom et
# --git-email (git config --global). Code 2 si la réponse manque ou est invalide.
_setup_git_identity() {
  local key opt value
  for key in name:git-nom email:git-email; do
    opt="${key#*:}"
    key="user.${key%%:*}"
    [ -z "$(git config --get "$key" 2>/dev/null)" ] || continue
    value="$(setup_answer "$opt")" || return
    case "$value" in
      ""|-*) say_err "Valeur invalide pour --$opt : aucun profil n'a été créé."; return 2 ;;
    esac
    git config --global "$key" "$value" || { say_err "git config --global $key impossible : aucun profil n'a été créé."; return 1; }
    say_ok "Identité git : $key enregistré."
  done
}

_setup_create_profile() {
  local dir="$1" owner created=""
  owner="$(_setup_ask nom "Ton nom (propriétaire du profil) : ")" || return
  [ -n "$owner" ] || { say_err "Nom vide : aucun profil n'a été créé."; return 2; }
  [ -z "$SETUP_AGENT" ] || _setup_git_identity || return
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
  [ -n "$SETUP_AGENT" ] \
    || printf '%s\n' "Aucun profil Cockpit sur ce Mac." "  1) Cloner un profil existant (URL d'un dépôt git)" "  2) Créer un profil" >&2
  choice="$(_setup_ask profil "Choix [1/2] : ")" || return
  case "$choice" in
    1|cloner) _setup_clone_profile "$dir" ;;
    2|nouveau) _setup_create_profile "$dir" ;;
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
  if [ -n "$SETUP_AGENT" ]; then
    choice="$(setup_answer fournisseur)" || return
    _setup_save_provider "$(_setup_provider_type "$choice")"
    return
  fi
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
  choice="$(_setup_ask fournisseur "Choix [$default] : ")"
  [ -n "$choice" ] || choice="$default"
  case "$choice" in
    1|2|3|4) ;;
    *) say_err "Choix invalide : aucun fournisseur n'a été enregistré. Relance \`cockpit setup\`."; return 2 ;;
  esac
  # shellcheck disable=SC2086
  set -- $types
  shift $((choice - 1))
  _setup_save_provider "$1"
}

# _setup_save_provider <type> : écrit provider.type et le commite.
_setup_save_provider() {
  profile_update '.provider.type = $t' --arg t "$1" || return 1
  say_ok "Fournisseur $1 enregistré dans profile/cockpit.json."
  profile_commit_json "chore(profil): fournisseur $1" "Choix du fournisseur"
}

# --- Commandes ----------------------------------------------------------------

cmd_setup() {
  local rc
  _setup_parse "$@" || return
  # Lecture seule, permise dans le bac à sable de Codex. Rien n'est lu sur l'entrée standard.
  if [ -n "$SETUP_QUESTIONS" ]; then
    _setup_questions </dev/null
    return
  fi
  if [ "${CODEX_SANDBOX:-}" = seatbelt ]; then
    say_err "Commande lancée dans le bac à sable de Codex : relance-la avec un accès complet (demande d'élévation)."
    return 6
  fi
  # Sans clavier : plus aucune commande ne peut lire l'entrée standard de l'appelant.
  [ -z "$SETUP_AGENT" ] || exec </dev/null
  # Outils d'abord : la lecture du profil et l'instantané exigent jq.
  _install_tools
  # Sans clavier, une réponse ou une connexion manquante arrête tout avant le moindre changement.
  if [ -n "$SETUP_AGENT" ]; then
    _setup_preflight || return
  fi
  # Hors d'un « || » pour que set -e reste actif dans _setup_apply (voir backup_around).
  set +e
  backup_around setup --garder _setup_apply
  rc=$?
  set -e
  # Dernière ligne, après le message de l'instantané, seulement si l'installation est allée
  # jusqu'au doctor, et seulement au clavier : sans clavier, l'agent enchaîne lui-même.
  case "$SETUP_AGENT:$rc" in
    :0|":$SETUP_DOCTOR_RED")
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
  os_git_tune "$(cockpit_root)"
  os_git_tune "$(profile_dir)"
  profile_gitattributes_ensure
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

# _setup_preflight : la question suivante (lib/setup-questions.sh) doit être « fini ». Sinon,
# code 2 et l'option attendue, ou la connexion à faire.
_setup_preflight() {
  local json id
  json="$(_setup_questions)" || return
  id="$(printf '%s' "$json" | jq -r '.id // empty')"
  [ -n "$id" ] || return 0
  if [ "$id" = connexion ]; then
    say_err "Connexion requise : lance cockpit connexion."
  else
    say_err "Réponse manquante : $(printf '%s' "$json" | jq -r '.option')."
  fi
  return 2
}

cmd_renew() {
  provider_load || return
  provider_renew
}

# cockpit connexion [--fournisseur <réponse>] : connexion personnelle au fournisseur du profil,
# ou à celui donné tant que le profil n'en a pas (lien affiché, attente de la validation dans le
# navigateur ou l'app). Code 0 une fois connecté. Lancée par l'agent en arrière-plan quand
# setup répond « Connexion requise ».
cmd_connexion() {
  local given="" current=""
  case "$#:${1:-}" in
    0:) ;;
    2:--fournisseur)
      _setup_check_value fournisseur "$2" 1password proton bitwarden trousseau || return
      given="$(_setup_provider_type "$2")" ;;
    *) say_err "Usage : cockpit connexion [--fournisseur 1password|proton|bitwarden|trousseau]"; return 2 ;;
  esac
  if [ "${CODEX_SANDBOX:-}" = seatbelt ]; then
    say_err "Commande lancée dans le bac à sable de Codex : relance-la avec un accès complet (demande d'élévation)."
    return 6
  fi
  current="$(jq -r '.provider.type // "" | strings' "$(profile_dir)/cockpit.json" 2>/dev/null)" || current=""
  if [ -z "$current" ] && [ -n "$given" ]; then
    # Profil pas encore créé ou fournisseur pas encore enregistré : adaptateur de la réponse.
    # shellcheck source=/dev/null
    . "$PROVIDER_LIB/providers/$given.sh"
    PROVIDER_TYPE="$given"
  else
    provider_load || return
  fi
  case "$PROVIDER_TYPE" in
    proton)
      provider_install || return
      if ! _pass_perso info >/dev/null 2>&1 </dev/null; then
        _ensure_personal_session || true
        if ! _pass_perso info >/dev/null 2>&1 </dev/null; then
          say_err "Connexion à Proton Pass non validée : relance cockpit connexion."
          return 1
        fi
      fi
      say_ok "Connecté à Proton Pass." ;;
    onepassword)
      provider_install || return
      if ! _op_perso whoami >/dev/null 2>&1 </dev/null; then
        say_warn "Connexion à ton compte 1Password : valide dans l'app 1Password ou dans le navigateur."
        # Sortie jetée : sans l'intégration de l'app, op signin imprime un jeton de session.
        _op_perso signin >/dev/null || true
        _op_ensure_personal_session || return
      fi
      say_ok "Connecté à 1Password." ;;
    *) say_ok "Rien à faire : ce gestionnaire ne demande pas de connexion dans le navigateur." ;;
  esac
}
