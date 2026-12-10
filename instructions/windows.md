# Cette machine : Windows

- Cockpit tourne dans Git Bash : ses commandes et les scripts des skills sont en bash. Dans Git Bash, les chemins s'écrivent `~/Cockpit/…` ou `/c/Users/…`, jamais `C:\…`.
- Depuis PowerShell, trois lanceurs sont dans le `PATH` :
  - `cockpit <commande>` pour `~/Cockpit/bin/cockpit`,
  - `with-secrets <service> -- <commande>`,
  - `cockpit-bash '<commande bash>'` pour tout le reste, par exemple `cockpit-bash '~/Cockpit/skills/secrets/scripts/with-secrets notion -- ~/Cockpit/catalog/notion/scripts/notion.sh whoami'`.
- Les paquets s'installent par `winget`, pas par Homebrew.
