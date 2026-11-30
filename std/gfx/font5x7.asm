// Kyogre Standard Library — Layer 1: Freestanding 5x7 ASCII Bitmap Font & HUD Renderer (x86-64)
// Zero OS, libc, or graphics-API dependencies. Emits 0 bytes on import.
// Draws crisp 1x or 2x scaled ASCII HUD text, decimal numbers, fixed-point 1-decimal values,
// and solid rectangles directly into any linear XRGB8888 / ARGB8888 framebuffer.

if_arch x86_64

// Pack (color_xrgb, scale) into a single 64-bit register:
//   low 32 bits  = 0xFFRRGGBB color
//   high 32 bits = pixel scale (0 or 1 -> 1x [6px advance], 2 -> 2x [12px advance])
FONT5X7_SCALE_1X = 0x0000000100000000
FONT5X7_SCALE_2X = 0x0000000200000000

contract font5x7_fill_rect
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 48
    stack_net 0
end

contract font5x7_draw_char
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract font5x7_draw_str
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end

contract font5x7_draw_u64
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 224
    stack_net 0
end

contract font5x7_draw_fixed1
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 224
    stack_net 0
end

contract font5x7_draw_close_btn
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 112
    stack_net 0
end

contract font5x7_draw_titlebar
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 192
    stack_net 0
end

region text, align=16

