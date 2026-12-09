// std/ds/bytebuf.asm — Layer 1: Freestanding growable byte buffer (+ optional float fmt & Linux mremap regions)
// Dependencies: Layer 0 (std/abi/linux.asm, referenced ONLY inside `region linux`),
//               Layer 1 (std/fmt_float.asm, referenced ONLY inside `region text_fmt`)
// Portable dual-arch (`aapcs64`, `sysv_x64`), 0 bytes emitted on import.
// Regions: text (Layer 1 freestanding), text_fmt (optional shortest float helpers), linux (optional mremap-growable helpers)

import "../abi/linux.asm" as sys
import "../fmt_float.asm" as ff

FLAG_MMAP     = 1
ERR_OVERFLOW  = 1
ERR_INVALID   = 2
ERR_MMAP      = 4

struct ByteBuf, layout=c
    data:  u64      // +0
    len:   u64      // +8
    cap:   u64      // +16
    flags: u32      // +24
    err:   u32      // +28 (sticky error bitmask; cleared by reset)
end
assert ByteBuf.SIZE == 32
assert ByteBuf.ALIGN == 8
assert ByteBuf.data == 0
assert ByteBuf.len == 8
assert ByteBuf.cap == 16
assert ByteBuf.flags == 24
assert ByteBuf.err == 28

if_arch x86
    bits 64
end

// ============================================================================
// Contracts (Unified Portable ABI) — Core Freestanding (`region text`)
// ============================================================================

// hydro: function init(bb: *ByteBuf, buf: *u8, cap: usize): bool
contract init
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function reset(bb: *ByteBuf)
contract reset
    inputs    abi.arg0
    outputs   none
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function truncate(bb: *ByteBuf, new_len: usize): bool
contract truncate
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function len(bb: *const ByteBuf): usize
contract len
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

// hydro: function capacity(bb: *const ByteBuf): usize
contract capacity
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

// hydro: function data(bb: *const ByteBuf): *u8
contract data
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

// hydro: function remaining(bb: *const ByteBuf): usize
contract remaining
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function error(bb: *const ByteBuf): u32
contract error
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

// hydro: function ensure_capacity(bb: *ByteBuf, extra: usize): bool
contract ensure_capacity
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function push_bytes(bb: *ByteBuf, src: *const u8, n: usize): bool
contract push_bytes
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function push_u8(bb: *ByteBuf, v: u8): bool
contract push_u8
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function push_u16_le(bb: *ByteBuf, v: u16): bool
contract push_u16_le
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function push_u16_be(bb: *ByteBuf, v: u16): bool
contract push_u16_be
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function push_u32_le(bb: *ByteBuf, v: u32): bool
contract push_u32_le
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function push_u32_be(bb: *ByteBuf, v: u32): bool
contract push_u32_be
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function push_u64_le(bb: *ByteBuf, v: u64): bool
contract push_u64_le
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function push_u64_be(bb: *ByteBuf, v: u64): bool
contract push_u64_be
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function push_cstr(bb: *ByteBuf, cstr: *const u8): bool
contract push_cstr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function push_u64_dec(bb: *ByteBuf, v: u64): bool
contract push_u64_dec
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function push_i64_dec(bb: *ByteBuf, v: i64): bool
contract push_i64_dec
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// ============================================================================
// Contracts (Unified Portable ABI) — Optional Float Formatting (`region text_fmt`)
// ============================================================================

// hydro: function push_f64_short(bb: *ByteBuf, bits: u64): bool
contract push_f64_short
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

// hydro: function push_f32_short(bb: *ByteBuf, bits: u32): bool
contract push_f32_short
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

// ============================================================================
// Contracts (Unified Portable ABI) — Optional Linux Region (`region linux`)
// ============================================================================

// hydro: function init_mmap(bb: *ByteBuf, initial_cap: usize): bool
contract init_mmap
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

// hydro: function ensure_capacity_mmap(bb: *ByteBuf, extra: usize): bool
contract ensure_capacity_mmap
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

// hydro: function push_bytes_mmap(bb: *ByteBuf, src: *const u8, n: usize): bool
contract push_bytes_mmap
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 80
    stack_net 0
end

// hydro: function destroy_mmap(bb: *ByteBuf): bool
contract destroy_mmap
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

// ============================================================================
// Core Freestanding Code Region (`region text`, Layer 1)
// ============================================================================
region text, align=16

