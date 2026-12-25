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
	STALE = -12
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
ERR_STALE       = -12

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
	D32F_S8 = 23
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
FMT_D32F_S8       = 23
FORMAT_COUNT = 24

// Independent texture uses. LINEAR means spatial filtering.
USAGE_SAMPLE = 1
USAGE_LINEAR = 2
USAGE_COLOR = 4
USAGE_DEPTH = 8
USAGE_STORAGE = 16 // Single-level, linear, word-addressed compute buffer view.
USAGE_MIP_WRITE = 32 // GPU buffer to native multi-level texture transfer.
USAGE_STENCIL = 64 // Independent stencil attachment usage.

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
	NOTEQUAL = 8
end

CMP_AUTO     = 0 // advise:ignore enum-opportunity
CMP_LESS     = 1
CMP_LEQUAL   = 2
CMP_GREATER  = 3
CMP_GEQUAL   = 4
CMP_EQUAL    = 5
CMP_ALWAYS   = 6
CMP_NEVER    = 7
CMP_NOTEQUAL = 8

enum DepthWrite
	AUTO = 0
	ON = 1
	OFF = 2
end

DEPTH_WRITE_AUTO = 0 // advise:ignore enum-opportunity
DEPTH_WRITE_ON   = 1
DEPTH_WRITE_OFF  = 2

enum GfxFlags
	DEPTH_NO_WRITE = 1
	ALPHA_KILL = 2
end

GFX_FLAG_DEPTH_NO_WRITE = 1
GFX_FLAG_ALPHA_KILL     = 2

enum Topology
	TRIANGLES = 0
	TRI_STRIP = 1
	LINES = 2
	POINTS = 3
end

enum IndexType
	NONE = 0
	U16 = 1
	U32 = 2
end

IDX_NONE = 0
IDX_U16  = 1
IDX_U32  = 2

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

enum Wrap
	REPEAT = 0
	CLAMP = 1
end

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
	MALI = 8
	VIDEOCORE = 9
	CUSTOM = 16
end

BACKEND_AUTO      = 0 // advise:ignore enum-opportunity
BACKEND_SIM       = 1
BACKEND_AMD       = 2
BACKEND_INTEL     = 3
BACKEND_NVIDIA    = 4
BACKEND_ADRENO    = 5
BACKEND_METAL     = 6
BACKEND_FALLBACK  = 7
BACKEND_CPU       = 7
BACKEND_MALI      = 8
BACKEND_VIDEOCORE = 9
BACKEND_CUSTOM    = 16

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
	MIP_VIEWS = 65536
	INLINE_COMPUTE = 131072
	WORKGROUP_SHARED = 262144
	DEVICE_GRID = 524288
end

// DRAW_INDIRECT alone can require host-visible arguments at recording time.
// DEVICE_DRAW_COUNT allows a preceding GPU pass to generate both count and draws.
CAP_DRAW_INDIRECT = 4
CAP_DISPATCH_INDIRECT = 8192
CAP_DEVICE_DRAW_COUNT = 16384
CAP_INDEXED = 32768
CAP_MIP_VIEWS = 65536
// Dispatch copies up to 32 bytes from push_ptr before returning.
CAP_INLINE_COMPUTE = 131072
// Compute workgroups can exchange shared words across uniform barriers.
CAP_WORKGROUP_SHARED = 262144
// Dispatch can stage bindings for an immediately following device-read grid.
CAP_DEVICE_GRID = 524288
DISPATCH_BIND_ONLY = 0x10000
CAP_SW_EXEC = 256
CAP_GFX     = 512
CAP_BCN     = 1024
CAP_ASTC    = 2048
CAP_HOST_WC = 4096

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

RES_BUFFER  = 1
RES_TEXTURE = 2
RES_SLAB    = 4
assert RES_BUFFER == ResKind.BUFFER
assert RES_TEXTURE == ResKind.TEXTURE
assert RES_SLAB == ResKind.SLAB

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

// Borrowed compute address and shader coordinates in texels, not bytes.
struct StorageImage, layout=c
	gpu_va: u64
	width: u32
	height: u32
	stride: u32
	format: u32
end
assert StorageImage.SIZE == 24

// 2D/3D/Array/MSAA Texture creation descriptor (56 bytes)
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
	samples: u32 // 0 or 1 = single-sample; 2, 4, 8 = native MSAA sample count
	layers: u32  // 0 or 1 = single layer; >1 = array layers
end
assert TextureDesc.SIZE == 56
assert TextureDesc.format == 16
assert TextureDesc.slab == 32
assert TextureDesc.samples == 48
assert TextureDesc.layers == 52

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

// Compute pipeline descriptor (72 bytes)
struct ComputeDesc, layout=c
	prog: Program
	flags: u32
	_pad0: u32
end
assert ComputeDesc.SIZE == 72

// Graphics pipeline descriptor (200 bytes; minimal valid literal needs only vs, fs, color_fmt[0])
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
	state_ex: u64 // optional *const GfxStateEx (0 = compact defaults)
end
assert GfxDesc.SIZE == 200
assert GfxDesc.fs == 64
assert GfxDesc.color_fmt == 128
assert GfxDesc.color_count == 144
assert GfxDesc.depth_fmt == 148
assert GfxDesc.depth_bias_const == 184
assert GfxDesc.depth_bias_slope == 188
assert GfxDesc.state_ex == 192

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

// Dynamic render pass descriptor (184 bytes; 0..4 MRTs + optional depth + optional PassEx)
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
	pass_ex: u64 // optional *const PassEx (0 = compact Pass)
end
assert Pass.SIZE == 184
assert Pass.depth_tex == 128
assert Pass.clear_depth == 144
assert Pass.vp == 152
assert Pass.pass_ex == 176

// Graphics draw call descriptor (104 bytes; optional inline pipeline, push constants, bindings & multi-stream)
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
	binding_count: u32 // zero uses the complete encoded run
	push_ptr: u64
	push_bytes: u32
	first_index: u32
	tex_table_va: u64
	bindings: u64 // *const BindingTable (0 = direct tex_table_va fast path)
	streams_ptr: u64 // optional *const VertexBinding (0 = single vb_va fast path)
	stream_count: u32 // counted vertex streams
	draw_flags: u32 // DrawFlags (e.g. DRAW_FLG_PRIM_RESTART)
