// tools/defogger/capture/gpuperf/report.asm — Layer 2: GPU Perf Report Formatter & Perfetto Exporter
// Formats counter metrics (with explicit evidence classes), SQTT wave/instruction/stall summaries,
// SPM time-series summaries, KTR trace reports, and deterministic Perfetto .pftrace protobuf output.
// Dependencies: tools/defogger/platform/linux/io.asm, tools/defogger/api/event.asm, tools/defogger/trace/reader.asm,
//               tools/defogger/export/perfetto.asm, tools/defogger/capture/gpuperf/abi.asm, pm4_emit.asm

import "defogger/platform/linux/io.asm" as io
import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as kfmt
import "defogger/trace/reader.asm" as rdr
import "defogger/trace/linux_io.asm" as lio
import "defogger/export/perfetto.asm" as pf
import "defogger/capture/gpuperf/abi.asm" as gpabi
import "defogger/capture/gpuperf/pm4_emit.asm" as gppm4

if_arch x86
    bits 64
end

// Perfetto GPU track UUIDs (distinct from CPU perf 1000..2100)
GPF_TRK_CNT_BASE    = 3000      // 3000..3012 (13 GPU counter tracks)
GPF_TRK_WAVE_BASE   = 3100      // 3100..3103 (4 SIMD wave timeline lanes)
GPF_TRK_SPM         = 3200      // SPM time-series counter track
GPF_TE_SLICE_BEGIN  = 1
GPF_TE_SLICE_END    = 2
GPF_TE_COUNTER      = 4

if_arch x86_64
    contract _gp_print_pct_x10
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 88
        stack_net 0
    end
    contract gpuperf_format_metrics
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract gpuperf_format_sqtt
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract gpuperf_format_spm
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract gpuperf_report_ktr
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5200
        stack_net 0
    end
    contract _gpf_emit_td
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 560
        stack_net 0
    end
    contract _gpf_emit_te_u64
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 560
        stack_net 0
    end
    contract gpuperf_export_perfetto
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5632
        stack_net 0
    end
end

region rodata, align=8
s_gp_hdr:         byte "=== GPU Performance Counters ", 0
s_evid_exact:     byte "[EXACT PER-DISPATCH] ===", 10, 0
s_evid_global:    byte "[DEVICE-GLOBAL] ===", 10, 0
s_evid_sampled:   byte "[SAMPLED] ===", 10, 0
s_evid_unavail:   byte "[UNAVAILABLE] ===", 10, 0

s_lbl_dur:        byte "  duration_ns:    ", 0
s_lbl_cyc:        byte "  GRBM active:    ", 0
s_lbl_waves:      byte "  SQ waves:       ", 0
s_lbl_valu:       byte "  SQ VALU insts:  ", 0
s_lbl_salu:       byte "  SQ SALU insts:  ", 0
s_lbl_vmem:       byte "  SQ VMEM loads:  ", 0
s_lbl_l0:         byte "  TCP (L0) req:   ", 0
s_lbl_l1:         byte "  GL1C (L1) req:  ", 0
s_lbl_l2:         byte "  GL2C (L2) req:  ", 0
s_lbl_hit:        byte "  hit_rate=", 0
s_lbl_ta:         byte "  TA busy:        ", 0
s_lbl_spi:        byte "  SPI busy:       ", 0
s_lbl_ratio:      byte "  VALU/VMEM:      ", 0
s_lbl_bound:      byte "  attribution:    ", 0
s_bnd_idle:       byte "IDLE", 10, 0
s_bnd_alu:        byte "ALU-BOUND", 10, 0
s_bnd_mem:        byte "MEM-BOUND", 10, 0
s_bnd_bal:        byte "BALANCED", 10, 0

s_sqtt_hdr:       byte "=== GPU SQTT Thread Trace [SAMPLED: single-WGP/SE] ===", 10, 0
s_sqtt_ver:       byte "  tt_version:     ", 0
s_sqtt_tok:       byte "  tokens_decoded: ", 0
s_sqtt_drop:      byte "  packet_lost:    ", 0
s_sqtt_waves:     byte "  waves:          ", 0
s_sqtt_occ:       byte "  peak_occ/SIMD:  ", 0
s_sqtt_insts:     byte "  inst_records:   ", 0
s_sqtt_stalls:    byte "  stall_cycles:   ", 0
s_sqtt_mix:       byte "  mix: VALU=", 0
s_sqtt_m_salu:    byte " SALU=", 0
s_sqtt_m_vmem:    byte " VMEM=", 0
s_sqtt_m_lds:     byte " LDS=", 0
s_sqtt_m_wait:    byte " WAITCNT=", 0
s_sqtt_attr_hdr:  byte "  defogger attributed insts (first 8):", 10, 0
s_sqtt_attr_pre:  byte "    pc=", 0
s_sqtt_attr_ln:   byte " line=", 0
s_sqtt_attr_st:   byte " stall=", 0
s_sqtt_attr_dur:  byte " dur=", 0

