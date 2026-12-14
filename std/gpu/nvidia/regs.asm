// std/gpu/nvidia/regs.asm — Layer 0: NVIDIA Kepler/Maxwell/Pascal/Volta/Turing/Ampere/Ada Pushbuffer, QMD, SPH, TIC/TSC & Class Constants
// Dependencies: none (strictly freestanding Layer 0, dual-arch, 0 bytes emitted on import).

module_version 1, 0, 0

// ============================================================================
// Architecture / SM Identifiers & Engine Class IDs
// ============================================================================

SM_KEPLER_30 = 30
SM_KEPLER_32 = 32
SM_KEPLER_35 = 35
SM_KEPLER_37 = 37
SM_MAXWELL_50 = 50
SM_MAXWELL_52 = 52
SM_MAXWELL_53 = 53
SM_PASCAL_60 = 60
SM_PASCAL_61 = 61
SM_PASCAL_62 = 62
SM_VOLTA     = 70
SM_TURING    = 75
SM_AMPERE_80 = 80
SM_AMPERE_86 = 86
SM_ADA       = 89

// Hardware Engine Classes (Compute / 3D / Copy Engine / I2M / Host GPFIFO)
CLS_KEPLER_COMPUTE_A     = 0xa0c0
CLS_KEPLER_COMPUTE_B     = 0xa1c0
CLS_MAXWELL_COMPUTE_A    = 0xb0c0
CLS_MAXWELL_COMPUTE_B    = 0xb1c0
CLS_PASCAL_COMPUTE_A     = 0xc0c0
CLS_PASCAL_COMPUTE_B     = 0xc1c0
CLS_VOLTA_COMPUTE_A      = 0xc3c0
CLS_TURING_COMPUTE_A     = 0xc5c0
CLS_AMPERE_COMPUTE_A     = 0xc6c0
CLS_AMPERE_COMPUTE_B     = 0xc7c0
CLS_ADA_COMPUTE_A        = 0xc9c0
CLS_HOPPER_COMPUTE_A     = 0xcbc0
CLS_BLACKWELL_COMPUTE_A  = 0xcdc0
CLS_BLACKWELL_COMPUTE_B  = 0xcec0

CLS_KEPLER_3D_A          = 0xa097
CLS_KEPLER_3D_B          = 0xa197
CLS_KEPLER_3D_C          = 0xa297
CLS_MAXWELL_3D_A         = 0xb097
CLS_MAXWELL_3D_B         = 0xb197
CLS_PASCAL_3D_A          = 0xc097
CLS_PASCAL_3D_B          = 0xc197
CLS_VOLTA_3D_A           = 0xc397
CLS_TURING_3D_A          = 0xc597
CLS_AMPERE_3D_A          = 0xc697
CLS_AMPERE_3D_B          = 0xc797
CLS_ADA_3D_A             = 0xc997
CLS_HOPPER_3D_A          = 0xcb97

CLS_KEPLER_DMA_COPY_A    = 0xa0b5
CLS_MAXWELL_DMA_COPY_A   = 0xb0b5
CLS_PASCAL_DMA_COPY_A    = 0xc0b5
CLS_PASCAL_DMA_COPY_B    = 0xc1b5
CLS_VOLTA_DMA_COPY_A     = 0xc3b5
CLS_TURING_DMA_COPY_A    = 0xc5b5
CLS_AMPERE_DMA_COPY_A    = 0xc6b5
CLS_AMPERE_DMA_COPY_B    = 0xc7b5
CLS_HOPPER_DMA_COPY_A    = 0xc8b5

CLS_KEPLER_I2M_A         = 0xa040
CLS_KEPLER_I2M_B         = 0xa140

CLS_KEPLER_CHANNEL_GPFIFO_A  = 0xa06f
CLS_KEPLER_CHANNEL_GPFIFO_B  = 0xa16f
CLS_KEPLER_CHANNEL_GPFIFO_C  = 0xa26f
CLS_MAXWELL_CHANNEL_GPFIFO_A = 0xb06f
CLS_PASCAL_CHANNEL_GPFIFO_A  = 0xc06f
CLS_VOLTA_CHANNEL_GPFIFO_A   = 0xc36f
CLS_TURING_CHANNEL_GPFIFO_A  = 0xc46f
CLS_AMPERE_CHANNEL_GPFIFO_A  = 0xc56f
CLS_AMPERE_CHANNEL_GPFIFO_B  = 0xc76f
CLS_HOPPER_CHANNEL_GPFIFO_A  = 0xc86f

