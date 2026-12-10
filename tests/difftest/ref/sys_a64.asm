// System runtime, bump allocator, I/O, formatting, strings, paths, diagnostics

contract exit
    inputs    x0
    clobbers  x8
    noreturn
end
contract strlen
    inputs    x0
    outputs   x0
    clobbers  x1, x2, flags
    stack_max 0
    stack_net 0
end
contract streq
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x3, flags
    stack_max 0
    stack_net 0
end
contract tolower_char
    inputs    x0
    outputs   x0
    clobbers  flags
    stack_max 0
    stack_net 0
end
contract strcaseeq
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x3, flags
    stack_max 0
    stack_net 0
end
contract is_ident_start
    inputs    x0
    outputs   x0
    clobbers  flags
    stack_max 0
    stack_net 0
end
contract is_ident_char
    inputs    x0
    outputs   x0
    clobbers  flags
    stack_max 0
    stack_net 0
end
contract parse_u64
    inputs    x0
    outputs   x0, x1
    clobbers  x2..x5, flags
    stack_max 0
    stack_net 0
end
contract out_overflow_fatal
    inputs    x28
    clobbers  x0..x8, flags
    noreturn
end
contract out_push_byte
    inputs    x0, x28
    clobbers  x1..x3, flags
    stack_max 0
    stack_net 0
end
contract out_push_u16
    inputs    x0, x28
    clobbers  x1..x4, flags
    stack_max 0
    stack_net 0
end
contract out_push_u32
    inputs    x0, x28
    clobbers  x1..x4, flags
    stack_max 0
    stack_net 0
end
contract out_push_u64
    inputs    x0, x28
    clobbers  x1..x4, flags
    stack_max 0
    stack_net 0
end
contract out_bytes
    inputs    x0, x1, x28
    clobbers  x0..x6, flags
    stack_max 0
    stack_net 0
end
contract out_fill
    inputs    x0, x1, x28
    clobbers  x0..x6, flags
    stack_max 0
    stack_net 0
end

align 4
// exit(x0=code)
exit:
    mov x8, sapphire.SYS_EXIT
    svc 0

// alloc(x0=size) -> x0=zeroed 8-byte aligned pointer
alloc:
    add x0, x0, 7
    and x0, x0, ~7
    cbnz x0, .nonz
    mov x0, 8
.nonz:
    ldr x1, [x28, sapphire.ST_ARENA_CUR]
    add x2, x1, x0
    ldr x3, [x28, sapphire.ST_ARENA_END]
    cmp x2, x3
    b.gt .oom
    str x2, [x28, sapphire.ST_ARENA_CUR]
    mov x0, x1
    ret
.oom:
    mov x0, 2
    adr x1, .s_oom
    bl write_cstr
    mov x0, 2
    b exit
.s_oom: byte "fatal: out of arena memory\n", 0

align 4
// write_fd(x0=fd, x1=buf, x2=len)
write_fd:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    do native
        let fd @ x19, buf @ x20, rem @ x21
        let a0 @ x0, a1 @ x1, a2 @ x2
        fd = a0
        buf = a1
        rem = a2
        while rem ~= 0 do
            a0 = fd
            a1 = buf
            a2 = rem
            mov x8, sapphire.SYS_WRITE
            svc 0
            cmp x0, 0
            if flags.n then
                break
            elseif flags.z then
                break
            end
            buf = buf + a0
            rem = rem - a0
        end
    end
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// strlen(x0=s) -> x0=len
strlen:
    do native
        let start @ x0, p @ x1, ch @ x2
        p = start
        ch = mem8[p]
        if ch ~= 0 then
            repeat
                p = p + 1
                ch = mem8[p]
            until ch == 0
        end
        p = p - start
        start = p
        ret
    end

