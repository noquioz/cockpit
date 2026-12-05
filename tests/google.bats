#!/usr/bin/env bats
load helpers

G="$REPO/catalog/google/scripts/google.sh"
SETUP="$REPO/catalog/google/scripts/setup.sh"

setup() {
  setup_sandbox
  unset COCKPIT_PROFILE
  add_profile
  comptes_google '{"comptes":["pro","famille"],"principal":"pro"}'
  stub gwscli 'echo "gwscli $* | home=$HOME | telemetry=${GWSCLI_TELEMETRY_ENABLED:-}" >> "$STUB_LOG"
case "$1 ${2:-}" in
  "auth status") [ -n "${STUB_LOGGED_IN:-}" ] && echo "Granted the following scopes:" || echo "No logged in user found." ;;
  "auth setup") for a in "$@"; do case "$a" in --oauth_client_file=*) f="${a#*=}"; cp "$f" "$BATS_TEST_TMPDIR/client-vu.json"; echo "$f" > "$BATS_TEST_TMPDIR/client-chemin";; esac; done; cat > "$BATS_TEST_TMPDIR/stdin" ;;
  *) printf "%s\n" "${STUB_OUTPUT:-{\"labels\":[]\}}" ;;
esac'
}

# comptes_google <json> : réglages services.google du profil factice.
comptes_google() {
  local f="$COCKPIT_ROOT/profile/cockpit.json"
  jq --argjson g "$1" '.services.google = $g' "$f" > "$f.tmp"
  mv "$f.tmp" "$f"
}

@test "compte principal : HOME normal, télémétrie coupée" {
  run "$G" pro gmail list_labels
  [ "$status" -eq 0 ]
  grep -qx "gwscli gmail list_labels | home=$HOME | telemetry=false" "$STUB_LOG"
}

@test "autre compte déclaré : accès isolé dans son propre dossier" {
  run "$G" famille gmail list_labels
  [ "$status" -eq 0 ]
  grep -q "home=$HOME/Library/Application Support/cockpit/google-famille |" "$STUB_LOG"
  [ "$(stat -f %Lp "$HOME/Library/Application Support/cockpit/google-famille")" = 700 ]
}

@test "sans compte principal, chaque compte a son dossier isolé" {
  comptes_google '{"comptes":["pro"]}'
  run "$G" pro gmail list_labels
  [ "$status" -eq 0 ]
  grep -q "home=$HOME/Library/Application Support/cockpit/google-pro |" "$STUB_LOG"
}

