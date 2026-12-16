# Script reference

Full behaviour of the workspace scripts. For the everyday flow, start with the [README](../README.md#usage). Every script runs from anywhere (it finds the workspace root itself) and prints its own help with `-h` or `--help`.

- [Scopes](#scopes)
- [sync-master.sh](#sync-mastersh)
- [start-branch.sh](#start-branchsh)
- [env.sh](#envsh)
- [graph.sh](#graphsh)
- [mani tasks](#mani-tasks)
- [hub.mjs](#hubmjs)

## Scopes

`sync-master.sh` and `start-branch.sh` take an optional scope list:

- `all` (default): `proto`, `be`, `fe`, `qa`.
- A comma list **without spaces**: `fe,be`, `proto,be`.
- An unknown or empty list exits 1 before any repo is touched.

Each scope's folder comes from `scopes.<name>.path` in `workspace.yaml`.

| Scope | Repo | Folder |
|---|---|---|
| `proto` | `bfi-finance/bfi-protobuf` | `repos/bfi-protobuf` |
| `be` | `bfi-finance/bravo-backoffice-service` | `repos/bravo-backoffice-service` |
| `fe` | `bfi-finance/bravo-backoffice-web-ui` | `repos/bravo-backoffice-web-ui` |
| `qa` | `bfi-finance/automation-monorepo` | `repos/automation-monorepo` |

## sync-master.sh

```bash
scripts/sync-master.sh [scopes]
```

Brings each selected repo to a fresh local `master`. Per repo, in this order:

1. Not cloned: `skip`.
2. Uncommitted changes (staged, unstaged or untracked): `skip`, with the count and the current branch.
3. `git fetch origin`. A failure is a `FAIL`.
4. No `origin/master`: `FAIL`. No local `master`: `skip` (it never creates branches).
5. Switches to `master` and fast-forwards it to `origin/master`.
6. Prints `ok    <scope> (<path>): master @ <sha>, ahead A, behind B (was on <branch>)`.

A local `master` with its own commits can't be fast-forwarded and is reported as `FAIL ... Local master has its own commits: sort it out by hand.` The script never merges, rebases, resets, stashes or pushes. FE `gwt` worktrees outside `repos/` are left alone.

**Exit code:** 0 when every repo is `ok`, 1 when any repo was skipped or failed.

## start-branch.sh

```bash
scripts/start-branch.sh <KEY> <slug> [type] [scopes]
```

| Argument | Rule | Default |
|---|---|---|
| `KEY` | Jira key like `DMTM-1234`; combined keys like `DMTM-5833-5836` are fine | required |
| `slug` | lowercase kebab-case, e.g. `calc-simulation`; 2-5 words is the convention (other counts only warn) | required |
| `type` | `feat`, `fix`, `chore` or `hotfix` | `feat` |
| `scopes` | see [Scopes](#scopes) | `all` |

With exactly three arguments, the third may be a scope list instead of a type: `start-branch.sh DMTM-1234 calc-simulation fe,be` keeps `feat`. The branch name is `branch_pattern` from `workspace.yaml` (`{type}/{KEY}/{slug}`); the script refuses `master`, `main` and `uat` and any name git rejects.

It works in three passes, so a problem never leaves repos half switched:

1. **Preflight, all repos.** Cloned? Clean? Is the branch already checked out in another worktree? Any `stop` line ends the run with `error: nothing changed: fix the repos above and run again`.
2. **Fetch and clash check, all repos.** `git fetch --prune origin` (a branch deleted on GitHub no longer counts). A plain `<type>/<KEY>` branch, local or remote, blocks `<type>/<KEY>/<slug>` (git can't have both). Any clash ends the run with `error: nothing changed: fix the clashes above and run again`.
3. **Switch, per repo.** One of:
   - `switched to existing local branch`
   - `switched to existing origin/<branch> (tracking)`
   - `created from origin/master @ <sha> (behind origin/master: N)`

It ends with `done. Nothing was pushed.` If a repo fails in pass 3, the others are already on the branch: `error: some repos failed; the others are already on <branch>`. Fix that repo and run again; finished repos just switch.

**In place, not `gwt`.** Story branches live in the main clones in `repos/`. If the branch is checked out in a FE `gwt` worktree (for example `~/Development/backoffice-worktrees/<KEY>`), the script stops and names that path. It never removes worktrees.

**Exit code:** 0 on success, 1 on wrong usage, any `stop` or any `FAIL`.

## env.sh

```bash
scripts/env.sh fe|be|qa [env] [--dry-run]
scripts/env.sh check [fe|be|qa|all] [env]
```

```
dimasbfi/backoffice-workspace-config  --mani sync-->  repos/backoffice-config/
                                                     |
                                 scripts/env.sh <fe|be|qa> [env, default sit]
        +--------------------------------------------+-----------------------------------+
        v                                            v                                   v
FE .env.yarn (merge)            BE .env + secret/auth_pubkey.pem          QA: its own `npm run qa:config
                                + google_application_credentials.json        -- materialize --env SIT`
```

### Envs

- **SIT is the default.** `env.sh fe`, `env.sh fe sit` and `env.sh fe SIT` are the same (case doesn't matter).
- fe and be accept any env that has a folder in the config repo (`fe/<env>/`, `be/<env>/`), for example `uat` or `dev`. If it doesn't exist, the error lists the envs that do.
- qa accepts only `local`, `sit` or `uat` (the envs QA's own tool knows).
- An env must be a simple name (`a-z`, `0-9`, `_`, `-`).
- The first output line says which env was used, e.g. `env   fe: sit (default)`.

### fe

Merges `<config>/fe/<env>/env.yarn` into `repos/bravo-backoffice-web-ui/.env.yarn`. If `.env.yarn` is absent, it starts from `.env.yarn.sample`.

| Key in the config file | Result |
|---|---|
| personal key with a value in your file (`GH_PACKAGE_READ_TOKEN`, `FIGMA_API_KEY`, `VITE_PORT`, `VITE_MOCK_API`, plus `ENV_KEEP_KEYS`) | `kept` |
| empty in the config, set in your file | `kept` |
| anything else already in your file | `updated` |
| not in your file yet | `added` at the end |

Lines that aren't in the config file stay as they are. Nothing is deleted. If `GH_PACKAGE_READ_TOKEN` is empty or still the sample placeholder, it prints a `todo` line: put your own GitHub token there (needed for `yarn install`).

### be

In `repos/bravo-backoffice-service`:

1. `.env` is created from `.env.example` if absent; names new in `.env.example` are added.
2. `<config>/be/<env>/secrets.enc.env` is decrypted with `sops -d` and merged into `.env` like FE (without the FE personal keys; `ENV_KEEP_KEYS` still applies). Without that file, `.env` gets the `.env.example` names only (a `note` says so).
3. Credential files from `<config>/be/<env>/` are copied:

| Config file | Written to |
|---|---|
| `auth_pubkey.pem` | `secret/auth_pubkey.pem` |
| `google_application_credentials.json` or `google_application_credentials.enc.json` (decrypted) | `google_application_credentials.json` |

- Having **both** credential variants is an error and nothing changes.
- An unknown file in `be/<env>/` is not copied; a warning names it (add it to `BE_FILES` in `scripts/env.sh`).
- A file named `.enc` that isn't SOPS-encrypted is copied as is, with a warning to tell the config repo owner.
- Decrypting needs `sops`, `age`, your age private key (`SOPS_AGE_KEY_FILE`, or `~/Library/Application Support/sops/age/keys.txt`) and your public key in the config repo's `.sops.yaml`.

### qa

Copies nothing from the backoffice config repo. It runs QA's own tool in `repos/automation-monorepo`:

```bash
npm run qa:config -- materialize --env <LOCAL|SIT|UAT>
```

It needs `AUTOMATION_CONFIG_REPO` and `SOPS_AGE_KEY_FILE` (warnings if unset) and a `qa:config` script in QA's `package.json`. See QA's `docs/config-and-secret-management.md`. With `--dry-run` it only prints the command.

### check

```bash
scripts/env.sh check                 # all scopes, sit
scripts/env.sh check be              # one scope
scripts/env.sh check uat             # a lone env name means all scopes on that env
scripts/env.sh check fe uat
```

Prints `ok`, `miss`, `warn` and `note` lines with **names only, never values**:

- fe: config checkout, `.env.yarn`, keys missing compared with `.env.yarn.sample`, `GH_PACKAGE_READ_TOKEN` unset or still the sample value, file permission.
- be: `.env`, keys missing compared with `.env.example`, secret keys that are empty, credential files, permissions.
- qa: the materialized `env.<env>.json` and `db.<env>.json` by name; other files are optional (mobile/integration suites). It does not run QA's own validation; it prints the command for it.

**Exit code:** 0 when nothing is `miss`, 1 otherwise.

### Writing and backups

- Before the **first** write it checks every destination with `git check-ignore` and decrypts everything. A tracked or un-ignored destination, or a decrypt error, stops the run with nothing changed.
- Files are created with `umask 077` and set to `chmod 600` before new values go in.
- Before a file changes, the old one is backed up to `ENV_BACKUP_DIR` (default `~/.local/state/backoffice-workspace/env-backups/`) as `<time>__<file>`, then `.1`, `.2`, ... (a name is never reused). The folder must be an absolute path outside every git repo, because backups hold secrets.
- `--dry-run` (`-n`) prints `would` lines and `dry run: nothing is written`.
- Unchanged files print `same` and are not rewritten.

### Exit codes

| Code | Meaning |
|---|---|
| 0 | done (or `check` found nothing missing) |
| 1 | wrong usage, a refusal, a decrypt error, or `check` found something missing |
| 2 | the config checkout is missing; nothing changed |

## graph.sh

```bash
scripts/graph.sh
```

Refreshes each repo's own graphify graph in `repos/<name>/graphify-out/` (AST only, no API cost). It needs `graphify` (`uv tool install graphifyy`).

- Scopes with `graph: false` in `workspace.yaml` are skipped (`proto`: agents read the `.proto` files directly).
- Repos that aren't cloned are skipped.
- It adds `graphify-out/` to the repo's `.git/info/exclude` when git doesn't ignore it yet, so graphs can't be committed.
- A repo without a graph prints `new   <path>: no graph yet. Open Claude Code in that folder and run: /graphify .` Build it once that way; later runs update it.
- It never builds a graph at the workspace root.

## mani tasks

Defined in `mani.yaml`. Select repos with `--all`, `--tags be,fe` or `--projects <name>`.

| Task | Does |
|---|---|
| `mani sync` | clones every project that isn't cloned yet (existing folders are skipped) |
| `mani run status --all` | first `git status -sb` line and changed-file count per repo |
| `mani run pull --all` | `git pull --ff-only` on the current branch (to reset to master use `sync-master.sh`) |
| `mani run branch --tags be,fe BRANCH=<name>` | switches to or creates a branch in place from the current commit; for story branches use `start-branch.sh` |
| `mani run graph` | `graphify update .` per repo; prefer `scripts/graph.sh`, and never `--all` (that would include the config repo) |

## hub.mjs

`npm run hub` runs `node scripts/hub.mjs`. It needs Node.js 18 or newer and no packages. It only calls the scripts above (and `claude` for Ship story and Trace feature), so it adds no behaviour of its own except `status`.

- **Menu and direct commands:** see the [README](../README.md#the-hub-menu-npm-run-hub).
- **`status`** is read-only and doesn't fetch. Per repo: scope, repo, branch, local changes, and position against its upstream: `up to date`, `ahead N, behind M`, `no upstream`, or `not cloned` (with `run: mani sync`). Then `env config: present|missing (<path>)`, honouring `BACKOFFICE_CONFIG_DIR`.
- **Reading `workspace.yaml`:** a small built-in reader takes `scopes.<name>.repo` and `.path` only. It expects the current layout (scope names indented two spaces, keys four).
- **Without `claude`:** Ship story and Trace feature print ``Claude Code (`claude`) was not found on PATH. Start it yourself from the workspace root:`` and the exact command, then exit 127.
- **Piped input:** numbered lists and one answer per line; end of input exits 0.
- **Colours:** off when the output isn't a terminal or `NO_COLOR` is set.
