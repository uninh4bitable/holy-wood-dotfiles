# Intel iGPU + AMD dGPU laptop.
cpu intel
gpu 0000:00:02.0 8086 46a6 i915 1
gpu 0000:03:00.0 1002 73ff amdgpu 0
kernel linux 6.9.1-arch1-1
battery BAT0
expect gpu_topology=hybrid-intel-amd
plan pkg vulkan-radeon
plan pkg vulkan-intel
plan-text DRI_PRIME
