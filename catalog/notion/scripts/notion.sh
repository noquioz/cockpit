#!/usr/bin/env bash
# CLI officiel Notion (ntn). Le jeton arrive par l'environnement (with-secrets).
# Usage : with-secrets notion -- notion.sh [--depuis-stdin] <commande> [options]
#   ex. : notion.sh api v1/search query=devis
set -euo pipefail

. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)/lib/common.sh"

VERSION=v0.23.31
# Sous Windows, pas de signature vérifiable par codesign : empreinte SHA-256 de l'archive.
SHA_WIN_X86_64=14e95e49f707334a5846a14e7450e4f7df2f1ca51bddc23547ff72415bbb5f3c
dir="$COCKPIT_STATE_DIR/ntn/$VERSION"
bin="$dir/ntn"
[ "$(os_name)" != windows ] || bin="$dir/ntn.exe"

from_stdin=""
if [ "${1:-}" = --depuis-stdin ]; then from_stdin=1; shift; fi

if [ -z "${NOTION_API_TOKEN:-}" ]; then
  echo "Aucun jeton Notion : lance ce script via « with-secrets notion -- … » (skill secrets)." >&2
  exit 3
fi
refuse() {
  echo "« $1 » n'est pas autorisé : le jeton reste dans le coffre, n'est pas affiché et ne va qu'à Notion." >&2
  exit 2
}
# Liste fermée : « auth token » afficherait le jeton, « update » remplacerait le binaire vérifié.
case "${1:-}" in
  api|datasources|files|pages|whoami|doctor|help|--help|--version) ;;
  *) refuse "${1:-commande vide}" ;;
esac
shopt -s nocasematch
for arg in "$@"; do
  case "$arg" in
    --env|--env=*|--workers-config-file|--workers-config-file=*) refuse "${arg%%=*}" ;;
    authorization:*|host:*) refuse "${arg%%:*}:" ;;
  esac
done
shopt -u nocasematch

# Une variable héritée ne doit pas envoyer le jeton ailleurs ; rien d'écrit dans le trousseau.
unset NOTION_ENV NOTION_BASE_URL NOTION_API_BASE_URL NOTION_WORKSPACE_ID NOTION_WORKERS_CONFIG_FILE
export NOTION_KEYRING=0
export NOTION_HOME="$COCKPIT_STATE_DIR/notion"

# Version fixée, installée au premier appel ; seul le binaire signé par Notion est gardé.
if [ ! -x "$bin" ] && [ "$(os_name)" = windows ]; then
  # Windows sur ARM lance aussi les binaires x86_64.
  target=x86_64-pc-windows-msvc
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  env -u NOTION_API_TOKEN curl -fsSL -o "$tmp/ntn.zip" "https://ntn.dev/releases/$VERSION/ntn-$target.zip"
  if [ "$(os_sha256 "$tmp/ntn.zip")" != "$SHA_WIN_X86_64" ]; then
    echo "Archive ntn refusée : empreinte différente de celle attendue." >&2
    exit 1
  fi
  unzip -o -q "$tmp/ntn.zip" "ntn-$target/ntn.exe" -d "$tmp"
  mkdir -p "$dir"
  install -m 755 "$tmp/ntn-$target/ntn.exe" "$bin"
  rm -rf "$tmp"
  trap - EXIT
fi
if [ ! -x "$bin" ]; then
  target=aarch64-apple-darwin
  [ "$(uname -m)" = arm64 ] || target=x86_64-apple-darwin
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  env -u NOTION_API_TOKEN curl -fsSL -o "$tmp/ntn.tar.gz" "https://ntn.dev/releases/$VERSION/ntn-$target.tar.gz"
  tar -xzf "$tmp/ntn.tar.gz" -C "$tmp" "./ntn-$target/ntn" 2>/dev/null || tar -xzf "$tmp/ntn.tar.gz" -C "$tmp" "ntn-$target/ntn"
  codesign --verify --strict -R='anchor apple generic and certificate leaf[subject.OU] = "LBQJ96FQ8D"' "$tmp/ntn-$target/ntn"
  mkdir -p "$dir"
  install -m 755 "$tmp/ntn-$target/ntn" "$dir/ntn"
  rm -rf "$tmp"
  trap - EXIT
fi

# Sans entrée explicite, « ntn api » attendrait indéfiniment l'entrée standard d'un agent.
[ -n "$from_stdin" ] || exec "$bin" "$@" </dev/null
exec "$bin" "$@"
