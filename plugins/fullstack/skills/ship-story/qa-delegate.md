# Delegated scope

For a scope with a `delegate` block in `workspace.yaml`, its own harness does the work in place of `scope-implementer`. Its commands, agents and rules load only in a Claude Code session started inside that repo, so you don't call them: you prepare the context, the developer runs the command there, and you pick up the result.

`delegate` gives: `session_dir`, `design_command`, `implement_command`, `handoff_dir` and `env_required`.

## Running one of their commands
1. Check that every `env_required` variable is set (test that it is set; don't print it).
2. Write the context files below.
3. STOP. Give the developer one block to run: `cd <session_dir> && claude`, then the command with its arguments on one line. Name any missing variable.
4. Wait until they say it's done. If they can't run it, ask whether to fall back to `scope-implementer`. Never fall back silently.

Every command you hand over includes the `scope_dirs` and: "Write only inside these folders and ask before running suites."

## Forward the context
Write both files before each command, and refresh them when the brief, plan or code has changed.

1. `work/<KEY>/qa-handoff.md`: paths to the brief and plan, the Contract section, this scope's tasks, the branch name, what the other scopes changed so far (from their `03-impl-*.md` reports), `scope_dirs`, the developer's extra context, and any Zephyr IDs.
2. `<scope path>/<handoff_dir>/<KEY>.context.yaml`: their handoff format. Read `.claude/schemas/FeatureContext.md` in the scope's repo and follow it. Fill only what you actually examined. Mark every other axis UNRESOLVED and every unknown field ASSUMED. This is the only file you may write outside `scope_dirs`; check with `git check-ignore` that it is ignored, and if it isn't, don't write it.

## Design (after the developer approves the plan and branches exist)
Hand over `design_command` with the Jira key, the absolute path to `qa-handoff.md`, and: "Design the test cases only. Do not implement automation yet." When they're back, ask where the cases were written and for the Zephyr IDs. Never invent one. If there are none yet, keep going with the other scopes and ask again before implementing.

## Implement (after the other scopes in its `order` group and earlier are APPROVED)
1. Hand over `implement_command` with the Jira key, the handoff path and the Zephyr IDs.
2. When they're back, run `git status` in the scope's repo. Show any change outside `scope_dirs` and ask; don't revert it yourself.
3. Write `work/<KEY>/03-impl-<scope>.md` (tasks done, files changed, what was blocked), then continue with `scope-reviewer` as for any scope.

For review or contract findings, hand over `implement_command` again with the findings.
