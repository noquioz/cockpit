#!/usr/bin/env bats
load helpers

S="$REPO/catalog/coolify/scripts/coolify.sh"

setup() {
  setup_sandbox
  export COOLIFY_TOKEN="jeton-coolify"
  unset COCKPIT_PROFILE
  add_profile
  set_setting coolify url https://coolify.exemple.ch
  # curl factice : journalise les arguments et le contenu des fichiers d'en-têtes.
  stub curl '
echo "argv: $*" >> "$STUB_LOG"
prev=""; for a in "$@"; do [ "$prev" = -H ] && [ "${a#@}" != "$a" ] && sed "s/^/header: /" "${a#@}" >> "$STUB_LOG"; prev="$a"; done
printf "{\"ok\":true}\n%s\n" "${STUB_HTTP:-200}"'
}

@test "coolify : envoie le token en en-tête, jamais en argument" {
  run "$S" GET /servers
  [ "$status" -eq 0 ]
  [[ "$output" == *'{"ok":true}'* ]]
  grep -q "header: Authorization: Bearer jeton-coolify" "$STUB_LOG"
  grep -q "^argv: .* -g .*-X GET https://coolify.exemple.ch/api/v1/servers" "$STUB_LOG"
  ! grep "^argv:" "$STUB_LOG" | grep -q jeton || false
}

@test "coolify : sans token, renvoie vers with-secrets" {
  unset COOLIFY_TOKEN
  run "$S" GET /servers
  [ "$status" -eq 3 ]
  [[ "$output" == *"with-secrets coolify"* ]]
}

@test "coolify : erreur HTTP" {
  STUB_HTTP=401 run "$S" GET /servers
  [ "$status" -eq 1 ]
  [[ "$output" == *"HTTP 401"* ]]
}

@test "coolify : refuse un chemin qui enverrait le token ailleurs" {
  run "$S" GET '@autre.example/x'
  [ "$status" -eq 2 ]
  [ ! -s "$STUB_LOG" ]
}

@test "coolify : test.sh ne fait que des lectures" {
  run "$REPO/catalog/coolify/test.sh"
  [ "$status" -eq 0 ]
  grep -q "^argv: .*-X GET https://coolify.exemple.ch/api/v1/servers" "$STUB_LOG"
  ! grep "^argv:" "$STUB_LOG" | grep -qE -- '-X (POST|PUT|PATCH|DELETE)' || false
}


@test "coolify : un GET qui agit exige --agir" {
  for path in '/deploy?uuid=x' '/deploy' '/applications/x/restart' '/applications/x/stop' '/services/x/start?latest=true' '/databases/x/restart/' '/servers/x/validate' '/enable' '/disable'; do
    run "$S" GET "$path"
    [ "$status" -eq 2 ] || { echo "accepté sans --agir : $path"; return 1; }
    [[ "$output" == *"--agir"* ]]
  done
  [ ! -s "$STUB_LOG" ]
  run "$S" --agir GET '/deploy?uuid=x'
  [ "$status" -eq 0 ]
  grep -q "^argv: .*-X GET https://coolify.exemple.ch/api/v1/deploy?uuid=x" "$STUB_LOG"
  for path in /deployments /deployments/abc /applications/x /applications/x/logs; do
    run "$S" GET "$path"
    [ "$status" -eq 0 ] || { echo "refusé : $path"; return 1; }
  done
}

@test "coolify : URL lue dans services.coolify.url" {
  set_setting coolify url https://autre.exemple.ch/
  run "$S" GET /servers
  [ "$status" -eq 0 ]
  grep -q "^argv: .*-X GET https://autre.exemple.ch/api/v1/servers " "$STUB_LOG"
}

@test "coolify : réglage absent → code 7, rien n'est envoyé" {
  jq 'del(.services.coolify)' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/p.json"
  mv "$BATS_TEST_TMPDIR/p.json" "$COCKPIT_ROOT/profile/cockpit.json"
  run "$S" GET /servers
  [ "$status" -eq 7 ]
  [[ "$output" == *"services.coolify.url"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "coolify : refuse une adresse qui n'est pas en https" {
  set_setting coolify url http://coolify.exemple.ch
  run "$S" GET /servers
  [ "$status" -eq 2 ]
  [ ! -s "$STUB_LOG" ]
}

@test "coolify : aucun nom propre à l'utilisateur" {
  assert_no_personal_data "$REPO/catalog/coolify"
}
