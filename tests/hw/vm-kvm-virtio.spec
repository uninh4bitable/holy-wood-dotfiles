# QEMU/KVM guest with virtio-gpu.
cpu amd
virt kvm
gpu 0000:00:01.0 1af4 1050 virtio-pci 1
kernel linux 6.9.1-arch1-1
expect gpu_topology=virtual
expect form_factor=virtual
plan pkg qemu-guest-agent
plan pkg vulkan-virtio
no-plan ucode amd-ucode
plan-text 3D acceleration
