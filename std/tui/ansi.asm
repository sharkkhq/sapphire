// std/tui/ansi.asm — Layer 1: Pure-assembly dual-arch ANSI/VT100 escape formatter
// Dependencies: none (genuinely freestanding; 0 bytes emitted on import)
// Regions: text

if_arch x86
    bits 64
end

// ---- Error Constants (matching -EINVAL / -ENOSPC) ----
EINVAL = -22
ENOSPC = -28

// ---- Public Contracts ----

// hydro: function cursor_to(dst: *u8, cap: usize, row: u32, col: u32): isize
contract cursor_to
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function clear_screen(dst: *u8, cap: usize): isize
contract clear_screen
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function clear_line(dst: *u8, cap: usize): isize
contract clear_line
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function reset_style(dst: *u8, cap: usize): isize
contract reset_style
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function hide_cursor(dst: *u8, cap: usize): isize
contract hide_cursor
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function show_cursor(dst: *u8, cap: usize): isize
contract show_cursor
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function fg_rgb(dst: *u8, cap: usize, r: u32, g: u32, b: u32): isize
contract fg_rgb
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function bg_rgb(dst: *u8, cap: usize, r: u32, g: u32, b: u32): isize
contract bg_rgb
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// Internal shared RGB formatter (arg5 = '3' for fg, '4' for bg)
contract _ansi_rgb_common
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

