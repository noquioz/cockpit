# Guide des testeurs

Merci de tester Cockpit. Ce guide dit quoi installer, quoi tester en priorité et comment signaler ce qui ne va pas. Tes retours décident de ce qui sera corrigé en premier.

## Prérequis

- Un Mac sous macOS, ou un PC sous Windows 10 ou 11 avec Git for Windows. Homebrew (ou winget) et la connexion à GitHub sont faits par l'installation s'ils manquent.
- Un compte GitHub.
- Claude Code, Codex ou T3 Code, ou plusieurs.
- Un gestionnaire de secrets parmi Proton Pass, 1Password et Bitwarden Secrets Manager, ou le trousseau macOS pour commencer sans rien créer ailleurs.

## Installer

Le plus simple, et ce qu'on veut tester d'abord : colle ce message à ton agent, puis laisse-le faire.

```text
Installe Cockpit en suivant https://github.com/noquioz/cockpit/blob/main/docs/installation.md
```

Sans agent, en une commande dans le Terminal, après avoir lu [install.sh](install.sh) :

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/noquioz/cockpit/main/install.sh)"
```

Après le script, ouvre ton agent et tape `/cockpit onboard`. Par l'agent, l'onboarding suit l'installation tout seul.

Avant de commencer, note la commande de retour arrière. Elle existe dès le premier `setup` et remet ce que Cockpit a modifié (instructions, liens de skills, MCP, tâche launchd), même si Cockpit ne marche plus. Homebrew, `gh`, le dépôt GitHub du profil, l'identité de cette machine chez le gestionnaire et la configuration git globale restent :

```bash
bash ~/.cockpit-backup/dernier/restaurer.sh
```

## Quoi tester en priorité

1. **L'installation par l'agent, dans chaque interface**. Colle le message ci-dessus dans Claude Code, dans Codex et dans T3 Code (sur des machines ou des essais différents). Vérifie que :
   - toutes les questions arrivent dans la conversation, en choix à cliquer ou en champ à remplir, avec une option « (Recommandé) »,
   - aucune question n'est posée dans le Terminal et l'agent ne te demande jamais de l'ouvrir (seule exception : installer Homebrew hors T3 Code),
   - la question du dépôt GitHub dit ce qui sera créé avant que rien ne le soit,
   - la connexion à GitHub (un code et un lien) et à Proton Pass (un lien) se valident dans le navigateur, celle à 1Password dans l'app 1Password (sans lien), sans rien taper ailleurs,
   - l'onboarding enchaîne seul, sans que tu tapes `/cockpit onboard`, et les intégrations se choisissent par cases à cocher,
   - le premier `doctor` est vert (ou seulement « Profil sans dépôt distant » si tu as refusé le dépôt).
   Dis-nous chaque fois où tu as hésité ou attendu sans savoir pourquoi.
2. **La fenêtre de saisie `--dialogue`** (Claude Code et Codex). Pour chaque jeton, une fenêtre macOS à champ masqué s'ouvre, avec un bouton « Ouvrir la page ». Vérifie que la valeur n'apparaît jamais dans la conversation, qu'« Annuler » n'enregistre rien, et que le skill branché passe son test. Pour l'essayer seule : `~/Cockpit/bin/cockpit secret --dialogue --vers-fichier "$(mktemp -d)/essai" --lien https://example.com` (la valeur va dans un fichier temporaire, rien n'est rangé dans ton coffre). Dans T3 Code, c'est la saisie sécurisée de T3 Code qui s'ouvre à la place.
3. **1Password et Bitwarden**. Ils ne sont vérifiés que par des CLI factices dans les tests. Un `setup`, un `cockpit doctor` vert, un `cockpit secret` (1Password) et un `test.sh` qui passe par `with-secrets` sont les retours les plus utiles.
4. **La recommandation de l'onboarding**. `/cockpit onboard` lance `cockpit discover` et te propose des skills d'après tes apps, CLI et MCP. Dis-nous ce qu'il a raté ou proposé à tort.
5. **La reprise de tes instructions**. Si tu avais déjà un `~/.claude/CLAUDE.md` ou un `~/.codex/AGENTS.md`, vérifie que rien ne s'est perdu et que la répartition proposée tient la route.
6. **Un service hors catalogue**. Demande à ton agent `/cockpit ajoute <service>` pour un service que tu utilises. Le skill doit être créé dans ton profil et son `test.sh` doit passer.
7. **Une deuxième machine**, idéalement sous l'autre système (Mac et PC). Clone ton profil sur une autre machine (étape 10 du guide d'installation), puis vérifie qu'un `cockpit sync` sur l'une arrive sur l'autre après `cockpit pull`.
8. **Le retour arrière**. `cockpit restore` après n'importe quelle étape doit remettre exactement l'état d'avant.

