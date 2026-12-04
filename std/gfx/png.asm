// std/gfx/png.asm — Layer 1: Freestanding RFC 2083 PNG Image Decoder & Encoder
// Dependencies: std/compress/deflate.asm ONLY (zero OS imports, zero global state)
// Regions: rodata, text

import "../compress/deflate.asm" as deflate

if_arch x86
    bits 64
end

PNG_MAX_DIM          = 4096

PNG_COLOR_GRAY       = 0
PNG_COLOR_RGB        = 2
PNG_COLOR_INDEXED    = 3
PNG_COLOR_GRAY_ALPHA = 4
PNG_COLOR_RGBA       = 6

// Internal scratch layout (within caller-owned PngScratch.buf)
PNG_SCRATCH_PLTE_OFF = 8192     // 256 * 3 = 768 bytes (PLTE RGB entries)
PNG_SCRATCH_TRNS_OFF = 8960     // 256 bytes (tRNS alpha entries, default 255)
PNG_SCRATCH_DATA_OFF = 9216     // inflated scanlines followed by concatenated IDAT bytes

struct PngInfo, layout=c
    width:      u32
    height:     u32
    bit_depth:  u8
    color_type: u8
    _pad:       u16
end
assert PngInfo.SIZE == 12
assert PngInfo.width == 0
assert PngInfo.height == 4
assert PngInfo.bit_depth == 8
assert PngInfo.color_type == 9
assert PngInfo._pad == 10

struct PngScratch, layout=c
    buf: u64
    cap: u64
end
assert PngScratch.SIZE == 16
assert PngScratch.buf == 0
assert PngScratch.cap == 8

// ---- Public Contracts ----

// hydro: function png_decode(src: *const u8, src_len: usize, dst_rgba: *u8, dst_cap: usize, info_out: *PngInfo, scratch: *const PngScratch): bool
contract png_decode
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

// hydro: function png_encode(rgba: *const u8, width: u32, height: u32, dst: *u8, dst_cap: usize, scratch: *const PngScratch): (usize, bool)
contract png_encode
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

// ---- Internal Helper Contracts ----

contract _read_be32
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _write_be32
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract _memcpy
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract _paeth
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _unfilter_scanlines
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract _expand_to_rgba
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// ---- Read-Only Data ----
region rodata, align=16
_png_sig:
    byte 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A
_png_iend:
    byte 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82
end

// ---- Code ----
region text, align=16

// _read_be32(ptr: *const u8) -> u32
_read_be32:
    do
        let ptr @ abi.arg0
        let t0 @ abi.t0, t1 @ abi.t1
        let res @ abi.ret0

        t0 = mem8[ptr]
        t0 <<= 24
        t1 = mem8[ptr + 1]
        t1 <<= 16
        t0 |= t1
        t1 = mem8[ptr + 2]
        t1 <<= 8
        t0 |= t1
        t1 = mem8[ptr + 3]
        t0 |= t1
        res:32 = t0:32
        ret
    end

// _write_be32(ptr: *u8, val: u32)
_write_be32:
    do
        let ptr @ abi.arg0, val @ abi.arg1
        let t0 @ abi.t0

        t0:32 = val:32
        t0:32 >>= 24
        mem8[ptr] = t0
        t0:32 = val:32
        t0:32 >>= 16
        mem8[ptr + 1] = t0
        t0:32 = val:32
        t0:32 >>= 8
        mem8[ptr + 2] = t0
        mem8[ptr + 3] = val
        ret
    end

// _memcpy(dst: *u8, src: *const u8, len: usize)
_memcpy:
    do
        let dst @ abi.arg0, src @ abi.arg1, len @ abi.arg2
        let t0 @ abi.t0

        while len ~= 0 do
            t0 = mem8[src]
            mem8[dst] = t0
            src += 1
            dst += 1
            len -= 1
        end
        ret
    end

