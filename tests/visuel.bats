#!/usr/bin/env bats
load helpers

V="$REPO/catalog/visuel/scripts/visuel.sh"
EX="$REPO/catalog/visuel/exemples"

setup() {
  setup_sandbox
  export TMPDIR="$BATS_TEST_TMPDIR/tmp é dir"
  mkdir -p "$TMPDIR"
  D="$BATS_TEST_TMPDIR/d.json"
}

# rendu <gabarit> <json> [options…] : écrit le JSON, lance le rendu, $page reçoit le contenu produit.
rendu() {
  local g="$1"
  printf '%s' "$2" > "$D"
  shift 2
  run "$V" "$g" "$D" "$@"
  page=""
  if [ "$status" -eq 0 ]; then page="$(cat "$output")"; fi
}

# refuse <gabarit> <json> <extrait du message> : code 2 et message qui cite l'extrait, sans trace Python.
refuse() {
  rendu "$1" "$2"
  [ "$status" -eq 2 ] || { echo "code $status : $output"; return 1; }
  [[ "$output" == *"$3"* ]] || { echo "message : $output"; return 1; }
  [[ "$output" != *Traceback* ]]
}

# --- ossature ---

@test "libre : page autonome en cible t3, fragment tel quel, sans titre ni ressource externe" {
  rendu libre '{"titre": "Essai", "html": "<p class=\"v-doux\">Bonjour <b>é</b></p>", "note": "Source : test"}'
  [ "$status" -eq 0 ]
  [[ "$output" == "$TMPDIR/cockpit-visuel/"*"-libre.html" ]]
  [[ "$page" == *'class="cible-t3"'* ]]
  [[ "$page" == *'<p class="v-doux">Bonjour <b>é</b></p>'* ]]
  [[ "$page" == *'<p class="v-note">Source : test</p>'* ]]
  [[ "$page" == *'<title>Essai</title>'* ]]
  [[ "$page" != *'<h1'* ]]
  [[ "$page" != *'http'* ]]
  [[ "$page" != *'<script'* ]]
}

@test "cible navigateur : classe et titre affiché" {
  rendu libre '{"titre": "Essai <1>", "html": "<p>x</p>"}' --cible navigateur
  [ "$status" -eq 0 ]
  [[ "$page" == *'class="cible-navigateur"'* ]]
  [[ "$page" == *'<h1 class="v-titre">Essai &lt;1&gt;</h1>'* ]]
}

@test "--ouvrir : ouvre la page et passe en cible navigateur" {
  stub open 'echo "open $*" >> "$STUB_LOG"'
  rendu libre '{"html": "<p>x</p>"}' --ouvrir
  [ "$status" -eq 0 ]
  [[ "$page" == *'class="cible-navigateur"'* ]]
  grep -qF "open $output" "$STUB_LOG"
}

@test "--sortie : écrit au chemin donné" {
  rendu libre '{"html": "<p>x</p>"}' --sortie "$BATS_TEST_TMPDIR/ma page.html"
  [ "$status" -eq 0 ]
  [ "$output" = "$BATS_TEST_TMPDIR/ma page.html" ]
  [ -f "$BATS_TEST_TMPDIR/ma page.html" ]
}

@test "données lues sur l'entrée standard avec -" {
  run bash -c 'printf "%s" "{\"html\": \"<p>entrée</p>\"}" | "$0" libre -' "$V"
  [ "$status" -eq 0 ]
  grep -qF '<p>entrée</p>' "$output"
}

@test "fichier de données avec marque d'ordre d'octets accepté, fichier non UTF-8 refusé" {
  printf '\357\273\277{"html": "<p>x</p>"}' > "$D"
  run "$V" libre "$D"
  [ "$status" -eq 0 ]
  printf '{"html": "\351"}' > "$D"
  run "$V" libre "$D"
  [ "$status" -eq 2 ]
  [[ "$output" == *"UTF-8 attendu"* && "$output" != *Traceback* ]]
}

