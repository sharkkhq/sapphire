// std/bifrost/types.asm — Layer 0: Bifrost Core Prefix-Free Portable GPU ABI Types & Enums
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64) + EXE1.
// Dependencies: none (strictly freestanding, 0 bytes emitted on import).
// All structs use explicit C layout, explicit padding, and compile-time size/offset assertions.

module_version 1, 0, 0

// ============================================================================
// Status / Error Codes (0 = OK, negative = failure)
// ============================================================================
enum Status
	OK = 0
	INVALID = -1
	OOM = -2
	NO_DEVICE = -3
	IO = -4
	OVERFLOW = -5
	TIMEOUT = -6
	LOST = -7
	OUT_OF_DATE = -8
	UNSUPPORTED = -9
	BUSY = -10
	HAZARD = -11
end

OK              = 0
ERR_INVALID     = -1
ERR_OOM         = -2
ERR_NO_DEVICE   = -3
ERR_IO          = -4
ERR_OVERFLOW    = -5
ERR_TIMEOUT     = -6
ERR_LOST        = -7
ERR_OUT_OF_DATE = -8
ERR_UNSUPPORTED = -9
ERR_BUSY        = -10
ERR_HAZARD      = -11

// ============================================================================
// Memory Domains & Usage Flags (bitmask)
// ============================================================================
enum Mem
	GPU = 1
	UPLOAD = 2
	READBACK = 4
	EXPORT = 8
	SHADER = 16
	CMD = 32
	COHERENT = 64
end

MEM_GPU      = 1
MEM_UPLOAD   = 2
MEM_READBACK = 4
MEM_EXPORT   = 8
MEM_SHADER   = 16
MEM_CMD      = 32
MEM_COHERENT = 64

// ============================================================================
// Pixel & Depth Formats
// ============================================================================
enum Format
	NONE = 0
	RGBA8 = 1
	BGRA8 = 2
	RGBA16F = 3
	RGBA32F = 4
	R32U = 5
	D32F = 6
	R8 = 7
	R32F = 8
	RG16F = 9
	RGBA8_SRGB = 10
	RGBA8_SNORM = 11
	BC1 = 12
	BC1_SRGB = 13
	BC3 = 14
	BC3_SRGB = 15
	BC4 = 16
	BC5 = 17
	BC6H_UF16 = 18
	BC7 = 19
	BC7_SRGB = 20
	ASTC_4X4 = 21
	ASTC_4X4_SRGB = 22
	BC2 = 23
	BC2_SRGB = 24
	BC4_SNORM = 25
	BC5_SNORM = 26
	BC6H_SF16 = 27
	RGB10A2 = 28 // UNORM, R in bits 0..9, alpha in 30..31
	R11G11B10F = 29 // Unsigned float, R in bits 0..10
	D32F_S8 = 30 // Attachment only: separate tiled Z32F and S8 planes
end

FMT_NONE          = 0 // advise:ignore enum-opportunity
FMT_RGBA8         = 1
FMT_BGRA8         = 2
FMT_RGBA16F       = 3
FMT_RGBA32F       = 4
FMT_R32U          = 5
FMT_D32F          = 6
FMT_R8            = 7
FMT_R32F          = 8
FMT_RG16F         = 9
FMT_RGBA8_SRGB    = 10
FMT_RGBA8_SNORM   = 11
FMT_BC1           = 12
FMT_BC1_SRGB      = 13
FMT_BC3           = 14
FMT_BC3_SRGB      = 15
FMT_BC4           = 16
FMT_BC5           = 17
FMT_BC6H_UF16     = 18
FMT_BC7           = 19
FMT_BC7_SRGB      = 20
FMT_ASTC_4X4      = 21
FMT_ASTC_4X4_SRGB = 22
FMT_BC2           = 23
FMT_BC2_SRGB      = 24
FMT_BC4_SNORM     = 25
FMT_BC5_SNORM     = 26
FMT_BC6H_SF16     = 27
FMT_RGB10A2       = 28
FMT_R11G11B10F    = 29
FMT_D32F_S8       = 30
// Single-plane format_info / sampling table limit, excluding planar attachments.
FORMAT_COUNT = FMT_R11G11B10F + 1
EXTENDED_BC_COUNT = FMT_BC6H_SF16 - FMT_BC2 + 1

// Independent single-level texture uses. LINEAR means spatial filtering.
USAGE_SAMPLE = 1
USAGE_LINEAR = 2
USAGE_COLOR = 4
USAGE_DEPTH = 8
USAGE_STORAGE = 16
USAGE_STENCIL = 32

// Uncompressed formats occupy one texel per block. Sample requirements are capability bits.
struct FormatInfo, layout=c
	block_width: u8
	block_height: u8
	bytes_per_block: u8
	srgb: u8
	sample_caps: u32
end
assert FormatInfo.SIZE == 8

// ============================================================================
// Fixed-Function Rasterizer, Blend, Depth & Sampler States
// (Zero-values are clean defaults so `{ ..0 }` literals need minimal fields.)
// ============================================================================
enum Blend
	OPAQUE = 0
	ALPHA = 1
	PREMUL = 2
	ADDITIVE = 3
end

BLEND_OPAQUE   = 0 // advise:ignore enum-opportunity
BLEND_ALPHA    = 1
BLEND_PREMUL   = 2
BLEND_ADDITIVE = 3

enum Cull
	NONE = 0
	BACK = 1
	FRONT = 2
end

CULL_NONE  = 0
CULL_BACK  = 1
CULL_FRONT = 2

enum Front
	CCW = 0
	CW = 1
end

enum Compare
	AUTO = 0
	LESS = 1
	LEQUAL = 2
	GREATER = 3
	GEQUAL = 4
	EQUAL = 5
	ALWAYS = 6
	NEVER = 7
end

enum DepthWrite
	AUTO = 0
	ON = 1
	OFF = 2
end

DEPTH_WRITE_AUTO = 0 // advise:ignore enum-opportunity
DEPTH_WRITE_ON   = 1
DEPTH_WRITE_OFF  = 2