end
assert Draw.SIZE == 104
assert Draw.vb_va == 8
assert Draw.count == 28
assert Draw.push_ptr == 56
assert Draw.first_index == 68
assert Draw.tex_table_va == 72
assert Draw.bindings == 80
assert Draw.streams_ptr == 88
assert Draw.stream_count == 96
assert Draw.draw_flags == 100

// Exact 20-byte hardware indirect indexed draw command (AMD/Intel/NVIDIA/Vulkan/D3D12 native)
struct IndirectDrawCmd, layout=c
	index_count: u32
	instance_count: u32
	first_index: u32
	vertex_offset: i32
	first_instance: u32
end
assert IndirectDrawCmd.SIZE == 20

// Indirect draw call descriptor (96 bytes; optional bindings & multi-stream)
struct IndirectDraw, layout=c
	pipeline: Handle
	args_va: u64
	count_va: u64
	max_draws: u32
	stride: u32
	ib_va: u64
	idx_type: u32
	binding_count: u32
	vb_va: u64
	tex_table_va: u64
	vb_stride: u32
	_pad0: u32
	bindings: u64 // *const BindingTable (0 = direct tex_table_va fast path)
	streams_ptr: u64 // optional *const VertexBinding (0 = single vb_va fast path)
	stream_count: u32 // counted vertex streams
	draw_flags: u32 // DrawFlags
end
assert IndirectDraw.SIZE == 96
assert IndirectDraw.args_va == 8
assert IndirectDraw.ib_va == 32
assert IndirectDraw.vb_va == 48
assert IndirectDraw.tex_table_va == 56
assert IndirectDraw.vb_stride == 64
assert IndirectDraw.bindings == 72
assert IndirectDraw.streams_ptr == 80
assert IndirectDraw.stream_count == 88
assert IndirectDraw.draw_flags == 92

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
	bindings: u64 // *const BindingTable (0 = direct buf_va[0..3] fast path)
end
assert Dispatch.SIZE == 88
assert Dispatch.buf_va == 8
assert Dispatch.gx == 40
assert Dispatch.push_ptr == 56
assert Dispatch.unif_va == 72
assert Dispatch.bindings == 80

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
	set_dynamic_state: u64
	resolve_msaa: u64
	silicon_profile: u64
	silicon_ops: u64
end
assert DriverOps.SIZE == 288
assert DriverOps.open == 0
assert DriverOps.begin == 104
assert DriverOps.draw == 160
assert DriverOps.submit == 224
assert DriverOps.poll == 248
assert DriverOps.set_dynamic_state == 256
assert DriverOps.resolve_msaa == 264
assert DriverOps.silicon_profile == 272
assert DriverOps.silicon_ops == 280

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
	isa_id: u32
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

// Sampled view. Zero mip_count selects every level from first_mip through the tail.
struct TexBinding, layout=c
	tex: u64
	filter: u32
	wrap: u32
	first_mip: u32
	mip_count: u32
end
assert TexBinding.SIZE == 24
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

// ============================================================================
// Milestone 1: Detailed Capability Queries, Limits & Pre-Allocation Validation
// ============================================================================

enum ExecMode
	UNKNOWN = 0
	NATIVE = 1
	HOST_EMULATION = 2
	MODEL = 3
end

EXEC_UNKNOWN        = 0 // advise:ignore enum-opportunity
EXEC_NATIVE         = 1
EXEC_HOST_EMULATION = 2
EXEC_MODEL          = 3

enum TexDim
	D1 = 1
	D2 = 2
	D3 = 3
	CUBE = 4
	D2_ARRAY = 5
	CUBE_ARRAY = 6
end

TEX_DIM_1D         = 1 // advise:ignore enum-opportunity
TEX_DIM_2D         = 2
TEX_DIM_3D         = 3
TEX_DIM_CUBE       = 4
TEX_DIM_2D_ARRAY   = 5
TEX_DIM_CUBE_ARRAY = 6

enum TexTiling
	AUTO = 0
	LINEAR = 1
	OPTIMAL = 2
end

TEX_TILING_AUTO    = 0 // advise:ignore enum-opportunity
TEX_TILING_LINEAR  = 1
TEX_TILING_OPTIMAL = 2

// Target-lowerable shader operation bitmask (driver + Hydro lowering must both agree)
SHADER_OP_WORKGROUP_SHARED = 1
SHADER_OP_IMAGE_STORE      = 2
SHADER_OP_IMAGE_STORE_VEC4 = 4
SHADER_OP_DERIVATIVES      = 8
SHADER_OP_ATOMICS          = 16
SHADER_OP_SUBGROUP         = 32
SHADER_OP_FP16             = 64
SHADER_OP_INT64            = 128

// Per-queue capability bitmask
QFLAG_GFX         = 1
QFLAG_COMPUTE     = 2
QFLAG_TRANSFER    = 4
QFLAG_PRESENT     = 8
QFLAG_TIMESTAMPS  = 16
QFLAG_INDIRECT    = 32
QFLAG_DEVICE_GRID = 64

// Validation diagnostic field identifier
enum DiagField
	NONE = 0
	CAPS = 1
	FORMAT = 2
	DIM = 3
	WIDTH = 4
	HEIGHT = 5
	DEPTH = 6
	LAYERS = 7
	MIP_LEVELS = 8
	SAMPLES = 9
	TILING = 10
	USAGE = 11
	MEM = 12
	VIEW_FORMAT = 13
	SIZE = 14
	ALIGN = 15
	QUEUE = 16
	SHADER_OP = 17
	HANDLE = 18
	CAPACITY = 19
	ASPECT = 20
	RANGE = 21
	SAMPLER = 22
	REGION = 23
	OVERLAP = 24
	PITCH = 25
	SIGNATURE = 26
	BINDING = 27
	STAGE = 28
	UNIFORM = 29
	VARYING = 30
	LAYOUT = 31
	GENERATION = 32
end

DIAG_NONE        = 0 // advise:ignore enum-opportunity
DIAG_CAPS        = 1
DIAG_FORMAT      = 2
DIAG_DIM         = 3
DIAG_WIDTH       = 4
DIAG_HEIGHT      = 5
DIAG_DEPTH       = 6
DIAG_LAYERS      = 7
DIAG_MIP_LEVELS  = 8
DIAG_SAMPLES     = 9
DIAG_TILING      = 10
DIAG_USAGE       = 11
DIAG_MEM         = 12
DIAG_VIEW_FORMAT = 13
DIAG_SIZE        = 14
DIAG_ALIGN       = 15
DIAG_QUEUE       = 16
DIAG_SHADER_OP   = 17
DIAG_HANDLE      = 18
DIAG_CAPACITY    = 19
DIAG_ASPECT      = 20
DIAG_RANGE       = 21
DIAG_SAMPLER     = 22
DIAG_REGION      = 23
DIAG_OVERLAP     = 24
DIAG_PITCH       = 25
DIAG_SIGNATURE   = 26
DIAG_BINDING     = 27
DIAG_STAGE       = 28
DIAG_UNIFORM     = 29
DIAG_VARYING     = 30
DIAG_LAYOUT      = 31
DIAG_GENERATION  = 32

