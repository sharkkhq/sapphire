// std/gpu/intel/mi_regs.asm — Layer 0: Intel Gen12/Xe MI Command Streamer, Pipeline State & Descriptors
// Dependencies: none (strictly freestanding Layer 0, dual-arch, 0 bytes emitted on import).

module_version 1, 0, 0

// ============================================================================
// Intel GPU Generation Identifiers (Mesa verx10 convention)
// ============================================================================

enum IntelGen
	GEN8 = 80    // Broadwell (BDW)
	GEN9 = 90    // Skylake / Kaby / Coffee / Comet Lake (SKL..CML)
	GEN11 = 110  // Ice Lake / Elkhart / Jasper Lake (ICL/EHL/JSL)
	GEN12 = 120  // Tiger / Rocket / Alder / Raptor Lake / DG1 (Xe-LP)
	GEN125 = 125 // Arc Alchemist (DG2), Flex (ATS-M) (Xe-HPG)
	GEN127 = 127 // Meteor Lake / Arrow Lake (Xe-LPG / Xe-LPG+)
	XE2 = 200    // Lunar Lake / Arc Battlemage (Xe2-LPG / Xe2-HPG)
	XE3 = 300    // Panther Lake / Wildcat Lake / Nova Lake-U (Xe3-LPG)
end

// ============================================================================
// Command Type & MI Command Streamer Opcodes
// ============================================================================

CMD_TYPE_MI = 0 << 29
CMD_TYPE_3D = 3 << 29

MI_OP_NOOP               = 0x00
MI_OP_USER_INTERRUPT     = 0x02
MI_OP_ARB_CHECK          = 0x05
MI_OP_BATCH_BUFFER_END   = 0x0a
MI_OP_SEMAPHORE_WAIT     = 0x1c
MI_OP_STORE_DATA_IMM     = 0x20
MI_OP_LOAD_REGISTER_IMM  = 0x22
MI_OP_STORE_REGISTER_MEM = 0x24
MI_OP_FLUSH_DW           = 0x26
MI_OP_LOAD_REGISTER_MEM  = 0x29
MI_OP_BATCH_BUFFER_START = 0x31

// Pre-assembled MI command DW0 headers (length field = total dwords - 2)
MI_NOOP_HDR                 = CMD_TYPE_MI | (MI_OP_NOOP << 23)
MI_BB_END_HDR               = CMD_TYPE_MI | (MI_OP_BATCH_BUFFER_END << 23)
MI_BB_START_HDR             = CMD_TYPE_MI | (MI_OP_BATCH_BUFFER_START << 23) | 1
MI_BB_START_PPGTT           = 1 << 8
MI_BB_START_SECOND_LEVEL    = 1 << 22
MI_STORE_DATA_IMM_FORCE_WC  = 1 << 10
MI_STORE_DATA_IMM_QWORD     = 1 << 21
MI_STORE_DATA_IMM_HDR32     = CMD_TYPE_MI | (MI_OP_STORE_DATA_IMM << 23) | 2
MI_STORE_DATA_IMM_HDR64     = CMD_TYPE_MI | (MI_OP_STORE_DATA_IMM << 23) | MI_STORE_DATA_IMM_QWORD | 3
MI_SEMAPHORE_WAIT_HDR_GEN9  = CMD_TYPE_MI | (MI_OP_SEMAPHORE_WAIT << 23) | (1 << 15) | 2 // 4 dw (Gen8..Gen12.5)
MI_SEMAPHORE_WAIT_HDR_XE2   = CMD_TYPE_MI | (MI_OP_SEMAPHORE_WAIT << 23) | (1 << 15) | 3 // 5 dw (Xe2/Xe3)
MI_SEMAPHORE_WAIT_HDR       = MI_SEMAPHORE_WAIT_HDR_XE2
MI_LOAD_REG_IMM_HDR1        = CMD_TYPE_MI | (MI_OP_LOAD_REGISTER_IMM << 23) | 1
MI_FLUSH_DW_HDR             = CMD_TYPE_MI | (MI_OP_FLUSH_DW << 23) | 3

