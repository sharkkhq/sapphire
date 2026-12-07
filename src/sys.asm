// System runtime, bump allocator, I/O, formatting, strings, paths, diagnostics

contract exit
    inputs    abi.arg0
    clobbers  abi.syscall_clobbers
    noreturn
end
contract write_fd
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t1, abi.syscall_clobbers, flags
    stack_max 64
    stack_net 0
end
contract write_cstr
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, abi.syscall_clobbers, flags
    stack_max 96
    stack_net 0
end
contract write_dec
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 128
    stack_net 0
end
contract diag_err
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 176
    stack_net 0
end
contract read_file
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 320
    stack_net 0
end
contract write_file
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 112
    stack_net 0
end
contract file_exists
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end
contract getcwd
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end
contract readlink_exe
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end
contract canon_path
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 272
    stack_net 0
end
contract out_overflow_fatal
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, abi.syscall_clobbers, flags
    noreturn
end

contract alloc
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 112
    stack_net 0
end
contract strlen
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract dep_record
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 272
    stack_net 0
end
contract out_push_byte
    inputs    abi.arg0, state
    clobbers  abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end
contract out_push_u16
    inputs    abi.arg0, state
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end
contract out_push_u32
    inputs    abi.arg0, state
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end
contract out_push_u64
    inputs    abi.arg0, state
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end
contract out_bytes
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end
contract out_fill
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract out_cstr
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 48
    stack_net 0
end
contract out_hex
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 80
    stack_net 0
end
contract out_hex_raw
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 64
    stack_net 0
end
contract out_hex_pad
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 48
    stack_net 0
end
contract out_dec
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
contract out_shex
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 96
    stack_net 0
end
contract streq
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end
contract tolower_char
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 0
    stack_net 0
end
contract strcaseeq
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end
contract strndup
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 144
    stack_net 0
end
contract strdup_lower
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 144
    stack_net 0
end
contract is_ident_start
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end
contract is_ident_char
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end
contract is_valid_ident
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 48
    stack_net 0
end
contract parse_u64
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end
contract path_dirname
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 176
    stack_net 0
end
contract path_join
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 192
    stack_net 0
end
contract path_module_name
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 176
    stack_net 0
end
contract path_normalize
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 224
    stack_net 0
end
contract i128_fits_signed
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end
contract i128_fits_unsigned
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end
contract i128_fits_data_width
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end
contract str_join_dot
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 160
    stack_net 0
end
contract str_has_char
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract i128_cmp
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end
contract parse_i64
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 48
    stack_net 0
end

align 4
// exit(arg0=code)
exit:
    do
        let code @ abi.arg0
        if_abi darwin_a64
            mov x16, kyogre.SYS_EXIT
            svc 0x80
        elseif_arch aarch64
            mov x8, kyogre.SYS_EXIT
            svc 0
        elseif_arch x86
            mov eax, kyogre.SYS_EXIT
            syscall
        end
    end

// alloc(arg0=size) -> ret0=zeroed 8-byte aligned pointer
alloc:
    do
        let sz @ abi.arg0, cur @ abi.arg1, next @ abi.arg2, endp @ abi.arg3
        let res @ abi.ret0
        sz += 7
        sz &= ~7
        if sz == 0 then
            sz = 8
        end
        cur = mem64[state + kyogre.ST_ARENA_CUR]
        next = cur
        next += sz
        endp = mem64[state + kyogre.ST_ARENA_END]
        if next >s endp then
            sz = 2
            addr.near @cur, .s_oom
            invoke write_cstr
            sz = 2
            tail_invoke exit
        end
        mem64[state + kyogre.ST_ARENA_CUR] = next
        res = cur
        ret
    end
.s_oom: byte "fatal: out of arena memory\n", 0

align 4
// write_fd(arg0=fd, arg1=buf, arg2=len) -> ret0=0 on complete write, -1 on error
write_fd:
    do
        let fd @ abi.s0, buf @ abi.s1, rem @ abi.s2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, nw @ abi.ret0
        frame save abi.s0, abi.s1, abi.s2, align 16
            fd = a0
            buf = a1
            rem = a2
            nw = 0
            while rem ~= 0 do
                a0 = fd
                a1 = buf
                a2 = rem
                if_abi darwin_a64
                    mov x16, kyogre.SYS_WRITE
                    svc 0x80
                    b.cc .wfd_ok
                    neg x0, x0
                .wfd_ok:
                elseif_arch aarch64
                    mov x8, kyogre.SYS_WRITE
                    svc 0
                elseif_arch x86
                    mov eax, kyogre.SYS_WRITE
                    syscall
                end
                if nw <=s 0 then
                    a3 = -4
                    if nw == a3 then
                        continue
                    end
                    nw = -1
                    break
                end
                buf += nw
                rem -= nw
            end
            if rem == 0 then
                nw = 0
            end
        end
        ret
    end

// strlen(arg0=s) -> ret0=len
strlen:
    do
        let start @ abi.arg0, cursor @ abi.arg1, byte_val @ abi.arg2
        let result @ abi.ret0
        cursor = start
        byte_val = mem8[cursor]
        if byte_val ~= 0 then
            repeat
                cursor += 1
                byte_val = mem8[cursor]
            until byte_val == 0
        end
        cursor -= start
        result = cursor
        ret
    end

// write_cstr(arg0=fd, arg1=cstr)
write_cstr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
        let fd @ abi.s0, str_p @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            fd = a0
            str_p = a1
            a0 = str_p
            invoke strlen
            a2 = res
            a0 = fd
            a1 = str_p
            invoke write_fd
        end
        ret
    end

// write_dec(arg0=fd, arg1=signed i64)
write_dec:
    do
        let fd @ abi.s0
        let a0 @ abi.arg0, val @ abi.arg1, rem @ abi.arg2
        let ptr @ abi.arg4, end_p @ abi.arg5, q @ abi.ret0
        let ten @ abi.t0, is_neg @ abi.t1
        assert_distinct val, q
        assert_distinct val, rem
        assert_distinct ten, q
        assert_distinct ten, rem
        assert_distinct ptr, q
        assert_distinct ptr, rem
        assert_distinct end_p, q
        assert_distinct end_p, rem
        assert_distinct is_neg, q
        assert_distinct is_neg, rem
        frame save abi.lr, abi.s0, locals(buf: u8[33]), align 16
            fd = a0
            addr_stack @ptr, frame.buf + 32
            end_p = ptr
            is_neg = 0
            if val <s 0 then
                val = -val
                is_neg = 1
            end
            ten = 10
            repeat
                if_arch aarch64
                    udiv @q, @val, @ten
                    msub @rem, @q, @ten, @val
                elseif_arch x86
                    mov rax, @val
                    xor edx, edx
                    div @ten
                end
                rem:32 += '0'
                ptr -= 1
                mem8[ptr] = rem
                val = q
            until val == 0
            if is_neg ~= 0 then
                rem:32 = '-'
                ptr -= 1
                mem8[ptr] = rem
            end
            a0 = fd
            val = ptr
            end_p -= ptr
            rem = end_p
            invoke write_fd
        end
        ret
    end

