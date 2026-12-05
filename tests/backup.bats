#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  add_skill alpha
  echo "/profile/" > "$COCKPIT_ROOT/.gitignore"
  add_profile
  init_git_root
  init_git_profile
  P="$COCKPIT_ROOT/profile"
  STATE="$HOME/Library/Application Support/cockpit"
  B="$HOME/.cockpit-backup"
  stub claude 'echo "claude $*" >> "$STUB_LOG"'
  stub launchctl 'echo "launchctl $*" >> "$STUB_LOG"'
  "$COCKPIT" link >/dev/null 2>&1
  # Le premier link prend son propre instantané : on part d'un dossier vide.
  oublier_instantanes
}

# refs_en_cours : références d'un instantané temporaire restées dans le profil ou le moteur.
refs_en_cours() {
  git -C "$P" for-each-ref --format='%(refname)' refs/cockpit | grep en-cours || true
  git -C "$COCKPIT_ROOT" for-each-ref --format='%(refname)' refs/cockpit | grep en-cours || true
}

# aucun_instantane : ni instantané, ni dossier temporaire, ni dernier, ni référence.
aucun_instantane() {
  [ -z "$(ls -A "$B" 2>/dev/null)" ]
  [ -z "$(git -C "$P" for-each-ref refs/cockpit)" ]
  [ -z "$(git -C "$COCKPIT_ROOT" for-each-ref refs/cockpit)" ]
}

# Dossier réel de l'instantané le plus récent.
dernier() { printf '%s/%s\n' "$B" "$(readlink "$B/dernier")"; }

# Nombre d'instantanés (dossiers avec manifeste, hors lien dernier).
nb_instantanes() { ls -d "$B"/[0-9]*/manifest.json | wc -l | tr -d ' '; }

@test "backup crée un instantané complet en mode 700 et met à jour dernier" {
  run "$COCKPIT" backup
  [ "$status" -eq 0 ]
  snap="$(dernier)"
  [ -n "$snap" ]
  [[ "$output" == *"$snap"* ]]
  [[ "$(basename "$snap")" == *-manuel ]]
  [ -f "$snap/manifest.json" ]
  [ -x "$snap/restaurer.sh" ]
  [ -d "$snap/fichiers" ]
  [ -f "$snap/mcpServers.json" ]
  [ "$(/usr/bin/stat -f %Lp "$snap")" = 700 ]
  [ "$(jq -r .version "$snap/manifest.json")" = 1 ]
  [ "$(jq -r .motif "$snap/manifest.json")" = manuel ]
  [ "$(jq -r .garder "$snap/manifest.json")" = false ]
  [ "$(jq -r .machine "$snap/manifest.json")" = testmac ]
  [ "$(jq -r .moteur.commit "$snap/manifest.json")" = "$(git -C "$COCKPIT_ROOT" rev-parse HEAD)" ]
  [ "$(jq -r .profil.commit "$snap/manifest.json")" = "$(git -C "$P" rev-parse HEAD)" ]
  [ "$(jq -r .profil.stash "$snap/manifest.json")" = null ]
  # Lien CLAUDE.md copié tel quel, fichier absent noté comme tel.
  [ "$(jq -r --arg c "$HOME/.claude/CLAUDE.md" '.chemins[] | select(.chemin == $c) | .etat' "$snap/manifest.json")" = lien ]
  [ "$(readlink "$snap/fichiers$HOME/.claude/CLAUDE.md")" = "$STATE/AGENTS.md" ]
  [ "$(jq -r --arg c "$HOME/Library/LaunchAgents/ch.cockpit.pull.plist" '.chemins[] | select(.chemin == $c) | .etat' "$snap/manifest.json")" = absent ]
  [ "$(jq -r --arg c "$STATE/AGENTS.md" '.chemins[] | select(.chemin == $c) | .etat' "$snap/manifest.json")" = fichier ]
  cmp -s "$STATE/AGENTS.md" "$snap/fichiers$STATE/AGENTS.md"
  [ "$(jq -c . "$snap/mcpServers.json")" = '{}' ]
  [ -f "$snap/mcp-claude.list" ]
}

