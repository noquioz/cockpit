# Adaptateur 1Password : service account de cette machine (identité machine), coffre provider.vault.
# Chargé par provider_load (lib/provider.sh). Interface décrite dans lib/provider.sh.
# Le jeton du service account est rangé dans le trousseau (service cockpit-onepassword-sa,
# compte = agent_name). Il n'est placé que dans l'environnement du processus op, jamais
# dans un argument, et il est retiré de l'environnement de la commande lancée.
# shellcheck shell=bash

OP_KEYCHAIN_SERVICE="cockpit-onepassword-sa"
# Durée de validité d'un nouveau service account (unités acceptées par --expires-in).
OP_SA_EXPIRES="52w"
_OP_TOKEN=""

provider_capabilities() {
  printf 'masks_output=oui\naudit_log=oui\nmulti_machine=oui\n'
}

# --- Session du service account ---------------------------------------------

# Dans le bac à sable de Codex, le trousseau est inaccessible : on n'y touche pas.
_op_unsandboxed() {
  if [ "${CODEX_SANDBOX:-}" = seatbelt ]; then
    say_err "Commande lancée dans le bac à sable de Codex : le jeton 1Password y est inaccessible. Relance-la avec un accès complet (demande d'élévation)."
    return 6
  fi
}

# _op <args…> : op avec le jeton du service account dans son seul environnement.
_op() { OP_SERVICE_ACCOUNT_TOKEN="$_OP_TOKEN" op "$@"; }

# _op_exec <args…> : comme _op, mais remplace le processus (pour provider_spawn :
# les signaux relayés atteignent op lui-même).
_op_exec() { OP_SERVICE_ACCOUNT_TOKEN="$_OP_TOKEN" exec op "$@"; }

# _op_perso <args…> : op sous la session PERSONNELLE de l'utilisateur (app ou op signin).
_op_perso() { (unset OP_SERVICE_ACCOUNT_TOKEN; op "$@"); }

# _op_load_token : lit le jeton dans le trousseau (code 3 si absent ou trousseau verrouillé).
_op_load_token() {
  local rc=0 agent
  agent="$(agent_name)" || return 3
  _OP_TOKEN="$(keychain_get "$OP_KEYCHAIN_SERVICE" "$agent")" || rc=$?
  case "$rc" in
    0) [ -n "$_OP_TOKEN" ] && return 0 ;;
    36) return 3 ;;
  esac
  _OP_TOKEN=""
  say_err "Machine non initialisée : aucun jeton de service account pour $agent dans le coffre local ($(os_secret_label)). Lance \`cockpit setup\`."
  return 3
}

provider_session() {
  _op_unsandboxed || return 6
  [ -n "$_OP_TOKEN" ] && return 0
  _op_load_token || return 3
  if ! _op whoami >/dev/null 2>&1 </dev/null; then
    _OP_TOKEN=""
    say_err "Connexion du service account $(agent_name) refusée : jeton expiré ou révoqué (lance \`cockpit renew\`), ou réseau indisponible."
    return 4
  fi
}

# --- Exécution ----------------------------------------------------------------

# _op_tmp : fichier temporaire 0600 sous $COCKPIT_STATE_DIR/run.
_op_tmp() {
  local dir="$COCKPIT_STATE_DIR/run"
  mkdir -p "$dir" && chmod 700 "$dir" || return 1
  (umask 077; mktemp "$dir/env.XXXXXX")
}

# _op_env_file <env> <fichier> : écrit les références traduites en op://.
_op_env_file() {
  local vault var item field
  vault="$(provider_vault)" || return
  refs_each "$1" | while read -r var item field; do
    printf '%s=op://%s/%s/%s\n' "$var" "$vault" "$item" "$field"
  done > "$2"
}

