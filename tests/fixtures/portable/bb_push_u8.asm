// Milestone 2: indexed-store leaf ported from src/elf64_obj.asm:106-113 (bb_push_u8)

BB_PTR = 0
BB_LEN = 8

contract bb_push_u8
    inputs abi.arg0, abi.arg1
    clobbers abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

bb_push_u8:
    do portable
        let bb @ abi.arg0, val @ abi.arg1, ptr @ abi.arg2, len @ abi.arg3
        ptr = mem64[bb + BB_PTR]
        len = mem64[bb + BB_LEN]
        mem8[ptr + len] = val
        len += 1
        mem64[bb + BB_LEN] = len
        ret
    end
