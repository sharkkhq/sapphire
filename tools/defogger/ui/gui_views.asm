// tools/defogger/ui/gui_views.asm — Layer 2: Rich CPU-Rendered View Widgets for all 8 Defogger Views
// Shares the exact UiModelVtable (tools/defogger/ui/model.asm) with defogger-tui — zero duplicated logic.
// Zero OS calls, zero heap allocations, 0 bytes emitted on import.

if_arch x86_64
else
    assert 0
end

bits 64

import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/ui/model.asm" as mdl
import "defogger/ui/path_elide.asm" as pe
import "defogger/ui/font8x16.asm" as font
import "defogger/ui/raster.asm" as rast

GUI_MAX_LOD_COLS = 1920
GUI_HDR_H        = 22
GUI_ROW_H        = 18

// ---- Deterministic Dark Developer Palette (XRGB8888) ----
COL_BG           = 0xFF10141C
COL_PANEL_BG     = 0xFF141A24
COL_HEADER_BG    = 0xFF1C2534
COL_HEADER_ACT   = 0xFF233852
COL_BORDER       = 0xFF2B3648
COL_BORDER_ACT   = 0xFF4CA6FF
COL_ROW_SEL      = 0xFF24344D
COL_ROW_CURSOR   = 0xFF223B2B
COL_ROW_PROV     = 0xFF182430
COL_ROW_ALT      = 0xFF171E2A
COL_TEXT         = 0xFFDCE4F0
COL_TEXT_DIM     = 0xFF7B8A9E
COL_CYAN         = 0xFF56D4DD
COL_BLUE         = 0xFF58A6FF
COL_BLUE_DARK    = 0xFF1A304D
COL_GREEN        = 0xFF3FB950
COL_GREEN_DARK   = 0xFF1B3A24
COL_AMBER        = 0xFFE3B341
COL_AMBER_DARK   = 0xFF3D3118
COL_PURPLE       = 0xFFBC8CFF
COL_RED          = 0xFFF85149
COL_RED_DARK     = 0xFF421C1E
COL_TEAL         = 0xFF39C5CF
COL_ORANGE       = 0xFFDB6D28
COL_GRID         = 0xFF222C3C
COL_TREE_LINE    = 0xFF3A4B63

struct GuiRect
    x: i32
    y: i32
    w: i32
    h: i32
end
assert GuiRect.SIZE == 16

struct GuiViewCtx
    cursor:        u64      // +0  UiCursor*
    summary:       u64      // +8  UiSummary*
    lod_buf:       u64      // +16 KidxLodBucket[GUI_MAX_LOD_COLS]*
    scroll_top:    u64      // +24 first visible row/seq
    sel_row:       u64      // +32 selected row/seq
    tl_t0:         u64      // +40 timeline viewport start
    tl_t1:         u64      // +48 timeline viewport end
    mem_base:      u64      // +56 memory base address
    reg_fmt:       u32      // +64 REGFMT_*
    mem_fmt:       u32      // +68 MEMFMT_*
    addr_space:    u32      // +72 ADDR_SPACE_*
    pkt_view_mask: u32      // +76 PM4_VIEW_*
    isa_mode:      u32      // +80 ISA_X86_64 or ISA_A64
    active:        u32      // +84 1 if pane focused
end
assert GuiViewCtx.SIZE == 88

// ---- Contracts ----
contract gview_draw_frame
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 896
    stack_net 0
end

contract gview_render_source
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1312
    stack_net 0
end

contract gview_render_regs
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1120
    stack_net 0
end

contract gview_render_mem
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1072
    stack_net 0
end

contract gview_render_packets
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1300
    stack_net 0
end

contract gview_render_timeline
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1400
    stack_net 0
end

contract gview_render_events
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1300
    stack_net 0
end

contract gview_render_counters
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1056
    stack_net 0
end

contract gview_render_contract
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1216
    stack_net 0
end

region rodata, align=8

gv_t_source:    byte "Source + Disasm"
GV_T_SOURCE_LEN = 15
gv_t_regs:      byte "Registers"
GV_T_REGS_LEN   = 9
gv_t_mem:       byte "Memory"
GV_T_MEM_LEN    = 6
gv_t_pkts:      byte "Packet Inspector (KHD/PM4)"
GV_T_PKTS_LEN   = 26
gv_t_tl:        byte "Timeline (LOD + Call Nesting)"
GV_T_TL_LEN     = 29
gv_t_events:    byte "Events"
GV_T_EVENTS_LEN = 6
gv_t_counters:  byte "Counters"
GV_T_COUNTERS_LEN = 8
gv_t_contract:  byte "Contract"
GV_T_CONTRACT_LEN = 8

gv_s_0x:        byte "0x"
gv_s_gt:        byte ">"
gv_s_unk:       byte "<unknown/unobserved>"
GV_S_UNK_LEN    = 20
gv_s_qq:        byte "??"
gv_s_ev_hdr:    byte "SEQ       TICK            KIND  ACT  PC               ADDR"
GV_S_EV_HDR_LEN = 58
gv_s_no_ev:     byte "No events loaded"
GV_S_NO_EV_LEN  = 16
gv_s_no_ct:     byte "NO CONTRACT"
GV_S_NO_CT_LEN  = 11
gv_s_ct_decl:   byte "DECLARED"
GV_S_CT_DECL_LEN = 8
gv_s_ct_pass:   byte "PASS"
GV_S_CT_PASS_LEN = 4
gv_s_ct_fail:   byte "FAIL"
GV_S_CT_FAIL_LEN = 4
gv_s_sym:       byte "Symbol: "
gv_s_addr:      byte "Addr:   0x"
gv_s_smax:      byte "stack_max="
gv_s_snet:      byte "stack_net="
gv_s_ingp:      byte "IN  GP: "
gv_s_outgp:     byte "OUT GP: "
gv_s_clobgp:    byte "CLB GP: "
gv_s_vec:       byte "VEC in/out/clb: "
gv_s_flame:     byte "Call Nesting / Activity Flame Strip"
GV_S_FLAME_LEN  = 35
gv_s_c_rate:    byte "Event Rate (count/bucket)  max="
GV_S_C_RATE_LEN = 31
gv_s_c_val:     byte "Value Envelope (min=green, max=amber)"
GV_S_C_VAL_LEN  = 37
gv_s_lane_cpu:  byte "CPU"
gv_s_lane_mem:  byte "MEM"
gv_s_lane_gpu:  byte "GPU"
gv_s_lane_sys:  byte "SYS"
gv_s_space:     byte "Space="
gv_s_base:      byte " Base=0x"

// Fixed 4-byte kind tags (0..18)
gv_kind_tags:
    byte "UNK ", "CPU ", "BR  ", "MEM ", "SYS ", "SIG ", "IRQ ", "MMIO"
    byte "DMA ", "TLP ", "PKT ", "WAVE", "SYNC", "PERF", "ENT ", "CLK "
    byte "LOSS", "SNAP", "DBG "

// Fixed 4-byte reg group tags (0..3)
gv_regg_tags:
    byte "GP  ", "FLG ", "VEC ", "CTL "

// Fixed 5-byte reg format tags (0..3)
gv_rfmt_tags:
    byte "HEX64", "U32  ", "F32  ", "U8   "

// Fixed 4-byte GP register names (0..15)
gv_gp_names:
    byte "RAX ", "RCX ", "RDX ", "RBX ", "RSP ", "RBP ", "RSI ", "RDI "
    byte "R8  ", "R9  ", "R10 ", "R11 ", "R12 ", "R13 ", "R14 ", "R15 "

// Fixed 8-byte address space names (0..7)
gv_space_names:
    byte "UNKNOWN ", "CPU_VIRT", "CPU_PHYS", "GST_PHYS"
    byte "MMIO_BAR", "GPU_VIRT", "GPU_LDS ", "GPU_SCR "

// Flamegraph depth colors (4 levels)
align 4
gv_flame_cols:
    dword 0xFF28558A, 0xFF2D6E4E, 0xFF7D581F, 0xFF6B3D7D
end

region text, align=16

