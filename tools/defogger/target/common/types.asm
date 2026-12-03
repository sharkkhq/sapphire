// tools/defogger/target/common/types.asm — Layer 0: Common target interface, vtable, caps, and callback contracts
// Dependencies: none (0 bytes emitted on import)

// ---- Target Backend Kind ----
TBACKEND_NATIVE = 0
TBACKEND_RSP    = 1
TBACKEND_KDP    = 2

// ---- Target ISA ----
TARCH_UNKNOWN      = 0
TARCH_X86_16       = 1
TARCH_X86_32       = 2
TARCH_X86_64       = 3
TARCH_AARCH64      = 4
TARCH_AMDGPU_RDNA2 = 5
TARCH_AMDGPU_RDNA3 = 6
TARCH_ADRENO_A7XX  = 7

// ---- Entity Kinds (architecture.md §1.3) ----
TENTITY_CPU_THREAD   = 0
TENTITY_GPU_DEVICE   = 1
TENTITY_GPU_QUEUE    = 2
TENTITY_GPU_DISPATCH = 3
TENTITY_GPU_WAVE     = 4

// Stable entity-ID namespace for GPU waves in unified thread lists
TENTITY_WAVE_ID_BASE = 0x80000000

// Wave VGPR lane display formats
TWAVE_FMT_HEX = 0
TWAVE_FMT_F32 = 1
TWAVE_FMT_I32 = 2

// Shader association match provenance
SHMAP_NONE       = 0
SHMAP_EXACT_HASH = 1
SHMAP_HOST_ADDR  = 2
SHMAP_MANUAL     = 3

// ---- Explicit Capability Bitmask (TCAP_*) ----
TCAP_NONE        = 0
TCAP_ACTIVE      = 1 << 0       // Target is connected / launched
TCAP_STOPPED     = 1 << 1       // Target is stopped and inspectable
TCAP_SW_BP       = 1 << 2       // Software breakpoints
TCAP_HW_BP       = 1 << 3       // Hardware execute breakpoints
TCAP_WATCH_W     = 1 << 4       // Write watchpoints
TCAP_WATCH_R     = 1 << 5       // Read watchpoints
TCAP_WATCH_RW    = 1 << 6       // Access (r/w) watchpoints
TCAP_WATCH_RANGE = 1 << 7       // Range watchpoints (>8B, AMD bpext)
TCAP_STEP        = 1 << 8       // Single-step instruction
TCAP_CONT        = 1 << 9       // Continue execution
TCAP_STOP        = 1 << 10      // Asynchronous halt / interrupt
TCAP_READ_REGS   = 1 << 11      // Read registers
TCAP_WRITE_REGS  = 1 << 12      // Write registers
TCAP_READ_MEM    = 1 << 13      // Read memory
TCAP_WRITE_MEM   = 1 << 14      // Write memory
TCAP_THREADS     = 1 << 15      // Thread listing / selection
TCAP_XSTATE      = 1 << 16      // Extended x86 xstate (AVX/AVX-512)
TCAP_MAPS        = 1 << 17      // OS memory map listing (/proc/pid/maps)
TCAP_LAUNCH      = 1 << 18      // Launch local process
TCAP_ATTACH      = 1 << 19      // Attach to local PID
TCAP_DETACH      = 1 << 20      // Detach from target
TCAP_KILL        = 1 << 21      // Terminate target
TCAP_KSP_PRED    = 1 << 22      // Stub-side KSP1 predicate offload (reserved for lane I)
TCAP_REVERSE_STEP = 1 << 23     // Remote reverse single-step (RSP bs / replay)
TCAP_REVERSE_CONT = 1 << 24     // Remote reverse continue (RSP bc / replay)
TCAP_NONSTOP     = 1 << 25      // Remote non-stop mode (RSP QNonStop)
TCAP_GPU_DEVICES = 1 << 26      // Enumerate GPU devices
TCAP_GPU_QUEUES  = 1 << 27      // Enumerate GPU queues
TCAP_GPU_WAVES   = 1 << 28      // Enumerate / inspect GPU waves
TCAP_GPU_MEM     = 1 << 29      // Read CPU-visible GPU memory
TCAP_GPU_SUSPEND = 1 << 30      // Suspend / resume GPU queues
TCAP_GPU_CAPTURE = 1 << 31      // Capture GPU command submissions / IBs

