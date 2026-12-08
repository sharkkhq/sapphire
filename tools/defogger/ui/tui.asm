// tools/defogger/ui/tui.asm — Layer 2: Freestanding Tiling TUI Controller, Layout & Command Line
// Zero OS calls, zero heap allocations, 0 bytes emitted on import.
// Drives TermGrid (term.asm), Views (widgets.asm), UiModelVtable & UiCmdTable (model.asm).

if_arch x86_64
else
    assert 0
end

bits 64

import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/ui/term.asm" as term
import "defogger/ui/model.asm" as mdl
import "defogger/ui/widgets.asm" as wid

TUI_MAX_PANES      = 4
TUI_CMD_CAP        = 96
TUI_HIST_MAX       = 16
TUI_HIST_STRIDE    = 64
TUI_STATUS_CAP     = 128

LAYOUT_OVERVIEW    = 0      // 4 panes: Source, Regs, Timeline, Events
LAYOUT_PERF        = 1      // 3 panes: Timeline (top), Counters (BL), Contract (BR)
LAYOUT_MEM_PKT     = 2      // 2 panes: Memory (L), Packets (R)
LAYOUT_SINGLE      = 3      // 1 pane:  Focused view full-screen

struct PaneState
    view_id:    u32         // +0  VIEW_*
    _pad0:      u32         // +4
    scroll_top: u64         // +8
    sel_row:    u64         // +16
    rect:       u8[16]      // +24 Rect (x,y,w,h)
end
assert PaneState.SIZE == 40

struct TuiApp
    grid:          u64      // +0  TermGrid*
    vtable:        u64      // +8  UiModelVtable*
    model_ctx:     u64      // +16 caller model context
    cmd_table:     u64      // +24 UiCmdTable* (defaults to tui_default_cmd_table)
    lod_buf:       u64      // +32 KidxLodBucket[WIDGET_MAX_LOD_COLS]*

    cursor:        u8[64]   // +40 UiCursor
    summary:       u8[96]   // +104 UiSummary
    panes:         u8[160]  // +200 PaneState[4]

    layout_id:     u32      // +360 0..3
    pane_count:    u32      // +364 1..4
    focus_pane:    u32      // +368 0..pane_count-1
    zoomed:        u32      // +372 1 = maximize focus_pane
    quit_flag:     u32      // +376 1 = exit loop
    cmd_mode:      u32      // +380 1 = typing in ':' command line
    in_paste:      u32      // +384 1 = inside bracketed paste
    reg_fmt:       u32      // +388 REGFMT_*
    mem_fmt:       u32      // +392 MEMFMT_*
    pkt_view_mask: u32      // +396 PM4_VIEW_* (default 7 = ALL)
    help_open:     u32      // +400 1 = show help banner
    _pad1:         u32      // +404

    tl_t0:         u64      // +408 timeline viewport start
    tl_t1:         u64      // +416 timeline viewport end
    mem_base:      u64      // +424 memory viewport base address

    cmd_len:       u32      // +432 current command line length
    hist_count:    u32      // +436 stored history entries
    hist_head:     u32      // +440 next write slot
    hist_cursor:   i32      // +444 -1 = not browsing, else offset from head
    status_len:    u32      // +448
    _pad2:         u32      // +452

    cmd_buf:       u8[96]   // +456
    status_buf:    u8[128]  // +552
    hist_buf:      u8[1024] // +680 16 * 64B command history
end
assert TuiApp.SIZE == 1704

// ---- Contracts ----
contract init
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 800
    stack_net 0
end

contract set_layout
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, r8..r11, flags
    stack_max 8
    stack_net 0
end

contract compute_rects
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract set_status
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract render_frame
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1376
    stack_net 0
end

contract handle_key
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 960
    stack_net 0
end

contract complete_cmd
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract exec_cmd
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 896
    stack_net 0
end

contract tui_parse_u64
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, r8, r9, flags
    stack_max 0
    stack_net 0
end

// Command handlers
contract cmd_seek
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 832
    stack_net 0
end

contract cmd_seq
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 832
    stack_net 0
end

contract cmd_view
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract cmd_layout
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract cmd_mem
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract cmd_regfmt
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract cmd_space
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract cmd_isa
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract cmd_color
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract cmd_help
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract cmd_quit
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 0
    stack_net 0
end

region rodata, align=8

s_top_prefix:   byte " Defogger TUI | "
S_TOP_PRE_LEN = $ - s_top_prefix
s_top_ev:       byte " | ev="
s_top_t:        byte " | t="
s_top_seq:      byte " | seq="
s_top_pc:       byte " | pc="
s_top_lay:      byte " | L"

s_hint_bar:     byte " :cmd | Tab:pane | 1-4:layout | v:view | z:zoom | +/-:tl-zoom | h/l:pan | j/k:scroll | q:quit"
S_HINT_BAR_LEN = 93
s_help_msg:     byte "Cmds: seek <t> | seq <n> | view <name> | layout <1-4> | x <addr> | regfmt | space | isa | color | quit"
S_HELP_MSG_LEN = 102
s_unk_cmd:      byte "Unknown command (try :help)"
S_UNK_CMD_LEN = 27
s_seek_ok:      byte "Seek OK"
S_SEEK_OK_LEN = 7
s_seek_err:     byte "Seek out of range"
S_SEEK_ERR_LEN = 17
s_ok_msg:       byte "OK"
S_OK_MSG_LEN = 2

// Command names & help strings
s_cn_seek:      byte "seek"
s_ch_seek:      byte "seek <tick>"
s_cn_seq:       byte "seq"
s_ch_seq:       byte "seq <event_seq>"
s_cn_view:      byte "view"
s_ch_view:      byte "view <source|regs|mem|packets|timeline|events|counters|contract>"
s_cn_layout:    byte "layout"
s_ch_layout:    byte "layout <1..4>"
s_cn_x:         byte "x"
s_ch_x:         byte "x <addr>"
s_cn_regfmt:    byte "regfmt"
s_ch_regfmt:    byte "regfmt <hex|u32|f32|u8>"
s_cn_space:     byte "space"
s_ch_space:     byte "space <0..7>"
s_cn_isa:       byte "isa"
s_ch_isa:       byte "isa <x86|a64>"
s_cn_color:     byte "color"
s_ch_color:     byte "color <truecolor|256>"
s_cn_help:      byte "help"
s_ch_help:      byte "show commands"
s_cn_quit:      byte "quit"
s_ch_quit:      byte "exit TUI"

align 8
tui_default_cmds:
    qword s_cn_seek,   4,  s_ch_seek,   11, cmd_seek
    qword s_cn_seq,    3,  s_ch_seq,    15, cmd_seq
    qword s_cn_view,   4,  s_ch_view,   64, cmd_view
    qword s_cn_layout, 6,  s_ch_layout, 13, cmd_layout
    qword s_cn_x,      1,  s_ch_x,      8,  cmd_mem
    qword s_cn_regfmt, 6,  s_ch_regfmt, 23, cmd_regfmt
    qword s_cn_space,  5,  s_ch_space,  12, cmd_space
    qword s_cn_isa,    3,  s_ch_isa,    13, cmd_isa
    qword s_cn_color,  5,  s_ch_color,  21, cmd_color
    qword s_cn_help,   4,  s_ch_help,   13, cmd_help
    qword s_cn_quit,   4,  s_ch_quit,   8,  cmd_quit

TUI_DEFAULT_CMD_COUNT = 11

tui_default_cmd_table:
    qword tui_default_cmds
    qword TUI_DEFAULT_CMD_COUNT

end

region text, align=16

// tui_parse_u64(rdi=ptr, rsi=len) -> (rax=val, rdx=ok)
tui_parse_u64:
    test rsi, rsi
    jz .pu_fail
    xor eax, eax
    xor r8d, r8d
    cmp rsi, 3
    jb .pu_dec
    cmp byte [rdi], '0'
    jne .pu_dec
    movzx ecx, byte [rdi + 1]
    cmp cl, 'x'
    je .pu_hex_s
    cmp cl, 'X'
    jne .pu_dec
.pu_hex_s:
    mov r8d, 2
.pu_hex_lp:
    cmp r8, rsi
    jae .pu_ok
    movzx ecx, byte [rdi + r8]
    cmp cl, '0'
    jb .pu_fail
    cmp cl, '9'
    jbe .pu_hd
    cmp cl, 'a'
    jb .pu_hu
    cmp cl, 'f'
    jbe .pu_hl
    jmp .pu_fail
.pu_hu:
    cmp cl, 'A'
    jb .pu_fail
    cmp cl, 'F'
    ja .pu_fail
    sub ecx, 'A' - 10
    jmp .pu_hadd
.pu_hl:
    sub ecx, 'a' - 10
    jmp .pu_hadd
