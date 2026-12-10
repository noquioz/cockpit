#!/usr/bin/env bats
load helpers

WS="$REPO/skills/secrets/scripts/with-secrets"

setup() {
  setup_sandbox
  add_profile
  mkdir -p "$COCKPIT_ROOT/profile/secrets"
  echo 'DEMO_TOKEN=cockpit://demo-test/token' > "$COCKPIT_ROOT/profile/secrets/demo.env"
  RUN_DIR="$HOME/Library/Application Support/cockpit/run"
  # pass-cli factice : journalise ses arguments et l'environnement utile.
  stub pass-cli '
echo "pass-cli $* | reason=${PROTON_PASS_AGENT_REASON:-} | session=${PROTON_PASS_SESSION_DIR:-} | pat=${PROTON_PASS_PERSONAL_ACCESS_TOKEN:+present} | telemetry=${PROTON_PASS_DISABLE_TELEMETRY:-}" >> "$STUB_LOG"
case "$1" in
  info)  exit "${STUB_INFO_STATUS:-0}" ;;
  logout) rm -f "$BATS_TEST_TMPDIR/session-perimee"; exit 0 ;;
  login) [ -e "$BATS_TEST_TMPDIR/session-perimee" ] && { echo "Error: Already authenticated" >&2; exit 1; }
         exit "${STUB_LOGIN_STATUS:-0}" ;;
  run)   cp "$3" "$BATS_TEST_TMPDIR/env-recu"
         [ -z "${STUB_RUN_STATUS:-}" ] || exit "$STUB_RUN_STATUS"
         shift 4
         # Comme le vrai pass-cli : la commande tourne comme enfant, sans relais des signaux.
         [ -z "${STUB_RUN_NOEXEC:-}" ] || { "$@" & wait $!; exit $?; }
         exec "$@" ;;
esac'
  stub security '
[ "${STUB_NO_TOKEN:-}" = 1 ] && exit 44
echo "faux-token-de-test"'
}

@test "lit profile/secrets/<service>.env" {
  run "$WS" demo -- echo bonjour
  [ "$status" -eq 0 ]
  grep -qE "pass-cli run --env-file $RUN_DIR/[^ ]* -- env (-u [A-Za-z0-9_]+ )+echo bonjour \|" "$STUB_LOG"
  grep -q " -u PROTON_PASS_PERSONAL_ACCESS_TOKEN .*echo bonjour |" "$STUB_LOG"
  grep -q "telemetry=1" "$STUB_LOG"
  [ "$(cat "$BATS_TEST_TMPDIR/env-recu")" = "DEMO_TOKEN=pass://Cockpit/demo-test/token" ]
  [ -z "$(ls -A "$RUN_DIR")" ]
}

@test "traduit cockpit://x/y en pass://Cockpit/x/y" {
  printf '# commentaire\n\nX_Y=cockpit://x/y\nAUTRE=cockpit://demo-test/Champ_2\n' > "$COCKPIT_ROOT/profile/secrets/demo.env"
  run "$WS" demo -- true
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/env-recu")" = "$(printf 'X_Y=pass://Cockpit/x/y\nAUTRE=pass://Cockpit/demo-test/Champ_2')" ]
}