// dep_record(arg0=path) — records a read input file path (normalized + deduplicated) for --depfile
dep_record:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, tmp @ abi.arg2, idx @ abi.t0, new_list @ abi.t1
        let res @ abi.ret0
        let norm @ abi.s0, list @ abi.s1, len @ abi.s2, i @ abi.s3, cap @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            invoke path_normalize
            norm = res
            list = mem64[state + kyogre.ST_DEP_LIST]
            len = mem64[state + kyogre.ST_DEP_LEN]
            i = 0
            while i <s len do
                a0 = norm
                a1 = mem64[list + i * 8]
                invoke streq
                if res ~= 0 then
                    break
                end
                i += 1
            end
            if i >=s len then
                cap = mem64[state + kyogre.ST_DEP_CAP]
                if len >=s cap then
                    if cap == 0 then
                        cap = 256
                    else
                        cap <<= 1
                    end
                    a0 = cap
                    a0 <<= 3
                    invoke alloc
                    new_list = res
                    idx = 0
                    while idx <s len do
                        tmp = mem64[list + idx * 8]
                        mem64[new_list + idx * 8] = tmp
                        idx += 1
                    end
                    list = new_list
                    mem64[state + kyogre.ST_DEP_LIST] = list
                    mem64[state + kyogre.ST_DEP_CAP] = cap
                end
                mem64[list + len * 8] = norm
                len += 1
                mem64[state + kyogre.ST_DEP_LEN] = len
            end
        end
        ret
    end

// read_file(arg0=path) -> ret0=buf (NUL terminated, 0 on error), ret1=len
read_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res0 @ abi.ret0, res1 @ abi.ret1
        let fd @ abi.s0, max_sz @ abi.s1, buf @ abi.s2, total @ abi.s3, path @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            path = a0
            if_abi darwin_a64
                mov x1, @path
                mov x0, kyogre.AT_FDCWD
                mov x2, kyogre.O_RDONLY
                mov x3, 0
                mov x16, kyogre.SYS_OPENAT
                svc 0x80
                b.cc .rf_o_ok
                neg x0, x0
            .rf_o_ok:
            elseif_arch aarch64
                mov x1, @path
                mov x0, kyogre.AT_FDCWD
                mov x2, kyogre.O_RDONLY
                mov x3, 0
                mov x8, kyogre.SYS_OPENAT
                svc 0
            elseif_arch x86
                mov rdi, kyogre.AT_FDCWD
                mov rsi, @path
                mov edx, kyogre.O_RDONLY
                xor r10d, r10d
                mov eax, kyogre.SYS_OPENAT
                syscall
            end
            if res0 <s 0 then
                res0 = 0
                res1 = 0
            else
                fd = res0
                movi @max_sz, 16 * 1024 * 1024
                buf = mem64[state + kyogre.ST_ARENA_CUR]
                a3 = mem64[state + kyogre.ST_ARENA_END]
                a2 = buf
                a2 += max_sz
                if a2 >s a3 then
                    if_abi darwin_a64
                        mov x0, @fd
                        mov x16, kyogre.SYS_CLOSE
                        svc 0x80
                    elseif_arch aarch64
                        mov x0, @fd
                        mov x8, kyogre.SYS_CLOSE
                        svc 0
                    elseif_arch x86
                        mov rdi, @fd
                        mov eax, kyogre.SYS_CLOSE
                        syscall
                    end
                    res0 = 0
                    res1 = 0
                else
                    total = 0
                    while total <s max_sz do
                        a2 = max_sz
                        a2 -= total
                        a1 = buf
                        a1 += total
                        if_abi darwin_a64
                            mov x0, @fd
                            mov x16, kyogre.SYS_READ
                            svc 0x80
                            b.cc .rf_r_ok
                            neg x0, x0
                        .rf_r_ok:
                        elseif_arch aarch64
                            mov x0, @fd
                            mov x8, kyogre.SYS_READ
                            svc 0
                        elseif_arch x86
                            mov rdi, @fd
                            mov eax, kyogre.SYS_READ
                            syscall
                        end
                        if res0 == 0 then
                            break
                        end
                        if res0 <s 0 then
                            a3 = -4
                            if res0 == a3 then
                                continue
                            end
                            total = max_sz
                            break
                        end
                        total += res0
                    end
                    if total >=s max_sz then
                        if_abi darwin_a64
                            mov x0, @fd
                            mov x16, kyogre.SYS_CLOSE
                            svc 0x80
                        elseif_arch aarch64
                            mov x0, @fd
                            mov x8, kyogre.SYS_CLOSE
                            svc 0
                        elseif_arch x86
                            mov rdi, @fd
                            mov eax, kyogre.SYS_CLOSE
                            syscall
                        end
                        res0 = 0
                        res1 = 0
                    else
                        a0 = 0
                        mem8[buf + total] = a0
                        // Advance arena by (total + 1) aligned to 8
                        a0 = total
                        a0 += 8
                        a0 &= ~7
                        a0 += buf
                        mem64[state + kyogre.ST_ARENA_CUR] = a0
                        if_abi darwin_a64
                            mov x0, @fd
                            mov x16, kyogre.SYS_CLOSE
                            svc 0x80
                        elseif_arch aarch64
                            mov x0, @fd
                            mov x8, kyogre.SYS_CLOSE
                            svc 0
                        elseif_arch x86
                            mov rdi, @fd
                            mov eax, kyogre.SYS_CLOSE
                            syscall
                        end
                        a0 = mem64[state + kyogre.ST_DEP_PATH]
                        if a0 ~= 0 then
                            a0 = path
                            invoke dep_record
                        end
                        res0 = buf
                        res1 = total
                    end
                end
            end
        end
        ret
    end

