#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  add_profile
  CONF="$HOME/.codex/config.toml"
  printf 'model = "gpt-5"\n\n[mcp_servers.figma]\nurl = "https://mcp.figma.com/mcp"\n' > "$CONF"
  cp "$CONF" "$BATS_TEST_TMPDIR/original.toml"
  stub claude 'echo "claude $*" >> "$STUB_LOG"'
}

servers() { printf '%s\n' "$1" > "$COCKPIT_ROOT/profile/mcp/servers.json"; }

@test "bloc codex créé sans toucher au reste" {
  servers '{"servers":[{"name":"notion","enabled":true,"url":"https://mcp.notion.com/mcp"}]}'
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  head -c "$(wc -c < "$BATS_TEST_TMPDIR/original.toml")" "$CONF" | cmp - "$BATS_TEST_TMPDIR/original.toml"
  grep -q '^\[mcp_servers."notion"\]$' "$CONF"
  grep -q '^url = "https://mcp.notion.com/mcp"$' "$CONF"
  grep -q "claude mcp add-json -s user notion {\"type\":\"http\",\"url\":\"https://mcp.notion.com/mcp\"}" "$STUB_LOG"
}

@test "bloc codex remplacé à la relance" {
  servers '{"servers":[{"name":"notion","enabled":true,"url":"https://a"}]}'
  "$COCKPIT" link >/dev/null 2>&1
  printf '[apres]\nx = 1\n' >> "$CONF"
  servers '{"servers":[{"name":"github","enabled":true,"url":"https://b"}]}'
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ "$(grep -c '# >>> cockpit mcp >>>' "$CONF")" -eq 1 ]
  ! grep -q notion "$CONF" || false
  grep -q '^\[mcp_servers."github"\]$' "$CONF"
  grep -q '^\[apres\]$' "$CONF"
}

@test "entrée avec secrets passe par with-secrets" {
  servers '{"servers":[{"name":"n8n","enabled":true,"command":"npx","args":["-y","x"],"secrets_service":"n8n"}]}'
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  ws="$COCKPIT_ROOT/skills/secrets/scripts/with-secrets"
  grep -qF "command = \"$ws\"" "$CONF"
  grep -qF 'args = ["n8n","--","npx","-y","x"]' "$CONF"
  grep -qF "claude mcp add-json -s user n8n {\"type\":\"stdio\",\"command\":\"$ws\",\"args\":[\"n8n\",\"--\",\"npx\",\"-y\",\"x\"]}" "$STUB_LOG"
}

@test "entrée désactivée = enabled false côté codex et absente côté claude" {
  servers '{"servers":[{"name":"pw","enabled":false,"command":"npx","args":["@playwright/mcp"]}]}'
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  grep -q '^enabled = false$' "$CONF"
  grep -q "claude mcp remove -s user pw" "$STUB_LOG"
  ! grep -q "add-json -s user pw" "$STUB_LOG" || false
}

@test "servers.json vide = bloc vide" {
  servers '{"servers":[]}'
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  grep -q '# >>> cockpit mcp >>>' "$CONF"
  ! grep -q 'mcp_servers."' "$CONF" || false
}

@test "un nom déjà défini hors du bloc est ignoré" {
  servers '{"servers":[{"name":"figma","enabled":true,"url":"https://autre"}]}'
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" == *"figma"* ]]
  ! grep -q 'mcp_servers."figma"' "$CONF" || false
  ! grep -q "add-json -s user figma" "$STUB_LOG" || false
}

@test "un MCP retiré de servers.json est retiré de Claude" {
  servers '{"servers":[{"name":"notion","enabled":true,"url":"https://a"}]}'
  "$COCKPIT" link >/dev/null 2>&1
  servers '{"servers":[]}'
  : > "$STUB_LOG"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  grep -q "claude mcp remove -s user notion" "$STUB_LOG"
}

@test "sans servers.json rien ne change" {
  rm -f "$COCKPIT_ROOT/profile/mcp/servers.json"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  cmp "$CONF" "$BATS_TEST_TMPDIR/original.toml"
  [ ! -s "$STUB_LOG" ]
}

@test "servers.json est lu dans le profil, pas dans le moteur" {
  rm -f "$COCKPIT_ROOT/profile/mcp/servers.json"
  mkdir -p "$COCKPIT_ROOT/mcp"
  echo '{"servers":[{"name":"notion","url":"https://a"}]}' > "$COCKPIT_ROOT/mcp/servers.json"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  cmp "$CONF" "$BATS_TEST_TMPDIR/original.toml"
}

@test "le config.toml rendu reste du TOML valide" {
  python3 -c "import tomllib" 2>/dev/null || skip "python3 sans tomllib"
  servers '{"servers":[{"name":"n8n","enabled":false,"command":"npx","args":["-y","a \"b\""],"secrets_service":"n8n"},{"name":"notion","url":"https://x"}]}'
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  python3 -c "import tomllib,sys; d=tomllib.load(open(sys.argv[1],'rb')); assert d['mcp_servers']['n8n']['enabled'] is False; assert d['mcp_servers']['n8n']['args'][-1]=='a \"b\"'" "$CONF"
}

