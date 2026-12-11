#!/usr/bin/env bash
# Builds a fake system root from a hardware spec (tests/hw/*.spec) for system/lib/hw.sh.
# Spec lines (one per line, '#' comments):
#   cpu intel|amd                          gaming 0|1 (for the plan; default 1)
#   virt none|kvm|oracle|vmware|...        running <kernel version>
#   gpu <slot> <vendor> <device> <driver|none> <boot_vga 0|1>
#   kernel <pkgbase|custom> <version> [build]      build = headers tree present
#   battery <name> [Device]                backlight <name>        chassis <dmi type>
#   platform-profile                       input <device name>
#   pkg <name> <version> [provides...]     repo <name>...          nvidia-loaded <version>
#   monitors <hyprctl monitors -j json>
# Assertions, read by tests/run.sh:
#   expect <key>=<value>     plan <kind> <name>     no-plan <kind> <name>     plan-text <ERE>
# Device ids are public catalogue ids (pci.ids), chosen per scenario, not from a real machine.
# Sourced by tests/run.sh (no shell options set here: they would leak into the runner).

hwfx_build() { # spec dir
  local spec=$1 root=$2 kw a b c d e
  rm -rf -- "$root"
  mkdir -p "$root/.cmd" "$root/proc/bus/input" "$root/sys/bus/pci/devices" "$root/sys/class/power_supply" \
    "$root/sys/class/backlight" "$root/sys/class/dmi/id" "$root/usr/lib/modules"
  : > "$root/.cmd/packages"
  # Standard kernels' headers are in the official repos.
  printf '%s\n' linux-headers linux-lts-headers linux-zen-headers linux-hardened-headers > "$root/.cmd/repo"
  echo none > "$root/.cmd/virt"
  echo 6.0.0-test > "$root/.cmd/running"
  echo 3 > "$root/sys/class/dmi/id/chassis_type"
  while read -r kw a b c d e; do
    case "$kw" in
      '' | \#* | expect | plan | no-plan | plan-text | gaming) ;;
      cpu) printf 'processor\t: 0\nvendor_id\t: %s\n' "$([[ $a == intel ]] && echo GenuineIntel || echo AuthenticAMD)" > "$root/proc/cpuinfo" ;;
      virt) echo "$a" > "$root/.cmd/virt" ;;
      running) echo "$a" > "$root/.cmd/running" ;;
      gpu)
        local dev="$root/sys/bus/pci/devices/$a"
        mkdir -p "$dev"
        echo 0x030000 > "$dev/class"; echo "0x$b" > "$dev/vendor"; echo "0x$c" > "$dev/device"; echo "$e" > "$dev/boot_vga"
        if [[ "$d" != none ]]; then
          mkdir -p "$root/sys/bus/pci/drivers/$d"
          ln -s "../../drivers/$d" "$dev/driver"
        fi ;;
      kernel)
        mkdir -p "$root/usr/lib/modules/$b"
        : > "$root/usr/lib/modules/$b/vmlinuz"
        [[ "$a" == custom ]] || echo "$a" > "$root/usr/lib/modules/$b/pkgbase"
        [[ "${c:-}" == build ]] && mkdir -p "$root/usr/lib/modules/$b/build" ;;
      battery)
        mkdir -p "$root/sys/class/power_supply/$a"
        echo Battery > "$root/sys/class/power_supply/$a/type"
        [[ -n "${b:-}" ]] && echo "$b" > "$root/sys/class/power_supply/$a/scope" ;;
      backlight) mkdir -p "$root/sys/class/backlight/$a" ;;
      chassis) echo "$a" > "$root/sys/class/dmi/id/chassis_type" ;;
      platform-profile) mkdir -p "$root/sys/firmware/acpi"; echo "low-power balanced performance" > "$root/sys/firmware/acpi/platform_profile_choices" ;;
      input) printf 'N: Name="%s"\n\n' "$a${b:+ $b}${c:+ $c}${d:+ $d}" >> "$root/proc/bus/input/devices" ;;
      pkg) echo "$a $b${c:+ $c}${d:+ $d}${e:+ $e}" >> "$root/.cmd/packages" ;;
      repo) printf '%s\n' "$a" ${b:+"$b"} ${c:+"$c"} ${d:+"$d"} ${e:+"$e"} >> "$root/.cmd/repo" ;;
      nvidia-loaded) mkdir -p "$root/sys/module/nvidia"; echo "$a" > "$root/sys/module/nvidia/version" ;;
      monitors) printf '%s %s %s %s %s\n' "$a" "${b:-}" "${c:-}" "${d:-}" "${e:-}" > "$root/.cmd/monitors" ;;
      *) echo "hwfixture: $spec: unknown directive '$kw'" >&2; return 1 ;;
    esac
  done < "$spec"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -euo pipefail
  hwfx_build "$@"
fi
