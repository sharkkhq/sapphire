// tools/defogger/diff/types.asm — Layer 0: Differential Debugging Engine Types & Constants
// Pure freestanding Sapphire assembly. Zero OS calls, 0 bytes emitted on import.

if_arch x86
    bits 64
end

// ---- Register Snapshot Magic for AArch64 KTR_CHUNK_REG_IMAGE ----
// magic = "KA64" (0x3436414B)
KTR_REG_A64_MAGIC = 0x3436414B
struct KtrRegSnapA64
    magic:  u32         // +0   KTR_REG_A64_MAGIC
    flags:  u32         // +4   reserved (0)
    pc:     u64         // +8
    sp:     u64         // +16
    cpsr:   u64         // +24
    x:      u8[248]     // +32..+279  31 * u64 (x0..x30)
end
assert KtrRegSnapA64.SIZE == 280

// ---- Anchor Kinds ----
ANCHOR_CONTRACT_ENTRY = 1
ANCHOR_CONTRACT_EXIT  = 2
ANCHOR_SOURCE_LINE    = 3
ANCHOR_SYSCALL        = 4

// ---- Architecture IDs (matches DFGR HDR_ARCH) ----
DIFF_ARCH_X86_64  = 0
DIFF_ARCH_AARCH64 = 1

// ---- Normalized Linux Syscall Semantic IDs ----
NORM_SYS_UNKNOWN    = 0
NORM_SYS_READ       = 1
NORM_SYS_WRITE      = 2
NORM_SYS_EXIT       = 3
NORM_SYS_EXIT_GROUP = 4

// ---- ASLR Normalization Address Tags ----
NORM_SP_TAG  = 0x8000000000000000
NORM_IMG_TAG = 0x4000000000000000

// ---- Divergence Event Kinds ----
DIFF_EVT_FIRST_DIVERGENCE = 1
DIFF_EVT_RECONVERGED      = 2
DIFF_EVT_UNMATCHED_A      = 3
DIFF_EVT_UNMATCHED_B      = 4

// ---- Limits ----
DIFF_MAX_ANCHORS = 4096
DIFF_MAX_EVENTS  = 64
DIFF_WINDOW      = 32

// ---- Provenance Anchor (96 bytes) ----
struct DiffAnchor
    kind:         u32   // +0   ANCHOR_*
    arch:         u32   // +4   DIFF_ARCH_*
    seq:          u64   // +8   trace step sequence number
    pc:           u64   // +16  runtime PC
    file_hash:    u64   // +24  FNV-1a hash of source basename
    sym_hash:     u64   // +32  FNV-1a hash of symbol/contract name
    line:         u32   // +40  1-based source line
    call_depth:   u32   // +44  dynamic call nesting depth
    val_count:    u32   // +48  number of valid canonical values in vals[0..3]
    val_mask:     u32   // +52  bitmask of which vals[] slots are populated
    vals:         u8[32] // +56..+87  4 * u64 normalized values
    sym_name_ptr: u64   // +88  NUL-terminated name pointer (in DefoggerView) or 0
end
assert DiffAnchor.SIZE == 96
assert DiffAnchor.vals == 56

// ---- Divergence / Reconvergence Event (96 bytes) ----
struct DiffEvent
    kind:             u32 // +0   DIFF_EVT_*
    anchor_kind:      u32 // +4   ANCHOR_*
    idx_a:            u32 // +8
    idx_b:            u32 // +12
    line_a:           u32 // +16
    line_b:           u32 // +20
    pc_a:             u64 // +24
    pc_b:             u64 // +32
    val_idx:          u32 // +40
    last_agreed_line: u32 // +44
    val_a:            u64 // +48
    val_b:            u64 // +56
    last_agreed_pc_a: u64 // +64
    last_agreed_pc_b: u64 // +72
    sym_name_a:       u64 // +80
    sym_name_b:       u64 // +88
end
assert DiffEvent.SIZE == 96

