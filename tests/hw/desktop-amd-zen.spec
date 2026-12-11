# Desktop, AMD CPU, RDNA2 card (amdgpu), linux-zen only.
cpu amd
running 6.9.1-zen1-1-zen
gpu 0000:0a:00.0 1002 73bf amdgpu 1
kernel linux-zen 6.9.1-zen1-1-zen
input AT Translated Set 2 keyboard
expect gpu_topology=amd
expect form_factor=desktop
expect kernel_count=1
plan pkg mesa
plan pkg vulkan-radeon
plan pkg linux-firmware-amdgpu
plan pkg lib32-vulkan-radeon
plan ucode amd-ucode
no-plan pkg nvidia-utils
no-plan pkg linux-zen-headers
