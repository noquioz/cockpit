---
name: git
description: Run explicit Git workflows with /git update, /git push, or /git pr. Use this only when the user invokes the skill directly to update the current branch from the main branch, commit and push changes, or update then open a pull request.
argument-hint: [update|push|pr]
disable-model-invocation: true
allowed-tools:
  - Bash(git:*)
  - Bash(gh:*)
---

Run the requested Git workflow from `$ARGUMENTS`.

Supported modes:

- `update`
- `push`
- `pr`

If `$ARGUMENTS` is empty or not one of those values, stop and reply with the valid usage:

- `/git update`
- `/git push`
- `/git pr`

## Guardrails

1. Verify this is a git repository.
2. Verify `HEAD` is attached to a local branch, not detached.
3. Never use destructive git commands.
4. Never use `git push --force`.
5. Never amend automatically.
6. Never create an empty commit.
7. Do not stage or commit obvious secret files such as `.env`, `*.pem`, `credentials.json`, `secret*.json`, or private keys.
8. If a rebase conflict happens, stop immediately and explain the blocker clearly.

## Shared Setup

1. Detect the current branch.
2. Detect the default branch in this order:
   - `git symbolic-ref --quiet --short refs/remotes/origin/HEAD`, then strip the `origin/` prefix
   - fallback to `main` if `origin/main` exists
   - fallback to `master` if `origin/master` exists
3. If no default branch can be detected, stop and explain the blocker.

## update

1. Run `git fetch origin`.
2. Rebase the current branch on top of `origin/<default-branch>`.
3. If the rebase succeeds, summarize the update briefly.
4. If the rebase conflicts, stop immediately and report the conflicting files and the fact that manual resolution is required.

## push

1. Review the current state with:
   - `git status --short`
   - `git diff --staged`
   - `git diff`
   - `git log --oneline -10`
2. If there are no changes to commit, report that there is nothing to commit or push.
3. Stage the relevant tracked and untracked files, excluding obvious secrets.
4. Create a single commit with a concise message that matches the repository's recent style and explains the intent.
5. Push the current branch.
6. If the branch has no upstream, push with `-u origin <current-branch>`.
7. Return the commit hash and branch name.

## pr

1. Execute the full `update` workflow first.
2. If the current branch is the detected default branch, create a new feature branch before committing.
3. Use a short hyphenated branch name derived from the changes. If the intent is unclear, use `git-checkpoint-YYYYMMDD-HHMMSS`.
4. Review the working tree like in `push`.
5. If there are local changes, stage them, create one commit, and push the branch.
6. If there are no local changes but the branch already differs from the default branch, skip the commit step and continue.
7. Verify `gh` is available and authenticated. If not, stop and explain the blocker.
8. Create the pull request against the detected default branch with a concise title and a short body summarizing the change.
9. Return the PR URL.

Execute the workflow directly. Keep the response concise and focused on results and blockers.
