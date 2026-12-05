#!/usr/bin/env bash
# Preuve d'accès : lecture des libellés Gmail (aucun contenu de mail) du compte principal
# (services.google.principal), ou de chaque compte déclaré s'il n'y a pas de compte principal.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/scripts/comptes.sh"
accounts="$(google_principal)" || exit 7
[ -n "$accounts" ] || accounts="$(google_accounts)" || exit 7
status=0
for account in $accounts; do
  if "$here/scripts/google.sh" "$account" gmail list_labels >/dev/null; then
    echo "✅ Google $account"
  else
    echo "❌ Google $account" >&2
    status=1
  fi
done
exit "$status"
