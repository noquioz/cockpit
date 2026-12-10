# Cette machine : Windows

- Cockpit tourne dans Git Bash. Ses commandes et les scripts des skills sont en bash.
- Depuis PowerShell : `cockpit <commande>` et `with-secrets <service> -- <commande>` passent par les lanceurs de Cockpit (dans le `PATH`), et un script de skill se lance par `bash <chemin>`, par exemple `with-secrets notion -- bash ~/Cockpit/catalog/notion/scripts/notion.sh whoami`.
- Dans Git Bash : les chemins s'écrivent `~/Cockpit/…` ou `/c/Users/…`, jamais `C:\…`.
- Les paquets s'installent par `winget`, pas par Homebrew.
