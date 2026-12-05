#!/usr/bin/env bash
# Preuve d'accès : liste des workflows (lecture seule). Lancé via : with-secrets n8n -- test.sh
set -euo pipefail
"$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/scripts/n8n.sh" workflow list --format=id-only >/dev/null
echo "✅ n8n"
