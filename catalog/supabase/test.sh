#!/usr/bin/env bash
# Preuve d'accès : liste des projets (lecture seule). Lancé via : with-secrets supabase -- test.sh
set -euo pipefail
"$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/scripts/supabase.sh" projects list >/dev/null
echo "✅ Supabase"
