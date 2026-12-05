#!/usr/bin/env bats
# cockpit setup piloté par un agent : --questions (lecture seule, JSON) et options de réponse
# (aucune lecture au clavier). git réel journalisé, gh, security, op, pass-cli et bws factices.
load helpers

setup() {
  setup_sandbox
  echo "# instructions" > "$COCKPIT_ROOT/AGENTS.md"
  P="$COCKPIT_ROOT/profile"
  printf '[user]\n\tname = Test\n\temail = t@t\n' > "$HOME/.gitconfig"
  export COCKPIT_APPS_DIRS="$BATS_TEST_TMPDIR/apps"
  mkdir -p "$COCKPIT_APPS_DIRS"
  REAL_GIT="$(command -v git)"
  stub git "echo \"git \$*\" >> \"\$STUB_LOG\"; exec \"$REAL_GIT\" \"\$@\""
  stub gh 'echo "gh $*" >> "$STUB_LOG"'
  stub security 'echo "security $*" >> "$STUB_LOG"; exit 44'
  stub launchctl 'exit 0'
  stub brew 'echo "brew $*" >> "$STUB_LOG"'
  stub op 'echo "op $*" >> "$STUB_LOG"; exit 1'
  stub pass-cli 'echo "pass-cli $*" >> "$STUB_LOG"; exit 1'
}

# questions [réponses…] : lance setup --questions, la sortie standard seule dans $output.
questions() {
  run bash -c '"$0" setup --questions "$@" 2>/dev/null' "$COCKPIT" "$@"
}

# empreinte : état du HOME et de la racine factices (chemins, tailles, dates, contenus).
empreinte() {
  (cd "$BATS_TEST_TMPDIR" && find "home dir" "cockpit root" -print0 | sort -z \
    | xargs -0 stat -f '%N %z %m %p' && find "home dir" "cockpit root" -type f -print0 | sort -z \
    | xargs -0 shasum) | shasum
}

# profil_sans_fournisseur : profil créé par une exécution précédente, fournisseur non choisi.
profil_sans_fournisseur() {
  add_profile
  jq '.provider.type = ""' "$P/cockpit.json" > "$P/j" && mv "$P/j" "$P/cockpit.json"
  init_git_profile
}

# Faux trousseau : une entrée par fichier dans $FAKE_KC.
fake_keychain() {
  export FAKE_KC="$BATS_TEST_TMPDIR/trousseau"
  mkdir -p "$FAKE_KC"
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
}

# Faux op : session personnelle si $BATS_TEST_TMPDIR/personal-session existe.
fake_op() {
  cat > "$STUBS/op" <<'STUB'
#!/usr/bin/env bash
echo "op $* | sa=${OP_SERVICE_ACCOUNT_TOKEN:-}" >> "$STUB_LOG"
T="$BATS_TEST_TMPDIR"
case "$1 ${2:-}" in
  "whoami "*)
    if [ -n "${OP_SERVICE_ACCOUNT_TOKEN:-}" ]; then exit 0; fi
    [ -e "$T/personal-session" ] || { echo "not signed in" >&2; exit 1; } ;;
  "signin "*) touch "$T/personal-session" ;;
  "vault get") exit 0 ;;
  "service-account create") echo "ops_nouveau-jeton-sa" ;;
  "item list") echo '[]' ;;
esac
exit 0
STUB
  chmod +x "$STUBS/op"
}

# Faux bws : projets de $BATS_TEST_TMPDIR/projects.json, jeton refusé s'il vaut jeton-refuse.
fake_bws() {
  cat > "$STUBS/bws" <<'STUB'
#!/usr/bin/env bash
echo "bws $* | tok=${BWS_ACCESS_TOKEN:-}" >> "$STUB_LOG"
T="$BATS_TEST_TMPDIR"
if [ -z "${BWS_ACCESS_TOKEN:-}" ] || [ "$BWS_ACCESS_TOKEN" = jeton-refuse ]; then
  echo "invalid access token" >&2; exit 1
fi
case "$1 ${2:-}" in
  "project list") cat "$T/projects.json" ;;
  "secret list") jq -e --arg p "$3" 'any(.[]; .id == $p)' "$T/projects.json" >/dev/null || exit 1; echo '[]' ;;
