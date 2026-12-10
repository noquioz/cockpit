#!/usr/bin/env bash
# CLI officiel Supabase. Le token arrive par l'environnement (with-secrets).
# Usage : with-secrets supabase -- supabase.sh <commande> [options]
set -euo pipefail

# Version fixée ; empreintes SHA-256 des archives officielles (checksums.txt de la release).
VERSION=3.4.0
SHA_ARM64=630cf3f52821c33ed6023e7f395e1deaf5cc07c0a88b7e1aaf25966c1fca996d
SHA_AMD64=1b15b8d81593b164bd5eedb97a8e6001c32c7a90c09ff5b45a24402bc71ed367
SHA_WIN_ARM64=258666cc8b5f3094245c608e426cd6cacd1a9d9ab0b618a8776bddef649dbfe2
SHA_WIN_AMD64=ea1c0bb01ae323e1b30443aa303c431f1bf76506d37b812d67ce889f9beb5fc5

. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)/lib/common.sh"
dir="$COCKPIT_STATE_DIR/supabase-cli/$VERSION"
exe=supabase
[ "$(os_name)" != windows ] || exe=supabase.exe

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
if [ ! -x "$dir/$exe" ]; then
  if [ "$(os_name)" = windows ]; then
    system=windows arch=amd64 sha="$SHA_WIN_AMD64"
    case "$(uname -m)" in arm64|aarch64) arch=arm64 sha="$SHA_WIN_ARM64" ;; esac
  else
    system=darwin arch=amd64 sha="$SHA_AMD64"
    if [ "$(uname -m)" = arm64 ]; then arch=arm64 sha="$SHA_ARM64"; fi
  fi
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  env -u SUPABASE_ACCESS_TOKEN curl -fsSL -o "$tmp/cli.tar.gz" \
    "https://github.com/supabase/cli/releases/download/v$VERSION/supabase_${VERSION}_${system}_$arch.tar.gz"
  if [ "$(os_sha256 "$tmp/cli.tar.gz")" != "$sha" ]; then
    echo "Archive Supabase refusée : empreinte différente de celle attendue." >&2
    exit 1
  fi
  tar -xzf "$tmp/cli.tar.gz" -C "$tmp" "$exe"
  mkdir -p "$dir"
  install -m 755 "$tmp/$exe" "$dir/$exe"
  rm -rf "$tmp"
  trap - EXIT
fi

unset SUPABASE_PROFILE
exec "$dir/$exe" "$@"
