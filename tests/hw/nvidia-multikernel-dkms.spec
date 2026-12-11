# Several kernels including zen and hardened: DKMS plus headers for every kernel.
cpu intel
running 6.9.1-zen1-1-zen
gpu 0000:01:00.0 10de 2684 none 1
kernel linux 6.9.1-arch1-1 build
kernel linux-zen 6.9.1-zen1-1-zen
kernel linux-lts 6.6.30-1-lts
kernel linux-hardened 6.9.1-hardened1-1-hardened
expect kernel_count=4
plan pkg nvidia-open-dkms
plan pkg dkms
plan pkg linux-zen-headers
plan pkg linux-lts-headers
plan pkg linux-hardened-headers
no-plan pkg linux-headers
no-plan pkg nvidia-open
no-plan pkg nvidia-open-lts