// _paeth(a: u64, b: u64, c: u64) -> u64
_paeth:
    do
        let va @ abi.arg0, vb @ abi.arg1, vc @ abi.arg2
        let pa @ abi.arg3, pb @ abi.arg4, pc @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let res @ abi.ret0

        // pa = abs(b - c)
        pa = vb
        pa -= vc
        if pa <s 0 then
            pa = -pa
        end

        // pb = abs(a - c)
        pb = va
        pb -= vc
        if pb <s 0 then
            pb = -pb
        end

        // pc = abs(a + b - 2*c)
        pc = va
        pc += vb
        pc -= vc
        pc -= vc
        if pc <s 0 then
            pc = -pc
        end

        if pa <=u pb then
            if pa <=u pc then
                t0 = va
            else
                t0 = vc
            end
        elseif pb <=u pc then
            t0 = vb
        else
            t0 = vc
        end

        res := t0
        ret
    end

// _unfilter_scanlines(buf: *u8, height: u64, stride: u64, bpp: u64) -> bool
_unfilter_scanlines:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0
        let s_row @ abi.s0, s_prev @ abi.s1, s_y @ abi.s2
        let s_h @ abi.s3, s_stride @ abi.s4, s_bpp @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(cur: u64, idx: u64, ok: u64), align 16
            s_row = a0
            s_h = a1
            s_stride = a2
            s_bpp = a3
            s_prev = 0
            s_y = 0
            t0 = 1
            mem64[stack + frame.ok] = t0

            while s_y <u s_h do
                t0 = mem8[s_row]        // filter type
                a4 = s_row
                a4 += 1                 // cur = row + 1
                mem64[stack + frame.cur] = a4

                if t0 == 0 then
                    // Filter 0: None
                elseif t0 == 1 then
                    // Filter 1: Sub
                    a5 = s_bpp
                    while a5 <u s_stride do
                        t0 = a5
                        t0 -= s_bpp
                        t1 = mem8[a4 + t0]
                        t0 = mem8[a4 + a5]
                        t0 += t1
                        mem8[a4 + a5] = t0
                        a5 += 1
                    end
                elseif t0 == 2 then
                    // Filter 2: Up
                    if s_y ~= 0 then
                        a5 = 0
                        while a5 <u s_stride do
                            t0 = mem8[a4 + a5]
                            t1 = mem8[s_prev + a5]
                            t0 += t1
                            mem8[a4 + a5] = t0
                            a5 += 1
                        end
                    end
                elseif t0 == 3 then
                    // Filter 3: Average
                    a5 = 0
                    while a5 <u s_stride do
                        if a5 >=u s_bpp then
                            t0 = a5
                            t0 -= s_bpp
                            a0 = mem8[a4 + t0]
                        else
                            a0 = 0
                        end
                        if s_y ~= 0 then
                            a1 = mem8[s_prev + a5]
                        else
                            a1 = 0
                        end
                        a0 += a1
                        a0 >>= 1
                        t0 = mem8[a4 + a5]
                        t0 += a0
                        mem8[a4 + a5] = t0
                        a5 += 1
                    end
                elseif t0 == 4 then
                    // Filter 4: Paeth
                    a5 = 0
                    while a5 <u s_stride do
                        mem64[stack + frame.idx] = a5
                        a4 = mem64[stack + frame.cur]
                        if a5 >=u s_bpp then
                            t0 = a5
                            t0 -= s_bpp
                            a0 = mem8[a4 + t0]
                        else
                            a0 = 0
                        end
                        if s_y ~= 0 then
                            a1 = mem8[s_prev + a5]
                            if a5 >=u s_bpp then
                                t0 = a5
                                t0 -= s_bpp
                                a2 = mem8[s_prev + t0]
                            else
                                a2 = 0
                            end
                        else
                            a1 = 0
                            a2 = 0
                        end
                        invoke _paeth
                        a5 = mem64[stack + frame.idx]
                        a4 = mem64[stack + frame.cur]
                        t0 = mem8[a4 + a5]
                        t0 += r0
                        mem8[a4 + a5] = t0
                        a5 += 1
                    end
                else
                    // Invalid filter byte (> 4)
                    t0 = 0
                    mem64[stack + frame.ok] = t0
                    s_y = s_h
                end

                t0 = mem64[stack + frame.ok]
                if t0 ~= 0 then
                    s_prev = mem64[stack + frame.cur]
                    s_row = s_prev
                    s_row += s_stride
                    s_y += 1
                end
            end

            r0 = mem64[stack + frame.ok]
        end
        ret
    end

