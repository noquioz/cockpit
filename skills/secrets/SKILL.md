---
name: secrets
description: Accès de l'utilisateur aux services (tokens, clés API, mots de passe machine, clés SSH des serveurs) via son gestionnaire de secrets (Proton Pass, 1Password, Bitwarden, trousseau macOS ou Gestionnaire d'identifiants Windows). Utiliser dès qu'une commande a besoin d'un token ou d'un secret, quand il faut ajouter, renouveler ou vérifier un accès, quand une erreur parle d'authentification, de token expiré ou de référence cockpit:// introuvable, ou pour l'audit des accès des IA (/secrets audit).
---

# Secrets

Les secrets vivent dans le gestionnaire choisi par l'utilisateur (`provider` de `profile/cockpit.json`), jamais dans un fichier, une variable d'environnement persistante ou la conversation. Chaque machine a une identité limitée au seul coffre (ou projet) de Cockpit, dont le jeton est dans le coffre local du système (trousseau macOS, Gestionnaire d'identifiants Windows). Elle est en lecture seule par défaut, sauf si l'utilisateur l'a élargie pour la saisie sécurisée.

## Fournisseurs

| | Proton Pass | 1Password | Bitwarden Secrets Manager | Coffre local (trousseau macOS ou Gestionnaire d'identifiants Windows) |
|---|---|---|---|---|
| Sortie masquée | oui | oui | non | non |
| Journal d'audit | oui | oui (offre Business) | oui (événements) | non |
| Plusieurs machines | oui | oui | oui | non, une seule machine |
| Écriture par `cockpit secret` | si l'agent de cette machine est éditeur | si le Service Account a `write_items` | impossible par le CLI (la valeur passerait en argument) : créer le secret dans l'app web, clé `<élément>/<champ>` | oui |
| Où créer un jeton ou un secret | app Proton Pass, coffre Cockpit | app 1Password, coffre Cockpit | app web Bitwarden, projet Cockpit | pas d'app : tout passe par `cockpit secret` |
| Serveur | sans objet | sans objet | bitwarden.com par défaut. Compte hébergé en Europe ou auto-hébergé : `BWS_SERVER_URL` ou `bws config server-base <adresse>` | sans objet |

Pour savoir lequel est actif : `~/Cockpit/bin/cockpit doctor`.

**Sortie non masquée (Bitwarden, trousseau)** : les valeurs peuvent apparaître telles quelles dans la sortie de la commande. Ne jamais afficher l'environnement (`env`, `printenv`, `set -x`) et ne jamais faire écho à une variable de secret. Coffre local : les valeurs n'existent que sur cette machine, `cockpit doctor --secrets` liste les éléments à recréer en cas de perte.

## Lancer une commande avec des secrets

```bash
WS="$HOME/Cockpit/skills/secrets/scripts/with-secrets"
"$WS" <service> -- <commande> [args…]
"$WS" bexio --reason "Liste des factures ouvertes" -- ~/Cockpit/catalog/bexio/scripts/bexio.sh <compte> GET /2.0/kb_invoice
```

- `<service>` désigne `~/Cockpit/profile/secrets/<service>.env`, qui ne contient que des références neutres :
  `BEXIO_TOKEN_SOCIETE_A=cockpit://bexio-societe-a/token`. Le fournisseur actif les traduit.
- La commande reçoit les vraies valeurs en variables d'environnement. Avec un fournisseur qui masque la sortie, elles y sont remplacées par un marqueur.
- La raison (`--reason`, sinon « service : commande ») est transmise au journal d'audit si le fournisseur en a un. Donner une raison parlante pour les opérations sensibles.
- Les jetons machine de tous les fournisseurs (et les sessions personnelles 1Password) sont retirés de l'environnement de la commande lancée. La session se renouvelle seule.
- Proton : la commande hérite de la session de l'agent (`PROTON_PASS_SESSION_DIR`). Comme elle pourrait aussi lire le trousseau de l'utilisateur, ne lancer par `with-secrets` que des commandes de confiance.
- **Codex : lancer `with-secrets`, `cockpit doctor|setup|connexion|secret|renew` et tout CLI du fournisseur hors bac à sable** (demander un accès complet pour la commande). Dans le bac à sable, le gestionnaire est inaccessible et la session risque d'être détruite : les scripts de Cockpit refusent alors avec le code 6.

## Codes de sortie et réactions

| Code | Signification | Que faire |
|---|---|---|
| 2 | Mauvais usage, ou ligne du fichier de références qui n'est pas `VAR=cockpit://<élément>/<champ>` | Corriger l'appel (`--` obligatoire avant la commande) ou la ligne signalée. |
| 3 | Machine non initialisée, profil absent ou illisible | Proposer `~/Cockpit/bin/cockpit setup` (ou `cockpit doctor`) à l'utilisateur. |
| 4 | Jeton machine expiré ou révoqué | Proposer `/cockpit renew`. |
| 5 | Pas de `profile/secrets/<service>.env` pour ce service | Le service n'est pas branché : `/cockpit ajoute <service>`. |
| 6 | Lancé dans le bac à sable de Codex | Relancer la même commande avec un accès complet. |
| 7 | Réglage absent de `profile/cockpit.json` (`services.<service>.<clé>`) | Demander la valeur à l'utilisateur et l'ajouter au profil. |
| autre | Code de la commande elle-même | Lire sa sortie. Une référence introuvable est signalée par le fournisseur : l'élément ou le champ manque. |

## Ajouter ou changer un secret

**Toujours par le champ de saisie sécurisée**, sans envoyer l'utilisateur dans une autre application. Ouvrir le champ directement, sans le proposer d'abord.

1. Ouvrir la saisie sécurisée, une par secret :
   - **T3 Code** : `request_secret` avec `delivery: "file"`, `url` = page du service où se crée le token, `reason` = droits à cocher et « sera enregistré dans le coffre Cockpit ». Puis ranger aussitôt le fichier reçu (il est effacé par la commande, sa valeur n'apparaît nulle part) :
     ```bash
     "$HOME/Cockpit/bin/cockpit" secret <service>-<compte> --file <fichier> [--field <champ>] [--replace]
     ```
   - **Ailleurs (Claude Code, Codex)** : `--dialogue` ouvre une fenêtre à champ masqué (macOS ou Windows) dans la session de l'utilisateur, avec un bouton « Ouvrir la page » vers `--lien`. La valeur va directement au gestionnaire, sans passer par un argument, une sortie ni la conversation :
     ```bash
     "$HOME/Cockpit/bin/cockpit" secret <service>-<compte> --dialogue --titre "Jeton <service> (droits : …)" --lien https://<page du jeton> [--field <champ>] [--replace]
     ```
     Avant de la lancer, prévenir l'utilisateur qu'une fenêtre va s'ouvrir, peut-être derrière ses autres fenêtres (une commande qui attend ne peut rien dire avant de finir). Puis la lancer en arrière-plan ou avec un long délai. Code 1 : saisie annulée ou fenêtre impossible, rien n'est écrit. Pour une valeur qu'une autre commande attend dans un fichier (par exemple le jeton Bitwarden de `setup`) : `cockpit secret --dialogue --vers-fichier <fichier>` (fichier qui n'existe pas encore, créé en mode 600).
   - Codex : lancer `cockpit secret` hors du bac à sable.
2. `--replace` renouvelle un élément existant. Un élément = un secret : `--replace` refuse un élément à plusieurs champs, à modifier dans l'app du fournisseur. Code 1 : l'ancien élément n'a pas pu être retiré, le signaler à l'utilisateur.
3. Ajouter la référence `cockpit://<élément>/<champ>` dans `~/Cockpit/profile/secrets/<service>.env`, puis vérifier l'accès avec le `test.sh` du service.

Exemple de `profile/secrets/<service>.env` (une ligne par secret, aucune valeur en clair, les commentaires `#` et lignes vides sont admis) :

```
# Une ligne par secret : NOM_DE_VARIABLE=cockpit://<service>-<compte>/<champ>
SERVICE_TOKEN=cockpit://service-compte/token
```

Ne pas lire le fichier reçu, ne pas l'utiliser autrement.

**En dernier recours**, seulement si ni la saisie sécurisée ni `--dialogue` ne sont possibles (session SSH ou sans écran, fenêtre impossible) ou si l'écriture est refusée (identité en lecture seule, Bitwarden sans écriture par le CLI) : l'utilisateur saisit lui-même dans l'app du fournisseur, coffre ou projet Cockpit, titre `<service>-<compte>` (unique), champ **caché** `token`.

Rendre l'identité d'une autre machine éditrice élargit ses droits : à faire seulement avec l'accord de l'utilisateur, depuis sa session personnelle chez le fournisseur.

## Audit

`/secrets audit` : consulter le journal d'audit du fournisseur (Proton : `pass-cli agent monitor cockpit-<nom-de-la-machine>`, nom exact via `cockpit doctor`). Cela exige la session personnelle de l'utilisateur. Si la commande échoue, lui donner la commande à lancer dans son terminal. Le trousseau n'a pas de journal d'audit.

## Règles

- Ne jamais afficher, copier, journaliser ni écrire une valeur de secret. Ne jamais demander à l'utilisateur de coller un secret dans la conversation.
- Ne jamais lire un champ secret directement avec le CLI du fournisseur, ni désactiver le masquage, ni contourner `with-secrets`.
- Ne jamais écrire un token de Cockpit dans un fichier de configuration (MCP, `.env`, etc.) : déclarer plutôt le MCP dans `~/Cockpit/profile/mcp/servers.json` avec `secrets_service`.
- Exception : un secret propre à un seul projet ne va pas dans Cockpit mais dans le `.env` de ce projet (ignoré par git, nom documenté dans `.env.example`). Le saisir par le champ de saisie sécurisée et l'écrire dans le `.env` sans l'afficher.
- Les coffres personnels de l'utilisateur, hors coffre Cockpit, sont hors limites.
