#!/usr/bin/env bash
# Local env config for FE, BE and QA, from the private config repo (run from anywhere).
#
#   scripts/env.sh fe [env]            merge <config>/fe/<env>/env.yarn into FE .env.yarn
#   scripts/env.sh be [env]            .env from .env.example + <config>/be/<env>/secrets.enc.env (sops),
#                                      plus credential files from <config>/be/<env>/
#   scripts/env.sh qa [env]            run QA's own `npm run qa:config -- materialize --env <ENV>`
#   scripts/env.sh check [scope] [env] list missing files and keys (names only); scope fe|be|qa|all (default all)
#   env defaults to sit (the team's daily env) and is case-insensitive; other envs are overrides, e.g.
#   `scripts/env.sh fe uat`. `scripts/env.sh fe` = `scripts/env.sh fe sit` = `... fe SIT`.
#   fe/be accept any env that has a folder in the config repo (uat, dev, ...); qa accepts only
#   local, sit or uat (the envs QA's own qa:config tool knows).
#   add -n / --dry-run to fe|be|qa to see what would change without writing anything.
#
# Config checkout (private repo; for the proof of concept it is the owner's personal repo, later it may
# move to the bfi-finance org: then only the BACKOFFICE_CONFIG_REPO default below changes):
#   BACKOFFICE_CONFIG_DIR   default <workspace>/repos/backoffice-config
#   BACKOFFICE_CONFIG_REPO  default dimasbfi/backoffice-workspace-config (GitHub owner/name)
#   ENV_BACKUP_DIR          default ~/.local/state/backoffice-workspace/env-backups; must be outside every
#                           git repo (refused otherwise)
#   ENV_KEEP_KEYS           extra key names never overwritten when they already have a value
#
# Safety: checks every destination with git check-ignore and prepares (decrypts) everything before
# the first write, chmod 600 before writing, backs up a file (unique name) before changing it,
# never deletes lines, never prints values.
set -u
. "$(dirname "$0")/lib.sh"
umask 077

CONFIG_DIR="${BACKOFFICE_CONFIG_DIR:-$WS_ROOT/repos/backoffice-config}"
CONFIG_REPO="${BACKOFFICE_CONFIG_REPO:-dimasbfi/backoffice-workspace-config}"   # personal PoC repo; later bfi-finance
BACKUP_DIR="${ENV_BACKUP_DIR:-$HOME/.local/state/backoffice-workspace/env-backups}"
FE_KEEP="GH_PACKAGE_READ_TOKEN FIGMA_API_KEY VITE_PORT VITE_MOCK_API"   # personal: keep the developer's value
BE_FILES="auth_pubkey.pem|secret/auth_pubkey.pem
google_application_credentials.json|google_application_credentials.json
google_application_credentials.enc.json|google_application_credentials.json"
DRY_RUN=0
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bo-env.XXXXXX")" || die "mktemp failed"
trap 'rm -rf "$TMP"' EXIT

usage() { print_header "$0"; }

# ---------- helpers -----------------------------------------------------------------------------

need_config() {
  [ -d "$CONFIG_DIR" ] && return 0
  echo "config checkout missing at $CONFIG_DIR: run \`git clone git@github.com:$CONFIG_REPO.git $CONFIG_DIR\` (or \`mani sync\`) once that private repo exists and you have access; nothing was changed." >&2
  exit 2
}

# ensure_ignored <repo_dir> <relpath> [what_changed]: refuse unless git ignores it (tracked files never
# match). Callers check every destination before their first write, so the default message is true.
ensure_ignored() {
  git -C "$1" check-ignore -q -- "$2" \
    || die "refusing to write $2 in $1: git does not ignore it. ${3:-Nothing was changed.}"
}

# check_backup_dir: the backup folder must be outside every git repo (backups hold secrets)
check_backup_dir() {
  local d="$BACKUP_DIR" top
  case "$d" in /*) ;; *) die "ENV_BACKUP_DIR must be an absolute path (got '$d'). Nothing was changed." ;; esac
  while [ ! -d "$d" ]; do d="$(dirname "$d")"; done
  if top="$(git -C "$d" rev-parse --show-toplevel 2>/dev/null)"; then
    die "backup folder $BACKUP_DIR is inside the git repo $top; backups hold secrets, so pick a folder outside every repo (ENV_BACKUP_DIR). Nothing was changed."
  fi
}

perm_of() { stat -f %Lp "$1" 2>/dev/null || stat -c %a "$1" 2>/dev/null; }

# env_keys <file>: key names, one per line (comments, blanks and sops_* metadata skipped)
env_keys() {
  [ -f "$1" ] || return 0
  sed -n 's/^[[:space:]]*\(export[[:space:]]\{1,\}\)\{0,1\}\([A-Za-z_][A-Za-z0-9_]*\)[[:space:]]*=.*/\2/p' "$1" \
    | grep -v '^sops_' | sort -u
}

