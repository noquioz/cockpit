#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  add_skill alpha
  echo "# instructions" > "$COCKPIT_ROOT/AGENTS.md"
  echo "/profile/" > "$COCKPIT_ROOT/.gitignore"
  add_profile
  echo "personne-test" > "$COCKPIT_ROOT/profile/neutralite.txt"
  init_git_root
  init_git_profile
  P="$COCKPIT_ROOT/profile"
  "$COCKPIT" link >/dev/null 2>&1
  mkdir -p "$HOME/Library/Logs/cockpit"
  now="$(date +%Y-%m-%dT%H:%M:%S)"
  printf '%s moteur OK abc1234\n%s profil OK def5678\n' "$now" "$now" > "$HOME/Library/Logs/cockpit/pull.log"
  stub pass-cli '
case "$1" in
  --version) echo "Proton Pass CLI ${STUB_VERSION:-2.7.1} (unknown)" ;;
  info) exit 0 ;;
  vault) echo "- [share1]: Cockpit" ;;
  item) echo "{\"items\":[{\"title\":\"a\"},{\"title\":\"${STUB_DUP:-b}\"}]}" ;;
  agent) echo "- [pat_1]: cockpit-testmac (expires: ${STUB_EXPIRES:-2099-01-01})" ;;
esac'
  stub security 'echo faux-token-de-test'
  stub launchctl 'exit 0'
}

@test "doctor vert quand tout est en place" {
  run "$COCKPIT" doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"❌"* ]]
  [[ "$output" != *"⚠️"* ]]
}

@test "doctor signale un lien manquant" {
  rm "$HOME/.claude/skills/alpha"
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"alpha"* ]]
}

@test "doctor signale pass-cli absent" {
  rm "$STUBS/pass-cli"
  PATH="$STUBS:/usr/bin:/bin" run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"brew install proton-pass-cli"* ]]
}

@test "doctor avertit si la version diffère" {
  STUB_VERSION=2.6.0 run "$COCKPIT" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"⚠️"*"2.6.0"* ]]
}

@test "doctor avertit si le token agent expire dans moins de 30 jours" {
  STUB_EXPIRES=$(date -v+10d +%Y-%m-%d) run "$COCKPIT" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"⚠️"*"/cockpit renew"* ]]
}

@test "doctor signale un échec de synchronisation" {
  echo "2026-11-28T11:00:00 moteur ERREUR dépôt modifié" >> "$HOME/Library/Logs/cockpit/pull.log"
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"dépôt modifié"* ]]
}

@test "scan_secrets détecte un token Proton" {
  echo "TOKEN=pst""_abc123::cle" > "$COCKPIT_ROOT/fuite.env"
  git -C "$COCKPIT_ROOT" add fuite.env
  load_libs
  run scan_secrets "$COCKPIT_ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"fuite.env"* ]]
}

@test "scan_secrets ignore les références pass://" {
  echo "TOKEN=pass://Cockpit/demo/token" > "$COCKPIT_ROOT/ok.env"
  git -C "$COCKPIT_ROOT" add ok.env
  load_libs
  run scan_secrets "$COCKPIT_ROOT"
  [ "$status" -eq 0 ]
}

@test "doctor n'appelle pas Proton depuis le bac à sable de Codex" {
  stub pass-cli 'echo "pass-cli $*" >> "$STUB_LOG"'
  CODEX_SANDBOX=seatbelt run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"bac à sable"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "le nom de la machine est trouvé sans /usr/sbin dans le PATH" {
  unset COCKPIT_MACHINE
  load_libs
  PATH="/usr/bin:/bin" run cockpit_machine
  [ "$status" -eq 0 ]
  [ -n "$output" ]
  [[ "$output" != *"not found"* ]]
}

@test "un nom de machine introuvable arrête au lieu de créer « cockpit- »" {
  unset COCKPIT_MACHINE
  stub scutil 'exit 1'
  run_strict agent_name
  [ "$status" -ne 0 ]
  [[ "$output" != "cockpit-" ]]
  [[ "$output" == *"nom de cette machine"* ]]
}

@test "doctor avertit si la dernière synchronisation date de plus de 24 h" {
  printf '2026-01-02T10:00:00 moteur OK abc1234\n%s profil OK def5678\n' "$(date +%Y-%m-%dT%H:%M:%S)" \
    > "$HOME/Library/Logs/cockpit/pull.log"
  run "$COCKPIT" doctor
  [[ "$output" == *"⚠️"*"Moteur"*"24 h"* ]]
}

@test "doctor signale deux éléments Proton de même nom" {
  STUB_DUP=a run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"même nom"*"a"* ]]
}

