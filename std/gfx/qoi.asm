// std/gfx/qoi.asm — Layer 1: Freestanding Dual-Arch QOI Lossless Image Encoder & Decoder
// Dependencies: none (zero OS imports, zero global state, zero heap allocation)
// Regions: text (0 bytes on import)
// Pin-safe: never touches abi.s5 (r15 on sysv_x64 / x28 on aapcs64)

if_arch x86
    bits 64
end

MAGIC_BE     = 0x716f6966       // "qoif" big-endian
HEADER_SIZE  = 14
END_SIZE     = 8
MAX_DIM      = 16384

QOI_OP_INDEX = 0x00
QOI_OP_DIFF  = 0x40
QOI_OP_LUMA  = 0x80
QOI_OP_RUN   = 0xc0
QOI_OP_RGB   = 0xfe
QOI_OP_RGBA  = 0xff

struct QoiInfo, layout=c
    width:      u32
    height:     u32
    channels:   u8              // 3 = RGB, 4 = RGBA
    colorspace: u8              // 0 = sRGB with linear alpha, 1 = all linear
    _pad:       u16
end
assert QoiInfo.SIZE == 12
assert QoiInfo.width == 0
assert QoiInfo.height == 4
assert QoiInfo.channels == 8
assert QoiInfo.colorspace == 9
assert QoiInfo._pad == 10

// ---- Public Contracts ----

// hydro: function max_encoded_size(width: u32, height: u32, channels: u32): usize
contract max_encoded_size
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function encode_rgba8(pixels: *const u8, width: u32, height: u32, dst: *u8, dst_cap: usize): (usize, bool)
contract encode_rgba8
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

// hydro: function decode_header(src: *const u8, src_len: usize, out_info: *QoiInfo): bool
contract decode_header
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function decode_rgba8(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, out_info: *QoiInfo): bool
contract decode_rgba8
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

// ---- Code ----
region text, align=16

// max_encoded_size(width: u32, height: u32, channels: u32) -> usize
// Returns 14 + width * height * (channels + 1) + 8, or 0 on invalid args / u64 overflow.
max_encoded_size:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0

        a0:32 = a0:32                   // zero-extend u32 width
        a1:32 = a1:32                   // zero-extend u32 height
        a2:32 = a2:32                   // zero-extend u32 channels

        t0 = 0                          // default return = 0
        if a0 ~= 0 then
            if a1 ~= 0 then
                // Validate channels == 3 || channels == 4 and load max safe pixel count
                t1 = 0
                if a2 == 3 then
                    // floor((2^64 - 1 - 22) / 4) = 0x3ffffffffffffffa
                    movi @t1, 0x3ffffffffffffffa
                elseif a2 == 4 then
                    // floor((2^64 - 1 - 22) / 5) = 0x333333333333332e
                    movi @t1, 0x333333333333332e
                end
                if t1 ~= 0 then
                    // w * h cannot overflow u64 since both are u32
                    a0 *= a1
                    if a0 <=u t1 then
                        a2 += 1
                        a0 *= a2
                        a0 += 22
                        t0 = a0
                    end
                end
            end
        end

        r0 = t0
        ret
    end