// write_cstr(x0=fd, x1=cstr)
write_cstr:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    mov x0, x1
    bl strlen
    mov x2, x0
    mov x0, x19
    mov x1, x20
    bl write_fd
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// write_dec(x0=fd, x1=signed i64)
write_dec:
    stp x29, x30, [sp, -64]!
    str x19, [sp, 16]
    do native
        let fd @ x19, a0 @ x0, val @ x1
        let ptr @ x2, end_p @ x3, is_neg @ x4, q @ x6
        fd = a0
        add x2, sp, 56
        end_p = ptr
        mov x4, 0
        cmp x1, 0
        if flags.n then
            neg x1, x1
            mov x4, 1
        end
        mov x5, 10
        repeat
            udiv x6, x1, x5
            msub x7, x6, x5, x1
            add w7, w7, '0'
            strb w7, [x2, -1]!
            val = q
        until val == 0
        if is_neg ~= 0 then
            mov w7, '-'
            strb w7, [x2, -1]!
        end
        a0 = fd
        val = ptr
        end_p = end_p - ptr
        ptr = end_p
        bl write_fd
    end
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// dep_record(x0=path) — records a read input file path (normalized + deduplicated) for --depfile
dep_record:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]

    bl path_normalize
    mov x19, x0                 // normalized path (arena-allocated)
    ldr x20, [x28, sapphire.ST_DEP_LIST]
    ldr x21, [x28, sapphire.ST_DEP_LEN]
    mov x22, 0
.dr_chk:
    cmp x22, x21
    b.ge .dr_add
    mov x0, x19
    ldr x1, [x20, x22, lsl 3]
    bl streq
    cbnz x0, .dr_ret
    add x22, x22, 1
    b .dr_chk
.dr_add:
    ldr x23, [x28, sapphire.ST_DEP_CAP]
    cmp x21, x23
    b.lt .dr_have
    lsl x9, x23, 1
    mov x10, 256
    cmp x23, 0
    csel x23, x10, x9, eq
    lsl x0, x23, 3
    bl alloc
    mov x11, x0
    mov x12, 0
.dr_cpy:
    cmp x12, x21
    b.ge .dr_cpy_done
    ldr x13, [x20, x12, lsl 3]
    str x13, [x11, x12, lsl 3]
    add x12, x12, 1
    b .dr_cpy
.dr_cpy_done:
    mov x20, x11
    str x20, [x28, sapphire.ST_DEP_LIST]
    str x23, [x28, sapphire.ST_DEP_CAP]
.dr_have:
    str x19, [x20, x21, lsl 3]
    add x21, x21, 1
    str x21, [x28, sapphire.ST_DEP_LEN]
.dr_ret:
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// read_file(x0=path) -> x0=buf (NUL terminated, 0 on error), x1=len
read_file:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x23, x0                 // save path for --depfile
    mov x1, x0
    mov x0, sapphire.AT_FDCWD
    mov x2, sapphire.O_RDONLY
    mov x3, 0
    mov x8, sapphire.SYS_OPENAT
    svc 0
    cmp x0, 0
    b.lt .fail
    mov x19, x0                 // fd

    // Allocate up to 16 MiB chunk from arena; shrink arena back to actual size after reading
    mov x20, 16 * 1024 * 1024
    ldp x21, x3, [x28, sapphire.ST_ARENA_CUR]
    add x2, x21, x20
    cmp x2, x3
    b.gt .fail_close
    mov x22, 0                  // total read
.rloop:
    sub x2, x20, x22
    sub x2, x2, 1
    cbz x2, .fail_close         // reject files >= 16 MiB instead of silent truncation
    mov x0, x19
    add x1, x21, x22
    mov x8, sapphire.SYS_READ
    svc 0
    cmp x0, 0
    b.le .rdone
    add x22, x22, x0
    b .rloop
.rdone:
    strb wzr, [x21, x22]
    // Advance arena by (x22 + 1) aligned to 8
    add x0, x22, 8
    and x0, x0, ~7
    add x0, x21, x0
    str x0, [x28, sapphire.ST_ARENA_CUR]

    mov x0, x19
    mov x8, sapphire.SYS_CLOSE
    svc 0

    ldr x0, [x28, sapphire.ST_DEP_PATH]
    cbz x0, .rf_nodep
    mov x0, x23
    bl dep_record
.rf_nodep:
    mov x0, x21
    mov x1, x22
    b .ret
