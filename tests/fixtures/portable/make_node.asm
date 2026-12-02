// Milestone 2: small real non-leaf ported from src/expr.asm:4-19 (make_node)
// Exercises frame save abi.lr + callee-saved roles + locals(...) + mem64[stack + frame.slot] + invoke.

EX_KIND = 0
EX_LINE = 8
EX_FILE = 56
EX_SIZE = 64

contract alloc_node
    inputs abi.arg0
    outputs abi.ret0
    stack_max 0
    stack_net 0
end

contract make_node
    inputs abi.arg0, abi.arg1, abi.arg2
    outputs abi.ret0
    clobbers abi.arg0, abi.arg2, flags
    stack_max 48
    stack_net 0
end

make_node:
    do portable
        let kind_in @ abi.arg0, line_in @ abi.arg1, file_in @ abi.arg2
        let saved_kind @ abi.s0, saved_line @ abi.s1
        let alloc_sz @ abi.arg0, node @ abi.ret0
        frame save abi.lr, abi.s0, abi.s1, locals(file_spill: u64), align 16
            saved_kind = kind_in
            saved_line = line_in
            mem64[stack + frame.file_spill] = file_in
            alloc_sz = EX_SIZE
            invoke alloc_node
            file_in = mem64[stack + frame.file_spill]
            mem64[node + EX_KIND] = saved_kind
            mem64[node + EX_LINE] = saved_line
            mem64[node + EX_FILE] = file_in
        end
        ret
    end

alloc_node:
    do portable
        let res @ abi.ret0
        if_arch aarch64
            adr @res, node_pool
        elseif_arch x86
            lea @res, [rel node_pool]
        end
        ret
    end

align 8
node_pool:
    fill 64, 0
