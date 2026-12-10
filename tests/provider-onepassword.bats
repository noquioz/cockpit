#!/usr/bin/env bats
load helpers
load contract

MACHINE_TOKEN_VAR=OP_SERVICE_ACCOUNT_TOKEN

setup() {
  setup_sandbox
  add_profile onepassword
  export FAKE_STORE="$BATS_TEST_TMPDIR/coffre"
  export FAKE_KC="$BATS_TEST_TMPDIR/trousseau"
  mkdir -p "$FAKE_STORE" "$FAKE_KC"
  # Faux trousseau : une entrée par fichier. « security -i » lit une ligne add-generic-password.
  cat > "$STUBS/security" <<'STUB'
#!/usr/bin/env bash
echo "security $*" >> "$STUB_LOG"
entry() { printf '%s/%s@%s' "$FAKE_KC" "$1" "$2"; }
if [ "${1:-}" = -i ]; then
  line="$(cat)"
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
  # Jeton du service account déjà rangé (Mac initialisé).
  printf 'ops_faux-jeton' > "$FAKE_KC/cockpit-onepassword-sa@cockpit-testmac"
  # Faux op : un dossier par élément, un fichier par champ. Journalise ses arguments et le
  # jeton de service account qu'il reçoit dans son environnement.
  cat > "$STUBS/op" <<'STUB'
#!/usr/bin/env bash
echo "op $* | sa=${OP_SERVICE_ACCOUNT_TOKEN:-}" >> "$STUB_LOG"
T="$BATS_TEST_TMPDIR"
case "$1 ${2:-}" in
  "whoami "*)
    if [ -n "${OP_SERVICE_ACCOUNT_TOKEN:-}" ]; then
      [ ! -e "$T/sa-revoked" ] || { echo "token revoked" >&2; exit 1; }
    else
      [ -e "$T/personal-session" ] || { echo "not signed in" >&2; exit 1; }
    fi ;;
  "vault get")
    [ "$3" = Cockpit ] || [ -e "$T/vault-$3" ] || exit 1 ;;
  "vault create")
    touch "$T/vault-$3" ;;
  "service-account create")
    echo "ops_nouveau-jeton-sa" ;;
  "item list")
    for d in "$FAKE_STORE"/*/; do [ -d "$d" ] && basename "$d"; done \
      | jq -R . | jq -s 'map({id: ("I-" + .), title: .})' ;;
  "item get")
    title="${3#I-}"
    for f in "$FAKE_STORE/$title"/*; do
      [ -f "$f" ] || continue
      jq -n --arg l "$(basename "$f")" --rawfile v "$f" '{label: $l, type: "CONCEALED", value: $v}'
    done | jq -s --rawfile n <(cat "$T/note-$title" 2>/dev/null || true) \
      '{fields: ([{id: "notesPlain", label: "notesPlain", purpose: "NOTES", type: "STRING", value: $n}] + .)}' ;;
  "item create")
    in="$(cat)"
    printf '%s' "$in" > "$T/modele-recu"
    if [ -e "$T/backend-fails" ] || [ -e "$T/read-only" ]; then printf '%s' "$in" >&2; printf '%s' "$in"; exit 1; fi
    title="$(printf '%s' "$in" | jq -r .title)"
    field="$(printf '%s' "$in" | jq -r '.fields[] | select(.type == "CONCEALED") | .label')"
    mkdir -p "$FAKE_STORE/$title"
    printf '%s' "$in" | jq -j '.fields[] | select(.type == "CONCEALED") | .value' > "$FAKE_STORE/$title/$field" ;;
  "item delete") ;;
  "read "*)
    ref="${2#op://}"; vault="${ref%%/*}"; rest="${ref#*/}"; item="${rest%%/*}"; field="${rest#*/}"
    [ "$vault" = Cockpit ] && [ -f "$FAKE_STORE/$item/$field" ] || { echo "introuvable" >&2; exit 1; }
    cat "$FAKE_STORE/$item/$field" ;;
  "run --env-file")
    env_file="$3"
    cp "$env_file" "$T/env-recu"
    stat -f %Lp "$env_file" > "$T/env-droits"
    shift 4
    while IFS= read -r line; do
      var="${line%%=*}"; ref="${line#*=}"; ref="${ref#op://}"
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
  chmod +x "$STUBS/op"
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

@test "capacités de 1Password" {
  provider_call provider_capabilities
  [ "$status" -eq 0 ]
  [ "$output" = $'masks_output=oui\naudit_log=oui\nmulti_machine=oui' ]
}

