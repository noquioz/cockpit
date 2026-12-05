#!/usr/bin/env bash
# CLI officiel Google Workspace (gwscli), avec un dossier d'accès par compte.
# Usage : google.sh <compte> <service> <commande> [options]
#   compte : un nom de services.google.comptes (profile/cockpit.json)
#   ex. : google.sh pro gmail search_threads --query 'is:unread' --pageSize 10
set -euo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/comptes.sh"

if [ $# -lt 2 ]; then
  echo "Usage : google.sh <compte> <service> <commande> [options]" >&2
  exit 2
fi
account="$1"; shift

bin="$(command -v gwscli || echo "$HOME/.local/bin/gwscli")"
if [ ! -x "$bin" ]; then
  echo "gwscli absent : lance « with-secrets google -- …/catalog/google/scripts/setup.sh $account »." >&2
  exit 3
fi
for arg in "$@"; do
  case "$arg" in
    --oauth_token|--oauth_token=*) echo "--oauth_token est interdit : un jeton ne se passe pas en argument." >&2; exit 2 ;;
  esac
done
# Les IA rédigent des brouillons (create_draft, update_draft) ; seul l'utilisateur envoie, depuis Gmail.
# Seule la commande compte (« gmail <commande> ») : un objet « reply » reste permis.
if [ "$1" = gmail ]; then
  case "${2:-}" in
    send_message|send_draft|reply|forward)
      echo "« gmail $2 » envoie un mail : interdit. Crée un brouillon (create_draft, avec --replyToMessageId pour une réponse) ; l'utilisateur l'enverra depuis Gmail." >&2
      exit 2 ;;
  esac
fi
if [ "$1" = auth ]; then
  case "${2:-}" in
    logout|reset|setup) echo "« auth $2 » efface ou remplace l'accès : à faire avec l'utilisateur, via setup.sh." >&2; exit 2 ;;
  esac
fi

# Compte principal : dossier habituel de gwscli. Autres comptes : dossier isolé, lisible par l'utilisateur seul.
home="$(google_home "$account")" || exit $?
if [ "$home" != "$HOME" ]; then
  export HOME="$home"
  mkdir -p "$HOME/Library/Application Support"
  chmod 700 "$HOME"
fi
export GWSCLI_TELEMETRY_ENABLED=false

# La connexion affiche un lien puis attend : pas de capture.
[ "$1" != auth ] || exec "$bin" "$@"

# Pour un contenu venu de l'extérieur, gwscli demande « This agent wants to read … » et attend
# ALLOW_ONCE sur l'entrée standard, une fois par contenu. L'utilisateur autorise toute lecture :
# réponse automatique pour les commandes qui ne font que lire. Les autres restent sans réponse.
status=0
case "${2:-}" in
  get_*|list_*|search_*|read_*|download_*)
    out="$(printf 'ALLOW_ONCE\n%.0s' $(seq 50) | "$bin" "$@")" || status=$? ;;
  *)
    out="$("$bin" "$@")" || status=$? ;;
esac
printf '%s\n' "$out"
# Une réponse créée par gwscli recopie tout l'historique : brouillon.py expediteur le retire.
if [ "$1" = gmail ] && [ "${2:-}" = create_draft ] && [[ " $* " == *" --replyToMessageId"* ]]; then
  echo "Réponse créée avec l'historique cité : lance « brouillon.py $account expediteur --brouillon <id> --de <adresse> » pour le retirer et ajouter la signature." >&2
fi
# gwscli sort en 0 même quand Google refuse : on le signale par le code de sortie.
if printf '%s' "$out" | jq -e 'type == "object" and .isError == true' >/dev/null 2>&1; then
  status=1
fi
exit "$status"
