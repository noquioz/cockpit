# Fournisseur de secrets choisi dans profile/cockpit.json et références neutres cockpit://.
# provider_load charge lib/providers/<type>.sh, qui définit les fonctions provider_* :
#   provider_capabilities  trois lignes masks_output=, audit_log=, multi_machine= (oui ou non)
#   provider_install       installe le CLI du fournisseur
#   provider_setup         coffre, identité machine, jeton dans le trousseau (interactif)
#   provider_renew         renouvelle le jeton de l'identité machine
#   provider_session       garantit un accès utilisable (codes 3, 4, 6)
#   provider_run <env> -- <cmd…>   lance la commande avec les valeurs des références,
#                          jetons de tous les fournisseurs retirés de son environnement
#                          (env et provider_unset_args), renvoie son code.
#                          Raison d'audit lue dans COCKPIT_REASON.
#   provider_store <élément> <champ> [--replace]   valeur sur l'entrée standard.
#                          Code 0 rangé, 10 rangé mais nettoyage incomplet (ancien exemplaire
#                          resté en place, avertissement déjà affiché), autre : rien n'a été rangé.
#   provider_verify <élément> <champ>              la référence se résout-elle ? (rien affiché)
#   provider_doctor        contrôles propres au fournisseur, code 1 si l'un est rouge
# Pour lancer la commande, un adaptateur utilise exec ou provider_spawn (jamais un simple
# appel) : un serveur MCP arrêté par son client ne doit pas laisser d'orphelin.
# shellcheck shell=bash

PROVIDER_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROVIDER_TYPE=""
PROVIDER_VAULT=""

# Une référence : VAR=cockpit://<élément>/<champ>.
COCKPIT_REF_RE='^([A-Z][A-Z0-9_]*)=cockpit://([a-z0-9-]+)/([A-Za-z0-9_]+)$'

_provider_unset() {
  say_err "Profil absent ou fournisseur non choisi ($1) : lance \`cockpit setup\`."
  return 3
}

_provider_broken() {
  say_err "profile/cockpit.json est illisible ($1) : corrige-le ou lance \`cockpit doctor\`."
  return 3
}

