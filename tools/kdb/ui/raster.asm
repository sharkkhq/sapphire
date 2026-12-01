// tools/kdb/ui/raster.asm — Layer 1: Pure CPU 2D Software Rasterizer (XRGB8888, HiDPI-aware)
// Zero OS calls, zero heap allocations, 0 bytes emitted on import.
// All drawing coordinates are in logical pixels and scaled cleanly by FbView.scale.

if_arch x86_64
else
    assert 0
end

bits 64

import "font8x16.asm" as font

struct FbView
    pixels:    u64          // +0  u32* XRGB8888 linear framebuffer
    stride_px: u32          // +8  physical stride in pixels
    width:     u32          // +12 logical width
    height:    u32          // +16 logical height
    phys_w:    u32          // +20 physical width = width * scale
    phys_h:    u32          // +24 physical height = height * scale
    scale:     u32          // +28 integer HiDPI scale (1..4)
    clip_x:    i32          // +32 logical clip rect
    clip_y:    i32          // +36
    clip_w:    i32          // +40
    clip_h:    i32          // +44
end
assert FbView.SIZE == 48

// ---- Contracts ----
contract rast_init
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rdx, r8, flags
    stack_max 0
    stack_net 0
end

contract rast_set_clip
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rdx, rsi, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract rast_reset_clip
    inputs    rdi
    outputs   none
    clobbers  rax, flags
    stack_max 0
    stack_net 0
end

contract rast_fill_rect
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract rast_draw_rect
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end

contract rast_hline
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract rast_vline
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract rast_put_px
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract rast_draw_line
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 192
    stack_net 0
end

contract rast_draw_char
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end

contract rast_draw_text
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 224
    stack_net 0
end

contract rast_fmt_u64
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, r8, r9, flags
    stack_max 40
    stack_net 0
end

contract rast_fmt_i64
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 56
    stack_net 0
end

contract rast_fmt_hex64
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, flags
    stack_max 0
    stack_net 0
end

contract rast_fmt_hex8
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, flags
    stack_max 0
    stack_net 0
end

region rodata, align=8

rast_hex_digits: byte "0123456789abcdef"
end

region text, align=16

// rast_init(rdi=FbView*, rsi=pixels, edx=logical_w, ecx=logical_h, r8d=scale)
rast_init:
    cmp r8d, 1
    jae .s_ok
    mov r8d, 1
.s_ok:
    cmp r8d, 4
    jbe .s_cap
    mov r8d, 4
.s_cap:
    mov [rdi + FbView.pixels], rsi
    mov [rdi + FbView.width], edx
    mov [rdi + FbView.height], ecx
    mov [rdi + FbView.scale], r8d
    mov eax, edx
    imul eax, r8d
    mov [rdi + FbView.phys_w], eax
    mov [rdi + FbView.stride_px], eax
    mov eax, ecx
    imul eax, r8d
    mov [rdi + FbView.phys_h], eax
    mov dword [rdi + FbView.clip_x], 0
    mov dword [rdi + FbView.clip_y], 0
    mov [rdi + FbView.clip_w], edx
    mov [rdi + FbView.clip_h], ecx
    ret

// rast_set_clip(rdi=FbView*, esi=x, edx=y, ecx=w, r8d=h)
// Intersects requested logical clip rect with [0..width, 0..height].
rast_set_clip:
    mov r9d, esi
    add r9d, ecx                // x1
    mov r10d, edx
    add r10d, r8d               // y1
    test esi, esi
    jns .x0_ok
    xor esi, esi
.x0_ok:
    test edx, edx
    jns .y0_ok
    xor edx, edx
.y0_ok:
    mov eax, [rdi + FbView.width]
    cmp r9d, eax
    jle .x1_ok
    mov r9d, eax
.x1_ok:
    mov eax, [rdi + FbView.height]
    cmp r10d, eax
    jle .y1_ok
    mov r10d, eax
.y1_ok:
    sub r9d, esi
    jns .w_ok
    xor r9d, r9d
.w_ok:
    sub r10d, edx
    jns .h_ok
    xor r10d, r10d
.h_ok:
    mov [rdi + FbView.clip_x], esi
    mov [rdi + FbView.clip_y], edx
    mov [rdi + FbView.clip_w], r9d
    mov [rdi + FbView.clip_h], r10d
    ret

