#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2088  # globals are used by the scripts that source this; "~/" is display text
# Holy Wood user-file engine: shared by installer/deploy.sh, installer/rollback.sh, install.sh,
# update.sh, uninstall.sh and doctor.sh.
# Sourced, never executed. Requires bash >= 5, coreutils, findutils.
#
# Model: every managed file has three versions —
#   R  the file in this repo        L  the installed (live) file
#   B  the hash recorded at the last deploy/sync (state.tsv)
# and is classified from those three hashes (see df_classify).

# ---------------------------------------------------------------- setup
DF_REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
DF_MANIFEST="${DF_MANIFEST:-$DF_REPO/manifest.tsv}"
DF_LOCAL="$DF_REPO/local"

: "${HOME:?HOME must be set}"
[[ "$HOME" == /* && "$HOME" != / ]] || { echo "holy-wood: HOME must be an absolute path other than /" >&2; exit 1; }

# XDG roots: honoured only when absolute, otherwise the spec says to ignore them.
df_xdg() { local v=$1 def=$2; if [[ "$v" == /* ]]; then printf '%s' "$v"; else printf '%s' "$def"; fi; }
DF_CONFIG=$(df_xdg "${XDG_CONFIG_HOME:-}" "$HOME/.config")
DF_DATA=$(df_xdg "${XDG_DATA_HOME:-}" "$HOME/.local/share")
DF_STATE_ROOT=$(df_xdg "${XDG_STATE_HOME:-}" "$HOME/.local/state")
DF_CACHE=$(df_xdg "${XDG_CACHE_HOME:-}" "$HOME/.cache")
DF_STATE="$DF_STATE_ROOT/holy-wood/deploy"
DF_STATE_FILE="$DF_STATE/state.tsv"
DF_BACKUPS="$DF_STATE/backups"
DF_HOME_REAL=$(realpath -m -- "$HOME")

# Names never deployed nor imported, whatever the manifest says.
DF_GLOBAL_EXCLUDES=('__pycache__' '*.pyc' '*.pyo' '*.qmlc' '*.jsc' '.qmlls.ini' '*~' '*.swp' '*.bak' '*.orig' '*.rej' '.holy-wood-tmp.*')

# ---------------------------------------------------------------- output
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  DF_C_R=$'\e[31m' DF_C_G=$'\e[32m' DF_C_Y=$'\e[33m' DF_C_B=$'\e[34m' DF_C_D=$'\e[2m' DF_C_0=$'\e[0m'
else
  DF_C_R='' DF_C_G='' DF_C_Y='' DF_C_B='' DF_C_D='' DF_C_0=''
fi
df_say()  { printf '%s\n' "$*"; }
df_info() { printf '%s==>%s %s\n' "$DF_C_B" "$DF_C_0" "$*"; }
df_warn() { printf '%swarn:%s %s\n' "$DF_C_Y" "$DF_C_0" "$*" >&2; }
df_err()  { printf '%serror:%s %s\n' "$DF_C_R" "$DF_C_0" "$*" >&2; }
df_die()  { df_err "$*"; exit 1; }
# Paths shown to humans: $HOME abbreviated, so logs never carry the user name.
df_pretty() { local p=$1; [[ "$p" == "$HOME"/* ]] && p="~/${p#"$HOME"/}"; printf '%s' "$p"; }

# ---------------------------------------------------------------- paths
# Reject anything that could escape: "..", empty segments, control chars, tabs.
df_check_rel() {
  local p=$1
  [[ -n "$p" && "$p" != /* ]] || return 1
  [[ "$p" != *$'\t'* && "$p" != *$'\n'* && "$p" != *$'\r'* ]] || return 1
  case "/$p/" in */../*|*/./*|*//*) return 1 ;; esac
  return 0
}

# "@CONFIG/kitty/kitty.conf" -> absolute path. Fails on unknown roots or unsafe tails.
df_expand_target() {
  local t=$1 root tail
  case "$t" in
    @CONFIG/*) root=$DF_CONFIG ;;
    @DATA/*)   root=$DF_DATA ;;
    @STATE/*)  root=$DF_STATE_ROOT ;;
    @CACHE/*)  root=$DF_CACHE ;;
    @HOME/*)   root=$HOME ;;
    *) return 1 ;;
  esac
  tail=${t#@*/}
  df_check_rel "$tail" || return 1
  printf '%s/%s' "$root" "$tail"
}

