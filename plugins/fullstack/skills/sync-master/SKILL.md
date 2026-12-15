---
name: sync-master
description: Brings the workspace repos back to an up-to-date master - skips repos with uncommitted work, fetches, switches to master and fast-forwards only, then reports ahead/behind per repo.
disable-model-invocation: true
argument-hint: "[scopes: all | comma list without spaces, e.g. fe,be]"
---
Input: $ARGUMENTS (empty means all scopes)

Turn the input into ONE scope argument: a comma list without spaces (`fe, be` or `fe be` become `fe,be`). Empty input: pass no argument (all scopes). Then run from the workspace root (the folder with `workspace.yaml`):

```bash
scripts/sync-master.sh <scopes>     # e.g. scripts/sync-master.sh fe,be ; no argument = all
```

An unknown or empty scope list makes the script exit 1 before it touches any repo: show its error and ask for the right scopes.

If `scripts/sync-master.sh` is missing, stop and say so. Don't do the steps by hand.

What the script does, per scope in `workspace.yaml` (`all` = proto, be, fe, qa):
- **Skips** a repo with uncommitted changes (staged, unstaged or untracked) and says why. It never stashes, resets or commits.
- `git fetch origin`, switches to the existing local `master` (it never creates a branch), then fast-forwards it to `origin/master`. It never merges, rebases or pushes.
- Works only in the main clone at the scope's `path`. Worktrees elsewhere (for example FE `gwt` worktrees in `~/Development/backoffice-worktrees/`) are left alone.
- Prints one line per repo: `ok` with master's commit and ahead/behind counts (and the branch it came from), `skip` or `FAIL` with the reason. Exit code 1 if anything was skipped or failed.

Then:
1. Show the developer the per-repo lines as a short table: scope, result, ahead/behind, the branch it was on before.
2. For each `skip` or `FAIL`, say what the developer can do (commit or stash, sort out a diverged master by hand). Don't fix it yourself: no stash, reset, rebase or force.
