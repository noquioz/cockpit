#!/usr/bin/env bash
# Lance brouillon.py avec le bon Python : celui du système sous macOS (il a les certificats TLS),
# celui de winget sous Windows (jamais l'alias du Microsoft Store), en UTF-8.
# Usage : brouillon.sh <arguments de brouillon.py>     brouillon.sh --python : Python retenu
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

python_windows() {
  local p
  if command -v py >/dev/null 2>&1 && py -3 -c '' >/dev/null 2>&1; then
    printf '%s\n' "py -3"
    return 0
  fi
  for p in "$(command -v python 2>/dev/null || true)" \
    "$(cygpath -u "${LOCALAPPDATA:-}" 2>/dev/null || true)"/Programs/Python/Python3*/python.exe \
    "/c/Program Files"/Python3*/python.exe; do
    case "$p" in ""|*/WindowsApps/*) continue ;; esac
    if [ -x "$p" ] && "$p" -c '' >/dev/null 2>&1; then
      printf '%s\n' "$p"
      return 0
    fi
  done
  return 1
}

case "${COCKPIT_OS:-$(uname -s)}" in
  windows|MINGW*|MSYS*|CYGWIN*)
    if ! py="$(python_windows)"; then
      echo "Python absent : lance « winget install -e --id Python.Python.3.13 » ou le setup du skill google." >&2
      exit 3
    fi ;;
  *) py=/usr/bin/python3 ;;
esac

if [ "${1:-}" = --python ]; then
  printf '%s\n' "$py"
  exit 0
fi
export PYTHONUTF8=1 PYTHONIOENCODING=utf-8
if [ "$py" = "py -3" ]; then
  exec py -3 "$here/brouillon.py" "$@"
fi
exec "$py" "$here/brouillon.py" "$@"
