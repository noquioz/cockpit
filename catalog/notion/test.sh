#!/usr/bin/env bash
# Preuve d'accès : lecture du compte lié au jeton, sans afficher de contenu.
set -euo pipefail
if "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/scripts/notion.sh" api v1/users/me >/dev/null; then
  echo "✅ Notion"
else
  echo "❌ Notion" >&2
  exit 1
fi