esac
exit 0
STUB
  chmod +x "$STUBS/bws"
}

# --- --questions --------------------------------------------------------------

@test "--questions sans profil : question profil, JSON valide, options cloner et nouveau" {
  questions
  [ "$status" -eq 0 ]
  printf '%s' "$output" | jq -e . >/dev/null
  [ "$(printf '%s' "$output" | wc -l | tr -d ' ')" -eq 0 ]
  [ "$(jq -r .id <<<"$output")" = profil ]
  [ "$(jq -r .type <<<"$output")" = choix ]
  [ "$(jq -r .option <<<"$output")" = --profil ]
  [ "$(jq -c '[.options[].valeur] | sort' <<<"$output")" = '["cloner","nouveau"]' ]
  [ ! -e "$P" ]
}

@test "--questions --profil cloner : URL du profil, puis fini" {
  questions --profil cloner
  [ "$(jq -r .id <<<"$output")" = url_profil ]
  [ "$(jq -r .type <<<"$output")" = texte ]
  [ "$(jq -r .option <<<"$output")" = --url-profil ]
  questions --profil cloner --url-profil "$BATS_TEST_TMPDIR/distant.git"
  [ "$(jq -c . <<<"$output")" = '{"fini":true}' ]
}

@test "--questions --profil nouveau, identité git présente : nom avec un défaut" {
  questions --profil nouveau
  [ "$status" -eq 0 ]
  [ "$(jq -r .id <<<"$output")" = nom ]
  [ "$(jq -r .type <<<"$output")" = texte ]
  [ "$(jq -r .option <<<"$output")" = --nom ]
  [ -n "$(jq -r '.defaut // empty' <<<"$output")" ]
}

@test "--questions --profil nouveau, identité git absente : git_nom puis git_email" {
  rm "$HOME/.gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  questions --profil nouveau
  [ "$(jq -r .id <<<"$output")" = git_nom ]
  [ "$(jq -r .option <<<"$output")" = --git-nom ]
  questions --profil nouveau --git-nom "Anne-Marie Dupré"
  [ "$(jq -r .id <<<"$output")" = git_email ]
  [ "$(jq -r .option <<<"$output")" = --git-email ]
  questions --profil nouveau --git-nom "Anne-Marie Dupré" --git-email a@exemple.test
  [ "$(jq -r .id <<<"$output")" = nom ]
}

@test "--questions : nom avec espaces, accents et guillemets, JSON valide, question depot_github" {
  questions --profil nouveau --nom 'Anne-Marie "Dédé" Dupré'
  [ "$status" -eq 0 ]
  printf '%s' "$output" | jq -e . >/dev/null
  [ "$(jq -r .id <<<"$output")" = depot_github ]
  [ "$(jq -r .option <<<"$output")" = --depot-github ]
  [[ "$(jq -r .question <<<"$output")" == *"cockpit-profil"* ]]
  [ "$(jq -c '[.options[].valeur] | sort' <<<"$output")" = '["non","oui"]' ]
}

@test "--questions : dépôt oui, nom du dépôt avec défaut cockpit-profil" {
  questions --profil nouveau --nom "Anne-Marie Dupré" --depot-github oui
  [ "$(jq -r .id <<<"$output")" = nom_depot ]
  [ "$(jq -r .defaut <<<"$output")" = cockpit-profil ]
  [ "$(jq -r .option <<<"$output")" = --nom-depot ]
}

