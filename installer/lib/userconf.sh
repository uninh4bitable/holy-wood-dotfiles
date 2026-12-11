#!/usr/bin/env bash
# Holy Wood installer: files in the user's home. Sourced after common.sh.
#
# Pre-existing configuration is handled by one policy, chosen by the user:
#   keep       existing files stay as they are; only missing ones are created
#   integrate  like keep, but kitty and zsh load Holy Wood's settings from your own files
#              (an include/source line, added once, backed up first)
#   replace    Holy Wood's version replaces yours; each file is backed up first
#              (installer/rollback.sh --restore last --apply undoes it)
# Holy Wood's Hyprland configuration never touches ~/.config/hypr: it lives in
# ~/.config/holy-wood/hypr, so an existing Hyprland setup keeps working in its own session.

DEPLOY="$REPO_ROOT/installer/deploy.sh"
INTEGRATE_MARK='holy-wood-integration'

# Components for the chosen package groups.
userconf_components() { # group...
  local groups=" $* " comps=(hypr-user shell-settings cava gtk)
  [[ "$groups" == *" terminal "* ]] && comps+=(kitty starship fastfetch zsh)
  [[ "$groups" == *" gaming "* ]] && comps+=(gamemode)
  printf '%s\n' "${comps[@]}"
}

# Targets that exist and differ from Holy Wood's version (deploy plan status CONFLICT).
userconf_conflicts() { # component...
  local args=() c out rc=0
  for c in "$@"; do args+=(-c "$c"); done
  # Exit 2 means "conflicts found", which is an answer here, not an error.
  out=$(NO_COLOR=1 "$DEPLOY" --dry-run "${args[@]}" 2>&1) || rc=$?
  ((rc == 0 || rc == 2)) || { err "planning the user files failed: $(tail -n1 <<< "$out")"; return 1; }
  awk '$1=="CONFLICT" {print $3}' <<< "$out"
}

_backup_once() { # file -> copy under the state dir before an in-place edit
  local f=$1 dir
  dir="$STATE_DIR/backups/integrate-$(date +%Y%m%d)"
  mkdir -p "$dir"
  cp -p -- "$f" "$dir/$(basename -- "$f").$(date +%H%M%S)"
}

integrate_kitty() {
  local conf="$USER_CONFIG/kitty/kitty.conf"
  [[ -f "$conf" ]] || return 0
  grep -q "$INTEGRATE_MARK" "$conf" && { ok "kitty already loads holy-wood.conf"; return 0; }
  run "$DEPLOY" --apply -c kitty-include || return 1
  ((DRY)) && { show_cmd "prepend 'include holy-wood.conf' to $(pretty "$conf")"; return 0; }
  _backup_once "$conf"
  # First line: kitty reads top to bottom, so your own settings below still win.
  { printf 'include holy-wood.conf  # %s: Holy Wood defaults; your settings below win\n' "$INTEGRATE_MARK"; cat -- "$conf"; } > "$conf.holy-wood-tmp"
  mv -f -- "$conf.holy-wood-tmp" "$conf"
  ok "kitty: your kitty.conf now includes Holy Wood's (holy-wood.conf)"
}

integrate_zsh() {
  local rc="$HOME/.zshrc"
  [[ -f "$rc" ]] || return 0
  grep -q "$INTEGRATE_MARK" "$rc" && { ok "$(pretty "$rc") already loads the Mugen zsh setup"; return 0; }
  ((DRY)) && { show_cmd "append the Mugen zsh setup to ~/.zshrc"; return 0; }
  _backup_once "$rc"
  printf '\n# %s: Mugen Shell zsh setup shipped by Holy Wood (remove these lines to opt out)\n[[ -r /usr/share/holy-wood/zsh/mugen-shell.zshrc ]] && source /usr/share/holy-wood/zsh/mugen-shell.zshrc  # %s\n' \
    "$INTEGRATE_MARK" "$INTEGRATE_MARK" >> "$rc"
  ok "zsh: $(pretty "$rc") now sources the Mugen zsh setup"
}

