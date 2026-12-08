// tools/defogger/ui/model_live.asm — Live Target View-Model implementing UiModelVtable
// Zero OS calls, caller-owned buffers, 0 bytes emitted on import.
// Binds common TargetHandle (native ptrace / RSP / KDP) + optional KTR/KIDX + .defogger + x86/A64 decoders
// to the TUI (tui.asm / widgets.asm), with µs-level KIDX skip-block seek/pan and live TUI commands.

if_arch x86_64
else
    assert 0
end

bits 64

import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/trace/reader.asm" as rdr
import "defogger/trace/index.asm" as idx
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/arch/x86/types.asm" as t
import "defogger/arch/x86/decode.asm" as x86d
import "defogger/arch/x86/format.asm" as x86f
import "defogger/arch/a64/types.asm" as a64t
import "defogger/arch/a64/decode.asm" as a64d
import "defogger/arch/a64/format.asm" as a64f
import "defogger/target/common/types.asm" as ct
import "defogger/target/common/dispatch.asm" as disp
import "defogger/ui/model.asm" as mdl
import "defogger/ui/path_elide.asm" as pe
import "defogger/ui/tui.asm" as tui

LIVE_MAX_REGS    = 32
LIVE_CODE_CAP    = 512
LIVE_MAX_INSNS   = 128
LIVE_MEM_CAP     = 4096

// Deferred live target actions requested from TUI ':' command line
LIVE_ACT_NONE    = 0
LIVE_ACT_STEP    = 1
LIVE_ACT_CONT    = 2
LIVE_ACT_BREAK   = 3
LIVE_ACT_DEL_BP  = 4
LIVE_ACT_RSTEP   = 5
LIVE_ACT_RCONT   = 6
LIVE_ACT_MEM     = 7

struct LiveModel
    target:          u64        // +0  TargetHandle*
    dfg_view:       u64        // +8  DefoggerView* (0 if none)
    ktr:             u64        // +16 KtrReader* (0 if none)
    kidx:            u64        // +24 KidxReader* (0 if none)
    ev_cache_buf:    u64        // +32 KtrEvent* (0 if none)
    ev_cache_cap:    u64        // +40
    ev_cache_cid:    u64        // +48
    ev_cache_fseq:   u64        // +56
    ev_cache_lseq:   u64        // +64
    ev_cache_cnt:    u32        // +72
    has_ktr:         u32        // +76
    has_dfg:        u32        // +80
    isa_mode:        u32        // +84 mdl.ISA_X86_64 or mdl.ISA_A64
    x86_bits:        u32        // +88 16, 32, or 64
    reg_count:       u32        // +92
    code_len:        u32        // +96
    insn_cnt:        u32        // +100
    mem_valid_len:   u32        // +104
    mem_epoch:       u32        // +108
    pending_action:  u32        // +112 LIVE_ACT_*
    has_prev_regs:   u32        // +116
    pending_arg:     u64        // +120
    cur_pc:          u64        // +128
    cur_sp:          u64        // +136
    code_base:       u64        // +144
    mem_base:        u64        // +152
    cur_tick:        u64        // +160
    cur_seq:         u64        // +168
    cur_addr:        u64        // +176
    desc:            u8[64]     // +184 TargetDesc
    regs_cur:        u64[32]    // +248
    regs_prev:       u64[32]    // +504
    regs_known:      u8[32]     // +760
    insn_offs:       u32[128]   // +792
    code_buf:        u8[512]    // +1304
    mem_buf:         u8[4096]   // +1816
    dec_scratch:     u8[320]    // +5912 (X86Insn/A64Insn + DecodeCtx)
end
assert LiveModel.SIZE == 6232

// ---- Contracts ----
contract live_fmt_hex64
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, r8, flags
    stack_max 0
    stack_net 0
end

contract live_model_init
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract live_model_refresh_mem
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 448
    stack_net 0
end

contract live_model_refresh
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 576
    stack_net 0
end

contract live_get_summary
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract live_get_source_row
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract live_get_reg_row
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract live_get_mem_row
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract live_get_pkt_count
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract live_get_pkt_row
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract live_query_timeline
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

contract live_load_event_block
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 608
    stack_net 0
end

contract live_get_event_row
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 640
    stack_net 0
end

contract live_get_contract_info
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract live_seek_time
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 768
    stack_net 0
end

contract live_seek_seq
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 768
    stack_net 0
end

// Live TUI command handlers (matching mdl.ui_cmd_handler: stack_max <= 768)
contract live_cmd_si
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract live_cmd_c
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract live_cmd_b
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 48
    stack_net 0
end

contract live_cmd_bd
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 48
    stack_net 0
end

contract live_cmd_rsi
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract live_cmd_rc
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract live_cmd_mem
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 48
    stack_net 0
end

region rodata, align=8

live_model_vtable:
    qword live_get_summary
    qword live_get_source_row
    qword live_get_reg_row
    qword live_get_mem_row
    qword live_get_pkt_row
    qword live_query_timeline
    qword live_get_event_row
    qword live_get_contract_info
    qword live_seek_time
    qword live_seek_seq
    qword live_get_pkt_count
    qword 0

s_live_hex:      byte "0123456789abcdef"
s_live_mode:     byte "LIVE"
s_live_mode_rec: byte "LIVE+KTR"
s_live_unk:      byte "<unknown>"