// ============================================================================
// Pushbuffer Method Header Encoding (NV906F / NVB06F DMA)
//   [31:29] SEC_OP     (1=INC, 3=NON_INC, 4=IMMD, 5=ONE_INC)
//   [28:16] COUNT      (13-bit dword count, or 13-bit inline data for IMMD)
//   [15:13] SUBCH      (3-bit subchannel 0..7)
//   [11:0]  METHOD_DW  (method byte offset >> 2)
// ============================================================================

PB_OP_INC       = 1
PB_OP_NON_INC   = 3
PB_OP_IMMD      = 4
PB_OP_ONE_INC   = 5

PB_OP_SHIFT     = 29
PB_COUNT_SHIFT  = 16
PB_SUBCH_SHIFT  = 13
PB_MAX_COUNT    = 0x1fff

// Hardware Subchannel Assignments (cla06fsubch.h / nv_push.h)
enum Subchannel
	GRAPHICS = 0
	COMPUTE = 1
	I2M = 2
	TWOD = 3
	COPY = 4
	SW = 5
end

// GPFIFO 64-bit Entry Bitfields (word0 = va[31:2]<<2; word1 = va[39:32] | flags | len_dw<<10 | sync<<31)
GPFIFO_W1_PRIV       = 1 << 8
GPFIFO_W1_LEVEL      = 1 << 9
GPFIFO_W1_LEN_SHIFT  = 10
GPFIFO_W1_LEN_MAX    = 0x1fffff
GPFIFO_W1_SYNC       = 1 << 31

// ============================================================================
// Shared Shader / CB0 / Memory Window Hardware Constants
// ============================================================================

SHADER_ALIGN         = 128
QMD_ALIGN            = 256
QMD_SIZE             = 256
QMD_DWORDS           = 64
CB_ALIGN             = 256

// Reserved shader shared & local memory windows (VA allocator must never map BOs in [0xfe00_0000, 0x1_0000_0000))
SHADER_SHARED_WINDOW_VA = 0xfe000000
SHADER_LOCAL_WINDOW_VA  = 0xff000000

// Sapphire Constant Buffer 0 (c[0x0][off]) ABI Contract
//   [0x000..0x01f] buf0..buf3  (4 x u64 GPU VAs, 32 B = 2 vec4s)
//   [0x020..0x11f] u0..u63     (64 x u32 uniforms, 256 B = 16 vec4s)
//   [0x120..0x12f] tex0..tex3  (4 x u32 bindless TIC/TSC handles, 16 B = 1 vec4)
//   Total CB0 size = 512 B (256B-aligned, SIZE_SHIFTED4 = 32)
CB0_BUF_BASE         = 0x000
CB0_UNIF_BASE        = 0x020
CB0_TEX_BASE         = 0x120
CB0_SIZE             = 0x200
CB0_SIZE_SHIFTED4    = CB0_SIZE >> 4
CB0_BUF_CBASE_VEC4   = 0
CB0_USER_CBASE_VEC4  = 2

// ============================================================================
// Host GPFIFO Channel Methods (clc46f.h .. clca6f.h, subchannel 0)
// ============================================================================

MTH_HOST_SEM_ADDR_LO    = 0x005c
MTH_HOST_SEM_ADDR_HI    = 0x0060
MTH_HOST_SEM_PAYLOAD_LO = 0x0064
MTH_HOST_SEM_PAYLOAD_HI = 0x0068
MTH_HOST_SEM_EXECUTE    = 0x006c

// RELEASE | RELEASE_WFI_EN | PAYLOAD_SIZE_64BIT | TIMESTAMP_DIS
HOST_SEM_EXEC_RELEASE_WFI64 = 0x01100001

// ============================================================================
// Compute Class Methods (clc3c0.h / clc5c0.h / clc7c0.h / clc9c0.h, subchannel 1)
// ============================================================================