# Removes integration lines (uninstall). Prints what it changed.
unintegrate() {
  local f
  for f in "$USER_CONFIG/kitty/kitty.conf" "$HOME/.zshrc"; do
    [[ -f "$f" ]] && grep -q "$INTEGRATE_MARK" "$f" || continue
    if ((DRY)); then show_cmd "remove Holy Wood lines from $(pretty "$f")"; continue; fi
    _backup_once "$f"
    grep -v "$INTEGRATE_MARK" "$f" > "$f.holy-wood-tmp" && mv -f -- "$f.holy-wood-tmp" "$f"
    ok "removed Holy Wood lines from $(pretty "$f")"
  done
}

userconf_apply() { # policy component...
  local policy=$1; shift
  local args=() c conflicts
  for c in "$@"; do args+=(-c "$c"); done
  conflicts=$(userconf_conflicts "$@")
  if ((DRY)); then
    # The deploy plan is read-only: show it for real.
    say "  user files (policy: $policy):"
    NO_COLOR=1 "$DEPLOY" --dry-run "${args[@]}" 2>&1 | grep -vE '^(IN_SYNC|dry run)' | sed 's/^/    /'
    return 0
  fi
  case "$policy" in
    replace)
      run "$DEPLOY" --apply --force --no-reload "${args[@]}" || return 1
      if [[ -n "$conflicts" ]]; then note_done "replaced $(grep -c . <<< "$conflicts") existing file(s), each backed up (installer/rollback.sh --list)"; fi
      ;;
    keep | integrate)
      # Exit 2 = conflicts left in place, which is what "keep" means.
      local rc=0
      run "$DEPLOY" --apply --no-reload "${args[@]}" || rc=$?
      ((rc == 0 || rc == 2)) || return 1
      if [[ "$policy" == integrate ]]; then
        if grep -q '/kitty/kitty.conf$' <<< "$conflicts"; then integrate_kitty || return 1; fi
        if grep -q '/\.zshrc$' <<< "$conflicts"; then integrate_zsh || return 1; fi
      fi
      if [[ -n "$conflicts" ]]; then
        while IFS= read -r c; do [[ -n "$c" ]] && note_skip "kept your $c"; done <<< "$conflicts"
      fi
      ;;
    *) err "unknown config policy: $policy"; return 1 ;;
  esac
}

# configs/local.lua: monitors, GPU environment, keyboard. Written once, never overwritten.
userconf_local_lua() { # kb_layout kb_variant
  local dst="$USER_CONFIG/holy-wood/hypr/configs/local.lua" out
  if [[ -e "$dst" ]]; then ok "$(pretty "$dst") exists (kept)"; return 0; fi
  local args=()
  [[ -n "${1:-}" ]] && args+=(--kb-layout "$1" --kb-variant "${2:-}")
  out=$("$REPO_ROOT/system/lib/gen-local-lua" "${args[@]}") || return 1
  if ((DRY)); then show_cmd "write $(pretty "$dst")"; sed 's/^/      /' <<< "$out"; return 0; fi
  mkdir -p "$(dirname -- "$dst")"
  printf '%s\n' "$out" > "$dst.holy-wood-tmp" && mv -f -- "$dst.holy-wood-tmp" "$dst"
  ok "wrote $(pretty "$dst") from detected hardware"
}

oh_my_zsh_install() {
  [[ -d "$HOME/.oh-my-zsh" ]] && { ok "Oh My Zsh present"; return 0; }
  # A plain clone: the project's curl|sh installer is not used.
  run git clone --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"
}

login_shell_zsh() {
  local current zsh
  zsh=$(command -v zsh || echo /usr/bin/zsh)
  current=$(getent passwd "$ME" | cut -d: -f7)
  [[ "$current" == */zsh ]] && { ok "login shell is zsh"; return 0; }
  if ask "Make zsh your login shell (currently ${current##*/})?" y; then
    run_root "change the login shell of $ME to zsh" chsh -s "$zsh" "$ME" && note_done "login shell: zsh"
  else
    note_skip "login shell stays ${current##*/}"
  fi
}
