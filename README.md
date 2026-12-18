<p align="center"><img src="docs/assets/backoffice-hub-logo.webp" alt="Backoffice Hub" width="360"></p>

<h1 align="center">backoffice-hub</h1>

<p align="center">
  <b>Ship a backoffice story across the contract, BE, FE and QA, from one workspace.</b><br>
  <a href="#quick-start">Quick start</a> ·
  <a href="#daily-flow">Daily flow</a> ·
  <a href="#hub-cli">Hub CLI</a> ·
  <a href="#claude-code-plugin">Plugin</a> ·
  <a href="#troubleshooting">Troubleshooting</a>
</p>

---

backoffice-hub is a **workspace, not an app**. It clones the four repos a backoffice story touches side by side, and adds a terminal menu, a few safe scripts and a Claude Code plugin that work across all of them.

| Scope | Repo | Folder | Owner |
|---|---|---|---|
| `proto` | `bfi-finance/bfi-protobuf` | `repos/bfi-protobuf` | BE |
| `be` | `bfi-finance/bravo-backoffice-service` | `repos/bravo-backoffice-service` | BE |
| `fe` | `bfi-finance/bravo-backoffice-web-ui` | `repos/bravo-backoffice-web-ui` | FE |
| `qa` | `bfi-finance/automation-monorepo` (backoffice folders only) | `repos/automation-monorepo` | QA |

## Features

- **Every repo in step.** Fresh `master` everywhere, and one branch name everywhere: `feat/DMTM-1234/calc-simulation`.
- **Env config without copy-paste.** FE, BE and QA env files for SIT (or any env), from encrypted config, with backups. Values are never printed.
- **Story to code.** `/fullstack:ship-story DMTM-1234` reads Jira, plans per repo, **waits for your approval**, then implements and reviews repo by repo, contract first.
- **QA by QA's own harness.** The QA part is handed to AI-QAOS in the QA repo, with the story context forwarded.
- **Cross-repo tracing.** Code graphs per repo show how a screen reaches its endpoint, proto message and test.
- **Safe by default.** Nothing here commits, pushes, merges or opens a pull request.

