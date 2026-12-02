// Portable debug_info stub for WP7 difftest & cross-ABI contract verification
ELA_SECS    = 0
ELA_SEC_LEN = 8
ELA_R2S     = 16
ELA_REG_LEN = 24
ELA_SHSTR   = 32
ELA_SHOFF   = 40
ELA_TOTLEN  = 48
ELA_SIZE    = 56

contract record_elf_layout
    inputs    abi.arg0, state
    clobbers  abi.arg1, flags
    stack_max 0
    stack_net 0
end

align 4
record_elf_layout:
    do portable
        let args @ abi.arg0, tmp @ abi.arg1
        tmp = mem64[args + ELA_SEC_LEN]
        ret
    end
