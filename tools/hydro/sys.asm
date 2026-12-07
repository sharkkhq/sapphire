// tools/hydro/sys.asm — System runtime, bump allocator, file I/O, strings, diagnostics, output buffer
// Portable across AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).
// All non-exiting functions preserve callee-saved regs, `state`, and `x8` on AArch64.

if_abi darwin_a64
    import "std/abi/darwin.asm" as dsys
else
    import "std/abi/linux.asm" as lsys
end

// ---- Function Contracts ----

contract exit
    inputs    abi.arg0
    clobbers  abi.syscall_clobbers
    noreturn
end

contract alloc
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 112
    stack_net 0
end

contract write_fd
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract write_cstr
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract write_u64_fd
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract read_file
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract write_file
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract file_exists
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

contract readlink_exe
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract strlen
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract streq_slice
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end

contract streq_cstr
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract diag_err
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 176
    stack_net 0
end

contract out_bytes
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end

contract out_cstr
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract out_ch
    inputs    abi.arg0, state
    clobbers  abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract out_u64
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract out_i64
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
    stack_max 96
    stack_net 0
end

contract out_nl
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

// ---- Process & Memory ----

align 4
// exit(arg0=code) [noreturn]
exit:
    do
        let code @ abi.arg0
        if_abi darwin_a64
            mov x16, dsys.SYS_EXIT
            svc 0x80
        elseif_arch aarch64
            mov x8, lsys.SYS_EXIT
            svc 0
        elseif_arch x86
            mov eax, lsys.SYS_EXIT
            syscall
        end
    end

// alloc(arg0=bytes) -> ret0=zeroed 8-byte aligned pointer
alloc:
    do
        let sz @ abi.arg0, cur @ abi.arg1, next @ abi.arg2, endp @ abi.arg3
        let res @ abi.ret0
        sz += 7
        sz &= ~7
        if sz == 0 then
            sz = 8
        end
        cur = mem64[state + defs.State.arena_cur]
        next = cur
        next += sz
        endp = mem64[state + defs.State.arena_end]
        if next <u cur then
            sz = 2
            addr.near @cur, .s_oom
            invoke write_cstr
            sz = 2
            tail_invoke exit
        end
        if next >u endp then
            sz = 2
            addr.near @cur, .s_oom
            invoke write_cstr
            sz = 2
            tail_invoke exit
        end
        mem64[state + defs.State.arena_cur] = next
        res = cur
        ret
    end
.s_oom: byte "fatal: out of arena memory\n", 0

// ---- Low-Level I/O (preserves x8 on AArch64) ----

align 4
// write_fd(arg0=fd, arg1=buf, arg2=len)
write_fd:
    do
        let fd @ abi.s0, buf @ abi.s1, rem @ abi.s2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, nw @ abi.ret0
        frame save abi.s0, abi.s1, abi.s2, locals(saved_x8: u64), align 16
            if_abi darwin_a64
                str x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                str x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
            fd = a0
            buf = a1
            rem = a2
            while rem ~= 0 do
                a0 = fd
                a1 = buf
                a2 = rem
                if_abi darwin_a64
                    mov x16, dsys.SYS_WRITE
                    svc 0x80
                    b.cc .hwfd_ok
                    neg x0, x0
                .hwfd_ok:
                elseif_arch aarch64
                    mov x8, lsys.SYS_WRITE
                    svc 0
                elseif_arch x86
                    mov eax, lsys.SYS_WRITE
                    syscall
                end
                if nw <s 0 then
                    a1 = -4
                    if nw == a1 then
                        continue
                    end
                    break
                end
                if nw == 0 then
                    break
                end
                buf += nw
                rem -= nw
            end
            if_abi darwin_a64
                ldr x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                ldr x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
        end
        ret
    end

// strlen(arg0=cstr) -> ret0=len
strlen:
    do
        let start @ abi.arg0, cursor @ abi.arg1, bval @ abi.arg2
        let res @ abi.ret0
        cursor = start
        bval = mem8[cursor]
        if bval ~= 0 then
            repeat
                cursor += 1
                bval = mem8[cursor]
            until bval == 0
        end
        cursor -= start
        res = cursor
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

