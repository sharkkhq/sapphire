// tools/defogger/ui/widgets.asm — Layer 2: Pure Model->Cells Virtualized View Renderers
// Zero OS calls, zero allocations, 0 bytes emitted on import.
// Every view does work strictly proportional to visible rows/columns (never data size).

if_arch x86_64
else
    assert 0
end

bits 64

import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/ui/term.asm" as term
import "defogger/ui/model.asm" as mdl
import "defogger/ui/path_elide.asm" as pe

WIDGET_MAX_LOD_COLS = 512

struct Rect
    x: u32
    y: u32
    w: u32
    h: u32
end
assert Rect.SIZE == 16

struct ViewRenderCtx
    cursor:        u64      // +0  UiCursor*
    summary:       u64      // +8  UiSummary*
    lod_buf:       u64      // +16 KidxLodBucket[WIDGET_MAX_LOD_COLS]*
    scroll_top:    u64      // +24 first visible row/seq index
    sel_row:       u64      // +32 selected row/seq index
    tl_t0:         u64      // +40 timeline window start tick
    tl_t1:         u64      // +48 timeline window end tick
    mem_base:      u64      // +56 memory view base address
    reg_fmt:       u32      // +64 REGFMT_*
    mem_fmt:       u32      // +68 MEMFMT_*
    addr_space:    u32      // +72 ADDR_SPACE_*
    pkt_view_mask: u32      // +76 PM4_VIEW_*
    isa_mode:      u32      // +80 ISA_X86_64 or ISA_A64
    active:        u32      // +84 1 if pane is focused
end
assert ViewRenderCtx.SIZE == 88

// ---- Contracts ----
contract wid_fmt_u64
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, r8, r9, flags
    stack_max 32
    stack_net 0
end

contract wid_fmt_hex64
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, r8, flags
    stack_max 0
    stack_net 0
end

contract wid_fmt_hex8
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, flags
    stack_max 0
    stack_net 0
end

contract wid_draw_box
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 192
    stack_net 0
end

contract wid_render_source
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 976
    stack_net 0
end

contract wid_render_regs
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 512
    stack_net 0
end

contract wid_render_mem
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 480
    stack_net 0
end

contract wid_render_packets
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1056
    stack_net 0
end

contract wid_render_timeline
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 512
    stack_net 0
end

contract wid_render_events
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1056
    stack_net 0
end

contract wid_render_counters
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 512
    stack_net 0
end

contract wid_render_contract
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 640
    stack_net 0
end

region rodata, align=8

wid_hex_chars:  byte "0123456789abcdef"

// View titles
s_vt_source:    byte "Source + Disasm"
S_VT_SOURCE_LEN = 15
s_vt_regs:      byte "Registers"
S_VT_REGS_LEN = 9
s_vt_mem:       byte "Memory"
S_VT_MEM_LEN = 6
s_vt_pkts:      byte "Packets (KHD/PM4)"
S_VT_PKTS_LEN = 17
s_vt_tl:        byte "Timeline (LOD)"
S_VT_TL_LEN = 14
s_vt_events:    byte "Events"
S_VT_EVENTS_LEN = 6
s_vt_counters:  byte "Counters"
S_VT_COUNTERS_LEN = 8
s_vt_contract:  byte "Contract (.defogger)"
S_VT_CONTRACT_LEN = 20

// Reg format labels (contiguous 7-byte table under one label for --gc)
s_rf_hex:
    byte "[HEX64]"
    byte "[U32]  "
    byte "[F32]  "
    byte "[U8]   "

// Address space labels (fixed 8B)
wid_space_names:
    byte "UNKNOWN ", "CPU_VIRT", "CPU_PHYS", "GST_PHYS"
    byte "MMIO_BAR", "GPU_VIRT", "GPU_LDS ", "GPU_SCR "

// Memory header labels (contiguous 10-byte table under one label for --gc)
s_mf_hex:
    byte " HEX+ASCII"
    byte " U32      "
    byte " U64      "
s_unk_pair:     byte "??"

// Packet header
s_pkt_bar:      byte "View: [s]Sym [b]Bit [r]Raw [p]Proto"
S_PKT_BAR_LEN = 35
s_pkt_none:     byte "(no KHD/PM4 packets loaded)"
S_PKT_NONE_LEN = 27

// Timeline track labels (fixed 8 bytes each)
wid_tl_tracks:
    byte "ALL     "
    byte "CPU_INSN"
    byte "BRANCH  "
    byte "MEM_ACC "
    byte "SYSCALL "
    byte "SIGNAL  "
    byte "LOSS    "

// Event list header & kind names (fixed 4 bytes each)
s_ev_hdr:       byte "SEQ      TICK       KIND ACT PC               ADDR             VAL"
S_EV_HDR_LEN = 66
wid_ev_kinds:
    byte "UNK ", "INSN", "BR  ", "MEM ", "SYS ", "SIG ", "IRQ ", "MMIO"
    byte "DMA ", "PCIE", "PKT ", "WAVE", "SYNC", "PERF", "ENT ", "CLK "
    byte "LOSS", "SNAP", "DBG "

// Contract panel labels
s_ct_fn:        byte "Function : "
s_ct_st:        byte "Status   : "
s_ct_st_decl:   byte "[DECLARED - STATIC]"
s_ct_st_pass:   byte "[RUNTIME PASS]"
s_ct_st_fail:   byte "[RUNTIME FAIL]"
s_ct_st_none:   byte "[NO CONTRACT]"
s_ct_ingp:      byte "in_gp    : "
s_ct_outgp:     byte "out_gp   : "
s_ct_clobgp:    byte "clob_gp  : "
s_ct_invec:     byte "in_vec   : "
s_ct_outvec:    byte "out_vec  : "
s_ct_clobvec:   byte "clob_vec : "
s_ct_smax:      byte "stack_max: "
s_ct_snet:      byte "stack_net: "
s_ct_tier:      byte "req_tier : "
s_ct_loc:       byte "Source   : "
s_ct_na:        byte "<unspecified>"

end

region text, align=16

// wid_fmt_u64(rdi=buf, rsi=val) -> rax=len (1..20)
wid_fmt_u64:
    sub rsp, 24
    mov rax, rsi
    xor ecx, ecx
    mov r8d, 10
.wu_div:
    xor edx, edx
    div r8
    add dl, '0'
    mov byte [rsp + rcx], dl
    inc ecx
    test rax, rax
    jnz .wu_div
    xor r9d, r9d
.wu_rev:
    test ecx, ecx
    jz .wu_done
    dec ecx
    mov al, byte [rsp + rcx]
    mov byte [rdi + r9], al
    inc r9d
    jmp .wu_rev
.wu_done:
    mov rax, r9
    add rsp, 24
    ret

// wid_fmt_hex64(rdi=buf, rsi=val) -> rax=18
wid_fmt_hex64:
    mov byte [rdi + 0], '0'
    mov byte [rdi + 1], 'x'
    lea r8, [rel wid_hex_chars]
    mov ecx, 16
.wh64_lp:
    dec ecx
    mov rax, rsi
    and eax, 0xF
    mov dl, byte [r8 + rax]
    mov byte [rdi + 2 + rcx], dl
    shr rsi, 4
    test ecx, ecx
    jnz .wh64_lp
    mov eax, 18
    ret

// wid_fmt_hex8(rdi=buf, rsi=val)
wid_fmt_hex8:
    lea rcx, [rel wid_hex_chars]
    mov eax, esi
    shr eax, 4
    and eax, 0xF
    mov al, byte [rcx + rax]
    mov byte [rdi + 0], al
    mov eax, esi
    and eax, 0xF
    mov al, byte [rcx + rax]
    mov byte [rdi + 1], al
    ret

