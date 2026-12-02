// WP0-A difftest fixture: exercises addr.near, addr_stack, invoke_ind through a
// function-pointer table, tail_invoke, and tail_invoke_ind.
// Signature: u64 dispatch_ind(u64 op, u64 a, u64 b)
//   op & 3 == 0: a + b
//   op & 3 == 1: a - b
//   op & 3 == 2: (a + 10) + b   (via tail_invoke op_add)
//   op & 3 == 3: a ^ (b + 100)  (via tail_invoke_ind @fn -> op_xor)

op_add:
    do portable
        let a @ abi.arg0, b @ abi.arg1, res @ abi.ret0
        b += a
        res = b
        ret
    end

op_sub:
    do portable
        let a @ abi.arg0, b @ abi.arg1, res @ abi.ret0
        a -= b
        res = a
        ret
    end

op_xor:
    do portable
        let a @ abi.arg0, b @ abi.arg1, res @ abi.ret0
        a ~= b
        res = a
        ret
    end

op_tail_add10:
    do portable
        let a @ abi.arg0
        a += 10
        tail_invoke op_add
    end

op_tail_ind:
    do portable
        let b @ abi.arg1, fn @ abi.t0
        b += 100
        addr.near @fn, op_xor
        tail_invoke_ind @fn
    end

dispatch_ind:
    do portable
        let op @ abi.arg0, a @ abi.arg1, b @ abi.arg2
        let tbl @ abi.t0, fn @ abi.t1, mask @ abi.arg3
        frame save abi.lr, locals(fn_tbl: u64[4]), align 16
            addr_stack @tbl, frame.fn_tbl
            addr.near @fn, op_add
            mem64[tbl] = fn
            addr.near @fn, op_sub
            mem64[tbl + 8] = fn
            addr.near @fn, op_tail_add10
            mem64[tbl + 16] = fn
            addr.near @fn, op_tail_ind
            mem64[tbl + 24] = fn

            mask = 3
            op &= mask
            fn = mem64[tbl + op * 8]
            op = a
            a = b
            invoke_ind @fn
        end
        ret
    end
