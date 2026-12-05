#!/usr/bin/env bash
# CLI officiel Supabase. Le token arrive par l'environnement (with-secrets).
# Usage : with-secrets supabase -- supabase.sh <commande> [options]
set -euo pipefail

# Version fixée ; empreintes SHA-256 des archives officielles (checksums.txt de la release).
VERSION=3.4.0
SHA_ARM64=630cf3f52821c33ed6023e7f395e1deaf5cc07c0a88b7e1aaf25966c1fca996d
SHA_AMD64=1b15b8d81593b164bd5eedb97a8e6001c32c7a90c09ff5b45a24402bc71ed367
dir="$HOME/Library/Application Support/cockpit/supabase-cli/$VERSION"

if [ $# -lt 1 ]; then
  echo "Usage : supabase.sh <commande> [options]" >&2
  exit 2
fi
if [ -z "${SUPABASE_ACCESS_TOKEN:-}" ]; then
  echo "Aucun token Supabase : lance ce script via « with-secrets supabase -- … » (skill secrets)." >&2
  exit 3
fi
# login/logout écrivent ou effacent un token sur le disque ; --debug et --log-level peuvent
# l'afficher ; --profile peut l'envoyer à une autre adresse.
for arg in "$@"; do
  case "$arg" in
    login|logout|--debug|--debug=*|--token|--token=*|--profile|--profile=*|--log-level|--log-level=*)
      echo "« $arg » est interdit : le token vient du coffre, il ne doit être ni stocké, ni affiché, ni envoyé ailleurs." >&2
      exit 2 ;;
  esac
done
# Commandes qui affichent les clés ou mots de passe d'un projet : ils finiraient dans la conversation.
words=" "
for arg in "$@"; do
  case "$arg" in -*) ;; *) words="$words$arg " ;; esac
done
case "$words" in
  *" api-keys "*|*" secrets "*" list "*|*" secrets list "*|*" branches get "*|*" branches "*" get "*)
    echo "Cette commande affiche des secrets du projet : à consulter dans le tableau de bord Supabase." >&2
    exit 2 ;;
esac

# Installée au premier appel, sans que le token soit visible du téléchargement.
if [ ! -x "$dir/supabase" ]; then
  arch=amd64 sha="$SHA_AMD64"
  if [ "$(uname -m)" = arm64 ]; then arch=arm64 sha="$SHA_ARM64"; fi
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  env -u SUPABASE_ACCESS_TOKEN curl -fsSL -o "$tmp/cli.tar.gz" \
    "https://github.com/supabase/cli/releases/download/v$VERSION/supabase_${VERSION}_darwin_$arch.tar.gz"
  if [ "$(shasum -a 256 "$tmp/cli.tar.gz" | cut -d' ' -f1)" != "$sha" ]; then
    echo "Archive Supabase refusée : empreinte différente de celle attendue." >&2
    exit 1
  fi
  tar -xzf "$tmp/cli.tar.gz" -C "$tmp" supabase
  mkdir -p "$dir"
  install -m 755 "$tmp/supabase" "$dir/supabase"
  rm -rf "$tmp"
  trap - EXIT
fi

unset SUPABASE_PROFILE
exec "$dir/supabase" "$@"
