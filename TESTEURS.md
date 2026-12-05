# Guide des testeurs

Merci de tester Cockpit. Ce guide dit quoi installer, quoi tester en priorité et comment signaler ce qui ne va pas. Tes retours décident de ce qui sera corrigé en premier.

## Prérequis

- Un Mac sous macOS, avec [Homebrew](https://brew.sh).
- `gh` connecté à ton compte GitHub (`gh auth login`).
- Claude Code ou Codex, ou les deux.
- Un gestionnaire de secrets parmi Proton Pass, 1Password et Bitwarden Secrets Manager, ou le trousseau macOS pour commencer sans rien créer ailleurs.

## Installer

Suis [docs/installation.md](docs/installation.md), seul ou en le donnant à ton agent :

```text
Installe Cockpit en suivant https://github.com/noquioz/cockpit/blob/main/docs/installation.md
```

En une commande, après avoir lu [install.sh](install.sh) :

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/noquioz/cockpit/main/install.sh)"
```

Puis ouvre ton agent et tape `/cockpit onboard`.

Avant de commencer, note la commande de retour arrière. Elle remet ta machine comme avant, même si Cockpit ne marche plus :

```bash
bash ~/.cockpit-backup/dernier/restaurer.sh
```

## Quoi tester en priorité

1. **1Password et Bitwarden**. Ils ne sont vérifiés que par des CLI factices dans les tests. Un `setup`, un `cockpit doctor` vert, un `cockpit secret` (1Password) et un `test.sh` qui passe par `with-secrets` sont les retours les plus utiles.
2. **La recommandation de l'onboarding**. `/cockpit onboard` lance `cockpit discover` et te propose des skills d'après tes apps, CLI et MCP. Dis-nous ce qu'il a raté ou proposé à tort.
3. **La reprise de tes instructions**. Si tu avais déjà un `~/.claude/CLAUDE.md` ou un `~/.codex/AGENTS.md`, vérifie que rien ne s'est perdu et que la répartition proposée tient la route.
4. **Un service hors catalogue**. Demande à ton agent `/cockpit ajoute <service>` pour un service que tu utilises. Le skill doit être créé dans ton profil et son `test.sh` doit passer.
5. **Un deuxième Mac**. Clone ton profil sur un autre Mac (étape 8 du guide d'installation), puis vérifie qu'un `cockpit sync` sur l'un arrive sur l'autre après `cockpit pull`.
6. **Le retour arrière**. `cockpit restore` après n'importe quelle étape doit remettre exactement l'état d'avant.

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

- Donne ton Mac et ta version de macOS, ton gestionnaire de secrets, ton agent, l'étape et la commande exacte.
- Colle la sortie de `~/Cockpit/bin/cockpit doctor`. Elle ne contient pas de valeur de secret, mais relis-la avant d'envoyer.
- **Jamais de valeur de secret** dans une issue : ni jeton, ni mot de passe, ni contenu d'un fichier reçu par la saisie sécurisée. Si un secret a fuité, révoque-le chez le service concerné.

[docs/depannage.md](docs/depannage.md) explique chaque code de sortie et chaque ligne rouge de `doctor`. Ça vaut le coup d'y jeter un œil avant d'ouvrir une issue.

## Limites connues

- macOS seulement.
- Bitwarden : Cockpit ne range pas de secret par le CLI (la valeur passerait en argument de commande). Les secrets se créent dans l'app web Bitwarden.
- Bitwarden et le trousseau ne masquent pas les valeurs dans la sortie des commandes lancées par `with-secrets`.
- Le trousseau ne sert qu'un seul Mac, sans journal d'audit.
- Le moteur, ses messages et sa documentation sont en français.
