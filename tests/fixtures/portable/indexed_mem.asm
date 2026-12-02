// Milestone 2: indexed stores and loads across widths (1/2/4/8) and [base + const]

contract indexed_mem
    inputs abi.arg0, abi.arg1, abi.arg2
    outputs abi.ret0
    clobbers abi.arg3, abi.t0
    stack_max 0
    stack_net 0
end

indexed_mem:
    do portable
        let base @ abi.arg0, idx @ abi.arg1, val @ abi.arg2
        let tmp @ abi.arg3, acc @ abi.t0, res @ abi.ret0
        mem8[base + idx] = val
        mem16[base + idx * 2] = val
        mem32[base + idx * 4] = val
        mem64[base + idx * 8] = val
        mem64[base + 16] = val
        tmp = mem8[base + idx]
        acc = mem16[base + idx * 2]
        tmp = mem32[base + idx * 4]
        acc = mem64[base + idx * 8]
        res = acc
        ret
    end
