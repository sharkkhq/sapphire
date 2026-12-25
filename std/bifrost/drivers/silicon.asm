// std/bifrost/drivers/silicon.asm — Layer 0: Portable Silicon-Level Capability & Contract ABI
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64) + EXE1.
// Dependencies: none (strictly freestanding, 0 bytes emitted on import, pin-safe).
//
// Design rule:
//   Drivers expose every silicon-level capability their architecture physically possesses
//   (`SIL_*` masks) alongside what the Bifrost driver has wired today (`WIRED_*` masks).
//   Core consumes these flat contracts directly — no extension chains, no hidden state.

module_version 1, 0, 0

// ============================================================================
// Silicon Families & Architecture Generations
// ============================================================================
enum SiliconFamily
	NONE = 0
	CPU = 1
	SIM = 2
	AMD = 3
	NVIDIA = 4
	INTEL = 5
	ADRENO = 6
	APPLE = 7
	MALI = 8
	VIDEOCORE = 9
end

enum SiliconGen
	NONE = 0
	CPU_X64 = 1
	CPU_A64 = 2
	SIM_MODEL = 3
	AMD_RDNA2 = 10
	AMD_RDNA3 = 11
	AMD_RDNA4 = 12
	NV_TURING = 20 // advise:ignore enum-opportunity
	NV_AMPERE = 21
	NV_ADA = 22
	NV_BLACKWELL = 23
	INTEL_GEN9 = 30 // advise:ignore enum-opportunity
	INTEL_GEN12 = 31
	INTEL_XE = 32
	INTEL_XE2 = 33
	ADRENO_A6XX = 40
	ADRENO_A7XX = 41
	ADRENO_A8XX = 42
	APPLE_AGX = 50
	MALI_VALHALL = 60
	MALI_GEN5 = 61
	VIDEOCORE_V3D = 70
end

// ============================================================================
// Kernel / OS Transport Kinds (bitmask — a family may support several)
// ============================================================================
XPORT_NONE = 0
XPORT_HOST = 1 << 0
XPORT_AMDGPU_DRM = 1 << 1
XPORT_NOUVEAU_DRM = 1 << 2
XPORT_NVIDIA_RM = 1 << 3
XPORT_INTEL_I915 = 1 << 4
XPORT_INTEL_XE_DRM = 1 << 5
XPORT_ADRENO_MSM = 1 << 6
XPORT_ADRENO_DXG = 1 << 7
XPORT_ADRENO_D3DKMT = 1 << 8
XPORT_APPLE_METAL = 1 << 9
XPORT_APPLE_AGX_DRM = 1 << 10
XPORT_MALI_PANTHOR = 1 << 11
XPORT_V3D_DRM = 1 << 12
XPORT_D3D12_WIN32 = 1 << 13

// ============================================================================
// Silicon Execution, Compute & Memory Capabilities (u64 bitmask)
// ============================================================================
SIL_EXEC_BDA = 1 << 0              // 64-bit GPU virtual addresses in shaders
SIL_EXEC_UNIFIED_MEM = 1 << 1      // Shared CPU/GPU physical memory (UMA)
SIL_EXEC_REBAR = 1 << 2            // Full host-visible VRAM aperture (ReBAR / SAM)
SIL_EXEC_ASYNC_COMPUTE = 1 << 3    // Dedicated hardware compute queue(s)
SIL_EXEC_ASYNC_COPY = 1 << 4       // Dedicated DMA / copy engine (SDMA / CE / BCS)
SIL_EXEC_TIMESTAMPS = 1 << 5       // Hardware GPU clock timestamp queries
SIL_EXEC_PREEMPTION = 1 << 6       // Mid-draw / mid-dispatch hardware preemption
SIL_EXEC_WORKGROUP_SHARED = 1 << 7 // On-chip workgroup shared memory (LDS / SLM / TGSM)
SIL_EXEC_INLINE_CONSTANTS = 1 << 8 // Fast command-inline push constants / user SGPRs
SIL_EXEC_SUBGROUP_BALLOT = 1 << 9  // Wave/warp ballot & vote intrinsics
SIL_EXEC_SUBGROUP_SHUFFLE = 1 << 10 // Wave/warp lane shuffle / swizzle / quad ops
SIL_EXEC_SUBGROUP_ARITH = 1 << 11  // Wave/warp prefix scan & reduction ops
SIL_EXEC_ATOMICS_I32 = 1 << 12     // 32-bit global/shared integer atomics
SIL_EXEC_ATOMICS_I64 = 1 << 13     // 64-bit global/shared integer atomics
SIL_EXEC_ATOMICS_F32 = 1 << 14     // 32-bit float atomics (add/min/max)
SIL_EXEC_FP16 = 1 << 15            // Native IEEE-754 binary16 ALU & storage
SIL_EXEC_BF16 = 1 << 16            // Native bfloat16 ALU / conversion
SIL_EXEC_FP64 = 1 << 17            // Native IEEE-754 binary64 ALU
SIL_EXEC_INT8_DOT = 1 << 18        // Native packed INT8/INT4 dot-product ALU (DP4A)
SIL_EXEC_MATRIX_CORE = 1 << 19     // Hardware matrix units (WMMA / Tensor / XMX / SIMD-matrix)
SIL_EXEC_INDEP_SCHED = 1 << 20     // Independent thread scheduling / forward progress
SIL_EXEC_DERIVATIVES = 1 << 21     // Quad screen-space derivatives (dFdx/dFdy)

