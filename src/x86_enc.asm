// x86 / x86-64 (16-, 32-, 64-bit) Assembler Backend (portable assembly)

// Register classes
XR_NONE = 0
XR_GP8  = 1
XR_GP8H = 2
XR_GP16 = 3
XR_GP32 = 4
XR_GP64 = 5
XR_SEG  = 6
XR_CR   = 7
XR_DR   = 8
XR_XMM  = 9
XR_RIP  = 10
XR_YMM  = 11
XR_ZMM  = 12
XR_K    = 13
XR_MM   = 14
XR_ST   = 15

// Operand kinds
XOP_NONE    = 0
XOP_REG     = 1
XOP_MEM     = 2
XOP_IMM     = 3
XOP_FAR_PTR = 4

// Addr modes & branch hints
XAM_AUTO = 0
XAM_ABS  = 1
XAM_REL  = 2

XBR_AUTO  = 0
XBR_SHORT = 1
XBR_NEAR  = 2
XBR_FAR   = 3

// X86Op layout (96 bytes)
XO_KIND     = 0
XO_LINE     = 8
XO_SZHINT   = 16
XO_BRHINT   = 24
XO_RCLS     = 32                // or seg_override (-1 or 0..5)
XO_RNUM     = 40                // or addr_mode (XAM_*)
XO_BASE_CLS = 48                // or imm Expr* or far_seg Expr*
XO_BASE_NUM = 56                // or far_off Expr*
XO_IDX_CLS  = 64
XO_IDX_NUM  = 72
XO_SCALE    = 80
XO_DISP     = 88
XO_SIZE     = 96

// X86Insn layout (448 bytes: header 64 + 4 * 96)
XI_MNEM     = 0
XI_FILE     = 8
XI_LINE     = 16
XI_LOCK     = 24
XI_REP      = 32
XI_ASZ      = 40
XI_OSZ      = 48
XI_NOPS     = 56
XI_OPS      = 64
XI_SIZE     = 448

// EncMem layout (80 bytes)
EM_VALID    = 0
EM_ASZ      = 8
EM_SEG      = 16
EM_RIPREL   = 24
EM_SIBFLAG  = 32
EM_PACK     = 40                // mod(0..1) | rm(8..10) | sib(16..23) | rex_b(24) | rex_x(25) | dbytes(28..31)
EM_DISPU32  = 48
EM_RIPTGT   = 56
EM_ABS_ONLY = 64
EM_RAW_LO   = 72
EM_SIZE     = 80

// EmitSpec layout (128 bytes)
ES_MBITS    = 0
ES_ADDR     = 8
ES_UNRES    = 16
ES_PFX      = 24                // bit0=lock, bits1..2=rep, bit3=66, bit4=67, bits8..15=mand_pfx, bits16..23=seg+1
ES_REX      = 32                // bit0=B, bit1=X, bit2=R, bit3=W, bit4=force, bit5=forbid
ES_OPLEN    = 40
ES_OP0      = 48                // op0 | (op1<<8) | (op2<<16)
ES_MODRM    = 56                // bit0=has, bits8..9=mod, bits16..18=reg, bits24..26=rm, bit32=has_sib, bits40..47=sib
ES_DBYTES   = 64
ES_DISPU32  = 72
ES_RIPREL   = 80
ES_RIPTGT   = 88
ES_IBYTES   = 96
ES_IVAL     = 104
ES_I2BYTES  = 112
ES_I2VAL    = 120
ES_SIZE     = 128

// X86Cand layout (24 bytes):
//   [0]=valid(u8), [1]=len(u8), [2]=has_reloc(u8), [3]=reloc_off(u8),
//   [4]=reloc_type(u8), [5]=reloc_pcrel_adj(i8), [6..7]=reloc_sym(u16), [8..23]=bytes[16]
XC_VALID = 0
XC_LEN   = 1
XC_RL_H  = 2
XC_RL_O  = 3
XC_RL_T  = 4
XC_RL_A  = 5
XC_RL_S  = 6
XC_BYTES = 8
XC_SIZE  = 24

// Scratch relocation slots inside ST_TMP_BUF (+3072..3103):
//   +3072 = base_addend (i64)
//   +3080 = em_rel  (bit0=has, bit1=pcrel, bits8..15=rtype, bits16..31=sym_idx)
//   +3088 = es_drel (same)
//   +3096 = es_irel (same)
XR_ADD_OFF  = 3072
XR_EM_OFF   = 3080
XR_DREL_OFF = 3088
XR_IREL_OFF = 3096

// XEncCtx layout (336 bytes): shared stack context for encode_stmt category helpers
XEC_BEST      = 0               // X86Cand (24 B)
XEC_CAND      = 24              // X86Cand (24 B)
XEC_ES        = 48              // EmitSpec (128 B)
XEC_MEM       = 176             // EncMem (80 B)
XEC_STMT      = 256             // Stmt*
XEC_ADDR      = 264             // insn_addr
XEC_RWIDE     = 272             // relaxed_wide
XEC_LOCK_OK   = 280             // lock_ok
XEC_INSN      = 288             // X86Insn*
XEC_MNEM      = 296             // mnem cstr*
XEC_MBITS     = 304             // mode_bits
XEC_NOPS      = 312             // nops
XEC_EMIT_MODE = 320             // emit_mode (0|1)
XEC_SIZE      = 336

// Category helper return status codes
XRES_NEXT   = 0                 // not handled by this category
XRES_BUILD  = 1                 // ctx.es populated -> build_cand + cand_consider + finish
XRES_FINISH = 2                 // ctx.best populated -> finish
XRES_UNSUP  = 3                 // unsupported -> emit _m_unsup diagnostic and fail
XRES_FAIL   = 4                 // already diagnosed or silent fail -> return (0,0,0)
XRES_WIDEN  = 5                 // branch needs widening -> return (size=ret1, ok=1, widen=1)

// ============================================================================
// Portable Contracts (28/29 in src/x86_enc.asm; encode_stmt calling
// x86_simd.try_encode is deferred until WP17 and proven standalone on both ABIs)
// ============================================================================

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
    stack_max 96
    stack_net 0
end
contract reg_size
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 0
    stack_net 0
end
contract is_gp_sz
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 0
    stack_net 0
end
contract check_mem_sz
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract is_gp
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 0
    stack_net 0
end
contract parse_cc
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
if_arch aarch64
    contract parse_x86_mem
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
    contract parse_insn
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 1152
        stack_net 0
    end
elseif_arch x86
    contract parse_x86_mem
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
    contract parse_insn
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
        stack_max 1152
        stack_net 0
    end
end
contract cand_consider
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract build_cand
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
contract es_init
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract es_apply_osize
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract es_apply_rm_reg
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg3, abi.arg4, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract es_apply_reg_fld
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg3, abi.arg4, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract es_apply_rm_mem
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract imm_fits_sz
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end
contract imm_fits_s8_for_sz
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract enc_zero_op
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

if_arch aarch64
    contract resolve_mem
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_branches
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_mov
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_alu_grp1
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_test_lea_shift
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_3op_1op_gp
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_ext2_gp
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_io_imul_bt_avx512
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract enc_sys_1op
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract encode_stmt
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
elseif_arch x86
    contract resolve_mem
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_branches
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_mov
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_alu_grp1
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_test_lea_shift
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_3op_1op_gp
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_ext2_gp
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_io_imul_bt_avx512
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract enc_sys_1op
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract encode_stmt
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
end

align 4
// ---- Register Table & Lookup ----
// parse_reg(arg0=name) -> (ret0=cls [0 if not reg], ret1=num)
parse_reg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1
        // Fast path for 'r' (rax..rdi, r8..r15[b/w/d], rip), 'e' (eax..edi, eip, es),
        // and quick reject for non-register names (empty, 1-char, non-alpha, len > 5).
        t0:32 = mem8[a0]
        t0:32 |= 0x20
        if t0:32 == 'r' then
            t1:32 = mem8[a0 + 1]
            if t1:32 == 0 then
                r0 = 0
                r1 = 0
                ret
            end
            a2:32 = t1:32
            a2:32 -= '8'
            if a2:32 <=u 1 then
                a2 += 8
                a3:32 = mem8[a0 + 2]
                if a3:32 == 0 then
                    r0 = XR_GP64
                    r1 := a2
                    ret
                end
                a4:32 = mem8[a0 + 3]
                if a4:32 == 0 then
                    a3:32 |= 0x20
                    if a3:32 == 'd' then
                        r0 = XR_GP32
                        r1 := a2
                        ret
                    end
                    if a3:32 == 'w' then
                        r0 = XR_GP16
                        r1 := a2
                        ret
                    end
                    if a3:32 == 'b' then
                        r0 = XR_GP8
                        r1 := a2
                        ret
                    end
                end
                r0 = 0
                r1 = 0
                ret
            end
            if t1:32 == '1' then
                a2:32 = mem8[a0 + 2]
                a2:32 -= '0'
                if a2:32 <=u 5 then
                    a2 += 10
                    a3:32 = mem8[a0 + 3]
                    if a3:32 == 0 then
                        r0 = XR_GP64
                        r1 := a2
                        ret
                    end
                    a4:32 = mem8[a0 + 4]
                    if a4:32 == 0 then
                        a3:32 |= 0x20
                        if a3:32 == 'd' then
                            r0 = XR_GP32
                            r1 := a2
                            ret
                        end
                        if a3:32 == 'w' then
                            r0 = XR_GP16
                            r1 := a2
                            ret
                        end
                        if a3:32 == 'b' then
                            r0 = XR_GP8
                            r1 := a2
                            ret
                        end
                    end
                end
                r0 = 0
                r1 = 0
                ret
            end
            a2:32 = mem8[a0 + 2]
            if a2:32 ~= 0 then
                a3:32 = mem8[a0 + 3]
                if a3:32 == 0 then
                    t1:32 |= 0x20
                    a2:32 |= 0x20
                    if a2:32 == 'x' then
                        if t1:32 == 'a' then
                            r0 = XR_GP64
                            r1 = 0
                            ret
                        end
                        if t1:32 == 'c' then
                            r0 = XR_GP64
                            r1 = 1
                            ret
                        end
                        if t1:32 == 'd' then
                            r0 = XR_GP64
                            r1 = 2
                            ret
                        end
                        if t1:32 == 'b' then
                            r0 = XR_GP64
                            r1 = 3
                            ret
                        end
                    else
                        if a2:32 == 'p' then
                            if t1:32 == 's' then
                                r0 = XR_GP64
                                r1 = 4
                                ret
                            end
                            if t1:32 == 'b' then
                                r0 = XR_GP64
                                r1 = 5
                                ret
                            end
                            if t1:32 == 'i' then
                                r0 = XR_RIP
                                r1 = 0
                                ret
                            end
                        else
                            if a2:32 == 'i' then
                                if t1:32 == 's' then
                                    r0 = XR_GP64
                                    r1 = 6
                                    ret
                                end
                                if t1:32 == 'd' then
                                    r0 = XR_GP64
                                    r1 = 7
                                    ret
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
            r1 = 0
            ret
        end
        if t0:32 == 'e' then
            t1:32 = mem8[a0 + 1]
            if t1:32 == 0 then
                r0 = 0
                r1 = 0
                ret
            end
            a2:32 = mem8[a0 + 2]
            t1:32 |= 0x20
            if a2:32 == 0 then
                if t1:32 == 's' then
                    r0 = XR_SEG
                    r1 = 0
                    ret
                end
                r0 = 0
                r1 = 0
                ret
            end
            a3:32 = mem8[a0 + 3]
            if a3:32 == 0 then
                a2:32 |= 0x20
                if a2:32 == 'x' then
                    if t1:32 == 'a' then
                        r0 = XR_GP32
                        r1 = 0
                        ret
                    end
                    if t1:32 == 'c' then
                        r0 = XR_GP32
                        r1 = 1
                        ret
                    end
                    if t1:32 == 'd' then
                        r0 = XR_GP32
                        r1 = 2
                        ret
                    end
                    if t1:32 == 'b' then
                        r0 = XR_GP32
                        r1 = 3
                        ret
                    end
                else
                    if a2:32 == 'p' then
                        if t1:32 == 's' then
                            r0 = XR_GP32
                            r1 = 4
                            ret
                        end
                        if t1:32 == 'b' then
                            r0 = XR_GP32
                            r1 = 5
                            ret
                        end
                        if t1:32 == 'i' then
                            r0 = XR_RIP
                            r1 = 1
                            ret
                        end
                    else
                        if a2:32 == 'i' then
                            if t1:32 == 's' then
                                r0 = XR_GP32
                                r1 = 6
                                ret
                            end
                            if t1:32 == 'd' then
                                r0 = XR_GP32
                                r1 = 7
                                ret
                            end
                        end
                    end
                end
            end
            r0 = 0
            r1 = 0
            ret
        end
        a2:32 = t0:32
        a2:32 -= 'a'
        if a2:32 >u 25 then
            r0 = 0
            r1 = 0
            ret
        end
        t1:32 = mem8[a0 + 1]
        if t1:32 == 0 then
            r0 = 0
            r1 = 0
            ret
        end
        t1:32 = mem8[a0 + 2]
        if t1:32 ~= 0 then
            t1:32 = mem8[a0 + 3]
            if t1:32 ~= 0 then
                t1:32 = mem8[a0 + 4]
                if t1:32 ~= 0 then
                    t1:32 = mem8[a0 + 5]
                    if t1:32 ~= 0 then
                        r0 = 0
                        r1 = 0
                        ret
                    end
                end
            end
        end
        frame save abi.lr, abi.s0, abi.s1, align 16
            p0 = a0
            addr.near @p1, reg_tbl
            a1 = mem64[p1]
            if a1 ~= 0 then
                repeat
                    a0 = p0
                    invoke sys.strcaseeq
                    if r0 ~= 0 then
                        t0 = mem64[p1 + 8]
                        r0 = t0
                        r0 >>= 8
                        r1 = t0
                        r1 &= 255
                        goto .done
                    end
                    p1 += 16
                    a1 = mem64[p1]
                until a1 == 0
            end

            // Dynamic check for zmm0..zmm31, k0..k7, mm0..mm7, st0..st7
            t0:32 = mem8[p0]
            t0:32 |= 0x20
            if t0:32 == 'k' then
                t1:32 = mem8[p0 + 1]
                t1:32 -= '0'
                if t1:32 <=u 7 then
                    a3:32 = mem8[p0 + 2]
                    if a3:32 == 0 then
                        r0 = XR_K
                        r1 = t1
                        goto .done
                    end
                end
                goto .not_found
            end
            if t0:32 == 'm' then
                t1:32 = mem8[p0 + 1]
                t1:32 |= 0x20
                if t1:32 == 'm' then
                    t1:32 = mem8[p0 + 2]
                    t1:32 -= '0'
                    if t1:32 <=u 7 then
                        a3:32 = mem8[p0 + 3]
                        if a3:32 == 0 then
                            r0 = XR_MM
                            r1 = t1
                            goto .done
                        end
                    end
                end
                goto .not_found
            end
            if t0:32 == 's' then
                t1:32 = mem8[p0 + 1]
                t1:32 |= 0x20
                if t1:32 == 't' then
                    t1:32 = mem8[p0 + 2]
                    t1:32 -= '0'
                    if t1:32 <=u 7 then
                        a3:32 = mem8[p0 + 3]
                        if a3:32 == 0 then
                            r0 = XR_ST
                            r1 = t1
                            goto .done
                        end
                    end
                end
                goto .not_found
            end
            if t0:32 == 'z' then
                t1:32 = mem8[p0 + 1]
                t1:32 |= 0x20
                if t1:32 ~= 'm' then
                    goto .not_found
                end
                t1:32 = mem8[p0 + 2]
                t1:32 |= 0x20
                if t1:32 ~= 'm' then
                    goto .not_found
                end
                t1:32 = mem8[p0 + 3]
                t1:32 -= '0'
                if t1:32 >u 9 then
                    goto .not_found
                end
                a3:32 = mem8[p0 + 4]
                if a3:32 == 0 then
                    r0 = XR_ZMM
                    r1 = t1
                    goto .done
                end
                if t1:32 == 0 then
                    goto .not_found         // reject zmm01
                end
                a3:32 -= '0'
                if a3:32 >u 9 then
                    goto .not_found
                end
                a4:32 = mem8[p0 + 5]
                if a4:32 ~= 0 then
                    goto .not_found
                end
                a5:32 = t1:32
                t1:32 <<= 3
                t1:32 += a5:32
                t1:32 += a5:32
                t1:32 += a3:32
                if t1:32 <=u 31 then
                    r0 = XR_ZMM
                    r1 = t1
                    goto .done
                end
            end
        .not_found:
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

is_reg:
    do portable
        let r0 @ abi.ret0
        frame save abi.lr, align 16
            invoke parse_reg
            if r0 ~= 0 then
                r0 = 1
            end
        end
        ret
    end

// Register strings
rg_al: byte "al",0
rg_cl: byte "cl",0
rg_dl: byte "dl",0
rg_bl: byte "bl",0
rg_spl: byte "spl",0
rg_bpl: byte "bpl",0
rg_sil: byte "sil",0
rg_dil: byte "dil",0
rg_r8b: byte "r8b",0
rg_r9b: byte "r9b",0
rg_r10b: byte "r10b",0
rg_r11b: byte "r11b",0
rg_r12b: byte "r12b",0
rg_r13b: byte "r13b",0
rg_r14b: byte "r14b",0
rg_r15b: byte "r15b",0
rg_ah: byte "ah",0
rg_ch: byte "ch",0
rg_dh: byte "dh",0
rg_bh: byte "bh",0
rg_ax: byte "ax",0
rg_cx: byte "cx",0
rg_dx: byte "dx",0
rg_bx: byte "bx",0
rg_sp: byte "sp",0
rg_bp: byte "bp",0
rg_si: byte "si",0
rg_di: byte "di",0
rg_r8w: byte "r8w",0
rg_r9w: byte "r9w",0
rg_r10w: byte "r10w",0
rg_r11w: byte "r11w",0
rg_r12w: byte "r12w",0
rg_r13w: byte "r13w",0
rg_r14w: byte "r14w",0
rg_r15w: byte "r15w",0
rg_eax: byte "eax",0
rg_ecx: byte "ecx",0
rg_edx: byte "edx",0
rg_ebx: byte "ebx",0
rg_esp: byte "esp",0
rg_ebp: byte "ebp",0
rg_esi: byte "esi",0
rg_edi: byte "edi",0
rg_r8d: byte "r8d",0
rg_r9d: byte "r9d",0
rg_r10d: byte "r10d",0
rg_r11d: byte "r11d",0
rg_r12d: byte "r12d",0
rg_r13d: byte "r13d",0
rg_r14d: byte "r14d",0
rg_r15d: byte "r15d",0
rg_rax: byte "rax",0
rg_rcx: byte "rcx",0
rg_rdx: byte "rdx",0
rg_rbx: byte "rbx",0
rg_rsp: byte "rsp",0
rg_rbp: byte "rbp",0
rg_rsi: byte "rsi",0
rg_rdi: byte "rdi",0
rg_r8: byte "r8",0
rg_r9: byte "r9",0
rg_r10: byte "r10",0
rg_r11: byte "r11",0
rg_r12: byte "r12",0
rg_r13: byte "r13",0
rg_r14: byte "r14",0
rg_r15: byte "r15",0
rg_es: byte "es",0
rg_cs: byte "cs",0
rg_ss: byte "ss",0
rg_ds: byte "ds",0
rg_fs: byte "fs",0
rg_gs: byte "gs",0
rg_cr0: byte "cr0",0
rg_cr2: byte "cr2",0
rg_cr3: byte "cr3",0
rg_cr4: byte "cr4",0
rg_cr8: byte "cr8",0
rg_dr0: byte "dr0",0
rg_dr1: byte "dr1",0
rg_dr2: byte "dr2",0
rg_dr3: byte "dr3",0
rg_dr6: byte "dr6",0
rg_dr7: byte "dr7",0
rg_rip: byte "rip",0
rg_eip: byte "eip",0
rg_xmm0:  byte "xmm0",0
rg_xmm1:  byte "xmm1",0
rg_xmm2:  byte "xmm2",0
rg_xmm3:  byte "xmm3",0
rg_xmm4:  byte "xmm4",0
rg_xmm5:  byte "xmm5",0
rg_xmm6:  byte "xmm6",0
rg_xmm7:  byte "xmm7",0
rg_xmm8:  byte "xmm8",0
rg_xmm9:  byte "xmm9",0
rg_xmm10: byte "xmm10",0
rg_xmm11: byte "xmm11",0
rg_xmm12: byte "xmm12",0
rg_xmm13: byte "xmm13",0
rg_xmm14: byte "xmm14",0
rg_xmm15: byte "xmm15",0
rg_ymm0:  byte "ymm0",0
rg_ymm1:  byte "ymm1",0
rg_ymm2:  byte "ymm2",0
rg_ymm3:  byte "ymm3",0
rg_ymm4:  byte "ymm4",0
rg_ymm5:  byte "ymm5",0
rg_ymm6:  byte "ymm6",0
rg_ymm7:  byte "ymm7",0
rg_ymm8:  byte "ymm8",0
rg_ymm9:  byte "ymm9",0
rg_ymm10: byte "ymm10",0
rg_ymm11: byte "ymm11",0
rg_ymm12: byte "ymm12",0
rg_ymm13: byte "ymm13",0
rg_ymm14: byte "ymm14",0
rg_ymm15: byte "ymm15",0
align 8
reg_tbl:
    qword rg_al,   (XR_GP8<<8)|0,  rg_cl,   (XR_GP8<<8)|1,  rg_dl,   (XR_GP8<<8)|2,  rg_bl,   (XR_GP8<<8)|3
    qword rg_spl,  (XR_GP8<<8)|4,  rg_bpl,  (XR_GP8<<8)|5,  rg_sil,  (XR_GP8<<8)|6,  rg_dil,  (XR_GP8<<8)|7
    qword rg_r8b,  (XR_GP8<<8)|8,  rg_r9b,  (XR_GP8<<8)|9,  rg_r10b, (XR_GP8<<8)|10, rg_r11b, (XR_GP8<<8)|11
    qword rg_r12b, (XR_GP8<<8)|12, rg_r13b, (XR_GP8<<8)|13, rg_r14b, (XR_GP8<<8)|14, rg_r15b, (XR_GP8<<8)|15
    qword rg_ah,   (XR_GP8H<<8)|4, rg_ch,   (XR_GP8H<<8)|5, rg_dh,   (XR_GP8H<<8)|6, rg_bh,   (XR_GP8H<<8)|7
    qword rg_ax,   (XR_GP16<<8)|0, rg_cx,   (XR_GP16<<8)|1, rg_dx,   (XR_GP16<<8)|2, rg_bx,   (XR_GP16<<8)|3
    qword rg_sp,   (XR_GP16<<8)|4, rg_bp,   (XR_GP16<<8)|5, rg_si,   (XR_GP16<<8)|6, rg_di,   (XR_GP16<<8)|7
    qword rg_r8w,  (XR_GP16<<8)|8, rg_r9w,  (XR_GP16<<8)|9, rg_r10w, (XR_GP16<<8)|10,rg_r11w, (XR_GP16<<8)|11
    qword rg_r12w, (XR_GP16<<8)|12,rg_r13w, (XR_GP16<<8)|13,rg_r14w, (XR_GP16<<8)|14,rg_r15w, (XR_GP16<<8)|15
    qword rg_eax,  (XR_GP32<<8)|0, rg_ecx,  (XR_GP32<<8)|1, rg_edx,  (XR_GP32<<8)|2, rg_ebx,  (XR_GP32<<8)|3
    qword rg_esp,  (XR_GP32<<8)|4, rg_ebp,  (XR_GP32<<8)|5, rg_esi,  (XR_GP32<<8)|6, rg_edi,  (XR_GP32<<8)|7
    qword rg_r8d,  (XR_GP32<<8)|8, rg_r9d,  (XR_GP32<<8)|9, rg_r10d, (XR_GP32<<8)|10,rg_r11d, (XR_GP32<<8)|11
    qword rg_r12d, (XR_GP32<<8)|12,rg_r13d, (XR_GP32<<8)|13,rg_r14d, (XR_GP32<<8)|14,rg_r15d, (XR_GP32<<8)|15
    qword rg_rax,  (XR_GP64<<8)|0, rg_rcx,  (XR_GP64<<8)|1, rg_rdx,  (XR_GP64<<8)|2, rg_rbx,  (XR_GP64<<8)|3
    qword rg_rsp,  (XR_GP64<<8)|4, rg_rbp,  (XR_GP64<<8)|5, rg_rsi,  (XR_GP64<<8)|6, rg_rdi,  (XR_GP64<<8)|7
    qword rg_r8,   (XR_GP64<<8)|8, rg_r9,   (XR_GP64<<8)|9, rg_r10,  (XR_GP64<<8)|10,rg_r11,  (XR_GP64<<8)|11
    qword rg_r12,  (XR_GP64<<8)|12,rg_r13,  (XR_GP64<<8)|13,rg_r14,  (XR_GP64<<8)|14,rg_r15,  (XR_GP64<<8)|15
    qword rg_es,   (XR_SEG<<8)|0,  rg_cs,   (XR_SEG<<8)|1,  rg_ss,   (XR_SEG<<8)|2,  rg_ds,   (XR_SEG<<8)|3
    qword rg_fs,   (XR_SEG<<8)|4,  rg_gs,   (XR_SEG<<8)|5
    qword rg_cr0,  (XR_CR<<8)|0,   rg_cr2,  (XR_CR<<8)|2,   rg_cr3,  (XR_CR<<8)|3,   rg_cr4,  (XR_CR<<8)|4, rg_cr8, (XR_CR<<8)|8
    qword rg_dr0,  (XR_DR<<8)|0,   rg_dr1,  (XR_DR<<8)|1,   rg_dr2,  (XR_DR<<8)|2,   rg_dr3,  (XR_DR<<8)|3, rg_dr6, (XR_DR<<8)|6, rg_dr7, (XR_DR<<8)|7
    qword rg_rip,  (XR_RIP<<8)|0,  rg_eip,  (XR_RIP<<8)|1
    qword rg_xmm0, (XR_XMM<<8)|0,  rg_xmm1, (XR_XMM<<8)|1,  rg_xmm2, (XR_XMM<<8)|2,  rg_xmm3, (XR_XMM<<8)|3
    qword rg_xmm4, (XR_XMM<<8)|4,  rg_xmm5, (XR_XMM<<8)|5,  rg_xmm6, (XR_XMM<<8)|6,  rg_xmm7, (XR_XMM<<8)|7
    qword rg_xmm8, (XR_XMM<<8)|8,  rg_xmm9, (XR_XMM<<8)|9,  rg_xmm10,(XR_XMM<<8)|10, rg_xmm11,(XR_XMM<<8)|11
    qword rg_xmm12,(XR_XMM<<8)|12, rg_xmm13,(XR_XMM<<8)|13, rg_xmm14,(XR_XMM<<8)|14, rg_xmm15,(XR_XMM<<8)|15
    qword rg_ymm0, (XR_YMM<<8)|0,  rg_ymm1, (XR_YMM<<8)|1,  rg_ymm2, (XR_YMM<<8)|2,  rg_ymm3, (XR_YMM<<8)|3
    qword rg_ymm4, (XR_YMM<<8)|4,  rg_ymm5, (XR_YMM<<8)|5,  rg_ymm6, (XR_YMM<<8)|6,  rg_ymm7, (XR_YMM<<8)|7
    qword rg_ymm8, (XR_YMM<<8)|8,  rg_ymm9, (XR_YMM<<8)|9,  rg_ymm10,(XR_YMM<<8)|10, rg_ymm11,(XR_YMM<<8)|11
    qword rg_ymm12,(XR_YMM<<8)|12, rg_ymm13,(XR_YMM<<8)|13, rg_ymm14,(XR_YMM<<8)|14, rg_ymm15,(XR_YMM<<8)|15
    qword 0, 0

align 4
reg_size:
    // arg0=cls -> ret0=GP register bytes (1,2,4,8), or 0 for non-GP registers
    do portable
        let cls @ abi.arg0, res @ abi.ret0
        if cls == XR_GP8 then
            res = 1
            ret
        end
        if cls == XR_GP8H then
            res = 1
            ret
        end
        if cls == XR_GP16 then
            res = 2
            ret
        end
        if cls == XR_GP32 then
            res = 4
            ret
        end
        if cls == XR_GP64 then
            res = 8
            ret
        end
        res = 0
        ret
    end

// Helper: is_gp_sz(arg0=sz) -> ret0 (1 if sz in {1,2,4,8}, else 0)
is_gp_sz:
    do portable
        let sz @ abi.arg0, res @ abi.ret0
        if sz == 1 then
            res = 1
            ret
        end
        if sz == 2 then
            res = 1
            ret
        end
        if sz == 4 then
            res = 1
            ret
        end
        if sz == 8 then
            res = 1
            ret
        end
        res = 0
        ret
    end

// Helper: check_mem_sz(arg0=op*, arg1=expected_sz) -> ret0 (1 if SZHINT==0 or SZHINT==expected_sz, else 0)
check_mem_sz:
    do portable
        let op @ abi.arg0, exp_sz @ abi.arg1, res @ abi.ret0, h @ abi.t0
        h = mem64[op + XO_SZHINT]
        if h == 0 then
            res = 1
            ret
        end
        if h == exp_sz then
            res = 1
            ret
        end
        res = 0
        ret
    end

is_gp:
    do portable
        let cls @ abi.arg0, res @ abi.ret0
        if cls >=s XR_GP8 then
            if cls <=s XR_GP64 then
                res = 1
                ret
            end
        end
        res = 0
        ret
    end

parse_cc:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let p0 @ abi.s0, p1 @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            p0 = a0
            addr.near @p1, .cc_tbl
            a1 = mem64[p1]
            if a1 ~= 0 then
                repeat
                    a0 = p0
                    invoke sys.streq
                    if r0 ~= 0 then
                        r0 = mem64[p1 + 8]
                        goto .done
                    end
                    p1 += 16
                    a1 = mem64[p1]
                until a1 == 0
            end
            r0 = -1
        .done:
        end
        ret
    end

.cc_o: byte "o",0
.cc_no: byte "no",0
.cc_b: byte "b",0
.cc_nae: byte "nae",0
.cc_c: byte "c",0
.cc_ae: byte "ae",0
.cc_nb: byte "nb",0
.cc_nc: byte "nc",0
.cc_e: byte "e",0
.cc_z: byte "z",0
.cc_ne: byte "ne",0
.cc_nz: byte "nz",0
.cc_be: byte "be",0
.cc_na: byte "na",0
.cc_a: byte "a",0
.cc_nbe: byte "nbe",0
.cc_s: byte "s",0
.cc_ns: byte "ns",0
.cc_p: byte "p",0
.cc_pe: byte "pe",0
.cc_np: byte "np",0
.cc_po: byte "po",0
.cc_l: byte "l",0
.cc_nge: byte "nge",0
.cc_ge: byte "ge",0
.cc_nl: byte "nl",0
.cc_le: byte "le",0
.cc_ng: byte "ng",0
.cc_g: byte "g",0
.cc_nle: byte "nle",0
align 8
.cc_tbl:
    qword .cc_o,0, .cc_no,1, .cc_b,2, .cc_nae,2, .cc_c,2, .cc_ae,3, .cc_nb,3, .cc_nc,3
    qword .cc_e,4, .cc_z,4, .cc_ne,5, .cc_nz,5, .cc_be,6, .cc_na,6, .cc_a,7, .cc_nbe,7
    qword .cc_s,8, .cc_ns,9, .cc_p,10, .cc_pe,10, .cc_np,11, .cc_po,11
    qword .cc_l,12, .cc_nge,12, .cc_ge,13, .cc_nl,13, .cc_le,14, .cc_ng,14, .cc_g,15, .cc_nle,15, 0, 0

align 4
// ---- Memory Operand Parser ----
// parse_x86_mem(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file, arg4=X86Op*) -> ret0=ok
parse_x86_mem:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(file: u64, line: u64, first: u64, neg: u64, tmp_a: u64, tmp_b: u64), align 16
            p0 = a0                     // toks
            p1 = a1                     // ntoks
            p2 = a2                     // pos_ptr
            mem64[stack + frame.file] = a3
            p3 = a4                     // op*

            t0 = XOP_MEM
            mem64[p3 + XO_KIND] = t0
            t0 = -1
            mem64[p3 + XO_RCLS] = t0    // seg_override = -1
            t0 = 0
            mem64[p3 + XO_RNUM] = t0    // addr_mode = XAM_AUTO
            t0 = 1
            mem64[p3 + XO_SCALE] = t0

            // Consume '['
            p4 = mem64[p2]
            a0 = p0
            a1 = p4
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_LINE]
            mem64[p3 + XO_LINE] = t0
            mem64[stack + frame.line] = t0
            p4 += 1
            mem64[p2] = p4

            // Optional seg override [es:...]
            t0 = p4
            t0 += 1
            if t0 <s p1 then
                a0 = p0
                a1 = p4
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_IDENT then
                    t1 = mem64[r0 + kyogre.TK_TEXT]
                    mem64[stack + frame.tmp_a] = t1
                    a0 = p0
                    a1 = p4
                    a1 += 1
                    invoke lexer.tok_ptr
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    if t0 == kyogre.TOK_COLON then
                        a0 = mem64[stack + frame.tmp_a]
                        invoke parse_reg
                        if r0 == XR_SEG then
                            mem64[p3 + XO_RCLS] = r1
                            p4 += 2
                            mem64[p2] = p4
                        end
                    end
                end
            end

        .chk_amode:
            if p4 >=s p1 then
                goto .err_mem
            end
            a0 = p0
            a1 = p4
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_IDENT then
                t1 = mem64[r0 + kyogre.TK_TEXT]
                mem64[stack + frame.tmp_a] = t1
                a0 = t1
                addr.near @a1, .s_abs
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    t0 = XAM_ABS
                    mem64[p3 + XO_RNUM] = t0
                    p4 += 1
                    mem64[p2] = p4
                    goto .terms_start
                end
                a0 = mem64[stack + frame.tmp_a]
                addr.near @a1, .s_rel
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    t0 = XAM_REL
                    mem64[p3 + XO_RNUM] = t0
                    p4 += 1
                    mem64[p2] = p4
                end
            end

        .terms_start:
            t0 = 1
            mem64[stack + frame.first] = t0
        .tloop:
            p4 = mem64[p2]
            if p4 >=s p1 then
                goto .err_mem
            end
            a0 = p0
            a1 = p4
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_RBRACKET then
                goto .rbr
            end
            if t0 == kyogre.TOK_NEWLINE then
                goto .err_mem
            end
            if t0 == kyogre.TOK_EOF then
                goto .err_mem
            end

            t1 = 0
            mem64[stack + frame.neg] = t1
            t1 = mem64[stack + frame.first]
            if t1 ~= 0 then
                t1 = 0
                mem64[stack + frame.first] = t1
                if t0 == kyogre.TOK_PLUS then
                    p4 += 1
                    mem64[p2] = p4
                else
                    if t0 == kyogre.TOK_MINUS then
                        t1 = 1
                        mem64[stack + frame.neg] = t1
                        p4 += 1
                        mem64[p2] = p4
                    end
                end
            else
                if t0 == kyogre.TOK_PLUS then
                    p4 += 1
                    mem64[p2] = p4
                else
                    if t0 ~= kyogre.TOK_MINUS then
                        goto .err_mem
                    end
                    t1 = 1
                    mem64[stack + frame.neg] = t1
                    p4 += 1
                    mem64[p2] = p4
                end
            end

            p4 = mem64[p2]
            if p4 >=s p1 then
                goto .err_mem
            end
            a0 = p0
            a1 = p4
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .disp_term
            end
            mem64[stack + frame.tmp_a] = r0
            // Check not qualified mod.name
            t0 = p4
            t0 += 1
            if t0 <s p1 then
                a0 = p0
                a1 = t0
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_DOT then
                    goto .disp_term
                end
            end
            t0 = mem64[stack + frame.tmp_a]
            a0 = mem64[t0 + kyogre.TK_TEXT]
            invoke parse_reg
            if r0 == 0 then
                goto .disp_term
            end
            // Register term: r0=cls, r1=num
            t0 = mem64[stack + frame.neg]
            if t0 ~= 0 then
                goto .err_mem           // cannot subtract register
            end
            mem64[stack + frame.tmp_a] = r0 // rcls
            mem64[stack + frame.tmp_b] = r1 // rnum
            t1 = 0                      // scale (0=none)
            p4 += 1
            mem64[p2] = p4
            // Optional '* scale'
            if p4 <s p1 then
                a0 = p0
                a1 = p4
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_STAR then
                    p4 += 1
                    if p4 >=s p1 then
                        goto .err_mem
                    end
                    a0 = p0
                    a1 = p4
                    invoke lexer.tok_ptr
                    t0 = mem64[r0 + kyogre.TK_KIND]
                    t1 = mem64[r0 + kyogre.TK_LO]
                    if t0 ~= kyogre.TOK_INT then
                        goto .err_mem
                    end
                    if t1 ~= 1 then
                        if t1 ~= 2 then
                            if t1 ~= 4 then
                                if t1 ~= 8 then
                                    goto .err_mem
                                end
                            end
                        end
                    end
                    p4 += 1
                    mem64[p2] = p4
                else
                    t1 = 0
                end
            end
            // Place reg: t1=scale, tmp_a=rcls, tmp_b=rnum
            a2 = mem64[stack + frame.tmp_a]
            a3 = mem64[stack + frame.tmp_b]
            if t1 == 0 then
                t0 = mem64[p3 + XO_BASE_CLS]
                if t0 == 0 then
                    mem64[p3 + XO_BASE_CLS] = a2
                    mem64[p3 + XO_BASE_NUM] = a3
                    goto .tloop
                end
                t1 = 1
            end
            t0 = mem64[p3 + XO_IDX_CLS]
            if t0 ~= 0 then
                goto .err_mem
            end
            mem64[p3 + XO_IDX_CLS] = a2
            mem64[p3 + XO_IDX_NUM] = a3
            mem64[p3 + XO_SCALE] = t1
            goto .tloop

        .disp_term:
            // Find end of displacement sub-expression
            p4 = mem64[p2]              // end = pos
            t0 = 0
            mem64[stack + frame.tmp_a] = t0 // paren depth
        .scan_end:
            if p4 >=s p1 then
                goto .do_parse_disp
            end
            a0 = p0
            a1 = p4
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_RBRACKET then
                goto .do_parse_disp
            end
            if t0 == kyogre.TOK_NEWLINE then
                goto .do_parse_disp
            end
            if t0 == kyogre.TOK_EOF then
                goto .do_parse_disp
            end
            if t0 == kyogre.TOK_LPAREN then
                t1 = mem64[stack + frame.tmp_a]
                t1 += 1
                mem64[stack + frame.tmp_a] = t1
                goto .sc_nx
            end
            if t0 == kyogre.TOK_RPAREN then
                t1 = mem64[stack + frame.tmp_a]
                if t1 ~= 0 then
                    t1 -= 1
                    mem64[stack + frame.tmp_a] = t1
                end
                goto .sc_nx
            end
            t1 = mem64[stack + frame.tmp_a]
            if t1 == 0 then
                if t0 == kyogre.TOK_PLUS then
                    goto .do_parse_disp
                end
                if t0 == kyogre.TOK_MINUS then
                    goto .do_parse_disp
                end
            end
        .sc_nx:
            p4 += 1
            goto .scan_end

        .do_parse_disp:
            a0 = p0
            a1 = p4                     // end as ntoks
            a2 = p2
            a3 = mem64[stack + frame.file]
            invoke expr.parse
            if r0 == 0 then
                goto .fail
            end
            mem64[stack + frame.tmp_a] = r0 // term Expr*
            t0 = mem64[p3 + XO_DISP]
            if t0 ~= 0 then
                mem64[stack + frame.tmp_b] = t0 // old disp
                a0 = kyogre.EXPR_BINARY
                a1 = mem64[stack + frame.line]
                a2 = mem64[stack + frame.file]
                invoke expr.make_node
                t0 = kyogre.TOK_PLUS
                t1 = mem64[stack + frame.neg]
                if t1 ~= 0 then
                    t0 = kyogre.TOK_MINUS
                end
                mem64[r0 + kyogre.EX_OP] = t0
                t0 = mem64[stack + frame.tmp_b]
                mem64[r0 + kyogre.EX_A] = t0
                t0 = mem64[stack + frame.tmp_a]
                mem64[r0 + kyogre.EX_B] = t0
                mem64[p3 + XO_DISP] = r0
                goto .tloop
            end
            t1 = mem64[stack + frame.neg]
            if t1 ~= 0 then
                a0 = kyogre.EXPR_UNARY
                a1 = mem64[stack + frame.line]
                a2 = mem64[stack + frame.file]
                invoke expr.make_node
                t0 = kyogre.TOK_MINUS
                mem64[r0 + kyogre.EX_OP] = t0
                t0 = mem64[stack + frame.tmp_a]
                mem64[r0 + kyogre.EX_A] = t0
                mem64[p3 + XO_DISP] = r0
                goto .tloop
            end
            t0 = mem64[stack + frame.tmp_a]
            mem64[p3 + XO_DISP] = t0
            goto .tloop

        .rbr:
            p4 += 1
            mem64[p2] = p4
            r0 = 1
            goto .ret

        .err_mem:
            a0 = mem64[stack + frame.file]
            a1 = mem64[stack + frame.line]
            addr.near @a2, .m_badmem
            invoke sys.diag_err
        .fail:
            r0 = 0
        .ret:
        end
        ret
    end
