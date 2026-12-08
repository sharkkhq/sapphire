// tools/defogger/capture/gpuperf/ktr_emit.asm — Layer 2: GPU Perf / SQTT / SPM -> KTR v1 Emitter
// Emits:
//   - EVT_GPU_COUNTER (24): per-slot hardware counters with explicit evidence class
//   - EVT_GPU_WAVE (11): SQTT wave start/end intervals (consumed by TUI/GUI GPU wave lane)
//   - EVT_GPU_SQTT_INST (25): per-instruction latency, stall cycles & .defogger source line
//   - EVT_GPU_SPM_SAMPLE (26): periodic SPM counter time-series samples
// Dependencies: tools/defogger/api/event.asm, tools/defogger/trace/writer.asm, tools/defogger/capture/gpuperf/abi.asm

import "defogger/api/event.asm" as ev
import "defogger/trace/writer.asm" as wr
import "defogger/capture/gpuperf/abi.asm" as gpabi

if_arch x86
    bits 64
end

// Caller-owned emitter state (32 bytes)
struct GpuPerfKtrCtx
    writer:       u64           // +0  KtrWriter*
    source_id:    u32           // +8  KTR source_id (default 10 = gpuperf)
    dispatch_id:  u32           // +12 current dispatch ID
    seq:          u64           // +16 monotone source_seq
    events_sent:  u64           // +24 total KtrEvents emitted
end
assert GpuPerfKtrCtx.SIZE == 32

if_arch x86_64
    contract gpuperf_ktr_init
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract gpuperf_ktr_emit_counters
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4928
        stack_net 0
    end
    contract gpuperf_ktr_emit_sqtt
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4928
        stack_net 0
    end
    contract gpuperf_ktr_emit_spm
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4928
        stack_net 0
    end
end

region rodata, align=8
gp_slot_blocks:
    byte gpabi.GPUB_GRBM
    byte gpabi.GPUB_SQ
    byte gpabi.GPUB_SQ
    byte gpabi.GPUB_SQ
    byte gpabi.GPUB_SQ
    byte gpabi.GPUB_TCP
    byte gpabi.GPUB_TCP
    byte gpabi.GPUB_GL1C
    byte gpabi.GPUB_GL1C
    byte gpabi.GPUB_GL2C
    byte gpabi.GPUB_GL2C
    byte gpabi.GPUB_TA
    byte gpabi.GPUB_SPI
end

region text, align=16
if_arch x86_64

// gpuperf_ktr_init(rdi=GpuPerfKtrCtx*, rsi=KtrWriter*, edx=source_id)
gpuperf_ktr_init:
    mov qword [rdi + GpuPerfKtrCtx.writer], rsi
    mov dword [rdi + GpuPerfKtrCtx.source_id], edx
    xor eax, eax
    mov dword [rdi + GpuPerfKtrCtx.dispatch_id], eax
    mov qword [rdi + GpuPerfKtrCtx.seq], rax
    mov qword [rdi + GpuPerfKtrCtx.events_sent], rax
    ret

// gpuperf_ktr_emit_counters(rdi=GpuPerfKtrCtx*, rsi=GpuPerfCounterBuf*, edx=evidence_class, ecx=dispatch_id) -> rax=0 ok
gpuperf_ktr_emit_counters:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 80                     // [rsp+0..64): KtrEvent
    mov rbx, rdi                    // ctx
    mov r12, rsi                    // GpuPerfCounterBuf*
    mov r13d, edx                   // evidence_class
    mov r14d, ecx                   // dispatch_id

    // Map evidence_class -> KTR evidence_flags
    mov r15d, ev.EVID_OBSERVED | ev.EVID_COMPLETED
    cmp r13d, gpabi.GPUPERF_EVID_EXACT_DISPATCH
    je .ec_evid_ok
    mov r15d, ev.EVID_OBSERVED | ev.EVID_PARTIAL
    cmp r13d, gpabi.GPUPERF_EVID_DEVICE_GLOBAL
    je .ec_evid_ok
    mov r15d, ev.EVID_SAMPLED
.ec_evid_ok:
    mov dword [rsp + 64], r15d      // save evid_flags
    xor r15d, r15d                  // slot = 0

.ec_loop:
    cmp r15d, gpabi.GPUPERF_SLOT_COUNT
    jae .ec_ok

    // Fill KtrEvent at [rsp+0]
    mov word [rsp + ev.KtrEvent.kind], gpabi.EVT_GPU_COUNTER
    mov eax, dword [rsp + 64]
    mov word [rsp + ev.KtrEvent.evidence_flags], ax
    mov eax, dword [rbx + GpuPerfKtrCtx.source_id]
    mov dword [rsp + ev.KtrEvent.source_id], eax
    mov rax, qword [rbx + GpuPerfKtrCtx.seq]
    inc rax
    mov qword [rbx + GpuPerfKtrCtx.seq], rax
    mov qword [rsp + ev.KtrEvent.source_seq], rax

    // local_tick = ts_end (or ts_begin if 0)
    mov rax, qword [r12 + gpabi.GpuPerfCounterBuf.ts_end]
    test rax, rax
    jnz .ec_ts_ok
    mov rax, qword [r12 + gpabi.GpuPerfCounterBuf.ts_begin]