// gview_draw_frame(rdi=FbView*, rsi=GuiRect*, rdx=title_ptr, rcx=title_len, r8d=active)
// Draws pane background, header bar, title, border, and sets clip to interior.
gview_draw_frame:
    frame save rbx, r12, r13, r14, r15, align 16
        mov rbx, rdi                // FbView*
        mov r12, rsi                // GuiRect*
        mov r13, rdx                // title_ptr
        mov r14, rcx                // title_len
        mov r15d, r8d               // active

        // Clip to full pane rect
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        mov edx, [r12 + GuiRect.y]
        mov ecx, [r12 + GuiRect.w]
        mov r8d, [r12 + GuiRect.h]
        call rast.rast_set_clip

        // Fill pane background
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        mov edx, [r12 + GuiRect.y]
        mov ecx, [r12 + GuiRect.w]
        mov r8d, [r12 + GuiRect.h]
        mov r9d, COL_PANEL_BG
        call rast.rast_fill_rect

        // Header bar
        mov r9d, COL_HEADER_BG
        test r15d, r15d
        jz .hdr_col
        mov r9d, COL_HEADER_ACT
    .hdr_col:
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        mov edx, [r12 + GuiRect.y]
        mov ecx, [r12 + GuiRect.w]
        mov r8d, GUI_HDR_H
        call rast.rast_fill_rect

        // Header title text
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 8
        mov edx, [r12 + GuiRect.y]
        add edx, 3
        mov rcx, r13
        mov r8, r14
        mov r9d, COL_TEXT
        test r15d, r15d
        jz .ttl_col
        mov r9d, COL_CYAN
    .ttl_col:
        call rast.rast_draw_text

        // Pane border
        mov r9d, COL_BORDER
        test r15d, r15d
        jz .brd_col
        mov r9d, COL_BORDER_ACT
    .brd_col:
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        mov edx, [r12 + GuiRect.y]
        mov ecx, [r12 + GuiRect.w]
        mov r8d, [r12 + GuiRect.h]
        call rast.rast_draw_rect

        // Header bottom separator line
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        mov edx, [r12 + GuiRect.y]
        add edx, GUI_HDR_H
        mov ecx, [r12 + GuiRect.w]
        mov r8d, COL_BORDER
        call rast.rast_hline

        // Set interior clip rect: (x+2, y+GUI_HDR_H+1, w-4, h-GUI_HDR_H-3)
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 2
        mov edx, [r12 + GuiRect.y]
        add edx, GUI_HDR_H + 1
        mov ecx, [r12 + GuiRect.w]
        sub ecx, 4
        mov r8d, [r12 + GuiRect.h]
        sub r8d, GUI_HDR_H + 3
        call rast.rast_set_clip
    end
    ret

// ============================================================================
// 1. VIEW_SOURCE: Source + Disassembly with .defogger Provenance Highlighting
// ============================================================================
// gview_render_source(rdi=FbView*, rsi=GuiRect*, rdx=UiModelVtable*, rcx=model_ctx, r8=GuiViewCtx*)
gview_render_source:
    frame save rbx, r12, r13, r14, r15, locals(row: mdl.UiSourceRow, tmp: u8[64], vt: u64, mctx: u64, vctx: u64, cur_y: i32, y_end: i32, row_idx: u64), align 16
        mov rbx, rdi
        mov r12, rsi
        mov [rsp + frame.vt], rdx
        mov [rsp + frame.mctx], rcx
        mov [rsp + frame.vctx], r8

        lea rdx, [rel gv_t_source]
        mov ecx, GV_T_SOURCE_LEN
        mov r8d, [r8 + GuiViewCtx.active]
        call gview_draw_frame

        mov eax, [r12 + GuiRect.y]
        add eax, GUI_HDR_H + 2
        mov [rsp + frame.cur_y], eax
        mov ecx, [r12 + GuiRect.y]
        add ecx, [r12 + GuiRect.h]
        sub ecx, GUI_ROW_H
        mov [rsp + frame.y_end], ecx

        mov r13, [rsp + frame.vctx]
        mov rax, [r13 + GuiViewCtx.scroll_top]
        mov [rsp + frame.row_idx], rax

    .row_lp:
        mov eax, [rsp + frame.cur_y]
        cmp eax, [rsp + frame.y_end]
        jg .done

        mov rdi, [rsp + frame.mctx]
        mov rsi, [rsp + frame.row_idx]
        mov rdx, [rsp + frame.vctx]
        mov edx, [rdx + GuiViewCtx.isa_mode]
        lea rcx, [rsp + frame.row]
        mov rax, [rsp + frame.vt]
        mov rax, [rax + mdl.UiModelVtable.get_source_row]
        call rax // advise:contract mdl.ui_vfn_get_source_row
        test rax, rax
        jz .done

        // Choose row background color
        mov r9d, COL_PANEL_BG
        test qword [rsp + frame.row_idx], 1
        jz .bg_chk_prov
        mov r9d, COL_ROW_ALT
    .bg_chk_prov:
        cmp dword [rsp + frame.row + mdl.UiSourceRow.has_prov], 0
        je .bg_chk_sel
        mov r9d, COL_ROW_PROV
    .bg_chk_sel:
        mov r13, [rsp + frame.vctx]
        mov rax, [rsp + frame.row_idx]
        cmp rax, [r13 + GuiViewCtx.sel_row]
        jne .bg_chk_cur
        mov r9d, COL_ROW_SEL
    .bg_chk_cur:
        cmp dword [rsp + frame.row + mdl.UiSourceRow.is_cursor], 0
        je .draw_bg
        mov r9d, COL_ROW_CURSOR
    .draw_bg:
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 2
        mov edx, [rsp + frame.cur_y]
        mov ecx, [r12 + GuiRect.w]
        sub ecx, 4
        mov r8d, GUI_ROW_H
        call rast.rast_fill_rect

        mov r14d, [r12 + GuiRect.x]
        add r14d, 6

        // Cursor arrow '>'
        cmp dword [rsp + frame.row + mdl.UiSourceRow.is_cursor], 0
        je .skip_arrow
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rel gv_s_gt]
        mov r8d, 1
        mov r9d, COL_GREEN
        call rast.rast_draw_text
    .skip_arrow:
        add r14d, 12

        // Address: 0x + 8..16 hex chars (compact: last 8 hex chars if upper 32b == 0)
        lea rdi, [rsp + frame.tmp]
        mov rsi, [rsp + frame.row + mdl.UiSourceRow.addr]
        call rast.rast_fmt_hex64
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.tmp + 8]
        mov r8d, 8
        mov r9d, COL_CYAN
        call rast.rast_draw_text
        add r14d, 72

        // Raw instruction bytes (up to 6 bytes)
        mov r15d, [rsp + frame.row + mdl.UiSourceRow.insn_len]
        cmp r15d, 6
        jbe .bl_ok
        mov r15d, 6
    .bl_ok:
        xor ecx, ecx
    .hex_lp:
        cmp ecx, r15d
        jae .hex_draw
        lea rdi, [rsp + frame.tmp]
        lea rax, [rcx + rcx * 2]
        add rdi, rax
        movzx esi, byte [rsp + frame.row + mdl.UiSourceRow.raw_bytes + rcx]
        push rcx
        call rast.rast_fmt_hex8
        pop rcx
        lea rax, [rcx + rcx * 2]
        mov byte [rsp + frame.tmp + rax + 2], ' '
        add ecx, 1
        jmp .hex_lp
    .hex_draw:
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.tmp]
        lea r8d, [r15d + r15d * 2]
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text
        add r14d, 152

        // Disassembly text
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.row + mdl.UiSourceRow.disasm]
        mov r8d, [rsp + frame.row + mdl.UiSourceRow.disasm_len]
        mov r9d, COL_TEXT
        call rast.rast_draw_text
        add r14d, 224

        // Provenance: width-aware left-elided file:line + source text
        cmp dword [rsp + frame.row + mdl.UiSourceRow.has_prov], 0
        je .next_row
        mov r8d, [rsp + frame.row + mdl.UiSourceRow.file_len]
        test r8d, r8d
        jz .draw_src_only
        // Compute available column width inside pane
        mov eax, [r12 + GuiRect.x]
        add eax, [r12 + GuiRect.w]
        sub eax, 8
        sub eax, r14d
        cmp eax, 16
        jl .next_row
        shr eax, 3                      // avail_cols = avail_px / 8
        cmp dword [rsp + frame.row + mdl.UiSourceRow.src_len], 0
        je .prov_cols_ok
        cmp eax, 28
        jle .prov_cols_ok
        mov eax, 28
    .prov_cols_ok:
        lea rdi, [rsp + frame.tmp]
        mov esi, 63
        lea rdx, [rsp + frame.row + mdl.UiSourceRow.file_name]
        mov ecx, [rsp + frame.row + mdl.UiSourceRow.file_len]
        mov r8d, [rsp + frame.row + mdl.UiSourceRow.file_line]
        mov r9d, eax
        call pe.ui_elide_path_line
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.tmp]
        mov r8, rax
        mov r9d, COL_GREEN
        call rast.rast_draw_text
        lea r14d, [eax + 10]
    .draw_src_only:
        mov r8d, [rsp + frame.row + mdl.UiSourceRow.src_len]
        test r8d, r8d
        jz .next_row
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.row + mdl.UiSourceRow.src_text]
        mov r9d, COL_AMBER
        call rast.rast_draw_text

    .next_row:
        add dword [rsp + frame.cur_y], GUI_ROW_H
        add qword [rsp + frame.row_idx], 1
        jmp .row_lp
    .done:
    end
    ret

