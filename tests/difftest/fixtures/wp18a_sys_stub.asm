// Self-contained portable sys output stubs for WP18a difftest
// (out_push_byte, out_cstr, out_hex, out_hex_pad, out_dec)
import "tests/difftest/fixtures/wp18a_kyogre_env.asm" as kyogre

align 4
out_push_byte:
    do portable
        let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3
        buf = mem64[state + kyogre.ST_OUT_BUF]
        len = mem64[state + kyogre.ST_OUT_LEN]
        cap = mem64[state + kyogre.ST_OUT_CAP]
        if len <s cap then
            mem8[buf + len] = val
            len += 1
            mem64[state + kyogre.ST_OUT_LEN] = len
        end
        ret
    end

align 4
out_cstr:
    do portable
        let a0 @ abi.arg0, chr @ abi.arg1, ptr @ abi.s0
        frame save abi.lr, abi.s0, align 16
            ptr = a0
            chr = mem8[ptr]
            while chr ~= 0 do
                a0:32 = chr:32
                invoke out_push_byte
                ptr += 1
                chr = mem8[ptr]
            end
        end
        ret
    end

hex_digits: byte "0123456789abcdef"

align 4
out_hex:
    do portable
        let a0 @ abi.arg0, tbl @ abi.arg1, nib @ abi.arg2, bptr @ abi.arg3
        let val @ abi.s0, idx @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(buf: u8[24]), align 16
            val = a0
            a0:32 = '0'
            invoke out_push_byte
            a0:32 = 'x'
            invoke out_push_byte
            if val == 0 then
                a0:32 = '0'
                invoke out_push_byte
            else
                idx = 0
                addr.near @tbl, hex_digits
                addr_stack @bptr, frame.buf
                while val ~= 0 do
                    nib = val
                    nib &= 15
                    a0 = mem8[tbl + nib]
                    mem8[bptr + idx] = a0
                    idx += 1
                    val >>= 4
                end
                while idx >s 0 do
                    idx -= 1
                    addr_stack @bptr, frame.buf
                    a0 = mem8[bptr + idx]
                    invoke out_push_byte
                end
            end
        end
        ret
    end

align 4
out_hex_pad:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, tbl @ abi.arg2, nib @ abi.arg3, bptr @ abi.arg4
        let val @ abi.s0, width @ abi.s1, idx @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[24]), align 16
            val = a0
            width = a1
            idx = 0
            addr.near @tbl, hex_digits
            addr_stack @bptr, frame.buf
            while idx <s width do
                nib = val
                nib &= 15
                a0 = mem8[tbl + nib]
                mem8[bptr + idx] = a0
                idx += 1
                val >>= 4
            end
            while idx >s 0 do
                idx -= 1
                addr_stack @bptr, frame.buf
                a0 = mem8[bptr + idx]
                invoke out_push_byte
            end
        end
        ret
    end

align 4
out_dec:
    do portable
        let a0 @ abi.arg0, tmp @ abi.arg1, ten @ abi.arg3, rem @ abi.arg2, bptr @ abi.arg4
        let val @ abi.s0, idx @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(buf: u8[32]), align 16
            val = a0
            if val <s 0 then
                a0:32 = '-'
                invoke out_push_byte
                val = -val
            end
            if val == 0 then
                a0:32 = '0'
                invoke out_push_byte
            else
                idx = 0
                ten = 10
                addr_stack @bptr, frame.buf
                while val ~= 0 do
                    if_arch aarch64
                        udiv @tmp, @val, @ten
                        msub @rem, @tmp, @ten, @val
                        mov @val, @tmp
                    elseif_arch x86
                        mov rax, @val
                        xor edx, edx
                        div @ten
                        mov @val, rax
                        mov @rem, rdx
                    end
                    rem += '0'
                    mem8[bptr + idx] = rem
                    idx += 1
                end
                while idx >s 0 do
                    idx -= 1
                    addr_stack @bptr, frame.buf
                    a0 = mem8[bptr + idx]
                    invoke out_push_byte
                end
            end
        end
        ret
    end