@test "--questions : fournisseur recommandé d'après les apps (Proton Pass seul)" {
  mkdir -p "$COCKPIT_APPS_DIRS/Proton Pass.app"
  questions --profil nouveau --nom "Anne-Marie Dupré" --depot-github non
  [ "$(jq -r .id <<<"$output")" = fournisseur ]
  [ "$(jq -r .option <<<"$output")" = --fournisseur ]
  [ "$(jq -c '[.options[] | select(.recommande) | .valeur]' <<<"$output")" = '["proton"]' ]
  [ "$(jq -c '[.options[].valeur] | sort' <<<"$output")" = '["1password","bitwarden","proton","trousseau"]' ]
}

@test "--questions : trousseau choisi, fini" {
  questions --profil nouveau --nom "Anne-Marie Dupré" --depot-github non --fournisseur trousseau
  [ "$(jq -c . <<<"$output")" = '{"fini":true}' ]
}

@test "--questions : 1Password demande le droit d'écriture" {
  fake_op
  touch "$BATS_TEST_TMPDIR/personal-session"
  questions --profil nouveau --nom A --depot-github non --fournisseur 1password
  [ "$(jq -r .id <<<"$output")" = op_ecriture ]
  [ "$(jq -r .option <<<"$output")" = --op-ecriture ]
  questions --profil nouveau --nom A --depot-github non --fournisseur 1password --op-ecriture non
  [ "$(jq -c . <<<"$output")" = '{"fini":true}' ]
}

@test "--questions : Bitwarden sans jeton au trousseau demande le jeton (type secret)" {
  questions --profil nouveau --nom A --depot-github non --fournisseur bitwarden
  [ "$(jq -r .id <<<"$output")" = bws_jeton ]
  [ "$(jq -r .type <<<"$output")" = secret ]
  [ "$(jq -r .option <<<"$output")" = --bws-jeton-fichier ]
  [[ "$(jq -r .question <<<"$output")" == *"--dialogue --vers-fichier"* ]]
}

@test "--questions ne modifie rien et ne lit pas l'entrée standard" {
  local avant
  profil_sans_fournisseur
  avant="$(empreinte)"
  printf 'premiere\nseconde\n' > "$BATS_TEST_TMPDIR/entree"
  exec 5< "$BATS_TEST_TMPDIR/entree"
  run "$COCKPIT" setup --questions <&5
  IFS= read -r ligne <&5
  exec 5<&-
  [ "$status" -eq 0 ]
  [ "$ligne" = premiere ]
  [ "$(empreinte)" = "$avant" ]
  rm -rf "$P"
  avant="$(empreinte)"
  run "$COCKPIT" setup --questions --profil nouveau --nom X --depot-github oui --nom-depot d --fournisseur proton
  [ "$status" -eq 0 ]
  [ "$(empreinte)" = "$avant" ]
  ! grep -q "^brew \|^gh \|pass-cli login\|vault create\|agent create" "$STUB_LOG" || false
}

@test "relance : profil créé, fournisseur absent, --questions repart du fournisseur" {
  profil_sans_fournisseur
  questions
  [ "$status" -eq 0 ]
  [ "$(jq -r .id <<<"$output")" = fournisseur ]
  # Une réponse au profil donnée par erreur ne change rien.
  questions --profil nouveau
  [ "$(jq -r .id <<<"$output")" = fournisseur ]
}

@test "profil complet sur le trousseau : fini" {
  add_profile keychain
  questions
  [ "$(jq -c . <<<"$output")" = '{"fini":true}' ]
}

@test "bac à sable de Codex : --questions code 0 sans toucher au fournisseur, exécution code 6" {
  add_profile proton
  CODEX_SANDBOX=seatbelt run bash -c '"$0" setup --questions 2>/dev/null' "$COCKPIT"
  [ "$status" -eq 0 ]
  printf '%s' "$output" | jq -e . >/dev/null
  ! grep -q "pass-cli\|security" "$STUB_LOG" || false
  rm -rf "$P"
  CODEX_SANDBOX=seatbelt run "$COCKPIT" setup --profil nouveau --nom A --depot-github non --fournisseur trousseau </dev/null
  [ "$status" -eq 6 ]
  [ ! -e "$P" ]
}

