#!/usr/bin/env bash
# Preuve d'accès : lecture du profil société de chaque compte déclaré (variables BEXIO_TOKEN_*).
# Lancé via : with-secrets bexio -- test.sh
set -euo pipefail
B="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/scripts/bexio.sh"
accounts="$(compgen -v BEXIO_TOKEN_ | sed 's/^BEXIO_TOKEN_//' | tr 'A-Z_' 'a-z-' || true)"
if [ -z "$accounts" ]; then
  echo "❌ Bexio : aucun compte déclaré (lance ce test via « with-secrets bexio -- … »)." >&2
  exit 1
fi
status=0
for account in $accounts; do
  if "$B" "$account" GET /2.0/company_profile >/dev/null; then
    echo "✅ Bexio $account"
  else
    echo "❌ Bexio $account" >&2
    status=1
  fi
done
exit "$status"
