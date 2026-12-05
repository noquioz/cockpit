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

# --dialogue : saisie par une fenêtre macOS (osascript factice, jamais de vraie fenêtre).
dialogue_stubs() {
  export OSA_ENV="$BATS_TEST_TMPDIR/osa.env" OSA_COUNT="$BATS_TEST_TMPDIR/osa.count"
  export OSA_SCRIPT="$BATS_TEST_TMPDIR/osa.script"
  # Comme le vrai osascript : le script par -e, puis les arguments après --, reçus par argv.
  stub osascript '
echo "osascript $*" >> "$STUB_LOG"
: > "$OSA_SCRIPT"
while [ $# -gt 0 ]; do
  case "$1" in
    -e) printf "%s\n" "$2" >> "$OSA_SCRIPT"; shift 2 ;;
    --) shift; break ;;
    *) break ;;
  esac
done
{ echo "TITRE=${1-ABSENT}"; echo "LIEN=${2-ABSENT}"; echo "ARGS=$#"; } >> "$OSA_ENV"
n=$(cat "$OSA_COUNT" 2>/dev/null || echo 0); echo $((n + 1)) > "$OSA_COUNT"
case "${STUB_OSA:-ok}" in
  ok) printf "Tvaleur-de-la-fenetre\n" ;;
  annule) echo "execution error: User canceled. (-128)" >&2; exit 1 ;;
  panne) echo "execution error: pas de session (-1743)" >&2; exit 1 ;;
  lien) if [ "$n" -eq 0 ]; then printf "L\n"; else printf "T  valeur-apres-lien \n"; fi ;;
esac
exit 0'
  stub open 'echo "open $*" >> "$STUB_LOG"'
}

@test "--dialogue : la valeur saisie est rangée, absente de la sortie, du journal et des arguments" {
  dialogue_stubs
  secret demo-compte --dialogue
  [ "$status" -eq 0 ]
  [ "$(jq -r '.sections[0].fields[0].value' "$STDIN_LOG")" = valeur-de-la-fenetre ]
  [[ "$output" != *valeur-de-la-fenetre* ]]
  ! grep -q valeur-de-la-fenetre "$STUB_LOG" || false
  grep -q "pass-cli item create custom --vault-name Cockpit" "$STUB_LOG"
  grep -q "reason=Saisie de demo-compte" "$STUB_LOG"
}

@test "--dialogue annulé : code 1, rien de rangé" {
  dialogue_stubs
  STUB_OSA=annule secret demo-compte --dialogue
  [ "$status" -eq 1 ]
  [[ "$output" == *"Saisie annulée : rien n'a été enregistré."* ]]
  ! grep -q "item create" "$STUB_LOG" || false
}

@test "--dialogue sans session graphique : code 1 et saisie dans l'app du gestionnaire proposée" {
  dialogue_stubs
  STUB_OSA=panne secret demo-compte --dialogue
  [ "$status" -eq 1 ]
  [[ "$output" == *"app du gestionnaire"* ]]
  ! grep -q "item create" "$STUB_LOG" || false
}

@test "--dialogue : titre et lien passent en arguments (argv), jamais dans le script AppleScript" {
  dialogue_stubs
  secret demo-compte --dialogue --titre "-e Jeton d'Anne « \"Dupré\" »" --lien "https://exemple.ch/jeton"
  [ "$status" -eq 0 ]
  # Arguments intacts après -- (accents, guillemets, tiret initial).
  grep -qxF "TITRE=-e Jeton d'Anne « \"Dupré\" »" "$OSA_ENV"
  grep -qxF "LIEN=https://exemple.ch/jeton" "$OSA_ENV"
  grep -qxF "ARGS=2" "$OSA_ENV"
  # Script fixe : il lit argv et ne contient ni le titre ni le lien.
  grep -qF "on run argv" "$OSA_SCRIPT"
  ! grep -F "Dupré" "$OSA_SCRIPT" || false
  ! grep -F "exemple.ch" "$OSA_SCRIPT" || false
  ! grep -F "system attribute" "$OSA_SCRIPT" || false
}

@test "--dialogue sans --lien : deuxième argument vide, valeur saisie jamais en argument" {
  dialogue_stubs
  secret demo-compte --dialogue
  [ "$status" -eq 0 ]
  grep -qxF "LIEN=" "$OSA_ENV"
  grep -qxF "ARGS=2" "$OSA_ENV"
  grep -qF "TITRE=Cockpit : saisie de « demo-compte »" "$OSA_ENV"
  ! grep -qF valeur-de-la-fenetre "$OSA_ENV" || false
  ! grep -qF valeur-de-la-fenetre "$STUB_LOG" || false
}