// Fixed-rate variable-rate shading. VRS_2X1 coarsens along x, VRS_1X2 along y, and
// VRS_2X2 is both bits, so any coarse request tests against VRS_2X2.
// Per-attachment write suppression occupies one 4-bit slot per color attachment:
// NO_RED/NO_GREEN/NO_BLUE/NO_ALPHA (and their union NO_COLOR) describe attachment 0,
// and MRT i (0..3) uses the same mask shifted left by 4*i (bits 8+4i .. 11+4i).
// Bits 4..7 (GFX_EQUATION_BITS) each switch one attachment from blend factors to
// a blend equation; see GFX_EQUATION_SHIFT below.
enum GfxFlags
	DEPTH_NO_WRITE = 1
	ALPHA_KILL = 2
	VRS_2X1 = 4
	VRS_1X2 = 8
	VRS_2X2 = 12
	NO_RED = 256
	NO_GREEN = 512
	NO_BLUE = 1024
	NO_ALPHA = 2048
	NO_COLOR = 3840
end

GFX_FLAG_DEPTH_NO_WRITE = 1
GFX_FLAG_ALPHA_KILL     = 2
GFX_FLAG_VRS_2X1        = 4
GFX_FLAG_VRS_1X2        = 8
GFX_FLAG_VRS_2X2        = 12
GFX_FLAG_NO_RED         = 256
GFX_FLAG_NO_GREEN       = 512
GFX_FLAG_NO_BLUE        = 1024
GFX_FLAG_NO_ALPHA       = 2048
GFX_FLAG_NO_COLOR       = 3840
GFX_COLOR_MASK_BITS = GFX_FLAG_NO_COLOR * 0x1111

// Independent blend presets for color attachments 1..3 pack two bits each into
// GfxDesc.flags; attachment 0 uses GfxDesc.blend with the same Blend values.
GFX_BLEND1_SHIFT = 24
GFX_BLEND2_SHIFT = 26
GFX_BLEND3_SHIFT = 28
GFX_BLEND_BITS = 0x3f000000

// Per-attachment blend equations. Set flag bit (GFX_EQUATION_SHIFT + i) for color
// attachment i (0..3): MRT0 reads its preset from GfxDesc.blend, MRT1..3 read theirs
// from the two-bit fields at GFX_BLEND1_SHIFT..GFX_BLEND3_SHIFT in GfxDesc.flags.
// With the bit clear those codes select BLEND_OPAQUE/ALPHA/PREMUL/ADDITIVE. With it
// set the same 0/1/2/3 codes select a ONE/ONE RGBA equation instead:
//   0 = GFX_EQUATION_MIN              min(src, dst)
//   1 = GFX_EQUATION_MAX              max(src, dst)
//   2 = GFX_EQUATION_SUBTRACT         src - dst
//   3 = GFX_EQUATION_REVERSE_SUBTRACT dst - src
// Example: SUBTRACT on MRT1 sets flags = (1 << (GFX_EQUATION_SHIFT + 1)) |
// (GFX_EQUATION_SUBTRACT << GFX_BLEND1_SHIFT). Check CAP_BLEND_EQUATIONS before
// setting any equation bit; other drivers return ERR_UNSUPPORTED.
GFX_EQUATION_SHIFT = 4
GFX_EQUATION_BITS = 0xf0
GFX_EQUATION_MIN = 0 // advise:ignore enum-opportunity
GFX_EQUATION_MAX = 1
GFX_EQUATION_SUBTRACT = 2
GFX_EQUATION_REVERSE_SUBTRACT = 3

// Custom blend and logic operations occupy the top two GfxDesc.flags bits.
// With GFX_FLAG_CUSTOM_BLEND, GFX_EQUATION_BITS selects the nonempty set of
// attachments sharing the custom blend; all others are opaque. GFX_BLEND_BITS
// must be clear. GfxDesc.blend contains two 16-bit halves: RGB in bits
// 0..15 and alpha in bits ALPHA_SHIFT..ALPHA_SHIFT+15. Each half packs the
// source factor in bits 0..4, the combine operation in bits
// COMBINE_SHIFT..COMBINE_SHIFT+2 and the destination factor in bits
// DEST_FACTOR_SHIFT..DEST_FACTOR_SHIFT+4 using FACTOR_* and COMBINE_*.
// GFX_FLAG_LOGIC reads GfxDesc.blend bits 0..3 as a truth nibble indexed by
// (source << 1) | destination. It applies to all color slots (RGBA8/BGRA8/R8)
// and excludes custom blend, equation and secondary preset flags.
// Check CAP_CUSTOM_BLEND / CAP_LOGIC before setting either flag; other
// drivers return ERR_UNSUPPORTED.
GFX_FLAG_CUSTOM_BLEND = 1 << 30
GFX_FLAG_LOGIC = 1 << 31

