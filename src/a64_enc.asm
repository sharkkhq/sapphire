// AArch64 (ARMv8-A A64) Assembler Backend (portable assembly)

// Register classes
RCLS_NONE = 0
RCLS_X    = 1
RCLS_W    = 2
RCLS_SP   = 3
RCLS_WSP  = 4
RCLS_SYS  = 5
RCLS_B    = 6
RCLS_H    = 7
RCLS_S    = 8
RCLS_D    = 9
RCLS_Q    = 10
RCLS_V    = 11

// Vector arrangements
ARR_NONE = 0
ARR_8B   = 1
ARR_16B  = 2
ARR_4H   = 3
ARR_8H   = 4
ARR_2S   = 5
ARR_4S   = 6
ARR_1D   = 7
ARR_2D   = 8
ARR_2H   = 9
ARR_1Q   = 10

// Operand kinds
AOP_NONE    = 0
AOP_REG     = 1
AOP_IMM     = 2
AOP_MEM     = 3
AOP_MOD     = 4
AOP_COND    = 5
AOP_BARRIER = 6
AOP_FIMM    = 7
AOP_VLIST   = 8

// Mem modes
AMEM_OFF      = 0
AMEM_PRE      = 1
AMEM_POST     = 2
AMEM_REG      = 3
AMEM_POST_REG = 4

// Shift/extend mod kinds
AMOD_NONE = 0
AMOD_LSL  = 1
AMOD_LSR  = 2
AMOD_ASR  = 3
AMOD_ROR  = 4
AMOD_UXTB = 5
AMOD_UXTH = 6
AMOD_UXTW = 7
AMOD_UXTX = 8
AMOD_SXTB = 9
AMOD_SXTH = 10
AMOD_SXTW = 11
AMOD_SXTX = 12
AMOD_MSL  = 13

// A64Op layout (72 bytes)
AO_KIND = 0
AO_LINE = 8
AO_A    = 16
AO_B    = 24
AO_C    = 32
AO_D    = 40
AO_E    = 48
AO_F    = 56
AO_G    = 64
AO_SIZE = 72

// A64Insn layout (392 bytes)
AI_MNEM = 0
AI_FILE = 8
AI_LINE = 16
AI_NOPS = 24
AI_OPS  = 32
AI_SIZE = 392

// ---- Contracts (24 self-contained routines; enc_branch_rel, enc_add_sub,
//      and encode_stmt/helpers calling expr.eval/core.*/a64_simd.try_encode
//      are verified standalone on both ABIs in tests/difftest/test_wp18b_a64_enc.sh;
//      parse_insn enabled in WP19) ----

if_arch aarch64
    contract parse_insn
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
elseif_arch x86
    contract parse_insn
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
end

contract parse_reg
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
contract is_reg
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end
contract parse_cond
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end
contract parse_mod
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end
contract parse_u_dec
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract match_prefix_ci
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end
contract parse_sysreg
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end
contract parse_barrier
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end
contract parse_prfop
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end
contract parse_creg
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
contract parse_lse_mnem
    inputs    abi.arg0
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    clobbers  abi.arg0, abi.arg5, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end
contract rotr_n
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract encode_bitmask
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end
contract decode_bitmask
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
contract is_cond_mnem
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end
if_arch aarch64
    contract parse_mem
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end
elseif_arch x86
    contract parse_mem
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end
end
contract op_ptr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract is_r64
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end
contract is_zr_gp
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end
contract is_sp_gp
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end
contract mod_to_shift
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 0
    stack_net 0
end
contract mod_to_ext
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 0
    stack_net 0
end
if_arch aarch64
    contract enc_mov_imm
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 256
        stack_net 0
    end
    contract enc_branch_rel
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_add_sub
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_sys_misc
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_branch_adr
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_mov
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_addsub_logic
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_shift_dp
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_cond_sel
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_ldst_pair_excl
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_ldst_single
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract encode_stmt
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
elseif_arch x86
    contract enc_mov_imm
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 256
        stack_net 0
    end
    contract enc_branch_rel
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_add_sub
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_sys_misc
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_branch_adr
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_mov
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_addsub_logic
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_shift_dp
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_cond_sel
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_ldst_pair_excl
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_ldst_single
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract encode_stmt
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
end

align 4
// ---- Register & Keyword Helpers ----

// parse_reg(arg0=name) -> ret0=cls (0 if not reg), ret1=num
parse_reg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1
        let chr @ abi.arg2, dg @ abi.arg3, ptr @ abi.arg4, max_n @ abi.arg5
        let cls @ abi.t0, val @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let name @ abi.s0
        frame save abi.lr, abi.s0, align 16
            name = a0

            addr.near @a1, .r_sp
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = RCLS_SP
                r1 = 31
                goto .ret
            end
            a0 = name
            addr.near @a1, .r_wsp
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = RCLS_WSP
                r1 = 31
                goto .ret
            end
            a0 = name
            addr.near @a1, .r_xzr
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = RCLS_X
                r1 = 31
                goto .ret
            end
            a0 = name
            addr.near @a1, .r_wzr
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = RCLS_W
                r1 = 31
                goto .ret
            end
            a0 = name
            addr.near @a1, .r_lr
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = RCLS_X
                r1 = 30
                goto .ret
            end
            a0 = name
            addr.near @a1, .r_fp
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = RCLS_X
                r1 = 29
                goto .ret
            end

            chr:32 = mem8[name]
            chr:32 |= 32
            max_n = 30
            if chr:32 == 'x' then
                cls = RCLS_X
                goto .parse_digits
            end
            if chr:32 == 'w' then
                cls = RCLS_W
                goto .parse_digits
            end
            max_n = 31
            if chr:32 == 'b' then
                cls = RCLS_B
                goto .parse_digits
            end
            if chr:32 == 'h' then
                cls = RCLS_H
                goto .parse_digits
            end
            if chr:32 == 's' then
                cls = RCLS_S
                goto .parse_digits
            end
            if chr:32 == 'd' then
                cls = RCLS_D
                goto .parse_digits
            end
            if chr:32 == 'q' then
                cls = RCLS_Q
                goto .parse_digits
            end
            if chr:32 == 'v' then
                cls = RCLS_V
                goto .parse_digits
            end
            goto .none

        .parse_digits:
            dg:32 = mem8[name + 1]
            if dg:32 <s '0' then
                goto .none
            end
            if dg:32 >s '9' then
                goto .none
            end
            if dg:32 == '0' then
                val:32 = mem8[name + 2]
                if val:32 ~= 0 then
                    goto .none
                end
            end
            val = 0
            ptr = name
            ptr += 1
            while ptr ~= 0 do
                dg:32 = mem8[ptr]
                if dg:32 == 0 then
                    break
                end
                ptr += 1
                dg:32 -= '0'
                if dg:32 >u 9 then
                    goto .none
                end
                chr = 10
                val *= chr
                val += dg
                if val >s max_n then
                    goto .none
                end
            end
            r0 = cls
            r1 = val
            goto .ret

        .none:
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

.r_sp:  byte "sp", 0
.r_wsp: byte "wsp", 0
.r_xzr: byte "xzr", 0
.r_wzr: byte "wzr", 0
.r_lr:  byte "lr", 0
.r_fp:  byte "fp", 0

align 4
// is_reg(arg0=name) -> ret0=1/0
is_reg:
    do portable
        let r0 @ abi.ret0
        frame save abi.lr, align 16
            invoke parse_reg
            if r0 ~= 0 then
                r0 = 1
            else
                r0 = 0
            end
        end
        ret
    end

// parse_cond(arg0=s) -> ret0=0..15 or -1
parse_cond:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let name @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            name = a0
            addr.near @tbl, .cond_tbl
            a1 = mem64[tbl]
            while a1 ~= 0 do
                a0 = name
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    r0 = mem64[tbl + 8]
                    goto .ret
                end
                tbl += 16
                a1 = mem64[tbl]
            end
            r0 = -1
        .ret:
        end
        ret
    end

.c_eq: byte "eq", 0
.c_ne: byte "ne", 0
.c_cs: byte "cs", 0
.c_hs: byte "hs", 0
.c_cc: byte "cc", 0
.c_lo: byte "lo", 0
.c_mi: byte "mi", 0
.c_pl: byte "pl", 0
.c_vs: byte "vs", 0
.c_vc: byte "vc", 0
.c_hi: byte "hi", 0
.c_ls: byte "ls", 0
.c_ge: byte "ge", 0
.c_lt: byte "lt", 0
.c_gt: byte "gt", 0
.c_le: byte "le", 0
.c_al: byte "al", 0
.c_nv: byte "nv", 0
align 8
.cond_tbl:
    qword .c_eq, 0, .c_ne, 1, .c_cs, 2, .c_hs, 2, .c_cc, 3, .c_lo, 3
    qword .c_mi, 4, .c_pl, 5, .c_vs, 6, .c_vc, 7, .c_hi, 8, .c_ls, 9
    qword .c_ge, 10, .c_lt, 11, .c_gt, 12, .c_le, 13, .c_al, 14, .c_nv, 15, 0, 0

align 4
// parse_mod(arg0=s) -> ret0=AMOD_*
parse_mod:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let name @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            name = a0
            addr.near @tbl, .mod_tbl
            a1 = mem64[tbl]
            while a1 ~= 0 do
                a0 = name
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    r0 = mem64[tbl + 8]
                    goto .ret
                end
                tbl += 16
                a1 = mem64[tbl]
            end
            r0 = 0
        .ret:
        end
        ret
    end

.m_lsl:  byte "lsl", 0
.m_lsr:  byte "lsr", 0
.m_asr:  byte "asr", 0
.m_ror:  byte "ror", 0
.m_uxtb: byte "uxtb", 0
.m_uxth: byte "uxth", 0
.m_uxtw: byte "uxtw", 0
.m_uxtx: byte "uxtx", 0
.m_sxtb: byte "sxtb", 0
.m_sxth: byte "sxth", 0
.m_sxtw: byte "sxtw", 0
.m_sxtx: byte "sxtx", 0
.m_msl:  byte "msl", 0
align 8
.mod_tbl:
    qword .m_lsl, AMOD_LSL, .m_lsr, AMOD_LSR, .m_asr, AMOD_ASR, .m_ror, AMOD_ROR
    qword .m_uxtb, AMOD_UXTB, .m_uxth, AMOD_UXTH, .m_uxtw, AMOD_UXTW, .m_uxtx, AMOD_UXTX
    qword .m_sxtb, AMOD_SXTB, .m_sxth, AMOD_SXTH, .m_sxtw, AMOD_SXTW, .m_sxtx, AMOD_SXTX
    qword .m_msl, AMOD_MSL, 0, 0

align 4
// parse_u_dec(arg0=p, arg1=max_val) -> ret0=val or -1, ret1=end_ptr (1-2 decimal digits, no leading zero if >0)
parse_u_dec:
    do portable
        let p @ abi.arg0, max_v @ abi.arg1
        let dg0 @ abi.arg2, dg1 @ abi.arg3, mul10 @ abi.arg4
        let val @ abi.t0, ptr @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        dg0:32 = mem8[p]
        dg0:32 -= '0'
        if dg0:32 >u 9 then
            goto .bad
        end
        val = dg0
        ptr = p
        ptr += 1
        dg1:32 = mem8[ptr]
        dg1:32 -= '0'
        if dg1:32 <=u 9 then
            if val == 0 then
                goto .bad
            end
            mul10 = 10
            val *= mul10
            val += dg1
            ptr += 1
        end
        if val >u max_v then
            goto .bad
        end
        r0 = val
        r1 = ptr
        ret
    .bad:
        r0 = -1
        r1 = -1
        ret
    end

align 4
// match_prefix_ci(arg0=s, arg1=prefix_lower) -> ret0=ptr_after_prefix or 0
match_prefix_ci:
    do portable
        let s @ abi.arg0, pfx @ abi.arg1, c1 @ abi.arg2, c2 @ abi.arg3
        let r0 @ abi.ret0
        repeat
            c1:32 = mem8[pfx]
            if c1:32 == 0 then
                r0 := s
                ret
            end
            c2:32 = mem8[s]
            if c2:32 >=s 'A' then
                if c2:32 <=s 'Z' then
                    c2:32 += 32
                end
            end
            if c2:32 ~= c1:32 then
                r0 = 0
                ret
            end
            s += 1
            pfx += 1
        until c1:32 == 0
        r0 = 0
        ret
    end

align 4
// parse_sysreg(arg0=s) -> ret0=ok(1/0), ret1=enc15
parse_sysreg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, tmp @ abi.arg2, tmp2 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s @ abi.s0, tbl @ abi.s1, acc @ abi.s2, ptr @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s = a0
            addr.near @tbl, a64_sys_tbl
            a1 = mem64[tbl]
            while a1 ~= 0 do
                a0 = s
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    r0 = 1
                    r1 = mem64[tbl + 8]
                    goto .ret
                end
                tbl += 16
                a1 = mem64[tbl]
            end

            // Indexed debug regs: dbgbvr<n>_el1, dbgbcr<n>_el1, dbgwvr<n>_el1, dbgwcr<n>_el1 (n=0..15)
            addr.near @tbl, .dbg_pfx_tbl
            a1 = mem64[tbl]
            while a1 ~= 0 do
                a0 = s
                invoke match_prefix_ci
                if r0 ~= 0 then
                    a0 := r0
                    a1 = 15
                    invoke parse_u_dec
                    if r0 >=s 0 then
                        acc = r0
                        a0 = r1
                        addr.near @a1, .sfx_el1
                        invoke sys.strcaseeq
                        if r0 ~= 0 then
                            acc <<= 3
                            tmp = mem64[tbl + 8]
                            acc |= tmp
                            r0 = 1
                            r1 = acc
                            goto .ret
                        end
                    end
                end
                tbl += 16
                a1 = mem64[tbl]
            end

            // Indexed PMU regs: pmevcntr<n>_el0 (0..30), pmevtyper<n>_el0 (0..30)
            a0 = s
            addr.near @a1, .pfx_pmevcntr
            invoke match_prefix_ci
            if r0 ~= 0 then
                a0 := r0
                a1 = 30
                invoke parse_u_dec
                if r0 >=s 0 then
                    acc = r0
                    a0 = r1
                    addr.near @a1, .sfx_el0
                    invoke sys.strcaseeq
                    if r0 ~= 0 then
                        r1 = 0x5f40
                        r1 += acc
                        r0 = 1
                        goto .ret
                    end
                end
                goto .try_generic
            end

            a0 = s
            addr.near @a1, .pfx_pmevtyper
            invoke match_prefix_ci
            if r0 ~= 0 then
                a0 := r0
                a1 = 30
                invoke parse_u_dec
                if r0 >=s 0 then
                    acc = r0
                    a0 = r1
                    addr.near @a1, .sfx_el0
                    invoke sys.strcaseeq
                    if r0 ~= 0 then
                        r1 = 0x5f60
                        r1 += acc
                        r0 = 1
                        goto .ret
                    end
                end
            end

        .try_generic:
            // Generic S<op0>_<op1>_C<n>_C<m>_<op2> (op0 in 2..3, op1 in 0..7, crn/crm in 0..15, op2 in 0..7)
            tmp:32 = mem8[s]
            tmp:32 |= 0x20
            if tmp:32 ~= 's' then
                goto .none
            end
            tmp:32 = mem8[s + 1]
            tmp:32 -= '2'
            if tmp:32 >u 1 then
                goto .none
            end
            tbl = tmp                   // op0 - 2 (0..1)
            tmp:32 = mem8[s + 2]
            if tmp:32 ~= '_' then
                goto .none
            end
            tmp:32 = mem8[s + 3]
            tmp:32 -= '0'
            if tmp:32 >u 7 then
                goto .none
            end
            acc = tmp                   // op1 (0..7)
            tmp:32 = mem8[s + 4]
            if tmp:32 ~= '_' then
                goto .none
            end
            tmp:32 = mem8[s + 5]
            tmp:32 |= 0x20
            if tmp:32 ~= 'c' then
                goto .none
            end
            a0 = s
            a0 += 6
            a1 = 15
            invoke parse_u_dec
            if r0 <s 0 then
                goto .none
            end
            ptr = r1                    // ptr after crn (save before touching tmp/arg2 == rdx on x64)
            tbl <<= 14
            acc <<= 11
            tbl |= acc
            tmp = r0
            tmp <<= 7
            tbl |= tmp                  // crn
            tmp:32 = mem8[ptr]
            if tmp:32 ~= '_' then
                goto .none
            end
            tmp:32 = mem8[ptr + 1]
            tmp:32 |= 0x20
            if tmp:32 ~= 'c' then
                goto .none
            end
            a0 = ptr
            a0 += 2
            a1 = 15
            invoke parse_u_dec
            if r0 <s 0 then
                goto .none
            end
            ptr = r1                    // ptr after crm (save before touching tmp/arg2 == rdx on x64)
            tmp = r0
            tmp <<= 3
            tbl |= tmp                  // crm
            tmp:32 = mem8[ptr]
            if tmp:32 ~= '_' then
                goto .none
            end
            tmp:32 = mem8[ptr + 1]
            tmp:32 -= '0'
            if tmp:32 >u 7 then
                goto .none
            end
            tmp2:32 = mem8[ptr + 2]
            if tmp2:32 ~= 0 then
                goto .none
            end
            tbl |= tmp                  // op2
            r0 = 1
            r1 = tbl
            goto .ret

        .none:
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

.pfx_dbgbvr:    byte "dbgbvr", 0
.pfx_dbgbcr:    byte "dbgbcr", 0
.pfx_dbgwvr:    byte "dbgwvr", 0
.pfx_dbgwcr:    byte "dbgwcr", 0
.pfx_pmevcntr:  byte "pmevcntr", 0
.pfx_pmevtyper: byte "pmevtyper", 0
.sfx_el1:       byte "_el1", 0
.sfx_el0:       byte "_el0", 0
align 8
.dbg_pfx_tbl:
    qword .pfx_dbgbvr, 4
    qword .pfx_dbgbcr, 5
    qword .pfx_dbgwvr, 6
    qword .pfx_dbgwcr, 7
    qword 0, 0

align 8
a64_sys_tbl:
    qword .sr_nzcv,         0x5a10
    qword .sr_daif,         0x5a11
    qword .sr_cur,          0x4212
    qword .sr_spsel,        0x4210
    qword .sr_fpcr,         0x5a20
    qword .sr_fpsr,         0x5a21
    qword .sr_elr1,         0x4201
    qword .sr_elr2,         0x6201
    qword .sr_elr3,         0x7201
    qword .sr_spsr1,        0x4200
    qword .sr_spsr2,        0x6200
    qword .sr_spsr3,        0x7200
    qword .sr_sp0,          0x4208
    qword .sr_sp1,          0x6208
    qword .sr_sp2,          0x7208
    qword .sr_sctlr1,       0x4080
    qword .sr_sctlr2,       0x6080
    qword .sr_sctlr3,       0x7080
    qword .sr_ttbr0,        0x4100
    qword .sr_ttbr1,        0x4101
    qword .sr_ttbr0_2,      0x6100
    qword .sr_ttbr1_2,      0x6101
    qword .sr_ttbr0_3,      0x7100
    qword .sr_tcr1,         0x4102
    qword .sr_tcr2,         0x6102
    qword .sr_tcr3,         0x7102
    qword .sr_mair1,        0x4510
    qword .sr_mair2,        0x6510
    qword .sr_mair3,        0x7510
    qword .sr_esr1,         0x4290
    qword .sr_esr2,         0x6290
    qword .sr_esr3,         0x7290
    qword .sr_far1,         0x4300
    qword .sr_far2,         0x6300
    qword .sr_far3,         0x7300
    qword .sr_vbar1,        0x4600
    qword .sr_vbar2,        0x6600
    qword .sr_vbar3,        0x7600
    qword .sr_hcr2,         0x6088
    qword .sr_mdcr2,        0x6089
    qword .sr_mdcr3,        0x7099
    qword .sr_scr3,         0x7088
    qword .sr_midr1,        0x4000
    qword .sr_mpidr1,       0x4005
    qword .sr_revidr1,      0x4006
    qword .sr_ctr0,         0x5801
    qword .sr_tpidr0,       0x5e82
    qword .sr_tpidr1,       0x4684
    qword .sr_tpidr2,       0x6682
    qword .sr_tpidr3,       0x7682
    qword .sr_tpidrro0,     0x5e83
    qword .sr_cntfrq,       0x5f00
    qword .sr_cntpct,       0x5f01
    qword .sr_cntvct,       0x5f02
    qword .sr_mdscr1,       0x0012
    qword .sr_oslar1,       0x0084
    qword .sr_oslsr1,       0x008c
    qword .sr_osdlr1,       0x009c
    qword .sr_mdccsr0,      0x1808
    qword .sr_dbgdtr0,      0x1820
    qword .sr_dbgdtrrx0,    0x1828
    qword .sr_dbgdtrtx0,    0x1828
    qword .sr_dbgprcr1,     0x00a4
    qword .sr_dbgclaimset1, 0x03c6
    qword .sr_dbgclaimclr1, 0x03ce
    qword .sr_dbgauthstat1, 0x03f6
    qword .sr_id_dfr0,      0x4028
    qword .sr_id_dfr1,      0x4029
    qword .sr_id_pfr0,      0x4020
    qword .sr_id_pfr1,      0x4021
    qword .sr_id_isar0,     0x4030
    qword .sr_id_isar1,     0x4031
    qword .sr_id_isar2,     0x4032
    qword .sr_id_mmfr0,     0x4038
    qword .sr_id_mmfr1,     0x4039
    qword .sr_id_mmfr2,     0x403a
    qword .sr_pmcr0,        0x5ce0
    qword .sr_pmcntenset0,  0x5ce1
    qword .sr_pmcntenclr0,  0x5ce2
    qword .sr_pmccntr0,     0x5ce8
    qword .sr_pmselr0,      0x5ce5
    qword .sr_pmxevcntr0,   0x5cea
    qword .sr_pmxevtyper0,  0x5ce9
    qword .sr_pmuserenr0,   0x5cf0
    qword .sr_pmovsclr0,    0x5ce3
    qword .sr_pmovsset0,    0x5cf3
    qword 0, 0
.sr_nzcv:          byte "nzcv", 0
.sr_daif:          byte "daif", 0
.sr_cur:           byte "currentel", 0
.sr_spsel:         byte "spsel", 0
.sr_fpcr:          byte "fpcr", 0
.sr_fpsr:          byte "fpsr", 0
.sr_elr1:          byte "elr_el1", 0
.sr_elr2:          byte "elr_el2", 0
.sr_elr3:          byte "elr_el3", 0
.sr_spsr1:         byte "spsr_el1", 0
.sr_spsr2:         byte "spsr_el2", 0
.sr_spsr3:         byte "spsr_el3", 0
.sr_sp0:           byte "sp_el0", 0
.sr_sp1:           byte "sp_el1", 0
.sr_sp2:           byte "sp_el2", 0
.sr_sctlr1:        byte "sctlr_el1", 0
.sr_sctlr2:        byte "sctlr_el2", 0
.sr_sctlr3:        byte "sctlr_el3", 0
.sr_ttbr0:         byte "ttbr0_el1", 0
.sr_ttbr1:         byte "ttbr1_el1", 0
.sr_ttbr0_2:       byte "ttbr0_el2", 0
.sr_ttbr1_2:       byte "ttbr1_el2", 0
.sr_ttbr0_3:       byte "ttbr0_el3", 0
.sr_tcr1:          byte "tcr_el1", 0
.sr_tcr2:          byte "tcr_el2", 0
.sr_tcr3:          byte "tcr_el3", 0
.sr_mair1:         byte "mair_el1", 0
.sr_mair2:         byte "mair_el2", 0
.sr_mair3:         byte "mair_el3", 0
.sr_esr1:          byte "esr_el1", 0
.sr_esr2:          byte "esr_el2", 0
.sr_esr3:          byte "esr_el3", 0
.sr_far1:          byte "far_el1", 0
.sr_far2:          byte "far_el2", 0
.sr_far3:          byte "far_el3", 0
.sr_vbar1:         byte "vbar_el1", 0
.sr_vbar2:         byte "vbar_el2", 0
.sr_vbar3:         byte "vbar_el3", 0
.sr_hcr2:          byte "hcr_el2", 0
.sr_mdcr2:         byte "mdcr_el2", 0
.sr_mdcr3:         byte "mdcr_el3", 0
.sr_scr3:          byte "scr_el3", 0
.sr_midr1:         byte "midr_el1", 0
.sr_mpidr1:        byte "mpidr_el1", 0
.sr_revidr1:       byte "revidr_el1", 0
.sr_ctr0:          byte "ctr_el0", 0
.sr_tpidr0:        byte "tpidr_el0", 0
.sr_tpidr1:        byte "tpidr_el1", 0
.sr_tpidr2:        byte "tpidr_el2", 0
.sr_tpidr3:        byte "tpidr_el3", 0
.sr_tpidrro0:      byte "tpidrro_el0", 0
.sr_cntfrq:        byte "cntfrq_el0", 0
.sr_cntpct:        byte "cntpct_el0", 0
.sr_cntvct:        byte "cntvct_el0", 0
.sr_mdscr1:        byte "mdscr_el1", 0
.sr_oslar1:        byte "oslar_el1", 0
.sr_oslsr1:        byte "oslsr_el1", 0
.sr_osdlr1:        byte "osdlr_el1", 0
.sr_mdccsr0:       byte "mdccsr_el0", 0
.sr_dbgdtr0:       byte "dbgdtr_el0", 0
.sr_dbgdtrrx0:     byte "dbgdtrrx_el0", 0
.sr_dbgdtrtx0:     byte "dbgdtrtx_el0", 0
.sr_dbgprcr1:      byte "dbgprcr_el1", 0
.sr_dbgclaimset1:  byte "dbgclaimset_el1", 0
.sr_dbgclaimclr1:  byte "dbgclaimclr_el1", 0
.sr_dbgauthstat1:  byte "dbgauthstatus_el1", 0
.sr_id_dfr0:       byte "id_aa64dfr0_el1", 0
.sr_id_dfr1:       byte "id_aa64dfr1_el1", 0
.sr_id_pfr0:       byte "id_aa64pfr0_el1", 0
.sr_id_pfr1:       byte "id_aa64pfr1_el1", 0
.sr_id_isar0:      byte "id_aa64isar0_el1", 0
.sr_id_isar1:      byte "id_aa64isar1_el1", 0
.sr_id_isar2:      byte "id_aa64isar2_el1", 0
.sr_id_mmfr0:      byte "id_aa64mmfr0_el1", 0
.sr_id_mmfr1:      byte "id_aa64mmfr1_el1", 0
.sr_id_mmfr2:      byte "id_aa64mmfr2_el1", 0
.sr_pmcr0:         byte "pmcr_el0", 0
.sr_pmcntenset0:   byte "pmcntenset_el0", 0
.sr_pmcntenclr0:   byte "pmcntenclr_el0", 0
.sr_pmccntr0:      byte "pmccntr_el0", 0
.sr_pmselr0:       byte "pmselr_el0", 0
.sr_pmxevcntr0:    byte "pmxevcntr_el0", 0
.sr_pmxevtyper0:   byte "pmxevtyper_el0", 0
.sr_pmuserenr0:    byte "pmuserenr_el0", 0
.sr_pmovsclr0:     byte "pmovsclr_el0", 0
.sr_pmovsset0:     byte "pmovsset_el0", 0

align 4
// parse_barrier(arg0=s) -> ret0=0..15 or -1
parse_barrier:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let name @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            name = a0
            addr.near @tbl, .bar_tbl
            a1 = mem64[tbl]
            while a1 ~= 0 do
                a0 = name
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    r0 = mem64[tbl + 8]
                    goto .ret
                end
                tbl += 16
                a1 = mem64[tbl]
            end
            r0 = -1
        .ret:
        end
        ret
    end

.b_oshld: byte "oshld", 0
.b_oshst: byte "oshst", 0
.b_osh:   byte "osh", 0
.b_nshld: byte "nshld", 0
.b_nshst: byte "nshst", 0
.b_nsh:   byte "nsh", 0
.b_ishld: byte "ishld", 0
.b_ishst: byte "ishst", 0
.b_ish:   byte "ish", 0
.b_ld:    byte "ld", 0
.b_st:    byte "st", 0
.b_sy:    byte "sy", 0
align 8
.bar_tbl:
    qword .b_oshld, 1, .b_oshst, 2, .b_osh, 3
    qword .b_nshld, 5, .b_nshst, 6, .b_nsh, 7
    qword .b_ishld, 9, .b_ishst, 10, .b_ish, 11
    qword .b_ld, 13, .b_st, 14, .b_sy, 15, 0, 0

align 4
// parse_prfop(arg0=name) -> ret0=0..31 or -1
parse_prfop:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let name @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            name = a0
            addr.near @tbl, .prf_tbl
            a1 = mem64[tbl]
            while a1 ~= 0 do
                a0 = name
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    r0 = mem64[tbl + 8]
                    goto .ret
                end
                tbl += 16
                a1 = mem64[tbl]
            end
            r0 = -1
        .ret:
        end
        ret
    end

.pf_0:  byte "pldl1keep", 0
.pf_1:  byte "pldl1strm", 0
.pf_2:  byte "pldl2keep", 0
.pf_3:  byte "pldl2strm", 0
.pf_4:  byte "pldl3keep", 0
.pf_5:  byte "pldl3strm", 0
.pf_6:  byte "pldslckeep", 0
.pf_7:  byte "pldslcstrm", 0
.pf_8:  byte "plil1keep", 0
.pf_9:  byte "plil1strm", 0
.pf_10: byte "plil2keep", 0
.pf_11: byte "plil2strm", 0
.pf_12: byte "plil3keep", 0
.pf_13: byte "plil3strm", 0
.pf_14: byte "plislckeep", 0
.pf_15: byte "plislcstrm", 0
.pf_16: byte "pstl1keep", 0
.pf_17: byte "pstl1strm", 0
.pf_18: byte "pstl2keep", 0
.pf_19: byte "pstl2strm", 0
.pf_20: byte "pstl3keep", 0
.pf_21: byte "pstl3strm", 0
.pf_22: byte "pstslckeep", 0
.pf_23: byte "pstslcstrm", 0
.pf_24: byte "ir", 0
align 8
.prf_tbl:
    qword .pf_0, 0, .pf_1, 1, .pf_2, 2, .pf_3, 3, .pf_4, 4, .pf_5, 5, .pf_6, 6, .pf_7, 7
    qword .pf_8, 8, .pf_9, 9, .pf_10, 10, .pf_11, 11, .pf_12, 12, .pf_13, 13, .pf_14, 14, .pf_15, 15
    qword .pf_16, 16, .pf_17, 17, .pf_18, 18, .pf_19, 19, .pf_20, 20, .pf_21, 21, .pf_22, 22, .pf_23, 23
    qword .pf_24, 24
    qword 0, 0

align 4
// parse_creg(arg0=name) -> ret0=0..15 (for c0..c15 / C0..C15) or -1
parse_creg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, chr @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
        let name @ abi.s0
        frame save abi.lr, abi.s0, align 16
            name = a0
            chr:32 = mem8[name]
            chr:32 |= 32
            if chr:32 ~= 'c' then
                goto .bad
            end
            a0 = name
            a0 += 1
            a1 = 15
            invoke parse_u_dec
            if r0 <s 0 then
                goto .bad
            end
            if r1 == 0 then
                goto .bad
            end
            chr:32 = mem8[r1]
            if chr:32 ~= 0 then
                goto .bad
            end
            if r0 >u 15 then
                goto .bad
            end
            goto .ret
        .bad:
            r0 = -1
        .ret:
        end
        ret
    end