// Full 5x7 uppercase ASCII glyph bitmap table for chars 0x20 (' ') .. 0x5F ('_')
// 64 glyphs x 7 rows (MSB bit 4 = leftmost pixel, bit 0 = rightmost pixel).
align 16
font5x7_table:
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00   // 0x20 ' '
    byte 0x04, 0x04, 0x04, 0x04, 0x04, 0x00, 0x04   // 0x21 '!'
    byte 0x0a, 0x0a, 0x0a, 0x00, 0x00, 0x00, 0x00   // 0x22 '"'
    byte 0x0a, 0x0a, 0x1f, 0x0a, 0x1f, 0x0a, 0x0a   // 0x23 '#'
    byte 0x04, 0x0f, 0x14, 0x0e, 0x05, 0x1e, 0x04   // 0x24 '$'
    byte 0x18, 0x19, 0x02, 0x04, 0x08, 0x13, 0x03   // 0x25 '%'
    byte 0x0c, 0x12, 0x14, 0x08, 0x15, 0x12, 0x0d   // 0x26 '&'
    byte 0x06, 0x04, 0x08, 0x00, 0x00, 0x00, 0x00   // 0x27 '''
    byte 0x02, 0x04, 0x08, 0x08, 0x08, 0x04, 0x02   // 0x28 '('
    byte 0x08, 0x04, 0x02, 0x02, 0x02, 0x04, 0x08   // 0x29 ')'
    byte 0x00, 0x04, 0x15, 0x0e, 0x15, 0x04, 0x00   // 0x2A '*'
    byte 0x00, 0x04, 0x04, 0x1f, 0x04, 0x04, 0x00   // 0x2B '+'
    byte 0x00, 0x00, 0x00, 0x00, 0x06, 0x04, 0x08   // 0x2C ','
    byte 0x00, 0x00, 0x00, 0x1f, 0x00, 0x00, 0x00   // 0x2D '-'
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x0c, 0x0c   // 0x2E '.'
    byte 0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x00   // 0x2F '/'
    byte 0x0e, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0e   // 0x30 '0'
    byte 0x04, 0x0c, 0x04, 0x04, 0x04, 0x04, 0x0e   // 0x31 '1'
    byte 0x0e, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1f   // 0x32 '2'
    byte 0x1f, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0e   // 0x33 '3'
    byte 0x02, 0x06, 0x0a, 0x12, 0x1f, 0x02, 0x02   // 0x34 '4'
    byte 0x1f, 0x10, 0x1e, 0x01, 0x01, 0x11, 0x0e   // 0x35 '5'
    byte 0x06, 0x08, 0x10, 0x1e, 0x11, 0x11, 0x0e   // 0x36 '6'
    byte 0x1f, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08   // 0x37 '7'
    byte 0x0e, 0x11, 0x11, 0x0e, 0x11, 0x11, 0x0e   // 0x38 '8'
    byte 0x0e, 0x11, 0x11, 0x0f, 0x01, 0x02, 0x0c   // 0x39 '9'
    byte 0x00, 0x0c, 0x0c, 0x00, 0x0c, 0x0c, 0x00   // 0x3A ':'
    byte 0x00, 0x0c, 0x0c, 0x00, 0x0c, 0x04, 0x08   // 0x3B ';'
    byte 0x02, 0x04, 0x08, 0x10, 0x08, 0x04, 0x02   // 0x3C '<'
    byte 0x00, 0x00, 0x1f, 0x00, 0x1f, 0x00, 0x00   // 0x3D '='
    byte 0x08, 0x04, 0x02, 0x01, 0x02, 0x04, 0x08   // 0x3E '>'
    byte 0x0e, 0x11, 0x01, 0x02, 0x04, 0x00, 0x04   // 0x3F '?'
    byte 0x0e, 0x11, 0x17, 0x15, 0x17, 0x10, 0x0e   // 0x40 '@'
    byte 0x0e, 0x11, 0x11, 0x1f, 0x11, 0x11, 0x11   // 0x41 'A'
    byte 0x1e, 0x11, 0x11, 0x1e, 0x11, 0x11, 0x1e   // 0x42 'B'
    byte 0x0e, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0e   // 0x43 'C'
    byte 0x1c, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1c   // 0x44 'D'
    byte 0x1f, 0x10, 0x10, 0x1e, 0x10, 0x10, 0x1f   // 0x45 'E'
    byte 0x1f, 0x10, 0x10, 0x1e, 0x10, 0x10, 0x10   // 0x46 'F'
    byte 0x0e, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0f   // 0x47 'G'
    byte 0x11, 0x11, 0x11, 0x1f, 0x11, 0x11, 0x11   // 0x48 'H'
    byte 0x0e, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0e   // 0x49 'I'
    byte 0x07, 0x02, 0x02, 0x02, 0x12, 0x12, 0x0c   // 0x4A 'J'
    byte 0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11   // 0x4B 'K'
    byte 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1f   // 0x4C 'L'
    byte 0x11, 0x1b, 0x15, 0x15, 0x11, 0x11, 0x11   // 0x4D 'M'
    byte 0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11   // 0x4E 'N'
    byte 0x0e, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e   // 0x4F 'O'
    byte 0x1e, 0x11, 0x11, 0x1e, 0x10, 0x10, 0x10   // 0x50 'P'
    byte 0x0e, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0d   // 0x51 'Q'
    byte 0x1e, 0x11, 0x11, 0x1e, 0x14, 0x12, 0x11   // 0x52 'R'
    byte 0x0f, 0x10, 0x10, 0x0e, 0x01, 0x01, 0x1e   // 0x53 'S'
    byte 0x1f, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04   // 0x54 'T'
    byte 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e   // 0x55 'U'
    byte 0x11, 0x11, 0x11, 0x11, 0x11, 0x0a, 0x04   // 0x56 'V'
    byte 0x11, 0x11, 0x11, 0x15, 0x15, 0x1b, 0x11   // 0x57 'W'
    byte 0x11, 0x11, 0x0a, 0x04, 0x0a, 0x11, 0x11   // 0x58 'X'
    byte 0x11, 0x11, 0x0a, 0x04, 0x04, 0x04, 0x04   // 0x59 'Y'
    byte 0x1f, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1f   // 0x5A 'Z'
    byte 0x0e, 0x08, 0x08, 0x08, 0x08, 0x08, 0x0e   // 0x5B '['
    byte 0x00, 0x10, 0x08, 0x04, 0x02, 0x01, 0x00   // 0x5C '\'
    byte 0x0e, 0x02, 0x02, 0x02, 0x02, 0x02, 0x0e   // 0x5D ']'
    byte 0x04, 0x0a, 0x11, 0x00, 0x00, 0x00, 0x00   // 0x5E '^'
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1f   // 0x5F '_'

