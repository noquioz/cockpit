---
name: visuel
description: Montrer plutôt qu'écrire. Utiliser AVANT de rédiger toute réponse qui ferait un pavé de texte, dès qu'elle explique une idée ou un fonctionnement (« c'est quoi », « comment ça marche », « pourquoi »), compare des options, montre un changement avant → après, donne l'état de plusieurs éléments (sites, serveurs, tests, tâches), décrit un processus ou un plan, présente des chiffres, ou relie des composants (architecture, flux). Produit une illustration animée ou un visuel standard à partir de données JSON, affiché dans le fil (T3 Code) ou dans le navigateur (Claude Code, Codex), et l'accompagne d'une image générée quand une métaphore aide à comprendre un concept. Aussi quand l'utilisateur tape /visuel ou demande un schéma, un graphique, une illustration, un tableau comparatif ou « montre-moi ».
argument-hint: "[sujet à montrer, facultatif]"
---

# Visuel

Moins de texte, plus de visuel. Dès qu'une réponse peut se voir, montre-la à la place d'un long texte. Tu n'écris pas de HTML : tu choisis un gabarit, tu fournis des données JSON, et un script produit la page.

## Quand afficher

| La réponse contient | Gabarit |
|---|---|
| Une idée, un fonctionnement ou une cause à expliquer | `illustration` |
| Deux options ou plus comparées sur plusieurs critères | `comparaison` |
| Un changement à confirmer ou à expliquer | `avant-apres` |
| L'état de trois éléments ou plus | `etat` |
| Un processus ou un plan de quatre étapes ou plus | `etapes` |
| Des chiffres avec une tendance ou une comparaison | `graphique` |
| Des composants reliés entre eux | `schema` |
| Un cas visuel qu'aucun gabarit ne couvre | `libre` |

## Quand rester en texte

- La réponse tient en trois phrases ou moins.
- C'est du code, une commande, un texte à copier ou un message à relire.
- L'utilisateur a demandé une réponse courte, ou a écrit « en texte ».
- Tu tournes sans écran : session distante, tâche planifiée, sous-agent.

Dans le doute, montre. Si la réponse mêle plusieurs sujets, montre le plus important et propose le reste en une phrase.

## Règles

- Un seul visuel par réponse, sauf demande contraire.
- Le texte qui accompagne le visuel tient en deux phrases : la conclusion, puis ce que tu attends de l'utilisateur. Ne répète pas ce que le visuel montre. Une réserve importante (risque, coût, incertitude) se dit toujours, même si elle ajoute une phrase.
- Dans le visuel aussi, peu de mots : deux à quatre par libellé, un détail seulement s'il apporte quelque chose. Retire un élément plutôt que de tout montrer.
- N'invente aucune donnée pour remplir un gabarit. Une valeur inconnue reste absente, ou prend le statut `inconnu`.
- `/visuel` force un visuel pour le sujet donné, ou pour ta dernière réponse s'il n'y a pas d'argument.

## Produire la page

```bash
~/Cockpit/catalog/visuel/scripts/visuel.sh <gabarit> - <<'JSON'
{ … données … }
JSON
```

Le script affiche le chemin de la page produite. Le second argument est `-` pour lire les données sur l'entrée standard, ou le chemin d'un fichier JSON.

| Option | Effet |
|---|---|
| `--cible t3` | Page sans fond, sans marge et sans titre, pour l'affichage dans le fil. Valeur par défaut. |
| `--cible navigateur` | Page complète, avec titre, fond et marges, en clair ou en sombre selon le système. |
| `--ouvrir` | Ouvre la page dans le navigateur par défaut, en cible `navigateur`. |
| `--sortie <fichier>` | Écrit la page à cet endroit plutôt que dans le dossier temporaire. |

Code 2 : données refusées. Le message nomme le champ fautif (`criteres[1].valeurs : 3 valeurs attendues…`). Corrige et relance une fois. Au second échec, réponds en texte.

Code 3 : Python 3 absent. Dis-le une fois, puis réponds en texte.

## Afficher

**Dans T3 Code** (les outils `html_preview` et `html_render` existent) :

1. Lance le script, sans option de cible.
2. `html_preview` avec `path` = le chemin affiché. Regarde l'image, relève `contentHeight`.
3. `html_render` avec le même `path`, `height` = `contentHeight`, et `title` = le titre du visuel.

Si l'aperçu est vide ou signale une erreur, réponds en texte et dis-le.

**Dans Claude Code hors T3 Code et dans Codex** : lance le script avec `--ouvrir`, puis donne le chemin de la page dans ta réponse.

**Sans écran, ou si l'ouverture échoue** : réponds en texte. Ne réessaie pas en boucle.

## Ajouter une image générée

Seulement avec le gabarit `illustration`, quand deux conditions sont réunies :

- la réponse explique un **concept** qu'une métaphore concrète rend plus clair (un cache est une étagère à portée de main, un pare-feu est un videur à l'entrée),
- un skill `image` est disponible, avec un moteur compris dans un abonnement.

