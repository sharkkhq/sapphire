// tools/defogger/ui/term.asm — Layer 1: Freestanding Double-Buffered Cell Grid, Diff Emitter & Input Parser
// Zero OS calls, zero heap allocations, 0 bytes emitted on import.
// Supports truecolor (24-bit SGR) + xterm-256 fallback, UTF-8 box/sparkline glyphs,
// row-level damage tracking, SGR 1006 mouse, and bracketed paste input parsing.

if_arch x86_64
else
    assert 0
end

bits 64

// ---- Color & Attribute Constants ----
COLOR_DEFAULT        = 0xFF000000
COLOR_MODE_TRUECOLOR = 0
COLOR_MODE_256       = 1
CH_WIDE_CONT         = 0xFFFFFFFF   // continuation cell for 2-column wide character

ATTR_BOLD            = 0x0001
ATTR_DIM             = 0x0002
ATTR_ITALIC          = 0x0004
ATTR_UNDERLINE       = 0x0008
ATTR_REVERSE         = 0x0010

// ---- Theme Palette (24-bit RGB, mapped deterministically in 256-color mode) ----
COL_BG               = 0x0011141A
COL_BG_ALT           = 0x00181D26
COL_BG_SEL           = 0x0024344D
COL_BG_BAR           = 0x001B2230
COL_FG               = 0x00D8DEE9
COL_FG_DIM           = 0x006C7A89
COL_FG_ACCENT        = 0x0088C0D0
COL_FG_TITLE         = 0x0081A1C1
COL_FG_ACTIVE        = 0x00ECEFF4
COL_FG_WARN          = 0x00EBCB8B
COL_FG_ERR           = 0x00BF616A
COL_FG_OK            = 0x00A3BE8C
COL_FG_MAG           = 0x00B48EAD
COL_BORDER           = 0x003B4252
COL_BORDER_ACT       = 0x0088C0D0

// ---- Unicode Box Drawing & Block Codepoints ----
CP_BOX_H             = 0x2500   // ─
CP_BOX_V             = 0x2502   // │
CP_BOX_TL            = 0x250C   // ┌
CP_BOX_TR            = 0x2510   // ┐
CP_BOX_BL            = 0x2514   // └
CP_BOX_BR            = 0x2518   // ┘
CP_BOX_LT            = 0x251C   // ├
CP_BOX_RT            = 0x2524   // ┤
CP_BOX_TT            = 0x252C   // ┬
CP_BOX_BT            = 0x2534   // ┴
CP_BOX_X             = 0x253C   // ┼
CP_DBL_H             = 0x2550   // ═
CP_DBL_V             = 0x2551   // ║
CP_DBL_TL            = 0x2554   // ╔
CP_DBL_TR            = 0x2557   // ╗
CP_DBL_BL            = 0x255A   // ╚
CP_DBL_BR            = 0x255D   // ╝
CP_ARROW_R           = 0x25BA   // ►
CP_BLK_1             = 0x2581   // ▁
CP_BLK_8             = 0x2588   // █

// ---- Key & Input Event Constants ----
KEY_NONE             = 0
KEY_CHAR             = 1
KEY_SPECIAL          = 2
KEY_MOUSE            = 3
KEY_PASTE            = 4
KEY_RESIZE           = 5

MOD_SHIFT            = 1
MOD_ALT              = 2
MOD_CTRL             = 4

SP_UP                = 1
SP_DOWN              = 2
SP_LEFT              = 3
SP_RIGHT             = 4
SP_HOME              = 5
SP_END               = 6
SP_PGUP              = 7
SP_PGDN              = 8
SP_TAB               = 9
SP_BTAB              = 10
SP_ENTER             = 11
SP_ESC               = 12
SP_BS                = 13
SP_DEL               = 14

// ---- Structures ----
struct Cell
    ch:    u32      // +0  Unicode codepoint
    fg:    u32      // +4  0x00RRGGBB or COLOR_DEFAULT
    bg:    u32      // +8  0x00RRGGBB or COLOR_DEFAULT
    attrs: u16      // +12 ATTR_* bitmask
    pad:   u16      // +14
end
assert Cell.SIZE == 16

struct TermGrid
    front_buf:      u64     // +0  Cell[max_cols * max_rows]
    back_buf:       u64     // +8  Cell[max_cols * max_rows]
    row_dirty:      u64     // +16 u8[max_rows]
    cols:           u32     // +24 active width
    rows:           u32     // +28 active height
    max_cols:       u32     // +32 buffer capacity width
    max_rows:       u32     // +36 buffer capacity height
    color_mode:     u32     // +40 COLOR_MODE_TRUECOLOR or COLOR_MODE_256
    full_redraw:    u32     // +44 1 = repaint entire grid
    cursor_x:       u32     // +48 logical cursor X (0-based)
    cursor_y:       u32     // +52 logical cursor Y (0-based)
    cursor_visible: u32     // +56 1 = show terminal cursor after flush
    pad0:           u32     // +60
    last_diff_cells: u64    // +64 telemetry: cells emitted in last flush
    last_diff_bytes: u64    // +72 telemetry: bytes emitted in last flush
end
assert TermGrid.SIZE == 80

struct KeyEvent
    kind:          u32      // +0  KEY_*
    code:          u32      // +4  ASCII/Unicode char or SP_*
    mods:          u32      // +8  MOD_*
    mouse_btn:     u32      // +12 SGR mouse button code
    mouse_x:       u16      // +16 0-based column
    mouse_y:       u16      // +18 0-based row
    mouse_release: u8       // +20 1 if 'm' release, 0 if 'M' press
    pad0:          u8       // +21
    pad1:          u16      // +22
end
assert KeyEvent.SIZE == 24

// ---- Contracts ----
contract term_grid_init
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract term_grid_resize
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract term_grid_clear
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract term_put_cell
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract term_put_cell_attr
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract term_char_width
    inputs    rdi
    outputs   rax
    clobbers  rsi, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract term_put_str
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract term_fill_rect
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract term_rgb_to_256
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, r8, r9, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract term_emit_u32
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, r8, r9, r10, r11, flags
    stack_max 32
    stack_net 0
end

contract term_emit_utf8
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, r8, flags
    stack_max 0
    stack_net 0
end

contract term_diff_flush
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 192
    stack_net 0
end

contract term_parse_input
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

region text, align=16

// term_grid_init(rdi=TermGrid*, rsi=front, rdx=back, rcx=row_dirty, r8=max_cols, r9=max_rows)
term_grid_init:
    mov qword [rdi + TermGrid.front_buf], rsi
    mov qword [rdi + TermGrid.back_buf], rdx
    mov qword [rdi + TermGrid.row_dirty], rcx
    mov dword [rdi + TermGrid.cols], r8d
    mov dword [rdi + TermGrid.rows], r9d
    mov dword [rdi + TermGrid.max_cols], r8d
    mov dword [rdi + TermGrid.max_rows], r9d
    mov dword [rdi + TermGrid.color_mode], COLOR_MODE_TRUECOLOR
    mov dword [rdi + TermGrid.full_redraw], 1
    mov dword [rdi + TermGrid.cursor_x], 0
    mov dword [rdi + TermGrid.cursor_y], 0
    mov dword [rdi + TermGrid.cursor_visible], 0
    mov dword [rdi + TermGrid.pad0], 0
    mov qword [rdi + TermGrid.last_diff_cells], 0
    mov qword [rdi + TermGrid.last_diff_bytes], 0
    // Mark all rows dirty and invalidate front buffer
    xor eax, eax
.tgi_dirty:
    cmp eax, r9d
    jae .tgi_done
    mov byte [rcx + rax], 1
    inc eax
    jmp .tgi_dirty