.fail_close:
    mov x0, x19
    mov x8, sapphire.SYS_CLOSE
    svc 0
.fail:
    mov x0, 0
    mov x1, 0
.ret:
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// write_file(x0=path, x1=buf, x2=len) -> x0=0 on success, -1 on error
write_file:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x20, x1
    mov x21, x2

    mov x1, x0
    mov x0, sapphire.AT_FDCWD
    mov x2, sapphire.O_WRCREAT
    mov x3, 0x1a4               // 0644
    mov x8, sapphire.SYS_OPENAT
    svc 0
    cmp x0, 0
    b.lt .fail
    mov x19, x0

    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl write_fd

    mov x0, x19
    mov x8, sapphire.SYS_CLOSE
    svc 0
    mov x0, 0
    b .ret
.fail:
    mov x0, -1
.ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// ---- Output Buffer Helpers (ST_OUT_BUF / ST_OUT_LEN) ----

out_overflow_fatal:
    mov x0, 2
    adr x1, .s_out_ovf
    mov x2, 39
    mov x8, sapphire.SYS_WRITE
    svc 0
    mov x0, 2
    b exit
.s_out_ovf: byte "fatal: output buffer capacity exceeded\n", 0

align 4
// out_push_byte(w0=byte)
out_push_byte:
    ldp x1, x2, [x28, sapphire.ST_OUT_BUF]
    ldr x3, [x28, sapphire.ST_OUT_CAP]
    cmp x2, x3
    b.ge out_overflow_fatal
    strb w0, [x1, x2]
    add x2, x2, 1
    str x2, [x28, sapphire.ST_OUT_LEN]
    ret

// out_push_u16(w0=val) — direct little-endian 16-bit leaf store
out_push_u16:
    ldp x1, x2, [x28, sapphire.ST_OUT_BUF]
    ldr x3, [x28, sapphire.ST_OUT_CAP]
    add x4, x2, 2
    cmp x4, x3
    b.gt out_overflow_fatal
    strh w0, [x1, x2]
    str x4, [x28, sapphire.ST_OUT_LEN]
    ret

// out_push_u32(w0=val) — direct little-endian 32-bit leaf store
out_push_u32:
    ldp x1, x2, [x28, sapphire.ST_OUT_BUF]
    ldr x3, [x28, sapphire.ST_OUT_CAP]
    add x4, x2, 4
    cmp x4, x3
    b.gt out_overflow_fatal
    str w0, [x1, x2]
    str x4, [x28, sapphire.ST_OUT_LEN]
    ret

// out_push_u64(x0=val) — direct little-endian 64-bit leaf store
out_push_u64:
    ldp x1, x2, [x28, sapphire.ST_OUT_BUF]
    ldr x3, [x28, sapphire.ST_OUT_CAP]
    add x4, x2, 8
    cmp x4, x3
    b.gt out_overflow_fatal
    str x0, [x1, x2]
    str x4, [x28, sapphire.ST_OUT_LEN]
    ret

// out_bytes(x0=ptr, x1=len) — 8-byte word-wide copy + byte tail
out_bytes:
    ldp x2, x3, [x28, sapphire.ST_OUT_BUF]
    ldr x4, [x28, sapphire.ST_OUT_CAP]
    add x5, x3, x1
    cmp x5, x4
    b.gt out_overflow_fatal
    add x2, x2, x3
.w8:
    cmp x1, 8
    b.lo .b1
    ldr x6, [x0], 8
    str x6, [x2], 8
    sub x1, x1, 8
    b .w8
.b1:
    cbz x1, .done
    ldrb w6, [x0], 1
    strb w6, [x2], 1
    sub x1, x1, 1
    b .b1
.done:
    str x5, [x28, sapphire.ST_OUT_LEN]
    ret

// out_fill(w0=byte, x1=count) — 8-byte word-wide fill + byte tail
out_fill:
    ldp x2, x3, [x28, sapphire.ST_OUT_BUF]
    ldr x4, [x28, sapphire.ST_OUT_CAP]
    add x5, x3, x1
    cmp x5, x4
    b.gt out_overflow_fatal
    add x2, x2, x3
    and x0, x0, 0xff
    orr x6, x0, x0, lsl 8
    orr x6, x6, x6, lsl 16
    orr x6, x6, x6, lsl 32
