// std/gpu/types.asm — Layer 0: Backend-Agnostic Zero-Cost GPU Types, Enums & Descriptors
// Dependencies: none (strictly freestanding, dual-arch aarch64/x86, 0 bytes emitted on import).
// All struct padding is explicit and statically asserted.

module_version 1, 0, 0

// ============================================================================
// Status / Error Codes (0 = success, negative = failure)
// ============================================================================
GPU_OK              = 0
GPU_ERR_INVALID     = -1        // null pointer, bad alignment, out-of-bounds, or double-free
GPU_ERR_OOM         = -2        // out of GPU slab/arena/pool space or pool block slots
GPU_ERR_NO_DEVICE   = -3        // no compatible render/compute GPU adapter found
GPU_ERR_IO          = -4        // OS/kernel driver ioctl or WDDM NTSTATUS failure
GPU_ERR_OVERFLOW    = -5        // command buffer capacity exceeded
GPU_ERR_TIMEOUT     = -6        // fence wait timed out
GPU_ERR_LOST        = -7        // GPU device execution state lost / reset
GPU_ERR_UNSUPPORTED = -8        // feature or target unsupported by backend

// ============================================================================
// Backend Identifiers
// ============================================================================
GPU_BACKEND_ADRENO_DXG   = 1    // Qualcomm Adreno A7xx over Linux WSL2 /dev/dxg
GPU_BACKEND_ADRENO_WIN32 = 2    // Qualcomm Adreno A7xx over Windows 11 gdi32.dll!D3DKMT*
GPU_BACKEND_ADRENO_MSM   = 3    // Qualcomm Adreno over native Linux DRM/MSM
GPU_BACKEND_AMD_DRM      = 4    // AMD RDNA over Linux DRM/AMDGPU
GPU_BACKEND_INTEL_DRM    = 5    // Intel Xe over Linux DRM/Xe
GPU_BACKEND_APPLE_METAL  = 6    // Apple Silicon (M1..M4 / AGX) over macOS Metal
GPU_BACKEND_NVIDIA_DRM   = 7    // NVIDIA Volta/Turing/Ampere/Ada over Linux Nouveau DRM (VM_BIND + EXEC)
GPU_BACKEND_NVIDIA_RM    = 8    // NVIDIA Volta/Turing/Ampere/Ada over Linux RM (/dev/nvidiactl / nvdriver)

// ============================================================================
// Memory / Buffer Usage Flags
// ============================================================================
GPU_MEM_DEVICE_LOCAL  = 1 << 0
GPU_MEM_HOST_VISIBLE  = 1 << 1
GPU_MEM_HOST_COHERENT = 1 << 2
GPU_MEM_SHADER_CODE   = 1 << 3
GPU_MEM_CMD_BUFFER    = 1 << 4
GPU_MEM_STORAGE_BUF   = 1 << 5
GPU_MEM_EXPORTABLE    = 1 << 6  // PRIME / DMA-BUF shareable (omits VM_ALWAYS_VALID on AMDGPU)
GPU_MEM_READBACK      = 1 << 7  // Prefer cached CPU reads; not a cacheability guarantee.

// ============================================================================
// Hardware Barrier Scopes & Queue Selectors
// ============================================================================
GPU_BARRIER_COMPUTE_TO_COMPUTE  = 1 << 0
GPU_BARRIER_COMPUTE_TO_HOST     = 1 << 1
GPU_BARRIER_TRANSFER_TO_COMPUTE = 1 << 2
GPU_BARRIER_ALL                 = 7
GPU_BARRIER_COMPUTE_TO_INDIRECT = 1 << 3  // CS flush + L1/L2 inv + PFP_SYNC_ME (AMD) / WFI (Adreno)
GPU_BARRIER_GFX_TO_HOST         = 1 << 4

GPU_QUEUE_GFX     = 0
GPU_QUEUE_COMPUTE = 1

// ============================================================================
// Portable 3D Render Pass, Rasterizer & Texture Constants
// (Bit values align natively with GFX10.3 / Adreno so 0 runtime translation is needed)
// ============================================================================
GPU_CULL_NONE          = 0
GPU_CULL_BACK          = 1
GPU_CULL_FRONT         = 2

GPU_IDX_NONE           = 0 // advise:ignore enum-opportunity
GPU_IDX_U16            = 1
GPU_IDX_U32            = 2
GPU_IDX_U8             = 3

GPU_COLOR_RGBA8        = 0
GPU_COLOR_BGRA8        = 1
GPU_COLOR_RGBA16F      = 2      // Linear 4x IEEE-754 binary16 HDR color target (8 bytes/pixel)
GPU_COLOR_R32_UINT     = 3      // Linear 32-bit unsigned integer ID/picking target (4 bytes/pixel)
GPU_COLOR_NONE         = 0xffffffff // Depth-only Z32_FLOAT pass (no color attachment)