// ---- Explicit Capability / Operation Error Codes ----
TERR_OK          = 0
TERR_UNSUPPORTED = -1           // Target lacks required capability
TERR_NO_TARGET   = -2           // No active target session
TERR_NOT_STOPPED = -3           // Target is not in stopped state
TERR_NO_SLOTS    = -4           // Hardware breakpoint/watchpoint slots exhausted
TERR_FAULT       = -5           // Memory read/write faulted or unmapped
TERR_UNAVAIL     = -6           // Register or value is unavailable (unknown)
TERR_IO          = -7           // Transport / syscall I/O error
TERR_INVAL       = -8           // Invalid arguments (alignment, size, index)
TERR_NOT_FOUND   = -9           // Breakpoint / watchpoint / thread not found

// ---- Register Descriptor Flags ----
TREG_FLAG_PC     = 1 << 0
TREG_FLAG_SP     = 1 << 1
TREG_FLAG_FLAGS  = 1 << 2
TREG_FLAG_GP     = 1 << 3

TREG_IDX_NONE    = 0xFFFFFFFF
TMAX_REGS        = 256
TMAX_REMOTE_BPS  = 64

// ---- Register Descriptor (32 bytes) ----
struct TargetRegDesc
    name_ptr: u64               // +0  pointer to ASCII register name (not necessarily NUL-terminated)
    name_len: u32               // +8  byte length of name
    bitsize:  u32               // +12 width in bits (8/16/32/64/128/256/512)
    reg_id:   u32               // +16 backend register number / index
    flags:    u32               // +20 TREG_FLAG_*
    offset:   u32               // +24 byte offset in flat reg buffer (or 0xFFFFFFFF)
    _pad0:    u32               // +28
end
assert TargetRegDesc.SIZE == 32
assert TargetRegDesc.reg_id == 16
assert TargetRegDesc.offset == 24

// ---- Target Description (64 bytes) ----
struct TargetDesc
    backend:     u32            // +0  TBACKEND_*
    arch:        u32            // +4  TARCH_*
    ptr_bytes:   u32            // +8  2, 4, or 8
    priv_level:  u32            // +12 CPL or EL (3 = user)
    hw_bp_slots: u32            // +16
    hw_wp_slots: u32            // +20
    reg_count:   u32            // +24
    pc_reg_idx:  u32            // +28 index in regs_ptr[] for PC (TREG_IDX_NONE if absent)
    sp_reg_idx:  u32            // +32 index in regs_ptr[] for SP (TREG_IDX_NONE if absent)
    state:       u32            // +36 kapi.TARGET_*
    regs_ptr:    u64            // +40 pointer to TargetRegDesc[reg_count]
    name_ptr:    u64            // +48 C-string target/backend label
    caps:        u64            // +56 TCAP_* bitmask
end
assert TargetDesc.SIZE == 64
assert TargetDesc.regs_ptr == 40
assert TargetDesc.caps == 56

// ---- Target Stop Info (48 bytes) ----
struct TargetStopInfo
    reason:     u32             // +0  kapi.STOP_*
    signal:     u32             // +4  signal number or exit code
    bp_id:      u32             // +8  matched bp/wp id (0 if none)
    tid:        i32             // +12 stopping thread id (-1 if none)
    pc:         u64             // +16 stop PC (if available)
    watch_addr: u64             // +24 watchpoint address (if has_watch != 0)
    detail:     u64             // +32 backend-specific detail
    has_watch:  u32             // +40 1 if watch_addr valid
    _pad0:      u32             // +44
end
assert TargetStopInfo.SIZE == 48
assert TargetStopInfo.pc == 16
assert TargetStopInfo.watch_addr == 24

