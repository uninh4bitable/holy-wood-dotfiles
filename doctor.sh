#!/usr/bin/env bash
# Holy Wood health check. Read-only: it never installs, enables or writes anything.
# Usage: ./doctor.sh [--quick] [--installer]
#   --quick      skip the slower checks (Hyprland config verification)
#   --installer  called at the end of install.sh: problems only, exit 1 on failures
set -uo pipefail
REPO=$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")
# shellcheck source=installer/lib/common.sh
source "$REPO/installer/lib/common.sh"
# shellcheck source=system/lib/hw.sh
source "$REPO/system/lib/hw.sh"
# shellcheck source=installer/lib/packages.sh
source "$REPO/installer/lib/packages.sh"

QUICK=0 QUIET=0
for a in "$@"; do
  case "$a" in
    --quick) QUICK=1 ;;
    --installer) QUIET=1 ;;
    -h | --help) sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

SHARE=/usr/share/holy-wood
UL="$USER_CONFIG/holy-wood"
FAILS=0 WARNS=0
pass() { ((QUIET)) || printf '  %sok%s    %-12s %s\n' "$C_G" "$C_0" "$1" "$2"; }
note() { ((QUIET)) || printf '  %sinfo%s  %-12s %s\n' "$C_D" "$C_0" "$1" "$2"; }
wn() { printf '  %swarn%s  %-12s %s\n' "$C_Y" "$C_0" "$1" "$2"; WARNS=$((WARNS + 1)); }
bad() { printf '  %sFAIL%s  %-12s %s\n' "$C_R" "$C_0" "$1" "$2"; FAILS=$((FAILS + 1)); }

# ------------------------------------------------------------------ packages
groups=(core)
if [[ -f "$STATE_DIR/choices.env" ]]; then read -ra groups <<< "$(load_choice groups core)"; fi
missing=()
for src in repo aur upstream local; do
  while IFS= read -r p; do pacman -T "$p" > /dev/null 2>&1 || missing+=("$p"); done < <(pkgs_of "$src" "${groups[@]}")
