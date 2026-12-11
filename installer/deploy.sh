#!/usr/bin/env bash
# Holy Wood: copy changed user-level files (manifest.tsv) from this checkout to their places.
# Read-only unless --apply is given. See docs/DEPLOYMENT.md.
set -euo pipefail
source "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/lib/dotfiles.sh"

usage() {
  cat << 'EOF'
Usage: installer/deploy.sh [--dry-run | --apply] [options]

  --dry-run            show the plan only (default)
  --apply              write the planned changes (backup first)
  -c, --component NAME limit to a component (repeatable; see manifest.tsv)
  --diff               show a unified diff for each pending change
  --force              also overwrite CONFLICT / LIVE_DELETED files (backup first)
  --prune              remove installed files that were deleted from the repo
                       (only when unchanged since the last deploy; backup first)
  --no-reload          do not reload Hyprland / systemd / Quickshell after applying
  --adopt              record the installed files as the sync base (state only, no file
                       is written): first run on a machine whose files predate this repo,
                       so repo edits show as UPDATE instead of CONFLICT. Needs --apply.
  -v, --verbose        list unchanged files too
  -h, --help           this help

Exit status: 0 ok, 1 error, 2 blocking conflicts remain.
EOF
}

APPLY=0 DIFF=0 FORCE=0 PRUNE=0 RELOAD=1 VERBOSE=0 ADOPT=0
COMPONENTS=()
while (($#)); do
  case "$1" in
    --dry-run) APPLY=0 ;;
    --apply) APPLY=1 ;;
    -c | --component) [[ $# -ge 2 ]] || df_die "$1 needs a value"; COMPONENTS+=("$2"); shift ;;
    --component=*) COMPONENTS+=("${1#*=}") ;;
    --diff) DIFF=1 ;;
    --force) FORCE=1 ;;
    --prune) PRUNE=1 ;;
    --no-reload) RELOAD=0 ;;
    --adopt) ADOPT=1 ;;
    -v | --verbose) VERBOSE=1 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; df_die "unknown argument: $1" ;;
  esac
  shift
done

df_manifest_load "${COMPONENTS[@]}"
df_state_load

# Plan items: status \t component \t target \t source-file \t reload \t policy
PLAN=()
TMPGEN=$(mktemp -d)
trap 'rm -rf -- "$TMPGEN"' EXIT

add_item() { PLAN+=("$1"$'\t'"$2"$'\t'"$3"$'\t'"$4"$'\t'"$5"$'\t'"$6"); }

plan_file() { # comp target srcfile root rootlink reload policy
  local comp=$1 target=$2 srcf=$3 root=$4 rootlink=$5 reload=$6 pol=$7 why r l
  if ! why=$(df_safe_target "$target" "$root" "$rootlink"); then
    add_item UNSAFE "$comp" "$target" "$why" "$reload" "$pol"; return
  fi
  if [[ -L "$srcf" ]]; then add_item UNSAFE "$comp" "$target" "repo source is a symlink" "$reload" "$pol"; return; fi
  if [[ "$pol" != managed ]]; then
    if [[ -e "$target" ]]; then add_item SEED_KEPT "$comp" "$target" "$srcf" "$reload" "$pol"
    else add_item CREATE "$comp" "$target" "$srcf" "$reload" "$pol"; fi
    return
  fi
  r=$(df_hash "$srcf"); l=$(df_hash "$target")
  add_item "$(df_classify "$r" "$l" "${DF_BASE[$target]:-}")" "$comp" "$target" "$srcf" "$reload" "$pol"
}