.ec_ts_ok:
    mov qword [rsp + ev.KtrEvent.local_tick], rax
    mov dword [rsp + ev.KtrEvent.actor_id], r14d
    mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_GPU_VIRT
    mov qword [rsp + ev.KtrEvent.pc], r15
    mov rax, qword [r12 + r15*8]
    mov qword [rsp + ev.KtrEvent.addr], rax
    mov qword [rsp + ev.KtrEvent.value], r13

    // aux = dispatch_id | (block_id << 32)
    lea rcx, [rel gp_slot_blocks]
    movzx rax, byte [rcx + r15]
    shl rax, 32
    or rax, r14
    mov qword [rsp + ev.KtrEvent.aux], rax

    mov rdi, qword [rbx + GpuPerfKtrCtx.writer]
    mov rsi, rsp
    call wr.ktr_writer_append_event
    test rax, rax
    jnz .ec_err

    inc qword [rbx + GpuPerfKtrCtx.events_sent]
    inc r15d
    jmp .ec_loop

.ec_ok:
    xor eax, eax
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.ec_err:
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_ktr_emit_sqtt(rdi=GpuPerfKtrCtx*, rsi=SqttDecodeState*) -> rax=0 ok
// Emits EVT_GPU_WAVE for each decoded wave and EVT_GPU_SQTT_INST for each decoded instruction.
gpuperf_ktr_emit_sqtt:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 80                     // [rsp+0..64): KtrEvent
    mov rbx, rdi                    // ctx
    mov r12, rsi                    // SqttDecodeState*

    // 1. Emit EVT_GPU_WAVE for waves[0..waves_count-1]
    xor r13d, r13d
    mov r14, qword [r12 + gpabi.SqttDecodeState.waves_ptr]
    test r14, r14
    jz .es_insts
.es_wloop:
    cmp r13d, dword [r12 + gpabi.SqttDecodeState.waves_count]
    jae .es_insts
    mov r15, r13
    shl r15, 6
    add r15, r14                    // SqttWaveRec*

    mov word [rsp + ev.KtrEvent.kind], ev.EVT_GPU_WAVE
    mov word [rsp + ev.KtrEvent.evidence_flags], ev.EVID_SAMPLED | ev.EVID_COMPLETED
    mov eax, dword [rbx + GpuPerfKtrCtx.source_id]
    mov dword [rsp + ev.KtrEvent.source_id], eax
    mov rax, qword [rbx + GpuPerfKtrCtx.seq]
    inc rax
    mov qword [rbx + GpuPerfKtrCtx.seq], rax
    mov qword [rsp + ev.KtrEvent.source_seq], rax

    mov rax, qword [r15 + gpabi.SqttWaveRec.start_cycle]
    mov qword [rsp + ev.KtrEvent.local_tick], rax
    // actor_id = (wgp << 8) | (simd << 5) | wid
    movzx eax, byte [r15 + gpabi.SqttWaveRec.wgp]
    shl eax, 8
    movzx edx, byte [r15 + gpabi.SqttWaveRec.simd]
    shl edx, 5
    or eax, edx
    movzx edx, byte [r15 + gpabi.SqttWaveRec.wid]
    or eax, edx
    mov dword [rsp + ev.KtrEvent.actor_id], eax
    mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_GPU_VIRT

    mov rax, qword [r15 + gpabi.SqttWaveRec.first_pc]
    mov qword [rsp + ev.KtrEvent.pc], rax
    mov rax, qword [r15 + gpabi.SqttWaveRec.end_cycle]
    mov qword [rsp + ev.KtrEvent.addr], rax
    mov eax, dword [r15 + gpabi.SqttWaveRec.inst_count]
    mov qword [rsp + ev.KtrEvent.value], rax
    mov rax, qword [r15 + gpabi.SqttWaveRec.stall_cycles]
    mov qword [rsp + ev.KtrEvent.aux], rax

    mov rdi, qword [rbx + GpuPerfKtrCtx.writer]
    mov rsi, rsp
    call wr.ktr_writer_append_event
    test rax, rax
    jnz .es_err
    inc qword [rbx + GpuPerfKtrCtx.events_sent]
    inc r13d
    jmp .es_wloop