// ============================================================================
// 2. VIEW_REGS: Grouped Registers with Changed & Unknown Badges
// ============================================================================
gview_render_regs:
    frame save rbx, r12, r13, r14, r15, locals(row: mdl.UiRegRow, vt: u64, mctx: u64, vctx: u64, cur_y: i32, y_end: i32, row_idx: u64), align 16
        mov rbx, rdi
        mov r12, rsi
        mov [rsp + frame.vt], rdx
        mov [rsp + frame.mctx], rcx
        mov [rsp + frame.vctx], r8

        lea rdx, [rel gv_t_regs]
        mov ecx, GV_T_REGS_LEN
        mov r8d, [r8 + GuiViewCtx.active]
        call gview_draw_frame

        // Draw format badge in header right
        mov r13, [rsp + frame.vctx]
        mov eax, [r13 + GuiViewCtx.reg_fmt]
        and eax, 3
        imul eax, 5
        lea rcx, [rel gv_rfmt_tags]
        add rcx, rax
        // Temporarily unclip header to draw badge
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        mov edx, [r12 + GuiRect.y]
        mov ecx, [r12 + GuiRect.w]
        mov r8d, [r12 + GuiRect.h]
        call rast.rast_set_clip

        mov r13, [rsp + frame.vctx]
        mov eax, [r13 + GuiViewCtx.reg_fmt]
        and eax, 3
        imul eax, 5
        lea rcx, [rel gv_rfmt_tags]
        add rcx, rax
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, [r12 + GuiRect.w]
        sub esi, 52
        mov edx, [r12 + GuiRect.y]
        add edx, 3
        mov r8d, 5
        mov r9d, COL_AMBER
        call rast.rast_draw_text

        // Restore interior clip
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 2
        mov edx, [r12 + GuiRect.y]
        add edx, GUI_HDR_H + 1
        mov ecx, [r12 + GuiRect.w]
        sub ecx, 4
        mov r8d, [r12 + GuiRect.h]
        sub r8d, GUI_HDR_H + 3
        call rast.rast_set_clip

        mov eax, [r12 + GuiRect.y]
        add eax, GUI_HDR_H + 2
        mov [rsp + frame.cur_y], eax
        mov ecx, [r12 + GuiRect.y]
        add ecx, [r12 + GuiRect.h]
        sub ecx, GUI_ROW_H
        mov [rsp + frame.y_end], ecx

        mov rax, [r13 + GuiViewCtx.scroll_top]
        mov [rsp + frame.row_idx], rax

    .lp:
        mov eax, [rsp + frame.cur_y]
        cmp eax, [rsp + frame.y_end]
        jg .done

        mov rdi, [rsp + frame.mctx]
        mov rsi, [rsp + frame.row_idx]
        mov r13, [rsp + frame.vctx]
        mov edx, [r13 + GuiViewCtx.reg_fmt]
        lea rcx, [rsp + frame.row]
        mov rax, [rsp + frame.vt]
        mov rax, [rax + mdl.UiModelVtable.get_reg_row]
        call rax // advise:contract mdl.ui_vfn_get_reg_row
        test rax, rax
        jz .done

        // Row background
        mov r9d, COL_PANEL_BG
        test qword [rsp + frame.row_idx], 1
        jz .r_sel
        mov r9d, COL_ROW_ALT
    .r_sel:
        mov r13, [rsp + frame.vctx]
        mov rax, [rsp + frame.row_idx]
        cmp rax, [r13 + GuiViewCtx.sel_row]
        jne .r_chg
        mov r9d, COL_ROW_SEL
    .r_chg:
        cmp dword [rsp + frame.row + mdl.UiRegRow.changed], 0
        je .r_bg
        mov r9d, COL_AMBER_DARK
    .r_bg:
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 2
        mov edx, [rsp + frame.cur_y]
        mov ecx, [r12 + GuiRect.w]
        sub ecx, 4
        mov r8d, GUI_ROW_H
        call rast.rast_fill_rect

        mov r14d, [r12 + GuiRect.x]
        add r14d, 8

        // Group tag
        mov eax, [rsp + frame.row + mdl.UiRegRow.group]
        and eax, 3
        shl eax, 2
        lea rcx, [rel gv_regg_tags]
        add rcx, rax
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        mov r8d, 3
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text
        add r14d, 36

        // Reg name
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.row + mdl.UiRegRow.name]
        mov r8d, [rsp + frame.row + mdl.UiRegRow.name_len]
        mov r9d, COL_CYAN
        call rast.rast_draw_text
        add r14d, 72

        // Value or <unknown/unobserved>
        cmp dword [rsp + frame.row + mdl.UiRegRow.known], 0
        jne .known_val
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rel gv_s_unk]
        mov r8d, GV_S_UNK_LEN
        mov r9d, COL_PURPLE
        call rast.rast_draw_text
        jmp .nxt
    .known_val:
        mov r9d, COL_TEXT
        cmp dword [rsp + frame.row + mdl.UiRegRow.changed], 0
        je .val_col
        mov r9d, COL_AMBER
    .val_col:
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.row + mdl.UiRegRow.val_text]
        mov r8d, [rsp + frame.row + mdl.UiRegRow.val_len]
        call rast.rast_draw_text

    .nxt:
        add dword [rsp + frame.cur_y], GUI_ROW_H
        add qword [rsp + frame.row_idx], 1
        jmp .lp
    .done:
    end
    ret

// ============================================================================
// 3. VIEW_MEM: Address-Space Memory Hex + ASCII with Per-Byte Validity Mask
// ============================================================================
gview_render_mem:
    frame save rbx, r12, r13, r14, r15, locals(row: mdl.UiMemRow, tmp: u8[32], vt: u64, mctx: u64, vctx: u64, cur_y: i32, y_end: i32, row_idx: u64), align 16
        mov rbx, rdi
        mov r12, rsi
        mov [rsp + frame.vt], rdx
        mov [rsp + frame.mctx], rcx
        mov [rsp + frame.vctx], r8

        lea rdx, [rel gv_t_mem]
        mov ecx, GV_T_MEM_LEN
        mov r8d, [r8 + GuiViewCtx.active]
        call gview_draw_frame

        // Subheader: Space=XXX Base=0x...
        mov r13, [rsp + frame.vctx]
        mov eax, [r12 + GuiRect.y]
        add eax, GUI_HDR_H + 2
        mov [rsp + frame.cur_y], eax
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 8
        mov edx, eax
        lea rcx, [rel gv_s_space]
        mov r8d, 6
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text
        mov r14d, eax

        mov eax, [r13 + GuiViewCtx.addr_space]
        and eax, 7
        shl eax, 3
        lea rcx, [rel gv_space_names]
        add rcx, rax
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        mov r8d, 8
        mov r9d, COL_CYAN
        call rast.rast_draw_text
        mov r14d, eax

        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        lea rcx, [rel gv_s_base]
        mov r8d, 8
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text
        mov r14d, eax

        lea rdi, [rsp + frame.tmp]
        mov rsi, [r13 + GuiViewCtx.mem_base]
        call rast.rast_fmt_hex64
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        lea rcx, [rsp + frame.tmp]
        mov r8d, 16
        mov r9d, COL_TEXT
        call rast.rast_draw_text

        add dword [rsp + frame.cur_y], GUI_ROW_H + 2
        mov ecx, [r12 + GuiRect.y]
        add ecx, [r12 + GuiRect.h]
        sub ecx, GUI_ROW_H
        mov [rsp + frame.y_end], ecx

        mov rax, [r13 + GuiViewCtx.scroll_top]
        mov [rsp + frame.row_idx], rax

    .lp:
        mov eax, [rsp + frame.cur_y]
        cmp eax, [rsp + frame.y_end]
        jg .done

        mov r13, [rsp + frame.vctx]
        mov rdi, [rsp + frame.mctx]
        mov rsi, [rsp + frame.row_idx]
        mov edx, [r13 + GuiViewCtx.addr_space]
        mov rcx, [r13 + GuiViewCtx.mem_base]
        lea r8, [rsp + frame.row]
        mov rax, [rsp + frame.vt]
        mov rax, [rax + mdl.UiModelVtable.get_mem_row]
        call rax // advise:contract mdl.ui_vfn_get_mem_row
        test rax, rax
        jz .done

        // Row bg
        mov r9d, COL_PANEL_BG
        test qword [rsp + frame.row_idx], 1
        jz .m_sel
        mov r9d, COL_ROW_ALT
    .m_sel:
        mov rax, [rsp + frame.row_idx]
        cmp rax, [r13 + GuiViewCtx.sel_row]
        jne .m_bg
        mov r9d, COL_ROW_SEL
    .m_bg:
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 2
        mov edx, [rsp + frame.cur_y]
        mov ecx, [r12 + GuiRect.w]
        sub ecx, 4
        mov r8d, GUI_ROW_H
        call rast.rast_fill_rect

        // Address
        lea rdi, [rsp + frame.tmp]
        mov rsi, [rsp + frame.row + mdl.UiMemRow.addr]
        call rast.rast_fmt_hex64
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 8
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.tmp]
        mov r8d, 16
        mov r9d, COL_CYAN
        call rast.rast_draw_text
        lea r14d, [eax + 12]

        // 16 hex bytes with per-byte known_mask check
        xor r15d, r15d
    .b_lp:
        cmp r15d, 16
        jae .ascii_part
        movzx eax, word [rsp + frame.row + mdl.UiMemRow.known_mask]
        bt eax, r15d
        jnc .b_unk
        lea rdi, [rsp + frame.tmp]
        movzx esi, byte [rsp + frame.row + mdl.UiMemRow.data + r15]
        call rast.rast_fmt_hex8
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.tmp]
        mov r8d, 2
        mov r9d, COL_TEXT
        call rast.rast_draw_text
        jmp .b_nxt
    .b_unk:
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rel gv_s_qq]
        mov r8d, 2
        mov r9d, COL_PURPLE
        call rast.rast_draw_text
    .b_nxt:
        add r14d, 22
        cmp r15d, 7
        jne .b_no_gap
        add r14d, 6
    .b_no_gap:
        add r15d, 1
        jmp .b_lp

    .ascii_part:
        add r14d, 8
        xor r15d, r15d
    .a_lp:
        cmp r15d, 16
        jae .nxt
        movzx eax, word [rsp + frame.row + mdl.UiMemRow.known_mask]
        bt eax, r15d
        jnc .a_unk
        movzx ecx, byte [rsp + frame.row + mdl.UiMemRow.data + r15]
        cmp cl, 0x20
        jb .a_dot
        cmp cl, 0x7E
        jbe .a_ch
    .a_dot:
        mov cl, '.'
    .a_ch:
        mov r8d, COL_GREEN
        jmp .a_draw
    .a_unk:
        mov cl, '?'
        mov r8d, COL_PURPLE
    .a_draw:
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        xor r9d, r9d
        call rast.rast_draw_char
        add r14d, font.FONT_W
        add r15d, 1
        jmp .a_lp

    .nxt:
        add dword [rsp + frame.cur_y], GUI_ROW_H
        add qword [rsp + frame.row_idx], 1
        jmp .lp
    .done:
    end
    ret