.tgi_done:
    ret

// term_grid_resize(rdi=TermGrid*, rsi=cols, rdx=rows)
term_grid_resize:
    mov r8d, dword [rdi + TermGrid.max_cols]
    mov r9d, dword [rdi + TermGrid.max_rows]
    cmp esi, 1
    jae .tgr_c1
    mov esi, 1
.tgr_c1:
    cmp esi, r8d
    jbe .tgr_c2
    mov esi, r8d
.tgr_c2:
    cmp edx, 1
    jae .tgr_r1
    mov edx, 1
.tgr_r1:
    cmp edx, r9d
    jbe .tgr_r2
    mov edx, r9d
.tgr_r2:
    mov dword [rdi + TermGrid.cols], esi
    mov dword [rdi + TermGrid.rows], edx
    mov dword [rdi + TermGrid.full_redraw], 1
    // Mark all rows dirty
    mov r10, qword [rdi + TermGrid.row_dirty]
    xor eax, eax
.tgr_dl:
    cmp eax, edx
    jae .tgr_clr
    mov byte [r10 + rax], 1
    inc eax
    jmp .tgr_dl
.tgr_clr:
    // Clear front_buf to sentinel (ch=0xFFFFFFFF) so diff emits everything
    mov eax, esi
    imul eax, edx
    mov r10, qword [rdi + TermGrid.front_buf]
    mov r11, qword [rdi + TermGrid.back_buf]
    xor ecx, ecx
.tgr_cl:
    cmp ecx, eax
    jae .tgr_done
    mov dword [r10 + Cell.ch], 0xFFFFFFFF
    mov dword [r10 + Cell.fg], COLOR_DEFAULT
    mov dword [r10 + Cell.bg], COLOR_DEFAULT
    mov dword [r10 + Cell.attrs], 0
    mov dword [r11 + Cell.ch], ' '
    mov dword [r11 + Cell.fg], COL_FG
    mov dword [r11 + Cell.bg], COL_BG
    mov dword [r11 + Cell.attrs], 0
    add r10, Cell.SIZE
    add r11, Cell.SIZE
    inc ecx
    jmp .tgr_cl
.tgr_done:
    ret

// term_grid_clear(rdi=TermGrid*, rsi=fg, rdx=bg)
term_grid_clear:
    mov r8d, dword [rdi + TermGrid.cols]
    mov r9d, dword [rdi + TermGrid.rows]
    mov eax, r8d
    imul eax, r9d
    mov r10, qword [rdi + TermGrid.back_buf]
    xor ecx, ecx
.tgc_lp:
    cmp ecx, eax
    jae .tgc_dirty
    mov dword [r10 + Cell.ch], ' '
    mov dword [r10 + Cell.fg], esi
    mov dword [r10 + Cell.bg], edx
    mov dword [r10 + Cell.attrs], 0
    add r10, Cell.SIZE
    inc ecx
    jmp .tgc_lp
.tgc_dirty:
    mov r10, qword [rdi + TermGrid.row_dirty]
    xor ecx, ecx
.tgc_dl:
    cmp ecx, r9d
    jae .tgc_done
    mov byte [r10 + rcx], 1
    inc ecx
    jmp .tgc_dl
.tgc_done:
    ret

// term_put_cell(rdi=TermGrid*, rsi=x, rdx=y, rcx=ch, r8=fg, r9=bg)  (attrs=0)
term_put_cell:
    cmp esi, dword [rdi + TermGrid.cols]
    jae .tpc_ret
    cmp edx, dword [rdi + TermGrid.rows]
    jae .tpc_ret
    mov eax, edx
    imul eax, dword [rdi + TermGrid.cols]
    add eax, esi
    shl rax, 4
    mov r10, qword [rdi + TermGrid.back_buf]
    add r10, rax
    mov dword [r10 + Cell.ch], ecx
    mov dword [r10 + Cell.fg], r8d
    mov dword [r10 + Cell.bg], r9d
    mov dword [r10 + Cell.attrs], 0
    mov r11, qword [rdi + TermGrid.row_dirty]
    mov byte [r11 + rdx], 1
.tpc_ret:
    ret

// term_put_cell_attr(rdi=TermGrid*, rsi=x, rdx=y, rcx=ch, r8=fg, r9=bg_and_attrs)
// Packed r9: low 32 bits = bg, high 16 bits (bits 32..47) = attrs
term_put_cell_attr:
    cmp esi, dword [rdi + TermGrid.cols]
    jae .tpca_ret
    cmp edx, dword [rdi + TermGrid.rows]
    jae .tpca_ret
    mov eax, edx
    imul eax, dword [rdi + TermGrid.cols]
    add eax, esi
    shl rax, 4
    mov r10, qword [rdi + TermGrid.back_buf]
    add r10, rax
    mov dword [r10 + Cell.ch], ecx
    mov dword [r10 + Cell.fg], r8d
    mov dword [r10 + Cell.bg], r9d
    mov rax, r9
    shr rax, 32
    mov word [r10 + Cell.attrs], ax
    mov word [r10 + Cell.pad], 0
    mov r11, qword [rdi + TermGrid.row_dirty]
    mov byte [r11 + rdx], 1
.tpca_ret:
    ret

// term_put_str(rdi=TermGrid*, rsi=x_y_packed, rdx=str_ptr, rcx=str_len, r8=fg, r9=bg_attrs_maxw)
// Packing to keep SysV 6-reg ABI clean:
//   rsi: low 32 = x, high 32 = y
//   r9:  low 32 = bg, bits 32..47 = attrs, bits 48..63 = max_w (0 => clip at grid.cols)
// Returns rax = number of cells written
term_put_str:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16

    mov r12d, esi                   // x
    mov r13, rsi
    shr r13, 32                     // y
    cmp r13d, dword [rdi + TermGrid.rows]
    jae .tps_zero
    cmp r12d, dword [rdi + TermGrid.cols]
    jae .tps_zero

    mov rax, r9
    shr rax, 48                     // max_w
    test eax, eax
    jnz .tps_has_maxw
    mov eax, dword [rdi + TermGrid.cols]
    sub eax, r12d
.tps_has_maxw:
    mov ebx, dword [rdi + TermGrid.cols]
    sub ebx, r12d
    cmp eax, ebx
    jbe .tps_mw_ok
    mov eax, ebx
.tps_mw_ok:
    mov dword [rsp + 0], eax        // max_w (remaining cols)
    mov rax, r9
    shr rax, 32
    and eax, 0xFFFF
    mov dword [rsp + 4], eax        // attrs

    // Compute starting back_buf cell pointer
    mov eax, r13d
    imul eax, dword [rdi + TermGrid.cols]
    add eax, r12d
    shl rax, 4
    mov r14, qword [rdi + TermGrid.back_buf]
    add r14, rax

    // Mark row dirty
    mov r15, qword [rdi + TermGrid.row_dirty]
    mov byte [r15 + r13], 1

    xor r15d, r15d                  // cells written
    xor r10d, r10d                  // byte index in str
.tps_lp:
    cmp r10, rcx
    jae .tps_done
    cmp r15d, dword [rsp + 0]
    jae .tps_done
    movzx eax, byte [rdx + r10]
    inc r10
    cmp al, 0x80
    jb .tps_ascii
    // Full UTF-8 decode (2-, 3-, or 4-byte)
    mov r11d, eax
    and r11d, 0xE0
    cmp r11d, 0xC0
    je .tps_u2
    mov r11d, eax
    and r11d, 0xF0
    cmp r11d, 0xE0
    je .tps_u3
    mov r11d, eax
    and r11d, 0xF8
    cmp r11d, 0xF0
    je .tps_u4
    mov eax, '?'
    jmp .tps_store