// _expand_to_rgba(inflated: *const u8, dst_rgba: *u8, width: u64, height: u64, scratch_buf: *const u8, ct_and_plte: u64) -> bool
_expand_to_rgba:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0
        let s_src @ abi.s0, s_dst @ abi.s1, s_w @ abi.s2
        let s_h @ abi.s3, s_ct @ abi.s4, s_plte_cnt @ abi.s5

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(plte_ptr: u64, trns_ptr: u64, ok: u64), align 16
            s_src = a0
            s_dst = a1
            s_w = a2
            s_h = a3
            s_ct = a5
            s_ct &= 0xff
            s_plte_cnt = a5
            s_plte_cnt >>= 8

            t0 = a4
            movi @t1, PNG_SCRATCH_PLTE_OFF
            t0 += t1
            mem64[stack + frame.plte_ptr] = t0
            t0 = a4
            movi @t1, PNG_SCRATCH_TRNS_OFF
            t0 += t1
            mem64[stack + frame.trns_ptr] = t0

            t0 = 1
            mem64[stack + frame.ok] = t0

            while s_h ~= 0 do
                // Skip 1-byte scanline filter byte
                s_src += 1
                a2 = s_w
                while a2 ~= 0 do
                    if s_ct == PNG_COLOR_GRAY then
                        t0 = mem8[s_src]
                        mem8[s_dst] = t0
                        mem8[s_dst + 1] = t0
                        mem8[s_dst + 2] = t0
                        t1 = 255
                        mem8[s_dst + 3] = t1
                        s_src += 1
                    elseif s_ct == PNG_COLOR_RGB then
                        t0 = mem8[s_src]
                        mem8[s_dst] = t0
                        t0 = mem8[s_src + 1]
                        mem8[s_dst + 1] = t0
                        t0 = mem8[s_src + 2]
                        mem8[s_dst + 2] = t0
                        t1 = 255
                        mem8[s_dst + 3] = t1
                        s_src += 3
                    elseif s_ct == PNG_COLOR_INDEXED then
                        t0 = mem8[s_src]
                        if t0 >=u s_plte_cnt then
                            t1 = 0
                            mem64[stack + frame.ok] = t1
                            a2 = 1
                            s_h = 1
                        else
                            a3 = mem64[stack + frame.trns_ptr]
                            t1 = mem8[a3 + t0]      // alpha from tRNS
                            mem8[s_dst + 3] = t1
                            a3 = mem64[stack + frame.plte_ptr]
                            // offset = idx * 3
                            t1 = t0
                            t1 <<= 1
                            t1 += t0
                            a3 += t1
                            t0 = mem8[a3]
                            mem8[s_dst] = t0
                            t0 = mem8[a3 + 1]
                            mem8[s_dst + 1] = t0
                            t0 = mem8[a3 + 2]
                            mem8[s_dst + 2] = t0
                            s_src += 1
                        end
                    elseif s_ct == PNG_COLOR_GRAY_ALPHA then
                        t0 = mem8[s_src]
                        t1 = mem8[s_src + 1]
                        mem8[s_dst] = t0
                        mem8[s_dst + 1] = t0
                        mem8[s_dst + 2] = t0
                        mem8[s_dst + 3] = t1
                        s_src += 2
                    else
                        // PNG_COLOR_RGBA (6)
                        t0 = mem8[s_src]
                        mem8[s_dst] = t0
                        t0 = mem8[s_src + 1]
                        mem8[s_dst + 1] = t0
                        t0 = mem8[s_src + 2]
                        mem8[s_dst + 2] = t0
                        t0 = mem8[s_src + 3]
                        mem8[s_dst + 3] = t0
                        s_src += 4
                    end
                    s_dst += 4
                    a2 -= 1
                end
                s_h -= 1
            end

            r0 = mem64[stack + frame.ok]
        end
        ret
    end

