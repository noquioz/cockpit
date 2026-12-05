---
name: n8n
description: Automatisations n8n de l'utilisateur (n8n Cloud ou instance auto-hébergée) via le CLI officiel n8n : lister, lire, créer, modifier, activer des workflows, consulter les exécutions en erreur, credentials, data tables. Utiliser dès que la demande parle de n8n, d'un workflow, d'une automatisation, d'une exécution échouée ou d'un lien vers une instance n8n (par exemple *.app.n8n.cloud).
---

# n8n

CLI officiel `@n8n/cli` (versions verrouillées par `package-lock.json`, installées au premier appel) appelé par `scripts/n8n.sh`. La clé d'API arrive dans la variable `N8N_API_KEY`, injectée par `with-secrets` (skill `secrets`) depuis la référence de `profile/secrets/n8n.env`. Le compte et l'élément du coffre sont décrits dans `profile/knowledge/comptes.md`.

```bash
WS="$HOME/Cockpit/skills/secrets/scripts/with-secrets"
N="$HOME/Cockpit/catalog/n8n/scripts/n8n.sh"
"$WS" n8n -- "$N" workflow list --format=json | jq '.[] | {id, name, active}'
"$WS" n8n -- "$N" workflow get <id> --format=json
"$WS" n8n -- "$N" execution list --status=error --limit=10
```

Sujets disponibles : `workflow`, `execution`, `credential`, `project`, `tag`, `variable`, `data-table`, `user`, `audit`. Chaque commande accepte `--help`.

L'adresse de l'instance est lue dans le réglage `services.n8n.url` de `profile/cockpit.json` (par exemple `https://exemple.app.n8n.cloud`, toujours en `https://`). Sans ce réglage, le script s'arrête avec le code 7. Une adresse héritée de l'environnement est ignorée.

## Règles

- Lecture libre. `create`, `update`, `delete`, `activate`, `deactivate`, `transfer`, `retry`, `stop` exigent la confirmation explicite de l'utilisateur après lui avoir montré l'effet (avant → après). Avant de modifier un workflow, sauvegarder sa version actuelle (`workflow get` vers un fichier).
- Ne pas utiliser `config`, `login` ni `--api-key` (refusés par le script) : la clé ne doit pas être écrite sur disque.
- Ce CLI n'a pas la documentation des nœuds n8n : la chercher sur docs.n8n.io avant de construire un workflow.

## Vérifier l'accès

```bash
"$WS" n8n -- "$HOME/Cockpit/catalog/n8n/test.sh"
```
