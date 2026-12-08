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

contract mmap_anon
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

contract munmap_anon
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract init_tables
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

contract alloc
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 224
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
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 320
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

contract grow_out
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

contract out_bytes
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 320
    stack_net 0
end

contract out_cstr
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end

contract out_ch
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 320
    stack_net 0
end

contract out_u64
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end

contract out_i64
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 416
    stack_net 0
end

contract out_nl
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 320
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

// mmap_anon(arg0=bytes) -> ret0=zeroed 16KiB-aligned anonymous RW mapping (fatals on failure)
align 4
mmap_anon:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let t0 @ abi.t0
        let s_sz @ abi.s0
        frame save abi.lr, abi.s0, locals(saved_x8: u64), align 16
            if_abi darwin_a64
                str x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                str x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
            s_sz := a0
            if s_sz == 0 then
                movi @s_sz, 0x4000
            else
                movi @t0, 0x3fff
                t0 += s_sz
                if t0 <u s_sz then
                    goto .oom
                end
                s_sz := t0
                movi @t0, ~0x3fff
                s_sz &= t0
            end
            if_abi darwin_a64
                mov x0, 0
                mov x1, @s_sz
                mov x2, dsys.PROT_READ | dsys.PROT_WRITE
                mov x3, dsys.MAP_PRIV_ANON
                mov x4, -1
                mov x5, 0
                mov x16, dsys.SYS_MMAP
                svc 0x80
                b.cs .oom
            elseif_arch aarch64
                mov x0, 0
                mov x1, @s_sz
                mov x2, 3
                mov x3, 0x22
                mov x4, -1
                mov x5, 0
                mov x8, lsys.SYS_MMAP
                svc 0
                cmn x0, 4096
                b.hi .oom
            elseif_arch x86
                xor edi, edi
                mov rsi, @s_sz
                mov edx, 3
                mov r10d, 0x22
                mov r8, -1
                xor r9d, r9d
                mov eax, lsys.SYS_MMAP
                syscall
                cmp rax, -4096
                ja .oom
            end
            if_abi darwin_a64
                ldr x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                ldr x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
            goto .ret
        .oom:
            a0 = 2
            addr.near @a1, .s_mmap_oom
            invoke write_cstr
            a0 = 2
            invoke exit
        .ret:
        end
        ret
    end
.s_mmap_oom: byte "fatal: out of memory (mmap failed)\n", 0

align 4
// munmap_anon(arg0=ptr, arg1=bytes)
munmap_anon:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
        let s_p @ abi.s0, s_sz @ abi.s1
        frame save abi.s0, abi.s1, locals(saved_x8: u64), align 16
            if_abi darwin_a64
                str x16, [sp, frame.saved_x8]
            elseif_arch aarch64
                str x8, [sp, frame.saved_x8]
            elseif_arch x86
            end
            s_p := a0
            s_sz := a1
            if s_p ~= 0 then
                if s_sz ~= 0 then
                    movi @t0, 0x3fff
                    s_sz += t0
                    movi @t0, ~0x3fff
                    s_sz &= t0
                    if_abi darwin_a64
                        mov x0, @s_p
                        mov x1, @s_sz
                        mov x16, dsys.SYS_MUNMAP
                        svc 0x80
                    elseif_arch aarch64
                        mov x0, @s_p
                        mov x1, @s_sz
                        mov x8, lsys.SYS_MUNMAP
                        svc 0
                    elseif_arch x86
                        mov rdi, @s_p
                        mov rsi, @s_sz
                        mov eax, lsys.SYS_MUNMAP
                        syscall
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

