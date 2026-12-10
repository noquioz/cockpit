#!/usr/bin/env bats
load helpers

SENTINEL="jeton-sentinelle-77"

setup() {
  setup_sandbox
  export COCKPIT_APPS_DIRS="$BATS_TEST_TMPDIR/apps1:$BATS_TEST_TMPDIR/apps2"
  mkdir -p "$BATS_TEST_TMPDIR/apps1" "$BATS_TEST_TMPDIR/apps2"
  mkdir -p "$COCKPIT_ROOT/catalog"
  cp "$REPO/catalog/index.json" "$COCKPIT_ROOT/catalog/index.json"
  # Jamais le vrai gh (réseau, fichiers d'état dans HOME).
  stub gh 'exit 1'
}

# Lance discover : stdout dans $BATS_TEST_TMPDIR/out, stderr dans $BATS_TEST_TMPDIR/err.
run_discover() {
  "$COCKPIT" discover > "$BATS_TEST_TMPDIR/out" 2> "$BATS_TEST_TMPDIR/err"
}

@test "discover liste les apps des dossiers donnés" {
  mkdir -p "$BATS_TEST_TMPDIR/apps1/Notion.app" "$BATS_TEST_TMPDIR/apps2/Proton Pass.app" "$BATS_TEST_TMPDIR/apps1/pas-une-app"
  run_discover
  run jq -c '.apps' "$BATS_TEST_TMPDIR/out"
  [ "$output" = '["Notion","Proton Pass"]' ]
}

@test "discover sans Homebrew : brew vide, pas d'erreur" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  ln -s "$(command -v jq)" "$BATS_TEST_TMPDIR/bin/jq"
  PATH="$BATS_TEST_TMPDIR/bin:/usr/bin:/bin" run_discover
  run jq -c '.brew' "$BATS_TEST_TMPDIR/out"
  [ "$output" = '{"formula":[],"cask":[]}' ]
}

@test "discover liste les formules et casks Homebrew" {
  stub brew 'if [ "$2" = "--cask" ]; then echo notion; else printf "gh\njq\n"; fi'
  run_discover
  run jq -c '.brew' "$BATS_TEST_TMPDIR/out"
  [ "$output" = '{"formula":["gh","jq"],"cask":["notion"]}' ]
}

@test "discover indique les CLI du catalogue présents ou non" {
  stub ntn 'exit 0'
  run_discover
  [ "$(jq '.cli.ntn' "$BATS_TEST_TMPDIR/out")" = "true" ]
  [ "$(jq '.cli.coolify' "$BATS_TEST_TMPDIR/out")" = "false" ]
}

@test "discover liste les skills et leur lien avec Cockpit" {
  add_catalog_skill notion
  mkdir -p "$HOME/.claude/skills/perso" "$HOME/.codex/skills/autre"
  ln -s "$COCKPIT_ROOT/catalog/notion" "$HOME/.claude/skills/notion"
  run_discover
  run jq -c '.skills | sort_by(.tool, .name)' "$BATS_TEST_TMPDIR/out"
  [ "$output" = '[{"name":"notion","tool":"claude","cockpit":true},{"name":"perso","tool":"claude","cockpit":false},{"name":"autre","tool":"codex","cockpit":false}]' ]
}

@test "discover liste les noms de MCP de Claude Code et Codex" {
  printf '{"mcpServers":{"figma":{}},"projects":{"/p":{"mcpServers":{"playwright":{}}},"/q":"x"}}' > "$HOME/.claude.json"
  printf '{"mcpServers":{"notion":{}}}' > "$HOME/.claude/settings.json"
  printf '[mcp_servers.codexsrv]\ncommand = "x"\n[mcp_servers."autre"]\n' > "$HOME/.codex/config.toml"
  run_discover
  run jq -c '.mcp' "$BATS_TEST_TMPDIR/out"
  [ "$output" = '{"claude":["figma","notion","playwright"],"codex":["autre","codexsrv"]}' ]
}

