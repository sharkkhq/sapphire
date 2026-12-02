// WP0-A: addr.near in --format elf64-obj (relocations: R_AARCH64_ADR_PREL_LO21 / R_X86_64_PC32)
extern ext_value, object
export get_ext_addr, function
export get_local_addr, function

region text, alloc, exec
get_ext_addr:
    do portable
        let res @ abi.ret0
        addr.near @res, ext_value
        ret
    end

get_local_addr:
    do portable
        let res @ abi.ret0
        addr.near @res, local_msg
        ret
    end
end

region rodata, alloc
local_msg:
    byte "kyogre", 0
end