@test "doctor sans profil : rouge, renvoie vers cockpit setup, sans appeler Proton" {
  rm -rf "$COCKPIT_ROOT/profile"
  stub pass-cli 'echo "pass-cli $*" >> "$STUB_LOG"'
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"cockpit setup"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "doctor avec un cockpit.json invalide : rouge et message clair" {
  echo '{"provider":' > "$COCKPIT_ROOT/profile/cockpit.json"
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"cockpit.json"* ]]
  [[ "$output" != *"jq:"* ]]
}

# --- synchronisation par dépôt -------------------------------------------------------

@test "doctor lit la dernière ligne de chaque libellé" {
  now="$(date +%Y-%m-%dT%H:%M:%S)"
  printf '%s profil ERREUR historique divergé\n%s moteur OK abc1234\n' "$now" "$now" \
    > "$HOME/Library/Logs/cockpit/pull.log"
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"Profil"*"historique divergé"* ]]
  [[ "$output" == *"✅"*"Moteur"* ]]
}

@test "doctor avertit si le profil n'a jamais été synchronisé" {
  echo "$(date +%Y-%m-%dT%H:%M:%S) moteur OK abc1234" > "$HOME/Library/Logs/cockpit/pull.log"
  run "$COCKPIT" doctor
  [[ "$output" == *"⚠️"*"Profil"*"aucune synchronisation"* ]]
}

@test "doctor signale les changements locaux du moteur et du profil" {
  echo "x" >> "$COCKPIT_ROOT/AGENTS.md"
  echo "y" >> "$P/instructions.md"
  run "$COCKPIT" doctor
  [[ "$output" == *"⚠️"*"Moteur"*"sync --moteur"* ]]
  [[ "$output" == *"⚠️"*"Profil"*"cockpit sync"* ]]
}

# --- sauvegarde -----------------------------------------------------------------

@test "doctor rouge si le profil n'a pas de distant" {
  git -C "$P" remote remove origin
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"sans dépôt distant"*"rien n'est sauvegardé hors de cette machine"* ]]
}

@test "doctor rouge si le profil est hors de git" {
  rm -rf "$P/.git"
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"rien n'est sauvegardé"* ]]
}

@test "doctor rouge si un commit du profil n'est pas poussé depuis plus de 7 jours" {
  echo "ancien" >> "$P/instructions.md"
  old="$(date -v-8d +%s) +0100"
  GIT_COMMITTER_DATE="$old" GIT_AUTHOR_DATE="$old" \
    git -C "$P" -c user.email=t@t -c user.name=t commit -qam ancien
  echo "récent" >> "$P/instructions.md"
  git -C "$P" -c user.email=t@t -c user.name=t commit -qam récent
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"7 jours"* ]]
}

@test "un commit récent du profil non poussé n'est qu'un avertissement" {
  echo "récent" >> "$P/instructions.md"
  git -C "$P" -c user.email=t@t -c user.name=t commit -qam récent
  run "$COCKPIT" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"⚠️"*"Profil"*"non publiés"* ]]
}

@test "fournisseur sans copie hors de cette machine : avertissement, renvoi à doctor --secrets" {
  load_libs
  provider_capabilities() { printf 'masks_output=non\naudit_log=non\nmulti_machine=non\n'; }
  run _check_backup
  [ "$status" -eq 0 ]
  [[ "$output" == *"⚠️"*"que sur cette machine"*"solution de départ"*"cockpit doctor --secrets"* ]]
  [[ "$output" != *"❌"* ]]
}

@test "fournisseur multi-machine : pas d'avertissement de sauvegarde des secrets" {
  load_libs
  provider_capabilities() { printf 'masks_output=oui\naudit_log=oui\nmulti_machine=oui\n'; }
  run _check_backup
  [ "$status" -eq 0 ]
  [[ "$output" != *"⚠️"* ]]
}