@test "options invalides : code 2, rien de créé" {
  run "$COCKPIT" setup --fournisseur inconnu </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"--fournisseur"* ]]
  run "$COCKPIT" setup --questions --fournisseur inconnu
  [ "$status" -eq 2 ]
  run "$COCKPIT" setup --profil autre </dev/null
  [ "$status" -eq 2 ]
  run "$COCKPIT" setup --nom </dev/null
  [ "$status" -eq 2 ]
  run "$COCKPIT" setup --inconnue x </dev/null
  [ "$status" -eq 2 ]
  run "$COCKPIT" setup --profil nouveau --nom A --depot-github oui --nom-depot "a b" </dev/null
  [ "$status" -eq 2 ]
  [ ! -e "$P" ]
  ! grep -q "^brew " "$STUB_LOG" || false
}

# --- Exécution sans clavier -------------------------------------------------------

@test "setup sans clavier : profil créé avec le nom tel quel, trousseau, aucune question" {
  run "$COCKPIT" setup --profil nouveau --nom "Anne-Marie Dupré" --depot-github non --fournisseur trousseau </dev/null
  [ "$status" -eq 0 ] || [ "$status" -eq 1 ]
  [[ "$output" != *"Choix ["* ]]
  [ "$(jq -r .owner.name "$P/cockpit.json")" = "Anne-Marie Dupré" ]
  [ "$(jq -r .provider.type "$P/cockpit.json")" = keychain ]
  [ -L "$HOME/.claude/CLAUDE.md" ]
  ! grep -q "^gh " "$STUB_LOG" || false
  # L'agent enchaîne lui-même sur l'onboarding : pas de consigne à taper.
  [[ "$output" != *"/cockpit onboard"* ]]
}

@test "setup sans clavier : dépôt GitHub créé sous le nom donné" {
  run "$COCKPIT" setup --profil nouveau --nom A --depot-github oui --nom-depot mon-profil --fournisseur trousseau </dev/null
  grep -qF "gh repo create mon-profil --private --source $P --push" "$STUB_LOG"
}

@test "setup sans clavier, réponse manquante : code 2, option nommée, rien de créé, entrée standard intacte" {
  run "$COCKPIT" setup --profil nouveau </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"Réponse manquante : --nom."* ]]
  [ ! -e "$P" ]
  printf 'Alice\nn\n4\n' > "$BATS_TEST_TMPDIR/entree"
  exec 5< "$BATS_TEST_TMPDIR/entree"
  run "$COCKPIT" setup --profil nouveau --nom Alice <&5
  IFS= read -r ligne <&5
  exec 5<&-
  [ "$status" -eq 2 ]
  [[ "$output" == *"Réponse manquante : --depot-github."* ]]
  [ "$ligne" = Alice ]
  [ ! -e "$P" ]
  run "$COCKPIT" setup --sans-questions </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"Réponse manquante : --profil."* ]]
  [ ! -e "$P" ]
}

@test "setup sans clavier : identité git écrite par git config --global" {
  rm "$HOME/.gitconfig"
  export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$BATS_TEST_TMPDIR/gitconfig-global"
  run "$COCKPIT" setup --profil nouveau --nom A --depot-github non --fournisseur trousseau </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"Réponse manquante : --git-nom."* ]]
  [ ! -e "$P" ]
  run "$COCKPIT" setup --profil nouveau --git-nom "Anne-Marie Dupré" --git-email a@exemple.test \
    --nom A --depot-github non --fournisseur trousseau </dev/null
  [ "$("$REAL_GIT" config --file "$GIT_CONFIG_GLOBAL" user.name)" = "Anne-Marie Dupré" ]
  [ "$("$REAL_GIT" config --file "$GIT_CONFIG_GLOBAL" user.email)" = a@exemple.test ]
  grep -q "^git config --global user.name" "$STUB_LOG"
  [ "$(jq -r .owner.name "$P/cockpit.json")" = A ]
}

