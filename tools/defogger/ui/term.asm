// tools/defogger/ui/term.asm — Layer 1: Double-Buffered Cell Grid, Diff Emitter & Input Parser
// Delegates ANSI cursor/SGR formatting to std/tui/ansi.hydro, 256-color mapping to std/tui/term.hydro,
// and UTF-8 encoding / Unicode wcwidth to std/unicode.hydro. Zero OS calls, 0 bytes on import.

if_arch x86_64
else
    assert 0
end

bits 64

import "std/tui/ansi.hydro" as ansi
import "std/tui/term.hydro" as sterm
import "std/unicode.hydro" as uni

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
    front_buf:       u64     // +0  Cell[max_cols * max_rows]
    back_buf:        u64     // +8  Cell[max_cols * max_rows]
    row_dirty:       u64     // +16 u8[max_rows]
    cols:            u32     // +24 active width
    rows:            u32     // +28 active height
    max_cols:        u32     // +32 buffer capacity width
    max_rows:        u32     // +36 buffer capacity height
    color_mode:      u32     // +40 COLOR_MODE_TRUECOLOR or COLOR_MODE_256
    full_redraw:     u32     // +44 1 = repaint entire grid
    cursor_x:        u32     // +48 logical cursor X (0-based)
    cursor_y:        u32     // +52 logical cursor Y (0-based)
    cursor_visible:  u32     // +56 1 = show terminal cursor after flush
    pad0:            u32     // +60
    last_diff_cells: u64     // +64 telemetry: cells emitted in last flush
    last_diff_bytes: u64     // +72 telemetry: bytes emitted in last flush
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

contract term_put_cell
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, r10, r11, flags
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

contract _emit_sgr_color
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 48
    stack_net 0
end

contract term_diff_flush
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 224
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

// Emit shared Layer 1 std/ dependencies (pruned automatically by --prune)
emit ansi.text
emit sterm.text
emit uni.rodata
emit uni.text

align 16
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
    mov r10, qword [rdi + TermGrid.row_dirty]
    xor eax, eax
.tgr_dl:
    cmp eax, edx
    jae .tgr_clr
    mov byte [r10 + rax], 1
    inc eax
    jmp .tgr_dl
.tgr_clr:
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

// term_put_str(rdi=TermGrid*, rsi=x_y_packed, rdx=str_ptr, rcx=str_len, r8=fg, r9=bg_attrs_maxw)
//   rsi: low 32 = x, high 32 = y
//   r9:  low 32 = bg, bits 32..47 = attrs, bits 48..63 = max_w (0 => clip at grid.cols)
// Returns rax = number of cells written
term_put_str:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    // [rsp+0]=max_w, [rsp+4]=attrs, [rsp+8]=fg, [rsp+12]=bg, [rsp+16]=str_len; rbp=str_ptr

    mov r12d, esi                   // x
    mov r13, rsi
    shr r13, 32                     // y
    cmp r13d, dword [rdi + TermGrid.rows]
    jae .tps_zero
    cmp r12d, dword [rdi + TermGrid.cols]
    jae .tps_zero

    mov eax, dword [rdi + TermGrid.cols]
    sub eax, r12d                   // rem_cols
    mov r10, r9
    shr r10, 48                     // max_w
    test r10d, r10d
    jz .tps_mw_ok
    cmp r10d, eax
    jae .tps_mw_ok
    mov eax, r10d
.tps_mw_ok:
    mov dword [rsp + 0], eax
    mov rax, r9
    shr rax, 32
    and eax, 0xFFFF
    mov dword [rsp + 4], eax
    mov dword [rsp + 8], r8d
    mov dword [rsp + 12], r9d
    mov rbp, rdx                    // str_ptr
    mov qword [rsp + 16], rcx       // str_len

    mov eax, r13d
    imul eax, dword [rdi + TermGrid.cols]
    add eax, r12d
    shl rax, 4
    mov r14, qword [rdi + TermGrid.back_buf]
    add r14, rax

    mov r15, qword [rdi + TermGrid.row_dirty]
    mov byte [r15 + r13], 1

    xor r15d, r15d                  // cells written
    xor r12d, r12d                  // byte index
