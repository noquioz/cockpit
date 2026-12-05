#!/usr/bin/env bats
load helpers

B="$REPO/catalog/bexio/scripts/bexio.sh"

setup() {
  setup_sandbox
  export BEXIO_TOKEN_SOCIETE_A="jeton-a" BEXIO_TOKEN_SOCIETE_B="jeton-b"
  # curl factice : journalise les arguments et le contenu des fichiers d'en-têtes.
  stub curl '
echo "argv: $*" >> "$STUB_LOG"
prev=""; for a in "$@"; do [ "$prev" = -H ] && [ "${a#@}" != "$a" ] && sed "s/^/header: /" "${a#@}" >> "$STUB_LOG"; prev="$a"; done
printf "{\"ok\":true}\n%s\n" "${STUB_HTTP:-200}"'
}

@test "utilise le token du compte demandé sans l'exposer en argument" {
  run "$B" societe-a GET /2.0/company_profile
  [ "$status" -eq 0 ]
  [[ "$output" == *'{"ok":true}'* ]]
  grep -q "header: Authorization: Bearer jeton-a" "$STUB_LOG"
  ! grep "^argv:" "$STUB_LOG" | grep -q jeton || false
  : > "$STUB_LOG"
  run "$B" societe-b GET /2.0/company_profile
  grep -q "header: Authorization: Bearer jeton-b" "$STUB_LOG"
}

@test "bexio : compte arbitraire résolu par BEXIO_TOKEN_<COMPTE>" {
  BEXIO_TOKEN_MON_ATELIER_2="jeton-atelier" run "$B" mon-atelier-2 GET /2.0/company_profile
  [ "$status" -eq 0 ]
  grep -q "header: Authorization: Bearer jeton-atelier" "$STUB_LOG"
}

@test "sans aucun token dans l'environnement, renvoie vers with-secrets" {
  unset BEXIO_TOKEN_SOCIETE_A BEXIO_TOKEN_SOCIETE_B
  run "$B" societe-a GET /2.0/company_profile
  [ "$status" -eq 3 ]
  [[ "$output" == *"with-secrets bexio"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "bexio : compte inconnu → code 2 avec la liste des comptes" {
  for compte in autre societe_a SOCIETE-A '../x' 'a b' ''; do
    run "$B" "$compte" GET /2.0/company_profile
    [ "$status" -eq 2 ] || { echo "accepté : $compte"; return 1; }
  done
  run "$B" autre GET /2.0/company_profile
  [[ "$output" == *"societe-a"* ]]
  [[ "$output" == *"societe-b"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "erreur HTTP" {
  STUB_HTTP=401 run "$B" societe-a GET /2.0/company_profile
  [ "$status" -eq 1 ]
  [[ "$output" == *"HTTP 401"* ]]
}

@test "bexio : test.sh teste chaque compte déclaré" {
  BEXIO_TOKEN_TROISIEME="jeton-c" run "$REPO/catalog/bexio/test.sh"
  [ "$status" -eq 0 ]
  [ "$(grep -c "^argv: .*GET https://api.bexio.com/2.0/company_profile" "$STUB_LOG")" -eq 3 ]
  [[ "$output" == *"societe-a"* ]]
  [[ "$output" == *"societe-b"* ]]
  [[ "$output" == *"troisieme"* ]]
  grep -q "header: Authorization: Bearer jeton-c" "$STUB_LOG"
}

@test "bexio : test.sh échoue sans aucun compte déclaré" {
  unset BEXIO_TOKEN_SOCIETE_A BEXIO_TOKEN_SOCIETE_B
  run "$REPO/catalog/bexio/test.sh"
  [ "$status" -ne 0 ]
  [ ! -s "$STUB_LOG" ]
}


@test "refuse un chemin qui enverrait le token ailleurs" {
  run "$B" societe-a GET '@autre.example/x'
  [ "$status" -eq 2 ]
  [ ! -s "$STUB_LOG" ]
  run "$B" societe-a GET /2.0/contact
  grep -q "^argv: .* -g " "$STUB_LOG"
}

@test "bexio : aucun nom propre à l'utilisateur" {
  assert_no_personal_data "$REPO/catalog/bexio"
}