.tps_u2:
    cmp r10, rcx
    jae .tps_done
    and eax, 0x1F
    shl eax, 6
    movzx r11d, byte [rdx + r10]
    inc r10
    and r11d, 0x3F
    or eax, r11d
    jmp .tps_store
.tps_u3:
    lea r11, [r10 + 1]
    cmp r11, rcx
    jae .tps_done
    and eax, 0x0F
    shl eax, 12
    movzx r11d, byte [rdx + r10]
    and r11d, 0x3F
    shl r11d, 6
    or eax, r11d
    movzx r11d, byte [rdx + r10 + 1]
    and r11d, 0x3F
    or eax, r11d
    add r10, 2
    jmp .tps_store
.tps_u4:
    lea r11, [r10 + 2]
    cmp r11, rcx
    jae .tps_done
    and eax, 0x07
    shl eax, 18
    movzx r11d, byte [rdx + r10]
    and r11d, 0x3F
    shl r11d, 12
    or eax, r11d
    movzx r11d, byte [rdx + r10 + 1]
    and r11d, 0x3F
    shl r11d, 6
    or eax, r11d
    movzx r11d, byte [rdx + r10 + 2]
    and r11d, 0x3F
    or eax, r11d
    add r10, 3
    jmp .tps_store
.tps_ascii:
    cmp al, 0x20
    jae .tps_store_w1
    mov eax, ' '                    // sanitize control chars
    jmp .tps_store_w1
.tps_store:
    // Determine display column width (0, 1, or 2) via compact wcwidth table
    mov ebx, eax                    // save codepoint
    mov qword [rsp + 8], r10        // save byte index
    mov edi, ebx
    call term_char_width
    mov r10, qword [rsp + 8]
    test eax, eax
    jz .tps_lp                      // zero-width combining/variation mark: skip
    cmp eax, 2
    je .tps_store_w2
    mov eax, ebx
.tps_store_w1:
    mov dword [r14 + Cell.ch], eax
    mov dword [r14 + Cell.fg], r8d
    mov dword [r14 + Cell.bg], r9d
    mov eax, dword [rsp + 4]
    mov word [r14 + Cell.attrs], ax
    mov word [r14 + Cell.pad], 0
    add r14, Cell.SIZE
    inc r15d
    jmp .tps_lp
.tps_store_w2:
    // Wide char needs 2 columns; if only 1 column remains, pad with space and stop
    lea eax, [r15d + 2]
    cmp eax, dword [rsp + 0]
    ja .tps_w2_clip
    mov dword [r14 + Cell.ch], ebx
    mov dword [r14 + Cell.fg], r8d
    mov dword [r14 + Cell.bg], r9d
    mov eax, dword [rsp + 4]
    mov word [r14 + Cell.attrs], ax
    mov word [r14 + Cell.pad], 0
    // Continuation cell at next column
    mov dword [r14 + Cell.SIZE + Cell.ch], CH_WIDE_CONT
    mov dword [r14 + Cell.SIZE + Cell.fg], r8d
    mov dword [r14 + Cell.SIZE + Cell.bg], r9d
    mov word [r14 + Cell.SIZE + Cell.attrs], ax
    mov word [r14 + Cell.SIZE + Cell.pad], 0
    add r14, Cell.SIZE * 2
    add r15d, 2
    jmp .tps_lp
.tps_w2_clip:
    mov dword [r14 + Cell.ch], ' '
    mov dword [r14 + Cell.fg], r8d
    mov dword [r14 + Cell.bg], r9d
    mov eax, dword [rsp + 4]
    mov word [r14 + Cell.attrs], ax
    mov word [r14 + Cell.pad], 0
    add r14, Cell.SIZE
    inc r15d
.tps_done:
    mov rax, r15
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.tps_zero:
    xor eax, eax
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// term_fill_rect(rdi=TermGrid*, rsi=x_y_packed, rdx=w_h_packed, rcx=ch, r8=fg, r9=bg_attrs)
//   rsi: low 32 = x, high 32 = y
//   rdx: low 32 = w, high 32 = h
//   r9:  low 32 = bg, bits 32..47 = attrs
term_fill_rect:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12d, esi                   // x
    mov r13, rsi
    shr r13, 32                     // y
    mov r14d, edx                   // w
    mov r15, rdx
    shr r15, 32                     // h

    mov eax, dword [rdi + TermGrid.cols]
    cmp r12d, eax
    jae .tfr_done
    sub eax, r12d
    cmp r14d, eax
    jbe .tfr_w_ok
    mov r14d, eax
.tfr_w_ok:
    mov eax, dword [rdi + TermGrid.rows]
    cmp r13d, eax
    jae .tfr_done
    sub eax, r13d
    cmp r15d, eax
    jbe .tfr_h_ok
    mov r15d, eax
.tfr_h_ok:
    test r14d, r14d
    jz .tfr_done
    test r15d, r15d
    jz .tfr_done

    mov rbx, r9
    shr rbx, 32                     // attrs in bx
    xor r10d, r10d                  // dy
.tfr_yloop:
    cmp r10d, r15d
    jae .tfr_done
    lea eax, [r13d + r10d]          // row = y + dy
    mov r11, qword [rdi + TermGrid.row_dirty]
    mov byte [r11 + rax], 1
    imul eax, dword [rdi + TermGrid.cols]
    add eax, r12d
    shl rax, 4
    mov r11, qword [rdi + TermGrid.back_buf]
    add r11, rax
    xor edx, edx                    // dx
.tfr_xloop:
    cmp edx, r14d
    jae .tfr_ynext
    mov dword [r11 + Cell.ch], ecx
    mov dword [r11 + Cell.fg], r8d
    mov dword [r11 + Cell.bg], r9d
    mov word [r11 + Cell.attrs], bx
    mov word [r11 + Cell.pad], 0
    add r11, Cell.SIZE
    inc edx
    jmp .tfr_xloop
.tfr_ynext:
    inc r10d
    jmp .tfr_yloop
.tfr_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// term_rgb_to_256(rdi=rgb 0x00RRGGBB) -> rax=xterm 256 color index (16..255)
term_rgb_to_256:
    mov eax, edi
    shr eax, 16
    and eax, 0xFF                   // r
    mov ecx, edi
    shr ecx, 8
    and ecx, 0xFF                   // g
    mov edx, edi
    and edx, 0xFF                   // b
    // Check if near grayscale (r == g && g == b)
    cmp eax, ecx
    jne .c256_cube
    cmp ecx, edx
    jne .c256_cube
    cmp eax, 8
    jb .c256_blk
    cmp eax, 248
    ja .c256_wht
    // 232 + ((r - 8) * 24) / 247
    sub eax, 8
    imul eax, 24
    mov r8d, 247
    xor edx, edx
    div r8d
    add eax, 232
    ret
.c256_blk:
    mov eax, 16
    ret
.c256_wht:
    mov eax, 231
    ret
.c256_cube:
    // r6 = (r * 5) / 255, g6 = (g * 5) / 255, b6 = (b * 5) / 255
    imul r8d, eax, 5
    mov eax, r8d
    mov r9d, 255
    xor edx, edx
    div r9d
    mov r10d, eax                   // r6
    imul eax, ecx, 5
    xor edx, edx
    div r9d
    mov r11d, eax                   // g6
    mov eax, edi
    and eax, 0xFF
    imul eax, 5
    xor edx, edx
    div r9d                         // b6 in eax
    imul r10d, 36
    imul r11d, 6
    add eax, r10d
    add eax, r11d
    add eax, 16
    ret

// term_emit_u32(rdi=buf, rsi=pos, rdx=cap, rcx=val) -> rax=new_pos
term_emit_u32:
    sub rsp, 24
    mov r10, rdx                    // save cap
    mov eax, ecx
    xor r8d, r8d                    // digit count
    mov r9d, 10