.w8:
    cmp x1, 8
    b.lo .b1
    str x6, [x2], 8
    sub x1, x1, 8
    b .w8
.b1:
    cbz x1, .done
    strb w0, [x2], 1
    sub x1, x1, 1
    b .b1
.done:
    str x5, [x28, sapphire.ST_OUT_LEN]
    ret

// out_cstr(x0=cstr)
out_cstr:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    bl strlen
    mov x1, x0
    mov x0, x19
    bl out_bytes
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// out_hex(x0=u64 val) — prints "0x..." lowercase minimal hex
out_hex:
    stp x29, x30, [sp, -48]!
    str x19, [sp, 16]
    mov x19, x0
    mov w0, '0'
    bl out_push_byte
    mov w0, 'x'
    bl out_push_byte
    mov x0, x19
    bl out_hex_raw
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// out_hex_raw(x0=u64 val) — minimal hex without 0x prefix
out_hex_raw:
    stp x29, x30, [sp, -48]!
    do native
        let val @ x0, ptr @ x1, end_p @ x2
        let nib @ x4, ch @ x5, mask @ x6
        add x1, sp, 40
        end_p = ptr
        adr x3, hex_digits
        mov x6, 15
        repeat
            nib = val
            nib = nib & mask
            ldrb w5, [x3, x4]
            ptr = ptr - 1
            mem8[ptr] = ch
            val = val >> 4
        until val == 0
        val = ptr
        end_p = end_p - ptr
        ptr = end_p
        bl out_bytes
    end
    ldp x29, x30, [sp], 48
    ret

// out_hex_pad(x0=u64 val, x1=width nibbles)
out_hex_pad:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    do native
        let val @ x19, rem @ x20
        let a0 @ x0, a1 @ x1, sh @ x3, nib @ x4, mask @ x5
        val = a0
        rem = a1
        if rem ~= 0 then
            repeat
                rem = rem - 1
                sh = rem
                sh = sh << 2
                lsr x4, x19, x3
                mov x5, 15
                nib = nib & mask
                adr x2, hex_digits
                ldrb w0, [x2, x4]
                bl out_push_byte
            until rem == 0
        end
    end
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// out_dec(x0=signed i64)
out_dec:
    stp x29, x30, [sp, -48]!
    do native
        let val @ x0, ptr @ x1, end_p @ x2, is_neg @ x3, q @ x5
        add x1, sp, 44
        end_p = ptr
        mov x3, 0
        cmp x0, 0
        if flags.n then
            neg x0, x0
            mov x3, 1
        end
        mov x4, 10
        repeat
            udiv x5, x0, x4
            msub x6, x5, x4, x0
            add w6, w6, '0'
            strb w6, [x1, -1]!
            val = q
        until val == 0
        if is_neg ~= 0 then
            mov w6, '-'
            strb w6, [x1, -1]!
        end
        val = ptr
        end_p = end_p - ptr
        ptr = end_p
        bl out_bytes
    end
    ldp x29, x30, [sp], 48
    ret

// out_shex(x0=signed i64) — prints -0x... if negative, else 0x...
out_shex:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    cmp x19, 0
    b.ge .pos
    mov w0, '-'
    bl out_push_byte
    neg x19, x19
.pos:
    mov x0, x19
    bl out_hex
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

hex_digits: byte "0123456789abcdef"

align 4
// ---- String Helpers ----

// streq(x0=a, x1=b) -> x0=1 if equal, 0 otherwise
streq:
    do native
        let a @ x0, b @ x1, ca @ x2, cb @ x3
        repeat
            ca = mem8[a]
            cb = mem8[b]
            cmp x2, x3
            if flags.z then
                if ca == 0 then
                    mov x0, 1
                    ret
                end
            else
                break
            end
            a = a + 1
            b = b + 1
        until ca == 0
        mov x0, 0
        ret
    end

// tolower_char(w0) -> w0
tolower_char:
    cmp w0, 'A'
    b.lt .ret
    cmp w0, 'Z'
    b.gt .ret
    add w0, w0, 32
