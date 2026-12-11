# A self-built kernel without pkgbase or headers next to linux: DKMS, and a warning for it.
cpu amd
gpu 0000:01:00.0 10de 2503 none 1
kernel linux 6.9.1-arch1-1
kernel custom 6.10.0-mybuild
expect kernel0=custom 6.10.0-mybuild headers=missing
plan pkg nvidia-open-dkms
plan pkg linux-headers
plan-text has no headers package
