// Self-test negative fixture: returns with -16 byte SP imbalance on both targets
bad_sp:
    if_arch x86
        pop r10
        sub rsp, 16
        mov rax, rdi
        jmp r10
    elseif_arch aarch64
        sub sp, sp, 16
        ret
    end