// font5x7_fill_rect(rdi=u32* fb, esi=stride_px, edx=(x | (y<<16)), ecx=(w | (h<<16)), r8d=color, r9d=max_w)
// Clamps x+w <= max_w safely.
align 16
font5x7_fill_rect:
    frame save rbx, r12, r13, align 16
        mov eax, edx
        and eax, 0xffff             // x
        shr edx, 16                 // y
        mov r10d, ecx
        and r10d, 0xffff            // w
        shr ecx, 16                 // h
        cmp eax, r9d
        jae .done
        lea r11d, [eax + r10d]
        cmp r11d, r9d
        jbe .w_ok
        mov r10d, r9d
        sub r10d, eax
    .w_ok:
        test r10d, r10d
        jz .done
        test ecx, ecx
        jz .done
        mov r12d, eax               // x
        mov r13d, edx               // y
    .ry:
        mov eax, r13d
        mul esi
        add eax, r12d
        lea rbx, [rdi + rax * 4]
        xor r11d, r11d
    .rx:
        mov [rbx + r11 * 4], r8d
        add r11d, 1
        cmp r11d, r10d
        jb .rx
        add r13d, 1
        sub ecx, 1
        jnz .ry
    .done:
    end
    ret

// font5x7_draw_char(rdi=u32* fb, esi=stride_px, edx=x, ecx=y, r8d=ascii, r9=color|(scale<<32)) -> eax=next_x
align 16
font5x7_draw_char:
    frame save rbx, r12, r13, r14, r15, align 16
        mov r15, r9
        shr r15, 32                 // scale: 0 or 1 -> 1x, >=2 -> 2x
        mov eax, 1
        cmp r15d, 2
        jb .sc_ok
        mov eax, 2
    .sc_ok:
        mov r15d, eax               // scale in {1, 2}

        // Fold lowercase 'a'..'z' -> 'A'..'Z'
        cmp r8d, 'a'
        jb .chk_rng
        cmp r8d, 'z'
        ja .chk_rng
        sub r8d, 32
    .chk_rng:
        sub r8d, 0x20
        cmp r8d, 64
        jb .idx_ok
        xor r8d, r8d                // unknown -> space
    .idx_ok:
        lea r10, [rel font5x7_table]
        imul eax, r8d, 7
        add r10, rax
        xor r11d, r11d              // row = 0..6
    .ry:
        movzx ebx, byte [r10 + r11]
        test ebx, ebx
        jz .nx_y
        xor r12d, r12d              // col = 0..4
    .rx:
        mov r13d, 4
        sub r13d, r12d
        mov eax, ebx
        push rcx
        mov ecx, r13d
        shr eax, cl
        pop rcx
        test eax, 1
        jz .nx_x
        cmp r15d, 2
        je .draw_2x
        // 1x pixel
        lea eax, [ecx + r11d]
        mov r13d, edx
        mul esi
        mov edx, r13d
        lea r14d, [edx + r12d]
        add eax, r14d
        mov [rdi + rax * 4], r9d
        jmp .nx_x
    .draw_2x:
        lea eax, [ecx + r11d * 2]
        mov r13d, edx
        mul esi
        mov edx, r13d
        lea r14d, [edx + r12d * 2]
        add eax, r14d
        mov [rdi + rax * 4], r9d
        mov [rdi + rax * 4 + 4], r9d
        add eax, esi
        mov [rdi + rax * 4], r9d
        mov [rdi + rax * 4 + 4], r9d
    .nx_x:
        add r12d, 1
        cmp r12d, 5
        jb .rx
    .nx_y:
        add r11d, 1
        cmp r11d, 7
        jb .ry

        // next_x = x + 6 * scale
        imul eax, r15d, 6
        add eax, edx
    end
    ret

