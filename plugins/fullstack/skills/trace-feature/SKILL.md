---
name: trace-feature
description: Traces a feature, screen, endpoint or proto message across the FE, BE, contract and QA automation repos and shows how they connect. Use when asked where something lives, what calls what across repos, or what a change would touch.
argument-hint: <feature, screen, endpoint or message name>
---
Target: $ARGUMENTS

Read-only. Don't change source code.

1. Read `workspace.yaml` for the scopes and paths, and `docs/system-map.md` for links that are already known.
2. For each scope, search its own graph from inside the repo (`cd <path> && graphify query "<target>"`, then `graphify explain` / `graphify path` on the hits). For scopes with `graph: false` (proto), grep their `focus_dirs` instead. Fall back to grep when a graph has nothing. In the QA scope, search the `scope_dirs` first.
3. Link the hits across repos with concrete evidence: FE API service URL ↔ BE route or handler ↔ proto message and field names ↔ automation spec that calls the endpoint or opens the screen.

Output:
- **Chain**: FE `path:line` → BE `path:line` → proto `file:message` → QA `spec path`. Mark any missing link "not found".
- **Notes**: one or two lines per scope in plain terms, for someone new to that scope.
- **Confidence**: say which links are verified in code and which are inferred from naming.
- If the chain isn't in `docs/system-map.md` yet, show the row to add and ask before writing it.
