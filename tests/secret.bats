#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  add_profile
  export SECRET_FILE="$BATS_TEST_TMPDIR/saisie" STDIN_LOG="$BATS_TEST_TMPDIR/stdin.log"
  printf 'valeur-tres-secrete\n' > "$SECRET_FILE"
  stub security 'echo jeton-agent'
  # pass-cli factice : journalise les arguments, garde à part ce qui arrive sur l'entrée standard.
  stub pass-cli '
echo "pass-cli $* | reason=${PROTON_PASS_AGENT_REASON:-}" >> "$STUB_LOG"
case "$1 $2" in
  "item view") if [ -n "${STUB_VIEW:-}" ]; then printf "%s" "$STUB_VIEW"; else echo "{}"; fi ;;
  "item list") if [ -n "${STUB_ITEMS:-}" ]; then printf "%s" "$STUB_ITEMS"; else echo "{\"items\":[]}"; fi ;;
  "item create") cat > "$STDIN_LOG"; [ -z "${STUB_CREATE_FAIL:-}" ] || { cat "$STDIN_LOG" >&2; exit 1; } ;;
  "item trash") [ -z "${STUB_TRASH_FAIL:-}" ] || exit 1 ;;
esac
exit 0'
}

secret() { run "$COCKPIT" secret "$@"; }

@test "range la valeur dans le coffre Cockpit sans jamais la mettre en argument ni l'afficher" {
  secret demo-compte --file "$SECRET_FILE"
  [ "$status" -eq 0 ]
  grep -q "pass-cli item create custom --vault-name Cockpit --from-template - " "$STUB_LOG"
  [ "$(jq -r .title "$STDIN_LOG")" = demo-compte ]
  [ "$(jq -r '.sections[0].fields[0] | "\(.field_name) \(.field_type) \(.value)"' "$STDIN_LOG")" = "token hidden valeur-tres-secrete" ]
  ! grep -q valeur-tres-secrete "$STUB_LOG" || false
  [[ "$output" != *valeur-tres-secrete* ]]
  grep -q "pass-cli run --env-file" "$STUB_LOG"
  grep -q "reason=Saisie de demo-compte" "$STUB_LOG"
  [ ! -e "$SECRET_FILE" ]
}

@test "refuse d'écraser un élément existant sans --replace" {
  STUB_ITEMS='{"items":[{"title":"demo-compte","state":"Active","id":"I1","share_id":"S1"}]}' secret demo-compte --file "$SECRET_FILE"
  [ "$status" -eq 1 ]
  [[ "$output" == *"--replace"* ]]
  ! grep -q "item create" "$STUB_LOG" || false
  [ ! -e "$SECRET_FILE" ]
}

@test "--replace crée le nouveau puis met l'ancien à la corbeille" {
  STUB_VIEW='{"item":{"content":{}}}' STUB_ITEMS='{"items":[{"title":"demo-compte","state":"Active","id":"I1","share_id":"S1"}]}' secret demo-compte --file "$SECRET_FILE" --replace
  [ "$status" -eq 0 ]
  [ "$(grep -n 'item create' "$STUB_LOG" | cut -d: -f1)" -lt "$(grep -n 'item trash --share-id S1 --item-id I1' "$STUB_LOG" | cut -d: -f1)" ]
}

@test "écriture refusée : message utile, aucune fuite, rien à la corbeille" {
  STUB_CREATE_FAIL=1 secret demo-compte --file "$SECRET_FILE"
  [ "$status" -eq 1 ]
  [[ "$output" == *"éditeur"* ]]
  [[ "$output" != *valeur-tres-secrete* ]]
  ! grep -q "item trash" "$STUB_LOG" || false
  [ ! -e "$SECRET_FILE" ]
}

@test "saisie vide refusée" {
  printf '  \n' > "$SECRET_FILE"
  secret demo-compte --file "$SECRET_FILE"
  [ "$status" -eq 2 ]
  ! grep -q "item create" "$STUB_LOG" || false
}

@test "nom d'élément invalide refusé, fichier quand même effacé" {
  secret 'Demo/compte' --file "$SECRET_FILE"
  [ "$status" -eq 2 ]
  ! grep -q "item create" "$STUB_LOG" || false
  [ ! -e "$SECRET_FILE" ]
}

@test "option inconnue : le fichier reçu est quand même effacé" {
  secret demo-compte --file "$SECRET_FILE" --inconnue
  [ "$status" -eq 2 ]
  [ ! -e "$SECRET_FILE" ]
  printf 'x' > "$SECRET_FILE"
  secret --inconnue demo-compte --file "$SECRET_FILE"
  [ "$status" -eq 2 ]
  [ ! -e "$SECRET_FILE" ]
}

OLD='{"items":[{"title":"demo-compte","state":"Active","id":"I1","share_id":"S1"}]}'
view() { printf '{"attachments":[],"item":{"content":{"note":"","extra_fields":[],"content":{"Custom":{"sections":[{"section_name":"Cockpit","section_fields":[%s]}]}}}}}' "$1"; }

