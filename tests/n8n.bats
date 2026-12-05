#!/usr/bin/env bats
load helpers

N="$REPO/catalog/n8n/scripts/n8n.sh"

setup() {
  setup_sandbox
  export N8N_API_KEY="cle-n8n-factice"
  unset N8N_URL COCKPIT_PROFILE
  add_profile
  set_setting n8n url https://n8n.exemple.ch
  stub npm 'echo "npm $* | key=${N8N_API_KEY:+present}" >> "$STUB_LOG"
mkdir -p node_modules/.bin
printf "#!/bin/sh\necho \"n8n-cli \$* | url=\${N8N_URL:-} key=\${N8N_API_KEY:+present}\" >> \"\$STUB_LOG\"\n" > node_modules/.bin/n8n-cli
chmod +x node_modules/.bin/n8n-cli'
}

@test "n8n : URL lue dans services.n8n.url" {
  run "$N" workflow list --format=json
  [ "$status" -eq 0 ]
  grep -qx "n8n-cli workflow list --format=json | url=https://n8n.exemple.ch key=present" "$STUB_LOG"
}

@test "n8n : réglage absent → code 7" {
  jq 'del(.services.n8n)' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/p.json"
  mv "$BATS_TEST_TMPDIR/p.json" "$COCKPIT_ROOT/profile/cockpit.json"
  run "$N" workflow list
  [ "$status" -eq 7 ]
  [[ "$output" == *"services.n8n.url"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "sans clé, renvoie vers with-secrets" {
  unset N8N_API_KEY
  run "$N" workflow list
  [ "$status" -eq 3 ]
  [[ "$output" == *"with-secrets n8n"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "refuse tout ce qui écrirait la clé sur disque ou l'exposerait" {
  for args in "config set-api-key x" "login" "workflow list --api-key=x" "skill install --global"; do
    run "$N" $args
    [ "$status" -eq 2 ]
  done
  [ ! -s "$STUB_LOG" ]
}

@test "test.sh ne fait qu'une lecture" {
  run "$REPO/catalog/n8n/test.sh"
  [ "$status" -eq 0 ]
  [ "$(grep -c "^n8n-cli" "$STUB_LOG")" -eq 1 ]
  grep -q "workflow list" "$STUB_LOG"
}

@test "refuse les options qui redirigent la clé ou l'écrivent sur disque" {
  for args in "config:set-api-key x" "workflow list --apiKey=x" "workflow list -k x" "workflow list -khello" \
              "workflow list -u https://autre" "workflow list -uhttps://autre" "workflow list --url=https://autre" "workflow list --url https://autre"; do
    run "$N" $args
    [ "$status" -eq 2 ] || { echo "accepté : $args"; return 1; }
  done
  [ ! -s "$STUB_LOG" ]
}

@test "installe les dépendances verrouillées une seule fois, sans la clé" {
  "$N" workflow list
  "$N" workflow list
  [ "$(grep -c "^npm " "$STUB_LOG")" -eq 1 ]
  grep -qx "npm ci --omit=dev --ignore-scripts --no-audit --no-fund | key=" "$STUB_LOG"
  [ "$(jq -r '.packages["node_modules/@n8n/cli"].version' "$REPO/catalog/n8n/package-lock.json")" = 0.28.0 ]
}

@test "ignore une adresse n8n héritée de l'environnement" {
  N8N_URL=https://autre.example run "$N" workflow list
  [ "$status" -eq 0 ]
  grep -q "url=https://n8n.exemple.ch " "$STUB_LOG"
}

@test "n8n : aucun nom propre à l'utilisateur" {
  assert_no_personal_data "$REPO/catalog/n8n"
}

@test "n8n : refuse une adresse qui n'est pas en https" {
  set_setting n8n url http://n8n.exemple.ch
  run "$N" workflow list
  [ "$status" -eq 2 ]
  [ ! -s "$STUB_LOG" ]
}