.s_abs:    byte "abs", 0
.s_rel:    byte "rel", 0
.m_badmem: byte "malformed x86 memory operand", 0

align 4
// ---- Instruction Parser ----
// parse_insn(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file, arg4=bits) -> ret0=X86Insn*
parse_insn:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(file: u64, nops: u64, cur_op: u64, txt: u64, tok_p: u64, st_idx: u64), align 16
            p0 = a0                     // toks
            p1 = a1                     // ntoks
            p2 = a2                     // pos_ptr
            mem64[stack + frame.file] = a3

            a0 = XI_SIZE
            invoke sys.alloc
            p3 = r0                     // insn*
            t0 = mem64[stack + frame.file]
            mem64[p3 + XI_FILE] = t0

            p4 = mem64[p2]
            a0 = p0
            a1 = p4
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_LINE]
            mem64[p3 + XI_LINE] = t0

            // Consume prefixes
        .pfx_loop:
            p4 = mem64[p2]
            if p4 >=s p1 then
                goto .err_mnem
            end
            a0 = p0
            a1 = p4
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .err_mnem
            end
            t1 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.txt] = t1

            a0 = t1
            addr.near @a1, .p_lock
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 1
                mem64[p3 + XI_LOCK] = t0
                goto .pfx_nx
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_rep
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 1
                mem64[p3 + XI_REP] = t0
                goto .pfx_nx
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_repe
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 1
                mem64[p3 + XI_REP] = t0
                goto .pfx_nx
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_repz
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 1
                mem64[p3 + XI_REP] = t0
                goto .pfx_nx
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_repne
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 2
                mem64[p3 + XI_REP] = t0
                goto .pfx_nx
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_repnz
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 2
                mem64[p3 + XI_REP] = t0
                goto .pfx_nx
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_a16
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 16
                mem64[p3 + XI_ASZ] = t0
                goto .pfx_nx
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_a32
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 32
                mem64[p3 + XI_ASZ] = t0
                goto .pfx_nx
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_a64
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 64
                mem64[p3 + XI_ASZ] = t0
                goto .pfx_nx
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_o16
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 16
                mem64[p3 + XI_OSZ] = t0
                goto .pfx_nx
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_o32
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 32
                mem64[p3 + XI_OSZ] = t0
                goto .pfx_nx
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_o64
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 64
                mem64[p3 + XI_OSZ] = t0
                goto .pfx_nx
            end
            goto .got_mnem

        .pfx_nx:
            p4 += 1
            mem64[p2] = p4
            goto .pfx_loop

        .got_mnem:
            a0 = mem64[stack + frame.txt]
            invoke sys.strdup_lower
            mem64[p3 + XI_MNEM] = r0
            p4 += 1
            mem64[p2] = p4

            // Parse comma-separated operands (up to 4)
            t0 = 0
            mem64[stack + frame.nops] = t0
        .op_loop:
            p4 = mem64[p2]
            if p4 >=s p1 then
                goto .ops_eof_chk
            end
            a0 = p0
            a1 = p4
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_NEWLINE then
                goto .ops_eof_chk
            end
            if t0 ~= kyogre.TOK_EOF then
                goto .ops_have_tok
            end
        .ops_eof_chk:
            t1 = mem64[stack + frame.nops]
            if t1 ~= 0 then
                goto .err_mnem          // trailing comma without following operand
            end
            goto .ops_done
        .ops_have_tok:
            t1 = mem64[stack + frame.nops]
            if t1 >=s 4 then
                goto .err_mnem
            end
            a2 = XO_SIZE
            t1 *= a2
            t1 += XI_OPS
            t1 += p3                    // &insn->ops[idx]
            mem64[stack + frame.cur_op] = t1
            a2 = mem64[r0 + kyogre.TK_LINE]
            mem64[t1 + XO_LINE] = a2

            // Optional short/near/far
            if t0 == kyogre.TOK_IDENT then
                a2 = mem64[r0 + kyogre.TK_TEXT]
                mem64[stack + frame.txt] = a2
                a0 = a2
                addr.near @a1, .p_short
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    t1 = mem64[stack + frame.cur_op]
                    t0 = XBR_SHORT
                    mem64[t1 + XO_BRHINT] = t0
                    p4 += 1
                    mem64[p2] = p4
                    goto .chk_sz_reload
                end
                a0 = mem64[stack + frame.txt]
                addr.near @a1, .p_near
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    t1 = mem64[stack + frame.cur_op]
                    t0 = XBR_NEAR
                    mem64[t1 + XO_BRHINT] = t0
                    p4 += 1
                    mem64[p2] = p4
                    goto .chk_sz_reload
                end
                a0 = mem64[stack + frame.txt]
                addr.near @a1, .p_far
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    t1 = mem64[stack + frame.cur_op]
                    t0 = XBR_FAR
                    mem64[t1 + XO_BRHINT] = t0
                    p4 += 1
                    mem64[p2] = p4
                    goto .chk_sz_reload
                end
                goto .chk_sz
            end
            goto .chk_mem

        .chk_sz_reload:
            if p4 >=s p1 then
                goto .err_mnem
            end
            a0 = p0
            a1 = p4
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_IDENT then
                goto .chk_mem
            end
            a2 = mem64[r0 + kyogre.TK_TEXT]
            mem64[stack + frame.txt] = a2
        .chk_sz:
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_byte
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 1
                goto .sz_set
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_word
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 2
                goto .sz_set
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_dword
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 4
                goto .sz_set
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_fword
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 6
                goto .sz_set
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_qword
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 8
                goto .sz_set
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_tword
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 10
                goto .sz_set
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_oword
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 16
                goto .sz_set
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_xmmword
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 16
                goto .sz_set
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_yword
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 32
                goto .sz_set
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_ymmword
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 32
                goto .sz_set
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_zword
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 64
                goto .sz_set
            end
            a0 = mem64[stack + frame.txt]
            addr.near @a1, .p_zmmword
            invoke sys.strcaseeq
            if r0 ~= 0 then
                t0 = 64
                goto .sz_set
            end
            goto .chk_mem
        .sz_set:
            t1 = mem64[stack + frame.cur_op]
            mem64[t1 + XO_SZHINT] = t0
            p4 += 1
            mem64[p2] = p4

        .chk_mem:
            p4 = mem64[p2]
            if p4 >=s p1 then
                goto .err_mnem
            end
            a0 = p0
            a1 = p4
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 == kyogre.TOK_LBRACKET then
                a0 = p0
                a1 = p1
                a2 = p2
                a3 = mem64[stack + frame.file]
                a4 = mem64[stack + frame.cur_op]
                invoke parse_x86_mem
                if r0 == 0 then
                    goto .fail
                end
                goto .op_nx
            end

            if t0 ~= kyogre.TOK_IDENT then
                goto .do_imm
            end
            mem64[stack + frame.tok_p] = r0
            t0 = p4
            t0 += 1
            if t0 <s p1 then
                a0 = p0
                a1 = t0
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_DOT then
                    goto .do_imm
                end
            end
            // Check x87 st(0..7) or bare st
            t0 = mem64[stack + frame.tok_p]
            t1 = mem64[t0 + kyogre.TK_TEXT]
            a2:32 = mem8[t1]
            a2:32 |= 0x20
            if a2:32 == 's' then
                a2:32 = mem8[t1 + 1]
                a2:32 |= 0x20
                if a2:32 == 't' then
                    a2:32 = mem8[t1 + 2]
                    if a2:32 == 0 then
                        // Matched "st"; check for "(N)"
                        t0 = p4
                        t0 += 3
                        if t0 <s p1 then
                            a0 = p0
                            a1 = p4
                            a1 += 1
                            invoke lexer.tok_ptr
                            t0 = mem64[r0 + kyogre.TK_KIND]
                            if t0 == kyogre.TOK_LPAREN then
                                a0 = p0
                                a1 = p4
                                a1 += 2
                                invoke lexer.tok_ptr
                                t0 = mem64[r0 + kyogre.TK_KIND]
                                if t0 == kyogre.TOK_INT then
                                    t1 = mem64[r0 + kyogre.TK_LO]
                                    if t1 <=u 7 then
                                        mem64[stack + frame.st_idx] = t1
                                        a0 = p0
                                        a1 = p4
                                        a1 += 3
                                        invoke lexer.tok_ptr
                                        t0 = mem64[r0 + kyogre.TK_KIND]
                                        if t0 == kyogre.TOK_RPAREN then
                                            a2 = mem64[stack + frame.cur_op]
                                            t0 = XOP_REG
                                            mem64[a2 + XO_KIND] = t0
                                            t0 = XR_ST
                                            mem64[a2 + XO_RCLS] = t0
                                            t0 = mem64[stack + frame.st_idx]
                                            mem64[a2 + XO_RNUM] = t0
                                            p4 += 4
                                            mem64[p2] = p4
                                            goto .op_nx
                                        end
                                    end
                                end
                            end
                        end
                        a2 = mem64[stack + frame.cur_op]
                        t0 = XOP_REG
                        mem64[a2 + XO_KIND] = t0
                        t0 = XR_ST
                        mem64[a2 + XO_RCLS] = t0
                        t0 = 0
                        mem64[a2 + XO_RNUM] = t0
                        p4 += 1
                        mem64[p2] = p4
                        goto .op_nx
                    end
                end
            end
            a0 = t1
            invoke parse_reg
            if r0 == 0 then
                goto .do_imm
            end
            t1 = mem64[stack + frame.cur_op]
            t0 = XOP_REG
            mem64[t1 + XO_KIND] = t0
            mem64[t1 + XO_RCLS] = r0
            mem64[t1 + XO_RNUM] = r1
            p4 += 1
            mem64[p2] = p4
            goto .op_nx

        .do_imm:
            a0 = p0
            a1 = p1
            a2 = p2
            a3 = mem64[stack + frame.file]
            invoke expr.parse
            if r0 == 0 then
                goto .fail
            end
            mem64[stack + frame.txt] = r0 // first expr*
            p4 = mem64[p2]
            if p4 <s p1 then
                a0 = p0
                a1 = p4
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_COLON then
                    // Far pointer seg:off
                    p4 += 1
                    mem64[p2] = p4
                    a0 = p0
                    a1 = p1
                    a2 = p2
                    a3 = mem64[stack + frame.file]
                    invoke expr.parse
                    if r0 == 0 then
                        goto .fail
                    end
                    a2 = mem64[stack + frame.cur_op]
                    t0 = XOP_FAR_PTR
                    mem64[a2 + XO_KIND] = t0
                    t1 = mem64[stack + frame.txt]
                    mem64[a2 + XO_BASE_CLS] = t1
                    mem64[a2 + XO_BASE_NUM] = r0
                    goto .op_nx
                end
            end
            a2 = mem64[stack + frame.cur_op]
            t0 = XOP_IMM
            mem64[a2 + XO_KIND] = t0
            t1 = mem64[stack + frame.txt]
            mem64[a2 + XO_BASE_CLS] = t1

        .op_nx:
            t1 = mem64[stack + frame.nops]
            t1 += 1
            mem64[stack + frame.nops] = t1
            p4 = mem64[p2]
            if p4 >=s p1 then
                goto .ops_done
            end
            a0 = p0
            a1 = p4
            invoke lexer.tok_ptr
            t0 = mem64[r0 + kyogre.TK_KIND]
            if t0 ~= kyogre.TOK_COMMA then
                goto .ops_done
            end
            p4 += 1
            mem64[p2] = p4
            goto .op_loop

        .ops_done:
            t1 = mem64[stack + frame.nops]
            mem64[p3 + XI_NOPS] = t1
            r0 = p3
            goto .ret

        .err_mnem:
            a0 = mem64[stack + frame.file]
            a1 = mem64[p3 + XI_LINE]
            addr.near @a2, .m_badins
            invoke sys.diag_err
        .fail:
            r0 = 0
        .ret:
        end
        ret
    end

.p_lock:  byte "lock",0
.p_rep:   byte "rep",0
.p_repe:  byte "repe",0
.p_repz:  byte "repz",0
.p_repne: byte "repne",0
.p_repnz: byte "repnz",0
.p_a16:   byte "a16",0
.p_a32:   byte "a32",0
.p_a64:   byte "a64",0
.p_o16:   byte "o16",0
.p_o32:   byte "o32",0
.p_o64:   byte "o64",0
.p_short: byte "short",0
.p_near:  byte "near",0
.p_far:   byte "far",0
.p_byte:  byte "byte",0
.p_word:  byte "word",0
.p_dword:   byte "dword",0
.p_fword:   byte "fword",0
.p_qword:   byte "qword",0
.p_tword:   byte "tword",0
.p_oword:   byte "oword",0
.p_xmmword: byte "xmmword",0
.p_yword:   byte "yword",0
.p_ymmword: byte "ymmword",0
.p_zword:   byte "zword",0
.p_zmmword: byte "zmmword",0
.m_badins:  byte "malformed x86 instruction", 0

align 4
// ---- Candidate Builder & Tie-Breaker ----

// cand_consider(arg0=best*, arg1=cand*)
cand_consider:
    do portable
        let best @ abi.arg0, cand @ abi.arg1
        let a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        a2:32 = mem8[cand + XC_VALID]
        if a2:32 == 0 then
            ret
        end
        a3:32 = mem8[best + XC_VALID]
        if a3:32 == 0 then
            goto .copy
        end
        a2:32 = mem8[cand + XC_LEN]
        a3:32 = mem8[best + XC_LEN]
        if a2:32 <u a3:32 then
            goto .copy
        end
        if a2:32 >u a3:32 then
            ret
        end
        // Tie: lexicographic compare
        a4 = 0
        a5 = cand
        a5 += XC_BYTES
        a3 = best
        a3 += XC_BYTES
        while a4 <s a2 do
            t0:32 = mem8[a5 + a4]
            t1:32 = mem8[a3 + a4]
            if t0:32 <u t1:32 then
                goto .copy
            end
            if t0:32 >u t1:32 then
                ret
            end
            a4 += 1
        end
        ret
    .copy:
        t0 = mem64[cand]
        mem64[best] = t0
        t0 = mem64[cand + 8]
        mem64[best + 8] = t0
        t0 = mem64[cand + 16]
        mem64[best + 16] = t0
        ret
    end

// build_cand(arg0=EmitSpec*, arg1=X86Cand*) -> ret0=ok(1/0)
build_cand:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4

        // Fast frameless path: a0=es, a1=out, a2=out+XC_BYTES (advancing cursor)
        t0 = 0
        mem64[a1] = t0
        a2 = a1
        a2 += XC_BYTES
        a3 = mem64[a0 + ES_REX]         // rex
        t0 = a3
        t0 &= 0x300                     // bit 8=use_vex, bit 9=use_evex
        if t0 ~= 0 then
            goto .vex_evex
        end

        // Legacy + REX prefixes
        a4 = a3
        a4 &= 0x1f                      // need_rex = W|R|X|B|force
        if a4 ~= 0 then
            t0 = mem64[a0 + ES_MBITS]
            if t0 ~= 64 then
                r0 = 0
                ret
            end
            t0 = a3
            t0 &= 0x20                  // forbid_rex (ah/ch/dh/bh)
            if t0 ~= 0 then
                r0 = 0
                ret
            end
        end
        a5 = mem64[a0 + ES_PFX]
        if a5 ~= 0 then
            t0 = a5
            t0 >>= 1
            t0 &= 3
            if t0 == 1 then
                t1:32 = 0xf3
                mem8[a2] = t1:32
                a2 += 1
            else
                if t0 == 2 then
                    t1:32 = 0xf2
                    mem8[a2] = t1:32
                    a2 += 1
                end
            end
            // Segment override
            t0 = a5
            t0 >>= 16
            t0 &= 255
            if t0 ~= 0 then
                t0 -= 1
                addr.near @t1, .seg_bytes
                t0:32 = mem8[t1 + t0]
                mem8[a2] = t0:32
                a2 += 1
            end
            // 67 prefix
            t0 = a5
            t0 &= 0x10
            if t0 ~= 0 then
                t1:32 = 0x67
                mem8[a2] = t1:32
                a2 += 1
            end
            // 66 prefix
            t0 = a5
            t0 &= 8
            if t0 ~= 0 then
                t1:32 = 0x66
                mem8[a2] = t1:32
                a2 += 1
            end
            // LOCK prefix
            t0 = a5
            t0 &= 1
            if t0 ~= 0 then
                t1:32 = 0xf0
                mem8[a2] = t1:32
                a2 += 1
            end
            // Mandatory prefix
            t0 = a5
            t0 >>= 8
            t0 &= 255
            if t0 ~= 0 then
                mem8[a2] = t0:32
                a2 += 1
            end
        end
        // REX
        if a4 ~= 0 then
            a3 &= 15
            a3 |= 0x40
            mem8[a2] = a3:32
            a2 += 1
        end

    .emit_op:
        a3 = mem64[a0 + ES_OPLEN]
        a4 = mem64[a0 + ES_OP0]
        if a3 == 1 then
            mem8[a2] = a4:32
            a2 += 1
        else
            if a3 == 2 then
                mem16[a2] = a4:32
                a2 += 2
            else
                if a3 == 3 then
                    mem16[a2] = a4:32
                    a4 >>= 16
                    mem8[a2 + 2] = a4:32
                    a2 += 3
                else
                    a5 = 0
                    while a5 <s a3 do
                        mem8[a2] = a4:32
                        a2 += 1
                        a4 >>= 8
                        a5 += 1
                    end
                end
            end
        end

        // ModRM + SIB
        a3 = mem64[a0 + ES_MODRM]
        t0 = a3
        t0 &= 1
        if t0 == 0 then
            goto .emit_imm
        end
        a4 = a3
        a4 >>= 8
        a4 &= 3
        a4 <<= 6
        a5 = a3
        a5 >>= 16
        a5 &= 7
        a5 <<= 3
        a4 |= a5
        a5 = a3
        a5 >>= 24
        a5 &= 7
        a4 |= a5
        mem8[a2] = a4:32
        a2 += 1
        t0 = a3
        t0 >>= 32
        t0 &= 1
        if t0 ~= 0 then
            a3 >>= 40
            mem8[a2] = a3:32
            a2 += 1
        end

        // Displacement
        a3 = mem64[a0 + ES_DBYTES]
        if a3 == 0 then
            goto .emit_imm
        end
        a4 = mem64[a0 + ES_DISPU32]
        t0 = mem64[state + kyogre.ST_TMP_BUF]
        a5 = mem64[t0 + XR_DREL_OFF]
        t1 = a5
        t1 &= 1
        if t1 ~= 0 then
            a4 = 0
            t1:32 = 1
            mem8[a1 + XC_RL_H] = t1:32
            t1 = a2
            t1 -= a1
            t1 -= XC_BYTES
            mem8[a1 + XC_RL_O] = t1:32
            t1 = a5
            t1 >>= 8
            mem8[a1 + XC_RL_T] = t1:32
            t1 = a5
            t1 >>= 16
            mem16[a1 + XC_RL_S] = t1:32
            t1 = a5
            t1 &= 2
            if t1 ~= 0 then
                t1 = mem64[a0 + ES_IBYTES]
                t0 = mem64[a0 + ES_I2BYTES]
                t1 += t0
                t1 += a3
                t1 = -t1
            else
                t1 = 0
            end
            mem8[a1 + XC_RL_A] = t1:32
        else
            t0 = mem64[a0 + ES_RIPREL]
            if t0 ~= 0 then
                t0 = mem64[a0 + ES_UNRES]
                if t0 ~= 0 then
                    a4 = 0
                else
                    t1 = mem64[a0 + ES_IBYTES]
                    t0 = mem64[a0 + ES_I2BYTES]
                    t1 += t0
                    t0 = a2
                    t0 -= a1
                    t0 -= XC_BYTES
                    t1 += t0
                    t1 += 4
                    t0 = mem64[a0 + ES_ADDR]
                    t1 += t0
                    a4 = mem64[a0 + ES_RIPTGT]
                    a4 -= t1
                end
            end
        end
        if a3 == 1 then
            mem8[a2] = a4:32
            a2 += 1
        else
            if a3 == 4 then
                mem32[a2] = a4:32
                a2 += 4
            else
                if a3 == 2 then
                    mem16[a2] = a4:32
                    a2 += 2
                else
                    a5 = 0
                    while a5 <s a3 do
                        mem8[a2] = a4:32
                        a2 += 1
                        a4 >>= 8
                        a5 += 1
                    end
                end
            end
        end

    .emit_imm:
        a3 = mem64[a0 + ES_IBYTES]
        if a3 == 0 then
            goto .chk_imm2
        end
        a4 = mem64[a0 + ES_IVAL]
        t0 = mem64[state + kyogre.ST_TMP_BUF]
        a5 = mem64[t0 + XR_IREL_OFF]
        t1 = a5
        t1 &= 1
        if t1 ~= 0 then
            a4 = 0
            t1:32 = 1
            mem8[a1 + XC_RL_H] = t1:32
            t1 = a2
            t1 -= a1
            t1 -= XC_BYTES
            mem8[a1 + XC_RL_O] = t1:32
            t1 = a5
            t1 >>= 8
            mem8[a1 + XC_RL_T] = t1:32
            t1 = a5
            t1 >>= 16
            mem16[a1 + XC_RL_S] = t1:32
            t1 = a5
            t1 &= 2
            if t1 ~= 0 then
                t1 = mem64[a0 + ES_I2BYTES]
                t1 += a3
                t1 = -t1
            else
                t1 = 0
            end
            mem8[a1 + XC_RL_A] = t1:32
        end
        if a3 == 1 then
            mem8[a2] = a4:32
            a2 += 1
        else
            if a3 == 4 then
                mem32[a2] = a4:32
                a2 += 4
            else
                if a3 == 8 then
                    mem64[a2] = a4
                    a2 += 8
                else
                    if a3 == 2 then
                        mem16[a2] = a4:32
                        a2 += 2
                    else
                        a5 = 0
                        while a5 <s a3 do
                            mem8[a2] = a4:32
                            a2 += 1
                            a4 >>= 8
                            a5 += 1
                        end
                    end
                end
            end
        end

    .chk_imm2:
        a3 = mem64[a0 + ES_I2BYTES]
        if a3 ~= 0 then
            a4 = mem64[a0 + ES_I2VAL]
            a5 = 0
            while a5 <s a3 do
                mem8[a2] = a4:32
                a2 += 1
                a4 >>= 8
                a5 += 1
            end
        end

        t0:32 = 1
        mem8[a1 + XC_VALID] = t0:32
        a2 -= a1
        a2 -= XC_BYTES
        mem8[a1 + XC_LEN] = a2:32
        r0 = 1
        ret

    .vex_evex:
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4
            p0 = a0                     // es
            p1 = a1                     // out
            p2 = a2                     // bytes*
            p3 = 0                      // len = 0
            p4 = a3                     // rex
            a2 = mem64[p0 + ES_PFX]     // pfx

            t0 = p4
            t0 &= 0x200                 // bit 9 = use_evex
            if t0 ~= 0 then
                goto .emit_evex
            end

            // ---- VEX Prefix Emission ----
            t0 = mem64[p0 + ES_MBITS]
            if t0 ~= 64 then
                t1 = p4
                t1 &= 7                 // R/X/B require 64-bit
                if t1 ~= 0 then
                    goto .vex_fail
                end
                t1 = p4
                t1 >>= 24
                t1 &= 15
                if t1 >=s 8 then
                    goto .vex_fail
                end
            end
            // Segment override before VEX
            t0 = a2
            t0 >>= 16
            t0 &= 255
            if t0 ~= 0 then
                t0 -= 1
                addr.near @t1, .seg_bytes
                a3:32 = mem8[t1 + t0]
                mem8[p2 + p3] = a3:32
                p3 += 1
            end
            t0 = a2
            t0 &= 0x10                  // bit 4 = 67
            if t0 ~= 0 then
                a3:32 = 0x67
                mem8[p2 + p3] = a3:32
                p3 += 1
            end
            // Unpack VEX fields: B(a0), X(a1), ~R(a3), map(a4), pp(a5), L(t0), W(t1), ~vvvv(a2)
            a0 = p4
            a0 &= 1                     // B
            a1 = p4
            a1 >>= 1
            a1 &= 1                     // X
            a3 = p4
            a3 >>= 2
            a3 &= 1
            a3 ~= 1                     // ~R
            a4 = p4
            a4 >>= 12
            a4 &= 31                    // map
            a5 = p4
            a5 >>= 18
            a5 &= 3                     // pp
            t0 = p4
            t0 >>= 20
            t0 &= 1                     // L
            t1 = p4
            t1 >>= 21
            t1 &= 1                     // W
            a2 = p4
            a2 >>= 24
            a2 &= 15
            a2 ~= 15                    // ~vvvv
            // 2-byte VEX (C5) when map==1 && W==0 && X==0 && B==0
            if a4 == 1 then
                if t1 == 0 then
                    if a1 == 0 then
                        if a0 == 0 then
                            a0:32 = 0xc5
                            mem8[p2 + p3] = a0:32
                            p3 += 1
                            a3 <<= 7
                            a2 <<= 3
                            t0 <<= 2
                            a3 |= a2
                            a3 |= t0
                            a3 |= a5
                            mem8[p2 + p3] = a3:32
                            p3 += 1
                            goto .vex_ok
                        end
                    end
                end
            end
            // 3-byte VEX (C4)
            a1 ~= 1                     // ~X
            a0 ~= 1                     // ~B
            a3 <<= 7
            a1 <<= 6
            a0 <<= 5
            a3 |= a1
            a3 |= a0
            a3 |= a4
            a0:32 = 0xc4
            mem8[p2 + p3] = a0:32
            p3 += 1
            mem8[p2 + p3] = a3:32
            p3 += 1
            t1 <<= 7
            a2 <<= 3
            t0 <<= 2
            t1 |= a2
            t1 |= t0
            t1 |= a5
            mem8[p2 + p3] = t1:32
            p3 += 1
            goto .vex_ok

        .emit_evex:
            // ---- EVEX Prefix Emission ----
            t0 = mem64[p0 + ES_MBITS]
            if t0 ~= 64 then
                goto .vex_fail
            end
            // Segment override before EVEX
            t0 = a2
            t0 >>= 16
            t0 &= 255
            if t0 ~= 0 then
                t0 -= 1
                addr.near @t1, .seg_bytes
                a3:32 = mem8[t1 + t0]
                mem8[p2 + p3] = a3:32
                p3 += 1
            end
            t0 = a2
            t0 &= 0x10                  // bit 4 = 67
            if t0 ~= 0 then
                a3:32 = 0x67
                mem8[p2 + p3] = a3:32
                p3 += 1
            end
            a3:32 = 0x62
            mem8[p2 + p3] = a3:32
            p3 += 1
            // P0: (~R<<7) | (~X<<6) | (~B<<5) | (~R'<<4) | mm
            a0 = p4
            a0 &= 1
            a0 ~= 1                     // ~B
            a1 = p4
            a1 >>= 1
            a1 &= 1
            a1 ~= 1                     // ~X
            a3 = p4
            a3 >>= 2
            a3 &= 1
            a3 ~= 1                     // ~R
            a4 = p4
            a4 >>= 6
            a4 &= 1
            a4 ~= 1                     // ~R'
            a5 = p4
            a5 >>= 12
            a5 &= 3                     // mm
            a3 <<= 7
            a1 <<= 6
            a0 <<= 5
            a4 <<= 4
            a3 |= a1
            a3 |= a0
            a3 |= a4
            a3 |= a5
            mem8[p2 + p3] = a3:32
            p3 += 1
            // P1: (W<<7) | ((~vvvv&15)<<3) | 4 | pp
            a0 = p4
            a0 >>= 22
            a0 &= 1                     // W
            a1 = p4
            a1 >>= 24
            a1 &= 15
            a1 ~= 15                    // ~vvvv
            a3 = p4
            a3 >>= 18
            a3 &= 3                     // pp
            a0 <<= 7
            a1 <<= 3
            a0 |= a1
            a0 |= 4
            a0 |= a3
            mem8[p2 + p3] = a0:32
            p3 += 1
            // P2: (LL<<5) | (~V'<<3) | aaa
            a0 = p4
            a0 >>= 20
            a0 &= 3                     // LL
            a1 = p4
            a1 >>= 28
            a1 &= 1
            a1 ~= 1                     // ~V'
            a3 = p4
            a3 >>= 29
            a3 &= 7                     // aaa
            a0 <<= 5
            a1 <<= 3
            a0 |= a1
            a0 |= a3
            mem8[p2 + p3] = a0:32
            p3 += 1
            goto .vex_ok

        .vex_fail:
            a2 = 0
            goto .vex_end
        .vex_ok:
            a0 = p0
            a1 = p1
            a2 = p2
            a2 += p3
        .vex_end:
        end
        if a2 == 0 then
            r0 = 0
            ret
        end
        goto .emit_op
    end
.seg_bytes: byte 0x26, 0x2e, 0x36, 0x3e, 0x64, 0x65

align 4
// Public helper: es_init(arg0=es, arg1=insn, arg2=mode_bits)
es_init:
    do portable
        let es_p @ abi.arg0, insn @ abi.arg1, mbits @ abi.arg2
        let i @ abi.arg3, z @ abi.arg4, t0 @ abi.t0, t1 @ abi.t1
        z = 0
        mem64[es_p + ES_MBITS] = mbits
        t0 = mem64[state + kyogre.ST_CUR_DOLLAR]
        mem64[es_p + ES_ADDR] = t0
        t0 = mem64[state + kyogre.ST_ALLOW_UNRES]
        mem64[es_p + ES_UNRES] = t0
        t0 = mem64[insn + XI_LOCK]
        t1 = mem64[insn + XI_REP]
        t1 <<= 1
        t0 |= t1
        mem64[es_p + ES_PFX] = t0
        mem64[es_p + 32] = z
        mem64[es_p + 40] = z
        mem64[es_p + 48] = z
        mem64[es_p + 56] = z
        mem64[es_p + 64] = z
        mem64[es_p + 72] = z
        mem64[es_p + 80] = z
        mem64[es_p + 88] = z
        mem64[es_p + 96] = z
        mem64[es_p + 104] = z
        mem64[es_p + 112] = z
        mem64[es_p + 120] = z
        t0 = mem64[state + kyogre.ST_TMP_BUF]
        mem64[t0 + XR_DREL_OFF] = z
        mem64[t0 + XR_IREL_OFF] = z
        ret
    end

// Helper: es_apply_osize(arg0=es, arg1=sz_bytes, arg2=default64)
es_apply_osize:
    do portable
        let es_p @ abi.arg0, sz @ abi.arg1, def64 @ abi.arg2
        let mb @ abi.arg3, t0 @ abi.t0
        mb = mem64[es_p + ES_MBITS]
        if sz == 2 then
            if mb ~= 16 then
                t0 = mem64[es_p + ES_PFX]
                t0 |= 8                 // 66
                mem64[es_p + ES_PFX] = t0
            end
            ret
        end
        if sz == 4 then
            if mb == 16 then
                t0 = mem64[es_p + ES_PFX]
                t0 |= 8                 // 66
                mem64[es_p + ES_PFX] = t0
            end
            ret
        end
        if sz == 8 then
            if def64 == 0 then
                t0 = mem64[es_p + ES_REX]
                t0 |= 8                 // REX.W
                mem64[es_p + ES_REX] = t0
            end
        end
        ret
    end

// es_apply_rm_reg(arg0=es, arg1=rcls, arg2=rnum)
es_apply_rm_reg:
    do portable
        let es_p @ abi.arg0, rcls @ abi.arg1, rnum @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, t0 @ abi.t0
        a3 = mem64[es_p + ES_MODRM]
        a3 |= 1                         // has_modrm
        a3 |= 0x300                     // mod=3 (3<<8)
        a4 = rnum
        a4 &= 7
        a4 <<= 24
        a3 |= a4
        mem64[es_p + ES_MODRM] = a3
        a3 = mem64[es_p + ES_REX]
        if rnum >=s 8 then
            a3 |= 1                     // REX.B
        end
        if rcls == XR_GP64 then
            t0 = mem64[es_p + ES_MBITS]
            if t0 ~= 64 then
                a3 |= 0x10              // XR_GP64 illegal outside 64-bit mode
            end
        else
            if rcls == XR_GP8 then
                if rnum >=s 4 then
                    a3 |= 0x10          // force REX for spl..r15b
                end
            else
                if rcls == XR_GP8H then
                    a3 |= 0x20          // forbid REX
                end
            end
        end
        mem64[es_p + ES_REX] = a3
        ret
    end

// es_apply_reg_fld(arg0=es, arg1=rcls, arg2=rnum)
es_apply_reg_fld:
    do portable
        let es_p @ abi.arg0, rcls @ abi.arg1, rnum @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, t0 @ abi.t0
        a3 = mem64[es_p + ES_MODRM]
        a4 = rnum
        a4 &= 7
        a4 <<= 16
        a3 |= a4
        mem64[es_p + ES_MODRM] = a3
        a3 = mem64[es_p + ES_REX]
        if rnum >=s 8 then
            a3 |= 4                     // REX.R
        end
        if rcls == XR_GP64 then
            t0 = mem64[es_p + ES_MBITS]
            if t0 ~= 64 then
                a3 |= 0x10
            end
        else
            if rcls == XR_GP8 then
                if rnum >=s 4 then
                    a3 |= 0x10
                end
            else
                if rcls == XR_GP8H then
                    a3 |= 0x20
                end
            end
        end
        mem64[es_p + ES_REX] = a3
        ret
    end

// es_apply_rm_mem(arg0=es, arg1=EncMem*)
es_apply_rm_mem:
    do portable
        let es_p @ abi.arg0, em @ abi.arg1
        let pack @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        pack = mem64[em + EM_PACK]
        a3 = pack
        a3 &= 3                         // mod
        a3 <<= 8
        a4 = pack
        a4 >>= 8
        a4 &= 7                         // rm
        a4 <<= 24
        t0 = mem64[es_p + ES_MODRM]
        t0 |= 1
        t0 |= a3
        t0 |= a4
        t1 = mem64[em + EM_SIBFLAG]
        if t1 ~= 0 then
            a5 = 1
            a5 <<= 32
            t0 |= a5
            a5 = pack
            a5 >>= 16
            a5 &= 255                   // sib
            a5 <<= 40
            t0 |= a5
        end
        mem64[es_p + ES_MODRM] = t0
        a5 = pack
        a5 >>= 28
        a5 &= 15                        // disp_bytes
        mem64[es_p + ES_DBYTES] = a5
        t0 = mem64[em + EM_DISPU32]
        mem64[es_p + ES_DISPU32] = t0
        t0 = mem64[em + EM_RIPREL]
        mem64[es_p + ES_RIPREL] = t0
        t0 = mem64[em + EM_RIPTGT]
        mem64[es_p + ES_RIPTGT] = t0
        // REX.B / REX.X
        t0 = mem64[es_p + ES_REX]
        t1 = pack
        t1 &= 0x1000000                 // bit 24 = rex_b
        if t1 ~= 0 then
            t0 |= 1
        end
        t1 = pack
        t1 &= 0x2000000                 // bit 25 = rex_x
        if t1 ~= 0 then
            t0 |= 2
        end
        mem64[es_p + ES_REX] = t0
        // seg override & 67 prefix
        t0 = mem64[es_p + ES_PFX]
        t1 = mem64[em + EM_SEG]
        if t1 >=s 0 then
            t1 += 1
            t1 <<= 16
            t0 |= t1
        end
        t1 = mem64[em + EM_ASZ]
        a5 = mem64[es_p + ES_MBITS]
        if t1 ~= a5 then
            t0 |= 0x10                  // 67
        end
        mem64[es_p + ES_PFX] = t0
        t0 = mem64[state + kyogre.ST_TMP_BUF]
        t1 = mem64[t0 + XR_EM_OFF]
        mem64[t0 + XR_DREL_OFF] = t1
        ret
    end