// GFX_FLAG_SLOT_BLEND switches from the shared custom blend to the extended
// GfxBlendDesc layout: GFX_FLAG_CUSTOM_BLEND plus every GFX_BLEND_BITS bit, which
// the shared custom blend rejects. GfxDesc sits at GfxBlendDesc offset 0 and
// GfxDesc.blend names the full descriptor size (GfxBlendDesc or GfxMrt8Desc).
// GFX_EQUATION_BITS selects which of MRT0..3 blend (at least one for GfxBlendDesc);
// the others stay opaque. Each selected attachment i
// reads GfxBlendDesc.blends[i] with the same two 16-bit halves, but each half may
// also name FACTOR_CONSTANT_COLOR, FACTOR_ONE_MINUS_CONSTANT_COLOR,
// FACTOR_CONSTANT_ALPHA or FACTOR_ONE_MINUS_CONSTANT_ALPHA against
// GfxBlendDesc.constants (r, g, b, a), shared by all selected attachments.
// Unselected blend words are ignored; all attachment formats must still match.
// GFX_FLAG_LOGIC stays excluded. Check CAP_SLOT_BLEND before setting the flag;
// drivers without it reject the request.
GFX_FLAG_SLOT_BLEND = GFX_FLAG_CUSTOM_BLEND | GFX_BLEND_BITS
FACTOR_ZERO = 0 // advise:ignore enum-opportunity
FACTOR_ONE = 1
FACTOR_SRC_COLOR = 2
FACTOR_ONE_MINUS_SRC_COLOR = 3
FACTOR_SRC_ALPHA = 4
FACTOR_ONE_MINUS_SRC_ALPHA = 5
FACTOR_DST_ALPHA = 6
FACTOR_ONE_MINUS_DST_ALPHA = 7
FACTOR_DST_COLOR = 8
FACTOR_ONE_MINUS_DST_COLOR = 9
FACTOR_SRC_ALPHA_SATURATE = 10
// Extended factors, valid only in a GfxBlendDesc.blends half (GFX_FLAG_SLOT_BLEND);
// the shared GfxDesc.blend half stops at FACTOR_SRC_ALPHA_SATURATE. Color factors
// read GfxBlendDesc.constants r/g/b, alpha factors read its a.
FACTOR_CONSTANT_COLOR = 13
FACTOR_ONE_MINUS_CONSTANT_COLOR = 14
// CAP_DUAL_SOURCE_BLEND: only MRT0 with color_count == 1 and two shader exports.
FACTOR_SRC1_COLOR = 15 // advise:ignore enum-opportunity
FACTOR_ONE_MINUS_SRC1_COLOR = 16
FACTOR_SRC1_ALPHA = 17
FACTOR_ONE_MINUS_SRC1_ALPHA = 18
FACTOR_CONSTANT_ALPHA = 19
FACTOR_ONE_MINUS_CONSTANT_ALPHA = 20
COMBINE_ADD = 0 // advise:ignore enum-opportunity
COMBINE_SUBTRACT = 1
COMBINE_MIN = 2
COMBINE_MAX = 3
COMBINE_REVERSE_SUBTRACT = 4
COMBINE_SHIFT = 5
DEST_FACTOR_SHIFT = 8
ALPHA_SHIFT = 16
LOGIC_CLEAR = 0 // advise:ignore enum-opportunity
LOGIC_NOR = 1
LOGIC_AND_INVERTED = 2
LOGIC_COPY_INVERTED = 3
LOGIC_AND_REVERSE = 4
LOGIC_INVERT = 5
LOGIC_XOR = 6
LOGIC_NAND = 7
LOGIC_AND = 8
LOGIC_EQUIVALENT = 9
LOGIC_NO_OP = 10
LOGIC_OR_INVERTED = 11
LOGIC_COPY = 12
LOGIC_OR_REVERSE = 13
LOGIC_OR = 14
LOGIC_SET = 15

enum Topology
	TRIANGLES = 0
	TRI_STRIP = 1
	LINES = 2
	POINTS = 3
	LINE_STRIP = 4
	TRI_FAN = 5
end

// GfxDesc.topology carries the primitive in the low bits and raster-mode flags
// above it. GFX_WIREFRAME draws triangle edges (triangle lists, strips and fans);
// GFX_DEPTH_CLAMP clamps depth to [0, 1] instead of clipping at the near and far
// planes. Both default off. OR these into GfxDesc.topology, never GfxDesc.flags,
// and check CAP_RASTER_MODES first; other drivers return ERR_UNSUPPORTED.
GFX_WIREFRAME = 256
GFX_DEPTH_CLAMP = 512
// Line lists, line strips and wireframes: unsigned width in eighths of a pixel.
// Zero selects one pixel. For example, 24 << GFX_LINE_WIDTH_SHIFT draws 3px lines.
GFX_LINE_WIDTH_SHIFT = 16

enum IndexType
	NONE = 0
	U16 = 1
	U32 = 2
	U8 = 3
end

IDX_NONE = 0 // advise:ignore enum-opportunity
IDX_U16  = 1
IDX_U32  = 2
IDX_U8   = 3

enum Filter
	NEAREST = 0
	LINEAR = 1
	// Extended sampler flags packed into upper bits of TexBinding.filter (100% backwards-compatible!)
	//   bit 0:    MIN filter (0=NEAREST, 1=LINEAR)
	//   bits 3:2: MIP filter (0=NONE, 1=NEAREST/POINT, 2=LINEAR)
	//   bits 6:4: MAX_ANISO  (0=1x, 1=2x, 2=4x, 3=8x, 4=16x)
	//   bit 7:    MAG_OVERRIDE (0=mag matches min, 1=mag uses bit 8)
	//   bit 8:    MAG filter (0=NEAREST, 1=LINEAR)
	MIP_NONE = 0
	MIP_NEAREST = 4
	MIP_LINEAR = 8
	ANISO_2X = 16
	ANISO_4X = 32
	ANISO_8X = 48
	ANISO_16X = 64
	MAG_NEAREST = 128
	MAG_LINEAR = 384
	// Three.js-compatible minFilter presets
	NEAREST_MIPMAP_NEAREST = 4
	LINEAR_MIPMAP_NEAREST = 5
	NEAREST_MIPMAP_LINEAR = 8
	LINEAR_MIPMAP_LINEAR = 9
end

FILTER_NEAREST                = 0
FILTER_LINEAR                 = 1
FILTER_MIP_NONE               = 0
FILTER_MIP_NEAREST            = 4
FILTER_MIP_LINEAR             = 8
FILTER_ANISO_2X               = 16
FILTER_ANISO_4X               = 32
FILTER_ANISO_8X               = 48
FILTER_ANISO_16X              = 64
FILTER_MAG_NEAREST            = 128
FILTER_MAG_LINEAR             = 384
FILTER_NEAREST_MIPMAP_NEAREST = 4
FILTER_LINEAR_MIPMAP_NEAREST  = 5
FILTER_NEAREST_MIPMAP_LINEAR  = 8
FILTER_LINEAR_MIPMAP_LINEAR   = 9

MIP_LEVELS_AUTO        = 0xffffffff
MIP_LAYOUT_LINEAR      = 0
MIP_LAYOUT_AMD_SW4KB_S = 1
MIP_LAYOUT_ADRENO_LIN  = 2

