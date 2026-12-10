#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  add_skill alpha
  echo "# instructions" > "$COCKPIT_ROOT/AGENTS.md"
  # Comme dans le vrai dépôt, le profil est ignoré par le git du moteur.
  echo "/profile/" > "$COCKPIT_ROOT/.gitignore"
  add_profile
  init_git_root
  ORIGIN="$BATS_TEST_TMPDIR/origin.git"
  git clone -q --bare "$COCKPIT_ROOT" "$ORIGIN"
  git -C "$COCKPIT_ROOT" remote add origin "$ORIGIN"
  git -C "$COCKPIT_ROOT" fetch -q origin
  git -C "$COCKPIT_ROOT" branch -q -u origin/main
  OTHER="$BATS_TEST_TMPDIR/autre mac"
  git clone -q "$ORIGIN" "$OTHER"
  # link avant la capture du profil : il y inscrit l'appareil (machines).
  "$COCKPIT" link >/dev/null 2>&1
  init_git_profile
  P="$COCKPIT_ROOT/profile"
  POTHER="$BATS_TEST_TMPDIR/autre profil"
  git clone -q "$PORIGIN" "$POTHER"
  LOG="$HOME/Library/Logs/cockpit/pull.log"
}

teardown() {
  # Distant rendu en lecture seule par un test : rétabli pour le nettoyage de bats.
  chmod -R u+w "$ORIGIN" 2>/dev/null || true
}

# Publie un changement du profil depuis l'autre machine.
push_profile_from_other() {
  echo "$1" >> "$POTHER/instructions.md"
  git -C "$POTHER" commit -qam "$1" && git -C "$POTHER" push -q
}

# Publie un changement depuis l'autre machine.
push_from_other() {
  mkdir -p "$OTHER/skills/$1"
  printf -- '---\nname: %s\ndescription: test\n---\n' "$1" > "$OTHER/skills/$1/SKILL.md"
  git -C "$OTHER" add -A && git -C "$OTHER" commit -qm "ajout $1" && git -C "$OTHER" push -q
}

# --- pull -----------------------------------------------------------------------

@test "pull avance en fast-forward et relance link" {
  push_from_other gamma
  run "$COCKPIT" pull
  [ "$status" -eq 0 ]
  [ -f "$COCKPIT_ROOT/skills/gamma/SKILL.md" ]
  [ -L "$HOME/.claude/skills/gamma" ]
  grep -q " moteur OK " "$LOG"
  [[ "$(tail -n1 "$LOG")" == *" profil OK "* ]]
}

@test "pull avance aussi le profil" {
  push_profile_from_other "règle de l'autre machine"
  run "$COCKPIT" pull
  [ "$status" -eq 0 ]
  grep -q "règle de l'autre machine" "$P/instructions.md"
  [[ "$(tail -n1 "$LOG")" == *" profil OK $(git -C "$P" rev-parse --short HEAD)"* ]]
}

@test "pull refuse un dépôt modifié" {
  echo "modif en cours" >> "$COCKPIT_ROOT/AGENTS.md"
  push_from_other gamma
  before=$(git -C "$COCKPIT_ROOT" rev-parse HEAD)
  run "$COCKPIT" pull
  [ "$status" -eq 1 ]
  grep -q "modif en cours" "$COCKPIT_ROOT/AGENTS.md"
  [ "$(git -C "$COCKPIT_ROOT" rev-parse HEAD)" = "$before" ]
  grep -q " moteur ERREUR .*sync --moteur" "$LOG"
}

@test "pull refuse une divergence" {
  echo "local" >> "$COCKPIT_ROOT/AGENTS.md"
  git -C "$COCKPIT_ROOT" commit -qam "local"
  before=$(git -C "$COCKPIT_ROOT" rev-parse HEAD)
  push_from_other gamma
  run "$COCKPIT" pull
  [ "$status" -eq 1 ]
  [ "$(git -C "$COCKPIT_ROOT" rev-parse HEAD)" = "$before" ]
  grep -q " moteur ERREUR .*diverg" "$LOG"
}

@test "pull avance le moteur même si le profil diverge" {
  echo "local" >> "$P/instructions.md"
  git -C "$P" commit -qam "local"
  pbefore=$(git -C "$P" rev-parse HEAD)
  push_profile_from_other "distant"
  push_from_other gamma
  run "$COCKPIT" pull
  [ "$status" -eq 1 ]
  [ "$(git -C "$COCKPIT_ROOT" rev-parse HEAD)" = "$(git -C "$ORIGIN" rev-parse main)" ]
  [ "$(git -C "$P" rev-parse HEAD)" = "$pbefore" ]
  [ "$(grep -c " moteur OK " "$LOG")" -eq 1 ]
  [ "$(grep -c " profil ERREUR .*diverg" "$LOG")" -eq 1 ]
  [ -L "$HOME/.claude/skills/gamma" ]
}