// ---- Memory Resolver ----
// resolve_mem(arg0=insn, arg1=op, arg2=mode_bits, arg3=EncMem*) -> ret0=ok(1/0)
resolve_mem:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out: u64, asz: u64, bcls: u64, icls: u64, dlo: u64, dhi: u64, dflg: u64), align 16
            p0 = a0                     // insn
            p1 = a1                     // op
            p2 = a2                     // mode_bits
            p3 = a3                     // out EncMem*
            mem64[stack + frame.out] = a3

            // Zero out EncMem (EM_SIZE = 80; EM_SEG=16 set right after)
            t1 = 0
            mem64[p3] = t1
            mem64[p3 + 8] = t1
            mem64[p3 + 24] = t1
            mem64[p3 + 32] = t1
            mem64[p3 + 40] = t1
            mem64[p3 + 48] = t1
            mem64[p3 + 56] = t1
            mem64[p3 + 64] = t1
            mem64[p3 + 72] = t1
            t0 = mem64[p1 + XO_RCLS]    // seg_override
            mem64[p3 + EM_SEG] = t0

            // Determine address size
            p4 = mem64[p0 + XI_ASZ]
            if p4 == 0 then
                p4 = p2
            end
            a4 = mem64[p1 + XO_BASE_CLS]
            a5 = mem64[p1 + XO_IDX_CLS]
            mem64[stack + frame.bcls] = a4
            mem64[stack + frame.icls] = a5

            // Validate base register class (0, GP16, GP32, GP64, or RIP)
            t0 = 0
            if a4 ~= 0 then
                if a4 == XR_GP16 then
                    t0 = 16
                else
                    if a4 == XR_GP32 then
                        t0 = 32
                    else
                        if a4 == XR_GP64 then
                            t0 = 64
                        else
                            if a4 ~= XR_RIP then
                                goto .fail
                            end
                            t0 = 64
                        end
                    end
                end
            end
            // Validate index register class (0, GP16, GP32, or GP64; must match base)
            if a5 ~= 0 then
                if a5 == XR_GP16 then
                    t1 = 16
                else
                    if a5 == XR_GP32 then
                        t1 = 32
                    else
                        if a5 ~= XR_GP64 then
                            goto .fail
                        end
                        t1 = 64
                    end
                end
                if t0 ~= 0 then
                    if t0 ~= t1 then
                        goto .fail
                    end
                else
                    t0 = t1
                end
            end
            if t0 ~= 0 then
                p4 = t0
            end
            // Validate address size against CPU mode
            if p4 == 64 then
                if p2 ~= 64 then
                    goto .fail
                end
            else
                if p4 == 16 then
                    if p2 == 64 then
                        goto .fail
                    end
                    if a5 ~= 0 then
                        t0 = mem64[p1 + XO_SCALE]
                        if t0 ~= 1 then
                            goto .fail
                        end
                    end
                end
            end
            mem64[p3 + EM_ASZ] = p4
            mem64[stack + frame.asz] = p4

            // Evaluate disp if present
            t0 = mem64[state + kyogre.ST_TMP_BUF]
            t1 = 0
            mem64[t0 + XR_EM_OFF] = t1
            mem64[stack + frame.dlo] = t1
            mem64[stack + frame.dhi] = t1
            mem64[stack + frame.dflg] = t1
            a0 = mem64[p1 + XO_DISP]
            if a0 ~= 0 then
                invoke expr.eval
                if a3 == 0 then
                    goto .fail
                end
                mem64[stack + frame.dlo] = r0
                mem64[stack + frame.dhi] = a1
                mem64[stack + frame.dflg] = a2
                mem64[p3 + EM_RAW_LO] = r0
                // Check explicit relocation operator: gotpcrel(sym) or tpoff(sym)
                t0 = mem64[state + kyogre.ST_EV_ROP]
                if t0 ~= 0 then
                    t1 = mem64[state + kyogre.ST_OUT_FMT]
                    if t1 ~= kyogre.FMT_ELF64_OBJ then
                        goto .fail
                    end
                    if p2 ~= 64 then
                        goto .fail
                    end
                    a4 = mem64[state + kyogre.ST_EV_RSYM]
                    if a4 <s 0 then
                        goto .fail
                    end
                    if t0 == kyogre.RELOC_OP_GOTPCREL then
                        a0 = mem64[stack + frame.bcls]
                        a1 = mem64[stack + frame.icls]
                        a0 |= a1
                        if a0 ~= 0 then
                            goto .fail
                        end
                        t1 = mem64[p1 + XO_RNUM]
                        if t1 == XAM_ABS then
                            goto .fail
                        end
                        a0 = mem64[state + kyogre.ST_TMP_BUF]
                        a1 = mem64[state + kyogre.ST_EV_RADD]
                        mem64[a0 + XR_ADD_OFF] = a1
                        a4 <<= 16
                        t1 = 3 | (elf64_obj.R_X86_64_GOTPCREL << 8)
                        a4 |= t1
                        mem64[a0 + XR_EM_OFF] = a4
                        goto .is_rip_raw
                    end
                    if t0 ~= kyogre.RELOC_OP_TPOFF then
                        goto .fail
                    end
                    // tpoff(sym): not RIP-rel; record R_X86_64_TPOFF32, zero disp, force disp32
                    t1 = mem64[p1 + XO_RNUM]
                    if t1 == XAM_REL then
                        goto .fail
                    end
                    t1 = mem64[stack + frame.bcls]
                    if t1 == XR_RIP then
                        goto .fail
                    end
                    a0 = mem64[state + kyogre.ST_TMP_BUF]
                    a1 = mem64[state + kyogre.ST_EV_RADD]
                    mem64[a0 + XR_ADD_OFF] = a1
                    a4 <<= 16
                    t1 = 1 | (elf64_obj.R_X86_64_TPOFF32 << 8)
                    a4 |= t1
                    mem64[a0 + XR_EM_OFF] = a4
                    t1 = 0
                    mem64[stack + frame.dlo] = t1
                    mem64[stack + frame.dhi] = t1
                    t1 = mem64[stack + frame.dflg]
                    t1 &= ~kyogre.EVF_ADDR
                    t1 |= kyogre.EVF_LABEL_DEP
                    mem64[stack + frame.dflg] = t1
                end
            end

            // Reject RIP as index register
            a5 = mem64[stack + frame.icls]
            if a5 == XR_RIP then
                goto .fail
            end
            // Handle explicit [rip + disp] in 64-bit mode
            a4 = mem64[stack + frame.bcls]
            if a4 == XR_RIP then
                if p2 ~= 64 then
                    goto .fail
                end
                if a5 ~= 0 then
                    goto .fail
                end
                t0 = mem64[stack + frame.dflg]
                t0 &= kyogre.EVF_ADDR
                if t0 ~= 0 then
                    goto .is_rip
                end
                // Constant RIP-relative displacement: mod=0, rm=5, disp32
                a0 = mem64[stack + frame.dlo]
                a1 = mem64[stack + frame.dhi]
                a2 = mem64[stack + frame.dflg]
                a3 = 4
                a4 = 2
                invoke imm_fits_sz
                if r0 == 0 then
                    goto .fail
                end
                movi @t0, 0x40000500    // mod=0, rm=5, dbytes=4
                mem64[p3 + EM_PACK] = t0
                t0 = mem64[stack + frame.dlo]
                t0:32 = t0:32           // zero-extend low 32 bits
                mem64[p3 + EM_DISPU32] = t0
                t0 = 1
                mem64[p3 + EM_VALID] = t0
                r0 = 1
                goto .ret
            end

            // Check explicit [rel ...]
            t0 = mem64[p1 + XO_RNUM]    // addr_mode
            if t0 == XAM_REL then
                goto .is_rip
            end
            // In 64-bit mode with AUTO and disp is VAL_ADDR:
            if p2 == 64 then
                if t0 == 0 then
                    t1 = mem64[stack + frame.dflg]
                    t1 &= kyogre.EVF_ADDR
                    if t1 ~= 0 then
                        t1 = a4
                        t1 |= a5
                        if t1 == 0 then
                            goto .is_rip
                        end
                        // Error: [item + rbx] in 64-bit mode
                        a0 = mem64[p0 + XI_FILE]
                        a1 = mem64[p1 + XO_LINE]
                        addr.near @a2, .m_rip_idx
                        invoke sys.diag_err
                        goto .fail
                    end
                end
            end
            goto .not_rip64

        .is_rip:
            a0 = mem64[state + kyogre.ST_EV_RSYM]
            a1 = 1
            invoke core.symbol_needs_reloc
            if r0 ~= 0 then
                a4 = mem64[state + kyogre.ST_EV_RSYM]
                a0 = mem64[state + kyogre.ST_TMP_BUF]
                a1 = mem64[state + kyogre.ST_EV_RADD]
                mem64[a0 + XR_ADD_OFF] = a1
                a4 <<= 16
                t1 = 3 | (elf64_obj.R_X86_64_PC32 << 8)
                a4 |= t1
                mem64[a0 + XR_EM_OFF] = a4
            end
        .is_rip_raw:
            t0 = 1
            mem64[p3 + EM_RIPREL] = t0
            t1 = mem64[stack + frame.dlo]
            mem64[p3 + EM_RIPTGT] = t1
            movi @t1, 0x40000500        // mod=0, rm=5, dbytes=4
            mem64[p3 + EM_PACK] = t1
            mem64[p3 + EM_VALID] = t0
            r0 = 1
            goto .ret

        .not_rip64:
            // Validate displacement range against addressing width
            t0 = mem64[p1 + XO_DISP]
            if t0 ~= 0 then
                a0 = mem64[stack + frame.dlo]
                a1 = mem64[stack + frame.dhi]
                a2 = mem64[stack + frame.dflg]
                a3 = 4
                a4 = 0
                if p4 == 16 then
                    a3 = 2
                else
                    if p4 == 64 then
                        a4 = 2          // signed i32 for 64-bit addressing
                    end
                end
                invoke imm_fits_sz
                if r0 == 0 then
                    goto .fail
                end
            end

            a4 = mem64[stack + frame.bcls]
            a5 = mem64[stack + frame.icls]
            // 16-bit addressing
            if p4 == 16 then
                t0 = a4
                t0 |= a5
                if t0 == 0 then
                    // [disp16]
                    t0 = 1
                    mem64[p3 + EM_ABS_ONLY] = t0
                    movi @t1, 0x20000600 // mod=0, rm=6, dbytes=2
                    mem64[p3 + EM_PACK] = t1
                    t1 = mem64[stack + frame.dlo]
                    t1 &= 0xffff
                    mem64[p3 + EM_DISPU32] = t1
                    mem64[p3 + EM_VALID] = t0
                    r0 = 1
                    goto .ret
                end
                a0 = mem64[p1 + XO_BASE_NUM]
                a1 = mem64[p1 + XO_IDX_NUM]
                a2 = -1                 // rm16
                if a5 == 0 then
                    if a0 == 6 then
                        a2 = 4
                    else
                        if a0 == 7 then
                            a2 = 5
                        else
                            if a0 == 5 then
                                a2 = 6
                            else
                                if a0 ~= 3 then
                                    goto .err_a16
                                end
                                a2 = 7
                            end
                        end
                    end
                else
                    if a0 == 3 then
                        if a1 == 6 then
                            a2 = 0
                        else
                            if a1 == 7 then
                                a2 = 1
                            else
                                goto .err_a16
                            end
                        end
                    else
                        if a0 == 6 then
                            if a1 == 3 then
                                a2 = 0
                            else
                                if a1 == 5 then
                                    a2 = 2
                                else
                                    goto .err_a16
                                end
                            end
                        else
                            if a0 == 5 then
                                if a1 == 6 then
                                    a2 = 2
                                else
                                    if a1 == 7 then
                                        a2 = 3
                                    else
                                        goto .err_a16
                                    end
                                end
                            else
                                if a0 == 7 then
                                    if a1 == 3 then
                                        a2 = 1
                                    else
                                        if a1 == 5 then
                                            a2 = 3
                                        else
                                            goto .err_a16
                                        end
                                    end
                                else
                                    goto .err_a16
                                end
                            end
                        end
                    end
                end
                // a2 = rm16 (0..7)
                a3 = mem64[stack + frame.dlo]
                t0 = mem64[stack + frame.dflg]
                t0 &= kyogre.EVF_LABEL_DEP
                if t0 ~= 0 then
                    a0 = 2              // mod=2
                    a1 = 2              // dbytes=2
                else
                    t0 = mem64[p1 + XO_DISP]
                    if t0 == 0 then
                        goto .a16_d0
                    end
                    if a3 == 0 then
                        goto .a16_d0
                    end
                    t1 = -128
                    if a3 <s t1 then
                        a0 = 2
                        a1 = 2
                    else
                        if a3 >s 127 then
                            a0 = 2
                            a1 = 2
                        else
                            a0 = 1
                            a1 = 1
                        end
                    end
                    goto .a16_pack
                .a16_d0:
                    if a2 == 6 then     // [bp] needs disp8=0
                        a0 = 1
                        a1 = 1
                        a3 = 0
                    else
                        a0 = 0
                        a1 = 0
                    end
                end
            .a16_pack:
                a2 <<= 8
                a1 <<= 28
                a0 |= a2
                a0 |= a1
                mem64[p3 + EM_PACK] = a0
                mem64[p3 + EM_DISPU32] = a3
                t0 = 1
                mem64[p3 + EM_VALID] = t0
                r0 = 1
                goto .ret
            .err_a16:
                a0 = mem64[p0 + XI_FILE]
                a1 = mem64[p1 + XO_LINE]
                addr.near @a2, .m_a16
                invoke sys.diag_err
                goto .fail
            end

            // 32/64-bit addressing: disp-only absolute
            t0 = a4
            t0 |= a5
            if t0 == 0 then
                t0 = 1
                mem64[p3 + EM_ABS_ONLY] = t0
                if p2 == 64 then
                    // 64-bit mode absolute disp32: mod=0, rm=4, sib=0x25, dbytes=4
                    mem64[p3 + EM_SIBFLAG] = t0
                    movi @t1, 0x40250400
                else
                    movi @t1, 0x40000500
                end
                mem64[p3 + EM_PACK] = t1
                t1 = mem64[stack + frame.dlo]
                mem64[p3 + EM_DISPU32] = t1
                mem64[p3 + EM_VALID] = t0
                r0 = 1
                goto .ret
            end

            // Register-based 32/64-bit addressing
            a0 = mem64[p1 + XO_BASE_NUM] // bnum
            a1 = mem64[p1 + XO_IDX_NUM]  // inum
            a2 = mem64[p1 + XO_SCALE]    // scale
            // scale_bits: 1->0, 2->1, 4->2, 8->3
            a3 = 0
            if a2 == 2 then
                a3 = 1
            else
                if a2 == 4 then
                    a3 = 2
                else
                    if a2 == 8 then
                        a3 = 3
                    end
                end
            end
            // If index==rsp (4), swap with base if scale==1
            if a5 ~= 0 then
                if a1 == 4 then
                    if a2 ~= 1 then
                        goto .err_rsp_idx
                    end
                    if a4 == 0 then
                        a4 = a5
                        a0 = a1
                        a5 = 0
                    else
                        if a0 == 4 then
                            goto .err_rsp_idx
                        end
                        t0 = a0
                        a0 = a1
                        a1 = t0
                    end
                else
                    if a4 == 0 then
                        // Index only (scale > 1): SIB with base=5, mod=0, disp32
                        t0 = 1
                        mem64[p3 + EM_SIBFLAG] = t0
                        t1 = a1
                        t1 &= 7
                        a3 <<= 6
                        t1 <<= 3
                        a3 |= t1
                        a3 += 5         // sib
                        movi @t1, 0x40000400
                        a3 <<= 16
                        t1 |= a3
                        if a1 >=s 8 then
                            t1 |= 0x2000000 // rex_x (1<<25)
                        end
                        mem64[p3 + EM_PACK] = t1
                        t0 = mem64[stack + frame.dlo]
                        mem64[p3 + EM_DISPU32] = t0
                        t0 = 1
                        mem64[p3 + EM_VALID] = t0
                        r0 = 1
                        goto .ret
                    end
                end
            end

            // Has base: a0=bnum, a1=inum, a3=scale_bits, a5=icls
            t1 = 0                      // pack
            if a0 >=s 8 then
                t1 |= 0x1000000         // rex_b (1<<24)
            end
            a2 = a0
            a2 &= 7                     // bnum & 7
            if a5 == 0 then
                if a2 ~= 4 then         // non-rsp/r12, no SIB
                    t0 = a2
                    t0 <<= 8
                    t1 |= t0            // rm = bnum & 7
                    goto .do_disp32
                end
            end
            // Needs SIB
            t0 = 1
            mem64[p3 + EM_SIBFLAG] = t0
            t1 |= 0x400                 // rm = 4 (4<<8)
            a4 = 4                      // no index
            if a5 ~= 0 then
                a4 = a1
                a4 &= 7
                if a1 >=s 8 then
                    t1 |= 0x2000000     // rex_x (1<<25)
                end
            end
            a3 <<= 6
            a4 <<= 3
            a3 |= a4
            a3 |= a2                    // sib
            a3 <<= 16
            t1 |= a3

        .do_disp32:
            // t1 = pack, a2 = bnum & 7
            a0 = mem64[stack + frame.dlo]
            t0 = mem64[stack + frame.dflg]
            t0 &= kyogre.EVF_LABEL_DEP
            if t0 ~= 0 then
                t1 |= 2                 // mod = 2
                t1 |= 0x40000000        // dbytes = 4 (4<<28)
                goto .fin_mem
            end
            t0 = mem64[p1 + XO_DISP]
            if t0 == 0 then
                goto .use_d0
            end
            if p4 == 32 then
                a0 = sext32(a0)
            end
            if a0 == 0 then
                goto .use_d0
            end
            t0 = -128
            if a0 <s t0 then
                t1 |= 2
                t1 |= 0x40000000
                goto .fin_mem
            end
            if a0 >s 127 then
                t1 |= 2
                t1 |= 0x40000000
                goto .fin_mem
            end
            t1 |= 1                     // mod = 1
            t1 |= 0x10000000            // dbytes = 1 (1<<28)
            goto .fin_mem
        .use_d0:
            if a2 == 5 then             // rbp/r13 requires disp8=0
                t1 |= 1
                t1 |= 0x10000000
                a0 = 0
            end
        .fin_mem:
            mem64[p3 + EM_PACK] = t1
            mem64[p3 + EM_DISPU32] = a0
            t0 = 1
            mem64[p3 + EM_VALID] = t0
            r0 = 1
            goto .ret

        .err_rsp_idx:
            a0 = mem64[p0 + XI_FILE]
            a1 = mem64[p1 + XO_LINE]
            addr.near @a2, .m_rsp_idx
            invoke sys.diag_err
        .fail:
            r0 = 0
        .ret:
        end
        ret
    end

.m_rip_idx: byte "cannot combine image address with base/index register in 64-bit mode (use 'lea' or '[abs ...]')", 0
.m_a16:     byte "illegal 16-bit addressing register combination", 0
.m_rsp_idx: byte "ESP/RSP cannot be used as a scaled index register", 0

align 4
// Helper: imm_fits_sz(arg0=lo, arg1=hi, arg2=flags, arg3=nbytes, arg4=mode) -> ret0 (1=fits, 0=overflow)
// mode: 0 = signed or unsigned, 1 = unsigned only, 2 = signed only
imm_fits_sz:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3
        t0 = a2
        t0 &= kyogre.EVF_UNRES
        if t0 ~= 0 then
            r0 = 1
            ret
        end
        if a3 == 8 then
            r0 = 1
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            p0 = a0
            p1 = a1
            p2 = a3
            p2 <<= 3
            p3 = a4
            if p3 ~= 1 then
                a0 = p0
                a1 = p1
                a2 = p2
                invoke sys.i128_fits_signed
                if r0 ~= 0 then
                    goto .ifs_ret
                end
                if p3 == 2 then
                    goto .ifs_ret
                end
            end
            a0 = p0
            a1 = p1
            a2 = p2
            invoke sys.i128_fits_unsigned
        .ifs_ret:
        end
        ret
    end

// Helper: imm_fits_s8_for_sz(arg0=lo, arg1=flags, arg2=op_sz) -> ret0 (1=fits signed imm8 after op_sz wrap, else 0)
imm_fits_s8_for_sz:
    do portable
        let lo @ abi.arg0, flg @ abi.arg1, op_sz @ abi.arg2
        let r0 @ abi.ret0, t0 @ abi.t0
        t0 = flg
        t0 &= kyogre.EVF_LABEL_DEP | kyogre.EVF_UNRES
        if t0 ~= 0 then
            r0 = 0
            ret
        end
        if op_sz == 2 then
            lo = sext16(lo)
        else
            if op_sz == 4 then
                lo = sext32(lo)
            end
        end
        t0 = -128
        if lo <s t0 then
            r0 = 0
            ret
        end
        if lo >s 127 then
            r0 = 0
            ret
        end
        r0 = 1
        ret
    end

align 4
// ---- Category 1: Zero-operand fixed instructions ----
// enc_zero_op(arg0=XEncCtx*) -> ret0=XRES_*
enc_zero_op:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            p0 = a0                     // ctx
            t0 = mem64[p0 + XEC_NOPS]
            if t0 ~= 0 then
                r0 = XRES_NEXT
                goto .ret
            end
            p1 = mem64[p0 + XEC_MNEM]   // mnem
            p2 = mem64[p0 + XEC_MBITS]  // mode_bits
            p3 = mem64[p0 + XEC_INSN]   // insn

            // Hot fast-path: ret (0xC3) and nop (0x90)
            t0:32 = mem8[p1]
            if t0:32 == 'r' then
                t1:32 = mem8[p1 + 1]
                if t1:32 == 'e' then
                    t1:32 = mem8[p1 + 2]
                    if t1:32 == 't' then
                        t1:32 = mem8[p1 + 3]
                        if t1:32 == 0 then
                            a0 = p0
                            a0 += XEC_ES
                            a1 = p3
                            a2 = p2
                            invoke es_init
                            t0 = 1
                            mem64[p0 + XEC_ES + ES_OPLEN] = t0
                            t0 = 0xc3
                            mem64[p0 + XEC_ES + ES_OP0] = t0
                            r0 = XRES_BUILD
                            goto .ret
                        end
                    end
                end
            else
                if t0:32 == 'n' then
                    t1:32 = mem8[p1 + 1]
                    if t1:32 == 'o' then
                        t1:32 = mem8[p1 + 2]
                        if t1:32 == 'p' then
                            t1:32 = mem8[p1 + 3]
                            if t1:32 == 0 then
                                a0 = p0
                                a0 += XEC_ES
                                a1 = p3
                                a2 = p2
                                invoke es_init
                                t0 = 1
                                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                                t0 = 0x90
                                mem64[p0 + XEC_ES + ES_OP0] = t0
                                r0 = XRES_BUILD
                                goto .ret
                            end
                        end
                    end
                end
            end

            // into (0xCE) is valid only in 16/32-bit mode
            a0 = p1
            addr.near @a1, _k_into
            invoke sys.streq
            if r0 ~= 0 then
                if p2 == 64 then
                    r0 = XRES_UNSUP
                    goto .ret
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p3
                a2 = p2
                invoke es_init
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = 0xce
                mem64[p0 + XEC_ES + ES_OP0] = t0
                r0 = XRES_BUILD
                goto .ret
            end

            // swapgs, pushfq, popfq are valid only in 64-bit mode
            a0 = p1
            addr.near @a1, _k_swapgs
            invoke sys.streq
            if r0 ~= 0 then
                goto .z_need64
            end
            a0 = p1
            addr.near @a1, _k_pushfq
            invoke sys.streq
            if r0 ~= 0 then
                goto .z_need64
            end
            a0 = p1
            addr.near @a1, _k_popfq
            invoke sys.streq
            if r0 == 0 then
                goto .z_chk_f3
            end
        .z_need64:
            if p2 ~= 64 then
                r0 = XRES_UNSUP
                goto .ret
            end
            goto .z_chk_tbl

        .z_chk_f3:
            // F3-prefixed zero-operand instructions
            addr.near @p4, _z_f3_tbl
            a1 = mem64[p4]
            while a1 ~= 0 do
                a0 = p1
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[p4 + 16]
                    t0 &= 1
                    if t0 ~= 0 then
                        if p2 ~= 64 then
                            r0 = XRES_UNSUP
                            goto .ret
                        end
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p3
                    a2 = p2
                    invoke es_init
                    t0 = mem64[p0 + XEC_ES + ES_PFX]
                    t1 = 0xf3
                    t1 <<= 8
                    t0 |= t1
                    mem64[p0 + XEC_ES + ES_PFX] = t0
                    t0 = mem64[p4 + 8]
                    t1 = t0
                    t1 >>= 24
                    t1 &= 7
                    mem64[p0 + XEC_ES + ES_OPLEN] = t1
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    r0 = XRES_BUILD
                    goto .ret
                end
                p4 += 24
                a1 = mem64[p4]
            end

            // Legacy 16/32-bit-only zero-op instructions
            addr.near @p4, _z_no64_tbl
            a1 = mem64[p4]
            while a1 ~= 0 do
                a0 = p1
                invoke sys.streq
                if r0 ~= 0 then
                    if p2 == 64 then
                        r0 = XRES_UNSUP
                        goto .ret
                    end
                    goto .z_chk_tbl
                end
                p4 += 8
                a1 = mem64[p4]
            end

        .z_chk_tbl:
            addr.near @p4, _z_tbl
            a1 = mem64[p4]
            while a1 ~= 0 do
                a0 = p1
                invoke sys.streq
                if r0 ~= 0 then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p3
                    a2 = p2
                    invoke es_init
                    t0 = mem64[p4 + 8]
                    t1 = t0
                    t1 >>= 24
                    t1 &= 7
                    mem64[p0 + XEC_ES + ES_OPLEN] = t1
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    a1 = mem64[p4 + 16]
                    if a1 ~= 0 then
                        a0 = p0
                        a0 += XEC_ES
                        a2 = 0
                        invoke es_apply_osize
                    end
                    r0 = XRES_BUILD
                    goto .ret
                end
                p4 += 24
                a1 = mem64[p4]
            end
            r0 = XRES_NEXT
        .ret:
        end
        ret
    end

