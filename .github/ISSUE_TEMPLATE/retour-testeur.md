---
name: Retour testeur
about: Signaler un problème ou un retour sur l'installation et l'usage de Cockpit
title: "[Retour] "
labels: retour-testeur
---

<!-- Jamais de valeur de secret ici : ni jeton, ni mot de passe, ni clé. Relis la sortie de doctor avant d'envoyer. -->

## Environnement

- **Mac et version de macOS** : <!-- par exemple MacBook Air M2, macOS 15.2 (sw_vers -productVersion) -->
- **Fournisseur de secrets** : <!-- Proton Pass, 1Password, Bitwarden Secrets Manager ou trousseau macOS -->
- **Agent** : <!-- Claude Code, Codex, autre (préciser) -->
- **Version du moteur** : <!-- git -C ~/Cockpit rev-parse --short HEAD -->

## Étape

<!-- Installation (install.sh ou agent), setup, /cockpit onboard, deuxième Mac, sync, pull, backup ou restore, uninstall, autre -->

## Commande

```text
<!-- La commande exacte lancée, ou la demande faite à l'agent -->
```

## Ce qui s'est passé

<!-- Message affiché, code de sortie (echo $? juste après la commande) -->

## Ce qui était attendu

## Sortie de `cockpit doctor`

```text
<!-- ~/Cockpit/bin/cockpit doctor, sans aucune valeur de secret -->
```

- [ ] J'ai relu ce retour : il ne contient aucune valeur de secret.
