#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  add_skill alpha
  add_skill beta
  add_profile
  stub claude 'echo "claude $*" >> "$STUB_LOG"'
  GENERATED="$HOME/Library/Application Support/cockpit/AGENTS.md"
}

# anciennes_sauvegardes : sauvegardes par déplacement (dossiers sans manifest.json). Les
# instantanés automatiques de link en ont un.
anciennes_sauvegardes() {
  local d
  for d in "$HOME"/.cockpit-backup/*; do
    [ -d "$d" ] && [ ! -L "$d" ] && [ ! -f "$d/manifest.json" ] && printf '%s\n' "$d"
  done
  return 0
}

@test "crée les liens claude et codex pour chaque skill" {
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  for s in alpha beta; do
    [ "$(readlink "$HOME/.claude/skills/$s")" = "$COCKPIT_ROOT/skills/$s" ]
    [ "$(readlink "$HOME/.codex/skills/$s")" = "$COCKPIT_ROOT/skills/$s" ]
  done
}

@test "relancer link ne change rien" {
  "$COCKPIT" link
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ "$(readlink "$HOME/.claude/skills/alpha")" = "$COCKPIT_ROOT/skills/alpha" ]
  [ -z "$(anciennes_sauvegardes)" ]
  # Seul le premier link a pris un instantané.
  [ "$(ls -d "$HOME"/.cockpit-backup/[0-9]*/manifest.json | wc -l | tr -d ' ')" -eq 1 ]
}

@test "link sauvegarde un dossier existant" {
  mkdir -p "$HOME/.claude/skills/alpha"
  echo original > "$HOME/.claude/skills/alpha/SKILL.md"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ -L "$HOME/.claude/skills/alpha" ]
  backup=$(ls -d "$HOME"/.cockpit-backup/*/claude/skills/alpha)
  [ "$(cat "$backup/SKILL.md")" = original ]
}

@test "link supprime les liens orphelins vers Cockpit" {
  "$COCKPIT" link
  rm -rf "$COCKPIT_ROOT/skills/beta"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.claude/skills/beta" ] && [ ! -L "$HOME/.claude/skills/beta" ]
  [ ! -L "$HOME/.codex/skills/beta" ]
}

@test "link ne touche pas aux liens étrangers" {
  mkdir -p "$BATS_TEST_TMPDIR/ailleurs/gstack"
  ln -s "$BATS_TEST_TMPDIR/ailleurs/gstack" "$HOME/.claude/skills/gstack"
  ln -s "$BATS_TEST_TMPDIR/nexiste-pas" "$HOME/.codex/skills/casse"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ "$(readlink "$HOME/.claude/skills/gstack")" = "$BATS_TEST_TMPDIR/ailleurs/gstack" ]
  [ -L "$HOME/.codex/skills/casse" ]
}

@test "CLAUDE.md et AGENTS.md pointent vers le fichier généré" {
  echo "ancien claude" > "$HOME/.claude/CLAUDE.md"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ -f "$GENERATED" ]
  [ "$(readlink "$HOME/.claude/CLAUDE.md")" = "$GENERATED" ]
  [ "$(readlink "$HOME/.codex/AGENTS.md")" = "$GENERATED" ]
  [ "$(cat "$HOME"/.cockpit-backup/*/claude/CLAUDE.md)" = "ancien claude" ]
}

@test "un ancien lien vers AGENTS.md du moteur est remplacé sans sauvegarde" {
  echo "# moteur" > "$COCKPIT_ROOT/AGENTS.md"
  ln -s "$COCKPIT_ROOT/AGENTS.md" "$HOME/.claude/CLAUDE.md"
  ln -s "$COCKPIT_ROOT/AGENTS.md" "$HOME/.codex/AGENTS.md"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ "$(readlink "$HOME/.claude/CLAUDE.md")" = "$GENERATED" ]
  [ "$(readlink "$HOME/.codex/AGENTS.md")" = "$GENERATED" ]
  [ -z "$(anciennes_sauvegardes)" ]
}

@test "instructions générées = base + profil" {
  printf '# Base\n\n- règle commune\n' > "$COCKPIT_ROOT/instructions/base.md"
  printf '# Perso\n\n- règle perso\n' > "$COCKPIT_ROOT/profile/instructions.md"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  printf '# Base\n\n- règle commune\n\n# Perso\n\n- règle perso\n' > "$BATS_TEST_TMPDIR/attendu.md"
  cmp "$GENERATED" "$BATS_TEST_TMPDIR/attendu.md"
}

@test "instructions réécrites seulement si le contenu change" {
  "$COCKPIT" link >/dev/null 2>&1
  touch -t 200001010000 "$GENERATED"
  before="$(stat -f %m "$GENERATED")"
  "$COCKPIT" link >/dev/null 2>&1
  [ "$(stat -f %m "$GENERATED")" = "$before" ]
  echo "- nouvelle règle" >> "$COCKPIT_ROOT/profile/instructions.md"
  "$COCKPIT" link >/dev/null 2>&1
  [ "$(tail -n 1 "$GENERATED")" = "- nouvelle règle" ]
}