// font5x7_draw_str(rdi=fb, esi=stride_px, edx=x, ecx=y, r8=cstr, r9=color|(scale<<32)) -> eax=next_x
// Stops cleanly if x + 12 >= stride_px.
align 16
font5x7_draw_str:
    frame save rbx, r12, r13, r14, r15, align 16
        mov rbx, rdi                // fb
        mov r12d, esi               // stride_px
        mov r13d, edx               // cur_x
        mov r14d, ecx               // y
        mov r15, r8                 // cstr
        push r9                     // save color_scale
    .lp:
        movzx r8d, byte [r15]
        test r8d, r8d
        jz .done
        lea eax, [r13d + 12]
        cmp eax, r12d
        jae .done
        mov rdi, rbx
        mov esi, r12d
        mov edx, r13d
        mov ecx, r14d
        mov r9, [rsp]
        call font5x7_draw_char
        mov r13d, eax
        add r15, 1
        jmp .lp
    .done:
        pop r9
        mov eax, r13d
    end
    ret

// font5x7_draw_u64(rdi=fb, esi=stride_px, edx=x, ecx=y, r8=val, r9=color|(scale<<32)) -> eax=next_x
align 16
font5x7_draw_u64:
    frame save rbx, r12, r13, r14, r15, locals(b0: u64, b1: u64, b2: u64, b3: u64), align 16
        mov rbx, rdi
        mov r12d, esi
        mov r13d, edx
        mov r14d, ecx
        mov r15, r9

        // Format decimal digits into stack buffer [b0..b3+7], NUL-terminated
        lea rdi, [rsp + frame.b0 + 31]
        mov byte [rdi], 0
        mov rax, r8
        mov r10d, 10
        test rax, rax
        jnz .dig_lp
        sub rdi, 1
        mov byte [rdi], '0'
        jmp .draw
    .dig_lp:
        xor edx, edx
        div r10
        add dl, '0'
        sub rdi, 1
        mov [rdi], dl
        test rax, rax
        jnz .dig_lp
    .draw:
        mov r8, rdi
        mov rdi, rbx
        mov esi, r12d
        mov edx, r13d
        mov ecx, r14d
        mov r9, r15
        call font5x7_draw_str
    end
    ret

// font5x7_draw_fixed1(rdi=fb, esi=stride_px, edx=x, ecx=y, r8=tenths, r9=color|(scale<<32)) -> eax=next_x
// Formats tenths as "<whole>.<frac>" (e.g. 2569 -> "256.9")
align 16
font5x7_draw_fixed1:
    frame save rbx, r12, r13, r14, r15, locals(b0: u64, b1: u64, b2: u64, b3: u64), align 16
        mov rbx, rdi
        mov r12d, esi
        mov r13d, edx
        mov r14d, ecx
        mov r15, r9

        lea rdi, [rsp + frame.b0 + 31]
        mov byte [rdi], 0
        mov rax, r8
        mov r10d, 10
        xor edx, edx
        div r10
        add dl, '0'
        sub rdi, 1
        mov [rdi], dl
        sub rdi, 1
        mov byte [rdi], '.'
        test rax, rax
        jnz .dig_lp
        sub rdi, 1
        mov byte [rdi], '0'
        jmp .draw
    .dig_lp:
        xor edx, edx
        div r10
        add dl, '0'
        sub rdi, 1
        mov [rdi], dl
        test rax, rax
        jnz .dig_lp
    .draw:
        mov r8, rdi
        mov rdi, rbx
        mov esi, r12d
        mov edx, r13d
        mov ecx, r14d
        mov r9, r15
        call font5x7_draw_str
    end
    ret