init:
    do
        let bb @ abi.arg0, buf @ abi.arg1, cap @ abi.arg2
        let tmp @ abi.t0
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        if cap ~= 0 then
            if buf == 0 then
                out = 0
                ret
            end
        end
        tmp = buf
        tmp += cap
        if tmp <u buf then
            out = 0
            ret
        end

        mem64[bb + ByteBuf.data] = buf
        tmp = 0
        mem64[bb + ByteBuf.len] = tmp
        mem64[bb + ByteBuf.cap] = cap
        mem32[bb + ByteBuf.flags] = tmp:32
        mem32[bb + ByteBuf.err] = tmp:32
        out = 1
        ret
    end

reset:
    do
        let bb @ abi.arg0
        let z @ abi.t0

        if bb ~= 0 then
            z = 0
            mem64[bb + ByteBuf.len] = z
            mem32[bb + ByteBuf.err] = z:32
        end
        ret
    end

truncate:
    do
        let bb @ abi.arg0, new_len @ abi.arg1
        let cur @ abi.t0
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        cur = mem64[bb + ByteBuf.len]
        if new_len >u cur then
            out = 0
            ret
        end
        mem64[bb + ByteBuf.len] = new_len
        out = 1
        ret
    end

len:
    do
        let bb @ abi.arg0
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        out = mem64[bb + ByteBuf.len]
        ret
    end

capacity:
    do
        let bb @ abi.arg0
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        out = mem64[bb + ByteBuf.cap]
        ret
    end

data:
    do
        let bb @ abi.arg0
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        out = mem64[bb + ByteBuf.data]
        ret
    end

remaining:
    do
        let bb @ abi.arg0
        let c @ abi.t0, l @ abi.t1
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        c = mem64[bb + ByteBuf.cap]
        l = mem64[bb + ByteBuf.len]
        if l >=u c then
            out = 0
            ret
        end
        c -= l
        out = c
        ret
    end

error:
    do
        let bb @ abi.arg0
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        out = mem32[bb + ByteBuf.err]
        ret
    end

ensure_capacity:
    do
        let bb @ abi.arg0, extra @ abi.arg1
        let c @ abi.t0, l @ abi.t1
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        c = mem64[bb + ByteBuf.cap]
        l = mem64[bb + ByteBuf.len]
        if l >u c then
            c = 0
        else
            c -= l
        end
        if extra >u c then
            l = mem32[bb + ByteBuf.err]
            l |= ERR_OVERFLOW
            mem32[bb + ByteBuf.err] = l:32
            out = 0
            ret
        end
        out = 1
        ret
    end

push_bytes:
    do
        let bb @ abi.arg0, src @ abi.arg1, n @ abi.arg2
        let dst @ abi.arg3, l @ abi.arg4, c @ abi.arg5
        let idx @ abi.t0, b @ abi.t1
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        if n == 0 then
            out = 1
            ret
        end
        if src == 0 then
            b = mem32[bb + ByteBuf.err]
            b |= ERR_INVALID
            mem32[bb + ByteBuf.err] = b:32
            out = 0
            ret
        end

        c = mem64[bb + ByteBuf.cap]
        l = mem64[bb + ByteBuf.len]
        if l >u c then
            c = 0
        else
            c -= l
        end
        if n >u c then
            b = mem32[bb + ByteBuf.err]
            b |= ERR_OVERFLOW
            mem32[bb + ByteBuf.err] = b:32
            out = 0
            ret
        end

        dst = mem64[bb + ByteBuf.data]
        dst += l

        // Memmove-safe copy: backward if dst >u src && (dst - src) <u n, else forward
        if dst >u src then
            idx = dst
            idx -= src
            if idx <u n then
                idx = n
                while idx ~= 0 do
                    idx -= 1
                    b = mem8[src + idx]
                    mem8[dst + idx] = b
                end
            else
                idx = 0
                while idx <u n do
                    b = mem8[src + idx]
                    mem8[dst + idx] = b
                    idx += 1
                end
            end
        else
            idx = 0
            while idx <u n do
                b = mem8[src + idx]
                mem8[dst + idx] = b
                idx += 1
            end
        end

        l += n
        mem64[bb + ByteBuf.len] = l
        out = 1
        ret
    end

