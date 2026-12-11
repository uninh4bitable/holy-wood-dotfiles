# A working driver from a third-party package that provides nvidia-utils: kept untouched.
cpu amd
gpu 0000:01:00.0 10de 2503 nvidia 1
kernel linux-zen 6.9.1-zen1-1-zen build
nvidia-loaded 610.20.03
pkg nvidia-utils-custom 610.20.03-1 nvidia-utils
pkg linux-zen-headers 6.9.1.zen1-1
expect nvidia_loaded=610.20.03
expect nvidia_userspace=provided
plan verify nvidia-modules
no-plan pkg nvidia-open
no-plan pkg nvidia-open-dkms
no-plan pkg nvidia-utils
plan-text kept as it is