@test "pull sans profil : le moteur avance, l'erreur du profil renvoie vers cockpit setup" {
  rm -rf "$P"
  push_from_other gamma
  run "$COCKPIT" pull
  [ "$status" -eq 1 ]
  [ "$(git -C "$COCKPIT_ROOT" rev-parse HEAD)" = "$(git -C "$ORIGIN" rev-parse main)" ]
  grep -q " moteur OK " "$LOG"
  [[ "$(tail -n1 "$LOG")" == *" profil ERREUR "*"cockpit setup"* ]]
  [[ "$output" != *"jq:"* ]]
  # link n'est pas lancé sans profil.
  [ ! -L "$HOME/.claude/skills/gamma" ]
}

@test "pull ne confond pas un profil hors de git avec le moteur" {
  rm -rf "$P/.git"
  push_from_other gamma
  run "$COCKPIT" pull
  [ "$status" -eq 1 ]
  [ "$(grep -c " moteur OK " "$LOG")" -eq 1 ]
  grep -q " profil ERREUR .*git" "$LOG"
}

# --- sync -----------------------------------------------------------------------

@test "sync commit et pousse le profil" {
  echo "nouvelle règle" >> "$P/instructions.md"
  run "$COCKPIT" sync "docs: nouvelle règle"
  [ "$status" -eq 0 ]
  [ "$(git -C "$PORIGIN" log -1 --format=%s main)" = "docs: nouvelle règle" ]
}

@test "cockpit sync publie le profil et ne touche pas au moteur" {
  echo "règle du profil" >> "$P/instructions.md"
  echo "changement du moteur" >> "$COCKPIT_ROOT/AGENTS.md"
  run "$COCKPIT" sync "docs: profil"
  [ "$status" -eq 0 ]
  [ "$(git -C "$PORIGIN" log -1 --format=%s main)" = "docs: profil" ]
  [ "$(git -C "$ORIGIN" log -1 --format=%s main)" = "init" ]
  [ "$(git -C "$COCKPIT_ROOT" log -1 --format=%s)" = "init" ]
  [ -n "$(git -C "$COCKPIT_ROOT" status --porcelain)" ]
  [[ "$output" == *"sync --moteur"* ]]
}

@test "sync --moteur publie le moteur" {
  echo "changement du moteur" >> "$COCKPIT_ROOT/AGENTS.md"
  echo "règle du profil" >> "$P/instructions.md"
  run "$COCKPIT" sync --moteur "feat: moteur"
  [ "$status" -eq 0 ]
  [ "$(git -C "$ORIGIN" log -1 --format=%s main)" = "feat: moteur" ]
  [ "$(git -C "$PORIGIN" log -1 --format=%s main)" = "init" ]
  [ -n "$(git -C "$P" status --porcelain)" ]
}

@test "push du moteur refusé : propose fork et pull request" {
  chmod -R a-w "$ORIGIN"
  echo "changement du moteur" >> "$COCKPIT_ROOT/AGENTS.md"
  run "$COCKPIT" sync --moteur "feat: moteur"
  [ "$status" -eq 1 ]
  [[ "$output" == *"fork"* ]]
  [[ "$output" == *"pull request"* ]]
  [ "$(git -C "$COCKPIT_ROOT" log -1 --format=%s)" = "feat: moteur" ]
  [ "$(git -C "$ORIGIN" log -1 --format=%s main)" = "init" ]
}

@test "sync sans message refuse" {
  echo "nouvelle règle" >> "$P/instructions.md"
  run "$COCKPIT" sync
  [ "$status" -eq 2 ]
  [[ "$output" == *"donne un message"* ]]
  [ -n "$(git -C "$P" status --porcelain)" ]
}

@test "sync sans changement ne fait rien" {
  run "$COCKPIT" sync
  [ "$status" -eq 0 ]
  [[ "$output" == *"rien à publier"* ]]
}

@test "sync récupère aussi les changements distants" {
  push_profile_from_other "règle distante"
  echo "nouvelle règle" >> "$P/AUTRE.md"
  run "$COCKPIT" sync "docs: règle"
  [ "$status" -eq 0 ]
  grep -q "règle distante" "$P/instructions.md"
  [ "$(git -C "$PORIGIN" log -1 --format=%s main)" = "docs: règle" ]
}