@test "run : références traduites en op://, fichier 0600 sous l'état de Cockpit, supprimé après" {
  fake_secret demo-test token x
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/env-recu")" = "DEMO_TOKEN=op://Cockpit/demo-test/token" ]
  [ "$(cat "$BATS_TEST_TMPDIR/env-droits")" = 600 ]
  grep -q "op run --env-file $HOME/Library/Application Support/cockpit/run/" "$STUB_LOG"
  [ -z "$(ls -A "$HOME/Library/Application Support/cockpit/run")" ]
}

@test "run : jeton lu dans le trousseau et passé seulement à op, jamais en argument" {
  fake_secret demo-test token x
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  export BWS_ACCESS_TOKEN=b PROTON_PASS_PERSONAL_ACCESS_TOKEN=c OP_SESSION_perso=d
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'env > "$CONTRACT_OUT"'
  [ "$status" -eq 0 ]
  grep -q "^op run .* | sa=ops_faux-jeton$" "$STUB_LOG"
  ! grep -q "^op .*ops_faux-jeton.* |" "$STUB_LOG" || false
  grep -q " -- env -u OP_SERVICE_ACCOUNT_TOKEN " "$STUB_LOG"
  ! grep -q 'OP_SERVICE_ACCOUNT_TOKEN\|BWS_ACCESS_TOKEN\|PROTON_PASS_PERSONAL_ACCESS_TOKEN\|OP_SESSION_perso' "$CONTRACT_OUT" || false
}

@test "run : fichier temporaire supprimé même si la commande échoue" {
  fake_secret demo-test token x
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  provider_call provider_run "$CONTRACT_ENV" -- false
  [ "$status" -eq 1 ]
  [ -z "$(ls -A "$HOME/Library/Application Support/cockpit/run")" ]
}

@test "run : coffre lu dans le profil" {
  jq '.provider.vault = "Autre coffre"' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$(cat "$BATS_TEST_TMPDIR/env-recu")" = "DEMO_TOKEN=op://Autre coffre/demo-test/token" ]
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

@test "session : Machine non initialisée, code 3 sans appel à op" {
  rm -f "$FAKE_KC/cockpit-onepassword-sa@cockpit-testmac"
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -eq 3 ]
  [[ "$output" == *"cockpit setup"* ]]
  ! grep -q '^op ' "$STUB_LOG" || false
}

@test "session : jeton expiré ou révoqué, code 4" {
  touch "$BATS_TEST_TMPDIR/sa-revoked"
  provider_call provider_session
  [ "$status" -eq 4 ]
  [[ "$output" == *"cockpit renew"* ]]
}

@test "session refusée dans le bac à sable de Codex, sans appel à op" {
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  CODEX_SANDBOX=seatbelt provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -eq 6 ]
  ! grep -q '^op ' "$STUB_LOG" || false
}

@test "store : modèle JSON sur l'entrée standard, champ caché, aucune valeur en argument" {
  printf 'valeur-sentinelle-42' > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test token < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 0 ]
  grep -q "^op item create --vault Cockpit - | sa=ops_faux-jeton$" "$STUB_LOG"
  [ "$(jq -r '.title' "$BATS_TEST_TMPDIR/modele-recu")" = demo-test ]
  [ "$(jq -r '.fields[] | select(.label == "token") | .type' "$BATS_TEST_TMPDIR/modele-recu")" = CONCEALED ]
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

@test "store --replace : crée le nouveau puis archive l'ancien, note conservée" {
  fake_secret demo-test token ancienne
  printf 'Note utile' > "$BATS_TEST_TMPDIR/note-demo-test"
  printf 'nouvelle' > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test token --replace < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 0 ]
  [ "$(fake_value demo-test token)" = nouvelle ]
  [ "$(jq -r '.fields[] | select(.id == "notesPlain") | .value' "$BATS_TEST_TMPDIR/modele-recu")" = "Note utile" ]
  grep -q "op item delete I-demo-test --vault Cockpit --archive" "$STUB_LOG"
  [ "$(grep -n 'op item create' "$STUB_LOG" | cut -d: -f1)" -lt "$(grep -n 'op item delete' "$STUB_LOG" | cut -d: -f1)" ]
  ! grep -q "op item edit" "$STUB_LOG" || false
}

