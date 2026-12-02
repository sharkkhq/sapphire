// WP10 stub for module elf64_obj
R_X86_64_64     = 1
R_X86_64_32     = 10
R_AARCH64_ABS64 = 257
R_AARCH64_ABS32 = 258

contract write_object
    inputs    state
    outputs   abi.ret0
    clobbers  abi.ret0, flags
    stack_max 0
    stack_net 0
end
align 4
write_object:
    do portable
        let r0 @ abi.ret0
        r0 = 1
        ret
    end
