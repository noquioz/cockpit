---
name: cockpit
description: Maintenance de Cockpit, le dépôt ~/Cockpit qui partage skills, instructions et accès entre les Macs de l'utilisateur pour Claude Code et Codex. Utiliser pour /cockpit (état), /cockpit onboard (première configuration guidée), /cockpit setup (installer un Mac), /cockpit sync (publier ou récupérer des changements), /cockpit renew (jeton machine du fournisseur de secrets), /cockpit ajoute <service> (brancher un nouveau service), ou quand l'utilisateur veut créer ou modifier un skill, une instruction globale ou une fiche de référence.
---

# Cockpit

Deux dépôts : le **moteur** `~/Cockpit` (commun à tous, en lecture pour les utilisateurs) et le **profil** `~/Cockpit/profile/` (privé, propre à l'utilisateur, ignoré par le git du moteur). `cockpit link` lie dans `~/.claude/skills` et `~/.codex/skills` les skills de `skills/`, ceux de `catalog/` activés dans `profile/cockpit.json` (`skills`) et ceux de `profile/skills/`. Il génère `~/Library/Application Support/cockpit/AGENTS.md` (`instructions/base.md` puis `profile/instructions.md`), lié comme `~/.claude/CLAUDE.md` et `~/.codex/AGENTS.md`. **Toujours modifier les fichiers dans `~/Cockpit`**, jamais des copies.

```bash
C="$HOME/Cockpit/bin/cockpit"
```

| Demande | Action |
|---|---|
| `/cockpit` | `"$C" doctor`, puis résumer : ce qui est rouge, ce qui est à faire. |
| `/cockpit onboard` | Suivre `onboard.md` (dans ce dossier) : détecter ce qui est installé, recommander des intégrations, les brancher. |
| `/cockpit setup` | L'utilisateur lance `"$C" setup` dans son terminal : la connexion au fournisseur de secrets se valide dans le navigateur ou le terminal. |
| `/cockpit sync` | Publie le **profil**. Montrer `git -C ~/Cockpit/profile status --short`, proposer un message (`feat(<service>): …`, `docs: …`), puis `"$C" sync "<message>"`. En cas de conflit, expliquer les fichiers en cause et résoudre avec l'utilisateur. |
| `/cockpit sync --moteur` | Publie le **moteur**, seulement sur demande explicite : `"$C" sync --moteur "<message>"`. Si le push est refusé (pas de droits), proposer de forker et d'ouvrir une pull request. Protégé par `profile/neutralite.txt` : la publication est refusée si le moteur contient un des motifs personnels de ce fichier. |
| `/cockpit renew` | L'utilisateur lance `"$C" renew` dans son terminal, comme setup : 1Password et Bitwarden y posent des questions et lisent la réponse sur l'entrée standard, et une session personnelle chez le fournisseur est requise. Ne pas le lancer depuis l'agent. |
| Nouveau skill ou instruction | Créer ou modifier dans `~/Cockpit/profile/`, `"$C" link`, puis `/cockpit sync`. |
| Sauvegarde et retour arrière | `cockpit backup [--motif <m>] [--garder]` (soit `"$C" backup …`) prend un instantané dans `~/.cockpit-backup/`. `cockpit restore --liste` les liste, `cockpit restore <nom> [--oui]` remet un état d'avant (un instantané `avant-restauration` permet d'annuler). Si Cockpit ne fonctionne plus : `bash ~/.cockpit-backup/dernier/restaurer.sh`. Après un retour arrière, les mises à jour automatiques sont suspendues jusqu'à `"$C" pull --reprendre`. |
| Instructions propres à un appareil | `~/Cockpit/profile/machines/<machine>.md`, ajouté aux instructions générées de cet appareil seulement (`<machine>.connu` est créé par `link`). Le reste du profil est commun à tous les appareils. |

Le moteur puis le profil avancent seuls dans l'heure (tâche launchd), ou tout de suite avec `"$C" pull`.

## /cockpit ajoute <service>

1. **Recherche** : lire la documentation de l'API ou du CLI du service. Choisir l'intégration dans cet ordre : CLI officiel → script d'API (`curl` + `jq`, sur le modèle de `catalog/bexio/scripts/bexio.sh`) → MCP seulement s'il est officiel et distant avec OAuth, ou si rien d'autre ne le permet. Proposer à l'utilisateur le périmètre : opérations, comptes, ce qui sera en lecture et ce qui écrira.
2. **Accès** : ouvrir directement le champ de saisie sécurisée pour chaque secret et le ranger avec `"$C" secret` (procédure du skill `secrets`).
3. **Génération** : `cp -R ~/Cockpit/templates/service ~/Cockpit/profile/skills/<service>`, puis remplacer les marqueurs `<service>` (minuscules et tirets) et `<SERVICE_MAJ>` (variables) et remplir `SKILL.md` (description précise pour le déclenchement automatique), `scripts/` et `test.sh`. Écrire les références dans `~/Cockpit/profile/secrets/<service>.env`. Réglages non secrets (URL d'instance…) dans `services.<service>` de `profile/cockpit.json`, lus avec `cockpit_setting`.
4. **Preuve** : `"$C" link`, puis `~/Cockpit/skills/secrets/scripts/with-secrets <service> -- ~/Cockpit/profile/skills/<service>/test.sh` doit réussir. Ne rien publier sinon.
5. **Publication** : `"$C" sync "feat(<service>): branchement"` (profil).
6. **Fiches** : compléter `~/Cockpit/profile/knowledge/` si un serveur, un compte ou un domaine apparaît.

Le skill reste dans le profil. Le proposer au catalogue du moteur est un choix explicite : le retirer de toute donnée personnelle, le placer dans `catalog/` et l'ajouter à `catalog/index.json`. Pour quelqu'un qui n'est pas l'auteur du moteur, cela passe par une pull request.

## Règles

- Lecture libre. Toute action qui écrit, envoie, supprime, redémarre ou coûte exige la confirmation explicite de l'utilisateur après lui avoir montré l'effet (avant → après).
- Rédiger skills et instructions de façon neutre : ils servent à Claude Code **et** à Codex (pas de nom d'outil propre à l'un des deux), et parlent de « l'utilisateur », jamais d'une personne nommée.
- Les skills tiers (gstack, superpowers, plugins) ne vont pas dans Cockpit.