MTH_SET_OBJECT                          = 0x0000
MTH_WAIT_FOR_IDLE                       = 0x0110

// Ampere+ (0xc6c0/0xc7c0/0xc9c0) 64-bit report semaphores
MTH_CS_SEM_PAYLOAD_LO                   = 0x0158
MTH_CS_SEM_PAYLOAD_HI                   = 0x015c
MTH_CS_SEM_ADDR_LO                      = 0x0160
MTH_CS_SEM_ADDR_HI                      = 0x0164
MTH_CS_SEM_EXECUTE                      = 0x0168

// Pre-Volta (Kepler / Maxwell / Pascal) Compute Methods
MTH_CS_PREVOLTA_SET_SHARED_MEM_WINDOW   = 0x0214 // 32-bit window (< 0xc0c0)
MTH_CS_SET_MAXWELL_TEX_HDR              = 0x0218 // Maxwell / Pascal TIC v2 select (= 1)
MTH_CS_INVALIDATE_SHADER_CACHES         = 0x021c
MTH_CS_SET_SHARED_MEM_WINDOW_A          = 0x02a0 // Pascal+ 64-bit window (>= 0xc0c0)
MTH_CS_SET_SHARED_MEM_WINDOW_B          = 0x02a4
MTH_CS_SEND_PCAS_A                      = 0x02b4
MTH_CS_SEND_PCAS_B                      = 0x02b8
MTH_CS_SEND_SIGNALING_PCAS_B            = 0x02bc // Kepler..Turing (< 0xc6c0)
MTH_CS_SEND_SIGNALING_PCAS2_B           = 0x02c0 // Ampere / Ada   (>= 0xc6c0)
MTH_CS_SET_LOCAL_MEM_NON_THROTTLED_A    = 0x02e4
MTH_CS_SET_LOCAL_MEM_NON_THROTTLED_B    = 0x02e8
MTH_CS_SET_LOCAL_MEM_NON_THROTTLED_C    = 0x02ec
MTH_CS_SET_INLINE_QMD_ADDR_A            = 0x0318
MTH_CS_SET_INLINE_QMD_ADDR_B            = 0x031c
MTH_CS_LOAD_INLINE_QMD_DATA             = 0x0320
MTH_CS_PREVOLTA_SET_LOCAL_MEM_WINDOW    = 0x077c // 32-bit window (< 0xc0c0)
MTH_CS_SET_LOCAL_MEM_A                  = 0x0790
MTH_CS_SET_LOCAL_MEM_B                  = 0x0794
MTH_CS_SET_LOCAL_MEM_WINDOW_A           = 0x07b0 // Pascal+ 64-bit window (>= 0xc0c0)
MTH_CS_SET_LOCAL_MEM_WINDOW_B           = 0x07b4
MTH_CS_SET_PROGRAM_REGION_A             = 0x1608 // Kepler / Maxwell / Pascal (< 0xc3c0)
MTH_CS_SET_PROGRAM_REGION_B             = 0x160c
MTH_CS_INVALIDATE_SHADER_CACHES_NO_WFI  = 0x1698

// Legacy 32-bit report semaphore (Volta..Ada)
MTH_CS_REPORT_SEM_A                     = 0x1b00
MTH_CS_REPORT_SEM_B                     = 0x1b04
MTH_CS_REPORT_SEM_C                     = 0x1b08
MTH_CS_REPORT_SEM_D                     = 0x1b0c

// PCAS action flags
PCAS_B_INVALIDATE_SCHEDULE              = 0x00000003 // INVALIDATE | SCHEDULE
PCAS2_B_INVALIDATE_COPY_SCHEDULE        = 0x00000003
PCAS2_B_SCHEDULE                        = 0x00000002

// INVALIDATE_SHADER_CACHES_NO_WFI flags
INV_CACHE_INSTRUCTION                   = 1 << 0
INV_CACHE_GLOBAL_DATA                   = 1 << 4
INV_CACHE_CONSTANT                      = 1 << 12
INV_CACHE_ALL                           = INV_CACHE_INSTRUCTION | INV_CACHE_GLOBAL_DATA | INV_CACHE_CONSTANT

