# Installer Cockpit

Le plus simple : colle ce message à ton agent (Claude Code, Codex ou T3 Code), puis laisse-le faire.

```text
Installe Cockpit en suivant https://github.com/noquioz/cockpit/blob/main/docs/installation.md
```

L'agent mène toute l'installation dans la conversation. Il te pose ses questions avec des choix à cliquer ou un champ à remplir, et tu valides deux ou trois connexions (dans ton navigateur, ou dans l'app 1Password). Tu n'as rien à taper dans le Terminal. Sans agent, suis la section [Sans agent](#sans-agent).

Dans ce guide, `cockpit` désigne `~/Cockpit/bin/cockpit`. Les commandes l'écrivent en entier, puisque Cockpit ne s'ajoute pas au `PATH`.

## Pour l'agent qui suit ce guide

Tu fais tout toi-même, dans cette conversation, étape après étape (1 à 8). La personne ne fait que répondre à tes questions et valider des connexions (dans son navigateur, ou dans l'app 1Password). Ces règles passent avant tout le reste.

**Jamais de Terminal.** Ne demande jamais à la personne d'ouvrir le Terminal ni de taper une commande. Seule exception : l'installation de Homebrew hors de T3 Code (étape 1). Ne lui demande pas non plus de taper `/cockpit onboard` : tu enchaînes toi-même (étape 7).

**Poser une question.** Chaque question passe par l'outil de questions de ton interface, jamais par un long message à lire.

- L'outil de questions de ton interface (`AskUserQuestion` si tu l'as, par exemple dans Claude Code, ou dans T3 Code avec Claude) : toujours de 2 à 4 options par question (l'outil refuse une seule option), la recommandée en premier avec « (Recommandé) » à la fin de son libellé, la description de chaque option en une phrase. Au plus 4 questions par appel, et seulement des questions qui ne dépendent pas l'une de l'autre.
- Sans `AskUserQuestion` (Codex, y compris dans T3 Code) : son outil de question s'il en a un (par exemple `request_user_input`). Sinon, une seule question par message, options numérotées, la recommandée en premier, et la personne répond par le numéro.
- Question à champ texte : propose la valeur par défaut comme option (« Garder `cockpit-profil` (Recommandé) ») et une deuxième valeur plausible, jamais une seule option. Une autre réponse passe par « Autre », que `AskUserQuestion` ajoute de lui-même. L'étape 5 donne la deuxième option de chaque question.

**Jeton ou mot de passe.** Jamais dans la conversation, jamais affiché, jamais en argument d'une commande.

- T3 Code : `request_secret` avec `delivery: "file"` et `url` = page où se crée le jeton. Tu reçois un fichier, que tu passes à la commande.
- Claude Code et Codex : `cockpit secret … --dialogue` ouvre une fenêtre à champ masqué (macOS ou Windows), avec un bouton qui ouvre la page du jeton (`--lien`). Avant de la lancer, écris à la personne : « Une fenêtre va s'ouvrir pour saisir le jeton, peut-être derrière tes autres fenêtres. » Une commande qui attend ne peut rien dire avant de finir. Lance-la ensuite en arrière-plan ou avec un long délai.

**Connexion à valider** (GitHub, Proton Pass, 1Password). La commande attend la validation. GitHub affiche un lien et un code, Proton Pass un lien, à valider dans le navigateur. 1Password n'affiche pas de lien : la personne valide dans l'app 1Password (Touch ID ou mot de passe). Lance la commande en arrière-plan (Claude Code et T3 Code : outil Bash avec `run_in_background`, puis lis son fichier de sortie. Codex : son mécanisme de commande longue). Montre le lien et le code à la personne et ouvre la page avec `open <lien>`, ou, pour 1Password, dis-lui de valider dans l'app. Attends ensuite la fin de la commande.

**Confirmation.** La demande d'installation vaut accord pour les étapes de ce guide. Seule action externe, la création du dépôt GitHub privé : son effet avant → après est écrit dans la question `depot_github`, et la réponse vaut confirmation. Toute autre écriture hors de ce guide se montre avant → après et attend un oui.

**Codex.** Tout le parcours, étapes 1 à 7, se lance avec l'accès complet (hors du bac à sable) : demande-le pour chaque commande, ou une fois pour toutes. Les étapes 1 à 4 écrivent hors du dossier de travail ou ont besoin du réseau (Homebrew, `brew install`, `gh auth login`, `gh auth setup-git`, `git config --global`, clone dans `~/Cockpit`), et `cockpit`, `with-secrets` et les CLI des gestionnaires s'arrêtent dans le bac à sable avec le code 6. Un échec dans le bac à sable (réseau refusé, écriture refusée, code 6) ne se règle pas en relançant tel quel : relance avec l'accès complet.

**Ton.** Commence par un message court : ce qui va se passer (quelques questions, une ou deux connexions à valider, environ 10 minutes) et comment revenir en arrière. `bash ~/.cockpit-backup/dernier/restaurer.sh`, qui n'existe qu'après le premier `setup`, remet les instructions, les liens de skills, les MCP et la tâche launchd de Cockpit. Il laisse en place Homebrew et les outils installés, la connexion de `gh`, le dépôt GitHub créé, l'identité de cette machine chez le gestionnaire et la configuration git globale. Ensuite, ne recopie pas les sorties des commandes : résume chaque étape en une phrase. Si une étape échoue, suis son paragraphe « Si ça échoue ». Si rien n'y correspond, montre le message d'erreur, puis [le dépannage](depannage.md).

**Sous Windows**, lis d'abord la section [Sous Windows](#sous-windows) : elle remplace les étapes 1 et 2 et dit comment lancer les commandes.

**Chaque commande se suffit.** Ton shell ne garde rien d'une commande à l'autre : ni variable, ni dossier courant. Chaque bloc de ce guide commence donc par `export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"` (Homebrew neuf sur Apple Silicon n'est pas dans ton `PATH`) et écrit `~/Cockpit/bin/cockpit` en entier. Garde ce préfixe dans toute commande qui appelle `brew`, `gh`, `jq` ou `cockpit`.

## Sous Windows

Cockpit tourne sous Windows 10 ou 11, dans Git Bash (fourni par Git for Windows). Le reste du guide s'applique tel quel, avec ces différences.

**Lancer les commandes.** Chaque bloc de ce guide est du bash. L'outil Bash de Claude Code (y compris dans T3 Code) passe déjà par Git Bash. Avec Codex, lance chaque bloc par Git Bash : `& "$env:ProgramFiles\Git\bin\bash.exe" -lc '<bloc>'`. Le préfixe `export PATH=…` ne gêne pas, il ne sert qu'à macOS. Pour ouvrir une page, `start <lien>` remplace `open <lien>`.

**Étapes 1 et 2 sous Windows.** Elles deviennent :

```bash
git --version
winget --version
for o in gh:GitHub.cli jq:jqlang.jq; do command -v "${o%%:*}" >/dev/null || winget install -e --id "${o#*:}" --accept-source-agreements --accept-package-agreements; done
```

**Résultat attendu** : une version de git, puis de winget. `gh` et `jq` s'installent s'ils manquent. Un `gh` ou un `jq` tout juste installé n'est visible qu'une fois Git Bash relancé : l'étape 4 les retrouve d'elle-même.

**Si ça échoue** :

- `git: command not found`, ou l'outil Bash est introuvable : Git for Windows manque. Lance `winget install -e --id Git.Git` dans PowerShell (ou télécharge-le sur `https://git-scm.com/download/win`), garde les choix par défaut, puis rouvre l'agent.
- `winget: command not found` : installe « App Installer » depuis le Microsoft Store, puis relance.

**Liens.** Cockpit relie skills et instructions par des liens symboliques. Windows ne les permet qu'avec le mode développeur activé (Paramètres, Système, Pour les développeurs). Sans lui, Cockpit pose une jonction pour un dossier et une copie pour un fichier, que `cockpit link` remet à jour. Le mode développeur reste facultatif.

**Depuis PowerShell.** `cockpit setup` ajoute au `PATH` trois lanceurs : `cockpit <commande>`, `with-secrets <service> -- <commande>` et `cockpit-bash '<commande bash>'`. Ouvre un nouveau PowerShell pour les voir.

**Ce qui change.** Le Gestionnaire d'identifiants Windows remplace le trousseau macOS, le Planificateur de tâches (tâche `Cockpit\pull`) remplace launchd, et `winget` remplace Homebrew. Le skill `google` fonctionne aussi : son `setup.sh` installe `gwscli.exe` (signature Google vérifiée) et Python par winget.

## 1. Vérifier le Mac et Homebrew

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
sw_vers -productVersion
brew --version
```

**Résultat attendu** : une version de macOS, puis une version de Homebrew. Passe à l'étape 2.

**Si ça échoue** :

- `sw_vers: command not found` : ce n'est pas un Mac. Sous Windows, suis la section [Sous Windows](#sous-windows). Ailleurs (Linux), arrête-toi et dis-le : Cockpit ne s'installe que sous macOS et Windows.
- `brew: command not found` : Homebrew manque. Il demande le mot de passe administrateur du Mac. Vérifie d'abord que la personne est administratrice : `id -Gn | grep -qw admin`. Sinon, arrête-toi : il faut qu'un administrateur installe Homebrew.
  - **T3 Code** : ouvre `request_secret` (`delivery: "file"`, libellé « Mot de passe de ta session macOS », raison « pour installer Homebrew, utilisé une seule fois et jamais gardé »). Tu reçois un fichier, par exemple `<fichier>`. Lance alors, en arrière-plan (l'installation dure quelques minutes) :
    ```bash
    d="$(mktemp -d)"
    printf '#!/bin/sh\ncat "%s"\n' "<fichier>" > "$d/askpass" && chmod 700 "$d/askpass"
    NONINTERACTIVE=1 SUDO_ASKPASS="$d/askpass" /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    rm -rf "$d" "<fichier>"
    ```
    Le mot de passe ne passe que par le fichier, lu par `sudo`. Efface le fichier et le script même si l'installation échoue.
  - **Claude Code et Codex** : c'est le seul moment où la personne ouvre le Terminal. Explique-le en une phrase, donne-lui la commande ci-dessous, puis pose une question « Homebrew est installé ? » avec les options « C'est fait (Recommandé) » et « Ça ne marche pas ».

    > **À toi de jouer** : ouvre l'app Terminal, colle cette commande, appuie sur Entrée, puis tape le mot de passe de ta session quand il est demandé (rien ne s'affiche pendant la saisie, c'est normal). Reviens ici quand c'est fini.
    >
    > ```bash
    > /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    > ```
  Puis relance le bloc du début de l'étape avant de continuer.

## 2. Installer git, gh et jq

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
for o in git gh jq; do command -v "$o" >/dev/null || brew install "$o"; done
gh --version && jq --version
```

**Résultat attendu** : une version de `gh`, puis une de `jq`. Ce qui était déjà là n'est pas réinstallé.

**Si ça échoue** : `brew install` affiche la cause. Sous Codex, vérifie d'abord que la commande avait l'accès complet : un réseau ou une écriture refusés dans le bac à sable ne se règlent qu'en la relançant avec cet accès. Sinon, c'est le plus souvent le réseau : relance la commande une fois. Si l'erreur demande `brew update` ou les outils de ligne de commande Xcode, lance `brew update` ou `xcode-select --install`, puis relance.

## 3. Connecter GitHub

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
gh auth status
```

**Résultat attendu** : `Logged in to github.com account <compte>`. Passe alors à `gh auth setup-git` ci-dessous.

Sinon, lance en arrière-plan :

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
gh auth login --web --clipboard --git-protocol https --hostname github.com
```

Elle affiche un code à usage unique (déjà copié dans le presse-papiers) et `https://github.com/login/device`, puis attend. Lance `open https://github.com/login/device` et écris à la personne : « Une page GitHub vient de s'ouvrir. Colle le code `<code>` (il est déjà dans ton presse-papiers), puis autorise GitHub CLI. » Attends la fin de la commande, puis vérifie `gh auth status`.

Enfin, pour que git utilise cette connexion (sauvegarde du profil) :

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
gh auth setup-git
```

**Si ça échoue** :

- Pas de compte GitHub : il en faut un. Donne le lien `https://github.com/signup`, attends que la personne te dise que c'est fait, puis relance la connexion.
- Code expiré ou commande terminée sans connexion : relance `gh auth login --web …` et donne le nouveau code.
- Sous Codex, `error connecting to api.github.com` ou une écriture refusée : la commande tournait dans le bac à sable. Relance-la avec l'accès complet.

## 4. Cloner Cockpit

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
bash -c "$(curl -fsSL https://raw.githubusercontent.com/noquioz/cockpit/main/install.sh)" -- --sans-setup
```

Le script ([install.sh](../install.sh), court) vérifie macOS et Homebrew (sous Windows, Git Bash et winget), installe ce qui manque parmi `git`, `gh` et `jq`, clone le moteur dans `~/Cockpit`, puis s'arrête sans rien demander.

**Résultat attendu** : la dernière ligne est `Cockpit est cloné. Étape suivante : ~/Cockpit/bin/cockpit setup --questions`.

**Si ça échoue** :

- `<chemin>/Cockpit existe et n'est pas un Cockpit` : un dossier `~/Cockpit` existe déjà. Demande : « Renommer ton dossier ~/Cockpit en ~/Cockpit.ancien pour installer Cockpit ? » avec « Oui, le renommer (Recommandé) » et « Non, arrêter ». Sur oui, `mv ~/Cockpit ~/Cockpit.ancien`, puis relance.
- `GitHub n'est pas connecté` : reviens à l'étape 3.
- `Homebrew est absent` : reviens à l'étape 1.
- `winget est absent` : voir la section [Sous Windows](#sous-windows).
- Sous Codex, `curl` ou le clone échouent sur le réseau, ou `~/Cockpit` ne peut pas être créé : relance avec l'accès complet.

## 5. Répondre aux questions de setup

Cockpit te donne ses questions une par une, en JSON. Tu les poses, tu ajoutes chaque réponse aux suivantes, puis tu lances l'installation avec toutes les réponses.

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
~/Cockpit/bin/cockpit setup --questions
```

Puis, avec les réponses déjà données, par exemple :

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
~/Cockpit/bin/cockpit setup --questions --profil nouveau --nom "Prénom Nom"
```

`setup --questions` ne modifie rien. Il répond par la prochaine question, ou par `{"fini":true}` :

```json
{"id":"fournisseur","type":"choix","question":"Quel gestionnaire de secrets garde les accès de Cockpit ?",
 "options":[{"valeur":"proton","libelle":"Proton Pass","description":"…","recommande":true}, …],
 "defaut":"proton","option":"--fournisseur"}
```

La réponse s'ajoute sous la forme `<option> <valeur>`, par exemple `--fournisseur proton`. Garde les valeurs telles quelles, entre guillemets (espaces, accents).

Selon le `type` :

- `choix` : une question avec les `options` (`libelle`, `description`). Celle qui a `recommande: true` vient en premier avec « (Recommandé) ». La réponse est sa `valeur`.
- `texte` : `defaut` devient l'option recommandée, plus la deuxième option donnée dans le tableau ci-dessous. Le reste passe par « Autre ».
- `secret` (`bws_jeton`) : T3 Code, `request_secret` avec `delivery: "file"` et `url` = `https://vault.bitwarden.com`. Ailleurs, préviens la personne qu'une fenêtre va s'ouvrir, puis lance en arrière-plan cette commande unique. Elle affiche d'abord le chemin du fichier, puis la fenêtre de `--dialogue` y écrit la valeur (fichier neuf, créé en mode 600) :
  ```bash
  export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
  d="$(mktemp -d)" && echo "Fichier : $d/jeton" && ~/Cockpit/bin/cockpit secret --dialogue --vers-fichier "$d/jeton" --titre "Jeton d'accès Bitwarden de cette machine" --lien https://vault.bitwarden.com
  ```
  La réponse est `--bws-jeton-fichier <fichier>`, avec le chemin affiché écrit en entier. `setup` le lit puis l'efface.
- `connexion` : lance `commande` en arrière-plan, précédée du préfixe `export PATH=…`, selon la règle des connexions : montre le lien (1Password : validation dans l'app), attends la fin, puis rappelle `setup --questions`. Sur un Mac neuf, elle installe d'abord son CLI s'il manque (par `brew`), puis demande la connexion. Pas de réponse à ajouter (`option` vaut `null`).

Ce que demande chaque question :

| `id` | Réponse | Comment la poser |
|---|---|---|
| `profil` | `--profil nouveau` ou `cloner` | « Créer un profil » pour un première machine, « Cloner un profil existant » si Cockpit tourne déjà sur une autre machine. |
| `url_profil` | `--url-profil <url>` | Les dépôts probables trouvés (commande ci-dessous, au plus 3), plus « Créer un nouveau profil plutôt », qui revient à `--profil nouveau`. Rien trouvé : « Créer un nouveau profil plutôt » et « Je colle l'URL » (par « Autre »). |
| `git_nom` | `--git-nom <nom>` | `defaut` en option recommandée. Deuxième option, la première de cette liste qui diffère de `defaut` : le nom du compte GitHub (`gh api user --jq '.name // empty'`), son identifiant (`gh api user --jq .login`), l'identifiant macOS (`id -un`), le premier mot de `defaut`. Si aucune ne diffère : « Utilisateur Cockpit ». |
| `git_email` | `--git-email <adresse>` | L'adresse privée de GitHub (recommandée), puis en deuxième option la première trouvée : l'adresse publique du compte GitHub, l'adresse du compte Apple de cette machine, sinon l'adresse locale `<id -un>@<nom court du Mac>.local` (« commits non liés à ton compte GitHub »). Commandes ci-dessous. |
| `nom` | `--nom <nom>` | `defaut` en option recommandée. Deuxième option, la première de cette liste qui diffère de `defaut` : le nom du compte GitHub (`gh api user --jq '.name // empty'`), son identifiant (`gh api user --jq .login`), l'identifiant macOS (`id -un`), le premier mot de `defaut`. Si aucune ne diffère : « Utilisateur Cockpit ». |
| `depot_github` | `--depot-github oui` ou `non` | Garde la question telle quelle : elle dit ce qui sera créé sur GitHub (avant → après). La réponse vaut confirmation. |
| `nom_depot` | `--nom-depot <nom>` | « Garder `cockpit-profil` (Recommandé) » et `cockpit`, le reste par « Autre ». Si le nom est déjà pris sur le compte, propose `cockpit-profil-2`. |
| `fournisseur` | `--fournisseur proton`, `1password`, `bitwarden` ou `trousseau` | Les quatre options, la recommandée d'abord (elle dépend des apps installées). Le tableau ci-dessous aide à répondre à « lequel choisir ? ». |
| `op_ecriture` | `--op-ecriture oui` ou `non` | Oui laisse Cockpit ranger les jetons de l'onboarding dans 1Password. |
| `bws_jeton` | `--bws-jeton-fichier <fichier>` | Type `secret`. Dis où créer le jeton : app web Bitwarden, Secrets Manager, Machine accounts, un machine account nommé comme dans la question, accès au projet de Cockpit, Access tokens. |
| `bws_projet` | `--bws-projet <identifiant>` | Les projets en options (il y en a toujours au moins 2 quand la question sort). S'il y en a plus de 4, propose les 3 premiers et laisse « Autre » pour un nom de la liste, que tu traduis en identifiant. |
| `connexion` | aucune | `commande` est `cockpit connexion` (Proton Pass, 1Password), suivie de `--fournisseur <valeur>` tant que le profil n'a pas encore de fournisseur. Proton Pass affiche un lien à ouvrir. 1Password demande une validation dans son app (Touch ID ou mot de passe), parfois encore pendant `setup` : préviens la personne. Si `op` ne trouve pas l'app, elle active 1Password, Réglages, Développeur, Intégrer avec 1Password CLI. |

Profil cloné : `setup` ne demande pas l'identité git, que le profil réclamera à son premier commit. Si `git config --global user.email` est vide, pose toi-même les questions « Ton nom pour les commits git de cette machine » et « Ton adresse e-mail pour les commits git » (mêmes propositions que `git_nom` et `git_email`), puis lance `git config --global user.name "<nom>"` et `git config --global user.email "<adresse>"` (sous Codex, avec l'accès complet).

Pour trouver les valeurs à proposer à `url_profil` (dépôts de profil probables) et à `git_email` (adresse publique et adresse privée de GitHub, adresse du compte Apple, adresse locale), une commande par ligne :

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
gh repo list --limit 100 --json name,url --jq '.[] | select(.name | test("cockpit")) | .url'
gh api user --jq '.email // empty'
gh api user --jq '"\(.id)+\(.login)@users.noreply.github.com"'
defaults read MobileMeAccounts Accounts 2>/dev/null | awk -F'"' '/AccountID/ { print $2; exit }'
echo "$(id -un)@$(scutil --get LocalHostName).local"
```

Les gestionnaires, pour répondre aux questions de la personne :

| Gestionnaire | Plusieurs machines | Sortie masquée | Journal d'audit | Écriture par Cockpit | Pour qui |
|---|---|---|---|---|---|
| Proton Pass | oui | oui | oui | oui, si l'agent de la machine est éditeur du coffre | **Recommandé pour plusieurs machines** |
| 1Password | oui | oui | offre Business | oui, si tu acceptes le droit `write_items` | **Recommandé pour plusieurs machines** |
| Bitwarden Secrets Manager | oui | non | oui | non, les secrets se créent dans l'app web | Si tu utilises déjà Bitwarden |
| Trousseau macOS (Gestionnaire d'identifiants sous Windows) | non, une seule machine | non | non | oui | **Pour un essai rapide**, rien à créer ailleurs |

Proton Pass, 1Password et Bitwarden demandent un compte et l'app installée. Le trousseau ne demande rien, mais ses valeurs restent sur cette machine.

**Regrouper les questions** (Claude Code et T3 Code) : pour en poser plusieurs d'un coup, rappelle `setup --questions` en ajoutant une réponse provisoire (la recommandée ou `defaut`) pour voir la suivante. Pose ensemble celles qui ne dépendent pas l'une de l'autre, par exemple `nom`, `depot_github` et `fournisseur`. Jamais `url_profil` avec `profil`, ni `nom_depot` avec `depot_github`. Remplace ensuite chaque réponse provisoire par la vraie avant de continuer.

Quand `setup --questions` répond `{"fini":true}`, lance l'installation avec toutes les réponses, et toujours `--sans-questions`, en arrière-plan ou avec un long délai (elle installe des outils). Sans cette option et sans réponse, `setup` passerait en mode Terminal et attendrait le clavier. C'est le cas quand `setup --questions` répond `{"fini":true}` dès le premier appel (profil déjà complet, réparation) : lance alors `~/Cockpit/bin/cockpit setup --sans-questions`, sans autre réponse.

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
~/Cockpit/bin/cockpit setup --profil nouveau --nom "Prénom Nom" --depot-github oui --nom-depot cockpit-profil --fournisseur proton --sans-questions
```

`setup` ne lit jamais le clavier. Il prend d'abord un instantané de ce qu'il va modifier, crée ou clone le profil, crée l'identité de cette machine chez le gestionnaire (limitée au seul coffre `Cockpit`), relie skills et instructions, puis lance `cockpit doctor`.

**Résultat attendu** : une suite de lignes ✅, la sortie de `cockpit doctor` et le code 0. Tu enchaînes toi-même à l'étape 7. Si la personne avait déjà un `~/.claude/CLAUDE.md` ou un `~/.codex/AGENTS.md`, il est sauvegardé dans `~/.cockpit-backup/` et l'onboarding le reprendra.

**Si ça échoue** :

- Code 2 et `Réponse manquante : --<option>.` : rappelle `setup --questions` avec les mêmes réponses, pose la question qui sort, puis relance `setup`. Ça arrive surtout après un clone (le contenu du profil n'est connu qu'une fois cloné). Sous Codex, vérifie aussi que `--questions` avait l'accès complet : sans lui, il ne peut rien vérifier chez le gestionnaire.
- Code 2 et `Connexion requise : lance cockpit connexion.` : rappelle `setup --questions` (sous Codex, avec l'accès complet), qui donne la question `connexion`. Fais la connexion, puis relance `setup`.
- Après chaque `setup`, retire `--bws-jeton-fichier` de tes réponses : le fichier est lu puis effacé, et le jeton est déjà rangé.
- Code 6 : tu es dans le bac à sable de Codex. Relance la même commande avec un accès complet.
- Code 1 avec `Profil sans dépôt distant` dans `doctor` : la personne a répondu non au dépôt GitHub. Ce n'est pas bloquant et ce n'est pas une erreur : ne repose pas la question. Dis-lui seulement : « Ton profil reste sur cette machine. Pour le sauvegarder plus tard, demande-moi de créer le dépôt. »
- `Clonage du profil impossible` : l'URL est fausse ou le compte GitHub n'y a pas accès. Repose la question `url_profil`.
- `Le dépôt cloné n'a pas de cockpit.json` : l'URL désigne un autre dépôt. Il a été retiré, repose la question `url_profil`.
- `Fenêtre de saisie impossible` ou `Saisie annulée` (`--dialogue`) : demande si la personne veut réessayer. En session SSH, sans écran, elle crée l'élément elle-même dans l'app de son gestionnaire.
- Une relance de `setup` avec les mêmes réponses reprend là où il s'est arrêté. Pour annuler ce que `setup` a modifié sur cette machine : `bash ~/.cockpit-backup/dernier/restaurer.sh` (voir la règle « Ton » pour ce qui reste).

## 6. Vérifier l'installation

```bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
~/Cockpit/bin/cockpit doctor
```

**Résultat attendu** : aucune ligne ❌ et un code de sortie 0. Les lignes ⚠️ sont des conseils, par exemple « aucune synchronisation enregistrée pour l'instant » ou « Instructions précédentes non reprises » (l'onboarding s'en charge). Résume l'état à la personne en une phrase : Cockpit est installé, avec quel gestionnaire, profil sauvegardé ou non.

**Si ça échoue** : chaque ligne ❌ dit quoi lancer. Le détail de chacune est dans [le dépannage](depannage.md). La plus fréquente au départ est « Profil sans dépôt distant ». Si la personne a refusé le dépôt à l'étape 5, ne le propose pas de nouveau : dis-lui que son profil reste sur cette machine et qu'elle pourra te demander de le sauvegarder plus tard (étape 9). Sinon, voir l'étape 9.

## 7. Configurer les intégrations (onboarding)

Enchaîne aussitôt, dans la même conversation. Ne demande pas à la personne de taper `/cockpit onboard` : le skill qui vient d'être lié n'est peut-être pas encore chargé dans ta session, et Codex ne voit les nouveaux skills qu'après un redémarrage. Lis plutôt le fichier et suis-le :

```bash
cat ~/Cockpit/skills/cockpit/onboard.md
```

Il applique les mêmes règles que ce guide :

1. Il reprend les anciennes instructions globales, s'il y en a, et propose de répartir chaque règle entre ce qui vaut pour toutes les machines, pour celle-ci seulement, pour un service ou pour un projet.
2. Il lance `~/Cockpit/bin/cockpit discover` (lecture seule) pour voir les apps, CLI et MCP, puis propose les intégrations recommandées en une question à cases à cocher (`multiSelect: true`, de 2 à 4 options par question, avec « Aucune pour l'instant » s'il le faut). Sans recommandation, il le dit et propose `/cockpit ajoute <service>` pour plus tard.
3. Pour chaque jeton, il ouvre la saisie sécurisée (`request_secret` dans T3 Code, `cockpit secret <élément> --dialogue --lien <page du jeton>` ailleurs), puis prouve chaque branchement par le `test.sh` du skill.
4. Il prend un instantané avant chaque écriture (`~/Cockpit/bin/cockpit backup --motif onboard`), puis relie tout avec `~/Cockpit/bin/cockpit link`.

**Résultat attendu** : les skills choisis apparaissent dans `~/.claude/skills` et `~/.codex/skills`, chaque `test.sh` passe, et `~/Cockpit/bin/cockpit doctor` n'affiche plus « Instructions précédentes non reprises ».

**Si ça échoue** : un `test.sh` en échec indique un jeton aux droits insuffisants ou mal rangé. Rouvre la saisie sécurisée, puis range la nouvelle valeur avec `--replace`. Un code 3, 4 ou 6 est expliqué dans [le dépannage](depannage.md).

## 8. Terminer

Dis à la personne, en quelques lignes : ce qui est branché (test réussi), ce qu'elle a refusé ou reporté, et comment revenir en arrière en une phrase (« Pour revenir en arrière, demande-le-moi, ou lance `bash ~/.cockpit-backup/dernier/restaurer.sh` »). Ajoute qu'elle pourra taper `/cockpit` dans une nouvelle conversation pour voir l'état de Cockpit.

**Résultat attendu** : `~/Cockpit/bin/cockpit doctor` sans ligne ❌ et le profil publié (`~/Cockpit/bin/cockpit sync`, proposé par l'onboarding).

**Si ça échoue** : s'il reste une ligne ❌, dis laquelle et ce qu'elle demande, d'après [le dépannage](depannage.md).

## 9. Sauvegarder ton profil

Ton profil (`~/Cockpit/profile/`) est un dépôt git privé à toi. Publie-le après chaque changement :

```bash
~/Cockpit/bin/cockpit sync "feat: premières intégrations"
```

**Résultat attendu** : d'abord la liste des fichiers qui vont être publiés, telle que la donne `git status --short` (par exemple `?? secrets/demo.env` pour un nouveau fichier, ` M cockpit.json` pour un fichier modifié), puis `Profil : publié et à jour.`, ou `Profil : rien à publier, déjà à jour.` Cette liste est voulue : elle te montre ce qui part dans le commit.

Si ton profil n'a pas encore de dépôt distant, tu vois plutôt l'avertissement `Profil sans dépôt distant : changements gardés sur cette machine, rien n'est sauvegardé ailleurs.` puis `Profil : enregistré localement.` Le commit est fait, mais il n'existe que sur cette machine. Ajoute un distant comme ci-dessous, puis relance `~/Cockpit/bin/cockpit sync`.

**Si ça échoue** :

- `Profil sans dépôt distant` (avertissement de `sync`, ou ligne rouge de `doctor`) : crée un dépôt privé et pousse le profil. C'est une action externe : l'agent te montre d'abord l'effet (avant : profil seulement sur cette machine, après : dépôt privé `cockpit-profil` sur GitHub) et attend ton oui.
  ```bash
  gh repo create cockpit-profil --private --source ~/Cockpit/profile --push
  ```
  Tout distant git convient (GitLab, Gitea, dépôt nu sur un NAS) : `git -C ~/Cockpit/profile remote add origin <url>`, puis `git -C ~/Cockpit/profile push -u origin main`.
- `publication refusée, secret probable en clair` : un fichier du profil contient une valeur. Range-la avec la saisie sécurisée, remplace-la par une référence `cockpit://`, puis relance.
- `conflit avec les changements de l'autre machine` : rien n'a été publié. Les fichiers en cause sont listés, à résoudre à la main.

## 10. Ajouter une deuxième machine

Sur la nouvelle machine, colle le même message à ton agent. À la question du profil, choisis « Cloner un profil existant » : l'agent te propose l'URL de ton dépôt de profil. Pour la retrouver depuis le première machine :

```bash
git -C ~/Cockpit/profile remote get-url origin
```

**Résultat attendu** : une URL du type `https://github.com/<ton-compte>/cockpit-profil.git`. Sur la nouvelle machine, `cockpit setup` reprend le gestionnaire déjà choisi, crée l'identité de cette machine chez lui et finit par `cockpit doctor`. Tu valides une connexion une fois par Mac : dans le navigateur avec Proton Pass, dans l'app avec 1Password. Chaque machine a sa propre identité sur le même coffre.

Ce qui ne vaut que pour une machine va dans `~/Cockpit/profile/machines/<nom-de-la-machine>.md`, ajouté aux instructions de cette machine seulement.

**Si ça échoue** :

- `Clonage du profil impossible` : vérifie l'URL et que `gh auth status` est connecté au bon compte.
- `Le dépôt cloné n'a pas de cockpit.json` : l'URL désigne un autre dépôt. Il a été retiré, l'agent te repose la question.
- Avec le trousseau macOS, les valeurs ne suivent pas : `~/Cockpit/bin/cockpit doctor --secrets` liste les éléments à recréer sur cette machine (noms seulement). Pour plusieurs machines, préfère Proton Pass ou 1Password.

## 11. Revenir en arrière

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

## 12. Mettre à jour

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

## 13. Désinstaller

Par l'agent : il pose la question avec l'outil de questions de l'interface, « Désinstaller Cockpit de cette machine ? », en disant ce qui sera retiré (ci-dessous), avec les options « Oui, désinstaller (Recommandé) » et « Non, garder Cockpit ». Sur oui, il lance (sous Codex, avec l'accès complet) :

```bash
~/Cockpit/bin/cockpit uninstall --oui
```

Dans le Terminal, sans agent, `~/Cockpit/bin/cockpit uninstall` liste ce qu'il va retirer, puis demande « Désinstaller Cockpit ? [o/N] » (réponds `o`). Dans les deux cas, un instantané est pris avant. Elle retire la tâche launchd, les liens de skills vers Cockpit, les MCP rendus par Cockpit et les liens `CLAUDE.md` et `AGENTS.md`, en remettant tes anciennes instructions si elles avaient été sauvegardées, fichier ou lien (stow, chezmoi). Elle ne touche ni au profil, ni au coffre, ni au trousseau, ni aux dépôts.

Une fois désinstallé, `cockpit link`, `cockpit sync` et `cockpit pull` réinstallent les liens. Ne les lance que si tu veux réinstaller Cockpit. `cockpit restore` ramène l'état d'avant la désinstallation, liens compris.

**Résultat attendu** : `Cockpit est désinstallé.`, puis les chemins du moteur et du profil, à supprimer à la main si tu le veux.

**Si ça échoue** : `cockpit restore` revient en arrière. Avant de supprimer `~/Cockpit`, vérifie que ton profil est poussé (`git -C ~/Cockpit/profile status` puis `~/Cockpit/bin/cockpit sync`), puisqu'il vit dans `~/Cockpit/profile`.

## Sans agent

Tu peux aussi tout faire toi-même dans l'app Terminal. Il te faut macOS, [Homebrew](https://brew.sh) et une identité git (`git config --global user.name "<ton-nom>"` et `git config --global user.email "<ton-adresse>"`). Lis d'abord le script, il est court : [install.sh](../install.sh). Puis lance :

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/noquioz/cockpit/main/install.sh)"
```

Le script installe `git`, `gh` et `jq` s'ils manquent, te connecte à GitHub si besoin (`gh auth login`, code à valider dans le navigateur), clone le moteur dans `~/Cockpit`, puis lance `cockpit setup`, qui prend un instantané puis te pose ses questions au clavier :

1. **Profil** : `2` pour créer un profil (première machine), `1` pour cloner un profil existant (voir l'étape 10).
2. **Ton nom**, propriétaire du profil.
3. **Dépôt GitHub privé** pour sauvegarder le profil : réponds `o` pour que Cockpit le crée (`cockpit-profil` par défaut). C'est une action externe, elle n'a lieu que sur ton oui.
4. **Gestionnaire de secrets** (voir le tableau de l'étape 5). Le menu a un ordre fixe : `1` 1Password, `2` Proton Pass, `3` Bitwarden, `4` Trousseau macOS. Une réponse vide prend le fournisseur « recommandé » affiché entre crochets (`Choix [2] :`), qui dépend des apps installées sur ton Mac. Pour le Trousseau macOS, réponds donc `4`.

Pour scripter l'installation, une ligne par réponse (profil, nom, dépôt GitHub, fournisseur). Avant tout clone, passe-les au script téléchargé :

```bash
printf '%s\n' 2 Essai N 4 | bash -c "$(curl -fsSL https://raw.githubusercontent.com/noquioz/cockpit/main/install.sh)"
```

(`printf … | bash install.sh` ne convient que si tu as déjà le dépôt cloné et que tu lances le script depuis son dossier.)

Si les réponses s'épuisent, seul le fournisseur a une valeur par défaut (le « recommandé »). Le choix du profil s'arrête sur « Choix invalide » et ton nom sur « Nom vide », sans rien créer. Une réponse vide au dépôt GitHub vaut non : aucun dépôt n'est créé.

Puis vient l'identité de cette machine chez ton gestionnaire, limitée au seul coffre `Cockpit` :

> **À toi de jouer**, selon ton gestionnaire :
> - **Proton Pass** : ouvre le lien affiché et valide la connexion dans le navigateur. Cockpit crée le coffre `Cockpit` s'il manque, puis l'agent `cockpit-<nom-de-la-machine>`, valable 1 an.
> - **1Password** : dans l'app, active Réglages, Développeur, Intégrer avec 1Password CLI (ou lance `op signin`). Réponds ensuite à la question du droit `write_items` : `o` permet à Cockpit de ranger tes secrets, sinon tu les créeras dans l'app.
> - **Bitwarden** : dans l'app web, Secrets Manager, crée un machine account `cockpit-<nom-de-la-machine>`, donne-lui accès au projet de Cockpit, crée-lui un jeton d'accès et colle-le quand le terminal le demande. La saisie reste invisible.
> - **Trousseau macOS** : rien à faire.

**Résultat attendu** : une suite de lignes ✅, la sortie de `cockpit doctor`, puis la dernière ligne :

```text
Ouvre ton agent et tape /cockpit onboard : Cockpit y détecte tes outils et te recommande des intégrations.
```

Fais-le : l'onboarding de l'étape 7 se lance par `/cockpit onboard` (ou « Suis l'onboarding du skill cockpit » si ton agent ne connaît pas cette syntaxe). Pour chaque jeton, l'agent ouvre la saisie sécurisée avec le lien de la page qui le crée. Ne colle jamais un jeton dans la conversation.

Des avertissements ⚠️ sont normaux à ce stade, par exemple « aucune synchronisation enregistrée pour l'instant », « Instructions précédentes non reprises », « Pas de motif personnel dans profile/neutralite.txt, neutralité du moteur non vérifiée » (`neutralite.txt` liste les motifs personnels qui ne doivent jamais partir dans le moteur : il ne compte que si tu publies des changements du moteur) ou, après un `restore`, « Mises à jour suspendues depuis un retour arrière » (voir l'étape 12).

**Si ça échoue** :

- `Homebrew est absent` : installe-le depuis [brew.sh](https://brew.sh) avec la commande officielle, puis ouvre un nouveau terminal.
  ```bash
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  ```
- `<chemin>/Cockpit existe et n'est pas un Cockpit. Rien n'a été modifié : déplace ce dossier puis relance.` (`<chemin>` est ton dossier personnel) : déplace ce dossier, puis relance.
- `Identité git absente` : donne ton nom et ton adresse à git (voir plus haut), puis relance `~/Cockpit/bin/cockpit setup`.
- Sans curl, installation à la main : `gh repo clone noquioz/cockpit ~/Cockpit`, puis `~/Cockpit/bin/cockpit setup`.
- Une relance de `~/Cockpit/bin/cockpit setup` reprend là où l'installation s'est arrêtée.
- Pour annuler, la commande affichée par `install.sh` remet ce que Cockpit a modifié (instructions, liens de skills, MCP, tâche launchd) : `bash ~/.cockpit-backup/dernier/restaurer.sh`. Homebrew, `gh`, le dépôt GitHub, l'identité de cette machine chez le gestionnaire et la configuration git globale restent. Si ce fichier n'existe pas, `setup` n'avait encore rien modifié.
- Le reste est décrit dans [le dépannage](depannage.md).
