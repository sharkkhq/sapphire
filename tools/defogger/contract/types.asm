// tools/defogger/contract/types.asm — Layer 0: Runtime Contract Engine Types & Constants
// Pure freestanding Kyogre assembly. Zero OS calls, 0 bytes emitted on import.

if_arch x86
    bits 64
end

// ---- Runtime Contract Status ----
CT_STATUS_OBSERVED_OK   = 0
CT_STATUS_VIOLATION     = 1
CT_STATUS_INCONCLUSIVE  = 2
CT_STATUS_NOT_OBSERVED  = 3

// ---- Violation Kinds ----
CT_VIOL_NONE              = 0
CT_VIOL_GP_CLOBBER        = 1
CT_VIOL_VEC_CLOBBER       = 2
CT_VIOL_FLAGS_CLOBBER     = 3
CT_VIOL_STACK_NET         = 4
CT_VIOL_STACK_MAX         = 5
CT_VIOL_CPU_TIER          = 6
CT_VIOL_NORETURN_RETURNED = 7
CT_VIOL_OUTPUT_UNDEF      = 8
CT_VIOL_FPCR_CLOBBER      = 9
CT_VIOL_FPSR_CLOBBER      = 10

// ---- Inconclusive Reasons ----
CT_INC_NONE                   = 0
CT_INC_UNWIND_LONGJMP         = 1
CT_INC_RECURSION_OVERFLOW     = 2
CT_INC_TARGET_SIGNAL          = 3
CT_INC_UNDEF_NO_DATAFLOW      = 4
CT_INC_STACK_MAX_LOWER_BOUND  = 5
CT_INC_TAIL_CALL_UNMATCHED    = 6

// ---- Evidence Quality Bitmask ----
CT_EVID_EXACT_TRACE       = 1 << 0
CT_EVID_ENTRY_EXIT        = 1 << 1
CT_EVID_POISON_LB         = 1 << 2
CT_EVID_DECODED_TIER      = 1 << 3
CT_EVID_DATAFLOW_OUT      = 1 << 4
CT_EVID_XSTATE_XMM        = 1 << 5
CT_EVID_XSTATE_YMM        = 1 << 6
CT_EVID_XSTATE_ZMM        = 1 << 7
CT_EVID_A64_SIMD          = 1 << 8
CT_EVID_A64_SVE           = 1 << 9
CT_EVID_A64_FP_FLAGS      = 1 << 10

// ---- Contract Flag Bits (matches sidecar.asm CT_FLAGS / docs/defogger/defogger-format.md) ----
CT_F_CLOB_FLAGS    = 1 << 0
CT_F_HAS_STACK_MAX = 1 << 1
CT_F_HAS_STACK_NET = 1 << 2
CT_F_NORETURN      = 1 << 3

// ---- Kyogre CPU Feature Tier Bits (matches src/kyogre.asm CPU_FEAT_*) ----
CPU_FEAT_ASIMD   = 1
CPU_FEAT_SSE2    = 2
CPU_FEAT_SSE41   = 4
CPU_FEAT_AVX     = 8
CPU_FEAT_AVX2    = 16
CPU_FEAT_FMA3    = 32
CPU_FEAT_SHANI   = 64
CPU_FEAT_SVE     = 128                  // AArch64 SVE (exceeds ASIMD baseline)
CPU_FEAT_SVE2    = 256                  // AArch64 SVE2
CPU_FEAT_SME     = 512                  // AArch64 SME / SME2
CPU_FEAT_A64_EXT = 1024                 // Other optional ARMv8.1+ extensions

// ---- RFLAGS / PSTATE / FP Flags Preserved Masks ----
RFLAGS_CONTRACT_MASK = 0x0CD5           // x86-64 OF|DF|SF|ZF|AF|PF|CF
A64_NZCV_MASK        = 0xF0000000       // AArch64 N|Z|C|V
A64_FPSR_MASK        = 0xF800009F       // AArch64 FPSR N|Z|C|V|QC|IDC|IXC|UFC|OFC|DZC|IOC
A64_FPCR_MASK        = 0xFFFFFFFF       // AArch64 FPCR (32-bit callee-saved control state)

// ---- Contract Target Architecture ----
CT_ARCH_X86_64       = 0
CT_ARCH_AARCH64      = 1

// ---- Vector Clobber Width Tags ----
VEC_W_XMM   = 128
VEC_W_YMM   = 256
VEC_W_ZMM   = 512
VEC_W_A64_D = 64                        // AArch64 callee-saved d8..d15 low 64 bits
VEC_W_A64_V = 129                       // AArch64 128-bit v0..v31
VEC_W_SVE_Z = 2048                      // AArch64 SVE z0..z31 upper lanes
VEC_W_SVE_P = 257                       // AArch64 SVE predicate p0..p15