.pu_hd:
    sub ecx, '0'
.pu_hadd:
    shl rax, 4
    or rax, rcx
    inc r8
    jmp .pu_hex_lp
.pu_dec:
    cmp r8, rsi
    jae .pu_ok
    movzx ecx, byte [rdi + r8]
    cmp cl, '0'
    jb .pu_fail
    cmp cl, '9'
    ja .pu_fail
    sub ecx, '0'
    imul rax, 10
    add rax, rcx
    inc r8
    jmp .pu_dec
.pu_ok:
    mov edx, 1
    ret
.pu_fail:
    xor eax, eax
    xor edx, edx
    ret

// set_status(rdi=TuiApp*, rsi=str_ptr, rdx=str_len)
set_status:
    cmp rdx, TUI_STATUS_CAP
    jbe .ss_ok
    mov edx, TUI_STATUS_CAP
.ss_ok:
    mov dword [rdi + TuiApp.status_len], edx
    xor ecx, ecx
.ss_cp:
    cmp rcx, rdx
    jae .ss_done
    mov al, byte [rsi + rcx]
    mov byte [rdi + TuiApp.status_buf + rcx], al
    inc rcx
    jmp .ss_cp
.ss_done:
    ret

// init(rdi=TuiApp*, rsi=TermGrid*, rdx=UiModelVtable*, rcx=model_ctx, r8=lod_buf, r9=UiCmdTable* or 0)
init:
    push rbx
    push r12
    mov rbx, rdi

    // Zero TuiApp (1704 bytes = 213 qwords)
    xor eax, eax
    mov r10d, 213
    mov r11, rbx
.ti_z:
    mov qword [r11], rax
    add r11, 8
    dec r10d
    jnz .ti_z

    mov qword [rbx + TuiApp.grid], rsi
    mov qword [rbx + TuiApp.vtable], rdx
    mov qword [rbx + TuiApp.model_ctx], rcx
    mov qword [rbx + TuiApp.lod_buf], r8
    test r9, r9
    jnz .ti_cmd_ok
    lea r9, [rel tui_default_cmd_table]
.ti_cmd_ok:
    mov qword [rbx + TuiApp.cmd_table], r9
    mov dword [rbx + TuiApp.pkt_view_mask], 7       // Symbolic | Bitfield | Raw
    mov dword [rbx + TuiApp.hist_cursor], -1
    mov dword [rbx + TuiApp.cursor + mdl.UiCursor.addr_space], ev.ADDR_SPACE_CPU_VIRT
    mov qword [rbx + TuiApp.mem_base], 0x401000

    // Query initial summary
    mov rdi, qword [rbx + TuiApp.model_ctx]
    lea rsi, [rbx + TuiApp.summary]
    mov rax, qword [rbx + TuiApp.vtable]
    call qword [rax + mdl.UiModelVtable.get_summary] // advise:contract mdl.ui_vfn_get_summary

    // Initialize timeline viewport [tick_min, tick_max + 1]
    mov rax, qword [rbx + TuiApp.summary + mdl.UiSummary.tick_min]
    mov rcx, qword [rbx + TuiApp.summary + mdl.UiSummary.tick_max]
    cmp rcx, rax
    ja .ti_tl_ok
    lea rcx, [rax + 1000]
.ti_tl_ok:
    mov qword [rbx + TuiApp.tl_t0], rax
    mov qword [rbx + TuiApp.tl_t1], rcx
    mov qword [rbx + TuiApp.cursor + mdl.UiCursor.cursor_time], rax
    mov qword [rbx + TuiApp.cursor + mdl.UiCursor.cursor_pc], 0x401000
    mov eax, dword [rbx + TuiApp.summary + mdl.UiSummary.has_ktr]
    mov dword [rbx + TuiApp.cursor + mdl.UiCursor.has_trace], eax

    // If trace present, seek to seq 0 to populate initial cursor & regs
    test eax, eax
    jz .ti_layout
    mov rdi, qword [rbx + TuiApp.model_ctx]
    xor esi, esi
    lea rdx, [rbx + TuiApp.cursor]
    mov rax, qword [rbx + TuiApp.vtable]
    call qword [rax + mdl.UiModelVtable.seek_seq] // advise:contract mdl.ui_vfn_seek_seq

.ti_layout:
    mov rdi, rbx
    mov esi, LAYOUT_OVERVIEW
    call set_layout

    mov rdi, rbx
    lea rsi, [rel s_hint_bar]
    mov edx, S_HINT_BAR_LEN
    call set_status

    pop r12
    pop rbx
    ret

// set_layout(rdi=TuiApp*, rsi=layout_id 0..3)
set_layout:
    and esi, 3
    mov dword [rdi + TuiApp.layout_id], esi
    mov dword [rdi + TuiApp.zoomed], 0
    mov dword [rdi + TuiApp.focus_pane], 0

    cmp esi, LAYOUT_OVERVIEW
    je .tl_ov
    cmp esi, LAYOUT_PERF
    je .tl_perf
    cmp esi, LAYOUT_MEM_PKT
    je .tl_mp
    // LAYOUT_SINGLE: keep pane 0's current view
    mov dword [rdi + TuiApp.pane_count], 1
    jmp .tl_rects

.tl_ov:
    mov dword [rdi + TuiApp.pane_count], 4
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.view_id], mdl.VIEW_SOURCE
    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.view_id], mdl.VIEW_REGS
    mov dword [rdi + TuiApp.panes + 2*PaneState.SIZE + PaneState.view_id], mdl.VIEW_TIMELINE
    mov dword [rdi + TuiApp.panes + 3*PaneState.SIZE + PaneState.view_id], mdl.VIEW_EVENTS
    jmp .tl_rects

.tl_perf:
    mov dword [rdi + TuiApp.pane_count], 3
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.view_id], mdl.VIEW_TIMELINE
    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.view_id], mdl.VIEW_COUNTERS
    mov dword [rdi + TuiApp.panes + 2*PaneState.SIZE + PaneState.view_id], mdl.VIEW_CONTRACT
    jmp .tl_rects

.tl_mp:
    mov dword [rdi + TuiApp.pane_count], 2
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.view_id], mdl.VIEW_MEM
    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.view_id], mdl.VIEW_PACKETS

.tl_rects:
    call compute_rects
    ret

// compute_rects(rdi=TuiApp*)
// Computes tiling Rect(x,y,w,h) for each active pane inside [0..cols, 1..rows-2].
compute_rects:
    mov rax, qword [rdi + TuiApp.grid]
    mov r8d, dword [rax + term.TermGrid.cols]       // W
    mov r9d, dword [rax + term.TermGrid.rows]       // H
    cmp r9d, 4
    jae .tcr_h_ok
    mov r9d, 4
.tcr_h_ok:
    sub r9d, 2                                      // body_h = rows - 2 (top + bottom bars)

    // If zoomed or LAYOUT_SINGLE, give focused pane full body
    cmp dword [rdi + TuiApp.zoomed], 0
    jne .tcr_single
    cmp dword [rdi + TuiApp.layout_id], LAYOUT_SINGLE
    je .tcr_single

    mov eax, dword [rdi + TuiApp.layout_id]
    cmp eax, LAYOUT_OVERVIEW
    je .tcr_ov
    cmp eax, LAYOUT_PERF
    je .tcr_perf

    // LAYOUT_MEM_PKT: 2 vertical columns (50% / 50%)
    mov r10d, r8d
    shr r10d, 1                                     // lw
    mov r11d, r8d
    sub r11d, r10d                                  // rw
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.rect + wid.Rect.x], 0
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.rect + wid.Rect.y], 1
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.rect + wid.Rect.w], r10d
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.rect + wid.Rect.h], r9d

    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.rect + wid.Rect.x], r10d
    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.rect + wid.Rect.y], 1
    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.rect + wid.Rect.w], r11d
    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.rect + wid.Rect.h], r9d
    ret