// Queue family descriptor returned by query_queues (24 bytes)
struct QueueFamily, layout=c
	kind: u32
	count: u32
	flags: u32
	exec_mode: u32
	timestamp_bits: u32
	_pad0: u32
end
assert QueueFamily.SIZE == 24
assert QueueFamily.flags == 8
assert QueueFamily.exec_mode == 12
assert QueueFamily.timestamp_bits == 16

// Detailed device limits & execution properties returned by limits() (152 bytes)
struct Limits, layout=c
	exec_mode: u32
	queue_family_count: u32
	mem_classes: u32
	shader_stages: u32
	shader_ops: u32
	subgroup_min_width: u32
	subgroup_max_width: u32
	subgroup_ops: u32
	max_buffer_bytes: u64
	max_tex_1d: u32
	max_tex_2d: u32
	max_tex_3d: u32
	max_tex_layers: u32
	max_tex_mips: u32
	max_color_attachments: u32
	max_vertex_streams: u32
	max_vertex_stride: u32
	color_sample_counts: u32
	depth_sample_counts: u32
	storage_sample_counts: u32
	max_wg_x: u32
	max_wg_y: u32
	max_wg_z: u32
	max_wg_invocations: u32
	max_wg_shared_bytes: u32
	max_compute_bufs: u32
	max_sampled_textures: u32
	max_storage_images: u32
	max_push_bytes: u32
	tex_descriptor_bytes: u32
	min_buf_align: u32
	tex_pitch_align: u32
	shader_align: u32
	timestamp_bits: u32
	timestamp_period_ns: u32
	present_modes: u32
	surface_mode_count: u32
	binding_caps: u32
	max_bindings: u32
	max_samplers: u32
	gfx_caps: u32
	max_viewports: u32
	max_vertex_attribs: u32
end
assert Limits.SIZE == 176
assert Limits.max_buffer_bytes == 32
assert Limits.max_tex_1d == 40
assert Limits.max_wg_x == 84
assert Limits.max_compute_bufs == 104
assert Limits.surface_mode_count == 148
assert Limits.binding_caps == 152
assert Limits.max_bindings == 156
assert Limits.max_samplers == 160
assert Limits.gfx_caps == 164
assert Limits.max_viewports == 168
assert Limits.max_vertex_attribs == 172

// Complete texture validation request (48 bytes; zero defaults to 2D, 1 depth/layer/mip/sample, AUTO tiling, USAGE_SAMPLE, MEM_GPU)
struct TexReq, layout=c
	format: u32
	dim: u32
	width: u32
	height: u32
	depth: u32
	layers: u32
	mip_levels: u32
	samples: u32
	tiling: u32
	usage: u32
	mem: u32
	view_format: u32
end
assert TexReq.SIZE == 48
assert TexReq.width == 8
assert TexReq.mip_levels == 24
assert TexReq.usage == 36
assert TexReq.view_format == 44

// Pre-allocation memory & layout requirements returned by validate_texture / validate_buffer (48 bytes)
struct MemReq, layout=c
	size_bytes: u64
	align_bytes: u64
	scratch_bytes: u64
	row_pitch: u32
	slice_pitch: u32
	mip_levels: u32
	mem_mask: u32
	descriptor_bytes: u32
	tiling: u32
end
assert MemReq.SIZE == 48
assert MemReq.align_bytes == 8
assert MemReq.scratch_bytes == 16
assert MemReq.row_pitch == 24
assert MemReq.tiling == 44

// Optional validation failure diagnostics (24 bytes; untouched or status=OK on success)
struct ValidationDiag, layout=c
	status: i32
	field: u32
	requested: u64
	limit: u64
end
assert ValidationDiag.SIZE == 24
assert ValidationDiag.field == 4
assert ValidationDiag.requested == 8
assert ValidationDiag.limit == 16

// ── Milestone 2: Views, Footprints, Samplers & Checked Transfers ─────────────

// Buffer usage bitmask (for BufferView and pre-allocation validation)
enum BufUsage
	VERTEX = 1
	INDEX = 2
	UNIFORM = 4
	STORAGE = 8
	INDIRECT = 16
	TRANSFER_SRC = 32
	TRANSFER_DST = 64
	DEVICE_ADDR = 128
end

BUF_USAGE_VERTEX       = 1 // advise:ignore enum-opportunity
BUF_USAGE_INDEX        = 2
BUF_USAGE_UNIFORM      = 4
BUF_USAGE_STORAGE      = 8
BUF_USAGE_INDIRECT     = 16
BUF_USAGE_TRANSFER_SRC = 32
BUF_USAGE_TRANSFER_DST = 64
BUF_USAGE_DEVICE_ADDR  = 128

// Texture aspect / plane selection bitmask
enum TexAspect
	COLOR = 1
	DEPTH = 2
	STENCIL = 4
	PLANE0 = 8
	PLANE1 = 16
	PLANE2 = 32
end

ASPECT_COLOR   = 1 // advise:ignore enum-opportunity
ASPECT_DEPTH   = 2
ASPECT_STENCIL = 4
ASPECT_PLANE0  = 8
ASPECT_PLANE1  = 16
ASPECT_PLANE2  = 32

// Per-axis texture addressing mode (0/1 match Wrap.REPEAT/CLAMP)
enum AddressMode
	REPEAT = 0
	CLAMP_EDGE = 1
	MIRROR_REPEAT = 2
	CLAMP_BORDER = 3
	MIRROR_CLAMP_EDGE = 4
end

ADDR_REPEAT            = 0 // advise:ignore enum-opportunity
ADDR_CLAMP_EDGE        = 1
ADDR_MIRROR_REPEAT     = 2
ADDR_CLAMP_BORDER      = 3
ADDR_MIRROR_CLAMP_EDGE = 4

// Sampler border color
enum BorderColor
	TRANSPARENT_BLACK = 0
	OPAQUE_BLACK = 1
	OPAQUE_WHITE = 2