// ============================================================================
// 4. VIEW_PACKETS: Tree-Style KHD/PM4 Packet Inspector with Nested IB Guides
// ============================================================================
gview_render_packets:
    frame save rbx, r12, r13, r14, r15, locals(row: mdl.UiPktRow, vt: u64, mctx: u64, vctx: u64, cur_y: i32, y_end: i32, row_idx: u64), align 16
        mov rbx, rdi
        mov r12, rsi
        mov [rsp + frame.vt], rdx
        mov [rsp + frame.mctx], rcx
        mov [rsp + frame.vctx], r8

        lea rdx, [rel gv_t_pkts]
        mov ecx, GV_T_PKTS_LEN
        mov r8d, [r8 + GuiViewCtx.active]
        call gview_draw_frame

        mov eax, [r12 + GuiRect.y]
        add eax, GUI_HDR_H + 2
        mov [rsp + frame.cur_y], eax
        mov ecx, [r12 + GuiRect.y]
        add ecx, [r12 + GuiRect.h]
        sub ecx, GUI_ROW_H
        mov [rsp + frame.y_end], ecx

        mov r13, [rsp + frame.vctx]
        mov rax, [r13 + GuiViewCtx.scroll_top]
        mov [rsp + frame.row_idx], rax

    .lp:
        mov eax, [rsp + frame.cur_y]
        cmp eax, [rsp + frame.y_end]
        jg .done

        mov r13, [rsp + frame.vctx]
        mov rdi, [rsp + frame.mctx]
        mov rsi, [rsp + frame.row_idx]
        mov edx, [r13 + GuiViewCtx.pkt_view_mask]
        lea rcx, [rsp + frame.row]
        mov rax, [rsp + frame.vt]
        mov rax, [rax + mdl.UiModelVtable.get_pkt_row]
        call rax // advise:contract mdl.ui_vfn_get_pkt_row
        test rax, rax
        jz .done

        // Background
        mov r9d, COL_PANEL_BG
        test qword [rsp + frame.row_idx], 1
        jz .p_sel
        mov r9d, COL_ROW_ALT
    .p_sel:
        mov rax, [rsp + frame.row_idx]
        cmp rax, [r13 + GuiViewCtx.sel_row]
        jne .p_bg
        mov r9d, COL_ROW_SEL
    .p_bg:
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 2
        mov edx, [rsp + frame.cur_y]
        mov ecx, [r12 + GuiRect.w]
        sub ecx, 4
        mov r8d, GUI_ROW_H
        call rast.rast_fill_rect

        // Left colored accent pill for packet flags
        mov r15d, [rsp + frame.row + mdl.UiPktRow.flags]
        mov r9d, COL_TEXT
        test r15d, mdl.PKT_F_ERR
        jz .chk_ib
        mov r9d, COL_RED
        jmp .draw_bar
    .chk_ib:
        test r15d, mdl.PKT_F_IB
        jz .chk_hdr
        mov r9d, COL_AMBER
        jmp .draw_bar
    .chk_hdr:
        test r15d, mdl.PKT_F_HEADER
        jz .tree_guides
        mov r9d, COL_CYAN
    .draw_bar:
        push r9
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 4
        mov edx, [rsp + frame.cur_y + 8]
        add edx, 2
        mov ecx, 3
        mov r8d, GUI_ROW_H - 4
        call rast.rast_fill_rect
        pop r9

    .tree_guides:
        // Draw vertical tree guide lines for depth (1..8)
        mov r14d, [rsp + frame.row + mdl.UiPktRow.depth]
        cmp r14d, 8
        jbe .d_ok
        mov r14d, 8
    .d_ok:
        push r9
        xor ecx, ecx
    .tg_lp:
        cmp ecx, r14d
        jae .tg_done
        push rcx
        mov eax, ecx
        shl eax, 4
        add eax, [r12 + GuiRect.x]
        add eax, 16
        mov rdi, rbx
        mov esi, eax
        mov edx, [rsp + frame.cur_y + 16]
        mov ecx, GUI_ROW_H
        mov r8d, COL_TREE_LINE
        call rast.rast_vline
        pop rcx
        add ecx, 1
        jmp .tg_lp
    .tg_done:
        test r14d, r14d
        jz .draw_txt
        // Horizontal tree branch tick
        mov eax, r14d
        sub eax, 1
        shl eax, 4
        add eax, [r12 + GuiRect.x]
        add eax, 16
        mov rdi, rbx
        mov esi, eax
        mov edx, [rsp + frame.cur_y + 8]
        add edx, GUI_ROW_H >> 1
        mov ecx, 10
        mov r8d, COL_TREE_LINE
        call rast.rast_hline

    .draw_txt:
        pop r9
        mov eax, r14d
        shl eax, 4
        add eax, [r12 + GuiRect.x]
        add eax, 12
        mov rdi, rbx
        mov esi, eax
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.row + mdl.UiPktRow.text]
        mov r8d, [rsp + frame.row + mdl.UiPktRow.text_len]
        call rast.rast_draw_text

        add dword [rsp + frame.cur_y], GUI_ROW_H
        add qword [rsp + frame.row_idx], 1
        jmp .lp
    .done:
    end
    ret

