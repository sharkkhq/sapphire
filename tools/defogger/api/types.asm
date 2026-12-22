// tools/defogger/api/types.asm — Layer 0: Core kdb records, IDs, and constants (0 bytes emitted)
// Dependencies: none

// ---- Target State ----
TARGET_NONE     = 0
TARGET_STOPPED  = 1
TARGET_RUNNING  = 2
TARGET_EXITED   = 3

// ---- Stop Reasons ----
STOP_NONE       = 0
STOP_LAUNCH     = 1
STOP_INTERRUPT  = 2
STOP_SW_BP      = 3
STOP_HW_BP      = 4
STOP_STEP       = 5
STOP_SIGNAL     = 6
STOP_APP_TRAP   = 7
STOP_EXEC       = 8
STOP_CLONE_REFUSED = 9
STOP_EXITED     = 10
STOP_KILLED     = 11
STOP_WATCH      = 12

// ---- Calling Convention / ABI Profiles ----
ABI_SYSV        = 0
ABI_WIN64       = 1
ABI_CDECL       = 2
ABI_STDCALL     = 3
ABI_THISCALL    = 4
ABI_FASTCALL    = 5

// ---- Breakpoint / Watchpoint Types ----
BP_FREE         = 0
BP_SW           = 1
BP_HW_EXEC      = 2
BP_HW_WATCH     = 3
BP_HW_RWATCH    = 4
BP_HW_AWATCH    = 5
BP_PERF_RANGE   = 6

// ---- Breakpoint owner type ----
OWNER_NONE      = 0
OWNER_HBREAK    = 1
OWNER_WATCH     = 2
OWNER_BREAK     = 3
OWNER_TRACEPOINT = 4
OWNER_ALLOCATION = 5

// ---- Session breakpoint/exception policy ----
BP_MODE_AUTO    = 0
BP_MODE_HW      = 1
BP_MODE_SW      = 2

EXC_PRESET_LINUX = 0
EXC_PRESET_WINE  = 1

SIG_POLICY_PASS        = 0
SIG_POLICY_NOPASS      = 1
SIG_POLICY_PASSTHROUGH = 2

// ---- Tracepoint log formats ----
LOG_FMT_INHERIT = 0
LOG_FMT_TEXT    = 1
LOG_FMT_TSV     = 2
LOG_FMT_JSON    = 3

// ---- Breakpoint Condition Interface ----
COND_NONE       = 0
COND_REG_CMP    = 1
COND_KSCRIPT    = 2

COND_OP_EQ      = 1
COND_OP_NE      = 2
COND_OP_LT      = 3
COND_OP_LE      = 4
COND_OP_GT      = 5
COND_OP_GE      = 6

MAX_BREAKPOINTS = 64
MAX_HW_SLOTS    = 4
// Linux PID_MAX_LIMIT on 64-bit hosts.
LINUX_TID_LIMIT = 4194304
MAX_RANGE_FDS   = 128

struct RangeFdEntry
    bp_id: u32                  // +0  BpEntry.id (0 = free)
    tid:   i32                  // +4  Linux TID
    fd:    i32                  // +8  perf_event_open fd
    _pad0: u32                  // +12
end
assert RangeFdEntry.SIZE == 16

THREAD_FREE     = 0
THREAD_STOPPED  = 1
THREAD_RUNNING  = 2
THREAD_NEW      = 3             // stopped child awaiting parent event
THREAD_RELEASE  = 4             // separate group; restore inherited bytes on detach
THREAD_EVENT    = 5             // unreaped child event; retry before detach

struct ThreadEntry
    tid:           i32          // +0  Linux TID
    state:         u32          // +4  THREAD_*
    pending_sig:   u32          // +8  signal to deliver on resume
    stopped_bp:    u32          // +12 owned BP id saved across thread selection
    last_rip:      u64          // +16 last observed RIP
end
assert ThreadEntry.SIZE == 24

// Sparse caller-owned storage. Entries never move while wait handlers hold
// pointers. Only the initialized prefix is scanned; index slots are validated.
struct ThreadTable
    entries: u8[LINUX_TID_LIMIT * ThreadEntry.SIZE]
    by_tid:  u32[LINUX_TID_LIMIT]
end
assert ThreadTable.entries == 0

