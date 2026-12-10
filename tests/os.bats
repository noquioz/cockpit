#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
}

# os_eval <code> : charge common.sh dans un bash neuf, puis évalue le code.
os_eval() {
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; eval "$1"' "$REPO" "$1"
}

@test "windows : jq produit des lignes Unix pour les boucles Bash" {
  use_os windows
  stub jq 'if [ "$1" = --binary ]; then printf "alpha\nbeta\n"; else printf "alpha\r\nbeta\r\n"; fi'
  os_eval 'jq -r ".skills[]"'
  [ "$status" -eq 0 ]
  [ "$output" = $'alpha\nbeta' ]
}

@test "macos : jq conserve ses arguments" {
  stub jq 'printf "%s\n" "$@"'
  os_eval 'jq -r ".skills[]"'
  [ "$status" -eq 0 ]
  [ "$output" = $'-r\n.skills[]' ]
}

@test "détection : Darwin donne macos et les dossiers de ~/Library" {
  unset COCKPIT_OS
  stub uname 'echo Darwin'
  os_eval 'printf "%s|%s|%s\n" "$(os_name)" "$COCKPIT_STATE_DIR" "$LOG_DIR"'
  [ "$status" -eq 0 ]
  [ "$output" = "macos|$HOME/Library/Application Support/cockpit|$HOME/Library/Logs/cockpit" ]
}

@test "détection : MINGW donne windows" {
  unset COCKPIT_OS
  stub uname 'echo MINGW64_NT-10.0-26100'
  export LOCALAPPDATA="$BATS_TEST_TMPDIR/AppData/Local"
  stub cygpath 'printf "%s\n" "$2"'
  os_eval 'os_name'
  [ "$status" -eq 0 ]
  [ "$output" = windows ]
}

@test "détection : système inconnu refusé avec un message clair" {
  unset COCKPIT_OS
  stub uname 'echo Linux'
  os_eval 'os_name'
  [ "$status" -eq 1 ]
  [[ "$output" == *"Système non pris en charge"* ]]
}

@test "COCKPIT_OS invalide refusé" {
  export COCKPIT_OS=amiga
  os_eval 'os_name'
  [ "$status" -eq 1 ]
  [[ "$output" == *"Système non pris en charge"* ]]
}

@test "windows : dossiers sous LOCALAPPDATA et nom de machine en minuscules" {
  use_os windows
  unset COCKPIT_MACHINE
  os_eval 'printf "%s|%s|%s\n" "$COCKPIT_STATE_DIR" "$LOG_DIR" "$(cockpit_machine)"'
  [ "$status" -eq 0 ]
  [ "$output" = "$LOCALAPPDATA/cockpit|$LOCALAPPDATA/cockpit/logs|desktop-ab12cd" ]
}

@test "windows : nom de machine absent, code 1 et message" {
  use_os windows
  unset COCKPIT_MACHINE COMPUTERNAME
  os_eval 'cockpit_machine'
  [ "$status" -eq 1 ]
  [[ "$output" == *"nom de cette machine"* ]]
}

@test "windows : LOCALAPPDATA absent refusé" {
  use_os windows
  unset LOCALAPPDATA
  os_eval 'true'
  [ "$status" -eq 1 ]
  [[ "$output" == *"LOCALAPPDATA"* ]]
}

@test "windows : os_path_win convertit par cygpath" {
  use_os windows
  os_eval 'os_path_win "/c/Users/a b/x"'
  [ "$status" -eq 0 ]
  [ "$output" = 'C:\fake\/c/Users/a b/x' ]
}

@test "windows : dossiers d'outils ajoutés au PATH s'ils existent" {
  use_os windows
  mkdir -p "$BATS_TEST_TMPDIR/outils"
  export COCKPIT_WIN_TOOL_PATH="$BATS_TEST_TMPDIR/outils:$BATS_TEST_TMPDIR/absent"
  os_eval 'printf "%s\n" "$PATH"'
  [[ "$output" == *":$BATS_TEST_TMPDIR/outils"* ]]
  [[ "$output" != *"absent"* ]]
}

