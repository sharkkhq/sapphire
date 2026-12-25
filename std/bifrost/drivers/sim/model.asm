// std/bifrost/drivers/sim/model.asm — Deterministic Behavioral & Hazard Verification Model
// Status: ACTIVE REFERENCE MODEL (std/bifrost/drivers/sim.asm; 250/250 contracts proven across 6 ABIs).
// Purpose: Validates resource lifetimes, generational handles, bounds, state signatures,
//          barriers, and memory hazards with zero OS/hardware dependencies. Never executes shaders.

module_version 1, 0, 0

import "std/bifrost/drivers/silicon.asm" as hw

FAMILY = hw.SiliconFamily.SIM
GEN_ID = hw.SiliconGen.SIM_MODEL
TRANSPORTS = hw.XPORT_NONE

WAVE_MIN = 1
WAVE_MAX = 1
LDS_BYTES = 0
TILE_MEM_BYTES = 0
MAX_WG_SIZE = 1024
TEX_DESC_BYTES = 48
BUF_DESC_BYTES = 16
SAMP_DESC_BYTES = 16
VA_BITS = 48
PITCH_ALIGN = 16
UBO_ALIGN = 16
SSBO_ALIGN = 16

SIL_EXEC = 0
SIL_GFX = 0
SIL_TEX = 0
SIL_SYNC = 0

WIRED_EXEC = hw.SIL_EXEC_BDA | hw.SIL_EXEC_ASYNC_COMPUTE | hw.SIL_EXEC_TIMESTAMPS
WIRED_GFX = hw.SIL_GFX_INDEXED | hw.SIL_GFX_INDIRECT_DRAW | hw.SIL_GFX_INDIRECT_DISPATCH | hw.SIL_GFX_MSAA_2X | hw.SIL_GFX_MSAA_4X | hw.SIL_GFX_STENCIL_TWOSIDED
WIRED_TEX = hw.SIL_TEX_BINDLESS_HEAP | hw.SIL_TEX_HDR16F
WIRED_SYNC = hw.SIL_SYNC_ALIASING
