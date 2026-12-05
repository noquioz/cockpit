#!/usr/bin/env bash
# Preuve d'accès : liste des serveurs (lecture seule). Lancé via : with-secrets coolify -- test.sh
set -euo pipefail
"$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/scripts/coolify.sh" GET /servers >/dev/null
echo "✅ Coolify"
