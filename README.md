<p align="center"><img src="docs/assets/backoffice-hub-logo.webp" alt="Backoffice Hub" width="360"></p>

# backoffice-hub

**One workspace, one terminal menu and one Claude Code plugin for shipping backoffice stories across FE, BE, the protobuf contract and QA automation.**

## What it does

- **Keeps four repos in step.** `bfi-protobuf`, `bravo-backoffice-service`, `bravo-backoffice-web-ui` and `automation-monorepo` live side by side in `repos/`, cloned with one command.
- **One menu for the daily routine.** `npm run hub` checks status, brings repos to a fresh `master`, sets up env config and starts story branches. No install needed.
- **Env config without copy-paste.** `scripts/env.sh` fills FE, BE and QA env files for SIT (or any env) from a private config repo, with encrypted secrets, backups and no values ever printed.
- **One branch name in every repo.** `{type}/{KEY}/{slug}`, for example `feat/DMTM-1234/calc-simulation`.
- **Story to code with Claude Code.** `/fullstack:ship-story DMTM-1234` reads the Jira story, plans per repo, **waits for your approval**, then implements and reviews repo by repo, contract first. The QA part is handed to QA's own harness, [AI-QAOS](#the-qa-step-handed-to-qas-harness).
- **Safe by default.** Nothing here commits, pushes, merges or opens pull requests. You stay in control of every PR.

## Contents