@test "backup --motif --garder : motif et garder au manifeste" {
  run "$COCKPIT" backup --motif setup --garder
  [ "$status" -eq 0 ]
  snap="$(dernier)"
  [[ "$(basename "$snap")" == *-setup ]]
  [ "$(jq -r .motif "$snap/manifest.json")" = setup ]
  [ "$(jq -r .garder "$snap/manifest.json")" = true ]
}

@test "deux instantanés dans la même seconde ont des dossiers distincts" {
  "$COCKPIT" backup >/dev/null 2>&1
  "$COCKPIT" backup >/dev/null 2>&1
  "$COCKPIT" backup >/dev/null 2>&1
  [ "$(nb_instantanes)" -eq 3 ]
}

@test "un lien de skill cassé est capturé comme lien, avec la même cible" {
  ln -s "$BATS_TEST_TMPDIR/nulle part" "$HOME/.claude/skills/x"
  run "$COCKPIT" backup
  [ "$status" -eq 0 ]
  snap="$(dernier)"
  [ -L "$snap/fichiers$HOME/.claude/skills/x" ]
  [ "$(readlink "$snap/fichiers$HOME/.claude/skills/x")" = "$BATS_TEST_TMPDIR/nulle part" ]
  [ "$(jq -r --arg c "$HOME/.claude/skills/x" '.chemins[] | select(.chemin == $c) | .etat' "$snap/manifest.json")" = lien ]
}

@test "un dossier de skill qui n'appartient pas à Cockpit n'est pas copié" {
  mkdir -p "$HOME/.claude/skills/outil-tiers"
  echo gros > "$HOME/.claude/skills/outil-tiers/fichier"
  run "$COCKPIT" backup
  snap="$(dernier)"
  [ ! -e "$snap/fichiers$HOME/.claude/skills/outil-tiers" ]
  ! jq -e --arg c "$HOME/.claude/skills/outil-tiers" '.chemins[] | select(.chemin == $c)' "$snap/manifest.json" || false
}

@test "un dossier réel au nom d'un skill de Cockpit est copié" {
  rm "$HOME/.codex/skills/alpha"
  mkdir -p "$HOME/.codex/skills/alpha"
  echo perso > "$HOME/.codex/skills/alpha/SKILL.md"
  "$COCKPIT" backup >/dev/null 2>&1
  snap="$(dernier)"
  [ "$(cat "$snap/fichiers$HOME/.codex/skills/alpha/SKILL.md")" = perso ]
  [ "$(jq -r --arg c "$HOME/.codex/skills/alpha" '.chemins[] | select(.chemin == $c) | .etat' "$snap/manifest.json")" = dossier ]
}

@test "restaurer.sh cite le HOME avec son espace, et l'aperçu d'un état inchangé est vide" {
  [[ "$HOME" == *" "* ]]
  "$COCKPIT" backup >/dev/null 2>&1
  snap="$(dernier)"
  /bin/bash -n "$snap/restaurer.sh"
  grep -qF "H=$(printf %q "$HOME")" "$snap/restaurer.sh"
  grep -qF "SNAP=$(printf %q "$snap")" "$snap/restaurer.sh"
  run /bin/bash "$snap/restaurer.sh" --apercu
  [ "$status" -eq 0 ]
  [[ "$output" == *"Aucun changement"* ]]
}

@test "l'aperçu annonce un changement sans rien modifier" {
  "$COCKPIT" backup >/dev/null 2>&1
  snap="$(dernier)"
  ln -s "$BATS_TEST_TMPDIR/ailleurs" "$HOME/.claude/skills/nouveau"
  run /bin/bash "$snap/restaurer.sh" --apercu
  [ "$status" -eq 0 ]
  [[ "$output" == *"skills/nouveau"* ]]
  [ -L "$HOME/.claude/skills/nouveau" ]
}