.eu_div:
    xor edx, edx
    div r9d
    add dl, '0'
    mov byte [rsp + r8], dl
    inc r8d
    test eax, eax
    jnz .eu_div
.eu_out:
    test r8d, r8d
    jz .eu_done
    dec r8d
    cmp rsi, r10
    jae .eu_done
    mov al, byte [rsp + r8]
    mov byte [rdi + rsi], al
    inc rsi
    jmp .eu_out
.eu_done:
    mov rax, rsi
    add rsp, 24
    ret

// term_emit_utf8(rdi=buf, rsi=pos, rdx=cap, rcx=codepoint) -> rax=new_pos
term_emit_utf8:
    cmp ecx, 0x80
    jae .u8_multi
    cmp rsi, rdx
    jae .u8_done
    mov byte [rdi + rsi], cl
    inc rsi
    mov rax, rsi
    ret
.u8_multi:
    cmp ecx, 0x800
    jae .u8_3
    lea r8, [rsi + 2]
    cmp r8, rdx
    ja .u8_done
    mov eax, ecx
    shr eax, 6
    or eax, 0xC0
    mov byte [rdi + rsi], al
    mov eax, ecx
    and eax, 0x3F
    or eax, 0x80
    mov byte [rdi + rsi + 1], al
    add rsi, 2
    mov rax, rsi
    ret
.u8_3:
    cmp ecx, 0x10000
    jae .u8_4
    lea r8, [rsi + 3]
    cmp r8, rdx
    ja .u8_done
    mov eax, ecx
    shr eax, 12
    or eax, 0xE0
    mov byte [rdi + rsi], al
    mov eax, ecx
    shr eax, 6
    and eax, 0x3F
    or eax, 0x80
    mov byte [rdi + rsi + 1], al
    mov eax, ecx
    and eax, 0x3F
    or eax, 0x80
    mov byte [rdi + rsi + 2], al
    add rsi, 3
    mov rax, rsi
    ret
.u8_4:
    lea r8, [rsi + 4]
    cmp r8, rdx
    ja .u8_done
    mov eax, ecx
    shr eax, 18
    or eax, 0xF0
    mov byte [rdi + rsi], al
    mov eax, ecx
    shr eax, 12
    and eax, 0x3F
    or eax, 0x80
    mov byte [rdi + rsi + 1], al
    mov eax, ecx
    shr eax, 6
    and eax, 0x3F
    or eax, 0x80
    mov byte [rdi + rsi + 2], al
    mov eax, ecx
    and eax, 0x3F
    or eax, 0x80
    mov byte [rdi + rsi + 3], al
    add rsi, 4
.u8_done:
    mov rax, rsi
    ret

// term_diff_flush(rdi=TermGrid*, rsi=out_buf, rdx=out_cap) -> rax=bytes_written
// Emits minimal ANSI CUP + SGR + UTF-8 diff into out_buf for a single write() per frame.
// Copies modified cells from back_buf to front_buf and clears row_dirty + full_redraw.
term_diff_flush:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 104

    // Stack frame layout:
    // [rsp+0]  = grid (TermGrid*)
    // [rsp+8]  = out_buf
    // [rsp+16] = out_cap
    // [rsp+24] = out_pos
    // [rsp+32] = cur_x (i32, -1 = unknown)
    // [rsp+36] = cur_y (i32, -1 = unknown)
    // [rsp+40] = cur_fg (u32, 0xFE000000 = unset sentinel)
    // [rsp+44] = cur_bg (u32, 0xFE000000 = unset sentinel)
    // [rsp+48] = cur_attrs (u32, 0xFFFF = unset sentinel)
    // [rsp+52] = cols
    // [rsp+56] = rows
    // [rsp+60] = full_redraw
    // [rsp+64] = y
    // [rsp+68] = x
    // [rsp+72] = cells_emitted (u64)
    // [rsp+80] = cell_fg (u32)
    // [rsp+84] = cell_bg (u32)
    // [rsp+88] = cell_attrs (u32)
    // [rsp+92] = cell_ch (u32)
    // [rsp+96] = color_mode (u32)

    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], 0
    mov dword [rsp + 32], -1
    mov dword [rsp + 36], -1
    mov dword [rsp + 40], 0xFE000000
    mov dword [rsp + 44], 0xFE000000
    mov dword [rsp + 48], 0xFFFF
    mov eax, dword [rdi + TermGrid.cols]
    mov dword [rsp + 52], eax
    mov eax, dword [rdi + TermGrid.rows]
    mov dword [rsp + 56], eax
    mov eax, dword [rdi + TermGrid.full_redraw]
    mov dword [rsp + 60], eax
    mov eax, dword [rdi + TermGrid.color_mode]
    mov dword [rsp + 96], eax
    mov qword [rsp + 72], 0

    // Always hide cursor during frame diff to avoid flicker: "\x1b[?25l"
    mov rbx, rsi                    // out_buf
    xor r12, r12                      // out_pos
    mov r13, rdx                    // out_cap
    lea rax, [r12 + 6]
    cmp rax, r13
    ja .tdf_y_init
    mov byte [rbx + r12 + 0], 0x1B
    mov byte [rbx + r12 + 1], '['
    mov byte [rbx + r12 + 2], '?'
    mov byte [rbx + r12 + 3], '2'
    mov byte [rbx + r12 + 4], '5'
    mov byte [rbx + r12 + 5], 'l'
    add r12, 6

.tdf_y_init:
    mov dword [rsp + 64], 0         // y = 0
.tdf_y_loop:
    mov eax, dword [rsp + 64]
    cmp eax, dword [rsp + 56]
    jae .tdf_finish

    // Check row_dirty[y] unless full_redraw
    mov rdi, qword [rsp + 0]
    cmp dword [rsp + 60], 0
    jne .tdf_row_go
    mov rcx, qword [rdi + TermGrid.row_dirty]
    cmp byte [rcx + rax], 0
    je .tdf_y_next

.tdf_row_go:
    // Clear row_dirty[y]
    mov rcx, qword [rdi + TermGrid.row_dirty]
    mov byte [rcx + rax], 0

    // Compute row base pointers: r14 = back_row, r15 = front_row
    imul eax, dword [rsp + 52]
    shl rax, 4
    mov r14, qword [rdi + TermGrid.back_buf]
    add r14, rax
    mov r15, qword [rdi + TermGrid.front_buf]
    add r15, rax

    mov dword [rsp + 68], 0         // x = 0
.tdf_x_loop:
    mov eax, dword [rsp + 68]
    cmp eax, dword [rsp + 52]
    jae .tdf_y_next

    // Compare 16 bytes of back vs front
    mov r8, qword [r14 + 0]
    mov r9, qword [r14 + 8]
    cmp dword [rsp + 60], 0
    jne .tdf_emit_cell
    cmp r8, qword [r15 + 0]
    jne .tdf_emit_cell
    cmp r9, qword [r15 + 8]
    je .tdf_x_next

.tdf_emit_cell:
    // Commit back -> front
    mov qword [r15 + 0], r8
    mov qword [r15 + 8], r9

    // Skip continuation cell of a 2-column wide character (preceding wide glyph fills it)
    mov eax, dword [r14 + Cell.ch]
    cmp eax, CH_WIDE_CONT
    je .tdf_x_next

    inc qword [rsp + 72]

    // Unpack cell fields
    mov dword [rsp + 92], eax
    mov eax, dword [r14 + Cell.fg]
    mov dword [rsp + 80], eax
    mov eax, dword [r14 + Cell.bg]
    mov dword [rsp + 84], eax
    movzx eax, word [r14 + Cell.attrs]
    mov dword [rsp + 88], eax

    // Check if cursor needs CUP (\x1b[row;colH)
    mov eax, dword [rsp + 68]
    cmp eax, dword [rsp + 32]
    jne .tdf_cup
    mov eax, dword [rsp + 64]
    cmp eax, dword [rsp + 36]
    je .tdf_sgr_chk