align 4
// ---- Category 2: Direct & indirect JMP / CALL / Jcc / LOOP / INT / RET imm16 / XBEGIN ----
// enc_branches(arg0=XEncCtx*) -> (ret0=XRES_*, ret1=widen_sz)
enc_branches:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v0: u64, v1: u64, v2: u64, v3: u64), align 16
            p0 = a0                     // ctx
            t0 = mem64[p0 + XEC_NOPS]
            if t0 ~= 1 then
                r0 = XRES_NEXT
                r1 = 0
                goto .ret
            end
            p1 = mem64[p0 + XEC_MNEM]   // mnem
            p2 = mem64[p0 + XEC_MBITS]  // mode_bits
            p3 = mem64[p0 + XEC_INSN]   // insn
            p4 = p3
            p4 += XI_OPS                // o0

            // int imm8
            a0 = p1
            addr.near @a1, _k_int
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[p4 + XO_KIND]
                if t0 ~= XOP_IMM then
                    goto .unsup
                end
                a0 = mem64[p4 + XO_BASE_CLS]
                invoke expr.eval
                if a3 == 0 then
                    goto .fail
                end
                mem64[stack + frame.v0] = r0
                a0 := r0
                a3 = 1
                a4 = 1
                invoke imm_fits_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p3
                a2 = p2
                invoke es_init
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t1 = 0xcd
                mem64[p0 + XEC_ES + ES_OP0] = t1
                mem64[p0 + XEC_ES + ES_IBYTES] = t0
                t0 = mem64[stack + frame.v0]
                mem64[p0 + XEC_ES + ES_IVAL] = t0
                goto .build
            end

            // ret/retn/retf imm16
            t0 = 0xc2
            mem64[stack + frame.v0] = t0
            a0 = p1
            addr.near @a1, _k_ret
            invoke sys.streq
            if r0 ~= 0 then
                goto .do_ret16
            end
            a0 = p1
            addr.near @a1, _k_retn
            invoke sys.streq
            if r0 ~= 0 then
                goto .do_ret16
            end
            t0 = 0xca
            mem64[stack + frame.v0] = t0
            a0 = p1
            addr.near @a1, _k_retf
            invoke sys.streq
            if r0 == 0 then
                goto .chk_jmp_call
            end
        .do_ret16:
            t0 = mem64[p4 + XO_KIND]
            if t0 ~= XOP_IMM then
                goto .unsup
            end
            a0 = mem64[p4 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.v1] = r0
            a0 := r0
            a3 = 2
            a4 = 1
            invoke imm_fits_sz
            if r0 == 0 then
                goto .unsup
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p3
            a2 = p2
            invoke es_init
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = mem64[stack + frame.v0]
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = 2
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            t0 = mem64[stack + frame.v1]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build

        .chk_jmp_call:
            // v0 = bit0=is_call, bit1=force_far
            a0 = p1
            addr.near @a1, _k_jmp
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                mem64[stack + frame.v0] = t0
                goto .do_jc
            end
            a0 = p1
            addr.near @a1, _k_ljmp
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 2
                mem64[stack + frame.v0] = t0
                goto .do_jc
            end
            a0 = p1
            addr.near @a1, _k_call
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 1
                mem64[stack + frame.v0] = t0
                goto .do_jc
            end
            a0 = p1
            addr.near @a1, _k_lcall
            invoke sys.streq
            if r0 == 0 then
                goto .chk_jcc
            end
            t0 = 3
            mem64[stack + frame.v0] = t0

        .do_jc:
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_FAR_PTR then
                goto .jc_far
            end
            if t0 == XOP_IMM then
                goto .jc_direct
            end
            // Indirect far memory check: v1 = is_far_ind
            t1 = 0
            a2 = mem64[stack + frame.v0]
            a2 &= 2
            if a2 ~= 0 then
                t1 = 1
            end
            a2 = mem64[p4 + XO_BRHINT]
            if a2 == XBR_FAR then
                t1 = 1
            end
            a2 = mem64[p4 + XO_SZHINT]
            if a2 == 6 then
                t1 = 1
            end
            if a2 == 10 then
                t1 = 1
            end
            mem64[stack + frame.v1] = t1
            if t0 == XOP_REG then
                if t1 ~= 0 then
                    goto .unsup
                end
                a0 = mem64[p4 + XO_RCLS]
                invoke reg_size
                if r0 == 0 then
                    goto .unsup
                end
                mem64[stack + frame.v2] = r0
                if p2 == 64 then
                    if r0 ~= 8 then
                        goto .unsup
                    end
                else
                    if r0 ~= 2 then
                        if r0 ~= 4 then
                            goto .unsup
                        end
                    end
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p3
                a2 = p2
                invoke es_init
                if p2 ~= 64 then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[stack + frame.v2]
                    a2 = 0
                    invoke es_apply_osize
                end
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = 0xff
                mem64[p0 + XEC_ES + ES_OP0] = t0
                t0 = 4
                t1 = mem64[stack + frame.v0]
                t1 &= 1
                if t1 ~= 0 then
                    t0 = 2
                end
                t0 <<= 16
                mem64[p0 + XEC_ES + ES_MODRM] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p4 + XO_RCLS]
                a2 = mem64[p4 + XO_RNUM]
                invoke es_apply_rm_reg
                goto .build
            end
            if t0 ~= XOP_MEM then
                goto .unsup
            end
            a2 = mem64[p4 + XO_SZHINT]
            if t1 == 0 then
                if a2 ~= 0 then
                    if p2 == 64 then
                        if a2 ~= 8 then
                            goto .unsup
                        end
                    else
                        if a2 ~= 2 then
                            if a2 ~= 4 then
                                goto .unsup
                            end
                        end
                    end
                end
            else
                if a2 ~= 0 then
                    if a2 ~= 4 then
                        if a2 ~= 6 then
                            if a2 ~= 8 then
                                if a2 ~= 10 then
                                    goto .unsup
                                end
                            end
                            if p2 ~= 64 then
                                goto .unsup
                            end
                        end
                    end
                end
            end
            a0 = p3
            a1 = p4
            a2 = p2
            a3 = p0
            a3 += XEC_MEM
            invoke resolve_mem
            if r0 == 0 then
                goto .fail
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p3
            a2 = p2
            invoke es_init
            t1 = mem64[stack + frame.v1]
            if t1 == 0 then
                if p2 ~= 64 then
                    a1 = mem64[p4 + XO_SZHINT]
                    if a1 ~= 0 then
                        a0 = p0
                        a0 += XEC_ES
                        a2 = 0
                        invoke es_apply_osize
                    end
                end
            else
                t0 = mem64[p4 + XO_SZHINT]
                a1 = 0
                if t0 == 4 then
                    a1 = 2
                else
                    if t0 == 6 then
                        a1 = 4
                    else
                        if t0 == 8 then
                            a1 = 8
                        else
                            if t0 == 10 then
                                a1 = 8
                            else
                                a1 = mem64[p3 + XI_OSZ]
                                a1 >>= 3
                            end
                        end
                    end
                end
                if a1 ~= 0 then
                    a0 = p0
                    a0 += XEC_ES
                    a2 = 0
                    invoke es_apply_osize
                end
            end
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0xff
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = 4
            t1 = mem64[stack + frame.v0]
            t1 &= 1
            if t1 ~= 0 then
                t0 = 2
            end
            t1 = mem64[stack + frame.v1]
            t0 += t1
            t0 <<= 16
            mem64[p0 + XEC_ES + ES_MODRM] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = p0
            a1 += XEC_MEM
            invoke es_apply_rm_mem
            goto .build

        .jc_far:
            if p2 == 64 then
                goto .unsup
            end
            a0 = mem64[p4 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.v1] = r0 // seg
            a0 = mem64[p4 + XO_BASE_NUM]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.v2] = r0 // off
            a0 = p0
            a0 += XEC_ES
            a1 = p3
            a2 = p2
            invoke es_init
            a1 = p2
            a1 >>= 3
            t0 = mem64[p4 + XO_SZHINT]
            if t0 == 2 then
                a1 = 2
            else
                if t0 == 4 then
                    a1 = 4
                else
                    if t0 == 6 then
                        a1 = 4
                    else
                        t0 = mem64[p3 + XI_OSZ]
                        if t0 == 16 then
                            a1 = 2
                        else
                            if t0 == 32 then
                                a1 = 4
                            end
                        end
                    end
                end
            end
            mem64[stack + frame.v3] = a1 // off_bytes
            a0 = p0
            a0 += XEC_ES
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0xea
            t1 = mem64[stack + frame.v0]
            t1 &= 1
            if t1 ~= 0 then
                t0 = 0x9a
            end
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = mem64[stack + frame.v3]
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            t0 = mem64[stack + frame.v2]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            t0 = 2
            mem64[p0 + XEC_ES + ES_I2BYTES] = t0
            t0 = mem64[stack + frame.v1]
            mem64[p0 + XEC_ES + ES_I2VAL] = t0
            goto .build

        .jc_direct:
            t0 = mem64[stack + frame.v0]
            t1 = t0
            t1 &= 2
            if t1 ~= 0 then
                goto .unsup             // ljmp/lcall cannot be near direct
            end
            t0 &= 1
            mem64[stack + frame.v0] = t0
            a0 = mem64[p4 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.v1] = r0 // target
            mem64[stack + frame.v2] = a2 // flags
            t0 = mem64[state + kyogre.ST_EV_ROP]
            if t0 ~= 0 then
                if t0 ~= kyogre.RELOC_OP_PLT then
                    goto .unsup
                end
                t1 = mem64[state + kyogre.ST_OUT_FMT]
                if t1 ~= kyogre.FMT_ELF64_OBJ then
                    goto .unsup
                end
                goto .jc_need_rel
            end
            a0 = mem64[state + kyogre.ST_EV_RSYM]
            a1 = 1
            invoke core.symbol_needs_reloc
            if r0 == 0 then
                goto .jc_local
            end
        .jc_need_rel:
            t0 = mem64[p4 + XO_BRHINT]
            if t0 == XBR_SHORT then
                goto .unsup
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p3
            a2 = p2
            invoke es_init
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0xe9
            t1 = mem64[stack + frame.v0]
            if t1 ~= 0 then
                t0 = 0xe8
            end
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = 4
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            a2 = mem64[state + kyogre.ST_EV_RSYM]
            a0 = mem64[state + kyogre.ST_TMP_BUF]
            a1 = mem64[state + kyogre.ST_EV_RADD]
            mem64[a0 + XR_ADD_OFF] = a1
            a2 <<= 16
            t1 = 3 | (elf64_obj.R_X86_64_PLT32 << 8)
            a2 |= t1
            mem64[a0 + XR_IREL_OFF] = a2
            goto .build

        .jc_local:
            t0 = mem64[stack + frame.v0]
            if t0 ~= 0 then
                goto .jc_near           // call is always near
            end
            t0 = mem64[p4 + XO_BRHINT]
            if t0 == XBR_SHORT then
                goto .jc_short
            end
            if t0 == XBR_NEAR then
                goto .jc_near
            end
            t0 = mem64[p0 + XEC_RWIDE]
            if t0 ~= 0 then
                goto .jc_near
            end
        .jc_short:
            a2 = 0                      // rel
            t0 = mem64[stack + frame.v2]
            t0 &= kyogre.EVF_UNRES
            if t0 == 0 then
                t1 = mem64[p0 + XEC_ADDR]
                t1 += 2
                a2 = mem64[stack + frame.v1]
                a2 -= t1
                t0 = -128
                if a2 <s t0 then
                    goto .jc_ovf
                end
                if a2 >s 127 then
                    goto .jc_ovf
                end
            end
            mem64[stack + frame.v3] = a2
            a0 = p0
            a0 += XEC_ES
            a1 = p3
            a2 = p2
            invoke es_init
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t1 = 0xeb
            mem64[p0 + XEC_ES + ES_OP0] = t1
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            t0 = mem64[stack + frame.v3]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build
        .jc_ovf:
            t0 = mem64[p4 + XO_BRHINT]
            if t0 ~= XBR_AUTO then
                goto .err_br_rng
            end
            t0 = mem64[p0 + XEC_EMIT_MODE]
            if t0 ~= 0 then
                goto .err_br_rng
            end
            r0 = XRES_WIDEN
            r1 = 2
            goto .ret

        .jc_near:
            a3 = 4
            if p2 == 16 then
                a3 = 2
            end
            mem64[stack + frame.v3] = a3 // rel_bytes
            a2 = 0
            t0 = mem64[stack + frame.v2]
            t0 &= kyogre.EVF_UNRES
            if t0 == 0 then
                t1 = mem64[p0 + XEC_ADDR]
                t1 += 1
                t1 += a3
                a2 = mem64[stack + frame.v1]
                a2 -= t1
            end
            mem64[stack + frame.v1] = a2
            a0 = p0
            a0 += XEC_ES
            a1 = p3
            a2 = p2
            invoke es_init
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0xe9
            t1 = mem64[stack + frame.v0]
            if t1 ~= 0 then
                t0 = 0xe8
            end
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = mem64[stack + frame.v3]
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            t0 = mem64[stack + frame.v1]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build

        .chk_jcc:
            t0:32 = mem8[p1]
            if t0:32 ~= 'j' then
                goto .chk_loop
            end
            t0 = mem64[p4 + XO_KIND]
            if t0 ~= XOP_IMM then
                r0 = XRES_NEXT
                r1 = 0
                goto .ret
            end
            a0 = p1
            a0 += 1
            invoke parse_cc
            if r0 <s 0 then
                goto .chk_loop
            end
            mem64[stack + frame.v0] = r0 // cc (0..15)
            a0 = mem64[p4 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.v1] = r0 // target
            mem64[stack + frame.v2] = a2 // flags
            t0 = mem64[state + kyogre.ST_EV_ROP]
            if t0 ~= 0 then
                if t0 ~= kyogre.RELOC_OP_PLT then
                    goto .unsup
                end
                goto .jcc_need_rel
            end
            a0 = mem64[state + kyogre.ST_EV_RSYM]
            a1 = 1
            invoke core.symbol_needs_reloc
            if r0 == 0 then
                goto .jcc_local
            end
        .jcc_need_rel:
            t0 = mem64[p4 + XO_BRHINT]
            if t0 == XBR_SHORT then
                goto .unsup
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p3
            a2 = p2
            invoke es_init
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = mem64[stack + frame.v0]
            t0 += 0x80
            t0 <<= 8
            t0 |= 0x0f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = 4
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            a2 = mem64[state + kyogre.ST_EV_RSYM]
            a0 = mem64[state + kyogre.ST_TMP_BUF]
            a1 = mem64[state + kyogre.ST_EV_RADD]
            mem64[a0 + XR_ADD_OFF] = a1
            a2 <<= 16
            t1 = 3 | (elf64_obj.R_X86_64_PLT32 << 8)
            a2 |= t1
            mem64[a0 + XR_IREL_OFF] = a2
            goto .build

        .jcc_local:
            t0 = mem64[p4 + XO_BRHINT]
            if t0 == XBR_SHORT then
                goto .jcc_short
            end
            if t0 == XBR_NEAR then
                goto .jcc_near
            end
            t0 = mem64[p0 + XEC_RWIDE]
            if t0 ~= 0 then
                goto .jcc_near
            end
        .jcc_short:
            a2 = 0
            t0 = mem64[stack + frame.v2]
            t0 &= kyogre.EVF_UNRES
            if t0 == 0 then
                t1 = mem64[p0 + XEC_ADDR]
                t1 += 2
                a2 = mem64[stack + frame.v1]
                a2 -= t1
                t0 = -128
                if a2 <s t0 then
                    goto .jc_ovf
                end
                if a2 >s 127 then
                    goto .jc_ovf
                end
            end
            mem64[stack + frame.v3] = a2
            a0 = p0
            a0 += XEC_ES
            a1 = p3
            a2 = p2
            invoke es_init
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t1 = mem64[stack + frame.v0]
            t1 += 0x70
            mem64[p0 + XEC_ES + ES_OP0] = t1
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            t0 = mem64[stack + frame.v3]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build

        .jcc_near:
            a3 = 4
            if p2 == 16 then
                a3 = 2
            end
            mem64[stack + frame.v3] = a3
            a2 = 0
            t0 = mem64[stack + frame.v2]
            t0 &= kyogre.EVF_UNRES
            if t0 == 0 then
                t1 = mem64[p0 + XEC_ADDR]
                t1 += 2
                t1 += a3
                a2 = mem64[stack + frame.v1]
                a2 -= t1
            end
            mem64[stack + frame.v1] = a2
            a0 = p0
            a0 += XEC_ES
            a1 = p3
            a2 = p2
            invoke es_init
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = mem64[stack + frame.v0]
            t0 += 0x80
            t0 <<= 8
            t0 |= 0x0f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = mem64[stack + frame.v3]
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            t0 = mem64[stack + frame.v1]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build

        .chk_loop:
            t0 = 0
            mem64[stack + frame.v1] = t0 // need_67 = 0
            a0 = p1
            addr.near @a1, _k_loop
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xe2
                mem64[stack + frame.v0] = t0
                goto .lp_go
            end
            a0 = p1
            addr.near @a1, _k_loope
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xe1
                mem64[stack + frame.v0] = t0
                goto .lp_go
            end
            a0 = p1
            addr.near @a1, _k_loopz
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xe1
                mem64[stack + frame.v0] = t0
                goto .lp_go
            end
            a0 = p1
            addr.near @a1, _k_loopne
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xe0
                mem64[stack + frame.v0] = t0
                goto .lp_go
            end
            a0 = p1
            addr.near @a1, _k_loopnz
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xe0
                mem64[stack + frame.v0] = t0
                goto .lp_go
            end
            a0 = p1
            addr.near @a1, _k_jcxz
            invoke sys.streq
            if r0 ~= 0 then
                if p2 == 64 then
                    goto .unsup
                end
                t0 = 0xe3
                mem64[stack + frame.v0] = t0
                t1 = 0
                if p2 == 32 then
                    t1 = 1
                end
                mem64[stack + frame.v1] = t1
                goto .lp_go
            end
            a0 = p1
            addr.near @a1, _k_jecxz
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xe3
                mem64[stack + frame.v0] = t0
                t1 = 0
                if p2 ~= 32 then
                    t1 = 1
                end
                mem64[stack + frame.v1] = t1
                goto .lp_go
            end
            a0 = p1
            addr.near @a1, _k_jrcxz
            invoke sys.streq
            if r0 ~= 0 then
                if p2 ~= 64 then
                    goto .unsup
                end
                t0 = 0xe3
                mem64[stack + frame.v0] = t0
                goto .lp_go
            end
            // xbegin rel16/rel32 (C7 F8 rel16/32)
            a0 = p1
            addr.near @a1, _k_xbegin
            invoke sys.streq
            if r0 == 0 then
                r0 = XRES_NEXT
                r1 = 0
                goto .ret
            end
            t0 = mem64[p4 + XO_KIND]
            if t0 ~= XOP_IMM then
                goto .unsup
            end
            a0 = mem64[p4 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            a3 = 4
            if p2 == 16 then
                a3 = 2
            end
            mem64[stack + frame.v1] = a3
            t1 = 0
            a2 &= kyogre.EVF_UNRES
            if a2 == 0 then
                t0 = mem64[p0 + XEC_ADDR]
                t0 += 2
                t0 += a3
                t1 = r0
                t1 -= t0
            end
            mem64[stack + frame.v2] = t1
            a0 = p0
            a0 += XEC_ES
            a1 = p3
            a2 = p2
            invoke es_init
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0xf8c7
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = mem64[stack + frame.v1]
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            t0 = mem64[stack + frame.v2]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build

        .lp_go:
            t0 = mem64[p4 + XO_KIND]
            if t0 ~= XOP_IMM then
                goto .unsup
            end
            a0 = mem64[p4 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            t1 = 0
            a2 &= kyogre.EVF_UNRES
            if a2 == 0 then
                t0 = mem64[p0 + XEC_ADDR]
                t0 += 2
                a4 = mem64[stack + frame.v1]
                t0 += a4
                t1 = r0
                t1 -= t0
                a4 = -128
                if t1 <s a4 then
                    goto .err_br_rng
                end
                if t1 >s 127 then
                    goto .err_br_rng
                end
            end
            mem64[stack + frame.v2] = t1
            a0 = p0
            a0 += XEC_ES
            a1 = p3
            a2 = p2
            invoke es_init
            t0 = mem64[stack + frame.v1]
            if t0 ~= 0 then
                t1 = mem64[p0 + XEC_ES + ES_PFX]
                t1 |= 0x10
                mem64[p0 + XEC_ES + ES_PFX] = t1
            end
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t1 = mem64[stack + frame.v0]
            mem64[p0 + XEC_ES + ES_OP0] = t1
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            t0 = mem64[stack + frame.v2]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build

        .err_br_rng:
            a0 = mem64[p3 + XI_FILE]
            a1 = mem64[p4 + XO_LINE]
            addr.near @a2, _m_br_rng
            invoke sys.diag_err
        .fail:
            r0 = XRES_FAIL
            r1 = 0
            goto .ret
        .unsup:
            r0 = XRES_UNSUP
            r1 = 0
            goto .ret
        .build:
            r0 = XRES_BUILD
            r1 = 0
        .ret:
        end
        ret
    end

align 4
// ---- Category 3: MOV / MOVABS (2 ops) ----
// enc_mov(arg0=XEncCtx*) -> ret0=XRES_*
enc_mov:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v0: u64, v1: u64, v2: u64, v3: u64, v4: u64), align 16
            p0 = a0                     // ctx
            t0 = mem64[p0 + XEC_NOPS]
            if t0 ~= 2 then
                r0 = XRES_NEXT
                goto .ret
            end
            p1 = mem64[p0 + XEC_INSN]   // insn
            p2 = mem64[p0 + XEC_MBITS]  // mode_bits
            p3 = p1
            p3 += XI_OPS                // o0
            p4 = p3
            p4 += XO_SIZE               // o1

            a0 = mem64[p0 + XEC_MNEM]
            t0:32 = mem8[a0]
            if t0:32 ~= 'm' then
                r0 = XRES_NEXT
                goto .ret
            end
            t0:32 = mem8[a0 + 1]
            if t0:32 ~= 'o' then
                r0 = XRES_NEXT
                goto .ret
            end
            t0:32 = mem8[a0 + 2]
            if t0:32 ~= 'v' then
                r0 = XRES_NEXT
                goto .ret
            end
            t0:32 = mem8[a0 + 3]
            if t0:32 == 0 then
                goto .chk_mov_mnem
            end
            addr.near @a1, _k_movabs
            invoke sys.streq
            if r0 == 0 then
                r0 = XRES_NEXT
                goto .ret
            end
            // movabs r64, imm64 | movabs acc, [moffs64] | movabs [moffs64], acc
            if p2 ~= 64 then
                goto .unsup
            end
            t0 = mem64[p3 + XO_KIND]
            t1 = mem64[p4 + XO_KIND]
            if t0 == XOP_REG then
                if t1 == XOP_MEM then
                    t0 = 0xa0
                    mem64[stack + frame.v0] = t0 // op
                    mem64[stack + frame.v1] = p3 // rop
                    mem64[stack + frame.v2] = p4 // mop
                    goto .mabs_moffs
                end
                if t1 ~= XOP_IMM then
                    goto .unsup
                end
                t0 = mem64[p3 + XO_RCLS]
                if t0 ~= XR_GP64 then
                    goto .unsup
                end
                a0 = mem64[p4 + XO_BASE_CLS]
                invoke expr.eval
                if a3 == 0 then
                    goto .fail
                end
                mem64[stack + frame.v0] = r0
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = 8
                a2 = 0
                invoke es_apply_osize
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = mem64[p3 + XO_RNUM]
                t1 = t0
                t1 &= 7
                t1 += 0xb8
                mem64[p0 + XEC_ES + ES_OP0] = t1
                if t0 >=s 8 then
                    t1 = mem64[p0 + XEC_ES + ES_REX]
                    t1 |= 1
                    mem64[p0 + XEC_ES + ES_REX] = t1
                end
                t0 = 8
                mem64[p0 + XEC_ES + ES_IBYTES] = t0
                t0 = mem64[stack + frame.v0]
                mem64[p0 + XEC_ES + ES_IVAL] = t0
                goto .build
            end
            if t0 ~= XOP_MEM then
                goto .unsup
            end
            if t1 ~= XOP_REG then
                goto .unsup
            end
            t0 = 0xa2
            mem64[stack + frame.v0] = t0
            mem64[stack + frame.v1] = p4 // rop
            mem64[stack + frame.v2] = p3 // mop

        .mabs_moffs:
            a2 = mem64[stack + frame.v1] // rop
            a3 = mem64[stack + frame.v2] // mop
            t0 = mem64[a2 + XO_RNUM]
            if t0 ~= 0 then
                goto .unsup
            end
            t0 = mem64[a2 + XO_RCLS]
            if t0 == XR_GP8H then
                goto .unsup
            end
            a0 = t0
            invoke is_gp
            if r0 == 0 then
                goto .unsup
            end
            a3 = mem64[stack + frame.v2]
            t0 = mem64[a3 + XO_BASE_CLS]
            if t0 ~= 0 then
                goto .unsup
            end
            t0 = mem64[a3 + XO_IDX_CLS]
            if t0 ~= 0 then
                goto .unsup
            end
            a0 = mem64[a3 + XO_DISP]
            if a0 == 0 then
                goto .unsup
            end
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.v3] = r0 // moffs
            a2 = mem64[stack + frame.v1]
            a0 = mem64[a2 + XO_RCLS]
            invoke reg_size
            mem64[stack + frame.v4] = r0 // sz
            a1 = r0
            a0 = mem64[stack + frame.v2]
            invoke check_mem_sz
            if r0 == 0 then
                goto .unsup
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v4]
            a2 = 0
            invoke es_apply_osize
            a3 = mem64[stack + frame.v2]
            t0 = mem64[a3 + XO_RCLS]
            if t0 >=s 0 then
                t0 += 1
                t0 <<= 16
                t1 = mem64[p0 + XEC_ES + ES_PFX]
                t1 |= t0
                mem64[p0 + XEC_ES + ES_PFX] = t1
            end
            t0 = 8
            t1 = mem64[p1 + XI_ASZ]
            if t1 == 32 then
                t0 = 4
                t1 = mem64[p0 + XEC_ES + ES_PFX]
                t1 |= 0x10
                mem64[p0 + XEC_ES + ES_PFX] = t1
            end
            t1 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t1
            t1 = mem64[stack + frame.v0]
            a2 = mem64[stack + frame.v4]
            if a2 ~= 1 then
                t1 += 1
            end
            mem64[p0 + XEC_ES + ES_OP0] = t1
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            t0 = mem64[stack + frame.v3]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build

        .chk_mov_mnem:
            t0 = mem64[p3 + XO_KIND]
            t1 = mem64[p4 + XO_KIND]

            // mov sreg, r16/32/64 or m16
            if t0 == XOP_REG then
                a2 = mem64[p3 + XO_RCLS]
                if a2 == XR_SEG then
                    a2 = mem64[p3 + XO_RNUM]
                    if a2 == 1 then
                        goto .unsup     // mov cs, r/m invalid
                    end
                    if t1 == XOP_REG then
                        a0 = mem64[p4 + XO_RCLS]
                        invoke reg_size
                        if r0 <s 2 then
                            goto .unsup
                        end
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p1
                        a2 = p2
                        invoke es_init
                        t0 = 1
                        mem64[p0 + XEC_ES + ES_OPLEN] = t0
                        t0 = 0x8e
                        mem64[p0 + XEC_ES + ES_OP0] = t0
                        t0 = mem64[p3 + XO_RNUM]
                        t0 <<= 16
                        mem64[p0 + XEC_ES + ES_MODRM] = t0
                        a0 = p0
                        a0 += XEC_ES
                        a1 = mem64[p4 + XO_RCLS]
                        a2 = mem64[p4 + XO_RNUM]
                        invoke es_apply_rm_reg
                        goto .build
                    end
                    if t1 ~= XOP_MEM then
                        goto .unsup
                    end
                    a0 = p4
                    a1 = 2
                    invoke check_mem_sz
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = p1
                    a1 = p4
                    a2 = p2
                    a3 = p0
                    a3 += XEC_MEM
                    invoke resolve_mem
                    if r0 == 0 then
                        goto .fail
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = 0x8e
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    t0 = mem64[p3 + XO_RNUM]
                    t0 <<= 16
                    mem64[p0 + XEC_ES + ES_MODRM] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p0
                    a1 += XEC_MEM
                    invoke es_apply_rm_mem
                    goto .build
                end
            end

            // mov r/m16, sreg
            if t1 == XOP_REG then
                a2 = mem64[p4 + XO_RCLS]
                if a2 == XR_SEG then
                    if t0 == XOP_REG then
                        a0 = mem64[p3 + XO_RCLS]
                        invoke reg_size
                        if r0 <s 2 then
                            goto .unsup
                        end
                        mem64[stack + frame.v0] = r0
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p1
                        a2 = p2
                        invoke es_init
                        a0 = p0
                        a0 += XEC_ES
                        a1 = mem64[stack + frame.v0]
                        a2 = 0
                        invoke es_apply_osize
                        t0 = 1
                        mem64[p0 + XEC_ES + ES_OPLEN] = t0
                        t0 = 0x8c
                        mem64[p0 + XEC_ES + ES_OP0] = t0
                        t0 = mem64[p4 + XO_RNUM]
                        t0 <<= 16
                        mem64[p0 + XEC_ES + ES_MODRM] = t0
                        a0 = p0
                        a0 += XEC_ES
                        a1 = mem64[p3 + XO_RCLS]
                        a2 = mem64[p3 + XO_RNUM]
                        invoke es_apply_rm_reg
                        goto .build
                    end
                    if t0 ~= XOP_MEM then
                        goto .unsup
                    end
                    a0 = p3
                    a1 = 2
                    invoke check_mem_sz
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = p1
                    a1 = p3
                    a2 = p2
                    a3 = p0
                    a3 += XEC_MEM
                    invoke resolve_mem
                    if r0 == 0 then
                        goto .fail
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = 0x8c
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    t0 = mem64[p4 + XO_RNUM]
                    t0 <<= 16
                    mem64[p0 + XEC_ES + ES_MODRM] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p0
                    a1 += XEC_MEM
                    invoke es_apply_rm_mem
                    goto .build
                end
            end

            // mov r, crN/drN and mov crN/drN, r and mov r, r
            if t0 ~= XOP_REG then
                goto .mov_chk_rm
            end
            if t1 ~= XOP_REG then
                goto .mov_chk_ri
            end
            a2 = mem64[p3 + XO_RCLS]
            a3 = mem64[p4 + XO_RCLS]
            t0 = 0
            if a2 == XR_CR then
                t0 = 0x22
            else
                if a2 == XR_DR then
                    t0 = 0x23
                else
                    if a3 == XR_CR then
                        t0 = 0x20
                    else
                        if a3 == XR_DR then
                            t0 = 0x21
                        end
                    end
                end
            end
            if t0 ~= 0 then
                mem64[stack + frame.v0] = t0
                t1 = t0
                t1 &= 2
                if t1 ~= 0 then
                    a2 = p3             // ctrl
                    a3 = p4             // gp
                else
                    a2 = p4             // ctrl
                    a3 = p3             // gp
                end
                mem64[stack + frame.v1] = a2
                mem64[stack + frame.v2] = a3
                t0 = mem64[a3 + XO_RCLS]
                if p2 == 64 then
                    if t0 ~= XR_GP64 then
                        goto .unsup
                    end
                else
                    if t0 ~= XR_GP32 then
                        goto .unsup
                    end
                    t1 = mem64[a2 + XO_RNUM]
                    if t1 >=s 8 then
                        goto .unsup
                    end
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t0 = 2
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = mem64[stack + frame.v0]
                t0 <<= 8
                t0 |= 0x0f
                mem64[p0 + XEC_ES + ES_OP0] = t0
                a2 = mem64[stack + frame.v1]
                t0 = mem64[a2 + XO_RNUM]
                t1 = t0
                t1 &= 7
                t1 <<= 16
                mem64[p0 + XEC_ES + ES_MODRM] = t1
                if t0 >=s 8 then
                    t1 = mem64[p0 + XEC_ES + ES_REX]
                    t1 |= 4
                    mem64[p0 + XEC_ES + ES_REX] = t1
                end
                a3 = mem64[stack + frame.v2]
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[a3 + XO_RCLS]
                a2 = mem64[a3 + XO_RNUM]
                invoke es_apply_rm_reg
                goto .build
            end

            // mov reg, reg (canonical MR 88/89)
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            mem64[stack + frame.v0] = r0
            a0 = mem64[p4 + XO_RCLS]
            invoke reg_size
            t0 = mem64[stack + frame.v0]
            if r0 ~= t0 then
                goto .unsup
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0x89
            t1 = mem64[stack + frame.v0]
            if t1 == 1 then
                t0 = 0x88
            end
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_rm_reg
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p4 + XO_RCLS]
            a2 = mem64[p4 + XO_RNUM]
            invoke es_apply_reg_fld
            goto .build

        .mov_chk_ri:
            if t1 ~= XOP_IMM then
                if t1 ~= XOP_MEM then
                    goto .unsup
                end
                t0 = 1
                mem64[stack + frame.v0] = t0 // load=1
                mem64[stack + frame.v1] = p3 // rop
                mem64[stack + frame.v2] = p4 // mop
                goto .mov_rm_go
            end
            // mov reg, imm
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 == 0 then
                goto .unsup
            end
            mem64[stack + frame.v0] = r0 // sz
            a0 = mem64[p4 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.v1] = r0 // lo
            mem64[stack + frame.v2] = a1 // hi
            mem64[stack + frame.v3] = a2 // flags
            a0 = mem64[state + kyogre.ST_EV_RSYM]
            a1 = 0
            invoke core.symbol_needs_reloc
            if r0 ~= 0 then
                t0 = mem64[stack + frame.v0]
                if t0 ~= 4 then
                    if t0 ~= 8 then
                        goto .unsup
                    end
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v0]
                a2 = 0
                invoke es_apply_osize
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = mem64[p3 + XO_RNUM]
                t1 = t0
                t1 &= 7
                t1 += 0xb8
                mem64[p0 + XEC_ES + ES_OP0] = t1
                if t0 >=s 8 then
                    t1 = mem64[p0 + XEC_ES + ES_REX]
                    t1 |= 1
                    mem64[p0 + XEC_ES + ES_REX] = t1
                end
                t0 = mem64[stack + frame.v0]
                mem64[p0 + XEC_ES + ES_IBYTES] = t0
                a2 = mem64[state + kyogre.ST_EV_RSYM]
                a0 = mem64[state + kyogre.ST_TMP_BUF]
                a1 = mem64[state + kyogre.ST_EV_RADD]
                mem64[a0 + XR_ADD_OFF] = a1
                t1 = elf64_obj.R_X86_64_32
                if t0 == 8 then
                    t1 = elf64_obj.R_X86_64_64
                end
                t1 <<= 8
                t1 |= 1
                a2 <<= 16
                a2 |= t1
                mem64[a0 + XR_IREL_OFF] = a2
                goto .build
            end
            t0 = mem64[stack + frame.v0]
            if t0 ~= 8 then
                a0 = mem64[stack + frame.v1]
                a1 = mem64[stack + frame.v2]
                a2 = mem64[stack + frame.v3]
                a3 = t0
                a4 = 0
                invoke imm_fits_sz
                if r0 == 0 then
                    goto .unsup
                end
            end
            // Candidate 1: B0+rb / B8+rd imm
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0xb8
            t1 = mem64[stack + frame.v0]
            if t1 == 1 then
                t0 = 0xb0
            end
            a2 = mem64[p3 + XO_RNUM]
            a3 = a2
            a3 &= 7
            t0 += a3
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = mem64[p0 + XEC_ES + ES_REX]
            if a2 >=s 8 then
                t0 |= 1
            end
            a3 = mem64[p3 + XO_RCLS]
            if a3 == XR_GP8 then
                if a2 >=s 4 then
                    t0 |= 0x10
                end
            end
            if a3 == XR_GP8H then
                t0 |= 0x20
            end
            mem64[p0 + XEC_ES + ES_REX] = t0
            mem64[p0 + XEC_ES + ES_IBYTES] = t1
            t0 = mem64[stack + frame.v1]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = p0
            a1 += XEC_CAND
            invoke build_cand
            a0 = p0
            a1 = p0
            a1 += XEC_CAND
            invoke cand_consider
            // Candidate 2: 64-bit reg with non-label-dep signed 32-bit literal -> C7 /0 id
            t0 = mem64[stack + frame.v0]
            if t0 ~= 8 then
                goto .finish
            end
            t0 = mem64[stack + frame.v3]
            t0 &= kyogre.EVF_LABEL_DEP | kyogre.EVF_UNRES
            if t0 ~= 0 then
                goto .finish
            end
            a0 = mem64[stack + frame.v1]
            a1 = mem64[stack + frame.v2]
            a2 = 32
            invoke sys.i128_fits_signed
            if r0 == 0 then
                goto .finish
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = 8
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0xc7
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_rm_reg
            t0 = 4
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            t0 = mem64[stack + frame.v1]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build

        .mov_chk_rm:
            if t0 ~= XOP_MEM then
                goto .unsup
            end
            if t1 == XOP_REG then
                t0 = 0
                mem64[stack + frame.v0] = t0 // load=0
                mem64[stack + frame.v1] = p4 // rop
                mem64[stack + frame.v2] = p3 // mop
                goto .mov_rm_go
            end
            if t1 ~= XOP_IMM then
                goto .unsup
            end
            // mov mem, imm
            t0 = mem64[p3 + XO_SZHINT]
            if t0 == 0 then
                goto .err_ambig
            end
            mem64[stack + frame.v0] = t0
            a0 = t0
            invoke is_gp_sz
            if r0 == 0 then
                goto .unsup
            end
            a0 = mem64[p4 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.v1] = r0
            a0 := r0
            t0 = mem64[stack + frame.v0]
            a3 = t0
            a4 = 0
            if t0 == 8 then
                a3 = 4
                a4 = 2
            end
            invoke imm_fits_sz
            if r0 == 0 then
                goto .unsup
            end
            a0 = p1
            a1 = p3
            a2 = p2
            a3 = p0
            a3 += XEC_MEM
            invoke resolve_mem
            if r0 == 0 then
                goto .fail
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t1 = mem64[stack + frame.v0]
            t0 = 0xc7
            if t1 == 1 then
                t0 = 0xc6
            end
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = p0
            a1 += XEC_MEM
            invoke es_apply_rm_mem
            t1 = mem64[stack + frame.v0]
            if t1 == 8 then
                t1 = 4
            end
            mem64[p0 + XEC_ES + ES_IBYTES] = t1
            t0 = mem64[stack + frame.v1]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build

        .mov_rm_go:
            a2 = mem64[stack + frame.v1] // rop
            a0 = mem64[a2 + XO_RCLS]
            invoke reg_size
            if r0 == 0 then
                goto .unsup
            end
            mem64[stack + frame.v3] = r0 // sz
            a1 = r0
            a0 = mem64[stack + frame.v2] // mop
            invoke check_mem_sz
            if r0 == 0 then
                goto .unsup
            end
            a0 = p1
            a1 = mem64[stack + frame.v2]
            a2 = p2
            a3 = p0
            a3 += XEC_MEM
            invoke resolve_mem
            if r0 == 0 then
                goto .fail
            end
            // In 16/32-bit mode, consider shorter moffs A0..A3 when acc and abs-only mem
            if p2 ~= 64 then
                t0 = mem64[p0 + XEC_MEM + EM_ABS_ONLY]
                if t0 ~= 0 then
                    a2 = mem64[stack + frame.v1]
                    t0 = mem64[a2 + XO_RNUM]
                    if t0 == 0 then
                        t0 = mem64[a2 + XO_RCLS]
                        if t0 ~= XR_GP8H then
                            a0 = p0
                            a0 += XEC_ES
                            a1 = p1
                            a2 = p2
                            invoke es_init
                            a0 = p0
                            a0 += XEC_ES
                            a1 = mem64[stack + frame.v3]
                            a2 = 0
                            invoke es_apply_osize
                            t0 = mem64[p0 + XEC_MEM + EM_SEG]
                            if t0 >=s 0 then
                                t0 += 1
                                t0 <<= 16
                                t1 = mem64[p0 + XEC_ES + ES_PFX]
                                t1 |= t0
                                mem64[p0 + XEC_ES + ES_PFX] = t1
                            end
                            t0 = mem64[p0 + XEC_MEM + EM_ASZ]
                            if t0 ~= p2 then
                                t1 = mem64[p0 + XEC_ES + ES_PFX]
                                t1 |= 0x10
                                mem64[p0 + XEC_ES + ES_PFX] = t1
                            end
                            t1 = 1
                            mem64[p0 + XEC_ES + ES_OPLEN] = t1
                            t1 = 0xa2
                            a2 = mem64[stack + frame.v0]
                            if a2 ~= 0 then
                                t1 = 0xa0
                            end
                            a2 = mem64[stack + frame.v3]
                            if a2 ~= 1 then
                                t1 += 1
                            end
                            mem64[p0 + XEC_ES + ES_OP0] = t1
                            t0 >>= 3
                            mem64[p0 + XEC_ES + ES_IBYTES] = t0
                            t0 = mem64[p0 + XEC_MEM + EM_RAW_LO]
                            mem64[p0 + XEC_ES + ES_IVAL] = t0
                            a0 = p0
                            a0 += XEC_ES
                            a1 = p0
                            a1 += XEC_CAND
                            invoke build_cand
                            a0 = p0
                            a1 = p0
                            a1 += XEC_CAND
                            invoke cand_consider
                        end
                    end
                end
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v3]
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            a2 = mem64[stack + frame.v0]
            a3 = mem64[stack + frame.v3]
            if a2 ~= 0 then
                t0 = 0x8b
                if a3 == 1 then
                    t0 = 0x8a
                end
            else
                t0 = 0x89
                if a3 == 1 then
                    t0 = 0x88
                end
            end
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a3 = mem64[stack + frame.v1]
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[a3 + XO_RCLS]
            a2 = mem64[a3 + XO_RNUM]
            invoke es_apply_reg_fld
            a0 = p0
            a0 += XEC_ES
            a1 = p0
            a1 += XEC_MEM
            invoke es_apply_rm_mem
            goto .build

        .err_ambig:
            a0 = mem64[p1 + XI_FILE]
            a1 = mem64[p3 + XO_LINE]
            addr.near @a2, _m_ambig
            invoke sys.diag_err
        .fail:
            r0 = XRES_FAIL
            goto .ret
        .unsup:
            r0 = XRES_UNSUP
            goto .ret
        .finish:
            r0 = XRES_FINISH
            goto .ret
        .build:
            r0 = XRES_BUILD
        .ret:
        end
        ret
    end

align 4
// ---- Category 4: ALU Group 1 (add/or/adc/sbb/and/sub/xor/cmp) ----
// enc_alu_grp1(arg0=XEncCtx*) -> ret0=XRES_*
enc_alu_grp1:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(alu: u64, sz: u64, lo: u64, hi: u64, flg: u64), align 16
            p0 = a0
            t0 = mem64[p0 + XEC_NOPS]
            if t0 ~= 2 then
                r0 = XRES_NEXT
                goto .ret
            end
            p1 = mem64[p0 + XEC_INSN]
            p2 = mem64[p0 + XEC_MBITS]
            p3 = p1
            p3 += XI_OPS                // o0
            p4 = p3
            p4 += XO_SIZE               // o1

            t0 = 0
            mem64[stack + frame.alu] = t0
            while t0 <s 8 do
                addr.near @a1, _alu_tbl
                a1 = mem64[a1 + t0 * 8]
                a0 = mem64[p0 + XEC_MNEM]
                invoke sys.streq
                if r0 ~= 0 then
                    goto .alu_hit
                end
                t0 = mem64[stack + frame.alu]
                t0 += 1
                mem64[stack + frame.alu] = t0
            end
            r0 = XRES_NEXT
            goto .ret

        .alu_hit:
            t0 = mem64[p3 + XO_KIND]
            t1 = mem64[p4 + XO_KIND]
            if t0 == XOP_REG then
                if t1 == XOP_REG then
                    a0 = mem64[p3 + XO_RCLS]
                    invoke is_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[p4 + XO_RCLS]
                    invoke is_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[p3 + XO_RCLS]
                    invoke reg_size
                    mem64[stack + frame.sz] = r0
                    a0 = mem64[p4 + XO_RCLS]
                    invoke reg_size
                    t0 = mem64[stack + frame.sz]
                    if r0 ~= t0 then
                        goto .unsup
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[stack + frame.sz]
                    a2 = 0
                    invoke es_apply_osize
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = mem64[stack + frame.alu]
                    t0 <<= 3
                    t1 = mem64[stack + frame.sz]
                    if t1 ~= 1 then
                        t0 += 1
                    end
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p3 + XO_RCLS]
                    a2 = mem64[p3 + XO_RNUM]
                    invoke es_apply_rm_reg
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p4 + XO_RCLS]
                    a2 = mem64[p4 + XO_RNUM]
                    invoke es_apply_reg_fld
                    goto .build
                end
                if t1 == XOP_IMM then
                    goto .alu_imm
                end
                if t1 ~= XOP_MEM then
                    goto .unsup
                end
                // reg, mem (base + 2/3)
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                if r0 == 0 then
                    goto .unsup
                end
                mem64[stack + frame.sz] = r0
                a1 = r0
                a0 = p4
                invoke check_mem_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = p4
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.sz]
                a2 = 0
                invoke es_apply_osize
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = mem64[stack + frame.alu]
                t0 <<= 3
                t0 += 2
                t1 = mem64[stack + frame.sz]
                if t1 ~= 1 then
                    t0 += 1
                end
                mem64[p0 + XEC_ES + ES_OP0] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_reg_fld
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
                goto .build
            end

            if t0 ~= XOP_MEM then
                goto .unsup
            end
            if t1 == XOP_IMM then
                goto .alu_imm
            end
            if t1 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p4 + XO_RCLS]
            invoke reg_size
            if r0 == 0 then
                goto .unsup
            end
            mem64[stack + frame.sz] = r0
            a1 = r0
            a0 = p3
            invoke check_mem_sz
            if r0 == 0 then
                goto .unsup
            end
            a0 = p1
            a1 = p3
            a2 = p2
            a3 = p0
            a3 += XEC_MEM
            invoke resolve_mem
            if r0 == 0 then
                goto .fail
            end
            t0 = mem64[stack + frame.alu]
            if t0 ~= 7 then
                t1 = 1
                mem64[p0 + XEC_LOCK_OK] = t1
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.sz]
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = mem64[stack + frame.alu]
            t0 <<= 3
            t1 = mem64[stack + frame.sz]
            if t1 ~= 1 then
                t0 += 1
            end
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p4 + XO_RCLS]
            a2 = mem64[p4 + XO_RNUM]
            invoke es_apply_reg_fld
            a0 = p0
            a0 += XEC_ES
            a1 = p0
            a1 += XEC_MEM
            invoke es_apply_rm_mem
            goto .build

        .alu_imm:
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_REG then
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                if r0 == 0 then
                    goto .unsup
                end
                mem64[stack + frame.sz] = r0
            else
                t0 = mem64[p3 + XO_SZHINT]
                if t0 == 0 then
                    goto .err_ambig
                end
                mem64[stack + frame.sz] = t0
                a0 = t0
                invoke is_gp_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = p3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                t0 = mem64[stack + frame.alu]
                if t0 ~= 7 then
                    t1 = 1
                    mem64[p0 + XEC_LOCK_OK] = t1
                end
            end
            a0 = mem64[p4 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.lo] = r0
            mem64[stack + frame.hi] = a1
            mem64[stack + frame.flg] = a2
            a0 := r0
            t0 = mem64[stack + frame.sz]
            a3 = t0
            a4 = 0
            if t0 == 8 then
                a3 = 4
                a4 = 2
            end
            invoke imm_fits_sz
            if r0 == 0 then
                goto .unsup
            end

            // Candidate A: 83 /alu ib
            t0 = mem64[stack + frame.sz]
            if t0 >=s 2 then
                a0 = mem64[stack + frame.lo]
                a1 = mem64[stack + frame.flg]
                a2 = t0
                invoke imm_fits_s8_for_sz
                if r0 ~= 0 then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[stack + frame.sz]
                    a2 = 0
                    invoke es_apply_osize
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = 0x83
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    t0 = mem64[stack + frame.alu]
                    t0 <<= 16
                    mem64[p0 + XEC_ES + ES_MODRM] = t0
                    t0 = mem64[p3 + XO_KIND]
                    if t0 == XOP_REG then
                        a0 = p0
                        a0 += XEC_ES
                        a1 = mem64[p3 + XO_RCLS]
                        a2 = mem64[p3 + XO_RNUM]
                        invoke es_apply_rm_reg
                    else
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p0
                        a1 += XEC_MEM
                        invoke es_apply_rm_mem
                    end
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_IBYTES] = t0
                    t0 = mem64[stack + frame.lo]
                    mem64[p0 + XEC_ES + ES_IVAL] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p0
                    a1 += XEC_CAND
                    invoke build_cand
                    a0 = p0
                    a1 = p0
                    a1 += XEC_CAND
                    invoke cand_consider
                end
            end

            // Candidate B: short acc (base+4/5)
            t0 = mem64[stack + frame.sz]
            if t0 == 2 then
                t1:32 = mem8[p0 + XC_VALID]
                if t1:32 ~= 0 then
                    goto .ai_gen
                end
            end
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_REG then
                t0 = mem64[p3 + XO_RNUM]
                if t0 == 0 then
                    t0 = mem64[p3 + XO_RCLS]
                    if t0 ~= XR_GP8H then
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p1
                        a2 = p2
                        invoke es_init
                        a0 = p0
                        a0 += XEC_ES
                        a1 = mem64[stack + frame.sz]
                        a2 = 0
                        invoke es_apply_osize
                        t0 = 1
                        mem64[p0 + XEC_ES + ES_OPLEN] = t0
                        t0 = mem64[stack + frame.alu]
                        t0 <<= 3
                        t0 += 4
                        t1 = mem64[stack + frame.sz]
                        if t1 ~= 1 then
                            t0 += 1
                        end
                        mem64[p0 + XEC_ES + ES_OP0] = t0
                        if t1 == 8 then
                            t1 = 4
                        end
                        mem64[p0 + XEC_ES + ES_IBYTES] = t1
                        t0 = mem64[stack + frame.lo]
                        mem64[p0 + XEC_ES + ES_IVAL] = t0
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p0
                        a1 += XEC_CAND
                        invoke build_cand
                        a0 = p0
                        a1 = p0
                        a1 += XEC_CAND
                        invoke cand_consider
                    end
                end
            end

        .ai_gen:
            // Candidate C: 80/81 /alu imm
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.sz]
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t1 = mem64[stack + frame.sz]
            t0 = 0x81
            if t1 == 1 then
                t0 = 0x80
            end
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = mem64[stack + frame.alu]
            t0 <<= 16
            mem64[p0 + XEC_ES + ES_MODRM] = t0
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_REG then
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_rm_reg
            else
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
            end
            t1 = mem64[stack + frame.sz]
            if t1 == 8 then
                t1 = 4
            end
            mem64[p0 + XEC_ES + ES_IBYTES] = t1
            t0 = mem64[stack + frame.lo]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build

        .err_ambig:
            a0 = mem64[p1 + XI_FILE]
            a1 = mem64[p3 + XO_LINE]
            addr.near @a2, _m_ambig
            invoke sys.diag_err
        .fail:
            r0 = XRES_FAIL
            goto .ret
        .unsup:
            r0 = XRES_UNSUP
            goto .ret
        .build:
            r0 = XRES_BUILD
        .ret:
        end
        ret
    end

