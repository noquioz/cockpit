#!/usr/bin/env bash
# Appel à l'API Bexio. Les tokens arrivent par l'environnement (with-secrets).
# Usage : with-secrets bexio -- bexio.sh <compte> <METHODE> <chemin> [corps JSON | @fichier.json]
#   compte : nom déclaré dans profile/secrets/bexio.env, token dans BEXIO_TOKEN_<COMPTE>
#            (majuscules, tirets en « _ »), ex. societe-a → BEXIO_TOKEN_SOCIETE_A
#   ex.    : with-secrets bexio -- bexio.sh societe-a GET /2.0/kb_offer/62
set -euo pipefail

if [ $# -lt 3 ]; then
  echo "Usage : bexio.sh <compte> <METHODE> <chemin> [corps JSON | @fichier.json]" >&2
  exit 2
fi

account="$1" method="$2" path="$3" body="${4:-}"

# Comptes déclarés : variables BEXIO_TOKEN_* présentes, en minuscules avec des tirets.
declared="$(compgen -v BEXIO_TOKEN_ | sed 's/^BEXIO_TOKEN_//' | tr 'A-Z_' 'a-z-' | tr '\n' ' ' || true)"
declared="${declared% }"
if [ -z "$declared" ]; then
  echo "Aucun token Bexio : lance ce script via « with-secrets bexio -- … » (skill secrets)." >&2
  exit 3
fi

token=""
case "$account" in
  ""|-*|*-|*[!abcdefghijklmnopqrstuvwxyz0123456789-]*) ;;
  *)
    var="BEXIO_TOKEN_$(printf '%s' "$account" | tr 'a-z-' 'A-Z_')"
    token="${!var:-}" ;;
esac
if [ -z "$token" ]; then
  echo "Compte inconnu : « $account ». Comptes déclarés : $declared." >&2
  exit 2
fi

# Le chemin est collé après le nom d'hôte : « @autre.hote/… » y enverrait le token.
case "$path" in
  /*) ;;
  *) echo "Le chemin doit commencer par « / » (ex. /2.0/contact)." >&2; exit 2 ;;
esac

args=(-sS -g -X "$method" "https://api.bexio.com${path}"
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
