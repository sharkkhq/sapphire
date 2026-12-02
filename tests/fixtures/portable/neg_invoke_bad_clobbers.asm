// Negative fixture: invoke of callee whose clobbers violate caller contract (caught by advise --contracts --strict)
contract clobber_callee
    inputs abi.arg0
    outputs abi.ret0
    clobbers abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract caller
    inputs abi.arg0
    outputs abi.ret0
    clobbers flags
    stack_max 16
    stack_net 0
end

clobber_callee:
    do portable
        let a @ abi.arg0, tmp @ abi.arg2, r @ abi.ret0
        tmp = a
        tmp += 1
        r = tmp
        ret
    end

caller:
    do portable
        frame save abi.lr, align 16
            invoke clobber_callee
        end
        ret
    end