// write_file(arg0=path, arg1=buf, arg2=len) -> ret0=0 on success, -1 on error
write_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
        let fd @ abi.s0, buf @ abi.s1, len @ abi.s2, wrc @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            buf = a1
            len = a2
            if_abi darwin_a64
                mov x1, x0
                mov x0, kyogre.AT_FDCWD
                mov x2, kyogre.O_WRCREAT
                mov x3, 0x1a4
                mov x16, kyogre.SYS_OPENAT
                svc 0x80
                b.cc .wf_o_ok
                neg x0, x0
            .wf_o_ok:
            elseif_arch aarch64
                mov x1, x0
                mov x0, kyogre.AT_FDCWD
                mov x2, kyogre.O_WRCREAT
                mov x3, 0x1a4
                mov x8, kyogre.SYS_OPENAT
                svc 0
            elseif_arch x86
                mov rsi, rdi
                mov rdi, kyogre.AT_FDCWD
                mov edx, kyogre.O_WRCREAT
                mov r10d, 0x1a4
                mov eax, kyogre.SYS_OPENAT
                syscall
            end
            if res <s 0 then
                res = -1
            else
                fd = res
                a0 = fd
                a1 = buf
                a2 = len
                invoke write_fd
                wrc = res
                if_abi darwin_a64
                    mov x0, @fd
                    mov x16, kyogre.SYS_CLOSE
                    svc 0x80
                    b.cc .wf_c_ok
                    neg x0, x0
                .wf_c_ok:
                elseif_arch aarch64
                    mov x0, @fd
                    mov x8, kyogre.SYS_CLOSE
                    svc 0
                elseif_arch x86
                    mov rdi, @fd
                    mov eax, kyogre.SYS_CLOSE
                    syscall
                end
                if wrc ~= 0 then
                    res = -1
                elseif res <s 0 then
                    res = -1
                else
                    res = 0
                end
            end
        end
        ret
    end

// file_exists(arg0=path) -> ret0=1 if exists (F_OK), 0 otherwise
file_exists:
    do
        let res @ abi.ret0
        if_abi darwin_a64
            mov x1, x0
            mov x0, kyogre.AT_FDCWD
            mov x2, 0
            mov x3, 0
            mov x16, kyogre.SYS_FACCESSAT
            svc 0x80
            b.cc .fe_ok
            neg x0, x0
        .fe_ok:
        elseif_arch aarch64
            mov x1, x0
            mov x0, kyogre.AT_FDCWD
            mov x2, 0
            mov x3, 0
            mov x8, kyogre.SYS_FACCESSAT
            svc 0
        elseif_arch x86
            mov rsi, rdi
            mov rdi, kyogre.AT_FDCWD
            xor edx, edx
            xor r10d, r10d
            mov eax, kyogre.SYS_FACCESSAT
            syscall
        end
        if res == 0 then
            res = 1
        else
            res = 0
        end
        ret
    end

// getcwd() -> ret0=arena C string of CWD, or 0 on error
getcwd:
if_abi darwin_a64
    ldr x9, [x28, kyogre.ST_ARENA_CUR]
    ldr x2, [x28, kyogre.ST_ARENA_END]
    add x1, x9, 4096
    cmp x1, x2
    b.gt .gcwd_fail
    mov x0, kyogre.AT_FDCWD
    adr x1, .s_dot
    mov x2, kyogre.O_RDONLY
    mov x3, 0
    mov x16, kyogre.SYS_OPENAT
    svc 0x80
    b.cs .gcwd_fail
    mov x10, x0
    mov x1, kyogre.F_GETPATH
    mov x2, x9
    mov x16, kyogre.SYS_FCNTL
    svc 0x80
    cset x3, cs
    mov x0, x10
    mov x16, kyogre.SYS_CLOSE
    svc 0x80
    cbnz x3, .gcwd_fail
    mov x1, 0
.gcwd_len:
    ldrb w2, [x9, x1]
    add x1, x1, 1
    cbnz w2, .gcwd_len
    add x1, x1, 7
    and x1, x1, ~7
    add x1, x9, x1
    str x1, [x28, kyogre.ST_ARENA_CUR]
    mov x0, x9
    ret
.gcwd_fail:
    mov x0, 0
    ret
.s_dot: byte ".", 0
align 4
else
    do
        let buf @ abi.arg0, sz @ abi.arg1, end_p @ abi.arg2, res @ abi.ret0
        buf = mem64[state + kyogre.ST_ARENA_CUR]
        end_p = mem64[state + kyogre.ST_ARENA_END]
        movi @sz, 4096
        sz += buf
        if sz >s end_p then
            res = 0
            ret
        end
        if_arch aarch64
            mov x1, 4096
            mov x8, kyogre.SYS_GETCWD
            svc 0
        elseif_arch x86
            mov esi, 4096
            mov eax, kyogre.SYS_GETCWD
            syscall
        end
        if res <=s 0 then
            res = 0
            ret
        end
        end_p = mem64[state + kyogre.ST_ARENA_CUR]
        sz = res
        sz += 7
        sz &= ~7
        sz += end_p
        mem64[state + kyogre.ST_ARENA_CUR] = sz
        res = end_p
        ret
    end
end

// readlink_exe() -> ret0=arena C string of executable path, or 0 on error
readlink_exe:
if_abi darwin_a64
    ldr x9, [x28, kyogre.ST_ARENA_CUR]
    ldr x2, [x28, kyogre.ST_ARENA_END]
    add x1, x9, 4096
    cmp x1, x2
    b.gt .rlexe_fail
    mov x16, kyogre.SYS_GETPID
    svc 0x80
    mov x1, x0
    mov x0, kyogre.PROC_INFO_CALL_PIDINFO
    mov x2, kyogre.PROC_PIDPATHINFO
    mov x3, 0
    mov x4, x9
    mov x5, 4096
    mov x16, kyogre.SYS_PROC_INFO
    svc 0x80
    b.cs .rlexe_fail
    mov x1, 0
.rlexe_len:
    ldrb w2, [x9, x1]
    add x1, x1, 1
    cbnz w2, .rlexe_len
    cmp x1, 1
    b.le .rlexe_fail
    add x1, x1, 7
    and x1, x1, ~7
    add x1, x9, x1
    str x1, [x28, kyogre.ST_ARENA_CUR]
    mov x0, x9
    ret
.rlexe_fail:
    mov x0, 0
    ret