GPU_TEX_FILTER_NEAREST = 0
GPU_TEX_FILTER_LINEAR  = 1
GPU_TEX_WRAP_REPEAT    = 0 // advise:ignore enum-opportunity
GPU_TEX_WRAP_CLAMP     = 1
GPU_TEX_WRAP_MIRROR    = 2   // Mirrored repeat
GPU_TEX_WRAP_BORDER    = 3   // Clamp to the border color (transparent black)

GPU_PASS_NO_CLEAR_STATE = 1 << 0
GPU_PASS_NO_FLUSH       = 1 << 1
GPU_PASS_CLEAR_COLOR    = 1 << 2
GPU_PASS_CLEAR_DEPTH    = 1 << 3
GPU_PASS_STATE_ONLY     = 1 << 4
GPU_PASS_BLEND_PREMUL   = 1 << 5   // Hardware ONE / ONE_MINUS_SRC_ALPHA (premultiplied alpha + additive!)
GPU_PASS_BLEND_ADDITIVE = 1 << 6   // Hardware ONE / ONE pure additive blending
GPU_PASS_DEPTH_NO_WRITE = 1 << 7   // Depth test enabled, depth write disabled (transparent VFX passes)
GPU_PASS_PS_MULTI_BUF   = 1 << 8   // Fragment shader uses >1 storage buffer (USER_SGPR=12 on AMD RDNA)
GPU_PASS_REVZ           = 1 << 9   // Reversed-Z depth test (FRAG_GREATER; near=1.0, far=0.0)
GPU_PASS_KILL_ENABLE    = 1 << 10  // Enable PS lane discard / alpha-test kill (DB_SHADER_CONTROL.KILL_ENABLE)

// ============================================================================
// Dispatch Flags & Limits
// ============================================================================
GPU_MAX_BUFFERS  = 4
GPU_MAX_UNIFORMS = 8

GPU_DISPATCH_NONE        = 0
GPU_DISPATCH_NO_FLUSH    = 1 << 0
GPU_DISPATCH_L1_ONLY     = 1 << 1   // GPU-to-GPU barrier: CS_PARTIAL_FLUSH + GLV/GL1 inv (keeps L2 hot!)

// ============================================================================
// Pool Block States
// ============================================================================
GPU_BLK_FREE = 0
GPU_BLK_USED = 1

// ============================================================================
// Core Portable Structs (Explicit Padding, Statically Asserted)
// ============================================================================

// Device capabilities & limits (48 bytes)
struct GpuDeviceInfo
	backend_id:    u32
	vendor_id:     u32
	device_id:     u32
	flags:         u32
	vram_bytes:    u64
	clock_freq_hz: u64
	max_wg_size:   u32
	min_buf_align: u32
	shader_align:  u32
	_pad0:         u32
end
assert GpuDeviceInfo.SIZE == 48
assert GpuDeviceInfo.vram_bytes == 16
assert GpuDeviceInfo.clock_freq_hz == 24

// OS/driver-backed contiguous GPU + CPU-mapped allocation slab (48 bytes)
struct GpuSlab
	gpu_va:      u64
	cpu_va:      u64
	size:        u64
	handle:      u32            // backend allocation handle (e.g. WDDM D3DKMT_HANDLE / GEM handle)
	resource:    u32            // optional backend resource handle
	flags:       u32
	backend_tag: u32
	_pad0:       u64
end
assert GpuSlab.SIZE == 48
assert GpuSlab.handle == 24
assert GpuSlab.flags == 32

// Lightweight value-type sub-allocated GPU buffer slice (40 bytes, full 64-bit offset)
struct GpuBuffer
	gpu_va: u64
	cpu_va: u64
	size:   u64
	offset: u64
	flags:  u32
	_pad0:  u32
end
assert GpuBuffer.SIZE == 40
assert GpuBuffer.offset == 24
assert GpuBuffer.flags == 32

// Linear resettable GPU bump sub-allocator over a GpuSlab (48 bytes)
struct GpuArena
	slab_gpu_va: u64
	slab_cpu_va: u64
	size:        u64
	cursor:      u64
	high_water:  u64
	flags:       u32
	_pad0:       u32
end
assert GpuArena.SIZE == 48
assert GpuArena.cursor == 24
assert GpuArena.high_water == 32

// Single interval block in a coalescing GpuPool (24 bytes)
struct GpuPoolBlock
	offset: u64
	size:   u64
	state:  u32                 // GPU_BLK_FREE (0) or GPU_BLK_USED (1)
	_pad0:  u32
end
assert GpuPoolBlock.SIZE == 24
assert GpuPoolBlock.state == 16