// png_decode(src: *const u8, src_len: usize, dst_rgba: *u8, dst_cap: usize, info_out: *PngInfo, scratch: *const PngScratch) -> bool
png_decode:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_src @ abi.s0, s_slen @ abi.s1, s_pos @ abi.s2
        let s_sbuf @ abi.s3, s_scap @ abi.s4, s_flags @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(dst_rgba: u64, dst_cap: u64, info_out: u64, width: u64, height: u64, ctype: u64, bpp: u64, stride: u64, inf_len: u64, idat_len: u64, plte_cnt: u64, clen: u64, ctype_id: u64, dptr: u64, ok: u64), align 16
            s_src = a0
            s_slen = a1
            mem64[stack + frame.dst_rgba] = a2
            mem64[stack + frame.dst_cap] = a3
            mem64[stack + frame.info_out] = a4
            s_sbuf = mem64[a5 + PngScratch.buf]
            s_scap = mem64[a5 + PngScratch.cap]

            t0 = 0
            mem64[stack + frame.ok] = t0
            mem64[stack + frame.width] = t0
            mem64[stack + frame.height] = t0
            mem64[stack + frame.ctype] = t0
            mem64[stack + frame.bpp] = t0
            mem64[stack + frame.stride] = t0
            mem64[stack + frame.inf_len] = t0
            mem64[stack + frame.idat_len] = t0
            mem64[stack + frame.plte_cnt] = t0
            // s_flags bits: 1=IHDR, 2=PLTE, 4=IEND, 8=error
            s_flags = 0

            // 1. Verify 8-byte PNG signature
            if s_slen >=u 8 then
                addr.near @a0, _png_sig
                a1 = 0
                a2 = 1
                while a1 <u 8 do
                    t0 = mem8[s_src + a1]
                    t1 = mem8[a0 + a1]
                    if t0 ~= t1 then
                        a2 = 0
                        a1 = 8
                    else
                        a1 += 1
                    end
                end

                if a2 == 1 then
                    s_pos = 8
                    // 2. Chunk loop
                    while s_pos <u s_slen do
                        // Stop if IEND seen or error set
                        t0 = s_flags
                        t0 &= 12
                        if t0 ~= 0 then
                            s_pos = s_slen
                        else
                            // Need at least 12 bytes (len + type + crc)
                            t0 = s_slen
                            t0 -= s_pos
                            if t0 <u 12 then
                                s_flags |= 8
                                s_pos = s_slen
                            else
                                a0 = s_src
                                a0 += s_pos
                                invoke _read_be32
                                mem64[stack + frame.clen] = r0

                                // Check clen <= 0x7fffffff and clen <= s_slen - s_pos - 12
                                movi @t1, 0x7fffffff
                                t0 = s_slen
                                t0 -= s_pos
                                t0 -= 12
                                if r0 >u t1 then
                                    s_flags |= 8
                                    s_pos = s_slen
                                elseif r0 >u t0 then
                                    s_flags |= 8
                                    s_pos = s_slen
                                else
                                    // Verify CRC-32 over (type[4] + data[clen])
                                    a2 = mem64[stack + frame.clen]
                                    a2 += 4
                                    a0 = 0
                                    a1 = s_src
                                    a1 += s_pos
                                    a1 += 4
                                    invoke deflate.crc32_ieee_update
                                    mem64[stack + frame.ctype_id] = r0      // temporarily hold calc_crc

                                    // Read file CRC at s_src + s_pos + 8 + clen
                                    a0 = s_src
                                    a0 += s_pos
                                    a0 += 8
                                    t0 = mem64[stack + frame.clen]
                                    a0 += t0
                                    invoke _read_be32
                                    t0 = mem64[stack + frame.ctype_id]
                                    if r0:32 ~= t0:32 then
                                        s_flags |= 8
                                        s_pos = s_slen
                                    else
                                        // Read chunk type BE32
                                        a0 = s_src
                                        a0 += s_pos
                                        a0 += 4
                                        invoke _read_be32
                                        mem64[stack + frame.ctype_id] = r0

                                        a1 = s_src
                                        a1 += s_pos
                                        a1 += 8
                                        mem64[stack + frame.dptr] = a1

                                        // Dispatch chunk type
                                        movi @t1, 0x49484452    // "IHDR"
                                        if r0:32 == t1:32 then
                                            // Must be first chunk and length == 13
                                            t0 = s_flags
                                            t0 &= 1
                                            t1 = mem64[stack + frame.clen]
                                            if t0 ~= 0 then
                                                s_flags |= 8
                                            elseif t1 ~= 13 then
                                                s_flags |= 8
                                            else
                                                // Parse width & height
                                                a0 = mem64[stack + frame.dptr]
                                                invoke _read_be32
                                                mem64[stack + frame.width] = r0
                                                a0 = mem64[stack + frame.dptr]
                                                a0 += 4
                                                invoke _read_be32
                                                mem64[stack + frame.height] = r0

                                                a0 = mem64[stack + frame.width]
                                                a1 = mem64[stack + frame.height]
                                                movi @t1, PNG_MAX_DIM
                                                if a0 == 0 then
                                                    s_flags |= 8
                                                elseif a0 >u t1 then
                                                    s_flags |= 8
                                                elseif a1 == 0 then
                                                    s_flags |= 8
                                                elseif a1 >u t1 then
                                                    s_flags |= 8
                                                else
                                                    a2 = mem64[stack + frame.dptr]
                                                    // bit_depth == 8, comp == 0, filt == 0, interlace == 0
                                                    t0 = mem8[a2 + 8]
                                                    if t0 ~= 8 then
                                                        s_flags |= 8
                                                    end
                                                    t0 = mem8[a2 + 10]
                                                    if t0 ~= 0 then
                                                        s_flags |= 8
                                                    end
                                                    t0 = mem8[a2 + 11]
                                                    if t0 ~= 0 then
                                                        s_flags |= 8
                                                    end
                                                    t0 = mem8[a2 + 12]
                                                    if t0 ~= 0 then
                                                        s_flags |= 8
                                                    end

                                                    // color_type -> bpp
                                                    t0 = mem8[a2 + 9]
                                                    mem64[stack + frame.ctype] = t0
                                                    if t0 == PNG_COLOR_GRAY then
                                                        t1 = 1
                                                    elseif t0 == PNG_COLOR_RGB then
                                                        t1 = 3
                                                    elseif t0 == PNG_COLOR_INDEXED then
                                                        t1 = 1
                                                    elseif t0 == PNG_COLOR_GRAY_ALPHA then
                                                        t1 = 2
                                                    elseif t0 == PNG_COLOR_RGBA then
                                                        t1 = 4
                                                    else
                                                        t1 = 0
                                                        s_flags |= 8
                                                    end
                                                    mem64[stack + frame.bpp] = t1

                                                    t0 = s_flags
                                                    t0 &= 8
                                                    if t0 == 0 then
                                                        // Check dst_cap >= width * height * 4
                                                        a3 = a0
                                                        a3 *= a1
                                                        a3 <<= 2
                                                        t0 = mem64[stack + frame.dst_cap]
                                                        if a3 >u t0 then
                                                            s_flags |= 8
                                                        else
                                                            // stride = width * bpp, inf_len = height * (1 + stride)
                                                            a3 = a0
                                                            a3 *= t1
                                                            mem64[stack + frame.stride] = a3
                                                            a3 += 1
                                                            a3 *= a1
                                                            mem64[stack + frame.inf_len] = a3

                                                            // Check PNG_SCRATCH_DATA_OFF + inf_len <= s_scap
                                                            movi @t0, PNG_SCRATCH_DATA_OFF
                                                            a3 += t0
                                                            if a3 >u s_scap then
                                                                s_flags |= 8
                                                            else
                                                                // Init tRNS alpha table (256 bytes) to 255
                                                                a3 = s_sbuf
                                                                movi @t0, PNG_SCRATCH_TRNS_OFF
                                                                a3 += t0
                                                                a4 = 0
                                                                t1 = 255
                                                                while a4 <u 256 do
                                                                    mem8[a3 + a4] = t1
                                                                    a4 += 1
                                                                end
                                                                s_flags |= 1
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        else
                                            // Non-IHDR chunk: require IHDR already parsed
                                            t0 = s_flags
                                            t0 &= 1
                                            if t0 == 0 then
                                                s_flags |= 8
                                            else
                                                t0 = mem64[stack + frame.ctype_id]
                                                movi @t1, 0x504C5445    // "PLTE"
                                                if t0:32 == t1:32 then
                                                    a2 = mem64[stack + frame.clen]
                                                    if a2 == 0 then
                                                        s_flags |= 8
                                                    elseif a2 >u 768 then
                                                        s_flags |= 8
                                                    else
                                                        // Verify clen % 3 == 0 and compute plte_cnt = clen / 3
                                                        a3 = a2
                                                        a4 = 0
                                                        while a3 >=u 3 do
                                                            a3 -= 3
                                                            a4 += 1
                                                        end
                                                        if a3 ~= 0 then
                                                            s_flags |= 8
                                                        else
                                                            mem64[stack + frame.plte_cnt] = a4
                                                            a0 = s_sbuf
                                                            movi @t0, PNG_SCRATCH_PLTE_OFF
                                                            a0 += t0
                                                            a1 = mem64[stack + frame.dptr]
                                                            invoke _memcpy
                                                            s_flags |= 2
                                                        end
                                                    end
                                                else
                                                    movi @t1, 0x74524E53    // "tRNS"
                                                    if t0:32 == t1:32 then
                                                        a3 = mem64[stack + frame.ctype]
                                                        if a3 == PNG_COLOR_INDEXED then
                                                            t0 = s_flags
                                                            t0 &= 2
                                                            a2 = mem64[stack + frame.clen]
                                                            a4 = mem64[stack + frame.plte_cnt]
                                                            if t0 == 0 then
                                                                s_flags |= 8
                                                            elseif a2 >u a4 then
                                                                s_flags |= 8
                                                            else
                                                                a0 = s_sbuf
                                                                movi @t0, PNG_SCRATCH_TRNS_OFF
                                                                a0 += t0
                                                                a1 = mem64[stack + frame.dptr]
                                                                invoke _memcpy
                                                            end
                                                        end
                                                    else
                                                        movi @t1, 0x49444154    // "IDAT"
                                                        if t0:32 == t1:32 then
                                                            a2 = mem64[stack + frame.clen]
                                                            a3 = mem64[stack + frame.inf_len]
                                                            a4 = mem64[stack + frame.idat_len]
                                                            movi @t0, PNG_SCRATCH_DATA_OFF
                                                            t0 += a3
                                                            t0 += a4
                                                            t1 = t0
                                                            t1 += a2
                                                            if t1 >u s_scap then
                                                                s_flags |= 8
                                                            else
                                                                a0 = s_sbuf
                                                                a0 += t0
                                                                a1 = mem64[stack + frame.dptr]
                                                                invoke _memcpy
                                                                a4 = mem64[stack + frame.idat_len]
                                                                a2 = mem64[stack + frame.clen]
                                                                a4 += a2
                                                                mem64[stack + frame.idat_len] = a4
                                                            end
                                                        else
                                                            movi @t1, 0x49454E44    // "IEND"
                                                            if t0:32 == t1:32 then
                                                                a2 = mem64[stack + frame.clen]
                                                                if a2 ~= 0 then
                                                                    s_flags |= 8
                                                                else
                                                                    s_flags |= 4
                                                                end
                                                            else
                                                                // Unknown chunk: reject if critical (bit 5 of first char == 0)
                                                                a1 = s_src
                                                                a1 += s_pos
                                                                t0 = mem8[a1 + 4]
                                                                t0 &= 0x20
                                                                if t0 == 0 then
                                                                    s_flags |= 8
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end

                                        // Advance s_pos by 12 + clen
                                        t0 = mem64[stack + frame.clen]
                                        s_pos += 12
                                        s_pos += t0
                                    end
                                end
                            end
                        end
                    end

                    // 3. Validate post-chunk state: IHDR (1) and IEND (4) set, no error (8), idat_len > 0
                    t0 = s_flags
                    t1 = 13
                    t0 &= t1            // bits 0 (IHDR), 2 (IEND), 3 (err) -> must equal 5
                    if t0 == 5 then
                        a1 = mem64[stack + frame.idat_len]
                        if a1 ~= 0 then
                            // If indexed, require PLTE (bit 1)
                            a2 = mem64[stack + frame.ctype]
                            t0 = 1
                            if a2 == PNG_COLOR_INDEXED then
                                t1 = s_flags
                                t1 &= 2
                                if t1 == 0 then
                                    t0 = 0
                                end
                            end

                            if t0 == 1 then
                                // 4. Inflate concatenated IDAT stream into s_sbuf + PNG_SCRATCH_DATA_OFF
                                movi @t0, PNG_SCRATCH_DATA_OFF
                                a2 = s_sbuf
                                a2 += t0                        // dst = inflated_ptr
                                a3 = mem64[stack + frame.inf_len]
                                a0 = a2
                                a0 += a3                        // src = idat_ptr
                                a1 = mem64[stack + frame.idat_len]
                                a4 = s_sbuf                     // deflate scratch (8192 bytes)
                                invoke deflate.zlib_decompress

                                if r1 == 1 then
                                    t0 = mem64[stack + frame.inf_len]
                                    if r0 == t0 then
                                        // 5. Reverse RFC 2083 scanline filters in-place
                                        movi @t0, PNG_SCRATCH_DATA_OFF
                                        a0 = s_sbuf
                                        a0 += t0
                                        a1 = mem64[stack + frame.height]
                                        a2 = mem64[stack + frame.stride]
                                        a3 = mem64[stack + frame.bpp]
                                        invoke _unfilter_scanlines

                                        if r0 == 1 then
                                            // 6. Expand scanlines to RGBA8
                                            movi @t0, PNG_SCRATCH_DATA_OFF
                                            a0 = s_sbuf
                                            a0 += t0
                                            a1 = mem64[stack + frame.dst_rgba]
                                            a2 = mem64[stack + frame.width]
                                            a3 = mem64[stack + frame.height]
                                            a4 = s_sbuf
                                            a5 = mem64[stack + frame.plte_cnt]
                                            a5 <<= 8
                                            t0 = mem64[stack + frame.ctype]
                                            a5 |= t0
                                            invoke _expand_to_rgba

                                            if r0 == 1 then
                                                // 7. Fill PngInfo
                                                a0 = mem64[stack + frame.info_out]
                                                t0 = mem64[stack + frame.width]
                                                mem32[a0 + PngInfo.width] = t0:32
                                                t0 = mem64[stack + frame.height]
                                                mem32[a0 + PngInfo.height] = t0:32
                                                t0 = 8
                                                mem8[a0 + PngInfo.bit_depth] = t0
                                                t0 = mem64[stack + frame.ctype]
                                                mem8[a0 + PngInfo.color_type] = t0
                                                t0 = 0
                                                mem16[a0 + PngInfo._pad] = t0
                                                t0 = 1
                                                mem64[stack + frame.ok] = t0
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            r0 = mem64[stack + frame.ok]
        end
        ret
    end

