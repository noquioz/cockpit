#!/usr/bin/env bats
load helpers
load contract

# Le trousseau n'a pas de jeton machine : le contrat vérifie ici qu'une variable de jeton
# d'un autre fournisseur, héritée de l'environnement, n'atteint pas la commande.
MACHINE_TOKEN_VAR=PROTON_PASS_PERSONAL_ACCESS_TOKEN

setup() {
  setup_sandbox
  add_profile keychain
  export FAKE_KC="$BATS_TEST_TMPDIR/trousseau"
  mkdir -p "$FAKE_KC"
  # Faux « security » : une entrée par fichier (service et compte), valeur telle que rangée.
  # « security -i » lit une ligne add-generic-password sur l'entrée standard.
  cat > "$STUBS/security" <<'STUB'
#!/usr/bin/env bash
echo "security $*" >> "$STUB_LOG"
[ ! -e "$BATS_TEST_TMPDIR/keychain-locked" ] || exit 36
entry() { printf '%s/%s' "$FAKE_KC" "$(printf '%s@%s' "$1" "$2" | tr '/' '%')"; }
if [ "${1:-}" = -i ]; then
  line="$(cat)"
  if [ -e "$BATS_TEST_TMPDIR/backend-fails" ]; then printf '%s' "$line" >&2; printf '%s' "$line"; exit 0; fi
  service="$(printf '%s' "$line" | sed -n 's/.* -s "\([^"]*\)".*/\1/p')"
  account="$(printf '%s' "$line" | sed -n 's/.* -a "\([^"]*\)".*/\1/p')"
  value="$(printf '%s' "$line" | sed -n 's/.* -w "\([^"]*\)".*/\1/p')"
  printf '%s' "$value" > "$(entry "$service" "$account")"
  exit 0
fi
case "$1" in
  find-generic-password)
    shift; service=""; account=""; want=""
    while [ $# -gt 0 ]; do
      case "$1" in -s) service="$2"; shift ;; -a) account="$2"; shift ;; -w) want=1 ;; esac
      shift
    done
    [ -f "$(entry "$service" "$account")" ] || exit 44
    [ -z "$want" ] || { cat "$(entry "$service" "$account")"; echo; } ;;
esac
exit 0
STUB
  chmod +x "$STUBS/security"
}

# Les valeurs sont rangées en base64 sur une seule ligne, comme le fait l'adaptateur.
fake_secret() {
  printf '%s' "$3" | base64 | tr -d '\n' > "$FAKE_KC/cockpit-secret@$1%$2"
}
fake_value() { base64 -D < "$FAKE_KC/cockpit-secret@$1%$2"; }
fake_backend_fails() { touch "$BATS_TEST_TMPDIR/backend-fails"; }

@test "contract_run_injects" { contract_run_injects; }
@test "contract_run_propagates_status" { contract_run_propagates_status; }
@test "contract_multiline_value" { contract_multiline_value; }
@test "contract_store_no_argv_leak" { contract_store_no_argv_leak; }
@test "contract_store_refuses_duplicate" { contract_store_refuses_duplicate; }
@test "contract_error_no_value_leak" { contract_error_no_value_leak; }
@test "contract_machine_token_hidden" { contract_machine_token_hidden; }
@test "contract_all_tokens_hidden" { contract_all_tokens_hidden; }

@test "capacités du trousseau" {
  provider_call provider_capabilities
  [ "$status" -eq 0 ]
  [ "$output" = $'masks_output=non\naudit_log=non\nmulti_machine=non' ]
}

@test "valeur avec octets non ASCII, saut de ligne final et accents intacte" {
  local value
  value="$(printf 'clé « ünï » 日本\n\nfin\n\n'; printf x)"; value="${value%x}"
  printf '%s' "$value" > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test cle < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 0 ]
  _contract_env 'DEMO_CLE=cockpit://demo-test/cle'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'printf %s "$DEMO_CLE" > "$CONTRACT_OUT"'
  [ "$status" -eq 0 ]
  cmp "$CONTRACT_OUT" "$BATS_TEST_TMPDIR/entree"
}

@test "store : le trousseau reçoit service cockpit-secret, compte élément/champ, valeur encodée" {
  printf 'secret=42' > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test token < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 0 ]
  [ -f "$FAKE_KC/cockpit-secret@demo-test%token" ]
  [ "$(cat "$FAKE_KC/cockpit-secret@demo-test%token")" = "$(printf 'secret=42' | base64)" ]
}

@test "store --replace remplace l'entrée existante" {
  fake_secret demo-test token ancienne
  printf 'nouvelle' > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test token --replace < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 0 ]
  [ "$(fake_value demo-test token)" = nouvelle ]
}

@test "store : saisie vide refusée" {
  : > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test token < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 2 ]
  [ ! -e "$FAKE_KC/cockpit-secret@demo-test%token" ]
}

