// std/gfx/boxdraw.asm — Layer 1: Freestanding Dual-Arch Procedural Box Drawing, Block, Braille & Powerline Rasterizer
// Dependencies: none (100% freestanding, zero OS, zero heap, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), pure integer, scales seamlessly to any (cell_w, cell_h).
// Regions: text (0 bytes emitted on import)
//
// Supported Unicode ranges:
//   - U+2500..U+257F: Box Drawing (light/heavy/double arms, double corners, dashes, rounded arcs, diagonals)
//   - U+2580..U+259F: Block Elements (fractional eighths with AA edge, seamless halves/quadrants, flat shades)
//   - U+2800..U+28FF: Braille Patterns (exact Unicode 2x4 dot bit order: left=0,1,2,6; right=3,4,5,7)
//   - U+E0B0..U+E0B3: Powerline right/left filled triangles & chevron outlines (4x vertical SSAA)
//
// Output: 8-bit coverage mask (0..255) in caller-supplied u8[cell_h * stride], pairing directly with
// `std/gfx/blit.asm` (`blit_alpha_mask` / `blit_alpha_mask_strided`). Never touches row padding.

if_arch x86
    bits 64
end

// ---- Routine Contracts ----

// hydro: function boxdraw_is_supported(cp: u32): bool
contract boxdraw_is_supported
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function boxdraw_render_mask(dst: *u8, cp: u32, dims_wh: u32, stride: u32): i64
// Renders procedural 8-bit coverage mask into dst[0..h-1][0..w-1] (dims_wh = (h << 16) | w).
// Returns 1 if rendered, 0 if cp is unsupported (dst untouched), or -1 on invalid args (stride < w or NULL dst).
contract boxdraw_render_mask
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

// Internal helper: fill box [x0, x1) x [y0, y1) with max(dst, val); xy0=(y0<<16)|x0, xy1=(y1<<16)|x1
contract _bd_max_rect
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.arg2, abi.arg3, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding)
// ============================================================================

region text, align=16

// boxdraw_is_supported(arg0=cp:u32) -> ret0=1 if supported, 0 otherwise
boxdraw_is_supported:
    do
        let cp @ abi.arg0
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        t0:32 := cp:32
        // U+2500..U+259F (Box Drawing + Block Elements)
        movi @t1, 0x2500
        if t0 >=u t1 then
            movi @t1, 0x259f
            if t0 <=u t1 then
                res = 1
                ret
            end
        end
        // U+2800..U+28FF (Braille Patterns)
        movi @t1, 0x2800
        if t0 >=u t1 then
            movi @t1, 0x28ff
            if t0 <=u t1 then
                res = 1
                ret
            end
        end
        // U+E0B0..U+E0B3 (Powerline)
        movi @t1, 0xe0b0
        if t0 >=u t1 then
            movi @t1, 0xe0b3
            if t0 <=u t1 then
                res = 1
                ret
            end
        end
        res = 0
        ret
    end

// _bd_max_rect(arg0=dst, arg1=stride, arg2=(y0<<16)|x0, arg3=(y1<<16)|x1, arg4=val)
// Writes dst[y, x] = max(dst[y, x], val) for x in [x0, x1), y in [y0, y1).
_bd_max_rect:
    do
        let dst @ abi.arg0, str @ abi.arg1, xy0 @ abi.arg2, xy1 @ abi.arg3, val @ abi.arg4, row_p @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let lx0 @ abi.s0, ly0 @ abi.s1, lx1 @ abi.s2, ly1 @ abi.s3

        frame save abi.s0, abi.s1, abi.s2, abi.s3
            lx0 = xy0
            lx0 &= 0xffff
            ly0 = xy0
            ly0 >>= 16
            ly0 &= 0xffff
            lx1 = xy1
            lx1 &= 0xffff
            ly1 = xy1
            ly1 >>= 16
            ly1 &= 0xffff

            if lx0 <u lx1 then
                if ly0 <u ly1 then
                    row_p = ly0
                    row_p *= str
                    row_p += dst
                    while ly0 <u ly1 do
                        t0 = lx0
                        while t0 <u lx1 do
                            t1 = mem8[row_p + t0]
                            if val >u t1 then
                                mem8[row_p + t0] = val
                            end
                            t0 += 1
                        end
                        row_p += str
                        ly0 += 1
                    end
                end
            end
        end
        ret
    end