for row in "${DF_ROWS[@]}"; do
  IFS=$'\t' read -r comp src abs pol opt <<< "$row"
  rootlink=$(df_opt "$opt" root-link || echo 0)
  excl=$(df_opt "$opt" exclude || true)
  reload=$(df_opt "$opt" reload || echo none)
  case "$pol" in
    managed)
      if [[ -d "$DF_REPO/$src" ]]; then
        declare -A inrepo=()
        while IFS= read -r -d '' rel; do
          inrepo["$abs/$rel"]=1
          plan_file "$comp" "$abs/$rel" "$DF_REPO/$src/$rel" "$abs" "$rootlink" "$reload" managed
        done < <(df_list_dir "$DF_REPO/$src" "$excl")
        # Files deployed earlier whose source was deleted from the repo.
        for t in "${!DF_BASE[@]}"; do
          [[ "$t" == "$abs/"* && -z "${inrepo[$t]:-}" ]] || continue
          if [[ "$(df_hash "$t")" == absent ]]; then add_item GONE "$comp" "$t" - "$reload" managed
          elif [[ "$(df_hash "$t")" == "${DF_BASE[$t]}" ]]; then add_item REPO_DELETED "$comp" "$t" - "$reload" managed
          else add_item CONFLICT_DELETED "$comp" "$t" - "$reload" managed; fi
        done
        unset inrepo
      else
        plan_file "$comp" "$abs" "$DF_REPO/$src" "$abs" "$rootlink" "$reload" managed
      fi
      ;;
    seed)
      srcf="$DF_REPO/$src"
      [[ -f "$DF_LOCAL/$src" ]] && srcf="$DF_LOCAL/$src"
      plan_file "$comp" "$abs" "$srcf" "$abs" "$rootlink" "$reload" seed
      ;;
    generated)
      if [[ -e "$abs" || -L "$abs" ]]; then
        plan_file "$comp" "$abs" "-" "$abs" "$rootlink" "$reload" generated
      elif [[ -f "$DF_LOCAL/$src" ]]; then
        plan_file "$comp" "$abs" "$DF_LOCAL/$src" "$abs" "$rootlink" "$reload" generated
      else
        gen=$(df_opt "$opt" gen) || df_die "manifest: generated entry '$src' has no gen= option"
        df_check_rel "$gen" && [[ -f "$DF_REPO/$gen" ]] || df_die "manifest: generator not found: $gen"
        out="$TMPGEN/$(printf '%s' "$src" | tr '/' '_')"
        bash "$DF_REPO/$gen" > "$out" || df_die "generator failed: $gen"
        plan_file "$comp" "$abs" "$out" "$abs" "$rootlink" "$reload" generated
      fi
      ;;
  esac
done

# ---------------------------------------------------------------- report
declare -A COUNT=()
BLOCKING=0
for it in "${PLAN[@]}"; do
  IFS=$'\t' read -r st comp target srcf reload pol <<< "$it"
  COUNT[$st]=$(( ${COUNT[$st]:-0} + 1 ))
  case "$st" in
    IN_SYNC | SEED_KEPT) ((VERBOSE)) || continue ;;
  esac
  case "$st" in
    CREATE | UPDATE) c=$DF_C_G ;;
    CONFLICT | CONFLICT_DELETED | UNSAFE | LIVE_DELETED) c=$DF_C_R ;;
    LIVE_CHANGED | REPO_DELETED) c=$DF_C_Y ;;
    *) c=$DF_C_D ;;
  esac
  extra=''
  [[ "$st" == UNSAFE ]] && extra=" ($srcf)"
  printf '%s%-16s%s %-20s %s%s\n' "$c" "$st" "$DF_C_0" "$comp" "$(df_pretty "$target")" "$extra"
  if ((DIFF)) && [[ "$srcf" != - && -f "$srcf" ]] && [[ "$st" =~ ^(UPDATE|CONFLICT|LIVE_CHANGED|CREATE)$ ]]; then
    diff -u --label "installed" --label "repo" -- "$( [[ -f "$target" ]] && echo "$target" || echo /dev/null)" "$srcf" | sed 's/^/    /' || true
  fi
  case "$st" in
    UNSAFE) BLOCKING=1 ;;
    CONFLICT | LIVE_DELETED | CONFLICT_DELETED) ((FORCE)) || BLOCKING=1 ;;
  esac
done
summary=''
for st in CREATE UPDATE IN_SYNC SEED_KEPT LIVE_CHANGED LIVE_DELETED CONFLICT CONFLICT_DELETED REPO_DELETED GONE UNSAFE; do
  [[ -n "${COUNT[$st]:-}" ]] && summary+="$st=${COUNT[$st]} "
done
df_info "plan: ${summary:-nothing to do}"
[[ -n "${COUNT[LIVE_CHANGED]:-}" ]] && df_warn "LIVE_CHANGED files were edited by you: they are kept as they are (yours now)"
[[ -n "${COUNT[CONFLICT]:-}${COUNT[CONFLICT_DELETED]:-}" ]] && df_warn "differing files are kept: inspect with --diff; installer/deploy.sh --apply --force replaces them (each backed up, see installer/rollback.sh)"
[[ -n "${COUNT[REPO_DELETED]:-}" ]] && ((!PRUNE)) && df_warn "REPO_DELETED files stay installed; pass --prune to remove them"

if ((!APPLY)); then
  df_say "${DF_C_D}dry run — nothing written. Re-run with --apply to deploy.${DF_C_0}"
  ((BLOCKING)) && exit 2
  exit 0
fi
if [[ -n "${COUNT[UNSAFE]:-}" ]]; then df_die "refusing to apply: UNSAFE targets above"; fi

if ((ADOPT)); then
  adopted=0
  for it in "${PLAN[@]}"; do
    IFS=$'\t' read -r st comp target srcf reload pol <<< "$it"
    [[ "$pol" == managed && -f "$target" && -z "${DF_BASE[$target]:-}" ]] || continue
    df_state_set "$target" "$(df_hash "$target")"
    adopted=$((adopted + 1))
  done
  df_state_save
  df_info "adopted $adopted installed file(s) as sync base; no file was written. Run ./deploy.sh again to see the plan."
  exit 0
