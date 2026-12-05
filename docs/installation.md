# Installer Cockpit

Ce guide se suit tel quel, par une personne ou par son agent (Claude Code, Codex). Chaque étape donne la commande exacte, le résultat attendu et quoi faire si ça échoue.

Dans ce guide, `cockpit` désigne `~/Cockpit/bin/cockpit`. Les commandes l'écrivent en entier, puisque Cockpit ne s'ajoute pas au `PATH`.

## Pour l'agent qui suit ce guide

- Les blocs **À toi de jouer** sont pour la personne : connexion dans le navigateur, réponses aux questions de `cockpit setup`, saisie d'un jeton. Explique-lui quoi faire, puis attends qu'elle te dise que c'est fait.
- `cockpit setup`, `cockpit renew` et `gh auth login` posent des questions et lisent les réponses au clavier. La personne les lance dans son propre terminal (app Terminal), pas toi.
- Un jeton ou un mot de passe ne passe jamais par la conversation. Ouvre le champ de saisie sécurisée de ton interface s'il en existe un (procédure du skill `secrets`), sinon la personne le saisit dans son terminal ou dans l'app de son gestionnaire de secrets.
- Avant toute écriture (profil, configuration d'un outil, coffre, dépôt distant), montre l'effet avant → après et attends une confirmation explicite.
- Sous Codex, lance `cockpit` et `with-secrets` hors du bac à sable (accès complet). Dans le bac à sable, ils s'arrêtent avec le code 6.

## 1. Vérifier les prérequis

Il faut macOS, Homebrew, une identité git, et Claude Code ou Codex. `git`, `gh` et `jq` sont installés par Cockpit s'ils manquent.

```bash
sw_vers -productVersion
brew --version
git config --global user.name
git config --global user.email
claude --version || codex --version
```

**Résultat attendu** : une version de macOS, une version de Homebrew, ton nom, ton adresse, puis la version d'au moins un des deux agents.

**Si ça échoue** :

- `brew: command not found` : installe Homebrew depuis [brew.sh](https://brew.sh) avec la commande officielle, puis ouvre un nouveau terminal.
  ```bash
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  ```
- Nom ou adresse vide : `git config --global user.name "<ton-nom>"` et `git config --global user.email "<ton-adresse>"`. Sans cette identité, `cockpit setup` refuse de créer le profil.
- Aucun agent : installe Claude Code ou Codex selon leur documentation. Cockpit sert les deux.

## 2. Choisir ton gestionnaire de secrets

Cockpit ne garde aucune valeur de secret. Il range des références `cockpit://<élément>/<champ>` dans ton profil et lit les valeurs chez ton gestionnaire au moment de lancer une commande.

| Gestionnaire | Plusieurs Macs | Sortie masquée | Journal d'audit | Écriture par Cockpit | Pour qui |
|---|---|---|---|---|---|
| Proton Pass | oui | oui | oui | oui, si l'agent du Mac est éditeur du coffre | **Recommandé pour plusieurs Macs** |
| 1Password | oui | oui | offre Business | oui, si tu acceptes le droit `write_items` | **Recommandé pour plusieurs Macs** |
| Bitwarden Secrets Manager | oui | non | oui | non, les secrets se créent dans l'app web | Si tu utilises déjà Bitwarden |
| Trousseau macOS | non, un seul Mac | non | non | oui | **Pour un essai rapide**, rien à créer ailleurs |

Pour voir ce qui est déjà installé sur ce Mac :

```bash
ls /Applications | grep -E '1Password|Proton Pass|Bitwarden'
```

**Résultat attendu** : la liste des apps présentes, ou rien. `cockpit setup` recommandera lui-même un gestionnaire d'après ces apps.

> **À toi de jouer** : choisis ton gestionnaire. Avec Proton Pass, 1Password ou Bitwarden, il te faut un compte et l'app installée. Le trousseau ne demande rien, mais ses valeurs restent sur ce Mac.

**Si ça échoue** : rien à corriger, la commande ne fait que lire. Une liste vide veut seulement dire qu'aucune de ces apps n'est installée.

## 3. Te connecter à GitHub

Le moteur se clone depuis GitHub et ton profil peut y être sauvegardé dans un dépôt privé.

```bash
gh auth status
```

**Résultat attendu** : `Logged in to github.com account <ton-compte>`.

> **À toi de jouer** : si `gh auth status` dit que tu n'es pas connecté, lance dans ton terminal :
>
> ```bash
> gh auth login
> ```
>
> Réponds aux questions (GitHub.com, HTTPS, connexion git par tes identifiants GitHub) et valide le code dans le navigateur. Puis relance `gh auth status`.

**Si ça échoue** : `gh: command not found` veut dire que `gh` n'est pas encore installé. Lance `brew install gh`, puis relance `gh auth status`.

## 4. Installer Cockpit

Lis d'abord le script, il est court : [install.sh](../install.sh). Il vérifie macOS et Homebrew, installe `git`, `gh` et `jq` s'ils manquent, te connecte à GitHub si besoin, clone le moteur dans `~/Cockpit`, puis lance `cockpit setup`.

> **À toi de jouer** : lance cette commande dans ton terminal, pas dans l'agent. Elle pose des questions.

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/noquioz/cockpit/main/install.sh)"
```

`cockpit setup` prend d'abord un instantané de ce qu'il va modifier, puis te demande :

1. **Profil** : `2` pour créer un profil (premier Mac), `1` pour cloner un profil existant (voir l'étape 8).
2. **Ton nom**, propriétaire du profil.
3. **Dépôt GitHub privé** pour sauvegarder le profil : réponds `o` pour que Cockpit le crée (`cockpit-profil` par défaut). C'est une action externe, elle n'a lieu que sur ton oui.
4. **Gestionnaire de secrets** : le numéro de celui choisi à l'étape 2. Le menu a un ordre fixe : `1` 1Password, `2` Proton Pass, `3` Bitwarden, `4` Trousseau macOS. Une réponse vide prend le fournisseur « recommandé » affiché entre crochets (`Choix [2] :`), qui dépend des apps installées sur ton Mac. Pour le Trousseau macOS, réponds donc `4`.

Pour scripter l'installation, une ligne par réponse (profil, nom, dépôt GitHub, fournisseur). Avant tout clone, passe-les au script téléchargé :

```bash
printf '%s\n' 2 Essai N 4 | bash -c "$(curl -fsSL https://raw.githubusercontent.com/noquioz/cockpit/main/install.sh)"
```

(`printf … | bash install.sh` ne convient que si tu as déjà le dépôt cloné et que tu lances le script depuis son dossier.)

Si les réponses s'épuisent, seul le fournisseur a une valeur par défaut (le « recommandé »). Le choix du profil s'arrête sur « Choix invalide » et ton nom sur « Nom vide », sans rien créer. Une réponse vide au dépôt GitHub vaut non : aucun dépôt n'est créé.

Puis vient l'identité de ce Mac chez ton gestionnaire, limitée au seul coffre `Cockpit` :

> **À toi de jouer**, selon ton gestionnaire :
> - **Proton Pass** : ouvre le lien affiché et valide la connexion dans le navigateur. Cockpit crée le coffre `Cockpit` s'il manque, puis l'agent `cockpit-<nom-du-mac>`, valable 1 an.
> - **1Password** : dans l'app, active Réglages, Développeur, Intégrer avec 1Password CLI (ou lance `op signin`). Réponds ensuite à la question du droit `write_items` : `o` permet à Cockpit de ranger tes secrets, sinon tu les créeras dans l'app.
> - **Bitwarden** : dans l'app web, Secrets Manager, crée un machine account `cockpit-<nom-du-mac>`, donne-lui accès au projet de Cockpit, crée-lui un jeton d'accès et colle-le quand le terminal le demande. La saisie reste invisible.
> - **Trousseau macOS** : rien à faire.

**Résultat attendu** : une suite de lignes ✅, la sortie de `cockpit doctor`, puis la dernière ligne :

```text
Ouvre ton agent et tape /cockpit onboard : Cockpit y détecte tes outils et te recommande des intégrations.
```

Des avertissements ⚠️ sont normaux à ce stade, par exemple « aucune synchronisation enregistrée pour l'instant » « Instructions précédentes non reprises », « Pas de motif personnel dans profile/neutralite.txt, neutralité du moteur non vérifiée » (`neutralite.txt` liste les motifs personnels qui ne doivent jamais partir dans le moteur : il ne compte que si tu publies des changements du moteur) ou, après un `restore`, « Mises à jour suspendues depuis un retour arrière » (voir l'étape 10). Si tu avais déjà un `~/.claude/CLAUDE.md` ou un `~/.codex/AGENTS.md`, il est sauvegardé dans `~/.cockpit-backup/` et l'onboarding le reprendra.

**Si ça échoue** :

- `Homebrew est absent` : reviens à l'étape 1.
- `GitHub n'est pas connecté et ce shell n'a pas de terminal` : lance `gh auth login` dans un terminal, puis relance la commande.
- `<chemin>/Cockpit existe et n'est pas un Cockpit. Rien n'a été modifié : déplace ce dossier puis relance.` (`<chemin>` est ton dossier personnel) : déplace ce dossier, puis relance.
- `Identité git absente` : reviens à l'étape 1, puis relance `~/Cockpit/bin/cockpit setup`.
- Sans curl, installation à la main : `gh repo clone noquioz/cockpit ~/Cockpit`, puis `~/Cockpit/bin/cockpit setup`.
- Une relance de `~/Cockpit/bin/cockpit setup` reprend là où l'installation s'est arrêtée.
- Pour tout annuler, la commande affichée par `install.sh` remet la machine comme avant : `bash ~/.cockpit-backup/dernier/restaurer.sh`. Si ce fichier n'existe pas, rien n'avait encore été modifié.
- Le reste est décrit dans [le dépannage](depannage.md).

## 5. Vérifier l'installation

```bash
~/Cockpit/bin/cockpit doctor
```

**Résultat attendu** : aucune ligne ❌ et un code de sortie 0. Les lignes ⚠️ sont des conseils.

**Si ça échoue** : chaque ligne ❌ dit quoi lancer. Le détail de chacune est dans [le dépannage](depannage.md). La plus fréquente au départ est « Profil sans dépôt distant » : voir l'étape 7.

## 6. Configurer tes intégrations (onboarding)

Ouvre Claude Code ou Codex, puis tape :

```text
/cockpit onboard
```

Si ton agent ne connaît pas cette syntaxe, écris-lui « Suis l'onboarding du skill cockpit ».

Ce que fait l'agent :

1. Il reprend tes anciennes instructions globales, s'il y en a. Il propose de répartir chaque règle entre ce qui vaut pour tous tes Macs, ce qui ne vaut que pour celui-ci, un service ou un projet, et signale les secrets qui y traînent.
2. Il lance `~/Cockpit/bin/cockpit discover` (lecture seule) pour voir tes apps, CLI et MCP, puis te recommande des skills du catalogue.
3. Il branche ceux que tu acceptes, range leurs jetons avec `~/Cockpit/bin/cockpit secret` et prouve chaque branchement par le `test.sh` du skill.
4. Il prend un instantané avant chaque écriture (`~/Cockpit/bin/cockpit backup --motif onboard`), puis relie tout avec `~/Cockpit/bin/cockpit link`.

> **À toi de jouer** : confirme ou refuse chaque proposition. Pour chaque jeton, l'agent ouvre le champ de saisie sécurisée avec le lien de la page qui le crée. Ne colle jamais un jeton dans la conversation. Si ton interface n'a pas de saisie sécurisée, crée l'élément toi-même dans l'app de ton gestionnaire, coffre `Cockpit`, champ caché `token`.

**Résultat attendu** : les skills choisis apparaissent dans `~/.claude/skills` et `~/.codex/skills`, chaque `test.sh` passe, et `~/Cockpit/bin/cockpit doctor` n'affiche plus « Instructions précédentes non reprises ».

**Si ça échoue** : un `test.sh` en échec indique un jeton aux droits insuffisants ou mal rangé. L'agent te redonne la saisie sécurisée, puis range la nouvelle valeur avec `--replace`. Un code 3, 4 ou 6 est expliqué dans [le dépannage](depannage.md).

## 7. Sauvegarder ton profil

Ton profil (`~/Cockpit/profile/`) est un dépôt git privé à toi. Publie-le après chaque changement :

```bash
~/Cockpit/bin/cockpit sync "feat: premières intégrations"
```

**Résultat attendu** : d'abord la liste des fichiers qui vont être publiés, telle que la donne `git status --short` (par exemple `?? secrets/demo.env` pour un nouveau fichier, ` M cockpit.json` pour un fichier modifié), puis `Profil : publié et à jour.`, ou `Profil : rien à publier, déjà à jour.` Cette liste est voulue : elle te montre ce qui part dans le commit.

Si ton profil n'a pas encore de dépôt distant, tu vois plutôt l'avertissement `Profil sans dépôt distant : changements gardés sur ce Mac, rien n'est sauvegardé ailleurs.` puis `Profil : enregistré localement.` Le commit est fait, mais il n'existe que sur ce Mac. Ajoute un distant comme ci-dessous, puis relance `~/Cockpit/bin/cockpit sync`.

**Si ça échoue** :

- `Profil sans dépôt distant` (avertissement de `sync`, ou ligne rouge de `doctor`) : crée un dépôt privé et pousse le profil.
  ```bash
  gh repo create cockpit-profil --private --source ~/Cockpit/profile --push
  ```
  Tout distant git convient (GitLab, Gitea, dépôt nu sur un NAS) : `git -C ~/Cockpit/profile remote add origin <url>`, puis `git -C ~/Cockpit/profile push -u origin main`.
- `publication refusée, secret probable en clair` : un fichier du profil contient une valeur. Range-la avec la saisie sécurisée, remplace-la par une référence `cockpit://`, puis relance.
- `conflit avec les changements de l'autre Mac` : rien n'a été publié. Les fichiers en cause sont listés, à résoudre à la main.

## 8. Ajouter un deuxième Mac

Sur le nouveau Mac, refais les étapes 1, 3 et 4. À la question du profil, choisis `1` (cloner un profil existant) et donne l'URL de ton dépôt de profil. Pour la retrouver depuis le premier Mac :

```bash
git -C ~/Cockpit/profile remote get-url origin
```

**Résultat attendu** : une URL du type `https://github.com/<ton-compte>/cockpit-profil.git`. Sur le nouveau Mac, `cockpit setup` reprend le gestionnaire déjà choisi sans autre question, crée l'identité de ce Mac chez lui et finit par `cockpit doctor`.

> **À toi de jouer** : la connexion au gestionnaire se fait comme à l'étape 4, une fois par Mac. Chaque Mac a sa propre identité sur le même coffre.

Ce qui ne vaut que pour un Mac va dans `~/Cockpit/profile/machines/<nom-du-mac>.md`, ajouté aux instructions de ce Mac seulement.

**Si ça échoue** :

- `Clonage du profil impossible` : vérifie l'URL et que `gh auth status` est connecté au bon compte.
- `Le dépôt cloné n'a pas de cockpit.json` : l'URL désigne un autre dépôt. Il a été retiré, relance `~/Cockpit/bin/cockpit setup`.
- Avec le trousseau macOS, les valeurs ne suivent pas : `~/Cockpit/bin/cockpit doctor --secrets` liste les éléments à recréer sur ce Mac (noms seulement). Pour plusieurs Macs, préfère Proton Pass ou 1Password.

## 9. Revenir en arrière

Avant `setup`, `link`, un `pull` qui avance, le `link` qui suit un `sync`, `uninstall`, `restore` et chaque écriture de l'onboarding, Cockpit prend un instantané dans `~/.cockpit-backup/` : tes instructions, les liens de skills, les MCP, la tâche launchd, l'état de Cockpit et les commits du moteur et du profil. Aucune valeur gérée par Cockpit n'y entre. Tes propres fichiers (`~/.codex/config.toml`, ton ancien `CLAUDE.md` ou `AGENTS.md`) y sont copiés tels quels, avec ce qu'ils contiennent, dans un dossier en mode 700.

Prendre un instantané à la main, puis lister ceux qui existent :

```bash
~/Cockpit/bin/cockpit backup --motif avant-essai
~/Cockpit/bin/cockpit restore --liste
```

**Résultat attendu** : un nouvel instantané en tête de liste, avec sa date, son motif et la version du moteur.

Si l'instantané est identique à l'état actuel, `restore` répond « Aucun changement » : c'est normal, il n'y a rien à remettre.

Revenir au dernier instantané (ce qui va changer est affiché avant → après, puis confirmé) :

```bash
~/Cockpit/bin/cockpit restore
```

Pour un instantané précis : `~/Cockpit/bin/cockpit restore <instantané>`, avec un nom de la liste. `--oui` saute la confirmation.

Si `cockpit` lui-même ne marche plus, ce script autonome fait la même chose sans rien charger du moteur :

```bash
bash ~/.cockpit-backup/dernier/restaurer.sh
```

**Résultat attendu** : tes fichiers sont remis, et les mises à jour automatiques sont suspendues pour que le moteur ne revienne pas tout seul. Un retour arrière est lui-même réversible : il prend d'abord un instantané `avant-restauration`.

**Si ça échoue** :

- `Aucun instantané à restaurer` : il n'y a encore rien à annuler.
- Refus parce qu'un changement local du profil serait perdu : publie-le d'abord (`~/Cockpit/bin/cockpit sync "<message>"`), puis relance.
- Les jetons d'identité machine ne sont pas dans les instantanés. Après un retour sur un instantané antérieur à `setup` ou `renew`, relance `~/Cockpit/bin/cockpit renew` si besoin.

On garde les 20 derniers instantanés et tous ceux de moins de 30 jours. Ceux d'avant `setup` et `uninstall` sont gardés jusqu'à ce que tu les supprimes.

## 10. Mettre à jour

Le moteur puis le profil se mettent à jour seuls toutes les heures (tâche launchd `ch.cockpit.pull`, en avance rapide uniquement). Pour le faire tout de suite :

```bash
~/Cockpit/bin/cockpit pull
```

**Résultat attendu** : rien de rouge. Le journal `~/Library/Logs/cockpit/pull.log` gagne une ligne `moteur OK` et une ligne `profil OK`.

Après un `restore`, les mises à jour sont suspendues, y compris ce `pull` à la main : tu vois l'avertissement « Mises à jour suspendues depuis un retour arrière : cockpit pull --reprendre », et le journal gagne `moteur SUSPENDU` et `profil SUSPENDU` au lieu de `OK`. Pour les reprendre, lance d'abord :

```bash
~/Cockpit/bin/cockpit pull --reprendre
```

Une fois par an, l'identité machine de Proton Pass, 1Password ou Bitwarden expire. `cockpit doctor` le signale. Dans ton terminal : `~/Cockpit/bin/cockpit renew`.

**Si ça échoue** :

- `dépôt modifié localement` : tu as modifié le profil sans le publier. Lance `~/Cockpit/bin/cockpit sync "<message>"`.
- `historique divergé avec le dépôt distant` : rien n'a été modifié. Pour le profil, `~/Cockpit/bin/cockpit sync` le règle. Pour le moteur, voir [le dépannage](depannage.md).

## 11. Désinstaller

```bash
~/Cockpit/bin/cockpit uninstall
```

La commande liste ce qu'elle va retirer, puis demande « Désinstaller Cockpit ? [o/N] » (réponds `o`, ou ajoute `--oui` pour l'automatiser) et prend un instantané avant. Elle retire la tâche launchd, les liens de skills vers Cockpit, les MCP rendus par Cockpit et les liens `CLAUDE.md` et `AGENTS.md`, en remettant tes anciennes instructions si elles avaient été sauvegardées, fichier ou lien (stow, chezmoi). Elle ne touche ni au profil, ni au coffre, ni au trousseau, ni aux dépôts.

Une fois désinstallé, `cockpit link`, `cockpit sync` et `cockpit pull` réinstallent les liens. Ne les lance que si tu veux réinstaller Cockpit. `cockpit restore` ramène l'état d'avant la désinstallation, liens compris.

**Résultat attendu** : `Cockpit est désinstallé.`, puis les chemins du moteur et du profil, à supprimer à la main si tu le veux.

**Si ça échoue** : `cockpit restore` revient en arrière. Avant de supprimer `~/Cockpit`, vérifie que ton profil est poussé (`git -C ~/Cockpit/profile status` puis `~/Cockpit/bin/cockpit sync`), puisqu'il vit dans `~/Cockpit/profile`.
