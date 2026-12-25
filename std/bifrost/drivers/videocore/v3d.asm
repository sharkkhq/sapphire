// std/bifrost/drivers/videocore/v3d.asm — Broadcom VideoCore VI/VII (V3D 4.2 RPi 4 / V3D 7.1 RPi 5)
// Status: SCAFFOLD (not yet wired).
// ISA: QPU 16-way SIMD (64-bit VLIW dual ALU add+mul) | Packets: Control List (BCL/RCL) + CSD compute.
// Architecture: TBDR (on-chip 64x64 / 32x32 tile buffer, UIF micro/macro tiling).
// Transport: Linux V3D DRM (/dev/dri/renderD*, DRM_IOCTL_V3D_SUBMIT_CL / SUBMIT_CSD).
//
// Investigation items:
//   - Add QPU 64-bit VLIW shader emitter under std/gpu/videocore/
//   - Implement V3D DRM UAPI (CREATE_BO, SUBMIT_CL, SUBMIT_CSD, SUBMIT_TFU)
//   - Encode BCL (Binning Control List), RCL (Rendering Control List), and UIF texture state

module_version 1, 0, 0

import "std/bifrost/drivers/silicon.asm" as hw

FAMILY = hw.SiliconFamily.VIDEOCORE
GEN_ID = hw.SiliconGen.VIDEOCORE_V3D
TRANSPORTS = hw.XPORT_V3D_DRM

WAVE_MIN = 16
WAVE_MAX = 16
LDS_BYTES = 16384
TILE_MEM_BYTES = 16384
MAX_WG_SIZE = 256
TEX_DESC_BYTES = 32
BUF_DESC_BYTES = 16
SAMP_DESC_BYTES = 32
VA_BITS = 32
PITCH_ALIGN = 64
UBO_ALIGN = 64
SSBO_ALIGN = 16

SIL_EXEC = hw.SIL_EXEC_UNIFIED_MEM | hw.SIL_EXEC_ASYNC_COMPUTE | hw.SIL_EXEC_WORKGROUP_SHARED | hw.SIL_EXEC_ATOMICS_I32 | hw.SIL_EXEC_FP16 | hw.SIL_EXEC_DERIVATIVES
SIL_GFX = hw.SIL_GFX_RASTER | hw.SIL_GFX_INDEXED | hw.SIL_GFX_INDIRECT_DRAW | hw.SIL_GFX_INDIRECT_DISPATCH | hw.SIL_GFX_TBDR_TILE_MEM | hw.SIL_GFX_MSAA_4X | hw.SIL_GFX_ALPHA_TO_COV | hw.SIL_GFX_DEPTH_CLAMP | hw.SIL_GFX_STENCIL_TWOSIDED
SIL_TEX = hw.SIL_TEX_NATIVE_TILED | hw.SIL_TEX_STORAGE_IMAGE | hw.SIL_TEX_MIP_VIEWS | hw.SIL_TEX_ARRAY_CUBE | hw.SIL_TEX_3D | hw.SIL_TEX_ASTC | hw.SIL_TEX_ETC2 | hw.SIL_TEX_HDR16F | hw.SIL_TEX_COMPARE_SAMPLE | hw.SIL_TEX_ANISOTROPY | hw.SIL_TEX_BORDER_COLOR
SIL_SYNC = hw.SIL_SYNC_TIMELINE | hw.SIL_SYNC_BINARY | hw.SIL_SYNC_DMABUF

WIRED_EXEC = 0
WIRED_GFX = 0
WIRED_TEX = 0
WIRED_SYNC = 0
