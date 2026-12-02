// Self-contained portable sys stubs for WP7 difftest (uses wp7_kyogre_env.asm directly)
import "tests/difftest/fixtures/wp7_kyogre_env.asm" as kyogre

align 4
alloc:
    do portable
        let sz_in @ abi.arg0
        let sz @ abi.s0, cur @ abi.arg1, next_p @ abi.arg2, endp @ abi.arg3
        let res @ abi.ret0
        frame save abi.s0
            sz = sz_in
            sz += 7
            sz &= -8
            cur = mem64[state + kyogre.ST_ARENA_CUR]
            if cur == 0 then
                // Lazy 2 MiB anonymous mmap arena when caller passes ST_ARENA_CUR == 0
                if_arch aarch64
                    mov x0, 0
                    movz x1, 0x20, lsl 16
                    mov x2, 3
                    mov x3, 0x22
                    mov x4, -1
                    mov x5, 0
                    mov x8, kyogre.SYS_MMAP
                    svc 0
                    mov @cur, x0
                elseif_arch x86
                    mov eax, kyogre.SYS_MMAP
                    xor edi, edi
                    mov esi, 0x200000
                    mov edx, 3
                    mov r10d, 0x22
                    mov r8, -1
                    xor r9d, r9d
                    syscall
                    mov @cur, rax
                end
                mem64[state + kyogre.ST_ARENA_CUR] = cur
            end
            next_p = cur
            next_p += sz
            mem64[state + kyogre.ST_ARENA_CUR] = next_p
            endp = cur
            while endp <u next_p do
                sz = 0
                mem64[endp] = sz
                endp += 8
            end
            res = cur
        end
        ret
    end

out_push_byte:
    do portable
        let bv @ abi.arg0, buf @ abi.arg1, len @ abi.arg2
        buf = mem64[state + kyogre.ST_OUT_BUF]
        len = mem64[state + kyogre.ST_OUT_LEN]
        mem8[buf + len] = bv:32
        len += 1
        mem64[state + kyogre.ST_OUT_LEN] = len
        ret
    end

out_push_u16:
    do portable
        let v @ abi.arg0, buf @ abi.arg1, len @ abi.arg2
        buf = mem64[state + kyogre.ST_OUT_BUF]
        len = mem64[state + kyogre.ST_OUT_LEN]
        mem8[buf + len] = v:32
        v >>= 8
        len += 1
        mem8[buf + len] = v:32
        len += 1
        mem64[state + kyogre.ST_OUT_LEN] = len
        ret
    end

out_push_u32:
    do portable
        let v @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cnt @ abi.arg3
        buf = mem64[state + kyogre.ST_OUT_BUF]
        len = mem64[state + kyogre.ST_OUT_LEN]
        cnt = 4
        repeat
            mem8[buf + len] = v:32
            v >>= 8
            len += 1
            cnt -= 1
        until cnt == 0
        mem64[state + kyogre.ST_OUT_LEN] = len
        ret
    end

out_push_u64:
    do portable
        let v @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cnt @ abi.arg3
        buf = mem64[state + kyogre.ST_OUT_BUF]
        len = mem64[state + kyogre.ST_OUT_LEN]
        cnt = 8
        repeat
            mem8[buf + len] = v:32
            v >>= 8
            len += 1
            cnt -= 1
        until cnt == 0
        mem64[state + kyogre.ST_OUT_LEN] = len
        ret
    end

out_bytes:
    do portable
        let src @ abi.arg0, n @ abi.arg1, buf @ abi.arg2, len @ abi.arg3, idx @ abi.arg4, bv @ abi.arg5
        buf = mem64[state + kyogre.ST_OUT_BUF]
        len = mem64[state + kyogre.ST_OUT_LEN]
        idx = 0
        while idx <u n do
            bv:32 = mem8[src + idx]
            mem8[buf + len] = bv:32
            len += 1
            idx += 1
        end
        mem64[state + kyogre.ST_OUT_LEN] = len
        ret
    end

out_fill:
    do portable
        let bv @ abi.arg0, n @ abi.arg1, buf @ abi.arg2, len @ abi.arg3, idx @ abi.arg4
        buf = mem64[state + kyogre.ST_OUT_BUF]
        len = mem64[state + kyogre.ST_OUT_LEN]
        idx = 0
        while idx <u n do
            mem8[buf + len] = bv:32
            len += 1
            idx += 1
        end
        mem64[state + kyogre.ST_OUT_LEN] = len
        ret
    end

diag_err:
    do portable
        let cnt @ abi.arg3
        cnt = mem64[state + kyogre.ST_ERR_COUNT]
        cnt += 1
        mem64[state + kyogre.ST_ERR_COUNT] = cnt
        ret
    end

streq:
    do portable
        let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3, res @ abi.ret0
        repeat
            ca:32 = mem8[a]
            cb:32 = mem8[b]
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

strcaseeq:
    do portable
        let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3, res @ abi.ret0
        repeat
            ca:32 = mem8[a]
            cb:32 = mem8[b]
            if ca:32 >=u 'A' then
                if ca:32 <=u 'Z' then
                    ca:32 += 32
                end
            end
            if cb:32 >=u 'A' then
                if cb:32 <=u 'Z' then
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

str_join_dot:
    do portable
        let a_in @ abi.arg0, b_in @ abi.arg1
        let a0 @ abi.arg0, r0 @ abi.ret0
        let dst @ abi.arg2, bv @ abi.arg3
        let sa @ abi.s0, sb @ abi.s1, outp @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            sa = a_in
            sb = b_in
            a0 = 128
            invoke alloc
            outp = r0
            dst = outp
            bv:32 = mem8[sa]
            while bv:32 ~= 0 do
                mem8[dst] = bv:32
                dst += 1
                sa += 1
                bv:32 = mem8[sa]
            end
            bv = '.'
            mem8[dst] = bv:32
            dst += 1
            repeat
                bv:32 = mem8[sb]
                mem8[dst] = bv:32
                dst += 1
                sb += 1
            until bv:32 == 0
            r0 = outp
        end
        ret
    end
