---
name: cockpit
description: Maintenance de Cockpit, le dépôt ~/Cockpit qui partage skills, instructions et accès entre les machines de l'utilisateur (macOS et Windows) pour Claude Code et Codex. Utiliser pour /cockpit (état), /cockpit onboard (première configuration guidée), /cockpit setup (installer une machine), /cockpit sync (publier ou récupérer des changements), /cockpit renew (jeton machine du fournisseur de secrets), /cockpit ajoute <service> (brancher un nouveau service), ou quand l'utilisateur veut créer ou modifier un skill, une instruction globale ou une fiche de référence.
---

# Cockpit

Deux dépôts : le **moteur** `~/Cockpit` (commun à tous, en lecture pour les utilisateurs) et le **profil** `~/Cockpit/profile/` (privé, propre à l'utilisateur, ignoré par le git du moteur). `cockpit link` lie dans `~/.claude/skills` et `~/.codex/skills` les skills de `skills/`, ceux de `catalog/` activés dans `profile/cockpit.json` (`skills`) et ceux de `profile/skills/`. Il génère `~/Library/Application Support/cockpit/AGENTS.md` (`instructions/base.md` puis `profile/instructions.md`), lié comme `~/.claude/CLAUDE.md` et `~/.codex/AGENTS.md`. **Toujours modifier les fichiers dans `~/Cockpit`**, jamais des copies.

Chaque commande se suffit : le shell de l'agent ne garde ni variable ni dossier courant d'une commande à l'autre. Les chemins s'écrivent en entier (`~/Cockpit/bin/cockpit`, `~/Cockpit/profile`), et sous macOS toute commande qui appelle `jq`, `gh`, `brew` ou `cockpit` commence par `export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"` (Homebrew sur Apple Silicon n'est pas toujours dans le `PATH`). Sous Windows, les commandes passent par Git Bash, ou par les lanceurs `cockpit`, `with-secrets` et `cockpit-bash` depuis PowerShell (voir les instructions globales, section « Cette machine : Windows »).

| Demande | Action |
|---|---|
| `/cockpit` | `~/Cockpit/bin/cockpit doctor`, puis résumer : ce qui est rouge, ce qui est à faire. |
| `/cockpit onboard` | Lire `~/Cockpit/skills/cockpit/onboard.md` et le suivre : détecter ce qui est installé, recommander des intégrations, les brancher. |
| `/cockpit setup` | L'agent mène `setup` lui-même, sans Terminal, en suivant l'étape 5 de `~/Cockpit/docs/installation.md` : `~/Cockpit/bin/cockpit setup --questions [réponses]` donne la prochaine question en JSON (ou `{"fini":true}`), à poser avec l'outil de questions de l'interface, puis `~/Cockpit/bin/cockpit setup --sans-questions <réponses>` installe sans lire le clavier. Toujours `--sans-questions`, même si `--questions` répond `{"fini":true}` dès le premier appel (profil complet, réparation) : sans option, `setup` passe en mode Terminal. Code 2 : rappeler `--questions`. Codex : tout le parcours avec l'accès complet. Question `connexion` : lancer sa `commande` en arrière-plan (elle installe le CLI s'il manque), montrer le lien (1Password : validation dans l'app, sans lien), attendre. Ensuite `~/Cockpit/bin/cockpit doctor`, puis enchaîner sur l'onboarding dans la même conversation en lisant `onboard.md`, sans demander de taper `/cockpit onboard` (le skill qui vient d'être lié n'est peut-être pas chargé, Codex ne le voit qu'après un redémarrage). Sans agent, l'utilisateur peut aussi lancer `~/Cockpit/bin/cockpit setup` dans le Terminal et répondre au clavier. |
| `/cockpit sync` | Publie le **profil**. Montrer `git -C ~/Cockpit/profile status --short`, proposer un message (`feat(<service>): …`, `docs: …`), puis `~/Cockpit/bin/cockpit sync "<message>"`. En cas de conflit, expliquer les fichiers en cause et résoudre avec l'utilisateur. |
| `/cockpit sync --moteur` | Publie le **moteur**, seulement sur demande explicite : `~/Cockpit/bin/cockpit sync --moteur "<message>"`. Si le push est refusé (pas de droits), proposer de forker et d'ouvrir une pull request. Protégé par `profile/neutralite.txt` : la publication est refusée si le moteur contient un des motifs personnels de ce fichier. |
| `/cockpit renew` | L'utilisateur lance `~/Cockpit/bin/cockpit renew` dans son terminal, comme setup : 1Password et Bitwarden y posent des questions et lisent la réponse sur l'entrée standard, et une session personnelle chez le fournisseur est requise. Ne pas le lancer depuis l'agent. |
| Nouveau skill ou instruction | Créer ou modifier dans `~/Cockpit/profile/`, `~/Cockpit/bin/cockpit link`, puis `/cockpit sync`. |
| Sauvegarde et retour arrière | `cockpit backup [--motif <m>] [--garder]` (soit `~/Cockpit/bin/cockpit backup …`) prend un instantané dans `~/.cockpit-backup/`. `cockpit restore --liste` les liste, `cockpit restore <nom> [--oui]` remet un état d'avant (un instantané `avant-restauration` permet d'annuler). Si Cockpit ne fonctionne plus : `bash ~/.cockpit-backup/dernier/restaurer.sh`. Après un retour arrière, les mises à jour automatiques sont suspendues jusqu'à `~/Cockpit/bin/cockpit pull --reprendre`. |
| Instructions propres à un appareil | `~/Cockpit/profile/machines/<machine>.md`, ajouté aux instructions générées de cet appareil seulement (`<machine>.connu` est créé par `link`). Le reste du profil est commun à tous les appareils. |

Le moteur puis le profil avancent seuls dans l'heure (tâche launchd sous macOS, Planificateur de tâches sous Windows), ou tout de suite avec `~/Cockpit/bin/cockpit pull`.

## /cockpit ajoute <service>

1. **Recherche** : lire la documentation de l'API ou du CLI du service. Choisir l'intégration dans cet ordre : CLI officiel → script d'API (`curl` + `jq`, sur le modèle de `catalog/bexio/scripts/bexio.sh`) → MCP seulement s'il est officiel et distant avec OAuth, ou si rien d'autre ne le permet. Proposer à l'utilisateur le périmètre : opérations, comptes, ce qui sera en lecture et ce qui écrira.
2. **Accès** : ouvrir directement le champ de saisie sécurisée pour chaque secret et le ranger avec `~/Cockpit/bin/cockpit secret` (procédure du skill `secrets`).
3. **Génération** : `cp -R ~/Cockpit/templates/service ~/Cockpit/profile/skills/<service>`, puis remplacer les marqueurs `<service>` (minuscules et tirets) et `<SERVICE_MAJ>` (variables) et remplir `SKILL.md` (description précise pour le déclenchement automatique), `scripts/` et `test.sh`. Écrire les références dans `~/Cockpit/profile/secrets/<service>.env`. Réglages non secrets (URL d'instance…) dans `services.<service>` de `profile/cockpit.json`, lus avec `cockpit_setting`.
4. **Preuve** : `~/Cockpit/bin/cockpit link`, puis `~/Cockpit/skills/secrets/scripts/with-secrets <service> -- ~/Cockpit/profile/skills/<service>/test.sh` doit réussir. Ne rien publier sinon.
5. **Publication** : `~/Cockpit/bin/cockpit sync "feat(<service>): branchement"` (profil).
6. **Fiches** : compléter `~/Cockpit/profile/knowledge/` si un serveur, un compte ou un domaine apparaît.

Le skill reste dans le profil. Le proposer au catalogue du moteur est un choix explicite : le retirer de toute donnée personnelle, le placer dans `catalog/` et l'ajouter à `catalog/index.json`. Pour quelqu'un qui n'est pas l'auteur du moteur, cela passe par une pull request.

## Règles

- Questions à l'utilisateur : avec l'outil de questions de l'interface (`AskUserQuestion` si l'agent l'a, 2 à 4 options, jamais une seule, la recommandée en premier avec « (Recommandé) »). Sans lui (Codex, y compris dans T3 Code) : son outil de question s'il en a un, sinon une question par message avec options numérotées. Jamais de Terminal à ouvrir pour l'installation, sauf Homebrew hors T3 Code sous macOS.
- Lecture libre. Toute action qui écrit, envoie, supprime, redémarre ou coûte exige la confirmation explicite de l'utilisateur après lui avoir montré l'effet (avant → après).
- Rédiger skills et instructions de façon neutre : ils servent à Claude Code **et** à Codex (pas de nom d'outil propre à l'un des deux), et parlent de « l'utilisateur », jamais d'une personne nommée.
- Les skills tiers (gstack, superpowers, plugins) ne vont pas dans Cockpit.