// ---- Differential Comparison Result (64 bytes) ----
struct DiffResult
    anchors_a:   u32    // +0
    anchors_b:   u32    // +4
    aligned_cnt: u32    // +8
    agreed_cnt:  u32    // +12
    diverged:    u32    // +16  1 if any divergence observed
    reconverged: u32    // +20  1 if diverged and later reconverged
    unmatched_a: u32    // +24
    unmatched_b: u32    // +28
    events_cnt:  u32    // +32
    pad0:        u32    // +36
    pad1:        u64    // +40
    pad2:        u64    // +48
    pad3:        u64    // +56
end
assert DiffResult.SIZE == 64

// ---- GPU Packet Semantic Categories (RDNA2 vs RDNA3 Differential) ----
GPU_SEM_REG_WRITE = 1
GPU_SEM_DISPATCH  = 2
GPU_SEM_DRAW      = 3
GPU_SEM_BARRIER   = 4
GPU_SEM_IB        = 5
GPU_SEM_OTHER     = 6

GPU_MAX_PKTS = 512

struct GpuDiffPacket
    pkt_idx:        u32 // +0   original packet index in stream
    byte_off:       u32 // +4   byte offset in stream
    sem_kind:       u32 // +8   GPU_SEM_*
    opcode:         u32 // +12  PM4 opcode
    reg_space:      u32 // +16  KHD_SPACE_AMD_*
    reg_off:        u32 // +20  register byte offset (for REG_WRITE)
    op_ptr:         u64 // +24  KhdPktOpcode*
    reg_ptr:        u64 // +32  KhdReg* (for REG_WRITE, else 0)
    name_hash:      u64 // +40  semantic identity hash (reg name or opcode name)
    payload_ptr:    u64 // +48  pointer to payload dwords
    payload_dwords: u32 // +56  number of payload dwords
    reg_val_dword:  u32 // +60  register value dword (for single REG_WRITE)
end
assert GpuDiffPacket.SIZE == 64

// ---- Per-Step Instruction Bytes Record (KTR_CHUNK_CODE payload) ----
KTR_STEP_CODE_MAGIC = 0x4353444B    // "KDSC"
struct KtrStepCode
    step_idx: u64       // +0   0-based step index matching KTR_CHUNK_REG_IMAGE order
    pc:       u64       // +8   instruction PC
    insn_len: u8        // +16  valid byte count (1..15 for x86-64, 4 for AArch64, 0 if unreadable)
    bytes:    u8[15]    // +17..+31  raw instruction bytes
end
assert KtrStepCode.SIZE == 32

// ---- Backward Dynamic Data-Dependence Slicing Types ----
SLICE_MAX_STEPS     = 8192
SLICE_MAX_NODES     = 512
SLICE_MAX_MEM       = 32
SLICE_MAX_DELTAS    = 8192

// SliceNode.kind
SLICE_DEF_REG       = 1
SLICE_DEF_MEM       = 2
SLICE_DEF_VEC       = 3

// Slice completeness / incomplete reasons
SLICE_COMPLETE      = 0
SLICE_INC_NO_CODE   = 1
SLICE_INC_NO_DELTAS = 2
SLICE_INC_UNK_MEM   = 3
SLICE_INC_DECODE    = 4
SLICE_INC_OVERFLOW  = 5

// One dynamic slice step (64 bytes)
struct SliceNode
    step:         u64   // +0   trace step index
    pc:           u64   // +8   instruction PC
    file_hash:    u64   // +16  FNV-1a hash of source basename
    sym_hash:     u64   // +24  FNV-1a hash of enclosing symbol
    sym_name_ptr: u64   // +32  NUL-terminated symbol name pointer (in DefoggerView) or 0
    val:          u64   // +40  ASLR-normalized post-step value produced
    old_val:      u64   // +48  ASLR-normalized pre-step value
    line:         u32   // +56  1-based source line
    kind:         u32   // +60  SLICE_DEF_REG or SLICE_DEF_MEM
end
assert SliceNode.SIZE == 64

