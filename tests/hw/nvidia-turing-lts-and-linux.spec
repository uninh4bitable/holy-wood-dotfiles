# linux + linux-lts: both have precompiled open modules.
cpu intel
gpu 0000:01:00.0 10de 2484 nouveau 1
kernel linux 6.9.1-arch1-1
kernel linux-lts 6.6.30-1-lts
plan pkg nvidia-open
plan pkg nvidia-open-lts
no-plan pkg nvidia-open-dkms
