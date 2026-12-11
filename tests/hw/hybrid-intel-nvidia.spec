# Hybrid laptop, Intel iGPU drives the panel, RTX 40 laptop GPU, linux-zen.
cpu intel
running 6.9.1-zen1-1-zen
gpu 0000:00:02.0 8086 a7a0 i915 1
gpu 0000:01:00.0 10de 28e0 none 0
kernel linux-zen 6.9.1-zen1-1-zen
battery BAT1
backlight intel_backlight
chassis 10
expect gpu_topology=hybrid-intel-nvidia
expect form_factor=laptop
plan pkg nvidia-open-dkms
plan pkg linux-zen-headers
plan pkg nvidia-prime
plan pkg intel-media-driver
plan ucode intel-ucode