.tdf_cup:
    lea rax, [r12 + 2]
    cmp rax, r13
    ja .tdf_sgr_chk
    mov byte [rbx + r12 + 0], 0x1B
    mov byte [rbx + r12 + 1], '['
    add r12, 2
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, dword [rsp + 64]
    inc ecx                         // 1-based row
    call term_emit_u32
    mov r12, rax
    cmp r12, r13
    jae .tdf_cup_end
    mov byte [rbx + r12], ';'
    inc r12
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, dword [rsp + 68]
    inc ecx                         // 1-based col
    call term_emit_u32
    mov r12, rax
    cmp r12, r13
    jae .tdf_cup_end
    mov byte [rbx + r12], 'H'
    inc r12
.tdf_cup_end:
    mov eax, dword [rsp + 68]
    mov dword [rsp + 32], eax
    mov eax, dword [rsp + 64]
    mov dword [rsp + 36], eax

.tdf_sgr_chk:
    // Check if attrs, fg, or bg changed
    mov eax, dword [rsp + 88]
    cmp eax, dword [rsp + 48]
    jne .tdf_sgr_emit
    mov eax, dword [rsp + 80]
    cmp eax, dword [rsp + 40]
    jne .tdf_sgr_fg_only
    mov eax, dword [rsp + 84]
    cmp eax, dword [rsp + 44]
    jne .tdf_sgr_bg_only
    jmp .tdf_char_emit

.tdf_sgr_emit:
    // Reset SGR ("\x1b[0") and re-apply attrs + force fg/bg update
    lea rax, [r12 + 4]
    cmp rax, r13
    ja .tdf_char_emit
    mov byte [rbx + r12 + 0], 0x1B
    mov byte [rbx + r12 + 1], '['
    mov byte [rbx + r12 + 2], '0'
    add r12, 3
    mov ebp, dword [rsp + 88]
    test ebp, ATTR_BOLD
    jz .tdf_a_dim
    lea rax, [r12 + 2]
    cmp rax, r13
    ja .tdf_a_end
    mov byte [rbx + r12 + 0], ';'
    mov byte [rbx + r12 + 1], '1'
    add r12, 2
.tdf_a_dim:
    test ebp, ATTR_DIM
    jz .tdf_a_it
    lea rax, [r12 + 2]
    cmp rax, r13
    ja .tdf_a_end
    mov byte [rbx + r12 + 0], ';'
    mov byte [rbx + r12 + 1], '2'
    add r12, 2
.tdf_a_it:
    test ebp, ATTR_ITALIC
    jz .tdf_a_ul
    lea rax, [r12 + 2]
    cmp rax, r13
    ja .tdf_a_end
    mov byte [rbx + r12 + 0], ';'
    mov byte [rbx + r12 + 1], '3'
    add r12, 2
.tdf_a_ul:
    test ebp, ATTR_UNDERLINE
    jz .tdf_a_rev
    lea rax, [r12 + 2]
    cmp rax, r13
    ja .tdf_a_end
    mov byte [rbx + r12 + 0], ';'
    mov byte [rbx + r12 + 1], '4'
    add r12, 2
.tdf_a_rev:
    test ebp, ATTR_REVERSE
    jz .tdf_a_end
    lea rax, [r12 + 2]
    cmp rax, r13
    ja .tdf_a_end
    mov byte [rbx + r12 + 0], ';'
    mov byte [rbx + r12 + 1], '7'
    add r12, 2
.tdf_a_end:
    cmp r12, r13
    jae .tdf_a_done
    mov byte [rbx + r12], 'm'
    inc r12
.tdf_a_done:
    mov dword [rsp + 48], ebp
    // Reset tracked fg/bg to COLOR_DEFAULT because \x1b[0m reset them
    mov dword [rsp + 40], COLOR_DEFAULT
    mov dword [rsp + 44], COLOR_DEFAULT

.tdf_sgr_fg_only:
    mov ebp, dword [rsp + 80]
    cmp ebp, dword [rsp + 40]
    je .tdf_sgr_bg_only
    mov dword [rsp + 40], ebp
    cmp ebp, COLOR_DEFAULT
    jne .tdf_fg_col
    lea rax, [r12 + 5]
    cmp rax, r13
    ja .tdf_sgr_bg_only
    mov byte [rbx + r12 + 0], 0x1B
    mov byte [rbx + r12 + 1], '['
    mov byte [rbx + r12 + 2], '3'
    mov byte [rbx + r12 + 3], '9'
    mov byte [rbx + r12 + 4], 'm'
    add r12, 5
    jmp .tdf_sgr_bg_only
.tdf_fg_col:
    cmp dword [rsp + 96], COLOR_MODE_256
    je .tdf_fg_256
    // Truecolor: \x1b[38;2;R;G;Bm
    lea rax, [r12 + 7]
    cmp rax, r13
    ja .tdf_sgr_bg_only
    mov byte [rbx + r12 + 0], 0x1B
    mov byte [rbx + r12 + 1], '['
    mov byte [rbx + r12 + 2], '3'
    mov byte [rbx + r12 + 3], '8'
    mov byte [rbx + r12 + 4], ';'
    mov byte [rbx + r12 + 5], '2'
    mov byte [rbx + r12 + 6], ';'
    add r12, 7
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, ebp
    shr ecx, 16
    and ecx, 0xFF
    call term_emit_u32
    mov r12, rax
    cmp r12, r13
    jae .tdf_sgr_bg_only
    mov byte [rbx + r12], ';'
    inc r12
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, ebp
    shr ecx, 8
    and ecx, 0xFF
    call term_emit_u32
    mov r12, rax
    cmp r12, r13
    jae .tdf_sgr_bg_only
    mov byte [rbx + r12], ';'
    inc r12
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, ebp
    and ecx, 0xFF
    call term_emit_u32
    mov r12, rax
    cmp r12, r13
    jae .tdf_sgr_bg_only
    mov byte [rbx + r12], 'm'
    inc r12
    jmp .tdf_sgr_bg_only
.tdf_fg_256:
    lea rax, [r12 + 7]
    cmp rax, r13
    ja .tdf_sgr_bg_only
    mov byte [rbx + r12 + 0], 0x1B
    mov byte [rbx + r12 + 1], '['
    mov byte [rbx + r12 + 2], '3'
    mov byte [rbx + r12 + 3], '8'
    mov byte [rbx + r12 + 4], ';'
    mov byte [rbx + r12 + 5], '5'
    mov byte [rbx + r12 + 6], ';'
    add r12, 7
    mov edi, ebp
    call term_rgb_to_256
    mov ecx, eax
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call term_emit_u32
    mov r12, rax
    cmp r12, r13
    jae .tdf_sgr_bg_only
    mov byte [rbx + r12], 'm'
    inc r12

.tdf_sgr_bg_only:
    mov ebp, dword [rsp + 84]
    cmp ebp, dword [rsp + 44]
    je .tdf_char_emit
    mov dword [rsp + 44], ebp
    cmp ebp, COLOR_DEFAULT
    jne .tdf_bg_col
    lea rax, [r12 + 5]
    cmp rax, r13
    ja .tdf_char_emit
    mov byte [rbx + r12 + 0], 0x1B
    mov byte [rbx + r12 + 1], '['
    mov byte [rbx + r12 + 2], '4'
    mov byte [rbx + r12 + 3], '9'
    mov byte [rbx + r12 + 4], 'm'
    add r12, 5
    jmp .tdf_char_emit