align 4
// init_tables() — portable initialization of dynamically growing compiler tables
init_tables:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_dir @ abi.s0
        frame save abi.lr, abi.s0, align 16
            // Output buffer (dedicated mmap, doubles on demand)
            movi @a0, defs.OUT_INIT_CAP
            invoke mmap_anon
            mem64[state + defs.State.out_buf] = r0
            movi @t0, defs.OUT_INIT_CAP
            mem64[state + defs.State.out_cap] = t0
            t0 = 0
            mem64[state + defs.State.out_len] = t0

            // Token buffer (dedicated mmap, doubles on demand)
            movi @a0, defs.TOK_INIT_CAP * defs.Token.SIZE
            invoke mmap_anon
            mem64[state + defs.State.toks] = r0
            movi @t0, defs.TOK_INIT_CAP
            mem64[state + defs.State.tok_cap] = t0

            // AST node paged storage (directory + initial page 0; reserve node 0 as NK_NONE)
            movi @a0, defs.DIR_INIT_CAP * 8
            invoke alloc
            s_dir := r0
            mem64[state + defs.State.nodes] = s_dir
            movi @t0, defs.DIR_INIT_CAP
            mem64[state + defs.State.node_page_cap] = t0
            movi @a0, defs.NODE_PAGE_BYTES
            invoke mmap_anon
            mem64[s_dir] = r0
            movi @t0, defs.NODE_PAGE_CNT
            mem64[state + defs.State.node_cap] = t0
            t0 = 1
            mem64[state + defs.State.node_cnt] = t0

            // TypeDesc paged storage (directory + initial page 0)
            movi @a0, defs.DIR_INIT_CAP * 8
            invoke alloc
            s_dir := r0
            mem64[state + defs.State.types] = s_dir
            movi @t0, defs.DIR_INIT_CAP
            mem64[state + defs.State.type_page_cap] = t0
            movi @a0, defs.TYPE_PAGE_BYTES
            invoke mmap_anon
            mem64[s_dir] = r0
            movi @t0, defs.TYPE_PAGE_CNT
            mem64[state + defs.State.type_cap] = t0

            // Sym paged storage (directory + initial page 0; reserve sym 0 as SYMK_NONE)
            movi @a0, defs.DIR_INIT_CAP * 8
            invoke alloc
            s_dir := r0
            mem64[state + defs.State.syms] = s_dir
            movi @t0, defs.DIR_INIT_CAP
            mem64[state + defs.State.sym_page_cap] = t0
            movi @a0, defs.SYM_PAGE_BYTES
            invoke mmap_anon
            mem64[s_dir] = r0
            movi @t0, defs.SYM_PAGE_CNT
            mem64[state + defs.State.sym_cap] = t0
            t0 = 1
            mem64[state + defs.State.sym_cnt] = t0

            // Symbol hash table and growable scope start stack
            movi @a0, defs.SYM_HT_BUCKETS * 8
            invoke alloc
            mem64[state + defs.State.sym_ht] = r0
            movi @a0, defs.SCOPE_INIT_CAP * 8
            invoke alloc
            mem64[state + defs.State.scope_starts] = r0
            movi @t0, defs.SCOPE_INIT_CAP
            mem64[state + defs.State.scope_cap] = t0
        end
        ret
    end