.tcr_ov:
    // 2x2 grid: top_h = body_h / 2, left_w = (W * 58) / 100
    mov eax, r8d
    imul eax, 58
    xor edx, edx
    mov ecx, 100
    div ecx
    mov r10d, eax                                   // lw
    mov r11d, r8d
    sub r11d, r10d                                  // rw
    mov ecx, r9d
    shr ecx, 1                                      // th
    mov edx, r9d
    sub edx, ecx                                    // bh
    lea eax, [ecx + 1]                              // by = 1 + th

    // Pane 0 (TL)
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.rect + wid.Rect.x], 0
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.rect + wid.Rect.y], 1
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.rect + wid.Rect.w], r10d
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.rect + wid.Rect.h], ecx
    // Pane 1 (TR)
    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.rect + wid.Rect.x], r10d
    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.rect + wid.Rect.y], 1
    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.rect + wid.Rect.w], r11d
    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.rect + wid.Rect.h], ecx
    // Pane 2 (BL)
    mov dword [rdi + TuiApp.panes + 2*PaneState.SIZE + PaneState.rect + wid.Rect.x], 0
    mov dword [rdi + TuiApp.panes + 2*PaneState.SIZE + PaneState.rect + wid.Rect.y], eax
    mov dword [rdi + TuiApp.panes + 2*PaneState.SIZE + PaneState.rect + wid.Rect.w], r10d
    mov dword [rdi + TuiApp.panes + 2*PaneState.SIZE + PaneState.rect + wid.Rect.h], edx
    // Pane 3 (BR)
    mov dword [rdi + TuiApp.panes + 3*PaneState.SIZE + PaneState.rect + wid.Rect.x], r10d
    mov dword [rdi + TuiApp.panes + 3*PaneState.SIZE + PaneState.rect + wid.Rect.y], eax
    mov dword [rdi + TuiApp.panes + 3*PaneState.SIZE + PaneState.rect + wid.Rect.w], r11d
    mov dword [rdi + TuiApp.panes + 3*PaneState.SIZE + PaneState.rect + wid.Rect.h], edx
    ret

.tcr_perf:
    // Top full-width (45%), bottom 2 columns (50% / 50%)
    mov ecx, r9d
    shr ecx, 1                                      // th
    mov edx, r9d
    sub edx, ecx                                    // bh
    lea eax, [ecx + 1]                              // by
    mov r10d, r8d
    shr r10d, 1                                     // lw
    mov r11d, r8d
    sub r11d, r10d                                  // rw

    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.rect + wid.Rect.x], 0
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.rect + wid.Rect.y], 1
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.rect + wid.Rect.w], r8d
    mov dword [rdi + TuiApp.panes + 0*PaneState.SIZE + PaneState.rect + wid.Rect.h], ecx

    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.rect + wid.Rect.x], 0
    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.rect + wid.Rect.y], eax
    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.rect + wid.Rect.w], r10d
    mov dword [rdi + TuiApp.panes + 1*PaneState.SIZE + PaneState.rect + wid.Rect.h], edx

    mov dword [rdi + TuiApp.panes + 2*PaneState.SIZE + PaneState.rect + wid.Rect.x], r10d
    mov dword [rdi + TuiApp.panes + 2*PaneState.SIZE + PaneState.rect + wid.Rect.y], eax
    mov dword [rdi + TuiApp.panes + 2*PaneState.SIZE + PaneState.rect + wid.Rect.w], r11d
    mov dword [rdi + TuiApp.panes + 2*PaneState.SIZE + PaneState.rect + wid.Rect.h], edx
    ret

.tcr_single:
    mov ecx, dword [rdi + TuiApp.focus_pane]
    imul rcx, PaneState.SIZE
    mov dword [rdi + TuiApp.panes + rcx + PaneState.rect + wid.Rect.x], 0
    mov dword [rdi + TuiApp.panes + rcx + PaneState.rect + wid.Rect.y], 1
    mov dword [rdi + TuiApp.panes + rcx + PaneState.rect + wid.Rect.w], r8d
    mov dword [rdi + TuiApp.panes + rcx + PaneState.rect + wid.Rect.h], r9d
    ret

// render_frame(rdi=TuiApp*)
// Pure model->cells frame build into grid.back_buf. Does NOT perform any OS I/O.
render_frame:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 256
    // [rsp+0..87]=ViewRenderCtx (88B), [rsp+96..255]=tmp_bar_buf (160B)
    mov rbx, rdi
    call compute_rects

    mov r12, qword [rbx + TuiApp.grid]
    mov r13d, dword [r12 + term.TermGrid.cols]
    mov r14d, dword [r12 + term.TermGrid.rows]

    // ---- 1. Top status bar (row 0) ----
    mov rdi, r12
    xor esi, esi
    mov edx, 1
    shl rdx, 32
    or rdx, r13
    mov ecx, ' '
    mov r8d, term.COL_FG_ACTIVE
    mov r9d, term.COL_BG_BAR
    call term.term_fill_rect

    // Format top bar text into [rsp+96..255]
    lea r15, [rsp + 96]
    xor ebp, ebp
    // " Defogger TUI | "
    lea r8, [rel s_top_prefix]
    xor ecx, ecx
.trf_tp1:
    cmp ecx, S_TOP_PRE_LEN
    jae .trf_tp2
    mov al, byte [r8 + rcx]
    mov byte [r15 + rbp], al
    inc ebp
    inc ecx
    jmp .trf_tp1
.trf_tp2:
    // mode_str
    mov ecx, dword [rbx + TuiApp.summary + mdl.UiSummary.mode_len]
    xor edx, edx
.trf_tp3:
    cmp edx, ecx
    jae .trf_tp4
    mov al, byte [rbx + TuiApp.summary + mdl.UiSummary.mode_str + rdx]
    mov byte [r15 + rbp], al
    inc ebp
    inc edx
    jmp .trf_tp3
.trf_tp4:
    // " | ev="
    lea r8, [rel s_top_ev]
    mov ecx, 6
    xor edx, edx
.trf_ev_s:
    mov al, byte [r8 + rdx]
    mov byte [r15 + rbp], al
    inc ebp
    inc edx
    cmp edx, ecx
    jb .trf_ev_s
    lea rdi, [r15 + rbp]
    mov rsi, qword [rbx + TuiApp.summary + mdl.UiSummary.total_events]
    call wid.fmt_u64
    add ebp, eax
    // " | t="
    lea r8, [rel s_top_t]
    mov ecx, 5
    xor edx, edx
.trf_t_s:
    mov al, byte [r8 + rdx]
    mov byte [r15 + rbp], al
    inc ebp
    inc edx
    cmp edx, ecx
    jb .trf_t_s
    lea rdi, [r15 + rbp]
    mov rsi, qword [rbx + TuiApp.cursor + mdl.UiCursor.cursor_time]
    call wid.fmt_u64
    add ebp, eax
    // " | seq="
    lea r8, [rel s_top_seq]
    mov ecx, 7
    xor edx, edx
.trf_seq_s:
    mov al, byte [r8 + rdx]
    mov byte [r15 + rbp], al
    inc ebp
    inc edx
    cmp edx, ecx
    jb .trf_seq_s
    lea rdi, [r15 + rbp]
    mov rsi, qword [rbx + TuiApp.cursor + mdl.UiCursor.cursor_seq]
    call wid.fmt_u64
    add ebp, eax
    // " | L<N>"
    lea r8, [rel s_top_lay]
    mov ecx, 4
    xor edx, edx
.trf_lay_s:
    mov al, byte [r8 + rdx]
    mov byte [r15 + rbp], al
    inc ebp
    inc edx
    cmp edx, ecx
    jb .trf_lay_s
    mov eax, dword [rbx + TuiApp.layout_id]
    add al, '1'
    mov byte [r15 + rbp], al
    inc ebp

    mov rdi, r12
    xor esi, esi
    mov rdx, r15
    mov ecx, ebp
    mov r8d, term.COL_FG_ACTIVE
    mov r9, r13
    shl r9, 48
    mov eax, term.ATTR_BOLD
    shl rax, 32
    or r9, rax
    or r9, term.COL_BG_BAR
    call term.term_put_str

    // ---- 2. Render visible panes ----
    xor ebp, ebp                    // pane_idx = 0..pane_count-1
.trf_pane_lp:
    cmp ebp, dword [rbx + TuiApp.pane_count]
    jae .trf_bottom_bar

    // If zoomed, skip non-focused panes
    cmp dword [rbx + TuiApp.zoomed], 0
    je .trf_p_go
    cmp ebp, dword [rbx + TuiApp.focus_pane]
    jne .trf_pane_next

