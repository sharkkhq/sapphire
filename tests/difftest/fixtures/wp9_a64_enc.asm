// Minimal portable a64_enc stub for WP9 difftest & contract verification
RCLS_NONE = 0
RCLS_X    = 1
RCLS_W    = 2
RCLS_SP   = 3
RCLS_WSP  = 4
RCLS_SYS  = 5
RCLS_B    = 6
RCLS_H    = 7
RCLS_S    = 8
RCLS_D    = 9
RCLS_Q    = 10
RCLS_V    = 11

contract parse_reg
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

align 4
// parse_reg(arg0=cstr) -> (ret0=RCLS_*, ret1=reg_num)
parse_reg:
    do portable
        let s @ abi.arg0
        let r0 @ abi.ret0
        let r1 @ abi.ret1
        let c0 @ abi.t0
        let d @ abi.t1
        let cls @ abi.arg2
        let num @ abi.arg3

        c0:32 = mem8[s]
        c0:32 |= 32
        if c0:32 == 'x' then
            cls = RCLS_X
        else
            if c0:32 == 'w' then
                cls = RCLS_W
            else
                if c0:32 == 'v' then
                    cls = RCLS_V
                else
                    if c0:32 == 'd' then
                        cls = RCLS_D
                    else
                        if c0:32 == 'b' then
                            cls = RCLS_B
                        else
                            r0 = RCLS_NONE
                            r1 = 0
                            ret
                        end
                    end
                end
            end
        end
        d:32 = mem8[s + 1]
        d:32 -= '0'
        if d:32 >u 9 then
            r0 = RCLS_NONE
            r1 = 0
            ret
        end
        num = d
        c0:32 = mem8[s + 2]
        if c0:32 ~= 0 then
            c0:32 -= '0'
            if c0:32 >u 9 then
                r0 = RCLS_NONE
                r1 = 0
                ret
            end
            d = 10
            num *= d
            num += c0
            c0:32 = mem8[s + 3]
            if c0:32 ~= 0 then
                r0 = RCLS_NONE
                r1 = 0
                ret
            end
        end
        if num >u 31 then
            r0 = RCLS_NONE
            r1 = 0
            ret
        end
        r0 = cls
        r1 = num
        ret
    end
