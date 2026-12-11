#!/usr/bin/env bash
# Update Holy Wood from this checkout's remote, keeping your settings.
#
#   ./update.sh               fetch, fast-forward, migrate, reinstall what changed
#   ./update.sh --dry-run     show what would change
#   ./update.sh --no-pull     reinstall from the checkout as it is (after a manual git pull/checkout)
#   ./update.sh --rollback    reinstall the previous holy-wood build and restore the files the
#                             last update replaced
#
# What is kept: everything under ~/.config/holy-wood (your Hyprland layer, keybinds, monitors),
# ~/.config/mugen-shell (shell settings), and every config file you edited (the deploy engine
# compares against the version it last installed and never overwrites your edits).
# Official and AUR packages are not upgraded here: that is `sudo pacman -Syu` / `paru -Sua`.
set -euo pipefail
REPO=$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")
# shellcheck source=installer/lib/common.sh
source "$REPO/installer/lib/common.sh"

PULL=1 ROLLBACK=0 PASS=()
while (($#)); do
  case "$1" in
    -n | --dry-run) DRY=1; PASS+=(--dry-run) ;;
    -y | --yes) YES=1; PASS+=(--yes) ;;
    --no-pull) PULL=0 ;;
    --rollback) ROLLBACK=1 ;;
    -h | --help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown option: $1 (see ./update.sh --help)" ;;
  esac
  shift
done
((EUID != 0)) || die "run as your normal user"
[[ -f "$STATE_DIR/choices.env" ]] || die "no previous installation found ($(pretty "$STATE_DIR/choices.env")): run ./install.sh"

# ------------------------------------------------------------------ rollback
if ((ROLLBACK)); then
  prev_dir="$CACHE_DIR/packages/previous"
  prev=$(find "$prev_dir" -maxdepth 1 -name 'holy-wood-*.pkg.tar.*' ! -name '*.sig' 2> /dev/null | head -n1)
  [[ -n "$prev" ]] || die "no previous holy-wood build in $(pretty "$prev_dir")"
  info "reinstalling the previous build: ${prev##*/} (commit $(cat "$prev_dir/commit" 2> /dev/null || echo unknown))"
  run_root "reinstall the previous holy-wood package" pacman -U "$prev"
  last=$(find "$STATE_DIR/deploy/backups" -mindepth 1 -maxdepth 1 -type d -name '*-update' 2> /dev/null | sort | tail -n1)
  if [[ -n "$last" ]]; then
    info "restoring the files the last update replaced (${last##*/})"
    run "$REPO/installer/rollback.sh" --restore "${last##*/}" --apply
  fi
  say "  The checkout itself was not moved. To stay on the old version: git -C $(pretty "$REPO") checkout $(cat "$prev_dir/commit" 2> /dev/null || echo '<commit>')"
  exit 0
fi

# ------------------------------------------------------------------ pull
from=$(git -C "$REPO" rev-parse HEAD)
if ((PULL)); then
  [[ -z "$(git -C "$REPO" status --porcelain --untracked-files=no)" ]] ||
    die "the checkout has local changes (git -C $(pretty "$REPO") status): commit or stash them, or use --no-pull"
  branch=$(git -C "$REPO" symbolic-ref --quiet --short HEAD) || die "the checkout is not on a branch (detached): use --no-pull"
  info "fetching $(git -C "$REPO" remote get-url origin 2> /dev/null || echo origin)"
  git -C "$REPO" fetch --quiet origin "$branch" || die "git fetch failed"
  if ((DRY)); then
    git -C "$REPO" log --oneline "HEAD..FETCH_HEAD" | sed 's/^/    /'
  else
    git -C "$REPO" merge --ff-only --quiet FETCH_HEAD || die "cannot fast-forward (local commits?): update the checkout by hand, then ./update.sh --no-pull"
  fi
fi
to=$(git -C "$REPO" rev-parse HEAD)
HOLY_VERSION=$(cat "$REPO/VERSION")
if [[ "$from" == "$to" ]]; then ok "checkout at $(git -C "$REPO" describe --tags --always) ($HOLY_VERSION)"
else ok "updated $(git -C "$REPO" rev-parse --short "$from") -> $(git -C "$REPO" rev-parse --short "$to") ($HOLY_VERSION)"; fi
((DRY)) || state_add_line update.history "$(date -Is) $from $to"

# ------------------------------------------------------------------ migrations
# installer/migrations/NNN-name.sh: run once each, in order, as the user, before reinstalling.
# Each must be idempotent and must only touch Holy Wood's own files.
shopt -s nullglob
for m in "$REPO"/installer/migrations/[0-9][0-9][0-9]-*.sh; do
  id=${m##*/}
  grep -qxF "$id" "$STATE_DIR/migrations.done" 2> /dev/null && continue
  info "migration $id"
  if ((DRY)); then show_cmd bash "$m"; continue; fi
  bash "$m" || die "migration $id failed (nothing after it ran); fix the cause and run ./update.sh --no-pull"
  state_add_line migrations.done "$id"
done
shopt -u nullglob

# ------------------------------------------------------------------ reinstall
# Every phase runs again (each skips work already done); --reuse-choices keeps the profile, the
# config policy and the keyboard of the first install, and the deploy engine's backup of this
# run is labelled "update" for --rollback.
DEPLOY_OP=update exec "$REPO/install.sh" --reuse-choices "${PASS[@]}"
