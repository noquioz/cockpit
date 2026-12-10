#!/usr/bin/env bash
# Installe Cockpit : vérifie macOS et Homebrew (ou Windows, Git Bash et winget), installe git et gh, clone le moteur
# dans ~/Cockpit, puis lance « cockpit setup ». Rien d'autre. À lire avant de lancer.
# Option --sans-setup : s'arrête après le clone (pour un agent qui mène setup lui-même).
set -euo pipefail

DEPOT="${COCKPIT_DEPOT:-noquioz/cockpit}"   # dépôt GitHub du moteur
CIBLE="$HOME/Cockpit"
ok()   { printf '✅ %s\n' "$*"; }
warn() { printf '⚠️  %s\n' "$*"; }
err()  { printf '❌ %s\n' "$*" >&2; }

SANS_SETUP=0
for arg in "$@"; do
  case "$arg" in
    --sans-setup) SANS_SETUP=1 ;;
    *) err "Option inconnue : $arg (seule --sans-setup existe)."; exit 2 ;;
  esac
done

# 1. macOS, ou Windows dans Git Bash (Git for Windows).
case "$(uname)" in
  Darwin) OS=macos ;;
  MINGW*|MSYS*) OS=windows ;;
  *) err "Cockpit s'installe sous macOS, ou sous Windows dans Git Bash (Git for Windows)."; exit 1 ;;
esac

if [ "$OS" = macos ]; then
  # 2. Homebrew : le chercher aussi hors du PATH (Apple Silicon, shell neuf). Jamais installé ici.
  if ! command -v brew >/dev/null 2>&1; then
    for b in ${COCKPIT_BREW_CHEMINS-/opt/homebrew/bin/brew /usr/local/bin/brew}; do
      [ -x "$b" ] && { eval "$("$b" shellenv)"; break; }
    done
  fi
  if ! command -v brew >/dev/null 2>&1; then
    err "Homebrew est absent (https://brew.sh). Installe-le avec cette commande, puis relance Cockpit :"
    echo '/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
    exit 1
  fi
  # 3. git, gh et jq (lu par cockpit setup --questions) : seulement ceux qui manquent.
  for outil in git gh jq; do
    command -v "$outil" >/dev/null 2>&1 || { warn "Installation de ${outil}…"; brew install "$outil"; }
  done
else
  # 2. winget (App Installer) : fourni avec Windows 10 et 11.
  if ! command -v winget >/dev/null 2>&1; then
    err "winget est absent : installe « App Installer » depuis le Microsoft Store, puis relance Cockpit."
    exit 1
  fi
  # 3. gh et jq (git est là, puisque Git Bash l'est) : seulement ceux qui manquent.
  for outil in gh:GitHub.cli jq:jqlang.jq; do
    command -v "${outil%%:*}" >/dev/null 2>&1 && continue
    warn "Installation de ${outil%%:*}…"
    winget install -e --id "${outil#*:}" --accept-source-agreements --accept-package-agreements
  done
  # Dossiers où winget pose ses outils, absents d'un shell ouvert avant l'installation.
  if [ -n "${LOCALAPPDATA:-}" ]; then
    PATH="$PATH:$(cygpath -u "$LOCALAPPDATA")/Microsoft/WinGet/Links"
  fi
  PATH="$PATH:/c/Program Files/GitHub CLI"
fi

# 4. Connexion GitHub, sauf pour un clone d'essai depuis une URL.
if [ -z "${COCKPIT_CLONE_URL:-}" ] && ! gh auth status >/dev/null 2>&1; then
  if [ -t 0 ]; then
    gh auth login
  else
    err "GitHub n'est pas connecté et ce shell n'a pas de terminal. Lance cette commande (elle affiche un code et https://github.com/login/device), puis relance l'installation :"
    echo "gh auth login --web --clipboard --git-protocol https --hostname github.com"
    exit 1
  fi
fi

# 5. Dossier cible : un Cockpit existant est gardé, tout autre dossier est refusé.
if [ -e "$CIBLE" ] && [ ! -x "$CIBLE/bin/cockpit" ]; then
  err "$CIBLE existe et n'est pas un Cockpit. Rien n'a été modifié : déplace ce dossier puis relance."
  exit 1
fi

# 6. Clone.
if [ -x "$CIBLE/bin/cockpit" ]; then
  ok "Cockpit est déjà dans $CIBLE, clone ignoré."
elif [ -n "${COCKPIT_CLONE_URL:-}" ]; then
  git clone -q "$COCKPIT_CLONE_URL" "$CIBLE"
else
  gh repo clone "$DEPOT" "$CIBLE" -- -q
fi

# 7. Le retour arrière est annoncé avant de toucher à quoi que ce soit.
ok "Cockpit est prêt. Si quelque chose se passe mal, cette commande remet ta machine comme avant :"
echo "bash ~/.cockpit-backup/dernier/restaurer.sh"
if [ "$SANS_SETUP" = 1 ]; then
  ok "Cockpit est cloné. Étape suivante : ~/Cockpit/bin/cockpit setup --questions"
  exit 0
fi
exec "$CIBLE/bin/cockpit" setup
