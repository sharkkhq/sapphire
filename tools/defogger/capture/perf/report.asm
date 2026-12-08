// tools/defogger/capture/perf/report.asm — Layer 2: Perf KTR Attribution & Report Engine
// Maps sample IPs to source lines (.defogger), annotated x86 disassembly, IBS cache-miss/latency,
// LBR mispredict rates, and hottest basic blocks reconstructed from LBR stacks.
// Dependencies: event.asm, trace/format.asm, trace/reader.asm, provenance/sidecar.asm,
//               arch/x86/{types,tables,decode,format}.asm, platform/linux/io.asm, perf/abi.asm
// Regions: rodata, text

import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/trace/reader.asm" as rdr
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/arch/x86/types.asm" as t
import "defogger/arch/x86/decode.asm" as x86d
import "defogger/arch/x86/format.asm" as x86f
import "defogger/capture/perf/out.asm" as pout
import "defogger/capture/perf/abi.asm" as pabi

if_arch x86
    bits 64
end

REP_MAX_PCS   = 512
REP_MAX_LINES = 256
REP_MAX_BBS   = 256

// Per-PC attribution bucket (80 bytes)
struct PerfPcEntry
    pc:               u64
    pmc_samples:      u64
    ibs_ops:          u64
    ibs_dc_miss:      u64
    ibs_l3_dram:      u64
    ibs_load_lat_sum: u64
    ibs_load_lat_cnt: u64
    lbr_branches:     u64
    lbr_mispreds:     u64
    file_id:          u32
    line:             u32
end
assert PerfPcEntry.SIZE == 80

// Per-Source-Line attribution bucket (72 bytes)
struct PerfLineEntry
    file_id:          u32
    line:             u32
    pmc_samples:      u64
    ibs_ops:          u64
    ibs_dc_miss:      u64
    ibs_l3_dram:      u64
    ibs_load_lat_sum: u64
    ibs_load_lat_cnt: u64
    lbr_branches:     u64
    lbr_mispreds:     u64
end
assert PerfLineEntry.SIZE == 72

// Reconstructed LBR basic block entry (32 bytes)
struct PerfBbEntry
    start_ip: u64
    end_ip:   u64
    hits:     u64
    mispreds: u64
end
assert PerfBbEntry.SIZE == 32

// Caller-owned report workspace (~68 KiB)
struct PerfReportState
    dfg_view:        u64       // DefoggerView* (or 0)
    bin_buf:          u64       // target binary bytes* (or 0)
    bin_size:         u64
    image_org:        u64       // default 0x400000 or sidecar.image_org
    total_pmc:        u64
    total_ibs_op:     u64
    total_ibs_fet:    u64
    total_lbr:        u64
    total_lbr_misp:   u64
    total_loss:       u64
    total_cal:        u64
    last_lbr_seq:     u64
    last_lbr_from:    u64
    last_lbr_to:      u64
    last_lbr_misp:    u64
    has_last_lbr:     u32
    pc_count:         u32
    line_count:       u32
    bb_count:         u32
    has_load_bias:    u32
    thread_count:     u32
    load_base:        u64
    load_bias:        u64
    tids:             u32[16]   // unique TIDs observed in samples
    // Counter summary (9 * 40 bytes = 360 bytes)
    // Each: present(8), raw(8), enabled(8), running(8), scaled(8)
    cnt_data:         u8[360]
    pcs:              u8[40960] // 512 * 80
    lines:            u8[18432] // 256 * 72
    bbs:              u8[8192]  // 256 * 32
end

if_arch x86_64
    contract perf_report_run
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1024
        stack_net 0
    end
end

region rodata, align=8
s_rep_hdr:       byte "=== defogger-perf report ===\n", 0
s_rep_evid:      byte "[EVIDENCE] PMC overflow: SAMPLED (arbitrary skid); IBS Op: SAMPLED (tagged-op RIP); LbrExtV2: SAMPLED (16-deep taken branches)\n", 0
s_rep_totals:    byte "Events: pmc_samples=", 0
s_rep_ibs_op:    byte " ibs_op=", 0
s_rep_ibs_fet:   byte " ibs_fetch=", 0
s_rep_lbr:       byte " lbr_entries=", 0
s_rep_loss:      byte " lost=", 0
s_rep_cal:       byte " clock_cal_pairs=", 0
s_rep_threads:   byte " threads=", 0
s_rep_bias:      byte "Load bias: ", 0
s_rep_base:      byte " (base=", 0
s_rep_rparen:    byte ")\n", 0
s_rep_cnt_hdr:   byte "\n-- PMC Counters (AMD Family 19h Zen 4) --\n", 0
s_rep_ipc:       byte "IPC estimate: ", 0
s_rep_dot:       byte ".", 0
s_rep_mux_note:  byte " [MULTIPLEXED/SCALED — not exact]", 0
s_rep_exact_note: byte " [EXACT: 100% running]", 0
s_rep_raw:       byte "  raw=", 0
s_rep_en:        byte " enabled_ns=", 0
s_rep_rn:        byte " running_ns=", 0
s_rep_scaled:    byte " scaled=", 0
s_rep_line_hdr:  byte "\n-- Per-Source-Line Attribution (top 15) --\n", 0
s_rep_line_cols: byte "source:line  pmc  ibs_op  dc_miss  l3_dram  avg_lat  lbr_br  lbr_misp  misp%\n", 0
s_rep_dis_hdr:   byte "\n-- Annotated Disassembly (top 15 instructions) --\n", 0
s_rep_bb_hdr:    byte "\n-- Hottest Basic Blocks (reconstructed from LBR stacks, top 10) --\n", 0
s_rep_sp:        byte "  ", 0
s_rep_colon:     byte ":", 0
s_rep_arrow:     byte " .. ", 0
s_rep_hits:      byte "  hits=", 0
s_rep_misp:      byte " misp=", 0
s_rep_pct:       byte "%", 0
s_rep_smp:       byte "  smp=", 0
s_rep_dc:        byte " dc_miss=", 0
s_rep_l3:        byte " l3_dram=", 0
s_rep_lat:       byte " avg_lat=", 0
s_rep_br:        byte " lbr_misp=", 0
s_rep_slash:     byte "/", 0
s_rep_unk_src:   byte "<unknown>:0", 0
s_rep_no_bin:    byte "<no binary>", 0

