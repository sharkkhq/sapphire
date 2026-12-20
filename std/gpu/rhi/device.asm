// std/gpu/rhi/device.asm — Layer 0: Unified Cross-API Bindless Graphics Device Types & ABI Layouts
// Emits 0 bytes on import. Zero dependencies. All structs use layout=c with static size assertions.

module_version 1, 0, 0

// ---- Status / Error Codes ----
GFX_OK                = 0
GFX_ERR_GENERIC       = -1
GFX_ERR_OOM           = -2
GFX_ERR_UNSUPPORTED   = -3
GFX_ERR_BAD_HANDLE    = -4
GFX_ERR_OUT_OF_RANGE  = -5
GFX_ERR_DEVICE_LOST   = -6
GFX_ERR_INVAL         = -22

// ---- Backend Kinds ----
enum GfxBackendKind
	AUTO = 0
	HEADLESS
	VK13
	METAL
	D3D12
	RUBY
end

GFX_BACKEND_AUTO      = GfxBackendKind.AUTO
GFX_BACKEND_HEADLESS  = GfxBackendKind.HEADLESS
GFX_BACKEND_VK13      = GfxBackendKind.VK13
GFX_BACKEND_METAL     = GfxBackendKind.METAL
GFX_BACKEND_D3D12     = GfxBackendKind.D3D12
GFX_BACKEND_RUBY      = GfxBackendKind.RUBY

// ---- Pixel Formats ----
enum GfxFormat
	UNDEFINED = 0
	RGBA8_UNORM
	BGRA8_UNORM
	RGBA32_FLOAT
	D32_FLOAT
	R32_UINT
	RGBA16_FLOAT
end

GFX_FMT_UNDEFINED     = GfxFormat.UNDEFINED
GFX_FMT_RGBA8_UNORM   = GfxFormat.RGBA8_UNORM
GFX_FMT_BGRA8_UNORM   = GfxFormat.BGRA8_UNORM
GFX_FMT_RGBA32_FLOAT  = GfxFormat.RGBA32_FLOAT
GFX_FMT_D32_FLOAT     = GfxFormat.D32_FLOAT
GFX_FMT_R32_UINT      = GfxFormat.R32_UINT
GFX_FMT_RGBA16_FLOAT  = GfxFormat.RGBA16_FLOAT

// ---- Buffer Usage Flags ----
GFX_BUF_STORAGE       = 1
GFX_BUF_UNIFORM       = 2
GFX_BUF_VERTEX        = 4
GFX_BUF_INDEX         = 8
GFX_BUF_TRANSFER_SRC  = 16
GFX_BUF_TRANSFER_DST  = 32
GFX_BUF_HOST_VISIBLE  = 64

// ---- Texture Usage Flags ----
GFX_TEX_SAMPLED          = 1
GFX_TEX_STORAGE          = 2
GFX_TEX_COLOR_ATTACHMENT = 4
GFX_TEX_DEPTH_ATTACHMENT = 8
GFX_TEX_TRANSFER_SRC     = 16
GFX_TEX_TRANSFER_DST     = 32

// ---- Pipeline Kinds ----
GFX_PIPE_COMPUTE      = 0
GFX_PIPE_GRAPHICS     = 1

// ---- Rasterizer Cull Mode & Front Face ----
GFX_CULL_NONE         = 0
GFX_CULL_FRONT        = 1
GFX_CULL_BACK         = 2

GFX_FRONT_CCW         = 0
GFX_FRONT_CW          = 1

// ---- Sampler Filter Modes ----
GFX_FILTER_NEAREST    = 0
GFX_FILTER_LINEAR     = 1

// ---- Render Pass Load / Store Ops ----
GFX_LOAD_LOAD         = 0
GFX_LOAD_CLEAR        = 1
GFX_LOAD_DONT_CARE    = 2

GFX_STORE_STORE       = 0
GFX_STORE_DONT_CARE   = 1

// ---- Depth Compare Ops ----
enum GfxCompareOp
	ALWAYS = 0
	LESS
	LEQUAL
	GREATER
	GEQUAL
	EQUAL
	NEVER
end

GFX_CMP_ALWAYS        = GfxCompareOp.ALWAYS
GFX_CMP_LESS          = GfxCompareOp.LESS
GFX_CMP_LEQUAL        = GfxCompareOp.LEQUAL
GFX_CMP_GREATER       = GfxCompareOp.GREATER
GFX_CMP_GEQUAL        = GfxCompareOp.GEQUAL
GFX_CMP_EQUAL         = GfxCompareOp.EQUAL
GFX_CMP_NEVER         = GfxCompareOp.NEVER

