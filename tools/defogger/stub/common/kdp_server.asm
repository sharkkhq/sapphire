// tools/defogger/stub/common/kdp_server.asm — Dual-arch KDP v1 bare-metal stub protocol engine
// Shared by x86-64 and AArch64 stubs. Zero OS calls, allocation-free, bounded buffers.
// Dependencies: tools/defogger/target/kdp/proto.asm, tools/defogger/target/kdp/codec.asm, kdp_state.asm
// Regions: text

import "defogger/target/kdp/proto.asm" as proto
import "defogger/target/kdp/codec.asm" as codec
import "defogger/stub/common/kdp_state.asm" as st

if_arch x86
    bits 64
end

if_arch x86_64
    contract _send_frame
        inputs    rbx, rdi, rsi, rdx, rcx, r8, r9
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract _cache_store
        inputs    rbx, rdi, rsi, rdx, rcx, r8
        outputs   none
        clobbers  rax, rcx, r9..r11, flags
        stack_max 0
        stack_net 0
    end
    contract _send_error
        inputs    rbx, rdi, rsi, rdx, rcx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end
    contract _write_tlv_u32
        inputs    rdi, rsi, rdx
        outputs   rdi
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _write_caps_tlvs
        inputs    rbx, rdi
        outputs   rax
        clobbers  rdx, rsi, rdi, r10, flags
        stack_max 8
        stack_net 0
    end
    contract _validate_tlvs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rsi, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract enter_stop
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract send_stop_notify
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 184
        stack_net 0
    end
    contract poll_halt
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 24
        stack_net 0
    end
elseif_arch aarch64
    contract _send_frame
        inputs    x19, x0, x1, x2, x3, x4, x5
        outputs   none
        clobbers  x0..x18, x30, flags
        stack_max 144
        stack_net 0
    end
    contract _cache_store
        inputs    x19, x0, x1, x2, x3, x4
        outputs   none
        clobbers  x0..x18, flags
        stack_max 0
        stack_net 0
    end
    contract _send_error
        inputs    x19, x0, x1, x2, x3
        outputs   none
        clobbers  x0..x18, x30, flags
        stack_max 176
        stack_net 0
    end
    contract _write_tlv_u32
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x3
        stack_max 0
        stack_net 0
    end
    contract _write_caps_tlvs
        inputs    x19, x0
        outputs   x0
        clobbers  x1..x3, x30, flags
        stack_max 32
        stack_net 0
    end
    contract _validate_tlvs
        inputs    x0, x1
        outputs   x0
        clobbers  x1..x3, flags
        stack_max 0
        stack_net 0
    end
    contract enter_stop
        inputs    x0, x1, x2, x3, x4
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 368
        stack_net 0
    end
    contract send_stop_notify
        inputs    x0
        outputs   none
        clobbers  x0..x18, x30, flags
        stack_max 208
        stack_net 0
    end
    contract poll_halt
        inputs    x0
        outputs   x0
        clobbers  x1..x18, x30, flags
        stack_max 32
        stack_net 0
    end
end