@test "doctor --secrets liste élément/champ par service sans valeur" {
  printf '# Bexio\nBEXIO_TOKEN=cockpit://bexio/token\n\nBEXIO_ID=cockpit://bexio/client_id\n' > "$P/secrets/bexio.env"
  printf 'NOTION_TOKEN=cockpit://notion/token\n' > "$P/secrets/notion.env"
  printf 'FUITE=valeur-en-clair-42\n' > "$P/secrets/casse.env"
  stub pass-cli 'echo "pass-cli $*" >> "$STUB_LOG"'
  run "$COCKPIT" doctor --secrets
  [ "$status" -eq 0 ]
  [[ "$output" == *"bexio"*"bexio/token"*"bexio/client_id"* ]]
  [[ "$output" == *"notion"*"notion/token"* ]]
  [[ "$output" == *"casse"* ]]
  [[ "$output" != *"valeur-en-clair-42"* ]]
  [[ "$output" != *"=cockpit://"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "doctor --secrets sans profil : code 3, renvoie vers cockpit setup" {
  rm -rf "$P"
  run "$COCKPIT" doctor --secrets
  [ "$status" -eq 3 ]
  [[ "$output" == *"cockpit setup"* ]]
}

# --- scan des secrets ------------------------------------------------------------

@test "scan détecte un jeton 1Password ops_eyJ…" {
  echo "OP_SERVICE_ACCOUNT_TOKEN=ops_""eyJzaWduSW5BZGRyZXNzIjoibXkuMXBhc3N3b3JkLmNvbSJ9" > "$COCKPIT_ROOT/fuite.env"
  git -C "$COCKPIT_ROOT" add fuite.env
  load_libs
  run scan_secrets "$COCKPIT_ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"fuite.env"* ]]
  git -C "$COCKPIT_ROOT" -c user.email=t@t -c user.name=t commit -qm fuite
  run scan_outgoing "$COCKPIT_ROOT" HEAD~1..HEAD
  [ "$status" -eq 1 ]
  [[ "$output" == *"fuite.env"* ]]
}

@test "scan détecte un jeton Bitwarden 0.<uuid>.…" {
  uuid="0"".0f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b"
  echo "BWS_ACCESS_TOKEN=${uuid}.c2VjcmV0:YWJjZGVm" > "$COCKPIT_ROOT/fuite.env"
  git -C "$COCKPIT_ROOT" add fuite.env
  load_libs
  run scan_secrets "$COCKPIT_ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"fuite.env"* ]]
  git -C "$COCKPIT_ROOT" -c user.email=t@t -c user.name=t commit -qm fuite
  run scan_outgoing "$COCKPIT_ROOT" HEAD~1..HEAD
  [ "$status" -eq 1 ]
  [[ "$output" == *"fuite.env"* ]]
}

@test "scan_secret_envs : liste les fichiers avec une valeur, jamais la valeur" {
  printf '# ok\n\nA=cockpit://demo/a\n' > "$P/secrets/bon.env"
  printf 'A=cockpit://demo/a\nB=valeur-en-clair-42\n' > "$P/secrets/mauvais.env"
  printf 'A=pass://Cockpit/demo/a\n' > "$P/secrets/ancien.env"
  load_libs
  run scan_secret_envs "$P"
  [ "$status" -eq 1 ]
  [[ "$output" == *"secrets/mauvais.env"* ]]
  [[ "$output" == *"secrets/ancien.env"* ]]
  [[ "$output" != *"bon.env"* ]]
  [[ "$output" != *"valeur-en-clair-42"* ]]
  rm "$P/secrets/mauvais.env" "$P/secrets/ancien.env"
  run scan_secret_envs "$P"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "doctor signale une valeur en clair dans profile/secrets" {
  printf 'B=valeur-en-clair-42\n' > "$P/secrets/demo.env"
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"secrets/demo.env"* ]]
  [[ "$output" != *"valeur-en-clair-42"* ]]
}

@test "doctor signale un secret commité dans le profil" {
  echo "TOKEN=pst""_abc123::cle" > "$P/fuite.env"
  git -C "$P" add fuite.env
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"fuite.env"* ]]
}

@test "doctor : COCKPIT_SKIP_LAUNCHD sans tâche, avertissement et pas de ligne rouge" {
  stub launchctl 'exit 1'
  COCKPIT_SKIP_LAUNCHD=1 run "$COCKPIT" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"⚠️"*"COCKPIT_SKIP_LAUNCHD"* ]]
  [[ "$output" != *"❌"* ]]
}

@test "doctor : COCKPIT_SKIP_LAUNCHD, la tâche d'un autre HOME n'est pas prise pour celle de l'essai" {
  # launchd ne connaît pas le HOME : la tâche chargée est celle de la vraie installation.
  stub launchctl 'exit 0'
  COCKPIT_SKIP_LAUNCHD=1 run "$COCKPIT" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"⚠️"*"Synchronisation horaire non installée (COCKPIT_SKIP_LAUNCHD)"* ]]
  [[ "$output" != *"✅ Synchronisation horaire (launchd)"* ]]
}