s_spm_hdr:        byte "=== GPU SPM Streaming Counters [SAMPLED] ===", 10, 0
s_spm_bytes:      byte "  bytes_written:  ", 0
s_spm_samps:      byte "  num_samples:    ", 0
s_spm_ovf:        byte "  overflowed:     ", 0
s_spm_ts:         byte "  ts_span_ticks:  ", 0

s_ktr_hdr:        byte "=== GPU Perf KTR Trace Report ===", 10, 0
s_ktr_cnt_ev:     byte "  EVT_GPU_COUNTER:    ", 0
s_ktr_wav_ev:     byte "  EVT_GPU_WAVE:       ", 0
s_ktr_ins_ev:     byte "  EVT_GPU_SQTT_INST:  ", 0
s_ktr_spm_ev:     byte "  EVT_GPU_SPM_SAMPLE: ", 0
s_ktr_stalls:     byte "  total_sqtt_stalls:  ", 0

s_dot:            byte ".", 0
s_pct_nl:         byte "%", 10, 0
s_sp:             byte " ", 0
s_nl:             byte 10, 0

// Perfetto GPU track names
s_gpf_c0:         byte "gpu.grbm_active"
s_gpf_c1:         byte "gpu.sq_waves"
s_gpf_c2:         byte "gpu.sq_valu"
s_gpf_c3:         byte "gpu.sq_salu"
s_gpf_c4:         byte "gpu.sq_vmem"
s_gpf_c5:         byte "gpu.tcp_req"
s_gpf_c6:         byte "gpu.tcp_miss"
s_gpf_c7:         byte "gpu.gl1c_req"
s_gpf_c8:         byte "gpu.gl1c_miss"
s_gpf_c9:         byte "gpu.gl2c_req"
s_gpf_c10:        byte "gpu.gl2c_miss"
s_gpf_c11:        byte "gpu.ta_busy"
s_gpf_c12:        byte "gpu.spi_busy"
s_gpf_w0:         byte "gpu.wave.simd0"
s_gpf_w1:         byte "gpu.wave.simd1"
s_gpf_w2:         byte "gpu.wave.simd2"
s_gpf_w3:         byte "gpu.wave.simd3"
s_gpf_spm:        byte "gpu.spm.sample"
s_gpf_wave_nm:    byte "gpu_wave"

align 8
gpf_cnt_ptrs:
    qword s_gpf_c0, s_gpf_c1, s_gpf_c2, s_gpf_c3, s_gpf_c4
    qword s_gpf_c5, s_gpf_c6, s_gpf_c7, s_gpf_c8, s_gpf_c9
    qword s_gpf_c10, s_gpf_c11, s_gpf_c12
gpf_cnt_lens:
    qword 15, 12, 11, 11, 11, 11, 12, 12, 13, 12, 13, 11, 12
gpf_wav_ptrs:
    qword s_gpf_w0, s_gpf_w1, s_gpf_w2, s_gpf_w3
end

region text, align=16
if_arch x86_64

// _gp_print_pct_x10(edi=val_x10) -> prints "XX.X"
_gp_print_pct_x10:
    push rbx
    mov eax, edi
    xor edx, edx
    mov ecx, 10
    div ecx
    mov ebx, edx
    mov edi, eax
    call io.write_dec64
    lea rdi, [rel s_dot]
    call io.write_cstr
    mov edi, ebx
    call io.write_dec64
    pop rbx
    ret

// gpuperf_format_metrics(rdi=GpuPerfMetrics*, rsi=GpuPerfCounterBuf*)
gpuperf_format_metrics:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi

    lea rdi, [rel s_gp_hdr]
    call io.write_cstr
    mov eax, dword [rbx + gpabi.GpuPerfMetrics.evidence_class]
    cmp eax, gpabi.GPUPERF_EVID_EXACT_DISPATCH
    je .fm_ex
    cmp eax, gpabi.GPUPERF_EVID_DEVICE_GLOBAL
    je .fm_gl
    cmp eax, gpabi.GPUPERF_EVID_SAMPLED
    je .fm_sa
    lea rdi, [rel s_evid_unavail]
    jmp .fm_ev_p
