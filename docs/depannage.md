# Dépannage

Ici, `cockpit` désigne `~/Cockpit/bin/cockpit`. Lance d'abord `~/Cockpit/bin/cockpit doctor` : chaque ligne ❌ dit ce qui ne va pas et quoi lancer. Cette page reprend chaque code de sortie et chaque ligne rouge, avec sa cause et la commande qui règle.

## Remettre Cockpit comme avant

Si une opération de Cockpit a laissé ta machine dans un mauvais état, reviens au dernier instantané :

```bash
~/Cockpit/bin/cockpit restore
```

Si `cockpit` lui-même ne fonctionne plus (dossier `lib/` cassé, moteur à moitié mis à jour), ce script autonome fait la même chose sans rien charger du moteur :

```bash
bash ~/.cockpit-backup/dernier/restaurer.sh
```

Il prend d'abord un instantané `avant-restauration` (le retour arrière est donc lui aussi réversible), montre ce qui va changer, demande confirmation, remet tes fichiers et liens, remet le moteur et le profil sur leurs commits et suspend les mises à jour automatiques. Pour les reprendre ensuite : `~/Cockpit/bin/cockpit pull --reprendre`.

`~/Cockpit/bin/cockpit restore --liste` liste les instantanés. Pour revenir à un instantané précis : `bash ~/.cockpit-backup/<instantané>/restaurer.sh`.

## Codes de sortie

