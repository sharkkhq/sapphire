// Self-test negative fixture: clobbers callee-saved register (rbx / x19)
bad_clobber:
    if_arch x86
        mov rbx, 0xbadc0de
        mov rax, rdi
        ret
    elseif_arch aarch64
        movi x19, 0xbadc0de
        ret
    end