// write_u64_fd(arg0=fd, arg1=u64 val)
write_u64_fd:
    do
        let fd @ abi.s0
        let a0 @ abi.arg0, val @ abi.arg1, rem @ abi.arg2
        let ptr @ abi.arg4, end_p @ abi.arg5, q @ abi.ret0
        let ten @ abi.t0
        assert_distinct val, q
        assert_distinct val, rem
        assert_distinct ten, q
        assert_distinct ten, rem
        assert_distinct ptr, q
        assert_distinct ptr, rem
        assert_distinct end_p, q
        assert_distinct end_p, rem
        frame save abi.lr, abi.s0, locals(buf: u8[33]), align 16
            fd = a0
            addr_stack @ptr, frame.buf + 32
            end_p = ptr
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
            a0 = fd
            val = ptr
            end_p -= ptr
            rem = end_p
            invoke write_fd
        end
        ret
    end

// read_file(arg0=path) -> ret0=buf (NUL-terminated, 0 on error), ret1=len
read_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res0 @ abi.ret0, res1 @ abi.ret1
        let fd @ abi.s0, max_sz @ abi.s1, buf @ abi.s2, total @ abi.s3, had_err @ abi.s4
        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved_x8: u64), align 16
            if_abi darwin_a64
                str x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                str x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
            if_abi darwin_a64
                mov x1, x0
                mov x0, dsys.AT_FDCWD
                mov x2, dsys.O_RDONLY
                mov x3, 0
                mov x16, dsys.SYS_OPENAT
                svc 0x80
                b.cc .hrf_o_ok
                neg x0, x0
            .hrf_o_ok:
            elseif_arch aarch64
                mov x1, x0
                mov x0, lsys.AT_FDCWD
                mov x2, lsys.O_RDONLY
                mov x3, 0
                mov x8, lsys.SYS_OPENAT
                svc 0
            elseif_arch x86
                mov rsi, rdi
                mov rdi, lsys.AT_FDCWD
                mov edx, lsys.O_RDONLY
                xor r10d, r10d
                mov eax, lsys.SYS_OPENAT
                syscall
            end
            if res0 <s 0 then
                res0 = 0
                res1 = 0
            else
                fd = res0
                buf = mem64[state + defs.State.arena_cur]
                a3 = mem64[state + defs.State.arena_end]
                if a3 <=u buf then
                    if_abi darwin_a64
                        mov x0, @fd
                        mov x16, dsys.SYS_CLOSE
                        svc 0x80
                    elseif_arch aarch64
                        mov x0, @fd
                        mov x8, lsys.SYS_CLOSE
                        svc 0
                    elseif_arch x86
                        mov rdi, @fd
                        mov eax, lsys.SYS_CLOSE
                        syscall
                    end
                    res0 = 0
                    res1 = 0
                else
                    max_sz = a3
                    max_sz -= buf
                    if max_sz <=u 16 then
                        if_abi darwin_a64
                            mov x0, @fd
                            mov x16, dsys.SYS_CLOSE
                            svc 0x80
                        elseif_arch aarch64
                            mov x0, @fd
                            mov x8, lsys.SYS_CLOSE
                            svc 0
                        elseif_arch x86
                            mov rdi, @fd
                            mov eax, lsys.SYS_CLOSE
                            syscall
                        end
                        res0 = 0
                        res1 = 0
                    else
                        max_sz -= 16
                        total = 0
                        had_err = 0
                        repeat
                            a2 = max_sz
                            a2 -= total
                            if a2 == 0 then
                                had_err = 1
                                break
                            end
                            a1 = buf
                            a1 += total
                            if_abi darwin_a64
                                mov x0, @fd
                                mov x16, dsys.SYS_READ
                                svc 0x80
                                b.cc .hrf_r_ok
                                neg x0, x0
                            .hrf_r_ok:
                            elseif_arch aarch64
                                mov x0, @fd
                                mov x8, lsys.SYS_READ
                                svc 0
                            elseif_arch x86
                                mov rdi, @fd
                                mov eax, lsys.SYS_READ
                                syscall
                            end
                            if res0 <s 0 then
                                a1 = -4
                                if res0 == a1 then
                                    continue
                                end
                                had_err = 1
                                break
                            end
                            if res0 == 0 then
                                break
                            end
                            total += res0
                        until total == max_sz
                        if_abi darwin_a64
                            mov x0, @fd
                            mov x16, dsys.SYS_CLOSE
                            svc 0x80
                        elseif_arch aarch64
                            mov x0, @fd
                            mov x8, lsys.SYS_CLOSE
                            svc 0
                        elseif_arch x86
                            mov rdi, @fd
                            mov eax, lsys.SYS_CLOSE
                            syscall
                        end
                        if had_err ~= 0 then
                            res0 = 0
                            res1 = 0
                        else
                            a0 = 0
                            mem8[buf + total] = a0
                            // Advance arena_cur by (total + 1) rounded up to 8 bytes
                            a0 = total
                            a0 += 8
                            a0 &= ~7
                            a0 += buf
                            mem64[state + defs.State.arena_cur] = a0
                            res0 = buf
                            res1 = total
                        end
                    end
                end
            end
            if_abi darwin_a64
                ldr x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                ldr x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
        end
        ret
    end