Jamais pour un état, des chiffres, un changement ou une décision, ni pour un simple dessin décoratif. Jamais de moteur payant de ta propre initiative.

1. Affiche d'abord la scène animée : l'utilisateur a sa réponse sans attendre.
2. Lance la génération en arrière-plan en suivant le skill `image`. Fichier à écrire : un chemin absolu dans le même dossier que la page produite, en `.png`.
3. Prompt en anglais : la métaphore, trois ou quatre éléments au plus, puis `Minimalist isometric 3D illustration, landscape 16:9, soft clay-like matte shapes, generous empty space, soft studio lighting, deep near-black navy background, accents of electric blue, warm orange and mint green. Absolutely no text, no letters, no numbers, no logos.` Le prompt part chez un service externe : ni nom de personne, de client ou de projet, ni donnée privée.
4. À l'arrivée, regarde l'image. Si elle est juste, affiche-la avec le gabarit `illustration` et son champ `image`, sans refaire l'explication. Si elle trompe ou si la génération échoue, n'affiche rien et n'insiste pas : la scène suffit.

## Quand une décision est attendue

Le visuel montre, le chat décide. Affiche le visuel, puis pose la question avec le mécanisme de questions à choix de l'outil (`AskUserQuestion` dans Claude Code, son équivalent dans Codex, sinon une question numérotée). La question doit se comprendre seule, sans le visuel sous les yeux.

Avant une action qui écrit, envoie, supprime, redémarre ou coûte, le gabarit `avant-apres` sert à montrer l'effet. Il ne remplace pas la confirmation explicite de l'utilisateur.

## Gabarits

Tous acceptent `titre` et `note` (une ligne discrète en bas), facultatifs. Tout texte est affiché tel quel, sans mise en forme : pas de Markdown ni de HTML, sauf dans `libre`. Un exemple complet de chaque gabarit se trouve dans `~/Cockpit/catalog/visuel/exemples/`.

### `comparaison`

```json
{
  "titre": "Où héberger l'application",
  "options": ["Serveur dédié", {"nom": "Plateforme gérée", "recommandee": true}],
  "criteres": [
    {"nom": "Coût mensuel", "valeurs": [{"texte": "40 CHF", "ton": "moyen"}, {"texte": "25 CHF", "ton": "bon"}]},
    {"nom": "Sauvegardes", "valeurs": ["À configurer", "Quotidiennes"]}
  ]
}
```

Une carte par option. Le premier critère s'affiche en grand sur chaque carte : mets-y le plus décisif, avec des valeurs courtes (un prix, un délai). Vise trois à cinq critères. Deux à cinq options. Chaque critère a une valeur par option, dans le même ordre. `ton` : `bon`, `moyen` ou `mauvais`, facultatif. Une seule option recommandée, et seulement si tu en recommandes une.

### `avant-apres`

```json
{
  "changements": [
    {"libelle": "Durée de vie (TTL)", "avant": "3600 s", "apres": "300 s"},
    {"libelle": "Enregistrement CNAME www", "apres": "exemple.test."},
    {"libelle": "Ancien enregistrement TXT", "avant": "verification=abc123"}
  ]
}
```

`avant` seul : suppression. `apres` seul : ajout. Les deux : modification. `type` (`ajout`, `modification`, `suppression`) ne sert qu'à forcer un autre libellé.

### `etat`

```json
{
  "elements": [
    {"nom": "Site vitrine", "statut": "ok", "valeur": "182 ms", "detail": "Certificat valable 71 jours"},
    {"nom": "API interne", "statut": "erreur", "valeur": "503"}
  ]
}
```

`statut` : `ok`, `alerte`, `erreur` ou `inconnu`. `valeur` et `detail` sont facultatifs. Un résumé par statut s'affiche en tête. Les éléments à problème passent en premier tout seuls, et une ou deux erreurs s'affichent en grand. `valeur` courte : un chiffre ou un mot.

### `etapes`

```json
{
  "etapes": [
    {"titre": "Sauvegarde complète", "statut": "fait", "detail": "Archive vérifiée"},
    {"titre": "Contrôle des données", "statut": "en-cours", "avancement": 58},
    {"titre": "Bascule de l'application"}
  ]
}
```

`statut` : `fait`, `en-cours`, `a-faire` (par défaut) ou `bloque`. `detail` est facultatif. `avancement` (0 à 100) s'affiche dans la pastille d'une étape en cours, seulement si tu connais le chiffre réel. Jusqu'à six étapes, elles forment un parcours. Au-delà, une liste verticale.