// Caller-owned coalescing free-list sub-allocator over a GpuSlab (48 bytes)
// Maintains a contiguous address-sorted partition of [0, slab_size) in blocks[0..count).
struct GpuPool
	slab_gpu_va: u64
	slab_cpu_va: u64
	slab_size:   u64
	blocks:      u64            // pointer to caller-owned GpuPoolBlock[cap]
	count:       u32            // active interval count (1..cap)
	cap:         u32            // max interval slots
	flags:       u32
	_pad0:       u32
end
assert GpuPool.SIZE == 48
assert GpuPool.blocks == 24
assert GpuPool.count == 32
assert GpuPool.cap == 36

// Compile-time shader binary + metadata descriptor (56 bytes)
// Populated directly from `emit <shader> as <target>` metadata constants.
struct GpuShaderDesc
	code_ptr:    u64            // CPU pointer to emitted GPU machine code
	code_bytes:  u64            // <lbl>.SIZE (must match target alignment, e.g. 128B on A7xx)
	instr_units: u32            // <lbl>.INSTRLEN
	full_regs:   u32            // <lbl>.FULLREGS
	const_vec4s: u32            // <lbl>.CONSTVEC4S
	buf_cbase:   u32            // <lbl>.BUF_CBASE
	user_cbase:  u32            // <lbl>.USER_CBASE
	branchstack: u32            // <lbl>.BRANCHSTACK
	local_x:     u32            // <lbl>.LOCAL_X
	local_y:     u32            // <lbl>.LOCAL_Y
	local_z:     u32            // <lbl>.LOCAL_Z
	num_bufs:    u32            // <lbl>.NUM_BUFS
end
assert GpuShaderDesc.SIZE == 56
assert GpuShaderDesc.instr_units == 16
assert GpuShaderDesc.branchstack == 36
assert GpuShaderDesc.local_x == 40
assert GpuShaderDesc.num_bufs == 52

// Resident GPU compute pipeline (88 bytes)
// Note: bytes [40..72) match std/gpu/shader_ir.asm:ShaderArtifact (32 bytes) identically!
struct GpuPipeline
	code_buf:    GpuBuffer      // +0..39  (40 B): uploaded shader machine code in GPU memory
	code_bytes:  u64            // +40..47 (ShaderArtifact.code_bytes)
	instr_units: u32            // +48..51 (ShaderArtifact.instr_units)
	full_regs:   u32            // +52..55 (ShaderArtifact.full_regs)
	const_vec4s: u32            // +56..59 (ShaderArtifact.const_vec4s)
	buf_cbase:   u32            // +60..63 (ShaderArtifact.buf_cbase)
	user_cbase:  u32            // +64..67 (ShaderArtifact.user_cbase)
	branchstack: u32            // +68..71 (ShaderArtifact.flags)
	local_x:     u32            // +72..75
	local_y:     u32            // +76..79
	local_z:     u32            // +80..83
	num_bufs:    u32            // +84..87
end
assert GpuPipeline.SIZE == 88
assert GpuPipeline.code_bytes == 40
assert GpuPipeline.branchstack == 68
assert GpuPipeline.local_x == 72
assert GpuPipeline.num_bufs == 84

// Backend-agnostic compute dispatch parameters (96 bytes)
struct GpuDispatch
	pipeline_ptr: u64           // pointer to GpuPipeline
	buf_va:       u64[4]        // GPU VAs for abstract buffers buf0..buf3
	uniforms:     u32[8]        // scalar u32/f32 uniforms u0..u7 (num_uniforms = max_slot + 1)
	grid_x:       u32
	grid_y:       u32
	grid_z:       u32
	num_uniforms: u32           // 0..GPU_MAX_UNIFORMS
	flags:        u32
	_pad0:        u32
end
assert GpuDispatch.SIZE == 96
assert GpuDispatch.buf_va == 8
assert GpuDispatch.uniforms == 40
assert GpuDispatch.grid_x == 72
assert GpuDispatch.num_uniforms == 84

// Backend-agnostic GPU command buffer recording state (48 bytes)
struct GpuCmdBuf
	ib_gpu_va:      u64
	ib_cpu_va:      u64
	ib_cap_bytes:   u64
	cursor_bytes:   u64
	dispatch_count: u32
	flags:          u32
	err:            i32         // sticky error code (0 = GPU_OK)
	_pad0:          u32
end
assert GpuCmdBuf.SIZE == 48
assert GpuCmdBuf.cursor_bytes == 24
assert GpuCmdBuf.err == 40

// Monitored timeline fence ticket (24 bytes)
struct GpuFence
	value:        u64
	fence_cpu_va: u64
	sync_obj:     u32
	backend_tag:  u32
end
assert GpuFence.SIZE == 24
assert GpuFence.fence_cpu_va == 8
assert GpuFence.sync_obj == 16