end

BORDER_TRANSPARENT_BLACK = 0 // advise:ignore enum-opportunity
BORDER_OPAQUE_BLACK      = 1
BORDER_OPAQUE_WHITE      = 2

// Sampler reduction mode
enum ReductionMode
	WEIGHTED = 0
	MIN = 1
	MAX = 2
end

REDUCE_WEIGHTED = 0 // advise:ignore enum-opportunity
REDUCE_MIN      = 1
REDUCE_MAX      = 2

// Planar chroma siting
enum ChromaSiting
	COSITED = 0
	MIDPOINT = 1
end

CHROMA_COSITED  = 0 // advise:ignore enum-opportunity
CHROMA_MIDPOINT = 1

// Explicit whole-range shorthand flags for TextureViewDesc (distinct from empty count=0)
enum ViewFlags
	NONE = 0
	WHOLE_MIPS = 1
	WHOLE_LAYERS = 2
end

VIEW_NONE         = 0 // advise:ignore enum-opportunity
VIEW_WHOLE_MIPS   = 1
VIEW_WHOLE_LAYERS = 2

// Transfer & blit mode flags (bit copy vs format conversion, filtering, mip generation)
enum TransferFlags
	BIT_COPY = 0
	CONVERT = 1
	FILTER_LINEAR = 2
	GEN_MIPS = 4
end

XFER_BIT_COPY      = 0 // advise:ignore enum-opportunity
XFER_CONVERT       = 1
XFER_FILTER_LINEAR = 2
XFER_GEN_MIPS      = 4

// Standard cubemap face indices (right-handed +X,-X,+Y,-Y,+Z,-Z)
enum CubeFace
	POS_X = 0
	NEG_X = 1
	POS_Y = 2
	NEG_Y = 3
	POS_Z = 4
	NEG_Z = 5
end

CUBE_POS_X = 0 // advise:ignore enum-opportunity
CUBE_NEG_X = 1
CUBE_POS_Y = 2
CUBE_NEG_Y = 3
CUBE_POS_Z = 4
CUBE_NEG_Z = 5

// SubresourceFootprint.flags bitmask (low bits carry MIP_LAYOUT_*)
FOOTPRINT_PACKED_TAIL = 256

// Immutable borrowed buffer view (56 bytes; typed/structured/raw byte range + owner generation)
struct BufferView, layout=c
	gpu_va: u64
	cpu_va: u64
	byte_offset: u64
	byte_size: u64
	owner: Handle
	format: u32
	stride: u32
	usage: u32
	align: u32
end
assert BufferView.SIZE == 56
assert BufferView.byte_offset == 16
assert BufferView.byte_size == 24
assert BufferView.owner == 32
assert BufferView.format == 40
assert BufferView.usage == 48

// Authoritative subresource layout footprint (56 bytes; single definition of block rounding, pitch & mip tails)
struct SubresourceFootprint, layout=c
	byte_offset: u64
	size_bytes: u64
	layer_stride: u64
	width: u32
	height: u32
	depth: u32
	blocks_x: u32
	blocks_y: u32
	row_pitch: u32
	plane: u32
	flags: u32
end
assert SubresourceFootprint.SIZE == 56
assert SubresourceFootprint.size_bytes == 8
assert SubresourceFootprint.layer_stride == 16
assert SubresourceFootprint.width == 24
assert SubresourceFootprint.blocks_x == 36
assert SubresourceFootprint.row_pitch == 44
assert SubresourceFootprint.flags == 52

// Request to construct an immutable TextureView (40 bytes; count=0 rejected unless VIEW_WHOLE_* is set)
struct TextureViewDesc, layout=c
	dim: u32
	format: u32
	aspect: u32
	base_mip: u32
	mip_count: u32
	base_layer: u32
	layer_count: u32
	flags: u32
	samples: u32
	total_layers: u32
end
assert TextureViewDesc.SIZE == 40
assert TextureViewDesc.aspect == 8
assert TextureViewDesc.base_mip == 12
assert TextureViewDesc.base_layer == 20
assert TextureViewDesc.flags == 28

// Immutable borrowed texture view (80 bytes; owner generation, subresource addresses, aspect & range)
struct TextureView, layout=c
	gpu_va: u64
	cpu_va: u64
	owner: Handle
	width: u32
	height: u32
	depth: u32
	pitch: u32
	format: u32
	dim: u32
	aspect: u32
	base_mip: u32
	mip_count: u32
	base_layer: u32
	layer_count: u32
	samples: u32
	mem: u32
	src_mip_levels: u32
end
assert TextureView.SIZE == 80
assert TextureView.owner == 16
assert TextureView.width == 24
assert TextureView.pitch == 36
assert TextureView.format == 40
assert TextureView.base_mip == 52
assert TextureView.base_layer == 60
assert TextureView.src_mip_levels == 76

// Separated orthogonal sampling state (56 bytes; zero-allocation combined encoding supported)
struct SamplerDesc, layout=c
	min_filter: u32
	mag_filter: u32
	mip_filter: u32
	addr_u: u32
	addr_v: u32
	addr_w: u32
	border_color: u32
	max_aniso: u32
	compare_op: u32
	reduction_mode: u32
	mip_lod_bias: f32
	min_lod: f32
	max_lod: f32
	chroma_siting: u32
end
assert SamplerDesc.SIZE == 56
assert SamplerDesc.addr_u == 12
assert SamplerDesc.border_color == 24
assert SamplerDesc.compare_op == 32
assert SamplerDesc.mip_lod_bias == 40
assert SamplerDesc.chroma_siting == 52

// Combined TextureView + optional SamplerDesc binding entry for write_view_table (24 bytes)
struct ViewBinding, layout=c
	view: u64
	sampler: u64
	flags: u32
	_pad0: u32
end
assert ViewBinding.SIZE == 24
assert ViewBinding.sampler == 8
assert ViewBinding.flags == 16

// Checked 3D subresource region (32 bytes)
struct TexRegion, layout=c
	x: u32
	y: u32
	z: u32
	width: u32
	height: u32
	depth: u32
	mip: u32
	layer: u32
end
assert TexRegion.SIZE == 32
assert TexRegion.width == 12
assert TexRegion.mip == 24
assert TexRegion.layer == 28

// Checked buffer <-> image subresource copy descriptor (56 bytes)
struct BufferImageCopy, layout=c
	buf_offset: u64
	buf_row_pitch: u32
	buf_slice_pitch: u32
	bounds: TexRegion
	aspect: u32
	flags: u32