provider_run() {
  local env_file="$1" tmp rc=0 a
  local -a unset_args=()
  shift
  [ "${1:-}" = "--" ] && shift
  [ $# -ge 1 ] || { say_err "provider_run : commande manquante."; return 2; }
  refs_check "$env_file" || return 2
  provider_session || return
  while IFS= read -r a; do unset_args+=("$a"); done < <(provider_unset_args)
  tmp="$(_op_tmp)" || { say_err "Fichier temporaire impossible dans $COCKPIT_STATE_DIR/run."; return 1; }
  # Effacé dans tous les cas : fin normale ici, sortie du shell (y compris par signal) par le trap.
  _OP_TMP="$tmp"
  trap 'rm -f "$_OP_TMP"' EXIT
  if _op_env_file "$env_file" "$tmp"; then
    # op run masque les valeurs dans la sortie (pas de --no-masking).
    provider_spawn _op_exec run --env-file "$tmp" -- env "${unset_args[@]}" "$@" || rc=$?
  else
    rc=$?
  fi
  rm -f "$tmp"
  trap - EXIT
  return "$rc"
}

# La référence se résout-elle ? (la valeur lue part dans /dev/null)
provider_verify() {
  local vault rc=0
  provider_session || return
  vault="$(provider_vault)" || return
  _op read "op://$vault/$1/$2" >/dev/null 2>&1 </dev/null || rc=1
  [ "$rc" -eq 0 ] || say_err "Élément créé mais op://$vault/$1/$2 ne se résout pas."
  return "$rc"
}

# --- Écriture -----------------------------------------------------------------

# provider_store <élément> <champ> [--replace] : valeur sur l'entrée standard.
# Elle passe dans un modèle JSON sur l'entrée standard de « op item create »,
# jamais dans un argument (une affectation « champ=valeur » serait visible dans ps).
provider_store() {
  local item="$1" field="$2" replace="" vault old note="" status=0 id value
  [ "${3:-}" = --replace ] && replace=1
  # Lue d'abord : aucune commande lancée ensuite ne peut consommer l'entrée standard.
  value="$(cat; printf x)"
  value="${value%x}"
  [ -n "$value" ] || { say_err "Saisie vide : rien n'a été enregistré."; return 2; }
  provider_session || return
  vault="$(provider_vault)" || return
  old="$(_op item list --vault "$vault" --format json </dev/null 2>/dev/null \
    | jq -r --arg t "$item" '.[] | select(.title == $t) | .id')" \
    || { say_err "Lecture du coffre impossible : rien n'a été enregistré."; return 1; }
  if [ -n "$old" ] && [ -z "$replace" ]; then
    say_err "« $item » existe déjà. Relance la saisie avec --replace pour le renouveler."
    return 1
  fi
  # Le remplacement ne recrée qu'un champ (et la note) : les autres seraient perdus.
  if [ -n "$old" ]; then
    _op_check_single "$item" "$field" "$vault" "$old" || return 1
    note="$(_op_note "$vault" "$old")" \
      || { say_err "Lecture de la note de « $item » impossible : rien n'a été modifié."; return 1; }
  fi
  # Sorties jetées : en cas d'erreur, op pourrait recopier ce qu'il a reçu.
  printf '%s' "$value" \
    | COCKPIT_NOTE="$note" jq -Rs --arg title "$item" --arg field "$field" \
      '{title: $title, category: "SECURE_NOTE",
        fields: [{id: "notesPlain", type: "STRING", purpose: "NOTES", label: "notesPlain", value: env.COCKPIT_NOTE},
                 {id: $field, type: "CONCEALED", label: $field, value: .}]}' \
    | _op item create --vault "$vault" - >/dev/null 2>&1 \
    || { say_err "Écriture refusée par 1Password : le service account de cette machine n'a pas le droit write_items sur le coffre « $vault » (ou le réseau est indisponible). Crée l'élément dans l'app 1Password : coffre « $vault », titre « $item », champ masqué « $field »."; return 1; }
  if [ -n "$old" ]; then
    while read -r id; do
      _op item delete "$id" --vault "$vault" --archive >/dev/null 2>&1 </dev/null || status=1
    done <<<"$old"
    if [ "$status" -ne 0 ]; then
      say_warn "L'ancien « $item » n'a pas pu être archivé : supprime le doublon dans l'app 1Password."
      return 10
    fi
  fi
}

# _op_note <coffre> <ids> : première note non vide, à recopier sur le nouvel élément.
_op_note() {
  local id note=""
  while read -r id; do
    note="$(_op item get "$id" --vault "$1" --format json 2>/dev/null </dev/null \
      | jq -r '[.fields[]? | select(.id == "notesPlain" or .purpose == "NOTES") | .value // ""] | first // ""' 2>/dev/null)" \
      || return 1
    [ -z "$note" ] || break
  done <<<"$2"
  printf '%s' "$note"
}