### `graphique`

```json
{
  "type": "lignes",
  "unite": "ms",
  "categories": ["Lun", "Mar", "Mer"],
  "series": [
    {"nom": "Site vitrine", "valeurs": [182, 176, 190]},
    {"nom": "Boutique", "valeurs": [420, 435, 410]}
  ]
}
```

`type` : `barres` (par défaut) pour comparer des catégories, `lignes` pour une évolution dans le temps. Une à six séries, une à vingt-quatre catégories, une valeur numérique par catégorie dans chaque série. `unite` est facultative. En lignes, la dernière valeur de chaque série s'affiche en grand, avec son évolution depuis la première.

### `schema`

```json
{
  "noeuds": [
    {"id": "site", "libelle": "Site de vente", "icone": "boutique", "niveau": 0, "groupe": "Application"},
    {"id": "api", "libelle": "API des commandes", "icone": "eclair", "detail": "valide", "niveau": 1, "groupe": "Application"},
    {"id": "base", "libelle": "Base de données", "niveau": 2, "groupe": "Données"}
  ],
  "liens": [
    {"de": "site", "vers": "api", "libelle": "commande"},
    {"de": "api", "vers": "base"}
  ]
}
```

`niveau` range les boîtes de haut en bas : 0 en haut, les boîtes d'un même niveau côte à côte. Donne un niveau plus grand à ce qui vient après ou en dessous. Quatre boîtes au plus par niveau pour rester lisible, trente au total. Relie de préférence des niveaux voisins : une flèche qui saute un niveau peut passer derrière une boîte. `groupe` colore la boîte et crée une légende. `icone` (liste sous `illustration`) et `detail` (trois mots) sont facultatifs. Libellés courts : trois ou quatre mots.

### `illustration`

```json
{
  "titre": "C'est quoi un cache ?",
  "reponse": "Une copie gardée tout près, pour ne pas refaire le long trajet.",
  "acteurs": [
    {"id": "toi", "icone": "personne", "nom": "Toi"},
    {"id": "cache", "icone": "eclair", "nom": "Cache", "detail": "copie toute proche", "ton": "bon"},
    {"id": "serveur", "icone": "serveur", "nom": "Serveur", "detail": "loin et occupé", "ton": "moyen"}
  ],
  "flux": [
    {"de": "toi", "vers": "cache", "texte": "visites suivantes", "ton": "bon", "vitesse": "rapide"},
    {"de": "toi", "vers": "serveur", "texte": "première visite", "ton": "moyen", "vitesse": "lent"}
  ]
}
```

Une scène : deux à cinq acteurs en ligne, dans l'ordre du trajet, et jusqu'à huit flux animés entre eux. `reponse` est la conclusion, en une phrase de 140 caractères au plus. `nom` : 18 caractères au plus, `detail` : 22, `texte` d'un flux : 30. `ton` : `bon`, `moyen`, `mauvais` ou `neutre`. `vitesse` : `rapide`, `normal` (par défaut) ou `lent`, pour faire sentir une différence de durée. Choisis des acteurs concrets plutôt que des notions abstraites.

Icônes : `personne`, `equipe`, `robot`, `globe`, `ecran`, `telephone`, `serveur`, `base`, `cloud`, `eclair`, `engrenage`, `code`, `mail`, `message`, `cle`, `cadenas`, `bouclier`, `boutique`, `panier`, `carte`, `argent`, `camion`, `montagne`, `imprimante`, `maison`, `document`, `dossier`, `livre`, `image`, `calendrier`, `horloge`, `loupe`, `graphique`, `ampoule`, `fusee`, `coeur`, `lien`, `alerte`, `coche`.

Pour une image générée, remplace `acteurs` et `flux` par son chemin absolu : `{"titre": "…", "reponse": "…", "image": "/chemin/absolu/cache.png"}`.

### `libre`

```json
{"titre": "…", "html": "<p>Fragment HTML</p>"}
```

Seulement quand aucun autre gabarit ne convient. Le fragment suit ces règles :

- aucune couleur en dur : uniquement les variables `--v-doux`, `--v-trait`, `--v-accent`, `--v-ok`, `--v-alerte`, `--v-erreur`, `--v-info` et `--v-c1` à `--v-c6`,
- classes prêtes : `v-doux` (texte discret), `v-badge` avec `t-ok`, `t-alerte`, `t-erreur`, `t-info` ou `t-neutre`, `v-table`, `v-defile` (défilement horizontal),
- ni fond ni bordure sur l'élément extérieur, largeurs fluides, pas d'unité `vh`,
- aucune ressource externe et aucun script.
