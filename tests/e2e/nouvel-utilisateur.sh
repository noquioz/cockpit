#!/usr/bin/env bash
# Essai réel « nouvel utilisateur » de Cockpit, dans un HOME temporaire.
#
#   bash tests/e2e/nouvel-utilisateur.sh [url-du-dépôt]
#
# Lancé à la main, hors de `bats tests/`. Vraies commandes (git, jq, security, bash), sauf
# claude, codex, brew et gh, remplacées par des commandes factices qui journalisent leurs
# appels : rien n'est installé ni créé hors du HOME temporaire. Sans URL, le moteur est le
# commit courant du dépôt qui contient ce script (clone local, sans réseau).
#
# Une ligne OK ou ÉCHEC par critère. Code 0 seulement si tout est OK. Le HOME temporaire
# et son trousseau sont supprimés à la fin, même en cas d'échec.
#
# Jamais touchés : le vrai HOME, ~/Cockpit, ~/.claude, ~/.codex, ~/.claude.json,
# ~/.cockpit-backup, ~/Library/LaunchAgents, le trousseau de session, la tâche launchd
# ch.cockpit.pull. La fin du script le vérifie, en lecture seule.
set -euo pipefail

ECHECS=0
ok()    { printf 'OK      %s\n' "$*"; }
echec() { printf 'ÉCHEC   %s\n' "$*"; ECHECS=$((ECHECS + 1)); }
stop()  { printf 'ÉCHEC   préparation : %s\n' "$*"; exit 1; }
# verifie <critère> <commande…> : OK si la commande réussit.
verifie() {
  local critere="$1"
  shift
  if "$@"; then ok "$critere"; else echec "$critere"; fi
}

[ "$(uname)" = Darwin ] || stop "macOS uniquement"

# --- Vrai système, lu avant l'essai (lecture seule) -------------------------------------

REEL_HOME="$(dscl . -read "/Users/$(id -un)" NFSHomeDirectory 2>/dev/null | awk '{print $2}')"
[ -n "$REEL_HOME" ] && [ -d "$REEL_HOME" ] || stop "dossier personnel réel introuvable"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel)"
URL="${1:-$SOURCE}"

for outil in git jq rg fd bats security launchctl; do
  command -v "$outil" >/dev/null 2>&1 \
    || stop "$outil absent : installe-le d'abord, l'essai n'installe rien"
done

# reel <commande…> : commande lancée avec le vrai HOME, pour les vérifications finales.
reel() { env HOME="$REEL_HOME" "$@"; }
REEL_UID="$(id -u)"
reel_trousseaux() { reel security list-keychains -d user 2>/dev/null || true; }
reel_entree() { reel security find-generic-password -s cockpit-secret -a essai/valeur >/dev/null 2>&1; }
reel_launchd() {
  launchctl print "gui/$REEL_UID/ch.cockpit.pull" 2>/dev/null | awk '$1 == "path" { print; exit }' || true
}
# reel_etat : cibles et sommes des instructions et du plist réels (sans ~/.claude.json, que
# la session en cours modifie sans cesse).
reel_etat() {
  local p
  for p in "$REEL_HOME/.claude/CLAUDE.md" "$REEL_HOME/.codex/AGENTS.md" \
    "$REEL_HOME/Library/LaunchAgents/ch.cockpit.pull.plist"; do
    if [ -L "$p" ]; then printf 'lien %s %s\n' "$p" "$(readlink "$p")"
    elif [ -f "$p" ]; then printf 'fichier %s %s\n' "$p" "$(cksum < "$p")"
    else printf 'absent %s\n' "$p"
    fi
  done
}
reel_profil() { git -C "$SOURCE/profile" rev-parse -q --verify HEAD 2>/dev/null || echo absent; }

AVANT_TROUSSEAUX="$(reel_trousseaux)"
AVANT_LAUNCHD="$(reel_launchd)"
AVANT_ETAT="$(reel_etat)"
AVANT_PROFIL="$(reel_profil)"
AVANT_ENTREE=absente
if reel_entree; then AVANT_ENTREE=presente; fi