// write_file(arg0=path, arg1=buf, arg2=len) -> ret0=1 on success, 0 on failure
write_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
        let fd @ abi.s0, buf @ abi.s1, len @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(saved_x8: u64), align 16
            if_abi darwin_a64
                str x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                str x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
            buf = a1
            len = a2
            if_abi darwin_a64
                mov x1, x0
                mov x0, dsys.AT_FDCWD
                mov x2, dsys.O_WRCREAT
                mov x3, 0x1a4
                mov x16, dsys.SYS_OPENAT
                svc 0x80
                b.cc .hwf_o_ok
                neg x0, x0
            .hwf_o_ok:
            elseif_arch aarch64
                mov x1, x0
                mov x0, lsys.AT_FDCWD
                mov x2, lsys.O_WRCREAT
                mov x3, 0x1a4
                mov x8, lsys.SYS_OPENAT
                svc 0
            elseif_arch x86
                mov rsi, rdi
                mov rdi, lsys.AT_FDCWD
                mov edx, lsys.O_WRCREAT
                mov r10d, 0x1a4
                mov eax, lsys.SYS_OPENAT
                syscall
            end
            if res <s 0 then
                res = 0
            else
                fd = res
                a0 = fd
                a1 = buf
                a2 = len
                invoke write_fd
                if_abi darwin_a64
                    mov x0, @fd
                    mov x16, dsys.SYS_CLOSE
                    svc 0x80
                elseif_arch aarch64
                    mov x0, @fd
                    mov x8, lsys.SYS_CLOSE
                    svc 0
                elseif_arch x86
                    mov rdi, @fd
                    mov eax, lsys.SYS_CLOSE
                    syscall
                end
                res = 1
            end
            if_abi darwin_a64
                ldr x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                ldr x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
        end
        ret
    end

// file_exists(arg0=path) -> ret0=1 if exists, 0 otherwise
file_exists:
    do
        let res @ abi.ret0
        frame locals(saved_x8: u64), align 16
            if_abi darwin_a64
                str x16, [sp, frame.saved_x8]
                mov x1, x0
                mov x0, dsys.AT_FDCWD
                mov x2, 0
                mov x3, 0
                mov x16, dsys.SYS_FACCESSAT
                svc 0x80
                b.cc .hfe_ok
                neg x0, x0
            .hfe_ok:
            elseif_arch aarch64
                str x8, [sp, frame.saved_x8]
                mov x1, x0
                mov x0, lsys.AT_FDCWD
                mov x2, 0
                mov x3, 0
                mov x8, lsys.SYS_FACCESSAT
                svc 0
            elseif_arch x86
                mov rsi, rdi
                mov rdi, lsys.AT_FDCWD
                xor edx, edx
                xor r10d, r10d
                mov eax, lsys.SYS_FACCESSAT
                syscall
            end
            if res == 0 then
                res = 1
            else
                res = 0
            end
            if_abi darwin_a64
                ldr x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                ldr x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
        end
        ret
    end

