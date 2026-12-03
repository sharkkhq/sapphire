// tools/defogger/replay/gpu/schema.asm — Layer 0: GPU Replay & Capture-Extension ABI Schema
// Zero bytes emitted on import. Zero OS calls.
// Defines:
//   1. KGRP ("KGRP") tagged KTR_CHUNK_BLOB wire format for gpucap -> gpureplay
//   2. GpuReplayPlan / BO / VA / IB / Submit / Snapshot runtime structs
//   3. KHD-guided compute state tracking & single-dispatch extraction structs
//   4. Typed GPU output buffer diff result structs

// ---- KGRP KTR Blob Wire Format ----
KGRP_MAGIC          = 0x5052474b    // "KGRP"
KGRP_VER            = 1
KGRP_SUBMIT_GLOBAL  = 0xffffffff
KGRP_SLICE_MAX      = 8192          // Max BO bytes per KTR_CHUNK_BLOB slice (fits in 16 KiB enc_buf)

KGRP_REC_DEVICE     = 1             // KgrpDeviceRec
KGRP_REC_CTX        = 2             // KgrpCtxRec
KGRP_REC_BO         = 3             // KgrpBoRec
KGRP_REC_VA         = 4             // KgrpVaRec
KGRP_REC_BO_PRE     = 5             // KgrpBoDataRec + raw bytes (pre-submit snapshot)
KGRP_REC_IB         = 6             // KgrpIbRec + raw IB dwords
KGRP_REC_BO_POST    = 7             // KgrpBoDataRec + raw bytes (post-fence snapshot)
KGRP_REC_CS_CHUNK   = 8             // KgrpCsChunkRec + optional chunk payload

// ---- Replay Error Codes ----
GREP_OK                 = 0
GREP_ERR_IO             = -1
GREP_ERR_PARSE          = -2
GREP_ERR_BO_UNAVAIL     = -3        // Required BO or IB unavailable at capture (refused, never fabricated)
GREP_ERR_VA_COLLISION   = -4        // Overlapping active GPU VA ranges or kernel rejected fixed VA
GREP_ERR_NO_SUBMIT      = -5        // Requested submit index not found
GREP_ERR_NO_DISPATCH    = -6        // Requested dispatch index not found in IB
GREP_ERR_DRM            = -7        // DRM ioctl / device open failure
GREP_ERR_MISMATCH       = -8        // Post-submit BO bit-exact verification failed
GREP_ERR_TIMEOUT        = -9        // Bounded WAIT_CS deadline exceeded
GREP_ERR_POOL_FULL      = -10       // Caller-supplied IB/BO pool exhausted
GREP_ERR_INVALID        = -11       // Invalid arguments

// ---- Table Capacities ----
GREP_MAX_BOS        = 128
GREP_MAX_VAS        = 256
GREP_MAX_SUBMITS    = 128
GREP_MAX_IBS        = 256
GREP_MAX_SNAPS      = 512
GREP_MAX_DISPATCHES = 64
GREP_MAX_TRACK_REGS = 256

// ---- Wire Structs (all little-endian, explicit sizes) ----

// Common 16-byte header at start of every KGRP KTR_CHUNK_BLOB payload
struct KgrpBlobHdr
    magic:       u32                // +0  KGRP_MAGIC
    rec_kind:    u16                // +4  KGRP_REC_*
    flags:       u16                // +6  record-specific flags
    submit_id:   u32                // +8  owning submit_id or KGRP_SUBMIT_GLOBAL
    payload_len: u32                // +12 bytes immediately following this header
end
assert KgrpBlobHdr.SIZE == 16

struct KgrpDeviceRec
    device_id:    u32               // +0
    family:       u32               // +4
    gpu_freq_khz: u32               // +8
    cu_active:    u32               // +12
    driver_kind:  u32               // +16
    vendor_id:    u32               // +20
    gen_mask:     u32               // +24
    reserved:     u32               // +28
end
assert KgrpDeviceRec.SIZE == 32

struct KgrpCtxRec
    ctx_id:       u32               // +0
    priority:     i32               // +4
    op:           u32               // +8  AMDGPU_CTX_OP_*
    reserved:     u32               // +12
end
assert KgrpCtxRec.SIZE == 16

struct KgrpBoRec
    handle:       u32               // +0
    flags:        u32               // +4  GPU_BO_F_*
    size:         u64               // +8
    domains:      u64               // +16
    domain_flags: u64               // +24
    reserved:     u64               // +32
end
assert KgrpBoRec.SIZE == 40