// ---- Synchronization Barrier Flags ----
GFX_BARRIER_COMPUTE_TO_COMPUTE   = 1
GFX_BARRIER_COMPUTE_TO_GRAPHICS  = 2
GFX_BARRIER_GRAPHICS_TO_COMPUTE  = 4
GFX_BARRIER_GRAPHICS_TO_READBACK = 8
GFX_BARRIER_ALL                  = 0xFFFFFFFF

// ---- Swapchain Present Modes ----
GFX_PRESENT_FIFO      = 0
GFX_PRESENT_MAILBOX   = 1
GFX_PRESENT_IMMEDIATE = 2

// ---- Limits & Sentinels ----
GFX_MAX_PUSH_BYTES    = 128
GFX_HANDLE_INVALID    = 0

// ---- Generational Bindless Resource Handle (8 bytes) ----
struct GfxHandle, layout=c
	id:  u32
	gen: u32
end
assert GfxHandle.SIZE == 8
assert GfxHandle.id == 0
assert GfxHandle.gen == 4

// ---- Device Initialization Descriptor (48 bytes) ----
struct GfxDeviceDesc, layout=c
	backend_kind: u32
	flags:        u32
	arena_ptr:    u64
	arena_cap:    u64
	native_ctx:   u64
	native_aux:   u64
	max_bindless: u32
	_pad0:        u32
end
assert GfxDeviceDesc.SIZE == 48
assert GfxDeviceDesc.arena_ptr == 8
assert GfxDeviceDesc.arena_cap == 16
assert GfxDeviceDesc.native_ctx == 24
assert GfxDeviceDesc.native_aux == 32

// ---- Buffer Creation Descriptor (24 bytes) ----
struct GfxBufferDesc, layout=c
	size:      u64
	usage:     u32
	stride:    u32
	init_data: u64
end
assert GfxBufferDesc.SIZE == 24
assert GfxBufferDesc.size == 0
assert GfxBufferDesc.usage == 8
assert GfxBufferDesc.init_data == 16

// ---- 2D Texture Creation Descriptor (32 bytes) ----
struct GfxTexDesc, layout=c
	width:      u32
	height:     u32
	depth:      u32
	mip_levels: u32
	format:     u32
	usage:      u32
	filter:     u32
	_pad0:      u32
end
assert GfxTexDesc.SIZE == 32
assert GfxTexDesc.format == 16
assert GfxTexDesc.usage == 20
assert GfxTexDesc.filter == 24

// ---- Compute / Graphics Pipeline Descriptor (64 bytes) ----
struct GfxPipelineDesc, layout=c
	kind:           u32
	color_format:   u32
	depth_format:   u32
	cull_mode:      u32
	front_face:     u32
	depth_cmp:      u32
	depth_write:    u32
	vb_stride:      u32
	cs_or_vs:       u64
	fs:             u64
	cs_or_vs_bytes: u64
	fs_bytes:       u64
end
assert GfxPipelineDesc.SIZE == 64
assert GfxPipelineDesc.cs_or_vs == 32
assert GfxPipelineDesc.fs == 40
assert GfxPipelineDesc.cs_or_vs_bytes == 48
assert GfxPipelineDesc.fs_bytes == 56

// ---- Dynamic Render Pass Descriptor (56 bytes) ----
struct GfxPassDesc, layout=c
	color_tex:   GfxHandle
	depth_tex:   GfxHandle
	color_load:  u32
	color_store: u32
	depth_load:  u32
	depth_store: u32
	clear_r:     f32
	clear_g:     f32
	clear_b:     f32
	clear_a:     f32
	clear_depth: f32
	_pad0:       u32
end
assert GfxPassDesc.SIZE == 56
assert GfxPassDesc.color_tex == 0
assert GfxPassDesc.depth_tex == 8
assert GfxPassDesc.clear_r == 32
assert GfxPassDesc.clear_depth == 48

// ---- Graphics Draw Call Descriptor (72 bytes) ----
struct GfxDrawDesc, layout=c
	pipeline:       GfxHandle
	vertex_buf:     GfxHandle
	index_buf:      GfxHandle
	uniform_buf:    GfxHandle
	tex0:           GfxHandle
	vertex_count:   u32
	instance_count: u32
	first_vertex:   u32
	first_instance: u32
	push_ptr:       u64
	push_bytes:     u32
	_pad0:          u32
