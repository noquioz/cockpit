# Adaptateur Proton Pass : agent de cette machine (identité machine), coffre provider.vault.
# Chargé par provider_load (lib/provider.sh). Interface décrite dans lib/provider.sh.
# shellcheck shell=bash

PASS_CLI_VERSION="2.7.1"
KEYCHAIN_SERVICE="cockpit-proton-agent"
PASS_SESSION_DIR="$COCKPIT_STATE_DIR/pass-session"
_PROTON_SESSION_OK=""

provider_capabilities() {
  printf 'masks_output=oui\naudit_log=oui\nmulti_machine=oui\n'
}

# --- Session de l'agent -------------------------------------------------------

# Environnement de la session agent (distincte de la session personnelle).
pass_env() {
  export PROTON_PASS_SESSION_DIR="$PASS_SESSION_DIR"
  export PROTON_PASS_DISABLE_TELEMETRY=1
}

# Dans le bac à sable de Codex, pass-cli ne peut pas lire le trousseau et détruit
# alors la session : on n'y touche pas du tout.
require_unsandboxed() {
  if [ "${CODEX_SANDBOX:-}" = seatbelt ]; then
    say_err "Commande lancée dans le bac à sable de Codex : Proton Pass y est inaccessible. Relance-la avec un accès complet (demande d'élévation)."
    return 6
  fi
}

# Affiche le token de l'agent de cette machine, lu dans le trousseau macOS.
agent_token() {
  local rc=0 agent
  agent="$(agent_name)" || return 3
  keychain_get "$KEYCHAIN_SERVICE" "$agent" || rc=$?
  case "$rc" in
    0) return 0 ;;
    36) ;;
    *) say_err "Machine non initialisée : aucun token pour $agent dans le coffre local ($(os_secret_label)), lance \`cockpit setup\`." ;;
  esac
  return 3
}

# Garantit une session agent valide (les sessions durent 2 h).
ensure_agent_session() {
  require_unsandboxed || return 6
  pass_env
  pass-cli info >/dev/null 2>&1 && return 0
  # Plusieurs appels simultanés : un seul reconnecte, les autres attendent puis revérifient.
  _session_lock
  local rc=0
  _open_agent_session || rc=$?
  rmdir "$PASS_SESSION_DIR.lock" 2>/dev/null || true
  return "$rc"
}

_session_lock() {
  local lock="$PASS_SESSION_DIR.lock" tries=0 since
  mkdir -p "$(dirname "$lock")"
  while ! mkdir "$lock" 2>/dev/null; do
    since="$(os_mtime "$lock" 2>/dev/null || date +%s)"
    since="${since%%.*}"
    tries=$((tries + 1))
    # Verrou abandonné (processus interrompu) ou attente trop longue : on le reprend.
    if [ $(( $(date +%s) - since )) -gt 120 ] || [ "$tries" -gt 300 ]; then
      rmdir "$lock" 2>/dev/null || true
    fi
    sleep 0.2
  done
}

_open_agent_session() {
  local token
  pass-cli info >/dev/null 2>&1 && return 0
  token="$(agent_token)" || return 3
  # « login » refuse tant qu'une session périmée subsiste dans le dossier de l'agent.
  pass-cli logout --force >/dev/null 2>&1 || true
  if ! PROTON_PASS_PERSONAL_ACCESS_TOKEN="$token" pass-cli login >/dev/null 2>&1; then
    say_err "Connexion de l'agent $(agent_name) refusée : token expiré ou révoqué (lance \`/cockpit renew\`), ou réseau indisponible."
    return 4
  fi
}

provider_session() {
  ensure_agent_session || return
  _PROTON_SESSION_OK=1
}

# Session ouverte une seule fois par processus.
_proton_ready() {
  [ -n "$_PROTON_SESSION_OK" ] && { pass_env; return 0; }
  provider_session
}

# --- Exécution ----------------------------------------------------------------

# _proton_env_file <env> <fichier> : écrit les références traduites en pass://.
_proton_env_file() {
  local vault var item field
  vault="$(provider_vault)" || return
  refs_each "$1" | while read -r var item field; do
    printf '%s=pass://%s/%s/%s\n' "$var" "$vault" "$item" "$field"
  done > "$2"
}

# _proton_tmp : fichier temporaire 0600 sous $COCKPIT_STATE_DIR/run.
_proton_tmp() {
  local dir="$COCKPIT_STATE_DIR/run"
  mkdir -p "$dir" && chmod 700 "$dir" || return 1
  (umask 077; mktemp "$dir/env.XXXXXX")
}