@test "sync --moteur récupère et relie les nouveautés du moteur" {
  push_from_other gamma
  echo "nouvelle règle" >> "$COCKPIT_ROOT/AGENTS.md"
  run "$COCKPIT" sync --moteur "docs: règle"
  [ "$status" -eq 0 ]
  [ -L "$HOME/.claude/skills/gamma" ]
  [ "$(git -C "$ORIGIN" log -1 --format=%s main)" = "docs: règle" ]
}

@test "sync en conflit annule le rebase" {
  echo "version A" >> "$P/instructions.md"
  push_profile_from_other "version B"
  run "$COCKPIT" sync "A"
  [ "$status" -eq 1 ]
  [[ "$output" == *"instructions.md"* ]]
  [ ! -d "$P/.git/rebase-merge" ] && [ ! -d "$P/.git/rebase-apply" ]
}

@test "sync refuse un secret en clair" {
  echo "TOKEN=pst""_abc123::cle" > "$P/fuite.env"
  run "$COCKPIT" sync "oups"
  [ "$status" -eq 1 ]
  [[ "$output" == *"fuite.env"* ]]
  [ "$(git -C "$PORIGIN" log -1 --format=%s main)" = "init" ]
  [ -z "$(git -C "$P" diff --cached --name-only)" ]
}

@test "sync --moteur refuse un secret en clair" {
  echo "TOKEN=pst""_abc123::cle" > "$COCKPIT_ROOT/fuite.env"
  run "$COCKPIT" sync --moteur "oups"
  [ "$status" -eq 1 ]
  [[ "$output" == *"fuite.env"* ]]
  [ "$(git -C "$ORIGIN" log -1 --format=%s main)" = "init" ]
}

@test "scan refuse une valeur en clair dans profile/secrets" {
  printf '# service\nTOKEN=cockpit://demo/token\nCLE=valeur-en-clair-42\n' > "$P/secrets/demo.env"
  run "$COCKPIT" sync "feat: demo"
  [ "$status" -eq 1 ]
  [[ "$output" == *"secrets/demo.env"* ]]
  [[ "$output" != *"valeur-en-clair-42"* ]]
  [ "$(git -C "$PORIGIN" log -1 --format=%s main)" = "init" ]
  [ -z "$(git -C "$P" diff --cached --name-only)" ]
}

@test "sync accepte des références cockpit:// dans profile/secrets" {
  printf '# service\n\nTOKEN=cockpit://demo/token\n' > "$P/secrets/demo.env"
  run "$COCKPIT" sync "feat: demo"
  [ "$status" -eq 0 ]
  [ "$(git -C "$PORIGIN" log -1 --format=%s main)" = "feat: demo" ]
  git -C "$PORIGIN" show main:secrets/demo.env | grep -q "TOKEN=cockpit://demo/token"
}

@test "sync refuse une valeur en clair déjà commitée puis retirée dans profile/secrets" {
  printf 'CLE=valeur-en-clair-42\n' > "$P/secrets/demo.env"
  git -C "$P" add -A && git -C "$P" commit -qm ajout
  printf 'CLE=cockpit://demo/cle\n' > "$P/secrets/demo.env"
  git -C "$P" commit -qam retrait
  run "$COCKPIT" sync
  [ "$status" -eq 1 ]
  [[ "$output" == *"secrets/demo.env"* ]]
  [[ "$output" != *"valeur-en-clair-42"* ]]
  [ "$(git -C "$PORIGIN" log -1 --format=%s main)" = "init" ]
}

@test "sync sans profil : code 3, renvoie vers cockpit setup" {
  rm -rf "$P"
  run "$COCKPIT" sync "docs: x"
  [ "$status" -eq 3 ]
  [[ "$output" == *"cockpit setup"* ]]
}

@test "sync ne publie pas le moteur quand le profil est hors de git" {
  rm -rf "$P/.git"
  echo "nouvelle règle" >> "$P/instructions.md"
  echo "changement du moteur" >> "$COCKPIT_ROOT/AGENTS.md"
  run "$COCKPIT" sync "docs: x"
  [ "$status" -eq 3 ]
  [ "$(git -C "$COCKPIT_ROOT" log -1 --format=%s)" = "init" ]
  [ "$(git -C "$ORIGIN" log -1 --format=%s main)" = "init" ]
}