align 4
// alloc(arg0=bytes) -> ret0=zeroed 8-byte aligned pointer (chains mmap slabs on demand)
alloc:
    do
        let sz @ abi.arg0, cur @ abi.arg1, next @ abi.arg2, endp @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0
        let s_sz @ abi.s0, s_slab @ abi.s1
        sz += 7
        sz &= ~7
        if sz == 0 then
            sz = 8
        end
        cur = mem64[state + defs.State.arena_cur]
        next = cur
        next += sz
        endp = mem64[state + defs.State.arena_end]
        if next >=u cur then
            if next <=u endp then
                mem64[state + defs.State.arena_cur] = next
                res = cur
                ret
            end
        end
        // Slow path: allocate a fresh anonymous RW slab via mmap_anon
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_sz := sz
            movi @t0, 0x7fffffffffffffff
            if s_sz >=u t0 then
                sz = 2
                addr.near @cur, .s_oom
                invoke write_cstr
                sz = 2
                invoke exit
            end
            movi @s_slab, defs.ARENA_SLAB_MIN
            movi @t0, 0x4000
            t0 += s_sz
            if t0 <u s_sz then
                sz = 2
                addr.near @cur, .s_oom
                invoke write_cstr
                sz = 2
                invoke exit
            end
            if t0 >u s_slab then
                s_slab := t0
            end
            movi @t0, 0x3fff
            s_slab += t0
            movi @t0, ~0x3fff
            s_slab &= t0
            sz := s_slab
            invoke mmap_anon
            // Advance slab cursor by s_sz and publish remaining tail as active bump slab
            cur := res
            cur += s_sz
            endp := res
            endp += s_slab
            mem64[state + defs.State.arena_cur] = cur
            mem64[state + defs.State.arena_end] = endp
        end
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
// Reads arbitrarily large files via growable mmap_anon; small files (<64KiB) are compacted into sys.alloc.
read_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res0 @ abi.ret0, res1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let fd @ abi.s0, cap @ abi.s1, buf @ abi.s2, total @ abi.s3, had_err @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved_x8: u64, nbuf: u64, ncap: u64), align 16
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
                fd := res0
                movi @cap, 65536
                a0 := cap
                invoke mmap_anon
                buf := res0
                total = 0
                had_err = 0
                .rd_loop:
                    // Ensure room for at least 1 read byte + NUL terminator
                    t0 := total
                    t0 += 1
                    if t0 >=u cap then
                        t1 := cap
                        t1 <<= 1
                        if t1 <=u cap then
                            had_err = 1
                            goto .rd_done
                        end
                        mem64[stack + frame.ncap] = t1
                        a0 := t1
                        invoke mmap_anon
                        mem64[stack + frame.nbuf] = res0
                        // Copy total bytes from buf to nbuf
                        a0 := res0
                        a1 := buf
                        a2 := total
                        while a2 >=u 8 do
                            t0 = mem64[a1]
                            mem64[a0] = t0
                            a0 += 8
                            a1 += 8
                            a2 -= 8
                        end
                        while a2 ~= 0 do
                            t0 = mem8[a1]
                            mem8[a0] = t0
                            a0 += 1
                            a1 += 1
                            a2 -= 1
                        end
                        a0 := buf
                        a1 := cap
                        invoke munmap_anon
                        buf = mem64[stack + frame.nbuf]
                        cap = mem64[stack + frame.ncap]
                    end

                    a2 := cap
                    a2 -= 1
                    a2 -= total
                    a1 := buf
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
                            goto .rd_loop
                        end
                        had_err = 1
                        goto .rd_done
                    end
                    if res0 == 0 then
                        goto .rd_done
                    end
                    total += res0
                    goto .rd_loop

                .rd_done:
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
                    a0 := buf
                    a1 := cap
                    invoke munmap_anon
                    res0 = 0
                    res1 = 0
                else
                    t0 = 0
                    mem8[buf + total] = t0
                    // Compact small files (<64KiB) into bump arena to avoid VMA proliferation
                    t0 := total
                    t0 += 1
                    movi @t1, 65536
                    if t0 <u t1 then
                        a0 := t0
                        invoke alloc
                        mem64[stack + frame.nbuf] = res0
                        a0 := res0
                        a1 := buf
                        a2 := total
                        a2 += 1
                        while a2 >=u 8 do
                            t0 = mem64[a1]
                            mem64[a0] = t0
                            a0 += 8
                            a1 += 8
                            a2 -= 8
                        end
                        while a2 ~= 0 do
                            t0 = mem8[a1]
                            mem8[a0] = t0
                            a0 += 1
                            a1 += 1
                            a2 -= 1
                        end
                        a0 := buf
                        a1 := cap
                        invoke munmap_anon
                        res0 = mem64[stack + frame.nbuf]
                        res1 := total
                    else
                        res0 := buf
                        res1 := total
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
// grow_out(arg0=additional_bytes_needed) — geometrically grows State.out_buf via mmap_anon
grow_out:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_old @ abi.s0, s_ocap @ abi.s1, s_len @ abi.s2, s_ncap @ abi.s3, s_new @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_old = mem64[state + defs.State.out_buf]
            s_ocap = mem64[state + defs.State.out_cap]
            s_len = mem64[state + defs.State.out_len]
            t0 := s_len
            t0 += a0
            if t0 <u s_len then
                goto .ovf
            end
            s_ncap := s_ocap
            if s_ncap == 0 then
                movi @s_ncap, defs.OUT_INIT_CAP
            end
            while s_ncap <u t0 do
                a1 := s_ncap
                a1 <<= 1
                if a1 <=u s_ncap then
                    goto .ovf
                end
                s_ncap := a1
            end
            a0 := s_ncap
            invoke mmap_anon
            s_new := r0
            // Copy s_len bytes from s_old to s_new
            a0 := s_new
            a1 := s_old
            a2 := s_len
            while a2 >=u 8 do
                t0 = mem64[a1]
                mem64[a0] = t0
                a0 += 8
                a1 += 8
                a2 -= 8
            end
            while a2 ~= 0 do
                t0 = mem8[a1]
                mem8[a0] = t0
                a0 += 1
                a1 += 1
                a2 -= 1
            end
            mem64[state + defs.State.out_buf] = s_new
            mem64[state + defs.State.out_cap] = s_ncap
            a0 := s_old
            a1 := s_ocap
            invoke munmap_anon
            goto .ret
        .ovf:
            a0 = 2
            addr.near @a1, .s_out_ovf
            invoke write_cstr
            a0 = 2
            invoke exit
        .ret:
        end
        ret
    end