| Code | Signification | Messages typiques | Ce qui règle |
|---|---|---|---|
| 1 | Échec général | Le message qui précède | Lire le message, il nomme la cause. |
| 2 | Mauvais usage | `Usage : …`, `Choix invalide`, `Saisie vide`, `référence invalide. Attendu VAR=cockpit://<élément>/<champ>`, `Instantané inconnu`, `Aucun instantané à restaurer` | Corriger l'appel d'après la ligne `Usage`, ou la ligne signalée du fichier `profile/secrets/<service>.env`. Avec `with-secrets`, `--` est obligatoire avant la commande. |
| 3 | Machine non initialisée ou profil absent | `Machine non initialisée : aucun jeton…`, `Profil absent ou fournisseur non choisi`, `profile/cockpit.json est illisible`, `Trousseau verrouillé`, `Session 1Password personnelle absente`, `bws absent` | `~/Cockpit/bin/cockpit setup`. Trousseau verrouillé : ouvre ta session macOS (en SSH : `security unlock-keychain`). 1Password : active l'intégration CLI dans l'app ou lance `op signin`. |
| 4 | Jeton (ou token) machine expiré ou révoqué | `Connexion … refusée : jeton expiré ou révoqué … ou réseau indisponible` (Proton Pass : `token expiré ou révoqué`) | Vérifie le réseau, puis `~/Cockpit/bin/cockpit renew` dans ton terminal. |
| 5 | Pas de fichier de références | `Aucun fichier de secrets pour « <service> »` | Le service n'est pas branché : dans ton agent, `/cockpit ajoute <service>`, ou crée `~/Cockpit/profile/secrets/<service>.env`. |
| 6 | Lancé dans le bac à sable de Codex | `Commande lancée dans le bac à sable de Codex` | Relance la même commande avec un accès complet (demande d'élévation). |
| 7 | Réglage absent de `cockpit.json` | `Réglage services.<service>.<clé> absent de profile/cockpit.json`, `Réglage provider.vault absent` | Ajoute la valeur dans `services.<service>` (ou `provider.vault`) de `~/Cockpit/profile/cockpit.json`, puis `~/Cockpit/bin/cockpit sync "<message>"`. |

## Lignes rouges de `cockpit doctor`

### Liens et instructions

| Ligne rouge | Cause | Ce qui règle |
|---|---|---|
| ``Liens manquants ou incorrects : … lance `cockpit link`.`` | Un skill actif n'est pas lié dans `~/.claude/skills` ou `~/.codex/skills`, ou `CLAUDE.md` et `AGENTS.md` ne pointent pas vers les instructions générées. | `~/Cockpit/bin/cockpit link` |

### Profil

| Ligne rouge | Cause | Ce qui règle |
|---|---|---|
| `Profil absent ou fournisseur non choisi (…)` | Pas de `profile/cockpit.json`, ou `provider.type` vide. | `~/Cockpit/bin/cockpit setup` |
| `profile/cockpit.json est illisible (…)` | JSON invalide ou section `provider` mal formée. | Corrige le fichier à la main (`jq . ~/Cockpit/profile/cockpit.json` montre l'erreur), ou reviens à la version publiée avec `git -C ~/Cockpit/profile checkout cockpit.json`. |
| `jq absent` | L'outil `jq` manque. | `brew install jq` |
| `Fournisseur inconnu : …` | `provider.type` n'est ni `proton`, ni `onepassword`, ni `bitwarden`, ni `keychain`. | Corrige `provider.type` dans `profile/cockpit.json`. |
| `Profil introuvable : … manque.` | Le profil a été déplacé ou supprimé. | `~/Cockpit/bin/cockpit setup`, puis « cloner un profil existant ». |
| `profile/cockpit.json n'est pas un JSON valide.` | Erreur de syntaxe. | `jq . ~/Cockpit/profile/cockpit.json` montre la ligne fautive. |
| `Version de profil inconnue : …` | Champ `version` absent ou différent de 1. | Remets `"version": 1`. |
| `Aucun fournisseur de secrets choisi` | `provider.type` vide. | `~/Cockpit/bin/cockpit setup` |
| `Nom de skill invalide dans profile/cockpit.json : …` | Un nom de `skills` est vide, commence par un point ou contient autre chose que des lettres sans accent, des chiffres, des points, des tirets bas et des tirets. | Corrige la liste `skills`. |
| `Skill activé absent du catalogue : …` | Le skill a été renommé ou retiré du catalogue. | Retire-le de `skills`, ou mets le moteur à jour (`~/Cockpit/bin/cockpit pull`). |
| `Skill … présent à la fois dans le catalogue et dans profile/skills/.` | Deux skills portent le même nom. | Désactive celui du catalogue ou renomme le tien. |

### Gestionnaire de secrets

| Ligne rouge | Cause | Ce qui règle |
|---|---|---|
| `pass-cli absent` | CLI de Proton Pass non installé. | `brew install proton-pass-cli` |
| `op absent` | CLI de 1Password non installé. | `brew install --cask 1password-cli` |
| `bws absent` | CLI de Bitwarden non installé. | `~/Cockpit/bin/cockpit setup` l'installe (empreinte vérifiée). |
| `Réglage provider.vault absent de profile/cockpit.json` | Nom du coffre (ou du projet Bitwarden) manquant. | Ajoute `provider.vault` (`Cockpit` par défaut), ou relance `~/Cockpit/bin/cockpit setup` avec Bitwarden. |
| `Session de l'agent … impossible` (Proton Pass) | Jeton de l'agent de cette machine absent, expiré ou révoqué, ou réseau coupé. | `~/Cockpit/bin/cockpit renew`, ou `~/Cockpit/bin/cockpit setup` si cette machine n'a jamais été initialisé. |
| `Session du service account … impossible` (1Password) | Idem pour le service account. | `~/Cockpit/bin/cockpit renew` ou `~/Cockpit/bin/cockpit setup` |
| `Session du machine account … impossible` (Bitwarden) | Idem pour le machine account. Compte hébergé en Europe ou auto-hébergé : serveur à indiquer. | `~/Cockpit/bin/cockpit renew` ou `~/Cockpit/bin/cockpit setup`. Serveur : `BWS_SERVER_URL` ou `bws config server-base <adresse>`. |
| `Coffre « … » inaccessible pour …` ou `Projet « … » inaccessible pour …` | L'identité de cette machine n'a pas accès au coffre (ou au projet). | Donne-lui l'accès dans l'app de ton gestionnaire, ou corrige `provider.vault`. |
| `Éléments Proton de même nom dans « … »` | Deux éléments portent le même titre, une référence serait ambiguë. | Renomme l'un des deux dans l'app Proton Pass. |
| `Éléments 1Password de même nom dans « … »` | Idem dans 1Password. | Renomme l'un des deux dans l'app 1Password. |
| `Secrets de même clé dans le projet « … »` | Idem dans Bitwarden. | Supprime les doublons dans l'app web Bitwarden. |
| `Commande security introuvable` (trousseau) | Le trousseau ne fonctionne que sur macOS. | Choisis un autre gestionnaire. |
| `Trousseau verrouillé` | Session macOS fermée, ou connexion SSH. | Ouvre ta session, ou `security unlock-keychain` en SSH. |
| `Commande lancée dans le bac à sable de Codex` | `doctor` tourne dans le bac à sable, le gestionnaire y est inaccessible. | Relance avec un accès complet. |
| `Impossible de lire le nom de cette machine` | `scutil --get LocalHostName` ne répond pas. | Donne un nom local au Mac (Réglages Système, Général, Partage). Sous Windows, le nom vient de `COMPUTERNAME`. |

### Synchronisation

| Ligne rouge | Cause | Ce qui règle |
|---|---|---|
| `Tâche launchd ch.cockpit.pull absente` | La mise à jour horaire n'est pas installée. | `~/Cockpit/bin/cockpit setup`. Dans un essai avec `COCKPIT_SKIP_SCHEDULE=1` (ou l'ancien `COCKPIT_SKIP_LAUNCHD=1`), c'est un simple avertissement. |
| `Tâche planifiée Cockpit\pull absente` (Windows) | La mise à jour horaire n'est pas dans le Planificateur de tâches. | `~/Cockpit/bin/cockpit setup`. Si le Planificateur refuse la tâche, le message donne la commande `schtasks` à lancer dans PowerShell. |
| `Moteur : dernière synchronisation en échec : …` ou `Profil : dernière synchronisation en échec : …` | Le dernier `cockpit pull` a échoué. Le message dit pourquoi. | Voir les cas ci-dessous, puis `~/Cockpit/bin/cockpit pull`. |

Causes d'échec du pull, journalisées dans `~/Library/Logs/cockpit/pull.log` (sous Windows, `%LOCALAPPDATA%\cockpit\logs\pull.log`) :

- `dépôt modifié localement` : publie avec `~/Cockpit/bin/cockpit sync "<message>"` (profil) ou `~/Cockpit/bin/cockpit sync --moteur "<message>"` (moteur).
- `récupération impossible depuis le dépôt distant` : réseau ou accès. Vérifie `gh auth status`.
- `historique divergé avec le dépôt distant` : rien n'a été modifié. Profil : `~/Cockpit/bin/cockpit sync`. Moteur sans changement à toi : prends un instantané (`~/Cockpit/bin/cockpit backup`), puis `git -C ~/Cockpit fetch` et `git -C ~/Cockpit reset --keep '@{u}'`.
- `profil absent` ou `le profil n'est pas un dépôt git` : `~/Cockpit/bin/cockpit setup`.
- `link a échoué après la mise à jour` : `~/Cockpit/bin/cockpit link` montre l'erreur.
- `instantané impossible` : aucune mise à jour sans point de retour. Vérifie la place disque et les droits de `~/.cockpit-backup`.

### Sauvegarde du profil

| Ligne rouge | Cause | Ce qui règle |
|---|---|---|
| `Profil hors de git : rien n'est sauvegardé hors de cette machine.` | `~/Cockpit/profile` n'est pas un dépôt git. | `~/Cockpit/bin/cockpit setup` |
| `Profil sans dépôt distant : rien n'est sauvegardé hors de cette machine.` | Le profil n'a pas de distant. | `gh repo create cockpit-profil --private --source ~/Cockpit/profile --push`, ou `git -C ~/Cockpit/profile remote add origin <url>` puis `git -C ~/Cockpit/profile push -u origin main`. |
| `Profil : des commits ne sont pas poussés depuis plus de 7 jours` | Des changements n'existent que sur cette machine. | `~/Cockpit/bin/cockpit sync` |

### Secrets et neutralité

| Ligne rouge | Cause | Ce qui règle |
|---|---|---|
| `Moteur : secret probable en clair dans : …` | Un fichier suivi du moteur ressemble à une valeur de secret. | Retire la valeur du fichier (et de l'historique s'il est commité), range-la dans ton gestionnaire, révoque-la si elle a été publiée. |
| `Profil : secret probable en clair dans : …` | Un fichier du profil contient une valeur au lieu d'une référence `cockpit://`. | Range la valeur avec `~/Cockpit/bin/cockpit secret <élément> --file <fichier>` (par la saisie sécurisée), remplace-la par sa référence, puis révoque-la si elle a été poussée. |
| `Données personnelles dans le moteur : …` | Un fichier du moteur contient un de tes motifs de `profile/neutralite.txt`. `cockpit sync --moteur` refusera de publier. | Déplace ce contenu dans ton profil. |
| `Neutralité du moteur non vérifiable` | Motif invalide dans `profile/neutralite.txt`, ou erreur git. | Corrige le motif (une expression régulière étendue par ligne). |

### Sous Windows

| Ligne rouge | Cause | Ce qui règle |
|---|---|---|
| `Moteur : … fichier(s) avec des fins de ligne Windows` ou `Profil : …` | Des fichiers ont été extraits en CRLF, souvent par un `core.autocrlf=true` global. Un profil partagé avec un Mac doit rester en LF. | `~/Cockpit/bin/cockpit setup` règle le dépôt et extrait de nouveau les fichiers, puis `~/Cockpit/bin/cockpit sync "fins de ligne"` (ou `sync --moteur`) publie la correction. |
| `PowerShell introuvable (powershell.exe)` | Le Gestionnaire d'identifiants, la fenêtre de saisie et les lanceurs passent par PowerShell, qui n'est pas dans le `PATH` de Git Bash. | Vérifie que `C:\Windows\System32\WindowsPowerShell\v1.0` est dans le `PATH`, puis relance. |

Autres cas sous Windows :

- PowerShell refuse de lancer un script (`l'exécution de scripts est désactivée sur ce système`) : Cockpit lance ses scripts avec `-ExecutionPolicy Bypass`, ce message vient donc d'un script à toi. Une stratégie imposée par ton entreprise peut aussi bloquer Cockpit : demande à ton administrateur.
- `cockpit` ou `with-secrets` inconnus dans PowerShell : ouvre un nouveau PowerShell. S'ils manquent encore, ajoute `%LOCALAPPDATA%\cockpit\bin` à ton `PATH` utilisateur.
- `CLAUDE.md avait été modifié à la main` : sans mode développeur, `~/.claude/CLAUDE.md` est une copie. Modifie plutôt `profile/instructions.md`, puis `~/Cockpit/bin/cockpit link`. Ta version modifiée est sauvegardée dans `~/.cockpit-backup/`.
- `Impossible de lier … (ni lien ni jonction)` : le dossier de destination est en lecture seule ou sur un autre disque. Vérifie les droits de `~/.claude` et `~/.codex`.
- `Valeur trop longue pour le Gestionnaire d'identifiants` : une entrée y tient au plus 2560 octets, encodage compris (environ 1900 caractères). Une clé SSH longue va chez Proton Pass, 1Password ou Bitwarden.
- Un skill absent sous Windows : un skill du catalogue réservé à un système (champ `os` de `catalog/index.json`) n'est pas lié ailleurs, `doctor` et `link` le signalent sans erreur.

## Avertissements fréquents

Ces lignes ⚠️ ne font pas échouer `doctor` :

- `Instructions précédentes non reprises, lance /cockpit onboard` : tes anciens `CLAUDE.md` ou `AGENTS.md` sont sauvegardés dans `~/.cockpit-backup/` mais pas encore répartis dans ton profil.
- `Mises à jour suspendues depuis un retour arrière` : `~/Cockpit/bin/cockpit pull --reprendre`.
- `Synchronisation horaire non installée (COCKPIT_SKIP_SCHEDULE)` ou `(COCKPIT_SKIP_LAUNCHD)` : normal pendant un essai isolé.
- `Les valeurs des secrets n'existent que sur cette machine` : tu utilises le trousseau. `~/Cockpit/bin/cockpit doctor --secrets` liste les éléments à recréer en cas de perte, sans aucune valeur.
- `Plusieurs appareils sont inscrits mais le trousseau ne sert qu'une seule machine` : passe à Proton Pass, 1Password ou Bitwarden.
- ``machines/<nom>.md : aucun appareil « <nom> » n'a lancé `cockpit link` (nom d'appareil à corriger ?).`` : le nom du fichier ne correspond à aucune machine connue, ou cette machine est éteinte depuis longtemps.
- `changements locaux non publiés` ou `commits locaux non publiés` : `~/Cockpit/bin/cockpit sync "<message>"`.
- `aucune synchronisation réussie depuis plus de 24 h` : `~/Cockpit/bin/cockpit pull` montre l'erreur.

## Signaler un problème

Ouvre une issue avec le [modèle de retour testeur](https://github.com/noquioz/cockpit/issues/new?template=retour-testeur.md) et colle la sortie de `~/Cockpit/bin/cockpit doctor`. Elle ne contient jamais de valeur de secret, mais relis-la avant de l'envoyer.