@test "sync d'un profil sans distant : gardé localement, avertit" {
  git -C "$P" remote remove origin
  echo "nouvelle règle" >> "$P/instructions.md"
  run "$COCKPIT" sync "docs: x"
  [ "$status" -eq 0 ]
  [[ "$output" == *"⚠️"*"distant"* ]]
  [ "$(git -C "$P" log -1 --format=%s)" = "docs: x" ]
}

@test "le plist généré contient le chemin et l'intervalle 3600" {
  stub launchctl 'echo "launchctl $*" >> "$STUB_LOG"'
  load_libs
  run install_schedule
  [ "$status" -eq 0 ]
  plist="$HOME/Library/LaunchAgents/ch.cockpit.pull.plist"
  plutil -lint "$plist"
  grep -q "<string>$COCKPIT_ROOT/bin/cockpit</string>" "$plist"
  grep -q "<integer>3600</integer>" "$plist"
  grep -q "launchctl bootstrap gui/$(id -u) $plist" "$STUB_LOG"
}

@test "le plist inclut ~/.local/bin pour trouver claude" {
  stub launchctl 'exit 0'
  load_libs
  install_schedule >/dev/null 2>&1
  grep -q "<string>$HOME/.local/bin:/opt/homebrew/bin" "$HOME/Library/LaunchAgents/ch.cockpit.pull.plist"
}

@test "install_schedule réessaie si bootstrap échoue juste après bootout" {
  stub launchctl '
if [ "$1" = bootstrap ] && [ ! -e "$BATS_TEST_TMPDIR/deja" ]; then touch "$BATS_TEST_TMPDIR/deja"; echo "Bootstrap failed: 5" >&2; exit 5; fi
exit 0'
  run_strict install_schedule
  [ "$status" -eq 0 ]
}


@test "sync refuse de pousser un secret déjà commité à la main" {
  echo "TOKEN=pst""_abc123::cle" > "$P/fuite.env"
  git -C "$P" add -A && git -C "$P" commit -qm "à la main"
  run "$COCKPIT" sync
  [ "$status" -eq 1 ]
  [[ "$output" == *"fuite.env"* ]]
  [ "$(git -C "$PORIGIN" log -1 --format=%s main)" = "init" ]
}

@test "sync refuse un secret ajouté puis retiré dans des commits non publiés" {
  echo "TOKEN=pst""_abc123::cle" > "$P/fuite.env"
  git -C "$P" add -A && git -C "$P" commit -qm ajout
  git -C "$P" rm -q fuite.env && git -C "$P" commit -qm retrait
  run "$COCKPIT" sync
  [ "$status" -eq 1 ]
  [ "$(git -C "$PORIGIN" log -1 --format=%s main)" = "init" ]
}

@test "sync refuse un conflit non résolu" {
  echo "local" >> "$P/instructions.md"
  git -C "$P" stash -q
  echo "autre" >> "$P/instructions.md"
  git -C "$P" commit -qam autre
  git -C "$P" stash pop -q || true
  run "$COCKPIT" sync "oups"
  [ "$status" -eq 1 ]
  [[ "$output" == *"conflit"* ]]
  ! git -C "$PORIGIN" show main:instructions.md | grep -q '^<<<<<<<' || false
}

@test "sync signale une panne réseau sans erreur brute" {
  git -C "$P" remote set-url origin "$BATS_TEST_TMPDIR/nexiste-pas.git"
  echo "règle" >> "$P/instructions.md"
  run "$COCKPIT" sync "docs: règle"
  [ "$status" -eq 1 ]
  [[ "$output" == *"injoignable"* ]]
  [[ "$output" != *"no rebase in progress"* ]]
}

@test "pull journalise un échec de liaison" {
  # MCP déclaré dans le profil local, link relancé par une nouveauté du moteur.
  echo '{"servers":[{"name":"x","url":"https://x"}]}' > "$COCKPIT_ROOT/profile/mcp/servers.json"
  git -C "$P" commit -qam mcp
  push_from_other gamma
  stub claude '[ "$2" = add-json ] && exit 1; exit 0'
  run "$COCKPIT" pull
  [ "$status" -eq 1 ]
  [[ "$(tail -n1 "$LOG")" == *" profil ERREUR "*"link"* ]]
}

@test "pull journalise une avance impossible" {
  push_from_other gamma
  : > "$COCKPIT_ROOT/.git/index.lock"
  run "$COCKPIT" pull
  [ "$status" -eq 1 ]
  grep -q " moteur ERREUR " "$LOG"
}