// wid_draw_box(rdi=TermGrid*, rsi=Rect*, rdx=title_ptr, rcx=title_len, r8=active)
wid_draw_box:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    // [rsp+0]=grid, [rsp+8]=rect, [rsp+16]=title_ptr, [rsp+24]=title_len, [rsp+32]=active, [rsp+40]=bcol
    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx
    mov qword [rsp + 32], r8

    mov r12d, dword [rsi + Rect.x]
    mov r13d, dword [rsi + Rect.y]
    mov r14d, dword [rsi + Rect.w]
    mov r15d, dword [rsi + Rect.h]
    cmp r14d, 2
    jb .wdb_done
    cmp r15d, 2
    jb .wdb_done

    mov eax, term.COL_BORDER
    test r8d, r8d
    jz .wdb_col_ok
    mov eax, term.COL_BORDER_ACT
.wdb_col_ok:
    mov dword [rsp + 40], eax

    // Fill interior with COL_BG
    mov rsi, r13
    shl rsi, 32
    or rsi, r12
    mov rdx, r15
    shl rdx, 32
    or rdx, r14
    mov ecx, ' '
    mov r8d, term.COL_FG
    mov r9d, term.COL_BG
    call term.term_fill_rect

    // Pick single vs double border glyphs
    mov ebx, term.CP_BOX_H
    mov ebp, term.CP_BOX_V
    cmp dword [rsp + 32], 0
    je .wdb_hline
    mov ebx, term.CP_DBL_H
    mov ebp, term.CP_DBL_V

.wdb_hline:
    // Top & bottom horizontal bars
    mov r10d, 1
.wdb_hlp:
    lea eax, [r14d - 1]
    cmp r10d, eax
    jae .wdb_vline
    push r10
    mov rdi, qword [rsp + 8]
    lea esi, [r12d + r10d]
    mov edx, r13d
    mov ecx, ebx
    mov r8d, dword [rsp + 48]
    mov r9d, term.COL_BG
    call term.term_put_cell
    mov r10, qword [rsp + 0]
    mov rdi, qword [rsp + 8]
    lea esi, [r12d + r10d]
    lea edx, [r13d + r15d - 1]
    mov ecx, ebx
    mov r8d, dword [rsp + 48]
    mov r9d, term.COL_BG
    call term.term_put_cell
    pop r10
    inc r10d
    jmp .wdb_hlp

.wdb_vline:
    mov r10d, 1
.wdb_vlp:
    lea eax, [r15d - 1]
    cmp r10d, eax
    jae .wdb_corners
    push r10
    mov rdi, qword [rsp + 8]
    mov esi, r12d
    lea edx, [r13d + r10d]
    mov ecx, ebp
    mov r8d, dword [rsp + 48]
    mov r9d, term.COL_BG
    call term.term_put_cell
    mov r10, qword [rsp + 0]
    mov rdi, qword [rsp + 8]
    lea esi, [r12d + r14d - 1]
    lea edx, [r13d + r10d]
    mov ecx, ebp
    mov r8d, dword [rsp + 48]
    mov r9d, term.COL_BG
    call term.term_put_cell
    pop r10
    inc r10d
    jmp .wdb_vlp

.wdb_corners:
    mov eax, term.CP_BOX_TL
    cmp dword [rsp + 32], 0
    je .wdb_c1
    mov eax, term.CP_DBL_TL
.wdb_c1:
    mov rdi, qword [rsp + 0]
    mov esi, r12d
    mov edx, r13d
    mov ecx, eax
    mov r8d, dword [rsp + 40]
    mov r9d, term.COL_BG
    call term.term_put_cell

    mov eax, term.CP_BOX_TR
    cmp dword [rsp + 32], 0
    je .wdb_c2
    mov eax, term.CP_DBL_TR
.wdb_c2:
    mov rdi, qword [rsp + 0]
    lea esi, [r12d + r14d - 1]
    mov edx, r13d
    mov ecx, eax
    mov r8d, dword [rsp + 40]
    mov r9d, term.COL_BG
    call term.term_put_cell

    mov eax, term.CP_BOX_BL
    cmp dword [rsp + 32], 0
    je .wdb_c3
    mov eax, term.CP_DBL_BL
.wdb_c3:
    mov rdi, qword [rsp + 0]
    mov esi, r12d
    lea edx, [r13d + r15d - 1]
    mov ecx, eax
    mov r8d, dword [rsp + 40]
    mov r9d, term.COL_BG
    call term.term_put_cell

    mov eax, term.CP_BOX_BR
    cmp dword [rsp + 32], 0
    je .wdb_c4
    mov eax, term.CP_DBL_BR
.wdb_c4:
    mov rdi, qword [rsp + 0]
    lea esi, [r12d + r14d - 1]
    lea edx, [r13d + r15d - 1]
    mov ecx, eax
    mov r8d, dword [rsp + 40]
    mov r9d, term.COL_BG
    call term.term_put_cell

    // Title in top border at (x+2, y)
    cmp r14d, 6
    jb .wdb_done
    mov rdi, qword [rsp + 0]
    mov rsi, r13
    shl rsi, 32
    lea eax, [r12d + 2]
    or rsi, rax
    mov rdx, qword [rsp + 16]
    mov rcx, qword [rsp + 24]
    mov r8d, term.COL_FG_TITLE
    cmp dword [rsp + 32], 0
    je .wdb_tcol
    mov r8d, term.COL_FG_ACTIVE
.wdb_tcol:
    lea eax, [r14d - 4]
    shl rax, 48
    mov r9d, term.ATTR_BOLD
    shl r9, 32
    or r9, rax
    or r9, term.COL_BG
    call term.term_put_str

.wdb_done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// ============================================================================
// VIEW 0: Source + Provenance-Linked Disassembly (x86 + A64)
// ============================================================================
// wid_render_source(rdi=grid, rsi=vtable, rdx=model_ctx, rcx=Rect*, r8=ViewRenderCtx*)
wid_render_source:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 400
    // [rsp+0]=grid, [rsp+8]=vtable, [rsp+16]=model_ctx, [rsp+24]=rect, [rsp+32]=vctx
    // [rsp+40]=inner_x, [rsp+44]=inner_y, [rsp+48]=inner_w, [rsp+52]=inner_h
    // [rsp+64..319]=UiSourceRow (256B), [rsp+320..399]=line_buf (80B)
    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx
    mov qword [rsp + 32], r8

    mov rsi, rcx
    lea rdx, [rel s_vt_source]
    mov ecx, S_VT_SOURCE_LEN
    mov r8d, dword [r8 + ViewRenderCtx.active]
    call wid_draw_box

    mov rcx, qword [rsp + 24]
    mov eax, dword [rcx + Rect.w]
    cmp eax, 4
    jb .wrs_done
    sub eax, 2
    mov dword [rsp + 48], eax       // inner_w
    mov eax, dword [rcx + Rect.h]
    cmp eax, 3
    jb .wrs_done
    sub eax, 2
    mov dword [rsp + 52], eax       // inner_h
    mov eax, dword [rcx + Rect.x]
    inc eax
    mov dword [rsp + 40], eax       // inner_x
    mov eax, dword [rcx + Rect.y]
    inc eax
    mov dword [rsp + 44], eax       // inner_y

    xor r12d, r12d                  // visible row = 0..inner_h-1
.wrs_lp:
    cmp r12d, dword [rsp + 52]
    jae .wrs_done

    mov r8, qword [rsp + 32]
    mov rdi, qword [rsp + 16]       // model_ctx
    mov rsi, qword [r8 + ViewRenderCtx.scroll_top]
    add rsi, r12                    // logical row_idx
    mov edx, dword [r8 + ViewRenderCtx.isa_mode]
    lea rcx, [rsp + 64]             // UiSourceRow*
    mov rax, qword [rsp + 8]        // vtable
    call qword [rax + mdl.UiModelVtable.get_source_row] // advise:contract mdl.ui_vfn_get_source_row
    test eax, eax
    jz .wrs_done

    // Determine row colors (highlight if is_cursor or selected)
    mov r13d, term.COL_BG
    mov r14d, term.COL_FG
    xor r15d, r15d                     // attrs
    mov r8, qword [rsp + 32]
    mov rax, qword [r8 + ViewRenderCtx.scroll_top]
    add rax, r12
    cmp rax, qword [r8 + ViewRenderCtx.sel_row]
    jne .wrs_chk_cur
    mov r13d, term.COL_BG_SEL