// png_encode(rgba: *const u8, width: u32, height: u32, dst: *u8, dst_cap: usize, scratch: *const PngScratch) -> (usize, bool)
png_encode:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_rgba @ abi.s0, s_w @ abi.s1, s_h @ abi.s2
        let s_dst @ abi.s3, s_dcap @ abi.s4, s_sbuf @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(scap: u64, raw_len: u64, zlen: u64, out_len: u64, ok: u64), align 16
            s_rgba = a0
            s_w:32 = a1:32
            s_h:32 = a2:32
            s_dst = a3
            s_dcap = a4
            s_sbuf = mem64[a5 + PngScratch.buf]
            t0 = mem64[a5 + PngScratch.cap]
            mem64[stack + frame.scap] = t0
            t0 = 0
            mem64[stack + frame.out_len] = t0
            mem64[stack + frame.ok] = t0

            // Validate dimensions (1..PNG_MAX_DIM) and minimum dst_cap (57 bytes)
            movi @t1, PNG_MAX_DIM
            if s_w ~= 0 then
                if s_w <=u t1 then
                    if s_h ~= 0 then
                        if s_h <=u t1 then
                            if s_dcap >=u 57 then
                                // raw_len = height * (1 + width * 4)
                                a0 = s_w
                                a0 <<= 2
                                a0 += 1
                                a0 *= s_h
                                mem64[stack + frame.raw_len] = a0

                                // Check 8192 + raw_len <= scap
                                movi @t0, deflate.DEFLATE_SCRATCH_BYTES
                                a1 = a0
                                a1 += t0
                                t1 = mem64[stack + frame.scap]
                                if a1 <=u t1 then
                                    // 1. Build filter-0 scanlines at s_sbuf + 8192
                                    a0 = s_sbuf
                                    a0 += t0            // filtered dst
                                    a1 = s_rgba         // rgba src
                                    a2 = s_h            // remaining rows
                                    a3 = s_w
                                    a3 <<= 2            // row bytes = width * 4
                                    while a2 ~= 0 do
                                        t0 = 0
                                        mem8[a0] = t0   // filter type 0 (None)
                                        a0 += 1
                                        a4 = a3
                                        while a4 ~= 0 do
                                            t0 = mem8[a1]
                                            mem8[a0] = t0
                                            a1 += 1
                                            a0 += 1
                                            a4 -= 1
                                        end
                                        a2 -= 1
                                    end

                                    // 2. Write 8-byte PNG signature
                                    a0 = s_dst
                                    addr.near @a1, _png_sig
                                    a2 = 8
                                    invoke _memcpy

                                    // 3. Write IHDR chunk at s_dst + 8 (25 bytes)
                                    a0 = s_dst
                                    a0 += 8
                                    a1 = 13
                                    invoke _write_be32
                                    a0 = s_dst
                                    a0 += 12
                                    movi @a1, 0x49484452    // "IHDR"
                                    invoke _write_be32
                                    a0 = s_dst
                                    a0 += 16
                                    a1:32 = s_w:32
                                    invoke _write_be32
                                    a0 = s_dst
                                    a0 += 20
                                    a1:32 = s_h:32
                                    invoke _write_be32
                                    t0 = 8
                                    mem8[s_dst + 24] = t0   // bit_depth = 8
                                    t0 = PNG_COLOR_RGBA
                                    mem8[s_dst + 25] = t0   // color_type = 6 (RGBA)
                                    t0 = 0
                                    mem8[s_dst + 26] = t0   // compression = 0
                                    mem8[s_dst + 27] = t0   // filter = 0
                                    mem8[s_dst + 28] = t0   // interlace = 0

                                    // IHDR CRC-32 over s_dst + 12 .. + 28 (17 bytes)
                                    a0 = 0
                                    a1 = s_dst
                                    a1 += 12
                                    a2 = 17
                                    invoke deflate.crc32_ieee_update
                                    a1:32 = r0:32
                                    a0 = s_dst
                                    a0 += 29
                                    invoke _write_be32

                                    // 4. Compress scanlines with zlib_compress into s_dst + 41
                                    movi @t0, deflate.DEFLATE_SCRATCH_BYTES
                                    a0 = s_sbuf
                                    a0 += t0
                                    a1 = mem64[stack + frame.raw_len]
                                    a2 = s_dst
                                    a2 += 41
                                    a3 = s_dcap
                                    a3 -= 57            // leave 4B IDAT CRC + 12B IEND
                                    a4 = s_sbuf
                                    invoke deflate.zlib_compress

                                    if r1 == 1 then
                                        movi @t1, 0x7fffffff
                                        if r0 <=u t1 then
                                            mem64[stack + frame.zlen] = r0

                                            // Write IDAT length at s_dst + 33 and "IDAT" at s_dst + 37
                                            a1:32 = r0:32
                                            a0 = s_dst
                                            a0 += 33
                                            invoke _write_be32
                                            a0 = s_dst
                                            a0 += 37
                                            movi @a1, 0x49444154    // "IDAT"
                                            invoke _write_be32

                                            // IDAT CRC-32 over ("IDAT" + zdata)
                                            a0 = 0
                                            a1 = s_dst
                                            a1 += 37
                                            a2 = mem64[stack + frame.zlen]
                                            a2 += 4
                                            invoke deflate.crc32_ieee_update
                                            a1:32 = r0:32
                                            a0 = s_dst
                                            a0 += 41
                                            t0 = mem64[stack + frame.zlen]
                                            a0 += t0
                                            invoke _write_be32

                                            // 5. Write 12-byte IEND chunk at s_dst + 45 + zlen
                                            a0 = s_dst
                                            a0 += 45
                                            t0 = mem64[stack + frame.zlen]
                                            a0 += t0
                                            addr.near @a1, _png_iend
                                            a2 = 12
                                            invoke _memcpy

                                            t0 = mem64[stack + frame.zlen]
                                            t0 += 57
                                            mem64[stack + frame.out_len] = t0
                                            t0 = 1
                                            mem64[stack + frame.ok] = t0
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            t0 = mem64[stack + frame.out_len]
            t1 = mem64[stack + frame.ok]
            r0 = t0
            r1 = t1
        end
        ret
    end

end