# _op_check_single <élément> <champ> <coffre> <ids> : refuse si un ancien exemplaire contient
# un autre champ rempli que ce champ et la note. Seuls les noms des champs sont extraits.
_op_check_single() {
  local item="$1" field="$2" id others
  while read -r id; do
    others="$(_op item get "$id" --vault "$3" --format json 2>/dev/null </dev/null \
      | jq -r --arg f "$field" '
          if .fields == null then error("contenu absent") else . end
          | [ (.fields[] | select(.id != "notesPlain" and .purpose != "NOTES")
                | select(.value != null and .value != "") | .label),
              (if ((.files // []) | length) > 0 then "pièces jointes" else empty end) ]
          | map(select(. != $f)) | unique | join(", ")' 2>/dev/null)" \
      || { say_err "Impossible de vérifier le contenu de « $item » : rien n'a été modifié."; return 1; }
    if [ -n "$others" ]; then
      say_err "« $item » contient aussi : ${others}. Un remplacement les perdrait : modifie-le dans l'app 1Password."
      return 1
    fi
  done <<<"$4"
}

# --- Installation, service account et jeton -----------------------------------

provider_install() {
  _op_unsandboxed || return 6
  command -v op >/dev/null 2>&1 || os_pkg_install op
}

_op_ensure_personal_session() {
  _op_perso whoami >/dev/null 2>&1 </dev/null && return 0
  # Sans clavier (setup piloté par un agent) : jamais d'attente, l'agent lance cockpit connexion.
  if [ -n "${SETUP_AGENT:-}" ]; then
    say_err "Connexion requise : lance cockpit connexion."
    return 2
  fi
  say_err "Session 1Password personnelle absente : active l'intégration avec l'app (1Password, Réglages, Développeur, Intégrer avec 1Password CLI) ou lance \`op signin\`, puis relance la commande."
  return 3
}

# Droits du service account de cette machine, notés à sa création (rien de secret) : renew les
# reprend par défaut. Absent si le service account a été créé par une version antérieure.
_op_perms_file() { printf '%s\n' "$COCKPIT_STATE_DIR/onepassword-droits"; }

# _op_current_perms : droits notés (read_items ou read_items,write_items), vide si inconnus.
_op_current_perms() {
  local f perms=""
  f="$(_op_perms_file)"
  [ ! -f "$f" ] || perms="$(cat "$f")"
  case "$perms" in
    read_items|read_items,write_items) printf '%s\n' "$perms" ;;
  esac
}

# _op_ask_write [droits actuels] : l'utilisateur autorise-t-il l'écriture ? (entrée standard)
# Réponse vide : droits actuels s'ils sont connus, sinon lecture seule, annoncée clairement.
_op_ask_write() {
  local current="${1:-}" answer="" hint="[o/N]"
  case "$current" in
    read_items,write_items) hint="[O/n]"; printf '%s\n' "Le service account actuel peut ranger des secrets (write_items) : réponse vide pour le garder." >&2 ;;
    read_items) printf '%s\n' "Le service account actuel est en lecture seule : réponse vide pour le garder ainsi." >&2 ;;
    *) [ "${2:-}" != renew ] || printf '%s\n' "Droit d'écriture du service account actuel inconnu : réponds o pour que le nouveau puisse ranger des secrets, sinon il sera en lecture seule." >&2 ;;
  esac
  printf '%s' "Autoriser Cockpit à ranger des secrets dans le coffre (droit write_items) ? $hint " >&2
  IFS= read -r answer || answer=""
  printf '\n' >&2
  case "$answer" in
    o|O|oui|Oui|OUI|y|Y|yes|Yes) return 0 ;;
    "") [ "$current" = read_items,write_items ] ;;
    *) return 1 ;;
  esac
}