// Live TUI command table entries (standard TUI commands + live control commands)
s_lcn_si:        byte "si"
s_lch_si:        byte "Step one instruction on live target"
s_lcn_c:         byte "c"
s_lch_c:         byte "Continue live target execution"
s_lcn_b:         byte "b"
s_lch_b:         byte "b <addr> - Set software breakpoint"
s_lcn_bd:        byte "bd"
s_lch_bd:        byte "bd <id> - Delete breakpoint"
s_lcn_rsi:       byte "rsi"
s_lch_rsi:       byte "Reverse step one instruction"
s_lcn_rc:        byte "rc"
s_lch_rc:        byte "Reverse continue"
s_lcn_seek:      byte "seek"
s_lch_seek:      byte "seek <tick> - Seek trace timeline"
s_lcn_goto:      byte "goto"
s_lch_goto:      byte "goto <seq> - Jump to event seq"
s_lcn_view:      byte "view"
s_lch_view:      byte "view <source|regs|mem|packets|timeline|events|counters|contract>"
s_lcn_layout:    byte "layout"
s_lch_layout:    byte "layout <0..3>"
s_lcn_x:         byte "x"
s_lch_x:         byte "x <addr>"
s_lcn_regfmt:    byte "regfmt"
s_lch_regfmt:    byte "regfmt <hex|u32|f32|u8>"
s_lcn_isa:       byte "isa"
s_lch_isa:       byte "isa <x86|a64>"
s_lcn_help:      byte "help"
s_lch_help:      byte "Toggle help"
s_lcn_quit:      byte "quit"
s_lch_quit:      byte "Exit TUI"

s_lst_si:        byte "Stepping..."
s_lst_c:         byte "Continuing..."
s_lst_b:         byte "Setting breakpoint..."
s_lst_bd:        byte "Deleting breakpoint..."
s_lst_rsi:       byte "Reverse stepping..."
s_lst_rc:        byte "Reverse continuing..."
s_lst_badarg:    byte "Bad argument"

align 8
live_tui_cmds:
    qword s_lcn_si,     2, s_lch_si,     35, live_cmd_si
    qword s_lcn_c,      1, s_lch_c,      30, live_cmd_c
    qword s_lcn_b,      1, s_lch_b,      34, live_cmd_b
    qword s_lcn_bd,     2, s_lch_bd,     27, live_cmd_bd
    qword s_lcn_rsi,    3, s_lch_rsi,    28, live_cmd_rsi
    qword s_lcn_rc,     2, s_lch_rc,     16, live_cmd_rc
    qword s_lcn_seek,   4, s_lch_seek,   33, tui.cmd_seek
    qword s_lcn_goto,   4, s_lch_goto,   30, tui.cmd_seq
    qword s_lcn_view,   4, s_lch_view,   64, tui.cmd_view
    qword s_lcn_layout, 6, s_lch_layout, 13, tui.cmd_layout
    qword s_lcn_x,      1, s_lch_x,       8, live_cmd_mem
    qword s_lcn_regfmt, 6, s_lch_regfmt, 23, tui.cmd_regfmt
    qword s_lcn_isa,    3, s_lch_isa,    13, tui.cmd_isa
    qword s_lcn_help,   4, s_lch_help,   11, tui.cmd_help
    qword s_lcn_quit,   4, s_lch_quit,    8, tui.cmd_quit
LIVE_TUI_CMD_COUNT = 15

live_cmd_table:
    qword live_tui_cmds
    qword LIVE_TUI_CMD_COUNT

end

region text, align=16

// live_fmt_hex64(rdi=dst, rsi=val) -> rax=18 ("0x" + 16 hex chars)
live_fmt_hex64:
    mov word [rdi], 0x7830          // "0x"
    lea r8, [rel s_live_hex]
    mov ecx, 15
.lf64_lp:
    mov rax, rsi
    and eax, 0x0F
    mov dl, byte [r8 + rax]
    mov byte [rdi + 2 + rcx], dl
    shr rsi, 4
    dec ecx
    jns .lf64_lp
    mov eax, 18
    ret

// live_model_init(rdi=LiveModel*, rsi=TargetHandle*, rdx=DefoggerView*_or_0,
//                 rcx=KtrReader*_or_0, r8=KidxReader*_or_0, r9=ev_cache_buf_or_0)
live_model_init:
    // Zero LiveModel
    xor eax, eax
    mov r10, rdi
    mov r11d, LiveModel.SIZE >> 3
.lmi_z:
    mov qword [r10], rax
    add r10, 8
    dec r11d
    jnz .lmi_z

    mov qword [rdi + LiveModel.target], rsi
    mov qword [rdi + LiveModel.dfg_view], rdx
    test rdx, rdx
    jz .lmi_nodfg
    mov dword [rdi + LiveModel.has_dfg], 1
.lmi_nodfg:
    mov qword [rdi + LiveModel.ktr], rcx
    mov qword [rdi + LiveModel.kidx], r8
    mov qword [rdi + LiveModel.ev_cache_buf], r9
    mov qword [rdi + LiveModel.ev_cache_cap], 32768
    mov qword [rdi + LiveModel.ev_cache_cid], -1
    test rcx, rcx
    jz .lmi_noktr
    test r8, r8
    jz .lmi_noktr
    mov dword [rdi + LiveModel.has_ktr], 1
.lmi_noktr:
    mov dword [rdi + LiveModel.x86_bits], 64
    ret

// live_model_refresh_mem(rdi=LiveModel*, rsi=new_base) -> rax=bytes_read
live_model_refresh_mem:
    push rbx
    push r12
    mov rbx, rdi
    mov qword [rbx + LiveModel.mem_base], rsi
    mov dword [rbx + LiveModel.mem_valid_len], 0
    mov rdi, qword [rbx + LiveModel.target]
    test rdi, rdi
    jz .lrm_done
    lea rdx, [rbx + LiveModel.mem_buf]
    mov ecx, LIVE_MEM_CAP
    call disp.tgt_read_mem
    test rax, rax
    js .lrm_done
    mov dword [rbx + LiveModel.mem_valid_len], eax
    inc dword [rbx + LiveModel.mem_epoch]
    pop r12
    pop rbx
    ret
.lrm_done:
    xor eax, eax
    pop r12
    pop rbx
    ret

