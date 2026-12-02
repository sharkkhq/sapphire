// Minimal contracted lexer.tok_ptr for WP19 standalone specs & contract proofs
contract tok_ptr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract hex_val
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 0
    stack_net 0
end

align 4
tok_ptr:
    do portable
        let toks @ abi.arg0, idx @ abi.arg1
        let t0 @ abi.t0, r0 @ abi.ret0
        // idx * 48 = (idx << 5) + (idx << 4)
        t0 = idx
        t0 <<= 5
        r0 = idx
        r0 <<= 4
        r0 += t0
        r0 += toks
        ret
    end

align 4
hex_val:
    do portable
        let r0 @ abi.ret0
        r0 = -1
        ret
    end
