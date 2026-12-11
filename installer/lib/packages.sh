#!/usr/bin/env bash
# Holy Wood installer: packages. Sourced after common.sh.
#
# Rules: official packages are installed in one `pacman -Syu --needed` transaction (Arch does not
# support partial upgrades); signature checking is never relaxed; makepkg and paru always run as
# the invoking user, never as root; AUR packages are checked on the AUR (exists, maintained) before
# anything is built.

PKG_TSV="$REPO_ROOT/packages/packages.tsv"
AUR_RPC="https://aur.archlinux.org/rpc/v5/info"

# Names for a source (repo|aur|upstream|local|git) in the given groups.
pkgs_of() { # source group...
  local src=$1; shift
  local groups=" $* "
  awk -F'\t' -v s="$src" '!/^#/ && NF>=3 && $2==s {print $1"\t"$3}' "$PKG_TSV" |
    while IFS=$'\t' read -r p g; do [[ "$groups" == *" $g "* ]] && echo "$p"; done
}

# Packages not satisfied by anything installed (pacman -T honours "provides").
pkgs_missing() { local p; for p in "$@"; do pacman -T -- "$p" > /dev/null 2>&1 || echo "$p"; done; }

multilib_enabled() { pacman-conf --repo-list 2> /dev/null | grep -qx multilib; }

enable_multilib() {
  local conf="$SYSROOT/etc/pacman.conf" backup
  multilib_enabled && return 0
  grep -qE '^#\[multilib\]$' "$conf" || { warn "no commented [multilib] section in $conf: enable it by hand"; return 1; }
  backup="$conf.holy-wood-$(date +%Y%m%dT%H%M%S)"
  run_root "back up $conf" cp -p "$conf" "$backup" || return 1
  run_root "enable the official [multilib] repository (32-bit libraries for games)" \
    sed -i '/^#\[multilib\]$/{s/^#//;n;s/^#[[:space:]]*Include/Include/}' "$conf" || return 1
  ((DRY)) && return 0
  multilib_enabled || { warn "[multilib] still not enabled; restoring $backup"; run_root "restore $conf" cp -p "$backup" "$conf"; return 1; }
  ok "[multilib] enabled (backup: $backup)"
}

# One transaction: full upgrade plus the missing packages.
pacman_install() { # why pkg...
  local why=$1; shift
  local args=(pacman -Syu --needed)
  ((YES)) && args+=(--noconfirm)
  run_root "$why" "${args[@]}" "$@"
}