.wrs_chk_cur:
    cmp dword [rsp + 64 + mdl.UiSourceRow.is_cursor], 0
    je .wrs_draw_bg
    mov r14d, term.COL_FG_WARN
    mov r15d, term.ATTR_BOLD
.wrs_draw_bg:
    // Fill row background if selected
    cmp r13d, term.COL_BG
    je .wrs_fmt_line
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, r12d
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    mov edx, 1
    shl rdx, 32
    mov eax, dword [rsp + 48]
    or rdx, rax
    mov ecx, ' '
    mov r8d, r14d
    mov r9d, r13d
    call term.term_fill_rect

.wrs_fmt_line:
    // Draw PC marker '►' or ' ' at inner_x
    mov ecx, ' '
    cmp dword [rsp + 64 + mdl.UiSourceRow.is_cursor], 0
    je .wrs_put_mk
    mov ecx, term.CP_ARROW_R
.wrs_put_mk:
    mov rdi, qword [rsp + 0]
    mov esi, dword [rsp + 40]
    mov edx, dword [rsp + 44]
    add edx, r12d
    mov r8d, term.COL_FG_WARN
    mov r9d, r13d
    call term.term_put_cell

    // Format address (low 32 or full 64 hex) into [rsp+320]
    lea rdi, [rsp + 320]
    mov rsi, qword [rsp + 64 + mdl.UiSourceRow.addr]
    call wid_fmt_hex64
    // Emit address at x+2 (use last 10 chars "0x00401000" to keep compact)
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, r12d
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    add eax, 2
    or rsi, rax
    lea rdx, [rsp + 320 + 8]        // 10 hex chars
    mov ecx, 10
    mov r8d, term.COL_FG_ACCENT
    mov eax, dword [rsp + 48]
    sub eax, 2
    shl rax, 48
    mov r9, rax
    or r9, r13
    call term.term_put_str

    // Emit disassembly at x+13
    cmp dword [rsp + 48], 15
    jb .wrs_next
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, r12d
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    add eax, 13
    or rsi, rax
    lea rdx, [rsp + 64 + mdl.UiSourceRow.disasm]
    mov ecx, dword [rsp + 64 + mdl.UiSourceRow.disasm_len]
    mov r8d, r14d
    mov eax, dword [rsp + 48]
    sub eax, 13
    cmp eax, 28
    jbe .wrs_dw_ok
    mov eax, 28
.wrs_dw_ok:
    shl rax, 48
    mov r9, r15
    shl r9, 32
    or r9, rax
    or r9, r13
    call term.term_put_str

    // Emit provenance file:line (width-aware left-elided when pane is wide) + source at x+42
    cmp dword [rsp + 48], 44
    jb .wrs_next
    cmp dword [rsp + 64 + mdl.UiSourceRow.has_prov], 0
    je .wrs_next
    lea rdi, [rsp + 320]
    mov byte [rdi + 0], ';'
    mov eax, dword [rsp + 48]
    cmp eax, 66
    jb .wrs_short_prov
    mov ecx, dword [rsp + 64 + mdl.UiSourceRow.file_len]
    test ecx, ecx
    jz .wrs_short_prov
    // Wide pane: elide path:line from the left into up to min(iw - 44, 24) cols
    sub eax, 44
    cmp eax, 24
    jbe .wrs_pbud_ok
    mov eax, 24
.wrs_pbud_ok:
    lea rdi, [rsp + 321]
    mov esi, 48
    lea rdx, [rsp + 64 + mdl.UiSourceRow.file_name]
    mov r8d, dword [rsp + 64 + mdl.UiSourceRow.file_line]
    mov r9, rax
    call pe.ui_elide_path_line
    add eax, 1
    jmp .wrs_prov_sp
.wrs_short_prov:
    mov byte [rdi + 1], 'L'
    lea rdi, [rsp + 322]
    mov esi, dword [rsp + 64 + mdl.UiSourceRow.file_line]
    call wid_fmt_u64
    add eax, 2
.wrs_prov_sp:
    mov byte [rsp + 320 + rax], ' '
    inc eax
    // Append source text snippet
    mov ecx, dword [rsp + 64 + mdl.UiSourceRow.src_len]
    xor edx, edx
.wrs_src_cp:
    cmp edx, ecx
    jae .wrs_src_emit
    cmp eax, 78
    jae .wrs_src_emit
    mov bl, byte [rsp + 64 + mdl.UiSourceRow.src_text + rdx]
    mov byte [rsp + 320 + rax], bl
    inc eax
    inc edx
    jmp .wrs_src_cp
.wrs_src_emit:
    mov ecx, eax
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, r12d
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    add eax, 42
    or rsi, rax
    lea rdx, [rsp + 320]
    mov r8d, term.COL_FG_OK
    mov eax, dword [rsp + 48]
    sub eax, 42
    shl rax, 48
    mov r9, rax
    or r9, r13
    call term.term_put_str

.wrs_next:
    inc r12d
    jmp .wrs_lp

.wrs_done:
    add rsp, 400
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// ============================================================================
// VIEW 1: Registers (change highlighting + SIMD lane formats + unknown badge)
// ============================================================================
wid_render_regs:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 208
    // [rsp+0]=grid, [rsp+8]=vtable, [rsp+16]=model_ctx, [rsp+24]=rect, [rsp+32]=vctx
    // [rsp+40]=ix, [rsp+44]=iy, [rsp+48]=iw, [rsp+52]=ih, [rsp+64..191]=UiRegRow(128B)
    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx
    mov qword [rsp + 32], r8

    mov rsi, rcx
    lea rdx, [rel s_vt_regs]
    mov ecx, S_VT_REGS_LEN
    mov r8d, dword [r8 + ViewRenderCtx.active]
    call wid_draw_box

    mov rcx, qword [rsp + 24]
    mov eax, dword [rcx + Rect.w]
    cmp eax, 6
    jb .wrr_done
    sub eax, 2
    mov dword [rsp + 48], eax
    mov eax, dword [rcx + Rect.h]
    cmp eax, 4
    jb .wrr_done
    sub eax, 2
    mov dword [rsp + 52], eax
    mov eax, dword [rcx + Rect.x]
    inc eax
    mov dword [rsp + 40], eax
    mov eax, dword [rcx + Rect.y]
    inc eax
    mov dword [rsp + 44], eax

    // Format badge in top-right of border
    mov r8, qword [rsp + 32]
    mov eax, dword [r8 + ViewRenderCtx.reg_fmt]
    and eax, 3
    lea rdx, [rel s_rf_hex]
    imul rax, 7
    add rdx, rax
    cmp dword [rsp + 48], 16
    jb .wrr_rows
    mov rdi, qword [rsp + 0]
    mov eax, dword [rcx + Rect.y]
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rcx + Rect.x]
    add eax, dword [rcx + Rect.w]
    sub eax, 9
    or rsi, rax
    mov ecx, 7
    mov r8d, term.COL_FG_ACCENT
    mov r9d, 7
    shl r9, 48
    or r9, term.COL_BG
    call term.term_put_str

.wrr_rows:
    xor r12d, r12d