@test "usage et données invalides : code 2 et message" {
  run "$V"
  [ "$status" -eq 2 ]
  refuse camembert '{}' 'Gabarit inconnu : camembert'
  [[ "$output" == *comparaison* ]]
  run "$V" libre "$BATS_TEST_TMPDIR/absent.json"
  [ "$status" -eq 2 ]
  [[ "$output" == *"introuvable"* ]]
  refuse libre '{"html": ' 'JSON invalide'
  refuse libre '["a"]' 'objet JSON'
  refuse libre '{}' 'html'
  refuse libre '{"html": 3}' 'html'
  refuse libre '{"html": "<p>x</p>", "titre": ["a"]}' 'titre'
}

@test "les pages de plus de sept jours sont retirées, les récentes gardées" {
  mkdir -p "$TMPDIR/cockpit-visuel"
  touch -t 202001010000 "$TMPDIR/cockpit-visuel/vieille.html"
  touch -t 202001010000 "$TMPDIR/cockpit-visuel/vieille.png"
  touch "$TMPDIR/cockpit-visuel/recente.html"
  rendu libre '{"html": "<p>x</p>"}'
  [ "$status" -eq 0 ]
  [ ! -e "$TMPDIR/cockpit-visuel/vieille.html" ]
  [ ! -e "$TMPDIR/cockpit-visuel/vieille.png" ]
  [ -e "$TMPDIR/cockpit-visuel/recente.html" ]
}

@test "aucun __pycache__ laissé dans le skill" {
  rendu libre '{"html": "<p>x</p>"}'
  [ "$status" -eq 0 ]
  [ -z "$(find "$REPO/catalog/visuel" -name __pycache__)" ]
}