// Optional runtime multi-backend dispatch vtable (128 bytes, 16 function pointers)
// Zero cost if unused — static callers call backend symbols directly via `bl`.
struct GpuBackendOps
	fn_dev_open:        u64
	fn_dev_close:       u64
	fn_slab_alloc:      u64
	fn_slab_free:       u64
	fn_slab_sync_host:  u64
	fn_pipeline_create: u64
	fn_cmd_begin:       u64
	fn_cmd_dispatch:    u64
	fn_cmd_barrier:     u64
	fn_cmd_write32:     u64
	fn_cmd_write64:     u64
	fn_cmd_timestamp:   u64
	fn_cmd_end:         u64
	fn_submit:          u64
	fn_wait:            u64
	fn_poll:            u64
end
assert GpuBackendOps.SIZE == 128

// ============================================================================
// Unified 3D Graphics Descriptors (Zero-Translation Native Layouts)
// ============================================================================

// Hardware viewport / draw region rect (16 bytes)
struct GpuViewport
	x: u32
	y: u32
	w: u32
	h: u32
end
assert GpuViewport.SIZE == 16

// GPU-driven indirect indexed draw command (20 bytes; matches AMD/Vulkan/D3D12 natively)
struct GpuIndirectCmd
	index_count:    u32
	instance_count: u32
	first_index:    u32
	vertex_offset:  i32
	first_instance: u32
end
assert GpuIndirectCmd.SIZE == 20
assert GpuIndirectCmd.instance_count == 4

// Portable 2D linear RGBA8 texture descriptor (32 bytes; matches Adreno GfxTexDesc natively)
struct GpuTexDesc
	gpu_va: u64
	width:  u32
	height: u32
	pitch:  u32
	filter: u32
	wrap:   u32
	_pad0:  u32
end
assert GpuTexDesc.SIZE == 32

// Portable Hardware 3D Render Pass & Draw Descriptor (128 bytes)
// Exact offset parity with AMD GFX10.3 AmdGfxDrawDesc (zero runtime marshalling on AMD!).
struct GpuRenderPass
	color_gpu_va:        u64    // +0   aligned linear RGBA8/BGRA8 color target VA
	width:               u32    // +8   surface width in pixels
	height:              u32    // +12  surface height in pixels
	depth_gpu_va:        u64    // +16  0 = depth off, nonzero = Z32_FLOAT target VA
	vs_gpu_va:           u64    // +24  vertex shader machine code GPU VA
	vs_vgprs:            u32    // +32  <vs>.FULLREGS
	vs_num_params:       u32    // +36  <vs>.CONSTVEC4S (param export count)
	vs_unif_gpu_va:      u64    // +40  optional VS uniform/SSBO GPU VA
	fs_gpu_va:           u64    // +48  fragment shader machine code GPU VA
	fs_vgprs:            u32    // +56  <fs>.FULLREGS
	cull_mode:           u32    // +60  GPU_CULL_*
	fs_unif_gpu_va:      u64    // +64  optional FS uniform GPU VA
	vb_gpu_va:           u64    // +72  vertex buffer GPU VA
	vb_stride:           u32    // +80  bytes per vertex
	vertex_count:        u32    // +84  vertex/index count (when not STATE_ONLY)
	color_swap:          u32    // +88  GPU_COLOR_RGBA8 / BGRA8 / RGBA16F / R32_UINT / NONE
	color_pitch:         u32    // +92  optional explicit row stride in bytes (0 = width * 4)
	fs_tex_table_gpu_va: u64    // +96  optional bound FS texture/sampler table GPU VA
	idx_gpu_va:          u64    // +104 optional index buffer GPU VA
	idx_type:            u32    // +112 GPU_IDX_NONE / GPU_IDX_U16 / GPU_IDX_U32 / GPU_IDX_U8
	pass_flags:          u32    // +116 GPU_PASS_* bitmask
	clear_color:         u32    // +120 GPU clear color (used with GPU_PASS_CLEAR_COLOR)
	clear_depth:         u32    // +124 GPU clear depth bits (used with GPU_PASS_CLEAR_DEPTH)
end
assert GpuRenderPass.SIZE == 128
assert GpuRenderPass.vs_gpu_va == 24
assert GpuRenderPass.fs_gpu_va == 48
assert GpuRenderPass.vb_gpu_va == 72
assert GpuRenderPass.fs_tex_table_gpu_va == 96
assert GpuRenderPass.idx_gpu_va == 104
assert GpuRenderPass.clear_color == 120

// Compile-time static GpuShaderDesc emitter (0 bytes on import, 0 runtime setup code)
region shader_desc(code, size, instrlen=0, fullregs=0, constvec4s=0, buf_cbase=0, user_cbase=0, branchstack=0, lx=1, ly=1, lz=1, num_bufs=0)
	qword code, size
	dword instrlen, fullregs, constvec4s, buf_cbase, user_cbase, branchstack, lx, ly, lz, num_bufs
end
