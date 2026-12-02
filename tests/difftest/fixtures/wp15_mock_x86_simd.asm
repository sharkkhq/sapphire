// Contracted portable mock of src/x86_simd.asm callees for WP15 difftest & contracts

contract finish_cand
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end
contract apply_rm_op
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg3, flags
    stack_max 0
    stack_net 0
end
contract disasm_simd_op
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

align 4
// finish_cand(es*, best*) -> (1, 1); copies es[0..64] into best[0..64]
finish_cand:
    do portable
        let es_p @ abi.arg0, best @ abi.arg1, tmp @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        assert_distinct best, r0
        assert_distinct tmp, r0
        assert_distinct tmp, r1
        tmp = mem64[es_p + 0]
        mem64[best + 0] = tmp
        tmp = mem64[es_p + 8]
        mem64[best + 8] = tmp
        tmp = mem64[es_p + 16]
        mem64[best + 16] = tmp
        tmp = mem64[es_p + 24]
        mem64[best + 24] = tmp
        tmp = mem64[es_p + 32]
        mem64[best + 32] = tmp
        tmp = mem64[es_p + 40]
        mem64[best + 40] = tmp
        tmp = mem64[es_p + 48]
        mem64[best + 48] = tmp
        tmp = mem64[es_p + 56]
        mem64[best + 56] = tmp
        r0 = 1
        r1 = 1
        ret
    end

// apply_rm_op(insn*, op*, mode, es*, mem*, expect_rcls) -> status from mem[0] (0/1/2)
// Records op.XO_KIND at es[16] and expect_rcls at es[24] for observability (ASLR-independent).
apply_rm_op:
    do portable
        let op @ abi.arg1, es_p @ abi.arg3, mem @ abi.arg4, rcls @ abi.arg5
        let r0 @ abi.ret0
        r0 = mem64[op + 0]
        mem64[es_p + 16] = r0
        mem64[es_p + 24] = rcls
        r0 = mem64[mem + 0]
        ret
    end

// disasm_simd_op(dc*, map, pp, op, is_vex) -> 1 if op==0x58 (emits "simd_mock"), else 0
disasm_simd_op:
    do portable
        let a0 @ abi.arg0, a3 @ abi.arg3, r0 @ abi.ret0
        frame save abi.lr, align 16
            if a3 == 0x58 then
                addr.near @a0, .s_simd
                invoke sys.out_cstr
                r0 = 1
            else
                r0 = 0
            end
        end
        ret
    end
.s_simd: byte "simd_mock",0
