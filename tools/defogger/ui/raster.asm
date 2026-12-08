// tools/defogger/ui/raster.asm — Layer 1: Pure CPU 2D Software Rasterizer (XRGB8888, HiDPI-aware)
// Zero OS calls, zero heap allocations, 0 bytes emitted on import.
// All drawing coordinates are in logical pixels and scaled cleanly by FbView.scale.

if_arch x86_64
else
    assert 0
end

bits 64

import "defogger/ui/font8x16.asm" as font
import "defogger/ui/ttf.asm" as ttf

struct FbView
    pixels:    u64          // +0  u32* XRGB8888 linear framebuffer
    stride_px: u32          // +8  physical stride in pixels
    width:     u32          // +12 logical width
    height:    u32          // +16 logical height
    phys_w:    u32          // +20 physical width = ceil(width * scale120 / 120)
    phys_h:    u32          // +24 physical height = ceil(height * scale120 / 120)
    scale:     u32          // +28 integer scale floor/ceil (1..4)
    clip_x:    i32          // +32 logical clip rect
    clip_y:    i32          // +36
    clip_w:    i32          // +40
    clip_h:    i32          // +44
    ttf_font:  u64          // +48 TtfFont* (0 = fallback 8x16 bitmap)
    scale120:  u32          // +56 fractional scale in 120ths (120=1.0, 150=1.25, 180=1.5, 210=1.75, 240=2.0)
    pad0:      u32          // +60
end
assert FbView.SIZE == 64

// ---- Contracts ----
contract rast_init
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rdx, r8, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract rast_set_ttf
    inputs    rdi, rsi
    outputs   none
    clobbers  flags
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
    stack_max 496
    stack_net 0
end

contract rast_draw_text
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 576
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
rast_tofu_8x16:  byte 0x00, 0x00, 0x7E, 0x42, 0x42, 0x42, 0x42, 0x42, 0x42, 0x42, 0x42, 0x42, 0x7E, 0x00, 0x00, 0x00
end

region text, align=16

// rast_init(rdi=FbView*, rsi=pixels, edx=logical_w, ecx=logical_h, r8d=scale_or_scale120)
// If r8d <= 4: treated as integer scale 1..4 (scale120 = r8d * 120).
// If r8d >= 60: treated as fractional scale in 120ths (clamped to 120..480).
rast_init:
    cmp r8d, 60
    jae .is_frac
    cmp r8d, 1
    jae .s_ok
    mov r8d, 1
.s_ok:
    cmp r8d, 4
    jbe .s_cap
    mov r8d, 4
.s_cap:
    imul r8d, 120
    jmp .s120_ok
.is_frac:
    cmp r8d, 120
    jae .f_lo
    mov r8d, 120
.f_lo:
    cmp r8d, 480
    jbe .s120_ok
    mov r8d, 480
.s120_ok:
    mov [rdi + FbView.pixels], rsi
    mov [rdi + FbView.width], edx
    mov [rdi + FbView.height], ecx
    mov [rdi + FbView.scale120], r8d
    mov r9d, edx                    // save logical_w
    mov r10d, 120
    // Integer scale = (scale120 + 60) / 120
    lea eax, [r8d + 60]
    xor edx, edx
    div r10d
    mov [rdi + FbView.scale], eax
    // phys_w = (logical_w * scale120 + 60) / 120
    mov eax, r9d
    imul eax, r8d
    add eax, 60
    xor edx, edx
    div r10d
    mov [rdi + FbView.phys_w], eax
    mov [rdi + FbView.stride_px], eax
    // phys_h = (logical_h * scale120 + 60) / 120
    mov eax, ecx
    imul eax, r8d
    add eax, 60
    xor edx, edx
    div r10d
    mov [rdi + FbView.phys_h], eax
    mov dword [rdi + FbView.clip_x], 0
    mov dword [rdi + FbView.clip_y], 0
    mov [rdi + FbView.clip_w], r9d
    mov [rdi + FbView.clip_h], ecx
    mov qword [rdi + FbView.ttf_font], 0
    mov dword [rdi + FbView.pad0], 0
    ret