@test "chaque exemple produit une page sans ressource externe ni script" {
  local f g n=0
  for f in "$EX"/*.json; do
    g="$(basename "$f" .json)"
    case "$g" in graphique-*) g=graphique ;; esac
    run "$V" "$g" "$f"
    [ "$status" -eq 0 ] || { echo "$f : $output"; return 1; }
    if grep -qE 'https?://|<script|<link|@import|url\([^#]' "$output"; then echo "ressource externe : $f"; return 1; fi
    n=$((n + 1))
  done
  [ "$n" -ge 1 ]
}

@test "le code Python se lit avec Python 3.8" {
  local f
  for f in "$REPO"/catalog/visuel/scripts/rendre.py "$REPO"/catalog/visuel/scripts/gabarits/*.py; do
    run python3 -B -c 'import ast, sys; ast.parse(open(sys.argv[1], encoding="utf-8").read(), feature_version=(3, 8))' "$f"
    [ "$status" -eq 0 ] || { echo "$f : $output"; return 1; }
  done
}

# --- gabarits ---

@test "comparaison : options, critères, tons et option recommandée" {
  run "$V" comparaison "$EX/comparaison.json"
  [ "$status" -eq 0 ]
  page="$(cat "$output")"
  [[ "$page" == *'Plateforme gérée'* ]]
  [[ "$page" == *'Recommandée'* ]]
  [[ "$page" == *'Coût mensuel'* ]]
  [[ "$page" == *'t-erreur'* ]]
  [ "$(grep -o 'class="v-carte reco"' <<< "$page" | wc -l | tr -d ' ')" -eq 1 ]
  [ "$(grep -oE 'class="v-carte[ "]' <<< "$page" | wc -l | tr -d ' ')" -eq 3 ]
}

@test "comparaison : données refusées avec le chemin du champ" {
  refuse comparaison '{"options": ["A"], "criteres": []}' 'options : au moins 2'
  refuse comparaison '{"options": "A, B", "criteres": []}' 'options : liste attendue'
  refuse comparaison '{"options": ["A", "B"]}' 'criteres : champ obligatoire absent'
  refuse comparaison '{"options": ["A", "B"], "criteres": [{"nom": "Prix", "valeurs": ["1", "2"]}, {"nom": "Délai", "valeurs": ["1"]}]}' 'criteres[1].valeurs : 2 valeurs attendues'
  refuse comparaison '{"options": ["A", "B"], "criteres": [{"nom": "Prix", "valeurs": ["1", {"texte": "2", "ton": "super"}]}]}' 'criteres[0].valeurs[1].ton'
  refuse comparaison '{"options": ["A", "B"], "criteres": ["Prix"]}' 'criteres[0] : objet attendu'
}

@test "le texte des données est échappé" {
  rendu comparaison '{"options": ["<b>A</b>", "B & C"], "criteres": [{"nom": "<script>x</script>", "valeurs": ["\"1\"", "2"]}]}'
  [ "$status" -eq 0 ]
  [[ "$page" == *'&lt;b&gt;A&lt;/b&gt;'* ]]
  [[ "$page" == *'B &amp; C'* ]]
  [[ "$page" == *'&lt;script&gt;'* ]]
  [[ "$page" != *'<script'* ]]
  rendu etat '{"elements": [{"nom": "<i>n</i>", "statut": "ok", "detail": "<u>d</u>", "valeur": "<s>v</s>"}], "note": "<em>n</em>"}'
  [ "$status" -eq 0 ]
  [[ "$page" != *'<i>n'* && "$page" != *'<u>'* && "$page" != *'<s>'* && "$page" != *'<em>'* ]]
}

@test "avant-apres : libellés, valeurs et type déduit" {
  run "$V" avant-apres "$EX/avant-apres.json"
  [ "$status" -eq 0 ]
  page="$(cat "$output")"
  [[ "$page" == *'203.0.113.10'* && "$page" == *'203.0.113.42'* ]]
  [[ "$page" == *'Modification'* && "$page" == *'Ajout'* && "$page" == *'Suppression'* ]]
  refuse avant-apres '{"changements": [{"libelle": "x"}]}' 'changements[0] : avant ou apres obligatoire'
  refuse avant-apres '{"changements": [{"avant": "1", "apres": "2"}]}' 'changements[0].libelle'
  refuse avant-apres '{"changements": [{"libelle": "x", "avant": "1", "type": "fusion"}]}' 'changements[0].type'
}

@test "etat : statuts avec libellé et résumé en tête" {
  run "$V" etat "$EX/etat.json"
  [ "$status" -eq 0 ]
  page="$(cat "$output")"
  [[ "$page" == *'2 OK'* && "$page" == *'1 alerte'* && "$page" == *'1 erreur'* && "$page" == *'1 inconnu'* ]]
  [[ "$page" == *'API interne'* && "$page" == *'Aucune réponse depuis 12 minutes'* && "$page" == *'503'* ]]
  refuse etat '{"elements": [{"nom": "a", "statut": "vert"}]}' 'elements[0].statut : « vert » inconnu'
  refuse etat '{"elements": [{"statut": "ok"}]}' 'elements[0].nom'
  refuse etat '{"elements": []}' 'elements : au moins 1'
}

@test "etapes : titres, statuts et statut par défaut" {
  run "$V" etapes "$EX/etapes.json"
  [ "$status" -eq 0 ]
  page="$(cat "$output")"
  [[ "$page" == *'Fait'* && "$page" == *'En cours'* && "$page" == *'À faire'* && "$page" == *'Bloqué'* ]]
  [[ "$page" == *'18 tables sur 31 comparées'* ]]
  rendu etapes '{"titre": "", "note": "", "etapes": [{"titre": "Seule", "detail": ""}]}'
  [ "$status" -eq 0 ]
  [[ "$page" == *'À faire'* ]]
  refuse etapes '{"etapes": [{"titre": "x", "statut": "fini"}]}' 'etapes[0].statut'
  rendu etapes '{"etapes": [{"titre": "x", "statut": "en-cours", "avancement": 58}]}'
  [ "$status" -eq 0 ]
  [[ "$page" == *'58%'* && "$page" == *'v-route'* ]]
  refuse etapes '{"etapes": [{"titre": "x", "avancement": 120}]}' 'etapes[0].avancement'
}

@test "etapes : au-delà de six, la liste reste verticale" {
  rendu etapes '{"etapes": [{"titre": "1"}, {"titre": "2"}, {"titre": "3"}, {"titre": "4"}, {"titre": "5"}, {"titre": "6"}, {"titre": "7"}]}'
  [ "$status" -eq 0 ]
  [[ "$page" != *'class="v-etapes-liste v-route"'* ]]
}

@test "etat : les erreurs passent en tête et en grand, même données en dernier" {
  rendu etat '{"elements": [{"nom": "Aaa", "statut": "ok"}, {"nom": "Bbb", "statut": "erreur"}]}'
  [ "$status" -eq 0 ]
  [[ "$page" == *'Bbb'*'Aaa'* && "$page" == *'v-tuile grande t-erreur'* ]]
}

@test "graphique : barres et lignes avec séries, catégories, valeurs et unité" {
  run "$V" graphique "$EX/graphique-barres.json"
  [ "$status" -eq 0 ]
  page="$(cat "$output")"
  [[ "$page" == *'Recherche'* && "$page" == *'12’480 visites'* ]]
  run "$V" graphique "$EX/graphique-lignes.json"
  [ "$status" -eq 0 ]
  page="$(cat "$output")"
  [[ "$page" == *'<polyline'* && "$page" == *'Boutique'* && "$page" == *'760 ms'* && "$page" == *'Dim'* ]]
}

@test "graphique : valeurs nulles, négatives et décimales acceptées" {
  rendu graphique '{"categories": ["a", "b"], "series": [{"nom": "s", "valeurs": [0, 0]}]}'
  [ "$status" -eq 0 ]
  rendu graphique '{"type": "lignes", "categories": ["a"], "series": [{"nom": "s", "valeurs": [5]}]}'
  [ "$status" -eq 0 ]
  rendu graphique '{"unite": "%", "categories": ["a", "b"], "series": [{"nom": "s", "valeurs": [-4, 12.5]}]}'
  [ "$status" -eq 0 ]
  [[ "$page" == *'12,5%'* && "$page" == *'-4%'* && "$page" == *'v-g-zero'* ]]
  rendu graphique '{"type": "lignes", "categories": ["a", "b"], "series": [{"nom": "s", "valeurs": [-3, -3]}]}'
  [ "$status" -eq 0 ]
}

@test "graphique : données refusées" {
  refuse graphique '{"categories": ["a"], "series": [{"nom": "1", "valeurs": [1]}, {"nom": "2", "valeurs": [1]}, {"nom": "3", "valeurs": [1]}, {"nom": "4", "valeurs": [1]}, {"nom": "5", "valeurs": [1]}, {"nom": "6", "valeurs": [1]}, {"nom": "7", "valeurs": [1]}]}' 'series : 6 éléments au plus'
  refuse graphique '{"categories": ["a", "b"], "series": [{"nom": "s", "valeurs": [1]}]}' 'series[0].valeurs : 2 valeurs attendues'
  refuse graphique '{"categories": ["a"], "series": [{"nom": "s", "valeurs": ["12"]}]}' 'series[0].valeurs[0] : nombre attendu'
  refuse graphique '{"categories": ["a"], "series": [{"nom": "s", "valeurs": [Infinity]}]}' 'series[0].valeurs[0] : nombre attendu'
  refuse graphique '{"categories": ["a"], "series": [{"nom": "s", "valeurs": [NaN]}]}' 'series[0].valeurs[0] : nombre attendu'
  refuse graphique '{"type": "camembert", "categories": ["a"], "series": [{"nom": "s", "valeurs": [1]}]}' 'type : « camembert » inconnu'
}

@test "schema : boîtes, liens, libellés et groupes" {
  run "$V" schema "$EX/schema.json"
  [ "$status" -eq 0 ]
  page="$(cat "$output")"
  [[ "$page" == *'<svg'* && "$page" == *'Site de vente'* && "$page" == *'redirection'* && "$page" == *'Service externe'* ]]
  [ "$(grep -o 'class="v-s-lien"' <<< "$page" | wc -l | tr -d ' ')" -eq 6 ]
  rendu schema '{"noeuds": [{"id": "a", "libelle": "Seul"}]}'
  [ "$status" -eq 0 ]
}

@test "schema : données refusées avec l'id fautif" {
  refuse schema '{"noeuds": [{"id": "a", "libelle": "A"}, {"id": "a", "libelle": "B"}]}' 'noeuds[1].id : « a » déjà utilisé'
  refuse schema '{"noeuds": [{"id": "a", "libelle": "A"}], "liens": [{"de": "a", "vers": "zz"}]}' "liens[0].vers : aucun nœud n'a l'id « zz »"
  refuse schema '{"noeuds": [{"id": "a", "libelle": "A", "niveau": "haut"}]}' 'noeuds[0].niveau'
  refuse schema '{"noeuds": [{"id": "a", "libelle": "A"}], "liens": [{"de": "a", "vers": "a"}]}' 'lui-même'
  refuse schema '{"noeuds": [{"id": "a", "libelle": "A"}], "liens": "a-b"}' 'liens : liste attendue'
}

@test "schema : icône, détail et flux animés" {
  rendu schema '{"noeuds": [{"id": "a", "libelle": "Site", "icone": "globe", "detail": "vend"}, {"id": "b", "libelle": "Base", "niveau": 1}], "liens": [{"de": "a", "vers": "b"}]}'
  [ "$status" -eq 0 ]
  [[ "$page" == *'v-icone'* && "$page" == *'>vend<'* && "$page" == *'<animateMotion'* ]]
  refuse schema '{"noeuds": [{"id": "a", "libelle": "A", "icone": "licorne"}]}' 'noeuds[0].icone : « licorne » inconnu'
}

@test "illustration : scène avec acteurs, flux et réponse" {
  run "$V" illustration "$EX/illustration.json"
  [ "$status" -eq 0 ]
  page="$(cat "$output")"
  [[ "$page" == *'tout près'* && "$page" == *'Serveur'* && "$page" == *'première visite'* ]]
  [ "$(grep -o '<animateMotion' <<< "$page" | wc -l | tr -d ' ')" -eq 2 ]
  [[ "$page" == *'prefers-reduced-motion'* ]]
}

@test "illustration : données refusées" {
  refuse illustration '{}' 'acteurs ou image'
  refuse illustration '{"acteurs": [{"id": "a", "icone": "globe", "nom": "A"}]}' 'acteurs : au moins 2'
  refuse illustration '{"acteurs": [{"id": "a", "icone": "x", "nom": "A"}, {"id": "b", "icone": "globe", "nom": "B"}]}' 'acteurs[0].icone'
  refuse illustration '{"acteurs": [{"id": "a", "icone": "globe", "nom": "A"}, {"id": "a", "icone": "globe", "nom": "B"}]}' 'acteurs[1].id'
  refuse illustration '{"acteurs": [{"id": "a", "icone": "globe", "nom": "A"}, {"id": "b", "icone": "globe", "nom": "B"}], "flux": [{"de": "a", "vers": "z"}]}' 'flux[0].vers'
  refuse illustration '{"acteurs": [{"id": "a", "icone": "globe", "nom": "Un nom beaucoup trop long pour tenir"}, {"id": "b", "icone": "globe", "nom": "B"}]}' 'acteurs[0].nom : 18 caractères au plus'
}

@test "illustration : image générée, chemin absolu dans le fil et adresse de fichier dans le navigateur" {
  local img="$BATS_TEST_TMPDIR/mon image.png"
  printf 'x' > "$img"
  rendu illustration "{\"image\": \"$img\", \"titre\": \"Le cache\", \"reponse\": \"Tout près.\"}"
  [ "$status" -eq 0 ]
  [[ "$page" == *"src=\"$img\""* && "$page" == *'alt="Le cache"'* ]]
  rendu illustration "{\"image\": \"$img\"}" --cible navigateur
  [ "$status" -eq 0 ]
  [[ "$page" == *'src="file:///'*'mon%20image.png"'* ]]
  refuse illustration '{"image": "/absent/x.png"}' 'image : fichier introuvable'
  refuse illustration '{"image": "x.png"}' 'image : chemin absolu'
}

@test "schema : un lien qui saute une boîte sur la dernière rangée n'est pas coupé" {
  rendu schema '{"noeuds": [{"id": "a", "libelle": "A"}, {"id": "b", "libelle": "B"}, {"id": "c", "libelle": "C"}], "liens": [{"de": "a", "vers": "c", "libelle": "saut"}]}'
  [ "$status" -eq 0 ]
  local h y
  h="$(sed -n 's/.*<svg class="v-schema-svg" width="[0-9]*" height="\([0-9]*\)".*/\1/p' <<< "$page")"
  y="$(sed -n 's/.*class="v-s-etiquette" x="[0-9.]*" y="\([0-9]*\).*/\1/p' <<< "$page")"
  [ "$y" -lt "$h" ] || { echo "libellé à $y, hauteur $h"; return 1; }
}