## Essai sans toucher à ton installation

Tu peux tout essayer dans un HOME temporaire, sans toucher à ta configuration, à ton trousseau ni à une tâche launchd existante. Ouvre une **nouvelle fenêtre de Terminal** : les variables ci-dessous ne vivront que là.

1. Un HOME temporaire, sans tâche launchd, avec une identité git d'essai :

   ```bash
   export ESSAI="$(mktemp -d)"
   export HOME="$ESSAI/home"
   mkdir -p "$HOME"
   export COCKPIT_SKIP_LAUNCHD=1
   git config --global user.name "Essai Cockpit"
   git config --global user.email "essai@example.invalid"
   ```

   `COCKPIT_SKIP_LAUNCHD=1` empêche `setup` d'installer la tâche horaire `ch.cockpit.pull`, qui remplacerait la tienne si tu as déjà Cockpit. `doctor` l'affiche alors en avertissement.

2. Un trousseau d'essai, pour le fournisseur trousseau. `COCKPIT_KEYCHAIN` dit à Cockpit de lire et d'écrire seulement dans ce fichier, jamais dans le trousseau de ta session :

   ```bash
   export COCKPIT_KEYCHAIN="$HOME/essai.keychain-db"
   security create-keychain -p essai "$COCKPIT_KEYCHAIN"
   security set-keychain-settings "$COCKPIT_KEYCHAIN"
   ```

   Le mot de passe `essai` ne protège que ce trousseau jetable. `set-keychain-settings` sans option évite qu'il se verrouille pendant l'essai.

3. Facultatif, d'anciennes instructions factices pour voir leur reprise :

   ```bash
   mkdir -p "$HOME/.claude" "$HOME/.codex"
   printf '# Mes règles\n\nToujours répondre en français.\n' > "$HOME/.claude/CLAUDE.md"
   printf '# Règles Codex\n\nTests avant chaque commit.\n' > "$HOME/.codex/AGENTS.md"
   ```

