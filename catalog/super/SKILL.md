---
name: super
description: Raccourci vers superpowers en mode rapide (brainstorming, spec, puis exécution avec un seul point de validation sur la spec). Utiliser quand l'utilisateur tape /super ou demande d'activer/utiliser superpowers.
argument-hint: "[tâche optionnelle]"
---

Raccourci de `/superpowers:using-superpowers`, en **mode rapide** par défaut.

Le mode rapide ne vaut que pour une session lancée par `/super`. Quand les skills superpowers sont utilisés directement (`/superpowers:brainstorming`, déclenchement automatique, etc.), leur fonctionnement d'origine s'applique, avec toutes leurs validations.

## 1. Charger superpowers

- **Claude Code** : invoque `superpowers:using-superpowers` avec l'outil `Skill`.
- **Codex ou si le skill n'est pas disponible** : localise le fichier avec
  `find ~/.codex/plugins/cache ~/.claude/plugins/cache -path '*superpowers*/skills/using-superpowers/SKILL.md' 2>/dev/null | head -1`,
  lis-le (et sous Codex `references/codex-tools.md` du même dossier), puis applique-le.

Les autres skills superpowers se chargent de la même façon (`superpowers:<nom>`, ou le `SKILL.md` du même dossier `skills/`).

## 2. La tâche

- Arguments passés (`$ARGUMENTS`) : c'est la tâche de l'utilisateur.
- Aucun argument : demande en une phrase ce qu'il veut faire, puis enchaîne.

## 3. Mode rapide

L'utilisateur a demandé ce mode : il remplace les validations intermédiaires de superpowers. Ne pas enchaîner plus vite que ce qui suit, ne pas ralentir non plus.

1. **Brainstorming** (`superpowers:brainstorming`) : explorer le contexte, poser les questions de clarification une à la fois, proposer les approches avec une recommandation. C'est la seule phase de dialogue.
2. **Spec directement** : dès que tout est clair, ne pas présenter le design section par section ni demander « ça te va ? ». Écrire la spec, faire son auto-revue, la committer, puis demander à l'utilisateur de la relire.
3. **Validation de la spec** : c'est **le seul point d'arrêt obligatoire**. Attendre un oui explicite. S'il demande des changements, corriger et redemander.
4. **Méthode d'exécution** : juste après le oui, poser **une seule** question qui regroupe :
   - la méthode agentique : sous-agents (`superpowers:subagent-driven-development`, recommandé quand les tâches sont indépendantes) ou exécution dans la session (`superpowers:executing-plans`),
   - l'isolation : travailler dans le dossier actuel ou dans un worktree dédié (`superpowers:using-git-worktrees`),
   - l'intégration finale : merge local, pull request, ou garder la branche telle quelle.
   Proposer une recommandation pour chacun, d'après le projet.
5. **Plan et exécution sans nouvel arrêt** : écrire le plan (`superpowers:writing-plans`), faire son auto-revue, le committer, puis lancer l'exécution avec la méthode choisie. Ne pas redemander de valider le plan ni de choisir la méthode d'exécution. Appliquer l'intégration choisie au point 4 à la fin (`superpowers:finishing-a-development-branch`) sans reposer la question.

## Ce qui reste bloquant

- Le mode rapide supprime des validations de processus, pas les règles de `AGENTS.md` : toute action qui écrit, envoie, supprime, redémarre ou coûte **hors du code du projet** (serveur, compte, service externe, push, merge, PR) exige toujours la confirmation explicite de l'utilisateur. Le choix fait au point 4 compte comme cette confirmation pour l'intégration finale uniquement.
- Si l'exécution révèle un écart avec la spec (complexité cachée, choix non prévu), s'arrêter et demander.
- Si l'utilisateur écrit « mode complet » ou « étape par étape », suivre superpowers à la lettre, avec toutes ses validations.