align 4
// parse_lse_mnem(arg0=mnem) -> ret0=kind(0=none,1=cas,2=casp,3=ldop,4=stop,5=swp),
//                              arg1=opc(0..7), arg2=A(0/1), arg3=R(0/1), arg4=sz(0=b,1=h,9=reg)
parse_lse_mnem:
    do portable
        let a0 @ abi.arg0
        let out_opc @ abi.arg1, out_a @ abi.arg2, out_r @ abi.arg3, out_sz @ abi.arg4
        let c1 @ abi.arg5, c2 @ abi.t0, ptr @ abi.t1
        let r0 @ abi.ret0
        let mnem @ abi.s0, tbl @ abi.s1
        assert_distinct r0, out_opc
        assert_distinct r0, out_a
        assert_distinct r0, out_r
        assert_distinct r0, out_sz
        assert_distinct out_opc, out_a
        assert_distinct out_opc, out_r
        assert_distinct out_opc, out_sz
        assert_distinct out_a, out_r
        assert_distinct out_a, out_sz
        assert_distinct out_r, out_sz

        frame save abi.s0, abi.s1
            mnem = a0
            addr.near @tbl, .lse_pfx_tbl
            ptr = mem64[tbl]
            while ptr ~= 0 do
                a0 = mnem
                repeat
                    c1:32 = mem8[ptr]
                    if c1:32 == 0 then
                        goto .pfx_hit
                    end
                    c2:32 = mem8[a0]
                    if c1:32 ~= c2:32 then
                        break
                    end
                    a0 += 1
                    ptr += 1
                until c1:32 == 0
                tbl += 24
                ptr = mem64[tbl]
            end
            goto .none

        .pfx_hit:
            // a0 = suffix ptr, [tbl+8] = kind, [tbl+16] = opc
            ptr = a0                    // save suffix ptr before writing r0 (aliases a0 on A64)
            r0 = mem64[tbl + 8]         // kind
            out_opc = mem64[tbl + 16]   // opc
            out_a = 0                   // A
            out_r = 0                   // R
            out_sz = 9                  // sz
            // Optional 'a' (not allowed on st<op> kind==4)
            if r0 ~= 4 then
                c1:32 = mem8[ptr]
                if c1:32 == 'a' then
                    out_a = 1
                    ptr += 1
                end
            end
            c1:32 = mem8[ptr]
            if c1:32 == 'l' then
                out_r = 1
                ptr += 1
            end
            if r0 ~= 2 then             // casp has no b/h suffix
                c1:32 = mem8[ptr]
                if c1:32 == 'b' then
                    out_sz = 0
                    ptr += 1
                else
                    if c1:32 == 'h' then
                        out_sz = 1
                        ptr += 1
                    end
                end
            end
            c1:32 = mem8[ptr]
            if c1:32 ~= 0 then
                goto .none
            end
            goto .ret

        .none:
            r0 = 0
            out_opc = 0
            out_a = 0
            out_r = 0
            out_sz = 0
        .ret:
        end
        ret
    end

.lp_casp:   byte "casp", 0
.lp_cas:    byte "cas", 0
.lp_swp:    byte "swp", 0
.lp_ldadd:  byte "ldadd", 0
.lp_ldclr:  byte "ldclr", 0
.lp_ldeor:  byte "ldeor", 0
.lp_ldset:  byte "ldset", 0
.lp_ldsmax: byte "ldsmax", 0
.lp_ldsmin: byte "ldsmin", 0
.lp_ldumax: byte "ldumax", 0
.lp_ldumin: byte "ldumin", 0
.lp_stadd:  byte "stadd", 0
.lp_stclr:  byte "stclr", 0
.lp_steor:  byte "steor", 0
.lp_stset:  byte "stset", 0
.lp_stsmax: byte "stsmax", 0
.lp_stsmin: byte "stsmin", 0
.lp_stumax: byte "stumax", 0
.lp_stumin: byte "stumin", 0
align 8
.lse_pfx_tbl:
    qword .lp_casp,   2, 0
    qword .lp_cas,    1, 0
    qword .lp_swp,    5, 0
    qword .lp_ldadd,  3, 0
    qword .lp_ldclr,  3, 1
    qword .lp_ldeor,  3, 2
    qword .lp_ldset,  3, 3
    qword .lp_ldsmax, 3, 4
    qword .lp_ldsmin, 3, 5
    qword .lp_ldumax, 3, 6
    qword .lp_ldumin, 3, 7
    qword .lp_stadd,  4, 0
    qword .lp_stclr,  4, 1
    qword .lp_steor,  4, 2
    qword .lp_stset,  4, 3
    qword .lp_stsmax, 4, 4
    qword .lp_stsmin, 4, 5
    qword .lp_stumax, 4, 6
    qword .lp_stumin, 4, 7
    qword 0, 0, 0

align 4
// ---- Bitmask Immediate Encoder & Decoder ----
// rotr_n(arg0=val, arg1=r, arg2=width) -> ret0
rotr_n:
    do portable
        let val @ abi.arg0, r @ abi.arg1, w @ abi.arg2
        let c @ abi.arg3, m @ abi.arg4, v @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        v = val
        t1 = r
        t0 = w
        // t1 = r % w
        if_arch aarch64
            udiv @c, @t1, @t0
            msub @t1, @c, @t0, @t1
        elseif_arch x86
            mov rax, @t1
            xor edx, edx
            div @t0
            mov @t1, rdx
        end
        if t1 == 0 then
            r0 = v
            ret
        end
        if t0 == 64 then
            if_arch aarch64
                ror @r0, @v, @t1
            elseif_arch x86
                mov rcx, @t1
                mov rax, @v
                ror rax, cl
            end
            ret
        end
        m = 1
        if_arch aarch64
            lsl @m, @m, @t0
        elseif_arch x86
            mov rcx, @t0
            shl @m, cl
        end
        m -= 1
        v &= m
        c = t0
        c -= t1
        if_arch aarch64
            lsr @r0, @v, @t1
            lsl @c, @v, @c
            orr @r0, @r0, @c
        elseif_arch x86
            mov rax, @v
            mov rcx, @t1
            shr rax, cl
            mov rcx, @t0
            sub rcx, @t1
            shl @v, cl
            or rax, @v
        end
        r0 &= m
        ret
    end

// encode_bitmask(arg0=val, arg1=reg_bits[32|64]) -> ret0=ok(1/0), arg1=N, arg2=immr, arg3=imms
encode_bitmask:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let out_n @ abi.arg1, out_r @ abi.arg2, out_s @ abi.arg3
        let tmp @ abi.arg4, tmp2 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0
        let rbits @ abi.s0, fmask @ abi.s1, val @ abi.s2, sz @ abi.s3, elem @ abi.s4
        assert_distinct r0, out_n
        assert_distinct r0, out_r
        assert_distinct r0, out_s
        assert_distinct out_n, out_r
        assert_distinct out_n, out_s
        assert_distinct out_r, out_s

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ones: u64, canon: u64, rot: u64), align 16
            rbits = a1
            if rbits == 64 then
                fmask = -1
            else
                movi @fmask, 0xffffffff
            end
            val = a0
            val &= fmask
            if val == 0 then
                goto .fail
            end
            if val == fmask then
                goto .fail
            end

            // Find smallest repeating element size e in {2,4,8,16,32,64} <= reg_bits
            sz = 2
            while sz <=s rbits do
                if sz == 64 then
                    tmp = -1
                else
                    tmp = 1
                    if_arch aarch64
                        lsl @tmp, @tmp, @sz
                    elseif_arch x86
                        mov rcx, @sz
                        shl @tmp, cl
                    end
                    tmp -= 1
                end
                t0 = val
                t0 &= tmp               // pat
                t1 = 0                  // rep
                a3 = 0                  // sh
                while a3 <s rbits do
                    tmp2 = t0
                    if_arch aarch64
                        lsl @tmp2, @tmp2, @a3
                    elseif_arch x86
                        shl @tmp2, cl
                    end
                    t1 |= tmp2
                    a3 += sz
                end
                t1 &= fmask
                if t1 == val then
                    goto .sz_found
                end
                sz <<= 1
            end
            sz = rbits
        .sz_found:
            // elem = val & emask
            if sz == 64 then
                tmp = -1
            else
                tmp = 1
                if_arch aarch64
                    lsl @tmp, @tmp, @sz
                elseif_arch x86
                    mov rcx, @sz
                    shl @tmp, cl
                end
                tmp -= 1
            end
            elem = val
            elem &= tmp

            // Count 1-bits in elem
            t0 = 0                      // ones
            t1 = elem
            tmp = 0
            while tmp <s sz do
                tmp2 = t1
                tmp2 &= 1
                t0 += tmp2
                t1 >>= 1
                tmp += 1
            end
            if t0 == 0 then
                goto .fail
            end
            if t0 == sz then
                goto .fail
            end
            mem64[stack + frame.ones] = t0

            // canon = (1 << ones) - 1
            tmp = 1
            if_arch aarch64
                lsl @tmp, @tmp, @t0
            elseif_arch x86
                mov rcx, @t0
                shl @tmp, cl
            end
            tmp -= 1
            mem64[stack + frame.canon] = tmp

            t1 = 0                      // r = 0..sz-1
            mem64[stack + frame.rot] = t1
            while t1 <s sz do
                a0 = mem64[stack + frame.canon]
                a1 = t1
                a2 = sz
                invoke rotr_n
                if r0 == elem then
                    goto .rot_ok
                end
                t1 = mem64[stack + frame.rot]
                t1 += 1
                mem64[stack + frame.rot] = t1
            end
            goto .fail

        .rot_ok:
            t0 = mem64[stack + frame.ones]
            t1 = mem64[stack + frame.rot]
            if sz == 64 then
                out_n = 1               // N = 1
                out_r = t1              // immr = r
                out_s = t0
                out_s -= 1              // imms = ones - 1
                r0 = 1
                goto .ret
            end
            out_n = 0                   // N = 0
            out_r = t1                  // immr = r
            out_s = sz
            out_s <<= 1
            out_s -= 1
            out_s = ~out_s
            out_s &= 0x3f
            t0 -= 1
            out_s |= t0                 // imms
            r0 = 1
            goto .ret

        .fail:
            r0 = 0
            out_n = 0
            out_r = 0
            out_s = 0
        .ret:
        end
        ret
    end

// decode_bitmask(arg0=N, arg1=immr, arg2=imms, arg3=reg_bits) -> ret0=ok(1/0), ret1=val
decode_bitmask:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let tmp @ abi.arg4, tmp2 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let immr @ abi.s0, imms @ abi.s1, rbits @ abi.s2, esize @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            if a3 == 32 then
                if a0 ~= 0 then
                    goto .fail
                end
            end
            immr = a1
            imms = a2
            rbits = a3
            t0 = a0
            t0 &= 1
            t0 <<= 6
            t1 = imms
            t1 = ~t1
            t1 &= 0x3f
            t0 |= t1                    // combined

            // Find highest set bit in combined[6:0]
            a3 = 6
            while a3 >=s 0 do
                tmp = t0
                if_arch aarch64
                    lsr @tmp, @tmp, @a3
                elseif_arch x86
                    shr @tmp, cl
                end
                tmp &= 1
                if tmp ~= 0 then
                    goto .got_len
                end
                a3 -= 1
            end
            goto .fail

        .got_len:
            if a3 <s 1 then
                goto .fail
            end
            esize = 1
            if_arch aarch64
                lsl @esize, @esize, @a3
            elseif_arch x86
                shl @esize, cl
            end
            if esize >s rbits then
                goto .fail
            end
            tmp = esize
            tmp -= 1                    // levels
            t0 = imms
            t0 &= tmp                   // s
            t1 = immr
            t1 &= tmp                   // r
            if t0 == tmp then
                goto .fail
            end
            t0 += 1
            a0 = 1
            if_arch aarch64
                lsl @a0, @a0, @t0
            elseif_arch x86
                mov rcx, @t0
                shl @a0, cl
            end
            a0 -= 1                     // welem
            a1 = t1                     // r
            a2 = esize                  // esize
            invoke rotr_n               // r0 = elem
            t0 = r0                     // elem
            t1 = 0                      // res
            a3 = 0                      // sh
            while a3 <s rbits do
                tmp = t0
                if_arch aarch64
                    lsl @tmp, @tmp, @a3
                elseif_arch x86
                    shl @tmp, cl
                end
                t1 |= tmp
                a3 += esize
            end
            r0 = 1
            r1 = t1
            goto .ret

        .fail:
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

// ---- AArch64 Instruction Parser ----

// is_cond_mnem(arg0=mnem) -> ret0=1/0
is_cond_mnem:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let mnem @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            mnem = a0
            addr.near @tbl, .cm_tbl
            a1 = mem64[tbl]
            while a1 ~= 0 do
                tbl += 8
                a0 = mnem
                invoke sys.streq
                if r0 ~= 0 then
                    r0 = 1
                    goto .ret
                end
                a1 = mem64[tbl]
            end
            r0 = 0
        .ret:
        end
        ret
    end
.cm_csel:  byte "csel", 0
.cm_csinc: byte "csinc", 0
.cm_csinv: byte "csinv", 0
.cm_csneg: byte "csneg", 0
.cm_cset:  byte "cset", 0
.cm_csetm: byte "csetm", 0
.cm_cinc:  byte "cinc", 0
.cm_cinv:  byte "cinv", 0
.cm_cneg:  byte "cneg", 0
.cm_ccmp:  byte "ccmp", 0
.cm_ccmn:  byte "ccmn", 0
.cm_fcsel: byte "fcsel", 0
.cm_fccmp: byte "fccmp", 0
.cm_fccmpe: byte "fccmpe", 0
align 8
.cm_tbl:
    qword .cm_csel, .cm_csinc, .cm_csinv, .cm_csneg, .cm_cset, .cm_csetm
    qword .cm_cinc, .cm_cinv, .cm_cneg, .cm_ccmp, .cm_ccmn, .cm_fcsel
    qword .cm_fccmp, .cm_fccmpe, 0

align 4
// parse_mem(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file, arg4=A64Op*) -> ret0=ok(1/0)
parse_mem:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, tmp @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let toks @ abi.s0, ntoks @ abi.s1, pos_ptr @ abi.s2, file @ abi.s3, op @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos: u64, line: u64, tok: u64), align 16
            toks = a0
            ntoks = a1
            pos_ptr = a2
            file = a3
            op = a4

            t0 = AOP_MEM
            mem64[op + AO_KIND] = t0
            t0 = 0
            mem64[op + AO_A] = t0       // AMEM_OFF

            // Consume '['
            t0 = mem64[pos_ptr]
            mem64[stack + frame.pos] = t0
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_LINE]
            mem64[stack + frame.line] = t1
            mem64[op + AO_LINE] = t1
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0

            // Expect base register (X0..X30 or SP)
            if t0 >=s ntoks then
                goto .err_base
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .err_base
            end
            a0 = mem64[r0 + kyogre.TK_TEXT]
            invoke parse_reg
            if r0 ~= RCLS_SP then
                if r0 ~= RCLS_X then
                    goto .err_base
                end
                if r1 == 31 then
                    goto .err_base      // xzr cannot be base
                end
            end
            mem64[op + AO_B] = r1       // base num
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0

            // Optional ', offset' or ', idx {, mod amt}'
            if t0 >=s ntoks then
                goto .err_rbr
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_COMMA then
                goto .expect_rbr
            end
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0

            // Check if index register
            if t0 >=s ntoks then
                goto .err_rbr
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            mem64[stack + frame.tok] = r0
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .mem_imm
            end
            // Make sure not qualified mod.sym
            t0 = mem64[stack + frame.pos]
            t0 += 1
            if t0 <s ntoks then
                a0 = toks
                a1 = t0
                invoke lexer.tok_ptr
                t1 = mem64[r0 + kyogre.TK_KIND]
                if t1 == kyogre.TOK_DOT then
                    goto .mem_imm
                end
            end
            t0 = mem64[stack + frame.tok]
            a0 = mem64[t0 + kyogre.TK_TEXT]
            invoke parse_reg
            if r0 ~= RCLS_X then
                if r0 ~= RCLS_W then
                    goto .mem_imm
                end
            end
            t0 = AMEM_REG
            mem64[op + AO_A] = t0
            mem64[op + AO_C] = r0       // idx cls
            mem64[op + AO_D] = r1       // idx num
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0

            // Optional ', mod {#amt}'
            if t0 >=s ntoks then
                goto .expect_rbr
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_COMMA then
                goto .expect_rbr
            end
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0
            if t0 >=s ntoks then
                goto .err_rbr
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_IDENT then
                goto .err_rbr
            end
            a0 = mem64[r0 + kyogre.TK_TEXT]
            invoke parse_mod
            if r0 == 0 then
                goto .err_rbr
            end
            mem64[op + AO_F] = r0       // mem_mod_kind
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0
            if t0 >=s ntoks then
                goto .expect_rbr
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 == kyogre.TOK_RBRACKET then
                goto .expect_rbr
            end
            if t1 == kyogre.TOK_HASH then
                t0 = mem64[stack + frame.pos]
                t0 += 1
                mem64[stack + frame.pos] = t0
                mem64[pos_ptr] = t0
            end
            a0 = toks
            a1 = ntoks
            a2 = pos_ptr
            a3 = file
            invoke expr.parse
            if r0 == 0 then
                goto .fail
            end
            mem64[op + AO_G] = r0       // mem_mod_amt
            goto .expect_rbr

        .mem_imm:
            t0 = mem64[pos_ptr]
            mem64[stack + frame.pos] = t0
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 == kyogre.TOK_HASH then
                t0 = mem64[stack + frame.pos]
                t0 += 1
                mem64[stack + frame.pos] = t0
                mem64[pos_ptr] = t0
            end
            a0 = toks
            a1 = ntoks
            a2 = pos_ptr
            a3 = file
            invoke expr.parse
            if r0 == 0 then
                goto .fail
            end
            mem64[op + AO_E] = r0       // offset Expr*

        .expect_rbr:
            t0 = mem64[pos_ptr]
            mem64[stack + frame.pos] = t0
            if t0 >=s ntoks then
                goto .err_rbr
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_RBRACKET then
                goto .err_rbr
            end
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0

            // Check '!' (pre-index) or ', imm' (post-index if offset==0 and mode==OFF)
            if t0 >=s ntoks then
                goto .ok
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 == kyogre.TOK_BANG then
                goto .is_pre
            end
            if t1 ~= kyogre.TOK_COMMA then
                goto .ok
            end
            tmp = mem64[op + AO_A]
            if tmp ~= 0 then
                goto .ok
            end
            tmp = mem64[op + AO_E]
            if tmp ~= 0 then
                goto .ok
            end
            // Post-index: [Xn], #imm or [Xn], Xm (for ld1/st1)
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0
            if t0 >=s ntoks then
                goto .err_rbr
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            mem64[stack + frame.tok] = r0
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 == kyogre.TOK_IDENT then
                // Check if X0..X30 register (and not followed by '.')
                t0 = mem64[stack + frame.pos]
                t0 += 1
                if t0 <s ntoks then
                    a0 = toks
                    a1 = t0
                    invoke lexer.tok_ptr
                    t1 = mem64[r0 + kyogre.TK_KIND]
                    if t1 == kyogre.TOK_DOT then
                        goto .post_ex
                    end
                end
                t0 = mem64[stack + frame.tok]
                a0 = mem64[t0 + kyogre.TK_TEXT]
                invoke parse_reg
                if r0 == RCLS_X then
                    if r1 <s 31 then
                        t0 = AMEM_POST_REG
                        mem64[op + AO_A] = t0
                        mem64[op + AO_D] = r0
                        mem64[op + AO_E] = r1
                        t0 = mem64[stack + frame.pos]
                        t0 += 1
                        mem64[stack + frame.pos] = t0
                        mem64[pos_ptr] = t0
                        goto .ok
                    end
                end
                goto .post_ex
            end
            if t1 == kyogre.TOK_HASH then
                t0 = mem64[stack + frame.pos]
                t0 += 1
                mem64[stack + frame.pos] = t0
                mem64[pos_ptr] = t0
            end
        .post_ex:
            a0 = toks
            a1 = ntoks
            a2 = pos_ptr
            a3 = file
            invoke expr.parse
            if r0 == 0 then
                goto .fail
            end
            mem64[op + AO_E] = r0
            t0 = AMEM_POST
            mem64[op + AO_A] = t0
            goto .ok

        .is_pre:
            tmp = mem64[op + AO_A]
            if tmp ~= 0 then
                goto .err_rbr
            end
            t0 = AMEM_PRE
            mem64[op + AO_A] = t0
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0

        .ok:
            r0 = 1
            goto .ret

        .err_base:
            a0 = file
            a1 = mem64[stack + frame.line]
            addr.near @a2, .m_base
            invoke sys.diag_err
            goto .fail
        .err_rbr:
            a0 = file
            a1 = mem64[stack + frame.line]
            addr.near @a2, .m_rbr
            invoke sys.diag_err
        .fail:
            r0 = 0
        .ret:
        end
        ret
    end
.m_base: byte "expected 64-bit base register after '['", 0
.m_rbr:  byte "malformed AArch64 memory operand", 0

align 4
// parse_insn(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file) -> ret0=A64Insn* (0 on err)
parse_insn:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, tmp @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let toks @ abi.s0, ntoks @ abi.s1, pos_ptr @ abi.s2, file @ abi.s3, insn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos: u64, cur_tok: u64, op_ptr: u64, op_idx: u64, mnem: u64, sfx: u64, len1: u64, len2: u64, txt: u64, tkind: u64), align 16
            toks = a0
            ntoks = a1
            pos_ptr = a2
            file = a3

            a0 = AI_SIZE
            invoke sys.alloc
            insn = r0
            mem64[insn + AI_FILE] = file

            t0 = mem64[pos_ptr]
            mem64[stack + frame.pos] = t0
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            mem64[stack + frame.cur_tok] = r0
            t1 = mem64[r0 + kyogre.TK_LINE]
            mem64[insn + AI_LINE] = t1

            // Copy lowercased mnemonic; check optional '.cond' (e.g. b.eq)
            a0 = mem64[r0 + kyogre.TK_TEXT]
            invoke sys.strdup_lower
            mem64[stack + frame.mnem] = r0
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0

            t1 = t0
            t1 += 1
            if t1 <s ntoks then
                a0 = toks
                a1 = t0
                invoke lexer.tok_ptr
                t1 = mem64[r0 + kyogre.TK_KIND]
                if t1 == kyogre.TOK_DOT then
                    a0 = toks
                    a1 = mem64[stack + frame.pos]
                    a1 += 1
                    invoke lexer.tok_ptr
                    t1 = mem64[r0 + kyogre.TK_KIND]
                    if t1 == kyogre.TOK_IDENT then
                        a0 = mem64[r0 + kyogre.TK_TEXT]
                        invoke sys.strdup_lower
                        mem64[stack + frame.sfx] = r0
                        t0 = mem64[stack + frame.pos]
                        t0 += 2
                        mem64[stack + frame.pos] = t0
                        mem64[pos_ptr] = t0
                        // Concat mnem + "." + sfx
                        a0 = mem64[stack + frame.mnem]
                        invoke sys.strlen
                        mem64[stack + frame.len1] = r0
                        a0 = mem64[stack + frame.sfx]
                        invoke sys.strlen
                        mem64[stack + frame.len2] = r0
                        a0 = mem64[stack + frame.len1]
                        t0 = mem64[stack + frame.len2]
                        a0 += t0
                        a0 += 2
                        invoke sys.alloc
                        // Copy mnem
                        a1 = mem64[stack + frame.mnem]
                        a2 = mem64[stack + frame.len1]
                        t0 = 0
                        while t0 <s a2 do
                            t1:32 = mem8[a1 + t0]
                            mem8[r0 + t0] = t1:32
                            t0 += 1
                        end
                        t1:32 = '.'
                        mem8[r0 + a2] = t1:32
                        a3 = a2
                        a3 += 1
                        a1 = mem64[stack + frame.sfx]
                        a2 = mem64[stack + frame.len2]
                        t0 = 0
                        while t0 <s a2 do
                            t1:32 = mem8[a1 + t0]
                            a4 = a3
                            a4 += t0
                            mem8[r0 + a4] = t1:32
                            t0 += 1
                        end
                        a4 = a3
                        a4 += a2
                        t1:32 = 0
                        mem8[r0 + a4] = t1:32
                        mem64[stack + frame.mnem] = r0
                    end
                end
            end

            t0 = mem64[stack + frame.mnem]
            mem64[insn + AI_MNEM] = t0

            // Parse comma-separated operands
            t0 = 0
            mem64[stack + frame.op_idx] = t0
        .op_loop:
            t0 = mem64[pos_ptr]
            mem64[stack + frame.pos] = t0
            if t0 >=s ntoks then
                goto .ops_eof_chk
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            mem64[stack + frame.cur_tok] = r0
            t1 = mem64[r0 + kyogre.TK_KIND]
            mem64[stack + frame.tkind] = t1
            if t1 == kyogre.TOK_NEWLINE then
                goto .ops_eof_chk
            end
            if t1 == kyogre.TOK_EOF then
            .ops_eof_chk:
                t0 = mem64[stack + frame.op_idx]
                if t0 ~= 0 then
                    goto .err_too_many  // trailing comma without following operand!
                end
                goto .ops_done
            end

            t0 = mem64[stack + frame.op_idx]
            if t0 >=s 5 then
                goto .err_too_many
            end
            tmp = AO_SIZE
            t0 *= tmp
            t0 += AI_OPS
            t0 += insn
            mem64[stack + frame.op_ptr] = t0
            tmp = mem64[r0 + kyogre.TK_LINE]
            mem64[t0 + AO_LINE] = tmp

            // '[' -> memory operand
            if t1 == kyogre.TOK_LBRACKET then
                goto .op_mem
            end
            // '{' -> vector register list
            if t1 == kyogre.TOK_LBRACE then
                goto .op_vlist
            end
            // '#' -> immediate or float immediate
            if t1 == kyogre.TOK_HASH then
                goto .op_hash_imm
            end
            // Direct float immediate or [+-]float
            if t1 == kyogre.TOK_FLOAT then
                goto .op_fimm
            end
            if t1 == kyogre.TOK_MINUS then
                goto .op_chk_sfimm
            end
            if t1 == kyogre.TOK_PLUS then
                goto .op_chk_sfimm
            end

            // Identifier (check vN.<arr|lane> if followed by '.')
            if t1 ~= kyogre.TOK_IDENT then
                goto .op_imm
            end
            t0 = mem64[stack + frame.pos]
            t0 += 1
            if t0 <s ntoks then
                a0 = toks
                a1 = t0
                invoke lexer.tok_ptr
                t1 = mem64[r0 + kyogre.TK_KIND]
                if t1 == kyogre.TOK_DOT then
                    t0 = mem64[stack + frame.cur_tok]
                    a0 = mem64[t0 + kyogre.TK_TEXT]
                    invoke parse_reg
                    if r0 ~= RCLS_V then
                        goto .op_imm
                    end
                    t0 = mem64[stack + frame.op_ptr]
                    t1 = AOP_REG
                    mem64[t0 + AO_KIND] = t1
                    mem64[t0 + AO_A] = r0
                    mem64[t0 + AO_B] = r1
                    t1 = mem64[stack + frame.pos]
                    t1 += 1
                    mem64[stack + frame.pos] = t1
                    mem64[pos_ptr] = t1
                    a0 = toks
                    a1 = ntoks
                    a2 = pos_ptr
                    a3 = file
                    a4 = t0
                    invoke a64_simd.parse_vreg_suffix
                    if r0 == 0 then
                        goto .fail
                    end
                    goto .op_next
                end
            end

        .op_ident:
            t0 = mem64[stack + frame.cur_tok]
            t1 = mem64[t0 + kyogre.TK_TEXT]
            mem64[stack + frame.txt] = t1
            // 1. Shift/extend modifier?
            a0 = t1
            invoke parse_mod
            if r0 ~= 0 then
                goto .is_mod
            end

            // 2. Condition code on cond mnemonic (op_idx >= 1)?
            t0 = mem64[stack + frame.op_idx]
            if t0 ~= 0 then
                a0 = mem64[insn + AI_MNEM]
                invoke is_cond_mnem
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.txt]
                    invoke parse_cond
                    if r0 >=s 0 then
                        t0 = mem64[stack + frame.op_ptr]
                        t1 = AOP_COND
                        mem64[t0 + AO_KIND] = t1
                        mem64[t0 + AO_A] = r0
                        t1 = mem64[stack + frame.pos]
                        t1 += 1
                        mem64[stack + frame.pos] = t1
                        mem64[pos_ptr] = t1
                        goto .op_next
                    end
                end
            end

        .chk_bar:
            // 3. Barrier option on dmb/dsb/isb, sysop name on ic/dc/tlbi/at/prfm (op_idx == 0),
            //    or cN/cM register names on sys (op_idx 1,2) / sysl (op_idx 2,3)?
            t0 = mem64[stack + frame.op_idx]
            if t0 == 0 then
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_dmb
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_dsb
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_isb
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_ic
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_dc
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_tlbi
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_at
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_prfm
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_prfum
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_bti
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_psb
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_tsb
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
                goto .chk_sys
            end
            if t0 == 1 then
                goto .chk_sys_op
            end
            if t0 == 2 then
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_sysl
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
            .chk_sys_op:
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_sys
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
                goto .chk_sys
            end
            if t0 == 3 then
                a0 = mem64[insn + AI_MNEM]
                addr.near @a1, .s_sysl
                invoke sys.streq
                if r0 ~= 0 then
                    goto .is_bar
                end
            end
            goto .chk_sys

        .is_bar:
            t0 = mem64[stack + frame.op_ptr]
            t1 = AOP_BARRIER
            mem64[t0 + AO_KIND] = t1
            t1 = mem64[stack + frame.txt]
            mem64[t0 + AO_B] = t1
            t1 = mem64[stack + frame.pos]
            t1 += 1
            mem64[stack + frame.pos] = t1
            mem64[pos_ptr] = t1
            goto .op_next

        .chk_sys:
            // 4. System reg or pstate on mrs/msr?
            a0 = mem64[insn + AI_MNEM]
            addr.near @a1, .s_mrs
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[stack + frame.op_idx]
                if t0 ~= 1 then
                    goto .chk_gpr
                end
                goto .try_sys
            end
            a0 = mem64[insn + AI_MNEM]
            addr.near @a1, .s_msr
            invoke sys.streq
            if r0 == 0 then
                goto .chk_gpr
            end
            t0 = mem64[stack + frame.op_idx]
            if t0 ~= 0 then
                goto .chk_gpr
            end
            // daifset / daifclr -> barrier/pstate ident
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .s_daifset
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .is_bar
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .s_daifclr
            invoke sys.strcaseeq
            if r0 ~= 0 then
                goto .is_bar
            end
        .try_sys:
            a0 = mem64[stack + frame.txt]
            invoke parse_sysreg
            if r0 == 0 then
                goto .chk_gpr
            end
            t0 = mem64[stack + frame.op_ptr]
            t1 = AOP_REG
            mem64[t0 + AO_KIND] = t1
            t1 = RCLS_SYS
            mem64[t0 + AO_A] = t1
            mem64[t0 + AO_B] = r1
            t1 = mem64[stack + frame.txt]
            mem64[t0 + AO_C] = t1
            t1 = mem64[stack + frame.pos]
            t1 += 1
            mem64[stack + frame.pos] = t1
            mem64[pos_ptr] = t1
            goto .op_next

        .chk_gpr:
            a0 = mem64[stack + frame.txt]
            invoke parse_reg
            if r0 == 0 then
                goto .op_imm
            end
            t0 = mem64[stack + frame.op_ptr]
            t1 = AOP_REG
            mem64[t0 + AO_KIND] = t1
            mem64[t0 + AO_A] = r0
            mem64[t0 + AO_B] = r1
            t1 = mem64[stack + frame.pos]
            t1 += 1
            mem64[stack + frame.pos] = t1
            mem64[pos_ptr] = t1
            goto .op_next

        .is_mod:
            t0 = mem64[stack + frame.op_ptr]
            t1 = AOP_MOD
            mem64[t0 + AO_KIND] = t1
            mem64[t0 + AO_A] = r0
            t1 = mem64[stack + frame.pos]
            t1 += 1
            mem64[stack + frame.pos] = t1
            mem64[pos_ptr] = t1
            if t1 >=s ntoks then
                goto .op_next
            end
            a0 = toks
            a1 = t1
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 == kyogre.TOK_COMMA then
                goto .op_next
            end
            if t1 == kyogre.TOK_NEWLINE then
                goto .op_next
            end
            if t1 == 0 then
                goto .op_next
            end   // TOK_EOF == 0
            if t1 == kyogre.TOK_HASH then
                t1 = mem64[stack + frame.pos]
                t1 += 1
                mem64[stack + frame.pos] = t1
                mem64[pos_ptr] = t1
            end
            a0 = toks
            a1 = ntoks
            a2 = pos_ptr
            a3 = file
            invoke expr.parse
            if r0 == 0 then
                goto .fail
            end
            t0 = mem64[stack + frame.op_ptr]
            mem64[t0 + AO_B] = r0
            goto .op_next

        .op_mem:
            a0 = toks
            a1 = ntoks
            a2 = pos_ptr
            a3 = file
            a4 = mem64[stack + frame.op_ptr]
            invoke parse_mem
            if r0 == 0 then
                goto .fail
            end
            goto .op_next

        .op_vlist:
            a0 = toks
            a1 = ntoks
            a2 = pos_ptr
            a3 = file
            a4 = mem64[stack + frame.op_ptr]
            invoke a64_simd.parse_vlist
            if r0 == 0 then
                goto .fail
            end
            goto .op_next

        .op_fimm:
            t0 = mem64[stack + frame.op_ptr]
            t1 = AOP_FIMM
            mem64[t0 + AO_KIND] = t1
            tmp = mem64[stack + frame.cur_tok]
            t1 = mem64[tmp + kyogre.TK_LO]
            mem64[t0 + AO_A] = t1
            t1 = mem64[stack + frame.pos]
            t1 += 1
            mem64[stack + frame.pos] = t1
            mem64[pos_ptr] = t1
            goto .op_next

        .op_chk_sfimm:
            t0 = mem64[stack + frame.pos]
            t0 += 1
            if t0 >=s ntoks then
                goto .op_imm
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_FLOAT then
                goto .op_imm
            end
            t0 = mem64[r0 + kyogre.TK_LO]
            t1 = mem64[stack + frame.tkind]
            if t1 == kyogre.TOK_MINUS then
                tmp = 1
                tmp <<= 63
                t0 ~= tmp
            end
            t1 = mem64[stack + frame.op_ptr]
            tmp = AOP_FIMM
            mem64[t1 + AO_KIND] = tmp
            mem64[t1 + AO_A] = t0
            t0 = mem64[stack + frame.pos]
            t0 += 2
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0
            goto .op_next

        .op_hash_imm:
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0
            if t0 >=s ntoks then
                goto .op_imm
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            mem64[stack + frame.cur_tok] = r0
            t1 = mem64[r0 + kyogre.TK_KIND]
            mem64[stack + frame.tkind] = t1
            if t1 == kyogre.TOK_FLOAT then
                goto .op_fimm
            end
            if t1 == kyogre.TOK_MINUS then
                goto .op_chk_sfimm
            end
            if t1 == kyogre.TOK_PLUS then
                goto .op_chk_sfimm
            end
        .op_imm:
            a0 = toks
            a1 = ntoks
            a2 = pos_ptr
            a3 = file
            invoke expr.parse
            if r0 == 0 then
                goto .fail
            end
            t0 = mem64[stack + frame.op_ptr]
            t1 = AOP_IMM
            mem64[t0 + AO_KIND] = t1
            mem64[t0 + AO_E] = r0

        .op_next:
            t0 = mem64[stack + frame.op_idx]
            t0 += 1
            mem64[stack + frame.op_idx] = t0
            t0 = mem64[pos_ptr]
            mem64[stack + frame.pos] = t0
            if t0 >=s ntoks then
                goto .ops_done
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + kyogre.TK_KIND]
            if t1 ~= kyogre.TOK_COMMA then
                goto .ops_done
            end
            t0 = mem64[stack + frame.pos]
            t0 += 1
            mem64[stack + frame.pos] = t0
            mem64[pos_ptr] = t0
            goto .op_loop

        .ops_done:
            t0 = mem64[stack + frame.op_idx]
            mem64[insn + AI_NOPS] = t0
            r0 = insn
            goto .ret

        .err_too_many:
            a0 = file
            a1 = mem64[insn + AI_LINE]
            addr.near @a2, .m_many
            invoke sys.diag_err
        .fail:
            r0 = 0
        .ret:
        end
        ret
    end

