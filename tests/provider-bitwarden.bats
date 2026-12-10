#!/usr/bin/env bats
load helpers
load contract

MACHINE_TOKEN_VAR=BWS_ACCESS_TOKEN

setup() {
  setup_sandbox
  add_profile bitwarden
  export FAKE_STORE="$BATS_TEST_TMPDIR/projet"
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
  # Jeton du machine account déjà rangé (Mac initialisé).
  printf '0.faux-jeton' > "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac"
  # Faux bws : un fichier par secret, nommé « élément%champ » (suffixe ~n pour un doublon).
  # Journalise ses arguments et le jeton reçu dans son environnement. En cas d'échec, il
  # recopie les valeurs sur ses sorties, comme pourrait le faire un vrai CLI.
  cat > "$STUBS/bws" <<'STUB'
#!/usr/bin/env bash
echo "bws $* | tok=${BWS_ACCESS_TOKEN:-}" >> "$STUB_LOG"
T="$BATS_TEST_TMPDIR"
secrets_json() {
  for f in "$FAKE_STORE"/*; do
    [ -f "$f" ] || continue
    name="$(basename "$f")"; name="${name%%~*}"
    jq -n --arg k "${name/\%//}" --arg id "id-$(basename "$f")" --rawfile v "$f" \
      '{object: "secret", id: $id, key: $k, value: $v, projectId: "Cockpit"}'
  done | jq -s .
}
if [ -z "${BWS_ACCESS_TOKEN:-}" ] || [ "$BWS_ACCESS_TOKEN" = jeton-refuse ] || [ -e "$T/revoked" ]; then
  echo "invalid access token $(cat "$FAKE_STORE"/* 2>/dev/null)" >&2; exit 1
fi
if [ -e "$T/backend-fails" ]; then
  secrets_json; secrets_json >&2; exit 1
fi
case "$1 ${2:-}" in
  "project list")
    if [ -f "$T/projects.json" ]; then cat "$T/projects.json"
    else echo '[{"object":"project","id":"Cockpit","name":"Cockpit"}]'; fi ;;
  "secret list")
    [ "$3" = Cockpit ] || { echo "project not found" >&2; exit 1; }
    secrets_json ;;
  "secret create"|"secret edit")
    echo "ne devrait jamais être appelé" >&2; exit 1 ;;
esac
exit 0
STUB
  chmod +x "$STUBS/bws"
}

fake_secret() { printf '%s' "$3" > "$FAKE_STORE/$1%$2"; }
fake_value() { cat "$FAKE_STORE/$1%$2"; }
fake_backend_fails() { touch "$BATS_TEST_TMPDIR/backend-fails"; }

@test "contract_run_injects" { contract_run_injects; }
@test "contract_run_propagates_status" { contract_run_propagates_status; }
@test "contract_multiline_value" { contract_multiline_value; }
# bws n'accepte la valeur qu'en argument : contract_store_no_argv_leak est remplacé par
# « store refuse et renvoie vers l'app web ». Le refus de doublon reste vrai (le refus est
# systématique et son message cite --replace pour dire qu'il ne change rien).
@test "contract_store_refuses_duplicate" { contract_store_refuses_duplicate; }
@test "contract_error_no_value_leak" { contract_error_no_value_leak; }
@test "contract_machine_token_hidden" { contract_machine_token_hidden; }
@test "contract_all_tokens_hidden" { contract_all_tokens_hidden; }

@test "store refuse et renvoie vers l'app web" {
  printf 'valeur-sentinelle-42' > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test token < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 1 ]
  [[ "$output" == *"app web Bitwarden"*"Cockpit"*"demo-test/token"* ]]
  [[ "$output" != *valeur-sentinelle-42* ]]
  ! grep -q "secret create\|secret edit" "$STUB_LOG" || false
  ! grep -q valeur-sentinelle-42 "$STUB_LOG" || false
  [ ! -e "$FAKE_STORE/demo-test%token" ]
}

@test "store --replace refuse aussi, sans appel à bws" {
  fake_secret demo-test token ancienne
  printf 'nouvelle' > "$BATS_TEST_TMPDIR/entree"
  provider_call provider_store demo-test token --replace < "$BATS_TEST_TMPDIR/entree"
  [ "$status" -eq 1 ]
  [[ "$output" == *"app web Bitwarden"* ]]
  ! grep -q '^bws ' "$STUB_LOG" || false
  [ "$(fake_value demo-test token)" = ancienne ]
}

@test "capacités de Bitwarden" {
  provider_call provider_capabilities
  [ "$status" -eq 0 ]
  [ "$output" = $'masks_output=non\naudit_log=oui\nmulti_machine=oui' ]
}

@test "run : valeur avec octets non ASCII, saut de ligne final et accents intacte" {
  local value
  value="$(printf 'clé « ünï » 日本\n\nfin = "x" $y\n\n'; printf x)"; value="${value%x}"
  printf '%s' "$value" > "$FAKE_STORE/demo-test%cle"
  printf '%s' "$value" > "$BATS_TEST_TMPDIR/attendu"
  _contract_env 'DEMO_CLE=cockpit://demo-test/cle'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'printf %s "$DEMO_CLE" > "$CONTRACT_OUT"'
  [ "$status" -eq 0 ]
  cmp "$CONTRACT_OUT" "$BATS_TEST_TMPDIR/attendu"
}

@test "run : jeton lu dans le trousseau et passé seulement à bws, jamais en argument" {
  fake_secret demo-test token x
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  export OP_SERVICE_ACCOUNT_TOKEN=a PROTON_PASS_PERSONAL_ACCESS_TOKEN=c
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'env > "$CONTRACT_OUT"'
  [ "$status" -eq 0 ]
  grep -q "^bws secret list Cockpit --output json | tok=0.faux-jeton$" "$STUB_LOG"
  ! grep -q "^bws .*0.faux-jeton.* |" "$STUB_LOG" || false
  ! grep -q 'OP_SERVICE_ACCOUNT_TOKEN\|BWS_ACCESS_TOKEN\|PROTON_PASS_PERSONAL_ACCESS_TOKEN\|faux-jeton' "$CONTRACT_OUT" || false
}

@test "run : seules les variables demandées sont exportées" {
  fake_secret demo-test token x
  fake_secret autre secret valeur-non-demandee
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'env > "$CONTRACT_OUT"'
  [ "$status" -eq 0 ]
  ! grep -q valeur-non-demandee "$CONTRACT_OUT" || false
}

@test "run : référence absente, code 1, message nommant la clé, commande non lancée" {
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'echo lancée > "$CONTRACT_OUT"'
  [ "$status" -eq 1 ]
  [[ "$output" == *"demo-test/token"* ]]
  [ ! -e "$CONTRACT_OUT" ]
}

@test "run : deux secrets de même clé, code 1, refus nommant la clé, commande non lancée" {
  fake_secret demo-test token valeur-sentinelle-un
  printf 'valeur-sentinelle-deux' > "$FAKE_STORE/demo-test%token~2"
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'echo lancée > "$CONTRACT_OUT"'
  [ "$status" -eq 1 ]
  [[ "$output" == *"Plusieurs secrets"*"demo-test/token"* ]]
  [[ "$output" != *valeur-sentinelle* ]]
  [ ! -e "$CONTRACT_OUT" ]
}

@test "run : échec de bws, message générique, sa sortie n'est jamais recopiée" {
  fake_secret demo-test token valeur-sentinelle-42
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  # La session passe, puis bws échoue en recopiant les valeurs.
  mv "$STUBS/bws" "$STUBS/bws-vrai"
  cat > "$STUBS/bws" <<'STUB'
#!/usr/bin/env bash
if [ "$1 $2" = "secret list" ]; then touch "$BATS_TEST_TMPDIR/backend-fails"; fi
exec "$(dirname "$0")/bws-vrai" "$@"
STUB
  chmod +x "$STUBS/bws"
  provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -ne 0 ]
  [[ "$output" == *"Bitwarden"* ]]
  [[ "$output" != *valeur-sentinelle-42* ]]
}

@test "run : projet lu dans le profil" {
  jq '.provider.vault = "autre-projet"' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -ne 0 ]
  grep -q "^bws secret list autre-projet --output json" "$STUB_LOG"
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

@test "run : fichier de références invalide, code 2" {
  _contract_env 'pas une référence'
  provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -eq 2 ]
}

@test "session : Machine non initialisée, code 3 sans appel à bws" {
  rm -f "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac"
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -eq 3 ]
  [[ "$output" == *"cockpit setup"* ]]
  ! grep -q '^bws ' "$STUB_LOG" || false
}

@test "run : jeton expiré ou révoqué, code 4, piste du serveur, sortie de bws jamais recopiée" {
  fake_secret demo-test token valeur-sentinelle-42
  touch "$BATS_TEST_TMPDIR/revoked"
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  provider_call provider_run "$CONTRACT_ENV" -- sh -c 'echo lancée > "$CONTRACT_OUT"'
  [ "$status" -eq 4 ]
  [[ "$output" == *"cockpit renew"* ]]
  [[ "$output" == *"BWS_SERVER_URL"*"bws config server-base"* ]]
  [[ "$output" != *valeur-sentinelle-42* ]]
  [ ! -e "$CONTRACT_OUT" ]
}

@test "run : projet inaccessible mais jeton valide, code 1 et message nommant le projet" {
  jq '.provider.vault = "autre-projet"' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -eq 1 ]
  [[ "$output" == *"autre-projet"*"inaccessible"* ]]
  grep -q '^bws project list' "$STUB_LOG"
}

@test "session : jeton présent, aucun appel réseau" {
  provider_call provider_session
  [ "$status" -eq 0 ]
  ! grep -q '^bws ' "$STUB_LOG" || false
}

@test "with-secrets réussi : un seul appel à bws" {
  fake_secret demo-test token x
  mkdir -p "$COCKPIT_ROOT/profile/secrets"
  printf 'DEMO_TOKEN=cockpit://demo-test/token\n' > "$COCKPIT_ROOT/profile/secrets/demo.env"
  export CONTRACT_OUT="$BATS_TEST_TMPDIR/sortie"
  run "$REPO/skills/secrets/scripts/with-secrets" demo -- sh -c 'printf %s "$DEMO_TOKEN" > "$CONTRACT_OUT"'
  [ "$status" -eq 0 ]
  [ "$(cat "$CONTRACT_OUT")" = x ]
  [ "$(grep -c '^bws ' "$STUB_LOG")" -eq 1 ]
  grep -q '^bws secret list Cockpit --output json' "$STUB_LOG"
}

@test "session refusée dans le bac à sable de Codex, sans appel à bws" {
  _contract_env 'DEMO_TOKEN=cockpit://demo-test/token'
  CODEX_SANDBOX=seatbelt provider_call provider_run "$CONTRACT_ENV" -- true
  [ "$status" -eq 6 ]
  ! grep -q '^bws ' "$STUB_LOG" || false
}

@test "verify : présente, absente ou en double, sans rien afficher de la valeur" {
  fake_secret demo-test token secret-a-ne-pas-afficher
  provider_call provider_verify demo-test token
  [ "$status" -eq 0 ]
  [[ "$output" != *secret-a-ne-pas-afficher* ]]
  provider_call provider_verify demo-test autre
  [ "$status" -eq 1 ]
  [[ "$output" == *"demo-test/autre"* ]]
  printf 'b' > "$FAKE_STORE/demo-test%token~2"
  provider_call provider_verify demo-test token
  [ "$status" -eq 1 ]
  [[ "$output" == *"Plusieurs secrets"* ]]
}

@test "setup : jeton saisi en mode caché, rangé dans le trousseau, projet choisi écrit dans provider.vault" {
  rm -f "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac"
  enable_skills alpha
  echo '[{"object":"project","id":"proj-a","name":"Alpha"},{"object":"project","id":"proj-b","name":"Beta"}]' \
    > "$BATS_TEST_TMPDIR/projects.json"
  printf '0.nouveau-jeton\n2\n' > "$BATS_TEST_TMPDIR/reponses"
  provider_call provider_setup < "$BATS_TEST_TMPDIR/reponses"
  [ "$status" -eq 0 ]
  grep -q 'read -rs' "$REPO/lib/providers/bitwarden.sh"
  [ "$(cat "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac")" = 0.nouveau-jeton ]
  [[ "$output" != *nouveau-jeton* ]]
  ! grep -q "^bws .*nouveau-jeton.* |" "$STUB_LOG" || false
  grep -q "^bws project list --output json | tok=0.nouveau-jeton$" "$STUB_LOG"
  [[ "$output" == *"Alpha"*"Beta"* ]]
  [ "$(jq -r .provider.vault "$COCKPIT_ROOT/profile/cockpit.json")" = proj-b ]
  [ "$(jq -r .provider.type "$COCKPIT_ROOT/profile/cockpit.json")" = bitwarden ]
  [ "$(jq -r '.skills[0]' "$COCKPIT_ROOT/profile/cockpit.json")" = alpha ]
}

@test "setup : projet choisi committé seul dans un profil git et poussé sur son distant" {
  rm -f "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac"
  init_git_profile
  echo '[{"object":"project","id":"proj-a","name":"Alpha"}]' > "$BATS_TEST_TMPDIR/projects.json"
  printf '0.nouveau-jeton\n1\n' > "$BATS_TEST_TMPDIR/reponses"
  provider_call provider_setup < "$BATS_TEST_TMPDIR/reponses"
  [ "$status" -eq 0 ]
  [ -z "$(git -C "$COCKPIT_ROOT/profile" status --porcelain)" ]
  git -C "$PORIGIN" log --format=%s main | grep -qx 'chore(profil): projet Bitwarden'
  [ "$(jq -r .provider.vault <(git -C "$PORIGIN" show main:cockpit.json))" = proj-a ]
}

@test "setup : jeton refusé par Bitwarden, rien de rangé, profil intact" {
  rm -f "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac"
  printf 'jeton-refuse\n1\n' > "$BATS_TEST_TMPDIR/reponses"
  provider_call provider_setup < "$BATS_TEST_TMPDIR/reponses"
  [ "$status" -ne 0 ]
  [ ! -e "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac" ]
  [[ "$output" != *jeton-refuse* ]]
  [[ "$output" == *"Jeton refusé"*"BWS_SERVER_URL"*"bws config server-base"* ]]
  [ "$(jq -r .provider.vault "$COCKPIT_ROOT/profile/cockpit.json")" = Cockpit ]
}

@test "setup : saisie vide, rien de rangé" {
  rm -f "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac"
  provider_call provider_setup < /dev/null
  [ "$status" -ne 0 ]
  [ ! -e "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac" ]
  ! grep -q '^bws ' "$STUB_LOG" || false
}

@test "setup : choix hors liste refusé, profil intact" {
  rm -f "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac"
  echo '[{"object":"project","id":"proj-a","name":"Alpha"},{"object":"project","id":"proj-b","name":"Beta"}]' \
    > "$BATS_TEST_TMPDIR/projects.json"
  printf '0.nouveau-jeton\n9\n' > "$BATS_TEST_TMPDIR/reponses"
  provider_call provider_setup < "$BATS_TEST_TMPDIR/reponses"
  [ "$status" -ne 0 ]
  [ "$(jq -r .provider.vault "$COCKPIT_ROOT/profile/cockpit.json")" = Cockpit ]
}

@test "setup : jeton valide et projet accessible, rien à refaire" {
  provider_call provider_setup < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"déjà en place"* ]]
  [ "$(cat "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac")" = 0.faux-jeton ]
}

@test "renew : nouveau jeton rangé, projet conservé, rappel de révoquer l'ancien" {
  printf '0.jeton-renouvele\n' > "$BATS_TEST_TMPDIR/reponses"
  provider_call provider_renew < "$BATS_TEST_TMPDIR/reponses"
  [ "$status" -eq 0 ]
  [ "$(cat "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac")" = 0.jeton-renouvele ]
  [ "$(jq -r .provider.vault "$COCKPIT_ROOT/profile/cockpit.json")" = Cockpit ]
  [[ "$output" == *"évoque"*"ancien"* ]]
  [[ "$output" != *jeton-renouvele* ]]
}

@test "install : archive officielle vérifiée par empreinte puis installée" {
  rm -f "$STUBS/bws"
  stub uname 'echo arm64'
  stub curl 'while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift ;; https*) echo "curl $1" >> "$STUB_LOG" ;; esac; shift; done; printf zip > "$out"'
  stub shasum 'echo "9cb1c1c6e6164d83b2e339883ba02b4cbb37188ce9a484b1ce8249443163e066  $3"'
  stub unzip 'while [ $# -gt 0 ]; do case "$1" in -d) d="$2"; shift ;; esac; shift; done; printf "#!/bin/sh\n" > "$d/bws"'
  provider_call provider_install
  [ "$status" -eq 0 ]
  grep -q "^curl https://github.com/bitwarden/sdk-sm/releases/download/bws-v2.1.0/bws-aarch64-apple-darwin-2.1.0.zip$" "$STUB_LOG"
  [ -x "$HOME/Library/Application Support/cockpit/bws/2.1.0/bws" ]
}

@test "install : empreinte différente, archive refusée, rien d'installé" {
  rm -f "$STUBS/bws"
  stub uname 'echo arm64'
  stub curl 'while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift ;; esac; shift; done; printf zip > "$out"'
  stub shasum 'echo "0000  $3"'
  stub unzip 'echo "unzip $*" >> "$STUB_LOG"'
  provider_call provider_install
  [ "$status" -eq 1 ]
  [[ "$output" == *"empreinte"* ]]
  ! grep -q '^unzip' "$STUB_LOG" || false
  [ ! -e "$HOME/Library/Application Support/cockpit/bws/2.1.0/bws" ]
}

@test "install : bws déjà présent, rien à télécharger" {
  stub curl 'echo "curl $*" >> "$STUB_LOG"'
  provider_call provider_install
  [ "$status" -eq 0 ]
  ! grep -q '^curl' "$STUB_LOG" || false
}

@test "doctor : session, projet et clés uniques au vert" {
  fake_secret demo-test token x
  provider_call provider_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"Session du machine account cockpit-testmac"* ]]
  [[ "$output" == *"Projet « Cockpit » accessible"* ]]
  [[ "$output" == *"Clés des secrets du projet uniques"* ]]
  [[ "$output" != *"❌"* ]]
}

@test "doctor : clés en double et jeton révoqué en rouge, aucune valeur affichée" {
  fake_secret demo-test token valeur-sentinelle-42
  printf 'valeur-sentinelle-43' > "$FAKE_STORE/demo-test%token~2"
  provider_call provider_doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"demo-test/token"* ]]
  [[ "$output" != *valeur-sentinelle* ]]
  touch "$BATS_TEST_TMPDIR/revoked"
  provider_call provider_doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"Session du machine account"* ]]
  [[ "$output" == *"BWS_SERVER_URL"*"bws config server-base"* ]]
  [[ "$output" != *valeur-sentinelle* ]]
}

@test "install windows : archive Windows vérifiée par empreinte, bws.exe installé" {
  use_os windows
  rm -f "$STUBS/bws"
  stub uname 'case "$1" in -m) echo x86_64 ;; *) echo MINGW64_NT-10.0 ;; esac'
  stub curl 'while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift ;; https*) echo "curl $1" >> "$STUB_LOG" ;; esac; shift; done; printf zip > "$out"'
  stub sha256sum 'echo "8d6f2b51beb6f992b5b1de8b85a98bdf18de74096b724d17fa06219fc23f2bd5  $1"'
  stub unzip 'while [ $# -gt 0 ]; do case "$1" in -d) d="$2"; shift ;; esac; shift; done; printf "#!/bin/sh\n" > "$d/bws.exe"'
  provider_call provider_install
  [ "$status" -eq 0 ]
  grep -q "^curl https://github.com/bitwarden/sdk-sm/releases/download/bws-v2.1.0/bws-x86_64-pc-windows-msvc-2.1.0.zip$" "$STUB_LOG"
  [ -x "$LOCALAPPDATA/cockpit/bws/2.1.0/bws.exe" ]
}