.ret:
    ret

// strcaseeq(x0=a, x1=b) -> x0=1 if ASCII case-insensitive equal, 0 otherwise
strcaseeq:
.loop:
    ldrb w2, [x0]
    ldrb w3, [x1]
    cmp w2, 'A'
    b.lt .c2
    cmp w2, 'Z'
    b.gt .c2
    add w2, w2, 32
.c2:
    cmp w3, 'A'
    b.lt .cmp
    cmp w3, 'Z'
    b.gt .cmp
    add w3, w3, 32
.cmp:
    cmp w2, w3
    b.ne .no
    cbz w2, .yes
    add x0, x0, 1
    add x1, x1, 1
    b .loop
.yes:
    mov x0, 1
    ret
.no:
    mov x0, 0
    ret

// strndup(x0=src, x1=len) -> x0=new NUL-terminated string (8-byte word-wide copy)
strndup:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    add x0, x20, 1
    bl alloc
    mov x1, x0
.w8:
    cmp x20, 8
    b.lo .b1
    ldr x2, [x19], 8
    str x2, [x1], 8
    sub x20, x20, 8
    b .w8
.b1:
    cbz x20, .nul
    ldrb w2, [x19], 1
    strb w2, [x1], 1
    sub x20, x20, 1
    b .b1
.nul:
    strb wzr, [x1]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// strdup_lower(x0=src) -> x0=new lowercased NUL-terminated string
strdup_lower:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    do native
        let src @ x19, len @ x20
        let dst @ x0, p @ x1, ch @ x2
        src = dst
        bl strlen
        len = dst
        dst = dst + 1
        bl alloc
        p = dst
        if len ~= 0 then
            repeat
                ch = mem8[src]
                cmp w2, 'A'
                b.lt .st
                cmp w2, 'Z'
                b.gt .st
                ch = ch + 32
            .st:
                mem8[p] = ch
                src = src + 1
                p = p + 1
                len = len - 1
            until len == 0
        end
        mov x2, 0
        mem8[p] = ch
    end
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// is_ident_start(w0) -> x0=1/0
is_ident_start:
    cmp w0, '_'
    b.eq .yes
    cmp w0, 'A'
    b.lt .no
    cmp w0, 'Z'
    b.le .yes
    cmp w0, 'a'
    b.lt .no
    cmp w0, 'z'
    b.le .yes
.no:
    mov x0, 0
    ret
.yes:
    mov x0, 1
    ret

// is_ident_char(w0) -> x0=1/0
is_ident_char:
    cmp w0, '0'
    b.lt .chk_a
    cmp w0, '9'
    b.le .yes
.chk_a:
    b is_ident_start
.yes:
    mov x0, 1
    ret

// is_valid_ident(x0=s) -> x0=1/0
is_valid_ident:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    do native
        let p @ x19, ch @ x0
        p = ch
        ch = mem8[p]
        bl is_ident_start
        if ch == 0 then
            goto .ret
        end
        p = p + 1
        ch = mem8[p]
        while ch ~= 0 do
            bl is_ident_char
            if ch == 0 then
                goto .ret
            end
            p = p + 1
            ch = mem8[p]
        end
        mov x0, 1
    .ret:
    end
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// parse_u64(x0=cstr) -> x0=val, x1=ok(1/0)
parse_u64:
    mov x2, 0                   // val
    ldrb w3, [x0]
    cbz w3, .fail
    cmp w3, '0'
    b.ne .dec
    ldrb w4, [x0, 1]
    cmp w4, 'x'
    b.eq .hex
    cmp w4, 'X'
    b.eq .hex
.dec:
    mov x5, 10
.dloop:
    ldrb w3, [x0]
    cbz w3, .ok
    sub w3, w3, '0'
    cmp w3, 9
    b.hi .fail
    madd x2, x2, x5, x3
    add x0, x0, 1
    b .dloop
.hex:
    ldrb w3, [x0, 2]!
    cbz w3, .fail
