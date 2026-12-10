#!/usr/bin/env bats
load helpers

# Dépôt source factice avec un bin/cockpit qui journalise ses arguments.
setup() {
  setup_sandbox
  export PATH="$STUBS:/usr/bin:/bin"
  export COCKPIT_BREW_CHEMINS=""
  SRC="$BATS_TEST_TMPDIR/src"
  mkdir -p "$SRC/bin"
  printf '#!/bin/bash\necho "cockpit $*" >> "%s"\n' "$STUB_LOG" > "$SRC/bin/cockpit"
  chmod +x "$SRC/bin/cockpit"
  git -C "$SRC" init -q -b main
  git -C "$SRC" -c user.email=t@t -c user.name=t add -A
  git -C "$SRC" -c user.email=t@t -c user.name=t commit -qm init
  export COCKPIT_CLONE_URL="$SRC"
  stub uname 'echo Darwin'
  stub brew 'echo "brew $*" >> "$STUB_LOG"'
  stub gh 'echo "gh $*" >> "$STUB_LOG"; [ "$1 $2" != "auth status" ] || exit "${GH_AUTH:-0}"'
  mkdir -p "$HOME"
}

lancer() { run /bin/bash "$REPO/install.sh" < /dev/null; }

@test "syntaxe valide sous bash courant et bash 3.2" {
  bash -n "$REPO/install.sh"
  /bin/bash -n "$REPO/install.sh"
}

@test "refuse hors macOS" {
  stub uname 'echo Linux'
  lancer
  [ "$status" -eq 1 ]
  [ ! -e "$HOME/Cockpit" ]
}

@test "sans Homebrew : commande officielle et code 1, rien d'installé" {
  rm "$STUBS/brew"
  lancer
  [ "$status" -eq 1 ]
  [[ "$output" == *"brew.sh"* ]]
  [[ "$output" == *"Homebrew/install/HEAD/install.sh"* ]]
  [ ! -e "$HOME/Cockpit" ]
}

@test "brew hors du PATH : trouvé dans les emplacements connus" {
  mkdir -p "$BATS_TEST_TMPDIR/opt/bin"
  printf '#!/bin/bash\nif [ "$1" = shellenv ]; then echo "export PATH=\\"%s:\\$PATH\\""; else echo "brew $*" >> "%s"; fi\n' "$BATS_TEST_TMPDIR/opt/bin" "$STUB_LOG" > "$BATS_TEST_TMPDIR/opt/bin/brew"
  chmod +x "$BATS_TEST_TMPDIR/opt/bin/brew"
  mv "$STUBS/brew" "$BATS_TEST_TMPDIR/brew.sauve"
  export COCKPIT_BREW_CHEMINS="$BATS_TEST_TMPDIR/opt/bin/brew"
  rm "$STUBS/gh"
  lancer
  [ "$status" -eq 0 ]
  grep -q "brew install gh" "$STUB_LOG"
}

@test "installe seulement ce qui manque" {
  rm "$STUBS/gh"
  lancer
  [ "$status" -eq 0 ]
  grep -qx "brew install gh" "$STUB_LOG"
}

