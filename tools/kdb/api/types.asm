// tools/kdb/api/types.asm — Layer 0: Core kdb records, IDs, and constants (0 bytes emitted)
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

// ---- Breakpoint Types ----
BP_FREE         = 0
BP_SW           = 1
BP_HW_EXEC      = 2

MAX_BREAKPOINTS = 64
MAX_HW_SLOTS    = 4

struct BpEntry
    id:        u32              // +0  (1..N; 0 = unused)
    kind:      u32              // +4  (BP_FREE, BP_SW, BP_HW_EXEC)
    addr:      u64              // +8  target linear address
    orig_byte: u8               // +16 saved original byte (BP_SW)
    hw_slot:   u8               // +17 DR slot 0..3 (BP_HW_EXEC)
    enabled:   u8               // +18 1=active, 0=temporarily disabled
    _pad0:     u8               // +19
    hits:      u32              // +20 hit counter
end
assert BpEntry.SIZE == 24
assert BpEntry.addr == 8
assert BpEntry.orig_byte == 16
assert BpEntry.hits == 20

// ---- Effect Ledger ----
EFFECT_SW_BP_SET     = 1
EFFECT_SW_BP_RESTORE = 2
EFFECT_HW_BP_SET     = 3
EFFECT_HW_BP_CLEAR   = 4
EFFECT_RIP_REWIND    = 5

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

// ---- Provenance Interface (--list / future .kdbg) ----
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
    kind:    u32                // +16 0=none, 1=listing, 2=kdbg (future)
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
    pid:             i32        // +0  active traced pid (0 if none)
    state:           u32        // +4  TARGET_*
    attached:        u32        // +8  1 if attached via SEIZE, 0 if launched
    stop_reason:     u32        // +12 STOP_*
    stop_sig:        u32        // +16 signal number (or exit code)
    pending_sig:     u32        // +20 signal to deliver on next resume (0 = suppress)
    stopped_sw_bp:   u32        // +24 BP id if stopped at owned SW BP (0 if none)
    stopped_hw_bp:   u32        // +28 BP id if stopped at owned HW BP (0 if none)
    last_rip:        u64        // +32 last observed RIP
    next_bp_id:      u32        // +40 monotonic BP ID counter
    _pad0:           u32        // +44
    dr7_shadow:      u64        // +48 current DR7 value managed by kdb
    bp_table:        u64        // +56 pointer to BpEntry[MAX_BREAKPOINTS]
    ledger:          u64        // +64 pointer to EffectLedger
    xlayout:         u64        // +72 pointer to XstateLayout
    envp:            u64        // +80 pointer to host envp for execve
end
assert TargetCtx.SIZE == 88
