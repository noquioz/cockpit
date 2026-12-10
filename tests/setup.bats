#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  add_profile
  # Profil sauvegardé sur un distant, sinon le doctor final de setup est rouge.
  init_git_profile
  add_skill alpha
  echo "# instructions" > "$COCKPIT_ROOT/AGENTS.md"
  export STATE="$BATS_TEST_TMPDIR/state" KEYCHAIN_LOG="$BATS_TEST_TMPDIR/keychain.log"
  mkdir -p "$STATE"
  # pass-cli factice avec un état (coffre, agent) et deux sessions (perso / agent).
  stub pass-cli '
who=perso; [ -n "${PROTON_PASS_SESSION_DIR:-}" ] && who=agent
echo "pass-cli[$who] $* | pat=${PROTON_PASS_PERSONAL_ACCESS_TOKEN:+present}" >> "$STUB_LOG"
case "$1 ${2:-}" in
  "--version "*) echo "Proton Pass CLI 2.7.1 (unknown)" ;;
  "info "*) [ $who = perso ] && exit "${STUB_PERSONAL_INFO:-0}"; exit 0 ;;
  "login "*) exit 0 ;;
  "vault list") if [ -e "$STATE/vault" ]; then echo "- [s1]: Cockpit"; else echo "- [s0]: Personal"; fi ;;
  "vault create") touch "$STATE/vault" ;;
  "agent list") [ -e "$STATE/agent" ] && echo "- [pat_1]: cockpit-testmac (expires: 2099-01-01)"; exit 0 ;;
  "agent create") touch "$STATE/agent"; echo "{\"token\":\"PROTON_PASS_PERSONAL_ACCESS_TOKEN=pst""_CREE::k\",\"instruction\":\"x\"}" ;;
  "agent renew") echo "{\"token\":\"PROTON_PASS_PERSONAL_ACCESS_TOKEN=pst""_RENOUVELE::k\",\"instruction\":\"x\"}" ;;
esac'
  stub security '
echo "$*" >> "$STATE/security-argv"
if [ "$1" = -i ]; then cat >> "$KEYCHAIN_LOG"; sed -n "s/.* -w \"\([^\"]*\)\".*$/\1/p" "$KEYCHAIN_LOG" | tail -n1 > "$STATE/token"; exit 0; fi
cat "$STATE/token" 2>/dev/null || echo faux-token-de-test'
  stub launchctl 'exit 0'
  stub brew 'echo "brew $*" >> "$STUB_LOG"'
}

@test "setup crée coffre et agent sur un compte vierge" {
  run "$COCKPIT" setup
  [ "$status" -eq 0 ]
  grep -q "pass-cli\[perso\] vault create --name Cockpit" "$STUB_LOG"
  grep -q "pass-cli\[perso\] agent create cockpit-testmac --expiration 1y --vault Cockpit" "$STUB_LOG"
  grep -q -- '-U -s "cockpit-proton-agent" -a "cockpit-testmac" -w "pst'"_CREE::k\"" "$KEYCHAIN_LOG"
  [ -L "$HOME/.claude/skills/alpha" ]
  [ -f "$HOME/Library/LaunchAgents/ch.cockpit.pull.plist" ]
}

@test "setup renouvelle un agent existant" {
  touch "$STATE/vault" "$STATE/agent"
  run "$COCKPIT" setup
  [ "$status" -eq 0 ]
  grep -q "agent renew cockpit-testmac --expiration 1y" "$STUB_LOG"
  ! grep -q "agent create" "$STUB_LOG" || false
  ! grep -q "vault create" "$STUB_LOG" || false
}

@test "COCKPIT_SKIP_LAUNCHD : setup n'appelle pas launchctl et le dit" {
  stub launchctl 'echo "launchctl $*" >> "$STUB_LOG"'
  COCKPIT_SKIP_LAUNCHD=1 run "$COCKPIT" setup
  [ "$status" -eq 0 ]
  ! grep -q "launchctl" "$STUB_LOG" || false
  [ ! -e "$HOME/Library/LaunchAgents/ch.cockpit.pull.plist" ]
  [[ "$output" == *"Synchronisation horaire non installée (COCKPIT_SKIP_LAUNCHD)"* ]]
}

@test "COCKPIT_KEYCHAIN : les jetons machine passent par le trousseau d'essai" {
  export COCKPIT_KEYCHAIN="$BATS_TEST_TMPDIR/essai.keychain-db"
  run "$COCKPIT" setup
  [ "$status" -eq 0 ]
  grep -qF -- "$COCKPIT_KEYCHAIN" "$STATE/security-argv"
  grep -qF -- "-w \"pst""_CREE::k\" \"$COCKPIT_KEYCHAIN\"" "$KEYCHAIN_LOG"
}

@test "setup est rejouable" {
  "$COCKPIT" setup >/dev/null 2>&1
  run "$COCKPIT" setup
  [ "$status" -eq 0 ]
}

@test "setup n'affiche jamais le token" {
  run "$COCKPIT" setup
  [[ "$output" != *"pst_"* ]]
}

