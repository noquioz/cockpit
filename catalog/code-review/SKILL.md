---
name: code-review
description: Code review structuré en français — analyse le diff (branche ou non-committé) ou un chemin donné, classe les issues par sévérité (Critique/Important/Mineur), applique automatiquement les corrections qui ne demandent aucune décision, puis crée (ou met à jour) la PR. Avec `--auto`, corrige tous les bugs, attend la CI et merge sur la branche de base en ne posant de question que si c'est vraiment important. QA navigateur en option (`--qa`). Déclencher pour toute demande de review de code.
argument-hint: "[chemin|diff|branch] [--auto] [--no-pr] [--dry-run] [--qa]"
---

Effectue un code review sur le scope déterminé par `$ARGUMENTS`, applique
automatiquement les corrections qui ne nécessitent pas l'intervention de
l'utilisateur, puis crée la PR. Sortie en français, concise, actionnable.

## 0. Modes et flags

Flags (à retirer de `$ARGUMENTS` avant de déterminer le scope, combinables) :

- *(aucun flag)* — **mode par défaut** : review + corrections `[auto]` +
  création ou mise à jour de la PR (section 7). Les issues `[à valider]` sont
  listées dans le rapport et dans la PR, pas appliquées.
- `--auto` — **mode autonome** : review + correction de **tous** les bugs
  (y compris `[à valider]`, selon la section 6) + PR + attente de la CI +
  merge sur la base. Ne pose une question que dans les cas de la section 6.2.
- `--no-pr` — ancien comportement : corrections dans le working tree
  uniquement, aucune opération git (ni commit, ni branche, ni PR).
- `--dry-run` — ne rien modifier, aucune opération git (sections 5 à 7
  ignorées). Prioritaire sur tous les autres flags.
- `--qa` — ajouter une QA navigateur sur le scope (section 8). Sans ce flag,
  aucune QA n'est lancée.