// live_model_refresh(rdi=LiveModel*) -> rax=0 ok, <0 err
// Snapshots TargetDesc, registers, code window around PC, and memory window.
live_model_refresh:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov rbx, rdi

    mov rdi, qword [rbx + LiveModel.target]
    test rdi, rdi
    jz .lmr_err
    lea rsi, [rbx + LiveModel.desc]
    call disp.tgt_describe
    test rax, rax
    js .lmr_err

    // Set ISA mode and x86_bits from TargetDesc.arch
    mov eax, dword [rbx + LiveModel.desc + ct.TargetDesc.arch]
    cmp eax, ct.TARCH_AARCH64
    je .lmr_a64
    mov dword [rbx + LiveModel.isa_mode], mdl.ISA_X86_64
    mov ecx, 64
    cmp eax, ct.TARCH_X86_16
    jne .lmr_chk32
    mov ecx, 16
    jmp .lmr_setbits
.lmr_chk32:
    cmp eax, ct.TARCH_X86_32
    jne .lmr_setbits
    mov ecx, 32
.lmr_setbits:
    mov dword [rbx + LiveModel.x86_bits], ecx
    jmp .lmr_regs
.lmr_a64:
    mov dword [rbx + LiveModel.isa_mode], mdl.ISA_A64

.lmr_regs:
    // Save previous registers for changed-value highlighting
    cmp dword [rbx + LiveModel.has_prev_regs], 0
    je .lmr_read_regs
    xor ecx, ecx
.lmr_cp_prev:
    cmp ecx, LIVE_MAX_REGS
    jae .lmr_read_regs
    mov rax, qword [rbx + LiveModel.regs_cur + rcx*8]
    mov qword [rbx + LiveModel.regs_prev + rcx*8], rax
    inc ecx
    jmp .lmr_cp_prev

.lmr_read_regs:
    mov r12d, dword [rbx + LiveModel.desc + ct.TargetDesc.reg_count]
    cmp r12d, LIVE_MAX_REGS
    jbe .lmr_rc_ok
    mov r12d, LIVE_MAX_REGS
.lmr_rc_ok:
    mov dword [rbx + LiveModel.reg_count], r12d
    xor r13d, r13d
.lmr_reg_lp:
    cmp r13d, r12d
    jae .lmr_regs_done
    mov rdi, qword [rbx + LiveModel.target]
    mov esi, r13d
    lea rdx, [rsp]
    call disp.tgt_read_reg
    test rax, rax
    js .lmr_reg_unk
    mov rax, qword [rsp]
    mov qword [rbx + LiveModel.regs_cur + r13*8], rax
    mov byte [rbx + LiveModel.regs_known + r13], 1
    jmp .lmr_reg_nx
.lmr_reg_unk:
    mov qword [rbx + LiveModel.regs_cur + r13*8], 0
    mov byte [rbx + LiveModel.regs_known + r13], 0
.lmr_reg_nx:
    inc r13d
    jmp .lmr_reg_lp

.lmr_regs_done:
    // If first refresh, initialize regs_prev = regs_cur so nothing spuriously highlights
    cmp dword [rbx + LiveModel.has_prev_regs], 0
    jne .lmr_pc
    xor ecx, ecx
.lmr_init_prev:
    cmp ecx, LIVE_MAX_REGS
    jae .lmr_mark_prev
    mov rax, qword [rbx + LiveModel.regs_cur + rcx*8]
    mov qword [rbx + LiveModel.regs_prev + rcx*8], rax
    inc ecx
    jmp .lmr_init_prev
.lmr_mark_prev:
    mov dword [rbx + LiveModel.has_prev_regs], 1

.lmr_pc:
    // Read PC and SP
    mov eax, dword [rbx + LiveModel.desc + ct.TargetDesc.pc_reg_idx]
    cmp eax, LIVE_MAX_REGS
    jae .lmr_sp
    mov rcx, qword [rbx + LiveModel.regs_cur + rax*8]
    mov qword [rbx + LiveModel.cur_pc], rcx
.lmr_sp:
    mov eax, dword [rbx + LiveModel.desc + ct.TargetDesc.sp_reg_idx]
    cmp eax, LIVE_MAX_REGS
    jae .lmr_code
    mov rcx, qword [rbx + LiveModel.regs_cur + rax*8]
    mov qword [rbx + LiveModel.cur_sp], rcx

.lmr_code:
    // Read LIVE_CODE_CAP bytes starting at cur_pc
    mov r14, qword [rbx + LiveModel.cur_pc]
    mov qword [rbx + LiveModel.code_base], r14
    mov dword [rbx + LiveModel.code_len], 0
    mov dword [rbx + LiveModel.insn_cnt], 0
    test r14, r14
    jz .lmr_mem
    mov rdi, qword [rbx + LiveModel.target]
    mov rsi, r14
    lea rdx, [rbx + LiveModel.code_buf]
    mov ecx, LIVE_CODE_CAP
    call disp.tgt_read_mem
    test rax, rax
    jle .lmr_mem
    mov dword [rbx + LiveModel.code_len], eax

    // Pre-index instructions in code_buf
    cmp dword [rbx + LiveModel.isa_mode], mdl.ISA_A64
    je .lmr_idx_a64

    xor r12d, r12d                  // byte offset
    xor r13d, r13d                  // insn count
    mov r15d, eax                   // code_len
.lmr_idx_lp:
    cmp r12d, r15d
    jae .lmr_idx_done
    cmp r13d, LIVE_MAX_INSNS
    jae .lmr_idx_done
    mov dword [rbx + LiveModel.insn_offs + r13*4], r12d
    lea rdi, [rbx + LiveModel.dec_scratch + 256]
    lea rax, [rbx + LiveModel.code_buf + r12]
    mov qword [rdi + t.X86DecodeCtx.bytes], rax
    mov eax, r15d
    sub eax, r12d
    mov qword [rdi + t.X86DecodeCtx.avail], rax
    lea rax, [r14 + r12]
    mov qword [rdi + t.X86DecodeCtx.address], rax
    mov eax, dword [rbx + LiveModel.x86_bits]
    mov byte [rdi + t.X86DecodeCtx.mode], al
    mov byte [rdi + t.X86DecodeCtx.flags], 0
    mov word [rdi + 26], 0
    mov dword [rdi + 28], 0
    lea rsi, [rbx + LiveModel.dec_scratch]
    call x86d.x86_decode
    movzx eax, byte [rbx + LiveModel.dec_scratch + t.X86Insn.length]
    test eax, eax
    jnz .lmr_adv
    mov eax, 1
