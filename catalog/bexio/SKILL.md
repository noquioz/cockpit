---
name: bexio
description: Accès à l'API Bexio de l'utilisateur (un ou plusieurs comptes, un par société) : lire et modifier offres, factures, commandes, contacts, articles, projets. Utiliser dès que la demande mentionne Bexio, une offre/facture « OF-… », « RE-… », un lien office.bexio.com, ou demande de créer/modifier un document commercial.
---

# Bexio

Accès direct à l'API REST Bexio (`https://api.bexio.com`) via `scripts/bexio.sh`. Les tokens sont injectés par `with-secrets` (skill `secrets`) depuis les références de `profile/secrets/bexio.env`, jamais dans un fichier ni dans la conversation.

## Comptes

Un token par compte Bexio, dans la variable `BEXIO_TOKEN_<COMPTE>` : le nom du compte en majuscules, tirets remplacés par `_` (compte `societe-a` → `BEXIO_TOKEN_SOCIETE_A`). Le script prend le compte en premier argument et refuse (code 2, avec la liste des comptes déclarés) un compte sans variable. Les comptes, leurs sociétés, les éléments du coffre et les dates d'expiration des tokens sont décrits dans `profile/knowledge/comptes.md`.

Si le compte n'est pas évident d'après la demande (lien, numéro de document, client), demander lequel utiliser.

## Appel

```bash
WS="$HOME/Cockpit/skills/secrets/scripts/with-secrets"
B="$HOME/Cockpit/catalog/bexio/scripts/bexio.sh"
"$WS" bexio -- "$B" societe-a GET /2.0/kb_offer/62 | jq '{document_nr, title, total}'
"$WS" bexio -- "$B" societe-a POST /2.0/kb_offer/search '[{"field":"title","value":"Skills","criteria":"like"}]'
"$WS" bexio --reason "Mise à jour d'une position (confirmée)" -- "$B" societe-a POST /2.0/kb_offer/62/kb_position_custom/678 @/tmp/position.json
```

Vérifier l'accès (chaque compte déclaré) : `"$WS" bexio -- "$HOME/Cockpit/catalog/bexio/test.sh"`.

Le script renvoie le JSON sur stdout et sort en erreur (`HTTP <code>` sur stderr) si le statut est ≥ 400. Toujours filtrer avec `jq` : les réponses sont volumineuses.

Lien web → API : `office.bexio.com/index.php/kb_offer/show/id/62` = `GET /2.0/kb_offer/62` (idem `kb_invoice`, `kb_order`, `contact`…).

## Endpoints utiles (API v2, doc : https://docs.bexio.com)

- Offres `kb_offer`, factures `kb_invoice`, commandes `kb_order` : `GET /2.0/<type>/<id>` (inclut `positions`), `POST /2.0/<type>/search`, `POST /2.0/<type>` (créer), `POST /2.0/<type>/<id>` (modifier), `GET /2.0/<type>/<id>/pdf` (PDF en base64 dans `.content`).
- Positions d'un document : `/2.0/<type>/<id>/kb_position_custom`, `kb_position_text`, `kb_position_article`, `kb_position_subtotal`, `kb_position_pagebreak` — `GET` / `POST` (créer) / `POST …/<pos_id>` (modifier) / `DELETE …/<pos_id>`.
- Contacts `GET /2.0/contact`, `POST /2.0/contact/search`, articles `/2.0/article`, projets `/2.0/pr_project`, profil société `/2.0/company_profile`.
- Référentiels : `/2.0/unit`, `/3.0/taxes`, `/2.0/accounts`, `/2.0/currencies`.

## Règles

- **Lecture libre, écriture sur confirmation.** Avant tout `POST` de création/modification ou `DELETE`, montrer à l'utilisateur ce qui va changer (avant → après) et attendre son accord. Ne jamais envoyer un document par e-mail (`/send`) ni changer son statut (`/issue`, `/accept`…) sans demande explicite.
- **Modifier une position** : relire la position (`GET`), renvoyer *tous* ses champs requis (`amount`, `unit_id`, `account_id`, `tax_id`, `unit_price`, `discount_in_percent`, `text`) en ne changeant que ce qui est demandé.
- **Textes** : les champs `text` / `header` / `footer` sont en HTML (`<strong>`, `<br />`, `<ul><li>`, entités `&eacute;`…). Conserver la structure HTML existante. Écrire le français correctement (accents, espaces avant `:` `?` `!`, apostrophe typographique si le document l'utilise).
- **Vérifier** après chaque écriture : relire le document via l'API, et si la mise en page compte, télécharger le PDF (`/pdf` → `base64 -d`) et le contrôler visuellement.
- Ne jamais afficher, copier ou journaliser un token.

## Ajouter ou renouveler un token

1. L'utilisateur crée le token dans Bexio : *Paramètres → Portail développeur → Personal Access Token*.
2. Il le colle dans le champ de saisie sécurisée, puis `cockpit secret <élément> --file <fichier> --replace` (skill `secrets`), où `<élément>` est celui de la référence `BEXIO_TOKEN_<COMPTE>` dans `profile/secrets/bexio.env`. Jamais dans la conversation. Un nouveau compte ajoute sa ligne `BEXIO_TOKEN_<COMPTE>=cockpit://<élément>/<champ>` à ce fichier.
3. Vérifier avec `test.sh` (ci-dessus), mettre à jour la date d'expiration dans `profile/knowledge/comptes.md`, puis `/cockpit sync`.