.wrr_lp:
    cmp r12d, dword [rsp + 52]
    jae .wrr_done

    mov r8, qword [rsp + 32]
    mov rdi, qword [rsp + 16]
    mov rsi, qword [r8 + ViewRenderCtx.scroll_top]
    add rsi, r12
    mov edx, dword [r8 + ViewRenderCtx.reg_fmt]
    lea rcx, [rsp + 64]
    mov rax, qword [rsp + 8]
    call qword [rax + mdl.UiModelVtable.get_reg_row] // advise:contract mdl.ui_vfn_get_reg_row
    test eax, eax
    jz .wrr_done

    // Choose value color: unknown -> DIM, changed -> WARN+BOLD, normal -> FG
    mov r14d, term.COL_FG
    xor r15d, r15d
    cmp dword [rsp + 64 + mdl.UiRegRow.known], 0
    jne .wrr_chk_chg
    mov r14d, term.COL_FG_DIM
    mov r15d, term.ATTR_DIM
    jmp .wrr_draw
.wrr_chk_chg:
    cmp dword [rsp + 64 + mdl.UiRegRow.changed], 0
    je .wrr_draw
    mov r14d, term.COL_FG_WARN
    mov r15d, term.ATTR_BOLD

.wrr_draw:
    // Change marker '*' or ' '
    mov ecx, ' '
    cmp dword [rsp + 64 + mdl.UiRegRow.changed], 0
    je .wrr_mk
    mov ecx, '*'
.wrr_mk:
    mov rdi, qword [rsp + 0]
    mov esi, dword [rsp + 40]
    mov edx, dword [rsp + 44]
    add edx, r12d
    mov r8d, term.COL_FG_WARN
    mov r9d, term.COL_BG
    call term.term_put_cell

    // Register name at ix+1
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, r12d
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    inc eax
    or rsi, rax
    lea rdx, [rsp + 64 + mdl.UiRegRow.name]
    mov ecx, dword [rsp + 64 + mdl.UiRegRow.name_len]
    mov r8d, term.COL_FG_ACCENT
    mov r9d, 7
    shl r9, 48
    or r9, term.COL_BG
    call term.term_put_str

    // Register value at ix+9
    cmp dword [rsp + 48], 10
    jb .wrr_next
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, r12d
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    add eax, 9
    or rsi, rax
    lea rdx, [rsp + 64 + mdl.UiRegRow.val_text]
    mov ecx, dword [rsp + 64 + mdl.UiRegRow.val_len]
    mov r8d, r14d
    mov eax, dword [rsp + 48]
    sub eax, 9
    shl rax, 48
    mov r9, r15
    shl r9, 32
    or r9, rax
    or r9, term.COL_BG
    call term.term_put_str

.wrr_next:
    inc r12d
    jmp .wrr_lp

.wrr_done:
    add rsp, 208
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ============================================================================
// VIEW 2: Memory (hex/ASCII/u32/u64 + address spaces + distinct unknown bytes)
// ============================================================================
wid_render_mem:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 224
    // [rsp+0]=grid, [rsp+8]=vtable, [rsp+16]=model_ctx, [rsp+24]=rect, [rsp+32]=vctx
    // [rsp+40]=ix, [rsp+44]=iy, [rsp+48]=iw, [rsp+52]=ih
    // [rsp+64..111]=UiMemRow(48B), [rsp+128..223]=tmp_buf(96B)
    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx
    mov qword [rsp + 32], r8

    mov rsi, rcx
    lea rdx, [rel s_vt_mem]
    mov ecx, S_VT_MEM_LEN
    mov r8d, dword [r8 + ViewRenderCtx.active]
    call wid_draw_box

    mov rcx, qword [rsp + 24]
    mov eax, dword [rcx + Rect.w]
    cmp eax, 16
    jb .wrm_done
    sub eax, 2
    mov dword [rsp + 48], eax
    mov eax, dword [rcx + Rect.h]
    cmp eax, 4
    jb .wrm_done
    sub eax, 2
    mov dword [rsp + 52], eax
    mov eax, dword [rcx + Rect.x]
    inc eax
    mov dword [rsp + 40], eax
    mov eax, dword [rcx + Rect.y]
    inc eax
    mov dword [rsp + 44], eax

    // Row 0: Space & format banner
    mov r8, qword [rsp + 32]
    mov eax, dword [r8 + ViewRenderCtx.addr_space]
    and eax, 7
    lea rdx, [rel wid_space_names]
    lea rdx, [rdx + rax*8]
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    mov ecx, 8
    mov r8d, term.COL_FG_ACCENT
    mov r9d, 8
    shl r9, 48
    mov eax, term.ATTR_BOLD
    shl rax, 32
    or r9, rax
    or r9, term.COL_BG
    call term.term_put_str

    mov r8, qword [rsp + 32]
    mov eax, dword [r8 + ViewRenderCtx.mem_fmt]
    cmp eax, 2
    jbe .wrm_fm_ok
    xor eax, eax
.wrm_fm_ok:
    imul rax, 10
    lea rdx, [rel s_mf_hex]
    add rdx, rax
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    add eax, 9
    or rsi, rax
    mov ecx, 10
    mov r8d, term.COL_FG_DIM
    mov r9d, 10
    shl r9, 48
    or r9, term.COL_BG
    call term.term_put_str

    // Data rows: 1..inner_h-1
    mov r12d, 1
.wrm_lp:
    cmp r12d, dword [rsp + 52]
    jae .wrm_done

    mov r8, qword [rsp + 32]
    mov rdi, qword [rsp + 16]
    mov rsi, qword [r8 + ViewRenderCtx.scroll_top]
    lea rsi, [rsi + r12 - 1]
    mov edx, dword [r8 + ViewRenderCtx.addr_space]
    mov rcx, qword [r8 + ViewRenderCtx.mem_base]
    lea r8, [rsp + 64]
    mov rax, qword [rsp + 8]
    call qword [rax + mdl.UiModelVtable.get_mem_row] // advise:contract mdl.ui_vfn_get_mem_row
    test eax, eax
    jz .wrm_done

    // Format address
    lea rdi, [rsp + 128]
    mov rsi, qword [rsp + 64 + mdl.UiMemRow.addr]
    call wid_fmt_hex64
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, r12d
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rsp + 128 + 8]
    mov ecx, 10
    mov r8d, term.COL_FG_ACCENT
    mov r9d, 10
    shl r9, 48
    or r9, term.COL_BG
    call term.term_put_str

    // Render 16 bytes with explicit unknown ('??' in COL_FG_MAG + ATTR_DIM)
    movzx r14d, word [rsp + 64 + mdl.UiMemRow.known_mask]
    xor r13d, r13d                  // byte idx 0..15
.wrm_blp:
    cmp r13d, 16
    jae .wrm_ascii
    mov ebp, r13d
    imul ebp, 3
    add ebp, 11                     // col offset (callee-saved across wid_fmt_hex8)
    lea ecx, [ebp + 2]
    cmp ecx, dword [rsp + 48]
    ja .wrm_next_row

    bt r14d, r13d
    jnc .wrm_b_unk
    lea rdi, [rsp + 128]
    movzx esi, byte [rsp + 64 + mdl.UiMemRow.data + r13]
    call wid_fmt_hex8
    mov r8d, term.COL_FG
    xor r15d, r15d
    jmp .wrm_b_put
.wrm_b_unk:
    mov byte [rsp + 128], '?'
    mov byte [rsp + 129], '?'
    mov r8d, term.COL_FG_MAG
    mov r15d, term.ATTR_DIM
.wrm_b_put:
    mov rdi, qword [rsp + 0]
    mov ecx, dword [rsp + 44]
    add ecx, r12d
    mov rsi, rcx
    shl rsi, 32
    mov ecx, dword [rsp + 40]
    add ecx, ebp
    or rsi, rcx
    lea rdx, [rsp + 128]
    mov ecx, 2
    mov r9d, 2
    shl r9, 48
    mov rax, r15
    shl rax, 32
    or r9, rax
    or r9, term.COL_BG
    call term.term_put_str
    inc r13d
    jmp .wrm_blp

