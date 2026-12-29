// Contracted portable stubs & constants for advise.* dependencies of src/advise_contracts.asm

import "src/compiler/ir/builder.hydro" as ir_builder
include once "src/compiler/ir/builder.hydro" as ir_builder
import "src/compiler/verify/alias_policy.hydro" as alias_policy
include once "src/compiler/verify/alias_policy.hydro" as alias_policy
emit alias_policy.rodata
align 4
emit alias_policy.text

CS_VISITED  = 0
CS_SDEPTH   = 8
CS_MREGS    = 16
CS_MVECS    = 24
CS_MFLAGS   = 32
CS_NSLOTS   = 40
CS_TEMP_UNSP = 44
CS_SLOTS    = 48
CS_VAL_GP   = 560
CS_PRES_GP  = 568
CS_UNSP_GP  = 576
CS_VAL_VEC  = 584
CS_PRES_VEC = 592
CS_UNSP_VEC = 600
CS_REG_SYM  = 608
CS_SIZE     = 864

AC_ORIG_BIN  = 0
AC_SYM2STMT  = 8
AC_CFG       = 16
AC_CFG_CONV  = 24
AC_FINDINGS  = 32
AC_FIND_LEN  = 40
AC_CT_HDR    = 48
AC_CT_PROVEN = 56
AC_CT_VIOL   = 64
AC_CT_UNPROV = 72
AC_CT_ITEMS  = 120
AC_CT_LEN    = 128
AC_CT_CAP    = 136
AC_SIZE      = 144

CTI_STATUS     = 0
CTI_MOD        = 8
CTI_SYM        = 16
CTI_FILE       = 24
CTI_LINE       = 32
CTI_DETAIL     = 40
CTI_CAUSE_FILE = 48
CTI_CAUSE_LINE = 56
CTI_CAUSE_SYM  = 64
CTI_ACT_CLOB   = 72
CTI_PEAK_STACK = 80
CTI_STACK_NET  = 88
CTI_HAS_STATS  = 96
CTI_REPAIR     = 104
CTI_SIZE       = 128

contract eval_pure_i64
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract is_rule_hidden
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract is_suppressed_at
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract push_finding_rec
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end

if_arch aarch64
    contract push_finding
        inputs    x0, x1, x2, x3, x4, x5, x6, x7
        clobbers  x9, x10, x11, flags
        stack_max 0
        stack_net 0
    end
elseif_arch x86
    contract push_finding
        inputs    rdi, rsi, rdx, rcx, r8, r9
        clobbers  rax, r10, r11, flags
        stack_max 0
        stack_net 0
    end
end

contract resolve_expr_to_label_sym
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract resolve_call_sym
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end

contract is_fallthrough_call
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end

contract sb_begin
    inputs    state
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract sb_ch
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract sb_cstr
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract sb_end
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract sb_i64
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract sb_reg_mask
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract sb_u64
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract str_has_prefix
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract x86_cc_read_flags
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract x86_reg_bit
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end

align 4
eval_pure_i64:
    do
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end

align 4
is_rule_hidden:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

align 4
is_suppressed_at:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

align 4
push_finding_rec:
    do
        ret
    end

align 4
push_finding:
    do
        ret
    end

align 4
resolve_expr_to_label_sym:
    do
        let r0 @ abi.ret0
        r0 = -1
        ret
    end

align 4
resolve_call_sym:
    do
        let r0 @ abi.ret0
        r0 = -1
        ret
    end

align 4
is_fallthrough_call:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

align 4
sb_begin:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

align 4
sb_ch:
    do
        ret
    end

align 4
sb_cstr:
    do
        ret
    end

align 4
sb_end:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        r0 := a0
        ret
    end

align 4
sb_i64:
    do
        ret
    end

align 4
sb_reg_mask:
    do
        ret
    end

align 4
sb_u64:
    do
        ret
    end

align 4
str_has_prefix:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

align 4
x86_cc_read_flags:
    do
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

align 4
x86_reg_bit:
    do
        let cls @ abi.arg0, num @ abi.arg1, cnt @ abi.arg3, r0 @ abi.ret0
        assert_distinct r0, cnt
        if cls == x86_enc.XR_GP64 then
            goto .xrb_gp
        end
        if cls == x86_enc.XR_GP32 then
            goto .xrb_gp
        end
        if cls == x86_enc.XR_GP16 then
            goto .xrb_gp
        end
        if cls == x86_enc.XR_GP8 then
            goto .xrb_gp
        end
        if cls == x86_enc.XR_GP8H then
            cnt = num
            cnt -= 4
            r0 = 1
            if_arch aarch64
                lsl @r0, @r0, @cnt
            elseif_arch x86
                shl @r0, cl
            end
            ret
        end
        r0 = 0
        ret
    .xrb_gp:
        cnt = num
        r0 = 1
        if_arch aarch64
            lsl @r0, @r0, @cnt
        elseif_arch x86
            shl @r0, cl
        end
        ret
    end

contract str_in_tbl
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
str_in_tbl:
	do
		let result @ abi.ret0
		result = 0
		ret
	end

// Shared mnemonic strings referenced by src/advise_contracts.asm
m_add:      byte "add", 0
m_adds:     byte "adds", 0
m_ands:     byte "ands", 0
m_b:        byte "b", 0
m_bl:       byte "bl", 0
m_cbnz:     byte "cbnz", 0
m_cbz:      byte "cbz", 0
m_cmn:      byte "cmn", 0
m_cmp:      byte "cmp", 0
m_ldp:      byte "ldp", 0
m_ldr:      byte "ldr", 0
m_ldrb:     byte "ldrb", 0
m_ldrh:     byte "ldrh", 0
m_ldrsw:    byte "ldrsw", 0
m_ldur:     byte "ldur", 0
m_mov:      byte "mov", 0
m_mul:      byte "mul", 0
m_negs:     byte "negs", 0
m_nop:      byte "nop", 0
m_ret:      byte "ret", 0
m_stp:      byte "stp", 0
m_str:      byte "str", 0
m_strb:     byte "strb", 0
m_strh:     byte "strh", 0
m_stur:     byte "stur", 0
m_sub:      byte "sub", 0
m_subs:     byte "subs", 0
m_tbnz:     byte "tbnz", 0
m_tbz:      byte "tbz", 0
m_tst:      byte "tst", 0
d_xm_xor:   byte "xor", 0
xm_call:    byte "call", 0
xm_cmov:    byte "cmov", 0
xm_jmp:     byte "jmp", 0
xm_lea:     byte "lea", 0
xm_movsx:   byte "movsx", 0
xm_movsxd:  byte "movsxd", 0
xm_movzx:   byte "movzx", 0
xm_pop:     byte "pop", 0
xm_push:    byte "push", 0
xm_set:     byte "set", 0
xm_test:    byte "test", 0


align 4
d_bit32_tbl:
    dword 1<<0,  1<<1,  1<<2,  1<<3,  1<<4,  1<<5,  1<<6,  1<<7
    dword 1<<8,  1<<9,  1<<10, 1<<11, 1<<12, 1<<13, 1<<14, 1<<15
    dword 1<<16, 1<<17, 1<<18, 1<<19, 1<<20, 1<<21, 1<<22, 1<<23
    dword 1<<24, 1<<25, 1<<26, 1<<27, 1<<28, 1<<29, 1<<30, 1<<31