# missing_keys <wanted_file> <have_file>: names in wanted, absent from have
missing_keys() { comm -23 <(env_keys "$1") <(env_keys "$2"); }

# empty_keys <names_file_source> <target>: names (from source) whose value in target is empty
empty_keys() {
  awk -v names="$1" 'FILENAME==names { if ($0 != "") want[$0]=1; next }
       { line=$0; sub(/^[ \t]*export[ \t]+/, "", line)
         if (match(line, /^[A-Za-z_][A-Za-z0-9_]*[ \t]*=/)) {
           k=substr(line, 1, RLENGTH); sub(/[ \t]*=$/, "", k); v=substr(line, RLENGTH+1)
           gsub(/^[ \t"'"'"']+|[ \t"'"'"']+$/, "", v)
           if ((k in want) && v == "") print k } }' "$1" "$2" | sort -u
}

# same_value_keys <a> <b> <names...>: names whose value is identical in a and b (values never printed)
same_value_keys() {
  local a="$1" b="$2"; shift 2
  awk -v names=" $* " -v fa="$a" '
    function kv(line) { sub(/^[ \t]*export[ \t]+/, "", line)
      if (match(line, /^[A-Za-z_][A-Za-z0-9_]*[ \t]*=/)) { K=substr(line, 1, RLENGTH); sub(/[ \t]*=$/, "", K); V=substr(line, RLENGTH+1); return 1 } return 0 }
    kv($0) && index(names, " " K " ") { if (FILENAME==fa) a[K]=V; else if ((K in a) && a[K]==V && V!="") print K }' "$a" "$b" | sort -u
}

# merge_env <mode> <source> <target_in> <out> <report> <keep_keys>
#   mode add:    append keys missing from target, change nothing else
#   mode update: also replace existing keys with the source line, except keep_keys that have a value
#                and keys whose source value is empty while the target has one
#   Every target line that is not replaced is kept as is (personal lines are never deleted).
merge_env() {
  awk -v mode="$1" -v keep=" $6 " -v rep="$5" -v srcf="$2" '
    function kv(line) { sub(/^[ \t]*export[ \t]+/, "", line)
      if (match(line, /^[A-Za-z_][A-Za-z0-9_]*[ \t]*=/)) { K=substr(line, 1, RLENGTH); sub(/[ \t]*=$/, "", K)
        V=substr(line, RLENGTH+1); gsub(/^[ \t"'"'"']+|[ \t"'"'"']+$/, "", V); return (K !~ /^sops_/) } return 0 }
    FILENAME==srcf { if (kv($0)) { if (!(K in src)) order[++n]=K; src[K]=$0; sval[K]=V } next }
    {
      if (kv($0) && (K in src)) {
        seen[K]=1
        if (mode=="update" && $0 != src[K]) {
          if (index(keep, " " K " ") && V != "")      { print "kept     " K " (personal value)" > rep }
          else if (sval[K]=="" && V != "")             { print "kept     " K " (empty in config)" > rep }
          else                                         { print src[K]; print "updated  " K > rep; next }
        }
      }
      print
    }
    END { for (i=1; i<=n; i++) { k=order[i]; if (!(k in seen)) { print src[k]; print "added    " k > rep } } }
  ' "$2" "$3" > "$4"
  touch "$5"
}

