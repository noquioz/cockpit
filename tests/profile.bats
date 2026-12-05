#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  load_libs
  unset COCKPIT_PROFILE
  mkdir -p "$COCKPIT_ROOT/catalog"
}

# catalog_skill <nom> : crée un skill dans le catalogue factice.
catalog_skill() {
  mkdir -p "$COCKPIT_ROOT/catalog/$1"
  printf -- '---\nname: %s\n---\n' "$1" > "$COCKPIT_ROOT/catalog/$1/SKILL.md"
}

@test "profile_dir suit COCKPIT_PROFILE" {
  run profile_dir
  [ "$output" = "$COCKPIT_ROOT/profile" ]
  COCKPIT_PROFILE="/autre/profil"
  run profile_dir
  [ "$output" = "/autre/profil" ]
}

@test "cockpit_setting lit services.coolify.url" {
  add_profile
  jq '.services.coolify.url = "https://c.example"' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  run cockpit_setting coolify url
  [ "$status" -eq 0 ]
  [ "$output" = "https://c.example" ]
}

@test "cockpit_setting absent : code 7 et message" {
  add_profile
  run cockpit_setting coolify url
  [ "$status" -eq 7 ]
  [[ "$output" == *"Réglage services.coolify.url absent de profile/cockpit.json"* ]]
}

@test "profile_get sans cockpit.json : code 7" {
  run profile_get '.version'
  [ "$status" -eq 7 ]
}

@test "profile_skills liste un nom par ligne" {
  add_profile
  jq '.skills = ["a","b"]' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  run profile_skills
  [ "$output" = $'a\nb' ]
}

@test "profile_secrets_env donne le chemin sans vérifier" {
  add_profile
  run profile_secrets_env coolify
  [ "$output" = "$COCKPIT_ROOT/profile/secrets/coolify.env" ]
}

@test "profile_check refuse un fournisseur inconnu" {
  add_profile
  jq '.provider.type = "lastpass"' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  run profile_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"lastpass"* ]]
}

@test "profile_check refuse un JSON invalide et une version inconnue" {
  add_profile
  printf '{pas du json' > "$COCKPIT_ROOT/profile/cockpit.json"
  run profile_check
  [ "$status" -eq 1 ]
  add_profile
  jq '.version = 2' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  run profile_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"ersion"* ]]
}

@test "profile_check accepte un profil valide avec skills du catalogue" {
  add_profile
  catalog_skill notion
  jq '.skills = ["notion"]' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  run profile_check
  [ "$status" -eq 0 ]
}

@test "profile_check refuse un skill absent du catalogue" {
  add_profile
  jq '.skills = ["fantome"]' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  run profile_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"fantome"* ]]
}

@test "profile_check refuse un nom en double catalogue / profil" {
  add_profile
  catalog_skill notion
  mkdir -p "$COCKPIT_ROOT/profile/skills/notion"
  jq '.skills = ["notion"]' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  run profile_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"notion"* ]]
}

@test "le modèle de profil passe profile_check une fois le fournisseur renseigné" {
  mkdir -p "$COCKPIT_ROOT/profile"
  cp -R "$REPO/templates/profile/." "$COCKPIT_ROOT/profile/"
  run profile_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"fournisseur"* ]]
  rm -rf "$COCKPIT_ROOT/profile"
  add_profile onepassword
  run profile_check
  [ "$status" -eq 0 ]
}

@test "profile_update modifie une clé, garde les autres et les permissions" {
  add_profile
  set_setting coolify url https://c.example
  chmod 640 "$COCKPIT_ROOT/profile/cockpit.json"
  run profile_update '.provider.type = $t' --arg t keychain
  [ "$status" -eq 0 ]
  [ "$(jq -r .provider.type "$COCKPIT_ROOT/profile/cockpit.json")" = keychain ]
  [ "$(jq -r .services.coolify.url "$COCKPIT_ROOT/profile/cockpit.json")" = https://c.example ]
  [ "$(stat -f %Lp "$COCKPIT_ROOT/profile/cockpit.json")" = 640 ]
  [ -z "$(ls "$COCKPIT_ROOT/profile" | grep 'cockpit.json.')" ]
}

@test "profile_update en échec laisse cockpit.json intact" {
  add_profile
  cp "$COCKPIT_ROOT/profile/cockpit.json" "$BATS_TEST_TMPDIR/avant"
  run profile_update '.provider.type = ' 
  [ "$status" -ne 0 ]
  cmp "$COCKPIT_ROOT/profile/cockpit.json" "$BATS_TEST_TMPDIR/avant"
  [ -z "$(ls "$COCKPIT_ROOT/profile" | grep 'cockpit.json.')" ]
}