// ---- Remote Breakpoint/Watchpoint Bookkeeping Entry (32 bytes) ----
struct RemoteBpEntry
    id:        u32              // +0  kdb-assigned ID (0 = free)
    kind:      u32              // +4  kapi.BP_*
    addr:      u64              // +8
    len:       u64              // +16
    remote_id: u32              // +24 backend ID (KDP bp_id/wp_id, or 0 for RSP)
    hits:      u32              // +28
end
assert RemoteBpEntry.SIZE == 32

// ---- Common Target Operations Vtable (17 slots = 136 bytes) ----
struct TargetOps
    describe:      u64          // +0   (self=rdi, out_desc=rsi) -> rax (TERR_*)
    caps:          u64          // +8   (self=rdi) -> rax (TCAP_*)
    stop:          u64          // +16  (self=rdi, out_stop=rsi) -> rax (TERR_*)
    resume:        u64          // +24  (self=rdi, out_stop=rsi) -> rax (TERR_*)
    step:          u64          // +32  (self=rdi, out_stop=rsi) -> rax (TERR_*)
    read_reg:      u64          // +40  (self=rdi, reg_idx=rsi, out_val=rdx) -> rax (TERR_*)
    write_reg:     u64          // +48  (self=rdi, reg_idx=rsi, val=rdx) -> rax (TERR_*)
    read_mem:      u64          // +56  (self=rdi, addr=rsi, buf=rdx, len=rcx) -> (rax=n_or_neg_terr, rdx=fault)
    write_mem:     u64          // +64  (self=rdi, addr=rsi, buf=rdx, len=rcx) -> rax (n_or_neg_terr)
    break_set:     u64          // +72  (self=rdi, kind=rsi, addr=rdx, out_id=rcx) -> rax (TERR_*)
    break_clear:   u64          // +80  (self=rdi, bp_id=rsi) -> rax (TERR_*)
    watch_set:     u64          // +88  (self=rdi, kind=rsi, addr=rdx, len=rcx, out_id=r8) -> rax (TERR_*)
    watch_clear:   u64          // +96  (self=rdi, wp_id=rsi) -> rax (TERR_*)
    threads_list:  u64          // +104 (self=rdi, out_tids=rsi, max_tids=rdx, out_cur=rcx) -> rax (cnt_or_neg_terr)
    thread_select: u64          // +112 (self=rdi, tid=rsi) -> rax (TERR_*)
    detach:        u64          // +120 (self=rdi) -> rax (TERR_*)
    kill:          u64          // +128 (self=rdi) -> rax (TERR_*)
end
assert TargetOps.SIZE == 136
assert TargetOps.read_reg == 40
assert TargetOps.read_mem == 56
assert TargetOps.break_set == 72
assert TargetOps.watch_set == 88
assert TargetOps.threads_list == 104
assert TargetOps.detach == 120
assert TargetOps.kill == 128

// ---- Bound Target Handle (16 bytes) ----
struct TargetHandle
    ops:  u64                   // +0  pointer to TargetOps
    self: u64                   // +8  pointer to backend adapter state
end
assert TargetHandle.SIZE == 16

// ---- Callback Contracts for Indirect Vtable Calls ----
if_arch x86_64
    contract op_describe
        callback
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract op_caps
        callback
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract op_stop
        callback
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1600
        stack_net 0
    end
    contract op_resume
        callback
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1600
        stack_net 0
    end
    contract op_step
        callback
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1600
        stack_net 0
    end
    contract op_read_reg
        callback
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 384
        stack_net 0
    end
    contract op_write_reg
        callback
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 384
        stack_net 0
    end
    contract op_read_mem
        callback
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 384
        stack_net 0
    end
    contract op_write_mem
        callback
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
    contract op_break_set
        callback
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 384
        stack_net 0
    end
    contract op_break_clear
        callback
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 384
        stack_net 0
    end
    contract op_watch_set
        callback
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract op_watch_clear
        callback
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract op_threads_list
        callback
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 384
        stack_net 0
    end
    contract op_thread_select
        callback
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 384
        stack_net 0
    end
    contract op_detach
        callback
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract op_kill
        callback
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
end
