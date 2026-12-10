#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  use_os windows
  add_skill alpha
  echo "/profile/" > "$COCKPIT_ROOT/.gitignore"
  add_profile
  init_git_root
  init_git_profile
  stub claude 'exit 0'
  stub schtasks 'echo "schtasks $*" >> "$STUB_LOG"'
  stub_powershell
  STATE="$LOCALAPPDATA/cockpit"
  B="$HOME/.cockpit-backup"
  "$COCKPIT" link >/dev/null 2>&1
  mkdir -p "$STATE"
  printf 'avant\r\n' > "$STATE/pull.vbs"
  : > "$STUB_LOG"
  oublier_instantanes
}

@test "windows : instantané marqué os windows, dernier pointe vers lui" {
  run "$COCKPIT" backup
  [ "$status" -eq 0 ]
  [ "$(jq -r .os "$B/dernier/manifest.json")" = windows ]
  [ -f "$B/dernier/restaurer.sh" ]
  grep -qx 'OS=windows' "$B/dernier/restaurer.sh"
}

@test "windows : sauvegarde, link et restauration sans mkdir -m" {
  export REAL_MKDIR="$(command -v mkdir)"
  stub mkdir 'for arg in "$@"; do [ "$arg" != -m ] || exit 1; done; exec "$REAL_MKDIR" "$@"'
  run "$COCKPIT" backup
  [ "$status" -eq 0 ]
  saved="$B/dernier/restaurer.sh"
  printf '# modifié\n' >> "$COCKPIT_ROOT/instructions/base.md"
  run "$COCKPIT" link
  [ "$status" -eq 0 ]
  run bash "$saved" --oui
  [ "$status" -eq 0 ]
}

@test "windows : le lanceur de la tâche n'est capturé qu'une fois" {
  "$COCKPIT" backup >/dev/null 2>&1
  [ "$(jq '[.chemins[] | select(.chemin | endswith("pull.vbs"))] | length' "$B/dernier/manifest.json")" -eq 1 ]
}

@test "windows : restore remet le lanceur et recrée la tâche planifiée" {
  "$COCKPIT" backup >/dev/null 2>&1
  printf 'apres\r\n' > "$STATE/pull.vbs"
  run "$COCKPIT" restore --oui
  [ "$status" -eq 0 ]
  [ "$(cat "$STATE/pull.vbs")" = $'avant\r' ]
  grep -qE 'schtasks /+Create /+F /+SC HOURLY' "$STUB_LOG"
  ! grep -q launchctl "$STUB_LOG" || false
}

@test "instantané Windows refusé sous macOS, rien de modifié" {
  "$COCKPIT" backup >/dev/null 2>&1
  printf 'apres\r\n' > "$STATE/pull.vbs"
  COCKPIT_OS=macos run bash "$B/dernier/restaurer.sh" --oui
  [ "$status" -eq 1 ]
  [[ "$output" == *"pris sous windows"* ]]
  [ "$(cat "$STATE/pull.vbs")" = $'apres\r' ]
}

@test "windows : uninstall retire la tâche, les lanceurs et l'entrée du PATH" {
  mkdir -p "$STATE/bin"
  : > "$STATE/bin/cockpit.cmd"
  run "$COCKPIT" uninstall --oui
  [ "$status" -eq 0 ]
  grep -qE 'schtasks /+Delete' "$STUB_LOG"
  grep -q "path.ps1 remove" "$STUB_LOG"
  [ ! -e "$STATE/bin/cockpit.cmd" ]
}
