// std/gfx/ppm.asm — Layer 1: Freestanding Binary PPM (P6) Header & Pixel Packer (AArch64 & x86-64)
// Dependencies: none (genuinely freestanding, OS-independent)
// Regions: text (0 bytes on import)

if_arch aarch64

contract write_header
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, flags
    stack_max 32
    stack_net 0
end

contract pack_rgba8
    inputs    x0, x1, x2, x3, x4, x5, x6
    outputs   x0
    clobbers  x1..x15, flags
    stack_max 0
    stack_net 0
end

region text, align=16

// write_header(x0=dst_buf [>=32B], w1=width, w2=height) -> x0=bytes_written
// Formats binary PPM header: "P6\n<width> <height>\n255\n" (no trailing NUL).
align 4
write_header:
    sub sp, sp, 32
    mov x3, x0                  // start ptr
    mov w4, 'P'
    strb w4, [x0], 1
    mov w4, '6'
    strb w4, [x0], 1
    mov w4, 10                  // '\n'
    strb w4, [x0], 1

    // Format width (w1) into stack scratch [sp, 16..31] backwards
    mov w5, 10
    add x6, sp, 32
    mov w7, w1
.wh_w_lp:
    udiv w4, w7, w5
    msub w1, w4, w5, w7
    add w1, w1, '0'
    strb w1, [x6, -1]!
    mov w7, w4
    cbnz w7, .wh_w_lp
    add x7, sp, 32
.wh_w_cp:
    ldrb w4, [x6], 1
    strb w4, [x0], 1
    cmp x6, x7
    b.lo .wh_w_cp

    mov w4, ' '
    strb w4, [x0], 1

    // Format height (w2)
    add x6, sp, 32
    mov w7, w2
.wh_h_lp:
    udiv w4, w7, w5
    msub w1, w4, w5, w7
    add w1, w1, '0'
    strb w1, [x6, -1]!
    mov w7, w4
    cbnz w7, .wh_h_lp
    add x7, sp, 32
.wh_h_cp:
    ldrb w4, [x6], 1
    strb w4, [x0], 1
    cmp x6, x7
    b.lo .wh_h_cp

    mov w4, 10
    strb w4, [x0], 1
    mov w4, '2'
    strb w4, [x0], 1
    mov w4, '5'
    strb w4, [x0], 1
    strb w4, [x0], 1
    mov w4, 10
    strb w4, [x0], 1

    sub x0, x0, x3
    add sp, sp, 32
    ret

// pack_rgba8(x0=dst_rgb24, x1=src_rgba_or_bgra, w2=width, w3=height,
//            w4=src_row_pitch, w5=is_bgra (0=RGBA, 1=BGRA), w6=lit_thresh)
//   -> x0 = count of pixels where (R + G + B) > lit_thresh
// Packs strided 32-bit RGBA8/BGRA8 GPU readback framebuffers into tight 24-bit RGB.
align 4
pack_rgba8:
    mov x7, 0                   // lit_count
    mov w9, 0                   // y = 0
    mov x10, x1                 // row_ptr
    cbnz w5, .pr_bgra_y

.pr_rgba_y:
    cmp w9, w3
    b.hs .pr_done
    mov x11, x10                // px ptr
    mov w12, 0                  // x = 0
.pr_rgba_x:
    cmp w12, w2
    b.hs .pr_rgba_ny
    ldrb w13, [x11, 0]          // R
    ldrb w14, [x11, 1]          // G
    ldrb w15, [x11, 2]          // B
    add x11, x11, 4
    strb w13, [x0, 0]
    strb w14, [x0, 1]
    strb w15, [x0, 2]
    add x0, x0, 3
    add w13, w13, w14
    add w13, w13, w15
    cmp w13, w6
    b.le .pr_rgba_nx
    add x7, x7, 1
.pr_rgba_nx:
    add w12, w12, 1
    b .pr_rgba_x
.pr_rgba_ny:
    add x10, x10, w4, uxtw
    add w9, w9, 1
    b .pr_rgba_y

.pr_bgra_y:
    cmp w9, w3
    b.hs .pr_done
    mov x11, x10
    mov w12, 0
.pr_bgra_x:
    cmp w12, w2
    b.hs .pr_bgra_ny
    ldrb w15, [x11, 0]          // B
    ldrb w14, [x11, 1]          // G
    ldrb w13, [x11, 2]          // R
    add x11, x11, 4
    strb w13, [x0, 0]
    strb w14, [x0, 1]
    strb w15, [x0, 2]
    add x0, x0, 3
    add w13, w13, w14
    add w13, w13, w15
    cmp w13, w6
    b.le .pr_bgra_nx
    add x7, x7, 1
.pr_bgra_nx:
    add w12, w12, 1
    b .pr_bgra_x