.s_out_ovf: byte "fatal: output buffer overflow\n", 0

align 4
// out_bytes(arg0=buf, arg1=len)
out_bytes:
    do
        let src @ abi.arg0, cnt @ abi.arg1, dst @ abi.arg2, cur @ abi.arg3
        let cap @ abi.arg4, end_len @ abi.arg5
        let s_src @ abi.s0, s_cnt @ abi.s1
        dst = mem64[state + defs.State.out_buf]
        cur = mem64[state + defs.State.out_len]
        cap = mem64[state + defs.State.out_cap]
        end_len = cur
        end_len += cnt
        if end_len >=u cur then
            if end_len <=u cap then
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
        end
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_src := src
            s_cnt := cnt
            src := s_cnt
            invoke grow_out
            dst = mem64[state + defs.State.out_buf]
            cur = mem64[state + defs.State.out_len]
            end_len := cur
            end_len += s_cnt
            dst += cur
            src := s_src
            cnt := s_cnt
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
        end
        ret
    end

// out_cstr(arg0=cstr) — single-pass copy into growable out_buf
out_cstr:
    do
        let src @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let dst @ abi.arg2, len @ abi.arg3, cap @ abi.arg4, bval @ abi.arg5
        let s_src @ abi.s0
        bval = mem8[src]
        if bval:32 == 0 then
            ret
        end
        dst = mem64[state + defs.State.out_buf]
        len = mem64[state + defs.State.out_len]
        cap = mem64[state + defs.State.out_cap]
        // Fast path while buffer has space
        repeat
            if len >=u cap then
                goto .slow
            end
            mem8[dst + len] = bval
            len += 1
            src += 1
            bval = mem8[src]
        until bval:32 == 0
        mem64[state + defs.State.out_len] = len
        ret
    .slow:
        mem64[state + defs.State.out_len] = len
        frame save abi.lr, abi.s0, align 16
            s_src := src
            invoke strlen
            a1 := r0
            src := s_src
            invoke out_bytes
        end
        ret
    end

// out_ch(arg0=ch)
out_ch:
    do
        let bval @ abi.arg0, buf @ abi.arg1, len @ abi.arg2, cap @ abi.arg3
        let s_ch @ abi.s0
        buf = mem64[state + defs.State.out_buf]
        len = mem64[state + defs.State.out_len]
        cap = mem64[state + defs.State.out_cap]
        if len <u cap then
            mem8[buf + len] = bval
            len += 1
            mem64[state + defs.State.out_len] = len
            ret
        end
        frame save abi.lr, abi.s0, align 16
            s_ch := bval
            bval = 1
            invoke grow_out
            buf = mem64[state + defs.State.out_buf]
            len = mem64[state + defs.State.out_len]
            mem8[buf + len] = s_ch
            len += 1
            mem64[state + defs.State.out_len] = len
        end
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
            if rem <u cap then
                a0:32 += '0'
                mem8[val + rem] = a0
                rem += 1
                mem64[state + defs.State.out_len] = rem
                ret
            end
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