.tps_lp:
    mov rcx, qword [rsp + 16]
    cmp r12, rcx
    jae .tps_done
    cmp r15d, dword [rsp + 0]
    jae .tps_done
    movzx eax, byte [rbp + r12]
    inc r12
    cmp al, 0x80
    jb .tps_ascii
    // UTF-8 decode (2-, 3-, or 4-byte)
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
    cmp r12, rcx
    jae .tps_done
    and eax, 0x1F
    shl eax, 6
    movzx r11d, byte [rbp + r12]
    inc r12
    and r11d, 0x3F
    or eax, r11d
    jmp .tps_store
.tps_u3:
    lea r11, [r12 + 1]
    cmp r11, rcx
    jae .tps_done
    and eax, 0x0F
    shl eax, 12
    movzx r11d, byte [rbp + r12]
    and r11d, 0x3F
    shl r11d, 6
    or eax, r11d
    movzx r11d, byte [rbp + r12 + 1]
    and r11d, 0x3F
    or eax, r11d
    add r12, 2
    jmp .tps_store
.tps_u4:
    lea r11, [r12 + 2]
    cmp r11, rcx
    jae .tps_done
    and eax, 0x07
    shl eax, 18
    movzx r11d, byte [rbp + r12]
    and r11d, 0x3F
    shl r11d, 12
    or eax, r11d
    movzx r11d, byte [rbp + r12 + 1]
    and r11d, 0x3F
    shl r11d, 6
    or eax, r11d
    movzx r11d, byte [rbp + r12 + 2]
    and r11d, 0x3F
    or eax, r11d
    add r12, 3
    jmp .tps_store
.tps_ascii:
    cmp al, 0x20
    jae .tps_store_w1
    mov eax, ' '
    jmp .tps_store_w1
.tps_store:
    mov ebx, eax
    mov edi, ebx
    call uni.display_width
    test eax, eax
    jz .tps_lp
    cmp eax, 2
    je .tps_store_w2
    mov eax, ebx
.tps_store_w1:
    mov r8d, dword [rsp + 8]
    mov r9d, dword [rsp + 12]
    mov r10d, dword [rsp + 4]
    mov dword [r14 + Cell.ch], eax
    mov dword [r14 + Cell.fg], r8d
    mov dword [r14 + Cell.bg], r9d
    mov word [r14 + Cell.attrs], r10w
    mov word [r14 + Cell.pad], 0
    add r14, Cell.SIZE
    inc r15d
    jmp .tps_lp
.tps_store_w2:
    mov r8d, dword [rsp + 8]
    mov r9d, dword [rsp + 12]
    mov r10d, dword [rsp + 4]
    lea eax, [r15d + 2]
    cmp eax, dword [rsp + 0]
    ja .tps_w2_clip
    mov dword [r14 + Cell.ch], ebx
    mov dword [r14 + Cell.fg], r8d
    mov dword [r14 + Cell.bg], r9d
    mov word [r14 + Cell.attrs], r10w
    mov word [r14 + Cell.pad], 0
    mov dword [r14 + Cell.SIZE + Cell.ch], CH_WIDE_CONT
    mov dword [r14 + Cell.SIZE + Cell.fg], r8d
    mov dword [r14 + Cell.SIZE + Cell.bg], r9d
    mov word [r14 + Cell.SIZE + Cell.attrs], r10w
    mov word [r14 + Cell.SIZE + Cell.pad], 0
    add r14, Cell.SIZE * 2
    add r15d, 2
    jmp .tps_lp
.tps_w2_clip:
    mov dword [r14 + Cell.ch], ' '
    mov dword [r14 + Cell.fg], r8d
    mov dword [r14 + Cell.bg], r9d
    mov word [r14 + Cell.attrs], r10w
    mov word [r14 + Cell.pad], 0
    inc r15d
.tps_done:
    mov rax, r15
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
.tps_zero:
    xor eax, eax
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// term_fill_rect(rdi=TermGrid*, rsi=x_y_packed, rdx=w_h_packed, rcx=ch, r8=fg, r9=bg_attrs)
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
    shr rbx, 32
    xor r10d, r10d