.wrm_ascii:
    // ASCII sidebar at col +60 if width allows
    cmp dword [rsp + 48], 76
    jb .wrm_next_row
    xor r13d, r13d
.wrm_alp:
    cmp r13d, 16
    jae .wrm_next_row
    bt r14d, r13d
    jnc .wrm_a_unk
    movzx ecx, byte [rsp + 64 + mdl.UiMemRow.data + r13]
    cmp cl, 0x20
    jb .wrm_a_dot
    cmp cl, 0x7E
    ja .wrm_a_dot
    mov r8d, term.COL_FG_OK
    jmp .wrm_a_put
.wrm_a_dot:
    mov ecx, '.'
    mov r8d, term.COL_FG_DIM
    jmp .wrm_a_put
.wrm_a_unk:
    mov ecx, '?'
    mov r8d, term.COL_FG_MAG
.wrm_a_put:
    mov rdi, qword [rsp + 0]
    mov esi, dword [rsp + 40]
    add esi, 60
    add esi, r13d
    mov edx, dword [rsp + 44]
    add edx, r12d
    mov r9d, term.COL_BG
    call term.term_put_cell
    inc r13d
    jmp .wrm_alp

.wrm_next_row:
    inc r12d
    jmp .wrm_lp

.wrm_done:
    add rsp, 224
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// ============================================================================
// VIEW 3: Packet Inspector (KHD/PM4 symbolic/bitfield/raw/proto + nested IB)
// ============================================================================
wid_render_packets:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 240
    // [rsp+0]=grid, [rsp+8]=vtable, [rsp+16]=model_ctx, [rsp+24]=rect, [rsp+32]=vctx
    // [rsp+40]=ix, [rsp+44]=iy, [rsp+48]=iw, [rsp+52]=ih, [rsp+64..223]=UiPktRow(160B)
    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx
    mov qword [rsp + 32], r8

    mov rsi, rcx
    lea rdx, [rel s_vt_pkts]
    mov ecx, S_VT_PKTS_LEN
    mov r8d, dword [r8 + ViewRenderCtx.active]
    call wid_draw_box

    mov rcx, qword [rsp + 24]
    mov eax, dword [rcx + Rect.w]
    cmp eax, 8
    jb .wrp_done
    sub eax, 2
    mov dword [rsp + 48], eax
    mov eax, dword [rcx + Rect.h]
    cmp eax, 4
    jb .wrp_done
    sub eax, 2
    mov dword [rsp + 52], eax
    mov eax, dword [rcx + Rect.x]
    inc eax
    mov dword [rsp + 40], eax
    mov eax, dword [rcx + Rect.y]
    inc eax
    mov dword [rsp + 44], eax

    // Header toggle bar at row 0
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rel s_pkt_bar]
    mov ecx, S_PKT_BAR_LEN
    mov r8d, term.COL_FG_DIM
    mov eax, dword [rsp + 48]
    shl rax, 48
    mov r9, rax
    or r9, term.COL_BG
    call term.term_put_str

    mov r12d, 1
.wrp_lp:
    cmp r12d, dword [rsp + 52]
    jae .wrp_done

    mov r8, qword [rsp + 32]
    mov rdi, qword [rsp + 16]
    mov rsi, qword [r8 + ViewRenderCtx.scroll_top]
    lea rsi, [rsi + r12 - 1]
    mov edx, dword [r8 + ViewRenderCtx.pkt_view_mask]
    lea rcx, [rsp + 64]
    mov rax, qword [rsp + 8]
    call qword [rax + mdl.UiModelVtable.get_pkt_row] // advise:contract mdl.ui_vfn_get_pkt_row
    test eax, eax
    jz .wrp_eof_chk

    mov r13d, term.COL_FG
    test dword [rsp + 64 + mdl.UiPktRow.flags], mdl.PKT_F_IB
    jz .wrp_col_ok
    mov r13d, term.COL_FG_ACCENT
.wrp_col_ok:
    mov r14d, term.COL_BG
    mov r8, qword [rsp + 32]
    mov rax, qword [r8 + ViewRenderCtx.scroll_top]
    lea rax, [rax + r12 - 1]
    cmp rax, qword [r8 + ViewRenderCtx.sel_row]
    jne .wrp_put
    mov r14d, term.COL_BG_SEL
.wrp_put:
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, r12d
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rsp + 64 + mdl.UiPktRow.text]
    mov ecx, dword [rsp + 64 + mdl.UiPktRow.text_len]
    mov r8d, r13d
    mov eax, dword [rsp + 48]
    shl rax, 48
    mov r9, rax
    or r9, r14
    call term.term_put_str

    inc r12d
    jmp .wrp_lp

.wrp_eof_chk:
    cmp r12d, 1
    jne .wrp_done
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    inc eax
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rel s_pkt_none]
    mov ecx, S_PKT_NONE_LEN
    mov r8d, term.COL_FG_DIM
    mov eax, dword [rsp + 48]
    shl rax, 48
    mov r9, rax
    or r9, term.COL_BG
    call term.term_put_str

.wrp_done:
    add rsp, 240
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ============================================================================
// VIEW 4: Timeline (KTR LOD query per pixel column across tracks + cursor)
// ============================================================================
wid_render_timeline:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 160
    // [rsp+0]=grid, [rsp+8]=vtable, [rsp+16]=model_ctx, [rsp+24]=rect, [rsp+32]=vctx
    // [rsp+40]=ix, [rsp+44]=iy, [rsp+48]=iw, [rsp+52]=ih
    // [rsp+56]=plot_w, [rsp+60]=cur_col, [rsp+64]=max_cnt, [rsp+72..143]=tmp_buf
    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx
    mov qword [rsp + 32], r8

    mov rsi, rcx
    lea rdx, [rel s_vt_tl]
    mov ecx, S_VT_TL_LEN
    mov r8d, dword [r8 + ViewRenderCtx.active]
    call wid_draw_box

    mov rcx, qword [rsp + 24]
    mov eax, dword [rcx + Rect.w]
    cmp eax, 16
    jb .wrt_done
    sub eax, 2
    mov dword [rsp + 48], eax
    mov eax, dword [rcx + Rect.h]
    cmp eax, 4
    jb .wrt_done
    sub eax, 2
    mov dword [rsp + 52], eax
    mov eax, dword [rcx + Rect.x]
    inc eax
    mov dword [rsp + 40], eax
    mov eax, dword [rcx + Rect.y]
    inc eax
    mov dword [rsp + 44], eax

    mov eax, dword [rsp + 48]
    sub eax, 10                     // 10-col track label prefix
    cmp eax, WIDGET_MAX_LOD_COLS
    jbe .wrt_pw_ok
    mov eax, WIDGET_MAX_LOD_COLS
.wrt_pw_ok:
    mov dword [rsp + 56], eax       // plot_w

    // Execute O(log B + plot_w) LOD query!
    mov r8, qword [rsp + 32]
    mov rdi, qword [rsp + 16]
    mov rsi, qword [r8 + ViewRenderCtx.tl_t0]
    mov rdx, qword [r8 + ViewRenderCtx.tl_t1]
    mov ecx, eax
    mov r8, qword [r8 + ViewRenderCtx.lod_buf]
    mov rax, qword [rsp + 8]
    call qword [rax + mdl.UiModelVtable.query_timeline] // advise:contract mdl.ui_vfn_query_timeline
    test rax, rax
    js .wrt_done

    // Compute cursor column inside [0, plot_w)
    mov r8, qword [rsp + 32]
    mov r9, qword [r8 + ViewRenderCtx.cursor]
    mov rax, qword [r9 + mdl.UiCursor.cursor_time]
    mov r10, qword [r8 + ViewRenderCtx.tl_t0]
    mov r11, qword [r8 + ViewRenderCtx.tl_t1]
    mov dword [rsp + 60], -1
    cmp rax, r10
    jb .wrt_ruler
    cmp rax, r11
    jae .wrt_ruler
    sub rax, r10
    sub r11, r10
    test r11, r11
    jz .wrt_ruler
    mov ecx, dword [rsp + 56]
    mul rcx
    div r11
    mov dword [rsp + 60], eax       // cur_col