// REPORT_SEM_D (0x1b0c) flags
REPORT_SEM_D_OP_RELEASE                 = 0
REPORT_SEM_D_OP_REPORT_ONLY             = 2
REPORT_SEM_D_FLUSH_DISABLE              = 1 << 2
REPORT_SEM_D_AWAKEN_ENABLE              = 1 << 20
REPORT_SEM_D_STRUCT_FOUR_WORDS          = 0 << 28
REPORT_SEM_D_STRUCT_ONE_WORD            = 1 << 28

// Ampere+ CS_SEM_EXECUTE (0x0168) flags
CS_SEM_EXEC_OP_RELEASE                  = 0
CS_SEM_EXEC_STRUCT_FOUR_WORDS           = 0 << 3
CS_SEM_EXEC_STRUCT_ONE_WORD             = 1 << 3
CS_SEM_EXEC_STRUCT_TWO_WORDS            = 2 << 3
CS_SEM_EXEC_PAYLOAD_64BIT               = 1 << 12

// QMD Version Constants & Selectors
QMD_VER_06        = 0  // QMD v0.6 (Kepler A 0xa0c0)
QMD_VER_17        = 1  // QMD v1.7 (Kepler B 0xa1c0, Maxwell 0xb0c0/0xb1c0)
QMD_VER_21        = 21 // QMD v2.1 (Pascal 0xc0c0/0xc1c0)
QMD_VER_22        = 2  // QMD v2.2 (Volta/Turing 0xc3c0/0xc5c0)
QMD_VER_30        = 3  // QMD v3.0 (Ampere/Ada 0xc6c0/0xc7c0/0xc9c0)

QMD_VER_0_6_MAJOR = 0
QMD_VER_0_6_MINOR = 6
QMD_VER_1_7_MAJOR = 1
QMD_VER_1_7_MINOR = 7
QMD_VER_2_1_MAJOR = 2
QMD_VER_2_1_MINOR = 1
QMD_VER_2_2_MAJOR = 2
QMD_VER_2_2_MINOR = 2
QMD_VER_3_0_MAJOR = 3
QMD_VER_3_0_MINOR = 0

QMD_L1_CFG_16K        = 1
QMD_L1_CFG_32K        = 2
QMD_L1_CFG_48K        = 3
QMD_SASS_VER_PREVOLTA = 0x30

// QMD Shared Memory Config Encodings: (size_kb / 4) + 1
QMD_SMEM_CFG_8K   = 3   // (8/4)+1
QMD_SMEM_CFG_16K  = 5   // (16/4)+1
QMD_SMEM_CFG_32K  = 9   // (32/4)+1
QMD_SMEM_CFG_64K  = 17  // (64/4)+1
QMD_SMEM_CFG_96K  = 25  // (96/4)+1

// ============================================================================
// Copy Engine / DMA Methods (clc3b5.h / clc5b5.h / clc7b5.h, subchannel 4)
// ============================================================================

MTH_CE_SET_SEM_A               = 0x0240
MTH_CE_SET_SEM_B               = 0x0244
MTH_CE_SET_SEM_PAYLOAD         = 0x0248
MTH_CE_SET_SRC_PHYS_MODE       = 0x0260
MTH_CE_SET_DST_PHYS_MODE       = 0x0264
MTH_CE_LAUNCH_DMA              = 0x0300
MTH_CE_OFFSET_IN_UPPER         = 0x0400
MTH_CE_OFFSET_IN_LOWER         = 0x0404
MTH_CE_OFFSET_OUT_UPPER        = 0x0408
MTH_CE_OFFSET_OUT_LOWER        = 0x040c
MTH_CE_LINE_LENGTH_IN          = 0x0418
MTH_CE_SET_REMAP_CONST_A       = 0x0700
MTH_CE_SET_REMAP_CONST_B       = 0x0704
MTH_CE_SET_REMAP_COMPONENTS    = 0x0708

CE_DMA_MEMCOPY_PIPELINED       = 0x00000185
CE_DMA_MEMSET_PIPELINED        = 0x00000585
CE_DMA_SEM_RELEASE_ONE_WORD    = 0x0000000c

// ============================================================================
// 3D Graphics Class Methods (clc597.h / clc797.h / clc997.h, subchannel 0)
// ============================================================================