// MI_SEMAPHORE_WAIT compare operations (DW0 bits [14:12])
enum SemaphoreCompare
	GREATER_THAN = 0
	GREATER_OR_EQUAL = 1
	LESS_THAN = 2
	LESS_OR_EQUAL = 3
	EQUAL = 4
	NOT_EQUAL = 5
end

// ============================================================================
// PIPE_CONTROL (Gen12/Xe 6-dword synchronization & cache flush command)
// ============================================================================

CMD_PIPE_CONTROL_HDR  = 0x7a000004
PC_DW0_HDC_FLUSH      = 1 << 9  // DW0[9]:  Gen12+ HDC Pipeline Flush
PC_DW0_UNTYPED_FLUSH  = 1 << 11 // DW0[11]: Gen12.5+/Xe2+ LSC Untyped Data Port Cache Flush
PC_DW0_CCS_FLUSH      = 1 << 13 // DW0[13]: Gen12.5+/Xe2+ CCS Flush

PC_DEPTH_CACHE_FLUSH    = 1 << 0
PC_STALL_AT_SCOREBOARD  = 1 << 1
PC_STATE_CACHE_INV      = 1 << 2
PC_CONST_CACHE_INV      = 1 << 3
PC_VF_CACHE_INV         = 1 << 4
PC_DC_FLUSH_ENABLE      = 1 << 5 // Gen8..Gen12.5 DC Flush; on Xe2/Xe3 = Force Device Coherency
PC_XE2_FORCE_COHERENCY  = 1 << 5
PC_PIPE_CONTROL_FLUSH   = 1 << 7
PC_TEXTURE_CACHE_INV    = 1 << 10
PC_INST_CACHE_INV       = 1 << 11
PC_RENDER_TARGET_FLUSH  = 1 << 12
PC_POST_SYNC_NONE       = 0 << 14
PC_POST_SYNC_IMM        = 1 << 14
PC_POST_SYNC_TIMESTAMP  = 3 << 14
PC_CS_STALL             = 1 << 20
PC_FLUSH_LLC            = 1 << 26
PC_TILE_CACHE_FLUSH     = 1 << 28
PC_COMMAND_CACHE_INV    = 1 << 29
PC_L3_FABRIC_FLUSH      = 1 << 30

PC_COMPUTE_FLUSH_FLAGS  = PC_CS_STALL | PC_DC_FLUSH_ENABLE | PC_STATE_CACHE_INV | PC_CONST_CACHE_INV
PC_GFX_FLUSH_FLAGS      = PC_CS_STALL | PC_RENDER_TARGET_FLUSH | PC_DEPTH_CACHE_FLUSH | PC_DC_FLUSH_ENABLE

// ============================================================================
// Pipeline Select, Base Addresses & Compute Walkers (Gen8 .. Xe3)
// ============================================================================

CMD_PIPELINE_SELECT_3D_GEN8    = 0x69040000
CMD_PIPELINE_SELECT_GPGPU_GEN8 = 0x69040002
CMD_PIPELINE_SELECT_3D         = 0x69040300
CMD_PIPELINE_SELECT_GPGPU      = 0x69040302

CMD_STATE_BASE_ADDRESS_GEN8 = 0x6101000e // 16 dwords (Gen8 BDW)
CMD_STATE_BASE_ADDRESS_GEN9 = 0x61010011 // 19 dwords (Gen9 SKL..CML)
CMD_STATE_BASE_ADDRESS_HDR  = 0x61010014 // 22 dwords (Gen11..Xe3)
CMD_STATE_SIP_HDR           = 0x61020001 // 3 dwords  (Gen8..Xe3)
CMD_STATE_COMPUTE_MODE_XE   = 0x61050000 // 2 dwords  (Gen12.5)
CMD_STATE_COMPUTE_MODE_XE2  = 0x61050001 // 3 dwords  (Xe2/Xe3)
CMD_3DSTATE_BT_POOL_ALLOC   = 0x79190002 // 4 dwords  (Gen8..Xe3)

