// tools/defogger/ui/gui.asm — Layer 2: Freestanding GUI Controller, Tiling Layout & Damage Tracker
// Zero OS calls, zero heap allocations, 0 bytes emitted on import.
// Drives FbView (raster.asm), 8 Views (gui_views.asm), and UiModelVtable (model.asm).

if_arch x86_64
else
    assert 0
end

bits 64

import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/ui/model.asm" as mdl
import "defogger/ui/font8x16.asm" as font
import "defogger/ui/raster.asm" as rast
import "defogger/ui/gui_wl.asm" as gwl
import "defogger/ui/gui_views.asm" as gv

GUI_TOPBAR_H    = 26
GUI_STATUS_H    = 24
GUI_MAX_PANES   = 4
GUI_CMD_CAP     = 96
GUI_STATUS_CAP  = 128

GUI_LAYOUT_OVERVIEW = 0
GUI_LAYOUT_PERF     = 1
GUI_LAYOUT_MEM_PKT  = 2
GUI_LAYOUT_SINGLE   = 3

// Dirty region bitmask (per triple-buffer slot)
DIRTY_PANE0     = 1 << 0
DIRTY_PANE1     = 1 << 1
DIRTY_PANE2     = 1 << 2
DIRTY_PANE3     = 1 << 3
DIRTY_TOPBAR    = 1 << 4
DIRTY_STATUS    = 1 << 5
DIRTY_CLEAR     = 1 << 6
DIRTY_ALL       = 0x7F

// Linux evdev navigation keycodes
EV_KEY_ESC      = 1
EV_KEY_BS       = 14
EV_KEY_TAB      = 15
EV_KEY_ENTER    = 28
EV_KEY_HOME     = 102
EV_KEY_UP       = 103
EV_KEY_PGUP     = 104
EV_KEY_LEFT     = 105
EV_KEY_RIGHT    = 106
EV_KEY_END      = 107
EV_KEY_DOWN     = 108
EV_KEY_PGDN     = 109

struct GuiPane
    view_id:    u32         // +0  VIEW_*
    _pad0:      u32         // +4
    scroll_top: u64         // +8
    sel_row:    u64         // +16
    rect:       u8[16]      // +24 GuiRect (x,y,w,h)
end
assert GuiPane.SIZE == 40

struct GuiApp
    vtable:        u64      // +0  UiModelVtable*
    model_ctx:     u64      // +8  caller model context
    lod_buf:       u64      // +16 KidxLodBucket[GUI_MAX_LOD_COLS]*

    cursor:        u8[64]   // +24  UiCursor
    summary:       u8[96]   // +88  UiSummary
    panes:         u8[160]  // +184 GuiPane[4]

    width:         u32      // +344 logical width
    height:        u32      // +348 logical height
    scale:         u32      // +352 HiDPI scale
    layout_id:     u32      // +356 0..3
    pane_count:    u32      // +360 1..4
    focus_pane:    u32      // +364 0..pane_count-1
    zoomed:        u32      // +368 1 = maximize focus_pane
    quit_flag:     u32      // +372 1 = exit
    cmd_mode:      u32      // +376 1 = typing in ':' command bar
    reg_fmt:       u32      // +380 REGFMT_*
    mem_fmt:       u32      // +384 MEMFMT_*
    pkt_view_mask: u32      // +388 PM4_VIEW_* (default 7)
    dirty_mask:    u32[4]   // +392..407 per-buffer-slot dirty bitmask (3 used)

    tl_t0:         u64      // +408 timeline viewport start
    tl_t1:         u64      // +416 timeline viewport end
    mem_base:      u64      // +424 memory viewport base address

    cmd_len:       u32      // +432
    status_len:    u32      // +436
    cmd_buf:       u8[96]   // +440
    status_buf:    u8[128]  // +536
end
assert GuiApp.SIZE == 664

// ---- Contracts ----
contract gui_init
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 832
    stack_net 0
end

contract gui_mark_dirty
    inputs    rdi, rsi
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract gui_set_layout
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract gui_compute_rects
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract gui_resize
    inputs    rdi, rsi, rdx, rcx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract gui_render
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1664
    stack_net 0
end

contract gui_handle_event
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1024
    stack_net 0
end

contract gui_parse_u64
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8, r9, flags
    stack_max 0
    stack_net 0
end

contract gui_exec_cmd
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 960
    stack_net 0
end

region rodata, align=8

gui_s_brand:    byte "kdbgui"   // Kept as "kdbgui" until golden_*.png snapshots are regenerated on a Wayland offscreen host
GUI_S_BRAND_LEN = 6
gui_s_ev:       byte "  events="
gui_s_tick:     byte "  tick="
gui_s_pc:       byte "  pc=0x"
gui_s_scale:    byte "  scale="
gui_s_hint:     byte "1-4:layout  Tab:focus  v:view  z:zoom  j/k:scroll  h/l:pan  +/-:zoom-tl  ::cmd  q:quit"
GUI_S_HINT_LEN  = 86
gui_s_colon:    byte ":"
end

region text, align=16

// gui_mark_dirty(rdi=GuiApp*, esi=bits)
gui_mark_dirty:
    or [rdi + GuiApp.dirty_mask + 0], esi
    or [rdi + GuiApp.dirty_mask + 4], esi
    or [rdi + GuiApp.dirty_mask + 8], esi
    ret