// decode_header(src: *const u8, src_len: usize, out_info: *QoiInfo) -> bool
decode_header:
    do
        let src @ abi.arg0, slen @ abi.arg1, info @ abi.arg2
        let w @ abi.arg3, h @ abi.arg4, chan @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0

        t0 = 0
        if src ~= 0 then
            if info ~= 0 then
                if slen >=u 22 then
                    // Read big-endian magic "qoif" at src[0..3]
                    w = mem8[src + 0]
                    w <<= 24
                    t1 = mem8[src + 1]
                    t1 <<= 16
                    w |= t1
                    t1 = mem8[src + 2]
                    t1 <<= 8
                    w |= t1
                    t1 = mem8[src + 3]
                    w |= t1

                    movi @t1, MAGIC_BE
                    if w:32 == t1:32 then
                        // Read big-endian width at src[4..7]
                        w = mem8[src + 4]
                        w <<= 24
                        t1 = mem8[src + 5]
                        t1 <<= 16
                        w |= t1
                        t1 = mem8[src + 6]
                        t1 <<= 8
                        w |= t1
                        t1 = mem8[src + 7]
                        w |= t1

                        // Read big-endian height at src[8..11]
                        h = mem8[src + 8]
                        h <<= 24
                        t1 = mem8[src + 9]
                        t1 <<= 16
                        h |= t1
                        t1 = mem8[src + 10]
                        t1 <<= 8
                        h |= t1
                        t1 = mem8[src + 11]
                        h |= t1

                        if w ~= 0 then
                            if h ~= 0 then
                                chan = mem8[src + 12]
                                if chan == 3 then
                                    t1 = 1
                                elseif chan == 4 then
                                    t1 = 1
                                else
                                    t1 = 0
                                end
                                if t1 == 1 then
                                    slen = mem8[src + 13]       // reuse slen for colorspace
                                    if slen <=u 1 then
                                        // Overflow-safe check for width * height * 4:
                                        // w * h fits in u64; multiplying by 4 is safe iff (w * h) >> 62 == 0
                                        t1 = w
                                        t1 *= h
                                        t1 >>= 62
                                        if t1 == 0 then
                                            mem32[info + QoiInfo.width] = w:32
                                            mem32[info + QoiInfo.height] = h:32
                                            mem8[info + QoiInfo.channels] = chan
                                            mem8[info + QoiInfo.colorspace] = slen
                                            t1 = 0
                                            mem16[info + QoiInfo._pad] = t1
                                            t0 = 1
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        r0 = t0
        ret
    end

