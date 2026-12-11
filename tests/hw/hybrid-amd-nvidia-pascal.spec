# Hybrid laptop, AMD APU + GTX 10 series: the 580xx legacy branch from the AUR.
cpu amd
gpu 0000:05:00.0 1002 1636 amdgpu 1
gpu 0000:01:00.0 10de 1c8d none 0
kernel linux 6.9.1-arch1-1
battery BAT0
expect gpu_topology=hybrid-amd-nvidia
expect gpu0=nvidia 10de:1c8d driver=none boot_vga=0 family=pascal-volta
plan pkg nvidia-580xx-dkms
plan pkg nvidia-580xx-utils
plan pkg lib32-nvidia-580xx-utils
plan pkg linux-headers
plan pkg nvidia-prime
no-plan pkg nvidia-open
no-plan pkg nvidia-utils
plan-text legacy branch