end
assert BufferImageCopy.SIZE == 56
assert BufferImageCopy.buf_row_pitch == 8
assert BufferImageCopy.bounds == 16
assert BufferImageCopy.aspect == 48
assert BufferImageCopy.flags == 52

// Checked image-to-image blit descriptor (80 bytes)
struct ImageBlit, layout=c
	src_region: TexRegion
	dst_region: TexRegion
	src_aspect: u32
	dst_aspect: u32
	filter: u32
	flags: u32
end
assert ImageBlit.SIZE == 80
assert ImageBlit.dst_region == 32
assert ImageBlit.src_aspect == 64
assert ImageBlit.filter == 72

// ── Milestone 3: Program Signatures, Compiled Binding Layouts & Tables ───────

// Schema identity for program signatures, layouts, and binding tables
SIG_MAGIC   = 0x53474642 // "BFGS"
SIG_VERSION = 1

// Resource binding kind
enum BindKind
	UNIFORM_BUF = 1
	STORAGE_BUF = 2
	SAMPLED_TEX = 3
	STORAGE_IMG = 4
	SAMPLER = 5
	COMBINED_TEX = 6
end

BIND_UNIFORM_BUF  = 1 // advise:ignore enum-opportunity
BIND_STORAGE_BUF  = 2
BIND_SAMPLED_TEX  = 3
BIND_STORAGE_IMG  = 4
BIND_SAMPLER      = 5
BIND_COMBINED_TEX = 6

// Resource access mode
enum BindAccess
	READ = 1
	WRITE = 2
	READ_WRITE = 3
end

ACCESS_READ       = 1 // advise:ignore enum-opportunity
ACCESS_WRITE      = 2
ACCESS_READ_WRITE = 3

// Resource shape
enum BindShape
	RAW_BUF = 1
	STRUCT_BUF = 2
	TEX_1D = 3 // advise:ignore enum-opportunity
	TEX_2D = 4
	TEX_3D = 5
	TEX_CUBE = 6
	TEX_2D_ARRAY = 7
	TEX_CUBE_ARRAY = 8
	SAMPLER = 9
end

SHAPE_RAW_BUF        = 1 // advise:ignore enum-opportunity
SHAPE_STRUCT_BUF     = 2
SHAPE_TEX_1D         = 3 // advise:ignore enum-opportunity
SHAPE_TEX_2D         = 4
SHAPE_TEX_3D         = 5
SHAPE_TEX_CUBE       = 6
SHAPE_TEX_2D_ARRAY   = 7
SHAPE_TEX_CUBE_ARRAY = 8
SHAPE_SAMPLER        = 9

// Reflected scalar / vector element type
enum ScalarType
	ANY = 0
	U32 = 1
	I32 = 2
	F32 = 3
	F16 = 4
	VEC2_F32 = 5
	VEC4_F32 = 6
	VEC4_U32 = 7
	VEC4_I32 = 8
end

SCALAR_ANY      = 0 // advise:ignore enum-opportunity
SCALAR_U32      = 1
SCALAR_I32      = 2
SCALAR_F32      = 3
SCALAR_F16      = 4
SCALAR_VEC2_F32 = 5
SCALAR_VEC4_F32 = 6
SCALAR_VEC4_U32 = 7
SCALAR_VEC4_I32 = 8

// Per-binding declaration flags
BIND_FLG_RUNTIME_ARRAY   = 1
BIND_FLG_PARTIAL         = 2
BIND_FLG_DYNAMIC_OFFSET  = 4
BIND_FLG_NONUNIFORM      = 8
BIND_FLG_RESIDENT_HANDLE = 16
BIND_FLG_COMPARE_SAMPLER = 32

// Distinct device binding/indexing capabilities (Limits.binding_caps)
BCAP_FIXED_ARRAY     = 1
BCAP_RUNTIME_ARRAY   = 2
BCAP_DYN_UNIFORM_IDX = 4
BCAP_NONUNIFORM_IDX  = 8
BCAP_PARTIAL_BIND    = 16
BCAP_RESIDENT_HANDLE = 32
BCAP_COMPUTE_TABLE   = 64

// Compiled layout lowering mode
enum LayoutMode
	FAST_INLINE = 1
	TABLE = 2
end

LAYOUT_FAST_INLINE = 1 // advise:ignore enum-opportunity
LAYOUT_TABLE       = 2

// BindingTable.flags
BTABLE_FLG_IN_FLIGHT = 1
BTABLE_FLG_SUBVIEW   = 2
BTABLE_FLG_HAS_DYN   = 4

// Declared shader resource binding (40 bytes)
struct BindingDecl, layout=c
	slot: u32
	kind: u32
	access: u32
	shape: u32
	scalar_type: u32
	array_len: u32 // 1 = scalar resource; >1 = fixed array; 0 = runtime array (requires BIND_FLG_RUNTIME_ARRAY)
	stages: u32
	flags: u32
	min_bytes: u32
	min_align: u32
end
assert BindingDecl.SIZE == 40
assert BindingDecl.kind == 4
assert BindingDecl.array_len == 20
assert BindingDecl.stages == 24
assert BindingDecl.min_bytes == 32

// Declared shader uniform / push-constant range (24 bytes)
struct UniformDecl, layout=c
	base_word: u32
	word_count: u32
	scalar_type: u32
	stages: u32
	flags: u32
	_pad0: u32
end
assert UniformDecl.SIZE == 24
assert UniformDecl.word_count == 4
assert UniformDecl.stages == 12

// Declared stage interface item: vertex input, varying, or fragment output (16 bytes)
struct StageIO, layout=c
	location: u32
	format: u32
	components: u32
	flags: u32
end
assert StageIO.SIZE == 16
assert StageIO.format == 4
assert StageIO.components == 8

// Compact schema-versioned program signature (80 bytes; reflected by Hydro or hand-authored)
struct ProgramSignature, layout=c
	magic: u32
	version: u32
	stages: u32
	flags: u32
	bindings_ptr: u64
	uniforms_ptr: u64
	inputs_ptr: u64
	outputs_ptr: u64
	binding_count: u32
	uniform_count: u32
	input_count: u32
	output_count: u32
	push_bytes: u32
	required_ops: u32
	buf_slots: u32
	tex_slots: u32
end
assert ProgramSignature.SIZE == 80
assert ProgramSignature.bindings_ptr == 16
assert ProgramSignature.uniforms_ptr == 24
assert ProgramSignature.binding_count == 48
assert ProgramSignature.push_bytes == 64
assert ProgramSignature.required_ops == 68

