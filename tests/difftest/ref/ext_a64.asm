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
end
assert ExtCtx.SIZE == 144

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
EC_SIZE      = ExtCtx.SIZE

EXT_MAX_ALIASES = 256
EXT_MAX_DEPTH   = 128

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

align 4
// ---- Small Helpers ----

// cur_tok(x0=ctx) -> x0=Tok* (or 0 if at/past end)
ext_cur_tok:
    ldr x1, [x0, EC_POS_PTR]
    ldr x1, [x1]
    ldr x2, [x0, EC_NTOKS]
    cmp x1, x2
    b.ge .none
    ldr x0, [x0, EC_TOKS]
    b lexer.tok_ptr
.none:
    mov x0, 0
    ret

// peek_tok(x0=ctx, x1=delta) -> x0=Tok* (or 0)
ext_peek_tok:
    ldr x2, [x0, EC_POS_PTR]
    ldr x2, [x2]
    add x1, x2, x1
    ldr x2, [x0, EC_NTOKS]
    cmp x1, x2
    b.ge .none
    ldr x0, [x0, EC_TOKS]
    b lexer.tok_ptr
.none:
    mov x0, 0
    ret

// is_eol_tok(x0=Tok*) -> x0=1 if NULL/NEWLINE/EOF else 0
ext_is_eol:
    cbz x0, .yes
    ldr x1, [x0, sapphire.TK_KIND]
    cmp x1, sapphire.TOK_NEWLINE
    b.eq .yes
    cmp x1, sapphire.TOK_EOF
    b.eq .yes
    mov x0, 0
    ret
.yes:
    mov x0, 1
    ret

// advance(x0=ctx, x1=n)
ext_adv:
    ldr x2, [x0, EC_POS_PTR]
    ldr x3, [x2]
    add x3, x3, x1
    str x3, [x2]
    ret

// skip_eol(x0=ctx)
ext_skip_eol:
    ldr x2, [x0, EC_POS_PTR]
    ldr x1, [x0, EC_NTOKS]
    ldr x0, [x0, EC_TOKS]
    b core.skip_eol

// expect_eol(x0=ctx)
ext_expect_eol:
    ldr x3, [x0, EC_FILE]
    ldr x2, [x0, EC_POS_PTR]
    ldr x1, [x0, EC_NTOKS]
    ldr x0, [x0, EC_TOKS]
    b core.expect_eol

// err(x0=ctx, x1=line, x2=msg)
ext_err:
    ldr x0, [x0, EC_FILE]
    b sys.diag_err

// push_scope(x0=ctx)
ext_push_scope:
    ldr x1, [x0, EC_MARK_LEN]
    cmp x1, EXT_MAX_DEPTH
    b.ge .done
    ldr x2, [x0, EC_MARKS]
    ldr x3, [x0, EC_ALIAS_LEN]
    str x3, [x2, x1, lsl 3]
    add x1, x1, 1
    str x1, [x0, EC_MARK_LEN]
.done:
    ret

// pop_scope(x0=ctx)
ext_pop_scope:
    do native
        let n @ x1
        ldr x1, [x0, EC_MARK_LEN]
        if n ~= 0 then
            n = n - 1
            str x1, [x0, EC_MARK_LEN]
            ldr x2, [x0, EC_MARKS]
            ldr x3, [x2, x1, lsl 3]
            str x3, [x0, EC_ALIAS_LEN]
        end
        ret
    end

// push_loop(x0=ctx, x1=break_sym, x2=cont_sym)
ext_push_loop:
    ldr x3, [x0, EC_LOOP_LEN]
    cmp x3, EXT_MAX_DEPTH
    b.ge .done
    ldr x4, [x0, EC_LOOPS]
    add x4, x4, x3, lsl 4
    str x1, [x4]
    str x2, [x4, 8]
    add x3, x3, 1
    str x3, [x0, EC_LOOP_LEN]
.done:
    ret

// pop_loop(x0=ctx)
ext_pop_loop:
    do native
        let n @ x3
        ldr x3, [x0, EC_LOOP_LEN]
        if n ~= 0 then
            n = n - 1
            str x3, [x0, EC_LOOP_LEN]
        end
        ret
    end

// ---- Syntax Word, Register, and Alias Helpers ----

// is_syntax_word(x0=name) -> x0=1/0 (case-sensitive)
ext_is_syntax_word:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    do native
        let name @ x19, tbl @ x20, entry @ x1, res @ x0
        name = res
        adr x20, ext_sw_tbl
        entry = mem64[tbl]
        if entry ~= 0 then
            repeat
                res = name
                bl sys.streq
                if res ~= 0 then
                    mov x0, 1
                    goto .ret
                end
                tbl = tbl + 8
                entry = mem64[tbl]
            until entry == 0
        end
        mov x0, 0
    .ret:
    end
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// parse_eligible_reg(x0=name) -> x0=reg_num (0..15 / 0..30) or -1
ext_parse_elig_reg:
    stp x29, x30, [sp, -16]!
    ldr x2, [x28, sapphire.ST_ARCH]
    cmp x2, sapphire.ARCH_AARCH64
    b.eq .a64
    bl x86_enc.parse_reg
    cmp x0, x86_enc.XR_GP64
    b.ne .bad
    cmp x1, 4                   // exclude rsp
    b.eq .bad
    mov x0, x1
    b .ret
.a64:
    bl a64_enc.parse_reg
    cmp x0, a64_enc.RCLS_X      // sp is RCLS_SP (excluded)
    b.ne .bad
    cmp x1, 31                  // exclude xzr
    b.eq .bad
    mov x0, x1
    b .ret
.bad:
    mov x0, -1
.ret:
    ldp x29, x30, [sp], 16
    ret

// find_alias(x0=ctx, x1=name) -> x0=reg_num or -1
ext_find_alias:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    do native
        let ctx @ x19, name @ x20, idx @ x21
        let res @ x0, arg1 @ x1
        ctx = res
        name = arg1
        ldr x21, [x19, EC_ALIAS_LEN]
        ldr x22, [x19, EC_ALIASES]
        if idx ~= 0 then
            repeat
                idx = idx - 1
                add x3, x22, x21, lsl 4
                ldr x1, [x3]
                res = name
                bl sys.streq
                if res ~= 0 then
                    add x3, x22, x21, lsl 4
                    ldr x0, [x3, 8]
                    goto .ret
                end
            until idx == 0
        end
        ldr x4, [x19, EC_PORTABLE]
        cbz x4, .not_found
        mov x0, x20
        bl core_abi.pin_find
        cbz x0, .not_found
        bl core_abi.pin_active_reg
        cmp x0, 0
        b.ge .ret
    .not_found:
        mov x0, -1
    .ret:
    end
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// ext_check_unmapped_pin(x0=ctx, x1=name, x2=line) -> x0=1 if unmapped pin (error emitted), else 0
ext_check_unmapped_pin:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .ecup_no
    mov x0, x20
    bl core_abi.pin_find
    cbz x0, .ecup_no
    bl core_abi.pin_active_reg
    cmp x0, 0
    b.ge .ecup_no
    ldr x0, [x19, EC_FILE]
    mov x1, x21
    mov x2, x20
    bl core_abi.err_pin_unmapped
    mov x0, 1
    b .ecup_ret
.ecup_no:
    mov x0, 0
.ecup_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// resolve_reg(x0=ctx, x1=name) -> x0=reg_num or -1 (active alias OR eligible physical reg; portable: alias only)
ext_resolve_reg:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x20, x0
    mov x19, x1
    bl ext_find_alias
    cmp x0, 0
    b.ge .ret
    ldr x4, [x20, EC_PORTABLE]
    cbnz x4, .port_miss
    mov x0, x19
    bl ext_parse_elig_reg
    b .ret
.port_miss:
    mov x0, -1
.ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// is_guard_term(x0=ctx, x1=delta) -> x0=1 if EOL/EOF/"then"/"do" else 0
ext_is_guard_term:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    bl ext_peek_tok
    cbz x0, .yes
    mov x19, x0
    ldr x4, [x19, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_NEWLINE
    b.eq .yes
    cmp x4, sapphire.TOK_EOF
    b.eq .yes
    cmp x4, sapphire.TOK_IDENT
    b.ne .no
    ldr x0, [x19, sapphire.TK_TEXT]
    adr x1, ext_kw_then
    bl sys.streq
    cbnz x0, .yes
    ldr x0, [x19, sapphire.TK_TEXT]
    adr x1, ext_kw_do
    bl sys.streq
    cbnz x0, .yes
.no:
    mov x0, 0
    b .ret
.yes:
    mov x0, 1
.ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// compound_to_binop(x0=tok_kind) -> x0=binop tok_kind or 0
ext_compound_to_binop:
    cmp x0, sapphire.TOK_PLUSEQ
    b.eq .c_add
    cmp x0, sapphire.TOK_MINUSEQ
    b.eq .c_sub
    cmp x0, sapphire.TOK_STAREQ
    b.eq .c_mul
    cmp x0, sapphire.TOK_AMPEQ
    b.eq .c_and
    cmp x0, sapphire.TOK_PIPEEQ
    b.eq .c_or
    cmp x0, sapphire.TOK_NEQ
    b.eq .c_xor
    cmp x0, sapphire.TOK_CARETEQ
    b.eq .c_xor
    cmp x0, sapphire.TOK_SHLEQ
    b.eq .c_shl
    cmp x0, sapphire.TOK_SHREQ
    b.eq .c_shr
    cmp x0, sapphire.TOK_ASHREQ
    b.eq .c_ashr
    mov x0, 0
    ret
.c_add: mov x0, sapphire.TOK_PLUS
    ret
.c_sub: mov x0, sapphire.TOK_MINUS
    ret
.c_mul: mov x0, sapphire.TOK_STAR
    ret
.c_and: mov x0, sapphire.TOK_AMP
    ret
.c_or:  mov x0, sapphire.TOK_PIPE
    ret
.c_xor: mov x0, sapphire.TOK_TILDE
    ret
.c_shl: mov x0, sapphire.TOK_SHL
    ret
.c_shr: mov x0, sapphire.TOK_SHR
    ret
.c_ashr: mov x0, sapphire.TOK_ASHREQ
    ret

// bind_alias(x0=ctx, x1=name, x2=reg, x3=line) -> x0=ok
ext_bind_alias:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // ctx
    mov x20, x1                 // name
    mov x21, x2                 // reg
    mov x22, x3                 // line

    mov x0, x20
    bl ext_is_syntax_word
    cbnz x0, .err_name
    mov x0, x20
    bl core.is_reserved
    cbnz x0, .err_name
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .chk_dup
    mov x0, x20
    bl ext_is_any_arch_reg
    cbnz x0, .err_name
    mov x0, x20
    adr x1, ext_kw_stack
    bl sys.streq
    cbnz x0, .err_name
    mov x0, x20
    adr x1, ext_kw_frame
    bl sys.streq
    cbnz x0, .err_name
.chk_dup:
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .chk_dup_alias
    mov x0, x20
    bl core_abi.pin_find
    cbz x0, .chk_dup_alias
    ldr x0, [x19, EC_FILE]
    mov x1, x22
    mov x2, x20
    bl core_abi.err_pin_alias_conflict
    mov x0, 0
    b .ret
.chk_dup_alias:
    mov x0, x19
    mov x1, x20
    bl ext_find_alias
    cmp x0, 0
    b.ge .err_dup

    ldr x4, [x19, EC_ALIAS_LEN]
    cmp x4, EXT_MAX_ALIASES
    b.ge .err_max
    ldr x5, [x19, EC_ALIASES]
    add x5, x5, x4, lsl 4
    str x20, [x5]
    str x21, [x5, 8]
    add x4, x4, 1
    str x4, [x19, EC_ALIAS_LEN]
    mov x0, 1
    b .ret

.err_name:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_bad_alias
    bl ext_err
    mov x0, 0
    b .ret
.err_dup:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_dup_alias
    bl ext_err
    mov x0, 0
    b .ret
.err_max:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_max_alias
    bl ext_err
    mov x0, 0
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// parse_mem_width(x0=name) -> x0=1|2|4|8 or 0, x1=is_signed(0/1)
ext_mem_width:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    adr x1, ext_kw_mem8
    bl sys.streq
    cbnz x0, .w1
    mov x0, x19
    adr x1, ext_kw_mem16
    bl sys.streq
    cbnz x0, .w2
    mov x0, x19
    adr x1, ext_kw_mem32
    bl sys.streq
    cbnz x0, .w4
    mov x0, x19
    adr x1, ext_kw_mem64
    bl sys.streq
    cbnz x0, .w8
    mov x0, x19
    adr x1, ext_kw_smem8
    bl sys.streq
    cbnz x0, .sw1
    mov x0, x19
    adr x1, ext_kw_smem16
    bl sys.streq
    cbnz x0, .sw2
    mov x0, x19
    adr x1, ext_kw_smem32
    bl sys.streq
    cbnz x0, .sw4
    mov x0, 0
    mov x1, 0
    b .ret
.w1: mov x0, 1
    mov x1, 0
    b .ret
.w2: mov x0, 2
    mov x1, 0
    b .ret
.w4: mov x0, 4
    mov x1, 0
    b .ret
.w8: mov x0, 8
    mov x1, 0
    b .ret
.sw1: mov x0, 1
    mov x1, 1
    b .ret
.sw2: mov x0, 2
    mov x1, 1
    b .ret
.sw4: mov x0, 4
    mov x1, 1
.ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// ext_extend_kind(x0=str) -> x0=width(0/8/16/32), x1=is_signed(0/1)
ext_extend_kind:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    adr x1, ext_kw_sext8
    bl sys.streq
    cbnz x0, .s8
    mov x0, x19
    adr x1, ext_kw_sext16
    bl sys.streq
    cbnz x0, .s16
    mov x0, x19
    adr x1, ext_kw_sext32
    bl sys.streq
    cbnz x0, .s32
    mov x0, x19
    adr x1, ext_kw_zext8
    bl sys.streq
    cbnz x0, .z8
    mov x0, x19
    adr x1, ext_kw_zext16
    bl sys.streq
    cbnz x0, .z16
    mov x0, 0
    mov x1, 0
    b .ret
.s8:  mov x0, 8
    mov x1, 1
    b .ret
.s16: mov x0, 16
    mov x1, 1
    b .ret
.s32: mov x0, 32
    mov x1, 1
    b .ret
.z8:  mov x0, 8
    mov x1, 0
    b .ret
.z16: mov x0, 16
    mov x1, 0
.ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// ---- Low-level Instruction Emission Helpers ----

// emit_stmt_helper(x0=ctx, x1=insn_ptr, x2=line)
ext_emit_stmt:
    mov x5, x2                  // line
    ldr x4, [x0, EC_FILE]
    ldr x3, [x0, EC_BITS]
    ldr x2, [x0, EC_SCOPE_PTR]
    ldr x2, [x2]                // cur_scope
    ldr x6, [x0, EC_MOD]
    mov x0, x1                  // insn_ptr
    mov x1, x6                  // mod
    b core.emit_insn_stmt

// alloc_x86(x0=ctx, x1=mnem, x2=nops, x3=line) -> x0=X86Insn*
ext_alloc_x86:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x0, x86_enc.XI_SIZE
    bl sys.alloc
    str x20, [x0, x86_enc.XI_MNEM]
    ldr x4, [x19, EC_FILE]
    str x4,  [x0, x86_enc.XI_FILE]
    str x22, [x0, x86_enc.XI_LINE]
    str x21, [x0, x86_enc.XI_NOPS]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// alloc_a64(x0=ctx, x1=mnem, x2=nops, x3=line) -> x0=A64Insn*
ext_alloc_a64:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x0, a64_enc.AI_SIZE
    bl sys.alloc
    str x20, [x0, a64_enc.AI_MNEM]
    ldr x4, [x19, EC_FILE]
    str x4,  [x0, a64_enc.AI_FILE]
    str x22, [x0, a64_enc.AI_LINE]
    str x21, [x0, a64_enc.AI_NOPS]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// Set X86Op at x0 to GP reg: x1=cls, x2=num, x3=line
ext_xop_reg:
    mov x4, x86_enc.XOP_REG
    str x4, [x0, x86_enc.XO_KIND]
    str x3, [x0, x86_enc.XO_LINE]
    str x1, [x0, x86_enc.XO_RCLS]
    str x2, [x0, x86_enc.XO_RNUM]
    ret

// Set X86Op at x0 to [base64 + idx*scale + disp] mem:
//   x1=sz_hint(1/2/4/8), x2=base_num, x3=line, x4=disp_expr_or_0, x5=idx_reg(-1 if none), x6=scale
ext_xop_mem:
    mov x9, x86_enc.XOP_MEM
    str x9, [x0, x86_enc.XO_KIND]
    str x3, [x0, x86_enc.XO_LINE]
    str x1, [x0, x86_enc.XO_SZHINT]
    mov x9, -1
    str x9, [x0, x86_enc.XO_RCLS]
    str xzr, [x0, x86_enc.XO_RNUM]
    mov x9, x86_enc.XR_GP64
    str x9, [x0, x86_enc.XO_BASE_CLS]
    str x2, [x0, x86_enc.XO_BASE_NUM]
    cmp x5, 0
    b.lt .xom_noidx
    str x9, [x0, x86_enc.XO_IDX_CLS]
    str x5, [x0, x86_enc.XO_IDX_NUM]
    str x6, [x0, x86_enc.XO_SCALE]
    str x4, [x0, x86_enc.XO_DISP]
    ret
.xom_noidx:
    mov x9, 1
    str x9, [x0, x86_enc.XO_SCALE]
    str x4, [x0, x86_enc.XO_DISP]
    ret

// Set X86Op at x0 to imm: x1=Expr*, x2=line
ext_xop_imm:
    mov x4, x86_enc.XOP_IMM
    str x4, [x0, x86_enc.XO_KIND]
    str x2, [x0, x86_enc.XO_LINE]
    str x1, [x0, x86_enc.XO_BASE_CLS]
    ret

// Set A64Op at x0 to reg: x1=cls, x2=num, x3=line
ext_aop_reg:
    mov x4, a64_enc.AOP_REG
    str x4, [x0, a64_enc.AO_KIND]
    str x3, [x0, a64_enc.AO_LINE]
    str x1, [x0, a64_enc.AO_A]
    str x2, [x0, a64_enc.AO_B]
    ret

// Set A64Op at x0 to [base, #off] or [base, idx, lsl #log2(scale)]:
//   x1=base_num, x2=line, x3=off_expr_or_0, x4=idx_reg(-1 if none), x5=scale, x6=file
ext_aop_mem:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    mov x9, a64_enc.AOP_MEM
    str x9, [x19, a64_enc.AO_KIND]
    str x2, [x19, a64_enc.AO_LINE]
    str xzr, [x19, a64_enc.AO_A]
    str x1, [x19, a64_enc.AO_B]
    cmp x4, 0
    b.lt .aom_off
    mov x9, a64_enc.AMEM_REG
    str x9, [x19, a64_enc.AO_A]
    mov x9, a64_enc.RCLS_X
    str x9, [x19, a64_enc.AO_C]
    str x4, [x19, a64_enc.AO_D]
    cmp x5, 1
    b.le .aom_ret
    mov x9, a64_enc.AMOD_LSL
    str x9, [x19, a64_enc.AO_F]
    // log2(scale): 2->1, 4->2, 8->3
    mov x0, 1
    cmp x5, 4
    mov x10, 2
    csel x0, x10, x0, eq
    cmp x5, 8
    mov x10, 3
    csel x0, x10, x0, eq
    mov x1, 0
    // x2=line already, x3=file
    mov x3, x6
    bl expr.make_int
    str x0, [x19, a64_enc.AO_G]
    b .aom_ret
.aom_off:
    str x3, [x19, a64_enc.AO_E]
.aom_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// Set A64Op at x0 to imm: x1=Expr*, x2=line
ext_aop_imm:
    mov x4, a64_enc.AOP_IMM
    str x4, [x0, a64_enc.AO_KIND]
    str x2, [x0, a64_enc.AO_LINE]
    str x1, [x0, a64_enc.AO_E]
    ret

// ---- Semantic Instruction Emitters (arch-dispatched) ----

// emit_mov_imm(x0=ctx, x1=dst, x2=expr_ptr, x3=line)
ext_emit_mov_imm:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    ldr x4, [x28, sapphire.ST_ARCH]
    cmp x4, sapphire.ARCH_AARCH64
    b.eq .a64
    adr x1, ext_mn_mov
    mov x2, 2
    mov x3, x22
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    mov x1, x86_enc.XR_GP64
    mov x6, x86_enc.XR_GP32
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x20
    mov x3, x22
    bl ext_xop_reg
    add x0, x5, x86_enc.XI_OPS + x86_enc.XO_SIZE
    mov x1, x21
    mov x2, x22
    bl ext_xop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x22
    bl ext_emit_stmt
    b .ret
.a64:
    adr x1, ext_mn_mov
    mov x2, 2
    mov x3, x22
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    mov x1, a64_enc.RCLS_X
    mov x6, a64_enc.RCLS_W
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x20
    mov x3, x22
    bl ext_aop_reg
    add x0, x5, a64_enc.AI_OPS + a64_enc.AO_SIZE
    mov x1, x21
    mov x2, x22
    bl ext_aop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x22
    bl ext_emit_stmt
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// emit_copy(x0=ctx, x1=dst, x2=src, x3=line)
ext_emit_copy:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    ldr x4, [x28, sapphire.ST_ARCH]
    cmp x4, sapphire.ARCH_AARCH64
    b.eq .a64
    adr x1, ext_mn_mov
    mov x2, 2
    mov x3, x22
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    mov x1, x86_enc.XR_GP64
    mov x6, x86_enc.XR_GP32
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x20
    mov x3, x22
    bl ext_xop_reg
    add x0, x5, x86_enc.XI_OPS + x86_enc.XO_SIZE
    mov x1, x86_enc.XR_GP64
    mov x6, x86_enc.XR_GP32
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x21
    mov x3, x22
    bl ext_xop_reg
    mov x0, x19
    mov x1, x5
    mov x2, x22
    bl ext_emit_stmt
    b .ret
.a64:
    adr x1, ext_mn_mov
    mov x2, 2
    mov x3, x22
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    mov x1, a64_enc.RCLS_X
    mov x6, a64_enc.RCLS_W
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x20
    mov x3, x22
    bl ext_aop_reg
    add x0, x5, a64_enc.AI_OPS + a64_enc.AO_SIZE
    mov x1, a64_enc.RCLS_X
    mov x6, a64_enc.RCLS_W
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x21
    mov x3, x22
    bl ext_aop_reg
    mov x0, x19
    mov x1, x5
    mov x2, x22
    bl ext_emit_stmt
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// emit_alu_rr(x0=ctx, x1=op_tok_kind, x2=dst, x3=src, x4=line)
// op_tok_kind: PLUS, MINUS, AMP, PIPE, TILDE(xor)
ext_emit_alu_rr:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0                 // ctx
    mov x20, x1                 // op
    mov x21, x2                 // dst
    mov x22, x3                 // src
    mov x23, x4                 // line

    ldr x5, [x28, sapphire.ST_ARCH]
    cmp x5, sapphire.ARCH_AARCH64
    b.eq .a64

    // Select x86 mnemonic
    adr x1, ext_mn_add
    cmp x20, sapphire.TOK_PLUS
    b.eq .x_go
    adr x1, ext_mn_sub
    cmp x20, sapphire.TOK_MINUS
    b.eq .x_go
    adr x1, ext_mn_imul
    cmp x20, sapphire.TOK_STAR
    b.eq .x_go
    adr x1, ext_mn_and
    cmp x20, sapphire.TOK_AMP
    b.eq .x_go
    adr x1, ext_mn_or
    cmp x20, sapphire.TOK_PIPE
    b.eq .x_go
    adr x1, ext_mn_xor
.x_go:
    mov x0, x19
    mov x2, 2
    mov x3, x23
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    mov x1, x86_enc.XR_GP64
    mov x6, x86_enc.XR_GP32
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x21
    mov x3, x23
    bl ext_xop_reg
    add x0, x5, x86_enc.XI_OPS + x86_enc.XO_SIZE
    mov x1, x86_enc.XR_GP64
    mov x6, x86_enc.XR_GP32
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x22
    mov x3, x23
    bl ext_xop_reg
    mov x0, x19
    mov x1, x5
    mov x2, x23
    bl ext_emit_stmt
    b .ret

.a64:
    adr x1, ext_mn_add
    cmp x20, sapphire.TOK_PLUS
    b.eq .a_go
    adr x1, ext_mn_sub
    cmp x20, sapphire.TOK_MINUS
    b.eq .a_go
    adr x1, ext_mn_mul
    cmp x20, sapphire.TOK_STAR
    b.eq .a_go
    adr x1, ext_mn_and
    cmp x20, sapphire.TOK_AMP
    b.eq .a_go
    adr x1, ext_mn_orr
    cmp x20, sapphire.TOK_PIPE
    b.eq .a_go
    adr x1, ext_mn_eor
.a_go:
    mov x0, x19
    mov x2, 3
    mov x3, x23
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    mov x1, a64_enc.RCLS_X
    mov x6, a64_enc.RCLS_W
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x21
    mov x3, x23
    bl ext_aop_reg
    add x0, x5, a64_enc.AI_OPS + a64_enc.AO_SIZE
    mov x1, a64_enc.RCLS_X
    mov x6, a64_enc.RCLS_W
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x21
    mov x3, x23
    bl ext_aop_reg
    add x0, x5, a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
    mov x1, a64_enc.RCLS_X
    mov x6, a64_enc.RCLS_W
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x22
    mov x3, x23
    bl ext_aop_reg
    mov x0, x19
    mov x1, x5
    mov x2, x23
    bl ext_emit_stmt
.ret:
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// emit_alu_re(x0=ctx, x1=op_tok_kind, x2=dst, x3=imm_expr, x4=line)
// op_tok_kind: PLUS, MINUS, SHL, SHR
ext_emit_alu_re:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // ctx
    mov x20, x1                 // op
    mov x21, x2                 // dst
    mov x24, x3                 // imm Expr*
    mov x23, x4                 // line
    b ext_emit_alu_ri_have_expr

// emit_alu_ri(x0=ctx, x1=op_tok_kind, x2=dst, x3=imm_u64, x4=line)
// op_tok_kind: PLUS, MINUS, SHL, SHR
ext_emit_alu_ri:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // ctx
    mov x20, x1                 // op
    mov x21, x2                 // dst
    mov x22, x3                 // imm
    mov x23, x4                 // line

    // Make Expr* for imm
    mov x0, x22
    mov x1, 0
    mov x2, x23
    ldr x3, [x19, EC_FILE]
    bl expr.make_int
    mov x24, x0                 // imm Expr*

ext_emit_alu_ri_have_expr:

    ldr x5, [x28, sapphire.ST_ARCH]
    cmp x5, sapphire.ARCH_AARCH64
    b.eq .a64

    adr x1, ext_mn_add
    cmp x20, sapphire.TOK_PLUS
    b.eq .x_go
    adr x1, ext_mn_sub
    cmp x20, sapphire.TOK_MINUS
    b.eq .x_go
    adr x1, ext_mn_and
    cmp x20, sapphire.TOK_AMP
    b.eq .x_go
    adr x1, ext_mn_or
    cmp x20, sapphire.TOK_PIPE
    b.eq .x_go
    adr x1, ext_mn_xor
    cmp x20, sapphire.TOK_TILDE
    b.eq .x_go
    adr x1, ext_mn_shl
    cmp x20, sapphire.TOK_SHL
    b.eq .x_go
    adr x1, ext_mn_shr
    cmp x20, sapphire.TOK_SHR
    b.eq .x_go
    adr x1, ext_mn_sar
.x_go:
    mov x0, x19
    mov x2, 2
    mov x3, x23
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    mov x1, x86_enc.XR_GP64
    mov x6, x86_enc.XR_GP32
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x21
    mov x3, x23
    bl ext_xop_reg
    add x0, x5, x86_enc.XI_OPS + x86_enc.XO_SIZE
    mov x1, x24
    mov x2, x23
    bl ext_xop_imm
    add x22, x5, x86_enc.XI_OPS + x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS
    mov x0, x19
    mov x1, x5
    mov x2, x23
    bl ext_emit_stmt
    mov x0, x22
    b .ret

.a64:
    adr x1, ext_mn_add
    cmp x20, sapphire.TOK_PLUS
    b.eq .a_go
    adr x1, ext_mn_sub
    cmp x20, sapphire.TOK_MINUS
    b.eq .a_go
    adr x1, ext_mn_and
    cmp x20, sapphire.TOK_AMP
    b.eq .a_go
    adr x1, ext_mn_orr
    cmp x20, sapphire.TOK_PIPE
    b.eq .a_go
    adr x1, ext_mn_eor
    cmp x20, sapphire.TOK_TILDE
    b.eq .a_go
    adr x1, ext_mn_lsl
    cmp x20, sapphire.TOK_SHL
    b.eq .a_go
    adr x1, ext_mn_lsr
    cmp x20, sapphire.TOK_SHR
    b.eq .a_go
    adr x1, ext_mn_asr
.a_go:
    mov x0, x19
    mov x2, 3
    mov x3, x23
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    mov x1, a64_enc.RCLS_X
    mov x6, a64_enc.RCLS_W
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x21
    mov x3, x23
    bl ext_aop_reg
    add x0, x5, a64_enc.AI_OPS + a64_enc.AO_SIZE
    mov x1, a64_enc.RCLS_X
    mov x6, a64_enc.RCLS_W
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x21
    mov x3, x23
    bl ext_aop_reg
    add x0, x5, a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
    mov x1, x24
    mov x2, x23
    bl ext_aop_imm
    add x22, x5, a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE + a64_enc.AO_E
    mov x0, x19
    mov x1, x5
    mov x2, x23
    bl ext_emit_stmt
    mov x0, x22
.ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ext_emit_unary(x0=ctx, x1=op_tok(MINUS|TILDE), x2=dst, x3=line)
ext_emit_unary:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // ctx
    mov x20, x1                 // op
    mov x21, x2                 // dst
    mov x22, x3                 // line

    ldr x5, [x28, sapphire.ST_ARCH]
    cmp x5, sapphire.ARCH_AARCH64
    b.eq .a64

    adr x1, ext_mn_neg
    adr x4, ext_mn_not
    cmp x20, sapphire.TOK_MINUS
    csel x1, x1, x4, eq
    mov x0, x19
    mov x2, 1
    mov x3, x22
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    mov x1, x86_enc.XR_GP64
    mov x6, x86_enc.XR_GP32
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x21
    mov x3, x22
    bl ext_xop_reg
    mov x0, x19
    mov x1, x5
    mov x2, x22
    bl ext_emit_stmt
    b .ret

.a64:
    adr x1, ext_mn_neg
    adr x4, ext_mn_mvn
    cmp x20, sapphire.TOK_MINUS
    csel x1, x1, x4, eq
    mov x0, x19
    mov x2, 2
    mov x3, x22
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    mov x1, a64_enc.RCLS_X
    mov x6, a64_enc.RCLS_W
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x21
    mov x3, x22
    bl ext_aop_reg
    add x0, x5, a64_enc.AI_OPS + a64_enc.AO_SIZE
    mov x1, a64_enc.RCLS_X
    mov x6, a64_enc.RCLS_W
    ldr x7, [x19, EC_W32]
    cmp x7, 0
    csel x1, x6, x1, ne
    mov x2, x21
    mov x3, x22
    bl ext_aop_reg
    mov x0, x19
    mov x1, x5
    mov x2, x22
    bl ext_emit_stmt
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// ext_emit_extend(x0=ctx, x1=dst, x2=src, x3=width(8/16/32), x4=is_signed(0/1), x5=line)
ext_emit_extend:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // ctx
    mov x20, x1                 // dst
    mov x21, x2                 // src
    mov x22, x3                 // width (8/16/32)
    mov x23, x4                 // is_signed
    mov x24, x5                 // line

    ldr x5, [x28, sapphire.ST_ARCH]
    cmp x5, sapphire.ARCH_AARCH64
    b.eq .a64

    // x86-64: movzx (unsigned), movsx (signed 8/16), movsxd (signed 32)
    cbz x23, .x_zx
    cmp x22, 32
    b.eq .x_sxd
    adr x1, ext_mn_movsx
    b .x_alloc
.x_sxd:
    adr x1, ext_mn_movsxd
    b .x_alloc
.x_zx:
    adr x1, ext_mn_movzx
.x_alloc:
    mov x0, x19
    mov x2, 2
    mov x3, x24
    bl ext_alloc_x86
    mov x5, x0
    // dst reg class: unsigned -> GP32 (zero-extends to 64); signed -> W32 ? GP32 : GP64
    mov x1, x86_enc.XR_GP32
    cbz x23, .x_dst_ok
    ldr x7, [x19, EC_W32]
    cbnz x7, .x_dst_ok
    mov x1, x86_enc.XR_GP64
.x_dst_ok:
    add x0, x5, x86_enc.XI_OPS
    mov x2, x20
    mov x3, x24
    bl ext_xop_reg
    // src reg class: 8 -> GP8, 16 -> GP16, 32 -> GP32
    mov x1, x86_enc.XR_GP8
    cmp x22, 8
    b.eq .x_src_ok
    mov x1, x86_enc.XR_GP16
    cmp x22, 16
    b.eq .x_src_ok
    mov x1, x86_enc.XR_GP32
.x_src_ok:
    add x0, x5, x86_enc.XI_OPS + x86_enc.XO_SIZE
    mov x2, x21
    mov x3, x24
    bl ext_xop_reg
    mov x0, x19
    mov x1, x5
    mov x2, x24
    bl ext_emit_stmt
    b .ret

.a64:
    // AArch64: sxtb/sxth/sxtw (signed), uxtb/uxth (unsigned)
    cbz x23, .a_zx
    adr x1, ext_mn_sxtb
    cmp x22, 8
    b.eq .a_alloc
    adr x1, ext_mn_sxth
    cmp x22, 16
    b.eq .a_alloc
    adr x1, ext_mn_sxtw
    b .a_alloc
.a_zx:
    adr x1, ext_mn_uxtb
    adr x4, ext_mn_uxth
    cmp x22, 8
    csel x1, x1, x4, eq
.a_alloc:
    mov x0, x19
    mov x2, 2
    mov x3, x24
    bl ext_alloc_a64
    mov x5, x0
    // dst reg class: unsigned -> W (zero-extends to X); signed -> W32 ? W : X
    mov x1, a64_enc.RCLS_W
    cbz x23, .a_dst_ok
    ldr x7, [x19, EC_W32]
    cbnz x7, .a_dst_ok
    mov x1, a64_enc.RCLS_X
.a_dst_ok:
    add x0, x5, a64_enc.AI_OPS
    mov x2, x20
    mov x3, x24
    bl ext_aop_reg
    add x0, x5, a64_enc.AI_OPS + a64_enc.AO_SIZE
    mov x1, a64_enc.RCLS_W
    mov x2, x21
    mov x3, x24
    bl ext_aop_reg
    mov x0, x19
    mov x1, x5
    mov x2, x24
    bl ext_emit_stmt
.ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// emit_load(x0=ctx, x1=dst, x2=base, x3=width(1/2/4/8), x4=line, x5=off_expr_or_0, x6=idx_reg, x7=scale_and_sign)
ext_emit_load:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0
    mov x20, x1                 // dst
    mov x21, x2                 // base
    mov x22, x3                 // width
    mov x23, x4                 // line
    mov x24, x5                 // offset Expr* or 0
    mov x25, x6                 // idx_reg (-1 if none)
    mov x26, x7                 // (is_signed << 8) | scale

    ldr x5, [x28, sapphire.ST_ARCH]
    cmp x5, sapphire.ARCH_AARCH64
    b.eq .a64

    // x86-64: signed: w=1,2->movsx d64, w=4->movsxd d64; unsigned: w=1,2->movzx d32, w=4->mov d32, w=8->mov d64
    tst x26, 0x100
    b.ne .x_signed
    adr x1, ext_mn_movzx
    cmp x22, 4
    b.lt .x_mn
    adr x1, ext_mn_mov
    b .x_mn
.x_signed:
    adr x1, ext_mn_movsx
    cmp x22, 4
    b.ne .x_mn
    adr x1, ext_mn_movsxd
.x_mn:
    mov x0, x19
    mov x2, 2
    mov x3, x23
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    mov x1, x86_enc.XR_GP32
    mov x6, x86_enc.XR_GP64
    tst x26, 0x100
    b.ne .x_d64
    cmp x22, 8
    csel x1, x6, x1, eq
    b .x_dset
.x_d64:
    mov x1, x6
.x_dset:
    mov x2, x20
    mov x3, x23
    bl ext_xop_reg
    str x5, [sp, -16]!          // save X86Insn*
    add x0, x5, x86_enc.XI_OPS + x86_enc.XO_SIZE
    mov x1, x22                 // size hint 1/2/4/8
    mov x2, x21
    mov x3, x23
    mov x4, x24
    mov x5, x25
    and x6, x26, 0xFF
    bl ext_xop_mem
    ldr x1, [sp], 16
    mov x0, x19
    mov x2, x23
    bl ext_emit_stmt
    b .ret

.a64:
    tst x26, 0x100
    b.ne .a_signed
    adr x1, ext_mn_ldrb
    cmp x22, 1
    b.eq .a_go
    adr x1, ext_mn_ldrh
    cmp x22, 2
    b.eq .a_go
    adr x1, ext_mn_ldr
    b .a_go
.a_signed:
    adr x1, ext_mn_ldrsb
    cmp x22, 1
    b.eq .a_go
    adr x1, ext_mn_ldrsh
    cmp x22, 2
    b.eq .a_go
    adr x1, ext_mn_ldrsw
.a_go:
    mov x0, x19
    mov x2, 2
    mov x3, x23
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    mov x1, a64_enc.RCLS_W
    mov x6, a64_enc.RCLS_X
    tst x26, 0x100
    b.ne .a_d64
    cmp x22, 8
    csel x1, x6, x1, eq
    b .a_dset
.a_d64:
    mov x1, x6
.a_dset:
    mov x2, x20
    mov x3, x23
    bl ext_aop_reg
    str x5, [sp, -16]!          // save A64Insn*
    add x0, x5, a64_enc.AI_OPS + a64_enc.AO_SIZE
    mov x1, x21
    mov x2, x23
    mov x3, x24
    mov x4, x25
    and x5, x26, 0xFF
    ldr x6, [x19, EC_FILE]
    bl ext_aop_mem
    ldr x1, [sp], 16
    mov x0, x19
    mov x2, x23
    bl ext_emit_stmt
.ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// emit_store(x0=ctx, x1=base, x2=src, x3=width(1/2/4/8), x4=line, x5=off_expr_or_0, x6=idx_reg, x7=scale)
ext_emit_store:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0
    mov x20, x1                 // base
    mov x21, x2                 // src
    mov x22, x3                 // width
    mov x23, x4                 // line
    mov x24, x5                 // offset Expr* or 0
    mov x25, x6                 // idx_reg (-1 if none)
    mov x26, x7                 // scale

    ldr x5, [x28, sapphire.ST_ARCH]
    cmp x5, sapphire.ARCH_AARCH64
    b.eq .a64

    mov x0, x19
    adr x1, ext_mn_mov
    mov x2, 2
    mov x3, x23
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    mov x1, x22                 // size hint 1/2/4/8
    mov x2, x20
    mov x3, x23
    mov x4, x24
    mov x5, x25
    and x6, x26, 0xFF
    str x0, [sp, -16]!
    sub x0, x0, x86_enc.XI_OPS
    str x0, [sp, 8]
    ldr x0, [sp]
    bl ext_xop_mem
    ldr x5, [sp, 8]
    add sp, sp, 16
    add x0, x5, x86_enc.XI_OPS + x86_enc.XO_SIZE
    mov x1, x86_enc.XR_GP8
    cmp x22, 1
    b.eq .x_scls
    mov x1, x86_enc.XR_GP16
    cmp x22, 2
    b.eq .x_scls
    mov x1, x86_enc.XR_GP32
    cmp x22, 4
    b.eq .x_scls
    mov x1, x86_enc.XR_GP64
.x_scls:
    mov x2, x21
    mov x3, x23
    bl ext_xop_reg
    mov x0, x19
    mov x1, x5
    mov x2, x23
    bl ext_emit_stmt
    b .ret

.a64:
    adr x1, ext_mn_strb
    cmp x22, 1
    b.eq .a_go
    adr x1, ext_mn_strh
    cmp x22, 2
    b.eq .a_go
    adr x1, ext_mn_str
.a_go:
    mov x0, x19
    mov x2, 2
    mov x3, x23
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    mov x1, a64_enc.RCLS_W
    mov x6, a64_enc.RCLS_X
    cmp x22, 8
    csel x1, x6, x1, eq
    mov x2, x21
    mov x3, x23
    bl ext_aop_reg
    str x5, [sp, -16]!
    add x0, x5, a64_enc.AI_OPS + a64_enc.AO_SIZE
    mov x1, x20
    mov x2, x23
    mov x3, x24
    mov x4, x25
    and x5, x26, 0xFF
    ldr x6, [x19, EC_FILE]
    bl ext_aop_mem
    ldr x1, [sp], 16
    mov x0, x19
    mov x2, x23
    bl ext_emit_stmt
.ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// emit_jump_expr(x0=ctx, x1=Expr*, x2=line)
ext_emit_jump_expr:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1                 // Expr*
    mov x21, x2                 // line
    ldr x4, [x28, sapphire.ST_ARCH]
    cmp x4, sapphire.ARCH_AARCH64
    b.eq .a64
    adr x1, ext_mn_jmp
    mov x2, 1
    mov x3, x21
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    mov x1, x20
    mov x2, x21
    bl ext_xop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x21
    bl ext_emit_stmt
    b .ret
.a64:
    adr x1, ext_mn_b
    mov x2, 1
    mov x3, x21
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    mov x1, x20
    mov x2, x21
    bl ext_aop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x21
    bl ext_emit_stmt
.ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// emit_jump_priv(x0=ctx, x1=sym_idx, x2=line)
ext_emit_jump_priv:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x2
    mov x0, x1
    mov x1, x20
    ldr x2, [x19, EC_FILE]
    bl expr.make_priv_sym
    mov x1, x0
    mov x0, x19
    mov x2, x20
    bl ext_emit_jump_expr
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// emit_false_branch(x0=ctx, x1=guard_ptr, x2=target_sym, x3=line)
ext_emit_false_branch:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // ctx
    mov x20, x1                 // guard_ptr
    mov x21, x2                 // target_sym
    mov x22, x3                 // line
    ldr x23, [x20, EG_KIND]     // kind

    mov x0, x21
    mov x1, x22
    ldr x2, [x19, EC_FILE]
    bl expr.make_priv_sym
    mov x24, x0                 // target Expr*

    ldr x5, [x28, sapphire.ST_ARCH]
    cmp x5, sapphire.ARCH_AARCH64
    b.eq .a64

    // x86-64:
    // GK_NZ / GK_Z -> test reg, reg + jz/jnz
    // GK_CMP_*     -> cmp reg, rhs  + inverted jcc
    // GK_F* / NF*  -> single jcc
    cmp x23, GK_Z
    b.le .x_test
    cmp x23, GK_CMP_EQ
    b.ge .x_cmp
    b .x_jcc

.x_test:
    mov x0, x19
    adr x1, ext_mn_test
    mov x2, 2
    mov x3, x22
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    ldr x7, [x20, EG_REG]
    mov x1, x86_enc.XR_GP64
    mov x6, x86_enc.XR_GP32
    tst x7, 0x100
    csel x1, x6, x1, ne
    and x2, x7, 0xFF
    mov x3, x22
    bl ext_xop_reg
    add x0, x5, x86_enc.XI_OPS + x86_enc.XO_SIZE
    ldr x7, [x20, EG_REG]
    mov x1, x86_enc.XR_GP64
    mov x6, x86_enc.XR_GP32
    tst x7, 0x100
    csel x1, x6, x1, ne
    and x2, x7, 0xFF
    mov x3, x22
    bl ext_xop_reg
    mov x0, x19
    mov x1, x5
    mov x2, x22
    bl ext_emit_stmt
    b .x_jcc

.x_cmp:
    mov x0, x19
    adr x1, ext_mn_cmp
    mov x2, 2
    mov x3, x22
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    ldr x7, [x20, EG_REG]
    mov x1, x86_enc.XR_GP64
    mov x6, x86_enc.XR_GP32
    tst x7, 0x100
    csel x1, x6, x1, ne
    and x2, x7, 0xFF
    mov x3, x22
    bl ext_xop_reg
    add x0, x5, x86_enc.XI_OPS + x86_enc.XO_SIZE
    ldr x6, [x20, EG_RHS_REG]
    cbz x6, .x_cmp_imm
    ldr x7, [x20, EG_REG]
    mov x1, x86_enc.XR_GP64
    mov x6, x86_enc.XR_GP32
    tst x7, 0x100
    csel x1, x6, x1, ne
    ldr x2, [x20, EG_RHS_VAL]
    mov x3, x22
    bl ext_xop_reg
    b .x_cmp_em
.x_cmp_imm:
    ldr x1, [x20, EG_RHS_VAL]
    mov x2, x22
    bl ext_xop_imm
.x_cmp_em:
    mov x0, x19
    mov x1, x5
    mov x2, x22
    bl ext_emit_stmt

.x_jcc:
    adr x6, ext_x86_jcc_tbl
    ldr x1, [x6, x23, lsl 3]
    mov x0, x19
    mov x2, 1
    mov x3, x22
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    mov x1, x24
    mov x2, x22
    bl ext_xop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x22
    bl ext_emit_stmt
    b .ret

.a64:
    cmp x23, GK_NZ
    b.eq .a_cbz
    cmp x23, GK_Z
    b.eq .a_cbnz
    cmp x23, GK_CMP_EQ
    b.lt .a_bcc

    // Emit `cmp Xreg, Xrhs | #imm`
    mov x0, x19
    adr x1, ext_mn_cmp
    mov x2, 2
    mov x3, x22
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    ldr x7, [x20, EG_REG]
    mov x1, a64_enc.RCLS_X
    mov x6, a64_enc.RCLS_W
    tst x7, 0x100
    csel x1, x6, x1, ne
    and x2, x7, 0xFF
    mov x3, x22
    bl ext_aop_reg
    add x0, x5, a64_enc.AI_OPS + a64_enc.AO_SIZE
    ldr x6, [x20, EG_RHS_REG]
    cbz x6, .a_cmp_imm
    ldr x7, [x20, EG_REG]
    mov x1, a64_enc.RCLS_X
    mov x6, a64_enc.RCLS_W
    tst x7, 0x100
    csel x1, x6, x1, ne
    ldr x2, [x20, EG_RHS_VAL]
    mov x3, x22
    bl ext_aop_reg
    b .a_cmp_em
.a_cmp_imm:
    ldr x1, [x20, EG_RHS_VAL]
    mov x2, x22
    bl ext_aop_imm
.a_cmp_em:
    mov x0, x19
    mov x1, x5
    mov x2, x22
    bl ext_emit_stmt

.a_bcc:
    adr x6, ext_a64_bcc_tbl
    sub x7, x23, 2
    ldr x1, [x6, x7, lsl 3]
    mov x0, x19
    mov x2, 1
    mov x3, x22
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    mov x1, x24
    mov x2, x22
    bl ext_aop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x22
    bl ext_emit_stmt
    b .ret

.a_cbz:
    adr x1, ext_mn_cbz
    b .a_cb_go
.a_cbnz:
    adr x1, ext_mn_cbnz
.a_cb_go:
    mov x0, x19
    mov x2, 2
    mov x3, x22
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    ldr x7, [x20, EG_REG]
    mov x1, a64_enc.RCLS_X
    mov x6, a64_enc.RCLS_W
    tst x7, 0x100
    csel x1, x6, x1, ne
    and x2, x7, 0xFF
    mov x3, x22
    bl ext_aop_reg
    add x0, x5, a64_enc.AI_OPS + a64_enc.AO_SIZE
    mov x1, x24
    mov x2, x22
    bl ext_aop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x22
    bl ext_emit_stmt
.ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// emit_direct_match_br(x0=ctx, x1=reg, x2=is_zero, x3=case_expr, x4=target_expr, x5=line)
// Direct dispatch: branches directly to explicit target_expr when reg == case_val (0 skip/exit jumps)
ext_emit_direct_match_br:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // ctx
    mov x20, x1                 // reg
    mov x21, x2                 // is_zero
    mov x22, x3                 // case_expr
    mov x23, x4                 // target_expr
    mov x24, x5                 // line

    ldr x6, [x28, sapphire.ST_ARCH]
    cmp x6, sapphire.ARCH_AARCH64
    b.eq .a64

    // x86-64: test r, r (if zero) or cmp r, case_expr; then jz target_expr
    cbz x21, .x_cmp
    mov x0, x19
    adr x1, ext_mn_test
    mov x2, 2
    mov x3, x24
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    mov x1, x86_enc.XR_GP64
    mov x2, x20
    mov x3, x24
    bl ext_xop_reg
    add x0, x5, x86_enc.XI_OPS + x86_enc.XO_SIZE
    mov x1, x86_enc.XR_GP64
    mov x2, x20
    mov x3, x24
    bl ext_xop_reg
    mov x0, x19
    mov x1, x5
    mov x2, x24
    bl ext_emit_stmt
    b .x_jz
.x_cmp:
    mov x0, x19
    adr x1, ext_mn_cmp
    mov x2, 2
    mov x3, x24
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    mov x1, x86_enc.XR_GP64
    mov x2, x20
    mov x3, x24
    bl ext_xop_reg
    add x0, x5, x86_enc.XI_OPS + x86_enc.XO_SIZE
    mov x1, x22
    mov x2, x24
    bl ext_xop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x24
    bl ext_emit_stmt
.x_jz:
    mov x0, x19
    adr x1, ext_mn_jz
    mov x2, 1
    mov x3, x24
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    mov x1, x23
    mov x2, x24
    bl ext_xop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x24
    bl ext_emit_stmt
    b .ret

.a64:
    cbz x21, .a_cmp
    mov x0, x19
    adr x1, ext_mn_cbz
    mov x2, 2
    mov x3, x24
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    mov x1, a64_enc.RCLS_X
    mov x2, x20
    mov x3, x24
    bl ext_aop_reg
    add x0, x5, a64_enc.AI_OPS + a64_enc.AO_SIZE
    mov x1, x23
    mov x2, x24
    bl ext_aop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x24
    bl ext_emit_stmt
    b .ret
.a_cmp:
    mov x0, x19
    adr x1, ext_mn_cmp
    mov x2, 2
    mov x3, x24
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    mov x1, a64_enc.RCLS_X
    mov x2, x20
    mov x3, x24
    bl ext_aop_reg
    add x0, x5, a64_enc.AI_OPS + a64_enc.AO_SIZE
    mov x1, x22
    mov x2, x24
    bl ext_aop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x24
    bl ext_emit_stmt
    mov x0, x19
    adr x1, ext_mn_beq
    mov x2, 1
    mov x3, x24
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    mov x1, x23
    mov x2, x24
    bl ext_aop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x24
    bl ext_emit_stmt
.ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// ---- Private Label Helpers ----

// new_priv(x0=ctx, x1=line) -> x0=sym_idx
ext_new_priv:
    mov x2, x1
    ldr x1, [x0, EC_FILE]
    ldr x0, [x0, EC_MOD]
    b core.create_priv_label

// place_priv(x0=ctx, x1=sym_idx, x2=line)
ext_place_priv:
    mov x5, x2                  // line
    ldr x4, [x0, EC_FILE]
    ldr x3, [x0, EC_BITS]
    ldr x2, [x0, EC_SCOPE_PTR]
    ldr x2, [x2]                // cur_scope
    ldr x6, [x0, EC_MOD]
    mov x0, x1                  // sym_idx
    mov x1, x6                  // mod
    b core.place_priv_label

// ---- Guard Parser ----
// parse_guard(x0=ctx, x1=guard_ptr, x2=stop_kw_or_0, x3=line) -> x0=ok
ext_parse_guard:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]
    mov x19, x0                 // ctx
    mov x20, x1                 // guard_ptr
    mov x21, x2                 // stop_kw (0 or "then"/"do")
    mov x22, x3                 // line

    str xzr, [x20, EG_KIND]
    str xzr, [x20, EG_REG]
    str xzr, [x20, EG_RHS_REG]
    str xzr, [x20, EG_RHS_VAL]

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_guard
    ldr x4, [x0, sapphire.TK_KIND]

    // Negated flag guard: ~flags.{z,c,n,v}
    cmp x4, sapphire.TOK_TILDE
    b.ne .not_nflag
    ldr x5, [x19, EC_PORTABLE]
    cbnz x5, .err_port_flag
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .err_flag
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_flag
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, ext_kw_flags
    bl sys.streq
    cbz x0, .err_flag
    mov x0, x19
    mov x1, 2
    bl ext_peek_tok
    cbz x0, .err_flag
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT
    b.ne .err_flag
    mov x0, x19
    mov x1, 3
    bl ext_peek_tok
    cbz x0, .err_flag
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_flag
    ldr x23, [x0, sapphire.TK_TEXT]
    mov x0, x19
    mov x1, 4
    bl ext_adv
    mov x24, GK_NFZ             // base kind for negated flags
    b .match_flag_bit

.not_nflag:
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_guard
    ldr x23, [x0, sapphire.TK_TEXT] // first ident

    // Positive flag guard: flags.{z,c,n,v}
    mov x0, x23
    adr x1, ext_kw_flags
    bl sys.streq
    cbz x0, .try_reg_cmp
    ldr x5, [x19, EC_PORTABLE]
    cbnz x5, .err_port_flag

    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .err_flag
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT
    b.ne .err_flag
    mov x0, x19
    mov x1, 2
    bl ext_peek_tok
    cbz x0, .err_flag
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_flag
    ldr x23, [x0, sapphire.TK_TEXT]
    mov x0, x19
    mov x1, 3
    bl ext_adv
    mov x24, GK_FZ              // base kind for positive flags

.match_flag_bit:
    mov x0, x23
    adr x1, ext_kw_fz
    bl sys.streq
    cbnz x0, .fl_z
    mov x0, x23
    adr x1, ext_kw_fc
    bl sys.streq
    cbnz x0, .fl_c
    mov x0, x23
    adr x1, ext_kw_fn
    bl sys.streq
    cbnz x0, .fl_n
    mov x0, x23
    adr x1, ext_kw_fv
    bl sys.streq
    cbnz x0, .fl_v
    b .err_flag
.fl_z:
    str x24, [x20, EG_KIND]
    b .chk_stop
.fl_c:
    add x24, x24, 1
    str x24, [x20, EG_KIND]
    b .chk_stop
.fl_n:
    add x24, x24, 2
    str x24, [x20, EG_KIND]
    b .chk_stop
.fl_v:
    add x24, x24, 3
    str x24, [x20, EG_KIND]
    b .chk_stop

.try_reg_cmp:
    mov x0, x19
    mov x1, x23
    bl ext_resolve_reg
    cmp x0, 0
    b.lt .try_reg_miss
    mov x24, x0                 // lhs reg
    mov x0, x19
    mov x1, 1
    bl ext_check_w32
    cmp x0, 0
    b.lt .err_guard
    cbz x0, .lhs_w64
    orr x24, x24, 0x100
    str x24, [x20, EG_REG]
    mov x0, x19
    mov x1, 3
    bl ext_adv
    b .lhs_done
.lhs_w64:
    str x24, [x20, EG_REG]
    // Consume LHS reg
    mov x0, x19
    mov x1, 1
    bl ext_adv
