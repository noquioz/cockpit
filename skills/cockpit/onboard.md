# /cockpit onboard : première configuration guidée

But : partir de ce qui est déjà installé sur ce Mac, recommander les intégrations du catalogue qui s'y appliquent, puis brancher celles que l'utilisateur accepte, chacune prouvée par son `test.sh`.

```bash
C="$HOME/Cockpit/bin/cockpit"
P="$HOME/Cockpit/profile"
```

Prérequis : `"$C" setup` a été lancé (profil présent, fournisseur de secrets choisi). Sinon, demander à l'utilisateur de le lancer dans son terminal, puis reprendre ici.

Règle constante : lecture libre. Toute écriture (profil, configuration d'un outil, coffre, dépôt distant) se fait seulement après avoir montré l'effet à l'utilisateur (avant → après) et reçu sa confirmation explicite, une par écriture ou par lot clairement annoncé.

## 0. Reprendre les instructions existantes

Beaucoup d'utilisateurs ont déjà des instructions globales (`~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, parfois `~/.gemini/GEMINI.md` ou des règles Cursor), avec parfois des secrets dedans. `cockpit link` les remplace par un lien et en garde l'original dans `~/.cockpit-backup/` : tant qu'elles ne sont pas reprises, elles ne s'appliquent plus et `cockpit doctor` avertit. Cette étape passe en premier, ou aussitôt que l'inventaire en signale.

1. Lancer `"$C" discover` et lire la section `instructions` : `chemin`, `agent`, `lignes`, `cockpit` (déjà un lien vers Cockpit : rien à reprendre), `secret_probable`, `sauvegarde` (copie gardée par un `link` ou un instantané), `cible` (présent quand la copie est un lien, par exemple un fichier géré par stow ou chezmoi : c'est ce fichier qu'il faut lire). Lire ensuite ces fichiers soi-même : ce sont les instructions de l'utilisateur, sur sa machine. S'il n'y a rien à reprendre, passer à l'étape 1.
2. Classer chaque règle, sans rien écrire ni ranger encore (pas même dans le coffre) :
   - **couvert par la base** : déjà dans `~/Cockpit/instructions/base.md`, abandonné (en donner la liste),
   - **commun à tous ses appareils** : vers `$P/instructions.md`,
   - **propre à cet appareil** (chemins locaux, nom d'hôte, matériel) : vers `$P/machines/<machine>.md` (`<machine>` est le nom que `cockpit link` a inscrit dans `$P/machines/<machine>.connu`),
   - **lié à un service** : activer le skill du catalogue concerné (étape 3) ou ajouter une fiche dans `$P/knowledge/`,
   - **propre à un seul projet** : le signaler, il va dans le `AGENTS.md` de ce projet, pas dans le profil,
   - **secret** : seulement le signaler (fichier et numéro de ligne) et prévoir de remplacer la ligne par un renvoi au skill `secrets`. Le ranger au coffre se fait à l'étape 4, après confirmation,
   - **contradiction** entre fichiers (Claude et Codex) : présenter les deux versions, l'utilisateur tranche.
   Règle absolue : quand `secret_probable` vaut `true`, ne jamais citer, résumer ni afficher les lignes suspectes, ni dans la conversation ni ailleurs. Les désigner uniquement par fichier et numéro de ligne.
3. Montrer le résultat avant → après et attendre la confirmation. Avant toute écriture, prendre un instantané : `cockpit backup --motif onboard` (soit `"$C" backup --motif onboard`).
4. Écrire les fichiers du profil confirmés. Pour chaque secret signalé : ouvrir la saisie sécurisée de l'outil (procédure du skill `secrets`), ranger la valeur avec `"$C" secret`, remplacer la ligne par le renvoi au skill `secrets`, et conseiller de révoquer le jeton, puisqu'il a été écrit en clair. Puis noter les copies traitées dans `instructions_reprises` de `$P/cockpit.json` (chemins des sauvegardes de `discover` avec `sauvegarde: true`, les copies au contenu identique sont couvertes automatiquement) :
   ```bash
   f="$P/cockpit.json"
   jq --arg p "<chemin de la sauvegarde>" '.instructions_reprises |= ((. // []) + [$p] | unique)' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
   ```
5. Lancer `"$C" link` puis proposer `"$C" sync "<message>"`. Les copies sauvegardées restent sur le disque : ne pas les supprimer sans demande.

## 1. Détecter et recommander

1. Lancer `"$C" discover`. C'est en lecture seule, mais la commande lance les vérifications d'authentification de `catalog/index.json` (`auth_check`, par exemple un vrai `gh auth status`) : le dire à l'utilisateur avant de lancer.
2. Lire `~/Cockpit/catalog/index.json` et croiser chaque entrée avec l'inventaire : `signals.apps` avec `apps`, `signals.brew` avec `brew.formula` et `brew.cask`, `signals.cli` avec `cli`, `signals.mcp` avec `mcp.claude` et `mcp.codex`. Une entrée est pertinente dès qu'un signal correspond. Écarter celles déjà actives (`skills` de `$P/cockpit.json`, ou `cockpit: true` dans `skills` de l'inventaire).
3. Présenter un tableau, une ligne par recommandation :

   | Détecté | Recommandation | Pourquoi | Effet sur la machine |
   |---|---|---|---|
   | app Notion, MCP `notion` | skill `notion` | `why` de l'index | ajout à `cockpit.json`, un secret, lien du skill, MCP `notion` remplaçable |

   - `type: skill` : skill du catalogue à activer.
   - `type: cli` : outil à installer ou à connecter (ex. `gh auth login` si son `auth` n'est pas 0), sans skill.
   - `type: mcp` : MCP à déclarer dans `$P/mcp/servers.json`.
   - Signaler à part les MCP déjà installés que le catalogue remplace (`replaces_mcp`), et les services visiblement utilisés (apps, MCP, CLI) qui n'ont aucune entrée dans l'index.

Ne rien recommander sans signal détecté. Ne jamais afficher le contenu des configurations lues.

## 2. Choisir

Demander quelles recommandations appliquer. Ne rien faire sans réponse explicite. L'utilisateur peut tout refuser.

## 3. Brancher chaque skill accepté

Pour chaque skill, dans l'ordre :

1. **Activer** : montrer la ligne `skills` de `$P/cockpit.json` avant → après, puis, sur confirmation, ajouter le nom :
   ```bash
   f="$P/cockpit.json"
   jq --arg s "<skill>" '.skills |= ((. // []) + [$s] | unique)' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
   ```
2. **Réglages** : lire `~/Cockpit/catalog/<skill>/SKILL.md` pour les réglages non secrets lus par `cockpit_setting <service> <clé>` (URL d'instance…). Demander chaque valeur à l'utilisateur et l'écrire dans `services.<skill>` de `$P/cockpit.json`, après confirmation.
3. **Noms des variables** : relever dans ce même `SKILL.md` les noms exacts des variables attendues par les scripts (ils figurent aussi dans `secrets` de l'entrée de l'index). Exemples : `NOTION_API_TOKEN`, `SUPABASE_ACCESS_TOKEN`, `GOOGLE_CLIENT_ID` et `GOOGLE_CLIENT_SECRET`. Service à plusieurs comptes : une variable par compte, `<SERVICE>_TOKEN_<COMPTE>` (compte en majuscules, tirets en `_`), demander la liste des comptes à l'utilisateur. Ne jamais inventer un nom : un nom différent de celui du skill laisse le script sans accès.
4. **Secrets** : pour chaque variable, ouvrir directement le champ de saisie sécurisée de l'interface (procédure du skill `secrets`, avec le lien de la page du service où se crée le jeton), puis ranger le fichier reçu :
   ```bash
   "$C" secret <skill>-<compte> --file <fichier> [--field <champ>]
   ```
   Jamais de secret collé dans la conversation, jamais de valeur affichée. Si l'écriture est refusée (identité en lecture seule, Bitwarden), l'utilisateur crée l'élément dans l'app de son fournisseur, comme le décrit le skill `secrets`.
5. **Références** : écrire `$P/secrets/<skill>.env`, une ligne par variable, rien d'autre que des références :
   ```
   NOTION_API_TOKEN=cockpit://notion-perso/token
   ```
   Montrer le fichier avant de l'écrire. Les fiches de comptes (élément, droits, expiration) vont dans `$P/knowledge/comptes.md`.
6. **Lier** : `"$C" link`.
7. **Prouver** : le `test.sh` du skill est obligatoire et doit réussir :
   ```bash
   "$HOME/Cockpit/skills/secrets/scripts/with-secrets" <skill> -- "$HOME/Cockpit/catalog/<skill>/test.sh"
   ```
   En cas d'échec, lire le code de sortie (table du skill `secrets`), corriger, relancer. Un skill dont le test échoue n'est pas déclaré branché.

Pour une entrée `type: cli`, proposer la commande d'installation ou de connexion et la laisser lancer à l'utilisateur dans son terminal si elle est interactive. Pour une entrée `type: mcp`, montrer l'ajout à `$P/mcp/servers.json` (avec `secrets_service` s'il faut un secret, jamais de jeton en clair), puis `"$C" link` après confirmation.

## 4. Retirer les MCP remplacés

Seulement une fois le skill qui le remplace branché et son `test.sh` réussi :

1. Indiquer le fichier de configuration d'origine (`~/.claude.json`, `~/.claude/settings.json` ou `~/.codex/config.toml`) et le nom du MCP, sans afficher ses `env`, `headers` ni arguments.
2. Proposer le retrait et attendre la confirmation.
3. Sauvegarder d'abord le fichier, sur la convention de `cockpit link` (copie, l'original reste en place) :
   ```bash
   d="$HOME/.cockpit-backup/$(date +%Y%m%d-%H%M%S)"
   mkdir -p "$d" && cp -p <fichier> "$d/"
   ```
4. Retirer seulement l'entrée de ce MCP (`jq 'del(.mcpServers["<nom>"])'` vers un fichier temporaire puis `mv` pour un JSON, le bloc `[mcp_servers.<nom>]` pour Codex). Ne jamais toucher aux MCP générés par Cockpit (bloc `cockpit mcp` de Codex, MCP de `$P/mcp/servers.json`).
5. Donner à l'utilisateur le chemin de la sauvegarde.

## 5. Services absents du catalogue

Pour un service utilisé (app, MCP, CLI) sans entrée dans l'index, proposer `/cockpit ajoute <service>` (section du skill `cockpit`). Une proposition, pas une action : attendre l'accord.

## 6. Publier le profil

Montrer `git -C "$P" status --short`, proposer un message (`feat(onboard): <skills branchés>`), puis, sur confirmation, `"$C" sync "<message>"`. Si le profil n'a pas de dépôt distant, le signaler : `cockpit doctor` reste rouge tant qu'il n'est pas sauvegardé.

Terminer par `"$C" doctor` et un résumé : skills branchés (test réussi), recommandations refusées ou reportées, MCP retirés et chemin de leur sauvegarde.