@test "aucune valeur de secret dans l'instantané" {
  export FAUX_SECRET="valeur-tres-secrete-42"
  stub security 'echo "$FAUX_SECRET"'
  stub pass-cli 'echo "$FAUX_SECRET"'
  # Session du fournisseur et accès d'outils rangés dans des sous-dossiers de l'état.
  mkdir -p "$STATE/pass-session" "$STATE/outil-cli"
  printf '%s\n' "$FAUX_SECRET" > "$STATE/pass-session/session.json"
  printf 'token=%s\n' "$FAUX_SECRET" > "$STATE/outil-cli/config"
  run "$COCKPIT" backup
  [ "$status" -eq 0 ]
  snap="$(dernier)"
  ! grep -r "$FAUX_SECRET" "$snap" || false
  [[ "$output" != *"$FAUX_SECRET"* ]]
  ! grep -q "$FAUX_SECRET" "$STUB_LOG" || false
}

@test "changement non committé du profil : stash gardé par une référence, arbre inchangé" {
  echo "# local" >> "$P/instructions.md"
  before_status="$(git -C "$P" status --porcelain)"
  before_sum="$(shasum "$P/instructions.md")"
  run "$COCKPIT" backup
  [ "$status" -eq 0 ]
  snap="$(dernier)"
  name="$(basename "$snap")"
  stash="$(jq -r .profil.stash "$snap/manifest.json")"
  [ -n "$stash" ] && [ "$stash" != null ]
  [ "$(git -C "$P" rev-parse "refs/cockpit/$name")" = "$stash" ]
  [ "$(git -C "$P" status --porcelain)" = "$before_status" ]
  [ "$(shasum "$P/instructions.md")" = "$before_sum" ]
  [ -z "$(git -C "$P" stash list)" ]
}

@test "profil absent ou hors de git : null au manifeste, la capture continue" {
  rm -rf "$P"
  run "$COCKPIT" backup
  [ "$status" -eq 0 ]
  snap="$(dernier)"
  [ "$(jq -r .profil.commit "$snap/manifest.json")" = null ]
  [ "$(jq -r .profil.stash "$snap/manifest.json")" = null ]
}

@test "moteur hors de git : null au manifeste" {
  rm -rf "$COCKPIT_ROOT/.git"
  run "$COCKPIT" backup
  [ "$status" -eq 0 ]
  [ "$(jq -r .moteur.commit "$(dernier)/manifest.json")" = null ]
}

@test "seuls les MCP écrits par Cockpit sont capturés, avec leur liste" {
  export FAUX_SECRET="jeton-mcp-tres-secret-7"
  jq -n --arg s "$FAUX_SECRET" '{autre:1, mcpServers:{demo:{type:"http",url:"https://exemple.test/mcp"}, perso:{type:"stdio",command:"x",env:{TOKEN:$s}}}}' > "$HOME/.claude.json"
  printf 'demo\nabsent-du-fichier\n' > "$STATE/mcp-claude.list"
  "$COCKPIT" backup >/dev/null 2>&1
  snap="$(dernier)"
  [ "$(jq -r '.demo.url' "$snap/mcpServers.json")" = "https://exemple.test/mcp" ]
  [ "$(jq -c 'keys' "$snap/mcpServers.json")" = '["demo"]' ]
  [ "$(cat "$snap/mcp-claude.list")" = "$(printf 'demo\nabsent-du-fichier')" ]
  ! grep -r "$FAUX_SECRET" "$snap" || false
}

@test "~/.claude.json sans mcpServers : objet vide" {
  printf '{"autre":1}\n' > "$HOME/.claude.json"
  printf 'demo\n' > "$STATE/mcp-claude.list"
  "$COCKPIT" backup >/dev/null 2>&1
  [ "$(jq -c . "$(dernier)/mcpServers.json")" = '{}' ]
}

@test "la tête du profil et du moteur est protégée par une référence" {
  "$COCKPIT" backup >/dev/null 2>&1
  name="$(basename "$(dernier)")"
  [ "$(git -C "$P" rev-parse "refs/cockpit/$name-tete")" = "$(git -C "$P" rev-parse HEAD)" ]
  [ "$(git -C "$COCKPIT_ROOT" rev-parse "refs/cockpit/$name-tete")" = "$(git -C "$COCKPIT_ROOT" rev-parse HEAD)" ]
}

