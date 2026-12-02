// Contracted portable mock of src/x86_simd.asm callees for WP15 difftest & contracts

ARO_INSN = 0
ARO_OP   = 8
ARO_MODE = 16
ARO_ES   = 24
ARO_MEM  = 32
ARO_RCLS = 40
ARO_MSZ  = 48
ARO_SIZE = 56

contract finish_cand
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end
contract apply_rm_op
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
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

// apply_rm_op(args: ApplyRmArgs*) -> status from mem[0] (0/1/2)
// Records op.XO_KIND at es[16] and expect_rcls at es[24] for observability (ASLR-independent).
apply_rm_op:
    do portable
        let args @ abi.arg0, op @ abi.arg1, es_p @ abi.arg2, tmp @ abi.arg3
        let r0 @ abi.ret0
        assert_distinct op, r0
        assert_distinct es_p, r0
        assert_distinct tmp, r0
        op = mem64[args + ARO_OP]
        es_p = mem64[args + ARO_ES]
        tmp = mem64[op + 0]
        mem64[es_p + 16] = tmp
        tmp = mem64[args + ARO_RCLS]
        mem64[es_p + 24] = tmp
        tmp = mem64[args + ARO_MEM]
        r0 = mem64[tmp + 0]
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