.lmr_adv:
    add r12d, eax
    inc r13d
    jmp .lmr_idx_lp
.lmr_idx_done:
    mov dword [rbx + LiveModel.insn_cnt], r13d
    jmp .lmr_mem

.lmr_idx_a64:
    shr eax, 2
    cmp eax, LIVE_MAX_INSNS
    jbe .lmr_a64_ok
    mov eax, LIVE_MAX_INSNS
.lmr_a64_ok:
    mov dword [rbx + LiveModel.insn_cnt], eax

.lmr_mem:
    // Refresh memory window (default to SP if mem_base == 0, else cur_pc)
    mov rsi, qword [rbx + LiveModel.mem_base]
    test rsi, rsi
    jnz .lmr_do_mem
    mov rsi, qword [rbx + LiveModel.cur_sp]
    test rsi, rsi
    jnz .lmr_do_mem
    mov rsi, qword [rbx + LiveModel.cur_pc]
.lmr_do_mem:
    test rsi, rsi
    jz .lmr_ok
    mov rdi, rbx
    call live_model_refresh_mem
.lmr_ok:
    xor eax, eax
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.lmr_err:
    mov rax, -1
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- UiModelVtable implementations ----

// live_get_summary(rdi=LiveModel*, rsi=UiSummary*) -> rax=0
live_get_summary:
    push rbx
    mov rbx, rsi
    xor eax, eax
    mov ecx, mdl.UiSummary.SIZE >> 3
    mov r8, rbx
.lgs_z:
    mov qword [r8], rax
    add r8, 8
    dec ecx
    jnz .lgs_z

    mov eax, dword [rdi + LiveModel.insn_cnt]
    mov dword [rbx + mdl.UiSummary.source_rows], eax
    mov eax, dword [rdi + LiveModel.reg_count]
    mov dword [rbx + mdl.UiSummary.reg_rows], eax
    mov eax, dword [rdi + LiveModel.has_dfg]
    mov dword [rbx + mdl.UiSummary.has_dfg], eax
    mov eax, dword [rdi + LiveModel.isa_mode]
    mov dword [rbx + mdl.UiSummary.isa_mode], eax

    cmp dword [rdi + LiveModel.has_ktr], 0
    je .lgs_noktr
    mov dword [rbx + mdl.UiSummary.has_ktr], 1
    mov r8, qword [rdi + LiveModel.kidx]
    mov rax, qword [r8 + idx.KidxReader.total_events]
    mov qword [rbx + mdl.UiSummary.total_events], rax
    mov rax, qword [r8 + idx.KidxReader.tick_min]
    mov qword [rbx + mdl.UiSummary.tick_min], rax
    mov rax, qword [r8 + idx.KidxReader.tick_max]
    mov qword [rbx + mdl.UiSummary.tick_max], rax
    mov dword [rbx + mdl.UiSummary.mode_len], 8
    lea r9, [rel s_live_mode_rec]
    mov rax, qword [r9]
    mov qword [rbx + mdl.UiSummary.mode_str], rax
    xor eax, eax
    pop rbx
    ret

.lgs_noktr:
    mov dword [rbx + mdl.UiSummary.mode_len], 4
    lea r9, [rel s_live_mode]
    mov eax, dword [r9]
    mov dword [rbx + mdl.UiSummary.mode_str], eax
    xor eax, eax
    pop rbx
    ret

// live_get_source_row(rdi=LiveModel*, rsi=row_idx, rdx=isa_mode, rcx=UiSourceRow*) -> rax=1 ok, 0 eof
live_get_source_row:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rcx                    // UiSourceRow*

    cmp r12d, dword [rbx + LiveModel.insn_cnt]
    jae .lsr_eof

    // Zero UiSourceRow (256 bytes = 32 qwords)
    xor eax, eax
    mov r8, r13
    mov ecx, mdl.UiSourceRow.SIZE >> 3
.lsr_z:
    mov qword [r8], rax
    add r8, 8
    dec ecx
    jnz .lsr_z

    cmp dword [rbx + LiveModel.isa_mode], mdl.ISA_A64
    je .lsr_a64

    // x86 instruction at insn_offs[row_idx]
    mov r14d, dword [rbx + LiveModel.insn_offs + r12*4]
    mov rax, qword [rbx + LiveModel.code_base]
    add rax, r14
    mov qword [r13 + mdl.UiSourceRow.addr], rax
    cmp rax, qword [rbx + LiveModel.cur_pc]
    jne .lsr_x_dec
    mov dword [r13 + mdl.UiSourceRow.is_cursor], 1

.lsr_x_dec:
    lea rdi, [rbx + LiveModel.dec_scratch + 256]
    lea r8, [rbx + LiveModel.code_buf + r14]
    mov qword [rdi + t.X86DecodeCtx.bytes], r8
    mov ecx, dword [rbx + LiveModel.code_len]
    sub ecx, r14d
    mov qword [rdi + t.X86DecodeCtx.avail], rcx
    mov qword [rdi + t.X86DecodeCtx.address], rax
    mov eax, dword [rbx + LiveModel.x86_bits]
    mov byte [rdi + t.X86DecodeCtx.mode], al
    mov byte [rdi + t.X86DecodeCtx.flags], 0
    mov word [rdi + 26], 0
    mov dword [rdi + 28], 0
    lea rsi, [rbx + LiveModel.dec_scratch]
    call x86d.x86_decode

    movzx ecx, byte [rbx + LiveModel.dec_scratch + t.X86Insn.length]
    test ecx, ecx
    jnz .lsr_x_len
    mov ecx, 1
.lsr_x_len:
    cmp ecx, 15
    jbe .lsr_x_cp
    mov ecx, 15
