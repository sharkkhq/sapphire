// Minimal portable core_decl stub for WP14 difftest & standalone contract verification

ACIA_MOD   = 0
ACIA_SCOPE = 8
ACIA_NAME  = 16
ACIA_LO    = 24
ACIA_HI    = 32
ACIA_FILE  = 40
ACIA_LINE  = 48
ACIA_SIZE  = 56

contract add_const_int
    inputs    abi.arg0, state
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

add_const_int:
    do
        let acia @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
        t0 = mem64[state + sapphire.ST_CONST_CALLS]
        t1 = mem64[state + sapphire.ST_CONST_OUT]
        if t1 ~= 0 then
            let idx @ abi.t0
            // store lo value at ST_CONST_OUT[calls]
            let val @ abi.t1
            val = mem64[acia + ACIA_LO]
            let out @ abi.t0
            out = mem64[state + sapphire.ST_CONST_OUT]
            let cnt @ abi.t1
            cnt = mem64[state + sapphire.ST_CONST_CALLS]
            cnt <<= 3
            out += cnt
            cnt = mem64[acia + ACIA_LO]
            mem64[out] = cnt
        end
        t0 = mem64[state + sapphire.ST_CONST_CALLS]
        t0 += 1
        mem64[state + sapphire.ST_CONST_CALLS] = t0
        ret
    end