@test "une capture qui échoue retire les références créées et l'instantané" {
  echo "# local" >> "$P/instructions.md"
  printf 'pas du json' > "$HOME/.claude.json"
  run "$COCKPIT" backup
  [ "$status" -ne 0 ]
  [ -z "$(git -C "$P" for-each-ref refs/cockpit)" ]
  [ -z "$(git -C "$COCKPIT_ROOT" for-each-ref refs/cockpit)" ]
  ! ls -d "$B"/[0-9]* 2>/dev/null || false
}

@test "la rétention retire aussi les références de l'instantané supprimé" {
  for i in $(seq 1 21); do
    d="$(printf '202002%02d-000000-manuel' "$i")"
    mkdir -p "$B/$d"
    jq -n --arg d "$(printf '2020-02-%02dT00:00:00+0000' "$i")" --arg p "$P" --arg r "$COCKPIT_ROOT" \
      '{version:1, date:$d, motif:"manuel", garder:false, moteur:{chemin:$r}, profil:{chemin:$p}}' > "$B/$d/manifest.json"
  done
  git -C "$P" update-ref refs/cockpit/20200201-000000-manuel-tete HEAD
  git -C "$COCKPIT_ROOT" update-ref refs/cockpit/20200201-000000-manuel-tete HEAD
  run_strict backup_prune
  [ ! -d "$B/20200201-000000-manuel" ]
  [ -z "$(git -C "$P" for-each-ref refs/cockpit)" ]
  [ -z "$(git -C "$COCKPIT_ROOT" for-each-ref refs/cockpit)" ]
}

# faux_instantane <nom> <date> <garder>
faux_instantane() {
  mkdir -p "$B/$1"
  jq -n --arg d "$2" --argjson g "$3" '{version:1, date:$d, motif:"manuel", garder:$g}' > "$B/$1/manifest.json"
}

@test "rétention : 20 plus récents, plus ceux à garder, sans toucher aux anciennes sauvegardes" {
  mkdir -p "$B/20200101-000000"
  echo ancien > "$B/20200101-000000/CLAUDE.md"
  faux_instantane 20200102-000000-setup 2020-01-02T00:00:00+0000 true
  for i in $(seq 1 24); do
    d="$(printf '202002%02d-000000-manuel' "$i")"
    faux_instantane "$d" "$(printf '2020-02-%02dT00:00:00+0000' "$i")" false
  done
  [ "$(nb_instantanes)" -eq 25 ]
  run_strict backup_prune
  [ "$status" -eq 0 ]
  [ "$(nb_instantanes)" -eq 21 ]
  [ -d "$B/20200102-000000-setup" ]
  [ -f "$B/20200101-000000/CLAUDE.md" ]
  [ -d "$B/20200224-000000-manuel" ]
  [ -d "$B/20200205-000000-manuel" ]
  [ ! -d "$B/20200204-000000-manuel" ]
  [ ! -d "$B/20200201-000000-manuel" ]
}

@test "rétention : les instantanés de moins de 30 jours sont gardés" {
  now="$(date +%Y-%m-%dT%H:%M:%S%z)"
  for i in $(seq 1 25); do
    faux_instantane "$(printf '20990101-0000%02d-manuel' "$i")" "$now" false
  done
  run_strict backup_prune
  [ "$status" -eq 0 ]
  [ "$(nb_instantanes)" -eq 25 ]
}

@test "backup --motif invalide sort avec le code 2" {
  run "$COCKPIT" backup --motif 'a b'
  [ "$status" -eq 2 ]
  run "$COCKPIT" backup --motif 'Majuscule'
  [ "$status" -eq 2 ]
  run "$COCKPIT" backup --inconnu
  [ "$status" -eq 2 ]
  [ ! -e "$B/dernier" ]
}

# --- Instantanés automatiques -------------------------------------------------

