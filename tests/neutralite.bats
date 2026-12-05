#!/usr/bin/env bats
load helpers

setup() {
  setup_sandbox
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  PAT="$BATS_TEST_TMPDIR/neutralite.txt"
  printf '# commentaire\n\npersonne-test\nsociete-test\n' > "$PAT"
  load_libs
}

mkrepo() {
  R="$BATS_TEST_TMPDIR/depot"
  mkdir -p "$R"
  git -C "$R" init -q -b main
}

@test "neutral_regex joint les motifs utiles" {
  run neutral_regex "$PAT"
  [ "$status" -eq 0 ]
  [ "$output" = "personne-test|societe-test" ]
}

@test "neutral_regex : rien et code 1 sans motif" {
  printf '# seulement\n\n' > "$PAT"
  run neutral_regex "$PAT"
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}

@test "scan_personal liste le fichier sans afficher la ligne" {
  mkrepo
  echo "Bonjour Personne-Test" > "$R/a.md"
  echo "rien" > "$R/b.md"
  git -C "$R" add -A
  run_strict scan_personal "$R" "$PAT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"a.md"* ]]
  [[ "$output" != *"b.md"* ]]
  [[ "$output" != *"Bonjour"* ]]
}

@test "scan_personal ignore commentaires et lignes vides du fichier de motifs" {
  mkrepo
  echo "commentaire" > "$R/a.md"
  git -C "$R" add -A
  run_strict scan_personal "$R" "$PAT"
  [ "$status" -eq 0 ]
}

@test "scan_personal : fichier absent, avertissement et code 0" {
  mkrepo
  echo "personne-test" > "$R/a.md"
  git -C "$R" add -A
  run_strict scan_personal "$R" "$BATS_TEST_TMPDIR/absent/neutralite.txt"
  [ "$status" -eq 0 ]
  [[ "$output" == *"neutralite.txt"* ]]
}

@test "scan_personal ignore un fichier non suivi" {
  mkrepo
  echo "x" > "$R/a.md"
  git -C "$R" add -A
  echo "personne-test" > "$R/libre.md"
  run_strict scan_personal "$R" "$PAT"
  [ "$status" -eq 0 ]
  [[ "$output" != *"libre.md"* ]]
}

@test "scan_personal lit par défaut le fichier du profil" {
  add_profile
  cp "$PAT" "$COCKPIT_ROOT/profile/neutralite.txt"
  mkrepo
  echo "societe-test" > "$R/a.md"
  git -C "$R" add -A
  run_strict scan_personal "$R"
  [ "$status" -eq 1 ]
  [[ "$output" == *"a.md"* ]]
}

@test "scan_personal_outgoing voit un ajout retiré par un commit suivant" {
  mkrepo
  git -C "$R" add -A
  git -C "$R" commit -qm vide --allow-empty
  echo "societe-test" > "$R/a.md"
  git -C "$R" add -A; git -C "$R" commit -qm ajout
  echo "propre" > "$R/a.md"
  git -C "$R" add -A; git -C "$R" commit -qm retrait
  run_strict scan_personal_outgoing "$R" 'HEAD~2..HEAD' "$PAT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"a.md"* ]]
  [[ "$output" != *"societe-test"* ]]
}

@test "scan_personal_outgoing : rien d'ajouté, code 0" {
  mkrepo
  echo "ok" > "$R/a.md"
  git -C "$R" add -A; git -C "$R" commit -qm un
  echo "ok encore" > "$R/a.md"
  git -C "$R" add -A; git -C "$R" commit -qm deux
  run_strict scan_personal_outgoing "$R" 'HEAD~1..HEAD' "$PAT"
  [ "$status" -eq 0 ]
}

# Moteur factice avec dépôt nu, comme tests/sync.bats.
sync_setup() {
  add_skill alpha
  echo "# instructions" > "$COCKPIT_ROOT/AGENTS.md"
  echo "/profile/" > "$COCKPIT_ROOT/.gitignore"
  add_profile
  cp "$PAT" "$COCKPIT_ROOT/profile/neutralite.txt"
  init_git_root
  ORIGIN="$BATS_TEST_TMPDIR/origin.git"
  git clone -q --bare "$COCKPIT_ROOT" "$ORIGIN"
  git -C "$COCKPIT_ROOT" remote add origin "$ORIGIN"
  git -C "$COCKPIT_ROOT" fetch -q origin
  git -C "$COCKPIT_ROOT" branch -q -u origin/main
  init_git_profile
}