@test "store --replace : refusé si l'ancien élément contient d'autres champs" {
  fake_secret demo-test token ancienne
  fake_secret demo-test autre x
  printf 'nouvelle' > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test token --replace < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 1 ]
  [[ "$output" == *"autre"* ]]
  [ "$(fake_value demo-test token)" = ancienne ]
  ! grep -q "op item create" "$STUB_LOG" || false
}

@test "store sans write_items : code 1, renvoi vers l'app 1Password, rien d'affiché de la valeur" {
  touch "$BATS_TEST_TMPDIR/read-only"
  printf 'valeur-sentinelle-42' > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test token < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 1 ]
  [[ "$output" == *"write_items"* ]]
  [[ "$output" == *"app 1Password"*"Cockpit"*"demo-test"*"token"* ]]
  [[ "$output" != *valeur-sentinelle-42* ]]
}

@test "verify : référence résolue ou non, sans rien afficher" {
  fake_secret demo-test token secret-a-ne-pas-afficher
  provider_call provider_verify demo-test token
  [ "$status" -eq 0 ]
  [[ "$output" != *secret-a-ne-pas-afficher* ]]
  provider_call provider_verify demo-test autre
  [ "$status" -eq 1 ]
  [[ "$output" == *"op://Cockpit/demo-test/autre ne se résout pas"* ]]
}

@test "setup : crée le service account en lecture seule et range son jeton dans le trousseau sans l'afficher" {
  rm -f "$FAKE_KC/cockpit-onepassword-sa@cockpit-testmac"
  touch "$BATS_TEST_TMPDIR/personal-session"
  printf 'non\n' > "$BATS_TEST_TMPDIR/reponse"
  provider_call provider_setup < "$BATS_TEST_TMPDIR/reponse"
  [ "$status" -eq 0 ]
  grep -q "^op service-account create cockpit-testmac --vault Cockpit:read_items --expires-in .* --raw | sa=$" "$STUB_LOG"
  [ "$(cat "$FAKE_KC/cockpit-onepassword-sa@cockpit-testmac")" = ops_nouveau-jeton-sa ]
  [[ "$output" != *ops_nouveau-jeton-sa* ]]
  ! grep -q "ops_nouveau-jeton-sa" <(grep -v '^security -i' "$STUB_LOG") || false
}

@test "setup : write_items seulement si l'utilisateur répond oui" {
  rm -f "$FAKE_KC/cockpit-onepassword-sa@cockpit-testmac"
  touch "$BATS_TEST_TMPDIR/personal-session"
  provider_call provider_setup < /dev/null
  [ "$status" -eq 0 ]
  grep -q "service-account create .*--vault Cockpit:read_items " "$STUB_LOG"
  ! grep -q "write_items" "$STUB_LOG" || false
  rm -f "$FAKE_KC/cockpit-onepassword-sa@cockpit-testmac"
  : > "$STUB_LOG"
  printf 'oui\n' > "$BATS_TEST_TMPDIR/reponse"
  provider_call provider_setup < "$BATS_TEST_TMPDIR/reponse"
  [ "$status" -eq 0 ]
  grep -q "service-account create .*--vault Cockpit:read_items,write_items " "$STUB_LOG"
}

@test "setup : crée le coffre s'il manque" {
  rm -f "$FAKE_KC/cockpit-onepassword-sa@cockpit-testmac"
  touch "$BATS_TEST_TMPDIR/personal-session"
  jq '.provider.vault = "Neuf"' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  provider_call provider_setup < /dev/null
  [ "$status" -eq 0 ]
  grep -q "^op vault create Neuf | sa=$" "$STUB_LOG"
  grep -q "service-account create .*--vault Neuf:read_items " "$STUB_LOG"
}

@test "setup : sans session personnelle, message clair et rien de créé" {
  rm -f "$FAKE_KC/cockpit-onepassword-sa@cockpit-testmac"
  provider_call provider_setup < /dev/null
  [ "$status" -ne 0 ]
  [[ "$output" == *"op signin"* ]]
  ! grep -q "service-account create" "$STUB_LOG" || false
}

@test "setup : jeton existant et valide, rien de recréé" {
  provider_call provider_setup < /dev/null
  [ "$status" -eq 0 ]
  ! grep -q "service-account create" "$STUB_LOG" || false
  [ "$(cat "$FAKE_KC/cockpit-onepassword-sa@cockpit-testmac")" = ops_faux-jeton ]
}

