#!/usr/bin/env bats
load helpers
load contract

MACHINE_TOKEN_VAR=PROTON_PASS_PERSONAL_ACCESS_TOKEN

setup() {
  setup_sandbox
  add_profile proton
  export FAKE_STORE="$BATS_TEST_TMPDIR/coffre"
  mkdir -p "$FAKE_STORE"
  stub security 'echo faux-token-de-test'
  # Faux Proton Pass : un dossier par élément, un fichier par champ. Journalise ses arguments,
  # garde une copie du fichier --env-file reçu et ses droits.
  cat > "$STUBS/pass-cli" <<'STUB'
#!/usr/bin/env bash
echo "pass-cli $* | reason=${PROTON_PASS_AGENT_REASON:-} | session=${PROTON_PASS_SESSION_DIR:-}" >> "$STUB_LOG"
case "$1 ${2:-}" in
  "info "*) exit 0 ;;
  "item list")
    for d in "$FAKE_STORE"/*/; do [ -d "$d" ] && basename "$d"; done \
      | jq -R . | jq -s '{items: map({title: ., state: "Active", id: ("I-" + .), share_id: "S1"})}' ;;
  "item view")
    title="${6#I-}"
    fields="$(ls "$FAKE_STORE/$title" | jq -R '{name: ., content: {Hidden: "x"}}' | jq -s .)"
    printf '{"attachments":[],"item":{"content":{"note":"","extra_fields":[],"content":{"Custom":{"sections":[{"section_fields":%s}]}}}}}' "$fields" ;;
  "item create")
    in="$(cat)"
    if [ -e "$BATS_TEST_TMPDIR/backend-fails" ]; then printf '%s' "$in" >&2; printf '%s' "$in"; exit 1; fi
    title="$(printf '%s' "$in" | jq -r .title)"
    field="$(printf '%s' "$in" | jq -r '.sections[0].fields[0].field_name')"
    mkdir -p "$FAKE_STORE/$title"
    printf '%s' "$in" | jq -j '.sections[0].fields[0].value' > "$FAKE_STORE/$title/$field" ;;
  "item trash") ;;
  "run --env-file")
    env_file="$3"
    cp "$env_file" "$BATS_TEST_TMPDIR/env-recu"
    stat -f %Lp "$env_file" > "$BATS_TEST_TMPDIR/env-droits"
    shift 4
    while IFS= read -r line; do
      var="${line%%=*}"; ref="${line#*=}"; ref="${ref#pass://}"
      vault="${ref%%/*}"; rest="${ref#*/}"; item="${rest%%/*}"; field="${rest#*/}"
      if [ "$vault" != Cockpit ] || [ ! -f "$FAKE_STORE/$item/$field" ]; then
        echo "référence introuvable" >&2; exit 1
      fi
      value="$(cat "$FAKE_STORE/$item/$field"; printf x)"
      export "$var=${value%x}"
    done < "$env_file"
    exec "$@" ;;
esac
exit 0
STUB
  chmod +x "$STUBS/pass-cli"
}

fake_secret() { mkdir -p "$FAKE_STORE/$1"; printf '%s' "$3" > "$FAKE_STORE/$1/$2"; }
fake_value() { cat "$FAKE_STORE/$1/$2"; }
fake_backend_fails() { touch "$BATS_TEST_TMPDIR/backend-fails"; }

@test "contract_run_injects" { contract_run_injects; }
@test "contract_run_propagates_status" { contract_run_propagates_status; }
@test "contract_multiline_value" { contract_multiline_value; }
@test "contract_store_no_argv_leak" { contract_store_no_argv_leak; }
@test "contract_store_refuses_duplicate" { contract_store_refuses_duplicate; }
@test "contract_error_no_value_leak" { contract_error_no_value_leak; }
@test "contract_machine_token_hidden" { contract_machine_token_hidden; }
@test "contract_all_tokens_hidden" { contract_all_tokens_hidden; }

@test "capacités de Proton" {
  provider_call provider_capabilities
  [ "$status" -eq 0 ]
  [ "$output" = $'masks_output=oui\naudit_log=oui\nmulti_machine=oui' ]
}

@test "run : fichier temporaire 0600 sous l'état de Cockpit, supprimé après" {
  fake_secret demo-test token x
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/env-droits")" = 600 ]
  grep -q "pass-cli run --env-file $HOME/Library/Application Support/cockpit/run/" "$STUB_LOG"
  [ -z "$(ls -A "$HOME/Library/Application Support/cockpit/run")" ]
}

@test "run : fichier temporaire supprimé même si la commande échoue" {
  fake_secret demo-test token x
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  provider_call provider_run "$CONTRACT_ENV" -- false
  [ "$status" -eq 1 ]
  [ -z "$(ls -A "$HOME/Library/Application Support/cockpit/run")" ]
}

@test "run : la commande passe par env -u du jeton machine, session de l'agent" {
  fake_secret demo-test token x
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  provider_call provider_run "$CONTRACT_ENV" -- true
  grep -qE " -- env (-u [A-Za-z0-9_]+ )+true \| .*session=$HOME/Library/Application Support/cockpit/pass-session$" "$STUB_LOG"
  grep -q " -u PROTON_PASS_PERSONAL_ACCESS_TOKEN .*true |" "$STUB_LOG"
}

@test "run : coffre lu dans le profil" {
  jq '.provider.vault = "Autre coffre"' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$(cat "$BATS_TEST_TMPDIR/env-recu")" = "DEMO_TOKEN=pass://Autre coffre/demo-test/token" ]
}

@test "store puis run : valeur piégée intacte de bout en bout" {
  value="$(printf 'a b\nc=d "e" $f `g` \\h')"
  printf '%s' "$value" > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test cle < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 0 ]
  _contract_env 'DEMO_CLE=cockpit://demo-test/cle'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'printf %s "$DEMO_CLE" > "$CONTRACT_OUT"'
  [ "$status" -eq 0 ]
  [ "$(cat "$CONTRACT_OUT")" = "$value" ]
}

@test "store --replace remplace la valeur" {
  fake_secret demo-test token ancienne
  printf 'nouvelle' > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test token --replace < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 0 ]
  [ "$(fake_value demo-test token)" = nouvelle ]
  grep -q "item trash --share-id S1 --item-id I-demo-test" "$STUB_LOG"
}

@test "verify : référence résolue ou non, sans rien afficher" {
  fake_secret demo-test token secret-a-ne-pas-afficher
  provider_call provider_verify demo-test token
  [ "$status" -eq 0 ]
  [[ "$output" != *secret-a-ne-pas-afficher* ]]
  provider_call provider_verify demo-test autre
  [ "$status" -eq 1 ]
  [[ "$output" == *"pass://Cockpit/demo-test/autre ne se résout pas"* ]]
}

@test "session refusée dans le bac à sable de Codex, sans appel à Proton" {
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  CODEX_SANDBOX=seatbelt provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -eq 6 ]
  [ ! -s "$STUB_LOG" ]
}
