#!/usr/bin/env bash
# Bring the selected repos back to an up-to-date master.
#
#   scripts/sync-master.sh [list] [--no-companions]
#     list: all (default) | comma list of proto,be,fe,qa, no spaces
#           (an unknown or empty list exits 1 and touches nothing)
#     Companions (workspace.yaml `companions:`, e.g. knowledge-management with qa) are synced together with
#     their scope, and with all. --no-companions leaves them out; a companion's own name syncs just that one.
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

usage="usage: scripts/sync-master.sh [list] [--no-companions]"
with_companions=1; list=""
for a in "$@"; do
  case "$a" in
    -h|--help) print_header "$0"; exit 0 ;;
    --no-companions) with_companions=0 ;;
    -*) die "unknown option '$a' ($usage)" ;;
    *) [ -z "$list" ] || die "$usage"; list="$a" ;;
  esac
done

# Split the list: companion names go apart, the rest are scopes (validated before anything is touched).
companions="$(companion_list)"
comp_names=" $(echo "$companions" | awk '{print $1}' | tr '\n' ' ') "
scope_list=""; named=""
for item in $(echo "${list:-all}" | tr ',' ' '); do
  item="$(lower "$item")"
  case "$comp_names" in *" $item "*) named="$named $item" ;; *) scope_list="$scope_list,$item" ;; esac
done
scope_list="${scope_list#,}"
SCOPES=""
if [ -n "$scope_list" ]; then resolve_scopes "$scope_list"
elif [ -z "$named" ]; then resolve_scopes "${list:-all}"; fi

# Companions to sync: the ones named, plus (unless --no-companions) those whose scope is selected.
comp_sync=""
while read -r name path with; do
  [ -n "$name" ] || continue
  case " $named " in *" $name "*) comp_sync="$comp_sync $name|$path"; continue ;; esac
  if [ "$with_companions" = 1 ]; then
    case " $SCOPES " in *" $with "*) comp_sync="$comp_sync $name|$path" ;; esac
  fi
done <<EOF
$companions
EOF

problems=0

# sync_repo <label> <dir>: one repo to a fresh master; prints one ok/skip/FAIL line.
sync_repo() {
  local name="$1" dir="$2" n cur from out ff counts ahead behind note
  if [ ! -d "$dir/.git" ] && [ ! -f "$dir/.git" ]; then
    echo "skip  $name: not cloned (run: mani sync)"; problems=1; return
  fi
  n="$(repo_dirty_count "$dir")"
  if [ "$n" != "0" ]; then
    cur="$(git -C "$dir" branch --show-current)"; [ -n "$cur" ] || cur="detached HEAD"
    echo "skip  $name: $n uncommitted change(s) on $cur. Commit or stash them, then run again."
    problems=1; return
  fi
  if ! git -C "$dir" fetch --quiet origin; then
    echo "FAIL  $name: git fetch origin failed"; problems=1; return
  fi
  if ! git -C "$dir" rev-parse --verify --quiet refs/remotes/origin/master >/dev/null; then
    echo "FAIL  $name: origin/master not found"; problems=1; return
  fi
  if ! git -C "$dir" rev-parse --verify --quiet refs/heads/master >/dev/null; then
    echo "skip  $name: no local master branch (this script does not create branches)"; problems=1; return
  fi

  from="$(git -C "$dir" branch --show-current)"
  if [ "$from" != "master" ]; then
    if ! out="$(git -C "$dir" switch --quiet master 2>&1)"; then
      echo "FAIL  $name: cannot switch to master: $(echo "$out" | head -1)"; problems=1; return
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
}

for s in $SCOPES; do
  dir="$(scope_dir "$s")" || exit 1
  sync_repo "$s ($(scope_path "$s"))" "$dir"
done
for c in $comp_sync; do
  name="${c%%|*}"; path="${c#*|}"
  case "$path" in /*) dir="$path" ;; *) dir="$WS_ROOT/$path" ;; esac
  sync_repo "$name ($path)" "$dir"
done

exit $problems