# secret_dialogue_session <code> : cmd_secret --dialogue avec un fournisseur dont
# provider_session renvoie ce code.
secret_dialogue_session() {
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done
provider_load() {
  provider_session() { return "$SESSION_CODE"; }
  provider_store() { cat >/dev/null; echo store >> "$STUB_LOG"; }
  provider_verify() { :; }
}
cmd_secret demo-compte --dialogue' "$REPO"
}

@test "--dialogue : session vérifiée avant la fenêtre, codes 3, 4 et 6 propagés sans fenêtre" {
  dialogue_stubs
  for code in 3 4 6; do
    rm -f "$OSA_COUNT"
    SESSION_CODE=$code secret_dialogue_session
    [ "$status" -eq "$code" ]
    [ ! -e "$OSA_COUNT" ]
    ! grep -q store "$STUB_LOG" || false
  done
  SESSION_CODE=0 secret_dialogue_session
  [ "$status" -eq 0 ]
  [ "$(cat "$OSA_COUNT")" -eq 1 ]
  grep -q store "$STUB_LOG"
}

@test "--dialogue sans profil : code 3, aucune fenêtre" {
  dialogue_stubs
  rm -rf "$COCKPIT_ROOT/profile"
  secret demo-compte --dialogue
  [ "$status" -eq 3 ]
  [ ! -e "$OSA_COUNT" ]
}

@test "--dialogue dans le bac à sable de Codex : code 6, aucune fenêtre" {
  dialogue_stubs
  CODEX_SANDBOX=seatbelt secret demo-compte --dialogue
  [ "$status" -eq 6 ]
  [ ! -e "$OSA_COUNT" ]
}

@test "--dialogue --lien : le bouton Ouvrir la page ouvre le lien puis rouvre la fenêtre" {
  dialogue_stubs
  STUB_OSA=lien secret demo-compte --dialogue --lien "https://exemple.ch/jeton"
  [ "$status" -eq 0 ]
  [ "$(cat "$OSA_COUNT")" -eq 2 ]
  grep -qF "open https://exemple.ch/jeton" "$STUB_LOG"
  [ "$(jq -r '.sections[0].fields[0].value' "$STDIN_LOG")" = valeur-apres-lien ]
}

@test "--dialogue --lien non https : code 2, aucune fenêtre" {
  dialogue_stubs
  secret demo-compte --dialogue --lien "file:///etc/passwd"
  [ "$status" -eq 2 ]
  [ ! -e "$OSA_COUNT" ]
}

@test "--dialogue --vers-fichier : fichier en 600, rien chez le fournisseur" {
  dialogue_stubs
  dest="$BATS_TEST_TMPDIR/jeton.txt"
  secret --dialogue --vers-fichier "$dest"
  [ "$status" -eq 0 ]
  [ "$(cat "$dest")" = valeur-de-la-fenetre ]
  [ "$(stat -f '%Lp' "$dest" 2>/dev/null || stat -c '%a' "$dest")" = 600 ]
  [[ "$output" != *valeur-de-la-fenetre* ]]
  ! grep -q "pass-cli" "$STUB_LOG" || false
  ! grep -q valeur-de-la-fenetre "$STUB_LOG" || false
}

@test "--vers-fichier sur un chemin existant : code 2, fichier intact, aucune fenêtre" {
  dialogue_stubs
  dest="$BATS_TEST_TMPDIR/existe.txt"
  printf 'ancien' > "$dest"
  secret --dialogue --vers-fichier "$dest"
  [ "$status" -eq 2 ]
  [ "$(cat "$dest")" = ancien ]
  [ ! -e "$OSA_COUNT" ]
}

@test "--vers-fichier annulé : aucun fichier créé" {
  dialogue_stubs
  dest="$BATS_TEST_TMPDIR/jeton.txt"
  STUB_OSA=annule secret --dialogue --vers-fichier "$dest"
  [ "$status" -eq 1 ]
  [ ! -e "$dest" ]
}

@test "--dialogue et --file ensemble : code 2" {
  dialogue_stubs
  secret demo-compte --dialogue --file "$SECRET_FILE"
  [ "$status" -eq 2 ]
  [ ! -e "$OSA_COUNT" ]
  # Le fichier reçu ne reste pas sur le disque.
  [ ! -e "$SECRET_FILE" ]
  ! grep -q "item create" "$STUB_LOG" || false
}

@test "--dialogue sans élément ni --vers-fichier : code 2" {
  dialogue_stubs
  secret --dialogue
  [ "$status" -eq 2 ]
  [ ! -e "$OSA_COUNT" ]
}

@test "--vers-fichier sans --dialogue : code 2" {
  secret demo-compte --vers-fichier "$BATS_TEST_TMPDIR/x"
  [ "$status" -eq 2 ]
}
