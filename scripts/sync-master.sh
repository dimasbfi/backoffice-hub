#!/usr/bin/env bash
# Bring the selected repos back to an up-to-date master.
#
#   scripts/sync-master.sh [scopes]        scopes: all (default) | comma list of proto,be,fe,qa, no spaces
#                                          (an unknown or empty list exits 1 and touches nothing)
#
# Per repo (main clone in repos/<name> only; FE gwt worktrees elsewhere are left alone):
#   - skips it, with a message, when it has uncommitted changes (staged, unstaged or untracked)
#   - git fetch origin
#   - switches to the existing local master (never creates a branch)
#   - fast-forwards master to origin/master (same as pull --ff-only; never merges or rebases)
#   - reports ahead/behind of master vs origin/master
# Never pushes. Exit code 1 if any repo was skipped or failed.
set -u
. "$(dirname "$0")/lib.sh"

case "${1:-}" in -h|--help) print_header "$0"; exit 0 ;; esac
[ $# -le 1 ] || die "usage: scripts/sync-master.sh [scopes]"

if [ $# -eq 0 ]; then resolve_scopes all; else resolve_scopes "$1"; fi
scopes="$SCOPES"
problems=0

for s in $scopes; do
  dir="$(scope_dir "$s")" || exit 1
  name="$s ($(scope_path "$s"))"

  if [ ! -d "$dir/.git" ] && [ ! -f "$dir/.git" ]; then
    echo "skip  $name: not cloned (run: mani sync)"; problems=1; continue
  fi
  n="$(repo_dirty_count "$dir")"
  if [ "$n" != "0" ]; then
    cur="$(git -C "$dir" branch --show-current)"; [ -n "$cur" ] || cur="detached HEAD"
    echo "skip  $name: $n uncommitted change(s) on $cur. Commit or stash them, then run again."
    problems=1; continue
  fi
  if ! git -C "$dir" fetch --quiet origin; then
    echo "FAIL  $name: git fetch origin failed"; problems=1; continue
  fi
  if ! git -C "$dir" rev-parse --verify --quiet refs/remotes/origin/master >/dev/null; then
    echo "FAIL  $name: origin/master not found"; problems=1; continue
  fi
  if ! git -C "$dir" rev-parse --verify --quiet refs/heads/master >/dev/null; then
    echo "skip  $name: no local master branch (this script does not create branches)"; problems=1; continue
  fi

  from="$(git -C "$dir" branch --show-current)"
  if [ "$from" != "master" ]; then
    if ! out="$(git -C "$dir" switch --quiet master 2>&1)"; then
      echo "FAIL  $name: cannot switch to master: $(echo "$out" | head -1)"; problems=1; continue
    fi
  fi

  ff="ok"
  git -C "$dir" merge --ff-only --quiet origin/master >/dev/null 2>&1 || { ff="not fast-forwardable"; problems=1; }

  counts="$(git -C "$dir" rev-list --left-right --count master...origin/master)"
  ahead="$(echo "$counts" | awk '{print $1}')"
  behind="$(echo "$counts" | awk '{print $2}')"
  note=""
  [ -n "$from" ] && [ "$from" != "master" ] && note=" (was on $from)"
  if [ "$ff" = "ok" ]; then
    echo "ok    $name: master @ $(git -C "$dir" rev-parse --short HEAD), ahead $ahead, behind $behind$note"
  else
    echo "FAIL  $name: master $ff (ahead $ahead, behind $behind)$note. Local master has its own commits: sort it out by hand."
  fi
done

exit $problems