fi

# ---------------------------------------------------------------- apply
df_backup_begin "${DEPLOY_OP:-deploy}" "${COMPONENTS[*]:-all}"
declare -A RELOADS=() CHANGED_UNITS=() QS_ROOTS=()
written=0
# The Quickshell config root (the directory holding shell.qml) above an installed file, if any.
qs_root_of() {
  local d
  d=$(dirname -- "$1")
  while [[ "$d" == "$DF_CONFIG"/* ]]; do
    [[ -f "$d/shell.qml" ]] && { printf '%s' "$d"; return 0; }
    d=$(dirname -- "$d")
  done
  return 1
}
on_fail() { printf 'failed=1\n' >> "$DF_BK/meta"; df_state_save; df_err "deploy stopped after $written write(s); undo with: ./rollback.sh --restore $(basename -- "$DF_BK")"; }
for it in "${PLAN[@]}"; do
  IFS=$'\t' read -r st comp target srcf reload pol <<< "$it"
  case "$st" in
    IN_SYNC)
      [[ "$pol" == managed ]] && df_state_set "$target" "$(df_hash "$target")"
      continue ;;
    CREATE | UPDATE) ;;
    CONFLICT | LIVE_DELETED) ((FORCE)) || continue ;;
    REPO_DELETED)
      ((PRUNE)) || continue
      df_backup_add "$target"
      rm -f -- "$target"
      df_backup_done "$DF_BK_LAST" absent
      df_state_set "$target" absent
      written=$((written + 1)); RELOADS[$reload]=1
      continue ;;
    GONE) df_state_set "$target" absent; continue ;;
    *) continue ;;
  esac
  df_backup_add "$target"
  if ! df_atomic_copy "$srcf" "$target"; then
    df_backup_done "$DF_BK_LAST" "$(df_hash "$target")"
    on_fail; exit 1
  fi
  h=$(df_hash "$target")
  df_backup_done "$DF_BK_LAST" "$h"
  [[ "$pol" == managed ]] && df_state_set "$target" "$h"
  written=$((written + 1))
  RELOADS[$reload]=1
  [[ "$reload" == systemd-user ]] && CHANGED_UNITS["$(basename -- "$target")"]=1
  if [[ "$reload" == quickshell ]] && qs_root=$(qs_root_of "$target"); then QS_ROOTS["$qs_root"]=1; fi
done
df_backup_end
df_state_save
if ((written)); then
  df_info "deployed $written file(s); backup: $(basename -- "$DF_BK")"
else
  df_info "nothing to write"
fi

# ---------------------------------------------------------------- reload
live_session=0
[[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" && -z "${DOTFILES_TEST:-}" ]] && live_session=1
for kind in "${!RELOADS[@]}"; do
  case "$kind" in
    hyprland)
      if ((RELOAD && live_session)) && command -v hyprctl > /dev/null; then
        if [[ "${HOLY_WOOD_SESSION:-}" != 1 ]]; then
          df_say "reload: not inside a Holy Wood session; the change applies at next login"
        elif Hyprland --verify-config -c /usr/share/holy-wood/hypr/hyprland.lua > /dev/null 2>&1; then
          hyprctl reload > /dev/null && df_info "Hyprland reloaded"
        else
          df_err "Hyprland config does not verify; NOT reloaded. Check: Hyprland --verify-config -c /usr/share/holy-wood/hypr/hyprland.lua"
        fi
      else
        df_say "reload: Hyprland -> hyprctl reload"
      fi ;;
    quickshell)
      # Quickshell hot-reloads on the first write it sees, so a deploy of several files can load a
      # half-written tree (a panel using a property its new component has not received yet). One
      # more touch after the last write makes the final reload see the whole set.
      if ((RELOAD && live_session)); then
        for root in "${!QS_ROOTS[@]}"; do
          touch -c -- "$root/shell.qml" && df_info "Quickshell reload requested ($(df_pretty "$root"))"
        done
      else
        df_say "reload: Quickshell watches its config and hot-reloads by itself"
      fi ;;
    systemd-user)
      if ((RELOAD && live_session)); then
        systemctl --user daemon-reload && df_info "systemd --user daemon reloaded"
        for u in "${!CHANGED_UNITS[@]}"; do
          [[ "$u" == *.timer ]] && systemctl --user try-restart "$u" 2> /dev/null && df_info "restarted $u (if it was running)"
        done
      else
        df_say "reload: systemctl --user daemon-reload"
      fi ;;
  esac
done
exit 0
