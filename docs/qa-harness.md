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

## Open decisions (to agree with the QA harness maintainers)

1. For the `qa` scope, should `/fullstack:ship-story` delegate to AI-QAOS (`/context` in the analyze stage, `/plan` for the QA scope, `/validate` before PRs) instead of the generic `scope-implementer`?
2. Should both efforts converge on one workspace (one marker, one repo list, one graph location)?
3. Should `docs/system-map.md` be generated from the vault's Feature-to-API maps instead of being written by hand?