@test "link sans profil : code 3" {
  rm -rf "$COCKPIT_ROOT/profile"
  echo "mes instructions" > "$HOME/.claude/CLAUDE.md"
  run "$COCKPIT" link
  [ "$status" -eq 3 ]
  [[ "$output" == *"cockpit setup"* ]]
  [ ! -L "$HOME/.claude/CLAUDE.md" ]
  [ ! -L "$HOME/.claude/skills/alpha" ]
}

@test "link avec un cockpit.json invalide : code 3, message clair" {
  echo '{"skills":' > "$COCKPIT_ROOT/profile/cockpit.json"
  run "$COCKPIT" link
  [ "$status" -eq 3 ]
  [[ "$output" == *"cockpit.json"* ]]
  [[ "$output" != *"jq:"* ]]
  [ ! -L "$HOME/.claude/skills/alpha" ]
}

@test "cockpit sans argument affiche l'aide" {
  run "$COCKPIT"
  [ "$status" -eq 2 ]
  [[ "$output" == *"Usage"* ]]
  [[ "$output" == *"link"* ]]
}

@test "cockpit help, --help et -h affichent l'aide avec le code 0" {
  for a in help --help -h; do
    run "$COCKPIT" "$a"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage"* ]]
    [[ "$output" == *"help"* ]]
  done
}

@test "cockpit help : descriptions et suites de lignes alignées sur une seule colonne" {
  local cols suites
  run "$COCKPIT" help
  cols="$(printf '%s\n' "$output" | awk '/^  [a-z]+ / { match($0, /^  [a-z]+ +/); print RLENGTH }' | sort -u)"
  suites="$(printf '%s\n' "$output" | awk '/^   +[^ ]/ { match($0, /^ +/); print RLENGTH }' | sort -u)"
  [ "$(printf '%s\n' "$cols" | wc -l | tr -d ' ')" = 1 ] || { echo "colonnes : $cols"; return 1; }
  [ "$suites" = "$cols" ] || { echo "suites : $suites, colonne : $cols"; return 1; }
}

@test "commande inconnue : aide et code 2" {
  run "$COCKPIT" nexiste-pas
  [ "$status" -eq 2 ]
  [[ "$output" == *"Usage"* ]]
}

@test "link sans dépôt Cockpit ne touche à rien" {
  echo "mes instructions" > "$HOME/.claude/CLAUDE.md"
  COCKPIT_ROOT="$BATS_TEST_TMPDIR/absent" run "$COCKPIT" link
  [ "$status" -eq 1 ]
  [ ! -L "$HOME/.claude/CLAUDE.md" ]
  [ "$(cat "$HOME/.claude/CLAUDE.md")" = "mes instructions" ]
}

# --- Instructions par appareil ---

@test "machines/<appareil>.md est ajouté après les instructions du profil, séparé par une ligne vide" {
  printf '# Profil\n' > "$COCKPIT_ROOT/profile/instructions.md"
  mkdir -p "$COCKPIT_ROOT/profile/machines"
  printf '# Local\n' > "$COCKPIT_ROOT/profile/machines/testmac.md"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ "$(cat "$GENERATED")" = "$(printf '# Base\n\n# Profil\n\n# Local')" ]
}

@test "machines/<appareil>.md sans instructions.md : base, ligne vide, # Local" {
  rm -f "$COCKPIT_ROOT/profile/instructions.md"
  mkdir -p "$COCKPIT_ROOT/profile/machines"
  printf '# Local\n' > "$COCKPIT_ROOT/profile/machines/testmac.md"
  "$COCKPIT" link
  [ "$(cat "$GENERATED")" = "$(printf '# Base\n\n# Local')" ]
}

@test "le fichier d'un autre appareil n'est pas inclus" {
  mkdir -p "$COCKPIT_ROOT/profile/machines"
  printf '# Autre\n' > "$COCKPIT_ROOT/profile/machines/autre.md"
  "$COCKPIT" link
  ! grep -q '# Autre' "$GENERATED" || false
}

@test "link crée machines/<appareil>.connu une seule fois, sans toucher cockpit.json" {
  cp -p "$COCKPIT_ROOT/profile/cockpit.json" "$BATS_TEST_TMPDIR/json.avant"
  "$COCKPIT" link
  [ -f "$COCKPIT_ROOT/profile/machines/testmac.connu" ]
  [ ! -s "$COCKPIT_ROOT/profile/machines/testmac.connu" ]
  cmp "$COCKPIT_ROOT/profile/cockpit.json" "$BATS_TEST_TMPDIR/json.avant"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
}

@test "profil git avec distant : link commit et pousse le seul marqueur, arbre propre" {
  init_git_profile
  P="$COCKPIT_ROOT/profile"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ -z "$(git -C "$P" status --porcelain)" ]
  [ "$(git -C "$P" log -1 --format=%s)" = "chore(profil): appareil testmac" ]
  [ "$(git -C "$PORIGIN" log -1 --format=%s)" = "chore(profil): appareil testmac" ]
  git -C "$PORIGIN" cat-file -e main:machines/testmac.connu
  n="$(git -C "$P" rev-list --count HEAD)"
  "$COCKPIT" link
  [ "$(git -C "$P" rev-list --count HEAD)" = "$n" ]
}