align 4
// ---- Category 5: TEST, LEA, MOVZX, MOVSX, MOVSXD, BSF, BSR, CMOVcc, SHIFTS ----
// enc_test_lea_shift(arg0=XEncCtx*) -> ret0=XRES_*
enc_test_lea_shift:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v0: u64, v1: u64), align 16
            p0 = a0
            t0 = mem64[p0 + XEC_NOPS]
            if t0 ~= 2 then
                r0 = XRES_NEXT
                goto .ret
            end
            p1 = mem64[p0 + XEC_INSN]
            p2 = mem64[p0 + XEC_MBITS]
            p3 = p1
            p3 += XI_OPS                // o0
            p4 = p3
            p4 += XO_SIZE               // o1

            // test r/m, r  OR  test r, m  OR  test r/m, imm
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_test
            invoke sys.streq
            if r0 == 0 then
                goto .chk_lea
            end
            t1 = mem64[p4 + XO_KIND]
            if t1 == XOP_IMM then
                goto .tst_imm
            end
            if t1 == XOP_MEM then
                // test r, m (commutative alias for test m, r)
                t0 = mem64[p3 + XO_KIND]
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke is_gp
                if r0 == 0 then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                mem64[stack + frame.v0] = r0
                a1 = r0
                a0 = p4
                invoke check_mem_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = p4
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v0]
                a2 = 0
                invoke es_apply_osize
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t1 = mem64[stack + frame.v0]
                t0 = 0x85
                if t1 == 1 then
                    t0 = 0x84
                end
                mem64[p0 + XEC_ES + ES_OP0] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_reg_fld
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
                goto .build
            end
            if t1 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p4 + XO_RCLS]
            invoke is_gp
            if r0 == 0 then
                goto .unsup
            end
            a0 = mem64[p4 + XO_RCLS]
            invoke reg_size
            mem64[stack + frame.v0] = r0
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_REG then
                a0 = mem64[p3 + XO_RCLS]
                invoke is_gp
                if r0 == 0 then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                t0 = mem64[stack + frame.v0]
                if r0 ~= t0 then
                    goto .unsup
                end
            else
                if t0 ~= XOP_MEM then
                    goto .unsup
                end
                a0 = p3
                a1 = mem64[stack + frame.v0]
                invoke check_mem_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = p3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t1 = mem64[stack + frame.v0]
            t0 = 0x85
            if t1 == 1 then
                t0 = 0x84
            end
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p4 + XO_RCLS]
            a2 = mem64[p4 + XO_RNUM]
            invoke es_apply_reg_fld
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_REG then
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_rm_reg
            else
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
            end
            goto .build

        .tst_imm:
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_REG then
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                if r0 == 0 then
                    goto .unsup
                end
                mem64[stack + frame.v0] = r0
            else
                if t0 ~= XOP_MEM then
                    goto .unsup
                end
                t0 = mem64[p3 + XO_SZHINT]
                if t0 == 0 then
                    goto .err_ambig
                end
                mem64[stack + frame.v0] = t0
                a0 = t0
                invoke is_gp_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = p3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
            end
            a0 = mem64[p4 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.v1] = r0 // imm
            a0 := r0
            t0 = mem64[stack + frame.v0]
            a3 = t0
            a4 = 0
            if t0 == 8 then
                a3 = 4
                a4 = 2
            end
            invoke imm_fits_sz
            if r0 == 0 then
                goto .unsup
            end
            // Candidate 1: short accumulator A8/A9
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_REG then
                t0 = mem64[p3 + XO_RNUM]
                if t0 == 0 then
                    t0 = mem64[p3 + XO_RCLS]
                    if t0 ~= XR_GP8H then
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p1
                        a2 = p2
                        invoke es_init
                        a0 = p0
                        a0 += XEC_ES
                        a1 = mem64[stack + frame.v0]
                        a2 = 0
                        invoke es_apply_osize
                        t0 = 1
                        mem64[p0 + XEC_ES + ES_OPLEN] = t0
                        t1 = mem64[stack + frame.v0]
                        t0 = 0xa9
                        if t1 == 1 then
                            t0 = 0xa8
                        end
                        mem64[p0 + XEC_ES + ES_OP0] = t0
                        if t1 == 8 then
                            t1 = 4
                        end
                        mem64[p0 + XEC_ES + ES_IBYTES] = t1
                        t0 = mem64[stack + frame.v1]
                        mem64[p0 + XEC_ES + ES_IVAL] = t0
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p0
                        a1 += XEC_CAND
                        invoke build_cand
                        a0 = p0
                        a1 = p0
                        a1 += XEC_CAND
                        invoke cand_consider
                    end
                end
            end
            // Candidate 2: F6 /0 ib or F7 /0 iw/id
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t1 = mem64[stack + frame.v0]
            t0 = 0xf7
            if t1 == 1 then
                t0 = 0xf6
            end
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_REG then
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_rm_reg
            else
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
            end
            t1 = mem64[stack + frame.v0]
            if t1 == 8 then
                t1 = 4
            end
            mem64[p0 + XEC_ES + ES_IBYTES] = t1
            t0 = mem64[stack + frame.v1]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build

        .chk_lea:
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_lea
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[p3 + XO_KIND]
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                t0 = mem64[p4 + XO_KIND]
                if t0 ~= XOP_MEM then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                if r0 <s 2 then
                    goto .unsup
                end
                mem64[stack + frame.v0] = r0
                a0 = p1
                a1 = p4
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v0]
                a2 = 0
                invoke es_apply_osize
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = 0x8d
                mem64[p0 + XEC_ES + ES_OP0] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_reg_fld
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
                goto .build
            end

            // movzx / movsx / movsxd
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_movzx
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xb6
                mem64[stack + frame.v1] = t0
                goto .mzx_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_movsx
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xbe
                mem64[stack + frame.v1] = t0
                goto .mzx_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_movsxd
            invoke sys.streq
            if r0 ~= 0 then
                goto .do_msxd
            end
            goto .chk_bsf

        .mzx_go:
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 <s 2 then
                goto .unsup
            end
            mem64[stack + frame.v0] = r0 // dst sz
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_REG then
                a0 = mem64[p4 + XO_RCLS]
                invoke reg_size
                if r0 ~= 1 then
                    if r0 ~= 2 then
                        goto .unsup
                    end
                end
            else
                if t0 ~= XOP_MEM then
                    goto .unsup
                end
                r0 = mem64[p4 + XO_SZHINT]
                if r0 == 0 then
                    goto .err_ambig
                end
                if r0 ~= 1 then
                    if r0 ~= 2 then
                        goto .unsup
                    end
                end
            end
            t0 = mem64[stack + frame.v0]
            if r0 >=s t0 then
                goto .unsup             // src must be strictly narrower than dst
            end
            t1 = mem64[stack + frame.v1]
            if r0 == 2 then
                t1 += 1
            end
            mem64[stack + frame.v1] = t1
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = mem64[stack + frame.v1]
            t0 <<= 8
            t0 |= 0x0f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_reg_fld
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_REG then
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p4 + XO_RCLS]
                a2 = mem64[p4 + XO_RNUM]
                invoke es_apply_rm_reg
                goto .build
            end
        .mzx_rm_m:
            a0 = p1
            a1 = p4
            a2 = p2
            a3 = p0
            a3 += XEC_MEM
            invoke resolve_mem
            if r0 == 0 then
                goto .fail
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p0
            a1 += XEC_MEM
            invoke es_apply_rm_mem
            goto .build

        .do_msxd:
            if p2 ~= 64 then
                goto .unsup
            end
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 <s 2 then
                goto .unsup
            end
            mem64[stack + frame.v0] = r0 // dst sz
            t1 = 4
            if r0 == 2 then
                t1 = 2
            end
            mem64[stack + frame.v1] = t1 // expected src sz
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_REG then
                a0 = mem64[p4 + XO_RCLS]
                invoke reg_size
                t1 = mem64[stack + frame.v1]
                if r0 ~= t1 then
                    goto .unsup
                end
            else
                if t0 ~= XOP_MEM then
                    goto .unsup
                end
                a0 = p4
                a1 = t1
                invoke check_mem_sz
                if r0 == 0 then
                    goto .unsup
                end
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0x63
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_reg_fld
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_REG then
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p4 + XO_RCLS]
                a2 = mem64[p4 + XO_RNUM]
                invoke es_apply_rm_reg
                goto .build
            end
            goto .mzx_rm_m

        .chk_bsf:
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_bsf
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xbc
                mem64[stack + frame.v1] = t0
                goto .op0f_r_rm
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_bsr
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xbd
                mem64[stack + frame.v1] = t0
                goto .op0f_r_rm
            end
            // cmovcc?
            a2 = mem64[p0 + XEC_MNEM]
            t0:32 = mem8[a2]
            if t0:32 == 'c' then
                t0:32 = mem8[a2 + 1]
                if t0:32 == 'm' then
                    t0:32 = mem8[a2 + 2]
                    if t0:32 == 'o' then
                        t0:32 = mem8[a2 + 3]
                        if t0:32 == 'v' then
                            a0 = a2
                            a0 += 4
                            invoke parse_cc
                            if r0 >=s 0 then
                                r0 += 0x40
                                mem64[stack + frame.v1] = r0
                                goto .op0f_r_rm
                            end
                        end
                    end
                end
            end
            goto .chk_sh

        .op0f_r_rm:
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 <s 2 then
                goto .unsup
            end
            mem64[stack + frame.v0] = r0
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_REG then
                a0 = mem64[p4 + XO_RCLS]
                invoke reg_size
                t1 = mem64[stack + frame.v0]
                if r0 ~= t1 then
                    goto .unsup
                end
            else
                if t0 ~= XOP_MEM then
                    goto .unsup
                end
                a0 = p4
                a1 = mem64[stack + frame.v0]
                invoke check_mem_sz
                if r0 == 0 then
                    goto .unsup
                end
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = mem64[stack + frame.v1]
            t0 <<= 8
            t0 |= 0x0f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_reg_fld
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_REG then
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p4 + XO_RCLS]
                a2 = mem64[p4 + XO_RNUM]
                invoke es_apply_rm_reg
                goto .build
            end
            goto .mzx_rm_m

        .chk_sh:
            // Shifts: rol(0), ror(1), rcl(2), rcr(3), shl/sal(4), shr(5), sar(7)
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_rol
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                goto .sh_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_ror
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 1
                goto .sh_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_rcl
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 2
                goto .sh_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_rcr
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 3
                goto .sh_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_shl
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 4
                goto .sh_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_sal
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 4
                goto .sh_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_shr
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 5
                goto .sh_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_sar
            invoke sys.streq
            if r0 == 0 then
                r0 = XRES_NEXT
                goto .ret
            end
            t0 = 7
        .sh_go:
            mem64[stack + frame.v1] = t0 // shift ext
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_REG then
                a0 = mem64[p3 + XO_RCLS]
                invoke is_gp
                if r0 == 0 then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                if r0 == 0 then
                    goto .unsup
                end
                mem64[stack + frame.v0] = r0
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v0]
                a2 = 0
                invoke es_apply_osize
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = mem64[stack + frame.v1]
                t0 <<= 16
                mem64[p0 + XEC_ES + ES_MODRM] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_rm_reg
            else
                if t0 ~= XOP_MEM then
                    goto .unsup
                end
                t0 = mem64[p3 + XO_SZHINT]
                if t0 == 0 then
                    goto .err_ambig
                end
                mem64[stack + frame.v0] = t0
                a0 = t0
                invoke is_gp_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = p3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v0]
                a2 = 0
                invoke es_apply_osize
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = mem64[stack + frame.v1]
                t0 <<= 16
                mem64[p0 + XEC_ES + ES_MODRM] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
            end
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_REG then
                a0 = mem64[p4 + XO_RCLS]
                invoke reg_size
                if r0 ~= 1 then
                    goto .unsup
                end
                t0 = mem64[p4 + XO_RNUM]
                if t0 ~= 1 then
                    goto .unsup
                end
                t1 = mem64[stack + frame.v0]
                t0 = 0xd3
                if t1 == 1 then
                    t0 = 0xd2
                end
                mem64[p0 + XEC_ES + ES_OP0] = t0
                goto .build
            end
            if t0 ~= XOP_IMM then
                goto .unsup
            end
            a0 = mem64[p4 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.v1] = r0
            a0 := r0
            a3 = 1
            a4 = 1
            invoke imm_fits_sz
            if r0 == 0 then
                goto .unsup
            end
            t0 = mem64[stack + frame.v1]
            t1 = mem64[stack + frame.v0]
            if t0 == 1 then
                a2 = 0xd1
                if t1 == 1 then
                    a2 = 0xd0
                end
                mem64[p0 + XEC_ES + ES_OP0] = a2
                goto .build
            end
            a2 = 0xc1
            if t1 == 1 then
                a2 = 0xc0
            end
            mem64[p0 + XEC_ES + ES_OP0] = a2
            a2 = 1
            mem64[p0 + XEC_ES + ES_IBYTES] = a2
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build

        .err_ambig:
            a0 = mem64[p1 + XI_FILE]
            a1 = mem64[p3 + XO_LINE]
            addr.near @a2, _m_ambig
            invoke sys.diag_err
        .fail:
            r0 = XRES_FAIL
            goto .ret
        .unsup:
            r0 = XRES_UNSUP
            goto .ret
        .build:
            r0 = XRES_BUILD
        .ret:
        end
        ret
    end

align 4
// ---- Category 6: 3-op GP (SHLD/SHRD/IMUL/BMI1/BMI2) & 1-op GP (PUSH/POP/INC/DEC/BSWAP/SETcc/Grp3) ----
// enc_3op_1op_gp(arg0=XEncCtx*) -> ret0=XRES_*
enc_3op_1op_gp:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(o2: u64, v0: u64, v1: u64, v2: u64, v3: u64, v4: u64), align 16
            p0 = a0
            p1 = mem64[p0 + XEC_INSN]
            p2 = mem64[p0 + XEC_MBITS]
            p3 = p1
            p3 += XI_OPS                // o0
            p4 = p3
            p4 += XO_SIZE               // o1
            t0 = p4
            t0 += XO_SIZE               // o2
            mem64[stack + frame.o2] = t0

            t0 = mem64[p0 + XEC_NOPS]
            if t0 == 1 then
                goto .chk_1op_only
            end
            if t0 ~= 3 then
                r0 = XRES_NEXT
                goto .ret
            end

            // 3-op: shld / shrd / imul / BMI1/BMI2
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_shld
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xa4
                mem64[stack + frame.v0] = t0
                goto .shd_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_shrd
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xac
                mem64[stack + frame.v0] = t0
                goto .shd_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_imul
            invoke sys.streq
            if r0 ~= 0 then
                goto .do_imul3
            end

            // BMI1/BMI2 3-op table
            addr.near @a2, _bmi3_tbl
            mem64[stack + frame.v0] = a2
            a1 = mem64[a2]
            while a1 ~= 0 do
                a0 = mem64[p0 + XEC_MNEM]
                invoke sys.streq
                if r0 ~= 0 then
                    goto .bmi3_hit
                end
                a2 = mem64[stack + frame.v0]
                a2 += 16
                mem64[stack + frame.v0] = a2
                a1 = mem64[a2]
            end
            r0 = XRES_NEXT
            goto .ret

        .bmi3_hit:
            a2 = mem64[stack + frame.v0]
            t0 = mem64[a2 + 8]
            mem64[stack + frame.v1] = t0 // spec
            t1 = t0
            t1 >>= 12
            t1 &= 3
            mem64[stack + frame.v2] = t1 // pat
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke is_gp
            if r0 == 0 then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 ~= 4 then
                if r0 ~= 8 then
                    goto .unsup
                end
                if p2 ~= 64 then
                    goto .unsup
                end
            end
            mem64[stack + frame.v0] = r0 // sz
            t1 = mem64[stack + frame.v2]
            if t1 == 2 then
                goto .bmi3_rorx
            end
            if t1 == 1 then
                a2 = mem64[stack + frame.o2] // vvvv_op
                a3 = p4                      // rm_op
            else
                a2 = p4                      // vvvv_op
                a3 = mem64[stack + frame.o2] // rm_op
            end
            mem64[stack + frame.v3] = a2
            mem64[stack + frame.v4] = a3
            t0 = mem64[a2 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[a2 + XO_RCLS]
            invoke reg_size
            t0 = mem64[stack + frame.v0]
            if r0 ~= t0 then
                goto .unsup
            end
            a3 = mem64[stack + frame.v4]
            t0 = mem64[a3 + XO_KIND]
            if t0 == XOP_MEM then
                t1 = mem64[a3 + XO_SZHINT]
                if t1 ~= 0 then
                    a2 = mem64[stack + frame.v0]
                    if t1 ~= a2 then
                        goto .unsup
                    end
                end
                a0 = p1
                a1 = a3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
            else
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                a0 = mem64[a3 + XO_RCLS]
                invoke reg_size
                t0 = mem64[stack + frame.v0]
                if r0 ~= t0 then
                    goto .unsup
                end
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            t0 = 0x100
            a2 = mem64[stack + frame.v1] // spec
            t1 = a2
            t1 >>= 10
            t1 &= 3
            t1 <<= 12
            t0 |= t1                    // map
            t1 = a2
            t1 >>= 8
            t1 &= 3
            t1 <<= 18
            t0 |= t1                    // pp
            t1 = mem64[stack + frame.v0]
            if t1 == 8 then
                t0 |= 0x200000          // W=1 (1<<21)
            end
            a3 = mem64[stack + frame.v3] // vvvv_op
            t1 = mem64[a3 + XO_RNUM]
            t1 <<= 24
            t0 |= t1
            mem64[p0 + XEC_ES + ES_REX] = t0
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            a2 &= 0xff
            mem64[p0 + XEC_ES + ES_OP0] = a2
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_reg_fld
            a3 = mem64[stack + frame.v4]
            t0 = mem64[a3 + XO_KIND]
            if t0 == XOP_MEM then
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
            else
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[a3 + XO_RCLS]
                a2 = mem64[a3 + XO_RNUM]
                invoke es_apply_rm_reg
            end
            goto .build

        .bmi3_rorx:
            a2 = mem64[stack + frame.o2]
            t0 = mem64[a2 + XO_KIND]
            if t0 ~= XOP_IMM then
                goto .unsup
            end
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_MEM then
                t1 = mem64[p4 + XO_SZHINT]
                if t1 ~= 0 then
                    a3 = mem64[stack + frame.v0]
                    if t1 ~= a3 then
                        goto .unsup
                    end
                end
                a0 = p1
                a1 = p4
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
            else
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                a0 = mem64[p4 + XO_RCLS]
                invoke reg_size
                t0 = mem64[stack + frame.v0]
                if r0 ~= t0 then
                    goto .unsup
                end
            end
            a2 = mem64[stack + frame.o2]
            a0 = mem64[a2 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.v3] = r0
            a0 := r0
            a3 = 1
            a4 = 1
            invoke imm_fits_sz
            if r0 == 0 then
                goto .unsup
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            movi @t0, 0x000c3100
            t1 = mem64[stack + frame.v0]
            if t1 == 8 then
                t0 |= 0x200000
            end
            mem64[p0 + XEC_ES + ES_REX] = t0
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t1 = 0xf0
            mem64[p0 + XEC_ES + ES_OP0] = t1
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            t0 = mem64[stack + frame.v3]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_reg_fld
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_MEM then
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
            else
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p4 + XO_RCLS]
                a2 = mem64[p4 + XO_RNUM]
                invoke es_apply_rm_reg
            end
            goto .build

        .shd_go:
            t0 = mem64[p4 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p4 + XO_RCLS]
            invoke is_gp
            if r0 == 0 then
                goto .unsup
            end
            a0 = mem64[p4 + XO_RCLS]
            invoke reg_size
            if r0 <s 2 then
                goto .unsup
            end
            if r0 >s 8 then
                goto .unsup
            end
            mem64[stack + frame.v1] = r0 // sz
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_MEM then
                t1 = mem64[p3 + XO_SZHINT]
                if t1 ~= 0 then
                    if t1 ~= r0 then
                        goto .unsup
                    end
                end
                a0 = p1
                a1 = p3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
            else
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                t1 = mem64[stack + frame.v1]
                if r0 ~= t1 then
                    goto .unsup
                end
            end
            a2 = mem64[stack + frame.o2]
            t0 = mem64[a2 + XO_KIND]
            if t0 == XOP_REG then
                a0 = mem64[a2 + XO_RCLS]
                invoke reg_size
                if r0 ~= 1 then
                    goto .unsup
                end
                a2 = mem64[stack + frame.o2]
                t0 = mem64[a2 + XO_RNUM]
                if t0 ~= 1 then
                    goto .unsup
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v1]
                a2 = 0
                invoke es_apply_osize
                t0 = 2
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = mem64[stack + frame.v0]
                t0 += 1
                t0 <<= 8
                t0 |= 0x0f
                mem64[p0 + XEC_ES + ES_OP0] = t0
            else
                if t0 ~= XOP_IMM then
                    goto .unsup
                end
                a0 = mem64[a2 + XO_BASE_CLS]
                invoke expr.eval
                if a3 == 0 then
                    goto .fail
                end
                mem64[stack + frame.v2] = r0
                a0 := r0
                a3 = 1
                a4 = 1
                invoke imm_fits_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v1]
                a2 = 0
                invoke es_apply_osize
                t0 = 2
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = mem64[stack + frame.v0]
                t0 <<= 8
                t0 |= 0x0f
                mem64[p0 + XEC_ES + ES_OP0] = t0
                t0 = 1
                mem64[p0 + XEC_ES + ES_IBYTES] = t0
                t0 = mem64[stack + frame.v2]
                mem64[p0 + XEC_ES + ES_IVAL] = t0
            end
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p4 + XO_RCLS]
            a2 = mem64[p4 + XO_RNUM]
            invoke es_apply_reg_fld
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_MEM then
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
            else
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_rm_reg
            end
            goto .build

        .do_imul3:
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            t1 = mem64[p4 + XO_KIND]
            if t1 ~= XOP_REG then
                if t1 ~= XOP_MEM then
                    goto .unsup
                end
            end
            a2 = mem64[stack + frame.o2]
            t0 = mem64[a2 + XO_KIND]
            if t0 ~= XOP_IMM then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 <s 2 then
                goto .unsup
            end
            if r0 >s 8 then
                goto .unsup
            end
            mem64[stack + frame.v0] = r0 // sz
            t1 = mem64[p4 + XO_KIND]
            if t1 == XOP_MEM then
                t0 = mem64[p4 + XO_SZHINT]
                if t0 ~= 0 then
                    if t0 ~= r0 then
                        goto .unsup
                    end
                end
                a0 = p1
                a1 = p4
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
            else
                a0 = mem64[p4 + XO_RCLS]
                invoke reg_size
                t0 = mem64[stack + frame.v0]
                if r0 ~= t0 then
                    goto .unsup
                end
            end
            a2 = mem64[stack + frame.o2]
            a0 = mem64[a2 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.v1] = r0 // lo
            mem64[stack + frame.v2] = a2 // flags
            a0 := r0
            t0 = mem64[stack + frame.v0]
            a3 = t0
            a4 = 0
            if t0 == 8 then
                a3 = 4
                a4 = 2
            end
            invoke imm_fits_sz
            if r0 == 0 then
                goto .unsup
            end
            a0 = mem64[stack + frame.v1]
            a1 = mem64[stack + frame.v2]
            a2 = mem64[stack + frame.v0]
            invoke imm_fits_s8_for_sz
            mem64[stack + frame.v3] = r0 // fits_s8
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t1 = mem64[stack + frame.v3]
            if t1 ~= 0 then
                t0 = 0x6b
                mem64[p0 + XEC_ES + ES_OP0] = t0
                t0 = 1
                mem64[p0 + XEC_ES + ES_IBYTES] = t0
            else
                t0 = 0x69
                mem64[p0 + XEC_ES + ES_OP0] = t0
                t0 = mem64[stack + frame.v0]
                if t0 == 8 then
                    t0 = 4
                end
                mem64[p0 + XEC_ES + ES_IBYTES] = t0
            end
            t0 = mem64[stack + frame.v1]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_reg_fld
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_MEM then
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
            else
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p4 + XO_RCLS]
                a2 = mem64[p4 + XO_RNUM]
                invoke es_apply_rm_reg
            end
            goto .build

        .chk_1op_only:
            // push / pop
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_push
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0x50
                mem64[stack + frame.v0] = t0
                goto .pp_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_pop
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0x58
                mem64[stack + frame.v0] = t0
                goto .pp_go
            end
            // inc / dec
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_inc
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                mem64[stack + frame.v0] = t0
                goto .id_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_dec
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 1
                mem64[stack + frame.v0] = t0
                goto .id_go
            end
            // bswap
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_bswap
            invoke sys.streq
            if r0 ~= 0 then
                goto .do_bswap
            end
            // setcc
            a2 = mem64[p0 + XEC_MNEM]
            t0:32 = mem8[a2]
            if t0:32 == 's' then
                t0:32 = mem8[a2 + 1]
                if t0:32 == 'e' then
                    t0:32 = mem8[a2 + 2]
                    if t0:32 == 't' then
                        a0 = a2
                        a0 += 3
                        invoke parse_cc
                        if r0 >=s 0 then
                            mem64[stack + frame.v0] = r0
                            t0 = mem64[p3 + XO_KIND]
                            if t0 == XOP_MEM then
                                t1 = mem64[p3 + XO_SZHINT]
                                if t1 ~= 0 then
                                    if t1 ~= 1 then
                                        goto .unsup
                                    end
                                end
                                a0 = p1
                                a1 = p3
                                a2 = p2
                                a3 = p0
                                a3 += XEC_MEM
                                invoke resolve_mem
                                if r0 == 0 then
                                    goto .fail
                                end
                                a0 = p0
                                a0 += XEC_ES
                                a1 = p1
                                a2 = p2
                                invoke es_init
                                t0 = 2
                                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                                t0 = mem64[stack + frame.v0]
                                t0 += 0x90
                                t0 <<= 8
                                t0 |= 0x0f
                                mem64[p0 + XEC_ES + ES_OP0] = t0
                                a0 = p0
                                a0 += XEC_ES
                                a1 = p0
                                a1 += XEC_MEM
                                invoke es_apply_rm_mem
                                goto .build
                            end
                            if t0 ~= XOP_REG then
                                goto .unsup
                            end
                            a0 = mem64[p3 + XO_RCLS]
                            invoke reg_size
                            if r0 ~= 1 then
                                goto .unsup
                            end
                            a0 = p0
                            a0 += XEC_ES
                            a1 = p1
                            a2 = p2
                            invoke es_init
                            t0 = 2
                            mem64[p0 + XEC_ES + ES_OPLEN] = t0
                            t0 = mem64[stack + frame.v0]
                            t0 += 0x90
                            t0 <<= 8
                            t0 |= 0x0f
                            mem64[p0 + XEC_ES + ES_OP0] = t0
                            a0 = p0
                            a0 += XEC_ES
                            a1 = mem64[p3 + XO_RCLS]
                            a2 = mem64[p3 + XO_RNUM]
                            invoke es_apply_rm_reg
                            goto .build
                        end
                    end
                end
            end

            // Group 3: not/neg/mul/imul/div/idiv
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_not
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 2
                goto .g3_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_neg
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 3
                goto .g3_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_mul
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 4
                goto .g3_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_imul
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 5
                goto .g3_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_div
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 6
                goto .g3_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_idiv
            invoke sys.streq
            if r0 == 0 then
                r0 = XRES_NEXT
                goto .ret
            end
            t0 = 7
        .g3_go:
            mem64[stack + frame.v0] = t0 // ext
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_MEM then
                t1 = mem64[p3 + XO_SZHINT]
                if t1 == 0 then
                    goto .err_ambig
                end
                mem64[stack + frame.v1] = t1
                a0 = t1
                invoke is_gp_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = p3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                t0 = mem64[stack + frame.v0]
                if t0 == 2 then
                    t1 = 1
                    mem64[p0 + XEC_LOCK_OK] = t1
                else
                    if t0 == 3 then
                        t1 = 1
                        mem64[p0 + XEC_LOCK_OK] = t1
                    end
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v1]
                a2 = 0
                invoke es_apply_osize
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t1 = mem64[stack + frame.v1]
                t0 = 0xf7
                if t1 == 1 then
                    t0 = 0xf6
                end
                mem64[p0 + XEC_ES + ES_OP0] = t0
                t0 = mem64[stack + frame.v0]
                t0 <<= 16
                mem64[p0 + XEC_ES + ES_MODRM] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
                goto .build
            end
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke is_gp
            if r0 == 0 then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 == 0 then
                goto .unsup
            end
            mem64[stack + frame.v1] = r0
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v1]
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t1 = mem64[stack + frame.v1]
            t0 = 0xf7
            if t1 == 1 then
                t0 = 0xf6
            end
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = mem64[stack + frame.v0]
            t0 <<= 16
            mem64[p0 + XEC_ES + ES_MODRM] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_rm_reg
            goto .build

        .pp_go:
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_MEM then
                t1 = mem64[p3 + XO_SZHINT]
                if t1 == 0 then
                    goto .err_ambig
                end
                if t1 <s 2 then
                    goto .unsup
                end
                mem64[stack + frame.v1] = t1
                a0 = t1
                invoke is_gp_sz
                if r0 == 0 then
                    goto .unsup
                end
                t1 = mem64[stack + frame.v1]
                if p2 == 64 then
                    if t1 == 4 then
                        goto .unsup
                    end
                else
                    if t1 >s 4 then
                        goto .unsup
                    end
                end
                a0 = p1
                a1 = p3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v1]
                a2 = 1
                invoke es_apply_osize
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t1 = mem64[stack + frame.v0]
                if t1 == 0x58 then
                    t0 = 0x8f
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    t0 = 0
                    mem64[p0 + XEC_ES + ES_MODRM] = t0
                else
                    t0 = 0xff
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    movi @t0, 6 << 16
                    mem64[p0 + XEC_ES + ES_MODRM] = t0
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
                goto .build
            end
            if t0 == XOP_IMM then
                t1 = mem64[stack + frame.v0]
                if t1 == 0x58 then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_BASE_CLS]
                invoke expr.eval
                if a3 == 0 then
                    goto .fail
                end
                mem64[stack + frame.v1] = r0 // lo
                mem64[stack + frame.v2] = a2 // flags
                a0 := r0
                a3 = 4
                a4 = 0
                if p2 == 16 then
                    a3 = 2
                else
                    if p2 == 64 then
                        a4 = 2
                    end
                end
                mem64[stack + frame.v3] = a3
                invoke imm_fits_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = mem64[stack + frame.v1]
                a1 = mem64[stack + frame.v2]
                a2 = mem64[stack + frame.v3]
                if p2 == 64 then
                    a2 = 8
                end
                invoke imm_fits_s8_for_sz
                if r0 ~= 0 then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t1 = 0x6a
                    mem64[p0 + XEC_ES + ES_OP0] = t1
                    mem64[p0 + XEC_ES + ES_IBYTES] = t0
                    t0 = mem64[stack + frame.v1]
                    mem64[p0 + XEC_ES + ES_IVAL] = t0
                    goto .build
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = 0x68
                mem64[p0 + XEC_ES + ES_OP0] = t0
                t0 = mem64[stack + frame.v3]
                mem64[p0 + XEC_ES + ES_IBYTES] = t0
                t0 = mem64[stack + frame.v1]
                mem64[p0 + XEC_ES + ES_IVAL] = t0
                goto .build
            end
            if t0 ~= XOP_REG then
                goto .unsup
            end
            t1 = mem64[p3 + XO_RCLS]
            if t1 == XR_SEG then
                a2 = mem64[p3 + XO_RNUM]
                if a2 >=s 4 then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    t0 = 2
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    a2 = mem64[p3 + XO_RNUM]
                    t0 = 0xa0
                    if a2 == 5 then
                        t0 = 0xa8
                    end
                    t1 = mem64[stack + frame.v0]
                    if t1 == 0x58 then
                        t0 += 1
                    end
                    t0 <<= 8
                    t0 |= 0x0f
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    goto .build
                end
                if p2 == 64 then
                    goto .unsup
                end
                t1 = mem64[stack + frame.v0]
                if t1 == 0x58 then
                    if a2 == 1 then
                        goto .unsup     // pop cs illegal
                    end
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = mem64[p3 + XO_RNUM]
                t0 <<= 3
                t0 |= 6
                t1 = mem64[stack + frame.v0]
                if t1 == 0x58 then
                    t0 += 1
                end
                mem64[p0 + XEC_ES + ES_OP0] = t0
                goto .build
            end
            a0 = t1
            invoke is_gp
            if r0 == 0 then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 <s 2 then
                goto .unsup
            end
            if p2 == 64 then
                if r0 == 4 then
                    goto .unsup
                end
            else
                if r0 == 8 then
                    goto .unsup
                end
            end
            mem64[stack + frame.v1] = r0
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v1]
            a2 = 1
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = mem64[p3 + XO_RNUM]
            t1 = t0
            t1 &= 7
            a2 = mem64[stack + frame.v0]
            t1 += a2
            mem64[p0 + XEC_ES + ES_OP0] = t1
            if t0 >=s 8 then
                t1 = mem64[p0 + XEC_ES + ES_REX]
                t1 |= 1
                mem64[p0 + XEC_ES + ES_REX] = t1
            end
            goto .build

        .id_go:
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_MEM then
                t1 = mem64[p3 + XO_SZHINT]
                if t1 == 0 then
                    goto .err_ambig
                end
                mem64[stack + frame.v1] = t1
                a0 = t1
                invoke is_gp_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = p3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                t0 = 1
                mem64[p0 + XEC_LOCK_OK] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t1 = mem64[stack + frame.v1]
                if t1 ~= 1 then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = t1
                    a2 = 0
                    invoke es_apply_osize
                end
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t1 = mem64[stack + frame.v1]
                t0 = 0xff
                if t1 == 1 then
                    t0 = 0xfe
                end
                mem64[p0 + XEC_ES + ES_OP0] = t0
                t0 = mem64[stack + frame.v0]
                t0 <<= 16
                mem64[p0 + XEC_ES + ES_MODRM] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
                goto .build
            end
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 == 0 then
                goto .unsup
            end
            mem64[stack + frame.v1] = r0
            if p2 ~= 64 then
                if r0 >=s 2 then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[stack + frame.v1]
                    a2 = 0
                    invoke es_apply_osize
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = mem64[stack + frame.v0]
                    t0 <<= 3
                    t0 += 0x40
                    t1 = mem64[p3 + XO_RNUM]
                    t0 += t1
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    goto .build
                end
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v1]
            a2 = 0
            invoke es_apply_osize
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t1 = mem64[stack + frame.v1]
            t0 = 0xff
            if t1 == 1 then
                t0 = 0xfe
            end
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = mem64[stack + frame.v0]
            t0 <<= 16
            mem64[p0 + XEC_ES + ES_MODRM] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_rm_reg
            goto .build

        .do_bswap:
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 ~= 4 then
                if r0 ~= 8 then
                    goto .unsup
                end
            end
            mem64[stack + frame.v0] = r0
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = mem64[p3 + XO_RNUM]
            t1 = t0
            t1 &= 7
            t1 += 0xc8
            t1 <<= 8
            t1 |= 0x0f
            mem64[p0 + XEC_ES + ES_OP0] = t1
            if t0 >=s 8 then
                t1 = mem64[p0 + XEC_ES + ES_REX]
                t1 |= 1
                mem64[p0 + XEC_ES + ES_REX] = t1
            end
            goto .build

        .err_ambig:
            a0 = mem64[p1 + XI_FILE]
            a1 = mem64[p3 + XO_LINE]
            addr.near @a2, _m_ambig
            invoke sys.diag_err
        .fail:
            r0 = XRES_FAIL
            goto .ret
        .unsup:
            r0 = XRES_UNSUP
            goto .ret
        .build:
            r0 = XRES_BUILD
        .ret:
        end
        ret
    end