// ============================================================================
// 5. VIEW_TIMELINE: Per-Pixel LOD Multi-Lane Activity + Flamegraph Call Nesting
// ============================================================================
gview_render_timeline:
    frame save rbx, r12, r13, r14, r15, locals(evbuf: ev.KtrEvent, tmp: u8[32], vt: u64, mctx: u64, vctx: u64, plot_x: i32, plot_y: i32, plot_w: i32, plot_h: i32, max_cnt: u64, flame_y: i32, flame_h: i32, depth: i32), align 16
        mov rbx, rdi
        mov r12, rsi
        mov [rsp + frame.vt], rdx
        mov [rsp + frame.mctx], rcx
        mov [rsp + frame.vctx], r8

        lea rdx, [rel gv_t_tl]
        mov ecx, GV_T_TL_LEN
        mov r8d, [r8 + GuiViewCtx.active]
        call gview_draw_frame

        // Geometry: left margin 40px for lane labels, top 20px for tick ruler
        mov eax, [r12 + GuiRect.x]
        add eax, 44
        mov [rsp + frame.plot_x], eax
        mov ecx, [r12 + GuiRect.w]
        sub ecx, 52
        cmp ecx, 16
        jl .done
        cmp ecx, GUI_MAX_LOD_COLS
        jle .pw_ok
        mov ecx, GUI_MAX_LOD_COLS
    .pw_ok:
        mov [rsp + frame.plot_w], ecx

        mov eax, [r12 + GuiRect.y]
        add eax, GUI_HDR_H + 22
        mov [rsp + frame.plot_y], eax
        mov edx, [r12 + GuiRect.h]
        sub edx, GUI_HDR_H + 30
        cmp edx, 40
        jl .done
        // Top 56% for LOD lanes, bottom 38% for flamegraph strip
        mov eax, edx
        imul eax, 56
        xor edx, edx
        mov ecx, 100
        div ecx
        mov [rsp + frame.plot_h], eax

        mov ecx, [rsp + frame.plot_y]
        add ecx, eax
        add ecx, 22
        mov [rsp + frame.flame_y], ecx
        mov edx, [r12 + GuiRect.y]
        add edx, [r12 + GuiRect.h]
        sub edx, ecx
        sub edx, 6
        mov [rsp + frame.flame_h], edx

        // Tick ruler text (tl_t0 on left, tl_t1 on right)
        mov r13, [rsp + frame.vctx]
        lea rdi, [rsp + frame.tmp]
        mov rsi, [r13 + GuiViewCtx.tl_t0]
        call rast.rast_fmt_u64
        mov rdi, rbx
        mov esi, [rsp + frame.plot_x]
        mov edx, [r12 + GuiRect.y]
        add edx, GUI_HDR_H + 3
        lea rcx, [rsp + frame.tmp]
        mov r8, rax
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text

        lea rdi, [rsp + frame.tmp]
        mov rsi, [r13 + GuiViewCtx.tl_t1]
        call rast.rast_fmt_u64
        mov r8, rax
        mov eax, [rsp + frame.plot_x]
        add eax, [rsp + frame.plot_w]
        mov ecx, r8d
        shl ecx, 3
        sub eax, ecx
        mov rdi, rbx
        mov esi, eax
        mov edx, [r12 + GuiRect.y]
        add edx, GUI_HDR_H + 3
        lea rcx, [rsp + frame.tmp]
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text

        // Draw 4 lane background bands + labels (CPU, MEM, GPU, SYS)
        mov r14d, [rsp + frame.plot_h]
        shr r14d, 2                 // lane_h = plot_h / 4
        cmp r14d, 4
        jl .done
        xor r15d, r15d
    .lane_bg_lp:
        cmp r15d, 4
        jae .query_lod
        mov eax, r15d
        imul eax, r14d
        add eax, [rsp + frame.plot_y]
        push rax
        mov rdi, rbx
        mov esi, [rsp + frame.plot_x]
        mov edx, eax
        mov ecx, [rsp + frame.plot_w]
        mov r8d, r14d
        sub r8d, 2
        mov r9d, COL_ROW_ALT
        call rast.rast_fill_rect
        pop rax
        // Lane label
        lea rcx, [rel gv_s_lane_cpu]
        cmp r15d, 1
        jne .ll2
        lea rcx, [rel gv_s_lane_mem]
        jmp .ll_draw
    .ll2:
        cmp r15d, 2
        jne .ll3
        lea rcx, [rel gv_s_lane_gpu]
        jmp .ll_draw
    .ll3:
        cmp r15d, 3
        jne .ll_draw
        lea rcx, [rel gv_s_lane_sys]
    .ll_draw:
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 8
        mov edx, eax
        mov r8d, 3
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text
        add r15d, 1
        jmp .lane_bg_lp

    .query_lod:
        // Call vtable.query_timeline(mctx, t0, t1, plot_w, lod_buf)
        mov r13, [rsp + frame.vctx]
        mov rdi, [rsp + frame.mctx]
        mov rsi, [r13 + GuiViewCtx.tl_t0]
        mov rdx, [r13 + GuiViewCtx.tl_t1]
        mov ecx, [rsp + frame.plot_w]
        mov r8, [r13 + GuiViewCtx.lod_buf]
        mov rax, [rsp + frame.vt]
        mov rax, [rax + mdl.UiModelVtable.query_timeline]
        call rax // advise:contract mdl.ui_vfn_query_timeline
        test rax, rax
        js .draw_cursor

        // Find max total_count across columns for normalization
        mov r15, [r13 + GuiViewCtx.lod_buf]
        mov qword [rsp + frame.max_cnt], 1
        xor ecx, ecx
        mov edx, [rsp + frame.plot_w]
    .max_lp:
        cmp ecx, edx
        jae .draw_bars
        mov eax, ecx
        shl eax, 6                  // * 64 (KidxLodBucket.SIZE)
        mov r8, [r15 + rax + fmt.KidxLodBucket.total_count]
        cmp r8, [rsp + frame.max_cnt]
        jbe .max_nxt
        mov [rsp + frame.max_cnt], r8
    .max_nxt:
        add ecx, 1
        jmp .max_lp

    .draw_bars:
        // Render per-pixel activity bars across the 4 lanes
        xor r15d, r15d              // col = 0..plot_w-1
    .col_lp:
        cmp r15d, [rsp + frame.plot_w]
        jae .draw_flame
        mov r13, [rsp + frame.vctx]
        mov rax, [r13 + GuiViewCtx.lod_buf]
        mov ecx, r15d
        shl ecx, 6
        add rax, rcx                // KidxLodBucket*
        mov r8, [rax + fmt.KidxLodBucket.total_count]
        test r8, r8
        jz .col_nxt

        // Bar height = max(2, (count * (lane_h - 3)) / max_cnt)
        push rax
        mov ecx, r14d
        sub ecx, 3
        cmp ecx, 2
        jge .ch_ok
        mov ecx, 2
    .ch_ok:
        mov rax, r8
        imul rax, rcx
        xor edx, edx
        mov r9, [rsp + frame.max_cnt + 8]
        div r9
        cmp eax, 2
        jae .bh_ok
        mov eax, 2
    .bh_ok:
        cmp eax, ecx
        jbe .bh_cap
        mov eax, ecx
    .bh_cap:
        mov r10d, eax               // bar_h
        pop rax

        // Lane 0 (CPU): blue bar
        mov rdi, rbx
        mov esi, [rsp + frame.plot_x]
        add esi, r15d
        mov edx, [rsp + frame.plot_y]
        add edx, r14d
        sub edx, 2
        sub edx, r10d
        mov ecx, 1
        mov r8d, r10d
        mov r9d, COL_BLUE
        push rax
        push r10
        call rast.rast_fill_rect
        pop r10
        pop rax

        // Lane 1 (MEM): kind_counts[2] (+8) -> green bar
        mov ecx, [rax + fmt.KidxLodBucket.kind_counts + 8]
        test ecx, ecx
        jz .chk_l2
        mov esi, [rsp + frame.plot_x]
        add esi, r15d
        mov edx, [rsp + frame.plot_y]
        add edx, r14d
        add edx, r14d
        sub edx, 2
        sub edx, r10d
        push rax
        push r10
        mov rdi, rbx
        mov ecx, 1
        mov r8d, r10d
        mov r9d, COL_GREEN
        call rast.rast_fill_rect
        pop r10
        pop rax

    .chk_l2:
        // Lane 2 (GPU/PKT): kind_counts[5] (+20) -> amber bar
        mov ecx, [rax + fmt.KidxLodBucket.kind_counts + 20]
        test ecx, ecx
        jz .chk_l3
        mov esi, [rsp + frame.plot_x]
        add esi, r15d
        mov edx, [rsp + frame.plot_y]
        lea edx, [edx + r14d * 2]
        add edx, r14d
        sub edx, 2
        sub edx, r10d
        push rax
        push r10
        mov rdi, rbx
        mov ecx, 1
        mov r8d, r10d
        mov r9d, COL_AMBER
        call rast.rast_fill_rect
        pop r10
        pop rax

    .chk_l3:
        // Lane 3 (SYS/SYNC): kind_counts[3] (+12) -> teal bar
        mov ecx, [rax + fmt.KidxLodBucket.kind_counts + 12]
        test ecx, ecx
        jz .chk_loss
        mov esi, [rsp + frame.plot_x]
        add esi, r15d
        mov edx, [rsp + frame.plot_y]
        lea edx, [edx + r14d * 4]
        sub edx, 2
        sub edx, r10d
        push rax
        mov rdi, rbx
        mov ecx, 1
        mov r8d, r10d
        mov r9d, COL_TEAL
        call rast.rast_fill_rect
        pop rax

    .chk_loss:
        // Red loss marker across top if loss_count > 0
        cmp dword [rax + fmt.KidxLodBucket.loss_count], 0
        je .col_nxt
        mov rdi, rbx
        mov esi, [rsp + frame.plot_x]
        add esi, r15d
        mov edx, [rsp + frame.plot_y]
        mov ecx, 1
        mov r8d, 4
        mov r9d, COL_RED
        call rast.rast_fill_rect

    .col_nxt:
        add r15d, 1
        jmp .col_lp

    .draw_flame:
        // Flamegraph-style call nesting strip derived from bounded window of 32 events around cursor_seq
        cmp dword [rsp + frame.flame_h], 24
        jl .draw_cursor

        mov rdi, rbx
        mov esi, [rsp + frame.plot_x]
        mov edx, [rsp + frame.flame_y]
        sub edx, 18
        lea rcx, [rel gv_s_flame]
        mov r8d, GV_S_FLAME_LEN
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text

        mov r13, [rsp + frame.vctx]
        mov r14, [r13 + GuiViewCtx.cursor]
        mov r14, [r14 + mdl.UiCursor.cursor_seq]
        cmp r14, 16
        jb .fl_start0
        sub r14, 16
        jmp .fl_go
    .fl_start0:
        xor r14d, r14d
    .fl_go:
        mov dword [rsp + frame.depth], 0
        xor r15d, r15d              // i = 0..31
    .fl_lp:
        cmp r15d, 32
        jae .draw_cursor
        mov rdi, [rsp + frame.mctx]
        lea rsi, [r14 + r15]
        lea rdx, [rsp + frame.evbuf]
        mov rax, [rsp + frame.vt]
        mov rax, [rax + mdl.UiModelVtable.get_event_row]
        call rax // advise:contract mdl.ui_vfn_get_event_row
        test rax, rax
        jz .draw_cursor

        // Derive nesting depth from event kind (BRANCH/SYSCALL/CMD_PACKET nest deeper; SYNC/MEM step out)
        movzx eax, word [rsp + frame.evbuf + ev.KtrEvent.kind]
        mov ecx, [rsp + frame.depth]
        cmp eax, ev.EVT_BRANCH
        je .d_inc
        cmp eax, ev.EVT_SYSCALL
        je .d_inc
        cmp eax, ev.EVT_CMD_PACKET
        je .d_inc
        cmp eax, ev.EVT_SYNC
        je .d_dec
        cmp eax, ev.EVT_MEM_ACCESS
        je .d_dec
        jmp .d_clamp
    .d_inc:
        add ecx, 1
        jmp .d_clamp
    .d_dec:
        sub ecx, 1
    .d_clamp:
        test ecx, ecx
        jns .d_c1
        xor ecx, ecx
    .d_c1:
        cmp ecx, 3
        jle .d_c2
        mov ecx, 3
    .d_c2:
        mov [rsp + frame.depth], ecx

        // Compute horizontal span for slot i out of 32
        mov eax, [rsp + frame.plot_w]
        imul eax, r15d
        shr eax, 5                  // x_off = plot_w * i / 32
        mov edx, [rsp + frame.plot_w]
        shr edx, 5                  // bar_w = plot_w / 32
        cmp edx, 3
        jae .bw_ok
        mov edx, 3
    .bw_ok:
        // Draw nested bars from level 0..depth
        xor ecx, ecx
    .lv_lp:
        cmp ecx, [rsp + frame.depth]
        jg .fl_nxt
        push rcx
        push rax
        push rdx
        lea r8, [rel gv_flame_cols]
        mov r9d, [r8 + rcx * 4]
        mov esi, [rsp + frame.plot_x + 24]
        add esi, eax
        mov edi, ecx
        imul edi, 14
        add edi, [rsp + frame.flame_y + 24]
        mov ecx, edx
        sub ecx, 1
        mov edx, edi
        mov r8d, 12
        mov rdi, rbx
        call rast.rast_fill_rect
        pop rdx
        pop rax
        pop rcx
        add ecx, 1
        jmp .lv_lp

    .fl_nxt:
        add r15d, 1
        jmp .fl_lp

    .draw_cursor:
        // Vertical cursor hairline
        mov r13, [rsp + frame.vctx]
        mov rax, [r13 + GuiViewCtx.cursor]
        mov rax, [rax + mdl.UiCursor.cursor_time]
        mov rcx, [r13 + GuiViewCtx.tl_t0]
        mov rdx, [r13 + GuiViewCtx.tl_t1]
        cmp rax, rcx
        jb .done
        cmp rax, rdx
        ja .done
        sub rdx, rcx
        test rdx, rdx
        jz .done
        sub rax, rcx
        mov r8d, [rsp + frame.plot_w]
        imul rax, r8
        xor edx, edx
        mov rcx, [r13 + GuiViewCtx.tl_t1]
        sub rcx, [r13 + GuiViewCtx.tl_t0]
        div rcx
        mov rdi, rbx
        mov esi, [rsp + frame.plot_x]
        add esi, eax
        mov edx, [rsp + frame.plot_y]
        mov ecx, [rsp + frame.plot_h]
        mov r8d, COL_AMBER
        call rast.rast_vline

    .done:
    end
    ret