push_u8:
    do
        let bb @ abi.arg0, v @ abi.arg1
        let dst @ abi.arg2
        let c @ abi.t0, l @ abi.t1
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        c = mem64[bb + ByteBuf.cap]
        l = mem64[bb + ByteBuf.len]
        if l >u c then
            c = 0
        else
            c -= l
        end
        if c <u 1 then
            c = mem32[bb + ByteBuf.err]
            c |= ERR_OVERFLOW
            mem32[bb + ByteBuf.err] = c:32
            out = 0
            ret
        end
        dst = mem64[bb + ByteBuf.data]
        dst += l
        mem8[dst] = v
        l += 1
        mem64[bb + ByteBuf.len] = l
        out = 1
        ret
    end

push_u16_le:
    do
        let bb @ abi.arg0, v @ abi.arg1
        let dst @ abi.arg2
        let c @ abi.t0, l @ abi.t1
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        c = mem64[bb + ByteBuf.cap]
        l = mem64[bb + ByteBuf.len]
        if l >u c then
            c = 0
        else
            c -= l
        end
        if c <u 2 then
            c = mem32[bb + ByteBuf.err]
            c |= ERR_OVERFLOW
            mem32[bb + ByteBuf.err] = c:32
            out = 0
            ret
        end
        dst = mem64[bb + ByteBuf.data]
        dst += l
        c = v
        mem8[dst] = c
        c >>= 8
        mem8[dst + 1] = c
        l += 2
        mem64[bb + ByteBuf.len] = l
        out = 1
        ret
    end

push_u16_be:
    do
        let bb @ abi.arg0, v @ abi.arg1
        let dst @ abi.arg2
        let c @ abi.t0, l @ abi.t1
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        c = mem64[bb + ByteBuf.cap]
        l = mem64[bb + ByteBuf.len]
        if l >u c then
            c = 0
        else
            c -= l
        end
        if c <u 2 then
            c = mem32[bb + ByteBuf.err]
            c |= ERR_OVERFLOW
            mem32[bb + ByteBuf.err] = c:32
            out = 0
            ret
        end
        dst = mem64[bb + ByteBuf.data]
        dst += l
        c = v
        mem8[dst + 1] = c
        c >>= 8
        mem8[dst] = c
        l += 2
        mem64[bb + ByteBuf.len] = l
        out = 1
        ret
    end

push_u32_le:
    do
        let bb @ abi.arg0, v @ abi.arg1
        let dst @ abi.arg2
        let c @ abi.t0, l @ abi.t1
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        c = mem64[bb + ByteBuf.cap]
        l = mem64[bb + ByteBuf.len]
        if l >u c then
            c = 0
        else
            c -= l
        end
        if c <u 4 then
            c = mem32[bb + ByteBuf.err]
            c |= ERR_OVERFLOW
            mem32[bb + ByteBuf.err] = c:32
            out = 0
            ret
        end
        dst = mem64[bb + ByteBuf.data]
        dst += l
        c = v
        mem8[dst] = c
        c >>= 8
        mem8[dst + 1] = c
        c >>= 8
        mem8[dst + 2] = c
        c >>= 8
        mem8[dst + 3] = c
        l += 4
        mem64[bb + ByteBuf.len] = l
        out = 1
        ret
    end

push_u32_be:
    do
        let bb @ abi.arg0, v @ abi.arg1
        let dst @ abi.arg2
        let c @ abi.t0, l @ abi.t1
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        c = mem64[bb + ByteBuf.cap]
        l = mem64[bb + ByteBuf.len]
        if l >u c then
            c = 0
        else
            c -= l
        end
        if c <u 4 then
            c = mem32[bb + ByteBuf.err]
            c |= ERR_OVERFLOW
            mem32[bb + ByteBuf.err] = c:32
            out = 0
            ret
        end
        dst = mem64[bb + ByteBuf.data]
        dst += l
        c = v
        mem8[dst + 3] = c
        c >>= 8
        mem8[dst + 2] = c
        c >>= 8
        mem8[dst + 1] = c
        c >>= 8
        mem8[dst] = c
        l += 4
        mem64[bb + ByteBuf.len] = l
        out = 1
        ret
    end