.tdf_bg_col:
    cmp dword [rsp + 96], COLOR_MODE_256
    je .tdf_bg_256
    // Truecolor: \x1b[48;2;R;G;Bm
    lea rax, [r12 + 7]
    cmp rax, r13
    ja .tdf_char_emit
    mov byte [rbx + r12 + 0], 0x1B
    mov byte [rbx + r12 + 1], '['
    mov byte [rbx + r12 + 2], '4'
    mov byte [rbx + r12 + 3], '8'
    mov byte [rbx + r12 + 4], ';'
    mov byte [rbx + r12 + 5], '2'
    mov byte [rbx + r12 + 6], ';'
    add r12, 7
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, ebp
    shr ecx, 16
    and ecx, 0xFF
    call term_emit_u32
    mov r12, rax
    cmp r12, r13
    jae .tdf_char_emit
    mov byte [rbx + r12], ';'
    inc r12
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, ebp
    shr ecx, 8
    and ecx, 0xFF
    call term_emit_u32
    mov r12, rax
    cmp r12, r13
    jae .tdf_char_emit
    mov byte [rbx + r12], ';'
    inc r12
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, ebp
    and ecx, 0xFF
    call term_emit_u32
    mov r12, rax
    cmp r12, r13
    jae .tdf_char_emit
    mov byte [rbx + r12], 'm'
    inc r12
    jmp .tdf_char_emit
.tdf_bg_256:
    lea rax, [r12 + 7]
    cmp rax, r13
    ja .tdf_char_emit
    mov byte [rbx + r12 + 0], 0x1B
    mov byte [rbx + r12 + 1], '['
    mov byte [rbx + r12 + 2], '4'
    mov byte [rbx + r12 + 3], '8'
    mov byte [rbx + r12 + 4], ';'
    mov byte [rbx + r12 + 5], '5'
    mov byte [rbx + r12 + 6], ';'
    add r12, 7
    mov edi, ebp
    call term_rgb_to_256
    mov ecx, eax
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call term_emit_u32
    mov r12, rax
    cmp r12, r13
    jae .tdf_char_emit
    mov byte [rbx + r12], 'm'
    inc r12

.tdf_char_emit:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, dword [rsp + 92]
    call term_emit_utf8
    mov r12, rax
    // Advance tracked terminal cursor x by display width (1 or 2); invalidate at right margin
    mov edi, dword [rsp + 92]
    call term_char_width
    add eax, dword [rsp + 32]
    cmp eax, dword [rsp + 52]
    jb .tdf_cx_ok
    mov eax, -1
.tdf_cx_ok:
    mov dword [rsp + 32], eax

.tdf_x_next:
    add r14, Cell.SIZE
    add r15, Cell.SIZE
    inc dword [rsp + 68]
    jmp .tdf_x_loop

.tdf_y_next:
    inc dword [rsp + 64]
    jmp .tdf_y_loop

.tdf_finish:
    mov rdi, qword [rsp + 0]
    mov dword [rdi + TermGrid.full_redraw], 0
    mov rax, qword [rsp + 72]
    mov qword [rdi + TermGrid.last_diff_cells], rax

    // If cursor_visible, position cursor and show it: \x1b[row;colH\x1b[?25h
    cmp dword [rdi + TermGrid.cursor_visible], 0
    je .tdf_ret
    lea rax, [r12 + 2]
    cmp rax, r13
    ja .tdf_ret
    mov byte [rbx + r12 + 0], 0x1B
    mov byte [rbx + r12 + 1], '['
    add r12, 2
    mov ecx, dword [rdi + TermGrid.cursor_y]
    inc ecx
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call term_emit_u32
    mov r12, rax
    cmp r12, r13
    jae .tdf_ret
    mov byte [rbx + r12], ';'
    inc r12
    mov rdi, qword [rsp + 0]
    mov ecx, dword [rdi + TermGrid.cursor_x]
    inc ecx
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call term_emit_u32
    mov r12, rax
    lea rax, [r12 + 7]
    cmp rax, r13
    ja .tdf_ret
    mov byte [rbx + r12 + 0], 'H'
    mov byte [rbx + r12 + 1], 0x1B
    mov byte [rbx + r12 + 2], '['
    mov byte [rbx + r12 + 3], '?'
    mov byte [rbx + r12 + 4], '2'
    mov byte [rbx + r12 + 5], '5'
    mov byte [rbx + r12 + 6], 'h'
    add r12, 7

.tdf_ret:
    mov rdi, qword [rsp + 0]
    mov qword [rdi + TermGrid.last_diff_bytes], r12
    mov rax, r12
    add rsp, 104
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// term_parse_input(rdi=buf, rsi=len, rdx=KeyEvent* out) -> rax=bytes_consumed
// Always consumes >= 1 byte when len > 0 so malformed input never stalls the parser.
term_parse_input:
    push rbx
    push r12
    push r13
    push r14

    // Zero KeyEvent (24 bytes)
    xor eax, eax
    mov qword [rdx + 0], rax
    mov qword [rdx + 8], rax
    mov qword [rdx + 16], rax

    test rsi, rsi
    jz .tpi_done

    movzx eax, byte [rdi]
    cmp al, 0x1B
    je .tpi_esc
    cmp al, 0x0D                    // CR -> Enter
    je .tpi_enter
    cmp al, 0x0A                    // LF -> Enter
    je .tpi_enter
    cmp al, 0x09                    // Tab
    je .tpi_tab
    cmp al, 0x7F                    // DEL / Backspace
    je .tpi_bs
    cmp al, 0x08                    // Ctrl-H / Backspace
    je .tpi_bs
    cmp al, 0x20
    jb .tpi_ctrl
    // Printable ASCII or UTF-8 lead byte
    mov dword [rdx + KeyEvent.kind], KEY_CHAR
    mov dword [rdx + KeyEvent.code], eax
    mov eax, 1
    jmp .tpi_done

.tpi_enter:
    mov dword [rdx + KeyEvent.kind], KEY_SPECIAL
    mov dword [rdx + KeyEvent.code], SP_ENTER
    mov eax, 1
    jmp .tpi_done
.tpi_tab:
    mov dword [rdx + KeyEvent.kind], KEY_SPECIAL
    mov dword [rdx + KeyEvent.code], SP_TAB
    mov eax, 1
    jmp .tpi_done
.tpi_bs:
    mov dword [rdx + KeyEvent.kind], KEY_SPECIAL
    mov dword [rdx + KeyEvent.code], SP_BS
    mov eax, 1
    jmp .tpi_done
.tpi_ctrl:
    // Ctrl-A..Z => code = 'a' + (al - 1), mods = MOD_CTRL
    mov dword [rdx + KeyEvent.kind], KEY_CHAR
    add eax, 0x60
    mov dword [rdx + KeyEvent.code], eax
    mov dword [rdx + KeyEvent.mods], MOD_CTRL
    mov eax, 1
    jmp .tpi_done

.tpi_esc:
    cmp rsi, 1
    je .tpi_plain_esc
    movzx ecx, byte [rdi + 1]
    cmp cl, 0x1B
    je .tpi_plain_esc
    cmp cl, '['
    je .tpi_csi
    cmp cl, 'O'
    je .tpi_ss3
    // Alt + char
    mov dword [rdx + KeyEvent.kind], KEY_CHAR
    mov dword [rdx + KeyEvent.code], ecx
    mov dword [rdx + KeyEvent.mods], MOD_ALT
    mov eax, 2
    jmp .tpi_done

.tpi_plain_esc:
    mov dword [rdx + KeyEvent.kind], KEY_SPECIAL
    mov dword [rdx + KeyEvent.code], SP_ESC
    mov eax, 1
    jmp .tpi_done

