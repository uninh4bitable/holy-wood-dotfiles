#!/usr/bin/env bash
# Holy Wood graphics/CPU driver planner. Sourced after hw.sh. Pure: it reads a hardware report
# (hw_report output) and prints a plan; nothing is installed here.
#
#   drv_plan "<report>" <gaming 0|1>
#
# Plan lines, TAB-separated:
#   pkg    <name>  <repo|aur>  <reason>       a package to install
#   ucode  <name>  repo        <reason>       CPU microcode (initramfs handled separately)
#   verify <what>  -           <reason>       a check the installer runs after installing
#   warn   -       -           <text>         shown and logged; needs the user's attention
#   info   -       -           <text>
#
# Rules (see docs/HARDWARE.md for the sources):
# - A working NVIDIA driver (kernel module and userspace of the same version) is never replaced,
#   whatever its package (official, -tkg, -dkms, legacy). A mismatch is reported, not repaired.
# - NVIDIA Turing and newer: the open kernel modules, the only branch in the official repos.
#   Precompiled modules only when every installed kernel has them (linux, linux-lts); otherwise
#   DKMS for all kernels plus each kernel's headers.
# - Maxwell/Pascal/Volta: the AUR 580xx legacy branch (DKMS). Kepler and older: no proprietary
#   driver can run Hyprland (no GBM), so nouveau (Mesa) is used and the user is told.
# - Hybrid laptops keep the integrated GPU driving the session; PRIME offload tools are added.

_drv_emit() { printf '%s\t%s\t%s\t%s\n' "$1" "${2:--}" "${3:--}" "$4"; }

# Kernels from the report: "base version headers" per line.
_drv_kernels() { sed -n 's/^kernel[0-9]*=\([^ ]*\) \([^ ]*\) headers=\(.*\)$/\1 \2 \3/p' <<< "$1"; }