// rast_reset_clip(rdi=FbView*)
rast_reset_clip:
    mov dword [rdi + FbView.clip_x], 0
    mov dword [rdi + FbView.clip_y], 0
    mov eax, [rdi + FbView.width]
    mov [rdi + FbView.clip_w], eax
    mov eax, [rdi + FbView.height]
    mov [rdi + FbView.clip_h], eax
    ret

// rast_fill_rect(rdi=FbView*, esi=x, edx=y, ecx=w, r8d=h, r9d=color)
// Fast clipped solid rectangle fill using rep stosd per physical scanline.
rast_fill_rect:
    frame save rbx, r12, r13, align 16
        cmp qword [rdi + FbView.pixels], 0
        je .done
        test ecx, ecx
        jle .done
        test r8d, r8d
        jle .done

        // Clip x0..x1 against [clip_x, clip_x + clip_w]
        mov r10d, esi
        add r10d, ecx           // x1
        mov eax, [rdi + FbView.clip_x]
        cmp esi, eax
        jge .cx0_ok
        mov esi, eax
    .cx0_ok:
        add eax, [rdi + FbView.clip_w]
        cmp r10d, eax
        jle .cx1_ok
        mov r10d, eax
    .cx1_ok:
        sub r10d, esi           // clipped w
        jle .done

        // Clip y0..y1 against [clip_y, clip_y + clip_h]
        mov r11d, edx
        add r11d, r8d           // y1
        mov eax, [rdi + FbView.clip_y]
        cmp edx, eax
        jge .cy0_ok
        mov edx, eax
    .cy0_ok:
        add eax, [rdi + FbView.clip_h]
        cmp r11d, eax
        jle .cy1_ok
        mov r11d, eax
    .cy1_ok:
        sub r11d, edx           // clipped h
        jle .done

        // Scale to physical coordinates
        mov ebx, [rdi + FbView.scale]
        imul esi, ebx           // px_x
        imul edx, ebx           // px_y
        imul r10d, ebx          // px_w
        imul r11d, ebx          // px_h

        // Clamp against phys_w / phys_h for safety
        mov eax, [rdi + FbView.phys_w]
        cmp esi, eax
        jge .done
        lea ecx, [esi + r10d]
        cmp ecx, eax
        jle .pw_ok
        mov r10d, eax
        sub r10d, esi
        jle .done
    .pw_ok:
        mov eax, [rdi + FbView.phys_h]
        cmp edx, eax
        jge .done
        lea ecx, [edx + r11d]
        cmp ecx, eax
        jle .ph_ok
        mov r11d, eax
        sub r11d, edx
        jle .done
    .ph_ok:
        // Compute row pointer: pixels + (px_y * stride_px + px_x) * 4
        mov r12d, [rdi + FbView.stride_px]
        mov eax, edx
        imul rax, r12
        mov ecx, esi
        add rax, rcx
        shl rax, 2
        mov r13, [rdi + FbView.pixels]
        add r13, rax            // dst row ptr
        shl r12, 2              // stride_bytes
        mov eax, r9d            // color

    .row_lp:
        mov rdi, r13
        mov ecx, r10d
        rep stosd
        add r13, r12
        sub r11d, 1
        jnz .row_lp
    .done:
    end
    ret

// rast_hline(rdi=FbView*, esi=x, edx=y, ecx=w, r8d=color)
rast_hline:
    frame align 16
        mov r9d, r8d
        mov r8d, 1
        call rast_fill_rect
    end
    ret

// rast_vline(rdi=FbView*, esi=x, edx=y, ecx=h, r8d=color)
rast_vline:
    frame align 16
        mov r9d, r8d
        mov r8d, ecx
        mov ecx, 1
        call rast_fill_rect
    end
    ret

// rast_draw_rect(rdi=FbView*, esi=x, edx=y, ecx=w, r8d=h, r9d=color)
rast_draw_rect:
    frame save rbx, r12, r13, r14, r15, locals(col: u32), align 16
        test ecx, ecx
        jle .done
        test r8d, r8d
        jle .done
        mov rbx, rdi
        mov r12d, esi
        mov r13d, edx
        mov r14d, ecx
        mov r15d, r8d
        mov [rsp + frame.col], r9d

        // Top
        mov rdi, rbx
        mov esi, r12d
        mov edx, r13d
        mov ecx, r14d
        mov r8d, 1
        mov r9d, [rsp + frame.col]
        call rast_fill_rect

        // Bottom
        cmp r15d, 1
        jle .done
        mov rdi, rbx
        mov esi, r12d
        lea edx, [r13d + r15d - 1]
        mov ecx, r14d
        mov r8d, 1
        mov r9d, [rsp + frame.col]
        call rast_fill_rect

        // Left
        mov rdi, rbx
        mov esi, r12d
        mov edx, r13d
        mov ecx, 1
        mov r8d, r15d
        mov r9d, [rsp + frame.col]
        call rast_fill_rect

        // Right
        cmp r14d, 1
        jle .done
        mov rdi, rbx
        lea esi, [r12d + r14d - 1]
        mov edx, r13d
        mov ecx, 1
        mov r8d, r15d
        mov r9d, [rsp + frame.col]
        call rast_fill_rect
    .done:
    end
    ret