.tpi_ss3:
    cmp rsi, 3
    jb .tpi_plain_esc
    movzx ecx, byte [rdi + 2]
    mov dword [rdx + KeyEvent.kind], KEY_SPECIAL
    cmp cl, 'A'
    je .tpi_ss3_up
    cmp cl, 'B'
    je .tpi_ss3_dn
    cmp cl, 'C'
    je .tpi_ss3_rt
    cmp cl, 'D'
    je .tpi_ss3_lt
    cmp cl, 'H'
    je .tpi_ss3_home
    cmp cl, 'F'
    je .tpi_ss3_end
    mov dword [rdx + KeyEvent.kind], KEY_NONE
    mov eax, 3
    jmp .tpi_done
.tpi_ss3_up:
    mov dword [rdx + KeyEvent.code], SP_UP
    mov eax, 3
    jmp .tpi_done
.tpi_ss3_dn:
    mov dword [rdx + KeyEvent.code], SP_DOWN
    mov eax, 3
    jmp .tpi_done
.tpi_ss3_rt:
    mov dword [rdx + KeyEvent.code], SP_RIGHT
    mov eax, 3
    jmp .tpi_done
.tpi_ss3_lt:
    mov dword [rdx + KeyEvent.code], SP_LEFT
    mov eax, 3
    jmp .tpi_done
.tpi_ss3_home:
    mov dword [rdx + KeyEvent.code], SP_HOME
    mov eax, 3
    jmp .tpi_done
.tpi_ss3_end:
    mov dword [rdx + KeyEvent.code], SP_END
    mov eax, 3
    jmp .tpi_done

.tpi_csi:
    cmp rsi, 3
    jb .tpi_plain_esc
    movzx ecx, byte [rdi + 2]
    // SGR 1006 mouse: \x1b[<btn;x;yM or m
    cmp cl, '<'
    je .tpi_mouse
    // Scan CSI parameters up to final byte in 0x40..0x7E
    mov r8d, 2                       // index
    xor r9d, r9d                    // p0
    xor r10d, r10d                  // p1
    xor r11d, r11d                  // param_idx (0 or 1)
.tpi_csi_lp:
    cmp r8, rsi
    jae .tpi_csi_trunc
    movzx ecx, byte [rdi + r8]
    inc r8
    cmp cl, ';'
    je .tpi_csi_semi
    cmp cl, '0'
    jb .tpi_csi_chk_fin
    cmp cl, '9'
    ja .tpi_csi_chk_fin
    sub ecx, '0'
    test r11d, r11d
    jnz .tpi_csi_p1
    imul r9d, 10
    add r9d, ecx
    jmp .tpi_csi_lp
.tpi_csi_p1:
    imul r10d, 10
    add r10d, ecx
    jmp .tpi_csi_lp
.tpi_csi_semi:
    inc r11d
    jmp .tpi_csi_lp
.tpi_csi_chk_fin:
    cmp cl, 0x40
    jb .tpi_csi_lp
    cmp cl, 0x7E
    ja .tpi_csi_lp
    // Final byte in cl, consumed length in r8
    mov dword [rdx + KeyEvent.kind], KEY_SPECIAL
    cmp cl, 'A'
    je .tpi_c_up
    cmp cl, 'B'
    je .tpi_c_dn
    cmp cl, 'C'
    je .tpi_c_rt
    cmp cl, 'D'
    je .tpi_c_lt
    cmp cl, 'H'
    je .tpi_c_home
    cmp cl, 'F'
    je .tpi_c_end
    cmp cl, 'Z'
    je .tpi_c_btab
    cmp cl, '~'
    je .tpi_c_tilde
    mov dword [rdx + KeyEvent.kind], KEY_NONE
    mov rax, r8
    jmp .tpi_done

.tpi_c_up:
    mov dword [rdx + KeyEvent.code], SP_UP
    mov rax, r8
    jmp .tpi_done
.tpi_c_dn:
    mov dword [rdx + KeyEvent.code], SP_DOWN
    mov rax, r8
    jmp .tpi_done
.tpi_c_rt:
    mov dword [rdx + KeyEvent.code], SP_RIGHT
    mov rax, r8
    jmp .tpi_done
.tpi_c_lt:
    mov dword [rdx + KeyEvent.code], SP_LEFT
    mov rax, r8
    jmp .tpi_done
.tpi_c_home:
    mov dword [rdx + KeyEvent.code], SP_HOME
    mov rax, r8
    jmp .tpi_done
.tpi_c_end:
    mov dword [rdx + KeyEvent.code], SP_END
    mov rax, r8
    jmp .tpi_done
.tpi_c_btab:
    mov dword [rdx + KeyEvent.code], SP_BTAB
    mov rax, r8
    jmp .tpi_done
.tpi_c_tilde:
    cmp r9d, 1
    je .tpi_c_home
    cmp r9d, 3
    je .tpi_c_del
    cmp r9d, 4
    je .tpi_c_end
    cmp r9d, 5
    je .tpi_c_pgup
    cmp r9d, 6
    je .tpi_c_pgdn
    cmp r9d, 200
    je .tpi_paste_start
    cmp r9d, 201
    je .tpi_paste_end
    mov dword [rdx + KeyEvent.kind], KEY_NONE
    mov rax, r8
    jmp .tpi_done
.tpi_c_del:
    mov dword [rdx + KeyEvent.code], SP_DEL
    mov rax, r8
    jmp .tpi_done
.tpi_c_pgup:
    mov dword [rdx + KeyEvent.code], SP_PGUP
    mov rax, r8
    jmp .tpi_done
.tpi_c_pgdn:
    mov dword [rdx + KeyEvent.code], SP_PGDN
    mov rax, r8
    jmp .tpi_done
.tpi_paste_start:
    mov dword [rdx + KeyEvent.kind], KEY_PASTE
    mov dword [rdx + KeyEvent.code], 1
    mov rax, r8
    jmp .tpi_done
.tpi_paste_end:
    mov dword [rdx + KeyEvent.kind], KEY_PASTE
    mov dword [rdx + KeyEvent.code], 0
    mov rax, r8
    jmp .tpi_done

.tpi_csi_trunc:
    // Malformed / truncated CSI: consume entire incomplete sequence safely
    mov dword [rdx + KeyEvent.kind], KEY_NONE
    mov rax, r8
    jmp .tpi_done

.tpi_mouse:
    // \x1b[<btn;x;yM or m
    mov r8d, 3
    xor r9d, r9d                    // btn
    xor r10d, r10d                  // x
    xor r11d, r11d                  // y
    xor r12d, r12d                  // field idx 0..2
.tpi_m_lp:
    cmp r8, rsi
    jae .tpi_csi_trunc
    movzx ecx, byte [rdi + r8]
    inc r8
    cmp cl, ';'
    je .tpi_m_semi
    cmp cl, 'M'
    je .tpi_m_press
    cmp cl, 'm'
    je .tpi_m_rel
    cmp cl, '0'
    jb .tpi_csi_trunc
    cmp cl, '9'
    ja .tpi_csi_trunc
    sub ecx, '0'
    test r12d, r12d
    jz .tpi_m_f0
    cmp r12d, 1
    je .tpi_m_f1
    imul r11d, 10
    add r11d, ecx
    jmp .tpi_m_lp
.tpi_m_f0:
    imul r9d, 10
    add r9d, ecx
    jmp .tpi_m_lp
.tpi_m_f1:
    imul r10d, 10
    add r10d, ecx
    jmp .tpi_m_lp
.tpi_m_semi:
    inc r12d
    jmp .tpi_m_lp
.tpi_m_press:
    mov byte [rdx + KeyEvent.mouse_release], 0
    jmp .tpi_m_done