# provider_load : code 3 et message clair si le profil manque, est illisible ou ne
# désigne pas de fournisseur connu. Jamais d'erreur jq brute.
provider_load() {
  local file type
  file="$(profile_dir)/cockpit.json"
  [ -f "$file" ] || { _provider_unset "$file manque"; return 3; }
  command -v jq >/dev/null 2>&1 || { say_err "jq absent : lance \`$(os_pkg_hint jq)\`."; return 3; }
  # Structure vérifiée d'abord : les lectures suivantes ne peuvent plus faire échouer jq.
  if ! jq -e 'type == "object"
      and ((.provider // {}) | type == "object")
      and ((.provider.type // "") | type == "string")
      and ((.provider.vault // "") | type == "string")' "$file" >/dev/null 2>&1; then
    _provider_broken "JSON invalide ou provider mal formé"
    return 3
  fi
  type="$(jq -r '.provider.type // ""' "$file")"
  case "$type" in
    "") _provider_unset "provider.type vide"; return 3 ;;
    *[!abcdefghijklmnopqrstuvwxyz]*) say_err "Fournisseur inconnu dans profile/cockpit.json : lance \`cockpit doctor\`."; return 3 ;;
  esac
  if [ ! -f "$PROVIDER_LIB/providers/$type.sh" ]; then
    say_err "Fournisseur inconnu ou pas encore pris en charge : $type. Lance \`cockpit doctor\`."
    return 3
  fi
  # shellcheck source=/dev/null
  . "$PROVIDER_LIB/providers/$type.sh"
  PROVIDER_TYPE="$type"
  PROVIDER_VAULT="$(jq -r '.provider.vault // ""' "$file")"
}

# Jetons machine et sessions des fournisseurs : jamais transmis à la commande lancée,
# quel que soit le fournisseur choisi.
PROVIDER_TOKEN_VARS="OP_SERVICE_ACCOUNT_TOKEN OP_CONNECT_TOKEN BWS_ACCESS_TOKEN PROTON_PASS_PERSONAL_ACCESS_TOKEN"

# provider_unset_args : arguments « -u VAR » pour env, un par ligne, pour chaque jeton de
# PROVIDER_TOKEN_VARS et chaque session personnelle 1Password (OP_SESSION_*) présente.
# Usage : while IFS= read -r a; do args+=("$a"); done < <(provider_unset_args)
provider_unset_args() {
  local v
  for v in $PROVIDER_TOKEN_VARS $(compgen -e | grep '^OP_SESSION_' || true); do
    printf '%s\n' -u "$v"
  done
}

# provider_spawn <cmd…> : lance la commande en arrière-plan avec l'entrée standard du shell
# (sinon bash la remplace par /dev/null), relaie TERM, HUP et INT, attend et renvoie son code
# (128+n si elle est tuée). INT est relayé en TERM : bash fait ignorer INT aux tâches de fond.
# Les traps TERM, HUP et INT du shell sont remis à zéro ensuite.
_SPAWN_PID=""
_SPAWN_SIG=""
_SPAWN_GOT=""
_provider_relay() {
  if [ -n "$_SPAWN_PID" ]; then
    _SPAWN_GOT=1
    # Enfants directs d'abord : pass-cli run meurt sans relayer le signal à sa commande.
    pkill -"$1" -P "$_SPAWN_PID" 2>/dev/null || true
    kill -"$1" "$_SPAWN_PID" 2>/dev/null || true
  else
    _SPAWN_SIG="$1"
  fi
}
provider_spawn() {
  local rc=0 next
  _SPAWN_PID=""
  _SPAWN_SIG=""
  _SPAWN_GOT=""
  trap '_provider_relay TERM' TERM INT
  trap '_provider_relay HUP' HUP
  "$@" <&0 &
  _SPAWN_PID=$!
  [ -z "$_SPAWN_SIG" ] || kill -"$_SPAWN_SIG" "$_SPAWN_PID" 2>/dev/null || true
  wait "$_SPAWN_PID" || rc=$?
  # Un signal relayé interrompt wait (code 128+n) alors que la commande tourne encore :
  # on attend son vrai code. 127 = déjà récoltée, le code précédent était le bon.
  while [ -n "$_SPAWN_GOT" ]; do
    _SPAWN_GOT=""
    next=0
    wait "$_SPAWN_PID" || next=$?
    [ "$next" -eq 127 ] || rc="$next"
  done
  trap - TERM INT HUP
  _SPAWN_PID=""
  return "$rc"
}

# provider_vault : coffre (ou projet) du profil, code 7 s'il manque.
provider_vault() {
  if [ -z "$PROVIDER_TYPE" ]; then
    PROVIDER_VAULT="$(profile_get '.provider.vault // empty | strings' 2>/dev/null)" || PROVIDER_VAULT=""
  fi
  if [ -z "$PROVIDER_VAULT" ]; then
    say_err "Réglage provider.vault absent de profile/cockpit.json"
    return 7
  fi
  printf '%s\n' "$PROVIDER_VAULT"
}

# refs_check <env> : code 2 à la première ligne qui n'est ni vide, ni commentaire,
# ni une référence cockpit://. La ligne n'est jamais affichée (elle peut contenir un secret).
refs_check() {
  local file="$1" line trimmed n=0
  [ -f "$file" ] || { say_err "Fichier de références introuvable : $file"; return 2; }
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    trimmed="${line#"${line%%[![:space:]]*}"}"
    case "$trimmed" in
      ""|"#"*) continue ;;
    esac
    [[ "$line" =~ $COCKPIT_REF_RE ]] && continue
    say_err "$file ligne $n : référence invalide. Attendu VAR=cockpit://<élément>/<champ> (minuscules, chiffres et tirets pour l'élément)."
    return 2
  done < "$file"
}

# refs_each <env> : une ligne « VAR élément champ » par référence (fichier vérifié par refs_check).
refs_each() {
  local line
  while IFS= read -r line || [ -n "$line" ]; do
    [[ "$line" =~ $COCKPIT_REF_RE ]] || continue
    printf '%s %s %s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"
  done < "$1"
}
