# Comptes Google déclarés dans le profil, sourcé par google.sh, setup.sh et test.sh.
#   services.google.comptes   : liste des noms de comptes (minuscules, chiffres, tirets)
#   services.google.principal : facultatif, compte qui garde le dossier habituel de gwscli
# shellcheck shell=bash

LIB="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)/lib"
. "$LIB/common.sh"
. "$LIB/profile.sh"

# google_accounts : un compte déclaré par ligne, code 7 si aucun.
google_accounts() {
  local list
  list="$(profile_get '.services.google.comptes[]? // empty')" || return 7
  if [ -z "$list" ]; then
    say_err "Réglage services.google.comptes absent de profile/cockpit.json"
    return 7
  fi
  printf '%s\n' "$list"
}

google_principal() { profile_get '.services.google.principal // empty'; }

# google_home <compte> : HOME à donner à gwscli. Le compte principal garde le HOME normal,
# les autres ont un dossier isolé. Code 2 (avec la liste) pour un compte non déclaré.
google_home() {
  local account="$1" list principal
  list="$(google_accounts)" || return 7
  case "$account" in
    ""|-*|*[!abcdefghijklmnopqrstuvwxyz0123456789-]*) ;;
    *)
      if printf '%s\n' "$list" | grep -qxF -- "$account"; then
        principal="$(google_principal)" || return 7
        if [ "$account" = "$principal" ]; then
          printf '%s\n' "$HOME"
        else
          printf '%s\n' "$HOME/Library/Application Support/cockpit/google-$account"
        fi
        return 0
      fi ;;
  esac
  say_err "Compte Google inconnu : « $account ». Comptes déclarés : $(printf '%s' "$list" | tr '\n' ' ')"
  return 2
}