else
    do
        let p @ abi.arg1, buf @ abi.arg2, end_p @ abi.arg3, res @ abi.ret0
        buf = mem64[state + kyogre.ST_ARENA_CUR]
        end_p = mem64[state + kyogre.ST_ARENA_END]
        movi @p, 4096
        p += buf
        if p >s end_p then
            res = 0
            ret
        end
        addr.near @p, .s_proc_self_exe
        if_arch aarch64
            mov x0, kyogre.AT_FDCWD
            mov x3, 4095
            mov x8, kyogre.SYS_READLINKAT
            svc 0
        elseif_arch x86
            mov rdi, kyogre.AT_FDCWD
            mov r10d, 4095
            mov eax, kyogre.SYS_READLINKAT
            syscall
        end
        if res <=s 0 then
            res = 0
            ret
        end
        if res >=s 4095 then
            res = 0
            ret
        end
        buf = mem64[state + kyogre.ST_ARENA_CUR]
        p = 0
        mem8[buf + res] = p
        p = res
        p += 8
        p &= ~7
        p += buf
        mem64[state + kyogre.ST_ARENA_CUR] = p
        res = buf
        ret
    end
.s_proc_self_exe: byte "/proc/self/exe", 0
align 4
end

// canon_path(arg0=path) -> ret0=canonical deduplication path (relative if inside CWD, else normalized abs)
canon_path:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let c0 @ abi.arg2, c1 @ abi.arg3, idx @ abi.arg4
        let p_in @ abi.s0, cwd @ abi.s1, norm @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            p_in = a0
            invoke getcwd
            cwd = res
            if cwd == 0 then
                a0 = p_in
                invoke path_normalize
            else
                c0 = mem8[p_in]
                if c0:32 == '/' then
                    a0 = p_in
                else
                    a0 = cwd
                    a1 = p_in
                    invoke path_join
                    a0 := res
                end
                invoke path_normalize
                norm = res

                idx = 0
                repeat
                    c1 = mem8[cwd + idx]
                    if c1:32 == 0 then
                        c0 = mem8[norm + idx]
                        if c0:32 == 0 then
                            addr.near @res, .s_canon_dot
                            break
                        end
                        if c0:32 == '/' then
                            idx += 1
                            c0 = mem8[norm + idx]
                            if c0:32 ~= 0 then
                                res = norm
                                res += idx
                                break
                            end
                        end
                        res = norm
                        break
                    end
                    c0 = mem8[norm + idx]
                    if c0:32 ~= c1:32 then
                        res = norm
                        break
                    end
                    idx += 1
                until idx <s 0
            end
        end
        ret
    end
.s_canon_dot: byte ".", 0
align 4

// ---- Output Buffer Helpers (ST_OUT_BUF / ST_OUT_LEN) ----

out_overflow_fatal:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        a0 = 2
        addr.near @a1, .s_out_ovf
        a2 = 39
        if_abi darwin_a64
            mov x16, kyogre.SYS_WRITE
            svc 0x80
        elseif_arch aarch64
            mov x8, kyogre.SYS_WRITE
            svc 0
        elseif_arch x86
            mov eax, kyogre.SYS_WRITE
            syscall
        end
        a0 = 2
        tail_invoke exit
    end
.s_out_ovf: byte "fatal: output buffer capacity exceeded\n", 0

align 4
// out_push_byte(arg0=byte)
out_push_byte:
    do
        let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3
        buf = mem64[state + kyogre.ST_OUT_BUF]
        len = mem64[state + kyogre.ST_OUT_LEN]
        cap = mem64[state + kyogre.ST_OUT_CAP]
        if len >=s cap then
            tail_invoke out_overflow_fatal
        end
        mem8[buf + len] = val
        len += 1
        mem64[state + kyogre.ST_OUT_LEN] = len
        ret
    end

// out_push_u16(arg0=val) — direct little-endian 16-bit leaf store
out_push_u16:
    do
        let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3, next @ abi.arg4
        buf = mem64[state + kyogre.ST_OUT_BUF]
        len = mem64[state + kyogre.ST_OUT_LEN]
        cap = mem64[state + kyogre.ST_OUT_CAP]
        next = len
        next += 2
        if next >s cap then
            tail_invoke out_overflow_fatal
        end
        mem16[buf + len] = val:32
        mem64[state + kyogre.ST_OUT_LEN] = next
        ret
    end

// out_push_u32(arg0=val) — direct little-endian 32-bit leaf store
out_push_u32:
    do
        let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3, next @ abi.arg4
        buf = mem64[state + kyogre.ST_OUT_BUF]
        len = mem64[state + kyogre.ST_OUT_LEN]
        cap = mem64[state + kyogre.ST_OUT_CAP]
        next = len
        next += 4
        if next >s cap then
            tail_invoke out_overflow_fatal
        end
        mem32[buf + len] = val:32
        mem64[state + kyogre.ST_OUT_LEN] = next
        ret
    end

// out_push_u64(arg0=val) — direct little-endian 64-bit leaf store
out_push_u64:
    do
        let val @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3, next @ abi.arg4
        buf = mem64[state + kyogre.ST_OUT_BUF]
        len = mem64[state + kyogre.ST_OUT_LEN]
        cap = mem64[state + kyogre.ST_OUT_CAP]
        next = len
        next += 8
        if next >s cap then
            tail_invoke out_overflow_fatal
        end
        mem64[buf + len] = val
        mem64[state + kyogre.ST_OUT_LEN] = next
        ret
    end

// out_bytes(arg0=ptr, arg1=len) — 8-byte word-wide copy + byte tail
out_bytes:
    do
        let src @ abi.arg0, cnt @ abi.arg1, dst @ abi.arg2, cur @ abi.arg3
        let cap @ abi.arg4, end_len @ abi.arg5
        dst = mem64[state + kyogre.ST_OUT_BUF]
        cur = mem64[state + kyogre.ST_OUT_LEN]
        cap = mem64[state + kyogre.ST_OUT_CAP]
        end_len = cur
        end_len += cnt
        if end_len >s cap then
            tail_invoke out_overflow_fatal
        end
        dst += cur
        while cnt >=u 8 do
            cap = mem64[src]
            mem64[dst] = cap
            src += 8
            dst += 8
            cnt -= 8
        end
        while cnt ~= 0 do
            cap = mem8[src]
            mem8[dst] = cap
            src += 1
            dst += 1
            cnt -= 1
        end
        mem64[state + kyogre.ST_OUT_LEN] = end_len
        ret
    end