// ---- Limits ----
CT_MAX_ACTIVATIONS = 64
CT_MAX_FINDINGS    = 256
CT_MAX_ENTRIES     = 128
CT_MAX_RET_BPS     = 64
CT_POISON_PATTERN  = 0xA55AA55AA55AA55A
CT_DEFAULT_POISON  = 4096

// ---- Compact Snapshot of XSTATE Vectors (2048 bytes) ----
// Layout:
//   +0..+255    : XMM0..15 (16 * 16 bytes)
//   +256..+511  : YMM0..15 hi128 (16 * 16 bytes)
//   +512..+1023 : ZMM0..15 hi256 (16 * 32 bytes)
//   +1024..+2047: ZMM16..31 full512 (16 * 64 bytes)
CT_VEC_XMM_OFF    = 0
CT_VEC_YMM_HI_OFF = 256
CT_VEC_ZMM_HI_OFF = 512
CT_VEC_ZMM16_OFF  = 1024
CT_VEC_SNAP_SIZE  = 2048

// AArch64 normalized vector/SVE layout inside the same 2048B entry_vec buffer:
//   +0..+511    : v0..v31 (32 * 16 bytes; low 128 bits of z0..z31 when SVE present)
//   +512..+1023 : p0..p15 (16 * 32 bytes; SVE predicates, up to 256 bits each)
//   +1024..+1279: z_hi_hash[0..31] (32 * 8 bytes; FNV-1a of z[i][16..vl-1])
//   +1280..+1535: z_hi_lo64[0..31] (32 * 8 bytes; z[i][16..23] for exact diff display)
CT_A64_V_OFF      = 0
CT_A64_P_OFF      = 512
CT_A64_Z_HASH_OFF = 1024
CT_A64_Z_HI64_OFF = 1280

// AArch64 FP/SIMD/SVE snapshot passed via EntryParams.xmm_raw_ptr / ExitParams.xmm_raw_ptr
struct A64FpSveSnap
    fpcr:   u32      // +0
    fpsr:   u32      // +4
    sve_vl: u32      // +8   SVE VL in bytes (16..256, 0 if no SVE)
    evid:   u32      // +12  CT_EVID_A64_* bitmask
    vec:    u8[2048] // +16..+2063  normalized A64 V/P/Z state
end
assert A64FpSveSnap.SIZE == 2064

// ---- Activation Record (2368 bytes) ----
struct ContractActivation
    id:                   u32   // +0   1-based activation ID
    active:               u32   // +4   1=live, 0=free
    contract_idx:         u32   // +8   index into DFGR CONTRACTS table
    sym_id:               u32   // +12  index into DFGR SYMBOLS table
    contract_ptr:         u64   // +16  pointer to DFGR Contract record
    entry_va:             u64   // +24  runtime VA of function entry
    ret_addr:             u64   // +32  expected return VA ([entry_rsp])
    entry_rsp:            u64   // +40  RSP at entry (pointing to ret_addr)
    entry_rflags:         u64   // +48  RFLAGS at entry
    min_rsp:              u64   // +56  lowest RSP observed during activation
    insn_count:           u64   // +64  executed instructions (exact trace mode)
    def_gp_mask:          u64   // +72  GP regs defined during activation (trace)
    def_vec_mask:         u64   // +80  vec regs defined during activation (trace)
    poison_base:          u64   // +88  base VA of live stack poison region
    poison_len:           u64   // +96  byte length of live stack poison region
    first_tier_viol_pc:   u64   // +104 first offending PC for CPU tier violation
    first_tier_viol_feat: u32   // +112 offending CPU_FEAT_* mask
    tier_viol_count:      u32   // +116 number of tier violations in activation
    tail_parent_id:       u32   // +120 parent activation ID if tail-called, else 0
    is_noreturn:          u32   // +124 1 if contract has CT_F_NORETURN
    has_xstate:           u32   // +128 1 if xstate snapshot valid
    vec_evid_flags:       u32   // +132 CT_EVID_XSTATE_* bits captured
    entry_xstate_bv:      u64   // +136 XSTATE_BV at entry
    poison_active:        u32   // +144 1 if stack poison was painted
    mode_exact:           u32   // +148 1 if offline exact trace, 0 if live entry/exit
    rec_depth:            u32   // +152 recursion depth for this contract_idx (within tid)
    tid:                  u32   // +156 owning thread ID (0 = single-threaded/default)
    entry_gp:             u8[256]  // +160..+415: x86-64 gp[0..15] (128B) or AArch64 x0..x30+sp (256B)
    entry_vec:            u8[2048] // +416..+2463: normalized XMM/YMM/ZMM or A64 V/P/Z state
    entry_fpcr:           u32      // +2464: AArch64 FPCR at entry
    entry_fpsr:           u32      // +2468: AArch64 FPSR at entry
    entry_sve_vl:         u32      // +2472: AArch64 SVE VL in bytes (16..256, 0 if no SVE)
    has_fp_flags:         u32      // +2476: 1 if entry_fpcr/entry_fpsr valid
    pad1:                 u8[16]   // +2480..+2495: align to 2496
