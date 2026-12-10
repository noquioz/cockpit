#!/usr/bin/env bash
# Prépare gwscli pour un compte sur cette machine (macOS ou Windows) : binaire officiel signé,
# client OAuth. Sous Windows, installe aussi Python (pour brouillon.py) s'il manque.
# Usage : with-secrets google -- setup.sh <compte>     compte : un nom de services.google.comptes
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/comptes.sh"

account="${1:-}"
if [ -z "$account" ]; then
  echo "Usage : setup.sh <compte>" >&2
  exit 2
fi
home="$(google_home "$account")" || exit $?
if [ -z "${GOOGLE_CLIENT_ID:-}" ] || [ -z "${GOOGLE_CLIENT_SECRET:-}" ]; then
  echo "Client OAuth absent : lance « with-secrets google -- setup.sh $account » (skill secrets)." >&2
  exit 3
fi

if ! google_bin >/dev/null; then
  tmp="$(mktemp -d)"
  mkdir -p "$HOME/.local/bin"
  if [ "$(os_name)" = windows ]; then
    curl -fsSL -o "$tmp/gwscli.exe" "https://dl.google.com/workspace-cli/windows/gwscli.exe"
    # N'installer que le binaire signé par Google (signature Authenticode valide, éditeur Google LLC).
    signer="$(powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass \
      -File "$(cygpath -w "$here/signataire.ps1")" "$(cygpath -w "$tmp/gwscli.exe")" | tr -d '\r')" || true
    if [ "$signer" != "Google LLC" ]; then
      rm -rf "$tmp"
      echo "gwscli.exe n'est pas signé par Google (${signer:-signature invalide}) : installation annulée." >&2
      exit 1
    fi
    install -m 755 "$tmp/gwscli.exe" "$HOME/.local/bin/gwscli.exe"
  else
    arch=macos_silicon
    [ "$(uname -m)" = arm64 ] || arch=macos_intel
    curl -fsSL -o "$tmp/gwscli" "https://dl.google.com/workspace-cli/$arch/gwscli"
    # N'installer que le binaire signé par Google (chaîne Apple + identifiant d'équipe).
    codesign --verify --strict -R='anchor apple generic and certificate leaf[subject.OU] = "EQHXZ8M8AV"' "$tmp/gwscli"
    install -m 755 "$tmp/gwscli" "$HOME/.local/bin/gwscli"
  fi
  rm -rf "$tmp"
fi
# brouillon.py : Python du système sous macOS, Python de winget sous Windows.
if [ "$(os_name)" = windows ] && ! "$here/brouillon.sh" --python >/dev/null 2>&1; then
  os_pkg_install python
fi

g() { "$here/google.sh" "$account" "$@"; }
# Capturer avant de chercher : « | grep -q » couperait le tube et ferait croire à un compte déconnecté.
state="$(g auth status 2>/dev/null || true)"
case "$state" in
  *Granted*) echo "Compte $account déjà connecté."; exit 0 ;;
esac

# « auth setup » est bloqué dans google.sh : appel direct, sur le dossier du compte.
bin="$(google_bin)"
[ "$home" = "$HOME" ] || google_use_home "$home"
export GWSCLI_TELEMETRY_ENABLED=false
umask 077
client="$(mktemp -d)"
trap 'rm -rf "$client"' EXIT
jq -n '{installed: {client_id: env.GOOGLE_CLIENT_ID, client_secret: env.GOOGLE_CLIENT_SECRET,
  auth_uri: "https://accounts.google.com/o/oauth2/auth", token_uri: "https://oauth2.googleapis.com/token",
  redirect_uris: ["http://localhost"]}}' > "$client/client.json"
printf 'Y\n' | "$bin" auth setup --oauth_client_file="$(os_path_win "$client/client.json")" >/dev/null
"$bin" logging off >/dev/null 2>&1 || true
echo "Client configuré pour $account. Connexion (5 minutes pour valider) :"
echo "  $here/google.sh $account auth login gmail calendar drive docs sheets slides tasks people"
