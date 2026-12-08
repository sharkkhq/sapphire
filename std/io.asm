// std/io.asm — Layer 2: Buffered I/O over Linux file descriptors (BufWriter, BufReader)
// Dependencies: Layer 0 (std/abi/linux.asm)
// Portable dual-arch (`aapcs64`, `sysv_x64`), explicit caller-owned buffers, 0 bytes on import.
// Regions: text

import "abi/linux.asm" as lsys

struct BufWriter, layout=c
    fd:  i64
    buf: u64
    cap: u64
    len: u64
end
assert BufWriter.SIZE == 32
assert BufWriter.fd == 0
assert BufWriter.buf == 8
assert BufWriter.cap == 16
assert BufWriter.len == 24

struct BufReader, layout=c
    fd:      i64
    buf:     u64
    cap:     u64
    pos:     u64
    end_pos: u64    // valid end offset in buf ('end' is a Kyogre block keyword)
end
assert BufReader.SIZE == 40
assert BufReader.fd == 0
assert BufReader.buf == 8
assert BufReader.cap == 16
assert BufReader.pos == 24
assert BufReader.end_pos == 32

if_arch x86
    bits 64
end

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function writer_init(bw: *BufWriter, fd: i32, buf: *u8, cap: usize)
contract writer_init
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function writer_flush(bw: *BufWriter): isize
contract writer_flush
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 64
    stack_net 0
end

// hydro: function writer_write(bw: *BufWriter, src: *const u8, len: usize): isize
contract writer_write
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 144
    stack_net 0
end

// hydro: function writer_write_byte(bw: *BufWriter, b: u8): isize
contract writer_write_byte
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 192
    stack_net 0
end

// hydro: function writer_write_cstr(bw: *BufWriter, s: *const u8): isize
contract writer_write_cstr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 144
    stack_net 0
end

// hydro: function reader_init(br: *BufReader, fd: i32, buf: *u8, cap: usize)
contract reader_init
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function reader_read(br: *BufReader, dst: *u8, len: usize): isize
contract reader_read
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 64
    stack_net 0
end

// hydro: function reader_read_line(br: *BufReader, dst: *u8, cap: usize): isize
contract reader_read_line
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 80
    stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// Initialize BufWriter with caller-owned buffer
writer_init:
    do
        let bw @ abi.arg0, fd @ abi.arg1, buf @ abi.arg2, cap @ abi.arg3
        let tmp @ abi.t0

        tmp = sext32(fd)
        mem64[bw + BufWriter.fd] = tmp
        mem64[bw + BufWriter.buf] = buf
        mem64[bw + BufWriter.cap] = cap
        tmp = 0
        mem64[bw + BufWriter.len] = tmp
        ret
    end

// Flush all buffered bytes handling short writes and EINTR.
// Returns 0 on success or -errno on error (keeping remaining bytes at buf[0..rem)).
writer_flush:
    do
        let bw_in @ abi.arg0
        let bw @ abi.s0, buf @ abi.s1, off @ abi.s2, rem @ abi.s3
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let idx @ abi.arg3, tmp @ abi.t0, b @ abi.t1
        let res @ abi.ret0

        frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
            bw = bw_in
            res = 0
            rem = mem64[bw + BufWriter.len]
            if rem ~= 0 then
                buf = mem64[bw + BufWriter.buf]
                off = 0
                while rem ~= 0 do
                    a0 = mem64[bw + BufWriter.fd]
                    a1 = buf
                    a1 += off
                    a2 = rem
                    if_arch aarch64
                        sys_trap lsys.SYS_WRITE
                    elseif_arch x86
                        sys_trap lsys.SYS_WRITE
                    end

                    if res <s 0 then
                        tmp = res
                        tmp = -tmp
                        if tmp == lsys.EINTR then
                            // Retry interrupted write
                        else
                            // Real error: shift unwritten bytes down to buf[0..rem)
                            if off ~= 0 then
                                idx = 0
                                while idx <u rem do
                                    a1 = off
                                    a1 += idx
                                    b = mem8[buf + a1]
                                    mem8[buf + idx] = b
                                    idx += 1
                                end
                                mem64[bw + BufWriter.len] = rem
                            end
                            break
                        end
                    else
                        if res == 0 then
                            // Zero-length write on fd: avoid infinite loop, return -EIO
                            if off ~= 0 then
                                idx = 0
                                while idx <u rem do
                                    a1 = off
                                    a1 += idx
                                    b = mem8[buf + a1]
                                    mem8[buf + idx] = b
                                    idx += 1
                                end
                                mem64[bw + BufWriter.len] = rem
                            end
                            res = lsys.EIO
                            res = -res
                            break
                        else
                            off += res
                            rem -= res
                        end
                    end
                end

                if rem == 0 then
                    tmp = 0
                    mem64[bw + BufWriter.len] = tmp
                    res = 0
                end
            end
        end
        ret
    end

