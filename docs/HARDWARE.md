# Hardware and drivers

`system/lib/hw.sh` detects the hardware from sysfs and the package database (no `lspci`, no root);
`system/lib/drivers.sh` turns the report into a plan. Both are pure and tested against 24 simulated
machines (`tests/hw/*.spec`). `./install.sh --hw-report` prints both for your machine.

## What is detected

| Item | Source |
| --- | --- |
| CPU vendor | `/proc/cpuinfo` |
| Virtual machine | `systemd-detect-virt` |
| GPUs (vendor, device id, bound driver, boot GPU) | `/sys/bus/pci/devices/*` with display class `0x03` |
| NVIDIA architecture, Intel generation | device id ranges |
| Topology | single, hybrid (Intel/AMD + NVIDIA, Intel + AMD), several AMD cards, virtual |
| Kernels | every `/usr/lib/modules/<version>` with a `vmlinuz`; `pkgbase` names its package; headers installed, available in the repositories, or missing (custom kernels) |
| Running driver | `/sys/module/nvidia/version`, the `nvidia-utils` package (or a package providing it) |
| Laptop or desktop | DMI chassis type, batteries (peripheral batteries ignored), backlights |
| Inputs, monitors | `/proc/bus/input/devices`; `hyprctl monitors` when run inside Hyprland |

Serial numbers, UUIDs, MAC addresses and host names are never read.

## Driver plans

**Intel**: `mesa`, `linux-firmware-intel`; Broadwell and newer `vulkan-intel` and
`intel-media-driver`; Ivy Bridge/Haswell `vulkan-intel` (hasvk) and `libva-intel-driver` with a
performance note; older than Sandy Bridge cannot run Hyprland (no OpenGL ES 3).

**AMD**: `mesa`, `vulkan-radeon`, `linux-firmware-amdgpu`. A card bound to the old `radeon` kernel
driver gets `linux-firmware-radeon` and a note: GCN 1/2 cards can use `amdgpu` with the kernel
parameters `radeon.si_support=0 amdgpu.si_support=1` (or `cik_`), which Holy Wood does not set.

**NVIDIA**, by architecture (never by the mere presence of an NVIDIA card):

| Architecture | Plan |
| --- | --- |
| Turing (RTX 20, GTX 16) and newer | open kernel modules, the only branch in the official repositories: `nvidia-open` (for `linux`) and `nvidia-open-lts` (for `linux-lts`) when those are the only kernels; otherwise `nvidia-open-dkms`, `dkms` and the headers of **every** installed kernel. Plus `nvidia-utils`, `libva-nvidia-driver`, and `lib32-nvidia-utils` for gaming. |
| Maxwell, Pascal, Volta (GTX 750–10 series, Titan V) | the `nvidia-580xx` legacy branch from the AUR (`nvidia-580xx-dkms`, `-utils`, `lib32-`), with a warning: community packages, no new features |
| Kepler and older | no proprietary driver supports Hyprland (the 470xx and older branches lack GBM): `mesa` with nouveau and `linux-firmware-nvidia`, with a warning |

- A loaded NVIDIA driver whose userspace matches is **kept**, whatever package it came from (official,
  DKMS, third-party builds). Only the 32-bit userspace is added for gaming when it is the official one.
- A module/userspace version mismatch (an update without reboot) or userspace without a loaded
  module is reported, not changed: reboot and run the installer again.
- Kernels without headers (custom builds) are reported: the NVIDIA module cannot be built for them.
- After installing, the installer checks `modinfo -k <kernel> nvidia` for every kernel and shows
  `dkms status`; a missing module fails the phase.
- `nvidia_drm.modeset=1` is the driver's default since 560; `doctor.sh` checks it.

**Hybrid laptops**: drivers for both GPUs and `nvidia-prime`. The integrated GPU drives the
session; run a game or app on the NVIDIA GPU with `prime-run <app>` (Intel/AMD + AMD: `DRI_PRIME=1`).
`local.lua` gets the NVIDIA session variables commented out for hybrids and active for
NVIDIA-only machines.

**Virtual machines**: `mesa`, plus `qemu-guest-agent` and `vulkan-virtio` (QEMU/KVM),
`virtualbox-guest-utils` (VirtualBox) or `open-vm-tools` (VMware). Hyprland needs 3D acceleration
(virtio-gpu with virgl/venus, VMware SVGA 3D); without it, it falls back to software rendering.
No microcode is installed in a VM.

**Microcode**: `intel-ucode` or `amd-ucode`. With mkinitcpio's `microcode` hook (Arch's default)
it is added to each initramfs on its next rebuild; the installer offers `mkinitcpio -P` and never
runs it without an explicit yes. Other setups (dracut, UKI, a bootloader `initrd` line) are left to
you: see the [ArchWiki page on microcode](https://wiki.archlinux.org/title/Microcode).

## What Holy Wood never changes

Bootloader entries, kernel parameters, Secure Boot keys, `/etc/modprobe.d`, the initramfs
configuration, and any driver that already works.

## Sources

Package names and branches were checked against the official sync databases and the AUR RPC on
2026-12-11 (`tools/validate.sh --online` re-checks them). NVIDIA's own support lists:
<https://www.nvidia.com/en-us/drivers/unix/>; Arch: <https://wiki.archlinux.org/title/NVIDIA>.
