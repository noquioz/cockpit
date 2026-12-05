#!/usr/bin/env bash
# Appel à l'API Coolify. Le token arrive par l'environnement (with-secrets).
# Usage : with-secrets coolify -- coolify.sh [--agir] <METHODE> <chemin> [corps JSON | @fichier.json]
#   ex.  : with-secrets coolify -- coolify.sh GET /servers
set -euo pipefail

LIB="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)/lib"
. "$LIB/common.sh"
. "$LIB/profile.sh"

# --agir : exigé pour les appels qui agissent, même en GET (déploiement, redémarrage…).
act=""
if [ "${1:-}" = --agir ]; then act=1; shift; fi

if [ $# -lt 2 ]; then
  echo "Usage : coolify.sh [--agir] <METHODE> <chemin> [corps JSON | @fichier.json]" >&2
  exit 2
fi

method="$1" path="$2" body="${3:-}"
token="${COOLIFY_TOKEN:-}"
if [ -z "$token" ]; then
  echo "Aucun token Coolify : lance ce script via « with-secrets coolify -- … » (skill secrets)." >&2
  exit 3
fi

# Le chemin est collé après le nom d'hôte : « @autre.hote/… » y enverrait le token.
case "$path" in
  /*) ;;
  *) echo "Le chemin doit commencer par « / » (ex. /servers)." >&2; exit 2 ;;
esac

route="${path%%[?#]*}"
route="${route%/}"
case "$route" in
  /deploy|/enable|/disable|*/start|*/stop|*/restart|*/validate)
    if [ -z "$act" ]; then
      echo "« $route » agit sur l'infrastructure : après accord de l'utilisateur, relance avec --agir en premier." >&2
      exit 2
    fi ;;
esac

# Adresse de l'instance lue dans le profil (services.coolify.url).
base="$(cockpit_setting coolify url)" || exit 7
case "$base" in
  https://*) ;;
  *) echo "services.coolify.url doit commencer par https:// : le token ne part pas en clair." >&2; exit 2 ;;
esac
base="${base%/}"

args=(-sS -g -X "$method" "$base/api/v1${path}"
  -H "Accept: application/json"
  -w '\n%{http_code}\n')
if [ -n "$body" ]; then
  args+=(-H "Content-Type: application/json" --data-binary "$body")
fi

# L'en-tête d'autorisation passe par un descripteur, pas par la ligne de commande.
out="$(curl "${args[@]}" -H @<(printf 'Authorization: Bearer %s\n' "$token"))"
code="$(printf '%s' "$out" | tail -n1)"
printf '%s\n' "$out" | sed '$d'
if [ "$code" -ge 400 ]; then
  echo "HTTP $code" >&2
  exit 1
fi