end
assert GfxDrawDesc.SIZE == 72
assert GfxDrawDesc.pipeline == 0
assert GfxDrawDesc.vertex_buf == 8
assert GfxDrawDesc.vertex_count == 40
assert GfxDrawDesc.push_ptr == 56
assert GfxDrawDesc.push_bytes == 64

// ---- Compute Dispatch Descriptor (80 bytes) ----
struct GfxDispatchDesc, layout=c
	pipeline:    GfxHandle
	buf0:        GfxHandle
	buf1:        GfxHandle
	buf2:        GfxHandle
	buf3:        GfxHandle
	uniform_buf: GfxHandle
	grid_x:      u32
	grid_y:      u32
	grid_z:      u32
	push_bytes:  u32
	push_ptr:    u64
	_pad0:       u64
end
assert GfxDispatchDesc.SIZE == 80
assert GfxDispatchDesc.pipeline == 0
assert GfxDispatchDesc.buf0 == 8
assert GfxDispatchDesc.grid_x == 48
assert GfxDispatchDesc.push_ptr == 64

// ---- Swapchain Creation Descriptor (40 bytes) ----
struct GfxSwapchainDesc, layout=c
	win_handle:   u64
	dpy_handle:   u64
	width:        u32
	height:       u32
	format:       u32
	present_mode: u32
	image_count:  u32
	_pad0:        u32
end
assert GfxSwapchainDesc.SIZE == 40
assert GfxSwapchainDesc.width == 16
assert GfxSwapchainDesc.height == 20

// ---- Pluggable Backend Dispatch Table (200 bytes, 25 slots, all <= 4 GP args) ----
struct GfxBackendOps, layout=c
	dev_init:       u64
	dev_close:      u64
	buf_create:     u64
	buf_destroy:    u64
	buf_upload:     u64
	buf_readback:   u64
	tex_create:     u64
	tex_destroy:    u64
	tex_readback:   u64
	pipe_create:    u64
	pipe_destroy:   u64
	cmd_begin:      u64
	cmd_end:        u64
	cmd_submit:     u64
	cmd_wait:       u64
	cmd_dispatch:   u64
	cmd_begin_pass: u64
	cmd_draw:       u64
	cmd_end_pass:   u64
	cmd_barrier:    u64
	swap_init:      u64
	swap_acquire:   u64
	swap_present:   u64
	swap_resize:    u64
	swap_destroy:   u64
end
assert GfxBackendOps.SIZE == 200
assert GfxBackendOps.dev_init == 0
assert GfxBackendOps.cmd_begin == 88
assert GfxBackendOps.swap_init == 160
assert GfxBackendOps.swap_destroy == 192

// ---- Caller-Owned Graphics Device (64 bytes) ----
struct GfxDevice, layout=c
	ops:           u64
	backend_state: u64
	arena_ptr:     u64
	arena_cap:     u64
	arena_used:    u64
	backend_kind:  u32
	flags:         u32
	native_ctx:    u64
	native_aux:    u64
end
assert GfxDevice.SIZE == 64
assert GfxDevice.ops == 0
assert GfxDevice.backend_state == 8
assert GfxDevice.arena_ptr == 16
assert GfxDevice.arena_used == 32

// ---- Caller-Owned Command Buffer (96 bytes) ----
struct GfxCmdBuf, layout=c
	dev:             u64
	native_cmd:      u64
	native_aux:      u64
	in_recording:    u32
	in_pass:         u32
	cur_color:       GfxHandle
	cur_depth:       GfxHandle
	submitted_fence: u64
	pass_clear_r:    f32
	pass_clear_g:    f32
	pass_clear_b:    f32
	pass_clear_a:    f32
	pass_clear_d:    f32
	flags:           u32
	rec_ptr:         u64
	rec_len:         u64
end
assert GfxCmdBuf.SIZE == 96
assert GfxCmdBuf.dev == 0
assert GfxCmdBuf.in_recording == 24
assert GfxCmdBuf.cur_color == 32
assert GfxCmdBuf.cur_depth == 40

// ---- Caller-Owned Swapchain (64 bytes) ----
struct GfxSwapchain, layout=c
	dev:          u64
	native_sc:    u64
	win_handle:   u64
	dpy_handle:   u64
	width:        u32
	height:       u32
	format:       u32
	image_count:  u32
	cur_index:    u32
	present_mode: u32
	cur_tex:      GfxHandle
end
assert GfxSwapchain.SIZE == 64
assert GfxSwapchain.dev == 0
assert GfxSwapchain.width == 32
assert GfxSwapchain.cur_tex == 56