// rast_set_ttf(rdi=FbView*, rsi=TtfFont* or 0)
rast_set_ttf:
    mov [rdi + FbView.ttf_font], rsi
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

        // Scale logical [esi, esi+r10d) x [edx, edx+r11d) to physical coordinates
        mov ebx, [rdi + FbView.scale120]
        cmp ebx, 120
        je .sc_done
        // x1 = esi + r10d, y1 = edx + r11d
        add r10d, esi
        add r11d, edx
        mov r12d, edx           // save y0
        mov r13d, 120
        // px_x0 = (x0 * scale120) / 120
        mov eax, esi
        imul eax, ebx
        xor edx, edx
        div r13d
        mov esi, eax
        // px_x1 = (x1 * scale120) / 120
        mov eax, r10d
        imul eax, ebx
        xor edx, edx
        div r13d
        sub eax, esi
        cmp eax, 1
        jge .pw_min
        mov eax, 1
    .pw_min:
        mov r10d, eax
        // px_y0 = (y0 * scale120) / 120
        mov eax, r12d
        imul eax, ebx
        xor edx, edx
        div r13d
        mov r12d, eax           // px_y0
        // px_y1 = (y1 * scale120) / 120
        mov eax, r11d
        imul eax, ebx
        xor edx, edx
        div r13d
        sub eax, r12d
        cmp eax, 1
        jge .ph_min
        mov eax, 1
    .ph_min:
        mov r11d, eax
        mov edx, r12d
    .sc_done:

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

        // Fast-path for 1.0x (scale120 == 120): inline clipped 32-bit pixel write
        mov rax, [rsp + frame.fb]
        cmp dword [rax + FbView.scale120], 120
        jne .gen_init

        mov rbx, [rax + FbView.pixels]
        test rbx, rbx
        jz .done
        mov edi, [rax + FbView.stride_px]
        mov esi, [rsp + frame.col]
        mov r8d, [rax + FbView.clip_x]
        test r8d, r8d
        jns .l1_cx0
        xor r8d, r8d
    .l1_cx0:
        mov r9d, [rax + FbView.clip_x]
        add r9d, [rax + FbView.clip_w]
        cmp r9d, [rax + FbView.phys_w]
        jle .l1_cx1
        mov r9d, [rax + FbView.phys_w]
    .l1_cx1:
        mov r10d, [rax + FbView.clip_y]
        test r10d, r10d
        jns .l1_cy0
        xor r10d, r10d
    .l1_cy0:
        mov r11d, [rax + FbView.clip_y]
        add r11d, [rax + FbView.clip_h]
        cmp r11d, [rax + FbView.phys_h]
        jle .l1_cy1
        mov r11d, [rax + FbView.phys_h]
    .l1_cy1:
        // Bounded step cap (max 4096) so degenerate coords never loop forever
        mov ecx, 4096

    .lp_1x:
        cmp r12d, r8d
        jl .l1_skip
        cmp r12d, r9d
        jge .l1_skip
        cmp r13d, r10d
        jl .l1_skip
        cmp r13d, r11d
        jge .l1_skip
        mov eax, r13d
        imul rax, rdi
        mov edx, r12d
        add rax, rdx
        mov dword [rbx + rax * 4], esi
    .l1_skip:
        cmp r12d, [rsp + frame.x1]
        jne .l1_cont
        cmp r13d, [rsp + frame.y1]
        je .done
    .l1_cont:
        sub ecx, 1
        jz .done
        mov r15d, r14d
        shl r15d, 1             // e2 = 2 * err
        cmp r15d, [rsp + frame.dy]
        jl .l1_chk_y
        add r14d, [rsp + frame.dy]
        add r12d, [rsp + frame.sx]
    .l1_chk_y:
        cmp r15d, [rsp + frame.dx]
        jg .lp_1x
        add r14d, [rsp + frame.dx]
        add r13d, [rsp + frame.sy]
        jmp .lp_1x

    .gen_init:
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

