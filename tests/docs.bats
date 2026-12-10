#!/usr/bin/env bats
# Contenu publié : documentation, guide des testeurs, modèle d'issue, liste de publication.
load helpers

DOCS="README.md TESTEURS.md docs/installation.md docs/architecture.md docs/depannage.md .github/ISSUE_TEMPLATE/retour-testeur.md"

# _prose <fichier> : lignes hors blocs de code (``` ou ~~~) et sans les codes en ligne (`…`),
# préfixées par « fichier:ligne: ».
_prose() {
  awk '
    /^[[:space:]]*(```|~~~)/ { bloc = !bloc; next }
    bloc { next }
    { l = $0; gsub(/`[^`]*`/, "", l); print FILENAME ":" FNR ": " l }
  ' "$1"
}

@test "les fichiers publiés de documentation existent" {
  for f in $DOCS LICENSE; do
    [ -s "$REPO/$f" ] || { echo "manquant : $f"; return 1; }
  done
  [ -x "$REPO/tools/fichiers-publies.sh" ]
}

@test "la migration de l'ancien Cockpit est retirée" {
  [ ! -e "$REPO/tools/migrer-profil.sh" ]
  [ ! -e "$REPO/tests/migration.bats" ]
}

@test "LICENSE : MIT, contributeurs de Cockpit, 2026" {
  grep -q '^MIT License' "$REPO/LICENSE"
  grep -q 'Copyright (c) 2026 Les contributeurs de Cockpit' "$REPO/LICENSE"
}

@test "README : commande d'installation, phrase pour l'agent et liens" {
  local r="$REPO/README.md"
  grep -qF 'bash -c "$(curl -fsSL https://raw.githubusercontent.com/noquioz/cockpit/main/install.sh)"' "$r"
  grep -qF 'Installe Cockpit en suivant https://github.com/noquioz/cockpit/blob/main/docs/installation.md' "$r"
  grep -qF '](TESTEURS.md)' "$r"
  grep -qF '](docs/installation.md)' "$r"
  grep -qF '](docs/architecture.md)' "$r"
  grep -qF '](docs/depannage.md)' "$r"
  grep -qF 'install.sh' "$r"
}

@test "chaque commande de cockpit help est citée dans docs/installation.md ou README.md" {
  local cmds cmd missing=""
  cmds="$("$COCKPIT" help | awk '/^  [a-z]+ / { print $1 }')"
  [ "$(printf '%s\n' "$cmds" | wc -l)" -ge 10 ]
  for cmd in $cmds "pull --reprendre" "restore --liste" "doctor --secrets"; do
    grep -qF "cockpit $cmd" "$REPO/docs/installation.md" "$REPO/README.md" || missing="$missing [$cmd]"
  done
  [ -z "$missing" ] || { echo "non cité :$missing"; return 1; }
}

@test "cockpit help cite backup, restore, uninstall et pull --reprendre" {
  run "$COCKPIT" help
  [ "$status" -eq 0 ]
  [[ "$output" == *"  backup "* ]]
  [[ "$output" == *"  restore "* ]]
  [[ "$output" == *"  uninstall "* ]]
  [[ "$output" == *"pull --reprendre"* ]]
}

@test "docs/installation.md : étapes numérotées, commandes, résultats, échecs et moments humains" {
  local f="$REPO/docs/installation.md" n
  n="$(grep -cE '^## [0-9]+\. ' "$f")"
  [ "$n" -ge 8 ]
  [ "$(grep -c 'Résultat attendu' "$f")" -ge "$n" ]
  [ "$(grep -c 'Si ça échoue' "$f")" -ge "$n" ]
  grep -q 'À toi de jouer' "$f"
  grep -q 'saisie sécurisée' "$f"
  for p in 'Proton Pass' 1Password 'Bitwarden' 'Trousseau macOS' 'restaurer.sh' 'cockpit pull --reprendre'; do
    grep -qF "$p" "$f" || { echo "absent : $p"; return 1; }
  done
}

