// std/bifrost/drivers/adreno/gmem.asm — Adreno GMEM Tile-Binning, LRZ & Concurrent Resolve Scaffold
//
// Planned silicon contracts:
//   - Binning pass visibility stream & tile-size solver for on-chip GMEM budgets
//   - Per-tile load/store/clear/MSAA-resolve blits vs Sysmem direct bypass heuristic
//   - Low-Resolution Z (LRZ) buffer allocation, fast-clear, and direction tracking

module_version 1, 0, 0
