# Older Intel desktop (Haswell): legacy VA-API driver and a performance warning.
cpu intel
gpu 0000:00:02.0 8086 0412 i915 1
kernel linux 6.9.1-arch1-1
expect gpu0=intel 8086:0412 driver=i915 boot_vga=1 gen=gen7
plan pkg libva-intel-driver
no-plan pkg intel-media-driver
plan-text older than Broadwell