@test "installe jq s'il manque (lu par cockpit setup --questions), pas s'il est là" {
  # macOS récent fournit /usr/bin/jq : PATH système recopié sans jq.
  local sys="$BATS_TEST_TMPDIR/sys" f
  mkdir -p "$sys"
  for f in /usr/bin/* /bin/*; do
    [ "$(basename "$f")" = jq ] || [ -e "$sys/$(basename "$f")" ] || ln -s "$f" "$sys/$(basename "$f")"
  done
  export PATH="$STUBS:$sys"
  lancer
  [ "$status" -eq 0 ]
  grep -qx "brew install jq" "$STUB_LOG"
  : > "$STUB_LOG"
  stub jq 'exit 0'
  lancer
  [ "$status" -eq 0 ]
  ! grep -q "brew install jq" "$STUB_LOG" || false
}

@test "gh non connecté sans terminal : message et code 1, pas de gh auth login" {
  unset COCKPIT_CLONE_URL
  GH_AUTH=1 lancer
  [ "$status" -eq 1 ]
  [[ "$output" == *"gh auth login"* ]]
  ! grep -q "gh auth login" "$STUB_LOG" || false
  [ ! -e "$HOME/Cockpit" ]
}

@test "COCKPIT_CLONE_URL : aucun contrôle gh auth" {
  GH_AUTH=1 lancer
  [ "$status" -eq 0 ]
  ! grep -q "gh auth" "$STUB_LOG" || false
}

@test "dossier étranger : refus, rien de modifié" {
  mkdir -p "$HOME/Cockpit"
  echo x > "$HOME/Cockpit/perso.txt"
  lancer
  [ "$status" -eq 1 ]
  [ "$(ls "$HOME/Cockpit")" = "perso.txt" ]
  ! grep -q "cockpit setup" "$STUB_LOG" || false
}

@test "Cockpit déjà présent : pas de clone, setup lancé" {
  mkdir -p "$HOME/Cockpit/bin"
  printf '#!/bin/bash\necho "cockpit $*" >> "%s"\n' "$STUB_LOG" > "$HOME/Cockpit/bin/cockpit"
  chmod +x "$HOME/Cockpit/bin/cockpit"
  stub git 'echo "git $*" >> "$STUB_LOG"'
  lancer
  [ "$status" -eq 0 ]
  ! grep -q "^git clone" "$STUB_LOG" || false
  grep -qx "cockpit setup" "$STUB_LOG"
}

@test "chemin nominal : clone, retour arrière annoncé, setup lancé" {
  lancer
  [ "$status" -eq 0 ]
  [ -x "$HOME/Cockpit/bin/cockpit" ]
  [[ "$output" == *"bash ~/.cockpit-backup/dernier/restaurer.sh"* ]]
  grep -qx "cockpit setup" "$STUB_LOG"
}

@test "sans COCKPIT_CLONE_URL : clone par gh repo clone du dépôt par défaut" {
  unset COCKPIT_CLONE_URL
  stub gh 'echo "gh $*" >> "$STUB_LOG"; [ "$1 $2" != "repo clone" ] || { mkdir -p "$4/bin"; printf "#!/bin/bash\necho cockpit \$*>>\"%s\"\n" "$STUB_LOG" > "$4/bin/cockpit"; chmod +x "$4/bin/cockpit"; }'
  lancer
  [ "$status" -eq 0 ]
  grep -q "gh repo clone noquioz/cockpit " "$STUB_LOG"
}

@test "--sans-setup : clone, retour arrière annoncé, setup non lancé, étape suivante donnée" {
  run /bin/bash "$REPO/install.sh" --sans-setup < /dev/null
  [ "$status" -eq 0 ]
  [ -x "$HOME/Cockpit/bin/cockpit" ]
  [[ "$output" == *"bash ~/.cockpit-backup/dernier/restaurer.sh"* ]]
  [[ "$output" == *"Cockpit est cloné. Étape suivante : ~/Cockpit/bin/cockpit setup --questions"* ]]
  ! grep -q "cockpit setup" "$STUB_LOG" || false
}

@test "--sans-setup : forme curl, bash -c avec -- en \$0" {
  run /bin/bash -c "$(cat "$REPO/install.sh")" -- --sans-setup < /dev/null
  [ "$status" -eq 0 ]
  [ -x "$HOME/Cockpit/bin/cockpit" ]
  ! grep -q "cockpit setup" "$STUB_LOG" || false
}

@test "option inconnue : code 2, rien de cloné" {
  run /bin/bash "$REPO/install.sh" --bidon < /dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"--bidon"* ]]
  [ ! -e "$HOME/Cockpit" ]
}

@test "gh non connecté sans terminal : donne la commande de connexion exacte" {
  unset COCKPIT_CLONE_URL
  GH_AUTH=1 lancer
  [ "$status" -eq 1 ]
  [[ "$output" == *"gh auth login --web --clipboard --git-protocol https --hostname github.com"* ]]
}

@test "windows (Git Bash) : winget installe gh et jq qui manquent, puis clone et setup" {
  stub uname 'echo MINGW64_NT-10.0-26100'
  stub winget 'echo "winget $*" >> "$STUB_LOG"'
  rm "$STUBS/brew" "$STUBS/gh"
  stub gh 'echo "gh $*" >> "$STUB_LOG"'
  local sys="$BATS_TEST_TMPDIR/sys" f
  mkdir -p "$sys"
  for f in /usr/bin/* /bin/*; do
    case "$(basename "$f")" in jq|gh) continue ;; esac
    [ -e "$sys/$(basename "$f")" ] || ln -s "$f" "$sys/$(basename "$f")"
  done
  mv "$STUBS/gh" "$BATS_TEST_TMPDIR/gh.sauve"
  export PATH="$STUBS:$sys"
  lancer
  [ "$status" -eq 0 ]
  grep -q "winget install -e --id GitHub.cli" "$STUB_LOG"
  grep -q "winget install -e --id jqlang.jq" "$STUB_LOG"
  grep -qx "cockpit setup" "$STUB_LOG"
}

@test "windows (Git Bash) sans winget : message et code 1" {
  stub uname 'echo MINGW64_NT-10.0-26100'
  lancer
  [ "$status" -eq 1 ]
  [[ "$output" == *"winget est absent"* ]]
  [ ! -e "$HOME/Cockpit" ]
}