# --- HOME temporaire --------------------------------------------------------------------

ESSAI="$(mktemp -d "${TMPDIR:-/tmp}/cockpit-e2e.XXXXXX")"
ESSAI="$(cd "$ESSAI" && pwd -P)"
H="$ESSAI/home e2e"
KC="$H/e2e.keychain-db"
JOURNAL="$ESSAI/journal"
nettoyer() {
  if [ -f "$KC" ]; then
    HOME="$H" security delete-keychain "$KC" >/dev/null 2>&1 || true
  fi
  if [ -n "${KC2:-}" ] && [ -f "$KC2" ]; then
    HOME="$H" security delete-keychain "$KC2" >/dev/null 2>&1 || true
  fi
  case "$ESSAI" in
    */cockpit-e2e.*) chmod -R u+w "$ESSAI" 2>/dev/null || true; rm -rf "${ESSAI:?}" ;;
  esac
}
trap nettoyer EXIT
mkdir -p "$H" "$JOURNAL" "$ESSAI/factices"

# Garde-fou : jamais le vrai HOME, ni un dossier qui le contient ou qu'il contient.
case "$H" in
  *" "*) ;;
  *) stop "le HOME d'essai doit contenir un espace" ;;
esac
for reel_dir in "$REEL_HOME" "$(cd "$REEL_HOME" && pwd -P)"; do
  case "$H/" in
    "$reel_dir"/*) stop "le HOME d'essai est dans le vrai HOME" ;;
  esac
  case "$reel_dir/" in
    "$H"/*) stop "le vrai HOME est dans le HOME d'essai" ;;
  esac
done

# Rien d'hérité ne doit pointer vers le vrai Cockpit, la vraie configuration git ou les agents.
for v in $(env | sed -n 's/^\(COCKPIT_[A-Za-z0-9_]*\)=.*/\1/p; s/^\(GIT_[A-Za-z0-9_]*\)=.*/\1/p'); do
  unset "$v"
done
unset XDG_CONFIG_HOME CLAUDE_CONFIG_DIR CODEX_HOME CODEX_SANDBOX CODEX_SANDBOX_NETWORK_DISABLED
export HOME="$H"
export COCKPIT_SKIP_LAUNCHD=1
export COCKPIT_MACHINE=e2e
export COCKPIT_KEYCHAIN="$KC"
[ "$HOME" != "$REEL_HOME" ] || stop "HOME est encore le vrai HOME"
cd "$HOME"

# Commandes factices : claude et codex (configuration des agents), brew et gh (installation,
# GitHub). Chaque appel est noté. brew et gh échouent, sauf la lecture « brew list ».
F="$ESSAI/factices"
APPELS="$ESSAI/appels.log"
: > "$APPELS"
for c in claude codex; do
  printf '#!/bin/sh\necho "%s $*" >> "%s"\n' "$c" "$APPELS" > "$F/$c"