// gui_init(rdi=GuiApp*, rsi=UiModelVtable*, rdx=model_ctx, rcx=lod_buf, r8d=width, r9d=height)
gui_init:
    frame save rbx, r12, r13, r14, align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        mov r14, rcx
        push r8
        push r9

        // Zero GuiApp
        mov rdi, rbx
        xor eax, eax
        mov ecx, GuiApp.SIZE >> 3
        rep stosq

        pop r9
        pop r8
        mov [rbx + GuiApp.vtable], r12
        mov [rbx + GuiApp.model_ctx], r13
        mov [rbx + GuiApp.lod_buf], r14
        mov [rbx + GuiApp.width], r8d
        mov [rbx + GuiApp.height], r9d
        mov dword [rbx + GuiApp.scale], 1
        mov dword [rbx + GuiApp.pkt_view_mask], 7
        mov dword [rbx + GuiApp.cursor + mdl.UiCursor.addr_space], ev.ADDR_SPACE_CPU_VIRT

        // Query summary from vtable
        mov rdi, r13
        lea rsi, [rbx + GuiApp.summary]
        mov rax, [r12 + mdl.UiModelVtable.get_summary]
        call rax // advise:contract mdl.ui_vfn_get_summary

        // Initialize timeline viewport [tick_min, tick_max]
        mov rax, [rbx + GuiApp.summary + mdl.UiSummary.tick_min]
        mov rcx, [rbx + GuiApp.summary + mdl.UiSummary.tick_max]
        cmp rcx, rax
        ja .tl_ok
        lea rcx, [rax + 1000]
    .tl_ok:
        mov [rbx + GuiApp.tl_t0], rax
        mov [rbx + GuiApp.tl_t1], rcx
        mov [rbx + GuiApp.cursor + mdl.UiCursor.cursor_time], rax
        mov qword [rbx + GuiApp.cursor + mdl.UiCursor.cursor_pc], 0x401000
        mov eax, [rbx + GuiApp.summary + mdl.UiSummary.has_ktr]
        mov [rbx + GuiApp.cursor + mdl.UiCursor.has_trace], eax
        test eax, eax
        jz .init_lay
        mov rdi, r13
        xor esi, esi
        lea rdx, [rbx + GuiApp.cursor]
        mov rax, [r12 + mdl.UiModelVtable.seek_seq]
        call rax // advise:contract mdl.ui_vfn_seek_seq
    .init_lay:

        // Default layout 0 (Overview)
        mov rdi, rbx
        xor esi, esi
        call gui_set_layout
    end
    ret

// gui_set_layout(rdi=GuiApp*, esi=layout_id 0..3)
gui_set_layout:
    frame save rbx, align 16
        mov rbx, rdi
        and esi, 3
        mov [rbx + GuiApp.layout_id], esi
        mov dword [rbx + GuiApp.zoomed], 0
        mov dword [rbx + GuiApp.focus_pane], 0

        cmp esi, GUI_LAYOUT_OVERVIEW
        jne .l1
        mov dword [rbx + GuiApp.pane_count], 4
        mov dword [rbx + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.view_id], mdl.VIEW_SOURCE
        mov dword [rbx + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.view_id], mdl.VIEW_REGS
        mov dword [rbx + GuiApp.panes + 2 * GuiPane.SIZE + GuiPane.view_id], mdl.VIEW_TIMELINE
        mov dword [rbx + GuiApp.panes + 3 * GuiPane.SIZE + GuiPane.view_id], mdl.VIEW_EVENTS
        jmp .recalc
    .l1:
        cmp esi, GUI_LAYOUT_PERF
        jne .l2
        mov dword [rbx + GuiApp.pane_count], 3
        mov dword [rbx + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.view_id], mdl.VIEW_TIMELINE
        mov dword [rbx + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.view_id], mdl.VIEW_COUNTERS
        mov dword [rbx + GuiApp.panes + 2 * GuiPane.SIZE + GuiPane.view_id], mdl.VIEW_CONTRACT
        jmp .recalc
    .l2:
        cmp esi, GUI_LAYOUT_MEM_PKT
        jne .l3
        mov dword [rbx + GuiApp.pane_count], 2
        mov dword [rbx + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.view_id], mdl.VIEW_MEM
        mov dword [rbx + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.view_id], mdl.VIEW_PACKETS
        jmp .recalc
    .l3:
        mov dword [rbx + GuiApp.pane_count], 1
    .recalc:
        mov rdi, rbx
        call gui_compute_rects
        mov rdi, rbx
        mov esi, DIRTY_ALL
        call gui_mark_dirty
    end
    ret

// gui_compute_rects(rdi=GuiApp*)
// Computes logical pixel rectangles for all panes between topbar and statusbar.
gui_compute_rects:
    mov r8d, [rdi + GuiApp.width]
    mov r9d, [rdi + GuiApp.height]
    sub r9d, GUI_TOPBAR_H + GUI_STATUS_H
    cmp r9d, 40
    jge .h_ok
    mov r9d, 40
.h_ok:
    mov r10d, GUI_TOPBAR_H          // body_y

    cmp dword [rdi + GuiApp.zoomed], 0
    jne .single_rect
    mov eax, [rdi + GuiApp.pane_count]
    cmp eax, 1
    je .single_rect
    cmp eax, 2
    je .two_rects
    cmp eax, 3
    je .three_rects

    // 4-pane 2x2 grid
    mov ecx, r8d
    shr ecx, 1                      // half_w
    mov edx, r9d
    shr edx, 1                      // half_h
    mov r11d, r8d
    sub r11d, ecx                   // right_w

    // Pane 0: TL
    mov dword [rdi + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.x], 0
    mov [rdi + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.y], r10d
    mov [rdi + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.w], ecx
    mov [rdi + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.h], edx

    // Pane 1: TR
    mov [rdi + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.x], ecx
    mov [rdi + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.y], r10d
    mov [rdi + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.w], r11d
    mov [rdi + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.h], edx

    // Pane 2: BL
    lea eax, [r10d + edx]
    mov r8d, r9d
    sub r8d, edx                    // bot_h
    mov dword [rdi + GuiApp.panes + 2 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.x], 0
    mov [rdi + GuiApp.panes + 2 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.y], eax
    mov [rdi + GuiApp.panes + 2 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.w], ecx
    mov [rdi + GuiApp.panes + 2 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.h], r8d

    // Pane 3: BR
    mov [rdi + GuiApp.panes + 3 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.x], ecx
    mov [rdi + GuiApp.panes + 3 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.y], eax
    mov [rdi + GuiApp.panes + 3 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.w], r11d
    mov [rdi + GuiApp.panes + 3 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.h], r8d
    ret

.three_rects:
    // Top full width, bottom split 50/50
    mov edx, r9d
    shr edx, 1                      // top_h
    mov ecx, r8d
    shr ecx, 1                      // half_w
    mov r11d, r8d
    sub r11d, ecx                   // right_w
    mov dword [rdi + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.x], 0
    mov [rdi + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.y], r10d
    mov [rdi + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.w], r8d
    mov [rdi + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.h], edx

    lea eax, [r10d + edx]
    mov r8d, r9d
    sub r8d, edx
    mov dword [rdi + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.x], 0
    mov [rdi + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.y], eax
    mov [rdi + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.w], ecx
    mov [rdi + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.h], r8d

    mov [rdi + GuiApp.panes + 2 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.x], ecx
    mov [rdi + GuiApp.panes + 2 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.y], eax
    mov [rdi + GuiApp.panes + 2 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.w], r11d
    mov [rdi + GuiApp.panes + 2 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.h], r8d
    ret