- [Requirements](#requirements)
- [Quick start (onboarding, once)](#quick-start-onboarding-once)
- [Usage](#usage)
  - [The hub menu](#the-hub-menu-npm-run-hub)
  - [Direct commands](#direct-commands)
  - [Daily flow, step by step](#daily-flow-step-by-step)
  - [Claude Code plugin commands](#claude-code-plugin-commands)
  - [Other handy commands](#other-handy-commands)
- [Configuration](#configuration)
- [Safety and guardrails](#safety-and-guardrails)
- [Troubleshooting](#troubleshooting)
- [Project structure](#project-structure)
- [Documentation](#documentation)
- [Contributing](#contributing)

## Requirements

Everything runs on your own machine: your terminal and your own Claude Code session. **No OpenBot, server or shared service is needed.**

| Tool | Needed for | Install |
|---|---|---|
| git + SSH access to GitHub | everything | (you have it) |
| Node.js 18 or newer | `npm run hub` (no `npm install`, no dependencies) | `nvm install --lts` or `brew install node` |
| Claude Code (`claude`) | `/fullstack:*` commands, Ship story and Trace feature | see [Claude Code docs](https://docs.claude.com/en/docs/claude-code/setup) |
| mani | cloning and running tasks across repos | `brew install mani` |
| sops + age | BE secrets, QA config | `brew install sops age` |
| graphify | per-repo code graphs used by the agents | `uv tool install graphifyy` |
| VS Code | optional: `backoffice.code-workspace` opens every repo | |

**Access you need** (see [Quick start](#1-ask-for-access)):

- GitHub: this repo, the private config repo `dimasbfi/backoffice-workspace-config` and the four `bfi-finance` repos.
- Your age **public** key in the config repo's `.sops.yaml` (for BE and QA secrets).
- For QA work: a clone of QA's `knowledge-management` vault (ask the QA team), with `BFI_VAULT_ROOT` set to it. See [The QA step](#the-qa-step-handed-to-qas-harness).
- In Claude Code: the **Atlassian** MCP server (Jira and Confluence), so `ship-story` can read the story. The **Figma** MCP server is optional; without it, Figma links become open questions in the brief.

Tested on macOS. The scripts are plain bash 3.2 (the macOS default), so Linux should work but is not tested.

## Quick start (onboarding, once)

### 1. Ask for access

Ask the **workspace owner** (the owner of `dimasbfi/backoffice-hub`, until it moves to the bfi-finance org) for:

- GitHub access to `dimasbfi/backoffice-hub`, `dimasbfi/backoffice-workspace-config` and the four `bfi-finance` repos in [`mani.yaml`](mani.yaml).
- Your age public key added to the config repo's `.sops.yaml`. Create the key pair yourself (step 0 below) and send **only** the `public key:` line it prints. Never send the private key.

### 2. Install the tools

```bash
brew install mani sops age
uv tool install graphifyy
node --version                    # must be 18 or newer
claude --version                  # Claude Code
```

### 3. Set up the workspace

```bash
# 0. Your age key (once). Add the export line to ~/.zshrc too.
mkdir -p ~/.config/sops/age && age-keygen -o ~/.config/sops/age/keys.txt && export SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt

git clone git@github.com:dimasbfi/backoffice-hub.git && cd backoffice-hub   # 1. the workspace (any folder name works)
mani sync                         # 2. clones every repo into repos/, incl. repos/backoffice-config
claude                            # 3. trust the folder, install the fullstack plugin when asked
                                  #    (or run /plugin install fullstack@backoffice-hub)
scripts/graph.sh                  # 4. builds each repo's code graph
npm run hub -- env check          # 5. what's missing; then set up fe, be and qa until it's clean
```

- **Step 4, first time:** a repo without a graph prints `new   <path>: no graph yet. Open Claude Code in that folder and run: /graphify .` Do that once per repo, then `scripts/graph.sh` keeps them fresh.
- **Step 5:** run `npm run hub` → **Env config** → **Set up** for `fe`, `be` and `qa`, or `npm run hub -- env fe` (and `be`, `qa`). Then check again.
- **Already have a repo cloned elsewhere?** `mani sync` skips paths that already exist, so you can move or symlink that clone to `repos/<name>`. Prefer moving: Claude Code permissions and graphify follow real paths.
- **Optional:** `code backoffice.code-workspace` opens every repo in VS Code.

### 4. Your first story

1. `npm run hub` → **Sync master**, then **Env config** → **Check**.
2. `npm run hub` → **Ship story** (or `/fullstack:ship-story DMTM-1234` inside Claude Code).
3. The first run only **analyzes and plans**, then **stops for your approval** before it creates a branch or writes code. Read the plan, ask for changes, or approve.
4. When it's done you get a report and a PR checklist. **You commit, push and open the PRs yourself**, one per repo, in `merge_order` (proto, be, fe, qa).

### Shared vs personal

| | What | How it changes |
|---|---|---|
| **Shared** (this repo) | `workspace.yaml`, `mani.yaml`, `scripts/`, `plugins/fullstack/`, `docs/`, `README.md` | through a pull request |
| **Personal** (never committed) | `repos/`, `work/<KEY>/`, your `.env*` files, credential files, your age private key, tokens | stays on your machine |

Secrets never go in chat, commits or pull requests.

## Usage

### The hub menu (`npm run hub`)

Run it from the workspace root. It shows each command before running it, passes the script's exit code back to you, then returns to the menu.

```bash
npm run hub
```

**Keys**

| Key | Does |
|---|---|
| `↑` `↓` (or `k` `j`, `Tab`) | move |
| `1` to `9` | pick that item right away |
| `Enter` | choose |
| `q` or `Esc` | back (in the main menu: exit) |
| `Ctrl+C` | quit (exit code 130). While a script runs, `Ctrl+C` goes to that script and the hub stays open |
| empty answer to a typed question | back (the optional "extra context" question just skips) |

**Menu items**

| Item | It asks | Then runs |
|---|---|---|
| **Workspace status** | nothing | read-only table per repo: branch, local changes (clean or N changed), ahead/behind its upstream (from the last fetch), and whether the config checkout exists |
| **Sync master** | All repos, or Only some (type `fe,be`) | `scripts/sync-master.sh [scopes]` |
| **Env config** | Check, Set up, or Set up dry run → scope (`fe`, `be`, `qa`; `all` for Check) → env (`sit`, `uat`, then `local` for qa or Other… for fe/be) | `scripts/env.sh check <scope> <env>` or `scripts/env.sh <scope> <env> [--dry-run]` |
| **Start branch** | Jira key (uppercased for you), slug (lowercased), type (`feat`, `fix`, `chore`, `hotfix`), All repos or Only some | `scripts/start-branch.sh <KEY> <slug> <type> <scopes>` |
| **Ship story** | Jira key, which repos (every repo the story touches, or fe/be/qa only), extra context (optional) | `claude "/fullstack:ship-story <KEY> [--scope X] [context]"` |
| **Trace feature** | feature, screen or endpoint | `claude "/fullstack:trace-feature <target>"` |
| **Docs** | nothing | prints where README, `workspace.yaml`, the system map and the QA harness notes are |
| **Exit** | | |

**Not a terminal?** When input is piped (CI, scripts), the menu prints numbered lists and reads one answer per line. An empty line or `q` goes back, end of input exits with 0. Set `NO_COLOR=1` to turn colours off.

### Direct commands

Skip the menu with `npm run hub -- <command>`. Everything after `--` goes to the hub.

| Command | Arguments | Example |
|---|---|---|
| `status` | none | `npm run hub -- status` |
| `sync` | `[scopes]`: `all` (default) or `proto,be,fe,qa` as a comma list without spaces | `npm run hub -- sync fe,be` |
| `env` | `<fe\|be\|qa> [env] [--dry-run]` set up; env defaults to `sit` | `npm run hub -- env fe uat` |
| `env check` | `[fe\|be\|qa\|all] [env]`; defaults `all`, `sit` | `npm run hub -- env check be` |
| `branch` | `<KEY> <slug> [type] [scopes]`; type defaults to `feat`, scopes to `all` | `npm run hub -- branch DMTM-1234 calc-simulation fix fe,be` |
| `ship` | `<KEY> [--scope fe\|be\|qa \| --scope=fe\|be\|qa] [extra context]` | `npm run hub -- ship DMTM-1234 --scope=fe keep the old filter` |
| `trace` | `<feature or endpoint>` | `npm run hub -- trace "loan approval"` |
| `docs` | none | `npm run hub -- docs` |
| `help` (`--help`, `-h`) | none | `npm run hub -- help` |

- `env` words can come in any order: `env fe check`, `env check uat` (all scopes on UAT) and `env uat fe --dry-run` all work.
- Shortcuts: `npm run hub:status`, `npm run hub:sync -- fe,be`, `npm run hub:env -- fe uat`, `npm run hub:branch -- DMTM-1234 calc-simulation`.
- An unknown command or a wrong argument prints the usage and exits 1.

**Exit codes**

| Code | Meaning |
|---|---|
| `0` | done |
| `1` | wrong usage, a repo skipped or stopped, or `env check` found something missing |
| `2` | `env.sh`: the config checkout is missing (nothing changed) |
| `127` | `ship`/`trace`: `claude` is not on your PATH (the hub prints the command to run yourself) |
| `130` | you pressed `Ctrl+C` |
| other | passed through from the script or `claude` |

### Daily flow, step by step

Every story is the same few steps. Use the menu, the direct commands or the plain scripts; they do the same thing. Run them from the workspace root.

#### Step 1: sync master

```bash
npm run hub -- sync               # or: scripts/sync-master.sh
npm run hub -- sync fe,be         # only some repos
```

Per repo: fetches `origin`, switches to your local `master` and fast-forwards it to `origin/master`, then prints ahead/behind.

- A repo with uncommitted changes (staged, unstaged or untracked) is **skipped** with a message. Commit or stash it yourself, then run again.
- It never creates branches, merges, rebases or pushes. A local `master` with its own commits is reported as `FAIL` for you to sort out.
- Only the main clone in `repos/<name>` is touched. FE `gwt` worktrees elsewhere are left alone.
- Exit code 1 if any repo was skipped or failed.

#### Step 2: env config

```bash
npm run hub -- env check          # what's missing, all scopes, SIT (names only, never values)
npm run hub -- env fe             # FE .env.yarn for SIT
npm run hub -- env be             # BE .env + credential files for SIT (needs sops and your age key)
npm run hub -- env qa             # QA's own config tool (qa:config materialize), for SIT
npm run hub -- env fe uat         # another env: put it at the end (case doesn't matter)
npm run hub -- env be --dry-run   # show what would change, write nothing
```

| Scope | Writes | From |
|---|---|---|
| `fe` | `.env.yarn` (created from `.env.yarn.sample` if absent) | `fe/<env>/env.yarn` in the config repo |
| `be` | `.env` (created from `.env.example` if absent), `secret/auth_pubkey.pem`, `google_application_credentials.json` | `be/<env>/` in the config repo, decrypted with `sops` |
| `qa` | QA's materialized `env.<env>.json`, `db.<env>.json` | QA's own `automation-config`, through `npm run qa:config -- materialize --env <ENV>` |

- **SIT is the default.** Other envs are overrides: fe and be accept any env folder in the config repo (`uat`, `dev`, ...); qa accepts only `local`, `sit` or `uat`.
- Your personal values (`GH_PACKAGE_READ_TOKEN`, `FIGMA_API_KEY`, `VITE_PORT`, `VITE_MOCK_API`) and every other existing line are kept. Lines are never deleted.
- Run it when you start, or when the team config changed. The first output line shows which env was used.
- Full behaviour, backups and edge cases: [docs/usage.md#envsh](docs/usage.md#envsh).

#### Step 3: ship the story in Claude Code

```text
/fullstack:ship-story DMTM-1234                                     # every repo the story touches
/fullstack:ship-story DMTM-1234 --scope fe                          # one repo only: fe, be or qa
/fullstack:ship-story DMTM-1234 --scope=fe use the new filter design   # same; extra context goes last
```

Or from the terminal: `npm run hub -- ship DMTM-1234 --scope fe`.

What happens:

```mermaid
flowchart LR
  A[Analyze Jira story] --> B[Plan per repo] --> C[Plan review] --> D{{Your approval}}
  D -->|approve| E[Story branch] --> F[Implement + review<br/>proto → be → fe, qa] --> G[Cross-repo check] --> H[Report + PR checklist]
  D -->|changes| B
```

- **It stops at the approval step** and shows the plan, the repos in order, the contract change, open questions and the branch name. Nothing is branched or written before you approve.
- `--scope fe` (or `be`, `qa`) works in that repo only; the others are read-only context. If the story needs a contract change, it stops and asks.
- A missing, wrong or repeated `--scope` value stops right away and shows the usage.
- Working files go to `work/<KEY>/` (brief, plan, per-repo reports; gitignored).
- Before running QA specs or starting services, it asks you which environment (SIT first).
- **It never commits, pushes or opens PRs.** The final report has a PR checklist for you.

Pipeline details: [docs/plugin.md](docs/plugin.md#ship-story-pipeline).

#### The QA step: handed to QA's harness

`automation-monorepo` has its own Claude Code harness, AI-QAOS, owned by QA. When a story touches `qa`, `ship-story` still runs from the workspace root, but that harness does the QA work. **This has not been tried on a real story yet.**

1. After you approve the plan, `ship-story` writes the story context into `work/<KEY>/qa-handoff.md` and into QA's ignored `.claude/handoff/` folder.
2. It **stops** and gives you a command. Run it in a session started inside the QA repo (`cd repos/automation-monorepo && claude`, then `/plan ...`) to design the test cases.
3. Back in the first session, say you're done and give it the Zephyr IDs. It carries on with the other repos.
4. After those are approved, it hands you `/plan` again to write the automation, then reviews the result, including any change outside `scope_dirs`.

Before you start, set `BFI_VAULT_ROOT` to your vault clone. If you can't run their commands, `ship-story` asks before falling back to its own implementer.

The second session is needed because QA's `bfi-qaos` plugin currently fails to load. **Don't install it from your local clone:** that is likely to copy the whole QA repo, config secrets included, into `~/.claude`. Details: [docs/qa-harness.md](docs/qa-harness.md).

#### Alternative: start the branch yourself

`ship-story` creates the branch for you. Without it:

```bash
npm run hub -- branch DMTM-1234 calc-simulation                # feat/DMTM-1234/calc-simulation, all repos
npm run hub -- branch DMTM-1234 fix-total-rounding fix fe,be   # type, then scopes
# same as: scripts/start-branch.sh <KEY> <slug> [type] [scopes]
```

- **Order:** `KEY`, `slug`, then optional `type` (`feat` default, `fix`, `chore`, `hotfix`), then optional `scopes`. With three arguments, the third may be a scope list (`... calc-simulation fe,be` keeps `feat`).
- **KEY** looks like `DMTM-1234` (combined keys like `DMTM-5833-5836` are fine). **slug** is 2-5 lowercase kebab-case words from the ticket title.
- It checks **every** selected repo first (cloned, clean, branch not open in another worktree). One problem anywhere stops everything and changes nothing.
- Then it fetches (with `--prune`), stops on a name clash (a plain `feat/DMTM-1234` branch blocks `feat/DMTM-1234/<slug>`), and per repo switches to the existing local branch, tracks `origin/<branch>`, or creates it from `origin/master`.
- **In place, not `gwt`:** workspace stories branch in the main clone in `repos/`. If the branch is already checked out in an FE `gwt` worktree (`~/Development/backoffice-worktrees/<KEY>`), it stops and tells you that path.

### Claude Code plugin commands

Start `claude` in the workspace root. The `fullstack` plugin is enabled by `.claude/settings.json`.

| Command | Arguments | Does |
|---|---|---|
| `/fullstack:ship-story` | `<JIRA-KEY> [--scope fe\|be\|qa \| --scope=fe\|be\|qa] [extra context]` | the full story pipeline above |
| `/fullstack:trace-feature` | `<feature, screen, endpoint or message name>` | read-only: shows the chain FE → BE → proto → QA spec with `path:line` evidence |
| `/fullstack:sync-master` | `[scopes]` | runs `scripts/sync-master.sh` and explains each skip |
| `/fullstack:start-branch` | `<JIRA-KEY> <slug> [feat\|fix\|chore\|hotfix] [scopes]` | runs `scripts/start-branch.sh`; proposes a slug if you leave it out |

Examples:

```text
/fullstack:trace-feature "loan approval"
/fullstack:sync-master fe, be                 # it joins this into fe,be
/fullstack:start-branch DMTM-1234 calc-simulation fix fe,be
```

- **Install:** accept the prompt when you first start `claude` here, or run `/plugin install fullstack@backoffice-hub`. To try local changes without installing: `claude --plugin-dir ./plugins/fullstack`.
- **Update:** installed plugins are cached copies. After a plugin change is merged, run `/plugin`, pick the `backoffice-hub` marketplace and update.
- **MCP servers:** Atlassian (Jira, Confluence) is required for `ship-story`. Figma is optional.

### Other handy commands

| I want to | Run |
|---|---|
| Branch and changed-file count of every repo, with mani | `mani run status --all` |
| Fast-forward the current branch in every repo | `mani run pull --all` |
| Refresh the code graphs | `scripts/graph.sh` |
| Help for one script | `scripts/env.sh --help`, `scripts/sync-master.sh --help`, `scripts/start-branch.sh --help` |

## Configuration

### `workspace.yaml`

The team's single source of truth. The plugin and the scripts hold no team facts; they read this file.

| Field | What it sets |
|---|---|
| `branch_pattern` | branch name, today `"{type}/{KEY}/{slug}"` |
| `scopes.<name>.repo`, `.path` | the repo and its folder for `proto`, `be`, `fe`, `qa` |
| `scopes.<name>.commands` | lint, test, run, env commands the agents use (`{paths}` is filled per change) |
| `scopes.<name>.rules` | repo rules the agents must follow |
| `scopes.<name>.graph` | `false` skips the code graph (proto) |
| `scopes.qa.scope_dirs` | the only folders agents may write in the shared QA monorepo |
| `scopes.qa.delegate` | hands the scope to the repo's own harness: where to start the session, which commands, which variables, where the handoff goes |
| `order`, `merge_order` | build order (contract first) and PR merge order |

The hub reads only `scopes.<name>.repo` and `.path` with a small built-in reader, so keep the current layout (two-space scope names, four-space keys).

### `mani.yaml`

Clone URLs and folders for `mani sync`, plus the `status`, `pull`, `branch` and `graph` tasks. The config repo entry is `backoffice-config` → `repos/backoffice-config`.

### Environment variables

| Variable | Default | Used by |
|---|---|---|
| `BACKOFFICE_CONFIG_DIR` | `<workspace>/repos/backoffice-config` | `env.sh`, hub status: where the config checkout is |
| `BACKOFFICE_CONFIG_REPO` | `dimasbfi/backoffice-workspace-config` | `env.sh`: repo named in the "clone it" message |
| `ENV_BACKUP_DIR` | `~/.local/state/backoffice-workspace/env-backups` | `env.sh` backups; must be absolute and outside every git repo |
| `ENV_KEEP_KEYS` | empty | `env.sh`: extra key names never overwritten when they have a value |
| `SOPS_AGE_KEY_FILE` | sops default (`~/Library/Application Support/sops/age/keys.txt` on macOS) | `sops` decryption for BE; QA's config tool expects it set |
| `AUTOMATION_CONFIG_REPO` | none | QA's own config tool (see QA's `docs/config-and-secret-management.md`) |
| `BFI_VAULT_ROOT` | none | QA's harness (AI-QAOS): where the `knowledge-management` vault clone is |
| `NO_COLOR` | unset | hub: plain output |

### Config repo

Env config and encrypted secrets live in a private repo. For this proof of concept it is the owner's **personal** repo `dimasbfi/backoffice-workspace-config`, cloned to `repos/backoffice-config` by `mani sync`. It holds `fe/<env>/env.yarn`, `be/<env>/secrets.enc.env`, the BE credential files and `.sops.yaml`. Once proven, it may move to the `bfi-finance` org; then only the `url` in `mani.yaml` and the `BACKOFFICE_CONFIG_REPO` default in `scripts/env.sh` change.

## Safety and guardrails

What never happens, in the hub, the scripts or the plugin:

- **No commits, pushes, merges or pull requests.** You do those yourself.
- **No stash, reset, rebase, force or branch deletion.** Repos with uncommitted changes are skipped or stop the run.
- **No changes to `master`** other than a fast-forward to `origin/master` in `sync-master`.
- **No secret values printed.** `env.sh` and `env check` show key names only.
- **No writes to tracked files.** `env.sh` checks every destination with `git check-ignore` before the first write and refuses otherwise.
- **No half-done env setup.** Everything is decrypted and checked before the first write; a refusal or decrypt error leaves nothing changed.
- **No lost values.** Existing lines are never deleted; the old file is backed up first (outside every repo, with a name that is never reused); files are `chmod 600`.
- **No code before approval.** `ship-story` stops after the plan and waits for you.
- **No writes outside the team's folders in the shared QA monorepo** (`scope_dirs`). The one exception is the ignored handoff file in its `.claude/handoff/`.

## Troubleshooting

Messages are shown as the scripts print them. `<...>` stands for the part that varies.

**Setup and tools**

| You see | Do this |
|---|---|
| `npm` or `node` not found, or a syntax error from `scripts/hub.mjs` | install Node.js 18 or newer |
| ``Claude Code (`claude`) was not found on PATH. Start it yourself from the workspace root:`` | install Claude Code, or run the printed `cd ... && claude '...'` line |
| `/fullstack:...` commands don't show up in Claude Code | trust the folder, then `/plugin install fullstack@backoffice-hub` (needs GitHub access to this repo) or `claude --plugin-dir ./plugins/fullstack` |
| the plugin behaves like an older version | `/plugin` → `backoffice-hub` marketplace → update |
| `graphify not found: uv tool install graphifyy` | install it as shown |
| `new   <path>: no graph yet. Open Claude Code in that folder and run: /graphify .` | do that once for the repo |
| `skip  <scope> (<path>): not cloned (run: mani sync)` | run `mani sync` |
| `error: workspace.yaml not found at <path>` | run from inside the workspace clone |

**Scopes** (`sync`, `branch`)

| You see | Do this |
|---|---|
| `error: unknown scope(s): <x> (use proto, be, fe, qa or all, as a comma list without spaces)` | fix the list, e.g. `fe,be` (no spaces) |
| `error: empty scope list '<x>' (use proto, be, fe, qa or all)` | give at least one scope |
| `error: scope '<x>' has no path in workspace.yaml` | add `path:` for that scope in `workspace.yaml` |

**Sync master**

| You see | Do this |
|---|---|
| `skip  <scope> (<path>): <n> uncommitted change(s) on <branch>. Commit or stash them, then run again.` | commit or stash in that repo, run again |
| `skip  <scope> (<path>): no local master branch (this script does not create branches)` | create it once: `git -C <path> switch -c master --track origin/master` |
| `FAIL  <scope> (<path>): git fetch origin failed` | check your network, VPN and GitHub SSH access |
| `FAIL  <scope> (<path>): master not fast-forwardable (...). Local master has its own commits: sort it out by hand.` | move those commits to a branch, then reset `master` yourself |

**Start branch**

| You see | Do this |
|---|---|
| `stop  <scope> (<path>): <n> uncommitted change(s). Commit or stash them first.` | commit or stash, run again |
| `stop  <scope> (<path>): <branch> is checked out in worktree <path>. Work there, or remove that worktree.` | work in that `gwt` worktree, or remove it yourself (`git worktree remove <path>`) |
| `stop  <scope> (<path>): '<ref>' exists, so git cannot also have '<branch>' (ref clash). Rename or delete '<type>/<KEY>' first.` | rename or delete the plain `<type>/<KEY>` branch (locally or on GitHub) |
| `error: KEY must look like DMTM-1234 (got '<x>')` | use the Jira key in capitals |
| `error: slug must be lowercase kebab-case, e.g. calc-simulation (got '<x>')` | lowercase words joined by `-` |
| `warn:  slug has <n> word(s); the convention is 2-5` | only a warning; shorten or lengthen if you like |
| `error: type must be feat, fix, chore or hotfix (got '<x>')` | fix the type (it comes before the scopes) |
| `error: some repos failed; the others are already on <branch>` | read the `FAIL` lines, fix that repo, run again (finished repos just switch) |

**Env config**

| You see | Do this |
|---|---|
| ``config checkout missing at <dir>: run `git clone ...` (or `mani sync`) once that private repo exists and you have access; nothing was changed.`` (exit 2) | get access, then run the printed clone command or `mani sync` |
| `error: missing <dir>/fe/<env>/env.yarn in the config checkout (envs there: ...)` (or `be/<env>`) | pick one of the listed envs, or ask the config repo owner to add it |
| `error: refusing to write <file> in <repo>: git does not ignore it. Nothing was changed.` | the repo's `.gitignore` doesn't cover that file: tell the repo owners; don't force it |
| `error: ENV_BACKUP_DIR must be an absolute path (got '<x>'). Nothing was changed.` | use a full path, e.g. `$HOME/...` |
| `error: backup folder <dir> is inside the git repo <repo>; backups hold secrets, ...` | point `ENV_BACKUP_DIR` outside every repo, or unset it |
| `error: config be/<env> has two files for google_application_credentials.json ...` | ask the config repo owner to keep one of `.json` / `.enc.json` |
| `error: <file> is SOPS-encrypted and sops is not installed: brew install sops age` | install as shown |
| `error: cannot decrypt <file>: it needs your age private key (SOPS_AGE_KEY_FILE, ...) and your public key in the config repo's .sops.yaml (ask its owner).` | set `SOPS_AGE_KEY_FILE`, and make sure the owner added your public key and re-encrypted |
| `warn:  <file> is named .enc but is not SOPS-encrypted: ...` | tell the config repo owner (`sops -e -i`) |
| `warn:  be: not copied: unknown file <name> ...` | a new file in `be/<env>/`: add its mapping to `BE_FILES` in `scripts/env.sh` |
| `todo  fe: set your own GH_PACKAGE_READ_TOKEN in .env.yarn ...` | put your own GitHub token in `.env.yarn` (needed for `yarn install`) |
| `error: QA env must be local, sit or uat (got '<x>')` | QA has no other envs |
| `warn:  qa: AUTOMATION_CONFIG_REPO is not set` / `SOPS_AGE_KEY_FILE is not set` | set them as in QA's `docs/config-and-secret-management.md` |
| `error: automation-monorepo has no qa:config script in package.json; ...` | sync the QA repo to a recent `master` |
| `env check`: `miss  <scope>: ...` lines (exit 1) | run the setup it names (e.g. `scripts/env.sh fe sit`), then check again |
| `env check`: `warn  <scope>: permission is <nnn>, expected 600 (chmod 600)` | `chmod 600` that file (setup does it for you) |
| `note  qa: this check looks at file names only ...` | to validate QA's config for real, run the printed `npm run qa:config -- validate --env <ENV>` |

**Ship story**

| You see | Do this |
|---|---|
| the usage line `/fullstack:ship-story <JIRA-KEY> [--scope fe\|be\|qa \| --scope=fe\|be\|qa] [extra context]` | use `--scope fe` or `--scope=fe` (or `be`, `qa`), once |
| it stops at step 5 with the `stop` lines from `start-branch.sh` | fix what they name (see Start branch above), then tell it to continue |
| it names a `TODO` value in `workspace.yaml` | fill that command in `workspace.yaml` (PR to this repo) |
| Jira can't be read | connect the Atlassian MCP server in Claude Code |

## Project structure

```
backoffice-hub/                  your clone (older clones may still be named backoffice-workspace)
├── README.md                    this guide
├── AGENTS.md / CLAUDE.md        cross-repo instructions for agents (Claude Code, OpenCode)
├── workspace.yaml               team config: scopes, paths, commands, rules, order
├── mani.yaml                    repo manifest: clone URLs, folders, tasks
├── package.json                 `npm run hub` (no dependencies)
├── backoffice.code-workspace    VS Code multi-root workspace
├── scripts/
│   ├── hub.mjs                  the terminal menu and direct commands
│   ├── sync-master.sh           fresh master in every repo
│   ├── start-branch.sh          one story branch in every repo
│   ├── env.sh                   env config for FE, BE, QA
│   ├── graph.sh                 refresh per-repo code graphs
│   └── lib.sh                   shared helpers
├── plugins/fullstack/           Claude Code plugin: skills + agents
├── .claude-plugin/              plugin marketplace (backoffice-hub)
├── .claude/settings.json        enables the plugin for everyone
├── docs/                        reference docs (see below)
├── work/<KEY>/                  per-story brief, plan, reports (gitignored)
└── repos/                       cloned repos (gitignored), incl. backoffice-config
```

## Documentation

| Doc | Read it for |
|---|---|
| [docs/usage.md](docs/usage.md) | full reference for `sync-master.sh`, `start-branch.sh`, `env.sh`, `graph.sh`, the mani tasks and the hub |
| [docs/plugin.md](docs/plugin.md) | the `fullstack` plugin: skills, agents, the ship-story pipeline, working on it |
| [docs/system-map.md](docs/system-map.md) | how FE screens, BE endpoints, proto messages and QA suites connect |
| [docs/qa-harness.md](docs/qa-harness.md) | how QA's own harness (bfi-qaos) relates to this workspace |
| [docs/roadmap.md](docs/roadmap.md) | open TODOs and planned changes |
| [AGENTS.md](AGENTS.md) | the rules agents follow in this workspace |

## Contributing

- **Change shared files through a pull request** to `dimasbfi/backoffice-hub`: `workspace.yaml`, `mani.yaml`, `scripts/`, `plugins/fullstack/`, `docs/`.
- **Team facts go in `workspace.yaml`, never in the plugin.** The plugin stays generic so it can later move to its own repo and serve other teams.
- **Working on the plugin:** edit `plugins/fullstack/`, test with `claude --plugin-dir ./plugins/fullstack`, run `claude plugin validate plugins/fullstack`, and **bump `version` in `plugins/fullstack/.claude-plugin/plugin.json` on every change** (teammates only get updates when it changes). See [docs/plugin.md](docs/plugin.md#working-on-the-plugin).
- **Working on the scripts:** keep them bash 3.2 compatible and keep their safety checks (preflight before any change, no push, no stash/reset/force). The hub only calls the scripts; it never repeats their logic.
- **Repo rules win.** Changes inside `repos/<name>/` follow that repo's own `AGENTS.md`/`CLAUDE.md` and PR rules, not this README.
- Never commit secrets, `.env*` files, credential files or anything from `repos/` and `work/`.