// Compiled driver binding layout (104 bytes; native table stride remains private to Core/drivers)
struct BindingLayout, layout=c
	magic: u32
	version: u32
	dev_kind: u32
	mode: u32
	stages: u32
	binding_count: u32
	buf_count: u32
	tex_count: u32
	img_count: u32
	sampler_count: u32
	push_bytes: u32
	table_align: u32
	table_bytes: u64
	buf_region_off: u32
	tex_region_off: u32
	img_region_off: u32
	_priv_tex_stride: u32
	struct_hash_lo: u64
	struct_hash_hi: u64
	sig_ptr: u64
	max_buf_slot: u32
	max_tex_slot: u32
end
assert BindingLayout.SIZE == 104
assert BindingLayout.mode == 12
assert BindingLayout.table_bytes == 48
assert BindingLayout.buf_region_off == 56
assert BindingLayout.tex_region_off == 60
assert BindingLayout.struct_hash_lo == 72
assert BindingLayout.sig_ptr == 88
assert BindingLayout.max_buf_slot == 96

// Caller-supplied binding assignment entry for write_bindings (32 bytes)
struct BindingItem, layout=c
	slot: u32
	array_index: u32
	kind: u32
	flags: u32
	resource_ptr: u64 // *const BufferView or *const TextureView
	aux_ptr: u64      // optional *const SamplerDesc or dynamic byte offset
end
assert BindingItem.SIZE == 32
assert BindingItem.kind == 8
assert BindingItem.resource_ptr == 16
assert BindingItem.aux_ptr == 24

// Published caller-owned binding table (112 bytes; generational, reusable, bounded)
struct BindingTable, layout=c
	magic: u32
	version: u32
	dev_kind: u32
	gen: u32
	layout_ptr: u64
	gpu_va: u64
	cpu_va: u64
	byte_size: u64
	owner: Handle
	mode: u32
	flags: u32
	buf_count: u32
	tex_count: u32
	img_count: u32
	active_count: u32
	buf_region_off: u32
	tex_region_off: u32
	dynamic_offset: u64
	struct_hash_lo: u64
	struct_hash_hi: u64
end
assert BindingTable.SIZE == 112
assert BindingTable.layout_ptr == 16
assert BindingTable.gpu_va == 24
assert BindingTable.owner == 48
assert BindingTable.buf_count == 64
assert BindingTable.tex_region_off == 84
assert BindingTable.dynamic_offset == 88
assert BindingTable.struct_hash_lo == 96

// ============================================================================
// Milestone 4: Generalized Graphics State, Vertex Streams, Targets & MSAA
// ============================================================================
enum VertexFormat
	NONE = 0
	F32 = 1
	F32X2 = 2
	F32X3 = 3
	F32X4 = 4
	U32 = 5
	I32 = 6
	U8X4_NORM = 7
	F16X2 = 8
	F16X4 = 9
end

VFMT_NONE      = 0 // advise:ignore enum-opportunity
VFMT_F32       = 1
VFMT_F32X2     = 2
VFMT_F32X3     = 3
VFMT_F32X4     = 4
VFMT_U32       = 5
VFMT_I32       = 6
VFMT_U8X4_NORM = 7
VFMT_F16X2     = 8
VFMT_F16X4     = 9

enum StepRate
	VERTEX = 0
	INSTANCE = 1
end

STEP_VERTEX   = 0 // advise:ignore enum-opportunity
STEP_INSTANCE = 1

enum StencilOp
	KEEP = 0
	ZERO = 1
	REPLACE = 2
	INCR_CLAMP = 3
	DECR_CLAMP = 4
	INVERT = 5
	INCR_WRAP = 6
	DECR_WRAP = 7
end

STENCIL_KEEP       = 0 // advise:ignore enum-opportunity
STENCIL_ZERO       = 1
STENCIL_REPLACE    = 2
STENCIL_INCR_CLAMP = 3
STENCIL_DECR_CLAMP = 4
STENCIL_INVERT     = 5
STENCIL_INCR_WRAP  = 6
STENCIL_DECR_WRAP  = 7

enum BlendFactor
	ZERO = 0
	ONE = 1
	SRC_COLOR = 2
	INV_SRC_COLOR = 3
	DST_COLOR = 4
	INV_DST_COLOR = 5
	SRC_ALPHA = 6
	INV_SRC_ALPHA = 7
	DST_ALPHA = 8
	INV_DST_ALPHA = 9
	CONST_COLOR = 10
	INV_CONST_COLOR = 11
	CONST_ALPHA = 12
	INV_CONST_ALPHA = 13
end

BF_ZERO            = 0 // advise:ignore enum-opportunity
BF_ONE             = 1
BF_SRC_COLOR       = 2
BF_INV_SRC_COLOR   = 3
BF_DST_COLOR       = 4
BF_INV_DST_COLOR   = 5
BF_SRC_ALPHA       = 6
BF_INV_SRC_ALPHA   = 7
BF_DST_ALPHA       = 8
BF_INV_DST_ALPHA   = 9
BF_CONST_COLOR     = 10
BF_INV_CONST_COLOR = 11
BF_CONST_ALPHA     = 12
BF_INV_CONST_ALPHA = 13

enum BlendOp
	ADD = 0
	SUB = 1
	REV_SUB = 2
	MIN = 3
	MAX = 4
end

BOP_ADD     = 0 // advise:ignore enum-opportunity
BOP_SUB     = 1
BOP_REV_SUB = 2
BOP_MIN     = 3
BOP_MAX     = 4

// Per-target RGBA color write mask (0 defaults to COLOR_MASK_ALL; COLOR_MASK_NONE = 16 writes nothing)
COLOR_MASK_R    = 1
COLOR_MASK_G    = 2
COLOR_MASK_B    = 4
COLOR_MASK_A    = 8
COLOR_MASK_ALL  = 15
COLOR_MASK_NONE = 16

enum LogicOp
	CLEAR = 0
	AND = 1
	AND_REVERSE = 2
	COPY = 3
	AND_INVERTED = 4
	NO_OP = 5
	XOR = 6
	OR = 7
	NOR = 8
	EQUIVALENT = 9
	INVERT = 10
	OR_REVERSE = 11
	COPY_INVERTED = 12
	OR_INVERTED = 13
	NAND = 14
	SET = 15
end

