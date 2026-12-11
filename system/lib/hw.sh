#!/usr/bin/env bash
# Holy Wood hardware detection. Sourced (by the installer, holy-wood-sync's local.lua generator
# and doctor). Read-only: it never loads modules, installs anything or writes a file.
#
# Every probe reads below $HW_ROOT (default: the real system), so tests point it at a fixture
# tree (tests/fixtures/hw/*.spec, built by tests/lib/hwfixture.sh). Command outputs that have no
# file equivalent come from $HW_ROOT/.cmd/<name> when HW_ROOT is set:
#   .cmd/virt        systemd-detect-virt        .cmd/running   uname -r
#   .cmd/packages    "name version [provides...]" per installed package
#   .cmd/repo        package names in the sync DBs
#   .cmd/monitors    hyprctl monitors all -j
# It never reads serial numbers, UUIDs, MAC addresses or hostnames. Output: KEY=VALUE lines.

HW_ROOT="${HW_ROOT:-}"

_hw_fixture() { [[ -n "$HW_ROOT" ]]; }
_hw_cmd() { # name -> fixture command output (only in fixture mode)
  [[ -f "$HW_ROOT/.cmd/$1" ]] && cat -- "$HW_ROOT/.cmd/$1"
  return 0
}
_hw_cat() { [[ -r "$HW_ROOT$1" ]] && tr -d '\0' < "$HW_ROOT$1" 2> /dev/null; return 0; }

# ---------------------------------------------------------------- probes
hw_running_kernel() { if _hw_fixture; then _hw_cmd running; else uname -r; fi; }

hw_virt() {
  local v
  if _hw_fixture; then v=$(_hw_cmd virt); else v=$(systemd-detect-virt 2> /dev/null || true); fi
  echo "${v:-none}"
}

hw_cpu_vendor() {
  case "$(grep -m1 '^vendor_id' "$HW_ROOT/proc/cpuinfo" 2> /dev/null)" in
    *GenuineIntel*) echo intel ;;
    *AuthenticAMD*) echo amd ;;
    *) echo other ;;
  esac
}

# Is the package (or something providing it) installed?
hw_pkg_installed() {
  if _hw_fixture; then _hw_cmd packages | awk -v n="$1" '{for (i = 1; i <= NF; i++) if (i != 2 && $i == n) f = 1} END {exit !f}'
  else pacman -T "$1" > /dev/null 2>&1; fi
}
hw_pkg_version() {
  if _hw_fixture; then _hw_cmd packages | awk -v n="$1" '$1==n {print $2; exit}'
  else pacman -Q "$1" 2> /dev/null | awk '{print $2}'; fi
}
# Does a configured repository offer the package? (sync DB, no network)
hw_pkg_in_repo() {
  if _hw_fixture; then _hw_cmd repo | grep -qx -- "$1"
  else pacman -Si -- "$1" > /dev/null 2>&1; fi
}

# Display controllers from sysfs: "slot vendor device driver boot_vga" per line.
# PCI class 0x03xxxx = display (VGA 0x0300, 3D 0x0302, other 0x0380).
hw_gpus() {
  local d class vendor device driver boot
  for d in "$HW_ROOT"/sys/bus/pci/devices/*; do
    [[ -r "$d/class" ]] || continue
    class=$(< "$d/class")
    [[ "$class" == 0x03* ]] || continue
    vendor=$(< "$d/vendor"); device=$(< "$d/device")
    driver=none
    [[ -e "$d/driver" ]] && driver=$(basename -- "$(readlink -- "$d/driver")")
    boot=0
    [[ -r "$d/boot_vga" ]] && boot=$(< "$d/boot_vga")
    printf '%s %s %s %s %s\n' "${d##*/}" "${vendor#0x}" "${device#0x}" "$driver" "$boot"
  done
}

hw_vendor_name() {
  case "$1" in
    8086) echo intel ;;
    1002) echo amd ;;
    10de) echo nvidia ;;
    1af4 | 1b36 | 1234 | 15ad | 80ee | 1414) echo virtual ;;
    *) echo other ;;
  esac
}