// Compact parsed memory delta entry indexed by step (32 bytes)
struct SliceMemDelta
    step:     u64       // +0
    addr:     u64       // +8
    new_val:  u64       // +16  up to 8 bytes little-endian
    len:      u32       // +24  byte length (0 => unknown/whole-memory)
    flags:    u32       // +28  bit 0 = unknown (DELTA_MEM_UNKNOWN)
end
assert SliceMemDelta.SIZE == 32

// Compact parsed A64 vector XOR delta entry indexed by step (32 bytes)
struct SliceVecDelta
    step:    u64        // +0
    reg_idx: u32        // +8   0..31 (V0..V31 / Z0..Z31 low 128b)
    flags:   u32        // +12  reserved (0)
    xor_lo:  u64        // +16  old[63:0] ^ new[63:0]
    xor_hi:  u64        // +24  old[127:64] ^ new[127:64]
end
assert SliceVecDelta.SIZE == 32

// Caller-supplied workspace for slicing one trace side
struct SliceWork
    snap_ptrs:  u8[SLICE_MAX_STEPS * 8]         // u64[8192] pointers into KTR buffer
    code_ptrs:  u8[SLICE_MAX_STEPS * 8]         // u64[8192] pointers to KtrStepCode
    deltas:     u8[SLICE_MAX_DELTAS * SliceMemDelta.SIZE]
    vec_deltas: u8[SLICE_MAX_DELTAS * SliceVecDelta.SIZE]
    cur_vec:    u8[32 * 16]                     // 512B running A64 V0..V31 state
    nodes:      u8[SLICE_MAX_NODES * SliceNode.SIZE]
end

// Input descriptor for diff_slice_trace (64 bytes)
struct SliceSideIn
    dfg_view:   u64    // +0   DefoggerView*
    ktr_buf:     u64    // +8   KTR buffer pointer
    ktr_len:     u64    // +16  KTR buffer byte length
    work:        u64    // +24  SliceWork*
    start_step:  u64    // +32  step index of first divergence anchor
    seed_regs:   u64    // +40  bitmask of GP register(s) that diverged at start_step
    arch:        u32    // +48  DIFF_ARCH_X86_64 or DIFF_ARCH_AARCH64
    pad0:        u32    // +52
    load_bias:   u64    // +56  ELF load bias (0 for fixed-org binaries)
end
assert SliceSideIn.SIZE == 64

// Output summary of slicing one trace side (48 bytes)
struct SliceTraceOut
    nodes_ptr:         u64 // +0  points to work.nodes (chronological order)
    node_count:        u32 // +8
    incomplete:        u32 // +12 0=complete, 1=incomplete
    incomplete_reason: u32 // +16 SLICE_INC_*
    has_deltas:        u32 // +20 1 if KDRD delta chunk(s) present
    has_code:          u32 // +24 1 if KTR_CHUNK_CODE chunk(s) present
    total_steps:       u32 // +28
    incomplete_step:   u64 // +32 step where slicing stopped due to unknown/missing info
    base_sp:           u64 // +40 initial SP for ASLR normalization
end
assert SliceTraceOut.SIZE == 48

// Cross-architecture aligned root-cause result (96 bytes)
struct SliceRootCause
    found:             u32 // +0  1 if root cause identified, 0 if none/incomplete
    incomplete:        u32 // +4  1 if either side incomplete before root cause
    incomplete_side:   u32 // +8  0=none, 1=A, 2=B, 3=both
    incomplete_reason: u32 // +12 SLICE_INC_*
    line_a:            u32 // +16
    line_b:            u32 // +20
    pc_a:              u64 // +24
    pc_b:              u64 // +32
    val_a:             u64 // +40
    val_b:             u64 // +48
    step_a:            u64 // +56
    step_b:            u64 // +64
    sym_name_a:        u64 // +72
    sym_name_b:        u64 // +80
    slice_len_a:       u32 // +88
    slice_len_b:       u32 // +92
end
assert SliceRootCause.SIZE == 96