align 4
// ---- Category 7: Extended 2-op GP (ENTER/XCHG/CMPXCHG/XADD/MOVBE/BMI1-2op/ADX/INVPCID/VMRW/MOVDIR/WRSS/INVLPGA/UD01/BOUND/ARPL/LSEG) ----
// enc_ext2_gp(arg0=XEncCtx*) -> ret0=XRES_*
enc_ext2_gp:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v0: u64, v1: u64, v2: u64, v3: u64), align 16
            p0 = a0
            p1 = mem64[p0 + XEC_INSN]
            p2 = mem64[p0 + XEC_MBITS]
            p3 = p1
            p3 += XI_OPS                // o0
            p4 = p3
            p4 += XO_SIZE               // o1

            // enter imm16, imm8 (C8 iw ib)
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_enter
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[p3 + XO_KIND]
                if t0 ~= XOP_IMM then
                    goto .unsup
                end
                t0 = mem64[p4 + XO_KIND]
                if t0 ~= XOP_IMM then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_BASE_CLS]
                invoke expr.eval
                if a3 == 0 then
                    goto .fail
                end
                mem64[stack + frame.v0] = r0
                a0 := r0
                a3 = 2
                a4 = 1
                invoke imm_fits_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = mem64[p4 + XO_BASE_CLS]
                invoke expr.eval
                if a3 == 0 then
                    goto .fail
                end
                mem64[stack + frame.v1] = r0
                a0 := r0
                a3 = 1
                a4 = 1
                invoke imm_fits_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t1 = 0xc8
                mem64[p0 + XEC_ES + ES_OP0] = t1
                t1 = 2
                mem64[p0 + XEC_ES + ES_IBYTES] = t1
                t1 = mem64[stack + frame.v0]
                mem64[p0 + XEC_ES + ES_IVAL] = t1
                mem64[p0 + XEC_ES + ES_I2BYTES] = t0
                t1 = mem64[stack + frame.v1]
                mem64[p0 + XEC_ES + ES_I2VAL] = t1
                goto .build
            end

            // xchg r/m, r  OR  xchg r, m
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_xchg
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[p3 + XO_KIND]
                t1 = mem64[p4 + XO_KIND]
                if t0 == XOP_REG then
                    if t1 == XOP_MEM then
                        mem64[stack + frame.v1] = p3 // rop
                        mem64[stack + frame.v2] = p4 // mop
                        goto .xchg_m_go
                    end
                    if t1 ~= XOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[p3 + XO_RCLS]
                    invoke is_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[p4 + XO_RCLS]
                    invoke is_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[p3 + XO_RCLS]
                    invoke reg_size
                    mem64[stack + frame.v0] = r0
                    a0 = mem64[p4 + XO_RCLS]
                    invoke reg_size
                    t0 = mem64[stack + frame.v0]
                    if r0 ~= t0 then
                        goto .unsup
                    end
                    if t0 >=s 2 then
                        a2 = mem64[p3 + XO_RNUM]
                        a3 = mem64[p4 + XO_RNUM]
                        if a2 == 0 then
                            goto .xchg_acc0
                        end
                        if a3 == 0 then
                            a3 = a2
                            goto .xchg_acc0
                        end
                        goto .xchg_rr_86
                    .xchg_acc0:
                        if p2 == 64 then
                            if t0 == 4 then
                                if a3 == 0 then
                                    goto .xchg_rr_86
                                end
                            end
                        end
                        mem64[stack + frame.v1] = a3
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p1
                        a2 = p2
                        invoke es_init
                        a0 = p0
                        a0 += XEC_ES
                        a1 = mem64[stack + frame.v0]
                        a2 = 0
                        invoke es_apply_osize
                        t0 = 1
                        mem64[p0 + XEC_ES + ES_OPLEN] = t0
                        t0 = mem64[stack + frame.v1]
                        t1 = t0
                        t1 &= 7
                        t1 += 0x90
                        mem64[p0 + XEC_ES + ES_OP0] = t1
                        if t0 >=s 8 then
                            t1 = mem64[p0 + XEC_ES + ES_REX]
                            t1 |= 1
                            mem64[p0 + XEC_ES + ES_REX] = t1
                        end
                        goto .build
                    end
                .xchg_rr_86:
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[stack + frame.v0]
                    a2 = 0
                    invoke es_apply_osize
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t1 = mem64[stack + frame.v0]
                    t0 = 0x87
                    if t1 == 1 then
                        t0 = 0x86
                    end
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p4 + XO_RCLS]
                    a2 = mem64[p4 + XO_RNUM]
                    invoke es_apply_reg_fld
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p3 + XO_RCLS]
                    a2 = mem64[p3 + XO_RNUM]
                    invoke es_apply_rm_reg
                    goto .build
                end
                if t0 ~= XOP_MEM then
                    goto .unsup
                end
                if t1 ~= XOP_REG then
                    goto .unsup
                end
                mem64[stack + frame.v1] = p4 // rop
                mem64[stack + frame.v2] = p3 // mop
            .xchg_m_go:
                a2 = mem64[stack + frame.v1]
                a0 = mem64[a2 + XO_RCLS]
                invoke is_gp
                if r0 == 0 then
                    goto .unsup
                end
                a2 = mem64[stack + frame.v1]
                a0 = mem64[a2 + XO_RCLS]
                invoke reg_size
                mem64[stack + frame.v0] = r0
                a1 = r0
                a0 = mem64[stack + frame.v2]
                invoke check_mem_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = mem64[stack + frame.v2]
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                t0 = 1
                mem64[p0 + XEC_LOCK_OK] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v0]
                a2 = 0
                invoke es_apply_osize
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t1 = mem64[stack + frame.v0]
                t0 = 0x87
                if t1 == 1 then
                    t0 = 0x86
                end
                mem64[p0 + XEC_ES + ES_OP0] = t0
                a3 = mem64[stack + frame.v1]
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[a3 + XO_RCLS]
                a2 = mem64[a3 + XO_RNUM]
                invoke es_apply_reg_fld
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
                goto .build
            end

            // cmpxchg (0F B0/B1) and xadd (0F C0/C1)
            t0 = 0xb0
            mem64[stack + frame.v1] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_cmpxchg
            invoke sys.streq
            if r0 ~= 0 then
                goto .cx_go
            end
            t0 = 0xc0
            mem64[stack + frame.v1] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_xadd
            invoke sys.streq
            if r0 == 0 then
                goto .chk_movbe
            end
        .cx_go:
            t0 = mem64[p4 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p4 + XO_RCLS]
            invoke is_gp
            if r0 == 0 then
                goto .unsup
            end
            a0 = mem64[p4 + XO_RCLS]
            invoke reg_size
            mem64[stack + frame.v0] = r0
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_MEM then
                a1 = r0
                a0 = p3
                invoke check_mem_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = p3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                t0 = 1
                mem64[p0 + XEC_LOCK_OK] = t0
            else
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke is_gp
                if r0 == 0 then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                t1 = mem64[stack + frame.v0]
                if r0 ~= t1 then
                    goto .unsup
                end
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = mem64[stack + frame.v1]
            t1 = mem64[stack + frame.v0]
            if t1 ~= 1 then
                t0 += 1
            end
            t0 <<= 8
            t0 |= 0x0f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p4 + XO_RCLS]
            a2 = mem64[p4 + XO_RNUM]
            invoke es_apply_reg_fld
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_MEM then
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
            else
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_rm_reg
            end
            goto .build

        .chk_movbe:
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_movbe
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[p3 + XO_KIND]
                t1 = mem64[p4 + XO_KIND]
                if t0 == XOP_REG then
                    if t1 ~= XOP_MEM then
                        goto .unsup
                    end
                    t0 = 0xf0
                    mem64[stack + frame.v1] = t0
                    mem64[stack + frame.v2] = p4 // mop
                    mem64[stack + frame.v3] = p3 // rop
                else
                    if t0 ~= XOP_MEM then
                        goto .unsup
                    end
                    if t1 ~= XOP_REG then
                        goto .unsup
                    end
                    t0 = 0xf1
                    mem64[stack + frame.v1] = t0
                    mem64[stack + frame.v2] = p3 // mop
                    mem64[stack + frame.v3] = p4 // rop
                end
                a2 = mem64[stack + frame.v3]
                a0 = mem64[a2 + XO_RCLS]
                invoke is_gp
                if r0 == 0 then
                    goto .unsup
                end
                a2 = mem64[stack + frame.v3]
                a0 = mem64[a2 + XO_RCLS]
                invoke reg_size
                if r0 <s 2 then
                    goto .unsup
                end
                mem64[stack + frame.v0] = r0
                a1 = r0
                a0 = mem64[stack + frame.v2]
                invoke check_mem_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = mem64[stack + frame.v2]
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v0]
                a2 = 0
                invoke es_apply_osize
                t0 = 3
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = 0x380f
                t1 = mem64[stack + frame.v1]
                t1 <<= 16
                t0 |= t1
                mem64[p0 + XEC_ES + ES_OP0] = t0
                a3 = mem64[stack + frame.v3]
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[a3 + XO_RCLS]
                a2 = mem64[a3 + XO_RNUM]
                invoke es_apply_reg_fld
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
                goto .build
            end

            // BMI1 2-op: blsr(1), blsmsk(2), blsi(3)
            addr.near @a2, _bmi2_tbl
            mem64[stack + frame.v0] = a2
            a1 = mem64[a2]
            while a1 ~= 0 do
                a0 = mem64[p0 + XEC_MNEM]
                invoke sys.streq
                if r0 ~= 0 then
                    a2 = mem64[stack + frame.v0]
                    t0 = mem64[a2 + 8]
                    mem64[stack + frame.v1] = t0
                    t0 = mem64[p3 + XO_KIND]
                    if t0 ~= XOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[p3 + XO_RCLS]
                    invoke is_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[p3 + XO_RCLS]
                    invoke reg_size
                    if r0 ~= 4 then
                        if r0 ~= 8 then
                            goto .unsup
                        end
                        if p2 ~= 64 then
                            goto .unsup
                        end
                    end
                    mem64[stack + frame.v0] = r0
                    t0 = mem64[p4 + XO_KIND]
                    if t0 == XOP_MEM then
                        t1 = mem64[p4 + XO_SZHINT]
                        if t1 ~= 0 then
                            if t1 ~= r0 then
                                goto .unsup
                            end
                        end
                        a0 = p1
                        a1 = p4
                        a2 = p2
                        a3 = p0
                        a3 += XEC_MEM
                        invoke resolve_mem
                        if r0 == 0 then
                            goto .fail
                        end
                    else
                        if t0 ~= XOP_REG then
                            goto .unsup
                        end
                        a0 = mem64[p4 + XO_RCLS]
                        invoke reg_size
                        t1 = mem64[stack + frame.v0]
                        if r0 ~= t1 then
                            goto .unsup
                        end
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    movi @t0, 0x100 | (2 << 12)
                    t1 = mem64[stack + frame.v0]
                    if t1 == 8 then
                        t0 |= 0x200000
                    end
                    t1 = mem64[p3 + XO_RNUM]
                    t1 <<= 24
                    t0 |= t1
                    mem64[p0 + XEC_ES + ES_REX] = t0
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = 0xf3
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    t0 = mem64[stack + frame.v1]
                    t0 <<= 16
                    mem64[p0 + XEC_ES + ES_MODRM] = t0
                    t0 = mem64[p4 + XO_KIND]
                    if t0 == XOP_MEM then
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p0
                        a1 += XEC_MEM
                        invoke es_apply_rm_mem
                    else
                        a0 = p0
                        a0 += XEC_ES
                        a1 = mem64[p4 + XO_RCLS]
                        a2 = mem64[p4 + XO_RNUM]
                        invoke es_apply_rm_reg
                    end
                    goto .build
                end
                a2 = mem64[stack + frame.v0]
                a2 += 16
                mem64[stack + frame.v0] = a2
                a1 = mem64[a2]
            end

            // adcx (66) & adox (F3)
            t0 = 0x66
            mem64[stack + frame.v1] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_adcx
            invoke sys.streq
            if r0 ~= 0 then
                goto .adx_go
            end
            t0 = 0xf3
            mem64[stack + frame.v1] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_adox
            invoke sys.streq
            if r0 == 0 then
                goto .chk_invpcid
            end
        .adx_go:
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke is_gp
            if r0 == 0 then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 ~= 4 then
                if r0 ~= 8 then
                    goto .unsup
                end
                if p2 ~= 64 then
                    goto .unsup
                end
            end
            mem64[stack + frame.v0] = r0
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_MEM then
                t1 = mem64[p4 + XO_SZHINT]
                if t1 ~= 0 then
                    if t1 ~= r0 then
                        goto .unsup
                    end
                end
                a0 = p1
                a1 = p4
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
            else
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                a0 = mem64[p4 + XO_RCLS]
                invoke reg_size
                t1 = mem64[stack + frame.v0]
                if r0 ~= t1 then
                    goto .unsup
                end
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            t0 = mem64[p0 + XEC_ES + ES_PFX]
            t1 = mem64[stack + frame.v1]
            t1 <<= 8
            t0 |= t1
            mem64[p0 + XEC_ES + ES_PFX] = t0
            t1 = mem64[stack + frame.v0]
            if t1 == 8 then
                a0 = p0
                a0 += XEC_ES
                a1 = 8
                a2 = 0
                invoke es_apply_osize
            end
            t0 = 3
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            movi @t0, 0x00f6380f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_reg_fld
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_MEM then
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
            else
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p4 + XO_RCLS]
                a2 = mem64[p4 + XO_RNUM]
                invoke es_apply_rm_reg
            end
            goto .build

        .chk_invpcid:
            // invept(80), invvpid(81), invpcid(82)
            t0 = 0x80
            mem64[stack + frame.v1] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_invept
            invoke sys.streq
            if r0 ~= 0 then
                goto .ip_go
            end
            t0 = 0x81
            mem64[stack + frame.v1] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_invvpid
            invoke sys.streq
            if r0 ~= 0 then
                goto .ip_go
            end
            t0 = 0x82
            mem64[stack + frame.v1] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_invpcid
            invoke sys.streq
            if r0 == 0 then
                goto .chk_vmrw
            end
        .ip_go:
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            t0 = mem64[p4 + XO_KIND]
            if t0 ~= XOP_MEM then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if p2 == 64 then
                if r0 ~= 8 then
                    goto .unsup
                end
            else
                if r0 ~= 4 then
                    goto .unsup
                end
            end
            a0 = p4
            a1 = 16
            invoke check_mem_sz
            if r0 == 0 then
                goto .unsup
            end
            a0 = p1
            a1 = p4
            a2 = p2
            a3 = p0
            a3 += XEC_MEM
            invoke resolve_mem
            if r0 == 0 then
                goto .fail
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            t0 = mem64[p0 + XEC_ES + ES_PFX]
            t1 = 0x6600
            t0 |= t1
            mem64[p0 + XEC_ES + ES_PFX] = t0
            t0 = 3
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0x380f
            t1 = mem64[stack + frame.v1]
            t1 <<= 16
            t0 |= t1
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_reg_fld
            a0 = p0
            a0 += XEC_ES
            a1 = p0
            a1 += XEC_MEM
            invoke es_apply_rm_mem
            goto .build

        .chk_vmrw:
            // vmread r/m, r (0F 78) & vmwrite r, r/m (0F 79)
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_vmread
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0x78
                mem64[stack + frame.v1] = t0
                mem64[stack + frame.v2] = p4 // reg_op
                mem64[stack + frame.v3] = p3 // rm_op
                goto .vmrw_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_vmwrite
            invoke sys.streq
            if r0 == 0 then
                goto .chk_dir_enq
            end
            t0 = 0x79
            mem64[stack + frame.v1] = t0
            mem64[stack + frame.v2] = p3 // reg_op
            mem64[stack + frame.v3] = p4 // rm_op
        .vmrw_go:
            a2 = mem64[stack + frame.v2]
            t0 = mem64[a2 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[a2 + XO_RCLS]
            invoke reg_size
            t1 = 4
            if p2 == 64 then
                t1 = 8
            end
            if r0 ~= t1 then
                goto .unsup
            end
            mem64[stack + frame.v0] = t1
            a3 = mem64[stack + frame.v3]
            t0 = mem64[a3 + XO_KIND]
            if t0 == XOP_MEM then
                a0 = a3
                a1 = t1
                invoke check_mem_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = mem64[stack + frame.v3]
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
            else
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                a0 = mem64[a3 + XO_RCLS]
                invoke reg_size
                t1 = mem64[stack + frame.v0]
                if r0 ~= t1 then
                    goto .unsup
                end
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = mem64[stack + frame.v1]
            t0 <<= 8
            t0 |= 0x0f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a3 = mem64[stack + frame.v2]
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[a3 + XO_RCLS]
            a2 = mem64[a3 + XO_RNUM]
            invoke es_apply_reg_fld
            a3 = mem64[stack + frame.v3]
            t0 = mem64[a3 + XO_KIND]
            if t0 == XOP_MEM then
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
            else
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[a3 + XO_RCLS]
                a2 = mem64[a3 + XO_RNUM]
                invoke es_apply_rm_reg
            end
            goto .build

        .chk_dir_enq:
            // movdir64b(66), enqcmd(F2), enqcmds(F3)
            t0 = 0x66
            mem64[stack + frame.v1] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_movdir64b
            invoke sys.streq
            if r0 ~= 0 then
                goto .de_go
            end
            t0 = 0xf2
            mem64[stack + frame.v1] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_enqcmd
            invoke sys.streq
            if r0 ~= 0 then
                goto .de_go
            end
            t0 = 0xf3
            mem64[stack + frame.v1] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_enqcmds
            invoke sys.streq
            if r0 == 0 then
                goto .chk_wrss_diri
            end
        .de_go:
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            t0 = mem64[p4 + XO_KIND]
            if t0 ~= XOP_MEM then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            mem64[stack + frame.v0] = r0
            if p2 == 64 then
                if r0 ~= 4 then
                    if r0 ~= 8 then
                        goto .unsup
                    end
                end
            else
                if r0 ~= 4 then
                    goto .unsup
                end
            end
            a0 = p4
            a1 = 64
            invoke check_mem_sz
            if r0 == 0 then
                goto .unsup
            end
            a0 = p1
            a1 = p4
            a2 = p2
            a3 = p0
            a3 += XEC_MEM
            invoke resolve_mem
            if r0 == 0 then
                goto .fail
            end
            t0 = mem64[p0 + XEC_MEM + EM_ASZ]
            t1 = mem64[stack + frame.v0]
            t1 <<= 3
            if t0 ~= t1 then
                goto .unsup
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            t0 = mem64[p0 + XEC_ES + ES_PFX]
            t1 = mem64[stack + frame.v1]
            t1 <<= 8
            t0 |= t1
            if p2 == 64 then
                t1 = mem64[stack + frame.v0]
                if t1 == 4 then
                    t0 |= 0x10
                end
            end
            mem64[p0 + XEC_ES + ES_PFX] = t0
            t0 = 3
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            movi @t0, 0x00f8380f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_reg_fld
            a0 = p0
            a0 += XEC_ES
            a1 = p0
            a1 += XEC_MEM
            invoke es_apply_rm_mem
            goto .build

        .chk_wrss_diri:
            addr.near @a2, _wrss_tbl
            mem64[stack + frame.v0] = a2
            a1 = mem64[a2]
            while a1 ~= 0 do
                a0 = mem64[p0 + XEC_MNEM]
                invoke sys.streq
                if r0 ~= 0 then
                    a2 = mem64[stack + frame.v0]
                    t0 = mem64[a2 + 8]
                    mem64[stack + frame.v1] = t0
                    t0 = mem64[p3 + XO_KIND]
                    if t0 ~= XOP_MEM then
                        goto .unsup
                    end
                    t0 = mem64[p4 + XO_KIND]
                    if t0 ~= XOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[p4 + XO_RCLS]
                    invoke is_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[p4 + XO_RCLS]
                    invoke reg_size
                    mem64[stack + frame.v0] = r0
                    t0 = mem64[stack + frame.v1]
                    t0 >>= 16
                    t0 &= 15
                    if t0 ~= 0 then
                        if r0 ~= t0 then
                            goto .unsup
                        end
                    else
                        if r0 ~= 4 then
                            if r0 ~= 8 then
                                goto .unsup
                            end
                        end
                    end
                    if r0 == 8 then
                        if p2 ~= 64 then
                            goto .unsup
                        end
                    end
                    a1 = r0
                    a0 = p3
                    invoke check_mem_sz
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = p1
                    a1 = p3
                    a2 = p2
                    a3 = p0
                    a3 += XEC_MEM
                    invoke resolve_mem
                    if r0 == 0 then
                        goto .fail
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    t1 = mem64[stack + frame.v1]
                    t1 >>= 8
                    t1 &= 0xff
                    if t1 ~= 0 then
                        t0 = mem64[p0 + XEC_ES + ES_PFX]
                        t1 <<= 8
                        t0 |= t1
                        mem64[p0 + XEC_ES + ES_PFX] = t0
                    end
                    t1 = mem64[stack + frame.v0]
                    if t1 == 8 then
                        a0 = p0
                        a0 += XEC_ES
                        a1 = 8
                        a2 = 0
                        invoke es_apply_osize
                    end
                    t0 = 3
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = 0x380f
                    t1 = mem64[stack + frame.v1]
                    t1 &= 0xff
                    t1 <<= 16
                    t0 |= t1
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p4 + XO_RCLS]
                    a2 = mem64[p4 + XO_RNUM]
                    invoke es_apply_reg_fld
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p0
                    a1 += XEC_MEM
                    invoke es_apply_rm_mem
                    goto .build
                end
                a2 = mem64[stack + frame.v0]
                a2 += 16
                mem64[stack + frame.v0] = a2
                a1 = mem64[a2]
            end

            // invlpga ax/eax/rax, ecx
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_invlpga
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[p3 + XO_KIND]
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                t0 = mem64[p4 + XO_KIND]
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                t0 = mem64[p3 + XO_RNUM]
                if t0 ~= 0 then
                    goto .unsup
                end
                t0 = mem64[p4 + XO_RCLS]
                if t0 ~= XR_GP32 then
                    goto .unsup
                end
                t0 = mem64[p4 + XO_RNUM]
                if t0 ~= 1 then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                if r0 <s 2 then
                    goto .unsup
                end
                r0 <<= 3
                if p2 == 64 then
                    if r0 == 16 then
                        goto .unsup
                    end
                else
                    if r0 == 64 then
                        goto .unsup
                    end
                end
                mem64[stack + frame.v0] = r0
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t0 = mem64[stack + frame.v0]
                if t0 ~= p2 then
                    t1 = mem64[p0 + XEC_ES + ES_PFX]
                    t1 |= 0x10
                    mem64[p0 + XEC_ES + ES_PFX] = t1
                end
                t0 = 3
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                movi @t0, 0x00df010f
                mem64[p0 + XEC_ES + ES_OP0] = t0
                goto .build
            end

            // ud0 (0F FF) & ud1 (0F B9)
            t0 = 0xff
            mem64[stack + frame.v1] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_ud0
            invoke sys.streq
            if r0 ~= 0 then
                goto .ud01_go
            end
            t0 = 0xb9
            mem64[stack + frame.v1] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_ud1
            invoke sys.streq
            if r0 == 0 then
                goto .chk_leg2
            end
        .ud01_go:
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke is_gp
            if r0 == 0 then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 <s 2 then
                goto .unsup
            end
            mem64[stack + frame.v0] = r0
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_MEM then
                a1 = r0
                a0 = p4
                invoke check_mem_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = p4
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
            else
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                a0 = mem64[p4 + XO_RCLS]
                invoke reg_size
                t1 = mem64[stack + frame.v0]
                if r0 ~= t1 then
                    goto .unsup
                end
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = mem64[stack + frame.v1]
            t0 <<= 8
            t0 |= 0x0f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_reg_fld
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_MEM then
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
            else
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p4 + XO_RCLS]
                a2 = mem64[p4 + XO_RNUM]
                invoke es_apply_rm_reg
            end
            goto .build

        .chk_leg2:
            // bound r16/32, m (62 /r, 16/32-bit only)
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_bound
            invoke sys.streq
            if r0 ~= 0 then
                if p2 == 64 then
                    goto .unsup
                end
                t0 = mem64[p3 + XO_KIND]
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                t0 = mem64[p4 + XO_KIND]
                if t0 ~= XOP_MEM then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                if r0 ~= 2 then
                    if r0 ~= 4 then
                        goto .unsup
                    end
                end
                mem64[stack + frame.v0] = r0
                a1 = r0
                a0 = p4
                a1 <<= 1
                invoke check_mem_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = p4
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v0]
                a2 = 0
                invoke es_apply_osize
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = 0x62
                mem64[p0 + XEC_ES + ES_OP0] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_reg_fld
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
                goto .build
            end

            // arpl r/m16, r16 (63 /r, 16/32-bit only)
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_arpl
            invoke sys.streq
            if r0 ~= 0 then
                if p2 == 64 then
                    goto .unsup
                end
                t0 = mem64[p4 + XO_KIND]
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                a0 = mem64[p4 + XO_RCLS]
                invoke reg_size
                if r0 ~= 2 then
                    goto .unsup
                end
                t0 = mem64[p3 + XO_KIND]
                if t0 == XOP_MEM then
                    a0 = p3
                    a1 = 2
                    invoke check_mem_sz
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = p1
                    a1 = p3
                    a2 = p2
                    a3 = p0
                    a3 += XEC_MEM
                    invoke resolve_mem
                    if r0 == 0 then
                        goto .fail
                    end
                else
                    if t0 ~= XOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[p3 + XO_RCLS]
                    invoke reg_size
                    if r0 ~= 2 then
                        goto .unsup
                    end
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = 0x63
                mem64[p0 + XEC_ES + ES_OP0] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p4 + XO_RCLS]
                a2 = mem64[p4 + XO_RNUM]
                invoke es_apply_reg_fld
                t0 = mem64[p3 + XO_KIND]
                if t0 == XOP_MEM then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p0
                    a1 += XEC_MEM
                    invoke es_apply_rm_mem
                else
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p3 + XO_RCLS]
                    a2 = mem64[p3 + XO_RNUM]
                    invoke es_apply_rm_reg
                end
                goto .build
            end

            // lds/les/lss/lfs/lgs
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_lds
            invoke sys.streq
            if r0 ~= 0 then
                if p2 == 64 then
                    goto .unsup
                end
                t0 = 0xc5
                goto .lseg_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_les
            invoke sys.streq
            if r0 ~= 0 then
                if p2 == 64 then
                    goto .unsup
                end
                t0 = 0xc4
                goto .lseg_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_lss
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0x1b2
                goto .lseg_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_lfs
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0x1b4
                goto .lseg_go
            end
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_lgs
            invoke sys.streq
            if r0 == 0 then
                r0 = XRES_NEXT
                goto .ret
            end
            t0 = 0x1b5
        .lseg_go:
            mem64[stack + frame.v1] = t0
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            t0 = mem64[p4 + XO_KIND]
            if t0 ~= XOP_MEM then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke is_gp
            if r0 == 0 then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 <s 2 then
                goto .unsup
            end
            mem64[stack + frame.v0] = r0
            a0 = p1
            a1 = p4
            a2 = p2
            a3 = p0
            a3 += XEC_MEM
            invoke resolve_mem
            if r0 == 0 then
                goto .fail
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = mem64[stack + frame.v1]
            t1 = t0
            t1 &= 0x100
            if t1 ~= 0 then
                t1 = 2
                mem64[p0 + XEC_ES + ES_OPLEN] = t1
                t0 &= 0xff
                t0 <<= 8
                t0 |= 0x0f
                mem64[p0 + XEC_ES + ES_OP0] = t0
            else
                t1 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t1
                mem64[p0 + XEC_ES + ES_OP0] = t0
            end
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_reg_fld
            a0 = p0
            a0 += XEC_ES
            a1 = p0
            a1 += XEC_MEM
            invoke es_apply_rm_mem
            goto .build

        .fail:
            r0 = XRES_FAIL
            goto .ret
        .unsup:
            r0 = XRES_UNSUP
            goto .ret
        .build:
            r0 = XRES_BUILD
        .ret:
        end
        ret
    end

align 4
// ---- Category 8: IN/OUT, LAR/LSL, 2-op IMUL, BT*, POPCNT/LZCNT/TZCNT, CRC32, AVX-512 KMOV/EVEX MOV ----
// enc_io_imul_bt_avx512(arg0=XEncCtx*) -> ret0=XRES_*
enc_io_imul_bt_avx512:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v0: u64, v1: u64, v2: u64, v3: u64), align 16
            p0 = a0
            p1 = mem64[p0 + XEC_INSN]
            p2 = mem64[p0 + XEC_MBITS]
            p3 = p1
            p3 += XI_OPS                // o0
            p4 = p3
            p4 += XO_SIZE               // o1

            // in al/ax/eax, imm8|dx
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_in
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[p3 + XO_KIND]
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                t0 = mem64[p3 + XO_RNUM]
                if t0 ~= 0 then
                    goto .unsup
                end
                t0 = mem64[p3 + XO_RCLS]
                if t0 == XR_GP8H then
                    goto .unsup
                end
                a0 = t0
                invoke reg_size
                if r0 ~= 1 then
                    if r0 ~= 2 then
                        if r0 ~= 4 then
                            goto .unsup
                        end
                    end
                end
                mem64[stack + frame.v0] = r0
                t0 = mem64[p4 + XO_KIND]
                if t0 == XOP_IMM then
                    a0 = mem64[p4 + XO_BASE_CLS]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .fail
                    end
                    mem64[stack + frame.v1] = r0
                    a0 := r0
                    a3 = 1
                    a4 = 1
                    invoke imm_fits_sz
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    t1 = mem64[stack + frame.v0]
                    if t1 ~= 1 then
                        a0 = p0
                        a0 += XEC_ES
                        a1 = t1
                        a2 = 0
                        invoke es_apply_osize
                    end
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t1 = mem64[stack + frame.v0]
                    a2 = 0xe5
                    if t1 == 1 then
                        a2 = 0xe4
                    end
                    mem64[p0 + XEC_ES + ES_OP0] = a2
                    mem64[p0 + XEC_ES + ES_IBYTES] = t0
                    t0 = mem64[stack + frame.v1]
                    mem64[p0 + XEC_ES + ES_IVAL] = t0
                    goto .build
                end
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                t0 = mem64[p4 + XO_RCLS]
                if t0 ~= XR_GP16 then
                    goto .unsup
                end
                t0 = mem64[p4 + XO_RNUM]
                if t0 ~= 2 then
                    goto .unsup
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t1 = mem64[stack + frame.v0]
                if t1 ~= 1 then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = t1
                    a2 = 0
                    invoke es_apply_osize
                end
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t1 = mem64[stack + frame.v0]
                a2 = 0xed
                if t1 == 1 then
                    a2 = 0xec
                end
                mem64[p0 + XEC_ES + ES_OP0] = a2
                goto .build
            end

            // out imm8|dx, al/ax/eax
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_out
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[p4 + XO_KIND]
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                t0 = mem64[p4 + XO_RNUM]
                if t0 ~= 0 then
                    goto .unsup
                end
                t0 = mem64[p4 + XO_RCLS]
                if t0 == XR_GP8H then
                    goto .unsup
                end
                a0 = t0
                invoke reg_size
                if r0 ~= 1 then
                    if r0 ~= 2 then
                        if r0 ~= 4 then
                            goto .unsup
                        end
                    end
                end
                mem64[stack + frame.v0] = r0
                t0 = mem64[p3 + XO_KIND]
                if t0 == XOP_IMM then
                    a0 = mem64[p3 + XO_BASE_CLS]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .fail
                    end
                    mem64[stack + frame.v1] = r0
                    a0 := r0
                    a3 = 1
                    a4 = 1
                    invoke imm_fits_sz
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    t1 = mem64[stack + frame.v0]
                    if t1 ~= 1 then
                        a0 = p0
                        a0 += XEC_ES
                        a1 = t1
                        a2 = 0
                        invoke es_apply_osize
                    end
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t1 = mem64[stack + frame.v0]
                    a2 = 0xe7
                    if t1 == 1 then
                        a2 = 0xe6
                    end
                    mem64[p0 + XEC_ES + ES_OP0] = a2
                    mem64[p0 + XEC_ES + ES_IBYTES] = t0
                    t0 = mem64[stack + frame.v1]
                    mem64[p0 + XEC_ES + ES_IVAL] = t0
                    goto .build
                end
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                t0 = mem64[p3 + XO_RCLS]
                if t0 ~= XR_GP16 then
                    goto .unsup
                end
                t0 = mem64[p3 + XO_RNUM]
                if t0 ~= 2 then
                    goto .unsup
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t1 = mem64[stack + frame.v0]
                if t1 ~= 1 then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = t1
                    a2 = 0
                    invoke es_apply_osize
                end
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t1 = mem64[stack + frame.v0]
                a2 = 0xef
                if t1 == 1 then
                    a2 = 0xee
                end
                mem64[p0 + XEC_ES + ES_OP0] = a2
                goto .build
            end

            // lar / lsl (0F 02 / 0F 03)
            t0 = 0x02
            mem64[stack + frame.v0] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_lar
            invoke sys.streq
            if r0 ~= 0 then
                goto .do_lar_lsl
            end
            t0 = 0x03
            mem64[stack + frame.v0] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_lsl
            invoke sys.streq
            if r0 == 0 then
                goto .chk_imul2
            end
        .do_lar_lsl:
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 <s 2 then
                goto .unsup
            end
            if r0 >s 8 then
                goto .unsup
            end
            mem64[stack + frame.v1] = r0
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v1]
            a2 = 0
            invoke es_apply_osize
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = mem64[stack + frame.v0]
            t0 <<= 8
            t0 |= 0x0f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_reg_fld
            t0 = mem64[p4 + XO_KIND]
            if t0 == XOP_REG then
                a0 = mem64[p4 + XO_RCLS]
                invoke reg_size
                if r0 <s 2 then
                    goto .unsup
                end
                if r0 >s 8 then
                    goto .unsup
                end
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p4 + XO_RCLS]
                a2 = mem64[p4 + XO_RNUM]
                invoke es_apply_rm_reg
                goto .build
            end
            if t0 ~= XOP_MEM then
                goto .unsup
            end
            a0 = p4
            a1 = 2
            invoke check_mem_sz
            if r0 == 0 then
                goto .unsup
            end
            a0 = p1
            a1 = p4
            a2 = p2
            a3 = p0
            a3 += XEC_MEM
            invoke resolve_mem
            if r0 == 0 then
                goto .fail
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p0
            a1 += XEC_MEM
            invoke es_apply_rm_mem
            goto .build

        .chk_imul2:
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_imul
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[p3 + XO_KIND]
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                if r0 <s 2 then
                    goto .unsup
                end
                if r0 >s 8 then
                    goto .unsup
                end
                mem64[stack + frame.v0] = r0
                t0 = mem64[p4 + XO_KIND]
                if t0 == XOP_IMM then
                    a0 = mem64[p4 + XO_BASE_CLS]
                    invoke expr.eval
                    if a3 == 0 then
                        goto .fail
                    end
                    mem64[stack + frame.v1] = r0
                    mem64[stack + frame.v2] = a2
                    a0 := r0
                    t1 = mem64[stack + frame.v0]
                    a3 = t1
                    a4 = 0
                    if t1 == 8 then
                        a3 = 4
                        a4 = 2
                    end
                    invoke imm_fits_sz
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[stack + frame.v1]
                    a1 = mem64[stack + frame.v2]
                    a2 = mem64[stack + frame.v0]
                    invoke imm_fits_s8_for_sz
                    mem64[stack + frame.v3] = r0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[stack + frame.v0]
                    a2 = 0
                    invoke es_apply_osize
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t1 = mem64[stack + frame.v3]
                    if t1 ~= 0 then
                        t0 = 0x6b
                        mem64[p0 + XEC_ES + ES_OP0] = t0
                        t0 = 1
                        mem64[p0 + XEC_ES + ES_IBYTES] = t0
                    else
                        t0 = 0x69
                        mem64[p0 + XEC_ES + ES_OP0] = t0
                        t0 = mem64[stack + frame.v0]
                        if t0 == 8 then
                            t0 = 4
                        end
                        mem64[p0 + XEC_ES + ES_IBYTES] = t0
                    end
                    t0 = mem64[stack + frame.v1]
                    mem64[p0 + XEC_ES + ES_IVAL] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p3 + XO_RCLS]
                    a2 = mem64[p3 + XO_RNUM]
                    invoke es_apply_reg_fld
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p3 + XO_RCLS]
                    a2 = mem64[p3 + XO_RNUM]
                    invoke es_apply_rm_reg
                    goto .build
                end
                if t0 == XOP_MEM then
                    t1 = mem64[p4 + XO_SZHINT]
                    if t1 ~= 0 then
                        if t1 ~= r0 then
                            goto .unsup
                        end
                    end
                    a0 = p1
                    a1 = p4
                    a2 = p2
                    a3 = p0
                    a3 += XEC_MEM
                    invoke resolve_mem
                    if r0 == 0 then
                        goto .fail
                    end
                else
                    if t0 ~= XOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[p4 + XO_RCLS]
                    invoke reg_size
                    t1 = mem64[stack + frame.v0]
                    if r0 ~= t1 then
                        goto .unsup
                    end
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v0]
                a2 = 0
                invoke es_apply_osize
                t0 = 2
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = 0xaf0f
                mem64[p0 + XEC_ES + ES_OP0] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_reg_fld
                t0 = mem64[p4 + XO_KIND]
                if t0 == XOP_MEM then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p0
                    a1 += XEC_MEM
                    invoke es_apply_rm_mem
                else
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p4 + XO_RCLS]
                    a2 = mem64[p4 + XO_RNUM]
                    invoke es_apply_rm_reg
                end
                goto .build
            end

            // bt/bts/btr/btc
            addr.near @a2, _bt_tbl
            mem64[stack + frame.v0] = a2
            a1 = mem64[a2]
            while a1 ~= 0 do
                a0 = mem64[p0 + XEC_MNEM]
                invoke sys.streq
                if r0 ~= 0 then
                    a2 = mem64[stack + frame.v0]
                    t0 = mem64[a2 + 8]
                    mem64[stack + frame.v0] = t0 // idx 0..3
                    t0 = mem64[p3 + XO_KIND]
                    t1 = mem64[p4 + XO_KIND]
                    if t1 == XOP_IMM then
                        if t0 == XOP_MEM then
                            t1 = mem64[p3 + XO_SZHINT]
                            if t1 == 0 then
                                goto .err_ambig
                            end
                            if t1 <s 2 then
                                goto .unsup
                            end
                            mem64[stack + frame.v1] = t1
                            a0 = t1
                            invoke is_gp_sz
                            if r0 == 0 then
                                goto .unsup
                            end
                            a0 = p1
                            a1 = p3
                            a2 = p2
                            a3 = p0
                            a3 += XEC_MEM
                            invoke resolve_mem
                            if r0 == 0 then
                                goto .fail
                            end
                            t0 = mem64[stack + frame.v0]
                            if t0 ~= 0 then
                                t1 = 1
                                mem64[p0 + XEC_LOCK_OK] = t1
                            end
                        else
                            if t0 ~= XOP_REG then
                                goto .unsup
                            end
                            a0 = mem64[p3 + XO_RCLS]
                            invoke reg_size
                            if r0 <s 2 then
                                goto .unsup
                            end
                            if r0 >s 8 then
                                goto .unsup
                            end
                            mem64[stack + frame.v1] = r0
                        end
                        a0 = mem64[p4 + XO_BASE_CLS]
                        invoke expr.eval
                        if a3 == 0 then
                            goto .fail
                        end
                        mem64[stack + frame.v2] = r0
                        a0 := r0
                        a3 = 1
                        a4 = 1
                        invoke imm_fits_sz
                        if r0 == 0 then
                            goto .unsup
                        end
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p1
                        a2 = p2
                        invoke es_init
                        a0 = p0
                        a0 += XEC_ES
                        a1 = mem64[stack + frame.v1]
                        a2 = 0
                        invoke es_apply_osize
                        t0 = 2
                        mem64[p0 + XEC_ES + ES_OPLEN] = t0
                        t0 = 0xba0f
                        mem64[p0 + XEC_ES + ES_OP0] = t0
                        t0 = mem64[stack + frame.v0]
                        t0 += 4
                        t0 <<= 16
                        mem64[p0 + XEC_ES + ES_MODRM] = t0
                        t0 = 1
                        mem64[p0 + XEC_ES + ES_IBYTES] = t0
                        t0 = mem64[stack + frame.v2]
                        mem64[p0 + XEC_ES + ES_IVAL] = t0
                        t0 = mem64[p3 + XO_KIND]
                        if t0 == XOP_MEM then
                            a0 = p0
                            a0 += XEC_ES
                            a1 = p0
                            a1 += XEC_MEM
                            invoke es_apply_rm_mem
                        else
                            a0 = p0
                            a0 += XEC_ES
                            a1 = mem64[p3 + XO_RCLS]
                            a2 = mem64[p3 + XO_RNUM]
                            invoke es_apply_rm_reg
                        end
                        goto .build
                    end
                    if t1 ~= XOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[p4 + XO_RCLS]
                    invoke reg_size
                    if r0 <s 2 then
                        goto .unsup
                    end
                    if r0 >s 8 then
                        goto .unsup
                    end
                    mem64[stack + frame.v1] = r0
                    t0 = mem64[p3 + XO_KIND]
                    if t0 == XOP_MEM then
                        t1 = mem64[p3 + XO_SZHINT]
                        if t1 ~= 0 then
                            if t1 ~= r0 then
                                goto .unsup
                            end
                        end
                        a0 = p1
                        a1 = p3
                        a2 = p2
                        a3 = p0
                        a3 += XEC_MEM
                        invoke resolve_mem
                        if r0 == 0 then
                            goto .fail
                        end
                        t0 = mem64[stack + frame.v0]
                        if t0 ~= 0 then
                            t1 = 1
                            mem64[p0 + XEC_LOCK_OK] = t1
                        end
                    else
                        if t0 ~= XOP_REG then
                            goto .unsup
                        end
                        a0 = mem64[p3 + XO_RCLS]
                        invoke reg_size
                        t1 = mem64[stack + frame.v1]
                        if r0 ~= t1 then
                            goto .unsup
                        end
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[stack + frame.v1]
                    a2 = 0
                    invoke es_apply_osize
                    t0 = 2
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = mem64[stack + frame.v0]
                    t0 <<= 3
                    t0 += 0xa3
                    t0 <<= 8
                    t0 |= 0x0f
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p4 + XO_RCLS]
                    a2 = mem64[p4 + XO_RNUM]
                    invoke es_apply_reg_fld
                    t0 = mem64[p3 + XO_KIND]
                    if t0 == XOP_MEM then
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p0
                        a1 += XEC_MEM
                        invoke es_apply_rm_mem
                    else
                        a0 = p0
                        a0 += XEC_ES
                        a1 = mem64[p3 + XO_RCLS]
                        a2 = mem64[p3 + XO_RNUM]
                        invoke es_apply_rm_reg
                    end
                    goto .build
                end
                a2 = mem64[stack + frame.v0]
                a2 += 16
                mem64[stack + frame.v0] = a2
                a1 = mem64[a2]
            end

            // popcnt/tzcnt/lzcnt
            addr.near @a2, _cnt_tbl
            mem64[stack + frame.v0] = a2
            a1 = mem64[a2]
            while a1 ~= 0 do
                a0 = mem64[p0 + XEC_MNEM]
                invoke sys.streq
                if r0 ~= 0 then
                    a2 = mem64[stack + frame.v0]
                    t0 = mem64[a2 + 8]
                    mem64[stack + frame.v0] = t0
                    t0 = mem64[p3 + XO_KIND]
                    if t0 ~= XOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[p3 + XO_RCLS]
                    invoke reg_size
                    if r0 <s 2 then
                        goto .unsup
                    end
                    if r0 >s 8 then
                        goto .unsup
                    end
                    mem64[stack + frame.v1] = r0
                    t0 = mem64[p4 + XO_KIND]
                    if t0 == XOP_MEM then
                        t1 = mem64[p4 + XO_SZHINT]
                        if t1 ~= 0 then
                            if t1 ~= r0 then
                                goto .unsup
                            end
                        end
                        a0 = p1
                        a1 = p4
                        a2 = p2
                        a3 = p0
                        a3 += XEC_MEM
                        invoke resolve_mem
                        if r0 == 0 then
                            goto .fail
                        end
                    else
                        if t0 ~= XOP_REG then
                            goto .unsup
                        end
                        a0 = mem64[p4 + XO_RCLS]
                        invoke reg_size
                        t1 = mem64[stack + frame.v1]
                        if r0 ~= t1 then
                            goto .unsup
                        end
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    t0 = mem64[p0 + XEC_ES + ES_PFX]
                    t1 = 0xf300
                    t0 |= t1
                    mem64[p0 + XEC_ES + ES_PFX] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[stack + frame.v1]
                    a2 = 0
                    invoke es_apply_osize
                    t0 = 2
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = mem64[stack + frame.v0]
                    t0 <<= 8
                    t0 |= 0x0f
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p3 + XO_RCLS]
                    a2 = mem64[p3 + XO_RNUM]
                    invoke es_apply_reg_fld
                    t0 = mem64[p4 + XO_KIND]
                    if t0 == XOP_MEM then
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p0
                        a1 += XEC_MEM
                        invoke es_apply_rm_mem
                    else
                        a0 = p0
                        a0 += XEC_ES
                        a1 = mem64[p4 + XO_RCLS]
                        a2 = mem64[p4 + XO_RNUM]
                        invoke es_apply_rm_reg
                    end
                    goto .build
                end
                a2 = mem64[stack + frame.v0]
                a2 += 16
                mem64[stack + frame.v0] = a2
                a1 = mem64[a2]
            end

            // crc32
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_crc32
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[p3 + XO_KIND]
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                if r0 ~= 4 then
                    if r0 ~= 8 then
                        goto .unsup
                    end
                end
                mem64[stack + frame.v0] = r0 // dst_sz
                t0 = mem64[p4 + XO_KIND]
                if t0 == XOP_MEM then
                    t1 = mem64[p4 + XO_SZHINT]
                    if t1 == 0 then
                        goto .err_ambig
                    end
                else
                    if t0 ~= XOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[p4 + XO_RCLS]
                    invoke reg_size
                    t1 = r0
                end
                mem64[stack + frame.v1] = t1 // src_sz
                t0 = mem64[stack + frame.v0]
                if t0 == 4 then
                    if t1 ~= 1 then
                        if t1 ~= 2 then
                            if t1 ~= 4 then
                                goto .unsup
                            end
                        end
                    end
                else
                    if t1 ~= 1 then
                        if t1 ~= 8 then
                            goto .unsup
                        end
                    end
                end
                t0 = mem64[p4 + XO_KIND]
                if t0 == XOP_MEM then
                    a0 = p1
                    a1 = p4
                    a2 = p2
                    a3 = p0
                    a3 += XEC_MEM
                    invoke resolve_mem
                    if r0 == 0 then
                        goto .fail
                    end
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t0 = mem64[p0 + XEC_ES + ES_PFX]
                t1 = 0xf200
                t0 |= t1
                mem64[p0 + XEC_ES + ES_PFX] = t0
                t0 = mem64[stack + frame.v0]
                if t0 == 8 then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = 8
                    a2 = 0
                    invoke es_apply_osize
                else
                    t1 = mem64[stack + frame.v1]
                    if t1 == 2 then
                        a0 = p0
                        a0 += XEC_ES
                        a1 = 2
                        a2 = 0
                        invoke es_apply_osize
                    else
                        if t1 == 4 then
                            a0 = p0
                            a0 += XEC_ES
                            a1 = 4
                            a2 = 0
                            invoke es_apply_osize
                        end
                    end
                end
                t0 = 3
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                movi @t0, 0x00f1380f
                t1 = mem64[stack + frame.v1]
                if t1 == 1 then
                    movi @t0, 0x00f0380f
                end
                mem64[p0 + XEC_ES + ES_OP0] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_reg_fld
                t0 = mem64[p4 + XO_KIND]
                if t0 == XOP_MEM then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p0
                    a1 += XEC_MEM
                    invoke es_apply_rm_mem
                else
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p4 + XO_RCLS]
                    a2 = mem64[p4 + XO_RNUM]
                    invoke es_apply_rm_reg
                end
                goto .build
            end

            // AVX-512: kmovw / kmovq
            t0 = 0
            mem64[stack + frame.v0] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_kmovw
            invoke sys.streq
            if r0 ~= 0 then
                goto .do_kmov
            end
            t0 = 1
            mem64[stack + frame.v0] = t0
            a0 = mem64[p0 + XEC_MNEM]
            addr.near @a1, _k_kmovq
            invoke sys.streq
            if r0 == 0 then
                goto .chk_evex_mov
            end
            if p2 ~= 64 then
                goto .unsup
            end
        .do_kmov:
            t0 = mem64[p3 + XO_KIND]
            t1 = mem64[p4 + XO_KIND]
            if t0 == XOP_MEM then
                if t1 ~= XOP_REG then
                    goto .unsup
                end
                a2 = mem64[p4 + XO_RCLS]
                if a2 ~= XR_K then
                    goto .unsup
                end
                a0 = p3
                a1 = 2
                a2 = mem64[stack + frame.v0]
                if a2 ~= 0 then
                    a1 = 8
                end
                invoke check_mem_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = p3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                movi @t0, 0x100 | (1 << 12)
                t1 = mem64[stack + frame.v0]
                if t1 ~= 0 then
                    t0 |= 0x200000
                end
                mem64[p0 + XEC_ES + ES_REX] = t0
                t0 = 1
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = 0x91
                mem64[p0 + XEC_ES + ES_OP0] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p4 + XO_RCLS]
                a2 = mem64[p4 + XO_RNUM]
                invoke es_apply_reg_fld
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
                goto .build
            end
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a2 = mem64[p3 + XO_RCLS]
            if a2 == XR_K then
                if t1 == XOP_MEM then
                    a0 = p4
                    a1 = 2
                    a2 = mem64[stack + frame.v0]
                    if a2 ~= 0 then
                        a1 = 8
                    end
                    invoke check_mem_sz
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = p1
                    a1 = p4
                    a2 = p2
                    a3 = p0
                    a3 += XEC_MEM
                    invoke resolve_mem
                    if r0 == 0 then
                        goto .fail
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    movi @t0, 0x100 | (1 << 12)
                    t1 = mem64[stack + frame.v0]
                    if t1 ~= 0 then
                        t0 |= 0x200000
                    end
                    mem64[p0 + XEC_ES + ES_REX] = t0
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = 0x90
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p3 + XO_RCLS]
                    a2 = mem64[p3 + XO_RNUM]
                    invoke es_apply_reg_fld
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p0
                    a1 += XEC_MEM
                    invoke es_apply_rm_mem
                    goto .build
                end
                if t1 ~= XOP_REG then
                    goto .unsup
                end
                a3 = mem64[p4 + XO_RCLS]
                if a3 == XR_K then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    movi @t0, 0x100 | (1 << 12)
                    t1 = mem64[stack + frame.v0]
                    if t1 ~= 0 then
                        t0 |= 0x200000
                    end
                    mem64[p0 + XEC_ES + ES_REX] = t0
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = 0x90
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                else
                    a4 = XR_GP32
                    t1 = mem64[stack + frame.v0]
                    if t1 ~= 0 then
                        a4 = XR_GP64
                    end
                    if a3 ~= a4 then
                        goto .unsup
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    movi @t0, 0x100 | (1 << 12)
                    t1 = mem64[stack + frame.v0]
                    if t1 ~= 0 then
                        t0 |= 0xc0000   // pp=3 (3<<18)
                        t0 |= 0x200000  // W=1
                    end
                    mem64[p0 + XEC_ES + ES_REX] = t0
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = 0x92
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                end
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_reg_fld
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p4 + XO_RCLS]
                a2 = mem64[p4 + XO_RNUM]
                invoke es_apply_rm_reg
                goto .build
            end
            // o0=gp32/64, o1=k
            if t1 ~= XOP_REG then
                goto .unsup
            end
            a3 = mem64[p4 + XO_RCLS]
            if a3 ~= XR_K then
                goto .unsup
            end
            a4 = XR_GP32
            t1 = mem64[stack + frame.v0]
            if t1 ~= 0 then
                a4 = XR_GP64
            end
            if a2 ~= a4 then
                goto .unsup
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            movi @t0, 0x100 | (1 << 12)
            t1 = mem64[stack + frame.v0]
            if t1 ~= 0 then
                t0 |= 0xc0000
                t0 |= 0x200000
            end
            mem64[p0 + XEC_ES + ES_REX] = t0
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0x93
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_reg_fld
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p4 + XO_RCLS]
            a2 = mem64[p4 + XO_RNUM]
            invoke es_apply_rm_reg
            goto .build

        .chk_evex_mov:
            if p2 ~= 64 then
                goto .unsup
            end
            addr.near @a2, _evex_mov_tbl
            mem64[stack + frame.v0] = a2
            a1 = mem64[a2]
            while a1 ~= 0 do
                a0 = mem64[p0 + XEC_MNEM]
                invoke sys.streq
                if r0 ~= 0 then
                    goto .emv_found
                end
                a2 = mem64[stack + frame.v0]
                a2 += 16
                mem64[stack + frame.v0] = a2
                a1 = mem64[a2]
            end
            goto .unsup

        .emv_found:
            a2 = mem64[stack + frame.v0]
            t0 = mem64[a2 + 8]
            mem64[stack + frame.v1] = t0 // packed spec
            t0 = mem64[p3 + XO_KIND]
            t1 = mem64[p4 + XO_KIND]
            if t0 == XOP_REG then
                a2 = mem64[p3 + XO_RCLS]
                if a2 ~= XR_ZMM then
                    goto .unsup
                end
                if t1 == XOP_REG then
                    a2 = mem64[p4 + XO_RCLS]
                    if a2 ~= XR_ZMM then
                        goto .unsup
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    movi @t0, 0x00201200
                    a2 = mem64[stack + frame.v1]
                    t1 = a2
                    t1 >>= 16
                    t1 &= 3
                    t1 <<= 18
                    t0 |= t1
                    t1 = a2
                    t1 >>= 20
                    t1 &= 1
                    t1 <<= 22
                    t0 |= t1
                    a3 = mem64[p3 + XO_RNUM]
                    a4 = mem64[p4 + XO_RNUM]
                    t1 = a3
                    t1 &= 8
                    if t1 ~= 0 then
                        t0 |= 4
                    end
                    t1 = a3
                    t1 &= 16
                    if t1 ~= 0 then
                        t0 |= 0x40
                    end
                    t1 = a4
                    t1 &= 8
                    if t1 ~= 0 then
                        t0 |= 1
                    end
                    t1 = a4
                    t1 &= 16
                    if t1 ~= 0 then
                        t0 |= 2
                    end
                    mem64[p0 + XEC_ES + ES_REX] = t0
                    t0 = 1
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    a2 &= 0xff
                    mem64[p0 + XEC_ES + ES_OP0] = a2
                    a3 &= 7
                    a4 &= 7
                    t0 = 0x301
                    a3 <<= 16
                    a4 <<= 24
                    t0 |= a3
                    t0 |= a4
                    mem64[p0 + XEC_ES + ES_MODRM] = t0
                    goto .build
                end
                if t1 ~= XOP_MEM then
                    goto .unsup
                end
                a2 = mem64[p4 + XO_SZHINT]
                if a2 ~= 0 then
                    if a2 ~= 64 then
                        goto .unsup
                    end
                end
                a0 = p1
                a1 = p4
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                t0 = 0
                mem64[stack + frame.v0] = t0 // is_store=0
            else
                if t0 ~= XOP_MEM then
                    goto .unsup
                end
                if t1 ~= XOP_REG then
                    goto .unsup
                end
                a2 = mem64[p4 + XO_RCLS]
                if a2 ~= XR_ZMM then
                    goto .unsup
                end
                a2 = mem64[p3 + XO_SZHINT]
                if a2 ~= 0 then
                    if a2 ~= 64 then
                        goto .unsup
                    end
                end
                a0 = p1
                a1 = p3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                t0 = 1
                mem64[stack + frame.v0] = t0 // is_store=1
            end

            // Adjust EVEX 512-bit disp8*64 on ctx.mem
            t0 = mem64[p0 + XEC_MEM + EM_RIPREL]
            if t0 == 0 then
                t0 = mem64[p0 + XEC_MEM + EM_ABS_ONLY]
                if t0 == 0 then
                    a3 = mem64[p0 + XEC_MEM + EM_PACK]
                    t0 = a3
                    t0 &= 3
                    if t0 ~= 0 then
                        a2 = mem64[p0 + XEC_MEM + EM_DISPU32]
                        a2 = sext32(a2)
                        t0 = a2
                        t0 &= 63
                        if t0 == 0 then
                            a2 >>>= 6
                            t1 = -128
                            if a2 >=s t1 then
                                if a2 <=s 127 then
                                    a3 &= -4
                                    a3 |= 1
                                    t1 = 0xf
                                    t1 <<= 28
                                    t1 = ~t1
                                    a3 &= t1
                                    a3 |= 0x10000000
                                    mem64[p0 + XEC_MEM + EM_PACK] = a3
                                    mem64[p0 + XEC_MEM + EM_DISPU32] = a2
                                    goto .emv_m_ok
                                end
                            end
                        end
                        a3 &= -4
                        a3 |= 2
                        t1 = 0xf
                        t1 <<= 28
                        t1 = ~t1
                        a3 &= t1
                        a3 |= 0x40000000
                        mem64[p0 + XEC_MEM + EM_PACK] = a3
                    end
                end
            end
        .emv_m_ok:
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            movi @t0, 0x00201200
            a2 = mem64[stack + frame.v1]
            t1 = a2
            t1 >>= 16
            t1 &= 3
            t1 <<= 18
            t0 |= t1
            t1 = a2
            t1 >>= 20
            t1 &= 1
            t1 <<= 22
            t0 |= t1
            a3 = p3
            t1 = mem64[stack + frame.v0]
            if t1 ~= 0 then
                a3 = p4
            end
            a4 = mem64[a3 + XO_RNUM]
            t1 = a4
            t1 &= 8
            if t1 ~= 0 then
                t0 |= 4
            end
            t1 = a4
            t1 &= 16
            if t1 ~= 0 then
                t0 |= 0x40
            end
            mem64[p0 + XEC_ES + ES_REX] = t0
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = a2
            t0 &= 0xff
            t1 = mem64[stack + frame.v0]
            if t1 ~= 0 then
                t0 = a2
                t0 >>= 8
                t0 &= 0xff
            end
            mem64[p0 + XEC_ES + ES_OP0] = t0
            a4 &= 7
            a4 <<= 16
            mem64[p0 + XEC_ES + ES_MODRM] = a4
            a0 = p0
            a0 += XEC_ES
            a1 = p0
            a1 += XEC_MEM
            invoke es_apply_rm_mem
            goto .build

        .err_ambig:
            a0 = mem64[p1 + XI_FILE]
            a1 = mem64[p3 + XO_LINE]
            addr.near @a2, _m_ambig
            invoke sys.diag_err
        .fail:
            r0 = XRES_FAIL
            goto .ret
        .unsup:
            r0 = XRES_NEXT
            goto .ret
        .build:
            r0 = XRES_BUILD
        .ret:
        end
        ret
    end