push_u64_le:
    do
        let bb @ abi.arg0, v @ abi.arg1
        let dst @ abi.arg2
        let c @ abi.t0, l @ abi.t1
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        c = mem64[bb + ByteBuf.cap]
        l = mem64[bb + ByteBuf.len]
        if l >u c then
            c = 0
        else
            c -= l
        end
        if c <u 8 then
            c = mem32[bb + ByteBuf.err]
            c |= ERR_OVERFLOW
            mem32[bb + ByteBuf.err] = c:32
            out = 0
            ret
        end
        dst = mem64[bb + ByteBuf.data]
        dst += l
        c = v
        mem8[dst] = c
        c >>= 8
        mem8[dst + 1] = c
        c >>= 8
        mem8[dst + 2] = c
        c >>= 8
        mem8[dst + 3] = c
        c >>= 8
        mem8[dst + 4] = c
        c >>= 8
        mem8[dst + 5] = c
        c >>= 8
        mem8[dst + 6] = c
        c >>= 8
        mem8[dst + 7] = c
        l += 8
        mem64[bb + ByteBuf.len] = l
        out = 1
        ret
    end

push_u64_be:
    do
        let bb @ abi.arg0, v @ abi.arg1
        let dst @ abi.arg2
        let c @ abi.t0, l @ abi.t1
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        c = mem64[bb + ByteBuf.cap]
        l = mem64[bb + ByteBuf.len]
        if l >u c then
            c = 0
        else
            c -= l
        end
        if c <u 8 then
            c = mem32[bb + ByteBuf.err]
            c |= ERR_OVERFLOW
            mem32[bb + ByteBuf.err] = c:32
            out = 0
            ret
        end
        dst = mem64[bb + ByteBuf.data]
        dst += l
        c = v
        mem8[dst + 7] = c
        c >>= 8
        mem8[dst + 6] = c
        c >>= 8
        mem8[dst + 5] = c
        c >>= 8
        mem8[dst + 4] = c
        c >>= 8
        mem8[dst + 3] = c
        c >>= 8
        mem8[dst + 2] = c
        c >>= 8
        mem8[dst + 1] = c
        c >>= 8
        mem8[dst] = c
        l += 8
        mem64[bb + ByteBuf.len] = l
        out = 1
        ret
    end

push_cstr:
    do
        let bb @ abi.arg0, s @ abi.arg1, n @ abi.arg2
        let t0 @ abi.t0, b @ abi.t1
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        t0 = mem32[bb + ByteBuf.err]
        if t0 ~= 0 then
            out = 0
            ret
        end
        if s == 0 then
            t0 = mem32[bb + ByteBuf.err]
            t0 |= ERR_INVALID
            mem32[bb + ByteBuf.err] = t0:32
            out = 0
            ret
        end

        n = 0
        b = mem8[s]
        while b ~= 0 do
            n += 1
            b = mem8[s + n]
        end
        tail_invoke push_bytes
    end

push_u64_dec:
    do
        let bb @ abi.arg0, val @ abi.arg1, a2 @ abi.arg2
        let ten @ abi.arg3, ptr @ abi.arg4
        let q @ abi.t0, rem @ abi.t1
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        q = mem32[bb + ByteBuf.err]
        if q ~= 0 then
            out = 0
            ret
        end

        frame save abi.lr, locals(buf: u8[24]), align 16
            ten = 10
            addr_stack @ptr, frame.buf
            ptr += 24
            repeat
                if_arch aarch64
                    udiv @q, @val, @ten
                    msub @rem, @q, @ten, @val
                elseif_arch x86
                    mov rax, @val
                    xor edx, edx
                    div @ten
                    mov @q, rax
                    mov @rem, rdx
                end
                rem += '0'
                ptr -= 1
                mem8[ptr] = rem
                val = q
            until val == 0

            addr_stack @a2, frame.buf
            a2 += 24
            a2 -= ptr
            val = ptr
            invoke push_bytes
        end
        ret
    end

push_i64_dec:
    do
        let bb @ abi.arg0, val @ abi.arg1, a2 @ abi.arg2
        let ten @ abi.arg3, ptr @ abi.arg4, is_neg @ abi.arg5
        let q @ abi.t0, rem @ abi.t1
        let out @ abi.ret0

        if bb == 0 then
            out = 0
            ret
        end
        q = mem32[bb + ByteBuf.err]
        if q ~= 0 then
            out = 0
            ret
        end

        frame save abi.lr, locals(buf: u8[24]), align 16
            is_neg = 0
            if val <s 0 then
                is_neg = 1
                q = 0
                q -= val
                val = q
            end

            ten = 10
            addr_stack @ptr, frame.buf
            ptr += 24
            repeat
                if_arch aarch64
                    udiv @q, @val, @ten
                    msub @rem, @q, @ten, @val
                elseif_arch x86
                    mov rax, @val
                    xor edx, edx
                    div @ten
                    mov @q, rax
                    mov @rem, rdx
                end
                rem += '0'
                ptr -= 1
                mem8[ptr] = rem
                val = q
            until val == 0

            if is_neg ~= 0 then
                ptr -= 1
                q = '-'
                mem8[ptr] = q
            end

            addr_stack @a2, frame.buf
            a2 += 24
            a2 -= ptr
            val = ptr
            invoke push_bytes
        end
        ret
    end