@test "sync --moteur refuse un commit non publié qui ajoute un motif, même retiré ensuite" {
  sync_setup
  echo "societe-test" > "$COCKPIT_ROOT/fuite.md"
  git -C "$COCKPIT_ROOT" add -A; git -C "$COCKPIT_ROOT" commit -qm fuite
  git -C "$COCKPIT_ROOT" rm -q fuite.md; git -C "$COCKPIT_ROOT" commit -qm retrait
  echo "autre" >> "$COCKPIT_ROOT/AGENTS.md"
  run "$COCKPIT" sync --moteur "x"
  [ "$status" -eq 1 ]
  [[ "$output" == *"fuite.md"* ]]
  [[ "$output" != *"societe-test"* ]]
  [ "$(git -C "$ORIGIN" log -1 --format=%s main)" = "init" ]
}

@test "sync --moteur refuse un fichier modifié qui contient un motif" {
  sync_setup
  echo "Personne-Test" >> "$COCKPIT_ROOT/AGENTS.md"
  run "$COCKPIT" sync --moteur "x"
  [ "$status" -eq 1 ]
  [[ "$output" == *"AGENTS.md"* ]]
  [ "$(git -C "$ORIGIN" log -1 --format=%s main)" = "init" ]
}

@test "doctor signale les données personnelles dans le moteur" {
  sync_setup
  echo "personne-test" > "$COCKPIT_ROOT/fuite.md"
  git -C "$COCKPIT_ROOT" add -A; git -C "$COCKPIT_ROOT" commit -qm fuite
  "$COCKPIT" link >/dev/null 2>&1 || true
  stub pass-cli 'exit 0'
  stub security 'echo faux'
  stub launchctl 'exit 0'
  run "$COCKPIT" doctor
  [ "$status" -ne 0 ]
  [[ "$output" == *"Données personnelles dans le moteur"* ]]
  [[ "$output" == *"fuite.md"* ]]
}

# Fuite dans un commit non publié, puis sync --moteur doit refuser.
leak_then_sync() {
  sync_setup
  printf 'societe-test\n' > "$COCKPIT_ROOT/$1"
  git -C "$COCKPIT_ROOT" add -A; git -C "$COCKPIT_ROOT" commit -qm fuite
  git -C "$COCKPIT_ROOT" rm -q "$1"; git -C "$COCKPIT_ROOT" commit -qm retrait
  run "$COCKPIT" sync --moteur "x"
}

@test "sync --moteur refuse une fuite dans un fichier au nom non ASCII" {
  leak_then_sync "résumé.md"
  [ "$status" -eq 1 ]
  [ "$(git -C "$ORIGIN" log -1 --format=%s main)" = "init" ]
}

@test "sync --moteur refuse une fuite dans un fichier dont le nom contient un espace" {
  leak_then_sync "mon fichier.md"
  [ "$status" -eq 1 ]
  [[ "$output" == *"mon fichier.md"* ]]
  [ "$(git -C "$ORIGIN" log -1 --format=%s main)" = "init" ]
}

@test "scan_personal_outgoing signale un chemin inconnu plutôt que de réussir" {
  mkrepo
  echo "x" > "$R/a.md"; git -C "$R" add -A; git -C "$R" commit -qm un
  printf 'societe-test\n' > "$R/guillemet\"tab.md"
  git -C "$R" add -A; git -C "$R" commit -qm deux
  run_strict scan_personal_outgoing "$R" 'HEAD~1..HEAD' "$PAT"
  [ "$status" -eq 1 ]
  [ -n "$output" ]
}

@test "sync --moteur sans neutralite.txt avertit une seule fois et publie" {
  sync_setup
  rm "$COCKPIT_ROOT/profile/neutralite.txt"
  echo "changement" >> "$COCKPIT_ROOT/AGENTS.md"
  run "$COCKPIT" sync --moteur "feat: x"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'neutralite.txt')" -eq 1 ]
  [ "$(git -C "$ORIGIN" log -1 --format=%s main)" = "feat: x" ]
}

@test "doctor sans neutralite.txt avertit une seule fois" {
  sync_setup
  rm "$COCKPIT_ROOT/profile/neutralite.txt"
  stub pass-cli 'exit 0'; stub security 'echo faux'; stub launchctl 'exit 0'
  run "$COCKPIT" doctor
  [ "$(printf '%s\n' "$output" | grep -c 'neutralite.txt')" -eq 1 ]
  # Sur la même sortie que les autres lignes de doctor.
  run bash -c '"$0" doctor 2>/dev/null' "$COCKPIT"
  [[ "$output" == *"Pas de motif personnel"* ]]
}

