# The fullstack plugin

The Claude Code plugin in `plugins/fullstack/` turns a Jira story into reviewed changes across the backoffice repos. It reads every team fact (repos, paths, commands, rules, order) from [`workspace.yaml`](../workspace.yaml); the plugin itself stays generic.

- [Install and update](#install-and-update)
- [Skills](#skills)
- [Agents](#agents)
- [Ship-story pipeline](#ship-story-pipeline)
- [Working on the plugin](#working-on-the-plugin)

## Install and update

- **Install:** start `claude` in the workspace root, trust the folder and accept the plugin prompt (`.claude/settings.json` adds the `backoffice-hub` marketplace and enables `fullstack@backoffice-hub`). Or run `/plugin install fullstack@backoffice-hub`. It needs GitHub access to `dimasbfi/backoffice-hub`.
- **Update:** installed plugins are cached copies. After a change is merged, run `/plugin`, pick the `backoffice-hub` marketplace and update.
- **MCP servers:** `story-analyst` reads Jira and Confluence through the **Atlassian** MCP server (required for `ship-story`). The **Figma** MCP server is optional; without it, Figma links are listed under Open questions in the brief.

## Skills

| Command | Arguments | Notes |
|---|---|---|
| `/fullstack:ship-story` | `<JIRA-KEY> [--scope fe\|be\|qa \| --scope=fe\|be\|qa] [extra context]` | the full pipeline below; only runs when you call it |
| `/fullstack:trace-feature` | `<feature, screen, endpoint or message name>` | read-only; uses each repo's graphify graph and `docs/system-map.md`; answers with Chain, Notes and Confidence; asks before adding a system-map row |
| `/fullstack:sync-master` | `[scopes]` | runs `scripts/sync-master.sh`; `fe, be` or `fe be` become `fe,be`; only runs when you call it |
| `/fullstack:start-branch` | `<JIRA-KEY> <slug> [feat\|fix\|chore\|hotfix] [scopes]` | runs `scripts/start-branch.sh`; without a slug it proposes one from the ticket title and asks first; only runs when you call it |

The scripts behind them are described in [usage.md](usage.md).

## Agents

| Agent | Model | Job | Writes code |
|---|---|---|---|
| `story-analyst` | sonnet | reads the Jira story, linked Confluence pages and Figma links; writes the brief and the touched scopes | — |
| `impact-planner` | opus | one cross-repo plan, split by scope, contract first | — |
| `plan-reviewer` | sonnet | checks the plan against the brief and the real code | — |
| `scope-implementer` | sonnet | implements one scope, or fixes review findings for it | ✓ |
| `scope-reviewer` | opus | reviews one scope's uncommitted changes and runs its checks | — |
| `contract-reviewer` | opus | checks that proto, BE, FE types and mocks and QA fixtures agree | — |

## Ship-story pipeline

```bash
/fullstack:ship-story DMTM-1234
/fullstack:ship-story DMTM-1234 --scope fe
/fullstack:ship-story DMTM-1234 --scope=be keep the old endpoint working
```

1. **Analyze:** `story-analyst` writes `work/<KEY>/01-brief.md`.
2. **Plan:** `impact-planner` writes `work/<KEY>/02-plan.md` and names the touched scopes.
3. **Review the plan:** `plan-reviewer`, at most 2 revision rounds.
4. **Stop for your approval.** You see the plan summary, scopes in order with task counts, the contract change, open findings, open questions, assumptions, learning notes and the branch name. Ask for changes or approve. Nothing continues without an explicit approval.
5. **Branches:** `scripts/start-branch.sh` for the touched scopes. On a `stop` line it shows it and asks; it never works around it (no stash, reset or force) and never uses `gwt`.
6. **Implement in `order`** (`proto`, then `be`, then `fe` and `qa` in parallel): `scope-implementer` writes `work/<KEY>/03-impl-<scope>.md`, `scope-reviewer` reviews, at most 2 fix rounds. The next group starts only when every scope in the current one is approved. A scope with a `delegate` block in `workspace.yaml` (QA) is done by its own harness instead of `scope-implementer`; see [qa-harness.md](qa-harness.md).
7. **Cross-repo review:** `contract-reviewer` when more than one scope changed, at most 2 rounds.
8. **Integration check:** it asks whether to run the story's QA specs on a local stack or a shared env, proposing SIT. Starting services or suites needs your go-ahead.
9. **Report:** files, checks, review rounds, open findings, contract summary, assumptions and a PR checklist in `merge_order` (one PR per repo, same branch name, linking each other and the Jira key). It may propose a row for `docs/system-map.md`.

**Single-scope mode** (`--scope fe|be|qa`): only that repo is changed; the others are read-only context.

- `be`: if the story needs a proto change, it asks at step 4 whether to include `proto`. Only with a yes do the scopes become `proto,be`.
- `fe` or `qa`: works against the current contract (proto and BE on `origin/master`, or on the story branch if it already exists). If the contract must change, it stops at step 4 and asks; it makes no contract or BE changes.
- A missing, invalid or repeated `--scope` value stops with the usage line.

**Stops and asks** when: `workspace.yaml` is missing or a needed command is still `TODO`, a subagent fails, `start-branch.sh` stops, or BE can't consume a local proto change.

**Never:** commits, pushes, merges or opens PRs. It writes in QA only inside `scopes.qa.scope_dirs`.

## Working on the plugin

```bash
claude --plugin-dir ./plugins/fullstack     # test local changes without installing
claude plugin validate plugins/fullstack    # check the manifest, skills and agents
```

```
plugins/fullstack/
├── .claude-plugin/plugin.json    name, description, version
├── skills/<name>/SKILL.md        one folder per /fullstack:<name> command
└── agents/<name>.md              subagents used by ship-story
```

- **Bump `version`** in `plugins/fullstack/.claude-plugin/plugin.json` on every change. Teammates only get an update when it changes.
- **Keep it generic.** Team facts (repos, paths, commands, rules, branch pattern) belong in `workspace.yaml`, never in the plugin, so it can later move to its own repo and serve other teams.
- **Keep the guardrails:** the approval stop in `ship-story`, no commits or pushes, and `disable-model-invocation: true` on `ship-story`, `sync-master` and `start-branch` (they run only when a person calls them).
- Change it through a pull request to this repo, like every shared file.