.trf_p_go:
    imul rax, rbp, PaneState.SIZE
    lea r15, [rbx + TuiApp.panes + rax]     // PaneState*

    // Populate ViewRenderCtx at [rsp+0]
    lea rax, [rbx + TuiApp.cursor]
    mov qword [rsp + wid.ViewRenderCtx.cursor], rax
    lea rax, [rbx + TuiApp.summary]
    mov qword [rsp + wid.ViewRenderCtx.summary], rax
    mov rax, qword [rbx + TuiApp.lod_buf]
    mov qword [rsp + wid.ViewRenderCtx.lod_buf], rax
    mov rax, qword [r15 + PaneState.scroll_top]
    mov qword [rsp + wid.ViewRenderCtx.scroll_top], rax
    mov rax, qword [r15 + PaneState.sel_row]
    mov qword [rsp + wid.ViewRenderCtx.sel_row], rax
    mov rax, qword [rbx + TuiApp.tl_t0]
    mov qword [rsp + wid.ViewRenderCtx.tl_t0], rax
    mov rax, qword [rbx + TuiApp.tl_t1]
    mov qword [rsp + wid.ViewRenderCtx.tl_t1], rax
    mov rax, qword [rbx + TuiApp.mem_base]
    mov qword [rsp + wid.ViewRenderCtx.mem_base], rax
    mov eax, dword [rbx + TuiApp.reg_fmt]
    mov dword [rsp + wid.ViewRenderCtx.reg_fmt], eax
    mov eax, dword [rbx + TuiApp.mem_fmt]
    mov dword [rsp + wid.ViewRenderCtx.mem_fmt], eax
    mov eax, dword [rbx + TuiApp.cursor + mdl.UiCursor.addr_space]
    mov dword [rsp + wid.ViewRenderCtx.addr_space], eax
    mov eax, dword [rbx + TuiApp.pkt_view_mask]
    mov dword [rsp + wid.ViewRenderCtx.pkt_view_mask], eax
    mov eax, dword [rbx + TuiApp.cursor + mdl.UiCursor.isa_mode]
    mov dword [rsp + wid.ViewRenderCtx.isa_mode], eax
    xor eax, eax
    cmp ebp, dword [rbx + TuiApp.focus_pane]
    sete al
    mov dword [rsp + wid.ViewRenderCtx.active], eax

    // Dispatch by view_id
    mov rdi, r12
    mov rsi, qword [rbx + TuiApp.vtable]
    mov rdx, qword [rbx + TuiApp.model_ctx]
    lea rcx, [r15 + PaneState.rect]
    mov r8, rsp

    mov eax, dword [r15 + PaneState.view_id]
    cmp eax, mdl.VIEW_SOURCE
    je .trf_v_src
    cmp eax, mdl.VIEW_REGS
    je .trf_v_reg
    cmp eax, mdl.VIEW_MEM
    je .trf_v_mem
    cmp eax, mdl.VIEW_PACKETS
    je .trf_v_pkt
    cmp eax, mdl.VIEW_TIMELINE
    je .trf_v_tl
    cmp eax, mdl.VIEW_EVENTS
    je .trf_v_ev
    cmp eax, mdl.VIEW_COUNTERS
    je .trf_v_cnt
    call wid.render_contract
    jmp .trf_pane_next
.trf_v_src:
    call wid.render_source
    jmp .trf_pane_next
.trf_v_reg:
    call wid.render_regs
    jmp .trf_pane_next
.trf_v_mem:
    call wid.render_mem
    jmp .trf_pane_next
.trf_v_pkt:
    call wid.render_packets
    jmp .trf_pane_next
.trf_v_tl:
    call wid.render_timeline
    jmp .trf_pane_next
.trf_v_ev:
    call wid.render_events
    jmp .trf_pane_next
.trf_v_cnt:
    call wid.render_counters

.trf_pane_next:
    inc ebp
    jmp .trf_pane_lp

    // ---- 3. Bottom command / status bar (row rows - 1) ----
.trf_bottom_bar:
    lea eax, [r14d - 1]
    mov rsi, rax
    shl rsi, 32
    mov edx, 1
    shl rdx, 32
    or rdx, r13
    mov rdi, r12
    mov ecx, ' '
    mov r8d, term.COL_FG
    mov r9d, term.COL_BG_BAR
    call term.term_fill_rect

    cmp dword [rbx + TuiApp.cmd_mode], 0
    jne .trf_draw_cmd

    // Normal mode: hide cursor, draw status_buf
    mov dword [r12 + term.TermGrid.cursor_visible], 0
    mov rdi, r12
    lea eax, [r14d - 1]
    mov rsi, rax
    shl rsi, 32
    lea rdx, [rbx + TuiApp.status_buf]
    mov ecx, dword [rbx + TuiApp.status_len]
    mov r8d, term.COL_FG_DIM
    mov r9, r13
    shl r9, 48
    or r9, term.COL_BG_BAR
    call term.term_put_str
    jmp .trf_done

.trf_draw_cmd:
    // Command mode: draw ':' + cmd_buf and place visible cursor
    lea edx, [r14d - 1]
    mov rdi, r12
    xor esi, esi
    mov ecx, ':'
    mov r8d, term.COL_FG_WARN
    mov r9d, term.COL_BG_BAR
    call term.term_put_cell

    mov rdi, r12
    lea eax, [r14d - 1]
    mov rsi, rax
    shl rsi, 32
    or rsi, 1
    lea rdx, [rbx + TuiApp.cmd_buf]
    mov ecx, dword [rbx + TuiApp.cmd_len]
    mov r8d, term.COL_FG_ACTIVE
    lea rax, [r13 - 1]
    shl rax, 48
    mov r9, rax
    or r9, term.COL_BG_BAR
    call term.term_put_str

    mov eax, dword [rbx + TuiApp.cmd_len]
    inc eax
    mov dword [r12 + term.TermGrid.cursor_x], eax
    lea eax, [r14d - 1]
    mov dword [r12 + term.TermGrid.cursor_y], eax
    mov dword [r12 + term.TermGrid.cursor_visible], 1

.trf_done:
    add rsp, 256
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// ============================================================================
// Command Line Completion & Execution (fed by UiCmdTable)
// ============================================================================

// complete_cmd(rdi=TuiApp*) -> rax=1 if completed, 0 if no match
complete_cmd:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r8, qword [rbx + TuiApp.cmd_table]
    mov r9, qword [r8 + mdl.UiCmdTable.entries]
    mov r10, qword [r8 + mdl.UiCmdTable.count]
    mov r12d, dword [rbx + TuiApp.cmd_len]
    test r12d, r12d
    jz .tcc_none

    xor ecx, ecx                    // entry idx
.tcc_lp:
    cmp rcx, r10
    jae .tcc_none
    imul rax, rcx, mdl.UiCmdEntry.SIZE
    lea r11, [r9 + rax]
    mov rdx, qword [r11 + mdl.UiCmdEntry.name_len]
    cmp r12, rdx
    ja .tcc_next
    mov rsi, qword [r11 + mdl.UiCmdEntry.name_ptr]
    // Compare prefix cmd_buf[0..cmd_len) == name[0..cmd_len)
    xor r13d, r13d
.tcc_cmp:
    cmp r13d, r12d
    jae .tcc_match
    mov al, byte [rbx + TuiApp.cmd_buf + r13]
    cmp al, byte [rsi + r13]
    jne .tcc_next
    inc r13d
    jmp .tcc_cmp
.tcc_match:
    // Copy full command name + trailing space into cmd_buf
    xor r13d, r13d
.tcc_cp:
    cmp r13, rdx
    jae .tcc_sp
    cmp r13d, TUI_CMD_CAP - 2
    jae .tcc_sp
    mov al, byte [rsi + r13]
    mov byte [rbx + TuiApp.cmd_buf + r13], al
    inc r13
    jmp .tcc_cp
.tcc_sp:
    mov byte [rbx + TuiApp.cmd_buf + r13], ' '
    inc r13
    mov dword [rbx + TuiApp.cmd_len], r13d
    // Show command help in status bar
    mov rdi, rbx
    mov rsi, qword [r11 + mdl.UiCmdEntry.help_ptr]
    mov rdx, qword [r11 + mdl.UiCmdEntry.help_len]
    call set_status
    mov eax, 1
    pop r13
    pop r12
    pop rbx
    ret
.tcc_next:
    inc rcx
    jmp .tcc_lp
.tcc_none:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

// exec_cmd(rdi=TuiApp*) -> rax=0 ok, <0 err
exec_cmd:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi

    mov r12d, dword [rbx + TuiApp.cmd_len]
    test r12d, r12d
    jz .tce_done

    // Save into history ring buffer
    mov eax, dword [rbx + TuiApp.hist_head]
    and eax, TUI_HIST_MAX - 1
    imul rax, TUI_HIST_STRIDE
    lea r8, [rbx + TuiApp.hist_buf + rax]
    mov ecx, r12d
    cmp ecx, TUI_HIST_STRIDE - 1
    jbe .tce_hc_ok
    mov ecx, TUI_HIST_STRIDE - 1
.tce_hc_ok:
    xor edx, edx
.tce_hcp:
    cmp edx, ecx
    jae .tce_hdone
    mov al, byte [rbx + TuiApp.cmd_buf + rdx]
    mov byte [r8 + rdx], al
    inc edx
    jmp .tce_hcp
.tce_hdone:
    mov byte [r8 + rcx], 0
    inc dword [rbx + TuiApp.hist_head]
    cmp dword [rbx + TuiApp.hist_count], TUI_HIST_MAX
    jae .tce_parse
    inc dword [rbx + TuiApp.hist_count]

