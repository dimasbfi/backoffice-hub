#!/usr/bin/env bash
# Create or switch to the story branch in every selected repo, with one name everywhere.
#
#   scripts/start-branch.sh <KEY> <slug> [type] [scopes]
#     KEY     Jira key, e.g. DMTM-1234 (combined keys like DMTM-5833-5836 are fine)
#     slug    2-5 lowercase kebab-case words from the ticket title, e.g. calc-simulation
#     type    feat (default) | fix | chore | hotfix
#     scopes  all (default: proto,be,fe,qa) | comma list without spaces, e.g. fe,be;
#             an unknown or empty list exits 1 before anything is touched
#   The name comes from branch_pattern in workspace.yaml, e.g. feat/DMTM-1234/calc-simulation.
#
# Steps:
#   1. Checks ALL selected repos (cloned, clean, branch not checked out in another worktree)
#      before touching any. One problem anywhere stops everything.
#   2. git fetch --prune origin in each (a deleted remote branch no longer counts), then checks
#      for ref clashes (a plain <type>/<KEY> branch blocks <type>/<KEY>/<slug>). A clash anywhere
#      stops everything.
#   3. Per repo: switch to the local branch if it exists, else track origin/<branch> if it
#      exists, else create it from origin/master with no upstream.
# Never pushes, never changes master.
set -u
. "$(dirname "$0")/lib.sh"

usage() { print_header "$0"; }
case "${1:-}" in -h|--help|"") usage; [ -n "${1:-}" ]; exit $? ;; esac
[ $# -ge 2 ] && [ $# -le 4 ] || { usage >&2; exit 1; }

key="$1"; slug="$2"; type="feat"; scope_arg="all"
if [ $# -ge 3 ]; then
  case "$3" in
    feat|fix|chore|hotfix) type="$3"; [ $# -eq 4 ] && scope_arg="$4" ;;
    *) if [ $# -eq 3 ] && is_scope_list "$3"; then scope_arg="$3"
       else die "type must be feat, fix, chore or hotfix (got '$3')"; fi ;;
  esac
fi

echo "$key" | grep -Eq '^[A-Z][A-Z0-9]*-[0-9]+(-[0-9]+)*$' \
  || die "KEY must look like DMTM-1234 (got '$key')"
echo "$slug" | grep -Eq '^[a-z0-9]+(-[a-z0-9]+)*$' \
  || die "slug must be lowercase kebab-case, e.g. calc-simulation (got '$slug')"
words="$(echo "$slug" | tr '-' '\n' | wc -l | tr -d ' ')"
{ [ "$words" -ge 2 ] && [ "$words" -le 5 ]; } || warn "slug has $words word(s); the convention is 2-5"

pattern="$(branch_pattern)"
[ -n "$pattern" ] || die "branch_pattern missing in workspace.yaml"
branch="$(echo "$pattern" | sed -e "s|{type}|$type|g" -e "s|{KEY}|$key|g" -e "s|{slug}|$slug|g")"
case "$branch" in *"{"*) die "branch_pattern '$pattern' has a placeholder this script does not fill" ;; esac
git check-ref-format --branch "$branch" >/dev/null 2>&1 || die "'$branch' is not a valid branch name"
case "$branch" in master|uat|main) die "refusing to use '$branch'" ;; esac

resolve_scopes "$scope_arg"; scopes="$SCOPES"
echo "branch: $branch"
echo "repos:  $scopes"

# --- 1. preflight: every repo, before touching any ---------------------------------------------
bad=0
for s in $scopes; do
  dir="$(scope_dir "$s")" || exit 1; name="$s ($(scope_path "$s"))"
  if [ ! -d "$dir/.git" ] && [ ! -f "$dir/.git" ]; then echo "stop  $name: not cloned (run: mani sync)"; bad=1; continue; fi
  n="$(repo_dirty_count "$dir")"
  [ "$n" = "0" ] || { echo "stop  $name: $n uncommitted change(s). Commit or stash them first."; bad=1; continue; }
  top="$(cd "$dir" && pwd -P)"
  other="$(git -C "$dir" worktree list --porcelain | awk -v b="branch refs/heads/$branch" -v me="$top" '
    /^worktree / {wt=substr($0, 10)} $0==b && wt!=me {print wt}')"
  [ -z "$other" ] || { echo "stop  $name: $branch is checked out in worktree $other. Work there, or remove that worktree."; bad=1; }
done
[ $bad -eq 0 ] || die "nothing changed: fix the repos above and run again"

# --- 2. fetch + ref clash check ------------------------------------------------------------------
plain="$type/$key"
for s in $scopes; do
  dir="$(scope_dir "$s")" || exit 1; name="$s ($(scope_path "$s"))"
  git -C "$dir" fetch --quiet --prune origin || { echo "stop  $name: git fetch origin failed"; bad=1; continue; }
  git -C "$dir" rev-parse --verify --quiet refs/remotes/origin/master >/dev/null \
    || { echo "stop  $name: origin/master not found"; bad=1; continue; }
  for ref in "refs/heads/$plain" "refs/remotes/origin/$plain"; do
    if git -C "$dir" rev-parse --verify --quiet "$ref" >/dev/null; then
      echo "stop  $name: '${ref#refs/}' exists, so git cannot also have '$branch' (ref clash). Rename or delete '$plain' first."
      bad=1
    fi
  done
done
[ $bad -eq 0 ] || die "nothing changed: fix the clashes above and run again"

# --- 3. switch / track / create -----------------------------------------------------------------
fail=0
for s in $scopes; do
  dir="$(scope_dir "$s")" || exit 1; name="$s ($(scope_path "$s"))"
  if git -C "$dir" rev-parse --verify --quiet "refs/heads/$branch" >/dev/null; then
    how="switched to existing local branch"
    out="$(git -C "$dir" switch --quiet "$branch" 2>&1)" || { echo "FAIL  $name: $(echo "$out" | head -1)"; fail=1; continue; }
  elif git -C "$dir" rev-parse --verify --quiet "refs/remotes/origin/$branch" >/dev/null; then
    how="switched to existing origin/$branch (tracking)"
    out="$(git -C "$dir" switch --quiet --track "origin/$branch" 2>&1)" || { echo "FAIL  $name: $(echo "$out" | head -1)"; fail=1; continue; }
  else
    how="created from origin/master @ $(git -C "$dir" rev-parse --short origin/master)"
    out="$(git -C "$dir" switch --quiet --no-track -c "$branch" origin/master 2>&1)" || { echo "FAIL  $name: $(echo "$out" | head -1)"; fail=1; continue; }
  fi
  behind="$(git -C "$dir" rev-list --count HEAD..origin/master)"
  echo "ok    $name: $how (behind origin/master: $behind)"
done

[ $fail -eq 0 ] || die "some repos failed; the others are already on $branch"
echo "done. Nothing was pushed."
