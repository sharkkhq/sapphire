// Contracted portable stub for x86_simd.try_encode used by src/x86_enc.asm

contract try_encode
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

align 4
// try_encode(insn, mode_bits, best*, es*, mem*) -> (handled=0, ok=0)
try_encode:
    do portable
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
