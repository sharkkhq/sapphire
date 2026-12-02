// Contracted portable stub for a64_simd.disasm_fp_simd used by src/a64_dis.asm

contract disasm_fp_simd
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

align 4
// disasm_fp_simd(arg0=word, arg1=pc) -> ret0=0 (unhandled in stub)
disasm_fp_simd:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