.lhs_done:

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_guard
    ldr x24, [x0, sapphire.TK_KIND] // op kind

    cmp x24, sapphire.TOK_EQEQ
    b.eq .op_eq_ne
    cmp x24, sapphire.TOK_NEQ
    b.eq .op_eq_ne
    cmp x24, sapphire.TOK_LT
    b.eq .op_ord
    cmp x24, sapphire.TOK_LE
    b.eq .op_ord
    cmp x24, sapphire.TOK_GT
    b.eq .op_ord
    cmp x24, sapphire.TOK_GE
    b.eq .op_ord
    b .err_guard

.op_eq_ne:
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume == or ~=

    // Fast path: literal 0 immediately followed by terminator -> GK_Z / GK_NZ
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_guard
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_INT
    b.ne .eq_general
    ldr x5, [x0, sapphire.TK_LO]
    ldr x6, [x0, sapphire.TK_HI]
    orr x5, x5, x6
    cbnz x5, .eq_general
    mov x0, x19
    mov x1, 1
    bl ext_is_guard_term
    cbz x0, .eq_general
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume literal 0
    mov x5, GK_NZ
    mov x6, GK_Z
    cmp x24, sapphire.TOK_EQEQ
    csel x5, x6, x5, eq
    str x5, [x20, EG_KIND]
    b .chk_stop

.eq_general:
    mov x5, GK_CMP_NE
    mov x6, GK_CMP_EQ
    cmp x24, sapphire.TOK_EQEQ
    csel x5, x6, x5, eq
    str x5, [x20, EG_KIND]
    b .parse_rhs

.op_ord:
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume <, <=, >, >=
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_sign
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_sign
    ldr x25, [x0, sapphire.TK_TEXT]
    mov x0, x25
    adr x1, ext_kw_u
    bl sys.streq
    cbnz x0, .ord_u
    mov x0, x25
    adr x1, ext_kw_s
    bl sys.streq
    cbnz x0, .ord_s
    b .err_sign
.ord_u:
    mov x25, GK_CMP_ULT
    b .ord_set
.ord_s:
    mov x25, GK_CMP_SLT
.ord_set:
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume 'u' or 's'
    cmp x24, sapphire.TOK_LT
    b.eq .ord_store
    add x25, x25, 1
    cmp x24, sapphire.TOK_LE
    b.eq .ord_store
    add x25, x25, 1
    cmp x24, sapphire.TOK_GT
    b.eq .ord_store
    add x25, x25, 1
.ord_store:
    str x25, [x20, EG_KIND]

.parse_rhs:
    mov x0, x19
    mov x1, 0
    bl ext_is_guard_term
    cbnz x0, .err_guard

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_guard
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .rhs_expr
    ldr x25, [x0, sapphire.TK_TEXT]
    mov x0, x19
    mov x1, x25
    bl ext_resolve_reg
    cmp x0, 0
    b.lt .rhs_ident_miss
    mov x25, x0                 // rhs reg
    mov x0, x19
    mov x1, 1
    bl ext_check_w32
    cmp x0, 0
    b.lt .err_guard
    mov x24, x0                 // rhs_w32 (0 or 1)
    mov x1, 1
    mov x6, 3
    cmp x24, 0
    csel x1, x6, x1, ne         // adv_n = rhs_w32 ? 3 : 1
    stp x1, x24, [sp, -16]!
    mov x0, x19
    bl ext_is_guard_term
    ldp x1, x24, [sp], 16
    cbz x0, .rhs_not_term
    // Check width match with LHS
    ldr x6, [x20, EG_REG]
    lsr x6, x6, 8
    and x6, x6, 1
    cmp x6, x24
    b.ne .err_guard
    mov x0, x19
    bl ext_adv                  // x1 = adv_n
    mov x4, 1
    str x4, [x20, EG_RHS_REG]
    str x25, [x20, EG_RHS_VAL]
    b .chk_stop
.rhs_not_term:
    cbnz x24, .err_guard
    b .rhs_expr
.rhs_ident_miss:
    mov x0, x19
    mov x1, x25
    mov x2, x22
    bl ext_check_unmapped_pin
    cbnz x0, .fail
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .rhs_expr
    mov x0, x25
    bl ext_is_any_arch_reg
    cbnz x0, .err_port_phys

.rhs_expr:
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    bl expr.parse
    cbz x0, .fail
    mov x25, x0
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .rhs_expr_ok
    mov x0, x19
    mov x1, PCHK_K_ALU          // ALU/cmp immediate: 0..4095
    mov x2, x25
    mov x3, 0
    mov x4, 0
    mov x5, 0
    mov x6, x22
    bl ext_record_port_check
.rhs_expr_ok:
    str xzr, [x20, EG_RHS_REG]
    str x25, [x20, EG_RHS_VAL]

.chk_stop:
    cbz x21, .need_eol
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_stop
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_stop
    ldr x0, [x0, sapphire.TK_TEXT]
    mov x1, x21
    bl sys.streq
    cbz x0, .err_stop
    mov x0, x19
    mov x1, 1
    bl ext_adv
.need_eol:
    mov x0, x19
    bl ext_expect_eol
    mov x0, 1
    b .ret

.try_reg_miss:
    mov x0, x19
    mov x1, x23
    mov x2, x22
    bl ext_check_unmapped_pin
    cbnz x0, .fail
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .err_alias
    mov x0, x23
    bl ext_is_any_arch_reg
    cbnz x0, .err_port_phys
    b .err_alias
.err_port_flag:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_port_flag
    bl ext_err
    b .fail
.err_port_phys:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_port_phys
    bl ext_err
    b .fail
.err_flag:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_bad_flag
    bl ext_err
    b .fail
.err_alias:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_unk_alias
    bl ext_err
    b .fail
.err_sign:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_cmp_sign
    bl ext_err
    b .fail
.err_stop:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_guard_kw
    bl ext_err
    b .fail
.err_guard:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_bad_guard
    bl ext_err
.fail:
    mov x0, x19
    bl ext_skip_eol
    mov x0, 0
.ret:
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// ---- Statement Parsers Inside `do ... end` ----

// parse_let(x0=ctx, x1=line)   // let name @ reg (, name @ reg)*
ext_parse_let:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x1, 1
    bl ext_adv                  // consume 'let'

.pair:
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_syn
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_syn
    ldr x21, [x0, sapphire.TK_TEXT] // alias name

    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .err_syn
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_AT
    b.ne .err_syn

    mov x0, x19
    mov x1, 2
    bl ext_peek_tok
    cbz x0, .err_syn
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_syn
    ldr x22, [x0, sapphire.TK_TEXT] // reg name or "abi"

    // Check `let name @ abi.<role>`
    mov x0, x22
    adr x1, ext_kw_abi
    bl sys.streq
    cbz x0, .let_phys
    mov x0, x19
    mov x1, 3
    bl ext_peek_tok
    cbz x0, .let_phys
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT
    b.ne .let_phys
    mov x0, x19
    mov x1, 4
    bl ext_peek_tok
    cbz x0, .err_reg
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_reg
    ldr x22, [x0, sapphire.TK_TEXT] // role name
    mov x0, x19
    mov x1, 5
    bl ext_adv
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .let_abi_res
    mov x0, x22
    bl ext_is_portable_role
    cbz x0, .err_port_role
.let_abi_res:
    mov x0, x22
    bl core_abi.abi_resolve_role
    cmp x0, 1                   // must resolve to a single GP register
    b.ne .let_abi_bad
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .let_abi_ok
    stp x1, xzr, [sp, -16]!
    ldr x0, [x28, sapphire.ST_ABI]
    bl core_abi.pin_find_by_reg
    ldp x1, xzr, [sp], 16
    cbz x0, .let_abi_ok
    ldr x4, [x0, core_abi.PIN_NAME]
    mov x2, x1
    ldr x0, [x19, EC_FILE]
    mov x1, x20
    mov x3, x22
    bl core_abi.err_pin_reserved
    mov x0, x19
    bl ext_skip_eol
    b .ret
.let_abi_ok:
    mov x2, x1
    b .let_do_bind
.let_abi_bad:
    ldr x4, [x19, EC_PORTABLE]
    cbnz x4, .err_port_role
    b .err_reg

.let_phys:
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .let_phys_native
    mov x0, x22
    bl core_abi.pin_find
    cbz x0, .err_port_phys
    bl core_abi.pin_active_reg
    cmp x0, 0
    b.lt .let_phys_pin_unmap
    mov x2, x0
    ldr x0, [x19, EC_FILE]
    mov x1, x20
    mov x3, 0
    mov x4, x22
    bl core_abi.err_pin_reserved
    mov x0, x19
    bl ext_skip_eol
    b .ret
.let_phys_pin_unmap:
    ldr x0, [x19, EC_FILE]
    mov x1, x20
    mov x2, x22
    bl core_abi.err_pin_unmapped
    mov x0, x19
    bl ext_skip_eol
    b .ret
.let_phys_native:
    mov x0, x19
    mov x1, 3
    bl ext_adv

    mov x0, x22
    bl ext_parse_elig_reg
    cmp x0, 0
    b.lt .err_reg
    mov x2, x0
.let_do_bind:
    mov x0, x19
    mov x1, x21
    mov x3, x20
    bl ext_bind_alias

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .done_eol
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .done_eol
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume ','
    b .pair

.done_eol:
    mov x0, x19
    bl ext_expect_eol
    b .ret

.err_port_role:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_role
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
    b .ret
.err_port_phys:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_phys
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
    b .ret
.err_reg:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_bad_reg
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
    b .ret
.err_syn:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_bad_let
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// parse_mem_access(x0=ctx, x1=line) -> x0=ok, x1=width, x2=ptr_reg, x3=off_expr_or_0, x4=idx_reg(-1 if none), x5=(is_signed<<8)|scale
// Expects current token to be mem8/mem16/mem32/mem64 or smem8/smem16/smem32
ext_parse_mem_access:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    mov x19, x0                 // ctx
    mov x20, x1                 // line
    mov x26, -1                 // idx_reg = -1
    mov x27, 0                  // (is_signed << 8) | scale

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .fail
    ldr x0, [x0, sapphire.TK_TEXT]
    bl ext_mem_width
    cbz x0, .fail
    mov x21, x0                 // width
    lsl x27, x1, 8              // is_signed << 8
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume memW/smemW

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .fail
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_LBRACKET
    b.ne .fail
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume '['

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .fail
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .fail
    ldr x1, [x0, sapphire.TK_TEXT]
    mov x25, x1
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .base_reg_res
    mov x0, x25
    adr x1, ext_kw_stack
    bl sys.streq
    cbz x0, .base_reg_res
    ldr x4, [x19, EC_FRAME]
    cbz x4, .fail_no_frame
    mov x22, 4                  // x86-64 RSP
    ldr x5, [x28, sapphire.ST_ARCH]
    cmp x5, sapphire.ARCH_AARCH64
    mov x6, 31                  // AArch64 SP
    csel x22, x6, x22, eq
    orr x27, x27, 0x10000       // is_stack_base = 1
    b .base_adv
.base_reg_res:
    mov x0, x19
    mov x1, x25
    bl ext_resolve_reg
    cmp x0, 0
    b.lt .fail_base_reg
    mov x22, x0                 // ptr_reg
.base_adv:
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume ptr reg

    mov x23, 0                  // off_expr = NULL
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .fail
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_PLUS
    b.eq .chk_idx_or_plus
    cmp x4, sapphire.TOK_MINUS
    b.ne .expect_rbr
    mov x24, 1                  // is_sub = 1
    b .parse_off
.chk_idx_or_plus:
    tst x27, 0x10000            // stack base only allows constant offset
    b.ne .off_plus
    // Check if `+ idx_reg [* scale]` (where idx_reg is a reg/alias and NOT followed by '.')
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .off_plus
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .off_plus
    ldr x25, [x0, sapphire.TK_TEXT]
    mov x0, x19
    mov x1, 2
    bl ext_peek_tok
    cbz x0, .try_idx_reg
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT
    b.eq .off_plus              // mod.CONST or Struct.field -> constant displacement
.try_idx_reg:
    mov x0, x19
    mov x1, x25
    bl ext_resolve_reg
    cmp x0, 0
    b.ge .idx_reg_ok
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .off_plus
    mov x0, x19
    mov x1, x25
    mov x2, x20
    bl ext_check_unmapped_pin
    cbnz x0, .fail_nodup
    mov x0, x25
    bl ext_is_any_arch_reg
    cbnz x0, .fail_idx_phys
    mov x0, x25
    adr x1, ext_kw_stack
    bl sys.streq
    cbnz x0, .fail
    b .off_plus                 // non-register ident -> constant displacement
.idx_reg_ok:
    mov x26, x0                 // idx_reg
    mov x0, x19
    mov x1, 2
    bl ext_adv                  // consume '+' and idx_reg
    mov x4, 1                   // default scale = 1
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .idx_chk_scale
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_STAR
    b.ne .idx_chk_scale
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume '*'
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .fail
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_INT
    b.ne .fail
    ldr x4, [x0, sapphire.TK_LO]
    ldr x5, [x0, sapphire.TK_HI]
    cbnz x5, .fail
    cmp x4, 1
    b.eq .idx_sc_adv
    cmp x4, 2
    b.eq .idx_sc_adv
    cmp x4, 4
    b.eq .idx_sc_adv
    cmp x4, 8
    b.ne .fail
.idx_sc_adv:
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume scale literal
    ldr x4, [sp], 16
.idx_chk_scale:
    // On AArch64 (and in portable blocks on all targets), single-instruction scaled register offset supports scale == 1 or scale == width
    ldr x5, [x19, EC_PORTABLE]
    cbnz x5, .idx_chk_w
    ldr x5, [x28, sapphire.ST_ARCH]
    cmp x5, sapphire.ARCH_AARCH64
    b.ne .idx_store_sc
.idx_chk_w:
    cmp x4, 1
    b.eq .idx_store_sc
    cmp x4, x21
    b.ne .fail
.idx_store_sc:
    orr x27, x27, x4
    b .expect_rbr
.off_plus:
    mov x0, x19
    bl ext_cur_tok
    mov x24, 0                  // is_sub = 0
.parse_off:
    ldr x25, [x0, sapphire.TK_LINE]
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume '+' or '-'
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    bl expr.parse
    cbz x0, .fail_nodup
    cbz x24, .off_done
    mov x1, x0
    mov x0, sapphire.TOK_MINUS
    mov x2, x25
    ldr x3, [x19, EC_FILE]
    bl expr.make_unary
.off_done:
    mov x23, x0

.expect_rbr:
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .fail
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_RBRACKET
    b.ne .fail
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume ']'

    tst x27, 0x10000
    b.eq .mem_ok
    bic x27, x27, 0x10000
    ldr x4, [x19, EC_FRAME]
    ldr x5, [x4, frames.FR_OUTARGS_SZ]
    ldr x6, [x4, frames.FR_LOCALS_SZ]
    add x5, x5, x6              // limit = outargs + locals
    cbnz x23, .rec_stk_mem
    cmp x21, x5                 // offset == 0: check width <= limit
    b.hi .fail_stack_oob
    b .mem_ok
.rec_stk_mem:
    mov x0, x19
    mov x1, PCHK_K_SMEM
    mov x2, x23                 // off Expr*
    mov x3, 0
    mov x4, x21                 // access_bytes
    mov x6, x20                 // line
    bl ext_record_port_check
.mem_ok:
    mov x0, 1
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x26
    mov x5, x27
    b .ret

.fail_no_frame:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_stack
    bl ext_err
    b .fail_nodup
.fail_stack_oob:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_spill
    bl ext_err
    b .fail_nodup
.fail_idx_phys:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_phys
    bl ext_err
    b .fail_nodup

.fail_base_reg:
    mov x0, x19
    mov x1, x25
    mov x2, x20
    bl ext_check_unmapped_pin
    cbnz x0, .fail_nodup
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .fail_alias
    mov x0, x25
    bl ext_is_any_arch_reg
    cbz x0, .fail_alias
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_phys
    bl ext_err
    b .fail_nodup
.fail_alias:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_unk_alias
    bl ext_err
    b .fail_nodup
.fail:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_bad_mem
    bl ext_err
.fail_nodup:
    mov x0, 0
    mov x1, 0
    mov x2, 0
    mov x3, 0
    mov x4, -1
    mov x5, 0
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// parse_store(x0=ctx, x1=width, x2=line)   // memW[p {+- off | + idx [* S]}] = s
ext_parse_store:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]
    mov x19, x0
    mov x20, x2                 // line

    mov x1, x20
    bl ext_parse_mem_access
    cbz x0, .skip_ret
    tst x5, 0x100               // reject smemW[...] = s
    b.ne .err_syn
    mov x21, x1                 // width
    mov x22, x2                 // base reg
    mov x23, x3                 // off Expr*
    mov x24, x4                 // idx_reg
    mov x25, x5                 // scale

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_syn
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EQ
    b.ne .err_syn
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume '='

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_syn
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_syn
    ldr x1, [x0, sapphire.TK_TEXT]
    str x1, [sp, -16]!          // save ident name
    mov x0, x19
    bl ext_resolve_reg
    ldr x1, [sp], 16
    cmp x0, 0
    b.lt .err_src_miss
    str x0, [sp, -16]!          // save src reg
    mov x0, x19
    mov x1, 1
    bl ext_check_w32
    cmp x0, 0
    b.lt .err_src_pop
    cbz x0, .st_src_w64
    cmp x21, 8                  // cannot store :32 view into mem64
    b.eq .err_src_pop
    mov x0, x19
    mov x1, 3
    bl ext_adv                  // consume src ':32'
    b .st_src_eol
.st_src_w64:
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume src
.st_src_eol:
    mov x0, x19
    bl ext_expect_eol

    ldr x2, [sp], 16            // src reg
    mov x0, x19
    mov x1, x22                 // base reg
    mov x3, x21                 // width
    mov x4, x20                 // line
    mov x5, x23                 // off Expr*
    mov x6, x24                 // idx_reg
    mov x7, x25                 // scale
    bl ext_emit_store
    b .ret

.err_src_pop:
    add sp, sp, 16
    b .err_syn
.err_src_miss:
    str x1, [sp, -16]!
    mov x0, x19
    mov x2, x20
    bl ext_check_unmapped_pin
    ldr x1, [sp], 16
    cbnz x0, .skip_ret
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .err_alias
    mov x0, x1
    bl ext_is_any_arch_reg
    cbz x0, .err_alias
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_phys
    bl ext_err
    b .skip_ret
.err_alias:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_unk_alias
    bl ext_err
    b .skip_ret
.err_syn:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_bad_store
    bl ext_err
.skip_ret:
    mov x0, x19
    bl ext_skip_eol