enum PolygonMode
	FILL = 0
	LINE = 1
	POINT = 2
end

POLY_FILL  = 0 // advise:ignore enum-opportunity
POLY_LINE  = 1
POLY_POINT = 2

enum ResolveMode
	NONE = 0
	AVERAGE = 1
	MIN = 2
	MAX = 3
	SAMPLE0 = 4
end

RESOLVE_NONE    = 0 // advise:ignore enum-opportunity
RESOLVE_AVERAGE = 1
RESOLVE_MIN     = 2
RESOLVE_MAX     = 3
RESOLVE_SAMPLE0 = 4

// Graphics capability bits in Limits.gfx_caps
GCAP_MULTI_STREAM        = 1
GCAP_INST_DIVISOR        = 2
GCAP_PRIM_RESTART        = 4
GCAP_STENCIL             = 8
GCAP_INDEP_BLEND         = 16
GCAP_DEPTH_BOUNDS        = 32
GCAP_DEPTH_CLAMP         = 64
GCAP_MSAA_2X             = 128
GCAP_MSAA_4X             = 256
GCAP_MSAA_RESOLVE        = 512
GCAP_LOGIC_OP            = 1024
GCAP_ALPHA_TO_COV        = 2048
GCAP_SAMPLE_SHADING      = 4096
GCAP_CONSERVATIVE_RASTER = 8192
GCAP_MULTIVIEW           = 16384
GCAP_LOCAL_ATTACH_READ   = 32768

// PassEx.flags / ColorAttachEx.flags / DepthStencilAttachEx.flags
PASS_FLG_DEPTH_READ_ONLY   = 1
PASS_FLG_STENCIL_READ_ONLY = 2
PASS_FLG_TRANSIENT         = 4
PASS_FLG_LOCAL_READ        = 8
PASS_FLG_RENDER_AREA       = 16

// Draw.draw_flags / IndirectDraw.draw_flags
DRAW_FLG_PRIM_RESTART = 1
DRAW_FLG_VERTEX_PULL  = 2

// GfxStateEx.dynamic_mask
DYN_VIEWPORT     = 1
DYN_SCISSOR      = 2
DYN_STENCIL_REF  = 4
DYN_BLEND_CONST  = 8
DYN_DEPTH_BOUNDS = 16
DYN_DEPTH_BIAS   = 32
DYN_LINE_WIDTH   = 64

// Counted vertex stream descriptor (16 bytes)
struct VertexStream, layout=c
	binding: u32
	stride: u32
	step_rate: u32 // StepRate.VERTEX or StepRate.INSTANCE
	divisor: u32   // 0 or 1 = every instance; >1 = advance once per N instances (when step_rate == INSTANCE)
end
assert VertexStream.SIZE == 16
assert VertexStream.stride == 4
assert VertexStream.step_rate == 8
assert VertexStream.divisor == 12

// Vertex attribute descriptor (16 bytes)
struct VertexAttrib, layout=c
	location: u32
	binding: u32
	format: u32 // VertexFormat
	offset: u32
end
assert VertexAttrib.SIZE == 16
assert VertexAttrib.binding == 4
assert VertexAttrib.format == 8
assert VertexAttrib.offset == 12

// Complete vertex input layout (32 bytes; stream_count == 0 => vertex pulling)
struct VertexLayout, layout=c
	streams_ptr: u64
	attribs_ptr: u64
	stream_count: u32
	attrib_count: u32
	flags: u32 // DRAW_FLG_PRIM_RESTART, DRAW_FLG_VERTEX_PULL
	restart_index: u32 // 0 = default (0xFFFF for U16, 0xFFFFFFFF for U32)
end
assert VertexLayout.SIZE == 32
assert VertexLayout.attribs_ptr == 8
assert VertexLayout.stream_count == 16
assert VertexLayout.attrib_count == 20

// Runtime per-stream vertex buffer binding for Draw / IndirectDraw (24 bytes)
struct VertexBinding, layout=c
	va: u64
	size_bytes: u64
	stride: u32 // 0 = inherit from pipeline VertexStream.stride
	binding: u32
end
assert VertexBinding.SIZE == 24
assert VertexBinding.size_bytes == 8
assert VertexBinding.stride == 16
assert VertexBinding.binding == 20

// Single-face stencil state (24 bytes)
struct StencilFace, layout=c
	fail_op: u32
	depth_fail_op: u32
	pass_op: u32
	compare_op: u32 // Compare (0 = ALWAYS)
	compare_mask: u32 // 0 = 0xFF when explicit_masks == 0
	write_mask: u32
end
assert StencilFace.SIZE == 24
assert StencilFace.compare_op == 12
assert StencilFace.compare_mask == 16
assert StencilFace.write_mask == 20

// Front & back stencil state (64 bytes)
struct StencilState, layout=c
	front: StencilFace
	back: StencilFace
	enable: u32
	ref_front: u32
	ref_back: u32
	flags: u32
end
assert StencilState.SIZE == 64
assert StencilState.back == 24
assert StencilState.enable == 48
assert StencilState.ref_front == 52
assert StencilState.ref_back == 56

// Per-target blend equation & write mask (32 bytes)
struct BlendTarget, layout=c
	enable: u32
	src_color: u32 // BlendFactor
	dst_color: u32 // BlendFactor
	color_op: u32  // BlendOp
	src_alpha: u32 // BlendFactor
	dst_alpha: u32 // BlendFactor
	alpha_op: u32  // BlendOp
	write_mask: u32 // 0 = COLOR_MASK_ALL; COLOR_MASK_NONE (16) = write nothing
end
assert BlendTarget.SIZE == 32
assert BlendTarget.color_op == 12
assert BlendTarget.write_mask == 28

// Multi-target blend & logic-op state (40 bytes)
struct BlendState, layout=c
	targets_ptr: u64 // *const BlendTarget
	target_count: u32
	logic_op_enable: u32
	logic_op: u32
	flags: u32
	const_r: f32
	const_g: f32
	const_b: f32
	const_a: f32
end
assert BlendState.SIZE == 40
assert BlendState.target_count == 8
assert BlendState.const_r == 24

// Extended rasterizer & depth state (40 bytes)
struct RasterState, layout=c
	polygon_mode: u32
	cull: u32
	front: u32
	depth_clamp: u32
	depth_bounds_enable: u32
	conservative: u32
	depth_bias_const: f32
	depth_bias_slope: f32
	depth_bias_clamp: f32
	line_width: f32