.two_rects:
    mov ecx, r8d
    shr ecx, 1
    mov r11d, r8d
    sub r11d, ecx
    mov dword [rdi + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.x], 0
    mov [rdi + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.y], r10d
    mov [rdi + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.w], ecx
    mov [rdi + GuiApp.panes + 0 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.h], r9d

    mov [rdi + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.x], ecx
    mov [rdi + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.y], r10d
    mov [rdi + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.w], r11d
    mov [rdi + GuiApp.panes + 1 * GuiPane.SIZE + GuiPane.rect + gv.GuiRect.h], r9d
    ret

.single_rect:
    mov eax, [rdi + GuiApp.focus_pane]
    imul eax, GuiPane.SIZE
    mov dword [rdi + GuiApp.panes + rax + GuiPane.rect + gv.GuiRect.x], 0
    mov [rdi + GuiApp.panes + rax + GuiPane.rect + gv.GuiRect.y], r10d
    mov [rdi + GuiApp.panes + rax + GuiPane.rect + gv.GuiRect.w], r8d
    mov [rdi + GuiApp.panes + rax + GuiPane.rect + gv.GuiRect.h], r9d
    ret

// gui_resize(rdi=GuiApp*, esi=w, edx=h, ecx=scale)
gui_resize:
    frame save rbx, align 16
        mov rbx, rdi
        mov [rbx + GuiApp.width], esi
        mov [rbx + GuiApp.height], edx
        mov [rbx + GuiApp.scale], ecx
        call gui_compute_rects
        mov rdi, rbx
        mov esi, DIRTY_ALL
        call gui_mark_dirty
    end
    ret

