// Positive fixture for static-binding-elided copy (`:=` and `:32 :=`)
// Covers: elided 64-bit self-copy (arg0/ret0 on aapcs64), emitted 64-bit copy (sysv_x64 & distinct),
// :32 copies including non-elidable 32-bit zero-extension self-copy, pins, and frames.

pin state @ sysv_x64:r15, aapcs64:x28

contract elide_basic
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0
    stack_max 0
    stack_net 0
end
contract elide_w32
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.ret0
    stack_max 0
    stack_net 0
end
contract elide_frame
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, flags
    stack_max 16
    stack_net 0
end

elide_basic:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        r0 := a0
        a0 := r0
        a1 := a0
        state := state
        a1 := state
        ret
    end

elide_w32:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        a1:32 := a0:32
        r0:32 := a0:32
        r0:32 := r0:32
        ret
    end

elide_frame:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0
        frame save abi.lr, align 16
            invoke elide_basic
            a0 := r0
            invoke elide_basic
        end
        ret
    end
