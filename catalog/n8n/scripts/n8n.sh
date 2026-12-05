#!/usr/bin/env bash
# CLI officiel n8n (@n8n/cli). La clé arrive par l'environnement (with-secrets).
# Usage : with-secrets n8n -- n8n.sh <commande> [options]   ex. n8n.sh workflow list --format=json
set -euo pipefail

LIB="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)/lib"
. "$LIB/common.sh"
. "$LIB/profile.sh"

if [ -z "${N8N_API_KEY:-}" ]; then
  echo "Aucune clé n8n : lance ce script via « with-secrets n8n -- … » (skill secrets)." >&2
  exit 3
fi
refuse() {
  echo "« $1 » n'est pas autorisé : la clé reste dans le coffre, n'est pas écrite sur disque et ne va qu'à l'instance prévue." >&2
  exit 2
}
case "${1:-}" in
  config|config:*|login|logout|skill|skill:*) refuse "$1" ;;
esac
for arg in "$@"; do
  case "$arg" in
    -u*|-k*|--url|--url=*|--api-key|--api-key=*|--apiKey|--apiKey=*) refuse "${arg%%=*}" ;;
  esac
done
# Adresse lue dans le profil (services.n8n.url) : une variable héritée ne doit pas recevoir la clé.
url="$(cockpit_setting n8n url)" || exit 7
case "$url" in
  https://*) ;;
  *) echo "services.n8n.url doit commencer par https:// : la clé ne part pas en clair." >&2; exit 2 ;;
esac
export N8N_URL="$url"

# CLI et dépendances aux versions verrouillées (package-lock.json), installés une
# fois par version, sans que la clé soit visible des installateurs.
skill="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
version="$(shasum -a 256 "$skill/package-lock.json" | cut -c1-16)"
dir="$HOME/Library/Application Support/cockpit/n8n-cli/$version"
if [ ! -x "$dir/node_modules/.bin/n8n-cli" ]; then
  tmp="$(mktemp -d)"
  cp "$skill/package.json" "$skill/package-lock.json" "$tmp/"
  (cd "$tmp" && env -u N8N_API_KEY npm ci --omit=dev --ignore-scripts --no-audit --no-fund >&2)
  mkdir -p "$(dirname "$dir")"
  rm -rf "$dir"
  mv "$tmp" "$dir"
fi
exec "$dir/node_modules/.bin/n8n-cli" "$@"
