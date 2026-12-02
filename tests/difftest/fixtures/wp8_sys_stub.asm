// Self-contained portable sys stubs for WP8 difftest (uses wp8_kyogre_env.asm directly)
import "tests/difftest/fixtures/wp8_kyogre_env.asm" as kyogre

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
                // Lazy 4 MiB anonymous mmap arena when caller passes ST_ARENA_CUR == 0
                if_arch aarch64
                    mov x0, 0
                    movz x1, 0x40, lsl 16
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
                    mov esi, 0x400000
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

strlen:
    do portable
        let start @ abi.arg0, cursor @ abi.arg1, bv @ abi.arg2, res @ abi.ret0
        cursor = start
        bv:32 = mem8[cursor]
        while bv:32 ~= 0 do
            cursor += 1
            bv:32 = mem8[cursor]
        end
        cursor -= start
        res = cursor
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

strndup:
    do portable
        let src_in @ abi.arg0, len_in @ abi.arg1
        let src @ abi.s0, nlen @ abi.s1
        let a0 @ abi.arg0, r0 @ abi.ret0, idx @ abi.arg1, bv @ abi.arg2
        frame save abi.lr, abi.s0, abi.s1, align 16
            src = src_in
            nlen = len_in
            a0 = nlen
            a0 += 1
            invoke alloc
            idx = 0
            while idx <u nlen do
                bv:32 = mem8[src + idx]
                mem8[r0 + idx] = bv:32
                idx += 1
            end
            bv = 0
            mem8[r0 + nlen] = bv:32
        end
        ret
    end

// Stub path_normalize: identity return (sufficient for difftest; real path_normalize is already tested in WP1)
path_normalize:
    do portable
        let p @ abi.arg0, res @ abi.ret0
        res = p
        ret
    end

str_join_dot:
    do portable
        let a_in @ abi.arg0, b_in @ abi.arg1
        let sa @ abi.s0, sb @ abi.s1, la @ abi.s2, lb @ abi.s3
        let a0 @ abi.arg0, r0 @ abi.ret0, idx @ abi.arg1, bv @ abi.arg2, dst @ abi.arg3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            sa = a_in
            sb = b_in
            a0 = sa
            invoke strlen
            la = r0
            a0 = sb
            invoke strlen
            lb = r0
            a0 = la
            a0 += lb
            a0 += 2
            invoke alloc
            idx = 0
            while idx <u la do
                bv:32 = mem8[sa + idx]
                mem8[r0 + idx] = bv:32
                idx += 1
            end
            bv = '.'
            mem8[r0 + la] = bv:32
            dst = r0
            dst += la
            dst += 1
            idx = 0
            while idx <u lb do
                bv:32 = mem8[sb + idx]
                mem8[dst + idx] = bv:32
                idx += 1
            end
            bv = 0
            mem8[dst + lb] = bv:32
        end
        ret
    end

// write_file stub: copies buffer into ST_OUT_BUF[0..len] if ST_OUT_CAP >= len and returns 0
write_file:
    do portable
        let path_in @ abi.arg0, buf_in @ abi.arg1, len_in @ abi.arg2
        let dst @ abi.arg3, cap @ abi.arg4, idx @ abi.arg5, bv @ abi.t0, res @ abi.ret0
        dst = mem64[state + kyogre.ST_OUT_BUF]
        cap = mem64[state + kyogre.ST_OUT_CAP]
        if dst ~= 0 then
            if len_in <=u cap then
                idx = 0
                while idx <u len_in do
                    bv:32 = mem8[buf_in + idx]
                    mem8[dst + idx] = bv:32
                    idx += 1
                end
                mem64[state + kyogre.ST_OUT_LEN] = len_in
            end
        end
        res = 0
        ret
    end
