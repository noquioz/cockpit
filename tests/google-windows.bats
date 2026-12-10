#!/usr/bin/env bats
load helpers

G="$REPO/catalog/google/scripts/google.sh"
SETUP="$REPO/catalog/google/scripts/setup.sh"
B="$REPO/catalog/google/scripts/brouillon.sh"

setup() {
  setup_sandbox
  use_os windows
  export APPDATA="$BATS_TEST_TMPDIR/AppData/Roaming"
  mkdir -p "$APPDATA"
  unset COCKPIT_PROFILE
  add_profile
  f="$COCKPIT_ROOT/profile/cockpit.json"
  jq '.services.google = {"comptes":["pro","famille"],"principal":"pro"}' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  stub gwscli 'echo "gwscli $* | home=$HOME | appdata=$APPDATA" >> "$STUB_LOG"
case "$1 ${2:-}" in
  "auth status") echo "No logged in user found." ;;
  "auth setup") cat > /dev/null ;;
  *) echo "{\"labels\":[]}" ;;
esac'
}

@test "windows : compte principal, HOME et APPDATA inchangés" {
  run "$G" pro gmail list_labels
  [ "$status" -eq 0 ]
  grep -qxF "gwscli gmail list_labels | home=$HOME | appdata=$APPDATA" "$STUB_LOG"
}

@test "windows : autre compte isolé par APPDATA (que lit gwscli.exe), HOME inchangé" {
  run "$G" famille gmail list_labels
  [ "$status" -eq 0 ]
  grep -qF "home=$HOME | appdata=C:\\fake\\$APPDATA/cockpit/google-famille" "$STUB_LOG"
  [ -d "$APPDATA/cockpit/google-famille" ]
  [ ! -e "$HOME/Library" ]
}

@test "windows : gwscli.exe de ~/.local/bin trouvé hors du PATH" {
  mkdir -p "$HOME/.local/bin"
  mv "$STUBS/gwscli" "$HOME/.local/bin/gwscli.exe"
  run "$G" pro gmail list_labels
  [ "$status" -eq 0 ]
  grep -q "^gwscli gmail list_labels" "$STUB_LOG"
}

@test "windows : setup.sh refuse un gwscli.exe qui n'est pas signé par Google" {
  rm "$STUBS/gwscli"
  stub curl 'while [ $# -gt 0 ]; do [ "$1" = -o ] && echo binaire > "$2"; shift; done'
  stub powershell.exe 'echo "powershell $*" >> "$STUB_LOG"; printf "Quelqu un\r\n"'
  stub py 'exit 0'
  GOOGLE_CLIENT_ID=a GOOGLE_CLIENT_SECRET=b run "$SETUP" pro
  [ "$status" -eq 1 ]
  [[ "$output" == *"pas signé par Google"* ]]
  grep -q "signataire.ps1" "$STUB_LOG"
  [ ! -e "$HOME/.local/bin/gwscli.exe" ]
}

@test "windows : setup.sh installe le gwscli.exe signé par Google puis configure le client" {
  rm "$STUBS/gwscli"
  stub curl 'while [ $# -gt 0 ]; do if [ "$1" = -o ]; then printf "#!/usr/bin/env bash\necho \"gwscli \$*\" >> \"\$STUB_LOG\"\n[ \"\$1 \${2:-}\" != \"auth setup\" ] || cat > /dev/null\n" > "$2"; fi; shift; done'
  stub powershell.exe 'printf "Google LLC\r\n"'
  stub py 'exit 0'
  GOOGLE_CLIENT_ID=a GOOGLE_CLIENT_SECRET=b run "$SETUP" famille
  [ "$status" -eq 0 ]
  [ -x "$HOME/.local/bin/gwscli.exe" ]
  grep -q '^gwscli auth setup --oauth_client_file=C:\\fake\\' "$STUB_LOG"
}

@test "windows : brouillon.sh prend le lanceur py, jamais l'alias du Microsoft Store" {
  stub py 'exit 0'
  run "$B" --python
  [ "$status" -eq 0 ]
  [ "$output" = "py -3" ]
}

@test "windows : sans APPDATA, un compte isolé est refusé au lieu d'écrire à la racine" {
  unset APPDATA
  run "$G" famille gmail list_labels
  [ "$status" -ne 0 ]
  [[ "$output" == *"APPDATA absent"* ]]
  [ ! -s "$STUB_LOG" ]
  [ ! -e /cockpit ]
}