# _op_create_sa <coffre> [renew] : crée le service account de cette machine et range son jeton dans
# le trousseau, sans l'afficher. Avec renew, les droits actuels sont proposés par défaut.
_op_create_sa() {
  local vault="$1" mode="${2:-}" agent perms="read_items" token current="" answer
  agent="$(agent_name)" || return 1
  [ "$mode" != renew ] || current="$(_op_current_perms)"
  if [ -n "${SETUP_AGENT:-}" ]; then
    # Sans clavier : réponse donnée par --op-ecriture (oui ou non), code 2 si elle manque.
    answer="$(setup_answer op-ecriture)" || return 2
    [ "$answer" != oui ] || perms="read_items,write_items"
  elif _op_ask_write "$current" "$mode"; then
    perms="read_items,write_items"
  fi
  if [ "$perms" = read_items ]; then
    say_ok "Lecture seule : les nouveaux secrets se saisiront dans l'app 1Password."
  fi
  token="$(_op_perso service-account create "$agent" --vault "$vault:$perms" \
    --expires-in "$OP_SA_EXPIRES" --raw </dev/null 2>/dev/null)" || token=""
  if [ -z "$token" ]; then
    say_err "1Password n'a pas créé le service account $agent (droits du compte ou réseau). Vérifie que ton compte peut créer des service accounts."
    return 1
  fi
  case "$token" in
    *[\"\\[:space:]]*) say_err "Jeton 1Password au format inattendu : rien n'a été enregistré."; return 1 ;;
  esac
  printf '%s' "$token" | keychain_put "$OP_KEYCHAIN_SERVICE" "$agent" 2>/dev/null || {
    say_err "Le jeton de $agent n'a pas pu être enregistré dans le coffre local ($(os_secret_label))."
    return 1
  }
  _OP_TOKEN=""
  mkdir -p "$COCKPIT_STATE_DIR" && printf '%s\n' "$perms" > "$(_op_perms_file)" \
    || say_warn "Droits du service account non notés sur cette machine : \`cockpit renew\` les redemandera."
  say_ok "Service account $agent prêt (coffre « $vault », $perms, valable 1 an)."
}

provider_setup() {
  local vault agent
  _op_unsandboxed || return 6
  agent="$(agent_name)" || return 1
  vault="$(provider_vault)" || return
  # Déjà initialisé et jeton valide : rien à recréer.
  if keychain_has "$OP_KEYCHAIN_SERVICE" "$agent" && provider_session 2>/dev/null; then
    say_ok "Service account $agent déjà en place (\`cockpit renew\` pour le remplacer)."
    return 0
  fi
  _OP_TOKEN=""
  # Sans clavier : la réponse sur l'écriture est vérifiée avant toute création.
  if [ -n "${SETUP_AGENT:-}" ]; then
    setup_answer op-ecriture >/dev/null || return 2
  fi
  _op_ensure_personal_session || return
  if ! _op_perso vault get "$vault" >/dev/null 2>&1 </dev/null; then
    _op_perso vault create "$vault" >/dev/null </dev/null \
      || { say_err "Création du coffre « $vault » impossible."; return 1; }
    say_ok "Coffre « $vault » créé."
  fi
  _op_create_sa "$vault"
}

provider_renew() {
  local vault
  _op_unsandboxed || return 6
  vault="$(provider_vault)" || return
  _op_ensure_personal_session || return
  _op_create_sa "$vault" renew || return 1
  say_warn "Révoque l'ancien service account $(agent_name) sur 1Password.com (Développeur, Service accounts) : il reste valide jusqu'à son expiration."
}

# --- Contrôles de doctor ------------------------------------------------------

_OP_DOCTOR_FAILED=0
_op_red() { say_err "$*" 2>&1; _OP_DOCTOR_FAILED=1; }

# provider_doctor : lignes ✅/⚠️/❌ sur la sortie standard, code 1 si l'une est rouge.
# L'expiration du jeton n'est pas contrôlée : op ne permet pas de la lire.
provider_doctor() {
  local agent vault titles dups
  _OP_DOCTOR_FAILED=0
  _op_unsandboxed 2>&1 || return 1
  if ! command -v op >/dev/null 2>&1; then
    _op_red "op absent : lance \`$(os_pkg_hint op)\`."
    return 1
  fi
  agent="$(agent_name)"
  if ! vault="$(provider_vault 2>/dev/null)"; then
    _op_red "Réglage provider.vault absent de profile/cockpit.json : indique le nom du coffre 1Password."
    return 1
  fi
  if provider_session 2>/dev/null; then
    say_ok "Session du service account $agent"
  else
    _op_red "Session du service account $agent impossible : lance \`cockpit setup\` ou \`cockpit renew\`."
    return 1
  fi
  if _op vault get "$vault" >/dev/null 2>&1 </dev/null; then
    say_ok "Coffre « $vault » accessible"
  else
    _op_red "Coffre « $vault » inaccessible pour $agent."
  fi
  if titles="$(_op item list --vault "$vault" --format json 2>/dev/null </dev/null | jq -r '.[].title')"; then
    dups="$(printf '%s\n' "$titles" | sort | uniq -d | tr '\n' ' ')"
    dups="${dups% }"
    if [ -n "$dups" ]; then
      _op_red "Éléments 1Password de même nom dans « $vault » : ${dups}. Une référence serait ambiguë, renomme-les."
    else
      say_ok "Noms des éléments du coffre uniques"
    fi
  else
    say_warn "Unicité des noms d'éléments non vérifiée." 2>&1
  fi
  return "$_OP_DOCTOR_FAILED"
}
