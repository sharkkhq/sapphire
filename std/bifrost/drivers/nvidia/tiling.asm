// std/bifrost/drivers/nvidia/tiling.asm — NVIDIA Block-Linear GOB & TIC/TSC Descriptor Scaffold
//
// Planned silicon contracts:
//   - 64B x 8-row GOB block-linear subresource & mip-chain layout calculations
//   - 32-byte TIC (Texture Image Control) & 32-byte TSC (Texture Sampler Control) encoders
//   - Framebuffer compression (MMU PTE kind) metadata alignment

module_version 1, 0, 0
