<p align="center"><img src="docs/assets/backoffice-hub-logo.webp" alt="Backoffice Hub" width="360"></p>

# backoffice-hub

One workspace for shipping backoffice stories across FE, BE and QA automation, with a Claude Code plugin that runs the end-to-end workflow.

```
backoffice-hub/                  your clone (older clones may still be named backoffice-workspace)
├── AGENTS.md / CLAUDE.md        cross-repo instructions (Claude Code + OpenCode)
├── workspace.yaml               team config: scopes, paths, commands, order
├── mani.yaml                    repo manifest (clone / branch / status across repos)
├── backoffice.code-workspace    VS Code multi-root workspace
├── docs/system-map.md           FE ↔ BE ↔ proto ↔ automation links
├── plugins/fullstack/           Claude Code plugin (skills + agents)
├── package.json                 `npm run hub`: the terminal menu (no dependencies, no install)
├── scripts/                     hub.mjs (menu), env.sh, sync-master.sh, start-branch.sh, graph.sh
├── work/<KEY>/                  per-story brief, plan, reports (gitignored)
└── repos/                       cloned repos (gitignored), incl. backoffice-config (env config, personal PoC repo)
```

## Start here: daily use

> New here, or first time on this machine? Do [Onboarding a new engineer](#onboarding-a-new-engineer-setup-once) first, then come back.

### ⭐ One command: `npm run hub`

```bash
npm run hub                       # interactive menu: arrow keys or numbers, Enter; q/Esc back
```

The menu walks you through everything below: **Workspace status** · **Sync master** · **Env config** (check or set up, SIT by default) · **Start branch** · **Ship story** · **Trace feature** · **Docs**. It shows each command before running it, needs no `npm install` (Node 18+ only) and never commits or pushes. Ship story and Trace feature open Claude Code for you.

Skip the menu with a direct command:

```bash
npm run hub -- status             # branch and local changes per repo (read-only)
npm run hub -- sync fe,be         # fresh master
npm run hub -- env fe uat         # env setup; `env check` lists what's missing
npm run hub -- ship DMTM-1234 --scope fe
npm run hub -- help               # all commands
```

Prefer the plain scripts? Every story is the same three steps. Run them from the workspace root.

### 1. Bring every repo to a fresh master

```bash
scripts/sync-master.sh            # all repos
scripts/sync-master.sh fe,be      # only some: comma list of proto, be, fe, qa, no spaces
```

Fetches and fast-forwards `master` in each repo. A repo with uncommitted changes is **skipped** with a message (exit 1): commit or stash it yourself, then run again.

### 2. Set up env config (SIT unless you say otherwise)

```bash
scripts/env.sh fe                 # FE .env.yarn for SIT
scripts/env.sh be                 # BE .env + credential files for SIT (needs sops and your age key)
scripts/env.sh qa                 # QA's own config tool, for SIT
scripts/env.sh fe uat             # another env: put it at the end (case doesn't matter)
scripts/env.sh check              # what is missing, all scopes, SIT (key names only, never values)
```

Run it when you start, or when the team config changed. The first line shows which env was used. Add `--dry-run` to preview without writing.

### 3. Ship the story in Claude Code

```text
/fullstack:ship-story DMTM-1234                          # every repo the story touches
/fullstack:ship-story DMTM-1234 --scope fe               # one repo only: fe, be or qa
/fullstack:ship-story DMTM-1234 --scope=fe use the new filter design   # same; extra context goes last
```

What happens: analyze → plan → plan review → **stops and waits for your approval** → creates the story branch → implements and reviews repo by repo → report with a PR checklist.
A missing or wrong `--scope` value stops right away and shows the usage.

**Not using ship-story?** Create the branch yourself (ship-story runs this for you):

```bash
scripts/start-branch.sh DMTM-1234 calc-simulation                # feat/DMTM-1234/calc-simulation, all repos
scripts/start-branch.sh DMTM-1234 fix-total-rounding fix fe,be   # scopes need the type before them
```

It checks every repo first: one problem anywhere stops everything and touches nothing. Then it switches to the branch if it exists, or creates it from `origin/master`.

### Safety at a glance

- **Nothing here commits, pushes, merges or opens PRs.** You do that yourself.
- `env.sh` writes only gitignored files (checked before the first write), backs up the old file first and never prints secret values.
- The scripts stop on uncommitted changes. They never stash, reset or force.

### When something stops

| You see | Do this |
|---|---|
| `config checkout missing` | Clone the private config repo once (needs access): `git clone git@github.com:dimasbfi/backoffice-workspace-config.git repos/backoffice-config` |
| `sync-master.sh` skipped a repo | Commit or stash that repo's changes, run it again |
| `start-branch.sh` prints `stop` lines | Fix what they name (uncommitted changes, branch open in a `gwt` worktree, name clash), run it again |
| `--scope` usage shown | Use `--scope fe`, `--scope=fe`, `be` or `qa`, once |

## Onboarding a new engineer (setup, once)

**Before you start, ask the workspace owner** (the owner of `dimasbfi/backoffice-hub` until it moves to the bfi-finance org) for:

- GitHub access to the workspace repo, the private config repo `dimasbfi/backoffice-workspace-config`, and the four `bfi-finance` repos in `mani.yaml`.
- For BE and QA secrets: your age public key added to the config repo's `.sops.yaml`. Create the key pair yourself (step 0 below) and send **only** the `public key:` line it prints. Never send the private key.

**Tools:** Claude Code (`claude`), `brew install mani sops age`, `uv tool install graphifyy`.

```bash
# 0. Your age key (once). Add the export line to ~/.zshrc too.
mkdir -p ~/.config/sops/age && age-keygen -o ~/.config/sops/age/keys.txt && export SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt

git clone git@github.com:dimasbfi/backoffice-hub.git && cd backoffice-hub   # 1. the workspace (any folder name works)
mani sync                         # 2. clones every repo into repos/, incl. repos/backoffice-config
claude                            # 3. trust the folder, install the fullstack plugin when asked
                                  #    (or run /plugin install fullstack@backoffice-hub)
scripts/graph.sh                  # 4. builds each repo's code graph
scripts/env.sh check              # 5. what's missing; then run `scripts/env.sh fe|be|qa` until it's clean
```

Until this repo is pushed and the plugin is installed from it, use `claude --plugin-dir ./plugins/fullstack` in step 3. Optional: `code backoffice.code-workspace` opens every repo in VS Code.

**Your first story:** follow [Start here: daily use](#start-here-daily-use). The first `/fullstack:ship-story` run only analyzes and plans, then **stops for your approval** before it creates a branch or writes code. Read the plan, ask for changes or approve. You open the PRs yourself.

**Shared vs personal:**

- Shared, change through a PR: `workspace.yaml` (team facts: repos, commands, branch pattern), `scripts/`, `plugins/fullstack/` (kept generic: no team facts in it).
- Personal, never committed: `repos/`, `work/<KEY>/`, your `.env*` files, your age private key and tokens. Secrets never go in chat, commits or PRs.

> You already have a repo cloned somewhere else? `mani sync` skips paths that already exist, so you can move or symlink the clone to `repos/<name>` instead. Prefer moving: Claude Code permissions and graphify follow real paths.

## More commands

The steps above also exist as plugin commands: `/fullstack:sync-master` and `/fullstack:start-branch`.

| I want to | Run |
|---|---|
| Check env files for one scope on another env | `scripts/env.sh check fe uat` |
| Find where a feature lives in every repo | `/fullstack:trace-feature "<feature or endpoint>"` |
| See branch + dirty state of every repo | `mani run status --all` |
| Switch to a branch in place, from the current commit | `mani run branch --tags be,fe BRANCH={type}/{KEY}/{slug}`, e.g. `BRANCH=feat/DMTM-1234/calc-simulation` (prefer `start-branch.sh`) |
| Pull every repo | `mani run pull --all` |
| Refresh the graphs | `scripts/graph.sh` |

Scopes for the scripts: `all` (default) or a comma list of `proto`, `be`, `fe`, `qa` (`qa` = automation-monorepo). The scripts read repo paths and `branch_pattern` from `workspace.yaml`. Neither pushes.

## Details

### Branches: `sync-master.sh` and `start-branch.sh`

Branch name: `{type}/{KEY}/{slug}` (`branch_pattern` in `workspace.yaml`), the same in every repo a story touches. Type is `feat` (default), `fix`, `chore` or `hotfix`. The slug is 2-5 lowercase kebab-case words from the ticket title.

- Scopes are `all` (default) or a comma list without spaces (`fe,be`). An unknown or empty list exits 1 before any repo is touched.
- `scripts/sync-master.sh [scopes]`: per repo, skips it when it has uncommitted changes, runs `git fetch origin`, switches to the local `master` and fast-forwards it to `origin/master`, then prints ahead/behind. It never creates branches and leaves FE `gwt` worktrees alone.
- `scripts/start-branch.sh <KEY> <slug> [type] [scopes]`: checks that all selected repos are clean before touching any, fetches, and stops on a ref clash (an existing plain `<type>/<KEY>` branch; fetch uses `--prune`, so a branch deleted on GitHub no longer counts). Then per repo it switches to the existing local or `origin` branch, or creates it from `origin/master`.

### Env config: `env.sh`

```
dimasbfi/backoffice-workspace-config  --mani sync-->  repos/backoffice-config/
                                                     |
                                 scripts/env.sh <fe|be|qa> [env, default sit]
        +--------------------------------------------+-----------------------------------+
        v                                            v                                   v
FE .env.yarn (merge)            BE .env + secret/auth_pubkey.pem          QA: its own `npm run qa:config
                                + google_application_credentials.json        -- materialize --env SIT`
```

- **SIT is the default env.** The team works on SIT almost all the time, so `scripts/env.sh fe`, `scripts/env.sh fe sit` and `scripts/env.sh fe SIT` do the same thing (env is case-insensitive). Other envs stay available as overrides: `scripts/env.sh fe uat`, `scripts/env.sh be dev`, `scripts/env.sh qa uat` (QA accepts only local, sit, uat). Each reads `fe/<env>/` or `be/<env>/` in the config repo, and the first output line shows which env was used.
- The config repo is private. For the proof of concept it is the owner's **personal** repo `dimasbfi/backoffice-workspace-config`, cloned to `repos/backoffice-config` (it holds `fe/sit/env.yarn`, `be/sit/secrets.enc.env` and so on). Once proven, and with org permission, it may move to `bfi-finance`: then only the `url` in `mani.yaml` and the `BACKOFFICE_CONFIG_REPO` default in `scripts/env.sh` change. Until you have a checkout, `env.sh fe|be` print the clone command and exit without changes. Other locations: `BACKOFFICE_CONFIG_DIR` (local folder), `BACKOFFICE_CONFIG_REPO` (GitHub owner/name).
- **FE** `scripts/env.sh fe sit`: merges `fe/sit/env.yarn` into `.env.yarn` (created from `.env.yarn.sample` if absent). Personal values (`GH_PACKAGE_READ_TOKEN`, `FIGMA_API_KEY`, `VITE_PORT`, `VITE_MOCK_API`, plus `ENV_KEEP_KEYS`) and all other existing lines are kept.
- **BE** `scripts/env.sh be sit`: creates `.env` from `.env.example` if absent and adds names new in `.env.example`. Then it merges `be/sit/secrets.enc.env`, decrypted with `sops -d` (needs your age key and your public key in the config repo's `.sops.yaml`), and copies the credential files.
- **QA** `scripts/env.sh qa sit`: copies nothing. It runs QA's own `npm run qa:config -- materialize --env SIT` from their `automation-config`; see QA's `docs/config-and-secret-management.md`.
- **Check** `scripts/env.sh check [fe|be|qa|all] [env]` (defaults: all, sit; `scripts/env.sh check uat` checks all scopes on UAT): lists missing files and key names, never values. For QA it checks the materialized `env.<env>.json` and `db.<env>.json` by name; it does not run QA's own `validate`, it prints that command.
- **Safety**: before the first write it checks every destination with `git check-ignore` and decrypts everything, so a refusal or a decrypt error really leaves nothing changed. It sets `chmod 600` before writing new values, never deletes lines and never prints values. Add `--dry-run` to see what would change. Before a change, it backs up the old file to `~/.local/state/backoffice-workspace/env-backups/` with a name that is never reused (`<time>__<file>`, then `.1`, `.2`, ...). Override the folder with `ENV_BACKUP_DIR`; a folder inside a git repo is refused. If `be/<env>/` has both `google_application_credentials.json` and `.enc.json`, it stops and changes nothing.
- Needs `sops` and `age` for BE (`brew install sops age`).

## Working on the plugin

Edit files under `plugins/fullstack/` and test without installing:

```bash
claude --plugin-dir ./plugins/fullstack
```

Installed plugins are cached copies. After merging a change, teammates run `/plugin` → update. Bump `version` in `plugins/fullstack/.claude-plugin/plugin.json` on every change.

The plugin must stay generic: team facts belong in `workspace.yaml`, never in the plugin. That way the plugin can later move to its own repo and be shared with other teams.

## Before first real use (TODOs)

- [x] Verify the clone URLs in `mani.yaml` (all four match the cloned repos' `origin`, checked 2026-12-15)
- [x] BE: fill `scopes.proto` and `scopes.be` commands in `workspace.yaml`, including how BE consumes a local proto checkout
- [x] QA: confirm `scopes.qa.scope_dirs` and its commands (verified by QA)
- [ ] Fill the first rows of `docs/system-map.md`