end

// ============================================================================
// Optional Shortest-Roundtrip Float Formatting (`region text_fmt`, Layer 1)
// ============================================================================
region text_fmt, align=16

push_f64_short:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let bb @ abi.s0
        let t0 @ abi.t0
        let out @ abi.ret0, ok @ abi.ret1

        if a0 == 0 then
            out = 0
            ret
        end
        t0 = mem32[a0 + ByteBuf.err]
        if t0 ~= 0 then
            out = 0
            ret
        end

        frame save abi.lr, abi.s0, locals(buf: u8[64]), align 16
            bb = a0
            a0 = a1
            addr_stack @a1, frame.buf
            a2 = 64
            invoke ff.write_f64_shortest
            if ok == 0 then
                t0 = mem32[bb + ByteBuf.err]
                t0 |= ERR_OVERFLOW
                mem32[bb + ByteBuf.err] = t0:32
                out = 0
            else
                a2 = out
                a0 = bb
                addr_stack @a1, frame.buf
                invoke push_bytes
            end
        end
        ret
    end

push_f32_short:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let bb @ abi.s0
        let t0 @ abi.t0
        let out @ abi.ret0, ok @ abi.ret1

        if a0 == 0 then
            out = 0
            ret
        end
        t0 = mem32[a0 + ByteBuf.err]
        if t0 ~= 0 then
            out = 0
            ret
        end

        frame save abi.lr, abi.s0, locals(buf: u8[64]), align 16
            bb = a0
            a1:32 := a1:32
            a0 = a1
            addr_stack @a1, frame.buf
            a2 = 64
            invoke ff.write_f32_shortest
            if ok == 0 then
                t0 = mem32[bb + ByteBuf.err]
                t0 |= ERR_OVERFLOW
                mem32[bb + ByteBuf.err] = t0:32
                out = 0
            else
                a2 = out
                a0 = bb
                addr_stack @a1, frame.buf
                invoke push_bytes
            end
        end
        ret
    end
end

// ============================================================================
// Optional Linux `mremap`-Growable Helpers (`region linux`)
// ============================================================================
region linux, align=16

init_mmap:
    do
        let bb_in @ abi.arg0, cap_in @ abi.arg1
        let bb @ abi.s0, cap @ abi.s1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let out @ abi.ret0

        if bb_in == 0 then
            out = 0
            ret
        end

        frame save abi.s0, abi.s1, align 16
            bb = bb_in
            cap = cap_in
            if cap == 0 then
                cap = 4096
            end

            // mmap(NULL, cap, PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0)
            a0 = 0
            a1 = cap
            a2 = sys.PROT_READ | sys.PROT_WRITE
            a3 = sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
            movi @a4, -1
            a5 = 0
            if_arch x86
                mov r10, rcx
            elseif_arch aarch64
            end
            sys_trap sys.SYS_MMAP

            movi @t0, -4095
            if out >=u t0 then
                out = 0
            else
                mem64[bb + ByteBuf.data] = out
                t1 = 0
                mem64[bb + ByteBuf.len] = t1
                mem64[bb + ByteBuf.cap] = cap
                t0 = FLAG_MMAP
                mem32[bb + ByteBuf.flags] = t0:32
                mem32[bb + ByteBuf.err] = t1:32
                out = 1
            end
        end
        ret
    end

