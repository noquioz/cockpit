# Cockpit

Cockpit donne à Claude Code et à Codex les mêmes skills, les mêmes instructions globales et un accès à tes services sans jamais faire passer un secret par la conversation. Sous macOS et Windows, sur une ou plusieurs machines, qui peuvent mélanger les deux.

## Installer

Le plus simple : demande à ton agent (Claude Code, Codex ou T3 Code). Il fait tout et te pose ses questions dans la conversation :

```text
Installe Cockpit en suivant https://github.com/noquioz/cockpit/blob/main/docs/installation.md
```

Ou lance le script toi-même dans ton terminal :

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/noquioz/cockpit/main/install.sh)"
```

Le script est court, lis-le avant si tu veux : [install.sh](install.sh) vérifie macOS et Homebrew (sous Windows, Git Bash et winget), installe `git`, `gh` et `jq` s'ils manquent, clone le moteur dans `~/Cockpit` et lance `cockpit setup`. Rien d'autre.

Le [guide d'installation](docs/installation.md) détaille chaque étape : choix du gestionnaire, installation, onboarding, deuxième machine, sauvegarde, mise à jour, désinstallation. Par l'agent, l'onboarding suit l'installation dans la même conversation. Après le script, ouvre ton agent et tape `/cockpit onboard`. Cockpit détecte tes outils, reprend tes anciennes instructions et te recommande des intégrations.

### Prérequis

- macOS, avec [Homebrew](https://brew.sh), installé par l'agent s'il manque (avec le script, installe-le d'abord).
- Ou Windows 10 ou 11, avec [Git for Windows](https://git-scm.com/download/win) et winget. Le script se lance dans Git Bash. Voir [Sous Windows](docs/installation.md#sous-windows).
- Un compte GitHub (`gh` est installé et connecté par l'installation si besoin).
- Claude Code, Codex ou T3 Code.
- Un gestionnaire de secrets : Proton Pass ou 1Password pour plusieurs machines, le trousseau macOS ou le Gestionnaire d'identifiants Windows pour un essai rapide.

## Ce que fait Cockpit

- **Skills** : un catalogue d'intégrations prêtes (GitHub, Google, Notion, Supabase, n8n, Coolify, Infomaniak, Bexio, revue de code…), plus les tiens, liés pour les deux agents.
- **Instructions globales** : une base commune, tes règles personnelles et celles propres à chaque machine, assemblées en un seul fichier pour Claude Code et Codex.
- **Secrets** : rangés dans ton gestionnaire (Proton Pass, 1Password, Bitwarden ou trousseau macOS). Ton profil ne contient que des références, les agents lancent leurs commandes par `with-secrets`.
- **Retour arrière** : chaque opération est précédée d'un instantané, et une seule commande remet tes instructions, tes skills et tes MCP comme avant.

## Pour qui

Pour les développeurs et les utilisateurs avancés qui travaillent avec Claude Code ou Codex sur Mac ou sur PC, veulent brancher leurs services proprement et retrouver la même configuration sur toutes leurs machines. Cockpit est en phase de test : [le guide des testeurs](TESTEURS.md) dit quoi essayer et comment faire un retour.

## Au quotidien

Depuis ton agent :

| Demande | Effet |
|---|---|
| `/cockpit` | État de Cockpit sur cette machine |
| `/cockpit onboard` | Configuration guidée |
| `/cockpit ajoute <service>` | Brancher un service, même hors catalogue |
| `/cockpit sync` | Publier ton profil |
| `/secrets` | Accès, saisie sécurisée, audit |

En ligne de commande (`~/Cockpit/bin/cockpit help` pour tout voir) :

| Commande | Effet |
|---|---|
| `~/Cockpit/bin/cockpit doctor` | Vérifie tout, dit quoi lancer pour chaque ligne rouge |
| `~/Cockpit/bin/cockpit doctor --secrets` | Liste les éléments référencés, sans valeur |
| `~/Cockpit/bin/cockpit link` | Relie skills, instructions et MCP pour les deux agents |
| `~/Cockpit/bin/cockpit sync "<message>"` | Publie ton profil |
| `~/Cockpit/bin/cockpit pull` | Récupère tout de suite le moteur puis le profil |
| `~/Cockpit/bin/cockpit discover` | Inventaire en lecture seule de tes apps, CLI et MCP (JSON) |
| `~/Cockpit/bin/cockpit secret <élément> --file <fichier>` | Range un secret reçu par la saisie sécurisée |
| `~/Cockpit/bin/cockpit renew` | Renouvelle le jeton de l'identité de cette machine |
| `~/Cockpit/bin/cockpit setup` | Installe ou répare Cockpit sur cette machine |
| `~/Cockpit/bin/cockpit connexion` | Te connecte à ton gestionnaire de secrets (lien à valider dans le navigateur pour Proton Pass, validation dans l'app pour 1Password) |

Le moteur puis ton profil se mettent à jour seuls toutes les heures, en avance rapide uniquement. Tes changements vivent dans ton profil, ceux du moteur t'arrivent donc sans conflit.

## Sauvegarde et retour arrière

| Contenu | Où il vit | Sauvegarde |
|---|---|---|
| Profil (`cockpit.json`, instructions, skills, fiches, MCP, références `cockpit://`) | `~/Cockpit/profile/`, dépôt git privé | Poussé par `cockpit sync` sur ton dépôt distant (GitHub, GitLab, Gitea, dépôt nu sur un NAS) |
| Valeurs des secrets | Ton gestionnaire | Assurée par lui. Jamais dans git. |
| Ce que Cockpit modifie sur cette machine | `~/.claude`, `~/.codex`, launchd (Planificateur de tâches sous Windows) | Instantanés dans `~/.cockpit-backup/` |
| Moteur | `noquioz/cockpit` | Rien à sauvegarder |

