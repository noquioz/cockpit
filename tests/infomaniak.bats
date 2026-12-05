#!/usr/bin/env bats
load helpers

S="$REPO/catalog/infomaniak/scripts/infomaniak.sh"

setup() {
  setup_sandbox
  export INFOMANIAK_TOKEN="jeton-infomaniak"
  # curl factice : journalise les arguments et le contenu des fichiers d'en-têtes.
  stub curl '
echo "argv: $*" >> "$STUB_LOG"
prev=""; for a in "$@"; do [ "$prev" = -H ] && [ "${a#@}" != "$a" ] && sed "s/^/header: /" "${a#@}" >> "$STUB_LOG"; prev="$a"; done
printf "{\"ok\":true}\n%s\n" "${STUB_HTTP:-200}"'
}

@test "infomaniak : envoie le token en en-tête, jamais en argument" {
  run "$S" GET /2/profile
  [ "$status" -eq 0 ]
  [[ "$output" == *'{"ok":true}'* ]]
  grep -q "header: Authorization: Bearer jeton-infomaniak" "$STUB_LOG"
  grep -q "^argv: .* -g .*-X GET https://api.infomaniak.com/2/profile" "$STUB_LOG"
  ! grep "^argv:" "$STUB_LOG" | grep -q jeton || false
}

@test "infomaniak : sans token, renvoie vers with-secrets" {
  unset INFOMANIAK_TOKEN
  run "$S" GET /2/profile
  [ "$status" -eq 3 ]
  [[ "$output" == *"with-secrets infomaniak"* ]]
}

@test "infomaniak : erreur HTTP" {
  STUB_HTTP=401 run "$S" GET /2/profile
  [ "$status" -eq 1 ]
  [[ "$output" == *"HTTP 401"* ]]
}

@test "infomaniak : refuse un chemin qui enverrait le token ailleurs" {
  run "$S" GET '@autre.example/x'
  [ "$status" -eq 2 ]
  [ ! -s "$STUB_LOG" ]
}

@test "infomaniak : test.sh ne fait que des lectures" {
  run "$REPO/catalog/infomaniak/test.sh"
  [ "$status" -eq 0 ]
  grep -q "^argv: .*-X GET https://api.infomaniak.com/2/profile" "$STUB_LOG"
  ! grep "^argv:" "$STUB_LOG" | grep -qE -- '-X (POST|PUT|PATCH|DELETE)' || false
}


@test "infomaniak : aucun nom propre à l'utilisateur" {
  assert_no_personal_data "$REPO/catalog/infomaniak"
}
