// Contracted portable mock of src/x86_enc.asm constants + es_init for WP15 difftest & contracts
XR_GP16   = 3
XR_ST     = 15
XOP_REG   = 1
XOP_MEM   = 2
XO_KIND   = 0
XO_SZHINT = 16
XO_RCLS   = 32
XO_RNUM   = 40
XO_SIZE   = 96
XI_MNEM   = 0
XI_NOPS   = 56
XI_OPS    = 64
ES_OPLEN  = 40
ES_OP0    = 48
ES_MODRM  = 56

contract es_init
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg3, flags
    stack_max 0
    stack_net 0
end

align 4
// es_init(es*, insn*, mode_bits): initializes es[0..64], recording non-null insn flag and mode_bits
es_init:
    do portable
        let es_p @ abi.arg0, insn @ abi.arg1, mode @ abi.arg2, z @ abi.arg3
        z = 0
        if insn ~= 0 then
            z = 1
        end
        mem64[es_p + 0] = z
        z = 0
        mem64[es_p + 8] = mode
        mem64[es_p + 16] = z
        mem64[es_p + 24] = z
        mem64[es_p + 32] = z
        mem64[es_p + 40] = z
        mem64[es_p + 48] = z
        mem64[es_p + 56] = z
        ret
    end
