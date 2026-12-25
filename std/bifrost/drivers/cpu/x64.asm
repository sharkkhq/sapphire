// std/bifrost/drivers/cpu/x64.asm — Reference Software GPU (x86-64 AVX2 / SSE2 / future AVX-512)
// Status: LIVE REFERENCE (verified bit-exact on x86-64 Linux host).
// ISA: AOT SoA SIMD (std/gpu/cpu/x64_avx2.asm, x64_sse2.asm) + ShaderIR interpreter (cpu_interp.asm).
// Rasterizer: Tile-based software rasterizer + 2x/4x MSAA + D32F_S8 stencil (cpu.asm, cpu_gfx_ex.hydro).
//
// Next silicon work:
//   - Wire CAP_WORKGROUP_SHARED (lowering already exists in x64_avx2.asm; wire barrier sync in driver)
//   - Wire hardware-parallel worker-thread tile rasterization & AVX-512 16-wide wave lane backend
//   - Wire subgroup ballot/shuffle/arith intrinsics for reference differential verification

module_version 1, 0, 0

import "std/bifrost/drivers/silicon.asm" as hw

FAMILY = hw.SiliconFamily.CPU
GEN_ID = hw.SiliconGen.CPU_X64
TRANSPORTS = hw.XPORT_HOST

WAVE_MIN = 4
WAVE_MAX = 8
LDS_BYTES = 65536
TILE_MEM_BYTES = 0
MAX_WG_SIZE = 1024
TEX_DESC_BYTES = 48
BUF_DESC_BYTES = 16
SAMP_DESC_BYTES = 16
VA_BITS = 48
PITCH_ALIGN = 16
UBO_ALIGN = 16
SSBO_ALIGN = 16

SIL_EXEC = hw.SIL_EXEC_BDA | hw.SIL_EXEC_UNIFIED_MEM | hw.SIL_EXEC_WORKGROUP_SHARED | hw.SIL_EXEC_INLINE_CONSTANTS | hw.SIL_EXEC_SUBGROUP_BALLOT | hw.SIL_EXEC_SUBGROUP_SHUFFLE | hw.SIL_EXEC_SUBGROUP_ARITH | hw.SIL_EXEC_ATOMICS_I32 | hw.SIL_EXEC_ATOMICS_I64 | hw.SIL_EXEC_ATOMICS_F32 | hw.SIL_EXEC_FP16 | hw.SIL_EXEC_FP64 | hw.SIL_EXEC_DERIVATIVES
SIL_GFX = hw.SIL_GFX_RASTER | hw.SIL_GFX_INDEXED | hw.SIL_GFX_INDIRECT_DRAW | hw.SIL_GFX_INDIRECT_DISPATCH | hw.SIL_GFX_MSAA_2X | hw.SIL_GFX_MSAA_4X | hw.SIL_GFX_ALPHA_TO_COV | hw.SIL_GFX_DEPTH_CLAMP | hw.SIL_GFX_DEPTH_BOUNDS | hw.SIL_GFX_STENCIL_TWOSIDED
SIL_TEX = hw.SIL_TEX_STORAGE_IMAGE | hw.SIL_TEX_MIP_VIEWS | hw.SIL_TEX_ARRAY_CUBE | hw.SIL_TEX_3D | hw.SIL_TEX_BINDLESS_HEAP | hw.SIL_TEX_BCN | hw.SIL_TEX_ASTC | hw.SIL_TEX_HDR16F | hw.SIL_TEX_COMPARE_SAMPLE | hw.SIL_TEX_BORDER_COLOR
SIL_SYNC = hw.SIL_SYNC_ALIASING

WIRED_EXEC = hw.SIL_EXEC_BDA | hw.SIL_EXEC_UNIFIED_MEM | hw.SIL_EXEC_INLINE_CONSTANTS | hw.SIL_EXEC_ATOMICS_I32 | hw.SIL_EXEC_FP16 | hw.SIL_EXEC_DERIVATIVES
WIRED_GFX = hw.SIL_GFX_RASTER | hw.SIL_GFX_INDEXED | hw.SIL_GFX_INDIRECT_DRAW | hw.SIL_GFX_INDIRECT_DISPATCH | hw.SIL_GFX_MSAA_2X | hw.SIL_GFX_MSAA_4X | hw.SIL_GFX_ALPHA_TO_COV | hw.SIL_GFX_DEPTH_CLAMP | hw.SIL_GFX_DEPTH_BOUNDS | hw.SIL_GFX_STENCIL_TWOSIDED
WIRED_TEX = hw.SIL_TEX_STORAGE_IMAGE | hw.SIL_TEX_MIP_VIEWS | hw.SIL_TEX_BINDLESS_HEAP | hw.SIL_TEX_BCN | hw.SIL_TEX_ASTC | hw.SIL_TEX_HDR16F | hw.SIL_TEX_BORDER_COLOR
WIRED_SYNC = hw.SIL_SYNC_ALIASING