@test "les dessins ont un texte équivalent pour les lecteurs d'écran" {
  run "$V" illustration "$EX/illustration.json"
  grep -qF 'aria-label="Toi, Cache, Serveur. Toi vers Cache : visites suivantes. Toi vers Serveur : première visite."' "$output"
  run "$V" schema "$EX/schema.json"
  grep -qF 'Navigateur du client vers Site de vente : HTTPS.' "$output"
  rendu etapes '{"etapes": [{"titre": "x", "statut": "en-cours", "avancement": 58}]}'
  [[ "$page" == *'<div class="v-etape-puce">58%</div>'* ]]
}

# --- skill et catalogue ---

@test "SKILL.md liste les icônes disponibles et sa description reste sous la limite" {
  local i
  for i in $(python3 -B -c 'import sys; sys.path.insert(0, sys.argv[1]); from gabarits.icones import ICONES; print(*ICONES)' "$REPO/catalog/visuel/scripts"); do
    grep -qF "\`$i\`" "$REPO/catalog/visuel/SKILL.md" || { echo "icône absente : $i"; return 1; }
  done
  run python3 -c 'import sys; d=[l for l in open(sys.argv[1], encoding="utf-8") if l.startswith("description:")][0]; sys.exit(len(d) > 1024)' "$REPO/catalog/visuel/SKILL.md"
  [ "$status" -eq 0 ]
}