// rast_put_px(rdi=FbView*, esi=x, edx=y, ecx=color)
rast_put_px:
    frame align 16
        mov r9d, ecx
        mov ecx, 1
        mov r8d, 1
        call rast_fill_rect
    end
    ret

// rast_draw_line(rdi=FbView*, esi=x0, edx=y0, ecx=x1, r8d=y1, r9d=color)
// Bresenham integer line in logical pixel space.
rast_draw_line:
    frame save rbx, r12, r13, r14, r15, locals(fb: u64, x1: i32, y1: i32, sx: i32, sy: i32, dx: i32, dy: i32, col: u32, steps: i32), align 16
        mov [rsp + frame.fb], rdi
        mov r12d, esi           // x0
        mov r13d, edx           // y0
        mov [rsp + frame.x1], ecx
        mov [rsp + frame.y1], r8d
        mov [rsp + frame.col], r9d

        // dx = |x1 - x0|, sx = x0 < x1 ? 1 : -1
        mov eax, ecx
        sub eax, r12d
        mov dword [rsp + frame.sx], 1
        jns .dx_pos
        neg eax
        mov dword [rsp + frame.sx], -1
    .dx_pos:
        mov [rsp + frame.dx], eax

        // dy = -|y1 - y0|, sy = y0 < y1 ? 1 : -1
        mov eax, r8d
        sub eax, r13d
        mov dword [rsp + frame.sy], 1
        jns .dy_pos
        neg eax
        mov dword [rsp + frame.sy], -1
    .dy_pos:
        neg eax
        mov [rsp + frame.dy], eax

        // err = dx + dy
        mov r14d, [rsp + frame.dx]
        add r14d, eax
        // Bounded step cap (max 4096) so degenerate coords never loop forever
        mov dword [rsp + frame.steps], 4096

    .lp:
        mov rdi, [rsp + frame.fb]
        mov esi, r12d
        mov edx, r13d
        mov ecx, [rsp + frame.col]
        call rast_put_px

        cmp r12d, [rsp + frame.x1]
        jne .cont
        cmp r13d, [rsp + frame.y1]
        je .done
    .cont:
        sub dword [rsp + frame.steps], 1
        jz .done
        mov r15d, r14d
        shl r15d, 1             // e2 = 2 * err
        cmp r15d, [rsp + frame.dy]
        jl .chk_y
        add r14d, [rsp + frame.dy]
        add r12d, [rsp + frame.sx]
    .chk_y:
        cmp r15d, [rsp + frame.dx]
        jg .lp
        add r14d, [rsp + frame.dx]
        add r13d, [rsp + frame.sy]
        jmp .lp
    .done:
    end
    ret

