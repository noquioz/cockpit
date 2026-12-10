# Adaptateur coffre local : les valeurs restent sur cette machine, sans service tiers (trousseau
# sous macOS, Gestionnaire d'identifiants sous Windows, voir os_secret_* dans lib/os/).
# Chargé par provider_load (lib/provider.sh). Interface décrite dans lib/provider.sh.
# Service « cockpit-secret », compte « <élément>/<champ> ». La valeur est rangée encodée en
# base64 sur une seule ligne : « security » encode en hexadécimal les valeurs non imprimables
# (clés SSH, retours à la ligne), ce qui les casserait. Même format sous Windows.
# shellcheck shell=bash

KEYCHAIN_SECRET_SERVICE="cockpit-secret"

provider_capabilities() {
  printf 'masks_output=non\naudit_log=non\nmulti_machine=non\n'
}

# Dans le bac à sable de Codex, le trousseau est inaccessible : on n'y touche pas.
_keychain_unsandboxed() {
  if [ "${CODEX_SANDBOX:-}" = seatbelt ]; then
    say_err "Commande lancée dans le bac à sable de Codex : le trousseau y est inaccessible. Relance-la avec un accès complet (demande d'élévation)."
    return 6
  fi
}

# Garantit que le coffre local est utilisable et ouvert (codes 3, 6).
provider_session() {
  _keychain_unsandboxed || return 6
  os_secret_probe || return 3
}

provider_install() {
  say_ok "Rien à installer : $(os_secret_label) est fourni par le système."
}

provider_setup() {
  say_ok "Rien à faire pour le trousseau local : les secrets sont rangés dans $(os_secret_label) de cette machine."
}

provider_renew() {
  say_ok "Rien à faire pour le trousseau : il n'y a pas de jeton à renouveler."
}

# _keychain_decode <valeur encodée> : affiche la valeur d'origine, à l'octet près
# (le « x » final protège les retours à la ligne terminaux de la substitution).
# Code 1 si l'entrée n'est pas du base64 valide : une entrée altérée ne doit jamais
# donner une valeur vide ou tronquée.
_keychain_decode() {
  local out
  [[ "$1" =~ ^[A-Za-z0-9+/]+=*$ ]] && [ $(( ${#1} % 4 )) -eq 0 ] || return 1
  out="$(printf '%s' "$1" | os_base64_decode 2>/dev/null && printf x)"
  [ -n "$out" ] || return 1
  printf '%s' "${out%x}"
}

provider_run() {
  local env_file="$1" var item field enc value rc=0 a
  local -a unset_args=() names=() values=()
  shift
  [ "${1:-}" = "--" ] && shift
  [ $# -ge 1 ] || { say_err "provider_run : commande manquante."; return 2; }
  refs_check "$env_file" || return 2
  provider_session || return
  # Toutes les valeurs sont lues avant de lancer la commande : une référence absente ne laisse
  # rien d'exporté ni de lancé.
  while read -r var item field; do
    rc=0
    enc="$(keychain_get "$KEYCHAIN_SECRET_SERVICE" "$item/$field")" || rc=$?
    case "$rc" in
      0) ;;
      36) return 3 ;;
      *) say_err "Référence absente du trousseau : $item/$field. Range-la avec la saisie sécurisée (skill secrets)."
         return 1 ;;
    esac
    value="$(_keychain_decode "$enc" && printf x)" || value=""
    [ -n "$value" ] || { say_err "Valeur illisible dans le trousseau : $item/$field (entrée altérée, range-la à nouveau avec --replace)."; return 1; }
    names+=("$var")
    values+=("${value%x}")
  done < <(refs_each "$env_file")
  local i=0
  while [ "$i" -lt "${#names[@]}" ]; do
    export "${names[$i]}=${values[$i]}"
    i=$((i + 1))
  done
  # Jetons des autres fournisseurs retirés (lib/provider.sh).
  while IFS= read -r a; do unset_args+=("$a"); done < <(provider_unset_args)
  # provider_spawn : entrée standard conservée, signaux relayés. Aucune valeur en argument.
  rc=0
  provider_spawn env "${unset_args[@]}" "$@" || rc=$?
  return "$rc"
}

provider_verify() {
  local rc=0
  provider_session || return
  os_secret_has "$KEYCHAIN_SECRET_SERVICE" "$1/$2" || rc=$?
  case "$rc" in
    0) return 0 ;;
    36) say_err "Trousseau verrouillé : ouvre la session macOS (en SSH : security unlock-keychain), puis réessaie."
        return 3 ;;
    *) say_err "Référence absente du trousseau : $1/$2."
       return 1 ;;
  esac
}

# provider_store <élément> <champ> [--replace] : valeur sur l'entrée standard.
provider_store() {
  local item="$1" field="$2" replace="" value enc
  _keychain_unsandboxed || return 6
  [ "${3:-}" = --replace ] && replace=1
  value="$(cat; printf x)"
  value="${value%x}"
  [ -n "$value" ] || { say_err "Saisie vide : rien n'a été enregistré."; return 2; }
  provider_session || return
  if [ -z "$replace" ] && keychain_has "$KEYCHAIN_SECRET_SERVICE" "$item/$field"; then
    say_err "« $item/$field » existe déjà dans le trousseau. Relance la saisie avec --replace pour le renouveler."
    return 1
  fi
  enc="$(printf '%s' "$value" | base64 | tr -d '\n')"
  # Sorties jetées : en cas d'erreur, security pourrait recopier ce qu'il a reçu.
  printf '%s' "$enc" | keychain_put "$KEYCHAIN_SECRET_SERVICE" "$item/$field" >/dev/null 2>&1 \
    || { say_err "Écriture refusée par le trousseau : rien n'a été enregistré pour $item/$field."; return 1; }
}

# provider_doctor : lignes ✅/❌ sur la sortie standard, code 1 si l'une est rouge.
# L'avertissement « une seule machine » vient de doctor, à partir de provider_capabilities.
provider_doctor() {
  _keychain_unsandboxed 2>&1 || return 1
  if provider_session 2>&1; then
    say_ok "$(os_secret_label) accessible"
  else
    return 1
  fi
}
