---
name: ship-story
description: Runs a Jira story end to end across repos - analyze, plan per scope, review the plan, wait for approval, implement scope by scope in contract-first order, review, report.
disable-model-invocation: true
argument-hint: <JIRA-KEY> [--scope fe|be|qa | --scope=fe|be|qa] [extra context]
---
Input: $ARGUMENTS
The first word is the Jira key (KEY). If the rest contains a scope option in either form, `--scope fe` (two words) or `--scope=fe` (one word), take it out and set SCOPE to its value. The value must be `fe`, `be` or `qa` (lowercase it first). If the value is missing (`--scope` at the end, `--scope=`, or `--scope` followed by a word that is not fe/be/qa) or invalid, or the option appears more than once, stop and show the usage: `/fullstack:ship-story <JIRA-KEY> [--scope fe|be|qa | --scope=fe|be|qa] [extra context]`. Everything else after KEY is the developer's extra context. Pass it on word for word.

**Single-scope mode** (only when SCOPE is set). Everything below applies, restricted like this:
- Plan, branch and implement only in SCOPE. The other scopes are read-only context. Tell `story-analyst` and `impact-planner` the SCOPE, and that needs in other scopes go into the plan as "Out-of-scope needs", never as tasks.
- `be`: if the story needs a proto change, stop at step 4 and ask the developer whether to include `proto`. Only with a yes do proto tasks join the plan, and the scopes become `proto,be`.
- `fe` or `qa`: work against the current contract (proto and BE as they are on `origin/master`, or on the story branch if it already exists there). If the contract must change, stop at step 4 and ask. Don't plan or make contract or BE changes.
- Step 7 runs only if more than one scope ended up touched.

Read `workspace.yaml` at the workspace root first. It defines the scopes (repo path, commands, owner team), the `order`, `merge_order` and `branch_pattern`. If it's missing, or a command the current stage needs is still `TODO`, stop and tell the developer which value to fill in.

Working folder: `work/<KEY>/` (create it). Brief: `01-brief.md`. Plan: `02-plan.md`. Per-scope reports: `03-impl-<scope>.md`.

**Progress line.** The plugin draws a stepper under the prompt from `work/<KEY>/progress.json`. Write that whole file with the Write tool each time you start a step, stop to wait for the developer, stop on a failure, or resume. Never write it through Bash (`echo >`, `cat <<EOF`): the stepper only sees Write and Edit calls, so a Bash write leaves the line stuck. The file: `{"stage": "<stage>", "state": "<running|waiting|failed|done>"}`. Stages by step: 1 `task`, 2 `plan`, 3 `review`, 4 `approval` (always `waiting`), 5 `branch`, 6 `implement`, 7 and 8 `check`, 9 `report`; after the report, `report` with `done`. A wait inside a step (a QA handoff, a `stop` line, a question) is that step's stage with `waiting`. It only draws the line: never skip, reorder or delay a step for it.
You are the orchestrator. Delegate every stage to its subagent and don't do the stages yourself. Each subagent sees only its prompt, so give it the full paths, the scope name and everything else it needs.

1. **Analyze**: run `story-analyst` with KEY, the brief path and the extra context, word for word with its line breaks and any `[Image N: <path>]` references (the hub saves pasted images under `work/<KEY>/context/`).
2. **Plan**: run `impact-planner` with the brief path and the plan path. The plan says which scopes the story touches.
3. **Review the plan**: run `plan-reviewer`. If VERDICT is REVISE, send its findings to `impact-planner` and review again. At most 2 revision rounds.
4. **STOP and ask the developer.** Show:
   - the plan summary, the scopes touched in execution order, and the task count per scope
   - the contract change (or "no contract change")
   - the reviewer verdict and any findings still open
   - open questions from the brief and assumptions from the plan
   - the "Learning notes" section, if the plan has one
   - the branch name for step 5: `branch_pattern` filled with type (`feat` by default, `fix` for a bug ticket, `chore` or `hotfix` when the brief says so), KEY and a slug of 2-5 lowercase kebab-case words from the ticket title
   - in single-scope mode: SCOPE and any out-of-scope needs
   Then wait. If they ask for changes, send them to `impact-planner`, re-run `plan-reviewer`, and ask again. Don't continue until they explicitly approve.
5. **Branches**: from the workspace root run `scripts/start-branch.sh <KEY> <slug> <type> <touched scopes as a comma list>` (in single-scope mode: SCOPE, plus `proto` if the developer approved it). It checks that every repo is clean before touching any, fetches, then switches to the existing branch or creates it from `origin/master`. It never pushes. If it exits non-zero, show its `stop` lines and ask how to continue. Don't work around it (no stash, reset or force). This applies to `--scope fe` / `--scope=fe` too: workspace stories branch in place in the FE main clone, never through `gwt`. If a `stop` line says the branch is checked out in another worktree (for example an FE `gwt` worktree in `~/Development/backoffice-worktrees/<KEY>`), tell the developer that path and stop: don't remove the worktree and don't work in it unless they say so. Tell the developer, per repo, whether the branch was created from `origin/master` (and at which commit) or already existed.
6. **Implement in `order`**: work through the `order` groups that contain touched scopes, one group at a time. Scopes inside the same group run in parallel.
   **Delegated scopes:** if a touched scope has a `delegate` block in `workspace.yaml`, read [qa-delegate.md](qa-delegate.md) now and follow it. It replaces `scope-implementer` for that scope, here and in step 7: run its Design part before the first group, and its Implement part after the other scopes in its group. `scope-reviewer` still reviews it.
   For each other scope:
   a. Run `scope-implementer` with the plan path, the scope name and the report path `work/<KEY>/03-impl-<scope>.md`.
   b. Run `scope-reviewer` with the brief path, the plan path, the scope name and the report path. If CHANGES_REQUESTED, send the findings to `scope-implementer` and review again. At most 2 fix rounds.
   Only start the next group once every scope in the current group is APPROVED. If the proto scope can't be made consumable by BE locally (see `scopes.proto.consumption`), stop and ask.
7. **Cross-repo review**: if more than one scope was touched, run `contract-reviewer` with the brief path and the plan path. If it reports MISMATCH, send each finding to `scope-implementer` for the scope it names, re-run that scope's `scope-reviewer`, then run `contract-reviewer` again. At most 2 rounds.
8. **Integration check**: ask the developer whether to run the QA specs from this story against a local stack or a shared environment, and which one. Propose SIT first: it is the team's default environment (DEV is rarely used), and `scripts/env.sh <fe|be|qa>` sets up SIT config when no env is given; use another env only when the developer names it. Starting services or running suites needs their go-ahead. Report what ran and the results.
9. **Report**, per scope: files changed, check results, review rounds, open findings. Then the contract summary, assumptions to confirm, and a PR checklist in `merge_order`: one PR per repo, all on the same branch name, each linking the others and the Jira key. If the story added a new cross-repo link, propose a row for `docs/system-map.md`. Don't commit, push or open PRs.

If a subagent stops or fails, tell the developer what happened and ask how to continue. Don't work around it.