> **Status: proof of concept.** The scripts and the hub are tested; `ship-story` has not yet run a story end to end, and QA delegation, the progress stepper and BE's "SIT on your Mac" mode are unproven on other machines. Env config for fe and be needs the config repo, which [doesn't exist yet](#configuration).

## Contents

- [Quick start](#quick-start) · [Daily flow](#daily-flow) · [Running BE locally](#running-be-locally)
- [Hub CLI](#hub-cli)
- [Scripts](#scripts): [scopes](#scopes) · [sync-master](#sync-mastersh) · [start-branch](#start-branchsh) · [env](#envsh) · [graph](#graphsh) · [mani](#mani-tasks)
- [Claude Code plugin](#claude-code-plugin): [commands](#commands) · [agents](#agents) · [pipeline](#ship-story-pipeline) · [QA harness](#qa-harness-ai-qaos)
- [Configuration](#configuration) · [Safety](#safety) · [Troubleshooting](#troubleshooting)
- [Roadmap](#roadmap) · [Contributing](#contributing)

## Quick start

**Access you need:**
- GitHub: this repo, the four `bfi-finance` repos in `mani.yaml`, QA's vault `bfi-finance/knowledge-management`, and QA's `bfi-finance/automation-config` (for QA's env config).
- A GitHub token (classic) with `read:packages`, SSO-authorized for `bfi-finance`: `GH_PACKAGE_READ_TOKEN` for FE, `NODE_AUTH_TOKEN` for QA's `npm ci` (the same token works).
- QA's shared age key `automation.txt`, from the QA team (their README, "Install the base age key").
- In Claude Code: the Atlassian MCP server (Jira, Confluence).

**Requirements:** macOS (Linux untested), git with GitHub SSH access, Node.js 18+, [Claude Code](https://docs.claude.com/en/docs/claude-code/setup) with the Atlassian MCP server (Figma MCP optional), and:

```bash
brew install mani sops age
uv tool install graphifyy
```

**Your personal age key** (decrypts BE secrets from the hub's config repo). It is *not* QA's `automation.txt`: that one is QA's shared key, handed out by QA for their own config.

```bash
# Create it in sops' default place on macOS (skipped when you already have one)
K="$HOME/Library/Application Support/sops/age/keys.txt"
mkdir -p "$(dirname "$K")" && { test -f "$K" || age-keygen -o "$K"; } && chmod 600 "$K"

# Print your PUBLIC key (age1...) and send only that to the config repo owner
age-keygen -y "$K"
```

sops reads that file automatically, together with any `SOPS_AGE_KEY_FILE` you set up for QA (`automation.txt`), so both keep working and no variable changes. On Linux the default folder is `~/.config/sops/age/`.

**Set up once:**

```bash
git clone git@github.com:dimasbfi/backoffice-hub.git && cd backoffice-hub
mani sync                  # clone every repo into repos/, incl. the config repo and QA's knowledge vault
claude plugin marketplace update backoffice-hub   # latest plugin from main
claude plugin install fullstack@backoffice-hub    # the /fullstack:* commands
claude                     # trust the folder
scripts/graph.sh           # build the code graphs
npm run hub -- env check   # see what's missing, then set up fe, be and qa
```

- The first time `graph.sh` runs, a repo without a graph asks you to run `/graphify .` in Claude Code inside that repo, once.
- Already have a repo cloned elsewhere? `mani sync` skips existing folders, so move it to `repos/<name>`. Prefer moving to symlinking: Claude Code permissions and graphify follow real paths.
- Optional: `code backoffice.code-workspace` opens every repo in one VS Code window.

## Daily flow

```bash
npm run hub -- sync        # 1. fresh master in every repo (and QA's vault), then their code graphs; dirty repos are skipped
npm run hub -- env fe      # 2. env config, SIT by default (also be, qa; e.g. `env fe uat`)
```

```text
/fullstack:ship-story DMTM-1234                              # 3. ship the story in Claude Code
/fullstack:ship-story DMTM-1234 --scope fe                   #    or one repo only: fe, be or qa
/fullstack:ship-story DMTM-1234 --scope=fe use the new filter   #    extra context goes last
```

```mermaid
flowchart LR
  A[Jira story] --> B[Plan per repo] --> C[Plan review] --> D{{Your approval}}
  D -->|approve| E[Story branch] --> F[Implement + review<br/>proto → be → fe, qa] --> G[Cross-repo check] --> H[Report + PR checklist]
  D -->|changes| B
```

4. **You** commit, push and open one PR per repo, in order: proto, be, fe, qa.

Working files (brief, plan, per-repo reports) go to `work/<KEY>/`, which is never committed. To branch without `ship-story`: `npm run hub -- branch DMTM-1234 calc-simulation`.

## Running BE locally

Only needed to try your BE changes against a running service; `ship-story` itself needs just `make vendor`, lint and tests. BE's own [`DEVELOPMENT.md`](repos/bravo-backoffice-service/DEVELOPMENT.md) is the reference. Two ways:

| | Docker, local database | On your Mac, against SIT |
|---|---|---|
| Start | `colima start`, then `make server/start` in `repos/bravo-backoffice-service` | Redis, RabbitMQ, NATS in Docker: `docker-compose -f docker-compose.yml up -d redis rabbitmq nats nats-init`; then run `cmd/grpc` from your editor's debugger with `.env` |
| Data | empty local Postgres, seeded by migrations | the shared SIT database |
| Auth | `localauth` test personas (`make server/token`) | real SIT tokens |
| `.env` | `.env.example` plus the service secrets the endpoints call | a BE teammate's SIT values (until the config repo exists) |
| KMS | off | needs the Cloud KMS decrypt role on your Google account (`gcloud auth application-default login`); without it, BE developers use the development key with KMS off, and SIT's encrypted fields don't decrypt |

On SIT: never run migrations (`make migrate_up` reads `.env`), and with KMS off don't create or update records that have encrypted fields.

## Hub CLI

`npm run hub` opens a menu. It needs Node.js 18+ and no packages. Each item passes its exit code back and returns to the menu. The hub only calls the [scripts](#scripts) and `claude`; it adds no logic of its own except `status`.

| Item | Asks | Runs |
|---|---|---|
| **Workspace status** | nothing | branch, local changes, ahead/behind per repo; whether the config checkout exists |
| **Sync master** | all repos or some | `scripts/sync-master.sh [scopes]` (with `qa` or all, also QA's knowledge vault), then `scripts/graph.sh` for the scopes it synced |
| **Env config** | check / set up / dry run → scope → env | `scripts/env.sh ...` |
| **Code graphs** | nothing | `scripts/graph.sh <scope>` per repo |
| **Start branch** | key, slug, type, repos | `scripts/start-branch.sh <KEY> <slug> <type> <scopes>` |
| **Ship story** | key, repos, extra context | `claude "/fullstack:ship-story ..."` |
| **Trace feature** | feature or endpoint | `claude "/fullstack:trace-feature ..."` |
| **Docs** | nothing | where to read more |

Skip the menu with `npm run hub -- <command>`:

| Command | Example |
|---|---|
| `status` | `npm run hub -- status` |
| `sync [scopes]` | `npm run hub -- sync fe,be` |
| `graph` | `npm run hub -- graph` |
| `env <fe\|be\|qa> [env] [--dry-run]` | `npm run hub -- env fe uat` |
| `env check [fe\|be\|qa\|all] [env]` | `npm run hub -- env check be` |
| `branch <KEY> <slug> [type] [scopes]` | `npm run hub -- branch DMTM-1234 calc-simulation fix fe,be` |
| `ship <KEY> [--scope X] [context]` | `npm run hub -- ship DMTM-1234 --scope=fe keep the old filter` |
| `trace <feature>` | `npm run hub -- trace "loan approval"` |
| `docs`, `help` | `npm run hub -- help` |

**Sync master**, **Code graphs** and **Env check** run every repo side by side, with a live line per repo: a spinner while it runs, then `✔` done, `↓` skipped or `✖` failed, and the issues under it. Exit codes stay the scripts' own.

Shortcuts: `npm run hub:status`, `hub:sync`, `hub:env`, `hub:branch`. `env` words can come in any order (`env uat fe --dry-run`).

<details>
<summary>Keys, exit codes and details</summary>

| Key | Does |
|---|---|
| `↑` `↓` (or `k` `j`, `Tab`) | move |
| `1` to `9` | pick that item |
| `Enter` | choose |
| `q` or `Esc` | back (main menu: exit) |
| `Ctrl+C` | quit (130); while a script runs, it goes to the script |
| empty answer | back (optional questions skip) |

| Exit code | Meaning |
|---|---|
| `0` | done |
| `1` | wrong usage, a repo skipped or stopped, or `env check` found something missing |
| `2` | `env.sh`: config checkout missing (nothing changed) |
| `127` | `ship`/`trace`: `claude` not on PATH (it prints the command to run yourself) |
| `130` | `Ctrl+C` |
| other | passed through from the script or `claude` |

- **`status`** is read-only and doesn't fetch: `up to date`, `ahead N, behind M`, `no upstream` or `not cloned`, then `env config: present|missing (<path>)`.
- **Piped input** (CI, scripts): numbered lists, one answer per line; end of input exits 0.
- **Colours** are off when output isn't a terminal or `NO_COLOR` is set.
- **`workspace.yaml`** is read with a small built-in reader (`scopes.<name>.repo` and `.path` only), so keep the layout: scope names indented two spaces, keys four.

</details>

## Scripts

Every script runs from anywhere (it finds the workspace root) and prints help with `--help`.

### Scopes

`sync-master.sh` and `start-branch.sh` take an optional scope list: `all` (default), or a comma list **without spaces** such as `fe,be`. An unknown or empty list exits 1 before any repo is touched. Each scope's folder comes from `workspace.yaml`.

### sync-master.sh

```bash
scripts/sync-master.sh [scopes] [--no-companions]
```

Brings each repo to a fresh local `master`: fetch, switch to `master`, fast-forward to `origin/master`, print `ok <scope>: master @ <sha>, ahead A, behind B (was on <branch>)`.

- Not cloned, uncommitted changes (staged, unstaged or untracked) or no local `master`: **skip**.
- Fetch fails, no `origin/master`, or a local `master` with its own commits: **FAIL**, sort it out by hand.
- Never merges, rebases, resets, stashes or pushes. FE `gwt` worktrees outside `repos/` are left alone.
- **Companions** (`companions:` in `workspace.yaml`) sync together with their scope and with `all`: today QA's knowledge vault, `repos/knowledge-management`, goes with `qa`. They only get their branch synced; no story branch, graph, env config or agent edits. `--no-companions` leaves them out; `scripts/sync-master.sh knowledge-management` syncs just the vault.
- **Exit:** 0 when every repo is `ok`, 1 otherwise.

### start-branch.sh

```bash
scripts/start-branch.sh <KEY> <slug> [type] [scopes]
```

| Argument | Rule | Default |
|---|---|---|
| `KEY` | Jira key like `DMTM-1234` (combined keys like `DMTM-5833-5836` are fine) | required |
| `slug` | lowercase kebab-case, 2-5 words by convention (other counts only warn) | required |
| `type` | `feat`, `fix`, `chore` or `hotfix` | `feat` |
| `scopes` | see [Scopes](#scopes) | `all` |

With three arguments, the third may be a scope list: `... calc-simulation fe,be` keeps `feat`. The name follows `branch_pattern` (`{type}/{KEY}/{slug}`); `master`, `main` and `uat` are refused. It works in three passes, so a problem never leaves repos half switched:

1. **Preflight, all repos:** cloned, clean, branch not open in another worktree. Any `stop` changes nothing.
2. **Fetch and clash check, all repos:** `git fetch --prune`. A plain `<type>/<KEY>` branch blocks `<type>/<KEY>/<slug>`.
3. **Switch, per repo:** existing local branch, existing `origin/<branch>` (tracking), or new from `origin/master @ <sha>`.

It ends with `done. Nothing was pushed.` Story branches live **in place** in `repos/`, never in `gwt` worktrees; if the branch is checked out in one (`~/Development/backoffice-worktrees/<KEY>`), it stops and names the path. **Exit:** 0 on success, 1 otherwise.

### env.sh

```bash
scripts/env.sh fe|be|qa [env] [--dry-run]
scripts/env.sh check [fe|be|qa|all] [env]
```

| Scope | Writes | From |
|---|---|---|
| `fe` | `.env.yarn` (from `.env.yarn.sample` if absent) | `fe/<env>/env.yarn` in the config repo |
| `be` | `.env` (from `.env.example` if absent), `secret/auth_pubkey.pem`, `google_application_credentials.json` | `be/<env>/` in the config repo, decrypted with `sops` |
| `qa` | QA's `env.<env>.json`, `db.<env>.json` | QA's own tool: `npm run qa:config -- materialize --env <ENV>` |

- **fe and be need the config repo**, which doesn't exist yet: until it does, they stop with "config checkout missing" (exit 2) and change nothing. Set up `.env.yarn` / `.env` by hand from the repo's sample and a teammate's values meanwhile. qa works today.
- **SIT is the default**, case doesn't matter. fe and be accept any env folder in the config repo (`uat`, `dev`, ...); qa only `local`, `sit` or `uat`.
- **Nothing is lost.** Existing lines are never deleted; your personal values are kept.
- **`check`** prints `ok`, `miss`, `warn`, `note` lines with names only. A lone env name means all scopes: `env.sh check uat`. Exit 1 when anything is `miss`.

<details>
<summary>How fe, be and qa are merged</summary>

**fe** merges the config file into `.env.yarn`:

| Key in the config | Result |
|---|---|
| personal key with a value in your file (`GH_PACKAGE_READ_TOKEN`, `FIGMA_API_KEY`, `VITE_PORT`, `VITE_MOCK_API`, plus `ENV_KEEP_KEYS`) | `kept` |
| empty in the config, set in your file | `kept` |
| anything else already in your file | `updated` |
| not in your file yet | `added` at the end |

An empty or placeholder `GH_PACKAGE_READ_TOKEN` prints a `todo`: put your own GitHub token there (needed for `yarn install`).

**be:** creates `.env` from `.env.example` and adds new names; decrypts `be/<env>/secrets.enc.env` with `sops -d` and merges it like fe (no personal keys, `ENV_KEEP_KEYS` still applies); copies `auth_pubkey.pem` and `google_application_credentials.json` (or the decrypted `.enc.json`; having both is an error). An unknown file in `be/<env>/` is not copied: add it to `BE_FILES` in `scripts/env.sh`. Decrypting needs your age private key and your public key in the config repo's `.sops.yaml`.

**qa:** copies nothing. It runs QA's own tool, which needs `AUTOMATION_CONFIG_REPO` and `SOPS_AGE_KEY_FILE` and a `qa:config` script in QA's `package.json`. `check` looks at file names only and prints QA's validate command. See QA's `docs/config-and-secret-management.md`.

</details>

<details>
<summary>Writing, backups and exit codes</summary>

- Before the **first** write it checks every destination with `git check-ignore` and decrypts everything. A tracked file or a decrypt error stops the run with nothing changed.
- Files are created with `umask 077` and `chmod 600`.
- The old file is backed up to `ENV_BACKUP_DIR` (default `~/.local/state/backoffice-workspace/env-backups/`) as `<time>__<file>`, never reusing a name. It must be absolute and outside every git repo.
- `--dry-run` (`-n`) prints `would` lines and writes nothing. Unchanged files print `same`.

| Exit | Meaning |
|---|---|
| 0 | done, or `check` found nothing missing |
| 1 | wrong usage, a refusal, a decrypt error, or `check` found something missing |
| 2 | config checkout missing; nothing changed |

</details>

### graph.sh

```bash
scripts/graph.sh [scopes]
```

Refreshes each repo's graphify graph in `repos/<name>/graphify-out/` (AST only, no API cost). Skips scopes with `graph: false` (proto: agents read `.proto` files directly) and repos not cloned. It adds `graphify-out/` to the repo's `.git/info/exclude` so graphs can't be committed, and never builds a graph at the workspace root.

### mani tasks

Defined in `mani.yaml`. Select repos with `--all`, `--tags be,fe` or `--projects <name>`.

| Task | Does |
|---|---|
| `mani sync` | clones every repo not cloned yet |
| `mani run status --all` | first `git status -sb` line and changed-file count per repo |
| `mani run pull --all` | `git pull --ff-only` on the current branch |
| `mani run branch --tags be,fe BRANCH=<name>` | branch in place from the current commit (for stories, use `start-branch.sh`) |
| `mani run graph` | `graphify update .` per repo (prefer `scripts/graph.sh`; never `--all`, which includes the config repo) |

## Claude Code plugin

The `fullstack` plugin in `plugins/fullstack/` turns a Jira story into reviewed changes across the repos. It reads every team fact from [`workspace.yaml`](workspace.yaml) and stays generic itself.

- **Install:** from the workspace root, then restart Claude Code. It needs GitHub access to this repo.

  ```bash
  claude plugin marketplace update backoffice-hub
  claude plugin install fullstack@backoffice-hub
  ```

  Trusting the folder may also offer the install, but don't rely on it: a skipped prompt leaves the plugin uninstalled.
- **Update:** installed plugins are cached copies and don't follow `main`. After a change is merged, run `claude plugin marketplace update backoffice-hub && claude plugin update fullstack@backoffice-hub`, then restart Claude Code. Or in Claude Code: `/plugin`, pick the `backoffice-hub` marketplace, update.
- **Check:** `claude plugin list` should show `fullstack@backoffice-hub`.
- **Progress line:** while `ship-story` runs, a stepper under the prompt shows where it is: `DMTM-1234  ●──●──◉──○──○──○──○──○  Review · 3/8`. Green steps are done, the blue one blinks while it runs, amber `◉` waits for you, red `✖` stopped. It reads `work/<KEY>/progress.json` and disappears a minute after the run ends.
- **MCP servers:** Atlassian (Jira, Confluence) is required for `ship-story`. Figma is optional; without it, Figma links become open questions in the brief.

### Commands

| Command | Does |
|---|---|
| `/fullstack:ship-story <KEY> [--scope fe\|be\|qa] [context]` | the full [pipeline](#ship-story-pipeline) |
| `/fullstack:trace-feature <name>` | read-only chain FE → BE → proto → QA spec, with `file:line` evidence; asks before adding a row to `docs/system-map.md` |
| `/fullstack:sync-master [scopes]` | runs `sync-master.sh` and explains each skip; `fe, be` becomes `fe,be` |
| `/fullstack:start-branch <KEY> <slug> [type] [scopes]` | runs `start-branch.sh`; proposes a slug from the ticket title if you leave it out |

`ship-story`, `sync-master` and `start-branch` only run when you call them.

### Agents

| Agent | Model | Job | Writes code |
|---|---|---|---|
| `story-analyst` | sonnet | reads the Jira story, Confluence and Figma links; writes the brief and touched scopes | — |
| `impact-planner` | opus | one cross-repo plan, split by scope, contract first | — |
| `plan-reviewer` | sonnet | checks the plan against the brief and the real code | — |
| `scope-implementer` | sonnet | implements one scope, or fixes review findings | ✓ |
| `scope-reviewer` | opus | reviews one scope's uncommitted changes and runs its checks | — |
| `contract-reviewer` | opus | checks that proto, BE, FE types and mocks and QA fixtures agree | — |

### Ship-story pipeline

1. **Analyze:** `story-analyst` writes `work/<KEY>/01-brief.md`.
2. **Plan:** `impact-planner` writes `work/<KEY>/02-plan.md` and names the touched scopes.
3. **Review the plan:** `plan-reviewer`, at most 2 revision rounds.
4. **Stop for your approval.** You see the plan summary, scopes in order with task counts, the contract change, open findings and questions, assumptions and the branch name. Nothing continues without an explicit approval.
5. **Branches:** `start-branch.sh` for the touched scopes. On a `stop` line it shows it and asks.
6. **Implement in order** (proto, then be, then fe and qa): `scope-implementer` writes `work/<KEY>/03-impl-<scope>.md`, `scope-reviewer` reviews, at most 2 fix rounds. QA goes to [its own harness](#qa-harness-ai-qaos).
7. **Cross-repo review:** `contract-reviewer` when more than one scope changed, at most 2 rounds.
8. **Integration check:** asks whether to run the story's QA specs on a local stack or a shared env, proposing SIT. Starting services or suites needs your go-ahead.
9. **Report:** files, checks, review rounds, open findings, contract summary and a PR checklist in merge order. It may propose a row for `docs/system-map.md`.

**Single-scope mode** (`--scope fe|be|qa`): only that repo changes; the others are read-only context. For `be`, a needed proto change is asked about at step 4. For `fe` or `qa`, it works against the current contract and stops if the contract must change.

**It stops and asks** when `workspace.yaml` is missing or a needed command is `TODO`, a subagent fails, `start-branch.sh` stops, or BE can't consume a local proto change. **It never** commits, pushes, merges or opens PRs.

### QA harness (AI-QAOS)

`automation-monorepo` ships QA's own Claude Code harness, **AI-QAOS** (plugin `bfi-qaos`: `/context`, `/plan`, `/validate`, ...). It is deep where this plugin is broad: requirement and risk context, coverage, test-case generation, Zephyr and regression scoping, over QA's `knowledge-management` vault.

**Status: wired, not yet tried on a real story.** When a story touches `qa`:

1. After you approve the plan, `ship-story` writes the story context to `work/<KEY>/qa-handoff.md` and to QA's ignored `.claude/handoff/<KEY>.context.yaml`.
2. It **stops** and gives you a command. Run it in a session inside the QA repo (`cd repos/automation-monorepo && claude`, then `/plan ...`) to design the test cases.
3. Back in the first session, say you're done and give it the Zephyr IDs. It carries on with the other repos.
4. After those are approved, it hands you `/plan` again for the automation, then reviews the result, including any change outside `scope_dirs`.

If you can't run their commands, it asks before falling back to `scope-implementer`.

<details>
<summary>Requirements, gotchas and open decisions</summary>

- **Vault:** `mani sync` clones QA's `knowledge-management` vault to `repos/knowledge-management`. Add `export BFI_VAULT_ROOT="<workspace>/repos/knowledge-management"` to `~/.zshrc`, or their commands hard-stop. `git pull` it before QA work; the workspace only reads it.
- **Why a second session:** `bfi-qaos` fails to load as a plugin (`agents` in its `plugin.json` must list `.md` files, not a folder). Reported to QA. **Don't install it from your local clone:** that is likely to copy the whole QA repo, config secrets included, into `~/.claude`.
- **Command-name clash:** BE ships spec-kit `/plan` and `/analyze`, which mean something else. Run AI-QAOS commands only inside the QA repo.
- **User-scope plugins:** AI-QAOS routes to plugins such as superpowers and the Atlassian and Figma MCP servers, which must be in your own setup.

Open decisions with the QA maintainers:

1. Does `/validate` run before merge or after SIT? It stays outside the pipeline until then.
2. Should both efforts converge on one workspace (one marker, one repo list, one graph location)?
3. Should `docs/system-map.md` be generated from the vault's Feature-to-API maps?

</details>

## Configuration

[`workspace.yaml`](workspace.yaml) is the team's single source of truth. The plugin and scripts hold no team facts; they read this file.

| Field | Sets |
|---|---|
| `branch_pattern` | branch name, `"{type}/{KEY}/{slug}"` |
| `scopes.<name>.repo`, `.path` | repo and folder for `proto`, `be`, `fe`, `qa` |
| `scopes.<name>.commands` | lint, test, run and env commands the agents use (`{paths}` is filled per change) |
| `scopes.<name>.rules` | repo rules the agents must follow |
| `scopes.<name>.graph` | `false` skips the code graph (proto) |
| `scopes.qa.scope_dirs` | the only folders agents may write in the shared QA repo |
| `companions.<name>.path`, `.with` | repos synced together with a scope but never branched, graphed or edited (QA's vault, with `qa`) |
| `scopes.qa.delegate` | hands QA to its own harness: session folder, commands, variables, handoff folder |
| `order`, `merge_order` | build order (contract first) and PR merge order |

[`mani.yaml`](mani.yaml) holds clone URLs, folders and the [mani tasks](#mani-tasks).

**Config repo (planned, not created yet).** Env config and encrypted secrets are meant to live in the private repo `dimasbfi/backoffice-workspace-config`, cloned to `repos/backoffice-config`: `fe/<env>/env.yarn`, `be/<env>/secrets.enc.env`, the BE credential files and `.sops.yaml`. Encrypting BE's secrets with sops is this hub's proposal, copied from QA's setup, not a BE team rule yet: agree it with the BE owners before their secrets go in.

| Variable | Default | Used by |
|---|---|---|
| `SOPS_AGE_KEY_FILE` | none | QA's shared key (`automation.txt`) for QA's config tool; sops also reads your personal key from its default file (`~/Library/Application Support/sops/age/keys.txt`) for BE |
| `BFI_VAULT_ROOT` | none | QA harness: the vault clone, `<workspace>/repos/knowledge-management` |
| `AUTOMATION_CONFIG_REPO` | none | QA's config tool |
| `BACKOFFICE_CONFIG_DIR` | `<workspace>/repos/backoffice-config` | `env.sh`, hub status |
| `BACKOFFICE_CONFIG_REPO` | `dimasbfi/backoffice-workspace-config` | `env.sh` "clone it" message |
| `ENV_BACKUP_DIR` | `~/.local/state/backoffice-workspace/env-backups` | `env.sh` backups (absolute, outside every repo) |
| `ENV_KEEP_KEYS` | empty | `env.sh`: extra keys never overwritten when set |
| `NO_COLOR` | unset | hub: plain output |

## Safety

What never happens, in the hub, the scripts or the plugin:

- No commits, pushes, merges or pull requests.
- No stash, reset, rebase, force or branch deletion. Repos with uncommitted changes are skipped or stop the run.
- No changes to `master` other than a fast-forward to `origin/master`.
- No code before you approve the plan.
- No secret values printed, no writes to files git tracks, and no half-done env setup.
- No writes in the shared QA repo outside `scope_dirs`, except one ignored handoff file.

## Troubleshooting

Messages appear as the scripts print them; `<...>` is the part that varies.

<details>
<summary>Setup and tools</summary>

| You see | Do this |
|---|---|
| `npm` or `node` not found, or a syntax error from `scripts/hub.mjs` | install Node.js 18 or newer |
| ``Claude Code (`claude`) was not found on PATH ...`` | install Claude Code, or run the printed command |
| `/fullstack:...` commands don't show up | `claude plugin marketplace update backoffice-hub && claude plugin install fullstack@backoffice-hub`, then restart Claude Code |
| `claude plugin marketplace update` or `install` says `backoffice-hub` is unknown | `claude plugin marketplace add dimasbfi/backoffice-hub`, then install again |
| the plugin behaves like an older version | `claude plugin marketplace update backoffice-hub && claude plugin update fullstack@backoffice-hub`, then restart Claude Code |
| `graphify not found: uv tool install graphifyy` | install it as shown |
| `new   <path>: no graph yet ...` | run `/graphify .` in Claude Code in that repo, once |
| `skip  <scope> (<path>): not cloned (run: mani sync)` | run `mani sync` |
| `error: workspace.yaml not found at <path>` | run from inside the workspace clone |
| `error: unknown scope(s): <x> ...` / `empty scope list` | use a comma list without spaces, e.g. `fe,be` |
| `error: scope '<x>' has no path in workspace.yaml` | add `path:` for that scope |

</details>

<details>
<summary>Sync master and start branch</summary>

| You see | Do this |
|---|---|
| `skip ... uncommitted change(s) on <branch>` / `stop ... uncommitted change(s)` | commit or stash in that repo, run again |
| `skip ... no local master branch` | `git -C <path> switch -c master --track origin/master` |
| `FAIL ... git fetch origin failed` | check network, VPN and GitHub SSH access |
| `FAIL ... master not fast-forwardable` | move those commits to a branch, then reset `master` yourself |
| `stop ... <branch> is checked out in worktree <path>` | work in that worktree, or remove it yourself (`git worktree remove <path>`) |
| `stop ... '<ref>' exists, so git cannot also have '<branch>'` | rename or delete the plain `<type>/<KEY>` branch |
| `error: KEY must look like DMTM-1234` | use the Jira key in capitals |
| `error: slug must be lowercase kebab-case` | lowercase words joined by `-` |
| `error: type must be feat, fix, chore or hotfix` | fix the type (it comes before the scopes) |
| `error: some repos failed; the others are already on <branch>` | fix the `FAIL` repo, run again |

</details>

<details>
<summary>Env config</summary>

| You see | Do this |
|---|---|
| `config checkout missing at <dir> ...` (exit 2) | get access, then the printed clone command or `mani sync` |
| `error: missing <dir>/fe/<env>/env.yarn ... (envs there: ...)` | pick a listed env, or ask the config owner to add it |
| `error: refusing to write <file> ...: git does not ignore it` | tell the repo owners; don't force it |
| `error: ENV_BACKUP_DIR must be an absolute path` / `is inside the git repo` | use a full path outside every repo, or unset it |
| `error: config be/<env> has two files for google_application_credentials.json` | ask the config owner to keep one |
| `error: <file> is SOPS-encrypted and sops is not installed` | `brew install sops age` |
| `error: cannot decrypt <file> ...` | check your personal key is at `~/Library/Application Support/sops/age/keys.txt`, its public key is in the config repo's `.sops.yaml`, and the file was re-encrypted |
| `warn: <file> is named .enc but is not SOPS-encrypted` | tell the config owner (`sops -e -i`) |
| `warn: be: not copied: unknown file <name>` | add its mapping to `BE_FILES` in `scripts/env.sh` |
| `todo fe: set your own GH_PACKAGE_READ_TOKEN` | put your GitHub token in `.env.yarn` |
| `error: QA env must be local, sit or uat` | QA has no other envs |
| `warn: qa: AUTOMATION_CONFIG_REPO is not set` / `SOPS_AGE_KEY_FILE is not set` | set them per QA's `docs/config-and-secret-management.md` |
| `error: automation-monorepo has no qa:config script` | sync the QA repo to a recent `master` |
| `env check`: `miss` lines (exit 1) | run the setup it names, then check again |
| `env check`: `permission is <nnn>, expected 600` | `chmod 600` that file |

</details>

<details>
<summary>Ship story</summary>

| You see | Do this |
|---|---|
| the usage line `/fullstack:ship-story <JIRA-KEY> ...` | use `--scope fe` or `--scope=fe` (or `be`, `qa`), once |
| it stops at step 5 with `stop` lines | fix what they name (see above), then tell it to continue |
| it names a `TODO` value in `workspace.yaml` | fill that command in (PR to this repo) |
| Jira can't be read | connect the Atlassian MCP server |
| it stops at the QA step asking for `BFI_VAULT_ROOT` | clone QA's vault and set the variable, or tell it to fall back |

</details>

## Roadmap

- [x] Clone URLs in `mani.yaml` verified; BE, proto and QA commands filled in `workspace.yaml`
- [ ] Run a first story end to end with `ship-story`, then share the hub
- [ ] Create the config repo (fe, be env config), after the BE owners agree to sops for their secrets
- [ ] Try QA delegation on a real story
- [ ] Fill the first rows of [`docs/system-map.md`](docs/system-map.md)
- [ ] Move the config repo and this repo to the `bfi-finance` org; the plugin to its own repo when other teams want it

## Contributing

Change shared files (`workspace.yaml`, `mani.yaml`, `scripts/`, `plugins/fullstack/`, `docs/`) through a pull request. Personal files (`repos/`, `work/`, `.env*`, credentials, keys) never get committed.

- **Team facts go in `workspace.yaml`**, never in the plugin, so it can later serve other teams.
- **Plugin:** test with `claude --plugin-dir ./plugins/fullstack`, run `claude plugin validate plugins/fullstack`, and **bump the version** in `plugins/fullstack/.claude-plugin/plugin.json` on every change, or teammates won't get it. Keep the approval stop and the no-commit, no-push rules.
- **Scripts:** bash 3.2 compatible; keep the preflight before any change. The hub calls the scripts and never repeats their logic.
- **Inside `repos/<name>/`**, that repo's own `AGENTS.md`/`CLAUDE.md` and PR rules win.

Two files stay outside this README on purpose: [`docs/system-map.md`](docs/system-map.md), the cross-repo map that `trace-feature` reads and updates, and [`AGENTS.md`](AGENTS.md), the instructions agents load.