@test "les instructions communes demandent de montrer plutôt que d'écrire" {
  grep -qF 'skill `visuel`' "$REPO/instructions/base.md"
}

@test "SKILL.md décrit chaque gabarit, et chaque gabarit a un exemple" {
  local g
  for g in comparaison avant-apres etat etapes graphique schema illustration libre; do
    grep -qF "\`$g\`" "$REPO/catalog/visuel/SKILL.md" || { echo "gabarit absent de SKILL.md : $g"; return 1; }
    ls "$EX/$g"*.json >/dev/null 2>&1 || { echo "exemple absent : $g"; return 1; }
    refuse "$g" '[]' 'objet JSON'
  done
  refuse inconnu '{}' 'comparaison, avant-apres, etat, etapes, graphique, schema, illustration, libre'
}

@test "le skill est dans l'index du catalogue, sans secret ni signal" {
  run jq -e '.[] | select(.id == "visuel") | .type == "skill" and .secrets == [] and .replaces_mcp == []
    and (.signals | [.apps, .brew, .cli, .mcp] | add == []) and (.os == null)' "$REPO/catalog/index.json"
  [ "$status" -eq 0 ]
}

@test "le skill ne contient aucun tiret long ni point-virgule hors code" {
  run grep -n '—' -r "$REPO/catalog/visuel"
  [ "$status" -eq 1 ]
  run bash -c 'awk "/^\`\`\`/{c=!c;next} !c" "$0" | sed "s/\`[^\`]*\`//g" | grep -n ";"' "$REPO/catalog/visuel/SKILL.md"
  [ "$status" -eq 1 ]
}