// out_fill(arg0=byte, arg1=count) — 8-byte word-wide fill + byte tail
out_fill:
    do
        let b @ abi.arg0, cnt @ abi.arg1, dst @ abi.arg2, cur @ abi.arg3
        let wfill @ abi.arg4, end_len @ abi.arg5, tmp @ abi.t0
        dst = mem64[state + kyogre.ST_OUT_BUF]
        cur = mem64[state + kyogre.ST_OUT_LEN]
        wfill = mem64[state + kyogre.ST_OUT_CAP]
        end_len = cur
        end_len += cnt
        if end_len >s wfill then
            tail_invoke out_overflow_fatal
        end
        dst += cur
        b &= 0xff
        wfill = b
        wfill <<= 8
        wfill |= b
        tmp = wfill
        tmp <<= 16
        wfill |= tmp
        tmp = wfill
        tmp <<= 32
        wfill |= tmp
        while cnt >=u 8 do
            mem64[dst] = wfill
            dst += 8
            cnt -= 8
        end
        while cnt ~= 0 do
            mem8[dst] = b
            dst += 1
            cnt -= 1
        end
        mem64[state + kyogre.ST_OUT_LEN] = end_len
        ret
    end

// out_cstr(arg0=cstr)
out_cstr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let saved @ abi.s0
        frame save abi.lr, abi.s0, align 16
            saved = a0
            invoke strlen
            a1 = res
            a0 = saved
            invoke out_bytes
        end
        ret
    end

// out_hex(arg0=u64 val) — prints "0x..." lowercase minimal hex
out_hex:
    do
        let a0 @ abi.arg0, saved @ abi.s0
        frame save abi.lr, abi.s0, align 16
            saved = a0
            a0:32 = '0'
            invoke out_push_byte
            a0:32 = 'x'
            invoke out_push_byte
            a0 = saved
            invoke out_hex_raw
        end
        ret
    end

// out_hex_raw(arg0=u64 val) — minimal hex without 0x prefix
out_hex_raw:
    do
        let val @ abi.arg0, ptr @ abi.arg1, end_p @ abi.arg2
        let tbl @ abi.arg3, nib @ abi.arg4, c @ abi.arg5
        frame save abi.lr, locals(buf: u8[33]), align 16
            addr_stack @ptr, frame.buf + 32
            end_p = ptr
            addr.near @tbl, hex_digits
            repeat
                nib = val
                nib &= 15
                c = mem8[tbl + nib]
                ptr -= 1
                mem8[ptr] = c
                val >>= 4
            until val == 0
            val = ptr
            end_p -= ptr
            ptr = end_p
            invoke out_bytes
        end
        ret
    end

// out_hex_pad(arg0=u64 val, arg1=width nibbles)
out_hex_pad:
    do
        let val @ abi.s0, rem @ abi.s1
        let a0 @ abi.arg0, a1 @ abi.arg1, tbl @ abi.arg2
        let sh @ abi.arg3, nib @ abi.arg4
        frame save abi.lr, abi.s0, abi.s1, align 16
            val = a0
            rem = a1
            if rem ~= 0 then
                repeat
                    rem -= 1
                    sh = rem
                    sh <<= 2
                    if_arch aarch64
                        lsr @nib, @val, @sh
                    elseif_arch x86
                        mov @nib, @val
                        shr @nib, cl
                    end
                    nib &= 15
                    addr.near @tbl, hex_digits
                    a0 = mem8[tbl + nib]
                    invoke out_push_byte
                until rem == 0
            end
        end
        ret
    end

// out_dec(arg0=signed i64)
out_dec:
    do
        let a0 @ abi.arg0, val @ abi.arg1, rem @ abi.arg2
        let ptr @ abi.arg4, end_p @ abi.arg5, q @ abi.ret0
        let ten @ abi.t0, is_neg @ abi.t1
        assert_distinct val, q
        assert_distinct val, rem
        assert_distinct ten, q
        assert_distinct ten, rem
        assert_distinct ptr, q
        assert_distinct ptr, rem
        assert_distinct end_p, q
        assert_distinct end_p, rem
        assert_distinct is_neg, q
        assert_distinct is_neg, rem
        frame save abi.lr, locals(buf: u8[33]), align 16
            val = a0
            addr_stack @ptr, frame.buf + 32
            end_p = ptr
            is_neg = 0
            if val <s 0 then
                val = -val
                is_neg = 1
            end
            ten = 10
            repeat
                if_arch aarch64
                    udiv @q, @val, @ten
                    msub @rem, @q, @ten, @val
                elseif_arch x86
                    mov rax, @val
                    xor edx, edx
                    div @ten
                end
                rem:32 += '0'
                ptr -= 1
                mem8[ptr] = rem
                val = q
            until val == 0
            if is_neg ~= 0 then
                rem:32 = '-'
                ptr -= 1
                mem8[ptr] = rem
            end
            a0 = ptr
            end_p -= ptr
            val = end_p
            invoke out_bytes
        end
        ret
    end

// out_shex(arg0=signed i64) — prints -0x... if negative, else 0x...
out_shex:
    do
        let a0 @ abi.arg0, saved @ abi.s0
        frame save abi.lr, abi.s0, align 16
            saved = a0
            if saved <s 0 then
                a0:32 = '-'
                invoke out_push_byte
                saved = -saved
            end
            a0 = saved
            invoke out_hex
        end
        ret
    end

hex_digits: byte "0123456789abcdef"

align 4
// ---- String Helpers ----

// streq(arg0=a, arg1=b) -> ret0=1 if equal, 0 otherwise
streq:
    do
        let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
        let result @ abi.ret0
        ca = mem8[a]
        cb = mem8[b]
        if ca:32 ~= cb:32 then
            result = 0
            ret
        end
        if ca:32 == 0 then
            result = 1
            ret
        end
        if a == b then
            result = 1
            ret
        end
        b -= a
        repeat
            a += 1
            ca = mem8[a]
            cb = mem8[a + b]
            if ca:32 ~= cb:32 then
                result = 0
                ret
            end
        until ca:32 == 0
        result = 1
        ret
    end

// tolower_char(arg0=c) -> ret0=c
tolower_char:
    do
        let c @ abi.arg0, res @ abi.ret0
        if c:32 >=s 'A' then
            if c:32 <=s 'Z' then
                c:32 += 32
            end
        end
        res := c
        ret
    end

