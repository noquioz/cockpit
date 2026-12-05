---
name: <service>
description: À RÉÉCRIRE, ce que fait le service pour l'utilisateur, les comptes concernés, et les mots, liens ou identifiants qui doivent déclencher ce skill.
---

# <service>

Marqueurs à remplacer : `<service>` par le nom du service en minuscules, chiffres et tirets (dossier, éléments du coffre, fichier de références, réglages), `<SERVICE_MAJ>` par le même nom en majuscules, tirets remplacés par `_` (noms de variables). Exemple : `mon-crm` et `MON_CRM`.

Accès via `scripts/`. Les secrets sont injectés par `with-secrets` (voir le skill `secrets`) depuis les références de `profile/secrets/<service>.env`.

## Comptes

Un seul compte : variable `<SERVICE_MAJ>_TOKEN`. Plusieurs comptes : `<SERVICE_MAJ>_TOKEN_<COMPTE>` (compte en majuscules, tirets remplacés par `_`), le script prend le compte en premier argument et refuse un compte sans variable. Les comptes, leurs droits et les dates d'expiration sont décrits dans `profile/knowledge/comptes.md`.

Réglages non secrets (URL d'instance…) : `cockpit_setting <service> <clé>`, valeur dans `services.<service>` de `profile/cockpit.json`.

## Références des secrets

`profile/secrets/<service>.env`, une ligne par secret, aucune valeur en clair :

```
# NOM_DE_VARIABLE=cockpit://<élément>/<champ>
<SERVICE_MAJ>_TOKEN=cockpit://<service>-compte/token
```

## Appel

```bash
WS="$HOME/Cockpit/skills/secrets/scripts/with-secrets"
"$WS" <service> -- "$HOME/Cockpit/profile/skills/<service>/scripts/<service>.sh" <args…>
```

## Opérations utiles

## Règles

- Lecture libre. Toute écriture, tout envoi, toute suppression ou action payante exige la confirmation explicite de l'utilisateur après lui avoir montré l'effet (avant → après).
- Ne jamais afficher, copier ou journaliser un secret.

## Vérifier l'accès

```bash
"$WS" <service> -- "$HOME/Cockpit/profile/skills/<service>/test.sh"
```