@test "renew : crée un nouveau service account et rappelle de révoquer l'ancien" {
  touch "$BATS_TEST_TMPDIR/personal-session"
  provider_call provider_renew < /dev/null
  [ "$status" -eq 0 ]
  grep -q "^op service-account create cockpit-testmac --vault Cockpit:read_items " "$STUB_LOG"
  [ "$(cat "$FAKE_KC/cockpit-onepassword-sa@cockpit-testmac")" = ops_nouveau-jeton-sa ]
  [[ "$output" == *"évoque"*"ancien"* ]]
  [[ "$output" != *ops_nouveau-jeton-sa* ]]
}

OP_PERMS_FILE_REL="Library/Application Support/cockpit/onepassword-droits"

@test "setup : droits du service account notés sur cette machine" {
  rm -f "$FAKE_KC/cockpit-onepassword-sa@cockpit-testmac"
  touch "$BATS_TEST_TMPDIR/personal-session"
  printf 'oui\n' > "$BATS_TEST_TMPDIR/reponse"
  provider_call provider_setup < "$BATS_TEST_TMPDIR/reponse"
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/$OP_PERMS_FILE_REL")" = read_items,write_items ]
}

@test "renew : réponse vide, le droit d'écriture actuel est repris" {
  touch "$BATS_TEST_TMPDIR/personal-session"
  mkdir -p "$(dirname "$HOME/$OP_PERMS_FILE_REL")"
  echo read_items,write_items > "$HOME/$OP_PERMS_FILE_REL"
  provider_call provider_renew < /dev/null
  [ "$status" -eq 0 ]
  grep -q "^op service-account create cockpit-testmac --vault Cockpit:read_items,write_items " "$STUB_LOG"
  [[ "$output" == *"[O/n]"* ]]
  [ "$(cat "$HOME/$OP_PERMS_FILE_REL")" = read_items,write_items ]
}

@test "renew : lecture seule actuelle, réponse vide, reste en lecture seule" {
  touch "$BATS_TEST_TMPDIR/personal-session"
  mkdir -p "$(dirname "$HOME/$OP_PERMS_FILE_REL")"
  echo read_items > "$HOME/$OP_PERMS_FILE_REL"
  provider_call provider_renew < /dev/null
  [ "$status" -eq 0 ]
  grep -q "^op service-account create cockpit-testmac --vault Cockpit:read_items " "$STUB_LOG"
}

@test "renew : droit actuel inconnu, la question le dit et la lecture seule est annoncée" {
  touch "$BATS_TEST_TMPDIR/personal-session"
  provider_call provider_renew < /dev/null
  [ "$status" -eq 0 ]
  grep -q "^op service-account create cockpit-testmac --vault Cockpit:read_items " "$STUB_LOG"
  [[ "$output" == *"inconnu"* ]]
  [[ "$output" == *"Lecture seule"* ]]
}

@test "install : brew install --cask 1password-cli si op manque" {
  local bin="$BATS_TEST_TMPDIR/pathmin" t
  mkdir -p "$bin"
  for t in bash jq dirname cat sed tr env mktemp date git uname rm mkdir; do
    ln -s "$(command -v $t)" "$bin/$t"
  done
  printf '#!/bin/bash\necho "brew $*" >> "$STUB_LOG"\n' > "$bin/brew"
  chmod +x "$bin/brew"
  run env PATH="$bin" "$bin/bash" -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done
provider_load; provider_install' "$REPO"
  [ "$status" -eq 0 ]
  grep -q "^brew install --cask 1password-cli$" "$STUB_LOG"
}

@test "doctor : session, coffre et noms uniques au vert" {
  fake_secret demo-test token x
  provider_call provider_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"Session du service account cockpit-testmac"* ]]
  [[ "$output" == *"Coffre « Cockpit » accessible"* ]]
  [[ "$output" == *"Noms des éléments du coffre uniques"* ]]
  [[ "$output" != *"❌"* ]]
}

@test "doctor : doublons de titres et jeton révoqué en rouge" {
  # Deux éléments de même titre renvoyés par item list.
  mv "$STUBS/op" "$STUBS/op-vrai"
  cat > "$STUBS/op" <<'STUB'
#!/usr/bin/env bash
if [ "$1 $2" = "item list" ]; then echo '[{"id":"A","title":"dup"},{"id":"B","title":"dup"}]'; exit 0; fi
exec "$(dirname "$0")/op-vrai" "$@"
STUB
  chmod +x "$STUBS/op"
  provider_call provider_doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"dup"* ]]
  touch "$BATS_TEST_TMPDIR/sa-revoked"
  provider_call provider_doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"Session du service account"* ]]
}
