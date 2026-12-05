#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  export STATE="$BATS_TEST_TMPDIR/state"
  mkdir -p "$STATE"
}

# set_json <contenu> : remplace profile/cockpit.json.
set_json() { printf '%s\n' "$1" > "$COCKPIT_ROOT/profile/cockpit.json"; }

@test "provider_load charge l'adaptateur du profil" {
  add_profile proton
  run_strict provider_load
  [ "$status" -eq 0 ]
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done
provider_load; declare -F provider_run provider_store provider_verify provider_session provider_doctor provider_capabilities provider_install provider_setup provider_renew | wc -l' "$REPO"
  [ "$status" -eq 0 ]
  [ "$(echo $output)" = 9 ]
}

@test "provider_load sans profil : code 3, renvoie vers cockpit setup" {
  run_strict provider_load
  [ "$status" -eq 3 ]
  [[ "$output" == *"cockpit setup"* ]]
}

@test "provider_load fournisseur non choisi : code 3" {
  add_profile proton
  set_json '{"version":1,"provider":{"type":"","vault":"Cockpit"}}'
  run_strict provider_load
  [ "$status" -eq 3 ]
  [[ "$output" == *"fournisseur"*"cockpit setup"* ]]
}

@test "provider_load cockpit.json invalide : code 3, message clair, pas d'erreur jq" {
  add_profile proton
  set_json '{"provider": {"type": "proton",'
  run_strict provider_load
  [ "$status" -eq 3 ]
  [[ "$output" == *"cockpit.json"*"cockpit doctor"* ]]
  [[ "$output" != *"jq:"* && "$output" != *"parse error"* ]]
}

@test "provider_load provider qui n'est pas un objet : code 3, message clair" {
  add_profile proton
  set_json '{"version":1,"provider":"proton"}'
  run_strict provider_load
  [ "$status" -eq 3 ]
  [[ "$output" == *"cockpit.json"* ]]
  [[ "$output" != *"jq:"* && "$output" != *"Cannot index"* ]]
}

@test "provider_load fournisseur inconnu : code 3" {
  add_profile proton
  set_json '{"version":1,"provider":{"type":"../../etc","vault":"Cockpit"}}'
  run_strict provider_load
  [ "$status" -eq 3 ]
  [[ "$output" == *"inconnu"* ]]
}

@test "provider_vault lit .provider.vault" {
  add_profile proton
  run_strict provider_vault
  [ "$output" = Cockpit ]
  set_json '{"version":1,"provider":{"type":"proton"}}'
  run_strict provider_vault
  [ "$status" -eq 7 ]
  [[ "$output" == *"provider.vault"* ]]
}

@test "refs_check accepte références, commentaires et lignes vides" {
  printf '# commentaire\n\nA_B=cockpit://demo-x/token\nC9=cockpit://y/Champ_2' > "$STATE/ok.env"
  run_strict refs_check "$STATE/ok.env"
  [ "$status" -eq 0 ]
}

@test "refs_check refuse pass:// avec le numéro de ligne, sans afficher la ligne" {
  printf 'A=cockpit://x/y\n\nB=pass://Cockpit/x/y\n' > "$STATE/ko.env"
  run_strict refs_check "$STATE/ko.env"
  [ "$status" -eq 2 ]
  [[ "$output" == *"ligne 3"* ]]
  [[ "$output" != *"pass://Cockpit"* ]]
}

@test "refs_check refuse une valeur en clair sans l'afficher" {
  printf 'TOKEN=valeur-en-clair-99\n' > "$STATE/ko.env"
  run_strict refs_check "$STATE/ko.env"
  [ "$status" -eq 2 ]
  [[ "$output" != *valeur-en-clair-99* ]]
}

@test "refs_check refuse nom de variable, élément ou champ hors format" {
  for line in 'a=cockpit://x/y' 'A=cockpit://X/y' 'A=cockpit://x/y/z' 'A=cockpit://x/y-z' 'A =cockpit://x/y' 'A=cockpit://x/y ' "$(printf 'A=cockpit://x/y\r')"; do
    printf '%s\n' "$line" > "$STATE/ko.env"
    run_strict refs_check "$STATE/ko.env"
    [ "$status" -eq 2 ]
  done
}

@test "refs_each : une ligne VAR élément champ par référence" {
  printf '# c\nA_B=cockpit://demo-x/token\n\nC=cockpit://y/Champ_2' > "$STATE/ok.env"
  run_strict refs_each "$STATE/ok.env"
  [ "$status" -eq 0 ]
  [ "$output" = $'A_B demo-x token\nC y Champ_2' ]
}

@test "keychain_put passe la valeur par l'entrée standard et relit" {
  stub security '
echo "$*" >> "$STATE/security-argv"
if [ "$1" = -i ]; then sed -n "s/.* -w \"\(.*\)\"$/\1/p" > "$STATE/valeur"; exit 0; fi
cat "$STATE/valeur"'
  printf 'valeur-sentinelle-42' > "$STATE/in"
  run_strict keychain_put svc compte < "$STATE/in"
  [ "$status" -eq 0 ]
  [ "$(cat "$STATE/valeur")" = valeur-sentinelle-42 ]
  ! grep -q valeur-sentinelle-42 "$STATE/security-argv" || false
}

@test "keychain_put échoue si la relecture diffère" {
  stub security '[ "$1" = -i ] && { cat >/dev/null; exit 0; }; echo autre'
  printf 'v' > "$STATE/in"
  run_strict keychain_put svc compte < "$STATE/in"
  [ "$status" -eq 1 ]
}

@test "keychain_put refuse une valeur que security -i ne sait pas lire" {
  stub security 'echo "$*" >> "$STATE/security-argv"; cat >/dev/null'
  printf 'a"b' > "$STATE/in"
  run_strict keychain_put svc compte < "$STATE/in"
  [ "$status" -eq 2 ]
  [ ! -e "$STATE/security-argv" ]
}

@test "keychain_get : valeur, absent (3), verrouillé (36)" {
  stub security 'echo "valeur"'
  run_strict keychain_get svc compte
  [ "$status" -eq 0 ]
  [ "$output" = valeur ]
  stub security 'exit 44'
  run_strict keychain_get svc compte
  [ "$status" -eq 3 ]
  stub security 'exit 36'
  run_strict keychain_get svc compte
  [ "$status" -eq 36 ]
  [[ "$output" == *"verrouillé"* ]]
}

@test "keychain_has n'affiche rien" {
  stub security 'echo "valeur-secrete"'
  run_strict keychain_has svc compte
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  stub security 'exit 44'
  run_strict keychain_has svc compte
  [ "$status" -ne 0 ]
}