// boxdraw_render_mask(arg0=dst, arg1=cp:u32, arg2=dims_wh:u32, arg3=stride:u32) -> ret0=1 rendered / 0 unsupported / -1 err
boxdraw_render_mask:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let dst_s @ abi.s0, cp_s @ abi.s1, w_s @ abi.s2, h_s @ abi.s3, str_s @ abi.s4, work_s @ abi.s5

        // Check support first (without touching dst!)
        t0:32 := a1:32
        t1 = 0
        movi @a4, 0x2500
        if t0 >=u a4 then
            movi @a4, 0x259f
            if t0 <=u a4 then
                t1 = 1
            end
        end
        if t1 == 0 then
            movi @a4, 0x2800
            if t0 >=u a4 then
                movi @a4, 0x28ff
                if t0 <=u a4 then
                    t1 = 1
                end
            end
        end
        if t1 == 0 then
            movi @a4, 0xe0b0
            if t0 >=u a4 then
                movi @a4, 0xe0b3
                if t0 <=u a4 then
                    t1 = 1
                end
            end
        end
        if t1 == 0 then
            res = 0
            ret
        end

        // Unpack dimensions and validate args
        t0 = a2
        t0 &= 0xffff                // w
        t1 = a2
        t1 >>= 16
        t1 &= 0xffff                // h
        if t0 == 0 then
            res = 1                 // empty supported cell -> valid no-op
            ret
        end
        if t1 == 0 then
            res = 1
            ret
        end
        if a0 == 0 then
            res = -1
            ret
        end
        a3:32 := a3:32
        if a3 <u t0 then
            res = -1
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(tl: u64, th: u64, cx: u64, cy: u64, gap: u64, px: u64, py: u64, tmp0: u64, tmp1: u64, tmp2: u64), align 16
            dst_s = a0
            cp_s:32 := a1:32
            w_s = t0
            h_s = t1
            str_s = a3

            // Zero active cell area [0..h_s) x [0..w_s) without touching row padding!
            a0 = dst_s
            a1 = 0
            t0 = 0
            while a1 <u h_s do
                a2 = 0
                while a2 <u w_s do
                    mem8[a0 + a2] = t0
                    a2 += 1
                end
                a0 += str_s
                a1 += 1
            end

            // Compute shared stroke geometry:
            //   tl = max(1, (min(w, h) + 6) / 12)  (approximated via shift/loop: 1 for <=11, 2 for 12..23, ...)
            t0 = w_s
            if h_s <u t0 then
                t0 = h_s
            end
            t0 += 6
            t1 = 0
            while t0 >=u 12 do
                t0 -= 12
                t1 += 1
            end
            if t1 == 0 then
                t1 = 1
            end
            mem64[stack + frame.tl] = t1
            t0 = t1
            t0 <<= 1
            if t0 >u w_s then
                t0 = w_s
            end
            if t0 >u h_s then
                t0 = h_s
            end
            mem64[stack + frame.th] = t0

            t0 = w_s
            t0 >>= 1
            mem64[stack + frame.cx] = t0
            t0 = h_s
            t0 >>= 1
            mem64[stack + frame.cy] = t0
            mem64[stack + frame.gap] = t1

            // ================================================================
            // Dispatch by Unicode block
            // ================================================================
            movi @t0, 0x257f
            if cp_s <=u t0 then
                // ---------------- BOX DRAWING (U+2500..U+257F) ----------------
                t0 = cp_s
                movi @t1, 0x2500
                t0 -= t1
                t0 <<= 1
                addr.near @t1, _bd_box_table
                work_s = mem16[t1 + t0]
                t0 = work_s
                t0 >>= 8
                t0 &= 0x0f                  // kind (0..10)

                if t0 == 8 then
                    // U+2571 ╱ (upper-right to lower-left)
                    mem64[stack + frame.tmp0] = t0
                elseif t0 == 9 then
                    // U+2572 ╲ (upper-left to lower-right)
                    mem64[stack + frame.tmp0] = t0
                elseif t0 == 10 then
                    // U+2573 ╳ (both diagonals)
                    mem64[stack + frame.tmp0] = t0
                else
                    t1 = 0
                    mem64[stack + frame.tmp0] = t1
                end

                t1 = mem64[stack + frame.tmp0]
                if t1 ~= 0 then
                    // Render diagonal(s) via distance from pixel center to cell diagonal
                    // Diagonal /: |(w - 1 - x)*h - y*w| <= half_band; Diagonal \: |x*h - y*w| <= half_band
                    t0 = w_s
                    if h_s >u t0 then
                        t0 = h_s
                    end
                    a4 = mem64[stack + frame.tl]
                    t0 *= a4                // half_band ~ max(w, h) * tl
                    mem64[stack + frame.tmp1] = t0

                    a1 = 0                  // y
                    while a1 <u h_s do
                        a2 = 0              // x
                        while a2 <u w_s do
                            a3 = 0          // cov
                            t0 = mem64[stack + frame.tmp0]
                            if t0 == 8 then
                                // ╱: diff = (w - 1 - x)*h - y*w
                                t1 = w_s
                                t1 -= 1
                                t1 -= a2
                                t1 *= h_s
                                a4 = a1
                                a4 *= w_s
                                if t1 >=u a4 then
                                    t1 -= a4
                                else
                                    a4 -= t1
                                    t1 = a4
                                end
                                a4 = mem64[stack + frame.tmp1]
                                if t1 <=u a4 then
                                    a3 = 255
                                end
                            elseif t0 == 9 then
                                // ╲: diff = x*h - y*w
                                t1 = a2
                                t1 *= h_s
                                a4 = a1
                                a4 *= w_s
                                if t1 >=u a4 then
                                    t1 -= a4
                                else
                                    a4 -= t1
                                    t1 = a4
                                end
                                a4 = mem64[stack + frame.tmp1]
                                if t1 <=u a4 then
                                    a3 = 255
                                end
                            else
                                // ╳: union of ╱ and ╲
                                t1 = a2
                                t1 *= h_s
                                a4 = a1
                                a4 *= w_s
                                if t1 >=u a4 then
                                    t1 -= a4
                                else
                                    a4 -= t1
                                    t1 = a4
                                end
                                a4 = mem64[stack + frame.tmp1]
                                if t1 <=u a4 then
                                    a3 = 255
                                end
                                t1 = w_s
                                t1 -= 1
                                t1 -= a2
                                t1 *= h_s
                                a4 = a1
                                a4 *= w_s
                                if t1 >=u a4 then
                                    t1 -= a4
                                else
                                    a4 -= t1
                                    t1 = a4
                                end
                                a4 = mem64[stack + frame.tmp1]
                                if t1 <=u a4 then
                                    a3 = 255
                                end
                            end
                            if a3 ~= 0 then
                                t0 = a1
                                t0 *= str_s
                                t0 += a2
                                mem8[dst_s + t0] = a3
                            end
                            a2 += 1
                        end
                        a1 += 1
                    end
                elseif t0 >=u 4 then
                    // Rounded arcs U+256D..U+2570 (kind 4=SE ╭, 5=SW ╮, 6=NW ╯, 7=NE ╰)
                    // Quarter-circle of radius r = min(cx, cy) tangent to straight centerlines, plus straight stubs!
                    a4 = mem64[stack + frame.cx]
                    t1 = mem64[stack + frame.cy]
                    if t1 <u a4 then
                        a4 = t1
                    end
                    if a4 == 0 then
                        a4 = 1
                    end
                    mem64[stack + frame.tmp0] = t0      // arc kind 4..7
                    mem64[stack + frame.tmp1] = a4      // radius r

                    // Determine arc center (acx, acy):
                    //   4 (╭ SE): acx = cx + r, acy = cy + r; arms go E from (cx+r..w) and S from (cy+r..h)
                    //   5 (╮ SW): acx = cx - r, acy = cy + r; arms go W from (0..cx-r) and S from (cy+r..h)
                    //   6 (╯ NW): acx = cx - r, acy = cy - r; arms go W from (0..cx-r) and N from (0..cy-r)
                    //   7 (╰ NE): acx = cx + r, acy = cy - r; arms go E from (cx+r..w) and N from (0..cy-r)
                    a1 = 0
                    while a1 <u h_s do
                        a2 = 0
                        while a2 <u w_s do
                            t0 = mem64[stack + frame.tmp0]
                            a4 = mem64[stack + frame.tmp1]      // r
                            // Compute squared distance from arc center & check quadrant
                            if t0 == 4 then
                                a3 = mem64[stack + frame.cx]
                                a3 += a4                        // acx
                                t1 = mem64[stack + frame.cy]
                                t1 += a4                        // acy
                                if a2 <=u a3 then
                                    if a1 <=u t1 then
                                        t0 = a3
                                        t0 -= a2
                                        t0 *= t0
                                        a3 = t1
                                        a3 -= a1
                                        a3 *= a3
                                        t0 += a3
                                        a3 = a4
                                        a3 *= a4
                                        // Band check: (r - tl)^2 <= d^2 <= (r + tl)^2
                                        t1 = mem64[stack + frame.tl]
                                        a4 += t1
                                        a4 *= a4
                                        if t0 <=u a4 then
                                            a4 = mem64[stack + frame.tmp1]
                                            if a4 >u t1 then
                                                a4 -= t1
                                            else
                                                a4 = 0
                                            end
                                            a4 *= a4
                                            if t0 >=u a4 then
                                                t0 = a1
                                                t0 *= str_s
                                                t0 += a2
                                                t1 = 255
                                                mem8[dst_s + t0] = t1
                                            end
                                        end
                                    end
                                end
                            elseif t0 == 5 then
                                a3 = mem64[stack + frame.cx]
                                a3 -= a4
                                t1 = mem64[stack + frame.cy]
                                t1 += a4
                                if a2 >=u a3 then
                                    if a1 <=u t1 then
                                        t0 = a2
                                        t0 -= a3
                                        t0 *= t0
                                        a3 = t1
                                        a3 -= a1
                                        a3 *= a3
                                        t0 += a3
                                        t1 = mem64[stack + frame.tl]
                                        a4 += t1
                                        a4 *= a4
                                        if t0 <=u a4 then
                                            a4 = mem64[stack + frame.tmp1]
                                            if a4 >u t1 then
                                                a4 -= t1
                                            else
                                                a4 = 0
                                            end
                                            a4 *= a4
                                            if t0 >=u a4 then
                                                t0 = a1
                                                t0 *= str_s
                                                t0 += a2
                                                t1 = 255
                                                mem8[dst_s + t0] = t1
                                            end
                                        end
                                    end
                                end
                            elseif t0 == 6 then
                                a3 = mem64[stack + frame.cx]
                                a3 -= a4
                                t1 = mem64[stack + frame.cy]
                                t1 -= a4
                                if a2 >=u a3 then
                                    if a1 >=u t1 then
                                        t0 = a2
                                        t0 -= a3
                                        t0 *= t0
                                        a3 = a1
                                        a3 -= t1
                                        a3 *= a3
                                        t0 += a3
                                        t1 = mem64[stack + frame.tl]
                                        a4 += t1
                                        a4 *= a4
                                        if t0 <=u a4 then
                                            a4 = mem64[stack + frame.tmp1]
                                            if a4 >u t1 then
                                                a4 -= t1
                                            else
                                                a4 = 0
                                            end
                                            a4 *= a4
                                            if t0 >=u a4 then
                                                t0 = a1
                                                t0 *= str_s
                                                t0 += a2
                                                t1 = 255
                                                mem8[dst_s + t0] = t1
                                            end
                                        end
                                    end
                                end
                            else
                                // kind == 7 (╰ NE)
                                a3 = mem64[stack + frame.cx]
                                a3 += a4
                                t1 = mem64[stack + frame.cy]
                                t1 -= a4
                                if a2 <=u a3 then
                                    if a1 >=u t1 then
                                        t0 = a3
                                        t0 -= a2
                                        t0 *= t0
                                        a3 = a1
                                        a3 -= t1
                                        a3 *= a3
                                        t0 += a3
                                        t1 = mem64[stack + frame.tl]
                                        a4 += t1
                                        a4 *= a4
                                        if t0 <=u a4 then
                                            a4 = mem64[stack + frame.tmp1]
                                            if a4 >u t1 then
                                                a4 -= t1
                                            else
                                                a4 = 0
                                            end
                                            a4 *= a4
                                            if t0 >=u a4 then
                                                t0 = a1
                                                t0 *= str_s
                                                t0 += a2
                                                t1 = 255
                                                mem8[dst_s + t0] = t1
                                            end
                                        end
                                    end
                                end
                            end
                            a2 += 1
                        end
                        a1 += 1
                    end

                    // Add straight stub extensions to cell borders for non-square cells (e.g. 8x16)
                    t0 = mem64[stack + frame.tmp0]
                    a4 = mem64[stack + frame.tmp1]      // r
                    t1 = mem64[stack + frame.tl]
                    // Vertical stub for S (kinds 4, 5) or N (kinds 6, 7)
                    if t0 <=u 5 then
                        // S stub: x in [cx - tl/2, cx - tl/2 + tl), y in [cy + r, h_s)
                        a2 = mem64[stack + frame.cx]
                        a3 = t1
                        a3 >>= 1
                        a2 -= a3
                        a3 = mem64[stack + frame.cy]
                        a3 += a4
                        a3 <<= 16
                        a2 |= a3
                        a3 = mem64[stack + frame.cx]
                        t0 = t1
                        t0 >>= 1
                        a3 -= t0
                        a3 += t1
                        t0 = h_s
                        t0 <<= 16
                        a3 |= t0
                        a0 = dst_s
                        a1 = str_s
                        a4 = 255
                        invoke _bd_max_rect
                    else
                        // N stub: y in [0, cy - r)
                        a2 = mem64[stack + frame.cx]
                        a3 = t1
                        a3 >>= 1
                        a2 -= a3
                        a3 = a2
                        a3 += t1
                        t0 = mem64[stack + frame.cy]
                        t0 -= a4
                        t0 <<= 16
                        a3 |= t0
                        a0 = dst_s
                        a1 = str_s
                        a4 = 255
                        invoke _bd_max_rect
                    end
                    // Horizontal stub for E (kinds 4, 7) or W (kinds 5, 6)
                    t0 = mem64[stack + frame.tmp0]
                    a4 = mem64[stack + frame.tmp1]
                    t1 = mem64[stack + frame.tl]
                    if t0 == 4 then
                        a2 = mem64[stack + frame.cx]
                        a2 += a4
                        a3 = mem64[stack + frame.cy]
                        t0 = t1
                        t0 >>= 1
                        a3 -= t0
                        t0 = a3
                        t0 += t1
                        a3 <<= 16
                        a2 |= a3
                        a3 = w_s
                        t0 <<= 16
                        a3 |= t0
                        a0 = dst_s
                        a1 = str_s
                        a4 = 255
                        invoke _bd_max_rect
                    elseif t0 == 7 then
                        a2 = mem64[stack + frame.cx]
                        a2 += a4
                        a3 = mem64[stack + frame.cy]
                        t0 = t1
                        t0 >>= 1
                        a3 -= t0
                        t0 = a3
                        t0 += t1
                        a3 <<= 16
                        a2 |= a3
                        a3 = w_s
                        t0 <<= 16
                        a3 |= t0
                        a0 = dst_s
                        a1 = str_s
                        a4 = 255
                        invoke _bd_max_rect
                    else
                        // W stub: x in [0, cx - r)
                        a3 = mem64[stack + frame.cy]
                        t0 = t1
                        t0 >>= 1
                        a3 -= t0
                        t0 = a3
                        t0 += t1
                        a2 = a3
                        a2 <<= 16
                        a3 = mem64[stack + frame.cx]
                        a3 -= a4
                        t0 <<= 16
                        a3 |= t0
                        a0 = dst_s
                        a1 = str_s
                        a4 = 255
                        invoke _bd_max_rect
                    end
                else
                    // ---------------- Standard / Heavy / Double / Dashed Box Arms ----------------
                    // work_s bits: 0..1=N, 2..3=E, 4..5=S, 6..7=W, 8..11=dash_kind (0=solid, 1=2dash, 2=3dash, 3=4dash)
                    // Determine double-rail half-offset `d = tl` (so rails at c - tl - tl/2 and c + tl - tl/2)
                    t0 = mem64[stack + frame.tl]
                    mem64[stack + frame.tmp0] = t0      // half_sep = tl
                    // Compute max stroke width on horizontal (E/W) and vertical (N/S) for seamless center join
                    t0 = work_s
                    t0 &= 3                             // N
                    t1 = work_s
                    t1 >>= 4
                    t1 &= 3                             // S
                    if t1 >u t0 then
                        t0 = t1
                    end
                    // v_half = half extent of vertical center (tl/2 for light, th/2 for heavy, tl + tl/2 for double)
                    if t0 == 3 then
                        t1 = mem64[stack + frame.tl]
                        t1 += 1
                    elseif t0 == 2 then
                        t1 = mem64[stack + frame.th]
                        t1 >>= 1
                    else
                        t1 = mem64[stack + frame.tl]
                        t1 >>= 1
                    end
                    mem64[stack + frame.tmp1] = t1      // v_half

                    t0 = work_s
                    t0 >>= 2
                    t0 &= 3                             // E
                    t1 = work_s
                    t1 >>= 6
                    t1 &= 3                             // W
                    if t1 >u t0 then
                        t0 = t1
                    end
                    if t0 == 3 then
                        t1 = mem64[stack + frame.tl]
                        t1 += 1
                    elseif t0 == 2 then
                        t1 = mem64[stack + frame.th]
                        t1 >>= 1
                    else
                        t1 = mem64[stack + frame.tl]
                        t1 >>= 1
                    end
                    mem64[stack + frame.tmp2] = t1      // h_half

                    // ---- Arm N (bits 0..1) ----
                    t0 = work_s
                    t0 &= 3
                    if t0 ~= 0 then
                        if t0 == 3 then
                            // Double N: two rails at cx - d and cx + d
                            t0 = mem64[stack + frame.tl]
                            t1 = mem64[stack + frame.cx]
                            if t1 >u t0 then
                                t1 -= t0
                            else
                                t1 = 0
                            end
                            // Left rail x in [t1, t1 + tl), y in [0, cy + h_half + 1)
                            a2 = t1
                            a3 = t1
                            a3 += t0
                            a4 = mem64[stack + frame.cy]
                            a0 = mem64[stack + frame.tmp2]
                            a4 += a0
                            a4 += 1
                            if a4 >u h_s then
                                a4 = h_s
                            end
                            a4 <<= 16
                            a3 |= a4
                            a0 = dst_s
                            a1 = str_s
                            a4 = 255
                            invoke _bd_max_rect

                            t0 = mem64[stack + frame.tl]
                            t1 = mem64[stack + frame.cx]
                            t1 += t0
                            if t1 >=u w_s then
                                t1 = w_s
                                t1 -= t0
                            end
                            a2 = t1
                            a3 = t1
                            a3 += t0
                            a4 = mem64[stack + frame.cy]
                            a0 = mem64[stack + frame.tmp2]
                            a4 += a0
                            a4 += 1
                            if a4 >u h_s then
                                a4 = h_s
                            end
                            a4 <<= 16
                            a3 |= a4
                            a0 = dst_s
                            a1 = str_s
                            a4 = 255
                            invoke _bd_max_rect
                        else
                            if t0 == 2 then
                                t0 = mem64[stack + frame.th]
                            else
                                t0 = mem64[stack + frame.tl]
                            end
                            t1 = mem64[stack + frame.cx]
                            a4 = t0
                            a4 >>= 1
                            if t1 >u a4 then
                                t1 -= a4
                            else
                                t1 = 0
                            end
                            a2 = t1
                            a3 = t1
                            a3 += t0
                            if a3 >u w_s then
                                a3 = w_s
                            end
                            a4 = mem64[stack + frame.cy]
                            a0 = mem64[stack + frame.tmp2]
                            a4 += a0
                            a4 += 1
                            if a4 >u h_s then
                                a4 = h_s
                            end
                            a4 <<= 16
                            a3 |= a4
                            a0 = dst_s
                            a1 = str_s
                            a4 = 255
                            invoke _bd_max_rect
                        end
                    end

                    // ---- Arm S (bits 4..5) ----
                    t0 = work_s
                    t0 >>= 4
                    t0 &= 3
                    if t0 ~= 0 then
                        if t0 == 3 then
                            t0 = mem64[stack + frame.tl]
                            t1 = mem64[stack + frame.cx]
                            if t1 >u t0 then
                                t1 -= t0
                            else
                                t1 = 0
                            end
                            a2 = mem64[stack + frame.cy]
                            a4 = mem64[stack + frame.tmp2]
                            if a2 >u a4 then
                                a2 -= a4
                            else
                                a2 = 0
                            end
                            a2 <<= 16
                            a2 |= t1
                            a3 = t1
                            a3 += t0
                            a4 = h_s
                            a4 <<= 16
                            a3 |= a4
                            a0 = dst_s
                            a1 = str_s
                            a4 = 255
                            invoke _bd_max_rect

                            t0 = mem64[stack + frame.tl]
                            t1 = mem64[stack + frame.cx]
                            t1 += t0
                            if t1 >=u w_s then
                                t1 = w_s
                                t1 -= t0
                            end
                            a2 = mem64[stack + frame.cy]
                            a4 = mem64[stack + frame.tmp2]
                            if a2 >u a4 then
                                a2 -= a4
                            else
                                a2 = 0
                            end
                            a2 <<= 16
                            a2 |= t1
                            a3 = t1
                            a3 += t0
                            a4 = h_s
                            a4 <<= 16
                            a3 |= a4
                            a0 = dst_s
                            a1 = str_s
                            a4 = 255
                            invoke _bd_max_rect
                        else
                            if t0 == 2 then
                                t0 = mem64[stack + frame.th]
                            else
                                t0 = mem64[stack + frame.tl]
                            end
                            t1 = mem64[stack + frame.cx]
                            a4 = t0
                            a4 >>= 1
                            if t1 >u a4 then
                                t1 -= a4
                            else
                                t1 = 0
                            end
                            a2 = mem64[stack + frame.cy]
                            a4 = mem64[stack + frame.tmp2]
                            if a2 >u a4 then
                                a2 -= a4
                            else
                                a2 = 0
                            end
                            a2 <<= 16
                            a2 |= t1
                            a3 = t1
                            a3 += t0
                            if a3 >u w_s then
                                a3 = w_s
                            end
                            a4 = h_s
                            a4 <<= 16
                            a3 |= a4
                            a0 = dst_s
                            a1 = str_s
                            a4 = 255
                            invoke _bd_max_rect
                        end
                    end

                    // ---- Arm W (bits 6..7) ----
                    t0 = work_s
                    t0 >>= 6
                    t0 &= 3
                    if t0 ~= 0 then
                        if t0 == 3 then
                            t0 = mem64[stack + frame.tl]
                            t1 = mem64[stack + frame.cy]
                            if t1 >u t0 then
                                t1 -= t0
                            else
                                t1 = 0
                            end
                            a2 = t1
                            a2 <<= 16
                            a3 = t1
                            a3 += t0
                            a3 <<= 16
                            a4 = mem64[stack + frame.cx]
                            a0 = mem64[stack + frame.tmp1]
                            a4 += a0
                            a4 += 1
                            if a4 >u w_s then
                                a4 = w_s
                            end
                            a3 |= a4
                            a0 = dst_s
                            a1 = str_s
                            a4 = 255
                            invoke _bd_max_rect

                            t0 = mem64[stack + frame.tl]
                            t1 = mem64[stack + frame.cy]
                            t1 += t0
                            if t1 >=u h_s then
                                t1 = h_s
                                t1 -= t0
                            end
                            a2 = t1
                            a2 <<= 16
                            a3 = t1
                            a3 += t0
                            a3 <<= 16
                            a4 = mem64[stack + frame.cx]
                            a0 = mem64[stack + frame.tmp1]
                            a4 += a0
                            a4 += 1
                            if a4 >u w_s then
                                a4 = w_s
                            end
                            a3 |= a4
                            a0 = dst_s
                            a1 = str_s
                            a4 = 255
                            invoke _bd_max_rect
                        else
                            if t0 == 2 then
                                t0 = mem64[stack + frame.th]
                            else
                                t0 = mem64[stack + frame.tl]
                            end
                            t1 = mem64[stack + frame.cy]
                            a4 = t0
                            a4 >>= 1
                            if t1 >u a4 then
                                t1 -= a4
                            else
                                t1 = 0
                            end
                            a2 = t1
                            a2 <<= 16
                            a3 = t1
                            a3 += t0
                            if a3 >u h_s then
                                a3 = h_s
                            end
                            a3 <<= 16
                            a4 = mem64[stack + frame.cx]
                            a0 = mem64[stack + frame.tmp1]
                            a4 += a0
                            a4 += 1
                            if a4 >u w_s then
                                a4 = w_s
                            end
                            a3 |= a4
                            a0 = dst_s
                            a1 = str_s
                            a4 = 255
                            invoke _bd_max_rect
                        end
                    end

                    // ---- Arm E (bits 2..3) ----
                    t0 = work_s
                    t0 >>= 2
                    t0 &= 3
                    if t0 ~= 0 then
                        if t0 == 3 then
                            t0 = mem64[stack + frame.tl]
                            t1 = mem64[stack + frame.cy]
                            if t1 >u t0 then
                                t1 -= t0
                            else
                                t1 = 0
                            end
                            a2 = t1
                            a2 <<= 16
                            a4 = mem64[stack + frame.cx]
                            a3 = mem64[stack + frame.tmp1]
                            if a4 >u a3 then
                                a4 -= a3
                            else
                                a4 = 0
                            end
                            a2 |= a4
                            a3 = t1
                            a3 += t0
                            a3 <<= 16
                            a3 |= w_s
                            a0 = dst_s
                            a1 = str_s
                            a4 = 255
                            invoke _bd_max_rect

                            t0 = mem64[stack + frame.tl]
                            t1 = mem64[stack + frame.cy]
                            t1 += t0
                            if t1 >=u h_s then
                                t1 = h_s
                                t1 -= t0
                            end
                            a2 = t1
                            a2 <<= 16
                            a4 = mem64[stack + frame.cx]
                            a3 = mem64[stack + frame.tmp1]
                            if a4 >u a3 then
                                a4 -= a3
                            else
                                a4 = 0
                            end
                            a2 |= a4
                            a3 = t1
                            a3 += t0
                            a3 <<= 16
                            a3 |= w_s
                            a0 = dst_s
                            a1 = str_s
                            a4 = 255
                            invoke _bd_max_rect
                        else
                            if t0 == 2 then
                                t0 = mem64[stack + frame.th]
                            else
                                t0 = mem64[stack + frame.tl]
                            end
                            t1 = mem64[stack + frame.cy]
                            a4 = t0
                            a4 >>= 1
                            if t1 >u a4 then
                                t1 -= a4
                            else
                                t1 = 0
                            end
                            a2 = t1
                            a2 <<= 16
                            a4 = mem64[stack + frame.cx]
                            a3 = mem64[stack + frame.tmp1]
                            if a4 >u a3 then
                                a4 -= a3
                            else
                                a4 = 0
                            end
                            a2 |= a4
                            a3 = t1
                            a3 += t0
                            if a3 >u h_s then
                                a3 = h_s
                            end
                            a3 <<= 16
                            a3 |= w_s
                            a0 = dst_s
                            a1 = str_s
                            a4 = 255
                            invoke _bd_max_rect
                        end
                    end

                    // ---- Apply dash cutout if dash_kind (bits 8..11) in 1..3 ----
                    t0 = work_s
                    t0 >>= 8
                    t0 &= 0x0f
                    if t0 >=u 1 then
                        if t0 <=u 3 then
                            // Number of dashes = t0 + 1 (2, 3, or 4); cut out gaps periodically
                            t0 += 1                 // n_dashes = 2..4
                            t1 = work_s
                            t1 &= 3                 // N != 0 -> vertical dash, else horizontal dash
                            if t1 ~= 0 then
                                // Vertical dash: clear rows where ((y * n_dashes * 2) / h_s) is odd
                                a1 = 0
                                while a1 <u h_s do
                                    a2 = a1
                                    a2 *= t0
                                    a2 <<= 1
                                    a3 = 0
                                    while a2 >=u h_s do
                                        a2 -= h_s
                                        a3 += 1
                                    end
                                    a3 &= 1
                                    if a3 ~= 0 then
                                        a4 = a1
                                        a4 *= str_s
                                        a4 += dst_s
                                        a2 = 0
                                        a3 = 0
                                        while a2 <u w_s do
                                            mem8[a4 + a2] = a3
                                            a2 += 1
                                        end
                                    end
                                    a1 += 1
                                end
                            else
                                // Horizontal dash: clear cols where ((x * n_dashes * 2) / w_s) is odd
                                a2 = 0
                                while a2 <u w_s do
                                    a1 = a2
                                    a1 *= t0
                                    a1 <<= 1
                                    a3 = 0
                                    while a1 >=u w_s do
                                        a1 -= w_s
                                        a3 += 1
                                    end
                                    a3 &= 1
                                    if a3 ~= 0 then
                                        a1 = 0
                                        a3 = 0
                                        while a1 <u h_s do
                                            a4 = a1
                                            a4 *= str_s
                                            a4 += a2
                                            mem8[dst_s + a4] = a3
                                            a1 += 1
                                        end
                                    end
                                    a2 += 1
                                end
                            end
                        end
                    end
                end

            else
                movi @t0, 0x259f
                if cp_s <=u t0 then
                    // ---------------- BLOCK ELEMENTS (U+2580..U+259F) ----------------
                t0 = cp_s
                movi @t1, 0x2580
                t0 -= t1

                if t0 == 0 then
                    // U+2580 ▀ Upper half: [0, w) x [0, cy)
                    a0 = dst_s
                    a1 = str_s
                    a2 = 0
                    a3 = mem64[stack + frame.cy]
                    a3 <<= 16
                    a3 |= w_s
                    a4 = 255
                    invoke _bd_max_rect
                elseif t0 <=u 8 then
                    // U+2581..U+2588 Lower k/8 blocks (k = t0 in 1..8) with exact fractional AA row!
                    // num = k * h_s; full = num >> 3; rem = num & 7
                    t1 = t0
                    t1 *= h_s
                    a4 = t1
                    a4 >>= 3                // full rows from bottom
                    t1 &= 7                 // fractional remainder 0..7
                    a2 = h_s
                    a2 -= a4                // y_full_start
                    mem64[stack + frame.tmp0] = a2
                    mem64[stack + frame.tmp1] = t1

                    if a4 ~= 0 then
                        a0 = dst_s
                        a1 = str_s
                        a2 <<= 16
                        a3 = h_s
                        a3 <<= 16
                        a3 |= w_s
                        a4 = 255
                        invoke _bd_max_rect
                    end
                    t1 = mem64[stack + frame.tmp1]
                    if t1 ~= 0 then
                        a2 = mem64[stack + frame.tmp0]
                        if a2 >u 0 then
                            a2 -= 1
                            a3 = a2
                            a3 += 1
                            a2 <<= 16
                            a3 <<= 16
                            a3 |= w_s
                            // cov = (rem * 255 + 4) >> 3
                            a4 = t1
                            a4 <<= 8
                            a4 -= t1
                            a4 += 4
                            a4 >>= 3
                            a0 = dst_s
                            a1 = str_s
                            invoke _bd_max_rect
                        end
                    end
                elseif t0 <=u 15 then
                    // U+2589..U+258F Left (16 - t0)/8 blocks (k = 16 - t0 in 7..1)
                    t1 = 16
                    t1 -= t0
                    t1 *= w_s
                    a4 = t1
                    a4 >>= 3                // full cols from left
                    t1 &= 7                 // fractional remainder
                    mem64[stack + frame.tmp0] = a4
                    mem64[stack + frame.tmp1] = t1

                    if a4 ~= 0 then
                        a0 = dst_s
                        a1 = str_s
                        a2 = 0
                        a3 = h_s
                        a3 <<= 16
                        a3 |= a4
                        a4 = 255
                        invoke _bd_max_rect
                    end
                    t1 = mem64[stack + frame.tmp1]
                    if t1 ~= 0 then
                        a2 = mem64[stack + frame.tmp0]
                        if a2 <u w_s then
                            a3 = a2
                            a3 += 1
                            t0 = h_s
                            t0 <<= 16
                            a3 |= t0
                            a4 = t1
                            a4 <<= 8
                            a4 -= t1
                            a4 += 4
                            a4 >>= 3
                            a0 = dst_s
                            a1 = str_s
                            invoke _bd_max_rect
                        end
                    end
                elseif t0 == 16 then
                    // U+2590 ▐ Right half: [cx, w) x [0, h)
                    a0 = dst_s
                    a1 = str_s
                    a2 = mem64[stack + frame.cx]
                    a3 = h_s
                    a3 <<= 16
                    a3 |= w_s
                    a4 = 255
                    invoke _bd_max_rect
                elseif t0 <=u 19 then
                    // U+2591 ░ (64), U+2592 ▒ (128), U+2593 ▓ (191) flat shades
                    if t0 == 17 then
                        a4 = 64
                    elseif t0 == 18 then
                        a4 = 128
                    else
                        a4 = 191
                    end
                    a0 = dst_s
                    a1 = str_s
                    a2 = 0
                    a3 = h_s
                    a3 <<= 16
                    a3 |= w_s
                    invoke _bd_max_rect
                elseif t0 == 20 then
                    // U+2594 ▔ Upper 1/8 block
                    t1 = h_s
                    a4 = t1
                    a4 >>= 3
                    t1 &= 7
                    mem64[stack + frame.tmp0] = a4
                    mem64[stack + frame.tmp1] = t1
                    if a4 ~= 0 then
                        a0 = dst_s
                        a1 = str_s
                        a2 = 0
                        a3 = a4
                        a3 <<= 16
                        a3 |= w_s
                        a4 = 255
                        invoke _bd_max_rect
                    end
                    t1 = mem64[stack + frame.tmp1]
                    if t1 ~= 0 then
                        a2 = mem64[stack + frame.tmp0]
                        if a2 <u h_s then
                            a3 = a2
                            a3 += 1
                            a2 <<= 16
                            a3 <<= 16
                            a3 |= w_s
                            a4 = t1
                            a4 <<= 8
                            a4 -= t1
                            a4 += 4
                            a4 >>= 3
                            a0 = dst_s
                            a1 = str_s
                            invoke _bd_max_rect
                        end
                    end
                elseif t0 == 21 then
                    // U+2595 ▕ Right 1/8 block
                    t1 = w_s
                    a4 = t1
                    a4 >>= 3
                    t1 &= 7
                    a2 = w_s
                    a2 -= a4
                    mem64[stack + frame.tmp0] = a2
                    mem64[stack + frame.tmp1] = t1
                    if a4 ~= 0 then
                        a0 = dst_s
                        a1 = str_s
                        a3 = h_s
                        a3 <<= 16
                        a3 |= w_s
                        a4 = 255
                        invoke _bd_max_rect
                    end
                    t1 = mem64[stack + frame.tmp1]
                    if t1 ~= 0 then
                        a2 = mem64[stack + frame.tmp0]
                        if a2 >u 0 then
                            a2 -= 1
                            a3 = a2
                            a3 += 1
                            t0 = h_s
                            t0 <<= 16
                            a3 |= t0
                            a4 = t1
                            a4 <<= 8
                            a4 -= t1
                            a4 += 4
                            a4 >>= 3
                            a0 = dst_s
                            a1 = str_s
                            invoke _bd_max_rect
                        end
                    end
                else
                    // U+2596..U+259F Quadrant blocks (10 entries, 4-bit mask: TL=1, TR=2, BL=4, BR=8)
                    t0 -= 22
                    addr.near @t1, _bd_quad_table
                    work_s = mem8[t1 + t0]
                    // TL (bit 0): [0, cx) x [0, cy)
                    t0 = work_s
                    t0 &= 1
                    if t0 ~= 0 then
                        a0 = dst_s
                        a1 = str_s
                        a2 = 0
                        a3 = mem64[stack + frame.cy]
                        a3 <<= 16
                        t1 = mem64[stack + frame.cx]
                        a3 |= t1
                        a4 = 255
                        invoke _bd_max_rect
                    end
                    // TR (bit 1): [cx, w) x [0, cy)
                    t0 = work_s
                    t0 &= 2
                    if t0 ~= 0 then
                        a0 = dst_s
                        a1 = str_s
                        a2 = mem64[stack + frame.cx]
                        a3 = mem64[stack + frame.cy]
                        a3 <<= 16
                        a3 |= w_s
                        a4 = 255
                        invoke _bd_max_rect
                    end
                    // BL (bit 2): [0, cx) x [cy, h)
                    t0 = work_s
                    t0 &= 4
                    if t0 ~= 0 then
                        a0 = dst_s
                        a1 = str_s
                        a2 = mem64[stack + frame.cy]
                        a2 <<= 16
                        a3 = h_s
                        a3 <<= 16
                        t1 = mem64[stack + frame.cx]
                        a3 |= t1
                        a4 = 255
                        invoke _bd_max_rect
                    end
                    // BR (bit 3): [cx, w) x [cy, h)
                    t0 = work_s
                    t0 &= 8
                    if t0 ~= 0 then
                        a0 = dst_s
                        a1 = str_s
                        a2 = mem64[stack + frame.cy]
                        a2 <<= 16
                        t1 = mem64[stack + frame.cx]
                        a2 |= t1
                        a3 = h_s
                        a3 <<= 16
                        a3 |= w_s
                        a4 = 255
                        invoke _bd_max_rect
                    end
                end

                else
                    movi @t0, 0x28ff
                    if cp_s <=u t0 then
                        // ---------------- BRAILLE PATTERNS (U+2800..U+28FF) ----------------
                // Exact Unicode 2x4 bit layout:
                //   Left col  (c=0): rows 0,1,2,3 -> bits 0,1,2,6 (masks 0x01, 0x02, 0x04, 0x40)
                //   Right col (c=1): rows 0,1,2,3 -> bits 3,4,5,7 (masks 0x08, 0x10, 0x20, 0x80)
                work_s = cp_s
                work_s &= 0xff
                if work_s ~= 0 then
                    addr.near @t0, _bd_braille_masks
                    mem64[stack + frame.tmp0] = t0
                    t1 = 0                  // dot idx 0..7 (row = idx & 3, col = idx >> 2)
                    mem64[stack + frame.tmp1] = t1
                    while t1 <u 8 do
                        a0 = mem64[stack + frame.tmp0]
                        a1 = mem8[a0 + t1]
                        a1 &= work_s
                        if a1 ~= 0 then
                            // col = t1 >> 2 (0 or 1), row = t1 & 3 (0..3)
                            a2 = t1
                            a2 >>= 2        // col
                            a3 = t1
                            a3 &= 3         // row

                            // Sub-box X: [col * w / 2, (col + 1) * w / 2)
                            if a2 == 0 then
                                t0 = 0
                                a4 = w_s
                                a4 >>= 1
                            else
                                t0 = w_s
                                t0 >>= 1
                                a4 = w_s
                            end
                            // Inset dot slightly when cell is wide enough so adjacent dots separate
                            a0 = a4
                            a0 -= t0
                            if a0 >=u 4 then
                                t0 += 1
                                a4 -= 1
                            end
                            if a4 <=u t0 then
                                a4 = t0
                                a4 += 1
                            end
                            mem64[stack + frame.px] = t0        // x0
                            mem64[stack + frame.tmp2] = a4      // x1

                            // Sub-box Y: [(row * h) >> 2, ((row + 1) * h) >> 2)
                            t0 = a3
                            t0 *= h_s
                            t0 >>= 2
                            a4 = a3
                            a4 += 1
                            a4 *= h_s
                            a4 >>= 2
                            a0 = a4
                            a0 -= t0
                            if a0 >=u 4 then
                                t0 += 1
                                a4 -= 1
                            end
                            if a4 <=u t0 then
                                a4 = t0
                                a4 += 1
                            end

                            // Pack xy0 = (y0 << 16) | x0, xy1 = (y1 << 16) | x1
                            a2 = t0
                            a2 <<= 16
                            t0 = mem64[stack + frame.px]
                            a2 |= t0
                            a3 = a4
                            a3 <<= 16
                            t0 = mem64[stack + frame.tmp2]
                            a3 |= t0
                            a0 = dst_s
                            a1 = str_s
                            a4 = 255
                            invoke _bd_max_rect
                        end
                        t1 = mem64[stack + frame.tmp1]
                        t1 += 1
                        mem64[stack + frame.tmp1] = t1
                    end
                end

            else
                // ---------------- POWERLINE (U+E0B0..U+E0B3) ----------------
                // E0B0: filled right triangle (base at x=0, tip at x=w, y=h/2)
                // E0B1: right chevron outline (thickness tl)
                // E0B2: filled left triangle (mirror of E0B0: base at x=w, tip at x=0)
                // E0B3: left chevron outline (mirror of E0B1)
                work_s = cp_s
                movi @t0, 0xe0b0
                work_s -= t0                // 0..3

                // 4x vertical supersampling per pixel row (py in 0..h_s-1)
                a1 = 0                      // py
                while a1 <u h_s do
                    a2 = 0                  // px
                    while a2 <u w_s do
                        // Compute coverage over 4 sub-scanlines s = 0..3:
                        //   At sub-row sy8 = 8*py + 2*s + 1 (range 0..8*h_s):
                        //   dist_from_mid = |sy8 - 4*h_s| (0 at vertical center, 4*h_s at top/bottom)
                        //   edge_x_num = w_s * (4*h_s - dist_from_mid)  (edge_x = edge_x_num / (4*h_s))
                        //   Sample pixel x at 4 sub-columns sx8 = 8*px + 2*c + 1 (or horizontal 4x4 SSAA -> 16 samples!)
                        a3 = 0              // total hits out of 16
                        t0 = 0              // sy = 0..3
                        mem64[stack + frame.tmp0] = t0
                        while t0 <u 4 do
                            // sy8 = 8*py + 2*sy + 1
                            a4 = a1
                            a4 <<= 3
                            t1 = t0
                            t1 <<= 1
                            a4 += t1
                            a4 += 1
                            t1 = h_s
                            t1 <<= 2        // 4*h_s
                            if a4 >=u t1 then
                                a4 -= t1
                            else
                                t1 -= a4
                                a4 = t1
                            end
                            t1 = h_s
                            t1 <<= 2
                            t1 -= a4        // (4*h_s - |sy8 - 4*h_s|) in [0..4*h_s]
                            // rhs_outer = 8 * w_s * t1  (compare against 8 * px_sub * 4*h_s)
                            a4 = w_s
                            a4 <<= 3
                            a4 *= t1
                            mem64[stack + frame.tmp1] = a4  // outer edge scaled by (8 * 4*h_s)

                            // Inner edge for chevron outlines (shifted left by tl pixels)
                            t1 = mem64[stack + frame.tl]
                            t1 *= h_s
                            t1 <<= 5        // tl * 32 * h_s = tl * 8 * 4 * h_s
                            if a4 >u t1 then
                                a4 -= t1
                            else
                                a4 = 0
                            end
                            mem64[stack + frame.tmp2] = a4  // inner edge

                            // 4 horizontal sub-samples sx = 0..3
                            t0 = 0
                            while t0 <u 4 do
                                // For E0B0/E0B1: mx = 8*px + 2*sx + 1; for E0B2/E0B3: mirrored 8*w - mx
                                a4 = a2
                                a4 <<= 3
                                t1 = t0
                                t1 <<= 1
                                a4 += t1
                                a4 += 1
                                if work_s >=u 2 then
                                    t1 = w_s
                                    t1 <<= 3
                                    t1 -= a4
                                    a4 = t1
                                end
                                // Scale mx by 4*h_s
                                t1 = h_s
                                t1 <<= 2
                                a4 *= t1

                                t1 = mem64[stack + frame.tmp1]
                                if a4 <=u t1 then
                                    t1 = work_s
                                    t1 &= 1
                                    if t1 == 0 then
                                        // Filled triangle (E0B0 / E0B2)
                                        a3 += 1
                                    else
                                        // Chevron outline (E0B1 / E0B3): inside outer AND >= inner
                                        t1 = mem64[stack + frame.tmp2]
                                        if a4 >=u t1 then
                                            a3 += 1
                                        end
                                    end
                                end
                                t0 += 1
                            end

                            t0 = mem64[stack + frame.tmp0]
                            t0 += 1
                            mem64[stack + frame.tmp0] = t0
                        end

                        if a3 ~= 0 then
                            // Quantize 0..16 -> 0..255 via (a3 * 255 + 8) >> 4
                            t0 = a3
                            t0 <<= 8
                            t0 -= a3
                            t0 += 8
                            t0 >>= 4
                            t1 = a1
                            t1 *= str_s
                            t1 += a2
                            mem8[dst_s + t1] = t0
                        end
                        a2 += 1
                    end
                        a1 += 1
                    end
                    end
                end
            end

            res = 1
        end
        ret
    end