@test "un MCP de Cockpit déplacé par Codex reste à Cockpit" {
  python3 -c "import tomllib" 2>/dev/null || skip "python3 sans tomllib"
  servers '{"servers":[{"name":"notion","enabled":true,"url":"https://a"}]}'
  "$COCKPIT" link >/dev/null 2>&1
  # Simule la réécriture de Codex : marqueurs supprimés, table déplacée en tête.
  printf '[mcp_servers.notion]\nurl = "https://a"\nenabled = true\n\nmodel = "x"\n# <<< cockpit mcp <<<\n' > "$CONF"
  : > "$STUB_LOG"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" != *"ignorés"* ]]
  [ "$(grep -c 'mcp_servers.*notion' "$CONF")" -eq 1 ]
  ! grep -q "remove -s user notion" "$STUB_LOG" || false
  python3 -c "import tomllib,sys; tomllib.load(open(sys.argv[1],'rb'))" "$CONF"
}

@test "un marqueur ouvrant orphelin n'efface pas la suite du fichier" {
  printf '# >>> cockpit mcp >>>\n[mcp_servers.notion]\nurl = "https://a"\n\n[projects."/a"]\ntrust_level = "trusted"\n\n[features]\nx = true\n' > "$CONF"
  servers '{"servers":[]}'
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  grep -q '^\[projects."/a"\]$' "$CONF"
  grep -q '^\[features\]$' "$CONF"
}

@test "config.toml est sauvegardé avant d'être modifié" {
  servers '{"servers":[{"name":"notion","enabled":true,"url":"https://a"}]}'
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  cmp "$(ls "$HOME"/.cockpit-backup/*/codex/config.toml | head -1)" "$BATS_TEST_TMPDIR/original.toml"
}

@test "relancer link ne modifie plus config.toml" {
  servers '{"servers":[{"name":"notion","enabled":true,"url":"https://a"}]}'
  "$COCKPIT" link >/dev/null 2>&1
  cp "$CONF" "$BATS_TEST_TMPDIR/apres1.toml"
  "$COCKPIT" link >/dev/null 2>&1
  "$COCKPIT" link >/dev/null 2>&1
  cmp "$CONF" "$BATS_TEST_TMPDIR/apres1.toml"
}

@test "une sous-table ajoutée sous un MCP de Cockpit est conservée, puis retirée avec lui" {
  python3 -c "import tomllib" 2>/dev/null || skip "python3 sans tomllib"
  servers '{"servers":[{"name":"notion","url":"https://a"}]}'
  "$COCKPIT" link >/dev/null 2>&1
  printf '\n[mcp_servers.notion.tools.search]\napproval_mode = "approve"\n' >> "$CONF"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" != *"ignorés"* ]]
  python3 -c "import tomllib,sys; d=tomllib.load(open(sys.argv[1],'rb'))['mcp_servers']['notion']; assert d['url']=='https://a' and d['tools']['search']['approval_mode']=='approve', d" "$CONF"
  servers '{"servers":[]}'
  run "$COCKPIT" link
  ! grep -q "notion" "$CONF" || false
}

@test "champ os : entrée propre à macOS rendue sous macOS seulement" {
  servers '{"servers":[{"name":"mac","os":["macos"],"url":"https://m"},{"name":"tous","url":"https://t"}]}'
  run "$COCKPIT" link
  grep -q '^\[mcp_servers."mac"\]$' "$CONF"
}

@test "champ os : sous Windows, une entrée propre à macOS est retirée puis plus rendue" {
  use_os windows
  servers '{"servers":[{"name":"mac","url":"https://m"},{"name":"tous","url":"https://t"}]}'
  "$COCKPIT" link >/dev/null 2>&1
  grep -q '^\[mcp_servers."mac"\]$' "$CONF"
  servers '{"servers":[{"name":"mac","os":["macos"],"url":"https://m"},{"name":"tous","url":"https://t"}]}'
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  ! grep -q '^\[mcp_servers."mac"\]$' "$CONF" || false
  grep -q '^\[mcp_servers."tous"\]$' "$CONF"
  grep -q "claude mcp remove -s user mac" "$STUB_LOG"
}

@test "windows : with-secrets et scripts .sh lancés par bash.exe" {
  use_os windows
  export COCKPIT_GIT_BASH='C:\Program Files\Git\bin\bash.exe'
  servers '{"servers":[{"name":"n8n","command":"npx","args":["-y","x"],"secrets_service":"n8n"},{"name":"loc","command":"/c/outils/serveur.sh","args":["--a"]},{"name":"bin","command":"npx","args":["y"]}]}'
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  ws="$COCKPIT_ROOT/skills/secrets/scripts/with-secrets"
  grep -qF 'command = "C:\\Program Files\\Git\\bin\\bash.exe"' "$CONF"
  grep -qF "args = [\"$ws\",\"n8n\",\"--\",\"npx\",\"-y\",\"x\"]" "$CONF"
  grep -qF 'args = ["/c/outils/serveur.sh","--a"]' "$CONF"
  grep -qF 'command = "npx"' "$CONF"
}