- `~/Cockpit/bin/cockpit backup` prend un instantané, `~/Cockpit/bin/cockpit restore --liste` les liste, `~/Cockpit/bin/cockpit restore` revient au dernier après t'avoir montré ce qui change.
- Si `cockpit` ne marche plus : `bash ~/.cockpit-backup/dernier/restaurer.sh`.
- Après un retour arrière, les mises à jour sont suspendues jusqu'à `~/Cockpit/bin/cockpit pull --reprendre`.
- `~/Cockpit/bin/cockpit uninstall` retire Cockpit de cette machine, de façon réversible, sans toucher au profil ni au coffre.
- `cockpit doctor` passe au rouge si ton profil n'a pas de dépôt distant, ou si des commits n'y sont pas poussés depuis plus de 7 jours.

## Sécurité

- Aucune valeur de secret dans git, dans un argument de processus, dans une sortie de Cockpit ni dans un journal.
- Aucune valeur gérée par Cockpit n'entre dans un instantané. Tes propres fichiers (`~/.codex/config.toml`, ton ancien `CLAUDE.md` ou `AGENTS.md`) y sont copiés tels quels, avec ce qu'ils contiennent, dans un dossier en mode 700.
- Chaque machine a sa propre identité chez ton gestionnaire (sauf trousseau macOS), limitée au coffre `Cockpit`, avec un jeton rangé dans le trousseau macOS (Gestionnaire d'identifiants sous Windows).
- Un nouveau secret passe par la saisie sécurisée de l'interface de ton agent, jamais par la conversation.
- `cockpit sync` refuse de publier un profil qui contient un secret probable en clair. `cockpit sync --moteur` refuse de publier un moteur qui contient une de tes données personnelles.
- Les skills demandent ta confirmation avant toute action qui écrit, envoie, supprime ou coûte.

## Limites connues

- macOS et Windows. Sous Windows, le skill `google` n'est pas disponible.
- Bitwarden : pas d'écriture de secret par le CLI, les secrets se créent dans l'app web.
- Bitwarden et trousseau : les valeurs ne sont pas masquées dans la sortie des commandes.
- Trousseau : une seule machine, sans journal d'audit.
- Moteur, messages et documentation en français.

## Documentation

- [Guide d'installation](docs/installation.md)
- [Guide des testeurs](TESTEURS.md)
- [Architecture](docs/architecture.md)
- [Dépannage](docs/depannage.md)

## Contribuer

Les tests tournent avec [bats](https://github.com/bats-core/bats-core), dans un bac à sable :

```bash
bats tests/
```

Les règles du moteur sont dans [AGENTS.md](AGENTS.md). Pour proposer un changement, crée un fork, puis ouvre une pull request.

## Licence

[MIT](LICENSE)