# True when $1 (absolute) is inside $HOME once symlinks are resolved.
df_under_home() {
  local real
  real=$(realpath -m -- "$1") || return 1
  [[ "$real" == "$DF_HOME_REAL"/* ]]
}

# Validate a target before writing. $1 target, $2 entry root (target of the
# manifest line), $3 "1" when the entry root itself may be a symlink.
# Prints the reason and returns 1 when unsafe.
df_safe_target() {
  local target=$1 root=$2 rootlink=${3:-0} rootreal p
  df_under_home "$target" || { echo "resolves outside \$HOME"; return 1; }
  if [[ -L "$root" ]]; then
    [[ "$rootlink" == 1 ]] || { echo "entry root is an unexpected symlink"; return 1; }
    [[ -d "$root" ]] || { echo "entry root is a dangling symlink"; return 1; }
  fi
  rootreal=$(realpath -m -- "$root")
  df_under_home "$rootreal" || { echo "entry root resolves outside \$HOME"; return 1; }
  if [[ "$target" != "$root" ]]; then
    # Every component between root and target must be a real directory, not a link.
    p=$target
    while :; do
      p=$(dirname -- "$p")
      [[ "$p" == "$root" || "$p" == / ]] && break
      [[ -L "$p" ]] && { echo "path component is a symlink: $(df_pretty "$p")"; return 1; }
    done
    [[ "$(realpath -m -- "$target")" == "$rootreal"/* ]] || { echo "escapes its entry root"; return 1; }
  else
    # Parent directories of a single-file entry must not be links either (up to HOME).
    p=$target
    while :; do
      p=$(dirname -- "$p")
      [[ "$p" == "$HOME" || "$p" == / ]] && break
      [[ -L "$p" ]] && { echo "path component is a symlink: $(df_pretty "$p")"; return 1; }
    done
  fi
  if [[ -L "$target" ]]; then echo "target is a symlink"; return 1; fi
  if [[ -e "$target" && ! -f "$target" ]]; then echo "target exists and is not a regular file"; return 1; fi
  return 0
}

# ---------------------------------------------------------------- hashing
# "<sha256>:<x|->" — the exec bit is part of the identity; "absent" for no file.
df_hash() {
  local f=$1 h x=-
  [[ -f "$f" && ! -L "$f" ]] || { printf 'absent'; return 0; }
  h=$(sha256sum -- "$f") || return 1
  [[ -x "$f" ]] && x=x
  printf '%s:%s' "${h%% *}" "$x"
}

# ---------------------------------------------------------------- state
declare -gA DF_BASE=()
df_state_load() {
  DF_BASE=()
  [[ -f "$DF_STATE_FILE" ]] || return 0
  local h t
  while IFS=$'\t' read -r h t; do
    [[ -n "$h" && -n "$t" ]] && DF_BASE["$t"]=$h
  done < "$DF_STATE_FILE"
}
# Atomic rewrite of the whole state file from DF_BASE.
df_state_save() {
  mkdir -p -- "$DF_STATE"
  local tmp t
  tmp=$(mktemp "$DF_STATE/.state.XXXXXX")
  for t in "${!DF_BASE[@]}"; do printf '%s\t%s\n' "${DF_BASE[$t]}" "$t"; done | sort -k2 > "$tmp"
  mv -f -- "$tmp" "$DF_STATE_FILE"
}
df_state_set() { if [[ "$2" == absent ]]; then unset 'DF_BASE[$1]'; else DF_BASE["$1"]=$2; fi; }

# ---------------------------------------------------------------- manifest
# Fills DF_ROWS with "component\tsource\ttarget\tpolicy\toptions" lines, validated.
# Optional args: component names to keep.
declare -ga DF_ROWS=()
df_manifest_load() {
  DF_ROWS=()
  local -A want=() seen=()
  local c n=0 line comp src tgt pol opt extra abs
  for c in "$@"; do want["$c"]=1; done
  [[ -f "$DF_MANIFEST" ]] || df_die "manifest not found: $DF_MANIFEST"
  while IFS= read -r line || [[ -n "$line" ]]; do
    n=$((n + 1))
    [[ -z "${line//[[:space:]]/}" || "$line" == \#* ]] && continue
    IFS=$'\t' read -r comp src tgt pol opt extra <<< "$line"
    [[ -z "${extra:-}" ]] || df_die "manifest:$n: too many columns"
    [[ -n "$comp" && -n "$src" && -n "$tgt" && -n "$pol" && -n "$opt" ]] || df_die "manifest:$n: expected 5 TAB-separated columns"
    [[ "$comp" =~ ^[a-z0-9][a-z0-9-]*$ ]] || df_die "manifest:$n: bad component name '$comp'"
    df_check_rel "$src" || df_die "manifest:$n: unsafe source '$src'"
    abs=$(df_expand_target "$tgt") || df_die "manifest:$n: unsafe or unknown target '$tgt'"
    # Lexical check here (XDG_* may point anywhere); symlinks are resolved per file by df_safe_target.
    [[ "$abs" == "$HOME"/* ]] || df_die "manifest:$n: target is outside \$HOME (check XDG_* variables)"
    case "$pol" in managed|seed|generated) ;; *) df_die "manifest:$n: unknown policy '$pol'" ;; esac
    if [[ "$pol" != generated && ! -e "$DF_REPO/$src" ]]; then df_die "manifest:$n: source missing: $src"; fi
    seen["$comp"]=1
    if (( ${#want[@]} == 0 )) || [[ -n "${want[$comp]:-}" ]]; then
      DF_ROWS+=("$comp"$'\t'"$src"$'\t'"$abs"$'\t'"$pol"$'\t'"$opt")
    fi
  done < "$DF_MANIFEST"
  for c in "$@"; do [[ -n "${seen[$c]:-}" ]] || df_die "unknown component '$c' (see: make components)"; done
  return 0
}
df_components() { awk -F'\t' '!/^#/ && NF>=5 {print $1}' "$DF_MANIFEST" | awk '!s[$0]++'; }

# Read one option value: df_opt "<options>" key -> value ("1" for bare flags).
df_opt() {
  local o IFS=,
  for o in $1; do
    [[ "$o" == "$2" ]] && { printf 1; return 0; }
    [[ "$o" == "$2="* ]] && { printf '%s' "${o#*=}"; return 0; }
  done
  return 1
}

df_excluded() {
  local name=$1 extra=$2 g
  # shellcheck disable=SC2053  # $g is a glob on purpose
  for g in "${DF_GLOBAL_EXCLUDES[@]}"; do [[ "$name" == $g ]] && return 0; done
  if [[ -n "$extra" ]]; then
    local IFS=';'
    # shellcheck disable=SC2053  # $g is a glob on purpose
    for g in $extra; do [[ "$name" == $g ]] && return 0; done
  fi
  return 1
}

# Lists relative file paths (NUL-separated) under directory $1, honouring excludes in $2.
# qmldir files come first: a running Quickshell hot-reloads on .qml writes but does not watch
# qmldir, so a new singleton has to be registered before the files that trigger the reload land.
df_list_dir() {
  local dir=$1 extra=$2 f rel skip seg
  [[ -d "$dir" ]] || return 0
  while IFS= read -r -d '' f; do
    rel=${f#"$dir"/}
    skip=0
    local IFS=/
    for seg in $rel; do df_excluded "$seg" "$extra" && { skip=1; break; }; done
    unset IFS
    (( skip )) || printf '%s\0' "$rel"
  done < <(
    find "$dir" -mindepth 1 \( -type f -o -type l \) -name qmldir -print0 | sort -z
    find "$dir" -mindepth 1 \( -type f -o -type l \) ! -name qmldir -print0 | sort -z
  )
}

# ---------------------------------------------------------------- classification
# df_classify R L B -> status
#   IN_SYNC        L == R
#   CREATE         L absent, never deployed
#   UPDATE         repo changed, live untouched since last sync (L == B)
#   LIVE_CHANGED   live changed, repo untouched (R == B)          -> kept (yours)
#   LIVE_DELETED   live removed after a deploy, repo unchanged
#   CONFLICT       both changed, or no common base and they differ
df_classify() {
  local r=$1 l=$2 b=${3:-}
  if [[ "$l" == "$r" ]]; then echo IN_SYNC; return; fi
  if [[ "$l" == absent ]]; then
    if [[ -z "$b" ]]; then echo CREATE
    elif [[ "$r" == "$b" ]]; then echo LIVE_DELETED
    else echo CONFLICT; fi
    return
  fi
  if [[ -z "$b" ]]; then echo CONFLICT; return; fi
  if [[ "$l" == "$b" ]]; then echo UPDATE; return; fi
  if [[ "$r" == "$b" ]]; then echo LIVE_CHANGED; return; fi
  echo CONFLICT
}

# ---------------------------------------------------------------- writes
# Atomic copy of $1 to $2 with the source's exec bit. Test hook: DF_FAIL_AFTER=N
# makes the N+1-th write fail after its temp file exists, to prove nothing half-written lands.
DF_WRITES=0
df_atomic_copy() {
  local src=$1 dst=$2 dir tmp mode=644
  dir=$(dirname -- "$dst")
  mkdir -p -- "$dir"
  [[ -x "$src" ]] && mode=755
  tmp=$(mktemp "$dir/.holy-wood-tmp.XXXXXX") || return 1
  if ! cp -- "$src" "$tmp" || ! chmod "$mode" -- "$tmp"; then rm -f -- "$tmp"; return 1; fi
  if [[ -n "${DF_FAIL_AFTER:-}" ]] && (( DF_WRITES >= DF_FAIL_AFTER )); then
    rm -f -- "$tmp"; df_err "simulated failure (DF_FAIL_AFTER=$DF_FAIL_AFTER)"; return 1
  fi
  mv -f -- "$tmp" "$dst" || { rm -f -- "$tmp"; return 1; }
  DF_WRITES=$((DF_WRITES + 1))
}

# ---------------------------------------------------------------- backups
# One directory per operation: meta, index.tsv (n, before, after, target), files/<n>.
DF_BK=''
DF_BK_N=0
df_backup_begin() {
  local op=$1; shift
  mkdir -p -- "$DF_BACKUPS"
  chmod 700 -- "$DF_STATE" 2> /dev/null || true
  DF_BK="$DF_BACKUPS/$(date +%Y%m%dT%H%M%S)-$$-$op"
  mkdir -p -- "$DF_BK/files"
  {
    printf 'op=%s\n' "$op"
    printf 'date=%s\n' "$(date -Is)"
    printf 'repo_commit=%s\n' "$(git -C "$DF_REPO" rev-parse --short HEAD 2> /dev/null || echo none)"
    printf 'args=%s\n' "$*"
  } > "$DF_BK/meta"
  : > "$DF_BK/index.tsv"
  DF_BK_N=0
}
# Records the pre-image of $1 before it is written. Returns the entry number in DF_BK_LAST.
df_backup_add() {
  local target=$1 before
  before=$(df_hash "$target")
  DF_BK_N=$((DF_BK_N + 1))
  if [[ "$before" != absent ]]; then cp -p -- "$target" "$DF_BK/files/$DF_BK_N"; fi
  printf '%s\t%s\t%s\t%s\n' "$DF_BK_N" "$before" pending "$target" >> "$DF_BK/index.tsv"
  DF_BK_LAST=$DF_BK_N
}
# After the write: record the post-image hash so rollback can tell whether
# someone touched the file since.
df_backup_done() {
  local n=$1 after=$2 tmp
  tmp=$(mktemp "$DF_BK/.index.XXXXXX")
  awk -F'\t' -v OFS='\t' -v n="$n" -v a="$after" '$1==n {$3=a} {print}' "$DF_BK/index.tsv" > "$tmp"
  mv -f -- "$tmp" "$DF_BK/index.tsv"
}
df_backup_end() {
  [[ -n "$DF_BK" ]] || return 0
  if (( DF_BK_N == 0 )); then rm -rf -- "$DF_BK"; DF_BK=''; return 0; fi
  printf 'complete=1\n' >> "$DF_BK/meta"
}

# ---------------------------------------------------------------- privacy scan
# Flags content that must never enter the repo. Prints "file:line:rule" without the
# matched value. Returns 1 when anything was found.
df_privacy_scan() {
  local f rc=0 user
  user=$(id -un 2> /dev/null || true)
  for f in "$@"; do
    [[ -f "$f" ]] || continue
    grep -Iq . "$f" 2> /dev/null || continue   # binary: skipped here, checked by name
    if awk -v home="$HOME" -v user="$user" '
      function hit(rule) { printf "%s:%d:%s\n", FILENAME, FNR, rule; bad = 1 }
      /-----BEGIN [A-Z ]*PRIVATE KEY-----/                         { hit("private-key") }
      /(sk-ant-|sk-proj-)[A-Za-z0-9_-]{16,}/                        { hit("anthropic/openai-key") }
      /gh[pousr]_[A-Za-z0-9]{30,}/                                  { hit("github-token") }
      /AKIA[0-9A-Z]{16}/                                            { hit("aws-key") }
      /AIza[0-9A-Za-z_-]{35}/                                       { hit("google-api-key") }
      /xox[abposr]-[A-Za-z0-9-]{10,}/                               { hit("slack-token") }
      /[Bb]earer [A-Za-z0-9._-]{20,}/                               { hit("bearer-token") }
      /(api[_-]?key|secret|passw(or)?d|token)["'"'"' ]*[:=][ "'"'"']*[A-Za-z0-9\/+_.-]{16,}/ { hit("credential-assignment") }
      /([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/                          { hit("mac-address") }
      home != "" && index($0, home "/") > 0                         { hit("absolute-home-path") }
      user != "" && length(user) > 2 && $0 ~ ("/home/" user "([/\"'"'"' ]|$)") { hit("user-home-path") }
      END { exit bad ? 1 : 0 }' "$f"; then :; else rc=1; fi
  done
  return $rc
}

# Names that are private by definition, whatever their content.
df_private_name() {
  case "${1##*/}" in
    .env|.env.*|*.pem|*.key|id_rsa*|id_ed25519*|*.kdbx|*history*|*.sqlite|*.sqlite3|*.db|cookies*|auth.json|credentials*|*.keyring|secrets*) return 0 ;;
  esac
  return 1
}