@test "link puis pull : le pull réussit" {
  echo "/profile/" > "$COCKPIT_ROOT/.gitignore"
  init_git_root
  init_git_profile
  "$COCKPIT" link >/dev/null 2>&1
  run "$COCKPIT" pull
  [ "$status" -eq 0 ]
  grep -q " profil OK " "$HOME/Library/Logs/cockpit/pull.log"
}

@test "distant injoignable : link réussit avec l'avertissement, le commit local existe" {
  init_git_profile
  P="$COCKPIT_ROOT/profile"
  git -C "$P" remote set-url origin "$BATS_TEST_TMPDIR/inexistant.git"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" == *"Appareil enregistré localement, publie avec"* ]]
  [ "$(git -C "$P" log -1 --format=%s)" = "chore(profil): appareil testmac" ]
}

@test "autre modification du profil : jamais commitée, seul le marqueur l'est" {
  init_git_profile
  P="$COCKPIT_ROOT/profile"
  echo "# perso" > "$P/instructions.md"
  git -C "$P" add instructions.md
  echo "autre" > "$P/notes.txt"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ "$(git -C "$P" show --name-only --format= HEAD)" = "machines/testmac.connu" ]
  [ -n "$(git -C "$P" status --porcelain | grep instructions.md)" ]
  [ -n "$(git -C "$P" status --porcelain | grep notes.txt)" ]
}

@test "nom de machine illisible : link réussit, base et instructions.md rendus" {
  printf '# Profil\n' > "$COCKPIT_ROOT/profile/instructions.md"
  unset COCKPIT_MACHINE
  stub scutil 'exit 1'
  PATH="$STUBS:/usr/bin:/bin" run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ "$(cat "$GENERATED")" = "$(printf '# Base\n\n# Profil')" ]
  [ ! -d "$COCKPIT_ROOT/profile/machines" ]
}

@test "git avec une identité configurée : marqueur commité, arbre propre" {
  export GIT_CONFIG_GLOBAL="$BATS_TEST_TMPDIR/gitconfig"
  git config --file "$GIT_CONFIG_GLOBAL" user.email moi@test.invalid
  git config --file "$GIT_CONFIG_GLOBAL" user.name "Moi Test"
  init_git_profile
  P="$COCKPIT_ROOT/profile"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ -z "$(git -C "$P" status --porcelain)" ]
  [ "$(git -C "$P" log -1 --format=%an)" = "Moi Test" ]
}

@test "commit impossible : link réussit, le marqueur est retiré et le profil reste propre" {
  init_git_profile
  P="$COCKPIT_ROOT/profile"
  mkdir -p "$P/.git/hooks"
  printf '#!/bin/sh\nexit 1\n' > "$P/.git/hooks/pre-commit"
  chmod +x "$P/.git/hooks/pre-commit"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" == *"Appareil non enregistré"* ]]
  [ -z "$(git -C "$P" status --porcelain)" ]
}

@test "link avertit que les instructions remplacées sont sauvegardées et reprises par onboard" {
  printf 'a\nb\nc\n' > "$HOME/.claude/CLAUDE.md"
  printf 'token = abcdefgh1234\n' > "$HOME/.codex/AGENTS.md"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" == *"CLAUDE.md est sauvegardé"*"/cockpit onboard"* ]]
  [[ "$output" == *"AGENTS.md est sauvegardé"*"/cockpit onboard"* ]]
  [[ "$output" != *abcdefgh1234* ]]
  [ "$(cat "$HOME"/.cockpit-backup/*/claude/CLAUDE.md | wc -l | tr -d ' ')" = "3" ]
}

@test "link sur des instructions déjà liées à Cockpit n'avertit pas de reprise" {
  "$COCKPIT" link
  run "$COCKPIT" link
  [[ "$output" != *"/cockpit onboard"* ]]
}

@test "link avertit, avec sa cible, quand le fichier remplacé est un lien étranger" {
  printf 'x\n' > "$HOME/ailleurs.md"
  ln -s "$HOME/ailleurs.md" "$HOME/.claude/CLAUDE.md"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" == *"Sauvegardé"* ]]
  [[ "$output" == *"CLAUDE.md était un lien vers $HOME/ailleurs.md"*"/cockpit onboard"* ]]
}

@test "link donne la cible résolue d'un lien relatif" {
  mkdir -p "$HOME/dotfiles"
  printf 'x\n' > "$HOME/dotfiles/CLAUDE.md"
  ln -s ../dotfiles/CLAUDE.md "$HOME/.claude/CLAUDE.md"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" == *"lien vers $HOME/.claude/../dotfiles/CLAUDE.md"*"/cockpit onboard"* ]]
}

@test "link ne conseille pas onboard pour un lien cassé" {
  ln -s "$HOME/nulle-part.md" "$HOME/.claude/CLAUDE.md"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" == *"Sauvegardé"* ]]
  [[ "$output" != *"/cockpit onboard"* ]]
}