// encode_rgba8(pixels: *const u8, width: u32, height: u32, dst: *u8, dst_cap: usize) -> (written: usize, ok: bool)
encode_rgba8:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_src @ abi.s0, s_dst @ abi.s1, s_pos @ abi.s2
        let s_cap @ abi.s3, s_idx @ abi.s4

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(total_px: u64, px_i: u64, px_prev: u64, run: u64, ok: u64, index: u32[64]), align 16
            a1:32 = a1:32               // width
            a2:32 = a2:32               // height

            t0 = 0
            mem64[stack + frame.ok] = t0
            s_pos = 0

            if a0 ~= 0 then
                if a3 ~= 0 then
                    if a1 ~= 0 then
                        if a2 ~= 0 then
                            if a4 >=u 22 then
                                // Overflow-safe total_px * 4 check
                                t0 = a1
                                t0 *= a2
                                t1 = t0
                                t1 >>= 62
                                if t1 == 0 then
                                    s_src = a0
                                    s_dst = a3
                                    s_cap = a4
                                    mem64[stack + frame.total_px] = t0

                                    // Write 14-byte QOI header ("qoif", width BE32, height BE32, ch=4, cs=0)
                                    t0 = 0x71
                                    mem8[s_dst + 0] = t0
                                    t0 = 0x6f
                                    mem8[s_dst + 1] = t0
                                    t0 = 0x69
                                    mem8[s_dst + 2] = t0
                                    t0 = 0x66
                                    mem8[s_dst + 3] = t0

                                    t0:32 = a1:32
                                    t0:32 >>= 24
                                    mem8[s_dst + 4] = t0
                                    t0:32 = a1:32
                                    t0:32 >>= 16
                                    mem8[s_dst + 5] = t0
                                    t0:32 = a1:32
                                    t0:32 >>= 8
                                    mem8[s_dst + 6] = t0
                                    mem8[s_dst + 7] = a1

                                    t0:32 = a2:32
                                    t0:32 >>= 24
                                    mem8[s_dst + 8] = t0
                                    t0:32 = a2:32
                                    t0:32 >>= 16
                                    mem8[s_dst + 9] = t0
                                    t0:32 = a2:32
                                    t0:32 >>= 8
                                    mem8[s_dst + 10] = t0
                                    mem8[s_dst + 11] = a2

                                    t0 = 4
                                    mem8[s_dst + 12] = t0
                                    t0 = 0
                                    mem8[s_dst + 13] = t0

                                    s_pos = 14

                                    // Zero 256-byte hash table on stack
                                    addr_stack @s_idx, frame.index
                                    t0 = 0
                                    t1 = 0
                                    while t0 <u 256 do
                                        mem64[s_idx + t0] = t1
                                        t0 += 8
                                    end

                                    // Initialize running state: px_prev = (0, 0, 0, 255), run = 0
                                    movi @t0, 0xff000000
                                    mem64[stack + frame.px_prev] = t0
                                    t0 = 0
                                    mem64[stack + frame.run] = t0
                                    mem64[stack + frame.px_i] = t0
                                    t0 = 1
                                    mem64[stack + frame.ok] = t0

                                    // Main pixel encoding loop
                                    a0 = mem64[stack + frame.total_px]
                                    a1 = 0                      // px_i
                                    while a1 <u a0 do
                                        // Load current RGBA pixel (little-endian: r | g<<8 | b<<16 | a<<24)
                                        a2:32 = mem32[s_src]
                                        s_src += 4
                                        a3 = mem64[stack + frame.px_prev]

                                        if a2:32 == a3:32 then
                                            a4 = mem64[stack + frame.run]
                                            a4 += 1
                                            t0 = a1
                                            t0 += 1
                                            if a4 == 62 then
                                                // Flush max run of 62
                                                if s_pos <u s_cap then
                                                    t1 = QOI_OP_RUN | 61
                                                    mem8[s_dst + s_pos] = t1
                                                    s_pos += 1
                                                    a4 = 0
                                                    mem64[stack + frame.run] = a4
                                                else
                                                    t0 = 0
                                                    mem64[stack + frame.ok] = t0
                                                    break
                                                end
                                            elseif t0 == a0 then
                                                // Flush final run on last pixel
                                                if s_pos <u s_cap then
                                                    t1 = a4
                                                    t1 -= 1
                                                    t1 |= QOI_OP_RUN
                                                    mem8[s_dst + s_pos] = t1
                                                    s_pos += 1
                                                    a4 = 0
                                                    mem64[stack + frame.run] = a4
                                                else
                                                    t0 = 0
                                                    mem64[stack + frame.ok] = t0
                                                    break
                                                end
                                            else
                                                mem64[stack + frame.run] = a4
                                            end
                                        else
                                            // Flush any pending run first
                                            a4 = mem64[stack + frame.run]
                                            if a4 ~= 0 then
                                                if s_pos <u s_cap then
                                                    t1 = a4
                                                    t1 -= 1
                                                    t1 |= QOI_OP_RUN
                                                    mem8[s_dst + s_pos] = t1
                                                    s_pos += 1
                                                    a4 = 0
                                                    mem64[stack + frame.run] = a4
                                                else
                                                    t0 = 0
                                                    mem64[stack + frame.ok] = t0
                                                    break
                                                end
                                            end

                                            // Compute hash = (r*3 + g*5 + b*7 + a*11) & 63
                                            // r = a2 & 0xff
                                            a4 = a2
                                            a4 &= 0xff
                                            t0 = a4
                                            t0 <<= 1
                                            a4 += t0            // r * 3
                                            // g = (a2 >> 8) & 0xff
                                            a5 = a2
                                            a5 >>= 8
                                            a5 &= 0xff
                                            t0 = a5
                                            t0 <<= 2
                                            t0 += a5            // g * 5
                                            a4 += t0
                                            // b = (a2 >> 16) & 0xff
                                            a5 = a2
                                            a5 >>= 16
                                            a5 &= 0xff
                                            t0 = a5
                                            t0 <<= 3
                                            t0 -= a5            // b * 7
                                            a4 += t0
                                            // a = (a2 >> 24) & 0xff
                                            a5 = a2
                                            a5 >>= 24
                                            a5 &= 0xff
                                            t0 = a5
                                            t0 <<= 3
                                            t1 = a5
                                            t1 <<= 1
                                            t0 += t1
                                            t0 += a5            // a * 11
                                            a4 += t0
                                            a4 &= 63

                                            t0:32 = mem32[s_idx + a4 * 4]
                                            if t0:32 == a2:32 then
                                                // QOI_OP_INDEX
                                                if s_pos <u s_cap then
                                                    mem8[s_dst + s_pos] = a4
                                                    s_pos += 1
                                                else
                                                    t0 = 0
                                                    mem64[stack + frame.ok] = t0
                                                    break
                                                end
                                            else
                                                mem32[s_idx + a4 * 4] = a2:32

                                                // Compare alpha: a5 already holds cur_a
                                                t0 = a3
                                                t0 >>= 24
                                                t0 &= 0xff      // prev_a
                                                if a5 == t0 then
                                                    // Same alpha: try DIFF, then LUMA, else RGB
                                                    // Save px_i on stack so a0/a1/a4/a5 are free for dr/dg/db
                                                    mem64[stack + frame.px_i] = a1

                                                    // dr = (r - prev_r) & 0xff
                                                    a4 = a2
                                                    a4 &= 0xff
                                                    t0 = a3
                                                    t0 &= 0xff
                                                    a4 -= t0
                                                    a4 &= 0xff

                                                    // dg = (g - prev_g) & 0xff
                                                    a5 = a2
                                                    a5 >>= 8
                                                    a5 &= 0xff
                                                    t0 = a3
                                                    t0 >>= 8
                                                    t0 &= 0xff
                                                    a5 -= t0
                                                    a5 &= 0xff

                                                    // db = (b - prev_b) & 0xff
                                                    a1 = a2
                                                    a1 >>= 16
                                                    a1 &= 0xff
                                                    t0 = a3
                                                    t0 >>= 16
                                                    t0 &= 0xff
                                                    a1 -= t0
                                                    a1 &= 0xff

                                                    // Check QOI_OP_DIFF: vr_b, vg_b, vb_b all <= 3
                                                    t0 = a4
                                                    t0 += 2
                                                    t0 &= 0xff
                                                    t1 = 0              // emitted flag
                                                    if t0 <=u 3 then
                                                        t0 = a5
                                                        t0 += 2
                                                        t0 &= 0xff
                                                        if t0 <=u 3 then
                                                            t0 = a1
                                                            t0 += 2
                                                            t0 &= 0xff
                                                            if t0 <=u 3 then
                                                                if s_pos <u s_cap then
                                                                    t0 = a4
                                                                    t0 += 2
                                                                    t0 &= 3
                                                                    t0 <<= 4
                                                                    t1 = a5
                                                                    t1 += 2
                                                                    t1 &= 3
                                                                    t1 <<= 2
                                                                    t0 |= t1
                                                                    t1 = a1
                                                                    t1 += 2
                                                                    t1 &= 3
                                                                    t0 |= t1
                                                                    t0 |= QOI_OP_DIFF
                                                                    mem8[s_dst + s_pos] = t0
                                                                    s_pos += 1
                                                                    t1 = 1
                                                                else
                                                                    t0 = 0
                                                                    mem64[stack + frame.ok] = t0
                                                                    t1 = 2
                                                                end
                                                            end
                                                        end
                                                    end

                                                    if t1 == 0 then
                                                        // Check QOI_OP_LUMA: vg_32 <= 63, dr_dg_8 <= 15, db_dg_8 <= 15
                                                        t0 = a5
                                                        t0 += 32
                                                        t0 &= 0xff
                                                        if t0 <=u 63 then
                                                            t0 = a4
                                                            t0 -= a5
                                                            t0 += 8
                                                            t0 &= 0xff
                                                            if t0 <=u 15 then
                                                                t0 = a1
                                                                t0 -= a5
                                                                t0 += 8
                                                                t0 &= 0xff
                                                                if t0 <=u 15 then
                                                                    t0 = s_cap
                                                                    t0 -= s_pos
                                                                    if t0 >=u 2 then
                                                                        t0 = a5
                                                                        t0 += 32
                                                                        t0 &= 0x3f
                                                                        t0 |= QOI_OP_LUMA
                                                                        mem8[s_dst + s_pos] = t0
                                                                        s_pos += 1
                                                                        t0 = a4
                                                                        t0 -= a5
                                                                        t0 += 8
                                                                        t0 &= 0x0f
                                                                        t0 <<= 4
                                                                        t1 = a1
                                                                        t1 -= a5
                                                                        t1 += 8
                                                                        t1 &= 0x0f
                                                                        t0 |= t1
                                                                        mem8[s_dst + s_pos] = t0
                                                                        s_pos += 1
                                                                        t1 = 1
                                                                    else
                                                                        t0 = 0
                                                                        mem64[stack + frame.ok] = t0
                                                                        t1 = 2
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end

                                                    if t1 == 0 then
                                                        // Fallback: QOI_OP_RGB (4 bytes)
                                                        t0 = s_cap
                                                        t0 -= s_pos
                                                        if t0 >=u 4 then
                                                            t1 = s_dst
                                                            t1 += s_pos
                                                            t0 = QOI_OP_RGB
                                                            mem8[t1 + 0] = t0
                                                            mem8[t1 + 1] = a2
                                                            t0 = a2
                                                            t0 >>= 8
                                                            mem8[t1 + 2] = t0
                                                            t0 = a2
                                                            t0 >>= 16
                                                            mem8[t1 + 3] = t0
                                                            s_pos += 4
                                                            t1 = 1
                                                        else
                                                            t0 = 0
                                                            mem64[stack + frame.ok] = t0
                                                            t1 = 2
                                                        end
                                                    end

                                                    a1 = mem64[stack + frame.px_i]
                                                    if t1 == 2 then
                                                        break
                                                    end
                                                else
                                                    // Alpha changed: QOI_OP_RGBA (5 bytes)
                                                    t0 = s_cap
                                                    t0 -= s_pos
                                                    if t0 >=u 5 then
                                                        t1 = s_dst
                                                        t1 += s_pos
                                                        t0 = QOI_OP_RGBA
                                                        mem8[t1 + 0] = t0
                                                        mem8[t1 + 1] = a2
                                                        t0 = a2
                                                        t0 >>= 8
                                                        mem8[t1 + 2] = t0
                                                        t0 = a2
                                                        t0 >>= 16
                                                        mem8[t1 + 3] = t0
                                                        mem8[t1 + 4] = a5
                                                        s_pos += 5
                                                    else
                                                        t0 = 0
                                                        mem64[stack + frame.ok] = t0
                                                        break
                                                    end
                                                end
                                            end

                                            mem64[stack + frame.px_prev] = a2
                                        end

                                        a1 += 1
                                    end

                                    // Emit 8-byte end marker: 00 00 00 00 00 00 00 01
                                    t0 = mem64[stack + frame.ok]
                                    if t0 == 1 then
                                        t1 = s_cap
                                        t1 -= s_pos
                                        if t1 >=u 8 then
                                            t1 = s_dst
                                            t1 += s_pos
                                            t0 = 0
                                            mem32[t1 + 0] = t0:32
                                            movi @t0, 0x01000000
                                            mem32[t1 + 4] = t0:32
                                            s_pos += 8
                                        else
                                            t0 = 0
                                            mem64[stack + frame.ok] = t0
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            t0 = mem64[stack + frame.ok]
            if t0 == 1 then
                r0 = s_pos
                r1 = 1
            else
                r0 = 0
                r1 = 0
            end
        end
        ret
    end