.tce_parse:
    // Split cmd_buf into name [0..r13) and trimmed arg [r14..r12)
    xor r13d, r13d
.tce_scan:
    cmp r13d, r12d
    jae .tce_arg
    cmp byte [rbx + TuiApp.cmd_buf + r13], ' '
    je .tce_arg
    inc r13d
    jmp .tce_scan
.tce_arg:
    mov r14d, r13d
.tce_sksp:
    cmp r14d, r12d
    jae .tce_lookup
    cmp byte [rbx + TuiApp.cmd_buf + r14], ' '
    jne .tce_lookup
    inc r14d
    jmp .tce_sksp

.tce_lookup:
    mov r8, qword [rbx + TuiApp.cmd_table]
    mov r9, qword [r8 + mdl.UiCmdTable.entries]
    mov r10, qword [r8 + mdl.UiCmdTable.count]
    xor ecx, ecx
.tce_lp:
    cmp rcx, r10
    jae .tce_unk
    imul rax, rcx, mdl.UiCmdEntry.SIZE
    lea r11, [r9 + rax]
    cmp qword [r11 + mdl.UiCmdEntry.name_len], r13
    jne .tce_next
    mov rsi, qword [r11 + mdl.UiCmdEntry.name_ptr]
    xor r15d, r15d
.tce_cmp:
    cmp r15d, r13d
    jae .tce_call
    mov al, byte [rbx + TuiApp.cmd_buf + r15]
    cmp al, byte [rsi + r15]
    jne .tce_next
    inc r15d
    jmp .tce_cmp
.tce_call:
    mov rdi, rbx
    lea rsi, [rbx + TuiApp.cmd_buf + r14]
    mov rdx, r12
    sub rdx, r14
    call qword [r11 + mdl.UiCmdEntry.handler] // advise:contract mdl.ui_cmd_handler
    jmp .tce_done
.tce_next:
    inc rcx
    jmp .tce_lp

.tce_unk:
    mov rdi, rbx
    lea rsi, [rel s_unk_cmd]
    mov edx, S_UNK_CMD_LEN
    call set_status

.tce_done:
    mov dword [rbx + TuiApp.cmd_len], 0
    mov dword [rbx + TuiApp.cmd_mode], 0
    mov dword [rbx + TuiApp.hist_cursor], -1
    xor eax, eax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Built-in Command Handlers ----
cmd_seek:
    push rbx
    mov rbx, rdi
    mov rdi, rsi
    mov rsi, rdx
    call tui_parse_u64
    test edx, edx
    jz .cs_err
    mov rdi, qword [rbx + TuiApp.model_ctx]
    mov rsi, rax
    lea rdx, [rbx + TuiApp.cursor]
    mov rax, qword [rbx + TuiApp.vtable]
    call qword [rax + mdl.UiModelVtable.seek_time] // advise:contract mdl.ui_vfn_seek_time
    test rax, rax
    js .cs_err
    mov rdi, rbx
    lea rsi, [rel s_seek_ok]
    mov edx, S_SEEK_OK_LEN
    call set_status
    xor eax, eax
    pop rbx
    ret
.cs_err:
    mov rdi, rbx
    lea rsi, [rel s_seek_err]
    mov edx, S_SEEK_ERR_LEN
    call set_status
    mov rax, -1
    pop rbx
    ret

cmd_seq:
    push rbx
    mov rbx, rdi
    mov rdi, rsi
    mov rsi, rdx
    call tui_parse_u64
    test edx, edx
    jz .cseq_err
    mov rdi, qword [rbx + TuiApp.model_ctx]
    mov rsi, rax
    lea rdx, [rbx + TuiApp.cursor]
    mov rax, qword [rbx + TuiApp.vtable]
    call qword [rax + mdl.UiModelVtable.seek_seq] // advise:contract mdl.ui_vfn_seek_seq
    test rax, rax
    js .cseq_err
    mov rdi, rbx
    lea rsi, [rel s_seek_ok]
    mov edx, S_SEEK_OK_LEN
    call set_status
    xor eax, eax
    pop rbx
    ret
.cseq_err:
    mov rdi, rbx
    lea rsi, [rel s_seek_err]
    mov edx, S_SEEK_ERR_LEN
    call set_status
    mov rax, -1
    pop rbx
    ret

cmd_view:
    push rbx
    mov rbx, rdi
    test rdx, rdx
    jz .cv_done
    movzx eax, byte [rsi]
    xor ecx, ecx
    cmp al, 's'
    je .cv_set
    mov ecx, mdl.VIEW_REGS
    cmp al, 'r'
    je .cv_set
    mov ecx, mdl.VIEW_MEM
    cmp al, 'm'
    je .cv_set
    mov ecx, mdl.VIEW_PACKETS
    cmp al, 'p'
    je .cv_set
    mov ecx, mdl.VIEW_TIMELINE
    cmp al, 't'
    je .cv_set
    mov ecx, mdl.VIEW_EVENTS
    cmp al, 'e'
    je .cv_set
    cmp al, 'c'
    jne .cv_done
    mov ecx, mdl.VIEW_COUNTERS
    cmp rdx, 4
    jb .cv_set
    cmp byte [rsi + 3], 't'         // "contract" vs "counters"
    jne .cv_set
    mov ecx, mdl.VIEW_CONTRACT
.cv_set:
    mov eax, dword [rbx + TuiApp.focus_pane]
    imul rax, PaneState.SIZE
    mov dword [rbx + TuiApp.panes + rax + PaneState.view_id], ecx
    mov qword [rbx + TuiApp.panes + rax + PaneState.scroll_top], 0
    mov qword [rbx + TuiApp.panes + rax + PaneState.sel_row], 0
.cv_done:
    xor eax, eax
    pop rbx
    ret

cmd_layout:
    push rbx
    mov rbx, rdi
    mov rdi, rsi
    mov rsi, rdx
    call tui_parse_u64
    test edx, edx
    jz .cl_done
    test rax, rax
    jz .cl_done
    dec rax
    and eax, 3
    mov rdi, rbx
    mov esi, eax
    call set_layout
.cl_done:
    xor eax, eax
    pop rbx
    ret

cmd_mem:
    push rbx
    mov rbx, rdi
    mov rdi, rsi
    mov rsi, rdx
    call tui_parse_u64
    test edx, edx
    jz .cm_done
    mov qword [rbx + TuiApp.mem_base], rax
.cm_done:
    xor eax, eax
    pop rbx
    ret

cmd_regfmt:
    test rdx, rdx
    jz .crf_cyc
    movzx eax, byte [rsi]
    cmp al, 'h'
    je .crf_0
    cmp al, 'f'
    je .crf_2
    cmp al, 'u'
    jne .crf_cyc
    cmp rdx, 2
    jb .crf_1
    cmp byte [rsi + 1], '8'
    je .crf_3
.crf_1:
    mov dword [rdi + TuiApp.reg_fmt], mdl.REGFMT_U32
    xor eax, eax
    ret
.crf_0:
    mov dword [rdi + TuiApp.reg_fmt], mdl.REGFMT_HEX64
    xor eax, eax
    ret
.crf_2:
    mov dword [rdi + TuiApp.reg_fmt], mdl.REGFMT_F32
    xor eax, eax
    ret
.crf_3:
    mov dword [rdi + TuiApp.reg_fmt], mdl.REGFMT_U8
    xor eax, eax
    ret
.crf_cyc:
    mov eax, dword [rdi + TuiApp.reg_fmt]
    inc eax
    and eax, 3
    mov dword [rdi + TuiApp.reg_fmt], eax
    xor eax, eax
    ret

cmd_space:
    push rbx
    mov rbx, rdi
    mov rdi, rsi
    mov rsi, rdx
    call tui_parse_u64
    test edx, edx
    jz .csp_done
    and eax, 7
    mov dword [rbx + TuiApp.cursor + mdl.UiCursor.addr_space], eax
.csp_done:
    xor eax, eax
    pop rbx
    ret

cmd_isa:
    test rdx, rdx
    jz .ci_tog
    cmp byte [rsi], 'a'
    je .ci_a64
    cmp byte [rsi], 'r'
    je .ci_rdna2
    mov dword [rdi + TuiApp.cursor + mdl.UiCursor.isa_mode], mdl.ISA_X86_64
    xor eax, eax
    ret
.ci_a64:
    mov dword [rdi + TuiApp.cursor + mdl.UiCursor.isa_mode], mdl.ISA_A64
    xor eax, eax
    ret
.ci_rdna2:
    mov dword [rdi + TuiApp.cursor + mdl.UiCursor.isa_mode], mdl.ISA_RDNA2
    xor eax, eax
    ret
.ci_tog:
    xor dword [rdi + TuiApp.cursor + mdl.UiCursor.isa_mode], 1
    xor eax, eax
    ret