// rast_draw_char(rdi=FbView*, esi=x, edx=y, ecx=ch, r8d=fg, r9d=bg)
// Draws an 8x16 glyph at logical (x, y). bg == 0 means transparent background.
rast_draw_char:
    frame save rbx, r12, r13, r14, r15, locals(fb: u64, x0: i32, y0: i32, fg: u32, bg: u32, scale: u32), align 16
        cmp qword [rdi + FbView.pixels], 0
        je .done
        mov [rsp + frame.fb], rdi
        mov [rsp + frame.x0], esi
        mov [rsp + frame.y0], edx
        mov [rsp + frame.fg], r8d
        mov [rsp + frame.bg], r9d
        mov eax, [rdi + FbView.scale]
        mov [rsp + frame.scale], eax

        // Quick reject outside clip rect
        mov eax, [rdi + FbView.clip_x]
        add eax, [rdi + FbView.clip_w]
        cmp esi, eax
        jge .done
        lea eax, [esi + font.FONT_W]
        cmp eax, [rdi + FbView.clip_x]
        jle .done
        mov eax, [rdi + FbView.clip_y]
        add eax, [rdi + FbView.clip_h]
        cmp edx, eax
        jge .done
        lea eax, [edx + font.FONT_H]
        cmp eax, [rdi + FbView.clip_y]
        jle .done

        // Get glyph pointer
        mov edi, ecx
        call font.font_glyph_ptr
        mov r12, rax            // glyph bitmap (16 bytes)

        mov rbx, [rsp + frame.fb]
        // Check fast path: scale == 1 and fully inside clip rect
        cmp dword [rsp + frame.scale], 1
        jne .slow_path
        mov eax, [rsp + frame.x0]
        cmp eax, [rbx + FbView.clip_x]
        jl .slow_path
        add eax, font.FONT_W
        mov ecx, [rbx + FbView.clip_x]
        add ecx, [rbx + FbView.clip_w]
        cmp eax, ecx
        jg .slow_path
        mov eax, [rsp + frame.y0]
        cmp eax, [rbx + FbView.clip_y]
        jl .slow_path
        add eax, font.FONT_H
        mov ecx, [rbx + FbView.clip_y]
        add ecx, [rbx + FbView.clip_h]
        cmp eax, ecx
        jg .slow_path

        // Fast path: 1x unclipped 8x16 blit directly into pixels
        mov r13d, [rbx + FbView.stride_px]
        mov eax, [rsp + frame.y0]
        imul rax, r13
        mov ecx, [rsp + frame.x0]
        add rax, rcx
        shl rax, 2
        mov r14, [rbx + FbView.pixels]
        add r14, rax            // dst row ptr
        shl r13, 2              // stride_bytes
        mov r8d, [rsp + frame.fg]
        mov r9d, [rsp + frame.bg]
        xor r15d, r15d          // row = 0

        test r9d, r9d
        jz .fast_trans_row

    .fast_opaque_row:
        movzx eax, byte [r12 + r15]
        xor ecx, ecx
    .fast_opaque_col:
        mov edx, r9d
        test al, 0x80
        cmovnz edx, r8d
        mov [r14 + rcx * 4], edx
        shl al, 1
        add ecx, 1
        cmp ecx, 8
        jb .fast_opaque_col
        add r14, r13
        add r15d, 1
        cmp r15d, font.FONT_H
        jb .fast_opaque_row
        jmp .done

    .fast_trans_row:
        movzx eax, byte [r12 + r15]
        test al, al
        jz .fast_trans_next
        xor ecx, ecx
    .fast_trans_col:
        test al, 0x80
        jz .fast_trans_skip
        mov [r14 + rcx * 4], r8d
    .fast_trans_skip:
        shl al, 1
        add ecx, 1
        cmp ecx, 8
        jb .fast_trans_col
    .fast_trans_next:
        add r14, r13
        add r15d, 1
        cmp r15d, font.FONT_H
        jb .fast_trans_row
        jmp .done

    .slow_path:
        // Clipped or HiDPI (scale >= 2) path: iterate 16 rows x 8 cols
        xor r13d, r13d          // row = 0
    .slow_row:
        mov r14d, [rsp + frame.y0]
        add r14d, r13d          // cur_y
        mov eax, [rbx + FbView.clip_y]
        cmp r14d, eax
        jl .slow_next_row
        add eax, [rbx + FbView.clip_h]
        cmp r14d, eax
        jge .done

        movzx r15d, byte [r12 + r13]    // row bits
        xor ecx, ecx                    // col = 0
    .slow_col:
        mov eax, [rsp + frame.x0]
        add eax, ecx                    // cur_x
        mov edx, [rbx + FbView.clip_x]
        cmp eax, edx
        jl .slow_next_col
        add edx, [rbx + FbView.clip_w]
        cmp eax, edx
        jge .slow_next_row

        mov r9d, [rsp + frame.bg]
        test r15b, 0x80
        jz .slow_chk_bg
        mov r9d, [rsp + frame.fg]
        jmp .slow_plot
    .slow_chk_bg:
        test r9d, r9d
        jz .slow_next_col
    .slow_plot:
        // Plot scale x scale physical block directly
        push rcx
        mov edx, [rsp + frame.scale + 8]
        imul eax, edx                   // px_x
        mov esi, r14d
        imul esi, edx                   // px_y
        mov edi, [rbx + FbView.stride_px]
        imul rsi, rdi
        add rsi, rax
        shl rsi, 2
        add rsi, [rbx + FbView.pixels]  // dst
        shl rdi, 2                      // stride_bytes
        mov ecx, edx                    // sy = scale
    .sc_y:
        xor eax, eax
    .sc_x:
        mov [rsi + rax * 4], r9d
        add eax, 1
        cmp eax, edx
        jb .sc_x
        add rsi, rdi
        sub ecx, 1
        jnz .sc_y
        pop rcx

    .slow_next_col:
        shl r15b, 1
        add ecx, 1
        cmp ecx, font.FONT_W
        jb .slow_col
    .slow_next_row:
        add r13d, 1
        cmp r13d, font.FONT_H
        jb .slow_row
    .done:
    end
    ret

