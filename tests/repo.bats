#!/usr/bin/env bats
load helpers

@test "le dépôt ne contient aucun secret" {
  load_libs
  run scan_secrets "$REPO"
  [ "$status" -eq 0 ]
}

# Bash 3.2 (/bin/bash, seul bash fourni par macOS) lit « $nom— » comme un nom de variable.
@test "aucune variable n'est collée à un caractère non ASCII" {
  files=()
  for f in "$REPO"/bin/cockpit "$REPO"/lib/*.sh "$REPO"/lib/providers/*.sh "$REPO"/skills/*/scripts/* "$REPO"/skills/*/test.sh \
    "$REPO"/catalog/*/scripts/* "$REPO"/catalog/*/test.sh "$REPO"/templates/service/test.sh; do
    [ -f "$f" ] && files+=("$f")
  done
  [ "${#files[@]}" -gt 10 ]
  run perl -ne 'print "$ARGV:$.: $1\n" if /(\$[A-Za-z_][A-Za-z0-9_]*[\x80-\xFF]+)/; close ARGV if eof' "${files[@]}"
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "instructions/base.md et AGENTS.md du moteur sont neutres" {
  [ -s "$REPO/instructions/base.md" ]
  run grep -inE 'proton|suisse' "$REPO/instructions/base.md" "$REPO/AGENTS.md"
  [ -z "$output" ] || { echo "$output"; return 1; }
  assert_no_personal_data "$REPO/instructions/base.md"
  assert_no_personal_data "$REPO/AGENTS.md"
}

# bats ignore « ! cmd » sous set -e : au milieu d'un test, l'assertion ne vérifie rien.
@test "aucune assertion « ! cmd » muette au milieu d'un test" {
  run awk '
    function flush() { if (pending != "" && $0 !~ /^[[:space:]]*}[[:space:]]*$/) print pending; pending = "" }
    FNR == 1 { pending = "" }
    /^[[:space:]]*(#.*)?$/ { next }
    { flush() }
    /^[[:space:]]*! / && $0 !~ /\|\| false[[:space:]]*$/ { pending = FILENAME ":" FNR ": " $0 }
  ' "$REPO"/tests/*.bats "$REPO"/tests/*.bash
  [ -z "$output" ] || { echo "$output"; return 1; }
}

@test "le .gitignore du moteur écarte docs/superpowers" {
  grep -qx '/docs/superpowers/' "$REPO/.gitignore"
}

# Messages du moteur sans tiret long. MCP_COMMENT reste tel quel : _codex_strip_owned
# reconnaît ce texte dans les config.toml déjà écrits.
@test "aucun tiret long dans lib/ et bin/" {
  run rg -n '—|–' "$REPO/bin" "$REPO/lib"
  output="$(printf '%s\n' "$output" | grep -v '^[^:]*/lib/mcp.sh:[0-9]*:MCP_COMMENT=' || true)"
  [ -z "$output" ] || { echo "$output"; return 1; }
}