cmd_color:
    mov r8, qword [rdi + TuiApp.grid]
    test rdx, rdx
    jz .cc_tog
    cmp byte [rsi], '2'
    je .cc_256
    mov dword [r8 + term.TermGrid.color_mode], term.COLOR_MODE_TRUECOLOR
    mov dword [r8 + term.TermGrid.full_redraw], 1
    xor eax, eax
    ret
.cc_256:
    mov dword [r8 + term.TermGrid.color_mode], term.COLOR_MODE_256
    mov dword [r8 + term.TermGrid.full_redraw], 1
    xor eax, eax
    ret
.cc_tog:
    xor dword [r8 + term.TermGrid.color_mode], 1
    mov dword [r8 + term.TermGrid.full_redraw], 1
    xor eax, eax
    ret

cmd_help:
    lea rsi, [rel s_help_msg]
    mov edx, S_HELP_MSG_LEN
    call set_status
    xor eax, eax
    ret

cmd_quit:
    mov dword [rdi + TuiApp.quit_flag], 1
    xor eax, eax
    ret

// ============================================================================
// Input Dispatcher (Keyboard + SGR 1006 Mouse + Bracketed Paste)
// ============================================================================
// handle_key(rdi=TuiApp*, rsi=KeyEvent*) -> rax = 1 if redraw needed, 0 otherwise
handle_key:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi                    // KeyEvent*

    mov eax, dword [r12 + term.KeyEvent.kind]
    do native
        let ev_kind @ rax
        match ev_kind
        when 0 goto .thk_noop
        when term.KEY_PASTE goto .thk_paste
        when term.KEY_MOUSE goto .thk_mouse
        end
    end

    // Ignore raw pasted chars outside command mode, except ESC/Ctrl-C which reset paste state
    cmp dword [rbx + TuiApp.in_paste], 0
    je .thk_not_paste
    cmp eax, term.KEY_SPECIAL
    jne .thk_chk_paste_cc
    cmp dword [r12 + term.KeyEvent.code], term.SP_ESC
    jne .thk_chk_paste_cmd
    mov dword [rbx + TuiApp.in_paste], 0
    jmp .thk_not_paste
.thk_chk_paste_cc:
    test dword [r12 + term.KeyEvent.mods], term.MOD_CTRL
    jz .thk_chk_paste_cmd
    cmp dword [r12 + term.KeyEvent.code], 'c'
    jne .thk_chk_paste_cmd
    mov dword [rbx + TuiApp.in_paste], 0
    jmp .thk_not_paste
.thk_chk_paste_cmd:
    cmp dword [rbx + TuiApp.cmd_mode], 0
    je .thk_noop
.thk_not_paste:

    // Command-line editing mode
    cmp dword [rbx + TuiApp.cmd_mode], 0
    jne .thk_cmd_mode

    // ---- Normal Mode ----
    cmp eax, term.KEY_SPECIAL
    je .thk_special

    // KEY_CHAR
    mov ecx, dword [r12 + term.KeyEvent.code]
    mov edx, dword [r12 + term.KeyEvent.mods]
    test edx, term.MOD_CTRL
    jnz .thk_ctrl

    and ecx, 0xff
    do native
        let key_ch @ rcx
        match key_ch
        when 'q' goto .thk_quit
        when ':' goto .thk_enter_cmd
        when '1' goto .thk_l1
        when '2' goto .thk_l2
        when '3' goto .thk_l3
        when '4' goto .thk_l4
        when 'v' goto .thk_cycle_view
        when 'z' goto .thk_toggle_zoom
        when 'j' goto .thk_down
        when 'k' goto .thk_up
        when 'h' goto .thk_pan_left
        when 'l' goto .thk_pan_right
        when 'g' goto .thk_home
        when 'G' goto .thk_end
        when '+', '=' goto .thk_zoom_in
        when '-', '_' goto .thk_zoom_out
        when 'f' goto .thk_fmt_cycle
        when 'a' goto .thk_space_cycle
        when 'i' goto .thk_isa_toggle
        when 's' goto .thk_pkt_sym
        when 'b' goto .thk_pkt_bit
        when 'r' goto .thk_pkt_raw
        when 'p' goto .thk_pkt_proto
        when '?' goto .thk_help
        else
            jmp .thk_noop
        end
    end

.thk_ctrl:
    and ecx, 0xff
    do native
        let ctrl_ch @ rcx
        match ctrl_ch
        when 'c' goto .thk_quit
        when 'l' goto .thk_full_redraw
        when 'w' goto .thk_next_pane
        when 'd' goto .thk_pgdn
        when 'u' goto .thk_pgup
        else
            jmp .thk_noop
        end
    end

.thk_special:
    mov ecx, dword [r12 + term.KeyEvent.code]
    do native
        let sp_code @ rcx
        match sp_code
        when term.SP_TAB goto .thk_next_pane
        when term.SP_BTAB goto .thk_prev_pane
        when term.SP_DOWN goto .thk_down
        when term.SP_UP goto .thk_up
        when term.SP_LEFT goto .thk_pan_left
        when term.SP_RIGHT goto .thk_pan_right
        when term.SP_PGDN goto .thk_pgdn
        when term.SP_PGUP goto .thk_pgup
        when term.SP_HOME goto .thk_home
        when term.SP_END goto .thk_end
        else
            jmp .thk_noop
        end
    end

.thk_paste:
    mov eax, dword [r12 + term.KeyEvent.code]
    mov dword [rbx + TuiApp.in_paste], eax
    jmp .thk_noop

.thk_quit:
    mov dword [rbx + TuiApp.quit_flag], 1
    jmp .thk_redraw

.thk_full_redraw:
    mov r8, qword [rbx + TuiApp.grid]
    mov dword [r8 + term.TermGrid.full_redraw], 1
    jmp .thk_redraw

.thk_enter_cmd:
    mov dword [rbx + TuiApp.cmd_mode], 1
    mov dword [rbx + TuiApp.cmd_len], 0
    mov dword [rbx + TuiApp.hist_cursor], -1
    jmp .thk_redraw

.thk_l1:
    mov rdi, rbx
    mov esi, LAYOUT_OVERVIEW
    call set_layout
    jmp .thk_redraw
.thk_l2:
    mov rdi, rbx
    mov esi, LAYOUT_PERF
    call set_layout
    jmp .thk_redraw
.thk_l3:
    mov rdi, rbx
    mov esi, LAYOUT_MEM_PKT
    call set_layout
    jmp .thk_redraw
.thk_l4:
    mov rdi, rbx
    mov esi, LAYOUT_SINGLE
    call set_layout
    jmp .thk_redraw

.thk_next_pane:
    mov eax, dword [rbx + TuiApp.focus_pane]
    inc eax
    cmp eax, dword [rbx + TuiApp.pane_count]
    jb .thk_np_ok
    xor eax, eax
.thk_np_ok:
    mov dword [rbx + TuiApp.focus_pane], eax
    jmp .thk_redraw

.thk_prev_pane:
    mov eax, dword [rbx + TuiApp.focus_pane]
    test eax, eax
    jnz .thk_pp_dec
    mov eax, dword [rbx + TuiApp.pane_count]
.thk_pp_dec:
    dec eax
    mov dword [rbx + TuiApp.focus_pane], eax
    jmp .thk_redraw

.thk_cycle_view:
    mov eax, dword [rbx + TuiApp.focus_pane]
    imul rax, PaneState.SIZE
    mov ecx, dword [rbx + TuiApp.panes + rax + PaneState.view_id]
    inc ecx
    cmp ecx, mdl.VIEW_COUNT
    jb .thk_cv_ok
    xor ecx, ecx
.thk_cv_ok:
    mov dword [rbx + TuiApp.panes + rax + PaneState.view_id], ecx
    mov qword [rbx + TuiApp.panes + rax + PaneState.scroll_top], 0
    mov qword [rbx + TuiApp.panes + rax + PaneState.sel_row], 0
    jmp .thk_redraw

.thk_toggle_zoom:
    xor dword [rbx + TuiApp.zoomed], 1
    jmp .thk_redraw

.thk_fmt_cycle:
    mov eax, dword [rbx + TuiApp.focus_pane]
    imul rax, PaneState.SIZE
    cmp dword [rbx + TuiApp.panes + rax + PaneState.view_id], mdl.VIEW_MEM
    je .thk_mfmt
    mov eax, dword [rbx + TuiApp.reg_fmt]
    inc eax
    and eax, 3
    mov dword [rbx + TuiApp.reg_fmt], eax
    jmp .thk_redraw
.thk_mfmt:
    mov eax, dword [rbx + TuiApp.mem_fmt]
    inc eax
    cmp eax, mdl.MEMFMT_COUNT
    jb .thk_mf_ok
    xor eax, eax