# ---------------------------------------------------------------- AUR
# Prints one line per package and returns 1 when a package must not be built unattended:
# missing from the AUR, or orphaned (no maintainer to answer for it).
aur_check() { # pkg...
  local json q p blocked=0 line name ver maint votes ood
  (($#)) || return 0
  if ! command -v jq > /dev/null; then
    # jq is a core package, installed in the official-packages phase that precedes this check.
    ((DRY)) && { say "    (AUR provenance check runs once jq is installed: $*)"; return 0; }
    err "jq is needed for the AUR check"; return 1
  fi
  q=$(printf '&arg[]=%s' "$@")
  if ! json=$(curl -fsS --max-time 20 "$AUR_RPC?${q#&}"); then
    warn "could not reach the AUR to check: $*"
    return 1
  fi
  for p in "$@"; do
    line=$(jq -r --arg n "$p" '.results[] | select(.Name == $n) | [.Name, .Version, (.Maintainer // "-"), (.NumVotes|tostring), (if .OutOfDate then "out-of-date" else "ok" end)] | @tsv' <<< "$json")
    if [[ -z "$line" ]]; then
      warn "AUR: $p does not exist"
      blocked=1
      continue
    fi
    IFS=$'\t' read -r name ver maint votes ood <<< "$line"
    printf '    %-28s %-18s maintainer %-16s votes %-5s %s\n' "$name" "$ver" "$maint" "$votes" "$ood"
    _log "aur $name $ver maint=$maint votes=$votes $ood"
    if [[ "$maint" == - ]]; then
      warn "AUR: $p is orphaned (no maintainer)"
      ask_explicit "Build the orphaned AUR package $p anyway?" || blocked=1
    fi
    [[ "$ood" == out-of-date ]] && warn "AUR: $p is flagged out of date (usually harmless; the build may still work)"
  done
  return $blocked
}

aur_helper() { command -v paru > /dev/null && { echo paru; return; }; command -v yay > /dev/null && { echo yay; return; }; return 1; }

# paru from the AUR, built by makepkg as this user. No prebuilt binary, no curl|sh.
paru_bootstrap() {
  local dir="$CACHE_DIR/build/paru"
  aur_helper > /dev/null && return 0
  info "paru is not installed: building it from the AUR (https://aur.archlinux.org/packages/paru)"
  aur_check paru || return 1
  if ((DRY)); then show_cmd git clone https://aur.archlinux.org/paru.git "$dir"; show_cmd makepkg -si --needed; return 0; fi
  rm -rf -- "$dir"
  run git clone --depth 1 https://aur.archlinux.org/paru.git "$dir" || return 1
  say "  PKGBUILD: $(pretty "$dir/PKGBUILD")"
  if ((!YES)) && ((HAVE_TTY)); then
    ask "Show paru's PKGBUILD before building it?" y && ${PAGER:-less} "$dir/PKGBUILD"
  fi
  local mk=(makepkg -si --needed)
  ((YES)) && mk+=(--noconfirm)
  (cd "$dir" && run "${mk[@]}") || return 1
  command -v paru > /dev/null || return 1
  state_add_line packages.added paru
}

aur_install() { # pkg...
  (($#)) || return 0
  local helper args
  if ! helper=$(aur_helper); then
    ((DRY)) || { err "no AUR helper"; return 1; }
    helper=paru   # dry run: paru_bootstrap only showed how it would be built
  fi
  args=("$helper" -S --needed)
  # Interactive runs let the helper show each PKGBUILD diff; --yes relies on aur_check above.
  if ((YES)); then
    args+=(--noconfirm)
    [[ "$helper" == paru ]] && args+=(--skipreview)
  fi
  run "${args[@]}" "$@"
}

# ---------------------------------------------------------------- upstream Mugen Shell
# mugen-ai (Go) and mugen-audio (C++ QML module) come from upstream at the pinned commit; its
# third package, mugen-shell, is replaced by holy-wood and not installed.
upstream_install() {
  # shellcheck source=upstream.env
  source "$REPO_ROOT/upstream.env"
  local src="$CACHE_DIR/build/mugen-shell" dest="$CACHE_DIR/packages/upstream" f files=()
  info "building mugen-ai and mugen-audio from $MUGEN_UPSTREAM_URL @ ${MUGEN_UPSTREAM_COMMIT:0:12}"
  if ((DRY)); then
    show_cmd git clone "$MUGEN_UPSTREAM_URL" "$src"
    show_cmd git -C "$src" checkout "$MUGEN_UPSTREAM_COMMIT"
    show_cmd makepkg -f "(in $src/arch/mugen-shell)"
    show_cmd sudo pacman -U "$dest/mugen-ai-*.pkg.tar.zst" "$dest/mugen-audio-*.pkg.tar.zst"
    return 0
  fi
  if [[ ! -d "$src/.git" ]]; then run git clone --filter=blob:none "$MUGEN_UPSTREAM_URL" "$src" || return 1; fi
  run git -C "$src" fetch --quiet origin || return 1
  run git -C "$src" -c advice.detachedHead=false checkout --quiet --force "$MUGEN_UPSTREAM_COMMIT" || return 1
  [[ "$(git -C "$src" rev-parse HEAD)" == "$MUGEN_UPSTREAM_COMMIT" ]] || { err "upstream checkout is not the pinned commit"; return 1; }
  # Upstream's PKGBUILD tars `git ls-files`, so stray files in the checkout would not leak in.
  mkdir -p "$dest"
  (cd "$src/arch/mugen-shell" && run env PKGDEST="$dest" BUILDDIR="$CACHE_DIR/build/makepkg" makepkg -f --noconfirm) || return 1
  while IFS= read -r f; do
    case "${f##*/}" in mugen-ai-[0-9]* | mugen-audio-[0-9]*) [[ -f "$f" ]] && files+=("$f") ;; esac
  done < <(cd "$src/arch/mugen-shell" && PKGDEST="$dest" makepkg --packagelist)
  ((${#files[@]} == 2)) || { err "expected mugen-ai and mugen-audio packages, found: ${files[*]:-none}"; return 1; }
  local args=(pacman -U --needed)
  ((YES)) && args+=(--noconfirm)
  run_root "install upstream mugen-ai and mugen-audio" "${args[@]}" "${files[@]}"
}

# ---------------------------------------------------------------- holy-wood
holywood_package_file() { (cd "$REPO_ROOT/packaging/arch" && PKGDEST="$CACHE_DIR/packages" makepkg --packagelist 2> /dev/null | head -n1); }

holywood_install() {
  local pkgfile replacing=0
  pkgfile=$(holywood_package_file) || true
  info "building the holy-wood package from this checkout"
  if pacman -Q mugen-shell > /dev/null 2>&1; then
    replacing=1
    warn "upstream's mugen-shell package is installed. Holy Wood replaces it (same shell, extended);"
    warn "its 'mugen-shell' session entry goes away, your settings in ~/.config/mugen-shell stay."
    ask_explicit "Replace the mugen-shell package with holy-wood?" || { note_pending "holy-wood not installed: mugen-shell is installed (re-run interactively to replace it)"; return 1; }
  fi
  ((DRY)) || mkdir -p "$CACHE_DIR/packages" "$CACHE_DIR/build/makepkg"
  # The previous build is kept so update.sh --rollback can reinstall it (same version, new
  # commit would otherwise overwrite it).
  if [[ -f "$pkgfile" ]] && ((!DRY)); then
    local prev="$CACHE_DIR/packages/previous"
    rm -rf -- "$prev" && mkdir -p "$prev" && mv -f -- "$pkgfile" "$prev/"
    [[ -f "$STATE_DIR/holy-wood.built" ]] && cp -- "$STATE_DIR/holy-wood.built" "$prev/commit"
  fi
  (cd "$REPO_ROOT/packaging/arch" && run env PKGDEST="$CACHE_DIR/packages" BUILDDIR="$CACHE_DIR/build/makepkg" makepkg -f --noconfirm) || return 1
  ((DRY)) && { show_cmd sudo pacman -U "$pkgfile"; return 0; }
  [[ -f "$pkgfile" ]] || { err "built package not found: $pkgfile"; return 1; }
  local args=(pacman -U)
  # pacman itself asks before removing mugen-shell: never answered automatically.
  ((YES && !replacing)) && args+=(--noconfirm)
  run_root "install the holy-wood package" "${args[@]}" "$pkgfile"
}