// decode_rgba8(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize, out_info: *QoiInfo) -> bool
decode_rgba8:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0
        let s_src @ abi.s0, s_dst @ abi.s1, s_pos @ abi.s2
        let s_cend @ abi.s3, s_idx @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_info: u64, dst_cap: u64, channels: u64, ok: u64, hdr: QoiInfo, index: u32[64]), align 16
            s_src = a0
            s_cend = a1                 // temporarily holds src_len
            s_dst = a2
            mem64[stack + frame.dst_cap] = a3
            mem64[stack + frame.out_info] = a4

            t0 = 0
            mem64[stack + frame.ok] = t0

            if s_dst ~= 0 then
                // Validate and parse 14-byte header into local hdr
                a0 = s_src
                a1 = s_cend
                addr_stack @a2, frame.hdr
                invoke decode_header

                if r0 == 1 then
                    // Compute required output buffer size = width * height * 4
                    addr_stack @a0, frame.hdr
                    a1:32 = mem32[a0 + QoiInfo.width]
                    a2:32 = mem32[a0 + QoiInfo.height]
                    t0 = mem8[a0 + QoiInfo.channels]
                    mem64[stack + frame.channels] = t0

                    a1 *= a2            // total_px (overflow already checked by decode_header)
                    t0 = a1
                    t0 <<= 2            // need_bytes = total_px * 4
                    t1 = mem64[stack + frame.dst_cap]

                    if t1 >=u t0 then
                        s_cend -= 8     // chunks_end = src_len - 8
                        s_pos = 14

                        // Zero 256-byte hash table on stack
                        addr_stack @s_idx, frame.index
                        t0 = 0
                        t1 = 0
                        while t0 <u 256 do
                            mem64[s_idx + t0] = t1
                            t0 += 8
                        end

                        // Running decode state:
                        // a0 = rem (remaining pixels), a1 = px (RGBA LE32), a2 = run
                        a0 = a1
                        movi @a1, 0xff000000
                        a2 = 0
                        t0 = 1
                        mem64[stack + frame.ok] = t0

                        while a0 >u 0 do
                            if a2 >u 0 then
                                a2 -= 1
                            else
                                if s_pos >=u s_cend then
                                    t0 = 0
                                    mem64[stack + frame.ok] = t0
                                    break
                                end

                                a3 = mem8[s_src + s_pos]
                                s_pos += 1

                                // a5 = 1 if index table should be updated after chunk decode
                                a5 = 1

                                match a3
                                when QOI_OP_RGB then
                                    t0 = s_cend
                                    t0 -= s_pos
                                    if t0 <u 3 then
                                        t0 = 0
                                        mem64[stack + frame.ok] = t0
                                        break
                                    end
                                    // Keep alpha byte (bits 24..31), replace R, G, B
                                    t1 = s_src
                                    t1 += s_pos
                                    movi @t0, 0xff000000
                                    a1 &= t0
                                    t0 = mem8[t1 + 0]
                                    a1 |= t0
                                    t0 = mem8[t1 + 1]
                                    t0 <<= 8
                                    a1 |= t0
                                    t0 = mem8[t1 + 2]
                                    t0 <<= 16
                                    a1 |= t0
                                    s_pos += 3
                                when QOI_OP_RGBA then
                                    t0 = s_cend
                                    t0 -= s_pos
                                    if t0 <u 4 then
                                        t0 = 0
                                        mem64[stack + frame.ok] = t0
                                        break
                                    end
                                    a1:32 = mem32[s_src + s_pos]
                                    s_pos += 4
                                else
                                    t0 = a3
                                    t0 &= 0xc0
                                    match t0
                                    when QOI_OP_INDEX then
                                        a1:32 = mem32[s_idx + a3 * 4]
                                    when QOI_OP_DIFF then
                                        // r = (r + ((b1 >> 4) & 3) - 2) & 0xff
                                        a4 = a1
                                        a4 &= 0xff
                                        t0 = a3
                                        t0 >>= 4
                                        t0 &= 3
                                        a4 += t0
                                        a4 -= 2
                                        a4 &= 0xff

                                        // g = (g + ((b1 >> 2) & 3) - 2) & 0xff
                                        t1 = a1
                                        t1 >>= 8
                                        t1 &= 0xff
                                        t0 = a3
                                        t0 >>= 2
                                        t0 &= 3
                                        t1 += t0
                                        t1 -= 2
                                        t1 &= 0xff
                                        t1 <<= 8
                                        a4 |= t1

                                        // b = (b + (b1 & 3) - 2) & 0xff
                                        t1 = a1
                                        t1 >>= 16
                                        t1 &= 0xff
                                        t0 = a3
                                        t0 &= 3
                                        t1 += t0
                                        t1 -= 2
                                        t1 &= 0xff
                                        t1 <<= 16
                                        a4 |= t1

                                        // Preserve alpha
                                        movi @t0, 0xff000000
                                        a1 &= t0
                                        a1 |= a4
                                    when QOI_OP_LUMA then
                                        if s_pos >=u s_cend then
                                            t0 = 0
                                            mem64[stack + frame.ok] = t0
                                            break
                                        end
                                        a4 = mem8[s_src + s_pos]        // b2
                                        s_pos += 1

                                        // vg = (b1 & 0x3f) - 32 (mod 256)
                                        a3 &= 0x3f
                                        a3 -= 32

                                        // r = (r + vg - 8 + ((b2 >> 4) & 0x0f)) & 0xff
                                        t0 = a1
                                        t0 &= 0xff
                                        t0 += a3
                                        t0 -= 8
                                        t1 = a4
                                        t1 >>= 4
                                        t1 &= 0x0f
                                        t0 += t1
                                        t0 &= 0xff

                                        // g = (g + vg) & 0xff
                                        t1 = a1
                                        t1 >>= 8
                                        t1 &= 0xff
                                        t1 += a3
                                        t1 &= 0xff
                                        t1 <<= 8
                                        t0 |= t1

                                        // b = (b + vg - 8 + (b2 & 0x0f)) & 0xff
                                        t1 = a1
                                        t1 >>= 16
                                        t1 &= 0xff
                                        t1 += a3
                                        t1 -= 8
                                        a4 &= 0x0f
                                        t1 += a4
                                        t1 &= 0xff
                                        t1 <<= 16
                                        t0 |= t1

                                        // Preserve alpha
                                        movi @t1, 0xff000000
                                        a1 &= t1
                                        a1 |= t0
                                    else
                                        // QOI_OP_RUN (0xc0..0xfd): repeat (b1 & 0x3f) additional times
                                        a2 = a3
                                        a2 &= 0x3f
                                        a5 = 0
                                    end
                                end

                                if a5 == 1 then
                                    // index[(r*3 + g*5 + b*7 + a*11) & 63] = px
                                    a3 = a1
                                    a3 &= 0xff
                                    t0 = a3
                                    t0 <<= 1
                                    a3 += t0                    // r * 3

                                    a4 = a1
                                    a4 >>= 8
                                    a4 &= 0xff
                                    t0 = a4
                                    t0 <<= 2
                                    t0 += a4                    // g * 5
                                    a3 += t0

                                    a4 = a1
                                    a4 >>= 16
                                    a4 &= 0xff
                                    t0 = a4
                                    t0 <<= 3
                                    t0 -= a4                    // b * 7
                                    a3 += t0

                                    a4 = a1
                                    a4 >>= 24
                                    a4 &= 0xff
                                    t0 = a4
                                    t0 <<= 3
                                    t1 = a4
                                    t1 <<= 1
                                    t0 += t1
                                    t0 += a4                    // a * 11
                                    a3 += t0
                                    a3 &= 63

                                    mem32[s_idx + a3 * 4] = a1:32
                                end
                            end

                            // Emit RGBA8 pixel (force a=255 for 3-channel RGB QOI streams)
                            t0 = mem64[stack + frame.channels]
                            if t0 == 3 then
                                movi @t1, 0xff000000
                                t0:32 = a1:32
                                t0 |= t1
                                mem32[s_dst] = t0:32
                            else
                                mem32[s_dst] = a1:32
                            end
                            s_dst += 4
                            a0 -= 1
                        end

                        // Verify stream ended cleanly: no leftover run, exact end-of-chunks, valid 8-byte end marker
                        t0 = mem64[stack + frame.ok]
                        if t0 == 1 then
                            if a2 ~= 0 then
                                t0 = 0
                            elseif s_pos ~= s_cend then
                                t0 = 0
                            else
                                a3 = s_src
                                a3 += s_cend
                                t1:32 = mem32[a3 + 0]
                                if t1:32 ~= 0 then
                                    t0 = 0
                                else
                                    t1:32 = mem32[a3 + 4]
                                    movi @a4, 0x01000000
                                    if t1:32 ~= a4:32 then
                                        t0 = 0
                                    end
                                end
                            end
                            mem64[stack + frame.ok] = t0

                            if t0 == 1 then
                                a4 = mem64[stack + frame.out_info]
                                if a4 ~= 0 then
                                    addr_stack @a0, frame.hdr
                                    t1:32 = mem32[a0 + 0]
                                    mem32[a4 + 0] = t1:32
                                    t1:32 = mem32[a0 + 4]
                                    mem32[a4 + 4] = t1:32
                                    t1:32 = mem32[a0 + 8]
                                    mem32[a4 + 8] = t1:32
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

end
