#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  add_skill secrets
  add_catalog_skill notion
  add_catalog_skill bexio
  add_profile
  stub claude 'echo "claude $*" >> "$STUB_LOG"'
}

# linked <nom> <cible> : le skill est lié pour Claude Code et Codex.
linked() {
  [ "$(readlink "$HOME/.claude/skills/$1")" = "$2" ] && [ "$(readlink "$HOME/.codex/skills/$1")" = "$2" ]
}

# absent <nom> : aucun lien pour Claude Code ni Codex.
absent() {
  [ ! -e "$HOME/.claude/skills/$1" ] && [ ! -L "$HOME/.claude/skills/$1" ] \
    && [ ! -e "$HOME/.codex/skills/$1" ] && [ ! -L "$HOME/.codex/skills/$1" ]
}

# Contexte minimal pour que doctor tourne (Proton factice, synchronisation récente).
doctor_stubs() {
  init_git_root
  mkdir -p "$HOME/Library/Logs/cockpit"
  echo "$(date +%Y-%m-%dT%H:%M:%S) OK abc1234" > "$HOME/Library/Logs/cockpit/pull.log"
  stub pass-cli '
case "$1" in
  --version) echo "Proton Pass CLI 2.7.1 (unknown)" ;;
  vault) echo "- [share1]: Cockpit" ;;
  item) echo "{\"items\":[]}" ;;
  agent) echo "- [pat_1]: cockpit-testmac (expires: 2099-01-01)" ;;
esac'
  stub security 'echo faux-token-de-test'
  stub launchctl 'exit 0'
}

@test "lie un skill du catalogue activé" {
  enable_skills notion
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  linked notion "$COCKPIT_ROOT/catalog/notion"
  linked secrets "$COCKPIT_ROOT/skills/secrets"
}

@test "ne lie pas un skill du catalogue non activé" {
  enable_skills notion
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  absent bexio
}

@test "retire le lien d'un skill désactivé" {
  enable_skills notion bexio
  "$COCKPIT" link >/dev/null 2>&1
  linked bexio "$COCKPIT_ROOT/catalog/bexio"
  enable_skills notion
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  absent bexio
  linked notion "$COCKPIT_ROOT/catalog/notion"
}

@test "lie les skills du profil" {
  mkdir -p "$COCKPIT_ROOT/profile/skills/perso"
  printf -- '---\nname: perso\ndescription: test\n---\n' > "$COCKPIT_ROOT/profile/skills/perso/SKILL.md"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  linked perso "$COCKPIT_ROOT/profile/skills/perso"
}

@test "lie les skills d'un profil situé hors du moteur et retire ceux qui disparaissent" {
  export COCKPIT_PROFILE="$BATS_TEST_TMPDIR/mon profil"
  mv "$COCKPIT_ROOT/profile" "$COCKPIT_PROFILE"
  mkdir -p "$COCKPIT_PROFILE/skills/perso"
  printf -- '---\nname: perso\ndescription: test\n---\n' > "$COCKPIT_PROFILE/skills/perso/SKILL.md"
  "$COCKPIT" link >/dev/null 2>&1
  linked perso "$COCKPIT_PROFILE/skills/perso"
  rm -rf "$COCKPIT_PROFILE/skills/perso"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  absent perso
}

@test "skill activé absent du catalogue : link sans erreur, doctor en rouge" {
  enable_skills notion fantome
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" == *"fantome"* ]]
  linked notion "$COCKPIT_ROOT/catalog/notion"
  absent fantome
  doctor_stubs
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"fantome"* ]]
}

@test "skill activé retiré du catalogue : link retire le lien, doctor en rouge" {
  enable_skills notion bexio
  "$COCKPIT" link >/dev/null 2>&1
  rm -rf "$COCKPIT_ROOT/catalog/bexio"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  absent bexio
  linked notion "$COCKPIT_ROOT/catalog/notion"
  doctor_stubs
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"bexio"* ]]
}

@test "nom de skill activé hors du catalogue : ignoré" {
  enable_skills "../skills/secrets" "a/b"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ "$(ls "$HOME/.claude/skills")" = secrets ]
  doctor_stubs
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"../skills/secrets"* ]]
}

@test "conflit catalogue / profil : link refuse sans rien modifier" {
  enable_skills notion
  "$COCKPIT" link >/dev/null 2>&1
  mkdir -p "$COCKPIT_ROOT/profile/skills/notion"
  printf -- '---\nname: notion\ndescription: test\n---\n' > "$COCKPIT_ROOT/profile/skills/notion/SKILL.md"
  enable_skills notion bexio
  echo "ajout" >> "$COCKPIT_ROOT/profile/instructions.md"
  generated="$HOME/Library/Application Support/cockpit/AGENTS.md"
  cp "$generated" "$BATS_TEST_TMPDIR/avant.md"
  run "$COCKPIT" link
  [ "$status" -eq 1 ]
  [[ "$output" == *"notion"* ]]
  linked notion "$COCKPIT_ROOT/catalog/notion"
  absent bexio
  cmp "$generated" "$BATS_TEST_TMPDIR/avant.md"
}

@test "conflit moteur / profil : link refuse" {
  mkdir -p "$COCKPIT_ROOT/profile/skills/secrets"
  printf -- '---\nname: secrets\ndescription: test\n---\n' > "$COCKPIT_ROOT/profile/skills/secrets/SKILL.md"
  run "$COCKPIT" link
  [ "$status" -eq 1 ]
  [[ "$output" == *"secrets"* ]]
  absent secrets
}

@test "active_skills liste nom et chemin des trois sources" {
  enable_skills notion
  mkdir -p "$COCKPIT_ROOT/profile/skills/perso"
  printf -- '---\nname: perso\ndescription: test\n---\n' > "$COCKPIT_ROOT/profile/skills/perso/SKILL.md"
  run_strict active_skills
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'secrets\t%s\nnotion\t%s\nperso\t%s' \
    "$COCKPIT_ROOT/skills/secrets" "$COCKPIT_ROOT/catalog/notion" "$COCKPIT_ROOT/profile/skills/perso")" ]
}