// ---- Lookup Tables (placed at end of region text; 0 bytes on import) ----

// 128-entry U+2500..U+257F Box Drawing table (u16: N(2)|E(2)|S(2)|W(2)|kind(4))
align 2
_bd_box_table:
    word 0x0044, 0x0088, 0x0011, 0x0022, 0x0244, 0x0288, 0x0211, 0x0222
    word 0x0344, 0x0388, 0x0311, 0x0322, 0x0014, 0x0018, 0x0024, 0x0028
    word 0x0050, 0x0090, 0x0060, 0x00a0, 0x0005, 0x0009, 0x0006, 0x000a
    word 0x0041, 0x0081, 0x0042, 0x0082, 0x0015, 0x0019, 0x0016, 0x0025
    word 0x0026, 0x001a, 0x0029, 0x002a, 0x0051, 0x0091, 0x0052, 0x0061
    word 0x0062, 0x0092, 0x00a1, 0x00a2, 0x0054, 0x0094, 0x0058, 0x0098
    word 0x0064, 0x00a4, 0x0068, 0x00a8, 0x0045, 0x0085, 0x0049, 0x0089
    word 0x0046, 0x0086, 0x004a, 0x008a, 0x0055, 0x0095, 0x0059, 0x0099
    word 0x0056, 0x0065, 0x0066, 0x0096, 0x005a, 0x00a5, 0x0069, 0x009a
    word 0x00a9, 0x00a6, 0x006a, 0x00aa, 0x0144, 0x0188, 0x0111, 0x0122
    word 0x00cc, 0x0033, 0x001c, 0x0034, 0x003c, 0x00d0, 0x0070, 0x00f0
    word 0x000d, 0x0007, 0x000f, 0x00c1, 0x0043, 0x00c3, 0x001d, 0x0037
    word 0x003f, 0x00d1, 0x0073, 0x00f3, 0x00dc, 0x0074, 0x00fc, 0x00cd
    word 0x0047, 0x00cf, 0x00dd, 0x0077, 0x00ff, 0x0414, 0x0550, 0x0641
    word 0x0705, 0x0800, 0x0900, 0x0a00, 0x0040, 0x0001, 0x0004, 0x0010
    word 0x0080, 0x0002, 0x0008, 0x0020, 0x0048, 0x0021, 0x0084, 0x0012

// 10-entry U+2596..U+259F Quadrant bitmask table (TL=1, TR=2, BL=4, BR=8)
// 2596=▖(4), 2597=▗(8), 2598=▘(1), 2599=▙(13), 259A=▚(9), 259B=▛(7), 259C=▜(11), 259D=▝(2), 259E=▞(6), 259F=▟(14)
_bd_quad_table:
    byte 4, 8, 1, 13, 9, 7, 11, 2, 6, 14

// 8-entry Braille dot bitmasks indexed by (col*4 + row): col0=(0,1,2,6), col1=(3,4,5,7)
_bd_braille_masks:
    byte 0x01, 0x02, 0x04, 0x40, 0x08, 0x10, 0x20, 0x80
align 4

end