// ============================================================================
// Silicon Graphics, Rasterization & Ray Tracing Capabilities (u64 bitmask)
// ============================================================================
SIL_GFX_RASTER = 1 << 0            // Hardware 3D rasterizer
SIL_GFX_INDEXED = 1 << 1           // Hardware 16/32-bit indexed draw
SIL_GFX_INDIRECT_DRAW = 1 << 2     // Device-read draw arguments
SIL_GFX_DEVICE_DRAW_COUNT = 1 << 3 // Device-read indirect draw count
SIL_GFX_INDIRECT_DISPATCH = 1 << 4 // Device-read compute dispatch grid
SIL_GFX_DEVICE_GRID = 1 << 5       // GPU-written compute grid without host readback
SIL_GFX_MULTI_DRAW = 1 << 6        // Multi-draw indirect in one packet
SIL_GFX_MESH_SHADERS = 1 << 7      // Hardware Task + Mesh shader pipeline
SIL_GFX_TESS_SHADERS = 1 << 8      // Hardware tessellation stages
SIL_GFX_GEOM_SHADERS = 1 << 9      // Hardware geometry shader stage
SIL_GFX_VRS_PER_DRAW = 1 << 10     // Per-draw Variable Rate Shading
SIL_GFX_VRS_IMAGE = 1 << 11        // Screen-space VRS attachment image
SIL_GFX_CONSERVATIVE = 1 << 12     // Conservative rasterization
SIL_GFX_TBDR_TILE_MEM = 1 << 13    // Explicit on-chip tile memory (GMEM / Imageblocks / Tile-local)
SIL_GFX_HIZ_LRZ = 1 << 14          // Hardware Hi-Z / Low-Resolution Z early rejection
SIL_GFX_MSAA_2X = 1 << 15          // Hardware 2x MSAA rasterization & resolve
SIL_GFX_MSAA_4X = 1 << 16          // Hardware 4x MSAA rasterization & resolve
SIL_GFX_MSAA_8X = 1 << 17          // Hardware 8x MSAA rasterization & resolve
SIL_GFX_ALPHA_TO_COV = 1 << 18     // Hardware alpha-to-coverage
SIL_GFX_DEPTH_CLAMP = 1 << 19      // Hardware depth clamp (disable near/far clip)
SIL_GFX_DEPTH_BOUNDS = 1 << 20     // Hardware depth bounds test
SIL_GFX_DUAL_SRC_BLEND = 1 << 21   // Dual-source color blending
SIL_GFX_LOGIC_OP = 1 << 22         // Integer framebuffer logic ops
SIL_GFX_MULTIVIEW = 1 << 23        // Single-pass layered/stereo multiview
SIL_GFX_STENCIL_TWOSIDED = 1 << 24 // Independent front/back stencil ops & masks
SIL_GFX_RT_INLINE = 1 << 25        // Hardware ray-query / inline BVH traversal
SIL_GFX_RT_PIPELINE = 1 << 26      // Hardware ray-tracing shader tables / traversal
SIL_GFX_OPACITY_MICROMAP = 1 << 27 // Hardware opacity micromaps (OMM)
SIL_GFX_SER = 1 << 28              // Hardware Shader Execution Reordering

// ============================================================================
// Silicon Texture, Tiling, Compression & Descriptor Capabilities (u64 bitmask)
// ============================================================================
SIL_TEX_NATIVE_TILED = 1 << 0      // Hardware swizzled / tiled image layout
SIL_TEX_HW_COMPRESS = 1 << 1       // Lossless framebuffer/texture compression (DCC/CCS/UBWC/AFBC)
SIL_TEX_STORAGE_IMAGE = 1 << 2     // Native shader image load/store instructions
SIL_TEX_IMAGE_ATOMIC = 1 << 3      // Native atomic ops on storage images
SIL_TEX_MIP_VIEWS = 1 << 4         // Hardware base-mip / mip-count view clamping
SIL_TEX_ARRAY_CUBE = 1 << 5        // Hardware 2D array, cubemap, and cube-array views
SIL_TEX_3D = 1 << 6                // Hardware 3D volume textures
SIL_TEX_BINDLESS_HEAP = 1 << 7     // Shader-visible descriptor heap / table
SIL_TEX_DESC_INDEXING = 1 << 8     // Non-uniform dynamic descriptor indexing
SIL_TEX_BCN = 1 << 9               // Hardware BC1..BC7 block decompression
SIL_TEX_ASTC = 1 << 10             // Hardware ASTC block decompression
SIL_TEX_ETC2 = 1 << 11             // Hardware ETC2/EAC block decompression
SIL_TEX_HDR16F = 1 << 12           // Native 16-bit float renderable & filterable formats
SIL_TEX_COMPARE_SAMPLE = 1 << 13   // Hardware depth-compare PCF sampling
SIL_TEX_ANISOTROPY = 1 << 14       // Hardware anisotropic texture filtering
SIL_TEX_BORDER_COLOR = 1 << 15     // Hardware custom / preset sampler border color
SIL_TEX_MINMAX_FILTER = 1 << 16    // Hardware min/max reduction sampler filtering
SIL_TEX_YCBCR = 1 << 17            // Multi-planar YCbCr hardware sampling

