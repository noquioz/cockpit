#!/usr/bin/env bats
load helpers

# Windows sans mode développeur : ln -s natif refusé, jonction pour les dossiers (cmd mklink /J
# simulé par un lien), copie pour les fichiers.
setup() {
  setup_sandbox
  use_os windows
  add_skill alpha
  add_profile
  stub claude 'exit 0'
  GENERATED="$LOCALAPPDATA/cockpit/AGENTS.md"
  stub ln '[ -z "${MSYS:-}" ] || exit 1; exec /bin/ln "$@"'
  stub cmd '
echo "cmd $*" >> "$STUB_LOG"
unix() { local p="${1#C:\\fake\\}"; printf "%s\n" "$p"; }
case "$2" in
  mklink) /bin/ln -s "$(unix "$5")" "$(unix "$4")" ;;
  rmdir) rm "$(unix "$3")" ;;
  *) exit 1 ;;
esac'
}

@test "windows sans symlink : jonction pour les skills, copie pour les instructions" {
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  grep -qE "cmd /+c mklink /+J" "$STUB_LOG"
  [ "$(readlink "$HOME/.claude/skills/alpha")" = "$COCKPIT_ROOT/skills/alpha" ]
  [ ! -L "$HOME/.claude/CLAUDE.md" ]
  cmp -s "$HOME/.claude/CLAUDE.md" "$GENERATED"
  cmp -s "$HOME/.codex/AGENTS.md" "$GENERATED"
}

@test "windows : un second link ne sauvegarde pas sa propre copie" {
  "$COCKPIT" link
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" != *"Sauvegardé"* ]]
}

@test "windows : instructions changées, la copie suit sans sauvegarde" {
  "$COCKPIT" link
  echo "nouvelle règle" >> "$COCKPIT_ROOT/profile/instructions.md"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  grep -q "nouvelle règle" "$HOME/.claude/CLAUDE.md"
  [[ "$output" != *"Sauvegardé"* ]]
}

@test "windows : une copie éditée à la main est sauvegardée puis remplacée" {
  "$COCKPIT" link
  echo "ajout manuel" >> "$HOME/.claude/CLAUDE.md"
  echo "nouvelle règle" >> "$COCKPIT_ROOT/profile/instructions.md"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" == *"Sauvegardé"* ]]
  cmp -s "$HOME/.claude/CLAUDE.md" "$GENERATED"
  grep -rq "ajout manuel" "$HOME/.cockpit-backup"
}

@test "windows : doctor considère les copies et jonctions comme liées" {
  "$COCKPIT" link
  run "$COCKPIT" doctor
  [[ "$output" == *"Liens des skills et des instructions"* ]]
  [[ "$output" != *"Liens manquants"* ]]
}

@test "windows : une copie intacte capturée par un instantané n'est pas prise pour d'anciennes instructions" {
  stub schtasks 'exit 0'
  stub_powershell
  "$COCKPIT" link >/dev/null 2>&1
  "$COCKPIT" backup >/dev/null 2>&1
  ls "$HOME"/.cockpit-backup/*/fichiers"$HOME"/.claude/CLAUDE.md
  run "$COCKPIT" doctor
  [[ "$output" != *"Instructions précédentes"* ]]
}

@test "windows : une copie éditée à la main reste signalée comme instructions à reprendre" {
  stub schtasks 'exit 0'
  stub_powershell
  "$COCKPIT" link >/dev/null 2>&1
  printf 'ma règle à moi\n' >> "$HOME/.claude/CLAUDE.md"
  "$COCKPIT" backup >/dev/null 2>&1
  run "$COCKPIT" doctor
  [[ "$output" == *"Instructions précédentes"* ]]
}

@test "windows : un skill désactivé est retiré par rmdir, sans toucher au skill" {
  "$COCKPIT" link
  rm -rf "$COCKPIT_ROOT/skills/alpha"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.claude/skills/alpha" ] && [ ! -L "$HOME/.claude/skills/alpha" ]
}

@test "windows : symlinks natifs utilisés quand ils sont permis" {
  stub ln 'exec /bin/ln "$@"'
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ "$(readlink "$HOME/.claude/CLAUDE.md")" = "$GENERATED" ]
  ! grep -q mklink "$STUB_LOG" || false
}

@test "instructions : base, puis fichier du système, puis profil" {
  printf '# Windows\n' > "$COCKPIT_ROOT/instructions/windows.md"
  printf '# macOS\n' > "$COCKPIT_ROOT/instructions/macos.md"
  printf '# Profil\n' > "$COCKPIT_ROOT/profile/instructions.md"
  "$COCKPIT" link
  [ "$(grep '^# ' "$GENERATED" | tr '\n' '|')" = "# Base|# Windows|# Profil|" ]
}

@test "catalogue : un skill réservé à macOS n'est pas lié sous Windows, et c'est dit" {
  add_catalog_skill solo
  add_catalog_skill partout
  printf '[{"id":"solo","os":["macos"]},{"id":"partout"}]\n' > "$COCKPIT_ROOT/catalog/index.json"
  enable_skills solo partout
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" == *"Skill solo non disponible sous Windows"* ]]
  [ ! -e "$HOME/.claude/skills/solo" ]
  [ -e "$HOME/.claude/skills/partout" ]
  run "$COCKPIT" doctor
  [[ "$output" == *"Skill solo non disponible sous Windows"* ]]
  [[ "$output" != *"Liens manquants"* ]]
}

@test "catalogue : le même skill est lié sous macOS" {
  export COCKPIT_OS=macos
  add_catalog_skill solo
  printf '[{"id":"solo","os":["macos"]}]\n' > "$COCKPIT_ROOT/catalog/index.json"
  enable_skills solo
  "$COCKPIT" link
  [ -L "$HOME/.claude/skills/solo" ]
}
