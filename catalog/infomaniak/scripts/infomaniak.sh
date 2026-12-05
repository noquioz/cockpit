#!/usr/bin/env bash
# Appel à l'API Infomaniak. Le token arrive par l'environnement (with-secrets).
# Usage : with-secrets infomaniak -- infomaniak.sh <METHODE> <chemin> [corps JSON | @fichier.json]
#   ex.  : with-secrets infomaniak -- infomaniak.sh GET /2/profile
set -euo pipefail

if [ $# -lt 2 ]; then
  echo "Usage : infomaniak.sh <METHODE> <chemin> [corps JSON | @fichier.json]" >&2
  exit 2
fi

method="$1" path="$2" body="${3:-}"
token="${INFOMANIAK_TOKEN:-}"
if [ -z "$token" ]; then
  echo "Aucun token Infomaniak : lance ce script via « with-secrets infomaniak -- … » (skill secrets)." >&2
  exit 3
fi

# Le chemin est collé après le nom d'hôte : « @autre.hote/… » y enverrait le token.
case "$path" in
  /*) ;;
  *) echo "Le chemin doit commencer par « / » (ex. /2/profile)." >&2; exit 2 ;;
esac

args=(-sS -g -X "$method" "https://api.infomaniak.com${path}"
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
