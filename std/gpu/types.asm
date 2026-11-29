// std/gpu/types.asm — Layer 0: Backend-Agnostic Zero-Cost GPU Types, Enums & Descriptors
// Dependencies: none (strictly freestanding, dual-arch aarch64/x86, 0 bytes emitted on import).
// All struct padding is explicit and statically asserted.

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

// ============================================================================
// Hardware Barrier Scopes
// ============================================================================
GPU_BARRIER_COMPUTE_TO_COMPUTE  = 1 << 0
GPU_BARRIER_COMPUTE_TO_HOST     = 1 << 1
GPU_BARRIER_TRANSFER_TO_COMPUTE = 1 << 2
GPU_BARRIER_ALL                 = 7

// ============================================================================
// Dispatch Flags & Limits
// ============================================================================
GPU_MAX_BUFFERS  = 4
GPU_MAX_UNIFORMS = 8

GPU_DISPATCH_NONE        = 0
GPU_DISPATCH_NO_FLUSH    = 1 << 0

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