// CAP_SAMPLER_STATE extends TexBinding and TextureDesc. Bias is signed Q6.8 (mask to 14 bits
// before shifting). Compare is the raw GFX10 depth compare function 0..7 in filter bits [11:9];
// zero keeps the default descriptor. V inherits U unless set to (mode + 1) << WRAP_V_SHIFT.
// WRAP_LOD_RANGE enables both unsigned Q4.8 limits, clamped to the last mip.
FILTER_LOD_BIAS_SHIFT = 16
FILTER_COMPARE_SHIFT = 9
FILTER_COMPARE_NEVER = 0
FILTER_COMPARE_LESS = 1 << FILTER_COMPARE_SHIFT
FILTER_COMPARE_EQUAL = 2 << FILTER_COMPARE_SHIFT
FILTER_COMPARE_LEQUAL = 3 << FILTER_COMPARE_SHIFT
FILTER_COMPARE_GREATER = 4 << FILTER_COMPARE_SHIFT
FILTER_COMPARE_NOT_EQUAL = 5 << FILTER_COMPARE_SHIFT
FILTER_COMPARE_GEQUAL = 6 << FILTER_COMPARE_SHIFT
FILTER_COMPARE_ALWAYS = 7 << FILTER_COMPARE_SHIFT
WRAP_V_SHIFT = 2
WRAP_BORDER_SHIFT = 5
WRAP_LOD_RANGE = 128
WRAP_MIN_LOD_SHIFT = 8
WRAP_MAX_LOD_SHIFT = 20
BORDER_TRANSPARENT_BLACK = 0
BORDER_OPAQUE_BLACK = 1
BORDER_OPAQUE_WHITE = 2

// Texture addressing modes (TexBinding.wrap). BORDER defaults to transparent black.
enum Wrap
	REPEAT = 0
	CLAMP = 1
	MIRROR = 2
	BORDER = 3
end

WRAP_REPEAT = 0 // advise:ignore enum-opportunity
WRAP_CLAMP  = 1
WRAP_MIRROR = 2
WRAP_BORDER = 3

enum Load
	KEEP = 0
	CLEAR = 1
	DISCARD = 2
end

LOAD_KEEP    = 0
LOAD_CLEAR   = 1
LOAD_DISCARD = 2

enum Store
	KEEP = 0
	DISCARD = 1
end

STORE_KEEP    = 0
STORE_DISCARD = 1

// ============================================================================
// Hardware Queues, Shader Stages & Cache Barrier Scopes
// ============================================================================
enum Queue
	GFX = 0
	COMPUTE = 1
end

QUEUE_GFX     = 0
QUEUE_COMPUTE = 1

enum Stage
	VERTEX = 1
	FRAGMENT = 2
	COMPUTE = 4
	ALL_GFX = 3
	ALL = 7
	VS_BUF = 16
end

STAGE_VERTEX   = 1
STAGE_FRAGMENT = 2
STAGE_COMPUTE  = 4
STAGE_ALL_GFX  = 3
STAGE_ALL      = 7
STAGE_VS_BUF   = 16

enum Barrier
	COMPUTE = 1
	TO_GFX = 2
	TO_INDIRECT = 4
	TO_COMPUTE = 8
	GFX = 16
	TO_HOST = 32
	ALL = 63
end

BARRIER_COMPUTE     = 1
BARRIER_TO_GFX      = 2
BARRIER_TO_INDIRECT = 4
BARRIER_TO_COMPUTE  = 8
BARRIER_GFX         = 16
BARRIER_TO_HOST     = 32
BARRIER_ALL         = 63

enum Power
	HIGH = 0
	LOW = 1
	ANY = 2
end

POWER_HIGH = 0
POWER_LOW  = 1
POWER_ANY  = 2

enum PresentMode
	MAILBOX = 0
	FIFO = 1
	IMMEDIATE = 2
end

PRESENT_MAILBOX   = 0
PRESENT_FIFO      = 1
PRESENT_IMMEDIATE = 2

// ============================================================================
// Open-Ended Backend / Driver Identifiers & Program Kinds
// (Values >= BackendKind.CUSTOM are freely usable by pluggable user drivers.)
// ============================================================================
enum BackendKind
	AUTO = 0
	SIM = 1
	AMD = 2
	INTEL = 3
	NVIDIA = 4
	ADRENO = 5
	METAL = 6
	FALLBACK = 7
	CPU = 7
	CUSTOM = 8
end

BACKEND_AUTO     = 0 // advise:ignore enum-opportunity
BACKEND_SIM      = 1
BACKEND_AMD      = 2
BACKEND_INTEL    = 3
BACKEND_NVIDIA   = 4
BACKEND_ADRENO   = 5
BACKEND_METAL    = 6
BACKEND_FALLBACK = 7
BACKEND_CPU      = 7
BACKEND_CUSTOM   = 8

enum ProgramKind
	NATIVE = 0
	SHADER_IR = 1
	SHADER_IR2 = 2
	BUNDLE = 3
end

PROG_NATIVE     = 0 // advise:ignore enum-opportunity
PROG_SHADER_IR  = 1
PROG_SHADER_IR2 = 2
PROG_BUNDLE     = 3

enum CapFlags
	BDA = 1
	BINDLESS = 2
	DRAW_INDIRECT = 4
	ASYNC_COMPUTE = 8
	HDR16F = 16
	DMABUF = 32
	TIMESTAMPS = 64
	DISCRETE = 128
	SW_EXEC = 256
	GFX = 512
	BCN = 1024
	ASTC = 2048
	HOST_WC = 4096
	DISPATCH_INDIRECT = 8192
	DEVICE_DRAW_COUNT = 16384
	INDEXED = 32768
	INDEX_U8 = 65536
	VRS = 131072
	COLOR_MASK = 262144
	INDEPENDENT_BLEND = 524288
	BLEND_EQUATIONS = 1048576
	CUSTOM_BLEND = 2097152
	LOGIC = 4194304
	SLOT_BLEND = 8388608
	RASTER_MODES = 16777216
	SAMPLER_STATE = 33554432
	DUAL_SOURCE_BLEND = 67108864
	MRT8 = 134217728
	WAVE64 = 268435456
	STORAGE_IMAGE = 536870912
	STENCIL = 1073741824
end