.lsr_x_cp:
    mov dword [r13 + mdl.UiSourceRow.insn_len], ecx
    lea r8, [rbx + LiveModel.code_buf + r14]
    xor edx, edx
.lsr_x_b:
    cmp edx, ecx
    jae .lsr_x_fmt
    mov al, byte [r8 + rdx]
    mov byte [r13 + mdl.UiSourceRow.raw_bytes + rdx], al
    inc edx
    jmp .lsr_x_b
.lsr_x_fmt:
    lea rdi, [rbx + LiveModel.dec_scratch]
    mov esi, t.X86_SYNTAX_INTEL
    lea rdx, [r13 + mdl.UiSourceRow.disasm]
    mov ecx, 75
    call x86f.x86_format
    mov dword [r13 + mdl.UiSourceRow.disasm_len], eax
    jmp .lsr_prov

.lsr_a64:
    mov r14d, r12d
    shl r14d, 2
    mov rax, qword [rbx + LiveModel.code_base]
    add rax, r14
    mov qword [r13 + mdl.UiSourceRow.addr], rax
    cmp rax, qword [rbx + LiveModel.cur_pc]
    jne .lsr_a_dec
    mov dword [r13 + mdl.UiSourceRow.is_cursor], 1
.lsr_a_dec:
    mov dword [r13 + mdl.UiSourceRow.insn_len], 4
    mov ecx, dword [rbx + LiveModel.code_buf + r14]
    mov dword [r13 + mdl.UiSourceRow.raw_bytes], ecx
    mov edi, ecx
    mov rsi, rax
    lea rdx, [rbx + LiveModel.dec_scratch]
    call a64d.a64_decode
    lea rdi, [rbx + LiveModel.dec_scratch]
    xor esi, esi
    lea rdx, [r13 + mdl.UiSourceRow.disasm]
    mov ecx, 75
    call a64f.a64_format
    mov dword [r13 + mdl.UiSourceRow.disasm_len], eax

.lsr_prov:
    // Optional .defogger source line provenance
    cmp dword [rbx + LiveModel.has_dfg], 0
    je .lsr_ok
    mov rdi, qword [rbx + LiveModel.dfg_view]
    test rdi, rdi
    jz .lsr_ok
    xor esi, esi
    mov rdx, qword [r13 + mdl.UiSourceRow.addr]
    call sidecar.addr_to_range
    test rax, rax
    jz .lsr_ok
    mov r14, rax
    mov ecx, dword [r14 + sidecar.RNG_LINE]
    test ecx, ecx
    jz .lsr_ok
    mov dword [r13 + mdl.UiSourceRow.has_prov], 1
    mov dword [r13 + mdl.UiSourceRow.file_line], ecx
    mov ecx, dword [r14 + sidecar.RNG_FILE_ID]
    mov rdi, qword [rbx + LiveModel.dfg_view]
    cmp rcx, qword [rdi + sidecar.DefoggerView.files_cnt]
    jae .lsr_ok
    imul rcx, sidecar.DFG_FILE_SZ
    add rcx, qword [rdi + sidecar.DefoggerView.files_ptr]
    mov esi, dword [rcx]
    call sidecar.get_string
    test rax, rax
    jz .lsr_ok
    lea rdi, [r13 + mdl.UiSourceRow.file_name]
    mov esi, 43
    mov rdx, rax
    mov rcx, -1
    mov r8d, 43
    call pe.ui_elide_path
    mov dword [r13 + mdl.UiSourceRow.file_len], eax

.lsr_ok:
    mov eax, 1
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.lsr_eof:
    xor eax, eax
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// live_get_reg_row(rdi=LiveModel*, rsi=row_idx, rdx=reg_fmt, rcx=UiRegRow*) -> rax=1 ok, 0 eof
live_get_reg_row:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rcx

    cmp r12d, dword [rbx + LiveModel.reg_count]
    jae .lrr_eof

    // Zero UiRegRow (128 bytes = 16 qwords)
    xor eax, eax
    mov r8, r13
    mov ecx, mdl.UiRegRow.SIZE >> 3
.lrr_z:
    mov qword [r8], rax
    add r8, 8
    dec ecx
    jnz .lrr_z

    // Copy register name from TargetDesc.regs_ptr[row_idx]
    mov r8, qword [rbx + LiveModel.desc + ct.TargetDesc.regs_ptr]
    imul rax, r12, ct.TargetRegDesc.SIZE
    add r8, rax
    mov r9, qword [r8 + ct.TargetRegDesc.name_ptr]
    mov ecx, dword [r8 + ct.TargetRegDesc.name_len]
    cmp ecx, 15
    jbe .lrr_nlen
    mov ecx, 15
.lrr_nlen:
    mov dword [r13 + mdl.UiRegRow.name_len], ecx
    xor edx, edx
.lrr_ncp:
    cmp edx, ecx
    jae .lrr_val
    mov al, byte [r9 + rdx]
    mov byte [r13 + mdl.UiRegRow.name + rdx], al
    inc edx
    jmp .lrr_ncp

.lrr_val:
    mov dword [r13 + mdl.UiRegRow.group], mdl.REGG_GP
    cmp byte [rbx + LiveModel.regs_known + r12], 0
    je .lrr_unk
    mov dword [r13 + mdl.UiRegRow.known], 1
    mov rsi, qword [rbx + LiveModel.regs_cur + r12*8]
    cmp rsi, qword [rbx + LiveModel.regs_prev + r12*8]
    je .lrr_fmt
    mov dword [r13 + mdl.UiRegRow.changed], 1
.lrr_fmt:
    lea rdi, [r13 + mdl.UiRegRow.val_text]
    call live_fmt_hex64
    mov dword [r13 + mdl.UiRegRow.val_len], eax
    mov eax, 1
    pop r13
    pop r12
    pop rbx
    ret

.lrr_unk:
    mov dword [r13 + mdl.UiRegRow.known], 0
    lea r8, [rel s_live_unk]
    xor ecx, ecx