.wrt_ruler:
    // Draw time ruler on row 0: "t=<t0> .. cur=<ct> .. <t1>"
    mov byte [rsp + 72 + 0], 't'
    mov byte [rsp + 72 + 1], '='
    lea rdi, [rsp + 74]
    mov r8, qword [rsp + 32]
    mov rsi, qword [r8 + ViewRenderCtx.tl_t0]
    call wid_fmt_u64
    lea r12, [rax + 2]
    mov byte [rsp + 72 + r12], ' '
    mov byte [rsp + 72 + r12 + 1], '@'
    add r12, 2
    lea rdi, [rsp + 72 + r12]
    mov r8, qword [rsp + 32]
    mov r9, qword [r8 + ViewRenderCtx.cursor]
    mov rsi, qword [r9 + mdl.UiCursor.cursor_time]
    call wid_fmt_u64
    add r12, rax
    mov byte [rsp + 72 + r12], ' '
    mov byte [rsp + 72 + r12 + 1], '-'
    add r12, 2
    lea rdi, [rsp + 72 + r12]
    mov r8, qword [rsp + 32]
    mov rsi, qword [r8 + ViewRenderCtx.tl_t1]
    call wid_fmt_u64
    add r12, rax

    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rsp + 72]
    mov rcx, r12
    mov r8d, term.COL_FG_DIM
    mov eax, dword [rsp + 48]
    shl rax, 48
    mov r9, rax
    or r9, term.COL_BG
    call term.term_put_str

    // Find max total_count across plot_w buckets for scaling
    mov r8, qword [rsp + 32]
    mov r14, qword [r8 + ViewRenderCtx.lod_buf]
    mov r15d, dword [rsp + 56]
    mov ebx, 1                      // max >= 1
    xor ecx, ecx
.wrt_max_lp:
    cmp ecx, r15d
    jae .wrt_tracks
    imul rax, rcx, fmt.KidxLodBucket.SIZE
    mov rdx, qword [r14 + rax + fmt.KidxLodBucket.total_count]
    cmp rdx, rbx
    jbe .wrt_max_n
    mov rbx, rdx
.wrt_max_n:
    inc ecx
    jmp .wrt_max_lp

.wrt_tracks:
    mov qword [rsp + 64], rbx       // max_cnt
    // Render tracks 0..6 (limited by inner_h - 1)
    xor r12d, r12d                  // track idx 0..6
.wrt_tlp:
    cmp r12d, 7
    jae .wrt_done
    lea eax, [r12d + 1]
    cmp eax, dword [rsp + 52]
    jae .wrt_done

    // Track label at (ix, iy + 1 + track)
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, r12d
    inc eax
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rel wid_tl_tracks]
    lea rdx, [rdx + r12*8]
    mov ecx, 8
    mov r8d, term.COL_FG_ACCENT
    mov r9d, 8
    shl r9, 48
    or r9, term.COL_BG
    call term.term_put_str

    // Plot columns x = 0..plot_w-1
    xor r13d, r13d
.wrt_xlp:
    cmp r13d, dword [rsp + 56]
    jae .wrt_tnext
    imul rax, r13, fmt.KidxLodBucket.SIZE
    lea rbp, [r14 + rax]            // KidxLodBucket*
    // Extract track value
    test r12d, r12d
    jz .wrt_v_all
    cmp r12d, 6
    je .wrt_v_loss
    // kind_counts[track - 1]
    lea ecx, [r12d - 1]
    mov eax, dword [rbp + fmt.KidxLodBucket.kind_counts + rcx*4]
    jmp .wrt_scale
.wrt_v_all:
    mov rax, qword [rbp + fmt.KidxLodBucket.total_count]
    jmp .wrt_scale
.wrt_v_loss:
    mov eax, dword [rbp + fmt.KidxLodBucket.loss_count]

.wrt_scale:
    // Map [0..max_cnt] -> glyph: ' ' if 0, else 0x2581 + (val * 7 / max_cnt)
    mov ecx, ' '
    mov r8d, term.COL_FG_OK
    cmp r12d, 6
    jne .wrt_sc_c
    mov r8d, term.COL_FG_ERR
.wrt_sc_c:
    test rax, rax
    jz .wrt_chk_cur
    shl rax, 3                      // * 8
    xor edx, edx
    mov rcx, qword [rsp + 64]
    div rcx
    cmp rax, 7
    jbe .wrt_sc_g
    mov eax, 7
.wrt_sc_g:
    add eax, term.CP_BLK_1
    mov ecx, eax

.wrt_chk_cur:
    mov r9d, term.COL_BG
    cmp r13d, dword [rsp + 60]
    jne .wrt_put
    // Highlight cursor crosshair column
    mov r9d, term.COL_BG_SEL
    mov r8d, term.COL_FG_WARN
    cmp ecx, ' '
    jne .wrt_put
    mov ecx, term.CP_BOX_V
.wrt_put:
    mov rdi, qword [rsp + 0]
    mov esi, dword [rsp + 40]
    add esi, 9
    add esi, r13d
    mov edx, dword [rsp + 44]
    add edx, r12d
    inc edx
    call term.term_put_cell
    inc r13d
    jmp .wrt_xlp

.wrt_tnext:
    inc r12d
    jmp .wrt_tlp

.wrt_done:
    add rsp, 160
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// ============================================================================
// VIEW 5: Event List (virtual scroll over billions of events via seek/cache)
// ============================================================================
wid_render_events:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 224
    // [rsp+0]=grid, [rsp+8]=vtable, [rsp+16]=model_ctx, [rsp+24]=rect, [rsp+32]=vctx
    // [rsp+40]=ix, [rsp+44]=iy, [rsp+48]=iw, [rsp+52]=ih
    // [rsp+64..127]=KtrEvent(64B), [rsp+128..223]=line_buf(96B)
    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx
    mov qword [rsp + 32], r8

    mov rsi, rcx
    lea rdx, [rel s_vt_events]
    mov ecx, S_VT_EVENTS_LEN
    mov r8d, dword [r8 + ViewRenderCtx.active]
    call wid_draw_box

    mov rcx, qword [rsp + 24]
    mov eax, dword [rcx + Rect.w]
    cmp eax, 16
    jb .wre_done
    sub eax, 2
    mov dword [rsp + 48], eax
    mov eax, dword [rcx + Rect.h]
    cmp eax, 4
    jb .wre_done
    sub eax, 2
    mov dword [rsp + 52], eax
    mov eax, dword [rcx + Rect.x]
    inc eax
    mov dword [rsp + 40], eax
    mov eax, dword [rcx + Rect.y]
    inc eax
    mov dword [rsp + 44], eax

    // Header row at y=0
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rel s_ev_hdr]
    mov ecx, S_EV_HDR_LEN
    mov r8d, term.COL_FG_DIM
    mov eax, dword [rsp + 48]
    shl rax, 48
    mov r9, rax
    or r9, term.COL_BG
    call term.term_put_str

    mov r12d, 1
.wre_lp:
    cmp r12d, dword [rsp + 52]
    jae .wre_done

    mov r8, qword [rsp + 32]
    mov rdi, qword [rsp + 16]
    mov rsi, qword [r8 + ViewRenderCtx.scroll_top]
    lea rsi, [rsi + r12 - 1]
    lea rdx, [rsp + 64]
    mov rax, qword [rsp + 8]
    call qword [rax + mdl.UiModelVtable.get_event_row] // advise:contract mdl.ui_vfn_get_event_row
    test eax, eax
    jz .wre_done

    // Format compact row into [rsp+128..223] (blank-filled 88 chars)
    lea r14, [rsp + 128]
    xor ecx, ecx
