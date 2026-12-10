#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  use_os windows
  add_profile
  stub winget 'echo "winget $*" >> "$STUB_LOG"'
  stub git 'echo "git $*" >> "$STUB_LOG"; [ "$1" = clone ] && mkdir -p "${@: -1}/bin" && : > "${@: -1}/bin/bats"; exit 0'
  stub powershell.exe 'echo "powershell $*" >> "$STUB_LOG"'
}

libs() {
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done; "$@"' "$REPO" "$@"
}

@test "windows : os_pkg_install passe par winget avec les identifiants exacts" {
  libs os_pkg_install jq rg fd gh pass-cli op
  [ "$status" -eq 0 ]
  for id in jqlang.jq BurntSushi.ripgrep.MSVC sharkdp.fd GitHub.cli Proton.ProtonPass.CLI AgileBits.1Password.CLI; do
    grep -q "winget install -e --id $id --accept-source-agreements --accept-package-agreements" "$STUB_LOG"
  done
}

@test "windows : bats cloné à une version épinglée et lancé par un lien" {
  libs os_pkg_install bats
  [ "$status" -eq 0 ]
  grep -q "git clone -q --depth 1 --branch v1.11.1 https://github.com/bats-core/bats-core" "$STUB_LOG"
  ! grep -q "winget" "$STUB_LOG" || false
}

@test "windows : outil inconnu refusé" {
  libs os_pkg_install truc
  [ "$status" -eq 2 ]
  [[ "$output" == *"truc"* ]]
}

@test "windows : winget absent, message clair" {
  rm "$STUBS/winget"
  PATH="$STUBS:/usr/bin:/bin" libs os_pkg_install jq
  [ "$status" -eq 1 ]
  [[ "$output" == *"winget"* ]]
}

@test "windows : os_pkg_hint donne la commande winget" {
  libs os_pkg_hint jq
  [ "$output" = "winget install -e --id jqlang.jq" ]
}

@test "macos : os_pkg_hint donne la commande brew" {
  export COCKPIT_OS=macos
  libs os_pkg_hint op
  [ "$output" = "brew install --cask 1password-cli" ]
}

@test "windows : lanceurs cockpit, cockpit-bash et with-secrets, dossier ajouté au PATH" {
  export COCKPIT_GIT_BASH='C:\Program Files\Git\bin\bash.exe'
  libs os_install_launchers
  [ "$status" -eq 0 ]
  local d="$LOCALAPPDATA/cockpit/bin"
  grep -qF '"C:\Program Files\Git\bin\bash.exe" "'"$COCKPIT_ROOT"'/bin/cockpit" %*' "$d/cockpit.cmd"
  grep -qF '"C:\Program Files\Git\bin\bash.exe" "'"$COCKPIT_ROOT"'/skills/secrets/scripts/with-secrets" %*' "$d/with-secrets.cmd"
  grep -qF '"C:\Program Files\Git\bin\bash.exe" -c %*' "$d/cockpit-bash.cmd"
  grep -q $'\r$' "$d/cockpit.cmd"
  grep -q "powershell.*path.ps1.* add " "$STUB_LOG"
}

@test "windows : lanceurs d'un chemin accentué lus en UTF-8 par cmd, page de code rendue" {
  export COCKPIT_GIT_BASH='C:\Program Files\Git\bin\bash.exe'
  export COCKPIT_ROOT="$BATS_TEST_TMPDIR/Jérôme/Cockpit"
  libs os_install_launchers
  [ "$status" -eq 0 ]
  local f="$LOCALAPPDATA/cockpit/bin/cockpit.cmd"
  grep -qF 'chcp 65001 >nul' "$f"
  grep -qF "$COCKPIT_ROOT/bin/cockpit" "$f"
  grep -qF 'chcp %_cp% >nul' "$f"
  grep -qF 'exit /b %_rc%' "$f"
  # La ligne accentuée vient après le passage en UTF-8.
  [ "$(grep -n 'chcp 65001' "$f" | cut -d: -f1)" -lt "$(grep -n 'Jérôme' "$f" | cut -d: -f1)" ]
  ! grep -qF chcp "$LOCALAPPDATA/cockpit/bin/cockpit-bash.cmd" || false
}

@test "macos : pas de lanceur" {
  export COCKPIT_OS=macos
  libs os_install_launchers
  [ "$status" -eq 0 ]
  [ ! -e "$LOCALAPPDATA/cockpit/bin" ]
}

@test "windows : pass-cli et op installés par winget s'ils manquent" {
  for t in proton onepassword; do
    add_profile "$t"
    : > "$STUB_LOG"
    PATH="$STUBS:/usr/bin:/bin" run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done; provider_load; provider_install' "$REPO"
  done
  grep -q "winget install -e --id AgileBits.1Password.CLI" "$STUB_LOG"
  ! grep -q brew "$STUB_LOG" || false
}

@test "windows : pass-cli installé par winget" {
  add_profile proton
  PATH="$STUBS:/usr/bin:/bin" run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done; provider_load; provider_install' "$REPO"
  grep -q "winget install -e --id Proton.ProtonPass.CLI" "$STUB_LOG"
}