@test "discover ne sort jamais une valeur d'env, headers, args ou url de MCP" {
  cat > "$HOME/.claude.json" <<JSON
{"mcpServers":{"g":{"command":"x","args":["--k","$SENTINEL"],"env":{"T":"$SENTINEL"},"headers":{"Authorization":"$SENTINEL"},"url":"https://h/?t=$SENTINEL"}},
 "projects":{"/p":{"mcpServers":{"p":{"args":["$SENTINEL"],"env":{"T":"$SENTINEL"},"headers":{"A":"$SENTINEL"},"url":"https://h/?t=$SENTINEL"}}}}}
JSON
  cat > "$HOME/.claude/settings.json" <<JSON
{"mcpServers":{"s":{"args":["$SENTINEL"],"env":{"T":"$SENTINEL"},"headers":{"A":"$SENTINEL"},"url":"https://h/?t=$SENTINEL"}}}
JSON
  cat > "$HOME/.codex/config.toml" <<TOML
[mcp_servers.c]
command = "x"
args = ["$SENTINEL"]
url = "https://h/?t=$SENTINEL"
[mcp_servers.c.env]
T = "$SENTINEL"
[mcp_servers.c.http_headers]
A = "$SENTINEL"
TOML
  run_discover
  ! grep -q "$SENTINEL" "$BATS_TEST_TMPDIR/out" || false
  ! grep -q "$SENTINEL" "$BATS_TEST_TMPDIR/err" || false
  run jq -c '.mcp' "$BATS_TEST_TMPDIR/out"
  [ "$output" = '{"claude":["g","p","s"],"codex":["c"]}' ]
}

@test "discover : JSON invalide, section vide et avertissement sans le contenu" {
  printf '{"mcpServers": {"x": "%s" ' "$SENTINEL" > "$HOME/.claude.json"
  printf 'pas du json %s' "$SENTINEL" > "$HOME/.claude/settings.json"
  run_discover
  jq -e . "$BATS_TEST_TMPDIR/out" >/dev/null
  run jq -c '.mcp.claude' "$BATS_TEST_TMPDIR/out"
  [ "$output" = '[]' ]
  [ -s "$BATS_TEST_TMPDIR/err" ]
  ! grep -q "$SENTINEL" "$BATS_TEST_TMPDIR/err" || false
}

@test "discover : fichiers de config absents, sections vides sans avertissement" {
  run_discover
  run jq -c '.mcp' "$BATS_TEST_TMPDIR/out"
  [ "$output" = '{"claude":[],"codex":[]}' ]
  [ ! -s "$BATS_TEST_TMPDIR/err" ]
}

@test "discover : auth_check lancé seulement si le CLI est présent" {
  cat > "$COCKPIT_ROOT/catalog/index.json" <<'JSON'
[{"id":"a","type":"cli","signals":{"apps":[],"brew":[],"cli":["outila"],"mcp":[]},"auth_check":"outila auth status","secrets":[],"replaces_mcp":[],"why":"x"},
 {"id":"b","type":"cli","signals":{"apps":[],"brew":[],"cli":["outilb"],"mcp":[]},"auth_check":"outilb auth status","secrets":[],"replaces_mcp":[],"why":"x"}]
JSON
  stub outila 'echo "$*" >> "$STUB_LOG"; echo "sortie $SENTINEL"; echo err >&2; exit 3'
  run_discover
  run jq -c '.auth' "$BATS_TEST_TMPDIR/out"
  [ "$output" = '{"a":3}' ]
  [ "$(cat "$STUB_LOG")" = "auth status" ]
  ! grep -q "sortie" "$BATS_TEST_TMPDIR/out" "$BATS_TEST_TMPDIR/err" || false
}

@test "discover : auth_check sans shell ni stdin" {
  cat > "$COCKPIT_ROOT/catalog/index.json" <<JSON
[{"id":"a","type":"cli","signals":{"apps":[],"brew":[],"cli":["outila"],"mcp":[]},"auth_check":"outila ; touch $BATS_TEST_TMPDIR/pwned","secrets":[],"replaces_mcp":[],"why":"x"}]
JSON
  stub outila 'if read -t 1 l; then exit 9; fi; exit 0'
  run_discover
  [ ! -e "$BATS_TEST_TMPDIR/pwned" ]
  [ "$(jq '.auth.a' "$BATS_TEST_TMPDIR/out")" = "0" ]
}

@test "discover : auth_check bloqué, code 124 en moins de 7 s" {
  cat > "$COCKPIT_ROOT/catalog/index.json" <<'JSON'
[{"id":"a","type":"cli","signals":{"apps":[],"brew":[],"cli":["bloque"],"mcp":[]},"auth_check":"bloque auth","secrets":[],"replaces_mcp":[],"why":"x"}]
JSON
  stub bloque 'exec sleep 30'
  local t0=$SECONDS
  run_discover
  [ $((SECONDS - t0)) -lt 7 ]
  [ "$(jq '.auth.a' "$BATS_TEST_TMPDIR/out")" = "124" ]
}