# Installed kernels: every /usr/lib/modules/<version> with a vmlinuz, named by its pkgbase file
# (written by Arch kernel packages). A kernel without pkgbase was built outside pacman.
hw_kernels() { # -> "pkgbase version headers" lines; headers = installed|available|missing
  local m ver base headers
  for m in "$HW_ROOT"/usr/lib/modules/*; do
    [[ -f "$m/vmlinuz" ]] || continue
    ver=${m##*/}
    base=custom
    [[ -r "$m/pkgbase" ]] && base=$(head -n1 -- "$m/pkgbase")
    if [[ -e "$m/build" ]] || hw_pkg_installed "$base-headers"; then headers=installed
    elif [[ "$base" != custom ]] && hw_pkg_in_repo "$base-headers"; then headers=available
    else headers=missing; fi
    printf '%s %s %s\n' "$base" "$ver" "$headers"
  done
}

hw_batteries() {
  local d
  for d in "$HW_ROOT"/sys/class/power_supply/*; do
    [[ -r "$d/type" && "$(< "$d/type")" == Battery ]] || continue
    # Peripheral batteries (mice, headsets) report scope=Device.
    [[ -r "$d/scope" && "$(< "$d/scope")" == Device ]] && continue
    echo "${d##*/}"
  done
}
hw_backlights() { local d; for d in "$HW_ROOT"/sys/class/backlight/*; do [[ -e "$d" ]] && echo "${d##*/}"; done; return 0; }
hw_chassis() { _hw_cat /sys/class/dmi/id/chassis_type; }
hw_nvidia_loaded_version() { _hw_cat /sys/module/nvidia/version; }
hw_platform_profile() { [[ -r "$HW_ROOT/sys/firmware/acpi/platform_profile_choices" ]] && echo yes || echo no; }

hw_monitors_json() {
  if _hw_fixture; then _hw_cmd monitors; return; fi
  [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && command -v hyprctl > /dev/null && hyprctl monitors all -j 2> /dev/null
  return 0
}

hw_inputs() { # -> counts "keyboards touchpads"
  local kb=0 tp=0 name
  if [[ -r "$HW_ROOT/proc/bus/input/devices" ]]; then
    while IFS= read -r name; do
      case "${name,,}" in *touchpad* | *trackpad*) tp=$((tp + 1)) ;; *keyboard*) kb=$((kb + 1)) ;; esac
    done < <(sed -n 's/^N: Name="\(.*\)"$/\1/p' "$HW_ROOT/proc/bus/input/devices")
  fi
  echo "$kb $tp"
}