.fm_ex:
    lea rdi, [rel s_evid_exact]
    jmp .fm_ev_p
.fm_gl:
    lea rdi, [rel s_evid_global]
    jmp .fm_ev_p
.fm_sa:
    lea rdi, [rel s_evid_sampled]
.fm_ev_p:
    call io.write_cstr

    lea rdi, [rel s_lbl_dur]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.GpuPerfMetrics.duration_ns]
    call io.write_dec64
    call io.write_nl

    lea rdi, [rel s_lbl_cyc]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.GpuPerfMetrics.gpu_cycles]
    call io.write_dec64
    call io.write_nl

    lea rdi, [rel s_lbl_waves]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.GpuPerfMetrics.waves]
    call io.write_dec64
    call io.write_nl

    lea rdi, [rel s_lbl_valu]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.GpuPerfMetrics.valu_insts]
    call io.write_dec64
    call io.write_nl

    lea rdi, [rel s_lbl_salu]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.GpuPerfMetrics.salu_insts]
    call io.write_dec64
    call io.write_nl

    lea rdi, [rel s_lbl_vmem]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.GpuPerfMetrics.vmem_insts]
    call io.write_dec64
    call io.write_nl

    lea rdi, [rel s_lbl_l0]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.GpuPerfMetrics.l0_req]
    call io.write_dec64
    lea rdi, [rel s_lbl_hit]
    call io.write_cstr
    mov edi, dword [rbx + gpabi.GpuPerfMetrics.l0_hit_x10]
    call _gp_print_pct_x10
    lea rdi, [rel s_pct_nl]
    call io.write_cstr

    lea rdi, [rel s_lbl_l1]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.GpuPerfMetrics.l1_req]
    call io.write_dec64
    lea rdi, [rel s_lbl_hit]
    call io.write_cstr
    mov edi, dword [rbx + gpabi.GpuPerfMetrics.l1_hit_x10]
    call _gp_print_pct_x10
    lea rdi, [rel s_pct_nl]
    call io.write_cstr

    lea rdi, [rel s_lbl_l2]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.GpuPerfMetrics.l2_req]
    call io.write_dec64
    lea rdi, [rel s_lbl_hit]
    call io.write_cstr
    mov edi, dword [rbx + gpabi.GpuPerfMetrics.l2_hit_x10]
    call _gp_print_pct_x10
    lea rdi, [rel s_pct_nl]
    call io.write_cstr

    test r12, r12
    jz .fm_no_raw
    lea rdi, [rel s_lbl_ta]
    call io.write_cstr
    mov rdi, qword [r12 + gpabi.GPUPERF_SLOT_TA_BUSY * 8]
    call io.write_dec64
    call io.write_nl

    lea rdi, [rel s_lbl_spi]
    call io.write_cstr
    mov rdi, qword [r12 + gpabi.GPUPERF_SLOT_SPI_BUSY * 8]
    call io.write_dec64
    call io.write_nl
.fm_no_raw:

    lea rdi, [rel s_lbl_ratio]
    call io.write_cstr
    mov edi, dword [rbx + gpabi.GpuPerfMetrics.valu_to_mem_x10]
    call _gp_print_pct_x10
    call io.write_nl

    lea rdi, [rel s_lbl_bound]
    call io.write_cstr
    mov eax, dword [rbx + gpabi.GpuPerfMetrics.bound_class]
    cmp eax, gpabi.GPUPERF_BOUND_ALU
    je .fm_balu
    cmp eax, gpabi.GPUPERF_BOUND_MEM
    je .fm_bmem
    cmp eax, gpabi.GPUPERF_BOUND_BALANCED
    je .fm_bbal
    lea rdi, [rel s_bnd_idle]
    jmp .fm_bp
.fm_balu:
    lea rdi, [rel s_bnd_alu]
    jmp .fm_bp
.fm_bmem:
    lea rdi, [rel s_bnd_mem]
    jmp .fm_bp
.fm_bbal:
    lea rdi, [rel s_bnd_bal]
.fm_bp:
    call io.write_cstr

    pop r12
    pop rbx
    ret

