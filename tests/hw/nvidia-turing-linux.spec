# RTX 30 desktop on the stock kernel: precompiled open module.
cpu amd
gpu 0000:01:00.0 10de 2503 none 1
kernel linux 6.9.1-arch1-1
expect gpu_topology=nvidia
expect gpu0=nvidia 10de:2503 driver=none boot_vga=1 family=turing+
plan pkg nvidia-open
plan pkg nvidia-utils
plan pkg libva-nvidia-driver
plan pkg lib32-nvidia-utils
plan verify nvidia-modules
no-plan pkg nvidia-open-dkms
no-plan pkg dkms
no-plan pkg nvidia-prime