.tfr_yloop:
    cmp r10d, r15d
    jae .tfr_done
    lea eax, [r13d + r10d]
    mov r11, qword [rdi + TermGrid.row_dirty]
    mov byte [r11 + rax], 1
    imul eax, dword [rdi + TermGrid.cols]
    add eax, r12d
    shl rax, 4
    mov r11, qword [rdi + TermGrid.back_buf]
    add r11, rax
    xor edx, edx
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

// _emit_sgr_color(rdi=buf, rsi=pos, rdx=cap, rcx=color, r8=color_mode, r9=prefix '3'|'4') -> rax=new_pos
_emit_sgr_color:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                    // buf
    mov r12, rsi                    // pos
    mov r13, rdx                    // cap
    mov r14d, r9d                   // prefix ('3' or '4')

    cmp ecx, COLOR_DEFAULT
    jne .esc_col
    lea rax, [r12 + 5]
    cmp rax, r13
    ja .esc_ret
    mov byte [rbx + r12 + 0], 0x1B
    mov byte [rbx + r12 + 1], '['
    mov byte [rbx + r12 + 2], r14b
    mov byte [rbx + r12 + 3], '9'
    mov byte [rbx + r12 + 4], 'm'
    add r12, 5
    jmp .esc_ret

.esc_col:
    cmp r8d, COLOR_MODE_256
    je .esc_256
    // Truecolor: delegate to std/tui/ansi.hydro (fg_rgb / bg_rgb)
    lea rdi, [rbx + r12]
    mov rsi, r13
    sub rsi, r12
    mov edx, ecx
    shr edx, 16
    and edx, 0xFF
    mov r8d, ecx
    and r8d, 0xFF
    shr ecx, 8
    and ecx, 0xFF
    cmp r14b, '3'
    jne .esc_bg_rgb
    call ansi.fg_rgb
    jmp .esc_rgb_add
.esc_bg_rgb:
    call ansi.bg_rgb
.esc_rgb_add:
    test rax, rax
    jle .esc_ret
    add r12, rax
    jmp .esc_ret

.esc_256:
    // 256-color: \x1b[<prefix>8;5;<idx>m (max 11 bytes), using sterm.rgb_to_256
    lea rax, [r12 + 11]
    cmp rax, r13
    ja .esc_ret
    mov edi, ecx
    call sterm.rgb_to_256           // eax = 0..255
    mov byte [rbx + r12 + 0], 0x1B
    mov byte [rbx + r12 + 1], '['
    mov byte [rbx + r12 + 2], r14b
    mov byte [rbx + r12 + 3], '8'
    mov byte [rbx + r12 + 4], ';'
    mov byte [rbx + r12 + 5], '5'
    mov byte [rbx + r12 + 6], ';'
    add r12, 7
    // Format u8 (0..255) in eax
    cmp eax, 100
    jb .esc_u8_lt100
    mov ecx, 100
    xor edx, edx
    div ecx
    add al, '0'
    mov byte [rbx + r12], al
    inc r12
    mov eax, edx
    mov ecx, 10
    xor edx, edx
    div ecx
    add al, '0'
    mov byte [rbx + r12], al
    add dl, '0'
    mov byte [rbx + r12 + 1], dl
    add r12, 2
    jmp .esc_256_m
.esc_u8_lt100:
    cmp eax, 10
    jb .esc_u8_lt10
    mov ecx, 10
    xor edx, edx
    div ecx
    add al, '0'
    mov byte [rbx + r12], al
    add dl, '0'
    mov byte [rbx + r12 + 1], dl
    add r12, 2
    jmp .esc_256_m
.esc_u8_lt10:
    add al, '0'
    mov byte [rbx + r12], al
    inc r12
.esc_256_m:
    mov byte [rbx + r12], 'm'
    inc r12