// gpuperf_format_sqtt(rdi=SqttDecodeState*)
gpuperf_format_sqtt:
    push rbx
    push r12
    push r13
    mov rbx, rdi

    lea rdi, [rel s_sqtt_hdr]
    call io.write_cstr

    lea rdi, [rel s_sqtt_ver]
    call io.write_cstr
    mov edi, dword [rbx + gpabi.SqttDecodeState.tt_version]
    call io.write_dec64
    call io.write_nl

    lea rdi, [rel s_sqtt_tok]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.SqttDecodeState.total_tokens]
    call io.write_dec64
    call io.write_nl

    lea rdi, [rel s_sqtt_drop]
    call io.write_cstr
    mov edi, dword [rbx + gpabi.SqttDecodeState.dropped_packets]
    call io.write_dec64
    call io.write_nl

    lea rdi, [rel s_sqtt_waves]
    call io.write_cstr
    mov edi, dword [rbx + gpabi.SqttDecodeState.waves_count]
    call io.write_dec64
    call io.write_nl

    lea rdi, [rel s_sqtt_occ]
    call io.write_cstr
    xor r12d, r12d
.fs_occ_lp:
    cmp r12d, 4
    jae .fs_occ_done
    mov edi, dword [rbx + gpabi.SqttDecodeState.simd_peak_occ + r12*4]
    call io.write_dec64
    lea rdi, [rel s_sp]
    call io.write_cstr
    inc r12d
    jmp .fs_occ_lp
.fs_occ_done:
    call io.write_nl

    lea rdi, [rel s_sqtt_insts]
    call io.write_cstr
    mov edi, dword [rbx + gpabi.SqttDecodeState.insts_count]
    call io.write_dec64
    call io.write_nl

    lea rdi, [rel s_sqtt_stalls]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.SqttDecodeState.total_stalls]
    call io.write_dec64
    call io.write_nl

    lea rdi, [rel s_sqtt_mix]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.SqttDecodeState.cat_counts + gpabi.SQTT_CAT_VALU * 8]
    call io.write_dec64
    lea rdi, [rel s_sqtt_m_salu]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.SqttDecodeState.cat_counts + gpabi.SQTT_CAT_SALU * 8]
    call io.write_dec64
    lea rdi, [rel s_sqtt_m_vmem]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.SqttDecodeState.cat_counts + gpabi.SQTT_CAT_VMEM * 8]
    call io.write_dec64
    lea rdi, [rel s_sqtt_m_lds]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.SqttDecodeState.cat_counts + gpabi.SQTT_CAT_LDS * 8]
    call io.write_dec64
    lea rdi, [rel s_sqtt_m_wait]
    call io.write_cstr
    mov rdi, qword [rbx + gpabi.SqttDecodeState.cat_counts + gpabi.SQTT_CAT_IMMED * 8]
    call io.write_dec64
    call io.write_nl

    // Print up to 8 .defogger attributed instruction records
    mov r12, qword [rbx + gpabi.SqttDecodeState.insts_ptr]
    test r12, r12
    jz .fs_done
    xor r13d, r13d                  // idx
    xor eax, eax                    // printed count
    push rax
.fs_att_lp:
    cmp r13d, dword [rbx + gpabi.SqttDecodeState.insts_count]
    jae .fs_att_end
    cmp qword [rsp], 8
    jae .fs_att_end
    mov rcx, r13
    imul rcx, rcx, gpabi.SqttInstRec.SIZE
    add rcx, r12
    mov edx, dword [rcx + gpabi.SqttInstRec.dfg_line]
    test edx, edx
    jz .fs_att_nxt
    cmp qword [rsp], 0
    jne .fs_att_row
    push rcx
    lea rdi, [rel s_sqtt_attr_hdr]
    call io.write_cstr
    pop rcx
.fs_att_row:
    inc qword [rsp]
    push rcx
    lea rdi, [rel s_sqtt_attr_pre]
    call io.write_cstr
    mov rcx, qword [rsp]
    mov rdi, qword [rcx + gpabi.SqttInstRec.pc]
    call io.write_hex64
    lea rdi, [rel s_sqtt_attr_ln]
    call io.write_cstr
    mov rcx, qword [rsp]
    mov edi, dword [rcx + gpabi.SqttInstRec.dfg_line]
    call io.write_dec64
    lea rdi, [rel s_sqtt_attr_st]
    call io.write_cstr
    mov rcx, qword [rsp]
    mov edi, dword [rcx + gpabi.SqttInstRec.stall_cycles]
    call io.write_dec64
    lea rdi, [rel s_sqtt_attr_dur]
    call io.write_cstr
    mov rcx, qword [rsp]
    mov edi, dword [rcx + gpabi.SqttInstRec.duration]
    call io.write_dec64
    call io.write_nl
    pop rcx
.fs_att_nxt:
    inc r13d
    jmp .fs_att_lp
.fs_att_end:
    pop rax

