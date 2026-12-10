#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  use_os windows
  stub_powershell
}

libs() {
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done; "$@"' "$REPO" "$@"
}

@test "windows : put puis get rend la valeur exacte, jamais en argument" {
  libs keychain_put cockpit-proton-agent cockpit-desktop <<< "valeur-test-42"
  [ "$status" -eq 0 ]
  libs keychain_get cockpit-proton-agent cockpit-desktop
  [ "$status" -eq 0 ]
  [ "$output" = "valeur-test-42" ]
  ! grep -q "valeur-test" "$STUB_LOG" || false
  grep -q "credman.ps1 put cockpit:cockpit-proton-agent:cockpit-desktop" "$STUB_LOG"
}

@test "windows : cible absente, code 3" {
  libs keychain_get svc absent
  [ "$status" -eq 3 ]
  libs keychain_has svc absent
  [ "$status" -ne 0 ]
}

@test "windows : COCKPIT_CREDMAN_PREFIX isole les entrées d'essai" {
  COCKPIT_CREDMAN_PREFIX=essai libs keychain_put svc acc <<< "v"
  grep -q "credman.ps1 put essai:svc:acc" "$STUB_LOG"
}

@test "windows : PowerShell absent, code 1 et message, rien de brut" {
  rm "$STUBS/powershell.exe"
  PATH="$STUBS:/usr/bin:/bin" libs keychain_put svc acc <<< "valeur-secrete"
  [ "$status" -eq 1 ]
  [[ "$output" == *"PowerShell introuvable"* ]]
  [[ "$output" != *"valeur-secrete"* ]]
}

@test "windows : relecture différente, échec signalé" {
  stub powershell.exe 'case "$*" in *" get "*) printf autre ;; esac; cat >/dev/null; exit 0'
  libs keychain_put svc acc <<< "valeur"
  [ "$status" -eq 1 ]
  [[ "$output" == *"n'a pas pu être enregistrée"* ]]
}

@test "windows : fournisseur local, store puis run voit la valeur" {
  add_profile keychain
  printf 'DEMO_TOKEN=cockpit://demo/token\n' > "$COCKPIT_ROOT/profile/secrets/demo.env"
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done; provider_load; printf "abc déf" | provider_store demo token' "$REPO"
  [ "$status" -eq 0 ]
  run "$REPO/skills/secrets/scripts/with-secrets" demo -- bash -c 'printf "%s" "$DEMO_TOKEN"'
  [ "$status" -eq 0 ]
  [ "$output" = "abc déf" ]
}

@test "windows : doctor du fournisseur local nomme le Gestionnaire d'identifiants" {
  add_profile keychain
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done; provider_load; provider_doctor' "$REPO"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Gestionnaire d'identifiants Windows accessible"* ]]
}

@test "windows : secret --dialogue range la valeur saisie dans la fenêtre" {
  add_profile keychain
  STUB_DIALOG='Tvaleur saisie' run "$COCKPIT" secret demo --dialogue --titre "Jeton démo"
  [ "$status" -eq 0 ]
  grep -q "dialog.ps1 Jeton démo" "$STUB_LOG"
  [ "$(cat "$BATS_TEST_TMPDIR"/credman/cockpit_cockpit-secret_demo_token | base64 --decode)" = "valeur saisie" ]
  [[ "$output" != *"valeur saisie"* ]]
}

@test "windows : fenêtre annulée, rien de rangé" {
  add_profile keychain
  STUB_DIALOG=C run "$COCKPIT" secret demo --dialogue
  [ "$status" -ne 0 ]
  [[ "$output" == *"Saisie annulée"* ]]
  [ ! -e "$BATS_TEST_TMPDIR/credman/cockpit_cockpit-secret_demo_token" ]
}
