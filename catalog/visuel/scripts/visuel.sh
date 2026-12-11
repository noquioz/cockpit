#!/usr/bin/env bash
# Lance rendre.py avec le Python 3 de la machine (sous Windows, jamais l'alias du Microsoft Store).
# Usage : visuel.sh <gabarit> <données.json | -> [--cible t3|navigateur] [--ouvrir] [--sortie <fichier>]
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PYTHONUTF8=1 PYTHONIOENCODING=utf-8 PYTHONDONTWRITEBYTECODE=1

case "${COCKPIT_OS:-$(uname -s)}" in
  windows|MINGW*|MSYS*|CYGWIN*)
    if command -v py >/dev/null 2>&1 && py -3 -c '' >/dev/null 2>&1; then
      exec py -3 "$here/rendre.py" "$@"
    fi
    candidates="python python3" ;;
  *) candidates="python3 /usr/bin/python3" ;;
esac

for c in $candidates; do
  p="$(command -v "$c" 2>/dev/null || true)"
  case "$p" in ""|*/WindowsApps/*) continue ;; esac
  if "$p" -c 'import sys; sys.exit(sys.version_info < (3, 8))' >/dev/null 2>&1; then
    exec "$p" "$here/rendre.py" "$@"
  fi
done

echo "Python 3 introuvable : le skill visuel en a besoin. Réponds en texte, et propose d'installer Python 3." >&2
exit 3