# install_file <scope> <repo_dir> <relpath> <new_content_file>: backup + write + chmod 600
install_file() {
  local scope="$1" repo="$2" rel="$3" new="$4" target="$2/$3" bdir bfile base n
  ensure_ignored "$repo" "$rel" "$rel was not changed."
  if [ -f "$target" ] && cmp -s "$new" "$target"; then
    echo "same  $scope: $rel unchanged"
    [ $DRY_RUN -eq 1 ] || chmod 600 "$target"
    return 0
  fi
  if [ $DRY_RUN -eq 1 ]; then
    if [ -f "$target" ]; then echo "would $scope: update $rel"; else echo "would $scope: create $rel"; fi
    return 0
  fi
  if [ -f "$target" ]; then
    # visible name: <time>__<path with / as _>[.N], e.g. 20261215-094013__.env.yarn. Never reused:
    # noclobber (set -C) claims the name atomically; a taken name gets .1, .2, ...
    bdir="$BACKUP_DIR/$scope"; base="$bdir/$(date +%Y%m%d-%H%M%S)__$(echo "$rel" | tr '/' '_')"
    mkdir -p "$bdir" && chmod 700 "$BACKUP_DIR" "$bdir" || die "cannot create backup folder $bdir; $rel was not changed"
    bfile="$base"; n=0
    until ( set -C; : > "$bfile" ) 2>/dev/null; do
      n=$((n+1)); bfile="$base.$n"
      [ $n -lt 1000 ] || die "no free backup name for $rel in $bdir; $rel was not changed"
    done
    { chmod 600 "$bfile" && cat "$target" > "$bfile"; } || die "backup of $rel failed; $rel was not changed"
    echo "backup $scope: $rel -> $bfile"
  fi
  mkdir -p "$(dirname "$target")" || die "cannot create the folder for $rel"
  # chmod before writing: an existing 644 file never holds the new values; a new file is 600 (umask 077)
  if [ -f "$target" ]; then chmod 600 "$target" || die "chmod 600 $rel failed; $rel was not changed"; fi
  cat "$new" > "$target" && chmod 600 "$target" || die "writing $rel failed"
  echo "wrote $scope: $rel (600)"
}

# sops_kind <file>: dotenv | json | yaml | plain
sops_kind() {
  if grep -Eq '^sops_(version|mac)=' "$1"; then echo dotenv
  elif grep -Eq '"sops"[[:space:]]*:' "$1" && grep -q '"mac"' "$1"; then echo json
  elif grep -Eq '^sops:[[:space:]]*$' "$1"; then echo yaml
  else echo plain; fi
}

# plain_copy <src> <out>: decrypt with sops when needed, else copy (warn when a .enc file is plaintext)
plain_copy() {
  local src="$1" out="$2" kind err
  kind="$(sops_kind "$src")"
  if [ "$kind" = "plain" ]; then
    case "$src" in *.enc.*) warn "$(basename "$src") is named .enc but is not SOPS-encrypted: ask the config repo owner to encrypt it (sops -e -i)";; esac
    cp "$src" "$out"; return 0
  fi
  command -v sops >/dev/null || die "$(basename "$src") is SOPS-encrypted and sops is not installed: brew install sops age"
  # sops picks the format from the extension: .env -> dotenv, .json -> json, .pem -> binary
  if ! err="$(sops -d "$src" 2>&1 >"$out")"; then
    rm -f "$out"
    die "cannot decrypt $(basename "$src"): it needs your age private key (SOPS_AGE_KEY_FILE, or ~/Library/Application Support/sops/age/keys.txt) and your public key in the config repo's .sops.yaml (ask its owner). sops: $(echo "$err" | head -1)"
  fi
}

show_report() {
  local scope="$1" rep="$2"
  [ -s "$rep" ] && sed "s/^/      $scope: /" "$rep"
  return 0
}

# ---------- fe / be / qa ------------------------------------------------------------------------

do_fe() {
  local env="$1" dir rel=".env.yarn" src cur sample placeholder
  need_config
  dir="$(scope_dir fe)" || exit 1; [ -d "$dir" ] || die "FE repo not cloned at $dir (run: mani sync)"
  src="$CONFIG_DIR/fe/$env/env.yarn"
  [ -f "$src" ] || die "missing $src in the config checkout (envs there: $(ls "$CONFIG_DIR/fe" 2>/dev/null | tr '\n' ' '))"
  ensure_ignored "$dir" "$rel"
  cur="$TMP/fe.cur"; : > "$cur"
  if [ -f "$dir/$rel" ]; then cat "$dir/$rel" > "$cur"
  elif [ -f "$dir/.env.yarn.sample" ]; then
    merge_env add "$dir/.env.yarn.sample" "$cur" "$TMP/fe.seed" "$TMP/fe.seed.rep" ""; cat "$TMP/fe.seed" > "$cur"
    echo "note  fe: $rel absent, starting from .env.yarn.sample"
  fi
  merge_env update "$src" "$cur" "$TMP/fe.new" "$TMP/fe.rep" "$FE_KEEP ${ENV_KEEP_KEYS:-}"
  # The GH token placeholder from .env.yarn.sample (e.g. ghp_xxx) is not a personal value: same test
  # as `check fe` (same_value_keys), used for the report line and the todo below.
  sample="$dir/.env.yarn.sample"; [ -f "$sample" ] || sample=/dev/null
  placeholder="$(same_value_keys "$sample" "$TMP/fe.new" GH_PACKAGE_READ_TOKEN)"
  [ -z "$placeholder" ] || sed -i.bak 's/^kept     GH_PACKAGE_READ_TOKEN (personal value)$/kept     GH_PACKAGE_READ_TOKEN (still the .env.yarn.sample placeholder)/' "$TMP/fe.rep"
  show_report fe "$TMP/fe.rep"
  install_file fe "$dir" "$rel" "$TMP/fe.new"
  if [ -n "$(echo GH_PACKAGE_READ_TOKEN | empty_keys /dev/stdin "$TMP/fe.new")" ] \
     || ! grep -q '^GH_PACKAGE_READ_TOKEN=' "$TMP/fe.new" \
     || [ -n "$placeholder" ]; then
    echo "todo  fe: set your own GH_PACKAGE_READ_TOKEN in $rel (empty or still the sample placeholder; needed for yarn install)"
  fi
}