s_rcnt_0: byte "cycles          ", 0
s_rcnt_1: byte "instructions    ", 0
s_rcnt_2: byte "branches        ", 0
s_rcnt_3: byte "branch-misses   ", 0
s_rcnt_4: byte "l1d-miss(0xFF60)", 0
s_rcnt_5: byte "l2-miss (0x0964)", 0
s_rcnt_6: byte "l3-dram (0x0844)", 0
s_rcnt_7: byte "stall-fe(0x00A9)", 0
s_rcnt_8: byte "stall-be(0xF7AE)", 0

align 8
rep_cnt_names:
    qword s_rcnt_0, s_rcnt_1, s_rcnt_2, s_rcnt_3, s_rcnt_4
    qword s_rcnt_5, s_rcnt_6, s_rcnt_7, s_rcnt_8
end

region text, align=16
if_arch x86_64
    // Internal helper: find or insert PC in st->pcs[] -> rax = PerfPcEntry* or 0 if full
    contract rep_get_pc
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    rep_get_pc:
        mov ecx, dword [rdi + PerfReportState.pc_count]
        lea r8, [rdi + PerfReportState.pcs]
        xor edx, edx
    .gp_lp:
        cmp edx, ecx
        jae .gp_add
        cmp qword [r8 + PerfPcEntry.pc], rsi
        je .gp_found
        add r8, PerfPcEntry.SIZE
        inc edx
        jmp .gp_lp
    .gp_found:
        mov rax, r8
        ret
    .gp_add:
        cmp ecx, REP_MAX_PCS
        jae .gp_full
        // Zero new slot (80 bytes = 10 qwords)
        xor eax, eax
        mov r9d, 10
        mov rdx, r8
    .gp_z:
        mov qword [rdx], rax
        add rdx, 8
        dec r9d
        jnz .gp_z
        mov qword [r8 + PerfPcEntry.pc], rsi
        mov dword [r8 + PerfPcEntry.file_id], sidecar.DFG_NONE
        inc dword [rdi + PerfReportState.pc_count]
        mov rax, r8
        ret
    .gp_full:
        xor eax, eax
        ret

    // Internal helper: find or insert (start_ip, end_ip) in st->bbs[] -> rax = PerfBbEntry* or 0
    contract rep_get_bb
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    rep_get_bb:
        mov ecx, dword [rdi + PerfReportState.bb_count]
        lea r8, [rdi + PerfReportState.bbs]
        xor r9d, r9d
    .gb_lp:
        cmp r9d, ecx
        jae .gb_add
        cmp qword [r8 + PerfBbEntry.start_ip], rsi
        jne .gb_next
        cmp qword [r8 + PerfBbEntry.end_ip], rdx
        je .gb_found
    .gb_next:
        add r8, PerfBbEntry.SIZE
        inc r9d
        jmp .gb_lp
    .gb_found:
        mov rax, r8
        ret
    .gb_add:
        cmp ecx, REP_MAX_BBS
        jae .gb_full
        mov qword [r8 + PerfBbEntry.start_ip], rsi
        mov qword [r8 + PerfBbEntry.end_ip], rdx
        mov qword [r8 + PerfBbEntry.hits], 0
        mov qword [r8 + PerfBbEntry.mispreds], 0
        inc dword [rdi + PerfReportState.bb_count]
        mov rax, r8
        ret
    .gb_full:
        xor eax, eax
        ret

    // Internal helper: find or insert (file_id, line) in st->lines[] -> rax = PerfLineEntry* or 0
    contract rep_get_line
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    rep_get_line:
        mov ecx, dword [rdi + PerfReportState.line_count]
        lea r8, [rdi + PerfReportState.lines]
        xor r9d, r9d
    .gl_lp:
        cmp r9d, ecx
        jae .gl_add
        cmp dword [r8 + PerfLineEntry.file_id], esi
        jne .gl_next
        cmp dword [r8 + PerfLineEntry.line], edx
        je .gl_found
    .gl_next:
        add r8, PerfLineEntry.SIZE
        inc r9d
        jmp .gl_lp
    .gl_found:
        mov rax, r8
        ret
    .gl_add:
        cmp ecx, REP_MAX_LINES
        jae .gl_full
        xor eax, eax
        mov r9d, 9                      // 72 bytes = 9 qwords
        mov rcx, r8
    .gl_z:
        mov qword [rcx], rax
        add rcx, 8
        dec r9d
        jnz .gl_z
        mov dword [r8 + PerfLineEntry.file_id], esi
        mov dword [r8 + PerfLineEntry.line], edx
        inc dword [rdi + PerfReportState.line_count]
        mov rax, r8
        ret
    .gl_full:
        xor eax, eax
        ret

    // Internal helper: record unique TID in st->tids[]
    contract rep_record_tid
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    rep_record_tid:
        test esi, esi
        jz .rt_done
        mov ecx, dword [rdi + PerfReportState.thread_count]
        xor edx, edx
    .rt_lp:
        cmp edx, ecx
        jae .rt_add
        cmp dword [rdi + PerfReportState.tids + rdx * 4], esi
        je .rt_done
        inc edx
        jmp .rt_lp
    .rt_add:
        cmp ecx, pabi.PERF_MAX_THREADS
        jae .rt_done
        mov dword [rdi + PerfReportState.tids + rcx * 4], esi
        inc dword [rdi + PerfReportState.thread_count]
    .rt_done:
        ret

    // Internal helper: score of PerfPcEntry* (rdi) -> rax = pmc + ibs_ops + lbr_branches
    contract rep_pc_score
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    rep_pc_score:
        mov rax, qword [rdi + PerfPcEntry.pmc_samples]
        add rax, qword [rdi + PerfPcEntry.ibs_ops]
        add rax, qword [rdi + PerfPcEntry.lbr_branches]
        ret

    // Internal helper: score of PerfLineEntry* (rdi) -> rax
    contract rep_line_score
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    rep_line_score:
        mov rax, qword [rdi + PerfLineEntry.pmc_samples]
        add rax, qword [rdi + PerfLineEntry.ibs_ops]
        add rax, qword [rdi + PerfLineEntry.lbr_branches]
        ret

    // Internal helper: print file:line from dfg_view (rdi=DefoggerView*, rsi=file_id, rdx=line)
    contract rep_print_src_loc
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    rep_print_src_loc:
        push rbx
        push r12
        sub rsp, 24
        mov rbx, rdx                    // line
        test rdi, rdi
        jz .psl_unk
        cmp esi, sidecar.DFG_NONE
        je .psl_unk
        mov rax, qword [rdi + sidecar.DefoggerView.files_cnt]
        cmp rsi, rax
        jae .psl_unk

        // File entry at files_ptr + file_id * 48; path_str at offset 0
        imul rax, rsi, sidecar.DFG_FILE_SZ
        add rax, qword [rdi + sidecar.DefoggerView.files_ptr]
        mov esi, dword [rax]            // path_str offset
        call sidecar.get_string
        test rax, rax
        jz .psl_unk
        mov rdi, rax
        call pout.out_cstr
        lea rdi, [s_rep_colon]
        call pout.out_cstr
        mov rdi, rbx
        call pout.out_dec64
        jmp .psl_ret
    .psl_unk:
        lea rdi, [s_rep_unk_src]
        call pout.out_cstr
    .psl_ret:
        add rsp, 24
        pop r12
        pop rbx
        ret

    // perf_report_run(rdi=PerfReportState*, rsi=KtrReader*, rdx=ev_buf, rcx=ev_cap) -> rax=0 or <0
    // Caller must pre-zero PerfReportState and optionally set dfg_view, bin_buf, bin_size, image_org.
    perf_report_run:
        push rbx
        push r12
        push r13
        push r14
        push r15
        push rbp
        sub rsp, 440                    // [rsp+0..96): KtrChunkHeader, [rsp+96..128): X86DecodeCtx, [rsp+128..320): X86Insn, [rsp+320..416): disasm_buf, [rsp+416]: ev_buf, [rsp+424]: ev_cap, [rsp+432]: item_cnt

        mov r12, rdi                    // PerfReportState*
        mov r13, rsi                    // KtrReader*
        mov qword [rsp + 416], rdx      // ev_buf
        mov qword [rsp + 424], rcx      // ev_cap

        // Default image_org = 0x400000 only if no dfg_view was provided
        cmp qword [r12 + PerfReportState.dfg_view], 0
        jne .rr_org_ok
        cmp qword [r12 + PerfReportState.image_org], 0
        jne .rr_org_ok
        mov qword [r12 + PerfReportState.image_org], 0x400000
    .rr_org_ok:

        // Reset reader cursor to first chunk
        mov qword [r13 + rdr.KtrReader.cur_offset], fmt.KtrFileHeader.SIZE

    .rr_chunk_lp:
        mov rdi, r13
        mov rsi, rsp
        mov rdx, qword [rsp + 416]
        mov rcx, qword [rsp + 424]
        call rdr.ktr_reader_next_chunk
        cmp rax, fmt.KTR_ERR_EOF
        je .rr_aggregate
        test rax, rax
        js .rr_err

        movzx eax, word [rsp + fmt.KtrChunkHeader.kind]
        cmp eax, fmt.KTR_CHUNK_PROVENANCE
        je .rr_prov_chunk
        cmp eax, fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .rr_chunk_lp
        jmp .rr_ev_chunk

    .rr_prov_chunk:
        cmp qword [rsp + fmt.KtrChunkHeader.stored_bytes], pabi.PerfLoadBiasRec.SIZE
        jb .rr_chunk_lp
        mov rax, qword [r13 + rdr.KtrReader.scratch_buf]
        cmp dword [rax + pabi.PerfLoadBiasRec.magic], pabi.PERF_LOAD_BIAS_MAGIC
        jne .rr_chunk_lp
        mov rcx, qword [rax + pabi.PerfLoadBiasRec.load_base]
        test rcx, rcx
        jz .rr_chunk_lp
        mov qword [r12 + PerfReportState.load_base], rcx
        mov dword [r12 + PerfReportState.has_load_bias], 1
        jmp .rr_chunk_lp

    .rr_ev_chunk:

        mov eax, dword [rsp + fmt.KtrChunkHeader.item_count]
        mov qword [rsp + 432], rax
        xor r14d, r14d
        mov r15, qword [rsp + 416]      // KtrEvent*

    .rr_ev_lp:
        cmp r14, qword [rsp + 432]
        jae .rr_chunk_lp

        movzx eax, word [r15 + ev.KtrEvent.kind]
        cmp eax, pabi.EVT_PERF_COUNTER
        je .rr_ev_cnt
        cmp eax, ev.EVT_PERF_SAMPLE
        je .rr_ev_pmc
        cmp eax, pabi.EVT_PERF_IBS_OP
        je .rr_ev_ibs_op
        cmp eax, pabi.EVT_PERF_IBS_FETCH
        je .rr_ev_ibs_fet
        cmp eax, pabi.EVT_PERF_LBR
        je .rr_ev_lbr
        cmp eax, ev.EVT_LOSS
        je .rr_ev_loss
        cmp eax, ev.EVT_CLOCK_CAL
        je .rr_ev_cal
        jmp .rr_ev_next

    .rr_ev_cnt:
        mov rcx, qword [r15 + ev.KtrEvent.pc]       // counter_id
        cmp rcx, pabi.PERF_CNT_MAX
        jae .rr_ev_next
        imul rbx, rcx, 40
        lea rbx, [r12 + PerfReportState.cnt_data + rbx]
        mov qword [rbx + 0], 1                      // present
        mov rax, qword [r15 + ev.KtrEvent.addr]     // raw
        mov qword [rbx + 8], rax
        mov r8, qword [r15 + ev.KtrEvent.value]     // enabled
        mov qword [rbx + 16], r8
        mov r9, qword [r15 + ev.KtrEvent.aux]       // running
        mov qword [rbx + 24], r9
        // Compute scaled = (running < enabled && running > 0) ? (raw * enabled / running) : raw
        cmp r9, r8
        jae .rr_cnt_exact
        test r9, r9
        jz .rr_cnt_zero
        mul r8
        div r9
        mov qword [rbx + 32], rax
        jmp .rr_ev_next
    .rr_cnt_zero:
        mov qword [rbx + 32], 0
        jmp .rr_ev_next
    .rr_cnt_exact:
        mov qword [rbx + 32], rax
        jmp .rr_ev_next

    .rr_ev_pmc:
        inc qword [r12 + PerfReportState.total_pmc]
        mov rdi, r12
        mov esi, dword [r15 + ev.KtrEvent.actor_id]
        call rep_record_tid
        mov rdi, r12
        mov rsi, qword [r15 + ev.KtrEvent.pc]
        call rep_get_pc
        test rax, rax
        jz .rr_ev_next
        inc qword [rax + PerfPcEntry.pmc_samples]
        jmp .rr_ev_next

    .rr_ev_ibs_op:
        inc qword [r12 + PerfReportState.total_ibs_op]
        mov rdi, r12
        mov esi, dword [r15 + ev.KtrEvent.actor_id]
        call rep_record_tid
        mov rdi, r12
        mov rsi, qword [r15 + ev.KtrEvent.pc]
        call rep_get_pc
        test rax, rax
        jz .rr_ev_next
        mov rbx, rax
        inc qword [rbx + PerfPcEntry.ibs_ops]

        mov r8, qword [r15 + ev.KtrEvent.value]     // IBS_OP_DATA3
        test r8, pabi.IBS_OP_DATA3_DC_MISS
        jz .rr_ibs_chk_ld
        inc qword [rbx + PerfPcEntry.ibs_dc_miss]
        // Check L3/DRAM miss: DATA3.L2_MISS (bit 20) OR DATA2.data_src >= 2
        mov r9, qword [r15 + ev.KtrEvent.aux]
        shr r9, 40
        and r9d, 0x1F
        test r8, pabi.IBS_OP_DATA3_L2_MISS
        jnz .rr_ibs_l3
        cmp r9d, 2
        jb .rr_ibs_lat
    .rr_ibs_l3:
        inc qword [rbx + PerfPcEntry.ibs_l3_dram]
    .rr_ibs_lat:
        // DC miss latency = bits 32..47 of IBS_OP_DATA3
        mov rax, r8
        shr rax, 32
        and eax, 0xFFFF
        test eax, eax
        jz .rr_ev_next
        add qword [rbx + PerfPcEntry.ibs_load_lat_sum], rax
        inc qword [rbx + PerfPcEntry.ibs_load_lat_cnt]
        jmp .rr_ev_next

    .rr_ibs_chk_ld:
        // If load op without DC miss, record comp_to_ret latency if nonzero
        test r8, pabi.IBS_OP_DATA3_LD_OP
        jz .rr_ev_next
        mov rax, qword [r15 + ev.KtrEvent.aux]
        and eax, 0xFFFF
        test eax, eax
        jz .rr_ev_next
        add qword [rbx + PerfPcEntry.ibs_load_lat_sum], rax
        inc qword [rbx + PerfPcEntry.ibs_load_lat_cnt]
        jmp .rr_ev_next

    .rr_ev_ibs_fet:
        inc qword [r12 + PerfReportState.total_ibs_fet]
        jmp .rr_ev_next

    .rr_ev_lbr:
        inc qword [r12 + PerfReportState.total_lbr]
        mov rdi, r12
        mov rsi, qword [r15 + ev.KtrEvent.pc]       // from_ip
        call rep_get_pc
        test rax, rax
        jz .rr_lbr_bb
        inc qword [rax + PerfPcEntry.lbr_branches]
        test qword [r15 + ev.KtrEvent.value], pabi.LBR_FLAG_MISPRED
        jz .rr_lbr_bb
        inc qword [rax + PerfPcEntry.lbr_mispreds]
        inc qword [r12 + PerfReportState.total_lbr_misp]

    .rr_lbr_bb:
        // Reconstruct basic blocks from consecutive LBR entries in same sample (sample_seq = aux >> 32).
        // Linux LBR is newest-first: previous entry (newer) has from_ip = BB end; current entry (older) has to_ip = BB start!
        mov r8, qword [r15 + ev.KtrEvent.aux]
        shr r8, 32                                  // cur sample_seq
        cmp dword [r12 + PerfReportState.has_last_lbr], 0
        je .rr_lbr_save
        cmp r8, qword [r12 + PerfReportState.last_lbr_seq]
        jne .rr_lbr_save

        // BB = [cur.to_ip .. last.from_ip]
        mov rsi, qword [r15 + ev.KtrEvent.addr]     // cur.to_ip (start)
        mov rdx, qword [r12 + PerfReportState.last_lbr_from] // last.from_ip (end)
        cmp rsi, rdx
        ja .rr_lbr_save
        mov rax, rdx
        sub rax, rsi
        cmp rax, 65536
        ja .rr_lbr_save

        mov rdi, r12
        call rep_get_bb
        test rax, rax
        jz .rr_lbr_save
        inc qword [rax + PerfBbEntry.hits]
        cmp qword [r12 + PerfReportState.last_lbr_misp], 0
        je .rr_lbr_save
        inc qword [rax + PerfBbEntry.mispreds]

    .rr_lbr_save:
        mov r8, qword [r15 + ev.KtrEvent.aux]
        shr r8, 32
        mov dword [r12 + PerfReportState.has_last_lbr], 1
        mov qword [r12 + PerfReportState.last_lbr_seq], r8
        mov rax, qword [r15 + ev.KtrEvent.pc]
        mov qword [r12 + PerfReportState.last_lbr_from], rax
        mov rax, qword [r15 + ev.KtrEvent.addr]
        mov qword [r12 + PerfReportState.last_lbr_to], rax
        xor eax, eax
        test qword [r15 + ev.KtrEvent.value], pabi.LBR_FLAG_MISPRED
        jz .rr_lbr_ms
        mov eax, 1
    .rr_lbr_ms:
        mov qword [r12 + PerfReportState.last_lbr_misp], rax
        jmp .rr_ev_next

    .rr_ev_loss:
        mov rax, qword [r15 + ev.KtrEvent.value]
        add qword [r12 + PerfReportState.total_loss], rax
        jmp .rr_ev_next

    .rr_ev_cal:
        inc qword [r12 + PerfReportState.total_cal]

    .rr_ev_next:
        add r15, ev.KtrEvent.SIZE
        inc r14
        jmp .rr_ev_lp

    // ---- Compute load_bias, resolve PCs to .defogger source lines and build per-line aggregates ----
    .rr_aggregate:
        mov qword [r12 + PerfReportState.load_bias], 0
        cmp dword [r12 + PerfReportState.has_load_bias], 0
        je .rr_bias_done
        mov rax, qword [r12 + PerfReportState.load_base]
        mov rcx, qword [r12 + PerfReportState.image_org]
        cmp rax, rcx
        jb .rr_bias_done
        sub rax, rcx
        mov qword [r12 + PerfReportState.load_bias], rax
    .rr_bias_done:
        mov rbp, qword [r12 + PerfReportState.dfg_view]
        xor r14d, r14d
        mov r15d, dword [r12 + PerfReportState.pc_count]
    .rr_res_lp:
        cmp r14d, r15d
        jae .rr_sort_pcs

        imul rbx, r14, PerfPcEntry.SIZE
        lea rbx, [r12 + PerfReportState.pcs + rbx]
        test rbp, rbp
        jz .rr_res_next

        mov rdi, rbp
        xor esi, esi                    // section_id = 0 (raw/flat ELF)
        mov rdx, qword [rbx + PerfPcEntry.pc]
        mov rcx, qword [r12 + PerfReportState.load_bias]
        cmp rdx, rcx
        jb .rr_res_next
        sub rdx, rcx                    // static_pc = runtime_pc - load_bias
        call sidecar.addr_to_range
        test rax, rax
        jz .rr_res_next

        mov esi, dword [rax + sidecar.RNG_FILE_ID]
        mov edx, dword [rax + sidecar.RNG_LINE]
        mov dword [rbx + PerfPcEntry.file_id], esi
        mov dword [rbx + PerfPcEntry.line], edx

        // Aggregate into per-line table
        mov rdi, r12
        call rep_get_line
        test rax, rax
        jz .rr_res_next
        mov rcx, qword [rbx + PerfPcEntry.pmc_samples]
        add qword [rax + PerfLineEntry.pmc_samples], rcx
        mov rcx, qword [rbx + PerfPcEntry.ibs_ops]
        add qword [rax + PerfLineEntry.ibs_ops], rcx
        mov rcx, qword [rbx + PerfPcEntry.ibs_dc_miss]
        add qword [rax + PerfLineEntry.ibs_dc_miss], rcx
        mov rcx, qword [rbx + PerfPcEntry.ibs_l3_dram]
        add qword [rax + PerfLineEntry.ibs_l3_dram], rcx
        mov rcx, qword [rbx + PerfPcEntry.ibs_load_lat_sum]
        add qword [rax + PerfLineEntry.ibs_load_lat_sum], rcx
        mov rcx, qword [rbx + PerfPcEntry.ibs_load_lat_cnt]
        add qword [rax + PerfLineEntry.ibs_load_lat_cnt], rcx
        mov rcx, qword [rbx + PerfPcEntry.lbr_branches]
        add qword [rax + PerfLineEntry.lbr_branches], rcx
        mov rcx, qword [rbx + PerfPcEntry.lbr_mispreds]
        add qword [rax + PerfLineEntry.lbr_mispreds], rcx

    .rr_res_next:
        inc r14d
        jmp .rr_res_lp

    // ---- Deterministic insertion sort of pcs[] descending by score (tie-break pc asc) ----
    .rr_sort_pcs:
        mov r15d, dword [r12 + PerfReportState.pc_count]
        cmp r15d, 2
        jb .rr_sort_lines
        mov r14d, 1
    .sp_outer:
        cmp r14d, r15d
        jae .rr_sort_lines
        mov ebx, r14d
    .sp_inner:
        test ebx, ebx
        jz .sp_next
        imul r8, rbx, PerfPcEntry.SIZE
        lea r8, [r12 + PerfReportState.pcs + r8]        // cur
        lea r9, [r8 - PerfPcEntry.SIZE]                 // prev
        mov rdi, r8
        call rep_pc_score
        mov r10, rax                                    // cur_score
        mov rdi, r9
        call rep_pc_score                               // prev_score
        cmp r10, rax
        ja .sp_swap
        jb .sp_next
        // Tie-break by PC ascending
        mov r10, qword [r8 + PerfPcEntry.pc]
        cmp r10, qword [r9 + PerfPcEntry.pc]
        jae .sp_next
    .sp_swap:
        // Swap 10 qwords between r8 and r9
        xor ecx, ecx
    .sp_swlp:
        cmp ecx, 10
        jae .sp_swdone
        mov rax, qword [r8 + rcx * 8]
        mov rdx, qword [r9 + rcx * 8]
        mov qword [r8 + rcx * 8], rdx
        mov qword [r9 + rcx * 8], rax
        inc ecx
        jmp .sp_swlp
    .sp_swdone:
        dec ebx
        jmp .sp_inner
    .sp_next:
        inc r14d
        jmp .sp_outer

    // ---- Deterministic insertion sort of lines[] descending by score ----
    .rr_sort_lines:
        mov r15d, dword [r12 + PerfReportState.line_count]
        cmp r15d, 2
        jb .rr_sort_bbs
        mov r14d, 1
    .sl_outer:
        cmp r14d, r15d
        jae .rr_sort_bbs
        mov ebx, r14d
    .sl_inner:
        test ebx, ebx
        jz .sl_next
        imul r8, rbx, PerfLineEntry.SIZE
        lea r8, [r12 + PerfReportState.lines + r8]
        lea r9, [r8 - PerfLineEntry.SIZE]
        mov rdi, r8
        call rep_line_score
        mov r10, rax
        mov rdi, r9
        call rep_line_score
        cmp r10, rax
        ja .sl_swap
        jb .sl_next
        mov eax, dword [r8 + PerfLineEntry.line]
        cmp eax, dword [r9 + PerfLineEntry.line]
        jae .sl_next
    .sl_swap:
        xor ecx, ecx
    .sl_swlp:
        cmp ecx, 9
        jae .sl_swdone
        mov rax, qword [r8 + rcx * 8]
        mov rdx, qword [r9 + rcx * 8]
        mov qword [r8 + rcx * 8], rdx
        mov qword [r9 + rcx * 8], rax
        inc ecx
        jmp .sl_swlp
    .sl_swdone:
        dec ebx
        jmp .sl_inner
    .sl_next:
        inc r14d
        jmp .sl_outer

    // ---- Deterministic insertion sort of bbs[] descending by hits ----
    .rr_sort_bbs:
        mov r15d, dword [r12 + PerfReportState.bb_count]
        cmp r15d, 2
        jb .rr_print
        mov r14d, 1
    .sb_outer:
        cmp r14d, r15d
        jae .rr_print
        mov ebx, r14d
    .sb_inner:
        test ebx, ebx
        jz .sb_next
        imul r8, rbx, PerfBbEntry.SIZE
        lea r8, [r12 + PerfReportState.bbs + r8]
        lea r9, [r8 - PerfBbEntry.SIZE]
        mov rax, qword [r8 + PerfBbEntry.hits]
        cmp rax, qword [r9 + PerfBbEntry.hits]
        ja .sb_swap
        jb .sb_next
        mov rax, qword [r8 + PerfBbEntry.start_ip]
        cmp rax, qword [r9 + PerfBbEntry.start_ip]
        jae .sb_next
    .sb_swap:
        xor ecx, ecx
    .sb_swlp:
        cmp ecx, 4
        jae .sb_swdone
        mov rax, qword [r8 + rcx * 8]
        mov rdx, qword [r9 + rcx * 8]
        mov qword [r8 + rcx * 8], rdx
        mov qword [r9 + rcx * 8], rax
        inc ecx
        jmp .sb_swlp
    .sb_swdone:
        dec ebx
        jmp .sb_inner
    .sb_next:
        inc r14d
        jmp .sb_outer

    // ---- Print Report ----
    .rr_print:
        lea rdi, [s_rep_hdr]
        call pout.out_cstr
        lea rdi, [s_rep_evid]
        call pout.out_cstr

        // Event totals
        lea rdi, [s_rep_totals]
        call pout.out_cstr
        mov rdi, qword [r12 + PerfReportState.total_pmc]
        call pout.out_dec64
        lea rdi, [s_rep_ibs_op]
        call pout.out_cstr
        mov rdi, qword [r12 + PerfReportState.total_ibs_op]
        call pout.out_dec64
        lea rdi, [s_rep_ibs_fet]
        call pout.out_cstr
        mov rdi, qword [r12 + PerfReportState.total_ibs_fet]
        call pout.out_dec64
        lea rdi, [s_rep_lbr]
        call pout.out_cstr
        mov rdi, qword [r12 + PerfReportState.total_lbr]
        call pout.out_dec64
        lea rdi, [s_rep_loss]
        call pout.out_cstr
        mov rdi, qword [r12 + PerfReportState.total_loss]
        call pout.out_dec64
        lea rdi, [s_rep_cal]
        call pout.out_cstr
        mov rdi, qword [r12 + PerfReportState.total_cal]
        call pout.out_dec64
        lea rdi, [s_rep_threads]
        call pout.out_cstr
        mov edi, dword [r12 + PerfReportState.thread_count]
        call pout.out_dec64
        call pout.out_nl

        // Print load bias if present in KTR
        cmp dword [r12 + PerfReportState.has_load_bias], 0
        je .rr_chk_cnt
        lea rdi, [s_rep_bias]
        call pout.out_cstr
        mov rdi, qword [r12 + PerfReportState.load_bias]
        call pout.out_hex64
        lea rdi, [s_rep_base]
        call pout.out_cstr
        mov rdi, qword [r12 + PerfReportState.load_base]
        call pout.out_hex64
        lea rdi, [s_rep_rparen]
        call pout.out_cstr

    .rr_chk_cnt:

        // Counters section (if any counter present)
        cmp qword [r12 + PerfReportState.cnt_data + 0], 0
        je .rr_print_lines

        lea rdi, [s_rep_cnt_hdr]
        call pout.out_cstr
        xor r14d, r14d
    .rr_cnt_lp:
        cmp r14d, pabi.PERF_CNT_MAX
        jae .rr_print_ipc
        imul rbx, r14, 40
        lea rbx, [r12 + PerfReportState.cnt_data + rbx]
        cmp qword [rbx + 0], 0
        je .rr_cnt_next

        lea rax, [rep_cnt_names]
        mov rdi, qword [rax + r14 * 8]
        call pout.out_cstr
        lea rdi, [s_rep_raw]
        call pout.out_cstr
        mov rdi, qword [rbx + 8]
        call pout.out_dec64
        lea rdi, [s_rep_en]
        call pout.out_cstr
        mov rdi, qword [rbx + 16]
        call pout.out_dec64
        lea rdi, [s_rep_rn]
        call pout.out_cstr
        mov rdi, qword [rbx + 24]
        call pout.out_dec64

        mov rax, qword [rbx + 24]
        cmp rax, qword [rbx + 16]
        jae .rr_cnt_ex
        lea rdi, [s_rep_scaled]
        call pout.out_cstr
        mov rdi, qword [rbx + 32]
        call pout.out_dec64
        lea rdi, [s_rep_mux_note]
        call pout.out_cstr
        jmp .rr_cnt_nl
    .rr_cnt_ex:
        lea rdi, [s_rep_exact_note]
        call pout.out_cstr
    .rr_cnt_nl:
        call pout.out_nl
    .rr_cnt_next:
        inc r14d
        jmp .rr_cnt_lp

    .rr_print_ipc:
        // IPC = scaled_instructions * 100 / scaled_cycles
        mov r8, qword [r12 + PerfReportState.cnt_data + 32]         // cycles scaled
        test r8, r8
        jz .rr_print_lines
        lea rdi, [s_rep_ipc]
        call pout.out_cstr
        mov r8, qword [r12 + PerfReportState.cnt_data + 32]         // cycles scaled
        mov rax, qword [r12 + PerfReportState.cnt_data + 40 + 32]   // insns scaled
        imul rax, rax, 100
        xor edx, edx
        div r8                          // rax = ipc * 100
        mov rbx, rax
        xor edx, edx
        mov ecx, 100
        div rcx
        mov r14, rdx                    // frac (0..99)
        mov rdi, rax
        call pout.out_dec64
        lea rdi, [s_rep_dot]
        call pout.out_cstr
        cmp r14, 10
        jae .rr_ipc_f2
        xor edi, edi
        call pout.out_dec64
    .rr_ipc_f2:
        mov rdi, r14
        call pout.out_dec64
        call pout.out_nl

    // ---- Per-Source-Line Table ----
    .rr_print_lines:
        cmp dword [r12 + PerfReportState.line_count], 0
        je .rr_print_disas
        lea rdi, [s_rep_line_hdr]
        call pout.out_cstr
        lea rdi, [s_rep_line_cols]
        call pout.out_cstr

        xor r14d, r14d
        mov r15d, dword [r12 + PerfReportState.line_count]
        cmp r15d, 15
        jbe .rr_ln_lp
        mov r15d, 15
    .rr_ln_lp:
        cmp r14d, r15d
        jae .rr_print_disas

        imul rbx, r14, PerfLineEntry.SIZE
        lea rbx, [r12 + PerfReportState.lines + rbx]

        mov rdi, qword [r12 + PerfReportState.dfg_view]
        mov esi, dword [rbx + PerfLineEntry.file_id]
        mov edx, dword [rbx + PerfLineEntry.line]
        call rep_print_src_loc

        lea rdi, [s_rep_sp]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfLineEntry.pmc_samples]
        call pout.out_dec64
        lea rdi, [s_rep_sp]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfLineEntry.ibs_ops]
        call pout.out_dec64
        lea rdi, [s_rep_sp]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfLineEntry.ibs_dc_miss]
        call pout.out_dec64
        lea rdi, [s_rep_sp]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfLineEntry.ibs_l3_dram]
        call pout.out_dec64
        lea rdi, [s_rep_sp]
        call pout.out_cstr

        // avg_lat
        mov rcx, qword [rbx + PerfLineEntry.ibs_load_lat_cnt]
        xor edi, edi
        test rcx, rcx
        jz .rr_ln_lat_p
        mov rax, qword [rbx + PerfLineEntry.ibs_load_lat_sum]
        xor edx, edx
        div rcx
        mov rdi, rax
    .rr_ln_lat_p:
        call pout.out_dec64

        lea rdi, [s_rep_sp]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfLineEntry.lbr_branches]
        call pout.out_dec64
        lea rdi, [s_rep_sp]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfLineEntry.lbr_mispreds]
        call pout.out_dec64
        lea rdi, [s_rep_sp]
        call pout.out_cstr

        // misp%
        mov rcx, qword [rbx + PerfLineEntry.lbr_branches]
        xor edi, edi
        test rcx, rcx
        jz .rr_ln_mp_p
        mov rax, qword [rbx + PerfLineEntry.lbr_mispreds]
        imul rax, rax, 100
        xor edx, edx
        div rcx
        mov rdi, rax
    .rr_ln_mp_p:
        call pout.out_dec64
        lea rdi, [s_rep_pct]
        call pout.out_cstr
        call pout.out_nl

        inc r14d
        jmp .rr_ln_lp

    // ---- Annotated Disassembly Table ----
    .rr_print_disas:
        cmp dword [r12 + PerfReportState.pc_count], 0
        je .rr_print_bbs
        lea rdi, [s_rep_dis_hdr]
        call pout.out_cstr

        xor r14d, r14d
        mov r15d, dword [r12 + PerfReportState.pc_count]
        cmp r15d, 15
        jbe .rr_dis_lp
        mov r15d, 15
    .rr_dis_lp:
        cmp r14d, r15d
        jae .rr_print_bbs

        imul rbx, r14, PerfPcEntry.SIZE
        lea rbx, [r12 + PerfReportState.pcs + rbx]

        // PC hex
        mov rdi, qword [rbx + PerfPcEntry.pc]
        call pout.out_hex64
        lea rdi, [s_rep_sp]
        call pout.out_cstr

        // Source loc
        mov rdi, qword [r12 + PerfReportState.dfg_view]
        mov esi, dword [rbx + PerfPcEntry.file_id]
        mov edx, dword [rbx + PerfPcEntry.line]
        call rep_print_src_loc
        lea rdi, [s_rep_sp]
        call pout.out_cstr

        // Decode & format x86 instruction if bin_buf covers pc
        cmp qword [r12 + PerfReportState.bin_buf], 0
        je .rr_dis_nobin
        mov rax, qword [rbx + PerfPcEntry.pc]
        mov rcx, qword [r12 + PerfReportState.load_bias]
        cmp rax, rcx
        jb .rr_dis_nobin
        sub rax, rcx                    // static_pc
        mov rcx, qword [r12 + PerfReportState.image_org]
        cmp rax, rcx
        jb .rr_dis_nobin
        sub rax, rcx                    // file_off
        mov rdx, qword [r12 + PerfReportState.bin_size]
        cmp rax, rdx
        jae .rr_dis_nobin
        sub rdx, rax                    // avail
        cmp rdx, 15
        jbe .rr_dis_av_ok
        mov edx, 15
    .rr_dis_av_ok:
        add rax, qword [r12 + PerfReportState.bin_buf]
        mov qword [rsp + 96 + t.X86DecodeCtx.bytes], rax
        mov qword [rsp + 96 + t.X86DecodeCtx.avail], rdx
        mov rax, qword [rbx + PerfPcEntry.pc]
        mov qword [rsp + 96 + t.X86DecodeCtx.address], rax
        mov byte  [rsp + 96 + t.X86DecodeCtx.mode], 64
        mov byte  [rsp + 96 + t.X86DecodeCtx.flags], 0

        lea rdi, [rsp + 96]
        lea rsi, [rsp + 128]
        call x86d.x86_decode

        lea rdi, [rsp + 128]
        xor esi, esi                    // X86_SYNTAX_INTEL
        lea rdx, [rsp + 320]
        mov ecx, 96
        call x86f.x86_format
        lea rdi, [rsp + 320]
        call pout.out_cstr
        jmp .rr_dis_metrics

    .rr_dis_nobin:
        lea rdi, [s_rep_no_bin]
        call pout.out_cstr

    .rr_dis_metrics:
        lea rdi, [s_rep_smp]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfPcEntry.pmc_samples]
        call pout.out_dec64
        lea rdi, [s_rep_dc]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfPcEntry.ibs_dc_miss]
        call pout.out_dec64
        lea rdi, [s_rep_l3]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfPcEntry.ibs_l3_dram]
        call pout.out_dec64
        lea rdi, [s_rep_lat]
        call pout.out_cstr
        mov rcx, qword [rbx + PerfPcEntry.ibs_load_lat_cnt]
        xor edi, edi
        test rcx, rcx
        jz .rr_dis_lat_p
        mov rax, qword [rbx + PerfPcEntry.ibs_load_lat_sum]
        xor edx, edx
        div rcx
        mov rdi, rax
    .rr_dis_lat_p:
        call pout.out_dec64
        lea rdi, [s_rep_br]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfPcEntry.lbr_mispreds]
        call pout.out_dec64
        lea rdi, [s_rep_slash]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfPcEntry.lbr_branches]
        call pout.out_dec64
        call pout.out_nl

        inc r14d
        jmp .rr_dis_lp

    // ---- Hottest Basic Blocks (from LBR stacks) ----
    .rr_print_bbs:
        cmp dword [r12 + PerfReportState.bb_count], 0
        je .rr_ok
        lea rdi, [s_rep_bb_hdr]
        call pout.out_cstr

        xor r14d, r14d
        mov r15d, dword [r12 + PerfReportState.bb_count]
        cmp r15d, 10
        jbe .rr_bb_lp
        mov r15d, 10
    .rr_bb_lp:
        cmp r14d, r15d
        jae .rr_ok

        imul rbx, r14, PerfBbEntry.SIZE
        lea rbx, [r12 + PerfReportState.bbs + rbx]

        mov rdi, qword [rbx + PerfBbEntry.start_ip]
        call pout.out_hex64
        lea rdi, [s_rep_arrow]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfBbEntry.end_ip]
        call pout.out_hex64
        lea rdi, [s_rep_hits]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfBbEntry.hits]
        call pout.out_dec64
        lea rdi, [s_rep_misp]
        call pout.out_cstr
        mov rdi, qword [rbx + PerfBbEntry.mispreds]
        call pout.out_dec64

        // Source line of BB start if defogger loaded
        mov rbp, qword [r12 + PerfReportState.dfg_view]
        test rbp, rbp
        jz .rr_bb_nl
        mov rdi, rbp
        xor esi, esi                    // section_id = 0
        mov rdx, qword [rbx + PerfBbEntry.start_ip]
        call sidecar.addr_to_range
        test rax, rax
        jz .rr_bb_nl
        mov r13, rax
        lea rdi, [s_rep_sp]
        call pout.out_cstr
        mov rdi, rbp
        mov esi, dword [r13 + sidecar.RNG_FILE_ID]
        mov edx, dword [r13 + sidecar.RNG_LINE]
        call rep_print_src_loc
    .rr_bb_nl:
        call pout.out_nl

        inc r14d
        jmp .rr_bb_lp

    .rr_ok:
        xor eax, eax
        jmp .rr_ret
    .rr_err:
        mov rax, -1
    .rr_ret:
        add rsp, 440
        pop rbp
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
