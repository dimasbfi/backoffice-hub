#!/usr/bin/env bash
# Refresh each repo's own graphify graph (repos/<name>/graphify-out/).
#
#   scripts/graph.sh [scopes]        scopes: all (default) | comma list of proto,be,fe,qa, no spaces
#
# - Scopes with `graph: false` in workspace.yaml are skipped (bfi-protobuf: read .proto directly).
# - Never builds a graph at the workspace root.
# - Makes sure graphify-out/ is git-ignored in each repo (locally, via .git/info/exclude) so it can't be committed.
set -uo pipefail
cd "$(dirname "$0")/.."
. scripts/lib.sh

case "${1:-}" in -h|--help) print_header "$0"; exit 0 ;; esac
[ $# -le 1 ] || die "usage: scripts/graph.sh [scopes]"
resolve_scopes "${1:-all}"

command -v graphify >/dev/null || { echo "graphify not found: uv tool install graphifyy"; exit 1; }

# "<scope> <path> <graph>" per scope, from workspace.yaml (scopes are 2-space indented, keys 4-space)
scopes=$(awk '
  /^scopes:/ {in_s=1; next}
  in_s && /^[^ #]/ {in_s=0}
  in_s && /^  [a-z_]+:[[:space:]]*$/ { if (p!="") print n, p, g; n=$1; sub(/:.*/, "", n); p=""; g="true" }
  in_s && /^    path:/  { p=$2 }
  in_s && /^    graph:/ { g=$2 }
  END { if (p!="") print n, p, g }
' workspace.yaml)

while read -r name path graph; do
  [ -n "$path" ] || continue
  case " $SCOPES " in *" $name "*) ;; *) continue ;; esac
  if [ "$graph" = "false" ]; then echo "skip  $path (graph: false)"; continue; fi
  [ -d "$path" ] || { echo "skip  $path (not cloned)"; continue; }

  if ! git -C "$path" check-ignore -q graphify-out/; then
    exclude="$(git -C "$path" rev-parse --git-common-dir)/info/exclude"
    mkdir -p "$(dirname "$exclude")" && echo "graphify-out/" >> "$exclude"
    echo "note  $path: added graphify-out/ to .git/info/exclude"
  fi

  if [ -f "$path/graphify-out/graph.json" ]; then
    (cd "$path" && graphify update . >/dev/null 2>&1) && echo "ok    $path" || echo "FAIL  $path"
  else
    echo "new   $path: no graph yet. Open Claude Code in that folder and run: /graphify ."
  fi
done <<< "$scopes"