@test "scan_personal : motif invalide, code 2 et message" {
  mkrepo
  echo "x" > "$R/a.md"; git -C "$R" add -A
  printf '(\n' > "$PAT"
  run_strict scan_personal "$R" "$PAT"
  [ "$status" -eq 2 ]
  [[ "$output" == *"motif invalide dans neutralite.txt"* ]]
}

@test "doctor : motif invalide, ligne rouge" {
  sync_setup
  printf '(\n' > "$COCKPIT_ROOT/profile/neutralite.txt"
  stub pass-cli 'exit 0'; stub security 'echo faux'; stub launchctl 'exit 0'
  run "$COCKPIT" doctor
  [ "$status" -ne 0 ]
  [[ "$output" == *"motif invalide dans neutralite.txt"* ]]
}

@test "sync --moteur refuse quand un motif est invalide" {
  sync_setup
  printf '(\n' > "$COCKPIT_ROOT/profile/neutralite.txt"
  echo "changement" >> "$COCKPIT_ROOT/AGENTS.md"
  run "$COCKPIT" sync --moteur "feat: x"
  [ "$status" -eq 1 ]
  [[ "$output" == *"motif invalide dans neutralite.txt"* ]]
  [ "$(git -C "$ORIGIN" log -1 --format=%s main)" = "init" ]
}

@test "neutral_regex ignore les lignes d'espaces et les fins de ligne CRLF" {
  printf '  \r\n# c\r\npersonne-test\r\n\t\r\nsociete-test  \r\n' > "$PAT"
  run neutral_regex "$PAT"
  [ "$output" = "personne-test|societe-test" ]
}

# --- scan_outgoing : secrets dans les commits sortants -----------------------------

@test "scan_outgoing voit un jeton malgré diff.noprefix" {
  mkrepo
  echo "x" > "$R/a.md"; git -C "$R" add -A; git -C "$R" commit -qm un
  git -C "$R" config diff.noprefix true
  echo "T=pst_""abcdef123456" > "$R/fuite.env"
  git -C "$R" add -A; git -C "$R" commit -qm deux
  run_strict scan_outgoing "$R" 'HEAD~1..HEAD'
  [ "$status" -eq 1 ]
  [[ "$output" == *"fuite.env"* ]]
}

@test "scan_outgoing voit un jeton dans un fichier au nom non ASCII" {
  mkrepo
  echo "x" > "$R/a.md"; git -C "$R" add -A; git -C "$R" commit -qm un
  echo "T=pst_""abcdef123456" > "$R/été.txt"
  git -C "$R" add -A; git -C "$R" commit -qm deux
  run_strict scan_outgoing "$R" 'HEAD~1..HEAD'
  [ "$status" -eq 1 ]
  [[ "$output" == *"été.txt"* ]]
}

@test "scan_outgoing voit une valeur en clair dans secrets/ au nom avec espace" {
  mkrepo
  echo "x" > "$R/a.md"; git -C "$R" add -A; git -C "$R" commit -qm un
  mkdir -p "$R/secrets"
  printf 'A=valeur-en-clair-42\n' > "$R/secrets/b c.env"
  git -C "$R" add -A; git -C "$R" commit -qm deux
  run_strict scan_outgoing "$R" 'HEAD~1..HEAD'
  [ "$status" -eq 1 ]
  [[ "$output" == *"secrets/b c.env"* ]]
  [[ "$output" != *"valeur-en-clair-42"* ]]
}

@test "scan_outgoing signale un chemin inconnu plutôt qu'une ligne vide" {
  mkrepo
  echo "x" > "$R/a.md"; git -C "$R" add -A; git -C "$R" commit -qm un
  echo "T=pst_""abcdef123456" > "$R/guillemet\"tab.md"
  git -C "$R" add -A; git -C "$R" commit -qm deux
  run_strict scan_outgoing "$R" 'HEAD~1..HEAD'
  [ "$status" -eq 1 ]
  [[ "$output" == *"guillemet"* || "$output" == *"(chemin inconnu)"* ]]
  [ -n "$(printf '%s\n' "$output" | head -1)" ]
}

@test "scan_personal n'exempte plus docs/superpowers" {
  mkrepo
  mkdir -p "$R/docs/superpowers"
  printf 'societe-test\n' > "$R/docs/superpowers/plan.md"
  git -C "$R" add -A
  run_strict scan_personal "$R" "$PAT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"docs/superpowers/plan.md"* ]]
}

@test "scan_personal_outgoing n'exempte plus docs/superpowers" {
  mkrepo
  echo "x" > "$R/a.md"; git -C "$R" add -A; git -C "$R" commit -qm un
  mkdir -p "$R/docs/superpowers"
  printf 'societe-test\n' > "$R/docs/superpowers/plan.md"
  git -C "$R" add -A; git -C "$R" commit -qm deux
  run_strict scan_personal_outgoing "$R" 'HEAD~1..HEAD' "$PAT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"docs/superpowers/plan.md"* ]]
}