@test "backup_state_print : stable, et change avec un lien de skill" {
  run_strict backup_state_print
  [ "$status" -eq 0 ]
  avant="$output"
  [[ "$avant" == *"$HOME/.claude/skills/alpha"* ]]
  run_strict backup_state_print
  [ "$output" = "$avant" ]
  ln -s "$BATS_TEST_TMPDIR/ailleurs" "$HOME/.claude/skills/nouveau"
  run_strict backup_state_print
  [ "$status" -eq 0 ]
  [ "$output" != "$avant" ]
  aucun_instantane
}

@test "backup_state_print voit un nouveau commit et un changement non committé du profil" {
  run_strict backup_state_print
  avant="$output"
  echo "# local" >> "$P/instructions.md"
  run_strict backup_state_print
  [ "$output" != "$avant" ]
  local_seul="$output"
  git -C "$P" -c user.email=t@t -c user.name=t commit -qam local
  run_strict backup_state_print
  [ "$output" != "$local_seul" ]
  [ "$output" != "$avant" ]
}

@test "link sur un état déjà lié ne crée aucun instantané" {
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  aucun_instantane
}

@test "un link qui ajoute un skill prend un instantané de motif link" {
  add_skill beta
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ -L "$HOME/.claude/skills/beta" ]
  [ "$(nb_instantanes)" -eq 1 ]
  snap="$(dernier)"
  name="$(basename "$snap")"
  [[ "$name" == [0-9]*-link ]]
  [ "$(jq -r .motif "$snap/manifest.json")" = link ]
  [ "$(jq -r .garder "$snap/manifest.json")" = false ]
  # Dossier temporaire promu : restaurer.sh pointe vers le nom final, références renommées.
  [ -z "$(ls -d "$B"/.en-cours-* 2>/dev/null)" ]
  grep -qxF "SNAP=$(printf %q "$snap")" "$snap/restaurer.sh"
  [ "$(git -C "$P" rev-parse "refs/cockpit/$name-tete")" = "$(git -C "$P" rev-parse HEAD)" ]
  [ "$(git -C "$COCKPIT_ROOT" rev-parse "refs/cockpit/$name-tete")" = "$(git -C "$COCKPIT_ROOT" rev-parse HEAD)" ]
  [ -z "$(refs_en_cours)" ]
  ! jq -e --arg c "$HOME/.claude/skills/beta" '.chemins[] | select(.chemin == $c)' "$snap/manifest.json" || false
  run bash "$snap/restaurer.sh" --apercu
  [ "$status" -eq 0 ]
  [[ "$output" == *"skills/beta : lien vers $COCKPIT_ROOT/skills/beta → absent"* ]]
  run "$COCKPIT" restore --liste
  [[ "$output" == *"$name"* ]]
}

@test "l'instantané promu garde le stash du profil sous son nom final" {
  add_skill beta
  echo "# local" >> "$P/instructions.md"
  "$COCKPIT" link >/dev/null 2>&1
  snap="$(dernier)"
  name="$(basename "$snap")"
  stash="$(jq -r .profil.stash "$snap/manifest.json")"
  [ -n "$stash" ] && [ "$stash" != null ]
  [ "$(git -C "$P" rev-parse "refs/cockpit/$name")" = "$stash" ]
  [ -z "$(refs_en_cours)" ]
}

@test "un échec de link garde l'instantané s'il y a eu des changements partiels" {
  add_skill beta
  # Instructions impossibles à écrire : link échoue après avoir lié beta.
  chmod 500 "$STATE"
  run "$COCKPIT" link
  chmod 700 "$STATE"
  [ "$status" -ne 0 ]
  [ -L "$HOME/.claude/skills/beta" ]
  [ "$(nb_instantanes)" -eq 1 ]
  [ "$(jq -r .motif "$(dernier)/manifest.json")" = link ]
  [ -z "$(ls -d "$B"/.en-cours-* 2>/dev/null)" ]
  [ -z "$(refs_en_cours)" ]
}

@test "un échec de link sans aucun changement ne garde rien" {
  chmod 500 "$STATE"
  run "$COCKPIT" link
  chmod 700 "$STATE"
  [ "$status" -ne 0 ]
  aucun_instantane
}