.thk_mf_ok:
    mov dword [rbx + TuiApp.mem_fmt], eax
    jmp .thk_redraw

.thk_space_cycle:
    mov eax, dword [rbx + TuiApp.cursor + mdl.UiCursor.addr_space]
    inc eax
    and eax, 7
    test eax, eax
    jnz .thk_sp_ok
    mov eax, 1
.thk_sp_ok:
    mov dword [rbx + TuiApp.cursor + mdl.UiCursor.addr_space], eax
    jmp .thk_redraw

.thk_isa_toggle:
    xor dword [rbx + TuiApp.cursor + mdl.UiCursor.isa_mode], 1
    jmp .thk_redraw

.thk_pkt_sym:
    xor dword [rbx + TuiApp.pkt_view_mask], 1
    jmp .thk_redraw
.thk_pkt_bit:
    xor dword [rbx + TuiApp.pkt_view_mask], 2
    jmp .thk_redraw
.thk_pkt_raw:
    xor dword [rbx + TuiApp.pkt_view_mask], 4
    jmp .thk_redraw
.thk_pkt_proto:
    xor dword [rbx + TuiApp.pkt_view_mask], 8
    jmp .thk_redraw

.thk_help:
    mov rdi, rbx
    lea rsi, [rel s_help_msg]
    mov edx, S_HELP_MSG_LEN
    call set_status
    jmp .thk_redraw

// ---- Navigation: Down / Up / PgDn / PgUp / Home / End ----
.thk_down:
    mov r13d, 1
    jmp .thk_scroll_fwd
.thk_pgdn:
    mov r13d, 16
.thk_scroll_fwd:
    mov eax, dword [rbx + TuiApp.focus_pane]
    imul rax, PaneState.SIZE
    lea r14, [rbx + TuiApp.panes + rax]
    mov rcx, qword [r14 + PaneState.sel_row]
    add rcx, r13
    // Clamp to total_events - 1 if Events view
    cmp dword [r14 + PaneState.view_id], mdl.VIEW_EVENTS
    jne .thk_sf_store
    mov r8, qword [rbx + TuiApp.summary + mdl.UiSummary.total_events]
    test r8, r8
    jz .thk_redraw
    dec r8
    cmp rcx, r8
    jbe .thk_sf_ev
    mov rcx, r8
.thk_sf_ev:
    mov qword [r14 + PaneState.sel_row], rcx
    // Keep sel_row visible
    mov r9d, dword [r14 + PaneState.rect + wid.Rect.h]
    cmp r9d, 4
    jbe .thk_sf_seek
    sub r9d, 3
    mov r10, qword [r14 + PaneState.scroll_top]
    add r10, r9
    cmp rcx, r10
    jb .thk_sf_seek
    mov r10, rcx
    sub r10, r9
    inc r10
    mov qword [r14 + PaneState.scroll_top], r10
.thk_sf_seek:
    mov rdi, qword [rbx + TuiApp.model_ctx]
    mov rsi, rcx
    lea rdx, [rbx + TuiApp.cursor]
    mov rax, qword [rbx + TuiApp.vtable]
    call qword [rax + mdl.UiModelVtable.seek_seq] // advise:contract mdl.ui_vfn_seek_seq
    jmp .thk_redraw
.thk_sf_store:
    mov qword [r14 + PaneState.sel_row], rcx
    mov r9d, dword [r14 + PaneState.rect + wid.Rect.h]
    cmp r9d, 3
    jbe .thk_redraw
    sub r9d, 2
    mov r10, qword [r14 + PaneState.scroll_top]
    add r10, r9
    cmp rcx, r10
    jb .thk_redraw
    mov r10, rcx
    sub r10, r9
    inc r10
    mov qword [r14 + PaneState.scroll_top], r10
    jmp .thk_redraw

.thk_up:
    mov r13d, 1
    jmp .thk_scroll_bwd
.thk_pgup:
    mov r13d, 16
.thk_scroll_bwd:
    mov eax, dword [rbx + TuiApp.focus_pane]
    imul rax, PaneState.SIZE
    lea r14, [rbx + TuiApp.panes + rax]
    mov rcx, qword [r14 + PaneState.sel_row]
    cmp rcx, r13
    jae .thk_sb_sub
    xor ecx, ecx
    jmp .thk_sb_ok
.thk_sb_sub:
    sub rcx, r13
.thk_sb_ok:
    mov qword [r14 + PaneState.sel_row], rcx
    cmp rcx, qword [r14 + PaneState.scroll_top]
    jae .thk_sb_chk_ev
    mov qword [r14 + PaneState.scroll_top], rcx
.thk_sb_chk_ev:
    cmp dword [r14 + PaneState.view_id], mdl.VIEW_EVENTS
    jne .thk_redraw
    mov rdi, qword [rbx + TuiApp.model_ctx]
    mov rsi, rcx
    lea rdx, [rbx + TuiApp.cursor]
    mov rax, qword [rbx + TuiApp.vtable]
    call qword [rax + mdl.UiModelVtable.seek_seq] // advise:contract mdl.ui_vfn_seek_seq
    jmp .thk_redraw

.thk_home:
    mov eax, dword [rbx + TuiApp.focus_pane]
    imul rax, PaneState.SIZE
    lea r14, [rbx + TuiApp.panes + rax]
    mov qword [r14 + PaneState.scroll_top], 0
    mov qword [r14 + PaneState.sel_row], 0
    cmp dword [r14 + PaneState.view_id], mdl.VIEW_EVENTS
    jne .thk_redraw
    mov rdi, qword [rbx + TuiApp.model_ctx]
    xor esi, esi
    lea rdx, [rbx + TuiApp.cursor]
    mov rax, qword [rbx + TuiApp.vtable]
    call qword [rax + mdl.UiModelVtable.seek_seq] // advise:contract mdl.ui_vfn_seek_seq
    jmp .thk_redraw

.thk_end:
    mov eax, dword [rbx + TuiApp.focus_pane]
    imul rax, PaneState.SIZE
    lea r14, [rbx + TuiApp.panes + rax]
    cmp dword [r14 + PaneState.view_id], mdl.VIEW_EVENTS
    jne .thk_redraw
    mov rcx, qword [rbx + TuiApp.summary + mdl.UiSummary.total_events]
    test rcx, rcx
    jz .thk_redraw
    dec rcx
    mov qword [r14 + PaneState.sel_row], rcx
    mov r8, rcx
    cmp r8, 10
    jbe .thk_end_s0
    sub r8, 10
    jmp .thk_end_ss
.thk_end_s0:
    xor r8d, r8d
.thk_end_ss:
    mov qword [r14 + PaneState.scroll_top], r8
    mov rdi, qword [rbx + TuiApp.model_ctx]
    mov rsi, rcx
    lea rdx, [rbx + TuiApp.cursor]
    mov rax, qword [rbx + TuiApp.vtable]
    call qword [rax + mdl.UiModelVtable.seek_seq] // advise:contract mdl.ui_vfn_seek_seq
    jmp .thk_redraw

// ---- Timeline Zoom & Pan (O(log N) navigation!) ----
.thk_zoom_in:
    mov r8, qword [rbx + TuiApp.tl_t0]
    mov r9, qword [rbx + TuiApp.tl_t1]
    mov r10, r9
    sub r10, r8                     // span
    cmp r10, 8
    jbe .thk_redraw
    shr r10, 2                      // quarter span
    add r8, r10
    sub r9, r10
    mov qword [rbx + TuiApp.tl_t0], r8
    mov qword [rbx + TuiApp.tl_t1], r9
    jmp .thk_redraw

.thk_zoom_out:
    mov r8, qword [rbx + TuiApp.tl_t0]
    mov r9, qword [rbx + TuiApp.tl_t1]
    mov r10, r9
    sub r10, r8
    shr r10, 1                      // half span
    test r10, r10
    jnz .thk_zo_go
    mov r10d, 4
.thk_zo_go:
    mov r11, qword [rbx + TuiApp.summary + mdl.UiSummary.tick_min]
    cmp r8, r10
    jbe .thk_zo_cl0
    sub r8, r10
    cmp r8, r11
    jae .thk_zo_hi
.thk_zo_cl0:
    mov r8, r11
.thk_zo_hi:
    add r9, r10
    mov r11, qword [rbx + TuiApp.summary + mdl.UiSummary.tick_max]
    cmp r9, r11
    jbe .thk_zo_st
    mov r9, r11
.thk_zo_st:
    cmp r9, r8
    ja .thk_zo_ok
    lea r9, [r8 + 8]
.thk_zo_ok:
    mov qword [rbx + TuiApp.tl_t0], r8
    mov qword [rbx + TuiApp.tl_t1], r9
    jmp .thk_redraw

