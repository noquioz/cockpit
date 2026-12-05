# Contrat commun des adaptateurs de secrets (lib/providers/<type>.sh).
#
# Chaque tests/provider-<type>.bats charge helpers et ce fichier, crée un profil
# (add_profile <type>), installe ses stubs, puis définit :
#   fake_secret <élément> <champ> <valeur>   place une valeur dans le faux fournisseur
#   fake_value <élément> <champ>             affiche la valeur rangée (code 1 si absente)
#   fake_backend_fails                       les écritures suivantes échouent et le faux
#                                            fournisseur recopie ce qu'il a reçu sur sa sortie
#   MACHINE_TOKEN_VAR                        variable du jeton machine (ex. OP_SERVICE_ACCOUNT_TOKEN)
# et un @test par fonction de contrat, avec le même intitulé que la fonction.

# provider_call <fonction> [args…] : charge le moteur et l'adaptateur du profil, puis lance
# la fonction avec set -euo pipefail, comme bin/cockpit et with-secrets.
provider_call() {
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done
provider_load; "$@"' "$REPO" "$@"
}

# _contract_env <ligne>… : fichier de références dans le profil.
_contract_env() {
  mkdir -p "$COCKPIT_ROOT/profile/secrets"
  printf '%s\n' "$@" > "$COCKPIT_ROOT/profile/secrets/contrat.env"
  CONTRACT_ENV="$COCKPIT_ROOT/profile/secrets/contrat.env"
}

# La commande écrit dans un fichier : un fournisseur qui masque la sortie ne fausse pas la comparaison.
contract_run_injects() {
  fake_secret demo-test token 'valeur-injectee'
  _contract_env '# commentaire' '' 'DEMO_TOKEN=cockpit://demo-test/token'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'printf %s "$DEMO_TOKEN" > "$CONTRACT_OUT"'
  [ "$status" -eq 0 ]
  [ "$(cat "$CONTRACT_OUT")" = valeur-injectee ]
}

contract_run_propagates_status() {
  fake_secret demo-test token x
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'exit 7'
  [ "$status" -eq 7 ]
}

contract_multiline_value() {
  local value
  value="$(printf 'ligne un avec  espaces\nclé=valeur "guillemets" '"'"'apostrophes'"'"' $HOME `x` \\ fin')"
  fake_secret demo-test cle "$value"
  _contract_env 'DEMO_CLE=cockpit://demo-test/cle'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'printf %s "$DEMO_CLE" > "$CONTRACT_OUT"'
  [ "$status" -eq 0 ]
  [ "$(cat "$CONTRACT_OUT")" = "$value" ]
}

contract_store_no_argv_leak() {
  printf 'valeur-sentinelle-42' > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test token < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 0 ]
  [ "$(fake_value demo-test token)" = valeur-sentinelle-42 ]
  ! grep -q valeur-sentinelle-42 "$STUB_LOG" || false
  [[ "$output" != *valeur-sentinelle-42* ]]
}

contract_store_refuses_duplicate() {
  fake_secret demo-test token ancienne-valeur
  printf 'nouvelle-valeur' > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test token < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -ne 0 ]
  [[ "$output" == *"--replace"* ]]
  [ "$(fake_value demo-test token)" = ancienne-valeur ]
}

contract_error_no_value_leak() {
  fake_backend_fails
  printf 'valeur-sentinelle-42' > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test token < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -ne 0 ]
  [ -n "$output" ]
  [[ "$output" != *valeur-sentinelle-42* ]]
}

contract_machine_token_hidden() {
  fake_secret demo-test token x
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  export "$MACHINE_TOKEN_VAR=jeton-machine-sentinelle"
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'env > "$CONTRACT_OUT"'
  [ "$status" -eq 0 ]
  grep -q '^DEMO_TOKEN=x$' "$CONTRACT_OUT"
  ! grep -q "$MACHINE_TOKEN_VAR" "$CONTRACT_OUT" || false
  ! grep -q jeton-machine-sentinelle "$CONTRACT_OUT" || false
}

# Jetons de tous les fournisseurs (sessions personnelles 1Password comprises) hérités de
# l'environnement : aucun n'atteint la commande lancée, quel que soit le fournisseur.
contract_all_tokens_hidden() {
  fake_secret demo-test token x
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  export OP_SERVICE_ACCOUNT_TOKEN=sentinelle-op-sa OP_CONNECT_TOKEN=sentinelle-op-connect \
    BWS_ACCESS_TOKEN=sentinelle-bws PROTON_PASS_PERSONAL_ACCESS_TOKEN=sentinelle-proton \
    OP_SESSION_perso=sentinelle-op-session OP_SESSION_abc123=sentinelle-op-session2
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'env > "$CONTRACT_OUT"'
  [ "$status" -eq 0 ]
  grep -q '^DEMO_TOKEN=x$' "$CONTRACT_OUT"
  # « || false » : bash ignore l'échec d'une commande inversée par « ! » sous set -e.
  ! grep -qE '^(OP_SERVICE_ACCOUNT_TOKEN|OP_CONNECT_TOKEN|BWS_ACCESS_TOKEN|PROTON_PASS_PERSONAL_ACCESS_TOKEN|OP_SESSION_[A-Za-z0-9_]*)=' "$CONTRACT_OUT" || false
  ! grep -q sentinelle- "$CONTRACT_OUT" || false
}