// ============================================================================
// Silicon Synchronization, Residency & Interop Capabilities (u64 bitmask)
// ============================================================================
SIL_SYNC_TIMELINE = 1 << 0         // Monotonic 64-bit GPU timeline semaphores / fences
SIL_SYNC_BINARY = 1 << 1           // Binary queue-to-queue semaphores
SIL_SYNC_GPU_EVENTS = 1 << 2       // Intra-queue fine-grained GPU events
SIL_SYNC_SPARSE = 1 << 3           // Sparse virtual-memory residency / page-table binding
SIL_SYNC_ALIASING = 1 << 4         // Placed / aliased memory suballocations
SIL_SYNC_DMABUF = 1 << 5           // Linux DMA-BUF / PRIME zero-copy interop
SIL_SYNC_WDDM_SHARED = 1 << 6      // Windows WDDM / NT handle shared resources
SIL_SYNC_IOSURFACE = 1 << 7        // macOS IOSurface zero-copy interop
SIL_SYNC_HDR_PRESENT = 1 << 8      // Wide-gamut / PQ / scRGB HDR presentation
SIL_SYNC_VRR_PRESENT = 1 << 9      // Variable refresh rate (FreeSync / G-Sync / ProMotion)

// ============================================================================
// Profile Behavioral Flags (u32 bitmask — eliminates backend-kind switches)
// ============================================================================
PROF_FLG_NEEDS_GPU_VA = 1 << 0    // Device addresses resources via gpu_va (native GPU)
PROF_FLG_NEEDS_CPU_VA = 1 << 1    // Device addresses resources via cpu_va (host CPU)
PROF_FLG_TILED_MULTI_MIP = 1 << 2 // Multi-mip 2D/array/cube textures use native tiled layout
PROF_FLG_STORAGE_4_16 = 1 << 3    // Native storage image / mip-write supports 4B & 16B texels
PROF_FLG_CPU_FMT_TABLE = 1 << 4   // Format validity gated by CPU software format table

// ============================================================================
// SiliconProfile — Self-Describing Read-Only Architecture Contract (176 bytes)
//
// Core reads this flat struct (or the matching compile-time constants in each
// architecture file) without vendor switches or extension chains.
// ============================================================================
struct SiliconProfile, layout=c
	family: u32
	gen_id: u32
	exec_mode: u32
	transports: u32
	wave_min: u32
	wave_max: u32
	lds_bytes: u32
	tile_mem_bytes: u32
	max_wg_size: u32
	tex_desc_bytes: u32
	buf_desc_bytes: u32
	samp_desc_bytes: u32
	tex_table_stride: u32
	va_bits: u32
	pitch_align: u32
	ubo_align: u32
	ssbo_align: u32
	mip_layout: u32
	max_color_attachments: u32
	max_bindings: u32
	max_samplers: u32
	color_sample_counts: u32
	depth_sample_counts: u32
	max_viewports: u32
	max_vertex_attribs: u32
	binding_caps: u32
	gfx_state_caps: u32
	profile_flags: u32
	// What the silicon physically supports:
	exec_caps: u64
	gfx_caps: u64
	tex_caps: u64
	sync_caps: u64
	// What the Bifrost driver has actually wired & verified:
	wired_exec: u64
	wired_gfx: u64
	wired_tex: u64
	wired_sync: u64
end
assert SiliconProfile.SIZE == 176
assert SiliconProfile.exec_caps == 112
assert SiliconProfile.wired_exec == 144

// ============================================================================
// SiliconOps — Optional Minimal Low-Level Hardware Contract Table (64 bytes)
//
// Zero ceremony: drivers populate only the silicon primitives they implement
// (0 = unimplemented / unsupported; Core never silently falls back to emulation).
// ============================================================================
struct SiliconOps, layout=c
	probe_profile: ptr    // (out: *SiliconProfile) -> i32 Status
	calc_tile_layout: ptr // (desc: *TexDesc, out: *SubresourceFootprint) -> i32 Status
	encode_tex_desc: ptr  // (bind: *const bt.TexBinding, dst: ptr) -> i32 Status
	encode_buf_desc: ptr  // (view: *BufferView, dst: ptr) -> i32 Status
	encode_samp_desc: ptr // (desc: *SamplerDesc, dst: ptr) -> i32 Status
	emit_barrier: ptr     // (cmd: ptr, scope: u32) -> i32 Status
	emit_dispatch: ptr    // (cmd: ptr, disp: *Dispatch) -> i32 Status
	emit_draw: ptr        // (cmd: ptr, draw: *Draw) -> i32 Status
end
assert SiliconOps.SIZE == 64