drv_plan() {
  local report=$1 gaming=${2:-0}
  local virt cpu topo line vname drv family gen
  virt=$(hw_get "$report" virt)
  cpu=$(hw_get "$report" cpu_vendor)
  topo=$(hw_get "$report" gpu_topology)

  local nv_family="" nv_count=0
  while IFS= read -r line; do
    vname=${line%% *}
    case "$vname" in
      intel)
        gen=$(sed -n 's/.* gen=\([^ ]*\).*/\1/p' <<< "$line")
        _drv_emit pkg mesa repo "Intel: OpenGL/EGL (Mesa)"
        _drv_emit pkg linux-firmware-intel repo "Intel: GPU firmware (GuC/HuC/DMC)"
        case "$gen" in
          gen8+)
            _drv_emit pkg vulkan-intel repo "Intel: Vulkan (ANV)"
            _drv_emit pkg intel-media-driver repo "Intel: VA-API video decode (Broadwell and newer)" ;;
          gen7)
            _drv_emit pkg vulkan-intel repo "Intel: Vulkan (hasvk, Ivy Bridge/Haswell)"
            _drv_emit pkg libva-intel-driver repo "Intel: VA-API video decode (pre-Broadwell)"
            _drv_emit warn - - "Intel graphics older than Broadwell: Hyprland runs, but expect limited performance" ;;
          *)
            _drv_emit warn - - "Intel graphics older than Sandy Bridge lack OpenGL ES 3: Hyprland cannot run on it" ;;
        esac
        if ((gaming)) && [[ "$gen" != old ]]; then
          _drv_emit pkg lib32-mesa repo "gaming: 32-bit OpenGL"
          _drv_emit pkg lib32-vulkan-intel repo "gaming: 32-bit Vulkan (Intel)"
        fi
        ;;
      amd)
        drv=$(sed -n 's/.* driver=\([^ ]*\).*/\1/p' <<< "$line")
        _drv_emit pkg mesa repo "AMD: OpenGL/EGL and VA-API (Mesa)"
        if [[ "$drv" == radeon ]]; then
          _drv_emit pkg linux-firmware-radeon repo "AMD: firmware for the radeon kernel driver"
          _drv_emit warn - - "AMD GPU bound to the legacy radeon kernel driver: no Vulkan. GCN 1/2 cards can use amdgpu with the kernel parameters radeon.si_support=0 amdgpu.si_support=1 (or cik_); Holy Wood does not change kernel parameters"
        else
          _drv_emit pkg linux-firmware-amdgpu repo "AMD: GPU firmware (amdgpu)"
          _drv_emit pkg vulkan-radeon repo "AMD: Vulkan (RADV)"
          if ((gaming)); then
            _drv_emit pkg lib32-mesa repo "gaming: 32-bit OpenGL"
            _drv_emit pkg lib32-vulkan-radeon repo "gaming: 32-bit Vulkan (RADV)"
          fi
        fi
        ;;
      nvidia)
        nv_count=$((nv_count + 1))
        family=$(sed -n 's/.* family=\([^ ]*\).*/\1/p' <<< "$line")
        # Several NVIDIA cards: the oldest decides what one driver can serve.
        case "$nv_family:$family" in
          :*) nv_family=$family ;;
          *:fermi-or-older | turing+:kepler | turing+:maxwell-pascal | turing+:pascal-volta) nv_family=$family ;;
          *:kepler) [[ "$nv_family" != fermi-or-older ]] && nv_family=kepler ;;
        esac
        ;;
      virtual) ;;
      other) _drv_emit warn - - "unrecognised display controller (${line#* }): no driver proposed" ;;
    esac
  done < <(sed -n 's/^gpu[0-9]*=//p' <<< "$report")

  if ((nv_count > 0)); then
    _drv_nvidia "$report" "$nv_family" "$gaming" "$topo"
  fi

  if [[ "$virt" != none ]]; then
    _drv_emit pkg mesa repo "virtual machine: OpenGL/EGL (Mesa)"
    case "$virt" in
      kvm | qemu)
        _drv_emit pkg qemu-guest-agent repo "virtual machine: QEMU guest agent"
        _drv_emit pkg vulkan-virtio repo "virtual machine: Vulkan through virtio-gpu (venus), when the host offers it" ;;
      oracle) _drv_emit pkg virtualbox-guest-utils repo "virtual machine: VirtualBox guest services" ;;
      vmware) _drv_emit pkg open-vm-tools repo "virtual machine: VMware guest tools" ;;
    esac
    _drv_emit warn - - "virtual machine ($virt): Hyprland needs 3D acceleration (virtio-gpu with virgl/venus, VMware SVGA 3D); without it it falls back to software rendering and is very slow"
  fi

  if [[ "$topo" == none ]]; then
    _drv_emit warn - - "no display controller found: Hyprland needs a GPU with a DRM/KMS driver"
  fi

  if [[ "$virt" == none ]]; then
    case "$cpu" in
      intel) _drv_emit ucode intel-ucode repo "Intel CPU microcode (security and stability fixes)" ;;
      amd) _drv_emit ucode amd-ucode repo "AMD CPU microcode (security and stability fixes)" ;;
    esac
  fi
  [[ "$topo" == hybrid-intel-amd ]] && _drv_emit info - - "hybrid Intel + AMD: run an app on the discrete GPU with DRI_PRIME=1 (Mesa)"
  # Hybrid topologies got their own advice above; any other multi-GPU machine gets this one.
  if [[ "$topo" != hybrid-* ]] && (( $(hw_get "$report" gpu_count) > 1 )); then
    _drv_emit info - - "several GPUs: Hyprland renders on the one the firmware chose for boot (boot_vga=1)"
  fi
  return 0
}

