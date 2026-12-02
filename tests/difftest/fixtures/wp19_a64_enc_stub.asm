// Minimal contracted a64_enc constants & stubs for WP19 standalone specs & contract proofs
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

AOP_NONE    = 0
AOP_REG     = 1
AOP_IMM     = 2
AOP_MEM     = 3
AOP_MOD     = 4
AOP_COND    = 5
AOP_BARRIER = 6
AOP_FIMM    = 7
AOP_VLIST   = 8

AMEM_OFF      = 0
AMEM_PRE      = 1
AMEM_POST     = 2
AMEM_REG      = 3
AMEM_POST_REG = 4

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

AI_MNEM = 0
AI_FILE = 8
AI_LINE = 16
AI_NOPS = 24
AI_OPS  = 32
AI_SIZE = 392

contract parse_reg
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
contract is_zr_gp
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

align 4
parse_reg:
    do portable
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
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
mod_to_ext:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0
        if a0 >=s AMOD_UXTB then
            if a0 <=s AMOD_SXTX then
                r0 := a0
                r0 -= AMOD_UXTB
                ret
            end
        end
        r0 = -1
        ret
    end
