---
name: supabase
description: Projets Supabase de l'utilisateur via le CLI officiel : lister les projets, organisations, branches, fonctions, sauvegardes, types et migrations. Utiliser pour toute action sur un compte ou un projet Supabase de l'utilisateur depuis le terminal, ou pour un lien supabase.com/dashboard.
---

# Supabase

CLI officiel `supabase` à version fixée (archive vérifiée par empreinte, installée au premier appel), appelé par `scripts/supabase.sh`. Le token arrive dans la variable `SUPABASE_ACCESS_TOKEN`, injectée par `with-secrets` (skill `secrets`) depuis la référence de `profile/secrets/supabase.env`. `supabase login` n'est jamais utilisé. Le compte, l'élément du coffre et les dates du token sont décrits dans `profile/knowledge/comptes.md`.

```bash
WS="$HOME/Cockpit/skills/secrets/scripts/with-secrets"
S="$HOME/Cockpit/catalog/supabase/scripts/supabase.sh"
"$WS" supabase -- "$S" projects list
"$WS" supabase -- "$S" orgs list
"$WS" supabase -- "$S" functions list --project-ref <ref>
```

Vérifier l'accès : `"$WS" supabase -- "$HOME/Cockpit/catalog/supabase/test.sh"`.

## Règles

- Lecture libre (`list`, `get`). Toute écriture ou action payante (`db push|reset`, `functions deploy|delete`, `secrets set|unset`, `projects create|delete`, `branches …`) : confirmation explicite de l'utilisateur après lui avoir montré l'effet (avant → après).
- `projects api-keys`, `secrets list` et `branches get` affichent des secrets : le script les refuse. Les consulter dans le tableau de bord.
- Ne jamais afficher, copier ou journaliser le token.

## Créer ou renouveler le token

Ouvrir la saisie sécurisée (lien : `https://supabase.com/dashboard/account/tokens`), puis `cockpit secret <élément> --file <fichier>` (skill `secrets`), où `<élément>` est celui de la référence `SUPABASE_ACCESS_TOKEN` dans `profile/secrets/supabase.env`.
