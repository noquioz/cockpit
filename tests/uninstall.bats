#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  add_skill alpha
  echo "/profile/" > "$COCKPIT_ROOT/.gitignore"
  mkdir -p "$COCKPIT_ROOT/lib"
  echo "# moteur factice" > "$COCKPIT_ROOT/lib/common.sh"
  add_profile
  printf '{"servers":[{"name":"notion","enabled":true,"url":"https://mcp.exemple.test/mcp"}]}\n' > "$COCKPIT_ROOT/profile/mcp/servers.json"
  init_git_root
  init_git_profile
  P="$COCKPIT_ROOT/profile"
  STATE="$HOME/Library/Application Support/cockpit"
  PLIST="$HOME/Library/LaunchAgents/ch.cockpit.pull.plist"
  B="$HOME/.cockpit-backup"
  stub claude 'echo "claude $*" >> "$STUB_LOG"'
  stub launchctl 'echo "launchctl $*" >> "$STUB_LOG"'
  printf '# mon CLAUDE.md\n' > "$HOME/.claude/CLAUDE.md"
  printf '# mon AGENTS.md\n' > "$HOME/.codex/AGENTS.md"
  printf 'model = "gpt-5"\n\n[mcp_servers.etranger]\nurl = "https://etranger.test/mcp"\n' > "$HOME/.codex/config.toml"
  cp "$HOME/.claude/CLAUDE.md" "$BATS_TEST_TMPDIR/claude.orig"
  cp "$HOME/.codex/AGENTS.md" "$BATS_TEST_TMPDIR/agents.orig"
  "$COCKPIT" link >/dev/null 2>&1
  mkdir -p "$(dirname "$PLIST")"
  printf '<plist>x</plist>\n' > "$PLIST"
  p0="$(git -C "$P" rev-parse HEAD)"
  s0="$(git -C "$P" status --porcelain)"
  : > "$STUB_LOG"
}