MTH_3D_DRAW_VA_BEGIN_END_A     = 0x0270
MTH_3D_DRAW_VA_BEGIN_END_B     = 0x0274
MTH_3D_SET_VERTEX_STREAM_SZ_A  = 0x0600 // + j*8
MTH_3D_SET_VERTEX_STREAM_SZ_B  = 0x0604 // + j*8

// Color Target j (0..7, stride 0x40)
MTH_3D_CT_BASE                 = 0x0800
MTH_3D_CT_STRIDE               = 0x40
MTH_3D_CT_OFF_A                = 0x00
MTH_3D_CT_OFF_B                = 0x04
MTH_3D_CT_OFF_WIDTH            = 0x08
MTH_3D_CT_OFF_HEIGHT           = 0x0c
MTH_3D_CT_OFF_FORMAT           = 0x10
MTH_3D_CT_OFF_MEMORY           = 0x14
MTH_3D_CT_OFF_THIRD_DIM        = 0x18
MTH_3D_CT_OFF_ARRAY_PITCH      = 0x1c
MTH_3D_CT_OFF_LAYER            = 0x20

// Color Target Formats (NVC597/NVC797)
CT_FMT_DISABLED                = 0x00
CT_FMT_R32_UINT                = 0xc9
CT_FMT_A8R8G8B8_UNORM          = 0xcf
CT_FMT_A8B8G8R8_UNORM          = 0xd5
CT_FMT_R16G16B16A16_FLOAT      = 0xca
CT_FMT_R32G32B32A32_FLOAT      = 0xc0
CT_MEM_LAYOUT_BLOCKLINEAR      = 0 << 12
CT_MEM_LAYOUT_PITCH            = 1 << 12

// Viewport j (0..15, scale/offset stride 0x20, clip stride 0x10)
MTH_3D_VP_SCALE_X              = 0x0a00
MTH_3D_VP_SCALE_Y              = 0x0a04
MTH_3D_VP_SCALE_Z              = 0x0a08
MTH_3D_VP_OFFSET_X             = 0x0a0c
MTH_3D_VP_OFFSET_Y             = 0x0a10
MTH_3D_VP_OFFSET_Z             = 0x0a14
MTH_3D_VP_CLIP_HORIZ           = 0x0c00
MTH_3D_VP_CLIP_VERT            = 0x0c04
MTH_3D_VP_CLIP_MIN_Z           = 0x0c08
MTH_3D_VP_CLIP_MAX_Z           = 0x0c0c

MTH_3D_SET_VERTEX_ARRAY_START  = 0x0d74
MTH_3D_DRAW_VERTEX_ARRAY       = 0x0d78

// Scissor j (0..15, stride 0x10)
MTH_3D_SCISSOR_ENABLE          = 0x0e00
MTH_3D_SCISSOR_HORIZ           = 0x0e04
MTH_3D_SCISSOR_VERT            = 0x0e08

// Depth/Stencil (ZT) & Surface Clip
MTH_3D_ZT_A                    = 0x0fe0
MTH_3D_ZT_B                    = 0x0fe4
MTH_3D_ZT_FORMAT               = 0x0fe8
MTH_3D_ZT_BLOCK_SIZE           = 0x0fec
MTH_3D_ZT_ARRAY_PITCH          = 0x0ff0
MTH_3D_SURFACE_CLIP_HORIZ      = 0x0ff4
MTH_3D_SURFACE_CLIP_VERT       = 0x0ff8
MTH_3D_ZT_SIZE_A               = 0x1228
MTH_3D_ZT_SIZE_B               = 0x122c
MTH_3D_ZT_SIZE_C               = 0x1230
MTH_3D_ZT_SELECT               = 0x1538

ZT_FMT_Z32_FLOAT               = 0x0a
ZT_FMT_Z16_UNORM               = 0x13
ZT_FMT_Z24_S8                  = 0x14

