#!/usr/bin/env bash
# Holy Wood: list and restore the backups installer/deploy.sh takes before every write.
# Read-only unless --apply is given. A restore is itself backed up, so it can be undone.
set -euo pipefail
source "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")/lib/dotfiles.sh"

usage() {
  cat << 'EOF'
Usage: rollback.sh --list
       rollback.sh --show ID|last
       rollback.sh --restore ID|last [--apply] [--force] [--only PATH]

  --list           list backups (newest last)
  --show ID        list the files of one backup
  --restore ID     restore every file of a backup to its pre-operation state
                   (dry run unless --apply; "last" = newest backup)
  --only PATH      restrict --restore to one file (absolute or ~/ path)
  --force          restore even files changed after that operation (CONFLICT)
EOF
}

MODE='' ID='' APPLY=0 FORCE=0 ONLY=''
while (($#)); do
  case "$1" in
    --list) MODE=list ;;
    --show) MODE=show; ID=${2:-}; shift ;;
    --restore) MODE=restore; ID=${2:-}; shift ;;
    --apply) APPLY=1 ;;
    --dry-run) APPLY=0 ;;
    --force) FORCE=1 ;;
    --only) ONLY=${2:-}; shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; df_die "unknown argument: $1" ;;
  esac
  shift
done
[[ -n "$MODE" ]] || { usage; exit 0; }
# shellcheck disable=SC2088  # a literal "~/" typed in quotes by the user
[[ "$ONLY" == "~/"* ]] && ONLY="$HOME/${ONLY#\~/}"

backups() { [[ -d "$DF_BACKUPS" ]] && find "$DF_BACKUPS" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort; }
resolve_id() {
  local id=$1
  [[ -n "$id" ]] || df_die "missing backup id (see --list)"
  if [[ "$id" == last ]]; then id=$(backups | tail -n1); [[ -n "$id" ]] || df_die "no backups yet"; fi
  [[ "$id" =~ ^[0-9T]+-[0-9]+-[a-z]+$ && -d "$DF_BACKUPS/$id" ]] || df_die "no such backup: $id"
  printf '%s' "$id"
}

# Entry root + root-link flag for a target, from the manifest; the repo itself for sync backups.
entry_for() {
  local t=$1 row abs opt best='' bestlink=0
  df_manifest_load
  for row in "${DF_ROWS[@]}"; do
    IFS=$'\t' read -r _ _ abs _ opt <<< "$row"
    if [[ "$t" == "$abs" || "$t" == "$abs/"* ]] && ((${#abs} > ${#best})); then
      best=$abs; bestlink=$(df_opt "$opt" root-link || echo 0)
    fi
  done
  if [[ -z "$best" && "$t" == "$DF_REPO/"* ]]; then best=$t; bestlink=0; fi
  [[ -n "$best" ]] || return 1
  printf '%s\t%s' "$best" "$bestlink"
}

case "$MODE" in
  list)
    n=0
    while IFS= read -r id; do
      [[ -n "$id" ]] || continue
      files=$(wc -l < "$DF_BACKUPS/$id/index.tsv" 2> /dev/null || echo 0)
      done_flag=ok
      grep -q '^complete=1' "$DF_BACKUPS/$id/meta" 2> /dev/null || done_flag=INCOMPLETE
      grep -q '^failed=1' "$DF_BACKUPS/$id/meta" 2> /dev/null && done_flag=FAILED
      args=$(sed -n 's/^args=//p' "$DF_BACKUPS/$id/meta" 2> /dev/null)
      printf '%-40s %4s file(s)  %-10s %s\n' "$id" "$files" "$done_flag" "$args"
      n=$((n + 1))
    done < <(backups)
    ((n)) || df_say "no backups in $(df_pretty "$DF_BACKUPS")"
    ;;
  show)
    id=$(resolve_id "$ID")
    sed 's/^/  /' "$DF_BACKUPS/$id/meta"
    while IFS=$'\t' read -r n before after target; do
      printf '  #%-4s %-8s -> %-8s %s\n' "$n" "${before:0:8}" "${after:0:8}" "$(df_pretty "$target")"
    done < "$DF_BACKUPS/$id/index.tsv"
    ;;
  restore)
    id=$(resolve_id "$ID")
    bk="$DF_BACKUPS/$id"
    df_state_load
    mapfile -t entries < <(tac "$bk/index.tsv")   # newest write first
    PLAN=()
    for e in "${entries[@]}"; do
      IFS=$'\t' read -r n before after target <<< "$e"
      [[ -n "$ONLY" && "$target" != "$ONLY" ]] && continue
      [[ "$n" =~ ^[0-9]+$ ]] || df_die "corrupt index in $id"
      if ! er=$(entry_for "$target"); then PLAN+=("UNSAFE(not in manifest)"$'\t'"$e"); continue; fi
      IFS=$'\t' read -r root rootlink <<< "$er"
      if ! why=$(df_safe_target "$target" "$root" "$rootlink"); then PLAN+=("UNSAFE($why)"$'\t'"$e"); continue; fi
      cur=$(df_hash "$target")
      if [[ "$cur" == "$before" ]]; then st=ALREADY
      elif [[ "$after" == pending || "$cur" == "$after" ]]; then st=RESTORE
      else st=CONFLICT; fi
      [[ "$before" != absent && ! -f "$bk/files/$n" ]] && st="UNSAFE(backup copy missing)"
      PLAN+=("$st"$'\t'"$e")
    done
    ((${#PLAN[@]})) || df_die "nothing in $id matches"
    blocking=0
    for p in "${PLAN[@]}"; do
      IFS=$'\t' read -r st n before after target <<< "$p"
      action=restore; [[ "$before" == absent ]] && action=remove
      printf '%-24s %-8s %s\n' "$st" "$action" "$(df_pretty "$target")"
      [[ "$st" == UNSAFE* ]] && blocking=1
      [[ "$st" == CONFLICT ]] && ((!FORCE)) && blocking=1
    done
    if ((!APPLY)); then df_say "dry run — re-run with --apply to restore."; ((blocking)) && exit 2; exit 0; fi
    ((blocking)) && ! ((FORCE)) && df_die "conflicts or unsafe targets above; nothing restored (use --force for CONFLICT only)"
    df_backup_begin rollback "$id"
    restored=0
    for p in "${PLAN[@]}"; do
      IFS=$'\t' read -r st n before after target <<< "$p"
      case "$st" in RESTORE) ;; CONFLICT) ((FORCE)) || continue ;; *) continue ;; esac
      df_backup_add "$target"
      if [[ "$before" == absent ]]; then
        rm -f -- "$target"
      else
        df_atomic_copy "$bk/files/$n" "$target" || { df_backup_end; df_die "restore failed at $(df_pretty "$target")"; }
      fi
      h=$(df_hash "$target")
      df_backup_done "$DF_BK_LAST" "$h"
      [[ "$target" != "$DF_REPO/"* ]] && df_state_set "$target" "$h"
      restored=$((restored + 1))
    done
    df_backup_end
    df_state_save
    df_info "restored $restored file(s) from $id${DF_BK:+; undo with: ./rollback.sh --restore $(basename -- "$DF_BK") --apply}"
    ;;
esac