// strcaseeq(arg0=a, arg1=b) -> ret0=1 if ASCII case-insensitive equal, 0 otherwise
strcaseeq:
    do
        let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
        let res @ abi.ret0
        if a == b then
            res = 1
            ret
        end
        b -= a
        repeat
            ca = mem8[a]
            cb = mem8[a + b]
            if ca:32 ~= cb:32 then
                cb:32 ~= ca:32
                if cb:32 ~= 0x20 then
                    res = 0
                    ret
                end
                cb:32 |= ca:32
                cb:32 -= 'a'
                if cb:32 >=u 26 then
                    res = 0
                    ret
                end
            end
            a += 1
        until ca:32 == 0
        res = 1
        ret
    end

// strndup(arg0=src, arg1=len) -> ret0=new NUL-terminated string (8-byte word-wide copy)
strndup:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, tmp @ abi.arg2, res @ abi.ret0
        let src @ abi.s0, len @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            src = a0
            len = a1
            a0 = len
            a0 += 1
            invoke alloc
            a1 = res
            while len >=u 8 do
                tmp = mem64[src]
                mem64[a1] = tmp
                src += 8
                a1 += 8
                len -= 8
            end
            while len ~= 0 do
                tmp = mem8[src]
                mem8[a1] = tmp
                src += 1
                a1 += 1
                len -= 1
            end
            tmp = 0
            mem8[a1] = tmp
        end
        ret
    end

// strdup_lower(arg0=src) -> ret0=new lowercased NUL-terminated string
strdup_lower:
    do
        let a0 @ abi.arg0, p @ abi.arg1, c @ abi.arg2, res @ abi.ret0
        let src @ abi.s0, len @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            src = a0
            invoke strlen
            len = res
            a0 = len
            a0 += 1
            invoke alloc
            p = res
            while len ~= 0 do
                c = mem8[src]
                if c:32 >=s 'A' then
                    if c:32 <=s 'Z' then
                        c:32 += 32
                    end
                end
                mem8[p] = c
                src += 1
                p += 1
                len -= 1
            end
            c = 0
            mem8[p] = c
        end
        ret
    end

// is_ident_start(arg0=c) -> ret0=1/0
is_ident_start:
    do
        let c @ abi.arg0, res @ abi.ret0
        if c:32 == '_' then
            res = 1
            ret
        end
        res := c
        res:32 |= 32
        res:32 -= 'a'
        if res:32 <u 26 then
            res = 1
            ret
        end
        res = 0
        ret
    end

// is_ident_char(arg0=c) -> ret0=1/0
is_ident_char:
    do
        let c @ abi.arg0, res @ abi.ret0
        if c:32 == '_' then
            res = 1
            ret
        end
        res := c
        res:32 -= '0'
        if res:32 <u 10 then
            res = 1
            ret
        end
        res:32 += '0'
        res:32 |= 32
        res:32 -= 'a'
        if res:32 <u 26 then
            res = 1
            ret
        end
        res = 0
        ret
    end

// is_valid_ident(arg0=s) -> ret0=1/0
is_valid_ident:
    do
        let a0 @ abi.arg0, res @ abi.ret0, p @ abi.s0
        frame save abi.lr, abi.s0, align 16
            p = a0
            a0 = mem8[p]
            invoke is_ident_start
            if res ~= 0 then
                repeat
                    p += 1
                    a0 = mem8[p]
                    if a0 == 0 then
                        res = 1
                        break
                    end
                    invoke is_ident_char
                until res == 0
            end
        end
        ret
    end

// parse_u64(arg0=cstr) -> ret0=val, ret1=ok(1/0)
parse_u64:
    do
        let s @ abi.arg0, next_c @ abi.arg1
        let val @ abi.arg3, c @ abi.arg4, ten @ abi.arg5
        let res0 @ abi.ret0, res1 @ abi.ret1
        assert_distinct val, res0
        assert_distinct val, res1
        val = 0
        c = mem8[s]
        if c:32 == 0 then
            res0 = 0
            res1 = 0
            ret
        end
        if c:32 == '0' then
            next_c = mem8[s + 1]
            next_c:32 |= 32
            if next_c:32 == 'x' then
                s += 2
                c = mem8[s]
                if c:32 == 0 then
                    res0 = 0
                    res1 = 0
                    ret
                end
                while c:32 ~= 0 do
                    if c:32 >=s '0' then
                        if c:32 <=s '9' then
                            c:32 -= '0'
                        else
                            c:32 |= 32
                            if c:32 <s 'a' then
                                res0 = 0
                                res1 = 0
                                ret
                            end
                            if c:32 >s 'f' then
                                res0 = 0
                                res1 = 0
                                ret
                            end
                            c:32 -= 'a'
                            c:32 += 10
                        end
                    else
                        res0 = 0
                        res1 = 0
                        ret
                    end
                    val <<= 4
                    val |= c
                    s += 1
                    c = mem8[s]
                end
                res0 = val
                res1 = 1
                ret
            end
        end
        ten = 10
        while c:32 ~= 0 do
            c:32 -= '0'
            if c:32 >u 9 then
                res0 = 0
                res1 = 0
                ret
            end
            val *= ten
            val += c
            s += 1
            c = mem8[s]
        end
        res0 = val
        res1 = 1
        ret
    end

// ---- Path Helpers ----

// path_dirname(arg0=path) -> ret0=dir string
path_dirname:
    do
        let p @ abi.arg0, c @ abi.arg1, a1 @ abi.arg1
        let orig @ abi.s0, last_sl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            orig = p
            last_sl = 0
            c = mem8[p]
            while c:32 ~= 0 do
                if c:32 == '/' then
                    last_sl = p
                end
                p += 1
                c = mem8[p]
            end
            if last_sl == 0 then
                addr.near @p, .dot
                a1 = 1
                invoke strndup
            elseif last_sl == orig then
                addr.near @p, .slash
                a1 = 1
                invoke strndup
            else
                p = orig
                a1 = last_sl
                a1 -= orig
                invoke strndup
            end
        end
        ret
    end
.dot:   byte ".", 0
.slash: byte "/", 0

