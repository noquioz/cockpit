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

# google_data_root : dossier des données d'applications, où gwscli et brouillon.py rangent leurs
# accès. macOS : ~/Library/Application Support. Windows : %APPDATA%.
google_data_root() {
  if [ "$(os_name)" = windows ]; then
    [ -n "${APPDATA:-}" ] || { say_err "APPDATA absent : dossier des données d'applications introuvable."; return 1; }
    cygpath -u "$APPDATA"
  else
    printf '%s\n' "$HOME/Library/Application Support"
  fi
}

# google_bin : chemin de gwscli (gwscli.exe sous Windows), code 1 s'il est absent.
google_bin() {
  local b
  for b in "$(command -v gwscli 2>/dev/null || true)" "$HOME/.local/bin/gwscli" "$HOME/.local/bin/gwscli.exe"; do
    if [ -n "$b" ] && [ -x "$b" ]; then printf '%s\n' "$b"; return 0; fi
  done
  return 1
}

# google_use_home <dossier> : fait lire à gwscli l'accès rangé dans ce dossier de compte isolé
# (HOME sous macOS, APPDATA sous Windows, que gwscli.exe lit à la place du HOME).
google_use_home() {
  local dir="$1"
  mkdir -p "$dir"
  chmod 700 "$dir"
  if [ "$(os_name)" = windows ]; then
    APPDATA="$(cygpath -w "$dir")"
    export APPDATA
  else
    export HOME="$dir"
    mkdir -p "$HOME/Library/Application Support"
  fi
}

# google_home <compte> : dossier d'accès de gwscli pour ce compte. Le compte principal garde le
# HOME normal, les autres ont un dossier isolé (à passer à google_use_home). Code 2 (avec la liste) pour un compte non déclaré.
google_home() {
  local account="$1" list principal root
  list="$(google_accounts)" || return 7
  case "$account" in
    ""|-*|*[!abcdefghijklmnopqrstuvwxyz0123456789-]*) ;;
    *)
      if printf '%s\n' "$list" | grep -qxF -- "$account"; then
        principal="$(google_principal)" || return 7
        if [ "$account" = "$principal" ]; then
          printf '%s\n' "$HOME"
        else
          root="$(google_data_root)" || return 1
          printf '%s/cockpit/google-%s\n' "$root" "$account"
        fi
        return 0
      fi ;;
  esac
  say_err "Compte Google inconnu : « $account ». Comptes déclarés : $(printf '%s' "$list" | tr '\n' ' ')"
  return 2
}