@test "discover n'écrit nulle part et fonctionne sans profil" {
  mkdir -p "$HOME/.claude/skills/x"
  local before after
  before="$(cd "$BATS_TEST_TMPDIR" && find . -type f -o -type l -o -type d | sort | grep -v -e '^./out$' -e '^./err$' )"
  run_discover
  after="$(cd "$BATS_TEST_TMPDIR" && find . -type f -o -type l -o -type d | sort | grep -v -e '^./out$' -e '^./err$' )"
  [ "$before" = "$after" ] || { echo "$before"; echo "$after"; false; }
  [ ! -e "$COCKPIT_ROOT/profile" ]
}

@test "sortie JSON valide, avec toutes les sections" {
  run_discover
  run jq -e 'keys == ["apps","auth","brew","cli","instructions","mcp","skills","winget"] and (.brew|keys == ["cask","formula"]) and (.mcp|keys == ["claude","codex"])' "$BATS_TEST_TMPDIR/out"
  [ "$status" -eq 0 ]
}

@test "index.json : chaque skill référencé existe dans catalog/" {
  local id
  for id in $(jq -r '.[] | select(.type=="skill") | .id' "$REPO/catalog/index.json"); do
    [ -f "$REPO/catalog/$id/SKILL.md" ] || { echo "manquant : $id"; return 1; }
  done
  # Et chaque skill du catalogue est dans l'index.
  local d
  for d in "$REPO"/catalog/*/; do
    d="$(basename "$d")"
    jq -e --arg d "$d" 'map(select(.type=="skill" and .id==$d)) | length == 1' "$REPO/catalog/index.json" >/dev/null || { echo "absent de l'index : $d"; return 1; }
  done
}

@test "index.json : champs de la spec et types valides" {
  run jq -e 'type == "array" and length > 0 and all(.[];
    (.id|type=="string") and (.type|IN("skill","cli","mcp"))
    and (.signals|type=="object") and (.signals|keys == ["apps","brew","cli","mcp"]) and all(.signals[]; type=="array")
    and (has("auth_check")) and (.auth_check == null or (.auth_check|type=="string"))
    and (.secrets|type=="array") and (.replaces_mcp|type=="array")
    and (.why|type=="string" and length > 0)) and (map(.id)|unique|length == length)' "$REPO/catalog/index.json"
  [ "$status" -eq 0 ]
}

@test "index.json : entrées gh, figma et navigateur" {
  jq -e '.[]|select(.id=="gh")|.type=="cli" and .auth_check=="gh auth status"' "$REPO/catalog/index.json"
  jq -e '.[]|select(.id=="figma")|.type=="mcp"' "$REPO/catalog/index.json"
  jq -e '.[]|select(.id=="navigateur")|.type=="cli" and (.replaces_mcp|sort)==["chrome-devtools","playwright"]' "$REPO/catalog/index.json"
}

@test "index.json : aucune donnée personnelle" {
  mkdir -p "$BATS_TEST_TMPDIR/chk"
  cp "$REPO/catalog/index.json" "$BATS_TEST_TMPDIR/chk/"
  assert_no_personal_data "$BATS_TEST_TMPDIR/chk"
}

@test "index.json : secrets = variables nommées dans le SKILL.md et lues par les scripts du skill" {
  local id var
  while IFS=$'\t' read -r id var; do
    grep -qF "\`$var\`" "$REPO/catalog/$id/SKILL.md" || { echo "$id : $var absent du SKILL.md"; return 1; }
    rg -qF "${var%<COMPTE>}" "$REPO/catalog/$id" -g '!SKILL.md' || { echo "$id : $var lu par aucun script"; return 1; }
  done < <(jq -r '.[] | select(.type=="skill") | .id as $i | .secrets[] | [$i, .] | @tsv' "$REPO/catalog/index.json")
}

@test "discover : instructions existantes, lignes et secret probable sans jamais le contenu" {
  printf 'un\ndeux\ntrois\n' > "$HOME/.claude/CLAUDE.md"
  printf 'token = abcdefgh1234\n' > "$HOME/.codex/AGENTS.md"
  run_discover
  [ "$(jq -r '.instructions[] | select(.agent=="claude") | "\(.lignes) \(.secret_probable) \(.cockpit) \(.sauvegarde)"' "$BATS_TEST_TMPDIR/out")" = "3 false false false" ]
  [ "$(jq -r '.instructions[] | select(.agent=="codex") | "\(.lignes) \(.secret_probable)"' "$BATS_TEST_TMPDIR/out")" = "1 true" ]
  ! grep -rq "abcdefgh1234" "$BATS_TEST_TMPDIR/out" "$BATS_TEST_TMPDIR/err" || false
}

@test "discover : fichiers liés à Cockpit, Gemini et Cursor" {
  mkdir -p "$HOME/Library/Application Support/cockpit" "$HOME/.gemini" "$HOME/.cursor/rules"
  printf 'x\n' > "$HOME/Library/Application Support/cockpit/AGENTS.md"
  ln -s "$HOME/Library/Application Support/cockpit/AGENTS.md" "$HOME/.claude/CLAUDE.md"
  printf 'g\n' > "$HOME/.gemini/GEMINI.md"
  printf 'c\n' > "$HOME/.cursor/rules/a.mdc"
  run_discover
  [ "$(jq -r '.instructions[] | select(.agent=="claude") | "\(.cockpit) \(.secret_probable)"' "$BATS_TEST_TMPDIR/out")" = "true false" ]
  [ "$(jq -r '[.instructions[] | .agent] | sort | join(",")' "$BATS_TEST_TMPDIR/out")" = "claude,cursor,gemini" ]
}

@test "discover : sauvegardes de link et instantanés, copies identiques listées une fois" {
  local b="$HOME/.cockpit-backup"
  mkdir -p "$b/20260101-000000/claude" "$b/20260101-000000/codex" "$b/20260101-000000-link/fichiers$HOME/.claude" "$b/20260102-000000-link/fichiers$HOME/.claude" "$b/20260103-000000-link/fichiers$HOME/.codex"
  printf 'ancien\n' > "$b/20260101-000000/claude/CLAUDE.md"
  printf 'ancien\n' > "$b/20260101-000000-link/fichiers$HOME/.claude/CLAUDE.md"
  printf 'autre\n' > "$b/20260102-000000-link/fichiers$HOME/.claude/CLAUDE.md"
  ln -s /nulle/part "$b/20260103-000000-link/fichiers$HOME/.codex/AGENTS.md"
  ln -s "$b/20260101-000000" "$b/dernier"
  run_discover
  [ "$(jq '[.instructions[] | select(.sauvegarde)] | length' "$BATS_TEST_TMPDIR/out")" = "2" ]
  [ "$(jq -r '[.instructions[] | select(.sauvegarde) | .chemin] | sort | .[0]' "$BATS_TEST_TMPDIR/out")" = "$b/20260101-000000/claude/CLAUDE.md" ]
}

@test "discover : secret_probable pour un jeton sk-, ghp_ et une clé privée, sans jamais le texte" {
  printf 'cle sk-abcdefghijklmnop1234\n' > "$HOME/.claude/CLAUDE.md"
  printf 'ghp_abcdefghijklmnopqrst1234\n' > "$HOME/.codex/AGENTS.md"
  mkdir -p "$HOME/.gemini"
  printf -- '-----BEGIN %s PRIVATE KEY-----\nxyz\n' RSA > "$HOME/.gemini/GEMINI.md"
  run_discover
  [ "$(jq '[.instructions[] | select(.secret_probable)] | length' "$BATS_TEST_TMPDIR/out")" = "3" ]
  ! grep -rqE "sk-abcdefgh|ghp_abcdefgh|BEGIN RSA" "$BATS_TEST_TMPDIR/out" "$BATS_TEST_TMPDIR/err" || false
}

@test "discover : un CLAUDE.md d'origine en lien est listé, lu dans sa cible" {
  mkdir -p "$HOME/dotfiles"
  printf 'un\ndeux\ntoken = abcdefgh1234\n' > "$HOME/dotfiles/CLAUDE.md"
  printf 'a\n' > "$HOME/dotfiles/AGENTS.md"
  ln -s "$HOME/dotfiles/CLAUDE.md" "$HOME/.claude/CLAUDE.md"
  ln -s ../dotfiles/AGENTS.md "$HOME/.codex/AGENTS.md"
  add_profile
  "$COCKPIT" link >/dev/null 2>&1
  run_discover
  [ "$(jq -r '.instructions[] | select(.sauvegarde and .agent=="claude") | "\(.lignes) \(.secret_probable) \(.cible)"' "$BATS_TEST_TMPDIR/out")" = "3 true $HOME/dotfiles/CLAUDE.md" ]
  [ "$(jq -r '.instructions[] | select(.sauvegarde and .agent=="codex") | "\(.lignes) \(.cible)"' "$BATS_TEST_TMPDIR/out")" = "1 $HOME/.codex/../dotfiles/AGENTS.md" ]
  [ "$(jq '[.instructions[] | select(.sauvegarde)] | length' "$BATS_TEST_TMPDIR/out")" = "2" ]
  ! grep -rq "abcdefgh1234" "$BATS_TEST_TMPDIR/out" "$BATS_TEST_TMPDIR/err" || false
}

@test "discover : un lien sauvegardé vers Cockpit ou cassé n'est pas listé" {
  local b="$HOME/.cockpit-backup" st="$HOME/Library/Application Support/cockpit"
  mkdir -p "$b/20260101-000000-link/fichiers$HOME/.claude" "$b/20260102-000000/codex" "$st"
  printf 'x\n' > "$st/AGENTS.md"
  ln -s "$st/AGENTS.md" "$b/20260101-000000-link/fichiers$HOME/.claude/CLAUDE.md"
  ln -s /nulle/part "$b/20260102-000000/codex/AGENTS.md"
  run_discover
  [ "$(jq '[.instructions[] | select(.sauvegarde)] | length' "$BATS_TEST_TMPDIR/out")" = "0" ]
}

@test "discover : auth_check vide, fait d'espaces ou avec joker, sans planter ni développer" {
  cat > "$COCKPIT_ROOT/catalog/index.json" <<'JSON'
[{"id":"a","type":"cli","signals":{"apps":[],"brew":[],"cli":[],"mcp":[]},"auth_check":"","secrets":[],"replaces_mcp":[],"why":"x"},
 {"id":"b","type":"cli","signals":{"apps":[],"brew":[],"cli":[],"mcp":[]},"auth_check":"   ","secrets":[],"replaces_mcp":[],"why":"x"},
 {"id":"c","type":"cli","signals":{"apps":[],"brew":[],"cli":[],"mcp":[]},"auth_check":"pieg*","secrets":[],"replaces_mcp":[],"why":"x"},
 {"id":"d","type":"cli","signals":{"apps":[],"brew":[],"cli":["outild"],"mcp":[]},"auth_check":"outild auth","secrets":[],"replaces_mcp":[],"why":"x"}]
JSON
  stub piege 'echo "piege $*" >> "$STUB_LOG"'
  stub outild 'exit 0'
  mkdir -p "$BATS_TEST_TMPDIR/cwd"
  : > "$BATS_TEST_TMPDIR/cwd/piege"
  cd "$BATS_TEST_TMPDIR/cwd"
  run run_discover
  [ "$status" -eq 0 ]
  [ "$(jq -c '.auth' "$BATS_TEST_TMPDIR/out")" = '{"d":0}' ]
  ! grep -q piege "$STUB_LOG" || false
}

@test "windows : apps du menu Démarrer et paquets winget" {
  use_os windows
  local menu="$BATS_TEST_TMPDIR/menu"
  mkdir -p "$menu/Proton"
  : > "$menu/Proton/Proton Pass.lnk"
  : > "$menu/1Password.lnk"
  export COCKPIT_APPS_DIRS="$menu"
  stub winget 'while [ $# -gt 0 ]; do [ "$1" = -o ] && out="$2"; shift; done; out="${out#C:\\fake\\}"; printf "{\"Sources\":[{\"Packages\":[{\"PackageIdentifier\":\"jqlang.jq\"}]}]}" > "$out"'
  run "$COCKPIT" discover
  [ "$status" -eq 0 ]
  [ "$(printf '%s' "$output" | jq -c .apps)" = '["1Password","Proton Pass"]' ]
  [ "$(printf '%s' "$output" | jq -c .winget)" = '["jqlang.jq"]' ]
}

@test "macos : clé winget vide" {
  run "$COCKPIT" discover
  [ "$(printf '%s' "$output" | jq -c .winget)" = '[]' ]
}