// rast_draw_text(rdi=FbView*, esi=x, edx=y, rcx=str_ptr, r8=str_len, r9=fg|(bg<<32)) -> rax=end_x
rast_draw_text:
    frame save rbx, r12, r13, r14, r15, locals(y0: i32, fg: u32, bg: u32, x_lim: i32), align 16
        mov rbx, rdi            // FbView*
        mov r12d, esi           // cur_x
        mov [rsp + frame.y0], edx
        mov r13, rcx            // str_ptr
        mov r14, r8             // rem_len
        mov [rsp + frame.fg], r9d
        shr r9, 32
        mov [rsp + frame.bg], r9d
        mov eax, [rbx + FbView.clip_x]
        add eax, [rbx + FbView.clip_w]
        mov [rsp + frame.x_lim], eax

        test r13, r13
        jz .done
    .lp:
        test r14, r14
        jz .done
        cmp r12d, [rsp + frame.x_lim]
        jge .done
        movzx ecx, byte [r13]
        cmp cl, 10
        je .done
        cmp cl, 13
        je .done
        cmp cl, 0
        je .done
        mov rdi, rbx
        mov esi, r12d
        mov edx, [rsp + frame.y0]
        mov r8d, [rsp + frame.fg]
        mov r9d, [rsp + frame.bg]
        call rast_draw_char
        add r12d, font.FONT_W
        add r13, 1
        sub r14, 1
        jmp .lp
    .done:
        movsxd rax, r12d
    end
    ret

// rast_fmt_u64(rdi=buf, rsi=val) -> rax=len
rast_fmt_u64:
    frame locals(tmp: u8[24]), align 16
        mov rax, rsi
        lea r8, [rsp + frame.tmp + 24]
        xor r9d, r9d
        test rax, rax
        jnz .div_lp
        mov byte [rdi], '0'
        mov eax, 1
        jmp .done
    .div_lp:
        test rax, rax
        jz .copy
        xor edx, edx
        mov ecx, 10
        div rcx
        add dl, '0'
        sub r8, 1
        mov [r8], dl
        add r9d, 1
        jmp .div_lp
    .copy:
        xor ecx, ecx
    .cp_lp:
        cmp ecx, r9d
        jae .cp_done
        mov al, [r8 + rcx]
        mov [rdi + rcx], al
        add ecx, 1
        jmp .cp_lp
    .cp_done:
        mov eax, r9d
    .done:
    end
    ret

// rast_fmt_i64(rdi=buf, rsi=val) -> rax=len
rast_fmt_i64:
    frame save rbx, align 16
        test rsi, rsi
        jns .pos
        mov byte [rdi], '-'
        add rdi, 1
        neg rsi
        call rast_fmt_u64
        add rax, 1
        jmp .done
    .pos:
        call rast_fmt_u64
    .done:
    end
    ret

// rast_fmt_hex64(rdi=buf, rsi=val) -> rax=16
rast_fmt_hex64:
    lea r8, [rel rast_hex_digits]
    mov ecx, 16
.lp:
    rol rsi, 4
    mov eax, esi
    and eax, 0x0f
    mov dl, [r8 + rax]
    mov [rdi], dl
    add rdi, 1
    sub ecx, 1
    jnz .lp
    mov eax, 16
    ret

// rast_fmt_hex8(rdi=buf, rsi=byte_val)
rast_fmt_hex8:
    lea rcx, [rel rast_hex_digits]
    mov rax, rsi
    shr eax, 4
    and eax, 0x0f
    mov al, [rcx + rax]
    mov [rdi], al
    mov rax, rsi
    and eax, 0x0f
    mov al, [rcx + rax]
    mov [rdi + 1], al
    ret
end
