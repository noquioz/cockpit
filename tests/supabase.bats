#!/usr/bin/env bats
load helpers

S="$REPO/catalog/supabase/scripts/supabase.sh"

setup() {
  setup_sandbox
  export SUPABASE_ACCESS_TOKEN="jeton-supabase"
  # Binaire déjà « installé » à la version fixée.
  BIN="$HOME/Library/Application Support/cockpit/supabase-cli/3.4.0"
  mkdir -p "$BIN"
  fake_cli 'echo "argv: $* | token=${SUPABASE_ACCESS_TOKEN:+present}" >> "$STUB_LOG"'
}

fake_cli() { printf '#!/usr/bin/env bash\n%s\n' "$1" > "$BIN/supabase"; chmod +x "$BIN/supabase"; }

@test "supabase : transmet la commande au CLI, token par l'environnement" {
  run "$S" projects list
  [ "$status" -eq 0 ]
  grep -q "^argv: projects list | token=present" "$STUB_LOG"
  ! grep -q jeton "$STUB_LOG" || false
}

@test "supabase : sans token, renvoie vers with-secrets" {
  unset SUPABASE_ACCESS_TOKEN
  run "$S" projects list
  [ "$status" -eq 3 ]
  [[ "$output" == *"with-secrets supabase"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "supabase : refuse login, logout, --debug et --token, même précédés d'options" {
  for args in "login" "logout" "--yes login" "projects list --debug" "login --token x" "projects list --token=x"; do
    run "$S" $args
    [ "$status" -eq 2 ] || { echo "accepté : $args"; return 1; }
  done
  [ ! -s "$STUB_LOG" ]
}

@test "supabase : test.sh liste les projets" {
  run "$REPO/catalog/supabase/test.sh"
  [ "$status" -eq 0 ]
  grep -q "^argv: projects list" "$STUB_LOG"
}


# « --profile » peut désigner une autre adresse d'API ; « --log-level debug » peut afficher le token.
@test "supabase : refuse --profile et --log-level, ignore un profil hérité" {
  for args in "projects list --profile autre" "projects list --profile=autre" "--log-level debug projects list" "projects list --log-level=all"; do
    run "$S" $args
    [ "$status" -eq 2 ] || { echo "accepté : $args"; return 1; }
  done
  [ ! -s "$STUB_LOG" ]
  fake_cli 'echo "profil=${SUPABASE_PROFILE:-aucun}" >> "$STUB_LOG"'
  SUPABASE_PROFILE=autre run "$S" projects list
  grep -qx "profil=aucun" "$STUB_LOG"
}

@test "supabase : refuse les commandes qui affichent les secrets d'un projet" {
  for args in "projects api-keys --project-ref x" "--yes projects api-keys" "secrets list" "secrets --project-ref x list" "branches get main" "branches --project-ref x get main"; do
    run "$S" $args
    [ "$status" -eq 2 ] || { echo "accepté : $args"; return 1; }
  done
  [ ! -s "$STUB_LOG" ]
  for args in "secrets set A=b" "functions list" "branches list"; do
    run "$S" $args
    [ "$status" -eq 0 ] || { echo "refusé : $args"; return 1; }
  done
}

@test "supabase : installe la version fixée sans montrer le token à curl, refuse une empreinte différente" {
  rm -rf "$BIN"
  stub curl 'echo "curl token=${SUPABASE_ACCESS_TOKEN:+present} $*" >> "$STUB_LOG"; while [ $# -gt 0 ]; do [ "$1" = -o ] && echo pas-la-bonne-archive > "$2"; shift; done'
  run "$S" projects list
  [ "$status" -ne 0 ]
  [[ "$output" == *"empreinte"* ]]
  grep -q "^curl token= .*/v3.4.0/supabase_3.4.0_darwin_" "$STUB_LOG"
  [ ! -e "$BIN/supabase" ]
}

@test "supabase : aucun nom propre à l'utilisateur" {
  assert_no_personal_data "$REPO/catalog/supabase"
}

@test "supabase windows : archive Windows à la version fixée, empreinte vérifiée" {
  use_os windows
  stub curl 'echo "curl $*" >> "$STUB_LOG"; while [ $# -gt 0 ]; do [ "$1" = -o ] && echo pas-la-bonne-archive > "$2"; shift; done'
  stub uname 'case "$1" in -m) echo x86_64 ;; *) echo MINGW64 ;; esac'
  run "$S" projects list
  [ "$status" -ne 0 ]
  [[ "$output" == *"empreinte"* ]]
  grep -q "/v3.4.0/supabase_3.4.0_windows_amd64.tar.gz" "$STUB_LOG"
  [ ! -e "$LOCALAPPDATA/cockpit/supabase-cli/3.4.0/supabase.exe" ]
}