// gui_render(rdi=GuiApp*, rsi=FbView*, edx=buf_slot, rcx=GuiDamageRect* out_rects) -> rax=rect_count
// Renders only dirty regions for buf_slot, outputting exact damage rectangles.
gui_render:
    frame save rbx, r12, r13, r14, r15, locals(vctx: gv.GuiViewCtx, tmp: u8[32], out_rects: u64, slot: u32, dmask: u32, n_rects: u32), align 16
        mov rbx, rdi                // GuiApp*
        mov r12, rsi                // FbView*
        mov [rsp + frame.slot], edx
        mov [rsp + frame.out_rects], rcx
        mov dword [rsp + frame.n_rects], 0

        mov eax, edx
        and eax, 3
        mov r13d, [rbx + GuiApp.dirty_mask + rax * 4]
        mov [rsp + frame.dmask], r13d
        test r13d, r13d
        jz .done_zero

        // Clear dirty_mask for this slot
        mov dword [rbx + GuiApp.dirty_mask + rax * 4], 0

        // Full clear if requested
        test r13d, DIRTY_CLEAR
        jz .chk_top
        mov rdi, r12
        call rast.rast_reset_clip
        mov rdi, r12
        xor esi, esi
        xor edx, edx
        mov ecx, [rbx + GuiApp.width]
        mov r8d, [rbx + GuiApp.height]
        mov r9d, gv.COL_BG
        call rast.rast_fill_rect

    .chk_top:
        // 1. Top toolbar
        test r13d, DIRTY_TOPBAR
        jz .chk_panes
        mov rdi, r12
        call rast.rast_reset_clip
        mov rdi, r12
        xor esi, esi
        xor edx, edx
        mov ecx, [rbx + GuiApp.width]
        mov r8d, GUI_TOPBAR_H
        mov r9d, gv.COL_HEADER_BG
        call rast.rast_fill_rect
        mov rdi, r12
        xor esi, esi
        mov edx, GUI_TOPBAR_H - 1
        mov ecx, [rbx + GuiApp.width]
        mov r8d, gv.COL_BORDER
        call rast.rast_hline

        // Brand + events + tick + pc + scale
        mov rdi, r12
        mov esi, 10
        mov edx, 5
        lea rcx, [rel gui_s_brand]
        mov r8d, GUI_S_BRAND_LEN
        mov r9d, gv.COL_CYAN
        call rast.rast_draw_text
        mov r14d, eax

        mov rdi, r12
        mov esi, r14d
        mov edx, 5
        lea rcx, [rel gui_s_ev]
        mov r8d, 9
        mov r9d, gv.COL_TEXT_DIM
        call rast.rast_draw_text
        mov r14d, eax

        lea rdi, [rsp + frame.tmp]
        mov rsi, [rbx + GuiApp.summary + mdl.UiSummary.total_events]
        call rast.rast_fmt_u64
        mov rdi, r12
        mov esi, r14d
        mov edx, 5
        lea rcx, [rsp + frame.tmp]
        mov r8, rax
        mov r9d, gv.COL_TEXT
        call rast.rast_draw_text
        mov r14d, eax

        mov rdi, r12
        mov esi, r14d
        mov edx, 5
        lea rcx, [rel gui_s_tick]
        mov r8d, 7
        mov r9d, gv.COL_TEXT_DIM
        call rast.rast_draw_text
        mov r14d, eax

        lea rdi, [rsp + frame.tmp]
        mov rsi, [rbx + GuiApp.cursor + mdl.UiCursor.cursor_time]
        call rast.rast_fmt_u64
        mov rdi, r12
        mov esi, r14d
        mov edx, 5
        lea rcx, [rsp + frame.tmp]
        mov r8, rax
        mov r9d, gv.COL_AMBER
        call rast.rast_draw_text
        mov r14d, eax

        mov rdi, r12
        mov esi, r14d
        mov edx, 5
        lea rcx, [rel gui_s_pc]
        mov r8d, 7
        mov r9d, gv.COL_TEXT_DIM
        call rast.rast_draw_text
        mov r14d, eax

        lea rdi, [rsp + frame.tmp]
        mov rsi, [rbx + GuiApp.cursor + mdl.UiCursor.cursor_pc]
        call rast.rast_fmt_hex64
        mov rdi, r12
        mov esi, r14d
        mov edx, 5
        lea rcx, [rsp + frame.tmp + 8]
        mov r8d, 8
        mov r9d, gv.COL_GREEN
        call rast.rast_draw_text
        mov r14d, eax

        mov rdi, r12
        mov esi, r14d
        mov edx, 5
        lea rcx, [rel gui_s_scale]
        mov r8d, 8
        mov r9d, gv.COL_TEXT_DIM
        call rast.rast_draw_text
        mov r14d, eax

        // Format scale (handles integer 1..4 or fractional scale120 e.g. 120->1, 150->1.25, 180->1.5, 210->1.75, 240->2)
        mov eax, [rbx + GuiApp.scale]
        cmp eax, 60
        jae .fmt_sc120
        lea rdi, [rsp + frame.tmp]
        mov esi, eax
        call rast.rast_fmt_u64
        jmp .draw_sc
    .fmt_sc120:
        xor edx, edx
        mov ecx, 120
        div ecx                     // eax = integer part, edx = rem (0..119)
        push rdx
        lea rdi, [rsp + frame.tmp + 8]
        mov esi, eax
        call rast.rast_fmt_u64
        pop rdx
        test edx, edx
        jz .draw_sc
        // Convert rem/120 to hundredths: (rem * 100 + 60) / 120
        mov r8, rax                 // len so far
        mov byte [rsp + frame.tmp + r8], '.'
        add r8, 1
        mov eax, edx
        imul eax, 100
        add eax, 60
        xor edx, edx
        mov ecx, 120
        div ecx                     // eax = 0..99
        xor edx, edx
        mov ecx, 10
        div ecx                     // eax = tens, edx = ones
        add al, '0'
        mov [rsp + frame.tmp + r8], al
        add r8, 1
        test edx, edx
        jz .sc_frac_done
        add dl, '0'
        mov [rsp + frame.tmp + r8], dl
        add r8, 1
    .sc_frac_done:
        mov rax, r8
    .draw_sc:
        mov rdi, r12
        mov esi, r14d
        mov edx, 5
        lea rcx, [rsp + frame.tmp]
        mov r8, rax
        mov r9d, gv.COL_CYAN
        call rast.rast_draw_text

        // Append topbar damage rect
        mov r8, [rsp + frame.out_rects]
        test r8, r8
        jz .chk_panes
        mov eax, [rsp + frame.n_rects]
        shl eax, 4
        mov dword [r8 + rax + gwl.GuiDamageRect.x], 0
        mov dword [r8 + rax + gwl.GuiDamageRect.y], 0
        mov ecx, [rbx + GuiApp.width]
        mov [r8 + rax + gwl.GuiDamageRect.w], ecx
        mov dword [r8 + rax + gwl.GuiDamageRect.h], GUI_TOPBAR_H
        add dword [rsp + frame.n_rects], 1

    .chk_panes:
        // 2. Render dirty panes
        xor r14d, r14d              // pane_idx = 0..pane_count-1
    .pane_lp:
        cmp r14d, [rbx + GuiApp.pane_count]
        jae .chk_status
        // If zoomed, only render focus_pane
        cmp dword [rbx + GuiApp.zoomed], 0
        je .chk_pbit
        cmp r14d, [rbx + GuiApp.focus_pane]
        jne .pane_nxt
    .chk_pbit:
        mov eax, 1
        mov ecx, r14d
        shl eax, cl
        test [rsp + frame.dmask], eax
        jz .pane_nxt

        // Populate GuiViewCtx
        lea r15, [rbx + GuiApp.panes]
        mov eax, r14d
        imul eax, GuiPane.SIZE
        add r15, rax                // GuiPane*

        lea rax, [rbx + GuiApp.cursor]
        mov [rsp + frame.vctx + gv.GuiViewCtx.cursor], rax
        lea rax, [rbx + GuiApp.summary]
        mov [rsp + frame.vctx + gv.GuiViewCtx.summary], rax
        mov rax, [rbx + GuiApp.lod_buf]
        mov [rsp + frame.vctx + gv.GuiViewCtx.lod_buf], rax
        mov rax, [r15 + GuiPane.scroll_top]
        mov [rsp + frame.vctx + gv.GuiViewCtx.scroll_top], rax
        mov rax, [r15 + GuiPane.sel_row]
        mov [rsp + frame.vctx + gv.GuiViewCtx.sel_row], rax
        mov rax, [rbx + GuiApp.tl_t0]
        mov [rsp + frame.vctx + gv.GuiViewCtx.tl_t0], rax
        mov rax, [rbx + GuiApp.tl_t1]
        mov [rsp + frame.vctx + gv.GuiViewCtx.tl_t1], rax
        mov rax, [rbx + GuiApp.mem_base]
        mov [rsp + frame.vctx + gv.GuiViewCtx.mem_base], rax
        mov eax, [rbx + GuiApp.reg_fmt]
        mov [rsp + frame.vctx + gv.GuiViewCtx.reg_fmt], eax
        mov eax, [rbx + GuiApp.mem_fmt]
        mov [rsp + frame.vctx + gv.GuiViewCtx.mem_fmt], eax
        mov eax, [rbx + GuiApp.cursor + mdl.UiCursor.addr_space]
        mov [rsp + frame.vctx + gv.GuiViewCtx.addr_space], eax
        mov eax, [rbx + GuiApp.pkt_view_mask]
        mov [rsp + frame.vctx + gv.GuiViewCtx.pkt_view_mask], eax
        mov eax, [rbx + GuiApp.cursor + mdl.UiCursor.isa_mode]
        mov [rsp + frame.vctx + gv.GuiViewCtx.isa_mode], eax
        xor eax, eax
        cmp r14d, [rbx + GuiApp.focus_pane]
        sete al
        mov [rsp + frame.vctx + gv.GuiViewCtx.active], eax

        // Dispatch view renderer
        mov rdi, r12
        lea rsi, [r15 + GuiPane.rect]
        mov rdx, [rbx + GuiApp.vtable]
        mov rcx, [rbx + GuiApp.model_ctx]
        lea r8, [rsp + frame.vctx]

        mov eax, [r15 + GuiPane.view_id]
        cmp eax, mdl.VIEW_SOURCE
        je .v_src
        cmp eax, mdl.VIEW_REGS
        je .v_regs
        cmp eax, mdl.VIEW_MEM
        je .v_mem
        cmp eax, mdl.VIEW_PACKETS
        je .v_pkts
        cmp eax, mdl.VIEW_TIMELINE
        je .v_tl
        cmp eax, mdl.VIEW_EVENTS
        je .v_ev
        cmp eax, mdl.VIEW_COUNTERS
        je .v_cnt
        call gv.gview_render_contract
        jmp .pane_dmg
    .v_src:
        call gv.gview_render_source
        jmp .pane_dmg
    .v_regs:
        call gv.gview_render_regs
        jmp .pane_dmg
    .v_mem:
        call gv.gview_render_mem
        jmp .pane_dmg
    .v_pkts:
        call gv.gview_render_packets
        jmp .pane_dmg
    .v_tl:
        call gv.gview_render_timeline
        jmp .pane_dmg
    .v_ev:
        call gv.gview_render_events
        jmp .pane_dmg
    .v_cnt:
        call gv.gview_render_counters

    .pane_dmg:
        // Record pane damage rect
        mov r8, [rsp + frame.out_rects]
        test r8, r8
        jz .pane_nxt
        mov eax, [rsp + frame.n_rects]
        shl eax, 4
        mov rcx, [r15 + GuiPane.rect + 0]
        mov rdx, [r15 + GuiPane.rect + 8]
        mov [r8 + rax + 0], rcx
        mov [r8 + rax + 8], rdx
        add dword [rsp + frame.n_rects], 1

    .pane_nxt:
        add r14d, 1
        jmp .pane_lp

    .chk_status:
        // 3. Bottom status / command bar
        test dword [rsp + frame.dmask], DIRTY_STATUS
        jz .done
        mov rdi, r12
        call rast.rast_reset_clip
        mov r14d, [rbx + GuiApp.height]
        sub r14d, GUI_STATUS_H
        mov rdi, r12
        xor esi, esi
        mov edx, r14d
        mov ecx, [rbx + GuiApp.width]
        mov r8d, GUI_STATUS_H
        mov r9d, gv.COL_HEADER_BG
        call rast.rast_fill_rect
        mov rdi, r12
        xor esi, esi
        mov edx, r14d
        mov ecx, [rbx + GuiApp.width]
        mov r8d, gv.COL_BORDER
        call rast.rast_hline

        cmp dword [rbx + GuiApp.cmd_mode], 0
        je .st_hint
        mov rdi, r12
        mov esi, 8
        lea edx, [r14d + 4]
        lea rcx, [rel gui_s_colon]
        mov r8d, 1
        mov r9d, gv.COL_AMBER
        call rast.rast_draw_text
        mov rdi, r12
        mov esi, 16
        lea edx, [r14d + 4]
        lea rcx, [rbx + GuiApp.cmd_buf]
        mov r8d, [rbx + GuiApp.cmd_len]
        mov r9d, gv.COL_TEXT
        call rast.rast_draw_text
        jmp .st_dmg
    .st_hint:
        mov rdi, r12
        mov esi, 10
        lea edx, [r14d + 4]
        lea rcx, [rel gui_s_hint]
        mov r8d, GUI_S_HINT_LEN
        mov r9d, gv.COL_TEXT_DIM
        call rast.rast_draw_text
    .st_dmg:
        mov r8, [rsp + frame.out_rects]
        test r8, r8
        jz .done
        mov eax, [rsp + frame.n_rects]
        shl eax, 4
        mov dword [r8 + rax + gwl.GuiDamageRect.x], 0
        mov [r8 + rax + gwl.GuiDamageRect.y], r14d
        mov ecx, [rbx + GuiApp.width]
        mov [r8 + rax + gwl.GuiDamageRect.w], ecx
        mov dword [r8 + rax + gwl.GuiDamageRect.h], GUI_STATUS_H
        add dword [rsp + frame.n_rects], 1

    .done:
        mov rdi, r12
        call rast.rast_reset_clip
        mov eax, [rsp + frame.n_rects]
        jmp .ret_out
    .done_zero:
        xor eax, eax
    .ret_out:
    end
    ret

