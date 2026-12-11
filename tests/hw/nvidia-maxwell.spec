# GTX 900 series: 580xx legacy branch.
cpu intel
gpu 0000:01:00.0 10de 13c2 none 1
kernel linux 6.9.1-arch1-1
expect gpu0=nvidia 10de:13c2 driver=none boot_vga=1 family=maxwell-pascal
plan pkg nvidia-580xx-dkms
no-plan pkg nvidia-open-dkms
