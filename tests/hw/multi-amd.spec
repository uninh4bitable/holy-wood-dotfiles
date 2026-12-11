# Two AMD cards.
cpu amd
gpu 0000:03:00.0 1002 73bf amdgpu 1
gpu 0000:08:00.0 1002 73ff amdgpu 0
kernel linux 6.9.1-arch1-1
expect gpu_topology=multi-amd
plan-text several GPUs