struct BpEntry
    id:        u32              // +0  (1..N; 0 = unused)
    kind:      u32              // +4  (BP_*)
    addr:      u64              // +8  target linear address
    orig_byte: u8               // +16 saved original byte (BP_SW)
    hw_slot:   u8               // +17 DR slot 0..3 (BP_HW_*)
    enabled:   u8               // +18 1=active, 0=temporarily disabled
    cond_kind: u8               // +19 COND_*
    hits:      u32              // +20 hit counter
    watch_len: u64              // +24 watchpoint length in bytes
    cond_reg:  u8               // +32 GP reg index 0..15
    cond_op:   u8               // +33 COND_OP_*
    _pad1:     u16              // +34
    perf_fd:   i32              // +36 perf_event fd for BP_PERF_RANGE (-1 if none)
    cond_imm:  u64              // +40 condition immediate (or rwatch shadow val)
    one_shot:  u8               // +48 tbreak/thbreak/once auto-delete or disable on first hit
    owner_type: u8              // +49 OWNER_* (hbreak vs watchpoint vs break/tracepoint)
    is_tracepoint: u8           // +50 1=non-stopping by default
    log_fmt:   u8               // +51 LOG_FMT_* (0=inherit global)
    stop_after_n: u32           // +52 stop once hit count reaches N (0=unlimited)
    action_len: u16             // +56 byte length of action string in action_buf
    _pad2:     u16              // +58
    _pad3:     u32              // +60
    watch_prev: u64             // +64 previous watched value for old/new logging
    action_buf: u8[1024]        // +72 action list string (e.g. "log regs; continue")
    out_path:  u8[256]          // +1096 per-breakpoint output path (NUL-terminated, 0=global/stdout)
end
assert BpEntry.SIZE == 1352
assert BpEntry.addr == 8
assert BpEntry.orig_byte == 16
assert BpEntry.hits == 20
assert BpEntry.watch_len == 24
assert BpEntry.perf_fd == 36
assert BpEntry.cond_imm == 40
assert BpEntry.one_shot == 48
assert BpEntry.owner_type == 49
assert BpEntry.is_tracepoint == 50
assert BpEntry.log_fmt == 51
assert BpEntry.stop_after_n == 52
assert BpEntry.action_len == 56
assert BpEntry.watch_prev == 64
assert BpEntry.action_buf == 72
assert BpEntry.out_path == 1096

// ---- Effect Ledger ----
EFFECT_SW_BP_SET     = 1
EFFECT_SW_BP_RESTORE = 2
EFFECT_HW_BP_SET     = 3
EFFECT_HW_BP_CLEAR   = 4
EFFECT_RIP_REWIND    = 5
EFFECT_WATCH_SET     = 6
EFFECT_WATCH_CLEAR   = 7

MAX_EFFECTS = 256

struct EffectEntry
    seq:     u32                // +0  monotonic sequence number (1..N)
    kind:    u32                // +4  EFFECT_*
    addr:    u64                // +8  target address (or DR index)
    old_val: u64                // +16 previous value (byte or DR7/RIP)
    new_val: u64                // +24 written value (0xCC or DR7/RIP-1)
end
assert EffectEntry.SIZE == 32
assert EffectEntry.addr == 8
assert EffectEntry.old_val == 16
assert EffectEntry.new_val == 24

struct EffectLedger
    entries: u64                // +0  pointer to EffectEntry[cap]
    cap:     u32                // +8  maximum entries
    count:   u32                // +12 current stored entries
    total:   u32                // +16 total mutations recorded (even if cap reached)
    _pad0:   u32                // +20
end
assert EffectLedger.SIZE == 24

// ---- Symbol Table (--map) ----
MAX_SYMBOLS = 512

struct SymEntry
    addr:     u64               // +0  symbol virtual address
    name_ptr: u64               // +8  pointer into raw map buffer
    name_len: u32               // +16 byte length of full name (e.g. "mod.sym")
    bare_off: u32               // +20 offset of bare name after '.' (or 0)
end
assert SymEntry.SIZE == 24

struct SymTable
    entries: u64                // +0  pointer to SymEntry[cap]
    cap:     u32                // +8
    count:   u32                // +12
end
assert SymTable.SIZE == 16

// ---- Provenance Interface (--list / future .defogger) ----
MAX_PROV_ENTRIES = 2048

struct ProvEntry
    addr:     u64               // +0  instruction/data address
    file_ptr: u64               // +8  pointer to source file path span
    file_len: u32               // +16 byte length of file path
    line_num: u32               // +20 1-based source line number
    src_ptr:  u64               // +24 pointer to source line text span
    src_len:  u32               // +32 byte length of source line text
    _pad0:    u32               // +36
end
assert ProvEntry.SIZE == 40

struct ProvTable
    entries: u64                // +0  pointer to ProvEntry[cap]
    cap:     u32                // +8
    count:   u32                // +12
    kind:    u32                // +16 0=none, 1=listing, 2=defogger (future)
    _pad0:   u32                // +20