provider_run() {
  local env_file="$1" tmp rc=0 a
  local -a unset_args=()
  shift
  [ "${1:-}" = "--" ] && shift
  [ $# -ge 1 ] || { say_err "provider_run : commande manquante."; return 2; }
  refs_check "$env_file" || return 2
  _proton_ready || return
  # Jeton personnel et jetons des autres fournisseurs retirés (lib/provider.sh).
  while IFS= read -r a; do unset_args+=("$a"); done < <(provider_unset_args)
  tmp="$(_proton_tmp)" || { say_err "Fichier temporaire impossible dans $COCKPIT_STATE_DIR/run."; return 1; }
  # Effacé dans tous les cas : fin normale ici, sortie du shell (y compris par signal) par le trap.
  _PROTON_TMP="$tmp"
  trap 'rm -f "$_PROTON_TMP"' EXIT
  if _proton_env_file "$env_file" "$tmp"; then
    [ -z "${COCKPIT_REASON:-}" ] || export PROTON_PASS_AGENT_REASON="$COCKPIT_REASON"
    # provider_spawn : entrée standard conservée, signaux relayés à la commande.
    provider_spawn pass-cli run --env-file "$tmp" -- env "${unset_args[@]}" "$@" || rc=$?
  else
    rc=$?
  fi
  rm -f "$tmp"
  trap - EXIT
  return "$rc"
}

# La référence se résout-elle ? (sans rien afficher)
provider_verify() {
  local env_file vault rc=0
  _proton_ready || return
  vault="$(provider_vault)" || return
  env_file="$(_proton_tmp)" || return 1
  printf 'COCKPIT_VERIF=pass://%s/%s/%s\n' "$vault" "$1" "$2" > "$env_file"
  pass-cli run --env-file "$env_file" -- true >/dev/null 2>&1 || rc=1
  rm -f "$env_file"
  [ "$rc" -eq 0 ] || say_err "Élément créé mais pass://$vault/$1/$2 ne se résout pas."
  return "$rc"
}

# --- Écriture -----------------------------------------------------------------

# provider_store <élément> <champ> [--replace] : valeur sur l'entrée standard.
# Elle ne passe jamais par un argument ni par une sortie.
provider_store() {
  local item="$1" field="$2" replace="" vault old note="" status=0 share id value
  [ "${3:-}" = --replace ] && replace=1
  # Lue d'abord : aucune commande lancée ensuite ne peut consommer l'entrée standard.
  value="$(cat; printf x)"
  value="${value%x}"
  [ -n "$value" ] || { say_err "Saisie vide : rien n'a été enregistré."; return 2; }
  _proton_ready || return
  vault="$(provider_vault)" || return
  [ -z "${COCKPIT_REASON:-}" ] || export PROTON_PASS_AGENT_REASON="$COCKPIT_REASON"
  old="$(pass-cli item list "$vault" --output json \
    | jq -r --arg t "$item" '.items[] | select(.title == $t and .state == "Active") | "\(.share_id) \(.id)"')" \
    || { say_err "Lecture du coffre impossible : rien n'a été enregistré."; return 1; }
  if [ -n "$old" ] && [ -z "$replace" ]; then
    say_err "« $item » existe déjà. Relance la saisie avec --replace pour le renouveler."
    return 1
  fi
  # Le remplacement ne recrée qu'un champ : les autres seraient perdus.
  if [ -n "$old" ]; then
    _proton_check_single "$item" "$field" "$old" || return 1
    note="$(_proton_note "$old")" \
      || { say_err "Lecture de la note de « $item » impossible : rien n'a été modifié."; return 1; }
  fi
  # Sorties jetées : en cas d'erreur, pass-cli pourrait recopier ce qu'il a reçu.
  printf '%s' "$value" \
    | COCKPIT_NOTE="$note" jq -Rs --arg title "$item" --arg field "$field" \
      '{title: $title, note: env.COCKPIT_NOTE, extra_fields: [],
        sections: [{section_name: "Cockpit", fields: [{field_name: $field, field_type: "hidden", value: .}]}]}' \
    | pass-cli item create custom --vault-name "$vault" --from-template - >/dev/null 2>&1 \
    || { say_err "Écriture refusée par Proton : l'agent de cette machine doit être éditeur du coffre « $vault » (skill secrets)."; return 1; }
  if [ -n "$old" ]; then
    # Une ligne « share_id id » par ancien exemplaire.
    while read -r share id; do
      pass-cli item trash --share-id "$share" --item-id "$id" >/dev/null 2>&1 </dev/null || status=1
    done <<<"$old"
    if [ "$status" -ne 0 ]; then
      say_warn "L'ancien « $item » n'a pas pu être mis à la corbeille : supprime le doublon."
      return 10
    fi
  fi
}