// gui_parse_u64(rdi=ptr, rsi=len) -> rax=val, rdx=1 ok / 0 fail
gui_parse_u64:
    xor eax, eax
    xor edx, edx
    test rsi, rsi
    jz .done
    // Skip leading spaces
.sp:
    test rsi, rsi
    jz .done
    cmp byte [rdi], ' '
    jne .chk_hex
    add rdi, 1
    sub rsi, 1
    jmp .sp
.chk_hex:
    cmp rsi, 2
    jb .dec_lp
    cmp byte [rdi], '0'
    jne .dec_lp
    mov cl, [rdi + 1]
    cmp cl, 'x'
    je .hex_go
    cmp cl, 'X'
    jne .dec_lp
.hex_go:
    add rdi, 2
    sub rsi, 2
    test rsi, rsi
    jz .done
.hex_lp:
    test rsi, rsi
    jz .ok
    movzx ecx, byte [rdi]
    cmp cl, '0'
    jb .ok
    cmp cl, '9'
    jbe .h_dig
    cmp cl, 'a'
    jb .h_up
    cmp cl, 'f'
    ja .ok
    sub cl, 'a' - 10
    jmp .h_add
.h_up:
    cmp cl, 'A'
    jb .ok
    cmp cl, 'F'
    ja .ok
    sub cl, 'A' - 10
    jmp .h_add
.h_dig:
    sub cl, '0'
.h_add:
    shl rax, 4
    or rax, rcx
    mov edx, 1
    add rdi, 1
    sub rsi, 1
    jmp .hex_lp
.dec_lp:
    test rsi, rsi
    jz .done
    movzx ecx, byte [rdi]
    cmp cl, '0'
    jb .done
    cmp cl, '9'
    ja .done
    imul rax, 10
    sub cl, '0'
    add rax, rcx
    mov edx, 1
    add rdi, 1
    sub rsi, 1
    jmp .dec_lp
.ok:
.done:
    ret