.wre_clr:
    cmp ecx, 88
    jae .wre_fmt
    mov byte [r14 + rcx], ' '
    inc ecx
    jmp .wre_clr
.wre_fmt:
    // Col 0: seq
    mov rdi, r14
    mov rsi, qword [rsp + 64 + ev.KtrEvent.source_seq]
    call wid_fmt_u64
    // Col 9: tick
    lea rdi, [r14 + 9]
    mov rsi, qword [rsp + 64 + ev.KtrEvent.local_tick]
    call wid_fmt_u64
    // Col 20: kind (4 chars)
    movzx eax, word [rsp + 64 + ev.KtrEvent.kind]
    cmp eax, ev.EVT_KIND_MAX
    jb .wre_k_ok
    xor eax, eax
.wre_k_ok:
    lea r8, [rel wid_ev_kinds]
    mov ecx, dword [r8 + rax*4]
    mov dword [r14 + 20], ecx
    // Col 25: actor
    lea rdi, [r14 + 25]
    mov esi, dword [rsp + 64 + ev.KtrEvent.actor_id]
    call wid_fmt_u64
    // Col 29: pc (hex)
    lea rdi, [r14 + 29]
    mov rsi, qword [rsp + 64 + ev.KtrEvent.pc]
    call wid_fmt_hex64
    // Col 48: addr (hex)
    lea rdi, [r14 + 48]
    mov rsi, qword [rsp + 64 + ev.KtrEvent.addr]
    call wid_fmt_hex64
    // Col 67: value (hex)
    lea rdi, [r14 + 67]
    mov rsi, qword [rsp + 64 + ev.KtrEvent.value]
    call wid_fmt_hex64

    // Selected row highlight
    mov r13d, term.COL_BG
    mov r15d, term.COL_FG
    mov r8, qword [rsp + 32]
    mov rax, qword [r8 + ViewRenderCtx.scroll_top]
    lea rax, [rax + r12 - 1]
    cmp rax, qword [r8 + ViewRenderCtx.sel_row]
    jne .wre_put
    mov r13d, term.COL_BG_SEL
    mov r15d, term.COL_FG_ACTIVE
.wre_put:
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, r12d
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    mov rdx, r14
    mov ecx, 85
    mov r8d, r15d
    mov eax, dword [rsp + 48]
    shl rax, 48
    mov r9, rax
    or r9, r13
    call term.term_put_str

    inc r12d
    jmp .wre_lp

.wre_done:
    add rsp, 224
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ============================================================================
// VIEW 6: Counters (sparklines from LOD buckets + min/max/cur)
// ============================================================================
wid_render_counters:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 160
    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx
    mov qword [rsp + 32], r8

    mov rsi, rcx
    lea rdx, [rel s_vt_counters]
    mov ecx, S_VT_COUNTERS_LEN
    mov r8d, dword [r8 + ViewRenderCtx.active]
    call wid_draw_box

    mov rcx, qword [rsp + 24]
    mov eax, dword [rcx + Rect.w]
    cmp eax, 24
    jb .wrc_done
    sub eax, 2
    mov dword [rsp + 48], eax
    mov eax, dword [rcx + Rect.h]
    cmp eax, 4
    jb .wrc_done
    sub eax, 2
    mov dword [rsp + 52], eax
    mov eax, dword [rcx + Rect.x]
    inc eax
    mov dword [rsp + 40], eax
    mov eax, dword [rcx + Rect.y]
    inc eax
    mov dword [rsp + 44], eax

    mov eax, dword [rsp + 48]
    sub eax, 20                     // 9 label + 11 max value
    cmp eax, WIDGET_MAX_LOD_COLS
    jbe .wrc_pw_ok
    mov eax, WIDGET_MAX_LOD_COLS
.wrc_pw_ok:
    mov dword [rsp + 56], eax       // plot_w

    mov r8, qword [rsp + 32]
    mov rdi, qword [rsp + 16]
    mov rsi, qword [r8 + ViewRenderCtx.tl_t0]
    mov rdx, qword [r8 + ViewRenderCtx.tl_t1]
    mov ecx, eax
    mov r8, qword [r8 + ViewRenderCtx.lod_buf]
    mov rax, qword [rsp + 8]
    call qword [rax + mdl.UiModelVtable.query_timeline] // advise:contract mdl.ui_vfn_query_timeline
    test rax, rax
    js .wrc_done

    mov r8, qword [rsp + 32]
    mov r14, qword [r8 + ViewRenderCtx.lod_buf]

    // Render 6 counter sparklines
    xor r12d, r12d
.wrc_lp:
    cmp r12d, 6
    jae .wrc_done
    cmp r12d, dword [rsp + 52]
    jae .wrc_done

    // Label
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, r12d
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rel wid_tl_tracks]
    lea rdx, [rdx + r12*8]
    mov ecx, 8
    mov r8d, term.COL_FG_ACCENT
    mov r9d, 8
    shl r9, 48
    or r9, term.COL_BG
    call term.term_put_str

    // Compute per-track max across plot_w
    mov ebx, 1
    xor r13d, r13d
.wrc_mx:
    cmp r13d, dword [rsp + 56]
    jae .wrc_draw_spark
    imul rax, r13, fmt.KidxLodBucket.SIZE
    lea rbp, [r14 + rax]
    test r12d, r12d
    jz .wrc_m_all
    lea ecx, [r12d - 1]
    mov eax, dword [rbp + fmt.KidxLodBucket.kind_counts + rcx*4]
    jmp .wrc_m_cmp
.wrc_m_all:
    mov rax, qword [rbp + fmt.KidxLodBucket.total_count]
.wrc_m_cmp:
    cmp rax, rbx
    jbe .wrc_m_n
    mov rbx, rax
.wrc_m_n:
    inc r13d
    jmp .wrc_mx

.wrc_draw_spark:
    mov qword [rsp + 64], rbx
    xor r13d, r13d
.wrc_slp:
    cmp r13d, dword [rsp + 56]
    jae .wrc_val
    imul rax, r13, fmt.KidxLodBucket.SIZE
    lea rbp, [r14 + rax]
    test r12d, r12d
    jz .wrc_s_all
    lea ecx, [r12d - 1]
    mov eax, dword [rbp + fmt.KidxLodBucket.kind_counts + rcx*4]
    jmp .wrc_s_g
.wrc_s_all:
    mov rax, qword [rbp + fmt.KidxLodBucket.total_count]
.wrc_s_g:
    shl rax, 3
    xor edx, edx
    mov rcx, qword [rsp + 64]
    div rcx
    cmp rax, 7
    jbe .wrc_s_ok
    mov eax, 7
.wrc_s_ok:
    add eax, term.CP_BLK_1
    mov ecx, eax
    mov rdi, qword [rsp + 0]
    mov esi, dword [rsp + 40]
    add esi, 9
    add esi, r13d
    mov edx, dword [rsp + 44]
    add edx, r12d
    mov r8d, term.COL_FG_OK
    mov r9d, term.COL_BG
    call term.term_put_cell
    inc r13d
    jmp .wrc_slp

.wrc_val:
    // Print peak value on right
    lea rdi, [rsp + 72]
    mov rsi, qword [rsp + 64]
    call wid_fmt_u64
    mov ecx, eax
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, r12d
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    add eax, 10
    add eax, dword [rsp + 56]
    or rsi, rax
    lea rdx, [rsp + 72]
    mov r8d, term.COL_FG_WARN
    mov r9d, 10
    shl r9, 48
    or r9, term.COL_BG
    call term.term_put_str

    inc r12d
    jmp .wrc_lp