# liens_moteur : liens sous ~/.claude et ~/.codex qui pointent vers le moteur, le profil ou l'état.
liens_moteur() {
  local l
  for l in "$HOME"/.claude/skills/* "$HOME"/.codex/skills/* "$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md"; do
    [ -L "$l" ] || continue
    case "$(readlink "$l")" in "$COCKPIT_ROOT"*|"$STATE"*) echo "$l" ;; esac
  done
}

@test "uninstall --oui retire Cockpit et remet les fichiers d'origine" {
  [ -n "$(liens_moteur)" ]
  run "$COCKPIT" uninstall --oui
  [ "$status" -eq 0 ]
  [ -z "$(liens_moteur)" ]
  [ ! -e "$HOME/.claude/skills/alpha" ] && [ ! -L "$HOME/.claude/skills/alpha" ]
  cmp "$HOME/.claude/CLAUDE.md" "$BATS_TEST_TMPDIR/claude.orig"
  cmp "$HOME/.codex/AGENTS.md" "$BATS_TEST_TMPDIR/agents.orig"
  [ ! -L "$HOME/.claude/CLAUDE.md" ]
  # La sauvegarde d'origine reste en place.
  ls "$B"/*/claude/CLAUDE.md >/dev/null
  ! grep -q "cockpit mcp" "$HOME/.codex/config.toml" || false
  ! grep -q notion "$HOME/.codex/config.toml" || false
  grep -q '^\[mcp_servers.etranger\]$' "$HOME/.codex/config.toml"
  grep -q '^model = "gpt-5"$' "$HOME/.codex/config.toml"
  grep -q "claude mcp remove -s user notion" "$STUB_LOG"
  grep -q "launchctl bootout" "$STUB_LOG"
  [ ! -e "$PLIST" ]
  [ ! -e "$STATE/mcp-claude.list" ] && [ ! -e "$STATE/mcp-codex.list" ] && [ ! -e "$STATE/mcp-claude.hash" ]
  [ -d "$STATE" ]
  ls -d "$B"/*-uninstall* >/dev/null
  [ "$(git -C "$P" rev-parse HEAD)" = "$p0" ]
  [ "$(git -C "$P" status --porcelain)" = "$s0" ]
  [[ "$output" == *"cockpit restore"* ]]
  [[ "$output" == *"$COCKPIT_ROOT"* ]]
}

@test "uninstall sans lien CLAUDE.md d'origine : le lien est simplement supprimé" {
  rm -rf "$B"
  run "$COCKPIT" uninstall --oui
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.claude/CLAUDE.md" ] && [ ! -L "$HOME/.claude/CLAUDE.md" ]
}

@test "uninstall garde un CLAUDE.md qui n'est pas un lien Cockpit" {
  rm "$HOME/.claude/CLAUDE.md"
  printf '# a moi\n' > "$HOME/.claude/CLAUDE.md"
  run "$COCKPIT" uninstall --oui
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.claude/CLAUDE.md")" = "# a moi" ]
}

@test "uninstall deux fois de suite : le second passage ne casse rien" {
  run "$COCKPIT" uninstall --oui
  [ "$status" -eq 0 ]
  # Un second passage ne trouve plus de lien : rien à faire, pas d'erreur.
  run "$COCKPIT" uninstall --oui
  [ "$status" -eq 0 ]
  cmp "$HOME/.claude/CLAUDE.md" "$BATS_TEST_TMPDIR/claude.orig"
}

@test "uninstall réponse n : rien ne change" {
  before="$(find "$HOME" "$COCKPIT_ROOT/profile" -not -path '*/.git/*' -exec /usr/bin/stat -f '%N %HT %Y' {} \; | sort)"
  run bash -c 'echo n | "$0" uninstall' "$COCKPIT"
  [ "$status" -eq 0 ]
  [ "$(find "$HOME" "$COCKPIT_ROOT/profile" -not -path '*/.git/*' -exec /usr/bin/stat -f '%N %HT %Y' {} \; | sort)" = "$before" ]
  ! grep -q "claude mcp remove\|launchctl" "$STUB_LOG" || false
}

@test "uninstall sans terminal ni réponse : non par défaut" {
  run "$COCKPIT" uninstall < /dev/null
  [ "$status" -eq 0 ]
  [ -n "$(liens_moteur)" ]
  [ -e "$PLIST" ]
}

@test "uninstall réponse o : désinstalle" {
  run bash -c 'echo o | "$0" uninstall' "$COCKPIT"
  [ "$status" -eq 0 ]
  [ -z "$(liens_moteur)" ]
}

@test "COCKPIT_SKIP_LAUNCHD : pas de launchctl, plist retiré" {
  COCKPIT_SKIP_LAUNCHD=1 run "$COCKPIT" uninstall --oui
  [ "$status" -eq 0 ]
  ! grep -q launchctl "$STUB_LOG" || false
  [ ! -e "$PLIST" ]
}

@test "option inconnue : usage, code 2" {
  run "$COCKPIT" uninstall --bof
  [ "$status" -eq 2 ]
}

@test "cockpit restore --oui après uninstall remet l'installation" {
  run "$COCKPIT" uninstall --oui
  [ "$status" -eq 0 ]
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ -n "$(liens_moteur)" ]
  [ -L "$HOME/.claude/skills/alpha" ]
  [ "$(readlink "$HOME/.claude/CLAUDE.md")" = "$STATE/AGENTS.md" ]
  [ -f "$PLIST" ]
  grep -q "cockpit mcp" "$HOME/.codex/config.toml"
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done; link_due' "$REPO"
  [ "$status" -ne 0 ]
}

@test "uninstall remet un CLAUDE.md d'origine qui était un lien" {
  run "$COCKPIT" uninstall --oui
  mkdir -p "$HOME/dotfiles"
  printf '# géré ailleurs\n' > "$HOME/dotfiles/CLAUDE.md"
  rm "$HOME/.claude/CLAUDE.md"
  ln -s ../dotfiles/CLAUDE.md "$HOME/.claude/CLAUDE.md"
  sleep 1
  "$COCKPIT" link >/dev/null 2>&1
  [ "$(readlink "$HOME/.claude/CLAUDE.md")" = "$STATE/AGENTS.md" ]
  run "$COCKPIT" uninstall --oui
  [ "$status" -eq 0 ]
  [ -L "$HOME/.claude/CLAUDE.md" ]
  [ "$(readlink "$HOME/.claude/CLAUDE.md")" = "../dotfiles/CLAUDE.md" ]
  [ "$(cat "$HOME/.claude/CLAUDE.md")" = "# géré ailleurs" ]
  # L'AGENTS.md d'origine, vrai fichier, est toujours remis depuis la sauvegarde la plus récente.
  cmp "$HOME/.codex/AGENTS.md" "$BATS_TEST_TMPDIR/agents.orig"
}

@test "uninstall prend la sauvegarde la plus récente, fichier ou lien" {
  rm -rf "$B"
  mkdir -p "$B/20260101-000000/claude" "$B/20260102-000000/claude" "$HOME/dotfiles"
  printf 'récent\n' > "$HOME/dotfiles/CLAUDE.md"
  printf 'ancien\n' > "$B/20260101-000000/claude/CLAUDE.md"
  ln -s "$HOME/dotfiles/CLAUDE.md" "$B/20260102-000000/claude/CLAUDE.md"
  run "$COCKPIT" uninstall --oui
  [ "$status" -eq 0 ]
  [ "$(readlink "$HOME/.claude/CLAUDE.md")" = "$HOME/dotfiles/CLAUDE.md" ]
  rm "$HOME/.claude/CLAUDE.md" "$B/20260102-000000/claude/CLAUDE.md"
  printf 'plus récent\n' > "$B/20260102-000000/claude/CLAUDE.md"
  "$COCKPIT" link >/dev/null 2>&1
  run "$COCKPIT" uninstall --oui
  [ "$status" -eq 0 ]
  [ ! -L "$HOME/.claude/CLAUDE.md" ]
  [ "$(cat "$HOME/.claude/CLAUDE.md")" = "plus récent" ]
}

@test "uninstall sans claude : la liste des MCP est gardée, avec un avertissement" {
  [ -s "$STATE/mcp-claude.list" ]
  rm "$STUBS/claude"
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  ln -s "$(command -v jq)" "$BATS_TEST_TMPDIR/bin/jq"
  ln -s "$(command -v git)" "$BATS_TEST_TMPDIR/bin/git"
  PATH="$STUBS:$BATS_TEST_TMPDIR/bin:/usr/bin:/bin:/usr/sbin:/sbin" run "$COCKPIT" uninstall --oui
  [ "$status" -eq 0 ]
  grep -qx notion "$STATE/mcp-claude.list"
  [[ "$output" == *"claude introuvable"*"notion"* ]]
  ! grep -q "cockpit mcp" "$HOME/.codex/config.toml" || false
  # claude revenu, un second passage retire les MCP restants.
  stub claude 'echo "claude $*" >> "$STUB_LOG"'
  run "$COCKPIT" uninstall --oui
  [ "$status" -eq 0 ]
  grep -q "claude mcp remove -s user notion" "$STUB_LOG"
  [ ! -e "$STATE/mcp-claude.list" ]
}
