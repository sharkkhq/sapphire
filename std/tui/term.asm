// std/tui/term.asm — Layer 1: Pure-assembly dual-arch double-buffered TUI engine
// Dependencies: std/tui/ansi.asm ONLY (genuinely freestanding; 0 bytes emitted on import)
// Regions: text

import "std/tui/ansi.asm" as ansi

if_arch x86
    bits 64
end

// ---- Attribute & Error Constants ----
TERM_ATTR_FG_RGB = 1
TERM_ATTR_BG_RGB = 2
TERM_ATTR_BOLD   = 4

TERM_EINVAL      = -22
TERM_ENOSPC      = -28

// ---- Key Event Kinds ----
KEY_NONE  = 0
KEY_CHAR  = 1
KEY_UP    = 2
KEY_DOWN  = 3
KEY_LEFT  = 4
KEY_RIGHT = 5
KEY_HOME  = 6
KEY_END   = 7
KEY_PGUP  = 8
KEY_PGDN  = 9
KEY_DEL   = 10
KEY_ENTER = 11
KEY_ESC   = 12
KEY_BS    = 13
KEY_TAB   = 14
KEY_CTRL  = 15

// ---- Struct Definitions ----
struct TermCell, layout=c
    ch:     u32
    fg_rgb: u32
    bg_rgb: u32
    attrs:  u32
end
assert TermCell.SIZE   == 16
assert TermCell.ch     == 0
assert TermCell.fg_rgb == 4
assert TermCell.bg_rgb == 8
assert TermCell.attrs  == 12

struct TermGrid, layout=c
    front:       u64
    back:        u64
    width:       u32
    height:      u32
    full_redraw: u32
    _pad:        u32
end
assert TermGrid.SIZE        == 32
assert TermGrid.front       == 0
assert TermGrid.back        == 8
assert TermGrid.width       == 16
assert TermGrid.height      == 20
assert TermGrid.full_redraw == 24
assert TermGrid._pad        == 28

struct KeyEvent, layout=c
    kind:     u32
    code:     u32
    consumed: u32
    _pad:     u32
end
assert KeyEvent.SIZE     == 16
assert KeyEvent.kind     == 0
assert KeyEvent.code     == 4
assert KeyEvent.consumed == 8
assert KeyEvent._pad     == 12

// ---- Public Contracts ----

// hydro: function init(g: *TermGrid, front: *TermCell, back: *TermCell, w: u32, h: u32): bool
contract init
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function clear(g: *TermGrid, ch: u32, fg_rgb: u32, bg_rgb: u32, attrs: u32)
contract clear
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    clobbers  abi.arg0, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// C-ABI 7-arg routine: set_cell(g: *TermGrid, col: u32, row: u32, ch: u32, fg_rgb: u32, bg_rgb: u32, attrs: u32)
contract set_cell
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// C-ABI 8-arg routine: draw_string(g: *TermGrid, col: u32, row: u32, s: *const u8, len: usize, fg_rgb: u32, bg_rgb: u32, attrs: u32)
contract draw_string
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

// hydro: function render_diff(g: *TermGrid, out: *u8, cap: usize): isize
contract render_diff
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

// hydro: function parse_key(buf: *const u8, len: usize, ev: *KeyEvent): bool
contract parse_key
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function rgb_to_256(rgb: u32): u32
contract rgb_to_256
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

