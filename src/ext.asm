// Scoped Assembly Extensions (Core + Stage 1 + Stage 2 + Stage 3)
// Implements scoped-assembly-extensions.md for x86-64 and AArch64.
// Strictly macro-like expansion into native instructions & private labels.

// ExtCtx struct layout
struct ExtCtx
    toks:      u64
    ntoks:     u64
    pos_ptr:   u64
    mod_idx:   u64
    scope_ptr: u64
    bits:      u64
    file:      u64
    aliases:   u64              // array of {name(0), reg(8)}, stride 16, max 256
    alias_len: u64
    marks:     u64              // u64 scope mark stack, max 128
    mark_len:  u64
    loops:     u64              // array of {break_sym(0), cont_sym(8)}, stride 16, max 128
    loop_len:  u64
    portable:  u64              // 1 inside `do portable ... end`
    in_native: u64              // 1 inside active native arm
    cur_w32:   u64              // 1 when current statement uses `:32` view
    cur_frame: u64              // ActiveFrame* inside portable `frame ... end`
    end_line:  u64              // line number of last consumed `end`
    at_abi:    u64              // 0 = active ST_ABI, else counterpart ABI for @alias dry-run
    al_mask:   u64              // 6-bit active-target reaching-writer mask + bit 6 = DEAD
    al_wname:  u64              // u64[6]: last writer alias name cstr per role bit
    al_wline:  u64              // u64[6]: last writer line per role bit
    al_loops:  u64              // loop alias-state stack, stride ALF_SIZE (128), max 128
    last_at:   u64              // alias cstr captured by ext_parse_port_at_reg
end
assert ExtCtx.SIZE == 192

EC_TOKS      = ExtCtx.toks
EC_NTOKS     = ExtCtx.ntoks
EC_POS_PTR   = ExtCtx.pos_ptr
EC_MOD       = ExtCtx.mod_idx
EC_SCOPE_PTR = ExtCtx.scope_ptr
EC_BITS      = ExtCtx.bits
EC_FILE      = ExtCtx.file
EC_ALIASES   = ExtCtx.aliases
EC_ALIAS_LEN = ExtCtx.alias_len
EC_MARKS     = ExtCtx.marks
EC_MARK_LEN  = ExtCtx.mark_len
EC_LOOPS     = ExtCtx.loops
EC_LOOP_LEN  = ExtCtx.loop_len
EC_PORTABLE  = ExtCtx.portable
EC_NATIVE    = ExtCtx.in_native
EC_W32       = ExtCtx.cur_w32
EC_FRAME     = ExtCtx.cur_frame
EC_END_LINE  = ExtCtx.end_line
EC_AT_ABI    = ExtCtx.at_abi
EC_AL_MASK   = ExtCtx.al_mask
EC_AL_WNAME  = ExtCtx.al_wname
EC_AL_WLINE  = ExtCtx.al_wline
EC_AL_LOOPS  = ExtCtx.al_loops
EC_LAST_AT   = ExtCtx.last_at
EC_SIZE      = ExtCtx.SIZE

// Loop alias-state frame (128 bytes)
ALF_BRK      = 0
ALF_CONT     = 8
ALF_FREADS   = 16
ALF_WRITTEN  = 24
ALF_FR_NAME  = 32               // u64[6]
ALF_FR_LINE  = 80               // u64[6]
ALF_SIZE     = 128

EXT_MAX_ALIASES = 256
EXT_MAX_DEPTH   = 128

// Portable profile mask: {aapcs64, sysv_x64}
EXT_PORT_MASK = (1 << kyogre.ABI_AAPCS64) | (1 << kyogre.ABI_SYSV_X64)

// PortCheck record (80 bytes): deferred portable operand check
PCHK_KIND   = 0
PCHK_MOD    = 8
PCHK_SCOPE  = 16
PCHK_FID    = 24
PCHK_EXPR   = 32
PCHK_SLOT   = 40
PCHK_AUX1   = 48
PCHK_AUX2   = 56
PCHK_LINE   = 64
PCHK_FILE   = 72
PCHK_SIZE   = 80

PCHK_K_ALU   = 0
PCHK_K_MOV   = 1
PCHK_K_LOG   = 2
PCHK_K_SHIFT = 3
PCHK_K_SMEM  = 4
PCHK_K_ASTK  = 5
PCHK_K_MDISP = 6

// ExpandNote record (40 bytes): --expand note for elided `:=`
EN_REG_IDX  = 0
EN_STMT_IDX = 8
EN_FILE     = 16
EN_LINE     = 24
EN_REG      = 32
EN_SIZE     = 40

// Guard struct layout
struct ExtGuard
    kind:    u64
    reg:     u64
    rhs_reg: u64                // 1 if rhs is reg, 0 if rhs is Expr*
    rhs_val: u64                // rhs reg num or Expr*
end
assert ExtGuard.SIZE == 32

EG_KIND    = ExtGuard.kind
EG_REG     = ExtGuard.reg
EG_RHS_REG = ExtGuard.rhs_reg
EG_RHS_VAL = ExtGuard.rhs_val
EG_SIZE    = ExtGuard.SIZE

// Guard kinds
enum GuardKind
    NZ                          // r ~= 0
    Z                           // r == 0
    FZ                          // flags.z
    FC                          // flags.c
    FN                          // flags.n
    FV                          // flags.v
    NFZ                         // ~flags.z
    NFC                         // ~flags.c
    NFN                         // ~flags.n
    NFV                         // ~flags.v
    CMP_EQ                      // a == rhs
    CMP_NE                      // a ~= rhs
    CMP_ULT                     // a <u rhs
    CMP_ULE                     // a <=u rhs
    CMP_UGT                     // a >u rhs
    CMP_UGE                     // a >=u rhs
    CMP_SLT                     // a <s rhs
    CMP_SLE                     // a <=s rhs
    CMP_SGT                     // a >s rhs
    CMP_SGE                     // a >=s rhs
end
assert GuardKind.COUNT == 20

GK_NZ      = GuardKind.NZ
GK_Z       = GuardKind.Z
GK_FZ      = GuardKind.FZ
GK_FC      = GuardKind.FC
GK_FN      = GuardKind.FN
GK_FV      = GuardKind.FV
GK_NFZ     = GuardKind.NFZ
GK_NFC     = GuardKind.NFC
GK_NFN     = GuardKind.NFN
GK_NFV     = GuardKind.NFV
GK_CMP_EQ  = GuardKind.CMP_EQ
GK_CMP_NE  = GuardKind.CMP_NE
GK_CMP_ULT = GuardKind.CMP_ULT
GK_CMP_ULE = GuardKind.CMP_ULE
GK_CMP_UGT = GuardKind.CMP_UGT
GK_CMP_UGE = GuardKind.CMP_UGE
GK_CMP_SLT = GuardKind.CMP_SLT
GK_CMP_SLE = GuardKind.CMP_SLE
GK_CMP_SGT = GuardKind.CMP_SGT
GK_CMP_SGE = GuardKind.CMP_SGE

// Block stop reasons / bitmasks
STOP_END    = 1
STOP_ELSEIF = 2
STOP_ELSE   = 4
STOP_UNTIL  = 8
STOP_WHEN   = 16

// Unified memory-access parameter/result record (64 bytes):
// used by ext_parse_mem_access, ext_emit_load, ext_emit_store, ext_xop_mem, ext_aop_mem
struct ExtMemArgs
    ctx:        u64
    reg:        u64             // dst (load) or src (store)
    base:       u64             // base reg num
    width:      u64             // 1/2/4/8 (or 0 for lea/addr_stack sz_hint)
    line:       u64
    off_expr:   u64             // Expr* or 0
    idx_reg:    u64             // index reg num or -1
    scale_sign: u64             // (is_signed << 8) | scale
end
assert ExtMemArgs.SIZE == 64

EMA_CTX        = ExtMemArgs.ctx
EMA_REG        = ExtMemArgs.reg
EMA_BASE       = ExtMemArgs.base
EMA_WIDTH      = ExtMemArgs.width
EMA_LINE       = ExtMemArgs.line
EMA_OFF_EXPR   = ExtMemArgs.off_expr
EMA_IDX_REG    = ExtMemArgs.idx_reg
EMA_SCALE_SIGN = ExtMemArgs.scale_sign
EMA_SIZE       = ExtMemArgs.SIZE

// Parameter record for ext_record_port_check (56 bytes)
struct PortCheckArgs
    ctx:  u64
    kind: u64
    expr: u64
    slot: u64
    aux1: u64
    aux2: u64
    line: u64
end
assert PortCheckArgs.SIZE == 56

PCA_CTX  = PortCheckArgs.ctx
PCA_KIND = PortCheckArgs.kind
PCA_EXPR = PortCheckArgs.expr
PCA_SLOT = PortCheckArgs.slot
PCA_AUX1 = PortCheckArgs.aux1
PCA_AUX2 = PortCheckArgs.aux2
PCA_LINE = PortCheckArgs.line
PCA_SIZE = PortCheckArgs.SIZE

// Parameter record for ext_record_match_arm (56 bytes)
struct RecordMatchArmArgs
    ctx:        u64
    line:       u64
    cmp_start:  u64
    body_start: u64
    body_end:   u64
    has_exit:   u64
    exit_idx:   u64
end
assert RecordMatchArmArgs.SIZE == 56

RMAA_CTX        = RecordMatchArmArgs.ctx
RMAA_LINE       = RecordMatchArmArgs.line
RMAA_CMP_START  = RecordMatchArmArgs.cmp_start
RMAA_BODY_START = RecordMatchArmArgs.body_start
RMAA_BODY_END   = RecordMatchArmArgs.body_end
RMAA_HAS_EXIT   = RecordMatchArmArgs.has_exit
RMAA_EXIT_IDX   = RecordMatchArmArgs.exit_idx
RMAA_SIZE       = RecordMatchArmArgs.SIZE

// Parameter record for parse_do_block (56 bytes)
struct ParseDoArgs
    toks:      u64
    ntoks:     u64
    pos_ptr:   u64
    mod_idx:   u64
    scope_ptr: u64
    bits:      u64
    file:      u64
end
assert ParseDoArgs.SIZE == 56

PDOA_TOKS      = ParseDoArgs.toks
PDOA_NTOKS     = ParseDoArgs.ntoks
PDOA_POS_PTR   = ParseDoArgs.pos_ptr
PDOA_MOD       = ParseDoArgs.mod_idx
PDOA_SCOPE_PTR = ParseDoArgs.scope_ptr
PDOA_BITS      = ParseDoArgs.bits
PDOA_FILE      = ParseDoArgs.file
PDOA_SIZE      = ParseDoArgs.SIZE

// ============================================================================
// Portable Contracts — Phase 1 (Helpers & Emitters)
// ============================================================================

contract ext_cur_tok
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract ext_peek_tok
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract ext_is_eol
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract ext_adv
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract ext_skip_eol
    inputs    abi.arg0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.t0, flags
    stack_max 96
    stack_net 0
end

contract ext_push_scope
    inputs    abi.arg0
    clobbers  abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract ext_pop_scope
    inputs    abi.arg0
    clobbers  abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract ext_push_loop
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg3, abi.arg4, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract ext_pop_loop
    inputs    abi.arg0
    clobbers  abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract ext_is_syntax_word
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 64
    stack_net 0
end

contract ext_parse_elig_reg
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract ext_other_port_abi
    inputs    state
    outputs   abi.ret0
    clobbers  abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract ext_a64_mem_disp_ok
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract ext_is_mech_kw
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 64
    stack_net 0
end

contract ext_find_alias
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

contract ext_resolve_reg
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

contract ext_is_guard_term
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract ext_compound_to_binop
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract ext_mem_width
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, flags
    stack_max 64
    stack_net 0
end

contract ext_extend_kind
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, flags
    stack_max 64
    stack_net 0
end

contract ext_xop_reg
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract ext_xop_mem
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract ext_xop_imm
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract ext_aop_reg
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract ext_aop_imm
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract ext_is_any_arch_reg
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

contract ext_is_portable_role
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract ext_check_w32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract ext_phys_reg_name
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract ext_buf_app
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract ext_parse_any_gp_reg
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract ext_fmt_phys_reg
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract ext_expect_eol
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end
contract ext_err
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end
contract ext_check_unmapped_pin
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 896
    stack_net 0
end
contract ext_bind_alias
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 640
    stack_net 0
end
contract ext_emit_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 512
    stack_net 0
end
contract ext_alloc_x86
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end
contract ext_alloc_a64
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end
contract ext_aop_mem
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end
contract ext_emit_mov_imm
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 640
    stack_net 0
end
contract ext_emit_copy
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 640
    stack_net 0
end
contract ext_emit_alu_rr
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 640
    stack_net 0
end
contract ext_emit_alu_re
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 640
    stack_net 0
end
contract ext_emit_alu_ri
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 768
    stack_net 0
end
contract ext_emit_unary
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 640
    stack_net 0
end
contract ext_emit_extend
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 640
    stack_net 0
end
contract ext_emit_load
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 640
    stack_net 0
end
contract ext_emit_store
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 640
    stack_net 0
end
contract ext_emit_jump_expr
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 640
    stack_net 0
end
contract ext_emit_jump_priv
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 768
    stack_net 0
end
contract ext_emit_false_branch
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 768
    stack_net 0
end
contract ext_emit_direct_match_br
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 768
    stack_net 0
end
contract ext_new_priv
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 384
    stack_net 0
end
contract ext_place_priv
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 512
    stack_net 0
end
contract ext_record_port_check
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end
contract ext_parse_guard
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_let
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 768
    stack_net 0
end
contract ext_parse_mem_access
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_store
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_binop_rhs
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_record_expand_note
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end
contract ext_emit_one_note
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 384
    stack_net 0
end
contract ext_flush_notes_at
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 512
    stack_net 0
end
contract write_expand_with_notes_to
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract write_expand_with_notes
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_elide_copy
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 1024
    stack_net 0
end
contract ext_parse_compound
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_assign
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_label_target
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 512
    stack_net 0
end
contract ext_parse_invoke
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 768
    stack_net 0
end
contract ext_parse_goto
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 768
    stack_net 0
end
contract ext_snapshot_aliases
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end
contract ext_record_match_arm
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end
contract ext_parse_assert_distinct
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 1024
    stack_net 0
end
contract validate_port_checks
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_resolve_at_line
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 1024
    stack_net 0
end
contract ext_parse_if
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_while
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_repeat
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_match
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_block
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract parse_do_block
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_emit_ret
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 640
    stack_net 0
end
contract ext_parse_port_movi
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_eval_native_arm_mask
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_dry_run_native_line
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_native_arm
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_port_frame
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_port_at_reg
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 512
    stack_net 0
end
contract ext_parse_port_addr_near
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_port_addr_stack
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract ext_parse_port_tail_invoke
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 768
    stack_net 0
end
contract ext_parse_port_invoke_ind
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 768
    stack_net 0
end
contract ext_al_role_bit
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end
contract ext_al_record
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end
contract ext_al_read
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 512
    stack_net 0
end
contract ext_al_write
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end
contract ext_al_copy
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 640
    stack_net 0
end
contract ext_al_clear
    inputs    abi.arg0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract ext_al_join
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
contract ext_al_loop_push
    inputs    abi.arg0
    clobbers  abi.arg1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract ext_al_loop_check_back
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 384
    stack_net 0
end

align 4
// ---- Small Helpers ----

// cur_tok(a0=ctx) -> r0=Tok* (or 0 if at/past end)
ext_cur_tok:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0
        a1 = mem64[a0 + EC_POS_PTR]
        a1 = mem64[a1]
        a2 = mem64[a0 + EC_NTOKS]
        if a1 >=s a2 then
            r0 = 0
            ret
        end
        a0 = mem64[a0 + EC_TOKS]
        tail_invoke lexer.tok_ptr
    end

// peek_tok(a0=ctx, a1=delta) -> r0=Tok* (or 0)
ext_peek_tok:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0
        a2 = mem64[a0 + EC_POS_PTR]
        a2 = mem64[a2]
        a1 += a2
        a2 = mem64[a0 + EC_NTOKS]
        if a1 >=s a2 then
            r0 = 0
            ret
        end
        a0 = mem64[a0 + EC_TOKS]
        tail_invoke lexer.tok_ptr
    end

// is_eol_tok(a0=Tok*) -> r0=1 if NULL/NEWLINE/EOF else 0
ext_is_eol:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        if a0 == 0 then
            r0 = 1
            ret
        end
        a1 = mem64[a0 + kyogre.TK_KIND]
        if a1 == kyogre.TOK_NEWLINE then
            r0 = 1
            ret
        end
        if a1 == kyogre.TOK_EOF then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// advance(a0=ctx, a1=n)
ext_adv:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        a2 = mem64[a0 + EC_POS_PTR]
        a3 = mem64[a2]
        a3 += a1
        mem64[a2] = a3
        ret
    end

// skip_eol(a0=ctx)
ext_skip_eol:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        a2 = mem64[a0 + EC_POS_PTR]
        a1 = mem64[a0 + EC_NTOKS]
        a0 = mem64[a0 + EC_TOKS]
        tail_invoke core.skip_eol
    end

// expect_eol(a0=ctx)
ext_expect_eol:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        a3 = mem64[a0 + EC_FILE]
        a2 = mem64[a0 + EC_POS_PTR]
        a1 = mem64[a0 + EC_NTOKS]
        a0 = mem64[a0 + EC_TOKS]
        tail_invoke core.expect_eol
    end

// err(a0=ctx, a1=line, a2=msg)
ext_err:
    do
        let a0 @ abi.arg0
        a0 = mem64[a0 + EC_FILE]
        tail_invoke sys.diag_err
    end

// push_scope(a0=ctx)
ext_push_scope:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        a1 = mem64[a0 + EC_MARK_LEN]
        if a1 <s EXT_MAX_DEPTH then
            a2 = mem64[a0 + EC_MARKS]
            a3 = mem64[a0 + EC_ALIAS_LEN]
            mem64[a2 + a1 * 8] = a3
            a1 += 1
            mem64[a0 + EC_MARK_LEN] = a1
        end
        ret
    end

// pop_scope(a0=ctx)
ext_pop_scope:
    do
        let a0 @ abi.arg0, n @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        n = mem64[a0 + EC_MARK_LEN]
        if n ~= 0 then
            n -= 1
            mem64[a0 + EC_MARK_LEN] = n
            a2 = mem64[a0 + EC_MARKS]
            a3 = mem64[a2 + n * 8]
            mem64[a0 + EC_ALIAS_LEN] = a3
        end
        ret
    end

// push_loop(a0=ctx, a1=break_sym, a2=cont_sym)
ext_push_loop:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, t0 @ abi.t0
        a3 = mem64[a0 + EC_LOOP_LEN]
        if a3 <s EXT_MAX_DEPTH then
            a4 = mem64[a0 + EC_LOOPS]
            t0 = a3
            t0 <<= 4
            a4 += t0
            mem64[a4] = a1
            mem64[a4 + 8] = a2
            a3 += 1
            mem64[a0 + EC_LOOP_LEN] = a3
        end
        ret
    end

// pop_loop(a0=ctx)
ext_pop_loop:
    do
        let a0 @ abi.arg0, n @ abi.arg3
        n = mem64[a0 + EC_LOOP_LEN]
        if n ~= 0 then
            n -= 1
            mem64[a0 + EC_LOOP_LEN] = n
        end
        ret
    end

// ---- Syntax Word, Register, and Alias Helpers ----

// is_syntax_word(a0=name) -> r0=1/0 (case-sensitive)
ext_is_syntax_word:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let name @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            name = a0
            addr.near @tbl, ext_sw_tbl
            a1 = mem64[tbl]
            if a1 ~= 0 then
                repeat
                    a0 = name
                    invoke sys.streq
                    if r0 ~= 0 then
                        r0 = 1
                        goto .ret
                    end
                    tbl += 8
                    a1 = mem64[tbl]
                until a1 == 0
            end
            r0 = 0
        .ret:
        end
        ret
    end

// parse_eligible_reg(a0=name) -> r0=reg_num (0..15 / 0..30) or -1
ext_parse_elig_reg:
    do
        let a0 @ abi.arg0, t0 @ abi.t0
        let r0 @ abi.ret0, r1 @ abi.ret1
        frame save abi.lr, align 16
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                invoke x86_enc.parse_reg
                if r0 == x86_enc.XR_GP64 then
                    if r1 ~= 4 then
                        r0 = r1
                        goto .ret
                    end
                end
            else
                invoke a64_enc.parse_reg
                if r0 == a64_enc.RCLS_X then
                    if r1 ~= 31 then
                        r0 = r1
                        goto .ret
                    end
                end
            end
            r0 = -1
        .ret:
        end
        ret
    end

// ext_other_port_abi() -> r0 = counterpart portable ABI (sysv_x64 <-> aapcs64/darwin_a64)
ext_other_port_abi:
    do
        let t0 @ abi.t0, r0 @ abi.ret0
        t0 = mem64[state + kyogre.ST_ABI]
        if t0 == kyogre.ABI_AAPCS64 then
            r0 = kyogre.ABI_SYSV_X64
        elseif t0 == kyogre.ABI_DARWIN_A64 then
            r0 = kyogre.ABI_SYSV_X64
        else
            r0 = kyogre.ABI_AAPCS64
        end
        ret
    end

// ext_a64_mem_disp_ok(a0=lo, a1=hi, a2=access_bytes(1|2|4|8)) -> r0=1 if fits x64 disp32 AND A64 ldr/ldur
ext_a64_mem_disp_ok:
    do
        let lo @ abi.arg0, hi @ abi.arg1, ab @ abi.arg2
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        if hi == 0 then
            if lo <s 0 then
                r0 = 0
                ret
            end
        else
            t0 = -1
            if hi ~= t0 then
                r0 = 0
                ret
            end
            if lo >=s 0 then
                r0 = 0
                ret
            end
        end
        t0 = sext32(lo)
        if t0 ~= lo then
            r0 = 0
            ret
        end
        t0 = -256
        if lo >=s t0 then
            if lo <=s 255 then
                r0 = 1
                ret
            end
        end
        if lo <s 0 then
            r0 = 0
            ret
        end
        t0 = ab
        t0 -= 1
        t1 = lo
        t1 &= t0
        if t1 ~= 0 then
            r0 = 0
            ret
        end
        t1 = 4095
        t1 *= ab
        if lo <=u t1 then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// ext_is_mech_kw(a0=kw) -> r0=1 if movi/addr/ldsym/sys_trap else 0
ext_is_mech_kw:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let kw @ abi.s0
        frame save abi.lr, abi.s0, align 16
            kw = a0
            addr.near @a1, ext_kw_movi
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .yes
            end
            a0 = kw
            addr.near @a1, ext_kw_addr
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .yes
            end
            a0 = kw
            addr.near @a1, ext_kw_ldsym
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .yes
            end
            a0 = kw
            addr.near @a1, ext_kw_sys_trap
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .yes
            end
            r0 = 0
            goto .done
        .yes:
            r0 = 1
        .done:
        end
        ret
    end

// find_alias(a0=ctx, a1=name) -> r0=reg_num or -1, r1=reg_other or -1
ext_find_alias:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
        let ctx @ abi.s0, name @ abi.s1, idx @ abi.s2, aliases @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = a0
            name = a1
            idx = mem64[ctx + EC_ALIAS_LEN]
            aliases = mem64[ctx + EC_ALIASES]
            if idx ~= 0 then
                repeat
                    idx -= 1
                    t0 = idx
                    t0 <<= 5
                    t0 += aliases
                    a1 = mem64[t0]
                    a0 = name
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = idx
                        t0 <<= 5
                        t0 += aliases
                        r0 = mem64[t0 + 8]
                        r1 = mem64[t0 + 16]
                        goto .ret
                    end
                until idx == 0
            end
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                a0 = name
                invoke core_abi.pin_find
                if r0 ~= 0 then
                    idx = r0
                    a0 := r0
                    invoke core_abi.pin_active_reg
                    if r0 >=s 0 then
                        aliases = r0
                        invoke ext_other_port_abi
                        t0 = r0
                        t0 -= 1
                        t0 <<= 3
                        t0 += core_abi.PIN_REGS
                        t1 = mem64[idx + t0]
                        if t1 >=s 0 then
                            r0 = aliases
                            r1 = t1
                            goto .ret
                        end
                    end
                end
            end
            r0 = -1
            r1 = -1
        .ret:
        end
        ret
    end

// ---- Cross-Target `let` Alias Clobber Tracker (#42) ----
// Active-target 6-bit reaching-writer mask:
//   aapcs64: bit 0 = arg0(x0), bit 1 = ret0(x0), bit 2 = arg1(x1), bit 3 = ret1(x1)
//   sysv_x64: bit 4 = arg2(rdx), bit 5 = ret1(rdx)
//   bit 6 (64) = DEAD (current control-flow path terminated)

align 4
// ext_al_role_bit(a0=ctx, a1=name) -> r0=role_bit (0..5) or -1
ext_al_role_bit:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        frame save abi.lr, align 16
            t0 = mem64[a0 + EC_AL_WNAME]
            if t0 == 0 then
                r0 = -1
                goto .arb_ret
            end
            invoke ext_find_alias
            if r0 <s 0 then
                r0 = -1
                goto .arb_ret
            end
            if r1 <s 0 then
                r0 = -1
                goto .arb_ret
            end
            t0 = mem64[state + kyogre.ST_ABI]
            if t0 == kyogre.ABI_AAPCS64 then
                goto .arb_a64
            elseif t0 == kyogre.ABI_DARWIN_A64 then
            .arb_a64:
                if r0 == 0 then
                    if r1 == 7 then
                        r0 = 0
                        goto .arb_ret
                    elseif r1 == 0 then
                        r0 = 1
                        goto .arb_ret
                    end
                elseif r0 == 1 then
                    if r1 == 6 then
                        r0 = 2
                        goto .arb_ret
                    elseif r1 == 2 then
                        r0 = 3
                        goto .arb_ret
                    end
                end
            elseif t0 == kyogre.ABI_SYSV_X64 then
                if r0 == 2 then
                    if r1 == 2 then
                        r0 = 4
                        goto .arb_ret
                    elseif r1 == 1 then
                        r0 = 5
                        goto .arb_ret
                    end
                end
            end
            r0 = -1
        .arb_ret:
        end
        ret
    end

align 4
// ext_al_record(a0=ctx, a1=line, a2=rd_name, a3=wr_name, a4=wr_line, a5=slot)
ext_al_record:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let file @ abi.s0, line @ abi.s1, rdn @ abi.s2, wrn @ abi.s3, arr @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wline: u64, slot: u64, idx: u64, cnt: u64), align 16
            file = mem64[a0 + EC_FILE]
            line = a1
            rdn = a2
            wrn = a3
            mem64[stack + frame.wline] = a4
            mem64[stack + frame.slot] = a5
            if rdn == 0 then
                goto .alr_ret
            end
            if wrn == 0 then
                goto .alr_ret
            end
            arr = mem64[state + kyogre.ST_AL_CLOBS]
            if arr == 0 then
                movi @a0, 1024 * kyogre.ALC_SIZE
                invoke sys.alloc
                arr = r0
                mem64[state + kyogre.ST_AL_CLOBS] = arr
            end
            t0 = mem64[state + kyogre.ST_AL_CLOB_LEN]
            mem64[stack + frame.cnt] = t0
            // Deduplicate identical (file, line, rd_name, slot)
            t0 = 0
            mem64[stack + frame.idx] = t0
            while t0 >=s 0 do
                t1 = mem64[stack + frame.cnt]
                if t0 >=s t1 then
                    break
                end
                a0 = kyogre.ALC_SIZE
                a0 *= t0
                a0 += arr
                t1 = mem64[a0 + kyogre.ALC_LINE]
                if t1 == line then
                    t1 = mem64[a0 + kyogre.ALC_SLOT]
                    a1 = mem64[stack + frame.slot]
                    if t1 == a1 then
                        a1 = mem64[a0 + kyogre.ALC_FILE]
                        if a1 == file then
                            a0 = mem64[a0 + kyogre.ALC_RD]
                            a1 = rdn
                            invoke sys.streq
                            if r0 ~= 0 then
                                goto .alr_ret
                            end
                        end
                    end
                end
                t0 = mem64[stack + frame.idx]
                t0 += 1
                mem64[stack + frame.idx] = t0
            end
            t0 = mem64[stack + frame.cnt]
            movi @t1, 1024
            if t0 >=s t1 then
                goto .alr_ret
            end
            a0 = kyogre.ALC_SIZE
            a0 *= t0
            a0 += arr
            mem64[a0 + kyogre.ALC_FILE] = file
            mem64[a0 + kyogre.ALC_LINE] = line
            mem64[a0 + kyogre.ALC_RD] = rdn
            mem64[a0 + kyogre.ALC_WR] = wrn
            t1 = mem64[stack + frame.wline]
            mem64[a0 + kyogre.ALC_WLINE] = t1
            t1 = mem64[stack + frame.slot]
            mem64[a0 + kyogre.ALC_SLOT] = t1
            t0 += 1
            mem64[state + kyogre.ST_AL_CLOB_LEN] = t0
        .alr_ret:
        end
        ret
    end

align 4
// ext_al_read(a0=ctx, a1=name, a2=line)
ext_al_read:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, name @ abi.s1, line @ abi.s2, b @ abi.s3, ob @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ctx = a0
            name = a1
            line = a2
            t0 = mem64[ctx + EC_AL_WNAME]
            if t0 == 0 then
                goto .ard_ret
            end
            t0 = mem64[ctx + EC_AL_MASK]
            t0 &= 64
            if t0 ~= 0 then
                goto .ard_ret
            end
            a0 = ctx
            a1 = name
            invoke ext_al_role_bit
            if r0 <s 0 then
                goto .ard_ret
            end
            b = r0
            ob = b
            ob ~= 1                         // conflicting role bit
            t0 = mem64[ctx + EC_AL_MASK]
            t1 = 1
            if_arch aarch64
                lsl @t1, @t1, @ob
            elseif_arch x86
                mov rcx, @ob
                shl @t1, cl
            end
            t0 &= t1
            if t0 ~= 0 then
                a0 = ctx
                a1 = line
                a2 = name
                t0 = mem64[ctx + EC_AL_WNAME]
                a3 = mem64[t0 + ob * 8]
                t0 = mem64[ctx + EC_AL_WLINE]
                a4 = mem64[t0 + ob * 8]
                a5 = b
                a5 >>= 1
                invoke ext_al_record
            end
            // Record first-read in active loop frame if this slot has not been written yet in loop
            t0 = mem64[ctx + EC_LOOP_LEN]
            if t0 >s 0 then
                t0 -= 1
                t0 <<= 7
                a0 = mem64[ctx + EC_AL_LOOPS]
                a0 += t0
                t1 = b
                t1 &= ~1
                a1 = 3
                if_arch aarch64
                    lsl @a1, @a1, @t1
                elseif_arch x86
                    mov rcx, @t1
                    shl @a1, cl
                end
                t0 = mem64[a0 + ALF_WRITTEN]
                t0 &= a1
                if t0 == 0 then
                    a1 = 1
                    if_arch aarch64
                        lsl @a1, @a1, @b
                    elseif_arch x86
                        mov rcx, @b
                        shl @a1, cl
                    end
                    t0 = mem64[a0 + ALF_FREADS]
                    t1 = t0
                    t1 &= a1
                    if t1 == 0 then
                        t0 |= a1
                        mem64[a0 + ALF_FREADS] = t0
                        a1 = a0
                        a1 += ALF_FR_NAME
                        mem64[a1 + b * 8] = name
                        a1 = a0
                        a1 += ALF_FR_LINE
                        mem64[a1 + b * 8] = line
                    end
                end
            end
        .ard_ret:
        end
        ret
    end

align 4
// ext_al_write(a0=ctx, a1=name, a2=line)
ext_al_write:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, name @ abi.s1, line @ abi.s2, b @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = a0
            name = a1
            line = a2
            t0 = mem64[ctx + EC_AL_WNAME]
            if t0 == 0 then
                goto .awr_ret
            end
            t0 = mem64[ctx + EC_AL_MASK]
            t0 &= 64
            if t0 ~= 0 then
                goto .awr_ret
            end
            a0 = ctx
            a1 = name
            invoke ext_al_role_bit
            if r0 <s 0 then
                goto .awr_ret
            end
            b = r0
            // Clear 2-bit slot `3 << (b & ~1)` and set `1 << b`
            t1 = b
            t1 &= ~1
            a0 = 3
            a1 = 1
            if_arch aarch64
                lsl @a0, @a0, @t1
                lsl @a1, @a1, @b
            elseif_arch x86
                mov rcx, @t1
                shl @a0, cl
                mov rcx, @b
                shl @a1, cl
            end
            a2 = a0
            a0 = ~a0
            t0 = mem64[ctx + EC_AL_MASK]
            t0 &= a0
            t0 |= a1
            mem64[ctx + EC_AL_MASK] = t0
            t0 = mem64[ctx + EC_AL_WNAME]
            mem64[t0 + b * 8] = name
            t0 = mem64[ctx + EC_AL_WLINE]
            mem64[t0 + b * 8] = line
            // Mark slot as written in active loop frame
            t0 = mem64[ctx + EC_LOOP_LEN]
            if t0 >s 0 then
                t0 -= 1
                t0 <<= 7
                a3 = mem64[ctx + EC_AL_LOOPS]
                a3 += t0
                t0 = mem64[a3 + ALF_WRITTEN]
                t0 |= a2
                mem64[a3 + ALF_WRITTEN] = t0
            end
        .awr_ret:
        end
        ret
    end

align 4
// ext_al_copy(a0=ctx, a1=dst_name, a2=src_name, a3=line)
// Handles `d := s` and `d = s`: reads src first, then for 64-bit same-reg handoffs clears the slot (shared value).
ext_al_copy:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, dname @ abi.s1, sname @ abi.s2, line @ abi.s3, bd @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ctx = a0
            dname = a1
            sname = a2
            line = a3
            t0 = mem64[ctx + EC_AL_WNAME]
            if t0 == 0 then
                goto .acp_ret
            end
            // Always check source read first
            a0 = ctx
            a1 = sname
            a2 = line
            invoke ext_al_read
            t0 = mem64[ctx + EC_W32]
            if t0 ~= 0 then
                a0 = ctx
                a1 = dname
                a2 = line
                invoke ext_al_write
                goto .acp_ret
            end
            a0 = ctx
            a1 = dname
            invoke ext_al_role_bit
            bd = r0
            a0 = ctx
            a1 = sname
            invoke ext_al_role_bit
            if bd >=s 0 then
                if r0 >=s 0 then
                    t0 = bd
                    t0 ~= 1
                    if t0 == r0 then
                        // Same physical register 64-bit handoff -> shared identical value (clear slot)
                        t1 = bd
                        t1 &= ~1
                        a0 = 3
                        if_arch aarch64
                            lsl @a0, @a0, @t1
                        elseif_arch x86
                            mov rcx, @t1
                            shl @a0, cl
                        end
                        a1 = a0
                        a0 = ~a0
                        t0 = mem64[ctx + EC_AL_MASK]
                        t0 &= a0
                        mem64[ctx + EC_AL_MASK] = t0
                        t0 = mem64[ctx + EC_LOOP_LEN]
                        if t0 >s 0 then
                            t0 -= 1
                            t0 <<= 7
                            a2 = mem64[ctx + EC_AL_LOOPS]
                            a2 += t0
                            t0 = mem64[a2 + ALF_WRITTEN]
                            t0 |= a1
                            mem64[a2 + ALF_WRITTEN] = t0
                        end
                        goto .acp_ret
                    end
                end
            end
            a0 = ctx
            a1 = dname
            a2 = line
            invoke ext_al_write
        .acp_ret:
        end
        ret
    end

align 4
// ext_al_clear(a0=ctx) — clears all tracked writers (invoke, user label, native arm)
ext_al_clear:
    do
        let ctx @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
        t0 = mem64[ctx + EC_AL_WNAME]
        if t0 == 0 then
            ret
        end
        t0 = 0
        mem64[ctx + EC_AL_MASK] = t0
        t0 = mem64[ctx + EC_LOOP_LEN]
        if t0 >s 0 then
            t0 -= 1
            t0 <<= 7
            t1 = mem64[ctx + EC_AL_LOOPS]
            t1 += t0
            t0 = 63
            mem64[t1 + ALF_WRITTEN] = t0
        end
        ret
    end

align 4
// ext_al_join(a0=m1, a1=m2) -> r0=joined mask (DEAD=64 is identity element)
ext_al_join:
    do
        let m1 @ abi.arg0, m2 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        t0 = m1
        t0 &= 64
        if t0 ~= 0 then
            r0 = m2
            ret
        end
        t0 = m2
        t0 &= 64
        if t0 ~= 0 then
            r0 := m1
            ret
        end
        r0 := m1
        r0 |= m2
        r0 &= 63
        ret
    end

align 4
// ext_al_loop_push(a0=ctx) — initializes loop alias frame at EC_LOOP_LEN - 1
ext_al_loop_push:
    do
        let ctx @ abi.arg0, lf @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
        t0 = mem64[ctx + EC_AL_WNAME]
        if t0 == 0 then
            ret
        end
        t0 = mem64[ctx + EC_LOOP_LEN]
        if t0 <=s 0 then
            ret
        end
        t0 -= 1
        t0 <<= 7
        lf = mem64[ctx + EC_AL_LOOPS]
        lf += t0
        t0 = 64
        mem64[lf + ALF_BRK] = t0
        mem64[lf + ALF_CONT] = t0
        t0 = 0
        mem64[lf + ALF_FREADS] = t0
        mem64[lf + ALF_WRITTEN] = t0
        ret
    end

align 4
// ext_al_loop_check_back(a0=ctx, a1=back_mask) — checks all first_reads of top loop against back_mask
ext_al_loop_check_back:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, bmask @ abi.s1, lf @ abi.s2, b @ abi.s3, ob @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ctx = a0
            bmask = a1
            t0 = mem64[ctx + EC_AL_WNAME]
            if t0 == 0 then
                goto .lcb_ret
            end
            t0 = bmask
            t0 &= 64
            if t0 ~= 0 then
                goto .lcb_ret
            end
            t0 = mem64[ctx + EC_LOOP_LEN]
            if t0 <=s 0 then
                goto .lcb_ret
            end
            t0 -= 1
            t0 <<= 7
            lf = mem64[ctx + EC_AL_LOOPS]
            lf += t0
            b = 0
            while b <s 6 do
                t1 = 1
                if_arch aarch64
                    lsl @t1, @t1, @b
                elseif_arch x86
                    mov rcx, @b
                    shl @t1, cl
                end
                t0 = mem64[lf + ALF_FREADS]
                t0 &= t1
                if t0 ~= 0 then
                    ob = b
                    ob ~= 1
                    t1 = 1
                    if_arch aarch64
                        lsl @t1, @t1, @ob
                    elseif_arch x86
                        mov rcx, @ob
                        shl @t1, cl
                    end
                    t0 = bmask
                    t0 &= t1
                    if t0 ~= 0 then
                        a0 = ctx
                        a1 = lf
                        a1 += ALF_FR_LINE
                        a1 = mem64[a1 + b * 8]
                        a2 = lf
                        a2 += ALF_FR_NAME
                        a2 = mem64[a2 + b * 8]
                        t0 = mem64[ctx + EC_AL_WNAME]
                        a3 = mem64[t0 + ob * 8]
                        t0 = mem64[ctx + EC_AL_WLINE]
                        a4 = mem64[t0 + ob * 8]
                        a5 = b
                        a5 >>= 1
                        invoke ext_al_record
                    end
                end
                b += 1
            end
        .lcb_ret:
        end
        ret
    end

// ext_check_unmapped_pin(a0=ctx, a1=name, a2=line) -> r0=1 if unmapped pin (error emitted), else 0
ext_check_unmapped_pin:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let ctx @ abi.s0, name @ abi.s1, line @ abi.s2, pdecl @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = a0
            name = a1
            line = a2
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                a0 = name
                invoke core_abi.pin_find
                if r0 ~= 0 then
                    pdecl = r0
                    a0 := r0
                    invoke core_abi.pin_active_reg
                    if r0 <s 0 then
                        a0 = mem64[ctx + EC_FILE]
                        a1 = line
                        a2 = name
                        invoke core_abi.err_pin_unmapped
                        r0 = 1
                        goto .ret
                    end
                    invoke ext_other_port_abi
                    a3 = r0
                    t0 = r0
                    t0 -= 1
                    t0 <<= 3
                    t0 += core_abi.PIN_REGS
                    t1 = mem64[pdecl + t0]
                    if t1 <s 0 then
                        a0 = mem64[ctx + EC_FILE]
                        a1 = line
                        a2 = name
                        invoke core_abi.err_pin_unmapped_for
                        r0 = 1
                        goto .ret
                    end
                end
            end
            r0 = 0
        .ret:
        end
        ret
    end

// resolve_reg(a0=ctx, a1=name) -> r0=reg_num or -1, r1=reg_other or -1
ext_resolve_reg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
        let ctx @ abi.s0, name @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            ctx = a0
            name = a1
            invoke ext_find_alias
            if r0 <s 0 then
                t0 = mem64[ctx + EC_PORTABLE]
                if t0 ~= 0 then
                    r0 = -1
                    r1 = -1
                else
                    a0 = name
                    invoke ext_parse_elig_reg
                    r1 = -1
                end
            end
        end
        ret
    end

// is_guard_term(a0=ctx, a1=delta) -> r0=1 if EOL/EOF/"then"/"do" else 0
ext_is_guard_term:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
        let tok @ abi.s0
        frame save abi.lr, abi.s0, align 16
            invoke ext_peek_tok
            if r0 == 0 then
                r0 = 1
                goto .ret
            end
            tok = r0
            t0 = mem64[tok + kyogre.TK_KIND]
            if t0 == kyogre.TOK_NEWLINE then
                r0 = 1
                goto .ret
            end
            if t0 == kyogre.TOK_EOF then
                r0 = 1
                goto .ret
            end
            if t0 == kyogre.TOK_IDENT then
                a0 = mem64[tok + kyogre.TK_TEXT]
                addr.near @a1, ext_kw_then
                invoke sys.streq
                if r0 ~= 0 then
                    r0 = 1
                    goto .ret
                end
                a0 = mem64[tok + kyogre.TK_TEXT]
                addr.near @a1, ext_kw_do
                invoke sys.streq
                if r0 ~= 0 then
                    r0 = 1
                    goto .ret
                end
            end
            r0 = 0
        .ret:
        end
        ret
    end

// compound_to_binop(a0=tok_kind) -> r0=binop tok_kind or 0
ext_compound_to_binop:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        if a0 == kyogre.TOK_PLUSEQ then
            r0 = kyogre.TOK_PLUS
        elseif a0 == kyogre.TOK_MINUSEQ then
            r0 = kyogre.TOK_MINUS
        elseif a0 == kyogre.TOK_STAREQ then
            r0 = kyogre.TOK_STAR
        elseif a0 == kyogre.TOK_AMPEQ then
            r0 = kyogre.TOK_AMP
        elseif a0 == kyogre.TOK_PIPEEQ then
            r0 = kyogre.TOK_PIPE
        elseif a0 == kyogre.TOK_NEQ then
            r0 = kyogre.TOK_TILDE
        elseif a0 == kyogre.TOK_CARETEQ then
            r0 = kyogre.TOK_TILDE
        elseif a0 == kyogre.TOK_SHLEQ then
            r0 = kyogre.TOK_SHL
        elseif a0 == kyogre.TOK_SHREQ then
            r0 = kyogre.TOK_SHR
        elseif a0 == kyogre.TOK_ASHREQ then
            r0 = kyogre.TOK_ASHREQ
        else
            r0 = 0
        end
        ret
    end

// bind_alias(a0=ctx, a1=name, a2=reg, a3=line, a4=reg_other) -> r0=ok
ext_bind_alias:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let ctx @ abi.s0, name @ abi.s1, reg @ abi.s2, line @ abi.s3, reg_o @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ctx = a0
            name = a1
            reg = a2
            line = a3
            reg_o = a4

            a0 = name
            invoke ext_is_syntax_word
            if r0 ~= 0 then
                goto .err_name
            end
            a0 = name
            invoke core.is_reserved
            if r0 ~= 0 then
                goto .err_name
            end
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                a0 = name
                invoke ext_is_any_arch_reg
                if r0 ~= 0 then
                    goto .err_name
                end
                a0 = name
                addr.near @a1, ext_kw_stack
                invoke sys.streq
                if r0 ~= 0 then
                    goto .err_name
                end
                a0 = name
                addr.near @a1, ext_kw_frame
                invoke sys.streq
                if r0 ~= 0 then
                    goto .err_name
                end
                a0 = name
                invoke core_abi.pin_find
                if r0 ~= 0 then
                    a0 = mem64[ctx + EC_FILE]
                    a1 = line
                    a2 = name
                    invoke core_abi.err_pin_alias_conflict
                    r0 = 0
                    goto .ret
                end
            end

            a0 = ctx
            a1 = name
            invoke ext_find_alias
            if r0 >=s 0 then
                a0 = ctx
                a1 = line
                addr.near @a2, ext_m_dup_alias
                invoke ext_err
                r0 = 0
                goto .ret
            end

            t0 = mem64[ctx + EC_ALIAS_LEN]
            if t0 >=s EXT_MAX_ALIASES then
                a0 = ctx
                a1 = line
                addr.near @a2, ext_m_max_alias
                invoke ext_err
                r0 = 0
                goto .ret
            end

            t1 = t0
            t1 <<= 5
            a2 = mem64[ctx + EC_ALIASES]
            a2 += t1
            mem64[a2] = name
            mem64[a2 + 8] = reg
            mem64[a2 + 16] = reg_o
            t0 += 1
            mem64[ctx + EC_ALIAS_LEN] = t0
            r0 = 1
            goto .ret

        .err_name:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_alias
            invoke ext_err
            r0 = 0
        .ret:
        end
        ret
    end

// parse_mem_width(a0=name) -> r0=1|2|4|8 or 0, r1=is_signed(0/1)
ext_mem_width:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let name @ abi.s0
        frame save abi.lr, abi.s0, align 16
            name = a0
            addr.near @a1, ext_kw_mem8
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 1
                r1 = 0
                goto .ret
            end
            a0 = name
            addr.near @a1, ext_kw_mem16
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 2
                r1 = 0
                goto .ret
            end
            a0 = name
            addr.near @a1, ext_kw_mem32
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 4
                r1 = 0
                goto .ret
            end
            a0 = name
            addr.near @a1, ext_kw_mem64
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 8
                r1 = 0
                goto .ret
            end
            a0 = name
            addr.near @a1, ext_kw_smem8
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 1
                r1 = 1
                goto .ret
            end
            a0 = name
            addr.near @a1, ext_kw_smem16
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 2
                r1 = 1
                goto .ret
            end
            a0 = name
            addr.near @a1, ext_kw_smem32
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 4
                r1 = 1
                goto .ret
            end
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

// ext_extend_kind(a0=str) -> r0=width(0/8/16/32), r1=is_signed(0/1)
ext_extend_kind:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let name @ abi.s0
        frame save abi.lr, abi.s0, align 16
            name = a0
            addr.near @a1, ext_kw_sext8
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 8
                r1 = 1
                goto .ret
            end
            a0 = name
            addr.near @a1, ext_kw_sext16
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 16
                r1 = 1
                goto .ret
            end
            a0 = name
            addr.near @a1, ext_kw_sext32
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 32
                r1 = 1
                goto .ret
            end
            a0 = name
            addr.near @a1, ext_kw_zext8
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 8
                r1 = 0
                goto .ret
            end
            a0 = name
            addr.near @a1, ext_kw_zext16
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 16
                r1 = 0
                goto .ret
            end
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

// ---- Low-level Instruction Emission Helpers ----

// emit_stmt_helper(a0=ctx, a1=insn_ptr, a2=line) -> r0=Stmt*
ext_emit_stmt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0
        a5 = a2
        a4 = mem64[a0 + EC_FILE]
        a3 = mem64[a0 + EC_BITS]
        a2 = mem64[a0 + EC_SCOPE_PTR]
        a2 = mem64[a2]
        t0 = mem64[a0 + EC_MOD]
        a0 = a1
        a1 = t0
        tail_invoke core.emit_insn_stmt
    end

// alloc_x86(a0=ctx, a1=mnem, a2=nops, a3=line) -> r0=X86Insn*
ext_alloc_x86:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, mnem @ abi.s1, nops @ abi.s2, line @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = a0
            mnem = a1
            nops = a2
            line = a3
            a0 = x86_enc.XI_SIZE
            invoke sys.alloc
            mem64[r0 + x86_enc.XI_MNEM] = mnem
            t0 = mem64[ctx + EC_FILE]
            mem64[r0 + x86_enc.XI_FILE] = t0
            mem64[r0 + x86_enc.XI_LINE] = line
            mem64[r0 + x86_enc.XI_NOPS] = nops
        end
        ret
    end

// alloc_a64(a0=ctx, a1=mnem, a2=nops, a3=line) -> r0=A64Insn*
ext_alloc_a64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, mnem @ abi.s1, nops @ abi.s2, line @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = a0
            mnem = a1
            nops = a2
            line = a3
            a0 = a64_enc.AI_SIZE
            invoke sys.alloc
            mem64[r0 + a64_enc.AI_MNEM] = mnem
            t0 = mem64[ctx + EC_FILE]
            mem64[r0 + a64_enc.AI_FILE] = t0
            mem64[r0 + a64_enc.AI_LINE] = line
            mem64[r0 + a64_enc.AI_NOPS] = nops
        end
        ret
    end

// Set X86Op at a0 to GP reg: a1=cls, a2=num, a3=line
ext_xop_reg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4
        a4 = x86_enc.XOP_REG
        mem64[a0 + x86_enc.XO_KIND] = a4
        mem64[a0 + x86_enc.XO_LINE] = a3
        mem64[a0 + x86_enc.XO_RCLS] = a1
        mem64[a0 + x86_enc.XO_RNUM] = a2
        ret
    end

// Set X86Op at a0 to [base64 + idx*scale + disp] mem from a1=ExtMemArgs*
ext_xop_mem:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        t0 = x86_enc.XOP_MEM
        mem64[a0 + x86_enc.XO_KIND] = t0
        t0 = mem64[a1 + EMA_LINE]
        mem64[a0 + x86_enc.XO_LINE] = t0
        t0 = mem64[a1 + EMA_WIDTH]
        mem64[a0 + x86_enc.XO_SZHINT] = t0
        t0 = -1
        mem64[a0 + x86_enc.XO_RCLS] = t0
        t0 = 0
        mem64[a0 + x86_enc.XO_RNUM] = t0
        t0 = x86_enc.XR_GP64
        mem64[a0 + x86_enc.XO_BASE_CLS] = t0
        t1 = mem64[a1 + EMA_BASE]
        mem64[a0 + x86_enc.XO_BASE_NUM] = t1
        a2 = mem64[a1 + EMA_IDX_REG]
        a3 = mem64[a1 + EMA_OFF_EXPR]
        if a2 >=s 0 then
            mem64[a0 + x86_enc.XO_IDX_CLS] = t0
            mem64[a0 + x86_enc.XO_IDX_NUM] = a2
            t1 = mem64[a1 + EMA_SCALE_SIGN]
            t1 &= 0xFF
            mem64[a0 + x86_enc.XO_SCALE] = t1
            mem64[a0 + x86_enc.XO_DISP] = a3
        else
            t1 = 1
            mem64[a0 + x86_enc.XO_SCALE] = t1
            mem64[a0 + x86_enc.XO_DISP] = a3
        end
        ret
    end

// Set X86Op at a0 to imm: a1=Expr*, a2=line
ext_xop_imm:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a4 @ abi.arg4
        a4 = x86_enc.XOP_IMM
        mem64[a0 + x86_enc.XO_KIND] = a4
        mem64[a0 + x86_enc.XO_LINE] = a2
        mem64[a0 + x86_enc.XO_BASE_CLS] = a1
        ret
    end

// Set A64Op at a0 to reg: a1=cls, a2=num, a3=line
ext_aop_reg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4
        a4 = a64_enc.AOP_REG
        mem64[a0 + a64_enc.AO_KIND] = a4
        mem64[a0 + a64_enc.AO_LINE] = a3
        mem64[a0 + a64_enc.AO_A] = a1
        mem64[a0 + a64_enc.AO_B] = a2
        ret
    end

// Set A64Op at a0 to [base, #off] or [base, idx, lsl #log2(scale)] from a1=ExtMemArgs*
ext_aop_mem:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, r0 @ abi.ret0
        let op @ abi.s0
        frame save abi.lr, abi.s0, align 16
            op = a0
            t0 = a64_enc.AOP_MEM
            mem64[op + a64_enc.AO_KIND] = t0
            a2 = mem64[a1 + EMA_LINE]
            mem64[op + a64_enc.AO_LINE] = a2
            t0 = 0
            mem64[op + a64_enc.AO_A] = t0
            t0 = mem64[a1 + EMA_BASE]
            mem64[op + a64_enc.AO_B] = t0
            a4 = mem64[a1 + EMA_IDX_REG]
            if a4 >=s 0 then
                t0 = a64_enc.AMEM_REG
                mem64[op + a64_enc.AO_A] = t0
                t0 = a64_enc.RCLS_X
                mem64[op + a64_enc.AO_C] = t0
                mem64[op + a64_enc.AO_D] = a4
                a5 = mem64[a1 + EMA_SCALE_SIGN]
                a5 &= 0xFF
                if a5 >s 1 then
                    t0 = a64_enc.AMOD_LSL
                    mem64[op + a64_enc.AO_F] = t0
                    a0 = 1
                    if a5 == 4 then
                        a0 = 2
                    elseif a5 == 8 then
                        a0 = 3
                    end
                    a3 = mem64[a1 + EMA_CTX]
                    a3 = mem64[a3 + EC_FILE]
                    a1 = 0
                    invoke expr.make_int
                    mem64[op + a64_enc.AO_G] = r0
                end
            else
                t0 = mem64[a1 + EMA_OFF_EXPR]
                mem64[op + a64_enc.AO_E] = t0
            end
        end
        ret
    end

// Set A64Op at a0 to imm: a1=Expr*, a2=line
ext_aop_imm:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a4 @ abi.arg4
        a4 = a64_enc.AOP_IMM
        mem64[a0 + a64_enc.AO_KIND] = a4
        mem64[a0 + a64_enc.AO_LINE] = a2
        mem64[a0 + a64_enc.AO_E] = a1
        ret
    end

// ---- Semantic Instruction Emitters (arch-dispatched) ----

// emit_mov_imm(a0=ctx, a1=dst, a2=expr_ptr, a3=line)
ext_emit_mov_imm:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, dst @ abi.s1, expr_p @ abi.s2, line @ abi.s3, insn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ctx = a0
            dst = a1
            expr_p = a2
            line = a3
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                addr.near @a1, ext_mn_mov
                a2 = 2
                a3 = line
                invoke ext_alloc_x86
                insn = r0
                a0 = insn
                a0 += x86_enc.XI_OPS
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = x86_enc.XR_GP32
                else
                    a1 = x86_enc.XR_GP64
                end
                a2 = dst
                a3 = line
                invoke ext_xop_reg
                a0 = insn
                a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                a1 = expr_p
                a2 = line
                invoke ext_xop_imm
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            else
                addr.near @a1, ext_mn_mov
                a2 = 2
                a3 = line
                invoke ext_alloc_a64
                insn = r0
                a0 = insn
                a0 += a64_enc.AI_OPS
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = a64_enc.RCLS_W
                else
                    a1 = a64_enc.RCLS_X
                end
                a2 = dst
                a3 = line
                invoke ext_aop_reg
                a0 = insn
                a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                a1 = expr_p
                a2 = line
                invoke ext_aop_imm
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            end
        end
        ret
    end

// emit_copy(a0=ctx, a1=dst, a2=src, a3=line)
ext_emit_copy:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, dst @ abi.s1, src @ abi.s2, line @ abi.s3, insn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ctx = a0
            dst = a1
            src = a2
            line = a3
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                addr.near @a1, ext_mn_mov
                a2 = 2
                a3 = line
                invoke ext_alloc_x86
                insn = r0
                a0 = insn
                a0 += x86_enc.XI_OPS
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = x86_enc.XR_GP32
                else
                    a1 = x86_enc.XR_GP64
                end
                a2 = dst
                a3 = line
                invoke ext_xop_reg
                a0 = insn
                a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = x86_enc.XR_GP32
                else
                    a1 = x86_enc.XR_GP64
                end
                a2 = src
                a3 = line
                invoke ext_xop_reg
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            else
                addr.near @a1, ext_mn_mov
                a2 = 2
                a3 = line
                invoke ext_alloc_a64
                insn = r0
                a0 = insn
                a0 += a64_enc.AI_OPS
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = a64_enc.RCLS_W
                else
                    a1 = a64_enc.RCLS_X
                end
                a2 = dst
                a3 = line
                invoke ext_aop_reg
                a0 = insn
                a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = a64_enc.RCLS_W
                else
                    a1 = a64_enc.RCLS_X
                end
                a2 = src
                a3 = line
                invoke ext_aop_reg
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            end
        end
        ret
    end

// emit_alu_rr(a0=ctx, a1=op_tok_kind, a2=dst, a3=src, a4=line)
// op_tok_kind: PLUS, MINUS, STAR, AMP, PIPE, TILDE(xor)
ext_emit_alu_rr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, op @ abi.s1, dst @ abi.s2, src @ abi.s3, line @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(insn: u64), align 16
            ctx = a0
            op = a1
            dst = a2
            src = a3
            line = a4
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                if op == kyogre.TOK_PLUS then
                    addr.near @a1, ext_mn_add
                elseif op == kyogre.TOK_MINUS then
                    addr.near @a1, ext_mn_sub
                elseif op == kyogre.TOK_STAR then
                    addr.near @a1, ext_mn_imul
                elseif op == kyogre.TOK_AMP then
                    addr.near @a1, ext_mn_and
                elseif op == kyogre.TOK_PIPE then
                    addr.near @a1, ext_mn_or
                else
                    addr.near @a1, ext_mn_xor
                end
                a0 = ctx
                a2 = 2
                a3 = line
                invoke ext_alloc_x86
                mem64[stack + frame.insn] = r0
                a0 := r0
                a0 += x86_enc.XI_OPS
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = x86_enc.XR_GP32
                else
                    a1 = x86_enc.XR_GP64
                end
                a2 = dst
                a3 = line
                invoke ext_xop_reg
                a0 = mem64[stack + frame.insn]
                a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = x86_enc.XR_GP32
                else
                    a1 = x86_enc.XR_GP64
                end
                a2 = src
                a3 = line
                invoke ext_xop_reg
                a0 = ctx
                a1 = mem64[stack + frame.insn]
                a2 = line
                invoke ext_emit_stmt
            else
                if op == kyogre.TOK_PLUS then
                    addr.near @a1, ext_mn_add
                elseif op == kyogre.TOK_MINUS then
                    addr.near @a1, ext_mn_sub
                elseif op == kyogre.TOK_STAR then
                    addr.near @a1, ext_mn_mul
                elseif op == kyogre.TOK_AMP then
                    addr.near @a1, ext_mn_and
                elseif op == kyogre.TOK_PIPE then
                    addr.near @a1, ext_mn_orr
                else
                    addr.near @a1, ext_mn_eor
                end
                a0 = ctx
                a2 = 3
                a3 = line
                invoke ext_alloc_a64
                mem64[stack + frame.insn] = r0
                a0 := r0
                a0 += a64_enc.AI_OPS
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = a64_enc.RCLS_W
                else
                    a1 = a64_enc.RCLS_X
                end
                a2 = dst
                a3 = line
                invoke ext_aop_reg
                a0 = mem64[stack + frame.insn]
                a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = a64_enc.RCLS_W
                else
                    a1 = a64_enc.RCLS_X
                end
                a2 = dst
                a3 = line
                invoke ext_aop_reg
                a0 = mem64[stack + frame.insn]
                a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = a64_enc.RCLS_W
                else
                    a1 = a64_enc.RCLS_X
                end
                a2 = src
                a3 = line
                invoke ext_aop_reg
                a0 = ctx
                a1 = mem64[stack + frame.insn]
                a2 = line
                invoke ext_emit_stmt
            end
        end
        ret
    end

// emit_alu_re(a0=ctx, a1=op_tok_kind, a2=dst, a3=imm_expr, a4=line) -> r0=imm_slot_ptr
ext_emit_alu_re:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, op @ abi.s1, dst @ abi.s2, imm_e @ abi.s3, line @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(insn: u64, slot: u64), align 16
            ctx = a0
            op = a1
            dst = a2
            imm_e = a3
            line = a4
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                if op == kyogre.TOK_PLUS then
                    addr.near @a1, ext_mn_add
                elseif op == kyogre.TOK_MINUS then
                    addr.near @a1, ext_mn_sub
                elseif op == kyogre.TOK_AMP then
                    addr.near @a1, ext_mn_and
                elseif op == kyogre.TOK_PIPE then
                    addr.near @a1, ext_mn_or
                elseif op == kyogre.TOK_TILDE then
                    addr.near @a1, ext_mn_xor
                elseif op == kyogre.TOK_SHL then
                    addr.near @a1, ext_mn_shl
                elseif op == kyogre.TOK_SHR then
                    addr.near @a1, ext_mn_shr
                else
                    addr.near @a1, ext_mn_sar
                end
                a0 = ctx
                a2 = 2
                a3 = line
                invoke ext_alloc_x86
                mem64[stack + frame.insn] = r0
                a0 := r0
                a0 += x86_enc.XI_OPS
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = x86_enc.XR_GP32
                else
                    a1 = x86_enc.XR_GP64
                end
                a2 = dst
                a3 = line
                invoke ext_xop_reg
                a0 = mem64[stack + frame.insn]
                a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                a1 = imm_e
                a2 = line
                invoke ext_xop_imm
                t0 = mem64[stack + frame.insn]
                t0 += x86_enc.XI_OPS + x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS
                mem64[stack + frame.slot] = t0
                a0 = ctx
                a1 = mem64[stack + frame.insn]
                a2 = line
                invoke ext_emit_stmt
                r0 = mem64[stack + frame.slot]
            else
                if op == kyogre.TOK_PLUS then
                    addr.near @a1, ext_mn_add
                elseif op == kyogre.TOK_MINUS then
                    addr.near @a1, ext_mn_sub
                elseif op == kyogre.TOK_AMP then
                    addr.near @a1, ext_mn_and
                elseif op == kyogre.TOK_PIPE then
                    addr.near @a1, ext_mn_orr
                elseif op == kyogre.TOK_TILDE then
                    addr.near @a1, ext_mn_eor
                elseif op == kyogre.TOK_SHL then
                    addr.near @a1, ext_mn_lsl
                elseif op == kyogre.TOK_SHR then
                    addr.near @a1, ext_mn_lsr
                else
                    addr.near @a1, ext_mn_asr
                end
                a0 = ctx
                a2 = 3
                a3 = line
                invoke ext_alloc_a64
                mem64[stack + frame.insn] = r0
                a0 := r0
                a0 += a64_enc.AI_OPS
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = a64_enc.RCLS_W
                else
                    a1 = a64_enc.RCLS_X
                end
                a2 = dst
                a3 = line
                invoke ext_aop_reg
                a0 = mem64[stack + frame.insn]
                a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = a64_enc.RCLS_W
                else
                    a1 = a64_enc.RCLS_X
                end
                a2 = dst
                a3 = line
                invoke ext_aop_reg
                a0 = mem64[stack + frame.insn]
                a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
                a1 = imm_e
                a2 = line
                invoke ext_aop_imm
                t0 = mem64[stack + frame.insn]
                t0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE + a64_enc.AO_E
                mem64[stack + frame.slot] = t0
                a0 = ctx
                a1 = mem64[stack + frame.insn]
                a2 = line
                invoke ext_emit_stmt
                r0 = mem64[stack + frame.slot]
            end
        end
        ret
    end

// emit_alu_ri(a0=ctx, a1=op_tok_kind, a2=dst, a3=imm_u64, a4=line) -> r0=imm_slot_ptr
ext_emit_alu_ri:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let ctx @ abi.s0, op @ abi.s1, dst @ abi.s2, imm @ abi.s3, line @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ctx = a0
            op = a1
            dst = a2
            imm = a3
            line = a4
            a0 = imm
            a1 = 0
            a2 = line
            a3 = mem64[ctx + EC_FILE]
            invoke expr.make_int
            a3 = r0
            a0 = ctx
            a1 = op
            a2 = dst
            a4 = line
            invoke ext_emit_alu_re
        end
        ret
    end

// ext_emit_unary(a0=ctx, a1=op_tok(MINUS|TILDE), a2=dst, a3=line)
ext_emit_unary:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, op @ abi.s1, dst @ abi.s2, line @ abi.s3, insn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ctx = a0
            op = a1
            dst = a2
            line = a3
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                if op == kyogre.TOK_MINUS then
                    addr.near @a1, ext_mn_neg
                else
                    addr.near @a1, ext_mn_not
                end
                a0 = ctx
                a2 = 1
                a3 = line
                invoke ext_alloc_x86
                insn = r0
                a0 = insn
                a0 += x86_enc.XI_OPS
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = x86_enc.XR_GP32
                else
                    a1 = x86_enc.XR_GP64
                end
                a2 = dst
                a3 = line
                invoke ext_xop_reg
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            else
                if op == kyogre.TOK_MINUS then
                    addr.near @a1, ext_mn_neg
                else
                    addr.near @a1, ext_mn_mvn
                end
                a0 = ctx
                a2 = 2
                a3 = line
                invoke ext_alloc_a64
                insn = r0
                a0 = insn
                a0 += a64_enc.AI_OPS
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = a64_enc.RCLS_W
                else
                    a1 = a64_enc.RCLS_X
                end
                a2 = dst
                a3 = line
                invoke ext_aop_reg
                a0 = insn
                a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    a1 = a64_enc.RCLS_W
                else
                    a1 = a64_enc.RCLS_X
                end
                a2 = dst
                a3 = line
                invoke ext_aop_reg
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            end
        end
        ret
    end

// ext_emit_extend(a0=ctx, a1=dst, a2=src, a3=width(8/16/32), a4=is_signed(0/1), a5=line)
ext_emit_extend:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, dst @ abi.s1, src @ abi.s2, width @ abi.s3, is_sgn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, insn: u64), align 16
            ctx = a0
            dst = a1
            src = a2
            width = a3
            is_sgn = a4
            mem64[stack + frame.line] = a5

            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                if is_sgn == 0 then
                    addr.near @a1, ext_mn_movzx
                elseif width == 32 then
                    addr.near @a1, ext_mn_movsxd
                else
                    addr.near @a1, ext_mn_movsx
                end
                a0 = ctx
                a2 = 2
                a3 = mem64[stack + frame.line]
                invoke ext_alloc_x86
                mem64[stack + frame.insn] = r0
                a1 = x86_enc.XR_GP32
                if is_sgn ~= 0 then
                    t0 = mem64[ctx + EC_W32]
                    if t0 == 0 then
                        a1 = x86_enc.XR_GP64
                    end
                end
                a0 = mem64[stack + frame.insn]
                a0 += x86_enc.XI_OPS
                a2 = dst
                a3 = mem64[stack + frame.line]
                invoke ext_xop_reg
                if width == 8 then
                    a1 = x86_enc.XR_GP8
                elseif width == 16 then
                    a1 = x86_enc.XR_GP16
                else
                    a1 = x86_enc.XR_GP32
                end
                a0 = mem64[stack + frame.insn]
                a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                a2 = src
                a3 = mem64[stack + frame.line]
                invoke ext_xop_reg
                a0 = ctx
                a1 = mem64[stack + frame.insn]
                a2 = mem64[stack + frame.line]
                invoke ext_emit_stmt
            else
                if is_sgn == 0 then
                    if width == 8 then
                        addr.near @a1, ext_mn_uxtb
                    else
                        addr.near @a1, ext_mn_uxth
                    end
                elseif width == 8 then
                    addr.near @a1, ext_mn_sxtb
                elseif width == 16 then
                    addr.near @a1, ext_mn_sxth
                else
                    addr.near @a1, ext_mn_sxtw
                end
                a0 = ctx
                a2 = 2
                a3 = mem64[stack + frame.line]
                invoke ext_alloc_a64
                mem64[stack + frame.insn] = r0
                a1 = a64_enc.RCLS_W
                if is_sgn ~= 0 then
                    t0 = mem64[ctx + EC_W32]
                    if t0 == 0 then
                        a1 = a64_enc.RCLS_X
                    end
                end
                a0 = mem64[stack + frame.insn]
                a0 += a64_enc.AI_OPS
                a2 = dst
                a3 = mem64[stack + frame.line]
                invoke ext_aop_reg
                a0 = mem64[stack + frame.insn]
                a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                a1 = a64_enc.RCLS_W
                a2 = src
                a3 = mem64[stack + frame.line]
                invoke ext_aop_reg
                a0 = ctx
                a1 = mem64[stack + frame.insn]
                a2 = mem64[stack + frame.line]
                invoke ext_emit_stmt
            end
        end
        ret
    end

// emit_load(a0=ExtMemArgs*)
ext_emit_load:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let ma @ abi.s0, ctx @ abi.s1, insn @ abi.s2, width @ abi.s3, sc_sgn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ma = a0
            ctx = mem64[ma + EMA_CTX]
            width = mem64[ma + EMA_WIDTH]
            sc_sgn = mem64[ma + EMA_SCALE_SIGN]
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                // x86-64: signed: w=1,2->movsx d64, w=4->movsxd d64; unsigned: w=1,2->movzx d32, w=4->mov d32, w=8->mov d64
                t1 = sc_sgn
                t1 &= 0x100
                if t1 ~= 0 then
                    if width == 4 then
                        addr.near @a1, ext_mn_movsxd
                    else
                        addr.near @a1, ext_mn_movsx
                    end
                elseif width <s 4 then
                    addr.near @a1, ext_mn_movzx
                else
                    addr.near @a1, ext_mn_mov
                end
                a0 = ctx
                a2 = 2
                a3 = mem64[ma + EMA_LINE]
                invoke ext_alloc_x86
                insn = r0
                a0 = insn
                a0 += x86_enc.XI_OPS
                t1 = sc_sgn
                t1 &= 0x100
                if t1 ~= 0 then
                    a1 = x86_enc.XR_GP64
                elseif width == 8 then
                    a1 = x86_enc.XR_GP64
                else
                    a1 = x86_enc.XR_GP32
                end
                a2 = mem64[ma + EMA_REG]
                a3 = mem64[ma + EMA_LINE]
                invoke ext_xop_reg
                a0 = insn
                a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                a1 = ma
                invoke ext_xop_mem
                a0 = ctx
                a1 = insn
                a2 = mem64[ma + EMA_LINE]
                invoke ext_emit_stmt
            else
                t1 = sc_sgn
                t1 &= 0x100
                if t1 ~= 0 then
                    if width == 1 then
                        addr.near @a1, ext_mn_ldrsb
                    elseif width == 2 then
                        addr.near @a1, ext_mn_ldrsh
                    else
                        addr.near @a1, ext_mn_ldrsw
                    end
                elseif width == 1 then
                    addr.near @a1, ext_mn_ldrb
                elseif width == 2 then
                    addr.near @a1, ext_mn_ldrh
                else
                    addr.near @a1, ext_mn_ldr
                end
                a0 = ctx
                a2 = 2
                a3 = mem64[ma + EMA_LINE]
                invoke ext_alloc_a64
                insn = r0
                a0 = insn
                a0 += a64_enc.AI_OPS
                t1 = sc_sgn
                t1 &= 0x100
                if t1 ~= 0 then
                    a1 = a64_enc.RCLS_X
                elseif width == 8 then
                    a1 = a64_enc.RCLS_X
                else
                    a1 = a64_enc.RCLS_W
                end
                a2 = mem64[ma + EMA_REG]
                a3 = mem64[ma + EMA_LINE]
                invoke ext_aop_reg
                a0 = insn
                a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                a1 = ma
                invoke ext_aop_mem
                a0 = ctx
                a1 = insn
                a2 = mem64[ma + EMA_LINE]
                invoke ext_emit_stmt
            end
        end
        ret
    end

// emit_store(a0=ExtMemArgs*)
ext_emit_store:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ma @ abi.s0, ctx @ abi.s1, insn @ abi.s2, width @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ma = a0
            ctx = mem64[ma + EMA_CTX]
            width = mem64[ma + EMA_WIDTH]
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                a0 = ctx
                addr.near @a1, ext_mn_mov
                a2 = 2
                a3 = mem64[ma + EMA_LINE]
                invoke ext_alloc_x86
                insn = r0
                a0 = insn
                a0 += x86_enc.XI_OPS
                a1 = ma
                invoke ext_xop_mem
                a0 = insn
                a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                if width == 1 then
                    a1 = x86_enc.XR_GP8
                elseif width == 2 then
                    a1 = x86_enc.XR_GP16
                elseif width == 4 then
                    a1 = x86_enc.XR_GP32
                else
                    a1 = x86_enc.XR_GP64
                end
                a2 = mem64[ma + EMA_REG]
                a3 = mem64[ma + EMA_LINE]
                invoke ext_xop_reg
                a0 = ctx
                a1 = insn
                a2 = mem64[ma + EMA_LINE]
                invoke ext_emit_stmt
            else
                if width == 1 then
                    addr.near @a1, ext_mn_strb
                elseif width == 2 then
                    addr.near @a1, ext_mn_strh
                else
                    addr.near @a1, ext_mn_str
                end
                a0 = ctx
                a2 = 2
                a3 = mem64[ma + EMA_LINE]
                invoke ext_alloc_a64
                insn = r0
                a0 = insn
                a0 += a64_enc.AI_OPS
                if width == 8 then
                    a1 = a64_enc.RCLS_X
                else
                    a1 = a64_enc.RCLS_W
                end
                a2 = mem64[ma + EMA_REG]
                a3 = mem64[ma + EMA_LINE]
                invoke ext_aop_reg
                a0 = insn
                a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                a1 = ma
                invoke ext_aop_mem
                a0 = ctx
                a1 = insn
                a2 = mem64[ma + EMA_LINE]
                invoke ext_emit_stmt
            end
        end
        ret
    end

// emit_jump_expr(a0=ctx, a1=Expr*, a2=line)
ext_emit_jump_expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, expr_p @ abi.s1, line @ abi.s2, insn @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = a0
            expr_p = a1
            line = a2
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                addr.near @a1, ext_mn_jmp
                a2 = 1
                a3 = line
                invoke ext_alloc_x86
                insn = r0
                a0 = insn
                a0 += x86_enc.XI_OPS
                a1 = expr_p
                a2 = line
                invoke ext_xop_imm
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            else
                addr.near @a1, ext_mn_b
                a2 = 1
                a3 = line
                invoke ext_alloc_a64
                insn = r0
                a0 = insn
                a0 += a64_enc.AI_OPS
                a1 = expr_p
                a2 = line
                invoke ext_aop_imm
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            end
        end
        ret
    end

// emit_jump_priv(a0=ctx, a1=sym_idx, a2=line)
ext_emit_jump_priv:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            ctx = a0
            line = a2
            a0 = a1
            a1 = line
            a2 = mem64[ctx + EC_FILE]
            invoke expr.make_priv_sym
            a1 = r0
            a0 = ctx
            a2 = line
            invoke ext_emit_jump_expr
        end
        ret
    end

// emit_false_branch(a0=ctx, a1=guard_ptr, a2=target_sym, a3=line)
ext_emit_false_branch:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let ctx @ abi.s0, g @ abi.s1, line @ abi.s2, kind @ abi.s3, tgt @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(insn: u64), align 16
            ctx = a0
            g = a1
            line = a3
            kind = mem64[g + EG_KIND]

            a0 = a2
            a1 = line
            a2 = mem64[ctx + EC_FILE]
            invoke expr.make_priv_sym
            tgt = r0

            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                // x86-64:
                // GK_NZ / GK_Z -> test reg, reg + jz/jnz
                // GK_CMP_*     -> cmp reg, rhs  + inverted jcc
                // GK_F* / NF*  -> single jcc
                if kind <=s GK_Z then
                    a0 = ctx
                    addr.near @a1, ext_mn_test
                    a2 = 2
                    a3 = line
                    invoke ext_alloc_x86
                    mem64[stack + frame.insn] = r0
                    a0 := r0
                    a0 += x86_enc.XI_OPS
                    t0 = mem64[g + EG_REG]
                    t1 = t0
                    t1 &= 0x100
                    if t1 ~= 0 then
                        a1 = x86_enc.XR_GP32
                    else
                        a1 = x86_enc.XR_GP64
                    end
                    a2 = t0
                    a2 &= 0xFF
                    a3 = line
                    invoke ext_xop_reg
                    a0 = mem64[stack + frame.insn]
                    a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                    t0 = mem64[g + EG_REG]
                    t1 = t0
                    t1 &= 0x100
                    if t1 ~= 0 then
                        a1 = x86_enc.XR_GP32
                    else
                        a1 = x86_enc.XR_GP64
                    end
                    a2 = t0
                    a2 &= 0xFF
                    a3 = line
                    invoke ext_xop_reg
                    a0 = ctx
                    a1 = mem64[stack + frame.insn]
                    a2 = line
                    invoke ext_emit_stmt
                elseif kind >=s GK_CMP_EQ then
                    a0 = ctx
                    addr.near @a1, ext_mn_cmp
                    a2 = 2
                    a3 = line
                    invoke ext_alloc_x86
                    mem64[stack + frame.insn] = r0
                    a0 := r0
                    a0 += x86_enc.XI_OPS
                    t0 = mem64[g + EG_REG]
                    t1 = t0
                    t1 &= 0x100
                    if t1 ~= 0 then
                        a1 = x86_enc.XR_GP32
                    else
                        a1 = x86_enc.XR_GP64
                    end
                    a2 = t0
                    a2 &= 0xFF
                    a3 = line
                    invoke ext_xop_reg
                    a0 = mem64[stack + frame.insn]
                    a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                    t0 = mem64[g + EG_RHS_REG]
                    if t0 ~= 0 then
                        t0 = mem64[g + EG_REG]
                        t1 = t0
                        t1 &= 0x100
                        if t1 ~= 0 then
                            a1 = x86_enc.XR_GP32
                        else
                            a1 = x86_enc.XR_GP64
                        end
                        a2 = mem64[g + EG_RHS_VAL]
                        a3 = line
                        invoke ext_xop_reg
                    else
                        a1 = mem64[g + EG_RHS_VAL]
                        a2 = line
                        invoke ext_xop_imm
                    end
                    a0 = ctx
                    a1 = mem64[stack + frame.insn]
                    a2 = line
                    invoke ext_emit_stmt
                end

                addr.near @t0, ext_x86_jcc_tbl
                a1 = mem64[t0 + kind * 8]
                a0 = ctx
                a2 = 1
                a3 = line
                invoke ext_alloc_x86
                mem64[stack + frame.insn] = r0
                a0 := r0
                a0 += x86_enc.XI_OPS
                a1 = tgt
                a2 = line
                invoke ext_xop_imm
                a0 = ctx
                a1 = mem64[stack + frame.insn]
                a2 = line
                invoke ext_emit_stmt
            else
                if kind == GK_NZ then
                    addr.near @a1, ext_mn_cbz
                    goto .a_cb_go
                end
                if kind == GK_Z then
                    addr.near @a1, ext_mn_cbnz
                .a_cb_go:
                    a0 = ctx
                    a2 = 2
                    a3 = line
                    invoke ext_alloc_a64
                    mem64[stack + frame.insn] = r0
                    a0 := r0
                    a0 += a64_enc.AI_OPS
                    t0 = mem64[g + EG_REG]
                    t1 = t0
                    t1 &= 0x100
                    if t1 ~= 0 then
                        a1 = a64_enc.RCLS_W
                    else
                        a1 = a64_enc.RCLS_X
                    end
                    a2 = t0
                    a2 &= 0xFF
                    a3 = line
                    invoke ext_aop_reg
                    a0 = mem64[stack + frame.insn]
                    a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                    a1 = tgt
                    a2 = line
                    invoke ext_aop_imm
                    a0 = ctx
                    a1 = mem64[stack + frame.insn]
                    a2 = line
                    invoke ext_emit_stmt
                    goto .ret
                end

                if kind >=s GK_CMP_EQ then
                    a0 = ctx
                    addr.near @a1, ext_mn_cmp
                    a2 = 2
                    a3 = line
                    invoke ext_alloc_a64
                    mem64[stack + frame.insn] = r0
                    a0 := r0
                    a0 += a64_enc.AI_OPS
                    t0 = mem64[g + EG_REG]
                    t1 = t0
                    t1 &= 0x100
                    if t1 ~= 0 then
                        a1 = a64_enc.RCLS_W
                    else
                        a1 = a64_enc.RCLS_X
                    end
                    a2 = t0
                    a2 &= 0xFF
                    a3 = line
                    invoke ext_aop_reg
                    a0 = mem64[stack + frame.insn]
                    a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                    t0 = mem64[g + EG_RHS_REG]
                    if t0 ~= 0 then
                        t0 = mem64[g + EG_REG]
                        t1 = t0
                        t1 &= 0x100
                        if t1 ~= 0 then
                            a1 = a64_enc.RCLS_W
                        else
                            a1 = a64_enc.RCLS_X
                        end
                        a2 = mem64[g + EG_RHS_VAL]
                        a3 = line
                        invoke ext_aop_reg
                    else
                        a1 = mem64[g + EG_RHS_VAL]
                        a2 = line
                        invoke ext_aop_imm
                    end
                    a0 = ctx
                    a1 = mem64[stack + frame.insn]
                    a2 = line
                    invoke ext_emit_stmt
                end

                addr.near @t0, ext_a64_bcc_tbl
                t1 = kind
                t1 -= 2
                a1 = mem64[t0 + t1 * 8]
                a0 = ctx
                a2 = 1
                a3 = line
                invoke ext_alloc_a64
                mem64[stack + frame.insn] = r0
                a0 := r0
                a0 += a64_enc.AI_OPS
                a1 = tgt
                a2 = line
                invoke ext_aop_imm
                a0 = ctx
                a1 = mem64[stack + frame.insn]
                a2 = line
                invoke ext_emit_stmt
            end
        .ret:
        end
        ret
    end

// emit_direct_match_br(a0=ctx, a1=reg, a2=is_zero, a3=case_expr, a4=target_expr, a5=line)
// Direct dispatch: branches directly to explicit target_expr when reg == case_val (0 skip/exit jumps)
ext_emit_direct_match_br:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, reg @ abi.s1, case_e @ abi.s2, tgt_e @ abi.s3, line @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_zero: u64, insn: u64), align 16
            ctx = a0
            reg = a1
            mem64[stack + frame.is_zero] = a2
            case_e = a3
            tgt_e = a4
            line = a5

            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                // x86-64: test r, r (if zero) or cmp r, case_expr; then jz target_expr
                t0 = mem64[stack + frame.is_zero]
                if t0 ~= 0 then
                    a0 = ctx
                    addr.near @a1, ext_mn_test
                    a2 = 2
                    a3 = line
                    invoke ext_alloc_x86
                    mem64[stack + frame.insn] = r0
                    a0 := r0
                    a0 += x86_enc.XI_OPS
                    a1 = x86_enc.XR_GP64
                    a2 = reg
                    a3 = line
                    invoke ext_xop_reg
                    a0 = mem64[stack + frame.insn]
                    a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                    a1 = x86_enc.XR_GP64
                    a2 = reg
                    a3 = line
                    invoke ext_xop_reg
                    a0 = ctx
                    a1 = mem64[stack + frame.insn]
                    a2 = line
                    invoke ext_emit_stmt
                else
                    a0 = ctx
                    addr.near @a1, ext_mn_cmp
                    a2 = 2
                    a3 = line
                    invoke ext_alloc_x86
                    mem64[stack + frame.insn] = r0
                    a0 := r0
                    a0 += x86_enc.XI_OPS
                    a1 = x86_enc.XR_GP64
                    a2 = reg
                    a3 = line
                    invoke ext_xop_reg
                    a0 = mem64[stack + frame.insn]
                    a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                    a1 = case_e
                    a2 = line
                    invoke ext_xop_imm
                    a0 = ctx
                    a1 = mem64[stack + frame.insn]
                    a2 = line
                    invoke ext_emit_stmt
                end
                a0 = ctx
                addr.near @a1, ext_mn_jz
                a2 = 1
                a3 = line
                invoke ext_alloc_x86
                mem64[stack + frame.insn] = r0
                a0 := r0
                a0 += x86_enc.XI_OPS
                a1 = tgt_e
                a2 = line
                invoke ext_xop_imm
                a0 = ctx
                a1 = mem64[stack + frame.insn]
                a2 = line
                invoke ext_emit_stmt
            else
                t0 = mem64[stack + frame.is_zero]
                if t0 ~= 0 then
                    a0 = ctx
                    addr.near @a1, ext_mn_cbz
                    a2 = 2
                    a3 = line
                    invoke ext_alloc_a64
                    mem64[stack + frame.insn] = r0
                    a0 := r0
                    a0 += a64_enc.AI_OPS
                    a1 = a64_enc.RCLS_X
                    a2 = reg
                    a3 = line
                    invoke ext_aop_reg
                    a0 = mem64[stack + frame.insn]
                    a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                    a1 = tgt_e
                    a2 = line
                    invoke ext_aop_imm
                    a0 = ctx
                    a1 = mem64[stack + frame.insn]
                    a2 = line
                    invoke ext_emit_stmt
                else
                    a0 = ctx
                    addr.near @a1, ext_mn_cmp
                    a2 = 2
                    a3 = line
                    invoke ext_alloc_a64
                    mem64[stack + frame.insn] = r0
                    a0 := r0
                    a0 += a64_enc.AI_OPS
                    a1 = a64_enc.RCLS_X
                    a2 = reg
                    a3 = line
                    invoke ext_aop_reg
                    a0 = mem64[stack + frame.insn]
                    a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                    a1 = case_e
                    a2 = line
                    invoke ext_aop_imm
                    a0 = ctx
                    a1 = mem64[stack + frame.insn]
                    a2 = line
                    invoke ext_emit_stmt
                    a0 = ctx
                    addr.near @a1, ext_mn_beq
                    a2 = 1
                    a3 = line
                    invoke ext_alloc_a64
                    mem64[stack + frame.insn] = r0
                    a0 := r0
                    a0 += a64_enc.AI_OPS
                    a1 = tgt_e
                    a2 = line
                    invoke ext_aop_imm
                    a0 = ctx
                    a1 = mem64[stack + frame.insn]
                    a2 = line
                    invoke ext_emit_stmt
                end
            end
        end
        ret
    end

// ---- Private Label Helpers ----

// new_priv(a0=ctx, a1=line) -> r0=sym_idx
ext_new_priv:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        a2 = a1
        a1 = mem64[a0 + EC_FILE]
        a0 = mem64[a0 + EC_MOD]
        tail_invoke core.create_priv_label
    end

// place_priv(a0=ctx, a1=sym_idx, a2=line)
ext_place_priv:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0
        a5 = a2
        a4 = mem64[a0 + EC_FILE]
        a3 = mem64[a0 + EC_BITS]
        a2 = mem64[a0 + EC_SCOPE_PTR]
        a2 = mem64[a2]
        t0 = mem64[a0 + EC_MOD]
        a0 = a1
        a1 = t0
        tail_invoke core.place_priv_label
    end

// ---- Guard Parser ----
// parse_guard(a0=ctx, a1=guard_ptr, a2=stop_kw_or_0, a3=line) -> r0=ok
ext_parse_guard:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let ctx @ abi.s0, g @ abi.s1, stop_kw @ abi.s2, line @ abi.s3, cur @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op_or_base: u64, rhs_w32: u64, adv_n: u64, pca: PortCheckArgs), align 16
            ctx = a0
            g = a1
            stop_kw = a2
            line = a3

            t0 = 0
            mem64[g + EG_KIND] = t0
            mem64[g + EG_REG] = t0
            mem64[g + EG_RHS_REG] = t0
            mem64[g + EG_RHS_VAL] = t0

            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_guard
            end
            t0 = mem64[r0 + kyogre.TK_KIND]

            // Negated flag guard: ~flags.{z,c,n,v}
            if t0 == kyogre.TOK_TILDE then
                t1 = mem64[ctx + EC_PORTABLE]
                if t1 ~= 0 then
                    goto .err_port_flag
                end
                a0 = ctx
                a1 = 1
                invoke ext_peek_tok
                if r0 == 0 then
                    goto .err_flag
                end
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 ~= kyogre.TOK_IDENT then
                    goto .err_flag
                end
                a0 = mem64[r0 + kyogre.TK_TEXT]
                addr.near @a1, ext_kw_flags
                invoke sys.streq
                if r0 == 0 then
                    goto .err_flag
                end
                a0 = ctx
                a1 = 2
                invoke ext_peek_tok
                if r0 == 0 then
                    goto .err_flag
                end
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 ~= kyogre.TOK_DOT then
                    goto .err_flag
                end
                a0 = ctx
                a1 = 3
                invoke ext_peek_tok
                if r0 == 0 then
                    goto .err_flag
                end
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 ~= kyogre.TOK_IDENT then
                    goto .err_flag
                end
                cur = mem64[r0 + kyogre.TK_TEXT]
                a0 = ctx
                a1 = 4
                invoke ext_adv
                t0 = GK_NFZ
                mem64[stack + frame.op_or_base] = t0
                goto .match_flag_bit
            end

            if t0 ~= kyogre.TOK_IDENT then
                goto .err_guard
            end
            cur = mem64[r0 + kyogre.TK_TEXT]

            // Positive flag guard: flags.{z,c,n,v}
            a0 = cur
            addr.near @a1, ext_kw_flags
            invoke sys.streq
            if r0 ~= 0 then
                t1 = mem64[ctx + EC_PORTABLE]
                if t1 ~= 0 then
                    goto .err_port_flag
                end
                a0 = ctx
                a1 = 1
                invoke ext_peek_tok
                if r0 == 0 then
                    goto .err_flag
                end
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 ~= kyogre.TOK_DOT then
                    goto .err_flag
                end
                a0 = ctx
                a1 = 2
                invoke ext_peek_tok
                if r0 == 0 then
                    goto .err_flag
                end
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 ~= kyogre.TOK_IDENT then
                    goto .err_flag
                end
                cur = mem64[r0 + kyogre.TK_TEXT]
                a0 = ctx
                a1 = 3
                invoke ext_adv
                t0 = GK_FZ
                mem64[stack + frame.op_or_base] = t0

            .match_flag_bit:
                a0 = cur
                addr.near @a1, ext_kw_fz
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.op_or_base]
                    mem64[g + EG_KIND] = t0
                    goto .chk_stop
                end
                a0 = cur
                addr.near @a1, ext_kw_fc
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.op_or_base]
                    t0 += 1
                    mem64[g + EG_KIND] = t0
                    goto .chk_stop
                end
                a0 = cur
                addr.near @a1, ext_kw_fn
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.op_or_base]
                    t0 += 2
                    mem64[g + EG_KIND] = t0
                    goto .chk_stop
                end
                a0 = cur
                addr.near @a1, ext_kw_fv
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.op_or_base]
                    t0 += 3
                    mem64[g + EG_KIND] = t0
                    goto .chk_stop
                end
                goto .err_flag
            end

            // Register / comparison guard
            a0 = ctx
            a1 = cur
            invoke ext_resolve_reg
            if r0 <s 0 then
                goto .try_reg_miss
            end
            mem64[stack + frame.op_or_base] = r0
            a0 = ctx
            a1 = cur
            a2 = line
            invoke ext_al_read
            a0 = ctx
            a1 = 1
            invoke ext_check_w32
            if r0 <s 0 then
                goto .err_guard
            end
            if r0 ~= 0 then
                t0 = mem64[stack + frame.op_or_base]
                t0 |= 0x100
                mem64[g + EG_REG] = t0
                a0 = ctx
                a1 = 3
                invoke ext_adv
            else
                t0 = mem64[stack + frame.op_or_base]
                mem64[g + EG_REG] = t0
                a0 = ctx
                a1 = 1
                invoke ext_adv
            end

            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_guard
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            mem64[stack + frame.op_or_base] = t0

            if t0 == kyogre.TOK_EQEQ then
                goto .op_eq_ne
            end
            if t0 == kyogre.TOK_NEQ then
                goto .op_eq_ne
            end
            if t0 == kyogre.TOK_LT then
                goto .op_ord
            end
            if t0 == kyogre.TOK_LE then
                goto .op_ord
            end
            if t0 == kyogre.TOK_GT then
                goto .op_ord
            end
            if t0 == kyogre.TOK_GE then
                goto .op_ord
            end
            goto .err_guard

        .op_eq_ne:
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_guard
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_INT then
                t0 = mem64[r0 + kyogre.TK_LO]
                t1 = mem64[r0 + kyogre.TK_HI]
                t0 |= t1
                if t0 == 0 then
                    a0 = ctx
                    a1 = 1
                    invoke ext_is_guard_term
                    if r0 ~= 0 then
                        a0 = ctx
                        a1 = 1
                        invoke ext_adv
                        t0 = mem64[stack + frame.op_or_base]
                        if t0 == kyogre.TOK_EQEQ then
                            t1 = GK_Z
                        else
                            t1 = GK_NZ
                        end
                        mem64[g + EG_KIND] = t1
                        goto .chk_stop
                    end
                end
            end
            t0 = mem64[stack + frame.op_or_base]
            if t0 == kyogre.TOK_EQEQ then
                t1 = GK_CMP_EQ
            else
                t1 = GK_CMP_NE
            end
            mem64[g + EG_KIND] = t1
            goto .parse_rhs

        .op_ord:
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_sign
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_sign
            end
            cur = mem64[r0 + kyogre.TK_TEXT]
            a0 = cur
            addr.near @a1, ext_kw_u
            invoke sys.streq
            if r0 ~= 0 then
                cur = GK_CMP_ULT
            else
                a0 = cur
                addr.near @a1, ext_kw_s
                invoke sys.streq
                if r0 == 0 then
                    goto .err_sign
                end
                cur = GK_CMP_SLT
            end
            a0 = ctx
            a1 = 1
            invoke ext_adv
            t0 = mem64[stack + frame.op_or_base]
            if t0 == kyogre.TOK_LE then
                cur += 1
            elseif t0 == kyogre.TOK_GT then
                cur += 2
            elseif t0 == kyogre.TOK_GE then
                cur += 3
            end
            mem64[g + EG_KIND] = cur

        .parse_rhs:
            a0 = ctx
            a1 = 0
            invoke ext_is_guard_term
            if r0 ~= 0 then
                goto .err_guard
            end
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_guard
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_IDENT then
                cur = mem64[r0 + kyogre.TK_TEXT]
                a0 = ctx
                a1 = cur
                invoke ext_resolve_reg
                if r0 >=s 0 then
                    mem64[stack + frame.op_or_base] = r0
                    a0 = ctx
                    a1 = cur
                    a2 = line
                    invoke ext_al_read
                    r0 = mem64[stack + frame.op_or_base]
                    cur = r0
                    a0 = ctx
                    a1 = 1
                    invoke ext_check_w32
                    if r0 <s 0 then
                        goto .err_guard
                    end
                    mem64[stack + frame.rhs_w32] = r0
                    if r0 ~= 0 then
                        a1 = 3
                    else
                        a1 = 1
                    end
                    mem64[stack + frame.adv_n] = a1
                    a0 = ctx
                    invoke ext_is_guard_term
                    if r0 ~= 0 then
                        t0 = mem64[g + EG_REG]
                        t0 >>= 8
                        t0 &= 1
                        t1 = mem64[stack + frame.rhs_w32]
                        if t0 ~= t1 then
                            goto .err_guard
                        end
                        a0 = ctx
                        a1 = mem64[stack + frame.adv_n]
                        invoke ext_adv
                        t0 = 1
                        mem64[g + EG_RHS_REG] = t0
                        mem64[g + EG_RHS_VAL] = cur
                        goto .chk_stop
                    end
                    t1 = mem64[stack + frame.rhs_w32]
                    if t1 ~= 0 then
                        goto .err_guard
                    end
                else
                    a0 = ctx
                    a1 = cur
                    a2 = line
                    invoke ext_check_unmapped_pin
                    if r0 ~= 0 then
                        goto .fail
                    end
                    t0 = mem64[ctx + EC_PORTABLE]
                    if t0 ~= 0 then
                        a0 = cur
                        invoke ext_is_any_arch_reg
                        if r0 ~= 0 then
                            goto .err_port_phys
                        end
                    end
                end
            end

            a0 = mem64[ctx + EC_TOKS]
            a1 = mem64[ctx + EC_NTOKS]
            a2 = mem64[ctx + EC_POS_PTR]
            a3 = mem64[ctx + EC_FILE]
            invoke expr.parse
            if r0 == 0 then
                goto .fail
            end
            cur = r0
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                addr_stack @a0, frame.pca
                mem64[a0 + PCA_CTX] = ctx
                t0 = PCHK_K_ALU
                mem64[a0 + PCA_KIND] = t0
                mem64[a0 + PCA_EXPR] = cur
                t0 = 0
                mem64[a0 + PCA_SLOT] = t0
                mem64[a0 + PCA_AUX1] = t0
                mem64[a0 + PCA_AUX2] = t0
                mem64[a0 + PCA_LINE] = line
                invoke ext_record_port_check
            end
            t0 = 0
            mem64[g + EG_RHS_REG] = t0
            mem64[g + EG_RHS_VAL] = cur

        .chk_stop:
            if stop_kw ~= 0 then
                a0 = ctx
                invoke ext_cur_tok
                if r0 == 0 then
                    goto .err_stop
                end
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 ~= kyogre.TOK_IDENT then
                    goto .err_stop
                end
                a0 = mem64[r0 + kyogre.TK_TEXT]
                a1 = stop_kw
                invoke sys.streq
                if r0 == 0 then
                    goto .err_stop
                end
                a0 = ctx
                a1 = 1
                invoke ext_adv
            end
            a0 = ctx
            invoke ext_expect_eol
            r0 = 1
            goto .ret

        .try_reg_miss:
            a0 = ctx
            a1 = cur
            a2 = line
            invoke ext_check_unmapped_pin
            if r0 ~= 0 then
                goto .fail
            end
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                a0 = cur
                invoke ext_is_any_arch_reg
                if r0 ~= 0 then
                    goto .err_port_phys
                end
            end
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_unk_alias
            invoke ext_err
            goto .fail
        .err_port_flag:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_flag
            invoke ext_err
            goto .fail
        .err_port_phys:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_phys
            invoke ext_err
            goto .fail
        .err_flag:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_flag
            invoke ext_err
            goto .fail
        .err_sign:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_cmp_sign
            invoke ext_err
            goto .fail
        .err_stop:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_guard_kw
            invoke ext_err
            goto .fail
        .err_guard:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_guard
            invoke ext_err
        .fail:
            a0 = ctx
            invoke ext_skip_eol
            r0 = 0
        .ret:
        end
        ret
    end

// ---- Statement Parsers Inside `do ... end` ----

// parse_let(a0=ctx, a1=line)   // let name @ reg (, name @ reg)*
ext_parse_let:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, aname @ abi.s2, rname @ abi.s3, rnum @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(reg_o: u64, oabi: u64), align 16
            ctx = a0
            line = a1
            a1 = 1
            invoke ext_adv

        .pair:
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_syn
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_syn
            end
            aname = mem64[r0 + kyogre.TK_TEXT]

            a0 = ctx
            a1 = 1
            invoke ext_peek_tok
            if r0 == 0 then
                goto .err_syn
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_AT then
                goto .err_syn
            end

            a0 = ctx
            a1 = 2
            invoke ext_peek_tok
            if r0 == 0 then
                goto .err_syn
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_syn
            end
            rname = mem64[r0 + kyogre.TK_TEXT]

            // Check `let name @ abi.<role>`
            a0 = rname
            addr.near @a1, ext_kw_abi
            invoke sys.streq
            if r0 == 0 then
                goto .let_phys
            end
            a0 = ctx
            a1 = 3
            invoke ext_peek_tok
            if r0 == 0 then
                goto .let_phys
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_DOT then
                goto .let_phys
            end
            a0 = ctx
            a1 = 4
            invoke ext_peek_tok
            if r0 == 0 then
                goto .err_reg
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_reg
            end
            rname = mem64[r0 + kyogre.TK_TEXT]
            a0 = ctx
            a1 = 5
            invoke ext_adv
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                a0 = rname
                invoke ext_is_portable_role
                if r0 == 0 then
                    goto .err_port_role
                end
            end
            a0 = rname
            invoke core_abi.abi_resolve_role
            if r0 ~= 1 then
                t0 = mem64[ctx + EC_PORTABLE]
                if t0 ~= 0 then
                    goto .err_port_role
                end
                goto .err_reg
            end
            rnum = a1
            t0 = -1
            mem64[stack + frame.reg_o] = t0
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                a0 = mem64[state + kyogre.ST_ABI]
                a1 = rnum
                invoke core_abi.pin_find_by_reg
                if r0 ~= 0 then
                    a4 = mem64[r0 + core_abi.PIN_NAME]
                    a0 = mem64[ctx + EC_FILE]
                    a1 = line
                    a2 = rnum
                    a3 = rname
                    invoke core_abi.err_pin_reserved
                    a0 = ctx
                    invoke ext_skip_eol
                    goto .ret
                end
                // Cross-arch invariant: resolve counterpart portable profile reg and check pin conflict
                invoke ext_other_port_abi
                mem64[stack + frame.oabi] = r0
                a0 := r0
                a1 = rname
                invoke core_abi.abi_resolve_role_for
                if r0 == 1 then
                    mem64[stack + frame.reg_o] = a1
                    a0 = mem64[stack + frame.oabi]
                    invoke core_abi.pin_find_by_reg
                    if r0 ~= 0 then
                        a4 = mem64[r0 + core_abi.PIN_NAME]
                        a0 = mem64[ctx + EC_FILE]
                        a1 = line
                        a2 = mem64[stack + frame.reg_o]
                        a3 = rname
                        a5 = mem64[stack + frame.oabi]
                        invoke core_abi.err_pin_reserved_for
                        a0 = ctx
                        invoke ext_skip_eol
                        goto .ret
                    end
                end
            end
            a2 = rnum
            a4 = mem64[stack + frame.reg_o]
            goto .let_do_bind

        .let_phys:
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                a0 = rname
                invoke core_abi.pin_find
                if r0 == 0 then
                    goto .err_port_phys
                end
                a0 := r0
                invoke core_abi.pin_active_reg
                if r0 <s 0 then
                    a0 = mem64[ctx + EC_FILE]
                    a1 = line
                    a2 = rname
                    invoke core_abi.err_pin_unmapped
                    a0 = ctx
                    invoke ext_skip_eol
                    goto .ret
                end
                a2 = r0
                a0 = mem64[ctx + EC_FILE]
                a1 = line
                a3 = 0
                a4 = rname
                invoke core_abi.err_pin_reserved
                a0 = ctx
                invoke ext_skip_eol
                goto .ret
            end
            a0 = ctx
            a1 = 3
            invoke ext_adv
            a0 = rname
            invoke ext_parse_elig_reg
            if r0 <s 0 then
                goto .err_reg
            end
            a2 = r0
            a4 = -1

        .let_do_bind:
            a0 = ctx
            a1 = aname
            a3 = line
            invoke ext_bind_alias

            a0 = ctx
            invoke ext_cur_tok
            if r0 ~= 0 then
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_COMMA then
                    a0 = ctx
                    a1 = 1
                    invoke ext_adv
                    goto .pair
                end
            end
            a0 = ctx
            invoke ext_expect_eol
            goto .ret

        .err_port_role:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_role
            invoke ext_err
            a0 = ctx
            invoke ext_skip_eol
            goto .ret
        .err_port_phys:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_phys
            invoke ext_err
            a0 = ctx
            invoke ext_skip_eol
            goto .ret
        .err_reg:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_reg
            invoke ext_err
            a0 = ctx
            invoke ext_skip_eol
            goto .ret
        .err_syn:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_let
            invoke ext_err
            a0 = ctx
            invoke ext_skip_eol
        .ret:
        end
        ret
    end

// parse_mem_access(a0=ctx, a1=line, a2=ExtMemArgs*) -> r0=ok
// Fills out->width, out->base, out->off_expr, out->idx_reg(-1 if none), out->scale_sign((is_signed<<8)|scale).
// Expects current token to be mem8/mem16/mem32/mem64 or smem8/smem16/smem32.
ext_parse_mem_access:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
        let ctx @ abi.s0, line @ abi.s1, out @ abi.s2, width @ abi.s3, cur @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_stack: u64, is_sub: u64, off_line: u64, scale: u64, pca: PortCheckArgs), align 16
            ctx = a0
            line = a1
            out = a2

            t0 = 0
            mem64[stack + frame.is_stack] = t0
            mem64[out + EMA_WIDTH] = t0
            mem64[out + EMA_BASE] = t0
            mem64[out + EMA_OFF_EXPR] = t0
            mem64[out + EMA_SCALE_SIGN] = t0
            t0 = -1
            mem64[out + EMA_IDX_REG] = t0

            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .fail
            end
            a0 = mem64[r0 + kyogre.TK_TEXT]
            invoke ext_mem_width
            if r0 == 0 then
                goto .fail
            end
            width = r0
            mem64[out + EMA_WIDTH] = width
            t0 = r1
            t0 <<= 8
            mem64[out + EMA_SCALE_SIGN] = t0
            a0 = ctx
            a1 = 1
            invoke ext_adv

            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .fail
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_LBRACKET then
                goto .fail
            end
            a0 = ctx
            a1 = 1
            invoke ext_adv

            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .fail
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .fail
            end
            cur = mem64[r0 + kyogre.TK_TEXT]
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                a0 = cur
                addr.near @a1, ext_kw_stack
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[ctx + EC_FRAME]
                    if t0 == 0 then
                        goto .fail_no_frame
                    end
                    t0 = mem64[state + kyogre.ST_ARCH]
                    if t0 == kyogre.ARCH_AARCH64 then
                        t1 = 31
                    else
                        t1 = 4
                    end
                    mem64[out + EMA_BASE] = t1
                    t0 = 1
                    mem64[stack + frame.is_stack] = t0
                    goto .base_adv
                end
            end
            a0 = ctx
            a1 = cur
            invoke ext_resolve_reg
            if r0 <s 0 then
                goto .fail_base_reg
            end
            mem64[out + EMA_BASE] = r0
            a0 = ctx
            a1 = cur
            a2 = line
            invoke ext_al_read
        .base_adv:
            a0 = ctx
            a1 = 1
            invoke ext_adv

            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .fail
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_PLUS then
                t1 = mem64[stack + frame.is_stack]
                if t1 ~= 0 then
                    goto .off_plus
                end
                // Check if `+ idx_reg [* scale]` (where idx_reg is a reg/alias and NOT followed by '.')
                a0 = ctx
                a1 = 1
                invoke ext_peek_tok
                if r0 == 0 then
                    goto .off_plus
                end
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 ~= kyogre.TOK_IDENT then
                    goto .off_plus
                end
                cur = mem64[r0 + kyogre.TK_TEXT]
                a0 = ctx
                a1 = 2
                invoke ext_peek_tok
                if r0 ~= 0 then
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 == kyogre.TOK_DOT then
                        goto .off_plus
                    end
                end
                a0 = ctx
                a1 = cur
                invoke ext_resolve_reg
                if r0 <s 0 then
                    t0 = mem64[ctx + EC_PORTABLE]
                    if t0 == 0 then
                        goto .off_plus
                    end
                    a0 = ctx
                    a1 = cur
                    a2 = line
                    invoke ext_check_unmapped_pin
                    if r0 ~= 0 then
                        goto .fail_nodup
                    end
                    a0 = cur
                    invoke ext_is_any_arch_reg
                    if r0 ~= 0 then
                        goto .fail_idx_phys
                    end
                    a0 = cur
                    addr.near @a1, ext_kw_stack
                    invoke sys.streq
                    if r0 ~= 0 then
                        goto .fail
                    end
                    goto .off_plus
                end
                mem64[out + EMA_IDX_REG] = r0
                a0 = ctx
                a1 = cur
                a2 = line
                invoke ext_al_read
                a0 = ctx
                a1 = 2
                invoke ext_adv
                t0 = 1
                mem64[stack + frame.scale] = t0
                a0 = ctx
                invoke ext_cur_tok
                if r0 ~= 0 then
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 == kyogre.TOK_STAR then
                        a0 = ctx
                        a1 = 1
                        invoke ext_adv
                        a0 = ctx
                        invoke ext_cur_tok
                        if r0 == 0 then
                            goto .fail
                        end
                        t0 = mem64[r0 + kyogre.TK_KIND]
                        if t0 ~= kyogre.TOK_INT then
                            goto .fail
                        end
                        t0 = mem64[r0 + kyogre.TK_HI]
                        if t0 ~= 0 then
                            goto .fail
                        end
                        t0 = mem64[r0 + kyogre.TK_LO]
                        if t0 ~= 1 then
                            if t0 ~= 2 then
                                if t0 ~= 4 then
                                    if t0 ~= 8 then
                                        goto .fail
                                    end
                                end
                            end
                        end
                        mem64[stack + frame.scale] = t0
                        a0 = ctx
                        a1 = 1
                        invoke ext_adv
                    end
                end
                t0 = mem64[stack + frame.scale]
                t1 = mem64[ctx + EC_PORTABLE]
                if t1 == 0 then
                    t1 = mem64[state + kyogre.ST_ARCH]
                    if t1 ~= kyogre.ARCH_AARCH64 then
                        goto .idx_store_sc
                    end
                end
                if t0 ~= 1 then
                    if t0 ~= width then
                        goto .fail
                    end
                end
            .idx_store_sc:
                t1 = mem64[out + EMA_SCALE_SIGN]
                t1 |= t0
                mem64[out + EMA_SCALE_SIGN] = t1
                goto .expect_rbr
            elseif t0 == kyogre.TOK_MINUS then
                t0 = 1
                mem64[stack + frame.is_sub] = t0
                goto .parse_off
            else
                goto .expect_rbr
            end

        .off_plus:
            a0 = ctx
            invoke ext_cur_tok
            t0 = 0
            mem64[stack + frame.is_sub] = t0
        .parse_off:
            t0 = mem64[r0 + kyogre.TK_LINE]
            mem64[stack + frame.off_line] = t0
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = mem64[ctx + EC_TOKS]
            a1 = mem64[ctx + EC_NTOKS]
            a2 = mem64[ctx + EC_POS_PTR]
            a3 = mem64[ctx + EC_FILE]
            invoke expr.parse
            if r0 == 0 then
                goto .fail_nodup
            end
            t0 = mem64[stack + frame.is_sub]
            if t0 ~= 0 then
                a1 = r0
                a0 = kyogre.TOK_MINUS
                a2 = mem64[stack + frame.off_line]
                a3 = mem64[ctx + EC_FILE]
                invoke expr.make_unary
            end
            mem64[out + EMA_OFF_EXPR] = r0

        .expect_rbr:
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .fail
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_RBRACKET then
                goto .fail
            end
            a0 = ctx
            a1 = 1
            invoke ext_adv

            t0 = mem64[stack + frame.is_stack]
            if t0 ~= 0 then
                t0 = mem64[ctx + EC_FRAME]
                t1 = mem64[t0 + frames.FR_OUTARGS_SZ]
                t0 = mem64[t0 + frames.FR_LOCALS_SZ]
                t1 += t0
                t0 = mem64[out + EMA_OFF_EXPR]
                if t0 == 0 then
                    if width >u t1 then
                        goto .fail_stack_oob
                    end
                else
                    addr_stack @a0, frame.pca
                    mem64[a0 + PCA_CTX] = ctx
                    a1 = PCHK_K_SMEM
                    mem64[a0 + PCA_KIND] = a1
                    mem64[a0 + PCA_EXPR] = t0
                    a1 = 0
                    mem64[a0 + PCA_SLOT] = a1
                    mem64[a0 + PCA_AUX1] = width
                    mem64[a0 + PCA_AUX2] = t1
                    mem64[a0 + PCA_LINE] = line
                    invoke ext_record_port_check
                end
            else
                t0 = mem64[ctx + EC_PORTABLE]
                if t0 ~= 0 then
                    t0 = mem64[out + EMA_OFF_EXPR]
                    if t0 ~= 0 then
                        addr_stack @a0, frame.pca
                        mem64[a0 + PCA_CTX] = ctx
                        a1 = PCHK_K_MDISP
                        mem64[a0 + PCA_KIND] = a1
                        mem64[a0 + PCA_EXPR] = t0
                        a1 = 0
                        mem64[a0 + PCA_SLOT] = a1
                        mem64[a0 + PCA_AUX1] = width
                        mem64[a0 + PCA_AUX2] = a1
                        mem64[a0 + PCA_LINE] = line
                        invoke ext_record_port_check
                    end
                end
            end
            r0 = 1
            goto .ret

        .fail_no_frame:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_stack
            invoke ext_err
            goto .fail_nodup
        .fail_stack_oob:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_spill
            invoke ext_err
            goto .fail_nodup
        .fail_idx_phys:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_phys
            invoke ext_err
            goto .fail_nodup
        .fail_base_reg:
            a0 = ctx
            a1 = cur
            a2 = line
            invoke ext_check_unmapped_pin
            if r0 ~= 0 then
                goto .fail_nodup
            end
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                a0 = cur
                invoke ext_is_any_arch_reg
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = line
                    addr.near @a2, ext_m_port_phys
                    invoke ext_err
                    goto .fail_nodup
                end
            end
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_unk_alias
            invoke ext_err
            goto .fail_nodup
        .fail:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_mem
            invoke ext_err
        .fail_nodup:
            t0 = 0
            mem64[out + EMA_WIDTH] = t0
            mem64[out + EMA_BASE] = t0
            mem64[out + EMA_OFF_EXPR] = t0
            mem64[out + EMA_SCALE_SIGN] = t0
            t0 = -1
            mem64[out + EMA_IDX_REG] = t0
            r0 = 0
        .ret:
        end
        ret
    end

// parse_store(a0=ctx, a1=width, a2=line)   // memW[p {+- off | + idx [* S]}] = s
ext_parse_store:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, sname @ abi.s2, sreg @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ma: ExtMemArgs), align 16
            ctx = a0
            line = a2

            a0 = ctx
            a1 = line
            addr_stack @a2, frame.ma
            invoke ext_parse_mem_access
            if r0 == 0 then
                goto .skip_ret
            end
            addr_stack @a0, frame.ma
            t0 = mem64[a0 + EMA_SCALE_SIGN]
            t0 &= 0x100
            if t0 ~= 0 then
                goto .err_syn
            end

            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_syn
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_EQ then
                goto .err_syn
            end
            a0 = ctx
            a1 = 1
            invoke ext_adv

            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_syn
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_syn
            end
            sname = mem64[r0 + kyogre.TK_TEXT]
            a0 = ctx
            a1 = sname
            invoke ext_resolve_reg
            if r0 <s 0 then
                a0 = ctx
                a1 = sname
                a2 = line
                invoke ext_check_unmapped_pin
                if r0 ~= 0 then
                    goto .skip_ret
                end
                t0 = mem64[ctx + EC_PORTABLE]
                if t0 ~= 0 then
                    a0 = sname
                    invoke ext_is_any_arch_reg
                    if r0 ~= 0 then
                        a0 = ctx
                        a1 = line
                        addr.near @a2, ext_m_port_phys
                        invoke ext_err
                        goto .skip_ret
                    end
                end
                a0 = ctx
                a1 = line
                addr.near @a2, ext_m_unk_alias
                invoke ext_err
                goto .skip_ret
            end
            sreg = r0
            a0 = ctx
            a1 = sname
            a2 = line
            invoke ext_al_read
            a0 = ctx
            a1 = 1
            invoke ext_check_w32
            if r0 <s 0 then
                goto .err_syn
            end
            if r0 ~= 0 then
                addr_stack @a0, frame.ma
                t0 = mem64[a0 + EMA_WIDTH]
                if t0 == 8 then
                    goto .err_syn
                end
                a0 = ctx
                a1 = 3
                invoke ext_adv
            else
                a0 = ctx
                a1 = 1
                invoke ext_adv
            end
            a0 = ctx
            invoke ext_expect_eol

            addr_stack @a0, frame.ma
            mem64[a0 + EMA_CTX] = ctx
            mem64[a0 + EMA_REG] = sreg
            mem64[a0 + EMA_LINE] = line
            invoke ext_emit_store
            goto .ret

        .err_syn:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_store
            invoke ext_err
        .skip_ret:
            a0 = ctx
            invoke ext_skip_eol
        .ret:
        end
        ret
    end

// parse_binop_rhs(a0=ctx, a1=dst_reg, a2=op_tok_kind, a3=line)
// Current token is the RHS operand. Consumes operand + expects EOL and emits instruction.
ext_parse_binop_rhs:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let ctx @ abi.s0, dst @ abi.s1, op @ abi.s2, line @ abi.s3, tok @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rhs_w32: u64, expr_p: u64, pca: PortCheckArgs), align 16
            ctx = a0
            dst = a1
            op = a2
            line = a3
            t0 = 0
            mem64[stack + frame.rhs_w32] = t0

            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_rhs
            end
            tok = r0
            t0 = mem64[tok + kyogre.TK_KIND]
            if t0 == kyogre.TOK_NEWLINE then
                goto .err_rhs
            end
            if t0 == kyogre.TOK_EOF then
                goto .err_rhs
            end

            if op == kyogre.TOK_PLUS then
                goto .chk_addsub_const
            end
            if op == kyogre.TOK_MINUS then
                goto .chk_addsub_const
            end
            if op == kyogre.TOK_AMP then
                goto .chk_log_const
            end
            if op == kyogre.TOK_PIPE then
                goto .chk_log_const
            end
            if op == kyogre.TOK_TILDE then
                goto .chk_log_const
            end
            if op == kyogre.TOK_SHL then
                goto .chk_shift_const
            end
            if op == kyogre.TOK_SHR then
                goto .chk_shift_const
            end
            if op ~= kyogre.TOK_ASHREQ then
                goto .adv_single
            end

        .chk_shift_const:
            t1 = mem64[ctx + EC_PORTABLE]
            if t1 == 0 then
                goto .adv_single
            end
            if t0 == kyogre.TOK_INT then
                a0 = ctx
                a1 = 1
                invoke ext_peek_tok
                a0 := r0
                invoke ext_is_eol
                if r0 ~= 0 then
                    goto .adv_single
                end
                goto .sh_const_expr
            end
            if t0 == kyogre.TOK_IDENT then
                a0 = ctx
                a1 = 1
                invoke ext_peek_tok
                a0 := r0
                invoke ext_is_eol
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = mem64[tok + kyogre.TK_TEXT]
                    invoke ext_resolve_reg
                    if r0 >=s 0 then
                        goto .err_sh_skip
                    end
                    a0 = ctx
                    a1 = mem64[tok + kyogre.TK_TEXT]
                    a2 = line
                    invoke ext_check_unmapped_pin
                    if r0 ~= 0 then
                        goto .skip_ret
                    end
                    a0 = mem64[tok + kyogre.TK_TEXT]
                    invoke ext_is_any_arch_reg
                    if r0 ~= 0 then
                        goto .err_sh_skip
                    end
                end
            end
        .sh_const_expr:
            a0 = mem64[ctx + EC_TOKS]
            a1 = mem64[ctx + EC_NTOKS]
            a2 = mem64[ctx + EC_POS_PTR]
            a3 = mem64[ctx + EC_FILE]
            invoke expr.parse
            if r0 == 0 then
                goto .skip_ret
            end
            mem64[stack + frame.expr_p] = r0
            a0 = ctx
            invoke ext_expect_eol
            a0 = ctx
            a1 = op
            a2 = dst
            a3 = mem64[stack + frame.expr_p]
            a4 = line
            invoke ext_emit_alu_re
            addr_stack @a0, frame.pca
            mem64[a0 + PCA_CTX] = ctx
            t0 = PCHK_K_SHIFT
            mem64[a0 + PCA_KIND] = t0
            t0 = mem64[stack + frame.expr_p]
            mem64[a0 + PCA_EXPR] = t0
            t0 = 0
            mem64[a0 + PCA_SLOT] = t0
            t0 = mem64[ctx + EC_W32]
            mem64[a0 + PCA_AUX1] = t0
            t0 = 0
            mem64[a0 + PCA_AUX2] = t0
            mem64[a0 + PCA_LINE] = line
            invoke ext_record_port_check
            goto .ret

        .err_sh_skip:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_sh
            invoke ext_err
            goto .skip_ret

        .chk_log_const:
            if t0 == kyogre.TOK_IDENT then
                a0 = ctx
                a1 = 1
                invoke ext_check_w32
                if r0 == 1 then
                    goto .adv_single
                end
                if r0 <s 0 then
                    goto .err_rhs
                end
                a0 = ctx
                a1 = 1
                invoke ext_peek_tok
                a0 := r0
                invoke ext_is_eol
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = mem64[tok + kyogre.TK_TEXT]
                    invoke ext_resolve_reg
                    if r0 >=s 0 then
                        goto .adv_single
                    end
                    t1 = mem64[ctx + EC_PORTABLE]
                    if t1 ~= 0 then
                        a0 = mem64[tok + kyogre.TK_TEXT]
                        invoke ext_is_any_arch_reg
                        if r0 ~= 0 then
                            goto .err_phys_skip
                        end
                    end
                end
            end
            a0 = mem64[ctx + EC_TOKS]
            a1 = mem64[ctx + EC_NTOKS]
            a2 = mem64[ctx + EC_POS_PTR]
            a3 = mem64[ctx + EC_FILE]
            invoke expr.parse
            if r0 == 0 then
                goto .skip_ret
            end
            mem64[stack + frame.expr_p] = r0
            a0 = ctx
            invoke ext_expect_eol
            a0 = ctx
            a1 = op
            a2 = dst
            a3 = mem64[stack + frame.expr_p]
            a4 = line
            invoke ext_emit_alu_re
            t1 = mem64[ctx + EC_PORTABLE]
            if t1 ~= 0 then
                a1 = r0
                addr_stack @a0, frame.pca
                mem64[a0 + PCA_CTX] = ctx
                t0 = PCHK_K_LOG
                mem64[a0 + PCA_KIND] = t0
                t0 = mem64[stack + frame.expr_p]
                mem64[a0 + PCA_EXPR] = t0
                mem64[a0 + PCA_SLOT] = a1
                t0 = mem64[ctx + EC_W32]
                mem64[a0 + PCA_AUX1] = t0
                t0 = 0
                mem64[a0 + PCA_AUX2] = t0
                mem64[a0 + PCA_LINE] = line
                invoke ext_record_port_check
            end
            goto .ret

        .chk_addsub_const:
            if t0 ~= kyogre.TOK_IDENT then
                goto .adv_single
            end
            a0 = ctx
            a1 = 1
            invoke ext_check_w32
            if r0 == 1 then
                goto .adv_single
            end
            if r0 <s 0 then
                goto .err_rhs
            end
            a0 = ctx
            a1 = 1
            invoke ext_peek_tok
            a0 := r0
            invoke ext_is_eol
            if r0 ~= 0 then
                a0 = ctx
                a1 = mem64[tok + kyogre.TK_TEXT]
                invoke ext_resolve_reg
                if r0 >=s 0 then
                    goto .adv_single
                end
                t1 = mem64[ctx + EC_PORTABLE]
                if t1 ~= 0 then
                    a0 = ctx
                    a1 = mem64[tok + kyogre.TK_TEXT]
                    a2 = line
                    invoke ext_check_unmapped_pin
                    if r0 ~= 0 then
                        goto .skip_ret
                    end
                    a0 = mem64[tok + kyogre.TK_TEXT]
                    invoke ext_is_any_arch_reg
                    if r0 ~= 0 then
                        goto .err_phys_skip
                    end
                end
            end
            a0 = mem64[ctx + EC_TOKS]
            a1 = mem64[ctx + EC_NTOKS]
            a2 = mem64[ctx + EC_POS_PTR]
            a3 = mem64[ctx + EC_FILE]
            invoke expr.parse
            if r0 == 0 then
                goto .skip_ret
            end
            mem64[stack + frame.expr_p] = r0
            a0 = ctx
            invoke ext_expect_eol
            a0 = ctx
            a1 = op
            a2 = dst
            a3 = mem64[stack + frame.expr_p]
            a4 = line
            invoke ext_emit_alu_re
            t1 = mem64[ctx + EC_PORTABLE]
            if t1 ~= 0 then
                addr_stack @a0, frame.pca
                mem64[a0 + PCA_CTX] = ctx
                t0 = PCHK_K_ALU
                mem64[a0 + PCA_KIND] = t0
                t0 = mem64[stack + frame.expr_p]
                mem64[a0 + PCA_EXPR] = t0
                t0 = 0
                mem64[a0 + PCA_SLOT] = t0
                mem64[a0 + PCA_AUX1] = t0
                mem64[a0 + PCA_AUX2] = t0
                mem64[a0 + PCA_LINE] = line
                invoke ext_record_port_check
            end
            goto .ret

        .skip_ret:
            a0 = ctx
            invoke ext_skip_eol
            goto .ret

        .adv_single:
            t0 = mem64[tok + kyogre.TK_KIND]
            if t0 == kyogre.TOK_IDENT then
                a0 = ctx
                a1 = 1
                invoke ext_check_w32
                if r0 <s 0 then
                    goto .err_rhs
                end
                mem64[stack + frame.rhs_w32] = r0
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = 3
                    invoke ext_adv
                    goto .adv_eol
                end
            end
            a0 = ctx
            a1 = 1
            invoke ext_adv
        .adv_eol:
            a0 = ctx
            invoke ext_expect_eol

            if op == kyogre.TOK_PLUS then
                goto .op_addsub
            end
            if op == kyogre.TOK_MINUS then
                goto .op_addsub
            end
            if op == kyogre.TOK_STAR then
                goto .op_bit
            end
            if op == kyogre.TOK_AMP then
                goto .op_bit
            end
            if op == kyogre.TOK_PIPE then
                goto .op_bit
            end
            if op == kyogre.TOK_TILDE then
                goto .op_bit
            end
            goto .op_shift

        .op_addsub:
            t0 = mem64[tok + kyogre.TK_KIND]
            if t0 == kyogre.TOK_IDENT then
                goto .op_reg
            end
            if t0 ~= kyogre.TOK_INT then
                goto .err_imm
            end
            t0 = mem64[tok + kyogre.TK_HI]
            if t0 ~= 0 then
                goto .err_imm_rng
            end
            a3 = mem64[tok + kyogre.TK_LO]
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                if a3 >u 4095 then
                    goto .err_imm_rng
                end
            else
                t0 = mem64[state + kyogre.ST_ARCH]
                if t0 == kyogre.ARCH_AARCH64 then
                    if a3 >u 4095 then
                        t1 = a3
                        t1 &= 0xfff
                        if t1 ~= 0 then
                            goto .err_imm_rng
                        end
                        t1 = a3
                        t1 >>= 12
                        if t1 >u 4095 then
                            goto .err_imm_rng
                        end
                    end
                else
                    movi @t0, 0x7fffffff
                    if a3 >u t0 then
                        goto .err_imm_rng
                    end
                end
            end
            a0 = ctx
            a1 = op
            a2 = dst
            a4 = line
            invoke ext_emit_alu_ri
            goto .ret

        .op_bit:
            t0 = mem64[tok + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_rhs_noskip
            end
        .op_reg:
            a0 = ctx
            a1 = mem64[tok + kyogre.TK_TEXT]
            invoke ext_resolve_reg
            if r0 <s 0 then
                a0 = ctx
                a1 = mem64[tok + kyogre.TK_TEXT]
                a2 = line
                invoke ext_check_unmapped_pin
                if r0 ~= 0 then
                    goto .ret
                end
                t0 = mem64[ctx + EC_PORTABLE]
                if t0 ~= 0 then
                    a0 = mem64[tok + kyogre.TK_TEXT]
                    invoke ext_is_any_arch_reg
                    if r0 ~= 0 then
                        goto .err_phys_noskip
                    end
                end
                goto .err_unk_alias
            end
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                t0 = mem64[ctx + EC_W32]
                t1 = mem64[stack + frame.rhs_w32]
                if t0 ~= t1 then
                    goto .err_rhs_noskip
                end
            end
            a3 = r0
            mem64[stack + frame.expr_p] = a3
            a0 = ctx
            a1 = mem64[tok + kyogre.TK_TEXT]
            a2 = line
            invoke ext_al_read
            a3 = mem64[stack + frame.expr_p]
            a0 = ctx
            a1 = op
            a2 = dst
            a4 = line
            invoke ext_emit_alu_rr
            goto .ret

        .op_shift:
            t0 = mem64[tok + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_INT then
                goto .err_sh
            end
            t0 = mem64[tok + kyogre.TK_HI]
            if t0 ~= 0 then
                goto .err_sh
            end
            a3 = mem64[tok + kyogre.TK_LO]
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                if a3 == 0 then
                    goto .err_sh
                end
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    t1 = 31
                else
                    t1 = 63
                end
                if a3 >u t1 then
                    goto .err_sh
                end
            else
                if a3 >u 63 then
                    goto .err_sh
                end
            end
            a0 = ctx
            a1 = op
            a2 = dst
            a4 = line
            invoke ext_emit_alu_ri
            goto .ret

        .err_phys_skip:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_phys
            invoke ext_err
            goto .skip_ret
        .err_phys_noskip:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_phys
            invoke ext_err
            goto .ret
        .err_unk_alias:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_unk_alias
            invoke ext_err
            goto .ret
        .err_imm:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_imm
            invoke ext_err
            goto .ret
        .err_imm_rng:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_imm_rng
            invoke ext_err
            goto .ret
        .err_sh:
            a0 = ctx
            a1 = line
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                addr.near @a2, ext_m_port_sh
            else
                addr.near @a2, ext_m_bad_sh
            end
            invoke ext_err
            goto .ret
        .err_rhs_noskip:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_rhs
            invoke ext_err
            goto .ret
        .err_rhs:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_rhs
            invoke ext_err
            a0 = ctx
            invoke ext_skip_eol
        .ret:
        end
        ret
    end

// ext_record_expand_note(x0=file, x1=line, x2=phys_reg)
// Records an elided `:=` note for `--expand` (only when ST_SHOW_EXPAND != 0).
// ext_record_expand_note(a0=file, a1=line, a2=phys_reg)
// Records an elided `:=` note for `--expand` (only when ST_SHOW_EXPAND != 0).
ext_record_expand_note:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let file @ abi.s0, line @ abi.s1, preg @ abi.s2, reg_or_cap @ abi.s3, stmt_or_buf @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            t0 = mem64[state + kyogre.ST_SHOW_EXPAND]
            if t0 == 0 then
                goto .ern_ret
            end
            file = a0
            line = a1
            preg = a2

            t0 = mem64[state + kyogre.ST_EXPAND_NOTE_LEN]
            t1 = mem64[state + kyogre.ST_EXPAND_NOTE_CAP]
            if t0 >=s t1 then
                if t1 == 0 then
                    reg_or_cap = 64
                else
                    reg_or_cap = t1
                    reg_or_cap <<= 1
                end
                a0 = reg_or_cap
                t0 = EN_SIZE
                a0 *= t0
                invoke sys.alloc
                stmt_or_buf = r0
                t0 = mem64[state + kyogre.ST_EXPAND_NOTE_LEN]
                if t0 ~= 0 then
                    a1 = mem64[state + kyogre.ST_EXPAND_NOTES]
                    a2 = t0
                    t1 = EN_SIZE
                    a2 *= t1
                    a3 = 0
                    while a3 <s a2 do
                        a4 = mem64[a1 + a3]
                        mem64[stmt_or_buf + a3] = a4
                        a3 += 8
                    end
                end
                mem64[state + kyogre.ST_EXPAND_NOTES] = stmt_or_buf
                mem64[state + kyogre.ST_EXPAND_NOTE_CAP] = reg_or_cap
            end

            reg_or_cap = mem64[state + kyogre.ST_ACT_REG]
            if reg_or_cap >=s 0 then
                a0 = reg_or_cap
                invoke core.reg_ptr
                stmt_or_buf = mem64[r0 + kyogre.RG_STMT_LEN]
            else
                stmt_or_buf = mem64[state + kyogre.ST_STMT_LEN]
            end

            t0 = mem64[state + kyogre.ST_EXPAND_NOTE_LEN]
            a1 = mem64[state + kyogre.ST_EXPAND_NOTES]
            t1 = t0
            a2 = EN_SIZE
            t1 *= a2
            a1 += t1
            t0 += 1
            mem64[state + kyogre.ST_EXPAND_NOTE_LEN] = t0
            mem64[a1 + EN_REG_IDX] = reg_or_cap
            mem64[a1 + EN_STMT_IDX] = stmt_or_buf
            mem64[a1 + EN_FILE] = file
            mem64[a1 + EN_LINE] = line
            mem64[a1 + EN_REG] = preg
        .ern_ret:
        end
        ret
    end

// ext_emit_one_note(a0=ExpandNote*)
ext_emit_one_note:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let note @ abi.s0, col_start @ abi.s1, rname @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            note = a0
            a0 = '\t'
            invoke sys.out_push_byte
            col_start = mem64[state + kyogre.ST_OUT_LEN]
            addr.near @a0, ext_s_eon_pfx
            invoke sys.out_cstr
            a0 = mem64[note + EN_REG]
            a1 = 0
            invoke ext_phys_reg_name
            rname = r0
            a0 := r0
            invoke sys.out_cstr
            addr.near @a0, ext_s_eon_eq
            invoke sys.out_cstr
            a0 = rname
            invoke sys.out_cstr
            // Pad to 28 bytes from col_start
            a2 = mem64[state + kyogre.ST_OUT_LEN]
            a2 -= col_start
            a1 = 28
            if a2 <s a1 then
                a1 -= a2
                a0 = ' '
                invoke sys.out_fill
            end
            addr.near @a0, ext_s_eon_cmt
            invoke sys.out_cstr
            a0 = mem64[note + EN_FILE]
            if a0 ~= 0 then
                invoke debug_info.map_path
                a0 := r0
            else
                addr.near @a0, ext_s_eon_mem
            end
            invoke sys.out_cstr
            a0 = ':'
            invoke sys.out_push_byte
            a0 = mem64[note + EN_LINE]
            invoke sys.out_dec
            a0 = '\n'
            invoke sys.out_push_byte
        end
        ret
    end

// ext_flush_notes_at(a0=reg_idx, a1=stmt_idx, a2=printed_flags)
ext_flush_notes_at:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, t1 @ abi.t1
        let ridx @ abi.s0, sidx @ abi.s1, flags_p @ abi.s2, i @ abi.s3, nlen @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ridx = a0
            sidx = a1
            flags_p = a2
            i = 0
            nlen = mem64[state + kyogre.ST_EXPAND_NOTE_LEN]
            while i <s nlen do
                t0 = mem8[flags_p + i]
                if t0 == 0 then
                    a0 = mem64[state + kyogre.ST_EXPAND_NOTES]
                    t0 = i
                    t1 = EN_SIZE
                    t0 *= t1
                    a0 += t0
                    t0 = mem64[a0 + EN_REG_IDX]
                    if t0 == ridx then
                        t0 = mem64[a0 + EN_STMT_IDX]
                        if t0 == sidx then
                            t0 = 1
                            mem8[flags_p + i] = t0
                            invoke ext_emit_one_note
                        end
                    end
                end
                i += 1
            end
        end
        ret
    end

// write_expand_with_notes()
// Wrapper: calls write_expand_with_notes_to(0) to print to stdout.
write_expand_with_notes:
    do
        let a0 @ abi.arg0
        a0 = 0
        tail_invoke write_expand_with_notes_to
    end

align 4
// write_expand_with_notes_to(arg0=out_path_or_0) -> ret0=0 on success, non-zero on write error
// Interleaves elided `:=` notes with `core_emit.we_emit_one_stmt` for `expand`.
write_expand_with_notes_to:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let i @ abi.s0, nlen @ abi.s1, reg_p @ abi.s2, j @ abi.s3, slen @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bin_copy: u64, bin_len: u64, printed: u64, stmts_p: u64, out_path: u64, ret_val: u64), align 16
            mem64[stack + frame.out_path] = a0
            i = mem64[state + kyogre.ST_OUT_BUF]
            nlen = mem64[state + kyogre.ST_OUT_LEN]
            mem64[stack + frame.bin_len] = nlen

            // Snapshot binary bytes into arena before reusing ST_OUT_BUF for stdout text
            a0 = nlen
            invoke sys.alloc
            mem64[stack + frame.bin_copy] = r0
            a1 = i
            a2 = nlen
            a3 = r0
            while a2 >=u 8 do
                t0 = mem64[a1]
                mem64[a3] = t0
                a1 += 8
                a3 += 8
                a2 -= 8
            end
            while a2 ~= 0 do
                t0 = mem8[a1]
                mem8[a3] = t0
                a1 += 1
                a3 += 1
                a2 -= 1
            end
            t0 = 0
            mem64[state + kyogre.ST_OUT_LEN] = t0

            // Allocate zeroed printed_flags[ST_EXPAND_NOTE_LEN]
            a0 = mem64[state + kyogre.ST_EXPAND_NOTE_LEN]
            invoke sys.alloc
            mem64[stack + frame.printed] = r0
            a1 = 0
            a2 = mem64[state + kyogre.ST_EXPAND_NOTE_LEN]
            t0 = 0
            while a1 <s a2 do
                mem8[r0 + a1] = t0
                a1 += 1
            end

            t0 = mem64[state + kyogre.ST_OUT_FMT]
            if t0 ~= kyogre.FMT_ELF64_OBJ then
                // Flat binary mode: walk i = 0 .. ST_STMT_LEN (inclusive for trailing notes)
                i = 0
                nlen = mem64[state + kyogre.ST_STMT_LEN]
                while i <=s nlen do
                    a0 = -1
                    a1 = i
                    a2 = mem64[stack + frame.printed]
                    invoke ext_flush_notes_at
                    if i <s nlen then
                        a0 = i
                        invoke core.stmt_ptr
                        a0 := r0
                        a1 = mem64[stack + frame.bin_copy]
                        a2 = mem64[stack + frame.bin_len]
                        a3 = mem64[state + kyogre.ST_ORG]
                        invoke core_emit.we_emit_one_stmt
                    end
                    i += 1
                end
                // Flush any remaining unprinted notes (e.g., from region+emit in raw mode)
                i = 0
                nlen = mem64[state + kyogre.ST_EXPAND_NOTE_LEN]
                reg_p = mem64[stack + frame.printed]
                while i <s nlen do
                    t0 = mem8[reg_p + i]
                    if t0 == 0 then
                        a0 = mem64[state + kyogre.ST_EXPAND_NOTES]
                        t0 = i
                        t1 = EN_SIZE
                        t0 *= t1
                        a0 += t0
                        invoke ext_emit_one_note
                    end
                    i += 1
                end
            else
                // ELF64 object mode: walk each emitted region's RG_STMTS[0..RG_STMT_LEN]
                i = 0
                nlen = mem64[state + kyogre.ST_REG_LEN]
                while i <s nlen do
                    a0 = i
                    invoke core.reg_ptr
                    reg_p = r0
                    t0 = mem64[reg_p + kyogre.RG_EMITTED]
                    if t0 ~= 0 then
                        t0 = mem64[reg_p + kyogre.RG_STMTS]
                        mem64[stack + frame.stmts_p] = t0
                        slen = mem64[reg_p + kyogre.RG_STMT_LEN]
                        j = 0
                        while j <=s slen do
                            a0 = i
                            a1 = j
                            a2 = mem64[stack + frame.printed]
                            invoke ext_flush_notes_at
                            if j <s slen then
                                a0 = j
                                t0 = kyogre.SN_SIZE
                                a0 *= t0
                                t0 = mem64[stack + frame.stmts_p]
                                a0 += t0
                                a1 = mem64[reg_p + kyogre.RG_DATA_BUF]
                                a2 = mem64[reg_p + kyogre.RG_DATA_LEN]
                                a3 = 0
                                invoke core_emit.we_emit_one_stmt
                            end
                            j += 1
                        end
                    end
                    i += 1
                end
            end

            t0 = 0
            mem64[stack + frame.ret_val] = t0
            a0 = mem64[stack + frame.out_path]
            t1 = 0
            if a0 ~= 0 then
                t0:32 = mem8[a0]
                if t0:32 == '-' then
                    t0:32 = mem8[a0 + 1]
                    if t0:32 == 0 then
                        t1 = 1
                    end
                end
            else
                t1 = 1
            end
            if t1 ~= 0 then
                a2 = mem64[state + kyogre.ST_OUT_LEN]
                if a2 ~= 0 then
                    a0 = 1
                    a1 = mem64[state + kyogre.ST_OUT_BUF]
                    invoke sys.write_fd
                end
            else
                a1 = mem64[state + kyogre.ST_OUT_BUF]
                a2 = mem64[state + kyogre.ST_OUT_LEN]
                invoke sys.write_file
                mem64[stack + frame.ret_val] = r0
            end

            a1 = mem64[stack + frame.bin_copy]
            a2 = mem64[stack + frame.bin_len]
            a3 = mem64[state + kyogre.ST_OUT_BUF]
            mem64[state + kyogre.ST_OUT_LEN] = a2
            while a2 >=u 8 do
                t0 = mem64[a1]
                mem64[a3] = t0
                a1 += 8
                a3 += 8
                a2 -= 8
            end
            while a2 ~= 0 do
                t0 = mem8[a1]
                mem8[a3] = t0
                a1 += 1
                a3 += 1
                a2 -= 1
            end
            r0 = mem64[stack + frame.ret_val]
        end
        ret
    end

// ext_parse_elide_copy(a0=ctx, a1=dst_name, a2=line)
// Parses `d := s` and `d:32 := s:32` (static-binding-elided copy).
ext_parse_elide_copy:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, dname @ abi.s1, line @ abi.s2, dreg @ abi.s3, rname_or_sreg @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ctx = a0
            dname = a1
            line = a2

            // Restricted to `do portable` blocks
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 == 0 then
                a0 = ctx
                a1 = line
                addr.near @a2, ext_m_coloneq_np
                invoke ext_err
                a0 = ctx
                invoke ext_skip_eol
                goto .ec_ret
            end
            a0 = ctx
            t0 = mem64[ctx + EC_W32]
            if t0 ~= 0 then
                a1 = 4
            else
                a1 = 2
            end
            invoke ext_adv

            a0 = ctx
            a1 = dname
            invoke ext_resolve_reg
            if r0 <s 0 then
                a0 = ctx
                a1 = dname
                a2 = line
                invoke ext_check_unmapped_pin
                if r0 ~= 0 then
                    goto .ec_skip
                end
                a0 = dname
                invoke ext_is_any_arch_reg
                if r0 ~= 0 then
                    goto .ec_err_phys
                end
                a0 = ctx
                a1 = line
                addr.near @a2, ext_m_bad_dst
                invoke ext_err
                goto .ec_skip
            end
            dreg = r0

            // RHS must be IDENT (not qualified mod.CONST)
            a0 = ctx
            a1 = 0
            invoke ext_peek_tok
            if r0 == 0 then
                goto .ec_err_rhs
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .ec_err_rhs
            end
            rname_or_sreg = mem64[r0 + kyogre.TK_TEXT]
            a0 = ctx
            a1 = 1
            invoke ext_peek_tok
            if r0 ~= 0 then
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_DOT then
                    goto .ec_err_rhs
                end
            end
            a0 = ctx
            a1 = rname_or_sreg
            invoke ext_resolve_reg
            if r0 <s 0 then
                a0 = ctx
                a1 = rname_or_sreg
                a2 = line
                invoke ext_check_unmapped_pin
                if r0 ~= 0 then
                    goto .ec_skip
                end
                a0 = rname_or_sreg
                invoke ext_is_any_arch_reg
                if r0 ~= 0 then
                    goto .ec_err_phys
                end
                goto .ec_err_rhs
            end
            a3 = rname_or_sreg
            rname_or_sreg = r0
            a0 = ctx
            a1 = dname
            a2 = a3
            a3 = line
            invoke ext_al_copy

            // Check matching :32 width
            a0 = ctx
            a1 = 1
            invoke ext_check_w32
            if r0 <s 0 then
                goto .ec_err_rhs
            end
            t0 = mem64[ctx + EC_W32]
            if r0 ~= t0 then
                goto .ec_err_rhs
            end
            if r0 ~= 0 then
                a1 = 3
            else
                a1 = 1
            end
            a0 = ctx
            invoke ext_adv
            a0 = ctx
            invoke ext_expect_eol

            // Track 64-bit handoff / 32-bit copy for alias-clobber check
            // (rname_or_sreg holds sreg now; peek previous token or save sname)
            t0 = mem64[ctx + EC_W32]
            if t0 == 0 then
                if dreg == rname_or_sreg then
                    a0 = mem64[ctx + EC_FILE]
                    a1 = line
                    a2 = dreg
                    invoke ext_record_expand_note
                    goto .ec_ret
                end
            end
            a0 = ctx
            a1 = dreg
            a2 = rname_or_sreg
            a3 = line
            invoke ext_emit_copy
            goto .ec_ret

        .ec_err_phys:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_phys
            invoke ext_err
            goto .ec_skip
        .ec_err_rhs:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_rhs
            invoke ext_err
        .ec_skip:
            a0 = ctx
            invoke ext_skip_eol
        .ec_ret:
            t0 = 0
            mem64[ctx + EC_W32] = t0
        end
        ret
    end

// parse_compound(a0=ctx, a1=dst_name, a2=binop_tok, a3=line)
// Already checked: tok[0]=IDENT(dst_name), [':', 32], compound_op
ext_parse_compound:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, dname @ abi.s1, binop @ abi.s2, line @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = a0
            dname = a1
            binop = a2
            line = a3

            t0 = mem64[ctx + EC_W32]
            if t0 ~= 0 then
                a1 = 4
            else
                a1 = 2
            end
            invoke ext_adv

            a0 = ctx
            a1 = dname
            invoke ext_resolve_reg
            if r0 <s 0 then
                a0 = ctx
                a1 = dname
                a2 = line
                invoke ext_check_unmapped_pin
                if r0 == 0 then
                    t0 = mem64[ctx + EC_PORTABLE]
                    if t0 ~= 0 then
                        a0 = dname
                        invoke ext_is_any_arch_reg
                        if r0 ~= 0 then
                            a0 = ctx
                            a1 = line
                            addr.near @a2, ext_m_port_phys
                            invoke ext_err
                            goto .cmp_skip
                        end
                    end
                    a0 = ctx
                    a1 = line
                    addr.near @a2, ext_m_bad_dst
                    invoke ext_err
                end
            .cmp_skip:
                a0 = ctx
                invoke ext_skip_eol
                goto .ret
            end

            a1 = r0
            a0 = ctx
            a2 = binop
            a3 = line
            // Compound op reads dname (and rhs inside ext_parse_binop_rhs) then writes dname
            mem64[ctx + EC_LAST_AT] = a1
            a0 = ctx
            a1 = dname
            a2 = line
            invoke ext_al_read
            a0 = ctx
            a1 = mem64[ctx + EC_LAST_AT]
            a2 = binop
            a3 = line
            invoke ext_parse_binop_rhs
            a0 = ctx
            a1 = dname
            a2 = line
            invoke ext_al_write
        .ret:
            t0 = 0
            mem64[ctx + EC_W32] = t0
        end
        ret
    end

// parse_assign(a0=ctx, a1=dst_name, a2=line)
// Already checked: tok[0]=IDENT(dst_name), [':', 32], TOK_EQ
ext_parse_assign:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
        let ctx @ abi.s0, dname @ abi.s1, line @ abi.s2, dreg @ abi.s3, cur @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(uop: u64, aux1: u64, aux2: u64, dother: u64, rother: u64, ma: ExtMemArgs, pca: PortCheckArgs), align 16
            ctx = a0
            dname = a1
            line = a2

            t0 = mem64[ctx + EC_W32]
            if t0 ~= 0 then
                a1 = 4
            else
                a1 = 2
            end
            invoke ext_adv

            a0 = ctx
            a1 = dname
            invoke ext_resolve_reg
            if r0 <s 0 then
                a0 = ctx
                a1 = dname
                a2 = line
                invoke ext_check_unmapped_pin
                if r0 ~= 0 then
                    goto .skip_ret
                end
                t0 = mem64[ctx + EC_PORTABLE]
                if t0 ~= 0 then
                    a0 = dname
                    invoke ext_is_any_arch_reg
                    if r0 ~= 0 then
                        goto .err_phys
                    end
                end
                goto .err_dst
            end
            dreg = r0
            mem64[stack + frame.dother] = r1

            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_rhs
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_NEWLINE then
                goto .err_rhs
            end
            if t0 == kyogre.TOK_EOF then
                goto .err_rhs
            end

            // Case 1c: Unary in-place `d = -d` / `d = ~d` (and `:32` views)
            if t0 == kyogre.TOK_MINUS then
                goto .try_unary
            end
            if t0 == kyogre.TOK_TILDE then
                goto .try_unary
            end
            if t0 ~= kyogre.TOK_IDENT then
                goto .rhs_imm
            end
            cur = mem64[r0 + kyogre.TK_TEXT]
            goto .chk_load

        .try_unary:
            mem64[stack + frame.uop] = t0
            a0 = ctx
            a1 = 1
            invoke ext_peek_tok
            if r0 == 0 then
                goto .rhs_imm
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .rhs_imm
            end
            cur = mem64[r0 + kyogre.TK_TEXT]
            a0 = ctx
            a1 = 2
            invoke ext_peek_tok
            if r0 ~= 0 then
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_DOT then
                    goto .rhs_imm
                end
            end
            a0 = ctx
            a1 = cur
            invoke ext_resolve_reg
            if r0 <s 0 then
                t0 = mem64[ctx + EC_PORTABLE]
                if t0 ~= 0 then
                    a0 = cur
                    invoke ext_is_any_arch_reg
                    if r0 ~= 0 then
                        goto .err_phys
                    end
                end
                goto .rhs_imm
            end
            mem64[stack + frame.aux1] = r0
            mem64[stack + frame.rother] = r1
            a0 = ctx
            a1 = 2
            invoke ext_check_w32
            if r0 <s 0 then
                goto .err_rhs
            end
            mem64[stack + frame.aux2] = r0
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                t1 = mem64[ctx + EC_W32]
                if t1 ~= r0 then
                    goto .err_rhs
                end
            end
            t0 = mem64[stack + frame.aux1]
            if t0 ~= dreg then
                goto .err_unary_inplace
            end
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                t0 = mem64[stack + frame.rother]
                t1 = mem64[stack + frame.dother]
                if t0 ~= t1 then
                    goto .err_unary_inplace
                end
            end
            t0 = mem64[stack + frame.aux2]
            if t0 ~= 0 then
                a1 = 4
            else
                a1 = 2
            end
            a0 = ctx
            invoke ext_adv
            a0 = ctx
            invoke ext_expect_eol
            a0 = ctx
            a1 = mem64[stack + frame.uop]
            a2 = dreg
            a3 = line
            invoke ext_emit_unary
            a0 = ctx
            a1 = cur
            a2 = line
            invoke ext_al_read
            a0 = ctx
            a1 = dname
            a2 = line
            invoke ext_al_write
            goto .ret

        .chk_load:
            // Case 1: Load `d = [s]memW[p {+- off | + idx [* S]}]`
            a0 = cur
            invoke ext_mem_width
            if r0 ~= 0 then
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    if r0 == 8 then
                        goto .err_rhs
                    end
                    if r1 ~= 0 then
                        goto .err_rhs
                    end
                end
                a0 = ctx
                a1 = line
                addr_stack @a2, frame.ma
                invoke ext_parse_mem_access
                if r0 == 0 then
                    goto .skip_ret
                end
                a0 = ctx
                invoke ext_expect_eol
                addr_stack @a0, frame.ma
                mem64[a0 + EMA_CTX] = ctx
                mem64[a0 + EMA_REG] = dreg
                mem64[a0 + EMA_LINE] = line
                invoke ext_emit_load
                a0 = ctx
                a1 = dname
                a2 = line
                invoke ext_al_write
                goto .ret
            end

            // Case 1b: `d = sext8/16/32(s)` / `d = zext8/16(s)`
            a0 = cur
            invoke ext_extend_kind
            if r0 ~= 0 then
                mem64[stack + frame.aux1] = r0
                mem64[stack + frame.aux2] = r1
                t0 = mem64[ctx + EC_W32]
                if t0 ~= 0 then
                    if r1 ~= 0 then
                        if r0 == 32 then
                            goto .err_rhs
                        end
                    end
                end
                a0 = ctx
                a1 = 1
                invoke ext_adv
                a0 = ctx
                invoke ext_cur_tok
                if r0 == 0 then
                    goto .err_rhs
                end
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 ~= kyogre.TOK_LPAREN then
                    goto .err_rhs
                end
                a0 = ctx
                a1 = 1
                invoke ext_adv
                a0 = ctx
                invoke ext_cur_tok
                if r0 == 0 then
                    goto .err_rhs
                end
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 ~= kyogre.TOK_IDENT then
                    goto .err_rhs
                end
                cur = mem64[r0 + kyogre.TK_TEXT]
                a0 = ctx
                a1 = cur
                invoke ext_resolve_reg
                if r0 <s 0 then
                    t0 = mem64[ctx + EC_PORTABLE]
                    if t0 ~= 0 then
                        a0 = cur
                        invoke ext_is_any_arch_reg
                        if r0 ~= 0 then
                            goto .err_phys
                        end
                    end
                    goto .err_rhs
                end
                mem64[stack + frame.uop] = r0
                a0 = ctx
                a1 = 1
                invoke ext_adv
                a0 = ctx
                invoke ext_cur_tok
                if r0 == 0 then
                    goto .err_rhs
                end
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 ~= kyogre.TOK_RPAREN then
                    goto .err_rhs
                end
                a0 = ctx
                a1 = 1
                invoke ext_adv
                a0 = ctx
                invoke ext_expect_eol
                a0 = ctx
                a1 = dreg
                a2 = mem64[stack + frame.uop]
                a3 = mem64[stack + frame.aux1]
                a4 = mem64[stack + frame.aux2]
                a5 = line
                invoke ext_emit_extend
                a0 = ctx
                a1 = cur
                a2 = line
                invoke ext_al_read
                a0 = ctx
                a1 = dname
                a2 = line
                invoke ext_al_write
                goto .ret
            end

            // If next token is '.', this is a qualified constant (mod.CONST) -> Case 4 imm load
            a0 = ctx
            a1 = 1
            invoke ext_peek_tok
            if r0 ~= 0 then
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_DOT then
                    goto .rhs_imm
                end
            end

            a0 = ctx
            a1 = cur
            invoke ext_resolve_reg
            if r0 <s 0 then
                a0 = ctx
                a1 = cur
                a2 = line
                invoke ext_check_unmapped_pin
                if r0 ~= 0 then
                    goto .skip_ret
                end
                t0 = mem64[ctx + EC_PORTABLE]
                if t0 ~= 0 then
                    a0 = cur
                    invoke ext_is_any_arch_reg
                    if r0 ~= 0 then
                        goto .err_phys
                    end
                end
                goto .rhs_imm
            end
            mem64[stack + frame.aux1] = r0
            mem64[stack + frame.rother] = r1

            a0 = ctx
            a1 = 1
            invoke ext_check_w32
            if r0 <s 0 then
                goto .err_rhs
            end
            mem64[stack + frame.aux2] = r0
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                t1 = mem64[ctx + EC_W32]
                if t1 ~= r0 then
                    goto .err_rhs
                end
            end
            if r0 ~= 0 then
                a1 = 3
            else
                a1 = 1
            end
            a0 = ctx
            invoke ext_peek_tok
            mem64[stack + frame.uop] = r0
            a0 := r0
            invoke ext_is_eol
            if r0 ~= 0 then
                // Case 2: Copy `d = s` (emits move even if d == s)
                t0 = mem64[stack + frame.aux2]
                if t0 ~= 0 then
                    a1 = 3
                else
                    a1 = 1
                end
                a0 = ctx
                invoke ext_adv
                a0 = ctx
                invoke ext_expect_eol
                a0 = ctx
                a1 = dreg
                a2 = mem64[stack + frame.aux1]
                a3 = line
                invoke ext_emit_copy
                a0 = ctx
                a1 = dname
                a2 = cur
                a3 = line
                invoke ext_al_copy
                goto .ret
            end

            // Case 3: Two-address binary op `d = d op rhs`
            t0 = mem64[stack + frame.aux1]
            if t0 ~= dreg then
                goto .err_twoaddr
            end
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                t0 = mem64[stack + frame.rother]
                t1 = mem64[stack + frame.dother]
                if t0 ~= t1 then
                    goto .err_twoaddr
                end
            end
            t0 = mem64[stack + frame.uop]
            t0 = mem64[t0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_CARET then
                t0 = kyogre.TOK_TILDE
            end
            mem64[stack + frame.uop] = t0
            if t0 ~= kyogre.TOK_PLUS then
                if t0 ~= kyogre.TOK_MINUS then
                    if t0 ~= kyogre.TOK_STAR then
                        if t0 ~= kyogre.TOK_AMP then
                            if t0 ~= kyogre.TOK_PIPE then
                                if t0 ~= kyogre.TOK_TILDE then
                                    if t0 ~= kyogre.TOK_SHL then
                                        if t0 ~= kyogre.TOK_SHR then
                                            goto .err_rhs
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            t0 = mem64[stack + frame.aux2]
            if t0 ~= 0 then
                a1 = 4
            else
                a1 = 2
            end
            a0 = ctx
            invoke ext_adv
            a0 = ctx
            a1 = dname
            a2 = line
            invoke ext_al_read
            a0 = ctx
            a1 = dreg
            a2 = mem64[stack + frame.uop]
            a3 = line
            invoke ext_parse_binop_rhs
            a0 = ctx
            a1 = dname
            a2 = line
            invoke ext_al_write
            goto .ret

        .rhs_imm:
            // Case 4: Immediate / named constant load `d = k` -> single native `mov`
            a0 = mem64[ctx + EC_TOKS]
            a1 = mem64[ctx + EC_NTOKS]
            a2 = mem64[ctx + EC_POS_PTR]
            a3 = mem64[ctx + EC_FILE]
            invoke expr.parse
            if r0 == 0 then
                goto .skip_ret
            end
            cur = r0
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                addr_stack @a0, frame.pca
                mem64[a0 + PCA_CTX] = ctx
                t0 = PCHK_K_MOV
                mem64[a0 + PCA_KIND] = t0
                mem64[a0 + PCA_EXPR] = cur
                t0 = 0
                mem64[a0 + PCA_SLOT] = t0
                mem64[a0 + PCA_AUX1] = t0
                mem64[a0 + PCA_AUX2] = t0
                mem64[a0 + PCA_LINE] = line
                invoke ext_record_port_check
            end
            a0 = ctx
            invoke ext_expect_eol
            a0 = ctx
            a1 = dreg
            a2 = cur
            a3 = line
            invoke ext_emit_mov_imm
            a0 = ctx
            a1 = dname
            a2 = line
            invoke ext_al_write
            goto .ret

        .err_phys:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_phys
            invoke ext_err
            goto .skip_ret
        .err_dst:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_dst
            invoke ext_err
            goto .skip_ret
        .err_twoaddr:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_twoaddr
            invoke ext_err
            goto .skip_ret
        .err_unary_inplace:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_unary_inplace
            invoke ext_err
            goto .skip_ret
        .err_rhs:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_rhs
            invoke ext_err
        .skip_ret:
            a0 = ctx
            invoke ext_skip_eol
        .ret:
            t0 = 0
            mem64[ctx + EC_W32] = t0
        end
        ret
    end

// parse_label_target(a0=ctx, a1=line) -> r0=Expr* (or 0 on error; does NOT consume EOL)
ext_parse_label_target:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, tok @ abi.s2, sym @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = a0
            line = a1

            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_tgt
            end
            tok = r0
            t0 = mem64[tok + kyogre.TK_KIND]
            if t0 == kyogre.TOK_DOT_IDENT then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                a0 = kyogre.EXPR_LOCAL
                a1 = line
                a2 = mem64[ctx + EC_FILE]
                invoke expr.make_node
                t0 = mem64[tok + kyogre.TK_TEXT]
                mem64[r0 + kyogre.EX_B] = t0
                goto .ret
            end
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_tgt
            end

            // Check mod.name
            a0 = ctx
            a1 = 1
            invoke ext_peek_tok
            if r0 ~= 0 then
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_DOT then
                    a0 = ctx
                    a1 = 2
                    invoke ext_peek_tok
                    if r0 == 0 then
                        goto .err_tgt
                    end
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 ~= kyogre.TOK_IDENT then
                        goto .err_tgt
                    end
                    sym = mem64[r0 + kyogre.TK_TEXT]
                    a0 = ctx
                    a1 = 3
                    invoke ext_adv
                    a0 = kyogre.EXPR_QUAL
                    a1 = line
                    a2 = mem64[ctx + EC_FILE]
                    invoke expr.make_node
                    t0 = mem64[tok + kyogre.TK_TEXT]
                    mem64[r0 + kyogre.EX_A] = t0
                    mem64[r0 + kyogre.EX_B] = sym
                    goto .ret
                end
            end

            sym = mem64[tok + kyogre.TK_TEXT]
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                a0 = sym
                invoke ext_is_any_arch_reg
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = line
                    addr.near @a2, ext_m_port_phys
                    invoke ext_err
                    r0 = 0
                    goto .ret
                end
            end
            a0 = sym
            invoke core.is_reserved
            if r0 ~= 0 then
                goto .err_tgt
            end
            a0 = sym
            invoke ext_is_syntax_word
            if r0 ~= 0 then
                goto .err_tgt
            end
            a0 = ctx
            a1 = sym
            invoke ext_find_alias
            if r0 >=s 0 then
                goto .err_tgt
            end

            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = kyogre.EXPR_SYM
            a1 = line
            a2 = mem64[ctx + EC_FILE]
            invoke expr.make_node
            mem64[r0 + kyogre.EX_B] = sym
            goto .ret

        .err_tgt:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_goto
            invoke ext_err
            r0 = 0
        .ret:
        end
        ret
    end

// parse_invoke(a0=ctx, a1=line) -> emits native `call <target>` (x86-64) or `bl <target>` (AArch64)
ext_parse_invoke:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, tgt @ abi.s2, insn @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = a0
            line = a1
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                t0 = mem64[ctx + EC_FRAME]
                if t0 ~= 0 then
                    t0 = mem64[t0 + frames.FR_CALL_ALIGN]
                    if t0 == 0 then
                        a0 = ctx
                        a1 = line
                        addr.near @a2, ext_m_port_align
                        invoke ext_err
                        goto .inv_fail
                    end
                end
            end
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            a1 = line
            invoke ext_parse_label_target
            if r0 == 0 then
                goto .inv_fail
            end
            tgt = r0
            a0 = ctx
            invoke ext_expect_eol
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                a0 = ctx
                addr.near @a1, ext_mn_call
                a2 = 1
                a3 = line
                invoke ext_alloc_x86
                insn = r0
                a0 = insn
                a0 += x86_enc.XI_OPS
                a1 = tgt
                a2 = line
                invoke ext_xop_imm
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            else
                a0 = ctx
                addr.near @a1, ext_mn_bl
                a2 = 1
                a3 = line
                invoke ext_alloc_a64
                insn = r0
                a0 = insn
                a0 += a64_enc.AI_OPS
                a1 = tgt
                a2 = line
                invoke ext_aop_imm
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            end
            a0 = ctx
            invoke ext_al_clear
            goto .inv_ret
        .inv_fail:
            a0 = ctx
            invoke ext_skip_eol
        .inv_ret:
        end
        ret
    end

// parse_goto(a0=ctx, a1=line)
ext_parse_goto:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, tgt @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            ctx = a0
            line = a1
            a1 = 1
            invoke ext_adv
            a0 = ctx
            a1 = line
            invoke ext_parse_label_target
            if r0 == 0 then
                a0 = ctx
                invoke ext_skip_eol
                goto .ret
            end
            tgt = r0
            a0 = ctx
            invoke ext_expect_eol
            a0 = ctx
            a1 = tgt
            a2 = line
            invoke ext_emit_jump_expr
            a0 = 64
            mem64[ctx + EC_AL_MASK] = a0
        .ret:
        end
        ret
    end

// ---- Structured Control Flow ----

// parse_if(a0=ctx, a1=line)
// if g then A [elseif g_i then A_i]* [else E] end
ext_parse_if:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, exit_lbl @ abi.s2, had_multi @ abi.s3, next_lbl @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(grd: ExtGuard, stop_r: u64, al_entry: u64, al_exit: u64, al_wr_entry: u64, al_wr_exit: u64), align 16
            ctx = a0
            line = a1
            a1 = 1
            invoke ext_adv

            a0 = mem64[ctx + EC_AL_MASK]
            mem64[stack + frame.al_entry] = a0
            a0 = 64
            mem64[stack + frame.al_exit] = a0
            a0 = 0
            a1 = mem64[ctx + EC_AL_WNAME]
            if a1 ~= 0 then
                a1 = mem64[ctx + EC_LOOP_LEN]
                if a1 >s 0 then
                    a1 -= 1
                    a1 <<= 7
                    t0 = mem64[ctx + EC_AL_LOOPS]
                    t0 += a1
                    a0 = mem64[t0 + ALF_WRITTEN]
                end
            end
            mem64[stack + frame.al_wr_entry] = a0
            a0 = 63
            mem64[stack + frame.al_wr_exit] = a0

            a0 = ctx
            a1 = line
            invoke ext_new_priv
            exit_lbl = r0
            had_multi = 0

        .arm_guard:
            a0 = mem64[stack + frame.al_entry]
            mem64[ctx + EC_AL_MASK] = a0
            a1 = mem64[ctx + EC_AL_WNAME]
            if a1 ~= 0 then
                a1 = mem64[ctx + EC_LOOP_LEN]
                if a1 >s 0 then
                    a1 -= 1
                    a1 <<= 7
                    t0 = mem64[ctx + EC_AL_LOOPS]
                    t0 += a1
                    a0 = mem64[stack + frame.al_wr_entry]
                    mem64[t0 + ALF_WRITTEN] = a0
                end
            end
            a0 = ctx
            addr_stack @a1, frame.grd
            addr.near @a2, ext_kw_then
            a3 = line
            invoke ext_parse_guard
            if r0 == 0 then
                goto .ret
            end

            a0 = ctx
            a1 = line
            invoke ext_new_priv
            next_lbl = r0
            a0 = ctx
            addr_stack @a1, frame.grd
            a2 = next_lbl
            a3 = line
            invoke ext_emit_false_branch

            a0 = ctx
            invoke ext_push_scope
            a0 = ctx
            a1 = STOP_END | STOP_ELSEIF | STOP_ELSE
            invoke ext_parse_block
            mem64[stack + frame.stop_r] = r0
            a0 = ctx
            invoke ext_pop_scope

            a0 = mem64[stack + frame.al_exit]
            a1 = mem64[ctx + EC_AL_MASK]
            invoke ext_al_join
            mem64[stack + frame.al_exit] = r0

            // Track must-written slots across live arms for enclosing loop frame
            a1 = mem64[ctx + EC_AL_WNAME]
            if a1 ~= 0 then
                a0 = mem64[ctx + EC_AL_MASK]
                a0 &= 64
                if a0 == 0 then
                    a1 = mem64[ctx + EC_LOOP_LEN]
                    if a1 >s 0 then
                        a1 -= 1
                        a1 <<= 7
                        t0 = mem64[ctx + EC_AL_LOOPS]
                        t0 += a1
                        a0 = mem64[t0 + ALF_WRITTEN]
                        t1 = mem64[stack + frame.al_wr_exit]
                        t1 &= a0
                        mem64[stack + frame.al_wr_exit] = t1
                    end
                end
            end

            a0 = mem64[stack + frame.stop_r]
            if a0 == STOP_END then
                a0 = ctx
                a1 = next_lbl
                a2 = line
                invoke ext_place_priv
                if had_multi ~= 0 then
                    a0 = ctx
                    a1 = exit_lbl
                    a2 = line
                    invoke ext_place_priv
                end
                // No `else` branch -> join fallthrough entry state & restore entry must-written
                a0 = mem64[stack + frame.al_exit]
                a1 = mem64[stack + frame.al_entry]
                invoke ext_al_join
                mem64[ctx + EC_AL_MASK] = r0
                a1 = mem64[ctx + EC_AL_WNAME]
                if a1 ~= 0 then
                    a1 = mem64[ctx + EC_LOOP_LEN]
                    if a1 >s 0 then
                        a1 -= 1
                        a1 <<= 7
                        t0 = mem64[ctx + EC_AL_LOOPS]
                        t0 += a1
                        a0 = mem64[stack + frame.al_wr_entry]
                        mem64[t0 + ALF_WRITTEN] = a0
                    end
                end
            elseif a0 == STOP_ELSEIF then
                had_multi = 1
                a0 = ctx
                a1 = exit_lbl
                a2 = line
                invoke ext_emit_jump_priv
                a0 = ctx
                a1 = next_lbl
                a2 = line
                invoke ext_place_priv
                goto .arm_guard
            elseif a0 == STOP_ELSE then
                had_multi = 1
                a0 = ctx
                a1 = exit_lbl
                a2 = line
                invoke ext_emit_jump_priv
                a0 = ctx
                a1 = next_lbl
                a2 = line
                invoke ext_place_priv
                a0 = mem64[stack + frame.al_entry]
                mem64[ctx + EC_AL_MASK] = a0
                a1 = mem64[ctx + EC_AL_WNAME]
                if a1 ~= 0 then
                    a1 = mem64[ctx + EC_LOOP_LEN]
                    if a1 >s 0 then
                        a1 -= 1
                        a1 <<= 7
                        t0 = mem64[ctx + EC_AL_LOOPS]
                        t0 += a1
                        a0 = mem64[stack + frame.al_wr_entry]
                        mem64[t0 + ALF_WRITTEN] = a0
                    end
                end
                a0 = ctx
                invoke ext_push_scope
                a0 = ctx
                a1 = STOP_END
                invoke ext_parse_block
                a0 = ctx
                invoke ext_pop_scope
                a1 = mem64[ctx + EC_AL_WNAME]
                if a1 ~= 0 then
                    a1 = mem64[ctx + EC_LOOP_LEN]
                    if a1 >s 0 then
                        a1 -= 1
                        a1 <<= 7
                        t0 = mem64[ctx + EC_AL_LOOPS]
                        t0 += a1
                        a0 = mem64[ctx + EC_AL_MASK]
                        a0 &= 64
                        if a0 == 0 then
                            a0 = mem64[t0 + ALF_WRITTEN]
                            t1 = mem64[stack + frame.al_wr_exit]
                            t1 &= a0
                            mem64[stack + frame.al_wr_exit] = t1
                        end
                        a0 = mem64[stack + frame.al_wr_exit]
                        mem64[t0 + ALF_WRITTEN] = a0
                    end
                end
                a0 = mem64[stack + frame.al_exit]
                a1 = mem64[ctx + EC_AL_MASK]
                invoke ext_al_join
                mem64[ctx + EC_AL_MASK] = r0
                a0 = ctx
                a1 = exit_lbl
                a2 = line
                invoke ext_place_priv
            end
        .ret:
        end
        ret
    end

// parse_while(a0=ctx, a1=line)
// while g do A end
ext_parse_while:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, top_lbl @ abi.s2, exit_lbl @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(grd: ExtGuard, al_entry: u64, al_back: u64), align 16
            ctx = a0
            line = a1
            a1 = 1
            invoke ext_adv

            a0 = mem64[ctx + EC_AL_MASK]
            mem64[stack + frame.al_entry] = a0

            a0 = ctx
            a1 = line
            invoke ext_new_priv
            top_lbl = r0
            a0 = ctx
            a1 = line
            invoke ext_new_priv
            exit_lbl = r0

            a0 = ctx
            a1 = top_lbl
            a2 = line
            invoke ext_place_priv

            a0 = ctx
            a1 = exit_lbl
            a2 = top_lbl
            invoke ext_push_loop
            a0 = ctx
            invoke ext_al_loop_push

            a0 = ctx
            addr_stack @a1, frame.grd
            addr.near @a2, ext_kw_do
            a3 = line
            invoke ext_parse_guard
            if r0 == 0 then
                a0 = ctx
                invoke ext_pop_loop
                goto .ret
            end

            a0 = ctx
            addr_stack @a1, frame.grd
            a2 = exit_lbl
            a3 = line
            invoke ext_emit_false_branch

            a0 = ctx
            invoke ext_push_scope
            a0 = ctx
            a1 = STOP_END
            invoke ext_parse_block
            a0 = ctx
            invoke ext_pop_scope

            a0 = mem64[ctx + EC_AL_WNAME]
            if a0 ~= 0 then
                a2 = mem64[ctx + EC_LOOP_LEN]
                a2 -= 1
                a2 <<= 7
                a3 = mem64[ctx + EC_AL_LOOPS]
                a3 += a2
                a0 = mem64[ctx + EC_AL_MASK]
                a1 = mem64[a3 + ALF_CONT]
                invoke ext_al_join
                mem64[stack + frame.al_back] = r0
                a1 = r0
                a0 = ctx
                invoke ext_al_loop_check_back
                a2 = mem64[ctx + EC_LOOP_LEN]
                a2 -= 1
                a2 <<= 7
                a3 = mem64[ctx + EC_AL_LOOPS]
                a3 += a2
                a0 = mem64[stack + frame.al_back]
                a1 = mem64[a3 + ALF_BRK]
                invoke ext_al_join
                a1 = r0
                a0 = mem64[stack + frame.al_entry]
                invoke ext_al_join
                mem64[ctx + EC_AL_MASK] = r0
            end
            a0 = ctx
            invoke ext_pop_loop

            a0 = ctx
            a1 = top_lbl
            a2 = line
            invoke ext_emit_jump_priv
            a0 = ctx
            a1 = exit_lbl
            a2 = line
            invoke ext_place_priv
        .ret:
        end
        ret
    end

// parse_repeat(a0=ctx, a1=line)
// repeat A until g
// Body aliases remain visible through `until g`!
// `continue` targets a private test label immediately before `until g`!
ext_parse_repeat:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
        let ctx @ abi.s0, line @ abi.s1, top_lbl @ abi.s2, test_lbl @ abi.s3, exit_lbl @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(grd: ExtGuard, stop_r: u64, stop_ln: u64, pre_cnt: u64, post_cnt: u64, idx: u64), align 16
            ctx = a0
            line = a1
            a1 = 1
            invoke ext_adv
            a0 = ctx
            invoke ext_expect_eol

            a0 = ctx
            a1 = line
            invoke ext_new_priv
            top_lbl = r0
            a0 = ctx
            a1 = line
            invoke ext_new_priv
            test_lbl = r0
            a0 = ctx
            a1 = line
            invoke ext_new_priv
            exit_lbl = r0

            a0 = ctx
            a1 = top_lbl
            a2 = line
            invoke ext_place_priv

            a0 = ctx
            a1 = exit_lbl
            a2 = test_lbl
            invoke ext_push_loop
            a0 = ctx
            invoke ext_al_loop_push
            a0 = ctx
            invoke ext_push_scope
            a0 = ctx
            a1 = STOP_UNTIL
            invoke ext_parse_block
            mem64[stack + frame.stop_r] = r0
            mem64[stack + frame.stop_ln] = r1

            t0 = mem64[stack + frame.stop_r]
            if t0 ~= STOP_UNTIL then
                a0 = ctx
                invoke ext_pop_loop
                goto .pop_and_ret
            end
            line = mem64[stack + frame.stop_ln]

            // Join body exit with `continue` paths before testing `until g` and checking loop backedge
            t0 = mem64[ctx + EC_AL_WNAME]
            if t0 ~= 0 then
                t0 = mem64[ctx + EC_LOOP_LEN]
                t0 -= 1
                t0 <<= 7
                a2 = mem64[ctx + EC_AL_LOOPS]
                a2 += t0
                a0 = mem64[ctx + EC_AL_MASK]
                a1 = mem64[a2 + ALF_CONT]
                invoke ext_al_join
                mem64[ctx + EC_AL_MASK] = r0
            end

            a0 = ctx
            a1 = test_lbl
            a2 = line
            invoke ext_place_priv

            a0 = ctx
            addr_stack @a1, frame.grd
            a2 = 0
            a3 = line
            invoke ext_parse_guard
            if r0 == 0 then
                a0 = ctx
                invoke ext_pop_loop
                goto .pop_and_ret
            end

            t0 = mem64[ctx + EC_AL_WNAME]
            if t0 ~= 0 then
                a0 = ctx
                a1 = mem64[ctx + EC_AL_MASK]
                invoke ext_al_loop_check_back
                t0 = mem64[ctx + EC_LOOP_LEN]
                t0 -= 1
                t0 <<= 7
                a2 = mem64[ctx + EC_AL_LOOPS]
                a2 += t0
                a0 = mem64[ctx + EC_AL_MASK]
                a1 = mem64[a2 + ALF_BRK]
                invoke ext_al_join
                mem64[ctx + EC_AL_MASK] = r0
                // If `repeat` had no `break` (ALF_BRK == 64), its body executed >= 1 time on
                // every path to normal exit, so its must-written slots shield an enclosing loop.
                t0 = mem64[ctx + EC_LOOP_LEN]
                if t0 >=s 2 then
                    t1 = mem64[a2 + ALF_BRK]
                    if t1 == 64 then
                        t1 = mem64[a2 + ALF_WRITTEN]
                        t0 = a2
                        t0 -= 128
                        a0 = mem64[t0 + ALF_WRITTEN]
                        a0 |= t1
                        mem64[t0 + ALF_WRITTEN] = a0
                    end
                end
            end
            a0 = ctx
            invoke ext_pop_loop

            // Save pre-guard stmt count, emit F(g, top_lbl), and tag emitted `until` insns SN_SUGAR = 2
            invoke core.cur_stmt_count
            mem64[stack + frame.pre_cnt] = r0
            a0 = ctx
            addr_stack @a1, frame.grd
            a2 = top_lbl
            a3 = line
            invoke ext_emit_false_branch
            // Tag `until` insns SN_SUGAR = 2 ONLY in `do native` blocks (in portable `do ... end`,
            // `flags.*` guards are illegal, so [repeat-zero-test] must not suggest `until flags.z`!).
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 == 0 then
                invoke core.cur_stmt_count
                mem64[stack + frame.post_cnt] = r0
                t0 = mem64[stack + frame.pre_cnt]
                mem64[stack + frame.idx] = t0
                while t0 <s r0 do
                    a0 = t0
                    invoke core.cur_stmt_ptr
                    a1 = 2
                    mem64[r0 + kyogre.SN_SUGAR] = a1
                    t0 = mem64[stack + frame.idx]
                    t0 += 1
                    mem64[stack + frame.idx] = t0
                    r0 = mem64[stack + frame.post_cnt]
                end
            end

            // If collecting advise metadata, snapshot active register aliases onto the branch stmt's SN_ARG3
            t0 = mem64[state + kyogre.ST_COLLECT_ADV]
            if t0 ~= 0 then
                invoke core.cur_stmt_count
                t0 = mem64[stack + frame.pre_cnt]
                if r0 >s t0 then
                    mem64[stack + frame.post_cnt] = r0
                    a0 = ctx
                    invoke ext_snapshot_aliases
                    mem64[stack + frame.idx] = r0
                    a0 = mem64[stack + frame.post_cnt]
                    a0 -= 1
                    invoke core.cur_stmt_ptr
                    t0 = mem64[stack + frame.idx]
                    mem64[r0 + kyogre.SN_ARG3] = t0
                end
            end

            a0 = ctx
            a1 = exit_lbl
            a2 = line
            invoke ext_place_priv

        .pop_and_ret:
            a0 = ctx
            invoke ext_pop_scope
        end
        ret
    end

// ext_snapshot_aliases(a0=ExtCtx*) -> r0=char*[32] allocated in arena (reg_num -> alias cstr)
ext_snapshot_aliases:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0
        frame save abi.lr, abi.s0, align 16
            ctx = a0
            a0 = 32 * 8
            invoke sys.alloc
            a1 = mem64[ctx + EC_ALIASES]
            a2 = mem64[ctx + EC_ALIAS_LEN]
            a3 = 0
            while a3 <s a2 do
                t0 = a3
                t0 <<= 5
                a4 = a1
                a4 += t0
                a5 = mem64[a4]
                t0 = mem64[a4 + 8]
                if t0 <u 32 then
                    mem64[r0 + t0 * 8] = a5
                end
                a3 += 1
            end
        end
        ret
    end

// ext_record_match_arm(a0=RecordMatchArmArgs*)
// Records into active region's RG_MARMS when ST_ACT_REG >= 0, else top-level ST_MARMS.
ext_record_match_arm:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let args @ abi.s0, reg_p @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            t0 = mem64[state + kyogre.ST_COLLECT_ADV]
            if t0 == 0 then
                goto .erma_ret
            end
            args = a0
            a0 = mem64[state + kyogre.ST_ACT_REG]
            if a0 >=s 0 then
                invoke core.reg_ptr
                reg_p = r0
                a1 = mem64[reg_p + kyogre.RG_MARMS]
                if a1 == 0 then
                    movi @a0, 1024 * kyogre.MAM_SIZE
                    invoke sys.alloc
                    mem64[reg_p + kyogre.RG_MARMS] = r0
                    a1 = r0
                end
                t0 = mem64[reg_p + kyogre.RG_MARM_LEN]
                if t0 >=s 1024 then
                    goto .erma_ret
                end
                t1 = t0
                t1 += 1
                mem64[reg_p + kyogre.RG_MARM_LEN] = t1
            else
                a1 = mem64[state + kyogre.ST_MARMS]
                if a1 == 0 then
                    movi @a0, 1024 * kyogre.MAM_SIZE
                    invoke sys.alloc
                    mem64[state + kyogre.ST_MARMS] = r0
                    a1 = r0
                end
                t0 = mem64[state + kyogre.ST_MARM_LEN]
                if t0 >=s 1024 then
                    goto .erma_ret
                end
                t1 = t0
                t1 += 1
                mem64[state + kyogre.ST_MARM_LEN] = t1
            end
            t0 <<= 6
            a1 += t0
            a2 = mem64[args + RMAA_CTX]
            t0 = mem64[a2 + EC_FILE]
            mem64[a1 + kyogre.MAM_FILE] = t0
            t0 = mem64[a2 + EC_MOD]
            mem64[a1 + kyogre.MAM_MOD] = t0
            t0 = mem64[args + RMAA_LINE]
            mem64[a1 + kyogre.MAM_LINE] = t0
            t0 = mem64[args + RMAA_CMP_START]
            mem64[a1 + kyogre.MAM_CMP_START] = t0
            t0 = mem64[args + RMAA_BODY_START]
            mem64[a1 + kyogre.MAM_BODY_START] = t0
            t0 = mem64[args + RMAA_BODY_END]
            mem64[a1 + kyogre.MAM_BODY_END] = t0
            t0 = mem64[args + RMAA_HAS_EXIT]
            mem64[a1 + kyogre.MAM_HAS_EXIT] = t0
            t0 = mem64[args + RMAA_EXIT_IDX]
            mem64[a1 + kyogre.MAM_EXIT_IDX] = t0
        .erma_ret:
        end
        ret
    end

// parse_match(a0=ctx, a1=line)
// match <reg>
//   when <k1> (, <k2>)* goto <label>
//   when <k1> (, <k2>)* then <body_1>
//   ...
//   [else goto <label> | else <default_body>]
// end
ext_parse_match:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
        let ctx @ abi.s0, line @ abi.s1, mreg @ abi.s2, exit_lbl @ abi.s3, cur @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(grd: ExtGuard, rmc: u64[7], rmaa: RecordMatchArmArgs, pca: PortCheckArgs, vals_buf: u64, nvals: u64, vi: u64, had_multi: u64, body_lbl: u64, next_lbl: u64, match_id: u64, cmp_start: u64, body_start: u64, body_end: u64, when_line: u64, next_wline: u64, al_entry: u64, al_exit: u64), align 16
            ctx = a0
            line = a1
            a1 = 1
            invoke ext_adv

            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_match
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_match
            end
            cur = mem64[r0 + kyogre.TK_TEXT]
            a0 = ctx
            a1 = cur
            invoke ext_resolve_reg
            if r0 <s 0 then
                a0 = ctx
                a1 = cur
                a2 = line
                invoke ext_check_unmapped_pin
                if r0 == 0 then
                    goto .err_alias
                end
                a0 = ctx
                invoke ext_skip_eol
                goto .ret
            end
            mreg = r0
            a0 = ctx
            a1 = cur
            a2 = line
            invoke ext_al_read
            t0 = mem64[ctx + EC_AL_MASK]
            mem64[stack + frame.al_entry] = t0
            t0 = 64
            mem64[stack + frame.al_exit] = t0
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            invoke ext_expect_eol

            a0 = ctx
            a1 = line
            invoke ext_new_priv
            exit_lbl = r0
            invoke core_emit.next_match_id
            mem64[stack + frame.match_id] = r0
            t0 = 0
            mem64[stack + frame.had_multi] = t0
            a0 = 1024
            invoke sys.alloc
            mem64[stack + frame.vals_buf] = r0

            // Skip blank lines and require first 'when'
        .skip_nl:
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_no_when
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_NEWLINE then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                goto .skip_nl
            end
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_no_when
            end
            line = mem64[r0 + kyogre.TK_LINE]
            a0 = mem64[r0 + kyogre.TK_TEXT]
            addr.near @a1, ext_kw_when
            invoke sys.streq
            if r0 == 0 then
                goto .err_no_when
            end
            a0 = ctx
            a1 = 1
            invoke ext_adv

        .when_arm:
            t0 = 0
            mem64[stack + frame.nvals] = t0
        .val_loop:
            t0 = mem64[stack + frame.nvals]
            if t0 >=s 64 then
                goto .err_when
            end
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_when
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_NEWLINE then
                goto .err_when
            end
            if t0 == kyogre.TOK_EOF then
                goto .err_when
            end

            // Check literal 0 fast-path if followed by ',', 'then', or 'goto'
            if t0 == kyogre.TOK_INT then
                t0 = mem64[r0 + kyogre.TK_LO]
                t1 = mem64[r0 + kyogre.TK_HI]
                t0 |= t1
                if t0 == 0 then
                    a0 = ctx
                    a1 = 1
                    invoke ext_peek_tok
                    if r0 ~= 0 then
                        t0 = mem64[r0 + kyogre.TK_KIND]
                        if t0 == kyogre.TOK_COMMA then
                            goto .val_is_zero
                        end
                        if t0 == kyogre.TOK_IDENT then
                            cur = mem64[r0 + kyogre.TK_TEXT]
                            a0 = cur
                            addr.near @a1, ext_kw_then
                            invoke sys.streq
                            if r0 ~= 0 then
                                goto .val_is_zero
                            end
                            a0 = cur
                            addr.near @a1, ext_kw_goto
                            invoke sys.streq
                            if r0 ~= 0 then
                                goto .val_is_zero
                            end
                        end
                    end
                end
            end

            a0 = mem64[ctx + EC_TOKS]
            a1 = mem64[ctx + EC_NTOKS]
            a2 = mem64[ctx + EC_POS_PTR]
            a3 = mem64[ctx + EC_FILE]
            invoke expr.parse
            if r0 == 0 then
                goto .skip_ret
            end
            t0 = mem64[stack + frame.nvals]
            t0 <<= 4
            t1 = mem64[stack + frame.vals_buf]
            t1 += t0
            t0 = 0
            mem64[t1] = t0
            mem64[t1 + 8] = r0
            goto .val_next

        .val_is_zero:
            a0 = ctx
            a1 = 1
            invoke ext_adv
            t0 = mem64[stack + frame.nvals]
            t0 <<= 4
            t1 = mem64[stack + frame.vals_buf]
            t1 += t0
            t0 = 1
            mem64[t1] = t0
            t0 = 0
            mem64[t1 + 8] = t0

        .val_next:
            t0 = mem64[stack + frame.nvals]
            t0 += 1
            mem64[stack + frame.nvals] = t0
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_when
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_COMMA then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                goto .val_loop
            end

            if t0 ~= kyogre.TOK_IDENT then
                goto .err_when
            end
            cur = mem64[r0 + kyogre.TK_TEXT]
            a0 = cur
            addr.near @a1, ext_kw_goto
            invoke sys.streq
            if r0 ~= 0 then
                goto .when_is_goto
            end
            a0 = cur
            addr.near @a1, ext_kw_then
            invoke sys.streq
            if r0 == 0 then
                goto .err_when
            end
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            invoke ext_expect_eol
            goto .emit_then_arm

        .when_is_goto:
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            a1 = line
            invoke ext_parse_label_target
            if r0 == 0 then
                goto .skip_ret
            end
            cur = r0
            a0 = ctx
            invoke ext_expect_eol

            t0 = 0
            mem64[stack + frame.vi] = t0
        .em_gloop:
            t0 = mem64[stack + frame.vi]
            t1 = mem64[stack + frame.nvals]
            if t0 >=s t1 then
                goto .after_goto_arm
            end
            t0 <<= 4
            a1 = mem64[stack + frame.vals_buf]
            a1 += t0
            addr_stack @a0, frame.rmc
            t0 = mem64[stack + frame.match_id]
            mem64[a0 + core_emit.RMC_MID] = t0
            t0 = mem64[ctx + EC_MOD]
            mem64[a0 + core_emit.RMC_MOD] = t0
            t0 = mem64[ctx + EC_SCOPE_PTR]
            t0 = mem64[t0]
            mem64[a0 + core_emit.RMC_SCOPE] = t0
            t0 = mem64[a1]
            mem64[a0 + core_emit.RMC_IS_ZERO] = t0
            t0 = mem64[a1 + 8]
            mem64[a0 + core_emit.RMC_EXPR] = t0
            mem64[a0 + core_emit.RMC_LINE] = line
            t0 = mem64[ctx + EC_FILE]
            mem64[a0 + core_emit.RMC_FILE] = t0
            invoke core_emit.record_match_case

            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                t0 = mem64[stack + frame.vi]
                t0 <<= 4
                t1 = mem64[stack + frame.vals_buf]
                t1 += t0
                t0 = mem64[t1]
                if t0 == 0 then
                    t1 = mem64[t1 + 8]
                    if t1 ~= 0 then
                        addr_stack @a0, frame.pca
                        mem64[a0 + PCA_CTX] = ctx
                        a1 = PCHK_K_ALU
                        mem64[a0 + PCA_KIND] = a1
                        mem64[a0 + PCA_EXPR] = t1
                        a1 = 0
                        mem64[a0 + PCA_SLOT] = a1
                        mem64[a0 + PCA_AUX1] = a1
                        mem64[a0 + PCA_AUX2] = a1
                        mem64[a0 + PCA_LINE] = line
                        invoke ext_record_port_check
                    end
                end
            end

            t0 = mem64[stack + frame.vi]
            t0 <<= 4
            t1 = mem64[stack + frame.vals_buf]
            t1 += t0
            a0 = ctx
            a1 = mreg
            a2 = mem64[t1]
            a3 = mem64[t1 + 8]
            a4 = cur
            a5 = line
            invoke ext_emit_direct_match_br
            t0 = mem64[stack + frame.vi]
            t0 += 1
            mem64[stack + frame.vi] = t0
            goto .em_gloop

        .after_goto_arm:
        .ag_nl:
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_after_goto
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_NEWLINE then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                goto .ag_nl
            end
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_after_goto
            end
            cur = mem64[r0 + kyogre.TK_TEXT]
            a0 = cur
            addr.near @a1, ext_kw_when
            invoke sys.streq
            if r0 ~= 0 then
                a0 = ctx
                invoke ext_cur_tok
                line = mem64[r0 + kyogre.TK_LINE]
                a0 = ctx
                a1 = 1
                invoke ext_adv
                goto .when_arm
            end
            a0 = cur
            addr.near @a1, ext_kw_else
            invoke sys.streq
            if r0 ~= 0 then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                goto .m_else_body
            end
            a0 = cur
            addr.near @a1, ext_kw_end
            invoke sys.streq
            if r0 == 0 then
                goto .err_after_goto
            end
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            invoke ext_expect_eol
            t0 = mem64[stack + frame.had_multi]
            if t0 ~= 0 then
                a0 = ctx
                a1 = exit_lbl
                a2 = line
                invoke ext_place_priv
            end
            goto .ret

        .emit_then_arm:
            invoke core.cur_stmt_count
            mem64[stack + frame.cmp_start] = r0
            mem64[stack + frame.when_line] = line
            a0 = ctx
            a1 = line
            invoke ext_new_priv
            mem64[stack + frame.next_lbl] = r0
            t0 = -1
            mem64[stack + frame.body_lbl] = t0
            t0 = mem64[stack + frame.nvals]
            if t0 >s 1 then
                a0 = ctx
                a1 = line
                invoke ext_new_priv
                mem64[stack + frame.body_lbl] = r0
            end

            t0 = 0
            mem64[stack + frame.vi] = t0
        .em_vloop:
            t0 = mem64[stack + frame.vi]
            t1 = mem64[stack + frame.nvals]
            if t0 >=s t1 then
                goto .after_vals
            end
            t0 <<= 4
            a1 = mem64[stack + frame.vals_buf]
            a1 += t0
            addr_stack @a0, frame.rmc
            t0 = mem64[stack + frame.match_id]
            mem64[a0 + core_emit.RMC_MID] = t0
            t0 = mem64[ctx + EC_MOD]
            mem64[a0 + core_emit.RMC_MOD] = t0
            t0 = mem64[ctx + EC_SCOPE_PTR]
            t0 = mem64[t0]
            mem64[a0 + core_emit.RMC_SCOPE] = t0
            t0 = mem64[a1]
            mem64[a0 + core_emit.RMC_IS_ZERO] = t0
            t0 = mem64[a1 + 8]
            mem64[a0 + core_emit.RMC_EXPR] = t0
            mem64[a0 + core_emit.RMC_LINE] = line
            t0 = mem64[ctx + EC_FILE]
            mem64[a0 + core_emit.RMC_FILE] = t0
            invoke core_emit.record_match_case

            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                t0 = mem64[stack + frame.vi]
                t0 <<= 4
                t1 = mem64[stack + frame.vals_buf]
                t1 += t0
                t0 = mem64[t1]
                if t0 == 0 then
                    t1 = mem64[t1 + 8]
                    if t1 ~= 0 then
                        addr_stack @a0, frame.pca
                        mem64[a0 + PCA_CTX] = ctx
                        a1 = PCHK_K_ALU
                        mem64[a0 + PCA_KIND] = a1
                        mem64[a0 + PCA_EXPR] = t1
                        a1 = 0
                        mem64[a0 + PCA_SLOT] = a1
                        mem64[a0 + PCA_AUX1] = a1
                        mem64[a0 + PCA_AUX2] = a1
                        mem64[a0 + PCA_LINE] = line
                        invoke ext_record_port_check
                    end
                end
            end

            t0 = mem64[stack + frame.vi]
            a2 = t0
            a2 += 1
            a3 = mem64[stack + frame.nvals]
            t0 <<= 4
            t1 = mem64[stack + frame.vals_buf]
            t1 += t0
            a4 = mem64[t1]
            a5 = mem64[t1 + 8]

            addr_stack @a1, frame.grd
            mem64[a1 + EG_REG] = mreg
            t0 = 0
            mem64[a1 + EG_RHS_REG] = t0
            mem64[a1 + EG_RHS_VAL] = a5
            if a4 ~= 0 then
                if a2 == a3 then
                    t0 = GK_Z
                else
                    t0 = GK_NZ
                end
            else
                if a2 == a3 then
                    t0 = GK_CMP_EQ
                else
                    t0 = GK_CMP_NE
                end
            end
            mem64[a1 + EG_KIND] = t0
            if a2 == a3 then
                a2 = mem64[stack + frame.next_lbl]
            else
                a2 = mem64[stack + frame.body_lbl]
            end
            a0 = ctx
            a3 = line
            invoke ext_emit_false_branch
            t0 = mem64[stack + frame.vi]
            t0 += 1
            mem64[stack + frame.vi] = t0
            goto .em_vloop

        .after_vals:
            a1 = mem64[stack + frame.body_lbl]
            if a1 >=s 0 then
                a0 = ctx
                a2 = line
                invoke ext_place_priv
            end

            invoke core.cur_stmt_count
            mem64[stack + frame.body_start] = r0
            t0 = mem64[stack + frame.al_entry]
            mem64[ctx + EC_AL_MASK] = t0
            a0 = ctx
            invoke ext_push_scope
            a0 = ctx
            a1 = STOP_END | STOP_WHEN | STOP_ELSE
            invoke ext_parse_block
            cur = r0
            mem64[stack + frame.next_wline] = r1
            a0 = ctx
            invoke ext_pop_scope
            a0 = mem64[stack + frame.al_exit]
            a1 = mem64[ctx + EC_AL_MASK]
            invoke ext_al_join
            mem64[stack + frame.al_exit] = r0
            invoke core.cur_stmt_count
            mem64[stack + frame.body_end] = r0

            if cur == STOP_END then
                a0 = mem64[stack + frame.al_exit]
                a1 = mem64[stack + frame.al_entry]
                invoke ext_al_join
                mem64[ctx + EC_AL_MASK] = r0
                addr_stack @a0, frame.rmaa
                mem64[a0 + RMAA_CTX] = ctx
                t0 = mem64[stack + frame.when_line]
                mem64[a0 + RMAA_LINE] = t0
                t0 = mem64[stack + frame.cmp_start]
                mem64[a0 + RMAA_CMP_START] = t0
                t0 = mem64[stack + frame.body_start]
                mem64[a0 + RMAA_BODY_START] = t0
                t0 = mem64[stack + frame.body_end]
                mem64[a0 + RMAA_BODY_END] = t0
                t0 = 0
                mem64[a0 + RMAA_HAS_EXIT] = t0
                mem64[a0 + RMAA_EXIT_IDX] = t0
                invoke ext_record_match_arm
                a0 = ctx
                a1 = mem64[stack + frame.next_lbl]
                a2 = line
                invoke ext_place_priv
                t0 = mem64[stack + frame.had_multi]
                if t0 ~= 0 then
                    a0 = ctx
                    a1 = exit_lbl
                    a2 = line
                    invoke ext_place_priv
                end
                goto .ret
            elseif cur == STOP_WHEN then
                t0 = 1
                mem64[stack + frame.had_multi] = t0
                invoke core.cur_stmt_count
                a1 = r0
                addr_stack @a0, frame.rmaa
                mem64[a0 + RMAA_CTX] = ctx
                t0 = mem64[stack + frame.when_line]
                mem64[a0 + RMAA_LINE] = t0
                t0 = mem64[stack + frame.cmp_start]
                mem64[a0 + RMAA_CMP_START] = t0
                t0 = mem64[stack + frame.body_start]
                mem64[a0 + RMAA_BODY_START] = t0
                t0 = mem64[stack + frame.body_end]
                mem64[a0 + RMAA_BODY_END] = t0
                t0 = 1
                mem64[a0 + RMAA_HAS_EXIT] = t0
                mem64[a0 + RMAA_EXIT_IDX] = a1
                invoke ext_record_match_arm
                a0 = ctx
                a1 = exit_lbl
                a2 = line
                invoke ext_emit_jump_priv
                a0 = ctx
                a1 = mem64[stack + frame.next_lbl]
                a2 = line
                invoke ext_place_priv
                line = mem64[stack + frame.next_wline]
                goto .when_arm
            elseif cur ~= STOP_ELSE then
                goto .ret
            end

            t0 = 1
            mem64[stack + frame.had_multi] = t0
            invoke core.cur_stmt_count
            a1 = r0
            addr_stack @a0, frame.rmaa
            mem64[a0 + RMAA_CTX] = ctx
            t0 = mem64[stack + frame.when_line]
            mem64[a0 + RMAA_LINE] = t0
            t0 = mem64[stack + frame.cmp_start]
            mem64[a0 + RMAA_CMP_START] = t0
            t0 = mem64[stack + frame.body_start]
            mem64[a0 + RMAA_BODY_START] = t0
            t0 = mem64[stack + frame.body_end]
            mem64[a0 + RMAA_BODY_END] = t0
            t0 = 1
            mem64[a0 + RMAA_HAS_EXIT] = t0
            mem64[a0 + RMAA_EXIT_IDX] = a1
            invoke ext_record_match_arm
            a0 = ctx
            a1 = exit_lbl
            a2 = line
            invoke ext_emit_jump_priv
            a0 = ctx
            a1 = mem64[stack + frame.next_lbl]
            a2 = line
            invoke ext_place_priv

        .m_else_body:
            a0 = ctx
            invoke ext_cur_tok
            if r0 ~= 0 then
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_IDENT then
                    a0 = mem64[r0 + kyogre.TK_TEXT]
                    addr.near @a1, ext_kw_goto
                    invoke sys.streq
                    if r0 ~= 0 then
                        a0 = ctx
                        a1 = 1
                        invoke ext_adv
                        a0 = ctx
                        a1 = line
                        invoke ext_parse_label_target
                        if r0 == 0 then
                            goto .skip_ret
                        end
                        cur = r0
                        a0 = ctx
                        invoke ext_expect_eol
                        a0 = ctx
                        a1 = cur
                        a2 = line
                        invoke ext_emit_jump_expr
                    .eg_nl:
                        a0 = ctx
                        invoke ext_cur_tok
                        if r0 == 0 then
                            goto .err_else_end
                        end
                        t0 = mem64[r0 + kyogre.TK_KIND]
                        if t0 == kyogre.TOK_NEWLINE then
                            a0 = ctx
                            a1 = 1
                            invoke ext_adv
                            goto .eg_nl
                        end
                        if t0 ~= kyogre.TOK_IDENT then
                            goto .err_else_end
                        end
                        a0 = mem64[r0 + kyogre.TK_TEXT]
                        addr.near @a1, ext_kw_end
                        invoke sys.streq
                        if r0 == 0 then
                            goto .err_else_end
                        end
                        a0 = ctx
                        a1 = 1
                        invoke ext_adv
                        a0 = ctx
                        invoke ext_expect_eol
                        a0 = ctx
                        a1 = exit_lbl
                        a2 = line
                        invoke ext_place_priv
                        goto .ret
                    end
                end
            end

            a0 = ctx
            invoke ext_expect_eol
            t0 = mem64[stack + frame.al_entry]
            mem64[ctx + EC_AL_MASK] = t0
            a0 = ctx
            invoke ext_push_scope
            a0 = ctx
            a1 = STOP_END
            invoke ext_parse_block
            a0 = ctx
            invoke ext_pop_scope
            a0 = mem64[stack + frame.al_exit]
            a1 = mem64[ctx + EC_AL_MASK]
            invoke ext_al_join
            mem64[ctx + EC_AL_MASK] = r0
            a0 = ctx
            a1 = exit_lbl
            a2 = line
            invoke ext_place_priv
            goto .ret

        .err_alias:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_unk_alias
            invoke ext_err
            goto .skip_ret
        .err_match:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_match
            invoke ext_err
            goto .skip_ret
        .err_no_when:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_no_when
            invoke ext_err
            goto .skip_ret
        .err_when:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_when
            invoke ext_err
            goto .skip_ret
        .err_after_goto:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_after_goto
            invoke ext_err
            goto .skip_ret
        .err_else_end:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_else_end
            invoke ext_err
        .skip_ret:
            a0 = ctx
            invoke ext_skip_eol
        .ret:
        end
        ret
    end

// ---- assert_distinct Statement ----

// ext_buf_app(a0=cur, a1=end, a2=cstr) -> r0=new_cur (writes NUL at new_cur)
ext_buf_app:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        while a0 <u a1 do
            a3 = mem8[a2]
            if a3 == 0 then
                goto .done
            end
            mem8[a0] = a3
            a0 += 1
            a2 += 1
        end
    .done:
        a3 = 0
        mem8[a0] = a3
        r0 := a0
        ret
    end

// ext_parse_any_gp_reg(a0=name) -> r0=reg_num (0..15 / 0..30) or -1
// Accepts 64-bit and narrower views (w0..w30; eax..r15d, ax..r15w, al..r15b, ah..bh).
ext_parse_any_gp_reg:
    do
        let a0 @ abi.arg0, t0 @ abi.t0
        let r0 @ abi.ret0, r1 @ abi.ret1
        frame save abi.lr, align 16
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                invoke x86_enc.parse_reg
                if r0 == x86_enc.XR_GP64 then
                    r0 = r1
                    goto .ret
                end
                if r0 == x86_enc.XR_GP32 then
                    r0 = r1
                    goto .ret
                end
                if r0 == x86_enc.XR_GP16 then
                    r0 = r1
                    goto .ret
                end
                if r0 == x86_enc.XR_GP8 then
                    r0 = r1
                    goto .ret
                end
                if r0 == x86_enc.XR_GP8H then
                    r1 -= 4
                    r0 = r1
                    goto .ret
                end
            else
                invoke a64_enc.parse_reg
                if r0 == a64_enc.RCLS_X then
                    if r1 <s 31 then
                        r0 = r1
                        goto .ret
                    end
                elseif r0 == a64_enc.RCLS_W then
                    if r1 <s 31 then
                        r0 = r1
                        goto .ret
                    end
                end
            end
            r0 = -1
        .ret:
        end
        ret
    end

// ext_fmt_phys_reg(a0=reg_num, a1=buf8) -> r0=cstr
ext_fmt_phys_reg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        a2 = mem64[state + kyogre.ST_ARCH]
        if a2 ~= kyogre.ARCH_AARCH64 then
            addr.near @a2, ext_x64_reg_tbl
            a0 <<= 2
            a2 += a0
            r0 = a2
            ret
        end
        a2 = 'x'
        mem8[a1] = a2
        if a0 <s 10 then
            a0 += '0'
            mem8[a1 + 1] = a0
            a2 = 0
            mem8[a1 + 2] = a2
            r0 = a1
            ret
        end
        a3 = '0'
        while a0 >=s 10 do
            a3 += 1
            a0 -= 10
        end
        a0 += '0'
        mem8[a1 + 1] = a3
        mem8[a1 + 2] = a0
        a2 = 0
        mem8[a1 + 3] = a2
        r0 = a1
        ret
    end

// parse_assert_distinct(a0=ctx, a1=line)   // assert_distinct a, b[, c ...] (0 bytes)
ext_parse_assert_distinct:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
        let ctx @ abi.s0, line @ abi.s1, entries @ abi.s2, cnt @ abi.s3, cur @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(disp: u64, rnum: u64, rother: u64, col_abi: u64, msg_s: u64, msg_e: u64, fmt_buf: u64, idx_i: u64, idx_j: u64, msg_p: u64), align 16
            ctx = a0
            line = a1
            a1 = 1
            invoke ext_adv

            a0 = 64 * 24
            invoke sys.alloc
            entries = r0
            cnt = 0

        .ad_op:
            if cnt >=s 64 then
                goto .err_syn
            end
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_syn
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_syn
            end
            cur = mem64[r0 + kyogre.TK_TEXT]

            // Check abi.<role>
            a0 = cur
            addr.near @a1, ext_kw_abi
            invoke sys.streq
            if r0 == 0 then
                goto .ad_ident
            end
            a0 = ctx
            a1 = 1
            invoke ext_peek_tok
            if r0 == 0 then
                goto .ad_ident
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_DOT then
                goto .ad_ident
            end

            a0 = ctx
            a1 = 2
            invoke ext_peek_tok
            if r0 == 0 then
                goto .err_syn
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_syn
            end
            cur = mem64[r0 + kyogre.TK_TEXT]
            a0 = ctx
            a1 = 3
            invoke ext_adv

            a0 = 64
            invoke sys.alloc
            mem64[stack + frame.disp] = r0
            a1 = r0
            a1 += 63
            mem64[stack + frame.msg_e] = a1
            a0 := r0
            addr.near @a2, ext_s_ad_abidot
            invoke ext_buf_app
            a0 := r0
            a1 = mem64[stack + frame.msg_e]
            a2 = cur
            invoke ext_buf_app
            mem64[stack + frame.msg_p] = r0

            // Optional :32 suffix
            a0 = ctx
            invoke ext_cur_tok
            if r0 ~= 0 then
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_COLON then
                    a0 = ctx
                    a1 = 1
                    invoke ext_peek_tok
                    if r0 == 0 then
                        goto .err_syn
                    end
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 ~= kyogre.TOK_INT then
                        goto .err_syn
                    end
                    t0 = mem64[r0 + kyogre.TK_HI]
                    if t0 ~= 0 then
                        goto .err_syn
                    end
                    t0 = mem64[r0 + kyogre.TK_LO]
                    if t0 ~= 32 then
                        goto .err_syn
                    end
                    a0 = ctx
                    a1 = 2
                    invoke ext_adv
                    a0 = mem64[stack + frame.msg_p]
                    a1 = mem64[stack + frame.msg_e]
                    addr.near @a2, ext_s_ad_col32
                    invoke ext_buf_app
                end
            end

            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                a0 = cur
                invoke ext_is_portable_role
                if r0 == 0 then
                    goto .err_ad_role
                end
            end
            a0 = cur
            invoke core_abi.abi_resolve_role
            if r0 ~= 1 then
                goto .err_unk
            end
            mem64[stack + frame.rnum] = a1
            t0 = -1
            mem64[stack + frame.rother] = t0
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                invoke ext_other_port_abi
                a0 := r0
                a1 = cur
                invoke core_abi.abi_resolve_role_for
                if r0 == 1 then
                    mem64[stack + frame.rother] = a1
                end
            end
            goto .ad_store

        .ad_ident:
            a0 = ctx
            a1 = 1
            invoke ext_adv
            mem64[stack + frame.disp] = cur

            // Optional :32 suffix
            a0 = ctx
            invoke ext_cur_tok
            if r0 ~= 0 then
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_COLON then
                    a0 = ctx
                    a1 = 1
                    invoke ext_peek_tok
                    if r0 == 0 then
                        goto .err_syn
                    end
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 ~= kyogre.TOK_INT then
                        goto .err_syn
                    end
                    t0 = mem64[r0 + kyogre.TK_HI]
                    if t0 ~= 0 then
                        goto .err_syn
                    end
                    t0 = mem64[r0 + kyogre.TK_LO]
                    if t0 ~= 32 then
                        goto .err_syn
                    end
                    a0 = ctx
                    a1 = 2
                    invoke ext_adv
                    a0 = 64
                    invoke sys.alloc
                    mem64[stack + frame.disp] = r0
                    a1 = r0
                    a1 += 63
                    mem64[stack + frame.msg_e] = a1
                    a0 := r0
                    a2 = cur
                    invoke ext_buf_app
                    a0 := r0
                    a1 = mem64[stack + frame.msg_e]
                    addr.near @a2, ext_s_ad_col32
                    invoke ext_buf_app
                end
            end

            a0 = ctx
            a1 = cur
            invoke ext_find_alias
            if r0 <s 0 then
                a0 = ctx
                a1 = cur
                a2 = line
                invoke ext_check_unmapped_pin
                if r0 ~= 0 then
                    goto .ad_fail
                end
                t0 = mem64[ctx + EC_PORTABLE]
                if t0 ~= 0 then
                    a0 = cur
                    invoke ext_is_any_arch_reg
                    if r0 ~= 0 then
                        goto .err_ad_phys
                    end
                    goto .err_unk
                end
                a0 = cur
                invoke ext_parse_any_gp_reg
                if r0 <s 0 then
                    goto .err_unk
                end
                r1 = -1
            end
            mem64[stack + frame.rnum] = r0
            mem64[stack + frame.rother] = r1

        .ad_store:
            t0 = cnt
            t1 = 24
            t0 *= t1
            t1 = entries
            t1 += t0
            t0 = mem64[stack + frame.disp]
            mem64[t1] = t0
            t0 = mem64[stack + frame.rnum]
            mem64[t1 + 8] = t0
            t0 = mem64[stack + frame.rother]
            mem64[t1 + 16] = t0
            cnt += 1

            a0 = ctx
            invoke ext_cur_tok
            if r0 ~= 0 then
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_COMMA then
                    a0 = ctx
                    a1 = 1
                    invoke ext_adv
                    goto .ad_op
                end
            end

            if cnt <s 2 then
                goto .err_syn
            end
            a0 = ctx
            invoke ext_expect_eol

            // Pairwise distinctness check (active target first, then counterpart portable target)
            t0 = 0
            mem64[stack + frame.col_abi] = t0
            mem64[stack + frame.idx_i] = t0
            while t0 <s cnt do
                t1 = t0
                t1 += 1
                mem64[stack + frame.idx_j] = t1
                while t1 <s cnt do
                    a0 = t0
                    a2 = 24
                    a0 *= a2
                    a0 += entries
                    a1 = t1
                    a1 *= a2
                    a1 += entries
                    a2 = mem64[a0 + 8]
                    r0 = mem64[a1 + 8]
                    if a2 == r0 then
                        mem64[stack + frame.rnum] = a2
                        goto .err_collide
                    end
                    t1 += 1
                    mem64[stack + frame.idx_j] = t1
                end
                t0 += 1
                mem64[stack + frame.idx_i] = t0
            end
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                invoke ext_other_port_abi
                mem64[stack + frame.col_abi] = r0
                t0 = 0
                mem64[stack + frame.idx_i] = t0
                while t0 <s cnt do
                    t1 = t0
                    t1 += 1
                    mem64[stack + frame.idx_j] = t1
                    while t1 <s cnt do
                        a0 = t0
                        a2 = 24
                        a0 *= a2
                        a0 += entries
                        a1 = t1
                        a1 *= a2
                        a1 += entries
                        a2 = mem64[a0 + 16]
                        if a2 >=s 0 then
                            r0 = mem64[a1 + 16]
                            if a2 == r0 then
                                mem64[stack + frame.rnum] = a2
                                goto .err_collide
                            end
                        end
                        t1 += 1
                        mem64[stack + frame.idx_j] = t1
                    end
                    t0 += 1
                    mem64[stack + frame.idx_i] = t0
                end
            end
            goto .ret

        .err_collide:
            a0 = 512
            invoke sys.alloc
            mem64[stack + frame.msg_s] = r0
            a1 = r0
            a1 += 511
            mem64[stack + frame.msg_e] = a1
            a0 := r0
            addr.near @a2, ext_s_ad_p1
            invoke ext_buf_app
            t0 = mem64[stack + frame.idx_i]
            t1 = 24
            t0 *= t1
            t0 += entries
            a2 = mem64[t0]
            a0 := r0
            a1 = mem64[stack + frame.msg_e]
            invoke ext_buf_app
            a0 := r0
            a1 = mem64[stack + frame.msg_e]
            addr.near @a2, ext_s_ad_p2
            invoke ext_buf_app
            t0 = mem64[stack + frame.idx_j]
            t1 = 24
            t0 *= t1
            t0 += entries
            a2 = mem64[t0]
            a0 := r0
            a1 = mem64[stack + frame.msg_e]
            invoke ext_buf_app
            a0 := r0
            a1 = mem64[stack + frame.msg_e]
            addr.near @a2, ext_s_ad_p3
            invoke ext_buf_app
            mem64[stack + frame.msg_p] = r0
            t0 = mem64[stack + frame.col_abi]
            if t0 ~= 0 then
                a0 = t0
                a1 = mem64[stack + frame.rnum]
                invoke core_abi.abi_phys_reg_name
                a2 = r0
            else
                a0 = mem64[stack + frame.rnum]
                addr_stack @a1, frame.fmt_buf
                invoke ext_fmt_phys_reg
                a2 = r0
            end
            a0 = mem64[stack + frame.msg_p]
            a1 = mem64[stack + frame.msg_e]
            invoke ext_buf_app
            a0 := r0
            a1 = mem64[stack + frame.msg_e]
            addr.near @a2, ext_s_ad_p4
            invoke ext_buf_app
            mem64[stack + frame.msg_p] = r0
            t0 = mem64[stack + frame.col_abi]
            if t0 ~= 0 then
                a0 = t0
                invoke core_abi.abi_canon_name
                a2 = r0
            else
                a2 = mem64[state + kyogre.ST_ABI_NAME]
                if a2 == 0 then
                    t0 = mem64[state + kyogre.ST_ARCH]
                    if t0 == kyogre.ARCH_AARCH64 then
                        addr.near @a2, ext_s_ad_a64
                    else
                        addr.near @a2, ext_s_ad_x64
                    end
                end
            end
            a0 = mem64[stack + frame.msg_p]
            a1 = mem64[stack + frame.msg_e]
            invoke ext_buf_app
            a0 = ctx
            a1 = line
            a2 = mem64[stack + frame.msg_s]
            invoke ext_err
            goto .ret

        .err_unk:
            a0 = 256
            invoke sys.alloc
            mem64[stack + frame.msg_s] = r0
            a1 = r0
            a1 += 255
            mem64[stack + frame.msg_e] = a1
            a0 := r0
            addr.near @a2, ext_s_ad_unk1
            invoke ext_buf_app
            a0 := r0
            a1 = mem64[stack + frame.msg_e]
            a2 = mem64[stack + frame.disp]
            invoke ext_buf_app
            a0 := r0
            a1 = mem64[stack + frame.msg_e]
            addr.near @a2, ext_s_ad_unk2
            invoke ext_buf_app
            a0 = ctx
            a1 = line
            a2 = mem64[stack + frame.msg_s]
            invoke ext_err
            goto .ad_fail
        .err_ad_role:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_role
            invoke ext_err
            goto .ad_fail
        .err_ad_phys:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_phys
            invoke ext_err
            goto .ad_fail
        .err_syn:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_ad
            invoke ext_err
        .ad_fail:
            a0 = ctx
            invoke ext_skip_eol
        .ret:
        end
        ret
    end

// ---- Block Statement Loop ----
// parse_block(a0=ctx, a1=stop_mask) -> r0=stop_reason (0 on EOF/error), r1=stop_line (for STOP_UNTIL/STOP_WHEN)
ext_parse_block:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
        let ctx @ abi.s0, smask @ abi.s1, tok @ abi.s2, kw @ abi.s3, line @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dula: u64[7], ma: u64[7], exp_id: u64, raw_insn: u64), align 16
            ctx = a0
            smask = a1

        .stmt_loop:
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_eof
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_EOF then
                goto .err_eof
            end
            if t0 == kyogre.TOK_NEWLINE then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                goto .stmt_loop
            end

        .chk_labels:
            a0 = ctx
            invoke ext_cur_tok
            tok = r0
            t0 = mem64[tok + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                if t0 ~= kyogre.TOK_DOT_IDENT then
                    goto .after_labels
                end
            end
            a0 = ctx
            a1 = 1
            invoke ext_peek_tok
            if r0 == 0 then
                goto .after_labels
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_COLON then
                goto .after_labels
            end
            // `alias:32 = ...` / `alias:32 := ...` / `alias:32 += ...` is a 32-bit view statement, not a label
            t0 = mem64[tok + kyogre.TK_KIND]
            if t0 == kyogre.TOK_IDENT then
                t1 = mem64[ctx + EC_PORTABLE]
                if t1 ~= 0 then
                    a0 = ctx
                    a1 = 1
                    invoke ext_check_w32
                    if r0 == 1 then
                        a0 = ctx
                        a1 = 3
                        invoke ext_peek_tok
                        if r0 ~= 0 then
                            t0 = mem64[r0 + kyogre.TK_KIND]
                            if t0 == kyogre.TOK_EQ then
                                goto .after_labels
                            end
                            if t0 == kyogre.TOK_COLONEQ then
                                goto .after_labels
                            end
                            a0 = t0
                            invoke ext_compound_to_binop
                            if r0 ~= 0 then
                                goto .after_labels
                            end
                        end
                    end
                else
                    a0 = ctx
                    a1 = 2
                    invoke ext_peek_tok
                    if r0 ~= 0 then
                        t0 = mem64[r0 + kyogre.TK_KIND]
                        if t0 == kyogre.TOK_INT then
                            t0 = mem64[r0 + kyogre.TK_HI]
                            if t0 == 0 then
                                t0 = mem64[r0 + kyogre.TK_LO]
                                if t0 == 32 then
                                    a0 = ctx
                                    a1 = 3
                                    invoke ext_peek_tok
                                    if r0 ~= 0 then
                                        t0 = mem64[r0 + kyogre.TK_KIND]
                                        if t0 == kyogre.TOK_COLONEQ then
                                            goto .after_labels
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            // Consume label + ':' and define user label (preserves normal scoping!)
            a0 = ctx
            a1 = 2
            invoke ext_adv
            addr_stack @a0, frame.dula
            t0 = mem64[tok + kyogre.TK_KIND]
            if t0 == kyogre.TOK_DOT_IDENT then
                t1 = 1
            else
                t1 = 0
            end
            mem64[a0 + core.DULA_IS_LOCAL] = t1
            t0 = mem64[tok + kyogre.TK_TEXT]
            mem64[a0 + core.DULA_NAME] = t0
            t0 = mem64[ctx + EC_MOD]
            mem64[a0 + core.DULA_MOD] = t0
            t0 = mem64[ctx + EC_SCOPE_PTR]
            mem64[a0 + core.DULA_SCOPE_PTR] = t0
            t0 = mem64[ctx + EC_BITS]
            mem64[a0 + core.DULA_BITS] = t0
            t0 = mem64[ctx + EC_FILE]
            mem64[a0 + core.DULA_FILE] = t0
            t0 = mem64[tok + kyogre.TK_LINE]
            mem64[a0 + core.DULA_LINE] = t0
            invoke core.define_user_label
            a0 = ctx
            invoke ext_al_clear
            goto .chk_labels

        .after_labels:
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .err_eof
            end
            tok = r0
            t0 = mem64[tok + kyogre.TK_KIND]
            if t0 == kyogre.TOK_EOF then
                goto .err_eof
            end
            if t0 == kyogre.TOK_NEWLINE then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                goto .stmt_loop
            end
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_bad_st
            end
            kw = mem64[tok + kyogre.TK_TEXT]
            line = mem64[tok + kyogre.TK_LINE]

            // Check terminators: end, else, elseif, until, when
            a0 = kw
            addr.near @a1, ext_kw_end
            invoke sys.streq
            if r0 ~= 0 then
                t0 = smask
                t0 &= STOP_END
                if t0 == 0 then
                    goto .err_unexp_kw
                end
                mem64[ctx + EC_END_LINE] = line
                a0 = ctx
                a1 = 1
                invoke ext_adv
                a0 = ctx
                invoke ext_expect_eol
                r0 = STOP_END
                r1 = line
                goto .ret
            end

            a0 = kw
            addr.near @a1, ext_kw_else
            invoke sys.streq
            if r0 ~= 0 then
                t0 = smask
                t0 &= STOP_ELSE
                if t0 == 0 then
                    goto .err_unexp_kw
                end
                a0 = ctx
                a1 = 1
                invoke ext_adv
                t0 = smask
                t0 &= STOP_WHEN
                if t0 == 0 then
                    a0 = ctx
                    invoke ext_expect_eol
                end
                r0 = STOP_ELSE
                r1 = line
                goto .ret
            end

            a0 = kw
            addr.near @a1, ext_kw_elseif
            invoke sys.streq
            if r0 ~= 0 then
                t0 = smask
                t0 &= STOP_ELSEIF
                if t0 == 0 then
                    goto .err_unexp_kw
                end
                a0 = ctx
                a1 = 1
                invoke ext_adv
                r0 = STOP_ELSEIF
                r1 = line
                goto .ret
            end

            a0 = kw
            addr.near @a1, ext_kw_until
            invoke sys.streq
            if r0 ~= 0 then
                t0 = smask
                t0 &= STOP_UNTIL
                if t0 == 0 then
                    goto .err_unexp_kw
                end
                a0 = ctx
                a1 = 1
                invoke ext_adv
                r0 = STOP_UNTIL
                r1 = line
                goto .ret
            end

            a0 = kw
            addr.near @a1, ext_kw_when
            invoke sys.streq
            if r0 ~= 0 then
                t0 = smask
                t0 &= STOP_WHEN
                if t0 == 0 then
                    goto .err_unexp_kw
                end
                a0 = ctx
                a1 = 1
                invoke ext_adv
                r0 = STOP_WHEN
                r1 = line
                goto .ret
            end

            // Nested `do`
            a0 = kw
            addr.near @a1, ext_kw_do
            invoke sys.streq
            if r0 ~= 0 then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                a0 = ctx
                invoke ext_expect_eol
                a0 = debug_info.EXP_SCOPED_DO
                a1 = mem64[ctx + EC_FILE]
                a2 = line
                addr.near @a3, ext_kw_do
                a4 = 0
                invoke debug_info.push_exp
                mem64[stack + frame.exp_id] = r0
                a0 = ctx
                invoke ext_push_scope
                a0 = ctx
                a1 = STOP_END
                invoke ext_parse_block
                a0 = ctx
                invoke ext_pop_scope
                a0 = mem64[stack + frame.exp_id]
                invoke debug_info.pop_exp
                goto .stmt_loop
            end

            // `let`
            a0 = kw
            addr.near @a1, ext_kw_let
            invoke sys.streq
            if r0 ~= 0 then
                a0 = debug_info.EXP_SCOPED_LET
                a1 = mem64[ctx + EC_FILE]
                a2 = line
                addr.near @a3, ext_kw_let
                a4 = 0
                invoke debug_info.push_exp
                mem64[stack + frame.exp_id] = r0
                a0 = ctx
                a1 = line
                invoke ext_parse_let
                a0 = mem64[stack + frame.exp_id]
                invoke debug_info.pop_exp
                goto .stmt_loop
            end

            // `if`
            a0 = kw
            addr.near @a1, ext_kw_if
            invoke sys.streq
            if r0 ~= 0 then
                a0 = debug_info.EXP_SCOPED_IF
                a1 = mem64[ctx + EC_FILE]
                a2 = line
                addr.near @a3, ext_kw_if
                a4 = 0
                invoke debug_info.push_exp
                mem64[stack + frame.exp_id] = r0
                a0 = ctx
                a1 = line
                invoke ext_parse_if
                a0 = mem64[stack + frame.exp_id]
                invoke debug_info.pop_exp
                goto .stmt_loop
            end

            // `while`
            a0 = kw
            addr.near @a1, ext_kw_while
            invoke sys.streq
            if r0 ~= 0 then
                a0 = debug_info.EXP_SCOPED_WHILE
                a1 = mem64[ctx + EC_FILE]
                a2 = line
                addr.near @a3, ext_kw_while
                a4 = 0
                invoke debug_info.push_exp
                mem64[stack + frame.exp_id] = r0
                a0 = ctx
                a1 = line
                invoke ext_parse_while
                a0 = mem64[stack + frame.exp_id]
                invoke debug_info.pop_exp
                goto .stmt_loop
            end

            // `repeat`
            a0 = kw
            addr.near @a1, ext_kw_repeat
            invoke sys.streq
            if r0 ~= 0 then
                a0 = debug_info.EXP_SCOPED_REPEAT
                a1 = mem64[ctx + EC_FILE]
                a2 = line
                addr.near @a3, ext_kw_repeat
                a4 = 0
                invoke debug_info.push_exp
                mem64[stack + frame.exp_id] = r0
                a0 = ctx
                a1 = line
                invoke ext_parse_repeat
                a0 = mem64[stack + frame.exp_id]
                invoke debug_info.pop_exp
                goto .stmt_loop
            end

            // `match`
            a0 = kw
            addr.near @a1, ext_kw_match
            invoke sys.streq
            if r0 ~= 0 then
                a0 = debug_info.EXP_SCOPED_MATCH
                a1 = mem64[ctx + EC_FILE]
                a2 = line
                addr.near @a3, ext_kw_match
                a4 = 0
                invoke debug_info.push_exp
                mem64[stack + frame.exp_id] = r0
                a0 = ctx
                a1 = line
                invoke ext_parse_match
                a0 = mem64[stack + frame.exp_id]
                invoke debug_info.pop_exp
                goto .stmt_loop
            end

            // `break`
            a0 = kw
            addr.near @a1, ext_kw_break
            invoke sys.streq
            if r0 ~= 0 then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                a0 = ctx
                invoke ext_expect_eol
                t0 = mem64[ctx + EC_LOOP_LEN]
                if t0 == 0 then
                    a0 = ctx
                    a1 = line
                    addr.near @a2, ext_m_brk
                    invoke ext_err
                    goto .stmt_loop
                end
                t0 -= 1
                t0 <<= 4
                t1 = mem64[ctx + EC_LOOPS]
                t1 += t0
                a1 = mem64[t1]
                a0 = ctx
                a2 = line
                invoke ext_emit_jump_priv
                // Merge current alias state into top loop's brk_mask, then mark DEAD
                t0 = mem64[ctx + EC_AL_WNAME]
                if t0 ~= 0 then
                    t0 = mem64[ctx + EC_LOOP_LEN]
                    t0 -= 1
                    t0 <<= 7
                    t1 = mem64[ctx + EC_AL_LOOPS]
                    t1 += t0
                    a0 = mem64[t1 + ALF_BRK]
                    a1 = mem64[ctx + EC_AL_MASK]
                    invoke ext_al_join
                    t0 = mem64[ctx + EC_LOOP_LEN]
                    t0 -= 1
                    t0 <<= 7
                    t1 = mem64[ctx + EC_AL_LOOPS]
                    t1 += t0
                    mem64[t1 + ALF_BRK] = r0
                    t0 = 64
                    mem64[ctx + EC_AL_MASK] = t0
                end
                goto .stmt_loop
            end

            // `continue`
            a0 = kw
            addr.near @a1, ext_kw_continue
            invoke sys.streq
            if r0 ~= 0 then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                a0 = ctx
                invoke ext_expect_eol
                t0 = mem64[ctx + EC_LOOP_LEN]
                if t0 == 0 then
                    a0 = ctx
                    a1 = line
                    addr.near @a2, ext_m_cnt
                    invoke ext_err
                    goto .stmt_loop
                end
                t0 -= 1
                t0 <<= 4
                t1 = mem64[ctx + EC_LOOPS]
                t1 += t0
                a1 = mem64[t1 + 8]
                a0 = ctx
                a2 = line
                invoke ext_emit_jump_priv
                // Merge current alias state into top loop's cont_mask, then mark DEAD
                t0 = mem64[ctx + EC_AL_WNAME]
                if t0 ~= 0 then
                    t0 = mem64[ctx + EC_LOOP_LEN]
                    t0 -= 1
                    t0 <<= 7
                    t1 = mem64[ctx + EC_AL_LOOPS]
                    t1 += t0
                    a0 = mem64[t1 + ALF_CONT]
                    a1 = mem64[ctx + EC_AL_MASK]
                    invoke ext_al_join
                    t0 = mem64[ctx + EC_LOOP_LEN]
                    t0 -= 1
                    t0 <<= 7
                    t1 = mem64[ctx + EC_AL_LOOPS]
                    t1 += t0
                    mem64[t1 + ALF_CONT] = r0
                    t0 = 64
                    mem64[ctx + EC_AL_MASK] = t0
                end
                goto .stmt_loop
            end

            // `goto`
            a0 = kw
            addr.near @a1, ext_kw_goto
            invoke sys.streq
            if r0 ~= 0 then
                a0 = ctx
                a1 = line
                invoke ext_parse_goto
                goto .stmt_loop
            end

            // `invoke`
            a0 = kw
            addr.near @a1, ext_kw_invoke
            invoke sys.streq
            if r0 ~= 0 then
                a0 = ctx
                a1 = line
                invoke ext_parse_invoke
                goto .stmt_loop
            end

            // `assert_distinct`
            a0 = kw
            addr.near @a1, ext_kw_assert_distinct
            invoke sys.streq
            if r0 ~= 0 then
                a0 = ctx
                a1 = line
                invoke ext_parse_assert_distinct
                goto .stmt_loop
            end

            // Portable-only statement keywords
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                a0 = kw
                addr.near @a1, ext_kw_if_arch
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = 0
                    a2 = line
                    t0 = mem64[state + kyogre.ST_ABI]
                    if t0 == kyogre.ABI_DARWIN_A64 then
                        a3 = (1 << kyogre.ABI_DARWIN_A64) | (1 << kyogre.ABI_SYSV_X64)
                    else
                        a3 = EXT_PORT_MASK
                    end
                    invoke ext_parse_native_arm
                    a0 = ctx
                    invoke ext_al_clear
                    goto .stmt_loop
                end
                a0 = kw
                addr.near @a1, ext_kw_if_abi
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = 1
                    a2 = line
                    t0 = mem64[state + kyogre.ST_ABI]
                    if t0 == kyogre.ABI_DARWIN_A64 then
                        a3 = (1 << kyogre.ABI_DARWIN_A64) | (1 << kyogre.ABI_SYSV_X64)
                    else
                        a3 = EXT_PORT_MASK
                    end
                    invoke ext_parse_native_arm
                    a0 = ctx
                    invoke ext_al_clear
                    goto .stmt_loop
                end
                a0 = kw
                addr.near @a1, ext_kw_ret
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = 1
                    invoke ext_adv
                    a0 = ctx
                    invoke ext_expect_eol
                    a0 = ctx
                    a1 = line
                    invoke ext_emit_ret
                    t0 = 64
                    mem64[ctx + EC_AL_MASK] = t0
                    goto .stmt_loop
                end
                a0 = kw
                addr.near @a1, ext_kw_movi
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = 1
                    invoke ext_peek_tok
                    if r0 == 0 then
                        goto .err_port_raw
                    end
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 ~= kyogre.TOK_AT then
                        goto .err_port_raw
                    end
                    a0 = ctx
                    a1 = line
                    invoke ext_parse_port_movi
                    goto .stmt_loop
                end
                a0 = kw
                addr.near @a1, ext_kw_frame
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = line
                    invoke ext_parse_port_frame
                    goto .stmt_loop
                end
                a0 = kw
                addr.near @a1, ext_kw_addr
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = 1
                    invoke ext_peek_tok
                    if r0 == 0 then
                        goto .err_port_raw
                    end
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 == kyogre.TOK_AT then
                        // `addr @dst, sym` (±4 GiB PC-relative on A64, ±2 GiB on x86-64)
                        a0 = ctx
                        a1 = line
                        a2 = 1
                        invoke ext_parse_port_addr_near
                        goto .stmt_loop
                    end
                    if t0 ~= kyogre.TOK_DOT then
                        goto .err_port_raw
                    end
                    a0 = ctx
                    a1 = 2
                    invoke ext_peek_tok
                    if r0 == 0 then
                        goto .err_port_raw
                    end
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 ~= kyogre.TOK_IDENT then
                        goto .err_port_raw
                    end
                    a0 = mem64[r0 + kyogre.TK_TEXT]
                    addr.near @a1, ext_kw_near
                    invoke sys.streq
                    if r0 ~= 0 then
                        a0 = ctx
                        a1 = line
                        a2 = 0
                        invoke ext_parse_port_addr_near
                        goto .stmt_loop
                    end
                    a0 = ctx
                    a1 = 2
                    invoke ext_peek_tok
                    a0 = mem64[r0 + kyogre.TK_TEXT]
                    addr.near @a1, ext_kw_page
                    invoke sys.streq
                    if r0 ~= 0 then
                        a0 = ctx
                        a1 = line
                        a2 = 2
                        invoke ext_parse_port_addr_near
                        goto .stmt_loop
                    end
                    a0 = ctx
                    a1 = 2
                    invoke ext_peek_tok
                    a0 = mem64[r0 + kyogre.TK_TEXT]
                    addr.near @a1, ext_kw_far
                    invoke sys.streq
                    if r0 == 0 then
                        goto .err_port_raw
                    end
                    a0 = ctx
                    a1 = line
                    a2 = 2
                    invoke ext_parse_port_addr_near
                    goto .stmt_loop
                end
                a0 = kw
                addr.near @a1, ext_kw_addr_stack
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = line
                    invoke ext_parse_port_addr_stack
                    goto .stmt_loop
                end
                a0 = kw
                addr.near @a1, ext_kw_tail_invoke
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = line
                    invoke ext_parse_port_tail_invoke
                    goto .stmt_loop
                end
                a0 = kw
                addr.near @a1, ext_kw_invoke_ind
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = 0
                    a2 = line
                    invoke ext_parse_port_invoke_ind
                    goto .stmt_loop
                end
                a0 = kw
                addr.near @a1, ext_kw_tail_invoke_ind
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = 1
                    a2 = line
                    invoke ext_parse_port_invoke_ind
                    goto .stmt_loop
                end
            end

            // Memory store `memW[p] = s` (reject smemW on store)
            a0 = kw
            invoke ext_mem_width
            if r0 ~= 0 then
                if r1 == 0 then
                    a1 = r0
                    a0 = ctx
                    a2 = line
                    invoke ext_parse_store
                    goto .stmt_loop
                end
            end

            // Assignment `d = ...` / `d:32 = ...` or compound update `d += ...` / `d:32 += ...`?
            a0 = ctx
            a1 = 1
            invoke ext_peek_tok
            if r0 ~= 0 then
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_EQ then
                    a0 = ctx
                    a1 = kw
                    a2 = line
                    invoke ext_parse_assign
                    goto .stmt_loop
                end
                if t0 == kyogre.TOK_COLONEQ then
                    a0 = ctx
                    a1 = kw
                    a2 = line
                    invoke ext_parse_elide_copy
                    goto .stmt_loop
                end
                a0 = t0
                invoke ext_compound_to_binop
                if r0 ~= 0 then
                    a2 = r0
                    a0 = ctx
                    a1 = kw
                    a3 = line
                    invoke ext_parse_compound
                    goto .stmt_loop
                end
                // Check `d:32 = ...` / `d:32 := ...` / `d:32 <op>= ...`
                a0 = ctx
                a1 = 1
                invoke ext_peek_tok
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_COLON then
                    t1 = mem64[ctx + EC_PORTABLE]
                    if t1 ~= 0 then
                        a0 = ctx
                        a1 = 1
                        invoke ext_check_w32
                        if r0 == 1 then
                            a0 = ctx
                            a1 = 3
                            invoke ext_peek_tok
                            if r0 ~= 0 then
                                t0 = mem64[r0 + kyogre.TK_KIND]
                                if t0 == kyogre.TOK_COLONEQ then
                                    t1 = 1
                                    mem64[ctx + EC_W32] = t1
                                    a0 = ctx
                                    a1 = kw
                                    a2 = line
                                    invoke ext_parse_elide_copy
                                    goto .stmt_loop
                                end
                                if t0 == kyogre.TOK_EQ then
                                    t1 = 1
                                    mem64[ctx + EC_W32] = t1
                                    a0 = ctx
                                    a1 = kw
                                    a2 = line
                                    invoke ext_parse_assign
                                    goto .stmt_loop
                                end
                                a0 = t0
                                invoke ext_compound_to_binop
                                if r0 ~= 0 then
                                    t1 = 1
                                    mem64[ctx + EC_W32] = t1
                                    a2 = r0
                                    a0 = ctx
                                    a1 = kw
                                    a3 = line
                                    invoke ext_parse_compound
                                    goto .stmt_loop
                                end
                            end
                        end
                    else
                        a0 = ctx
                        a1 = 2
                        invoke ext_peek_tok
                        if r0 ~= 0 then
                            t0 = mem64[r0 + kyogre.TK_KIND]
                            if t0 == kyogre.TOK_INT then
                                t0 = mem64[r0 + kyogre.TK_HI]
                                if t0 == 0 then
                                    t0 = mem64[r0 + kyogre.TK_LO]
                                    if t0 == 32 then
                                        a0 = ctx
                                        a1 = 3
                                        invoke ext_peek_tok
                                        if r0 ~= 0 then
                                            t0 = mem64[r0 + kyogre.TK_KIND]
                                            if t0 == kyogre.TOK_COLONEQ then
                                                t1 = 1
                                                mem64[ctx + EC_W32] = t1
                                                a0 = ctx
                                                a1 = kw
                                                a2 = line
                                                invoke ext_parse_elide_copy
                                                goto .stmt_loop
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            // Reject directives inside do ... end
            a0 = kw
            invoke core.is_directive
            if r0 ~= 0 then
                a0 = ctx
                a1 = line
                addr.near @a2, ext_m_dir
                invoke ext_err
                goto .skip_next
            end

            // In portable blocks outside native arms, raw instructions are rejected
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 ~= 0 then
                goto .err_port_raw
            end

            // Mechanical instruction expansions (addr, ldsym, movi) inside do ... end
            addr_stack @a0, frame.ma
            t0 = mem64[ctx + EC_TOKS]
            mem64[a0 + frames.MA_TOKS] = t0
            t0 = mem64[ctx + EC_NTOKS]
            mem64[a0 + frames.MA_NTOKS] = t0
            t0 = mem64[ctx + EC_POS_PTR]
            mem64[a0 + frames.MA_POS_PTR] = t0
            t0 = mem64[ctx + EC_FILE]
            mem64[a0 + frames.MA_FILE] = t0
            t0 = mem64[ctx + EC_MOD]
            mem64[a0 + frames.MA_MOD] = t0
            t0 = mem64[ctx + EC_SCOPE_PTR]
            t0 = mem64[t0]
            mem64[a0 + frames.MA_SCOPE] = t0
            t0 = mem64[ctx + EC_BITS]
            mem64[a0 + frames.MA_BITS] = t0
            invoke frames.try_expand_mech_insn
            if r0 ~= 0 then
                goto .stmt_loop
            end

            // Raw assembly instruction inside do ... end
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                a0 = mem64[ctx + EC_TOKS]
                a1 = mem64[ctx + EC_NTOKS]
                a2 = mem64[ctx + EC_POS_PTR]
                a3 = mem64[ctx + EC_FILE]
                a4 = mem64[ctx + EC_BITS]
                invoke x86_enc.parse_insn
            else
                a0 = mem64[ctx + EC_TOKS]
                a1 = mem64[ctx + EC_NTOKS]
                a2 = mem64[ctx + EC_POS_PTR]
                a3 = mem64[ctx + EC_FILE]
                invoke a64_enc.parse_insn
            end
            if r0 == 0 then
                goto .skip_next
            end
            mem64[stack + frame.raw_insn] = r0
            a0 = ctx
            invoke ext_expect_eol
            a0 = ctx
            a1 = mem64[stack + frame.raw_insn]
            a2 = line
            invoke ext_emit_stmt
            // Raw user-authored instruction inside do...end is NOT sugar (SN_SUGAR = 0)
            invoke core.cur_stmt_count
            if r0 ~= 0 then
                a0 := r0
                a0 -= 1
                invoke core.cur_stmt_ptr
                t0 = 0
                mem64[r0 + kyogre.SN_SUGAR] = t0
            end
            goto .stmt_loop

        .err_port_raw:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_raw
            invoke ext_err
            goto .skip_next
        .err_unexp_kw:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_unexp_kw
            invoke ext_err
            goto .skip_next
        .err_bad_st:
            a0 = ctx
            a1 = mem64[tok + kyogre.TK_LINE]
            addr.near @a2, ext_m_bad_st
            invoke ext_err
        .skip_next:
            a0 = ctx
            invoke ext_skip_eol
            goto .stmt_loop
        .err_eof:
            a0 = ctx
            a1 = 0
            addr.near @a2, ext_m_eof
            invoke ext_err
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

// ---- Top-Level Entry Point ----
// parse_do_block(a0=ParseDoArgs*)
parse_do_block:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let args @ abi.s0, do_line @ abi.s1, is_port @ abi.s2, ctx @ abi.s3, exp_id @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            args = a0

            // Consume `do` and EOL
            a1 = mem64[args + PDOA_POS_PTR]
            a1 = mem64[a1]
            a0 = mem64[args + PDOA_TOKS]
            invoke lexer.tok_ptr
            do_line = mem64[r0 + kyogre.TK_LINE]

            // Must be in 64-bit mode
            t0 = mem64[args + PDOA_BITS]
            if t0 ~= 64 then
                a0 = mem64[args + PDOA_FILE]
                a1 = do_line
                addr.near @a2, ext_m_mode64
                invoke sys.diag_err
                a0 = mem64[args + PDOA_TOKS]
                a1 = mem64[args + PDOA_NTOKS]
                a2 = mem64[args + PDOA_POS_PTR]
                invoke core.skip_eol
                goto .ret
            end

            t1 = mem64[args + PDOA_POS_PTR]
            t0 = mem64[t1]
            t0 += 1
            mem64[t1] = t0

            // Portable by default; `do native` selects arch-specific scoped mode
            is_port = 1
            a2 = mem64[args + PDOA_NTOKS]
            if t0 <s a2 then
                a0 = mem64[args + PDOA_TOKS]
                a1 = t0
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_IDENT then
                    a0 = mem64[r0 + kyogre.TK_TEXT]
                    addr.near @a1, ext_kw_native
                    invoke sys.streq
                    if r0 ~= 0 then
                        t1 = mem64[args + PDOA_POS_PTR]
                        t0 = mem64[t1]
                        t0 += 1
                        mem64[t1] = t0
                        is_port = 0
                    end
                end
            end
            if is_port ~= 0 then
                t0 = mem64[state + kyogre.ST_ABI]
                if t0 ~= kyogre.ABI_AAPCS64 then
                    if t0 ~= kyogre.ABI_DARWIN_A64 then
                        if t0 ~= kyogre.ABI_SYSV_X64 then
                            a0 = mem64[args + PDOA_FILE]
                            a1 = do_line
                            addr.near @a2, ext_m_port_abi
                            invoke sys.diag_err
                            a0 = mem64[args + PDOA_TOKS]
                            a1 = mem64[args + PDOA_NTOKS]
                            a2 = mem64[args + PDOA_POS_PTR]
                            invoke core.skip_eol
                            goto .ret
                        end
                    end
                end
            end

            a0 = mem64[args + PDOA_TOKS]
            a1 = mem64[args + PDOA_NTOKS]
            a2 = mem64[args + PDOA_POS_PTR]
            a3 = mem64[args + PDOA_FILE]
            invoke core.expect_eol

            // Allocate ExtCtx and stacks
            a0 = EC_SIZE
            invoke sys.alloc
            ctx = r0
            t0 = mem64[args + PDOA_TOKS]
            mem64[ctx + EC_TOKS] = t0
            t0 = mem64[args + PDOA_NTOKS]
            mem64[ctx + EC_NTOKS] = t0
            t0 = mem64[args + PDOA_POS_PTR]
            mem64[ctx + EC_POS_PTR] = t0
            t0 = mem64[args + PDOA_MOD]
            mem64[ctx + EC_MOD] = t0
            t0 = mem64[args + PDOA_SCOPE_PTR]
            mem64[ctx + EC_SCOPE_PTR] = t0
            t0 = mem64[args + PDOA_BITS]
            mem64[ctx + EC_BITS] = t0
            t0 = mem64[args + PDOA_FILE]
            mem64[ctx + EC_FILE] = t0
            mem64[ctx + EC_PORTABLE] = is_port

            a0 = EXT_MAX_ALIASES * 32
            invoke sys.alloc
            mem64[ctx + EC_ALIASES] = r0
            a0 = EXT_MAX_DEPTH * 8
            invoke sys.alloc
            mem64[ctx + EC_MARKS] = r0
            a0 = EXT_MAX_DEPTH * 16
            invoke sys.alloc
            mem64[ctx + EC_LOOPS] = r0

            // Enable cross-target `let` alias clobber tracking when collecting advise in portable `do`
            t0 = 0
            mem64[ctx + EC_AL_MASK] = t0
            mem64[ctx + EC_AL_WNAME] = t0
            mem64[ctx + EC_AL_WLINE] = t0
            mem64[ctx + EC_AL_LOOPS] = t0
            mem64[ctx + EC_LAST_AT] = t0
            if is_port ~= 0 then
                t0 = mem64[state + kyogre.ST_COLLECT_ADV]
                if t0 ~= 0 then
                    a0 = 6 * 8
                    invoke sys.alloc
                    mem64[ctx + EC_AL_WNAME] = r0
                    a0 = 6 * 8
                    invoke sys.alloc
                    mem64[ctx + EC_AL_WLINE] = r0
                    movi @a0, EXT_MAX_DEPTH * ALF_SIZE
                    invoke sys.alloc
                    mem64[ctx + EC_AL_LOOPS] = r0
                end
            end

            a0 = debug_info.EXP_SCOPED_DO
            a1 = mem64[args + PDOA_FILE]
            a2 = do_line
            addr.near @a3, ext_kw_do
            a4 = 0
            invoke debug_info.push_exp
            exp_id = r0
            a0 = ctx
            invoke ext_push_scope
            a0 = ctx
            a1 = STOP_END
            invoke ext_parse_block
            a0 = ctx
            invoke ext_pop_scope
            a0 = exp_id
            invoke debug_info.pop_exp
        .ret:
        end
        ret
    end

// ---- Portable Profile Helpers & Native Arms ----

align 4
// ext_is_any_arch_reg(a0=name) -> r0=1 if register on ANY supported target (x86-64 or AArch64)
ext_is_any_arch_reg:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let name @ abi.s0
        frame save abi.lr, abi.s0, align 16
            name = a0
            invoke x86_enc.is_reg
            if r0 ~= 0 then
                r0 = 1
                goto .ret
            end
            a0 = name
            invoke a64_enc.is_reg
            if r0 ~= 0 then
                r0 = 1
                goto .ret
            end
            r0 = 0
        .ret:
        end
        ret
    end

// ext_is_portable_role(x0=role_name) -> x0=1 if arg0..5, ret0..1, t0..1, s0..5 else 0
// ext_is_portable_role(a0=role_name) -> r0=1 if arg0..5, ret0..1, t0..1, s0..5 else 0
ext_is_portable_role:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        a1 = mem8[a0]
        a1 |= 32
        if a1 == 'a' then
            a1 = mem8[a0 + 1]
            a1 |= 32
            if a1 ~= 'r' then
                goto .pr_no
            end
            a1 = mem8[a0 + 2]
            a1 |= 32
            if a1 ~= 'g' then
                goto .pr_no
            end
            a1 = mem8[a0 + 3]
            a1 -= '0'
            if a1 >u 5 then
                goto .pr_no
            end
            a1 = mem8[a0 + 4]
            if a1 ~= 0 then
                goto .pr_no
            end
            r0 = 1
            ret
        elseif a1 == 'r' then
            a1 = mem8[a0 + 1]
            a1 |= 32
            if a1 ~= 'e' then
                goto .pr_no
            end
            a1 = mem8[a0 + 2]
            a1 |= 32
            if a1 ~= 't' then
                goto .pr_no
            end
            a1 = mem8[a0 + 3]
            a1 -= '0'
            if a1 >u 1 then
                goto .pr_no
            end
            a1 = mem8[a0 + 4]
            if a1 ~= 0 then
                goto .pr_no
            end
            r0 = 1
            ret
        elseif a1 == 't' then
            a1 = mem8[a0 + 1]
            a1 -= '0'
            if a1 >u 1 then
                goto .pr_no
            end
            a1 = mem8[a0 + 2]
            if a1 ~= 0 then
                goto .pr_no
            end
            r0 = 1
            ret
        elseif a1 == 's' then
            a1 = mem8[a0 + 1]
            a1 -= '0'
            if a1 >u 5 then
                goto .pr_no
            end
            a1 = mem8[a0 + 2]
            if a1 ~= 0 then
                goto .pr_no
            end
            r0 = 1
            ret
        end
    .pr_no:
        r0 = 0
        ret
    end

// ext_check_w32(a0=ctx, a1=delta) -> r0=0(none), 1(:32), -1(invalid :N)
ext_check_w32:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, delta @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            ctx = a0
            delta = a1
            t0 = mem64[ctx + EC_PORTABLE]
            if t0 == 0 then
                r0 = 0
                goto .cw_ret
            end
            invoke ext_peek_tok
            if r0 == 0 then
                r0 = 0
                goto .cw_ret
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_COLON then
                r0 = 0
                goto .cw_ret
            end
            a0 = ctx
            a1 = delta
            a1 += 1
            invoke ext_peek_tok
            if r0 == 0 then
                r0 = -1
                goto .cw_ret
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_INT then
                r0 = -1
                goto .cw_ret
            end
            t0 = mem64[r0 + kyogre.TK_HI]
            if t0 ~= 0 then
                r0 = -1
                goto .cw_ret
            end
            t0 = mem64[r0 + kyogre.TK_LO]
            if t0 ~= 32 then
                r0 = -1
                goto .cw_ret
            end
            r0 = 1
        .cw_ret:
        end
        ret
    end

// ext_record_port_check(a0=PortCheckArgs*)
ext_record_port_check:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let args @ abi.s0, ncap @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            args = a0
            t0 = mem64[state + kyogre.ST_PCHK_LEN]
            t1 = mem64[state + kyogre.ST_PCHK_CAP]
            if t0 >=s t1 then
                if t1 == 0 then
                    ncap = 64
                else
                    ncap = t1
                    ncap <<= 1
                end
                a0 = ncap
                t0 = PCHK_SIZE
                a0 *= t0
                invoke sys.alloc
                t0 = mem64[state + kyogre.ST_PCHK_LEN]
                if t0 ~= 0 then
                    a1 = mem64[state + kyogre.ST_PCHKS]
                    a2 = t0
                    t1 = PCHK_SIZE
                    a2 *= t1
                    a3 = 0
                    while a3 <s a2 do
                        a4 = mem64[a1 + a3]
                        mem64[r0 + a3] = a4
                        a3 += 8
                    end
                end
                mem64[state + kyogre.ST_PCHKS] = r0
                mem64[state + kyogre.ST_PCHK_CAP] = ncap
            end
            t0 = mem64[state + kyogre.ST_PCHK_LEN]
            a1 = mem64[state + kyogre.ST_PCHKS]
            t1 = t0
            a2 = PCHK_SIZE
            t1 *= a2
            a1 += t1
            t0 += 1
            mem64[state + kyogre.ST_PCHK_LEN] = t0

            a2 = mem64[args + PCA_CTX]
            t0 = mem64[args + PCA_KIND]
            mem64[a1 + PCHK_KIND] = t0
            t0 = mem64[a2 + EC_MOD]
            mem64[a1 + PCHK_MOD] = t0
            t0 = mem64[a2 + EC_SCOPE_PTR]
            t0 = mem64[t0]
            mem64[a1 + PCHK_SCOPE] = t0
            t0 = 0
            t1 = mem64[a2 + EC_FRAME]
            if t1 ~= 0 then
                t0 = mem64[t1 + frames.FR_ID]
            end
            mem64[a1 + PCHK_FID] = t0
            t0 = mem64[args + PCA_EXPR]
            mem64[a1 + PCHK_EXPR] = t0
            t0 = mem64[args + PCA_SLOT]
            mem64[a1 + PCHK_SLOT] = t0
            t0 = mem64[args + PCA_AUX1]
            mem64[a1 + PCHK_AUX1] = t0
            t0 = mem64[args + PCA_AUX2]
            mem64[a1 + PCHK_AUX2] = t0
            t0 = mem64[args + PCA_LINE]
            mem64[a1 + PCHK_LINE] = t0
            t0 = mem64[a2 + EC_FILE]
            mem64[a1 + PCHK_FILE] = t0
        end
        ret
    end

// validate_port_checks(): validate all deferred portable operand checks after parsing
// validate_port_checks(): validate all deferred portable operand checks after parsing
validate_port_checks:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let i @ abi.s0, nlen @ abi.s1, pchk @ abi.s2, lo @ abi.s3, hi @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(x86_ok: u64, a64_ok: u64), align 16
            nlen = mem64[state + kyogre.ST_PCHK_LEN]
            if nlen == 0 then
                goto .vpc_ret
            end
            invoke core.reset_const_caches

            i = 0
        .vpc_loop:
            if i >=s nlen then
                goto .vpc_ret
            end
            pchk = i
            t0 = PCHK_SIZE
            pchk *= t0
            t0 = mem64[state + kyogre.ST_PCHKS]
            pchk += t0

            t0 = mem64[pchk + PCHK_MOD]
            mem64[state + kyogre.ST_CUR_MOD] = t0
            t0 = mem64[pchk + PCHK_SCOPE]
            mem64[state + kyogre.ST_CUR_SCOPE] = t0
            t0 = mem64[pchk + PCHK_FID]
            mem64[state + kyogre.ST_EVAL_FRAME] = t0
            t0 = -1
            mem64[state + kyogre.ST_EVAL_REGION] = t0
            t0 = 0
            mem64[state + kyogre.ST_LAYOUT_ONLY] = t0
            mem64[state + kyogre.ST_ALLOW_UNRES] = t0
            t0 = 1
            mem64[state + kyogre.ST_DOLLAR_INV] = t0
            t0 = -1
            t0 >>= 1
            mem64[state + kyogre.ST_MAX_ORD] = t0

            a0 = mem64[pchk + PCHK_EXPR]
            invoke expr.eval
            t0 = 0
            mem64[state + kyogre.ST_EVAL_FRAME] = t0
            mem64[state + kyogre.ST_DOLLAR_INV] = t0
            if a3 == 0 then
                goto .vpc_next
            end
            t0 = a2
            t0 &= kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP
            if t0 ~= 0 then
                addr.near @a2, ext_m_port_int
                goto .vpc_emit_err
            end

            lo = r0
            hi = a1
            t0 = mem64[pchk + PCHK_KIND]
            if t0 == PCHK_K_ALU then
                if hi ~= 0 then
                    goto .vpc_err_rng
                end
                if lo >u 4095 then
                    goto .vpc_err_rng
                end
                goto .vpc_next
            elseif t0 == PCHK_K_MOV then
                if hi == 0 then
                    movi @t0, 65535
                    if lo >u t0 then
                        goto .vpc_err_rng
                    end
                    goto .vpc_next
                end
                t0 = -1
                if hi ~= t0 then
                    goto .vpc_err_rng
                end
                t0 = -65536
                if lo <u t0 then
                    goto .vpc_err_rng
                end
                goto .vpc_next
            elseif t0 == PCHK_K_LOG then
                t0 = 0
                mem64[stack + frame.x86_ok] = t0
                mem64[stack + frame.a64_ok] = t0
                t0 = mem64[pchk + PCHK_AUX1]
                if t0 == 0 then
                    if hi ~= 0 then
                        t1 = -1
                        if hi ~= t1 then
                            goto .vpc_log_chk
                        end
                        if lo >=s 0 then
                            goto .vpc_log_chk
                        end
                    end
                    t0 = sext32(lo)
                    if t0 == lo then
                        t1 = 1
                    else
                        t1 = 0
                    end
                    mem64[stack + frame.x86_ok] = t1
                    a0 = lo
                    a1 = 64
                    invoke a64_enc.encode_bitmask
                    mem64[stack + frame.a64_ok] = r0
                else
                    if hi == 0 then
                        t0 = lo
                        t0 >>= 32
                        if t0 ~= 0 then
                            goto .vpc_log_chk
                        end
                    else
                        t1 = -1
                        if hi ~= t1 then
                            goto .vpc_log_chk
                        end
                        t0 = lo
                        t0 >>>= 31
                        if t0 ~= t1 then
                            goto .vpc_log_chk
                        end
                    end
                    t0 = 1
                    mem64[stack + frame.x86_ok] = t0
                    a0:32 = lo:32
                    a1 = 32
                    invoke a64_enc.encode_bitmask
                    mem64[stack + frame.a64_ok] = r0
                end
            .vpc_log_chk:
                t0 = mem64[stack + frame.x86_ok]
                t1 = mem64[stack + frame.a64_ok]
                if t0 == 0 then
                    if t1 == 0 then
                        addr.near @a2, ext_m_log_imm_both
                    else
                        addr.near @a2, ext_m_log_imm_x64
                    end
                    goto .vpc_emit_err
                end
                if t1 == 0 then
                    addr.near @a2, ext_m_log_imm_a64
                    goto .vpc_emit_err
                end
                t0 = mem64[pchk + PCHK_SLOT]
                if t0 ~= 0 then
                    a0 = sext32(lo)
                    a1 = a0
                    a1 >>>= 63
                    a2 = mem64[pchk + PCHK_LINE]
                    a3 = mem64[pchk + PCHK_FILE]
                    invoke expr.make_int
                    t0 = mem64[pchk + PCHK_SLOT]
                    mem64[t0] = r0
                end
                goto .vpc_next
            elseif t0 == PCHK_K_SHIFT then
                if hi ~= 0 then
                    goto .vpc_err_sh
                end
                if lo == 0 then
                    goto .vpc_err_sh
                end
                t0 = mem64[pchk + PCHK_AUX1]
                if t0 ~= 0 then
                    t1 = 31
                else
                    t1 = 63
                end
                if lo >u t1 then
                    goto .vpc_err_sh
                end
                goto .vpc_next
            elseif t0 == PCHK_K_SMEM then
                if hi ~= 0 then
                    goto .vpc_err_spill
                end
                if lo <s 0 then
                    goto .vpc_err_spill
                end
                t0 = mem64[pchk + PCHK_AUX1]
                t1 = mem64[pchk + PCHK_AUX2]
                if lo >u t1 then
                    goto .vpc_err_spill
                end
                t0 += lo
                if t0 >u t1 then
                    goto .vpc_err_spill
                end
                a0 = lo
                a1 = hi
                a2 = mem64[pchk + PCHK_AUX1]
                invoke ext_a64_mem_disp_ok
                if r0 == 0 then
                    goto .vpc_err_mdisp
                end
                goto .vpc_next
            elseif t0 == PCHK_K_MDISP then
                a0 = lo
                a1 = hi
                a2 = mem64[pchk + PCHK_AUX1]
                invoke ext_a64_mem_disp_ok
                if r0 == 0 then
                    goto .vpc_err_mdisp
                end
                goto .vpc_next
            else
                if hi ~= 0 then
                    goto .vpc_err_astk
                end
                if lo <s 0 then
                    goto .vpc_err_astk
                end
                t1 = mem64[pchk + PCHK_AUX2]
                if lo >=u t1 then
                    goto .vpc_err_astk
                end
                // Cross-arch invariant: AArch64 add Xd, sp, #imm12 (unshifted or <<12)
                if lo >u 4095 then
                    t0 = lo
                    t0 &= 0xFFF
                    if t0 ~= 0 then
                        goto .vpc_err_astk_rng
                    end
                    t0 = lo
                    t0 >>= 12
                    if t0 >u 4095 then
                        goto .vpc_err_astk_rng
                    end
                end
                goto .vpc_next
            end

        .vpc_err_rng:
            addr.near @a2, ext_m_imm_rng
            goto .vpc_emit_err
        .vpc_err_sh:
            addr.near @a2, ext_m_port_sh
            goto .vpc_emit_err
        .vpc_err_spill:
            addr.near @a2, ext_m_port_spill
            goto .vpc_emit_err
        .vpc_err_mdisp:
            addr.near @a2, ext_m_mdisp_rng
            goto .vpc_emit_err
        .vpc_err_astk_rng:
            addr.near @a2, ext_m_astk_rng
            goto .vpc_emit_err
        .vpc_err_astk:
            addr.near @a2, ext_m_as_oob
        .vpc_emit_err:
            a0 = mem64[pchk + PCHK_FILE]
            a1 = mem64[pchk + PCHK_LINE]
            invoke sys.diag_err
        .vpc_next:
            i += 1
            goto .vpc_loop
        .vpc_ret:
        end
        ret
    end

// ext_phys_reg_name(x0=reg_num, x1=is_32) -> x0=cstr
ext_phys_reg_name:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        a2 = mem64[state + kyogre.ST_ARCH]
        if a2 ~= kyogre.ARCH_AARCH64 then
            if a1 ~= 0 then
                addr.near @a3, ext_x64_r32_tbl
            else
                addr.near @a3, ext_x64_r64_tbl
            end
            a0 &= 15
            r0 = mem64[a3 + a0 * 8]
        else
            if a1 ~= 0 then
                addr.near @a3, ext_a64_w_tbl
            else
                addr.near @a3, ext_a64_x_tbl
            end
            if a0 >u 30 then
                a0 = 0
            end
            r0 = mem64[a3 + a0 * 8]
        end
        ret
    end

// ext_resolve_at_line(a0=ctx, a1=out_buf, a2=max_toks, a3=line) -> r0=out_ntoks or -1 on error
// Token-level resolution of `@name` / `@name:32` into native register operand tokens with source line provenance.
// When `ctx + EC_AT_ABI` is nonzero (counterpart portable ABI), resolves against that ABI's register names.
ext_resolve_at_line:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
        let ctx @ abi.s0, out_buf @ abi.s1, max_m1 @ abi.s2, line @ abi.s3, cnt @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(at_line: u64, tmp: u64), align 16
            ctx = a0
            out_buf = a1
            max_m1 = a2
            max_m1 -= 1
            line = a3
            cnt = 0

        .ral_lp:
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .ral_done
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_EOF then
                goto .ral_done
            end
            if t0 == kyogre.TOK_NEWLINE then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                goto .ral_done
            end
            if cnt >=s max_m1 then
                goto .ral_err_at
            end
            if t0 == kyogre.TOK_AT then
                if cnt == 0 then
                    a0 = ctx
                    a1 = line
                    addr.near @a2, ext_m_at_op
                    invoke ext_err
                    goto .ral_fail
                end
                t0 = mem64[r0 + kyogre.TK_LINE]
                mem64[stack + frame.at_line] = t0
                a0 = ctx
                a1 = 1
                invoke ext_adv

                a0 = ctx
                invoke ext_cur_tok
                if r0 == 0 then
                    goto .ral_err_at
                end
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 ~= kyogre.TOK_IDENT then
                    goto .ral_err_at
                end
                a1 = mem64[r0 + kyogre.TK_TEXT]
                mem64[stack + frame.tmp] = a1
                a0 = ctx
                invoke ext_find_alias
                if r0 <s 0 then
                    a0 = ctx
                    a1 = mem64[stack + frame.tmp]
                    a2 = mem64[stack + frame.at_line]
                    invoke ext_check_unmapped_pin
                    if r0 == 0 then
                        a0 = ctx
                        a1 = mem64[stack + frame.at_line]
                        addr.near @a2, ext_m_unk_alias
                        invoke ext_err
                    end
                    goto .ral_fail
                end
                t0 = mem64[ctx + EC_AT_ABI]
                if t0 ~= 0 then
                    mem64[stack + frame.tmp] = r1
                else
                    mem64[stack + frame.tmp] = r0
                end
                a0 = ctx
                a1 = 1
                invoke ext_adv

                // Optional `:32`
                a0 = ctx
                invoke ext_cur_tok
                if r0 ~= 0 then
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 == kyogre.TOK_COLON then
                        a0 = ctx
                        a1 = 1
                        invoke ext_adv
                        a0 = ctx
                        invoke ext_cur_tok
                        if r0 == 0 then
                            goto .ral_err_at
                        end
                        t0 = mem64[r0 + kyogre.TK_KIND]
                        if t0 ~= kyogre.TOK_INT then
                            goto .ral_err_at
                        end
                        t0 = mem64[r0 + kyogre.TK_HI]
                        if t0 ~= 0 then
                            goto .ral_err_at
                        end
                        t0 = mem64[r0 + kyogre.TK_LO]
                        if t0 ~= 32 then
                            goto .ral_err_at
                        end
                        a0 = ctx
                        a1 = 1
                        invoke ext_adv
                        a1 = 1
                        goto .ral_emit_reg
                    end
                end
                a1 = 0
            .ral_emit_reg:
                a0 = mem64[stack + frame.tmp]
                t0 = mem64[ctx + EC_AT_ABI]
                if t0 ~= 0 then
                    if t0 == kyogre.ABI_AAPCS64 then
                        goto .ral_a64
                    elseif t0 == kyogre.ABI_DARWIN_A64 then
                    .ral_a64:
                        if a1 ~= 0 then
                            addr.near @a3, ext_a64_w_tbl
                        else
                            addr.near @a3, ext_a64_x_tbl
                        end
                        if a0 >u 30 then
                            a0 = 0
                        end
                        r0 = mem64[a3 + a0 * 8]
                    else
                        if a1 ~= 0 then
                            addr.near @a3, ext_x64_r32_tbl
                        else
                            addr.near @a3, ext_x64_r64_tbl
                        end
                        a0 &= 15
                        r0 = mem64[a3 + a0 * 8]
                    end
                else
                    invoke ext_phys_reg_name
                end
                t0 = cnt
                t1 = kyogre.TK_SIZE
                t0 *= t1
                t0 += out_buf
                t1 = kyogre.TOK_IDENT
                mem64[t0 + kyogre.TK_KIND] = t1
                t1 = mem64[stack + frame.at_line]
                mem64[t0 + kyogre.TK_LINE] = t1
                mem64[t0 + kyogre.TK_TEXT] = r0
                t1 = 0
                mem64[t0 + kyogre.TK_LO] = t1
                mem64[t0 + kyogre.TK_HI] = t1
                cnt += 1
                goto .ral_lp
            end

            // Copy Token verbatim (5 u64s = 40 bytes)
            t0 = cnt
            t1 = kyogre.TK_SIZE
            t0 *= t1
            t0 += out_buf
            t1 = mem64[r0 + kyogre.TK_KIND]
            mem64[t0 + kyogre.TK_KIND] = t1
            t1 = mem64[r0 + kyogre.TK_LINE]
            mem64[t0 + kyogre.TK_LINE] = t1
            t1 = mem64[r0 + kyogre.TK_TEXT]
            mem64[t0 + kyogre.TK_TEXT] = t1
            t1 = mem64[r0 + kyogre.TK_LO]
            mem64[t0 + kyogre.TK_LO] = t1
            t1 = mem64[r0 + kyogre.TK_HI]
            mem64[t0 + kyogre.TK_HI] = t1
            cnt += 1
            a0 = ctx
            a1 = 1
            invoke ext_adv
            goto .ral_lp

        .ral_done:
            t0 = cnt
            t1 = kyogre.TK_SIZE
            t0 *= t1
            t0 += out_buf
            t1 = kyogre.TOK_NEWLINE
            mem64[t0 + kyogre.TK_KIND] = t1
            mem64[t0 + kyogre.TK_LINE] = line
            t1 = 0
            mem64[t0 + kyogre.TK_TEXT] = t1
            mem64[t0 + kyogre.TK_LO] = t1
            mem64[t0 + kyogre.TK_HI] = t1
            r0 = cnt
            r0 += 1
            goto .ral_ret

        .ral_err_at:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_at
            invoke ext_err
        .ral_fail:
            a0 = ctx
            invoke ext_skip_eol
            r0 = -1
        .ral_ret:
        end
        ret
    end

// ext_emit_ret(a0=ctx, a1=line)
// Emits native `ret` keeping SN_SUGAR = 1 so --expand prints it.
ext_emit_ret:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            ctx = a0
            line = a1
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                addr.near @a1, ext_kw_ret
                a2 = 0
                a3 = line
                invoke ext_alloc_x86
            else
                addr.near @a1, ext_kw_ret
                a2 = 0
                a3 = line
                invoke ext_alloc_a64
            end
            a1 = r0
            a0 = ctx
            a2 = line
            invoke ext_emit_stmt
        end
        ret
    end

// ext_parse_port_movi(a0=ctx, a1=line)
// Handles `movi @alias, expr` inside a portable block.
ext_parse_port_movi:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, lbuf @ abi.s2, lntoks @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ma: u64[7], lpos: u64), align 16
            ctx = a0
            line = a1
            t0 = 0
            mem64[ctx + EC_LAST_AT] = t0
            a0 = ctx
            a1 = 2
            invoke ext_peek_tok
            if r0 ~= 0 then
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_IDENT then
                    t0 = mem64[r0 + kyogre.TK_TEXT]
                    mem64[ctx + EC_LAST_AT] = t0
                end
            end
            a0 = 64 * kyogre.TK_SIZE
            invoke sys.alloc
            lbuf = r0
            a0 = ctx
            a1 = lbuf
            a2 = 64
            a3 = line
            invoke ext_resolve_at_line
            if r0 <s 0 then
                goto .pm_ret
            end
            lntoks = r0
            t0 = mem64[ctx + EC_LAST_AT]
            if t0 ~= 0 then
                a0 = ctx
                a1 = t0
                a2 = line
                invoke ext_al_write
            end
            t0 = 0
            mem64[stack + frame.lpos] = t0
            addr_stack @a0, frame.ma
            mem64[a0 + frames.MA_TOKS] = lbuf
            mem64[a0 + frames.MA_NTOKS] = lntoks
            addr_stack @t0, frame.lpos
            mem64[a0 + frames.MA_POS_PTR] = t0
            t0 = mem64[ctx + EC_FILE]
            mem64[a0 + frames.MA_FILE] = t0
            t0 = mem64[ctx + EC_MOD]
            mem64[a0 + frames.MA_MOD] = t0
            t0 = mem64[ctx + EC_SCOPE_PTR]
            t0 = mem64[t0]
            mem64[a0 + frames.MA_SCOPE] = t0
            t0 = mem64[ctx + EC_BITS]
            mem64[a0 + frames.MA_BITS] = t0
            invoke frames.try_expand_mech_insn
            if r0 == 0 then
                a0 = ctx
                a1 = line
                addr.near @a2, ext_m_port_raw
                invoke ext_err
            end
        .pm_ret:
        end
        ret
    end

// ext_eval_native_arm_mask(a0=ctx, a1=is_abi, a2=line) -> r0=bitmask over portable profiles
ext_eval_native_arm_mask:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let ctx @ abi.s0, is_abi @ abi.s1, line @ abi.s2, txt @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = a0
            is_abi = a1
            line = a2
            invoke ext_cur_tok
            if r0 == 0 then
                goto .bad_cond
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .bad_cond
            end
            txt = mem64[r0 + kyogre.TK_TEXT]
            a0 = ctx
            a1 = 1
            invoke ext_adv
            if is_abi == 0 then
                a0 = txt
                addr.near @a1, ext_kw_x86
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    r0 = 1 << kyogre.ABI_SYSV_X64
                    goto .done
                end
                a0 = txt
                addr.near @a1, ext_kw_x86_64
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    r0 = 1 << kyogre.ABI_SYSV_X64
                    goto .done
                end
                a0 = txt
                addr.near @a1, ext_kw_amd64
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    r0 = 1 << kyogre.ABI_SYSV_X64
                    goto .done
                end
                a0 = txt
                addr.near @a1, ext_kw_aarch64
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    t0 = mem64[state + kyogre.ST_ABI]
                    if t0 == kyogre.ABI_DARWIN_A64 then
                        r0 = 1 << kyogre.ABI_DARWIN_A64
                    else
                        r0 = 1 << kyogre.ABI_AAPCS64
                    end
                    goto .done
                end
                a0 = txt
                addr.near @a1, ext_kw_arm64
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    t0 = mem64[state + kyogre.ST_ABI]
                    if t0 == kyogre.ABI_DARWIN_A64 then
                        r0 = 1 << kyogre.ABI_DARWIN_A64
                    else
                        r0 = 1 << kyogre.ABI_AAPCS64
                    end
                    goto .done
                end
                a0 = txt
                addr.near @a1, ext_kw_x86_16
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    r0 = 0
                    goto .done
                end
                a0 = txt
                addr.near @a1, ext_kw_x86_32
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    r0 = 0
                    goto .done
                end
                goto .bad_cond
            else
                a0 = txt
                invoke kyogre.lookup_abi_tag
                if r0 <s 0 then
                    goto .bad_cond
                end
                if r0 == 0 then
                    r0 = 0
                    goto .done
                end
                if r0 <=s 6 then
                    t1 = r0
                    r0 = 0
                    if t1 == kyogre.ABI_AAPCS64 then
                        r0 = 1 << kyogre.ABI_AAPCS64
                    elseif t1 == kyogre.ABI_DARWIN_A64 then
                        r0 = 1 << kyogre.ABI_DARWIN_A64
                    elseif t1 == kyogre.ABI_SYSV_X64 then
                        r0 = 1 << kyogre.ABI_SYSV_X64
                    end
                    t0 = mem64[state + kyogre.ST_ABI]
                    if t0 == kyogre.ABI_DARWIN_A64 then
                        t1 = (1 << kyogre.ABI_DARWIN_A64) | (1 << kyogre.ABI_SYSV_X64)
                    else
                        t1 = EXT_PORT_MASK
                    end
                    r0 &= t1
                    goto .done
                end
                t0 = r0
                t0 -= 10
                addr.near @a1, .enam_fam
                r0:32 = mem8[a1 + t0]
                t0 = mem64[state + kyogre.ST_ABI]
                if t0 == kyogre.ABI_DARWIN_A64 then
                    t1 = (1 << kyogre.ABI_DARWIN_A64) | (1 << kyogre.ABI_SYSV_X64)
                else
                    t1 = EXT_PORT_MASK
                end
                r0 &= t1
                goto .done
            end
        .bad_cond:
            a0 = ctx
            a1 = line
            if is_abi == 0 then
                addr.near @a2, ext_m_bad_arch_c
            else
                addr.near @a2, ext_m_bad_abi_c
            end
            invoke ext_err
            r0 = 0
        .done:
        end
        ret
    end
.enam_fam:
    byte (1<<1)|(1<<3), (1<<2)|(1<<4), (1<<5)|(1<<6), (1<<1)|(1<<3)|(1<<5)|(1<<6), (1<<2)|(1<<4)
align 4

// ext_dry_run_native_line(a0=ctx, a1=target_abi, a2=line)
// Validates @alias resolution and native ISA operand syntax for a live counterpart native arm without emitting.
ext_dry_run_native_line:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, tabi @ abi.s1, line @ abi.s2, lbuf @ abi.s3, lntoks @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lpos: u64, saved_at: u64), align 16
            ctx = a0
            tabi = a1
            line = a2
            t0 = mem64[ctx + EC_AT_ABI]
            mem64[stack + frame.saved_at] = t0
            mem64[ctx + EC_AT_ABI] = tabi

            a0 = 64 * kyogre.TK_SIZE
            invoke sys.alloc
            lbuf = r0
            a0 = ctx
            a1 = lbuf
            a2 = 64
            a3 = line
            invoke ext_resolve_at_line
            t0 = mem64[stack + frame.saved_at]
            mem64[ctx + EC_AT_ABI] = t0
            if r0 <=s 0 then
                goto .dr_ret
            end
            lntoks = r0
            t0 = mem64[lbuf + kyogre.TK_KIND]
            if t0 == kyogre.TOK_IDENT then
                a0 = mem64[lbuf + kyogre.TK_TEXT]
                invoke ext_is_mech_kw
                if r0 ~= 0 then
                    goto .dr_ret
                end
            end
            t0 = 0
            mem64[stack + frame.lpos] = t0
            if tabi == kyogre.ABI_AAPCS64 then
                goto .dr_a64
            elseif tabi == kyogre.ABI_DARWIN_A64 then
            .dr_a64:
                a0 = lbuf
                a1 = lntoks
                addr_stack @a2, frame.lpos
                a3 = mem64[ctx + EC_FILE]
                invoke a64_enc.parse_insn
            else
                a0 = lbuf
                a1 = lntoks
                addr_stack @a2, frame.lpos
                a3 = mem64[ctx + EC_FILE]
                a4 = 64
                invoke x86_enc.parse_insn
            end
            if r0 ~= 0 then
                a0 = lbuf
                a1 = lntoks
                addr_stack @a2, frame.lpos
                a3 = mem64[ctx + EC_FILE]
                invoke core.expect_eol
            end
        .dr_ret:
        end
        ret
    end

// ext_parse_native_arm(a0=ctx, a1=is_abi, a2=line, a3=avail_mask)
// Parses `if_arch`/`if_abi` ... `elseif_arch`/`elseif_abi` ... `else` ... `end` inside portable blocks.
// Enforces exhaustiveness over `avail_mask` and dry-run validates live counterpart native arms.
ext_parse_native_arm:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, avail @ abi.s2, covered @ abi.s3, cur_mask @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dula: u64[7], ma: u64[7], prev_nat: u64, is_abi: u64, seen_else: u64, act_bit: u64, other_abi: u64, emit_act: u64, chk_oth: u64, line_pos: u64, tok_p: u64, kw_txt: u64, kw_line: u64, lbuf: u64, lntoks: u64, lpos: u64, depth: u64, next_eol: u64), align 16
            ctx = a0
            mem64[stack + frame.is_abi] = a1
            line = a2
            avail = a3
            t0 = 0
            mem64[stack + frame.seen_else] = t0

            // Precompute active_bit and counterpart portable ABI
            t0 = mem64[state + kyogre.ST_ABI]
            if t0 == kyogre.ABI_AAPCS64 then
                t1 = 1 << kyogre.ABI_AAPCS64
                a0 = kyogre.ABI_SYSV_X64
            elseif t0 == kyogre.ABI_DARWIN_A64 then
                t1 = 1 << kyogre.ABI_DARWIN_A64
                a0 = kyogre.ABI_SYSV_X64
            else
                t1 = 1 << kyogre.ABI_SYSV_X64
                a0 = kyogre.ABI_AAPCS64
            end
            mem64[stack + frame.act_bit] = t1
            mem64[stack + frame.other_abi] = a0

            // Consume `if_arch` / `if_abi` and evaluate initial mask
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            a1 = mem64[stack + frame.is_abi]
            a2 = line
            invoke ext_eval_native_arm_mask
            cur_mask = r0
            cur_mask &= avail
            covered = cur_mask
            a0 = ctx
            invoke ext_expect_eol

        .na_arm_loop:
            if cur_mask == 0 then
                goto .na_skip_arm
            end

            // Compute emit_act and chk_oth for this live arm
            t0 = cur_mask
            t1 = mem64[stack + frame.act_bit]
            t0 &= t1
            mem64[stack + frame.emit_act] = t0
            t1 = ~t1
            t0 = cur_mask
            t0 &= t1
            mem64[stack + frame.chk_oth] = t0

            // ---- Live native arm (active and/or counterpart portable target) ----
            t0 = mem64[ctx + EC_NATIVE]
            mem64[stack + frame.prev_nat] = t0
            t0 = 1
            mem64[ctx + EC_NATIVE] = t0

        .na_act_lp:
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .na_act_eof
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_EOF then
                goto .na_act_eof
            end
            if t0 == kyogre.TOK_NEWLINE then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                goto .na_act_lp
            end

        .na_act_lbls:
            a0 = ctx
            invoke ext_cur_tok
            mem64[stack + frame.tok_p] = r0
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_IDENT then
                goto .na_lbl_pk
            end
            if t0 ~= kyogre.TOK_DOT_IDENT then
                goto .na_act_stmt
            end
        .na_lbl_pk:
            a0 = ctx
            a1 = 1
            invoke ext_peek_tok
            if r0 == 0 then
                goto .na_act_stmt
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_COLON then
                goto .na_act_stmt
            end
            a0 = ctx
            a1 = 2
            invoke ext_adv
            t0 = mem64[stack + frame.emit_act]
            if t0 == 0 then
                goto .na_act_lbls
            end
            a1 = mem64[stack + frame.tok_p]
            addr_stack @a0, frame.dula
            t0 = mem64[a1 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_DOT_IDENT then
                t1 = 1
            else
                t1 = 0
            end
            mem64[a0 + core.DULA_IS_LOCAL] = t1
            t0 = mem64[a1 + kyogre.TK_TEXT]
            mem64[a0 + core.DULA_NAME] = t0
            t0 = mem64[ctx + EC_MOD]
            mem64[a0 + core.DULA_MOD] = t0
            t0 = mem64[ctx + EC_SCOPE_PTR]
            mem64[a0 + core.DULA_SCOPE_PTR] = t0
            t0 = mem64[ctx + EC_BITS]
            mem64[a0 + core.DULA_BITS] = t0
            t0 = mem64[ctx + EC_FILE]
            mem64[a0 + core.DULA_FILE] = t0
            t0 = mem64[a1 + kyogre.TK_LINE]
            mem64[a0 + core.DULA_LINE] = t0
            invoke core.define_user_label
            goto .na_act_lbls

        .na_act_stmt:
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .na_act_eof
            end
            mem64[stack + frame.tok_p] = r0
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_EOF then
                goto .na_act_eof
            end
            if t0 == kyogre.TOK_NEWLINE then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                goto .na_act_lp
            end
            if t0 ~= kyogre.TOK_IDENT then
                a1 = mem64[r0 + kyogre.TK_LINE]
                a0 = ctx
                addr.near @a2, ext_m_bad_st
                invoke ext_err
                a0 = ctx
                invoke ext_skip_eol
                goto .na_act_lp
            end
            t0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.kw_txt] = t0
            t0 = mem64[r0 + kyogre.TK_LINE]
            mem64[stack + frame.kw_line] = t0

            // Check arm terminators: end, else, elseif_arch, elseif_abi
            a0 = mem64[stack + frame.kw_txt]
            addr.near @a1, ext_kw_end
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[stack + frame.prev_nat]
                mem64[ctx + EC_NATIVE] = t0
                goto .na_on_end
            end
            a0 = mem64[stack + frame.kw_txt]
            addr.near @a1, ext_kw_else
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[stack + frame.prev_nat]
                mem64[ctx + EC_NATIVE] = t0
                goto .na_on_else
            end
            a0 = mem64[stack + frame.kw_txt]
            addr.near @a1, ext_kw_eif_arch
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = mem64[stack + frame.prev_nat]
                mem64[ctx + EC_NATIVE] = t0
                t0 = 0
                mem64[stack + frame.is_abi] = t0
                goto .na_on_eif
            end
            a0 = mem64[stack + frame.kw_txt]
            addr.near @a1, ext_kw_eif_abi
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = mem64[stack + frame.prev_nat]
                mem64[ctx + EC_NATIVE] = t0
                t0 = 1
                mem64[stack + frame.is_abi] = t0
                goto .na_on_eif
            end

            // Nested if_arch / if_abi inside native arm (narrows avail_mask to cur_mask)
            a0 = mem64[stack + frame.kw_txt]
            addr.near @a1, ext_kw_if_arch
            invoke sys.strcaseeq
            if r0 ~= 0 then
                a0 = ctx
                a1 = 0
                a2 = mem64[stack + frame.kw_line]
                a3 = cur_mask
                invoke ext_parse_native_arm
                goto .na_act_lp
            end
            a0 = mem64[stack + frame.kw_txt]
            addr.near @a1, ext_kw_if_abi
            invoke sys.strcaseeq
            if r0 ~= 0 then
                a0 = ctx
                a1 = 1
                a2 = mem64[stack + frame.kw_line]
                a3 = cur_mask
                invoke ext_parse_native_arm
                goto .na_act_lp
            end

            // Reject directives inside native arm
            a0 = mem64[stack + frame.kw_txt]
            invoke core.is_directive
            if r0 ~= 0 then
                a0 = ctx
                a1 = mem64[stack + frame.kw_line]
                addr.near @a2, ext_m_dir
                invoke ext_err
                a0 = ctx
                invoke ext_skip_eol
                goto .na_act_lp
            end

            // Counterpart-only live arm: dry-run validate @alias and native ISA syntax
            t0 = mem64[stack + frame.emit_act]
            if t0 == 0 then
                a0 = ctx
                a1 = mem64[stack + frame.other_abi]
                a2 = mem64[stack + frame.kw_line]
                invoke ext_dry_run_native_line
                goto .na_act_lp
            end

            // Active native instruction with token-level @name / @name:32 resolution
            t0 = mem64[ctx + EC_POS_PTR]
            t1 = mem64[t0]
            mem64[stack + frame.line_pos] = t1
            a0 = 64 * kyogre.TK_SIZE
            invoke sys.alloc
            mem64[stack + frame.lbuf] = r0
            a1 = r0
            a0 = ctx
            a2 = 64
            a3 = mem64[stack + frame.kw_line]
            invoke ext_resolve_at_line
            if r0 <s 0 then
                goto .na_act_lp
            end
            mem64[stack + frame.lntoks] = r0

            // Try mechanical expansions (movi/addr/ldsym) first
            t0 = 0
            mem64[stack + frame.lpos] = t0
            addr_stack @a0, frame.ma
            t0 = mem64[stack + frame.lbuf]
            mem64[a0 + frames.MA_TOKS] = t0
            t0 = mem64[stack + frame.lntoks]
            mem64[a0 + frames.MA_NTOKS] = t0
            addr_stack @t0, frame.lpos
            mem64[a0 + frames.MA_POS_PTR] = t0
            t0 = mem64[ctx + EC_FILE]
            mem64[a0 + frames.MA_FILE] = t0
            t0 = mem64[ctx + EC_MOD]
            mem64[a0 + frames.MA_MOD] = t0
            t0 = mem64[ctx + EC_SCOPE_PTR]
            t0 = mem64[t0]
            mem64[a0 + frames.MA_SCOPE] = t0
            t0 = mem64[ctx + EC_BITS]
            mem64[a0 + frames.MA_BITS] = t0
            invoke frames.try_expand_mech_insn
            if r0 ~= 0 then
                goto .na_after_emit
            end

            // Parse native x86-64 or AArch64 instruction
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                a0 = mem64[stack + frame.lbuf]
                a1 = mem64[stack + frame.lntoks]
                addr_stack @a2, frame.lpos
                a3 = mem64[ctx + EC_FILE]
                a4 = mem64[ctx + EC_BITS]
                invoke x86_enc.parse_insn
            else
                a0 = mem64[stack + frame.lbuf]
                a1 = mem64[stack + frame.lntoks]
                addr_stack @a2, frame.lpos
                a3 = mem64[ctx + EC_FILE]
                invoke a64_enc.parse_insn
            end
            if r0 == 0 then
                goto .na_after_emit
            end
            mem64[stack + frame.tok_p] = r0
            a0 = mem64[stack + frame.lbuf]
            a1 = mem64[stack + frame.lntoks]
            addr_stack @a2, frame.lpos
            a3 = mem64[ctx + EC_FILE]
            invoke core.expect_eol
            // Emit with SN_SUGAR = 3 (native-arm inside portable block: shown in --expand, checked by pin-clobber)
            a0 = ctx
            a1 = mem64[stack + frame.tok_p]
            a2 = mem64[stack + frame.kw_line]
            invoke ext_emit_stmt
            invoke core.cur_stmt_count
            if r0 >s 0 then
                a0 := r0
                a0 -= 1
                invoke core.cur_stmt_ptr
                t0 = 3
                mem64[r0 + kyogre.SN_SUGAR] = t0
            end
        .na_after_emit:
            t0 = mem64[stack + frame.chk_oth]
            if t0 ~= 0 then
                t0 = mem64[ctx + EC_POS_PTR]
                t1 = mem64[t0]
                mem64[stack + frame.lpos] = t1
                t1 = mem64[stack + frame.line_pos]
                mem64[t0] = t1
                a0 = ctx
                a1 = mem64[stack + frame.other_abi]
                a2 = mem64[stack + frame.kw_line]
                invoke ext_dry_run_native_line
                t0 = mem64[ctx + EC_POS_PTR]
                t1 = mem64[stack + frame.lpos]
                mem64[t0] = t1
            end
            goto .na_act_lp

        .na_act_eof:
            t0 = mem64[stack + frame.prev_nat]
            mem64[ctx + EC_NATIVE] = t0
            goto .na_eof

            // ---- Dead native arm (no portable profile can reach: skip without validating) ----
        .na_skip_arm:
            t0 = 0
            mem64[stack + frame.depth] = t0
        .na_sk_lp:
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .na_eof
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_EOF then
                goto .na_eof
            end
            if t0 == kyogre.TOK_NEWLINE then
                a0 = ctx
                a1 = 1
                invoke ext_adv
                goto .na_sk_lp
            end
            if t0 ~= kyogre.TOK_IDENT then
                goto .na_sk_line
            end
            t0 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.kw_txt] = t0
            t0 = mem64[r0 + kyogre.TK_LINE]
            mem64[stack + frame.kw_line] = t0

            a0 = ctx
            a1 = 1
            invoke ext_peek_tok
            a0 := r0
            invoke ext_is_eol
            mem64[stack + frame.next_eol] = r0

            t0 = mem64[stack + frame.depth]
            if t0 == 0 then
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.kw_txt]
                    addr.near @a1, ext_kw_end
                    invoke sys.streq
                    if r0 ~= 0 then
                        goto .na_on_end
                    end
                    a0 = mem64[stack + frame.kw_txt]
                    addr.near @a1, ext_kw_else
                    invoke sys.streq
                    if r0 ~= 0 then
                        goto .na_on_else
                    end
                end
                a0 = mem64[stack + frame.kw_txt]
                addr.near @a1, ext_kw_eif_arch
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    t0 = 0
                    mem64[stack + frame.is_abi] = t0
                    goto .na_on_eif
                end
                a0 = mem64[stack + frame.kw_txt]
                addr.near @a1, ext_kw_eif_abi
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    t0 = 1
                    mem64[stack + frame.is_abi] = t0
                    goto .na_on_eif
                end
            else
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.kw_txt]
                    addr.near @a1, ext_kw_end
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = mem64[stack + frame.depth]
                        t0 -= 1
                        mem64[stack + frame.depth] = t0
                        goto .na_sk_line
                    end
                end
            end

            a0 = mem64[stack + frame.kw_txt]
            addr.near @a1, ext_kw_if_arch
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .na_sk_inc
            end
            a0 = mem64[stack + frame.kw_txt]
            addr.near @a1, ext_kw_if_abi
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .na_sk_inc
            end
            a0 = mem64[stack + frame.kw_txt]
            a1 = mem64[stack + frame.next_eol]
            invoke core_decl.is_end_closed_opener
            if r0 ~= 0 then
            .na_sk_inc:
                t0 = mem64[stack + frame.depth]
                t0 += 1
                mem64[stack + frame.depth] = t0
            end
        .na_sk_line:
            a0 = ctx
            invoke ext_skip_eol
            goto .na_sk_lp

            // ---- Arm transitions ----
        .na_on_eif:
            t0 = mem64[stack + frame.seen_else]
            if t0 ~= 0 then
                a0 = ctx
                a1 = mem64[stack + frame.kw_line]
                addr.near @a2, ext_m_na_eif
                invoke ext_err
                a0 = ctx
                invoke ext_skip_eol
                goto .na_arm_loop
            end
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            a1 = mem64[stack + frame.is_abi]
            a2 = mem64[stack + frame.kw_line]
            invoke ext_eval_native_arm_mask
            cur_mask = r0
            cur_mask &= avail
            t0 = covered
            t0 = ~t0
            cur_mask &= t0
            covered |= cur_mask
            a0 = ctx
            invoke ext_expect_eol
            goto .na_arm_loop

        .na_on_else:
            t0 = mem64[stack + frame.seen_else]
            if t0 ~= 0 then
                a0 = ctx
                a1 = mem64[stack + frame.kw_line]
                addr.near @a2, ext_m_na_else
                invoke ext_err
                a0 = ctx
                invoke ext_skip_eol
                goto .na_arm_loop
            end
            t0 = 1
            mem64[stack + frame.seen_else] = t0
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            invoke ext_expect_eol
            t0 = covered
            t0 = ~t0
            cur_mask = avail
            cur_mask &= t0
            covered |= cur_mask
            goto .na_arm_loop

        .na_on_end:
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            invoke ext_expect_eol
            // Exhaustiveness invariant: every profile in avail must be covered
            t0 = covered
            t0 = ~t0
            t0 &= avail
            if t0 ~= 0 then
                a0 = ctx
                a1 = line
                t1 = (1 << kyogre.ABI_AAPCS64) | (1 << kyogre.ABI_DARWIN_A64)
                t0 &= t1
                if t0 ~= 0 then
                    addr.near @a2, ext_m_na_nonex_a64
                else
                    addr.near @a2, ext_m_na_nonex_x64
                end
                invoke ext_err
            end
            goto .na_ret

        .na_eof:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_eof
            invoke ext_err
        .na_ret:
        end
        ret
    end

// ext_parse_port_frame(a0=ctx, a1=line)
// Parses `frame [save ...] [locals(...)] [outargs ...] [align 16] ... end` inside `do portable`.
// Reuses existing `frames.parse_open_portable` / `frames.emit_epilogue` recipes.
ext_parse_port_frame:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, fr @ abi.s2, stop_r @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(poa: u64[11]), align 16
            ctx = a0
            line = a1

            t0 = mem64[ctx + EC_FRAME]
            if t0 ~= 0 then
                goto .pf_nest
            end
            t0 = mem64[state + kyogre.ST_ACT_FRAME]
            if t0 ~= 0 then
                goto .pf_nest
            end

            a1 = 1
            invoke ext_adv

            a0 = frames.FR_SIZE
            invoke sys.alloc
            fr = r0

            addr_stack @a0, frame.poa
            t0 = mem64[ctx + EC_MOD]
            mem64[a0 + frames.POA_MOD] = t0
            t0 = mem64[ctx + EC_SCOPE_PTR]
            t0 = mem64[t0]
            mem64[a0 + frames.POA_SCOPE] = t0
            t0 = mem64[ctx + EC_BITS]
            mem64[a0 + frames.POA_BITS] = t0
            t0 = mem64[ctx + EC_TOKS]
            mem64[a0 + frames.POA_TOKS] = t0
            t0 = mem64[ctx + EC_NTOKS]
            mem64[a0 + frames.POA_NTOKS] = t0
            t0 = mem64[ctx + EC_POS_PTR]
            mem64[a0 + frames.POA_POS_PTR] = t0
            t0 = mem64[ctx + EC_FILE]
            mem64[a0 + frames.POA_FILE] = t0
            mem64[a0 + frames.POA_KW_LINE] = line
            t0 = 0
            mem64[a0 + frames.POA_COND_DEPTH] = t0
            mem64[a0 + frames.POA_OUT_FR] = fr
            invoke frames.parse_open_portable
            if r0 == 0 then
                goto .pf_ret
            end

            mem64[ctx + EC_FRAME] = fr
            a0 = ctx
            invoke ext_push_scope
            a0 = ctx
            a1 = STOP_END
            invoke ext_parse_block
            stop_r = r0
            a0 = ctx
            invoke ext_pop_scope

            if stop_r == STOP_END then
                a0 = mem64[ctx + EC_MOD]
                a1 = mem64[ctx + EC_SCOPE_PTR]
                a1 = mem64[a1]
                a2 = mem64[ctx + EC_BITS]
                a3 = fr
                a4 = mem64[ctx + EC_FILE]
                a5 = mem64[ctx + EC_END_LINE]
                invoke frames.emit_epilogue
            end
            invoke debug_info.pop_frame_exp
            t0 = 0
            mem64[fr + frames.FR_ACTIVE] = t0
            mem64[state + kyogre.ST_ACT_FRAME] = t0
            mem64[ctx + EC_FRAME] = t0
            goto .pf_ret

        .pf_nest:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_port_fnest
            invoke ext_err
            a0 = ctx
            invoke ext_skip_eol
        .pf_ret:
        end
        ret
    end

// ext_parse_port_at_reg(a0=ctx, a1=line) -> r0=rnum (0..30) or -1 on error
// Parses a 64-bit portable `@alias` operand (rejects physical registers and `:32`).
ext_parse_port_at_reg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, tok @ abi.s2, at_or_reg @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            ctx = a0
            line = a1
            invoke ext_cur_tok
            tok = r0
            if tok == 0 then
                a0 = ctx
                a1 = line
                addr.near @a2, ext_m_exp_at_reg
                invoke ext_err
                r0 = -1
                goto .par_ret
            end
            t0 = mem64[tok + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_AT then
                if t0 == kyogre.TOK_IDENT then
                    a0 = mem64[tok + kyogre.TK_TEXT]
                    invoke ext_is_any_arch_reg
                    if r0 ~= 0 then
                        goto .par_err_phys_tok
                    end
                end
                a0 = ctx
                a1 = mem64[tok + kyogre.TK_LINE]
                addr.near @a2, ext_m_exp_at_reg
                invoke ext_err
                r0 = -1
                goto .par_ret
            end

            at_or_reg = mem64[tok + kyogre.TK_LINE]
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            invoke ext_cur_tok
            tok = r0
            if tok == 0 then
                goto .par_err_bad_at
            end
            t0 = mem64[tok + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .par_err_bad_at
            end
            a0 = ctx
            a1 = mem64[tok + kyogre.TK_TEXT]
            mem64[ctx + EC_LAST_AT] = a1
            invoke ext_find_alias
            if r0 <s 0 then
                a0 = mem64[tok + kyogre.TK_TEXT]
                invoke ext_is_any_arch_reg
                if r0 ~= 0 then
                    goto .par_err_phys_tok
                end
                a0 = ctx
                a1 = at_or_reg
                addr.near @a2, ext_m_unk_alias
                invoke ext_err
                r0 = -1
                goto .par_ret
            end
            at_or_reg = r0
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            invoke ext_cur_tok
            tok = r0
            if tok ~= 0 then
                t0 = mem64[tok + kyogre.TK_KIND]
                if t0 == kyogre.TOK_COLON then
                    a0 = ctx
                    a1 = mem64[tok + kyogre.TK_LINE]
                    addr.near @a2, ext_m_at_64
                    invoke ext_err
                    r0 = -1
                    goto .par_ret
                end
            end
            r0 = at_or_reg
            goto .par_ret

        .par_err_phys_tok:
            a0 = ctx
            a1 = mem64[tok + kyogre.TK_LINE]
            addr.near @a2, ext_m_port_phys
            invoke ext_err
            r0 = -1
            goto .par_ret
        .par_err_bad_at:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_bad_at
            invoke ext_err
            r0 = -1
        .par_ret:
        end
        ret
    end

// ext_parse_port_addr_near(a0=ctx, a1=line, a2=mode)
// mode=0: `addr.near @d, sym`            -> A64 `adr Xd, sym` | x86-64 `lea d, [rel sym]`
// mode=1: `addr @d, sym`                 -> A64 `adrp Xd, sym; add Xd, Xd, lo12(sym)/(sym&0xfff)` | x86-64 `lea d, [rel sym]`
// mode=2: `addr.page` / `addr.far @d, sym` -> same wide ±4 GiB lowering as mode=1
ext_parse_port_addr_near:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, dst @ abi.s2, sym_e @ abi.s3, insn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mode: u64, tmp_e: u64), align 16
            ctx = a0
            line = a1
            mem64[stack + frame.mode] = a2
            if a2 == 1 then
                a1 = 1
            else
                a1 = 3
            end
            invoke ext_adv
            a0 = ctx
            a1 = line
            invoke ext_parse_port_at_reg
            if r0 <s 0 then
                goto .an_fail
            end
            dst = r0
            a0 = ctx
            a1 = mem64[ctx + EC_LAST_AT]
            a2 = line
            invoke ext_al_write
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .an_err_comma
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_COMMA then
                goto .an_err_comma
            end
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .an_err_sym
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_NEWLINE then
                goto .an_err_sym
            end
            if t0 == kyogre.TOK_EOF then
                goto .an_err_sym
            end
            if t0 == kyogre.TOK_IDENT then
                insn = r0
                a0 = mem64[insn + kyogre.TK_TEXT]
                invoke ext_is_any_arch_reg
                if r0 ~= 0 then
                    a0 = ctx
                    a1 = mem64[insn + kyogre.TK_LINE]
                    addr.near @a2, ext_m_port_phys
                    invoke ext_err
                    goto .an_fail
                end
            end
            a0 = mem64[ctx + EC_TOKS]
            a1 = mem64[ctx + EC_NTOKS]
            a2 = mem64[ctx + EC_POS_PTR]
            a3 = mem64[ctx + EC_FILE]
            invoke expr.parse
            if r0 == 0 then
                goto .an_fail
            end
            sym_e = r0
            a0 = ctx
            invoke ext_expect_eol
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                // x86-64: lea d, [rel sym]
                a0 = ctx
                addr.near @a1, ext_mn_lea
                a2 = 2
                a3 = line
                invoke ext_alloc_x86
                insn = r0
                a0 = insn
                a0 += x86_enc.XI_OPS
                a1 = x86_enc.XR_GP64
                a2 = dst
                a3 = line
                invoke ext_xop_reg
                a0 = insn
                a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                t0 = x86_enc.XOP_MEM
                mem64[a0 + x86_enc.XO_KIND] = t0
                mem64[a0 + x86_enc.XO_LINE] = line
                t0 = -1
                mem64[a0 + x86_enc.XO_RCLS] = t0
                t0 = x86_enc.XAM_REL
                mem64[a0 + x86_enc.XO_RNUM] = t0
                t0 = 1
                mem64[a0 + x86_enc.XO_SCALE] = t0
                mem64[a0 + x86_enc.XO_DISP] = sym_e
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            else
                t0 = mem64[stack + frame.mode]
                if t0 == 0 then
                    // AArch64 addr.near: adr Xd, sym (±1 MiB)
                    a0 = ctx
                    addr.near @a1, ext_mn_adr
                    a2 = 2
                    a3 = line
                    invoke ext_alloc_a64
                    insn = r0
                    a0 = insn
                    a0 += a64_enc.AI_OPS
                    a1 = a64_enc.RCLS_X
                    a2 = dst
                    a3 = line
                    invoke ext_aop_reg
                    a0 = insn
                    a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                    a1 = sym_e
                    a2 = line
                    invoke ext_aop_imm
                    a0 = ctx
                    a1 = insn
                    a2 = line
                    invoke ext_emit_stmt
                else
                    // AArch64 wide addr / addr.page / addr.far (±4 GiB, preserves flags):
                    //   1. adrp Xd, sym
                    //   2. add  Xd, Xd, lo12(sym)   [ELF64 obj]  |  add Xd, Xd, ((sym) & 0xfff)  [flat bin]
                    a0 = ctx
                    addr.near @a1, ext_mn_adrp
                    a2 = 2
                    a3 = line
                    invoke ext_alloc_a64
                    insn = r0
                    a0 = insn
                    a0 += a64_enc.AI_OPS
                    a1 = a64_enc.RCLS_X
                    a2 = dst
                    a3 = line
                    invoke ext_aop_reg
                    a0 = insn
                    a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                    a1 = sym_e
                    a2 = line
                    invoke ext_aop_imm
                    a0 = ctx
                    a1 = insn
                    a2 = line
                    invoke ext_emit_stmt

                    t0 = mem64[state + kyogre.ST_OUT_FMT]
                    if t0 == kyogre.FMT_ELF64_OBJ then
                        a0 = kyogre.EXPR_RELOC
                        a1 = line
                        a2 = mem64[ctx + EC_FILE]
                        invoke expr.make_node
                        t0 = kyogre.RELOC_OP_LO12
                        mem64[r0 + kyogre.EX_OP] = t0
                        mem64[r0 + kyogre.EX_A] = sym_e
                        mem64[stack + frame.tmp_e] = r0
                    else
                        a0 = kyogre.EXPR_INT
                        a1 = line
                        a2 = mem64[ctx + EC_FILE]
                        invoke expr.make_node
                        t0 = 0xfff
                        mem64[r0 + kyogre.EX_LO] = t0
                        t0 = 0
                        mem64[r0 + kyogre.EX_HI] = t0
                        mem64[stack + frame.tmp_e] = r0
                        a0 = kyogre.EXPR_BINARY
                        a1 = line
                        a2 = mem64[ctx + EC_FILE]
                        invoke expr.make_node
                        t0 = kyogre.TOK_AMP
                        mem64[r0 + kyogre.EX_OP] = t0
                        mem64[r0 + kyogre.EX_A] = sym_e
                        t0 = mem64[stack + frame.tmp_e]
                        mem64[r0 + kyogre.EX_B] = t0
                        mem64[stack + frame.tmp_e] = r0
                    end

                    a0 = ctx
                    addr.near @a1, ext_mn_add
                    a2 = 3
                    a3 = line
                    invoke ext_alloc_a64
                    insn = r0
                    a0 = insn
                    a0 += a64_enc.AI_OPS
                    a1 = a64_enc.RCLS_X
                    a2 = dst
                    a3 = line
                    invoke ext_aop_reg
                    a0 = insn
                    a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                    a1 = a64_enc.RCLS_X
                    a2 = dst
                    a3 = line
                    invoke ext_aop_reg
                    a0 = insn
                    a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE * 2
                    a1 = mem64[stack + frame.tmp_e]
                    a2 = line
                    invoke ext_aop_imm
                    a0 = ctx
                    a1 = insn
                    a2 = line
                    invoke ext_emit_stmt
                end
            end
            goto .an_ret
        .an_err_comma:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_an_comma
            invoke ext_err
            goto .an_fail
        .an_err_sym:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_an_sym
            invoke ext_err
        .an_fail:
            a0 = ctx
            invoke ext_skip_eol
        .an_ret:
        end
        ret
    end

// ext_parse_port_addr_stack(a0=ctx, a1=line)
// `addr_stack @d, frame.<slot>[+const]` -> A64 `add Xd, sp, off` | x86-64 `lea d, [rsp + off]`
ext_parse_port_addr_stack:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, dst @ abi.s2, off_e @ abi.s3, insn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pca: PortCheckArgs, ma: ExtMemArgs), align 16
            ctx = a0
            line = a1
            a1 = 1
            invoke ext_adv
            t0 = mem64[ctx + EC_FRAME]
            if t0 == 0 then
                a0 = ctx
                a1 = line
                addr.near @a2, ext_m_as_frame
                invoke ext_err
                goto .as_fail
            end
            a0 = ctx
            a1 = line
            invoke ext_parse_port_at_reg
            if r0 <s 0 then
                goto .as_fail
            end
            dst = r0
            a0 = ctx
            a1 = mem64[ctx + EC_LAST_AT]
            a2 = line
            invoke ext_al_write
            a0 = ctx
            invoke ext_cur_tok
            if r0 == 0 then
                goto .as_err_comma
            end
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_COMMA then
                goto .as_err_comma
            end
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = mem64[ctx + EC_TOKS]
            a1 = mem64[ctx + EC_NTOKS]
            a2 = mem64[ctx + EC_POS_PTR]
            a3 = mem64[ctx + EC_FILE]
            invoke expr.parse
            if r0 == 0 then
                goto .as_fail
            end
            off_e = r0
            a0 = ctx
            invoke ext_expect_eol
            t0 = mem64[ctx + EC_FRAME]
            t1 = mem64[t0 + frames.FR_OUTARGS_SZ]
            t0 = mem64[t0 + frames.FR_LOCALS_SZ]
            t1 += t0
            addr_stack @a0, frame.pca
            mem64[a0 + PCA_CTX] = ctx
            t0 = PCHK_K_ASTK
            mem64[a0 + PCA_KIND] = t0
            mem64[a0 + PCA_EXPR] = off_e
            t0 = 0
            mem64[a0 + PCA_SLOT] = t0
            mem64[a0 + PCA_AUX1] = t0
            mem64[a0 + PCA_AUX2] = t1
            mem64[a0 + PCA_LINE] = line
            invoke ext_record_port_check
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                // x86-64: lea d, [rsp + off]
                a0 = ctx
                addr.near @a1, ext_mn_lea
                a2 = 2
                a3 = line
                invoke ext_alloc_x86
                insn = r0
                a0 = insn
                a0 += x86_enc.XI_OPS
                a1 = x86_enc.XR_GP64
                a2 = dst
                a3 = line
                invoke ext_xop_reg
                addr_stack @a1, frame.ma
                mem64[a1 + EMA_CTX] = ctx
                t0 = 0
                mem64[a1 + EMA_WIDTH] = t0
                t0 = 4
                mem64[a1 + EMA_BASE] = t0
                mem64[a1 + EMA_LINE] = line
                mem64[a1 + EMA_OFF_EXPR] = off_e
                t0 = -1
                mem64[a1 + EMA_IDX_REG] = t0
                t0 = 1
                mem64[a1 + EMA_SCALE_SIGN] = t0
                a0 = insn
                a0 += x86_enc.XI_OPS + x86_enc.XO_SIZE
                invoke ext_xop_mem
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            else
                // AArch64: add Xd, sp, off
                a0 = ctx
                addr.near @a1, ext_mn_add
                a2 = 3
                a3 = line
                invoke ext_alloc_a64
                insn = r0
                a0 = insn
                a0 += a64_enc.AI_OPS
                a1 = a64_enc.RCLS_X
                a2 = dst
                a3 = line
                invoke ext_aop_reg
                a0 = insn
                a0 += a64_enc.AI_OPS + a64_enc.AO_SIZE
                a1 = a64_enc.RCLS_SP
                a2 = 31
                a3 = line
                invoke ext_aop_reg
                a0 = insn
                a0 += a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
                a1 = off_e
                a2 = line
                invoke ext_aop_imm
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            end
            goto .as_ret
        .as_err_comma:
            a0 = ctx
            a1 = line
            addr.near @a2, ext_m_as_comma
            invoke ext_err
        .as_fail:
            a0 = ctx
            invoke ext_skip_eol
        .as_ret:
        end
        ret
    end

// ext_parse_port_tail_invoke(a0=ctx, a1=line)
// `tail_invoke label` -> A64 `b label` | x86-64 `jmp label` (only outside `frame`)
ext_parse_port_tail_invoke:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, line @ abi.s1, tgt @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            ctx = a0
            line = a1
            t0 = mem64[ctx + EC_FRAME]
            if t0 ~= 0 then
                a0 = ctx
                a1 = line
                addr.near @a2, ext_m_port_tinv_fr
                invoke ext_err
                goto .ti_fail
            end
            a1 = 1
            invoke ext_adv
            a0 = ctx
            a1 = line
            invoke ext_parse_label_target
            if r0 == 0 then
                goto .ti_fail
            end
            tgt = r0
            a0 = ctx
            invoke ext_expect_eol
            a0 = ctx
            a1 = tgt
            a2 = line
            invoke ext_emit_jump_expr
            t0 = 64
            mem64[ctx + EC_AL_MASK] = t0
            goto .ti_ret
        .ti_fail:
            a0 = ctx
            invoke ext_skip_eol
        .ti_ret:
        end
        ret
    end

// ext_parse_port_invoke_ind(a0=ctx, a1=is_tail, a2=line)
// `invoke_ind @r` -> A64 `blr Xr` | x86-64 `call r`
// `tail_invoke_ind @r` -> A64 `br Xr` | x86-64 `jmp r` (only outside `frame`)
ext_parse_port_invoke_ind:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let ctx @ abi.s0, is_tail @ abi.s1, line @ abi.s2, rnum @ abi.s3, insn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ctx = a0
            is_tail = a1
            line = a2
            if is_tail == 0 then
                t0 = mem64[ctx + EC_FRAME]
                if t0 ~= 0 then
                    t0 = mem64[t0 + frames.FR_CALL_ALIGN]
                    if t0 == 0 then
                        a0 = ctx
                        a1 = line
                        addr.near @a2, ext_m_port_ind_al
                        invoke ext_err
                        goto .ii_fail
                    end
                end
            else
                t0 = mem64[ctx + EC_FRAME]
                if t0 ~= 0 then
                    a0 = ctx
                    a1 = line
                    addr.near @a2, ext_m_port_tind_fr
                    invoke ext_err
                    goto .ii_fail
                end
            end
            a0 = ctx
            a1 = 1
            invoke ext_adv
            a0 = ctx
            a1 = line
            invoke ext_parse_port_at_reg
            if r0 <s 0 then
                goto .ii_fail
            end
            rnum = r0
            a0 = ctx
            a1 = mem64[ctx + EC_LAST_AT]
            a2 = line
            invoke ext_al_read
            if is_tail ~= 0 then
                t0 = 64
                mem64[ctx + EC_AL_MASK] = t0
            else
                a0 = ctx
                invoke ext_al_clear
            end
            a0 = ctx
            invoke ext_expect_eol
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 ~= kyogre.ARCH_AARCH64 then
                if is_tail ~= 0 then
                    addr.near @a1, ext_mn_jmp
                else
                    addr.near @a1, ext_mn_call
                end
                a0 = ctx
                a2 = 1
                a3 = line
                invoke ext_alloc_x86
                insn = r0
                a0 = insn
                a0 += x86_enc.XI_OPS
                a1 = x86_enc.XR_GP64
                a2 = rnum
                a3 = line
                invoke ext_xop_reg
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            else
                if is_tail ~= 0 then
                    addr.near @a1, ext_mn_br
                else
                    addr.near @a1, ext_mn_blr
                end
                a0 = ctx
                a2 = 1
                a3 = line
                invoke ext_alloc_a64
                insn = r0
                a0 = insn
                a0 += a64_enc.AI_OPS
                a1 = a64_enc.RCLS_X
                a2 = rnum
                a3 = line
                invoke ext_aop_reg
                a0 = ctx
                a1 = insn
                a2 = line
                invoke ext_emit_stmt
            end
            goto .ii_ret
        .ii_fail:
            a0 = ctx
            invoke ext_skip_eol
        .ii_ret:
        end
        ret
    end

// ---- String Constants & Tables ----
ext_kw_do:       byte "do", 0
ext_s_eon_pfx:   byte "// := elided: ", 0
ext_s_eon_eq:    byte 0xe2, 0x89, 0xa1, 0
ext_s_eon_cmt:   byte " // ", 0
ext_s_eon_mem:   byte "<mem>", 0
ext_kw_end:      byte "end", 0
ext_kw_let:      byte "let", 0
ext_kw_if:       byte "if", 0
ext_kw_then:     byte "then", 0
ext_kw_elseif:   byte "elseif", 0
ext_kw_else:     byte "else", 0
ext_kw_repeat:   byte "repeat", 0
ext_kw_until:    byte "until", 0
ext_kw_while:    byte "while", 0
ext_kw_match:    byte "match", 0
ext_kw_when:     byte "when", 0
ext_kw_break:    byte "break", 0
ext_kw_continue: byte "continue", 0
ext_kw_goto:     byte "goto", 0
ext_kw_invoke:   byte "invoke", 0
ext_kw_assert_distinct: byte "assert_distinct", 0
ext_kw_pin:    byte "pin", 0
ext_kw_flags:    byte "flags", 0
ext_kw_mem8:     byte "mem8", 0
ext_kw_mem16:    byte "mem16", 0
ext_kw_mem32:    byte "mem32", 0
ext_kw_mem64:    byte "mem64", 0
ext_kw_smem8:    byte "smem8", 0
ext_kw_smem16:   byte "smem16", 0
ext_kw_smem32:   byte "smem32", 0
ext_kw_sext8:    byte "sext8", 0
ext_kw_sext16:   byte "sext16", 0
ext_kw_sext32:   byte "sext32", 0
ext_kw_zext8:    byte "zext8", 0
ext_kw_zext16:   byte "zext16", 0
ext_kw_abi:      byte "abi", 0
ext_kw_native:   byte "native", 0
ext_kw_frame:    byte "frame", 0
ext_kw_stack:    byte "stack", 0
ext_kw_ret:      byte "ret", 0
ext_kw_movi:     byte "movi", 0
ext_kw_if_arch:  byte "if_arch", 0
ext_kw_eif_arch: byte "elseif_arch", 0
ext_kw_if_abi:   byte "if_abi", 0
ext_kw_eif_abi:  byte "elseif_abi", 0
ext_kw_addr:     byte "addr", 0
ext_kw_near:     byte "near", 0
ext_kw_page:     byte "page", 0
ext_kw_far:      byte "far", 0
ext_kw_addr_stack:      byte "addr_stack", 0
ext_kw_tail_invoke:     byte "tail_invoke", 0
ext_kw_invoke_ind:      byte "invoke_ind", 0
ext_kw_tail_invoke_ind: byte "tail_invoke_ind", 0
ext_kw_fz:       byte "z", 0
ext_kw_fc:       byte "c", 0
ext_kw_fn:       byte "n", 0
ext_kw_fv:       byte "v", 0
ext_kw_u:        byte "u", 0
ext_kw_s:        byte "s", 0

align 8
ext_sw_tbl:
    qword ext_kw_do, ext_kw_end, ext_kw_let, ext_kw_if, ext_kw_then
    qword ext_kw_elseif, ext_kw_else, ext_kw_repeat, ext_kw_until
    qword ext_kw_while, ext_kw_match, ext_kw_when, ext_kw_break, ext_kw_continue, ext_kw_goto, ext_kw_invoke, ext_kw_assert_distinct, ext_kw_pin
    qword ext_kw_flags, ext_kw_mem8, ext_kw_mem16, ext_kw_mem32, ext_kw_mem64
    qword ext_kw_smem8, ext_kw_smem16, ext_kw_smem32
    qword ext_kw_sext8, ext_kw_sext16, ext_kw_sext32, ext_kw_zext8, ext_kw_zext16, 0

// Mnemonics
ext_mn_mov:   byte "mov", 0
ext_mn_movzx: byte "movzx", 0
ext_mn_movsx: byte "movsx", 0
ext_mn_movsxd: byte "movsxd", 0
ext_mn_call:  byte "call", 0
ext_mn_bl:    byte "bl", 0
ext_mn_ldrsb: byte "ldrsb", 0
ext_mn_ldrsh: byte "ldrsh", 0
ext_mn_ldrsw: byte "ldrsw", 0
ext_mn_add:   byte "add", 0
ext_mn_sub:   byte "sub", 0
ext_mn_and:   byte "and", 0
ext_mn_or:    byte "or", 0
ext_mn_xor:   byte "xor", 0
ext_mn_orr:   byte "orr", 0
ext_mn_eor:   byte "eor", 0
ext_mn_shl:   byte "shl", 0
ext_mn_shr:   byte "shr", 0
ext_mn_sar:   byte "sar", 0
ext_mn_lsl:   byte "lsl", 0
ext_mn_lsr:   byte "lsr", 0
ext_mn_asr:   byte "asr", 0
ext_mn_imul:  byte "imul", 0
ext_mn_mul:   byte "mul", 0
ext_mn_neg:   byte "neg", 0
ext_mn_not:   byte "not", 0
ext_mn_mvn:   byte "mvn", 0
ext_mn_sxtb:  byte "sxtb", 0
ext_mn_sxth:  byte "sxth", 0
ext_mn_sxtw:  byte "sxtw", 0
ext_mn_uxtb:  byte "uxtb", 0
ext_mn_uxth:  byte "uxth", 0
ext_mn_test:  byte "test", 0
ext_mn_cmp:   byte "cmp", 0
ext_mn_jmp:   byte "jmp", 0
ext_mn_jz:    byte "jz", 0
ext_mn_jnz:   byte "jnz", 0
ext_mn_jc:    byte "jc", 0
ext_mn_jnc:   byte "jnc", 0
ext_mn_js:    byte "js", 0
ext_mn_jns:   byte "jns", 0
ext_mn_jo:    byte "jo", 0
ext_mn_jno:   byte "jno", 0
ext_mn_jae:   byte "jae", 0
ext_mn_ja:    byte "ja", 0
ext_mn_jbe:   byte "jbe", 0
ext_mn_jb:    byte "jb", 0
ext_mn_jge:   byte "jge", 0
ext_mn_jg:    byte "jg", 0
ext_mn_jle:   byte "jle", 0
ext_mn_jl:    byte "jl", 0
ext_mn_ldr:   byte "ldr", 0
ext_mn_ldrb:  byte "ldrb", 0
ext_mn_ldrh:  byte "ldrh", 0
ext_mn_str:   byte "str", 0
ext_mn_strb:  byte "strb", 0
ext_mn_strh:  byte "strh", 0
ext_mn_b:     byte "b", 0
ext_mn_cbz:   byte "cbz", 0
ext_mn_cbnz:  byte "cbnz", 0
ext_mn_beq:   byte "b.eq", 0
ext_mn_bne:   byte "b.ne", 0
ext_mn_bcs:   byte "b.cs", 0
ext_mn_bcc:   byte "b.cc", 0
ext_mn_bmi:   byte "b.mi", 0
ext_mn_bpl:   byte "b.pl", 0
ext_mn_bvs:   byte "b.vs", 0
ext_mn_bvc:   byte "b.vc", 0
ext_mn_bhs:   byte "b.hs", 0
ext_mn_bhi:   byte "b.hi", 0
ext_mn_bls:   byte "b.ls", 0
ext_mn_blo:   byte "b.lo", 0
ext_mn_bge:   byte "b.ge", 0
ext_mn_bgt:   byte "b.gt", 0
ext_mn_ble:   byte "b.le", 0
ext_mn_blt:   byte "b.lt", 0
ext_mn_lea:   byte "lea", 0
ext_mn_adr:   byte "adr", 0
ext_mn_adrp:  byte "adrp", 0
ext_mn_blr:   byte "blr", 0
ext_mn_br:    byte "br", 0

align 8
// Indexed by GuardKind 0..19 (x86-64 false-branch mnemonic)
ext_x86_jcc_tbl:
    qword ext_mn_jz,  ext_mn_jnz
    qword ext_mn_jnz, ext_mn_jnc, ext_mn_jns, ext_mn_jno
    qword ext_mn_jz,  ext_mn_jc,  ext_mn_js,  ext_mn_jo
    qword ext_mn_jnz, ext_mn_jz
    qword ext_mn_jae, ext_mn_ja,  ext_mn_jbe, ext_mn_jb
    qword ext_mn_jge, ext_mn_jg,  ext_mn_jle, ext_mn_jl

// Indexed by (GuardKind - 2) for 2..19 (AArch64 false-branch mnemonic)
ext_a64_bcc_tbl:
    qword ext_mn_bne, ext_mn_bcc, ext_mn_bpl, ext_mn_bvc
    qword ext_mn_beq, ext_mn_bcs, ext_mn_bmi, ext_mn_bvs
    qword ext_mn_bne, ext_mn_beq
    qword ext_mn_bhs, ext_mn_bhi, ext_mn_bls, ext_mn_blo
    qword ext_mn_bge, ext_mn_bgt, ext_mn_ble, ext_mn_blt

// Diagnostics
ext_m_mode64:     byte "scoped 'do ... end' blocks require 64-bit mode", 0
ext_m_bad_alias:  byte "invalid alias name (reserved or syntax word)", 0
ext_m_dup_alias:  byte "duplicate active alias name in scope", 0
ext_m_max_alias:  byte "too many active aliases in scope", 0
ext_m_bad_reg:    byte "ineligible register for alias binding", 0
ext_m_bad_let:    byte "malformed 'let' binding (expected 'let name @ reg')", 0
ext_m_bad_mem:    byte "malformed memory operand (expected 'memW[p]' or 'memW[p +- expr]')", 0
ext_m_bad_store:  byte "malformed memory store (expected 'memW[p] = s')", 0
ext_m_bad_dst:    byte "assignment destination must be an active alias or eligible register", 0
ext_m_unk_alias:  byte "unknown alias name in scoped expression", 0
ext_m_log_imm_both: byte "logical immediate cannot be encoded on x86-64 or AArch64 (use movi + register op)", 0
ext_m_log_imm_x64:  byte "logical immediate cannot be encoded on x86-64 (use movi + register op)", 0
ext_m_log_imm_a64:  byte "logical immediate cannot be encoded on AArch64 (use movi + register op)", 0
ext_m_unary_inplace: byte "unary operation must be in-place (e.g. 'd = -d' or 'd = ~d')", 0
ext_m_twoaddr:    byte "binary operation requires destination alias on left-hand side", 0
ext_m_bad_imm:    byte "expected nonnegative integer literal or active alias", 0
ext_m_imm_rng:    byte "immediate operand out of single-instruction range", 0
ext_m_bad_sh:     byte "shift count must be an integer literal in 0..63", 0
ext_m_bad_rhs:    byte "malformed assignment right-hand side", 0
ext_m_coloneq_np: byte "':=' is only allowed inside portable 'do' blocks", 0
ext_m_bad_flag:   byte "invalid flag guard (expected flags.z/c/n/v or ~flags.z/c/n/v)", 0
ext_m_cmp_sign:   byte "ordered comparison requires explicit signedness (<u, <=u, >u, >=u, <s, <=s, >s, >=s)", 0
ext_m_guard_kw:   byte "missing expected 'then' or 'do' after guard", 0
ext_m_bad_guard:  byte "malformed guard expression", 0
ext_m_bad_match:  byte "malformed 'match' header (expected eligible register or active alias)", 0
ext_m_no_when:    byte "'match' block requires at least one 'when' arm", 0
ext_m_bad_when:   byte "malformed 'when' arm (expected constant expressions followed by 'then' or 'goto')", 0
ext_m_after_goto: byte "expected 'when', 'else', or 'end' after 'when ... goto' arm", 0
ext_m_else_end:   byte "expected 'end' after 'else goto' in 'match' block", 0
ext_m_bad_goto:   byte "goto requires an explicit label target", 0
ext_m_brk:        byte "'break' is only valid inside a 'while' or 'repeat' loop", 0
ext_m_cnt:        byte "'continue' is only valid inside a 'while' or 'repeat' loop", 0
ext_m_dir:        byte "directives are not allowed inside scoped 'do ... end' blocks", 0
ext_m_unexp_kw:   byte "unexpected scoped block keyword", 0
ext_m_bad_st:     byte "unexpected token inside scoped 'do ... end' block", 0
ext_m_eof:        byte "unterminated scoped 'do ... end' block before EOF", 0
ext_m_bad_ad:     byte "malformed 'assert_distinct' (expected at least two comma-separated register names)", 0
ext_s_ad_abidot:  byte "abi.", 0
ext_s_ad_col32:   byte ":32", 0
ext_s_ad_p1:      byte "assert_distinct failed: '", 0
ext_s_ad_p2:      byte "' and '", 0
ext_s_ad_p3:      byte "' both resolve to ", 0
ext_s_ad_p4:      byte " on ", 0
ext_s_ad_a64:     byte "aarch64", 0
ext_s_ad_x64:     byte "x86_64", 0
ext_s_ad_unk1:    byte "assert_distinct: unknown register or alias '", 0
ext_s_ad_unk2:    byte "'", 0
align 4
ext_x64_reg_tbl:
    byte "rax",0, "rcx",0, "rdx",0, "rbx",0, "rsp",0, "rbp",0, "rsi",0, "rdi",0
    byte "r8",0,0, "r9",0,0, "r10",0, "r11",0, "r12",0, "r13",0, "r14",0, "r15",0
ext_m_port_abi:   byte "'do' requires --target aapcs64 or --target sysv_x64 (or darwin_a64; use 'do native' for arch-specific scoped blocks)", 0
ext_m_port_role:  byte "unavailable or unsupported ABI role in portable block", 0
ext_m_port_phys:  byte "physical register not allowed in portable block outside native arm", 0
ext_m_port_flag:  byte "flag guards ('flags.*') are not allowed in portable blocks", 0
ext_m_port_raw:   byte "raw instruction not allowed in portable block outside native arm", 0
ext_m_port_inv:   byte "'invoke' is not supported in portable milestone 1", 0
ext_m_port_stack: byte "'stack' memory base is only valid inside a 'frame' block", 0
ext_m_port_spill: byte "spill offset outside active frame locals", 0
ext_m_port_align: byte "portable 'invoke' inside 'frame' requires 'align 16'", 0
ext_m_port_fnest: byte "nested 'frame' block is not allowed", 0
ext_m_port_sh:    byte "shift count in portable block must be an integer literal in 1..width-1", 0
ext_m_at_op:      byte "'@alias' is only valid as a register operand inside a native arm", 0
ext_m_bad_at:     byte "malformed '@alias' operand (expected '@name' or '@name:32')", 0
ext_m_na_eif:     byte "elseif_arch/elseif_abi after else in native arm", 0
ext_m_na_else:    byte "duplicate else in native arm", 0
ext_m_exp_at_reg: byte "expected '@alias' register operand", 0
ext_m_at_64:      byte "64-bit '@alias' operand required (':32' not allowed here)", 0
ext_m_an_comma:   byte "expected ',' after destination in 'addr.near'", 0
ext_m_an_sym:     byte "expected symbol after ',' in 'addr.near'", 0
ext_m_as_frame:   byte "'addr_stack' is only valid inside a 'frame' block", 0
ext_m_as_comma:   byte "expected ',' after destination in 'addr_stack'", 0
ext_m_as_oob:     byte "stack address offset outside active frame locals", 0
ext_m_port_int:   byte "portable immediate requires a label-independent integer constant", 0
ext_m_port_tinv_fr: byte "portable 'tail_invoke' is not allowed inside a 'frame' block", 0
ext_m_port_tind_fr: byte "portable 'tail_invoke_ind' is not allowed inside a 'frame' block", 0
ext_m_port_ind_al:  byte "portable 'invoke_ind' inside 'frame' requires 'align 16'", 0
ext_m_mdisp_rng:    byte "memory displacement out of portable single-instruction range", 0
ext_m_astk_rng:     byte "stack address offset out of portable single-instruction range", 0
ext_m_na_nonex_a64: byte "non-exhaustive native arm in portable block (missing arm for aapcs64)", 0
ext_m_na_nonex_x64: byte "non-exhaustive native arm in portable block (missing arm for sysv_x64)", 0
ext_m_bad_arch_c:   byte "unknown target in conditional (expected x86, x86_16, x86_32, x86_64, or aarch64)", 0
ext_m_bad_abi_c:    byte "unknown ABI target in if_abi/elseif_abi", 0
ext_kw_ldsym:       byte "ldsym", 0
ext_kw_sys_trap:    byte "sys_trap", 0
ext_kw_x86:         byte "x86", 0
ext_kw_x86_64:      byte "x86_64", 0
ext_kw_amd64:       byte "amd64", 0
ext_kw_aarch64:     byte "aarch64", 0
ext_kw_arm64:       byte "arm64", 0
ext_kw_x86_16:      byte "x86_16", 0
ext_kw_x86_32:      byte "x86_32", 0

// Physical register name tables for token-level @name / @name:32 resolution
ext_r_rax: byte "rax", 0
ext_r_rcx: byte "rcx", 0
ext_r_rdx: byte "rdx", 0
ext_r_rbx: byte "rbx", 0
ext_r_rsp: byte "rsp", 0
ext_r_rbp: byte "rbp", 0
ext_r_rsi: byte "rsi", 0
ext_r_rdi: byte "rdi", 0
ext_r_r8:  byte "r8", 0
ext_r_r9:  byte "r9", 0
ext_r_r10: byte "r10", 0
ext_r_r11: byte "r11", 0
ext_r_r12: byte "r12", 0
ext_r_r13: byte "r13", 0
ext_r_r14: byte "r14", 0
ext_r_r15: byte "r15", 0

ext_r_eax:  byte "eax", 0
ext_r_ecx:  byte "ecx", 0
ext_r_edx:  byte "edx", 0
ext_r_ebx:  byte "ebx", 0
ext_r_esp:  byte "esp", 0
ext_r_ebp:  byte "ebp", 0
ext_r_esi:  byte "esi", 0
ext_r_edi:  byte "edi", 0
ext_r_r8d:  byte "r8d", 0
ext_r_r9d:  byte "r9d", 0
ext_r_r10d: byte "r10d", 0
ext_r_r11d: byte "r11d", 0
ext_r_r12d: byte "r12d", 0
ext_r_r13d: byte "r13d", 0
ext_r_r14d: byte "r14d", 0
ext_r_r15d: byte "r15d", 0

ext_r_x0:  byte "x0", 0
ext_r_x1:  byte "x1", 0
ext_r_x2:  byte "x2", 0
ext_r_x3:  byte "x3", 0
ext_r_x4:  byte "x4", 0
ext_r_x5:  byte "x5", 0
ext_r_x6:  byte "x6", 0
ext_r_x7:  byte "x7", 0
ext_r_x8:  byte "x8", 0
ext_r_x9:  byte "x9", 0
ext_r_x10: byte "x10", 0
ext_r_x11: byte "x11", 0
ext_r_x12: byte "x12", 0
ext_r_x13: byte "x13", 0
ext_r_x14: byte "x14", 0
ext_r_x15: byte "x15", 0
ext_r_x16: byte "x16", 0
ext_r_x17: byte "x17", 0
ext_r_x18: byte "x18", 0
ext_r_x19: byte "x19", 0
ext_r_x20: byte "x20", 0
ext_r_x21: byte "x21", 0
ext_r_x22: byte "x22", 0
ext_r_x23: byte "x23", 0
ext_r_x24: byte "x24", 0
ext_r_x25: byte "x25", 0
ext_r_x26: byte "x26", 0
ext_r_x27: byte "x27", 0
ext_r_x28: byte "x28", 0
ext_r_x29: byte "x29", 0
ext_r_x30: byte "x30", 0

ext_r_w0:  byte "w0", 0
ext_r_w1:  byte "w1", 0
ext_r_w2:  byte "w2", 0
ext_r_w3:  byte "w3", 0
ext_r_w4:  byte "w4", 0
ext_r_w5:  byte "w5", 0
ext_r_w6:  byte "w6", 0
ext_r_w7:  byte "w7", 0
ext_r_w8:  byte "w8", 0
ext_r_w9:  byte "w9", 0
ext_r_w10: byte "w10", 0
ext_r_w11: byte "w11", 0
ext_r_w12: byte "w12", 0
ext_r_w13: byte "w13", 0
ext_r_w14: byte "w14", 0
ext_r_w15: byte "w15", 0
ext_r_w16: byte "w16", 0
ext_r_w17: byte "w17", 0
ext_r_w18: byte "w18", 0
ext_r_w19: byte "w19", 0
ext_r_w20: byte "w20", 0
ext_r_w21: byte "w21", 0
ext_r_w22: byte "w22", 0
ext_r_w23: byte "w23", 0
ext_r_w24: byte "w24", 0
ext_r_w25: byte "w25", 0
ext_r_w26: byte "w26", 0
ext_r_w27: byte "w27", 0
ext_r_w28: byte "w28", 0
ext_r_w29: byte "w29", 0
ext_r_w30: byte "w30", 0

align 8
ext_x64_r64_tbl:
    qword ext_r_rax, ext_r_rcx, ext_r_rdx, ext_r_rbx, ext_r_rsp, ext_r_rbp, ext_r_rsi, ext_r_rdi
    qword ext_r_r8,  ext_r_r9,  ext_r_r10, ext_r_r11, ext_r_r12, ext_r_r13, ext_r_r14, ext_r_r15
ext_x64_r32_tbl:
    qword ext_r_eax,  ext_r_ecx,  ext_r_edx,  ext_r_ebx,  ext_r_esp,  ext_r_ebp,  ext_r_esi,  ext_r_edi
    qword ext_r_r8d,  ext_r_r9d,  ext_r_r10d, ext_r_r11d, ext_r_r12d, ext_r_r13d, ext_r_r14d, ext_r_r15d
ext_a64_x_tbl:
    qword ext_r_x0,  ext_r_x1,  ext_r_x2,  ext_r_x3,  ext_r_x4,  ext_r_x5,  ext_r_x6,  ext_r_x7
    qword ext_r_x8,  ext_r_x9,  ext_r_x10, ext_r_x11, ext_r_x12, ext_r_x13, ext_r_x14, ext_r_x15
    qword ext_r_x16, ext_r_x17, ext_r_x18, ext_r_x19, ext_r_x20, ext_r_x21, ext_r_x22, ext_r_x23
    qword ext_r_x24, ext_r_x25, ext_r_x26, ext_r_x27, ext_r_x28, ext_r_x29, ext_r_x30
ext_a64_w_tbl:
    qword ext_r_w0,  ext_r_w1,  ext_r_w2,  ext_r_w3,  ext_r_w4,  ext_r_w5,  ext_r_w6,  ext_r_w7
    qword ext_r_w8,  ext_r_w9,  ext_r_w10, ext_r_w11, ext_r_w12, ext_r_w13, ext_r_w14, ext_r_w15
    qword ext_r_w16, ext_r_w17, ext_r_w18, ext_r_w19, ext_r_w20, ext_r_w21, ext_r_w22, ext_r_w23
    qword ext_r_w24, ext_r_w25, ext_r_w26, ext_r_w27, ext_r_w28, ext_r_w29, ext_r_w30

align 4