.lrr_ucp:
    cmp ecx, 9
    jae .lrr_udone
    mov al, byte [r8 + rcx]
    mov byte [r13 + mdl.UiRegRow.val_text + rcx], al
    inc ecx
    jmp .lrr_ucp
.lrr_udone:
    mov dword [r13 + mdl.UiRegRow.val_len], 9
    mov eax, 1
    pop r13
    pop r12
    pop rbx
    ret

.lrr_eof:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

// live_get_mem_row(rdi=LiveModel*, rsi=row_idx, rdx=space_id, rcx=base_addr, r8=UiMemRow*) -> rax=1
live_get_mem_row:
    shl rsi, 4                      // row_idx * 16
    lea rax, [rcx + rsi]
    mov qword [r8 + mdl.UiMemRow.addr], rax
    mov dword [r8 + mdl.UiMemRow.space_id], edx
    mov r9d, dword [rdi + LiveModel.mem_epoch]
    mov dword [r8 + mdl.UiMemRow.mapping_epoch], r9d
    mov word [r8 + mdl.UiMemRow.known_mask], 0
    mov qword [r8 + mdl.UiMemRow.data], 0
    mov qword [r8 + mdl.UiMemRow.data + 8], 0

    // Check if [rax, rax+16) lies inside cached live mem_buf
    mov r9, qword [rdi + LiveModel.mem_base]
    cmp rax, r9
    jb .lm_done
    sub rax, r9
    mov r10d, dword [rdi + LiveModel.mem_valid_len]
    cmp rax, r10
    jae .lm_done
    xor ecx, ecx
    xor r11d, r11d                  // known_mask
.lm_cp:
    cmp ecx, 16
    jae .lm_setmask
    lea r9, [rax + rcx]
    cmp r9, r10
    jae .lm_setmask
    mov dl, byte [rdi + LiveModel.mem_buf + r9]
    mov byte [r8 + mdl.UiMemRow.data + rcx], dl
    mov edx, 1
    shl edx, cl
    or r11d, edx
    inc ecx
    jmp .lm_cp
.lm_setmask:
    mov word [r8 + mdl.UiMemRow.known_mask], r11w
.lm_done:
    mov eax, 1
    ret

live_get_pkt_count:
    xor eax, eax
    ret

live_get_pkt_row:
    xor eax, eax
    ret

// live_query_timeline(rdi=LiveModel*, rsi=t0, rdx=t1, rcx=width_px, r8=KidxLodBucket*) -> rax
live_query_timeline:
    mov rax, qword [rdi + LiveModel.kidx]
    test rax, rax
    jz .lqt_none
    mov rdi, rax
    call idx.kidx_lod_query
    ret
.lqt_none:
    mov rax, -1
    ret

// live_load_event_block(rdi=LiveModel*, rsi=chunk_idx, rdx=ev_idx) -> rax=in_blk_idx (>=0) or <0
// Fast µs-level skip-block decode via KIDX + KTR v1.1/v1.2 skip table.
live_load_event_block:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    mov rax, qword [rbx + LiveModel.kidx]
    cmp r12d, dword [rax + idx.KidxReader.chunk_count]
    jae .lleb_err
    mov r8, qword [rax + idx.KidxReader.chunk_dir]
    imul r9, r12, fmt.KidxChunkEntry.SIZE
    add r8, r9
    mov r14, qword [r8 + fmt.KidxChunkEntry.file_offset]
    mov r15, qword [r8 + fmt.KidxChunkEntry.first_seq]

    mov rdi, qword [rbx + LiveModel.ktr]
    mov rsi, r14
    call rdr.ktr_reader_read_skip_table
    test rax, rax
    jle .lleb_err

    mov rdi, qword [rbx + LiveModel.ktr]
    mov rcx, qword [rdi + rdr.KtrReader.scratch_buf]
    movzx r8d, word [rcx + 96 + fmt.KtrColBatchHdr.restart_stride]
    test r8d, r8d
    jz .lleb_err
    cmp r8, qword [rbx + LiveModel.ev_cache_cap]
    ja .lleb_err

    mov rax, r13
    xor edx, edx
    div r8
    mov qword [rsp + 0], rdx
    mov rcx, rax
    imul rcx, r8
    add rcx, r15
    mov qword [rsp + 8], rcx

    mov rdi, qword [rbx + LiveModel.ktr]
    mov rsi, r14
    mov rdx, rax
    mov rcx, qword [rbx + LiveModel.ev_cache_buf]
    mov r8d, 0x7FF
    call rdr.ktr_reader_decode_skip_block
    test rax, rax
    jle .lleb_err
    mov rdx, qword [rsp + 0]
    cmp rdx, rax
    jae .lleb_err

    mov qword [rbx + LiveModel.ev_cache_cid], -2
    mov dword [rbx + LiveModel.ev_cache_cnt], eax
    mov rcx, qword [rsp + 8]
    mov qword [rbx + LiveModel.ev_cache_fseq], rcx
    lea r8, [rcx + rax - 1]
    mov qword [rbx + LiveModel.ev_cache_lseq], r8
    mov rax, rdx
    jmp .lleb_ret
.lleb_err:
    mov rax, -1
.lleb_ret:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// live_get_event_row(rdi=LiveModel*, rsi=seq_idx, rdx=KtrEvent*) -> rax=1 ok, 0 eof
live_get_event_row:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    cmp dword [rbx + LiveModel.has_ktr], 0
    je .lger_eof
    mov r8, qword [rbx + LiveModel.kidx]
    cmp r12, qword [r8 + idx.KidxReader.total_events]
    jae .lger_eof

    cmp dword [rbx + LiveModel.ev_cache_cnt], 0
    je .lger_bs
    cmp r12, qword [rbx + LiveModel.ev_cache_fseq]
    jb .lger_bs
    cmp r12, qword [rbx + LiveModel.ev_cache_lseq]
    ja .lger_bs
    jmp .lger_hit