// font5x7_draw_close_btn(rdi=u32* fb, esi=stride_px, edx=vis_w)
// Draws the standard crimson [X] close button at [vis_w-30 .. vis_w-6, 4 .. 28)
// matching lwin.win_handle_chrome's standard top-right hit target!
align 16
font5x7_draw_close_btn:
    frame save rbx, r12, r13, r14, align 16
        cmp edx, 40
        jb .done
        mov rbx, rdi                // fb
        mov r12d, esi               // stride_px
        mov r13d, edx               // vis_w

        // 24x24 crimson button fill at (vis_w - 30, 4)
        lea r14d, [r13d - 30]
        mov rdi, rbx
        mov esi, r12d
        mov edx, 4 << 16
        or edx, r14d
        mov ecx, (24 << 16) | 24
        mov r8d, 0xff7a2232
        mov r9d, r13d
        call font5x7_fill_rect

        // Crisp 1px highlight top edge on button
        mov rdi, rbx
        mov esi, r12d
        mov edx, 4 << 16
        or edx, r14d
        mov ecx, (1 << 16) | 24
        mov r8d, 0xffb83c52
        mov r9d, r13d
        call font5x7_fill_rect

        // Crisp 10x10 bold white X centered at (vis_w - 23, 11)
        lea r14d, [r13d - 23]
        xor ecx, ecx
    .x_lp:
        lea eax, [ecx + 11]
        mul r12d
        lea edx, [r14d + ecx]
        add edx, eax
        mov dword [rbx + rdx * 4], 0xfff4f7ff
        mov dword [rbx + rdx * 4 + 4], 0xfff4f7ff
        mov edx, 9
        sub edx, ecx
        add edx, r14d
        add edx, eax
        mov dword [rbx + rdx * 4], 0xfff4f7ff
        mov dword [rbx + rdx * 4 + 4], 0xfff4f7ff
        add ecx, 1
        cmp ecx, 10
        jb .x_lp
    .done:
    end
    ret

// font5x7_draw_titlebar(rdi=u32* fb, esi=stride_px, edx=vis_w, rcx=title_cstr)
// Renders a sleek 32px dark titlebar chrome (1px highlight, 1px divider, two accent dots,
// 2x scaled uppercase ASCII title, and crimson [X] close button).
align 16
font5x7_draw_titlebar:
    frame save rbx, r12, r13, r14, align 16
        test rdi, rdi
        jz .tb_done
        cmp edx, 40
        jb .tb_done
        mov rbx, rdi                // fb
        mov r12d, esi               // stride_px
        mov r13d, edx               // vis_w
        mov r14, rcx                // title_cstr

        // Background [0..vis_w, 0..32)
        mov rdi, rbx
        mov esi, r12d
        xor edx, edx
        mov ecx, 32 << 16
        or ecx, r13d
        mov r8d, 0xff1b2130
        mov r9d, r13d
        call font5x7_fill_rect

        // Top 1px highlight (y=0) & bottom 1px divider (y=31)
        mov rdi, rbx
        mov esi, r12d
        xor edx, edx
        mov ecx, 1 << 16
        or ecx, r13d
        mov r8d, 0xff2c354c
        mov r9d, r13d
        call font5x7_fill_rect

        mov rdi, rbx
        mov esi, r12d
        mov edx, 31 << 16
        mov ecx, 1 << 16
        or ecx, r13d
        mov r8d, 0xff313c56
        mov r9d, r13d
        call font5x7_fill_rect

        // Two 8x8 accent dots at (14, 12) and (26, 12)
        mov rdi, rbx
        mov esi, r12d
        mov edx, (12 << 16) | 14
        mov ecx, (8 << 16) | 8
        mov r8d, 0xff46d0e8
        mov r9d, r13d
        call font5x7_fill_rect

        mov rdi, rbx
        mov esi, r12d
        mov edx, (12 << 16) | 26
        mov ecx, (8 << 16) | 8
        mov r8d, 0xffe07b42
        mov r9d, r13d
        call font5x7_fill_rect

        // Title string at (46, 9), 2x scale
        test r14, r14
        jz .tb_btn
        mov rdi, rbx
        mov esi, r12d
        mov edx, 46
        mov ecx, 9
        mov r8, r14
        mov r9, FONT5X7_SCALE_2X | 0xffe8eefc
        call font5x7_draw_str

    .tb_btn:
        mov rdi, rbx
        mov esi, r12d
        mov edx, r13d
        call font5x7_draw_close_btn
    .tb_done:
    end
    ret

end

end