region text
if_arch x86_64
    // Internal helper: _send_frame(rbx=state, edi=msg_type, esi=flags, edx=stream_id, rcx=req_id, r8=pay_ptr, r9d=pay_len)
    // Preserves rbx, r12..r15.
    _send_frame:
        push rbp
        push r12
        push r13
        sub rsp, 56                     // [rsp..rsp+39] = KdpHeader
        mov word  [rsp + proto.KdpHeader.msg_type], di
        mov word  [rsp + proto.KdpHeader.flags], si
        mov dword [rsp + proto.KdpHeader.stream_id], edx
        mov qword [rsp + proto.KdpHeader.request_id], rcx
        mov rax, qword [rbx + st.KdpStubState.tx_seq]
        inc rax
        mov qword [rbx + st.KdpStubState.tx_seq], rax
        mov qword [rsp + proto.KdpHeader.sequence], rax
        mov dword [rsp + proto.KdpHeader.payload_bytes], r9d
        mov byte  [rsp + proto.KdpHeader.minor], proto.KDP_VERSION_MINOR

        mov rdi, rsp
        mov rsi, r8
        lea rdx, [rbx + st.KdpStubState.tx_raw_buf]
        mov ecx, st.KDP_STUB_BUF_CAP
        call codec.frame_encode
        test rax, rax
        js .done

        lea rdi, [rbx + st.KdpStubState.tx_raw_buf]
        mov rsi, rax
        lea rdx, [rbx + st.KdpStubState.tx_cobs_buf]
        mov ecx, st.KDP_STUB_BUF_CAP
        call codec.cobs_encode
        test rax, rax
        js .done

        lea r12, [rbx + st.KdpStubState.tx_cobs_buf]
        mov r13, rax
    .tx_lp:
        movzx edi, byte [r12]
        inc r12
        mov rax, qword [rbx + st.KdpStubState.fn_putc]
        call rax  // advise:contract st.cb_putc
        dec r13
        jnz .tx_lp
    .done:
        add rsp, 56
        pop r13
        pop r12
        pop rbp
        ret

    // Internal helper: _cache_store(rbx=state, rdi=req_id, esi=msg_type, edx=flags, rcx=pay_ptr, r8d=pay_len)
    _cache_store:
        test rdi, rdi
        jz .ret
        cmp r8d, st.KDP_STUB_CACHE_PAY
        ja .ret
        mov eax, dword [rbx + st.KdpStubState.cache_next]
        and eax, 7
        imul r9, rax, st.KdpIdemEntry.SIZE
        lea r10, [rbx + st.KdpStubState.idem_cache]
        add r10, r9
        mov qword [r10 + st.KdpIdemEntry.request_id], rdi
        mov word  [r10 + st.KdpIdemEntry.msg_type], si
        mov word  [r10 + st.KdpIdemEntry.flags], dx
        mov dword [r10 + st.KdpIdemEntry.payload_len], r8d
        inc eax
        and eax, 7
        mov dword [rbx + st.KdpStubState.cache_next], eax
        test r8d, r8d
        jz .ret
        lea r11, [r10 + st.KdpIdemEntry.payload]
        mov r9d, r8d
    .cp:
        movzx eax, byte [rcx]
        mov byte [r11], al
        inc rcx
        inc r11
        dec r9d
        jnz .cp
    .ret:
        ret

    // Internal helper: _send_error(rbx=state, edi=msg_type, rsi=req_id, edx=err_code, ecx=detail)
    _send_error:
        sub rsp, 24
        mov dword [rsp + 0], edx
        mov dword [rsp + 4], ecx
        mov rcx, rsi
        mov esi, proto.KDP_FLAG_REPLY | proto.KDP_FLAG_ERROR
        mov edx, proto.KDP_STREAM_CONTROL
        mov r8, rsp
        mov r9d, 8
        call _send_frame
        add rsp, 24
        ret

    // Internal helper: _write_tlv_u32(rdi=dst, si=tag, edx=val) -> rdi+8
    _write_tlv_u32:
        mov word  [rdi + 0], si
        mov word  [rdi + 2], 4
        mov dword [rdi + 4], edx
        add rdi, 8
        ret

    // Internal helper: _write_caps_tlvs(rbx=state, rdi=dst) -> rax=bytes_written (80)
    _write_caps_tlvs:
        mov r10, rdi
        mov si, proto.KDP_TLV_ARCH
        mov edx, dword [rbx + st.KdpStubState.arch_id]
        call _write_tlv_u32
        mov si, proto.KDP_TLV_MAX_FRAME
        mov edx, dword [rbx + st.KdpStubState.max_frame]
        call _write_tlv_u32
        mov si, proto.KDP_TLV_HW_BP_SLOTS
        mov edx, dword [rbx + st.KdpStubState.hw_bp_slots]
        call _write_tlv_u32
        mov si, proto.KDP_TLV_HW_WP_SLOTS
        mov edx, dword [rbx + st.KdpStubState.hw_wp_slots]
        call _write_tlv_u32
        mov si, proto.KDP_TLV_SW_BP
        mov edx, 1
        call _write_tlv_u32
        mov si, proto.KDP_TLV_FAULT_SAFE_MEM
        mov edx, 1
        call _write_tlv_u32
        mov si, proto.KDP_TLV_FP_SIMD
        mov edx, dword [rbx + st.KdpStubState.fp_simd_cap]
        call _write_tlv_u32
        mov si, proto.KDP_TLV_REENTRANCY_GUARD
        mov edx, 1
        call _write_tlv_u32
        mov si, proto.KDP_TLV_IDEMPOTENT_CACHE
        mov edx, st.KDP_STUB_CACHE_SLOTS
        call _write_tlv_u32
        mov si, proto.KDP_TLV_CREDITS
        mov edx, 8
        call _write_tlv_u32
        mov si, proto.KDP_TLV_SMP_CORES
        mov edx, dword [rbx + st.KdpStubState.online_cores]
        test edx, edx
        jnz .smp_nz
        mov edx, 1
    .smp_nz:
        call _write_tlv_u32
        mov si, proto.KDP_TLV_KSP1_COND
        mov edx, dword [rbx + st.KdpStubState.ksp1_cap]
        call _write_tlv_u32
        mov si, proto.KDP_TLV_IRQ_HALT
        mov edx, dword [rbx + st.KdpStubState.irq_halt_cap]
        call _write_tlv_u32
        mov si, proto.KDP_TLV_X86_MODES
        mov edx, dword [rbx + st.KdpStubState.x86_modes_cap]
        call _write_tlv_u32
        mov si, proto.KDP_TLV_BULK_XFER
        mov edx, 1
        call _write_tlv_u32
        mov rax, rdi
        sub rax, r10
        ret

    // Internal helper: _validate_tlvs(rdi=ptr, esi=len) -> eax (0=OK, else KDP_ERR_*)
    _validate_tlvs:
        test esi, esi
        jz .ok
    .lp:
        cmp esi, 4
        jb .bad_len
        movzx eax, word [rdi + 0]       // tag
        movzx ecx, word [rdi + 2]       // tlen
        add rdi, 4
        sub esi, 4
        cmp ecx, esi
        ja .bad_len
        test eax, proto.KDP_TLV_MANDATORY
        jz .skip
        and eax, 0x7FFF
        cmp eax, 1
        jb .unsup
        cmp eax, proto.KDP_TLV_MAX_KNOWN
        ja .unsup
    .skip:
        add rdi, rcx
        sub esi, ecx
        jnz .lp
    .ok:
        xor eax, eax
        ret
    .bad_len:
        mov eax, proto.KDP_ERR_BAD_LEN
        ret
    .unsup:
        mov eax, proto.KDP_ERR_UNSUP_CAP
        ret

    // send_stop_notify(rdi=state)
    send_stop_notify:
        push rbx
        sub rsp, 40                     // [rsp..rsp+31] = KdpStopNotify
        mov rbx, rdi
        mov rax, qword [rbx + st.KdpStubState.stop_gen]
        mov qword [rsp + proto.KdpStopNotify.stop_gen], rax
        mov eax, dword [rbx + st.KdpStubState.last_stop_reason]
        mov dword [rsp + proto.KdpStopNotify.stop_reason], eax
        mov eax, dword [rbx + st.KdpStubState.last_stop_core]
        mov dword [rsp + proto.KdpStopNotify.core_id], eax
        mov rax, qword [rbx + st.KdpStubState.last_stop_pc]
        mov qword [rsp + proto.KdpStopNotify.pc], rax
        mov rax, qword [rbx + st.KdpStubState.last_stop_detail]
        mov qword [rsp + proto.KdpStopNotify.detail], rax

        mov edi, proto.KDP_MSG_STOP_NOTIFY
        xor esi, esi
        mov edx, proto.KDP_STREAM_STOP
        xor ecx, ecx
        mov r8, rsp
        mov r9d, proto.KdpStopNotify.SIZE
        call _send_frame
        add rsp, 40
        pop rbx
        ret

    // poll_halt(rdi=state) -> eax (0/1)
    poll_halt:
        mov rax, qword [rdi + st.KdpStubState.fn_rx_ready]
        test rax, rax
        jz .no
        call rax  // advise:contract st.cb_rx_ready
        ret
    .no:
        xor eax, eax
        ret

    // enter_stop(rdi=state, esi=reason, rdx=pc, rcx=detail, r8d=send_notify) -> eax (KDP_ACT_*)
    enter_stop:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 88                     // scratch reply buffer [rsp..rsp+79]

        mov rbx, rdi
        // Reentrancy guard
        cmp dword [rbx + st.KdpStubState.in_monitor], 0
        je .enter_ok
        inc dword [rbx + st.KdpStubState.reentry_count]
        xor eax, eax
        jmp .exit_raw
    .enter_ok:
        mov dword [rbx + st.KdpStubState.in_monitor], 1
        inc qword [rbx + st.KdpStubState.stop_gen]
        mov dword [rbx + st.KdpStubState.last_stop_reason], esi
        mov qword [rbx + st.KdpStubState.last_stop_pc], rdx
        mov qword [rbx + st.KdpStubState.last_stop_detail], rcx
        mov dword [rbx + st.KdpStubState.resume_action], st.KDP_ACT_NONE

        test r8d, r8d
        jz .send_sync
        mov rdi, rbx
        call send_stop_notify
        jmp .cmd_loop
    .send_sync:
        // Emit one 0x00 COBS resync delimiter to signal UART RX readiness
        xor edi, edi
        mov rax, qword [rbx + st.KdpStubState.fn_putc]
        call rax  // advise:contract st.cb_putc

    .cmd_loop:
        cmp dword [rbx + st.KdpStubState.resume_action], st.KDP_ACT_NONE
        jne .done_monitor

        // Read COBS-framed packet up to 0x00 delimiter
        lea r12, [rbx + st.KdpStubState.rx_cobs_buf]
        xor r13d, r13d                  // cobs_len
    .rx_byte:
        mov rax, qword [rbx + st.KdpStubState.fn_getc]
        call rax  // advise:contract st.cb_getc
        test al, al
        jz .rx_delim
        cmp r13d, st.KDP_STUB_BUF_CAP
        jae .rx_overflow
        mov byte [r12 + r13], al
        inc r13d
        jmp .rx_byte
    .rx_overflow:
        // Drain until 0x00 delimiter
        mov rax, qword [rbx + st.KdpStubState.fn_getc]
        call rax  // advise:contract st.cb_getc
        test al, al
        jnz .rx_overflow
        xor edi, edi
        xor esi, esi
        mov edx, proto.KDP_ERR_BAD_LEN
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop
    .rx_delim:
        test r13d, r13d
        jz .rx_byte                     // ignore leading/empty 0x00

        // COBS decode
        lea rdi, [rbx + st.KdpStubState.rx_cobs_buf]
        mov esi, r13d
        lea rdx, [rbx + st.KdpStubState.rx_raw_buf]
        mov ecx, st.KDP_STUB_BUF_CAP
        call codec.cobs_decode
        test rax, rax
        js .rx_bad_cobs
        mov r13, rax                    // raw_len

        // Validate KDP frame header & CRC32C
        lea rdi, [rbx + st.KdpStubState.rx_raw_buf]
        mov rsi, r13
        call codec.frame_validate
        test eax, eax
        jz .frame_ok
        // Send error reply (use req_id=0 if frame too short, else hdr.request_id)
        xor esi, esi
        cmp r13, proto.KDP_HEADER_BYTES
        jb .err_no_reqid
        lea rdi, [rbx + st.KdpStubState.rx_raw_buf]
        mov rsi, qword [rdi + proto.KdpHeader.request_id]
        movzx edi, word [rdi + proto.KdpHeader.msg_type]
        jmp .err_send
    .err_no_reqid:
        xor edi, edi
    .err_send:
        mov edx, eax
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop
    .rx_bad_cobs:
        xor edi, edi
        xor esi, esi
        mov edx, proto.KDP_ERR_BAD_LEN
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    .frame_ok:
        lea r12, [rbx + st.KdpStubState.rx_raw_buf]     // hdr ptr
        lea r13, [r12 + proto.KDP_HEADER_BYTES]         // req payload ptr
        mov r14, qword [r12 + proto.KdpHeader.request_id]
        mov r15d, dword [r12 + proto.KdpHeader.payload_bytes]

        // Check idempotent request_id cache (when request_id != 0)
        test r14, r14
        jz .dispatch
        lea r8, [rbx + st.KdpStubState.idem_cache]
        mov ecx, st.KDP_STUB_CACHE_SLOTS
    .cache_lp:
        cmp qword [r8 + st.KdpIdemEntry.request_id], r14
        je .cache_hit
        add r8, st.KdpIdemEntry.SIZE
        dec ecx
        jnz .cache_lp
        jmp .dispatch
    .cache_hit:
        movzx edi, word [r8 + st.KdpIdemEntry.msg_type]
        movzx esi, word [r8 + st.KdpIdemEntry.flags]
        or esi, proto.KDP_FLAG_IDEMPOTENT_HIT
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r9d, dword [r8 + st.KdpIdemEntry.payload_len]
        lea r8, [r8 + st.KdpIdemEntry.payload]
        call _send_frame
        jmp .cmd_loop

    .dispatch:
        movzx eax, word [r12 + proto.KdpHeader.msg_type]
        cmp eax, proto.KDP_MSG_HELLO
        je .h_hello
        cmp eax, proto.KDP_MSG_CAPS
        je .h_caps
        cmp eax, proto.KDP_MSG_TARGET_DESC
        je .h_desc
        cmp eax, proto.KDP_MSG_READ_REGS
        je .h_read_regs
        cmp eax, proto.KDP_MSG_WRITE_REGS
        je .h_write_regs
        cmp eax, proto.KDP_MSG_READ_MEM
        je .h_read_mem
        cmp eax, proto.KDP_MSG_WRITE_MEM
        je .h_write_mem
        cmp eax, proto.KDP_MSG_CORE_INFO
        je .h_core_info
        cmp eax, proto.KDP_MSG_SELECT_CORE
        je .h_select_core
        cmp eax, proto.KDP_MSG_BULK_READ
        je .h_bulk_read
        cmp eax, proto.KDP_MSG_BULK_WRITE
        je .h_bulk_write
        cmp eax, proto.KDP_MSG_BP_SET
        je .h_bp_set
        cmp eax, proto.KDP_MSG_BP_CLEAR
        je .h_bp_clear
        cmp eax, proto.KDP_MSG_WP_SET
        je .h_wp_set
        cmp eax, proto.KDP_MSG_WP_CLEAR
        je .h_wp_clear
        cmp eax, proto.KDP_MSG_BP_SET_COND
        je .h_bp_set_cond
        cmp eax, proto.KDP_MSG_STEP
        je .h_step
        cmp eax, proto.KDP_MSG_CONTINUE
        je .h_continue
        cmp eax, proto.KDP_MSG_HALT
        je .h_halt
        cmp eax, proto.KDP_MSG_DETACH
        je .h_detach
        // Unsupported message type
        mov edi, eax
        mov rsi, r14
        mov edx, proto.KDP_ERR_UNSUP_TYPE
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    // ---- HELLO ----
    .h_hello:
        cmp r15d, 8
        jb .h_hello_build               // allow empty HELLO too
        lea rdi, [r13 + 8]
        mov esi, r15d
        sub esi, 8
        call _validate_tlvs
        test eax, eax
        jz .h_hello_build
        mov edi, proto.KDP_MSG_HELLO
        mov rsi, r14
        mov edx, eax
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop
    .h_hello_build:
        // Build reply in tx_raw_buf+40 temporarily (no overlap: _send_frame copies payload after header)
        // Use rx_cobs_buf as staging payload buffer (free after decode!)
        lea rdi, [rbx + st.KdpStubState.rx_cobs_buf]
        mov byte  [rdi + 0], proto.KDP_VERSION_MAJOR
        mov byte  [rdi + 1], proto.KDP_VERSION_MINOR
        mov word  [rdi + 2], 0
        mov eax, dword [rbx + st.KdpStubState.max_frame]
        mov dword [rdi + 4], eax
        mov rax, qword [rbx + st.KdpStubState.session_gen]
        mov qword [rdi + 8], rax
        mov rax, qword [rbx + st.KdpStubState.stop_gen]
        mov qword [rdi + 16], rax
        mov dword [rdi + 24], 8         // credits
        mov dword [rdi + 28], 1         // state = stopped
        add rdi, 32
        call _write_caps_tlvs
        lea r9d, [eax + 32]
        lea r8, [rbx + st.KdpStubState.rx_cobs_buf]
        mov edi, proto.KDP_MSG_HELLO
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        call _send_frame
        jmp .cmd_loop

    // ---- CAPS ----
    .h_caps:
        mov rdi, r13
        mov esi, r15d
        call _validate_tlvs
        test eax, eax
        jz .h_caps_ok
        mov edi, proto.KDP_MSG_CAPS
        mov rsi, r14
        mov edx, eax
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop
    .h_caps_ok:
        lea rdi, [rbx + st.KdpStubState.rx_cobs_buf]
        call _write_caps_tlvs
        mov r9d, eax
        lea r8, [rbx + st.KdpStubState.rx_cobs_buf]
        mov edi, proto.KDP_MSG_CAPS
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        call _send_frame
        jmp .cmd_loop

    // ---- TARGET_DESC ----
    .h_desc:
        mov eax, dword [rbx + st.KdpStubState.arch_id]
        mov dword [rsp + proto.KdpTargetDesc.arch_id], eax
        mov byte  [rsp + proto.KdpTargetDesc.endian], 0
        mov eax, dword [rbx + st.KdpStubState.ptr_bytes]
        test eax, eax
        jnz .desc_pb_ok
        mov eax, 8
    .desc_pb_ok:
        mov byte  [rsp + proto.KdpTargetDesc.ptr_bytes], al
        mov eax, dword [rbx + st.KdpStubState.priv_level]
        mov byte  [rsp + proto.KdpTargetDesc.priv_level], al
        mov byte  [rsp + proto.KdpTargetDesc._pad0], 0
        mov eax, dword [rbx + st.KdpStubState.hw_bp_slots]
        mov dword [rsp + proto.KdpTargetDesc.hw_bp_count], eax
        mov eax, dword [rbx + st.KdpStubState.hw_wp_slots]
        mov dword [rsp + proto.KdpTargetDesc.hw_wp_count], eax
        mov eax, dword [rbx + st.KdpStubState.core_reg_count]
        mov dword [rsp + proto.KdpTargetDesc.core_reg_count], eax
        mov eax, dword [rbx + st.KdpStubState.core_reg_bytes]
        mov dword [rsp + proto.KdpTargetDesc.core_reg_bytes], eax
        mov eax, dword [rbx + st.KdpStubState.fp_reg_bytes]
        mov dword [rsp + proto.KdpTargetDesc.fp_reg_bytes], eax
        mov eax, dword [rbx + st.KdpStubState.fp_simd_cap]
        mov dword [rsp + proto.KdpTargetDesc.flags], eax
        mov edi, proto.KDP_MSG_TARGET_DESC
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_META
        mov rcx, r14
        mov r8, rsp
        mov r9d, proto.KdpTargetDesc.SIZE
        call _send_frame
        jmp .cmd_loop

    // ---- Helper check stop_gen at [r13 + 0] ----
    // ---- READ_REGS ----
    .h_read_regs:
        cmp r15d, 16
        jb .err_bad_len_cur
        mov rax, qword [r13 + 0]
        test rax, rax
        jz .rr_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .rr_gen_ok:
        mov edi, dword [r13 + 8]        // bank
        lea rsi, [rbx + st.KdpStubState.rx_cobs_buf + 16]
        mov edx, st.KDP_STUB_MAX_FRAME - 16
        mov rax, qword [rbx + st.KdpStubState.fn_read_regs]
        call rax  // advise:contract st.cb_read_regs
        test rax, rax
        js .rr_err
        lea r8, [rbx + st.KdpStubState.rx_cobs_buf]
        mov rcx, qword [rbx + st.KdpStubState.stop_gen]
        mov qword [r8 + 0], rcx
        mov ecx, dword [r13 + 8]
        mov dword [r8 + 8], ecx
        mov dword [r8 + 12], eax
        lea r9d, [eax + 16]
        mov edi, proto.KDP_MSG_READ_REGS
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        call _send_frame
        jmp .cmd_loop
    .rr_err:
        neg eax
        mov edi, proto.KDP_MSG_READ_REGS
        mov rsi, r14
        mov edx, eax
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    // ---- WRITE_REGS ----
    .h_write_regs:
        cmp r15d, 16
        jb .err_bad_len_cur
        mov rax, qword [r13 + 0]
        test rax, rax
        jz .wr_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .wr_gen_ok:
        mov edi, dword [r13 + 8]        // bank
        mov edx, dword [r13 + 12]       // count
        lea rsi, [r13 + 16]             // pairs
        mov rax, qword [rbx + st.KdpStubState.fn_write_regs]
        call rax  // advise:contract st.cb_write_regs
        test rax, rax
        js .wr_err
        mov dword [rsp + 0], proto.KDP_OK
        mov dword [rsp + 4], eax
        mov rdi, r14
        mov esi, proto.KDP_MSG_WRITE_REGS
        mov edx, proto.KDP_FLAG_REPLY
        mov rcx, rsp
        mov r8d, 8
        call _cache_store
        mov edi, proto.KDP_MSG_WRITE_REGS
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r8, rsp
        mov r9d, 8
        call _send_frame
        jmp .cmd_loop
    .wr_err:
        neg eax
        mov edi, proto.KDP_MSG_WRITE_REGS
        mov rsi, r14
        mov edx, eax
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    // ---- READ_MEM ----
    .h_read_mem:
        cmp r15d, 28
        jb .err_bad_len_cur
        mov rax, qword [r13 + 0]
        test rax, rax
        jz .rm_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .rm_gen_ok:
        mov edx, dword [r13 + 24]       // len
        cmp edx, st.KDP_STUB_MAX_FRAME - 24
        ja .err_bad_args_cur
        mov rdi, qword [r13 + 16]       // addr
        lea rsi, [rbx + st.KdpStubState.rx_cobs_buf + 24]
        mov dword [rsp + 0], 0          // fault_reason = 0
        mov rcx, rsp
        mov rax, qword [rbx + st.KdpStubState.fn_read_mem]
        call rax  // advise:contract st.cb_read_mem (eax = read_len)
        lea r8, [rbx + st.KdpStubState.rx_cobs_buf]
        mov rcx, qword [r13 + 16]
        mov qword [r8 + 0], rcx         // addr
        mov ecx, dword [r13 + 24]
        mov dword [r8 + 8], ecx         // requested
        mov dword [r8 + 12], eax        // read_len
        mov ecx, dword [rsp + 0]
        mov dword [r8 + 16], ecx        // fault_reason
        mov dword [r8 + 20], 0          // pad
        lea r9d, [eax + 24]
        mov edi, proto.KDP_MSG_READ_MEM
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        call _send_frame
        jmp .cmd_loop

    // ---- WRITE_MEM ----
    .h_write_mem:
        cmp r15d, 32
        jb .err_bad_len_cur
        mov rax, qword [r13 + 0]
        test rax, rax
        jz .wm_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .wm_gen_ok:
        mov edx, dword [r13 + 24]       // len
        lea eax, [edx + 32]
        cmp eax, r15d
        ja .err_bad_len_cur
        mov rdi, qword [r13 + 16]       // addr
        lea rsi, [r13 + 32]             // data
        mov dword [rsp + 16], 0         // fault_reason
        lea rcx, [rsp + 16]
        mov rax, qword [rbx + st.KdpStubState.fn_write_mem]
        call rax  // advise:contract st.cb_write_mem (eax = written)
        mov rcx, qword [r13 + 16]
        mov qword [rsp + 0], rcx        // addr
        mov dword [rsp + 8], eax        // written
        mov ecx, dword [rsp + 16]
        mov dword [rsp + 12], ecx       // fault_reason
        mov rdi, r14
        mov esi, proto.KDP_MSG_WRITE_MEM
        mov edx, proto.KDP_FLAG_REPLY
        mov rcx, rsp
        mov r8d, 16
        call _cache_store
        mov edi, proto.KDP_MSG_WRITE_MEM
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r8, rsp
        mov r9d, 16
        call _send_frame
        jmp .cmd_loop

    // ---- BULK_READ (chunked, resumable multi-frame read on KDP_STREAM_BULK) ----
    .h_bulk_read:
        cmp r15d, proto.KdpBulkReadReq.SIZE
        jb .err_bad_len_cur
        mov rax, qword [r13 + proto.KdpBulkReadReq.stop_gen]
        test rax, rax
        jz .br_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .br_gen_ok:
        mov ecx, dword [r13 + proto.KdpBulkReadReq.max_len]
        mov eax, st.KDP_STUB_MAX_FRAME - proto.KDP_BULK_READ_HDR_SZ
        cmp ecx, eax
        jbe .br_cap_ok
        mov ecx, eax
    .br_cap_ok:
        mov eax, dword [r13 + proto.KdpBulkReadReq.target_kind]
        test eax, eax                   // KDP_BULK_KIND_REGS == 0
        jz .br_regs
        cmp eax, proto.KDP_BULK_KIND_MEM
        jne .err_bad_args_cur
        // Memory chunk read: base_addr + offset, len = ecx
        mov rdi, qword [r13 + proto.KdpBulkReadReq.base_addr]
        mov eax, dword [r13 + proto.KdpBulkReadReq.offset]
        add rdi, rax
        lea rsi, [rbx + st.KdpStubState.rx_cobs_buf + proto.KDP_BULK_READ_HDR_SZ]
        mov edx, ecx
        mov dword [rsp + 0], 0          // fault_reason
        mov rcx, rsp
        mov rax, qword [rbx + st.KdpStubState.fn_read_mem]
        call rax  // advise:contract st.cb_read_mem (eax = chunk_len)
        lea r8, [rbx + st.KdpStubState.rx_cobs_buf]
        mov rcx, qword [rbx + st.KdpStubState.stop_gen]
        mov qword [r8 + proto.KdpBulkReadRep.stop_gen], rcx
        mov edx, dword [r13 + proto.KdpBulkReadReq.offset]
        mov dword [r8 + proto.KdpBulkReadRep.offset], edx
        add edx, eax
        mov dword [r8 + proto.KdpBulkReadRep.total_bytes], edx
        mov dword [r8 + proto.KdpBulkReadRep.chunk_len], eax
        mov ecx, dword [r13 + proto.KdpBulkReadReq.chunk_seq]
        mov dword [r8 + proto.KdpBulkReadRep.chunk_seq], ecx
        mov ecx, dword [rsp + 0]        // fault_reason
        mov dword [r8 + proto.KdpBulkReadRep.status], ecx
        mov edx, proto.KDP_BULK_FLAG_LAST
        test ecx, ecx
        jz .br_mem_send
        or edx, proto.KDP_BULK_FLAG_FAULT
    .br_mem_send:
        mov dword [r8 + proto.KdpBulkReadRep.flags], edx
        lea r9d, [eax + proto.KDP_BULK_READ_HDR_SZ]
        mov edi, proto.KDP_MSG_BULK_READ
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_BULK
        mov rcx, r14
        call _send_frame
        jmp .cmd_loop

    .br_regs:
        mov rax, qword [rbx + st.KdpStubState.fn_bulk_read_regs]
        test rax, rax
        jz .br_unsup
        mov edi, dword [r13 + proto.KdpBulkReadReq.bank_or_space]
        mov esi, dword [r13 + proto.KdpBulkReadReq.offset]
        lea rdx, [rbx + st.KdpStubState.rx_cobs_buf + proto.KDP_BULK_READ_HDR_SZ]
        // ecx already holds clamped max_len
        mov dword [rsp + 0], 0          // out_total
        mov r8, rsp
        call rax  // advise:contract st.cb_bulk_read_regs (rax = chunk_len or -err)
        test rax, rax
        js .br_err
        lea r8, [rbx + st.KdpStubState.rx_cobs_buf]
        mov rcx, qword [rbx + st.KdpStubState.stop_gen]
        mov qword [r8 + proto.KdpBulkReadRep.stop_gen], rcx
        mov edx, dword [rsp + 0]        // total_bytes
        mov dword [r8 + proto.KdpBulkReadRep.total_bytes], edx
        mov ecx, dword [r13 + proto.KdpBulkReadReq.offset]
        mov dword [r8 + proto.KdpBulkReadRep.offset], ecx
        mov dword [r8 + proto.KdpBulkReadRep.chunk_len], eax
        mov r10d, dword [r13 + proto.KdpBulkReadReq.chunk_seq]
        mov dword [r8 + proto.KdpBulkReadRep.chunk_seq], r10d
        mov dword [r8 + proto.KdpBulkReadRep.status], proto.KDP_OK
        add ecx, eax                    // offset + chunk_len
        mov r10d, proto.KDP_BULK_FLAG_LAST
        cmp ecx, edx
        jae .br_reg_flags
        mov r10d, proto.KDP_BULK_FLAG_MORE
    .br_reg_flags:
        mov dword [r8 + proto.KdpBulkReadRep.flags], r10d
        lea r9d, [eax + proto.KDP_BULK_READ_HDR_SZ]
        mov edi, proto.KDP_MSG_BULK_READ
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_BULK
        mov rcx, r14
        call _send_frame
        jmp .cmd_loop
    .br_unsup:
        mov edi, proto.KDP_MSG_BULK_READ
        mov rsi, r14
        mov edx, proto.KDP_ERR_UNSUP_CAP
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop
    .br_err:
        neg eax
        mov edi, proto.KDP_MSG_BULK_READ
        mov rsi, r14
        mov edx, eax
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    // ---- BULK_WRITE (chunked, resumable multi-frame write on KDP_STREAM_BULK) ----
    .h_bulk_write:
        cmp r15d, proto.KdpBulkWriteReq.SIZE
        jb .err_bad_len_cur
        mov rax, qword [r13 + proto.KdpBulkWriteReq.stop_gen]
        test rax, rax
        jz .bw_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .bw_gen_ok:
        mov ecx, dword [r13 + proto.KdpBulkWriteReq.chunk_len]
        lea eax, [ecx + proto.KDP_BULK_WRITE_HDR_SZ]
        cmp eax, r15d
        ja .err_bad_len_cur
        mov eax, dword [r13 + proto.KdpBulkWriteReq.target_kind]
        test eax, eax                   // KDP_BULK_KIND_REGS == 0
        jz .bw_regs
        cmp eax, proto.KDP_BULK_KIND_MEM
        jne .err_bad_args_cur
        // Memory chunk write: base_addr + offset
        mov rdi, qword [r13 + proto.KdpBulkWriteReq.base_addr]
        mov eax, dword [r13 + proto.KdpBulkWriteReq.offset]
        add rdi, rax
        lea rsi, [r13 + proto.KDP_BULK_WRITE_HDR_SZ]
        mov edx, ecx
        mov dword [rsp + 24], 0         // fault_reason
        lea rcx, [rsp + 24]
        mov rax, qword [rbx + st.KdpStubState.fn_write_mem]
        call rax  // advise:contract st.cb_write_mem (eax = written)
        mov rcx, qword [rbx + st.KdpStubState.stop_gen]
        mov qword [rsp + proto.KdpBulkWriteRep.stop_gen], rcx
        mov ecx, dword [r13 + proto.KdpBulkWriteReq.offset]
        mov dword [rsp + proto.KdpBulkWriteRep.offset], ecx
        mov dword [rsp + proto.KdpBulkWriteRep.written], eax
        mov ecx, dword [r13 + proto.KdpBulkWriteReq.chunk_seq]
        mov dword [rsp + proto.KdpBulkWriteRep.chunk_seq], ecx
        mov ecx, dword [rsp + 24]
        mov dword [rsp + proto.KdpBulkWriteRep.status], ecx
        jmp .bw_reply
    .bw_regs:
        mov rax, qword [rbx + st.KdpStubState.fn_bulk_write_regs]
        test rax, rax
        jz .bw_unsup
        mov edi, dword [r13 + proto.KdpBulkWriteReq.bank_or_space]
        mov esi, dword [r13 + proto.KdpBulkWriteReq.offset]
        lea rdx, [r13 + proto.KDP_BULK_WRITE_HDR_SZ]
        // ecx already holds chunk_len
        call rax  // advise:contract st.cb_bulk_write_regs
        test rax, rax
        js .bw_err
        mov rcx, qword [rbx + st.KdpStubState.stop_gen]
        mov qword [rsp + proto.KdpBulkWriteRep.stop_gen], rcx
        mov ecx, dword [r13 + proto.KdpBulkWriteReq.offset]
        mov dword [rsp + proto.KdpBulkWriteRep.offset], ecx
        mov dword [rsp + proto.KdpBulkWriteRep.written], eax
        mov ecx, dword [r13 + proto.KdpBulkWriteReq.chunk_seq]
        mov dword [rsp + proto.KdpBulkWriteRep.chunk_seq], ecx
        mov dword [rsp + proto.KdpBulkWriteRep.status], proto.KDP_OK
    .bw_reply:
        mov rdi, r14
        mov esi, proto.KDP_MSG_BULK_WRITE
        mov edx, proto.KDP_FLAG_REPLY
        mov rcx, rsp
        mov r8d, proto.KdpBulkWriteRep.SIZE
        call _cache_store
        mov edi, proto.KDP_MSG_BULK_WRITE
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_BULK
        mov rcx, r14
        mov r8, rsp
        mov r9d, proto.KdpBulkWriteRep.SIZE
        call _send_frame
        jmp .cmd_loop
    .bw_unsup:
        mov edi, proto.KDP_MSG_BULK_WRITE
        mov rsi, r14
        mov edx, proto.KDP_ERR_UNSUP_CAP
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop
    .bw_err:
        neg eax
        mov edi, proto.KDP_MSG_BULK_WRITE
        mov rsi, r14
        mov edx, eax
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    // ---- BP_SET ----
    .h_bp_set:
        cmp r15d, 24
        jb .err_bad_len_cur
        mov rax, qword [r13 + 0]
        test rax, rax
        jz .bps_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .bps_gen_ok:
        mov edi, dword [r13 + 8]        // kind
        mov esi, dword [r13 + 12]       // size
        mov rdx, qword [r13 + 16]       // addr
        mov rax, qword [rbx + st.KdpStubState.fn_bp_set]
        call rax  // advise:contract st.cb_bp_set
        test rax, rax
        js .bps_err
        mov dword [rsp + 0], eax        // bp_id
        mov dword [rsp + 4], proto.KDP_OK
        mov rdi, r14
        mov esi, proto.KDP_MSG_BP_SET
        mov edx, proto.KDP_FLAG_REPLY
        mov rcx, rsp
        mov r8d, 8
        call _cache_store
        mov edi, proto.KDP_MSG_BP_SET
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r8, rsp
        mov r9d, 8
        call _send_frame
        jmp .cmd_loop
    .bps_err:
        neg eax
        mov edi, proto.KDP_MSG_BP_SET
        mov rsi, r14
        mov edx, eax
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    // ---- BP_CLEAR ----
    .h_bp_clear:
        cmp r15d, 12
        jb .err_bad_len_cur
        mov rax, qword [r13 + 0]
        test rax, rax
        jz .bpc_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .bpc_gen_ok:
        mov edi, dword [r13 + 8]        // bp_id
        mov rax, qword [rbx + st.KdpStubState.fn_bp_clear]
        call rax  // advise:contract st.cb_bp_clear
        test rax, rax
        js .bpc_err
        mov eax, dword [r13 + 8]
        mov dword [rsp + 0], eax
        mov dword [rsp + 4], proto.KDP_OK
        mov rdi, r14
        mov esi, proto.KDP_MSG_BP_CLEAR
        mov edx, proto.KDP_FLAG_REPLY
        mov rcx, rsp
        mov r8d, 8
        call _cache_store
        mov edi, proto.KDP_MSG_BP_CLEAR
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r8, rsp
        mov r9d, 8
        call _send_frame
        jmp .cmd_loop
    .bpc_err:
        neg eax
        mov edi, proto.KDP_MSG_BP_CLEAR
        mov rsi, r14
        mov edx, eax
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    // ---- WP_SET ----
    .h_wp_set:
        cmp r15d, 24
        jb .err_bad_len_cur
        mov rax, qword [r13 + 0]
        test rax, rax
        jz .wps_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .wps_gen_ok:
        mov edi, dword [r13 + 8]        // access
        mov esi, dword [r13 + 12]       // size
        mov rdx, qword [r13 + 16]       // addr
        mov rax, qword [rbx + st.KdpStubState.fn_wp_set]
        call rax  // advise:contract st.cb_wp_set
        test rax, rax
        js .wps_err
        mov dword [rsp + 0], eax        // wp_id
        mov dword [rsp + 4], proto.KDP_OK
        mov rdi, r14
        mov esi, proto.KDP_MSG_WP_SET
        mov edx, proto.KDP_FLAG_REPLY
        mov rcx, rsp
        mov r8d, 8
        call _cache_store
        mov edi, proto.KDP_MSG_WP_SET
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r8, rsp
        mov r9d, 8
        call _send_frame
        jmp .cmd_loop
    .wps_err:
        neg eax
        mov edi, proto.KDP_MSG_WP_SET
        mov rsi, r14
        mov edx, eax
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    // ---- WP_CLEAR ----
    .h_wp_clear:
        cmp r15d, 12
        jb .err_bad_len_cur
        mov rax, qword [r13 + 0]
        test rax, rax
        jz .wpc_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .wpc_gen_ok:
        mov edi, dword [r13 + 8]        // wp_id
        mov rax, qword [rbx + st.KdpStubState.fn_wp_clear]
        call rax  // advise:contract st.cb_wp_clear
        test rax, rax
        js .wpc_err
        mov eax, dword [r13 + 8]
        mov dword [rsp + 0], eax
        mov dword [rsp + 4], proto.KDP_OK
        mov rdi, r14
        mov esi, proto.KDP_MSG_WP_CLEAR
        mov edx, proto.KDP_FLAG_REPLY
        mov rcx, rsp
        mov r8d, 8
        call _cache_store
        mov edi, proto.KDP_MSG_WP_CLEAR
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r8, rsp
        mov r9d, 8
        call _send_frame
        jmp .cmd_loop
    .wpc_err:
        neg eax
        mov edi, proto.KDP_MSG_WP_CLEAR
        mov rsi, r14
        mov edx, eax
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    // ---- CORE_INFO ----
    .h_core_info:
        mov eax, dword [rbx + st.KdpStubState.online_cores]
        test eax, eax
        jnz .ci_oc_ok
        mov eax, 1
    .ci_oc_ok:
        mov dword [rsp + proto.KdpCoreInfo.online_cores], eax
        mov eax, dword [rbx + st.KdpStubState.selected_core]
        mov dword [rsp + proto.KdpCoreInfo.active_core], eax
        mov eax, dword [rbx + st.KdpStubState.ack_mask]
        mov dword [rsp + proto.KdpCoreInfo.ack_mask], eax
        mov eax, dword [rbx + st.KdpStubState.timeout_mask]
        mov dword [rsp + proto.KdpCoreInfo.timeout_mask], eax
        mov eax, dword [rbx + st.KdpStubState.non_atomic]
        mov dword [rsp + proto.KdpCoreInfo.non_atomic], eax
        mov eax, dword [rbx + st.KdpStubState.mode_bits]
        test eax, eax
        jnz .ci_mb_ok
        mov eax, 64
    .ci_mb_ok:
        mov dword [rsp + proto.KdpCoreInfo.mode_bits], eax
        mov rax, qword [rbx + st.KdpStubState.cond_saved_rt]
        mov qword [rsp + proto.KdpCoreInfo.cond_saved_rt], rax
        mov edi, proto.KDP_MSG_CORE_INFO
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r8, rsp
        mov r9d, proto.KdpCoreInfo.SIZE
        call _send_frame
        jmp .cmd_loop

    // ---- SELECT_CORE ----
    .h_select_core:
        cmp r15d, 12
        jb .err_bad_len_cur
        mov rax, qword [r13 + 0]
        test rax, rax
        jz .sc_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .sc_gen_ok:
        mov edi, dword [r13 + 8]        // core_id
        mov rax, qword [rbx + st.KdpStubState.fn_select_core]
        test rax, rax
        jz .sc_default
        call rax  // advise:contract st.cb_select_core
        test rax, rax
        js .sc_err
        jmp .sc_ok
    .sc_default:
        mov ecx, dword [rbx + st.KdpStubState.online_cores]
        test ecx, ecx
        jnz .sc_chk
        mov ecx, 1
    .sc_chk:
        cmp edi, ecx
        jae .err_bad_args_cur
    .sc_ok:
        mov eax, dword [r13 + 8]
        mov dword [rbx + st.KdpStubState.selected_core], eax
        mov dword [rsp + 0], eax
        mov dword [rsp + 4], proto.KDP_OK
        mov edi, proto.KDP_MSG_SELECT_CORE
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r8, rsp
        mov r9d, 8
        call _send_frame
        jmp .cmd_loop
    .sc_err:
        neg eax
        mov edi, proto.KDP_MSG_SELECT_CORE
        mov rsi, r14
        mov edx, eax
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    // ---- BP_SET_COND ----
    .h_bp_set_cond:
        cmp r15d, 16
        jb .err_bad_len_cur
        mov rax, qword [r13 + 0]
        test rax, rax
        jz .bcond_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .bcond_gen_ok:
        mov edx, dword [r13 + 12]       // ksp_len
        lea eax, [edx + 16]
        cmp eax, r15d
        ja .err_bad_len_cur
        mov rax, qword [rbx + st.KdpStubState.fn_bp_set_cond]
        test rax, rax
        jz .bcond_unsup
        mov edi, dword [r13 + 8]        // bp_id
        lea rsi, [r13 + 16]             // ksp_ptr
        call rax  // advise:contract st.cb_bp_set_cond
        test rax, rax
        js .bcond_err
        mov eax, dword [r13 + 8]
        mov dword [rsp + 0], eax
        mov dword [rsp + 4], proto.KDP_OK
        mov rdi, r14
        mov esi, proto.KDP_MSG_BP_SET_COND
        mov edx, proto.KDP_FLAG_REPLY
        mov rcx, rsp
        mov r8d, 8
        call _cache_store
        mov edi, proto.KDP_MSG_BP_SET_COND
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r8, rsp
        mov r9d, 8
        call _send_frame
        jmp .cmd_loop
    .bcond_unsup:
        mov edi, proto.KDP_MSG_BP_SET_COND
        mov rsi, r14
        mov edx, proto.KDP_ERR_UNSUP_CAP
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop
    .bcond_err:
        neg eax
        mov edi, proto.KDP_MSG_BP_SET_COND
        mov rsi, r14
        mov edx, eax
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    // ---- STEP ----
    .h_step:
        cmp r15d, 12
        jb .err_bad_len_cur
        mov rax, qword [r13 + 0]
        test rax, rax
        jz .stp_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .stp_gen_ok:
        mov eax, dword [r13 + 8]
        test eax, eax
        jnz .stp_cnt_ok
        mov eax, 1
    .stp_cnt_ok:
        mov dword [rbx + st.KdpStubState.step_count], eax
        xor eax, eax
        cmp r15d, 16
        jb .stp_flg_ok
        mov eax, dword [r13 + 12]
    .stp_flg_ok:
        mov dword [rbx + st.KdpStubState.step_flags], eax
        mov dword [rbx + st.KdpStubState.resume_action], st.KDP_ACT_STEP
        mov dword [rsp + 0], proto.KDP_OK
        mov dword [rsp + 4], 0
        mov rdi, r14
        mov esi, proto.KDP_MSG_STEP
        mov edx, proto.KDP_FLAG_REPLY
        mov rcx, rsp
        mov r8d, 8
        call _cache_store
        mov edi, proto.KDP_MSG_STEP
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r8, rsp
        mov r9d, 8
        call _send_frame
        jmp .cmd_loop

    // ---- CONTINUE ----
    .h_continue:
        cmp r15d, 8
        jb .err_bad_len_cur
        mov rax, qword [r13 + 0]
        test rax, rax
        jz .cnt_gen_ok
        cmp rax, qword [rbx + st.KdpStubState.stop_gen]
        jne .err_stale_cur
    .cnt_gen_ok:
        mov dword [rbx + st.KdpStubState.resume_action], st.KDP_ACT_CONTINUE
        mov dword [rsp + 0], proto.KDP_OK
        mov dword [rsp + 4], 0
        mov rdi, r14
        mov esi, proto.KDP_MSG_CONTINUE
        mov edx, proto.KDP_FLAG_REPLY
        mov rcx, rsp
        mov r8d, 8
        call _cache_store
        mov edi, proto.KDP_MSG_CONTINUE
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r8, rsp
        mov r9d, 8
        call _send_frame
        jmp .cmd_loop

    // ---- HALT ----
    .h_halt:
        mov dword [rsp + 0], proto.KDP_OK
        mov dword [rsp + 4], 0
        mov rax, qword [rbx + st.KdpStubState.stop_gen]
        mov qword [rsp + 8], rax
        mov edi, proto.KDP_MSG_HALT
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r8, rsp
        mov r9d, 16
        call _send_frame
        jmp .cmd_loop

    // ---- DETACH ----
    .h_detach:
        mov rax, qword [rbx + st.KdpStubState.fn_detach]
        test rax, rax
        jz .det_no_cb
        call rax  // advise:contract st.cb_detach
    .det_no_cb:
        mov dword [rbx + st.KdpStubState.resume_action], st.KDP_ACT_DETACH
        mov dword [rsp + 0], proto.KDP_OK
        mov dword [rsp + 4], 0
        mov edi, proto.KDP_MSG_DETACH
        mov esi, proto.KDP_FLAG_REPLY
        mov edx, proto.KDP_STREAM_CONTROL
        mov rcx, r14
        mov r8, rsp
        mov r9d, 8
        call _send_frame
        jmp .cmd_loop

    .err_bad_len_cur:
        movzx edi, word [r12 + proto.KdpHeader.msg_type]
        mov rsi, r14
        mov edx, proto.KDP_ERR_BAD_LEN
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    .err_stale_cur:
        movzx edi, word [r12 + proto.KdpHeader.msg_type]
        mov rsi, r14
        mov edx, proto.KDP_ERR_STALE_STOP_GEN
        mov ecx, dword [rbx + st.KdpStubState.stop_gen]
        call _send_error
        jmp .cmd_loop

    .err_bad_args_cur:
        movzx edi, word [r12 + proto.KdpHeader.msg_type]
        mov rsi, r14
        mov edx, proto.KDP_ERR_BAD_ARGS
        xor ecx, ecx
        call _send_error
        jmp .cmd_loop

    .done_monitor:
        mov dword [rbx + st.KdpStubState.in_monitor], 0
        mov eax, dword [rbx + st.KdpStubState.resume_action]
    .exit_raw:
        add rsp, 88
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