.fs_done:
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_format_spm(rdi=SpmDecodeResult*)
gpuperf_format_spm:
    push rbx
    mov rbx, rdi
    lea rdi, [rel s_spm_hdr]
    call io.write_cstr
    lea rdi, [rel s_spm_bytes]
    call io.write_cstr
    mov edi, dword [rbx + gpabi.SpmDecodeResult.bytes_written]
    call io.write_dec64
    call io.write_nl
    lea rdi, [rel s_spm_samps]
    call io.write_cstr
    mov edi, dword [rbx + gpabi.SpmDecodeResult.num_samples]
    call io.write_dec64
    call io.write_nl
    lea rdi, [rel s_spm_ovf]
    call io.write_cstr
    mov edi, dword [rbx + gpabi.SpmDecodeResult.overflowed]
    call io.write_dec64
    call io.write_nl
    lea rdi, [rel s_spm_ts]
    call io.write_cstr
    mov rax, qword [rbx + gpabi.SpmDecodeResult.last_ts]
    mov rcx, qword [rbx + gpabi.SpmDecodeResult.first_ts]
    cmp rax, rcx
    jb .fspm_z
    sub rax, rcx
    jmp .fspm_p
.fspm_z:
    xor eax, eax
.fspm_p:
    mov rdi, rax
    call io.write_dec64
    call io.write_nl
    pop rbx
    ret

// gpuperf_report_ktr(rdi=ktr_path_cstr, rsi=scratch_64k) -> rax=0 ok, <0 err
// scratch_64k layout: [0..16384): reader scratch, [16384..32768): KtrEvent[256]
gpuperf_report_ktr:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 512
    // [rsp+0..96):    KtrReader (96B)
    // [rsp+96..128):  KtrLinuxFile (24B)
    // [rsp+128..256): GpuPerfCounterBuf (128B)
    // [rsp+256..352): GpuPerfMetrics (96B)
    // [rsp+352..448): KtrChunkHeader (96B)
    // [rsp+448..496): counts: [0]=cnt_ev, [8]=wav_ev, [16]=ins_ev, [24]=spm_ev, [32]=total_stalls, [40]=evid_class
    mov r12, rdi                    // path
    mov r13, rsi                    // scratch_64k

    lea rdi, [rsp + 128]
    xor eax, eax
    mov ecx, 46
    rep stosq

    mov rdi, r12
    xor esi, esi                    // read-only
    call lio.ktr_linux_open
    test rax, rax
    js .rk_err
    mov qword [rsp + 96 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 96 + lio.KtrLinuxFile.write_pos], 0

    lea rdi, [rsp + 0]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 96]
    mov rcx, r13
    mov r8d, 16384
    call rdr.ktr_reader_open
    test rax, rax
    jnz .rk_close_err

.rk_chunk_lp:
    lea rdi, [rsp + 0]
    lea rsi, [rsp + 352]
    lea rdx, [r13 + 16384]
    mov ecx, 256
    call rdr.ktr_reader_next_chunk
    cmp rax, kfmt.KTR_ERR_EOF
    je .rk_eof
    test rax, rax
    js .rk_close_err
    movzx eax, word [rsp + 352 + kfmt.KtrChunkHeader.kind]
    cmp eax, kfmt.KTR_CHUNK_EVENT_COLUMNS
    jne .rk_chunk_lp

    mov r14d, dword [rsp + 352 + kfmt.KtrChunkHeader.item_count]
    xor r15d, r15d
    lea rbp, [r13 + 16384]
.rk_ev_lp:
    cmp r15d, r14d
    jae .rk_chunk_lp
    movzx eax, word [rbp + ev.KtrEvent.kind]
    cmp eax, gpabi.EVT_GPU_COUNTER
    je .rk_cnt
    cmp eax, ev.EVT_GPU_WAVE
    je .rk_wav
    cmp eax, gpabi.EVT_GPU_SQTT_INST
    je .rk_ins
    cmp eax, gpabi.EVT_GPU_SPM_SAMPLE
    je .rk_spm
    jmp .rk_ev_nxt

.rk_cnt:
    inc qword [rsp + 448]
    mov rcx, qword [rbp + ev.KtrEvent.pc]
    cmp rcx, gpabi.GPUPERF_SLOT_COUNT
    jae .rk_ev_nxt
    mov rdx, qword [rbp + ev.KtrEvent.addr]
    add qword [rsp + 128 + rcx*8], rdx
    mov rdx, qword [rbp + ev.KtrEvent.value]
    mov qword [rsp + 488], rdx
    jmp .rk_ev_nxt
