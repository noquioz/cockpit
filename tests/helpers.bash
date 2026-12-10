# Aides communes aux tests bats de Cockpit.
REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
COCKPIT="$REPO/bin/cockpit"

# HOME temporaire (avec un espace), racine Cockpit factice, PATH préfixé par des stubs.
setup_sandbox() {
  # Les tests peuvent eux-mêmes tourner dans un agent en bac à sable.
  unset CODEX_SANDBOX CODEX_SANDBOX_NETWORK_DISABLED
  export HOME="$BATS_TEST_TMPDIR/home dir"
  export COCKPIT_ROOT="$BATS_TEST_TMPDIR/cockpit root"
  export COCKPIT_MACHINE="testmac"
  STUBS="$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$HOME/.claude/skills" "$HOME/.codex/skills" "$COCKPIT_ROOT/skills" "$COCKPIT_ROOT/instructions" "$STUBS"
  printf '# Base\n' > "$COCKPIT_ROOT/instructions/base.md"
  export PATH="$STUBS:$PATH"
  # Dossiers de Homebrew ajoutés au PATH par lib/common.sh : aucun dans les tests, pour que les
  # PATH réduits restent réduits (outils du vrai Homebrew jamais trouvés).
  export COCKPIT_BREW_PATH=""
  # Système simulé : macOS par défaut, quel que soit l'OS qui lance les tests (use_os windows).
  export COCKPIT_OS=macos
  export STUB_LOG="$BATS_TEST_TMPDIR/stub.log"
  : > "$STUB_LOG"
}

# use_os windows : simule Windows (Git Bash). Dossiers d'état sous un LOCALAPPDATA du bac à
# sable, nom de machine Windows, cygpath factice (-u : identité, -w : C:\fake\<chemin>).
use_os() {
  export COCKPIT_OS="$1"
  if [ "$1" = windows ]; then
    export LOCALAPPDATA="$BATS_TEST_TMPDIR/AppData/Local"
    export COMPUTERNAME=DESKTOP-AB12CD
    export COCKPIT_WIN_TOOL_PATH=""
    mkdir -p "$LOCALAPPDATA"
    stub cygpath 'if [ "$1" = -w ]; then printf "%s%s\n" "C:\\fake\\" "$2"; else printf "%s\n" "$2"; fi'
  fi
}

# stub_powershell : powershell.exe factice. Les arguments sont journalisés dans $STUB_LOG, jamais
# l'entrée standard. credman.ps1 range chaque cible dans un fichier de $BATS_TEST_TMPDIR/credman,
# dialog.ps1 répond $STUB_DIALOG (« Tvaleur », « L » ou « C »), les autres scripts réussissent.
stub_powershell() {
  stub powershell.exe '
echo "powershell $*" >> "$STUB_LOG"
while [ $# -gt 0 ] && [ "$1" != -File ]; do shift; done
script="$(basename "${2//\\//}")"; shift 2
d="$BATS_TEST_TMPDIR/credman"; mkdir -p "$d"
case "$script" in
  credman.ps1)
    f="$d/$(printf "%s" "$2" | tr ":/" "__")"
    case "$1" in
      put) v="$(cat; printf x)"; v="${v%x}"; [ -n "$v" ] || exit 1; printf "%s" "$v" > "$f" ;;
      get) [ -f "$f" ] || exit 3; cat "$f" ;;
      has) [ -f "$f" ] || exit 3 ;;
      del) [ -f "$f" ] || exit 3; rm -f "$f" ;;
    esac ;;
  dialog.ps1) printf "%s" "${STUB_DIALOG:-C}" ;;
esac
exit 0'
}

# add_skill <nom> : crée un skill minimal dans la racine factice.
add_skill() {
  mkdir -p "$COCKPIT_ROOT/skills/$1"
  printf -- '---\nname: %s\ndescription: test\n---\n' "$1" > "$COCKPIT_ROOT/skills/$1/SKILL.md"
}

# add_catalog_skill <nom> : crée un skill minimal dans le catalogue de la racine factice.
add_catalog_skill() {
  mkdir -p "$COCKPIT_ROOT/catalog/$1"
  printf -- '---\nname: %s\ndescription: test\n---\n' "$1" > "$COCKPIT_ROOT/catalog/$1/SKILL.md"
}