end
assert ContractActivation.SIZE == 2496
assert ContractActivation.entry_gp == 160
assert ContractActivation.entry_vec == 416

// ---- Finding Record (96 bytes) ----
struct ContractFinding
    act_id:       u32   // +0
    sym_id:       u32   // +4
    contract_idx: u32   // +8
    status:       u32   // +12 CT_STATUS_*
    viol_kind:    u32   // +16 CT_VIOL_*
    inc_reason:   u32   // +20 CT_INC_*
    evid_flags:   u32   // +24 CT_EVID_*
    reg_id:       u32   // +28 GP (0..15) or VEC (0..31) index
    vec_width:    u32   // +32 128/256/512 for VEC clobber, else 0
    pad0:         u32   // +36
    pc:           u64   // +40 offending or exit PC (runtime VA)
    expected:     u64   // +48 expected value (or entry value / declared limit)
    actual:       u64   // +56 actual value (or exit value / observed depth)
    expected_hi:  u64   // +64 upper 64 bits (for vector diffs) or tier mask
    actual_hi:    u64   // +72 upper 64 bits (for vector diffs) or actual tier
    contract_ptr: u64   // +80 pointer to DFGR Contract record
    entry_va:     u64   // +88 activation entry VA
end
assert ContractFinding.SIZE == 96

// ---- Engine Options (32 bytes) ----
struct ContractOpts
    load_bias:    u64   // +0  runtime load bias added to DFGR addr
    poison_bytes: u64   // +8  live stack poison window (0 = disabled)
    mode_exact:   u32   // +16 1 = offline exact trace, 0 = live entry/exit
    filter_sym:   u32   // +20 DFGR sym_id filter, or 0xFFFFFFFF for all
    work_buf:     u64   // +24 caller-owned workspace (LiveWork* or ktr_buf)
end
assert ContractOpts.SIZE == 32

// ---- Engine Summary Stats (64 bytes) ----
struct ContractStats
    total_activations: u64 // +0
    completed_ok:      u64 // +8
    violations:        u64 // +16
    inconclusive:      u64 // +24
    tail_calls:        u64 // +32
    max_recursion:     u64 // +40
    unwinds:           u64 // +48
    findings_dropped:  u64 // +56
end
assert ContractStats.SIZE == 64

// ---- Engine State (136 bytes, caller-owned) ----
struct ContractEngine
    dfg_view:    u64   // +0   DefoggerView*
    acts_buf:     u64   // +8   ContractActivation[max_acts]
    max_acts:     u32   // +16
    active_cnt:   u32   // +20  number of currently active activations
    next_act_id:  u32   // +24  next 1-based activation ID
    max_finds:    u32   // +28
    finds_buf:    u64   // +32  ContractFinding[max_finds]
    finds_cnt:    u32   // +40
    mode_exact:   u32   // +44
    load_bias:    u64   // +48
    poison_bytes: u64   // +56
    stats:        u8[64] // +64..+127 ContractStats
    cur_tid:      u32   // +128 active stopping thread ID for per-thread stacks (0=single)
    arch:         u32   // +132 CT_ARCH_X86_64 or CT_ARCH_AARCH64
end
assert ContractEngine.SIZE == 136
assert ContractEngine.stats == 64

// ---- Register Snapshot for Offline Trace Interop (416 bytes) ----
// Matches KTR_CHUNK_REG_IMAGE payload written by tracer_x64.
// magic = "KX64" (0x3436584B)
KTR_REG_X64_MAGIC = 0x3436584B
struct KtrRegSnapX64
    magic:      u32     // +0   KTR_REG_X64_MAGIC
    flags:      u32     // +4   bit 0 = has_xmm
    rip:        u64     // +8
    rflags:     u64     // +16
    ret_addr:   u64     // +24  qword at [rsp] (top of stack / return address)
    gp:         u8[128] // +32..+159  16 * u64 (rax..r15 in x86 index 0..15)
    xmm:        u8[256] // +160..+415 16 * 16B (XMM0..15)
end
assert KtrRegSnapX64.SIZE == 416

// Matches KTR_CHUNK_REG_IMAGE payload written by tracer_a64 (diff/types.asm).
// magic = "KA64" (0x3436414B)
KTR_REG_A64_MAGIC = 0x3436414B
struct KtrRegSnapA64
    magic:      u32     // +0   KTR_REG_A64_MAGIC
    flags:      u32     // +4   reserved (0)
    pc:         u64     // +8
    sp:         u64     // +16
    cpsr:       u64     // +24
    x:          u8[248] // +32..+279  31 * u64 (x0..x30)
end
assert KtrRegSnapA64.SIZE == 280
