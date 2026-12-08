// tools/defogger/export/perfetto.asm — Pure-assembly Perfetto Protobuf (.pftrace) & Chrome JSON exporter
// Freestanding: zero OS calls, deterministic byte output from any KTR v1 file.
// Dependencies: tools/defogger/api/event.asm, tools/defogger/trace/format.asm, tools/defogger/trace/reader.asm,
//               tools/defogger/capture/perf/abi.asm
// Regions: rodata, text

import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/trace/reader.asm" as rdr
import "defogger/capture/perf/abi.asm" as pabi

if_arch x86
    bits 64
end

// Perfetto protobuf constants
PB_WIRE_VARINT = 0
PB_WIRE_LEN    = 2

// Perfetto BuiltinClock IDs
PF_CLOCK_MONOTONIC = 6
PF_CLOCK_TSC       = 64     // custom sequence-local clock ID (>= 64)

// Track UUIDs (deterministic constants)
PF_TRACK_MAIN      = 1000
PF_TRACK_IBS_OP    = 1001
PF_TRACK_IBS_FETCH = 1002
PF_TRACK_LBR       = 1003
PF_TRACK_CNT_BASE  = 2000   // 2000 + counter_id (0..8)
PF_TRACK_LOAD_LAT  = 2100

// TrackEvent.Type enum
PF_TE_INSTANT      = 3
PF_TE_COUNTER      = 4

// CounterDescriptor.Unit enum
PF_UNIT_COUNT      = 2

// Export error codes
EXP_OK             = 0
EXP_ERR_IO         = -1
EXP_ERR_KTR        = -2

if_arch x86_64
    // Output callback contract: write_fn(rdi=ctx, rsi=buf, rdx=len) -> rax (0=ok, <0=err)
    contract export_write_cb
        callback
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end

    contract pb_put_varint
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rsi, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract pb_put_tag
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rsi, rdi, flags
        stack_max 8
        stack_net 0
    end
    contract pb_put_bytes_field
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, flags
        stack_max 32
        stack_net 0
    end
    contract export_ktr_to_perfetto
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1792
        stack_net 0
    end
    contract export_ktr_to_chrome_json
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1024
        stack_net 0
    end
end

region rodata, align=8
// Track & event names (ASCII, lengths paired)
s_trk_main:      byte "kdb.perf.samples"
S_TRK_MAIN_LEN   = 16
s_trk_ibs_op:    byte "kdb.perf.ibs_op"
S_TRK_IBS_OP_LEN = 15
s_trk_ibs_fet:   byte "kdb.perf.ibs_fetch"
S_TRK_IBS_FET_LEN = 18
s_trk_lbr:       byte "kdb.perf.lbr"
S_TRK_LBR_LEN    = 12
s_trk_load_lat:  byte "ibs.load_miss_lat_cyc"
S_TRK_LOAD_LAT_LEN = 21

s_ev_sample:     byte "pmc_sample"
s_ev_ibs_op:     byte "ibs_op"
s_ev_ibs_fet:    byte "ibs_fetch"
s_ev_lbr:        byte "lbr_branch"
s_ev_lbr_misp:   byte "lbr_mispred"
s_ev_counter:    byte "pmc_counter"
s_ev_loss:       byte "perf_loss"
s_ev_cal:        byte "clock_cal"
s_ev_other:      byte "ktr_event"

s_da_pc:         byte "pc"
s_da_addr:       byte "addr"

s_cnt_0:         byte "pmc.cycles", 0
s_cnt_1:         byte "pmc.instructions", 0
s_cnt_2:         byte "pmc.branches", 0
s_cnt_3:         byte "pmc.branch_misses", 0
s_cnt_4:         byte "pmc.l1d_miss", 0
s_cnt_5:         byte "pmc.l2_miss", 0
s_cnt_6:         byte "pmc.l3_miss_dram", 0
s_cnt_7:         byte "pmc.stall_frontend", 0
s_cnt_8:         byte "pmc.stall_backend", 0

align 8
pf_cnt_name_ptrs:
    qword s_cnt_0
    qword s_cnt_1
    qword s_cnt_2
    qword s_cnt_3
    qword s_cnt_4
    qword s_cnt_5
    qword s_cnt_6
    qword s_cnt_7
    qword s_cnt_8

pf_cnt_name_lens:
    qword 10, 16, 12, 17, 12, 11, 16, 18, 17

