# Laptop, Intel CPU with Xe graphics, linux-lts.
cpu intel
running 6.6.30-1-lts
gpu 0000:00:02.0 8086 46a6 i915 1
kernel linux-lts 6.6.30-1-lts
battery BAT0
backlight intel_backlight
chassis 10
platform-profile
input AT Translated Set 2 keyboard
input SYNA0001 Touchpad
expect gpu_topology=intel
expect form_factor=laptop
expect batteries=1
expect touchpads=1
expect platform_profile=yes
plan pkg intel-media-driver
plan pkg vulkan-intel
plan pkg linux-firmware-intel
plan ucode intel-ucode
no-plan pkg libva-intel-driver