.lger_bs:
    mov ecx, dword [r8 + idx.KidxReader.chunk_count]
    test ecx, ecx
    jz .lger_eof
    mov r9, qword [r8 + idx.KidxReader.chunk_dir]
    xor eax, eax
    mov edx, ecx
.lger_lp:
    cmp eax, edx
    jae .lger_done
    lea r10d, [eax + edx]
    shr r10d, 1
    imul r11, r10, fmt.KidxChunkEntry.SIZE
    cmp qword [r9 + r11 + fmt.KidxChunkEntry.last_seq], r12
    jb .lger_right
    mov edx, r10d
    jmp .lger_lp
.lger_right:
    lea eax, [r10d + 1]
    jmp .lger_lp
.lger_done:
    cmp eax, ecx
    jae .lger_eof
    imul r11, rax, fmt.KidxChunkEntry.SIZE
    mov rdx, r12
    sub rdx, qword [r9 + r11 + fmt.KidxChunkEntry.first_seq]
    mov rdi, rbx
    mov esi, eax
    call live_load_event_block
    test rax, rax
    js .lger_eof

.lger_hit:
    mov rax, r12
    sub rax, qword [rbx + LiveModel.ev_cache_fseq]
    mov ecx, dword [rbx + LiveModel.ev_cache_cnt]
    cmp rax, rcx
    jae .lger_eof
    shl rax, 6
    mov r8, qword [rbx + LiveModel.ev_cache_buf]
    add r8, rax
    xor ecx, ecx
.lger_cp:
    cmp ecx, 8
    jae .lger_ok
    mov rax, qword [r8 + rcx*8]
    mov qword [r13 + rcx*8], rax
    inc ecx
    jmp .lger_cp
.lger_ok:
    mov eax, 1
    pop r13
    pop r12
    pop rbx
    ret
.lger_eof:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

// live_get_contract_info(rdi=LiveModel*, rsi=pc, rdx=UiContractInfo*) -> rax=1 has, 0 none
live_get_contract_info:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    xor eax, eax
    mov r8, r13
    mov ecx, mdl.UiContractInfo.SIZE >> 3
.lgc_z:
    mov qword [r8], rax
    add r8, 8
    dec ecx
    jnz .lgc_z

    cmp dword [rbx + LiveModel.has_dfg], 0
    je .lgc_none
    mov rdi, qword [rbx + LiveModel.dfg_view]
    test rdi, rdi
    jz .lgc_none
    xor esi, esi
    mov rdx, r12
    call sidecar.find_sym_by_addr
    test rax, rax
    jz .lgc_none
    mov rdx, rax                    // sym*
    mov rcx, qword [rdx + sidecar.SYM_ADDR]
    mov qword [r13 + mdl.UiContractInfo.sym_addr], rcx
    mov rdi, qword [rbx + LiveModel.dfg_view]
    mov rsi, rdx
    call sidecar.contract_by_sym
    test rax, rax
    jz .lgc_none

    mov dword [r13 + mdl.UiContractInfo.has_contract], 1
    mov dword [r13 + mdl.UiContractInfo.check_status], mdl.CSTAT_DECLARED
    mov ecx, dword [rax + sidecar.CT_FLAGS]
    mov dword [r13 + mdl.UiContractInfo.flags], ecx
    mov ecx, dword [rax + sidecar.CT_LINE]
    mov dword [r13 + mdl.UiContractInfo.line], ecx
    mov rcx, qword [rax + sidecar.CT_IN_GP]
    mov qword [r13 + mdl.UiContractInfo.in_gp], rcx
    mov rcx, qword [rax + sidecar.CT_IN_VEC]
    mov qword [r13 + mdl.UiContractInfo.in_vec], rcx
    mov rcx, qword [rax + sidecar.CT_OUT_GP]
    mov qword [r13 + mdl.UiContractInfo.out_gp], rcx
    mov rcx, qword [rax + sidecar.CT_OUT_VEC]
    mov qword [r13 + mdl.UiContractInfo.out_vec], rcx
    mov rcx, qword [rax + sidecar.CT_CLOB_GP]
    mov qword [r13 + mdl.UiContractInfo.clob_gp], rcx
    mov rcx, qword [rax + sidecar.CT_CLOB_VEC]
    mov qword [r13 + mdl.UiContractInfo.clob_vec], rcx
    mov rcx, qword [rax + sidecar.CT_STACK_MAX]
    mov qword [r13 + mdl.UiContractInfo.stack_max], rcx
    mov rcx, qword [rax + sidecar.CT_STACK_NET]
    mov qword [r13 + mdl.UiContractInfo.stack_net], rcx
    mov rcx, qword [rax + sidecar.CT_REQ_TIER]
    mov qword [r13 + mdl.UiContractInfo.req_tier], rcx
    mov eax, 1
    pop r13
    pop r12
    pop rbx
    ret
.lgc_none:
    mov dword [r13 + mdl.UiContractInfo.check_status], mdl.CSTAT_NO_CONTRACT
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

// live_seek_time(rdi=LiveModel*, rsi=target_tick, rdx=UiCursor*) -> rax=0 ok, <0 err
live_seek_time:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    cmp dword [rbx + LiveModel.has_ktr], 0
    je .lst_err

    mov rdi, qword [rbx + LiveModel.kidx]
    mov rsi, qword [rbx + LiveModel.ktr]
    mov edx, 0xFFFFFFFF
    mov rcx, r12
    mov r8, qword [rbx + LiveModel.ev_cache_buf]
    mov r9, rsp
    call idx.kidx_seek_time
    test rax, rax
    js .lst_err

    mov rdi, rbx
    mov rsi, qword [rsp + idx.KidxPos.chunk_id]
    mov rdx, qword [rsp + idx.KidxPos.ev_idx]
    call live_load_event_block
    test rax, rax
    js .lst_err

    shl rax, 6
    mov r8, qword [rbx + LiveModel.ev_cache_buf]
    add r8, rax
    mov rax, qword [r8 + ev.KtrEvent.local_tick]
    mov qword [r13 + mdl.UiCursor.cursor_time], rax
    mov qword [rbx + LiveModel.cur_tick], rax
    mov rax, qword [r8 + ev.KtrEvent.source_seq]
    mov qword [r13 + mdl.UiCursor.cursor_seq], rax
    mov qword [rbx + LiveModel.cur_seq], rax
    mov rax, qword [r8 + ev.KtrEvent.pc]
    mov qword [r13 + mdl.UiCursor.cursor_pc], rax
    mov rax, qword [r8 + ev.KtrEvent.addr]
    mov qword [r13 + mdl.UiCursor.cursor_addr], rax
    inc qword [r13 + mdl.UiCursor.cursor_gen]
    xor eax, eax
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret
.lst_err:
    mov rax, -1
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

