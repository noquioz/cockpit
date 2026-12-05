#!/usr/bin/env bats
# cockpit setup pour un nouvel utilisateur : profil créé ou cloné, fournisseur proposé.
# Les réponses passent par l'entrée standard. git (réel, journalisé), gh et security factices.
load helpers

setup() {
  setup_sandbox
  echo "# instructions" > "$COCKPIT_ROOT/AGENTS.md"
  P="$COCKPIT_ROOT/profile"
  # Identité git du système (HOME du bac à sable).
  printf '[user]\n\tname = Test\n\temail = t@t\n' > "$HOME/.gitconfig"
  # Dossiers d'apps factices : rien de la vraie machine n'est lu.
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

@test "setup sans profil : choix 2 crée le profil depuis le modèle avec le nom saisi" {
  run "$COCKPIT" setup <<<$'2\nAlice Martin\nn\n4\n'
  [ -f "$P/cockpit.json" ]
  [ "$(jq -r .owner.name "$P/cockpit.json")" = "Alice Martin" ]
  [ "$(jq -r .provider.type "$P/cockpit.json")" = keychain ]
  [ "$(jq -r .version "$P/cockpit.json")" = 1 ]
  [ -f "$P/instructions.md" ]
  [ -f "$P/mcp/servers.json" ]
  [ "$("$REAL_GIT" -C "$P" rev-list --count HEAD)" -eq 3 ]  # commit initial, fournisseur, marqueur de l'appareil
  [ "$("$REAL_GIT" -C "$P" branch --show-current)" = main ]
  [[ "$output" == *"/cockpit onboard"* ]]
  [ -L "$HOME/.claude/CLAUDE.md" ]
}

@test "setup : choix du fournisseur committé, profil propre, pull journalise profil OK" {
  run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
  [ -z "$("$REAL_GIT" -C "$P" status --porcelain)" ]
  "$REAL_GIT" -C "$P" log --format=%s | grep -qx 'chore(profil): fournisseur keychain'
  # Seul cockpit.json est dans ce commit.
  [ "$("$REAL_GIT" -C "$P" log -1 --format= --name-only --grep='fournisseur keychain')" = cockpit.json ]
  run "$COCKPIT" pull
  grep -q ' profil OK ' "$HOME/Library/Logs/cockpit/pull.log"
  ! grep -q ' profil ERREUR ' "$HOME/Library/Logs/cockpit/pull.log" || false
}

@test "setup : profil cloné sans fournisseur, choix committé et poussé sur son distant" {
  local src="$BATS_TEST_TMPDIR/source" bare="$BATS_TEST_TMPDIR/distant.git"
  mkdir -p "$src"
  cp -R "$REPO/templates/profile/." "$src/"
  jq '.owner.name = "Bob"' "$src/cockpit.json" > "$src/j" && mv "$src/j" "$src/cockpit.json"
  "$REAL_GIT" -C "$src" init -q -b main
  "$REAL_GIT" -C "$src" add -A
  "$REAL_GIT" -C "$src" commit -qm init
  "$REAL_GIT" clone -q --bare "$src" "$bare"
  run "$COCKPIT" setup <<<"1
$bare
4
"
  [ -z "$("$REAL_GIT" -C "$P" status --porcelain)" ]
  "$REAL_GIT" -C "$bare" log --format=%s main | grep -qx 'chore(profil): fournisseur keychain'
  [ "$(jq -r .provider.type <("$REAL_GIT" -C "$bare" show main:cockpit.json))" = keychain ]
}

@test "setup : commit du fournisseur impossible, avertissement et setup continue" {
  stub git "case \"\$*\" in *fournisseur*) exit 1 ;; esac; exec \"$REAL_GIT\" \"\$@\""
  run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
  [ "$(jq -r .provider.type "$P/cockpit.json")" = keychain ]
  [[ "$output" == *"⚠️"*"fournisseur"*"cockpit sync"* ]]
  [[ "$output" == *"/cockpit onboard"* ]]
  # Rien ne reste dans l'index : cockpit sync reprendra le changement.
  [ -z "$("$REAL_GIT" -C "$P" diff --cached --name-only)" ]
}

@test "setup sans profil : choix 1 clone l'URL donnée" {
  local src="$BATS_TEST_TMPDIR/source"
  mkdir -p "$src"
  cp -R "$REPO/templates/profile/." "$src/"
  jq '.owner.name = "Bob" | .provider.type = "keychain"' "$src/cockpit.json" > "$src/j" && mv "$src/j" "$src/cockpit.json"
  "$REAL_GIT" -C "$src" init -q -b main
  "$REAL_GIT" -C "$src" add -A
  "$REAL_GIT" -C "$src" commit -qm init
  "$REAL_GIT" clone -q --bare "$src" "$BATS_TEST_TMPDIR/distant.git"
  run "$COCKPIT" setup <<<"1
$BATS_TEST_TMPDIR/distant.git
"
  grep -qF "git clone" "$STUB_LOG"
  grep -qF "$BATS_TEST_TMPDIR/distant.git" "$STUB_LOG"
  [ "$(jq -r .owner.name "$P/cockpit.json")" = Bob ]
  # Fournisseur déjà choisi dans le profil cloné : pas de question.
  [[ "$output" != *"Fournisseur de secrets"* ]]
  ! grep -q "^gh " "$STUB_LOG" || false
}

@test "setup refuse une URL de clonage qui commence par un tiret" {
  run "$COCKPIT" setup <<<$'1\n--upload-pack=touch /tmp/x\n'
  [ "$status" -eq 2 ]
  [ ! -e "$P" ]
  ! grep -q "git clone" "$STUB_LOG" || false
}

@test "setup ne lance gh repo create qu'après un oui" {
  run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
  ! grep -q "^gh " "$STUB_LOG" || false
  rm -rf "$P"
  : > "$STUB_LOG"
  # Réponse vide : non par défaut.
  run "$COCKPIT" setup <<<$'2\nAlice\n\n4\n'
  ! grep -q "^gh " "$STUB_LOG" || false
  rm -rf "$P"
  : > "$STUB_LOG"
  run "$COCKPIT" setup <<<$'2\nAlice\no\n\n4\n'
  grep -qF "gh repo create cockpit-profil --private --source $P --push" "$STUB_LOG"
}

@test "setup crée le dépôt GitHub sous le nom saisi" {
  run "$COCKPIT" setup <<<$'2\nAlice\noui\nmon-profil\n4\n'
  grep -qF "gh repo create mon-profil --private --source $P --push" "$STUB_LOG"
}

@test "setup propose 1Password quand 1Password.app et op sont présents" {
  mkdir -p "$COCKPIT_APPS_DIRS/1Password.app" "$COCKPIT_APPS_DIRS/Proton Pass.app"
  run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
  [[ "$output" == *"1) 1Password (recommandé)"* ]]
  [[ "$output" != *"Proton Pass (recommandé)"* ]]
}

@test "setup propose Proton Pass sans le CLI op" {
  rm "$STUBS/op"
  mkdir -p "$COCKPIT_APPS_DIRS/1Password.app" "$COCKPIT_APPS_DIRS/Proton Pass.app" "$BATS_TEST_TMPDIR/bin"
  ln -s "$(command -v jq)" "$BATS_TEST_TMPDIR/bin/jq"
  PATH="$STUBS:$BATS_TEST_TMPDIR/bin:/usr/bin:/bin" run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
  [[ "$output" == *"Proton Pass (recommandé)"* ]]
}

@test "setup propose le trousseau quand aucun gestionnaire n'est détecté" {
  # Réponse vide : la recommandation est retenue.
  run "$COCKPIT" setup <<<$'2\nAlice\nn\n\n'
  [[ "$output" == *"Trousseau macOS (recommandé)"* ]]
  [ "$(jq -r .provider.type "$P/cockpit.json")" = keychain ]
}

@test "setup refuse un choix de fournisseur invalide sans toucher au profil" {
  run "$COCKPIT" setup <<<$'2\nAlice\nn\n9\n'
  [ "$status" -eq 2 ]
  [ "$(jq -r .provider.type "$P/cockpit.json")" = "" ]
}

@test "setup conserve les permissions et les autres clés de cockpit.json" {
  run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
  [ "$(jq -r .provider.vault "$P/cockpit.json")" = Cockpit ]
  [ "$(jq -c .skills "$P/cockpit.json")" = "[]" ]
  [ "$(stat -f %Lp "$P/cockpit.json")" = "$(stat -f %Lp "$REPO/templates/profile/cockpit.json")" ]
}

@test "setup sans identité git : message clair, aucun profil créé" {
  rm "$HOME/.gitconfig"
  GIT_CONFIG_NOSYSTEM=1 run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
  [ "$status" -ne 0 ]
  [[ "$output" == *"git config --global user.name"* ]]
  [ ! -e "$P" ]
}

@test "setup sans profil et sans réponse : rien de créé" {
  run "$COCKPIT" setup </dev/null
  [ "$status" -eq 2 ]
  [ ! -e "$P" ]
  ! grep -q "pass-cli" "$STUB_LOG" || false
}

@test "setup sur un deuxième Mac : profil présent, pas de questions sur le profil ni le fournisseur" {
  add_profile keychain
  run "$COCKPIT" setup <<<$'2\nIntrus\no\n1\n'
  [[ "$output" != *"Cloner un profil"* ]]
  [[ "$output" != *"Fournisseur de secrets"* ]]
  [ "$(jq -r .owner.name "$P/cockpit.json")" = "" ]
  [ "$(jq -r .provider.type "$P/cockpit.json")" = keychain ]
  ! grep -q "^gh " "$STUB_LOG" || false
  ! grep -q "git init" "$STUB_LOG" || false
  [ -L "$HOME/.claude/CLAUDE.md" ]
  [ -f "$HOME/Library/LaunchAgents/ch.cockpit.pull.plist" ]
}

@test "setup refuse un dossier profile existant sans cockpit.json" {
  mkdir -p "$P"
  echo x > "$P/autre"
  run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
  [ "$status" -eq 3 ]
  [ "$(cat "$P/autre")" = x ]
  [ ! -e "$P/cockpit.json" ]
}

# git_fails_on <sous-commande> : le faux git échoue sur cette sous-commande (après -C <dossier>).
git_fails_on() {
  stub git "echo \"git \$*\" >> \"\$STUB_LOG\"; [ \"\${1:-}\" = -C ] && [ \"\${3:-}\" = $1 ] && exit 1; exec \"$REAL_GIT\" \"\$@\""
}

@test "création du profil : un échec retire le dossier créé, une relance repart proprement" {
  for step in init add commit; do
    git_fails_on "$step"
    run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
    [ "$status" -ne 0 ] || { echo "étape $step : code 0"; return 1; }
    [ ! -e "$P" ] || { echo "étape $step : $P reste"; return 1; }
  done
  stub git "exec \"$REAL_GIT\" \"\$@\""
  run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
  [ "$(jq -r .owner.name "$P/cockpit.json")" = Alice ]
  [ "$("$REAL_GIT" -C "$P" rev-list --count HEAD)" -eq 3 ]  # commit initial, fournisseur, marqueur de l'appareil
}

@test "création du profil : échec de la copie du modèle, dossier retiré" {
  stub cp 'exit 1'
  run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
  [ "$status" -ne 0 ]
  [ ! -e "$P" ]
}

@test "création du profil dans un dossier vide existant : échec, le dossier reste vide" {
  mkdir -p "$P"
  git_fails_on commit
  run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
  [ "$status" -ne 0 ]
  [ -d "$P" ]
  [ -z "$(ls -A "$P")" ]
}

@test "clone sans cockpit.json : code 3 et dossier cloné retiré, une relance repart proprement" {
  local src="$BATS_TEST_TMPDIR/source"
  mkdir -p "$src"
  echo x > "$src/autre"
  "$REAL_GIT" -C "$src" init -q -b main
  "$REAL_GIT" -C "$src" add -A
  "$REAL_GIT" -C "$src" commit -qm init
  run "$COCKPIT" setup <<<"1
$src
"
  [ "$status" -eq 3 ]
  [[ "$output" == *"pas de cockpit.json"* ]]
  [ ! -e "$P" ]
  run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
  [ "$(jq -r .owner.name "$P/cockpit.json")" = Alice ]
}

@test "setup installe les outils avant de lire le profil" {
  add_profile keychain
  stub jq "echo \"jq-appelé\" >> \"\$STUB_LOG\"; exec $(command -v jq) \"\$@\""
  PATH="$STUBS:/usr/bin:/bin" run "$COCKPIT" setup </dev/null
  grep -q "^brew install" "$STUB_LOG"
  [ "$(grep -n -m1 '^brew install' "$STUB_LOG" | cut -d: -f1)" -lt "$(grep -n -m1 'jq-appelé' "$STUB_LOG" | cut -d: -f1)" ]
}

@test "setup refuse le bac à sable de Codex avant toute question" {
  CODEX_SANDBOX=seatbelt run "$COCKPIT" setup <<<$'2\nAlice\nn\n4\n'
  [ "$status" -eq 6 ]
  [ ! -e "$P" ]
  ! grep -q "brew" "$STUB_LOG" || false
}

@test "onboard.md : six étapes, saisie sécurisée, sauvegarde, test.sh, neutre" {
  local f="$REPO/skills/cockpit/onboard.md"
  for n in 1 2 3 4 5 6; do grep -q "^## $n\. " "$f"; done
  grep -q "cockpit discover\|\"\$C\" discover" "$f"
  grep -q "gh auth status" "$f"
  grep -q "saisie sécurisée" "$f"
  grep -q '"$C" secret' "$f"
  grep -q "test.sh" "$f"
  grep -q "cockpit-backup" "$f"
  grep -q "secrets/<skill>.env" "$f"
  ! grep -q "request_secret\|T3 Code" "$f" || false
  mkdir -p "$BATS_TEST_TMPDIR/chk" && cp "$f" "$BATS_TEST_TMPDIR/chk/"
  assert_no_personal_data "$BATS_TEST_TMPDIR/chk"
}

@test "profile_commit_json : profil sans dépôt propre, rien n'est commité ni poussé dans le moteur" {
  local bare="$BATS_TEST_TMPDIR/moteur.git"
  stub git "exec \"$REAL_GIT\" \"\$@\""
  add_profile keychain
  init_git_root
  "$REAL_GIT" clone -q --bare "$COCKPIT_ROOT" "$bare"
  "$REAL_GIT" -C "$COCKPIT_ROOT" remote add origin "$bare"
  "$REAL_GIT" -C "$COCKPIT_ROOT" fetch -q origin
  "$REAL_GIT" -C "$COCKPIT_ROOT" branch -q -u origin/main
  # Un commit local du moteur, pas encore publié : il ne doit pas partir.
  echo x > "$COCKPIT_ROOT/local.txt"
  "$REAL_GIT" -C "$COCKPIT_ROOT" add local.txt
  "$REAL_GIT" -C "$COCKPIT_ROOT" commit -qm local
  local before head
  before="$("$REAL_GIT" -C "$bare" rev-parse main)"
  head="$("$REAL_GIT" -C "$COCKPIT_ROOT" rev-parse HEAD)"
  jq '.provider.type = "proton"' "$P/cockpit.json" > "$P/j" && mv "$P/j" "$P/cockpit.json"
  run_strict profile_commit_json "chore(profil): fournisseur proton" "Choix du fournisseur"
  [ "$status" -eq 0 ]
  [ "$("$REAL_GIT" -C "$bare" rev-parse main)" = "$before" ]
  [ "$("$REAL_GIT" -C "$COCKPIT_ROOT" rev-parse HEAD)" = "$head" ]
}