region text
    align 4

    // init(g: arg0, front: arg1, back: arg2, w: arg3, h: arg4) -> bool (1=ok, 0=err)
    init:
        do
            let g @ abi.arg0, front @ abi.arg1, back @ abi.arg2
            let w @ abi.arg3, h @ abi.arg4
            let count @ abi.arg5
            let t0 @ abi.t0, t1 @ abi.t1
            let res @ abi.ret0

            if g == 0 then
                res = 0
                ret
            end
            if front == 0 then
                res = 0
                ret
            end
            if back == 0 then
                res = 0
                ret
            end

            w:32 = w:32
            h:32 = h:32
            t0 = 9999
            if w == 0 then
                res = 0
                ret
            end
            if h == 0 then
                res = 0
                ret
            end
            if w >u t0 then
                res = 0
                ret
            end
            if h >u t0 then
                res = 0
                ret
            end

            mem64[g + TermGrid.front] = front
            mem64[g + TermGrid.back]  = back
            mem32[g + TermGrid.width] = w:32
            mem32[g + TermGrid.height] = h:32
            t0 = 1
            mem32[g + TermGrid.full_redraw] = t0:32
            t0 = 0
            mem32[g + TermGrid._pad] = t0:32

            // Clear both front and back to default space cell (ch=' ', fg=0, bg=0, attrs=0)
            count = w
            count *= h
            t0 = 32
            t1 = 0
            while count >u 0 do
                mem32[front + TermCell.ch]     = t0:32
                mem32[front + TermCell.fg_rgb] = t1:32
                mem32[front + TermCell.bg_rgb] = t1:32
                mem32[front + TermCell.attrs]  = t1:32

                mem32[back + TermCell.ch]      = t0:32
                mem32[back + TermCell.fg_rgb]  = t1:32
                mem32[back + TermCell.bg_rgb]  = t1:32
                mem32[back + TermCell.attrs]   = t1:32

                front += 16
                back += 16
                count -= 1
            end

            res = 1
            ret
        end

    // clear(g: arg0, ch: arg1, fg_rgb: arg2, bg_rgb: arg3, attrs: arg4)
    clear:
        do
            let g @ abi.arg0, glyph @ abi.arg1, fg @ abi.arg2, bg @ abi.arg3, attrs @ abi.arg4
            let ptr @ abi.arg5
            let count @ abi.t0, h @ abi.t1

            if g == 0 then
                ret
            end
            ptr = mem64[g + TermGrid.back]
            if ptr == 0 then
                ret
            end

            count:32 = mem32[g + TermGrid.width]
            h:32     = mem32[g + TermGrid.height]
            count *= h

            while count >u 0 do
                mem32[ptr + TermCell.ch]     = glyph:32
                mem32[ptr + TermCell.fg_rgb] = fg:32
                mem32[ptr + TermCell.bg_rgb] = bg:32
                mem32[ptr + TermCell.attrs]  = attrs:32
                ptr += 16
                count -= 1
            end
            ret
        end

    // set_cell(g: arg0, col: arg1, row: arg2, ch: arg3, fg_rgb: arg4, bg_rgb: arg5, attrs: arg6)
    set_cell:
        do
            let g @ abi.arg0, col @ abi.arg1, row @ abi.arg2
            let glyph @ abi.arg3, fg @ abi.arg4, bg @ abi.arg5
            let attrs @ abi.t0, tmp @ abi.t1

            // Load 7th ABI argument (attrs)
            if_arch aarch64
                mov @attrs:32, w6
            elseif_arch x86
                mov @attrs:32, dword [rsp + 8]
            end

            if g == 0 then
                ret
            end

            col:32 = col:32
            row:32 = row:32

            tmp:32 = mem32[g + TermGrid.width]
            if col >=u tmp then
                ret
            end
            tmp:32 = mem32[g + TermGrid.height]
            if row >=u tmp then
                ret
            end

            tmp:32 = mem32[g + TermGrid.width]
            row *= tmp
            row += col
            row <<= 4

            tmp = mem64[g + TermGrid.back]
            if tmp == 0 then
                ret
            end
            tmp += row

            mem32[tmp + TermCell.ch]     = glyph:32
            mem32[tmp + TermCell.fg_rgb] = fg:32
            mem32[tmp + TermCell.bg_rgb] = bg:32
            mem32[tmp + TermCell.attrs]  = attrs:32
            ret
        end

    // draw_string(g: arg0, col: arg1, row: arg2, s: arg3, len: arg4, fg_rgb: arg5, bg_rgb: arg6, attrs: arg7)
    draw_string:
        do
            let g @ abi.arg0, col @ abi.arg1, row @ abi.arg2
            let s @ abi.arg3, len @ abi.arg4, fg @ abi.arg5
            let t0 @ abi.t0, t1 @ abi.t1
            let bg @ abi.s0, attrs @ abi.s1, ptr @ abi.s2

            // Load 7th (bg_rgb) and 8th (attrs) ABI arguments BEFORE frame modifies rsp
            if_arch aarch64
                mov @t0:32, w6
                mov @t1:32, w7
            elseif_arch x86
                mov @t0:32, dword [rsp + 8]
                mov @t1:32, dword [rsp + 16]
            end

            if g == 0 then
                ret
            end
            if s == 0 then
                ret
            end
            if len == 0 then
                ret
            end

            frame save abi.s0, abi.s1, abi.s2
                bg:32 = t0:32
                attrs:32 = t1:32
                col:32 = col:32
                row:32 = row:32
                fg:32 = fg:32

                t0:32 = mem32[g + TermGrid.width]
                t1:32 = mem32[g + TermGrid.height]
                if row <u t1 then
                    if col <u t0 then
                        ptr = mem64[g + TermGrid.back]
                        if ptr ~= 0 then
                            // Clip len to width - col
                            t1 = t0
                            t1 -= col
                            if len >u t1 then
                                len = t1
                            end

                            // ptr = back + (row * width + col) * 16
                            row *= t0
                            row += col
                            row <<= 4
                            ptr += row

                            while len >u 0 do
                                t0 = mem8[s]
                                mem32[ptr + TermCell.ch]     = t0:32
                                mem32[ptr + TermCell.fg_rgb] = fg:32
                                mem32[ptr + TermCell.bg_rgb] = bg:32
                                mem32[ptr + TermCell.attrs]  = attrs:32
                                s += 1
                                ptr += 16
                                len -= 1
                            end
                        end
                    end
                end
            end
            ret
        end

    // render_diff(g: arg0, out: arg1, cap: arg2) -> bytes written or TERM_EINVAL / TERM_ENOSPC
    render_diff:
        do
            let g_in @ abi.arg0, out_in @ abi.arg1, cap_in @ abi.arg2
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
            let r0 @ abi.ret0
            let out_ptr @ abi.s0, rem_cap @ abi.s1
            let front_c @ abi.s2, back_c @ abi.s3
            let row @ abi.s4, col @ abi.s5
            let t0 @ abi.t0, t1 @ abi.t1

            if g_in == 0 then
                r0 = TERM_EINVAL
                ret
            end
            if out_in == 0 then
                r0 = TERM_EINVAL
                ret
            end

            frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(g_ptr: u64, out_start: u64, width: u64, height: u64, full_flag: u64, last_row: u64, last_col: u64, prev_valid: u64, prev_fg: u64, prev_bg: u64, prev_attrs: u64, err_code: u64), align 16
                mem64[stack + frame.g_ptr]     = g_in
                mem64[stack + frame.out_start] = out_in
                out_ptr = out_in
                rem_cap = cap_in

                front_c = mem64[g_in + TermGrid.front]
                back_c  = mem64[g_in + TermGrid.back]
                t0:32   = mem32[g_in + TermGrid.width]
                t1:32   = mem32[g_in + TermGrid.height]
                mem64[stack + frame.width]  = t0
                mem64[stack + frame.height] = t1
                a3:32   = mem32[g_in + TermGrid.full_redraw]
                mem64[stack + frame.full_flag] = a3

                a4 = 0
                mem64[stack + frame.prev_valid] = a4
                mem64[stack + frame.prev_fg]    = a4
                mem64[stack + frame.prev_bg]    = a4
                mem64[stack + frame.prev_attrs] = a4
                mem64[stack + frame.err_code]   = a4
                a4 = -1
                mem64[stack + frame.last_row]   = a4
                mem64[stack + frame.last_col]   = a4

                if front_c == 0 then
                    t0 = TERM_EINVAL
                    mem64[stack + frame.err_code] = t0
                elseif back_c == 0 then
                    t0 = TERM_EINVAL
                    mem64[stack + frame.err_code] = t0
                elseif t0 == 0 then
                    t0 = TERM_EINVAL
                    mem64[stack + frame.err_code] = t0
                elseif t1 == 0 then
                    t0 = TERM_EINVAL
                    mem64[stack + frame.err_code] = t0
                else
                    row = 0
                    t1 = mem64[stack + frame.height]
                    while row <u t1 do
                        col = 0
                        t0 = mem64[stack + frame.width]
                        while col <u t0 do
                            // 1. Check if cell is dirty
                            a3 = mem64[stack + frame.full_flag]
                            if a3 == 0 then
                                a4 = mem64[back_c]
                                a5 = mem64[front_c]
                                if a4 ~= a5 then
                                    a3 = 1
                                else
                                    a4 = mem64[back_c + 8]
                                    a5 = mem64[front_c + 8]
                                    if a4 ~= a5 then
                                        a3 = 1
                                    end
                                end
                            end

                            if a3 ~= 0 then
                                // 2. Cursor positioning (skip if contiguous with previous emitted cell)
                                a4 = mem64[stack + frame.last_row]
                                a5 = mem64[stack + frame.last_col]
                                t0 = 0
                                if row ~= a4 then
                                    t0 = 1
                                elseif col ~= a5 then
                                    t0 = 1
                                end
                                if t0 ~= 0 then
                                    a0 = out_ptr
                                    a1 = rem_cap
                                    a2 = row
                                    a2 += 1
                                    a3 = col
                                    a3 += 1
                                    invoke ansi.cursor_to
                                    if r0 <s 0 then
                                        mem64[stack + frame.err_code] = r0
                                        break
                                    end
                                    out_ptr += r0
                                    rem_cap -= r0
                                    mem64[stack + frame.last_row] = row
                                    mem64[stack + frame.last_col] = col
                                end

                                // 3. Style diffing (bold / fg_rgb / bg_rgb)
                                a3:32 = mem32[back_c + TermCell.attrs]
                                a4:32 = mem32[back_c + TermCell.fg_rgb]
                                a5:32 = mem32[back_c + TermCell.bg_rgb]

                                t0 = mem64[stack + frame.prev_valid]
                                // a0 = need_sgr, a1 = need_reset
                                a0 = 0
                                a1 = 0
                                if t0 == 0 then
                                    if a3 ~= 0 then
                                        a0 = 1
                                    end
                                    t1 = 1
                                    mem64[stack + frame.prev_valid] = t1
                                    mem64[stack + frame.prev_attrs] = a3
                                    mem64[stack + frame.prev_fg]    = a4
                                    mem64[stack + frame.prev_bg]    = a5
                                else
                                    t1 = mem64[stack + frame.prev_attrs]
                                    if a3 ~= t1 then
                                        a0 = 1
                                        a1 = 1
                                    else
                                        t1 = a3
                                        t1 &= TERM_ATTR_FG_RGB
                                        if t1 ~= 0 then
                                            t1 = mem64[stack + frame.prev_fg]
                                            if a4 ~= t1 then
                                                a0 = 1
                                                a1 = 1
                                            end
                                        end
                                        t1 = a3
                                        t1 &= TERM_ATTR_BG_RGB
                                        if t1 ~= 0 then
                                            t1 = mem64[stack + frame.prev_bg]
                                            if a5 ~= t1 then
                                                a0 = 1
                                                a1 = 1
                                            end
                                        end
                                    end
                                    if a0 ~= 0 then
                                        mem64[stack + frame.prev_attrs] = a3
                                        mem64[stack + frame.prev_fg]    = a4
                                        mem64[stack + frame.prev_bg]    = a5
                                    end
                                end

                                if a1 ~= 0 then
                                    // Emit SGR reset first
                                    a0 = out_ptr
                                    a1 = rem_cap
                                    invoke ansi.reset_style
                                    if r0 <s 0 then
                                        mem64[stack + frame.err_code] = r0
                                        break
                                    end
                                    out_ptr += r0
                                    rem_cap -= r0
                                    a0 = 1
                                end

                                if a0 ~= 0 then
                                    // Bold: ESC[1m
                                    t0:32 = mem32[back_c + TermCell.attrs]
                                    t1 = t0
                                    t1 &= TERM_ATTR_BOLD
                                    if t1 ~= 0 then
                                        if rem_cap <u 4 then
                                            t0 = TERM_ENOSPC
                                            mem64[stack + frame.err_code] = t0
                                            break
                                        end
                                        t1 = 27
                                        mem8[out_ptr]     = t1
                                        t1 = 91
                                        mem8[out_ptr + 1] = t1
                                        t1 = 49
                                        mem8[out_ptr + 2] = t1
                                        t1 = 109
                                        mem8[out_ptr + 3] = t1
                                        out_ptr += 4
                                        rem_cap -= 4
                                    end

                                    // Foreground 24-bit RGB
                                    t0:32 = mem32[back_c + TermCell.attrs]
                                    t1 = t0
                                    t1 &= TERM_ATTR_FG_RGB
                                    if t1 ~= 0 then
                                        t0:32 = mem32[back_c + TermCell.fg_rgb]
                                        a0 = out_ptr
                                        a1 = rem_cap
                                        a2 = t0
                                        a2 >>= 16
                                        a2 &= 255
                                        a3 = t0
                                        a3 >>= 8
                                        a3 &= 255
                                        a4 = t0
                                        a4 &= 255
                                        invoke ansi.fg_rgb
                                        if r0 <s 0 then
                                            mem64[stack + frame.err_code] = r0
                                            break
                                        end
                                        out_ptr += r0
                                        rem_cap -= r0
                                    end

                                    // Background 24-bit RGB
                                    t0:32 = mem32[back_c + TermCell.attrs]
                                    t1 = t0
                                    t1 &= TERM_ATTR_BG_RGB
                                    if t1 ~= 0 then
                                        t0:32 = mem32[back_c + TermCell.bg_rgb]
                                        a0 = out_ptr
                                        a1 = rem_cap
                                        a2 = t0
                                        a2 >>= 16
                                        a2 &= 255
                                        a3 = t0
                                        a3 >>= 8
                                        a3 &= 255
                                        a4 = t0
                                        a4 &= 255
                                        invoke ansi.bg_rgb
                                        if r0 <s 0 then
                                            mem64[stack + frame.err_code] = r0
                                            break
                                        end
                                        out_ptr += r0
                                        rem_cap -= r0
                                    end
                                end

                                // 4. Emit ASCII glyph byte
                                if rem_cap <u 1 then
                                    t0 = TERM_ENOSPC
                                    mem64[stack + frame.err_code] = t0
                                    break
                                end
                                t0:32 = mem32[back_c + TermCell.ch]
                                if t0 <u 32 then
                                    t0 = 32
                                elseif t0 >u 126 then
                                    t0 = 32
                                end
                                mem8[out_ptr] = t0
                                out_ptr += 1
                                rem_cap -= 1

                                // 5. Advance cursor col and commit cell to front buffer
                                t0 = mem64[stack + frame.last_col]
                                t0 += 1
                                mem64[stack + frame.last_col] = t0

                                t0 = mem64[back_c]
                                mem64[front_c] = t0
                                t0 = mem64[back_c + 8]
                                mem64[front_c + 8] = t0
                            end

                            front_c += 16
                            back_c += 16
                            col += 1
                            t0 = mem64[stack + frame.width]
                        end

                        t0 = mem64[stack + frame.err_code]
                        if t0 <s 0 then
                            break
                        end
                        row += 1
                        t1 = mem64[stack + frame.height]
                    end

                    // If we ended with active SGR attributes, emit trailing reset
                    t0 = mem64[stack + frame.err_code]
                    if t0 >=s 0 then
                        t0 = mem64[stack + frame.prev_valid]
                        if t0 ~= 0 then
                            t0 = mem64[stack + frame.prev_attrs]
                            if t0 ~= 0 then
                                a0 = out_ptr
                                a1 = rem_cap
                                invoke ansi.reset_style
                                if r0 <s 0 then
                                    mem64[stack + frame.err_code] = r0
                                else
                                    out_ptr += r0
                                    rem_cap -= r0
                                end
                            end
                        end
                    end
                end

                t0 = mem64[stack + frame.err_code]
                if t0 <s 0 then
                    r0 = t0
                else
                    // Clear full_redraw flag
                    t0 = mem64[stack + frame.g_ptr]
                    t1 = 0
                    mem32[t0 + TermGrid.full_redraw] = t1:32

                    // Return bytes written = out_ptr - out_start
                    t0 = mem64[stack + frame.out_start]
                    out_ptr -= t0
                    r0 = out_ptr
                end
            end
            ret
        end

    // parse_key(buf: arg0, len: arg1, ev: arg2) -> bool (1=event parsed, 0=none)
    parse_key:
        do
            let buf @ abi.arg0, len @ abi.arg1, ev @ abi.arg2
            let byte0 @ abi.arg3, byte1 @ abi.arg4, byte2 @ abi.arg5
            let t0 @ abi.t0, t1 @ abi.t1
            let res @ abi.ret0

            if ev == 0 then
                res = 0
                ret
            end

            t0 = 0
            mem32[ev + KeyEvent.kind]     = t0:32
            mem32[ev + KeyEvent.code]     = t0:32
            mem32[ev + KeyEvent.consumed] = t0:32
            mem32[ev + KeyEvent._pad]     = t0:32

            if buf == 0 then
                res = 0
                ret
            end
            if len == 0 then
                res = 0
                ret
            end

            byte0 = mem8[buf]

            match byte0
            when 27 then
                // ESC sequences and bare ESC
                if len >=u 3 then
                    byte1 = mem8[buf + 1]
                    if byte1 == 91 then
                        byte2 = mem8[buf + 2]
                        t0 = KEY_NONE
                        t1 = 3
                        match byte2
                        when 65 then
                            t0 = KEY_UP
                        when 66 then
                            t0 = KEY_DOWN
                        when 67 then
                            t0 = KEY_RIGHT
                        when 68 then
                            t0 = KEY_LEFT
                        when 72 then
                            t0 = KEY_HOME
                        when 70 then
                            t0 = KEY_END
                        else
                            if len >=u 4 then
                                byte1 = mem8[buf + 3]
                                if byte1 == 126 then
                                    t1 = 4
                                    match byte2
                                    when 51 then
                                        t0 = KEY_DEL
                                    when 53 then
                                        t0 = KEY_PGUP
                                    when 54 then
                                        t0 = KEY_PGDN
                                    when 49, 55 then
                                        t0 = KEY_HOME
                                    when 52, 56 then
                                        t0 = KEY_END
                                    end
                                end
                            end
                        end
                        if t0 ~= KEY_NONE then
                            mem32[ev + KeyEvent.kind]     = t0:32
                            t0 = 0
                            mem32[ev + KeyEvent.code]     = t0:32
                            mem32[ev + KeyEvent.consumed] = t1:32
                            res = 1
                            ret
                        end
                    end
                end
                // Bare ESC
                t0 = KEY_ESC
                mem32[ev + KeyEvent.kind] = t0:32
                t0 = 27
                mem32[ev + KeyEvent.code] = t0:32
                t0 = 1
                mem32[ev + KeyEvent.consumed] = t0:32
                res = 1
                ret
            when 13, 10 then
                // Enter (\r or \n)
                t0 = KEY_ENTER
                mem32[ev + KeyEvent.kind] = t0:32
                mem32[ev + KeyEvent.code] = byte0:32
                t0 = 1
                mem32[ev + KeyEvent.consumed] = t0:32
                res = 1
                ret
            when 9 then
                // Tab (\t)
                t0 = KEY_TAB
                mem32[ev + KeyEvent.kind] = t0:32
                mem32[ev + KeyEvent.code] = byte0:32
                t0 = 1
                mem32[ev + KeyEvent.consumed] = t0:32
                res = 1
                ret
            when 127, 8 then
                // Backspace (0x7f or 0x08)
                t0 = KEY_BS
                mem32[ev + KeyEvent.kind] = t0:32
                mem32[ev + KeyEvent.code] = byte0:32
                t0 = 1
                mem32[ev + KeyEvent.consumed] = t0:32
                res = 1
                ret
            end

            // Ctrl-A .. Ctrl-Z (0x01 .. 0x1a)
            if byte0 >=u 1 then
                if byte0 <=u 26 then
                    t0 = KEY_CTRL
                    mem32[ev + KeyEvent.kind] = t0:32
                    byte0 += 96
                    mem32[ev + KeyEvent.code] = byte0:32
                    t0 = 1
                    mem32[ev + KeyEvent.consumed] = t0:32
                    res = 1
                    ret
                end
            end

            // Printable ASCII (0x20 .. 0x7e)
            if byte0 >=u 32 then
                if byte0 <=u 126 then
                    t0 = KEY_CHAR
                    mem32[ev + KeyEvent.kind] = t0:32
                    mem32[ev + KeyEvent.code] = byte0:32
                    t0 = 1
                    mem32[ev + KeyEvent.consumed] = t0:32
                    res = 1
                    ret
                end
            end

            // Unrecognized byte
            res = 0
            ret
        end

    // rgb_to_256(rgb: arg0) -> xterm-256 color index (16..255)
    rgb_to_256:
        do
            let rgb @ abi.arg0, r @ abi.arg1, g @ abi.arg2, b @ abi.arg3
            let t0 @ abi.t0, t1 @ abi.t1
            let res @ abi.ret0

            r = rgb
            r >>= 16
            r &= 0xFF
            g = rgb
            g >>= 8
            g &= 0xFF
            b = rgb
            b &= 0xFF

            // Grayscale ramp when r == g && g == b
            if r == g then
                if g == b then
                    if r <u 8 then
                        res = 16
                        ret
                    end
                    if r >u 248 then
                        res = 231
                        ret
                    end
                    // 232 + ((r - 8) * 24) / 247, exact via * 67937 >> 24 for r in 8..248
                    r -= 8
                    t0 = 24
                    r *= t0
                    movi @t0, 67937
                    r *= t0
                    r >>= 24
                    r += 232
                    res = r
                    ret
                end
            end

            // 6x6x6 color cube: 16 + 36*((r*5)/255) + 6*((g*5)/255) + (b*5)/255
            // Exact (x * 5) / 255 == (x * 1286) >> 16 for x in 0..255
            movi @t0, 1286
            r *= t0
            r >>= 16
            t1 = 36
            r *= t1

            g *= t0
            g >>= 16
            t1 = 6
            g *= t1

            b *= t0
            b >>= 16

            r += g
            r += b
            r += 16
            res = r
            ret
        end
end