@test "doctor : sans COCKPIT_SKIP_LAUNCHD, tâche absente reste rouge" {
  stub launchctl 'exit 1'
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"❌"*"ch.cockpit.pull"* ]]
}

@test "doctor : un fichier machines/ d'un appareil jamais lié est signalé, code inchangé" {
  mkdir -p "$P/machines"
  printf '# Local\n' > "$P/machines/fantome.md"
  run "$COCKPIT" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"⚠️"*"fantome"* ]]
}

@test "doctor : machines/ d'un appareil connu, pas d'avertissement" {
  mkdir -p "$P/machines"
  printf '# Local\n' > "$P/machines/testmac.md"
  git -C "$P" add -A
  git -C "$P" -c user.email=t@t -c user.name=t commit -qm m
  git -C "$P" push -q origin main
  run "$COCKPIT" doctor
  [[ "$output" != *"machines/"* ]]
  [[ "$output" != *"appareil"* ]]
}

@test "doctor : fournisseur trousseau et deux appareils, avertissement une seule machine" {
  jq '.provider.type = "keychain"' "$P/cockpit.json" > "$BATS_TEST_TMPDIR/j"
  mv "$BATS_TEST_TMPDIR/j" "$P/cockpit.json"
  : > "$P/machines/autre.connu"
  stub security 'exit 44'
  run "$COCKPIT" doctor
  [[ "$output" == *"le trousseau ne sert qu'une seule machine"* ]]
  rm "$P/machines/autre.connu"
  run "$COCKPIT" doctor
  [[ "$output" != *"le trousseau ne sert qu'une seule machine"* ]]
}

# Remplace les liens d'instructions par de vrais fichiers, puis relance link.
instructions_perso() {
  rm -f "$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md"
  printf 'a\nb\nc\n' > "$HOME/.claude/CLAUDE.md"
  printf 'token = abcdefgh1234\n' > "$HOME/.codex/AGENTS.md"
  "$COCKPIT" link >/dev/null 2>&1
}

@test "doctor avertit des instructions précédentes non reprises, une fois par contenu" {
  instructions_perso
  run "$COCKPIT" doctor
  [[ "$output" == *"Instructions précédentes non reprises"*"/cockpit onboard"* ]]
  printf '%s\n' "$output" | grep -qE '^ +.*/claude/CLAUDE.md$'
  printf '%s\n' "$output" | grep -qE '^ +.*/codex/AGENTS.md$'
  [[ "$output" != *abcdefgh1234* ]]
  [ "$(printf '%s\n' "$output" | grep -o 'cockpit-backup' | wc -l | tr -d ' ')" = "2" ]
}

@test "doctor se tait une fois les sauvegardes dans instructions_reprises" {
  instructions_perso
  jq --arg a "$(ls "$HOME"/.cockpit-backup/*/claude/CLAUDE.md)" --arg b "$(ls "$HOME"/.cockpit-backup/*/codex/AGENTS.md)" \
    '.instructions_reprises = [$a, $b]' "$P/cockpit.json" > "$P/cockpit.json.tmp"
  mv "$P/cockpit.json.tmp" "$P/cockpit.json"
  # Une copie d'instantané au même contenu existe et n'est pas signalée.
  ls "$HOME"/.cockpit-backup/*/fichiers"$HOME"/.claude/CLAUDE.md
  run "$COCKPIT" doctor
  [[ "$output" != *"Instructions précédentes"* ]]
}

@test "doctor ne signale rien pour des instructions déjà liées à Cockpit" {
  run "$COCKPIT" doctor
  [[ "$output" != *"Instructions précédentes"* ]]
}

@test "doctor accepte un fichier que .gitattributes veut en CRLF" {
  printf '*.ps1 text eol=crlf\n' > "$P/.gitattributes"
  printf 'Write-Output a\n' > "$P/a.ps1"
  git -C "$P" add -A
  git -C "$P" -c user.email=t@t -c user.name=t commit -qm ps1 2>/dev/null
  rm "$P/a.ps1" && git -C "$P" checkout -q -- a.ps1
  grep -q $'\r' "$P/a.ps1"
  run "$COCKPIT" doctor
  [[ "$output" != *"fins de ligne Windows"* ]]
}

@test "doctor signale des fins de ligne Windows dans le profil" {
  printf 'echo a\r\n' > "$P/skills/x.sh"
  git -C "$P" add -A
  git -C "$P" -c user.email=t@t -c user.name=t -c core.autocrlf=false commit -qm crlf
  run "$COCKPIT" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"fins de ligne Windows"* ]]
}