.tpi_m_rel:
    mov byte [rdx + KeyEvent.mouse_release], 1
.tpi_m_done:
    mov dword [rdx + KeyEvent.kind], KEY_MOUSE
    mov dword [rdx + KeyEvent.mouse_btn], r9d
    test r10d, r10d
    jz .tpi_mx0
    dec r10d                        // 1-based -> 0-based
.tpi_mx0:
    test r11d, r11d
    jz .tpi_my0
    dec r11d
.tpi_my0:
    mov word [rdx + KeyEvent.mouse_x], r10w
    mov word [rdx + KeyEvent.mouse_y], r11w
    mov rax, r8

.tpi_done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// term_char_width(edi=codepoint) -> eax=display column width (0, 1, or 2)
// Compact East Asian Wide (W/F), Emoji_Presentation, and combining-mark width table.
// Preserves rcx, rdx, r8, r9, rdi; clobbers rax, rsi, r10, r11, flags.
term_char_width:
    cmp edi, 0x80
    jae .tcw_non_ascii
    cmp edi, 0x20
    jb .tcw_w0
    cmp edi, 0x7F
    je .tcw_w0
    mov eax, 1
    ret

.tcw_non_ascii:
    // Combining marks & zero-width format controls
    cmp edi, 0x0300
    jb .tcw_w1
    cmp edi, 0x036F
    jbe .tcw_w0
    cmp edi, 0x1100
    jb .tcw_w1
    cmp edi, 0x200B
    jb .tcw_bsearch
    cmp edi, 0x200F
    jbe .tcw_w0
    cmp edi, 0x202A
    jb .tcw_bsearch
    cmp edi, 0x202E
    jbe .tcw_w0
    cmp edi, 0x20D0
    jb .tcw_bsearch
    cmp edi, 0x20FF
    jbe .tcw_w0
    cmp edi, 0xFE00
    jb .tcw_bsearch
    cmp edi, 0xFE0F
    jbe .tcw_w0
    cmp edi, 0xFE20
    jb .tcw_bsearch
    cmp edi, 0xFE2F
    jbe .tcw_w0
    cmp edi, 0xE0100
    jb .tcw_bsearch
    cmp edi, 0xE01EF
    jbe .tcw_w0

.tcw_bsearch:
    // Binary search sorted [lo, hi] u32 pairs in term_wide_ranges
    lea rsi, [rel term_wide_ranges]
    xor r10d, r10d
    mov r11d, TERM_WIDE_RANGE_COUNT - 1
.tcw_bs_lp:
    cmp r10d, r11d
    jg .tcw_w1
    lea eax, [r10d + r11d]
    shr eax, 1
    cmp edi, dword [rsi + rax * 8]
    jb .tcw_bs_lo
    cmp edi, dword [rsi + rax * 8 + 4]
    ja .tcw_bs_hi
    mov eax, 2
    ret
.tcw_bs_lo:
    lea r11d, [eax - 1]
    jmp .tcw_bs_lp
.tcw_bs_hi:
    lea r10d, [eax + 1]
    jmp .tcw_bs_lp

.tcw_w0:
    xor eax, eax
    ret
.tcw_w1:
    mov eax, 1
    ret

align 8
term_wide_ranges:
    // Sorted inclusive (lo, hi) codepoint ranges of width 2 (East Asian Wide/Fullwidth + Emoji)
    dword 0x01100, 0x0115F  // Hangul Jamo init
    dword 0x0231A, 0x0231B  // Watch, Hourglass
    dword 0x02329, 0x0232A  // Angle brackets
    dword 0x023E9, 0x023EC  // Fast-forward..down
    dword 0x023F0, 0x023F0  // Alarm clock
    dword 0x023F3, 0x023F3  // Hourglass flowing
    dword 0x025FD, 0x025FE  // Medium small squares
    dword 0x02614, 0x02615  // Umbrella, Hot beverage
    dword 0x02648, 0x02653  // Zodiac
    dword 0x0267F, 0x0267F  // Wheelchair
    dword 0x02693, 0x02693  // Anchor
    dword 0x026A1, 0x026A1  // High voltage
    dword 0x026AA, 0x026AB  // Circles
    dword 0x026BD, 0x026BE  // Soccer, Baseball
    dword 0x026C4, 0x026C5  // Snowman, Sun behind cloud
    dword 0x026CE, 0x026CE  // Ophiuchus
    dword 0x026D4, 0x026D4  // No entry
    dword 0x026EA, 0x026EA  // Church
    dword 0x026F2, 0x026F3  // Fountain, Golf
    dword 0x026F5, 0x026F5  // Sailboat
    dword 0x026FA, 0x026FA  // Tent
    dword 0x026FD, 0x026FD  // Fuel pump
    dword 0x02705, 0x02705  // White heavy check mark
    dword 0x0270A, 0x0270B  // Raised fist/hand
    dword 0x02728, 0x02728  // Sparkles
    dword 0x0274C, 0x0274C  // Cross mark
    dword 0x0274E, 0x0274E  // Negative squared cross
    dword 0x02753, 0x02755  // Question/Exclamation ornaments
    dword 0x02757, 0x02757  // Heavy exclamation
    dword 0x02795, 0x02797  // Heavy plus/minus/division
    dword 0x027B0, 0x027B0  // Curly loop
    dword 0x027BF, 0x027BF  // Double curly loop
    dword 0x02B1B, 0x02B1C  // Large squares
    dword 0x02B50, 0x02B50  // White medium star
    dword 0x02B55, 0x02B55  // Heavy large circle
    dword 0x02E80, 0x0303E  // CJK Radicals, Kangxi, Symbols & Punctuation
    dword 0x03041, 0x033FF  // Hiragana, Katakana, Bopomofo, Hangul Compat, CJK Compat
    dword 0x03400, 0x04DBF  // CJK Unified Ideographs Ext A
    dword 0x04E00, 0x09FFF  // CJK Unified Ideographs
    dword 0x0A000, 0x0A4CF  // Yi
    dword 0x0A960, 0x0A97F  // Hangul Jamo Ext-A
    dword 0x0AC00, 0x0D7A3  // Hangul Syllables
    dword 0x0F900, 0x0FAFF  // CJK Compatibility Ideographs
    dword 0x0FE10, 0x0FE19  // Vertical Forms
    dword 0x0FE30, 0x0FE6F  // CJK Compatibility Forms
    dword 0x0FF01, 0x0FF60  // Fullwidth ASCII
    dword 0x0FFE0, 0x0FFE6  // Fullwidth symbols
    dword 0x16FE0, 0x16FFF  // Ideographic Symbols
    dword 0x17000, 0x187FF  // Tangut
    dword 0x1B000, 0x1B2FF  // Kana Supplement
    dword 0x1F004, 0x1F004  // Mahjong red dragon
    dword 0x1F0CF, 0x1F0CF  // Playing card black joker
    dword 0x1F18E, 0x1F18E  // Negative squared AB
    dword 0x1F191, 0x1F19A  // Squared CL..VS
    dword 0x1F1E6, 0x1F1FF  // Regional indicators
    dword 0x1F200, 0x1F2FF  // Enclosed Ideographic Supplement
    dword 0x1F300, 0x1F64F  // Misc Symbols & Pictographs, Emoticons
    dword 0x1F680, 0x1F6FF  // Transport & Map Symbols
    dword 0x1F900, 0x1FAFF  // Supplemental Symbols & Pictographs, Extended-A
    dword 0x20000, 0x2FFFD  // CJK Unified Ideographs Ext B..F
    dword 0x30000, 0x3FFFD  // CJK Unified Ideographs Ext G+
TERM_WIDE_RANGE_COUNT = 61

end