# _proton_note <lignes « share_id id »> : première note non vide, à recopier sur le nouvel élément.
_proton_note() {
  local share id note=""
  while read -r share id; do
    note="$(pass-cli item view --share-id "$share" --item-id "$id" --output json 2>/dev/null </dev/null \
      | jq -r '.item.content.note // ""' 2>/dev/null)" || return 1
    [ -z "$note" ] || break
  done <<<"$1"
  printf '%s' "$note"
}

# _proton_check_single <élément> <champ> <lignes « share_id id »> : refuse si un ancien
# exemplaire contient autre chose que ce champ. Seuls les noms des champs sont extraits.
_proton_check_single() {
  local item="$1" field="$2" share id others
  while read -r share id; do
    others="$(pass-cli item view --share-id "$share" --item-id "$id" --output json 2>/dev/null </dev/null \
      | jq -r --arg f "$field" '
          (.attachments // []) as $files
          | .item.content
          | if . == null then error("contenu absent") else . end
          | [ .extra_fields[]?.name,
              (.content | objects | to_entries[] | .value | objects
                | (.sections[]?.section_fields[]?.name),
                  (to_entries[] | select(.key != "sections" and .value != "" and .value != null and .value != []) | .key)),
              (if ($files | length) > 0 then "pièces jointes" else empty end) ]
          | map(select(. != $f)) | unique | join(", ")' 2>/dev/null)" \
      || { say_err "Impossible de vérifier le contenu de « $item » : rien n'a été modifié."; return 1; }
    if [ -n "$others" ]; then
      say_err "« $item » contient aussi : ${others}. Un remplacement les perdrait : modifie-le dans l'app Proton Pass."
      return 1
    fi
  done <<<"$3"
}

# --- Installation, agent et jeton ---------------------------------------------

provider_install() {
  require_unsandboxed || return 6
  command -v pass-cli >/dev/null 2>&1 || os_pkg_install pass-cli
}

# Commandes pass-cli sous la session PERSONNELLE de l'utilisateur (dossier par défaut).
_pass_perso() { (unset PROTON_PASS_SESSION_DIR PROTON_PASS_PERSONAL_ACCESS_TOKEN; PROTON_PASS_DISABLE_TELEMETRY=1 pass-cli "$@"); }

_ensure_personal_session() {
  _pass_perso info >/dev/null 2>&1 && return 0
  # Sans clavier (setup piloté par un agent) : jamais d'attente, l'agent lance cockpit connexion.
  if [ -n "${SETUP_AGENT:-}" ]; then
    say_err "Connexion requise : lance cockpit connexion."
    return 2
  fi
  say_warn "Connexion à ton compte Proton : ouvre le lien affiché et valide dans le navigateur."
  _pass_perso login
}

# Range le token d'un JSON « agent create/renew » dans le trousseau, sans l'afficher.
_store_agent_token() {
  local json="$1" token agent
  token="$(printf '%s' "$json" | jq -r '.token' | sed 's/^PROTON_PASS_PERSONAL_ACCESS_TOKEN=//')"
  if [ -z "$token" ] || [ "$token" = null ]; then
    say_err "Proton n'a pas renvoyé de token pour $(agent_name)."
    return 1
  fi
  agent="$(agent_name)" || return 1
  case "$token" in
    *[\"\\[:space:]]*) say_err "Token Proton au format inattendu : rien n'a été enregistré."; return 1 ;;
  esac
  printf '%s' "$token" | keychain_put "$KEYCHAIN_SERVICE" "$agent" 2>/dev/null || {
    say_err "Le token de $agent n'a pas pu être enregistré dans le coffre local ($(os_secret_label))."
    return 1
  }
  rm -rf "$PASS_SESSION_DIR"
}

provider_setup() {
  local agent json vaults agents vault
  require_unsandboxed || return 6
  agent="$(agent_name)" || return 1
  vault="$(provider_vault)" || return
  if [ -n "${SETUP_AGENT:-}" ]; then
    _ensure_personal_session || return
  else
    _ensure_personal_session
  fi
  vaults="$(_pass_perso vault list --output human)" || { say_err "Liste des coffres Proton impossible."; return 1; }
  if ! _proton_has_vault "$vault" "$vaults"; then
    _pass_perso vault create --name "$vault" >/dev/null
    say_ok "Coffre « $vault » créé."
  fi
  agents="$(_pass_perso agent list --output human)" || { say_err "Liste des agents Proton impossible."; return 1; }
  if grep -q "]: $agent " <<<"$agents"; then
    json="$(_pass_perso agent renew "$agent" --expiration 1y --output json)"
  else
    json="$(_pass_perso agent create "$agent" --expiration 1y --vault "$vault")"
  fi
  _store_agent_token "$json" || return 1
  say_ok "Agent $agent prêt (limité au coffre « $vault », valable 1 an)."
}

provider_renew() {
  local json
  require_unsandboxed || return 6
  _ensure_personal_session
  json="$(_pass_perso agent renew "$(agent_name)" --expiration 1y --output json)"
  _store_agent_token "$json" || return 1
  say_ok "Token de $(agent_name) renouvelé pour 1 an."
}

# _proton_has_vault <coffre> <liste « - [id]: nom »> : le coffre figure-t-il dans la liste ?
_proton_has_vault() {
  local line
  while IFS= read -r line; do
    [ "${line#*]: }" = "$1" ] && [ "$line" != "${line#*]: }" ] && return 0
  done <<<"$2"
  return 1
}

# --- Contrôles de doctor ------------------------------------------------------

_PROTON_DOCTOR_FAILED=0
_proton_red() { say_err "$*" 2>&1; _PROTON_DOCTOR_FAILED=1; }

_proton_check_cli() {
  local version
  if ! command -v pass-cli >/dev/null 2>&1; then
    _proton_red "pass-cli absent, lance \`$(os_pkg_hint pass-cli)\`."
    return 1
  fi
  version="$(pass-cli --version 2>/dev/null | awk '{print $4}')"
  if [ "$version" = "$PASS_CLI_VERSION" ]; then
    say_ok "pass-cli $version"
  else
    say_warn "pass-cli $version au lieu de $PASS_CLI_VERSION, vérifie la compatibilité ou mets-le à jour (\`$(os_pkg_hint pass-cli | sed 's/ install / upgrade /')\`)." 2>&1
  fi
}

_proton_check_agent() {
  local agent expires days vaults titles dups vault
  agent="$(agent_name)"
  if ! vault="$(provider_vault 2>/dev/null)"; then
    _proton_red "Réglage provider.vault absent de profile/cockpit.json : indique le nom du coffre Proton."
    return 1
  fi
  if ensure_agent_session 2>/dev/null; then
    say_ok "Session de l'agent $agent"
  else
    _proton_red "Session de l'agent $agent impossible, lance \`cockpit setup\` ou \`/cockpit renew\`."
    return 1
  fi
  vaults="$(pass-cli vault list --output human 2>/dev/null || true)"
  if _proton_has_vault "$vault" "$vaults"; then
    say_ok "Coffre « $vault » accessible"
  else
    _proton_red "Coffre « $vault » inaccessible pour $agent."
  fi
  if titles="$(PROTON_PASS_AGENT_REASON="cockpit doctor : unicité des noms" \
    pass-cli item list --vault-name "$vault" --filter-state active --output json 2>/dev/null \
    | jq -r '.items[].title')"; then
    dups="$(printf '%s\n' "$titles" | sort | uniq -d | tr '\n' ' ' | sed 's/ $//')"
    if [ -n "$dups" ]; then
      _proton_red "Éléments Proton de même nom dans « $vault » : ${dups}. Seul le premier serait utilisé, renomme-les."
    else
      say_ok "Noms des éléments du coffre uniques"
    fi
  else
    say_warn "Unicité des noms d'éléments non vérifiée." 2>&1
  fi
  expires="$( (unset PROTON_PASS_SESSION_DIR; pass-cli agent list --output human 2>/dev/null) \
    | grep "]: $agent " | sed 's/.*expires: \([0-9-]*\).*/\1/' || true)"
  if [ -z "$expires" ]; then
    say_warn "Expiration de $agent non vérifiée (session personnelle Proton absente)." 2>&1
    return 0
  fi
  days=$(( ( $(os_epoch %Y-%m-%d "$expires") - $(date +%s) ) / 86400 ))
  if [ "$days" -lt 30 ]; then
    say_warn "Le token de $agent expire le $expires (dans $days jours), lance \`/cockpit renew\`." 2>&1
  else
    say_ok "Token de $agent valable jusqu'au $expires"
  fi
}

# provider_doctor : lignes ✅/⚠️/❌ sur la sortie standard, code 1 si l'une est rouge.
provider_doctor() {
  _PROTON_DOCTOR_FAILED=0
  require_unsandboxed 2>&1 || return 1
  if _proton_check_cli; then
    _proton_check_agent || true
  fi
  return "$_PROTON_DOCTOR_FAILED"
}