.thk_pan_left:
    mov r8, qword [rbx + TuiApp.tl_t0]
    mov r9, qword [rbx + TuiApp.tl_t1]
    mov r10, r9
    sub r10, r8
    shr r10, 3                      // pan 1/8 of viewport
    test r10, r10
    jnz .thk_pl_go
    mov r10d, 1
.thk_pl_go:
    mov r11, qword [rbx + TuiApp.summary + mdl.UiSummary.tick_min]
    cmp r8, r10
    jbe .thk_pl_min
    sub r8, r10
    cmp r8, r11
    jb .thk_pl_min
    sub r9, r10
    jmp .thk_pl_st
.thk_pl_min:
    mov rax, r9
    sub rax, qword [rbx + TuiApp.tl_t0]
    mov r8, r11
    lea r9, [r8 + rax]
.thk_pl_st:
    mov qword [rbx + TuiApp.tl_t0], r8
    mov qword [rbx + TuiApp.tl_t1], r9
    // Move cursor to center of viewport and seek
    mov rax, r8
    add rax, r9
    shr rax, 1
    mov rdi, qword [rbx + TuiApp.model_ctx]
    mov rsi, rax
    lea rdx, [rbx + TuiApp.cursor]
    mov rax, qword [rbx + TuiApp.vtable]
    call qword [rax + mdl.UiModelVtable.seek_time] // advise:contract mdl.ui_vfn_seek_time
    jmp .thk_redraw

.thk_pan_right:
    mov r8, qword [rbx + TuiApp.tl_t0]
    mov r9, qword [rbx + TuiApp.tl_t1]
    mov r10, r9
    sub r10, r8
    shr r10, 3
    test r10, r10
    jnz .thk_pr_go
    mov r10d, 1
.thk_pr_go:
    mov r11, qword [rbx + TuiApp.summary + mdl.UiSummary.tick_max]
    add r8, r10
    add r9, r10
    cmp r9, r11
    jbe .thk_pr_st
    mov rax, qword [rbx + TuiApp.tl_t1]
    sub rax, qword [rbx + TuiApp.tl_t0]
    mov r9, r11
    cmp r9, rax
    jbe .thk_pr_0
    mov r8, r9
    sub r8, rax
    jmp .thk_pr_st
.thk_pr_0:
    mov r8, qword [rbx + TuiApp.summary + mdl.UiSummary.tick_min]
.thk_pr_st:
    mov qword [rbx + TuiApp.tl_t0], r8
    mov qword [rbx + TuiApp.tl_t1], r9
    mov rax, r8
    add rax, r9
    shr rax, 1
    mov rdi, qword [rbx + TuiApp.model_ctx]
    mov rsi, rax
    lea rdx, [rbx + TuiApp.cursor]
    mov rax, qword [rbx + TuiApp.vtable]
    call qword [rax + mdl.UiModelVtable.seek_time] // advise:contract mdl.ui_vfn_seek_time
    jmp .thk_redraw

// ---- SGR 1006 Mouse Handler ----
.thk_mouse:
    cmp byte [r12 + term.KeyEvent.mouse_release], 0
    jne .thk_noop
    mov eax, dword [r12 + term.KeyEvent.mouse_btn]
    cmp eax, 64                     // wheel up
    je .thk_up
    cmp eax, 65                     // wheel down
    je .thk_down
    test eax, 3                     // left click (btn 0)
    jnz .thk_noop
    movzx r8d, word [r12 + term.KeyEvent.mouse_x]
    movzx r9d, word [r12 + term.KeyEvent.mouse_y]
    // Hit-test panes
    xor ecx, ecx
.thk_m_lp:
    cmp ecx, dword [rbx + TuiApp.pane_count]
    jae .thk_noop
    imul rax, rcx, PaneState.SIZE
    lea r14, [rbx + TuiApp.panes + rax]
    mov edx, dword [r14 + PaneState.rect + wid.Rect.x]
    cmp r8d, edx
    jb .thk_m_n
    add edx, dword [r14 + PaneState.rect + wid.Rect.w]
    cmp r8d, edx
    jae .thk_m_n
    mov edx, dword [r14 + PaneState.rect + wid.Rect.y]
    cmp r9d, edx
    jb .thk_m_n
    add edx, dword [r14 + PaneState.rect + wid.Rect.h]
    cmp r9d, edx
    jae .thk_m_n
    mov dword [rbx + TuiApp.focus_pane], ecx
    // If clicked inside Timeline plot area, seek to clicked column's timestamp
    cmp dword [r14 + PaneState.view_id], mdl.VIEW_TIMELINE
    jne .thk_redraw
    mov eax, dword [r14 + PaneState.rect + wid.Rect.x]
    add eax, 10
    cmp r8d, eax
    jb .thk_redraw
    sub r8d, eax                    // col offset
    mov r10d, dword [r14 + PaneState.rect + wid.Rect.w]
    cmp r10d, 12
    jbe .thk_redraw
    sub r10d, 12                    // plot_w
    cmp r8d, r10d
    jae .thk_redraw
    mov rax, qword [rbx + TuiApp.tl_t1]
    sub rax, qword [rbx + TuiApp.tl_t0]
    mul r8
    div r10
    add rax, qword [rbx + TuiApp.tl_t0]
    mov rdi, qword [rbx + TuiApp.model_ctx]
    mov rsi, rax
    lea rdx, [rbx + TuiApp.cursor]
    mov rax, qword [rbx + TuiApp.vtable]
    call qword [rax + mdl.UiModelVtable.seek_time] // advise:contract mdl.ui_vfn_seek_time
    jmp .thk_redraw
.thk_m_n:
    inc ecx
    jmp .thk_m_lp

// ---- Command Line Mode ----
.thk_cmd_mode:
    cmp eax, term.KEY_SPECIAL
    je .thk_cmd_sp
    mov ecx, dword [r12 + term.KeyEvent.code]
    cmp cl, 0x20
    jb .thk_noop
    cmp cl, 0x7E
    ja .thk_noop
    mov edx, dword [rbx + TuiApp.cmd_len]
    cmp edx, TUI_CMD_CAP - 1
    jae .thk_redraw
    mov byte [rbx + TuiApp.cmd_buf + rdx], cl
    inc edx
    mov dword [rbx + TuiApp.cmd_len], edx
    jmp .thk_redraw

.thk_cmd_sp:
    mov ecx, dword [r12 + term.KeyEvent.code]
    do native
        let cmd_sp @ rcx
        match cmd_sp
        when term.SP_ESC goto .thk_cmd_esc
        when term.SP_ENTER goto .thk_cmd_ent
        when term.SP_BS goto .thk_cmd_bs
        when term.SP_TAB goto .thk_cmd_tab
        when term.SP_UP goto .thk_cmd_hist_up
        else
            jmp .thk_noop
        end
    end
.thk_cmd_esc:
    mov dword [rbx + TuiApp.cmd_mode], 0
    mov dword [rbx + TuiApp.cmd_len], 0
    jmp .thk_redraw
.thk_cmd_ent:
    mov rdi, rbx
    call exec_cmd
    jmp .thk_redraw
.thk_cmd_bs:
    mov edx, dword [rbx + TuiApp.cmd_len]
    test edx, edx
    jz .thk_cmd_esc
    dec edx
    mov dword [rbx + TuiApp.cmd_len], edx
    jmp .thk_redraw
.thk_cmd_tab:
    mov rdi, rbx
    call complete_cmd
    jmp .thk_redraw
.thk_cmd_hist_up:
    mov ecx, dword [rbx + TuiApp.hist_count]
    test ecx, ecx
    jz .thk_redraw
    mov eax, dword [rbx + TuiApp.hist_cursor]
    inc eax
    cmp eax, ecx
    jb .thk_hu_ok
    lea eax, [ecx - 1]
.thk_hu_ok:
    mov dword [rbx + TuiApp.hist_cursor], eax
    mov edx, dword [rbx + TuiApp.hist_head]
    dec edx
    sub edx, eax
    and edx, TUI_HIST_MAX - 1
    imul rdx, TUI_HIST_STRIDE
    lea r8, [rbx + TuiApp.hist_buf + rdx]
    xor ecx, ecx
.thk_hu_cp:
    cmp ecx, TUI_HIST_STRIDE - 1
    jae .thk_hu_done
    mov al, byte [r8 + rcx]
    test al, al
    jz .thk_hu_done
    mov byte [rbx + TuiApp.cmd_buf + rcx], al
    inc ecx
    jmp .thk_hu_cp
.thk_hu_done:
    mov dword [rbx + TuiApp.cmd_len], ecx
    // fall through to .thk_redraw

.thk_redraw:
    mov eax, 1
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.thk_noop:
    xor eax, eax
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