region text
    align 4

    // cursor_to(dst, cap, row, col) -> bytes written (ESC[<row>;<col>H) or EINVAL/ENOSPC
    cursor_to:
        do
            let dst @ abi.arg0, cap @ abi.arg1, row @ abi.arg2, col @ abi.arg3
            let rlen @ abi.arg4, clen @ abi.arg5
            let t0 @ abi.t0, t1 @ abi.t1
            let result @ abi.ret0

            if dst == 0 then
                result = EINVAL
                ret
            end

            row:32 = row:32
            col:32 = col:32
            t0 = 9999
            if row == 0 then
                result = EINVAL
                ret
            end
            if row >u t0 then
                result = EINVAL
                ret
            end
            if col == 0 then
                result = EINVAL
                ret
            end
            if col >u t0 then
                result = EINVAL
                ret
            end

            // Compute exact digit counts for row and col (each 1..4)
            rlen = 1
            if row >=u 10 then
                rlen += 1
            end
            if row >=u 100 then
                rlen += 1
            end
            if row >=u 1000 then
                rlen += 1
            end

            clen = 1
            if col >=u 10 then
                clen += 1
            end
            if col >=u 100 then
                clen += 1
            end
            if col >=u 1000 then
                clen += 1
            end

            // Total bytes = 4 ("ESC[", ";", "H") + rlen + clen
            t0 = rlen
            t0 += clen
            t0 += 4
            if cap <u t0 then
                result = ENOSPC
                ret
            end
            // Save total length in cap (arg1)
            cap = t0

            // Write "ESC["
            t0 = 27
            mem8[dst] = t0
            t0 = 91
            mem8[dst + 1] = t0
            dst += 2

            // Format row (1..9999) backwards into [dst, dst + rlen)
            // Exact /10 via (v * 52429) >> 19 for v <= 81919
            t0 = dst
            t0 += rlen
            repeat
                t0 -= 1
                t1 = 52429
                t1 *= row
                t1 >>= 19
                clen = t1
                clen <<= 2
                clen += t1
                clen <<= 1
                row -= clen
                row += 48
                mem8[t0] = row
                row = t1
            until t0 == dst
            dst += rlen

            // Write ";"
            t0 = 59
            mem8[dst] = t0
            dst += 1

            // Recover col digit count: clen = total_len - 4 - rlen
            clen = cap
            clen -= 4
            clen -= rlen

            // Format col (1..9999) backwards into [dst, dst + clen)
            t0 = dst
            t0 += clen
            repeat
                t0 -= 1
                t1 = 52429
                t1 *= col
                t1 >>= 19
                rlen = t1
                rlen <<= 2
                rlen += t1
                rlen <<= 1
                col -= rlen
                col += 48
                mem8[t0] = col
                col = t1
            until t0 == dst
            dst += clen

            // Write "H"
            t0 = 72
            mem8[dst] = t0

            result = cap
            ret
        end

    // clear_screen(dst, cap) -> 7 (ESC[2JESC[H) or EINVAL/ENOSPC
    clear_screen:
        do
            let dst @ abi.arg0, cap @ abi.arg1
            let bval @ abi.t0
            let result @ abi.ret0

            if dst == 0 then
                result = EINVAL
                ret
            end
            if cap <u 7 then
                result = ENOSPC
                ret
            end

            bval = 27
            mem8[dst] = bval
            bval = 91
            mem8[dst + 1] = bval
            bval = 50
            mem8[dst + 2] = bval
            bval = 74
            mem8[dst + 3] = bval
            bval = 27
            mem8[dst + 4] = bval
            bval = 91
            mem8[dst + 5] = bval
            bval = 72
            mem8[dst + 6] = bval

            result = 7
            ret
        end

    // clear_line(dst, cap) -> 4 (ESC[2K) or EINVAL/ENOSPC
    clear_line:
        do
            let dst @ abi.arg0, cap @ abi.arg1
            let bval @ abi.t0
            let result @ abi.ret0

            if dst == 0 then
                result = EINVAL
                ret
            end
            if cap <u 4 then
                result = ENOSPC
                ret
            end

            bval = 27
            mem8[dst] = bval
            bval = 91
            mem8[dst + 1] = bval
            bval = 50
            mem8[dst + 2] = bval
            bval = 75
            mem8[dst + 3] = bval

            result = 4
            ret
        end

    // reset_style(dst, cap) -> 4 (ESC[0m) or EINVAL/ENOSPC
    reset_style:
        do
            let dst @ abi.arg0, cap @ abi.arg1
            let bval @ abi.t0
            let result @ abi.ret0

            if dst == 0 then
                result = EINVAL
                ret
            end
            if cap <u 4 then
                result = ENOSPC
                ret
            end

            bval = 27
            mem8[dst] = bval
            bval = 91
            mem8[dst + 1] = bval
            bval = 48
            mem8[dst + 2] = bval
            bval = 109
            mem8[dst + 3] = bval

            result = 4
            ret
        end

    // hide_cursor(dst, cap) -> 6 (ESC[?25l) or EINVAL/ENOSPC
    hide_cursor:
        do
            let dst @ abi.arg0, cap @ abi.arg1
            let bval @ abi.t0
            let result @ abi.ret0

            if dst == 0 then
                result = EINVAL
                ret
            end
            if cap <u 6 then
                result = ENOSPC
                ret
            end

            bval = 27
            mem8[dst] = bval
            bval = 91
            mem8[dst + 1] = bval
            bval = 63
            mem8[dst + 2] = bval
            bval = 50
            mem8[dst + 3] = bval
            bval = 53
            mem8[dst + 4] = bval
            bval = 108
            mem8[dst + 5] = bval

            result = 6
            ret
        end

    // show_cursor(dst, cap) -> 6 (ESC[?25h) or EINVAL/ENOSPC
    show_cursor:
        do
            let dst @ abi.arg0, cap @ abi.arg1
            let bval @ abi.t0
            let result @ abi.ret0

            if dst == 0 then
                result = EINVAL
                ret
            end
            if cap <u 6 then
                result = ENOSPC
                ret
            end

            bval = 27
            mem8[dst] = bval
            bval = 91
            mem8[dst + 1] = bval
            bval = 63
            mem8[dst + 2] = bval
            bval = 50
            mem8[dst + 3] = bval
            bval = 53
            mem8[dst + 4] = bval
            bval = 104
            mem8[dst + 5] = bval

            result = 6
            ret
        end

    // fg_rgb(dst, cap, r, g, b) -> bytes written (ESC[38;2;<r>;<g>;<b>m) or error
    fg_rgb:
        do
            let code @ abi.arg5
            code = 51
            tail_invoke _ansi_rgb_common
        end

    // bg_rgb(dst, cap, r, g, b) -> bytes written (ESC[48;2;<r>;<g>;<b>m) or error
    bg_rgb:
        do
            let code @ abi.arg5
            code = 52
            tail_invoke _ansi_rgb_common
        end

    // _ansi_rgb_common(dst, cap, r, g, b, code) — shared 24-bit SGR color formatter
    _ansi_rgb_common:
        do
            let dst @ abi.arg0, cap @ abi.arg1
            let r @ abi.arg2, g @ abi.arg3, b @ abi.arg4, code @ abi.arg5
            let t0 @ abi.t0, t1 @ abi.t1
            let result @ abi.ret0

            if dst == 0 then
                result = EINVAL
                ret
            end

            r:32 = r:32
            g:32 = g:32
            b:32 = b:32
            if r >u 255 then
                result = EINVAL
                ret
            end
            if g >u 255 then
                result = EINVAL
                ret
            end
            if b >u 255 then
                result = EINVAL
                ret
            end

            // Base length: "ESC[<code>8;2;" (7) + ";" + ";" + "m" (3) + 3 min digits = 13
            t0 = 13
            if r >=u 10 then
                t0 += 1
            end
            if r >=u 100 then
                t0 += 1
            end
            if g >=u 10 then
                t0 += 1
            end
            if g >=u 100 then
                t0 += 1
            end
            if b >=u 10 then
                t0 += 1
            end
            if b >=u 100 then
                t0 += 1
            end

            if cap <u t0 then
                result = ENOSPC
                ret
            end
            cap = t0

            // Write "ESC[<code>8;2;"
            t0 = 27
            mem8[dst] = t0
            t0 = 91
            mem8[dst + 1] = t0
            mem8[dst + 2] = code
            t0 = 56
            mem8[dst + 3] = t0
            t0 = 59
            mem8[dst + 4] = t0
            t0 = 50
            mem8[dst + 5] = t0
            t0 = 59
            mem8[dst + 6] = t0
            dst += 7

            // Format r (0..255)
            if r >=u 100 then
                if r >=u 200 then
                    r -= 200
                    t0 = 50
                else
                    r -= 100
                    t0 = 49
                end
                mem8[dst] = t0
                dst += 1
                t0 = r
                t1 = 52429
                t0 *= t1
                t0 >>= 19
                t1 = t0
                t1 <<= 2
                t1 += t0
                t1 <<= 1
                r -= t1
                t0 += 48
                mem8[dst] = t0
                dst += 1
            else
                if r >=u 10 then
                    t0 = r
                    t1 = 52429
                    t0 *= t1
                    t0 >>= 19
                    t1 = t0
                    t1 <<= 2
                    t1 += t0
                    t1 <<= 1
                    r -= t1
                    t0 += 48
                    mem8[dst] = t0
                    dst += 1
                end
            end
            r += 48
            mem8[dst] = r
            dst += 1

            t0 = 59
            mem8[dst] = t0
            dst += 1

            // Format g (0..255)
            if g >=u 100 then
                if g >=u 200 then
                    g -= 200
                    t0 = 50
                else
                    g -= 100
                    t0 = 49
                end
                mem8[dst] = t0
                dst += 1
                t0 = g
                t1 = 52429
                t0 *= t1
                t0 >>= 19
                t1 = t0
                t1 <<= 2
                t1 += t0
                t1 <<= 1
                g -= t1
                t0 += 48
                mem8[dst] = t0
                dst += 1
            else
                if g >=u 10 then
                    t0 = g
                    t1 = 52429
                    t0 *= t1
                    t0 >>= 19
                    t1 = t0
                    t1 <<= 2
                    t1 += t0
                    t1 <<= 1
                    g -= t1
                    t0 += 48
                    mem8[dst] = t0
                    dst += 1
                end
            end
            g += 48
            mem8[dst] = g
            dst += 1

            t0 = 59
            mem8[dst] = t0
            dst += 1

            // Format b (0..255)
            if b >=u 100 then
                if b >=u 200 then
                    b -= 200
                    t0 = 50
                else
                    b -= 100
                    t0 = 49
                end
                mem8[dst] = t0
                dst += 1
                t0 = b
                t1 = 52429
                t0 *= t1
                t0 >>= 19
                t1 = t0
                t1 <<= 2
                t1 += t0
                t1 <<= 1
                b -= t1
                t0 += 48
                mem8[dst] = t0
                dst += 1
            else
                if b >=u 10 then
                    t0 = b
                    t1 = 52429
                    t0 *= t1
                    t0 >>= 19
                    t1 = t0
                    t1 <<= 2
                    t1 += t0
                    t1 <<= 1
                    b -= t1
                    t0 += 48
                    mem8[dst] = t0
                    dst += 1
                end
            end
            b += 48
            mem8[dst] = b
            dst += 1

            // Write "m"
            t0 = 109
            mem8[dst] = t0

            result = cap
            ret
        end
end
