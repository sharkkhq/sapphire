// tools/kdb/capture/gpu/ktr_emit.asm — Layer 2: GPU capture events -> KTR v1 stream emitter
// Zero OS calls, zero global mutable state, 0 bytes emitted on import.
// Dependencies: api/event.asm, trace/format.asm, trace/writer.asm, target/linux/drm_abi.asm, capture/gpu/state.asm.

if_arch x86
    bits 64
end

import "../../api/event.asm" as ev
import "../../trace/format.asm" as kfmt
import "../../trace/writer.asm" as wr
import "../../target/linux/drm_abi.asm" as dabi
import "state.asm" as gst

// GPU actor ID encoding: high 16 bits = 0x4750 ('GP'), bits 15:8 = ip_type, bits 7:0 = ring
GPU_ACTOR_PREFIX = 0x47500000

// Sync sub-tag in aux high 32 bits
GPU_SYNC_EMIT        = 1
GPU_SYNC_WAIT_START  = 2
GPU_SYNC_SIGNALED    = 3
GPU_SYNC_POLL_DONE   = 4
GPU_SYNC_SYNCOBJ     = 5

if_arch x86_64
    contract gpu_ktr_emit_queue
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4800
        stack_net 0
    end
    contract gpu_ktr_emit_submit
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4864
        stack_net 0
    end
    contract gpu_ktr_emit_ib
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4864
        stack_net 0
    end
    contract gpu_ktr_emit_sync
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4800
        stack_net 0
    end
    contract gpu_ktr_emit_clock_cal
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4928
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // gpu_ktr_emit_queue(rdi=GpuCapSession*, esi=ctx_id, edx=ip_type_ring_packed, rcx=tick_ns) -> rax=0 or err
    gpu_ktr_emit_queue:
        push rbx
        push r12
        sub rsp, 72                 // [rsp+0..63] = KtrEvent
        mov rbx, rdi
        mov r12, qword [rbx + gst.GpuCapSession.ktr_writer]
        test r12, r12
        jz .eq_ok

        mov word [rsp + ev.KtrEvent.kind], ev.EVT_ENTITY
        mov word [rsp + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED
        mov dword [rsp + ev.KtrEvent.source_id], dabi.GPU_KTR_SOURCE_ID
        mov rax, qword [rbx + gst.GpuCapSession.ktr_seq]
        inc qword [rbx + gst.GpuCapSession.ktr_seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        mov qword [rsp + ev.KtrEvent.local_tick], rcx
        mov eax, edx
        or eax, GPU_ACTOR_PREFIX
        mov dword [rsp + ev.KtrEvent.actor_id], eax
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_GPU_VIRT
        mov qword [rsp + ev.KtrEvent.pc], 0
        mov qword [rsp + ev.KtrEvent.addr], 0
        mov eax, esi
        mov qword [rsp + ev.KtrEvent.value], rax
        mov eax, dword [rbx + gst.GpuCapSession.driver_kind]
        mov qword [rsp + ev.KtrEvent.aux], rax

        mov rdi, r12
        mov rsi, rsp
        call wr.ktr_writer_append_event
        jmp .eq_ret
    .eq_ok:
        xor eax, eax
    .eq_ret:
        add rsp, 72
        pop r12
        pop rbx
        ret

    // gpu_ktr_emit_submit(rdi=GpuCapSession*, rsi=GpuSubmitEntry*) -> rax=0 or err
    // Emits EVT_CMD_PACKET for the CS submission + EVT_SYNC for the fence emit.
    gpu_ktr_emit_submit:
        push rbx
        push r12
        push r13
        sub rsp, 80                 // [rsp+0..63] = KtrEvent
        mov rbx, rdi
        mov r13, rsi
        mov r12, qword [rbx + gst.GpuCapSession.ktr_writer]
        test r12, r12
        jz .es_ok

        // Build actor_id = GPU_ACTOR_PREFIX | (ip_type << 8) | (ring & 0xff)
        mov eax, dword [r13 + gst.GpuSubmitEntry.ip_type]
        shl eax, 8
        mov edx, dword [r13 + gst.GpuSubmitEntry.ring]
        and edx, 0xff
        or eax, edx
        or eax, GPU_ACTOR_PREFIX
        mov dword [rsp + 64], eax

        // 1. Emit EVT_CMD_PACKET (submit boundary)
        mov word [rsp + ev.KtrEvent.kind], ev.EVT_CMD_PACKET
        mov word [rsp + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_COMPLETED
        mov dword [rsp + ev.KtrEvent.source_id], dabi.GPU_KTR_SOURCE_ID
        mov rax, qword [rbx + gst.GpuCapSession.ktr_seq]
        inc qword [rbx + gst.GpuCapSession.ktr_seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        mov rax, qword [r13 + gst.GpuSubmitEntry.cpu_enter_ns]
        mov qword [rsp + ev.KtrEvent.local_tick], rax
        mov eax, dword [rsp + 64]
        mov dword [rsp + ev.KtrEvent.actor_id], eax
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_GPU_VIRT
        mov eax, dword [r13 + gst.GpuSubmitEntry.submit_id]
        mov qword [rsp + ev.KtrEvent.pc], rax
        mov qword [rsp + ev.KtrEvent.addr], 0
        mov rax, qword [r13 + gst.GpuSubmitEntry.seq]
        mov qword [rsp + ev.KtrEvent.value], rax
        mov eax, dword [r13 + gst.GpuSubmitEntry.ctx_id]
        shl rax, 32
        mov edx, dword [r13 + gst.GpuSubmitEntry.num_ibs]
        or rax, rdx
        mov qword [rsp + ev.KtrEvent.aux], rax

        mov rdi, r12
        mov rsi, rsp
        call wr.ktr_writer_append_event
        test rax, rax
        jnz .es_ret

        // 2. Emit EVT_SYNC (fence emitted at CS exit)
        mov word [rsp + ev.KtrEvent.kind], ev.EVT_SYNC
        mov word [rsp + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_ATTEMPTED
        mov dword [rsp + ev.KtrEvent.source_id], dabi.GPU_KTR_SOURCE_ID
        mov rax, qword [rbx + gst.GpuCapSession.ktr_seq]
        inc qword [rbx + gst.GpuCapSession.ktr_seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        mov rax, qword [r13 + gst.GpuSubmitEntry.cpu_exit_ns]
        mov qword [rsp + ev.KtrEvent.local_tick], rax
        mov eax, dword [rsp + 64]
        mov dword [rsp + ev.KtrEvent.actor_id], eax
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_GPU_VIRT
        mov eax, dword [r13 + gst.GpuSubmitEntry.submit_id]
        mov qword [rsp + ev.KtrEvent.pc], rax
        mov qword [rsp + ev.KtrEvent.addr], 0
        mov rax, qword [r13 + gst.GpuSubmitEntry.seq]
        mov qword [rsp + ev.KtrEvent.value], rax
        mov eax, GPU_SYNC_EMIT
        shl rax, 32
        mov edx, dword [r13 + gst.GpuSubmitEntry.ctx_id]
        or rax, rdx
        mov qword [rsp + ev.KtrEvent.aux], rax

        mov rdi, r12
        mov rsi, rsp
        call wr.ktr_writer_append_event
        jmp .es_ret
    .es_ok:
        xor eax, eax
    .es_ret:
        add rsp, 80
        pop r13
        pop r12
        pop rbx
        ret

    // gpu_ktr_emit_ib(rdi=GpuCapSession*, rsi=GpuIbRef*, rdx=tick_ns) -> rax=0 or err
    // Emits EVT_CMD_PACKET for the IB and (if captured) a KTR_CHUNK_BLOB with the raw IB dwords.
    gpu_ktr_emit_ib:
        push rbx
        push r12
        push r13
        sub rsp, 80
        mov rbx, rdi
        mov r13, rsi
        mov r12, qword [rbx + gst.GpuCapSession.ktr_writer]
        test r12, r12
        jz .ei_ok

        mov word [rsp + ev.KtrEvent.kind], ev.EVT_CMD_PACKET
        mov ax, ev.EVID_OBSERVED
        cmp dword [r13 + gst.GpuIbRef.cap_status], dabi.GPU_CAP_EXACT
        je .ei_evid
        or ax, ev.EVID_PARTIAL
    .ei_evid:
        mov word [rsp + ev.KtrEvent.evidence_flags], ax
        mov dword [rsp + ev.KtrEvent.source_id], dabi.GPU_KTR_SOURCE_ID
        mov rax, qword [rbx + gst.GpuCapSession.ktr_seq]
        inc qword [rbx + gst.GpuCapSession.ktr_seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        mov qword [rsp + ev.KtrEvent.local_tick], rdx
        mov eax, dword [r13 + gst.GpuIbRef.ip_type]
        shl eax, 8
        mov ecx, dword [r13 + gst.GpuIbRef.ring]
        and ecx, 0xff
        or eax, ecx
        or eax, GPU_ACTOR_PREFIX
        mov dword [rsp + ev.KtrEvent.actor_id], eax
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_GPU_VIRT
        mov eax, dword [r13 + gst.GpuIbRef.submit_idx]
        mov qword [rsp + ev.KtrEvent.pc], rax
        mov rax, qword [r13 + gst.GpuIbRef.va_start]
        mov qword [rsp + ev.KtrEvent.addr], rax
        mov eax, dword [r13 + gst.GpuIbRef.ib_bytes]
        mov qword [rsp + ev.KtrEvent.value], rax
        mov eax, dword [r13 + gst.GpuIbRef.cap_status]
        shl rax, 32
        mov ecx, dword [r13 + gst.GpuIbRef.pool_len]
        or rax, rcx
        mov qword [rsp + ev.KtrEvent.aux], rax

        mov rdi, r12
        mov rsi, rsp
        call wr.ktr_writer_append_event
        test rax, rax
        jnz .ei_ret

        // Emit raw IB bytes as KTR_CHUNK_BLOB if captured
        mov r8d, dword [r13 + gst.GpuIbRef.pool_len]
        test r8d, r8d
        jz .ei_ok
        mov rdi, r12
        mov esi, kfmt.KTR_CHUNK_BLOB
        mov edx, dabi.GPU_KTR_SOURCE_ID
        mov ecx, dword [r13 + gst.GpuIbRef.pool_off]
        add rcx, qword [rbx + gst.GpuCapSession.ib_pool_ptr]
        call wr.ktr_writer_write_meta
        jmp .ei_ret
    .ei_ok:
        xor eax, eax
    .ei_ret:
        add rsp, 80
        pop r13
        pop r12
        pop rbx
        ret

    // gpu_ktr_emit_sync(rdi=GpuCapSession*, esi=actor_ip_ring, rdx=tick_ns, rcx=seq, r8d=sync_subtag, r9d=evid_flags) -> rax=0 or err
    gpu_ktr_emit_sync:
        push rbx
        push r12
        sub rsp, 72
        mov rbx, rdi
        mov r12, qword [rbx + gst.GpuCapSession.ktr_writer]
        test r12, r12
        jz .esy_ok

        mov word [rsp + ev.KtrEvent.kind], ev.EVT_SYNC
        mov word [rsp + ev.KtrEvent.evidence_flags], r9w
        mov dword [rsp + ev.KtrEvent.source_id], dabi.GPU_KTR_SOURCE_ID
        mov rax, qword [rbx + gst.GpuCapSession.ktr_seq]
        inc qword [rbx + gst.GpuCapSession.ktr_seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        mov qword [rsp + ev.KtrEvent.local_tick], rdx
        mov eax, esi
        or eax, GPU_ACTOR_PREFIX
        mov dword [rsp + ev.KtrEvent.actor_id], eax
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_GPU_VIRT
        mov qword [rsp + ev.KtrEvent.pc], 0
        mov qword [rsp + ev.KtrEvent.addr], 0
        mov qword [rsp + ev.KtrEvent.value], rcx
        mov eax, r8d
        shl rax, 32
        mov qword [rsp + ev.KtrEvent.aux], rax

        mov rdi, r12
        mov rsi, rsp
        call wr.ktr_writer_append_event
        jmp .esy_ret
    .esy_ok:
        xor eax, eax
    .esy_ret:
        add rsp, 72
        pop r12
        pop rbx
        ret

    // gpu_ktr_emit_clock_cal(rdi=GpuCapSession*, rsi=GpuCalSample*) -> rax=0 or err
    // Writes KTR_CHUNK_CLOCK_CAL metadata chunk + EVT_CLOCK_CAL event.
    gpu_ktr_emit_clock_cal:
        push rbx
        push r12
        push r13
        sub rsp, 144                // [rsp+0..63]=KtrClockCal, [rsp+64..127]=KtrEvent
        mov rbx, rdi
        mov r13, rsi
        mov r12, qword [rbx + gst.GpuCapSession.ktr_writer]
        test r12, r12
        jz .ec_ok

        // Fill KtrClockCal (64 bytes)
        mov dword [rsp + ev.KtrClockCal.clock_a], dabi.GPU_KTR_CLOCK_GPU_TS
        mov dword [rsp + ev.KtrClockCal.epoch_a], 0
        mov rax, qword [r13 + gst.GpuCalSample.gpu_tick]
        mov qword [rsp + ev.KtrClockCal.tick_a], rax
        mov dword [rsp + ev.KtrClockCal.clock_b], dabi.GPU_KTR_CLOCK_MONO
        mov dword [rsp + ev.KtrClockCal.epoch_b], 0
        mov rax, qword [r13 + gst.GpuCalSample.cpu_before_ns]
        mov qword [rsp + ev.KtrClockCal.tick_b_min], rax
        mov rax, qword [r13 + gst.GpuCalSample.cpu_after_ns]
        mov qword [rsp + ev.KtrClockCal.tick_b_max], rax
        mov eax, dword [r13 + gst.GpuCalSample.method]
        mov dword [rsp + ev.KtrClockCal.method], eax
        mov dword [rsp + ev.KtrClockCal.flags], 0
        mov eax, dword [r13 + gst.GpuCalSample.freq_khz]
        mov qword [rsp + ev.KtrClockCal.validity_window], rax
        mov rax, qword [r13 + gst.GpuCalSample.half_err_ns]
        mov qword [rsp + ev.KtrClockCal.reserved], rax

        mov rdi, r12
        mov esi, kfmt.KTR_CHUNK_CLOCK_CAL
        mov edx, dabi.GPU_KTR_SOURCE_ID
        mov rcx, rsp
        mov r8d, ev.KtrClockCal.SIZE
        call wr.ktr_writer_write_meta
        test rax, rax
        jnz .ec_ret

        // Emit EVT_CLOCK_CAL event at midpoint (c0 + c1) / 2
        lea rdi, [rsp + 64]
        mov word [rdi + ev.KtrEvent.kind], ev.EVT_CLOCK_CAL
        mov word [rdi + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED
        mov dword [rdi + ev.KtrEvent.source_id], dabi.GPU_KTR_SOURCE_ID
        mov rax, qword [rbx + gst.GpuCapSession.ktr_seq]
        inc qword [rbx + gst.GpuCapSession.ktr_seq]
        mov qword [rdi + ev.KtrEvent.source_seq], rax
        mov rax, qword [r13 + gst.GpuCalSample.cpu_before_ns]
        add rax, qword [r13 + gst.GpuCalSample.cpu_after_ns]
        shr rax, 1
        mov qword [rdi + ev.KtrEvent.local_tick], rax
        mov dword [rdi + ev.KtrEvent.actor_id], GPU_ACTOR_PREFIX
        mov dword [rdi + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_GPU_VIRT
        mov qword [rdi + ev.KtrEvent.pc], 0
        mov qword [rdi + ev.KtrEvent.addr], 0
        mov rax, qword [r13 + gst.GpuCalSample.gpu_tick]
        mov qword [rdi + ev.KtrEvent.value], rax
        mov rax, qword [r13 + gst.GpuCalSample.half_err_ns]
        mov qword [rdi + ev.KtrEvent.aux], rax

        mov rsi, rdi
        mov rdi, r12
        call wr.ktr_writer_append_event
        jmp .ec_ret
    .ec_ok:
        xor eax, eax
    .ec_ret:
        add rsp, 144
        pop r13
        pop r12
        pop rbx
        ret
end
end
