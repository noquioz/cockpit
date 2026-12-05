#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  add_skill alpha
  echo "/profile/" > "$COCKPIT_ROOT/.gitignore"
  mkdir -p "$COCKPIT_ROOT/lib"
  echo "# moteur factice" > "$COCKPIT_ROOT/lib/common.sh"
  add_profile
  init_git_root
  init_git_profile
  P="$COCKPIT_ROOT/profile"
  STATE="$HOME/Library/Application Support/cockpit"
  PLIST="$HOME/Library/LaunchAgents/ch.cockpit.pull.plist"
  B="$HOME/.cockpit-backup"
  stub claude 'echo "claude $*" >> "$STUB_LOG"'
  stub launchctl 'echo "launchctl $*" >> "$STUB_LOG"'
  "$COCKPIT" link >/dev/null 2>&1
  mkdir -p "$(dirname "$PLIST")"
  printf '<plist>avant</plist>\n' > "$PLIST"
  printf '{"autre":{"x":1},"mcpServers":{"demo":{"type":"http","url":"https://exemple.test/mcp"}}}\n' > "$HOME/.claude.json"
  # MCP écrits par Cockpit (liste tenue par link).
  printf 'demo\n' > "$STATE/mcp-claude.list"
  : > "$STUB_LOG"
  # Le premier link prend son propre instantané : chaque test part d'un dossier vide.
  oublier_instantanes
}

# empreinte : types, cibles de liens et contenus de tout ce que Cockpit gère, triés.
# pull.suspendu est posé exprès par la restauration, il est donc laissé de côté.
empreinte() {
  local p
  {
    for p in "$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md" "$HOME/.codex/config.toml" "$PLIST" \
      "$HOME/.claude/skills" "$HOME/.codex/skills" "$STATE"; do
      if [ -e "$p" ] || [ -L "$p" ]; then
        find "$p" ! -name pull.suspendu -exec /usr/bin/stat -f '%N %HT %Y' {} \;
        find "$p" -type f ! -name pull.suspendu -exec shasum {} \;
      else
        echo "absent $p"
      fi
    done
    if [ -f "$HOME/.claude.json" ]; then jq -S . "$HOME/.claude.json"; else echo "absent .claude.json"; fi
  } | sort
}

# modifier : ce qu'une mise à jour ratée pourrait changer.
modifier() {
  ln -s "$BATS_TEST_TMPDIR/ailleurs" "$HOME/.claude/skills/nouveau"
  rm "$HOME/.claude/CLAUDE.md"
  echo "# remplacé" > "$HOME/.claude/CLAUDE.md"
  jq '.mcpServers.ajout = {"type":"http","url":"https://ajout.test/mcp"}' "$HOME/.claude.json" > "$HOME/.claude.json.tmp"
  mv "$HOME/.claude.json.tmp" "$HOME/.claude.json"
  printf 'demo\najout\n' > "$STATE/mcp-claude.list"
  echo 'modele = "autre"' >> "$HOME/.codex/config.toml"
  printf '<plist>apres</plist>\n' > "$PLIST"
  echo "marqueur" > "$STATE/nouveau-marqueur"
  echo "# ajout" >> "$P/instructions.md"
  git -C "$P" -c user.email=t@t -c user.name=t commit -qam "changement"
}