// rast_draw_char(rdi=FbView*, esi=x, edx=y, ecx=codepoint, r8d=fg, r9d=bg)
// Draws a glyph at logical (x, y). Uses TTF scanline AA glyph cache if FbView.ttf_font != 0,
// else falls back to embedded 8x16 ASCII bitmap (and tofu box for missing/non-ASCII).
// bg == 0 means transparent background (blends over existing framebuffer pixels).
rast_draw_char:
    frame save rbx, r12, r13, r14, r15, locals(fb: u64, x0: i32, y0: i32, fg: u32, bg: u32, scale: u32, cp: u32, px_x0: i32, px_y0: i32, pgw: i32, pgh: i32, cpx0: i32, cpx1: i32, cpy0: i32, cpy1: i32, pad0: i32), align 16
        cmp qword [rdi + FbView.pixels], 0
        je .done
        mov [rsp + frame.fb], rdi
        mov [rsp + frame.x0], esi
        mov [rsp + frame.y0], edx
        mov [rsp + frame.cp], ecx
        mov [rsp + frame.fg], r8d
        mov [rsp + frame.bg], r9d
        mov eax, [rdi + FbView.scale]
        mov [rsp + frame.scale], eax

        // Quick reject outside logical clip rect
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

        mov rbx, rdi
        // Check if TrueType font is loaded
        mov r12, [rbx + FbView.ttf_font]
        test r12, r12
        jz .fallback_bmp

        // ---- TTF Scanline AA Path (supports 1.0, 1.25, 1.5, 1.75, 2.0..4.0) ----
        mov r13d, [rbx + FbView.scale120]
        cmp r13d, 120
        jne .ttf_scale_gen

        // Exact 1.0x fast-path: skip all 8 div/idiv by 120
        mov dword [rsp + frame.pgw], 8
        mov dword [rsp + frame.pgh], 16
        mov eax, [rsp + frame.x0]
        mov [rsp + frame.px_x0], eax
        mov eax, [rsp + frame.y0]
        mov [rsp + frame.px_y0], eax
        mov eax, [rbx + FbView.clip_x]
        mov [rsp + frame.cpx0], eax
        add eax, [rbx + FbView.clip_w]
        cmp eax, [rbx + FbView.phys_w]
        jle .t1_cpx1_ok
        mov eax, [rbx + FbView.phys_w]
    .t1_cpx1_ok:
        mov [rsp + frame.cpx1], eax
        mov eax, [rbx + FbView.clip_y]
        mov [rsp + frame.cpy0], eax
        add eax, [rbx + FbView.clip_h]
        cmp eax, [rbx + FbView.phys_h]
        jle .t1_cpy1_ok
        mov eax, [rbx + FbView.phys_h]
    .t1_cpy1_ok:
        mov [rsp + frame.cpy1], eax
        jmp .ttf_scale_done

    .ttf_scale_gen:
        mov r14d, 120
        // phys_gw = (8 * scale120 + 60) / 120
        mov eax, r13d
        shl eax, 3
        add eax, 60
        xor edx, edx
        div r14d
        mov [rsp + frame.pgw], eax
        // phys_gh = (16 * scale120 + 60) / 120
        mov eax, r13d
        shl eax, 4
        add eax, 60
        xor edx, edx
        div r14d
        mov [rsp + frame.pgh], eax

        // px_x0 = (x0 * scale120) / 120, px_y0 = (y0 * scale120) / 120
        mov eax, [rsp + frame.x0]
        imul eax, r13d
        mov edx, eax
        sar edx, 31
        idiv r14d
        mov [rsp + frame.px_x0], eax
        mov eax, [rsp + frame.y0]
        imul eax, r13d
        mov edx, eax
        sar edx, 31
        idiv r14d
        mov [rsp + frame.px_y0], eax

        // Physical clip bounds [cpx0..cpx1, cpy0..cpy1]
        mov eax, [rbx + FbView.clip_x]
        imul eax, r13d
        mov edx, eax
        sar edx, 31
        idiv r14d
        mov [rsp + frame.cpx0], eax
        mov eax, [rbx + FbView.clip_x]
        add eax, [rbx + FbView.clip_w]
        imul eax, r13d
        mov edx, eax
        sar edx, 31
        idiv r14d
        cmp eax, [rbx + FbView.phys_w]
        jle .t_cpx1_ok
        mov eax, [rbx + FbView.phys_w]
    .t_cpx1_ok:
        mov [rsp + frame.cpx1], eax

        mov eax, [rbx + FbView.clip_y]
        imul eax, r13d
        mov edx, eax
        sar edx, 31
        idiv r14d
        mov [rsp + frame.cpy0], eax
        mov eax, [rbx + FbView.clip_y]
        add eax, [rbx + FbView.clip_h]
        imul eax, r13d
        mov edx, eax
        sar edx, 31
        idiv r14d
        cmp eax, [rbx + FbView.phys_h]
        jle .t_cpy1_ok
        mov eax, [rbx + FbView.phys_h]
    .t_cpy1_ok:
        mov [rsp + frame.cpy1], eax

    .ttf_scale_done:
        // Hoist horizontal column clamping [col_start..col_end) outside the pixel loop
        mov eax, [rsp + frame.cpx0]
        sub eax, [rsp + frame.px_x0]
        test eax, eax
        jns .t_cs_ok
        xor eax, eax
    .t_cs_ok:
        mov edx, [rsp + frame.cpx1]
        sub edx, [rsp + frame.px_x0]
        cmp edx, [rsp + frame.pgw]
        jle .t_ce_ok
        mov edx, [rsp + frame.pgw]
    .t_ce_ok:
        cmp eax, edx
        jge .done
        mov [rsp + frame.cpx0], eax     // col_start (>= 0)
        mov [rsp + frame.cpx1], edx     // col_end (<= pgw, > col_start)

        // Fetch cached or freshly rasterized TTF glyph
        mov rdi, r12
        mov esi, [rsp + frame.cp]
        mov edx, [rsp + frame.pgw]
        mov ecx, [rsp + frame.pgh]
        call ttf.ttf_get_glyph
        lea r12, [rax + ttf.TtfCacheEntry.alpha]    // alpha bitmap ptr

        // Compute visible sub-rectangle in glyph coords: [col_start..col_end) x [0..pgh)
        xor r13d, r13d                  // row = 0
        mov r14d, [rsp + frame.pgh]     // rows = pgh
    .ttf_row:
        cmp r13d, r14d
        jae .done
        mov eax, [rsp + frame.px_y0]
        add eax, r13d                   // py
        cmp eax, [rsp + frame.cpy0]
        jl .ttf_next_row
        cmp eax, [rsp + frame.cpy1]
        jge .done

        // Compute framebuffer row base ptr offset by px_x0 * 4
        mov ecx, [rbx + FbView.stride_px]
        imul rax, rcx
        movsxd rdx, dword [rsp + frame.px_x0]
        add rax, rdx
        shl rax, 2
        mov r15, [rbx + FbView.pixels]
        add r15, rax                    // fb_row_ptr + px_x0 * 4

        // Compute alpha row ptr: r12 + r13 * pgw
        mov eax, r13d
        imul eax, [rsp + frame.pgw]
        lea r11, [r12 + rax]

        mov ecx, [rsp + frame.cpx0]     // col = col_start
    .ttf_col:
        cmp ecx, [rsp + frame.cpx1]     // col < col_end
        jge .ttf_next_row

        movzx eax, byte [r11 + rcx]     // alpha (0..255)
        mov r9d, [rsp + frame.bg]
        test eax, eax
        jnz .ttf_has_cov
        // alpha == 0: write bg if opaque, else skip
        test r9d, r9d
        jz .ttf_next_col
        mov [r15 + rcx * 4], r9d
        jmp .ttf_next_col
    .ttf_has_cov:
        mov r8d, [rsp + frame.fg]
        cmp eax, 255
        jne .ttf_blend
        mov [r15 + rcx * 4], r8d
        jmp .ttf_next_col
    .ttf_blend:
        // Blend fg (r8d) over dst (bg if opaque, else fb[px]) with coverage eax (1..254)
        test r9d, r9d
        jnz .ttf_dst_ok
        mov r9d, [r15 + rcx * 4]
    .ttf_dst_ok:
        mov edi, 255
        sub edi, eax                    // inv_a = 255 - a
        // R & B channels in parallel: (fg & 0x00FF00FF)*a + (dst & 0x00FF00FF)*inv_a + 0x00800080
        mov esi, r8d
        and esi, 0x00FF00FF
        imul esi, eax
        mov r10d, r9d
        and r10d, 0x00FF00FF
        imul r10d, edi
        add esi, r10d
        add esi, 0x00800080
        shr esi, 8
        and esi, 0x00FF00FF
        // G channel: ((fg & 0xFF00)*a + (dst & 0xFF00)*inv_a + 0x8000) >> 8 & 0xFF00
        and r8d, 0x0000FF00
        imul r8d, eax
        and r9d, 0x0000FF00
        imul r9d, edi
        add r8d, r9d
        add r8d, 0x00008000
        shr r8d, 8
        and r8d, 0x0000FF00
        or esi, r8d
        or esi, 0xFF000000
        mov [r15 + rcx * 4], esi

    .ttf_next_col:
        add ecx, 1
        jmp .ttf_col
    .ttf_next_row:
        add r13d, 1
        jmp .ttf_row

    .fallback_bmp:
        // Get glyph pointer (embedded 8x16 for ASCII, tofu box for non-ASCII)
        mov edi, [rsp + frame.cp]
        cmp edi, 0x20
        jb .fb_tofu
        cmp edi, 0x7E
        ja .fb_tofu
        call font.font_glyph_ptr
        mov r12, rax            // glyph bitmap (16 bytes)
        jmp .fb_have_bmp
    .fb_tofu:
        lea r12, [rel rast_tofu_8x16]
    .fb_have_bmp:

        mov rbx, [rsp + frame.fb]
        // Check fast path: scale120 == 120 (1x) and fully inside clip rect
        cmp dword [rbx + FbView.scale120], 120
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
        // Clipped or scaled fallback path: iterate 16 rows x 8 cols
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
// Full UTF-8 decoder (1-, 2-, 3-, and 4-byte sequences; invalid bytes -> U+FFFD tofu box).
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
        test cl, cl
        jz .done
        add r13, 1
        sub r14, 1
        cmp cl, 0x80
        jb .emit_cp

        // Decode multi-byte UTF-8 sequence
        mov eax, ecx
        and eax, 0xE0
        cmp eax, 0xC0
        je .u2
        mov eax, ecx
        and eax, 0xF0
        cmp eax, 0xE0
        je .u3
        mov eax, ecx
        and eax, 0xF8
        cmp eax, 0xF0
        je .u4
        mov ecx, 0xFFFD
        jmp .emit_cp
    .u2:
        cmp r14, 1
        jb .u_inv
        and ecx, 0x1F
        shl ecx, 6
        movzx eax, byte [r13]
        and eax, 0x3F
        or ecx, eax
        add r13, 1
        sub r14, 1
        jmp .emit_cp
    .u3:
        cmp r14, 2
        jb .u_inv
        and ecx, 0x0F
        shl ecx, 12
        movzx eax, byte [r13]
        and eax, 0x3F
        shl eax, 6
        or ecx, eax
        movzx eax, byte [r13 + 1]
        and eax, 0x3F
        or ecx, eax
        add r13, 2
        sub r14, 2
        jmp .emit_cp
    .u4:
        cmp r14, 3
        jb .u_inv
        and ecx, 0x07
        shl ecx, 18
        movzx eax, byte [r13]
        and eax, 0x3F
        shl eax, 12
        or ecx, eax
        movzx eax, byte [r13 + 1]
        and eax, 0x3F
        shl eax, 6
        or ecx, eax
        movzx eax, byte [r13 + 2]
        and eax, 0x3F
        or ecx, eax
        add r13, 3
        sub r14, 3
        jmp .emit_cp
    .u_inv:
        mov ecx, 0xFFFD
    .emit_cp:
        mov rdi, rbx
        mov esi, r12d
        mov edx, [rsp + frame.y0]
        mov r8d, [rsp + frame.fg]
        mov r9d, [rsp + frame.bg]
        call rast_draw_char
        add r12d, font.FONT_W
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
