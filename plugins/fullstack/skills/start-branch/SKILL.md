---
name: start-branch
description: Creates or switches to one story branch ({type}/{KEY}/{slug} from workspace.yaml branch_pattern) in every selected repo, based on a freshly fetched origin/master, after checking all repos are clean.
disable-model-invocation: true
argument-hint: "<JIRA-KEY> <slug> [feat|fix|chore|hotfix] [scopes: all | proto,be,fe,qa]"
---
Input: $ARGUMENTS

- `KEY`: Jira key, e.g. `DMTM-1234`.
- `slug`: 2-5 lowercase kebab-case words from the ticket title, e.g. `calc-simulation`. If it's missing, propose one from the ticket title and ask the developer to confirm it before running anything.
- `type`: `feat` (default), `fix`, `chore` or `hotfix`.
- `scopes`: `all` (default: proto, be, fe, qa) or a comma list without spaces such as `fe,be` (join `fe, be` to `fe,be`). An unknown or empty list exits 1 before anything is touched.

Before running, tell the developer the branch name and the repos it will touch.

Run from the workspace root (the folder with `workspace.yaml`):

```bash
scripts/start-branch.sh <KEY> <slug> [type] [scopes]
```

If `scripts/start-branch.sh` is missing, stop and say so. Don't do the steps by hand.

What the script does:
1. Checks **every** selected repo first: cloned, no uncommitted changes, branch not checked out in another worktree. One problem anywhere stops it before anything changes.
2. `git fetch origin` in each repo, then checks for ref clashes: an existing plain `<type>/<KEY>` branch blocks `<type>/<KEY>/<slug>`. A clash anywhere stops it before anything changes.
3. Per repo: switches to the local branch if it exists, else tracks `origin/<branch>` if it exists, else creates it from `origin/master` with no upstream. It never pushes and never touches `master`.

Then:
1. Show the per-repo result lines: what happened and the base commit.
2. If it stopped, show its `stop` lines and what the developer can do (commit or stash, rename the clashing branch, or work in the worktree that holds the branch). Don't work around it: no stash, reset, force or deleting branches.