.ret:
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// parse_binop_rhs(x0=ctx, x1=dst_reg, x2=op_tok_kind, x3=line)
// Current token is the RHS operand. Consumes operand + expects EOL and emits instruction.
ext_parse_binop_rhs:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // ctx
    mov x20, x1                 // dst_reg
    mov x21, x2                 // op_tok
    mov x22, x3                 // line
    mov x24, 0                  // rhs_w32 = 0

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_rhs
    mov x23, x0                 // rhs2 token*
    ldr x4, [x23, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_NEWLINE
    b.eq .err_rhs
    cmp x4, sapphire.TOK_EOF
    b.eq .err_rhs

    // For PLUS / MINUS with an identifier that is NOT a single reg/alias (e.g., mod.CONST or Struct.SIZE),
    // parse a full constant expression before consuming!
    cmp x21, sapphire.TOK_PLUS
    b.eq .chk_addsub_const
    cmp x21, sapphire.TOK_MINUS
    b.eq .chk_addsub_const
    cmp x21, sapphire.TOK_AMP
    b.eq .chk_log_const
    cmp x21, sapphire.TOK_PIPE
    b.eq .chk_log_const
    cmp x21, sapphire.TOK_TILDE
    b.eq .chk_log_const
    cmp x21, sapphire.TOK_SHL
    b.eq .chk_shift_const
    cmp x21, sapphire.TOK_SHR
    b.eq .chk_shift_const
    cmp x21, sapphire.TOK_ASHREQ
    b.ne .adv_single
.chk_shift_const:
    ldr x5, [x19, EC_PORTABLE]
    cbz x5, .adv_single
    cmp x4, sapphire.TOK_INT
    b.ne .sh_chk_reg
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    bl ext_is_eol
    cbnz x0, .adv_single
    b .sh_const_expr
.sh_chk_reg:
    cmp x4, sapphire.TOK_IDENT
    b.ne .sh_const_expr
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    bl ext_is_eol
    cbz x0, .sh_const_expr
    mov x0, x19
    ldr x1, [x23, sapphire.TK_TEXT]
    bl ext_resolve_reg
    cmp x0, 0
    b.ge .err_sh_skip
    mov x0, x19
    ldr x1, [x23, sapphire.TK_TEXT]
    mov x2, x22
    bl ext_check_unmapped_pin
    cbnz x0, .skip_ret
    ldr x0, [x23, sapphire.TK_TEXT]
    bl ext_is_any_arch_reg
    cbnz x0, .err_sh_skip
.sh_const_expr:
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    bl expr.parse
    cbz x0, .skip_ret
    str x0, [sp, -16]!
    mov x0, x19
    bl ext_expect_eol
    ldr x3, [sp]
    mov x0, x19
    mov x1, x21
    mov x2, x20
    mov x4, x22
    bl ext_emit_alu_re
    ldr x2, [sp], 16
    mov x0, x19
    mov x1, PCHK_K_SHIFT
    mov x3, 0
    ldr x4, [x19, EC_W32]
    mov x5, 0
    mov x6, x22
    bl ext_record_port_check
    b .ret
.err_sh_skip:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_port_sh
    bl ext_err
    b .skip_ret
.chk_log_const:
    cmp x4, sapphire.TOK_IDENT
    b.ne .log_const_expr
    mov x0, x19
    mov x1, 1
    bl ext_check_w32
    cmp x0, 1
    b.eq .adv_single            // alias:32 -> single reg operand
    cmp x0, 0
    b.lt .err_rhs
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    bl ext_is_eol
    cbz x0, .log_const_expr
    mov x0, x19
    ldr x1, [x23, sapphire.TK_TEXT]
    bl ext_resolve_reg
    cmp x0, 0
    b.ge .adv_single
    ldr x5, [x19, EC_PORTABLE]
    cbz x5, .log_const_expr
    ldr x0, [x23, sapphire.TK_TEXT]
    bl ext_is_any_arch_reg
    cbnz x0, .err_phys_skip
.log_const_expr:
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    bl expr.parse
    cbz x0, .skip_ret
    str x0, [sp, -16]!
    mov x0, x19
    bl ext_expect_eol
    ldr x3, [sp]
    mov x0, x19
    mov x1, x21
    mov x2, x20
    mov x4, x22
    bl ext_emit_alu_re          // x0 = expr_slot
    ldr x2, [sp], 16            // expr
    ldr x5, [x19, EC_PORTABLE]
    cbz x5, .ret
    mov x3, x0                  // slot
    mov x0, x19
    mov x1, PCHK_K_LOG
    ldr x4, [x19, EC_W32]       // aux1 = w32
    mov x5, 0
    mov x6, x22
    bl ext_record_port_check
    b .ret

.chk_addsub_const:
    cmp x4, sapphire.TOK_IDENT
    b.ne .adv_single
    mov x0, x19
    mov x1, 1
    bl ext_check_w32
    cmp x0, 1
    b.eq .adv_single            // alias:32 -> single reg operand
    cmp x0, 0
    b.lt .err_rhs
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    bl ext_is_eol
    cbz x0, .addsub_const_expr
    mov x0, x19
    ldr x1, [x23, sapphire.TK_TEXT]
    bl ext_resolve_reg
    cmp x0, 0
    b.ge .adv_single
    ldr x5, [x19, EC_PORTABLE]
    cbz x5, .addsub_const_expr
    mov x0, x19
    ldr x1, [x23, sapphire.TK_TEXT]
    mov x2, x22
    bl ext_check_unmapped_pin
    cbnz x0, .skip_ret
    ldr x0, [x23, sapphire.TK_TEXT]
    bl ext_is_any_arch_reg
    cbnz x0, .err_phys_skip
.addsub_const_expr:
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    bl expr.parse
    cbz x0, .skip_ret
    str x0, [sp, -16]!
    mov x0, x19
    bl ext_expect_eol
    ldr x3, [sp]
    mov x0, x19
    mov x1, x21
    mov x2, x20
    mov x4, x22
    bl ext_emit_alu_re
    ldr x2, [sp], 16
    ldr x5, [x19, EC_PORTABLE]
    cbz x5, .ret
    mov x0, x19
    mov x1, PCHK_K_ALU          // ALU imm: 0..4095
    mov x3, 0
    mov x4, 0
    mov x5, 0
    mov x6, x22
    bl ext_record_port_check
    b .ret

.skip_ret:
    mov x0, x19
    bl ext_skip_eol
    b .ret

.adv_single:
    ldr x4, [x23, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .adv_one
    mov x0, x19
    mov x1, 1
    bl ext_check_w32
    cmp x0, 0
    b.lt .err_rhs
    mov x24, x0                 // rhs_w32
    cbz x24, .adv_one
    mov x0, x19
    mov x1, 3
    bl ext_adv
    b .adv_eol
.adv_one:
    mov x0, x19
    mov x1, 1
    bl ext_adv
.adv_eol:
    mov x0, x19
    bl ext_expect_eol

    cmp x21, sapphire.TOK_PLUS
    b.eq .op_addsub
    cmp x21, sapphire.TOK_MINUS
    b.eq .op_addsub
    cmp x21, sapphire.TOK_STAR
    b.eq .op_bit
    cmp x21, sapphire.TOK_AMP
    b.eq .op_bit
    cmp x21, sapphire.TOK_PIPE
    b.eq .op_bit
    cmp x21, sapphire.TOK_TILDE
    b.eq .op_bit
    b .op_shift

.op_addsub:
    ldr x4, [x23, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.eq .op_reg
    cmp x4, sapphire.TOK_INT
    b.ne .err_imm
    ldr x5, [x23, sapphire.TK_HI]
    cbnz x5, .err_imm_rng
    ldr x6, [x23, sapphire.TK_LO]
    ldr x7, [x19, EC_PORTABLE]
    cbz x7, .chk_ord_imm
    cmp x6, 4095
    b.hi .err_imm_rng
    b .em_ri
.chk_ord_imm:
    ldr x7, [x28, sapphire.ST_ARCH]
    cmp x7, sapphire.ARCH_AARCH64
    b.eq .chk_a64_imm
    mov x8, 0x7fffffff
    cmp x6, x8
    b.hi .err_imm_rng
    b .em_ri
.chk_a64_imm:
    cmp x6, 4095
    b.ls .em_ri
    tst x6, 0xfff
    b.ne .err_imm_rng
    lsr x8, x6, 12
    cmp x8, 4095
    b.hi .err_imm_rng
.em_ri:
    mov x0, x19
    mov x1, x21
    mov x2, x20
    mov x3, x6
    mov x4, x22
    bl ext_emit_alu_ri
    b .ret

.op_bit:
    ldr x4, [x23, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_rhs_noskip
.op_reg:
    mov x0, x19
    ldr x1, [x23, sapphire.TK_TEXT]
    bl ext_resolve_reg
    cmp x0, 0
    b.lt .op_reg_miss
    ldr x5, [x19, EC_PORTABLE]
    cbz x5, .op_reg_go
    ldr x6, [x19, EC_W32]
    cmp x6, x24
    b.ne .err_rhs_noskip
.op_reg_go:
    mov x3, x0
    mov x0, x19
    mov x1, x21
    mov x2, x20
    mov x4, x22
    bl ext_emit_alu_rr
    b .ret
.op_reg_miss:
    mov x0, x19
    ldr x1, [x23, sapphire.TK_TEXT]
    mov x2, x22
    bl ext_check_unmapped_pin
    cbnz x0, .ret
    ldr x5, [x19, EC_PORTABLE]
    cbz x5, .err_unk_alias
    ldr x0, [x23, sapphire.TK_TEXT]
    bl ext_is_any_arch_reg
    cbnz x0, .err_phys_noskip
    b .err_unk_alias

.op_shift:
    ldr x4, [x23, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_INT
    b.ne .err_sh
    ldr x5, [x23, sapphire.TK_HI]
    cbnz x5, .err_sh
    ldr x6, [x23, sapphire.TK_LO]
    ldr x7, [x19, EC_PORTABLE]
    cbz x7, .sh_ord
    cbz x6, .err_sh             // portable: count 1..width-1
    mov x8, 63
    mov x9, 31
    ldr x10, [x19, EC_W32]
    cmp x10, 0
    csel x8, x9, x8, ne
    cmp x6, x8
    b.hi .err_sh
    b .sh_emit
.sh_ord:
    cmp x6, 63
    b.hi .err_sh
.sh_emit:
    mov x0, x19
    mov x1, x21
    mov x2, x20
    mov x3, x6
    mov x4, x22
    bl ext_emit_alu_ri
    b .ret

.err_phys_skip:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_port_phys
    bl ext_err
    b .skip_ret
.err_phys_noskip:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_port_phys
    bl ext_err
    b .ret
.err_unk_alias:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_unk_alias
    bl ext_err
    b .ret
.err_imm:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_bad_imm
    bl ext_err
    b .ret
.err_imm_rng:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_imm_rng
    bl ext_err
    b .ret
.err_sh:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_bad_sh
    adr x3, ext_m_port_sh
    ldr x4, [x19, EC_PORTABLE]
    cmp x4, 0
    csel x2, x3, x2, ne
    bl ext_err
    b .ret
.err_rhs_noskip:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_bad_rhs
    bl ext_err
    b .ret
.err_rhs:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_bad_rhs
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
.ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ext_record_expand_note(x0=file, x1=line, x2=phys_reg)
// Records an elided `:=` note for `--expand` (only when ST_SHOW_EXPAND != 0).
ext_record_expand_note:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    ldr x4, [x28, sapphire.ST_SHOW_EXPAND]
    cbz x4, .ern_ret
    mov x19, x0                 // file
    mov x20, x1                 // line
    mov x21, x2                 // phys_reg

    ldr x8, [x28, sapphire.ST_EXPAND_NOTE_LEN]
    ldr x9, [x28, sapphire.ST_EXPAND_NOTE_CAP]
    cmp x8, x9
    b.lt .ern_store
    mov x22, 64
    cbz x9, .ern_alloc
    lsl x22, x9, 1
.ern_alloc:
    mov x11, EN_SIZE
    mul x0, x22, x11
    bl sys.alloc
    mov x23, x0                 // new_buf
    ldr x8, [x28, sapphire.ST_EXPAND_NOTE_LEN]
    cbz x8, .ern_set
    ldr x1, [x28, sapphire.ST_EXPAND_NOTES]
    mov x11, EN_SIZE
    mul x2, x8, x11
    mov x3, x23
.ern_cp:
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    cbnz x2, .ern_cp
.ern_set:
    str x23, [x28, sapphire.ST_EXPAND_NOTES]
    str x22, [x28, sapphire.ST_EXPAND_NOTE_CAP]
.ern_store:
    ldr x22, [x28, sapphire.ST_ACT_REG]
    cmp x22, 0
    b.lt .ern_top_stmt
    mov x0, x22
    bl core.reg_ptr
    ldr x23, [x0, sapphire.RG_STMT_LEN]
    b .ern_put
.ern_top_stmt:
    ldr x23, [x28, sapphire.ST_STMT_LEN]
.ern_put:
    ldr x8, [x28, sapphire.ST_EXPAND_NOTE_LEN]
    ldr x9, [x28, sapphire.ST_EXPAND_NOTES]
    mov x10, EN_SIZE
    madd x7, x8, x10, x9
    add x8, x8, 1
    str x8, [x28, sapphire.ST_EXPAND_NOTE_LEN]
    str x22, [x7, EN_REG_IDX]
    str x23, [x7, EN_STMT_IDX]
    str x19, [x7, EN_FILE]
    str x20, [x7, EN_LINE]
    str x21, [x7, EN_REG]
.ern_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
align 4

// ext_emit_one_note(x0=ExpandNote*)
ext_emit_one_note:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov w0, '\t'
    bl sys.out_push_byte
    ldr x20, [x28, sapphire.ST_OUT_LEN]       // col_start
    adr x0, .eon_pfx
    bl sys.out_cstr
    ldr x0, [x19, EN_REG]
    mov x1, 0
    bl ext_phys_reg_name
    mov x21, x0
    bl sys.out_cstr
    adr x0, .eon_eq
    bl sys.out_cstr
    mov x0, x21
    bl sys.out_cstr
    // Pad to 28 bytes from col_start
    ldr x2, [x28, sapphire.ST_OUT_LEN]
    sub x2, x2, x20
    mov x1, 28
    cmp x2, x1
    b.ge .eon_span
    sub x1, x1, x2
    mov w0, ' '
    bl sys.out_fill
.eon_span:
    adr x0, .eon_cmt
    bl sys.out_cstr
    ldr x0, [x19, EN_FILE]
    adr x1, .eon_mem
    cbnz x0, .eon_hf
    mov x0, x1
    b .eon_pf
.eon_hf:
    bl debug_info.map_path
.eon_pf:
    bl sys.out_cstr
    mov w0, ':'
    bl sys.out_push_byte
    ldr x0, [x19, EN_LINE]
    bl sys.out_dec
    mov w0, '\n'
    bl sys.out_push_byte
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.eon_pfx: byte "// := elided: ", 0
.eon_eq:  byte 0xe2, 0x89, 0xa1, 0
.eon_cmt: byte " // ", 0
.eon_mem: byte "<mem>", 0
align 4

// ext_flush_notes_at(x0=reg_idx, x1=stmt_idx, x2=printed_flags)
ext_flush_notes_at:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // target reg_idx
    mov x20, x1                 // target stmt_idx
    mov x21, x2                 // printed_flags
    mov x22, 0
    ldr x23, [x28, sapphire.ST_EXPAND_NOTE_LEN]
.efn_lp:
    cmp x22, x23
    b.ge .efn_ret
    ldrb w4, [x21, x22]
    cbnz w4, .efn_nx
    ldr x5, [x28, sapphire.ST_EXPAND_NOTES]
    mov x6, EN_SIZE
    madd x24, x22, x6, x5
    ldr x7, [x24, EN_REG_IDX]
    cmp x7, x19
    b.ne .efn_nx
    ldr x7, [x24, EN_STMT_IDX]
    cmp x7, x20
    b.ne .efn_nx
    mov w4, 1
    strb w4, [x21, x22]
    mov x0, x24
    bl ext_emit_one_note
.efn_nx:
    add x22, x22, 1
    b .efn_lp
.efn_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
align 4

// write_expand_with_notes()
// Interleaves elided `:=` notes with `core_emit.we_emit_one_stmt` for `--expand`.
write_expand_with_notes:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // [sp, 88]=bin_copy, [sp, 96]=bin_len, [sp, 104]=printed_flags
    ldp x19, x20, [x28, sapphire.ST_OUT_BUF]
    str x20, [sp, 96]

    // Snapshot binary bytes into arena before reusing ST_OUT_BUF for stdout text
    mov x0, x20
    bl sys.alloc
    str x0, [sp, 88]
    mov x1, x19
    mov x2, x20
    mov x3, x0
.wen_cp8:
    cmp x2, 8
    b.lo .wen_cp1
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    b .wen_cp8
.wen_cp1:
    cbz x2, .wen_cp_done
    ldrb w4, [x1], 1
    strb w4, [x3], 1
    sub x2, x2, 1
    b .wen_cp1
.wen_cp_done:
    str xzr, [x28, sapphire.ST_OUT_LEN]

    // Allocate zeroed printed_flags[ST_EXPAND_NOTE_LEN]
    ldr x0, [x28, sapphire.ST_EXPAND_NOTE_LEN]
    bl sys.alloc
    str x0, [sp, 104]
    mov x1, 0
    ldr x2, [x28, sapphire.ST_EXPAND_NOTE_LEN]
.wen_zlp:
    cmp x1, x2
    b.ge .wen_zdone
    strb wzr, [x0, x1]
    add x1, x1, 1
    b .wen_zlp
.wen_zdone:
    ldr x8, [x28, sapphire.ST_OUT_FMT]
    cmp x8, sapphire.FMT_ELF64_OBJ
    b.eq .wen_obj

    // Flat binary mode: walk i = 0 .. ST_STMT_LEN (inclusive for trailing notes)
    mov x22, 0
    ldr x23, [x28, sapphire.ST_STMT_LEN]
.wen_lp:
    mov x0, -1
    mov x1, x22
    ldr x2, [sp, 104]
    bl ext_flush_notes_at
    cmp x22, x23
    b.ge .wen_rem
    mov x0, x22
    bl core.stmt_ptr
    ldr x1, [sp, 88]
    ldr x2, [sp, 96]
    ldr x3, [x28, sapphire.ST_ORG]
    bl core_emit.we_emit_one_stmt
    add x22, x22, 1
    b .wen_lp
.wen_rem:
    // Flush any remaining unprinted notes (e.g., from region+emit in raw mode)
    mov x22, 0
    ldr x23, [x28, sapphire.ST_EXPAND_NOTE_LEN]
    ldr x24, [sp, 104]
.wen_remlp:
    cmp x22, x23
    b.ge .wen_flush
    ldrb w4, [x24, x22]
    cbnz w4, .wen_remnx
    ldr x5, [x28, sapphire.ST_EXPAND_NOTES]
    mov x6, EN_SIZE
    madd x0, x22, x6, x5
    bl ext_emit_one_note
.wen_remnx:
    add x22, x22, 1
    b .wen_remlp

    // ELF64 object mode: walk each emitted region's RG_STMTS[0..RG_STMT_LEN]
.wen_obj:
    mov x22, 0
    ldr x23, [x28, sapphire.ST_REG_LEN]
.wen_rlp:
    cmp x22, x23
    b.ge .wen_flush
    mov x0, x22
    bl core.reg_ptr
    mov x24, x0
    ldr x4, [x24, sapphire.RG_EMITTED]
    cbz x4, .wen_rnx
    ldr x25, [x24, sapphire.RG_STMTS]
    ldr x26, [x24, sapphire.RG_STMT_LEN]
    mov x27, 0
.wen_rslp:
    mov x0, x22
    mov x1, x27
    ldr x2, [sp, 104]
    bl ext_flush_notes_at
    cmp x27, x26
    b.ge .wen_rnx
    mov x1, sapphire.SN_SIZE
    madd x0, x27, x1, x25
    ldr x1, [x24, sapphire.RG_DATA_BUF]
    ldr x2, [x24, sapphire.RG_DATA_LEN]
    mov x3, 0
    bl core_emit.we_emit_one_stmt
    add x27, x27, 1
    b .wen_rslp
.wen_rnx:
    add x22, x22, 1
    b .wen_rlp

.wen_flush:
    mov x0, 1
    ldp x1, x2, [x28, sapphire.ST_OUT_BUF]
    cbz x2, .wen_restore
    bl sys.write_fd
.wen_restore:
    ldr x1, [sp, 88]
    ldr x2, [sp, 96]
    ldr x3, [x28, sapphire.ST_OUT_BUF]
    str x2, [x28, sapphire.ST_OUT_LEN]
.wen_rcp8:
    cmp x2, 8
    b.lo .wen_rcp1
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    b .wen_rcp8
.wen_rcp1:
    cbz x2, .wen_ret
    ldrb w4, [x1], 1
    strb w4, [x3], 1
    sub x2, x2, 1
    b .wen_rcp1
.wen_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret
align 4

// ext_parse_elide_copy(x0=ctx, x1=dst_name, x2=line)
// Parses `d := s` and `d:32 := s:32` (static-binding-elided copy).
ext_parse_elide_copy:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // ctx
    mov x20, x1                 // dst_name
    mov x21, x2                 // line

    // Restricted to `do portable` blocks
    ldr x4, [x19, EC_PORTABLE]
    cbnz x4, .ec_port_ok
    mov x0, x19
    mov x1, x21
    adr x2, ext_m_coloneq_np
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
    b .ec_ret
.ec_port_ok:
    mov x0, x19
    mov x1, 2
    mov x4, 4
    ldr x5, [x19, EC_W32]
    cmp x5, 0
    csel x1, x4, x1, ne
    bl ext_adv                  // consume dst [':32'] ':='

    mov x0, x19
    mov x1, x20
    bl ext_resolve_reg
    cmp x0, 0
    b.lt .ec_dst_miss
    mov x22, x0                 // dst_reg

    // RHS must be IDENT (not qualified mod.CONST)
    mov x0, x19
    mov x1, 0
    bl ext_peek_tok
    cbz x0, .ec_err_rhs
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .ec_err_rhs
    ldr x23, [x0, sapphire.TK_TEXT]
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .ec_rhs_res
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT
    b.eq .ec_err_rhs
.ec_rhs_res:
    mov x0, x19
    mov x1, x23
    bl ext_resolve_reg
    cmp x0, 0
    b.lt .ec_rhs_miss
    mov x24, x0                 // src_reg

    // Check matching :32 width
    mov x0, x19
    mov x1, 1
    bl ext_check_w32
    cmp x0, 0
    b.lt .ec_err_rhs
    ldr x5, [x19, EC_W32]
    cmp x0, x5
    b.ne .ec_err_rhs

    mov x1, 1
    mov x4, 3
    cmp x0, 0
    csel x1, x4, x1, ne
    mov x0, x19
    bl ext_adv
    mov x0, x19
    bl ext_expect_eol

    // Elide ONLY for 64-bit self-copy (EC_W32 == 0 && dst == src).
    // 32-bit write zero-extends [63:32] on both aapcs64 and sysv_x64 -> NOT a no-op.
    ldr x5, [x19, EC_W32]
    cbnz x5, .ec_emit
    cmp x22, x24
    b.ne .ec_emit
    ldr x0, [x19, EC_FILE]
    mov x1, x21
    mov x2, x22
    bl ext_record_expand_note
    b .ec_ret
.ec_emit:
    mov x0, x19
    mov x1, x22
    mov x2, x24
    mov x3, x21
    bl ext_emit_copy
    b .ec_ret

.ec_dst_miss:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl ext_check_unmapped_pin
    cbnz x0, .ec_skip
    mov x0, x20
    bl ext_is_any_arch_reg
    cbnz x0, .ec_err_phys
    mov x0, x19
    mov x1, x21
    adr x2, ext_m_bad_dst
    bl ext_err
    b .ec_skip
.ec_rhs_miss:
    mov x0, x19
    mov x1, x23
    mov x2, x21
    bl ext_check_unmapped_pin
    cbnz x0, .ec_skip
    mov x0, x23
    bl ext_is_any_arch_reg
    cbnz x0, .ec_err_phys
    b .ec_err_rhs
.ec_err_phys:
    mov x0, x19
    mov x1, x21
    adr x2, ext_m_port_phys
    bl ext_err
    b .ec_skip
.ec_err_rhs:
    mov x0, x19
    mov x1, x21
    adr x2, ext_m_bad_rhs
    bl ext_err
.ec_skip:
    mov x0, x19
    bl ext_skip_eol
.ec_ret:
    str xzr, [x19, EC_W32]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
align 4

// parse_compound(x0=ctx, x1=dst_name, x2=binop_tok, x3=line)
// Already checked: tok[0]=IDENT(dst_name), [':', 32], compound_op
ext_parse_compound:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // ctx
    mov x20, x1                 // dst_name
    mov x21, x2                 // binop_tok
    mov x22, x3                 // line

    mov x1, 2
    mov x4, 4
    ldr x5, [x19, EC_W32]
    cmp x5, 0
    csel x1, x4, x1, ne
    bl ext_adv                  // consume dst [':32'] + compound op

    mov x0, x19
    mov x1, x20
    bl ext_resolve_reg
    cmp x0, 0
    b.lt .cmp_dst_miss

    mov x1, x0                  // dst_reg
    mov x0, x19
    mov x2, x21
    mov x3, x22
    bl ext_parse_binop_rhs
    b .ret

.cmp_dst_miss:
    mov x0, x19
    mov x1, x20
    mov x2, x22
    bl ext_check_unmapped_pin
    cbnz x0, .cmp_dst_skip
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .err_dst
    mov x0, x20
    bl ext_is_any_arch_reg
    cbz x0, .err_dst
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_port_phys
    bl ext_err
.cmp_dst_skip:
    mov x0, x19
    bl ext_skip_eol
    b .ret
.err_dst:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_bad_dst
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
.ret:
    str xzr, [x19, EC_W32]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// parse_assign(x0=ctx, x1=dst_name, x2=line)
// Already checked: tok[0]=IDENT(dst_name), [':', 32], TOK_EQ
ext_parse_assign:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0                 // ctx
    mov x20, x1                 // dst_name
    mov x21, x2                 // line

    mov x0, x19
    mov x1, 2
    mov x4, 4
    ldr x5, [x19, EC_W32]
    cmp x5, 0
    csel x1, x4, x1, ne
    bl ext_adv                  // consume dst [':32'] '='

    mov x0, x19
    mov x1, x20
    bl ext_resolve_reg
    cmp x0, 0
    b.lt .asg_dst_miss
    mov x22, x0                 // dst_reg

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_rhs
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_NEWLINE
    b.eq .err_rhs
    cmp x4, sapphire.TOK_EOF
    b.eq .err_rhs
    // Case 1c: Unary in-place `d = -d` / `d = ~d` (and `:32` views)
    cmp x4, sapphire.TOK_MINUS
    b.eq .try_unary
    cmp x4, sapphire.TOK_TILDE
    b.eq .try_unary
    cmp x4, sapphire.TOK_IDENT
    b.ne .rhs_imm
    ldr x23, [x0, sapphire.TK_TEXT] // rhs first ident
    b .chk_load

.try_unary:
    mov x25, x4                 // uop (MINUS or TILDE)
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .rhs_imm
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .rhs_imm
    ldr x23, [x0, sapphire.TK_TEXT]
    // If token +2 is '.', this is -mod.CONST / ~mod.CONST -> Case 4 imm
    mov x0, x19
    mov x1, 2
    bl ext_peek_tok
    cbz x0, .un_try_reg
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT
    b.eq .rhs_imm
.un_try_reg:
    mov x0, x19
    mov x1, x23
    bl ext_resolve_reg
    cmp x0, 0
    b.lt .un_reg_miss
    mov x24, x0                 // urhs reg
    mov x0, x19
    mov x1, 2
    bl ext_check_w32
    cmp x0, 0
    b.lt .err_rhs
    mov x26, x0                 // urhs_w32
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .un_w_ok
    ldr x5, [x19, EC_W32]
    cmp x5, x26
    b.ne .err_rhs
.un_w_ok:
    cmp x24, x22
    b.ne .err_unary_inplace
    mov x0, x19
    mov x1, 2
    mov x4, 4
    cmp x26, 0
    csel x1, x4, x1, ne         // consume op + reg [':32']
    bl ext_adv
    mov x0, x19
    bl ext_expect_eol
    mov x0, x19
    mov x1, x25                 // uop
    mov x2, x22                 // dst
    mov x3, x21                 // line
    bl ext_emit_unary
    b .ret
.un_reg_miss:
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .rhs_imm
    mov x0, x23
    bl ext_is_any_arch_reg
    cbnz x0, .err_phys
    b .rhs_imm

.chk_load:

    // Case 1: Load `d = [s]memW[p {+- off | + idx [* S]}]`
    mov x0, x23
    bl ext_mem_width
    cbz x0, .not_load
    // If dst is `:32`, reject mem64 and smemW (sign-extension writes 64 bits)
    ldr x4, [x19, EC_W32]
    cbz x4, .ld_ok_w
    cmp x0, 8
    b.eq .err_rhs
    cbnz x1, .err_rhs
.ld_ok_w:
    mov x0, x19
    mov x1, x21
    bl ext_parse_mem_access
    cbz x0, .skip_ret
    mov x23, x1                 // width
    mov x24, x2                 // ptr_reg
    mov x25, x3                 // off Expr*
    stp x4, x5, [sp, -16]!      // save idx_reg, scale_and_sign
    mov x0, x19
    bl ext_expect_eol
    ldp x6, x7, [sp], 16        // idx_reg, scale_and_sign
    mov x0, x19
    mov x1, x22                 // dst
    mov x2, x24                 // base
    mov x3, x23                 // width
    mov x4, x21                 // line
    mov x5, x25                 // off Expr*
    bl ext_emit_load
    b .ret

.not_load:
    // Case 1b: `d = sext8/16/32(s)` / `d = zext8/16(s)`
    mov x0, x23
    bl ext_extend_kind
    cbz x0, .not_extend
    mov x24, x0                 // width (8/16/32)
    mov x25, x1                 // is_signed (0/1)
    ldr x4, [x19, EC_W32]
    cbz x4, .ext_w_ok
    cbz x25, .ext_w_ok
    cmp x24, 32
    b.eq .err_rhs               // reject d:32 = sext32(s)
.ext_w_ok:
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume sextW/zextW
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_rhs
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_LPAREN
    b.ne .err_rhs
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume '('
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_rhs
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_rhs
    ldr x23, [x0, sapphire.TK_TEXT]
    mov x0, x19
    mov x1, x23
    bl ext_resolve_reg
    cmp x0, 0
    b.lt .ext_src_miss
    mov x26, x0                 // src reg
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume src
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_rhs
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_RPAREN
    b.ne .err_rhs
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume ')'
    mov x0, x19
    bl ext_expect_eol
    mov x0, x19
    mov x1, x22                 // dst
    mov x2, x26                 // src
    mov x3, x24                 // width
    mov x4, x25                 // is_signed
    mov x5, x21                 // line
    bl ext_emit_extend
    b .ret
.ext_src_miss:
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .err_rhs
    mov x0, x23
    bl ext_is_any_arch_reg
    cbnz x0, .err_phys
    b .err_rhs

.not_extend:
    // If next token is '.', this is a qualified constant (mod.CONST) -> Case 4 imm load
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .try_reg
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT
    b.eq .rhs_imm

.try_reg:
    mov x0, x19
    mov x1, x23
    bl ext_resolve_reg
    cmp x0, 0
    b.lt .try_reg_miss          // not a reg/alias -> check phys reg or named const
    mov x24, x0                 // lhs_reg

    mov x0, x19
    mov x1, 1
    bl ext_check_w32
    cmp x0, 0
    b.lt .err_rhs
    mov x26, x0                 // rhs_w32 (0 or 1)
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .rhs_w_ok
    ldr x5, [x19, EC_W32]
    cmp x5, x26
    b.ne .err_rhs
.rhs_w_ok:
    mov x1, 1
    mov x4, 3
    cmp x26, 0
    csel x1, x4, x1, ne         // next_delta = rhs_w32 ? 3 : 1
    // Peek next token: EOL -> copy `d = s`, else binary op
    mov x0, x19
    bl ext_peek_tok
    mov x25, x0
    bl ext_is_eol
    cbz x0, .try_binop

    // Case 2: Copy `d = s` (emits move even if d == s)
    mov x0, x19
    mov x1, 1
    mov x4, 3
    cmp x26, 0
    csel x1, x4, x1, ne
    bl ext_adv
    mov x0, x19
    bl ext_expect_eol
    mov x0, x19
    mov x1, x22
    mov x2, x24
    mov x3, x21
    bl ext_emit_copy
    b .ret

.try_reg_miss:
    mov x0, x19
    mov x1, x23
    mov x2, x21
    bl ext_check_unmapped_pin
    cbnz x0, .skip_ret
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .rhs_imm
    mov x0, x23
    bl ext_is_any_arch_reg
    cbnz x0, .err_phys
    b .rhs_imm

.try_binop:
    // Two-address constraint: lhs reg must match dst reg
    cmp x24, x22
    b.ne .err_twoaddr

    ldr x25, [x25, sapphire.TK_KIND] // op token kind
    cmp x25, sapphire.TOK_PLUS
    b.eq .op_valid
    cmp x25, sapphire.TOK_MINUS
    b.eq .op_valid
    cmp x25, sapphire.TOK_STAR
    b.eq .op_valid
    cmp x25, sapphire.TOK_AMP
    b.eq .op_valid
    cmp x25, sapphire.TOK_PIPE
    b.eq .op_valid
    cmp x25, sapphire.TOK_TILDE
    b.eq .op_valid
    cmp x25, sapphire.TOK_SHL
    b.eq .op_valid
    cmp x25, sapphire.TOK_SHR
    b.ne .err_rhs
.op_valid:
    mov x0, x19
    mov x1, 2
    mov x4, 4
    cmp x26, 0
    csel x1, x4, x1, ne
    bl ext_adv                  // consume lhs [':32'] + op
    mov x0, x19
    mov x1, x22                 // dst_reg
    mov x2, x25                 // op_tok
    mov x3, x21                 // line
    bl ext_parse_binop_rhs
    b .ret

.rhs_imm:
    // Case 4: Immediate / named constant load `d = k` -> single native `mov`
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    bl expr.parse
    cbz x0, .skip_ret
    mov x23, x0                 // imm Expr*
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .imm_ok
    mov x0, x19
    mov x1, PCHK_K_MOV          // d = k: -65536..65535
    mov x2, x23
    mov x3, 0
    mov x4, 0
    mov x5, 0
    mov x6, x21
    bl ext_record_port_check
.imm_ok:
    mov x0, x19
    bl ext_expect_eol
    mov x0, x19
    mov x1, x22                 // dst
    mov x2, x23                 // Expr*
    mov x3, x21                 // line
    bl ext_emit_mov_imm
    b .ret

.asg_dst_miss:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl ext_check_unmapped_pin
    cbnz x0, .skip_ret
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .err_dst
    mov x0, x20
    bl ext_is_any_arch_reg
    cbnz x0, .err_phys
    b .err_dst
.err_phys:
    mov x0, x19
    mov x1, x21
    adr x2, ext_m_port_phys
    bl ext_err
    b .skip_ret
.err_dst:
    mov x0, x19
    mov x1, x21
    adr x2, ext_m_bad_dst
    bl ext_err
    b .skip_ret
.err_twoaddr:
    mov x0, x19
    mov x1, x21
    adr x2, ext_m_twoaddr
    bl ext_err
    b .skip_ret
.err_unary_inplace:
    mov x0, x19
    mov x1, x21
    adr x2, ext_m_unary_inplace
    bl ext_err
    b .skip_ret
.err_rhs:
    mov x0, x19
    mov x1, x21
    adr x2, ext_m_bad_rhs
    bl ext_err
.skip_ret:
    mov x0, x19
    bl ext_skip_eol
.ret:
    str xzr, [x19, EC_W32]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// parse_label_target(x0=ctx, x1=line) -> x0=Expr* (or 0 on error; does NOT consume EOL)
ext_parse_label_target:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_tgt
    mov x21, x0
    ldr x4, [x21, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT_IDENT
    b.eq .g_local
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_tgt

    // Check mod.name
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .g_sym
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT
    b.ne .g_sym
    mov x0, x19
    mov x1, 2
    bl ext_peek_tok
    cbz x0, .err_tgt
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_tgt
    ldr x22, [x0, sapphire.TK_TEXT] // sym_name
    mov x0, x19
    mov x1, 3
    bl ext_adv
    mov x0, sapphire.EXPR_QUAL
    mov x1, x20
    ldr x2, [x19, EC_FILE]
    bl expr.make_node
    ldr x5, [x21, sapphire.TK_TEXT]
    str x5,  [x0, sapphire.EX_A]
    str x22, [x0, sapphire.EX_B]
    b .ret

.g_local:
    mov x0, x19
    mov x1, 1
    bl ext_adv
    mov x0, sapphire.EXPR_LOCAL
    mov x1, x20
    ldr x2, [x19, EC_FILE]
    bl expr.make_node
    ldr x5, [x21, sapphire.TK_TEXT]
    str x5, [x0, sapphire.EX_B]
    b .ret

.g_sym:
    ldr x22, [x21, sapphire.TK_TEXT]
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .g_sym_res
    mov x0, x22
    bl ext_is_any_arch_reg
    cbnz x0, .err_tgt_phys
.g_sym_res:
    mov x0, x22
    bl core.is_reserved
    cbnz x0, .err_tgt
    mov x0, x22
    bl ext_is_syntax_word
    cbnz x0, .err_tgt
    mov x0, x19
    mov x1, x22
    bl ext_find_alias
    cmp x0, 0
    b.ge .err_tgt

    mov x0, x19
    mov x1, 1
    bl ext_adv
    mov x0, sapphire.EXPR_SYM
    mov x1, x20
    ldr x2, [x19, EC_FILE]
    bl expr.make_node
    str x22, [x0, sapphire.EX_B]
    b .ret

.err_tgt_phys:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_phys
    bl ext_err
    mov x0, 0
    b .ret
.err_tgt:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_bad_goto
    bl ext_err
    mov x0, 0
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// parse_invoke(x0=ctx, x1=line) -> emits native `call <target>` (x86-64) or `bl <target>` (AArch64)
ext_parse_invoke:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .inv_adv
    ldr x4, [x19, EC_FRAME]
    cbz x4, .inv_adv
    ldr x5, [x4, frames.FR_CALL_ALIGN]
    cbnz x5, .inv_adv
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_align
    bl ext_err
    b .inv_fail
.inv_adv:
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume 'invoke'
    mov x0, x19
    mov x1, x20
    bl ext_parse_label_target
    cbz x0, .inv_fail
    mov x21, x0                 // target Expr*
    mov x0, x19
    bl ext_expect_eol
    ldr x4, [x28, sapphire.ST_ARCH]
    cmp x4, sapphire.ARCH_AARCH64
    b.eq .inv_a64
    mov x0, x19
    adr x1, ext_mn_call
    mov x2, 1
    mov x3, x20
    bl ext_alloc_x86
    mov x5, x0
    add x0, x5, x86_enc.XI_OPS
    mov x1, x21
    mov x2, x20
    bl ext_xop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x20
    bl ext_emit_stmt
    b .inv_ret
.inv_a64:
    mov x0, x19
    adr x1, ext_mn_bl
    mov x2, 1
    mov x3, x20
    bl ext_alloc_a64
    mov x5, x0
    add x0, x5, a64_enc.AI_OPS
    mov x1, x21
    mov x2, x20
    bl ext_aop_imm
    mov x0, x19
    mov x1, x5
    mov x2, x20
    bl ext_emit_stmt
    b .inv_ret
.inv_fail:
    mov x0, x19
    bl ext_skip_eol
.inv_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// parse_goto(x0=ctx, x1=line)
ext_parse_goto:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    mov x1, 1
    bl ext_adv                  // consume 'goto'
    mov x0, x19
    mov x1, x20
    bl ext_parse_label_target
    cbz x0, .skip_ret
    str x0, [sp, -16]!
    mov x0, x19
    bl ext_expect_eol
    ldr x1, [sp], 16
    mov x0, x19
    mov x2, x20
    bl ext_emit_jump_expr
    b .ret
.skip_ret:
    mov x0, x19
    bl ext_skip_eol
.ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// ---- Structured Control Flow ----

// parse_if(x0=ctx, x1=line)
// if g then A [elseif g_i then A_i]* [else E] end
ext_parse_if:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    // [sp, 64..95] = ExtGuard (32 bytes)
    mov x19, x0                 // ctx
    mov x20, x1                 // line
    mov x1, 1
    bl ext_adv                  // consume 'if'

    // Create exit_lbl (used if elseif/else present)
    mov x0, x19
    mov x1, x20
    bl ext_new_priv
    mov x21, x0                 // exit_lbl
    mov x22, 0                  // had_multi = 0

.arm_guard:
    mov x0, x19
    add x1, sp, 64
    adr x2, ext_kw_then
    mov x3, x20
    bl ext_parse_guard
    cbz x0, .ret

    // Create false_lbl for this arm and emit false branch
    mov x0, x19
    mov x1, x20
    bl ext_new_priv
    mov x24, x0                 // next_lbl
    mov x0, x19
    add x1, sp, 64
    mov x2, x24
    mov x3, x20
    bl ext_emit_false_branch

    // Parse arm body in its own alias scope
    mov x0, x19
    bl ext_push_scope
    mov x0, x19
    mov x1, STOP_END | STOP_ELSEIF | STOP_ELSE
    bl ext_parse_block
    mov x23, x0                 // stop_reason
    mov x0, x19
    bl ext_pop_scope

    cmp x23, STOP_END
    b.eq .end_arm
    cmp x23, STOP_ELSEIF
    b.eq .do_elseif
    cmp x23, STOP_ELSE
    b.eq .do_else
    // EOF / error already reported
    b .ret

.do_elseif:
    mov x22, 1
    // Always emit J(exit_lbl), then place next_lbl, then loop to next guard
    mov x0, x19
    mov x1, x21
    mov x2, x20
    bl ext_emit_jump_priv
    mov x0, x19
    mov x1, x24
    mov x2, x20
    bl ext_place_priv
    b .arm_guard

.do_else:
    mov x22, 1
    mov x0, x19
    mov x1, x21
    mov x2, x20
    bl ext_emit_jump_priv
    mov x0, x19
    mov x1, x24
    mov x2, x20
    bl ext_place_priv

    mov x0, x19
    bl ext_push_scope
    mov x0, x19
    mov x1, STOP_END
    bl ext_parse_block
    mov x0, x19
    bl ext_pop_scope
    // Place exit_lbl
    mov x0, x19
    mov x1, x21
    mov x2, x20
    bl ext_place_priv
    b .ret

.end_arm:
    // Place this arm's false label
    mov x0, x19
    mov x1, x24
    mov x2, x20
    bl ext_place_priv
    // If any earlier arm jumped to exit_lbl, place exit_lbl here too
    cbz x22, .ret
    mov x0, x19
    mov x1, x21
    mov x2, x20
    bl ext_place_priv
.ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// parse_while(x0=ctx, x1=line)
// while g do A end
ext_parse_while:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    // [sp, 48..79] = ExtGuard (32 bytes)
    mov x19, x0
    mov x20, x1
    mov x1, 1
    bl ext_adv                  // consume 'while'

    mov x0, x19
    mov x1, x20
    bl ext_new_priv
    mov x21, x0                 // top_lbl (also continue target)
    mov x0, x19
    mov x1, x20
    bl ext_new_priv
    mov x22, x0                 // exit_lbl (also break target)

    // Place top_lbl before guard
    mov x0, x19
    mov x1, x21
    mov x2, x20
    bl ext_place_priv

    mov x0, x19
    add x1, sp, 48
    adr x2, ext_kw_do
    mov x3, x20
    bl ext_parse_guard
    cbz x0, .ret

    // Emit F(g, exit_lbl)
    mov x0, x19
    add x1, sp, 48
    mov x2, x22
    mov x3, x20
    bl ext_emit_false_branch

    // Push loop & scope, parse body until 'end'
    mov x0, x19
    mov x1, x22                 // break -> exit_lbl
    mov x2, x21                 // continue -> top_lbl
    bl ext_push_loop
    mov x0, x19
    bl ext_push_scope
    mov x0, x19
    mov x1, STOP_END
    bl ext_parse_block
    mov x0, x19
    bl ext_pop_scope
    mov x0, x19
    bl ext_pop_loop

    // Emit J(top_lbl) and place exit_lbl
    mov x0, x19
    mov x1, x21
    mov x2, x20
    bl ext_emit_jump_priv
    mov x0, x19
    mov x1, x22
    mov x2, x20
    bl ext_place_priv
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// parse_repeat(x0=ctx, x1=line)
// repeat A until g
// Body aliases remain visible through `until g`!
// `continue` targets a private test label immediately before `until g`!
ext_parse_repeat:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    // [sp, 64..95] = ExtGuard (32 bytes)
    mov x19, x0
    mov x20, x1
    mov x1, 1
    bl ext_adv                  // consume 'repeat'
    mov x0, x19
    bl ext_expect_eol

    mov x0, x19
    mov x1, x20
    bl ext_new_priv
    mov x21, x0                 // top_lbl
    mov x0, x19
    mov x1, x20
    bl ext_new_priv
    mov x22, x0                 // test_lbl (continue target)
    mov x0, x19
    mov x1, x20
    bl ext_new_priv
    mov x23, x0                 // exit_lbl (break target)

    // Place top_lbl
    mov x0, x19
    mov x1, x21
    mov x2, x20
    bl ext_place_priv

    mov x0, x19
    mov x1, x23                 // break -> exit_lbl
    mov x2, x22                 // continue -> test_lbl
    bl ext_push_loop
    mov x0, x19
    bl ext_push_scope
    mov x0, x19
    mov x1, STOP_UNTIL
    bl ext_parse_block
    mov x24, x0                 // stop_reason
    mov x0, x19
    bl ext_pop_loop

    cmp x24, STOP_UNTIL
    b.ne .pop_and_ret
    mov x20, x1                 // update line to `until` line!

    // Place test_lbl right before `until g`
    mov x0, x19
    mov x1, x22
    mov x2, x20
    bl ext_place_priv

    // Parse guard g with body aliases STILL in scope!
    mov x0, x19
    add x1, sp, 64
    mov x2, 0                   // no stop keyword; expect EOL
    mov x3, x20
    bl ext_parse_guard
    cbz x0, .pop_and_ret

    // Save pre-guard stmt count, emit F(g, top_lbl), and tag emitted `until` insns SN_SUGAR = 2
    bl core.cur_stmt_count
    str x0, [sp, -16]!
    mov x0, x19
    add x1, sp, 64 + 16
    mov x2, x21
    mov x3, x20
    bl ext_emit_false_branch
    ldr x24, [sp], 16           // pre_cnt
    bl core.cur_stmt_count
    mov x4, x0                  // post_cnt
    mov x5, x24
.rep_tag_lp:
    cmp x5, x4
    b.ge .rep_tag_done
    stp x4, x5, [sp, -16]!
    mov x0, x5
    bl core.cur_stmt_ptr
    mov x6, 2                   // SN_SUGAR = 2 uniquely marks repeat-until guard insns
    str x6, [x0, sapphire.SN_SUGAR]
    ldp x4, x5, [sp], 16
    add x5, x5, 1
    b .rep_tag_lp
.rep_tag_done:

    // If collecting advise metadata, snapshot active register aliases onto the branch stmt's SN_ARG3
    ldr x4, [x28, sapphire.ST_COLLECT_ADV]
    cbz x4, .rep_no_adv
    bl core.cur_stmt_count
    cmp x0, x24
    b.le .rep_no_adv
    str x0, [sp, -16]!
    mov x0, x19
    bl ext_snapshot_aliases
    mov x6, x0
    ldr x5, [sp], 16
    sub x0, x5, 1
    bl core.cur_stmt_ptr
    str x6, [x0, sapphire.SN_ARG3]
.rep_no_adv:

    // Place exit_lbl
    mov x0, x19
    mov x1, x23
    mov x2, x20
    bl ext_place_priv

.pop_and_ret:
    mov x0, x19
    bl ext_pop_scope
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// ext_snapshot_aliases(x0=ExtCtx*) -> x0=char*[32] allocated in arena (reg_num -> alias cstr)
ext_snapshot_aliases:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    mov x0, 32 * 8
    bl sys.alloc
    ldr x1, [x19, EC_ALIASES]
    ldr x2, [x19, EC_ALIAS_LEN]
    mov x3, 0
.esa_lp:
    cmp x3, x2
    b.ge .esa_done
    add x4, x1, x3, lsl 4
    ldr x5, [x4, 0]             // name
    ldr x6, [x4, 8]             // reg_num
    cmp x6, 32
    b.hs .esa_nx
    str x5, [x0, x6, lsl 3]
.esa_nx:
    add x3, x3, 1
    b .esa_lp
.esa_done:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// ext_record_match_arm(x0=ctx, x1=line, x2=cmp_start, x3=body_start, x4=body_end, x5=has_exit, x6=exit_idx)
// Records into active region's RG_MARMS when ST_ACT_REG >= 0, else top-level ST_MARMS.
ext_record_match_arm:
    ldr x7, [x28, sapphire.ST_COLLECT_ADV]
    cbz x7, .erma_noop
    stp x29, x30, [sp, -64]!
    stp x0, x1, [sp, 16]
    stp x2, x3, [sp, 32]
    stp x4, x5, [sp, 48]
    str x6, [sp, -16]!
    ldr x0, [x28, sapphire.ST_ACT_REG]
    cmp x0, 0
    b.lt .erma_main
    bl core.reg_ptr
    mov x12, x0
    ldr x8, [x12, sapphire.RG_MARMS]
    cbnz x8, .erma_rh
    str x12, [sp, -16]!
    mov x0, 1024 * sapphire.MAM_SIZE
    bl sys.alloc
    ldr x12, [sp], 16
    str x0, [x12, sapphire.RG_MARMS]
    mov x8, x0
.erma_rh:
    ldr x9, [x12, sapphire.RG_MARM_LEN]
    cmp x9, 1024
    b.ge .erma_full
    add x10, x9, 1
    str x10, [x12, sapphire.RG_MARM_LEN]
    b .erma_store
.erma_main:
    ldr x8, [x28, sapphire.ST_MARMS]
    cbnz x8, .erma_have
    mov x0, 1024 * sapphire.MAM_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_MARMS]
    mov x8, x0
.erma_have:
    ldr x9, [x28, sapphire.ST_MARM_LEN]
    cmp x9, 1024
    b.ge .erma_full
    add x10, x9, 1
    str x10, [x28, sapphire.ST_MARM_LEN]
.erma_store:
    lsl x9, x9, 6               // * 64 (MAM_SIZE)
    add x8, x8, x9
    ldr x6, [sp], 16
    ldp x0, x1, [sp, 16]
    ldp x2, x3, [sp, 32]
    ldp x4, x5, [sp, 48]
    ldr x11, [x0, EC_FILE]
    ldr x12, [x0, EC_MOD]
    str x11, [x8, sapphire.MAM_FILE]
    str x1,  [x8, sapphire.MAM_LINE]
    str x2,  [x8, sapphire.MAM_CMP_START]
    str x3,  [x8, sapphire.MAM_BODY_START]
    str x4,  [x8, sapphire.MAM_BODY_END]
    str x5,  [x8, sapphire.MAM_HAS_EXIT]
    str x6,  [x8, sapphire.MAM_EXIT_IDX]
    str x12, [x8, sapphire.MAM_MOD]
    ldp x29, x30, [sp], 64
    ret
.erma_full:
    add sp, sp, 16
    ldp x29, x30, [sp], 64
.erma_noop:
    ret

// parse_match(x0=ctx, x1=line)
// match <reg>
//   when <k1> (, <k2>)* goto <label>
//   when <k1> (, <k2>)* then <body_1>
//   ...
//   [else goto <label> | else <default_body>]
// end
ext_parse_match:
    stp x29, x30, [sp, -192]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // [sp, 96..127] = ExtGuard (32 bytes)
    // [sp, 128]     = body_lbl (or -1)
    // [sp, 136]     = match_id
    // [sp, 144]=cmp_start, [sp, 152]=body_start, [sp, 160]=body_end, [sp, 168]=when_line
    mov x19, x0                 // ctx
    mov x20, x1                 // line
    mov x1, 1
    bl ext_adv                  // consume 'match'

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_match
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_match
    ldr x1, [x0, sapphire.TK_TEXT]
    str x1, [sp, -16]!
    mov x0, x19
    bl ext_resolve_reg
    ldr x1, [sp], 16
    cmp x0, 0
    b.ge .match_reg_ok
    mov x0, x19
    mov x2, x20
    bl ext_check_unmapped_pin
    cbz x0, .err_alias
    mov x0, x19
    bl ext_skip_eol
    b .ret
.match_reg_ok:
    mov x21, x0                 // match_reg
    mov x0, x19
    mov x1, 1
    bl ext_adv
    mov x0, x19
    bl ext_expect_eol

    // Create exit_lbl, match_id, and allocate 64-entry case buffer ({is_zero(0), expr(8)})
    mov x0, x19
    mov x1, x20
    bl ext_new_priv
    mov x22, x0                 // exit_lbl
    bl core_emit.next_match_id
    str x0, [sp, 136]           // match_id
    mov x23, 0                  // had_multi = 0
    mov x0, 1024
    bl sys.alloc
    mov x26, x0                 // vals_buf

    // Skip blank lines and require first 'when'
.skip_nl:
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_no_when
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_NEWLINE
    b.ne .chk_first_when
    mov x0, x19
    mov x1, 1
    bl ext_adv
    b .skip_nl

.chk_first_when:
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_no_when
    ldr x20, [x0, sapphire.TK_LINE]
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, ext_kw_when
    bl sys.streq
    cbz x0, .err_no_when
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume 'when'

.when_arm:
    mov x27, 0                  // nvals = 0
.val_loop:
    cmp x27, 64
    b.ge .err_when
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_when
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_NEWLINE
    b.eq .err_when
    cmp x4, sapphire.TOK_EOF
    b.eq .err_when

    // Check literal 0 fast-path if followed by ',', 'then', or 'goto'
    cmp x4, sapphire.TOK_INT
    b.ne .val_expr
    ldr x5, [x0, sapphire.TK_LO]
    ldr x6, [x0, sapphire.TK_HI]
    orr x5, x5, x6
    cbnz x5, .val_expr
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .val_expr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.eq .val_is_zero
    cmp x4, sapphire.TOK_IDENT
    b.ne .val_expr
    ldr x24, [x0, sapphire.TK_TEXT]
    mov x0, x24
    adr x1, ext_kw_then
    bl sys.streq
    cbnz x0, .val_is_zero
    mov x0, x24
    adr x1, ext_kw_goto
    bl sys.streq
    cbz x0, .val_expr

.val_is_zero:
    mov x0, x19
    mov x1, 1
    bl ext_adv
    add x5, x26, x27, lsl 4
    mov x6, 1
    str x6, [x5]                // is_zero = 1
    str xzr, [x5, 8]            // expr = 0
    b .val_next

.val_expr:
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    bl expr.parse
    cbz x0, .skip_ret
    add x5, x26, x27, lsl 4
    str xzr, [x5]               // is_zero = 0
    str x0, [x5, 8]             // expr

.val_next:
    add x27, x27, 1
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_when
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .expect_then_or_goto
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume ','
    b .val_loop

.expect_then_or_goto:
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_when
    ldr x24, [x0, sapphire.TK_TEXT]
    mov x0, x24
    adr x1, ext_kw_goto
    bl sys.streq
    cbnz x0, .when_is_goto
    mov x0, x24
    adr x1, ext_kw_then
    bl sys.streq
    cbz x0, .err_when
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume 'then'
    mov x0, x19
    bl ext_expect_eol
    b .emit_then_arm

.when_is_goto:
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume 'goto'
    mov x0, x19
    mov x1, x20
    bl ext_parse_label_target
    cbz x0, .skip_ret
    mov x24, x0                 // target Expr*
    mov x0, x19
    bl ext_expect_eol

    // Record all case constants and emit direct branch per value (0 skip/exit branches!)
    mov x25, 0
.em_gloop:
    cmp x25, x27
    b.ge .after_goto_arm
    add x5, x26, x25, lsl 4
    ldr x3, [x5]                // is_zero
    ldr x4, [x5, 8]             // expr
    ldr x0, [sp, 136]           // match_id
    ldr x1, [x19, EC_MOD]
    ldr x2, [x19, EC_SCOPE_PTR]
    ldr x2, [x2]
    mov x5, x20                 // line
    ldr x6, [x19, EC_FILE]
    sub sp, sp, 64
    stp x0, x1, [sp, core_emit.RMC_MID]
    stp x2, x3, [sp, core_emit.RMC_SCOPE]
    stp x4, x5, [sp, core_emit.RMC_EXPR]
    str x6, [sp, core_emit.RMC_FILE]
    mov x0, sp
    bl core_emit.record_match_case
    add sp, sp, 64
    add x5, x26, x25, lsl 4
    ldr x2, [x5]                // is_zero
    ldr x3, [x5, 8]             // expr
    mov x0, x19
    mov x1, x21                 // match_reg
    mov x4, x24                 // target_expr
    mov x5, x20                 // line
    bl ext_emit_direct_match_br
    add x25, x25, 1
    b .em_gloop

.after_goto_arm:
    // After `when ... goto L`, skip newlines and expect `when`, `else`, or `end`
.ag_nl:
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_after_goto
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_NEWLINE
    b.ne .ag_chk
    mov x0, x19
    mov x1, 1
    bl ext_adv
    b .ag_nl
.ag_chk:
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_after_goto
    ldr x24, [x0, sapphire.TK_TEXT]
    mov x0, x24
    adr x1, ext_kw_when
    bl sys.streq
    cbnz x0, .ag_when
    mov x0, x24
    adr x1, ext_kw_else
    bl sys.streq
    cbnz x0, .ag_else
    mov x0, x24
    adr x1, ext_kw_end
    bl sys.streq
    cbz x0, .err_after_goto
    mov x0, x19
    mov x1, 1
    bl ext_adv
    mov x0, x19
    bl ext_expect_eol
    cbz x23, .ret
    mov x0, x19
    mov x1, x22
    mov x2, x20
    bl ext_place_priv
    b .ret
.ag_when:
    mov x0, x19
    bl ext_cur_tok
    ldr x20, [x0, sapphire.TK_LINE]
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume 'when'
    b .when_arm
.ag_else:
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume 'else'
    b .m_else_body

.emit_then_arm:
    // Save when_line and cmp_start (region-aware!) for direct-match-dispatch advisor
    bl core.cur_stmt_count
    str x0, [sp, 144]           // cmp_start
    str x20, [sp, 168]          // when_line
    // Create next_lbl (x24) and optional body_lbl ([sp, 128])
    mov x0, x19
    mov x1, x20
    bl ext_new_priv
    mov x24, x0                 // next_lbl
    mov x5, -1
    str x5, [sp, 128]
    cmp x27, 1
    b.le .emit_vals
    mov x0, x19
    mov x1, x20
    bl ext_new_priv
    str x0, [sp, 128]           // body_lbl

.emit_vals:
    mov x25, 0                  // vi = 0
.em_vloop:
    cmp x25, x27
    b.ge .after_vals
    add x5, x26, x25, lsl 4
    ldr x3, [x5]                // is_zero
    ldr x4, [x5, 8]             // expr
    ldr x0, [sp, 136]           // match_id
    ldr x1, [x19, EC_MOD]
    ldr x2, [x19, EC_SCOPE_PTR]
    ldr x2, [x2]
    mov x5, x20
    ldr x6, [x19, EC_FILE]
    sub sp, sp, 64
    stp x0, x1, [sp, core_emit.RMC_MID]
    stp x2, x3, [sp, core_emit.RMC_SCOPE]
    stp x4, x5, [sp, core_emit.RMC_EXPR]
    str x6, [sp, core_emit.RMC_FILE]
    mov x0, sp
    bl core_emit.record_match_case
    add sp, sp, 64

    add x5, x26, x25, lsl 4
    ldr x6, [x5]                // is_zero
    ldr x7, [x5, 8]             // expr
    add x8, x25, 1
    cmp x8, x27                 // is_last?
    cset x9, eq

    // Build ExtGuard at [sp, 96]
    str x21, [sp, 96 + EG_REG]
    str xzr, [sp, 96 + EG_RHS_REG]
    str x7,  [sp, 96 + EG_RHS_VAL]
    cbz x6, .em_v_cmp
    mov x10, GK_NZ
    mov x11, GK_Z
    cmp x9, 1
    csel x10, x11, x10, eq
    str x10, [sp, 96 + EG_KIND]
    b .em_v_br
.em_v_cmp:
    mov x10, GK_CMP_NE
    mov x11, GK_CMP_EQ
    cmp x9, 1
    csel x10, x11, x10, eq
    str x10, [sp, 96 + EG_KIND]
.em_v_br:
    ldr x2, [sp, 128]           // body_lbl
    cmp x9, 1
    csel x2, x24, x2, eq        // target = is_last ? next_lbl : body_lbl
    mov x0, x19
    add x1, sp, 96
    mov x3, x20
    bl ext_emit_false_branch
    add x25, x25, 1
    b .em_vloop

.after_vals:
    ldr x1, [sp, 128]
    cmp x1, 0
    b.lt .parse_arm_body
    mov x0, x19
    mov x2, x20
    bl ext_place_priv

.parse_arm_body:
    bl core.cur_stmt_count
    str x0, [sp, 152]           // body_start
    mov x0, x19
    bl ext_push_scope
    mov x0, x19
    mov x1, STOP_END | STOP_WHEN | STOP_ELSE
    bl ext_parse_block
    mov x25, x0                 // stop_reason
    str x1, [sp, 176]           // next_when_line (if STOP_WHEN)
    mov x0, x19
    bl ext_pop_scope
    bl core.cur_stmt_count
    str x0, [sp, 160]           // body_end

    cmp x25, STOP_END
    b.eq .m_end_arm
    cmp x25, STOP_WHEN
    b.eq .m_next_when
    cmp x25, STOP_ELSE
    b.eq .m_do_else
    b .ret

.m_next_when:
    mov x23, 1
    bl core.cur_stmt_count
    mov x6, x0
    mov x0, x19
    ldr x1, [sp, 168]
    ldr x2, [sp, 144]
    ldr x3, [sp, 152]
    ldr x4, [sp, 160]
    mov x5, 1                   // has_exit = 1
    bl ext_record_match_arm
    mov x0, x19
    mov x1, x22
    mov x2, x20
    bl ext_emit_jump_priv
    mov x0, x19
    mov x1, x24
    mov x2, x20
    bl ext_place_priv
    ldr x20, [sp, 176]          // update line to next `when` line!
    b .when_arm

.m_do_else:
    mov x23, 1
    bl core.cur_stmt_count
    mov x6, x0
    mov x0, x19
    ldr x1, [sp, 168]
    ldr x2, [sp, 144]
    ldr x3, [sp, 152]
    ldr x4, [sp, 160]
    mov x5, 1                   // has_exit = 1
    bl ext_record_match_arm
    mov x0, x19
    mov x1, x22
    mov x2, x20
    bl ext_emit_jump_priv
    mov x0, x19
    mov x1, x24
    mov x2, x20
    bl ext_place_priv

.m_else_body:
    // Check `else goto <label>` vs `else\n ... end`
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .m_else_block
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .m_else_block
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, ext_kw_goto
    bl sys.streq
    cbz x0, .m_else_block

    // `else goto <label>` followed by `end`
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume 'goto'
    mov x0, x19
    mov x1, x20
    bl ext_parse_label_target
    cbz x0, .skip_ret
    mov x24, x0
    mov x0, x19
    bl ext_expect_eol
    mov x0, x19
    mov x1, x24
    mov x2, x20
    bl ext_emit_jump_expr
.eg_nl:
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_else_end
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_NEWLINE
    b.ne .eg_chk
    mov x0, x19
    mov x1, 1
    bl ext_adv
    b .eg_nl
.eg_chk:
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_else_end
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, ext_kw_end
    bl sys.streq
    cbz x0, .err_else_end
    mov x0, x19
    mov x1, 1
    bl ext_adv
    mov x0, x19
    bl ext_expect_eol
    mov x0, x19
    mov x1, x22
    mov x2, x20
    bl ext_place_priv
    b .ret

.m_else_block:
    mov x0, x19
    bl ext_expect_eol
    mov x0, x19
    bl ext_push_scope
    mov x0, x19
    mov x1, STOP_END
    bl ext_parse_block
    mov x0, x19
    bl ext_pop_scope
    mov x0, x19
    mov x1, x22
    mov x2, x20
    bl ext_place_priv
    b .ret

.m_end_arm:
    mov x0, x19
    ldr x1, [sp, 168]
    ldr x2, [sp, 144]
    ldr x3, [sp, 152]
    ldr x4, [sp, 160]
    mov x5, 0                   // has_exit = 0
    mov x6, 0
    bl ext_record_match_arm
    mov x0, x19
    mov x1, x24
    mov x2, x20
    bl ext_place_priv
    cbz x23, .ret
    mov x0, x19
    mov x1, x22
    mov x2, x20
    bl ext_place_priv
    b .ret

.err_alias:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_unk_alias
    bl ext_err
    b .skip_ret
.err_match:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_bad_match
    bl ext_err
    b .skip_ret
.err_no_when:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_no_when
    bl ext_err
    b .skip_ret
.err_when:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_bad_when
    bl ext_err
    b .skip_ret
.err_after_goto:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_after_goto
    bl ext_err
    b .skip_ret
.err_else_end:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_else_end
    bl ext_err
.skip_ret:
    mov x0, x19
    bl ext_skip_eol
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 192
    ret

// ---- assert_distinct Statement ----

// ext_buf_app(x0=cur, x1=end, x2=cstr) -> x0=new_cur (writes NUL at new_cur)
ext_buf_app:
.lp:
    cmp x0, x1
    b.hs .done
    ldrb w3, [x2], 1
    cbz w3, .done
    strb w3, [x0], 1
    b .lp
.done:
    strb wzr, [x0]
    ret

// ext_parse_any_gp_reg(x0=name) -> x0=reg_num (0..15 / 0..30) or -1
// Accepts 64-bit and narrower views (w0..w30; eax..r15d, ax..r15w, al..r15b, ah..bh).
ext_parse_any_gp_reg:
    stp x29, x30, [sp, -16]!
    ldr x2, [x28, sapphire.ST_ARCH]
    cmp x2, sapphire.ARCH_AARCH64
    b.eq .a64
    bl x86_enc.parse_reg
    cmp x0, x86_enc.XR_GP64
    b.eq .x_ok
    cmp x0, x86_enc.XR_GP32
    b.eq .x_ok
    cmp x0, x86_enc.XR_GP16
    b.eq .x_ok
    cmp x0, x86_enc.XR_GP8
    b.eq .x_ok
    cmp x0, x86_enc.XR_GP8H
    b.ne .bad
    sub x1, x1, 4               // ah/ch/dh/bh (4..7) -> rax/rcx/rdx/rbx (0..3)
.x_ok:
    mov x0, x1
    b .ret
.a64:
    bl a64_enc.parse_reg
    cmp x0, a64_enc.RCLS_X
    b.eq .a_chk
    cmp x0, a64_enc.RCLS_W
    b.ne .bad
.a_chk:
    cmp x1, 31                  // exclude xzr/wzr
    b.ge .bad
    mov x0, x1
    b .ret
.bad:
    mov x0, -1
.ret:
    ldp x29, x30, [sp], 16
    ret

// ext_fmt_phys_reg(x0=reg_num, x1=buf8) -> x0=cstr
ext_fmt_phys_reg:
    ldr x2, [x28, sapphire.ST_ARCH]
    cmp x2, sapphire.ARCH_AARCH64
    b.eq .a64
    adr x2, ext_x64_reg_tbl
    add x0, x2, x0, lsl 2
    ret
.a64:
    mov w2, 'x'
    strb w2, [x1, 0]
    cmp x0, 10
    b.lt .a64_1d
    mov x3, 10
    udiv x4, x0, x3
    msub x5, x4, x3, x0
    add w4, w4, '0'
    add w5, w5, '0'
    strb w4, [x1, 1]
    strb w5, [x1, 2]
    strb wzr, [x1, 3]
    mov x0, x1
    ret
.a64_1d:
    add w4, w0, '0'
    strb w4, [x1, 1]
    strb wzr, [x1, 2]
    mov x0, x1
    ret

// parse_assert_distinct(x0=ctx, x1=line)   // assert_distinct a, b[, c ...] (0 bytes)
ext_parse_assert_distinct:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    mov x19, x0                 // ctx
    mov x20, x1                 // line
    mov x1, 1
    bl ext_adv                  // consume 'assert_distinct'

    mov x0, 64 * 16
    bl sys.alloc
    mov x21, x0                 // entries: {disp_name(0), reg_num(8)}
    mov x22, 0                  // count = 0

.ad_op:
    cmp x22, 64
    b.ge .err_syn
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_syn
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_syn
    ldr x23, [x0, sapphire.TK_TEXT] // name0

    // Check abi.<role>
    mov x0, x23
    adr x1, ext_kw_abi
    bl sys.streq
    cbz x0, .ad_ident
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .ad_ident
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT
    b.ne .ad_ident

    mov x0, x19
    mov x1, 2
    bl ext_peek_tok
    cbz x0, .err_syn
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_syn
    ldr x23, [x0, sapphire.TK_TEXT] // role
    mov x0, x19
    mov x1, 3
    bl ext_adv

    mov x0, 64
    bl sys.alloc
    mov x24, x0                 // disp_name = "abi." + role
    add x26, x0, 63
    mov x1, x26
    adr x2, ext_s_ad_abidot
    bl ext_buf_app
    mov x1, x26
    mov x2, x23
    bl ext_buf_app
    mov x27, x0

    // Optional :32 suffix
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .ad_abi_res
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COLON
    b.ne .ad_abi_res
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .err_syn
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_INT
    b.ne .err_syn
    ldr x4, [x0, sapphire.TK_HI]
    cbnz x4, .err_syn
    ldr x4, [x0, sapphire.TK_LO]
    cmp x4, 32
    b.ne .err_syn
    mov x0, x19
    mov x1, 2
    bl ext_adv
    mov x0, x27
    mov x1, x26
    adr x2, ext_s_ad_col32
    bl ext_buf_app

.ad_abi_res:
    ldr x5, [x19, EC_PORTABLE]
    cbz x5, .ad_abi_any
    mov x0, x23
    bl ext_is_portable_role
    cbz x0, .err_ad_role
.ad_abi_any:
    mov x0, x23
    bl core_abi.abi_resolve_role
    cmp x0, 1                   // must resolve to a single GP register
    b.ne .err_unk
    mov x25, x1                 // reg_num
    b .ad_store

.ad_ident:
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume ident
    mov x24, x23                // disp_name = name0

    // Optional :32 suffix
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .ad_ident_res
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COLON
    b.ne .ad_ident_res
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .err_syn
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_INT
    b.ne .err_syn
    ldr x4, [x0, sapphire.TK_HI]
    cbnz x4, .err_syn
    ldr x4, [x0, sapphire.TK_LO]
    cmp x4, 32
    b.ne .err_syn
    mov x0, x19
    mov x1, 2
    bl ext_adv
    mov x0, 64
    bl sys.alloc
    mov x24, x0
    add x26, x0, 63
    mov x1, x26
    mov x2, x23
    bl ext_buf_app
    mov x1, x26
    adr x2, ext_s_ad_col32
    bl ext_buf_app

.ad_ident_res:
    mov x0, x19
    mov x1, x23
    bl ext_find_alias
    cmp x0, 0
    b.ge .ad_got_reg
    mov x0, x19
    mov x1, x23
    mov x2, x20
    bl ext_check_unmapped_pin
    cbnz x0, .ad_fail
    ldr x5, [x19, EC_PORTABLE]
    cbz x5, .ad_ident_phys
    mov x0, x23
    bl ext_is_any_arch_reg
    cbnz x0, .err_ad_phys
    b .err_unk
.ad_ident_phys:
    mov x0, x23
    bl ext_parse_any_gp_reg
    cmp x0, 0
    b.lt .err_unk
.ad_got_reg:
    mov x25, x0                 // reg_num

.ad_store:
    add x4, x21, x22, lsl 4
    str x24, [x4, 0]
    str x25, [x4, 8]
    add x22, x22, 1

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .ad_end_list
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .ad_end_list
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume ','
    b .ad_op

.ad_end_list:
    cmp x22, 2
    b.lt .err_syn
    mov x0, x19
    bl ext_expect_eol

    // Pairwise distinctness check
    mov x23, 0                  // i = 0
.ad_chk_i:
    cmp x23, x22
    b.ge .ret
    add x24, x23, 1             // j = i + 1
.ad_chk_j:
    cmp x24, x22
    b.ge .ad_next_i
    add x4, x21, x23, lsl 4
    add x5, x21, x24, lsl 4
    ldr x6, [x4, 8]
    ldr x7, [x5, 8]
    cmp x6, x7
    b.eq .err_collide
    add x24, x24, 1
    b .ad_chk_j
.ad_next_i:
    add x23, x23, 1
    b .ad_chk_i

.err_collide:
    mov x25, x6                 // shared reg_num
    mov x0, 512
    bl sys.alloc
    mov x26, x0                 // msg_start
    add x27, x0, 511            // msg_end
    mov x1, x27
    adr x2, ext_s_ad_p1
    bl ext_buf_app
    add x4, x21, x23, lsl 4
    ldr x2, [x4, 0]
    mov x1, x27
    bl ext_buf_app
    mov x1, x27
    adr x2, ext_s_ad_p2
    bl ext_buf_app
    add x4, x21, x24, lsl 4
    ldr x2, [x4, 0]
    mov x1, x27
    bl ext_buf_app
    mov x1, x27
    adr x2, ext_s_ad_p3
    bl ext_buf_app
    sub sp, sp, 16
    str x0, [sp, 0]
    mov x0, x25
    add x1, sp, 8
    bl ext_fmt_phys_reg
    mov x2, x0
    ldr x0, [sp, 0]
    mov x1, x27
    bl ext_buf_app
    add sp, sp, 16
    mov x1, x27
    adr x2, ext_s_ad_p4
    bl ext_buf_app
    ldr x2, [x28, sapphire.ST_ABI_NAME]
    cbnz x2, .ad_have_prof
    ldr x4, [x28, sapphire.ST_ARCH]
    adr x2, ext_s_ad_a64
    adr x5, ext_s_ad_x64
    cmp x4, sapphire.ARCH_AARCH64
    csel x2, x2, x5, eq
.ad_have_prof:
    mov x1, x27
    bl ext_buf_app
    mov x0, x19
    mov x1, x20
    mov x2, x26
    bl ext_err
    b .ret

.err_unk:
    mov x0, 256
    bl sys.alloc
    mov x26, x0
    add x27, x0, 255
    mov x1, x27
    adr x2, ext_s_ad_unk1
    bl ext_buf_app
    mov x1, x27
    mov x2, x24
    bl ext_buf_app
    mov x1, x27
    adr x2, ext_s_ad_unk2
    bl ext_buf_app
    mov x0, x19
    mov x1, x20
    mov x2, x26
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
    b .ret

.err_ad_role:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_role
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
    b .ret

.err_ad_phys:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_phys
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
    b .ret

.err_syn:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_bad_ad
    bl ext_err
.ad_fail:
    mov x0, x19
    bl ext_skip_eol
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// ---- Block Statement Loop ----
// parse_block(x0=ctx, x1=stop_mask) -> x0=stop_reason (0 on EOF/error)
ext_parse_block:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]
    mov x19, x0                 // ctx
    mov x20, x1                 // stop_mask

.stmt_loop:
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_eof
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EOF
    b.eq .err_eof
    cmp x4, sapphire.TOK_NEWLINE
    b.ne .chk_labels
    mov x0, x19
    mov x1, 1
    bl ext_adv
    b .stmt_loop

.chk_labels:
    mov x0, x19
    bl ext_cur_tok
    mov x21, x0                 // t0
    ldr x4, [x21, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.eq .lbl_peek
    cmp x4, sapphire.TOK_DOT_IDENT
    b.ne .after_labels
.lbl_peek:
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .after_labels
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_COLON
    b.ne .after_labels
    // `alias:32 = ...` / `alias:32 := ...` / `alias:32 += ...` is a 32-bit view statement, not a label
    ldr x4, [x21, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .lbl_is_lbl
    ldr x5, [x19, EC_PORTABLE]
    cbz x5, .lbl_chk_np_ce
    mov x0, x19
    mov x1, 1
    bl ext_check_w32
    cmp x0, 1
    b.ne .lbl_is_lbl
    mov x0, x19
    mov x1, 3
    bl ext_peek_tok
    cbz x0, .lbl_is_lbl
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_EQ
    b.eq .after_labels
    cmp x5, sapphire.TOK_COLONEQ
    b.eq .after_labels
    mov x0, x5
    bl ext_compound_to_binop
    cbnz x0, .after_labels
    b .lbl_is_lbl
.lbl_chk_np_ce:
    mov x0, x19
    mov x1, 2
    bl ext_peek_tok
    cbz x0, .lbl_is_lbl
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_INT
    b.ne .lbl_is_lbl
    ldr x5, [x0, sapphire.TK_HI]
    cbnz x5, .lbl_is_lbl
    ldr x5, [x0, sapphire.TK_LO]
    cmp x5, 32
    b.ne .lbl_is_lbl
    mov x0, x19
    mov x1, 3
    bl ext_peek_tok
    cbz x0, .lbl_is_lbl
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_COLONEQ
    b.eq .after_labels
.lbl_is_lbl:

    // Consume label + ':' and define user label (preserves normal scoping!)
    mov x0, x19
    mov x1, 2
    bl ext_adv
    ldr x4, [x21, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT_IDENT
    cset x0, eq                 // is_local
    ldr x1, [x21, sapphire.TK_TEXT]
    ldr x2, [x19, EC_MOD]
    ldr x3, [x19, EC_SCOPE_PTR]
    ldr x4, [x19, EC_BITS]
    ldr x5, [x19, EC_FILE]
    ldr x6, [x21, sapphire.TK_LINE]
    sub sp, sp, 64
    str x0, [sp, core.DULA_IS_LOCAL]
    str x1, [sp, core.DULA_NAME]
    str x2, [sp, core.DULA_MOD]
    str x3, [sp, core.DULA_SCOPE_PTR]
    str x4, [sp, core.DULA_BITS]
    str x5, [sp, core.DULA_FILE]
    str x6, [sp, core.DULA_LINE]
    mov x0, sp
    bl core.define_user_label
    add sp, sp, 64
    b .chk_labels

.after_labels:
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .err_eof
    mov x21, x0
    ldr x4, [x21, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EOF
    b.eq .err_eof
    cmp x4, sapphire.TOK_NEWLINE
    b.ne .chk_stmt
    mov x0, x19
    mov x1, 1
    bl ext_adv
    b .stmt_loop

.chk_stmt:
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_bad_st
    ldr x22, [x21, sapphire.TK_TEXT] // word
    ldr x23, [x21, sapphire.TK_LINE] // line

    // Check terminators: end, else, elseif, until
    mov x0, x22
    adr x1, ext_kw_end
    bl sys.streq
    cbnz x0, .kw_is_end

    mov x0, x22
    adr x1, ext_kw_else
    bl sys.streq
    cbnz x0, .kw_is_else

    mov x0, x22
    adr x1, ext_kw_elseif
    bl sys.streq
    cbnz x0, .kw_is_elseif

    mov x0, x22
    adr x1, ext_kw_until
    bl sys.streq
    cbnz x0, .kw_is_until

    mov x0, x22
    adr x1, ext_kw_when
    bl sys.streq
    cbnz x0, .kw_is_when

    // Nested `do`
    mov x0, x22
    adr x1, ext_kw_do
    bl sys.streq
    cbnz x0, .st_do

    // `let`
    mov x0, x22
    adr x1, ext_kw_let
    bl sys.streq
    cbnz x0, .st_let

    // `if`
    mov x0, x22
    adr x1, ext_kw_if
    bl sys.streq
    cbnz x0, .st_if

    // `while`
    mov x0, x22
    adr x1, ext_kw_while
    bl sys.streq
    cbnz x0, .st_while

    // `repeat`
    mov x0, x22
    adr x1, ext_kw_repeat
    bl sys.streq
    cbnz x0, .st_repeat

    // `match`
    mov x0, x22
    adr x1, ext_kw_match
    bl sys.streq
    cbnz x0, .st_match

    // `break`
    mov x0, x22
    adr x1, ext_kw_break
    bl sys.streq
    cbnz x0, .st_break

    // `continue`
    mov x0, x22
    adr x1, ext_kw_continue
    bl sys.streq
    cbnz x0, .st_continue

    // `goto`
    mov x0, x22
    adr x1, ext_kw_goto
    bl sys.streq
    cbnz x0, .st_goto

    // `invoke` (direct native call/bl)
    mov x0, x22
    adr x1, ext_kw_invoke
    bl sys.streq
    cbnz x0, .st_invoke

    // `assert_distinct` (0-byte distinct-register assertion)
    mov x0, x22
    adr x1, ext_kw_assert_distinct
    bl sys.streq
    cbnz x0, .st_assert_distinct

    // Portable-only statement keywords: `if_arch`, `if_abi`, `ret`, `movi @...`, `frame`
    ldr x5, [x19, EC_PORTABLE]
    cbz x5, .not_port_kw
    mov x0, x22
    adr x1, ext_kw_if_arch
    bl sys.strcaseeq
    cbnz x0, .st_if_arch
    mov x0, x22
    adr x1, ext_kw_if_abi
    bl sys.strcaseeq
    cbnz x0, .st_if_abi
    mov x0, x22
    adr x1, ext_kw_ret
    bl sys.streq
    cbnz x0, .st_port_ret
    mov x0, x22
    adr x1, ext_kw_movi
    bl sys.streq
    cbnz x0, .st_port_movi_chk
    mov x0, x22
    adr x1, ext_kw_frame
    bl sys.streq
    cbnz x0, .st_port_frame
    mov x0, x22
    adr x1, ext_kw_addr
    bl sys.streq
    cbnz x0, .st_port_addr_chk
    mov x0, x22
    adr x1, ext_kw_addr_stack
    bl sys.streq
    cbnz x0, .st_port_addr_stack
    mov x0, x22
    adr x1, ext_kw_tail_invoke
    bl sys.streq
    cbnz x0, .st_port_tail_invoke
    mov x0, x22
    adr x1, ext_kw_invoke_ind
    bl sys.streq
    cbnz x0, .st_port_invoke_ind
    mov x0, x22
    adr x1, ext_kw_tail_invoke_ind
    bl sys.streq
    cbnz x0, .st_port_tail_invoke_ind
.not_port_kw:

    // Memory store `memW[p] = s` (reject smemW on store)
    mov x0, x22
    bl ext_mem_width
    cbz x0, .not_st_store
    cbz x1, .st_store
.not_st_store:

    // Assignment `d = ...` / `d:32 = ...` or compound update `d += ...` / `d:32 += ...`?
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .try_raw
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_EQ
    b.eq .st_assign
    cmp x5, sapphire.TOK_COLONEQ
    b.eq .st_elide_copy
    mov x0, x5
    bl ext_compound_to_binop
    cbnz x0, .st_compound
    // Check `d:32 = ...` / `d:32 := ...` / `d:32 <op>= ...`
    cmp x5, sapphire.TOK_COLON
    b.ne .try_raw
    ldr x6, [x19, EC_PORTABLE]
    cbz x6, .chk_np_w32_ce
    mov x0, x19
    mov x1, 1
    bl ext_check_w32
    cmp x0, 1
    b.ne .try_raw
    mov x0, x19
    mov x1, 3
    bl ext_peek_tok
    cbz x0, .try_raw
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_COLONEQ
    b.eq .st_elide_copy_w32
    cmp x5, sapphire.TOK_EQ
    b.eq .st_assign_w32
    mov x0, x5
    bl ext_compound_to_binop
    cbnz x0, .st_compound_w32
    b .try_raw
.chk_np_w32_ce:
    mov x0, x19
    mov x1, 2
    bl ext_peek_tok
    cbz x0, .try_raw
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_INT
    b.ne .try_raw
    ldr x5, [x0, sapphire.TK_HI]
    cbnz x5, .try_raw
    ldr x5, [x0, sapphire.TK_LO]
    cmp x5, 32
    b.ne .try_raw
    mov x0, x19
    mov x1, 3
    bl ext_peek_tok
    cbz x0, .try_raw
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_COLONEQ
    b.eq .st_elide_copy_w32

.try_raw:
    // Reject directives inside do ... end
    mov x0, x22
    bl core.is_directive
    cbnz x0, .err_dir

    // In portable blocks outside native arms, raw instructions are rejected
    ldr x5, [x19, EC_PORTABLE]
    cbnz x5, .err_port_raw

    // Mechanical instruction expansions (addr, ldsym, movi) inside do ... end
    sub sp, sp, 64
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    ldr x4, [x19, EC_MOD]
    ldr x5, [x19, EC_SCOPE_PTR]
    ldr x5, [x5]
    ldr x6, [x19, EC_BITS]
    str x0, [sp, frames.MA_TOKS]
    str x1, [sp, frames.MA_NTOKS]
    str x2, [sp, frames.MA_POS_PTR]
    str x3, [sp, frames.MA_FILE]
    str x4, [sp, frames.MA_MOD]
    str x5, [sp, frames.MA_SCOPE]
    str x6, [sp, frames.MA_BITS]
    mov x0, sp
    bl frames.try_expand_mech_insn
    add sp, sp, 64
    cbnz x0, .stmt_loop

    // Raw assembly instruction inside do ... end
    ldr x4, [x28, sapphire.ST_ARCH]
    cmp x4, sapphire.ARCH_AARCH64
    b.eq .raw_a64
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    ldr x4, [x19, EC_BITS]
    bl x86_enc.parse_insn
    b .raw_done
.raw_a64:
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    bl a64_enc.parse_insn
.raw_done:
    cbz x0, .skip_next
    mov x24, x0
    mov x0, x19
    bl ext_expect_eol
    mov x0, x19
    mov x1, x24
    mov x2, x23
    bl ext_emit_stmt
    // Raw user-authored instruction inside do...end is NOT sugar (SN_SUGAR = 0)
    bl core.cur_stmt_count
    cbz x0, .stmt_loop
    sub x0, x0, 1
    bl core.cur_stmt_ptr
    str xzr, [x0, sapphire.SN_SUGAR]
    b .stmt_loop

.kw_is_end:
    tst x20, STOP_END
    b.eq .err_unexp_kw
    str x23, [x19, EC_END_LINE]
    mov x0, x19
    mov x1, 1
    bl ext_adv
    mov x0, x19
    bl ext_expect_eol
    mov x0, STOP_END
    b .ret

.kw_is_else:
    tst x20, STOP_ELSE
    b.eq .err_unexp_kw
    mov x0, x19
    mov x1, 1
    bl ext_adv
    // In `match` (STOP_WHEN set), leave trailing token for `else goto <label>` vs EOL check
    tst x20, STOP_WHEN
    b.ne .else_ret
    mov x0, x19
    bl ext_expect_eol
.else_ret:
    mov x0, STOP_ELSE
    b .ret

.kw_is_elseif:
    tst x20, STOP_ELSEIF
    b.eq .err_unexp_kw
    mov x0, x19
    mov x1, 1
    bl ext_adv
    mov x0, STOP_ELSEIF
    b .ret

.kw_is_until:
    tst x20, STOP_UNTIL
    b.eq .err_unexp_kw
    mov x0, x19
    mov x1, 1
    bl ext_adv
    mov x0, STOP_UNTIL
    mov x1, x23
    b .ret

.kw_is_when:
    tst x20, STOP_WHEN
    b.eq .err_unexp_kw
    mov x0, x19
    mov x1, 1
    bl ext_adv
    mov x0, STOP_WHEN
    mov x1, x23
    b .ret

.st_do:
    mov x0, x19
    mov x1, 1
    bl ext_adv
    mov x0, x19
    bl ext_expect_eol
    mov x0, debug_info.EXP_SCOPED_DO
    ldr x1, [x19, EC_FILE]
    mov x2, x23
    adr x3, ext_kw_do
    mov x4, 0
    bl debug_info.push_exp
    str x0, [sp, -16]!
    mov x0, x19
    bl ext_push_scope
    mov x0, x19
    mov x1, STOP_END
    bl ext_parse_block
    mov x0, x19
    bl ext_pop_scope
    ldr x0, [sp], 16
    bl debug_info.pop_exp
    b .stmt_loop

.st_let:
    mov x0, debug_info.EXP_SCOPED_LET
    ldr x1, [x19, EC_FILE]
    mov x2, x23
    adr x3, ext_kw_let
    mov x4, 0
    bl debug_info.push_exp
    str x0, [sp, -16]!
    mov x0, x19
    mov x1, x23
    bl ext_parse_let
    ldr x0, [sp], 16
    bl debug_info.pop_exp
    b .stmt_loop

.st_if:
    mov x0, debug_info.EXP_SCOPED_IF
    ldr x1, [x19, EC_FILE]
    mov x2, x23
    adr x3, ext_kw_if
    mov x4, 0
    bl debug_info.push_exp
    str x0, [sp, -16]!
    mov x0, x19
    mov x1, x23
    bl ext_parse_if
    ldr x0, [sp], 16
    bl debug_info.pop_exp
    b .stmt_loop

.st_while:
    mov x0, debug_info.EXP_SCOPED_WHILE
    ldr x1, [x19, EC_FILE]
    mov x2, x23
    adr x3, ext_kw_while
    mov x4, 0
    bl debug_info.push_exp
    str x0, [sp, -16]!
    mov x0, x19
    mov x1, x23
    bl ext_parse_while
    ldr x0, [sp], 16
    bl debug_info.pop_exp
    b .stmt_loop

.st_repeat:
    mov x0, debug_info.EXP_SCOPED_REPEAT
    ldr x1, [x19, EC_FILE]
    mov x2, x23
    adr x3, ext_kw_repeat
    mov x4, 0
    bl debug_info.push_exp
    str x0, [sp, -16]!
    mov x0, x19
    mov x1, x23
    bl ext_parse_repeat
    ldr x0, [sp], 16
    bl debug_info.pop_exp
    b .stmt_loop

.st_match:
    mov x0, debug_info.EXP_SCOPED_MATCH
    ldr x1, [x19, EC_FILE]
    mov x2, x23
    adr x3, ext_kw_match
    mov x4, 0
    bl debug_info.push_exp
    str x0, [sp, -16]!
    mov x0, x19
    mov x1, x23
    bl ext_parse_match
    ldr x0, [sp], 16
    bl debug_info.pop_exp
    b .stmt_loop

.st_break:
    mov x0, x19
    mov x1, 1
    bl ext_adv
    mov x0, x19
    bl ext_expect_eol
    ldr x4, [x19, EC_LOOP_LEN]
    cbz x4, .err_brk
    sub x4, x4, 1
    ldr x5, [x19, EC_LOOPS]
    add x5, x5, x4, lsl 4
    ldr x1, [x5]                // break_sym
    mov x0, x19
    mov x2, x23
    bl ext_emit_jump_priv
    b .stmt_loop

.st_continue:
    mov x0, x19
    mov x1, 1
    bl ext_adv
    mov x0, x19
    bl ext_expect_eol
    ldr x4, [x19, EC_LOOP_LEN]
    cbz x4, .err_cnt
    sub x4, x4, 1
    ldr x5, [x19, EC_LOOPS]
    add x5, x5, x4, lsl 4
    ldr x1, [x5, 8]             // cont_sym
    mov x0, x19
    mov x2, x23
    bl ext_emit_jump_priv
    b .stmt_loop

.st_goto:
    mov x0, x19
    mov x1, x23
    bl ext_parse_goto
    b .stmt_loop

.st_invoke:
    mov x0, x19
    mov x1, x23
    bl ext_parse_invoke
    b .stmt_loop

.st_port_frame:
    mov x0, x19
    mov x1, x23
    bl ext_parse_port_frame
    b .stmt_loop

.st_assert_distinct:
    mov x0, x19
    mov x1, x23
    bl ext_parse_assert_distinct
    b .stmt_loop

.st_if_arch:
    mov x0, x19
    mov x1, 0                   // is_abi = 0
    mov x2, x23
    bl ext_parse_native_arm
    b .stmt_loop

.st_if_abi:
    mov x0, x19
    mov x1, 1                   // is_abi = 1
    mov x2, x23
    bl ext_parse_native_arm
    b .stmt_loop

.st_port_ret:
    mov x0, x19
    mov x1, 1
    bl ext_adv
    mov x0, x19
    bl ext_expect_eol
    mov x0, x19
    mov x1, x23
    bl ext_emit_ret
    b .stmt_loop

.st_port_movi_chk:
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .err_port_raw
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_AT
    b.ne .err_port_raw
    mov x0, x19
    mov x1, x23
    bl ext_parse_port_movi
    b .stmt_loop

.st_port_addr_chk:
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .err_port_raw
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_DOT
    b.ne .err_port_raw
    mov x0, x19
    mov x1, 2
    bl ext_peek_tok
    cbz x0, .err_port_raw
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_IDENT
    b.ne .err_port_raw
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, ext_kw_near
    bl sys.streq
    cbz x0, .err_port_raw
    mov x0, x19
    mov x1, x23
    bl ext_parse_port_addr_near
    b .stmt_loop

.st_port_addr_stack:
    mov x0, x19
    mov x1, x23
    bl ext_parse_port_addr_stack
    b .stmt_loop

.st_port_tail_invoke:
    mov x0, x19
    mov x1, x23
    bl ext_parse_port_tail_invoke
    b .stmt_loop

.st_port_invoke_ind:
    mov x0, x19
    mov x1, 0                   // is_tail = 0
    mov x2, x23
    bl ext_parse_port_invoke_ind
    b .stmt_loop

.st_port_tail_invoke_ind:
    mov x0, x19
    mov x1, 1                   // is_tail = 1
    mov x2, x23
    bl ext_parse_port_invoke_ind
    b .stmt_loop

.st_store:
    mov x1, x0                  // width
    mov x0, x19
    mov x2, x23
    bl ext_parse_store
    b .stmt_loop

.st_assign_w32:
    mov x5, 1
    str x5, [x19, EC_W32]
.st_assign:
    mov x0, x19
    mov x1, x22
    mov x2, x23
    bl ext_parse_assign
    b .stmt_loop

.st_elide_copy_w32:
    mov x5, 1
    str x5, [x19, EC_W32]
.st_elide_copy:
    mov x0, x19
    mov x1, x22
    mov x2, x23
    bl ext_parse_elide_copy
    b .stmt_loop

.st_compound_w32:
    mov x5, 1
    str x5, [x19, EC_W32]
.st_compound:
    mov x2, x0                  // binop_tok
    mov x0, x19
    mov x1, x22                 // dst_name
    mov x3, x23                 // line
    bl ext_parse_compound
    b .stmt_loop

.err_port_inv:
    mov x0, x19
    mov x1, x23
    adr x2, ext_m_port_inv
    bl ext_err
    b .skip_next
.err_port_raw:
    mov x0, x19
    mov x1, x23
    adr x2, ext_m_port_raw
    bl ext_err
    b .skip_next

.err_brk:
    mov x0, x19
    mov x1, x23
    adr x2, ext_m_brk
    bl ext_err
    b .stmt_loop
.err_cnt:
    mov x0, x19
    mov x1, x23
    adr x2, ext_m_cnt
    bl ext_err
    b .stmt_loop
.err_dir:
    mov x0, x19
    mov x1, x23
    adr x2, ext_m_dir
    bl ext_err
    b .skip_next
.err_unexp_kw:
    mov x0, x19
    mov x1, x23
    adr x2, ext_m_unexp_kw
    bl ext_err
    b .skip_next
.err_bad_st:
    mov x0, x19
    ldr x1, [x21, sapphire.TK_LINE]
    adr x2, ext_m_bad_st
    bl ext_err
.skip_next:
    mov x0, x19
    bl ext_skip_eol
    b .stmt_loop
.err_eof:
    mov x0, x19
    mov x1, 0
    adr x2, ext_m_eof
    bl ext_err
    mov x0, 0
.ret:
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// ---- Top-Level Entry Point ----
// parse_do_block(x0=toks, x1=ntoks, x2=pos_ptr, x3=mod, x4=scope_ptr, x5=bits, x6=file)
parse_do_block:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0                 // toks
    mov x20, x1                 // ntoks
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // mod
    mov x23, x4                 // scope_ptr
    mov x24, x5                 // bits
    mov x25, x6                 // file

    // Consume `do` and EOL
    ldr x7, [x21]
    mov x0, x19
    mov x1, x7
    bl lexer.tok_ptr
    ldr x26, [x0, sapphire.TK_LINE] // do line

    // Must be in 64-bit mode
    cmp x24, 64
    b.eq .mode_ok
    mov x0, x25
    mov x1, x26
    adr x2, ext_m_mode64
    bl sys.diag_err
    // Skip just this line and return
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl core.skip_eol
    b .ret

.mode_ok:
    ldr x7, [x21]
    add x7, x7, 1
    str x7, [x21]

    // Check optional `portable` profile keyword after `do`
    mov x8, 0                   // is_portable = 0
    cmp x7, x20
    b.ge .do_hdr_eol
    mov x0, x19
    mov x1, x7
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .do_hdr_eol
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, ext_kw_portable
    bl sys.streq
    cbz x0, .do_hdr_eol
    ldr x7, [x21]
    add x7, x7, 1
    str x7, [x21]
    mov x8, 1                   // is_portable = 1
    ldr x4, [x28, sapphire.ST_ABI]
    cmp x4, sapphire.ABI_AAPCS64
    b.eq .do_hdr_eol
    cmp x4, sapphire.ABI_SYSV_X64
    b.eq .do_hdr_eol
    mov x0, x25
    mov x1, x26
    adr x2, ext_m_port_abi
    bl sys.diag_err
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl core.skip_eol
    b .ret

.do_hdr_eol:
    str x8, [sp, -16]!          // save is_portable
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x25
    bl core.expect_eol
    ldr x8, [sp], 16            // restore is_portable

    // Allocate ExtCtx and stacks
    stp x26, x8, [sp, -16]!     // save do_line, is_portable
    mov x0, EC_SIZE
    bl sys.alloc
    mov x26, x0                 // ctx*
    str x19, [x26, EC_TOKS]
    str x20, [x26, EC_NTOKS]
    str x21, [x26, EC_POS_PTR]
    str x22, [x26, EC_MOD]
    str x23, [x26, EC_SCOPE_PTR]
    str x24, [x26, EC_BITS]
    str x25, [x26, EC_FILE]
    ldr x8, [sp, 8]             // is_portable
    str x8,  [x26, EC_PORTABLE]

    mov x0, EXT_MAX_ALIASES * 16
    bl sys.alloc
    str x0, [x26, EC_ALIASES]
    mov x0, EXT_MAX_DEPTH * 8
    bl sys.alloc
    str x0, [x26, EC_MARKS]
    mov x0, EXT_MAX_DEPTH * 16
    bl sys.alloc
    str x0, [x26, EC_LOOPS]

    mov x0, debug_info.EXP_SCOPED_DO
    mov x1, x25
    ldr x2, [sp]                // do_line
    add sp, sp, 16
    adr x3, ext_kw_do
    mov x4, 0
    bl debug_info.push_exp
    str x0, [sp, -16]!
    mov x0, x26
    bl ext_push_scope
    mov x0, x26
    mov x1, STOP_END
    bl ext_parse_block
    mov x0, x26
    bl ext_pop_scope
    ldr x0, [sp], 16
    bl debug_info.pop_exp

.ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// ---- Portable Profile Helpers & Native Arms ----

align 4
// ext_is_any_arch_reg(x0=name) -> x0=1 if register on ANY supported target (x86-64 or AArch64)
ext_is_any_arch_reg:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    bl x86_enc.is_reg
    cbnz x0, .yes
    mov x0, x19
    bl a64_enc.is_reg
    cbnz x0, .yes
    mov x0, 0
    b .ret
.yes:
    mov x0, 1
.ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// ext_is_portable_role(x0=role_name) -> x0=1 if arg0..5, ret0..1, t0..1, s0..5 else 0
ext_is_portable_role:
    ldrb w1, [x0, 0]
    orr w1, w1, 32
    cmp w1, 'a'
    b.eq .pr_arg
    cmp w1, 'r'
    b.eq .pr_ret
    cmp w1, 't'
    b.eq .pr_t
    cmp w1, 's'
    b.eq .pr_s
    mov x0, 0
    ret
.pr_arg:
    ldrb w1, [x0, 1]
    orr w1, w1, 32
    cmp w1, 'r'
    b.ne .pr_no
    ldrb w1, [x0, 2]
    orr w1, w1, 32
    cmp w1, 'g'
    b.ne .pr_no
    ldrb w1, [x0, 3]
    sub w1, w1, '0'
    cmp w1, 5
    b.hi .pr_no
    ldrb w1, [x0, 4]
    cbnz w1, .pr_no
    mov x0, 1
    ret
.pr_ret:
    ldrb w1, [x0, 1]
    orr w1, w1, 32
    cmp w1, 'e'
    b.ne .pr_no
    ldrb w1, [x0, 2]
    orr w1, w1, 32
    cmp w1, 't'
    b.ne .pr_no
    ldrb w1, [x0, 3]
    sub w1, w1, '0'
    cmp w1, 1
    b.hi .pr_no
    ldrb w1, [x0, 4]
    cbnz w1, .pr_no
    mov x0, 1
    ret
.pr_t:
    ldrb w1, [x0, 1]
    sub w1, w1, '0'
    cmp w1, 1
    b.hi .pr_no
    ldrb w1, [x0, 2]
    cbnz w1, .pr_no
    mov x0, 1
    ret
.pr_s:
    ldrb w1, [x0, 1]
    sub w1, w1, '0'
    cmp w1, 5
    b.hi .pr_no
    ldrb w1, [x0, 2]
    cbnz w1, .pr_no
    mov x0, 1
    ret
.pr_no:
    mov x0, 0
    ret

// ext_check_w32(x0=ctx, x1=delta) -> x0=0(none), 1(:32), -1(invalid :N)
ext_check_w32:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    ldr x4, [x19, EC_PORTABLE]
    cbz x4, .cw_none
    bl ext_peek_tok
    cbz x0, .cw_none
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COLON
    b.ne .cw_none
    mov x0, x19
    add x1, x20, 1
    bl ext_peek_tok
    cbz x0, .cw_bad
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_INT
    b.ne .cw_bad
    ldr x4, [x0, sapphire.TK_HI]
    cbnz x4, .cw_bad
    ldr x4, [x0, sapphire.TK_LO]
    cmp x4, 32
    b.ne .cw_bad
    mov x0, 1
    b .cw_ret
.cw_bad:
    mov x0, -1
    b .cw_ret
.cw_none:
    mov x0, 0
.cw_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// ext_record_port_check(x0=ctx, x1=kind, x2=expr, x3=slot, x4=aux1, x5=aux2, x6=line)
ext_record_port_check:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0                 // ctx
    mov x20, x1                 // kind
    mov x21, x2                 // expr
    mov x22, x3                 // slot
    mov x23, x4                 // aux1
    mov x24, x5                 // aux2
    mov x25, x6                 // line

    ldr x8, [x28, sapphire.ST_PCHK_LEN]
    ldr x9, [x28, sapphire.ST_PCHK_CAP]
    cmp x8, x9
    b.lt .rpc_store
    mov x10, 64
    cbz x9, .rpc_alloc
    lsl x10, x9, 1
.rpc_alloc:
    mov x11, PCHK_SIZE
    mul x0, x10, x11
    str x10, [sp, -16]!
    bl sys.alloc
    ldr x10, [sp], 16
    mov x26, x0                 // new_buf
    ldr x8, [x28, sapphire.ST_PCHK_LEN]
    cbz x8, .rpc_setbuf
    ldr x1, [x28, sapphire.ST_PCHKS]
    mov x11, PCHK_SIZE
    mul x2, x8, x11             // bytes to copy (multiple of 8)
    mov x3, 0
.rpc_cp:
    cmp x3, x2
    b.ge .rpc_setbuf
    ldr x4, [x1, x3]
    str x4, [x26, x3]
    add x3, x3, 8
    b .rpc_cp
.rpc_setbuf:
    str x26, [x28, sapphire.ST_PCHKS]
    str x10, [x28, sapphire.ST_PCHK_CAP]
.rpc_store:
    ldr x8, [x28, sapphire.ST_PCHK_LEN]
    ldr x9, [x28, sapphire.ST_PCHKS]
    mov x10, PCHK_SIZE
    madd x7, x8, x10, x9
    add x8, x8, 1
    str x8, [x28, sapphire.ST_PCHK_LEN]
    str x20, [x7, PCHK_KIND]
    ldr x4, [x19, EC_MOD]
    str x4, [x7, PCHK_MOD]
    ldr x4, [x19, EC_SCOPE_PTR]
    ldr x4, [x4]
    str x4, [x7, PCHK_SCOPE]
    mov x4, 0
    ldr x5, [x19, EC_FRAME]
    cbz x5, .rpc_fid
    ldr x4, [x5, frames.FR_ID]
.rpc_fid:
    str x4, [x7, PCHK_FID]
    str x21, [x7, PCHK_EXPR]
    str x22, [x7, PCHK_SLOT]
    str x23, [x7, PCHK_AUX1]
    str x24, [x7, PCHK_AUX2]
    str x25, [x7, PCHK_LINE]
    ldr x4, [x19, EC_FILE]
    str x4, [x7, PCHK_FILE]

    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// validate_port_checks(): validate all deferred portable operand checks after parsing
validate_port_checks:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]

    ldr x20, [x28, sapphire.ST_PCHK_LEN]
    cbz x20, .vpc_ret
    bl core.reset_const_caches

    mov x19, 0                  // i = 0
.vpc_loop:
    cmp x19, x20
    b.ge .vpc_ret
    ldr x4, [x28, sapphire.ST_PCHKS]
    mov x5, PCHK_SIZE
    madd x21, x19, x5, x4       // PortCheck*

    ldr x4, [x21, PCHK_MOD]
    str x4, [x28, sapphire.ST_CUR_MOD]
    ldr x4, [x21, PCHK_SCOPE]
    str x4, [x28, sapphire.ST_CUR_SCOPE]
    ldr x4, [x21, PCHK_FID]
    str x4, [x28, sapphire.ST_EVAL_FRAME]
    mov x4, -1
    str x4, [x28, sapphire.ST_EVAL_REGION]
    str xzr, [x28, sapphire.ST_LAYOUT_ONLY]
    str xzr, [x28, sapphire.ST_ALLOW_UNRES]
    mov x4, 1
    str x4, [x28, sapphire.ST_DOLLAR_INV]
    mvn x4, xzr
    lsr x4, x4, 1
    str x4, [x28, sapphire.ST_MAX_ORD]

    ldr x0, [x21, PCHK_EXPR]
    bl expr.eval
    str xzr, [x28, sapphire.ST_EVAL_FRAME]
    str xzr, [x28, sapphire.ST_DOLLAR_INV]
    cbz x3, .vpc_next           // diagnostic already emitted
    tst x2, sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
    b.ne .vpc_err_int

    mov x22, x0                 // lo
    mov x23, x1                 // hi
    ldr x4, [x21, PCHK_KIND]
    cmp x4, PCHK_K_ALU
    b.eq .vpc_alu
    cmp x4, PCHK_K_MOV
    b.eq .vpc_mov
    cmp x4, PCHK_K_LOG
    b.eq .vpc_log
    cmp x4, PCHK_K_SHIFT
    b.eq .vpc_shift
    cmp x4, PCHK_K_SMEM
    b.eq .vpc_smem
    b .vpc_astk

.vpc_alu:
    cbnz x23, .vpc_err_rng
    cmp x22, 4095
    b.hi .vpc_err_rng
    b .vpc_next

.vpc_mov:
    cbz x23, .vpc_mpos
    cmn x23, 1
    b.ne .vpc_err_rng
    mov x4, -65536
    cmp x22, x4
    b.lo .vpc_err_rng
    b .vpc_next
.vpc_mpos:
    mov x4, 65535
    cmp x22, x4
    b.hi .vpc_err_rng
    b .vpc_next

.vpc_log:
    mov x24, 0                  // x86_ok
    mov x25, 0                  // a64_ok
    ldr x4, [x21, PCHK_AUX1]    // w32
    cbnz x4, .vpc_log_w32
    cbz x23, .vpc_log_64_fit
    cmn x23, 1
    b.ne .vpc_log_chk
    tbnz x22, 63, .vpc_log_64_fit
    b .vpc_log_chk
.vpc_log_64_fit:
    sxtw x4, w22
    cmp x4, x22
    cset x24, eq
    mov x0, x22
    mov x1, 64
    bl a64_enc.encode_bitmask
    mov x25, x0
    b .vpc_log_chk
.vpc_log_w32:
    cbz x23, .vpc_log_32_pos
    cmn x23, 1
    b.ne .vpc_log_chk
    asr x4, x22, 31
    cmn x4, 1
    b.ne .vpc_log_chk
    b .vpc_log_32_fit
.vpc_log_32_pos:
    lsr x4, x22, 32
    cbnz x4, .vpc_log_chk
.vpc_log_32_fit:
    mov x24, 1
    and x0, x22, 0xffffffff
    mov x1, 32
    bl a64_enc.encode_bitmask
    mov x25, x0
.vpc_log_chk:
    cbz x24, .vpc_log_err
    cbz x25, .vpc_log_err
    ldr x26, [x21, PCHK_SLOT]
    cbz x26, .vpc_next
    sxtw x0, w22                // norm_lo
    asr x1, x0, 63              // norm_hi
    ldr x2, [x21, PCHK_LINE]
    ldr x3, [x21, PCHK_FILE]
    bl expr.make_int
    str x0, [x26]
    b .vpc_next
.vpc_log_err:
    adr x2, ext_m_log_imm_both
    cbz x24, .vpc_log_err_x
    adr x2, ext_m_log_imm_a64
    b .vpc_emit_err
.vpc_log_err_x:
    cbz x25, .vpc_emit_err
    adr x2, ext_m_log_imm_x64
    b .vpc_emit_err

.vpc_shift:
    cbnz x23, .vpc_err_sh
    cbz x22, .vpc_err_sh
    mov x4, 63
    mov x5, 31
    ldr x6, [x21, PCHK_AUX1]    // w32
    cmp x6, 0
    csel x4, x5, x4, ne
    cmp x22, x4
    b.hi .vpc_err_sh
    b .vpc_next

.vpc_smem:
    cbnz x23, .vpc_err_spill
    tbnz x22, 63, .vpc_err_spill
    ldr x4, [x21, PCHK_AUX1]    // access_bytes
    ldr x5, [x21, PCHK_AUX2]    // frame_limit
    cmp x22, x5
    b.hi .vpc_err_spill
    add x6, x22, x4
    cmp x6, x5
    b.hi .vpc_err_spill
    b .vpc_next

.vpc_astk:
    cbnz x23, .vpc_err_astk
    tbnz x22, 63, .vpc_err_astk
    ldr x5, [x21, PCHK_AUX2]    // frame_limit
    cmp x22, x5
    b.hs .vpc_err_astk
    b .vpc_next

.vpc_err_int:
    adr x2, ext_m_port_int
    b .vpc_emit_err
.vpc_err_rng:
    adr x2, ext_m_imm_rng
    b .vpc_emit_err
.vpc_err_sh:
    adr x2, ext_m_port_sh
    b .vpc_emit_err
.vpc_err_spill:
    adr x2, ext_m_port_spill
    b .vpc_emit_err
.vpc_err_astk:
    adr x2, ext_m_as_oob
.vpc_emit_err:
    ldr x0, [x21, PCHK_FILE]
    ldr x1, [x21, PCHK_LINE]
    bl sys.diag_err
.vpc_next:
    add x19, x19, 1
    b .vpc_loop

.vpc_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// ext_phys_reg_name(x0=reg_num, x1=is_32) -> x0=cstr
ext_phys_reg_name:
    ldr x2, [x28, sapphire.ST_ARCH]
    cmp x2, sapphire.ARCH_AARCH64
    b.eq .prn_a64
    adr x3, ext_x64_r64_tbl
    adr x4, ext_x64_r32_tbl
    cmp x1, 0
    csel x3, x4, x3, ne
    and x0, x0, 15
    ldr x0, [x3, x0, lsl 3]
    ret
.prn_a64:
    adr x3, ext_a64_x_tbl
    adr x4, ext_a64_w_tbl
    cmp x1, 0
    csel x3, x4, x3, ne
    cmp x0, 30
    b.ls .prn_a64_ok
    mov x0, 0
.prn_a64_ok:
    ldr x0, [x3, x0, lsl 3]
    ret

// ext_resolve_at_line(x0=ctx, x1=out_buf, x2=max_toks, x3=line) -> x0=out_ntoks or -1 on error
// Token-level resolution of `@name` / `@name:32` into native register operand tokens with source line provenance.
ext_resolve_at_line:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0                 // ctx
    mov x20, x1                 // out_buf
    sub x21, x2, 1              // max_toks - 1 (reserve trailing NEWLINE)
    mov x22, x3                 // line
    mov x23, 0                  // out_cnt = 0

.ral_lp:
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .ral_done
    mov x24, x0                 // cur Tok*
    ldr x4, [x24, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EOF
    b.eq .ral_done
    cmp x4, sapphire.TOK_NEWLINE
    b.eq .ral_consume_nl

    cmp x23, x21
    b.ge .ral_err_long

    cmp x4, sapphire.TOK_AT
    b.eq .ral_at

    // Copy Token verbatim (5 u64s = 40 bytes)
    mov x5, sapphire.TK_SIZE
    madd x6, x23, x5, x20
    ldr x7, [x24, sapphire.TK_KIND]
    str x7, [x6, sapphire.TK_KIND]
    ldr x7, [x24, sapphire.TK_LINE]
    str x7, [x6, sapphire.TK_LINE]
    ldr x7, [x24, sapphire.TK_TEXT]
    str x7, [x6, sapphire.TK_TEXT]
    ldr x7, [x24, sapphire.TK_LO]
    str x7, [x6, sapphire.TK_LO]
    ldr x7, [x24, sapphire.TK_HI]
    str x7, [x6, sapphire.TK_HI]
    add x23, x23, 1
    mov x0, x19
    mov x1, 1
    bl ext_adv
    b .ral_lp

.ral_at:
    // `@name` is only valid as a register operand, not in mnemonic position
    cbz x23, .ral_err_at_pos
    ldr x25, [x24, sapphire.TK_LINE] // provenance line of '@'
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume '@'

    mov x0, x19
    bl ext_cur_tok
    cbz x0, .ral_err_at
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .ral_err_at
    ldr x1, [x0, sapphire.TK_TEXT]
    mov x26, x1                 // save ident name for unmapped pin check
    mov x0, x19
    bl ext_find_alias
    cmp x0, 0
    b.lt .ral_err_unk
    mov x26, x0                 // phys reg_num
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume alias ident

    // Optional `:32`
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .ral_emit_reg64
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COLON
    b.ne .ral_emit_reg64
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume ':'
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .ral_err_at
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_INT
    b.ne .ral_err_at
    ldr x4, [x0, sapphire.TK_HI]
    cbnz x4, .ral_err_at
    ldr x4, [x0, sapphire.TK_LO]
    cmp x4, 32
    b.ne .ral_err_at
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume '32'
    mov x1, 1                   // is_32 = 1
    b .ral_emit_reg
.ral_emit_reg64:
    mov x1, 0                   // is_32 = 0
.ral_emit_reg:
    mov x0, x26
    bl ext_phys_reg_name
    mov x5, sapphire.TK_SIZE
    madd x6, x23, x5, x20
    mov x7, sapphire.TOK_IDENT
    str x7,  [x6, sapphire.TK_KIND]
    str x25, [x6, sapphire.TK_LINE]  // exact source provenance line
    str x0,  [x6, sapphire.TK_TEXT]
    str xzr, [x6, sapphire.TK_LO]
    str xzr, [x6, sapphire.TK_HI]
    add x23, x23, 1
    b .ral_lp

.ral_consume_nl:
    mov x0, x19
    mov x1, 1
    bl ext_adv
.ral_done:
    // Append trailing TOK_NEWLINE
    mov x5, sapphire.TK_SIZE
    madd x6, x23, x5, x20
    mov x7, sapphire.TOK_NEWLINE
    str x7,  [x6, sapphire.TK_KIND]
    str x22, [x6, sapphire.TK_LINE]
    str xzr, [x6, sapphire.TK_TEXT]
    str xzr, [x6, sapphire.TK_LO]
    str xzr, [x6, sapphire.TK_HI]
    add x0, x23, 1
    b .ral_ret

.ral_err_at_pos:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_at_op
    bl ext_err
    b .ral_fail
.ral_err_unk:
    mov x0, x19
    mov x1, x26
    mov x2, x25
    bl ext_check_unmapped_pin
    cbnz x0, .ral_fail
    mov x0, x19
    mov x1, x25
    adr x2, ext_m_unk_alias
    bl ext_err
    b .ral_fail
.ral_err_long:
.ral_err_at:
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_bad_at
    bl ext_err
.ral_fail:
    mov x0, x19
    bl ext_skip_eol
    mov x0, -1
.ral_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// ext_emit_ret(x0=ctx, x1=line)
// Emits native `ret` keeping SN_SUGAR = 1 so --expand prints it.
ext_emit_ret:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    ldr x4, [x28, sapphire.ST_ARCH]
    cmp x4, sapphire.ARCH_AARCH64
    b.eq .er_a64
    adr x1, ext_kw_ret
    mov x2, 0
    mov x3, x20
    bl ext_alloc_x86
    b .er_emit
.er_a64:
    adr x1, ext_kw_ret
    mov x2, 0
    mov x3, x20
    bl ext_alloc_a64
.er_emit:
    mov x1, x0
    mov x0, x19
    mov x2, x20
    bl ext_emit_stmt
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// ext_parse_port_movi(x0=ctx, x1=line)
// Handles `movi @alias, expr` inside a portable block.
ext_parse_port_movi:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x0, 64 * sapphire.TK_SIZE
    bl sys.alloc
    mov x21, x0                 // line_buf
    mov x0, x19
    mov x1, x21
    mov x2, 64
    mov x3, x20
    bl ext_resolve_at_line
    cmp x0, 0
    b.lt .pm_ret
    mov x22, x0                 // line_ntoks
    sub sp, sp, 80
    str xzr, [sp, 64]           // line_pos = 0
    add x2, sp, 64
    ldr x3, [x19, EC_FILE]
    ldr x4, [x19, EC_MOD]
    ldr x5, [x19, EC_SCOPE_PTR]
    ldr x5, [x5]
    ldr x6, [x19, EC_BITS]
    str x21, [sp, frames.MA_TOKS]
    str x22, [sp, frames.MA_NTOKS]
    str x2, [sp, frames.MA_POS_PTR]
    str x3, [sp, frames.MA_FILE]
    str x4, [sp, frames.MA_MOD]
    str x5, [sp, frames.MA_SCOPE]
    str x6, [sp, frames.MA_BITS]
    mov x0, sp
    bl frames.try_expand_mech_insn
    add sp, sp, 80
    cbnz x0, .pm_ret
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_raw
    bl ext_err
.pm_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// ext_parse_native_arm(x0=ctx, x1=is_abi, x2=line)
// Parses `if_arch`/`if_abi` ... `elseif_arch`/`elseif_abi` ... `else` ... `end` inside `do portable`.
ext_parse_native_arm:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    mov x19, x0                 // ctx
    mov x20, x2                 // line
    mov x22, 0                  // taken = 0
    mov x23, 0                  // seen_else = 0

    // Consume `if_arch` / `if_abi` and evaluate initial condition
    mov x21, x1                 // is_abi
    mov x1, 1
    bl ext_adv
    cbnz x21, .na_ev_abi
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    ldr x4, [x19, EC_BITS]
    mov x5, x20
    bl core_decl.eval_arch_cond
    b .na_ev_done
.na_ev_abi:
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    mov x4, x20
    bl core_decl.eval_abi_cond
.na_ev_done:
    mov x24, x0                 // cur_active
    cbz x24, .na_init_eol
    mov x22, 1                  // taken = 1
.na_init_eol:
    mov x0, x19
    bl ext_expect_eol

.na_arm_loop:
    cbz x24, .na_skip_arm

    // ---- Active native arm ----
    ldr x4, [x19, EC_NATIVE]
    str x4, [sp, -16]!          // save prev in_native
    mov x4, 1
    str x4, [x19, EC_NATIVE]

.na_act_lp:
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .na_act_eof
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EOF
    b.eq .na_act_eof
    cmp x4, sapphire.TOK_NEWLINE
    b.ne .na_act_lbls
    mov x0, x19
    mov x1, 1
    bl ext_adv
    b .na_act_lp

.na_act_lbls:
    mov x0, x19
    bl ext_cur_tok
    mov x25, x0
    ldr x4, [x25, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.eq .na_lbl_pk
    cmp x4, sapphire.TOK_DOT_IDENT
    b.ne .na_act_stmt
.na_lbl_pk:
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    cbz x0, .na_act_stmt
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_COLON
    b.ne .na_act_stmt
    mov x0, x19
    mov x1, 2
    bl ext_adv
    ldr x4, [x25, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT_IDENT
    cset x0, eq
    ldr x1, [x25, sapphire.TK_TEXT]
    ldr x2, [x19, EC_MOD]
    ldr x3, [x19, EC_SCOPE_PTR]
    ldr x4, [x19, EC_BITS]
    ldr x5, [x19, EC_FILE]
    ldr x6, [x25, sapphire.TK_LINE]
    sub sp, sp, 64
    str x0, [sp, core.DULA_IS_LOCAL]
    str x1, [sp, core.DULA_NAME]
    str x2, [sp, core.DULA_MOD]
    str x3, [sp, core.DULA_SCOPE_PTR]
    str x4, [sp, core.DULA_BITS]
    str x5, [sp, core.DULA_FILE]
    str x6, [sp, core.DULA_LINE]
    mov x0, sp
    bl core.define_user_label
    add sp, sp, 64
    b .na_act_lbls

.na_act_stmt:
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .na_act_eof
    mov x25, x0
    ldr x4, [x25, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EOF
    b.eq .na_act_eof
    cmp x4, sapphire.TOK_NEWLINE
    b.ne .na_act_id
    mov x0, x19
    mov x1, 1
    bl ext_adv
    b .na_act_lp

.na_act_id:
    cmp x4, sapphire.TOK_IDENT
    b.ne .na_act_bad
    ldr x26, [x25, sapphire.TK_TEXT]
    ldr x27, [x25, sapphire.TK_LINE]

    // Check arm terminators: end, else, elseif_arch, elseif_abi
    mov x0, x26
    adr x1, ext_kw_end
    bl sys.streq
    cbnz x0, .na_act_hit_end
    mov x0, x26
    adr x1, ext_kw_else
    bl sys.streq
    cbnz x0, .na_act_hit_else
    mov x0, x26
    adr x1, ext_kw_eif_arch
    bl sys.strcaseeq
    cbnz x0, .na_act_hit_eif_arch
    mov x0, x26
    adr x1, ext_kw_eif_abi
    bl sys.strcaseeq
    cbnz x0, .na_act_hit_eif_abi

    // Nested if_arch / if_abi inside native arm
    mov x0, x26
    adr x1, ext_kw_if_arch
    bl sys.strcaseeq
    cbnz x0, .na_act_nested_arch
    mov x0, x26
    adr x1, ext_kw_if_abi
    bl sys.strcaseeq
    cbnz x0, .na_act_nested_abi

    // Reject directives inside native arm
    mov x0, x26
    bl core.is_directive
    cbnz x0, .na_act_dir

    // Native instruction line with token-level @name / @name:32 resolution
    mov x0, 64 * sapphire.TK_SIZE
    bl sys.alloc
    mov x21, x0                 // line_buf
    mov x0, x19
    mov x1, x21
    mov x2, 64
    mov x3, x27
    bl ext_resolve_at_line
    cmp x0, 0
    b.lt .na_act_lp
    mov x26, x0                 // line_ntoks

    // Try mechanical expansions (movi/addr/ldsym) first
    str xzr, [sp, -16]!         // line_pos = 0
    sub sp, sp, 64
    add x2, sp, 64
    ldr x3, [x19, EC_FILE]
    ldr x4, [x19, EC_MOD]
    ldr x5, [x19, EC_SCOPE_PTR]
    ldr x5, [x5]
    ldr x6, [x19, EC_BITS]
    str x21, [sp, frames.MA_TOKS]
    str x26, [sp, frames.MA_NTOKS]
    str x2, [sp, frames.MA_POS_PTR]
    str x3, [sp, frames.MA_FILE]
    str x4, [sp, frames.MA_MOD]
    str x5, [sp, frames.MA_SCOPE]
    str x6, [sp, frames.MA_BITS]
    mov x0, sp
    bl frames.try_expand_mech_insn
    add sp, sp, 64
    cbnz x0, .na_act_mech_done

    // Parse native x86-64 or AArch64 instruction
    ldr x4, [x28, sapphire.ST_ARCH]
    cmp x4, sapphire.ARCH_AARCH64
    b.eq .na_act_a64
    mov x0, x21
    mov x1, x26
    mov x2, sp
    ldr x3, [x19, EC_FILE]
    ldr x4, [x19, EC_BITS]
    bl x86_enc.parse_insn
    b .na_act_parsed
.na_act_a64:
    mov x0, x21
    mov x1, x26
    mov x2, sp
    ldr x3, [x19, EC_FILE]
    bl a64_enc.parse_insn
.na_act_parsed:
    cbz x0, .na_act_mech_done
    mov x25, x0                 // insn*
    mov x0, x21
    mov x1, x26
    mov x2, sp
    ldr x3, [x19, EC_FILE]
    bl core.expect_eol
    // Emit keeping SN_SUGAR = 1 so --expand shows native-arm instructions with resolved regs & spans
    mov x0, x19
    mov x1, x25
    mov x2, x27
    bl ext_emit_stmt
.na_act_mech_done:
    add sp, sp, 16
    b .na_act_lp

.na_act_nested_arch:
    mov x0, x19
    mov x1, 0
    mov x2, x27
    bl ext_parse_native_arm
    b .na_act_lp
.na_act_nested_abi:
    mov x0, x19
    mov x1, 1
    mov x2, x27
    bl ext_parse_native_arm
    b .na_act_lp
.na_act_dir:
    mov x0, x19
    mov x1, x27
    adr x2, ext_m_dir
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
    b .na_act_lp
.na_act_bad:
    mov x0, x19
    ldr x1, [x25, sapphire.TK_LINE]
    adr x2, ext_m_bad_st
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
    b .na_act_lp

.na_act_eof:
    ldr x4, [sp], 16
    str x4, [x19, EC_NATIVE]
    b .na_eof
.na_act_hit_end:
    ldr x4, [sp], 16
    str x4, [x19, EC_NATIVE]
    b .na_on_end
.na_act_hit_else:
    ldr x4, [sp], 16
    str x4, [x19, EC_NATIVE]
    b .na_on_else
.na_act_hit_eif_arch:
    ldr x4, [sp], 16
    str x4, [x19, EC_NATIVE]
    mov x21, 0
    b .na_on_eif
.na_act_hit_eif_abi:
    ldr x4, [sp], 16
    str x4, [x19, EC_NATIVE]
    mov x21, 1
    b .na_on_eif

    // ---- Inactive native arm (skip without emitting or validating instructions) ----
.na_skip_arm:
    mov x25, 0                  // depth = 0
.na_sk_lp:
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .na_eof
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EOF
    b.eq .na_eof
    cmp x4, sapphire.TOK_NEWLINE
    b.ne .na_sk_tok
    mov x0, x19
    mov x1, 1
    bl ext_adv
    b .na_sk_lp
.na_sk_tok:
    cmp x4, sapphire.TOK_IDENT
    b.ne .na_sk_line
    ldr x26, [x0, sapphire.TK_TEXT]
    ldr x27, [x0, sapphire.TK_LINE]

    // Check if followed by EOL (for `end` / `else` / `do`)
    mov x0, x19
    mov x1, 1
    bl ext_peek_tok
    bl ext_is_eol
    mov x21, x0                 // next_is_eol

    cbnz x25, .na_sk_nested
    // depth == 0: check terminators
    cbz x21, .na_sk_d0_eif
    mov x0, x26
    adr x1, ext_kw_end
    bl sys.streq
    cbnz x0, .na_on_end
    mov x0, x26
    adr x1, ext_kw_else
    bl sys.streq
    cbnz x0, .na_on_else
.na_sk_d0_eif:
    mov x0, x26
    adr x1, ext_kw_eif_arch
    bl sys.strcaseeq
    cbnz x0, .na_sk_hit_eif_arch
    mov x0, x26
    adr x1, ext_kw_eif_abi
    bl sys.strcaseeq
    cbnz x0, .na_sk_hit_eif_abi
    b .na_sk_chk_open

.na_sk_nested:
    cbz x21, .na_sk_chk_open
    mov x0, x26
    adr x1, ext_kw_end
    bl sys.streq
    cbz x0, .na_sk_chk_open
    sub x25, x25, 1
    b .na_sk_line

.na_sk_chk_open:
    mov x0, x26
    adr x1, ext_kw_if_arch
    bl sys.strcaseeq
    cbnz x0, .na_sk_inc
    mov x0, x26
    adr x1, ext_kw_if_abi
    bl sys.strcaseeq
    cbnz x0, .na_sk_inc
    mov x0, x26
    mov x1, x21
    bl core_decl.is_end_closed_opener
    cbz x0, .na_sk_line
.na_sk_inc:
    add x25, x25, 1
.na_sk_line:
    mov x0, x19
    bl ext_skip_eol
    b .na_sk_lp

.na_sk_hit_eif_arch:
    mov x21, 0
    b .na_on_eif
.na_sk_hit_eif_abi:
    mov x21, 1

    // ---- Arm transitions ----
.na_on_eif:
    cbnz x23, .na_err_eif
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume elseif_arch / elseif_abi
    cbnz x22, .na_eif_skip      // already taken
    cbnz x21, .na_eif_abi
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    ldr x4, [x19, EC_BITS]
    mov x5, x27
    bl core_decl.eval_arch_cond
    b .na_eif_ev
.na_eif_abi:
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    mov x4, x27
    bl core_decl.eval_abi_cond
.na_eif_ev:
    mov x24, x0
    cbz x24, .na_eif_eol
    mov x22, 1
.na_eif_eol:
    mov x0, x19
    bl ext_expect_eol
    b .na_arm_loop
.na_eif_skip:
    mov x24, 0
    mov x0, x19
    bl ext_skip_eol
    b .na_arm_loop

.na_on_else:
    cbnz x23, .na_err_else
    mov x23, 1
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume 'else'
    mov x0, x19
    bl ext_expect_eol
    cmp x22, 0
    cset x24, eq                // cur_active = !taken
    mov x22, 1
    b .na_arm_loop

.na_on_end:
    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume 'end'
    mov x0, x19
    bl ext_expect_eol
    b .na_ret

.na_err_eif:
    mov x0, x19
    mov x1, x27
    adr x2, ext_m_na_eif
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
    b .na_arm_loop
.na_err_else:
    mov x0, x19
    mov x1, x27
    adr x2, ext_m_na_else
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
    b .na_arm_loop
.na_eof:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_eof
    bl ext_err
.na_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// ext_parse_port_frame(x0=ctx, x1=line)
// Parses `frame [save ...] [locals(...)] [outargs ...] [align 16] ... end` inside `do portable`.
// Reuses existing `frames.parse_open_portable` / `frames.emit_epilogue` recipes.
ext_parse_port_frame:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // ctx
    mov x20, x1                 // kw_line

    ldr x4, [x19, EC_FRAME]
    cbnz x4, .pf_nest
    ldr x4, [x28, sapphire.ST_ACT_FRAME]
    cbnz x4, .pf_nest

    mov x0, x19
    mov x1, 1
    bl ext_adv                  // consume 'frame'

    mov x0, frames.FR_SIZE
    bl sys.alloc
    mov x21, x0                 // ActiveFrame*

    sub sp, sp, 96
    ldr x0, [x19, EC_MOD]
    ldr x1, [x19, EC_SCOPE_PTR]
    ldr x1, [x1]
    ldr x2, [x19, EC_BITS]
    ldr x3, [x19, EC_TOKS]
    ldr x4, [x19, EC_NTOKS]
    ldr x5, [x19, EC_POS_PTR]
    ldr x6, [x19, EC_FILE]
    str x0, [sp, frames.POA_MOD]
    str x1, [sp, frames.POA_SCOPE]
    str x2, [sp, frames.POA_BITS]
    str x3, [sp, frames.POA_TOKS]
    str x4, [sp, frames.POA_NTOKS]
    str x5, [sp, frames.POA_POS_PTR]
    str x6, [sp, frames.POA_FILE]
    str x20, [sp, frames.POA_KW_LINE]
    str xzr, [sp, frames.POA_COND_DEPTH]
    str x21, [sp, frames.POA_OUT_FR]
    mov x0, sp
    bl frames.parse_open_portable
    add sp, sp, 96
    cbz x0, .pf_ret

    str x21, [x19, EC_FRAME]
    mov x0, x19
    bl ext_push_scope
    mov x0, x19
    mov x1, STOP_END
    bl ext_parse_block
    mov x22, x0                 // stop_reason
    mov x0, x19
    bl ext_pop_scope

    cmp x22, STOP_END
    b.ne .pf_cleanup
    ldr x0, [x19, EC_MOD]
    ldr x1, [x19, EC_SCOPE_PTR]
    ldr x1, [x1]
    ldr x2, [x19, EC_BITS]
    mov x3, x21                 // fr*
    ldr x4, [x19, EC_FILE]
    ldr x5, [x19, EC_END_LINE]
    bl frames.emit_epilogue
.pf_cleanup:
    bl debug_info.pop_frame_exp
    str xzr, [x21, frames.FR_ACTIVE]
    str xzr, [x28, sapphire.ST_ACT_FRAME]
    str xzr, [x19, EC_FRAME]
    b .pf_ret

.pf_nest:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_fnest
    bl ext_err
    mov x0, x19
    bl ext_skip_eol
.pf_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ext_parse_port_at_reg(x0=ctx, x1=line) -> x0=rnum (0..30) or -1 on error
// Parses a 64-bit portable `@alias` operand (rejects physical registers and `:32`).
ext_parse_port_at_reg:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    bl ext_cur_tok
    mov x21, x0
    cbz x21, .par_err_exp_line
    ldr x4, [x21, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_AT
    b.eq .par_at
    cmp x4, sapphire.TOK_IDENT
    b.ne .par_err_exp_tok
    ldr x0, [x21, sapphire.TK_TEXT]
    bl ext_is_any_arch_reg
    cbnz x0, .par_err_phys_tok
.par_err_exp_tok:
    mov x0, x19
    ldr x1, [x21, sapphire.TK_LINE]
    adr x2, ext_m_exp_at_reg
    bl ext_err
    b .par_fail
.par_err_exp_line:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_exp_at_reg
    bl ext_err
    b .par_fail
.par_at:
    ldr x22, [x21, sapphire.TK_LINE]  // at_line
    mov x0, x19
    mov x1, 1
    bl ext_adv                      // consume '@'
    mov x0, x19
    bl ext_cur_tok
    mov x21, x0
    cbz x21, .par_err_bad_at
    ldr x4, [x21, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .par_err_bad_at
    mov x0, x19
    ldr x1, [x21, sapphire.TK_TEXT]
    bl ext_find_alias
    cmp x0, 0
    b.ge .par_found
    ldr x0, [x21, sapphire.TK_TEXT]
    bl ext_is_any_arch_reg
    cbnz x0, .par_err_phys_tok
    mov x0, x19
    mov x1, x22
    adr x2, ext_m_unk_alias
    bl ext_err
    b .par_fail
.par_found:
    mov x22, x0                     // rnum
    mov x0, x19
    mov x1, 1
    bl ext_adv                      // consume alias ident
    mov x0, x19
    bl ext_cur_tok
    mov x21, x0
    cbz x21, .par_ok
    ldr x4, [x21, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COLON
    b.ne .par_ok
    mov x0, x19
    ldr x1, [x21, sapphire.TK_LINE]
    adr x2, ext_m_at_64
    bl ext_err
    b .par_fail
.par_ok:
    mov x0, x22
    b .par_ret
.par_err_phys_tok:
    mov x0, x19
    ldr x1, [x21, sapphire.TK_LINE]
    adr x2, ext_m_port_phys
    bl ext_err
    b .par_fail
.par_err_bad_at:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_bad_at
    bl ext_err
.par_fail:
    mov x0, -1
.par_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// ext_parse_port_addr_near(x0=ctx, x1=line)
// `addr.near @d, sym` -> A64 `adr Xd, sym` | x86-64 `lea d, [rel sym]`
ext_parse_port_addr_near:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov x1, 3
    bl ext_adv                      // consume 'addr', '.', 'near'
    mov x0, x19
    mov x1, x20
    bl ext_parse_port_at_reg
    cmp x0, 0
    b.lt .an_fail
    mov x21, x0                     // dst_rnum
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .an_err_comma
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .an_err_comma
    mov x0, x19
    mov x1, 1
    bl ext_adv                      // consume ','
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .an_err_sym
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_NEWLINE
    b.eq .an_err_sym
    cmp x4, sapphire.TOK_EOF
    b.eq .an_err_sym
    cmp x4, sapphire.TOK_IDENT
    b.ne .an_parse_sym
    mov x23, x0
    ldr x0, [x23, sapphire.TK_TEXT]
    bl ext_is_any_arch_reg
    cbz x0, .an_parse_sym
    mov x0, x19
    ldr x1, [x23, sapphire.TK_LINE]
    adr x2, ext_m_port_phys
    bl ext_err
    b .an_fail
.an_parse_sym:
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    bl expr.parse
    cbz x0, .an_fail
    mov x22, x0                     // sym Expr*
    mov x0, x19
    bl ext_expect_eol
    ldr x4, [x28, sapphire.ST_ARCH]
    cmp x4, sapphire.ARCH_AARCH64
    b.eq .an_a64
    // x86-64: lea d, [rel sym]
    mov x0, x19
    adr x1, ext_mn_lea
    mov x2, 2
    mov x3, x20
    bl ext_alloc_x86
    mov x23, x0
    add x0, x23, x86_enc.XI_OPS
    mov x1, x86_enc.XR_GP64
    mov x2, x21
    mov x3, x20
    bl ext_xop_reg
    add x0, x23, x86_enc.XI_OPS + x86_enc.XO_SIZE
    mov x4, x86_enc.XOP_MEM
    str x4, [x0, x86_enc.XO_KIND]
    str x20, [x0, x86_enc.XO_LINE]
    mov x4, -1
    str x4, [x0, x86_enc.XO_RCLS]
    mov x4, x86_enc.XAM_REL
    str x4, [x0, x86_enc.XO_RNUM]
    mov x4, 1
    str x4, [x0, x86_enc.XO_SCALE]
    str x22, [x0, x86_enc.XO_DISP]
    mov x0, x19
    mov x1, x23
    mov x2, x20
    bl ext_emit_stmt
    b .an_ret
.an_a64:
    // AArch64: adr Xd, sym
    mov x0, x19
    adr x1, ext_mn_adr
    mov x2, 2
    mov x3, x20
    bl ext_alloc_a64
    mov x23, x0
    add x0, x23, a64_enc.AI_OPS
    mov x1, a64_enc.RCLS_X
    mov x2, x21
    mov x3, x20
    bl ext_aop_reg
    add x0, x23, a64_enc.AI_OPS + a64_enc.AO_SIZE
    mov x1, x22
    mov x2, x20
    bl ext_aop_imm
    mov x0, x19
    mov x1, x23
    mov x2, x20
    bl ext_emit_stmt
    b .an_ret
.an_err_comma:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_an_comma
    bl ext_err
    b .an_fail
.an_err_sym:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_an_sym
    bl ext_err
.an_fail:
    mov x0, x19
    bl ext_skip_eol
.an_ret:
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ext_parse_port_addr_stack(x0=ctx, x1=line)
// `addr_stack @d, frame.<slot>[+const]` -> A64 `add Xd, sp, off` | x86-64 `lea d, [rsp + off]`
ext_parse_port_addr_stack:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov x1, 1
    bl ext_adv                      // consume 'addr_stack'
    ldr x4, [x19, EC_FRAME]
    cbz x4, .as_err_frame
    mov x0, x19
    mov x1, x20
    bl ext_parse_port_at_reg
    cmp x0, 0
    b.lt .as_fail
    mov x21, x0                     // dst_rnum
    mov x0, x19
    bl ext_cur_tok
    cbz x0, .as_err_comma
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .as_err_comma
    mov x0, x19
    mov x1, 1
    bl ext_adv                      // consume ','
    ldr x0, [x19, EC_TOKS]
    ldr x1, [x19, EC_NTOKS]
    ldr x2, [x19, EC_POS_PTR]
    ldr x3, [x19, EC_FILE]
    bl expr.parse
    cbz x0, .as_fail
    mov x22, x0                     // off Expr*
    mov x0, x19
    bl ext_expect_eol
    ldr x4, [x19, EC_FRAME]
    ldr x5, [x4, frames.FR_OUTARGS_SZ]
    ldr x6, [x4, frames.FR_LOCALS_SZ]
    add x5, x5, x6              // limit = outargs + locals
    mov x0, x19
    mov x1, PCHK_K_ASTK
    mov x2, x22
    mov x3, 0
    mov x4, 0
    mov x6, x20
    bl ext_record_port_check
    ldr x4, [x28, sapphire.ST_ARCH]
    cmp x4, sapphire.ARCH_AARCH64
    b.eq .as_a64
    // x86-64: lea d, [rsp + off]
    mov x0, x19
    adr x1, ext_mn_lea
    mov x2, 2
    mov x3, x20
    bl ext_alloc_x86
    mov x23, x0
    add x0, x23, x86_enc.XI_OPS
    mov x1, x86_enc.XR_GP64
    mov x2, x21
    mov x3, x20
    bl ext_xop_reg
    add x0, x23, x86_enc.XI_OPS + x86_enc.XO_SIZE
    mov x1, 0                       // sz_hint = 0
    mov x2, 4                       // rsp
    mov x3, x20
    mov x4, x22                     // disp Expr*
    mov x5, -1                      // no idx
    mov x6, 1
    bl ext_xop_mem
    mov x0, x19
    mov x1, x23
    mov x2, x20
    bl ext_emit_stmt
    b .as_ret
.as_a64:
    // AArch64: add Xd, sp, off
    mov x0, x19
    adr x1, ext_mn_add
    mov x2, 3
    mov x3, x20
    bl ext_alloc_a64
    mov x23, x0
    add x0, x23, a64_enc.AI_OPS
    mov x1, a64_enc.RCLS_X
    mov x2, x21
    mov x3, x20
    bl ext_aop_reg
    add x0, x23, a64_enc.AI_OPS + a64_enc.AO_SIZE
    mov x1, a64_enc.RCLS_SP
    mov x2, 31
    mov x3, x20
    bl ext_aop_reg
    add x0, x23, a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
    mov x1, x22
    mov x2, x20
    bl ext_aop_imm
    mov x0, x19
    mov x1, x23
    mov x2, x20
    bl ext_emit_stmt
    b .as_ret
.as_err_frame:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_as_frame
    bl ext_err
    b .as_fail
.as_err_comma:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_as_comma
    bl ext_err
    b .as_fail
.as_err_oob:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_as_oob
    bl ext_err
    b .as_ret
.as_fail:
    mov x0, x19
    bl ext_skip_eol
.as_ret:
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ext_parse_port_tail_invoke(x0=ctx, x1=line)
// `tail_invoke label` -> A64 `b label` | x86-64 `jmp label` (only outside `frame`)
ext_parse_port_tail_invoke:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1
    ldr x4, [x19, EC_FRAME]
    cbnz x4, .ti_err_frame
    mov x1, 1
    bl ext_adv                      // consume 'tail_invoke'
    mov x0, x19
    mov x1, x20
    bl ext_parse_label_target
    cbz x0, .ti_fail
    mov x21, x0
    mov x0, x19
    bl ext_expect_eol
    mov x0, x19
    mov x1, x21
    mov x2, x20
    bl ext_emit_jump_expr
    b .ti_ret
.ti_err_frame:
    mov x0, x19
    mov x1, x20
    adr x2, ext_m_port_tinv_fr
    bl ext_err
.ti_fail:
    mov x0, x19
    bl ext_skip_eol
.ti_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// ext_parse_port_invoke_ind(x0=ctx, x1=is_tail, x2=line)
// `invoke_ind @r` -> A64 `blr Xr` | x86-64 `call r`
// `tail_invoke_ind @r` -> A64 `br Xr` | x86-64 `jmp r` (only outside `frame`)
ext_parse_port_invoke_ind:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0
    mov x20, x1                     // is_tail
    mov x21, x2                     // line
    cbnz x20, .ii_chk_tail
    ldr x4, [x19, EC_FRAME]
    cbz x4, .ii_adv
    ldr x5, [x4, frames.FR_CALL_ALIGN]
    cbnz x5, .ii_adv
    mov x0, x19
    mov x1, x21
    adr x2, ext_m_port_ind_al
    bl ext_err
    b .ii_fail
.ii_chk_tail:
    ldr x4, [x19, EC_FRAME]
    cbz x4, .ii_adv
    mov x0, x19
    mov x1, x21
    adr x2, ext_m_port_tind_fr
    bl ext_err
    b .ii_fail
.ii_adv:
    mov x0, x19
    mov x1, 1
    bl ext_adv                      // consume keyword
    mov x0, x19
    mov x1, x21
    bl ext_parse_port_at_reg
    cmp x0, 0
    b.lt .ii_fail
    mov x22, x0                     // rnum
    mov x0, x19
    bl ext_expect_eol
    ldr x4, [x28, sapphire.ST_ARCH]
    cmp x4, sapphire.ARCH_AARCH64
    b.eq .ii_a64
    // x86-64: call r / jmp r
    adr x1, ext_mn_call
    adr x4, ext_mn_jmp
    cmp x20, 0
    csel x1, x4, x1, ne
    mov x0, x19
    mov x2, 1
    mov x3, x21
    bl ext_alloc_x86
    mov x23, x0
    add x0, x23, x86_enc.XI_OPS
    mov x1, x86_enc.XR_GP64
    mov x2, x22
    mov x3, x21
    bl ext_xop_reg
    mov x0, x19
    mov x1, x23
    mov x2, x21
    bl ext_emit_stmt
    b .ii_ret
.ii_a64:
    // AArch64: blr Xr / br Xr
    adr x1, ext_mn_blr
    adr x4, ext_mn_br
    cmp x20, 0
    csel x1, x4, x1, ne
    mov x0, x19
    mov x2, 1
    mov x3, x21
    bl ext_alloc_a64
    mov x23, x0
    add x0, x23, a64_enc.AI_OPS
    mov x1, a64_enc.RCLS_X
    mov x2, x22
    mov x3, x21
    bl ext_aop_reg
    mov x0, x19
    mov x1, x23
    mov x2, x21
    bl ext_emit_stmt
    b .ii_ret
.ii_fail:
    mov x0, x19
    bl ext_skip_eol
.ii_ret:
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ---- String Constants & Tables ----
ext_kw_do:       byte "do", 0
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
ext_kw_portable: byte "portable", 0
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
ext_m_coloneq_np: byte "':=' is only allowed inside 'do portable' blocks", 0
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
ext_m_port_abi:   byte "'do portable' requires --abi aapcs64 or --abi sysv_x64", 0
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