// ============================================================================
// 6. VIEW_EVENTS: Virtualized Event Table
// ============================================================================
gview_render_events:
    frame save rbx, r12, r13, r14, r15, locals(evbuf: ev.KtrEvent, tmp: u8[32], vt: u64, mctx: u64, vctx: u64, cur_y: i32, y_end: i32, seq_idx: u64), align 16
        mov rbx, rdi
        mov r12, rsi
        mov [rsp + frame.vt], rdx
        mov [rsp + frame.mctx], rcx
        mov [rsp + frame.vctx], r8

        lea rdx, [rel gv_t_events]
        mov ecx, GV_T_EVENTS_LEN
        mov r8d, [r8 + GuiViewCtx.active]
        call gview_draw_frame

        // Column header
        mov eax, [r12 + GuiRect.y]
        add eax, GUI_HDR_H + 2
        mov [rsp + frame.cur_y], eax
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 8
        mov edx, eax
        lea rcx, [rel gv_s_ev_hdr]
        mov r8d, GV_S_EV_HDR_LEN
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text

        add dword [rsp + frame.cur_y], GUI_ROW_H
        mov ecx, [r12 + GuiRect.y]
        add ecx, [r12 + GuiRect.h]
        sub ecx, GUI_ROW_H
        mov [rsp + frame.y_end], ecx

        mov r13, [rsp + frame.vctx]
        mov rax, [r13 + GuiViewCtx.scroll_top]
        mov [rsp + frame.seq_idx], rax

    .lp:
        mov eax, [rsp + frame.cur_y]
        cmp eax, [rsp + frame.y_end]
        jg .done

        mov rdi, [rsp + frame.mctx]
        mov rsi, [rsp + frame.seq_idx]
        lea rdx, [rsp + frame.evbuf]
        mov rax, [rsp + frame.vt]
        mov rax, [rax + mdl.UiModelVtable.get_event_row]
        call rax // advise:contract mdl.ui_vfn_get_event_row
        test rax, rax
        jz .done

        // Background
        mov r9d, COL_PANEL_BG
        test qword [rsp + frame.seq_idx], 1
        jz .e_sel
        mov r9d, COL_ROW_ALT
    .e_sel:
        mov r13, [rsp + frame.vctx]
        mov rax, [rsp + frame.seq_idx]
        cmp rax, [r13 + GuiViewCtx.sel_row]
        jne .e_bg
        mov r9d, COL_ROW_SEL
    .e_bg:
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 2
        mov edx, [rsp + frame.cur_y]
        mov ecx, [r12 + GuiRect.w]
        sub ecx, 4
        mov r8d, GUI_ROW_H
        call rast.rast_fill_rect

        mov r14d, [r12 + GuiRect.x]
        add r14d, 8

        // SEQ
        lea rdi, [rsp + frame.tmp]
        mov rsi, [rsp + frame.evbuf + ev.KtrEvent.source_seq]
        call rast.rast_fmt_u64
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.tmp]
        mov r8, rax
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text
        add r14d, 80

        // TICK
        lea rdi, [rsp + frame.tmp]
        mov rsi, [rsp + frame.evbuf + ev.KtrEvent.local_tick]
        call rast.rast_fmt_u64
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.tmp]
        mov r8, rax
        mov r9d, COL_TEXT
        call rast.rast_draw_text
        add r14d, 128

        // KIND colored tag
        movzx eax, word [rsp + frame.evbuf + ev.KtrEvent.kind]
        cmp eax, ev.EVT_KIND_MAX
        jb .k_ok
        xor eax, eax
    .k_ok:
        mov r9d, COL_BLUE
        cmp eax, ev.EVT_MEM_ACCESS
        jne .kc2
        mov r9d, COL_GREEN
        jmp .kc_go
    .kc2:
        cmp eax, ev.EVT_CMD_PACKET
        jne .kc3
        mov r9d, COL_AMBER
        jmp .kc_go
    .kc3:
        cmp eax, ev.EVT_LOSS
        jne .kc4
        mov r9d, COL_RED
        jmp .kc_go
    .kc4:
        cmp eax, ev.EVT_GPU_WAVE
        jne .kc_go
        mov r9d, COL_PURPLE
    .kc_go:
        shl eax, 2
        lea rcx, [rel gv_kind_tags]
        add rcx, rax
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        mov r8d, 4
        call rast.rast_draw_text
        add r14d, 48

        // ACTOR
        lea rdi, [rsp + frame.tmp]
        mov esi, [rsp + frame.evbuf + ev.KtrEvent.actor_id]
        call rast.rast_fmt_u64
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.tmp]
        mov r8, rax
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text
        add r14d, 40

        // PC
        lea rdi, [rsp + frame.tmp]
        mov rsi, [rsp + frame.evbuf + ev.KtrEvent.pc]
        call rast.rast_fmt_hex64
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.tmp]
        mov r8d, 16
        mov r9d, COL_CYAN
        call rast.rast_draw_text
        add r14d, 136

        // ADDR
        lea rdi, [rsp + frame.tmp]
        mov rsi, [rsp + frame.evbuf + ev.KtrEvent.addr]
        call rast.rast_fmt_hex64
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cur_y]
        add edx, 1
        lea rcx, [rsp + frame.tmp]
        mov r8d, 16
        mov r9d, COL_TEXT
        call rast.rast_draw_text

        add dword [rsp + frame.cur_y], GUI_ROW_H
        add qword [rsp + frame.seq_idx], 1
        jmp .lp
    .done:
    end
    ret

