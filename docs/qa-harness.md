# QA harness (bfi-qaos) and this workspace

`automation-monorepo` ships its own Claude Code harness, **AI-QAOS**: plugin `bfi-qaos`, with commands, agents and skills under `.claude/`. It is maintained by QA. Its design notes (`.claude/AI-QAOS.md`) already target the same feature-team model as this workspace:

```
/context <feature>  →  build FE + BE  →  /plan <feature>  →  /validate <PR>  →  /regression  →  /update-knowledge
```

## How the two relate (current state)

| | This workspace (`fullstack` plugin) | AI-QAOS (`bfi-qaos`) |
|---|---|---|
| Strength | Cross-repo implementation: contract → BE → FE, per-scope review, contract check | QA depth: requirement/risk context, coverage, test-case generation, Zephyr, regression scoping |
| Knowledge source | Repo code + per-repo graphify graphs + `docs/system-map.md` | An Obsidian vault (`knowledge-management`, `BFI_VAULT_ROOT`) built from graphified product repos |
| Workspace marker | `workspace.yaml` | `tiers.tsv` + `.gitmodules` (its own "assistant workspace" with submodules) |

The two don't conflict technically. AI-QAOS finds its workspace by looking for `tiers.tsv` + `.gitmodules`, which this repo doesn't have, and the plugin skills are namespaced. They do overlap in purpose, so the plan is to **reuse, not duplicate**. See the open decisions below.

## Gotchas

- **Command-name collision:** `bravo-backoffice-service` ships spec-kit commands `/plan` and `/analyze`; AI-QAOS also has `/plan` and `/analyze`, with different meanings. In workspace sessions, use the namespaced `/fullstack:*` commands, and run AI-QAOS commands from inside `repos/automation-monorepo`.
- AI-QAOS commands need the vault: set `BFI_VAULT_ROOT` to a `knowledge-management` clone, or they hard-stop.
- AI-QAOS routes to user-scope plugins (superpowers, Atlassian/Figma MCP, ...), which must exist in your own setup.

## Delegation from `ship-story` (not yet tested end to end)

The `qa` scope has a `delegate` block in `workspace.yaml`. `/fullstack:ship-story` writes the brief, plan and changes into a handoff, then stops and gives you the command to run in a session inside `repos/automation-monorepo`: `/plan` once to design test cases, once to automate them. Set `BFI_VAULT_ROOT` first. Steps: `plugins/fullstack/skills/ship-story/qa-delegate.md`.

It is not called from the workspace session because the `bfi-qaos` plugin fails to load: `agents` in its `.claude-plugin/plugin.json` must list `.md` files, not a folder. Report this to QA. Even once fixed, load it with `--plugin-dir`: installing it from the local clone is likely to copy the whole repo, config secrets included, into `~/.claude`.

Still to prove: a real run, including that `/plan` stops after test design when asked.

## Open decisions (to agree with the QA harness maintainers)

1. Does `/validate` run before merge (`SKILL.md`) or after SIT (`AI-QAOS.md`)? It stays outside the pipeline until then.
2. Should both efforts converge on one workspace (one marker, one repo list, one graph location)?
3. Should `docs/system-map.md` be generated from the vault's Feature-to-API maps instead of being written by hand?