align 4
// path_join(arg0=dir, arg1=rel) -> ret0=joined path
path_join:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, idx @ abi.arg2, c @ abi.arg3
        let off @ abi.arg4, dst_idx @ abi.arg5, res @ abi.ret0
        let dir @ abi.s0, rel @ abi.s1, dlen @ abi.s2, rlen @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            dir = a0
            rel = a1
            c = mem8[rel]
            a0 = 0
            if c:32 == '/' then
                a0 = 1
            else
                c = mem8[dir]
                if c:32 == '.' then
                    c = mem8[dir + 1]
                    if c:32 == 0 then
                        a0 = 1
                    end
                end
            end
            if a0 ~= 0 then
                a0 = rel
                invoke strlen
                a1 = res
                a0 = rel
                invoke strndup
            else
                a0 = dir
                invoke strlen
                dlen = res
                a0 = rel
                invoke strlen
                rlen = res
                a0 = dlen
                a0 += rlen
                a0 += 2
                invoke alloc
                idx = 0
                while idx <s dlen do
                    c = mem8[dir + idx]
                    mem8[res + idx] = c
                    idx += 1
                end
                c:32 = '/'
                mem8[res + dlen] = c
                off = dlen
                off += 1
                idx = 0
                while idx <s rlen do
                    c = mem8[rel + idx]
                    dst_idx = off
                    dst_idx += idx
                    mem8[res + dst_idx] = c
                    idx += 1
                end
                dst_idx = off
                dst_idx += rlen
                c = 0
                mem8[res + dst_idx] = c
            end
        end
        ret
    end

// path_module_name(arg0=path) -> ret0=basename without final .ext
path_module_name:
    do
        let a0 @ abi.arg0, p @ abi.arg1, c @ abi.arg2
        let base @ abi.s0, last_dot @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            base = a0
            p = a0
            c = mem8[p]
            while c:32 ~= 0 do
                if c:32 == '/' then
                    base = p
                    base += 1
                end
                p += 1
                c = mem8[p]
            end
            last_dot = 0
            p = base
            c = mem8[p]
            while c:32 ~= 0 do
                if c:32 == '.' then
                    last_dot = p
                end
                p += 1
                c = mem8[p]
            end
            if last_dot == 0 then
                a0 = base
                p -= base
                invoke strndup
            elseif last_dot == base then
                a0 = base
                p -= base
                invoke strndup
            else
                a0 = base
                p = last_dot
                p -= base
                invoke strndup
            end
        end
        ret
    end

// path_normalize(arg0=path) -> ret0=normalized path (collapses ./ and foo/..)
path_normalize:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, c @ abi.arg2, idx @ abi.arg3
        let res @ abi.ret0
        let orig @ abi.s0, parts @ abi.s1, nparts @ abi.s2, p @ abi.s3, tok @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_abs: u64), align 16
            orig = a0
            c = mem8[orig]
            if c:32 == '/' then
                a0 = 1
            else
                a0 = 0
            end
            mem64[stack + frame.is_abs] = a0
            // Allocate parts array (up to 128 ptrs) and copy of path
            a0 = 128 * 8
            invoke alloc
            parts = res
            nparts = 0
            a0 = orig
            invoke strlen
            a1 = res
            a0 = orig
            invoke strndup
            p = res
            // Tokenize by '/'
            c = mem8[p]
            while c:32 ~= 0 do
                while c:32 == '/' do
                    p += 1
                    c = mem8[p]
                end
                if c:32 == 0 then
                    break
                end
                tok = p
                while c:32 ~= 0 do
                    if c:32 == '/' then
                        a0 = 0
                        mem8[p] = a0
                        p += 1
                        break
                    end
                    p += 1
                    c = mem8[p]
                end
                // "." -> skip
                a0 = tok
                addr.near @a1, .s_dot
                invoke streq
                if res == 0 then
                    // ".." -> pop if possible
                    a0 = tok
                    addr.near @a1, .s_dotdot
                    invoke streq
                    if res ~= 0 then
                        a0 = 0
                        if nparts ~= 0 then
                            idx = nparts
                            idx -= 1
                            a0 = mem64[parts + idx * 8]
                            addr.near @a1, .s_dotdot
                            invoke streq
                            if res == 0 then
                                nparts -= 1
                                a0 = 1
                            else
                                a0 = 0
                            end
                        end
                        if a0 == 0 then
                            a1 = mem64[stack + frame.is_abs]
                            if a1 == 0 then
                                if nparts <s 128 then
                                    mem64[parts + nparts * 8] = tok
                                    nparts += 1
                                end
                            end
                        end
                    else
                        if nparts <s 128 then
                            mem64[parts + nparts * 8] = tok
                            nparts += 1
                        end
                    end
                end
                c = mem8[p]
            end
            // Build normalized path
            a0 = orig
            invoke strlen
            idx = res
            idx += 4
            a0 = idx
            invoke alloc
            orig = res                  // out
            p = res                     // cur
            a1 = mem64[stack + frame.is_abs]
            if a1 ~= 0 then
                c:32 = '/'
                mem8[p] = c
                p += 1
            end
            tok = 0                     // part index
            while tok <s nparts do
                if tok ~= 0 then
                    c:32 = '/'
                    mem8[p] = c
                    p += 1
                end
                a1 = mem64[parts + tok * 8]
                c = mem8[a1]
                while c:32 ~= 0 do
                    mem8[p] = c
                    p += 1
                    a1 += 1
                    c = mem8[a1]
                end
                tok += 1
            end
            if p == orig then
                c:32 = '.'
                mem8[p] = c
                p += 1
            end
            c = 0
            mem8[p] = c
            res = orig
        end
        ret
    end
.s_dot:    byte ".", 0
.s_dotdot: byte "..", 0

align 4
// ---- Diagnostics ----

// diag_err(arg0=file, arg1=line, arg2=msg)
diag_err:
    do
        let file @ abi.s0, line @ abi.s1, msg @ abi.s2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, errs @ abi.arg3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            file = a0
            line = a1
            msg = a2
            errs = mem64[state + kyogre.ST_ERR_COUNT]
            errs += 1
            mem64[state + kyogre.ST_ERR_COUNT] = errs
            errs = mem64[state + kyogre.ST_DIAG_QUIET]
            if errs == 0 then
                if file ~= 0 then
                    a0 = 2
                    a1 = file
                    invoke write_cstr
                    a0 = 2
                    addr.near @a1, .s_colon
                    invoke write_cstr
                    a0 = 2
                    a1 = line
                    invoke write_dec
                    a0 = 2
                    addr.near @a1, .s_colsp
                    invoke write_cstr
                end
                a0 = 2
                addr.near @a1, .s_err
                invoke write_cstr
                a0 = 2
                a1 = msg
                invoke write_cstr
                a0 = 2
                addr.near @a1, .s_nl
                invoke write_cstr
            end
        end
        ret
    end
.s_colon: byte ":", 0
.s_colsp: byte ": ", 0
.s_err:   byte "error: ", 0
.s_nl:    byte "\n", 0