.hloop:
    ldrb w3, [x0]
    cbz w3, .ok
    cmp w3, '0'
    b.lt .fail
    cmp w3, '9'
    b.le .hd
    orr w3, w3, 32
    cmp w3, 'a'
    b.lt .fail
    cmp w3, 'f'
    b.gt .fail
    sub w3, w3, 'a'
    add w3, w3, 10
    b .hadd
.hd:
    sub w3, w3, '0'
.hadd:
    lsl x2, x2, 4
    orr x2, x2, x3
    add x0, x0, 1
    b .hloop
.ok:
    mov x0, x2
    mov x1, 1
    ret
.fail:
    mov x0, 0
    mov x1, 0
    ret

// ---- Path Helpers ----

// path_dirname(x0=path) -> x0=dir string
path_dirname:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, 0                  // last slash ptr
.find:
    ldrb w1, [x0]
    cbz w1, .found
    cmp w1, '/'
    b.ne .nx
    mov x20, x0
.nx:
    add x0, x0, 1
    b .find
.found:
    cbnz x20, .has_slash
    adr x0, .dot
    mov x1, 1
    bl strndup
    b .ret
.has_slash:
    cmp x20, x19
    b.ne .sub
    adr x0, .slash
    mov x1, 1
    bl strndup
    b .ret
.sub:
    mov x0, x19
    sub x1, x20, x19
    bl strndup
.ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
.dot:   byte ".", 0
.slash: byte "/", 0

align 4
// path_join(x0=dir, x1=rel) -> x0=joined path
path_join:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    ldrb w2, [x20]
    cmp w2, '/'
    b.eq .just_rel
    ldrb w2, [x19]
    cmp w2, '.'
    b.ne .join
    ldrb w2, [x19, 1]
    cbz w2, .just_rel
.join:
    mov x0, x19
    bl strlen
    mov x21, x0                 // dlen
    mov x0, x20
    bl strlen
    mov x22, x0                 // rlen
    add x0, x21, x22
    add x0, x0, 2
    bl alloc
    mov x2, 0
.c1:
    cmp x2, x21
    b.ge .sl
    ldrb w3, [x19, x2]
    strb w3, [x0, x2]
    add x2, x2, 1
    b .c1
.sl:
    mov w3, '/'
    strb w3, [x0, x21]
    add x4, x21, 1
    mov x2, 0
.c2:
    cmp x2, x22
    b.ge .nul
    ldrb w3, [x20, x2]
    add x5, x4, x2
    strb w3, [x0, x5]
    add x2, x2, 1
    b .c2
.nul:
    add x5, x4, x22
    strb wzr, [x0, x5]
    b .ret
.just_rel:
    mov x0, x20
    bl strlen
    mov x1, x0
    mov x0, x20
    bl strndup
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// path_module_name(x0=path) -> x0=basename without final .ext
path_module_name:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0                 // base
    mov x1, x0
.fsl:
    ldrb w2, [x1]
    cbz w2, .fdot_start
    cmp w2, '/'
    b.ne .fnx
    add x19, x1, 1
.fnx:
    add x1, x1, 1
    b .fsl
.fdot_start:
    mov x20, 0                  // last dot ptr
    mov x1, x19
.fdot:
    ldrb w2, [x1]
    cbz w2, .fdone
    cmp w2, '.'
    b.ne .dnx
    mov x20, x1
.dnx:
    add x1, x1, 1
    b .fdot
.fdone:
    cbz x20, .full
    cmp x20, x19
    b.eq .full
    mov x0, x19
    sub x1, x20, x19
    bl strndup
    b .ret
.full:
    mov x0, x19
    sub x1, x1, x19
    bl strndup
.ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// path_normalize(x0=path) -> x0=normalized path (collapses ./ and foo/..)
path_normalize:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0
    ldrb w20, [x19]             // abs if '/'
    cmp w20, '/'
    cset x20, eq
    // Allocate parts array (up to 128 ptrs) and copy of path
    mov x0, 128 * 8
    bl alloc
    mov x21, x0                 // parts[]
    mov x22, 0                  // nparts
    mov x0, x19
    bl strlen
    mov x1, x0
    mov x0, x19
    bl strndup
    mov x23, x0                 // p
