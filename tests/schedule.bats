#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  use_os windows
  add_profile
  stub schtasks 'echo "schtasks $*" >> "$STUB_LOG"; case "$*" in *Query*) exit "${STUB_QUERY:-0}" ;; esac'
  stub launchctl 'echo "launchctl $*" >> "$STUB_LOG"'
}

sched() {
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done; "$@"' "$REPO" "$@"
}

@test "windows : tâche horaire créée par schtasks, lanceur sans fenêtre" {
  sched install_schedule
  [ "$status" -eq 0 ]
  grep -qE 'schtasks /+Create /+F /+SC HOURLY /+TN Cockpit\\pull /+TR wscript.exe' "$STUB_LOG"
  local vbs="$LOCALAPPDATA/cockpit/pull.vbs"
  [ -f "$vbs" ]
  # UTF-16LE avec BOM : WSH lirait un .vbs sans BOM dans la page de code ANSI.
  [ "$(head -c 2 "$vbs" | od -An -tx1 | tr -d ' ')" = fffe ]
  tail -c +3 "$vbs" | iconv -f UTF-16LE -t UTF-8 > "$BATS_TEST_TMPDIR/vbs.txt"
  grep -qF "$COCKPIT_ROOT/bin/cockpit" "$BATS_TEST_TMPDIR/vbs.txt"
  grep -qF ", 0, False" "$BATS_TEST_TMPDIR/vbs.txt"
  grep -q $'\r$' "$BATS_TEST_TMPDIR/vbs.txt"
  ! grep -q launchctl "$STUB_LOG" || false
}

@test "windows : chemin accentué gardé intact dans le lanceur .vbs" {
  export COCKPIT_ROOT="$BATS_TEST_TMPDIR/Jérôme/Cockpit"
  mkdir -p "$COCKPIT_ROOT"
  sched install_schedule
  [ "$status" -eq 0 ]
  tail -c +3 "$LOCALAPPDATA/cockpit/pull.vbs" | iconv -f UTF-16LE -t UTF-8 | grep -qF "Jérôme/Cockpit/bin/cockpit"
}

@test "windows : « & » dans un chemin gardé tel quel dans le lanceur .vbs" {
  export COCKPIT_ROOT="$BATS_TEST_TMPDIR/a&b/Cockpit"
  mkdir -p "$COCKPIT_ROOT"
  sched install_schedule
  [ "$status" -eq 0 ]
  tail -c +3 "$LOCALAPPDATA/cockpit/pull.vbs" | iconv -f UTF-16LE -t UTF-8 | grep -qF "COCKPIT_ROOT='$COCKPIT_ROOT' '$COCKPIT_ROOT/bin/cockpit'"
}

@test "windows : chemin avec apostrophe refusé" {
  export COCKPIT_ROOT="$BATS_TEST_TMPDIR/l'autre"
  mkdir -p "$COCKPIT_ROOT"
  sched install_schedule
  [ "$status" -eq 1 ]
  [[ "$output" == *"apostrophe"* ]]
  ! grep -q Create "$STUB_LOG" || false
}

@test "windows : statut par schtasks /Query" {
  sched os_schedule_status
  [ "$status" -eq 0 ]
  STUB_QUERY=1 sched os_schedule_status
  [ "$status" -ne 0 ]
}

@test "windows : retrait de la tâche et du lanceur" {
  sched install_schedule
  sched os_schedule_remove
  [ "$status" -eq 0 ]
  grep -qE 'schtasks /+Delete /+F /+TN Cockpit\\pull' "$STUB_LOG"
  [ ! -e "$LOCALAPPDATA/cockpit/pull.vbs" ]
}

@test "COCKPIT_SKIP_SCHEDULE : rien n'est installé" {
  COCKPIT_SKIP_SCHEDULE=1 sched install_schedule
  [ "$status" -eq 0 ]
  [[ "$output" == *"non installée"* ]]
  ! grep -q schtasks "$STUB_LOG" || false
}

@test "doctor windows : tâche présente puis absente" {
  run "$COCKPIT" doctor
  [[ "$output" == *"Synchronisation horaire (Planificateur de tâches)"* ]]
  STUB_QUERY=1 run "$COCKPIT" doctor
  [[ "$output" == *"Tâche planifiée Cockpit\\pull absente"* ]]
}

@test "uninstall windows : retire la tâche planifiée" {
  run "$COCKPIT" uninstall --oui
  grep -qE 'schtasks /+Delete' "$STUB_LOG"
  ! grep -q launchctl "$STUB_LOG" || false
}
