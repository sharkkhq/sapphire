// Reference AArch64 mock of pre-WP17 7-arg x86_simd.apply_rm_op for wp15_ref_a64.asm
align 4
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