.s_dmb:     byte "dmb", 0
.s_dsb:     byte "dsb", 0
.s_isb:     byte "isb", 0
.s_ic:      byte "ic", 0
.s_dc:      byte "dc", 0
.s_tlbi:    byte "tlbi", 0
.s_at:      byte "at", 0
.s_prfm:    byte "prfm", 0
.s_prfum:   byte "prfum", 0
.s_bti:     byte "bti", 0
.s_psb:     byte "psb", 0
.s_tsb:     byte "tsb", 0
.s_sys:     byte "sys", 0
.s_sysl:    byte "sysl", 0
.s_mrs:     byte "mrs", 0
.s_msr:     byte "msr", 0
.s_daifset: byte "daifset", 0
.s_daifclr: byte "daifclr", 0
.m_many:    byte "too many operands for AArch64 instruction", 0

align 4
// ---- Encoding Helpers ----

// op_ptr(arg0=insn, arg1=idx) -> ret0=&insn->ops[idx]
op_ptr:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
        t0 = AO_SIZE
        a1 *= t0
        a0 += AI_OPS
        a0 += a1
        r0 := a0
        ret
    end

// is_r64(arg0=cls) -> ret0=1/0
is_r64:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0
        if a0 == RCLS_X then
            r0 = 1
            ret
        end
        if a0 == RCLS_SP then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// is_zr_gp(arg0=cls) -> ret0=1/0
is_zr_gp:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0
        if a0 == RCLS_X then
            r0 = 1
            ret
        end
        if a0 == RCLS_W then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// is_sp_gp(arg0=cls) -> ret0=1/0
is_sp_gp:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0
        if a0 == RCLS_SP then
            r0 = 1
            ret
        end
        if a0 == RCLS_WSP then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// mod_to_shift(arg0=AMOD_*) -> ret0=0..3 or -1
mod_to_shift:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0
        if a0 <s AMOD_LSL then
            r0 = -1
            ret
        end
        if a0 >s AMOD_ROR then
            r0 = -1
            ret
        end
        a0 -= AMOD_LSL
        r0 := a0
        ret
    end

// mod_to_ext(arg0=AMOD_*) -> ret0=0..7 or -1
mod_to_ext:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0
        if a0 <s AMOD_UXTB then
            r0 = -1
            ret
        end
        if a0 >s AMOD_SXTX then
            r0 = -1
            ret
        end
        a0 -= AMOD_UXTB
        r0 := a0
        ret
    end

// enc_branch_rel(arg0=Expr*, arg1=imm_bits, arg2=file, arg3=line, arg4=r_type) -> ret0=scaled_i64, ret1=ok(1/0)
enc_branch_rel:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let imm_bits @ abi.s0, file @ abi.s1, line @ abi.s2, rtype @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(lo: u64, hi: u64), align 16
            imm_bits = a1
            file = a2
            line = a3
            rtype = a4
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.lo] = r0
            mem64[stack + frame.hi] = a1
            // Reject explicit reloc ops on branch targets
            t0 = mem64[state + kyogre.ST_EV_ROP]
            if t0 ~= 0 then
                goto .err_rng
            end
            // Check if ELF64 object relocation is needed
            a0 = mem64[state + kyogre.ST_EV_RSYM]
            a1 = 1                      // is_pc_rel = true
            invoke core.symbol_needs_reloc
            if r0 ~= 0 then
                a0 = mem64[state + kyogre.ST_CUR_STMT_OFF]
                a1 = rtype
                a2 = mem64[state + kyogre.ST_EV_RSYM]
                a3 = mem64[state + kyogre.ST_EV_RADD]
                invoke core.emit_obj_reloc
                r0 = 0
                r1 = 1
                goto .ret
            end
            // delta = tgt - pc (128-bit)
            t0 = mem64[stack + frame.lo]
            t1 = mem64[stack + frame.hi]
            a4 = mem64[state + kyogre.ST_CUR_DOLLAR]
            if t0 <u a4 then
                t1 -= 1
            end
            t0 -= a4
            a2 = t0
            a2 &= 3
            if a2 ~= 0 then
                goto .err_align
            end
            // arithmetic shift right by 2 (128-bit)
            t0 >>= 2
            a2 = t1
            a2 <<= 62
            t0 |= a2
            t1 >>>= 2
            mem64[stack + frame.lo] = t0
            mem64[stack + frame.hi] = t1
            a0 = t0
            a1 = t1
            a2 = imm_bits
            invoke sys.i128_fits_signed
            if r0 == 0 then
                goto .err_rng
            end
            r0 = mem64[stack + frame.lo]
            r1 = 1
            goto .ret

        .err_align:
            a0 = file
            a1 = line
            addr.near @a2, .m_align
            invoke sys.diag_err
            goto .fail
        .err_rng:
            a0 = file
            a1 = line
            addr.near @a2, .m_rng
            invoke sys.diag_err
        .fail:
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end
.m_align: byte "branch target is not 4-byte aligned", 0
.m_rng:   byte "branch target out of range", 0

align 4
// enc_mov_imm(arg0=sf, arg1=rd, arg2=val, arg3=file, arg4=line) -> ret0=word, ret1=ok(1/0)
enc_mov_imm:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, tmp @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let sf @ abi.s0, rd @ abi.s1, val @ abi.s2, file @ abi.s3, line @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            sf = a0
            rd = a1
            val = a2
            file = a3
            line = a4

            if sf ~= 0 then
                t0 = -1
            else
                movi @t0, 0xffffffff
            end
            val &= t0                   // val masked

            if sf == 0 then
                a4 = 2                  // max_hw
            else
                a4 = 4
            end

            // 1. Try MOVZ
            a2 = 0                      // hw
            a3 = 0xffff                 // lane mask
            tmp = val                   // shifted val
            while a2 <s a4 do
                t1 = a3
                t1 = ~t1
                t1 &= val
                if t1 == 0 then
                    tmp &= 0xffff
                    t0 = sf
                    t0 <<= 31
                    movi @t1, 0x52800000
                    t0 |= t1
                    a2 <<= 21
                    t0 |= a2
                    tmp <<= 5
                    t0 |= tmp
                    t0 |= rd
                    r0 = t0
                    r1 = 1
                    goto .ret
                end
                a3 <<= 16
                tmp >>= 16
                a2 += 1
            end

            // 2. Try MOVN
            t1 = val
            t1 = ~t1
            t1 &= t0                    // inv masked
            a2 = 0                      // hw
            a3 = 0xffff                 // lane mask
            tmp = t1                    // shifted inv
            while a2 <s a4 do
                a0 = a3
                a0 = ~a0
                a0 &= t1
                if a0 == 0 then
                    tmp &= 0xffff
                    t0 = sf
                    t0 <<= 31
                    movi @a0, 0x12800000
                    t0 |= a0
                    a2 <<= 21
                    t0 |= a2
                    tmp <<= 5
                    t0 |= tmp
                    t0 |= rd
                    r0 = t0
                    r1 = 1
                    goto .ret
                end
                a3 <<= 16
                tmp >>= 16
                a2 += 1
            end

            // 3. Try ORR (immediate) bitmask — Rd=31 encodes SP/WSP, never XZR/WZR!
            if rd == 31 then
                goto .err
            end
            a0 = val
            if sf == 0 then
                a1 = 32
            else
                a1 = 64
            end
            invoke encode_bitmask
            if r0 == 0 then
                goto .err
            end
            // ORR Rd, ZR, #bitmask: (sf<<31) | 0x32000000 | (N<<22) | (immr<<16) | (imms<<10) | (31<<5) | rd
            t0 = sf
            t0 <<= 31
            movi @t1, 0x320003e0        // 0x32000000 | (31 << 5)
            t0 |= t1
            a1 <<= 22
            t0 |= a1
            a2 <<= 16
            t0 |= a2
            a3 <<= 10
            t0 |= a3
            t0 |= rd
            r0 = t0
            r1 = 1
            goto .ret

        .err:
            a0 = file
            a1 = line
            addr.near @a2, .m_movimm
            invoke sys.diag_err
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end
.m_movimm: byte "immediate cannot be encoded in a single 'mov' instruction", 0

align 4
// enc_add_sub(arg0=insn, arg1=is_sub, arg2=set_flags, arg3=is_cmp) -> ret0=word, ret1=ok
enc_add_sub:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, tmp @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let insn @ abi.s0, is_sub @ abi.s1, set_flags @ abi.s2, is_cmp @ abi.s3, src2_op @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rn_cls: u64, rn_num: u64, rd_cls: u64, rd_num: u64, sf: u64, mod_op: u64, rm_cls: u64, rm_num: u64, opt_sh: u64, imm_lo: u64, imm_hi: u64), align 16
            insn = a0
            is_sub = a1
            set_flags = a2
            is_cmp = a3

            t0 = 1
            t0 -= is_cmp                // base_i = is_cmp ? 0 : 1
            t1 = mem64[insn + AI_NOPS]
            a4 = t0
            a4 += 2
            if t1 <s a4 then
                goto .fail
            end
            a4 = t0
            a4 += 3
            if t1 >s a4 then
                goto .fail
            end

            // rn = ops[base_i], rd = is_cmp ? ZR : ops[0]
            a0 = insn
            a1 = t0
            invoke op_ptr
            t1 = mem64[r0 + AO_KIND]
            if t1 ~= AOP_REG then
                goto .fail
            end
            t0 = mem64[r0 + AO_A]
            mem64[stack + frame.rn_cls] = t0
            t1 = mem64[r0 + AO_B]
            mem64[stack + frame.rn_num] = t1

            if is_cmp ~= 0 then
                a0 = t0
                invoke is_r64
                if r0 == 0 then
                    t0 = RCLS_W
                else
                    t0 = RCLS_X
                end
                mem64[stack + frame.rd_cls] = t0
                t1 = 31
                mem64[stack + frame.rd_num] = t1
            else
                a0 = insn
                a1 = 0
                invoke op_ptr
                t1 = mem64[r0 + AO_KIND]
                if t1 ~= AOP_REG then
                    goto .fail
                end
                t0 = mem64[r0 + AO_A]
                mem64[stack + frame.rd_cls] = t0
                t1 = mem64[r0 + AO_B]
                mem64[stack + frame.rd_num] = t1
            end

            // If set_flags (adds/subs) and not cmp/cmn, Rd cannot be SP/WSP
            if set_flags ~= 0 then
                if is_cmp == 0 then
                    t0 = mem64[stack + frame.rd_cls]
                    if t0 == RCLS_SP then
                        goto .fail
                    end
                    if t0 == RCLS_WSP then
                        goto .fail
                    end
                end
            end

            a0 = mem64[stack + frame.rd_cls]
            invoke is_r64
            mem64[stack + frame.sf] = r0
            a0 = mem64[stack + frame.rn_cls]
            invoke is_r64
            t0 = mem64[stack + frame.sf]
            if r0 ~= t0 then
                goto .fail
            end

            // src2_op = ops[base_i + 1]
            a0 = insn
            a1 = 2
            a1 -= is_cmp
            invoke op_ptr
            src2_op = r0

            // Optional mod_op = ops[base_i + 2]
            t0 = 0
            mem64[stack + frame.mod_op] = t0
            t1 = mem64[insn + AI_NOPS]
            a4 = 4
            a4 -= is_cmp                // base_i + 3
            if t1 == a4 then
                a0 = insn
                a1 = a4
                a1 -= 1
                invoke op_ptr
                mem64[stack + frame.mod_op] = r0
            end

            t0 = mem64[src2_op + AO_KIND]
            if t0 == AOP_IMM then
                goto .as_imm
            end
            if t0 ~= AOP_REG then
                goto .fail
            end

            // Register form (shifted or extended)
            t0 = mem64[src2_op + AO_A]  // rm_cls
            t1 = mem64[src2_op + AO_B]  // rm_num
            mem64[stack + frame.rm_cls] = t0
            mem64[stack + frame.rm_num] = t1
            a0 = t0
            invoke is_zr_gp
            if r0 == 0 then
                goto .fail
            end

            // Use extended form if rd or rn is SP/WSP, or mod is extend
            t0 = mem64[stack + frame.rd_cls]
            if t0 == RCLS_SP then
                goto .do_ext_reg
            end
            if t0 == RCLS_WSP then
                goto .do_ext_reg
            end
            t0 = mem64[stack + frame.rn_cls]
            if t0 == RCLS_SP then
                goto .do_ext_reg
            end
            if t0 == RCLS_WSP then
                goto .do_ext_reg
            end
            t1 = mem64[stack + frame.mod_op]
            if t1 == 0 then
                goto .do_sh_reg
            end
            t0 = mem64[t1 + AO_A]
            if t0 <s AMOD_UXTB then
                goto .do_sh_reg
            end

        .do_ext_reg:
            // Rn=31 must be SP/WSP, never XZR/WZR
            t0 = mem64[stack + frame.rn_num]
            if t0 == 31 then
                t1 = mem64[stack + frame.rn_cls]
                if t1 ~= RCLS_SP then
                    if t1 ~= RCLS_WSP then
                        goto .fail
                    end
                end
            end
            // If !set_flags, Rd=31 must be SP/WSP, never XZR/WZR
            if set_flags == 0 then
                t0 = mem64[stack + frame.rd_num]
                if t0 == 31 then
                    t1 = mem64[stack + frame.rd_cls]
                    if t1 ~= RCLS_SP then
                        if t1 ~= RCLS_WSP then
                            goto .fail
                        end
                    end
                end
            end
            // Compute rm64 = (rm_cls == RCLS_X) into tmp
            t0 = mem64[stack + frame.rm_cls]
            if t0 == RCLS_X then
                tmp = 1
            else
                tmp = 0
            end
            // opt default = sf ? 3 (uxtx) : 2 (uxtw)
            t0 = mem64[stack + frame.sf]
            a4 = 2
            a4 += t0                    // opt
            mem64[stack + frame.opt_sh] = a4
            t1 = 0                      // imm3
            a2 = mem64[stack + frame.mod_op]
            if a2 == 0 then
                // No modifier: Rm width must match sf
                if tmp ~= t0 then
                    goto .fail
                end
                goto .emit_ext
            end
            a0 = mem64[a2 + AO_KIND]
            if a0 ~= AOP_MOD then
                goto .fail
            end
            a0 = mem64[a2 + AO_A]
            if a0 == AMOD_LSL then
                // LSL requires explicit shift amount
                a0 = mem64[a2 + AO_B]
                if a0 == 0 then
                    goto .fail
                end
                if t0 == 0 then
                    if tmp ~= 0 then
                        goto .fail
                    end
                    a4 = 2
                else
                    if tmp == 0 then
                        goto .fail
                    end
                    a4 = 3              // 64-bit LSL requires Xm (uxtx)
                end
                mem64[stack + frame.opt_sh] = a4
                goto .ext_amt
            end
            invoke mod_to_ext
            if r0 <s 0 then
                goto .fail
            end
            mem64[stack + frame.opt_sh] = r0
            // Validate Rm width against extend option:
            // sf==0 (W): Rm must be W (rm64 == 0)
            // sf==1 (X): uxtx(3)/sxtx(7) require X (rm64 == 1); others require W (rm64 == 0)
            t0 = mem64[stack + frame.sf]
            t1 = mem64[stack + frame.rm_cls]
            if t1 == RCLS_X then
                tmp = 1
            else
                tmp = 0
            end
            if t0 ~= 0 then
                if r0 == 3 then
                    if tmp == 0 then
                        goto .fail
                    end
                    goto .ext_amt
                end
                if r0 == 7 then
                    if tmp == 0 then
                        goto .fail
                    end
                    goto .ext_amt
                end
            end
            if tmp ~= 0 then
                goto .fail
            end
        .ext_amt:
            a2 = mem64[stack + frame.mod_op]
            a0 = mem64[a2 + AO_B]
            t1 = 0                      // imm3
            if a0 ~= 0 then
                invoke expr.eval
                if a3 == 0 then
                    goto .fail
                end
                if r0 >u 4 then
                    goto .fail
                end
                t1 = r0
            end
        .emit_ext:
            t0 = mem64[stack + frame.sf]
            t0 <<= 31
            a0 = is_sub
            a0 <<= 30
            t0 |= a0
            a0 = set_flags
            a0 <<= 29
            t0 |= a0
            movi @a0, 0x0b200000
            t0 |= a0
            a0 = mem64[stack + frame.rm_num]
            a0 <<= 16
            t0 |= a0
            a0 = mem64[stack + frame.opt_sh]
            a0 <<= 13
            t0 |= a0
            t1 <<= 10
            t0 |= t1
            a0 = mem64[stack + frame.rn_num]
            a0 <<= 5
            t0 |= a0
            a0 = mem64[stack + frame.rd_num]
            t0 |= a0
            r0 = t0
            r1 = 1
            goto .ret

        .do_sh_reg:
            // Shifted register: check rm width == sf
            a0 = mem64[stack + frame.rm_cls]
            invoke is_r64
            t0 = mem64[stack + frame.sf]
            if r0 ~= t0 then
                goto .fail
            end
            t0 = 0
            mem64[stack + frame.opt_sh] = t0
            t1 = 0                      // amt
            a2 = mem64[stack + frame.mod_op]
            if a2 ~= 0 then
                a0 = mem64[a2 + AO_KIND]
                if a0 ~= AOP_MOD then
                    goto .fail
                end
                a0 = mem64[a2 + AO_A]
                invoke mod_to_shift
                if r0 <s 0 then
                    goto .fail
                end
                if r0 == 3 then
                    goto .fail
                end
                mem64[stack + frame.opt_sh] = r0
                a2 = mem64[stack + frame.mod_op]
                a0 = mem64[a2 + AO_B]
                if a0 == 0 then
                    goto .fail
                end
                invoke expr.eval
                if a3 == 0 then
                    goto .fail
                end
                t1 = r0
                a0 = mem64[stack + frame.sf]
                if a0 == 0 then
                    a4 = 32
                else
                    a4 = 64
                end
                if t1 <s 0 then
                    goto .fail
                end
                if t1 >=s a4 then
                    goto .fail
                end
            end
            t0 = mem64[stack + frame.sf]
            t0 <<= 31
            a0 = is_sub
            a0 <<= 30
            t0 |= a0
            a0 = set_flags
            a0 <<= 29
            t0 |= a0
            movi @a0, 0x0b000000
            t0 |= a0
            a0 = mem64[stack + frame.opt_sh]
            a0 <<= 22
            t0 |= a0
            a0 = mem64[stack + frame.rm_num]
            a0 <<= 16
            t0 |= a0
            t1 <<= 10
            t0 |= t1
            a0 = mem64[stack + frame.rn_num]
            a0 <<= 5
            t0 |= a0
            a0 = mem64[stack + frame.rd_num]
            t0 |= a0
            r0 = t0
            r1 = 1
            goto .ret

        .as_imm:
            // Rn=31 must be SP/WSP, never XZR/WZR
            t0 = mem64[stack + frame.rn_num]
            if t0 == 31 then
                t1 = mem64[stack + frame.rn_cls]
                if t1 ~= RCLS_SP then
                    if t1 ~= RCLS_WSP then
                        goto .fail
                    end
                end
            end
            // If !set_flags, Rd=31 must be SP/WSP, never XZR/WZR
            if set_flags == 0 then
                t0 = mem64[stack + frame.rd_num]
                if t0 == 31 then
                    t1 = mem64[stack + frame.rd_cls]
                    if t1 ~= RCLS_SP then
                        if t1 ~= RCLS_WSP then
                            goto .fail
                        end
                    end
                end
            end
            a0 = mem64[src2_op + AO_E]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.imm_lo] = r0
            mem64[stack + frame.imm_hi] = a1

            // Check explicit relocation operator: add Xd, Xn, lo12/tprel_hi12/tprel_lo12(sym)
            t0 = mem64[state + kyogre.ST_EV_ROP]
            if t0 ~= 0 then
                t1 = mem64[state + kyogre.ST_OUT_FMT]
                if t1 ~= kyogre.FMT_ELF64_OBJ then
                    goto .err_imm
                end
                if is_sub ~= 0 then
                    goto .err_imm
                end
                if set_flags ~= 0 then
                    goto .err_imm
                end
                t1 = mem64[stack + frame.mod_op]
                if t1 ~= 0 then
                    goto .err_imm
                end
                a2 = mem64[state + kyogre.ST_EV_RSYM]
                if a2 <s 0 then
                    goto .err_imm
                end
                if t0 == kyogre.RELOC_OP_LO12 then
                    t1 = 0
                    a1 = elf64_obj.R_AARCH64_ADD_ABS_LO12_NC
                else
                    if t0 == kyogre.RELOC_OP_TPREL_HI12 then
                        t1 = 1
                        a1 = elf64_obj.R_AARCH64_TLSLE_ADD_TPREL_HI12
                    else
                        if t0 == kyogre.RELOC_OP_TPREL_LO12 then
                            t1 = 0
                            a1 = elf64_obj.R_AARCH64_TLSLE_ADD_TPREL_LO12_NC
                        else
                            goto .err_imm
                        end
                    end
                end
                mem64[stack + frame.opt_sh] = t1
                a0 = mem64[state + kyogre.ST_CUR_STMT_OFF]
                a3 = mem64[state + kyogre.ST_EV_RADD]
                invoke core.emit_obj_reloc
                t0 = 0
                mem64[stack + frame.imm_lo] = t0
                goto .emit_imm
            end

            t0 = 0
            mem64[stack + frame.opt_sh] = t0
            a2 = mem64[stack + frame.mod_op]
            if a2 ~= 0 then
                // Explicit lsl #0 or lsl #12
                a0 = mem64[a2 + AO_KIND]
                if a0 ~= AOP_MOD then
                    goto .fail
                end
                a0 = mem64[a2 + AO_A]
                if a0 ~= AMOD_LSL then
                    goto .fail
                end
                a0 = mem64[a2 + AO_B]
                if a0 == 0 then
                    goto .fail
                end
                invoke expr.eval
                if a3 == 0 then
                    goto .fail
                end
                if r0 ~= 0 then
                    if r0 ~= 12 then
                        goto .fail
                    end
                    t0 = 1
                    mem64[stack + frame.opt_sh] = t0
                end
                t0 = mem64[stack + frame.imm_lo]
                t1 = mem64[stack + frame.imm_hi]
                if t1 ~= 0 then
                    t1 += 1
                    if t1 ~= 0 then
                        goto .err_imm
                    end
                    if t0 == 0 then
                        goto .err_imm
                    end
                    t0 = -t0
                    mem64[stack + frame.imm_lo] = t0
                    is_sub ~= 1
                end
                if t0 >u 4095 then
                    goto .err_imm
                end
                goto .emit_imm
            end

            // Auto shift (0 or 12)
            t0 = mem64[stack + frame.imm_lo]
            t1 = mem64[stack + frame.imm_hi]
            if t1 ~= 0 then
                // Negative immediate -k flips add <-> sub (and adds <-> subs, cmp <-> cmn)
                t1 += 1
                if t1 ~= 0 then
                    goto .err_imm
                end
                if t0 == 0 then
                    goto .err_imm
                end
                t0 = -t0
                mem64[stack + frame.imm_lo] = t0
                is_sub ~= 1
            end
            if t0 >u 4095 then
                a0 = t0
                a0 &= 0xfff
                if a0 ~= 0 then
                    goto .err_imm
                end
                t0 >>= 12
                if t0 >u 4095 then
                    goto .err_imm
                end
                mem64[stack + frame.imm_lo] = t0
                t1 = 1
                mem64[stack + frame.opt_sh] = t1
            end

        .emit_imm:
            t0 = mem64[stack + frame.sf]
            t0 <<= 31
            a0 = is_sub
            a0 <<= 30
            t0 |= a0
            a0 = set_flags
            a0 <<= 29
            t0 |= a0
            movi @a0, 0x11000000
            t0 |= a0
            a0 = mem64[stack + frame.opt_sh]
            a0 <<= 22
            t0 |= a0
            a0 = mem64[stack + frame.imm_lo]
            a0 <<= 10
            t0 |= a0
            a0 = mem64[stack + frame.rn_num]
            a0 <<= 5
            t0 |= a0
            a0 = mem64[stack + frame.rd_num]
            t0 |= a0
            r0 = t0
            r1 = 1
            goto .ret

        .err_imm:
            a0 = mem64[insn + AI_FILE]
            a1 = mem64[src2_op + AO_LINE]
            addr.near @a2, .m_imm
            invoke sys.diag_err
        .fail:
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end
.m_imm: byte "immediate out of range for add/sub/cmp (0..4095 or <<12)", 0

align 4
// ---- Main AArch64 Statement Encoder Helpers ----
// Uniform helper convention:
//   enc_*(arg0=A64Insn*) -> ret0=status (0=unmatched, 1=emit word in ret1, 2=done/err-reported, -1=unsup), ret1=word