// Write len bytes from src through BufWriter.
// Buffers into buf, auto-flushes when full, writes directly if len >= cap.
// Returns len on success or -errno on error.
writer_write:
    do
        let bw_in @ abi.arg0, src_in @ abi.arg1, len_in @ abi.arg2
        let bw @ abi.s0, src @ abi.s1, total @ abi.s2
        let off @ abi.s3, rem @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let cur @ abi.arg3, cap @ abi.arg4, avail @ abi.arg5
        let dst @ abi.t0, b @ abi.t1
        let res @ abi.ret0

        if len_in == 0 then
            res = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            bw = bw_in
            src = src_in
            total = len_in

            cur = mem64[bw + BufWriter.len]
            cap = mem64[bw + BufWriter.cap]
            avail = cap
            avail -= cur

            if total <=u avail then
                // Fast path: fits in remaining buffer space
                dst = mem64[bw + BufWriter.buf]
                dst += cur
                off = 0
                while off <u total do
                    b = mem8[src + off]
                    mem8[dst + off] = b
                    off += 1
                end
                cur += total
                mem64[bw + BufWriter.len] = cur
                res = total
            else
                if total <u cap then
                    // Fill remaining space in buf, flush, then buffer remainder
                    dst = mem64[bw + BufWriter.buf]
                    dst += cur
                    off = 0
                    while off <u avail do
                        b = mem8[src + off]
                        mem8[dst + off] = b
                        off += 1
                    end
                    mem64[bw + BufWriter.len] = cap
                    rem = total
                    rem -= avail
                    src += avail

                    a0 = bw
                    invoke writer_flush
                    if res >=s 0 then
                        dst = mem64[bw + BufWriter.buf]
                        off = 0
                        while off <u rem do
                            b = mem8[src + off]
                            mem8[dst + off] = b
                            off += 1
                        end
                        mem64[bw + BufWriter.len] = rem
                        res = total
                    end
                else
                    // Chunk >= cap: flush existing buffer first, then write directly
                    res = 0
                    if cur ~= 0 then
                        a0 = bw
                        invoke writer_flush
                    end
                    if res >=s 0 then
                        off = 0
                        rem = total
                        while rem ~= 0 do
                            a0 = mem64[bw + BufWriter.fd]
                            a1 = src
                            a1 += off
                            a2 = rem
                            if_arch aarch64
                                sys_trap lsys.SYS_WRITE
                            elseif_arch x86
                                sys_trap lsys.SYS_WRITE
                            end

                            if res <s 0 then
                                dst = res
                                dst = -dst
                                if dst == lsys.EINTR then
                                    // Retry
                                else
                                    break
                                end
                            else
                                if res == 0 then
                                    res = lsys.EIO
                                    res = -res
                                    break
                                else
                                    off += res
                                    rem -= res
                                end
                            end
                        end
                        if rem == 0 then
                            res = total
                        end
                    end
                end
            end
        end
        ret
    end

// Write a single byte to BufWriter -> 1 or -errno
writer_write_byte:
    do
        let bw_in @ abi.arg0, b_in @ abi.arg1
        let bw @ abi.s0, bv @ abi.s1
        let cur @ abi.arg2, cap @ abi.arg3, buf @ abi.t0
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0

        cur = mem64[bw_in + BufWriter.len]
        cap = mem64[bw_in + BufWriter.cap]
        if cur <u cap then
            buf = mem64[bw_in + BufWriter.buf]
            mem8[buf + cur] = b_in
            cur += 1
            mem64[bw_in + BufWriter.len] = cur
            res = 1
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, locals(tmp_b: u8), align 16
            bw = bw_in
            bv = b_in
            cap = mem64[bw + BufWriter.cap]
            if cap == 0 then
                mem8[stack + frame.tmp_b] = bv
                a0 = bw
                addr_stack @a1, frame.tmp_b
                a2 = 1
                invoke writer_write
            else
                a0 = bw
                invoke writer_flush
                if res >=s 0 then
                    buf = mem64[bw + BufWriter.buf]
                    mem8[buf] = bv
                    cur = 1
                    mem64[bw + BufWriter.len] = cur
                    res = 1
                end
            end
        end
        ret
    end

// Write NUL-terminated C string to BufWriter -> bytes written or -errno
writer_write_cstr:
    do
        let bw @ abi.arg0, s @ abi.arg1, slen @ abi.arg2
        let ch_b @ abi.t0

        slen = 0
        ch_b = mem8[s]
        if ch_b ~= 0 then
            repeat
                slen += 1
                ch_b = mem8[s + slen]
            until ch_b == 0
        end
        tail_invoke writer_write
    end

// Initialize BufReader with caller-owned buffer
reader_init:
    do
        let br @ abi.arg0, fd @ abi.arg1, buf @ abi.arg2, cap @ abi.arg3
        let tmp @ abi.t0

        tmp = sext32(fd)
        mem64[br + BufReader.fd] = tmp
        mem64[br + BufReader.buf] = buf
        mem64[br + BufReader.cap] = cap
        tmp = 0
        mem64[br + BufReader.pos] = tmp
        mem64[br + BufReader.end_pos] = tmp
        ret
    end