@test "relance sans clavier : profil présent, seul le fournisseur est demandé puis appliqué" {
  profil_sans_fournisseur
  run "$COCKPIT" setup --sans-questions </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"Réponse manquante : --fournisseur."* ]]
  run "$COCKPIT" setup --fournisseur trousseau </dev/null
  [ "$(jq -r .provider.type "$P/cockpit.json")" = keychain ]
}

@test "profil cloné sans fournisseur : code 2 sur --fournisseur, profil gardé, --questions le demande" {
  local src="$BATS_TEST_TMPDIR/source" bare="$BATS_TEST_TMPDIR/distant.git"
  mkdir -p "$src"
  cp -R "$REPO/templates/profile/." "$src/"
  "$REAL_GIT" -C "$src" init -q -b main
  "$REAL_GIT" -C "$src" add -A
  "$REAL_GIT" -C "$src" commit -qm init
  "$REAL_GIT" clone -q --bare "$src" "$bare"
  run "$COCKPIT" setup --profil cloner --url-profil "$bare" </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"Réponse manquante : --fournisseur."* ]]
  [ -f "$P/cockpit.json" ]
  questions
  [ "$(jq -r .id <<<"$output")" = fournisseur ]
}

# --- Connexion dans le navigateur ------------------------------------------------

@test "Proton sans session personnelle : --questions renvoie connexion, setup code 2 sans attendre" {
  add_profile proton
  stub pass-cli 'echo "pass-cli $*" >> "$STUB_LOG"; case "$1" in --version) echo "2.7.1" ;; *) exit 1 ;; esac'
  questions
  [ "$status" -eq 0 ]
  [ "$(jq -r .id <<<"$output")" = connexion ]
  [ "$(jq -r .type <<<"$output")" = connexion ]
  [ "$(jq -r .commande <<<"$output")" = "$REPO/bin/cockpit connexion" ]
  [ "$(jq -r .option <<<"$output")" = null ]
  [[ "$(jq -r .question <<<"$output")" == *"Proton Pass"* ]]
  ! grep -q "pass-cli login" "$STUB_LOG" || false
  run "$COCKPIT" setup --sans-questions </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"Connexion requise : lance cockpit connexion."* ]]
  ! grep -q "pass-cli login" "$STUB_LOG" || false
}

@test "nouveau profil, Proton ou 1Password sans session : connexion demandée avant fini, avec le fournisseur" {
  questions --profil nouveau --nom A --depot-github non --fournisseur proton
  [ "$(jq -r .id <<<"$output")" = connexion ]
  [ "$(jq -r .commande <<<"$output")" = "$REPO/bin/cockpit connexion --fournisseur proton" ]
  [[ "$(jq -r .question <<<"$output")" == *"Proton Pass"* ]]
  ! grep -q "pass-cli login" "$STUB_LOG" || false
  fake_op
  questions --profil nouveau --nom A --depot-github non --fournisseur 1password --op-ecriture oui
  [ "$(jq -r .id <<<"$output")" = connexion ]
  [ "$(jq -r .commande <<<"$output")" = "$REPO/bin/cockpit connexion --fournisseur 1password" ]
  # Exécution : code 2 avant de créer le profil.
  run "$COCKPIT" setup --profil nouveau --nom A --depot-github non --fournisseur proton </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"Connexion requise : lance cockpit connexion."* ]]
  [ ! -e "$P" ]
  # Sans profil, cockpit connexion prend le fournisseur en option.
  stub pass-cli 'echo "pass-cli $*" >> "$STUB_LOG"; case "$1" in login) touch "$BATS_TEST_TMPDIR/ok" ;; info) [ -e "$BATS_TEST_TMPDIR/ok" ] ;; esac'
  run "$COCKPIT" connexion --fournisseur proton </dev/null
  [ "$status" -eq 0 ]
  grep -q "pass-cli login" "$STUB_LOG"
  [ ! -e "$P" ]
  run "$COCKPIT" connexion </dev/null
  [ "$status" -eq 3 ]
  run "$COCKPIT" connexion --fournisseur inconnu </dev/null
  [ "$status" -eq 2 ]
}