# avancer_profil : un commit poussé sur le dépôt distant du profil depuis un autre clone.
avancer_profil() {
  local autre="$BATS_TEST_TMPDIR/autre-clone"
  [ -d "$autre" ] || git clone -q "$PORIGIN" "$autre"
  git -C "$autre" pull -q
  echo "# ${1:-ajout}" >> "$autre/instructions.md"
  git -C "$autre" -c user.email=t@t -c user.name=t commit -qam "${1:-ajout}"
  git -C "$autre" push -q
}

@test "un pull sans nouveauté ne crée aucun instantané" {
  run "$COCKPIT" pull
  [ "$status" -eq 0 ]
  aucun_instantane
}

@test "un pull qui fait avancer le profil prend un seul instantané, de motif pull" {
  avant="$(git -C "$P" rev-parse HEAD)"
  avancer_profil
  run "$COCKPIT" pull
  [ "$status" -eq 0 ]
  [ "$(git -C "$P" rev-parse HEAD)" != "$avant" ]
  grep -q "# ajout" "$STATE/AGENTS.md"
  # Le link interne du pull ne prend pas son propre instantané.
  [ "$(nb_instantanes)" -eq 1 ]
  snap="$(dernier)"
  [[ "$(basename "$snap")" == *-pull ]]
  [ "$(jq -r .motif "$snap/manifest.json")" = pull ]
  [ "$(jq -r .profil.commit "$snap/manifest.json")" = "$avant" ]
  [ -z "$(refs_en_cours)" ]
}

@test "un pull suspendu ne prend aucun instantané" {
  touch "$STATE/pull.suspendu"
  avant="$(git -C "$P" rev-parse HEAD)"
  avancer_profil
  run "$COCKPIT" pull
  [ "$status" -eq 0 ]
  [ "$(git -C "$P" rev-parse HEAD)" = "$avant" ]
  aucun_instantane
}

@test "le link qui suit sync prend un instantané, avec les instructions d'avant" {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  echo "# publié" >> "$P/instructions.md"
  run "$COCKPIT" sync "instructions"
  [ "$status" -eq 0 ]
  grep -q "# publié" "$STATE/AGENTS.md"
  [ "$(ls -d "$B"/*-sync | wc -l | tr -d ' ')" = 1 ]
  [ -f "$(ls -d "$B"/*-sync)/fichiers$STATE/AGENTS.md" ]
  ! grep -q "# publié" "$(ls -d "$B"/*-sync)/fichiers$STATE/AGENTS.md" || false
}

# interrompre <commande du test> : backup_around link autour d'une fonction qui envoie
# SIGTERM au shell de cockpit pendant qu'elle tourne.
interrompre() {
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done
    coupe() { eval "$1"; kill -TERM $$; }
    backup_around link coupe "$1"' "$REPO" "$1"
}

@test "backup_around interrompu après un changement : instantané gardé, rien en cours" {
  interrompre 'ln -s ailleurs "$HOME/.claude/skills/zz"'
  [ "$status" -ne 0 ]
  [ -L "$HOME/.claude/skills/zz" ]
  [ "$(nb_instantanes)" -eq 1 ]
  [ "$(jq -r .motif "$(dernier)/manifest.json")" = link ]
  [ -z "$(ls -d "$B"/.en-cours-* 2>/dev/null)" ]
  [ -z "$(refs_en_cours)" ]
}

@test "backup_around interrompu sans changement : rien n'est gardé" {
  interrompre 'true'
  [ "$status" -ne 0 ]
  aucun_instantane
}

@test "backup_around renvoie le code de la commande" {
  run_strict backup_around link false
  [ "$status" -eq 1 ]
  run_strict backup_around link sh -c 'exit 5'
  [ "$status" -eq 5 ]
  aucun_instantane
}

@test "backup_around avec un motif invalide sort avec le code 2, sans lancer la commande" {
  run_strict backup_around 'A b' touch "$BATS_TEST_TMPDIR/lance"
  [ "$status" -eq 2 ]
  [ ! -e "$BATS_TEST_TMPDIR/lance" ]
}

@test "instantané impossible : link ne modifie rien" {
  add_skill beta
  printf 'pas du json' > "$HOME/.claude.json"
  run "$COCKPIT" link
  [ "$status" -ne 0 ]
  [ ! -e "$HOME/.claude/skills/beta" ]
  aucun_instantane
}