align 4
// enc_sys_misc(arg0=insn) -> ret0=status, ret1=word
// Handles: zero-op, barriers, bti/psb/tsb, hint/clrex/udf/exceptions, mrs/msr, sysop, sys/sysl
enc_sys_misc:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, tmp @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tbl: u64, aux: u64, aux2: u64, p1: u64, p2: u64, p3: u64, p4: u64, cn: u64, cm: u64, op1: u64), align 16
            insn = a0
            mnem = mem64[insn + AI_MNEM]
            nops = mem64[insn + AI_NOPS]
            o0 = insn
            o0 += AI_OPS
            o1 = o0
            o1 += AO_SIZE

            // ==== 1. Zero-operand instructions ====
            if nops == 0 then
                addr.near @t0, _zero_tbl
                mem64[stack + frame.tbl] = t0
                a1 = mem64[t0]
                while a1 ~= 0 do
                    a0 = mnem
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = mem64[stack + frame.tbl]
                        r1 = mem64[t0 + 8]
                        r0 = 1
                        goto .ret
                    end
                    t0 = mem64[stack + frame.tbl]
                    t0 += 16
                    mem64[stack + frame.tbl] = t0
                    a1 = mem64[t0]
                end
            end

            // ==== 2. Barriers (dmb/dsb/isb) ====
            if nops == 1 then
                a0 = mnem
                addr.near @a1, _k_dmb
                invoke sys.streq
                if r0 ~= 0 then
                    movi @t0, 0xd50330bf
                    goto .bar_go
                end
                a0 = mnem
                addr.near @a1, _k_dsb
                invoke sys.streq
                if r0 ~= 0 then
                    movi @t0, 0xd503309f
                    goto .bar_go
                end
                a0 = mnem
                addr.near @a1, _k_isb
                invoke sys.streq
                if r0 ~= 0 then
                    movi @t0, 0xd50330df
                .bar_go:
                    mem64[stack + frame.aux] = t0
                    t1 = mem64[o0 + AO_KIND]
                    if t1 == AOP_BARRIER then
                        a0 = mem64[o0 + AO_B]
                        invoke parse_barrier
                        if r0 <s 0 then
                            goto .unsup
                        end
                        t1 = r0
                        t1 <<= 8
                        t0 = mem64[stack + frame.aux]
                        t0 |= t1
                        r1 = t0
                        r0 = 1
                        goto .ret
                    end
                    if t1 ~= AOP_IMM then
                        goto .unsup
                    end
                    a0 = mem64[o0 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    if r0 <s 0 then
                        goto .unsup
                    end
                    if r0 >s 15 then
                        goto .unsup
                    end
                    t1 = r0
                    t1 <<= 8
                    t0 = mem64[stack + frame.aux]
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                end

                // ==== 2b. 1-op hint/sync aliases: bti c|j|jc|r, psb csync, tsb csync ====
                t1 = mem64[o0 + AO_KIND]
                if t1 == AOP_BARRIER then
                    a0 = mnem
                    addr.near @a1, _k_bti
                    invoke sys.streq
                    if r0 ~= 0 then
                        a0 = mem64[o0 + AO_B]
                        addr.near @a1, _k_bti_r
                        invoke sys.strcaseeq
                        if r0 ~= 0 then
                            movi @r1, 0xd503241f
                            r0 = 1
                            goto .ret
                        end
                        a0 = mem64[o0 + AO_B]
                        addr.near @a1, _k_bti_c
                        invoke sys.strcaseeq
                        if r0 ~= 0 then
                            movi @r1, 0xd503245f
                            r0 = 1
                            goto .ret
                        end
                        a0 = mem64[o0 + AO_B]
                        addr.near @a1, _k_bti_j
                        invoke sys.strcaseeq
                        if r0 ~= 0 then
                            movi @r1, 0xd503249f
                            r0 = 1
                            goto .ret
                        end
                        a0 = mem64[o0 + AO_B]
                        addr.near @a1, _k_bti_jc
                        invoke sys.strcaseeq
                        if r0 == 0 then
                            goto .unsup
                        end
                        movi @r1, 0xd50324df
                        r0 = 1
                        goto .ret
                    end
                    a0 = mnem
                    addr.near @a1, _k_psb
                    invoke sys.streq
                    if r0 ~= 0 then
                        a0 = mem64[o0 + AO_B]
                        addr.near @a1, _k_csync
                        invoke sys.strcaseeq
                        if r0 == 0 then
                            goto .unsup
                        end
                        movi @r1, 0xd503223f
                        r0 = 1
                        goto .ret
                    end
                    a0 = mnem
                    addr.near @a1, _k_tsb
                    invoke sys.streq
                    if r0 ~= 0 then
                        a0 = mem64[o0 + AO_B]
                        addr.near @a1, _k_csync
                        invoke sys.strcaseeq
                        if r0 == 0 then
                            goto .unsup
                        end
                        movi @r1, 0xd503225f
                        r0 = 1
                        goto .ret
                    end
                    goto .not_exc
                end

                // ==== 3. Exceptions & 1-imm system ops: svc/hvc/smc/brk/hlt/udf/hint/clrex #imm ====
                if t1 ~= AOP_IMM then
                    goto .not_exc
                end
                a0 = mnem
                addr.near @a1, _k_hint
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = mem64[o0 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    if r0 <s 0 then
                        goto .unsup
                    end
                    if r0 >s 127 then
                        goto .unsup
                    end
                    t1 = r0
                    t1 <<= 5
                    movi @t0, 0xd503201f
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                a0 = mnem
                addr.near @a1, _k_clrex
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = mem64[o0 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    if r0 <s 0 then
                        goto .unsup
                    end
                    if r0 >s 15 then
                        goto .unsup
                    end
                    t1 = r0
                    t1 <<= 8
                    movi @t0, 0xd503305f
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                a0 = mnem
                addr.near @a1, _k_udf
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = mem64[o0 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    mem64[stack + frame.aux] = r0
                    a0 := r0
                    a2 = 16
                    invoke sys.i128_fits_unsigned
                    if r0 == 0 then
                        goto .unsup
                    end
                    t0 = mem64[stack + frame.aux]
                    t0 &= 0xffff
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                addr.near @t0, _exc_tbl
                mem64[stack + frame.tbl] = t0
                a1 = mem64[t0]
                while a1 ~= 0 do
                    a0 = mnem
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = mem64[stack + frame.tbl]
                        t1 = mem64[t0 + 8]
                        mem64[stack + frame.aux2] = t1
                        a0 = mem64[o0 + AO_E]
                        invoke expr.eval
                        if a3 == 0 then
                            goto .done
                        end
                        mem64[stack + frame.aux] = r0
                        a0 := r0
                        a2 = 16
                        invoke sys.i128_fits_unsigned
                        if r0 == 0 then
                            goto .unsup
                        end
                        t0 = mem64[stack + frame.aux]
                        t0 <<= 5
                        t1 = mem64[stack + frame.aux2]
                        t1 |= t0
                        r1 = t1
                        r0 = 1
                        goto .ret
                    end
                    t0 = mem64[stack + frame.tbl]
                    t0 += 16
                    mem64[stack + frame.tbl] = t0
                    a1 = mem64[t0]
                end
            end

        .not_exc:
            // ==== 4. MRS / MSR ====
            if nops == 2 then
                a0 = mnem
                addr.near @a1, _k_mrs
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[o0 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o0 + AO_A]
                    if t0 ~= RCLS_X then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_A]
                    if t0 ~= RCLS_SYS then
                        goto .unsup
                    end
                    movi @t0, 0xd5300000
                    t1 = mem64[o1 + AO_B]
                    t1 <<= 5
                    t0 |= t1
                    t1 = mem64[o0 + AO_B]
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                a0 = mnem
                addr.near @a1, _k_msr
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[o0 + AO_KIND]
                    t1 = mem64[o1 + AO_KIND]
                    if t0 == AOP_REG then
                        if t1 == AOP_REG then
                            t0 = mem64[o0 + AO_A]
                            if t0 ~= RCLS_SYS then
                                goto .unsup
                            end
                            t0 = mem64[o1 + AO_A]
                            if t0 ~= RCLS_X then
                                goto .unsup
                            end
                            movi @t0, 0xd5100000
                            t1 = mem64[o0 + AO_B]
                            t1 <<= 5
                            t0 |= t1
                            t1 = mem64[o1 + AO_B]
                            t0 |= t1
                            r1 = t0
                            r0 = 1
                            goto .ret
                        end
                    end
                    if t1 ~= AOP_IMM then
                        goto .unsup
                    end
                    if t0 == AOP_BARRIER then
                        t1 = mem64[o0 + AO_B]
                    else
                        t1 = mem64[o0 + AO_C]
                    end
                    mem64[stack + frame.tbl] = t1
                    a0 = t1
                    addr.near @a1, _k_spsel
                    invoke sys.strcaseeq
                    if r0 ~= 0 then
                        t0 = 0
                        t1 = 5
                        goto .mp_em
                    end
                    a0 = mem64[stack + frame.tbl]
                    addr.near @a1, _k_daifset
                    invoke sys.strcaseeq
                    if r0 ~= 0 then
                        t0 = 3
                        t1 = 6
                        goto .mp_em
                    end
                    a0 = mem64[stack + frame.tbl]
                    addr.near @a1, _k_daifclr
                    invoke sys.strcaseeq
                    if r0 == 0 then
                        goto .unsup
                    end
                    t0 = 3
                    t1 = 7
                .mp_em:
                    mem64[stack + frame.aux] = t0
                    mem64[stack + frame.aux2] = t1
                    a0 = mem64[o1 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    if r0 <s 0 then
                        goto .unsup
                    end
                    if r0 >s 15 then
                        goto .unsup
                    end
                    movi @t0, 0xd500401f
                    t1 = mem64[stack + frame.aux]
                    t1 <<= 16
                    t0 |= t1
                    t1 = r0
                    t1 <<= 8
                    t0 |= t1
                    t1 = mem64[stack + frame.aux2]
                    t1 <<= 5
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
            end

            // ==== 4b. System maintenance ops: ic / dc / tlbi / at ====
            if nops == 1 then
                goto .try_sysop
            end
            if nops == 2 then
            .try_sysop:
                t0 = mem64[o0 + AO_KIND]
                if t0 == AOP_BARRIER then
                    addr.near @t0, a64_sysop_tbl
                    mem64[stack + frame.tbl] = t0
                    a1 = mem64[t0]
                    while a1 ~= 0 do
                        a0 = mnem
                        invoke sys.streq
                        if r0 ~= 0 then
                            t0 = mem64[stack + frame.tbl]
                            a0 = mem64[o0 + AO_B]
                            a1 = mem64[t0 + 8]
                            invoke sys.strcaseeq
                            if r0 ~= 0 then
                                t0 = mem64[stack + frame.tbl]
                                t1 = mem64[t0 + 24]     // has_rt
                                if t1 == 0 then
                                    if nops ~= 1 then
                                        goto .unsup
                                    end
                                    r1 = mem64[t0 + 16]
                                    r0 = 1
                                    goto .ret
                                end
                                if nops ~= 2 then
                                    goto .unsup
                                end
                                t1 = mem64[o1 + AO_KIND]
                                if t1 ~= AOP_REG then
                                    goto .unsup
                                end
                                t1 = mem64[o1 + AO_A]
                                if t1 ~= RCLS_X then
                                    goto .unsup
                                end
                                t1 = mem64[t0 + 16]
                                a0 = mem64[o1 + AO_B]
                                t1 |= a0
                                r1 = t1
                                r0 = 1
                                goto .ret
                            end
                        end
                        t0 = mem64[stack + frame.tbl]
                        t0 += 32
                        mem64[stack + frame.tbl] = t0
                        a1 = mem64[t0]
                    end
                end
            end

            // ==== 4c. Generic SYS / SYSL ====
            a0 = mnem
            addr.near @a1, _k_sys
            invoke sys.streq
            if r0 ~= 0 then
                if nops == 4 then
                    t0 = 31
                else
                    if nops ~= 5 then
                        goto .unsup
                    end
                    a0 = insn
                    a1 = 4
                    invoke op_ptr
                    t1 = mem64[r0 + AO_KIND]
                    if t1 ~= AOP_REG then
                        goto .unsup
                    end
                    t1 = mem64[r0 + AO_A]
                    if t1 ~= RCLS_X then
                        goto .unsup
                    end
                    t0 = mem64[r0 + AO_B]
                end
                mem64[stack + frame.aux2] = t0          // Rt
                t0 = 0
                mem64[stack + frame.aux] = t0           // L=0
                mem64[stack + frame.p1] = o0
                mem64[stack + frame.p2] = o1
                t0 = o1
                t0 += AO_SIZE
                mem64[stack + frame.p3] = t0
                t0 += AO_SIZE
                mem64[stack + frame.p4] = t0
                goto .sys_enc_go
            end
            a0 = mnem
            addr.near @a1, _k_sysl
            invoke sys.streq
            if r0 == 0 then
                goto .unmatched
            end
            if nops ~= 5 then
                goto .unsup
            end
            t0 = mem64[o0 + AO_KIND]
            if t0 ~= AOP_REG then
                goto .unsup
            end
            t0 = mem64[o0 + AO_A]
            if t0 ~= RCLS_X then
                goto .unsup
            end
            t0 = mem64[o0 + AO_B]
            mem64[stack + frame.aux2] = t0              // Rt
            t0 = 1
            mem64[stack + frame.aux] = t0               // L=1
            mem64[stack + frame.p1] = o1
            t0 = o1
            t0 += AO_SIZE
            mem64[stack + frame.p2] = t0
            t0 += AO_SIZE
            mem64[stack + frame.p3] = t0
            a0 = insn
            a1 = 4
            invoke op_ptr
            mem64[stack + frame.p4] = r0

        .sys_enc_go:
            t0 = mem64[stack + frame.p1]
            t1 = mem64[t0 + AO_KIND]
            if t1 ~= AOP_IMM then
                goto .unsup
            end
            t0 = mem64[stack + frame.p2]
            t1 = mem64[t0 + AO_KIND]
            if t1 ~= AOP_BARRIER then
                goto .unsup
            end
            t0 = mem64[stack + frame.p3]
            t1 = mem64[t0 + AO_KIND]
            if t1 ~= AOP_BARRIER then
                goto .unsup
            end
            t0 = mem64[stack + frame.p4]
            t1 = mem64[t0 + AO_KIND]
            if t1 ~= AOP_IMM then
                goto .unsup
            end

            t0 = mem64[stack + frame.p2]
            a0 = mem64[t0 + AO_B]
            invoke parse_creg
            if r0 <s 0 then
                goto .unsup
            end
            mem64[stack + frame.cn] = r0

            t0 = mem64[stack + frame.p3]
            a0 = mem64[t0 + AO_B]
            invoke parse_creg
            if r0 <s 0 then
                goto .unsup
            end
            mem64[stack + frame.cm] = r0

            t0 = mem64[stack + frame.p1]
            a0 = mem64[t0 + AO_E]
            invoke expr.eval
            if a3 == 0 then
                goto .done
            end
            if r0 <s 0 then
                goto .unsup
            end
            if r0 >s 7 then
                goto .unsup
            end
            mem64[stack + frame.op1] = r0

            t0 = mem64[stack + frame.p4]
            a0 = mem64[t0 + AO_E]
            invoke expr.eval
            if a3 == 0 then
                goto .done
            end
            if r0 <s 0 then
                goto .unsup
            end
            if r0 >s 7 then
                goto .unsup
            end
            // 0xd5080000 | (L<<21) | (op1<<16) | (cN<<12) | (cM<<8) | (op2<<5) | Rt
            movi @t0, 0xd5080000
            t1 = mem64[stack + frame.aux]
            t1 <<= 21
            t0 |= t1
            t1 = mem64[stack + frame.op1]
            t1 <<= 16
            t0 |= t1
            t1 = mem64[stack + frame.cn]
            t1 <<= 12
            t0 |= t1
            t1 = mem64[stack + frame.cm]
            t1 <<= 8
            t0 |= t1
            t1 = r0
            t1 <<= 5
            t0 |= t1
            t1 = mem64[stack + frame.aux2]
            t0 |= t1
            r1 = t0
            r0 = 1
            goto .ret

        .unsup:
            r0 = -1
            r1 = 0
            goto .ret
        .done:
            r0 = 2
            r1 = 0
            goto .ret
        .unmatched:
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

align 4
// enc_branch_adr(arg0=insn) -> ret0=status, ret1=word
// Handles: b, bl, b.cond, setf8/16, br/blr/ret, 1-op PAuth, cbz/cbnz, tbz/tbnz, adr/adrp
enc_branch_adr:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, tmp @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(aux: u64, aux2: u64, o2: u64, lo: u64, hi: u64), align 16
            insn = a0
            mnem = mem64[insn + AI_MNEM]
            nops = mem64[insn + AI_NOPS]
            o0 = insn
            o0 += AI_OPS
            o1 = o0
            o1 += AO_SIZE
            t0 = o1
            t0 += AO_SIZE
            mem64[stack + frame.o2] = t0

            // ==== 5. Branches ====
            if nops == 1 then
                a0 = mnem
                addr.near @a1, _k_b
                invoke sys.streq
                if r0 ~= 0 then
                    movi @t0, 0x14000000
                    t1 = elf64_obj.R_AARCH64_JUMP26
                    goto .do_b_bl
                end
                a0 = mnem
                addr.near @a1, _k_bl
                invoke sys.streq
                if r0 ~= 0 then
                    movi @t0, 0x94000000
                    t1 = elf64_obj.R_AARCH64_CALL26
                .do_b_bl:
                    mem64[stack + frame.aux] = t0
                    mem64[stack + frame.aux2] = t1
                    t0 = mem64[o0 + AO_KIND]
                    if t0 ~= AOP_IMM then
                        goto .unsup
                    end
                    a0 = mem64[o0 + AO_E]
                    a1 = 26
                    a2 = mem64[insn + AI_FILE]
                    a3 = mem64[o0 + AO_LINE]
                    a4 = mem64[stack + frame.aux2]
                    invoke enc_branch_rel
                    if r1 == 0 then
                        goto .done
                    end
                    t0 = r0
                    t0 &= 0x3ffffff
                    t1 = mem64[stack + frame.aux]
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                // b.cond
                t0:32 = mem8[mnem]
                if t0:32 == 'b' then
                    t0:32 = mem8[mnem + 1]
                    if t0:32 == '.' then
                        a0 = mnem
                        a0 += 2
                        invoke parse_cond
                        if r0 <s 0 then
                            goto .unsup
                        end
                        mem64[stack + frame.aux] = r0
                        t0 = mem64[o0 + AO_KIND]
                        if t0 ~= AOP_IMM then
                            goto .unsup
                        end
                        a0 = mem64[o0 + AO_E]
                        a1 = 19
                        a2 = mem64[insn + AI_FILE]
                        a3 = mem64[o0 + AO_LINE]
                        a4 = elf64_obj.R_AARCH64_CONDBR19
                        invoke enc_branch_rel
                        if r1 == 0 then
                            goto .done
                        end
                        t0 = r0
                        t0 &= 0x7ffff
                        t0 <<= 5
                        movi @t1, 0x54000000
                        t0 |= t1
                        t1 = mem64[stack + frame.aux]
                        t0 |= t1
                        r1 = t0
                        r0 = 1
                        goto .ret
                    end
                end

                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .not_br1
                end
                // setf8 / setf16 Wn (RCLS_W)
                a0 = mnem
                addr.near @a1, _k_setf8
                invoke sys.streq
                if r0 ~= 0 then
                    movi @t0, 0x3a00080d
                    goto .setf_go
                end
                a0 = mnem
                addr.near @a1, _k_setf16
                invoke sys.streq
                if r0 ~= 0 then
                    movi @t0, 0x3a00480d
                .setf_go:
                    t1 = mem64[o0 + AO_A]
                    if t1 ~= RCLS_W then
                        goto .unsup
                    end
                    t1 = mem64[o0 + AO_B]
                    t1 <<= 5
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                end

                t0 = mem64[o0 + AO_A]
                if t0 ~= RCLS_X then
                    goto .not_br1
                end
                a0 = mnem
                addr.near @a1, _k_br
                invoke sys.streq
                if r0 ~= 0 then
                    movi @t0, 0xd61f0000
                    goto .em_rbr
                end
                a0 = mnem
                addr.near @a1, _k_blr
                invoke sys.streq
                if r0 ~= 0 then
                    movi @t0, 0xd63f0000
                    goto .em_rbr
                end
                a0 = mnem
                addr.near @a1, _k_ret
                invoke sys.streq
                if r0 ~= 0 then
                    movi @t0, 0xd65f0000
                .em_rbr:
                    t1 = mem64[o0 + AO_B]
                    t1 <<= 5
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                // 1-op PAuth: braaz/brabz/blraaz/blrabz/paciza..autdzb/xpaci/xpacd
                addr.near @t0, _pauth1_tbl
                mem64[stack + frame.aux] = t0
                a1 = mem64[t0]
                while a1 ~= 0 do
                    a0 = mnem
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = mem64[stack + frame.aux]
                        a0 = mem64[t0 + 8]      // base_word
                        a1 = mem64[t0 + 16]     // reg_shift (0 or 5)
                        t1 = mem64[o0 + AO_B]
                        if a1 ~= 0 then
                            t1 <<= 5
                        end
                        a0 |= t1
                        r1 = a0
                        r0 = 1
                        goto .ret
                    end
                    t0 = mem64[stack + frame.aux]
                    t0 += 24
                    mem64[stack + frame.aux] = t0
                    a1 = mem64[t0]
                end
            end

        .not_br1:
            // cbz / cbnz
            if nops == 2 then
                a0 = mnem
                addr.near @a1, _k_cbz
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    goto .cbz_go
                end
                a0 = mnem
                addr.near @a1, _k_cbnz
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                .cbz_go:
                    mem64[stack + frame.aux] = t0
                    t1 = mem64[o0 + AO_KIND]
                    if t1 ~= AOP_REG then
                        goto .unsup
                    end
                    t1 = mem64[o1 + AO_KIND]
                    if t1 ~= AOP_IMM then
                        goto .unsup
                    end
                    a0 = mem64[o0 + AO_A]
                    invoke is_zr_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[o1 + AO_E]
                    a1 = 19
                    a2 = mem64[insn + AI_FILE]
                    a3 = mem64[o1 + AO_LINE]
                    a4 = elf64_obj.R_AARCH64_CONDBR19
                    invoke enc_branch_rel
                    if r1 == 0 then
                        goto .done
                    end
                    mem64[stack + frame.aux2] = r0
                    a0 = mem64[o0 + AO_A]
                    invoke is_r64
                    t0 = r0
                    t0 <<= 31
                    movi @t1, 0x34000000
                    t0 |= t1
                    t1 = mem64[stack + frame.aux]
                    t1 <<= 24
                    t0 |= t1
                    t1 = mem64[stack + frame.aux2]
                    t1 &= 0x7ffff
                    t1 <<= 5
                    t0 |= t1
                    t1 = mem64[o0 + AO_B]
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
            end

            // tbz / tbnz
            if nops == 3 then
                a0 = mnem
                addr.near @a1, _k_tbz
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    goto .tbz_go
                end
                a0 = mnem
                addr.near @a1, _k_tbnz
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                .tbz_go:
                    mem64[stack + frame.aux] = t0
                    t1 = mem64[o0 + AO_KIND]
                    if t1 ~= AOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[o0 + AO_A]
                    invoke is_zr_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    t1 = mem64[o1 + AO_KIND]
                    if t1 ~= AOP_IMM then
                        goto .unsup
                    end
                    t0 = mem64[stack + frame.o2]
                    t1 = mem64[t0 + AO_KIND]
                    if t1 ~= AOP_IMM then
                        goto .unsup
                    end
                    a0 = mem64[o1 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    mem64[stack + frame.aux2] = r0      // bitnum
                    a0 = mem64[o0 + AO_A]
                    invoke is_r64
                    if r0 == 0 then
                        t1 = 32
                    else
                        t1 = 64
                    end
                    t0 = mem64[stack + frame.aux2]
                    if t0 <s 0 then
                        goto .unsup
                    end
                    if t0 >=s t1 then
                        goto .unsup
                    end
                    t0 = mem64[stack + frame.o2]
                    a0 = mem64[t0 + AO_E]
                    a1 = 14
                    a2 = mem64[insn + AI_FILE]
                    a3 = mem64[t0 + AO_LINE]
                    a4 = elf64_obj.R_AARCH64_TSTBR14
                    invoke enc_branch_rel
                    if r1 == 0 then
                        goto .done
                    end
                    a0 := r0
                    a0 &= 0x3fff
                    a0 <<= 5
                    t1 = mem64[stack + frame.aux2]
                    t0 = t1
                    t0 >>= 5
                    t0 &= 1
                    t0 <<= 31
                    movi @a1, 0x36000000
                    t0 |= a1
                    a1 = mem64[stack + frame.aux]
                    a1 <<= 24
                    t0 |= a1
                    t1 &= 31
                    t1 <<= 19
                    t0 |= t1
                    t0 |= a0
                    t1 = mem64[o0 + AO_B]
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
            end

            // ==== 6. ADR / ADRP ====
            if nops == 2 then
                a0 = mnem
                addr.near @a1, _k_adr
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    goto .adr_go
                end
                a0 = mnem
                addr.near @a1, _k_adrp
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                .adr_go:
                    mem64[stack + frame.aux] = t0
                    t1 = mem64[o0 + AO_KIND]
                    if t1 ~= AOP_REG then
                        goto .unsup
                    end
                    t1 = mem64[o0 + AO_A]
                    if t1 ~= RCLS_X then
                        goto .unsup
                    end
                    t1 = mem64[o1 + AO_KIND]
                    if t1 ~= AOP_IMM then
                        goto .unsup
                    end
                    a0 = mem64[o1 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    mem64[stack + frame.lo] = r0
                    mem64[stack + frame.hi] = a1

                    // Check explicit got(sym) or relocatable symbol on adr/adrp
                    t0 = mem64[state + kyogre.ST_EV_ROP]
                    if t0 ~= 0 then
                        t1 = mem64[state + kyogre.ST_OUT_FMT]
                        if t1 ~= kyogre.FMT_ELF64_OBJ then
                            goto .unsup
                        end
                        t1 = mem64[stack + frame.aux]
                        if t1 == 0 then
                            goto .unsup
                        end // got() only valid with adrp
                        if t0 ~= kyogre.RELOC_OP_GOT then
                            goto .unsup
                        end
                        a2 = mem64[state + kyogre.ST_EV_RSYM]
                        if a2 <s 0 then
                            goto .unsup
                        end
                        a0 = mem64[state + kyogre.ST_CUR_STMT_OFF]
                        a1 = elf64_obj.R_AARCH64_ADR_GOT_PAGE
                        a3 = mem64[state + kyogre.ST_EV_RADD]
                        invoke core.emit_obj_reloc
                        t0 = 0
                        goto .adr_enc
                    end
                    a0 = mem64[state + kyogre.ST_EV_RSYM]
                    a1 = mem64[stack + frame.aux]
                    a1 ~= 1                             // is_pc_rel = !is_adrp
                    invoke core.symbol_needs_reloc
                    if r0 ~= 0 then
                        a0 = mem64[state + kyogre.ST_CUR_STMT_OFF]
                        t0 = mem64[stack + frame.aux]
                        if t0 ~= 0 then
                            a1 = elf64_obj.R_AARCH64_ADR_PREL_PG_HI21
                        else
                            a1 = elf64_obj.R_AARCH64_ADR_PREL_LO21
                        end
                        a2 = mem64[state + kyogre.ST_EV_RSYM]
                        a3 = mem64[state + kyogre.ST_EV_RADD]
                        invoke core.emit_obj_reloc
                        t0 = 0
                        goto .adr_enc
                    end
                    t0 = mem64[stack + frame.lo]
                    t1 = mem64[stack + frame.hi]
                    a4 = mem64[state + kyogre.ST_CUR_DOLLAR]
                    a0 = mem64[stack + frame.aux]
                    if a0 == 0 then
                        if t0 <u a4 then
                            t1 -= 1
                        end
                        t0 -= a4
                    else
                        t0 &= ~0xfff
                        a4 &= ~0xfff
                        if t0 <u a4 then
                            t1 -= 1
                        end
                        t0 -= a4
                        t0 >>= 12
                        a2 = t1
                        a2 <<= 52
                        t0 |= a2
                        t1 >>>= 12
                    end
                    mem64[stack + frame.lo] = t0
                    a0 = t0
                    a1 = t1
                    a2 = 21
                    invoke sys.i128_fits_signed
                    if r0 == 0 then
                        goto .unsup
                    end
                    t0 = mem64[stack + frame.lo]
                .adr_enc:
                    a0 = t0
                    a0 &= 3                             // immlo
                    t0 >>= 2
                    t0 &= 0x7ffff                       // immhi
                    t1 = mem64[stack + frame.aux]
                    t1 <<= 31
                    a0 <<= 29
                    t1 |= a0
                    movi @a1, 0x10000000
                    t1 |= a1
                    t0 <<= 5
                    t1 |= t0
                    t0 = mem64[o0 + AO_B]
                    t1 |= t0
                    r1 = t1
                    r0 = 1
                    goto .ret
                end
            end

            r0 = 0
            r1 = 0
            goto .ret
        .unsup:
            r0 = -1
            r1 = 0
            goto .ret
        .done:
            r0 = 2
            r1 = 0
        .ret:
        end
        ret
    end

align 4
// enc_mov(arg0=insn) -> ret0=status, ret1=word
// Handles: mov, movz, movn, movk, mvn
enc_mov:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, tmp @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sf: u64, aux: u64, o2: u64, imm: u64), align 16
            insn = a0
            mnem = mem64[insn + AI_MNEM]
            nops = mem64[insn + AI_NOPS]
            o0 = insn
            o0 += AI_OPS
            o1 = o0
            o1 += AO_SIZE
            t0 = o1
            t0 += AO_SIZE
            mem64[stack + frame.o2] = t0

            // ==== 7. MOV / MOVZ / MOVN / MOVK / MVN ====
            a0 = mnem
            addr.near @a1, _k_mov
            invoke sys.streq
            if r0 ~= 0 then
                if nops ~= 2 then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t1 = mem64[o1 + AO_KIND]
                if t1 == AOP_REG then
                    a0 = mem64[o0 + AO_A]
                    invoke is_r64
                    mem64[stack + frame.sf] = r0
                    a0 = mem64[o1 + AO_A]
                    invoke is_r64
                    t0 = mem64[stack + frame.sf]
                    if r0 ~= t0 then
                        goto .unsup
                    end
                    t0 = mem64[o0 + AO_A]
                    t1 = mem64[o1 + AO_A]
                    if t0 == RCLS_SP then
                        goto .mov_sp
                    end
                    if t0 == RCLS_WSP then
                        goto .mov_sp
                    end
                    if t1 == RCLS_SP then
                        goto .mov_sp
                    end
                    if t1 == RCLS_WSP then
                        goto .mov_sp
                    end
                    // orr Rd, ZR, Rm
                    t0 = mem64[stack + frame.sf]
                    t0 <<= 31
                    movi @t1, 0x2a0003e0                // 0x2a000000 | (31<<5)
                    t0 |= t1
                    t1 = mem64[o1 + AO_B]
                    t1 <<= 16
                    t0 |= t1
                    t1 = mem64[o0 + AO_B]
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                .mov_sp:
                    // mov sp/wsp <-> xzr/wzr is invalid
                    if t0 == RCLS_X then
                        a0 = mem64[o0 + AO_B]
                        if a0 == 31 then
                            goto .unsup
                        end
                    else
                        if t0 == RCLS_W then
                            a0 = mem64[o0 + AO_B]
                            if a0 == 31 then
                                goto .unsup
                            end
                        end
                    end
                    if t1 == RCLS_X then
                        a0 = mem64[o1 + AO_B]
                        if a0 == 31 then
                            goto .unsup
                        end
                    else
                        if t1 == RCLS_W then
                            a0 = mem64[o1 + AO_B]
                            if a0 == 31 then
                                goto .unsup
                            end
                        end
                    end
                    // add Rd, Rn, #0
                    t0 = mem64[stack + frame.sf]
                    t0 <<= 31
                    movi @t1, 0x11000000
                    t0 |= t1
                    t1 = mem64[o1 + AO_B]
                    t1 <<= 5
                    t0 |= t1
                    t1 = mem64[o0 + AO_B]
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                if t1 ~= AOP_IMM then
                    goto .unsup
                end
                a0 = mem64[o0 + AO_A]
                invoke is_zr_gp
                if r0 ~= 0 then
                    a0 = mem64[o0 + AO_A]
                    invoke is_r64
                    mem64[stack + frame.sf] = r0
                    a0 = mem64[o1 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    t0 = mem64[stack + frame.sf]
                    if t0 == 0 then
                        if a1 == 0 then
                            t1 = r0
                            t1 >>= 32
                            if t1 ~= 0 then
                                goto .unsup
                            end
                        else
                            t1 = a1
                            t1 += 1
                            if t1 ~= 0 then
                                goto .unsup
                            end
                            t1 = r0
                            t1 >>>= 31
                            t1 += 1
                            if t1 ~= 0 then
                                goto .unsup
                            end
                        end
                    else
                        if a1 ~= 0 then
                            t1 = a1
                            t1 += 1
                            if t1 ~= 0 then
                                goto .unsup
                            end
                        end
                    end
                    a2 = r0                             // val
                    a0 = mem64[stack + frame.sf]
                    a1 = mem64[o0 + AO_B]
                    a3 = mem64[insn + AI_FILE]
                    a4 = mem64[o1 + AO_LINE]
                    invoke enc_mov_imm
                    if r1 == 0 then
                        goto .done
                    end
                    r1 = r0
                    r0 = 1
                    goto .ret
                end
                a0 = mem64[o0 + AO_A]
                invoke is_sp_gp
                if r0 == 0 then
                    goto .unsup
                end
                // mov sp/wsp, #bitmask -> orr sp/wsp, xzr/wzr, #bitmask
                a0 = mem64[o0 + AO_A]
                invoke is_r64
                mem64[stack + frame.sf] = r0
                a0 = mem64[o1 + AO_E]
                invoke expr.eval
                if a3 == 0 then
                    goto .done
                end
                t0 = mem64[stack + frame.sf]
                if t0 == 0 then
                    if a1 == 0 then
                        t1 = r0
                        t1 >>= 32
                        if t1 ~= 0 then
                            goto .unsup
                        end
                    else
                        t1 = a1
                        t1 += 1
                        if t1 ~= 0 then
                            goto .unsup
                        end
                        t1 = r0
                        t1 >>>= 31
                        t1 += 1
                        if t1 ~= 0 then
                            goto .unsup
                        end
                    end
                else
                    if a1 ~= 0 then
                        t1 = a1
                        t1 += 1
                        if t1 ~= 0 then
                            goto .unsup
                        end
                    end
                end
                a0 := r0
                if t0 == 0 then
                    a1 = 32
                else
                    a1 = 64
                end
                invoke encode_bitmask
                if r0 == 0 then
                    goto .unsup
                end
                t0 = mem64[stack + frame.sf]
                t0 <<= 31
                movi @t1, 0x320003ff                    // 0x32000000 | (31<<5) | 31
                t0 |= t1
                a1 <<= 22
                t0 |= a1
                a2 <<= 16
                t0 |= a2
                a3 <<= 10
                t0 |= a3
                r1 = t0
                r0 = 1
                goto .ret
            end

            // movz / movn / movk
            a0 = mnem
            addr.near @a1, _k_movn
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                goto .mw_go
            end
            a0 = mnem
            addr.near @a1, _k_movz
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 2
                goto .mw_go
            end
            a0 = mnem
            addr.near @a1, _k_movk
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 3
            .mw_go:
                mem64[stack + frame.aux] = t0
                if nops <s 2 then
                    goto .unsup
                end
                if nops >s 3 then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                a0 = mem64[o0 + AO_A]
                invoke is_zr_gp
                if r0 == 0 then
                    goto .unsup
                end
                t0 = mem64[o1 + AO_KIND]
                if t0 ~= AOP_IMM then
                    goto .unsup
                end
                a0 = mem64[o0 + AO_A]
                invoke is_r64
                mem64[stack + frame.sf] = r0
                a0 = mem64[o1 + AO_E]
                invoke expr.eval
                if a3 == 0 then
                    goto .done
                end
                if r0 <s 0 then
                    goto .unsup
                end
                t1 = 0xffff
                if r0 >s t1 then
                    goto .unsup
                end
                mem64[stack + frame.imm] = r0
                t1 = 0                                  // hw = 0
                if nops == 3 then
                    t0 = mem64[stack + frame.o2]
                    a0 = mem64[t0 + AO_KIND]
                    if a0 ~= AOP_MOD then
                        goto .unsup
                    end
                    a0 = mem64[t0 + AO_A]
                    if a0 ~= AMOD_LSL then
                        goto .unsup
                    end
                    a0 = mem64[t0 + AO_B]
                    if a0 == 0 then
                        goto .unsup
                    end
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    t0 = r0
                    t0 &= 15
                    if t0 ~= 0 then
                        goto .unsup
                    end
                    if r0 <s 0 then
                        goto .unsup
                    end
                    t0 = mem64[stack + frame.sf]
                    if t0 == 0 then
                        a1 = 16
                    else
                        a1 = 48
                    end
                    if r0 >s a1 then
                        goto .unsup
                    end
                    t1 = r0
                    t1 >>= 4
                end
                t0 = mem64[stack + frame.sf]
                t0 <<= 31
                a0 = mem64[stack + frame.aux]
                a0 <<= 29
                t0 |= a0
                movi @a0, 0x12800000
                t0 |= a0
                t1 <<= 21
                t0 |= t1
                a0 = mem64[stack + frame.imm]
                a0 &= 0xffff
                a0 <<= 5
                t0 |= a0
                a0 = mem64[o0 + AO_B]
                t0 |= a0
                r1 = t0
                r0 = 1
                goto .ret
            end

            // mvn Rd, Rm {, shift}
            a0 = mnem
            addr.near @a1, _k_mvn
            invoke sys.streq
            if r0 ~= 0 then
                if nops <s 2 then
                    goto .unsup
                end
                if nops >s 3 then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t0 = mem64[o1 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_A]
                t1 = mem64[o1 + AO_A]
                if t0 ~= t1 then
                    goto .unsup
                end
                a0 = t0
                invoke is_zr_gp
                if r0 == 0 then
                    goto .unsup
                end
                a0 = mem64[o0 + AO_A]
                invoke is_r64
                mem64[stack + frame.sf] = r0
                t0 = 0
                mem64[stack + frame.aux] = t0           // sh = 0
                t1 = 0                                  // amt = 0
                if nops == 3 then
                    t0 = mem64[stack + frame.o2]
                    a0 = mem64[t0 + AO_KIND]
                    if a0 ~= AOP_MOD then
                        goto .unsup
                    end
                    a0 = mem64[t0 + AO_A]
                    invoke mod_to_shift
                    if r0 <s 0 then
                        goto .unsup
                    end
                    mem64[stack + frame.aux] = r0
                    t0 = mem64[stack + frame.o2]
                    a0 = mem64[t0 + AO_B]
                    if a0 == 0 then
                        goto .unsup
                    end
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    t1 = r0
                    a0 = mem64[stack + frame.sf]
                    if a0 == 0 then
                        a1 = 32
                    else
                        a1 = 64
                    end
                    if t1 <s 0 then
                        goto .unsup
                    end
                    if t1 >=s a1 then
                        goto .unsup
                    end
                end
                t0 = mem64[stack + frame.sf]
                t0 <<= 31
                movi @a0, 0x2a2003e0                    // 0x2a200000 | (31<<5)
                t0 |= a0
                a0 = mem64[stack + frame.aux]
                a0 <<= 22
                t0 |= a0
                a0 = mem64[o1 + AO_B]
                a0 <<= 16
                t0 |= a0
                t1 <<= 10
                t0 |= t1
                a0 = mem64[o0 + AO_B]
                t0 |= a0
                r1 = t0
                r0 = 1
                goto .ret
            end

            r0 = 0
            r1 = 0
            goto .ret
        .unsup:
            r0 = -1
            r1 = 0
            goto .ret
        .done:
            r0 = 2
            r1 = 0
        .ret:
        end
        ret
    end

align 4
// enc_addsub_logic(arg0=insn) -> ret0=status, ret1=word
// Handles: add/adds/sub/subs/cmp/cmn/neg/negs/ngc/ngcs/adc/adcs/sbc/sbcs, logical (and/bic/orr/orn/eor/eon/ands/bics/tst)
enc_addsub_logic:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, tmp @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(o2: u64, o3: u64, sf: u64, aux: u64, aux2: u64, sh: u64, rd_op: u64, rn_op: u64, src2_op: u64, mod_op: u64, rd_num: u64, rn_num: u64), align 16
            insn = a0
            mnem = mem64[insn + AI_MNEM]
            nops = mem64[insn + AI_NOPS]
            o0 = insn
            o0 += AI_OPS
            o1 = o0
            o1 += AO_SIZE
            t0 = o1
            t0 += AO_SIZE
            mem64[stack + frame.o2] = t0
            t0 += AO_SIZE
            mem64[stack + frame.o3] = t0

            // ==== 8. ADD/ADDS/SUB/SUBS/CMP/CMN ====
            a0 = mnem
            addr.near @a1, _k_add
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 0
                a2 = 0
                a3 = 0
                goto .do_as_call
            end
            a0 = mnem
            addr.near @a1, _k_adds
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 0
                a2 = 1
                a3 = 0
                goto .do_as_call
            end
            a0 = mnem
            addr.near @a1, _k_sub
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 1
                a2 = 0
                a3 = 0
                goto .do_as_call
            end
            a0 = mnem
            addr.near @a1, _k_subs
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 1
                a2 = 1
                a3 = 0
                goto .do_as_call
            end
            a0 = mnem
            addr.near @a1, _k_cmp
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 1
                a2 = 1
                a3 = 1
                goto .do_as_call
            end
            a0 = mnem
            addr.near @a1, _k_cmn
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 0
                a2 = 1
                a3 = 1
            .do_as_call:
                t0 = mem64[state + kyogre.ST_ERR_COUNT]
                mem64[stack + frame.aux] = t0
                a0 = insn
                invoke enc_add_sub
                if r1 ~= 0 then
                    r1 = r0
                    r0 = 1
                    goto .ret
                end
                t0 = mem64[state + kyogre.ST_ERR_COUNT]
                t1 = mem64[stack + frame.aux]
                if t0 == t1 then
                    goto .unsup         // never silently drop malformed add/sub/cmp!
                end
                goto .done
            end

            // neg / negs
            a0 = mnem
            addr.near @a1, _k_neg
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                goto .neg_go
            end
            a0 = mnem
            addr.near @a1, _k_negs
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 1
            .neg_go:
                mem64[stack + frame.aux] = t0
                if nops <s 2 then
                    goto .unsup
                end
                if nops >s 3 then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t0 = mem64[o1 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_A]
                t1 = mem64[o1 + AO_A]
                if t0 ~= t1 then
                    goto .unsup
                end
                a0 = t0
                invoke is_zr_gp
                if r0 == 0 then
                    goto .unsup
                end
                a0 = mem64[o0 + AO_A]
                invoke is_r64
                mem64[stack + frame.sf] = r0
                t0 = 0
                mem64[stack + frame.sh] = t0
                t1 = 0                  // shift amt
                if nops == 3 then
                    t0 = mem64[stack + frame.o2]
                    a0 = mem64[t0 + AO_KIND]
                    if a0 ~= AOP_MOD then
                        goto .unsup
                    end
                    a0 = mem64[t0 + AO_A]
                    invoke mod_to_shift
                    if r0 <s 0 then
                        goto .unsup
                    end
                    if r0 >s 2 then
                        goto .unsup
                    end // ror not valid on neg/negs
                    mem64[stack + frame.sh] = r0
                    t0 = mem64[stack + frame.o2]
                    a0 = mem64[t0 + AO_B]
                    if a0 == 0 then
                        goto .unsup
                    end
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    t1 = r0
                    a0 = mem64[stack + frame.sf]
                    if a0 == 0 then
                        a1 = 32
                    else
                        a1 = 64
                    end
                    if t1 <s 0 then
                        goto .unsup
                    end
                    if t1 >=s a1 then
                        goto .unsup
                    end
                end
                t0 = mem64[stack + frame.sf]
                t0 <<= 31
                movi @a0, 0x4b0003e0    // 0x4b000000 | (31<<5)
                t0 |= a0
                a0 = mem64[stack + frame.aux]
                a0 <<= 29
                t0 |= a0
                a0 = mem64[stack + frame.sh]
                a0 <<= 22
                t0 |= a0
                a0 = mem64[o1 + AO_B]
                a0 <<= 16
                t0 |= a0
                t1 <<= 10
                t0 |= t1
                a0 = mem64[o0 + AO_B]
                t0 |= a0
                r1 = t0
                r0 = 1
                goto .ret
            end

            // ngc / ngcs (2-op alias of sbc/sbcs with Rn=xzr/wzr)
            if nops == 2 then
                a0 = mnem
                addr.near @a1, _k_ngc
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    goto .ngc_go
                end
                a0 = mnem
                addr.near @a1, _k_ngcs
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                .ngc_go:
                    mem64[stack + frame.aux] = t0
                    t0 = mem64[o0 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o0 + AO_A]
                    t1 = mem64[o1 + AO_A]
                    if t0 ~= t1 then
                        goto .unsup
                    end
                    if t0 ~= RCLS_X then
                        if t0 ~= RCLS_W then
                            goto .unsup
                        end
                    end
                    a0 = t0
                    invoke is_r64
                    t0 = r0
                    t0 <<= 31
                    movi @a0, 0x5a0003e0    // 0x5a000000 | (31<<5)
                    t0 |= a0
                    a0 = mem64[stack + frame.aux]
                    a0 <<= 29
                    t0 |= a0
                    a0 = mem64[o1 + AO_B]
                    a0 <<= 16
                    t0 |= a0
                    a0 = mem64[o0 + AO_B]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
            end

            // adc/adcs/sbc/sbcs
            if nops == 3 then
                a0 = mnem
                addr.near @a1, _k_adc
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    t1 = 0
                    goto .adc_go
                end
                a0 = mnem
                addr.near @a1, _k_adcs
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    t1 = 1
                    goto .adc_go
                end
                a0 = mnem
                addr.near @a1, _k_sbc
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                    t1 = 0
                    goto .adc_go
                end
                a0 = mnem
                addr.near @a1, _k_sbcs
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                    t1 = 1
                .adc_go:
                    mem64[stack + frame.aux] = t0
                    mem64[stack + frame.aux2] = t1
                    t0 = mem64[o0 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t1 = mem64[stack + frame.o2]
                    t0 = mem64[t1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o0 + AO_A]
                    a0 = mem64[o1 + AO_A]
                    if t0 ~= a0 then
                        goto .unsup
                    end
                    a0 = mem64[t1 + AO_A]
                    if t0 ~= a0 then
                        goto .unsup
                    end
                    a0 = t0
                    invoke is_zr_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[o0 + AO_A]
                    invoke is_r64
                    t0 = r0
                    t0 <<= 31
                    a0 = mem64[stack + frame.aux]
                    a0 <<= 30
                    t0 |= a0
                    a0 = mem64[stack + frame.aux2]
                    a0 <<= 29
                    t0 |= a0
                    movi @a0, 0x1a000000
                    t0 |= a0
                    t1 = mem64[stack + frame.o2]
                    a0 = mem64[t1 + AO_B]
                    a0 <<= 16
                    t0 |= a0
                    a0 = mem64[o1 + AO_B]
                    a0 <<= 5
                    t0 |= a0
                    a0 = mem64[o0 + AO_B]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
            end

            // ==== 9. Logical: and/bic/orr/orn/eor/eon/ands/bics/tst ====
            addr.near @t0, _log_tbl
            mem64[stack + frame.aux] = t0
            a1 = mem64[t0]
            while a1 ~= 0 do
                a0 = mnem
                invoke sys.streq
                if r0 ~= 0 then
                    goto .lfound
                end
                t0 = mem64[stack + frame.aux]
                t0 += 24
                mem64[stack + frame.aux] = t0
                a1 = mem64[t0]
            end
            r0 = 0
            r1 = 0
            goto .ret

        .lfound:
            // [tbl+8]=opc (0..3), [tbl+16]=flags (bit0=inv, bit1=tst)
            t0 = mem64[stack + frame.aux]
            t1 = mem64[t0 + 8]          // opc
            a0 = mem64[t0 + 16]         // lflags
            mem64[stack + frame.aux2] = t1
            mem64[stack + frame.aux] = a0
            a1 = a0
            a1 &= 2
            if a1 ~= 0 then
                // tst
                if nops <s 2 then
                    goto .unsup
                end
                if nops >s 3 then
                    goto .unsup
                end
                t0 = 0
                mem64[stack + frame.rd_op] = t0
                mem64[stack + frame.rn_op] = o0
                mem64[stack + frame.src2_op] = o1
                if nops == 3 then
                    t0 = mem64[stack + frame.o2]
                end
                mem64[stack + frame.mod_op] = t0
            else
                if nops <s 3 then
                    goto .unsup
                end
                if nops >s 4 then
                    goto .unsup
                end
                mem64[stack + frame.rd_op] = o0
                mem64[stack + frame.rn_op] = o1
                t0 = mem64[stack + frame.o2]
                mem64[stack + frame.src2_op] = t0
                t0 = 0
                if nops == 4 then
                    t0 = mem64[stack + frame.o3]
                end
                mem64[stack + frame.mod_op] = t0
            end

            t0 = mem64[stack + frame.rn_op]
            t1 = mem64[t0 + AO_KIND]
            if t1 ~= AOP_REG then
                goto .unsup
            end
            t0 = mem64[stack + frame.rd_op]
            if t0 ~= 0 then
                t1 = mem64[t0 + AO_KIND]
                if t1 ~= AOP_REG then
                    goto .unsup
                end
            end
            t0 = mem64[stack + frame.mod_op]
            if t0 ~= 0 then
                t1 = mem64[t0 + AO_KIND]
                if t1 ~= AOP_MOD then
                    goto .unsup
                end
            end
            // Rn must be X or W (never SP/WSP)
            t0 = mem64[stack + frame.rn_op]
            t1 = mem64[t0 + AO_A]
            if t1 ~= RCLS_X then
                if t1 ~= RCLS_W then
                    goto .unsup
                end
            end
            a0 = t1
            invoke is_r64
            mem64[stack + frame.sf] = r0
            t1 = 31
            mem64[stack + frame.rd_num] = t1
            t0 = mem64[stack + frame.rd_op]
            if t0 ~= 0 then
                a0 = mem64[t0 + AO_A]
                invoke is_r64
                t1 = mem64[stack + frame.sf]
                if r0 ~= t1 then
                    goto .unsup
                end
                t0 = mem64[stack + frame.rd_op]
                t1 = mem64[t0 + AO_B]
                mem64[stack + frame.rd_num] = t1
            end
            t0 = mem64[stack + frame.rn_op]
            t1 = mem64[t0 + AO_B]
            mem64[stack + frame.rn_num] = t1

            t0 = mem64[stack + frame.src2_op]
            t1 = mem64[t0 + AO_KIND]
            if t1 == AOP_IMM then
                goto .log_imm_chk
            end
            if t1 ~= AOP_REG then
                goto .unsup
            end

            // Shifted register: Rd (if present) and Rm must be X/W (never SP/WSP) and match sf
            t0 = mem64[stack + frame.rd_op]
            if t0 ~= 0 then
                t1 = mem64[t0 + AO_A]
                if t1 ~= RCLS_X then
                    if t1 ~= RCLS_W then
                        goto .unsup
                    end
                end
            end
            t0 = mem64[stack + frame.src2_op]
            t1 = mem64[t0 + AO_A]
            if t1 ~= RCLS_X then
                if t1 ~= RCLS_W then
                    goto .unsup
                end
            end
            a0 = t1
            invoke is_r64
            t1 = mem64[stack + frame.sf]
            if r0 ~= t1 then
                goto .unsup
            end

            t0 = 0
            mem64[stack + frame.sh] = t0
            t1 = 0                      // amt
            a2 = mem64[stack + frame.mod_op]
            if a2 ~= 0 then
                a0 = mem64[a2 + AO_A]
                invoke mod_to_shift
                if r0 <s 0 then
                    goto .unsup
                end
                mem64[stack + frame.sh] = r0
                a2 = mem64[stack + frame.mod_op]
                a0 = mem64[a2 + AO_B]
                if a0 == 0 then
                    goto .unsup
                end
                invoke expr.eval
                if a3 == 0 then
                    goto .done
                end
                t1 = r0
                a0 = mem64[stack + frame.sf]
                if a0 == 0 then
                    a1 = 32
                else
                    a1 = 64
                end
                if t1 <s 0 then
                    goto .unsup
                end
                if t1 >=s a1 then
                    goto .unsup
                end
            end
            t0 = mem64[stack + frame.sf]
            t0 <<= 31
            a0 = mem64[stack + frame.aux2]
            a0 <<= 29
            t0 |= a0
            movi @a0, 0x0a000000
            t0 |= a0
            a0 = mem64[stack + frame.sh]
            a0 <<= 22
            t0 |= a0
            a0 = mem64[stack + frame.aux]
            a0 &= 1
            a0 <<= 21
            t0 |= a0
            a1 = mem64[stack + frame.src2_op]
            a0 = mem64[a1 + AO_B]
            a0 <<= 16
            t0 |= a0
            t1 <<= 10
            t0 |= t1
            a0 = mem64[stack + frame.rn_num]
            a0 <<= 5
            t0 |= a0
            a0 = mem64[stack + frame.rd_num]
            t0 |= a0
            r1 = t0
            r0 = 1
            goto .ret

        .log_imm_chk:
            // No shift modifier allowed on logical immediate
            t0 = mem64[stack + frame.mod_op]
            if t0 ~= 0 then
                goto .unsup
            end
            // Logical immediate: if ands (opc==3), Rd cannot be SP/WSP;
            // if and/orr/eor (opc!=3), Rd=31 must be SP/WSP, never XZR/WZR!
            t0 = mem64[stack + frame.rd_op]
            if t0 ~= 0 then
                t1 = mem64[stack + frame.aux2]
                if t1 == 3 then
                    a0 = mem64[t0 + AO_A]
                    if a0 == RCLS_SP then
                        goto .unsup
                    end
                    if a0 == RCLS_WSP then
                        goto .unsup
                    end
                else
                    a0 = mem64[stack + frame.rd_num]
                    if a0 == 31 then
                        a0 = mem64[t0 + AO_A]
                        if a0 ~= RCLS_SP then
                            if a0 ~= RCLS_WSP then
                                goto .unsup
                            end
                        end
                    end
                end
            end
            t0 = mem64[stack + frame.aux]
            t0 &= 1
            if t0 ~= 0 then
                // Allow bic (opc=0) and bics (opc=3) with inverted bitmask immediate
                t1 = mem64[stack + frame.aux2]
                if t1 ~= 0 then
                    if t1 ~= 3 then
                        goto .unsup
                    end
                end
            end
            t0 = mem64[stack + frame.src2_op]
            a0 = mem64[t0 + AO_E]
            invoke expr.eval
            if a3 == 0 then
                goto .done
            end
            // Check 32-bit / 64-bit immediate width fit
            t0 = mem64[stack + frame.sf]
            if t0 == 0 then
                if a1 == 0 then
                    t1 = r0
                    t1 >>= 32
                    if t1 ~= 0 then
                        goto .unsup
                    end
                else
                    t1 = a1
                    t1 += 1
                    if t1 ~= 0 then
                        goto .unsup
                    end
                    t1 = r0
                    t1 >>>= 31
                    t1 += 1
                    if t1 ~= 0 then
                        goto .unsup
                    end
                end
            else
                if a1 ~= 0 then
                    t1 = a1
                    t1 += 1
                    if t1 ~= 0 then
                        goto .unsup
                    end
                end
            end
            t1 = mem64[stack + frame.aux]
            t1 &= 1
            if t1 ~= 0 then
                r0 = ~r0
            end
            a0 := r0
            if t0 == 0 then
                a1 = 32
            else
                a1 = 64
            end
            invoke encode_bitmask
            if r0 == 0 then
                goto .unsup
            end
            t0 = mem64[stack + frame.sf]
            t0 <<= 31
            a0 = mem64[stack + frame.aux2]
            a0 <<= 29
            t0 |= a0
            movi @a0, 0x12000000
            t0 |= a0
            a1 <<= 22
            t0 |= a1
            a2 <<= 16
            t0 |= a2
            a3 <<= 10
            t0 |= a3
            a0 = mem64[stack + frame.rn_num]
            a0 <<= 5
            t0 |= a0
            a0 = mem64[stack + frame.rd_num]
            t0 |= a0
            r1 = t0
            r0 = 1
            goto .ret

        .unsup:
            r0 = -1
            r1 = 0
            goto .ret
        .done:
            r0 = 2
            r1 = 0
        .ret:
        end
        ret
    end

align 4
// enc_shift_dp(arg0=insn) -> ret0=status, ret1=word
// Handles: shifts (lsl/lsr/asr/ror/lslv/lsrv/asrv/rorv), div/mul/mneg/mulh/mull/madd/msub/maddl,
//          crc32, pacga, bfc, rmif, extr, 1-src (rbit/rev*/clz/cls/sxt*/uxt*/pauth2), bitfield
enc_shift_dp:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, tmp @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(o2: u64, o3: u64, sf: u64, aux: u64, aux2: u64, val1: u64), align 16
            insn = a0
            mnem = mem64[insn + AI_MNEM]
            nops = mem64[insn + AI_NOPS]
            o0 = insn
            o0 += AI_OPS
            o1 = o0
            o1 += AO_SIZE
            t0 = o1
            t0 += AO_SIZE
            mem64[stack + frame.o2] = t0
            t0 += AO_SIZE
            mem64[stack + frame.o3] = t0

            // ==== 10. 3-operand shifts & div/mul/crc/pacga/bfc/rmif ====
            if nops == 3 then
                a0 = mnem
                addr.near @a1, _k_lsl
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                        goto .sh_go
                    end
                a0 = mnem
                addr.near @a1, _k_lsr
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                        goto .sh_go
                    end
                a0 = mnem
                addr.near @a1, _k_asr
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 2
                        goto .sh_go
                    end
                a0 = mnem
                addr.near @a1, _k_ror
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 3
                        goto .sh_go
                    end
                a0 = mnem
                addr.near @a1, _k_lslv
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                        goto .shv_go
                    end
                a0 = mnem
                addr.near @a1, _k_lsrv
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                        goto .shv_go
                    end
                a0 = mnem
                addr.near @a1, _k_asrv
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 2
                        goto .shv_go
                    end
                a0 = mnem
                addr.near @a1, _k_rorv
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 3
                .shv_go:
                    mem64[stack + frame.aux] = t0
                    t1 = mem64[stack + frame.o2]
                    a0 = mem64[t1 + AO_KIND]
                    if a0 ~= AOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[o0 + AO_A]
                    invoke is_r64
                    mem64[stack + frame.sf] = r0
                    goto .sh_reg
                end
                goto .chk_divmul

            .sh_go:
                mem64[stack + frame.aux] = t0
                t0 = mem64[o0 + AO_A]
                t1 = mem64[o1 + AO_A]
                if t0 ~= t1 then
                    goto .unsup
                end
                if t0 ~= RCLS_X then
                    if t0 ~= RCLS_W then
                        goto .unsup
                    end
                end
                a0 = t0
                invoke is_r64
                mem64[stack + frame.sf] = r0
                t0 = mem64[stack + frame.o2]
                t1 = mem64[t0 + AO_KIND]
                if t1 == AOP_REG then
                    goto .sh_reg
                end
                if t1 ~= AOP_IMM then
                    goto .unsup
                end
                a0 = mem64[t0 + AO_E]
                invoke expr.eval
                if a3 == 0 then
                    goto .done
                end
                t0 = r0                 // sh
                a0 = mem64[stack + frame.sf]
                if a0 == 0 then
                    a1 = 32
                else
                    a1 = 64
                end
                if t0 <s 0 then
                    goto .unsup
                end
                if t0 >=s a1 then
                    goto .unsup
                end
                a2 = mem64[stack + frame.aux]
                if a2 == 3 then
                    // ror imm -> extr
                    t1 = a0
                    t1 <<= 31
                    movi @a3, 0x13800000
                    t1 |= a3
                    a0 <<= 22
                    t1 |= a0
                    a3 = mem64[o1 + AO_B]
                    a4 = a3
                    a4 <<= 16
                    t1 |= a4
                    t0 <<= 10
                    t1 |= t0
                    a3 <<= 5
                    t1 |= a3
                    a3 = mem64[o0 + AO_B]
                    t1 |= a3
                    r1 = t1
                    r0 = 1
                    goto .ret
                end
                if a2 == 0 then
                    // lsl imm: opc=2, imms=w-1-sh, immr=(w-sh)%w
                    a3 = 2
                    t1 = a1
                    t1 -= 1
                    t1 -= t0            // imms
                    a4 = a1
                    a4 -= t0
                    if a4 == a1 then
                        a4 = 0
                    end
                    t0 = a4             // immr
                else
                    // lsr (opc=2) / asr (opc=0): immr=sh, imms=w-1
                    if a2 == 2 then
                        a3 = 0
                    else
                        a3 = 2
                    end
                    t1 = a1
                    t1 -= 1             // imms
                end
                a4 = a0
                a4 <<= 31
                a3 <<= 29
                a4 |= a3
                movi @a2, 0x13000000
                a4 |= a2
                a0 <<= 22
                a4 |= a0
                t0 <<= 16
                a4 |= t0
                t1 <<= 10
                a4 |= t1
                a0 = mem64[o1 + AO_B]
                a0 <<= 5
                a4 |= a0
                a0 = mem64[o0 + AO_B]
                a4 |= a0
                r1 = a4
                r0 = 1
                goto .ret

            .sh_reg:
                t0 = mem64[stack + frame.aux]
                t0 += 8                 // 8=lslv, 9=lsrv, 10=asrv, 11=rorv
                mem64[stack + frame.aux] = t0
                goto .dp2_em

            .chk_divmul:
                a0 = mnem
                addr.near @a1, _k_udiv
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 2
                    goto .dp2_prep
                end
                a0 = mnem
                addr.near @a1, _k_sdiv
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 3
                .dp2_prep:
                    mem64[stack + frame.aux] = t0
                    a0 = mem64[o0 + AO_A]
                    invoke is_r64
                    mem64[stack + frame.sf] = r0
                .dp2_em:
                    t0 = mem64[o0 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t1 = mem64[stack + frame.o2]
                    t0 = mem64[t1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o0 + AO_A]
                    a0 = mem64[o1 + AO_A]
                    if t0 ~= a0 then
                        goto .unsup
                    end
                    a0 = mem64[t1 + AO_A]
                    if t0 ~= a0 then
                        goto .unsup
                    end
                    a0 = t0
                    invoke is_zr_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    t0 = mem64[stack + frame.sf]
                    t0 <<= 31
                    movi @a0, 0x1ac00000
                    t0 |= a0
                    t1 = mem64[stack + frame.o2]
                    a0 = mem64[t1 + AO_B]
                    a0 <<= 16
                    t0 |= a0
                    a0 = mem64[stack + frame.aux]
                    a0 <<= 10
                    t0 |= a0
                    a0 = mem64[o1 + AO_B]
                    a0 <<= 5
                    t0 |= a0
                    a0 = mem64[o0 + AO_B]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                a0 = mnem
                addr.near @a1, _k_mul
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    goto .mul_em
                end
                a0 = mnem
                addr.near @a1, _k_mneg
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                .mul_em:
                    mem64[stack + frame.aux] = t0
                    t0 = mem64[o0 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t1 = mem64[stack + frame.o2]
                    t0 = mem64[t1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o0 + AO_A]
                    a0 = mem64[o1 + AO_A]
                    if t0 ~= a0 then
                        goto .unsup
                    end
                    a0 = mem64[t1 + AO_A]
                    if t0 ~= a0 then
                        goto .unsup
                    end
                    a0 = t0
                    invoke is_zr_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[o0 + AO_A]
                    invoke is_r64
                    t0 = r0
                    t0 <<= 31
                    movi @a0, 0x1b007c00    // 0x1b000000 | (31<<10)
                    t0 |= a0
                    t1 = mem64[stack + frame.o2]
                    a0 = mem64[t1 + AO_B]
                    a0 <<= 16
                    t0 |= a0
                    a0 = mem64[stack + frame.aux]
                    a0 <<= 15
                    t0 |= a0
                    a0 = mem64[o1 + AO_B]
                    a0 <<= 5
                    t0 |= a0
                    a0 = mem64[o0 + AO_B]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                a0 = mnem
                addr.near @a1, _k_umulh
                invoke sys.streq
                if r0 ~= 0 then
                    movi @t0, 0x9bc07c00
                    goto .mulh_em
                end
                a0 = mnem
                addr.near @a1, _k_smulh
                invoke sys.streq
                if r0 ~= 0 then
                    movi @t0, 0x9b407c00
                .mulh_em:
                    a0 = mem64[o0 + AO_KIND]
                    if a0 ~= AOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[o1 + AO_KIND]
                    if a0 ~= AOP_REG then
                        goto .unsup
                    end
                    t1 = mem64[stack + frame.o2]
                    a0 = mem64[t1 + AO_KIND]
                    if a0 ~= AOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[o0 + AO_A]
                    if a0 ~= RCLS_X then
                        goto .unsup
                    end
                    a0 = mem64[o1 + AO_A]
                    if a0 ~= RCLS_X then
                        goto .unsup
                    end
                    a0 = mem64[t1 + AO_A]
                    if a0 ~= RCLS_X then
                        goto .unsup
                    end
                    a0 = mem64[t1 + AO_B]
                    a0 <<= 16
                    t0 |= a0
                    a0 = mem64[o1 + AO_B]
                    a0 <<= 5
                    t0 |= a0
                    a0 = mem64[o0 + AO_B]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                a0 = mnem
                addr.near @a1, _k_smull
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    t1 = 0
                    goto .mull_em
                end
                a0 = mnem
                addr.near @a1, _k_umull
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                    t1 = 0
                    goto .mull_em
                end
                a0 = mnem
                addr.near @a1, _k_smnegl
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    t1 = 1
                    goto .mull_em
                end
                a0 = mnem
                addr.near @a1, _k_umnegl
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                    t1 = 1
                .mull_em:
                    a0 = mem64[o0 + AO_A]
                    if a0 ~= RCLS_X then
                        goto .unsup
                    end
                    a0 = mem64[o1 + AO_A]
                    if a0 ~= RCLS_W then
                        goto .unsup
                    end
                    a2 = mem64[stack + frame.o2]
                    a0 = mem64[a2 + AO_A]
                    if a0 ~= RCLS_W then
                        goto .unsup
                    end
                    movi @a0, 0x9b207c00    // 0x9b200000 | (31<<10)
                    t0 <<= 23
                    a0 |= t0
                    t1 <<= 15
                    a0 |= t1
                    a1 = mem64[a2 + AO_B]
                    a1 <<= 16
                    a0 |= a1
                    a1 = mem64[o1 + AO_B]
                    a1 <<= 5
                    a0 |= a1
                    a1 = mem64[o0 + AO_B]
                    a0 |= a1
                    r1 = a0
                    r0 = 1
                    goto .ret
                end
                a0 = mnem
                addr.near @a1, _k_bfc
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[o0 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_KIND]
                    if t0 ~= AOP_IMM then
                        goto .unsup
                    end
                    t1 = mem64[stack + frame.o2]
                    t0 = mem64[t1 + AO_KIND]
                    if t0 ~= AOP_IMM then
                        goto .unsup
                    end
                    t0 = mem64[o0 + AO_A]
                    if t0 ~= RCLS_X then
                        if t0 ~= RCLS_W then
                            goto .unsup
                        end
                    end
                    a0 = t0
                    invoke is_r64
                    mem64[stack + frame.sf] = r0
                    a0 = mem64[o1 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    mem64[stack + frame.val1] = r0      // lsb
                    t1 = mem64[stack + frame.o2]
                    a0 = mem64[t1 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    t0 = mem64[stack + frame.val1]      // lsb
                    t1 = r0                             // width
                    a0 = mem64[stack + frame.sf]
                    if a0 == 0 then
                        a1 = 32
                    else
                        a1 = 64
                    end
                    if t0 <s 0 then
                        goto .unsup
                    end
                    if t1 <s 1 then
                        goto .unsup
                    end
                    a2 = t0
                    a2 += t1
                    if a2 >s a1 then
                        goto .unsup
                    end
                    a2 = a1
                    a2 -= t0
                    if a2 == a1 then
                        a2 = 0
                    end
                    t1 -= 1
                    a3 = a0
                    a3 <<= 31
                    movi @a4, 0x330003e0                // 0x33000000 | (31<<5)
                    a3 |= a4
                    a0 <<= 22
                    a3 |= a0
                    a2 <<= 16
                    a3 |= a2
                    t1 <<= 10
                    a3 |= t1
                    a0 = mem64[o0 + AO_B]
                    a3 |= a0
                    r1 = a3
                    r0 = 1
                    goto .ret
                end
                a0 = mnem
                addr.near @a1, _k_rmif
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[o0 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o0 + AO_A]
                    if t0 ~= RCLS_X then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_KIND]
                    if t0 ~= AOP_IMM then
                        goto .unsup
                    end
                    t1 = mem64[stack + frame.o2]
                    t0 = mem64[t1 + AO_KIND]
                    if t0 ~= AOP_IMM then
                        goto .unsup
                    end
                    a0 = mem64[o1 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    if r0 <s 0 then
                        goto .unsup
                    end
                    if r0 >s 63 then
                        goto .unsup
                    end
                    mem64[stack + frame.val1] = r0
                    t1 = mem64[stack + frame.o2]
                    a0 = mem64[t1 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    if r0 <s 0 then
                        goto .unsup
                    end
                    if r0 >s 15 then
                        goto .unsup
                    end
                    movi @t0, 0xba000400
                    t1 = mem64[stack + frame.val1]
                    t1 <<= 15
                    t0 |= t1
                    t1 = mem64[o0 + AO_B]
                    t1 <<= 5
                    t0 |= t1
                    t0 |= r0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                a0 = mnem
                addr.near @a1, _k_pacga
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[o0 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t1 = mem64[stack + frame.o2]
                    t0 = mem64[t1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o0 + AO_A]
                    if t0 ~= RCLS_X then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_A]
                    if t0 ~= RCLS_X then
                        goto .unsup
                    end
                    t0 = mem64[t1 + AO_A]
                    if t0 ~= RCLS_SP then
                        if t0 ~= RCLS_X then
                            goto .unsup
                        end
                        t0 = mem64[t1 + AO_B]
                        if t0 == 31 then
                            goto .unsup
                        end
                    end
                    movi @t0, 0x9ac03000
                    a0 = mem64[t1 + AO_B]
                    a0 <<= 16
                    t0 |= a0
                    a0 = mem64[o1 + AO_B]
                    a0 <<= 5
                    t0 |= a0
                    a0 = mem64[o0 + AO_B]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                // crc32[c]{b,h,w,x}
                addr.near @t0, _crc_tbl
                mem64[stack + frame.aux] = t0
                a1 = mem64[t0]
                while a1 ~= 0 do
                    a0 = mnem
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = mem64[o0 + AO_KIND]
                        if t0 ~= AOP_REG then
                            goto .unsup
                        end
                        t0 = mem64[o1 + AO_KIND]
                        if t0 ~= AOP_REG then
                            goto .unsup
                        end
                        t1 = mem64[stack + frame.o2]
                        t0 = mem64[t1 + AO_KIND]
                        if t0 ~= AOP_REG then
                            goto .unsup
                        end
                        t0 = mem64[o0 + AO_A]
                        if t0 ~= RCLS_W then
                            goto .unsup
                        end
                        t0 = mem64[o1 + AO_A]
                        if t0 ~= RCLS_W then
                            goto .unsup
                        end
                        a0 = mem64[stack + frame.aux]
                        t0 = mem64[a0 + 8]      // base_word
                        a1 = t0
                        a1 >>= 31
                        a1 &= 1
                        a2 = mem64[t1 + AO_A]
                        if a1 == 0 then
                            if a2 ~= RCLS_W then
                                goto .unsup
                            end
                        else
                            if a2 ~= RCLS_X then
                                goto .unsup
                            end
                        end
                        a0 = mem64[t1 + AO_B]
                        a0 <<= 16
                        t0 |= a0
                        a0 = mem64[o1 + AO_B]
                        a0 <<= 5
                        t0 |= a0
                        a0 = mem64[o0 + AO_B]
                        t0 |= a0
                        r1 = t0
                        r0 = 1
                        goto .ret
                    end
                    t0 = mem64[stack + frame.aux]
                    t0 += 16
                    mem64[stack + frame.aux] = t0
                    a1 = mem64[t0]
                end
            end

            // ==== 4-operand: madd/msub/smaddl/smsubl/umaddl/umsubl/extr ====
            if nops == 4 then
                a0 = mnem
                addr.near @a1, _k_extr
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[o0 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t1 = mem64[stack + frame.o2]
                    t0 = mem64[t1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    a2 = mem64[stack + frame.o3]
                    t0 = mem64[a2 + AO_KIND]
                    if t0 ~= AOP_IMM then
                        goto .unsup
                    end
                    t0 = mem64[o0 + AO_A]
                    a0 = mem64[o1 + AO_A]
                    if t0 ~= a0 then
                        goto .unsup
                    end
                    a0 = mem64[t1 + AO_A]
                    if t0 ~= a0 then
                        goto .unsup
                    end
                    if t0 ~= RCLS_X then
                        if t0 ~= RCLS_W then
                            goto .unsup
                        end
                    end
                    a0 = t0
                    invoke is_r64
                    mem64[stack + frame.sf] = r0
                    a2 = mem64[stack + frame.o3]
                    a0 = mem64[a2 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    t0 = mem64[stack + frame.sf]
                    if t0 == 0 then
                        a1 = 32
                    else
                        a1 = 64
                    end
                    if r0 <s 0 then
                        goto .unsup
                    end
                    if r0 >=s a1 then
                        goto .unsup
                    end
                    a3 = r0
                    t1 = t0
                    t1 <<= 31
                    movi @a0, 0x13800000
                    t1 |= a0
                    t0 <<= 22
                    t1 |= t0
                    a2 = mem64[stack + frame.o2]
                    a0 = mem64[a2 + AO_B]
                    a0 <<= 16
                    t1 |= a0
                    a3 <<= 10
                    t1 |= a3
                    a0 = mem64[o1 + AO_B]
                    a0 <<= 5
                    t1 |= a0
                    a0 = mem64[o0 + AO_B]
                    t1 |= a0
                    r1 = t1
                    r0 = 1
                    goto .ret
                end
                a0 = mnem
                addr.near @a1, _k_madd
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    goto .madd_go
                end
                a0 = mnem
                addr.near @a1, _k_msub
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                .madd_go:
                    mem64[stack + frame.aux] = t0
                    t0 = mem64[o0 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t1 = mem64[stack + frame.o2]
                    t0 = mem64[t1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    a2 = mem64[stack + frame.o3]
                    t0 = mem64[a2 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o0 + AO_A]
                    a0 = mem64[o1 + AO_A]
                    if t0 ~= a0 then
                        goto .unsup
                    end
                    a0 = mem64[t1 + AO_A]
                    if t0 ~= a0 then
                        goto .unsup
                    end
                    a0 = mem64[a2 + AO_A]
                    if t0 ~= a0 then
                        goto .unsup
                    end
                    a0 = t0
                    invoke is_zr_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[o0 + AO_A]
                    invoke is_r64
                    t0 = r0
                    t0 <<= 31
                    movi @a0, 0x1b000000
                    t0 |= a0
                    t1 = mem64[stack + frame.o2]
                    a0 = mem64[t1 + AO_B]
                    a0 <<= 16
                    t0 |= a0
                    a0 = mem64[stack + frame.aux]
                    a0 <<= 15
                    t0 |= a0
                    a2 = mem64[stack + frame.o3]
                    a0 = mem64[a2 + AO_B]
                    a0 <<= 10
                    t0 |= a0
                    a0 = mem64[o1 + AO_B]
                    a0 <<= 5
                    t0 |= a0
                    a0 = mem64[o0 + AO_B]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                a0 = mnem
                addr.near @a1, _k_smaddl
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    t1 = 0
                    goto .maddl_go
                end
                a0 = mnem
                addr.near @a1, _k_smsubl
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    t1 = 1
                    goto .maddl_go
                end
                a0 = mnem
                addr.near @a1, _k_umaddl
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                    t1 = 0
                    goto .maddl_go
                end
                a0 = mnem
                addr.near @a1, _k_umsubl
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                    t1 = 1
                .maddl_go:
                    a0 = mem64[o0 + AO_A]
                    if a0 ~= RCLS_X then
                        goto .unsup
                    end
                    a0 = mem64[o1 + AO_A]
                    if a0 ~= RCLS_W then
                        goto .unsup
                    end
                    a2 = mem64[stack + frame.o2]
                    a0 = mem64[a2 + AO_A]
                    if a0 ~= RCLS_W then
                        goto .unsup
                    end
                    a3 = mem64[stack + frame.o3]
                    a0 = mem64[a3 + AO_A]
                    if a0 ~= RCLS_X then
                        goto .unsup
                    end
                    movi @a0, 0x9b200000
                    t0 <<= 23
                    a0 |= t0
                    a1 = mem64[a2 + AO_B]
                    a1 <<= 16
                    a0 |= a1
                    t1 <<= 15
                    a0 |= t1
                    a1 = mem64[a3 + AO_B]
                    a1 <<= 10
                    a0 |= a1
                    a1 = mem64[o1 + AO_B]
                    a1 <<= 5
                    a0 |= a1
                    a1 = mem64[o0 + AO_B]
                    a0 |= a1
                    r1 = a0
                    r0 = 1
                    goto .ret
                end
            end

            // ==== 1-source: rbit/rev16/rev32/rev/clz/cls & sxtb/sxth/sxtw/uxtb/uxth & 2-op PAuth ====
            if nops == 2 then
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .not_1src
                end
                t0 = mem64[o1 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .not_1src
                end

                a0 = mnem
                addr.near @a1, _k_rbit
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                        goto .o1_go
                    end
                a0 = mnem
                addr.near @a1, _k_rev16
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                        goto .o1_go
                    end
                a0 = mnem
                addr.near @a1, _k_rev32
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[o0 + AO_A]
                    if t0 ~= RCLS_X then
                        goto .unsup
                    end
                    t0 = 2
                    goto .o1_go
                end
                a0 = mnem
                addr.near @a1, _k_rev
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = mem64[o0 + AO_A]
                    invoke is_r64
                    t0 = r0
                    t0 += 2
                    goto .o1_go
                end
                a0 = mnem
                addr.near @a1, _k_clz
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 4
                        goto .o1_go
                    end
                a0 = mnem
                addr.near @a1, _k_cls
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 5
                .o1_go:
                    mem64[stack + frame.aux] = t0
                    t0 = mem64[o0 + AO_A]
                    t1 = mem64[o1 + AO_A]
                    if t0 ~= t1 then
                        goto .unsup
                    end
                    a0 = t0
                    invoke is_zr_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[o0 + AO_A]
                    invoke is_r64
                    t0 = r0
                    t0 <<= 31
                    movi @a0, 0x5ac00000
                    t0 |= a0
                    a0 = mem64[stack + frame.aux]
                    a0 <<= 10
                    t0 |= a0
                    a0 = mem64[o1 + AO_B]
                    a0 <<= 5
                    t0 |= a0
                    a0 = mem64[o0 + AO_B]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end

                a0 = mnem
                addr.near @a1, _k_sxtb
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    t1 = 7
                        goto .ext_go
                    end
                a0 = mnem
                addr.near @a1, _k_sxth
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    t1 = 15
                        goto .ext_go
                    end
                a0 = mnem
                addr.near @a1, _k_sxtw
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    t1 = 31
                        goto .ext_go
                    end
                a0 = mnem
                addr.near @a1, _k_uxtb
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 2
                    t1 = 7
                        goto .ext_go
                    end
                a0 = mnem
                addr.near @a1, _k_uxth
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 2
                    t1 = 15
                .ext_go:
                    mem64[stack + frame.aux] = t0
                    mem64[stack + frame.aux2] = t1
                    a0 = mem64[o1 + AO_A]
                    if a0 ~= RCLS_W then
                        goto .unsup
                    end
                    a0 = mem64[o0 + AO_A]
                    invoke is_zr_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    t1 = mem64[stack + frame.aux2]
                    if t1 == 31 then
                        a0 = mem64[o0 + AO_A]
                        if a0 ~= RCLS_X then
                            goto .unsup
                        end
                    end
                    t0 = mem64[stack + frame.aux]
                    if t0 == 2 then
                        a1 = 0
                    else
                        a0 = mem64[o0 + AO_A]
                        invoke is_r64
                        a1 = r0
                    end
                    t0 = a1
                    t0 <<= 31
                    a0 = mem64[stack + frame.aux]
                    a0 <<= 29
                    t0 |= a0
                    movi @a0, 0x13000000
                    t0 |= a0
                    a1 <<= 22
                    t0 |= a1
                    a0 = mem64[stack + frame.aux2]
                    a0 <<= 10
                    t0 |= a0
                    a0 = mem64[o1 + AO_B]
                    a0 <<= 5
                    t0 |= a0
                    a0 = mem64[o0 + AO_B]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end

                // 2-op PAuth: pacia..autdb & braa/brab/blraa/blrab
                addr.near @t0, _pauth2_tbl
                mem64[stack + frame.aux] = t0
                a1 = mem64[t0]
                while a1 ~= 0 do
                    a0 = mnem
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = mem64[o0 + AO_A]
                        if t0 ~= RCLS_X then
                            goto .unsup
                        end
                        t0 = mem64[o1 + AO_A]
                        if t0 ~= RCLS_SP then
                            if t0 ~= RCLS_X then
                                goto .unsup
                            end
                            t0 = mem64[o1 + AO_B]
                            if t0 == 31 then
                                goto .unsup
                            end
                        end
                        a0 = mem64[stack + frame.aux]
                        t0 = mem64[a0 + 8]      // base_word
                        t1 = mem64[a0 + 16]     // flags
                        a1 = mem64[o0 + AO_B]
                        a2 = mem64[o1 + AO_B]
                        if t1 == 0 then
                            a2 <<= 5
                            t0 |= a2
                            t0 |= a1
                        else
                            a1 <<= 5
                            t0 |= a1
                            t0 |= a2
                        end
                        r1 = t0
                        r0 = 1
                        goto .ret
                    end
                    t0 = mem64[stack + frame.aux]
                    t0 += 24
                    mem64[stack + frame.aux] = t0
                    a1 = mem64[t0]
                end
            end

        .not_1src:
            // ==== 10b. Bitfield (sbfm/bfm/ubfm/sbfx/ubfx/sbfiz/ubfiz/bfi/bfxil) ====
            if nops == 4 then
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unmatched
                end
                t0 = mem64[o1 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unmatched
                end
                t1 = mem64[stack + frame.o2]
                t0 = mem64[t1 + AO_KIND]
                if t0 ~= AOP_IMM then
                    goto .unmatched
                end
                a2 = mem64[stack + frame.o3]
                t0 = mem64[a2 + AO_KIND]
                if t0 ~= AOP_IMM then
                    goto .unmatched
                end

                addr.near @t0, _bf_tbl
                mem64[stack + frame.aux] = t0
                a1 = mem64[t0]
                while a1 ~= 0 do
                    a0 = mnem
                    invoke sys.streq
                    if r0 ~= 0 then
                        goto .bf_hit
                    end
                    t0 = mem64[stack + frame.aux]
                    t0 += 16
                    mem64[stack + frame.aux] = t0
                    a1 = mem64[t0]
                end
                goto .unmatched

            .bf_hit:
                t0 = mem64[stack + frame.aux]
                t1 = mem64[t0 + 8]              // (mode<<8)|opc
                mem64[stack + frame.aux] = t1
                t0 = mem64[o0 + AO_A]
                a0 = mem64[o1 + AO_A]
                if t0 ~= a0 then
                    goto .unsup
                end
                if t0 ~= RCLS_X then
                    if t0 ~= RCLS_W then
                        goto .unsup
                    end
                end
                a0 = t0
                invoke is_r64
                mem64[stack + frame.sf] = r0
                t1 = mem64[stack + frame.o2]
                a0 = mem64[t1 + AO_E]
                invoke expr.eval
                if a3 == 0 then
                    goto .done
                end
                mem64[stack + frame.val1] = r0  // a
                a2 = mem64[stack + frame.o3]
                a0 = mem64[a2 + AO_E]
                invoke expr.eval
                if a3 == 0 then
                    goto .done
                end
                t0 = mem64[stack + frame.val1]  // a
                t1 = r0                         // b
                a0 = mem64[stack + frame.sf]
                if a0 == 0 then
                    a1 = 32
                else
                    a1 = 64
                end
                a2 = mem64[stack + frame.aux]
                a3 = a2
                a3 >>= 8                        // mode
                a2 &= 3                         // opc
                if a3 == 1 then
                    // extract: a >= 0, b >= 1, a + b <= w; immr = a, imms = a + b - 1
                    if t0 <s 0 then
                        goto .unsup
                    end
                    if t1 <s 1 then
                        goto .unsup
                    end
                    t1 += t0
                    if t1 >s a1 then
                        goto .unsup
                    end
                    t1 -= 1
                else
                    if a3 == 2 then
                        // insert: a >= 0, b >= 1, a + b <= w; immr = (w - a) % w, imms = b - 1
                        if t0 <s 0 then
                            goto .unsup
                        end
                        if t1 <s 1 then
                            goto .unsup
                        end
                        a4 = t0
                        a4 += t1
                        if a4 >s a1 then
                            goto .unsup
                        end
                        a4 = a1
                        a4 -= t0
                        if a4 == a1 then
                            a4 = 0
                        end
                        t0 = a4
                        t1 -= 1
                    else
                        // mode 0: raw immr=a, imms=b
                        if t0 <s 0 then
                            goto .unsup
                        end
                        if t1 <s 0 then
                            goto .unsup
                        end
                    end
                end
                if t0 >=u a1 then
                    goto .unsup
                end
                if t1 >=u a1 then
                    goto .unsup
                end
                a4 = a0
                a4 <<= 31
                a2 <<= 29
                a4 |= a2
                movi @a3, 0x13000000
                a4 |= a3
                a0 <<= 22
                a4 |= a0
                t0 <<= 16
                a4 |= t0
                t1 <<= 10
                a4 |= t1
                a0 = mem64[o1 + AO_B]
                a0 <<= 5
                a4 |= a0
                a0 = mem64[o0 + AO_B]
                a4 |= a0
                r1 = a4
                r0 = 1
                goto .ret
            end

        .unmatched:
            r0 = 0
            r1 = 0
            goto .ret
        .unsup:
            r0 = -1
            r1 = 0
            goto .ret
        .done:
            r0 = 2
            r1 = 0
        .ret:
        end
        ret
    end

align 4
// enc_cond_sel(arg0=insn) -> ret0=status, ret1=word
// Handles: cset/csetm/cinc/cinv/cneg/csel/csinc/csinv/csneg/ccmp/ccmn
enc_cond_sel:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(o2: u64, o3: u64, aux: u64, aux2: u64, sf: u64), align 16
            insn = a0
            mnem = mem64[insn + AI_MNEM]
            nops = mem64[insn + AI_NOPS]
            o0 = insn
            o0 += AI_OPS
            o1 = o0
            o1 += AO_SIZE
            t0 = o1
            t0 += AO_SIZE
            mem64[stack + frame.o2] = t0
            t0 += AO_SIZE
            mem64[stack + frame.o3] = t0

            a0 = mnem
            addr.near @a1, _k_cset
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                t1 = 1
                    goto .cset_go
                end
            a0 = mnem
            addr.near @a1, _k_csetm
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 1
                t1 = 0
            .cset_go:
                mem64[stack + frame.aux] = t0
                mem64[stack + frame.aux2] = t1
                if nops ~= 2 then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                a0 = mem64[o0 + AO_A]
                invoke is_zr_gp
                if r0 == 0 then
                    goto .unsup
                end
                t0 = mem64[o1 + AO_A]
                if t0 >=s 14 then
                    goto .unsup
                end      // al (14) and nv (15) invalid
                a0 = mem64[o0 + AO_A]
                invoke is_r64
                t0 = r0
                t0 <<= 31
                a0 = mem64[stack + frame.aux]
                a0 <<= 30
                t0 |= a0
                movi @a0, 0x1a9f03e0                    // 0x1a800000 | (31<<16) | (31<<5)
                t0 |= a0
                a0 = mem64[o1 + AO_A]
                a0 ~= 1
                a0 <<= 12
                t0 |= a0
                a0 = mem64[stack + frame.aux2]
                a0 <<= 10
                t0 |= a0
                a0 = mem64[o0 + AO_B]
                t0 |= a0
                r1 = t0
                r0 = 1
                goto .ret
            end

            a0 = mnem
            addr.near @a1, _k_cinc
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                t1 = 1
                    goto .cinc_go
                end
            a0 = mnem
            addr.near @a1, _k_cinv
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 1
                t1 = 0
                    goto .cinc_go
                end
            a0 = mnem
            addr.near @a1, _k_cneg
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 1
                t1 = 1
            .cinc_go:
                mem64[stack + frame.aux] = t0
                mem64[stack + frame.aux2] = t1
                if nops ~= 3 then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t0 = mem64[o1 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t1 = mem64[stack + frame.o2]
                t0 = mem64[t1 + AO_A]
                if t0 >=s 14 then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_A]
                a0 = mem64[o1 + AO_A]
                if t0 ~= a0 then
                    goto .unsup
                end
                a0 = t0
                invoke is_zr_gp
                if r0 == 0 then
                    goto .unsup
                end
                a0 = mem64[o0 + AO_A]
                invoke is_r64
                t0 = r0
                t0 <<= 31
                a0 = mem64[stack + frame.aux]
                a0 <<= 30
                t0 |= a0
                movi @a0, 0x1a800000
                t0 |= a0
                a0 = mem64[o1 + AO_B]
                a1 = a0
                a1 <<= 16
                t0 |= a1
                t1 = mem64[stack + frame.o2]
                a1 = mem64[t1 + AO_A]
                a1 ~= 1
                a1 <<= 12
                t0 |= a1
                a1 = mem64[stack + frame.aux2]
                a1 <<= 10
                t0 |= a1
                a0 <<= 5
                t0 |= a0
                a0 = mem64[o0 + AO_B]
                t0 |= a0
                r1 = t0
                r0 = 1
                goto .ret
            end

            a0 = mnem
            addr.near @a1, _k_csel
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                t1 = 0
                    goto .csel_go
                end
            a0 = mnem
            addr.near @a1, _k_csinc
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                t1 = 1
                    goto .csel_go
                end
            a0 = mnem
            addr.near @a1, _k_csinv
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 1
                t1 = 0
                    goto .csel_go
                end
            a0 = mnem
            addr.near @a1, _k_csneg
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 1
                t1 = 1
            .csel_go:
                mem64[stack + frame.aux] = t0
                mem64[stack + frame.aux2] = t1
                if nops ~= 4 then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_A]
                a0 = mem64[o1 + AO_A]
                if t0 ~= a0 then
                    goto .unsup
                end
                t1 = mem64[stack + frame.o2]
                a0 = mem64[t1 + AO_A]
                if t0 ~= a0 then
                    goto .unsup
                end
                if t0 ~= RCLS_X then
                    if t0 ~= RCLS_W then
                        goto .unsup
                    end
                end
                a0 = t0
                invoke is_r64
                t0 = r0
                t0 <<= 31
                a0 = mem64[stack + frame.aux]
                a0 <<= 30
                t0 |= a0
                movi @a0, 0x1a800000
                t0 |= a0
                t1 = mem64[stack + frame.o2]
                a0 = mem64[t1 + AO_B]
                a0 <<= 16
                t0 |= a0
                t1 = mem64[stack + frame.o3]
                a0 = mem64[t1 + AO_A]
                a0 <<= 12
                t0 |= a0
                a0 = mem64[stack + frame.aux2]
                a0 <<= 10
                t0 |= a0
                a0 = mem64[o1 + AO_B]
                a0 <<= 5
                t0 |= a0
                a0 = mem64[o0 + AO_B]
                t0 |= a0
                r1 = t0
                r0 = 1
                goto .ret
            end

            a0 = mnem
            addr.near @a1, _k_ccmp
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 1
                goto .ccmp_go
            end
            a0 = mnem
            addr.near @a1, _k_ccmn
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
            .ccmp_go:
                mem64[stack + frame.aux] = t0
                if nops ~= 4 then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                a0 = mem64[o0 + AO_A]
                invoke is_zr_gp
                if r0 == 0 then
                    goto .unsup
                end
                t1 = mem64[stack + frame.o2]
                a0 = mem64[t1 + AO_E]
                invoke expr.eval
                if a3 == 0 then
                    goto .done
                end
                if r0 <s 0 then
                    goto .unsup
                end
                if r0 >s 15 then
                    goto .unsup
                end
                mem64[stack + frame.aux2] = r0          // nzcv
                a0 = mem64[o0 + AO_A]
                invoke is_r64
                mem64[stack + frame.sf] = r0
                t0 = mem64[o1 + AO_KIND]
                if t0 == AOP_IMM then
                    a0 = mem64[o1 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    if r0 <s 0 then
                        goto .unsup
                    end
                    if r0 >s 31 then
                        goto .unsup
                    end
                    a1 = r0
                    t0 = mem64[stack + frame.sf]
                    t0 <<= 31
                    a0 = mem64[stack + frame.aux]
                    a0 <<= 30
                    t0 |= a0
                    movi @a0, 0x3a400800                // 0x3a400000 | (1<<11)
                    t0 |= a0
                    a1 <<= 16
                    t0 |= a1
                    t1 = mem64[stack + frame.o3]
                    a0 = mem64[t1 + AO_A]
                    a0 <<= 12
                    t0 |= a0
                    a0 = mem64[o0 + AO_B]
                    a0 <<= 5
                    t0 |= a0
                    a0 = mem64[stack + frame.aux2]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                t0 = mem64[o0 + AO_A]
                t1 = mem64[o1 + AO_A]
                if t0 ~= t1 then
                    goto .unsup
                end
                t0 = mem64[stack + frame.sf]
                t0 <<= 31
                a0 = mem64[stack + frame.aux]
                a0 <<= 30
                t0 |= a0
                movi @a0, 0x3a400000
                t0 |= a0
                a0 = mem64[o1 + AO_B]
                a0 <<= 16
                t0 |= a0
                t1 = mem64[stack + frame.o3]
                a0 = mem64[t1 + AO_A]
                a0 <<= 12
                t0 |= a0
                a0 = mem64[o0 + AO_B]
                a0 <<= 5
                t0 |= a0
                a0 = mem64[stack + frame.aux2]
                t0 |= a0
                r1 = t0
                r0 = 1
                goto .ret
            end

            r0 = 0
            r1 = 0
            goto .ret
        .unsup:
            r0 = -1
            r1 = 0
            goto .ret
        .done:
            r0 = 2
            r1 = 0
        .ret:
        end
        ret
    end

align 4
// enc_ldst_pair_excl(arg0=insn) -> ret0=status, ret1=word
// Handles: ldp/stp/ldpsw/ldnp/stnp, casp, stxp/stlxp, ldxp/ldaxp, stxr*/stlxr*, LSE 3-op (cas/ldop/swp)
enc_ldst_pair_excl:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, tmp @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(o2: u64, o3: u64, o4: u64, aux: u64, aux2: u64, v0: u64, v1: u64, v2: u64), align 16
            insn = a0
            mnem = mem64[insn + AI_MNEM]
            nops = mem64[insn + AI_NOPS]
            o0 = insn
            o0 += AI_OPS
            o1 = o0
            o1 += AO_SIZE
            t0 = o1
            t0 += AO_SIZE
            mem64[stack + frame.o2] = t0
            t0 += AO_SIZE
            mem64[stack + frame.o3] = t0

            // ==== Pair: ldp/stp/ldpsw/ldnp/stnp (3 ops, o2=MEM) ====
            if nops == 3 then
                t1 = mem64[stack + frame.o2]
                t0 = mem64[t1 + AO_KIND]
                if t0 == AOP_MEM then
                    a0 = mnem
                    addr.near @a1, _k_ldp
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = 1
                        t1 = 0
                            goto .pr_go
                        end
                    a0 = mnem
                    addr.near @a1, _k_stp
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = 0
                        t1 = 0
                            goto .pr_go
                        end
                    a0 = mnem
                    addr.near @a1, _k_ldpsw
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = 1
                        t1 = 2
                            goto .pr_go
                        end
                    a0 = mnem
                    addr.near @a1, _k_ldnp
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = 1
                        t1 = 1
                            goto .pr_go
                        end
                    a0 = mnem
                    addr.near @a1, _k_stnp
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = 0
                        t1 = 1
                    .pr_go:
                        mem64[stack + frame.aux] = t0       // is_load
                        mem64[stack + frame.aux2] = t1      // subkind (0=norm, 1=nt, 2=sw)
                        // Validate Rt and Rt2 are both X or both W (and X for ldpsw)
                        t0 = mem64[o0 + AO_A]
                        a0 = mem64[o1 + AO_A]
                        if t0 ~= a0 then
                            goto .unsup
                        end
                        if t0 ~= RCLS_X then
                            if t0 ~= RCLS_W then
                                goto .unsup
                            end
                            if t1 == 2 then
                                goto .unsup
                            end
                        end
                        a0 = t0
                        invoke is_r64
                        t1 = mem64[stack + frame.aux2]
                        if t1 == 2 then
                            t0 = 1
                        else
                            t0 = r0
                            t0 <<= 1
                        end
                        mem64[stack + frame.v0] = t0        // opc (0, 1, 2)
                        if t0 == 2 then
                            t1 = 8
                        else
                            t1 = 4
                        end
                        mem64[stack + frame.v1] = t1        // scale (4 or 8)
                        t0 = 0                              // off = 0
                        a2 = mem64[stack + frame.o2]
                        a0 = mem64[a2 + AO_E]
                        if a0 ~= 0 then
                            invoke expr.eval
                            if a3 == 0 then
                                goto .done
                            end
                            t0 = r0
                        end
                        // Check alignment: off % scale == 0
                        t1 = mem64[stack + frame.v1]
                        a0 = t1
                        a0 -= 1
                        a1 = t0
                        a1 &= a0
                        if a1 ~= 0 then
                            goto .unsup
                        end
                        if t1 == 8 then
                            t0 >>>= 3
                        else
                            t0 >>>= 2
                        end
                        // Check signed 7-bit range: -64 .. 63
                        a0 = -64
                        if t0 <s a0 then
                            goto .unsup
                        end
                        if t0 >s 63 then
                            goto .unsup
                        end
                        t0 &= 0x7f                          // imm7
                        a2 = mem64[stack + frame.o2]
                        a0 = mem64[a2 + AO_A]               // mem_mode
                        if a0 == AMEM_REG then
                            goto .unsup
                        end
                        a1 = 2                              // signed offset
                        t1 = mem64[stack + frame.aux2]
                        if t1 == 1 then
                            if a0 ~= 0 then
                                goto .unsup
                            end // ldnp/stnp allow offset mode only
                            a1 = 0
                        else
                            if a0 == AMEM_POST then
                                a1 = 1
                            else
                                if a0 == AMEM_PRE then
                                    a1 = 3
                                end
                            end
                        end
                        // Constrained unpredictable checks
                        a3 = mem64[o0 + AO_B]               // Rt
                        a4 = mem64[o1 + AO_B]               // Rt2
                        tmp = mem64[a2 + AO_B]              // Rn
                        t1 = mem64[stack + frame.aux]
                        if t1 ~= 0 then
                            if a3 == a4 then
                                goto .unsup
                            end
                        end
                        if a1 == 1 then
                            if tmp ~= 31 then
                                if a3 == tmp then
                                    goto .unsup
                                end
                                if a4 == tmp then
                                    goto .unsup
                                end
                            end
                        else
                            if a1 == 3 then
                                if tmp ~= 31 then
                                    if a3 == tmp then
                                        goto .unsup
                                    end
                                    if a4 == tmp then
                                        goto .unsup
                                    end
                                end
                            end
                        end
                        t1 = mem64[stack + frame.v0]
                        t1 <<= 30
                        movi @a0, 0x28000000
                        t1 |= a0
                        a1 <<= 23
                        t1 |= a1
                        a0 = mem64[stack + frame.aux]
                        a0 <<= 22
                        t1 |= a0
                        t0 <<= 15
                        t1 |= t0
                        a4 <<= 10
                        t1 |= a4
                        tmp <<= 5
                        t1 |= tmp
                        t1 |= a3
                        r1 = t1
                        r0 = 1
                        goto .ret
                    end
                end
            end

            // ==== LSE CASP (5 ops: Rs, Rs+1, Rt, Rt+1, [Rn]) ====
            if nops == 5 then
                a0 = insn
                a1 = 4
                invoke op_ptr
                mem64[stack + frame.o4] = r0
                t0 = mem64[r0 + AO_KIND]
                if t0 ~= AOP_MEM then
                    goto .unsup
                end
                t0 = mem64[r0 + AO_A]
                if t0 ~= 0 then
                    goto .unsup
                end
                t0 = mem64[r0 + AO_E]
                if t0 ~= 0 then
                    goto .unsup
                end
                a0 = mnem
                invoke parse_lse_mnem
                if r0 ~= 2 then
                    goto .unsup
                end             // kind==2 (casp)
                mem64[stack + frame.aux] = a2               // L(acq)
                mem64[stack + frame.aux2] = a3              // o0(rel)
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t0 = mem64[o1 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t1 = mem64[stack + frame.o2]
                t0 = mem64[t1 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                a2 = mem64[stack + frame.o3]
                t0 = mem64[a2 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_A]
                a0 = mem64[o1 + AO_A]
                if t0 ~= a0 then
                    goto .unsup
                end
                a0 = mem64[t1 + AO_A]
                if t0 ~= a0 then
                    goto .unsup
                end
                a0 = mem64[a2 + AO_A]
                if t0 ~= a0 then
                    goto .unsup
                end
                if t0 ~= RCLS_X then
                    if t0 ~= RCLS_W then
                        goto .unsup
                    end
                end
                a0 = mem64[o0 + AO_B]                       // Rs
                a1 = mem64[o1 + AO_B]                       // Rs+1
                a3 = a0
                a3 &= 1
                if a3 ~= 0 then
                    goto .unsup
                end
                a3 = a0
                a3 += 1
                if a1 ~= a3 then
                    goto .unsup
                end
                mem64[stack + frame.v0] = a0                // Rs
                a0 = mem64[t1 + AO_B]                       // Rt
                a1 = mem64[a2 + AO_B]                       // Rt+1
                a3 = a0
                a3 &= 1
                if a3 ~= 0 then
                    goto .unsup
                end
                a3 = a0
                a3 += 1
                if a1 ~= a3 then
                    goto .unsup
                end
                mem64[stack + frame.v1] = a0                // Rt
                a0 = t0
                invoke is_r64
                t0 = r0
                t0 <<= 30
                movi @a0, 0x08207c00
                t0 |= a0
                a0 = mem64[stack + frame.aux]
                a0 <<= 22
                t0 |= a0
                a0 = mem64[stack + frame.v0]
                a0 <<= 16
                t0 |= a0
                a0 = mem64[stack + frame.aux2]
                a0 <<= 15
                t0 |= a0
                a1 = mem64[stack + frame.o4]
                a0 = mem64[a1 + AO_B]
                a0 <<= 5
                t0 |= a0
                a0 = mem64[stack + frame.v1]
                t0 |= a0
                r1 = t0
                r0 = 1
                goto .ret
            end

            // ==== Exclusive store pair: stxp / stlxp Ws, Rt, Rt2, [Rn] (4 ops) ====
            if nops == 4 then
                t1 = mem64[stack + frame.o3]
                t0 = mem64[t1 + AO_KIND]
                if t0 == AOP_MEM then
                    a0 = mnem
                    addr.near @a1, _k_stxp
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = 0
                        goto .stxp_go
                    end
                    a0 = mnem
                    addr.near @a1, _k_stlxp
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = 1
                    .stxp_go:
                        mem64[stack + frame.aux] = t0
                        t0 = mem64[o0 + AO_KIND]
                        if t0 ~= AOP_REG then
                            goto .unsup
                        end
                        t0 = mem64[o0 + AO_A]
                        if t0 ~= RCLS_W then
                            goto .unsup
                        end
                        t0 = mem64[o1 + AO_KIND]
                        if t0 ~= AOP_REG then
                            goto .unsup
                        end
                        t1 = mem64[stack + frame.o2]
                        t0 = mem64[t1 + AO_KIND]
                        if t0 ~= AOP_REG then
                            goto .unsup
                        end
                        t0 = mem64[o1 + AO_A]
                        a0 = mem64[t1 + AO_A]
                        if t0 ~= a0 then
                            goto .unsup
                        end
                        if t0 ~= RCLS_X then
                            if t0 ~= RCLS_W then
                                goto .unsup
                            end
                        end
                        mem64[stack + frame.v0] = t0        // rt_cls
                        a2 = mem64[stack + frame.o3]
                        t0 = mem64[a2 + AO_A]
                        if t0 ~= 0 then
                            goto .unsup
                        end
                        a0 = mem64[a2 + AO_E]
                        if a0 ~= 0 then
                            invoke expr.eval
                            if a3 == 0 then
                                goto .done
                            end
                            r0 |= a1
                            if r0 ~= 0 then
                                goto .unsup
                            end
                        end
                        a0 = mem64[o0 + AO_B]               // Ws
                        a1 = mem64[o1 + AO_B]               // Rt
                        t1 = mem64[stack + frame.o2]
                        a2 = mem64[t1 + AO_B]               // Rt2
                        t0 = mem64[stack + frame.o3]
                        a3 = mem64[t0 + AO_B]               // Rn
                        if a0 ~= 31 then
                            if a0 == a1 then
                                goto .unsup
                            end
                            if a0 == a2 then
                                goto .unsup
                            end
                            if a0 == a3 then
                                goto .unsup
                            end
                        end
                        a0 = mem64[stack + frame.v0]
                        invoke is_r64
                        t0 = r0
                        t0 += 2
                        t0 <<= 30
                        movi @a0, 0x08200000
                        t0 |= a0
                        a0 = mem64[o0 + AO_B]
                        a0 <<= 16
                        t0 |= a0
                        a0 = mem64[stack + frame.aux]
                        a0 <<= 15
                        t0 |= a0
                        t1 = mem64[stack + frame.o2]
                        a0 = mem64[t1 + AO_B]
                        a0 <<= 10
                        t0 |= a0
                        t1 = mem64[stack + frame.o3]
                        a0 = mem64[t1 + AO_B]
                        a0 <<= 5
                        t0 |= a0
                        a0 = mem64[o1 + AO_B]
                        t0 |= a0
                        r1 = t0
                        r0 = 1
                        goto .ret
                    end
                end
            end

            // ==== 3-op exclusive / LSE: ldxp/ldaxp, stxr*/stlxr*, cas*/ld<op>*/swp* ====
            if nops == 3 then
                t1 = mem64[stack + frame.o2]
                t0 = mem64[t1 + AO_KIND]
                if t0 ~= AOP_MEM then
                    goto .unmatched
                end

                a0 = mnem
                addr.near @a1, _k_ldxp
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    goto .ldxp_go
                end
                a0 = mnem
                addr.near @a1, _k_ldaxp
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                .ldxp_go:
                    mem64[stack + frame.aux] = t0
                    t0 = mem64[o0 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o0 + AO_A]
                    a0 = mem64[o1 + AO_A]
                    if t0 ~= a0 then
                        goto .unsup
                    end
                    if t0 ~= RCLS_X then
                        if t0 ~= RCLS_W then
                            goto .unsup
                        end
                    end
                    mem64[stack + frame.v0] = t0
                    t1 = mem64[stack + frame.o2]
                    t0 = mem64[t1 + AO_A]
                    if t0 ~= 0 then
                        goto .unsup
                    end
                    a0 = mem64[t1 + AO_E]
                    if a0 ~= 0 then
                        invoke expr.eval
                        if a3 == 0 then
                            goto .done
                        end
                        r0 |= a1
                        if r0 ~= 0 then
                            goto .unsup
                        end
                    end
                    a0 = mem64[o0 + AO_B]
                    a1 = mem64[o1 + AO_B]
                    if a0 == a1 then
                        goto .unsup
                    end
                    a0 = mem64[stack + frame.v0]
                    invoke is_r64
                    t0 = r0
                    t0 += 2
                    t0 <<= 30
                    movi @a0, 0x087f0000
                    t0 |= a0
                    a0 = mem64[stack + frame.aux]
                    a0 <<= 15
                    t0 |= a0
                    a0 = mem64[o1 + AO_B]
                    a0 <<= 10
                    t0 |= a0
                    t1 = mem64[stack + frame.o2]
                    a0 = mem64[t1 + AO_B]
                    a0 <<= 5
                    t0 |= a0
                    a0 = mem64[o0 + AO_B]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end

                a0 = mnem
                addr.near @a1, _k_stxr
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    t1 = 9
                        goto .stxr_go
                    end
                a0 = mnem
                addr.near @a1, _k_stlxr
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                    t1 = 9
                        goto .stxr_go
                    end
                a0 = mnem
                addr.near @a1, _k_stxrb
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    t1 = 0
                        goto .stxr_go
                    end
                a0 = mnem
                addr.near @a1, _k_stxrh
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 0
                    t1 = 1
                        goto .stxr_go
                    end
                a0 = mnem
                addr.near @a1, _k_stlxrb
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                    t1 = 0
                        goto .stxr_go
                    end
                a0 = mnem
                addr.near @a1, _k_stlxrh
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = 1
                    t1 = 1
                .stxr_go:
                    mem64[stack + frame.aux] = t0           // o0 (rel)
                    mem64[stack + frame.v0] = t1            // sz (0,1,9)
                    t0 = mem64[o0 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t0 = mem64[o0 + AO_A]
                    if t0 ~= RCLS_W then
                        goto .unsup
                    end
                    t0 = mem64[o1 + AO_KIND]
                    if t0 ~= AOP_REG then
                        goto .unsup
                    end
                    t1 = mem64[stack + frame.o2]
                    t0 = mem64[t1 + AO_A]
                    if t0 ~= 0 then
                        goto .unsup
                    end
                    a0 = mem64[t1 + AO_E]
                    if a0 ~= 0 then
                        invoke expr.eval
                        if a3 == 0 then
                            goto .done
                        end
                        r0 |= a1
                        if r0 ~= 0 then
                            goto .unsup
                        end
                    end
                    a0 = mem64[o0 + AO_B]
                    a1 = mem64[o1 + AO_B]
                    t1 = mem64[stack + frame.o2]
                    a2 = mem64[t1 + AO_B]
                    if a0 ~= 31 then
                        if a0 == a1 then
                            goto .unsup
                        end
                        if a0 == a2 then
                            goto .unsup
                        end
                    end
                    t0 = mem64[stack + frame.v0]
                    if t0 == 9 then
                        a0 = mem64[o1 + AO_A]
                        if a0 ~= RCLS_X then
                            if a0 ~= RCLS_W then
                                goto .unsup
                            end
                        end
                        invoke is_r64
                        t0 = r0
                        t0 += 2
                    else
                        a0 = mem64[o1 + AO_A]
                        if a0 ~= RCLS_W then
                            goto .unsup
                        end
                    end
                    t0 <<= 30
                    movi @a0, 0x08007c00                    // 0x08000000 | (31<<10)
                    t0 |= a0
                    a0 = mem64[o0 + AO_B]
                    a0 <<= 16
                    t0 |= a0
                    a0 = mem64[stack + frame.aux]
                    a0 <<= 15
                    t0 |= a0
                    t1 = mem64[stack + frame.o2]
                    a0 = mem64[t1 + AO_B]
                    a0 <<= 5
                    t0 |= a0
                    a0 = mem64[o1 + AO_B]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end

                // LSE 3-op: cas* / ld<op>* / swp* Rs, Rt, [Rn]
                a0 = mnem
                invoke parse_lse_mnem
                if r0 == 1 then
                    goto .lse3_go
                end
                if r0 == 3 then
                    goto .lse3_go
                end
                if r0 ~= 5 then
                    goto .unmatched
                end
            .lse3_go:
                mem64[stack + frame.v0] = r0                // kind
                mem64[stack + frame.v1] = a1                // opc
                mem64[stack + frame.aux] = a2               // A
                mem64[stack + frame.aux2] = a3              // R
                mem64[stack + frame.v2] = a4                // fixed_sz
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t0 = mem64[o1 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t1 = mem64[stack + frame.o2]
                t0 = mem64[t1 + AO_A]
                if t0 ~= 0 then
                    goto .unsup
                end
                t0 = mem64[t1 + AO_E]
                if t0 ~= 0 then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_A]
                a0 = mem64[o1 + AO_A]
                if t0 ~= a0 then
                    goto .unsup
                end
                a1 = mem64[stack + frame.v2]
                if a1 == 9 then
                    if t0 == RCLS_X then
                        a1 = 3
                    else
                        if t0 ~= RCLS_W then
                            goto .unsup
                        end
                        a1 = 2
                    end
                else
                    if t0 ~= RCLS_W then
                        goto .unsup
                    end
                end
                t0 = mem64[stack + frame.v0]
                if t0 == 1 then
                    // cas
                    a1 <<= 30
                    movi @a0, 0x08a07c00
                    a1 |= a0
                    a0 = mem64[stack + frame.aux]
                    a0 <<= 22
                    a1 |= a0
                    a0 = mem64[o0 + AO_B]
                    a0 <<= 16
                    a1 |= a0
                    a0 = mem64[stack + frame.aux2]
                    a0 <<= 15
                    a1 |= a0
                    a0 = mem64[t1 + AO_B]
                    a0 <<= 5
                    a1 |= a0
                    a0 = mem64[o1 + AO_B]
                    a1 |= a0
                    r1 := a1
                    r0 = 1
                    goto .ret
                end
                // ld<op> (kind==3) or swp (kind==5)
                a1 <<= 30
                movi @a0, 0x38200000
                a1 |= a0
                a0 = mem64[stack + frame.aux]
                a0 <<= 23
                a1 |= a0
                a0 = mem64[stack + frame.aux2]
                a0 <<= 22
                a1 |= a0
                a0 = mem64[o0 + AO_B]
                a0 <<= 16
                a1 |= a0
                if t0 == 5 then
                    a0 = 1
                    a0 <<= 15
                    a1 |= a0
                else
                    a0 = mem64[stack + frame.v1]
                    a0 <<= 12
                    a1 |= a0
                end
                a0 = mem64[t1 + AO_B]
                a0 <<= 5
                a1 |= a0
                a0 = mem64[o1 + AO_B]
                a1 |= a0
                r1 := a1
                r0 = 1
                goto .ret
            end

        .unmatched:
            r0 = 0
            r1 = 0
            goto .ret
        .unsup:
            r0 = -1
            r1 = 0
            goto .ret
        .done:
            r0 = 2
            r1 = 0
        .ret:
        end
        ret
    end

align 4
// enc_ldst_single(arg0=insn) -> ret0=status, ret1=word
// Handles: prfm/prfum, ldr/ldrsw literal, 2-op excl/acq/rel/ldapr/ldraa/ldrab/lse2-stop, single ldr/str
enc_ldst_single:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, tmp @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let insn @ abi.s0, mnem @ abi.s1, nops @ abi.s2, o0 @ abi.s3, o1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(aux: u64, aux2: u64, sz: u64, opc: u64, unsc: u64, mode: u64, rn: u64, rt: u64, off: u64, idx64: u64, opt: u64), align 16
            insn = a0
            mnem = mem64[insn + AI_MNEM]
            nops = mem64[insn + AI_NOPS]
            o0 = insn
            o0 += AI_OPS
            o1 = o0
            o1 += AO_SIZE

            if nops ~= 2 then
                goto .unmatched
            end

            // ==== PRFM / PRFUM ====
            a0 = mnem
            addr.near @a1, _k_prfm
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                goto .prfm_parse_op0
            end
            a0 = mnem
            addr.near @a1, _k_prfum
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 1
            .prfm_parse_op0:
                mem64[stack + frame.aux] = t0               // 0=prfm, 1=prfum
                t1 = mem64[o0 + AO_KIND]
                if t1 == AOP_BARRIER then
                    a0 = mem64[o0 + AO_B]
                    invoke parse_prfop
                    if r0 <s 0 then
                        goto .unsup
                    end
                    mem64[stack + frame.rt] = r0
                else
                    if t1 ~= AOP_IMM then
                        goto .unsup
                    end
                    a0 = mem64[o0 + AO_E]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    if r0 <s 0 then
                        goto .unsup
                    end
                    if r0 >s 31 then
                        goto .unsup
                    end
                    mem64[stack + frame.rt] = r0
                end
                t0 = mem64[stack + frame.aux]
                if t0 ~= 0 then
                    // prfum
                    t1 = mem64[o1 + AO_KIND]
                    if t1 ~= AOP_MEM then
                        goto .unsup
                    end
                    t1 = mem64[o1 + AO_A]
                    if t1 ~= 0 then
                        goto .unsup
                    end
                    t1 = mem64[o1 + AO_B]
                    mem64[stack + frame.rn] = t1
                    t1 = 0
                    a0 = mem64[o1 + AO_E]
                    if a0 ~= 0 then
                        invoke expr.eval
                        if a3 == 0 then
                            goto .done
                        end
                        t1 = r0
                        a0 = -256
                        if t1 <s a0 then
                            goto .unsup
                        end
                        if t1 >s 255 then
                            goto .unsup
                        end
                    end
                .prfum_em:
                    t1 &= 0x1ff
                    t1 <<= 12
                    movi @t0, 0xf8800000
                    t0 |= t1
                    t1 = mem64[stack + frame.rn]
                    t1 <<= 5
                    t0 |= t1
                    t1 = mem64[stack + frame.rt]
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                // prfm
                t1 = mem64[o1 + AO_KIND]
                if t1 == AOP_IMM then
                    a0 = mem64[o1 + AO_E]
                    a1 = 19
                    a2 = mem64[insn + AI_FILE]
                    a3 = mem64[o1 + AO_LINE]
                    a4 = elf64_obj.R_AARCH64_LD_PREL_LO19
                    invoke enc_branch_rel
                    if r1 == 0 then
                        goto .done
                    end
                    t0 = r0
                    t0 &= 0x7ffff
                    t0 <<= 5
                    movi @t1, 0xd8000000
                    t0 |= t1
                    t1 = mem64[stack + frame.rt]
                    t0 |= t1
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                if t1 ~= AOP_MEM then
                    goto .unsup
                end
                t0 = mem64[o1 + AO_A]                       // mem_mode
                t1 = mem64[o1 + AO_B]                       // rn
                mem64[stack + frame.rn] = t1
                a0 = 3
                mem64[stack + frame.sz] = a0
                a0 = 2
                mem64[stack + frame.opc] = a0
                if t0 == AMEM_REG then
                    goto .ls_reg
                end
                if t0 ~= 0 then
                    goto .unsup
                end
                t1 = 0
                a0 = mem64[o1 + AO_E]
                if a0 ~= 0 then
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    t1 = r0
                    if t1 <s 0 then
                        a0 = -256
                        if t1 <s a0 then
                            goto .unsup
                        end
                        if t1 >s 255 then
                            goto .unsup
                        end
                        goto .prfum_em
                    end
                    a0 = t1
                    a0 &= 7
                    if a0 ~= 0 then
                        if t1 >s 255 then
                            goto .unsup
                        end
                        goto .prfum_em
                    end
                    t1 >>= 3
                    if t1 >u 4095 then
                        goto .unsup
                    end
                end
                movi @t0, 0xf9800000
                t1 <<= 10
                t0 |= t1
                t1 = mem64[stack + frame.rn]
                t1 <<= 5
                t0 |= t1
                t1 = mem64[stack + frame.rt]
                t0 |= t1
                r1 = t0
                r0 = 1
                goto .ret
            end

            // ==== Load literal: ldr/ldrsw reg, label (o1=IMM) ====
            t0 = mem64[o1 + AO_KIND]
            if t0 == AOP_IMM then
                a0 = mnem
                addr.near @a1, _k_ldr
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = mem64[o0 + AO_A]
                    invoke is_zr_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[o0 + AO_A]
                    invoke is_r64
                    t0 = r0
                    goto .lit_go
                end
                a0 = mnem
                addr.near @a1, _k_ldrsw
                invoke sys.streq
                if r0 == 0 then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_A]
                if t0 ~= RCLS_X then
                    goto .unsup
                end
                t0 = 2
            .lit_go:
                mem64[stack + frame.aux] = t0
                a0 = mem64[o1 + AO_E]
                a1 = 19
                a2 = mem64[insn + AI_FILE]
                a3 = mem64[o1 + AO_LINE]
                a4 = elf64_obj.R_AARCH64_LD_PREL_LO19
                invoke enc_branch_rel
                if r1 == 0 then
                    goto .done
                end
                t0 = r0
                t0 &= 0x7ffff
                t0 <<= 5
                t1 = mem64[stack + frame.aux]
                t1 <<= 30
                movi @a0, 0x18000000
                t1 |= a0
                t1 |= t0
                a0 = mem64[o0 + AO_B]
                t1 |= a0
                r1 = t1
                r0 = 1
                goto .ret
            end

            if t0 ~= AOP_MEM then
                goto .unmatched
            end

            // ==== 2-op exclusive / acquire / release ====
            a0 = mnem
            addr.near @a1, _k_ldxr
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 0
                a2 = 1
                a3 = 0
                a4 = 9
                    goto .ex2_go
                end
            a0 = mnem
            addr.near @a1, _k_ldaxr
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 0
                a2 = 1
                a3 = 1
                a4 = 9
                    goto .ex2_go
                end
            a0 = mnem
            addr.near @a1, _k_ldar
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 1
                a2 = 1
                a3 = 1
                a4 = 9
                    goto .ex2_go
                end
            a0 = mnem
            addr.near @a1, _k_stlr
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 1
                a2 = 0
                a3 = 1
                a4 = 9
                    goto .ex2_go
                end
            a0 = mnem
            addr.near @a1, _k_ldxrb
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 0
                a2 = 1
                a3 = 0
                a4 = 0
                    goto .ex2_go
                end
            a0 = mnem
            addr.near @a1, _k_ldxrh
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 0
                a2 = 1
                a3 = 0
                a4 = 1
                    goto .ex2_go
                end
            a0 = mnem
            addr.near @a1, _k_ldaxrb
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 0
                a2 = 1
                a3 = 1
                a4 = 0
                    goto .ex2_go
                end
            a0 = mnem
            addr.near @a1, _k_ldaxrh
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 0
                a2 = 1
                a3 = 1
                a4 = 1
                    goto .ex2_go
                end
            a0 = mnem
            addr.near @a1, _k_ldarb
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 1
                a2 = 1
                a3 = 1
                a4 = 0
                    goto .ex2_go
                end
            a0 = mnem
            addr.near @a1, _k_ldarh
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 1
                a2 = 1
                a3 = 1
                a4 = 1
                    goto .ex2_go
                end
            a0 = mnem
            addr.near @a1, _k_stlrb
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 1
                a2 = 0
                a3 = 1
                a4 = 0
                    goto .ex2_go
                end
            a0 = mnem
            addr.near @a1, _k_stlrh
            invoke sys.streq
            if r0 ~= 0 then
                a1 = 1
                a2 = 0
                a3 = 1
                a4 = 1
            .ex2_go:
                mem64[stack + frame.aux] = a1               // o2
                mem64[stack + frame.aux2] = a2              // L
                mem64[stack + frame.opc] = a3               // o0
                mem64[stack + frame.sz] = a4                // sz (0,1,9)
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t0 = mem64[o1 + AO_A]
                if t0 ~= 0 then
                    goto .unsup
                end
                a0 = mem64[o1 + AO_E]
                if a0 ~= 0 then
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    r0 |= a1
                    if r0 ~= 0 then
                        goto .unsup
                    end
                end
                t0 = mem64[stack + frame.sz]
                if t0 == 9 then
                    a0 = mem64[o0 + AO_A]
                    if a0 ~= RCLS_X then
                        if a0 ~= RCLS_W then
                            goto .unsup
                        end
                    end
                    invoke is_r64
                    t0 = r0
                    t0 += 2
                else
                    a0 = mem64[o0 + AO_A]
                    if a0 ~= RCLS_W then
                        goto .unsup
                    end
                end
                t0 <<= 30
                movi @a0, 0x081f7c00                        // 0x08000000 | (31<<16) | (31<<10)
                t0 |= a0
                a0 = mem64[stack + frame.aux]
                a0 <<= 23
                t0 |= a0
                a0 = mem64[stack + frame.aux2]
                a0 <<= 22
                t0 |= a0
                a0 = mem64[stack + frame.opc]
                a0 <<= 15
                t0 |= a0
                a0 = mem64[o1 + AO_B]
                a0 <<= 5
                t0 |= a0
                a0 = mem64[o0 + AO_B]
                t0 |= a0
                r1 = t0
                r0 = 1
                goto .ret
            end

            // LDAPR / LDAPRB / LDAPRH (FEAT_LRCPC)
            a0 = mnem
            addr.near @a1, _k_ldapr
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 9
                    goto .ldapr_go
                end
            a0 = mnem
            addr.near @a1, _k_ldaprb
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                    goto .ldapr_go
                end
            a0 = mnem
            addr.near @a1, _k_ldaprh
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 1
            .ldapr_go:
                mem64[stack + frame.sz] = t0
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t0 = mem64[o1 + AO_A]
                if t0 ~= 0 then
                    goto .unsup
                end
                a0 = mem64[o1 + AO_E]
                if a0 ~= 0 then
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    r0 |= a1
                    if r0 ~= 0 then
                        goto .unsup
                    end
                end
                t0 = mem64[stack + frame.sz]
                a0 = mem64[o0 + AO_A]
                if t0 == 9 then
                    if a0 == RCLS_X then
                        t0 = 3
                    else
                        if a0 ~= RCLS_W then
                            goto .unsup
                        end
                        t0 = 2
                    end
                else
                    if a0 ~= RCLS_W then
                        goto .unsup
                    end
                end
                t0 <<= 30
                movi @a0, 0x38bfc000
                t0 |= a0
                a0 = mem64[o1 + AO_B]
                a0 <<= 5
                t0 |= a0
                a0 = mem64[o0 + AO_B]
                t0 |= a0
                r1 = t0
                r0 = 1
                goto .ret
            end

            // LDRAA / LDRAB (FEAT_PAuth)
            a0 = mnem
            addr.near @a1, _k_ldraa
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                goto .ldra_go
            end
            a0 = mnem
            addr.near @a1, _k_ldrab
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 1
            .ldra_go:
                mem64[stack + frame.aux] = t0               // M
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_A]
                if t0 ~= RCLS_X then
                    goto .unsup
                end
                t0 = mem64[o1 + AO_A]
                if t0 >u AMEM_PRE then
                    goto .unsup
                end
                mem64[stack + frame.mode] = t0
                t1 = 0
                a0 = mem64[o1 + AO_E]
                if a0 ~= 0 then
                    invoke expr.eval
                    if a3 == 0 then
                        goto .done
                    end
                    t1 = r0
                end
                a0 = t1
                a0 &= 7
                if a0 ~= 0 then
                    goto .unsup
                end
                t1 >>>= 3                                   // simm10: -512..511
                a0 = -512
                if t1 <s a0 then
                    goto .unsup
                end
                if t1 >s 511 then
                    goto .unsup
                end
                a1 = mem64[o1 + AO_B]                       // Rn
                a2 = mem64[o0 + AO_B]                       // Rt
                a3 = mem64[stack + frame.mode]
                if a3 ~= 0 then
                    if a1 ~= 31 then
                        if a2 == a1 then
                            goto .unsup
                        end
                    end
                end
                movi @t0, 0xf8200400
                a0 = mem64[stack + frame.aux]
                a0 <<= 23
                t0 |= a0
                a0 = t1
                a0 >>= 9
                a0 &= 1
                a0 <<= 22
                t0 |= a0
                t1 &= 0x1ff
                t1 <<= 12
                t0 |= t1
                a3 <<= 11
                t0 |= a3
                a1 <<= 5
                t0 |= a1
                t0 |= a2
                r1 = t0
                r0 = 1
                goto .ret
            end

            // LSE 2-op: st<op>[l][b|h] Rs, [Rn]
            a0 = mnem
            invoke parse_lse_mnem
            if r0 == 4 then
                // a1=opc, a3=R, a4=fixed_sz
                mem64[stack + frame.opc] = a1
                mem64[stack + frame.aux] = a3
                mem64[stack + frame.sz] = a4
                t0 = mem64[o0 + AO_KIND]
                if t0 ~= AOP_REG then
                    goto .unsup
                end
                t0 = mem64[o1 + AO_A]
                if t0 ~= 0 then
                    goto .unsup
                end
                t0 = mem64[o1 + AO_E]
                if t0 ~= 0 then
                    goto .unsup
                end
                t0 = mem64[o0 + AO_A]
                a1 = mem64[stack + frame.sz]
                if a1 == 9 then
                    if t0 == RCLS_X then
                        a1 = 3
                    else
                        if t0 ~= RCLS_W then
                            goto .unsup
                        end
                        a1 = 2
                    end
                else
                    if t0 ~= RCLS_W then
                        goto .unsup
                    end
                end
                a1 <<= 30
                movi @a0, 0x3820001f                        // 0x38200000 | 31
                a1 |= a0
                a0 = mem64[stack + frame.aux]
                a0 <<= 22
                a1 |= a0
                a0 = mem64[o0 + AO_B]
                a0 <<= 16
                a1 |= a0
                a0 = mem64[stack + frame.opc]
                a0 <<= 12
                a1 |= a0
                a0 = mem64[o1 + AO_B]
                a0 <<= 5
                a1 |= a0
                r1 := a1
                r0 = 1
                goto .ret
            end

            // ==== Single Loads & Stores (_ls_tbl) ====
            addr.near @t0, _ls_tbl
            mem64[stack + frame.aux] = t0
            a1 = mem64[t0]
            while a1 ~= 0 do
                a0 = mnem
                invoke sys.streq
                if r0 ~= 0 then
                    goto .lsfound
                end
                t0 = mem64[stack + frame.aux]
                t0 += 24
                mem64[stack + frame.aux] = t0
                a1 = mem64[t0]
            end
            goto .unmatched

        .lsfound:
            t0 = mem64[o0 + AO_A]
            if t0 ~= RCLS_X then
                if t0 ~= RCLS_W then
                    goto .unsup
                end
            end
            a0 = t0
            invoke is_r64
            t1 = r0                                         // r64
            a0 = mem64[stack + frame.aux]
            a1 = mem64[a0 + 8]                              // sz
            a2 = mem64[a0 + 16]
            a3 = a2
            a3 >>= 8                                        // unscaled_only
            a2 &= 255                                       // opc
            if a1 == 9 then
                a1 = t1
                a1 += 2
            else
                if a2 == 9 then
                    a2 = 3
                    a2 -= t1                                // r64 ? 2 : 3
                else
                    if a2 == 2 then
                        if t1 == 0 then
                            goto .unsup
                        end     // ldrsw/ldursw require X
                    else
                        if t1 ~= 0 then
                            goto .unsup
                        end     // ldrb/strb/ldrh/strh require W
                    end
                end
            end
            mem64[stack + frame.sz] = a1
            mem64[stack + frame.opc] = a2
            mem64[stack + frame.unsc] = a3
            t0 = mem64[o1 + AO_A]                           // mem_mode
            mem64[stack + frame.mode] = t0
            t1 = mem64[o1 + AO_B]                           // rn
            mem64[stack + frame.rn] = t1
            t1 = mem64[o0 + AO_B]                           // rt
            mem64[stack + frame.rt] = t1
            if a3 ~= 0 then
                if t0 ~= 0 then
                    goto .unsup
                end             // ldur*/stur*/ldtr*/sttr* allow AMEM_OFF only
            end
            if t0 == AMEM_REG then
                goto .ls_reg
            end

            t1 = 0                                          // off
            a0 = mem64[o1 + AO_E]
            if a0 ~= 0 then
                invoke expr.eval
                if a3 == 0 then
                    goto .done
                end
                t1 = r0
                mem64[stack + frame.off] = t1
                // Check explicit lo12(sym) / got_lo12(sym) on scalar ldr/str unsigned offset
                t0 = mem64[state + kyogre.ST_EV_ROP]
                if t0 ~= 0 then
                    a0 = mem64[state + kyogre.ST_OUT_FMT]
                    if a0 ~= kyogre.FMT_ELF64_OBJ then
                        goto .unsup
                    end
                    a0 = mem64[stack + frame.mode]
                    if a0 ~= 0 then
                        goto .unsup
                    end
                    a0 = mem64[stack + frame.unsc]
                    if a0 ~= 0 then
                        goto .unsup
                    end
                    a2 = mem64[state + kyogre.ST_EV_RSYM]
                    if a2 <s 0 then
                        goto .unsup
                    end
                    a4 = mem64[stack + frame.sz]
                    if t0 == kyogre.RELOC_OP_LO12 then
                        if a4 == 0 then
                            a1 = elf64_obj.R_AARCH64_LDST8_ABS_LO12_NC
                        else
                            if a4 == 1 then
                                a1 = elf64_obj.R_AARCH64_LDST16_ABS_LO12_NC
                            else
                                if a4 == 2 then
                                    a1 = elf64_obj.R_AARCH64_LDST32_ABS_LO12_NC
                                else
                                    a1 = elf64_obj.R_AARCH64_LDST64_ABS_LO12_NC
                                end
                            end
                        end
                    else
                        if t0 ~= kyogre.RELOC_OP_GOT_LO12 then
                            goto .unsup
                        end
                        if a4 ~= 3 then
                            goto .unsup
                        end
                        a0 = mem64[stack + frame.opc]
                        if a0 ~= 1 then
                            goto .unsup
                        end
                        a1 = elf64_obj.R_AARCH64_LD64_GOT_LO12_NC
                    end
                    a0 = mem64[state + kyogre.ST_CUR_STMT_OFF]
                    a3 = mem64[state + kyogre.ST_EV_RADD]
                    invoke core.emit_obj_reloc
                    t0 = mem64[stack + frame.sz]
                    t0 <<= 30
                    movi @a0, 0x39000000
                    t0 |= a0
                    a0 = mem64[stack + frame.opc]
                    a0 <<= 22
                    t0 |= a0
                    a0 = mem64[stack + frame.rn]
                    a0 <<= 5
                    t0 |= a0
                    a0 = mem64[stack + frame.rt]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
                t0 = mem64[state + kyogre.ST_EV_RSYM]
                if t0 >=s 0 then
                    goto .unsup
                end
                t1 = mem64[stack + frame.off]
            end

            t0 = mem64[stack + frame.mode]
            if t0 == AMEM_PRE then
                goto .ls_prepost
            end
            if t0 == AMEM_POST then
                goto .ls_prepost
            end
            // Offset mode: try unsigned scaled if !unscaled_only
            a0 = mem64[stack + frame.unsc]
            if a0 == 0 then
                if t1 >=s 0 then
                    a1 = mem64[stack + frame.sz]
                    if a1 == 0 then
                        a2 = t1
                    else
                        if a1 == 1 then
                            a3 = t1
                            a3 &= 1
                            if a3 ~= 0 then
                                goto .ls_unsc
                            end
                            a2 = t1
                            a2 >>= 1
                        else
                            if a1 == 2 then
                                a3 = t1
                                a3 &= 3
                                if a3 ~= 0 then
                                    goto .ls_unsc
                                end
                                a2 = t1
                                a2 >>= 2
                            else
                                a3 = t1
                                a3 &= 7
                                if a3 ~= 0 then
                                    goto .ls_unsc
                                end
                                a2 = t1
                                a2 >>= 3
                            end
                        end
                    end
                    if a2 >u 4095 then
                        goto .unsup
                    end
                    t0 = a1
                    t0 <<= 30
                    movi @a0, 0x39000000
                    t0 |= a0
                    a0 = mem64[stack + frame.opc]
                    a0 <<= 22
                    t0 |= a0
                    a2 <<= 10
                    t0 |= a2
                    a0 = mem64[stack + frame.rn]
                    a0 <<= 5
                    t0 |= a0
                    a0 = mem64[stack + frame.rt]
                    t0 |= a0
                    r1 = t0
                    r0 = 1
                    goto .ret
                end
            end

        .ls_unsc:
            a2 = 0                                          // mode = 0 (unscaled)
            a0 = mem64[stack + frame.unsc]
            if a0 == 2 then
                a2 = 2                                      // mode = 2 (unprivileged ldtr*/sttr*)
            end
            goto .ls_9bit

        .ls_prepost:
            // Constrained unpredictable: writeback with Rt == Rn (when Rn != 31)
            a0 = mem64[stack + frame.rn]
            if a0 ~= 31 then
                a1 = mem64[stack + frame.rt]
                if a1 == a0 then
                    goto .unsup
                end
            end
            if t0 == AMEM_PRE then
                a2 = 3
            else
                a2 = 1
            end

        .ls_9bit:
            a0 = -256
            if t1 <s a0 then
                goto .unsup
            end
            if t1 >s 255 then
                goto .unsup
            end
            t1 &= 0x1ff
            t0 = mem64[stack + frame.sz]
            t0 <<= 30
            movi @a0, 0x38000000
            t0 |= a0
            a0 = mem64[stack + frame.opc]
            a0 <<= 22
            t0 |= a0
            t1 <<= 12
            t0 |= t1
            a2 <<= 10
            t0 |= a2
            a0 = mem64[stack + frame.rn]
            a0 <<= 5
            t0 |= a0
            a0 = mem64[stack + frame.rt]
            t0 |= a0
            r1 = t0
            r0 = 1
            goto .ret

        .ls_reg:
            a0 = mem64[o1 + AO_C]                           // idx cls
            invoke is_r64
            mem64[stack + frame.idx64] = r0
            t0 = r0
            t0 += 2                                         // opt = idx64 ? 3 : 2
            mem64[stack + frame.opt] = t0
            t1 = 0                                          // S = 0
            a0 = mem64[o1 + AO_F]                           // mem_mod_kind
            if a0 == 0 then
                a1 = mem64[stack + frame.idx64]
                if a1 == 0 then
                    goto .unsup                             // [Xn, Wm] without extend is invalid
                end
                goto .ls_reg_em
            end
            if a0 == AMOD_LSL then
                a1 = mem64[stack + frame.idx64]
                if a1 == 0 then
                    goto .unsup                             // lsl requires X index
                end
                a1 = mem64[o1 + AO_G]
                if a1 == 0 then
                    goto .unsup                             // lsl requires explicit shift amount
                end
            else
                invoke mod_to_ext
                if r0 <s 0 then
                    goto .unsup
                end
                mem64[stack + frame.opt] = r0
                a1 = mem64[stack + frame.idx64]
                // Validate extend option: only uxtw(2)/sxtw(6) with W idx, or sxtx(7) with X idx
                if r0 == 2 then
                    if a1 ~= 0 then
                        goto .unsup
                    end
                else
                    if r0 == 6 then
                        if a1 ~= 0 then
                            goto .unsup
                        end
                    else
                        if r0 ~= 7 then
                            goto .unsup
                        end
                        if a1 == 0 then
                            goto .unsup
                        end
                    end
                end
            end
            a0 = mem64[o1 + AO_G]
            t1 = 0
            if a0 ~= 0 then
                invoke expr.eval
                if a3 == 0 then
                    goto .done
                end
                a1 = mem64[stack + frame.sz]
                if a1 == 0 then
                    if r0 ~= 0 then
                        goto .unsup
                    end
                    t1 = 1                                  // byte reg-offset: explicit #0 encodes S=1
                else
                    if r0 == 0 then
                        t1 = 0
                    else
                        if r0 ~= a1 then
                            goto .unsup
                        end
                        t1 = 1
                    end
                end
            end
        .ls_reg_em:
            t0 = mem64[stack + frame.sz]
            t0 <<= 30
            movi @a0, 0x38200800                            // 0x38200000 | (2<<10)
            t0 |= a0
            a0 = mem64[stack + frame.opc]
            a0 <<= 22
            t0 |= a0
            a0 = mem64[o1 + AO_D]                           // rm
            a0 <<= 16
            t0 |= a0
            a0 = mem64[stack + frame.opt]
            a0 <<= 13
            t0 |= a0
            t1 <<= 12
            t0 |= t1
            a0 = mem64[stack + frame.rn]
            a0 <<= 5
            t0 |= a0
            a0 = mem64[stack + frame.rt]
            t0 |= a0
            r1 = t0
            r0 = 1
            goto .ret

        .unmatched:
            r0 = 0
            r1 = 0
            goto .ret
        .unsup:
            r0 = -1
            r1 = 0
            goto .ret
        .done:
            r0 = 2
            r1 = 0
        .ret:
        end
        ret
    end

align 4
// ---- Main AArch64 Statement Encoder ----
// encode_stmt(arg0=Stmt*)
encode_stmt:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let stmt @ abi.s0, insn @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            stmt = a0

            // Set up evaluation environment from Stmt*
            t0 = mem64[stmt + kyogre.SN_MOD]
            mem64[state + kyogre.ST_CUR_MOD] = t0
            t0 = mem64[stmt + kyogre.SN_SCOPE]
            mem64[state + kyogre.ST_CUR_SCOPE] = t0
            t0 = mem64[state + kyogre.ST_ORG]
            t1 = mem64[stmt + kyogre.SN_OFFSET]
            t0 += t1
            mem64[state + kyogre.ST_CUR_DOLLAR] = t0

            insn = mem64[stmt + kyogre.SN_ARG1]

            // ==== 0. FP & NEON (AdvSIMD) ====
            a0 = stmt
            a1 = insn
            invoke a64_simd.try_encode
            if r0 ~= 0 then
                if a1 == 0 then
                    goto .done
                end
                a0 = a2
                invoke sys.out_push_u32
                goto .done
            end

            // ==== 1..4c. Zero-op, barriers, hint/sync, exceptions, mrs/msr, sysop, sys/sysl ====
            a0 = insn
            invoke enc_sys_misc
            if r0 ~= 0 then
                goto .dispatch_res
            end

            // ==== 5..6. Branches, setf8/16, 1-op PAuth, adr/adrp ====
            a0 = insn
            invoke enc_branch_adr
            if r0 ~= 0 then
                goto .dispatch_res
            end

            // ==== 7. MOV / MOVZ / MOVN / MOVK / MVN ====
            a0 = insn
            invoke enc_mov
            if r0 ~= 0 then
                goto .dispatch_res
            end

            // ==== 8..9. ADD/SUB/CMP/NEG/ADC/SBC & Logical ====
            a0 = insn
            invoke enc_addsub_logic
            if r0 ~= 0 then
                goto .dispatch_res
            end

            // ==== 10..10b. Shifts, div/mul/madd/crc/pacga/bfc/rmif/extr, 1-src, bitfield ====
            a0 = insn
            invoke enc_shift_dp
            if r0 ~= 0 then
                goto .dispatch_res
            end

            // ==== 11. Conditional select / cset / ccmp ====
            a0 = insn
            invoke enc_cond_sel
            if r0 ~= 0 then
                goto .dispatch_res
            end

            // ==== 12a. Pair / Exclusive / LSE 3-op & 5-op ====
            a0 = insn
            invoke enc_ldst_pair_excl
            if r0 ~= 0 then
                goto .dispatch_res
            end

            // ==== 12b. PRFM / Literal / 2-op Excl+LSE / Single LDR/STR ====
            a0 = insn
            invoke enc_ldst_single
            if r0 == 0 then
                goto .unsup
            end

        .dispatch_res:
            if r0 == 1 then
                a0 = r1
                invoke sys.out_push_u32
                goto .done
            end
            if r0 == 2 then
                goto .done
            end

        .unsup:
            a0 = mem64[insn + AI_FILE]
            a1 = mem64[insn + AI_LINE]
            addr.near @a2, _m_unsup
            invoke sys.diag_err
        .done:
        end
        ret
    end

// ---- Tables & String Constants ----
_k_nop:     byte "nop", 0
_k_yield:   byte "yield", 0
_k_wfe:     byte "wfe", 0
_k_wfi:     byte "wfi", 0
_k_sev:     byte "sev", 0
_k_sevl:    byte "sevl", 0
_k_ret:     byte "ret", 0
_k_eret:    byte "eret", 0
_k_isb:     byte "isb", 0
_k_clrex:   byte "clrex", 0
_k_ssbb:    byte "ssbb", 0
_k_pssbb:   byte "pssbb", 0
_k_dmb:     byte "dmb", 0
_k_dsb:     byte "dsb", 0
_k_svc:     byte "svc", 0
_k_hvc:     byte "hvc", 0
_k_smc:     byte "smc", 0
_k_brk:     byte "brk", 0
_k_hlt:     byte "hlt", 0
_k_mrs:     byte "mrs", 0
_k_msr:     byte "msr", 0
_k_spsel:   byte "spsel", 0
_k_daifset: byte "daifset", 0
_k_daifclr: byte "daifclr", 0
_k_b:       byte "b", 0
_k_bl:      byte "bl", 0
_k_br:      byte "br", 0
_k_blr:     byte "blr", 0
_k_cbz:     byte "cbz", 0
_k_cbnz:    byte "cbnz", 0
_k_tbz:     byte "tbz", 0
_k_tbnz:    byte "tbnz", 0
_k_adr:     byte "adr", 0
_k_adrp:    byte "adrp", 0
_k_mov:     byte "mov", 0
_k_movn:    byte "movn", 0
_k_movz:    byte "movz", 0
_k_movk:    byte "movk", 0
_k_mvn:     byte "mvn", 0
_k_add:     byte "add", 0
_k_adds:    byte "adds", 0
_k_sub:     byte "sub", 0
_k_subs:    byte "subs", 0
_k_cmp:     byte "cmp", 0
_k_cmn:     byte "cmn", 0
_k_neg:     byte "neg", 0
_k_negs:    byte "negs", 0
_k_adc:     byte "adc", 0
_k_adcs:    byte "adcs", 0
_k_sbc:     byte "sbc", 0
_k_sbcs:    byte "sbcs", 0
_k_and:     byte "and", 0
_k_bic:     byte "bic", 0
_k_orr:     byte "orr", 0
_k_orn:     byte "orn", 0
_k_eor:     byte "eor", 0
_k_eon:     byte "eon", 0
_k_ands:    byte "ands", 0
_k_bics:    byte "bics", 0
_k_tst:     byte "tst", 0
_k_lsl:     byte "lsl", 0
_k_lsr:     byte "lsr", 0
_k_asr:     byte "asr", 0
_k_ror:     byte "ror", 0
_k_udiv:    byte "udiv", 0
_k_sdiv:    byte "sdiv", 0
_k_mul:     byte "mul", 0
_k_mneg:    byte "mneg", 0
_k_madd:    byte "madd", 0
_k_msub:    byte "msub", 0
_k_umulh:   byte "umulh", 0
_k_smulh:   byte "smulh", 0
_k_rbit:    byte "rbit", 0
_k_rev16:   byte "rev16", 0
_k_rev32:   byte "rev32", 0
_k_rev:     byte "rev", 0
_k_clz:     byte "clz", 0
_k_cls:     byte "cls", 0
_k_sxtb:    byte "sxtb", 0
_k_sxth:    byte "sxth", 0
_k_sxtw:    byte "sxtw", 0
_k_uxtb:    byte "uxtb", 0
_k_uxth:    byte "uxth", 0
_k_sbfm:    byte "sbfm", 0
_k_bfm:     byte "bfm", 0
_k_ubfm:    byte "ubfm", 0
_k_sbfx:    byte "sbfx", 0
_k_ubfx:    byte "ubfx", 0
_k_sbfiz:   byte "sbfiz", 0
_k_ubfiz:   byte "ubfiz", 0
_k_bfi:     byte "bfi", 0
_k_bfxil:   byte "bfxil", 0
_k_csel:    byte "csel", 0
_k_csinc:   byte "csinc", 0
_k_csinv:   byte "csinv", 0
_k_csneg:   byte "csneg", 0
_k_cset:    byte "cset", 0
_k_csetm:   byte "csetm", 0
_k_cinc:    byte "cinc", 0
_k_cinv:    byte "cinv", 0
_k_cneg:    byte "cneg", 0
_k_ccmp:    byte "ccmp", 0
_k_ccmn:    byte "ccmn", 0
_k_ldp:     byte "ldp", 0
_k_stp:     byte "stp", 0
_k_ldpsw:   byte "ldpsw", 0
_k_ldnp:    byte "ldnp", 0
_k_stnp:    byte "stnp", 0
_k_ldr:     byte "ldr", 0
_k_str:     byte "str", 0
_k_ldrb:    byte "ldrb", 0
_k_strb:    byte "strb", 0
_k_ldrh:    byte "ldrh", 0
_k_strh:    byte "strh", 0
_k_ldrsb:   byte "ldrsb", 0
_k_ldrsh:   byte "ldrsh", 0
_k_ldrsw:   byte "ldrsw", 0
_k_ldur:    byte "ldur", 0
_k_stur:    byte "stur", 0
_k_ldurb:   byte "ldurb", 0
_k_sturb:   byte "sturb", 0
_k_ldurh:   byte "ldurh", 0
_k_sturh:   byte "sturh", 0
_k_ldursb:  byte "ldursb", 0
_k_ldursh:  byte "ldursh", 0
_k_ldursw:  byte "ldursw", 0
_k_ldxr:    byte "ldxr", 0
_k_stxr:    byte "stxr", 0
_k_ldaxr:   byte "ldaxr", 0
_k_stlxr:   byte "stlxr", 0
_k_ldar:    byte "ldar", 0
_k_stlr:    byte "stlr", 0
_k_drps:    byte "drps", 0
_k_dcps1:   byte "dcps1", 0
_k_dcps2:   byte "dcps2", 0
_k_dcps3:   byte "dcps3", 0
_k_hint:    byte "hint", 0
_k_udf:     byte "udf", 0
_k_sys:     byte "sys", 0
_k_sysl:    byte "sysl", 0
_k_prfm:    byte "prfm", 0
_k_prfum:   byte "prfum", 0
_k_bti:     byte "bti", 0
_k_psb:     byte "psb", 0
_k_tsb:     byte "tsb", 0
_k_csync:   byte "csync", 0
_k_bti_r:   byte "r", 0
_k_bti_c:   byte "c", 0
_k_bti_j:   byte "j", 0
_k_bti_jc:  byte "jc", 0
_k_sb:      byte "sb", 0
_k_csdb:    byte "csdb", 0
_k_esb:     byte "esb", 0
_k_dgh:     byte "dgh", 0
_k_cfinv:   byte "cfinv", 0
_k_axflag:  byte "axflag", 0
_k_xaflag:  byte "xaflag", 0
_k_rmif:    byte "rmif", 0
_k_setf8:   byte "setf8", 0
_k_setf16:  byte "setf16", 0
_k_wfet:    byte "wfet", 0
_k_wfit:    byte "wfit", 0
_k_sttrb:   byte "sttrb", 0
_k_ldtrb:   byte "ldtrb", 0
_k_ldtrsb:  byte "ldtrsb", 0
_k_sttrh:   byte "sttrh", 0
_k_ldtrh:   byte "ldtrh", 0
_k_ldtrsh:  byte "ldtrsh", 0
_k_sttr:    byte "sttr", 0
_k_ldtr:    byte "ldtr", 0
_k_ldtrsw:  byte "ldtrsw", 0
_k_ngc:     byte "ngc", 0
_k_ngcs:    byte "ngcs", 0
_k_lslv:    byte "lslv", 0
_k_lsrv:    byte "lsrv", 0
_k_asrv:    byte "asrv", 0
_k_rorv:    byte "rorv", 0
_k_extr:    byte "extr", 0
_k_smull:   byte "smull", 0
_k_umull:   byte "umull", 0
_k_smnegl:  byte "smnegl", 0
_k_umnegl:  byte "umnegl", 0
_k_smaddl:  byte "smaddl", 0
_k_umaddl:  byte "umaddl", 0
_k_smsubl:  byte "smsubl", 0
_k_umsubl:  byte "umsubl", 0
_k_ldxrb:   byte "ldxrb", 0
_k_ldxrh:   byte "ldxrh", 0
_k_stxrb:   byte "stxrb", 0
_k_stxrh:   byte "stxrh", 0
_k_ldaxrb:  byte "ldaxrb", 0
_k_ldaxrh:  byte "ldaxrh", 0
_k_stlxrb:  byte "stlxrb", 0
_k_stlxrh:  byte "stlxrh", 0
_k_ldarb:   byte "ldarb", 0
_k_ldarh:   byte "ldarh", 0
_k_stlrb:   byte "stlrb", 0
_k_stlrh:   byte "stlrh", 0
_k_ldxp:    byte "ldxp", 0
_k_ldaxp:   byte "ldaxp", 0
_k_stxp:    byte "stxp", 0
_k_stlxp:   byte "stlxp", 0
_k_bfc:     byte "bfc", 0
_k_pacga:   byte "pacga", 0
_k_ldapr:   byte "ldapr", 0
_k_ldaprb:  byte "ldaprb", 0
_k_ldaprh:  byte "ldaprh", 0
_k_ldraa:   byte "ldraa", 0
_k_ldrab:   byte "ldrab", 0
_k_crc32b:  byte "crc32b", 0
_k_crc32h:  byte "crc32h", 0
_k_crc32w:  byte "crc32w", 0
_k_crc32x:  byte "crc32x", 0
_k_crc32cb: byte "crc32cb", 0
_k_crc32ch: byte "crc32ch", 0
_k_crc32cw: byte "crc32cw", 0
_k_crc32cx: byte "crc32cx", 0
_k_xpaclri:   byte "xpaclri", 0
_k_pacia1716: byte "pacia1716", 0
_k_pacib1716: byte "pacib1716", 0
_k_autia1716: byte "autia1716", 0
_k_autib1716: byte "autib1716", 0
_k_paciaz:    byte "paciaz", 0
_k_paciasp:   byte "paciasp", 0
_k_pacibz:    byte "pacibz", 0
_k_pacibsp:   byte "pacibsp", 0
_k_autiaz:    byte "autiaz", 0
_k_autiasp:   byte "autiasp", 0
_k_autibz:    byte "autibz", 0
_k_autibsp:   byte "autibsp", 0
_k_retaa:     byte "retaa", 0
_k_retab:     byte "retab", 0
_k_eretaa:    byte "eretaa", 0
_k_eretab:    byte "eretab", 0
_k_braaz:     byte "braaz", 0
_k_brabz:     byte "brabz", 0
_k_blraaz:    byte "blraaz", 0
_k_blrabz:    byte "blrabz", 0
_k_braa:      byte "braa", 0
_k_brab:      byte "brab", 0
_k_blraa:     byte "blraa", 0
_k_blrab:     byte "blrab", 0
_k_pacia:     byte "pacia", 0
_k_pacib:     byte "pacib", 0
_k_pacda:     byte "pacda", 0
_k_pacdb:     byte "pacdb", 0
_k_autia:     byte "autia", 0
_k_autib:     byte "autib", 0
_k_autda:     byte "autda", 0
_k_autdb:     byte "autdb", 0
_k_paciza:    byte "paciza", 0
_k_pacizb:    byte "pacizb", 0
_k_pacdza:    byte "pacdza", 0
_k_pacdzb:    byte "pacdzb", 0
_k_autiza:    byte "autiza", 0
_k_autizb:    byte "autizb", 0
_k_autdza:    byte "autdza", 0
_k_autdzb:    byte "autdzb", 0
_k_xpaci:     byte "xpaci", 0
_k_xpacd:     byte "xpacd", 0
_m_unsup:   byte "unknown or unsupported AArch64 instruction/operand form", 0

align 8
_zero_tbl:
    qword _k_nop,   0xd503201f
    qword _k_yield, 0xd503203f
    qword _k_wfe,   0xd503205f
    qword _k_wfi,   0xd503207f
    qword _k_sev,   0xd503209f
    qword _k_sevl,  0xd50320bf
    qword _k_ret,   0xd65f03c0
    qword _k_eret,  0xd69f03e0
    qword _k_drps,  0xd6bf03e0
    qword _k_dcps1, 0xd4a00001
    qword _k_dcps2, 0xd4a00002
    qword _k_dcps3, 0xd4a00003
    qword _k_isb,   0xd5033fdf
    qword _k_clrex, 0xd5033f5f
    qword _k_ssbb,  0xd503309f
    qword _k_pssbb, 0xd503349f
    qword _k_xpaclri,   0xd50320ff
    qword _k_pacia1716, 0xd503211f
    qword _k_pacib1716, 0xd503215f
    qword _k_autia1716, 0xd503219f
    qword _k_autib1716, 0xd50321df
    qword _k_paciaz,    0xd503231f
    qword _k_paciasp,   0xd503233f
    qword _k_pacibz,    0xd503235f
    qword _k_pacibsp,   0xd503237f
    qword _k_autiaz,    0xd503239f
    qword _k_autiasp,   0xd50323bf
    qword _k_autibz,    0xd50323df
    qword _k_autibsp,   0xd50323ff
    qword _k_retaa,     0xd65f0bff
    qword _k_retab,     0xd65f0fff
    qword _k_eretaa,    0xd69f0bff
    qword _k_eretab,    0xd69f0fff
    qword _k_bti,       0xd503241f
    qword _k_sb,        0xd50330ff
    qword _k_csdb,      0xd503229f
    qword _k_esb,       0xd503221f
    qword _k_dgh,       0xd50320df
    qword _k_cfinv,     0xd500401f
    qword _k_axflag,    0xd500405f
    qword _k_xaflag,    0xd500403f
    qword 0, 0

_pauth1_tbl:
    qword _k_braaz,  0xd61f081f, 5
    qword _k_brabz,  0xd61f0c1f, 5
    qword _k_blraaz, 0xd63f081f, 5
    qword _k_blrabz, 0xd63f0c1f, 5
    qword _k_paciza, 0xdac123e0, 0
    qword _k_pacizb, 0xdac127e0, 0
    qword _k_pacdza, 0xdac12be0, 0
    qword _k_pacdzb, 0xdac12fe0, 0
    qword _k_autiza, 0xdac133e0, 0
    qword _k_autizb, 0xdac137e0, 0
    qword _k_autdza, 0xdac13be0, 0
    qword _k_autdzb, 0xdac13fe0, 0
    qword _k_xpaci,  0xdac143e0, 0
    qword _k_xpacd,  0xdac147e0, 0
    qword _k_wfet,   0xd5031000, 0
    qword _k_wfit,   0xd5031020, 0
    qword 0, 0, 0

_pauth2_tbl:
    qword _k_pacia, 0xdac10000, 0
    qword _k_pacib, 0xdac10400, 0
    qword _k_pacda, 0xdac10800, 0
    qword _k_pacdb, 0xdac10c00, 0
    qword _k_autia, 0xdac11000, 0
    qword _k_autib, 0xdac11400, 0
    qword _k_autda, 0xdac11800, 0
    qword _k_autdb, 0xdac11c00, 0
    qword _k_braa,  0xd71f0800, 1
    qword _k_brab,  0xd71f0c00, 1
    qword _k_blraa, 0xd73f0800, 1
    qword _k_blrab, 0xd73f0c00, 1
    qword 0, 0, 0

_crc_tbl:
    qword _k_crc32b,  0x1ac04000
    qword _k_crc32h,  0x1ac04400
    qword _k_crc32w,  0x1ac04800
    qword _k_crc32x,  0x9ac04c00
    qword _k_crc32cb, 0x1ac05000
    qword _k_crc32ch, 0x1ac05400
    qword _k_crc32cw, 0x1ac05800
    qword _k_crc32cx, 0x9ac05c00
    qword 0, 0

_exc_tbl:
    qword _k_svc,   0xd4000001
    qword _k_hvc,   0xd4000002
    qword _k_smc,   0xd4000003
    qword _k_brk,   0xd4200000
    qword _k_hlt,   0xd4400000
    qword _k_dcps1, 0xd4a00001
    qword _k_dcps2, 0xd4a00002
    qword _k_dcps3, 0xd4a00003
    qword 0, 0

_log_tbl:
    qword _k_and,  0, 0
    qword _k_bic,  0, 1
    qword _k_orr,  1, 0
    qword _k_orn,  1, 1
    qword _k_eor,  2, 0
    qword _k_eon,  2, 1
    qword _k_ands, 3, 0
    qword _k_bics, 3, 1
    qword _k_tst,  3, 2
    qword 0, 0, 0

_ls_tbl:
    qword _k_strb,  0, 0
    qword _k_ldrb,  0, 1
    qword _k_ldrsb, 0, 9
    qword _k_strh,  1, 0
    qword _k_ldrh,  1, 1
    qword _k_ldrsh, 1, 9
    qword _k_str,   9, 0
    qword _k_ldr,   9, 1
    qword _k_ldrsw, 2, 2
    qword _k_sturb, 0, 0x100
    qword _k_ldurb, 0, 0x101
    qword _k_ldursb, 0, 0x109
    qword _k_sturh, 1, 0x100
    qword _k_ldurh, 1, 0x101
    qword _k_ldursh, 1, 0x109
    qword _k_stur,  9, 0x100
    qword _k_ldur,  9, 0x101
    qword _k_ldursw, 2, 0x102
    qword _k_sttrb, 0, 0x200
    qword _k_ldtrb, 0, 0x201
    qword _k_ldtrsb, 0, 0x209
    qword _k_sttrh, 1, 0x200
    qword _k_ldtrh, 1, 0x201
    qword _k_ldtrsh, 1, 0x209
    qword _k_sttr,  9, 0x200
    qword _k_ldtr,  9, 0x201
    qword _k_ldtrsw, 2, 0x202
    qword 0, 0, 0

_bf_tbl:
    qword _k_sbfm,  (0<<8)|0
    qword _k_bfm,   (0<<8)|1
    qword _k_ubfm,  (0<<8)|2
    qword _k_sbfx,  (1<<8)|0
    qword _k_bfxil, (1<<8)|1
    qword _k_ubfx,  (1<<8)|2
    qword _k_sbfiz, (2<<8)|0
    qword _k_bfi,   (2<<8)|1
    qword _k_ubfiz, (2<<8)|2
    qword 0, 0

align 8
a64_sysop_tbl:
    qword .k_ic,   .so_ialluis,    0xd508711f, 0
    qword .k_ic,   .so_iallu,      0xd508751f, 0
    qword .k_ic,   .so_ivau,       0xd50b7520, 1
    qword .k_dc,   .so_zva,        0xd50b7420, 1
    qword .k_dc,   .so_ivac,       0xd5087620, 1
    qword .k_dc,   .so_isw,        0xd5087640, 1
    qword .k_dc,   .so_cvac,       0xd50b7a20, 1
    qword .k_dc,   .so_csw,        0xd5087a40, 1
    qword .k_dc,   .so_cvau,       0xd50b7b20, 1
    qword .k_dc,   .so_civac,      0xd50b7e20, 1
    qword .k_dc,   .so_cisw,       0xd5087e40, 1
    qword .k_tlbi, .so_vmalle1,    0xd508871f, 0
    qword .k_tlbi, .so_vmalle1is,  0xd508831f, 0
    qword .k_tlbi, .so_vmalle1os,  0xd508811f, 0
    qword .k_tlbi, .so_alle1,      0xd50c879f, 0
    qword .k_tlbi, .so_alle1is,    0xd50c839f, 0
    qword .k_tlbi, .so_alle2,      0xd50c871f, 0
    qword .k_tlbi, .so_alle2is,    0xd50c831f, 0
    qword .k_tlbi, .so_alle3,      0xd50e871f, 0
    qword .k_tlbi, .so_alle3is,    0xd50e831f, 0
    qword .k_tlbi, .so_vmalls12e1,   0xd50c87df, 0
    qword .k_tlbi, .so_vmalls12e1is, 0xd50c83df, 0
    qword .k_tlbi, .so_vae1,       0xd5088720, 1
    qword .k_tlbi, .so_vae1is,     0xd5088320, 1
    qword .k_tlbi, .so_aside1,     0xd5088740, 1
    qword .k_tlbi, .so_aside1is,   0xd5088340, 1
    qword .k_tlbi, .so_vaae1,      0xd5088760, 1
    qword .k_tlbi, .so_vaae1is,    0xd5088360, 1
    qword .k_tlbi, .so_vale1,      0xd50887a0, 1
    qword .k_tlbi, .so_vale1is,    0xd50883a0, 1
    qword .k_tlbi, .so_vaale1,     0xd50887e0, 1
    qword .k_tlbi, .so_vaale1is,   0xd50883e0, 1
    qword .k_tlbi, .so_vae2,       0xd50c8720, 1
    qword .k_tlbi, .so_vae2is,     0xd50c8320, 1
    qword .k_tlbi, .so_vale2,      0xd50c87a0, 1
    qword .k_tlbi, .so_vale2is,    0xd50c83a0, 1
    qword .k_tlbi, .so_vae3,       0xd50e8720, 1
    qword .k_tlbi, .so_vae3is,     0xd50e8320, 1
    qword .k_tlbi, .so_vale3,      0xd50e87a0, 1
    qword .k_tlbi, .so_vale3is,    0xd50e83a0, 1
    qword .k_tlbi, .so_ipas2e1,    0xd50c8420, 1
    qword .k_tlbi, .so_ipas2e1is,  0xd50c8020, 1
    qword .k_tlbi, .so_ipas2le1,   0xd50c84a0, 1
    qword .k_tlbi, .so_ipas2le1is, 0xd50c80a0, 1
    qword .k_at,   .so_s1e1r,      0xd5087800, 1
    qword .k_at,   .so_s1e1w,      0xd5087820, 1
    qword .k_at,   .so_s1e0r,      0xd5087840, 1
    qword .k_at,   .so_s1e0w,      0xd5087860, 1
    qword .k_at,   .so_s1e2r,      0xd50c7800, 1
    qword .k_at,   .so_s1e2w,      0xd50c7820, 1
    qword .k_at,   .so_s12e1r,     0xd50c7880, 1
    qword .k_at,   .so_s12e1w,     0xd50c78a0, 1
    qword .k_at,   .so_s12e0r,     0xd50c78c0, 1
    qword .k_at,   .so_s12e0w,     0xd50c78e0, 1
    qword .k_at,   .so_s1e3r,      0xd50e7800, 1
    qword .k_at,   .so_s1e3w,      0xd50e7820, 1
    qword 0, 0, 0, 0
.k_ic:      byte "ic", 0
.k_dc:      byte "dc", 0
.k_tlbi:    byte "tlbi", 0
.k_at:      byte "at", 0
.so_ialluis:    byte "ialluis", 0
.so_iallu:      byte "iallu", 0
.so_ivau:       byte "ivau", 0
.so_zva:        byte "zva", 0
.so_ivac:       byte "ivac", 0
.so_isw:        byte "isw", 0
.so_cvac:       byte "cvac", 0
.so_csw:        byte "csw", 0
.so_cvau:       byte "cvau", 0
.so_civac:      byte "civac", 0
.so_cisw:       byte "cisw", 0
.so_vmalle1:    byte "vmalle1", 0
.so_vmalle1is:  byte "vmalle1is", 0
.so_vmalle1os:  byte "vmalle1os", 0
.so_alle1:      byte "alle1", 0
.so_alle1is:    byte "alle1is", 0
.so_alle2:      byte "alle2", 0
.so_alle2is:    byte "alle2is", 0
.so_alle3:      byte "alle3", 0
.so_alle3is:    byte "alle3is", 0
.so_vmalls12e1:   byte "vmalls12e1", 0
.so_vmalls12e1is: byte "vmalls12e1is", 0
.so_vae1:       byte "vae1", 0
.so_vae1is:     byte "vae1is", 0
.so_aside1:     byte "aside1", 0
.so_aside1is:   byte "aside1is", 0
.so_vaae1:      byte "vaae1", 0
.so_vaae1is:    byte "vaae1is", 0
.so_vale1:      byte "vale1", 0
.so_vale1is:    byte "vale1is", 0
.so_vaale1:     byte "vaale1", 0
.so_vaale1is:   byte "vaale1is", 0
.so_vae2:       byte "vae2", 0
.so_vae2is:     byte "vae2is", 0
.so_vale2:      byte "vale2", 0
.so_vale2is:    byte "vale2is", 0
.so_vae3:       byte "vae3", 0
.so_vae3is:     byte "vae3is", 0
.so_vale3:      byte "vale3", 0
.so_vale3is:    byte "vale3is", 0
.so_ipas2e1:    byte "ipas2e1", 0
.so_ipas2e1is:  byte "ipas2e1is", 0
.so_ipas2le1:   byte "ipas2le1", 0
.so_ipas2le1is: byte "ipas2le1is", 0
.so_s1e1r:      byte "s1e1r", 0
.so_s1e1w:      byte "s1e1w", 0
.so_s1e0r:      byte "s1e0r", 0
.so_s1e0w:      byte "s1e0w", 0
.so_s1e2r:      byte "s1e2r", 0
.so_s1e2w:      byte "s1e2w", 0
.so_s12e1r:     byte "s12e1r", 0
.so_s12e1w:     byte "s12e1w", 0
.so_s12e0r:     byte "s12e0r", 0
.so_s12e0w:     byte "s12e0w", 0
.so_s1e3r:      byte "s1e3r", 0
.so_s1e3w:      byte "s1e3w", 0