# Commandes propres à un système : seulement dans lib/os/ (et les exceptions listées).
@test "isolement : aucune commande système hors de lib/os/" {
  local hits
  hits="$(cd "$REPO" && rg -n '\b(security|launchctl|scutil|osascript|schtasks|winget|powershell(\.exe)?)\b[ "-]|Library/' \
    lib bin skills/secrets/scripts --glob '!lib/os/**' \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' \
    | grep -vF -f "$BATS_TEST_DIRNAME/os-exceptions.txt" || true)"
  [ -z "$hits" ] || { printf '%s\n' "$hits"; return 1; }
}

@test "windows : os_git_tune coupe autocrlf et fileMode" {
  use_os windows
  git init -q "$BATS_TEST_TMPDIR/depot"
  git -C "$BATS_TEST_TMPDIR/depot" config core.autocrlf true
  os_eval "os_git_tune \"$BATS_TEST_TMPDIR/depot\""
  [ "$status" -eq 0 ]
  [ "$(git -C "$BATS_TEST_TMPDIR/depot" config core.autocrlf)" = false ]
  [ "$(git -C "$BATS_TEST_TMPDIR/depot" config core.fileMode)" = false ]
}

@test "windows : os_git_tune réécrit en LF un dépôt propre converti en CRLF" {
  use_os windows
  local d="$BATS_TEST_TMPDIR/depot"
  git init -q -b main "$d"
  printf 'echo a\necho b\n' > "$d/x.sh"
  git -C "$d" add -A && git -C "$d" -c user.email=t@t -c user.name=t commit -qm init
  git -C "$d" config core.autocrlf true
  rm "$d/x.sh"
  git -C "$d" checkout -q -- x.sh
  grep -q $'\r' "$d/x.sh"
  [ -z "$(git -C "$d" status --porcelain)" ]
  os_eval "os_git_tune \"$d\""
  [ "$status" -eq 0 ]
  ! grep -q $'\r' "$d/x.sh" || false
}

@test "windows : os_git_tune ne touche pas un dépôt avec des changements" {
  use_os windows
  local d="$BATS_TEST_TMPDIR/depot"
  git init -q -b main "$d"
  printf 'a\n' > "$d/x.sh"
  git -C "$d" add -A && git -C "$d" -c user.email=t@t -c user.name=t commit -qm init
  printf 'mien\r\n' > "$d/x.sh"
  os_eval "os_git_tune \"$d\""
  [ "$status" -eq 0 ]
  [ "$(cat "$d/x.sh")" = $'mien\r' ]
}

@test "macos : os_git_tune ne change rien" {
  git init -q "$BATS_TEST_TMPDIR/depot"
  os_eval "os_git_tune \"$BATS_TEST_TMPDIR/depot\""
  [ "$status" -eq 0 ]
  [ -z "$(git -C "$BATS_TEST_TMPDIR/depot" config core.fileMode | grep false || true)" ]
}

# depot_attr <dossier> : dépôt avec les .gitattributes du moteur, x.sh et a.ps1 commités.
depot_attr() {
  git init -q -b main "$1"
  cp "$REPO/.gitattributes" "$1/.gitattributes"
  printf 'echo a\n' > "$1/x.sh"
  printf 'Write-Output a\n' > "$1/a.ps1"
  git -C "$1" add -A && git -C "$1" -c user.email=t@t -c user.name=t commit -qm init 2>/dev/null
  rm "$1/a.ps1" && git -C "$1" checkout -q -- a.ps1
}

@test "macos : os_git_tune réécrit en LF un fichier normalisé mais extrait en CRLF" {
  local d="$BATS_TEST_TMPDIR/depot"
  depot_attr "$d"
  printf 'echo a\r\n' > "$d/x.sh"
  git -C "$d" diff --quiet -- x.sh 2>/dev/null
  os_eval "os_git_tune \"$d\""
  [ "$status" -eq 0 ]
  [ "$(cat "$d/x.sh")" = "echo a" ]
  grep -q $'\r' "$d/a.ps1"
}

@test "windows : os_git_tune laisse en CRLF un .ps1 que .gitattributes veut en CRLF" {
  use_os windows
  local d="$BATS_TEST_TMPDIR/depot"
  depot_attr "$d"
  grep -q $'\r' "$d/a.ps1"
  os_eval "os_git_tune \"$d\""
  [ "$status" -eq 0 ]
  grep -q $'\r' "$d/a.ps1"
  ! grep -qF 'non corrigées' <<<"$output" || false
}

@test "git_eol_refresh : après renormalisation, l'arbre de travail repasse en LF sans perdre l'index" {
  local d="$BATS_TEST_TMPDIR/depot"
  git init -q -b main "$d"
  printf 'echo a\r\n' > "$d/x.sh"
  git -C "$d" add -A && git -C "$d" -c user.email=t@t -c user.name=t -c core.autocrlf=false commit -qm crlf
  cp "$REPO/templates/profile/.gitattributes" "$d/.gitattributes"
  git -C "$d" add --renormalize . && git -C "$d" add .gitattributes
  os_eval "git_eol_refresh \"$d\""
  [ "$status" -eq 0 ]
  [ "$(cat "$d/x.sh")" = "echo a" ]
  git -C "$d" diff --cached --name-only | grep -qx x.sh
  [ -z "$(git -C "$d" ls-files --eol | awk '$2 == "w/crlf"')" ]
}

@test "le moteur et le modèle de profil imposent les fins de ligne Unix" {
  grep -qx '\* text=auto eol=lf' "$REPO/.gitattributes"
  cmp -s "$REPO/.gitattributes" "$REPO/templates/profile/.gitattributes"
}

@test "outils : sha256, base64 et dates identiques sur les deux systèmes simulés" {
  printf 'abc' > "$BATS_TEST_TMPDIR/f"
  os_eval "os_sha256 \"$BATS_TEST_TMPDIR/f\"; printf 'YWJj' | os_base64_decode; echo; os_epoch %Y-%m-%d 2026-12-10"
  [ "${lines[0]}" = ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad ]
  [ "${lines[1]}" = abc ]
  [ -n "${lines[2]}" ]
}

# Sous /bin/bash 3.2 et une locale UTF-8, [a-z] dans un motif glob suit l'ordre de collation et
# laisse passer les majuscules : les noms en minuscules se vérifient par une liste explicite.
@test "aucune plage [a-z] seule dans un motif glob de validation" {
  local hits
  hits="$(cd "$REPO" && rg -n '\[!a-z' bin lib skills catalog templates install.sh -g '!*.md' -g '!*.py' || true)"
  [ -z "$hits" ] || { printf '%s\n' "$hits"; return 1; }
}

@test "profile_gitattributes_ensure : n'indexe que les fichiers en CRLF, pas les autres changements" {
  local d="$COCKPIT_ROOT/profile"
  git init -q -b main "$d"
  printf 'a\n' > "$d/a.md"
  printf 'b\r\n' > "$d/b.md"
  git -C "$d" add -A && git -C "$d" -c user.email=t@t -c user.name=t -c core.autocrlf=false commit -qm init
  printf 'a modifié\n' > "$d/a.md"
  run bash -c 'set -euo pipefail; . "$0/lib/common.sh"; for f in "$0"/lib/*.sh; do . "$f"; done; profile_gitattributes_ensure' "$REPO"
  [ "$status" -eq 0 ]
  [ "$(git -C "$d" diff --cached --name-only | sort | tr '\n' ' ')" = ".gitattributes b.md " ]
}
