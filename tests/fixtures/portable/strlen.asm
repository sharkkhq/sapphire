// Portable strlen (milestone 1 reference leaf)
contract strlen
    inputs abi.arg0
    outputs abi.ret0
    clobbers abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

strlen:
    do portable
        let start @ abi.arg0, cursor @ abi.arg1, byte_value @ abi.arg2
        let result @ abi.ret0
        cursor = start
        byte_value = mem8[cursor]
        if byte_value ~= 0 then
            repeat
                cursor += 1
                byte_value = mem8[cursor]
            until byte_value == 0
        end
        cursor -= start
        result = cursor
        ret
    end
