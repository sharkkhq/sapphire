// Negative fixture: physical register as portable invoke target
f:
    do portable
        frame save abi.lr, align 16
            invoke rax
        end
        ret
    end
