// tools/defogger/capture/perf/ktr_emit.asm — Layer 2: Perf record -> KTR event conversion
// Dependencies: tools/defogger/api/event.asm, tools/defogger/trace/format.asm, tools/defogger/trace/writer.asm,
//               tools/defogger/capture/perf/abi.asm, tools/defogger/capture/perf/sys.asm
// Regions: text

import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/trace/writer.asm" as wr
import "defogger/capture/perf/abi.asm" as pabi
import "defogger/capture/perf/sys.asm" as psys

if_arch x86
    bits 64
end

// Caller-owned emitter context (64 bytes)
struct PerfKtrEmitCtx
    writer:          u64     // KtrWriter*
    stat_seq:        u64
    pmc_samples:     u64
    lbr_entries:     u64
    ibs_op_samples:  u64
    ibs_fet_samples: u64
    lost_events:     u64
    cal_pairs:       u64
end
assert PerfKtrEmitCtx.SIZE == 64

if_arch x86_64
    contract perf_ktr_init
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract perf_ktr_emit_clock_cal
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4928
        stack_net 0
    end
    contract perf_ktr_emit_load_bias
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4800
        stack_net 0
    end
    contract perf_ktr_emit_stat_group
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4800
        stack_net 0
    end
    contract perf_ktr_on_pmc_record
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4928
        stack_net 0
    end
    contract perf_ktr_on_ibs_op_record
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4928
        stack_net 0
    end
    contract perf_ktr_on_ibs_fetch_record
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4928
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // perf_ktr_init(rdi=PerfKtrEmitCtx*, rsi=KtrWriter*)
    perf_ktr_init:
        xor eax, eax
        mov qword [rdi + 0], rsi
        mov qword [rdi + 8], rax
        mov qword [rdi + 16], rax
        mov qword [rdi + 24], rax
        mov qword [rdi + 32], rax
        mov qword [rdi + 40], rax
        mov qword [rdi + 48], rax
        mov qword [rdi + 56], rax
        mov dword [rsi + wr.KtrWriter.clock_id], pabi.CLOCK_MONOTONIC_ID
        ret

    // perf_ktr_emit_clock_cal(rdi=PerfKtrEmitCtx*) -> rax=KTR_OK or err
    // Captures bracketed CLOCK_MONOTONIC <-> RDTSC pair and writes both a
    // KTR_CHUNK_CLOCK_CAL metadata chunk and an EVT_CLOCK_CAL event.
    perf_ktr_emit_clock_cal:
        push rbx
        push r12
        sub rsp, 168                    // [rsp+0..24): cal_pair, [rsp+32..96): KtrClockCal, [rsp+96..160): KtrEvent

        mov rbx, rdi                    // PerfKtrEmitCtx*
        mov r12, qword [rbx + PerfKtrEmitCtx.writer]

        mov rdi, rsp
        call psys.sys_read_clock_cal_pair

        // Zero KtrClockCal (64 bytes)
        xor eax, eax
        mov ecx, 8
        lea rdi, [rsp + 32]
    .cc_z1:
        mov qword [rdi], rax
        add rdi, 8
        dec ecx
        jnz .cc_z1

        mov dword [rsp + 32 + ev.KtrClockCal.clock_a], pabi.CLOCK_TSC_ID
        mov dword [rsp + 32 + ev.KtrClockCal.epoch_a], 0
        mov rax, qword [rsp + 8]        // tsc_mid
        mov qword [rsp + 32 + ev.KtrClockCal.tick_a], rax
        mov dword [rsp + 32 + ev.KtrClockCal.clock_b], pabi.CLOCK_MONOTONIC_ID
        mov dword [rsp + 32 + ev.KtrClockCal.epoch_b], 0
        mov rax, qword [rsp + 0]        // mono_before
        mov qword [rsp + 32 + ev.KtrClockCal.tick_b_min], rax
        mov rax, qword [rsp + 16]       // mono_after
        mov qword [rsp + 32 + ev.KtrClockCal.tick_b_max], rax
        mov dword [rsp + 32 + ev.KtrClockCal.method], 1     // bracketed RDTSC/CLOCK_MONOTONIC

        // Write KTR_CHUNK_CLOCK_CAL metadata chunk
        mov rdi, r12
        mov esi, fmt.KTR_CHUNK_CLOCK_CAL
        mov edx, pabi.SRC_PERF_STAT
        lea rcx, [rsp + 32]
        mov r8d, ev.KtrClockCal.SIZE
        call wr.ktr_writer_write_meta
        test rax, rax
        js .cc_ret

        // Also emit EVT_CLOCK_CAL event on timeline
        mov word  [rsp + 96 + ev.KtrEvent.kind], ev.EVT_CLOCK_CAL
        mov word  [rsp + 96 + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED
        mov dword [rsp + 96 + ev.KtrEvent.source_id], pabi.SRC_PERF_STAT
        mov rax, qword [rbx + PerfKtrEmitCtx.stat_seq]
        inc qword [rbx + PerfKtrEmitCtx.stat_seq]
        mov qword [rsp + 96 + ev.KtrEvent.source_seq], rax
        mov rax, qword [rsp + 0]        // mono_before
        mov qword [rsp + 96 + ev.KtrEvent.local_tick], rax
        mov dword [rsp + 96 + ev.KtrEvent.actor_id], 0
        mov dword [rsp + 96 + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_UNKNOWN
        mov rax, qword [rsp + 8]        // tsc_mid
        mov qword [rsp + 96 + ev.KtrEvent.pc], rax
        mov rax, qword [rsp + 0]        // mono_before
        mov qword [rsp + 96 + ev.KtrEvent.addr], rax
        mov rax, qword [rsp + 16]       // mono_after
        mov qword [rsp + 96 + ev.KtrEvent.value], rax
        mov qword [rsp + 96 + ev.KtrEvent.aux], 1           // method=1
        mov rdi, r12
        lea rsi, [rsp + 96]
        call wr.ktr_writer_append_event
        test rax, rax
        js .cc_ret

        inc qword [rbx + PerfKtrEmitCtx.cal_pairs]
        xor eax, eax
    .cc_ret:
        add rsp, 168
        pop r12
        pop rbx
        ret

    // perf_ktr_emit_load_bias(rdi=PerfKtrEmitCtx*, rsi=pid, rdx=load_base, rcx=map_end) -> rax=KTR_OK or err
    perf_ktr_emit_load_bias:
        sub rsp, 40                     // [rsp..rsp+32): PerfLoadBiasRec
        mov dword [rsp + pabi.PerfLoadBiasRec.magic], pabi.PERF_LOAD_BIAS_MAGIC
        mov dword [rsp + pabi.PerfLoadBiasRec.version], 1
        mov dword [rsp + pabi.PerfLoadBiasRec.pid], esi
        mov dword [rsp + pabi.PerfLoadBiasRec.flags], 0
        mov qword [rsp + pabi.PerfLoadBiasRec.load_base], rdx
        mov qword [rsp + pabi.PerfLoadBiasRec.map_end], rcx

        mov rdi, qword [rdi + PerfKtrEmitCtx.writer]
        mov esi, fmt.KTR_CHUNK_PROVENANCE
        mov edx, pabi.SRC_PERF_STAT
        mov rcx, rsp
        mov r8d, pabi.PerfLoadBiasRec.SIZE
        call wr.ktr_writer_write_meta
        add rsp, 40
        ret

    // perf_ktr_emit_stat_group(rdi=PerfKtrEmitCtx*, rsi=PerfStatGroup*, rdx=pid, rcx=ts_ns) -> rax=KTR_OK or err
    perf_ktr_emit_stat_group:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 80                     // [rsp+0..64): KtrEvent, [rsp+64]: pid, [rsp+72]: ts_ns

        mov r12, rdi                    // PerfKtrEmitCtx*
        mov r13, rsi                    // PerfStatGroup*
        mov qword [rsp + 64], rdx       // pid
        mov qword [rsp + 72], rcx       // ts_ns
        mov r14, qword [r12 + PerfKtrEmitCtx.writer]
        xor r15d, r15d                  // i = 0

    .es_loop:
        cmp r15d, dword [r13 + pabi.PerfStatGroup.count]
        jae .es_ok

        mov eax, r15d
        shl rax, 6
        lea rbx, [r13 + pabi.PerfStatGroup.slots + rax]
        cmp dword [rbx + pabi.PerfCounterSlot.available], 0
        je .es_next

        mov word  [rsp + ev.KtrEvent.kind], pabi.EVT_PERF_COUNTER
        mov ax, ev.EVID_OBSERVED
        cmp dword [rbx + pabi.PerfCounterSlot.multiplexed], 0
        je .es_evid_ok
        or ax, ev.EVID_PARTIAL          // multiplexed: explicitly mark partial
    .es_evid_ok:
        mov word  [rsp + ev.KtrEvent.evidence_flags], ax
        mov dword [rsp + ev.KtrEvent.source_id], pabi.SRC_PERF_STAT
        mov rax, qword [r12 + PerfKtrEmitCtx.stat_seq]
        inc qword [r12 + PerfKtrEmitCtx.stat_seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        mov rax, qword [rsp + 72]
        mov qword [rsp + ev.KtrEvent.local_tick], rax
        mov eax, dword [rsp + 64]
        mov dword [rsp + ev.KtrEvent.actor_id], eax
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_UNKNOWN
        mov eax, dword [rbx + pabi.PerfCounterSlot.counter_id]
        mov qword [rsp + ev.KtrEvent.pc], rax
        mov rax, qword [rbx + pabi.PerfCounterSlot.raw_value]
        mov qword [rsp + ev.KtrEvent.addr], rax
        mov rax, qword [rbx + pabi.PerfCounterSlot.time_enabled]
        mov qword [rsp + ev.KtrEvent.value], rax
        mov rax, qword [rbx + pabi.PerfCounterSlot.time_running]
        mov qword [rsp + ev.KtrEvent.aux], rax

        mov rdi, r14
        mov rsi, rsp
        call wr.ktr_writer_append_event
        test rax, rax
        js .es_ret

    .es_next:
        inc r15d
        jmp .es_loop

    .es_ok:
        xor eax, eax
    .es_ret:
        add rsp, 80
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // perf_ktr_on_pmc_record(rdi=PerfKtrEmitCtx*, rsi=PerfRing*, rdx=rec_buf*, rcx=rec_size) -> rax=0
    // Parses PERF_RECORD_SAMPLE (IP|TID|TIME|ADDR[|BRANCH_STACK]) and PERF_RECORD_LOST.
    perf_ktr_on_pmc_record:
        push rbx
        push r12
        push r13
        push r14
        push r15
        push rbp
        sub rsp, 120                    // [rsp+0..64): KtrEvent, [rsp+64..112): KtrLossRecord

        mov r12, rdi                    // PerfKtrEmitCtx*
        mov r13, rsi                    // PerfRing*
        mov r14, rdx                    // rec_buf*
        mov r15, rcx                    // rec_size
        mov rbp, qword [r12 + PerfKtrEmitCtx.writer]

        mov eax, dword [r14 + pabi.PerfEventHeader.type]
        cmp eax, pabi.PERF_RECORD_LOST
        je .pm_lost
        cmp eax, pabi.PERF_RECORD_SAMPLE
        jne .pm_done

        // PERF_RECORD_SAMPLE layout for IP|TID|TIME|ADDR[|BRANCH_STACK]:
        //   +8:  u64 ip
        //   +16: u32 pid, u32 tid
        //   +24: u64 time (CLOCK_MONOTONIC ns)
        //   +32: u64 addr
        //   +40: if BRANCH_STACK: u64 bnr, PerfBranchEntry[bnr] (24 bytes each)
        cmp r15, 40
        jb .pm_done

        mov word  [rsp + ev.KtrEvent.kind], ev.EVT_PERF_SAMPLE
        mov word  [rsp + ev.KtrEvent.evidence_flags], ev.EVID_SAMPLED
        mov eax, dword [r13 + pabi.PerfRing.source_id]
        mov dword [rsp + ev.KtrEvent.source_id], eax
        mov rbx, qword [r13 + pabi.PerfRing.seq]
        inc qword [r13 + pabi.PerfRing.seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rbx
        mov rax, qword [r14 + 24]       // time
        mov qword [rsp + ev.KtrEvent.local_tick], rax
        mov eax, dword [r14 + 20]       // tid
        mov dword [rsp + ev.KtrEvent.actor_id], eax
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rax, qword [r14 + 8]        // ip
        mov qword [rsp + ev.KtrEvent.pc], rax
        mov rax, qword [r14 + 32]       // addr
        mov qword [rsp + ev.KtrEvent.addr], rax
        mov qword [rsp + ev.KtrEvent.value], pabi.AMD_EVT_CYCLES
        movzx eax, word [r14 + pabi.PerfEventHeader.misc]
        mov qword [rsp + ev.KtrEvent.aux], rax

        mov rdi, rbp
        mov rsi, rsp
        call wr.ktr_writer_append_event
        inc qword [r12 + PerfKtrEmitCtx.pmc_samples]

        // Check if BRANCH_STACK is present
        test qword [r13 + pabi.PerfRing.sample_type], pabi.PERF_SAMPLE_BRANCH_STACK
        jz .pm_done
        cmp r15, 48
        jb .pm_done

        mov r8, qword [r14 + 40]        // bnr (number of LBR entries, up to 16 on Zen 4)
        cmp r8, 32
        jbe .pm_bnr_ok
        mov r8d, 32
    .pm_bnr_ok:
        // Validate rec_size >= 48 + bnr * 24
        mov rax, r8
        imul rax, rax, 24
        add rax, 48
        cmp rax, r15
        ja .pm_done

        // Emit each LBR entry as EVT_PERF_LBR (keeping same source_id to avoid chunk thrash)
        // aux = (sample_seq << 32) | (idx << 16) | bnr
        xor r9d, r9d                    // idx = 0
    .pm_lbr_lp:
        cmp r9, r8
        jae .pm_done

        mov rax, r9
        imul rax, rax, 24
        lea r10, [r14 + 48 + rax]       // PerfBranchEntry*

        mov word  [rsp + ev.KtrEvent.kind], pabi.EVT_PERF_LBR
        mov word  [rsp + ev.KtrEvent.evidence_flags], ev.EVID_SAMPLED
        mov eax, dword [r13 + pabi.PerfRing.source_id]
        mov dword [rsp + ev.KtrEvent.source_id], eax
        mov rax, qword [r13 + pabi.PerfRing.seq]
        inc qword [r13 + pabi.PerfRing.seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        mov rax, qword [r14 + 24]       // time
        mov qword [rsp + ev.KtrEvent.local_tick], rax
        mov eax, dword [r14 + 20]       // tid
        mov dword [rsp + ev.KtrEvent.actor_id], eax
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rax, qword [r10 + pabi.PerfBranchEntry.from_ip]
        mov qword [rsp + ev.KtrEvent.pc], rax
        mov rax, qword [r10 + pabi.PerfBranchEntry.to_ip]
        mov qword [rsp + ev.KtrEvent.addr], rax
        mov rax, qword [r10 + pabi.PerfBranchEntry.flags]
        mov qword [rsp + ev.KtrEvent.value], rax

        // Pack aux = (rbx << 32) | (r9 << 16) | r8
        mov rax, rbx
        shl rax, 32
        mov rcx, r9
        shl rcx, 16
        or rax, rcx
        or rax, r8
        mov qword [rsp + ev.KtrEvent.aux], rax

        // Save r8, r9 across call
        mov qword [rsp + 64], r8
        mov qword [rsp + 72], r9
        mov rdi, rbp
        mov rsi, rsp
        call wr.ktr_writer_append_event
        mov r8, qword [rsp + 64]
        mov r9, qword [rsp + 72]

        inc qword [r12 + PerfKtrEmitCtx.lbr_entries]
        inc r9
        jmp .pm_lbr_lp

    .pm_lost:
        // PERF_RECORD_LOST: +8: u64 id, +16: u64 lost_count
        cmp r15, 24
        jb .pm_done
        mov rbx, qword [r14 + 16]       // lost_count
        add qword [r13 + pabi.PerfRing.lost_count], rbx
        add qword [r12 + PerfKtrEmitCtx.lost_events], rbx

        // Emit EVT_LOSS event
        mov word  [rsp + ev.KtrEvent.kind], ev.EVT_LOSS
        mov word  [rsp + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED
        mov eax, dword [r13 + pabi.PerfRing.source_id]
        mov dword [rsp + ev.KtrEvent.source_id], eax
        mov rax, qword [r13 + pabi.PerfRing.seq]
        inc qword [r13 + pabi.PerfRing.seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        mov qword [rsp + ev.KtrEvent.local_tick], 0
        mov dword [rsp + ev.KtrEvent.actor_id], 0
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_UNKNOWN
        mov qword [rsp + ev.KtrEvent.pc], 0
        mov qword [rsp + ev.KtrEvent.addr], 0
        mov qword [rsp + ev.KtrEvent.value], rbx
        mov qword [rsp + ev.KtrEvent.aux], ev.LOSS_REASON_RING_FULL
        mov rdi, rbp
        mov rsi, rsp
        call wr.ktr_writer_append_event

        // Also emit KTR_CHUNK_LOSS metadata record
        mov eax, dword [r13 + pabi.PerfRing.source_id]
        mov dword [rsp + 64 + ev.KtrLossRecord.source_id], eax
        mov dword [rsp + 64 + ev.KtrLossRecord.reason_code], ev.LOSS_REASON_RING_FULL
        mov rax, qword [r13 + pabi.PerfRing.seq]
        mov qword [rsp + 64 + ev.KtrLossRecord.first_lost_seq], rax
        mov qword [rsp + 64 + ev.KtrLossRecord.lost_count], rbx
        mov qword [rsp + 64 + ev.KtrLossRecord.tick_start], 0
        mov qword [rsp + 64 + ev.KtrLossRecord.tick_end], 0
        mov dword [rsp + 64 + ev.KtrLossRecord.flags], 0
        mov dword [rsp + 64 + ev.KtrLossRecord.reserved], 0
        mov rdi, rbp
        mov esi, fmt.KTR_CHUNK_LOSS
        mov edx, dword [r13 + pabi.PerfRing.source_id]
        lea rcx, [rsp + 64]
        mov r8d, ev.KtrLossRecord.SIZE
        call wr.ktr_writer_write_meta

    .pm_done:
        xor eax, eax
        add rsp, 120
        pop rbp
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // perf_ktr_on_ibs_op_record(rdi=PerfKtrEmitCtx*, rsi=PerfRing*, rdx=rec_buf*, rcx=rec_size) -> rax=0
    // Parses PERF_RECORD_SAMPLE (IP|TID|TIME|RAW) for AMD IBS Op PMU.
    perf_ktr_on_ibs_op_record:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 80                     // [rsp+0..64): KtrEvent

        mov r12, rdi                    // PerfKtrEmitCtx*
        mov r13, rsi                    // PerfRing*
        mov r14, rdx                    // rec_buf*
        mov r15, rcx                    // rec_size

        mov eax, dword [r14 + pabi.PerfEventHeader.type]
        cmp eax, pabi.PERF_RECORD_LOST
        je .io_lost
        cmp eax, pabi.PERF_RECORD_SAMPLE
        jne .io_done

        // Layout: +8: ip(u64), +16: pid(u32), +20: tid(u32), +24: time(u64), +32: raw_sz(u32), +36: raw_data[...]
        cmp r15, 36 + pabi.IBS_OP_RAW_MIN_SIZE
        jb .io_done
        mov eax, dword [r14 + 32]       // raw_sz
        cmp eax, pabi.IBS_OP_RAW_MIN_SIZE
        jb .io_done

        lea rbx, [r14 + 36]             // raw payload base (caps at +0, regs[0..7] at +4..+68)

        mov word  [rsp + ev.KtrEvent.kind], pabi.EVT_PERF_IBS_OP
        mov word  [rsp + ev.KtrEvent.evidence_flags], ev.EVID_SAMPLED
        mov dword [rsp + ev.KtrEvent.source_id], pabi.SRC_PERF_IBS_OP
        mov rax, qword [r13 + pabi.PerfRing.seq]
        inc qword [r13 + pabi.PerfRing.seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        mov rax, qword [r14 + 24]       // time (CLOCK_MONOTONIC ns)
        mov qword [rsp + ev.KtrEvent.local_tick], rax
        mov eax, dword [r14 + 20]       // tid
        mov dword [rsp + ev.KtrEvent.actor_id], eax
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT

        // pc = IBS_OP_RIP (fall back to sample IP if 0)
        mov rax, qword [rbx + pabi.IBS_OP_OFF_RIP]
        test rax, rax
        jnz .io_rip_ok
        mov rax, qword [r14 + 8]
    .io_rip_ok:
        mov qword [rsp + ev.KtrEvent.pc], rax

        // addr = IBS_DC_LINAD (if valid bit 17 in DATA3, else 0)
        mov r8, qword [rbx + pabi.IBS_OP_OFF_DATA3]
        xor eax, eax
        test r8, pabi.IBS_OP_DATA3_DC_LINAD_VAL
        jz .io_addr_ok
        mov rax, qword [rbx + pabi.IBS_OP_OFF_DC_LINAD]
    .io_addr_ok:
        mov qword [rsp + ev.KtrEvent.addr], rax

        // value = IBS_OP_DATA3 (LdOp, StOp, DcMiss, L2Miss, DcMissLat in bits 32..47)
        mov qword [rsp + ev.KtrEvent.value], r8

        // aux = packed(comp_to_ret:16 [bits 0..15], tag_to_ret:16 [bits 16..31],
        //              br_flags:8 [bits 32..39], data_src:8 [bits 40..47], reserved:16)
        mov r9, qword [rbx + pabi.IBS_OP_OFF_DATA]
        mov r10, 0x000000FFFFFFFFFF     // low 40 bits = comp_to_ret(16) | tag_to_ret(16) | br_flags(8)
        and r9, r10
        mov rax, qword [rbx + pabi.IBS_OP_OFF_DATA2]
        and rax, 0x1F                   // Zen 4 data source (low 5 bits)
        shl rax, 40
        or r9, rax
        mov qword [rsp + ev.KtrEvent.aux], r9

        mov rdi, qword [r12 + PerfKtrEmitCtx.writer]
        mov rsi, rsp
        call wr.ktr_writer_append_event
        inc qword [r12 + PerfKtrEmitCtx.ibs_op_samples]
        jmp .io_done

    .io_lost:
        cmp r15, 24
        jb .io_done
        mov rbx, qword [r14 + 16]
        add qword [r13 + pabi.PerfRing.lost_count], rbx
        add qword [r12 + PerfKtrEmitCtx.lost_events], rbx
        mov word  [rsp + ev.KtrEvent.kind], ev.EVT_LOSS
        mov word  [rsp + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED
        mov dword [rsp + ev.KtrEvent.source_id], pabi.SRC_PERF_IBS_OP
        mov rax, qword [r13 + pabi.PerfRing.seq]
        inc qword [r13 + pabi.PerfRing.seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        mov qword [rsp + ev.KtrEvent.local_tick], 0
        mov dword [rsp + ev.KtrEvent.actor_id], 0
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_UNKNOWN
        mov qword [rsp + ev.KtrEvent.pc], 0
        mov qword [rsp + ev.KtrEvent.addr], 0
        mov qword [rsp + ev.KtrEvent.value], rbx
        mov qword [rsp + ev.KtrEvent.aux], ev.LOSS_REASON_RING_FULL
        mov rdi, qword [r12 + PerfKtrEmitCtx.writer]
        mov rsi, rsp
        call wr.ktr_writer_append_event

    .io_done:
        xor eax, eax
        add rsp, 80
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // perf_ktr_on_ibs_fetch_record(rdi=PerfKtrEmitCtx*, rsi=PerfRing*, rdx=rec_buf*, rcx=rec_size) -> rax=0
    // Parses PERF_RECORD_SAMPLE (IP|TID|TIME|RAW) for AMD IBS Fetch PMU.
    perf_ktr_on_ibs_fetch_record:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 80                     // [rsp+0..64): KtrEvent

        mov r12, rdi
        mov r13, rsi
        mov r14, rdx
        mov r15, rcx

        mov eax, dword [r14 + pabi.PerfEventHeader.type]
        cmp eax, pabi.PERF_RECORD_LOST
        je .if_lost
        cmp eax, pabi.PERF_RECORD_SAMPLE
        jne .if_done

        cmp r15, 36 + pabi.IBS_FETCH_RAW_MIN_SIZE
        jb .if_done
        mov eax, dword [r14 + 32]
        cmp eax, pabi.IBS_FETCH_RAW_MIN_SIZE
        jb .if_done

        lea rbx, [r14 + 36]

        mov word  [rsp + ev.KtrEvent.kind], pabi.EVT_PERF_IBS_FETCH
        mov word  [rsp + ev.KtrEvent.evidence_flags], ev.EVID_SAMPLED
        mov dword [rsp + ev.KtrEvent.source_id], pabi.SRC_PERF_IBS_FETCH
        mov rax, qword [r13 + pabi.PerfRing.seq]
        inc qword [r13 + pabi.PerfRing.seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        mov rax, qword [r14 + 24]
        mov qword [rsp + ev.KtrEvent.local_tick], rax
        mov eax, dword [r14 + 20]
        mov dword [rsp + ev.KtrEvent.actor_id], eax
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rax, qword [rbx + pabi.IBS_FETCH_OFF_LINAD]
        test rax, rax
        jnz .if_ip_ok
        mov rax, qword [r14 + 8]
    .if_ip_ok:
        mov qword [rsp + ev.KtrEvent.pc], rax
        mov rax, qword [rbx + pabi.IBS_FETCH_OFF_PHYSAD]
        mov qword [rsp + ev.KtrEvent.addr], rax
        mov rax, qword [rbx + pabi.IBS_FETCH_OFF_CTL]
        mov qword [rsp + ev.KtrEvent.value], rax
        mov rax, qword [rbx + pabi.IBS_FETCH_OFF_CTL_EXT]
        mov qword [rsp + ev.KtrEvent.aux], rax

        mov rdi, qword [r12 + PerfKtrEmitCtx.writer]
        mov rsi, rsp
        call wr.ktr_writer_append_event
        inc qword [r12 + PerfKtrEmitCtx.ibs_fet_samples]
        jmp .if_done

    .if_lost:
        cmp r15, 24
        jb .if_done
        mov rbx, qword [r14 + 16]
        add qword [r13 + pabi.PerfRing.lost_count], rbx
        add qword [r12 + PerfKtrEmitCtx.lost_events], rbx
        mov word  [rsp + ev.KtrEvent.kind], ev.EVT_LOSS
        mov word  [rsp + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED
        mov dword [rsp + ev.KtrEvent.source_id], pabi.SRC_PERF_IBS_FETCH
        mov rax, qword [r13 + pabi.PerfRing.seq]
        inc qword [r13 + pabi.PerfRing.seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        mov qword [rsp + ev.KtrEvent.local_tick], 0
        mov dword [rsp + ev.KtrEvent.actor_id], 0
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_UNKNOWN
        mov qword [rsp + ev.KtrEvent.pc], 0
        mov qword [rsp + ev.KtrEvent.addr], 0
        mov qword [rsp + ev.KtrEvent.value], rbx
        mov qword [rsp + ev.KtrEvent.aux], ev.LOSS_REASON_RING_FULL
        mov rdi, qword [r12 + PerfKtrEmitCtx.writer]
        mov rsi, rsp
        call wr.ktr_writer_append_event

    .if_done:
        xor eax, eax
        add rsp, 80
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