// DRAW_INDIRECT alone can require host-visible arguments at recording time.
// DEVICE_DRAW_COUNT allows a preceding GPU pass to generate both count and draws.
CAP_DRAW_INDIRECT = 4
CAP_DISPATCH_INDIRECT = 8192
CAP_DEVICE_DRAW_COUNT = 16384
CAP_INDEXED = 32768
CAP_INDEX_U8 = 65536
CAP_SW_EXEC = 256
CAP_GFX     = 512
CAP_BCN     = 1024
CAP_ASTC    = 2048
CAP_HOST_WC = 4096
CAP_VRS     = 131072
CAP_COLOR_MASK = 262144
CAP_INDEPENDENT_BLEND = 524288
CAP_BLEND_EQUATIONS = 1048576
CAP_CUSTOM_BLEND = 2097152
CAP_LOGIC = 4194304
CAP_SLOT_BLEND = 8388608
CAP_RASTER_MODES = 16777216
CAP_SAMPLER_STATE = 33554432
CAP_DUAL_SOURCE_BLEND = 67108864
CAP_MRT8 = 134217728
CAP_WAVE64 = 268435456
CAP_STORAGE_IMAGE = 536870912
CAP_STENCIL = 1073741824

enum DeviceFlags
	VALIDATE_PM4 = 1
	REQUIRE_GFX = 2
	REQUIRE_MRT = 4
	DETERMINISTIC = 8
end

DEV_FLAG_VALIDATE_PM4 = 1
DEV_FLAG_REQUIRE_GFX  = 2
DEV_FLAG_REQUIRE_MRT  = 4
DEV_FLAG_DETERMINISTIC = 8

enum IsaId
	NONE = 0
	CPU_SSE2 = 1
	CPU_AVX2 = 2
	CPU_NEON = 3
	SHADER_IR = 4
	AMD_RDNA2 = 10
	AMD_RDNA3 = 11
	ADRENO_A7XX = 12
	APPLE_MSL = 13
	INTEL_GEN9 = 14 // advise:ignore enum-opportunity
	INTEL_GEN12 = 15
	INTEL_XE = 16
	INTEL_XE2 = 17
	NVIDIA_SM70 = 18
	NVIDIA_SM80 = 19
end

ISA_NONE        = 0 // advise:ignore enum-opportunity
ISA_CPU_SSE2    = 1
ISA_CPU_AVX2    = 2
ISA_CPU_NEON    = 3
ISA_SHADER_IR   = 4
ISA_AMD_RDNA2   = 10 // advise:ignore enum-opportunity
ISA_AMD_RDNA3   = 11
ISA_ADRENO_A7XX = 12
ISA_APPLE_MSL   = 13
ISA_INTEL_GEN9  = 14 // advise:ignore enum-opportunity
ISA_INTEL_GEN12 = 15
ISA_INTEL_XE    = 16
ISA_INTEL_XE2   = 17
ISA_NVIDIA_SM70 = 18
ISA_NVIDIA_SM80 = 19

enum SwapchainFlags
	DMABUF = 1
end

SWAPCHAIN_DMABUF = 1

enum ResKind
	NONE = 0
	BUFFER = 1
	TEXTURE = 2
	PIPELINE = 3
	SLAB = 4
end

enum CmdState
	IDLE = 0
	RECORDING = 1
	IN_PASS = 2
	FINISHED = 3
end

// Command buffer packet class bitmask (Cmd.flags) for ring-safety validation
CMD_FLAG_HAS_GFX         = 1
CMD_FLAG_HAS_COMPUTE     = 2
CMD_FLAG_HAS_CS_INDIRECT = 4

enum SwapSlotState
	FREE = 0
	ACQUIRED = 1
	IN_FLIGHT = 2
	COMPOSITOR = 3
end

enum CopyKind
	BUF_TO_BUF = 0
	BUF_TO_TEX = 1
	TEX_TO_BUF = 2
	FILL_U32 = 3
end

COPY_BUF_TO_BUF = 0 // advise:ignore enum-opportunity
COPY_BUF_TO_TEX = 1
COPY_TEX_TO_BUF = 2
COPY_FILL_U32   = 3

// ============================================================================
// Core POD Structs (layout=c, explicitly padded, statically asserted)
// ============================================================================

// Generational bindless handle (8 bytes; gen == 0 is invalid sentinel)
struct Handle, layout=c
	id: u32
	gen: u32
end
assert Handle.SIZE == 8
assert Handle.id == 0
assert Handle.gen == 4

// Viewport region (16 bytes; w == 0 defaults to full render target)
struct Viewport, layout=c
	x: u32
	y: u32
	w: u32
	h: u32
end
assert Viewport.SIZE == 16

// Scissor rectangle (16 bytes; w == 0 defaults to viewport)
struct Rect, layout=c
	x: i32
	y: i32
	w: u32
	h: u32
end
assert Rect.SIZE == 16

// Enumerated hardware / virtual adapter descriptor (64 bytes)
struct Adapter, layout=c
	kind: u32
	vendor_id: u32
	device_id: u32
	flags: u32
	vram_bytes: u64
	score: u32
	node_index: u32
	name: u8[32]
end
assert Adapter.SIZE == 64
assert Adapter.vram_bytes == 16
assert Adapter.name == 32

// Active device capabilities & hardware alignments (64 bytes)
struct Caps, layout=c
	kind: u32
	vendor_id: u32
	device_id: u32
	flags: u32
	vram_bytes: u64
	clock_hz: u64
	wave_size: u32
	max_wg_size: u32
	max_mrts: u32
	max_push_bytes: u32
	min_buf_align: u32
	tex_pitch_align: u32
	shader_align: u32
	max_anisotropy: u32
end
assert Caps.SIZE == 64
assert Caps.vram_bytes == 16
assert Caps.clock_hz == 24
assert Caps.wave_size == 32
assert Caps.max_anisotropy == 60

// Contiguous OS/driver GPU memory slab (48 bytes)
struct Slab, layout=c
	gpu_va: u64
	cpu_va: u64
	size: u64
	handle: u32
	aux: u32
	mem: u32
	tag: u32
	owner: u64
end
assert Slab.SIZE == 48
assert Slab.handle == 24
assert Slab.owner == 40

// Lightweight GPU buffer slice with direct BDA + CPU mapping (48 bytes)
struct Buffer, layout=c
	gpu_va: u64
	cpu_va: u64
	size: u64
	offset: u64
	handle: Handle
	mem: u32
	_pad0: u32
end
assert Buffer.SIZE == 48
assert Buffer.offset == 24
assert Buffer.handle == 32

// Buffer creation descriptor (56 bytes; pass slab or arena for 0-syscall sub-alloc)
struct BufferDesc, layout=c
	size: u64
	mem: u32
	align: u32
	slab: u64
	arena: u64
	init_data: u64
	init_bytes: u64
	flags: u32
	_pad0: u32
