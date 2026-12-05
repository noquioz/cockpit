# Adaptateur trousseau macOS : les valeurs restent sur ce Mac, sans service tiers.
# Chargé par provider_load (lib/provider.sh). Interface décrite dans lib/provider.sh.
# Service « cockpit-secret », compte « <élément>/<champ> ». La valeur est rangée encodée en
# base64 sur une seule ligne : « security » encode en hexadécimal les valeurs non imprimables
# (clés SSH, retours à la ligne), ce qui les casserait.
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

# Garantit que « security » existe et que le trousseau est ouvert (codes 3, 6).
provider_session() {
  local rc=0
  _keychain_unsandboxed || return 6
  if ! command -v security >/dev/null 2>&1; then
    say_err "Commande security introuvable : le fournisseur trousseau ne fonctionne que sur macOS."
    return 3
  fi
  # Entrée volontairement absente : 44 = trousseau ouvert, 36 = verrouillé.
  _security find-generic-password -s "$KEYCHAIN_SECRET_SERVICE" -a cockpit-sonde >/dev/null 2>&1 || rc=$?
  if [ "$rc" -eq 36 ]; then
    say_err "Trousseau verrouillé : ouvre la session macOS (en SSH : security unlock-keychain), puis réessaie."
    return 3
  fi
  return 0
}

provider_install() {
  say_ok "Rien à installer : le trousseau est fourni par macOS."
}

provider_setup() {
  say_ok "Rien à faire pour le trousseau : les secrets sont rangés dans le trousseau de ce Mac."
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
  out="$(printf '%s' "$1" | base64 -D 2>/dev/null && printf x)"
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
  _security find-generic-password -s "$KEYCHAIN_SECRET_SERVICE" -a "$1/$2" >/dev/null 2>&1 || rc=$?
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
# L'avertissement « un seul Mac » vient de doctor, à partir de provider_capabilities.
provider_doctor() {
  _keychain_unsandboxed 2>&1 || return 1
  if ! command -v security >/dev/null 2>&1; then
    say_err "Commande security introuvable : le fournisseur trousseau ne fonctionne que sur macOS." 2>&1
    return 1
  fi
  if provider_session >/dev/null 2>&1; then
    say_ok "Trousseau macOS accessible"
  else
    say_err "Trousseau verrouillé : ouvre la session macOS (en SSH : security unlock-keychain)." 2>&1
    return 1
  fi
}