// ============================================================================
// 7. VIEW_COUNTERS: Graphical Multi-Series Line + Area Charts from LOD
// ============================================================================
gview_render_counters:
    frame save rbx, r12, r13, r14, r15, locals(tmp: u8[32], vt: u64, mctx: u64, vctx: u64, gx: i32, gw: i32, gh: i32, g1_y: i32, g2_y: i32, n_pts: i32, max_cnt: u64, max_val: u64, prev_x: i32, prev_y: i32, prev_y2: i32), align 16
        mov rbx, rdi
        mov r12, rsi
        mov [rsp + frame.vt], rdx
        mov [rsp + frame.mctx], rcx
        mov [rsp + frame.vctx], r8

        lea rdx, [rel gv_t_counters]
        mov ecx, GV_T_COUNTERS_LEN
        mov r8d, [r8 + GuiViewCtx.active]
        call gview_draw_frame

        mov eax, [r12 + GuiRect.x]
        add eax, 10
        mov [rsp + frame.gx], eax
        mov ecx, [r12 + GuiRect.w]
        sub ecx, 20
        cmp ecx, 32
        jl .done
        mov [rsp + frame.gw], ecx

        // Sample count capped at min(gw, 192) for crisp polyline segments
        mov edx, ecx
        cmp edx, 192
        jle .np_ok
        mov edx, 192
    .np_ok:
        mov [rsp + frame.n_pts], edx

        mov eax, [r12 + GuiRect.h]
        sub eax, GUI_HDR_H + 56
        shr eax, 1
        cmp eax, 24
        jl .done
        mov [rsp + frame.gh], eax

        mov ecx, [r12 + GuiRect.y]
        add ecx, GUI_HDR_H + 22
        mov [rsp + frame.g1_y], ecx
        add ecx, eax
        add ecx, 24
        mov [rsp + frame.g2_y], ecx

        // Query LOD
        mov r13, [rsp + frame.vctx]
        mov rdi, [rsp + frame.mctx]
        mov rsi, [r13 + GuiViewCtx.tl_t0]
        mov rdx, [r13 + GuiViewCtx.tl_t1]
        mov ecx, [rsp + frame.n_pts]
        mov r8, [r13 + GuiViewCtx.lod_buf]
        mov rax, [rsp + frame.vt]
        mov rax, [rax + mdl.UiModelVtable.query_timeline]
        call rax // advise:contract mdl.ui_vfn_query_timeline
        test rax, rax
        js .done

        // Compute max_cnt and max_val
        mov qword [rsp + frame.max_cnt], 1
        mov qword [rsp + frame.max_val], 1
        mov r14, [r13 + GuiViewCtx.lod_buf]
        xor ecx, ecx
    .mx_lp:
        cmp ecx, [rsp + frame.n_pts]
        jae .draw_charts
        mov eax, ecx
        shl eax, 6
        mov r8, [r14 + rax + fmt.KidxLodBucket.total_count]
        cmp r8, [rsp + frame.max_cnt]
        jbe .mx_v
        mov [rsp + frame.max_cnt], r8
    .mx_v:
        mov r8, [r14 + rax + fmt.KidxLodBucket.max_val]
        cmp r8, [rsp + frame.max_val]
        jbe .mx_nxt
        mov [rsp + frame.max_val], r8
    .mx_nxt:
        add ecx, 1
        jmp .mx_lp

    .draw_charts:
        // Chart 1 label + background + horizontal gridlines
        mov rdi, rbx
        mov esi, [rsp + frame.gx]
        mov edx, [rsp + frame.g1_y]
        sub edx, 18
        lea rcx, [rel gv_s_c_rate]
        mov r8d, GV_S_C_RATE_LEN
        mov r9d, COL_CYAN
        call rast.rast_draw_text
        mov r15d, eax

        lea rdi, [rsp + frame.tmp]
        mov rsi, [rsp + frame.max_cnt]
        call rast.rast_fmt_u64
        mov rdi, rbx
        mov esi, r15d
        mov edx, [rsp + frame.g1_y]
        sub edx, 18
        lea rcx, [rsp + frame.tmp]
        mov r8, rax
        mov r9d, COL_TEXT
        call rast.rast_draw_text

        mov rdi, rbx
        mov esi, [rsp + frame.gx]
        mov edx, [rsp + frame.g1_y]
        mov ecx, [rsp + frame.gw]
        mov r8d, [rsp + frame.gh]
        mov r9d, COL_BG
        call rast.rast_fill_rect

        mov rdi, rbx
        mov esi, [rsp + frame.gx]
        mov edx, [rsp + frame.g1_y]
        mov eax, [rsp + frame.gh]
        shr eax, 1
        add edx, eax
        mov ecx, [rsp + frame.gw]
        mov r8d, COL_GRID
        call rast.rast_hline

        // Chart 2 label + background + gridline
        mov rdi, rbx
        mov esi, [rsp + frame.gx]
        mov edx, [rsp + frame.g2_y]
        sub edx, 18
        lea rcx, [rel gv_s_c_val]
        mov r8d, GV_S_C_VAL_LEN
        mov r9d, COL_AMBER
        call rast.rast_draw_text

        mov rdi, rbx
        mov esi, [rsp + frame.gx]
        mov edx, [rsp + frame.g2_y]
        mov ecx, [rsp + frame.gw]
        mov r8d, [rsp + frame.gh]
        mov r9d, COL_BG
        call rast.rast_fill_rect

        mov rdi, rbx
        mov esi, [rsp + frame.gx]
        mov edx, [rsp + frame.g2_y]
        mov eax, [rsp + frame.gh]
        shr eax, 1
        add edx, eax
        mov ecx, [rsp + frame.gw]
        mov r8d, COL_GRID
        call rast.rast_hline

        // Plot polylines + area fills
        xor r15d, r15d              // i = 0..n_pts-1
    .pt_lp:
        cmp r15d, [rsp + frame.n_pts]
        jae .done
        // x = gx + (i * (gw - 1)) / max(1, n_pts - 1)
        mov eax, [rsp + frame.gw]
        sub eax, 1
        imul eax, r15d
        mov ecx, [rsp + frame.n_pts]
        sub ecx, 1
        cmp ecx, 1
        jae .div_x
        mov ecx, 1
    .div_x:
        xor edx, edx
        div ecx
        add eax, [rsp + frame.gx]
        mov r14d, eax               // cur_x

        // y1 from total_count
        mov r13, [rsp + frame.vctx]
        mov r8, [r13 + GuiViewCtx.lod_buf]
        mov ecx, r15d
        shl ecx, 6
        add r8, rcx                 // KidxLodBucket*
        mov rax, [r8 + fmt.KidxLodBucket.total_count]
        mov ecx, [rsp + frame.gh]
        sub ecx, 4
        imul rax, rcx
        xor edx, edx
        mov r9, [rsp + frame.max_cnt]
        div r9
        mov edx, [rsp + frame.g1_y]
        add edx, [rsp + frame.gh]
        sub edx, 2
        sub edx, eax                // y1

        // Area bar under chart 1
        push r8
        push rdx
        mov rdi, rbx
        mov esi, r14d
        mov ecx, 2
        mov r8d, eax
        add r8d, 1
        mov r9d, COL_BLUE_DARK
        call rast.rast_fill_rect
        pop rdx
        pop r8

        // Polyline chart 1
        test r15d, r15d
        jz .c2_calc
        push r8
        push rdx
        mov rdi, rbx
        mov esi, [rsp + frame.prev_x + 16]
        mov ecx, r14d
        mov r8d, edx
        mov edx, [rsp + frame.prev_y + 16]
        mov r9d, COL_CYAN
        call rast.rast_draw_line
        pop rdx
        pop r8

    .c2_calc:
        mov [rsp + frame.prev_y], edx
        // y2 from max_val using 128-bit mul + div so large 64-bit values never overflow
        mov rax, [r8 + fmt.KidxLodBucket.max_val]
        mov ecx, [rsp + frame.gh]
        sub ecx, 4
        mul rcx
        mov r9, [rsp + frame.max_val]
        div r9
        mov edx, [rsp + frame.g2_y]
        add edx, [rsp + frame.gh]
        sub edx, 2
        sub edx, eax                // y2

        test r15d, r15d
        jz .pt_save
        push rdx
        mov rdi, rbx
        mov esi, [rsp + frame.prev_x + 8]
        mov ecx, r14d
        mov r8d, edx
        mov edx, [rsp + frame.prev_y2 + 8]
        mov r9d, COL_AMBER
        call rast.rast_draw_line
        pop rdx
    .pt_save:
        mov [rsp + frame.prev_x], r14d
        mov [rsp + frame.prev_y2], edx
        add r15d, 1
        jmp .pt_lp
    .done:
    end
    ret