end
assert BufferDesc.SIZE == 56
assert BufferDesc.slab == 16
assert BufferDesc.init_data == 32

// 2D Texture + bindless descriptor handle (48 bytes)
struct Texture, layout=c
	gpu_va: u64
	cpu_va: u64
	handle: Handle
	width: u32
	height: u32
	pitch: u32
	format: u32
	mem: u32
	mip_levels: u32
end
assert Texture.SIZE == 48
assert Texture.handle == 16
assert Texture.width == 24
assert Texture.format == 36

// 2D Texture creation descriptor (48 bytes)
struct TextureDesc, layout=c
	width: u32
	height: u32
	depth: u32
	mip_levels: u32
	format: u32
	mem: u32
	filter: u32
	wrap: u32
	slab: u64
	arena: u64
end
assert TextureDesc.SIZE == 48
assert TextureDesc.format == 16
assert TextureDesc.slab == 32

// Shader binary or portable IR reference (64 bytes)
// Populated directly from `emit sh as gpu.target` (<lbl>.* constants) or `shader_ir`.
struct Program, layout=c
	kind: u32
	isa_id: u32
	code_ptr: u64
	code_bytes: u64
	instr_units: u32
	full_regs: u32
	const_vec4s: u32
	buf_cbase: u32
	user_cbase: u32
	branchstack: u32
	local_x: u32
	local_y: u32
	local_z: u32
	num_bufs: u32
end
assert Program.SIZE == 64
assert Program.code_ptr == 8
assert Program.instr_units == 24
assert Program.local_x == 48

// Multi-ISA fat shader bundle entry (72 bytes)
struct ProgramEntry, layout=c
	isa_id: u32
	_pad0: u32
	prog: Program
end
assert ProgramEntry.SIZE == 72

// Compute pipeline descriptor (72 bytes). Zero selects the device default.
COMPUTE_FLAG_WAVE64 = 1 // Requires CAP_WAVE64 and matching wave mode for native code.
struct ComputeDesc, layout=c
	prog: Program
	flags: u32
	_pad0: u32
end
assert ComputeDesc.SIZE == 72

// Graphics pipeline descriptor (192 bytes; minimal valid literal needs only vs, fs, color_fmt[0])
struct GfxDesc, layout=c
	vs: Program
	fs: Program
	color_fmt: u32[4]
	color_count: u32
	depth_fmt: u32
	topology: u32
	cull: u32
	front: u32
	blend: u32
	depth_cmp: u32
	depth_write: u32
	vb_stride: u32
	flags: u32
	depth_bias_const: f32
	depth_bias_slope: f32
end
assert GfxDesc.SIZE == 192
assert GfxDesc.fs == 64
assert GfxDesc.color_fmt == 128
assert GfxDesc.color_count == 144
assert GfxDesc.depth_fmt == 148
assert GfxDesc.depth_bias_const == 184
assert GfxDesc.depth_bias_slope == 188

// Set GFX_FLAG_STENCIL in base.topology and pass &base to new_gfx.
// Mutually exclusive with the extended slot-blend descriptors.
GFX_FLAG_STENCIL = 1024
STENCIL_ENABLE = 1
STENCIL_TWO_SIDED = 2
// Stencil has no automatic comparison: Compare.AUTO's slot means not equal.
STENCIL_NOTEQUAL = 0
STENCIL_EQUAL = 5
STENCIL_ALWAYS = 6
assert STENCIL_EQUAL == Compare.EQUAL
assert STENCIL_ALWAYS == Compare.ALWAYS
STENCIL_KEEP = 0
STENCIL_ZERO = 1
STENCIL_REPLACE = 3
STENCIL_INCR_CLAMP = 5 // advise:ignore enum-opportunity
STENCIL_DECR_CLAMP = 6
STENCIL_INVERT = 7
STENCIL_INCR_WRAP = 8
STENCIL_DECR_WRAP = 9

struct StencilFace, layout=c
	cmp: u32 // Compare or STENCIL_NOTEQUAL
	fail_op: u8
	zpass_op: u8
	zfail_op: u8
	ref: u8
	read_mask: u8
	write_mask: u8
	_pad: u16
	op_val: u32 // Increment/decrement step, 0 selects 1; maximum 255.
end
assert StencilFace.SIZE == 16

struct GfxStencilDesc, layout=c
	base: GfxDesc
	front: StencilFace
	back: StencilFace
	stencil_flags: u32 // STENCIL_ENABLE | optional STENCIL_TWO_SIDED
	_pad: u32
end
assert GfxStencilDesc.SIZE == 232
assert GfxStencilDesc.base == 0

// Pass &base to new_gfx with GFX_FLAG_SLOT_BLEND and base.blend = GfxBlendDesc.SIZE.
struct GfxBlendDesc, layout=c
	base: GfxDesc
	blends: u32[4]
	constants: f32[4]
end
assert GfxBlendDesc.SIZE == 224
assert GfxBlendDesc.base == 0
assert GfxBlendDesc.blends == 192
assert GfxBlendDesc.constants == 208

// CAP_MRT8: pass &base to new_gfx with GFX_FLAG_SLOT_BLEND and the nested
// GfxDesc at base.base: set base.base.blend = GfxMrt8Desc.SIZE (264) and
// base.base.color_count = 1..8.
// MRT0..3 use GFX_EQUATION_BITS (may be empty). MRT4..7 use zero for opaque
// or a custom word per slot; extra_write_masks packs four write-disable nibbles.
struct GfxMrt8Desc, layout=c
	base: GfxBlendDesc
	extra_color_fmt: u32[4]
	extra_blends: u32[4]
	extra_write_masks: u32
	_pad0: u32
end
assert GfxMrt8Desc.SIZE == 264

// Render pass color attachment (32 bytes)
struct Attach, layout=c
	tex: Handle
	load: u32
	store: u32
	clear_r: f32
	clear_g: f32
	clear_b: f32
	clear_a: f32
end
assert Attach.SIZE == 32
assert Attach.load == 8
assert Attach.clear_r == 16
assert Attach.clear_g == Attach.clear_r + 4
assert Attach.clear_b == Attach.clear_g + 4
assert Attach.clear_a == Attach.clear_b + 4

