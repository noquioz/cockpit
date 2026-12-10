#!/usr/bin/env bats
load helpers

N="$REPO/catalog/notion/scripts/notion.sh"

setup() {
  setup_sandbox
  export NOTION_API_TOKEN="jeton-notion-factice"
  unset NOTION_ENV NOTION_BASE_URL NOTION_API_BASE_URL NOTION_WORKSPACE_ID NOTION_WORKERS_CONFIG_FILE
  VDIR="$HOME/Library/Application Support/cockpit/ntn"
  export STUB_NTN="$STUBS/ntn-factice"
  cat > "$STUB_NTN" <<'NTN'
#!/bin/sh
echo "ntn $* | token=${NOTION_API_TOKEN:+present} keyring=${NOTION_KEYRING:-} home=${NOTION_HOME##*/} autres=${NOTION_ENV:-}${NOTION_BASE_URL:-}${NOTION_API_BASE_URL:-}${NOTION_WORKSPACE_ID:-}${NOTION_WORKERS_CONFIG_FILE:-}" >> "$STUB_LOG"
echo "entree=$(cat)" >> "$STUB_LOG"
NTN
  chmod +x "$STUB_NTN"
  stub curl 'echo "curl $* | token=${NOTION_API_TOKEN:+present}" >> "$STUB_LOG"
out=""; while [ $# -gt 0 ]; do [ "$1" = -o ] && out="$2"; shift; done
d="$(mktemp -d)"; mkdir "$d/ntn-aarch64-apple-darwin" "$d/ntn-x86_64-apple-darwin"
cp "$STUB_NTN" "$d/ntn-aarch64-apple-darwin/ntn"; cp "$STUB_NTN" "$d/ntn-x86_64-apple-darwin/ntn"
tar -czf "$out" -C "$d" .'
  stub codesign 'echo "codesign $*" >> "$STUB_LOG"'
}

@test "installe le CLI signé par Notion, sans montrer le jeton à l'installation" {
  run "$N" whoami
  [ "$status" -eq 0 ]
  grep -q "^curl .*https://ntn.dev/releases/v0.23.31/ntn-.*-apple-darwin.tar.gz | token=$" "$STUB_LOG"
  grep -q '^codesign --verify --strict -R=anchor apple generic and certificate leaf\[subject.OU\] = "LBQJ96FQ8D"' "$STUB_LOG"
  [ -x "$VDIR/v0.23.31/ntn" ]
}

@test "n'installe rien si la signature n'est pas celle de Notion" {
  stub codesign 'exit 3'
  run "$N" whoami
  [ "$status" -ne 0 ]
  [ ! -e "$VDIR/v0.23.31/ntn" ]
  ! grep -q "^ntn " "$STUB_LOG" || false
}

@test "appelle le CLI avec un dossier à part, sans trousseau ni adresse héritée" {
  export NOTION_ENV=local NOTION_BASE_URL=http://x NOTION_API_BASE_URL=http://y NOTION_WORKSPACE_ID=w NOTION_WORKERS_CONFIG_FILE=/tmp/w
  run "$N" pages get abc
  [ "$status" -eq 0 ]
  grep -qx "ntn pages get abc | token=present keyring=0 home=notion autres=" "$STUB_LOG"
}

@test "sans jeton, renvoie vers with-secrets" {
  unset NOTION_API_TOKEN
  run "$N" whoami
  [ "$status" -eq 3 ]
  [[ "$output" == *"with-secrets notion"* ]]
  [ ! -s "$STUB_LOG" ]
}

@test "refuse ce qui afficherait, remplacerait ou détournerait le jeton" {
  for args in "auth token" "login" "logout" "update" "workers deploy" "notion-as-code" "-v auth token" \
              "--env local api v1/users/me" "api v1/users/me --env=local" "api v1/users/me --workers-config-file x" \
              "api v1/users/me Authorization:autre" "api v1/users/me host:ailleurs" "api v1/users/me HOST:ailleurs"; do
    run "$N" $args
    [ "$status" -eq 2 ] || { echo "accepté : $args"; return 1; }
  done
  [ ! -s "$STUB_LOG" ]
}

@test "ferme l'entrée standard sauf avec --depuis-stdin" {
  run bash -c 'echo contenu | "$0" api v1/search' "$N"
  [ "$status" -eq 0 ]
  grep -qx "entree=" "$STUB_LOG"
  run bash -c 'echo contenu | "$0" --depuis-stdin pages create' "$N"
  [ "$status" -eq 0 ]
  grep -qx "entree=contenu" "$STUB_LOG"
  grep -q "^ntn pages create |" "$STUB_LOG"
}

@test "test.sh ne fait qu'une lecture" {
  run "$REPO/catalog/notion/test.sh"
  [ "$status" -eq 0 ]
  [ "$(grep -c "^ntn " "$STUB_LOG")" -eq 1 ]
  grep -q "^ntn api v1/users/me |" "$STUB_LOG"
}

@test "notion : aucun nom propre à l'utilisateur" {
  assert_no_personal_data "$REPO/catalog/notion"
}

@test "notion windows : archive zip Windows vérifiée par empreinte" {
  use_os windows
  stub curl 'echo "curl $* | token=${NOTION_API_TOKEN:+present}" >> "$STUB_LOG"; out=""; while [ $# -gt 0 ]; do [ "$1" = -o ] && out="$2"; shift; done; echo faux > "$out"'
  run "$N" whoami
  [ "$status" -ne 0 ]
  [[ "$output" == *"empreinte"* ]]
  grep -q "^curl .*https://ntn.dev/releases/v0.23.31/ntn-x86_64-pc-windows-msvc.zip | token=$" "$STUB_LOG"
  ! grep -q codesign "$STUB_LOG" || false
}
