# System map

How the backoffice pieces connect across repos. The graphify graphs are per repo, so this file is the only place where cross-repo links are written down.
Keep entries short. Add a row whenever a story creates a new link. `/fullstack:trace-feature` reads and updates this file.

## Services

| Service | Repo | Exposes | Talks to |
|---|---|---|---|
| bravo-backoffice-service | bravo-backoffice-service | TODO(BE): REST / gRPC / gateway? base path | TODO |

## Contracts

| Proto package / file | Used by (BE) | Exposed to FE as |
|---|---|---|
| TODO(BE) | | |

## Feature map

| Feature / module | FE (path) | BE endpoint / handler | Proto message | Automation suite (path) |
|---|---|---|---|---|
| TODO | `src/modules/...` | `GET /...` | `...` | `...` |

## Environments

| Env | FE URL | BE URL | Notes |
|---|---|---|---|
| local | http://localhost:TODO | http://localhost:TODO | |
| dev / staging | TODO | TODO | Which env automation runs against |
