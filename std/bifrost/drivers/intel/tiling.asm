// std/bifrost/drivers/intel/tiling.asm — Intel TileY / Tile4 / Tile64 & Surface State Scaffold
//
// Planned silicon contracts:
//   - Linear, TileY, Tile4, and Tile64 subresource pitch & mip-chain layout calculations
//   - 64-byte RENDER_SURFACE_STATE & 16-byte SAMPLER_STATE encoders
//   - Flat CCS (Xe) & PAT-indexed compression (Xe2) metadata setup

module_version 1, 0, 0