@test "docs/depannage.md : codes 2 à 7 et restaurer.sh" {
  local f="$REPO/docs/depannage.md" n
  for n in 2 3 4 5 6 7; do
    grep -qE "^\| *$n *\|" "$f" || { echo "code $n absent"; return 1; }
  done
  grep -qF 'bash ~/.cockpit-backup/dernier/restaurer.sh' "$f"
}

@test "docs/depannage.md : chaque ligne rouge de doctor est expliquée" {
  local f="$REPO/docs/depannage.md" p missing=""
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    grep -qF -- "$p" "$f" || missing="$missing [$p]"
  done <<'MOTIFS'
Liens manquants ou incorrects
Tâche launchd ch.cockpit.pull absente
Tâche planifiée Cockpit\pull absente
fins de ligne Windows
PowerShell introuvable
dernière synchronisation en échec
Profil hors de git
Profil sans dépôt distant
des commits ne sont pas poussés depuis plus de 7 jours
Données personnelles dans le moteur
Neutralité du moteur non vérifiable
Moteur : secret probable en clair
Profil : secret probable en clair
Profil absent ou fournisseur non choisi
profile/cockpit.json est illisible
jq absent
Fournisseur inconnu
Profil introuvable
n'est pas un JSON valide
Version de profil inconnue
Aucun fournisseur de secrets choisi
Nom de skill invalide
Skill activé absent du catalogue
présent à la fois dans le catalogue et dans profile/skills/
pass-cli absent
op absent
bws absent
Réglage provider.vault absent
Session de l'agent
Session du service account
Session du machine account
inaccessible pour
Éléments Proton de même nom
Éléments 1Password de même nom
Secrets de même clé dans le projet
Commande security introuvable
Trousseau verrouillé
bac à sable de Codex
MOTIFS
  [ -z "$missing" ] || { echo "non expliqué :$missing"; return 1; }
}

@test "Windows : documenté, et aucun « ce Mac » dans le moteur" {
  grep -qF '## Sous Windows' "$REPO/docs/installation.md"
  grep -qF 'Windows' "$REPO/README.md"
  grep -qF '## Couche système' "$REPO/docs/architecture.md"
  grep -qF '### Sous Windows' "$REPO/docs/depannage.md"
  ! grep -rnE '[Cc]e Mac\b' --exclude-dir=superpowers "$REPO/lib" "$REPO/bin" "$REPO/skills" "$REPO/docs" "$REPO/README.md" "$REPO/TESTEURS.md" || false
}

@test "TESTEURS.md : essai isolé, trousseau d'essai et modèle d'issue" {
  local f="$REPO/TESTEURS.md"
  for p in COCKPIT_SKIP_LAUNCHD COCKPIT_KEYCHAIN 'security create-keychain' 'security delete-keychain' \
    'retour-testeur.md' 'cockpit doctor' '/cockpit onboard' '/cockpit ajoute'; do
    grep -qF -- "$p" "$f" || { echo "absent : $p"; return 1; }
  done
}

@test "TESTEURS.md : la ligne rouge attendue à la fin de setup, avant le dépôt local" {
  grep -qF 'Profil sans dépôt distant' "$REPO/TESTEURS.md"
}

@test "architecture.md : l'essai réel en HOME isolé est cité" {
  grep -qF 'bash tests/e2e/nouvel-utilisateur.sh' "$REPO/docs/architecture.md"
  [ -x "$REPO/tests/e2e/nouvel-utilisateur.sh" ]
}

@test "modèle d'issue : front matter et champs de la spec" {
  local f="$REPO/.github/ISSUE_TEMPLATE/retour-testeur.md"
  [ "$(head -n 1 "$f")" = "---" ]
  for k in name about title labels; do
    sed -n '2,/^---$/p' "$f" | grep -q "^$k:" || { echo "clé absente : $k"; return 1; }
  done
  for p in 'macOS' 'Fournisseur' 'Agent' 'Étape' 'Commande' 'cockpit doctor' 'attendu' 'valeur de secret'; do
    grep -qF -- "$p" "$f" || { echo "champ absent : $p"; return 1; }
  done
}