// Dynamic render pass descriptor (176 bytes; 0..4 MRTs + optional depth)
struct Pass, layout=c
	color: Attach[4]
	depth_tex: Handle
	depth_load: u32
	depth_store: u32
	clear_depth: f32
	color_count: u32
	vp: Viewport
	flags: u32
	_pad0: u32
end
assert Pass.SIZE == 176
assert Pass.depth_tex == 128
assert Pass.clear_depth == 144
assert Pass.vp == 152

// CAP_MRT8: pass &base to begin_pass with PASS_FLAG_MRT8 in base.flags
// and base.color_count in 5..8. MRT4 starts after the entire legacy Pass.
PASS_FLAG_MRT8 = 1
// D32F_S8: clear independently of depth_load, value in Pass.flags bits 8..15.
PASS_FLAG_CLEAR_STENCIL = 2
PASS_CLEAR_STENCIL_SHIFT = 8
struct PassMrt8, layout=c
	base: Pass
	extra_color: Attach[4]
end
assert PassMrt8.SIZE == 304

// Graphics draw call descriptor (80 bytes; optional inline pipeline & push constants)
struct Draw, layout=c
	pipeline: Handle
	vb_va: u64
	ib_va: u64
	idx_type: u32
	count: u32
	instances: u32
	first_vertex: u32
	first_instance: u32
	vertex_offset: i32
	vb_stride: u32
	flags: u32
	push_ptr: u64
	push_bytes: u32
	first_index: u32
	tex_table_va: u64
end
assert Draw.SIZE == 80
assert Draw.vb_va == 8
assert Draw.count == 28
assert Draw.push_ptr == 56
assert Draw.first_index == 68
assert Draw.tex_table_va == 72

// Exact 20-byte hardware indirect indexed draw command (AMD/Intel/NVIDIA/Vulkan/D3D12 native)
struct IndirectDrawCmd, layout=c
	index_count: u32
	instance_count: u32
	first_index: u32
	vertex_offset: i32
	first_instance: u32
end
assert IndirectDrawCmd.SIZE == 20

// Indirect draw call descriptor (72 bytes; vb_va/tex_table_va/vb_stride appended at +48)
struct IndirectDraw, layout=c
	pipeline: Handle
	args_va: u64
	count_va: u64
	max_draws: u32
	stride: u32
	ib_va: u64
	idx_type: u32
	flags: u32
	vb_va: u64
	tex_table_va: u64
	vb_stride: u32
	_pad0: u32
end
assert IndirectDraw.SIZE == 72
assert IndirectDraw.args_va == 8
assert IndirectDraw.ib_va == 32
assert IndirectDraw.vb_va == 48
assert IndirectDraw.tex_table_va == 56
assert IndirectDraw.vb_stride == 64

// Compute dispatch descriptor (80 bytes; optional inline pipeline & push constants)
struct Dispatch, layout=c
	pipeline: Handle
	buf_va: u64[4]
	gx: u32
	gy: u32
	gz: u32
	flags: u32
	push_ptr: u64
	push_bytes: u32
	_pad0: u32
	unif_va: u64
end
assert Dispatch.SIZE == 80
assert Dispatch.buf_va == 8
assert Dispatch.gx == 40
assert Dispatch.push_ptr == 56
assert Dispatch.unif_va == 72

// DMA copy / fill descriptor (48 bytes)
struct Copy, layout=c
	src_va: u64
	dst_va: u64
	bytes: u64
	src_pitch: u32
	dst_pitch: u32
	width: u32
	height: u32
	kind: u32
	_pad0: u32
end
assert Copy.SIZE == 48
assert Copy.bytes == 16
assert Copy.kind == 40

// Monotonic timeline fence (32 bytes)
struct Fence, layout=c
	value: u64
	cpu_va: u64
	sync_obj: u32
	queue: u32
	tag: u32
	status: i32
end
assert Fence.SIZE == 32
assert Fence.sync_obj == 16
assert Fence.status == 28

// Batched multi-command & cross-queue wait submission descriptor (40 bytes)
struct Submit, layout=c
	cmds: u64
	cmd_count: u32
	queue: u32
	wait_fences: u64
	wait_count: u32
	shared_bo: u32
	flags: u32
	_pad0: u32
end
assert Submit.SIZE == 40
assert Submit.wait_fences == 16
assert Submit.shared_bo == 28

// Caller-owned lock-free command buffer (88 bytes; ops cached in first cache line)
struct Cmd, layout=c
	dev: u64
	ops: u64
	ib_gpu_va: u64
	ib_cpu_va: u64
	ib_cap: u64
	cursor: u64
	cur_pipe: Handle
	flags: u32
	state: u32
	err: i32
	_pad0: u32
	aux0: u64
	aux1: u64
end
assert Cmd.SIZE == 88
assert Cmd.ops == 8
assert Cmd.cursor == 40
assert Cmd.cur_pipe == 48
assert Cmd.state == 60
assert Cmd.err == 64

// Acquired swapchain backbuffer slice (48 bytes)
struct Backbuffer, layout=c
	gpu_va: u64
	cpu_va: u64
	tex: Handle
	slot: u32
	width: u32
	height: u32
	pitch: u32
	format: u32
	flags: u32
end
assert Backbuffer.SIZE == 48
assert Backbuffer.tex == 16
assert Backbuffer.slot == 24

// Caller-owned N-slot swapchain element (104 bytes; no artificial slot cap)
struct SwapSlot, layout=c
	slab: Slab
	fence: Fence
	dmabuf_fd: i32
	wl_buf_id: u32
	state: u32
	pitch: u32 // Row bytes of the actual texture view, not the slab allocation budget.
	tex: Handle
end
assert SwapSlot.SIZE == 104
assert SwapSlot.fence == 48
assert SwapSlot.dmabuf_fd == 80
assert SwapSlot.tex == 96

// Swapchain creation descriptor (56 bytes)
struct SwapchainDesc, layout=c
	win: u64
	slots_ptr: u64
	slot_count: u32
	width: u32
	height: u32
	format: u32
	present_mode: u32
	chrome_h: u32
	max_fb_bytes: u64
	flags: u32
	_pad0: u32
end
assert SwapchainDesc.SIZE == 56
assert SwapchainDesc.slots_ptr == 8
assert SwapchainDesc.max_fb_bytes == 40

