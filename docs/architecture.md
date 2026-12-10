# Architecture

Cockpit donne à Claude Code et à Codex les mêmes skills, les mêmes instructions globales et un accès aux secrets qui ne passe jamais par la conversation, sur toutes tes machines.

## Deux dépôts : le moteur et le profil

| | Moteur | Profil |
|---|---|---|
| Où | `~/Cockpit` | `~/Cockpit/profile/` (ignoré par le git du moteur) |
| Dépôt | `noquioz/cockpit`, public, le même pour tout le monde | Le tien, privé (`cockpit-profil` par défaut) |
| Contenu | Commandes, skills `cockpit` et `secrets`, catalogue, modèles, tests | `cockpit.json`, tes instructions, tes skills, tes fiches, tes MCP, les références de tes secrets |
| Données personnelles | Aucune, vérifié par `profile/neutralite.txt` avant toute publication | Toutes les tiennes, jamais de valeur de secret |
| Mise à jour | `cockpit pull`, en avance rapide uniquement | `cockpit sync` pour publier, `cockpit pull` pour récupérer |

Les améliorations du moteur t'arrivent sans conflit, puisque tes changements vivent dans le profil.

### Le moteur

- `bin/cockpit` : point d'entrée. Il charge `lib/*.sh` et appelle `cmd_<commande>`.
- `lib/` : une bibliothèque par commande (`setup.sh`, `link.sh`, `doctor.sh`, `pull.sh`, `sync.sh`, `backup.sh`, `uninstall.sh`, `secret.sh`, `discover.sh`), plus les outils communs (`common.sh`, `profile.sh`, `provider.sh`, `keychain.sh`, `scan.sh`, `mcp.sh`, `instructions.sh`, `launchd.sh`).
- `lib/providers/` : un adaptateur par gestionnaire de secrets.
- `skills/` : les deux skills toujours liés, `cockpit` (maintenance, onboarding, ajout de service) et `secrets` (accès, saisie sécurisée, `with-secrets`).
- `catalog/` : skills activables, décrits dans `catalog/index.json` avec les signaux qui les font recommander (apps, formules Homebrew, CLI, MCP).
- `instructions/base.md` : instructions globales communes à tous.
- `templates/` : modèle de profil, modèle de skill de service, modèle de `restaurer.sh`.
- `install.sh` : installation en une commande.
- `tests/` : tests bats, dans un bac à sable avec un HOME temporaire et des commandes factices.

### Le profil

```text
profile/
  cockpit.json         version, propriétaire, fournisseur, skills activés, réglages des services
  instructions.md      tes instructions communes à toutes tes machines
  machines/<mac>.md    instructions propres à une machine
  skills/<service>/    tes propres skills
  knowledge/           tes fiches de référence (comptes, serveurs, domaines)
  mcp/servers.json     tes MCP, déclarés une fois pour les deux agents
  secrets/<service>.env  références cockpit://, jamais de valeur
  neutralite.txt       tes motifs personnels, que le moteur ne doit jamais contenir
```

## Couche système

Le moteur est le même sous macOS et sous Windows (dans Git Bash). Tout ce qui dépend du système passe par `lib/os/os.sh`, qui charge `lib/os/macos.sh` ou `lib/os/windows.sh` selon `uname -s` (ou `COCKPIT_OS`). Les deux fichiers offrent les mêmes fonctions `os_*`, et aucun autre fichier du moteur n'appelle directement un outil propre à un système.

| | macOS | Windows |
|---|---|---|
| Dossier d'état | `~/Library/Application Support/cockpit` | `%LOCALAPPDATA%\cockpit` |
| Liens | liens symboliques | liens symboliques (mode développeur), sinon jonction pour un dossier et copie pour un fichier |
| Tâche horaire | launchd | Planificateur de tâches |
| Coffre local | trousseau (`security`) | Gestionnaire d'identifiants (`lib/os/windows/credman.ps1`) |
| Fenêtre de saisie | AppleScript | WinForms (`lib/os/windows/dialog.ps1`) |
| Paquets | Homebrew | winget |
| Lanceurs | aucun | `cockpit`, `with-secrets` et `cockpit-bash` pour PowerShell |

Une copie est notée dans `copies.list` du dossier d'état avec son empreinte. `cockpit link` remplace une copie intacte et sauvegarde d'abord une copie modifiée à la main. Un serveur MCP ou un skill du catalogue peut se limiter à un système par son champ `os`.

## Gestionnaires de secrets

`provider.type` de `cockpit.json` choisit l'adaptateur `lib/providers/<type>.sh`. Chaque adaptateur offre la même interface : installer le CLI, créer l'identité de cette machine, renouveler son jeton, ouvrir une session, lancer une commande avec les valeurs, ranger un secret, et ses contrôles pour `doctor`.

| | Proton Pass | 1Password | Bitwarden Secrets Manager | Coffre local |
|---|---|---|---|---|
| Identité de cette machine | agent `cockpit-<mac>` | service account `cockpit-<mac>` | machine account `cockpit-<mac>` | aucune |
| Limitée à | coffre `Cockpit` | coffre `Cockpit` | projet de Cockpit | cette machine |
| Sortie masquée | oui | oui | non | non |
| Journal d'audit | oui | offre Business | oui | non |
| Plusieurs machines | oui | oui | oui | non |

Le coffre local est le trousseau macOS, ou le Gestionnaire d'identifiants sous Windows. Le jeton de l'identité machine y est rangé, quel que soit le fournisseur. Chaque machine a sa propre identité sur le même coffre : un élément de coffre n'est jamais lié à un appareil.

## Le flux `with-secrets`

Un fichier de références ne contient que des lignes `VAR=cockpit://<élément>/<champ>` :

```text
NOTION_API_TOKEN=cockpit://notion-perso/token
```