# --- Échecs visibles et dossiers orphelins ------------------------------------

# pid_mort : numéro d'un processus terminé.
pid_mort() { sleep 0 & local p=$!; wait "$p"; printf '%s\n' "$p"; }

@test "capture impossible : le pull ne fait rien, journalise l'erreur, doctor rouge" {
  avant="$(git -C "$P" rev-parse HEAD)"
  avancer_profil
  printf 'pas du json' > "$HOME/.claude.json"
  run "$COCKPIT" pull
  [ "$status" -ne 0 ]
  [ "$(git -C "$P" rev-parse HEAD)" = "$avant" ]
  log="$HOME/Library/Logs/cockpit/pull.log"
  grep -q " moteur ERREUR instantané impossible : .*claude.json illisible" "$log"
  grep -q " profil ERREUR instantané impossible : .*claude.json illisible" "$log"
  run "$COCKPIT" doctor
  [ "$status" -ne 0 ]
  [[ "$output" == *"dernière synchronisation en échec : instantané impossible"* ]]
}

@test "un échec du pull lui-même n'est pas pris pour un échec d'instantané" {
  echo "# local" >> "$P/instructions.md"
  avancer_profil
  run "$COCKPIT" pull
  [ "$status" -ne 0 ]
  ! grep -q "instantané impossible" "$HOME/Library/Logs/cockpit/pull.log" || false
}

@test "dossier en cours orphelin avec manifeste : gardé sous son motif, avec un avertissement" {
  "$COCKPIT" backup --motif onboard >/dev/null 2>&1
  snap="$(dernier)"
  name="$(basename "$snap")"
  mort="$(pid_mort)"
  mv "$snap" "$B/.en-cours-$mort"
  rm "$B/dernier"
  for r in "$P" "$COCKPIT_ROOT"; do
    git -C "$r" update-ref "refs/cockpit/en-cours-$mort-tete" "refs/cockpit/$name-tete"
    git -C "$r" update-ref -d "refs/cockpit/$name-tete"
  done
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [[ "$output" == *"interrompu"* ]]
  [ -z "$(ls -d "$B"/.en-cours-* 2>/dev/null)" ]
  [ "$(nb_instantanes)" -eq 1 ]
  nouveau="$(dernier)"
  [[ "$(basename "$nouveau")" == [0-9]*-onboard ]]
  [ "$(jq -r .motif "$nouveau/manifest.json")" = onboard ]
  grep -qxF "SNAP=$(printf %q "$nouveau")" "$nouveau/restaurer.sh"
  [ "$(git -C "$P" rev-parse "refs/cockpit/$(basename "$nouveau")-tete")" = "$(git -C "$P" rev-parse HEAD)" ]
  [ -z "$(refs_en_cours)" ]
}

@test "dossier en cours orphelin sans manifeste : retiré avec ses références" {
  mort="$(pid_mort)"
  mkdir -p "$B/.en-cours-$mort/fichiers"
  git -C "$P" update-ref "refs/cockpit/en-cours-$mort-tete" HEAD
  git -C "$COCKPIT_ROOT" update-ref "refs/cockpit/en-cours-$mort-tete" HEAD
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  aucun_instantane
}

@test "dossier en cours d'un processus vivant : laissé tel quel" {
  mkdir -p "$B/.en-cours-$$"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  [ -d "$B/.en-cours-$$" ]
}

@test "empreinte impossible : instantané gardé, avertissement, ligne au journal du pull" {
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done
    backup_state_print() { return 1; }
    cmd_pull' "$REPO"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Empreinte"* ]]
  [ "$(nb_instantanes)" -eq 1 ]
  grep -q " instantane .*empreinte impossible" "$HOME/Library/Logs/cockpit/pull.log"
}

@test "backup_around renvoie le code de la commande même si le rangement échoue" {
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done
    _backup_discard() { return 7; }
    backup_around link sh -c "exit 5"' "$REPO"
  [ "$status" -eq 5 ]
}