struct KgrpVaRec
    gpu_va:       u64               // +0
    size:         u64               // +8
    bo_offset:    u64               // +16
    bo_handle:    u32               // +24
    vm_flags:     u32               // +28
    op:           u32               // +32 AMDGPU_VA_OP_*
    reserved:     u32               // +36
end
assert KgrpVaRec.SIZE == 40

struct KgrpBoDataRec
    bo_handle:    u32               // +0
    cap_status:   u32               // +4  GPU_CAP_EXACT / UNAVAILABLE / TRUNCATED
    bo_offset:    u64               // +8  offset within BO for this slice
    byte_len:     u32               // +16 slice byte length following this struct
    total_size:   u32               // +20 total BO size
end
assert KgrpBoDataRec.SIZE == 24

struct KgrpIbRec
    va_start:       u64             // +0
    ib_bytes:       u32             // +8
    ip_type:        u32             // +12
    ip_instance:    u32             // +16
    ring:           u32             // +20
    ib_flags:       u32             // +24
    cap_status:     u32             // +28 GPU_CAP_*
    bo_list_handle: u32             // +32
    num_bo_handles: u32             // +36
    payload_bytes:  u32             // +40 trailing IB dword bytes
    reserved:       u32             // +44
end
assert KgrpIbRec.SIZE == 48

// ---- Replay Runtime Structs ----

// Replay BO entry (96 bytes)
struct GpuReplayBo
    cap_handle:     u32             // +0  captured GEM handle
    flags:          u32             // +4  captured GPU_BO_F_*
    size:           u64             // +8  BO size in bytes
    domains:        u64             // +16
    domain_flags:   u64             // +24
    replay_handle:  u32             // +32 newly created GEM handle in kdb replay context
    is_mapped_live: u32             // +36 1 if live BO created & CPU-mapped
    replay_cpu_va:  u64             // +40 kdb CPU mmap pointer
    replay_cpu_len: u64             // +48 kdb CPU mmap length
    first_gpu_va:   u64             // +56 primary GPU VA (for reporting)
    is_writable:    u32             // +64 1 if any active VA mapping has WRITEABLE
    has_unavail:    u32             // +68 1 if captured as unavailable
    last_snap_off:  u32             // +72 latest pre-snap offset in bo_pool
    last_snap_len:  u32             // +76 latest pre-snap length
    post_snap_off:  u32             // +80 latest post-snap offset in bo_pool
    post_snap_len:  u32             // +84 latest post-snap length
    reserved:       u64             // +88
end
assert GpuReplayBo.SIZE == 96

// Replay VA entry (48 bytes)
struct GpuReplayVa
    gpu_va:         u64             // +0
    size:           u64             // +8
    bo_offset:      u64             // +16
    bo_handle:      u32             // +24
    vm_flags:       u32             // +28
    active:         u32             // +32 1=mapped, 0=unmapped
    mapped_live:    u32             // +36 1=mapped in live replay VM
    bo_idx:         u32             // +40 index into plan.bos[]
    reserved:       u32             // +44
end
assert GpuReplayVa.SIZE == 48

// Replay IB entry (48 bytes)
struct GpuReplayIb
    submit_id:      u32             // +0
    ib_bytes:       u32             // +4
    va_start:       u64             // +8
    ip_type:        u32             // +16
    ip_instance:    u32             // +20
    ring:           u32             // +24
    ib_flags:       u32             // +28
    cap_status:     u32             // +32
    pool_off:       u32             // +36 offset in ib_pool
    pool_len:       u32             // +40 bytes in ib_pool
    reserved:       u32             // +44
end
assert GpuReplayIb.SIZE == 48

// Replay Submit entry (64 bytes)
struct GpuReplaySubmit
    submit_id:      u32             // +0
    ctx_id:         u32             // +4
    ip_type:        u32             // +8
    ip_instance:    u32             // +12
    ring:           u32             // +16
    first_ib:       u32             // +20 index in plan.ibs[]
    num_ibs:        u32             // +24
    has_pre_snap:   u32             // +28
    has_post_snap:  u32             // +32
    valid:          u32             // +36
    last_elapsed_ns:u64             // +40
    last_seq:       u64             // +48
    reserved:       u64             // +56
end
assert GpuReplaySubmit.SIZE == 64

// Per-(submit, bo_handle, pre/post) BO snapshot entry (32 bytes)
struct GpuBoSnap
    submit_id:      u32             // +0
    bo_handle:      u32             // +4
    is_post:        u32             // +8  0=pre-submit, 1=post-submit
    cap_status:     u32             // +12 GPU_CAP_*
    pool_off:       u32             // +16 byte offset in plan.bo_pool
    pool_len:       u32             // +20 captured bytes (contiguous from offset 0)
    total_size:     u32             // +24 total BO size
    reserved:       u32             // +28