@test "tools/fichiers-publies.sh exclut docs/superpowers et .superpowers" {
  run "$REPO/tools/fichiers-publies.sh"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qx 'README.md'
  printf '%s\n' "$output" | grep -qx 'install.sh'
  ! printf '%s\n' "$output" | grep -qE '^(docs/superpowers|\.superpowers)/' || false
}

@test "tools/fichiers-publies.sh marche depuis un autre dossier" {
  cd "$BATS_TEST_TMPDIR"
  run "$REPO/tools/fichiers-publies.sh"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qx 'bin/cockpit'
}

@test "aucun .md publié n'a de point-virgule dans sa prose (hors code)" {
  local f hits="" list
  list="$("$REPO/tools/fichiers-publies.sh")"
  printf '%s\n' "$list" | grep -qx 'skills/cockpit/onboard.md'
  for f in $( (printf '%s\n' "$list" | grep '\.md$'; printf '%s\n' $DOCS) | sort -u); do
    [ -f "$REPO/$f" ] || { echo "absent : $f"; return 1; }
    hits="$hits$(cd "$REPO" && _prose "$f" | grep ';' || true)"
  done
  [ -z "$hits" ] || { printf '%s\n' "$hits"; return 1; }
}

@test "le contrôle du point-virgule ignore les blocs et le code en ligne" {
  local f="$BATS_TEST_TMPDIR/t.md"
  printf 'Texte `a; b` propre.\n```bash\ncd x; ls\n```\n' > "$f"
  [ -z "$(_prose "$f" | grep ';' || true)" ]
  printf 'Texte ; fautif.\n' > "$f"
  [ -n "$(_prose "$f" | grep ';' || true)" ]
}

@test "la documentation n'a ni tiret long ni donnée personnelle" {
  local f
  for f in $DOCS; do
    [ -f "$REPO/$f" ]
    ! _prose "$REPO/$f" | grep -E '—|–' || false
    assert_no_personal_data "$REPO/$f"
  done
  assert_no_personal_data "$REPO/LICENSE"
}

@test "dates au format suisse dans la documentation" {
  local f
  for f in $DOCS; do
    [ -f "$REPO/$f" ]
    ! _prose "$REPO/$f" | grep -E '20[0-9]{2}-[01][0-9]-[0-3][0-9]' || false
  done
}

# Les instantanés copient tels quels config.toml et le CLAUDE.md d'origine : la doc ne promet
# pas qu'aucun secret n'y entre, seulement aucune valeur gérée par Cockpit.
@test "la doc ne promet pas un instantané sans aucune valeur de secret" {
  run grep -nE 'ni dans un instantané|ni un instantané|Jamais de valeur de secret' \
    "$REPO/README.md" "$REPO/docs/architecture.md" "$REPO/docs/installation.md"
  [ -z "$output" ] || { echo "$output"; return 1; }
  for f in README.md docs/architecture.md docs/installation.md; do
    grep -qF 'copiés tels quels' "$REPO/$f" || { echo "$f : copie telle quelle non dite"; return 1; }
    grep -qF 'mode 700' "$REPO/$f" || { echo "$f : mode 700 non dit"; return 1; }
  done
}

@test "installation.md : réponses épuisées, seul le fournisseur a une valeur par défaut" {
  local f="$REPO/docs/installation.md"
  ! grep -qF "la question en cours prend sa valeur par défaut" "$f" || false
  grep -qF "Choix invalide" "$f"
  grep -qF "Nom vide" "$f"
}

