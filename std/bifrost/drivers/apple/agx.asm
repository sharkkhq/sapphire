// std/bifrost/drivers/apple/agx.asm — Apple Silicon AGX (G13/G14/G15/G16: M1..M4)
// Status: DARWIN MOCK-RUNTIME VERIFIED (std/bifrost/drivers/metal.asm + std/gpu/apple/{metal_gfx,metal_rt,msl,agx}.asm).
// ISA: Apple AGX (SIMD32, Dynamic Caching on G16/M3+, SIMD-group matrix, HW RT & Mesh on M3+).
// Architecture: TBDR (on-chip tile memory / imageblocks, lossless compression, unified memory).
// Transport: macOS Metal (ObjC/Metal framework) & Linux Asahi AGX DRM (future bare-metal path).
//
// Investigation items:
//   - Wire native indirect draw/dispatch (MTLIOCommandBuffer / indirect command buffers) & timestamps in metal.asm
//   - Wire Metal argument-buffer bindless heaps & texture views / mip ranges
//   - Investigate bare-metal Asahi AGX DRM UAPI + native AGX ISA lowering (std/gpu/apple/agx.asm)
//   - Validate live execution on real Apple Silicon hardware (M1/M2/M3/M4)

module_version 1, 0, 0

import "std/bifrost/drivers/silicon.asm" as hw

FAMILY = hw.SiliconFamily.APPLE
GEN_ID = hw.SiliconGen.APPLE_AGX
TRANSPORTS = hw.XPORT_APPLE_METAL | hw.XPORT_APPLE_AGX_DRM

WAVE_MIN = 32
WAVE_MAX = 32
LDS_BYTES = 32768
TILE_MEM_BYTES = 32768
MAX_WG_SIZE = 1024
TEX_DESC_BYTES = 24
BUF_DESC_BYTES = 16
SAMP_DESC_BYTES = 16
VA_BITS = 48
PITCH_ALIGN = 16
UBO_ALIGN = 16
SSBO_ALIGN = 16

SIL_EXEC = hw.SIL_EXEC_BDA | hw.SIL_EXEC_UNIFIED_MEM | hw.SIL_EXEC_ASYNC_COMPUTE | hw.SIL_EXEC_ASYNC_COPY | hw.SIL_EXEC_TIMESTAMPS | hw.SIL_EXEC_PREEMPTION | hw.SIL_EXEC_WORKGROUP_SHARED | hw.SIL_EXEC_INLINE_CONSTANTS | hw.SIL_EXEC_SUBGROUP_BALLOT | hw.SIL_EXEC_SUBGROUP_SHUFFLE | hw.SIL_EXEC_SUBGROUP_ARITH | hw.SIL_EXEC_ATOMICS_I32 | hw.SIL_EXEC_ATOMICS_I64 | hw.SIL_EXEC_ATOMICS_F32 | hw.SIL_EXEC_FP16 | hw.SIL_EXEC_BF16 | hw.SIL_EXEC_INT8_DOT | hw.SIL_EXEC_MATRIX_CORE | hw.SIL_EXEC_DERIVATIVES
SIL_GFX = hw.SIL_GFX_RASTER | hw.SIL_GFX_INDEXED | hw.SIL_GFX_INDIRECT_DRAW | hw.SIL_GFX_INDIRECT_DISPATCH | hw.SIL_GFX_MULTI_DRAW | hw.SIL_GFX_MESH_SHADERS | hw.SIL_GFX_TESS_SHADERS | hw.SIL_GFX_VRS_PER_DRAW | hw.SIL_GFX_VRS_IMAGE | hw.SIL_GFX_TBDR_TILE_MEM | hw.SIL_GFX_HIZ_LRZ | hw.SIL_GFX_MSAA_2X | hw.SIL_GFX_MSAA_4X | hw.SIL_GFX_ALPHA_TO_COV | hw.SIL_GFX_DEPTH_CLAMP | hw.SIL_GFX_DUAL_SRC_BLEND | hw.SIL_GFX_MULTIVIEW | hw.SIL_GFX_STENCIL_TWOSIDED | hw.SIL_GFX_RT_INLINE | hw.SIL_GFX_RT_PIPELINE
SIL_TEX = hw.SIL_TEX_NATIVE_TILED | hw.SIL_TEX_HW_COMPRESS | hw.SIL_TEX_STORAGE_IMAGE | hw.SIL_TEX_IMAGE_ATOMIC | hw.SIL_TEX_MIP_VIEWS | hw.SIL_TEX_ARRAY_CUBE | hw.SIL_TEX_3D | hw.SIL_TEX_BINDLESS_HEAP | hw.SIL_TEX_DESC_INDEXING | hw.SIL_TEX_BCN | hw.SIL_TEX_ASTC | hw.SIL_TEX_ETC2 | hw.SIL_TEX_HDR16F | hw.SIL_TEX_COMPARE_SAMPLE | hw.SIL_TEX_ANISOTROPY | hw.SIL_TEX_BORDER_COLOR
SIL_SYNC = hw.SIL_SYNC_TIMELINE | hw.SIL_SYNC_BINARY | hw.SIL_SYNC_GPU_EVENTS | hw.SIL_SYNC_SPARSE | hw.SIL_SYNC_ALIASING | hw.SIL_SYNC_IOSURFACE | hw.SIL_SYNC_HDR_PRESENT | hw.SIL_SYNC_VRR_PRESENT

WIRED_EXEC = hw.SIL_EXEC_BDA | hw.SIL_EXEC_UNIFIED_MEM | hw.SIL_EXEC_TIMESTAMPS | hw.SIL_EXEC_INLINE_CONSTANTS | hw.SIL_EXEC_ATOMICS_I32
WIRED_GFX = hw.SIL_GFX_RASTER | hw.SIL_GFX_INDEXED | hw.SIL_GFX_INDIRECT_DRAW
WIRED_TEX = hw.SIL_TEX_BINDLESS_HEAP | hw.SIL_TEX_BCN | hw.SIL_TEX_ASTC | hw.SIL_TEX_HDR16F
WIRED_SYNC = hw.SIL_SYNC_IOSURFACE