@test "refuse une ligne pass:// : code 2" {
  printf 'A=cockpit://x/y\nDEMO_TOKEN=pass://Cockpit/demo-test/token\n' > "$COCKPIT_ROOT/profile/secrets/demo.env"
  run "$WS" demo -- true
  [ "$status" -eq 2 ]
  [[ "$output" == *"ligne 2"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "refuse une valeur en clair sans l'afficher : code 2" {
  echo 'DEMO_TOKEN=valeur-en-clair-99' > "$COCKPIT_ROOT/profile/secrets/demo.env"
  run "$WS" demo -- true
  [ "$status" -eq 2 ]
  [[ "$output" != *valeur-en-clair-99* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "with-secrets sans profil : code 3" {
  rm -rf "$COCKPIT_ROOT/profile"
  run "$WS" demo -- true
  [ "$status" -eq 3 ]
  [[ "$output" == *"cockpit setup"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "with-secrets avec un cockpit.json invalide : code 3 et message clair" {
  echo '{"provider":' > "$COCKPIT_ROOT/profile/cockpit.json"
  run "$WS" demo -- true
  [ "$status" -eq 3 ]
  [[ "$output" == *"cockpit.json"* ]]
  [[ "$output" != *"jq:"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "nom de service invalide refusé : code 2" {
  run "$WS" ../demo -- true
  [ "$status" -eq 2 ]
  [ ! -s "$STUB_LOG" ]
}

@test "ne se reconnecte pas si la session est valide" {
  run "$WS" demo -- true
  [ "$status" -eq 0 ]
  ! grep -q "pass-cli login" "$STUB_LOG" || false
}

@test "se reconnecte si la session est expirée" {
  STUB_INFO_STATUS=1 run "$WS" demo -- true
  [ "$status" -eq 0 ]
  grep -q "pass-cli login .*pat=present" "$STUB_LOG"
}

@test "raison par défaut tronquée à 300 caractères" {
  long=$(printf 'x%.0s' $(seq 1 400))
  run "$WS" demo -- echo "$long"
  [ "$status" -eq 0 ]
  reason=$(grep "pass-cli run" "$STUB_LOG" | sed 's/.*reason=\([^|]*\) |.*/\1/')
  [ "${#reason}" -eq 300 ]
  [[ "$reason" == "demo: echo xxx"* ]]
}

@test "raison explicite" {
  run "$WS" demo --reason "Sauvegarde nocturne" -- true
  [ "$status" -eq 0 ]
  grep -q "pass-cli run .*reason=Sauvegarde nocturne |" "$STUB_LOG"
}

@test "propage le code de sortie" {
  STUB_RUN_STATUS=7 run "$WS" demo -- false
  [ "$status" -eq 7 ]
}

@test "service inconnu" {
  run "$WS" inconnu -- true
  [ "$status" -eq 5 ]
  [[ "$output" == *"profile/secrets/inconnu.env"* ]]
}

@test "token absent du trousseau" {
  STUB_INFO_STATUS=1 STUB_NO_TOKEN=1 run "$WS" demo -- true
  [ "$status" -eq 3 ]
  [[ "$output" == *"cockpit setup"* ]]
}

@test "connexion refusée" {
  STUB_INFO_STATUS=1 STUB_LOGIN_STATUS=1 run "$WS" demo -- true
  [ "$status" -eq 4 ]
  [[ "$output" == *"cockpit-testmac"* ]]
  [[ "$output" == *"/cockpit renew"* ]]
}

@test "with-secrets avec un HOME contenant un espace" {
  run "$WS" demo -- true
  [ "$status" -eq 0 ]
  grep -q "session=$HOME/Library/Application Support/cockpit/pass-session |" "$STUB_LOG"
}

@test "n'expose jamais --no-masking" {
  run "$WS" demo --no-masking -- true
  [ "$status" -eq 2 ]
  ! grep -q -- "--no-masking" "$STUB_LOG" || false
}

@test "fonctionne appelé via un lien de skill" {
  mkdir -p "$HOME/.claude/skills"
  ln -s "$REPO/skills/secrets" "$HOME/.claude/skills/secrets"
  # PATH réduit comme sous launchd ou un MCP : bash 3.2 du système, jq de /usr/bin.
  PATH="$STUBS:/usr/bin:/bin" run "$HOME/.claude/skills/secrets/scripts/with-secrets" demo -- true
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/env-recu")" = "DEMO_TOKEN=pass://Cockpit/demo-test/token" ]
}

@test "PATH : dossiers de Homebrew ajoutés s'ils existent et manquent, sans doublon" {
  local brew="$BATS_TEST_TMPDIR/brew bin" autre="$BATS_TEST_TMPDIR/autre"
  mkdir -p "$brew" "$autre"
  run env PATH="/usr/bin:/bin" COCKPIT_BREW_PATH="$brew:$BATS_TEST_TMPDIR/absent:$autre" \
    /bin/bash -c '. "$0/lib/common.sh"; printf "%s" "$PATH"' "$REPO"
  [ "$output" = "/usr/bin:/bin:$brew:$autre" ]
  run env PATH="$brew:/usr/bin:/bin" COCKPIT_BREW_PATH="$brew" \
    /bin/bash -c '. "$0/lib/common.sh"; printf "%s" "$PATH"' "$REPO"
  [ "$output" = "$brew:/usr/bin:/bin" ]
  # Valeur par défaut : Homebrew sur Apple Silicon, puis sur Intel.
  grep -qF 'COCKPIT_BREW_PATH-/opt/homebrew/bin:/usr/local/bin' "$REPO/lib/os/macos.sh"
}

@test "Homebrew hors du PATH (Mac neuf) : with-secrets et cockpit trouvent quand même ses outils" {
  local brew="$BATS_TEST_TMPDIR/homebrew/bin"
  mkdir -p "$brew"
  mv "$STUBS/pass-cli" "$brew/pass-cli"
  PATH="$STUBS:/usr/bin:/bin" run "$WS" demo -- true
  [ "$status" -ne 0 ]
  PATH="$STUBS:/usr/bin:/bin" COCKPIT_BREW_PATH="$brew" run "$WS" demo -- true
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/env-recu")" = "DEMO_TOKEN=pass://Cockpit/demo-test/token" ]
  printf 'valeur\n' > "$BATS_TEST_TMPDIR/saisie"
  PATH="$STUBS:/usr/bin:/bin" COCKPIT_BREW_PATH="$brew" run "$COCKPIT" secret demo-nouveau --file "$BATS_TEST_TMPDIR/saisie"
  [ "$status" -eq 0 ]
  grep -q "pass-cli item create" "$STUB_LOG"
}

@test "se reconnecte même si une session périmée subsiste" {
  touch "$BATS_TEST_TMPDIR/session-perimee"
  STUB_INFO_STATUS=1 run "$WS" demo -- true
  [ "$status" -eq 0 ]
  grep -q "pass-cli logout --force .*session=$HOME/Library/Application Support/cockpit/pass-session |" "$STUB_LOG"
}

@test "refuse de tourner dans le bac à sable de Codex sans toucher à Proton" {
  CODEX_SANDBOX=seatbelt run "$WS" demo -- true
  [ "$status" -eq 6 ]
  [[ "$output" == *"bac à sable"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "trousseau verrouillé : message distinct de « non initialisé »" {
  stub security 'exit 36'
  STUB_INFO_STATUS=1 run "$WS" demo -- true
  [ "$status" -eq 3 ]
  [[ "$output" == *"verrouillé"* ]]
  [[ "$output" != *"cockpit setup"* ]]
}

@test "attend la reconnexion d'un autre processus au lieu de la casser" {
  lock="$HOME/Library/Application Support/cockpit/pass-session.lock"
  mkdir -p "$lock"
  stub pass-cli 'echo "pass-cli $*" >> "$STUB_LOG"
case "$1" in info) [ -e "$BATS_TEST_TMPDIR/ouverte" ] ;; *) exit 0 ;; esac'
  ( sleep 1; touch "$BATS_TEST_TMPDIR/ouverte"; rmdir "$lock" ) &
  run "$WS" demo -- true
  wait
  [ "$status" -eq 0 ]
  ! grep -qE "pass-cli (login|logout)" "$STUB_LOG" || false
}

@test "ignore un verrou abandonné" {
  lock="$HOME/Library/Application Support/cockpit/pass-session.lock"
  mkdir -p "$lock"
  touch -t 202601010000 "$lock"
  STUB_INFO_STATUS=1 run "$WS" demo -- true
  [ "$status" -eq 0 ]
  grep -q "pass-cli login" "$STUB_LOG"
  [ ! -d "$lock" ]
}

@test "la commande reçoit l'entrée standard (serveur MCP stdio)" {
  run bash -c 'printf abc | "$0" demo -- cat' "$WS"
  [ "$status" -eq 0 ]
  [ "$output" = abc ]
  PATH="$STUBS:/usr/bin:/bin" run /bin/bash -c 'printf abc | "$0" demo -- cat' "$WS"
  [ "$status" -eq 0 ]
  [ "$output" = abc ]
}

@test "SIGTERM à with-secrets termine la commande enfant et efface le fichier temporaire" {
  "$WS" demo -- sh -c 'echo $$ > "$BATS_TEST_TMPDIR/enfant"; exec sleep 30' 3>&- &
  ws=$!
  for _ in $(seq 1 50); do [ -s "$BATS_TEST_TMPDIR/enfant" ] && break; sleep 0.1; done
  child="$(cat "$BATS_TEST_TMPDIR/enfant")"
  kill -0 "$child"
  kill -TERM "$ws"
  rc=0; wait "$ws" || rc=$?
  gone=0
  for _ in $(seq 1 20); do kill -0 "$child" 2>/dev/null || { gone=1; break; }; sleep 0.1; done
  [ "$gone" -eq 1 ] || { kill -9 "$child"; false; }
  [ "$rc" -eq 143 ]
  [ -z "$(ls -A "$RUN_DIR")" ]
}

@test "SIGTERM à with-secrets atteint la commande même si pass-cli ne relaie pas" {
  export STUB_RUN_NOEXEC=1
  "$WS" demo -- sh -c 'echo $$ > "$BATS_TEST_TMPDIR/enfant"; exec sleep 30' 3>&- &
  ws=$!
  for _ in $(seq 1 50); do [ -s "$BATS_TEST_TMPDIR/enfant" ] && break; sleep 0.1; done
  child="$(cat "$BATS_TEST_TMPDIR/enfant")"
  kill -0 "$child"
  kill -TERM "$ws"
  rc=0; wait "$ws" || rc=$?
  gone=0
  for _ in $(seq 1 20); do kill -0 "$child" 2>/dev/null || { gone=1; break; }; sleep 0.1; done
  [ "$gone" -eq 1 ] || { kill -9 "$child"; false; }
  [ "$rc" -ne 0 ]
  [ -z "$(ls -A "$RUN_DIR")" ]
}

@test "SIGHUP à with-secrets est relayé à la commande enfant" {
  "$WS" demo -- sh -c 'echo $$ > "$BATS_TEST_TMPDIR/enfant"; exec sleep 30' 3>&- &
  ws=$!
  for _ in $(seq 1 50); do [ -s "$BATS_TEST_TMPDIR/enfant" ] && break; sleep 0.1; done
  child="$(cat "$BATS_TEST_TMPDIR/enfant")"
  kill -HUP "$ws"
  rc=0; wait "$ws" || rc=$?
  gone=0
  for _ in $(seq 1 20); do kill -0 "$child" 2>/dev/null || { gone=1; break; }; sleep 0.1; done
  [ "$gone" -eq 1 ] || { kill -9 "$child"; false; }
  [ "$rc" -eq 129 ]
}