.esc_ret:
    mov rax, r12
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// term_diff_flush(rdi=TermGrid*, rsi=out_buf, rdx=out_cap) -> rax=bytes_written
// Emits minimal ANSI CUP + SGR + UTF-8 diff into out_buf for a single write() per frame.
term_diff_flush:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 104
    // [rsp+0]=grid, [rsp+8]=out_buf, [rsp+16]=out_cap, [rsp+32]=cur_x, [rsp+36]=cur_y
    // [rsp+40]=cur_fg, [rsp+44]=cur_bg, [rsp+48]=cur_attrs, [rsp+52]=cols, [rsp+56]=rows
    // [rsp+60]=full_redraw, [rsp+64]=y, [rsp+68]=x, [rsp+72]=cells_emitted
    // [rsp+80]=cell_fg, [rsp+84]=cell_bg, [rsp+88]=cell_attrs, [rsp+92]=cell_ch, [rsp+96]=color_mode

    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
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

    mov rbx, rsi                    // out_buf
    xor r12, r12                    // out_pos
    mov r13, rdx                    // out_cap

    // Hide cursor during frame diff via std/tui/ansi.hydro
    mov rdi, rbx
    mov rsi, r13
    call ansi.hide_cursor
    test rax, rax
    jle .tdf_y_init
    add r12, rax

.tdf_y_init:
    mov dword [rsp + 64], 0
.tdf_y_loop:
    mov eax, dword [rsp + 64]
    cmp eax, dword [rsp + 56]
    jae .tdf_finish

    mov rdi, qword [rsp + 0]
    cmp dword [rsp + 60], 0
    jne .tdf_row_go
    mov rcx, qword [rdi + TermGrid.row_dirty]
    cmp byte [rcx + rax], 0
    je .tdf_y_next

.tdf_row_go:
    mov rcx, qword [rdi + TermGrid.row_dirty]
    mov byte [rcx + rax], 0

    imul eax, dword [rsp + 52]
    shl rax, 4
    mov r14, qword [rdi + TermGrid.back_buf]
    add r14, rax
    mov r15, qword [rdi + TermGrid.front_buf]
    add r15, rax

    mov dword [rsp + 68], 0
.tdf_x_loop:
    mov eax, dword [rsp + 68]
    cmp eax, dword [rsp + 52]
    jae .tdf_y_next

    mov r8, qword [r14 + 0]
    mov r9, qword [r14 + 8]
    cmp dword [rsp + 60], 0
    jne .tdf_emit_cell
    cmp r8, qword [r15 + 0]
    jne .tdf_emit_cell
    cmp r9, qword [r15 + 8]
    je .tdf_x_next

.tdf_emit_cell:
    mov qword [r15 + 0], r8
    mov qword [r15 + 8], r9

    mov eax, dword [r14 + Cell.ch]
    cmp eax, CH_WIDE_CONT
    je .tdf_x_next

    inc qword [rsp + 72]
    mov dword [rsp + 92], eax
    mov eax, dword [r14 + Cell.fg]
    mov dword [rsp + 80], eax
    mov eax, dword [r14 + Cell.bg]
    mov dword [rsp + 84], eax
    movzx eax, word [r14 + Cell.attrs]
    mov dword [rsp + 88], eax

    // Cursor positioning via std/tui/ansi.hydro
    mov eax, dword [rsp + 68]
    cmp eax, dword [rsp + 32]
    jne .tdf_cup
    mov eax, dword [rsp + 64]
    cmp eax, dword [rsp + 36]
    je .tdf_sgr_chk

.tdf_cup:
    lea rdi, [rbx + r12]
    mov rsi, r13
    sub rsi, r12
    mov edx, dword [rsp + 64]
    inc edx
    mov ecx, dword [rsp + 68]
    inc ecx
    call ansi.cursor_to
    test rax, rax
    jle .tdf_cup_end
    add r12, rax
.tdf_cup_end:
    mov eax, dword [rsp + 68]
    mov dword [rsp + 32], eax
    mov eax, dword [rsp + 64]
    mov dword [rsp + 36], eax

.tdf_sgr_chk:
    mov eax, dword [rsp + 88]
    cmp eax, dword [rsp + 48]
    jne .tdf_sgr_emit
    mov eax, dword [rsp + 80]
    cmp eax, dword [rsp + 40]
    jne .tdf_sgr_fg
    mov eax, dword [rsp + 84]
    cmp eax, dword [rsp + 44]
    jne .tdf_sgr_bg
    jmp .tdf_char_emit