# sans_cli <commande> : la retire des factices et réduit le PATH (jq et git gardés).
sans_cli() {
  rm -f "$STUBS/$1"
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  ln -sf "$(command -v jq)" "$BATS_TEST_TMPDIR/bin/jq"
  export PATH="$STUBS:$BATS_TEST_TMPDIR/bin:/usr/bin:/bin"
}

@test "Mac neuf sans pass-cli : connexion demandée (pas fini), qui installe le CLI puis connecte" {
  sans_cli pass-cli
  questions --profil nouveau --nom A --depot-github non --fournisseur proton
  [ "$(jq -r .id <<<"$output")" = connexion ]
  [ "$(jq -r .commande <<<"$output")" = "$REPO/bin/cockpit connexion --fournisseur proton" ]
  run "$COCKPIT" setup --profil nouveau --nom A --depot-github non --fournisseur proton </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"Connexion requise : lance cockpit connexion."* ]]
  [ ! -e "$P" ]
  # brew factice : installer proton-pass-cli crée un pass-cli dont la connexion réussit.
  stub brew 'echo "brew $*" >> "$STUB_LOG"
if [ "$*" = "install proton-pass-cli" ]; then
  printf "#!/usr/bin/env bash\necho \"pass-cli \$*\" >> \"\$STUB_LOG\"\ncase \"\$1\" in login) touch \"\$BATS_TEST_TMPDIR/ok\" ;; info) [ -e \"\$BATS_TEST_TMPDIR/ok\" ] ;; esac\n" > "$BATS_TEST_TMPDIR/stubs/pass-cli"
  chmod +x "$BATS_TEST_TMPDIR/stubs/pass-cli"
fi'
  run "$COCKPIT" connexion --fournisseur proton </dev/null
  [ "$status" -eq 0 ]
  grep -qx "brew install proton-pass-cli" "$STUB_LOG"
  grep -q "pass-cli login" "$STUB_LOG"
  questions --profil nouveau --nom A --depot-github non --fournisseur proton
  [ "$(jq -c . <<<"$output")" = '{"fini":true}' ]
}

@test "profil Proton enregistré, pass-cli absent : connexion demandée" {
  add_profile proton
  sans_cli pass-cli
  questions
  [ "$(jq -r .id <<<"$output")" = connexion ]
  [ "$(jq -r .commande <<<"$output")" = "$REPO/bin/cockpit connexion" ]
}

@test "Mac neuf sans op : connexion demandée après le droit d'écriture, pas fini" {
  sans_cli op
  questions --profil nouveau --nom A --depot-github non --fournisseur 1password
  [ "$(jq -r .id <<<"$output")" = op_ecriture ]
  questions --profil nouveau --nom A --depot-github non --fournisseur 1password --op-ecriture oui
  [ "$(jq -r .id <<<"$output")" = connexion ]
  [ "$(jq -r .commande <<<"$output")" = "$REPO/bin/cockpit connexion --fournisseur 1password" ]
}

@test "question connexion : navigateur pour Proton Pass, app pour 1Password (pas de lien)" {
  questions --profil nouveau --nom A --depot-github non --fournisseur proton
  [[ "$(jq -r .question <<<"$output")" == *"navigateur"* ]]
  fake_op
  questions --profil nouveau --nom A --depot-github non --fournisseur 1password --op-ecriture oui
  [ "$(jq -r .id <<<"$output")" = connexion ]
  [[ "$(jq -r .question <<<"$output")" == *"app 1Password"* ]]
  [[ "$(jq -r .question <<<"$output")" != *"navigateur"* ]]
}

@test "cockpit connexion 1Password : la session imprimée par op signin n'est jamais affichée" {
  add_profile onepassword
  stub op 'echo "op $*" >> "$STUB_LOG"
case "$1" in
  signin) echo "export OP_SESSION_x=\"SECRETVALUE\""; touch "$BATS_TEST_TMPDIR/personal-session" ;;
  whoami) [ -e "$BATS_TEST_TMPDIR/personal-session" ] ;;