@test "setup lance la connexion personnelle si nécessaire" {
  STUB_PERSONAL_INFO=1 run "$COCKPIT" setup
  [ "$status" -eq 0 ]
  grep -q "pass-cli\[perso\] login | pat=$" "$STUB_LOG"
}

@test "renew met à jour le trousseau et oublie la session agent" {
  touch "$STATE/vault" "$STATE/agent"
  mkdir -p "$HOME/Library/Application Support/cockpit/pass-session"
  run "$COCKPIT" renew
  [ "$status" -eq 0 ]
  grep -q -- '-w "pst'"_RENOUVELE::k\"" "$KEYCHAIN_LOG"
  [ ! -d "$HOME/Library/Application Support/cockpit/pass-session" ]
  [[ "$output" != *"pst_"* ]]
}

@test "setup et renew refusent le bac à sable de Codex" {
  CODEX_SANDBOX=seatbelt run "$COCKPIT" setup
  [ "$status" -eq 6 ]
  CODEX_SANDBOX=seatbelt run "$COCKPIT" renew
  [ "$status" -eq 6 ]
  ! grep -q "pass-cli" "$STUB_LOG" || false
}

@test "setup installe fd, exigé par les instructions communes" {
  stub jq '/usr/bin/jq "$@"'
  PATH="$STUBS:/usr/bin:/bin" run "$COCKPIT" setup
  grep -qE "^brew install( [a-z-]+)* fd( |$)" "$STUB_LOG"
}

@test "les sorties lues ont un format imposé" {
  touch "$STATE/vault" "$STATE/agent"
  run "$COCKPIT" setup
  grep -q "pass-cli\[perso\] vault list --output human" "$STUB_LOG"
  grep -q "pass-cli\[perso\] agent list --output human" "$STUB_LOG"
  grep -q "agent renew cockpit-testmac --expiration 1y --output json" "$STUB_LOG"
}

@test "setup ne crée pas de second coffre si la liste des coffres échoue" {
  stub pass-cli 'echo "pass-cli $*" >> "$STUB_LOG"; case "$1 ${2:-}" in "vault list") exit 1 ;; *) exit 0 ;; esac'
  run "$COCKPIT" setup
  [ "$status" -ne 0 ]
  ! grep -q "vault create" "$STUB_LOG" || false
}

@test "le token n'est jamais passé en argument au trousseau" {
  run "$COCKPIT" setup
  [ "$status" -eq 0 ]
  ! grep -q "pst""_" "$STATE/security-argv" || false
}

@test "setup sans profil et sans réponse : code 2, ni profil ni coffre créés" {
  rm -rf "$COCKPIT_ROOT/profile"
  run "$COCKPIT" setup </dev/null
  [ "$status" -eq 2 ]
  [ ! -e "$COCKPIT_ROOT/profile" ]
  ! grep -q "pass-cli" "$STUB_LOG" || false
}

@test "setup crée le coffre nommé dans le profil" {
  jq '.provider.vault = "Agents"' "$COCKPIT_ROOT/profile/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$COCKPIT_ROOT/profile/cockpit.json"
  run "$COCKPIT" setup
  grep -q "pass-cli\[perso\] vault create --name Agents" "$STUB_LOG"
  grep -q "agent create cockpit-testmac --expiration 1y --vault Agents" "$STUB_LOG"
}

@test "setup prend un instantané gardé de motif setup, et restore le défait" {
  B="$HOME/.cockpit-backup"
  run_strict backup_state_print
  [ "$status" -eq 0 ]
  avant="$output"
  run "$COCKPIT" setup
  [ "$status" -eq 0 ]
  [ -L "$HOME/.claude/skills/alpha" ]
  # Un seul instantané : le link de setup n'en prend pas un deuxième.
  [ "$(ls -d "$B"/[0-9]*/manifest.json | wc -l | tr -d ' ')" -eq 1 ]
  snap="$B/$(readlink "$B/dernier")"
  [[ "$(basename "$snap")" == *-setup ]]
  [ "$(jq -r .motif "$snap/manifest.json")" = setup ]
  [ "$(jq -r .garder "$snap/manifest.json")" = true ]
  # Le message de l'instantané vient avant la dernière ligne de setup.
  [[ "$output" == *"Instantané d'avant setup"*"Ouvre ton agent"* ]]
  run "$COCKPIT" restore --oui "$(basename "$snap")"
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.claude/skills/alpha" ] && [ ! -L "$HOME/.claude/skills/alpha" ]
  [ ! -e "$HOME/Library/LaunchAgents/ch.cockpit.pull.plist" ]
  # pull.suspendu est posé exprès par la restauration.
  rm "$HOME/Library/Application Support/cockpit/pull.suspendu"
  run_strict backup_state_print
  [ "$output" = "$avant" ]
}

@test "setup ajoute .gitattributes à un profil existant qui n'en a pas" {
  rm -f "$COCKPIT_ROOT/profile/.gitattributes"
  git -C "$COCKPIT_ROOT/profile" -c user.email=t@t -c user.name=t commit -qam "sans" || true
  run "$COCKPIT" setup
  [ "$status" -eq 0 ]
  cmp -s "$REPO/.gitattributes" "$COCKPIT_ROOT/profile/.gitattributes"
  [[ "$output" == *"cockpit sync"* ]]
}
