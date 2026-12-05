---
name: infomaniak
description: Compte Infomaniak de l'utilisateur via l'API officielle : produits, domaines, zones DNS, hébergements web. Utiliser dès que la demande parle d'Infomaniak, d'un nom de domaine, d'un enregistrement DNS ou d'un hébergement web chez Infomaniak.
---

# Infomaniak

Accès à l'API Infomaniak (`https://api.infomaniak.com`) via `scripts/infomaniak.sh`. Le token arrive dans la variable `INFOMANIAK_TOKEN`, injectée par `with-secrets` (skill `secrets`) depuis la référence de `profile/secrets/infomaniak.env`, jamais dans un fichier ni dans la conversation.

## Accès

Droits conseillés pour le token : `user_info`, `accounts`, `domain:read`, `dns:read`, `web`. Le compte, l'élément du coffre et les droits effectivement accordés sont décrits dans `profile/knowledge/comptes.md`.

## Appel

```bash
WS="$HOME/Cockpit/skills/secrets/scripts/with-secrets"
S="$HOME/Cockpit/catalog/infomaniak/scripts/infomaniak.sh"
"$WS" infomaniak -- "$S" GET /2/profile
"$WS" infomaniak -- "$S" GET /1/accounts
"$WS" infomaniak -- "$S" GET /2/zones/exemple.ch/records
"$WS" infomaniak -- "$S" GET '/1/products?service_name=hosting'      # hébergements web
"$WS" infomaniak -- "$S" GET '/1/products?per_page=200&page=2'       # paginé : lire .total et .pages
```

Le script renvoie le JSON sur stdout et sort en erreur (`HTTP <code>` sur stderr) si le statut est ≥ 400. Filtrer avec `jq`.

Vérifier l'accès : `"$WS" infomaniak -- "$HOME/Cockpit/catalog/infomaniak/test.sh"`.

Une erreur `zone_does_not_exists` signifie que le DNS du domaine n'est pas géré dans ce compte.

## Règles

- Lecture libre. Toute création, modification ou suppression (DNS, hébergement, produit) ou action payante : confirmation explicite de l'utilisateur après lui avoir montré l'effet (avant → après).
- Les mails et le SFTP Infomaniak ne sont pas couverts par ce skill (choix de conception).
- Le scope `web` peut permettre d'écrire : la règle de confirmation s'applique quels que soient les droits du token.
- Ne jamais afficher, copier ou journaliser un token.

## Créer ou renouveler le token

1. Ouvrir la saisie sécurisée (lien : `https://manager.infomaniak.com/v3/ng/profile/user/token/list`) en indiquant les droits conseillés ci-dessus.
2. Ranger le token reçu : `cockpit secret <élément> --file <fichier>` (skill `secrets`), où `<élément>` est celui de la référence `INFOMANIAK_TOKEN` dans `profile/secrets/infomaniak.env`.