done
if ((${#missing[@]})); then bad packages "missing: ${missing[*]} (./install.sh --resume)"; else pass packages "all packages of the profile (${groups[*]}) present"; fi

if pacman -Q holy-wood > /dev/null 2>&1; then
  inst=$(pacman -Q holy-wood | awk '{print $2}')
  if [[ "${inst%-*}" == "$HOLY_VERSION" ]]; then pass holy-wood "holy-wood $inst"
  else wn holy-wood "installed $inst, this checkout is $HOLY_VERSION (./update.sh)"; fi
  # Files changed after installation (pacman's own check, mtime/size).
  changed=$(pacman -Qkk holy-wood 2>&1 | grep -c '^warning: holy-wood:' || true)
  ((changed)) && wn holy-wood "$changed packaged file(s) differ from the package (pacman -Qkk holy-wood)"
fi
if pacman -Q mugen-shell > /dev/null 2>&1; then
  if pacman -Q holy-wood > /dev/null 2>&1; then bad conflict "upstream mugen-shell is installed next to holy-wood"
  else note upstream "upstream mugen-shell is installed: ./install.sh offers to replace it"; fi
fi

# ------------------------------------------------------------------ session
[[ -x /usr/bin/holy-wood ]] && pass session "holy-wood launcher installed" || bad session "/usr/bin/holy-wood missing"
[[ -f /usr/share/wayland-sessions/holy-wood.desktop ]] && pass session "'Holy Wood' listed in /usr/share/wayland-sessions" || bad session "session entry missing"
if command -v holy-wood > /dev/null; then
  out=$(HOLY_WOOD_ALLOW_NESTED=1 holy-wood --check 2>&1) && pass session "launcher preflight passes" || bad session "launcher preflight: $(tail -n1 <<< "$out")"
fi
dm=$(basename -- "$(readlink /etc/systemd/system/display-manager.service 2> /dev/null)" 2> /dev/null)
note login "display manager: ${dm:-none (start with 'holy-wood' on a TTY)}"

# ------------------------------------------------------------------ user layer
qs="$USER_CONFIG/quickshell/mugen-shell"
if [[ -L "$qs" && ! -e "$qs" ]]; then bad shell "$(pretty "$qs") is a dangling link (run holy-wood-sync)"
elif [[ -L "$qs" && "$(readlink "$qs")" == "$SHARE/shell" ]]; then pass shell "$(pretty "$qs") -> $SHARE/shell"
elif [[ -e "$qs" ]]; then wn shell "$(pretty "$qs") is not Holy Wood's shell (a checkout or another config): Holy Wood uses it"
else note shell "$(pretty "$qs") is created at first login (holy-wood-sync)"; fi
for f in hypr/configs/local.lua matugen/config.toml; do
  [[ -f "$UL/$f" ]] && pass user-layer "$(pretty "$UL/$f")" || note user-layer "$(pretty "$UL/$f") not created yet (first login)"
done

# The session skips a user file that does not load (and notifies); this says which and why.
if command -v luac > /dev/null; then
  for f in "$UL"/hypr/configs/*.lua "$UL/hypr/colors.lua"; do
    [[ -f "$f" ]] || continue
    if out=$(luac -p -- "$f" 2>&1); then pass lua "$(pretty "$f") parses"
    else bad lua "$(pretty "$f"), line ${out#*.lua:}"; fi
  done
fi

plan=$(NO_COLOR=1 "$REPO/installer/deploy.sh" --dry-run 2>&1); rc=$?
summary=$(grep -o 'plan: .*' <<< "$plan")
case $rc in
  0)
    if [[ "$summary" =~ (CREATE|UPDATE)= ]]; then wn configs "Holy Wood files not installed or not updated yet: ${summary#plan: } (./update.sh --no-pull)"
    else pass configs "${summary#plan: }"; fi ;;
  2) note configs "some files differ from Holy Wood's and are kept as yours (installer/deploy.sh --diff)" ;;
  *) bad configs "planning failed: $(tail -n1 <<< "$plan")" ;;
esac

# ------------------------------------------------------------------ Hyprland
if ((!QUICK)) && command -v Hyprland > /dev/null && [[ -f "$SHARE/hypr/hyprland.lua" ]]; then
  out=$(MUGEN_HYPR_DIR="$UL/hypr" timeout 60 Hyprland --verify-config -c "$SHARE/hypr/hyprland.lua" 2>&1); vrc=$?
  if ((vrc == 0)) && ! grep -qiE '^\s*(error|config error)' <<< "$out"; then pass hyprland "configuration verifies (Hyprland $(Hyprland --version 2> /dev/null | awk 'NR==1 {print $2}'))"
  else bad hyprland "configuration does not verify: $(grep -iE 'error' <<< "$out" | head -n1)"; fi
fi

# ------------------------------------------------------------------ user services
if systemctl --user show-environment > /dev/null 2>&1; then
  for u in mugen-shell.service mugen-display.service mugen-ai.service; do
    st=$(systemctl --user is-enabled "$u" 2> /dev/null)
    case "$st" in
      enabled) pass units "$u enabled" ;;
      "") note units "$u not installed yet" ;;
      *) note units "$u $st (enabled at the first Holy Wood login)" ;;
    esac
  done
  failed=$(systemctl --user --failed --no-legend --plain 2> /dev/null | awk '$1 ~ /^(mugen-|hypridle)/ {print $1}')
  [[ -n "$failed" ]] && bad units "failed: $failed (journalctl --user -u <unit>)"
fi

# ------------------------------------------------------------------ system services
if [[ -d /run/systemd/system ]]; then
  systemctl is-enabled --quiet NetworkManager.service 2> /dev/null && pass network "NetworkManager enabled" || wn network "NetworkManager not enabled: the Wi-Fi panel needs it"
  if compgen -G '/sys/class/bluetooth/hci*' > /dev/null; then
    systemctl is-enabled --quiet bluetooth.service 2> /dev/null && pass bluetooth "enabled" || wn bluetooth "adapter present, bluetooth.service not enabled"
  fi
  for u in tlp.service auto-cpufreq.service; do
    systemctl is-enabled --quiet "$u" 2> /dev/null && wn power "$u conflicts with power-profiles-daemon (Power Profiles panel)"
  done
fi
command -v pw-cli > /dev/null && { systemctl --user is-active --quiet pipewire.socket 2> /dev/null || systemctl --user is-active --quiet pipewire.service 2> /dev/null; } && pass audio "PipeWire running" || note audio "PipeWire not running in this session"

# ------------------------------------------------------------------ graphics
report=$(hw_report)
if (($(hw_get "$report" gpu_nvidia) > 0)); then
  loaded=$(hw_get "$report" nvidia_loaded)
  if [[ "$loaded" == none ]]; then
    [[ -d /sys/module/nouveau ]] && note nvidia "nouveau in use" || wn nvidia "NVIDIA GPU without a loaded driver (reboot pending?)"
  else
    pass nvidia "driver $loaded loaded"
    [[ "$(cat /sys/module/nvidia_drm/parameters/modeset 2> /dev/null)" == Y ]] && pass nvidia "nvidia_drm modeset on" || bad nvidia "nvidia_drm modeset is off: Hyprland needs it (default since 560; check modprobe.d)"
  fi
  while read -r base ver headers; do
    [[ -n "$base" ]] || continue
    modinfo -k "$ver" nvidia > /dev/null 2>&1 && pass kernels "NVIDIA module for $base ($ver)" || wn kernels "no NVIDIA module for $base ($ver): that kernel boots without the NVIDIA driver"
  done < <(sed -n 's/^kernel[0-9]*=\([^ ]*\) \([^ ]*\) headers=\(.*\)$/\1 \2 \3/p' <<< "$report")
fi
for d in /dev/dri/card*; do [[ -e "$d" ]] && { pass drm "DRM devices present"; break; }; done
[[ "$(hw_get "$report" virt)" != none ]] && note vm "virtual machine ($(hw_get "$report" virt)): needs 3D acceleration for usable speed"

echo
if ((FAILS)); then printf '  %s%d failure(s)%s, %d warning(s)\n' "$C_R" "$FAILS" "$C_0" "$WARNS"; exit 1; fi
((QUIET)) || printf '  %sno failures%s, %d warning(s)\n' "$C_G" "$C_0" "$WARNS"
exit 0