// Caller-owned N-slot zero-copy Mailbox swapchain (88 bytes)
struct Swapchain, layout=c
	dev: u64
	ops: u64
	win: u64
	slots: u64
	slot_count: u32
	cur_slot: u32
	width: u32
	height: u32
	gpu_w: u32
	gpu_h: u32
	format: u32
	chrome_h: u32
	use_dmabuf: u32
	present_mode: u32
	max_fb_bytes: u64
	staging_ptr: u64
end
assert Swapchain.SIZE == 88
assert Swapchain.slots == 24
assert Swapchain.slot_count == 32
assert Swapchain.max_fb_bytes == 72

// Device creation descriptor (80 bytes; minimal literal needs only mem & mem_bytes)
// max_workers: 0 = default auto-detect, 1 = single-threaded inline execution (zero worker threads).
struct DeviceDesc, layout=c
	kind: u32
	power: u32
	adapter_index: u32
	flags: u32
	path_cstr: u64
	mem: u64
	mem_bytes: u64
	max_buffers: u32
	max_textures: u32
	max_pipelines: u32
	max_slabs: u32
	driver_ops: u64
	user_ctx: u64
	max_workers: u32
	_pad_w: u32
end
assert DeviceDesc.SIZE == 80
assert DeviceDesc.mem == 24
assert DeviceDesc.mem_bytes == 32
assert DeviceDesc.driver_ops == 56
assert DeviceDesc.max_workers == 72

// Open-ended pluggable GPU driver vtable (256 bytes, 32 slots, all <= 4 GP args)
struct DriverOps, layout=c
	open: u64
	close: u64
	caps: u64
	alloc_slab: u64
	free_slab: u64
	sync_host: u64
	new_buffer: u64
	free_buffer: u64
	new_texture: u64
	free_texture: u64
	new_compute: u64
	new_gfx: u64
	free_pipeline: u64
	begin: u64
	finish: u64
	bind: u64
	constants: u64
	begin_pass: u64
	viewport: u64
	scissor: u64
	draw: u64
	draw_indirect: u64
	end_pass: u64
	dispatch: u64
	dispatch_indirect: u64
	copy: u64
	barrier: u64
	timestamp: u64
	submit: u64
	submit_batch: u64
	wait: u64
	poll: u64
end
assert DriverOps.SIZE == 256
assert DriverOps.open == 0
assert DriverOps.begin == 104
assert DriverOps.draw == 160
assert DriverOps.submit == 224
assert DriverOps.poll == 248

// Caller-owned GPU device (96 bytes; zero hidden globals, zero hidden malloc)
struct Device, layout=c
	ops: u64
	state: u64
	mem: u64
	mem_bytes: u64
	mem_used: u64
	kind: u32
	flags: u32
	user_ctx: u64
	res_table: u64
	res_cap: u32
	res_alive: u32
	next_gen: u32
	lost: u32
	aux0: u64
	aux1: u64
end
assert Device.SIZE == 96
assert Device.ops == 0
assert Device.state == 8
assert Device.mem == 16
assert Device.res_table == 56
assert Device.lost == 76

// Internal generational resource slot (64 bytes; caller-sized via DeviceDesc.mem)
struct ResSlot, layout=c
	va: u64
	cpu_va: u64
	size: u64
	aux0: u64
	aux1: u64
	gen: u32
	kind: u32
	flags: u32
	next_free: u32
	w: u32
	h: u32
end
assert ResSlot.SIZE == 64
assert ResSlot.gen == 40
assert ResSlot.kind == 44
assert ResSlot.next_free == 52

// Generational O(1) free-list resource table header (32 bytes)
struct ResTable, layout=c
	slots: u64
	cap: u32
	alive: u32
	free_head: u32
	bump: u32
	next_gen: u32
	_pad0: u32
end
assert ResTable.SIZE == 32
assert ResTable.cap == 8
assert ResTable.free_head == 16
assert ResTable.bump == 20

// Caller-owned pluggable driver registry entry (16 bytes)
struct DriverEntry, layout=c
	kind: u32
	_pad0: u32
	ops: u64
end
assert DriverEntry.SIZE == 16

// Caller-owned pluggable driver registry (24 bytes; zero global mutable state)
struct DriverRegistry, layout=c
	entries: u64
	count: u32
	cap: u32
	_pad0: u64
end
assert DriverRegistry.SIZE == 24

// Allocation budget per binding, not the packed spacing. Query binding_stride(dev) for table offsets.
TEX_SLOT_STRIDE = 64

// Portable texture + sampler binding descriptor for bf.write_tex_table() (16 bytes)
struct TexBinding, layout=c
	tex: u64
	filter: u32
	wrap: u32
end
assert TexBinding.SIZE == 16
assert TexBinding.filter == 8
assert TexBinding.wrap == 12

// Zero-cap single-mip layout query result from bf.tex_mip_layout() (32 bytes)
struct MipLayout, layout=c
	byte_off: u64
	size_bytes: u64
	width: u32
	height: u32
	pitch: u32
	flags: u32
end
assert MipLayout.SIZE == 32
assert MipLayout.size_bytes == 8
assert MipLayout.width == 16
assert MipLayout.pitch == 24

// Portable multi-mip upload descriptor for bf.upload_tex_mip() (24 bytes, <= 4 GP args!)
struct TexMipUpload, layout=c
	src_ptr: u64
	src_pitch: u32
	mip_level: u32
	dst_override: u64
end
assert TexMipUpload.SIZE == 24
assert TexMipUpload.src_pitch == 8
assert TexMipUpload.mip_level == 12
assert TexMipUpload.dst_override == 16

// Optional Darwin platform context passed via DeviceDesc.user_ctx (32 bytes)
// Allows supplying MetalProcs + DarwinThreadProcs + DarwinProcs cleanly on macOS.
DARWIN_CTX_MAGIC = 0x4246444152574358

struct DarwinCtx, layout=c
	magic: u64
	metal_procs: u64
	thread_procs: u64
	cocoa_procs: u64
end
assert DarwinCtx.SIZE == 32
assert DarwinCtx.metal_procs == 8
assert DarwinCtx.thread_procs == 16
assert DarwinCtx.cocoa_procs == 24
