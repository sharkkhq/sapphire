// Self-test negative fixture: wrong return value on x86-64 only
bad_ret_x64:
    if_arch x86
        lea rax, [rdi + 2]
        ret
    elseif_arch aarch64
        add x0, x0, 1
        ret
    end