end
assert RasterState.SIZE == 40
assert RasterState.depth_clamp == 12
assert RasterState.depth_bias_const == 24
assert RasterState.line_width == 36

// Native MSAA & sample coverage state (24 bytes)
struct MultisampleState, layout=c
	samples: u32 // 0 or 1 = single-sample; 2, 4, 8 = MSAA
	sample_mask: u32 // 0 = all samples enabled; bit i enables sample i
	alpha_to_coverage: u32
	sample_shading: u32
	min_sample_shading: f32
	flags: u32
end
assert MultisampleState.SIZE == 24
assert MultisampleState.sample_mask == 4
assert MultisampleState.alpha_to_coverage == 8
assert MultisampleState.min_sample_shading == 16

// Pipeline-to-pass target compatibility signature (40 bytes; zero persistent VkRenderPass objects)
struct TargetSignature, layout=c
	color_fmts_ptr: u64 // *const u32 (Format[color_count])
	color_count: u32
	depth_fmt: u32
	stencil_fmt: u32
	samples: u32 // 0 or 1 = single-sample; 2, 4, 8 = MSAA
	view_mask: u32 // 0 = non-multiview; nonzero bitmask = multiview layers
	flags: u32
	_pad0: u32
end
assert TargetSignature.SIZE == 40
assert TargetSignature.color_count == 8
assert TargetSignature.depth_fmt == 12
assert TargetSignature.stencil_fmt == 16
assert TargetSignature.samples == 20
assert TargetSignature.view_mask == 24

// Optional extended graphics pipeline state referenced by GfxDesc.state_ex (64 bytes)
struct GfxStateEx, layout=c
	vertex_layout_ptr: u64 // *const VertexLayout
	target_sig_ptr: u64    // *const TargetSignature
	stencil_ptr: u64       // *const StencilState
	blend_ptr: u64         // *const BlendState
	raster_ptr: u64        // *const RasterState
	msaa_ptr: u64          // *const MultisampleState
	dynamic_mask: u32      // DynamicFlags
	shader_color_outputs: u32 // declared FS color outputs (checked vs Limits.max_color_attachments)
	flags: u32
	_pad0: u32
end
assert GfxStateEx.SIZE == 64
assert GfxStateEx.target_sig_ptr == 8
assert GfxStateEx.stencil_ptr == 16
assert GfxStateEx.blend_ptr == 24
assert GfxStateEx.raster_ptr == 32
assert GfxStateEx.msaa_ptr == 40
assert GfxStateEx.dynamic_mask == 48
assert GfxStateEx.shader_color_outputs == 52

// Extended dynamic pass color attachment with optional MSAA resolve destination (64 bytes)
struct ColorAttachEx, layout=c
	tex: Handle
	resolve_tex: Handle
	load: u32
	store: u32
	resolve_mode: u32 // ResolveMode (0 = NONE; requires resolve_tex != 0 when nonzero)
	mip_level: u32
	base_layer: u32
	layer_count: u32
	clear_r: f32
	clear_g: f32
	clear_b: f32
	clear_a: f32
	flags: u32 // PASS_FLG_TRANSIENT, PASS_FLG_LOCAL_READ
	_pad0: u32
end
assert ColorAttachEx.SIZE == 64
assert ColorAttachEx.resolve_tex == 8
assert ColorAttachEx.load == 16
assert ColorAttachEx.resolve_mode == 24
assert ColorAttachEx.clear_r == 40
assert ColorAttachEx.flags == 56

// Extended dynamic pass depth/stencil attachment with independent load/store/clear & resolve (64 bytes)
struct DepthStencilAttachEx, layout=c
	tex: Handle
	resolve_tex: Handle
	depth_load: u32
	depth_store: u32
	stencil_load: u32
	stencil_store: u32
	depth_resolve_mode: u32
	stencil_resolve_mode: u32
	mip_level: u32
	base_layer: u32
	layer_count: u32
	clear_depth: f32
	clear_stencil: u32
	flags: u32 // PASS_FLG_DEPTH_READ_ONLY, PASS_FLG_STENCIL_READ_ONLY, PASS_FLG_TRANSIENT
end
assert DepthStencilAttachEx.SIZE == 64
assert DepthStencilAttachEx.resolve_tex == 8
assert DepthStencilAttachEx.stencil_load == 24
assert DepthStencilAttachEx.clear_depth == 52
assert DepthStencilAttachEx.clear_stencil == 56
assert DepthStencilAttachEx.flags == 60

// Extended dynamic render pass descriptor referenced by Pass.pass_ex (72 bytes)
struct PassEx, layout=c
	colors_ptr: u64        // *const ColorAttachEx
	depth_stencil_ptr: u64 // *const DepthStencilAttachEx
	viewports_ptr: u64     // *const Viewport
	scissors_ptr: u64      // *const Rect
	color_count: u32
	viewport_count: u32
	scissor_count: u32
	layer_count: u32
	view_mask: u32
	flags: u32 // PASS_FLG_*
	render_area: Rect // x, y, w, h (active when PASS_FLG_RENDER_AREA or w/h > 0)
end
assert PassEx.SIZE == 72
assert PassEx.depth_stencil_ptr == 8
assert PassEx.color_count == 32
assert PassEx.view_mask == 48
assert PassEx.flags == 52
assert PassEx.render_area == 56

// Dynamic state snapshot reset at begin_pass (48 bytes)
struct DynamicState, layout=c
	stencil_ref_front: u32
	stencil_ref_back: u32
	blend_const: f32[4]
	depth_bounds_min: f32
	depth_bounds_max: f32
	depth_bias_const: f32
	depth_bias_slope: f32
	depth_bias_clamp: f32
	line_width: f32
end
assert DynamicState.SIZE == 48
assert DynamicState.blend_const == 8
assert DynamicState.depth_bounds_min == 24
assert DynamicState.line_width == 44

// Standalone MSAA resolve descriptor (48 bytes)
struct ResolveDesc, layout=c
	src_tex: Handle
	dst_tex: Handle
	src_mip: u32
	src_layer: u32
	dst_mip: u32
	dst_layer: u32
	width: u32
	height: u32
	mode: u32   // ResolveMode
	aspect: u32 // TexAspect (0 = default COLOR for color fmts, DEPTH for depth fmts)
end
assert ResolveDesc.SIZE == 48
assert ResolveDesc.dst_tex == 8
assert ResolveDesc.width == 32
assert ResolveDesc.mode == 40
assert ResolveDesc.aspect == 44