.tdf_sgr_emit:
    // Emit \x1b[0 then ;1/;2/;3/;4/;7 for set ATTR_* bits, terminated by 'm'
    lea rax, [r12 + 14]
    cmp rax, r13
    ja .tdf_char_emit
    mov byte [rbx + r12 + 0], 0x1B
    mov byte [rbx + r12 + 1], '['
    mov byte [rbx + r12 + 2], '0'
    add r12, 3
    mov ebp, dword [rsp + 88]
    mov edx, ebp
    mov ecx, 1                      // bit 0..3 -> '1'..'4'
.tdf_attr_lp:
    test edx, 1
    jz .tdf_attr_next
    mov byte [rbx + r12 + 0], ';'
    lea eax, [ecx + '0']
    mov byte [rbx + r12 + 1], al
    add r12, 2
.tdf_attr_next:
    shr edx, 1
    inc ecx
    cmp ecx, 5
    jb .tdf_attr_lp
    test edx, 1                     // bit 4 (ATTR_REVERSE) -> '7'
    jz .tdf_attr_m
    mov byte [rbx + r12 + 0], ';'
    mov byte [rbx + r12 + 1], '7'
    add r12, 2
.tdf_attr_m:
    mov byte [rbx + r12], 'm'
    inc r12
    mov dword [rsp + 48], ebp
    mov dword [rsp + 40], COLOR_DEFAULT
    mov dword [rsp + 44], COLOR_DEFAULT

.tdf_sgr_fg:
    mov ecx, dword [rsp + 80]
    cmp ecx, dword [rsp + 40]
    je .tdf_sgr_bg
    mov dword [rsp + 40], ecx
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov r8d, dword [rsp + 96]
    mov r9d, '3'
    call _emit_sgr_color
    mov r12, rax

.tdf_sgr_bg:
    mov ecx, dword [rsp + 84]
    cmp ecx, dword [rsp + 44]
    je .tdf_char_emit
    mov dword [rsp + 44], ecx
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov r8d, dword [rsp + 96]
    mov r9d, '4'
    call _emit_sgr_color
    mov r12, rax

.tdf_char_emit:
    // Encode UTF-8 via std/unicode.hydro and advance cursor via uni.display_width
    mov edi, dword [rsp + 92]
    lea rsi, [rbx + r12]
    mov rdx, r13
    sub rdx, r12
    call uni.utf8_encode_bounded
    add r12, rax
    mov edi, dword [rsp + 92]
    call uni.display_width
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

    cmp dword [rdi + TermGrid.cursor_visible], 0
    je .tdf_ret
    mov edx, dword [rdi + TermGrid.cursor_y]
    inc edx
    mov ecx, dword [rdi + TermGrid.cursor_x]
    inc ecx
    lea rdi, [rbx + r12]
    mov rsi, r13
    sub rsi, r12
    call ansi.cursor_to
    test rax, rax
    jle .tdf_ret
    add r12, rax
    lea rdi, [rbx + r12]
    mov rsi, r13
    sub rsi, r12
    call ansi.show_cursor
    test rax, rax
    jle .tdf_ret
    add r12, rax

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

    xor eax, eax
    mov qword [rdx + 0], rax
    mov qword [rdx + 8], rax
    mov qword [rdx + 16], rax

    test rsi, rsi
    jz .tpi_done

    movzx eax, byte [rdi]
    cmp al, 0x1B
    je .tpi_esc
    cmp al, 0x0D
    je .tpi_enter
    cmp al, 0x0A
    je .tpi_enter
    cmp al, 0x09
    je .tpi_tab
    cmp al, 0x7F
    je .tpi_bs
    cmp al, 0x08
    je .tpi_bs
    cmp al, 0x20
    jb .tpi_ctrl
    mov dword [rdx + KeyEvent.kind], KEY_CHAR
    mov dword [rdx + KeyEvent.code], eax
    mov eax, 1
    jmp .tpi_done

.tpi_enter:
    mov ecx, SP_ENTER
    jmp .tpi_sp1
.tpi_tab:
    mov ecx, SP_TAB
    jmp .tpi_sp1
.tpi_bs:
    mov ecx, SP_BS
    jmp .tpi_sp1