# ---------------------------------------------------------------- classification
# NVIDIA architecture from the PCI device id (coarse ranges; the authoritative list is NVIDIA's
# supported-GPU table in each driver's README). Kepler ids interleave with Fermi ones.
hw_nvidia_family() {
  local d=$((16#$1))
  if ((d >= 0x1e00)); then echo turing+
  elif ((d >= 0x1b00)); then echo pascal-volta
  elif ((d >= 0x1340)); then echo maxwell-pascal
  elif ((d >= 0x1280 && d <= 0x12ff)) || ((d >= 0x1180 && d <= 0x11ff)) \
    || ((d >= 0x1000 && d <= 0x103f)) || ((d >= 0x0fc0 && d <= 0x0fff)); then echo kepler
  else echo fermi-or-older; fi
}

# Intel graphics generation, enough to pick the VA-API driver: Broadwell (gen8) and newer use
# intel-media-driver; Ironlake..Haswell/Bay Trail use libva-intel-driver.
hw_intel_gen() {
  local d=$((16#$1))
  # Pre-Sandy Bridge (i8xx/i9xx/GMA/G45/Ironlake/Pineview): no GLES 3, cannot run Hyprland.
  if ((d < 0x0100)) || ((d >= 0x2500 && d <= 0x2eff)) || ((d >= 0x3500 && d <= 0x35ff)) \
    || ((d >= 0x7100 && d <= 0x71ff)) || ((d >= 0xa000 && d <= 0xa0ff)); then echo old
  elif ((d >= 0x0100 && d <= 0x016f)) || ((d >= 0x0400 && d <= 0x0dff)) || ((d >= 0x0f00 && d <= 0x0fff)); then echo gen7
  else echo gen8+; fi
}

# ---------------------------------------------------------------- report
hw_report() {
  local gpus n_intel=0 n_amd=0 n_nv=0 n_virt=0 n_other=0 slot ven dev drv boot vname i=0
  gpus=$(hw_gpus)
  echo "cpu_vendor=$(hw_cpu_vendor)"
  echo "running_kernel=$(hw_running_kernel)"
  local virt; virt=$(hw_virt); echo "virt=$virt"
  while read -r slot ven dev drv boot; do
    [[ -n "$slot" ]] || continue
    vname=$(hw_vendor_name "$ven")
    case "$vname" in intel) n_intel=$((n_intel + 1)) ;; amd) n_amd=$((n_amd + 1)) ;; nvidia) n_nv=$((n_nv + 1)) ;; virtual) n_virt=$((n_virt + 1)) ;; *) n_other=$((n_other + 1)) ;; esac
    local extra=""
    [[ "$vname" == nvidia ]] && extra=" family=$(hw_nvidia_family "$dev")"
    [[ "$vname" == intel ]] && extra=" gen=$(hw_intel_gen "$dev")"
    echo "gpu$i=$vname $ven:$dev driver=$drv boot_vga=$boot$extra"
    i=$((i + 1))
  done <<< "$gpus"
  echo "gpu_count=$i"
  echo "gpu_intel=$n_intel"
  echo "gpu_amd=$n_amd"
  echo "gpu_nvidia=$n_nv"
  echo "gpu_virtual=$n_virt"
  local topo=none
  if ((n_nv > 0 && n_intel + n_amd > 0)); then topo=hybrid-$( ((n_intel > 0)) && echo intel || echo amd)-nvidia
  elif ((n_nv > 0)); then topo=nvidia
  elif ((n_amd > 0 && n_intel > 0)); then topo=hybrid-intel-amd
  elif ((n_amd > 1)); then topo=multi-amd
  elif ((n_amd > 0)); then topo=amd
  elif ((n_intel > 0)); then topo=intel
  elif ((n_virt > 0)); then topo=virtual
  elif ((n_other > 0)); then topo=other
  fi
  echo "gpu_topology=$topo"

  local k=0 base ver headers
  while read -r base ver headers; do
    [[ -n "$base" ]] || continue
    echo "kernel$k=$base $ver headers=$headers"
    k=$((k + 1))
  done < <(hw_kernels)
  echo "kernel_count=$k"

  local bats bl chassis form
  bats=$(hw_batteries | grep -c . || true)
  bl=$(hw_backlights | grep -c . || true)
  chassis=$(hw_chassis)
  form=desktop
  case "$chassis" in 8 | 9 | 10 | 14 | 30 | 31 | 32) form=laptop ;; esac
  ((bats > 0)) && form=laptop
  [[ "$virt" != none ]] && form=virtual
  echo "form_factor=$form"
  echo "batteries=$bats"
  echo "backlights=$bl"
  echo "platform_profile=$(hw_platform_profile)"
  local kb tp; read -r kb tp < <(hw_inputs)
  echo "keyboards=$kb"
  echo "touchpads=$tp"
  local nvv; nvv=$(hw_nvidia_loaded_version)
  echo "nvidia_loaded=${nvv:-none}"
  local nvu=none
  hw_pkg_installed nvidia-utils && nvu=$(hw_pkg_version nvidia-utils)
  [[ -z "$nvu" ]] && nvu=provided
  echo "nvidia_userspace=$nvu"
  local mons=0 mj; mj=$(hw_monitors_json)
  if [[ -n "$mj" ]] && command -v jq > /dev/null; then mons=$(jq 'length' <<< "$mj" 2> /dev/null || echo 0); fi
  echo "monitors=$mons"
}

# Value of KEY in a report.
hw_get() { sed -n "s/^$2=//p" <<< "$1" | head -n1; }