// Read up to len bytes from BufReader into dst.
// Serves from internal buffer first; refills on empty retrying EINTR.
// Returns bytes read, 0 on EOF, or -errno.
reader_read:
    do
        let br_in @ abi.arg0, dst_in @ abi.arg1, len_in @ abi.arg2
        let br @ abi.s0, dst @ abi.s1, want @ abi.s2
        let pos @ abi.arg3, endp @ abi.arg4
        let buf @ abi.t0, b @ abi.t1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0

        if len_in == 0 then
            res = 0
            ret
        end

        frame save abi.s0, abi.s1, abi.s2, align 16
            br = br_in
            dst = dst_in
            want = len_in

            pos = mem64[br + BufReader.pos]
            endp = mem64[br + BufReader.end_pos]
            if pos <u endp then
                // Serve from buffered data
                a2 = endp
                a2 -= pos
                if want <u a2 then
                    a2 = want
                end
                buf = mem64[br + BufReader.buf]
                buf += pos
                a1 = 0
                while a1 <u a2 do
                    b = mem8[buf + a1]
                    mem8[dst + a1] = b
                    a1 += 1
                end
                pos += a2
                mem64[br + BufReader.pos] = pos
                res = a2
            else
                // Refill internal buffer retrying EINTR
                repeat
                    a0 = mem64[br + BufReader.fd]
                    a1 = mem64[br + BufReader.buf]
                    a2 = mem64[br + BufReader.cap]
                    if_arch aarch64
                        sys_trap lsys.SYS_READ
                    elseif_arch x86
                        sys_trap lsys.SYS_READ
                    end
                    buf = 1
                    if res <s 0 then
                        b = res
                        b = -b
                        if b == lsys.EINTR then
                            buf = 0
                        end
                    end
                until buf ~= 0

                if res == 0 then
                    buf = 0
                    mem64[br + BufReader.pos] = buf
                    mem64[br + BufReader.end_pos] = buf
                else
                    if res >s 0 then
                        endp = res
                        a2 = endp
                        if want <u a2 then
                            a2 = want
                        end
                        buf = mem64[br + BufReader.buf]
                        a1 = 0
                        while a1 <u a2 do
                            b = mem8[buf + a1]
                            mem8[dst + a1] = b
                            a1 += 1
                        end
                        mem64[br + BufReader.pos] = a2
                        mem64[br + BufReader.end_pos] = endp
                        res = a2
                    end
                end
            end
        end
        ret
    end

// Read a line up to '\n' inclusive or EOF into dst[0..cap).
// Returns bytes written, 0 on clean EOF, -ENOSPC if line exceeds cap, or -errno.
reader_read_line:
    do
        let br_in @ abi.arg0, dst_in @ abi.arg1, cap_in @ abi.arg2
        let br @ abi.s0, dst @ abi.s1, cap @ abi.s2
        let written @ abi.s3, pos @ abi.s4, endp @ abi.s5
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let buf @ abi.arg3, b @ abi.t0, tmp @ abi.t1
        let res @ abi.ret0

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            br = br_in
            dst = dst_in
            cap = cap_in
            written = 0
            res = 0
            pos = mem64[br + BufReader.pos]
            endp = mem64[br + BufReader.end_pos]

            repeat
                if pos == endp then
                    // Refill internal buffer retrying EINTR
                    repeat
                        a0 = mem64[br + BufReader.fd]
                        a1 = mem64[br + BufReader.buf]
                        a2 = mem64[br + BufReader.cap]
                        if_arch aarch64
                            sys_trap lsys.SYS_READ
                        elseif_arch x86
                            sys_trap lsys.SYS_READ
                        end
                        b = 1
                        if res <s 0 then
                            tmp = res
                            tmp = -tmp
                            if tmp == lsys.EINTR then
                                b = 0
                            end
                        end
                    until b ~= 0

                    if res <s 0 then
                        tmp = 0
                        mem64[br + BufReader.pos] = tmp
                        mem64[br + BufReader.end_pos] = tmp
                        break
                    end
                    if res == 0 then
                        tmp = 0
                        mem64[br + BufReader.pos] = tmp
                        mem64[br + BufReader.end_pos] = tmp
                        res = written
                        break
                    end
                    pos = 0
                    endp = res
                end

                buf = mem64[br + BufReader.buf]
                tmp = 0
                while pos <u endp do
                    if written == cap then
                        mem64[br + BufReader.pos] = pos
                        mem64[br + BufReader.end_pos] = endp
                        res = lsys.ENOSPC
                        res = -res
                        tmp = 1
                        break
                    end
                    b = mem8[buf + pos]
                    mem8[dst + written] = b
                    pos += 1
                    written += 1
                    if b == 10 then
                        mem64[br + BufReader.pos] = pos
                        mem64[br + BufReader.end_pos] = endp
                        res = written
                        tmp = 1
                        break
                    end
                end
            until tmp ~= 0
        end
        ret
    end
end
