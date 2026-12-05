#!/usr/bin/env bash
# Prépare gwscli pour un compte sur ce Mac : binaire officiel signé, client OAuth.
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

if ! command -v gwscli >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/gwscli" ]; then
  arch=macos_silicon
  [ "$(uname -m)" = arm64 ] || arch=macos_intel
  tmp="$(mktemp -d)"
  curl -fsSL -o "$tmp/gwscli" "https://dl.google.com/workspace-cli/$arch/gwscli"
  # N'installer que le binaire signé par Google (chaîne Apple + identifiant d'équipe).
  codesign --verify --strict -R='anchor apple generic and certificate leaf[subject.OU] = "EQHXZ8M8AV"' "$tmp/gwscli"
  mkdir -p "$HOME/.local/bin"
  install -m 755 "$tmp/gwscli" "$HOME/.local/bin/gwscli"
  rm -rf "$tmp"
fi

g() { "$here/google.sh" "$account" "$@"; }
# Capturer avant de chercher : « | grep -q » couperait le tube et ferait croire à un compte déconnecté.
state="$(g auth status 2>/dev/null || true)"
case "$state" in
  *Granted*) echo "Compte $account déjà connecté."; exit 0 ;;
esac

# « auth setup » est bloqué dans google.sh : appel direct, sur le dossier du compte.
bin="$(command -v gwscli || echo "$HOME/.local/bin/gwscli")"
if [ "$home" != "$HOME" ]; then
  export HOME="$home"
  mkdir -p "$HOME/Library/Application Support"
fi
export GWSCLI_TELEMETRY_ENABLED=false
umask 077
client="$(mktemp -d)"
trap 'rm -rf "$client"' EXIT
jq -n '{installed: {client_id: env.GOOGLE_CLIENT_ID, client_secret: env.GOOGLE_CLIENT_SECRET,
  auth_uri: "https://accounts.google.com/o/oauth2/auth", token_uri: "https://oauth2.googleapis.com/token",
  redirect_uris: ["http://localhost"]}}' > "$client/client.json"
printf 'Y\n' | "$bin" auth setup --oauth_client_file="$client/client.json" >/dev/null
"$bin" logging off >/dev/null 2>&1 || true
echo "Client configuré pour $account. Connexion (5 minutes pour valider) :"
echo "  $here/google.sh $account auth login gmail calendar drive docs sheets slides tasks people"