// readlink_exe(arg0=buf, arg1=cap) -> ret0=len (NUL-terminated, 0 on error)
readlink_exe:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a3 @ abi.arg3, res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let buf @ abi.s0, cap @ abi.s1
        frame save abi.s0, abi.s1, locals(saved_x8: u64), align 16
            if_abi darwin_a64
                str x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                str x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
            buf := a0
            cap := a1
            if cap <=u 1 then
                res = 0
                goto .done
            end
            a3 := cap
            a3 -= 1
            addr.near @a1, .s_proc_self_exe
            if_abi darwin_a64
                mov x16, dsys.SYS_GETPID
                svc 0x80
                mov x1, x0
                mov x0, dsys.PROC_INFO_CALL_PIDINFO
                mov x2, dsys.PROC_PIDPATHINFO
                mov x3, 0
                mov x4, @buf
                mov x5, @cap
                mov x16, dsys.SYS_PROC_INFO
                svc 0x80
                b.cs .hrle_dar_fail
                mov x0, 0
            .hrle_dar_len:
                cmp x0, @cap
                b.hs .hrle_dar_fail
                ldrb w1, [@buf, x0]
                cbz w1, .hrle_dar_done
                add x0, x0, 1
                b .hrle_dar_len
            .hrle_dar_fail:
                mov x0, 0
            .hrle_dar_done:
            elseif_arch aarch64
                mov x2, @buf
                mov x0, lsys.AT_FDCWD
                mov x8, lsys.SYS_READLINKAT
                svc 0
            elseif_arch x86
                mov rdx, @buf
                mov r10, @a3
                mov rdi, lsys.AT_FDCWD
                mov eax, lsys.SYS_READLINKAT
                syscall
            end
            if res <=s 0 then
                res = 0
            elseif res >=u cap then
                res = 0
            else
                t0 = 0
                mem8[buf + res] = t0
            end
        .done:
            if_abi darwin_a64
                ldr x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                ldr x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
        end
        ret
    end
.s_proc_self_exe: byte "/proc/self/exe", 0
align 4

// ---- String Comparisons ----

// streq_slice(arg0=p1, arg1=l1, arg2=p2, arg3=l2) -> ret0=1 if equal, 0 otherwise
streq_slice:
    do
        let p1 @ abi.arg0, l1 @ abi.arg1, p2 @ abi.arg2, l2 @ abi.arg3
        let c1 @ abi.arg4, c2 @ abi.arg5, res @ abi.ret0
        if l1 ~= l2 then
            res = 0
            ret
        end
        if l1 == 0 then
            res = 1
            ret
        end
        if p1 == p2 then
            res = 1
            ret
        end
        c1 = mem8[p1]
        c2 = mem8[p2]
        if c1:32 ~= c2:32 then
            res = 0
            ret
        end
        p1 += 1
        p2 += 1
        l1 -= 1
        while l1 ~= 0 do
            c1 = mem8[p1]
            c2 = mem8[p2]
            if c1:32 ~= c2:32 then
                res = 0
                ret
            end
            p1 += 1
            p2 += 1
            l1 -= 1
        end
        res = 1
        ret
    end

// streq_cstr(arg0=p1, arg1=l1, arg2=cstr) -> ret0=1 if equal, 0 otherwise
streq_cstr:
    do
        let p1 @ abi.arg0, l1 @ abi.arg1, cstr_p @ abi.arg2
        let c1 @ abi.arg3, c2 @ abi.arg4, res @ abi.ret0
        if l1 ~= 0 then
            c1 = mem8[p1]
            c2 = mem8[cstr_p]
            if c1:32 ~= c2:32 then
                res = 0
                ret
            end
            if c2:32 == 0 then
                res = 0
                ret
            end
            p1 += 1
            cstr_p += 1
            l1 -= 1
            while l1 ~= 0 do
                c1 = mem8[p1]
                c2 = mem8[cstr_p]
                if c1:32 ~= c2:32 then
                    res = 0
                    ret
                end
                if c2:32 == 0 then
                    res = 0
                    ret
                end
                p1 += 1
                cstr_p += 1
                l1 -= 1
            end
        end
        c2 = mem8[cstr_p]
        if c2:32 == 0 then
            res = 1
        else
            res = 0
        end
        ret
    end

// ---- Diagnostics ----

// diag_err(arg0=line, arg1=msg_cstr)
diag_err:
    do
        let line @ abi.s0, msg @ abi.s1, src_p @ abi.s2
        let a0 @ abi.arg0, a1 @ abi.arg1, errs @ abi.arg2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            line = a0
            msg = a1
            errs = mem64[state + defs.State.err_cnt]
            errs += 1
            mem64[state + defs.State.err_cnt] = errs
            src_p = mem64[state + defs.State.src_path]
            if src_p ~= 0 then
                a0 = 2
                a1 = src_p
                invoke write_cstr
                a0 = 2
                addr.near @a1, .s_colon
                invoke write_cstr
                a0 = 2
                a1 = line
                invoke write_u64_fd
                a0 = 2
                addr.near @a1, .s_col_err
                invoke write_cstr
            else
                a0 = 2
                addr.near @a1, .s_err
                invoke write_cstr
            end
            a0 = 2
            a1 = msg
            invoke write_cstr
            a0 = 2
            addr.near @a1, .s_nl
            invoke write_cstr
        end
        ret
    end
