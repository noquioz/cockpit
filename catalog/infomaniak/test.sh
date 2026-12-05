#!/usr/bin/env bash
# Preuve d'accès : lecture du profil (lecture seule). Lancé via : with-secrets infomaniak -- test.sh
set -euo pipefail
"$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/scripts/infomaniak.sh" GET /2/profile >/dev/null
echo "✅ Infomaniak"