avant_restauration() { ls -d "$B"/*-avant-restauration* | head -n 1; }

@test "aller-retour exact avec cockpit restore --oui" {
  e0="$(empreinte)"
  p0="$(git -C "$P" rev-parse HEAD)"
  "$COCKPIT" backup >/dev/null 2>&1
  modifier
  [ "$(empreinte)" != "$e0" ]
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ "$(empreinte)" = "$e0" ]
  [ "$(git -C "$P" rev-parse HEAD)" = "$p0" ]
  [ -f "$STATE/pull.suspendu" ]
  [[ "$output" == *"cockpit pull --reprendre"* ]]
  [[ "$output" == *"skills/nouveau"* ]]
  # La tâche launchd est rechargée puisque le plist a été remis.
  grep -q "launchctl bootout" "$STUB_LOG"
  grep -q "launchctl bootstrap .*ch.cockpit.pull.plist" "$STUB_LOG"
  # Le retour arrière est lui-même sauvegardé, et dernier y pointe.
  [ -f "$(avant_restauration)/manifest.json" ]
  [ "$(readlink "$B/dernier")" = "$(basename "$(avant_restauration)")" ]
}

@test "aller-retour avec restaurer.sh seul, moteur cassé" {
  e0="$(empreinte)"
  p0="$(git -C "$P" rev-parse HEAD)"
  "$COCKPIT" backup >/dev/null 2>&1
  modifier
  mv "$COCKPIT_ROOT/lib" "$COCKPIT_ROOT/lib-casse"
  run bash "$B/dernier/restaurer.sh" --oui
  [ "$status" -eq 0 ]
  [ "$(empreinte)" = "$e0" ]
  [ "$(git -C "$P" rev-parse HEAD)" = "$p0" ]
  ! grep -q '/lib/' "$B/dernier/restaurer.sh" || false
}

@test "COCKPIT_SKIP_LAUNCHD : la tâche launchd n'est pas rechargée" {
  "$COCKPIT" backup >/dev/null 2>&1
  modifier
  COCKPIT_SKIP_LAUNCHD=1 run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  ! grep -q launchctl "$STUB_LOG" || false
  [ "$(cat "$PLIST")" = "<plist>avant</plist>" ]
}

@test "deux restaurations à la suite reviennent au point de départ" {
  "$COCKPIT" backup >/dev/null 2>&1
  modifier
  e1="$(empreinte)"
  p1="$(git -C "$P" rev-parse HEAD)"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ "$(empreinte)" != "$e1" ]
  name="$(basename "$(avant_restauration)")"
  run "$COCKPIT" restore "$name" --oui
  [ "$status" -eq 0 ]
  [ "$(empreinte)" = "$e1" ]
  [ "$(git -C "$P" rev-parse HEAD)" = "$p1" ]
}

@test "un changement local qui serait perdu fait refuser la restauration, sans rien toucher" {
  "$COCKPIT" backup >/dev/null 2>&1
  modifier
  echo "# non committé" >> "$P/instructions.md"
  e1="$(empreinte)"
  sum="$(shasum "$P/instructions.md")"
  p1="$(git -C "$P" rev-parse HEAD)"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 1 ]
  [[ "$output" == *"changement local non sauvegardé dans"* ]]
  [[ "$output" == *"publie-le ou mets-le de côté, puis relance"* ]]
  [ "$(empreinte)" = "$e1" ]
  [ "$(shasum "$P/instructions.md")" = "$sum" ]
  [ "$(git -C "$P" rev-parse HEAD)" = "$p1" ]
  [ ! -e "$STATE/pull.suspendu" ]
  ! ls -d "$B"/*-avant-restauration* 2>/dev/null || false
}

@test "un changement local sans conflit est gardé par la restauration" {
  "$COCKPIT" backup >/dev/null 2>&1
  modifier
  echo "# local" >> "$P/cockpit.json.notes"
  git -C "$P" add cockpit.json.notes
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ -f "$P/cockpit.json.notes" ]
}

@test "~/.claude.json absent à la capture : mcpServers ajouté depuis est retiré, le reste intact" {
  rm "$HOME/.claude.json"
  "$COCKPIT" backup >/dev/null 2>&1
  printf '{"autre":{"x":1},"mcpServers":{"ajout":{"type":"http","url":"https://ajout.test/mcp"}}}\n' > "$HOME/.claude.json"
  printf 'demo\najout\n' > "$STATE/mcp-claude.list"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ "$(jq -c . "$HOME/.claude.json")" = '{"autre":{"x":1}}' ]
}

@test "~/.claude.json sans mcpServers à la capture : la clé ajoutée est retirée" {
  printf '{"autre":2}\n' > "$HOME/.claude.json"
  "$COCKPIT" backup >/dev/null 2>&1
  printf '{"autre":2,"mcpServers":{"ajout":{}}}\n' > "$HOME/.claude.json"
  printf 'demo\najout\n' > "$STATE/mcp-claude.list"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ "$(jq -c . "$HOME/.claude.json")" = '{"autre":2}' ]
}

@test "~/.claude.json absent avant et après : rien n'est créé" {
  rm "$HOME/.claude.json"
  "$COCKPIT" backup >/dev/null 2>&1
  ln -s "$BATS_TEST_TMPDIR/ailleurs" "$HOME/.claude/skills/nouveau"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.claude.json" ]
  [ ! -L "$HOME/.claude/skills/nouveau" ]
}

@test "un dossier de skill tiers n'est jamais retiré" {
  "$COCKPIT" backup >/dev/null 2>&1
  mkdir -p "$HOME/.claude/skills/outil-tiers"
  ln -s "$BATS_TEST_TMPDIR/ailleurs" "$HOME/.claude/skills/nouveau"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ -d "$HOME/.claude/skills/outil-tiers" ]
  [ ! -L "$HOME/.claude/skills/nouveau" ]
}

@test "sans --oui : aperçu puis confirmation" {
  "$COCKPIT" backup >/dev/null 2>&1
  modifier
  e1="$(empreinte)"
  run bash -c 'echo n | "$0" restore' "$COCKPIT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Restaurer ? [o/N]"* ]]
  [[ "$output" == *"→"* ]]
  [ "$(empreinte)" = "$e1" ]
  run bash -c 'echo o | "$0" restore' "$COCKPIT"
  [ "$status" -eq 0 ]
  [ "$(empreinte)" != "$e1" ]
  [ ! -L "$HOME/.claude/skills/nouveau" ]
}

@test "après une restauration, pull est suspendu jusqu'à pull --reprendre" {
  "$COCKPIT" backup >/dev/null 2>&1
  ln -s "$BATS_TEST_TMPDIR/ailleurs" "$HOME/.claude/skills/nouveau"
  "$COCKPIT" restore --oui >/dev/null 2>&1
  [ -f "$STATE/pull.suspendu" ]
  real_git="$(command -v git)"
  stub git "echo \"git \$*\" >> \"\$STUB_LOG\"; exec \"$real_git\" \"\$@\""
  : > "$STUB_LOG"
  run "$COCKPIT" pull
  [ "$status" -eq 0 ]
  ! grep -q fetch "$STUB_LOG" || false
  grep -q " moteur SUSPENDU" "$HOME/Library/Logs/cockpit/pull.log"
  grep -q " profil SUSPENDU" "$HOME/Library/Logs/cockpit/pull.log"
  run "$COCKPIT" doctor
  [[ "$output" == *"Mises à jour suspendues depuis un retour arrière : cockpit pull --reprendre"* ]]
  run "$COCKPIT" pull --reprendre
  [ "$status" -eq 0 ]
  [ ! -e "$STATE/pull.suspendu" ]
  grep -q fetch "$STUB_LOG"
  run "$COCKPIT" doctor
  [[ "$output" != *"Mises à jour suspendues"* ]]
}

@test "pull avec une option inconnue sort avec le code 2" {
  run "$COCKPIT" pull --inconnue
  [ "$status" -eq 2 ]
}

@test "restore --liste affiche les instantanés, restore inconnu sort avec le code 2" {
  "$COCKPIT" backup --motif renew >/dev/null 2>&1
  "$COCKPIT" backup --motif setup --garder >/dev/null 2>&1
  run "$COCKPIT" restore --liste
  [ "$status" -eq 0 ]
  [[ "$output" == *renew* ]]
  [[ "$output" == *setup* ]]
  [[ "$output" == *"gardé"* ]]
  [[ "$output" == *"$(git -C "$COCKPIT_ROOT" rev-parse --short=7 HEAD)"* ]]
  # Du plus récent au plus ancien.
  [[ "$(printf '%s\n' "$output" | grep -n setup | cut -d: -f1)" -lt "$(printf '%s\n' "$output" | grep -n renew | cut -d: -f1)" ]]
  run "$COCKPIT" restore inconnu
  [ "$status" -eq 2 ]
  run "$COCKPIT" restore ../x
  [ "$status" -eq 2 ]
}

@test "restore sans instantané sort avec le code 2" {
  run "$COCKPIT" restore --oui
  [ "$status" -eq 2 ]
}

@test "un instantané renew prévient que les jetons machine ne sont pas remis" {
  "$COCKPIT" backup --motif renew >/dev/null 2>&1
  ln -s "$BATS_TEST_TMPDIR/ailleurs" "$HOME/.claude/skills/nouveau"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [[ "$output" == *"jetons machine"* ]]
}

@test "un instantané manuel ne parle pas des jetons machine" {
  "$COCKPIT" backup >/dev/null 2>&1
  ln -s "$BATS_TEST_TMPDIR/ailleurs" "$HOME/.claude/skills/nouveau"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [[ "$output" != *"jetons machine"* ]]
}

@test "bascule : l'ancien moteur revient, le nouveau est gardé, aucun reset sur le nouveau" {
  # Comme pour la vraie bascule, le profil n'existe pas encore dans le nouveau moteur.
  mv "$P" "$BATS_TEST_TMPDIR/profil-mis-de-cote"
  "$COCKPIT" backup --motif bascule --garder >/dev/null 2>&1
  snap="$B/$(readlink "$B/dernier")"
  a_head="$(git -C "$COCKPIT_ROOT" rev-parse HEAD)"
  mv "$COCKPIT_ROOT" "$snap/Cockpit-ancien"
  mkdir -p "$COCKPIT_ROOT/skills/alpha"
  echo "# B" > "$COCKPIT_ROOT/b.txt"
  git -C "$COCKPIT_ROOT" init -q -b main
  git -C "$COCKPIT_ROOT" -c user.email=t@t -c user.name=t add -A
  git -C "$COCKPIT_ROOT" -c user.email=t@t -c user.name=t commit -qm "moteur B"
  b_head="$(git -C "$COCKPIT_ROOT" rev-parse HEAD)"
  run bash "$snap/restaurer.sh" --oui
  [ "$status" -eq 0 ]
  [ "$(git -C "$COCKPIT_ROOT" rev-parse HEAD)" = "$a_head" ]
  [ ! -e "$snap/Cockpit-ancien" ]
  nouveau="$(avant_restauration)/Cockpit-nouveau"
  [ "$(git -C "$nouveau" rev-parse HEAD)" = "$b_head" ]
  [ -f "$nouveau/b.txt" ]
  [ "$(git -C "$nouveau" reflog | wc -l | tr -d ' ')" -eq 1 ]
  # Le moteur remplacé (et son éventuel profil) n'est jamais supprimé par la rétention.
  [ "$(jq -r .garder "$(avant_restauration)/manifest.json")" = true ]
}

@test "un lien de skill cassé à la capture est remis tel quel" {
  ln -s "$BATS_TEST_TMPDIR/nulle part" "$HOME/.claude/skills/x"
  "$COCKPIT" backup >/dev/null 2>&1
  rm "$HOME/.claude/skills/x"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ -L "$HOME/.claude/skills/x" ]
  [ "$(readlink "$HOME/.claude/skills/x")" = "$BATS_TEST_TMPDIR/nulle part" ]
}

@test "un dossier tiers qui remplace un lien capturé n'est jamais perdu" {
  ln -s "$BATS_TEST_TMPDIR/tiers" "$HOME/.claude/skills/outil"
  "$COCKPIT" backup >/dev/null 2>&1
  rm "$HOME/.claude/skills/outil"
  mkdir -p "$HOME/.claude/skills/outil"
  echo "travail" > "$HOME/.claude/skills/outil/notes.md"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ -L "$HOME/.claude/skills/outil" ]
  avant="$(avant_restauration)"
  [ "$(cat "$avant/fichiers-retires/.claude/skills/outil/notes.md")" = travail ]
  [[ "$output" == *"fichiers-retires"* ]]
  [[ "$output" == *".claude/skills/outil"* ]]
  run "$COCKPIT" restore "$(basename "$avant")" --oui
  [ "$status" -eq 0 ]
  [ ! -L "$HOME/.claude/skills/outil" ]
  [ "$(cat "$HOME/.claude/skills/outil/notes.md")" = travail ]
}

@test "un skill retiré du moteur depuis la capture n'est pas perdu" {
  add_skill beta
  git -C "$COCKPIT_ROOT" -c user.email=t@t -c user.name=t add -A
  git -C "$COCKPIT_ROOT" -c user.email=t@t -c user.name=t commit -qm beta
  mkdir -p "$HOME/.claude/skills/beta"
  echo "v1" > "$HOME/.claude/skills/beta/perso.md"
  "$COCKPIT" backup >/dev/null 2>&1
  git -C "$COCKPIT_ROOT" rm -rq skills/beta
  git -C "$COCKPIT_ROOT" -c user.email=t@t -c user.name=t commit -qm "sans beta"
  echo "v2" > "$HOME/.claude/skills/beta/perso.md"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.claude/skills/beta/perso.md")" = v1 ]
  [ "$(cat "$(avant_restauration)/fichiers-retires/.claude/skills/beta/perso.md")" = v2 ]
}

@test "un MCP hors Cockpit n'entre dans aucun instantané et reste intact" {
  export FAUX_SECRET="jeton-mcp-tres-secret-7"
  jq --arg s "$FAUX_SECRET" '.mcpServers.perso = {type:"stdio", command:"x", env:{TOKEN:$s}}' "$HOME/.claude.json" > "$HOME/.claude.json.tmp"
  mv "$HOME/.claude.json.tmp" "$HOME/.claude.json"
  perso="$(jq -S .mcpServers.perso "$HOME/.claude.json")"
  "$COCKPIT" backup >/dev/null 2>&1
  modifier
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  ! grep -r "$FAUX_SECRET" "$B" || false
  [ "$(jq -S .mcpServers.perso "$HOME/.claude.json")" = "$perso" ]
  [ "$(jq -c '.mcpServers | keys' "$HOME/.claude.json")" = '["demo","perso"]' ]
}

@test "~/.claude.json lien : écriture dans sa cible, le lien reste" {
  mv "$HOME/.claude.json" "$BATS_TEST_TMPDIR/claude-reel.json"
  ln -s "$BATS_TEST_TMPDIR/claude-reel.json" "$HOME/.claude.json"
  "$COCKPIT" backup >/dev/null 2>&1
  jq '.mcpServers.ajout = {}' "$BATS_TEST_TMPDIR/claude-reel.json" > "$BATS_TEST_TMPDIR/tmp.json"
  cat "$BATS_TEST_TMPDIR/tmp.json" > "$BATS_TEST_TMPDIR/claude-reel.json"
  printf 'demo\najout\n' > "$STATE/mcp-claude.list"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ -L "$HOME/.claude.json" ]
  [ "$(jq -c '.mcpServers | keys' "$BATS_TEST_TMPDIR/claude-reel.json")" = '["demo"]' ]
}

@test "un échec après le début des changements annonce une restauration partielle" {
  "$COCKPIT" backup >/dev/null 2>&1
  modifier
  real_git="$(command -v git)"
  stub git "case \" \$* \" in *\" reset \"*) exit 1 ;; esac; exec \"$real_git\" \"\$@\""
  run "$COCKPIT" restore --oui
  [ "$status" -ne 0 ]
  [[ "$output" == *"partielle"* ]]
  [[ "$output" == *"$(basename "$(avant_restauration)")"* ]]
}

@test "moteur hors de git : le reste est remis et un avertissement l'explique" {
  "$COCKPIT" backup >/dev/null 2>&1
  ln -s "$BATS_TEST_TMPDIR/ailleurs" "$HOME/.claude/skills/nouveau"
  rm -rf "$COCKPIT_ROOT/.git"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ ! -L "$HOME/.claude/skills/nouveau" ]
  [[ "$output" == *"Moteur non remis"* ]]
}

@test "moteur avec un changement local qui serait perdu : refus nommant le dépôt" {
  "$COCKPIT" backup >/dev/null 2>&1
  echo "# v2" > "$COCKPIT_ROOT/lib/common.sh"
  git -C "$COCKPIT_ROOT" -c user.email=t@t -c user.name=t commit -qam v2
  echo "# local" >> "$COCKPIT_ROOT/lib/common.sh"
  ln -s "$BATS_TEST_TMPDIR/ailleurs" "$HOME/.claude/skills/nouveau"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 1 ]
  [[ "$output" == *"changement local non sauvegardé dans"*"cockpit root"* ]]
  [ -L "$HOME/.claude/skills/nouveau" ]
}