CMD_MEDIA_VFE_STATE_HDR     = 0x70000007 // 9 dwords  (Gen8..Gen12.0)
CMD_MEDIA_CURBE_LOAD_HDR    = 0x70010002 // 4 dwords  (Gen8..Gen12.0)
CMD_MEDIA_ID_LOAD_HDR       = 0x70020002 // 4 dwords  (Gen8..Gen12.0)
CMD_MEDIA_STATE_FLUSH_HDR   = 0x70040000 // 2 dwords  (Gen8..Gen12.0)
CMD_GPGPU_WALKER_HDR        = 0x7105000d // 15 dwords (Gen8..Gen12.0)

CMD_CFE_STATE_HDR           = 0x72000004 // 6 dwords  (Gen12.5..Xe3)
CMD_COMPUTE_WALKER_HDR      = 0x72080025 // 39 dwords (Gen12.5, IDD@DW18)
CMD_COMPUTE_WALKER_XE2_HDR  = 0x72080026 // 40 dwords (Xe2/Xe3, IDD@DW19)

SBA_MODIFY_ENABLE = 1 << 0

// COMPUTE_WALKER DW4 flags
WALKER_SIMD8             = 0 << 30
WALKER_SIMD16            = 1 << 30
WALKER_SIMD32            = 2 << 30
WALKER_GENERATE_LOCAL_ID = 1 << 29
WALKER_EMIT_LOCAL_XYZ    = 7 << 26
WALKER_EMIT_INLINE       = 1 << 25
WALKER_MSG_SIMD8         = 0 << 17
WALKER_MSG_SIMD16        = 1 << 17
WALKER_MSG_SIMD32        = 2 << 17

// Platform MOCS table indices (hardware 7-bit MOCS field encodes index << 1)
MOCS_GEN9_WB  = 2
MOCS_GEN9_UC  = 1
MOCS_GEN12_WB = 2
MOCS_GEN12_UC = 3
MOCS_DG2_WB   = 3
MOCS_DG2_UC   = 1
MOCS_MTL_WB   = 2
MOCS_MTL_UC   = 5
MOCS_XE2_WB   = 3
MOCS_XE2_UC   = 1

// Platform Xe VM_BIND coherent PAT indices (COH_AT_LEAST_1WAY / 2WAY)
PAT_GEN12_COH = 0
PAT_DG2_COH   = 0
PAT_MTL_COH   = 3
PAT_XE2_COH   = 1
PAT_XE2_COH2  = 2

// ============================================================================
// 3DSTATE_* & 3DPRIMITIVE Commands (Gen8 .. Xe3)
// ============================================================================

CMD_3DSTATE_DEPTH_BUFFER       = 0x78050006 // 8 dwords (Gen8..12.0, Xe2/Xe3)
CMD_3DSTATE_DEPTH_BUFFER_XE    = 0x78050008 // 10 dwords (Gen12.5)
DEPTH_FMT_D32_FLOAT            = 1 << 24    // DW1[26:24] = 1
DEPTH_TILE64                   = 1 << 30    // DW6[31:30] = 1
DEPTH_TILE4                    = 3 << 30    // DW6[31:30] = 3
CMD_3DSTATE_VERTEX_BUFFERS     = 0x78080003 // 5 dwords (1 vertex buffer)
CMD_3DSTATE_VERTEX_ELEMENTS    = 0x78090001 // 3 dwords (1 element)
CMD_3DSTATE_INDEX_BUFFER       = 0x780a0003 // 5 dwords
CMD_3DSTATE_VS                 = 0x78100007 // 9 dwords
CMD_3DSTATE_CLIP               = 0x78120002 // 4 dwords
CMD_3DSTATE_SF                 = 0x78130002 // 4 dwords
CMD_3DSTATE_WM                 = 0x78140000 // 2 dwords
CMD_3DSTATE_PS                 = 0x7820000a // 12 dwords
CMD_3DSTATE_VP_SF_CLIP         = 0x78210000 // 2 dwords
CMD_3DSTATE_VP_CC              = 0x78230000 // 2 dwords
CMD_3DSTATE_BT_POINTERS_PS     = 0x782a0000 // 2 dwords
CMD_3DSTATE_SAMPLER_PS         = 0x782f0000 // 2 dwords
CMD_3DSTATE_PS_EXTRA           = 0x784f0000 // 2 dwords
CMD_3DSTATE_RASTER             = 0x78500003 // 5 dwords
CMD_3DPRIMITIVE_HDR            = 0x7b000005 // 7 dwords