@test "--replace refuse un élément qui contient d'autres champs, sans rien afficher" {
  STUB_ITEMS="$OLD" STUB_VIEW="$(view '{"name":"client_id","content":{"Text":"autre-valeur"}},{"name":"token","content":{"Hidden":"ancienne-valeur"}}')" secret demo-compte --file "$SECRET_FILE" --replace
  [ "$status" -eq 1 ]
  [[ "$output" == *"client_id"* ]]
  [[ "$output" != *autre-valeur* && "$output" != *ancienne-valeur* ]]
  ! grep -q "item create" "$STUB_LOG" || false
  ! grep -q "item trash" "$STUB_LOG" || false
  [ ! -e "$SECRET_FILE" ]
}

@test "--replace accepte un élément qui n'a que le champ remplacé" {
  STUB_ITEMS="$OLD" STUB_VIEW="$(view '{"name":"token","content":{"Hidden":"ancienne-valeur"}}')" secret demo-compte --file "$SECRET_FILE" --replace
  [ "$status" -eq 0 ]
  grep -q "item trash --share-id S1 --item-id I1" "$STUB_LOG"
}

@test "--replace refuse si le contenu de l'ancien élément est illisible" {
  STUB_ITEMS="$OLD" STUB_VIEW='pas du json' secret demo-compte --file "$SECRET_FILE" --replace
  [ "$status" -eq 1 ]
  ! grep -q "item create" "$STUB_LOG" || false
}

@test "--replace conserve la note de l'ancien élément, sans l'afficher" {
  old_view='{"item":{"content":{"note":"expire le 22.12\nligne deux","content":{"Custom":{"sections":[{"section_fields":[{"name":"token","content":{"Hidden":"x"}}]}]}}}}}'
  STUB_ITEMS="$OLD" STUB_VIEW="$old_view" secret demo-compte --file "$SECRET_FILE" --replace
  [ "$status" -eq 0 ]
  [ "$(jq -r .note "$STDIN_LOG")" = "$(printf 'expire le 22.12\nligne deux')" ]
  [[ "$output" != *"expire le"* ]]
  ! grep -q "expire le" "$STUB_LOG" || false
}

@test "sans profil : code 3, fichier reçu effacé, Proton pas appelé" {
  rm -rf "$COCKPIT_ROOT/profile"
  secret demo-compte --file "$SECRET_FILE"
  [ "$status" -eq 3 ]
  [[ "$output" == *"cockpit setup"* ]]
  [ ! -e "$SECRET_FILE" ]
  [ ! -s "$STUB_LOG" ]
}

@test "coffre lu dans le profil" {
  jq '.provider.vault = "Autre"' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  secret demo-compte --file "$SECRET_FILE"
  [ "$status" -eq 0 ]
  grep -q "pass-cli item create custom --vault-name Autre --from-template - " "$STUB_LOG"
  [[ "$output" == *"coffre « Autre »"* ]]
}

@test "--replace : ancien élément resté hors corbeille, avertissement, vérification faite, code 1" {
  STUB_TRASH_FAIL=1 STUB_ITEMS="$OLD" STUB_VIEW="$(view '{"name":"token","content":{"Hidden":"x"}}')" secret demo-compte --file "$SECRET_FILE" --replace
  [ "$status" -eq 1 ]
  [[ "$output" == *"⚠️"*"corbeille"* ]]
  [[ "$output" == *"✅"*"enregistré"* ]]
  grep -q "item create" "$STUB_LOG"
  grep -q "pass-cli run --env-file" "$STUB_LOG"
}

# secret_with_store_code <code> : cmd_secret avec un fournisseur factice dont provider_store
# renvoie ce code. Journalise l'appel de provider_verify.
secret_with_store_code() {
  printf 'valeur\n' > "$SECRET_FILE"
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done
provider_load() {
  provider_session() { :; }
  provider_store() { cat >/dev/null; return "$STORE_CODE"; }
  provider_verify() { echo verify >> "$STUB_LOG"; }
}
cmd_secret demo-compte --file "$1"' "$REPO" "$SECRET_FILE"
}

@test "codes 2, 3, 4 et 6 de provider_store propagés tels quels, sans vérification" {
  for code in 2 3 4 6; do
    : > "$STUB_LOG"
    STORE_CODE=$code secret_with_store_code
    [ "$status" -eq "$code" ]
    [ ! -s "$STUB_LOG" ]
  done
}

@test "code 10 de provider_store : vérification faite, code 1. Autre code : 1" {
  : > "$STUB_LOG"
  STORE_CODE=10 secret_with_store_code
  [ "$status" -eq 1 ]
  grep -q verify "$STUB_LOG"
  : > "$STUB_LOG"
  STORE_CODE=5 secret_with_store_code
  [ "$status" -eq 1 ]
  [ ! -s "$STUB_LOG" ]
}
