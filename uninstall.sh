#!/usr/bin/env bash
# Remove Holy Wood. Shared packages, other sessions and files Holy Wood did not create stay.
#
#   ./uninstall.sh            remove the holy-wood package and its user units; keep your files
#   ./uninstall.sh --purge    also remove Holy Wood's user files that you did not edit, and its
#                             caches; ~/.config/holy-wood is archived first
#   ./uninstall.sh --dry-run  show what would happen
#
# Always kept: ~/.config/hypr (never touched by Holy Wood), ~/.config/mugen-shell (shell settings,
# shared with upstream Mugen Shell), files you edited, and every package other software needs.
# Packages the installer added (recorded in ~/.local/state/holy-wood/packages.added) are offered
# for removal one list at a time; pacman's --unneeded keeps any that something else requires.
set -euo pipefail
REPO=$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")
# shellcheck source=installer/lib/common.sh
source "$REPO/installer/lib/common.sh"
# shellcheck source=installer/lib/userconf.sh
source "$REPO/installer/lib/userconf.sh"

PURGE=0
while (($#)); do
  case "$1" in
    -n | --dry-run) DRY=1 ;;
    -y | --yes) YES=1 ;;
    --purge) PURGE=1 ;;
    -h | --help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown option: $1 (see ./uninstall.sh --help)" ;;
  esac
  shift
done
((EUID != 0)) || die "run as your normal user"
((DRY)) && say "  dry run: nothing is changed"
[[ "${HOLY_WOOD_SESSION:-}" == 1 ]] && warn "you are inside a Holy Wood session: the shell stops when its package is removed; log in to another session first if you can"

# ------------------------------------------------------------------ user units
phase 1 "user units"
for u in mugen-event-notifier.timer mugen-ai.service mugen-display.service mugen-shell.service; do
  if systemctl --user is-enabled --quiet "$u" 2> /dev/null; then run systemctl --user disable "$u"; fi
done
((DRY)) || rm -rf -- "$(xdg_dir "${XDG_STATE_HOME:-}" "$HOME/.local/state")/mugen-shell/enabled"

# ------------------------------------------------------------------ packages
phase 2 "packages"
own=()
for p in holy-wood mugen-ai mugen-audio; do pacman -Q "$p" > /dev/null 2>&1 && own+=("$p"); done
if ((${#own[@]})); then
  say "  Holy Wood's own packages: ${own[*]}"
  if ask "Remove them?" y; then
    args=(pacman -R)
    ((YES)) && args+=(--noconfirm)
    run_root "remove Holy Wood's packages" "${args[@]}" "${own[@]}"
  fi
fi
if [[ -f "$STATE_DIR/packages.added" ]]; then
  mapfile -t added < <(grep -vxE 'holy-wood|mugen-ai|mugen-audio' "$STATE_DIR/packages.added" | while read -r p; do pacman -Q "$p" > /dev/null 2>&1 && echo "$p"; done)
  if ((${#added[@]})); then
    say "  ${#added[@]} package(s) were installed by Holy Wood's installer and are still present:"
    printf '%s\n' "${added[@]}" | column -c "${COLUMNS:-100}" | sed 's/^/    /'
    say "  Other software may use them (drivers, kitty, zsh, fonts...). pacman keeps any that another package needs."
    if ask_explicit "Remove the ones nothing else needs (pacman -Ru)?"; then
      run_root "remove unneeded packages added by the installer" pacman -Ru "${added[@]}" || warn "pacman refused some removals (still required): nothing was removed; remove them individually"
    else
      note_skip "packages added by the installer kept"
    fi
  fi
fi

# ------------------------------------------------------------------ services
phase 3 "system services"
if [[ -f "$STATE_DIR/services.added" ]]; then
  while read -r u; do
    [[ -n "$u" ]] || continue
    systemctl is-enabled --quiet "$u" 2> /dev/null || continue
    # Disabling the network or the login screen is never automatic.
    if ask_explicit "Holy Wood enabled $u. Disable it?"; then run_root "disable $u" systemctl disable "$u"; else note_skip "$u stays enabled"; fi
  done < "$STATE_DIR/services.added"
fi

# ------------------------------------------------------------------ user files
phase 4 "user files"
unintegrate
qs="$USER_CONFIG/quickshell/mugen-shell"
if [[ -L "$qs" && "$(readlink "$qs")" == /usr/share/holy-wood/shell ]]; then run rm -f -- "$qs"; fi
if ((PURGE)); then
  # Managed files: removed only when unchanged since Holy Wood wrote them.
  # shellcheck source=installer/lib/dotfiles.sh
  source "$REPO/installer/lib/dotfiles.sh"
  df_state_load
  for t in "${!DF_BASE[@]}"; do
    [[ -f "$t" && "$(df_hash "$t")" == "${DF_BASE[$t]}" ]] || { [[ -e "$t" ]] && note_skip "kept $(pretty "$t") (edited by you)"; continue; }
    case "$t" in "$USER_CONFIG"/mugen-shell/*) continue ;; esac
    run rm -f -- "$t"
    # Forget it too, or a later install would take the removal for a deliberate one and skip it.
    df_state_set "$t" absent
  done
  ((DRY)) || df_state_save
  if [[ -d "$USER_CONFIG/holy-wood" ]]; then
    archive="$STATE_DIR/uninstall-$(date +%Y%m%dT%H%M%S)-config.tar.gz"
    if ((DRY)); then show_cmd tar -czf "$archive" -C "$USER_CONFIG" holy-wood
    else tar -czf "$archive" -C "$USER_CONFIG" holy-wood && chmod 600 "$archive" && ok "archived ~/.config/holy-wood to $(pretty "$archive")"; fi
    run rm -rf -- "$USER_CONFIG/holy-wood"
  fi
  run rm -rf -- "$CACHE_DIR"
  note_done "purged Holy Wood's unedited user files and caches"
else
  note_skip "your files (~/.config/holy-wood, configs) kept: --purge removes the unedited ones"
fi

phase ∎ "summary"
for d in "${DONE[@]}"; do say "  done     $d"; done
for d in "${SKIPPED[@]}"; do say "  kept     $d"; done
say "  Your other sessions and ~/.config/hypr were not touched. The state in $(pretty "$STATE_DIR") stays for reference."
