# /cockpit onboard : première configuration guidée

But : partir de ce qui est déjà installé sur cette machine, recommander les intégrations du catalogue qui s'y appliquent, puis brancher celles que l'utilisateur accepte, chacune prouvée par son `test.sh`.

Chaque commande se suffit : le shell de l'agent ne garde ni variable ni dossier courant d'une commande à l'autre. Les chemins s'écrivent en entier (`~/Cockpit/bin/cockpit`, `~/Cockpit/profile`), et sous macOS toute commande qui appelle `jq`, `gh`, `brew` ou `cockpit` commence par `export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"` (Homebrew sur Apple Silicon n'est pas toujours dans le `PATH`). Sous Windows, les commandes passent par Git Bash, ou par les lanceurs `cockpit`, `with-secrets` et `cockpit-bash` depuis PowerShell (voir les instructions globales, section « Cette machine : Windows »).

Prérequis : `~/Cockpit/bin/cockpit setup` a été lancé (profil présent, fournisseur de secrets choisi). Sinon, le mener d'abord soi-même, sans Terminal, en suivant l'étape 5 de `~/Cockpit/docs/installation.md` (`~/Cockpit/bin/cockpit setup --questions`), puis reprendre ici. Ce fichier se suit aussi juste après l'installation, dans la même conversation : l'utilisateur n'a pas à taper `/cockpit onboard`.

Règles constantes :

- Lecture libre. Toute écriture (profil, configuration d'un outil, coffre, dépôt distant) se fait seulement après avoir montré l'effet à l'utilisateur (avant → après) et reçu sa confirmation explicite, une par écriture ou par lot clairement annoncé.
- Chaque question et chaque confirmation passent par l'outil de questions de l'interface (`AskUserQuestion` si l'agent l'a, sinon son équivalent) : toujours 2 à 4 options, jamais une seule, la recommandée en premier avec « (Recommandé) », au plus 4 questions par appel, seulement des questions indépendantes. Sans outil de question : une question par message, options numérotées, la recommandée en premier. L'effet avant → après se lit dans la question elle-même, et la réponse vaut confirmation.
- Chaque jeton passe par la saisie sécurisée de l'interface si elle en a une, sinon par la fenêtre à champ masqué de `~/Cockpit/bin/cockpit secret <élément> --dialogue --titre "<texte>" --lien <page du jeton>` (procédure du skill `secrets`). Jamais de jeton dans la conversation.
- Agent dans un bac à sable (code 6) : lancer `cockpit`, `with-secrets` et les CLI du gestionnaire avec un accès complet.

## 0. Reprendre les instructions existantes

Beaucoup d'utilisateurs ont déjà des instructions globales (`~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, parfois `~/.gemini/GEMINI.md` ou des règles Cursor), avec parfois des secrets dedans. `cockpit link` les remplace par un lien et en garde l'original dans `~/.cockpit-backup/` : tant qu'elles ne sont pas reprises, elles ne s'appliquent plus et `cockpit doctor` avertit. Cette étape passe en premier, ou aussitôt que l'inventaire en signale.

1. Lancer `~/Cockpit/bin/cockpit discover` et lire la section `instructions` : `chemin`, `agent`, `lignes`, `cockpit` (déjà un lien vers Cockpit : rien à reprendre), `secret_probable`, `sauvegarde` (copie gardée par un `link` ou un instantané), `cible` (présent quand la copie est un lien, par exemple un fichier géré par stow ou chezmoi : c'est ce fichier qu'il faut lire). Lire ensuite ces fichiers soi-même : ce sont les instructions de l'utilisateur, sur sa machine. S'il n'y a rien à reprendre, passer à l'étape 1.
2. Classer chaque règle, sans rien écrire ni ranger encore (pas même dans le coffre) :
   - **couvert par la base** : déjà dans `~/Cockpit/instructions/base.md`, abandonné (en donner la liste),
   - **commun à tous ses appareils** : vers `~/Cockpit/profile/instructions.md`,
   - **propre à cet appareil** (chemins locaux, nom d'hôte, matériel) : vers `~/Cockpit/profile/machines/<machine>.md` (`<machine>` est le nom que `cockpit link` a inscrit dans `~/Cockpit/profile/machines/<machine>.connu`),
   - **lié à un service** : activer le skill du catalogue concerné (étape 3) ou ajouter une fiche dans `~/Cockpit/profile/knowledge/`,
   - **propre à un seul projet** : le signaler, il va dans le `AGENTS.md` de ce projet, pas dans le profil,
   - **secret** : seulement le signaler (fichier et numéro de ligne) et prévoir de remplacer la ligne par un renvoi au skill `secrets`. Le ranger au coffre se fait à l'étape 4, après confirmation,
   - **contradiction** entre fichiers (Claude et Codex) : présenter les deux versions, l'utilisateur tranche.
   Règle absolue : quand `secret_probable` vaut `true`, ne jamais citer, résumer ni afficher les lignes suspectes, ni dans la conversation ni ailleurs. Les désigner uniquement par fichier et numéro de ligne.
3. Montrer le résultat avant → après et le faire confirmer par une question (« Appliquer cette répartition ? » : « Oui, tout appliquer (Recommandé) », « Je veux changer quelque chose », « Pas maintenant »). Avant toute écriture, prendre un instantané : `~/Cockpit/bin/cockpit backup --motif onboard`.
4. Écrire les fichiers du profil confirmés. Pour chaque secret signalé : ouvrir la saisie sécurisée de l'interface, ou `~/Cockpit/bin/cockpit secret <élément> --dialogue` sans elle (procédure du skill `secrets`), ranger la valeur, remplacer la ligne par le renvoi au skill `secrets`, et conseiller de révoquer le jeton, puisqu'il a été écrit en clair. Puis noter les copies traitées dans `instructions_reprises` de `~/Cockpit/profile/cockpit.json` (chemins des sauvegardes de `discover` avec `sauvegarde: true`, les copies au contenu identique sont couvertes automatiquement) :
   ```bash
   export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
   f="$HOME/Cockpit/profile/cockpit.json"
   jq --arg p "<chemin de la sauvegarde>" '.instructions_reprises |= ((. // []) + [$p] | unique)' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
   ```
5. Lancer `~/Cockpit/bin/cockpit link` puis proposer `~/Cockpit/bin/cockpit sync "<message>"`. Les copies sauvegardées restent sur le disque : ne pas les supprimer sans demande.

## 1. Détecter et recommander

1. Lancer `~/Cockpit/bin/cockpit discover`. C'est en lecture seule, mais la commande lance les vérifications d'authentification de `catalog/index.json` (`auth_check`, par exemple un vrai `gh auth status`) : le dire à l'utilisateur avant de lancer.
2. Lire `~/Cockpit/catalog/index.json` et croiser chaque entrée avec l'inventaire : `signals.apps` avec `apps`, `signals.brew` avec `brew.formula` et `brew.cask` (sous Windows, `winget` liste les paquets winget, sans correspondance avec `signals.brew`), `signals.cli` avec `cli`, `signals.mcp` avec `mcp.claude` et `mcp.codex`. Une entrée est pertinente dès qu'un signal correspond. Écarter celles déjà actives (`skills` de `~/Cockpit/profile/cockpit.json`, ou `cockpit: true` dans `skills` de l'inventaire).
3. Présenter un tableau, une ligne par recommandation :

   | Détecté | Recommandation | Pourquoi | Effet sur la machine |
   |---|---|---|---|
   | app Notion, MCP `notion` | skill `notion` | `why` de l'index | ajout à `cockpit.json`, un secret, lien du skill, MCP `notion` remplaçable |

   - `type: skill` : skill du catalogue à activer.
   - `type: cli` : outil à installer ou à connecter (ex. `gh auth login` si son `auth` n'est pas 0), sans skill.
   - `type: mcp` : MCP à déclarer dans `~/Cockpit/profile/mcp/servers.json`.
   - Signaler à part les MCP déjà installés que le catalogue remplace (`replaces_mcp`), et les services visiblement utilisés (apps, MCP, CLI) qui n'ont aucune entrée dans l'index.

Ne rien recommander sans signal détecté. Ne jamais afficher le contenu des configurations lues.

## 2. Choisir

Après le tableau, une question à cases à cocher : « Quelles intégrations brancher ? ». Avec `AskUserQuestion`, `multiSelect: true`, une option par recommandation (libellé = le service, description = pourquoi et ce qu'il faudra fournir, par exemple un jeton). Le texte de la question dit l'effet : ajout des skills cochés à `skills` de `~/Cockpit/profile/cockpit.json` et liens pour les deux agents. De 2 à 4 options par question (l'outil refuse une seule option) : au-delà de 4, plusieurs questions dans le même appel (« Intégrations recommandées (1/2) », « (2/2) »), les plus pertinentes d'abord, réparties sans laisser une question à une seule option (5 donne 3 + 2, pas 4 + 1). Une seule recommandation : ses deux options sont le service et « Aucune pour l'instant ». Aucune recommandation : pas de question, le dire en une phrase et proposer `/cockpit ajoute <service>` pour plus tard (section 5). Sans outil de question : la liste numérotée, et l'utilisateur répond par les numéros (« 1, 3 » ou « aucune »).

Ne rien faire sans réponse explicite. L'utilisateur peut tout refuser. Les cases cochées valent confirmation pour activer ces skills (étape 3.2). Chaque jeton reste demandé à part.

## 3. Brancher chaque skill accepté

Pour chaque skill, dans l'ordre :

1. **Réglages** : avant d'activer quoi que ce soit, lire `~/Cockpit/catalog/<skill>/SKILL.md` pour les réglages non secrets lus par `cockpit_setting <service> <clé>` (URL d'instance…). Demander chaque valeur par une question à deux options au moins : la valeur probable (recommandée) et une deuxième valeur réelle (la valeur d'exemple de la documentation du service, ou « Je la donnerai plus tard »), le reste par « Autre ». Puis l'écrire dans `services.<skill>` de `~/Cockpit/profile/cockpit.json`. La question montre l'effet, la réponse vaut confirmation. « Je la donnerai plus tard » reporte ce skill : il n'est pas activé (sans son réglage, il s'arrêterait avec le code 7), passer au suivant et le citer comme reporté dans le résumé final.
2. **Activer** : la ligne `skills` de `~/Cockpit/profile/cockpit.json` avant → après a été montrée avec la question de l'étape 2. Ajouter le nom, seulement une fois ses réglages écrits :
   ```bash
   export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
   f="$HOME/Cockpit/profile/cockpit.json"
   jq --arg s "<skill>" '.skills |= ((. // []) + [$s] | unique)' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
   ```
3. **Noms des variables** : relever dans ce même `SKILL.md` les noms exacts des variables attendues par les scripts (ils figurent aussi dans `secrets` de l'entrée de l'index). Exemples : `NOTION_API_TOKEN`, `SUPABASE_ACCESS_TOKEN`, `GOOGLE_CLIENT_ID` et `GOOGLE_CLIENT_SECRET`. Service à plusieurs comptes : une variable par compte, `<SERVICE>_TOKEN_<COMPTE>` (compte en majuscules, tirets en `_`), demander la liste des comptes à l'utilisateur. Ne jamais inventer un nom : un nom différent de celui du skill laisse le script sans accès.
4. **Secrets** : une saisie par jeton, ouverte directement, sans la proposer d'abord, avec le lien de la page du service où se crée le jeton et les droits à cocher (procédure du skill `secrets`).
   - Interface avec saisie sécurisée : l'ouvrir (`url` = page du jeton), puis ranger le fichier reçu :
     ```bash
     export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
     C=~/Cockpit/bin/cockpit
     "$C" secret <skill>-<compte> --file <fichier> [--field <champ>]
     ```
   - Sans saisie sécurisée : la fenêtre à champ masqué de `--dialogue` range la valeur elle-même. Avant de la lancer, prévenir l'utilisateur : « Une fenêtre va s'ouvrir pour saisir le jeton <service>, peut-être derrière tes autres fenêtres. » (une commande qui attend ne peut rien dire avant de finir). Puis la lancer en arrière-plan ou avec un long délai.
     ```bash
     export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
     C=~/Cockpit/bin/cockpit
     "$C" secret <skill>-<compte> --dialogue --titre "Jeton <service> (droits : …)" --lien <page du jeton> [--field <champ>]
     ```
     Code 1 et `Saisie annulée` : demander s'il veut réessayer ou passer ce skill.
   Jamais de secret collé dans la conversation, jamais de valeur affichée. Si l'écriture est refusée (identité en lecture seule, Bitwarden), l'utilisateur crée l'élément dans l'app de son fournisseur, comme le décrit le skill `secrets`.
5. **Références** : écrire `~/Cockpit/profile/secrets/<skill>.env`, une ligne par variable, rien d'autre que des références :
   ```
   NOTION_API_TOKEN=cockpit://notion-perso/token
   ```
   Montrer le fichier avant de l'écrire. Les fiches de comptes (élément, droits, expiration) vont dans `~/Cockpit/profile/knowledge/comptes.md`.
6. **Lier** : `~/Cockpit/bin/cockpit link`.
7. **Prouver** : le `test.sh` du skill est obligatoire et doit réussir :
   ```bash
   "$HOME/Cockpit/skills/secrets/scripts/with-secrets" <skill> -- "$HOME/Cockpit/catalog/<skill>/test.sh"
   ```
   En cas d'échec, lire le code de sortie (table du skill `secrets`), corriger, relancer. Un skill dont le test échoue n'est pas déclaré branché.

Pour une entrée `type: cli`, proposer la commande d'installation ou de connexion par une question. Une connexion par le navigateur (par exemple `gh auth login --web --clipboard --git-protocol https --hostname github.com`) se lance en arrière-plan : montrer le lien (et le code), ouvrir la page avec `open`, attendre la fin. Seule une commande qui exige vraiment un clavier est laissée à l'utilisateur dans son terminal. Pour une entrée `type: mcp`, montrer l'ajout à `~/Cockpit/profile/mcp/servers.json` (avec `secrets_service` s'il faut un secret, jamais de jeton en clair), puis `~/Cockpit/bin/cockpit link` après confirmation.

## 4. Retirer les MCP remplacés

Seulement une fois le skill qui le remplace branché et son `test.sh` réussi :

1. Indiquer le fichier de configuration d'origine (`~/.claude.json`, `~/.claude/settings.json` ou `~/.codex/config.toml`) et le nom du MCP, sans afficher ses `env`, `headers` ni arguments.
2. Proposer le retrait par une question et attendre la réponse.
3. Sauvegarder d'abord le fichier, sur la convention de `cockpit link` (copie, l'original reste en place) :
   ```bash
   d="$HOME/.cockpit-backup/$(date +%Y%m%d-%H%M%S)"
   mkdir -p "$d" && cp -p <fichier> "$d/"
   ```
4. Retirer seulement l'entrée de ce MCP (`jq 'del(.mcpServers["<nom>"])'` vers un fichier temporaire puis `mv` pour un JSON, le bloc `[mcp_servers.<nom>]` pour Codex). Ne jamais toucher aux MCP générés par Cockpit (bloc `cockpit mcp` de Codex, MCP de `~/Cockpit/profile/mcp/servers.json`).
5. Donner à l'utilisateur le chemin de la sauvegarde.

## 5. Services absents du catalogue

Pour un service utilisé (app, MCP, CLI) sans entrée dans l'index, proposer `/cockpit ajoute <service>` (section du skill `cockpit`). Une proposition, pas une action : attendre l'accord.

## 6. Publier le profil

Montrer `git -C ~/Cockpit/profile status --short`, proposer un message (`feat(onboard): <skills branchés>`), puis, sur confirmation, `~/Cockpit/bin/cockpit sync "<message>"`. Si le profil n'a pas de dépôt distant, le signaler (`cockpit doctor` reste rouge tant qu'il n'est pas sauvegardé) et proposer de le créer par une question qui montre l'effet (avant : profil seulement sur cette machine, après : dépôt privé `cockpit-profil` sur GitHub). Sur oui : `gh repo create cockpit-profil --private --source ~/Cockpit/profile --push` (préfixe `PATH`).

Terminer par `~/Cockpit/bin/cockpit doctor` et un résumé : skills branchés (test réussi), recommandations refusées ou reportées, MCP retirés et chemin de leur sauvegarde, et en une phrase comment revenir en arrière (`~/Cockpit/bin/cockpit restore`, ou `bash ~/.cockpit-backup/dernier/restaurer.sh` si Cockpit ne marche plus).
