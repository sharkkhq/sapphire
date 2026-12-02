// Minimal sys.strcaseeq helper for kyogre_tags difftest
contract strcaseeq
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

align 4
strcaseeq:
    do portable
        let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
        let res @ abi.ret0
        repeat
            ca = mem8[a]
            cb = mem8[b]
            if ca:32 >=s 'A' then
                if ca:32 <=s 'Z' then
                    ca:32 += 32
                end
            end
            if cb:32 >=s 'A' then
                if cb:32 <=s 'Z' then
                    cb:32 += 32
                end
            end
            if ca:32 ~= cb:32 then
                res = 0
                ret
            end
            a += 1
            b += 1
        until ca:32 == 0
        res = 1
        ret
    end