.s_colon:   byte ":", 0
.s_col_err: byte ": error: ", 0
.s_err:     byte "error: ", 0
.s_nl:      byte "\n", 0

// ---- Output Buffer Writers ----

align 4
// out_bytes(arg0=buf, arg1=len)
out_bytes:
    do
        let src @ abi.arg0, cnt @ abi.arg1, dst @ abi.arg2, cur @ abi.arg3
        let cap @ abi.arg4, end_len @ abi.arg5
        dst = mem64[state + defs.State.out_buf]
        cur = mem64[state + defs.State.out_len]
        cap = mem64[state + defs.State.out_cap]
        end_len = cur
        end_len += cnt
        if end_len <u cur then
            cap = mem64[state + defs.State.err_cnt]
            cap += 1
            mem64[state + defs.State.err_cnt] = cap
            ret
        end
        if end_len >u cap then
            cap = mem64[state + defs.State.err_cnt]
            cap += 1
            mem64[state + defs.State.err_cnt] = cap
            ret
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
        mem64[state + defs.State.out_len] = end_len
        ret
    end

// out_cstr(arg0=cstr) — single-pass leaf copy into out_buf
out_cstr:
    do
        let src @ abi.arg0, dst @ abi.arg1, len @ abi.arg2, cap @ abi.arg3, bval @ abi.arg4
        bval = mem8[src]
        if bval:32 == 0 then
            ret
        end
        dst = mem64[state + defs.State.out_buf]
        len = mem64[state + defs.State.out_len]
        cap = mem64[state + defs.State.out_cap]
        repeat
            if len >=u cap then
                cap = mem64[state + defs.State.err_cnt]
                cap += 1
                mem64[state + defs.State.err_cnt] = cap
                ret
            end
            mem8[dst + len] = bval
            len += 1
            src += 1
            bval = mem8[src]
        until bval:32 == 0
        mem64[state + defs.State.out_len] = len
        ret
    end

// out_ch(arg0=ch)
out_ch:
    do
        let bval @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3
        buf = mem64[state + defs.State.out_buf]
        len = mem64[state + defs.State.out_len]
        cap = mem64[state + defs.State.out_cap]
        if len >=u cap then
            cap = mem64[state + defs.State.err_cnt]
            cap += 1
            mem64[state + defs.State.err_cnt] = cap
            ret
        end
        mem8[buf + len] = bval
        len += 1
        mem64[state + defs.State.out_len] = len
        ret
    end

// out_u64(arg0=val)
out_u64:
    do
        let a0 @ abi.arg0, val @ abi.arg1, rem @ abi.arg2, cap @ abi.arg3
        let ptr @ abi.arg4, end_p @ abi.arg5, q @ abi.ret0
        let ten @ abi.t0
        assert_distinct val, q
        assert_distinct val, rem
        assert_distinct ten, q
        assert_distinct ten, rem
        assert_distinct ptr, q
        assert_distinct ptr, rem
        assert_distinct end_p, q
        assert_distinct end_p, rem
        if a0 <u 10 then
            val = mem64[state + defs.State.out_buf]
            rem = mem64[state + defs.State.out_len]
            cap = mem64[state + defs.State.out_cap]
            if rem >=u cap then
                cap = mem64[state + defs.State.err_cnt]
                cap += 1
                mem64[state + defs.State.err_cnt] = cap
                ret
            end
            a0:32 += '0'
            mem8[val + rem] = a0
            rem += 1
            mem64[state + defs.State.out_len] = rem
            ret
        end
        frame save abi.lr, locals(buf: u8[33]), align 16
            val = a0
            addr_stack @ptr, frame.buf + 32
            end_p = ptr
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
            a0 = ptr
            end_p -= ptr
            val = end_p
            invoke out_bytes
        end
        ret
    end

// out_i64(arg0=val) — handles INT64_MIN safely via unsigned negation
out_i64:
    do
        let a0 @ abi.arg0, val @ abi.s0
        frame save abi.lr, abi.s0, align 16
            val = a0
            if val <s 0 then
                a0:32 = '-'
                invoke out_ch
                val = -val
            end
            a0 = val
            invoke out_u64
        end
        ret
    end

// out_nl()
out_nl:
    do
        let a0 @ abi.arg0
        a0:32 = 10
        tail_invoke out_ch
    end