end
assert ProvTable.SIZE == 24

// ---- XSAVE Component Discovery (CPUID 0xD) ----
struct XstateLayout
    xcr0_supported: u64         // +0  CPUID(0xD,0) EDX:EAX
    xcr0_enabled:   u64         // +8  XGETBV(0)
    std_size:       u32         // +16 CPUID(0xD,0) EBX (standard size)
    max_size:       u32         // +20 CPUID(0xD,0) ECX (max size)
    ymm_off:        u32         // +24 component 2 offset (0 if absent)
    ymm_size:       u32         // +28 component 2 size
    opmask_off:     u32         // +32 component 5 offset (K0-K7)
    opmask_size:    u32         // +36 component 5 size
    zmm_hi256_off:  u32         // +40 component 6 offset (ZMM0-15 hi256)
    zmm_hi256_size: u32         // +44 component 6 size
    hi16_zmm_off:   u32         // +48 component 7 offset (ZMM16-31)
    hi16_zmm_size:  u32         // +52 component 7 size
    pkru_off:       u32         // +56 component 9 offset
    pkru_size:      u32         // +60 component 9 size
end
assert XstateLayout.SIZE == 64

// ---- Target Session Context ----
struct TargetCtx
    pid:             i32        // +0  active selected thread TID (0 if none)
    state:           u32        // +4  TARGET_*
    attached:        u32        // +8  1 if attached via SEIZE, 0 if launched
    stop_reason:     u32        // +12 STOP_*
    stop_sig:        u32        // +16 signal number (or exit code)
    pending_sig:     u32        // +20 signal to deliver on next resume (0 = suppress)
    stopped_sw_bp:   u32        // +24 BP id if stopped at owned SW BP (0 if none)
    stopped_hw_bp:   u32        // +28 BP/watch id if stopped at owned HW BP/watch (0 if none)
    last_rip:        u64        // +32 last observed RIP
    next_bp_id:      u32        // +40 monotonic BP ID counter
    tgid:            i32        // +44 thread-group leader PID
    dr7_shadow:      u64        // +48 current DR7 value managed by kdb
    bp_table:        u64        // +56 pointer to BpEntry[MAX_BREAKPOINTS]
    ledger:          u64        // +64 pointer to EffectLedger
    xlayout:         u64        // +72 pointer to XstateLayout
    envp:            u64        // +80 pointer to host envp for execve
    threads:         u64        // +88 pointer to ThreadTable
    sig_policy:      u64        // +96 pointer to u8[64] (0=pass, 1=nopass)
    dr_addrs:        u64[4]     // +104 shadow DR0..DR3 addresses for syncing new threads
    amd_bpext:       u32        // +136 1 if CPUID 0x80000001:ECX[26] bpext supported
    thread_cnt:      u32        // +140 number of live threads
    range_fds:       u64        // +144 pointer to RangeFdEntry[MAX_RANGE_FDS]
    kscript_eval_cb: u64        // +152 fn(bp_id=rdi, regs_ptr=rsi) -> rax (1=hit, 0=skip)
    compat32:        u32        // +160 1 if active thread is 32-bit/i386 compat (cs==0x23)
    thread_slots:    u32        // +164 initialized prefix of threads
    abi_mode:        u32        // +168 active calling-convention profile (ABI_*)
    cleanup_only:    u32        // +172 child or detach failure; no further resume
    profiler:        u64        // +176 optional ProfileHooks; zero in standalone drivers
    host_signal:     u32        // +184 deferred host shutdown; zero for standalone drivers
    _reserved:       u32
end
assert TargetCtx.SIZE == 192
assert TargetCtx.compat32 == 160
assert TargetCtx.abi_mode == 168

if_arch x86_64
    contract kscript_cond_cb
        callback
            inputs    rdi, rsi
            outputs   rax
            clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
            stack_max 1408
            stack_net 0
        end
    end

// Only the live application supplies a profiler. Exit receives the departing
// TID or zero when the address space has been detached or replaced.
struct ProfileHooks
	on_stop: ptr
	on_exit: ptr
end
PROFILE_STOP = 2
PROFILE_STOP_STACK = 5872
PROFILE_EXIT_STACK = 48
if_arch x86_64
	contract profile_stop_cb
		callback
		inputs rdi, rsi, rdx, rcx
		outputs rax
		clobbers abi.volatile_gp, flags
		stack_max PROFILE_STOP_STACK
		stack_net 0
	end
	contract profile_exit_cb
		callback
		inputs rdi, rsi
		outputs none
		clobbers abi.volatile_gp, flags
		stack_max PROFILE_EXIT_STACK
		stack_net 0
	end
end
