# GTX 700 (Kepler): no proprietary driver can run Hyprland; nouveau.
cpu intel
gpu 0000:01:00.0 10de 1187 nouveau 1
kernel linux 6.9.1-arch1-1
expect gpu0=nvidia 10de:1187 driver=nouveau boot_vga=1 family=kepler
plan pkg mesa
plan pkg linux-firmware-nvidia
no-plan pkg nvidia-utils
no-plan pkg nvidia-470xx-dkms
plan-text nouveau