// gui_exec_cmd(rdi=GuiApp*)
gui_exec_cmd:
    frame save rbx, r12, align 16
        mov rbx, rdi
        mov ecx, [rbx + GuiApp.cmd_len]
        test ecx, ecx
        jz .done
        movzx eax, byte [rbx + GuiApp.cmd_buf]
        // 'q' -> quit
        cmp al, 'q'
        jne .chk_x
        mov dword [rbx + GuiApp.quit_flag], 1
        jmp .done
    .chk_x:
        // "x <addr>" -> set mem_base
        cmp al, 'x'
        jne .chk_s
        cmp ecx, 2
        jb .done
        lea rdi, [rbx + GuiApp.cmd_buf + 1]
        lea rsi, [rcx - 1]
        call gui_parse_u64
        test rdx, rdx
        jz .done
        mov [rbx + GuiApp.mem_base], rax
        mov rdi, rbx
        mov esi, DIRTY_ALL
        call gui_mark_dirty
        jmp .done
    .chk_s:
        // "seek <tick>" or "seq <n>"
        cmp al, 's'
        jne .chk_l
        cmp ecx, 5
        jb .done
        cmp byte [rbx + GuiApp.cmd_buf + 1], 'e'
        jne .done
        cmp byte [rbx + GuiApp.cmd_buf + 2], 'q'
        je .do_seq
        lea rdi, [rbx + GuiApp.cmd_buf + 4]
        lea rsi, [rcx - 4]
        call gui_parse_u64
        test rdx, rdx
        jz .done
        mov rdi, [rbx + GuiApp.model_ctx]
        mov rsi, rax
        lea rdx, [rbx + GuiApp.cursor]
        mov rax, [rbx + GuiApp.vtable]
        mov rax, [rax + mdl.UiModelVtable.seek_time]
        call rax // advise:contract mdl.ui_vfn_seek_time
        mov rdi, rbx
        mov esi, DIRTY_ALL
        call gui_mark_dirty
        jmp .done
    .do_seq:
        lea rdi, [rbx + GuiApp.cmd_buf + 3]
        lea rsi, [rcx - 3]
        call gui_parse_u64
        test rdx, rdx
        jz .done
        mov rdi, [rbx + GuiApp.model_ctx]
        mov rsi, rax
        lea rdx, [rbx + GuiApp.cursor]
        mov rax, [rbx + GuiApp.vtable]
        mov rax, [rax + mdl.UiModelVtable.seek_seq]
        call rax // advise:contract mdl.ui_vfn_seek_seq
        mov rdi, rbx
        mov esi, DIRTY_ALL
        call gui_mark_dirty
        jmp .done
    .chk_l:
        // "layout <1..4>"
        cmp al, 'l'
        jne .done
        cmp ecx, 7
        jb .done
        lea rdi, [rbx + GuiApp.cmd_buf + 6]
        lea rsi, [rcx - 6]
        call gui_parse_u64
        test rdx, rdx
        jz .done
        test rax, rax
        jz .done
        sub eax, 1
        mov rdi, rbx
        mov esi, eax
        call gui_set_layout
    .done:
        mov dword [rbx + GuiApp.cmd_mode], 0
        mov dword [rbx + GuiApp.cmd_len], 0
        mov rdi, rbx
        mov esi, DIRTY_STATUS
        call gui_mark_dirty
    end
    ret