Formulations en langage naturel : si `$ARGUMENTS` contient une demande
explicite de merge ou de tout corriger (« merge », « fix tout », « corrige
tout », « auto », « ship », « jusqu'au merge »…) → `--auto`. « sans PR », « pas de PR »,
« ne commit pas » → `--no-pr`. Retirer ces formulations avant de déterminer le
scope. S'il ne reste rien, scope par défaut.

Afficher une ligne `Mode : <défaut | auto | no-pr | dry-run>[ + qa]`.

## 1. Scope

1. Si `$ARGUMENTS` est un chemin existant (fichier ou dossier) → scope = ce
   chemin. Lister les fichiers concernés.
2. Si `$ARGUMENTS == "branch"` → diff de la branche courante contre la base :
   détecter la base via `git symbolic-ref --quiet --short refs/remotes/origin/HEAD`
   (strip `origin/`, fallback `main` puis `master`), puis
   `git diff <base>...HEAD` + modifications non committées (`git diff HEAD`) +
   fichiers untracked (`git ls-files --others --exclude-standard`).
3. Sinon (vide, ou `diff`) → travail non committé : `git status --short`,
   `git diff`, `git diff --staged`. Si rien n'est en cours mais que la branche
   courante (≠ base) a des commits d'avance sur la base → basculer sur le scope
   `branch` et l'indiquer.

Si le repo n'est pas un dépôt git ET que `$ARGUMENTS` n'est pas un chemin,
stopper avec : « Pas dans un repo git et aucun chemin fourni. Usage :
`/code-review [chemin|diff|branch] [--auto] [--no-pr] [--dry-run] [--qa]`. »
Hors dépôt git avec un chemin : review + corrections possibles, sections 7 et
suivantes sautées (l'indiquer).

Afficher une ligne `Scope : <description courte>` avant de continuer.

## 2. Règles de review

- **Pendant l'analyse, lecture seule** : inspecter via `git diff`, `git show`,
  `git log`. Aucune modification de fichier ni opération git avant la fin de
  l'analyse. Les seules opérations git autorisées ensuite sont celles des
  sections 7 et 9. En `--no-pr`, aucune (pas de `git add`, commit, stash,
  checkout, reset).
- **Jamais de feedback sur du code non lu** : lire réellement les fichiers
  concernés (le diff seul ne suffit pas quand le contexte autour compte),
  jamais de « RAS » sans vérification.
- **Conformité au plan** : s'il existe un plan, une spec ou un ticket, vérifier
  que l'implémentation y correspond. Signaler les déviations. Si le problème
  vient du plan lui-même, le dire.

## 3. Quoi vérifier

- **Qualité** : gestion d'erreurs, cas limites, séparation des responsabilités,
  typage sur les surfaces publiques, DRY sans abstraction prématurée.
- **Architecture** : décisions saines, performance raisonnable, intégration
  propre avec le code existant.
- **Sécurité** : injections (SQL, shell, XSS), secrets en clair, validation
  manquante aux frontières, permissions trop larges.
- **Tests** : vérifient le comportement réel (pas les mocks), cas limites
  couverts, tous verts.
- **Production** : migrations si le schéma change, rétrocompatibilité, pas de
  bug évident.

## 4. Calibration

Tout n'est pas critique :

- `Critique` = bug, faille de sécurité, perte de données, fonctionnalité cassée.
- `Important` = architecture, gestion d'erreurs faible, tests manquants.
- `Mineur` = style, optimisations, documentation.

Chaque issue : `fichier:ligne`, ce qui ne va pas, pourquoi c'est un problème,
et la correction si elle n'est pas évidente. Pas de critique vague (« améliorer
la gestion d'erreurs »). Ne pas inventer d'issues pour remplir : un rapport
court et juste vaut mieux qu'un rapport long et bruyant.

Chaque issue reçoit en plus une étiquette de traitement :

- `[auto]` — la correction est **sans ambiguïté** et **ne demande aucune
  décision** : une seule bonne solution évidente, locale, qui ne change pas le
  comportement voulu. Exemples : import ou variable inutilisé (vérifié par
  `rg` dans tout le repo), `await` manquant, condition inversée manifeste,
  null-check manquant avec fallback évident, typo dans un identifiant ou un
  message, code mort certain (après `return`, bloc commenté), fuite de listener
  évidente, échappement manquant (XSS/SQL) quand le helper du projet existe déjà.
- `[à valider]` — la correction implique un choix : changement de comportement
  ou d'API publique, schéma/migration, architecture ou refactor transverse,
  plusieurs solutions valables, règle métier, suppression d'un symbole
  potentiellement utilisé dynamiquement, déviation par rapport au plan, ajout
  de dépendance, ou tout doute sur l'intention de l'auteur.

En cas de doute → `[à valider]`.

## 5. Corrections automatiques

Après l'analyse (sauf `--dry-run`). Hors `--no-pr`, faire d'abord l'étape 7.1
à 7.3 (branche + commit du travail de l'auteur) pour que les corrections
arrivent dans un commit séparé.

1. Appliquer toutes les issues `[auto]`, quelle que soit leur sévérité, avec des
   modifications minimales et ciblées (pas de reformatage ni de refactor
   opportuniste).
2. Relire le diff des corrections. Si le projet a des checks rapides déjà en
   place (typecheck, lint, tests ciblés sur les fichiers touchés), les lancer,
   pas de build complet ni de serveur (sauf en `--auto`, voir 6.3).
3. Si une correction casse un check ou s'avère moins évidente que prévu : la
   revert (restaurer l'état exact d'avant la correction, sans `git checkout` qui
   écraserait le travail de l'auteur) et la reclasser `[à valider]`.

## 6. Mode `--auto` : tout corriger

### 6.1 Corriger les issues `[à valider]`

Après les `[auto]`, traiter aussi les `[à valider]` **Critique** et
**Important** (et les Mineur triviaux), sans demander, en choisissant :

- l'option la plus conservatrice qui corrige le bug (comportement le plus
  proche de l'intention visible de l'auteur, surface de changement minimale),
- les conventions déjà présentes dans le repo plutôt qu'un nouveau pattern,
- pas de nouvelle dépendance si une solution sans dépendance existe.

Ajouter un test de régression quand le projet a déjà des tests pour la zone
touchée. Chaque choix non évident est noté dans « Décisions prises » (rapport
et description de PR) pour pouvoir être relu après coup.

Les Mineur purement stylistiques ou discutables restent listés, non appliqués.

### 6.2 Quand demander (et seulement là)

Poser **une seule** question groupée (via l'outil de question de l'hôte),
uniquement si au moins un de ces cas se présente :

- perte ou migration de données irréversible (migration destructive, suppression
  de colonnes/fichiers/données de prod),
- changement du modèle de sécurité ou de permissions (auth, rôles, RLS, CORS,
  exposition publique) dont le bon choix dépend d'une intention inconnue,
- breaking change d'une API publique consommée hors du repo,
- règle métier réellement ambiguë où les options donnent des résultats
  matériellement différents pour les utilisateurs ou la facturation,
- besoin d'un secret, d'un identifiant, d'un service payant ou d'une action
  hors du repo,
- le diff contient quelque chose qui ressemble à un secret commité.

Tout le reste se décide seul. Pendant l'attente de la réponse, ne pas merger.
Si la question porte sur une seule issue, avancer sur le reste.

### 6.3 Vérification complète

Lancer la suite de checks du projet (tests, typecheck, lint, build si
configuré), pas seulement les checks ciblés. Si un check échoue :

1. échec causé par le scope ou les corrections → corriger et relancer (3
   tentatives max sur le même échec),
2. échec préexistant sur la base (vérifier sur la base si nécessaire) → le
   noter, ne pas bloquer le merge pour lui,
3. échec non résolu → ne pas merger, rapporter.

## 7. PR (mode par défaut et `--auto`)

Sauté en `--no-pr`, `--dry-run`, hors dépôt git, ou s'il n'y a rien à pousser
(aucun changement et aucun commit d'avance sur la base) — l'indiquer.

Prérequis : un remote `origin` et `gh` authentifié (`gh auth status`). Sinon,
faire les commits localement, sauter la PR et l'indiquer.

1. **Branche** : si la branche courante est la base (`main`/`master`) ou un
   HEAD détaché, créer une branche avec `git switch -c <type>/<slug-court>`
   (le working tree est conservé). `<type>` selon le contenu : `feat`, `fix`,
   `refactor`, `chore`, `docs`. Sinon, rester sur la branche courante.
2. **Fichiers à committer** : ceux du scope. Exclure et signaler tout fichier
   qui ressemble à un secret (`.env*`, `*.pem`, `*.key`, credentials, dumps)
   ou à un artefact (build, logs, fichiers de plusieurs Mo non suivis). Stager
   par chemin explicite, jamais `git add -A` à l'aveugle.
3. **Commit de l'auteur** (avant les corrections) : message au format des
   commits récents du repo (`git log --oneline -10`), décrivant le changement
   de l'auteur. Sauté s'il n'y a rien de non committé.
4. **Commit des corrections** (après sections 5–6) : un commit séparé
   `fix: corrections de code review` (ou équivalent selon la convention), avec
   la liste courte des corrections dans le corps. Sauté si aucune correction.
5. Terminer chaque message de commit par les lignes d'attribution demandées
   par l'hôte, s'il y en a.
6. **Push** : `git push -u origin <branche>`. Jamais de `--force` (au besoin
   `--force-with-lease` uniquement sur une branche créée par ce skill), jamais
   de push direct sur la base.
7. **PR** : si une PR ouverte existe déjà pour la branche
   (`gh pr view --json url,state`), la mettre à jour (push + commentaire
   résumant la review). Sinon `gh pr create --base <base>` avec :
   - titre court au format du repo,
   - corps en français : résumé du changement, « Corrigé automatiquement »,
     « Décisions prises » (en `--auto`), « Reste à valider », checks lancés,
   - les lignes d'attribution de PR demandées par l'hôte, s'il y en a.
8. Si l'hôte fournit un outil pour lier la PR à la session, l'utiliser.

## 8. QA navigateur (uniquement avec `--qa`)

Après les corrections, vérifier en conditions réelles que **tout le scope**
fonctionne (les changements de l'auteur, pas seulement les corrections). Mode
rapide, ciblé sur le diff. Sans `--auto`, aucune correction issue de la QA.
En `--auto`, les bugs QA sont traités comme des issues de la section 6.

1. **Pertinence** : si le scope ne touche rien d'exécutable côté app (docs,
   config CI, scripts isolés), sauter l'étape et l'indiquer dans le rapport.
2. **Navigateur** : localiser le binaire browse de gstack (`$B`) en prenant le
   premier exécutable trouvé (ne pas se fier à `$GSTACK_BROWSE`, souvent vide ou
   mal concaténé selon l'hôte) :
   ```bash
   _ROOT=$(git rev-parse --show-toplevel 2>/dev/null)
   B=""
   for c in "$_ROOT/.claude/skills/gstack/browse/dist/browse" \
            "$_ROOT/.agents/skills/gstack/browse/dist/browse" \
            "$HOME/.claude/skills/gstack/browse/dist/browse" \
            "$HOME/.codex/skills/gstack/browse/dist/browse"; do
     [ -x "$c" ] && B="$c" && break
   done
   [ -n "$B" ] && echo "READY: $B" || echo "NEEDS_SETUP"
   ```
   Si `NEEDS_SETUP`, sauter l'étape et l'indiquer. Ne pas lancer le setup sans
   accord.
3. **App** : chercher un serveur déjà lancé (`lsof -ti:PORT` sur les ports du
   projet — `package.json`, `.env`, config Vite/Nuxt/Laravel — puis 3000, 5173,
   8000, 8080) et le réutiliser. Sinon, démarrer le serveur de dev du projet en
   arrière-plan, et **le tuer à la fin de la QA**. Si l'app ne peut pas être
   lancée (dépendances, DB, secrets manquants), sauter l'étape et dire pourquoi.
4. **Pages ciblées** : déduire du diff les pages/routes touchées (routes et
   contrôleurs → URLs, composants/vues → pages qui les rendent, endpoints API →
   `$B js "await fetch('/api/...')"`). Si aucune n'est identifiable : page
   d'accueil + interactions principales.
5. **Tests par page** : `$B goto`, capture d'écran, `$B console --errors`, et
   test de bout en bout des interactions modifiées (formulaires, boutons, flux)
   avec `$B snapshot -D` avant/après pour confirmer l'effet attendu. Si une
   page exige une connexion, demander les identifiants plutôt que deviner.
6. **Résultats** : chaque bug trouvé devient une issue avec sa sévérité, l'URL,
   les étapes de reproduction et la capture. Captures dans un dossier
   temporaire hors du repo (jamais dans le working tree).

## 9. Merge (uniquement `--auto`)

Conditions pour merger, toutes requises :

- checks locaux verts (6.3), hors échecs préexistants documentés,
- aucune question de la section 6.2 en attente,
- CI de la PR verte : attendre la fin des checks (outil de suivi de PR de
  l'hôte s'il existe, sinon `gh pr checks <n> --watch`). CI rouge à cause du
  scope → corriger, pousser, réattendre (3 cycles max),
- pas de conflit avec la base. En cas de conflit : `git fetch` + merge de la
  base dans la branche, résoudre si c'est mécanique, relancer les checks.
  Sinon, arrêter et rapporter.
- pas de review obligatoire en attente. Ne jamais contourner une protection de
  branche (`--admin`, désactivation de règles, push direct sur la base).

Merge : `gh pr merge <n> --squash --delete-branch` (ou `--merge`/`--rebase`
si le repo n'autorise pas le squash). Puis `git switch <base> && git pull
--ff-only` pour laisser le repo local à jour sur la base.

Si une condition n'est pas remplie, ne pas merger : laisser la PR ouverte et
dire précisément ce qui bloque.

## 10. Rapport (toujours en français)

```
## Code review

Mode : <défaut | auto | no-pr | dry-run>
Scope : <description>

### Corrigé automatiquement
1. `fichier:ligne` — <problème> → <correction appliquée>
Vérification : <checks lancés et résultat, ou « relecture du diff seule »>

### Décisions prises (--auto)
1. `fichier:ligne` — <problème> → <option choisie> (alternative écartée : <…>)

### QA navigateur (si --qa)
App : <URL> (<serveur réutilisé | démarré puis arrêté>) — ou étape sautée : <raison>
Pages testées : <liste>, OK : N, bugs : N

### À valider

#### Critique (à corriger)
1. **<titre>** — `fichier:ligne`
   <ce qui ne va pas, pourquoi> → <correction proposée / options>
   (bug QA : URL, étapes de reproduction, capture)

#### Important (devrait être corrigé)
...

#### Mineur
...

### PR
<URL> — <créée | mise à jour> sur `<branche>` → `<base>` — ou sautée : <raison>
Commits : <liste courte>

### Merge (--auto)
<mergée dans `<base>` (<méthode>), branche supprimée> — ou bloqué : <raison>

### Verdict
**Prêt à merger ?** Oui | Non | Avec corrections | Mergé
**Raison :** <1-2 phrases, en tenant compte des corrections déjà appliquées>
```

Sections sans contenu omises. Si aucun problème : verdict direct en précisant
ce qui a été vérifié. Pas d'emojis.

En mode par défaut ou `--no-pr`, s'il reste des issues `[à valider]`, terminer
par : « Veux-tu que j'applique certaines de ces corrections ? Réponds `oui`
pour tout, ou cite les numéros (ex. `1, 3`). » Ne rien appliquer de cette liste
sans confirmation explicite (les corrections acceptées sont ensuite committées
et poussées sur la PR existante, sauf en `--no-pr`).

En `--auto`, ne pas poser cette question : terminer sur le verdict.