esac'
  run "$COCKPIT" connexion </dev/null
  [ "$status" -eq 0 ]
  grep -q "^op signin" "$STUB_LOG"
  [[ "$output" != *SECRETVALUE* ]]
}

@test "cockpit connexion : Proton lance la connexion personnelle, code 0 une fois connecté" {
  add_profile proton
  stub pass-cli 'echo "pass-cli $*" >> "$STUB_LOG"; case "$1" in login) echo "https://account.proton.me/x"; touch "$BATS_TEST_TMPDIR/ok" ;; info) [ -e "$BATS_TEST_TMPDIR/ok" ] ;; esac'
  run "$COCKPIT" connexion </dev/null
  [ "$status" -eq 0 ]
  grep -q "pass-cli login" "$STUB_LOG"
  [[ "$output" == *"https://account.proton.me/x"* ]]
}

@test "cockpit connexion : trousseau, rien à faire, et bac à sable refusé" {
  add_profile keychain
  run "$COCKPIT" connexion </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"✅"* ]]
  CODEX_SANDBOX=seatbelt run "$COCKPIT" connexion </dev/null
  [ "$status" -eq 6 ]
}

# --- 1Password et Bitwarden sans clavier ----------------------------------------

@test "1Password sans clavier : --op-ecriture oui donne read_items,write_items" {
  add_profile onepassword
  init_git_profile
  fake_keychain
  fake_op
  touch "$BATS_TEST_TMPDIR/personal-session"
  printf 'ne pas lire\n' > "$BATS_TEST_TMPDIR/entree"
  exec 5< "$BATS_TEST_TMPDIR/entree"
  run "$COCKPIT" setup --op-ecriture oui <&5
  IFS= read -r ligne <&5
  exec 5<&-
  [ "$ligne" = "ne pas lire" ]
  grep -q "service-account create cockpit-testmac --vault Cockpit:read_items,write_items " "$STUB_LOG"
  [ "$(cat "$FAKE_KC/cockpit-onepassword-sa@cockpit-testmac")" = ops_nouveau-jeton-sa ]
  [[ "$output" != *ops_nouveau-jeton-sa* ]]
}

@test "1Password sans clavier : réponse manquante ou session absente, code 2 avant toute création" {
  add_profile onepassword
  fake_keychain
  fake_op
  touch "$BATS_TEST_TMPDIR/personal-session"
  questions
  [ "$(jq -r .id <<<"$output")" = op_ecriture ]
  run "$COCKPIT" setup --sans-questions </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"Réponse manquante : --op-ecriture."* ]]
  rm "$BATS_TEST_TMPDIR/personal-session"
  questions --op-ecriture non
  [ "$(jq -r .id <<<"$output")" = connexion ]
  [[ "$(jq -r .question <<<"$output")" == *"1Password"* ]]
  run "$COCKPIT" setup --op-ecriture non </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"Connexion requise : lance cockpit connexion."* ]]
  ! grep -q "service-account create\|vault create\|signin" "$STUB_LOG" || false
}

@test "Bitwarden sans clavier : un seul projet choisi sans question, fichier effacé, jeton jamais affiché" {
  add_profile bitwarden
  fake_keychain
  fake_bws
  echo '[{"object":"project","id":"proj-a","name":"Alpha"}]' > "$BATS_TEST_TMPDIR/projects.json"
  printf '0.jeton-agent\n' > "$BATS_TEST_TMPDIR/jeton"
  run "$COCKPIT" setup --bws-jeton-fichier "$BATS_TEST_TMPDIR/jeton" </dev/null
  [ "$status" -eq 0 ] || [ "$status" -eq 1 ]
  [ ! -e "$BATS_TEST_TMPDIR/jeton" ]
  [ "$(cat "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac")" = 0.jeton-agent ]
  [ "$(jq -r .provider.vault "$P/cockpit.json")" = proj-a ]
  [[ "$output" != *jeton-agent* ]]
  ! grep -q "jeton-agent" <(grep -v '^security -i\|^bws .* | tok=' "$STUB_LOG") || false
}