// gui_handle_event(rdi=GuiApp*, rsi=GuiInputEvent*) -> rax=1 if state changed
gui_handle_event:
    frame save rbx, r12, r13, r14, align 16
        mov rbx, rdi
        mov r12, rsi
        mov eax, [r12 + gwl.GuiInputEvent.ev_type]
        cmp eax, gwl.GEV_KEY
        je .on_key
        cmp eax, gwl.GEV_BTN
        je .on_btn
        cmp eax, gwl.GEV_SCROLL
        je .on_scroll
        xor eax, eax
        jmp .done

    .on_key:
        mov r13d, [r12 + gwl.GuiInputEvent.code]    // evdev keycode
        mov r14d, [r12 + gwl.GuiInputEvent.aux]
        and r14d, 0xff                              // ASCII char

        // Command mode handling
        cmp dword [rbx + GuiApp.cmd_mode], 0
        je .normal_key
        cmp r13d, EV_KEY_ESC
        jne .cmd_enter
        mov dword [rbx + GuiApp.cmd_mode], 0
        mov dword [rbx + GuiApp.cmd_len], 0
        mov rdi, rbx
        mov esi, DIRTY_STATUS
        call gui_mark_dirty
        mov eax, 1
        jmp .done
    .cmd_enter:
        cmp r13d, EV_KEY_ENTER
        jne .cmd_bs
        mov rdi, rbx
        call gui_exec_cmd
        mov eax, 1
        jmp .done
    .cmd_bs:
        cmp r13d, EV_KEY_BS
        jne .cmd_char
        cmp dword [rbx + GuiApp.cmd_len], 0
        je .ret1
        sub dword [rbx + GuiApp.cmd_len], 1
        mov rdi, rbx
        mov esi, DIRTY_STATUS
        call gui_mark_dirty
        jmp .ret1
    .cmd_char:
        cmp r14b, 0x20
        jb .ret0
        cmp r14b, 0x7E
        ja .ret0
        mov eax, [rbx + GuiApp.cmd_len]
        cmp eax, GUI_CMD_CAP - 1
        jae .ret0
        mov [rbx + GuiApp.cmd_buf + rax], r14b
        add dword [rbx + GuiApp.cmd_len], 1
        mov rdi, rbx
        mov esi, DIRTY_STATUS
        call gui_mark_dirty
        jmp .ret1

    .normal_key:
        // Quit: 'q' or Esc
        cmp r14b, 'q'
        je .do_quit
        cmp r13d, EV_KEY_ESC
        jne .k_layouts
    .do_quit:
        mov dword [rbx + GuiApp.quit_flag], 1
        jmp .ret1

    .k_layouts:
        // '1'..'4' layouts
        cmp r14b, '1'
        jb .k_tab
        cmp r14b, '4'
        ja .k_tab
        mov esi, r14d
        sub esi, '1'
        mov rdi, rbx
        call gui_set_layout
        jmp .ret1

    .k_tab:
        cmp r13d, EV_KEY_TAB
        jne .k_v
        mov eax, [rbx + GuiApp.focus_pane]
        mov ecx, 1
        shl ecx, cl                 // old pane dirty
        mov edx, 1
        mov ecx, eax
        shl edx, cl
        add eax, 1
        cmp eax, [rbx + GuiApp.pane_count]
        jb .tab_ok
        xor eax, eax
    .tab_ok:
        mov [rbx + GuiApp.focus_pane], eax
        mov ecx, eax
        mov esi, 1
        shl esi, cl
        or esi, edx                 // only old + new focused panes dirty!
        mov rdi, rbx
        call gui_mark_dirty
        jmp .ret1

    .k_v:
        // 'v' cycle view in focused pane
        cmp r14b, 'v'
        jne .k_z
        mov eax, [rbx + GuiApp.focus_pane]
        imul eax, GuiPane.SIZE
        mov ecx, [rbx + GuiApp.panes + rax + GuiPane.view_id]
        add ecx, 1
        cmp ecx, mdl.VIEW_COUNT
        jb .v_ok
        xor ecx, ecx
    .v_ok:
        mov [rbx + GuiApp.panes + rax + GuiPane.view_id], ecx
        mov qword [rbx + GuiApp.panes + rax + GuiPane.scroll_top], 0
        mov qword [rbx + GuiApp.panes + rax + GuiPane.sel_row], 0
        mov ecx, [rbx + GuiApp.focus_pane]
        mov esi, 1
        shl esi, cl
        mov rdi, rbx
        call gui_mark_dirty
        jmp .ret1

    .k_z:
        // 'z' toggle zoom
        cmp r14b, 'z'
        jne .k_colon
        xor dword [rbx + GuiApp.zoomed], 1
        mov rdi, rbx
        call gui_compute_rects
        mov rdi, rbx
        mov esi, DIRTY_ALL
        call gui_mark_dirty
        jmp .ret1

    .k_colon:
        cmp r14b, ':'
        jne .k_scroll_dn
        mov dword [rbx + GuiApp.cmd_mode], 1
        mov dword [rbx + GuiApp.cmd_len], 0
        mov rdi, rbx
        mov esi, DIRTY_STATUS
        call gui_mark_dirty
        jmp .ret1

    .k_scroll_dn:
        cmp r14b, 'j'
        je .do_dn
        cmp r13d, EV_KEY_DOWN
        jne .k_scroll_up
    .do_dn:
        mov eax, [rbx + GuiApp.focus_pane]
        imul eax, GuiPane.SIZE
        add qword [rbx + GuiApp.panes + rax + GuiPane.sel_row], 1
        mov rcx, [rbx + GuiApp.panes + rax + GuiPane.sel_row]
        mov rdx, [rbx + GuiApp.panes + rax + GuiPane.scroll_top]
        add rdx, 10
        cmp rcx, rdx
        jb .dn_sync
        add qword [rbx + GuiApp.panes + rax + GuiPane.scroll_top], 1
    .dn_sync:
        cmp dword [rbx + GuiApp.panes + rax + GuiPane.view_id], mdl.VIEW_EVENTS
        jne .dirty_focus
        mov rdi, [rbx + GuiApp.model_ctx]
        mov rsi, [rbx + GuiApp.panes + rax + GuiPane.sel_row]
        lea rdx, [rbx + GuiApp.cursor]
        mov rax, [rbx + GuiApp.vtable]
        mov rax, [rax + mdl.UiModelVtable.seek_seq]
        call rax // advise:contract mdl.ui_vfn_seek_seq
        mov rdi, rbx
        mov esi, DIRTY_ALL
        call gui_mark_dirty
        jmp .ret1

    .k_scroll_up:
        cmp r14b, 'k'
        je .do_up
        cmp r13d, EV_KEY_UP
        jne .k_pan_l
    .do_up:
        mov eax, [rbx + GuiApp.focus_pane]
        imul eax, GuiPane.SIZE
        cmp qword [rbx + GuiApp.panes + rax + GuiPane.sel_row], 0
        je .ret0
        sub qword [rbx + GuiApp.panes + rax + GuiPane.sel_row], 1
        mov rcx, [rbx + GuiApp.panes + rax + GuiPane.sel_row]
        cmp rcx, [rbx + GuiApp.panes + rax + GuiPane.scroll_top]
        jae .up_sync
        mov [rbx + GuiApp.panes + rax + GuiPane.scroll_top], rcx
    .up_sync:
        cmp dword [rbx + GuiApp.panes + rax + GuiPane.view_id], mdl.VIEW_EVENTS
        jne .dirty_focus
        mov rdi, [rbx + GuiApp.model_ctx]
        mov rsi, [rbx + GuiApp.panes + rax + GuiPane.sel_row]
        lea rdx, [rbx + GuiApp.cursor]
        mov rax, [rbx + GuiApp.vtable]
        mov rax, [rax + mdl.UiModelVtable.seek_seq]
        call rax // advise:contract mdl.ui_vfn_seek_seq
        mov rdi, rbx
        mov esi, DIRTY_ALL
        call gui_mark_dirty
        jmp .ret1

    .k_pan_l:
        // 'h' / Left: pan timeline left by 10%
        cmp r14b, 'h'
        je .do_pan_l
        cmp r13d, EV_KEY_LEFT
        jne .k_pan_r
    .do_pan_l:
        mov rax, [rbx + GuiApp.tl_t1]
        sub rax, [rbx + GuiApp.tl_t0]
        shr rax, 3
        cmp rax, 1
        jae .pl_step
        mov eax, 1
    .pl_step:
        mov rcx, [rbx + GuiApp.tl_t0]
        cmp rcx, rax
        jb .pl_clamp0
        sub rcx, rax
        sub [rbx + GuiApp.tl_t1], rax
        mov [rbx + GuiApp.tl_t0], rcx
        jmp .pl_seek
    .pl_clamp0:
        sub [rbx + GuiApp.tl_t1], rcx
        mov qword [rbx + GuiApp.tl_t0], 0
    .pl_seek:
        mov rax, [rbx + GuiApp.tl_t0]
        add rax, [rbx + GuiApp.tl_t1]
        shr rax, 1
        mov rdi, [rbx + GuiApp.model_ctx]
        mov rsi, rax
        lea rdx, [rbx + GuiApp.cursor]
        mov rax, [rbx + GuiApp.vtable]
        mov rax, [rax + mdl.UiModelVtable.seek_time]
        call rax // advise:contract mdl.ui_vfn_seek_time
        mov rdi, rbx
        mov esi, DIRTY_ALL
        call gui_mark_dirty
        jmp .ret1

    .k_pan_r:
        // 'l' / Right: pan timeline right by 10%
        cmp r14b, 'l'
        je .do_pan_r
        cmp r13d, EV_KEY_RIGHT
        jne .k_zoom_in
    .do_pan_r:
        mov rax, [rbx + GuiApp.tl_t1]
        sub rax, [rbx + GuiApp.tl_t0]
        shr rax, 3
        cmp rax, 1
        jae .pr_step
        mov eax, 1
    .pr_step:
        add [rbx + GuiApp.tl_t0], rax
        add [rbx + GuiApp.tl_t1], rax
        mov rax, [rbx + GuiApp.tl_t0]
        add rax, [rbx + GuiApp.tl_t1]
        shr rax, 1
        mov rdi, [rbx + GuiApp.model_ctx]
        mov rsi, rax
        lea rdx, [rbx + GuiApp.cursor]
        mov rax, [rbx + GuiApp.vtable]
        mov rax, [rax + mdl.UiModelVtable.seek_time]
        call rax // advise:contract mdl.ui_vfn_seek_time
        mov rdi, rbx
        mov esi, DIRTY_ALL
        call gui_mark_dirty
        jmp .ret1

    .k_zoom_in:
        cmp r14b, '+'
        je .do_zi
        cmp r14b, '='
        jne .k_zoom_out
    .do_zi:
        mov rax, [rbx + GuiApp.tl_t1]
        sub rax, [rbx + GuiApp.tl_t0]
        shr rax, 2
        cmp rax, 1
        jb .ret0
        add [rbx + GuiApp.tl_t0], rax
        sub [rbx + GuiApp.tl_t1], rax
        mov rdi, rbx
        mov esi, DIRTY_ALL
        call gui_mark_dirty
        jmp .ret1

    .k_zoom_out:
        cmp r14b, '-'
        je .do_zo
        cmp r14b, '_'
        jne .k_fmt
    .do_zo:
        mov rax, [rbx + GuiApp.tl_t1]
        sub rax, [rbx + GuiApp.tl_t0]
        shr rax, 1
        cmp rax, 1
        jae .zo_ok
        mov eax, 1
    .zo_ok:
        mov rcx, [rbx + GuiApp.tl_t0]
        cmp rcx, rax
        jae .zo_sub
        mov qword [rbx + GuiApp.tl_t0], 0
        jmp .zo_hi
    .zo_sub:
        sub [rbx + GuiApp.tl_t0], rax
    .zo_hi:
        add [rbx + GuiApp.tl_t1], rax
        mov rdi, rbx
        mov esi, DIRTY_ALL
        call gui_mark_dirty
        jmp .ret1

    .k_fmt:
        cmp r14b, 'f'
        jne .k_space
        mov eax, [rbx + GuiApp.reg_fmt]
        add eax, 1
        and eax, 3
        mov [rbx + GuiApp.reg_fmt], eax
        jmp .dirty_focus

    .k_space:
        cmp r14b, 'a'
        jne .k_isa
        mov eax, [rbx + GuiApp.cursor + mdl.UiCursor.addr_space]
        add eax, 1
        and eax, 7
        mov [rbx + GuiApp.cursor + mdl.UiCursor.addr_space], eax
        jmp .dirty_focus

    .k_isa:
        cmp r14b, 'i'
        jne .ret0
        xor dword [rbx + GuiApp.cursor + mdl.UiCursor.isa_mode], 1
        jmp .dirty_focus

    .on_btn:
        // Left click press: focus pane under (x, y); if timeline, seek cursor
        cmp dword [r12 + gwl.GuiInputEvent.val], 1
        jne .ret0
        mov r13d, [r12 + gwl.GuiInputEvent.aux]
        mov r14d, r13d
        and r13d, 0xffff            // mouse x
        shr r14d, 16                // mouse y

        xor ecx, ecx
    .hit_lp:
        cmp ecx, [rbx + GuiApp.pane_count]
        jae .ret0
        mov eax, ecx
        imul eax, GuiPane.SIZE
        mov edx, [rbx + GuiApp.panes + rax + GuiPane.rect + gv.GuiRect.x]
        cmp r13d, edx
        jl .hit_nxt
        add edx, [rbx + GuiApp.panes + rax + GuiPane.rect + gv.GuiRect.w]
        cmp r13d, edx
        jge .hit_nxt
        mov edx, [rbx + GuiApp.panes + rax + GuiPane.rect + gv.GuiRect.y]
        cmp r14d, edx
        jl .hit_nxt
        add edx, [rbx + GuiApp.panes + rax + GuiPane.rect + gv.GuiRect.h]
        cmp r14d, edx
        jge .hit_nxt

        // Hit pane ecx!
        mov [rbx + GuiApp.focus_pane], ecx
        // If timeline pane, seek time proportional to click X
        cmp dword [rbx + GuiApp.panes + rax + GuiPane.view_id], mdl.VIEW_TIMELINE
        jne .hit_dirty
        mov edx, [rbx + GuiApp.panes + rax + GuiPane.rect + gv.GuiRect.x]
        add edx, 44
        sub r13d, edx
        js .hit_dirty
        mov r8d, [rbx + GuiApp.panes + rax + GuiPane.rect + gv.GuiRect.w]
        sub r8d, 52
        cmp r8d, 16
        jl .hit_dirty
        cmp r13d, r8d
        jge .hit_dirty
        mov rax, [rbx + GuiApp.tl_t1]
        sub rax, [rbx + GuiApp.tl_t0]
        imul rax, r13
        xor edx, edx
        div r8
        add rax, [rbx + GuiApp.tl_t0]
        mov rdi, [rbx + GuiApp.model_ctx]
        mov rsi, rax
        lea rdx, [rbx + GuiApp.cursor]
        mov rax, [rbx + GuiApp.vtable]
        mov rax, [rax + mdl.UiModelVtable.seek_time]
        call rax // advise:contract mdl.ui_vfn_seek_time
    .hit_dirty:
        mov rdi, rbx
        mov esi, DIRTY_ALL
        call gui_mark_dirty
        jmp .ret1
    .hit_nxt:
        add ecx, 1
        jmp .hit_lp

    .on_scroll:
        // Scroll wheel: positive = down, negative = up
        mov eax, [r12 + gwl.GuiInputEvent.val]
        test eax, eax
        jz .ret0
        js .do_up
        jmp .do_dn

    .dirty_focus:
        mov ecx, [rbx + GuiApp.focus_pane]
        mov esi, 1
        shl esi, cl
        mov rdi, rbx
        call gui_mark_dirty
    .ret1:
        mov eax, 1
        jmp .done
    .ret0:
        xor eax, eax
    .done:
    end
    ret
end
