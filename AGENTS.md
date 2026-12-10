# Cockpit : travailler sur le moteur

Consignes pour modifier le moteur de Cockpit lui-même. Ce fichier n'est pas une instruction globale : celles des agents sont générées par `cockpit link` à partir de `instructions/base.md` et de `profile/instructions.md`.

## Structure

- `bin/cockpit` et `lib/` : les commandes. `lib/providers/` : un adaptateur par fournisseur de secrets.
  - `lib/backup.sh` : instantanés (`backup`, `restore`, `backup_around`) et rétention.
  - `lib/uninstall.sh` : `cockpit uninstall`, réversible.
  - `lib/os/os.sh` : couche système. Charge `lib/os/macos.sh` ou `lib/os/windows.sh` (Git Bash), qui offrent les mêmes fonctions `os_*` (liens, tâche horaire, coffre local, paquets, lanceurs, outils). `lib/os/windows/` : scripts PowerShell et modèle VBScript.
  - `lib/schedule.sh` : tâche horaire de `cockpit pull` (launchd ou Planificateur de tâches).
  - `lib/instructions.sh` : instructions globales existantes de l'utilisateur (détection pour `discover`, avertissement de `doctor`).
- `install.sh` : installation en une commande (macOS et Homebrew, ou Git Bash et winget, puis `git` et `gh`, clone, puis `cockpit setup`).
- `skills/` : skills toujours liés (`cockpit`, `secrets`).
- `catalog/` : skills activables, liés seulement s'ils figurent dans `skills` de `profile/cockpit.json`.
- `instructions/base.md` : instructions globales communes à tous les utilisateurs. `instructions/macos.md` et `instructions/windows.md` : ajoutées selon le système.
- `templates/` : modèles de skill de service et de profil, et `restaurer.sh`, copié dans chaque instantané avec ses chemins en dur. Il ne charge rien du moteur.
- `docs/` : documentation publiée (`installation.md`, `architecture.md`, `depannage.md`). `docs/superpowers/` (specs et plans) n'est pas publié.
- `README.md`, `TESTEURS.md`, `LICENSE`, `.github/ISSUE_TEMPLATE/` : contenu public du dépôt.
- `tools/fichiers-publies.sh` : liste des fichiers publiés (`git ls-files` sans `docs/superpowers/` ni `.superpowers/`).
- `profile/` : profil privé de l'utilisateur, ignoré par le git du moteur. Une modification du moteur n'y écrit jamais et ne le committe jamais ici.
- `tests/` : tests bats. `tests/e2e/` (à venir) : installation réelle dans un HOME isolé.

## Règles

- TDD : écrire le test qui échoue, puis le code. `bats tests/` doit être vert avant chaque commit.
- Les tests tournent dans un bac à sable (`tests/helpers.bash` : `setup_sandbox`, `stub`, `add_profile`) avec un `HOME` temporaire et des commandes factices. Jamais d'appel réel à un service, jamais `cockpit link` sur le vrai `HOME`.
- Deux systèmes : macOS et Windows (Git Bash). Un outil propre à un système (`security`, `launchctl`, `brew`, `schtasks`, `powershell.exe`, `stat -f`…) ne s'appelle que dans `lib/os/`. `tests/os.bats` le vérifie, `tests/os-exceptions.txt` liste les exceptions. `use_os windows` (`tests/helpers.bash`) simule Windows dans un test.
- Bash 3.2 (`/bin/bash` de macOS) : pas de tableau associatif, ni `mapfile`, ni `${var,,}`. Ne jamais coller une variable à un caractère non ASCII (écrire `${nom}…`).
- `bin/cockpit` tourne en `set -euo pipefail`. Messages en français avec accents, sans point-virgule ni tiret long, via `say_ok`, `say_warn`, `say_err`.
- Codes de sortie : 2 usage, 3 machine non initialisée ou profil absent, 4 jeton expiré ou révoqué, 5 pas de fichier de références, 6 bac à sable Codex, 7 réglage absent de `cockpit.json`.
- Neutralité : aucun nom de personne, société, domaine, URL d'instance ni nom d'élément de coffre propre à quelqu'un dans le moteur. Ce qui est personnel va dans le profil, les réglages dans `services` de `cockpit.json` (`cockpit_setting`).
- Secrets : ne jamais committer de secret. Une valeur n'apparaît jamais dans un argument de processus, une sortie ou un journal. Les fichiers de références ne contiennent que des `cockpit://<élément>/<champ>`.
- Documentation (`.md` publiés) : en français, tutoiement, sans point-virgule hors code ni tiret long, dates au format 04.12.2026. `tests/docs.bats` le vérifie.
- Commits : Conventional Commits en français, par exemple `feat(link): …`, `fix(secrets): …`, `docs: …`, `test: …`.
