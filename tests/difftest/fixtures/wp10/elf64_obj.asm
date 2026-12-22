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
    do
        let r0 @ abi.ret0
        r0 = 1
        ret
    end

// Standard ELF32 i386 relocation types
R_386_NONE   = 0
R_386_32     = 1
R_386_PC32   = 2
R_386_GOT32  = 3
R_386_PLT32  = 4
R_386_GOTOFF = 9
R_386_GOTPC  = 10
