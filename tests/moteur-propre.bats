#!/usr/bin/env bats
load helpers

# Lit les fichiers publiés (tools/fichiers-publies.sh), pas tout git ls-files : dans un dépôt
# de travail, docs/superpowers/ peut encore être suivi, il n'est jamais publié.
@test "aucune donnée personnelle dans le moteur" {
  local file="${COCKPIT_NEUTRALITE:-$REPO/profile/neutralite.txt}" re f
  local -a files=()
  [ -f "$file" ] || skip "pas de $file, motifs personnels inconnus"
  load_libs
  re="$(neutral_regex "$file")" || skip "aucun motif actif dans $file"
  while IFS= read -r f; do
    [ -f "$REPO/$f" ] && files+=("$REPO/$f")
  done < <("$REPO/tools/fichiers-publies.sh")
  [ "${#files[@]}" -gt 10 ]
  run grep -liE -e "$re" -- "${files[@]}"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
}
