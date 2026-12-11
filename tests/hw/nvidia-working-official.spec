# Official driver working: kept, and its 32-bit userspace added for gaming.
cpu intel
gpu 0000:01:00.0 10de 2503 nvidia 1
kernel linux 6.9.1-arch1-1
nvidia-loaded 620.85.02
pkg nvidia-utils 620.85.02-1
pkg nvidia-open 620.85.02-1
plan pkg lib32-nvidia-utils
no-plan pkg nvidia-open-dkms
plan-text matches its userspace