.wrc_done:
    add rsp, 160
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// ============================================================================
// VIEW 7: Contract Panel (.defogger contract of current function + check status)
// ============================================================================
wid_render_contract:
    push rbx
    push r12
    push r13
    sub rsp, 320
    // [rsp+0]=grid, [rsp+8]=vtable, [rsp+16]=model_ctx, [rsp+24]=rect, [rsp+32]=vctx
    // [rsp+40]=ix, [rsp+44]=iy, [rsp+48]=iw, [rsp+52]=ih
    // [rsp+64..271]=UiContractInfo(208B), [rsp+272..319]=tmp_buf(48B)
    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx
    mov qword [rsp + 32], r8

    mov rsi, rcx
    lea rdx, [rel s_vt_contract]
    mov ecx, S_VT_CONTRACT_LEN
    mov r8d, dword [r8 + ViewRenderCtx.active]
    call wid_draw_box

    mov rcx, qword [rsp + 24]
    mov eax, dword [rcx + Rect.w]
    cmp eax, 16
    jb .wrct_done
    sub eax, 2
    mov dword [rsp + 48], eax
    mov eax, dword [rcx + Rect.h]
    cmp eax, 5
    jb .wrct_done
    sub eax, 2
    mov dword [rsp + 52], eax
    mov eax, dword [rcx + Rect.x]
    inc eax
    mov dword [rsp + 40], eax
    mov eax, dword [rcx + Rect.y]
    inc eax
    mov dword [rsp + 44], eax

    mov r8, qword [rsp + 32]
    mov r9, qword [r8 + ViewRenderCtx.cursor]
    mov rdi, qword [rsp + 16]
    mov rsi, qword [r9 + mdl.UiCursor.cursor_pc]
    lea rdx, [rsp + 64]
    mov rax, qword [rsp + 8]
    call qword [rax + mdl.UiModelVtable.get_contract_info] // advise:contract mdl.ui_vfn_get_contract_info

    // Row 0: Function : <sym_name>
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rel s_ct_fn]
    mov ecx, 11
    mov r8d, term.COL_FG_DIM
    mov r9d, 11
    shl r9, 48
    or r9, term.COL_BG
    call term.term_put_str

    mov ecx, dword [rsp + 64 + mdl.UiContractInfo.sym_name_len]
    test ecx, ecx
    jz .wrct_row1
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    add eax, 11
    or rsi, rax
    lea rdx, [rsp + 64 + mdl.UiContractInfo.sym_name]
    mov r8d, term.COL_FG_ACTIVE
    mov eax, dword [rsp + 48]
    sub eax, 11
    shl rax, 48
    mov r9d, term.ATTR_BOLD
    shl r9, 32
    or r9, rax
    or r9, term.COL_BG
    call term.term_put_str

.wrct_row1:
    // Row 1: Status : [DECLARED / PASS / FAIL / NO CONTRACT]
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    inc eax
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rel s_ct_st]
    mov ecx, 11
    mov r8d, term.COL_FG_DIM
    mov r9d, 11
    shl r9, 48
    or r9, term.COL_BG
    call term.term_put_str

    mov eax, dword [rsp + 64 + mdl.UiContractInfo.check_status]
    test eax, eax
    je .wrct_st_d
    cmp eax, mdl.CSTAT_PASS
    je .wrct_st_p
    cmp eax, mdl.CSTAT_FAIL
    je .wrct_st_f
    lea rdx, [rel s_ct_st_none]
    mov ecx, 13
    mov r8d, term.COL_FG_DIM
    jmp .wrct_st_put
.wrct_st_d:
    lea rdx, [rel s_ct_st_decl]
    mov ecx, 19
    mov r8d, term.COL_FG_ACCENT
    jmp .wrct_st_put
.wrct_st_p:
    lea rdx, [rel s_ct_st_pass]
    mov ecx, 14
    mov r8d, term.COL_FG_OK
    jmp .wrct_st_put
.wrct_st_f:
    lea rdx, [rel s_ct_st_fail]
    mov ecx, 14
    mov r8d, term.COL_FG_ERR
.wrct_st_put:
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    inc eax
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    add eax, 11
    or rsi, rax
    mov eax, dword [rsp + 48]
    sub eax, 11
    shl rax, 48
    mov r9, rax
    or r9, term.COL_BG
    call term.term_put_str

    cmp dword [rsp + 64 + mdl.UiContractInfo.has_contract], 0
    je .wrct_done

    // Row 2: in_gp
    cmp dword [rsp + 52], 3
    jb .wrct_done
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, 2
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rel s_ct_ingp]
    mov ecx, 11
    mov r8d, term.COL_FG_DIM
    mov r9d, 11
    shl r9, 48
    or r9, term.COL_BG
    call term.term_put_str
    lea rdi, [rsp + 272]
    mov rsi, qword [rsp + 64 + mdl.UiContractInfo.in_gp]
    call wid_fmt_hex64
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, 2
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    add eax, 11
    or rsi, rax
    lea rdx, [rsp + 272]
    mov ecx, 18
    mov r8d, term.COL_FG
    mov eax, dword [rsp + 48]
    sub eax, 11
    shl rax, 48
    mov r9, rax
    or r9, term.COL_BG
    call term.term_put_str

    // Row 3: out_gp
    cmp dword [rsp + 52], 4
    jb .wrct_done
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, 3
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rel s_ct_outgp]
    mov ecx, 11
    mov r8d, term.COL_FG_DIM
    mov r9d, 11
    shl r9, 48
    or r9, term.COL_BG
    call term.term_put_str
    lea rdi, [rsp + 272]
    mov rsi, qword [rsp + 64 + mdl.UiContractInfo.out_gp]
    call wid_fmt_hex64
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, 3
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    add eax, 11
    or rsi, rax
    lea rdx, [rsp + 272]
    mov ecx, 18
    mov r8d, term.COL_FG
    mov eax, dword [rsp + 48]
    sub eax, 11
    shl rax, 48
    mov r9, rax
    or r9, term.COL_BG
    call term.term_put_str

    // Row 4: clob_gp
    cmp dword [rsp + 52], 5
    jb .wrct_done
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, 4
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rel s_ct_clobgp]
    mov ecx, 11
    mov r8d, term.COL_FG_DIM
    mov r9d, 11
    shl r9, 48
    or r9, term.COL_BG
    call term.term_put_str
    lea rdi, [rsp + 272]
    mov rsi, qword [rsp + 64 + mdl.UiContractInfo.clob_gp]
    call wid_fmt_hex64
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, 4
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    add eax, 11
    or rsi, rax
    lea rdx, [rsp + 272]
    mov ecx, 18
    mov r8d, term.COL_FG_WARN
    mov eax, dword [rsp + 48]
    sub eax, 11
    shl rax, 48
    mov r9, rax
    or r9, term.COL_BG
    call term.term_put_str

    // Row 5: stack_max
    cmp dword [rsp + 52], 6
    jb .wrct_done
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, 5
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    or rsi, rax
    lea rdx, [rel s_ct_smax]
    mov ecx, 11
    mov r8d, term.COL_FG_DIM
    mov r9d, 11
    shl r9, 48
    or r9, term.COL_BG
    call term.term_put_str
    lea rdi, [rsp + 272]
    mov rsi, qword [rsp + 64 + mdl.UiContractInfo.stack_max]
    call wid_fmt_u64
    mov ecx, eax
    mov rdi, qword [rsp + 0]
    mov eax, dword [rsp + 44]
    add eax, 5
    mov rsi, rax
    shl rsi, 32
    mov eax, dword [rsp + 40]
    add eax, 11
    or rsi, rax
    lea rdx, [rsp + 272]
    mov r8d, term.COL_FG_OK
    mov eax, dword [rsp + 48]
    sub eax, 11
    shl rax, 48
    mov r9, rax
    or r9, term.COL_BG
    call term.term_put_str

.wrct_done:
    add rsp, 320
    pop r13
    pop r12
    pop rbx
    ret

end