// Vertex attributes, draw begin/end, CT write masks
MTH_3D_SET_VERTEX_ATTR_A       = 0x1160 // + i*4
MTH_3D_END                     = 0x1614
MTH_3D_BEGIN                   = 0x1618
MTH_3D_SET_CT_WRITE            = 0x1a00 // + i*4
MTH_3D_VERTEX_STREAM_FMT       = 0x1c00 // + j*0x10
MTH_3D_VERTEX_STREAM_LOC_A     = 0x1c04 // + j*0x10
MTH_3D_VERTEX_STREAM_LOC_B     = 0x1c08 // + j*0x10

// Primitive Topologies (MTH_3D_BEGIN)
PRIM_POINTS                    = 0
PRIM_LINES                     = 1
PRIM_LINE_STRIP                = 3
PRIM_TRIANGLES                 = 4
PRIM_TRIANGLE_STRIP            = 5

MTH_3D_SET_MAXWELL_TEX_HDR     = 0x0f10
MTH_3D_SET_PROGRAM_REGION_A    = 0x1608
MTH_3D_SET_PROGRAM_REGION_B    = 0x160c

// Pipeline Shader Stage j (stride 0x40; slot 1=VS, slot 5=PS)
MTH_3D_PIPE_BASE               = 0x2000
MTH_3D_PIPE_STRIDE             = 0x40
MTH_3D_PIPE_OFF_SHADER         = 0x00
MTH_3D_PIPE_OFF_PROG_OFF       = 0x04 // Pre-Volta (< 0xc397) 32-bit offset from PROGRAM_REGION
MTH_3D_PIPE_OFF_REG_COUNT      = 0x0c
MTH_3D_PIPE_OFF_BINDING        = 0x10
MTH_3D_PIPE_OFF_PROG_ADDR_A    = 0x14
MTH_3D_PIPE_OFF_PROG_ADDR_B    = 0x18

// Constant Buffer Selector & Binding Group
MTH_3D_CB_SELECTOR_A           = 0x2380
MTH_3D_CB_SELECTOR_B           = 0x2384
MTH_3D_CB_SELECTOR_C           = 0x2388
MTH_3D_CB_LOAD_OFFSET          = 0x238c
MTH_3D_CB_LOAD_DATA            = 0x2390
MTH_3D_BIND_GROUP_CB           = 0x2410 // + group*0x20 (group 0=VS, group 4=PS)

// ============================================================================
// Shader Program Header (SPH v3 = 80 B / SPH v4 = 128 B) & TIC/TSC (32 B each)
// ============================================================================

SPH_V3_SIZE        = 80
SPH_V3_DWORDS      = 20
SPH_V4_SIZE        = 128
SPH_V4_DWORDS      = 32

SPH_TYPE_VTG       = 1
SPH_TYPE_PS        = 2

enum SphStage
	VERTEX = 1
	TESS_CTL = 2
	TESS_EVL = 3
	GEOMETRY = 4
	PIXEL = 5
end

enum SphImap
	UNUSED = 0
	CONSTANT = 1
	PERSP = 2
	LINEAR = 3
end

TIC_SIZE           = 32
TIC_DWORDS         = 8
TSC_SIZE           = 32
TSC_DWORDS         = 8

// TIC Header Version & Component Formats (NVC597_TEXHEAD_BL / PITCH)
TIC_HDR_VER_PITCH  = 2
TIC_HDR_VER_BL     = 3
TIC_FMT_RGBA8      = 0x08 // A8B8G8R8 (R8G8B8A8) per clc597tex.h:836 (0x2a is X8Z24!)
TIC_FMT_R32        = 0x0f
TIC_DATA_UNORM     = 2
TIC_DATA_UINT      = 4
TIC_DATA_FLOAT     = 7

enum TicSource
	ZERO = 0
	R = 2
	G = 3
	B = 4
	A = 5
	ONE_FLOAT = 7
end
TIC_TYPE_2D        = 2
TIC_TYPE_2D_PITCH  = 7

// Kepler TIC v1 (NVA097_TEXHEADV2)
TIC_V1_FMT_RGBA8    = 0x08
TIC_V1_LAYOUT_PITCH = 1 << 18

// TSC Address Modes & Filters
TSC_ADDR_WRAP      = 0
TSC_ADDR_CLAMP_EDGE = 2
TSC_FILTER_NEAREST = 1
TSC_FILTER_LINEAR  = 2
TSC_MIP_NONE       = 1
