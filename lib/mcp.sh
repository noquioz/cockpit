# MCP déclarés une seule fois (profile/mcp/servers.json), rendus pour Codex et Claude Code.
# shellcheck shell=bash

MCP_BEGIN="# >>> cockpit mcp >>>"
MCP_END="# <<< cockpit mcp <<<"

# Lancement d'une entrée : URL distante, commande directe ou commande via with-secrets.
# $bash non vide (Windows) : un script bash (with-secrets, fichier .sh) est lancé par bash.exe,
# Claude Code et Codex ne savent pas lancer un script à shebang sous Windows.
_MCP_LAUNCH='(if .url then {type:"http", url:.url}
  elif .secrets_service then {type:"stdio", command:$ws, args:([.secrets_service, "--", .command] + (.args // []))}
  else {type:"stdio", command:.command, args:(.args // [])} end)
  | if $bash != "" and .type == "stdio" and (.command == $ws or (.command | endswith(".sh")))
    then {type:"stdio", command:$bash, args:([.command] + .args)} else . end'

MCP_COMMENT="# Généré par cockpit link depuis mcp/servers.json — ne pas modifier ici."

# Contenu de config.toml sans ce qui appartient à Cockpit : marqueurs, commentaire
# généré et tables des MCP rendus la fois précédente (où que Codex les ait déplacées).
# Les lignes vides en fin de fichier sont retirées.
_codex_strip_owned() {
  local conf="$1" owned="$2" current="$3"
  [ -f "$conf" ] || return 0
  awk -v b="$MCP_BEGIN" -v e="$MCP_END" -v c="$MCP_COMMENT" -v owned="$owned" -v current="$current" '
    BEGIN {
      while ((getline n < owned) > 0) own[n] = 1
      while ((getline n < current) > 0) cur[n] = 1
    }
    # Vrai pour la table du serveur elle-même, faux pour ses sous-tables.
    function is_main(h,   s) {
      s = h; sub(/^\[mcp_servers\./, "", s)
      if (substr(s, 1, 1) == "\"") { s = substr(s, 2); sub(/^[^"]*"/, "", s) } else { sub(/^[^].]*/, "", s) }
      return substr(s, 1, 1) == "]"
    }
    function tname(h,   s) {
      s = h; sub(/^\[mcp_servers\./, "", s)
      if (substr(s, 1, 1) == "\"") { s = substr(s, 2); sub(/".*/, "", s) } else { sub(/[].].*/, "", s) }
      return s
    }
    $0 == b || $0 == e || $0 == c { next }
    /^\[/ {
      skip = 0
      if ($0 ~ /^\[mcp_servers\./) {
        name = tname($0)
        # Sous-table de serveur encore déclaré : réglage ajouté à la main ou par Codex, gardé.
        if (name in own) skip = is_main($0) || !(name in cur)
      }
    }
    !skip { lines[++n] = $0 }
    END { while (n > 0 && lines[n] ~ /^[ \t]*$/) n--; for (i = 1; i <= n; i++) print lines[i] }' "$conf"
}

# Noms de MCP définis dans un contenu config.toml.
_codex_names() { sed -nE 's/^\[mcp_servers\.("([^"]+)"|([^].]+)).*/\2\3/p' "$1" | sort -u; }

# Écrit config.toml seulement s'il change, après en avoir sauvegardé une copie.
_write_codex_conf() {
  local conf="$1" new="$2"
  mkdir -p "$(dirname "$conf")"
  if [ -f "$conf" ]; then
    cmp -s "$conf" "$new" && return 0
    _backup_copy "$conf"
  fi
  cat "$new" > "$conf"
}

_render_claude() {
  local servers="$1" ws="$2" list="$COCKPIT_STATE_DIR/mcp-claude.list" hash name json
  if ! command -v claude >/dev/null 2>&1; then
    say_warn "claude introuvable : MCP non appliqués à Claude Code."
    return 0
  fi
  mkdir -p "$COCKPIT_STATE_DIR"
  hash="$( (cockpit_root; cat "$servers") | os_sha256 -)"
  [ "$(cat "$COCKPIT_STATE_DIR/mcp-claude.hash" 2>/dev/null)" = "$hash" ] && return 0
  # MCP retirés de servers.json depuis le dernier rendu.
  if [ -f "$list" ]; then
    while IFS= read -r name; do
      jq -e --arg n "$name" '.servers | map(.name) | index($n)' "$servers" >/dev/null \
        || claude mcp remove -s user "$name" >/dev/null 2>&1 || true
    done < "$list"
  fi
  jq -r '.servers[].name' "$servers" > "$list"
  while IFS= read -r name; do
    claude mcp remove -s user "$name" >/dev/null 2>&1 || true
    json="$(jq -c --arg n "$name" --arg ws "$ws" --arg bash "$(_mcp_bash)" ".servers[] | select(.name==\$n and .enabled != false) | $_MCP_LAUNCH" "$servers")"
    [ -z "$json" ] || claude mcp add-json -s user "$name" "$json" >/dev/null
  done < "$list"
  printf '%s\n' "$hash" > "$COCKPIT_STATE_DIR/mcp-claude.hash"
}

# _mcp_bash : bash.exe à mettre devant un script sous Windows, rien sous macOS.
_mcp_bash() { if [ "$(os_name)" = windows ]; then os_bash_path; fi; }

render_mcp() {
  local servers ws conf owned current base foreign skipped filtered new src
  src="$(profile_dir)/mcp/servers.json"
  [ -f "$src" ] || return 0
  # Entrées d'un autre système (champ os) écartées : elles ne sont ni rendues ni « courantes ».
  servers="$(mktemp)"
  jq --arg os "$(os_name)" '{servers: [(.servers // [])[] | select((.os // null) == null or ((.os | type) == "array" and (.os | index($os))))]}' \
    "$src" > "$servers"
  ws="$(cockpit_root)/skills/secrets/scripts/with-secrets"
  conf="$HOME/.codex/config.toml"
  owned="$COCKPIT_STATE_DIR/mcp-codex.list"
  mkdir -p "$COCKPIT_STATE_DIR"
  base="$(mktemp)"; filtered="$(mktemp)"; new="$(mktemp)"; current="$(mktemp)"
  jq -r '.servers[].name' "$servers" > "$current"
  _codex_strip_owned "$conf" "$owned" "$current" > "$base"
  # Les sous-tables gardées d'un serveur géré ne le rendent pas « défini ailleurs ».
  foreign="$(_codex_names "$base" | grep -vxF -f <(cat "$owned" 2>/dev/null || true) | jq -R . | jq -s -c . || true)"
  [ -n "$foreign" ] || foreign='[]'
  skipped="$(jq -r --argjson f "$foreign" '.servers[].name | select(. as $n | $f | index($n))' "$servers")"
  [ -z "$skipped" ] || say_warn "MCP ignorés (déjà définis hors de Cockpit dans config.toml) : $(echo "$skipped" | tr '\n' ' ')"
  jq --argjson f "$foreign" '{servers: [.servers[] | select(.name as $n | $f | index($n) | not)]}' "$servers" > "$filtered"
  {
    if [ -s "$base" ]; then cat "$base"; printf '\n'; fi
    printf '%s\n' "$MCP_BEGIN" "$MCP_COMMENT"
    jq -r --arg ws "$ws" --arg bash "$(_mcp_bash)" ".servers[] | ($_MCP_LAUNCH) as \$l |
      \"[mcp_servers.\(.name | tojson)]\",
      (if \$l.type == \"http\" then \"url = \(\$l.url | tojson)\"
       else \"command = \(\$l.command | tojson)\", \"args = \(\$l.args | tojson)\" end),
      \"enabled = \(.enabled != false)\"" "$filtered"
    printf '%s\n' "$MCP_END"
  } > "$new"
  _write_codex_conf "$conf" "$new"
  jq -r '.servers[].name' "$filtered" > "$owned"
  _render_claude "$filtered" "$ws"
  rm -f "$base" "$filtered" "$new" "$current" "$servers"
}

# mcp_remove_owned : retire ce que render_mcp a rendu. Dans config.toml, le bloc et les tables
# des MCP de mcp-codex.list (les tables étrangères restent), puis chez Claude Code chaque nom de
# mcp-claude.list. Les listes et l'empreinte sont ensuite effacées pour qu'un link ultérieur
# ne croie pas les MCP encore rendus. Sans claude, mcp-claude.list est gardée, avec un avertissement.
mcp_remove_owned() {
  local conf="$HOME/.codex/config.toml" owned="$COCKPIT_STATE_DIR/mcp-codex.list"
  local list="$COCKPIT_STATE_DIR/mcp-claude.list" new name
  if [ -f "$conf" ]; then
    new="$(mktemp)"
    # Aucun MCP « courant » (/dev/null) : toutes les tables possédées partent, sous-tables comprises.
    _codex_strip_owned "$conf" "$([ -f "$owned" ] && echo "$owned" || echo /dev/null)" /dev/null > "$new"
    cmp -s "$conf" "$new" || cat "$new" > "$conf"
    rm -f "$new"
  fi
  if [ -s "$list" ] && ! command -v claude >/dev/null 2>&1; then
    # Sans claude, rien n'est retiré chez Claude Code : la liste reste pour un prochain passage.
    say_warn "claude introuvable : les MCP de Cockpit restent dans Claude Code ($(grep -v '^$' "$list" | tr '\n' ' ' | sed 's/ $//')). Liste gardée dans $list, relance cockpit uninstall une fois claude disponible."
    rm -f "$owned" "$COCKPIT_STATE_DIR/mcp-claude.hash"
    return 0
  fi
  if [ -f "$list" ]; then
    while IFS= read -r name; do
      [ -n "$name" ] || continue
      claude mcp remove -s user "$name" >/dev/null 2>&1 || true
    done < "$list"
  fi
  rm -f "$owned" "$list" "$COCKPIT_STATE_DIR/mcp-claude.hash"
}