align 4
// ---- Category 9: 1-op System / Privileged / Extended GP ----
// enc_sys_1op(arg0=XEncCtx*) -> ret0=XRES_*
enc_sys_1op:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v0: u64, v1: u64), align 16
            p0 = a0
            p1 = mem64[p0 + XEC_INSN]
            p2 = mem64[p0 + XEC_MBITS]
            p3 = p1
            p3 += XI_OPS                // o0
            p4 = mem64[p0 + XEC_MNEM]   // mnem

            // cmpxchg8b / cmpxchg16b
            a0 = p4
            addr.near @a1, _k_cmpxchg8b
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                goto .cx8_go
            end
            a0 = p4
            addr.near @a1, _k_cmpxchg16b
            invoke sys.streq
            if r0 ~= 0 then
                if p2 ~= 64 then
                    goto .unsup
                end
                t0 = 1
                goto .cx8_go
            end

            // rdrand / rdseed
            a0 = p4
            addr.near @a1, _k_rdrand
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 6
                goto .rdr_go
            end
            a0 = p4
            addr.near @a1, _k_rdseed
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 7
                goto .rdr_go
            end

            // multi-byte nop r/m16/32/64 (0F 1F /0)
            a0 = p4
            addr.near @a1, _k_nop
            invoke sys.streq
            if r0 ~= 0 then
                goto .do_nop_rm
            end

            // aam / aad imm8
            a0 = p4
            addr.near @a1, _k_aam
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xd4
                goto .aa_imm_go
            end
            a0 = p4
            addr.near @a1, _k_aad
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0xd5
                goto .aa_imm_go
            end

            // smsw / lmsw
            a0 = p4
            addr.near @a1, _k_smsw
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 4
                goto .msw_go
            end
            a0 = p4
            addr.near @a1, _k_lmsw
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 6
                goto .msw_go
            end

            // clflush / clflushopt / clwb
            a0 = p4
            addr.near @a1, _k_clflush
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0
                t1 = 7
                goto .clf_go
            end
            a0 = p4
            addr.near @a1, _k_clflushopt
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0x66
                t1 = 7
                goto .clf_go
            end
            a0 = p4
            addr.near @a1, _k_clwb
            invoke sys.streq
            if r0 ~= 0 then
                t0 = 0x66
                t1 = 6
                goto .clf_go
            end

            // rdpid
            a0 = p4
            addr.near @a1, _k_rdpid
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[p3 + XO_KIND]
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                if p2 == 64 then
                    if r0 ~= 8 then
                        goto .unsup
                    end
                else
                    if r0 ~= 4 then
                        goto .unsup
                    end
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t0 = mem64[p0 + XEC_ES + ES_PFX]
                t1 = 0xf300
                t0 |= t1
                mem64[p0 + XEC_ES + ES_PFX] = t0
                t0 = 2
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = 0xc70f
                mem64[p0 + XEC_ES + ES_OP0] = t0
                movi @t0, 7 << 16
                mem64[p0 + XEC_ES + ES_MODRM] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_rm_reg
                goto .build
            end

            // xabort / hreset
            a0 = p4
            addr.near @a1, _k_xabort
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[p3 + XO_KIND]
                if t0 ~= XOP_IMM then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_BASE_CLS]
                invoke expr.eval
                if a3 == 0 then
                    goto .fail
                end
                mem64[stack + frame.v0] = r0
                a0 := r0
                a3 = 1
                a4 = 1
                invoke imm_fits_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t0 = 2
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = 0xf8c6
                mem64[p0 + XEC_ES + ES_OP0] = t0
                t0 = 1
                mem64[p0 + XEC_ES + ES_IBYTES] = t0
                t0 = mem64[stack + frame.v0]
                mem64[p0 + XEC_ES + ES_IVAL] = t0
                goto .build
            end
            a0 = p4
            addr.near @a1, _k_hreset
            invoke sys.streq
            if r0 ~= 0 then
                t0 = mem64[p3 + XO_KIND]
                if t0 ~= XOP_IMM then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_BASE_CLS]
                invoke expr.eval
                if a3 == 0 then
                    goto .fail
                end
                mem64[stack + frame.v0] = r0
                a0 := r0
                a3 = 1
                a4 = 1
                invoke imm_fits_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t0 = mem64[p0 + XEC_ES + ES_PFX]
                t1 = 0xf300
                t0 |= t1
                mem64[p0 + XEC_ES + ES_PFX] = t0
                t0 = 3
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                movi @t0, 0x00f03a0f
                mem64[p0 + XEC_ES + ES_OP0] = t0
                t0 = 0x301
                mem64[p0 + XEC_ES + ES_MODRM] = t0
                t0 = 1
                mem64[p0 + XEC_ES + ES_IBYTES] = t0
                t0 = mem64[stack + frame.v0]
                mem64[p0 + XEC_ES + ES_IVAL] = t0
                goto .build
            end

            // 1-op mem table: vmptrld..clrssbsy
            addr.near @a2, _sys_1m_tbl
            mem64[stack + frame.v0] = a2
            a1 = mem64[a2]
            while a1 ~= 0 do
                a0 = p4
                invoke sys.streq
                if r0 ~= 0 then
                    a2 = mem64[stack + frame.v0]
                    t0 = mem64[a2 + 8]
                    mem64[stack + frame.v1] = t0
                    t0 = mem64[p3 + XO_KIND]
                    if t0 ~= XOP_MEM then
                        goto .unsup
                    end
                    a0 = p3
                    a1 = 8
                    invoke check_mem_sz
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = p1
                    a1 = p3
                    a2 = p2
                    a3 = p0
                    a3 += XEC_MEM
                    invoke resolve_mem
                    if r0 == 0 then
                        goto .fail
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    t1 = mem64[stack + frame.v1]
                    t1 >>= 16
                    t1 &= 0xff
                    if t1 ~= 0 then
                        t0 = mem64[p0 + XEC_ES + ES_PFX]
                        t1 <<= 8
                        t0 |= t1
                        mem64[p0 + XEC_ES + ES_PFX] = t0
                    end
                    t0 = 2
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = mem64[stack + frame.v1]
                    t1 = t0
                    t1 &= 0xff
                    t1 <<= 8
                    t1 |= 0x0f
                    mem64[p0 + XEC_ES + ES_OP0] = t1
                    t0 >>= 8
                    t0 &= 7
                    t0 <<= 16
                    mem64[p0 + XEC_ES + ES_MODRM] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p0
                    a1 += XEC_MEM
                    invoke es_apply_rm_mem
                    goto .build
                end
                a2 = mem64[stack + frame.v0]
                a2 += 16
                mem64[stack + frame.v0] = a2
                a1 = mem64[a2]
            end

            // 1-op reg table: incsspd..senduipi
            addr.near @a2, _sys_1r_tbl
            mem64[stack + frame.v0] = a2
            a1 = mem64[a2]
            while a1 ~= 0 do
                a0 = p4
                invoke sys.streq
                if r0 ~= 0 then
                    a2 = mem64[stack + frame.v0]
                    t0 = mem64[a2 + 8]
                    mem64[stack + frame.v1] = t0
                    t0 = mem64[p3 + XO_KIND]
                    if t0 ~= XOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[p3 + XO_RCLS]
                    invoke is_gp
                    if r0 == 0 then
                        goto .unsup
                    end
                    a0 = mem64[p3 + XO_RCLS]
                    invoke reg_size
                    mem64[stack + frame.v0] = r0
                    t1 = mem64[stack + frame.v1]
                    t1 >>= 24
                    t1 &= 15
                    if t1 == 0 then
                        if r0 ~= 4 then
                            goto .unsup
                        end
                    else
                        if t1 == 1 then
                            if p2 ~= 64 then
                                goto .unsup
                            end
                            if r0 ~= 8 then
                                goto .unsup
                            end
                        else
                            if t1 == 2 then
                                if p2 == 64 then
                                    if r0 ~= 4 then
                                        if r0 ~= 8 then
                                            goto .unsup
                                        end
                                    end
                                else
                                    if r0 == 8 then
                                        goto .unsup
                                    end
                                    if r0 <s 2 then
                                        goto .unsup
                                    end
                                end
                            else
                                if p2 ~= 64 then
                                    goto .unsup
                                end
                                if r0 ~= 8 then
                                    goto .unsup
                                end
                            end
                        end
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    t0 = mem64[p0 + XEC_ES + ES_PFX]
                    a2 = mem64[stack + frame.v1]
                    t1 = a2
                    t1 >>= 16
                    t1 &= 0xff
                    t1 <<= 8
                    t0 |= t1
                    a3 = a2
                    a3 >>= 24
                    a3 &= 15
                    if a3 == 2 then
                        t1 = mem64[stack + frame.v0]
                        t1 <<= 3
                        if t1 ~= p2 then
                            t0 |= 0x10
                        end
                    end
                    mem64[p0 + XEC_ES + ES_PFX] = t0
                    if a3 == 1 then
                        a0 = p0
                        a0 += XEC_ES
                        a1 = 8
                        a2 = 0
                        invoke es_apply_osize
                    end
                    t0 = 2
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    a2 = mem64[stack + frame.v1]
                    t1 = a2
                    t1 &= 0xff
                    t1 <<= 8
                    t1 |= 0x0f
                    mem64[p0 + XEC_ES + ES_OP0] = t1
                    a2 >>= 8
                    a2 &= 7
                    a2 <<= 16
                    mem64[p0 + XEC_ES + ES_MODRM] = a2
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p3 + XO_RCLS]
                    a2 = mem64[p3 + XO_RNUM]
                    invoke es_apply_rm_reg
                    goto .build
                end
                a2 = mem64[stack + frame.v0]
                a2 += 16
                mem64[stack + frame.v0] = a2
                a1 = mem64[a2]
            end

            // SVM 1-op reg forms: vmrun/vmload/vmsave/skinit
            t0 = 0xd8
            mem64[stack + frame.v1] = t0
            a0 = p4
            addr.near @a1, _k_vmrun
            invoke sys.streq
            if r0 ~= 0 then
                goto .svm1_go
            end
            t0 = 0xda
            mem64[stack + frame.v1] = t0
            a0 = p4
            addr.near @a1, _k_vmload
            invoke sys.streq
            if r0 ~= 0 then
                goto .svm1_go
            end
            t0 = 0xdb
            mem64[stack + frame.v1] = t0
            a0 = p4
            addr.near @a1, _k_vmsave
            invoke sys.streq
            if r0 ~= 0 then
                goto .svm1_go
            end
            t0 = 0xde
            mem64[stack + frame.v1] = t0
            a0 = p4
            addr.near @a1, _k_skinit
            invoke sys.streq
            if r0 ~= 0 then
                goto .svm1_go
            end

            // Memory-only 0F 01 /r: sgdt..invlpg
            addr.near @a2, _sys_0f01_tbl
            mem64[stack + frame.v0] = a2
            a1 = mem64[a2]
            while a1 ~= 0 do
                a0 = p4
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[p3 + XO_KIND]
                    if t0 ~= XOP_MEM then
                        goto .unsup
                    end
                    a0 = p1
                    a1 = p3
                    a2 = p2
                    a3 = p0
                    a3 += XEC_MEM
                    invoke resolve_mem
                    if r0 == 0 then
                        goto .fail
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    t0 = 2
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = 0x010f
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    a2 = mem64[stack + frame.v0]
                    t0 = mem64[a2 + 8]
                    t0 <<= 16
                    mem64[p0 + XEC_ES + ES_MODRM] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p0
                    a1 += XEC_MEM
                    invoke es_apply_rm_mem
                    goto .build
                end
                a2 = mem64[stack + frame.v0]
                a2 += 16
                mem64[stack + frame.v0] = a2
                a1 = mem64[a2]
            end

            // 0F 00 /0..5: sldt..verw
            addr.near @a2, _sys_0f00_tbl
            mem64[stack + frame.v0] = a2
            a1 = mem64[a2]
            while a1 ~= 0 do
                a0 = p4
                invoke sys.streq
                if r0 ~= 0 then
                    a2 = mem64[stack + frame.v0]
                    t0 = mem64[a2 + 8]
                    mem64[stack + frame.v1] = t0
                    t0 = mem64[p3 + XO_KIND]
                    if t0 == XOP_MEM then
                        a0 = p3
                        a1 = 2
                        invoke check_mem_sz
                        if r0 == 0 then
                            goto .unsup
                        end
                        a0 = p1
                        a1 = p3
                        a2 = p2
                        a3 = p0
                        a3 += XEC_MEM
                        invoke resolve_mem
                        if r0 == 0 then
                            goto .fail
                        end
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p1
                        a2 = p2
                        invoke es_init
                        t0 = 2
                        mem64[p0 + XEC_ES + ES_OPLEN] = t0
                        t0 = 0x000f
                        mem64[p0 + XEC_ES + ES_OP0] = t0
                        t0 = mem64[stack + frame.v1]
                        t0 <<= 16
                        mem64[p0 + XEC_ES + ES_MODRM] = t0
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p0
                        a1 += XEC_MEM
                        invoke es_apply_rm_mem
                        goto .build
                    end
                    if t0 ~= XOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[p3 + XO_RCLS]
                    invoke reg_size
                    t1 = mem64[stack + frame.v1]
                    if t1 >=s 2 then
                        if r0 ~= 2 then
                            goto .unsup
                        end
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p1
                        a2 = p2
                        invoke es_init
                    else
                        if r0 <s 2 then
                            goto .unsup
                        end
                        if r0 >s 8 then
                            goto .unsup
                        end
                        mem64[stack + frame.v0] = r0
                        a0 = p0
                        a0 += XEC_ES
                        a1 = p1
                        a2 = p2
                        invoke es_init
                        a0 = p0
                        a0 += XEC_ES
                        a1 = mem64[stack + frame.v0]
                        a2 = 0
                        invoke es_apply_osize
                    end
                    t0 = 2
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = 0x000f
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    t0 = mem64[stack + frame.v1]
                    t0 <<= 16
                    mem64[p0 + XEC_ES + ES_MODRM] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p3 + XO_RCLS]
                    a2 = mem64[p3 + XO_RNUM]
                    invoke es_apply_rm_reg
                    goto .build
                end
                a2 = mem64[stack + frame.v0]
                a2 += 16
                mem64[stack + frame.v0] = a2
                a1 = mem64[a2]
            end

            // rdfsbase..wrgsbase
            addr.near @a2, _sys_fsgs_tbl
            mem64[stack + frame.v0] = a2
            a1 = mem64[a2]
            while a1 ~= 0 do
                a0 = p4
                invoke sys.streq
                if r0 ~= 0 then
                    if p2 ~= 64 then
                        goto .unsup
                    end
                    t0 = mem64[p3 + XO_KIND]
                    if t0 ~= XOP_REG then
                        goto .unsup
                    end
                    a0 = mem64[p3 + XO_RCLS]
                    invoke reg_size
                    if r0 ~= 4 then
                        if r0 ~= 8 then
                            goto .unsup
                        end
                    end
                    mem64[stack + frame.v1] = r0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    t0 = mem64[p0 + XEC_ES + ES_PFX]
                    t1 = 0xf300
                    t0 |= t1
                    mem64[p0 + XEC_ES + ES_PFX] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[stack + frame.v1]
                    a2 = 0
                    invoke es_apply_osize
                    t0 = 2
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = 0xae0f
                    mem64[p0 + XEC_ES + ES_OP0] = t0
                    a2 = mem64[stack + frame.v0]
                    t0 = mem64[a2 + 8]
                    t0 <<= 16
                    mem64[p0 + XEC_ES + ES_MODRM] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = mem64[p3 + XO_RCLS]
                    a2 = mem64[p3 + XO_RNUM]
                    invoke es_apply_rm_reg
                    goto .build
                end
                a2 = mem64[stack + frame.v0]
                a2 += 16
                mem64[stack + frame.v0] = a2
                a1 = mem64[a2]
            end

            // fxsave..xrstors64
            addr.near @a2, _sys_xsave_tbl
            mem64[stack + frame.v0] = a2
            a1 = mem64[a2]
            while a1 ~= 0 do
                a0 = p4
                invoke sys.streq
                if r0 ~= 0 then
                    a2 = mem64[stack + frame.v0]
                    t0 = mem64[a2 + 8]
                    mem64[stack + frame.v1] = t0
                    t1 = t0
                    t1 &= 0x10000
                    if t1 ~= 0 then
                        if p2 ~= 64 then
                            goto .unsup
                        end
                    end
                    t0 = mem64[p3 + XO_KIND]
                    if t0 ~= XOP_MEM then
                        goto .unsup
                    end
                    a0 = p1
                    a1 = p3
                    a2 = p2
                    a3 = p0
                    a3 += XEC_MEM
                    invoke resolve_mem
                    if r0 == 0 then
                        goto .fail
                    end
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p1
                    a2 = p2
                    invoke es_init
                    t0 = mem64[stack + frame.v1]
                    t1 = t0
                    t1 &= 0x10000
                    if t1 ~= 0 then
                        a0 = p0
                        a0 += XEC_ES
                        a1 = 8
                        a2 = 0
                        invoke es_apply_osize
                    end
                    t0 = 2
                    mem64[p0 + XEC_ES + ES_OPLEN] = t0
                    t0 = mem64[stack + frame.v1]
                    t1 = t0
                    t1 &= 0xff
                    t1 <<= 8
                    t1 |= 0x0f
                    mem64[p0 + XEC_ES + ES_OP0] = t1
                    t0 >>= 8
                    t0 &= 7
                    t0 <<= 16
                    mem64[p0 + XEC_ES + ES_MODRM] = t0
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p0
                    a1 += XEC_MEM
                    invoke es_apply_rm_mem
                    goto .build
                end
                a2 = mem64[stack + frame.v0]
                a2 += 16
                mem64[stack + frame.v0] = a2
                a1 = mem64[a2]
            end
            goto .unsup

        .svm1_go:
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            t0 = mem64[p3 + XO_RNUM]
            if t0 ~= 0 then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 <s 2 then
                goto .unsup
            end
            r0 <<= 3
            t1 = mem64[stack + frame.v1]
            if t1 == 0xde then
                if r0 ~= 32 then
                    goto .unsup
                end
                r0 = p2                 // skinit eax never emits 0x67
            else
                if p2 == 64 then
                    if r0 == 16 then
                        goto .unsup
                    end
                else
                    if r0 == 64 then
                        goto .unsup
                    end
                end
            end
            mem64[stack + frame.v0] = r0
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            t0 = mem64[stack + frame.v0]
            if t0 ~= p2 then
                t1 = mem64[p0 + XEC_ES + ES_PFX]
                t1 |= 0x10
                mem64[p0 + XEC_ES + ES_PFX] = t1
            end
            t0 = 3
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0x010f
            t1 = mem64[stack + frame.v1]
            t1 <<= 16
            t0 |= t1
            mem64[p0 + XEC_ES + ES_OP0] = t0
            goto .build

        .cx8_go:
            mem64[stack + frame.v1] = t0
            t1 = mem64[p3 + XO_KIND]
            if t1 ~= XOP_MEM then
                goto .unsup
            end
            a0 = p3
            a1 = 8
            if t0 ~= 0 then
                a1 = 16
            end
            invoke check_mem_sz
            if r0 == 0 then
                goto .unsup
            end
            a0 = p1
            a1 = p3
            a2 = p2
            a3 = p0
            a3 += XEC_MEM
            invoke resolve_mem
            if r0 == 0 then
                goto .fail
            end
            t0 = 1
            mem64[p0 + XEC_LOCK_OK] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            t0 = mem64[stack + frame.v1]
            if t0 ~= 0 then
                a0 = p0
                a0 += XEC_ES
                a1 = 8
                a2 = 0
                invoke es_apply_osize
            end
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0xc70f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            movi @t0, 1 << 16
            mem64[p0 + XEC_ES + ES_MODRM] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = p0
            a1 += XEC_MEM
            invoke es_apply_rm_mem
            goto .build

        .rdr_go:
            mem64[stack + frame.v1] = t0
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke is_gp
            if r0 == 0 then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 <s 2 then
                goto .unsup
            end
            mem64[stack + frame.v0] = r0
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0xc70f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = mem64[stack + frame.v1]
            t0 <<= 16
            mem64[p0 + XEC_ES + ES_MODRM] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_rm_reg
            goto .build

        .do_nop_rm:
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_MEM then
                t1 = mem64[p3 + XO_SZHINT]
                if t1 == 0 then
                    goto .err_ambig
                end
                if t1 <s 2 then
                    goto .unsup
                end
                mem64[stack + frame.v0] = t1
                a0 = t1
                invoke is_gp_sz
                if r0 == 0 then
                    goto .unsup
                end
                a0 = p1
                a1 = p3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
            else
                if t0 ~= XOP_REG then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke is_gp
                if r0 == 0 then
                    goto .unsup
                end
                a0 = mem64[p3 + XO_RCLS]
                invoke reg_size
                if r0 <s 2 then
                    goto .unsup
                end
                mem64[stack + frame.v0] = r0
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[stack + frame.v0]
            a2 = 0
            invoke es_apply_osize
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0x1f0f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_MEM then
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
            else
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[p3 + XO_RCLS]
                a2 = mem64[p3 + XO_RNUM]
                invoke es_apply_rm_reg
            end
            goto .build

        .aa_imm_go:
            mem64[stack + frame.v0] = t0
            if p2 == 64 then
                goto .unsup
            end
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_IMM then
                goto .unsup
            end
            a0 = mem64[p3 + XO_BASE_CLS]
            invoke expr.eval
            if a3 == 0 then
                goto .fail
            end
            mem64[stack + frame.v1] = r0
            a0 := r0
            a3 = 1
            a4 = 1
            invoke imm_fits_sz
            if r0 == 0 then
                goto .unsup
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            t0 = 1
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t1 = mem64[stack + frame.v0]
            mem64[p0 + XEC_ES + ES_OP0] = t1
            mem64[p0 + XEC_ES + ES_IBYTES] = t0
            t0 = mem64[stack + frame.v1]
            mem64[p0 + XEC_ES + ES_IVAL] = t0
            goto .build

        .msw_go:
            mem64[stack + frame.v1] = t0
            t0 = mem64[p3 + XO_KIND]
            if t0 == XOP_MEM then
                t1 = mem64[p3 + XO_SZHINT]
                if t1 ~= 0 then
                    if t1 ~= 2 then
                        goto .unsup
                    end
                end
                a0 = p1
                a1 = p3
                a2 = p2
                a3 = p0
                a3 += XEC_MEM
                invoke resolve_mem
                if r0 == 0 then
                    goto .fail
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p1
                a2 = p2
                invoke es_init
                t0 = 2
                mem64[p0 + XEC_ES + ES_OPLEN] = t0
                t0 = 0x010f
                mem64[p0 + XEC_ES + ES_OP0] = t0
                t0 = mem64[stack + frame.v1]
                t0 <<= 16
                mem64[p0 + XEC_ES + ES_MODRM] = t0
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_MEM
                invoke es_apply_rm_mem
                goto .build
            end
            if t0 ~= XOP_REG then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke is_gp
            if r0 == 0 then
                goto .unsup
            end
            a0 = mem64[p3 + XO_RCLS]
            invoke reg_size
            if r0 <s 2 then
                goto .unsup
            end
            t1 = mem64[stack + frame.v1]
            if t1 == 6 then
                if r0 ~= 2 then
                    goto .unsup
                end
            end
            mem64[stack + frame.v0] = r0
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            t1 = mem64[stack + frame.v1]
            if t1 ~= 6 then
                a0 = p0
                a0 += XEC_ES
                a1 = mem64[stack + frame.v0]
                a2 = 0
                invoke es_apply_osize
            end
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0x010f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = mem64[stack + frame.v1]
            t0 <<= 16
            mem64[p0 + XEC_ES + ES_MODRM] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = mem64[p3 + XO_RCLS]
            a2 = mem64[p3 + XO_RNUM]
            invoke es_apply_rm_reg
            goto .build

        .clf_go:
            mem64[stack + frame.v0] = t0
            mem64[stack + frame.v1] = t1
            t0 = mem64[p3 + XO_KIND]
            if t0 ~= XOP_MEM then
                goto .unsup
            end
            a0 = p1
            a1 = p3
            a2 = p2
            a3 = p0
            a3 += XEC_MEM
            invoke resolve_mem
            if r0 == 0 then
                goto .fail
            end
            a0 = p0
            a0 += XEC_ES
            a1 = p1
            a2 = p2
            invoke es_init
            t1 = mem64[stack + frame.v0]
            if t1 ~= 0 then
                t0 = mem64[p0 + XEC_ES + ES_PFX]
                t1 <<= 8
                t0 |= t1
                mem64[p0 + XEC_ES + ES_PFX] = t0
            end
            t0 = 2
            mem64[p0 + XEC_ES + ES_OPLEN] = t0
            t0 = 0xae0f
            mem64[p0 + XEC_ES + ES_OP0] = t0
            t0 = mem64[stack + frame.v1]
            t0 <<= 16
            mem64[p0 + XEC_ES + ES_MODRM] = t0
            a0 = p0
            a0 += XEC_ES
            a1 = p0
            a1 += XEC_MEM
            invoke es_apply_rm_mem
            goto .build

        .err_ambig:
            a0 = mem64[p1 + XI_FILE]
            a1 = mem64[p3 + XO_LINE]
            addr.near @a2, _m_ambig
            invoke sys.diag_err
        .fail:
            r0 = XRES_FAIL
            goto .ret
        .unsup:
            r0 = XRES_UNSUP
            goto .ret
        .build:
            r0 = XRES_BUILD
        .ret:
        end
        ret
    end