# enable_skills <nom…> : skills du catalogue activés dans le profil factice.
enable_skills() {
  local f="$COCKPIT_ROOT/profile/cockpit.json"
  jq '.skills = $ARGS.positional' "$f" --args "$@" > "$f.tmp"
  mv "$f.tmp" "$f"
}

# stub <commande> <corps du script> : remplace une commande externe.
stub() {
  printf '#!/usr/bin/env bash\n%s\n' "$2" > "$STUBS/$1"
  chmod +x "$STUBS/$1"
}

# Fait de la racine factice un dépôt Git propre.
init_git_root() {
  git -C "$COCKPIT_ROOT" init -q -b main
  git -C "$COCKPIT_ROOT" -c user.email=t@t -c user.name=t add -A
  git -C "$COCKPIT_ROOT" -c user.email=t@t -c user.name=t commit -qm init
}

# Charge les bibliothèques de Cockpit dans le shell du test.
load_libs() {
  . "$REPO/lib/common.sh"
  for f in "$REPO"/lib/*.sh; do . "$f"; done
}

# Lance une fonction des bibliothèques avec set -euo pipefail, comme bin/cockpit.
run_strict() {
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done; "$@"' "$REPO" "$@"
}

# add_profile [type] : crée $COCKPIT_ROOT/profile à partir du modèle, fournisseur = type (proton par défaut).
add_profile() {
  mkdir -p "$COCKPIT_ROOT/profile"
  cp -R "$REPO/templates/profile/." "$COCKPIT_ROOT/profile/"
  jq --arg t "${1:-proton}" '.provider.type = $t | .provider.vault = "Cockpit"' \
    "$COCKPIT_ROOT/profile/cockpit.json" > "$COCKPIT_ROOT/profile/cockpit.json.tmp"
  mv "$COCKPIT_ROOT/profile/cockpit.json.tmp" "$COCKPIT_ROOT/profile/cockpit.json"
}

# init_git_profile : fait du profil factice un dépôt git distinct, poussé sur un dépôt nu
# local ($PORIGIN) et suivi par sa branche main. Le moteur doit ignorer /profile/.
init_git_profile() {
  local p="$COCKPIT_ROOT/profile"
  PORIGIN="$BATS_TEST_TMPDIR/profil.git"
  git -C "$p" init -q -b main
  git -C "$p" -c user.email=t@t -c user.name=t add -A
  git -C "$p" -c user.email=t@t -c user.name=t commit -qm init
  git clone -q --bare "$p" "$PORIGIN"
  git -C "$p" remote add origin "$PORIGIN"
  git -C "$p" fetch -q origin
  git -C "$p" branch -q -u origin/main
}

# set_setting <service> <clé> <valeur> : réglage services.<service>.<clé> du profil factice.
set_setting() {
  local f="$COCKPIT_ROOT/profile/cockpit.json"
  jq --arg s "$1" --arg k "$2" --arg v "$3" '.services[$s][$k] = $v' "$f" > "$f.tmp"
  mv "$f.tmp" "$f"
}

# assert_no_personal_data <chemin> : aucun motif personnel du profil (profile/neutralite.txt,
# ou COCKPIT_NEUTRALITE) dans le chemin. Réussit si le fichier de motifs n'existe pas.
assert_no_personal_data() {
  local file="${COCKPIT_NEUTRALITE:-$REPO/profile/neutralite.txt}" re hits
  [ -f "$file" ] || return 0
  re="$(. "$REPO/lib/common.sh"; . "$REPO/lib/scan.sh"; neutral_regex "$file")" || return 0
  hits="$(grep -rniE "$re" "$1" || true)"
  if [ -n "$hits" ]; then
    printf '%s\n' "$hits"
    return 1
  fi
}

# oublier_instantanes : retire les instantanés du bac à sable et leurs références git dans le
# moteur et le profil factices.
oublier_instantanes() {
  local r ref
  rm -rf "$HOME/.cockpit-backup"
  for r in "$COCKPIT_ROOT/profile" "$COCKPIT_ROOT"; do
    git -C "$r" rev-parse --git-dir >/dev/null 2>&1 || continue
    git -C "$r" for-each-ref --format='%(refname)' refs/cockpit | while IFS= read -r ref; do
      git -C "$r" update-ref -d "$ref"
    done
  done
}
