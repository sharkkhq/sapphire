// std/bifrost/drivers/intel/ring.asm — Intel MI / 3DSTATE / COMPUTE_WALKER Command Ring Scaffold
// Wraps std/gpu/intel/{cmd,compute,gfx,mi_regs,xe_regs}.asm for clean Core consumption.
//
// Planned silicon contracts:
//   - Unified RCS / CCS / BCS batch-buffer emission (PIPE_CONTROL, COMPUTE_WALKER, 3DPRIMITIVE)
//   - Native XY_FAST_COPY_BLT / XY_FAST_COLOR_BLT bulk transfers & fills
//   - Hardware indirect draw/dispatch & timestamp query packets

module_version 1, 0, 0