// live_seek_seq(rdi=LiveModel*, rsi=target_seq, rdx=UiCursor*) -> rax=0 ok, <0 err
live_seek_seq:
    push rbx
    push r12
    push r13
    sub rsp, 72
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    mov rdi, rbx
    mov rsi, r12
    mov rdx, rsp
    call live_get_event_row
    test eax, eax
    jz .lss_err

    mov rax, qword [rsp + ev.KtrEvent.local_tick]
    mov qword [r13 + mdl.UiCursor.cursor_time], rax
    mov qword [rbx + LiveModel.cur_tick], rax
    mov rax, qword [rsp + ev.KtrEvent.source_seq]
    mov qword [r13 + mdl.UiCursor.cursor_seq], rax
    mov qword [rbx + LiveModel.cur_seq], rax
    mov rax, qword [rsp + ev.KtrEvent.pc]
    mov qword [r13 + mdl.UiCursor.cursor_pc], rax
    mov rax, qword [rsp + ev.KtrEvent.addr]
    mov qword [r13 + mdl.UiCursor.cursor_addr], rax
    inc qword [r13 + mdl.UiCursor.cursor_gen]
    xor eax, eax
    add rsp, 72
    pop r13
    pop r12
    pop rbx
    ret
.lss_err:
    mov rax, -1
    add rsp, 72
    pop r13
    pop r12
    pop rbx
    ret

// ---- Live TUI ':' Command Handlers ----

live_cmd_si:
    mov rax, qword [rdi + tui.TuiApp.model_ctx]
    mov dword [rax + LiveModel.pending_action], LIVE_ACT_STEP
    mov qword [rax + LiveModel.pending_arg], 1
    lea rsi, [rel s_lst_si]
    mov edx, 11
    call tui.tui_set_status
    xor eax, eax
    ret

live_cmd_c:
    mov rax, qword [rdi + tui.TuiApp.model_ctx]
    mov dword [rax + LiveModel.pending_action], LIVE_ACT_CONT
    mov qword [rax + LiveModel.pending_arg], 0
    lea rsi, [rel s_lst_c]
    mov edx, 13
    call tui.tui_set_status
    xor eax, eax
    ret

live_cmd_b:
    push rbx
    mov rbx, rdi
    mov rdi, rsi
    mov rsi, rdx
    call tui.tui_parse_u64
    test rdx, rdx
    jz .lcb_bad
    mov r8, qword [rbx + tui.TuiApp.model_ctx]
    mov dword [r8 + LiveModel.pending_action], LIVE_ACT_BREAK
    mov qword [r8 + LiveModel.pending_arg], rax
    mov rdi, rbx
    lea rsi, [rel s_lst_b]
    mov edx, 21
    call tui.tui_set_status
    xor eax, eax
    pop rbx
    ret
.lcb_bad:
    mov rdi, rbx
    lea rsi, [rel s_lst_badarg]
    mov edx, 12
    call tui.tui_set_status
    mov rax, -1
    pop rbx
    ret

live_cmd_bd:
    push rbx
    mov rbx, rdi
    mov rdi, rsi
    mov rsi, rdx
    call tui.tui_parse_u64
    test rdx, rdx
    jz .lcbd_bad
    mov r8, qword [rbx + tui.TuiApp.model_ctx]
    mov dword [r8 + LiveModel.pending_action], LIVE_ACT_DEL_BP
    mov qword [r8 + LiveModel.pending_arg], rax
    mov rdi, rbx
    lea rsi, [rel s_lst_bd]
    mov edx, 22
    call tui.tui_set_status
    xor eax, eax
    pop rbx
    ret
.lcbd_bad:
    mov rdi, rbx
    lea rsi, [rel s_lst_badarg]
    mov edx, 12
    call tui.tui_set_status
    mov rax, -1
    pop rbx
    ret

live_cmd_rsi:
    mov rax, qword [rdi + tui.TuiApp.model_ctx]
    mov dword [rax + LiveModel.pending_action], LIVE_ACT_RSTEP
    mov qword [rax + LiveModel.pending_arg], 1
    lea rsi, [rel s_lst_rsi]
    mov edx, 19
    call tui.tui_set_status
    xor eax, eax
    ret

live_cmd_rc:
    mov rax, qword [rdi + tui.TuiApp.model_ctx]
    mov dword [rax + LiveModel.pending_action], LIVE_ACT_RCONT
    mov qword [rax + LiveModel.pending_arg], 0
    lea rsi, [rel s_lst_rc]
    mov edx, 21
    call tui.tui_set_status
    xor eax, eax
    ret

live_cmd_mem:
    push rbx
    mov rbx, rdi
    mov rdi, rsi
    mov rsi, rdx
    call tui.tui_parse_u64
    test rdx, rdx
    jz .lcm_bad
    mov qword [rbx + tui.TuiApp.mem_base], rax
    mov r8, qword [rbx + tui.TuiApp.model_ctx]
    mov dword [r8 + LiveModel.pending_action], LIVE_ACT_MEM
    mov qword [r8 + LiveModel.pending_arg], rax
    xor eax, eax
    pop rbx
    ret
.lcm_bad:
    mov rdi, rbx
    lea rsi, [rel s_lst_badarg]
    mov edx, 12
    call tui.tui_set_status
    mov rax, -1
    pop rbx
    ret

end
