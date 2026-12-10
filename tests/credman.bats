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
  grep -q "dialog.ps1 -Titre Jeton démo" "$STUB_LOG"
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

# PowerShell 5.1 lit un .ps1 sans BOM dans la page de code ANSI : hors commentaires, rien que de
# l'ASCII.
@test "scripts PowerShell : ASCII hors commentaires" {
  local hits
  hits="$(grep -v '^[[:space:]]*#' "$REPO"/lib/os/windows/*.ps1 | tr -d '\r' | LC_ALL=C grep '[^ -~]' || true)"
  [ -z "$hits" ] || { printf '%s\n' "$hits"; return 1; }
}

# Un bloc GetNewClosure() écrit $script:… dans son propre module, jamais lu après ShowDialog :
# le choix passe par le DialogResult des boutons.
@test "dialog.ps1 : le choix vient du DialogResult, pas d'une variable écrite dans un bloc" {
  local f="$REPO/lib/os/windows/dialog.ps1"
  ! grep -qF 'GetNewClosure' "$f" || false
  ! grep -qE '\$script:' "$f" || false
  grep -qF '$r = $form.ShowDialog()' "$f"
  grep -qF "Add-Button 'Enregistrer' 318 'OK'" "$f"
}

# powershell.exe lit l'entrée standard qu'on lui laisse : dans une boucle « while read », il
# avalerait les lignes suivantes.
@test "windows : get, has et del ne consomment pas l'entrée standard d'une boucle" {
  libs keychain_put svc a <<< "va"
  libs keychain_put svc b <<< "vb"
  mv "$STUBS/powershell.exe" "$STUBS/ps-base"
  stub powershell.exe 'case " $* " in *" put "*) ;; *) cat >/dev/null ;; esac; exec "$(dirname "$0")/ps-base" "$@"'
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done
    printf "a\nb\n" | while read -r c; do keychain_has svc "$c"; keychain_get svc "$c"; echo; keychain_del svc zz; done' "$REPO"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = va ]
  [ "${lines[1]}" = vb ]
}

@test "windows : valeur trop longue pour le Gestionnaire d'identifiants, message clair, rien de rangé" {
  libs keychain_put svc long <<< "$(head -c 3000 /dev/zero | tr '\0' a)"
  [ "$status" -ne 0 ]
  [[ "$output" == *"trop longue"*"2560 octets"* ]]
  [ ! -e "$BATS_TEST_TMPDIR/credman/cockpit_svc_long" ]
  ! grep -q "credman.ps1 put" "$STUB_LOG" || false
}