.rk_wav:
    inc qword [rsp + 456]
    jmp .rk_ev_nxt
.rk_ins:
    inc qword [rsp + 464]
    mov rdx, qword [rbp + ev.KtrEvent.addr]
    add qword [rsp + 480], rdx
    jmp .rk_ev_nxt
.rk_spm:
    inc qword [rsp + 472]
.rk_ev_nxt:
    add rbp, ev.KtrEvent.SIZE
    inc r15d
    jmp .rk_ev_lp

.rk_eof:
    mov rdi, qword [rsp + 96 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close

    lea rdi, [rel s_ktr_hdr]
    call io.write_cstr
    lea rdi, [rel s_ktr_cnt_ev]
    call io.write_cstr
    mov rdi, qword [rsp + 448]
    call io.write_dec64
    call io.write_nl
    lea rdi, [rel s_ktr_wav_ev]
    call io.write_cstr
    mov rdi, qword [rsp + 456]
    call io.write_dec64
    call io.write_nl
    lea rdi, [rel s_ktr_ins_ev]
    call io.write_cstr
    mov rdi, qword [rsp + 464]
    call io.write_dec64
    call io.write_nl
    lea rdi, [rel s_ktr_spm_ev]
    call io.write_cstr
    mov rdi, qword [rsp + 472]
    call io.write_dec64
    call io.write_nl
    lea rdi, [rel s_ktr_stalls]
    call io.write_cstr
    mov rdi, qword [rsp + 480]
    call io.write_dec64
    call io.write_nl

    cmp qword [rsp + 448], 0
    je .rk_ok
    lea rdi, [rsp + 128]
    lea rsi, [rsp + 256]
    mov edx, dword [rsp + 488]
    call gppm4.gpuperf_compute_metrics
    lea rdi, [rsp + 256]
    lea rsi, [rsp + 128]
    call gpuperf_format_metrics

.rk_ok:
    xor eax, eax
    add rsp, 512
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.rk_close_err:
    mov rdi, qword [rsp + 96 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close
.rk_err:
    mov rax, -1
    add rsp, 512
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _gpf_emit_td(rdi=write_fn, rsi=write_ctx, rdx=uuid, rcx=name_ptr, r8=name_len, r9=is_counter) -> rax
_gpf_emit_td:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 384
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    mov rbx, r8
    mov qword [rsp + 376], r9

    lea rdi, [rsp + 0]
    mov esi, 1
    mov edx, pf.PB_WIRE_VARINT
    call pf.pb_put_tag
    mov rdi, rax
    mov rsi, r14
    call pf.pb_put_varint
    mov rdi, rax
    mov esi, 2
    mov rdx, r15
    mov rcx, rbx
    call pf.pb_put_bytes_field
    cmp qword [rsp + 376], 0
    je .gtd_nc
    mov byte [rax + 0], 0x42
    mov byte [rax + 1], 0x02
    mov byte [rax + 2], 0x18
    mov byte [rax + 3], pf.PF_UNIT_COUNT
    add rax, 4
.gtd_nc:
    lea rcx, [rsp + 0]
    sub rax, rcx
    lea rdi, [rsp + 128]
    mov esi, 60
    lea rdx, [rsp + 0]
    mov rcx, rax
    call pf.pb_put_bytes_field
    lea rcx, [rsp + 128]
    sub rax, rcx
    lea rdi, [rsp + 256]
    mov esi, 1
    lea rdx, [rsp + 128]
    mov rcx, rax
    call pf.pb_put_bytes_field
    lea rdx, [rsp + 256]
    sub rax, rdx

    mov rdi, r13
    lea rsi, [rsp + 256]
    mov rdx, rax
    call r12                        // advise:contract pf.export_write_cb

    add rsp, 384
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _gpf_emit_te_u64(rdi=write_fn, rsi=write_ctx, rdx=track_uuid, rcx=te_type, r8=timestamp, r9=counter_val_or_0) -> rax
_gpf_emit_te_u64:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 384
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx                    // track_uuid
    mov r15, rcx                    // te_type
    mov rbx, r8                     // timestamp
    mov qword [rsp + 376], r9       // counter_val

    // TrackEvent at [rsp+0]
    lea rdi, [rsp + 0]
    mov esi, 9                      // type
    mov edx, pf.PB_WIRE_VARINT
    call pf.pb_put_tag
    mov rdi, rax
    mov rsi, r15
    call pf.pb_put_varint
    mov rdi, rax
    mov esi, 11                     // track_uuid
    mov edx, pf.PB_WIRE_VARINT
    call pf.pb_put_tag
    mov rdi, rax
    mov rsi, r14
    call pf.pb_put_varint

    cmp r15d, GPF_TE_COUNTER
    je .gte_cnt
    cmp r15d, GPF_TE_SLICE_BEGIN
    jne .gte_te_done
    // name = "gpu_wave" (field 23)
    mov rdi, rax
    mov esi, 23
    lea rdx, [rel s_gpf_wave_nm]
    mov ecx, 8
    call pf.pb_put_bytes_field
    jmp .gte_te_done
.gte_cnt:
    // counter_value = field 30 (int64 varint)
    mov rdi, rax
    mov esi, 30
    mov edx, pf.PB_WIRE_VARINT
    call pf.pb_put_tag
    mov rdi, rax
    mov rsi, qword [rsp + 376]
    call pf.pb_put_varint
.gte_te_done:
    lea rcx, [rsp + 0]
    sub rax, rcx                    // te_len

    // TracePacket at [rsp+128]: field 8 (timestamp), field 11 (track_event), field 10 (trusted_packet_sequence_id=1)
    mov qword [rsp + 368], rax      // save te_len
    lea rdi, [rsp + 128]
    mov esi, 8
    mov edx, pf.PB_WIRE_VARINT
    call pf.pb_put_tag
    mov rdi, rax
    mov rsi, rbx
    call pf.pb_put_varint
    mov rdi, rax
    mov esi, 10
    mov edx, pf.PB_WIRE_VARINT
    call pf.pb_put_tag
    mov rdi, rax
    mov esi, 1
    call pf.pb_put_varint
    mov rdi, rax
    mov esi, 11
    lea rdx, [rsp + 0]
    mov rcx, qword [rsp + 368]
    call pf.pb_put_bytes_field
    lea rcx, [rsp + 128]
    sub rax, rcx                    // pkt_len

    // Wrap in Trace.packet (field 1) at [rsp+256]
    lea rdi, [rsp + 256]
    mov esi, 1
    lea rdx, [rsp + 128]
    mov rcx, rax
    call pf.pb_put_bytes_field
    lea rdx, [rsp + 256]
    sub rax, rdx

    mov rdi, r13
    lea rsi, [rsp + 256]
    mov rdx, rax
    call r12                        // advise:contract pf.export_write_cb

    add rsp, 384
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_export_perfetto(rdi=ktr_path_cstr, rsi=scratch_64k, rdx=write_fn, rcx=write_ctx) -> rax=0 ok
gpuperf_export_perfetto:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 256
    // [rsp+0..96):    KtrReader
    // [rsp+96..128):  KtrLinuxFile
    // [rsp+128..224): KtrChunkHeader (96B)
    // [rsp+224]:      ktr_path
    // [rsp+232]:      scratch_64k
    // [rsp+240]:      item_count
    mov r12, rdx                    // write_fn
    mov r13, rcx                    // write_ctx
    mov qword [rsp + 224], rdi      // ktr_path
    mov qword [rsp + 232], rsi      // scratch_64k

    // 1. Emit TrackDescriptors for 13 GPU counter tracks
    xor r14d, r14d
.epf_td_cnt:
    cmp r14d, gpabi.GPUPERF_SLOT_COUNT
    jae .epf_td_wav
    mov rdi, r12
    mov rsi, r13
    lea rdx, [r14 + GPF_TRK_CNT_BASE]
    lea rax, [rel gpf_cnt_ptrs]
    mov rcx, qword [rax + r14*8]
    lea rax, [rel gpf_cnt_lens]
    mov r8, qword [rax + r14*8]
    mov r9d, 1
    call _gpf_emit_td
    test rax, rax
    jnz .epf_err
    inc r14d
    jmp .epf_td_cnt

.epf_td_wav:
    // 2. Emit TrackDescriptors for 4 GPU SIMD wave timeline lanes
    xor r14d, r14d
.epf_td_wlp:
    cmp r14d, 4
    jae .epf_td_spm
    mov rdi, r12
    mov rsi, r13
    lea rdx, [r14 + GPF_TRK_WAVE_BASE]
    lea rax, [rel gpf_wav_ptrs]
    mov rcx, qword [rax + r14*8]
    mov r8d, 14
    xor r9d, r9d
    call _gpf_emit_td
    test rax, rax
    jnz .epf_err
    inc r14d
    jmp .epf_td_wlp

.epf_td_spm:
    // 3. Emit TrackDescriptor for SPM counter track
    mov rdi, r12
    mov rsi, r13
    mov edx, GPF_TRK_SPM
    lea rcx, [rel s_gpf_spm]
    mov r8d, 14
    mov r9d, 1
    call _gpf_emit_td
    test rax, rax
    jnz .epf_err

    // 4. Open KTR file and stream chunks into Perfetto TracePackets
    mov rdi, qword [rsp + 224]
    xor esi, esi
    call lio.ktr_linux_open
    test rax, rax
    js .epf_err
    mov qword [rsp + 96 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 96 + lio.KtrLinuxFile.write_pos], 0

    lea rdi, [rsp + 0]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 96]
    mov rcx, qword [rsp + 232]
    mov r8d, 16384
    call rdr.ktr_reader_open
    test rax, rax
    jnz .epf_close_err

.epf_chunk_lp:
    lea rdi, [rsp + 0]
    lea rsi, [rsp + 128]
    mov rdx, qword [rsp + 232]
    add rdx, 16384
    mov ecx, 256
    call rdr.ktr_reader_next_chunk
    cmp rax, kfmt.KTR_ERR_EOF
    je .epf_ok_close
    test rax, rax
    js .epf_close_err
    movzx eax, word [rsp + 128 + kfmt.KtrChunkHeader.kind]
    cmp eax, kfmt.KTR_CHUNK_EVENT_COLUMNS
    jne .epf_chunk_lp

    mov eax, dword [rsp + 128 + kfmt.KtrChunkHeader.item_count]
    mov qword [rsp + 240], rax
    xor r14d, r14d
    mov rbp, qword [rsp + 232]
    add rbp, 16384

.epf_ev_lp:
    cmp r14, qword [rsp + 240]
    jae .epf_chunk_lp

    movzx eax, word [rbp + ev.KtrEvent.kind]
    cmp eax, gpabi.EVT_GPU_COUNTER
    je .epf_ev_cnt
    cmp eax, ev.EVT_GPU_WAVE
    je .epf_ev_wav
    cmp eax, gpabi.EVT_GPU_SPM_SAMPLE
    je .epf_ev_spm
    jmp .epf_ev_nxt

.epf_ev_cnt:
    mov rax, qword [rbp + ev.KtrEvent.pc]
    cmp rax, gpabi.GPUPERF_SLOT_COUNT
    jae .epf_ev_nxt
    lea rdx, [rax + GPF_TRK_CNT_BASE]
    mov rdi, r12
    mov rsi, r13
    mov ecx, GPF_TE_COUNTER
    mov r8, qword [rbp + ev.KtrEvent.local_tick]
    mov r9, qword [rbp + ev.KtrEvent.addr]
    call _gpf_emit_te_u64
    test rax, rax
    jnz .epf_close_err
    jmp .epf_ev_nxt

.epf_ev_wav:
    mov eax, dword [rbp + ev.KtrEvent.actor_id]
    shr eax, 5
    and eax, 3
    lea r15, [rax + GPF_TRK_WAVE_BASE]
    mov rdi, r12
    mov rsi, r13
    mov rdx, r15
    mov ecx, GPF_TE_SLICE_BEGIN
    mov r8, qword [rbp + ev.KtrEvent.local_tick]
    xor r9d, r9d
    call _gpf_emit_te_u64
    test rax, rax
    jnz .epf_close_err
    mov r8, qword [rbp + ev.KtrEvent.addr]
    cmp r8, qword [rbp + ev.KtrEvent.local_tick]
    jbe .epf_ev_nxt
    mov rdi, r12
    mov rsi, r13
    mov rdx, r15
    mov ecx, GPF_TE_SLICE_END
    xor r9d, r9d
    call _gpf_emit_te_u64
    test rax, rax
    jnz .epf_close_err
    jmp .epf_ev_nxt

.epf_ev_spm:
    mov rdi, r12
    mov rsi, r13
    mov edx, GPF_TRK_SPM
    mov ecx, GPF_TE_COUNTER
    mov r8, qword [rbp + ev.KtrEvent.value]
    mov r9, qword [rbp + ev.KtrEvent.pc]
    call _gpf_emit_te_u64
    test rax, rax
    jnz .epf_close_err

.epf_ev_nxt:
    add rbp, ev.KtrEvent.SIZE
    inc r14
    jmp .epf_ev_lp

.epf_ok_close:
    mov rdi, qword [rsp + 96 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close
    xor eax, eax
    add rsp, 256
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.epf_close_err:
    mov rdi, qword [rsp + 96 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close
.epf_err:
    mov rax, -1
    add rsp, 256
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
end
end
