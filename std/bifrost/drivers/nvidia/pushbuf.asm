// std/bifrost/drivers/nvidia/pushbuf.asm — NVIDIA GPFIFO / Pushbuffer / QMD Contract Scaffold
// Wraps std/gpu/nvidia/{cmd,compute,gfx,regs}.asm for clean Core consumption.
//
// Planned silicon contracts:
//   - Subchannel method headers (3D, Compute, Copy Engine, I2M) & inline data
//   - Indexed draw, MME indirect draw/dispatch macros, and QMD v2/v3/v4 compute descriptors
//   - Semaphore release/acquire & hardware timestamp report packets

module_version 1, 0, 0