@test "depannage.md : la règle de nom de skill est celle de skill_name_ok" {
  local f="$REPO/docs/depannage.md" ligne
  ligne="$(grep -F 'Nom de skill invalide' "$f")"
  [[ "$ligne" == *"vide"* && "$ligne" == *"point"* && "$ligne" == *"tirets bas"* ]]
  [[ "$ligne" != *"minuscules, chiffres et tirets"* ]]
  load_libs
  skill_name_ok Mon_skill.2 && skill_name_ok a-b
  ! skill_name_ok .cache || false
  ! skill_name_ok "a/b" || false
  ! skill_name_ok "" || false
}

@test "installation.md : parcours mené par l'agent, sans terminal" {
  local f="$REPO/docs/installation.md" p
  for p in 'setup --questions' '--sans-setup' 'AskUserQuestion' '--dialogue' 'request_secret' \
    'multiSelect' '(Recommandé)' 'onboard.md' 'cockpit connexion' 'run_in_background' \
    'gh auth login --web --clipboard --git-protocol https --hostname github.com' '## Sans agent'; do
    grep -qF -- "$p" "$f" || { echo "absent : $p"; return 1; }
  done
  ! grep -qF 'La personne les lance dans son propre terminal' "$f" || false
}

@test "skills : setup piloté par l'agent, saisie par --dialogue, intégrations à cases" {
  grep -qF 'setup --questions' "$REPO/skills/cockpit/SKILL.md"
  grep -qF 'onboard.md' "$REPO/skills/cockpit/SKILL.md"
  grep -qF -- '--dialogue' "$REPO/skills/secrets/SKILL.md"
  grep -qF 'multiSelect' "$REPO/skills/cockpit/onboard.md"
  grep -qF -- '--dialogue' "$REPO/skills/cockpit/onboard.md"
  ! grep -qF "L'utilisateur lance \`\"\$C\" setup\` dans son terminal" "$REPO/skills/cockpit/SKILL.md" || false
}

@test "TESTEURS.md : parcours par l'agent dans chaque interface et fenêtre --dialogue" {
  local f="$REPO/TESTEURS.md" p
  for p in 'Claude Code' 'Codex' 'T3 Code' '--dialogue' 'Terminal'; do
    grep -qF -- "$p" "$f" || { echo "absent : $p"; return 1; }
  done
}

@test "installation.md : chaque commande se suffit, Codex en accès complet, jamais une seule option" {
  local f="$REPO/docs/installation.md" p
  # Le shell de l'agent ne garde rien : pas de variable $C définie dans un bloc et reprise ailleurs.
  ! grep -qF '"$C"' "$f" || false
  for p in 'étapes 1 à 7' 'Créer un nouveau profil plutôt' "Aucune pour l'instant" 'une fenêtre va s'; do
    grep -qF -- "$p" "$f" || { echo "absent : $p"; return 1; }
  done
  grep -qF "Aucune pour l'instant" "$REPO/skills/cockpit/onboard.md"
  grep -qF '/cockpit ajoute' "$REPO/skills/cockpit/onboard.md"
}

