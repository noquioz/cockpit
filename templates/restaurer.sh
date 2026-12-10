#!/usr/bin/env bash
# restaurer.sh : instantané Cockpit autonome. Copié dans chaque instantané par
# `cockpit backup`, avec les chemins ci-dessous écrits en dur. Ne charge rien du moteur :
# il doit marcher même si Cockpit est cassé. Outils : bash 3.2, commandes de base de macOS
# (ou de Git Bash sous Windows), jq et git.
#
#   restaurer.sh --capturer <motif> [--garder]   remplit l'instantané avec l'état actuel
#   restaurer.sh --apercu                        ce qui changerait (avant → après), sans rien faire
#   restaurer.sh [--oui]                         remet l'état de l'instantané (confirmation sans --oui)
#   restaurer.sh --empreinte                     empreinte de l'état actuel (mêmes chemins que la capture)
set -euo pipefail

# Chemins écrits à la copie de l'instantané (une variable par ligne, en début de ligne).
SNAP=
H=
ROOT=
PROFILE=
STATE=
PLIST=
BACKUP_ROOT=
MACHINE=
OS=

# launchd et les shells réduits n'ont pas toujours Homebrew dans le PATH.
PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
TAB="$(printf '\t')"
LABEL="ch.cockpit.pull"

ok()   { printf '✅ %s\n' "$*"; }
warn() { printf '⚠️  %s\n' "$*" >&2; }
err()  { printf '❌ %s\n' "$*" >&2; }

if [ -z "$SNAP" ] || [ -z "$H" ]; then
  err "Ce fichier est le modèle de restaurer.sh, pas un instantané : utilise \`cockpit backup\`."
  exit 2
fi
# Système de l'instantané (OS, écrit à la copie) et système actuel : jamais de mélange.
[ -n "$OS" ] || OS=macos
OS_ACTUEL="${COCKPIT_OS:-}"
if [ -z "$OS_ACTUEL" ]; then
  case "$(uname -s 2>/dev/null)" in
    Darwin) OS_ACTUEL=macos ;;
    MINGW*|MSYS*|CYGWIN*) OS_ACTUEL=windows ;;
    *) OS_ACTUEL=inconnu ;;
  esac
fi
if [ "$OS_ACTUEL" != "$OS" ]; then
  err "Instantané pris sous $OS, impossible à utiliser sous $OS_ACTUEL : rien n'a été modifié."
  exit 1
fi
# Sous Windows, les liens copiés dans l'instantané restent des liens lisibles par Git Bash.
if [ "$OS" = windows ]; then export MSYS=winsymlinks:sys; fi
if ! command -v jq >/dev/null 2>&1; then
  if [ "$OS" = windows ]; then
    err "jq introuvable : installe-le (winget install -e --id jqlang.jq) puis relance."
  else
    err "jq introuvable : installe-le (brew install jq) puis relance."
  fi
  exit 1
fi

# L'instantané est autonome et ne charge pas la couche OS du moteur.
if [ "$OS" = windows ] && command jq --binary -n 1 >/dev/null 2>&1; then
  jq() { command jq --binary "$@"; }
fi