.ploop:
    ldrb w1, [x23]
    cbz w1, .build
    cmp w1, '/'
    b.ne .tok
    add x23, x23, 1
    b .ploop
.tok:
    mov x24, x23                // start
.tloop:
    ldrb w1, [x23]
    cbz w1, .tend
    cmp w1, '/'
    b.eq .tslash
    add x23, x23, 1
    b .tloop
.tslash:
    strb wzr, [x23], 1
.tend:
    // "." -> skip
    mov x0, x24
    adr x1, .s_dot
    bl streq
    cbnz x0, .ploop
    // ".." -> pop if possible
    mov x0, x24
    adr x1, .s_dotdot
    bl streq
    cbz x0, .push_part
    cbz x22, .dotdot_push
    sub x2, x22, 1
    ldr x0, [x21, x2, lsl 3]
    adr x1, .s_dotdot
    bl streq
    cbnz x0, .dotdot_push
    sub x22, x22, 1
    b .ploop
.dotdot_push:
    cbnz x20, .ploop            // root ignores leading ..
.push_part:
    cmp x22, 128
    b.ge .ploop
    str x24, [x21, x22, lsl 3]
    add x22, x22, 1
    b .ploop

.build:
    mov x0, x19
    bl strlen
    add x0, x0, 4
    bl alloc
    mov x19, x0                 // out
    mov x23, x0                 // cur
    cbz x20, .bparts
    mov w1, '/'
    strb w1, [x23], 1
.bparts:
    mov x24, 0
.bloop:
    cmp x24, x22
    b.ge .bdone
    cbz x24, .bcpy
    mov w1, '/'
    strb w1, [x23], 1
.bcpy:
    ldr x1, [x21, x24, lsl 3]
.bcl:
    ldrb w2, [x1], 1
    cbz w2, .bnext
    strb w2, [x23], 1
    b .bcl
.bnext:
    add x24, x24, 1
    b .bloop
.bdone:
    cmp x23, x19
    b.ne .bterm
    mov w1, '.'
    strb w1, [x23], 1
.bterm:
    strb wzr, [x23]
    mov x0, x19
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
.s_dot:    byte ".", 0
.s_dotdot: byte "..", 0

align 4
// ---- Diagnostics ----

// diag_err(x0=file, x1=line, x2=msg)
diag_err:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    do native
        let file @ x19, line @ x20, msg @ x21
        let a0 @ x0, a1 @ x1, a2 @ x2, errs @ x3
        file = a0
        line = a1
        msg = a2

        ldr x3, [x28, sapphire.ST_ERR_COUNT]
        errs = errs + 1
        str x3, [x28, sapphire.ST_ERR_COUNT]

        ldr x4, [x28, sapphire.ST_DIAG_QUIET]
        cbnz x4, .de_ret

        if file ~= 0 then
            mov x0, 2
            a1 = file
            bl write_cstr
            mov x0, 2
            adr x1, .s_colon
            bl write_cstr
            mov x0, 2
            a1 = line
            bl write_dec
            mov x0, 2
            adr x1, .s_colsp
            bl write_cstr
        end
        mov x0, 2
        adr x1, .s_err
        bl write_cstr
        mov x0, 2
        a1 = msg
        bl write_cstr
        mov x0, 2
        adr x1, .s_nl
        bl write_cstr
    end
.de_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.s_colon: byte ":", 0
.s_colsp: byte ": ", 0
.s_err:   byte "error: ", 0
.s_nl:    byte "\n", 0

align 4
// ---- 128-bit Exact Arithmetic Helpers ----
// Value is (x0=lo, x1=hi) two's complement signed 128-bit

// i128_fits_signed(x0=lo, x1=hi, x2=bits [1..64]) -> x0=1/0
i128_fits_signed:
    cmp x2, 64
    b.eq .f64
    sub x3, x2, 1
    mov x4, 1
    lsl x4, x4, x3              // 2^(bits-1)
    sub x5, x4, 1               // max = 2^(bits-1)-1
    neg x6, x4                  // min = -2^(bits-1)
    // If hi == 0: ok iff lo <= max
    cbnz x1, .chk_neg
    cmp x0, x5
    cset x0, ls
    ret