// ============================================================================
// 8. VIEW_CONTRACT: Contract Status Card & GP/VEC Register Bitmask Grid
// ============================================================================
gview_render_contract:
    frame save rbx, r12, r13, r14, r15, locals(info: mdl.UiContractInfo, tmp: u8[32], vt: u64, mctx: u64, vctx: u64, cy: i32), align 16
        mov rbx, rdi
        mov r12, rsi
        mov [rsp + frame.vt], rdx
        mov [rsp + frame.mctx], rcx
        mov [rsp + frame.vctx], r8

        lea rdx, [rel gv_t_contract]
        mov ecx, GV_T_CONTRACT_LEN
        mov r8d, [r8 + GuiViewCtx.active]
        call gview_draw_frame

        mov r13, [rsp + frame.vctx]
        mov rax, [r13 + GuiViewCtx.cursor]
        mov rsi, [rax + mdl.UiCursor.cursor_pc]
        mov rdi, [rsp + frame.mctx]
        lea rdx, [rsp + frame.info]
        mov rax, [rsp + frame.vt]
        mov rax, [rax + mdl.UiModelVtable.get_contract_info]
        call rax // advise:contract mdl.ui_vfn_get_contract_info

        mov eax, [r12 + GuiRect.y]
        add eax, GUI_HDR_H + 8
        mov [rsp + frame.cy], eax

        // Status pill
        mov ecx, [rsp + frame.info + mdl.UiContractInfo.check_status]
        cmp dword [rsp + frame.info + mdl.UiContractInfo.has_contract], 0
        jne .has_ct
        mov ecx, mdl.CSTAT_NO_CONTRACT
    .has_ct:
        mov r9d, COL_HEADER_BG
        mov r14d, COL_TEXT_DIM
        lea r15, [rel gv_s_no_ct]
        mov r8d, GV_S_NO_CT_LEN
        cmp ecx, mdl.CSTAT_PASS
        jne .st_fail
        mov r9d, COL_GREEN_DARK
        mov r14d, COL_GREEN
        lea r15, [rel gv_s_ct_pass]
        mov r8d, GV_S_CT_PASS_LEN
        jmp .st_draw
    .st_fail:
        cmp ecx, mdl.CSTAT_FAIL
        jne .st_decl
        mov r9d, COL_RED_DARK
        mov r14d, COL_RED
        lea r15, [rel gv_s_ct_fail]
        mov r8d, GV_S_CT_FAIL_LEN
        jmp .st_draw
    .st_decl:
        test ecx, ecx               // CSTAT_DECLARED == 0
        jnz .st_draw
        mov r9d, COL_BLUE_DARK
        mov r14d, COL_CYAN
        lea r15, [rel gv_s_ct_decl]
        mov r8d, GV_S_CT_DECL_LEN
    .st_draw:
        push r8
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 10
        mov edx, [rsp + frame.cy + 8]
        mov ecx, 108
        mov r8d, 22
        call rast.rast_fill_rect
        pop r8
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 18
        mov edx, [rsp + frame.cy]
        add edx, 3
        mov rcx, r15
        mov r9d, r14d
        call rast.rast_draw_text

        // Symbol name next to status pill
        cmp dword [rsp + frame.info + mdl.UiContractInfo.has_contract], 0
        je .done
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 130
        mov edx, [rsp + frame.cy]
        add edx, 3
        lea rcx, [rsp + frame.info + mdl.UiContractInfo.sym_name]
        mov r8d, [rsp + frame.info + mdl.UiContractInfo.sym_name_len]
        mov r9d, COL_TEXT
        call rast.rast_draw_text

        add dword [rsp + frame.cy], 30

        // Address + stack_max + stack_net
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 10
        mov edx, [rsp + frame.cy]
        lea rcx, [rel gv_s_addr]
        mov r8d, 10
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text
        mov r14d, eax

        lea rdi, [rsp + frame.tmp]
        mov rsi, [rsp + frame.info + mdl.UiContractInfo.sym_addr]
        call rast.rast_fmt_hex64
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cy]
        lea rcx, [rsp + frame.tmp]
        mov r8d, 16
        mov r9d, COL_CYAN
        call rast.rast_draw_text

        add dword [rsp + frame.cy], 22
        // stack_max=N  stack_net=N
        mov rdi, rbx
        mov esi, [r12 + GuiRect.x]
        add esi, 10
        mov edx, [rsp + frame.cy]
        lea rcx, [rel gv_s_smax]
        mov r8d, 10
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text
        mov r14d, eax

        lea rdi, [rsp + frame.tmp]
        mov rsi, [rsp + frame.info + mdl.UiContractInfo.stack_max]
        call rast.rast_fmt_i64
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cy]
        lea rcx, [rsp + frame.tmp]
        mov r8, rax
        mov r9d, COL_AMBER
        call rast.rast_draw_text
        lea r14d, [eax + 20]

        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cy]
        lea rcx, [rel gv_s_snet]
        mov r8d, 10
        mov r9d, COL_TEXT_DIM
        call rast.rast_draw_text
        mov r14d, eax

        lea rdi, [rsp + frame.tmp]
        mov rsi, [rsp + frame.info + mdl.UiContractInfo.stack_net]
        call rast.rast_fmt_i64
        mov rdi, rbx
        mov esi, r14d
        mov edx, [rsp + frame.cy]
        lea rcx, [rsp + frame.tmp]
        mov r8, rax
        mov r9d, COL_GREEN
        call rast.rast_draw_text

        // GP Register bitmask grid (IN=green, OUT=cyan, CLOB=amber)
        add dword [rsp + frame.cy], 28
        xor r15d, r15d              // reg 0..15
    .rg_lp:
        cmp r15d, 16
        jae .done
        mov eax, r15d
        and eax, 7                  // col 0..7
        imul eax, 56
        add eax, [r12 + GuiRect.x]
        add eax, 10
        mov r14d, eax               // px
        mov edx, r15d
        shr edx, 3                  // row 0..1
        imul edx, 24
        add edx, [rsp + frame.cy]   // py

        // Determine pill color from bitmasks
        mov r9d, COL_HEADER_BG
        mov r8d, COL_TEXT_DIM
        mov rax, [rsp + frame.info + mdl.UiContractInfo.clob_gp]
        bt rax, r15
        jnc .chk_in
        mov r9d, COL_AMBER_DARK
        mov r8d, COL_AMBER
    .chk_in:
        mov rax, [rsp + frame.info + mdl.UiContractInfo.in_gp]
        bt rax, r15
        jnc .chk_out
        mov r9d, COL_GREEN_DARK
        mov r8d, COL_GREEN
    .chk_out:
        mov rax, [rsp + frame.info + mdl.UiContractInfo.out_gp]
        bt rax, r15
        jnc .rg_draw
        mov r9d, COL_BLUE_DARK
        mov r8d, COL_CYAN
    .rg_draw:
        push rdx
        push r8
        mov rdi, rbx
        mov esi, r14d
        mov ecx, 50
        mov r8d, 20
        call rast.rast_fill_rect
        pop r9                      // fg color
        pop rdx
        mov eax, r15d
        shl eax, 2
        lea rcx, [rel gv_gp_names]
        add rcx, rax
        mov rdi, rbx
        lea esi, [r14d + 8]
        add edx, 2
        mov r8d, 4
        call rast.rast_draw_text

        add r15d, 1
        jmp .rg_lp
    .done:
    end
    ret
end