@test "compte inconnu : code 2 avec la liste des comptes" {
  for compte in autre ../pro 'pro famille' -pro ''; do
    run "$G" "$compte" gmail list_labels
    [ "$status" -eq 2 ] || { echo "accepté : $compte"; return 1; }
  done
  run "$G" autre gmail list_labels
  [[ "$output" == *"pro"*"famille"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "comptes absents du profil : code 7" {
  comptes_google 'null'
  run "$G" pro gmail list_labels
  [ "$status" -eq 7 ]
  [[ "$output" == *"services.google.comptes"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "une réponse en erreur donne un code de sortie non nul" {
  STUB_OUTPUT='{"isError":true,"content":[{"text":"refusé"}]}' run "$G" pro gmail list_labels
  [ "$status" -eq 1 ]
  [[ "$output" == *"refusé"* ]]
}

@test "refuse un jeton en argument et les commandes qui effacent l'accès" {
  for args in "gmail list_labels --oauth_token=x" "auth logout" "auth reset" "auth setup"; do
    run "$G" pro $args
    [ "$status" -eq 2 ]
  done
  [ ! -s "$STUB_LOG" ]
}

@test "gmail : les commandes qui envoient sont refusées, les brouillons passent" {
  for cmd in send_message send_draft reply forward; do
    run "$G" pro gmail $cmd --to a@x.test
    [ "$status" -eq 2 ]
    [[ "$output" == *"brouillon"* ]]
  done
  [ ! -s "$STUB_LOG" ]
  run "$G" pro gmail create_draft --to a@x.test --subject reply
  [ "$status" -eq 0 ]
  grep -q "gwscli gmail create_draft" "$STUB_LOG"
}

@test "lecture : l'approbation de gwscli reçoit ALLOW_ONCE ; écriture : aucune réponse automatique" {
  stub gwscli 'read -r r || r=rien; echo "$2 $r" >> "$STUB_LOG"; echo "{}"'
  for cmd in get_thread list_drafts search_threads; do
    run "$G" pro gmail $cmd < /dev/null
    [ "$status" -eq 0 ]
  done
  run "$G" pro gmail create_draft < /dev/null
  grep -qx "get_thread ALLOW_ONCE" "$STUB_LOG"
  grep -qx "search_threads ALLOW_ONCE" "$STUB_LOG"
  grep -qx "create_draft rien" "$STUB_LOG"
}

@test "test.sh ne lit que le compte principal, échoue si Google refuse" {
  run "$REPO/catalog/google/test.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Google pro"* ]]
  [ "$(grep -c "^gwscli gmail list_labels" "$STUB_LOG")" -eq 1 ]
  grep -q "home=$HOME |" "$STUB_LOG"
  STUB_OUTPUT='{"isError":true,"content":[{"text":"non"}]}' run "$REPO/catalog/google/test.sh"
  [ "$status" -eq 1 ]
}

@test "setup.sh configure le client sans laisser de fichier" {
  GOOGLE_CLIENT_ID=id-factice GOOGLE_CLIENT_SECRET=secret-factice run "$SETUP" pro
  [ "$status" -eq 0 ]
  [ "$(jq -r .installed.client_secret "$BATS_TEST_TMPDIR/client-vu.json")" = secret-factice ]
  [ ! -e "$(cat "$BATS_TEST_TMPDIR/client-chemin")" ]
  [[ "$output" != *"secret-factice"* ]]
  [[ "$output" == *"auth login"* ]]
}

@test "setup.sh ne déconnecte pas un compte déjà connecté" {
  STUB_LOGGED_IN=1 GOOGLE_CLIENT_ID=a GOOGLE_CLIENT_SECRET=b run "$SETUP" pro
  [ "$status" -eq 0 ]
  ! grep -q "auth setup" "$STUB_LOG" || false
}

@test "setup.sh sans secrets renvoie vers with-secrets" {
  run "$SETUP" pro
  [ "$status" -eq 3 ]
  [[ "$output" == *"with-secrets google"* ]]
}

@test "setup.sh refuse un compte inconnu avant tout appel" {
  GOOGLE_CLIENT_ID=a GOOGLE_CLIENT_SECRET=b run "$SETUP" prso
  [ "$status" -eq 2 ]
  [ ! -s "$STUB_LOG" ]
}

@test "setup.sh reconnaît un compte connecté même si la réponse arrive en plusieurs fois" {
  stub gwscli 'echo "gwscli $*" >> "$STUB_LOG"
if [ "$1 $2" = "auth status" ]; then echo "Granted the following scopes:"; perl -e "select(undef,undef,undef,0.3)"; echo "  - scope"; fi'
  GOOGLE_CLIENT_ID=a GOOGLE_CLIENT_SECRET=b run "$SETUP" pro
  [ "$status" -eq 0 ]
  ! grep -q "auth setup" "$STUB_LOG" || false
}

@test "setup.sh exige la signature Apple de Google avant d'installer" {
  rm "$STUBS/gwscli"
  stub curl 'while [ $# -gt 0 ]; do [ "$1" = -o ] && echo binaire > "$2"; shift; done'
  stub codesign 'echo "codesign $*" >> "$STUB_LOG"; exit 1'
  PATH="$STUBS:/usr/bin:/bin" GOOGLE_CLIENT_ID=a GOOGLE_CLIENT_SECRET=b run "$SETUP" pro
  [ "$status" -ne 0 ]
  grep -q 'anchor apple generic and certificate leaf\[subject.OU\] = "EQHXZ8M8AV"' "$STUB_LOG"
  [ ! -e "$HOME/.local/bin/gwscli" ]
}

@test "test.sh sans compte principal lit chaque compte déclaré" {
  comptes_google '{"comptes":["pro","famille"]}'
  run "$REPO/catalog/google/test.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Google pro"*"Google famille"* ]]
  [ "$(grep -c "^gwscli gmail list_labels" "$STUB_LOG")" -eq 2 ]
}

@test "setup.sh configure un compte non principal dans son dossier isolé" {
  GOOGLE_CLIENT_ID=a GOOGLE_CLIENT_SECRET=b run "$SETUP" famille
  [ "$status" -eq 0 ]
  grep -q "^gwscli auth setup .*home=$HOME/Library/Application Support/cockpit/google-famille |" "$STUB_LOG"
}

@test "setup.sh refuse un compte absent du profil" {
  GOOGLE_CLIENT_ID=a GOOGLE_CLIENT_SECRET=b run "$SETUP" autre
  [ "$status" -eq 2 ]
  [ ! -s "$STUB_LOG" ]
}

@test "google : aucun nom propre à l'utilisateur" {
  assert_no_personal_data "$REPO/catalog/google"
}