4. Installer depuis le dépôt public, sans connexion GitHub (`COCKPIT_CLONE_URL` clone par HTTPS) :

   ```bash
   COCKPIT_CLONE_URL=https://github.com/noquioz/cockpit.git \
     bash -c "$(curl -fsSL https://raw.githubusercontent.com/noquioz/cockpit/main/install.sh)"
   ```

   Réponds `2` (créer un profil), ton prénom, `N` au dépôt GitHub, puis `4`, le numéro du **Trousseau macOS** dans le menu (l'ordre est fixe : 1Password, Proton Pass, Bitwarden, Trousseau macOS). Une réponse vide prend le fournisseur « recommandé » affiché entre crochets (`Choix [2] :` par exemple), qui dépend des apps installées sur ton Mac : ce n'est pas forcément le Trousseau, et `setup` irait alors chercher le vrai gestionnaire. Pour enchaîner les réponses sans les taper, une ligne par réponse suffit :

   ```bash
   printf '%s\n' 2 Essai N 4 | COCKPIT_CLONE_URL=https://github.com/noquioz/cockpit.git \
     bash -c "$(curl -fsSL https://raw.githubusercontent.com/noquioz/cockpit/main/install.sh)"
   ```

   Si les réponses s'épuisent, la dernière question prend sa valeur par défaut sans prévenir. Vérifie donc que `4` est bien la dernière ligne.

   Sans dépôt GitHub, `setup` finit par une seule ligne rouge, « Profil sans dépôt distant », et un code 1. C'est attendu : l'étape suivante lui donne un dépôt local.

5. Sauvegarder le profil dans un dépôt local à la place de GitHub :

   ```bash
   git init -q --bare "$HOME/profil.git"
   git -C "$HOME/Cockpit/profile" remote add origin "$HOME/profil.git"
   git -C "$HOME/Cockpit/profile" push -q -u origin main
   ```

6. Ranger une valeur d'essai et la lire par `with-secrets` :

   ```bash
   printf 'valeur-essai' > "$HOME/valeur.txt"
   "$HOME/Cockpit/bin/cockpit" secret essai-demo --file "$HOME/valeur.txt"
   printf 'DEMO_TOKEN=cockpit://essai-demo/token\n' > "$HOME/Cockpit/profile/secrets/demo.env"
   "$HOME/Cockpit/skills/secrets/scripts/with-secrets" demo -- sh -c 'test -n "$DEMO_TOKEN" && echo "valeur reçue"'
   ```

7. Vérifier, désinstaller, puis revenir en arrière :

   ```bash
   "$HOME/Cockpit/bin/cockpit" doctor
   "$HOME/Cockpit/bin/cockpit" discover | jq .instructions
   "$HOME/Cockpit/bin/cockpit" uninstall
   "$HOME/Cockpit/bin/cockpit" restore --liste
   "$HOME/Cockpit/bin/cockpit" restore
   ```

   `uninstall` liste ce qu'il retire puis demande « Désinstaller Cockpit ? [o/N] » : réponds `o` (ou ajoute `--oui` pour sauter la question). Il prend un instantané juste avant. `restore` ramène donc cet état d'avant la désinstallation : il réinstalle les liens, c'est son rôle ici, et il demande lui aussi confirmation (`o`, ou `--oui`). Ne lance ni `sync`, ni `link`, ni `pull` entre les deux : ils réinstalleraient eux aussi les liens. Après ce `restore`, les mises à jour sont suspendues (avertissement « Mises à jour suspendues depuis un retour arrière » dans `doctor`) : `cockpit pull --reprendre` les relance. Un `restore` sans différence répond « Aucun changement », c'est normal.

8. Nettoyer, dans la même fenêtre : supprimer le trousseau d'essai (il est aussi retiré de la liste de recherche) et le dossier d'essai, puis fermer la fenêtre. `${ESSAI:?}` refuse d'agir si la variable est vide, ton vrai HOME ne risque rien.

   ```bash
   security delete-keychain "$COCKPIT_KEYCHAIN"
   rm -rf "${ESSAI:?}"
   exit
   ```

Ton agent ne connaît pas ce HOME temporaire. Pour essayer `/cockpit onboard` dans l'essai, lance `claude` ou `codex` depuis cette même fenêtre, il te demandera de te reconnecter.

## Signaler un problème

Ouvre une issue avec le modèle **Retour testeur** : [nouvelle issue](https://github.com/noquioz/cockpit/issues/new?template=retour-testeur.md) (modèle dans [.github/ISSUE_TEMPLATE/retour-testeur.md](.github/ISSUE_TEMPLATE/retour-testeur.md)).

- Donne ta machine et ta version de macOS ou de Windows, ton gestionnaire de secrets, ton agent, l'étape et la commande exacte.
- Colle la sortie de `~/Cockpit/bin/cockpit doctor`. Elle ne contient pas de valeur de secret, mais relis-la avant d'envoyer.
- **Jamais de valeur de secret** dans une issue : ni jeton, ni mot de passe, ni contenu d'un fichier reçu par la saisie sécurisée. Si un secret a fuité, révoque-le chez le service concerné.

[docs/depannage.md](docs/depannage.md) explique chaque code de sortie et chaque ligne rouge de `doctor`. Ça vaut le coup d'y jeter un œil avant d'ouvrir une issue.

## Limites connues

- macOS et Windows. Sous Windows, le skill `google` n'est pas disponible, et le Gestionnaire d'identifiants, les jonctions et la tâche planifiée n'ont été essayés qu'en bac à sable : signale tout écart.
- Bitwarden : Cockpit ne range pas de secret par le CLI (la valeur passerait en argument de commande). Les secrets se créent dans l'app web Bitwarden.
- Bitwarden et le trousseau ne masquent pas les valeurs dans la sortie des commandes lancées par `with-secrets`.
- Le trousseau ne sert qu'une seule machine, sans journal d'audit.
- Le moteur, ses messages et sa documentation sont en français.
