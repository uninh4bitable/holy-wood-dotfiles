#!/usr/bin/env bash
# Holy Wood's Dotfiles: Mugen Shell — installer for Arch Linux.
#
#   sudo pacman -S --needed git base-devel
#   git clone --depth 1 https://github.com/uninh4bitable/holy-wood-dotfiles.git ~/HolyWood
#   cd ~/HolyWood && ./install.sh
#
# Run it as your normal user: sudo is used only for the steps that need root, each one printed
# with its reason first. Safe to run again: finished work is detected and skipped, and an
# interrupted run continues with --resume. See ./install.sh --help and docs/INSTALLATION.md.
set -Eeuo pipefail
# A command failing outside a condition stops the installer: say which one, never silently.
trap 'err "unexpected failure (exit $?) at ${BASH_SOURCE[0]##*/}:$LINENO: $BASH_COMMAND"' ERR

REPO=$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")
# shellcheck source=installer/lib/common.sh
source "$REPO/installer/lib/common.sh"
# shellcheck source=system/lib/hw.sh
source "$REPO/system/lib/hw.sh"
# shellcheck source=system/lib/drivers.sh
source "$REPO/system/lib/drivers.sh"
# shellcheck source=installer/lib/packages.sh
source "$REPO/installer/lib/packages.sh"
# shellcheck source=installer/lib/userconf.sh
source "$REPO/installer/lib/userconf.sh"
# shellcheck source=installer/lib/services.sh
source "$REPO/installer/lib/services.sh"

usage() {
  cat << 'EOF'
Usage: ./install.sh [options]

  (no option)        interactive install of the full Holy Wood desktop
  -y, --yes          unattended: recommended choices and safe defaults. Questions whose "yes"
                     could destroy or replace something (another display manager, another
                     network manager, upstream's mugen-shell package, enabling [multilib],
                     rebuilding the initramfs) are answered "no" and listed as pending.
  -n, --dry-run      detect hardware and show the full plan and every command; change nothing
      --no-drivers   do not install or change graphics drivers or CPU microcode
      --no-sddm      do not install or enable SDDM (start Holy Wood with `holy-wood` on a TTY)
      --custom       choose the package groups instead of the full profile
      --with LIST    add groups (comma-separated): apps, terminal, files, gaming, input-method
      --without LIST remove groups from the profile
      --configs P    existing config files: keep | integrate | replace (backed up). Default:
                     ask; with --yes: keep
      --kb-layout L  keyboard layout for Hyprland (default: the system's X11 layout, else us)
      --resume       skip the phases already completed for this version
      --reuse-choices  answer the questions with the last run's choices (used by update.sh)
      --hw-report    print the hardware report and the driver plan, then exit
  -V, --version      print the version
  -h, --help         this help

Phases: preflight, hardware, choices, packages, AUR, upstream, holy-wood, drivers,
user configuration, services, verification. Log: ~/.local/state/holy-wood/logs/.
EOF
}

NO_DRIVERS=0 NO_SDDM=0 CUSTOM=0 RESUME=0 HW_ONLY=0 REUSE=0
CONFIG_POLICY='' KB_LAYOUT='' KB_VARIANT=''
WITH=() WITHOUT=()
split_list() { local IFS=,; read -ra _l <<< "$1"; printf '%s\n' "${_l[@]}"; }
while (($#)); do
  case "$1" in
    -y | --yes) YES=1 ;;
    -n | --dry-run) DRY=1 ;;
    --no-drivers) NO_DRIVERS=1 ;;
    --no-sddm) NO_SDDM=1 ;;
    --custom) CUSTOM=1 ;;
    --with) mapfile -t -O "${#WITH[@]}" WITH < <(split_list "${2:?--with needs a list}"); shift ;;
    --without) mapfile -t -O "${#WITHOUT[@]}" WITHOUT < <(split_list "${2:?--without needs a list}"); shift ;;
    --configs) CONFIG_POLICY=${2:?--configs needs keep, integrate or replace}; shift ;;
    --kb-layout) KB_LAYOUT=${2:?}; shift ;;
    --resume) RESUME=1 ;;
    --reuse-choices) REUSE=1 ;;
    --hw-report) HW_ONLY=1 ;;
    -V | --version) echo "holy-wood installer $HOLY_VERSION"; exit 0 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; echo >&2; die "unknown option: $1" ;;
  esac
  shift
