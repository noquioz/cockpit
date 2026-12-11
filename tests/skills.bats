#!/usr/bin/env bats
load helpers

# Valeur d'un champ du frontmatter YAML d'un SKILL.md.
field() { awk -v k="$2" 'NR==1&&$0=="---"{f=1;next} f&&$0=="---"{exit} f&&index($0,k": ")==1{sub(k": ","");print}' "$1"; }

@test "les skills secrets et cockpit existent" {
  [ -f "$REPO/skills/secrets/SKILL.md" ]
  [ -f "$REPO/skills/cockpit/SKILL.md" ]
}

@test "les skills de service sont dans le catalogue" {
  for s in notion supabase n8n google coolify infomaniak bexio code-review git super visuel; do
    [ -f "$REPO/catalog/$s/SKILL.md" ] || { echo "absent du catalogue : $s"; return 1; }
    [ ! -e "$REPO/skills/$s" ] || { echo "encore dans skills/ : $s"; return 1; }
  done
}

@test "chaque skill a un SKILL.md avec name et description" {
  for f in "$REPO"/skills/*/SKILL.md "$REPO"/catalog/*/SKILL.md "$REPO"/templates/service/SKILL.md; do
    [ -n "$(field "$f" name)" ] || { echo "name manquant : $f"; return 1; }
    [ -n "$(field "$f" description)" ] || { echo "description manquante : $f"; return 1; }
  done
}

@test "name correspond au nom du dossier" {
  for f in "$REPO"/skills/*/SKILL.md "$REPO"/catalog/*/SKILL.md; do
    [ "$(field "$f" name)" = "$(basename "$(dirname "$f")")" ] || { echo "nom incohérent : $f"; return 1; }
  done
}

@test "aucun secrets.env dans skills/ ni catalog/ (ils vivent dans le profil)" {
  for f in "$REPO"/skills/*/secrets.env "$REPO"/catalog/*/secrets.env; do
    [ ! -e "$f" ] || { echo "à retirer : $f"; return 1; }
  done
}

@test "chaque secrets.env ne contient que des commentaires ou des références cockpit://" {
  for f in "$REPO"/skills/*/secrets.env "$REPO"/catalog/*/secrets.env "$REPO"/templates/service/secrets.env; do
    [ -e "$f" ] || continue
    bad=$(grep -vE '^\s*(#.*)?$|^[A-Z][A-Z0-9_]*=cockpit://[a-z0-9-]+/[A-Za-z0-9_]+$' "$f" || true)
    [ -z "$bad" ] || { echo "$f : $bad"; return 1; }
  done
}

@test "le modèle de service est complet" {
  t="$REPO/templates/service"
  [ -f "$t/SKILL.md" ] && [ ! -e "$t/secrets.env" ] && [ -x "$t/test.sh" ] && [ -d "$t/scripts" ]
}

@test "modèle de service : <SERVICE_MAJ> pour les variables, <service> pour éléments et dossiers" {
  t="$REPO/templates/service/SKILL.md"
  ! grep -qE '(^|[^<A-Z_])SERVICE([^_A-Z]|$)' "$t" || false
  grep -q '<SERVICE_MAJ>' "$t"
  grep -q '<service>' "$t"
  # Exemple de références, une fois les marqueurs remplacés : conforme à la regex des références.
  refs="$(sed -n '/^```$/,/^```$/p' "$t" | grep -E '=cockpit://' | grep -v '^#' \
    | sed -e 's/<SERVICE_MAJ>/DEMO_SERVICE/g' -e 's/<service>/demo-service/g')"
  [ -n "$refs" ]
  while IFS= read -r line; do
    [[ "$line" =~ ^[A-Z][A-Z0-9_]*=cockpit://[a-z0-9-]+/[A-Za-z0-9_]+$ ]] || { echo "référence non conforme : $line"; return 1; }
  done <<< "$refs"
}

@test "le moteur ne contient plus les fiches ni les skills personnels" {
  [ ! -e "$REPO/knowledge" ] && [ ! -e "$REPO/mcp" ] && [ ! -e "$REPO/skills/texte" ] && [ ! -e "$REPO/skills/bambu" ]
}

@test "code-review : aucun nom propre à l'utilisateur" {
  assert_no_personal_data "$REPO/catalog/code-review"
}

@test "git : aucun nom propre à l'utilisateur" {
  assert_no_personal_data "$REPO/catalog/git"
}

@test "super : aucun nom propre à l'utilisateur" {
  assert_no_personal_data "$REPO/catalog/super"
}

@test "skills cockpit, secrets et modèle de service : aucune donnée personnelle" {
  assert_no_personal_data "$REPO/skills"
  assert_no_personal_data "$REPO/templates"
  assert_no_personal_data "$REPO/README.md"
}

@test "onboard.md reprend les instructions existantes" {
  for m in instructions_reprises "cockpit backup --motif onboard" "machines/" "Reprendre les instructions existantes"; do
    grep -qF -- "$m" "$REPO/skills/cockpit/onboard.md" || { echo "absent : $m"; return 1; }
  done
}

@test "SKILL.md documente backup, restore, restaurer.sh, machines et neutralite.txt" {
  for m in "cockpit backup" "cockpit restore" "restaurer.sh" "machines/" "neutralite.txt"; do
    grep -qF -- "$m" "$REPO/skills/cockpit/SKILL.md" || { echo "absent : $m"; return 1; }
  done
}

@test "onboard.md interdit de citer les lignes d'un fichier à secret_probable" {
  grep -q 'secret_probable.*ne jamais citer' "$REPO/skills/cockpit/onboard.md"
  grep -q "numéro de ligne" "$REPO/skills/cockpit/onboard.md"
}