elseif_arch aarch64
    // Internal helper: _send_frame(x19=state, w0=msg_type, w1=flags, w2=stream_id, x3=req_id, x4=pay_ptr, w5=pay_len)
    _send_frame:
        stp x29, x30, [sp, #-96]!
        stp x20, x21, [sp, #16]
        // [sp+32 .. sp+71] = 40-byte KdpHeader
        add x6, sp, #32
        strh w0, [x6, #proto.KdpHeader.msg_type]
        strh w1, [x6, #proto.KdpHeader.flags]
        str  w2, [x6, #proto.KdpHeader.stream_id]
        str  x3, [x6, #proto.KdpHeader.request_id]
        ldr  x7, [x19, #st.KdpStubState.tx_seq]
        add  x7, x7, #1
        str  x7, [x19, #st.KdpStubState.tx_seq]
        str  x7, [x6, #proto.KdpHeader.sequence]
        str  w5, [x6, #proto.KdpHeader.payload_bytes]
        mov  w7, #proto.KDP_VERSION_MINOR
        strb w7, [x6, #proto.KdpHeader.minor]

        mov  x0, x6
        mov  x1, x4
        mov  x10, #st.KdpStubState.tx_raw_buf
        add  x2, x19, x10
        mov  x3, #st.KDP_STUB_BUF_CAP
        bl   codec.frame_encode
        tbnz x0, #63, .done

        mov  x1, x0
        mov  x10, #st.KdpStubState.tx_raw_buf
        add  x0, x19, x10
        mov  x10, #st.KdpStubState.tx_cobs_buf
        add  x2, x19, x10
        mov  x3, #st.KDP_STUB_BUF_CAP
        bl   codec.cobs_encode
        tbnz x0, #63, .done

        mov  x10, #st.KdpStubState.tx_cobs_buf
        add  x20, x19, x10
        mov  x21, x0
    .tx_lp:
        ldrb w0, [x20], #1
        ldr  x8, [x19, #st.KdpStubState.fn_putc]
        blr  x8  // advise:contract st.cb_putc
        subs x21, x21, #1
        b.ne .tx_lp
    .done:
        ldp x20, x21, [sp, #16]
        ldp x29, x30, [sp], #96
        ret

    // Internal helper: _cache_store(x19=state, x0=req_id, w1=msg_type, w2=flags, x3=pay_ptr, w4=pay_len)
    _cache_store:
        cbz  x0, .ret
        cmp  w4, #st.KDP_STUB_CACHE_PAY
        b.hi .ret
        ldr  w5, [x19, #st.KdpStubState.cache_next]
        and  w5, w5, #7
        mov  x6, #st.KdpIdemEntry.SIZE
        mul  x7, x5, x6
        mov  x10, #st.KdpStubState.idem_cache
        add  x8, x19, x10
        add  x8, x8, x7
        str  x0, [x8, #st.KdpIdemEntry.request_id]
        strh w1, [x8, #st.KdpIdemEntry.msg_type]
        strh w2, [x8, #st.KdpIdemEntry.flags]
        str  w4, [x8, #st.KdpIdemEntry.payload_len]
        add  w5, w5, #1
        and  w5, w5, #7
        str  w5, [x19, #st.KdpStubState.cache_next]
        cbz  w4, .ret
        add  x9, x8, #st.KdpIdemEntry.payload
    .cp:
        ldrb w6, [x3], #1
        strb w6, [x9], #1
        subs w4, w4, #1
        b.ne .cp
    .ret:
        ret

    // Internal helper: _send_error(x19=state, w0=msg_type, x1=req_id, w2=err_code, w3=detail)
    _send_error:
        stp x29, x30, [sp, #-32]!
        str w2, [sp, #16]
        str w3, [sp, #20]
        mov x3, x1
        mov w1, #proto.KDP_FLAG_REPLY | proto.KDP_FLAG_ERROR
        mov w2, #proto.KDP_STREAM_CONTROL
        add x4, sp, #16
        mov w5, #8
        bl  _send_frame
        ldp x29, x30, [sp], #32
        ret

    // Internal helper: _write_tlv_u32(x0=dst, w1=tag, w2=val) -> x0+8
    _write_tlv_u32:
        strh w1, [x0, #0]
        mov  w3, #4
        strh w3, [x0, #2]
        str  w2, [x0, #4]
        add  x0, x0, #8
        ret

    // Internal helper: _write_caps_tlvs(x19=state, x0=dst) -> x0=bytes_written (80)
    _write_caps_tlvs:
        stp x29, x30, [sp, #-32]!
        str x20, [sp, #16]
        mov x20, x0
        mov w1, #proto.KDP_TLV_ARCH
        ldr w2, [x19, #st.KdpStubState.arch_id]
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_MAX_FRAME
        ldr w2, [x19, #st.KdpStubState.max_frame]
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_HW_BP_SLOTS
        ldr w2, [x19, #st.KdpStubState.hw_bp_slots]
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_HW_WP_SLOTS
        ldr w2, [x19, #st.KdpStubState.hw_wp_slots]
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_SW_BP
        mov w2, #1
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_FAULT_SAFE_MEM
        mov w2, #1
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_FP_SIMD
        ldr w2, [x19, #st.KdpStubState.fp_simd_cap]
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_REENTRANCY_GUARD
        mov w2, #1
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_IDEMPOTENT_CACHE
        mov w2, #st.KDP_STUB_CACHE_SLOTS
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_CREDITS
        mov w2, #8
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_SMP_CORES
        ldr w2, [x19, #st.KdpStubState.online_cores]
        cbnz w2, .smp_nz
        mov w2, #1
    .smp_nz:
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_KSP1_COND
        ldr w2, [x19, #st.KdpStubState.ksp1_cap]
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_IRQ_HALT
        ldr w2, [x19, #st.KdpStubState.irq_halt_cap]
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_X86_MODES
        ldr w2, [x19, #st.KdpStubState.x86_modes_cap]
        bl  _write_tlv_u32
        mov w1, #proto.KDP_TLV_BULK_XFER
        mov w2, #1
        bl  _write_tlv_u32
        sub x0, x0, x20
        ldr x20, [sp, #16]
        ldp x29, x30, [sp], #32
        ret

    // Internal helper: _validate_tlvs(x0=ptr, w1=len) -> w0 (0=OK, else KDP_ERR_*)
    _validate_tlvs:
        cbz w1, .ok
    .lp:
        cmp w1, #4
        b.lo .bad_len
        ldrh w2, [x0, #0]
        ldrh w3, [x0, #2]
        add  x0, x0, #4
        sub  w1, w1, #4
        cmp  w3, w1
        b.hi .bad_len
        tst  w2, #proto.KDP_TLV_MANDATORY
        b.eq .skip
        and  w2, w2, #0x7FFF
        cmp  w2, #1
        b.lo .unsup
        cmp  w2, #proto.KDP_TLV_MAX_KNOWN
        b.hi .unsup
    .skip:
        add  x0, x0, x3
        subs w1, w1, w3
        b.ne .lp
    .ok:
        mov w0, #0
        ret
    .bad_len:
        mov w0, #proto.KDP_ERR_BAD_LEN
        ret
    .unsup:
        mov w0, #proto.KDP_ERR_UNSUP_CAP
        ret

    // send_stop_notify(x0=state)
    send_stop_notify:
        stp x29, x30, [sp, #-64]!
        str x19, [sp, #16]
        mov x19, x0
        add x4, sp, #32                 // 32-byte KdpStopNotify
        ldr x1, [x19, #st.KdpStubState.stop_gen]
        str x1, [x4, #proto.KdpStopNotify.stop_gen]
        ldr w1, [x19, #st.KdpStubState.last_stop_reason]
        str w1, [x4, #proto.KdpStopNotify.stop_reason]
        ldr w1, [x19, #st.KdpStubState.last_stop_core]
        str w1, [x4, #proto.KdpStopNotify.core_id]
        ldr x1, [x19, #st.KdpStubState.last_stop_pc]
        str x1, [x4, #proto.KdpStopNotify.pc]
        ldr x1, [x19, #st.KdpStubState.last_stop_detail]
        str x1, [x4, #proto.KdpStopNotify.detail]

        mov w0, #proto.KDP_MSG_STOP_NOTIFY
        mov w1, #0
        mov w2, #proto.KDP_STREAM_STOP
        mov x3, #0
        mov w5, #proto.KdpStopNotify.SIZE
        bl  _send_frame
        ldr x19, [sp, #16]
        ldp x29, x30, [sp], #64
        ret

    // poll_halt(x0=state) -> w0 (0/1)
    poll_halt:
        stp x29, x30, [sp, #-16]!
        ldr x1, [x0, #st.KdpStubState.fn_rx_ready]
        cbz x1, .no
        blr x1  // advise:contract st.cb_rx_ready
        ldp x29, x30, [sp], #16
        ret
    .no:
        mov w0, #0
        ldp x29, x30, [sp], #16
        ret

    // enter_stop(x0=state, w1=reason, x2=pc, x3=detail, w4=send_notify) -> w0 (KDP_ACT_*)
    enter_stop:
        stp x29, x30, [sp, #-160]!
        stp x19, x20, [sp, #16]
        stp x21, x22, [sp, #32]
        stp x23, x24, [sp, #48]
        // [sp+64 .. sp+143] = 80-byte scratch reply buffer

        mov x19, x0
        ldr w5, [x19, #st.KdpStubState.in_monitor]
        cbz w5, .enter_ok
        ldr w5, [x19, #st.KdpStubState.reentry_count]
        add w5, w5, #1
        str w5, [x19, #st.KdpStubState.reentry_count]
        mov w0, #0
        b   .exit_raw
    .enter_ok:
        mov w5, #1
        str w5, [x19, #st.KdpStubState.in_monitor]
        ldr x5, [x19, #st.KdpStubState.stop_gen]
        add x5, x5, #1
        str x5, [x19, #st.KdpStubState.stop_gen]
        str w1, [x19, #st.KdpStubState.last_stop_reason]
        str x2, [x19, #st.KdpStubState.last_stop_pc]
        str x3, [x19, #st.KdpStubState.last_stop_detail]
        str wzr, [x19, #st.KdpStubState.resume_action]

        cbz w4, .send_sync
        mov x0, x19
        bl  send_stop_notify
        b   .cmd_loop
    .send_sync:
        // Emit one 0x00 COBS resync delimiter to signal UART RX readiness
        mov w0, #0
        ldr x8, [x19, #st.KdpStubState.fn_putc]
        blr x8  // advise:contract st.cb_putc

    .cmd_loop:
        ldr w0, [x19, #st.KdpStubState.resume_action]
        cbnz w0, .done_monitor

        // Read COBS frame up to 0x00 delimiter
        add x20, x19, #st.KdpStubState.rx_cobs_buf
        mov w21, #0
    .rx_byte:
        ldr x8, [x19, #st.KdpStubState.fn_getc]
        blr x8  // advise:contract st.cb_getc
        cbz w0, .rx_delim
        cmp w21, #st.KDP_STUB_BUF_CAP
        b.hs .rx_overflow
        strb w0, [x20, x21]
        add w21, w21, #1
        b   .rx_byte
    .rx_overflow:
        ldr x8, [x19, #st.KdpStubState.fn_getc]
        blr x8  // advise:contract st.cb_getc
        cbnz w0, .rx_overflow
        mov w0, #0
        mov x1, #0
        mov w2, #proto.KDP_ERR_BAD_LEN
        mov w3, #0
        bl  _send_error
        b   .cmd_loop
    .rx_delim:
        cbz w21, .rx_byte

        // COBS decode
        add x0, x19, #st.KdpStubState.rx_cobs_buf
        mov x1, x21
        add x2, x19, #st.KdpStubState.rx_raw_buf
        mov x3, #st.KDP_STUB_BUF_CAP
        bl  codec.cobs_decode
        tbnz x0, #63, .rx_bad_cobs
        mov x21, x0

        // Validate KDP frame header & CRC32C
        add x0, x19, #st.KdpStubState.rx_raw_buf
        mov x1, x21
        bl  codec.frame_validate
        cbz w0, .frame_ok
        mov w2, w0
        mov w0, #0
        mov x1, #0
        cmp x21, #proto.KDP_HEADER_BYTES
        b.lo .err_send
        add x5, x19, #st.KdpStubState.rx_raw_buf
        ldrh w0, [x5, #proto.KdpHeader.msg_type]
        ldr  x1, [x5, #proto.KdpHeader.request_id]
    .err_send:
        mov w3, #0
        bl  _send_error
        b   .cmd_loop
    .rx_bad_cobs:
        mov w0, #0
        mov x1, #0
        mov w2, #proto.KDP_ERR_BAD_LEN
        mov w3, #0
        bl  _send_error
        b   .cmd_loop

    .frame_ok:
        add x20, x19, #st.KdpStubState.rx_raw_buf       // hdr ptr
        add x21, x20, #proto.KDP_HEADER_BYTES           // req payload ptr
        ldr x22, [x20, #proto.KdpHeader.request_id]     // req_id
        ldr w23, [x20, #proto.KdpHeader.payload_bytes]  // pay_len

        // Check idempotent cache
        cbz x22, .dispatch
        mov x10, #st.KdpStubState.idem_cache
        add x5, x19, x10
        mov w6, #st.KDP_STUB_CACHE_SLOTS
    .cache_lp:
        ldr x7, [x5, #st.KdpIdemEntry.request_id]
        cmp x7, x22
        b.eq .cache_hit
        add x5, x5, #st.KdpIdemEntry.SIZE
        subs w6, w6, #1
        b.ne .cache_lp
        b   .dispatch
    .cache_hit:
        ldrh w0, [x5, #st.KdpIdemEntry.msg_type]
        ldrh w1, [x5, #st.KdpIdemEntry.flags]
        orr  w1, w1, #proto.KDP_FLAG_IDEMPOTENT_HIT
        mov  w2, #proto.KDP_STREAM_CONTROL
        mov  x3, x22
        add  x4, x5, #st.KdpIdemEntry.payload
        ldr  w5, [x5, #st.KdpIdemEntry.payload_len]
        bl   _send_frame
        b    .cmd_loop

    .dispatch:
        ldrh w0, [x20, #proto.KdpHeader.msg_type]
        cmp w0, #proto.KDP_MSG_HELLO
        b.eq .h_hello
        cmp w0, #proto.KDP_MSG_CAPS
        b.eq .h_caps
        cmp w0, #proto.KDP_MSG_TARGET_DESC
        b.eq .h_desc
        cmp w0, #proto.KDP_MSG_READ_REGS
        b.eq .h_read_regs
        cmp w0, #proto.KDP_MSG_WRITE_REGS
        b.eq .h_write_regs
        cmp w0, #proto.KDP_MSG_READ_MEM
        b.eq .h_read_mem
        cmp w0, #proto.KDP_MSG_WRITE_MEM
        b.eq .h_write_mem
        cmp w0, #proto.KDP_MSG_CORE_INFO
        b.eq .h_core_info
        cmp w0, #proto.KDP_MSG_SELECT_CORE
        b.eq .h_select_core
        cmp w0, #proto.KDP_MSG_BULK_READ
        b.eq .h_bulk_read
        cmp w0, #proto.KDP_MSG_BULK_WRITE
        b.eq .h_bulk_write
        cmp w0, #proto.KDP_MSG_BP_SET
        b.eq .h_bp_set
        cmp w0, #proto.KDP_MSG_BP_CLEAR
        b.eq .h_bp_clear
        cmp w0, #proto.KDP_MSG_WP_SET
        b.eq .h_wp_set
        cmp w0, #proto.KDP_MSG_WP_CLEAR
        b.eq .h_wp_clear
        cmp w0, #proto.KDP_MSG_BP_SET_COND
        b.eq .h_bp_set_cond
        cmp w0, #proto.KDP_MSG_STEP
        b.eq .h_step
        cmp w0, #proto.KDP_MSG_CONTINUE
        b.eq .h_continue
        cmp w0, #proto.KDP_MSG_HALT
        b.eq .h_halt
        cmp w0, #proto.KDP_MSG_DETACH
        b.eq .h_detach
        mov x1, x22
        mov w2, #proto.KDP_ERR_UNSUP_TYPE
        mov w3, #0
        bl  _send_error
        b   .cmd_loop

    .h_hello:
        cmp w23, #8
        b.lo .h_hello_build
        add x0, x21, #8
        sub w1, w23, #8
        bl  _validate_tlvs
        cbz w0, .h_hello_build
        mov w2, w0
        mov w0, #proto.KDP_MSG_HELLO
        mov x1, x22
        mov w3, #0
        bl  _send_error
        b   .cmd_loop
    .h_hello_build:
        add x24, x19, #st.KdpStubState.rx_cobs_buf
        mov w1, #proto.KDP_VERSION_MAJOR
        strb w1, [x24, #0]
        mov w1, #proto.KDP_VERSION_MINOR
        strb w1, [x24, #1]
        strh wzr, [x24, #2]
        ldr w1, [x19, #st.KdpStubState.max_frame]
        str w1, [x24, #4]
        ldr x1, [x19, #st.KdpStubState.session_gen]
        str x1, [x24, #8]
        ldr x1, [x19, #st.KdpStubState.stop_gen]
        str x1, [x24, #16]
        mov w1, #8
        str w1, [x24, #24]
        mov w1, #1
        str w1, [x24, #28]
        add x0, x24, #32
        bl  _write_caps_tlvs
        add w5, w0, #32
        mov w0, #proto.KDP_MSG_HELLO
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov x4, x24
        bl  _send_frame
        b   .cmd_loop

    .h_caps:
        mov x0, x21
        mov w1, w23
        bl  _validate_tlvs
        cbz w0, .h_caps_ok
        mov w2, w0
        mov w0, #proto.KDP_MSG_CAPS
        mov x1, x22
        mov w3, #0
        bl  _send_error
        b   .cmd_loop
    .h_caps_ok:
        add x24, x19, #st.KdpStubState.rx_cobs_buf
        mov x0, x24
        bl  _write_caps_tlvs
        mov w5, w0
        mov w0, #proto.KDP_MSG_CAPS
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov x4, x24
        bl  _send_frame
        b   .cmd_loop

    .h_desc:
        add x4, sp, #64
        ldr w1, [x19, #st.KdpStubState.arch_id]
        str w1, [x4, #proto.KdpTargetDesc.arch_id]
        strb wzr, [x4, #proto.KdpTargetDesc.endian]
        mov w1, #8
        strb w1, [x4, #proto.KdpTargetDesc.ptr_bytes]
        ldr w1, [x19, #st.KdpStubState.priv_level]
        strb w1, [x4, #proto.KdpTargetDesc.priv_level]
        strb wzr, [x4, #proto.KdpTargetDesc._pad0]
        ldr w1, [x19, #st.KdpStubState.hw_bp_slots]
        str w1, [x4, #proto.KdpTargetDesc.hw_bp_count]
        ldr w1, [x19, #st.KdpStubState.hw_wp_slots]
        str w1, [x4, #proto.KdpTargetDesc.hw_wp_count]
        ldr w1, [x19, #st.KdpStubState.core_reg_count]
        str w1, [x4, #proto.KdpTargetDesc.core_reg_count]
        ldr w1, [x19, #st.KdpStubState.core_reg_bytes]
        str w1, [x4, #proto.KdpTargetDesc.core_reg_bytes]
        ldr w1, [x19, #st.KdpStubState.fp_reg_bytes]
        str w1, [x4, #proto.KdpTargetDesc.fp_reg_bytes]
        ldr w1, [x19, #st.KdpStubState.fp_simd_cap]
        str w1, [x4, #proto.KdpTargetDesc.flags]
        mov w0, #proto.KDP_MSG_TARGET_DESC
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_META
        mov x3, x22
        mov w5, #proto.KdpTargetDesc.SIZE
        bl  _send_frame
        b   .cmd_loop

    .h_read_regs:
        cmp w23, #16
        b.lo .err_bad_len_cur
        ldr x1, [x21, #0]
        cbz x1, .rr_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .rr_gen_ok:
        ldr w0, [x21, #8]
        add x1, x19, #st.KdpStubState.rx_cobs_buf + 16
        mov w2, #st.KDP_STUB_MAX_FRAME - 16
        ldr x8, [x19, #st.KdpStubState.fn_read_regs]
        blr x8  // advise:contract st.cb_read_regs
        tbnz x0, #63, .rr_err
        add x4, x19, #st.KdpStubState.rx_cobs_buf
        ldr x1, [x19, #st.KdpStubState.stop_gen]
        str x1, [x4, #0]
        ldr w1, [x21, #8]
        str w1, [x4, #8]
        str w0, [x4, #12]
        add w5, w0, #16
        mov w0, #proto.KDP_MSG_READ_REGS
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        bl  _send_frame
        b   .cmd_loop
    .rr_err:
        neg w2, w0
        mov w0, #proto.KDP_MSG_READ_REGS
        mov x1, x22
        mov w3, #0
        bl  _send_error
        b   .cmd_loop

    .h_write_regs:
        cmp w23, #16
        b.lo .err_bad_len_cur
        ldr x1, [x21, #0]
        cbz x1, .wr_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .wr_gen_ok:
        ldr w0, [x21, #8]
        add x1, x21, #16
        ldr w2, [x21, #12]
        ldr x8, [x19, #st.KdpStubState.fn_write_regs]
        blr x8  // advise:contract st.cb_write_regs
        tbnz x0, #63, .wr_err
        add x24, sp, #64
        str wzr, [x24, #0]
        str w0, [x24, #4]
        mov x0, x22
        mov w1, #proto.KDP_MSG_WRITE_REGS
        mov w2, #proto.KDP_FLAG_REPLY
        mov x3, x24
        mov w4, #8
        bl  _cache_store
        mov w0, #proto.KDP_MSG_WRITE_REGS
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov x4, x24
        mov w5, #8
        bl  _send_frame
        b   .cmd_loop
    .wr_err:
        neg w2, w0
        mov w0, #proto.KDP_MSG_WRITE_REGS
        mov x1, x22
        mov w3, #0
        bl  _send_error
        b   .cmd_loop

    .h_read_mem:
        cmp w23, #28
        b.lo .err_bad_len_cur
        ldr x1, [x21, #0]
        cbz x1, .rm_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .rm_gen_ok:
        ldr w2, [x21, #24]
        cmp w2, #st.KDP_STUB_MAX_FRAME - 24
        b.hi .err_bad_args_cur
        ldr x0, [x21, #16]
        add x1, x19, #st.KdpStubState.rx_cobs_buf + 24
        add x3, sp, #64
        str wzr, [x3]
        ldr x8, [x19, #st.KdpStubState.fn_read_mem]
        blr x8  // advise:contract st.cb_read_mem
        add x4, x19, #st.KdpStubState.rx_cobs_buf
        ldr x1, [x21, #16]
        str x1, [x4, #0]
        ldr w1, [x21, #24]
        str w1, [x4, #8]
        str w0, [x4, #12]
        ldr w1, [sp, #64]
        str w1, [x4, #16]
        str wzr, [x4, #20]
        add w5, w0, #24
        mov w0, #proto.KDP_MSG_READ_MEM
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        bl  _send_frame
        b   .cmd_loop

    .h_write_mem:
        cmp w23, #32
        b.lo .err_bad_len_cur
        ldr x1, [x21, #0]
        cbz x1, .wm_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .wm_gen_ok:
        ldr w2, [x21, #24]
        add w5, w2, #32
        cmp w5, w23
        b.hi .err_bad_len_cur
        ldr x0, [x21, #16]
        add x1, x21, #32
        add x3, sp, #80
        str wzr, [x3]
        ldr x8, [x19, #st.KdpStubState.fn_write_mem]
        blr x8  // advise:contract st.cb_write_mem
        add x24, sp, #64
        ldr x1, [x21, #16]
        str x1, [x24, #0]
        str w0, [x24, #8]
        ldr w1, [sp, #80]
        str w1, [x24, #12]
        mov x0, x22
        mov w1, #proto.KDP_MSG_WRITE_MEM
        mov w2, #proto.KDP_FLAG_REPLY
        mov x3, x24
        mov w4, #16
        bl  _cache_store
        mov w0, #proto.KDP_MSG_WRITE_MEM
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov x4, x24
        mov w5, #16
        bl  _send_frame
        b   .cmd_loop

    // ---- BULK_READ (AArch64) ----
    .h_bulk_read:
        cmp w23, #proto.KdpBulkReadReq.SIZE
        b.lo .err_bad_len_cur
        ldr x1, [x21, #proto.KdpBulkReadReq.stop_gen]
        cbz x1, .br_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .br_gen_ok:
        ldr w3, [x21, #proto.KdpBulkReadReq.max_len]
        mov w4, #st.KDP_STUB_MAX_FRAME - proto.KDP_BULK_READ_HDR_SZ
        cmp w3, w4
        csel w3, w3, w4, ls
        ldr w5, [x21, #proto.KdpBulkReadReq.target_kind]
        cbz w5, .br_regs                // KDP_BULK_KIND_REGS == 0
        cmp w5, #proto.KDP_BULK_KIND_MEM
        b.ne .err_bad_args_cur
        // Memory chunk read
        ldr x0, [x21, #proto.KdpBulkReadReq.base_addr]
        ldr w1, [x21, #proto.KdpBulkReadReq.offset]
        add x0, x0, x1
        add x24, x19, #st.KdpStubState.rx_cobs_buf
        add x1, x24, #proto.KDP_BULK_READ_HDR_SZ
        mov w2, w3
        add x3, sp, #80
        str wzr, [x3]
        ldr x8, [x19, #st.KdpStubState.fn_read_mem]
        blr x8  // advise:contract st.cb_read_mem
        ldr x1, [x19, #st.KdpStubState.stop_gen]
        str x1, [x24, #proto.KdpBulkReadRep.stop_gen]
        ldr w1, [x21, #proto.KdpBulkReadReq.offset]
        str w1, [x24, #proto.KdpBulkReadRep.offset]
        add w2, w1, w0
        str w2, [x24, #proto.KdpBulkReadRep.total_bytes]
        str w0, [x24, #proto.KdpBulkReadRep.chunk_len]
        ldr w1, [x21, #proto.KdpBulkReadReq.chunk_seq]
        str w1, [x24, #proto.KdpBulkReadRep.chunk_seq]
        ldr w2, [sp, #80]
        str w2, [x24, #proto.KdpBulkReadRep.status]
        mov w1, #proto.KDP_BULK_FLAG_LAST
        cbz w2, .br_mem_send
        orr w1, w1, #proto.KDP_BULK_FLAG_FAULT
    .br_mem_send:
        str w1, [x24, #proto.KdpBulkReadRep.flags]
        add w5, w0, #proto.KDP_BULK_READ_HDR_SZ
        mov w0, #proto.KDP_MSG_BULK_READ
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_BULK
        mov x3, x22
        mov x4, x24
        bl  _send_frame
        b   .cmd_loop

    .br_regs:
        ldr x8, [x19, #st.KdpStubState.fn_bulk_read_regs]
        cbz x8, .br_unsup
        ldr w0, [x21, #proto.KdpBulkReadReq.bank_or_space]
        ldr w1, [x21, #proto.KdpBulkReadReq.offset]
        add x24, x19, #st.KdpStubState.rx_cobs_buf
        add x2, x24, #proto.KDP_BULK_READ_HDR_SZ
        // w3 already holds clamped max_len
        add x4, sp, #80
        str wzr, [x4]
        blr x8  // advise:contract st.cb_bulk_read_regs
        tbnz x0, #63, .br_err
        ldr x1, [x19, #st.KdpStubState.stop_gen]
        str x1, [x24, #proto.KdpBulkReadRep.stop_gen]
        ldr w2, [sp, #80]               // total_bytes
        str w2, [x24, #proto.KdpBulkReadRep.total_bytes]
        ldr w1, [x21, #proto.KdpBulkReadReq.offset]
        str w1, [x24, #proto.KdpBulkReadRep.offset]
        str w0, [x24, #proto.KdpBulkReadRep.chunk_len]
        ldr w3, [x21, #proto.KdpBulkReadReq.chunk_seq]
        str w3, [x24, #proto.KdpBulkReadRep.chunk_seq]
        str wzr, [x24, #proto.KdpBulkReadRep.status]
        add w1, w1, w0                  // offset + chunk_len
        mov w3, #proto.KDP_BULK_FLAG_LAST
        cmp w1, w2
        b.hs .br_reg_flags
        mov w3, #proto.KDP_BULK_FLAG_MORE
    .br_reg_flags:
        str w3, [x24, #proto.KdpBulkReadRep.flags]
        add w5, w0, #proto.KDP_BULK_READ_HDR_SZ
        mov w0, #proto.KDP_MSG_BULK_READ
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_BULK
        mov x3, x22
        mov x4, x24
        bl  _send_frame
        b   .cmd_loop
    .br_unsup:
        mov w0, #proto.KDP_MSG_BULK_READ
        mov x1, x22
        mov w2, #proto.KDP_ERR_UNSUP_CAP
        mov w3, #0
        bl  _send_error
        b   .cmd_loop
    .br_err:
        neg w2, w0
        mov w0, #proto.KDP_MSG_BULK_READ
        mov x1, x22
        mov w3, #0
        bl  _send_error
        b   .cmd_loop

    // ---- BULK_WRITE (AArch64) ----
    .h_bulk_write:
        cmp w23, #proto.KdpBulkWriteReq.SIZE
        b.lo .err_bad_len_cur
        ldr x1, [x21, #proto.KdpBulkWriteReq.stop_gen]
        cbz x1, .bw_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .bw_gen_ok:
        ldr w3, [x21, #proto.KdpBulkWriteReq.chunk_len]
        add w4, w3, #proto.KDP_BULK_WRITE_HDR_SZ
        cmp w4, w23
        b.hi .err_bad_len_cur
        ldr w5, [x21, #proto.KdpBulkWriteReq.target_kind]
        cbz w5, .bw_regs                // KDP_BULK_KIND_REGS == 0
        cmp w5, #proto.KDP_BULK_KIND_MEM
        b.ne .err_bad_args_cur
        // Memory chunk write
        ldr x0, [x21, #proto.KdpBulkWriteReq.base_addr]
        ldr w1, [x21, #proto.KdpBulkWriteReq.offset]
        add x0, x0, x1
        add x1, x21, #proto.KDP_BULK_WRITE_HDR_SZ
        mov w2, w3
        add x3, sp, #96
        str wzr, [x3]
        ldr x8, [x19, #st.KdpStubState.fn_write_mem]
        blr x8  // advise:contract st.cb_write_mem
        add x24, sp, #64
        ldr x1, [x19, #st.KdpStubState.stop_gen]
        str x1, [x24, #proto.KdpBulkWriteRep.stop_gen]
        ldr w1, [x21, #proto.KdpBulkWriteReq.offset]
        str w1, [x24, #proto.KdpBulkWriteRep.offset]
        str w0, [x24, #proto.KdpBulkWriteRep.written]
        ldr w1, [x21, #proto.KdpBulkWriteReq.chunk_seq]
        str w1, [x24, #proto.KdpBulkWriteRep.chunk_seq]
        ldr w1, [sp, #96]
        str w1, [x24, #proto.KdpBulkWriteRep.status]
        b   .bw_reply
    .bw_regs:
        ldr x8, [x19, #st.KdpStubState.fn_bulk_write_regs]
        cbz x8, .bw_unsup
        ldr w0, [x21, #proto.KdpBulkWriteReq.bank_or_space]
        ldr w1, [x21, #proto.KdpBulkWriteReq.offset]
        add x2, x21, #proto.KDP_BULK_WRITE_HDR_SZ
        // w3 already holds chunk_len
        blr x8  // advise:contract st.cb_bulk_write_regs
        tbnz x0, #63, .bw_err
        add x24, sp, #64
        ldr x1, [x19, #st.KdpStubState.stop_gen]
        str x1, [x24, #proto.KdpBulkWriteRep.stop_gen]
        ldr w1, [x21, #proto.KdpBulkWriteReq.offset]
        str w1, [x24, #proto.KdpBulkWriteRep.offset]
        str w0, [x24, #proto.KdpBulkWriteRep.written]
        ldr w1, [x21, #proto.KdpBulkWriteReq.chunk_seq]
        str w1, [x24, #proto.KdpBulkWriteRep.chunk_seq]
        str wzr, [x24, #proto.KdpBulkWriteRep.status]
    .bw_reply:
        mov x0, x22
        mov w1, #proto.KDP_MSG_BULK_WRITE
        mov w2, #proto.KDP_FLAG_REPLY
        mov x3, x24
        mov w4, #proto.KdpBulkWriteRep.SIZE
        bl  _cache_store
        mov w0, #proto.KDP_MSG_BULK_WRITE
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_BULK
        mov x3, x22
        mov x4, x24
        mov w5, #proto.KdpBulkWriteRep.SIZE
        bl  _send_frame
        b   .cmd_loop
    .bw_unsup:
        mov w0, #proto.KDP_MSG_BULK_WRITE
        mov x1, x22
        mov w2, #proto.KDP_ERR_UNSUP_CAP
        mov w3, #0
        bl  _send_error
        b   .cmd_loop
    .bw_err:
        neg w2, w0
        mov w0, #proto.KDP_MSG_BULK_WRITE
        mov x1, x22
        mov w3, #0
        bl  _send_error
        b   .cmd_loop

    .h_bp_set:
        cmp w23, #24
        b.lo .err_bad_len_cur
        ldr x1, [x21, #0]
        cbz x1, .bps_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .bps_gen_ok:
        ldr w0, [x21, #8]
        ldr w1, [x21, #12]
        ldr x2, [x21, #16]
        ldr x8, [x19, #st.KdpStubState.fn_bp_set]
        blr x8  // advise:contract st.cb_bp_set
        tbnz x0, #63, .bps_err
        add x24, sp, #64
        str w0, [x24, #0]
        str wzr, [x24, #4]
        mov x0, x22
        mov w1, #proto.KDP_MSG_BP_SET
        mov w2, #proto.KDP_FLAG_REPLY
        mov x3, x24
        mov w4, #8
        bl  _cache_store
        mov w0, #proto.KDP_MSG_BP_SET
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov x4, x24
        mov w5, #8
        bl  _send_frame
        b   .cmd_loop
    .bps_err:
        neg w2, w0
        mov w0, #proto.KDP_MSG_BP_SET
        mov x1, x22
        mov w3, #0
        bl  _send_error
        b   .cmd_loop

    .h_bp_clear:
        cmp w23, #12
        b.lo .err_bad_len_cur
        ldr x1, [x21, #0]
        cbz x1, .bpc_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .bpc_gen_ok:
        ldr w0, [x21, #8]
        ldr x8, [x19, #st.KdpStubState.fn_bp_clear]
        blr x8  // advise:contract st.cb_bp_clear
        tbnz x0, #63, .bpc_err
        add x24, sp, #64
        ldr w1, [x21, #8]
        str w1, [x24, #0]
        str wzr, [x24, #4]
        mov x0, x22
        mov w1, #proto.KDP_MSG_BP_CLEAR
        mov w2, #proto.KDP_FLAG_REPLY
        mov x3, x24
        mov w4, #8
        bl  _cache_store
        mov w0, #proto.KDP_MSG_BP_CLEAR
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov x4, x24
        mov w5, #8
        bl  _send_frame
        b   .cmd_loop
    .bpc_err:
        neg w2, w0
        mov w0, #proto.KDP_MSG_BP_CLEAR
        mov x1, x22
        mov w3, #0
        bl  _send_error
        b   .cmd_loop

    .h_wp_set:
        cmp w23, #24
        b.lo .err_bad_len_cur
        ldr x1, [x21, #0]
        cbz x1, .wps_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .wps_gen_ok:
        ldr w0, [x21, #8]
        ldr w1, [x21, #12]
        ldr x2, [x21, #16]
        ldr x8, [x19, #st.KdpStubState.fn_wp_set]
        blr x8  // advise:contract st.cb_wp_set
        tbnz x0, #63, .wps_err
        add x24, sp, #64
        str w0, [x24, #0]
        str wzr, [x24, #4]
        mov x0, x22
        mov w1, #proto.KDP_MSG_WP_SET
        mov w2, #proto.KDP_FLAG_REPLY
        mov x3, x24
        mov w4, #8
        bl  _cache_store
        mov w0, #proto.KDP_MSG_WP_SET
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov x4, x24
        mov w5, #8
        bl  _send_frame
        b   .cmd_loop
    .wps_err:
        neg w2, w0
        mov w0, #proto.KDP_MSG_WP_SET
        mov x1, x22
        mov w3, #0
        bl  _send_error
        b   .cmd_loop

    .h_wp_clear:
        cmp w23, #12
        b.lo .err_bad_len_cur
        ldr x1, [x21, #0]
        cbz x1, .wpc_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .wpc_gen_ok:
        ldr w0, [x21, #8]
        ldr x8, [x19, #st.KdpStubState.fn_wp_clear]
        blr x8  // advise:contract st.cb_wp_clear
        tbnz x0, #63, .wpc_err
        add x24, sp, #64
        ldr w1, [x21, #8]
        str w1, [x24, #0]
        str wzr, [x24, #4]
        mov x0, x22
        mov w1, #proto.KDP_MSG_WP_CLEAR
        mov w2, #proto.KDP_FLAG_REPLY
        mov x3, x24
        mov w4, #8
        bl  _cache_store
        mov w0, #proto.KDP_MSG_WP_CLEAR
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov x4, x24
        mov w5, #8
        bl  _send_frame
        b   .cmd_loop
    .wpc_err:
        neg w2, w0
        mov w0, #proto.KDP_MSG_WP_CLEAR
        mov x1, x22
        mov w3, #0
        bl  _send_error
        b   .cmd_loop

    .h_core_info:
        add x4, sp, #64
        ldr w1, [x19, #st.KdpStubState.online_cores]
        cbnz w1, .ci_oc_ok
        mov w1, #1
    .ci_oc_ok:
        str w1, [x4, #proto.KdpCoreInfo.online_cores]
        ldr w1, [x19, #st.KdpStubState.selected_core]
        str w1, [x4, #proto.KdpCoreInfo.active_core]
        ldr w1, [x19, #st.KdpStubState.ack_mask]
        str w1, [x4, #proto.KdpCoreInfo.ack_mask]
        ldr w1, [x19, #st.KdpStubState.timeout_mask]
        str w1, [x4, #proto.KdpCoreInfo.timeout_mask]
        ldr w1, [x19, #st.KdpStubState.non_atomic]
        str w1, [x4, #proto.KdpCoreInfo.non_atomic]
        ldr w1, [x19, #st.KdpStubState.mode_bits]
        cbnz w1, .ci_mb_ok
        mov w1, #64
    .ci_mb_ok:
        str w1, [x4, #proto.KdpCoreInfo.mode_bits]
        ldr x1, [x19, #st.KdpStubState.cond_saved_rt]
        str x1, [x4, #proto.KdpCoreInfo.cond_saved_rt]
        mov w0, #proto.KDP_MSG_CORE_INFO
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov w5, #proto.KdpCoreInfo.SIZE
        bl  _send_frame
        b   .cmd_loop

    .h_select_core:
        cmp w23, #12
        b.lo .err_bad_len_cur
        ldr x1, [x21, #0]
        cbz x1, .sc_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .sc_gen_ok:
        ldr w0, [x21, #8]
        ldr x8, [x19, #st.KdpStubState.fn_select_core]
        cbz x8, .sc_default
        blr x8  // advise:contract st.cb_select_core
        tbnz x0, #63, .sc_err
        b   .sc_ok
    .sc_default:
        ldr w1, [x19, #st.KdpStubState.online_cores]
        cbnz w1, .sc_chk
        mov w1, #1
    .sc_chk:
        cmp w0, w1
        b.hs .err_bad_args_cur
    .sc_ok:
        ldr w1, [x21, #8]
        str w1, [x19, #st.KdpStubState.selected_core]
        add x4, sp, #64
        str w1, [x4, #0]
        str wzr, [x4, #4]
        mov w0, #proto.KDP_MSG_SELECT_CORE
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov w5, #8
        bl  _send_frame
        b   .cmd_loop
    .sc_err:
        neg w2, w0
        mov w0, #proto.KDP_MSG_SELECT_CORE
        mov x1, x22
        mov w3, #0
        bl  _send_error
        b   .cmd_loop

    .h_bp_set_cond:
        cmp w23, #16
        b.lo .err_bad_len_cur
        ldr x1, [x21, #0]
        cbz x1, .bcond_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .bcond_gen_ok:
        ldr w2, [x21, #12]
        add w5, w2, #16
        cmp w5, w23
        b.hi .err_bad_len_cur
        ldr x8, [x19, #st.KdpStubState.fn_bp_set_cond]
        cbz x8, .bcond_unsup
        ldr w0, [x21, #8]
        add x1, x21, #16
        blr x8  // advise:contract st.cb_bp_set_cond
        tbnz x0, #63, .bcond_err
        add x24, sp, #64
        ldr w1, [x21, #8]
        str w1, [x24, #0]
        str wzr, [x24, #4]
        mov x0, x22
        mov w1, #proto.KDP_MSG_BP_SET_COND
        mov w2, #proto.KDP_FLAG_REPLY
        mov x3, x24
        mov w4, #8
        bl  _cache_store
        mov w0, #proto.KDP_MSG_BP_SET_COND
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov x4, x24
        mov w5, #8
        bl  _send_frame
        b   .cmd_loop
    .bcond_unsup:
        mov w0, #proto.KDP_MSG_BP_SET_COND
        mov x1, x22
        mov w2, #proto.KDP_ERR_UNSUP_CAP
        mov w3, #0
        bl  _send_error
        b   .cmd_loop
    .bcond_err:
        neg w2, w0
        mov w0, #proto.KDP_MSG_BP_SET_COND
        mov x1, x22
        mov w3, #0
        bl  _send_error
        b   .cmd_loop

    .h_step:
        cmp w23, #12
        b.lo .err_bad_len_cur
        ldr x1, [x21, #0]
        cbz x1, .stp_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .stp_gen_ok:
        ldr w1, [x21, #8]
        cbnz w1, .stp_cnt_ok
        mov w1, #1
    .stp_cnt_ok:
        str w1, [x19, #st.KdpStubState.step_count]
        mov w1, #0
        cmp w23, #16
        b.lo .stp_flg_ok
        ldr w1, [x21, #12]
    .stp_flg_ok:
        str w1, [x19, #st.KdpStubState.step_flags]
        mov w1, #st.KDP_ACT_STEP
        str w1, [x19, #st.KdpStubState.resume_action]
        add x24, sp, #64
        str wzr, [x24, #0]
        str wzr, [x24, #4]
        mov x0, x22
        mov w1, #proto.KDP_MSG_STEP
        mov w2, #proto.KDP_FLAG_REPLY
        mov x3, x24
        mov w4, #8
        bl  _cache_store
        mov w0, #proto.KDP_MSG_STEP
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov x4, x24
        mov w5, #8
        bl  _send_frame
        b   .cmd_loop

    .h_continue:
        cmp w23, #8
        b.lo .err_bad_len_cur
        ldr x1, [x21, #0]
        cbz x1, .cnt_gen_ok
        ldr x2, [x19, #st.KdpStubState.stop_gen]
        cmp x1, x2
        b.ne .err_stale_cur
    .cnt_gen_ok:
        mov w1, #st.KDP_ACT_CONTINUE
        str w1, [x19, #st.KdpStubState.resume_action]
        add x24, sp, #64
        str wzr, [x24, #0]
        str wzr, [x24, #4]
        mov x0, x22
        mov w1, #proto.KDP_MSG_CONTINUE
        mov w2, #proto.KDP_FLAG_REPLY
        mov x3, x24
        mov w4, #8
        bl  _cache_store
        mov w0, #proto.KDP_MSG_CONTINUE
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov x4, x24
        mov w5, #8
        bl  _send_frame
        b   .cmd_loop

    .h_halt:
        add x24, sp, #64
        str wzr, [x24, #0]
        str wzr, [x24, #4]
        ldr x1, [x19, #st.KdpStubState.stop_gen]
        str x1, [x24, #8]
        mov w0, #proto.KDP_MSG_HALT
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov x4, x24
        mov w5, #16
        bl  _send_frame
        b   .cmd_loop

    .h_detach:
        ldr x8, [x19, #st.KdpStubState.fn_detach]
        cbz x8, .det_no_cb
        blr x8  // advise:contract st.cb_detach
    .det_no_cb:
        mov w1, #st.KDP_ACT_DETACH
        str w1, [x19, #st.KdpStubState.resume_action]
        add x24, sp, #64
        str wzr, [x24, #0]
        str wzr, [x24, #4]
        mov w0, #proto.KDP_MSG_DETACH
        mov w1, #proto.KDP_FLAG_REPLY
        mov w2, #proto.KDP_STREAM_CONTROL
        mov x3, x22
        mov x4, x24
        mov w5, #8
        bl  _send_frame
        b   .cmd_loop

    .err_bad_len_cur:
        ldrh w0, [x20, #proto.KdpHeader.msg_type]
        mov  x1, x22
        mov  w2, #proto.KDP_ERR_BAD_LEN
        mov  w3, #0
        bl   _send_error
        b    .cmd_loop

    .err_stale_cur:
        ldrh w0, [x20, #proto.KdpHeader.msg_type]
        mov  x1, x22
        mov  w2, #proto.KDP_ERR_STALE_STOP_GEN
        ldr  w3, [x19, #st.KdpStubState.stop_gen]
        bl   _send_error
        b    .cmd_loop

    .err_bad_args_cur:
        ldrh w0, [x20, #proto.KdpHeader.msg_type]
        mov  x1, x22
        mov  w2, #proto.KDP_ERR_BAD_ARGS
        mov  w3, #0
        bl   _send_error
        b    .cmd_loop

    .done_monitor:
        str wzr, [x19, #st.KdpStubState.in_monitor]
        ldr w0, [x19, #st.KdpStubState.resume_action]
    .exit_raw:
        ldp x23, x24, [sp, #48]
        ldp x21, x22, [sp, #32]
        ldp x19, x20, [sp, #16]
        ldp x29, x30, [sp], #160
        ret
end
end
