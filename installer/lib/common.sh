#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2088  # globals are used by the scripts that source this; "~/" is display text
# Holy Wood installer: shared helpers (output, prompts, command execution, state). Sourced.
#
# Conventions
#   run CMD...        runs as the user; printed first; skipped (only printed) in --dry-run
#   run_root WHY CMD  runs with sudo; printed with its reason first; skipped in --dry-run
#   ask Q [default]   yes/no; --yes answers with the default; no TTY answers the default too
# Nothing here hides a failure: callers decide, and every failure is logged.

REPO_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
HOLY_VERSION=$(cat "$REPO_ROOT/VERSION" 2> /dev/null || echo unknown)

xdg_dir() { [[ "${1:-}" == /* ]] && printf '%s' "$1" || printf '%s' "$2"; }
USER_CONFIG=$(xdg_dir "${XDG_CONFIG_HOME:-}" "$HOME/.config")
STATE_DIR="$(xdg_dir "${XDG_STATE_HOME:-}" "$HOME/.local/state")/holy-wood"
CACHE_DIR="$(xdg_dir "${XDG_CACHE_HOME:-}" "$HOME/.cache")/holy-wood"

# Prefix for reading system files (/etc, /run, /sys, /var). Empty on a real system; the test
# suite points it at a sandbox so the installer's decisions can be exercised safely.
SYSROOT="${HOLY_WOOD_TEST_ROOT:-}"

# The invoking user (not $USER, which a minimal environment may lack).
ME=$(id -un)

DRY=${DRY:-0}
YES=${YES:-0}
LOG_FILE=''

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  C_R=$'\e[38;5;161m' C_RD=$'\e[38;5;88m' C_G=$'\e[32m' C_Y=$'\e[33m' C_D=$'\e[2m' C_B=$'\e[1m' C_0=$'\e[0m'
else
  C_R='' C_RD='' C_G='' C_Y='' C_D='' C_B='' C_0=''
fi

# Everything printed also goes to the log, without colour codes.
_log() { [[ -n "$LOG_FILE" ]] && printf '%s %s\n' "$(date +%T)" "$*" | sed 's/\x1b\[[0-9;]*m//g' >> "$LOG_FILE"; return 0; }
say() { printf '%s\n' "$*"; _log "$*"; }
info() { printf '%s::%s %s\n' "$C_R" "$C_0" "$*"; _log ":: $*"; }
ok() { printf '  %s✓%s %s\n' "$C_G" "$C_0" "$*"; _log "  ok $*"; }
warn() { printf '  %s!%s %s\n' "$C_Y" "$C_0" "$*" >&2; _log "  warn $*"; }
err() { printf '%serror:%s %s\n' "$C_R" "$C_0" "$*" >&2; _log "error $*"; }
die() { err "$*"; [[ -n "$LOG_FILE" ]] && printf '  log: %s\n' "$(pretty "$LOG_FILE")" >&2; exit 1; }
pretty() { local p=$1; [[ "$p" == "$HOME"/* ]] && p="~/${p#"$HOME"/}"; printf '%s' "$p"; }

phase() { # number title
  printf '\n%s%s━━ %s · %s%s\n' "$C_B" "$C_RD" "$1" "$2" "$C_0"
  _log "== phase $1 $2"
}

banner() {
  printf '%s' "$C_R"
  cat << 'EOF'

   ╻ ╻┏━┓╻  ╻ ╻   ╻ ╻┏━┓┏━┓╺┳┓
   ┣━┫┃ ┃┃  ┗┳┛   ┃╻┃┃ ┃┃ ┃ ┃┃
   ╹ ╹┗━┛┗━╸ ╹    ┗┻┛┗━┛┗━┛╺┻┛
EOF
  printf '%s   Holy Wood'"'"'s Dotfiles: Mugen Shell  %s%s\n' "$C_D" "$HOLY_VERSION" "$C_0"
  printf '%s   a Hyprland desktop built on Mugen Shell by tmy7533018%s\n\n' "$C_D" "$C_0"
}

# ---------------------------------------------------------------- prompts
HAVE_TTY=0
[[ -t 0 ]] && HAVE_TTY=1

ask() { # question [y|n default] -> 0 yes / 1 no
  local q=$1 def=${2:-n} a hint='[y/N]'
  [[ "$def" == y ]] && hint='[Y/n]'
  if ((YES)) || ((!HAVE_TTY)); then
    _log "ask: $q -> default $def"
    [[ "$def" == y ]]
    return
  fi
  read -r -p "  ${C_B}?${C_0} $q $hint " a
  _log "ask: $q -> ${a:-default $def}"
  [[ -z "$a" ]] && a=$def
  [[ "$a" =~ ^[Yy]([Ee][Ss])?$ ]]
}

# A question whose "yes" may be destructive or ambiguous: --yes never answers it.
ask_explicit() { # question -> 0 only when a human typed yes
  local q=$1 a
  if ((YES)) || ((!HAVE_TTY)); then
    _log "ask_explicit: $q -> no (needs a person)"
    return 1
  fi
  read -r -p "  ${C_B}?${C_0} $q [y/N] " a
  _log "ask_explicit: $q -> ${a:-no}"
  [[ "$a" =~ ^[Yy]([Ee][Ss])?$ ]]
}

choose() { # question default option... -> prints the chosen option
  local q=$1 def=$2 i a; shift 2
  local opts=("$@")
  if ((YES)) || ((!HAVE_TTY)); then _log "choose: $q -> $def"; printf '%s' "$def"; return 0; fi
  {
    printf '  %s?%s %s\n' "$C_B" "$C_0" "$q"
    for i in "${!opts[@]}"; do
      printf '    %s%d)%s %s%s\n' "$C_R" "$((i + 1))" "$C_0" "${opts[$i]}" "$([[ "${opts[$i]}" == "$def" ]] && printf ' %s(default)%s' "$C_D" "$C_0")"
    done
  } >&2
  while :; do
    read -r -p "    choice: " a
    [[ -z "$a" ]] && { _log "choose: $q -> $def"; printf '%s' "$def"; return 0; }
    if [[ "$a" =~ ^[0-9]+$ ]] && ((a >= 1 && a <= ${#opts[@]})); then
      _log "choose: $q -> ${opts[$((a - 1))]}"
      printf '%s' "${opts[$((a - 1))]}"
      return 0
    fi
  done
}

ask_text() { # question default -> prints the answer
  local q=$1 def=$2 a
  if ((YES)) || ((!HAVE_TTY)); then printf '%s' "$def"; return 0; fi
  read -r -p "  ${C_B}?${C_0} $q [${def:-none}] " a
  printf '%s' "${a:-$def}"
}

# ---------------------------------------------------------------- execution
show_cmd() { local s; s=$(printf ' %q' "$@"); printf '  %s$%s%s\n' "$C_D" "$s" "$C_0"; _log "  \$$s"; }

run() {
  show_cmd "$@"
  ((DRY)) && return 0
  if [[ -n "$LOG_FILE" ]]; then
    "$@" 2>&1 | tee -a "$LOG_FILE"
    return "${PIPESTATUS[0]}"
  fi
  "$@"
}

run_root() { # why cmd...
  local why=$1; shift
  printf '  %sroot%s %s\n' "$C_Y" "$C_0" "$why"
  _log "  root: $why"
  show_cmd sudo "$@"
  ((DRY)) && return 0
  if [[ -n "$LOG_FILE" ]]; then
    sudo "$@" 2>&1 | tee -a "$LOG_FILE"
    return "${PIPESTATUS[0]}"
  fi
  sudo "$@"
}

# Keeps the sudo timestamp fresh during long builds, so a prompt never appears mid-way.
SUDO_KEEPALIVE_PID=''
sudo_keepalive_start() {
  ((DRY)) && return 0
  ( while sleep 50; do sudo -n -v 2> /dev/null || exit 0; kill -0 "$$" 2> /dev/null || exit 0; done ) &
  SUDO_KEEPALIVE_PID=$!
}
sudo_keepalive_stop() { [[ -n "$SUDO_KEEPALIVE_PID" ]] && kill "$SUDO_KEEPALIVE_PID" 2> /dev/null; SUDO_KEEPALIVE_PID=''; return 0; }

# ---------------------------------------------------------------- summary
DONE=() PENDING=() SKIPPED=() FAILED=()
note_done() { DONE+=("$*"); _log "done: $*"; }
note_pending() { PENDING+=("$*"); _log "pending: $*"; }
note_skip() { SKIPPED+=("$*"); _log "skipped: $*"; }
note_fail() { FAILED+=("$*"); _log "FAILED: $*"; }

# ---------------------------------------------------------------- state
# Plain files under ~/.local/state/holy-wood (never in the repository):
#   choices.env       answers of the last run (reused by update.sh and --resume)
#   packages.added    packages this installer installed that were missing before (uninstall)
#   services.added    services this installer enabled (uninstall)
#   phases.done       phase markers of the current version (resume)
#   hardware.env      the last hardware report (local only)
state_init() {
  ((DRY)) && return 0
  mkdir -p "$STATE_DIR/logs"
  chmod 700 "$STATE_DIR"
}
state_add_line() { # file line (unique)
  ((DRY)) && return 0
  local f="$STATE_DIR/$1"
  touch "$f"
  grep -qxF -- "$2" "$f" || printf '%s\n' "$2" >> "$f"
}
# Markers are per checkout state (version, commit and local edits): --resume after a pull or an
# edit re-runs every phase instead of trusting work done for other files.
phase_key() {
  local head dirty=''
  head=$(git -C "$REPO_ROOT" rev-parse HEAD 2> /dev/null || echo nogit)
  git -C "$REPO_ROOT" diff --quiet HEAD 2> /dev/null || dirty=+$(git -C "$REPO_ROOT" diff HEAD 2> /dev/null | sha256sum | cut -c1-12)
  printf '%s@%s%s' "$HOLY_VERSION" "${head:0:12}" "$dirty"
}
PHASE_KEY=''
phase_done() { [[ -n "$PHASE_KEY" ]] || PHASE_KEY=$(phase_key); state_add_line phases.done "$PHASE_KEY $1"; }
phase_was_done() {
  [[ -n "$PHASE_KEY" ]] || PHASE_KEY=$(phase_key)
  [[ -f "$STATE_DIR/phases.done" ]] && grep -qxF -- "$PHASE_KEY $1" "$STATE_DIR/phases.done"
}

save_choices() { # name=value ...
  ((DRY)) && return 0
  local tmp; tmp=$(mktemp "$STATE_DIR/.choices.XXXXXX")
  printf '%s\n' "# Holy Wood installer choices ($(date -Is))" "$@" > "$tmp"
  mv -f "$tmp" "$STATE_DIR/choices.env"
}
load_choice() { # name default
  local v=''
  [[ -f "$STATE_DIR/choices.env" ]] && v=$(sed -n "s/^$1=//p" "$STATE_DIR/choices.env" | tail -n1)
  printf '%s' "${v:-$2}"
}