# _blocs_sans_etat <fichier> : chaque bloc de code qui utilise $C ou $P les définit, chaque bloc
# qui appelle jq, gh ou brew fixe le PATH. Hors blocs, aucun $C ni $P (le shell de l'agent ne
# garde rien d'une commande à l'autre). Affiche les fautes.
_blocs_sans_etat() {
  awk '
    function verifier() {
      if (texte ~ /\$C([^A-Za-z_]|$)/ && texte !~ /(^|\n)[[:space:]]*C=/) print FILENAME ":" debut ": $C non défini dans le bloc"
      if (texte ~ /\$P([^A-Za-z_]|$)/ && texte !~ /(^|\n)[[:space:]]*P=/) print FILENAME ":" debut ": $P non défini dans le bloc"
      if (texte ~ /(^|[^A-Za-z_-])(jq|gh|brew) / && texte !~ /export PATH=/) print FILENAME ":" debut ": PATH absent"
    }
    /^[[:space:]]*(```|~~~)/ { if (bloc) verifier(); else { texte = ""; debut = FNR }; bloc = !bloc; next }
    bloc { texte = texte "\n" $0; next }
    /\$C([^A-Za-z_]|$)|\$P([^A-Za-z_]|$)/ { print FILENAME ":" FNR ": $C ou $P hors bloc" }
  ' "$1"
}

@test "onboard.md et SKILL.md de cockpit : chaque commande se suffit" {
  local out
  out="$(_blocs_sans_etat "$REPO/skills/cockpit/onboard.md"; _blocs_sans_etat "$REPO/skills/cockpit/SKILL.md")"
  [ -z "$out" ] || { printf '%s\n' "$out"; return 1; }
}

@test "le contrôle des commandes sans état repère les fautes" {
  local f="$BATS_TEST_TMPDIR/t.md"
  printf 'Lancer `"$C" link`.\n```bash\n"$C" link\njq . x\n```\n```bash\nexport PATH=/x\nC=~/c\n"$C" link\njq . x\n```\n' > "$f"
  [ "$(_blocs_sans_etat "$f" | wc -l | tr -d ' ')" = 3 ]
}

@test "1Password : validation dans l'app, jamais présentée comme un lien dans le navigateur" {
  local f="$REPO/docs/installation.md"
  ! grep -qF '1Password (un lien)' "$REPO/TESTEURS.md" || false
  ! grep -qF 'Proton Pass ou 1Password, tu valides une connexion dans le navigateur' "$f" || false
  ! grep -qF '**Connexion dans le navigateur** (GitHub, Proton Pass, 1Password)' "$f" || false
  grep -qF "1Password n'affiche pas de lien" "$f"
  grep -qF "dans l'app 1Password" "$REPO/TESTEURS.md"
  ! grep -qF 'lien à valider dans le navigateur |' "$REPO/README.md" || false
}

@test "installation.md et SKILL.md : setup lancé avec --sans-questions, jamais en mode Terminal" {
  grep -qE '^~/Cockpit/bin/cockpit setup .*--sans-questions$' "$REPO/docs/installation.md"
  grep -qF '{"fini":true}` dès le premier appel' "$REPO/docs/installation.md"
  grep -qF -- 'setup --sans-questions <réponses>' "$REPO/skills/cockpit/SKILL.md"
}

@test "installation.md : CLI du gestionnaire absent, la question connexion l'installe" {
  grep -qF "installe d'abord son CLI s'il manque" "$REPO/docs/installation.md"
}

@test "installation.md : restaurer.sh dit ce qu'il remet et ce qui reste" {
  local f="$REPO/docs/installation.md" p
  ! grep -qF 'que tout se défait avec' "$f" || false
  for p in "n'existe qu'après le premier" 'Homebrew' 'gh' 'dépôt GitHub' 'configuration git globale' 'identité de cette machine chez le gestionnaire'; do
    sed -n '/^\*\*Ton\.\*\*/p' "$f" | grep -qF -- "$p" || { echo "absent de la règle Ton : $p"; return 1; }
  done
}

@test "installation.md : la désinstallation se demande par l'interface, puis uninstall --oui" {
  local f="$REPO/docs/installation.md"
  sed -n '/^## 13\. Désinstaller/,/^## Sans agent/p' "$f" > "$BATS_TEST_TMPDIR/etape13"
  grep -qF "outil de questions" "$BATS_TEST_TMPDIR/etape13"
  grep -qF '~/Cockpit/bin/cockpit uninstall --oui' "$BATS_TEST_TMPDIR/etape13"
}

@test "onboard.md : un réglage reporté laisse le skill désactivé" {
  local f="$REPO/skills/cockpit/onboard.md" reglages activer
  reglages="$(grep -n '^[0-9]\. \*\*Réglages\*\*' "$f" | cut -d: -f1)"
  activer="$(grep -n '^[0-9]\. \*\*Activer\*\*' "$f" | cut -d: -f1)"
  [ -n "$reglages" ] && [ -n "$activer" ] && [ "$reglages" -lt "$activer" ]
  grep -qF "n'est pas activé" "$f"
}