.pr_bgra_ny:
    add x10, x10, w4, uxtw
    add w9, w9, 1
    b .pr_bgra_y

.pr_done:
    mov x0, x7
    ret

end

elseif_arch x86_64
bits 64

contract write_header
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract pack_rgba8
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 24
    stack_net 0
end

region text, align=16

// write_header(rdi=dst_buf [>=32B], esi=width, edx=height) -> rax=bytes_written
// Formats binary PPM header: "P6\n<width> <height>\n255\n" (no trailing NUL).
align 16
write_header:
    sub rsp, 32
    mov r8, rdi                 // start ptr
    mov r9d, edx                // save height
    mov byte [rdi + 0], 'P'
    mov byte [rdi + 1], '6'
    mov byte [rdi + 2], 10      // '\n'
    add rdi, 3

    // Format width (esi) into stack scratch [rsp+16..rsp+31] backwards
    mov r10d, 10
    lea rcx, [rsp + 32]
    mov eax, esi
.wh_w_lp:
    xor edx, edx
    div r10d
    add dl, '0'
    sub rcx, 1
    mov [rcx], dl
    test eax, eax
    jnz .wh_w_lp
    lea r11, [rsp + 32]
.wh_w_cp:
    mov al, [rcx]
    mov [rdi], al
    add rcx, 1
    add rdi, 1
    cmp rcx, r11
    jb .wh_w_cp

    mov byte [rdi], ' '
    add rdi, 1

    // Format height (r9d)
    lea rcx, [rsp + 32]
    mov eax, r9d
.wh_h_lp:
    xor edx, edx
    div r10d
    add dl, '0'
    sub rcx, 1
    mov [rcx], dl
    test eax, eax
    jnz .wh_h_lp
    lea r11, [rsp + 32]
.wh_h_cp:
    mov al, [rcx]
    mov [rdi], al
    add rcx, 1
    add rdi, 1
    cmp rcx, r11
    jb .wh_h_cp

    mov byte [rdi + 0], 10
    mov byte [rdi + 1], '2'
    mov byte [rdi + 2], '5'
    mov byte [rdi + 3], '5'
    mov byte [rdi + 4], 10
    add rdi, 5

    mov rax, rdi
    sub rax, r8
    add rsp, 32
    ret

// pack_rgba8(rdi=dst_rgb24, rsi=src_rgba_or_bgra, edx=width, ecx=height,
//            r8d=src_row_pitch, r9d=is_bgra (0=RGBA, 1=BGRA), [rsp+8]=lit_thresh)
//   -> rax = count of pixels where (R + G + B) > lit_thresh
// Packs strided 32-bit RGBA8/BGRA8 GPU readback framebuffers into tight 24-bit RGB.
align 16
pack_rgba8:
    mov eax, r9d                // eax = is_bgra
    mov r9d, [rsp + 8]          // r9d = lit_thresh (7th SysV arg)
    push rbx
    push r12
    push r13
    mov r8d, r8d                // zero-extend src_row_pitch to 64-bit
    xor r10, r10                // lit_count = 0
    test ecx, ecx
    jz .pr_done
    test edx, edx
    jz .pr_done
    test eax, eax
    jnz .pr_bgra_y

.pr_rgba_y:
    mov r11, rsi                // px_ptr = row_ptr
    mov ebx, edx                // x_rem = width
.pr_rgba_x:
    movzx eax, byte [r11 + 0]   // R
    movzx r12d, byte [r11 + 1]  // G
    movzx r13d, byte [r11 + 2]  // B
    add r11, 4
    mov [rdi + 0], al
    mov [rdi + 1], r12b
    mov [rdi + 2], r13b
    add rdi, 3
    add eax, r12d
    add eax, r13d
    cmp eax, r9d
    jle .pr_rgba_nx
    add r10, 1
.pr_rgba_nx:
    sub ebx, 1
    jnz .pr_rgba_x
    add rsi, r8
    sub ecx, 1
    jnz .pr_rgba_y
    jmp .pr_done

.pr_bgra_y:
    mov r11, rsi                // px_ptr = row_ptr
    mov ebx, edx                // x_rem = width
.pr_bgra_x:
    movzx r13d, byte [r11 + 0]  // B
    movzx r12d, byte [r11 + 1]  // G
    movzx eax, byte [r11 + 2]   // R
    add r11, 4
    mov [rdi + 0], al
    mov [rdi + 1], r12b
    mov [rdi + 2], r13b
    add rdi, 3
    add eax, r12d
    add eax, r13d
    cmp eax, r9d
    jle .pr_bgra_nx
    add r10, 1
.pr_bgra_nx:
    sub ebx, 1
    jnz .pr_bgra_x
    add rsi, r8
    sub ecx, 1
    jnz .pr_bgra_y

.pr_done:
    mov rax, r10
    pop r13
    pop r12
    pop rbx
    ret

end

end