.chk_neg:
    cmn x1, 1
    b.ne .no
    cmp x0, x6
    cset x0, hs
    ret
.f64:
    cbnz x1, .f64_neg
    tbnz x0, 63, .no
    mov x0, 1
    ret
.f64_neg:
    cmn x1, 1
    b.ne .no
    tbz x0, 63, .no
    mov x0, 1
    ret
.no:
    mov x0, 0
    ret

// i128_fits_unsigned(x0=lo, x1=hi, x2=bits [1..64]) -> x0=1/0
i128_fits_unsigned:
    cbnz x1, .no
    cmp x2, 64
    b.eq .yes
    mov x3, 1
    lsl x3, x3, x2
    sub x3, x3, 1
    cmp x0, x3
    cset x0, ls
    ret
.yes:
    mov x0, 1
    ret
.no:
    mov x0, 0
    ret

// i128_fits_data_width(x0=lo, x1=hi, x2=bits [8,16,32,64]) -> x0=1/0
// Accepts [-2^(W-1), 2^W - 1]
i128_fits_data_width:
    cmp x2, 64
    b.eq .w64
    cbnz x1, .wneg
    mov x3, 1
    lsl x3, x3, x2
    sub x3, x3, 1
    cmp x0, x3
    cset x0, ls
    ret
.wneg:
    cmn x1, 1
    b.ne .no
    sub x3, x2, 1
    mov x4, 1
    lsl x4, x4, x3
    neg x4, x4
    cmp x0, x4
    cset x0, hs
    ret
.w64:
    cbz x1, .yes
    cmn x1, 1
    b.ne .no
    tbz x0, 63, .no
.yes:
    mov x0, 1
    ret
.no:
    mov x0, 0
    ret

// str_join_dot(x0=a, x1=b) -> x0="a.b" (arena-allocated)
str_join_dot:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0                 // a
    mov x20, x1                 // b
    bl strlen
    mov x21, x0                 // la
    mov x0, x20
    bl strlen
    mov x22, x0                 // lb
    add x0, x21, x22
    add x0, x0, 2
    bl alloc
    mov x23, x0                 // dst
    mov x1, x19
    mov x2, x21
    cbz x2, .dot
.ca:
    ldrb w3, [x1], 1
    strb w3, [x0], 1
    sub x2, x2, 1
    cbnz x2, .ca
.dot:
    mov w3, '.'
    strb w3, [x0], 1
    mov x1, x20
    mov x2, x22
    cbz x2, .nul
.cb:
    ldrb w3, [x1], 1
    strb w3, [x0], 1
    sub x2, x2, 1
    cbnz x2, .cb
.nul:
    strb wzr, [x0]
    mov x0, x23
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// str_has_char(x0=s, x1=ch) -> x0=1 if found else 0
str_has_char:
.lp:
    ldrb w2, [x0], 1
    cbz w2, .no
    cmp w2, w1
    b.ne .lp
    mov x0, 1
    ret
.no:
    mov x0, 0
    ret

// i128_cmp(x0=a.lo, x1=a.hi, x2=b.lo, x3=b.hi) -> x0 = -1, 0, or +1 (signed 128-bit)
i128_cmp:
    cmp x1, x3
    b.lt .lt
    b.gt .gt
    cmp x0, x2
    b.lo .lt
    b.hi .gt
    mov x0, 0
    ret
.lt:
    mov x0, -1
    ret
.gt:
    mov x0, 1
    ret

// parse_i64(x0=str) -> x0=val, x1=ok(1/0); handles optional leading '-' and 0x/0b/dec
parse_i64:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, 0                  // is_neg
    ldrb w1, [x0]
    cbz w1, .fail
    cmp w1, '-'
    b.ne .go
    mov x19, 1
    add x0, x0, 1
.go:
    bl parse_u64
    cbz x1, .fail
    cbz x19, .ok
    neg x0, x0
.ok:
    mov x1, 1
    b .ret
.fail:
    mov x0, 0
    mov x1, 0
.ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