@test "run : référence absente, code 1 et message nommant élément/champ" {
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'echo lancée > "$CONTRACT_OUT"'
  [ "$status" -eq 1 ]
  [[ "$output" == *"demo-test/token"* ]]
  [ ! -e "$CONTRACT_OUT" ]
}

@test "run : fichier de références invalide, code 2" {
  _contract_env 'pas une référence'
  provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -eq 2 ]
}

@test "run : trousseau verrouillé, code 3 et message" {
  fake_secret demo-test token x
  touch "$BATS_TEST_TMPDIR/keychain-locked"
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -eq 3 ]
  [[ "$output" == *"Trousseau verrouillé"* ]]
}

@test "run : les jetons machine de tous les fournisseurs sont retirés, aucune valeur en argument" {
  fake_secret demo-test token valeur-sentinelle-42
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  export OP_SERVICE_ACCOUNT_TOKEN=a BWS_ACCESS_TOKEN=b PROTON_PASS_PERSONAL_ACCESS_TOKEN=c
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'env > "$CONTRACT_OUT"'
  [ "$status" -eq 0 ]
  ! grep -q 'OP_SERVICE_ACCOUNT_TOKEN\|BWS_ACCESS_TOKEN\|PROTON_PASS_PERSONAL_ACCESS_TOKEN' "$CONTRACT_OUT" || false
  ! grep -q valeur-sentinelle-42 "$STUB_LOG" || false
}

@test "run : l'entrée standard reste celle de la commande" {
  fake_secret demo-test token x
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done
provider_load; printf donnee | provider_run "$1" -- sh -c "cat > \"\$CONTRACT_OUT\""' "$REPO" "$CONTRACT_ENV"
  [ "$status" -eq 0 ]
  [ "$(cat "$CONTRACT_OUT")" = donnee ]
}

@test "run : entrée du trousseau non base64, code 1, Valeur illisible, commande non lancée" {
  printf 'a!b' > "$FAKE_KC/cockpit-secret@demo-test%token"
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'echo lancée > "$CONTRACT_OUT"'
  [ "$status" -eq 1 ]
  [[ "$output" == *"Valeur illisible"*"demo-test/token"* ]]
  [ ! -e "$CONTRACT_OUT" ]
}

@test "verify : trousseau verrouillé distinct de référence absente" {
  touch "$BATS_TEST_TMPDIR/keychain-locked"
  provider_call provider_verify demo-test token
  [ "$status" -eq 3 ]
  [[ "$output" == *"verrouillé"* ]]
  [[ "$output" != *"absente"* ]]
}

@test "session : security introuvable, code 3" {
  local bin="$BATS_TEST_TMPDIR/pathmin" t
  mkdir -p "$bin"
  for t in bash jq dirname cat sed tr base64 env mktemp date git uname rm mkdir; do
    ln -s "$(command -v $t)" "$bin/$t"
  done
  run env PATH="$bin" "$bin/bash" -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done
provider_load; provider_session' "$REPO"
  [ "$status" -eq 3 ]
  [[ "$output" == *"security introuvable"* ]]
}

@test "verify : présent ou absent" {
  fake_secret demo-test token x
  provider_call provider_verify demo-test token
  [ "$status" -eq 0 ]
  provider_call provider_verify demo-test autre
  [ "$status" -ne 0 ]
}

@test "session : trousseau verrouillé, code 3" {
  touch "$BATS_TEST_TMPDIR/keychain-locked"
  provider_call provider_session
  [ "$status" -eq 3 ]
  [[ "$output" == *"Trousseau verrouillé"* ]]
}

@test "session : trousseau ouvert, code 0" {
  provider_call provider_session
  [ "$status" -eq 0 ]
}

@test "setup et renew : rien à faire pour le trousseau" {
  provider_call provider_setup
  [ "$status" -eq 0 ]
  [[ "$output" == *"ien à faire pour le trousseau"* ]]
  provider_call provider_renew
  [ "$status" -eq 0 ]
  [[ "$output" == *"ien à faire pour le trousseau"* ]]
}

@test "doctor : trousseau vert, pas d'avertissement propre au fournisseur" {
  provider_call provider_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"✅"* ]]
  [[ "$output" != *"solution de départ"* ]]
}

@test "doctor : trousseau verrouillé, rouge" {
  touch "$BATS_TEST_TMPDIR/keychain-locked"
  provider_call provider_doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"verrouillé"* ]]
}

@test "doctor : avertissement solution de départ, pas d'erreur" {
  add_skill alpha
  echo "# instructions" > "$COCKPIT_ROOT/AGENTS.md"
  echo "/profile/" > "$COCKPIT_ROOT/.gitignore"
  init_git_root
  init_git_profile
  "$COCKPIT" link >/dev/null 2>&1
  mkdir -p "$HOME/Library/Logs/cockpit"
  now="$(date +%Y-%m-%dT%H:%M:%S)"
  printf '%s moteur OK abc1234\n%s profil OK def5678\n' "$now" "$now" > "$HOME/Library/Logs/cockpit/pull.log"
  stub launchctl 'exit 0'
  run "$COCKPIT" doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"❌"* ]]
  [[ "$output" == *"solution de départ"* ]]
  [ "$(grep -o 'solution de départ' <<<"$output" | wc -l | tr -d ' ')" -eq 1 ]
}

