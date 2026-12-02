// Negative fixture: invoke of a callee with no contract (caught by advise --contracts --strict)
contract caller
    inputs abi.arg0
    outputs abi.ret0
    clobbers flags
    stack_max 16
    stack_net 0
end

uncontracted_callee:
    do portable
        let a @ abi.arg0, r @ abi.ret0
        r = a
        ret
    end

caller:
    do portable
        frame save abi.lr, align 16
            invoke uncontracted_callee
        end
        ret
    end