done
case "$CONFIG_POLICY" in "" | keep | integrate | replace) ;; *) die "--configs must be keep, integrate or replace" ;; esac
for g in "${WITH[@]}" "${WITHOUT[@]}"; do
  case "$g" in apps | terminal | files | gaming | input-method) ;; *) die "unknown group '$g' (apps, terminal, files, gaming, input-method)" ;; esac
done

ALL_GROUPS=(core terminal files apps gaming)

# ------------------------------------------------------------------ hardware report only
if ((HW_ONLY)); then
  report=$(hw_report)
  printf '%s\n' "$report"
  echo "--- driver plan (gaming on)"
  drv_plan "$report" 1
  exit 0
fi

((DRY)) || state_init
if ((!DRY)); then
  LOG_FILE="$STATE_DIR/logs/install-$(date +%Y%m%dT%H%M%S).log"
  : > "$LOG_FILE"
fi
banner
((DRY)) && say "  ${C_Y}dry run${C_0}: nothing will be installed, enabled or written."
((YES)) && say "  ${C_Y}unattended${C_0}: recommended choices; risky questions are answered no."

finish() {
  local rc=$?
  sudo_keepalive_stop
  phase "∎" "summary"
  local d
  local label='done'
  ((DRY)) && label=planned
  for d in "${DONE[@]}"; do say "  ${C_G}$(printf '%-8s' "$label")${C_0} $d"; done
  for d in "${SKIPPED[@]}"; do say "  ${C_D}skipped${C_0}  $d"; done
  for d in "${PENDING[@]}"; do say "  ${C_Y}pending${C_0}  $d"; done
  for d in "${FAILED[@]}"; do say "  ${C_R}failed${C_0}   $d"; done
  if ((rc != 0)) || ((${#FAILED[@]})); then
    say ""
    say "  The installation stopped. Fix the problem above, then continue with: ./install.sh --resume"
  elif ((DRY)); then
    say ""
    say "  Dry run complete: nothing was changed. Run ./install.sh to install."
  else
    say ""
    say "  Holy Wood is installed. Reboot (required after driver changes), then:"
    ((NO_SDDM)) || say "    - pick ${C_B}Holy Wood${C_0} in the login screen, or"
    say "    - log in on a text console and type ${C_B}holy-wood${C_0}"
  fi
  [[ -n "$LOG_FILE" ]] && say "  log: $(pretty "$LOG_FILE")"
  exit "$rc"
}
trap finish EXIT

# A phase runs unless --resume finds it completed for this version.
run_phase() { # id title function
  local id=$1 title=$2 fn=$3
  phase "$id" "$title"
  if ((RESUME)) && phase_was_done "$id"; then ok "completed earlier (--resume)"; return 0; fi
  if "$fn"; then
    ((DRY)) || phase_done "$id"
    return 0
  fi
  note_fail "phase $id ($title)"
  exit 1
}

# ------------------------------------------------------------------ 1 preflight
p_preflight() {
  ((EUID != 0)) || die "run ./install.sh as your normal user, not as root (makepkg refuses root; sudo is used per step)"
  local osr="$SYSROOT/etc/os-release"
  [[ -r "$osr" ]] || osr="$SYSROOT/usr/lib/os-release"
  [[ -r "$osr" ]] || die "/etc/os-release is missing"
  # Read, not sourced: the file is data.
  os_field() { sed -n "s/^$1=//p" "$osr" | tr -d "\"'" | head -n1; }
  local id; id="$(os_field ID) $(os_field ID_LIKE)"
  [[ " $id " == *" arch "* ]] || die "Holy Wood needs Arch Linux (found: $id)"
  [[ "$(os_field ID)" == arch ]] || warn "Arch derivative ($id): supported only while it uses the official Arch repositories"
  [[ "$(uname -m)" == x86_64 ]] || die "Holy Wood supports x86_64 only (found $(uname -m))"
  ((BASH_VERSINFO[0] >= 5)) || die "bash 5 or newer is required"
  local c missing=()
  for c in pacman pacman-conf makepkg git sudo curl awk sed find realpath sha256sum flock; do command -v "$c" > /dev/null || missing+=("$c"); done
  if ((${#missing[@]})); then
    die "missing: ${missing[*]}. Install the base tools first: sudo pacman -S --needed git base-devel"
  fi
  ok "Arch Linux x86_64"

  if [[ -e "$SYSROOT/var/lib/pacman/db.lck" ]]; then
    die "pacman is locked (/var/lib/pacman/db.lck): another package manager is running. Wait for it; remove the lock only if none is"
  fi
  if grep -qw Never <<< "$(pacman-conf SigLevel 2> /dev/null)"; then
    warn "package signature checking is disabled in /etc/pacman.conf (SigLevel = Never)"
    warn "Holy Wood does not change it, but you should: https://wiki.archlinux.org/title/Pacman/Package_signing"
  fi

  local free_root free_home
  free_root=$(df -Pk / | awk 'NR==2 {print int($4/1048576)}')
  free_home=$(df -Pk "$HOME" | awk 'NR==2 {print int($4/1048576)}')
  ((free_root >= 6)) || die "only ${free_root} GiB free on /: at least 6 GiB are needed for the packages"
  ((free_home >= 4)) || die "only ${free_home} GiB free in your home: at least 4 GiB are needed for builds"
  ok "disk space: / ${free_root} GiB, home ${free_home} GiB free"

  if curl -fsS --max-time 15 -o /dev/null https://archlinux.org/ && curl -fsS --max-time 15 -o /dev/null https://aur.archlinux.org/; then
    ok "network: archlinux.org and the AUR reachable"
  else
    die "no network: archlinux.org or aur.archlinux.org did not answer"
  fi

  if ((DRY)); then
    sudo -n true 2> /dev/null && ok "sudo available" || say "  sudo will ask for your password when the real install starts"
  else
    say "  sudo is needed for pacman, services and the login shell; it asks once now."
    sudo -v || die "sudo failed: your user needs sudo rights (wheel group)"
    sudo_keepalive_start
    ok "sudo ready"
  fi
  [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && warn "running inside Hyprland: your session keeps running; Holy Wood is a separate session"
  return 0
}

# ------------------------------------------------------------------ 2 hardware
REPORT='' PLAN=''
p_hardware() {
  REPORT=$(hw_report)
  local v k
  say "  CPU       $(hw_get "$REPORT" cpu_vendor)$([[ "$(hw_get "$REPORT" virt)" != none ]] && echo " (virtual machine: $(hw_get "$REPORT" virt))")"
  while IFS= read -r v; do say "  GPU       ${v#*=}"; done < <(grep '^gpu[0-9]' <<< "$REPORT")
  say "  topology  $(hw_get "$REPORT" gpu_topology), $(hw_get "$REPORT" form_factor), batteries $(hw_get "$REPORT" batteries), backlights $(hw_get "$REPORT" backlights)"
  say "  running   kernel $(hw_get "$REPORT" running_kernel)"
  while IFS= read -r k; do say "  kernel    ${k#*=}"; done < <(grep '^kernel[0-9]' <<< "$REPORT")
  [[ "$(hw_get "$REPORT" kernel_count)" == 0 ]] && warn "no installed kernel found in /usr/lib/modules"
  [[ "$(hw_get "$REPORT" nvidia_loaded)" != none ]] && say "  NVIDIA    driver $(hw_get "$REPORT" nvidia_loaded) loaded"
  ((DRY)) || printf '%s\n' "$REPORT" > "$STATE_DIR/hardware.env"
  return 0
}

# ------------------------------------------------------------------ 3 choices
GROUPS_SEL=() SDDM=1 GAMING=0
p_choices() {
  local profile g
  ((NO_SDDM)) && SDDM=0
  if ((REUSE)) && [[ -f "$STATE_DIR/choices.env" ]]; then
    read -ra GROUPS_SEL <<< "$(load_choice groups core)"
    [[ "$(load_choice sddm 1)" == 1 ]] || { SDDM=0; NO_SDDM=1; }
    [[ "$(load_choice drivers 1)" == 1 ]] || NO_DRIVERS=1
    [[ -n "$CONFIG_POLICY" ]] || CONFIG_POLICY=$(load_choice configs keep)
    [[ -n "$KB_LAYOUT" ]] || { KB_LAYOUT=$(load_choice kb_layout us); KB_VARIANT=$(load_choice kb_variant ''); }
    profile=saved
  elif ((CUSTOM)); then profile=custom
  else profile=$(choose "Which installation?" "full (recommended: the complete Holy Wood desktop)" \
    "full (recommended: the complete Holy Wood desktop)" "custom (choose the parts)"); profile=${profile%% *}; fi
  if [[ "$profile" == saved ]]; then
    say "  using the choices of the last run ($(pretty "$STATE_DIR/choices.env"))"
  elif [[ "$profile" == full ]]; then
    GROUPS_SEL=("${ALL_GROUPS[@]}")
  else
    GROUPS_SEL=(core)
    ask "Terminal: kitty, zsh with Oh My Zsh and the Mugen prompt/tools?" y && GROUPS_SEL+=(terminal)
    ask "Files: Thunar with thumbnails and archives?" y && GROUPS_SEL+=(files)
    ask "Apps: Zen Browser, Legcord (Discord), Heroic Games Launcher?" y && GROUPS_SEL+=(apps)
    ask "Gaming: GameMode and 32-bit graphics libraries (needs [multilib])?" y && GROUPS_SEL+=(gaming)
    ask "Input method: fcitx5 (Japanese/Chinese/Korean input)?" n && GROUPS_SEL+=(input-method)
  fi
  for g in "${WITH[@]}"; do [[ " ${GROUPS_SEL[*]} " == *" $g "* ]] || GROUPS_SEL+=("$g"); done
  local keep=()
  for g in "${GROUPS_SEL[@]}"; do [[ " ${WITHOUT[*]} " == *" $g "* ]] || keep+=("$g"); done
  GROUPS_SEL=("${keep[@]}")
  [[ " ${GROUPS_SEL[*]} " == *" gaming "* ]] && GAMING=1

  if ((!NO_SDDM)) && [[ "$profile" != saved ]]; then
    if ask "Install SDDM as the graphical login (enabled for the next boot)?" y; then SDDM=1; else SDDM=0; fi
  fi

  PLAN=''
  if ((!NO_DRIVERS)); then
    PLAN=$(drv_plan "$REPORT" "$GAMING")
    say "  Drivers for this machine:"
    awk -F'\t' '$1=="pkg" || $1=="ucode" {printf "    %-26s %-5s %s\n", $2, $3, $4}' <<< "$PLAN" | tee -a "${LOG_FILE:-/dev/null}"
    awk -F'\t' '$1=="info" {print "    note: " $4}' <<< "$PLAN"
    while IFS=$'\t' read -r _ _ _ t; do warn "$t"; done < <(awk -F'\t' '$1=="warn"' <<< "$PLAN")
    if [[ "$profile" != saved ]] && ! ask "Install these drivers?" y; then NO_DRIVERS=1; PLAN=''; note_skip "drivers (declined)"; fi
  else
    note_skip "drivers (--no-drivers)"
  fi

  if [[ -z "$KB_LAYOUT" ]]; then
    KB_LAYOUT=$(localectl status 2> /dev/null | sed -n 's/^ *X11 Layout: //p' || true)
    KB_VARIANT=$(localectl status 2> /dev/null | sed -n 's/^ *X11 Variant: //p' || true)
    KB_LAYOUT=$(ask_text "Keyboard layout for Hyprland (xkb name, e.g. us, es, de, latam)" "${KB_LAYOUT:-us}")
  fi
  [[ "$KB_LAYOUT" =~ ^[a-z][a-z0-9_,()-]*$ ]] || die "invalid keyboard layout '$KB_LAYOUT'"

  if [[ -z "$CONFIG_POLICY" ]]; then
    local comps conflicts
    mapfile -t comps < <(userconf_components "${GROUPS_SEL[@]}")
    conflicts=$(userconf_conflicts "${comps[@]}")
    if [[ -n "$conflicts" ]]; then
      say "  These files already exist and differ from Holy Wood's:"
      sed 's/^/    /' <<< "$conflicts"
      CONFIG_POLICY=$(choose "What should happen to them?" keep \
        "replace" "integrate" "keep")
      say "    (replace: Holy Wood's version, yours backed up · integrate: kitty/zsh load Holy Wood's settings from your files · keep: untouched)"
    else
      CONFIG_POLICY=replace
    fi
  fi
  say "  profile: ${GROUPS_SEL[*]} · SDDM: $([[ $SDDM == 1 ]] && echo yes || echo no) · drivers: $([[ $NO_DRIVERS == 1 ]] && echo no || echo yes) · existing configs: $CONFIG_POLICY · keyboard: $KB_LAYOUT${KB_VARIANT:+ ($KB_VARIANT)}"
  ((DRY)) || save_choices "groups=${GROUPS_SEL[*]}" "sddm=$SDDM" "drivers=$((!NO_DRIVERS))" "configs=$CONFIG_POLICY" "kb_layout=$KB_LAYOUT" "kb_variant=$KB_VARIANT"
  ((DRY || REUSE)) || ask "Start the installation?" y || die "cancelled"
  return 0
}

# ------------------------------------------------------------------ 4 official packages
# Package lists for the chosen profile and driver plan. Computed on every run, also when
# --resume skips the phases that install them.
REPO_PKGS=() AUR_PKGS=()
plan_packages() {
  local groups=("${GROUPS_SEL[@]}")
  ((SDDM)) && groups+=(sddm)
  mapfile -t REPO_PKGS < <(pkgs_of repo "${groups[@]}")
  mapfile -t AUR_PKGS < <(pkgs_of aur "${groups[@]}")
  if [[ -n "$PLAN" ]]; then
    mapfile -t -O "${#REPO_PKGS[@]}" REPO_PKGS < <(drv_packages "$PLAN" repo)
    mapfile -t -O "${#AUR_PKGS[@]}" AUR_PKGS < <(drv_packages "$PLAN" aur)
  fi
  return 0
}

p_packages() {
  local p

  if [[ " ${REPO_PKGS[*]} " == *" lib32-"* ]] && ! multilib_enabled; then
    warn "the gaming/32-bit packages need the official [multilib] repository, which is disabled"
    if ask_explicit "Enable [multilib] in /etc/pacman.conf (a backup is kept)?" && enable_multilib; then
      note_done "enabled [multilib]"
    else
      local kept=() dropped=()
      for p in "${REPO_PKGS[@]}"; do if [[ "$p" == lib32-* ]]; then dropped+=("$p"); else kept+=("$p"); fi; done
      REPO_PKGS=("${kept[@]}")
      local akept=()
      for p in "${AUR_PKGS[@]}"; do if [[ "$p" == lib32-* ]]; then dropped+=("$p"); else akept+=("$p"); fi; done
      AUR_PKGS=("${akept[@]}")
      note_pending "32-bit packages skipped ([multilib] disabled): ${dropped[*]}"
    fi
  fi

  local missing
  mapfile -t missing < <(pkgs_missing "${REPO_PKGS[@]}" | awk '!s[$0]++')
  if ((${#missing[@]} == 0)); then ok "official packages: all ${#REPO_PKGS[@]} present"; return 0; fi
  say "  ${#missing[@]} official package(s) to install (with a full system upgrade, as Arch requires):"
  printf '%s\n' "${missing[@]}" | column -c "${COLUMNS:-100}" | sed 's/^/    /'
  pacman_install "install ${#missing[@]} official packages (full system upgrade)" "${missing[@]}" || return 1
  if ((!DRY)); then
    local still; still=$(pkgs_missing "${missing[@]}")
    [[ -z "$still" ]] || { err "still missing after pacman: $still"; return 1; }
    for p in "${missing[@]}"; do state_add_line packages.added "$p"; done
  fi
  note_done "installed ${#missing[@]} official packages"
}

# ------------------------------------------------------------------ 5 AUR
p_aur() {
  local missing p keep=()
  # 32-bit AUR packages (legacy NVIDIA) need [multilib] like the official ones.
  if ! multilib_enabled && ((!DRY)); then
    for p in "${AUR_PKGS[@]}"; do [[ "$p" == lib32-* ]] || keep+=("$p"); done
    AUR_PKGS=("${keep[@]}")
  fi
  mapfile -t missing < <(pkgs_missing "${AUR_PKGS[@]}" | awk '!s[$0]++')
  if ((${#missing[@]} == 0)); then
    ok "AUR packages: all present"
    # Later updates of AUR packages need a helper; install one if the user has none.
    aur_helper > /dev/null || paru_bootstrap
    return
  fi
  say "  AUR packages to build (checked on aur.archlinux.org first):"
  aur_check "${missing[@]}" || { err "an AUR package failed the provenance check (see above)"; return 1; }
  paru_bootstrap || { err "could not install paru"; return 1; }
  aur_install "${missing[@]}" || return 1
  if ((!DRY)); then
    local still; still=$(pkgs_missing "${missing[@]}")
    [[ -z "$still" ]] || { err "still missing after the AUR build: $still"; return 1; }
    for p in "${missing[@]}"; do state_add_line packages.added "$p"; done
  fi
  note_done "built and installed ${#missing[@]} AUR package(s)"
}

# ------------------------------------------------------------------ 6 upstream
p_upstream() {
  if pacman -Q mugen-ai mugen-audio > /dev/null 2>&1; then ok "mugen-ai and mugen-audio installed"; return 0; fi
  upstream_install || return 1
  ((DRY)) || { state_add_line packages.added mugen-ai; state_add_line packages.added mugen-audio; }
  note_done "built mugen-ai and mugen-audio (upstream, pinned commit)"
}

# ------------------------------------------------------------------ 7 holy-wood
p_holywood() {
  local head built=''
  head=$(git -C "$REPO" rev-parse HEAD 2> /dev/null || echo unknown)
  [[ -f "$STATE_DIR/holy-wood.built" ]] && built=$(< "$STATE_DIR/holy-wood.built")
  if pacman -Q holy-wood > /dev/null 2>&1 && [[ "$(pacman -Q holy-wood | awk '{print $2}')" == "$HOLY_VERSION-"* && "$built" == "$head" ]] && git -C "$REPO" diff --quiet HEAD 2> /dev/null; then
    ok "holy-wood $HOLY_VERSION installed from this checkout"
    return 0
  fi
  holywood_install || return 1
  ((DRY)) || { printf '%s\n' "$head" > "$STATE_DIR/holy-wood.built"; state_add_line packages.added holy-wood; }
  note_done "installed holy-wood $HOLY_VERSION"
}

# ------------------------------------------------------------------ 8 drivers
p_drivers() {
  if [[ -z "$PLAN" ]]; then ok "no driver changes"; return 0; fi
  if grep -q $'^verify\tnvidia-modules' <<< "$PLAN"; then
    if ((DRY)); then show_cmd "modinfo -k <each kernel> nvidia; dkms status"; else verify_nvidia_modules || return 1; fi
  fi
  local ucode
  ucode=$(awk -F'\t' '$1=="ucode" {print $2}' <<< "$PLAN")
  if [[ -n "$ucode" ]] && ((!DRY)); then
    if grep -qE '^HOOKS=.*\bmicrocode\b' "$SYSROOT/etc/mkinitcpio.conf" 2> /dev/null; then
      say "  $ucode is installed; mkinitcpio's microcode hook adds it to each initramfs when it is rebuilt."
      if ask_explicit "Rebuild the initramfs now (sudo mkinitcpio -P) so it applies at next boot?"; then
        run_root "rebuild every initramfs (adds $ucode)" mkinitcpio -P && note_done "initramfs rebuilt with $ucode"
      else
        note_pending "$ucode applies after the next initramfs rebuild (sudo mkinitcpio -P, or the next kernel update)"
      fi
    else
      note_pending "$ucode installed: load it from your bootloader or initramfs (no mkinitcpio microcode hook found); see docs/HARDWARE.md"
    fi
  fi
  grep -q $'^pkg\tnvidia' <<< "$PLAN" && note_pending "reboot to load the NVIDIA kernel module"
  return 0
}

verify_nvidia_modules() {
  local base ver headers bad=0
  while read -r base ver headers; do
    [[ -n "$base" ]] || continue
    if modinfo -k "$ver" nvidia > /dev/null 2>&1; then ok "NVIDIA module present for $base ($ver)"
    elif [[ "$headers" == missing ]]; then warn "no NVIDIA module for $base ($ver): no headers (expected)"
    else err "no NVIDIA module for $base ($ver)"; bad=1; fi
  done < <(_drv_kernels "$REPORT")
  if command -v dkms > /dev/null; then dkms status 2> /dev/null | sed 's/^/    dkms: /' | tee -a "${LOG_FILE:-/dev/null}"; fi
  ((bad == 0)) || { err "the NVIDIA module did not build for every kernel (see dkms status above and the log)"; return 1; }
}

# ------------------------------------------------------------------ 9 user configuration
p_userconf() {
  local comps
  mapfile -t comps < <(userconf_components "${GROUPS_SEL[@]}")
  userconf_apply "$CONFIG_POLICY" "${comps[@]}" || return 1
  userconf_local_lua "$KB_LAYOUT" "$KB_VARIANT" || return 1
  if [[ " ${GROUPS_SEL[*]} " == *" terminal "* ]]; then
    oh_my_zsh_install || return 1
    login_shell_zsh
  fi
  command -v xdg-user-dirs-update > /dev/null && run xdg-user-dirs-update
  if command -v holy-wood-sync > /dev/null; then
    if ((DRY)); then run holy-wood-sync --dry-run; else run holy-wood-sync || return 1; fi
  else
    ((DRY)) && say "  [dry-run] holy-wood-sync runs once the package is installed"
  fi
  ((GAMING)) && services_gamemode_group
  note_done "user configuration ($CONFIG_POLICY)"
}

# ------------------------------------------------------------------ 10 services
p_services() {
  if ! systemd_running; then
    note_pending "systemd is not running here (container?): enable NetworkManager, bluetooth and sddm on the real system"
    return 0
  fi
  services_network || return 1
  services_bluetooth || return 1
  services_power
  if ((SDDM)); then services_sddm || return 1; else note_skip "SDDM (not selected): start Holy Wood with 'holy-wood' on a TTY"; fi
  return 0
}

# ------------------------------------------------------------------ 11 verification
p_verify() {
  if ((DRY)); then show_cmd ./doctor.sh; return 0; fi
  if "$REPO/doctor.sh" --installer; then note_done "verification passed (./doctor.sh)"
  else note_pending "doctor reported problems: run ./doctor.sh for details"; fi
  return 0
}

run_phase 1 "preflight" p_preflight
run_phase 2 "hardware" p_hardware
# Choices are asked on every run (also with --resume): later phases need them.
phase 3 "choices"; p_choices; plan_packages
run_phase 4 "official packages" p_packages
run_phase 5 "AUR packages" p_aur
run_phase 6 "upstream Mugen Shell (mugen-ai, mugen-audio)" p_upstream
run_phase 7 "holy-wood package" p_holywood
run_phase 8 "drivers" p_drivers
run_phase 9 "user configuration" p_userconf
run_phase 10 "services" p_services
run_phase 11 "verification" p_verify