s_json_open:     byte "{\"traceEvents\":[\n"
S_JSON_OPEN_LEN  = 17
s_json_close:    byte "\n]}\n"
S_JSON_CLOSE_LEN = 4
s_json_comma:    byte ",\n"
s_j_pre:         byte "{\"name\":\""
s_j_cat:         byte "\",\"cat\":\"kdb\",\"ph\":\""
s_j_ts:          byte "\",\"ts\":"
s_j_pid:         byte ",\"pid\":1,\"tid\":"
s_j_args_i:      byte ",\"args\":{\"pc\":\"0x"
s_j_addr:        byte "\",\"addr\":\"0x"
s_j_evid:        byte "\",\"evid\":"
s_j_val:         byte ",\"val\":"
s_j_end:         byte "}}"
s_j_args_c:      byte ",\"args\":{\"value\":"
s_hex_digits:    byte "0123456789abcdef"
end

region text, align=16
if_arch x86_64
    // pb_put_varint(rdi=dst*, rsi=u64 val) -> rax=new_dst*
    pb_put_varint:
    .pv_lp:
        mov rax, rsi
        and eax, 0x7f
        shr rsi, 7
        test rsi, rsi
        jz .pv_last
        or eax, 0x80
        mov byte [rdi], al
        inc rdi
        jmp .pv_lp
    .pv_last:
        mov byte [rdi], al
        inc rdi
        mov rax, rdi
        ret

    // pb_put_tag(rdi=dst*, rsi=field_num, rdx=wire_type) -> rax=new_dst*
    pb_put_tag:
        shl rsi, 3
        or rsi, rdx
        call pb_put_varint
        ret

    // pb_put_bytes_field(rdi=dst*, rsi=field_num, rdx=src*, rcx=len) -> rax=new_dst*
    pb_put_bytes_field:
        push rbx
        push r12
        mov rbx, rdx                    // src
        mov r12, rcx                    // len
        mov edx, PB_WIRE_LEN
        call pb_put_tag
        mov rdi, rax
        mov rsi, r12
        call pb_put_varint
        mov rdi, rax
        mov rsi, rbx
        mov rcx, r12
        rep movsb
        mov rax, rdi
        pop r12
        pop rbx
        ret

    // Internal helper: emit a TrackDescriptor TracePacket wrapped in Trace.packet (field 1)
    // emit_track_desc(rdi=write_fn, rsi=write_ctx, rdx=uuid, rcx=name_ptr, r8=name_len, r9=is_counter) -> rax
    // Contract local to this module
    contract pf_emit_track_desc
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
    pf_emit_track_desc:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 384                    // [rsp+0..128): td_buf, [rsp+128..256): pkt_buf, [rsp+256..384): out_buf

        mov r12, rdi                    // write_fn
        mov r13, rsi                    // write_ctx
        mov r14, rdx                    // uuid
        mov r15, rcx                    // name_ptr
        mov rbx, r8                     // name_len
        // Save is_counter at [rsp+376]
        mov qword [rsp + 376], r9

        // Build TrackDescriptor at [rsp+0]
        lea rdi, [rsp + 0]
        // field 1 (uuid): varint
        mov esi, 1
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov rsi, r14
        call pb_put_varint
        // field 2 (name): bytes
        mov rdi, rax
        mov esi, 2
        mov rdx, r15
        mov rcx, rbx
        call pb_put_bytes_field

        cmp qword [rsp + 376], 0
        je .td_no_cnt
        // field 8 (counter: CounterDescriptor { unit = 2 }) -> 0x42 0x02 0x18 0x02
        mov byte [rax + 0], 0x42
        mov byte [rax + 1], 0x02
        mov byte [rax + 2], 0x18
        mov byte [rax + 3], PF_UNIT_COUNT
        add rax, 4
    .td_no_cnt:
        lea rcx, [rsp + 0]
        sub rax, rcx                    // td_len

        // Build TracePacket at [rsp+128]: field 60 (track_descriptor)
        lea rdi, [rsp + 128]
        mov esi, 60
        lea rdx, [rsp + 0]
        mov rcx, rax
        call pb_put_bytes_field
        lea rcx, [rsp + 128]
        sub rax, rcx                    // pkt_len

        // Wrap in Trace.packet (field 1) at [rsp+256]
        lea rdi, [rsp + 256]
        mov esi, 1
        lea rdx, [rsp + 128]
        mov rcx, rax
        call pb_put_bytes_field
        lea rdx, [rsp + 256]
        sub rax, rdx                    // total_len

        // Emit via write_fn(write_ctx, out_buf, total_len)
        mov rdi, r13
        lea rsi, [rsp + 256]
        mov rdx, rax
        call r12                        // advise:contract export_write_cb

        add rsp, 384
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // Internal helper: emit ClockSnapshot TracePacket from (mono_ns, tsc_ticks)
    contract pf_emit_clock_snap
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
    pf_emit_clock_snap:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 384                    // [rsp+0..64): clk1, [rsp+64..128): clk2, [rsp+128..192): snap, [rsp+192..288): pkt, [rsp+288..384): out

        mov r12, rdi                    // write_fn
        mov r13, rsi                    // write_ctx
        mov r14, rdx                    // mono_ns
        mov r15, rcx                    // tsc_ticks

        // Clock 1: { clock_id=6 (MONOTONIC), timestamp=mono_ns }
        lea rdi, [rsp + 0]
        mov byte [rdi], 0x08            // field 1 varint
        mov byte [rdi + 1], PF_CLOCK_MONOTONIC
        mov byte [rdi + 2], 0x10        // field 2 varint
        add rdi, 3
        mov rsi, r14
        call pb_put_varint
        lea rcx, [rsp + 0]
        sub rax, rcx
        mov rbx, rax                    // clk1_len

        // Clock 2: { clock_id=64 (TSC), timestamp=tsc_ticks }
        lea rdi, [rsp + 64]
        mov byte [rdi], 0x08
        mov byte [rdi + 1], PF_CLOCK_TSC
        mov byte [rdi + 2], 0x10
        add rdi, 3
        mov rsi, r15
        call pb_put_varint
        lea rcx, [rsp + 64]
        sub rax, rcx
        mov qword [rsp + 376], rax      // clk2_len

        // ClockSnapshot at [rsp+128]: repeated Clock clocks = 1
        lea rdi, [rsp + 128]
        mov esi, 1
        lea rdx, [rsp + 0]
        mov rcx, rbx
        call pb_put_bytes_field
        mov rdi, rax
        mov esi, 1
        lea rdx, [rsp + 64]
        mov rcx, qword [rsp + 376]
        call pb_put_bytes_field
        lea rcx, [rsp + 128]
        sub rax, rcx                    // snap_len

        // TracePacket at [rsp+192]: field 6 (clock_snapshot)
        lea rdi, [rsp + 192]
        mov esi, 6
        lea rdx, [rsp + 128]
        mov rcx, rax
        call pb_put_bytes_field
        lea rcx, [rsp + 192]
        sub rax, rcx                    // pkt_len

        // Trace.packet (field 1) at [rsp+288]
        lea rdi, [rsp + 288]
        mov esi, 1
        lea rdx, [rsp + 192]
        mov rcx, rax
        call pb_put_bytes_field
        lea rdx, [rsp + 288]
        sub rax, rdx

        mov rdi, r13
        lea rsi, [rsp + 288]
        mov rdx, rax
        call r12                        // advise:contract export_write_cb

        add rsp, 384
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // Internal helper: emit one TrackEvent TracePacket for a KtrEvent
    contract pf_emit_ktr_event
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1280
        stack_net 0
    end
    pf_emit_ktr_event:
        push rbx
        push r12
        push r13
        push r14
        push r15
        push rbp
        sub rsp, 520                    // [rsp+0..192): te_buf, [rsp+192..352): pkt_buf, [rsp+352..512): out_buf

        mov r12, rdi                    // write_fn
        mov r13, rsi                    // write_ctx
        mov r14, rdx                    // KtrEvent*

        movzx eax, word [r14 + ev.KtrEvent.kind]
        cmp eax, ev.EVT_CLOCK_CAL
        jne .pe_not_cal
        // Emit ClockSnapshot for EVT_CLOCK_CAL
        mov rdi, r12
        mov rsi, r13
        mov rdx, qword [r14 + ev.KtrEvent.local_tick]
        mov rcx, qword [r14 + ev.KtrEvent.pc]
        call pf_emit_clock_snap
        jmp .pe_ret

    .pe_not_cal:
        // Classify track_uuid (r15), te_type (ebx), name_ptr (rbp), name_len ([rsp+512])
        cmp eax, pabi.EVT_PERF_COUNTER
        je .pe_is_cnt
        cmp eax, pabi.EVT_PERF_IBS_OP
        je .pe_is_ibs_op
        cmp eax, pabi.EVT_PERF_IBS_FETCH
        je .pe_is_ibs_fet
        cmp eax, pabi.EVT_PERF_LBR
        je .pe_is_lbr
        cmp eax, ev.EVT_PERF_SAMPLE
        je .pe_is_sample
        cmp eax, ev.EVT_LOSS
        je .pe_is_loss

        // Generic KTR event -> main track instant
        mov r15d, PF_TRACK_MAIN
        mov ebx, PF_TE_INSTANT
        lea rbp, [s_ev_other]
        mov qword [rsp + 512], 9
        jmp .pe_build_te

    .pe_is_cnt:
        mov rcx, qword [r14 + ev.KtrEvent.pc]       // counter_id
        cmp rcx, pabi.PERF_CNT_MAX
        jb .pe_cnt_ok
        xor ecx, ecx
    .pe_cnt_ok:
        lea r15, [rcx + PF_TRACK_CNT_BASE]
        mov ebx, PF_TE_COUNTER
        lea rbp, [s_ev_counter]
        mov qword [rsp + 512], 11
        jmp .pe_build_te

    .pe_is_ibs_op:
        mov r15d, PF_TRACK_IBS_OP
        mov ebx, PF_TE_INSTANT
        lea rbp, [s_ev_ibs_op]
        mov qword [rsp + 512], 6
        jmp .pe_build_te

    .pe_is_ibs_fet:
        mov r15d, PF_TRACK_IBS_FETCH
        mov ebx, PF_TE_INSTANT
        lea rbp, [s_ev_ibs_fet]
        mov qword [rsp + 512], 9
        jmp .pe_build_te

    .pe_is_lbr:
        mov r15d, PF_TRACK_LBR
        mov ebx, PF_TE_INSTANT
        test qword [r14 + ev.KtrEvent.value], pabi.LBR_FLAG_MISPRED
        jnz .pe_lbr_m
        lea rbp, [s_ev_lbr]
        mov qword [rsp + 512], 10
        jmp .pe_build_te
    .pe_lbr_m:
        lea rbp, [s_ev_lbr_misp]
        mov qword [rsp + 512], 11
        jmp .pe_build_te

    .pe_is_sample:
        mov r15d, PF_TRACK_MAIN
        mov ebx, PF_TE_INSTANT
        lea rbp, [s_ev_sample]
        mov qword [rsp + 512], 10
        jmp .pe_build_te

    .pe_is_loss:
        mov r15d, PF_TRACK_MAIN
        mov ebx, PF_TE_INSTANT
        lea rbp, [s_ev_loss]
        mov qword [rsp + 512], 9

    .pe_build_te:
        // Build TrackEvent at [rsp+0]
        lea rdi, [rsp + 0]
        // field 9 (type): varint
        mov esi, 9
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov rsi, rbx
        call pb_put_varint
        // field 11 (track_uuid): varint
        mov rdi, rax
        mov esi, 11
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov rsi, r15
        call pb_put_varint

        cmp ebx, PF_TE_COUNTER
        je .pe_te_counter

        // Instant event: field 23 (name)
        mov rdi, rax
        mov esi, 23
        mov rdx, rbp
        mov rcx, qword [rsp + 512]
        call pb_put_bytes_field

        // Add DebugAnnotation for pc (field 4) if pc != 0
        mov r8, qword [r14 + ev.KtrEvent.pc]
        test r8, r8
        jz .pe_te_done
        // Build tiny DebugAnnotation at [rsp+160]: { name="pc" (field 10), pointer_value=pc (field 7) }
        mov r9, rax                     // save te_cursor
        lea rdi, [rsp + 160]
        mov esi, 10
        lea rdx, [s_da_pc]
        mov ecx, 2
        call pb_put_bytes_field
        mov rdi, rax
        mov esi, 7
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov rsi, r8
        call pb_put_varint
        lea rcx, [rsp + 160]
        sub rax, rcx                    // da_len
        mov rdi, r9
        mov esi, 4
        lea rdx, [rsp + 160]
        mov rcx, rax
        call pb_put_bytes_field
        jmp .pe_te_done

    .pe_te_counter:
        // Counter event: field 30 (counter_value = raw_count in addr)
        mov rdi, rax
        mov esi, 30
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov rsi, qword [r14 + ev.KtrEvent.addr]
        call pb_put_varint

    .pe_te_done:
        lea rcx, [rsp + 0]
        sub rax, rcx
        mov rbx, rax                    // te_len

        // Build TracePacket at [rsp+192]:
        //   field 8  (timestamp): local_tick
        //   field 58 (timestamp_clock_id): PF_CLOCK_MONOTONIC (6)
        //   field 10 (trusted_packet_sequence_id): 1
        //   field 11 (track_event): te_buf
        lea rdi, [rsp + 192]
        mov esi, 8
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov rsi, qword [r14 + ev.KtrEvent.local_tick]
        call pb_put_varint

        mov rdi, rax
        mov esi, 58
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov esi, PF_CLOCK_MONOTONIC
        call pb_put_varint

        mov rdi, rax
        mov esi, 10
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov esi, 1
        call pb_put_varint

        mov rdi, rax
        mov esi, 11
        lea rdx, [rsp + 0]
        mov rcx, rbx
        call pb_put_bytes_field

        lea rcx, [rsp + 192]
        sub rax, rcx                    // pkt_len

        // Wrap in Trace.packet (field 1) at [rsp+352]
        lea rdi, [rsp + 352]
        mov esi, 1
        lea rdx, [rsp + 192]
        mov rcx, rax
        call pb_put_bytes_field
        lea rdx, [rsp + 352]
        sub rax, rdx

        mov rdi, r12
        // call write_fn(write_ctx, out_buf, len)
        mov rdi, r13
        lea rsi, [rsp + 352]
        mov rdx, rax
        call r12                        // advise:contract export_write_cb
        test rax, rax
        js .pe_ret

        // If EVT_PERF_IBS_OP with DC miss latency > 0, also emit a counter event on PF_TRACK_LOAD_LAT!
        cmp word [r14 + ev.KtrEvent.kind], pabi.EVT_PERF_IBS_OP
        jne .pe_ok
        mov r8, qword [r14 + ev.KtrEvent.value]
        test r8, pabi.IBS_OP_DATA3_DC_MISS
        jz .pe_ok
        shr r8, 32
        and r8d, 0xFFFF                 // dc_miss_lat
        test r8d, r8d
        jz .pe_ok

        // Build counter TrackEvent at [rsp+0]
        lea rdi, [rsp + 0]
        mov esi, 9
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov esi, PF_TE_COUNTER
        call pb_put_varint
        mov rdi, rax
        mov esi, 11
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov esi, PF_TRACK_LOAD_LAT
        call pb_put_varint
        mov rdi, rax
        mov esi, 30
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov rsi, r8
        call pb_put_varint
        lea rcx, [rsp + 0]
        sub rax, rcx
        mov rbx, rax

        // TracePacket at [rsp+192]
        lea rdi, [rsp + 192]
        mov esi, 8
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov rsi, qword [r14 + ev.KtrEvent.local_tick]
        call pb_put_varint
        mov rdi, rax
        mov esi, 58
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov esi, PF_CLOCK_MONOTONIC
        call pb_put_varint
        mov rdi, rax
        mov esi, 10
        mov edx, PB_WIRE_VARINT
        call pb_put_tag
        mov rdi, rax
        mov esi, 1
        call pb_put_varint
        mov rdi, rax
        mov esi, 11
        lea rdx, [rsp + 0]
        mov rcx, rbx
        call pb_put_bytes_field
        lea rcx, [rsp + 192]
        sub rax, rcx

        lea rdi, [rsp + 352]
        mov esi, 1
        lea rdx, [rsp + 192]
        mov rcx, rax
        call pb_put_bytes_field
        lea rdx, [rsp + 352]
        sub rax, rdx

        mov rdi, r13
        lea rsi, [rsp + 352]
        mov rdx, rax
        call r12                        // advise:contract export_write_cb
        jmp .pe_ret

    .pe_ok:
        xor eax, eax
    .pe_ret:
        add rsp, 520
        pop rbp
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // export_ktr_to_perfetto(rdi=KtrReader*, rsi=write_fn, rdx=write_ctx, rcx=ev_buf, r8=ev_cap) -> rax=events_exported or <0
    export_ktr_to_perfetto:
        push rbx
        push r12
        push r13
        push r14
        push r15
        push rbp
        sub rsp, 168                    // [rsp+0..96): KtrChunkHeader, [rsp+96]: ev_buf, [rsp+104]: ev_cap, [rsp+112]: exported

        mov r12, rdi                    // KtrReader*
        mov r13, rsi                    // write_fn
        mov r14, rdx                    // write_ctx
        mov qword [rsp + 96], rcx       // ev_buf
        mov qword [rsp + 104], r8       // ev_cap
        mov qword [rsp + 112], 0        // exported = 0

        // 1. Emit TrackDescriptors (deterministic order)
        mov rdi, r13
        mov rsi, r14
        mov edx, PF_TRACK_MAIN
        lea rcx, [s_trk_main]
        mov r8d, S_TRK_MAIN_LEN
        xor r9d, r9d
        call pf_emit_track_desc
        test rax, rax
        js .ep_err

        mov rdi, r13
        mov rsi, r14
        mov edx, PF_TRACK_IBS_OP
        lea rcx, [s_trk_ibs_op]
        mov r8d, S_TRK_IBS_OP_LEN
        xor r9d, r9d
        call pf_emit_track_desc
        test rax, rax
        js .ep_err

        mov rdi, r13
        mov rsi, r14
        mov edx, PF_TRACK_IBS_FETCH
        lea rcx, [s_trk_ibs_fet]
        mov r8d, S_TRK_IBS_FET_LEN
        xor r9d, r9d
        call pf_emit_track_desc
        test rax, rax
        js .ep_err

        mov rdi, r13
        mov rsi, r14
        mov edx, PF_TRACK_LBR
        lea rcx, [s_trk_lbr]
        mov r8d, S_TRK_LBR_LEN
        xor r9d, r9d
        call pf_emit_track_desc
        test rax, rax
        js .ep_err

        mov rdi, r13
        mov rsi, r14
        mov edx, PF_TRACK_LOAD_LAT
        lea rcx, [s_trk_load_lat]
        mov r8d, S_TRK_LOAD_LAT_LEN
        mov r9d, 1
        call pf_emit_track_desc
        test rax, rax
        js .ep_err

        // Counter tracks 0..8
        xor ebx, ebx
    .ep_cnt_td:
        cmp ebx, pabi.PERF_CNT_MAX
        jae .ep_stream
        mov rdi, r13
        mov rsi, r14
        lea edx, [rbx + PF_TRACK_CNT_BASE]
        lea rax, [pf_cnt_name_ptrs]
        mov rcx, qword [rax + rbx * 8]
        lea rax, [pf_cnt_name_lens]
        mov r8, qword [rax + rbx * 8]
        mov r9d, 1
        call pf_emit_track_desc
        test rax, rax
        js .ep_err
        inc ebx
        jmp .ep_cnt_td

    .ep_stream:
        // Reset reader cursor to first chunk (offset 128)
        mov qword [r12 + rdr.KtrReader.cur_offset], fmt.KtrFileHeader.SIZE

    .ep_chunk_lp:
        mov rdi, r12
        mov rsi, rsp                    // KtrChunkHeader*
        mov rdx, qword [rsp + 96]       // ev_buf
        mov rcx, qword [rsp + 104]      // ev_cap
        call rdr.ktr_reader_next_chunk
        cmp rax, fmt.KTR_ERR_EOF
        je .ep_done
        test rax, rax
        js .ep_ktr_err

        movzx eax, word [rsp + fmt.KtrChunkHeader.kind]
        cmp eax, fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .ep_chunk_lp

        mov r15d, dword [rsp + fmt.KtrChunkHeader.item_count]
        xor ebx, ebx
        mov rbp, qword [rsp + 96]
    .ep_ev_lp:
        cmp ebx, r15d
        jae .ep_chunk_lp

        mov rdi, r13
        mov rsi, r14
        mov rdx, rbp
        call pf_emit_ktr_event
        test rax, rax
        js .ep_err

        inc qword [rsp + 112]
        add rbp, ev.KtrEvent.SIZE
        inc ebx
        jmp .ep_ev_lp

    .ep_done:
        mov rax, qword [rsp + 112]
        jmp .ep_ret
    .ep_ktr_err:
        mov rax, EXP_ERR_KTR
        jmp .ep_ret
    .ep_err:
        mov rax, EXP_ERR_IO
    .ep_ret:
        add rsp, 168
        pop rbp
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // ---- Chrome Trace Event JSON Fallback Exporter ----

    // Internal helper: append decimal u64 to [rdi], returns new rdi
    contract json_put_u64
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, flags
        stack_max 32
        stack_net 0
    end
    json_put_u64:
        sub rsp, 32
        mov rax, rsi
        xor ecx, ecx
        test rax, rax
        jnz .ju_div
        mov byte [rdi], '0'
        inc rdi
        mov rax, rdi
        add rsp, 32
        ret
    .ju_div:
        mov r8d, 10
    .ju_lp:
        xor edx, edx
        div r8
        add dl, '0'
        mov byte [rsp + rcx], dl
        inc rcx
        test rax, rax
        jnz .ju_lp
    .ju_rev:
        dec rcx
        mov al, byte [rsp + rcx]
        mov byte [rdi], al
        inc rdi
        test rcx, rcx
        jnz .ju_rev
        mov rax, rdi
        add rsp, 32
        ret

    // Internal helper: append hex u64 (16 or minimal digits) to [rdi], returns new rdi
    contract json_put_hex64
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, flags
        stack_max 0
        stack_net 0
    end
    json_put_hex64:
        lea r8, [s_hex_digits]
        mov ecx, 16
    .jh_lp:
        rol rsi, 4
        mov eax, esi
        and eax, 0x0f
        mov al, byte [r8 + rax]
        mov byte [rdi], al
        inc rdi
        dec ecx
        jnz .jh_lp
        mov rax, rdi
        ret

    // Internal helper: copy len bytes from rsi to rdi, returns new rdi
    contract json_put_bytes
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rsi, rdi, flags
        stack_max 0
        stack_net 0
    end
    json_put_bytes:
        mov rcx, rdx
        rep movsb
        mov rax, rdi
        ret

    // export_ktr_to_chrome_json(rdi=KtrReader*, rsi=write_fn, rdx=write_ctx, rcx=ev_buf, r8=ev_cap) -> rax=events_exported or <0
    export_ktr_to_chrome_json:
        push rbx
        push r12
        push r13
        push r14
        push r15
        push rbp
        sub rsp, 440                    // [rsp+0..96): KtrChunkHeader, [rsp+96..352): line_buf, [rsp+352]: ev_buf, [rsp+360]: ev_cap, [rsp+368]: exported, [rsp+376]: ev_cnt

        mov r12, rdi                    // KtrReader*
        mov r13, rsi                    // write_fn
        mov r14, rdx                    // write_ctx
        mov qword [rsp + 352], rcx      // ev_buf
        mov qword [rsp + 360], r8       // ev_cap
        mov qword [rsp + 368], 0        // exported = 0

        // Emit header: {"traceEvents":[\n
        mov rdi, r14
        lea rsi, [s_json_open]
        mov edx, S_JSON_OPEN_LEN
        call r13                        // advise:contract export_write_cb
        test rax, rax
        js .ej_err

        mov qword [r12 + rdr.KtrReader.cur_offset], fmt.KtrFileHeader.SIZE

    .ej_chunk_lp:
        mov rdi, r12
        mov rsi, rsp
        mov rdx, qword [rsp + 352]
        mov rcx, qword [rsp + 360]
        call rdr.ktr_reader_next_chunk
        cmp rax, fmt.KTR_ERR_EOF
        je .ej_finish
        test rax, rax
        js .ej_ktr_err

        movzx eax, word [rsp + fmt.KtrChunkHeader.kind]
        cmp eax, fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .ej_chunk_lp

        mov eax, dword [rsp + fmt.KtrChunkHeader.item_count]
        mov qword [rsp + 376], rax
        xor ebx, ebx
        mov rbp, qword [rsp + 352]

    .ej_ev_lp:
        cmp rbx, qword [rsp + 376]
        jae .ej_chunk_lp

        // Comma separator if exported > 0
        cmp qword [rsp + 368], 0
        je .ej_no_comma
        mov rdi, r14
        lea rsi, [s_json_comma]
        mov edx, 2
        call r13                        // advise:contract export_write_cb
        test rax, rax
        js .ej_err
    .ej_no_comma:

        // Format one JSON line into [rsp+96..352)
        lea rdi, [rsp + 96]
        lea rsi, [s_j_pre]
        mov edx, 9
        call json_put_bytes

        // Name & ph based on kind
        movzx eax, word [rbp + ev.KtrEvent.kind]
        cmp eax, pabi.EVT_PERF_COUNTER
        je .ej_nm_cnt
        cmp eax, pabi.EVT_PERF_IBS_OP
        je .ej_nm_ibs_op
        cmp eax, pabi.EVT_PERF_IBS_FETCH
        je .ej_nm_ibs_fet
        cmp eax, pabi.EVT_PERF_LBR
        je .ej_nm_lbr
        cmp eax, ev.EVT_PERF_SAMPLE
        je .ej_nm_smp
        cmp eax, ev.EVT_LOSS
        je .ej_nm_loss
        cmp eax, ev.EVT_CLOCK_CAL
        je .ej_nm_cal
        lea rsi, [s_ev_other]
        mov edx, 9
        mov r15d, 'i'
        jmp .ej_put_nm
    .ej_nm_cnt:
        mov rcx, qword [rbp + ev.KtrEvent.pc]
        cmp rcx, pabi.PERF_CNT_MAX
        jb .ej_cnt_ok
        xor ecx, ecx
    .ej_cnt_ok:
        lea r8, [pf_cnt_name_ptrs]
        mov rsi, qword [r8 + rcx * 8]
        lea r8, [pf_cnt_name_lens]
        mov rdx, qword [r8 + rcx * 8]
        mov r15d, 'C'
        jmp .ej_put_nm
    .ej_nm_ibs_op:
        lea rsi, [s_ev_ibs_op]
        mov edx, 6
        mov r15d, 'i'
        jmp .ej_put_nm
    .ej_nm_ibs_fet:
        lea rsi, [s_ev_ibs_fet]
        mov edx, 9
        mov r15d, 'i'
        jmp .ej_put_nm
    .ej_nm_lbr:
        lea rsi, [s_ev_lbr]
        mov edx, 10
        mov r15d, 'i'
        jmp .ej_put_nm
    .ej_nm_smp:
        lea rsi, [s_ev_sample]
        mov edx, 10
        mov r15d, 'i'
        jmp .ej_put_nm
    .ej_nm_loss:
        lea rsi, [s_ev_loss]
        mov edx, 9
        mov r15d, 'i'
        jmp .ej_put_nm
    .ej_nm_cal:
        lea rsi, [s_ev_cal]
        mov edx, 9
        mov r15d, 'i'
    .ej_put_nm:
        lea rdi, [rsp + 105]            // 96 + 9 (length of s_j_pre)
        call json_put_bytes

        // ","cat":"kdb","ph":"
        mov rdi, rax
        lea rsi, [s_j_cat]
        mov edx, 20
        call json_put_bytes
        mov byte [rax], r15b
        inc rax

        // ","ts": <local_tick / 1000> (microseconds)
        mov rdi, rax
        lea rsi, [s_j_ts]
        mov edx, 7
        call json_put_bytes
        mov rdi, rax
        mov rax, qword [rbp + ev.KtrEvent.local_tick]
        xor edx, edx
        mov ecx, 1000
        div rcx
        mov rsi, rax
        call json_put_u64

        // ,"pid":1,"tid":<actor_id>
        mov rdi, rax
        lea rsi, [s_j_pid]
        mov edx, 15
        call json_put_bytes
        mov rdi, rax
        mov esi, dword [rbp + ev.KtrEvent.actor_id]
        call json_put_u64

        cmp r15d, 'C'
        je .ej_cnt_args

        // Instant args: ,"args":{"pc":"0x...","addr":"0x...","evid":...,"val":...}}
        mov rdi, rax
        lea rsi, [s_j_args_i]
        mov edx, 17
        call json_put_bytes
        mov rdi, rax
        mov rsi, qword [rbp + ev.KtrEvent.pc]
        call json_put_hex64
        mov rdi, rax
        lea rsi, [s_j_addr]
        mov edx, 12
        call json_put_bytes
        mov rdi, rax
        mov rsi, qword [rbp + ev.KtrEvent.addr]
        call json_put_hex64
        mov rdi, rax
        lea rsi, [s_j_evid]
        mov edx, 9
        call json_put_bytes
        mov rdi, rax
        movzx esi, word [rbp + ev.KtrEvent.evidence_flags]
        call json_put_u64
        mov rdi, rax
        lea rsi, [s_j_val]
        mov edx, 7
        call json_put_bytes
        mov rdi, rax
        mov rsi, qword [rbp + ev.KtrEvent.value]
        call json_put_u64
        mov rdi, rax
        lea rsi, [s_j_end]
        mov edx, 2
        call json_put_bytes
        jmp .ej_write_ln

    .ej_cnt_args:
        mov rdi, rax
        lea rsi, [s_j_args_c]
        mov edx, 17
        call json_put_bytes
        mov rdi, rax
        mov rsi, qword [rbp + ev.KtrEvent.addr]
        call json_put_u64
        mov rdi, rax
        lea rsi, [s_j_end]
        mov edx, 2
        call json_put_bytes

    .ej_write_ln:
        lea rsi, [rsp + 96]
        sub rax, rsi
        mov rdi, r14
        mov rdx, rax
        call r13                        // advise:contract export_write_cb
        test rax, rax
        js .ej_err

        inc qword [rsp + 368]
        add rbp, ev.KtrEvent.SIZE
        inc rbx
        jmp .ej_ev_lp

    .ej_finish:
        mov rdi, r14
        lea rsi, [s_json_close]
        mov edx, S_JSON_CLOSE_LEN
        call r13                        // advise:contract export_write_cb
        test rax, rax
        js .ej_err
        mov rax, qword [rsp + 368]
        jmp .ej_ret

    .ej_ktr_err:
        mov rax, EXP_ERR_KTR
        jmp .ej_ret
    .ej_err:
        mov rax, EXP_ERR_IO
    .ej_ret:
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
