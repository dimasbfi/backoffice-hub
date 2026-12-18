# Shared helpers for scripts/*.sh. Source it; do not run it.
# POSIX-friendly bash 3.2 (macOS default): no associative arrays, no ${var,,}, no mapfile.

WS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WS_YAML="$WS_ROOT/workspace.yaml"
ALL_SCOPES="proto be fe qa"

die()  { echo "error: $*" >&2; exit 1; }
warn() { echo "warn:  $*" >&2; }
lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
upper() { printf '%s' "$1" | tr '[:lower:]' '[:upper:]'; }

[ -f "$WS_YAML" ] || die "workspace.yaml not found at $WS_YAML"

# scope_path <scope>  ->  repos/<name> (relative to WS_ROOT), from workspace.yaml scopes.<scope>.path
scope_path() {
  awk -v want="$1" '
    /^scopes:/ {in_s=1; next}
    in_s && /^[^ #]/ {in_s=0}
    in_s && /^  [a-z_]+:[[:space:]]*(#.*)?$/ { cur=$1; sub(":", "", cur) }
    in_s && cur==want && /^    path:/ { print $2; exit }
  ' "$WS_YAML"
}

# companion_list  ->  "<name> <path> <with>" per entry of workspace.yaml companions:
# (repos synced together with a scope, never branched, graphed or edited)
companion_list() {
  awk '
    /^companions:/ {in_c=1; next}
    in_c && /^[^ #]/ {in_c=0}
    in_c && /^  [a-z0-9_-]+:[[:space:]]*(#.*)?$/ { if (n!="") print n, p, w; n=$1; sub(":", "", n); p=""; w="" }
    in_c && /^    path:/ { p=$2 }
    in_c && /^    with:/ { w=$2 }
    END { if (n!="") print n, p, w }
  ' "$WS_YAML"
}

# scope_dir <scope>  ->  absolute path of the scope's repo.
# Called as dir="$(scope_dir s)" its die only ends the subshell, so callers MUST add `|| exit 1`.
scope_dir() {
  local p; p="$(scope_path "$1")"
  [ -n "$p" ] || die "scope '$1' has no path in workspace.yaml"
  case "$p" in /*) echo "$p" ;; *) echo "$WS_ROOT/$p" ;; esac
}

# branch_pattern  ->  e.g. {type}/{KEY}/{slug}
branch_pattern() {
  sed -n 's/^branch_pattern:[[:space:]]*"\([^"]*\)".*/\1/p' "$WS_YAML" | head -1
}

# parse_scopes "fe,be" | "all" | "fe be"  ->  space-separated list in canonical order (proto be fe qa)
parse_scopes() {
  local raw want s out=""
  raw="$(echo "$*" | tr ',' ' ')"
  [ -n "$(echo "$raw" | tr -d ' ')" ] || raw="all"
  for s in $raw; do
    s="$(lower "$s")"
    case "$s" in
      all) want="$want $ALL_SCOPES" ;;
      proto|be|fe|qa) want="$want $s" ;;
      *) die "unknown scope '$s' (use proto, be, fe, qa or all)" ;;
    esac
  done
  for s in $ALL_SCOPES; do
    case " $want " in *" $s "*) out="$out $s" ;; esac
  done
  echo "$out" | sed 's/^ //'
}

# is_scope_list <word>  ->  0 if the word parses as a NON-EMPTY scope list
is_scope_list() {
  local s n=0
  for s in $(echo "$1" | tr ',' ' '); do
    case "$(lower "$s")" in all|proto|be|fe|qa) n=$((n+1)) ;; *) return 1 ;; esac
  done
  [ $n -gt 0 ]
}

# resolve_scopes <raw>  ->  sets SCOPES (canonical order). Runs in the CURRENT shell (not $(...)), so
# its die really stops the script: an unknown, empty or path-less scope always exits non-zero
# before anything is touched.
resolve_scopes() {
  local s bad=""
  for s in $(echo "$1" | tr ',' ' '); do
    case "$(lower "$s")" in all|proto|be|fe|qa) ;; *) bad="$bad $s" ;; esac
  done
  [ -z "$bad" ] || die "unknown scope(s):$bad (use proto, be, fe, qa or all, as a comma list without spaces)"
  is_scope_list "$1" || die "empty scope list '$1' (use proto, be, fe, qa or all)"
  SCOPES="$(parse_scopes "$1")" || exit 1
  [ -n "$SCOPES" ] || die "scope list '$1' resolved to nothing"
  for s in $SCOPES; do
    [ -n "$(scope_path "$s")" ] || die "scope '$s' has no path in workspace.yaml"
  done
}

# print_header <script>  ->  the leading comment block (after the shebang), without the "# "
print_header() { awk 'NR==1{next} /^#/{sub(/^# ?/, ""); print; next} {exit}' "$1"; }

# repo_dirty_count <dir>  ->  prints the number of uncommitted entries (staged, unstaged, untracked)
repo_dirty_count() {
  git -C "$1" status --porcelain 2>/dev/null | wc -l | tr -d ' '
}
