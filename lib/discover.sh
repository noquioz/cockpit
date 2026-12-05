# cockpit discover : inventaire en lecture seule de ce que la personne utilise déjà.
# Ne lit que des noms : jamais d'env, de headers, d'arguments ni d'URL de MCP.
# shellcheck shell=bash

# Lignes sur l'entrée standard → tableau JSON de chaînes (lignes vides ignorées).
_disc_array() { jq -R -s 'split("\n") | map(select(. != ""))'; }

# Noms des .app dans les dossiers de COCKPIT_APPS_DIRS, triés.
_disc_apps() {
  local dirs="${COCKPIT_APPS_DIRS:-/Applications:$HOME/Applications}" dir app
  local IFS=:
  for dir in $dirs; do
    [ -d "$dir" ] || continue
    for app in "$dir"/*.app; do
      [ -e "$app" ] || continue
      basename "$app" .app
    done
  done | sort -u
}

_disc_brew() {
  local formula="" cask=""
  if command -v brew >/dev/null 2>&1; then
    formula="$(brew list --formula -1 2>/dev/null || true)"
    cask="$(brew list --cask -1 2>/dev/null || true)"
  fi
  jq -n --argjson f "$(printf '%s\n' "$formula" | _disc_array)" \
        --argjson c "$(printf '%s\n' "$cask" | _disc_array)" '{formula:$f, cask:$c}'
}

# Premier mot de la commande de chaque auth_check et CLI cités dans les signaux, un par ligne.
_disc_cli_names() {
  jq -r '[.[] | (.signals.cli[]?), ((.auth_check // empty) | split(" ")[0])] | unique[]' "$1" 2>/dev/null || true
}

_disc_cli() {
  local index="$1" name
  {
    [ -f "$index" ] && while IFS= read -r name; do
      [ -n "$name" ] || continue
      if command -v "$name" >/dev/null 2>&1; then printf '%s\ttrue\n' "$name"; else printf '%s\tfalse\n' "$name"; fi
    done < <(_disc_cli_names "$index")
  } | jq -R -s 'split("\n") | map(select(. != "") | split("\t") | {key: .[0], value: (.[1] == "true")}) | from_entries'
}

# Noms de MCP d'un fichier JSON de Claude Code (clés seulement), un par ligne.
_disc_claude_names() {
  local f="$1" out
  [ -f "$f" ] || return 0
  if ! out="$(jq -r '[
      ((.mcpServers? // {}) | objects | keys[]),
      ((.projects? // {}) | objects | .[] | objects | (.mcpServers? // {}) | objects | keys[])
    ] | unique[]' "$f" 2>/dev/null)"; then
    say_warn "$(basename "$f") illisible : MCP ignorés."
    return 0
  fi
  printf '%s\n' "$out"
}

_disc_mcp() {
  local claude codex=""
  claude="$( { _disc_claude_names "$HOME/.claude.json"; _disc_claude_names "$HOME/.claude/settings.json"; } | sed '/^$/d' | sort -u)"
  [ -f "$HOME/.codex/config.toml" ] && codex="$(_codex_names "$HOME/.codex/config.toml" || true)"
  jq -n --argjson a "$(printf '%s\n' "$claude" | _disc_array)" \
        --argjson b "$(printf '%s\n' "$codex" | _disc_array)" '{claude:$a, codex:$b}'
}

_disc_skills() {
  local tool dir path name own
  for tool in claude codex; do
    dir="$HOME/.$tool/skills"
    [ -d "$dir" ] || continue
    for path in "$dir"/*; do
      [ -e "$path" ] || [ -L "$path" ] || continue
      name="$(basename "$path")"
      own=false
      if [ -L "$path" ] && _owned_target "$(readlink "$path")"; then own=true; fi
      printf '%s\t%s\t%s\n' "$name" "$tool" "$own"
    done
  done | jq -R -s 'split("\n") | map(select(. != "") | split("\t") | {name: .[0], tool: .[1], cockpit: (.[2] == "true")})'
}

# Code de sortie d'une commande (sans shell), 5 secondes au plus : 124 en cas de dépassement.
_disc_run_auth() {
  local rc=0
  perl -e 'alarm 5; exec @ARGV' "$@" </dev/null >/dev/null 2>&1 || rc=$?
  [ "$rc" -ne 142 ] || rc=124
  printf '%s' "$rc"
}

_disc_auth() {
  local index="$1" id cmd words rc noglob
  [ -f "$index" ] || { printf '{}'; return 0; }
  {
    while IFS=$'\t' read -r id cmd; do
      [ -n "$id" ] || continue
      # Découpage en mots sans développer les jokers (bash 3.2 n'a pas de « local - »).
      case "$-" in *f*) noglob=1 ;; *) noglob="" ;; esac
      set -f
      # shellcheck disable=SC2206
      words=($cmd)
      [ -n "$noglob" ] || set +f
      [ ${#words[@]} -gt 0 ] || continue
      command -v "${words[0]}" >/dev/null 2>&1 || continue
      rc="$(_disc_run_auth "${words[@]}")"
      printf '%s\t%s\n' "$id" "$rc"
    done < <(jq -r '.[] | select(.auth_check != null) | [.id, .auth_check] | @tsv' "$index" 2>/dev/null)
  } | jq -R -s 'split("\n") | map(select(. != "") | split("\t") | {key: .[0], value: (.[1] | tonumber)}) | from_entries'
}

cmd_discover() {
  local index; index="$(cockpit_root)/catalog/index.json"
  if [ ! -f "$index" ]; then
    say_warn "catalog/index.json absent : CLI et authentifications non vérifiés."
  elif ! jq -e 'type == "array"' "$index" >/dev/null 2>&1; then
    say_warn "catalog/index.json illisible : CLI et authentifications non vérifiés."
    index=/dev/null.absent
  fi
  jq -n \
    --argjson apps "$(_disc_apps | _disc_array)" \
    --argjson brew "$(_disc_brew)" \
    --argjson cli "$(_disc_cli "$index")" \
    --argjson mcp "$(_disc_mcp)" \
    --argjson skills "$(_disc_skills)" \
    --argjson auth "$(_disc_auth "$index")" \
    --argjson instr "$(instr_inventaire)" \
    '{apps:$apps, brew:$brew, cli:$cli, mcp:$mcp, skills:$skills, auth:$auth, instructions:$instr}'
}