Pour lancer une commande avec ses secrets :

```bash
~/Cockpit/skills/secrets/scripts/with-secrets notion -- ~/Cockpit/catalog/notion/scripts/notion.sh whoami
```

1. `with-secrets` charge l'adaptateur du fournisseur choisi dans le profil (code 3 si le profil manque ou est illisible).
2. Il lit `profile/secrets/notion.env` (code 5 s'il manque) et vérifie chaque ligne (code 2 si l'une est invalide).
3. Il ouvre la session de l'identité machine (code 3 si cette machine n'est pas initialisée, 4 si le jeton est expiré, 6 dans le bac à sable de Codex).
4. L'adaptateur traduit chaque référence pour son fournisseur et lance la commande avec les valeurs en variables d'environnement. Les jetons machine de tous les fournisseurs en sont retirés.
5. Avec Proton Pass et 1Password, les valeurs sont masquées si la commande les affiche. La raison (`--reason`) part dans le journal d'audit du fournisseur.

Une valeur n'apparaît jamais dans un argument de processus, une sortie de Cockpit ni un journal. Aucune valeur gérée par Cockpit n'entre dans un instantané. Les fichiers de l'utilisateur (`~/.codex/config.toml`, `CLAUDE.md` ou `AGENTS.md` d'origine) y sont copiés tels quels, avec ce qu'ils contiennent, dans un dossier en mode 700. Un nouveau secret arrive par la saisie sécurisée de l'interface de l'agent, dans un fichier que `cockpit secret` lit, efface, puis range chez le fournisseur.

## Instructions et liens

`cockpit link` assemble les instructions globales dans `AGENTS.md`, dans le dossier d'état (voir [Couche système](#couche-système)) :

1. `instructions/base.md` du moteur,
2. `instructions/macos.md` ou `instructions/windows.md`, selon le système,
3. `profile/instructions.md`,
4. `profile/machines/<mac>.md` s'il existe, où `<mac>` est le nom local de cette machine en minuscules.

Ce fichier est lié comme `~/.claude/CLAUDE.md` et `~/.codex/AGENTS.md`. Les skills actifs (`skills/`, ceux du catalogue listés dans `cockpit.json`, ceux de `profile/skills/`) sont liés dans `~/.claude/skills` et `~/.codex/skills`. Les MCP de `profile/mcp/servers.json` sont rendus pour Claude Code et pour Codex, avec `with-secrets` quand ils ont besoin d'un jeton.

Un fichier d'instructions qui n'est pas déjà un lien vers Cockpit est sauvegardé dans `~/.cockpit-backup/` avant d'être remplacé. `doctor` le signale tant que `/cockpit onboard` ne l'a pas repris dans le profil.

## Synchronisation

- Une tâche horaire lance `cockpit pull` : le moteur puis le profil, en avance rapide uniquement, puis `link` si quelque chose a changé. Sous macOS, c'est la tâche launchd `ch.cockpit.pull`, avec son journal dans `~/Library/Logs/cockpit/pull.log`. Sous Windows, c'est la tâche planifiée `Cockpit\pull`, lancée sans fenêtre par `wscript`, avec son journal dans `%LOCALAPPDATA%\cockpit\logs\pull.log`.
- Un profil partagé entre un Mac et un PC garde des fins de ligne LF : `.gitattributes` l'impose dans le moteur et dans le profil, et `setup` règle `core.autocrlf=false` sur les deux dépôts.
- `cockpit sync "<message>"` publie le profil après avoir vérifié qu'aucun secret probable n'y est en clair.
- `cockpit sync --moteur "<message>"` publie le moteur, refusé s'il contient un motif de `profile/neutralite.txt`. Sans droit d'écriture, passe par un fork et une pull request.

## Instantanés et retour arrière

Avant toute opération qui modifie la machine, Cockpit prend un instantané dans `~/.cockpit-backup/<date-heure>-<motif>/` (dossier en mode 700) :

- une copie exacte des instructions, des liens de skills, de `~/.codex/config.toml`, des MCP de Claude Code écrits par Cockpit, du plist launchd (sous Windows, du lanceur de la tâche planifiée) et du dossier d'état,
- les commits du moteur et du profil, et les changements non committés du profil par une référence git,
- `manifest.json` (date, motif, appareil, version, ce qui existait ou non),
- `restaurer.sh`, script bash 3.2 autonome qui ne charge rien du moteur.

`~/.cockpit-backup/dernier` pointe vers le plus récent. `cockpit restore` et `restaurer.sh` prennent eux-mêmes un instantané avant d'agir, puis suspendent les mises à jour automatiques jusqu'à `cockpit pull --reprendre`.

## Tests

```bash
bats tests/
```

Les tests tournent dans un bac à sable (HOME temporaire, commandes factices), aussi sous le `/bin/bash` 3.2 de macOS. Aucun n'appelle un vrai service.

Avant une publication, un essai réel rejoue l'installation d'une nouvelle personne avec les vraies commandes (git, jq, security), dans un HOME temporaire et un trousseau d'essai supprimés à la fin :

```bash
bash tests/e2e/nouvel-utilisateur.sh
```

Il installe le commit courant par `install.sh`, puis vérifie `doctor`, `discover`, `secret` et `with-secrets`, `sync`, `restore`, `restaurer.sh` avec un moteur cassé et `uninstall`. Une ligne OK ou ÉCHEC par critère, code 0 seulement si tout est OK. `claude`, `codex`, `brew` et `gh` y sont des commandes factices : rien n'est installé ni créé ailleurs, et la fin vérifie que le trousseau de session et la tâche launchd réelle n'ont pas bougé. Pour le lancer sous bash 3.2, mets devant le `PATH` un dossier qui contient un lien `bash` vers `/bin/bash`.
