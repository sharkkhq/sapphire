// Portable streq (ported from src/sys.asm:639-659)
contract streq
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

streq:
    do portable
        let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
        let result @ abi.ret0
        repeat
            ca = mem8[a]
            cb = mem8[b]
            if ca == cb then
                if ca == 0 then
                    result = 1
                    ret
                end
            else
                break
            end
            a += 1
            b += 1
        until ca == 0
        result = 0
        ret
    end