align 4
// ---- Main x86 Statement Encoder ----
// encode_stmt(arg0=Stmt*, arg1=emit_mode[0|1]) -> (ret0=size, arg1=ok[1/0], arg2=needs_widen[1/0])
encode_stmt:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2
        assert_distinct r0, a1
        assert_distinct r0, a2
        assert_distinct a1, a2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: u8[336]), align 16
            addr_stack @p0, frame.ctx
            mem64[p0 + XEC_STMT] = a0
            mem64[p0 + XEC_EMIT_MODE] = a1

            // Setup eval env
            t0 = mem64[a0 + kyogre.SN_MOD]
            mem64[state + kyogre.ST_CUR_MOD] = t0
            t0 = mem64[a0 + kyogre.SN_SCOPE]
            mem64[state + kyogre.ST_CUR_SCOPE] = t0
            t0 = mem64[state + kyogre.ST_ORG]
            t1 = mem64[a0 + kyogre.SN_OFFSET]
            t0 += t1
            mem64[state + kyogre.ST_CUR_DOLLAR] = t0
            mem64[p0 + XEC_ADDR] = t0

            p1 = mem64[a0 + kyogre.SN_ARG1] // X86Insn*
            mem64[p0 + XEC_INSN] = p1
            t0 = mem64[p1 + XI_MNEM]
            mem64[p0 + XEC_MNEM] = t0
            t0 = mem64[a0 + kyogre.SN_BITS]
            mem64[p0 + XEC_MBITS] = t0
            t0 = mem64[p1 + XI_NOPS]
            mem64[p0 + XEC_NOPS] = t0
            t0 = mem64[a0 + kyogre.SN_ARG2] // relaxed_wide
            mem64[p0 + XEC_RWIDE] = t0

            // Init best = invalid, lock_ok = 0
            t0 = 0
            mem64[p0 + XEC_BEST] = t0
            mem64[p0 + XEC_LOCK_OK] = t0

            // Dispatch by operand count; GP 2-op encoders run before x86_simd.try_encode
            t0 = mem64[p0 + XEC_NOPS]
            if t0 == 2 then
                a0 = p0
                invoke enc_mov
                if r0 ~= XRES_NEXT then
                    goto .dispatch_res
                end
                a0 = p0
                invoke enc_alu_grp1
                if r0 ~= XRES_NEXT then
                    goto .dispatch_res
                end
                a0 = p0
                invoke enc_test_lea_shift
                if r0 ~= XRES_NEXT then
                    goto .dispatch_res
                end
                a0 = p0
                invoke enc_ext2_gp
                if r0 ~= XRES_NEXT then
                    goto .dispatch_res
                end
                a0 = p0
                invoke enc_io_imul_bt_avx512
                if r0 ~= XRES_NEXT then
                    goto .dispatch_res
                end
                goto .try_simd
            end
            if t0 == 1 then
                a0 = p0
                invoke enc_branches
                if r0 == XRES_WIDEN then
                    r0 = r1
                    a1 = 1
                    a2 = 1
                    goto .ret_direct
                end
                if r0 ~= XRES_NEXT then
                    goto .dispatch_res
                end
                a0 = p0
                invoke enc_3op_1op_gp
                if r0 ~= XRES_NEXT then
                    goto .dispatch_res
                end
                goto .try_simd
            end
            if t0 == 0 then
                a0 = p0
                invoke enc_zero_op
                if r0 ~= XRES_NEXT then
                    goto .dispatch_res
                end
                goto .try_simd
            end
            if t0 == 3 then
                a0 = p0
                invoke enc_3op_1op_gp
                if r0 ~= XRES_NEXT then
                    goto .dispatch_res
                end
            end

        .try_simd:
            // SIMD / x87 fallback (enc_sys_1op stays after for clflush)
            a0 = p1
            a1 = mem64[p0 + XEC_MBITS]
            a2 = p0                     // best*
            a3 = p0
            a3 += XEC_ES                // es*
            a4 = p0
            a4 += XEC_MEM               // mem*
            invoke x86_simd.try_encode
            if r0 ~= 0 then
                if r1 == 0 then
                    goto .fail
                end
                goto .finish
            end

            t0 = mem64[p0 + XEC_NOPS]
            if t0 == 1 then
                a0 = p0
                invoke enc_sys_1op
                goto .dispatch_res
            end
            goto .unsup

        .dispatch_res:
            if r0 == XRES_BUILD then
                t0:32 = mem8[p0 + XC_VALID]
                if t0:32 == 0 then
                    a0 = p0
                    a0 += XEC_ES
                    a1 = p0
                    invoke build_cand
                    goto .finish
                end
                a0 = p0
                a0 += XEC_ES
                a1 = p0
                a1 += XEC_CAND
                invoke build_cand
                a0 = p0
                a1 = p0
                a1 += XEC_CAND
                invoke cand_consider
                goto .finish
            end
            if r0 == XRES_FINISH then
                goto .finish
            end
            if r0 == XRES_FAIL then
                goto .fail
            end
            goto .unsup

        .finish:
            t0 = mem64[p1 + XI_LOCK]
            if t0 ~= 0 then
                t1 = mem64[p0 + XEC_LOCK_OK]
                if t1 == 0 then
                    goto .unsup
                end
            end
            t0:32 = mem8[p0 + XC_VALID]
            if t0:32 == 0 then
                goto .unsup
            end
            p2:32 = mem8[p0 + XC_LEN]
            t0 = mem64[p0 + XEC_EMIT_MODE]
            if t0 ~= 0 then
                t0:32 = mem8[p0 + XC_RL_H]
                if t0:32 ~= 0 then
                    t1 = mem64[p0 + XEC_STMT]
                    a0 = mem64[t1 + kyogre.SN_OFFSET]
                    t0:32 = mem8[p0 + XC_RL_O]
                    a0 += t0
                    a1:32 = mem8[p0 + XC_RL_T]
                    a2:32 = mem16[p0 + XC_RL_S]
                    t0 = smem8[p0 + XC_RL_A]
                    t1 = mem64[state + kyogre.ST_TMP_BUF]
                    a3 = mem64[t1 + XR_ADD_OFF]
                    a3 += t0
                    invoke core.emit_obj_reloc
                end
                a0 = p0
                a0 += XC_BYTES
                a1 = p2
                invoke sys.out_bytes
            end
            r0 = p2
            a1 = 1
            a2 = 0
            goto .ret_direct

        .unsup:
            a0 = mem64[p1 + XI_FILE]
            a1 = mem64[p1 + XI_LINE]
            addr.near @a2, _m_unsup
            invoke sys.diag_err
        .fail:
            r0 = 0
            a1 = 0
            a2 = 0
        .ret_direct:
        end
        ret
    end

// ---- x86 Mnemonic Tables ----
_k_nop:   byte "nop",0
_k_hlt:   byte "hlt",0
_k_ret:   byte "ret",0
_k_retn:  byte "retn",0
_k_retf:  byte "retf",0
_k_retfq: byte "retfq",0
_k_ljmp:  byte "ljmp",0
_k_lcall: byte "lcall",0
_k_fxsave:    byte "fxsave",0
_k_fxsave64:  byte "fxsave64",0
_k_fxrstor:   byte "fxrstor",0
_k_fxrstor64: byte "fxrstor64",0
_k_xsave:     byte "xsave",0
_k_xsave64:   byte "xsave64",0
_k_xrstor:    byte "xrstor",0
_k_xrstor64:  byte "xrstor64",0
_k_xsaveopt:  byte "xsaveopt",0
_k_xsaveopt64: byte "xsaveopt64",0
_k_xsavec:    byte "xsavec",0
_k_xsavec64:  byte "xsavec64",0
_k_xsaves:    byte "xsaves",0
_k_xsaves64:  byte "xsaves64",0
_k_xrstors:   byte "xrstors",0
_k_xrstors64: byte "xrstors64",0
_k_leave: byte "leave",0
_k_cli:   byte "cli",0
_k_sti:   byte "sti",0
_k_cld:   byte "cld",0
_k_std:   byte "std",0
_k_clc:   byte "clc",0
_k_stc:   byte "stc",0
_k_cmc:   byte "cmc",0
_k_int3:  byte "int3",0
_k_int:   byte "int",0
_k_movsb: byte "movsb",0
_k_movsw: byte "movsw",0
_k_movsd: byte "movsd",0
_k_movsq: byte "movsq",0
_k_stosb: byte "stosb",0
_k_stosw: byte "stosw",0
_k_stosd: byte "stosd",0
_k_stosq: byte "stosq",0
_k_lodsb: byte "lodsb",0
_k_lodsw: byte "lodsw",0
_k_lodsd: byte "lodsd",0
_k_lodsq: byte "lodsq",0
_k_cmpsb: byte "cmpsb",0
_k_cmpsw: byte "cmpsw",0
_k_cmpsd: byte "cmpsd",0
_k_cmpsq: byte "cmpsq",0
_k_scasb: byte "scasb",0
_k_scasw: byte "scasw",0
_k_scasd: byte "scasd",0
_k_scasq: byte "scasq",0
_k_pushf:  byte "pushf",0
_k_popf:   byte "popf",0
_k_pushfw: byte "pushfw",0
_k_popfw:  byte "popfw",0
_k_pushfd: byte "pushfd",0
_k_popfd:  byte "popfd",0
_k_pushfq: byte "pushfq",0
_k_popfq:  byte "popfq",0
_k_lahf:   byte "lahf",0
_k_sahf:   byte "sahf",0
_k_cbw:    byte "cbw",0
_k_cwde:   byte "cwde",0
_k_cdqe:   byte "cdqe",0
_k_cwd:    byte "cwd",0
_k_cdq:    byte "cdq",0
_k_cqo:    byte "cqo",0
_k_loope:  byte "loope",0
_k_loopz:  byte "loopz",0
_k_loopne: byte "loopne",0
_k_loopnz: byte "loopnz",0
_k_jcxz:   byte "jcxz",0
_k_jecxz:  byte "jecxz",0
_k_jrcxz:  byte "jrcxz",0
_k_enter:  byte "enter",0
_k_shld:   byte "shld",0
_k_shrd:   byte "shrd",0
_k_xchg:   byte "xchg",0
_k_cmpxchg: byte "cmpxchg",0
_k_cmpxchg8b: byte "cmpxchg8b",0
_k_cmpxchg16b: byte "cmpxchg16b",0
_k_xadd:   byte "xadd",0
_k_rdrand: byte "rdrand",0
_k_rdseed: byte "rdseed",0
_k_movbe:  byte "movbe",0
_k_aaa:    byte "aaa",0
_k_aas:    byte "aas",0
_k_daa:    byte "daa",0
_k_das:    byte "das",0
_k_salc:   byte "salc",0
_k_aam:    byte "aam",0
_k_aad:    byte "aad",0
_k_pusha:  byte "pusha",0
_k_popa:   byte "popa",0
_k_pushaw: byte "pushaw",0
_k_popaw:  byte "popaw",0
_k_pushad: byte "pushad",0
_k_popad:  byte "popad",0
_k_xlat:   byte "xlat",0
_k_xlatb:  byte "xlatb",0
_k_bound:  byte "bound",0
_k_arpl:   byte "arpl",0
_k_lds:    byte "lds",0
_k_les:    byte "les",0
_k_lfs:    byte "lfs",0
_k_lgs:    byte "lgs",0
_k_lss:    byte "lss",0
_k_smsw:   byte "smsw",0
_k_lmsw:   byte "lmsw",0
_k_clflush:    byte "clflush",0
_k_clflushopt: byte "clflushopt",0
_k_clwb:       byte "clwb",0
_k_monitor:    byte "monitor",0
_k_mwait:      byte "mwait",0
_k_clac:       byte "clac",0
_k_stac:       byte "stac",0
_k_endbr64:    byte "endbr64",0
_k_endbr32:    byte "endbr32",0
_k_invpcid:    byte "invpcid",0
_k_rdpid:      byte "rdpid",0
_k_ud0:        byte "ud0",0
_k_ud1:        byte "ud1",0
_k_andn:   byte "andn",0
_k_bextr:  byte "bextr",0
_k_blsi:   byte "blsi",0
_k_blsmsk: byte "blsmsk",0
_k_blsr:   byte "blsr",0
_k_bzhi:   byte "bzhi",0
_k_mulx:   byte "mulx",0
_k_pdep:   byte "pdep",0
_k_pext:   byte "pext",0
_k_rorx:   byte "rorx",0
_k_sarx:   byte "sarx",0
_k_shlx:   byte "shlx",0
_k_shrx:   byte "shrx",0
_k_adcx:   byte "adcx",0
_k_adox:   byte "adox",0
_k_vmxon:     byte "vmxon",0
_k_vmxoff:    byte "vmxoff",0
_k_vmclear:   byte "vmclear",0
_k_vmptrld:   byte "vmptrld",0
_k_vmptrst:   byte "vmptrst",0
_k_vmread:    byte "vmread",0
_k_vmwrite:   byte "vmwrite",0
_k_vmlaunch:  byte "vmlaunch",0
_k_vmresume:  byte "vmresume",0
_k_vmcall:    byte "vmcall",0
_k_vmfunc:    byte "vmfunc",0
_k_invept:    byte "invept",0
_k_invvpid:   byte "invvpid",0
_k_vmrun:     byte "vmrun",0
_k_vmload:    byte "vmload",0
_k_vmsave:    byte "vmsave",0
_k_vmmcall:   byte "vmmcall",0
_k_stgi:      byte "stgi",0
_k_clgi:      byte "clgi",0
_k_skinit:    byte "skinit",0
_k_invlpga:   byte "invlpga",0
_k_xbegin:    byte "xbegin",0
_k_xend:      byte "xend",0
_k_xabort:    byte "xabort",0
_k_xtest:     byte "xtest",0
_k_incsspd:   byte "incsspd",0
_k_incsspq:   byte "incsspq",0
_k_rdsspd:    byte "rdsspd",0
_k_rdsspq:    byte "rdsspq",0
_k_saveprevssp: byte "saveprevssp",0
_k_rstorssp:  byte "rstorssp",0
_k_wrssd:     byte "wrssd",0
_k_wrssq:     byte "wrssq",0
_k_wrussd:    byte "wrussd",0
_k_wrussq:    byte "wrussq",0
_k_setssbsy:  byte "setssbsy",0
_k_clrssbsy:  byte "clrssbsy",0
_k_rdpkru:    byte "rdpkru",0
_k_wrpkru:    byte "wrpkru",0
_k_wbnoinvd:  byte "wbnoinvd",0
_k_rsm:       byte "rsm",0
_k_serialize: byte "serialize",0
_k_movdiri:   byte "movdiri",0
_k_movdir64b: byte "movdir64b",0
_k_enqcmd:    byte "enqcmd",0
_k_enqcmds:   byte "enqcmds",0
_k_umonitor:  byte "umonitor",0
_k_umwait:    byte "umwait",0
_k_tpause:    byte "tpause",0
_k_getsec:    byte "getsec",0
_k_invlpgb:   byte "invlpgb",0
_k_tlbsync:   byte "tlbsync",0
_k_rdpru:     byte "rdpru",0
_k_mcommit:   byte "mcommit",0
_k_clzero:    byte "clzero",0
_k_monitorx:  byte "monitorx",0
_k_mwaitx:    byte "mwaitx",0
_k_hreset:    byte "hreset",0
_k_uiret:     byte "uiret",0
_k_testui:    byte "testui",0
_k_clui:      byte "clui",0
_k_stui:      byte "stui",0
_k_senduipi:  byte "senduipi",0
_k_cpuid: byte "cpuid",0
_k_rdtsc: byte "rdtsc",0
_k_ud2:        byte "ud2",0
_k_syscall:    byte "syscall",0
_k_xgetbv:     byte "xgetbv",0
_k_lfence:     byte "lfence",0
_k_mfence:     byte "mfence",0
_k_sfence:     byte "sfence",0
_k_vzeroupper: byte "vzeroupper",0
_k_vzeroall:   byte "vzeroall",0
_k_iret:  byte "iret",0
_k_iretw: byte "iretw",0
_k_iretd: byte "iretd",0
_k_iretq: byte "iretq",0
_k_into:  byte "into",0
_k_icebp: byte "icebp",0
_k_int1:  byte "int1",0
_k_pause: byte "pause",0
_k_wrmsr: byte "wrmsr",0
_k_rdmsr: byte "rdmsr",0
_k_rdpmc: byte "rdpmc",0
_k_rdtscp: byte "rdtscp",0
_k_wbinvd: byte "wbinvd",0
_k_invd:  byte "invd",0
_k_clts:  byte "clts",0
_k_swapgs: byte "swapgs",0
_k_sysret: byte "sysret",0
_k_sysretq: byte "sysretq",0
_k_sysenter: byte "sysenter",0
_k_sysexit: byte "sysexit",0
_k_sysexitq: byte "sysexitq",0
_k_xsetbv: byte "xsetbv",0
_k_insb:  byte "insb",0
_k_insw:  byte "insw",0
_k_insd:  byte "insd",0
_k_outsb: byte "outsb",0
_k_outsw: byte "outsw",0
_k_outsd: byte "outsd",0
_k_in:    byte "in",0
_k_out:   byte "out",0
_k_sgdt:  byte "sgdt",0
_k_sidt:  byte "sidt",0
_k_lgdt:  byte "lgdt",0
_k_lidt:  byte "lidt",0
_k_invlpg: byte "invlpg",0
_k_sldt:  byte "sldt",0
_k_str:   byte "str",0
_k_lldt:  byte "lldt",0
_k_ltr:   byte "ltr",0
_k_verr:  byte "verr",0
_k_verw:  byte "verw",0
_k_lar:   byte "lar",0
_k_lsl:   byte "lsl",0
_k_bt:    byte "bt",0
_k_bts:   byte "bts",0
_k_btr:   byte "btr",0
_k_btc:   byte "btc",0
_k_popcnt: byte "popcnt",0
_k_lzcnt:  byte "lzcnt",0
_k_tzcnt:  byte "tzcnt",0
_k_crc32:  byte "crc32",0
_k_kmovw:  byte "kmovw",0
_k_kmovq:  byte "kmovq",0
_k_vmovdqu64: byte "vmovdqu64",0
_k_vmovdqu32: byte "vmovdqu32",0
_k_vmovdqa64: byte "vmovdqa64",0
_k_vmovdqa32: byte "vmovdqa32",0
_k_vmovups:   byte "vmovups",0
_k_vmovaps:   byte "vmovaps",0
_k_rdfsbase: byte "rdfsbase",0
_k_rdgsbase: byte "rdgsbase",0
_k_wrfsbase: byte "wrfsbase",0
_k_wrgsbase: byte "wrgsbase",0
_k_jmp:   byte "jmp",0
_k_call:  byte "call",0
_k_loop:  byte "loop",0
_k_mov:   byte "mov",0
_k_movabs: byte "movabs",0
_k_add:   byte "add",0
_k_or:    byte "or",0
_k_adc:   byte "adc",0
_k_sbb:   byte "sbb",0
_k_and:   byte "and",0
_k_sub:   byte "sub",0
_k_xor:   byte "xor",0
_k_cmp:   byte "cmp",0
_k_test:  byte "test",0
_k_lea:   byte "lea",0
_k_movzx: byte "movzx",0
_k_movsx: byte "movsx",0
_k_movsxd: byte "movsxd",0
_k_bsf:   byte "bsf",0
_k_bsr:   byte "bsr",0
_k_rol:   byte "rol",0
_k_ror:   byte "ror",0
_k_rcl:   byte "rcl",0
_k_rcr:   byte "rcr",0
_k_shl:   byte "shl",0
_k_sal:   byte "sal",0
_k_shr:   byte "shr",0
_k_sar:   byte "sar",0
_k_imul:  byte "imul",0
_k_mul:   byte "mul",0
_k_div:   byte "div",0
_k_idiv:  byte "idiv",0
_k_not:   byte "not",0
_k_neg:   byte "neg",0
_k_push:  byte "push",0
_k_pop:   byte "pop",0
_k_inc:   byte "inc",0
_k_dec:   byte "dec",0
_k_bswap: byte "bswap",0

_m_br_rng: byte "branch target displacement out of range [-128, 127]", 0
_m_ambig:  byte "ambiguous operand size; specify byte, word, dword, or qword", 0
_m_unsup:  byte "unknown or unsupported x86 instruction/operand form", 0

align 8
_z_tbl:
    qword _k_nop,     (1<<24)|0x90, 0
    qword _k_hlt,     (1<<24)|0xf4, 0
    qword _k_ret,     (1<<24)|0xc3, 0
    qword _k_retn,    (1<<24)|0xc3, 0
    qword _k_retf,    (1<<24)|0xcb, 0
    qword _k_retfq,   (1<<24)|0xcb, 8
    qword _k_leave,   (1<<24)|0xc9, 0
    qword _k_cli,     (1<<24)|0xfa, 0
    qword _k_sti,     (1<<24)|0xfb, 0
    qword _k_cld,     (1<<24)|0xfc, 0
    qword _k_std,     (1<<24)|0xfd, 0
    qword _k_clc,     (1<<24)|0xf8, 0
    qword _k_stc,     (1<<24)|0xf9, 0
    qword _k_cmc,     (1<<24)|0xf5, 0
    qword _k_int3,    (1<<24)|0xcc, 0
    qword _k_icebp,   (1<<24)|0xf1, 0
    qword _k_int1,    (1<<24)|0xf1, 0
    qword _k_pause,   (2<<24)|(0x90<<8)|0xf3, 0
    qword _k_iret,    (1<<24)|0xcf, 0
    qword _k_iretw,   (1<<24)|0xcf, 2
    qword _k_iretd,   (1<<24)|0xcf, 4
    qword _k_iretq,   (1<<24)|0xcf, 8
    qword _k_insb,    (1<<24)|0x6c, 0
    qword _k_insw,    (1<<24)|0x6d, 2
    qword _k_insd,    (1<<24)|0x6d, 4
    qword _k_outsb,   (1<<24)|0x6e, 0
    qword _k_outsw,   (1<<24)|0x6f, 2
    qword _k_outsd,   (1<<24)|0x6f, 4
    qword _k_movsb,   (1<<24)|0xa4, 0
    qword _k_movsw,   (1<<24)|0xa5, 2
    qword _k_movsd,   (1<<24)|0xa5, 4
    qword _k_movsq,   (1<<24)|0xa5, 8
    qword _k_stosb,   (1<<24)|0xaa, 0
    qword _k_stosw,   (1<<24)|0xab, 2
    qword _k_stosd,   (1<<24)|0xab, 4
    qword _k_stosq,   (1<<24)|0xab, 8
    qword _k_lodsb,   (1<<24)|0xac, 0
    qword _k_lodsw,   (1<<24)|0xad, 2
    qword _k_lodsd,   (1<<24)|0xad, 4
    qword _k_lodsq,   (1<<24)|0xad, 8
    qword _k_cmpsb,   (1<<24)|0xa6, 0
    qword _k_cmpsw,   (1<<24)|0xa7, 2
    qword _k_cmpsd,   (1<<24)|0xa7, 4
    qword _k_cmpsq,   (1<<24)|0xa7, 8
    qword _k_scasb,   (1<<24)|0xae, 0
    qword _k_scasw,   (1<<24)|0xaf, 2
    qword _k_scasd,   (1<<24)|0xaf, 4
    qword _k_scasq,   (1<<24)|0xaf, 8
    qword _k_pushf,   (1<<24)|0x9c, 0
    qword _k_popf,    (1<<24)|0x9d, 0
    qword _k_pushfw,  (1<<24)|0x9c, 2
    qword _k_popfw,   (1<<24)|0x9d, 2
    qword _k_pushfd,  (1<<24)|0x9c, 4
    qword _k_popfd,   (1<<24)|0x9d, 4
    qword _k_pushfq,  (1<<24)|0x9c, 0
    qword _k_popfq,   (1<<24)|0x9d, 0
    qword _k_lahf,    (1<<24)|0x9f, 0
    qword _k_sahf,    (1<<24)|0x9e, 0
    qword _k_cbw,     (1<<24)|0x98, 2
    qword _k_cwde,    (1<<24)|0x98, 4
    qword _k_cdqe,    (1<<24)|0x98, 8
    qword _k_cwd,     (1<<24)|0x99, 2
    qword _k_cdq,     (1<<24)|0x99, 4
    qword _k_cqo,     (1<<24)|0x99, 8
    qword _k_aaa,     (1<<24)|0x37, 0
    qword _k_aas,     (1<<24)|0x3f, 0
    qword _k_daa,     (1<<24)|0x27, 0
    qword _k_das,     (1<<24)|0x2f, 0
    qword _k_salc,    (1<<24)|0xd6, 0
    qword _k_aam,     (2<<24)|(0x0a<<8)|0xd4, 0
    qword _k_aad,     (2<<24)|(0x0a<<8)|0xd5, 0
    qword _k_pusha,   (1<<24)|0x60, 0
    qword _k_popa,    (1<<24)|0x61, 0
    qword _k_pushaw,  (1<<24)|0x60, 2
    qword _k_popaw,   (1<<24)|0x61, 2
    qword _k_pushad,  (1<<24)|0x60, 4
    qword _k_popad,   (1<<24)|0x61, 4
    qword _k_xlat,    (1<<24)|0xd7, 0
    qword _k_xlatb,   (1<<24)|0xd7, 0
    qword _k_monitor, (3<<24)|(0xc8<<16)|(0x01<<8)|0x0f, 0
    qword _k_mwait,   (3<<24)|(0xc9<<16)|(0x01<<8)|0x0f, 0
    qword _k_clac,    (3<<24)|(0xca<<16)|(0x01<<8)|0x0f, 0
    qword _k_stac,    (3<<24)|(0xcb<<16)|(0x01<<8)|0x0f, 0
    qword _k_vmcall,  (3<<24)|(0xc1<<16)|(0x01<<8)|0x0f, 0
    qword _k_vmlaunch,(3<<24)|(0xc2<<16)|(0x01<<8)|0x0f, 0
    qword _k_vmresume,(3<<24)|(0xc3<<16)|(0x01<<8)|0x0f, 0
    qword _k_vmxoff,  (3<<24)|(0xc4<<16)|(0x01<<8)|0x0f, 0
    qword _k_vmfunc,  (3<<24)|(0xd4<<16)|(0x01<<8)|0x0f, 0
    qword _k_xend,    (3<<24)|(0xd5<<16)|(0x01<<8)|0x0f, 0
    qword _k_xtest,   (3<<24)|(0xd6<<16)|(0x01<<8)|0x0f, 0
    qword _k_vmrun,   (3<<24)|(0xd8<<16)|(0x01<<8)|0x0f, 0
    qword _k_vmmcall, (3<<24)|(0xd9<<16)|(0x01<<8)|0x0f, 0
    qword _k_vmload,  (3<<24)|(0xda<<16)|(0x01<<8)|0x0f, 0
    qword _k_vmsave,  (3<<24)|(0xdb<<16)|(0x01<<8)|0x0f, 0
    qword _k_stgi,    (3<<24)|(0xdc<<16)|(0x01<<8)|0x0f, 0
    qword _k_clgi,    (3<<24)|(0xdd<<16)|(0x01<<8)|0x0f, 0
    qword _k_skinit,  (3<<24)|(0xde<<16)|(0x01<<8)|0x0f, 0
    qword _k_invlpga, (3<<24)|(0xdf<<16)|(0x01<<8)|0x0f, 0
    qword _k_serialize,(3<<24)|(0xe8<<16)|(0x01<<8)|0x0f, 0
    qword _k_rdpkru,  (3<<24)|(0xee<<16)|(0x01<<8)|0x0f, 0
    qword _k_wrpkru,  (3<<24)|(0xef<<16)|(0x01<<8)|0x0f, 0
    qword _k_monitorx,(3<<24)|(0xfa<<16)|(0x01<<8)|0x0f, 0
    qword _k_mwaitx,  (3<<24)|(0xfb<<16)|(0x01<<8)|0x0f, 0
    qword _k_clzero,  (3<<24)|(0xfc<<16)|(0x01<<8)|0x0f, 0
    qword _k_rdpru,   (3<<24)|(0xfd<<16)|(0x01<<8)|0x0f, 0
    qword _k_invlpgb, (3<<24)|(0xfe<<16)|(0x01<<8)|0x0f, 0
    qword _k_tlbsync, (3<<24)|(0xff<<16)|(0x01<<8)|0x0f, 0
    qword _k_getsec,  (2<<24)|(0x37<<8)|0x0f, 0
    qword _k_rsm,     (2<<24)|(0xaa<<8)|0x0f, 0
    qword _k_cpuid,   (2<<24)|(0xa2<<8)|0x0f, 0
    qword _k_rdtsc,   (2<<24)|(0x31<<8)|0x0f, 0
    qword _k_wrmsr,   (2<<24)|(0x30<<8)|0x0f, 0
    qword _k_rdmsr,   (2<<24)|(0x32<<8)|0x0f, 0
    qword _k_rdpmc,   (2<<24)|(0x33<<8)|0x0f, 0
    qword _k_rdtscp,  (3<<24)|(0xf9<<16)|(0x01<<8)|0x0f, 0
    qword _k_wbinvd,  (2<<24)|(0x09<<8)|0x0f, 0
    qword _k_invd,    (2<<24)|(0x08<<8)|0x0f, 0
    qword _k_clts,    (2<<24)|(0x06<<8)|0x0f, 0
    qword _k_swapgs,  (3<<24)|(0xf8<<16)|(0x01<<8)|0x0f, 0
    qword _k_sysret,  (2<<24)|(0x07<<8)|0x0f, 0
    qword _k_sysretq, (2<<24)|(0x07<<8)|0x0f, 8
    qword _k_sysenter,(2<<24)|(0x34<<8)|0x0f, 0
    qword _k_sysexit, (2<<24)|(0x35<<8)|0x0f, 0
    qword _k_sysexitq,(2<<24)|(0x35<<8)|0x0f, 8
    qword _k_ud2,        (2<<24)|(0x0b<<8)|0x0f, 0
    qword _k_syscall,    (2<<24)|(0x05<<8)|0x0f, 0
    qword _k_xgetbv,     (3<<24)|(0xd0<<16)|(0x01<<8)|0x0f, 0
    qword _k_xsetbv,     (3<<24)|(0xd1<<16)|(0x01<<8)|0x0f, 0
    qword _k_lfence,     (3<<24)|(0xe8<<16)|(0xae<<8)|0x0f, 0
    qword _k_mfence,     (3<<24)|(0xf0<<16)|(0xae<<8)|0x0f, 0
    qword _k_sfence,     (3<<24)|(0xf8<<16)|(0xae<<8)|0x0f, 0
    qword _k_vzeroupper, (3<<24)|(0x77<<16)|(0xf8<<8)|0xc5, 0
    qword _k_vzeroall,   (3<<24)|(0x77<<16)|(0xfc<<8)|0xc5, 0
    qword 0, 0, 0

_sys_0f01_tbl:
    qword _k_sgdt, 0, _k_sidt, 1, _k_lgdt, 2, _k_lidt, 3, _k_invlpg, 7, 0, 0
_sys_0f00_tbl:
    qword _k_sldt, 0, _k_str, 1, _k_lldt, 2, _k_ltr, 3, _k_verr, 4, _k_verw, 5, 0, 0
_sys_fsgs_tbl:
    qword _k_rdfsbase, 0, _k_rdgsbase, 1, _k_wrfsbase, 2, _k_wrgsbase, 3, 0, 0
_bt_tbl:
    qword _k_bt, 0, _k_bts, 1, _k_btr, 2, _k_btc, 3, 0, 0
_cnt_tbl:
    qword _k_popcnt, 0xb8, _k_tzcnt, 0xbc, _k_lzcnt, 0xbd, 0, 0
_evex_mov_tbl:
    qword _k_vmovdqu64, 0x6f | (0x7f<<8) | (2<<16) | (1<<20)
    qword _k_vmovdqu32, 0x6f | (0x7f<<8) | (2<<16) | (0<<20)
    qword _k_vmovdqa64, 0x6f | (0x7f<<8) | (1<<16) | (1<<20)
    qword _k_vmovdqa32, 0x6f | (0x7f<<8) | (1<<16) | (0<<20)
    qword _k_vmovups,   0x10 | (0x11<<8) | (0<<16) | (0<<20)
    qword _k_vmovaps,   0x28 | (0x29<<8) | (0<<16) | (0<<20)
    qword 0, 0
_sys_xsave_tbl:
    qword _k_fxsave,     0xae | (0<<8),           _k_fxsave64,   0xae | (0<<8) | (1<<16)
    qword _k_fxrstor,    0xae | (1<<8),           _k_fxrstor64,  0xae | (1<<8) | (1<<16)
    qword _k_xsave,      0xae | (4<<8),           _k_xsave64,    0xae | (4<<8) | (1<<16)
    qword _k_xrstor,     0xae | (5<<8),           _k_xrstor64,   0xae | (5<<8) | (1<<16)
    qword _k_xsaveopt,   0xae | (6<<8),           _k_xsaveopt64, 0xae | (6<<8) | (1<<16)
    qword _k_xrstors,    0xc7 | (3<<8),           _k_xrstors64,  0xc7 | (3<<8) | (1<<16)
    qword _k_xsavec,     0xc7 | (4<<8),           _k_xsavec64,   0xc7 | (4<<8) | (1<<16)
    qword _k_xsaves,     0xc7 | (5<<8),           _k_xsaves64,   0xc7 | (5<<8) | (1<<16)
    qword 0, 0

_alu_tbl:
    qword _k_add, _k_or, _k_adc, _k_sbb, _k_and, _k_sub, _k_xor, _k_cmp
_z_no64_tbl:
    qword _k_pushfd, _k_popfd, _k_aaa, _k_aas, _k_daa, _k_das, _k_salc
    qword _k_aam, _k_aad, _k_pusha, _k_popa, _k_pushaw, _k_popaw, _k_pushad, _k_popad, 0
_bmi2_tbl:
    qword _k_blsr, 1, _k_blsmsk, 2, _k_blsi, 3, 0, 0
_bmi3_tbl:
    // op | (pp<<8) | (map<<10) | (pat<<12)
    qword _k_andn,  0xf2 | (0<<8) | (2<<10) | (0<<12)
    qword _k_mulx,  0xf6 | (3<<8) | (2<<10) | (0<<12)
    qword _k_pdep,  0xf5 | (3<<8) | (2<<10) | (0<<12)
    qword _k_pext,  0xf5 | (2<<8) | (2<<10) | (0<<12)
    qword _k_bextr, 0xf7 | (0<<8) | (2<<10) | (1<<12)
    qword _k_bzhi,  0xf5 | (0<<8) | (2<<10) | (1<<12)
    qword _k_shlx,  0xf7 | (1<<8) | (2<<10) | (1<<12)
    qword _k_sarx,  0xf7 | (2<<8) | (2<<10) | (1<<12)
    qword _k_shrx,  0xf7 | (3<<8) | (2<<10) | (1<<12)
    qword _k_rorx,  0xf0 | (3<<8) | (3<<10) | (2<<12)
    qword 0, 0
_z_f3_tbl:
    qword _k_endbr64,    (3<<24)|(0xfa<<16)|(0x1e<<8)|0x0f, 0
    qword _k_endbr32,    (3<<24)|(0xfb<<16)|(0x1e<<8)|0x0f, 0
    qword _k_wbnoinvd,   (2<<24)|(0x09<<8)|0x0f, 0
    qword _k_setssbsy,   (3<<24)|(0xe8<<16)|(0x01<<8)|0x0f, 0
    qword _k_saveprevssp,(3<<24)|(0xea<<16)|(0x01<<8)|0x0f, 0
    qword _k_mcommit,    (3<<24)|(0xfa<<16)|(0x01<<8)|0x0f, 0
    qword _k_uiret,      (3<<24)|(0xec<<16)|(0x01<<8)|0x0f, 1
    qword _k_testui,     (3<<24)|(0xed<<16)|(0x01<<8)|0x0f, 1
    qword _k_clui,       (3<<24)|(0xee<<16)|(0x01<<8)|0x0f, 1
    qword _k_stui,       (3<<24)|(0xef<<16)|(0x01<<8)|0x0f, 1
    qword 0, 0, 0
_sys_1m_tbl:
    // op2 | (reg_ext<<8) | (pfx<<16)
    qword _k_vmptrld,  0xc7 | (6<<8) | (0<<16)
    qword _k_vmptrst,  0xc7 | (7<<8) | (0<<16)
    qword _k_vmclear,  0xc7 | (6<<8) | (0x66<<16)
    qword _k_vmxon,    0xc7 | (6<<8) | (0xf3<<16)
    qword _k_rstorssp, 0x01 | (5<<8) | (0xf3<<16)
    qword _k_clrssbsy, 0xae | (6<<8) | (0xf3<<16)
    qword 0, 0
_sys_1r_tbl:
    // op2 | (reg_ext<<8) | (pfx<<16) | (kind<<24)
    qword _k_incsspd,  0xae | (5<<8) | (0xf3<<16) | (0<<24)
    qword _k_incsspq,  0xae | (5<<8) | (0xf3<<16) | (1<<24)
    qword _k_rdsspd,   0x1e | (1<<8) | (0xf3<<16) | (0<<24)
    qword _k_rdsspq,   0x1e | (1<<8) | (0xf3<<16) | (1<<24)
    qword _k_umonitor, 0xae | (6<<8) | (0xf3<<16) | (2<<24)
    qword _k_umwait,   0xae | (6<<8) | (0xf2<<16) | (0<<24)
    qword _k_tpause,   0xae | (6<<8) | (0x66<<16) | (0<<24)
    qword _k_senduipi, 0xc7 | (6<<8) | (0xf3<<16) | (3<<24)
    qword 0, 0
_wrss_tbl:
    // op3 | (pfx<<8) | (req_sz<<16)
    qword _k_movdiri, 0xf9 | (0<<8) | (0<<16)
    qword _k_wrssd,   0xf6 | (0<<8) | (4<<16)
    qword _k_wrssq,   0xf6 | (0<<8) | (8<<16)
    qword _k_wrussd,  0xf5 | (0x66<<8) | (4<<16)
    qword _k_wrussq,  0xf5 | (0x66<<8) | (8<<16)
    qword 0, 0