@test "bac à sable de Codex : session, store et run répondent 6 sans toucher au trousseau" {
  fake_secret demo-test token x
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  : > "$STUB_LOG"
  CODEX_SANDBOX=seatbelt provider_call provider_session
  [ "$status" -eq 6 ]
  [[ "$output" == *"bac à sable de Codex"* ]]
  printf 'nouvelle' > "$BATS_TEST_TMPDIR/entree"
  CODEX_SANDBOX=seatbelt provider_call provider_store demo-test autre < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 6 ]
  [ ! -e "$FAKE_KC/cockpit-secret@demo-test%autre" ]
  CODEX_SANDBOX=seatbelt provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -eq 6 ]
  [ ! -s "$STUB_LOG" ]
}

@test "bac à sable de Codex : doctor rouge sans toucher au trousseau" {
  : > "$STUB_LOG"
  CODEX_SANDBOX=seatbelt provider_call provider_doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"bac à sable de Codex"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "keychain_put : security -i en échec ne recopie jamais la valeur, même sur la sortie d'erreur" {
  fake_backend_fails
  printf 'c2VudGluZWxsZS00Mg==' > "$BATS_TEST_TMPDIR/entree"
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done
keychain_put cockpit-secret demo-test/token' "$REPO" < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 1 ]
  [[ "$output" == *"pas pu être enregistrée"* ]]
  [[ "$output" != *c2VudGluZWxsZS00Mg* ]]
}

# --- COCKPIT_KEYCHAIN : trousseau d'essai, jamais celui de la session ---

_logging_security() {
  stub security '
echo "argv: $*" >> "$STUB_LOG"
if [ "${1:-}" = -i ]; then echo "stdin: $(cat)" >> "$STUB_LOG"; exit 0; fi
case "$1" in find-generic-password) case " $* " in *" -w "*) echo valeur ;; esac ;; esac
exit 0'
}

@test "COCKPIT_KEYCHAIN : lecture, existence et suppression reçoivent le chemin en dernier argument" {
  _logging_security
  export COCKPIT_KEYCHAIN="$BATS_TEST_TMPDIR/essai.keychain-db"
  run_strict keychain_get svc acc
  [ "$status" -eq 0 ]
  run_strict keychain_has svc acc
  [ "$status" -eq 0 ]
  run_strict _security delete-generic-password -s svc -a acc
  grep -qF "argv: find-generic-password -s svc -a acc -w $COCKPIT_KEYCHAIN" "$STUB_LOG"
  grep -qF "argv: find-generic-password -s svc -a acc $COCKPIT_KEYCHAIN" "$STUB_LOG"
  grep -qF "argv: delete-generic-password -s svc -a acc $COCKPIT_KEYCHAIN" "$STUB_LOG"
}

@test "COCKPIT_KEYCHAIN : l'écriture par security -i reçoit le chemin entre guillemets, la valeur reste hors des arguments" {
  _logging_security
  export COCKPIT_KEYCHAIN="$BATS_TEST_TMPDIR/essai.keychain-db"
  run_strict keychain_put svc acc <<< "valeur-secrete-42"
  grep -qF "argv: -i" "$STUB_LOG"
  grep -qF "stdin: add-generic-password -U -s \"svc\" -a \"acc\" -w \"valeur-secrete-42\" \"$COCKPIT_KEYCHAIN\"" "$STUB_LOG"
  ! grep -q '^argv:.*valeur-secrete-42' "$STUB_LOG" || false
}

@test "COCKPIT_KEYCHAIN : un chemin avec guillemet ou barre oblique inverse est refusé pour l'écriture" {
  _logging_security
  export COCKPIT_KEYCHAIN="$BATS_TEST_TMPDIR/ess\"ai"
  run_strict keychain_put svc acc <<< "valeur"
  [ "$status" -ne 0 ]
  ! grep -q '^stdin:' "$STUB_LOG" || false
}

@test "COCKPIT_KEYCHAIN : le fournisseur trousseau et la sonde passent par le trousseau d'essai" {
  _logging_security
  export COCKPIT_KEYCHAIN="$BATS_TEST_TMPDIR/essai.keychain-db"
  provider_call provider_verify demo-test token
  grep -qF "argv: find-generic-password -s cockpit-secret -a cockpit-sonde $COCKPIT_KEYCHAIN" "$STUB_LOG"
  grep -qF "argv: find-generic-password -s cockpit-secret -a demo-test/token $COCKPIT_KEYCHAIN" "$STUB_LOG"
}

@test "sans COCKPIT_KEYCHAIN : arguments inchangés" {
  _logging_security
  unset COCKPIT_KEYCHAIN
  run_strict keychain_get svc acc
  grep -qx "argv: find-generic-password -s svc -a acc -w" "$STUB_LOG"
}