ensure_capacity_mmap:
    do
        let bb_in @ abi.arg0, extra_in @ abi.arg1
        let bb @ abi.s0, new_cap @ abi.s1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let out @ abi.ret0

        if bb_in == 0 then
            out = 0
            ret
        end

        // Fast path: already fits without growing
        t0 = mem64[bb_in + ByteBuf.cap]
        t1 = mem64[bb_in + ByteBuf.len]
        if t1 <=u t0 then
            t0 -= t1
            if extra_in <=u t0 then
                out = 1
                ret
            end
        end

        // Must be mmap-backed to grow
        t0 = mem32[bb_in + ByteBuf.flags]
        t0 &= FLAG_MMAP
        if t0 == 0 then
            t1 = mem32[bb_in + ByteBuf.err]
            t1 |= ERR_OVERFLOW
            mem32[bb_in + ByteBuf.err] = t1:32
            out = 0
            ret
        end

        // Overflow check: extra <= UINT64_MAX - len
        movi @t0, -1
        t1 = mem64[bb_in + ByteBuf.len]
        t0 -= t1
        if extra_in >u t0 then
            t1 = mem32[bb_in + ByteBuf.err]
            t1 |= ERR_OVERFLOW
            mem32[bb_in + ByteBuf.err] = t1:32
            out = 0
            ret
        end

        frame save abi.s0, abi.s1, align 16
            bb = bb_in
            // req = len + extra
            t1 += extra_in
            // dbl = cap << 1 (if wrap, use req)
            a1 = mem64[bb + ByteBuf.cap]
            t0 = a1
            t0 <<= 1
            if t0 <u a1 then
                new_cap = t1
            else
                if t0 >u t1 then
                    new_cap = t0
                else
                    new_cap = t1
                end
            end

            // mremap(data, cap, new_cap, MREMAP_MAYMOVE, 0)
            a0 = mem64[bb + ByteBuf.data]
            a2 = new_cap
            if_arch x86
                mov r10d, sys.MREMAP_MAYMOVE
                xor r8d, r8d
            elseif_arch aarch64
                mov @a3, sys.MREMAP_MAYMOVE
                mov @a4, 0
            end
            sys_trap sys.SYS_MREMAP

            movi @t0, -4095
            if out >=u t0 then
                t1 = mem32[bb + ByteBuf.err]
                t1 |= ERR_MMAP
                mem32[bb + ByteBuf.err] = t1:32
                out = 0
            else
                mem64[bb + ByteBuf.data] = out
                mem64[bb + ByteBuf.cap] = new_cap
                out = 1
            end
        end
        ret
    end

push_bytes_mmap:
    do
        let bb_in @ abi.arg0, src_in @ abi.arg1, n_in @ abi.arg2
        let bb @ abi.s0, src @ abi.s1, n @ abi.s2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0
        let out @ abi.ret0

        if bb_in == 0 then
            out = 0
            ret
        end
        if n_in == 0 then
            out = 1
            ret
        end
        if src_in == 0 then
            t0 = mem32[bb_in + ByteBuf.err]
            t0 |= ERR_INVALID
            mem32[bb_in + ByteBuf.err] = t0:32
            out = 0
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            bb = bb_in
            src = src_in
            n = n_in

            a0 = bb
            a1 = n
            invoke ensure_capacity_mmap
            if out ~= 0 then
                a0 = bb
                a1 = src
                a2 = n
                invoke push_bytes
            end
        end
        ret
    end

destroy_mmap:
    do
        let bb_in @ abi.arg0
        let bb @ abi.s0
        let a0 @ abi.arg0, a1 @ abi.arg1
        let t0 @ abi.t0, t1 @ abi.t1
        let out @ abi.ret0

        if bb_in == 0 then
            out = 0
            ret
        end
        t0 = mem32[bb_in + ByteBuf.flags]
        t0 &= FLAG_MMAP
        if t0 == 0 then
            out = 0
            ret
        end
        t0 = mem64[bb_in + ByteBuf.data]
        if t0 == 0 then
            out = 0
            ret
        end
        t1 = mem64[bb_in + ByteBuf.cap]
        if t1 == 0 then
            out = 0
            ret
        end

        frame save abi.s0, align 16
            bb = bb_in
            a0 = t0
            a1 = t1
            sys_trap sys.SYS_MUNMAP

            movi @t0, -4095
            if out >=u t0 then
                out = 0
            else
                t1 = 0
                mem64[bb + ByteBuf.data] = t1
                mem64[bb + ByteBuf.len] = t1
                mem64[bb + ByteBuf.cap] = t1
                mem32[bb + ByteBuf.flags] = t1:32
                mem32[bb + ByteBuf.err] = t1:32
                out = 1
            end
        end
        ret
    end
end