_drv_nvidia() {
  local report=$1 family=$2 gaming=$3 topo=$4
  local loaded userspace
  loaded=$(hw_get "$report" nvidia_loaded)
  userspace=$(hw_get "$report" nvidia_userspace)

  if [[ "$loaded" != none || "$userspace" != none ]]; then
    if [[ "$loaded" == none ]]; then
      _drv_emit warn - - "NVIDIA userspace ($userspace) is installed but no NVIDIA kernel module is loaded (a reboot is pending, or nouveau is in use). Not changed; reboot, then run the installer again"
    elif [[ "$userspace" == provided ]]; then
      _drv_emit info - - "NVIDIA driver $loaded is loaded (userspace from a third-party package): kept as it is"
    elif [[ "${userspace%%-*}" == "$loaded" ]]; then
      _drv_emit info - - "NVIDIA driver $loaded is loaded and matches its userspace: kept as it is"
      if ((gaming)); then _drv_emit pkg lib32-nvidia-utils repo "gaming: 32-bit NVIDIA userspace (matches nvidia-utils)"; fi
    else
      _drv_emit warn - - "NVIDIA kernel module ($loaded) and userspace ($userspace) differ: a reboot is pending or the driver is broken. Not changed; reboot, then run the installer again"
    fi
    [[ "$topo" == hybrid-* ]] && _drv_emit pkg nvidia-prime repo "hybrid graphics: prime-run for render offload"
    _drv_emit verify nvidia-modules - "NVIDIA module built for every installed kernel"
    return 0
  fi

  local kernels base all_prebuilt=1 k_count=0
  kernels=$(_drv_kernels "$report")
  while read -r base _; do
    [[ -n "$base" ]] || continue
    k_count=$((k_count + 1))
    [[ "$base" == linux || "$base" == linux-lts ]] || all_prebuilt=0
  done <<< "$kernels"
  ((k_count > 0)) || all_prebuilt=0

  _dkms_headers() {
    local b v h
    while read -r b v h; do
      [[ -n "$b" ]] || continue
      case "$h" in
        installed) ;;
        available) _drv_emit pkg "$b-headers" repo "DKMS: headers for kernel $b ($v)" ;;
        missing) _drv_emit warn - - "kernel $b ($v) has no headers package: the NVIDIA module cannot be built for it. Boot another kernel for Holy Wood, or install its headers manually" ;;
      esac
    done <<< "$kernels"
  }

  case "$family" in
    turing+)
      if ((all_prebuilt)); then
        while read -r base _; do
          [[ -n "$base" ]] || continue
          case "$base" in
            linux) _drv_emit pkg nvidia-open repo "NVIDIA (Turing or newer): open kernel module for linux" ;;
            linux-lts) _drv_emit pkg nvidia-open-lts repo "NVIDIA (Turing or newer): open kernel module for linux-lts" ;;
          esac
        done <<< "$kernels"
      else
        _drv_emit pkg nvidia-open-dkms repo "NVIDIA (Turing or newer): open kernel module, built by DKMS for every installed kernel"
        _drv_emit pkg dkms repo "DKMS"
        _dkms_headers
      fi
      _drv_emit pkg nvidia-utils repo "NVIDIA userspace (OpenGL, Vulkan, EGL/GBM for Wayland)"
      _drv_emit pkg libva-nvidia-driver repo "NVIDIA: VA-API video decode (NVDEC)"
      ((gaming)) && _drv_emit pkg lib32-nvidia-utils repo "gaming: 32-bit NVIDIA userspace"
      ;;
    maxwell-pascal | pascal-volta)
      _drv_emit pkg nvidia-580xx-dkms aur "NVIDIA Maxwell/Pascal/Volta: 580xx legacy branch (the current driver dropped these GPUs)"
      _drv_emit pkg nvidia-580xx-utils aur "NVIDIA 580xx userspace"
      _drv_emit pkg dkms repo "DKMS"
      ((gaming)) && _drv_emit pkg lib32-nvidia-580xx-utils aur "gaming: 32-bit NVIDIA 580xx userspace"
      _dkms_headers
      _drv_emit warn - - "NVIDIA legacy branch: the 580xx packages come from the AUR (community maintained). Wayland works; expect no new features"
      ;;
    kepler | fermi-or-older)
      _drv_emit pkg mesa repo "NVIDIA $family: nouveau (Mesa)"
      _drv_emit pkg linux-firmware-nvidia repo "NVIDIA: firmware for nouveau"
      _drv_emit warn - - "NVIDIA $family: no proprietary driver for this GPU can run Hyprland (470xx and older lack GBM). The open nouveau driver is used; performance is limited$([[ "$topo" == hybrid-* ]] && echo ', and the integrated GPU drives the session')"
      return 0
      ;;
  esac
  [[ "$topo" == hybrid-* ]] && _drv_emit pkg nvidia-prime repo "hybrid graphics: prime-run for render offload (the integrated GPU keeps driving the session)"
  _drv_emit verify nvidia-modules - "NVIDIA module built for every installed kernel"
  return 0
}

# Unique package names of a plan for a source (repo|aur), kinds pkg and ucode.
drv_packages() { awk -F'\t' -v s="$2" '($1=="pkg" || $1=="ucode") && $3==s && !seen[$2]++ {print $2}' <<< "$1"; }