end
assert GpuBoSnap.SIZE == 32

// Master GPU Replay Plan (caller-owned)
struct GpuReplayPlan
    // Device metadata from capture
    device_id:        u32           // +0
    family:           u32           // +4
    gpu_freq_khz:     u32           // +8
    cu_active:        u32           // +12
    driver_kind:      u32           // +16
    vendor_id:        u32           // +20
    gen_mask:         u32           // +24
    loaded:           u32           // +28 1 if loaded

    // Table counts
    bo_cnt:           u32           // +32
    va_cnt:           u32           // +36
    submit_cnt:       u32           // +40
    ib_cnt:           u32           // +44
    snap_cnt:         u32           // +48
    cur_submit:       i32           // +52 current GPU reverse position (-1 = initial)

    // Validation error diagnostics (populated on refusal)
    err_code:         i32           // +56
    err_bo_handle:    u32           // +60 offending BO handle (if GREP_ERR_BO_UNAVAIL)
    err_va_a:         u64           // +64 colliding VA A (if GREP_ERR_VA_COLLISION)
    err_va_b:         u64           // +72 colliding VA B

    // Caller-supplied backing pools
    ib_pool_ptr:      u64           // +80
    ib_pool_cap:      u64           // +88
    ib_pool_used:     u64           // +96
    bo_pool_ptr:      u64           // +104
    bo_pool_cap:      u64           // +112
    bo_pool_used:     u64           // +120

    // Embedded fixed tables
    bos:              GpuReplayBo[GREP_MAX_BOS]
    vas:              GpuReplayVa[GREP_MAX_VAS]
    submits:          GpuReplaySubmit[GREP_MAX_SUBMITS]
    ibs:              GpuReplayIb[GREP_MAX_IBS]
    snaps:            GpuBoSnap[GREP_MAX_SNAPS]
end

// ---- KHD-Guided Compute State Tracking & Dispatch Extraction ----

struct GpuRegStateEntry
    space_id:       u32             // +0  KHD_SPACE_AMD_SH / CONTEXT / UCONFIG
    reg_dw_off:     u32             // +4  dword offset from space base
    val:            u32             // +8  latest 32-bit register value
    pkt_opcode:     u32             // +12 originating SET_*_REG opcode
end
assert GpuRegStateEntry.SIZE == 16

struct GpuDispatchInfo
    dispatch_idx:   u32             // +0  0-based dispatch index within IB
    pkt_byte_off:   u32             // +4  byte offset of DISPATCH packet in source IB
    pkt_opcode:     u32             // +8  0x15 DISPATCH_DIRECT or 0x16 DISPATCH_INDIRECT
    tracked_regs:   u32             // +12 number of tracked registers active at dispatch
    shader_gpu_va:  u64             // +16 reconstructed (COMPUTE_PGM_HI<<40)|(COMPUTE_PGM_LO<<8)
    grid_x:         u32             // +24
    grid_y:         u32             // +28
    grid_z:         u32             // +32
    initiator:      u32             // +36
    out_ib_bytes:   u32             // +40 extracted standalone IB byte length
    reserved:       u32             // +44
    user_data:      u32[16]         // +48..111 COMPUTE_USER_DATA_0..15
end
assert GpuDispatchInfo.SIZE == 112

// ---- Typed GPU Buffer Diff ----
BUF_ELEM_U8  = 0
BUF_ELEM_U32 = 1
BUF_ELEM_I32 = 2
BUF_ELEM_F32 = 3
BUF_ELEM_U64 = 4

struct GpuBufDiffResult
    elem_type:          u32         // +0  BUF_ELEM_*
    ulp_tol:            u32         // +4  explicit ULP tolerance for f32 (0 for exact)
    total_elems:        u64         // +8
    diff_count:         u64         // +16
    first_diff_idx:     u64         // +24 element index of first difference
    first_diff_byte:    u64         // +32 byte offset of first difference
    first_val_a:        u64         // +40 raw bits of A at first diff
    first_val_b:        u64         // +48 raw bits of B at first diff
    first_ulp_dist:     u64         // +56 ULP distance at first diff (f32)
    max_ulp_dist:       u64         // +64 max ULP distance across all elements
    has_nan:            u32         // +72 1 if NaN encountered
    reserved:           u32         // +76
end
assert GpuBufDiffResult.SIZE == 80