# Chemin affiché, avec ~ pour le HOME.
court() {
  case "$1" in
    "$H"/*) printf '~/%s' "${1#"$H"/}" ;;
    *) printf '%s' "$1" ;;
  esac
}

# depot <dossier> : vrai si le dossier est la racine de son propre dépôt git (un profil sans
# .git ferait sinon agir git sur le dépôt du moteur qui le contient).
depot() {
  local dir top
  [ -d "$1" ] || return 1
  dir="$(cd "$1" && pwd -P)" || return 1
  top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || return 1
  [ "$(cd "$top" && pwd -P)" = "$dir" ]
}

# etat <chemin> : lien, dossier, fichier ou absent. Un lien cassé reste un lien.
etat() {
  if [ -L "$1" ]; then echo lien
  elif [ -d "$1" ]; then echo dossier
  elif [ -e "$1" ]; then echo fichier
  else echo absent
  fi
}

# entrees <dossier> : chaque entrée du dossier, cachées comprises, une par ligne.
entrees() {
  local e
  [ -d "$1" ] || return 0
  for e in "$1"/* "$1"/.[!.]* "$1"/..?*; do
    if [ -e "$e" ] || [ -L "$e" ]; then printf '%s\n' "$e"; fi
  done
}

# skill_cockpit <nom> : un skill de ce nom existe dans le moteur ou le profil.
skill_cockpit() {
  [ -e "$ROOT/skills/$1" ] || [ -e "$ROOT/catalog/$1" ] || [ -e "$PROFILE/skills/$1" ]
}

# chemins : ce que Cockpit peut modifier hors de ses dépôts. Dans les dossiers de skills,
# les liens et les entrées au nom d'un skill de Cockpit (un dossier tiers n'est jamais
# touché par Cockpit). Dans le dossier d'état, les fichiers du premier niveau seulement :
# les sous-dossiers gardent des sessions et des accès d'outils, jamais copiés.
chemins() {
  local d e
  printf '%s\n' "$H/.claude/CLAUDE.md" "$H/.codex/AGENTS.md" "$H/.codex/config.toml"
  # Sous Windows, le lanceur de la tâche est dans le dossier d'état, déjà parcouru plus bas.
  case "$PLIST" in "$STATE"/*) ;; *) printf '%s\n' "$PLIST" ;; esac
  for d in "$H/.claude/skills" "$H/.codex/skills"; do
    while IFS= read -r e; do
      if [ -L "$e" ] || skill_cockpit "$(basename "$e")"; then printf '%s\n' "$e"; fi
    done < <(entrees "$d")
  done
  while IFS= read -r e; do
    if [ -L "$e" ] || [ ! -d "$e" ]; then printf '%s\n' "$e"; fi
  done < <(entrees "$STATE")
}

# git_ident <commande git…> : sans identité git configurée, une identité neutre (git stash
# create écrit un commit).
git_ident() {
  if git -C "$PROFILE" config user.name >/dev/null 2>&1 && git -C "$PROFILE" config user.email >/dev/null 2>&1; then
    git "$@"
  else
    GIT_AUTHOR_NAME=Cockpit GIT_AUTHOR_EMAIL=cockpit@localhost \
      GIT_COMMITTER_NAME=Cockpit GIT_COMMITTER_EMAIL=cockpit@localhost git "$@"
  fi
}

# Références git créées par la capture (« dépôt<TAB>référence »), retirées si elle échoue.
REFS_CREEES=""
creer_ref() {
  git -C "$1" update-ref "$2" "$3"
  REFS_CREEES="$REFS_CREEES$1$TAB$2
"
}
annuler_refs() {
  local dir ref
  [ "$1" -ne 0 ] || return 0
  while IFS="$TAB" read -r dir ref; do
    [ -n "$ref" ] || continue
    git -C "$dir" update-ref -d "$ref" >/dev/null 2>&1 || true
  done <<< "$REFS_CREEES"
}

# Programme jq : noms d'une liste (une ligne par nom).
JQ_NOMS='def noms($l): $l | split("\n") | map(select(length > 0));'

# mcp_cockpit <liste> : définitions actuelles des MCP de la liste dans ~/.claude.json, {} si
# le fichier manque. Échoue si le fichier est illisible.
mcp_cockpit() {
  if [ -f "$H/.claude.json" ]; then
    jq --rawfile l "$1" "$JQ_NOMS"'
      (.mcpServers // {}) as $m
      | reduce noms($l)[] as $k ({}; if ($m | type) == "object" and ($m | has($k)) then .[$k] = $m[$k] else . end)' \
      "$H/.claude.json"
  else
    echo '{}'
  fi
}

capturer() {
  local motif="$1" garder="$2" liste p e moteur_commit="" profil_commit="" stash="" nom
  # Nom des références : celui de l'instantané, sans le point d'un dossier temporaire
  # (une référence git ne peut pas commencer par un point).
  nom="$(basename "$SNAP")"
  nom="${nom#.}"
  if [ -e "$SNAP/manifest.json" ]; then
    err "Instantané déjà rempli : $SNAP"
    exit 2
  fi
  mkdir -p "$SNAP/fichiers"
  chmod 700 "$SNAP"
  liste="$SNAP/chemins.tmp"
  : > "$liste"
  while IFS= read -r p; do
    e="$(etat "$p")"
    printf '%s\t%s\n' "$e" "$p" >> "$liste"
    if [ "$e" != absent ]; then
      mkdir -p "$SNAP/fichiers$(dirname "$p")"
      cp -pPR "$p" "$SNAP/fichiers$p"
    fi
  done < <(chemins)

  # Têtes protégées par une référence : un retour arrière reste annulable après l'expiration
  # du reflog.
  if depot "$ROOT"; then
    moteur_commit="$(git -C "$ROOT" rev-parse -q --verify HEAD 2>/dev/null || true)"
    [ -z "$moteur_commit" ] || creer_ref "$ROOT" "refs/cockpit/$nom-tete" "$moteur_commit"
  fi
  if depot "$PROFILE"; then
    profil_commit="$(git -C "$PROFILE" rev-parse -q --verify HEAD 2>/dev/null || true)"
    if [ -n "$profil_commit" ]; then
      creer_ref "$PROFILE" "refs/cockpit/$nom-tete" "$profil_commit"
      # Changements non committés : un commit de stash, sans rien retirer de l'arbre de travail.
      stash="$(git_ident -C "$PROFILE" stash create 2>/dev/null)" \
        || { warn "Changements non committés du profil non sauvegardés (git stash create a échoué)."; stash=""; }
      [ -z "$stash" ] || creer_ref "$PROFILE" "refs/cockpit/$nom" "$stash"
    fi
  fi

  # MCP : seulement ceux que Cockpit a écrits (mcp-claude.list), jamais ceux de
  # l'utilisateur, qui peuvent porter un secret.
  if [ -f "$STATE/mcp-claude.list" ]; then
    cp "$STATE/mcp-claude.list" "$SNAP/mcp-claude.list"
  else
    : > "$SNAP/mcp-claude.list"
  fi
  mcp_cockpit "$SNAP/mcp-claude.list" > "$SNAP/mcpServers.json" 2>/dev/null \
    || { err "~/.claude.json illisible : instantané impossible."; exit 1; }

  jq -Rn \
    --arg date "$(date +%Y-%m-%dT%H:%M:%S%z)" --arg motif "$motif" --argjson garder "$garder" \
    --arg machine "$MACHINE" --arg os "$OS" --arg root "$ROOT" --arg mc "$moteur_commit" \
    --arg profile "$PROFILE" --arg pc "$profil_commit" --arg stash "$stash" '
    def ou_null: if . == "" then null else . end;
    {version: 1, date: $date, motif: $motif, garder: $garder, machine: ($machine | ou_null), os: $os,
     moteur: {chemin: $root, commit: ($mc | ou_null)},
     profil: {chemin: $profile, commit: ($pc | ou_null), stash: ($stash | ou_null)},
     chemins: [inputs | split("\t") | {chemin: (.[1:] | join("\t")), etat: .[0]}]}' \
    < "$liste" > "$SNAP/manifest.json.tmp"
  rm -f "$liste"
  mv "$SNAP/manifest.json.tmp" "$SNAP/manifest.json"
}

# contenu_dossier <dossier> : somme de l'arborescence (noms, cibles de liens, contenus).
contenu_dossier() {
  (cd "$1" && find . -print | LC_ALL=C sort | while IFS= read -r f; do
    if [ -L "$f" ]; then printf 'L %s %s\n' "$f" "$(readlink "$f")"
    elif [ -f "$f" ]; then printf 'F %s %s\n' "$f" "$(cksum < "$f")"
    else printf 'D %s\n' "$f"
    fi
  done) | cksum
}

# empreinte : une ligne par chemin capturé (état et contenu), les MCP de Cockpit, les commits
# du moteur et du profil et les changements non committés du profil. Rien n'est copié ni
# écrit : deux empreintes égales disent qu'une capture n'aurait rien vu changer.
empreinte() {
  local p liste="$STATE/mcp-claude.list" mcp
  while IFS= read -r p; do
    case "$(etat "$p")" in
      lien) printf 'lien\t%s\t%s\n' "$p" "$(readlink "$p")" ;;
      fichier) printf 'fichier\t%s\t%s\n' "$p" "$(cksum < "$p")" ;;
      dossier) printf 'dossier\t%s\t%s\n' "$p" "$(contenu_dossier "$p")" ;;
      *) printf 'absent\t%s\n' "$p" ;;
    esac
  done < <(chemins)
  [ -f "$liste" ] || liste=/dev/null
  mcp="$(mcp_cockpit "$liste" 2>/dev/null | jq -cS .)" || mcp=illisible
  printf 'mcp\t%s\n' "$mcp"
  printf 'moteur\t%s\n' "$(tete "$ROOT")"
  printf 'profil\t%s\n' "$(tete "$PROFILE")"
  if depot "$PROFILE"; then
    printf 'profil-local\t%s\n' "$( { git -C "$PROFILE" diff HEAD --binary 2>/dev/null || true; } | cksum)"
  fi
}

# chemins_instantane : « état<TAB>copie<TAB>chemin » de chaque chemin du manifeste, y compris
# ce qu'une restauration a mis de côté dans fichiers-retires.
chemins_instantane() {
  jq -r --arg s "$SNAP" '(.chemins[] | "\(.etat)\t\($s)/fichiers\(.chemin)\t\(.chemin)"),
    ((.retires // [])[] | "\(.etat)\t\($s)/\(.copie)\t\(.chemin)")' "$SNAP/manifest.json"
}

# decrire <chemin> : état lisible d'un chemin.
decrire() {
  case "$(etat "$1")" in
    lien) printf 'lien vers %s' "$(readlink "$1")" ;;
    *) etat "$1" ;;
  esac
}

# identique <chemin actuel> <copie> : même état et même contenu.
identique() {
  local a="$1" b="$2" ea eb
  ea="$(etat "$a")"; eb="$(etat "$b")"
  [ "$ea" = "$eb" ] || return 1
  case "$ea" in
    absent) return 0 ;;
    lien) [ "$(readlink "$a")" = "$(readlink "$b")" ] ;;
    dossier) diff -rq "$a" "$b" >/dev/null 2>&1 ;;
    *) cmp -s "$a" "$b" ;;
  esac
}

# connu <chemin> <liste> : le chemin est une ligne de la liste. grep lit tout (pas de -q),
# sinon pipefail verrait l'écriture interrompue de printf comme un échec.
connu() { printf '%s\n' "$2" | grep -xF -- "$1" >/dev/null; }

# tete <dépôt> : commit courant, rien si ce n'est pas la racine d'un dépôt git.
tete() { if depot "$1"; then git -C "$1" rev-parse -q --verify HEAD 2>/dev/null || true; fi; }

# en_trop : liens de skills et fichiers d'état présents aujourd'hui mais absents de
# l'instantané, à retirer.
en_trop() {
  local connus d e
  connus="$(jq -r '.chemins[].chemin, (.retires // [])[].chemin' "$SNAP/manifest.json")"
  for d in "$H/.claude/skills" "$H/.codex/skills"; do
    while IFS= read -r e; do
      [ -L "$e" ] || continue
      connu "$e" "$connus" || printf '%s\n' "$e"
    done < <(entrees "$d")
  done
  while IFS= read -r e; do
    if [ -d "$e" ] && [ ! -L "$e" ]; then continue; fi
    connu "$e" "$connus" || printf '%s\n' "$e"
  done < <(entrees "$STATE")
}

# fichier_claude : ~/.claude.json, ou sa cible si c'est un lien (on écrit à travers le lien).
fichier_claude() {
  local f="$H/.claude.json" t
  if [ -L "$f" ]; then
    t="$(readlink "$f")"
    case "$t" in /*) f="$t" ;; *) f="$(dirname "$f")/$t" ;; esac
  fi
  printf '%s\n' "$f"
}

# mcp_remis <liste actuelle> : ~/.claude.json avec les MCP de Cockpit (noms de la liste de
# l'instantané et de la liste actuelle) remis à leur définition capturée ou retirés.
# Les autres clés et les autres MCP ne bougent pas.
mcp_remis() {
  local f actuelle="$1"
  f="$(fichier_claude)"
  [ -f "$actuelle" ] || actuelle=/dev/null
  { if [ -f "$f" ]; then cat "$f"; else echo '{}'; fi; } \
    | jq --rawfile a "$actuelle" --rawfile b "$SNAP/mcp-claude.list" \
      --slurpfile v "$SNAP/mcpServers.json" "$JQ_NOMS"'
      (noms($a) + noms($b) | unique) as $u | $v[0] as $s | (.mcpServers // null) as $avant
      | if ($avant | type) != "object" and ([$u[] | select(. as $k | $s | has($k))] | length) == 0 then .
        else .mcpServers = (reduce $u[] as $k (($avant // {});
               if $s | has($k) then .[$k] = $s[$k] else del(.[$k]) end))
          | if .mcpServers == {} and $avant != {} then del(.mcpServers) else . end
        end'
}

# mcp_noms <json de ~/.claude.json> <liste actuelle> : noms des MCP de Cockpit présents.
mcp_noms() {
  local a="$2"
  [ -f "$a" ] || a=/dev/null
  printf '%s' "$1" | jq -r --rawfile a "$a" --rawfile b "$SNAP/mcp-claude.list" "$JQ_NOMS"'
    (noms($a) + noms($b) | unique) as $u
    | [(.mcpServers // {}) | keys[] | select(. as $k | $u | index($k))]
    | if length > 0 then join(", ") else "aucun" end'
}

mcp_actuel() {
  local f
  f="$(fichier_claude)"
  if [ -f "$f" ]; then jq -S . "$f"; else echo '{}'; fi
}


court_sha() { if [ -n "$1" ] && [ "$1" != null ]; then printf '%s' "${1:0:7}"; else printf 'inconnu'; fi; }

# commit_profil : commit du profil à remettre. Pendant une bascule, un profil rangé dans le
# moteur part avec lui : l'ancien moteur garde le sien, rien à remettre.
commit_profil() {
  if [ -d "$SNAP/Cockpit-ancien" ]; then
    case "$PROFILE" in "$ROOT"/*) return 0 ;; esac
  fi
  jq -r '.profil.commit // empty' "$SNAP/manifest.json"
}

# changements : une ligne « avant → après » par différence entre l'état actuel et l'instantané.
changements() {
  local e src p avant apres mc pc head
  while IFS="$TAB" read -r e src p; do
    identique "$p" "$src" && continue
    avant="$(decrire "$p")"
    if [ "$e" = absent ]; then apres=absent; else apres="$(decrire "$src")"; fi
    [ "$avant" != "$apres" ] || apres="$apres de l'instantané"
    printf '%s : %s → %s\n' "$(court "$p")" "$avant" "$apres"
  done < <(chemins_instantane)
  while IFS= read -r p; do
    printf '%s : %s → absent\n' "$(court "$p")" "$(decrire "$p")"
  done < <(en_trop)
  avant="$(mcp_actuel)"
  apres="$(mcp_remis "$STATE/mcp-claude.list" | jq -S .)"
  if [ "$avant" != "$apres" ]; then
    printf 'MCP de Claude Code écrits par Cockpit : %s → %s\n' \
      "$(mcp_noms "$avant" "$STATE/mcp-claude.list")" "$(mcp_noms "$apres" "$STATE/mcp-claude.list")"
  fi
  if [ -d "$SNAP/Cockpit-ancien" ]; then
    printf 'Moteur : %s remplacé par le moteur gardé dans l'\''instantané\n' "$(court "$ROOT")"
  else
    mc="$(jq -r '.moteur.commit // empty' "$SNAP/manifest.json")"
    if [ -n "$mc" ]; then
      head="$(tete "$ROOT")"
      [ "$head" = "$mc" ] || printf 'Moteur : %s → %s\n' "$(court_sha "$head")" "$(court_sha "$mc")"
    fi
  fi
  pc="$(commit_profil)"
  if [ -n "$pc" ]; then
    head="$(tete "$PROFILE")"
    [ "$head" = "$pc" ] || printf 'Profil : %s → %s\n' "$(court_sha "$head")" "$(court_sha "$pc")"
  fi
}

entete() {
  jq -r '"Instantané \(.date), motif \(.motif)\(if .garder then ", gardé" else "" end)"' "$SNAP/manifest.json"
  printf '%s\n' "$SNAP"
}

apercu() {
  local liste
  liste="$(changements)"
  entete
  if [ -z "$liste" ]; then
    echo "Aucun changement : l'état actuel correspond à l'instantané."
  else
    echo "Changements (avant → après) :"
    printf '%s\n' "$liste" | sed 's/^/  /'
  fi
}

# verifier_depot <dépôt> <commit> : essai à blanc de git reset --keep <commit>, sans rien écrire
# dans l'arbre de travail. Code 1 (message affiché) si un changement local serait perdu,
# code 2 (raison dans RAISON) si le dépôt ou le commit manque.
RAISON=""
verifier_depot() {
  local dir="$1" commit="$2" head
  if ! depot "$dir"; then
    RAISON="$(court "$dir") n'est pas un dépôt git"
    return 2
  fi
  head="$(tete "$dir")"
  [ "$head" != "$commit" ] || return 0
  if ! git -C "$dir" cat-file -e "$commit^{commit}" 2>/dev/null; then
    RAISON="commit $(court_sha "$commit") introuvable dans $(court "$dir")"
    return 2
  fi
  # Index à jour d'abord : un fichier seulement touché ne compte pas comme modifié.
  git -C "$dir" update-index -q --refresh >/dev/null 2>&1 || true
  if [ -z "$head" ] || ! git -C "$dir" read-tree -n -m -u HEAD "$commit" >/dev/null 2>&1; then
    err "changement local non sauvegardé dans $(court "$dir") : publie-le ou mets-le de côté, puis relance"
    return 1
  fi
}

reset_depot() {
  local dir="$1" commit="$2" head
  head="$(tete "$dir")"
  [ "$head" != "$commit" ] || return 0
  git -C "$dir" reset -q --keep "$commit" \
    || { err "Retour de $(court "$dir") au commit $(court_sha "$commit") impossible (git reset --keep)."; return 1; }
}

# avant_restauration : instantané de l'état actuel, par une copie de ce script où seul SNAP
# change. Le retour arrière est ainsi réversible. Chemin dans AVANT.
AVANT=""
avant_restauration() {
  local garder="${1:-}" stamp name i=2 line
  stamp="$(date +%Y%m%d-%H%M%S)"
  name="$stamp-avant-restauration"
  mkdir -p "$BACKUP_ROOT"
  until (umask 077; mkdir "$BACKUP_ROOT/$name") 2>/dev/null; do
    [ "$i" -le 99 ] || { err "Impossible de créer l'instantané avant restauration dans $(court "$BACKUP_ROOT")."; exit 1; }
    name="$stamp-avant-restauration-$i"
    i=$((i + 1))
  done
  AVANT="$BACKUP_ROOT/$name"
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      SNAP=*) printf 'SNAP=%q\n' "$AVANT" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < "$SNAP/restaurer.sh" > "$AVANT/restaurer.sh"
  chmod 700 "$AVANT/restaurer.sh"
  if ! bash "$AVANT/restaurer.sh" --capturer avant-restauration $garder; then
    rm -rf "$AVANT"
    err "Instantané de l'état actuel impossible : rien n'a été modifié."
    exit 1
  fi
}

# retirer <chemin> : supprime le chemin s'il est copié dans l'instantané avant-restauration,
# sinon le déplace dans $AVANT/fichiers-retires (noté au manifeste de AVANT, pour qu'une
# restauration de AVANT le remette). Rien n'est perdu.
RETIRES=""
retirer() {
  local p="$1" e rel
  e="$(etat "$p")"
  [ "$e" != absent ] || return 0
  if connu "$p" "$CAPTURES"; then
    rm -rf "$p"
    return 0
  fi
  case "$p" in
    "$H"/*) rel="${p#"$H"/}" ;;
    *) rel="${p#/}" ;;
  esac
  mkdir -p "$(dirname "$AVANT/fichiers-retires/$rel")"
  mv "$p" "$AVANT/fichiers-retires/$rel"
  jq --arg c "$p" --arg e "$e" --arg r "fichiers-retires/$rel" \
    '.retires = ((.retires // []) + [{chemin: $c, etat: $e, copie: $r}])' \
    "$AVANT/manifest.json" > "$AVANT/manifest.json.tmp"
  mv "$AVANT/manifest.json.tmp" "$AVANT/manifest.json"
  RETIRES="$RETIRES$p
"
}

# lier <cible> <lien> : sous Windows, un vrai lien si Windows le permet, sinon une jonction pour
# un dossier, une copie pour un fichier (comme cockpit link).
lier() {
  if MSYS=winsymlinks:nativestrict ln -s "$1" "$2" 2>/dev/null; then return 0; fi
  if [ -d "$1" ]; then
    cmd //c mklink //J "$(cygpath -w "$2")" "$(cygpath -w "$1")" >/dev/null 2>&1 && return 0
    warn "Lien $(court "$2") non recréé : lance cockpit link."
    return 0
  fi
  cp -p "$1" "$2"
}

# marquer_dernier <nom> : ~/.cockpit-backup/dernier désigne cet instantané (jonction sous Windows).
marquer_dernier() {
  local d="$BACKUP_ROOT/dernier"
  if [ "$OS" = windows ]; then
    if [ -L "$d" ]; then cmd //c rmdir "$(cygpath -w "$d")" >/dev/null 2>&1 || rm -f "$d"; fi
    lier "$BACKUP_ROOT/$1" "$d"
  else
    ln -sfn "$1" "$d"
  fi
}

# remettre <état> <copie> <chemin> : la copie de l'instantané, ou rien si le chemin était absent.
remettre() {
  local e="$1" src="$2" p="$3"
  case "$p" in
    "$H"/?*|"$PLIST"|"$STATE"/?*) ;;
    *) warn "Chemin hors du périmètre de Cockpit, ignoré : $p"; return 0 ;;
  esac
  retirer "$p"
  [ "$e" != absent ] || return 0
  mkdir -p "$(dirname "$p")"
  if [ "$OS" = windows ] && [ "$e" = lien ]; then
    lier "$(readlink "$src")" "$p"
  else
    cp -pPR "$src" "$p"
  fi
}

# remettre_mcp <liste actuelle> : MCP écrits par Cockpit remis (voir mcp_remis). Écriture
# atomique, à travers le lien si ~/.claude.json en est un. Rien n'est créé pour rien.
remettre_mcp() {
  local f tmp nouveau
  f="$(fichier_claude)"
  nouveau="$(mcp_remis "$1")"
  [ "$(printf '%s' "$nouveau" | jq -S .)" != "$(mcp_actuel)" ] || return 0
  if [ ! -f "$f" ] && [ "$(printf '%s' "$nouveau" | jq -c .)" = "{}" ]; then return 0; fi
  mkdir -p "$(dirname "$f")"
  tmp="$(mktemp "$f.XXXXXX")"
  if { [ ! -f "$f" ] || cp -p "$f" "$tmp"; } && printf '%s\n' "$nouveau" > "$tmp"; then
    mv "$tmp" "$f"
  else
    rm -f "$tmp"
    err "Écriture de ~/.claude.json impossible : MCP non remis."
    return 1
  fi
}

recharger_launchd() {
  local domain try
  if [ -n "${COCKPIT_SKIP_LAUNCHD:-}" ]; then
    warn "Tâche launchd non rechargée (COCKPIT_SKIP_LAUNCHD)."
    return 0
  fi
  if [ -n "${COCKPIT_SKIP_SCHEDULE:-}" ]; then
    warn "Tâche horaire non rechargée (COCKPIT_SKIP_SCHEDULE)."
    return 0
  fi
  if [ "$OS" = windows ]; then
    if [ -f "$PLIST" ]; then
      schtasks //Create //F //SC HOURLY //TN 'Cockpit\pull' //TR "wscript.exe \"$(cygpath -w "$PLIST")\"" >/dev/null 2>&1 \
        || warn "Tâche planifiée Cockpit\\pull non recréée : lance cockpit setup."
    else
      schtasks //Delete //F //TN 'Cockpit\pull' >/dev/null 2>&1 || true
    fi
    return 0
  fi
  domain="gui/$(id -u)"
  launchctl bootout "$domain/$LABEL" >/dev/null 2>&1 || true
  [ -f "$PLIST" ] || return 0
  # bootout est asynchrone : bootstrap peut échouer un court instant.
  for try in 1 2 3 4 5; do
    if launchctl bootstrap "$domain" "$PLIST" 2>/dev/null; then return 0; fi
    sleep 1
  done
  warn "launchd refuse de recharger $LABEL : lance launchctl bootstrap $domain \"$PLIST\""
}

# fin_restauration <code> : en cas d'échec après le début des changements, le dire.
PARTIEL=""
fin_restauration() {
  [ "$1" -ne 0 ] && [ -n "$PARTIEL" ] || return 0
  err "Restauration partielle : l'état d'avant est gardé dans $AVANT. Pour y revenir : bash \"$AVANT/restaurer.sh\""
}

CAPTURES=""
restaurer() {
  local oui="$1" motif mc pc stash bascule="" liste e src p rep trop plist="" rc moteur_raison="" mcp_liste
  motif="$(jq -r '.motif // ""' "$SNAP/manifest.json")"
  mc="$(jq -r '.moteur.commit // empty' "$SNAP/manifest.json")"
  pc="$(commit_profil)"
  stash="$(jq -r '.profil.stash // empty' "$SNAP/manifest.json")"
  [ ! -d "$SNAP/Cockpit-ancien" ] || bascule=1

  # Essai à blanc en tout premier : rien n'est touché si un dépôt perdrait un changement.
  # Un moteur introuvable ou hors de git n'empêche pas de remettre le reste.
  if [ -z "$bascule" ] && [ -n "$mc" ]; then
    rc=0
    verifier_depot "$ROOT" "$mc" || rc=$?
    case "$rc" in
      0) ;;
      2) moteur_raison="$RAISON"; mc="" ;;
      *) exit 1 ;;
    esac
  fi
  if [ -n "$pc" ]; then
    rc=0
    verifier_depot "$PROFILE" "$pc" || rc=$?
    case "$rc" in
      0) ;;
      2) err "Profil : $RAISON, impossible d'y revenir. Rien n'a été modifié."; exit 1 ;;
      *) exit 1 ;;
    esac
  fi

  liste="$(changements)"
  if [ -z "$liste" ]; then
    entete
    echo "Aucun changement : l'état actuel correspond déjà à l'instantané, rien n'est fait."
    return 0
  fi
  if [ -z "$oui" ]; then
    apercu
    printf 'Restaurer ? [o/N] '
    read -r rep || rep=""
    case "$rep" in
      o|O|oui|Oui|OUI) ;;
      *) echo "Abandon : rien n'a été modifié."; exit 1 ;;
    esac
  fi

  # Une bascule met de côté le moteur actuel (et son profil) : instantané gardé.
  if [ -n "$bascule" ]; then avant_restauration --garder; else avant_restauration; fi
  CAPTURES="$(jq -r '.chemins[] | select(.etat != "absent") | .chemin' "$AVANT/manifest.json")"
  mcp_liste="$AVANT/mcp-claude.list"
  PARTIEL=1
  trap 'fin_restauration $?' EXIT

  trop="$(en_trop)"
  while IFS="$TAB" read -r e src p; do
    identique "$p" "$src" && continue
    [ "$p" != "$PLIST" ] || plist=1
    remettre "$e" "$src" "$p"
  done < <(chemins_instantane)
  if [ -n "$trop" ]; then
    while IFS= read -r p; do retirer "$p"; done <<< "$trop"
  fi
  remettre_mcp "$mcp_liste"

  if [ -n "$bascule" ]; then
    if [ -e "$ROOT" ] || [ -L "$ROOT" ]; then mv "$ROOT" "$AVANT/Cockpit-nouveau"; fi
    mv "$SNAP/Cockpit-ancien" "$ROOT"
  elif [ -n "$mc" ]; then
    reset_depot "$ROOT" "$mc"
  fi
  if [ -n "$pc" ]; then reset_depot "$PROFILE" "$pc"; fi

  if [ -n "$plist" ] || [ -n "$bascule" ]; then recharger_launchd; fi

  mkdir -p "$STATE"
  touch "$STATE/pull.suspendu"
  marquer_dernier "$(basename "$AVANT")"
  PARTIEL=""

  ok "Retour à l'instantané $(basename "$SNAP") :"
  printf '%s\n' "$liste" | sed 's/^/  /'
  if [ -n "$RETIRES" ]; then
    echo "Mis de côté, sans autre copie, dans $AVANT/fichiers-retires :"
    printf '%s' "$RETIRES" | while IFS= read -r p; do printf '  %s\n' "$(court "$p")"; done
  fi
  if [ -n "$moteur_raison" ]; then
    warn "Moteur non remis au commit $(court_sha "$(jq -r '.moteur.commit // empty' "$SNAP/manifest.json")") : $moteur_raison."
  fi
  if [ -n "$stash" ]; then
    echo "Les changements non committés du profil au moment de l'instantané sont gardés : git -C \"$PROFILE\" stash apply $stash"
  fi
  echo "Mises à jour automatiques suspendues. Pour les reprendre : cockpit pull --reprendre"
  echo "Pour annuler ce retour arrière : cockpit restore $(basename "$AVANT") (ou bash \"$AVANT/restaurer.sh\")"
  case "$motif" in
    setup|renew)
      echo "Les jetons machine du trousseau ne sont pas remis : le jeton créé par cockpit $motif reste en place." ;;
  esac
}

exiger_manifeste() {
  [ -f "$SNAP/manifest.json" ] || { err "Instantané incomplet (manifest.json manque) : $SNAP"; exit 1; }
}

case "${1:-}" in
  --capturer)
    trap 'annuler_refs $?' EXIT
    motif="${2:-}"
    [ -n "$motif" ] || { err "Usage : restaurer.sh --capturer <motif> [--garder]"; exit 2; }
    garder=false
    case "${3:-}" in
      --garder) garder=true ;;
      "") ;;
      *) err "Option inconnue : $3"; exit 2 ;;
    esac
    capturer "$motif" "$garder"
    ;;
  --empreinte)
    empreinte
    ;;
  --apercu)
    exiger_manifeste
    apercu
    ;;
  ""|--oui)
    exiger_manifeste
    restaurer "${1:-}"
    ;;
  *)
    err "Usage : restaurer.sh [--oui] | --apercu | --empreinte | --capturer <motif> [--garder]"
    exit 2
    ;;
esac
