// Negative fixture: physical register as portable invoke target
f:
    do
        frame save abi.lr, align 16
            invoke rax
        end
        ret
    end