do_be() {
  local env="$1" dir cur src name dest known line f cfg plan="" dests="" n=0 i
  need_config
  dir="$(scope_dir be)" || exit 1; [ -d "$dir" ] || die "BE repo not cloned at $dir (run: mani sync)"
  cfg="$CONFIG_DIR/be/$env"
  [ -d "$cfg" ] || die "missing $cfg in the config checkout (envs there: $(ls "$CONFIG_DIR/be" 2>/dev/null | tr '\n' ' '))"
  [ -f "$dir/.env.example" ] || die "BE .env.example not found in $dir"

  # --- phase 1: plan, and check every destination before any write ----------------------------
  for f in "$cfg"/* "$cfg"/.[!.]*; do
    [ -f "$f" ] || continue
    name="$(basename "$f")"
    case "$name" in secrets.enc.env|README*|.gitkeep|.DS_Store) continue ;; esac
    dest=""
    while IFS='|' read -r known line; do [ "$known" = "$name" ] && dest="$line"; done <<MAP
$BE_FILES
MAP
    if [ -z "$dest" ]; then warn "be: not copied: unknown file $name (add a mapping to BE_FILES in scripts/env.sh)"; continue; fi
    case " $dests " in *" $dest "*)
      die "config be/$env has two files for $dest (e.g. google_application_credentials.json and .enc.json): ask the config repo owner to keep one. Nothing was changed." ;;
    esac
    dests="$dests $dest"; plan="$plan$name|$dest
"
  done
  ensure_ignored "$dir" ".env"
  for dest in $dests; do ensure_ignored "$dir" "$dest"; done

  # --- phase 2: prepare everything in $TMP (decrypt) before any write -------------------------
  cur="$TMP/be.cur"; : > "$cur"
  [ -f "$dir/.env" ] && cat "$dir/.env" > "$cur" || echo "note  be: .env absent, starting from .env.example"
  merge_env add "$dir/.env.example" "$cur" "$TMP/be.base" "$TMP/be.base.rep" ""
  src="$cfg/secrets.enc.env"
  if [ -f "$src" ]; then
    plain_copy "$src" "$TMP/be.secrets"   # warns once when the file is plaintext
    merge_env update "$TMP/be.secrets" "$TMP/be.base" "$TMP/be.new" "$TMP/be.rep" "${ENV_KEEP_KEYS:-}"
    rm -f "$TMP/be.secrets"
  else
    echo "note  be: no be/$env/secrets.enc.env in the config checkout; .env gets .env.example names only"
    cp "$TMP/be.base" "$TMP/be.new"; : > "$TMP/be.rep"
  fi
  while IFS='|' read -r name dest; do
    [ -n "$name" ] || continue
    n=$((n+1)); plain_copy "$cfg/$name" "$TMP/be.file.$n"
  done <<PLAN
$plan
PLAN

  # --- phase 3: write -------------------------------------------------------------------------
  [ -s "$TMP/be.base.rep" ] && echo "      be: $(wc -l < "$TMP/be.base.rep" | tr -d ' ') name(s) added from .env.example"
  show_report be "$TMP/be.rep"
  install_file be "$dir" ".env" "$TMP/be.new"
  i=0
  while IFS='|' read -r name dest; do
    [ -n "$name" ] || continue
    i=$((i+1)); install_file be "$dir" "$dest" "$TMP/be.file.$i"; rm -f "$TMP/be.file.$i"
  done <<PLAN
$plan
PLAN
}

do_qa() {
  local env dir
  env="$(upper "$1")"
  case "$env" in LOCAL|SIT|UAT) ;; *) die "QA env must be local, sit or uat (got '$1')" ;; esac
  dir="$(scope_dir qa)" || exit 1; [ -d "$dir" ] || die "QA repo not cloned at $dir (run: mani sync)"
  grep -q '"qa:config"[[:space:]]*:' "$dir/package.json" 2>/dev/null \
    || die "automation-monorepo has no qa:config script in package.json; follow QA's docs/config-and-secret-management.md"
  echo "note  qa: uses QA's own automation-config (owned by QA). Nothing is copied from the backoffice config repo."
  [ -n "${AUTOMATION_CONFIG_REPO:-}" ] || warn "qa: AUTOMATION_CONFIG_REPO is not set (see QA's docs/config-and-secret-management.md)"
  [ -n "${SOPS_AGE_KEY_FILE:-}" ] || warn "qa: SOPS_AGE_KEY_FILE is not set (see QA's docs/config-and-secret-management.md)"
  if [ $DRY_RUN -eq 1 ]; then echo "would qa: (cd $dir && npm run qa:config -- materialize --env $env)"; return 0; fi
  echo "run   qa: npm run qa:config -- materialize --env $env"
  (cd "$dir" && npm run qa:config -- materialize --env "$env")
}

# ---------- check -------------------------------------------------------------------------------

MISS=0
miss() { echo "miss  $1"; MISS=1; }
okay() { echo "ok    $1"; }

check_perm() { local p; p="$(perm_of "$2")"; [ "$p" = "600" ] || echo "warn  $1: permission is $p, expected 600 (chmod 600)"; }

check_fe() {
  local env="$1" dir t s k
  dir="$(scope_dir fe)" || exit 1; t="$dir/.env.yarn"
  [ -d "$dir" ] || { miss "fe: repo not cloned at $dir"; return; }
  if [ ! -f "$t" ]; then miss "fe: .env.yarn (run: scripts/env.sh fe $env)"; else
    okay "fe: .env.yarn present"; check_perm fe "$t"
    for k in $(echo GH_PACKAGE_READ_TOKEN | empty_keys /dev/stdin "$t"); do miss "fe: $k is empty"; done
    grep -q '^GH_PACKAGE_READ_TOKEN=' "$t" || miss "fe: GH_PACKAGE_READ_TOKEN not set"
    for k in $(same_value_keys "$dir/.env.yarn.sample" "$t" GH_PACKAGE_READ_TOKEN); do miss "fe: $k still has the sample value"; done
    for k in $(missing_keys "$dir/.env.yarn.sample" "$t"); do miss "fe: key $k (in .env.yarn.sample)"; done
  fi
  s="$CONFIG_DIR/fe/$env/env.yarn"
  if [ ! -d "$CONFIG_DIR" ]; then miss "fe: config checkout $CONFIG_DIR (clone $CONFIG_REPO)"
  elif [ ! -f "$s" ]; then miss "fe: config file fe/$env/env.yarn"
  else okay "fe: config fe/$env/env.yarn present"
    [ -f "$t" ] && for k in $(missing_keys "$s" "$t"); do miss "fe: key $k (in config fe/$env)"; done; fi
}

check_be() {
  local env="$1" dir t s k name dest known
  dir="$(scope_dir be)" || exit 1; t="$dir/.env"
  [ -d "$dir" ] || { miss "be: repo not cloned at $dir"; return; }
  if [ ! -f "$t" ]; then miss "be: .env (run: scripts/env.sh be $env)"; else
    okay "be: .env present"; check_perm be "$t"
    for k in $(missing_keys "$dir/.env.example" "$t"); do miss "be: key $k (in .env.example)"; done
  fi
  # docker-compose mounts these two files
  for dest in secret/auth_pubkey.pem google_application_credentials.json; do
    if [ -f "$dir/$dest" ]; then okay "be: $dest present"; check_perm be "$dir/$dest"; else miss "be: $dest"; fi
  done
  if [ ! -d "$CONFIG_DIR" ]; then miss "be: config checkout $CONFIG_DIR (clone $CONFIG_REPO)"; return; fi
  s="$CONFIG_DIR/be/$env/secrets.enc.env"
  if [ ! -f "$s" ]; then miss "be: config file be/$env/secrets.enc.env"; return; fi
  okay "be: config be/$env/secrets.enc.env present ($(sops_kind "$s" | sed 's/plain/PLAINTEXT, should be sops-encrypted/;s/dotenv/sops-encrypted/'))"
  # dotenv sops keeps key names readable, so this needs no decryption
  [ -f "$t" ] && for k in $(missing_keys "$s" "$t"); do miss "be: secret key $k (in config be/$env)"; done
  [ -f "$t" ] && for k in $(env_keys "$s" | empty_keys /dev/stdin "$t"); do miss "be: secret key $k is empty in .env"; done
}

check_qa() {
  local env lo dir cdir f
  env="$(upper "$1")"; lo="$(lower "$1")"
  dir="$(scope_dir qa)" || exit 1
  [ -d "$dir" ] || { miss "qa: repo not cloned at $dir"; return; }
  case "$env" in LOCAL|SIT|UAT) ;; *) miss "qa: env must be local, sit or uat (got '$1')"; return ;; esac
  if grep -q '"qa:config"[[:space:]]*:' "$dir/package.json" 2>/dev/null; then okay "qa: qa:config script present"; else miss "qa: qa:config script in package.json"; fi
  [ -n "${AUTOMATION_CONFIG_REPO:-}" ] && okay "qa: AUTOMATION_CONFIG_REPO set" || miss "qa: AUTOMATION_CONFIG_REPO env var"
  [ -n "${SOPS_AGE_KEY_FILE:-}" ] && okay "qa: SOPS_AGE_KEY_FILE set" || miss "qa: SOPS_AGE_KEY_FILE env var"
  # the files QA's materialize writes for this env (gitignored in automation-monorepo); names only
  cdir="$dir/packages/common-module/config"
  for f in "env.$lo.json" "db.$lo.json"; do
    if [ -f "$cdir/$f" ]; then okay "qa: materialized $f present"; check_perm qa "$cdir/$f"
    else miss "qa: materialized $f (run: scripts/env.sh qa $lo)"; fi
  done
  for f in "mobile.env.$lo.json" "integration.env.json"; do
    if [ -f "$cdir/$f" ]; then okay "qa: materialized $f present (optional)"
    else echo "note  qa: $f absent (optional: mobile/integration suites only)"; fi
  done
  echo "note  qa: this check looks at file names only and does not run QA's validation. To run it: (cd $(scope_path qa) && npm run qa:config -- validate --env $env)"
}

# ---------- main --------------------------------------------------------------------------------

args=()
for a in "$@"; do
  case "$a" in
    -n|--dry-run) DRY_RUN=1 ;;
    -h|--help) usage; exit 0 ;;
    *) args+=("$a") ;;
  esac
done
set -- ${args[@]+"${args[@]}"}   # each argument stays as is (no re-splitting or globbing)
[ $# -ge 1 ] || { usage >&2; exit 1; }

valid_env() { echo "$1" | grep -Eq '^[a-z0-9][a-z0-9_-]*$' || die "env must be a simple name like sit, uat or local (got '$1')"; }

DEFAULT_ENV="sit"   # the team works on SIT almost all the time; other envs are explicit overrides
cmd="$(lower "$1")"
case "$cmd" in
  fe|be|qa)
    [ $# -le 2 ] || die "usage: scripts/env.sh $cmd [env]   (env default $DEFAULT_ENV)"
    env="$(lower "${2:-$DEFAULT_ENV}")"; valid_env "$env"
    [ "$cmd" = qa ] || { need_config; check_backup_dir; }   # missing checkout: one line, exit 2, first
    [ $DRY_RUN -eq 1 ] && echo "dry run: nothing is written"
    echo "env   $cmd: $env$([ $# -lt 2 ] && echo " (default)")"
    "do_$cmd" "$env" ;;
  check)
    [ $# -le 3 ] || die "usage: scripts/env.sh check [fe|be|qa|all] [env]"
    scope="$(lower "${2:-all}")"; env="${3:-}"
    # `check sit` / `check uat`: a lone non-scope argument is the env
    case "$scope" in all|fe|be|qa) ;; *) [ -z "$env" ] && { env="$scope"; scope="all"; } ;; esac
    tag=""; [ -z "$env" ] && tag=" (default)"
    env="$(lower "${env:-$DEFAULT_ENV}")"; valid_env "$env"
    case "$scope" in all) scope="fe be qa" ;; fe|be|qa) ;; *) die "check scope must be fe, be, qa or all" ;; esac
    echo "env   check: $env$tag"
    for s in $scope; do "check_$s" "$env"; done
    exit $MISS ;;
  *) usage >&2; exit 1 ;;
esac