@test "Bitwarden sans clavier : plusieurs projets, jeton rangé, code 2, puis bws_projet et choix" {
  add_profile bitwarden
  fake_keychain
  fake_bws
  echo '[{"object":"project","id":"proj-a","name":"Alpha"},{"object":"project","id":"proj-b","name":"Beta"}]' \
    > "$BATS_TEST_TMPDIR/projects.json"
  printf '0.jeton-agent' > "$BATS_TEST_TMPDIR/jeton"
  run "$COCKPIT" setup --bws-jeton-fichier "$BATS_TEST_TMPDIR/jeton" </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"Réponse manquante : --bws-projet."* ]]
  [ ! -e "$BATS_TEST_TMPDIR/jeton" ]
  [ "$(cat "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac")" = 0.jeton-agent ]
  questions
  [ "$(jq -r .id <<<"$output")" = bws_projet ]
  [ "$(jq -r .option <<<"$output")" = --bws-projet ]
  [ "$(jq -c '[.options[].valeur]' <<<"$output")" = '["proj-a","proj-b"]' ]
  [[ "$output" != *jeton-agent* ]]
  run "$COCKPIT" setup --bws-projet proj-b </dev/null
  [ "$status" -eq 0 ] || [ "$status" -eq 1 ]
  [ "$(jq -r .provider.vault "$P/cockpit.json")" = proj-b ]
  questions
  [ "$(jq -c . <<<"$output")" = '{"fini":true}' ]
}

@test "Bitwarden sans clavier : fichier de jeton absent ou vide, code 2, rien de rangé" {
  add_profile bitwarden
  fake_keychain
  fake_bws
  echo '[{"object":"project","id":"proj-a","name":"Alpha"}]' > "$BATS_TEST_TMPDIR/projects.json"
  run "$COCKPIT" setup --bws-jeton-fichier "$BATS_TEST_TMPDIR/absent" </dev/null
  [ "$status" -eq 2 ]
  [ ! -e "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac" ]
  : > "$BATS_TEST_TMPDIR/vide"
  run "$COCKPIT" setup --bws-jeton-fichier "$BATS_TEST_TMPDIR/vide" </dev/null
  [ "$status" -eq 2 ]
  [ ! -e "$BATS_TEST_TMPDIR/vide" ]
  [ ! -e "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac" ]
  run "$COCKPIT" setup --sans-questions </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"Réponse manquante : --bws-jeton-fichier."* ]]
}

@test "Bitwarden sans clavier : lien symbolique ou fichier d'un autre propriétaire refusé, laissé intact" {
  add_profile bitwarden
  fake_keychain
  fake_bws
  echo '[{"object":"project","id":"proj-a","name":"Alpha"}]' > "$BATS_TEST_TMPDIR/projects.json"
  printf '0.jeton-agent' > "$BATS_TEST_TMPDIR/cible"
  ln -s "$BATS_TEST_TMPDIR/cible" "$BATS_TEST_TMPDIR/lien"
  run "$COCKPIT" setup --bws-jeton-fichier "$BATS_TEST_TMPDIR/lien" </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"lien symbolique"* ]]
  [ -L "$BATS_TEST_TMPDIR/lien" ]
  [ "$(cat "$BATS_TEST_TMPDIR/cible")" = 0.jeton-agent ]
  [ ! -e "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac" ]
  [[ "$output" != *jeton-agent* ]]
  # Fichier de root : refusé sans tentative d'effacement.
  [ "$(stat -f %u /etc/hosts)" = 0 ]
  [ "$(id -u)" != 0 ] || skip "lancé en root"
  run "$COCKPIT" setup --bws-jeton-fichier /etc/hosts </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"propriétaire"* ]]
  [ -f /etc/hosts ]
  [ ! -e "$FAKE_KC/cockpit-bitwarden-ma@cockpit-testmac" ]
}
