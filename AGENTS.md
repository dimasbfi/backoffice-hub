# Backoffice Workspace — Agent Instructions

This repo is a **workspace**, not an application. It ties together every repository needed to ship a backoffice story end to end. Source code lives in `repos/`, and each repo there is its own git repository with its own conventions.

## Layout

| Path | What it is |
|---|---|
| `workspace.yaml` | Source of truth for scopes, repo paths, commands, build order, merge order. Read it before cross-repo work. |
| `repos/<name>/` | Cloned repositories (gitignored here). |
| `docs/system-map.md` | How FE screens, BE endpoints, proto messages and automation suites connect. |
| `work/<KEY>/` | Per-story brief, plan and reports created by `/fullstack:ship-story`. |
| `plugins/fullstack/` | The Claude Code plugin with the cross-repo workflow. |

## Scopes

| Scope | Repo | Owner team |
|---|---|---|
| proto | `repos/bfi-protobuf` | BE |
| be | `repos/bravo-backoffice-service` | BE |
| fe | `repos/bravo-backoffice-web-ui` | FE |
| qa | `repos/automation-monorepo` (only the `scope_dirs` in `workspace.yaml`) | QA |

## Rules

1. **The repo's own instructions win.** Before changing anything in `repos/<name>/`, read that repo's `CLAUDE.md` / `AGENTS.md` and follow them. This file only covers how the repos relate.
2. **Run commands from inside the repo** (`cd repos/<name> && ...`), using the commands listed in `workspace.yaml`.
3. **automation-monorepo is shared by many teams.** Write only inside this team's `scope_dirs`; read elsewhere only to reuse shared fixtures and helpers. Never touch other projects' directories, shared config or CI without explicit approval.
4. **Contract first.** If a story changes the API shape, the `bfi-protobuf` change is decided and made before BE, FE or QA work starts.
5. **One branch name everywhere.** Use `branch_pattern` from `workspace.yaml` in every repo the story touches.
6. **Never commit, push or open PRs** unless the developer asks. Each repo gets its own PR; merge in `merge_order`.
7. **Only what the story requires.** No refactors or cleanups in any repo.
8. When a scope is unfamiliar to the developer, explain changes in that scope in plain terms: what the file does, why it changes, and how to verify it.

## Code graph

Each repo with `graph: true` (the default) in `workspace.yaml` has its own graphify graph at `repos/<name>/graphify-out/`. `bfi-protobuf` has none: read its `.proto` files directly. Query a graph from inside the repo:

```bash
cd repos/<name> && graphify query "<question>"
```

Use `graphify path` / `graphify explain` for relationships. The graphs are per repo, so links **between** repos (FE call → BE handler → proto message → test suite) are documented in `docs/system-map.md`. Update it when a story adds a new link.
