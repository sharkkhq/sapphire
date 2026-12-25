// std/bifrost/drivers/adreno/tiling.asm — Adreno Macro-Tiling, UBWC & TPL1 Descriptor Scaffold
//
// Planned silicon contracts:
//   - Linear, Macro-Tiled, and UBWC (Universal Bandwidth Compression) mip-chain layouts
//   - 64-byte TPL1 texture descriptor (16 DWORDs) & 16-byte sampler descriptor encoders
//   - Separate color/depth/stencil plane UBWC flag-buffer alignment

module_version 1, 0, 0