.es_insts:
    // 2. Emit EVT_GPU_SQTT_INST for insts[0..insts_count-1]
    xor r13d, r13d
    mov r14, qword [r12 + gpabi.SqttDecodeState.insts_ptr]
    test r14, r14
    jz .es_ok
.es_iloop:
    cmp r13d, dword [r12 + gpabi.SqttDecodeState.insts_count]
    jae .es_ok
    mov r15, r13
    imul r15, r15, gpabi.SqttInstRec.SIZE
    add r15, r14                    // SqttInstRec*

    mov word [rsp + ev.KtrEvent.kind], gpabi.EVT_GPU_SQTT_INST
    mov word [rsp + ev.KtrEvent.evidence_flags], ev.EVID_SAMPLED
    mov eax, dword [rbx + GpuPerfKtrCtx.source_id]
    mov dword [rsp + ev.KtrEvent.source_id], eax
    mov rax, qword [rbx + GpuPerfKtrCtx.seq]
    inc rax
    mov qword [rbx + GpuPerfKtrCtx.seq], rax
    mov qword [rsp + ev.KtrEvent.source_seq], rax

    mov rax, qword [r15 + gpabi.SqttInstRec.cycle]
    mov qword [rsp + ev.KtrEvent.local_tick], rax
    movzx eax, word [r15 + gpabi.SqttInstRec.wave_idx]
    mov dword [rsp + ev.KtrEvent.actor_id], eax
    mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_GPU_VIRT

    mov rax, qword [r15 + gpabi.SqttInstRec.pc]
    mov qword [rsp + ev.KtrEvent.pc], rax
    mov eax, dword [r15 + gpabi.SqttInstRec.stall_cycles]
    mov qword [rsp + ev.KtrEvent.addr], rax
    movzx eax, byte [r15 + gpabi.SqttInstRec.category]
    movzx edx, byte [r15 + gpabi.SqttInstRec.einst]
    shl edx, 8
    or eax, edx
    mov qword [rsp + ev.KtrEvent.value], rax
    // aux = duration:32 | (dfg_line:32 << 32)
    mov eax, dword [r15 + gpabi.SqttInstRec.dfg_line]
    shl rax, 32
    mov edx, dword [r15 + gpabi.SqttInstRec.duration]
    or rax, rdx
    mov qword [rsp + ev.KtrEvent.aux], rax

    mov rdi, qword [rbx + GpuPerfKtrCtx.writer]
    mov rsi, rsp
    call wr.ktr_writer_append_event
    test rax, rax
    jnz .es_err
    inc qword [rbx + GpuPerfKtrCtx.events_sent]
    inc r13d
    jmp .es_iloop

.es_ok:
    xor eax, eax
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.es_err:
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_ktr_emit_spm(rdi=GpuPerfKtrCtx*, rsi=SpmSampleRec*, edx=num_samples, ecx=sample_interval) -> rax=0 ok
gpuperf_ktr_emit_spm:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 80                     // [rsp+0..64): KtrEvent
    mov rbx, rdi
    mov r12, rsi
    mov r13d, edx
    mov r14d, ecx
    xor r15d, r15d

.ep_loop:
    cmp r15d, r13d
    jae .ep_ok
    mov rax, r15
    shl rax, 5                      // * 32
    add rax, r12                    // SpmSampleRec*

    mov word [rsp + ev.KtrEvent.kind], gpabi.EVT_GPU_SPM_SAMPLE
    mov word [rsp + ev.KtrEvent.evidence_flags], ev.EVID_SAMPLED
    mov edx, dword [rbx + GpuPerfKtrCtx.source_id]
    mov dword [rsp + ev.KtrEvent.source_id], edx
    mov rdx, qword [rbx + GpuPerfKtrCtx.seq]
    inc rdx
    mov qword [rbx + GpuPerfKtrCtx.seq], rdx
    mov qword [rsp + ev.KtrEvent.source_seq], rdx

    mov rdx, qword [rax + gpabi.SpmSampleRec.timestamp]
    mov qword [rsp + ev.KtrEvent.local_tick], rdx
    mov dword [rsp + ev.KtrEvent.actor_id], 0
    mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_GPU_VIRT
    mov qword [rsp + ev.KtrEvent.pc], r15
    mov rcx, qword [rax + gpabi.SpmSampleRec.c0]
    mov qword [rsp + ev.KtrEvent.addr], rcx
    mov qword [rsp + ev.KtrEvent.value], rdx
    mov qword [rsp + ev.KtrEvent.aux], r14

    mov rdi, qword [rbx + GpuPerfKtrCtx.writer]
    mov rsi, rsp
    call wr.ktr_writer_append_event
    test rax, rax
    jnz .ep_err
    inc qword [rbx + GpuPerfKtrCtx.events_sent]
    inc r15d
    jmp .ep_loop

.ep_ok:
    xor eax, eax
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.ep_err:
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
end
end