// 3DSTATE_VERTEX_BUFFERS VERTEX_BUFFER_STATE DW0 Address Modify Enable
VB_ADDR_MODIFY_ENABLE = 1 << 14

// 3DPRIMITIVE vertex access type (DW1 bit 8)
PRIM_ACCESS_SEQUENTIAL = 0 << 8
PRIM_ACCESS_RANDOM     = 1 << 8

// 3DPRIMITIVE topologies (DW1 bits [5:0])
enum PrimTopology
	POINTLIST = 1
	LINELIST = 2
	LINESTRIP = 3
	TRILIST = 4
	TRISTRIP = 5
	TRIFAN = 6
end

// 3DSTATE_INDEX_BUFFER index format (DW1 bits [9:8])
IDX_FMT_U8  = 0 << 8
IDX_FMT_U16 = 1 << 8
IDX_FMT_U32 = 2 << 8

// 3DSTATE_RASTER cull modes (DW1 bits [17:16])
RASTER_CULL_NONE  = 1 << 16
RASTER_CULL_FRONT = 2 << 16
RASTER_CULL_BACK  = 3 << 16

// ============================================================================
// Surface, Sampler & Compute Interface Descriptor Hardware Layouts
// ============================================================================

SURF_TYPE_1D     = 0 << 29
SURF_TYPE_2D     = 1 << 29
SURF_TYPE_3D     = 2 << 29
SURF_TYPE_CUBE   = 3 << 29
SURF_TYPE_BUFFER = 4 << 29

SURF_FMT_R32G32B32A32_FLOAT = 0x000 << 18
SURF_FMT_R8G8B8A8_UNORM     = 0x0c7 << 18
SURF_FMT_B8G8R8A8_UNORM     = 0x0c0 << 18
SURF_FMT_BC1_UNORM          = 0x186 << 18
SURF_FMT_BC1_UNORM_SRGB     = 0x18b << 18
SURF_FMT_BC3_UNORM          = 0x188 << 18
SURF_FMT_BC3_UNORM_SRGB     = 0x18d << 18
SURF_FMT_BC4_UNORM          = 0x189 << 18
SURF_FMT_BC5_UNORM          = 0x18a << 18
SURF_FMT_BC6H_UF16          = 0x1a4 << 18
SURF_FMT_BC7_UNORM          = 0x1a2 << 18
SURF_FMT_BC7_UNORM_SRGB     = 0x1a3 << 18
SURF_FMT_RAW                = 0x1ff << 18

SURF_VALIGN_4 = 1 << 16
SURF_VALIGN_8 = 2 << 16
SURF_HALIGN_4 = 1 << 14
SURF_HALIGN_8 = 2 << 14
SURF_SCS_RGBA = (4 << 25) | (5 << 22) | (6 << 19) | (7 << 16) // RED=4, GREEN=5, BLUE=6, ALPHA=7

// Gen12/Xe RENDER_SURFACE_STATE (64 bytes, 16 dwords, 64-byte aligned)
struct RenderSurfaceState
	dw0:  u32
	dw1:  u32
	dw2:  u32
	dw3:  u32
	dw4:  u32
	dw5:  u32
	dw6:  u32
	dw7:  u32
	dw8:  u32
	dw9:  u32
	dw10: u32
	dw11: u32
	dw12: u32
	dw13: u32
	dw14: u32
	dw15: u32
end
assert RenderSurfaceState.SIZE == 64

// Gen12/Xe SAMPLER_STATE (16 bytes, 4 dwords, 16-byte aligned)
struct SamplerState
	dw0: u32
	dw1: u32
	dw2: u32
	dw3: u32
end
assert SamplerState.SIZE == 16

// Gen12/Xe INTERFACE_DESCRIPTOR_DATA (32 bytes, 8 dwords, 32-byte aligned)
struct InterfaceDescriptor
	kernel_start_lo:    u32
	kernel_start_hi:    u32
	dw2:                u32
	sampler_state_ptr:  u32
	binding_table_ptr:  u32
	dw5:                u32
	dw6:                u32
	dw7:                u32
end
assert InterfaceDescriptor.SIZE == 32