# --- fichiers binaires et attributs diff ------------------------------------------

# commit_bin <cas> <contenu> : premier commit, puis un second qui ajoute le contenu sous
# l'un des cas : attr (*.txt -diff), nul (octet NUL), env (secrets/*.env en -diff),
# textconv (textconv qui vide le contenu).
commit_bin() {
  mkrepo
  echo "x" > "$R/a.md"; git -C "$R" add -A; git -C "$R" commit -qm un
  case "$1" in
    attr) printf '*.txt -diff\n' > "$R/.gitattributes"; printf '%s\n' "$2" > "$R/t.txt" ;;
    nul) printf 'a\0b\n%s\n' "$2" > "$R/t.txt" ;;
    env) mkdir -p "$R/secrets"; printf '*.env -diff\n' > "$R/.gitattributes"; printf '%s\n' "$2" > "$R/secrets/b.env" ;;
    textconv) printf '*.txt diff=vide\n' > "$R/.gitattributes"; git -C "$R" config diff.vide.textconv true
      printf '%s\n' "$2" > "$R/t.txt" ;;
  esac
  git -C "$R" add -A; git -C "$R" commit -qm deux
}

@test "scan_outgoing voit un jeton dans un fichier marqué -diff" {
  commit_bin attr "T=pst_""abcdef123456"
  run_strict scan_outgoing "$R" 'HEAD~1..HEAD'
  [ "$status" -eq 1 ]
  [[ "$output" == *"t.txt"* ]]
}

@test "scan_outgoing voit un jeton dans un fichier avec un octet NUL" {
  commit_bin nul "T=pst_""abcdef123456"
  run_strict scan_outgoing "$R" 'HEAD~1..HEAD'
  [ "$status" -eq 1 ]
  [[ "$output" == *"t.txt"* ]]
}

@test "scan_outgoing voit une valeur en clair dans secrets/*.env marqué -diff" {
  commit_bin env "A=valeur-en-clair-42"
  run_strict scan_outgoing "$R" 'HEAD~1..HEAD'
  [ "$status" -eq 1 ]
  [[ "$output" == *"secrets/b.env"* ]]
  [[ "$output" != *"valeur-en-clair-42"* ]]
}

@test "scan_outgoing ignore un textconv qui masquerait le contenu" {
  commit_bin textconv "T=pst_""abcdef123456"
  run_strict scan_outgoing "$R" 'HEAD~1..HEAD'
  [ "$status" -eq 1 ]
  [[ "$output" == *"t.txt"* ]]
}

@test "scan_personal_outgoing voit un motif dans un fichier binaire ou marqué -diff" {
  local cas
  for cas in attr nul textconv; do
    commit_bin "$cas" "societe-test"
    run_strict scan_personal_outgoing "$R" 'HEAD~1..HEAD' "$PAT"
    [ "$status" -eq 1 ] || { echo "cas $cas : $status"; return 1; }
    [[ "$output" == *"t.txt"* ]]
    rm -rf "$R"
  done
}

@test "scan_secrets voit un jeton dans un fichier binaire ou marqué -diff" {
  local cas
  for cas in attr nul; do
    mkrepo
    [ "$cas" = nul ] || printf '*.txt -diff\n' > "$R/.gitattributes"
    printf 'a\0b\nT=pst_''abcdef123456\n' > "$R/t.txt"
    [ "$cas" = nul ] || printf 'T=pst_''abcdef123456\n' > "$R/t.txt"
    git -C "$R" add -A
    run_strict scan_secrets "$R"
    [ "$status" -eq 1 ] || { echo "cas $cas : $status"; return 1; }
    [[ "$output" == *"t.txt"* ]]
    rm -rf "$R"
  done
}

@test "scan_personal voit un motif dans un fichier binaire ou marqué -diff" {
  local cas
  for cas in attr nul; do
    mkrepo
    [ "$cas" = nul ] || printf '*.txt -diff\n' > "$R/.gitattributes"
    printf 'a\0b\nsociete-test\n' > "$R/t.txt"
    [ "$cas" = nul ] || printf 'societe-test\n' > "$R/t.txt"
    git -C "$R" add -A
    run_strict scan_personal "$R" "$PAT"
    [ "$status" -eq 1 ] || { echo "cas $cas : $status"; return 1; }
    [[ "$output" == *"t.txt"* ]]
    rm -rf "$R"
  done
}
