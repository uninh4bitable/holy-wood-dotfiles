# VirtualBox guest (VMSVGA).
cpu intel
virt oracle
gpu 0000:00:02.0 15ad 0405 vmwgfx 1
kernel linux-lts 6.6.30-1-lts
plan pkg virtualbox-guest-utils
no-plan ucode intel-ucode