done
printf '#!/bin/sh\necho "gh $*" >> "%s"\nexit 1\n' "$APPELS" > "$F/gh"
printf '#!/bin/sh\necho "brew $*" >> "%s"\n[ "$1" = list ] || exit 1\n' "$APPELS" > "$F/brew"
chmod +x "$F"/*
export PATH="$F:$PATH"

printf 'Bash : %s (%s)\n' "$(command -v bash)" "$(bash -c 'echo "$BASH_VERSION"')"
printf "HOME d'essai : %s\n" "$HOME"

# 1. Préparation.
git config --global user.name personne-test
git config --global user.email personne-test@example.invalid
git config --global init.defaultBranch main
mkdir -p "$HOME/.claude" "$HOME/.codex"
printf '# Mes règles\n\nToujours répondre en français.\ntoken = faux-jeton-e2e-1234\n' > "$HOME/.claude/CLAUDE.md"
printf '# Règles Codex\n\nTests avant chaque commit.\n' > "$HOME/.codex/AGENTS.md"
mkdir -p "$ESSAI/origine"
cp -p "$HOME/.claude/CLAUDE.md" "$ESSAI/origine/CLAUDE.md"
cp -p "$HOME/.codex/AGENTS.md" "$ESSAI/origine/AGENTS.md"

security create-keychain -p e2e "$KC" || stop "trousseau d'essai impossible à créer"
security unlock-keychain -p e2e "$KC" || stop "trousseau d'essai verrouillé"
security set-keychain-settings "$KC" || stop "réglage du trousseau d'essai impossible"

git init -q --bare "$ESSAI/profil.git"
git clone -q --bare "$URL" "$ESSAI/moteur.git" || stop "clone du moteur impossible : $URL"
if [ -n "$(git -C "$ESSAI/moteur.git" ls-tree HEAD -- profile)" ]; then
  echec "le moteur cloné ne contient pas de profile/"
  exit 1
fi
ok "le moteur cloné ne contient pas de profile/"
git -C "$ESSAI/moteur.git" show HEAD:install.sh > "$ESSAI/install.sh"

# 2. Empreinte des chemins gérés par Cockpit hors de ses dépôts. pull.suspendu est le
# marqueur qu'une restauration laisse exprès (mises à jour suspendues) : il n'en fait pas partie.
ETAT_DIR="$HOME/Library/Application Support/cockpit"
empreinte() {
  local p e
  for p in "$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md" "$HOME/.codex/config.toml" \
    "$HOME/Library/LaunchAgents/ch.cockpit.pull.plist"; do
    if [ -L "$p" ]; then printf 'lien %s %s\n' "$p" "$(readlink "$p")"
    elif [ -f "$p" ]; then printf 'fichier %s %s\n' "$p" "$(cksum < "$p")"
    else printf 'absent %s\n' "$p"
    fi
  done
  for p in "$HOME/.claude/skills" "$HOME/.codex/skills"; do
    [ -d "$p" ] || continue
    (cd "$p" && find . -mindepth 1 -maxdepth 1 | LC_ALL=C sort | while IFS= read -r e; do
      if [ -L "$e" ]; then printf 'skill %s %s\n' "$e" "$(readlink "$e")"; else printf 'skill %s\n' "$e"; fi
    done)
  done
  if [ -f "$HOME/.claude.json" ]; then
    printf 'mcp %s\n' "$(jq -cS '.mcpServers // {}' "$HOME/.claude.json")"
  else
    echo 'mcp {}'
  fi
  if [ -d "$ETAT_DIR" ]; then
    for e in "$ETAT_DIR"/* "$ETAT_DIR"/.[!.]*; do
      [ -e "$e" ] || [ -L "$e" ] || continue
      [ ! -d "$e" ] || [ -L "$e" ] || continue
      [ "$(basename "$e")" != pull.suspendu ] || continue
      printf 'etat %s\n' "$(basename "$e")"
    done
  fi
}
EMPREINTE_INITIALE="$(empreinte)"

COCKPIT="$HOME/Cockpit/bin/cockpit"
# journal <nom> <commande…> : sorties dans le journal, code de la commande dans RC.
RC=0
journal() {
  local nom="$1"
  shift
  RC=0
  "$@" > "$JOURNAL/$nom.log" 2>&1 || RC=$?
}
# montre <nom> : fin du journal, pour comprendre un échec.
montre() { tail -n 15 "$JOURNAL/$1.log" | sed 's/^/        | /'; }
pas_de_rouge() { ! grep -q '^❌' "$JOURNAL/$1.log"; }
contient() { grep -qF -- "$2" "$JOURNAL/$1.log"; }

# 3. Installation, puis setup piloté par l'entrée standard : créer un profil, nom, pas de
# dépôt GitHub, trousseau (4).
printf '2\npersonne-test\nN\n4\n' > "$ESSAI/reponses"
journal install env COCKPIT_CLONE_URL="$ESSAI/moteur.git" bash "$ESSAI/install.sh" < "$ESSAI/reponses"
# Sans dépôt distant, le doctor de setup a une seule ligne rouge attendue : code 1.
if [ "$RC" -eq 1 ] && contient install "Ouvre ton agent et tape /cockpit onboard" \
  && [ "$(grep -c '^❌' "$JOURNAL/install.log")" -eq 1 ] && contient install "Profil sans dépôt distant"; then
  ok "install.sh puis setup : profil créé, seule ligne rouge le dépôt distant à ajouter"
else
  echec "install.sh puis setup (code $RC)"; montre install
fi
verifie "install.sh annonce le retour arrière" contient install "bash ~/.cockpit-backup/dernier/restaurer.sh"
PROFIL="$HOME/Cockpit/profile"
# Profil créé ici, pas cloné : premier commit « chore: profil initial », aucun distant.
profil_neuf() {
  [ "$(jq -r '.owner.name' "$PROFIL/cockpit.json")" = personne-test ] \
    && [ "$(jq -r '.provider.type' "$PROFIL/cockpit.json")" = keychain ] \
    && [ "$(git -C "$PROFIL" log --max-parents=0 --format=%s HEAD)" = "chore: profil initial" ] \
    && [ -z "$(git -C "$PROFIL" remote)" ]
}
verifie "profil neuf : propriétaire personne-test, trousseau, sans distant" profil_neuf
# Le choix du fournisseur est committé : sinon le pull horaire refuse le profil modifié.
profil_propre() { [ -d "$PROFIL" ] && [ -z "$(git -C "$PROFIL" status --porcelain)" ]; }
verifie "profil propre juste après setup (choix du fournisseur committé)" profil_propre
if [ ! -d "$PROFIL" ]; then
  echo "Sans profil, la suite de l'essai n'a pas de sens."
  exit 1
fi

git -C "$PROFIL" remote add origin "$ESSAI/profil.git"
git -C "$PROFIL" push -q -u origin main 2> "$JOURNAL/push.log" || { echec "push du profil sur le dépôt nu"; montre push; }

# 4. Vérifications.
journal doctor "$COCKPIT" doctor
if [ "$RC" -eq 0 ] && pas_de_rouge doctor; then ok "doctor sans ligne rouge"; else echec "doctor (code $RC)"; montre doctor; fi
grep '^⚠️' "$JOURNAL/doctor.log" | sed 's/^/        /' || true
verifie "doctor : avertissement « non reprises »" contient doctor "Instructions précédentes non reprises"
sans_changement_local() { ! contient doctor "changements locaux non publiés"; }
verifie "doctor : aucun changement local non publié dans le profil" sans_changement_local
verifie "doctor : synchronisation horaire non installée (COCKPIT_SKIP_LAUNCHD)" \
  contient doctor "Synchronisation horaire non installée (COCKPIT_SKIP_LAUNCHD)"

RC=0
"$COCKPIT" discover > "$JOURNAL/discover.json" 2> "$JOURNAL/discover.err" || RC=$?
json_valide() { [ "$RC" -eq 0 ] && jq -e . "$JOURNAL/discover.json" >/dev/null 2>&1; }
secret_probable() {
  jq -e '[.instructions[] | select(.secret_probable == true)] | length > 0' "$JOURNAL/discover.json" >/dev/null 2>&1
}
verifie "discover : JSON valide" json_valide
verifie "discover : secret_probable vrai" secret_probable
sans_jeton() { ! cat "$JOURNAL/discover.json" "$JOURNAL/discover.err" | grep -qF faux-jeton-e2e-1234; }
verifie "discover : le faux jeton n'est pas dans la sortie" sans_jeton

# 5. Secret rangé dans le trousseau d'essai, puis lu par with-secrets sans être affiché.
VALEUR="$ESSAI/valeur"
ATTENDU="$ESSAI/attendu"
printf 'valeur-e2e-%s%s' "$$" "$RANDOM" > "$ATTENDU"
cp "$ATTENDU" "$VALEUR"
journal secret "$COCKPIT" secret essai --field valeur --file "$VALEUR"
if [ "$RC" -eq 0 ] && [ ! -e "$VALEUR" ]; then ok "cockpit secret : rangé, fichier reçu effacé"; else echec "cockpit secret (code $RC)"; montre secret; fi
entree_essai() { security find-generic-password -s cockpit-secret -a essai/valeur "$KC" >/dev/null 2>&1; }
verifie "l'entrée est dans le trousseau d'essai" entree_essai
printf 'ESSAI=cockpit://essai/valeur\n' > "$PROFIL/secrets/essai.env"
journal with-secrets "$HOME/Cockpit/skills/secrets/scripts/with-secrets" essai -- \
  bash -c '[ "$ESSAI" = "$(cat "$1")" ] && echo "valeur reçue"' _ "$ATTENDU"
if [ "$RC" -eq 0 ] && contient with-secrets "valeur reçue"; then ok "with-secrets : la commande reçoit la valeur"; else echec "with-secrets (code $RC)"; montre with-secrets; fi

# 6. Publication du profil sur le dépôt nu.
journal sync "$COCKPIT" sync "essai"
publie() {
  [ "$(git -C "$ESSAI/profil.git" log -1 --format=%s main)" = essai ] \
    && [ "$(git -C "$ESSAI/profil.git" rev-parse main)" = "$(git -C "$PROFIL" rev-parse HEAD)" ] \
    && git -C "$ESSAI/profil.git" cat-file -e main:secrets/essai.env
}
if [ "$RC" -eq 0 ] && publie; then ok "sync : le dépôt nu contient le commit « essai »"; else echec "sync (code $RC)"; montre sync; fi

# 7. Retour arrière par le moteur.
journal restore "$COCKPIT" restore --oui
if [ "$RC" -eq 0 ] && [ "$(empreinte)" = "$EMPREINTE_INITIALE" ]; then
  ok "cockpit restore --oui : empreinte initiale"
else
  echec "cockpit restore --oui (code $RC)"; montre restore
  diff <(printf '%s\n' "$EMPREINTE_INITIALE") <(empreinte) | sed 's/^/        | /' || true
fi

# 8. Retour arrière avec un moteur cassé.
journal setup-2 "$COCKPIT" setup < /dev/null
if [ "$RC" -eq 0 ] && pas_de_rouge setup-2; then ok "setup relancé : sans question ni ligne rouge"; else echec "setup relancé (code $RC)"; montre setup-2; fi
mv "$HOME/Cockpit/lib" "$HOME/Cockpit/lib.cassé"
journal restaurer bash "$HOME/.cockpit-backup/dernier/restaurer.sh" --oui
if [ "$RC" -eq 0 ] && [ "$(empreinte)" = "$EMPREINTE_INITIALE" ]; then
  ok "restaurer.sh --oui, moteur cassé : empreinte initiale"
else
  echec "restaurer.sh --oui, moteur cassé (code $RC)"; montre restaurer
  diff <(printf '%s\n' "$EMPREINTE_INITIALE") <(empreinte) | sed 's/^/        | /' || true
fi
mv "$HOME/Cockpit/lib.cassé" "$HOME/Cockpit/lib"
moteur_repond() { "$COCKPIT" help >/dev/null 2>&1; }
verifie "lib remis : le moteur répond" moteur_repond

# 9. Désinstallation.
journal setup-3 "$COCKPIT" setup < /dev/null
if [ "$RC" -eq 0 ] && pas_de_rouge setup-3; then ok "setup avant désinstallation"; else echec "setup avant désinstallation (code $RC)"; montre setup-3; fi
PROFIL_TETE="$(git -C "$PROFIL" rev-parse HEAD)"
PROFIL_JSON="$(cksum < "$PROFIL/cockpit.json")"
journal uninstall "$COCKPIT" uninstall --oui
if [ "$RC" -eq 0 ]; then ok "uninstall --oui"; else echec "uninstall --oui (code $RC)"; montre uninstall; fi
instructions_origine() {
  [ ! -L "$HOME/.claude/CLAUDE.md" ] && cmp -s "$ESSAI/origine/CLAUDE.md" "$HOME/.claude/CLAUDE.md" \
    && [ ! -L "$HOME/.codex/AGENTS.md" ] && cmp -s "$ESSAI/origine/AGENTS.md" "$HOME/.codex/AGENTS.md"
}
verifie "uninstall : CLAUDE.md et AGENTS.md d'origine (cmp)" instructions_origine
sans_lien_cockpit() {
  local l
  for l in "$HOME"/.claude/skills/* "$HOME"/.codex/skills/*; do
    [ -L "$l" ] || continue
    case "$(readlink "$l")" in "$HOME/Cockpit"/*) return 1 ;; esac
  done
}
verifie "uninstall : plus aucun lien de skill vers Cockpit" sans_lien_cockpit
profil_intact() {
  [ "$(git -C "$PROFIL" rev-parse HEAD)" = "$PROFIL_TETE" ] \
    && [ "$(cksum < "$PROFIL/cockpit.json")" = "$PROFIL_JSON" ] \
    && [ -z "$(git -C "$PROFIL" status --porcelain)" ]
}
verifie "uninstall : profil intact" profil_intact

# 9b. Passage « agent » : second HOME temporaire, install.sh --sans-setup puis boucle
# `cockpit setup --questions`, sans aucune lecture au clavier (entrée /dev/null partout).
HOME_PRINCIPAL="$H"
H2="$ESSAI/home agent"
KC2="$H2/agent.keychain-db"
mkdir -p "$H2" "$ESSAI/apps-vides" "$ESSAI/factices-agent"
export HOME="$H2" COCKPIT_KEYCHAIN="$KC2" COCKPIT_APPS_DIRS="$ESSAI/apps-vides"
cd "$HOME"
ATTENDU2="$ESSAI/attendu-dialogue"
printf 'dialogue-e2e-%s%s' "$$" "$RANDOM" > "$ATTENDU2"
# osascript factice : la fenêtre « saisie » rend T<valeur> (jamais le vrai osascript).
printf '#!/bin/sh\nprintf "T%%s" "$(cat "%s")"\n' "$ATTENDU2" > "$ESSAI/factices-agent/osascript"
chmod +x "$ESSAI/factices-agent/osascript"
PATH_AVANT_AGENT="$PATH"
export PATH="$ESSAI/factices-agent:$PATH"
git config --global user.name personne-test
git config --global user.email personne-test@example.invalid
git config --global init.defaultBranch main
security create-keychain -p e2e "$KC2" || stop "trousseau agent impossible à créer"
security unlock-keychain -p e2e "$KC2" || stop "trousseau agent verrouillé"
security set-keychain-settings "$KC2" || stop "réglage du trousseau agent impossible"

journal agent-install env COCKPIT_CLONE_URL="$ESSAI/moteur.git" bash "$ESSAI/install.sh" --sans-setup < /dev/null
if [ "$RC" -eq 0 ] && [ -x "$HOME/Cockpit/bin/cockpit" ] && contient agent-install "Étape suivante" \
  && [ ! -e "$HOME/Cockpit/profile" ]; then
  ok "agent : install.sh --sans-setup clone sans lancer setup"
else
  echec "agent : install.sh --sans-setup (code $RC)"; montre agent-install
fi

COCKPIT_A="$HOME/Cockpit/bin/cockpit"
REP=()
NOM_REPONDU=""
TOURS=0
FINI=0
JSON_OK=1
INTERDIT=""
while [ "$TOURS" -lt 8 ]; do
  TOURS=$((TOURS + 1))
  RC=0
  "$COCKPIT_A" setup --questions ${REP[@]+"${REP[@]}"} < /dev/null > "$JOURNAL/agent-q$TOURS.json" 2> "$JOURNAL/agent-q$TOURS.err" || RC=$?
  if [ "$RC" -ne 0 ] || ! jq -e . "$JOURNAL/agent-q$TOURS.json" >/dev/null 2>&1; then
    JSON_OK=0
    break
  fi
  if jq -e '.fini == true' "$JOURNAL/agent-q$TOURS.json" >/dev/null; then FINI=1; break; fi
  Q_TYPE="$(jq -r '.type' "$JOURNAL/agent-q$TOURS.json")"
  Q_OPT="$(jq -r '.option // empty' "$JOURNAL/agent-q$TOURS.json")"
  Q_ID="$(jq -r '.id' "$JOURNAL/agent-q$TOURS.json")"
  case "$Q_TYPE" in
    choix)
      if [ "$Q_ID" = depot_github ]; then
        Q_VAL=non
      else
        Q_VAL="$(jq -r '([.options[] | select(.recommande == true)] + .options)[0].valeur' "$JOURNAL/agent-q$TOURS.json")"
      fi ;;
    texte) Q_VAL="$(jq -r '.defaut // empty' "$JOURNAL/agent-q$TOURS.json")" ;;
    *) INTERDIT="$Q_ID ($Q_TYPE)"; break ;;
  esac
  [ -n "$Q_OPT" ] && [ -n "$Q_VAL" ] || { INTERDIT="$Q_ID sans option ou sans valeur"; break; }
  [ "$Q_ID" != nom ] || NOM_REPONDU="$Q_VAL"
  REP+=("$Q_OPT" "$Q_VAL")
done
[ "$JSON_OK" -eq 1 ] && ok "agent : chaque sortie de --questions est un JSON valide" \
  || { echec "agent : sortie de --questions invalide au tour $TOURS (code $RC)"; montre "agent-q$TOURS.json" 2>/dev/null || true; }
[ -z "$INTERDIT" ] && ok "agent : aucune question de type connexion ou secret" \
  || echec "agent : question inattendue : $INTERDIT"
if [ "$FINI" -eq 1 ] && [ "$TOURS" -le 8 ]; then ok "agent : --questions rend fini en $TOURS tour(s), au plus 8"; else echec "agent : pas de fini en $TOURS tour(s)"; fi

# Comme la doc de l'agent : toujours --sans-questions, même sans autre réponse.
journal agent-setup "$COCKPIT_A" setup ${REP[@]+"${REP[@]}"} --sans-questions < /dev/null
# Sans dépôt distant : une seule ligne rouge attendue, code 1. Pas de « tape /cockpit onboard »
# (l'agent enchaîne lui-même).
if [ "$RC" -eq 1 ] && [ "$(grep -c '^❌' "$JOURNAL/agent-setup.log")" -eq 1 ] \
  && contient agent-setup "Profil sans dépôt distant" \
  && ! contient agent-setup "/cockpit onboard"; then
  ok "agent : setup sans clavier, seule ligne rouge le dépôt distant"
else
  echec "agent : setup sans clavier (code $RC)"; montre agent-setup
fi
PROFIL_A="$HOME/Cockpit/profile"
profil_agent() {
  [ -n "$NOM_REPONDU" ] \
    && [ "$(jq -r '.owner.name' "$PROFIL_A/cockpit.json")" = "$NOM_REPONDU" ] \
    && [ "$(jq -r '.provider.type' "$PROFIL_A/cockpit.json")" = keychain ]
}
verifie "agent : profil créé au nom répondu, fournisseur keychain" profil_agent
journal agent-doctor "$COCKPIT_A" doctor < /dev/null
if [ "$RC" -eq 1 ] && [ "$(grep -c '^❌' "$JOURNAL/agent-doctor.log")" -eq 1 ] \
  && contient agent-doctor "Profil sans dépôt distant"; then
  ok "agent : doctor, seule ligne rouge le dépôt distant"
else
  echec "agent : doctor (code $RC)"; montre agent-doctor
fi

journal agent-dialogue "$COCKPIT_A" secret essai-dialogue --dialogue < /dev/null
dialogue_rangee() {
  # Le fournisseur trousseau garde la valeur encodée en base64.
  [ "$(security find-generic-password -s cockpit-secret -a essai-dialogue/token -w "$KC2" 2>/dev/null | base64 -D)" = "$(cat "$ATTENDU2")" ]
}
if [ "$RC" -eq 0 ] && dialogue_rangee; then ok "agent : secret --dialogue (osascript factice) rangé dans le trousseau d'essai"; else echec "agent : secret --dialogue (code $RC)"; montre agent-dialogue; fi
sans_valeur_agent() {
  ! cat "$JOURNAL"/* | grep -qF -f "$ATTENDU2" \
    && ! grep -rqF -f "$ATTENDU2" "$HOME/.cockpit-backup" "$PROFIL_A" 2>/dev/null
}
verifie "agent : la valeur saisie n'apparaît dans aucune sortie, aucun profil ni instantané" sans_valeur_agent

# Retour au HOME principal.
HOME="$HOME_PRINCIPAL"
export HOME
export COCKPIT_KEYCHAIN="$KC"
unset COCKPIT_APPS_DIRS
export PATH="$PATH_AVANT_AGENT"
cd "$HOME"

# Aucune trace de la valeur d'essai, et aucun appel aux commandes factices qui écrivent.
sans_valeur() {
  ! cat "$JOURNAL"/* | grep -qF -f "$ATTENDU" \
    && ! git -C "$ESSAI/profil.git" log -p --all | grep -qF -f "$ATTENDU" \
    && ! grep -rqF -f "$ATTENDU" "$HOME/.cockpit-backup" "$PROFIL"
}
verifie "la valeur d'essai n'apparaît dans aucune sortie, aucun dépôt ni instantané" sans_valeur
# Seules lectures permises : brew list, gh auth status (discover), gh config get (--questions).
sans_installation() { ! grep -vE '^(brew list( |$)|gh auth status$|gh config get )' "$APPELS" | grep -qE '^(brew|gh) '; }
verifie "brew et gh : lectures seulement (rien d'installé ni créé)" sans_installation
if [ -s "$APPELS" ]; then
  printf '        appels factices : %s\n' "$(sort -u "$APPELS" | tr '\n' ';' | sed 's/;$//; s/;/ ; /g')"
fi

# 10. Nettoyage, puis le vrai système, en lecture seule.
nettoyer
trap - EXIT
verifie "HOME d'essai et trousseau d'essai supprimés" test ! -e "$ESSAI"
if [ "$AVANT_ENTREE" = absente ] && ! reel_entree; then
  ok "trousseau de session : aucune entrée cockpit-secret essai/valeur"
else
  echec "trousseau de session : entrée cockpit-secret essai/valeur (avant : $AVANT_ENTREE)"
fi
verifie "liste de trousseaux de la session inchangée" test "$(reel_trousseaux)" = "$AVANT_TROUSSEAUX"
verifie "tâche launchd ch.cockpit.pull inchangée : $(printf '%s' "${AVANT_LAUNCHD:-non chargée}" | tr -s '\t ' ' ' | sed 's/^ //')" \
  test "$(reel_launchd)" = "$AVANT_LAUNCHD"
verifie "instructions et plist réels inchangés" test "$(reel_etat)" = "$AVANT_ETAT"
verifie "profil réel du dépôt source inchangé" test "$(reel_profil)" = "$AVANT_PROFIL"

if [ "$ECHECS" -eq 0 ]; then
  echo "Tout est OK."
else
  echo "$ECHECS critère(s) en échec."
  exit 1
fi