@test "pull retente un link qui a échoué, même sans nouveauté" {
  # MCP déclaré dans le profil local, link relancé par une nouveauté du moteur.
  echo '{"servers":[{"name":"x","url":"https://x"}]}' > "$COCKPIT_ROOT/profile/mcp/servers.json"
  git -C "$P" commit -qam mcp
  push_from_other gamma
  stub claude '[ "$2" = add-json ] && exit 1; exit 0'
  run "$COCKPIT" pull
  [ "$status" -eq 1 ]
  stub claude 'echo "claude $*" >> "$STUB_LOG"'
  : > "$STUB_LOG"
  run "$COCKPIT" pull
  [ "$status" -eq 0 ]
  grep -q "claude mcp add-json -s user x" "$STUB_LOG"
  : > "$STUB_LOG"
  run "$COCKPIT" pull
  [ ! -s "$STUB_LOG" ]
}

# Premier pull après la fusion : l'ancien code a avancé le dépôt et lancé l'ancien link,
# qui a gardé CLAUDE.md vers la racine et effacé des liens, puis retiré link.pending.
simulate_old_link() {
  local state="$HOME/Library/Application Support/cockpit"
  ln -sfn "$COCKPIT_ROOT/AGENTS.md" "$HOME/.claude/CLAUDE.md"
  ln -sfn "$COCKPIT_ROOT/AGENTS.md" "$HOME/.codex/AGENTS.md"
  rm -f "$HOME/.claude/skills/alpha" "$HOME/.codex/skills/alpha"
  rm -f "$state/AGENTS.md" "$state/link.engine" "$HOME/Library/Logs/cockpit/link.pending"
}

@test "pull rétablit les liens laissés par l'ancien link, sans nouveauté ni link.pending" {
  simulate_old_link
  before=$(git -C "$COCKPIT_ROOT" rev-parse HEAD)
  run "$COCKPIT" pull
  [ "$status" -eq 0 ]
  [ "$(git -C "$COCKPIT_ROOT" rev-parse HEAD)" = "$before" ]
  gen="$HOME/Library/Application Support/cockpit/AGENTS.md"
  [ -f "$gen" ]
  [ "$(readlink "$HOME/.claude/CLAUDE.md")" = "$gen" ]
  [ "$(readlink "$HOME/.codex/AGENTS.md")" = "$gen" ]
  [ -L "$HOME/.claude/skills/alpha" ]
  [ -L "$HOME/.codex/skills/alpha" ]
}

@test "pull relance link si CLAUDE.md ne pointe pas vers les instructions générées" {
  ln -sfn "$COCKPIT_ROOT/AGENTS.md" "$HOME/.claude/CLAUDE.md"
  run "$COCKPIT" pull
  [ "$status" -eq 0 ]
  [ "$(readlink "$HOME/.claude/CLAUDE.md")" = "$HOME/Library/Application Support/cockpit/AGENTS.md" ]
}

@test "pull relance link si le moteur a changé depuis le dernier link réussi" {
  rm -f "$HOME/.claude/skills/alpha"
  echo "ancienne-version" > "$HOME/Library/Application Support/cockpit/link.engine"
  run "$COCKPIT" pull
  [ "$status" -eq 0 ]
  [ -L "$HOME/.claude/skills/alpha" ]
  [ "$(cat "$HOME/Library/Application Support/cockpit/link.engine")" = "$(git -C "$COCKPIT_ROOT" rev-parse HEAD)" ]
}

@test "pull sans nouveauté et liens à jour : link n'est pas relancé" {
  rm -f "$HOME/.claude/skills/alpha"
  run "$COCKPIT" pull
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.claude/skills/alpha" ]
}

@test "le link qui suit sync est précédé d'un instantané, gardé s'il change quelque chose" {
  run "$COCKPIT" sync
  [ "$status" -eq 0 ]
  ! ls -d "$HOME"/.cockpit-backup/*-sync >/dev/null 2>&1 || false
  push_from_other gamma
  run "$COCKPIT" sync --moteur
  [ "$status" -eq 0 ]
  [ -L "$HOME/.claude/skills/gamma" ]
  [[ "$output" == *"Instantané d'avant sync"* ]]
  snap="$(ls -d "$HOME"/.cockpit-backup/*-sync)"
  [ "$(jq -r .motif "$snap/manifest.json")" = sync ]
  [ ! -e "$snap/fichiers$HOME/.claude/skills/gamma" ] && [ ! -L "$snap/fichiers$HOME/.claude/skills/gamma" ]
}