align 4
// ---- 128-bit Exact Arithmetic Helpers ----
// Value is (arg0=lo, arg1=hi) two's complement signed 128-bit

// i128_fits_signed(arg0=lo, arg1=hi, arg2=nbits [1..64]) -> ret0=1/0
i128_fits_signed:
    do
        let lo @ abi.arg0, hi @ abi.arg1, nbits @ abi.arg2
        let sh @ abi.arg3, pow2 @ abi.arg4, bound @ abi.arg5
        let res @ abi.ret0
        if nbits == 64 then
            if hi == 0 then
                if lo >=s 0 then
                    res = 1
                else
                    res = 0
                end
                ret
            end
            bound = -1
            if hi == bound then
                if lo <s 0 then
                    res = 1
                else
                    res = 0
                end
                ret
            end
            res = 0
            ret
        end
        sh = nbits
        sh -= 1
        pow2 = 1
        if_arch aarch64
            lsl @pow2, @pow2, @sh
        elseif_arch x86
            shl @pow2, cl
        end
        if hi == 0 then
            bound = pow2
            bound -= 1
            if lo <=u bound then
                res = 1
            else
                res = 0
            end
            ret
        end
        bound = -1
        if hi == bound then
            bound = pow2
            bound = -bound
            if lo >=u bound then
                res = 1
            else
                res = 0
            end
            ret
        end
        res = 0
        ret
    end

// i128_fits_unsigned(arg0=lo, arg1=hi, arg2=nbits [1..64]) -> ret0=1/0
i128_fits_unsigned:
    do
        let lo @ abi.arg0, hi @ abi.arg1, nbits @ abi.arg2
        let sh @ abi.arg3, mask @ abi.arg4, res @ abi.ret0
        if hi ~= 0 then
            res = 0
            ret
        end
        if nbits == 64 then
            res = 1
            ret
        end
        sh = nbits
        mask = 1
        if_arch aarch64
            lsl @mask, @mask, @sh
        elseif_arch x86
            shl @mask, cl
        end
        mask -= 1
        if lo <=u mask then
            res = 1
        else
            res = 0
        end
        ret
    end

// i128_fits_data_width(arg0=lo, arg1=hi, arg2=nbits [8,16,32,64]) -> ret0=1/0
// Accepts [-2^(W-1), 2^W - 1]
i128_fits_data_width:
    do
        let lo @ abi.arg0, hi @ abi.arg1, nbits @ abi.arg2
        let sh @ abi.arg3, bound @ abi.arg4, neg1 @ abi.arg5
        let res @ abi.ret0
        if nbits == 64 then
            if hi == 0 then
                res = 1
                ret
            end
            neg1 = -1
            if hi == neg1 then
                if lo <s 0 then
                    res = 1
                    ret
                end
            end
            res = 0
            ret
        end
        if hi == 0 then
            sh = nbits
            bound = 1
            if_arch aarch64
                lsl @bound, @bound, @sh
            elseif_arch x86
                shl @bound, cl
            end
            bound -= 1
            if lo <=u bound then
                res = 1
            else
                res = 0
            end
            ret
        end
        neg1 = -1
        if hi == neg1 then
            sh = nbits
            sh -= 1
            bound = 1
            if_arch aarch64
                lsl @bound, @bound, @sh
            elseif_arch x86
                shl @bound, cl
            end
            bound = -bound
            if lo >=u bound then
                res = 1
            else
                res = 0
            end
            ret
        end
        res = 0
        ret
    end

// str_join_dot(arg0=a, arg1=b) -> ret0="a.b" (arena-allocated)
str_join_dot:
    do
        let a0 @ abi.arg0, p @ abi.arg1, cnt @ abi.arg2, c @ abi.arg3, res @ abi.ret0
        let sa @ abi.s0, sb @ abi.s1, la @ abi.s2, lb @ abi.s3, dst @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            sa = a0
            sb = p
            invoke strlen
            la = res
            a0 = sb
            invoke strlen
            lb = res
            a0 = la
            a0 += lb
            a0 += 2
            invoke alloc
            dst = res
            a0 = dst
            p = sa
            cnt = la
            while cnt ~= 0 do
                c = mem8[p]
                mem8[a0] = c
                p += 1
                a0 += 1
                cnt -= 1
            end
            c:32 = '.'
            mem8[a0] = c
            a0 += 1
            p = sb
            cnt = lb
            while cnt ~= 0 do
                c = mem8[p]
                mem8[a0] = c
                p += 1
                a0 += 1
                cnt -= 1
            end
            c = 0
            mem8[a0] = c
            res = dst
        end
        ret
    end

// str_has_char(arg0=s, arg1=c) -> ret0=1 if found else 0
str_has_char:
    do
        let s @ abi.arg0, target @ abi.arg1, c @ abi.arg2, res @ abi.ret0
        repeat
            c = mem8[s]
            s += 1
            if c:32 == 0 then
                res = 0
                ret
            end
        until c:32 == target:32
        res = 1
        ret
    end

// i128_cmp(arg0=a.lo, arg1=a.hi, arg2=b.lo, arg3=b.hi) -> ret0 = -1, 0, or +1 (signed 128-bit)
i128_cmp:
    do
        let a_lo @ abi.arg0, a_hi @ abi.arg1, b_lo @ abi.arg2, b_hi @ abi.arg3
        let res @ abi.ret0
        if a_hi <s b_hi then
            res = -1
            ret
        end
        if a_hi >s b_hi then
            res = 1
            ret
        end
        if a_lo <u b_lo then
            res = -1
            ret
        end
        if a_lo >u b_lo then
            res = 1
            ret
        end
        res = 0
        ret
    end

// parse_i64(arg0=str) -> ret0=val, ret1=ok(1/0); handles optional leading '-' and 0x/dec
parse_i64:
    do
        let s @ abi.arg0, c @ abi.arg1
        let val @ abi.ret0, ok @ abi.ret1
        let is_neg @ abi.s0
        frame save abi.lr, abi.s0, align 16
            is_neg = 0
            c = mem8[s]
            if c:32 == 0 then
                val = 0
                ok = 0
            else
                if c:32 == '-' then
                    is_neg = 1
                    s += 1
                end
                invoke parse_u64
                if ok == 0 then
                    val = 0
                    ok = 0
                else
                    if is_neg ~= 0 then
                        val = -val
                    end
                    ok = 1
                end
            end
        end
        ret
    end