.tpi_plain_esc:
    mov ecx, SP_ESC
.tpi_sp1:
    mov dword [rdx + KeyEvent.kind], KEY_SPECIAL
    mov dword [rdx + KeyEvent.code], ecx
    mov eax, 1
    jmp .tpi_done

.tpi_ctrl:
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
    mov dword [rdx + KeyEvent.kind], KEY_CHAR
    mov dword [rdx + KeyEvent.code], ecx
    mov dword [rdx + KeyEvent.mods], MOD_ALT
    mov eax, 2
    jmp .tpi_done

.tpi_ss3:
    cmp rsi, 3
    jb .tpi_plain_esc
    movzx ecx, byte [rdi + 2]
    mov r8d, 3
    jmp .tpi_final_map

.tpi_csi:
    cmp rsi, 3
    jb .tpi_plain_esc
    movzx ecx, byte [rdi + 2]
    cmp cl, '<'
    je .tpi_mouse
    mov r8d, 2                      // index
    xor r9d, r9d                    // p0
    xor r11d, r11d                  // param_idx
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
    test r11d, r11d
    jnz .tpi_csi_lp
    sub ecx, '0'
    imul r9d, 10
    add r9d, ecx
    jmp .tpi_csi_lp
.tpi_csi_semi:
    inc r11d
    jmp .tpi_csi_lp
.tpi_csi_chk_fin:
    cmp cl, 0x40
    jb .tpi_csi_lp
    cmp cl, 0x7E
    ja .tpi_csi_lp
    cmp cl, 'Z'
    je .tpi_c_btab
    cmp cl, '~'
    je .tpi_c_tilde

.tpi_final_map:
    // Map final byte cl in {'A','B','C','D','H','F'} with consumed len in r8
    xor eax, eax
    cmp cl, 'A'
    cmove eax, dword [rel _sp_tbl + 0]
    cmp cl, 'B'
    cmove eax, dword [rel _sp_tbl + 4]
    cmp cl, 'C'
    cmove eax, dword [rel _sp_tbl + 8]
    cmp cl, 'D'
    cmove eax, dword [rel _sp_tbl + 12]
    cmp cl, 'H'
    cmove eax, dword [rel _sp_tbl + 16]
    cmp cl, 'F'
    cmove eax, dword [rel _sp_tbl + 20]
    test eax, eax
    jz .tpi_csi_trunc
    mov dword [rdx + KeyEvent.kind], KEY_SPECIAL
    mov dword [rdx + KeyEvent.code], eax
    mov rax, r8
    jmp .tpi_done

.tpi_c_btab:
    mov eax, SP_BTAB
    mov dword [rdx + KeyEvent.kind], KEY_SPECIAL
    mov dword [rdx + KeyEvent.code], eax
    mov rax, r8
    jmp .tpi_done

.tpi_c_tilde:
    cmp r9d, 200
    je .tpi_paste_start
    cmp r9d, 201
    je .tpi_paste_end
    xor eax, eax
    cmp r9d, 1
    cmove eax, dword [rel _sp_tbl + 16]
    cmp r9d, 3
    cmove eax, dword [rel _sp_tbl + 24]
    cmp r9d, 4
    cmove eax, dword [rel _sp_tbl + 20]
    cmp r9d, 5
    cmove eax, dword [rel _sp_tbl + 28]
    cmp r9d, 6
    cmove eax, dword [rel _sp_tbl + 32]
    test eax, eax
    jz .tpi_csi_trunc
    mov dword [rdx + KeyEvent.kind], KEY_SPECIAL
    mov dword [rdx + KeyEvent.code], eax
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
    mov dword [rdx + KeyEvent.kind], KEY_NONE
    mov rax, r8
    jmp .tpi_done

.tpi_mouse:
    // \x1b[<btn;x;yM or m
    mov r8d, 3
    xor r9d, r9d
    xor r10d, r10d
    xor r11d, r11d
    xor r12d, r12d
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
    dec r10d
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

align 4
_sp_tbl:
    dword SP_UP, SP_DOWN, SP_RIGHT, SP_LEFT, SP_HOME, SP_END, SP_DEL, SP_PGUP, SP_PGDN

end
