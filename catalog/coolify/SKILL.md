---
name: coolify
description: Instance Coolify (auto-hébergée) de l'utilisateur via son API : applications, bases de données, services, serveurs, déploiements. Utiliser dès que la demande parle de Coolify, d'un déploiement, d'une application hébergée sur ses VPS ou d'un lien vers son instance Coolify.
---

# Coolify

Accès à l'API Coolify (`<url>/api/v1`) via `scripts/coolify.sh`. L'adresse de l'instance est lue dans le réglage `services.coolify.url` de `profile/cockpit.json` (par exemple `https://coolify.exemple.ch`, toujours en `https://`). Sans ce réglage, le script s'arrête avec le code 7.

Le token arrive dans la variable `COOLIFY_TOKEN`, injectée par `with-secrets` (skill `secrets`) depuis la référence de `profile/secrets/coolify.env`, jamais dans un fichier ni dans la conversation.

## Accès

Le compte, l'élément du coffre, les droits effectifs du token et leur date de vérification sont décrits dans `profile/knowledge/comptes.md`. Si le token a des droits plus larges que la lecture (`read:sensitive`, écriture, déploiement), ne jamais afficher les valeurs lues.

## Appel

```bash
WS="$HOME/Cockpit/skills/secrets/scripts/with-secrets"
S="$HOME/Cockpit/catalog/coolify/scripts/coolify.sh"
"$WS" coolify -- "$S" GET /applications | jq '.[] | {uuid, name, status, fqdn}'
"$WS" coolify -- "$S" GET /servers
"$WS" coolify -- "$S" GET /databases
"$WS" coolify -- "$S" GET /deployments
```

Le script renvoie le JSON sur stdout et sort en erreur (`HTTP <code>` sur stderr) si le statut est ≥ 400. Filtrer avec `jq`.

Vérifier l'accès : `"$WS" coolify -- "$HOME/Cockpit/catalog/coolify/test.sh"`.

## Règles

- Lecture libre. Déployer, redémarrer, arrêter, créer, modifier ou supprimer : confirmation explicite de l'utilisateur après lui avoir montré l'effet (avant → après).
- `/deploy`, `…/start|stop|restart|validate`, `/enable` et `/disable` agissent même appelés en `GET` : le script les refuse sans `--agir` en premier argument, à n'ajouter qu'après l'accord de l'utilisateur (`"$S" --agir GET '/deploy?uuid=…'`).
- L'instance peut porter la production : respecter la fenêtre de maintenance décrite dans `profile/knowledge/` (s'il y en a une).
- Ne pas demander `read:sensitive` : il exposerait les variables d'environnement et les mots de passe des applications.
- Ne jamais afficher, copier ou journaliser un token.

## Créer ou renouveler le token

1. Ouvrir la saisie sécurisée (lien : `<url>/security/api-tokens`, soit *Keys & Tokens → API Tokens → New token*), sans `read:sensitive`.
2. Ranger le token reçu : `cockpit secret <élément> --file <fichier>` (skill `secrets`), où `<élément>` est celui de la référence `COOLIFY_TOKEN` dans `profile/secrets/coolify.env`.
