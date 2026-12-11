# Same machine without the gaming group: no 32-bit userspace.
gaming 0
cpu amd
gpu 0000:01:00.0 10de 2503 none 1
kernel linux 6.9.1-arch1-1
plan pkg nvidia-open
no-plan pkg lib32-nvidia-utils
no-plan pkg lib32-mesa
