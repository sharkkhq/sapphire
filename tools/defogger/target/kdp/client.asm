// tools/defogger/target/kdp/client.asm — Host-side KDP v1 client library (Linux x86-64)
// Dependencies: tools/defogger/target/kdp/proto.asm, codec.asm, transport_unix.asm
// Regions: text

import "defogger/target/kdp/proto.asm" as proto
import "defogger/target/kdp/codec.asm" as codec
import "defogger/target/kdp/transport_unix.asm" as xport

if_arch x86
    bits 64
end

KDP_CLI_BUF_CAP = 3584

struct KdpClient
    fd:               i32           // +0
    timeout_ms:       u32           // +4
    next_req_id:      u64           // +8
    tx_seq:           u64           // +16
    session_gen:      u64           // +24
    stop_gen:         u64           // +32
    arch_id:          u32           // +40
    priv_level:       u32           // +44
    max_frame:        u32           // +48
    hw_bp_slots:      u32           // +52
    hw_wp_slots:      u32           // +56
    core_reg_count:   u32           // +60
    core_reg_bytes:   u32           // +64
    fp_reg_bytes:     u32           // +68
    last_err:         u32           // +72
    last_flags:       u32           // +76
    last_msg_type:    u32           // +80
    last_stop_reason: u32           // +84
    last_stop_pc:     u64           // +88
    last_stop_detail: u64           // +96
    last_stop_core:   u32           // +104
    ptr_bytes:        u32           // +108
    tx_buf:           u8[3584]      // +112
    rx_buf:           u8[3584]      // +3696
    cobs_buf:         u8[3680]      // +7280 (scratch for COBS encode/decode)
end
assert KdpClient.tx_buf == 112
assert KdpClient.rx_buf == 3696
assert KdpClient.cobs_buf == 7280
assert KdpClient.SIZE == 10960

if_arch x86_64
    contract client_init
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract client_rpc
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract client_wait_stop
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract kdp_hello
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
    contract kdp_target_desc
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 224
        stack_net 0
    end
    contract kdp_read_regs
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract kdp_write_regs
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 544
        stack_net 0
    end
    contract kdp_read_mem
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 272
        stack_net 0
    end
    contract kdp_write_mem
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 544
        stack_net 0
    end
    contract kdp_core_info
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
    contract kdp_select_core
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
    contract kdp_bp_set
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract kdp_bp_clear
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
    contract kdp_bp_set_cond
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 544
        stack_net 0
    end
    contract kdp_wp_set
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract kdp_wp_clear
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
    contract kdp_step
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
    contract kdp_step_flags
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
    contract kdp_continue
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
    contract kdp_halt
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
    contract kdp_detach
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
end

region text
if_arch x86_64
    // client_init(cli=rdi, fd=esi, timeout_ms=edx)
    client_init:
        xor eax, eax
        mov ecx, KdpClient.SIZE >> 3
    .z:
        dec ecx
        mov qword [rdi + rcx * 8], rax
        jnz .z
        mov dword [rdi + KdpClient.fd], esi
        mov dword [rdi + KdpClient.timeout_ms], edx
        mov qword [rdi + KdpClient.next_req_id], 1
        ret

    // client_rpc(cli=rdi, msg_type=esi, stream_id=edx, req_id=rcx, pay_ptr=r8, pay_len=r9d) -> rax
    // If req_id == 0, auto-allocates cli.next_req_id++.
    // Returns reply payload length (>=0) on success, or negative KDP_ERR_* / -100 on transport error.
    // Reply payload is placed at cli.rx_buf + 40.
    client_rpc:
        push rbx
        push r12
        push r13
        sub rsp, 48                     // [rsp..rsp+39] = KdpHeader
        mov rbx, rdi
        mov r12d, esi                   // msg_type
        mov r13, rcx                    // req_id
        test r13, r13
        jnz .have_id
        mov r13, qword [rbx + KdpClient.next_req_id]
        inc qword [rbx + KdpClient.next_req_id]
    .have_id:
        mov word  [rsp + proto.KdpHeader.msg_type], r12w
        mov word  [rsp + proto.KdpHeader.flags], 0
        mov dword [rsp + proto.KdpHeader.stream_id], edx
        mov qword [rsp + proto.KdpHeader.request_id], r13
        mov rax, qword [rbx + KdpClient.tx_seq]
        inc rax
        mov qword [rbx + KdpClient.tx_seq], rax
        mov qword [rsp + proto.KdpHeader.sequence], rax
        mov dword [rsp + proto.KdpHeader.payload_bytes], r9d
        mov byte  [rsp + proto.KdpHeader.minor], proto.KDP_VERSION_MINOR

        mov rdi, rsp
        mov rsi, r8
        lea rdx, [rbx + KdpClient.tx_buf]
        mov ecx, KDP_CLI_BUF_CAP
        call codec.frame_encode
        test rax, rax
        js .err_xport

        mov edi, dword [rbx + KdpClient.fd]
        lea rsi, [rbx + KdpClient.tx_buf]
        mov rdx, rax
        lea rcx, [rbx + KdpClient.cobs_buf]
        call xport.unix_send_cobs_frame
        test rax, rax
        js .err_xport

    .wait_reply:
        mov edi, dword [rbx + KdpClient.fd]
        lea rsi, [rbx + KdpClient.rx_buf]
        mov edx, KDP_CLI_BUF_CAP
        mov ecx, dword [rbx + KdpClient.timeout_ms]
        lea r8, [rbx + KdpClient.cobs_buf]
        call xport.unix_recv_cobs_frame
        test rax, rax
        js .err_xport

        lea rdi, [rbx + KdpClient.rx_buf]
        mov rsi, rax
        call codec.frame_validate
        test eax, eax
        jnz .err_bad_frame

        lea r8, [rbx + KdpClient.rx_buf]
        movzx eax, word [r8 + proto.KdpHeader.msg_type]
        // Handle asynchronous STOP_NOTIFY arriving before our reply
        cmp eax, proto.KDP_MSG_STOP_NOTIFY
        jne .is_reply
        lea r9, [r8 + proto.KDP_HEADER_BYTES]
        mov rax, qword [r9 + proto.KdpStopNotify.stop_gen]
        mov qword [rbx + KdpClient.stop_gen], rax
        mov eax, dword [r9 + proto.KdpStopNotify.stop_reason]
        mov dword [rbx + KdpClient.last_stop_reason], eax
        mov eax, dword [r9 + proto.KdpStopNotify.core_id]
        mov dword [rbx + KdpClient.last_stop_core], eax
        mov rax, qword [r9 + proto.KdpStopNotify.pc]
        mov qword [rbx + KdpClient.last_stop_pc], rax
        mov rax, qword [r9 + proto.KdpStopNotify.detail]
        mov qword [rbx + KdpClient.last_stop_detail], rax
        jmp .wait_reply

    .is_reply:
        mov dword [rbx + KdpClient.last_msg_type], eax
        movzx ecx, word [r8 + proto.KdpHeader.flags]
        mov dword [rbx + KdpClient.last_flags], ecx
        test ecx, proto.KDP_FLAG_ERROR
        jz .ok_reply
        mov eax, dword [r8 + proto.KDP_HEADER_BYTES + 0]
        mov dword [rbx + KdpClient.last_err], eax
        neg rax
        jmp .out
    .ok_reply:
        mov dword [rbx + KdpClient.last_err], 0
        mov eax, dword [r8 + proto.KdpHeader.payload_bytes]
        jmp .out
    .err_bad_frame:
        mov dword [rbx + KdpClient.last_err], eax
        neg rax
        jmp .out
    .err_xport:
        mov rax, -100
    .out:
        add rsp, 48
        pop r13
        pop r12
        pop rbx
        ret

    // client_wait_stop(cli=rdi) -> rax (0 = got STOP_NOTIFY, else <0)
    client_wait_stop:
        push rbx
        mov rbx, rdi
    .lp:
        mov edi, dword [rbx + KdpClient.fd]
        lea rsi, [rbx + KdpClient.rx_buf]
        mov edx, KDP_CLI_BUF_CAP
        mov ecx, dword [rbx + KdpClient.timeout_ms]
        lea r8, [rbx + KdpClient.cobs_buf]
        call xport.unix_recv_cobs_frame
        test rax, rax
        js .err
        lea rdi, [rbx + KdpClient.rx_buf]
        mov rsi, rax
        call codec.frame_validate
        test eax, eax
        jnz .err
        lea r8, [rbx + KdpClient.rx_buf]
        movzx eax, word [r8 + proto.KdpHeader.msg_type]
        cmp eax, proto.KDP_MSG_STOP_NOTIFY
        jne .lp
        lea r9, [r8 + proto.KDP_HEADER_BYTES]
        mov rax, qword [r9 + proto.KdpStopNotify.stop_gen]
        mov qword [rbx + KdpClient.stop_gen], rax
        mov eax, dword [r9 + proto.KdpStopNotify.stop_reason]
        mov dword [rbx + KdpClient.last_stop_reason], eax
        mov eax, dword [r9 + proto.KdpStopNotify.core_id]
        mov dword [rbx + KdpClient.last_stop_core], eax
        mov rax, qword [r9 + proto.KdpStopNotify.pc]
        mov qword [rbx + KdpClient.last_stop_pc], rax
        mov rax, qword [r9 + proto.KdpStopNotify.detail]
        mov qword [rbx + KdpClient.last_stop_detail], rax
        xor eax, eax
        pop rbx
        ret
    .err:
        mov rax, -100
        pop rbx
        ret

    // kdp_hello(cli=rdi) -> rax (0 or <0)
    kdp_hello:
        push rbx
        sub rsp, 32
        mov rbx, rdi
        // Wait (up to 5000 ms) for stub's 0x00 COBS readiness delimiter
        // (avoids overflowing 16B UART FIFO during BIOS boot even under heavy host CPU load;
        //  returns immediately once the stub emits 0x00)
        mov edi, dword [rbx + KdpClient.fd]
        mov dword [rsp + 16], edi
        mov word  [rsp + 20], 1         // POLLIN
        mov word  [rsp + 22], 0
        mov eax, 7                      // SYS_POLL
        lea rdi, [rsp + 16]
        mov esi, 1
        mov edx, 5000
        syscall
        test rax, rax
        jle .send_hello
        mov edi, dword [rbx + KdpClient.fd]
        lea rsi, [rsp + 24]
        mov edx, 1
        mov eax, 0                      // SYS_READ
        syscall
    .send_hello:

        mov byte  [rsp + 0], proto.KDP_VERSION_MAJOR
        mov byte  [rsp + 1], proto.KDP_VERSION_MINOR
        mov word  [rsp + 2], 0
        mov dword [rsp + 4], 3072
        mov rdi, rbx
        mov esi, proto.KDP_MSG_HELLO
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        mov r9d, 8
        call client_rpc
        cmp rax, 32
        jl .fail
        lea r8, [rbx + KdpClient.rx_buf + proto.KDP_HEADER_BYTES]
        mov eax, dword [r8 + 4]
        mov dword [rbx + KdpClient.max_frame], eax
        mov rax, qword [r8 + 8]
        mov qword [rbx + KdpClient.session_gen], rax
        mov rax, qword [r8 + 16]
        mov qword [rbx + KdpClient.stop_gen], rax
        xor eax, eax
        jmp .out
    .fail_timeout:
        mov rax, -100
        jmp .out
    .fail:
        test rax, rax
        js .out
        mov rax, -proto.KDP_ERR_BAD_LEN
    .out:
        add rsp, 32
        pop rbx
        ret

    // kdp_target_desc(cli=rdi) -> rax (0 or <0)
    kdp_target_desc:
        push rbx
        mov rbx, rdi
        mov esi, proto.KDP_MSG_TARGET_DESC
        mov edx, proto.KDP_STREAM_META
        xor ecx, ecx
        xor r8d, r8d
        xor r9d, r9d
        call client_rpc
        cmp rax, proto.KdpTargetDesc.SIZE
        jl .fail
        lea r8, [rbx + KdpClient.rx_buf + proto.KDP_HEADER_BYTES]
        mov eax, dword [r8 + proto.KdpTargetDesc.arch_id]
        mov dword [rbx + KdpClient.arch_id], eax
        movzx eax, byte [r8 + proto.KdpTargetDesc.ptr_bytes]
        mov dword [rbx + KdpClient.ptr_bytes], eax
        movzx eax, byte [r8 + proto.KdpTargetDesc.priv_level]
        mov dword [rbx + KdpClient.priv_level], eax
        mov eax, dword [r8 + proto.KdpTargetDesc.hw_bp_count]
        mov dword [rbx + KdpClient.hw_bp_slots], eax
        mov eax, dword [r8 + proto.KdpTargetDesc.hw_wp_count]
        mov dword [rbx + KdpClient.hw_wp_slots], eax
        mov eax, dword [r8 + proto.KdpTargetDesc.core_reg_count]
        mov dword [rbx + KdpClient.core_reg_count], eax
        mov eax, dword [r8 + proto.KdpTargetDesc.core_reg_bytes]
        mov dword [rbx + KdpClient.core_reg_bytes], eax
        mov eax, dword [r8 + proto.KdpTargetDesc.fp_reg_bytes]
        mov dword [rbx + KdpClient.fp_reg_bytes], eax
        xor eax, eax
        pop rbx
        ret
    .fail:
        test rax, rax
        js .out
        mov rax, -proto.KDP_ERR_BAD_LEN
    .out:
        pop rbx
        ret

    // kdp_read_regs(cli=rdi, bank=esi, out_buf=rdx, out_cap=ecx) -> rax (bytes or <0)
    kdp_read_regs:
        push rbx
        push r12
        push r13
        sub rsp, 24
        mov rbx, rdi
        mov r12, rdx
        mov r13d, ecx
        mov rax, qword [rbx + KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], esi
        mov dword [rsp + 12], 0
        mov esi, proto.KDP_MSG_READ_REGS
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        mov r9d, 16
        call client_rpc
        cmp rax, 16
        jl .fail
        lea r8, [rbx + KdpClient.rx_buf + proto.KDP_HEADER_BYTES]
        mov eax, dword [r8 + 12]        // avail_bytes
        cmp eax, r13d
        jbe .cp_ok
        mov eax, r13d
    .cp_ok:
        mov ecx, eax
        lea rsi, [r8 + 16]
        mov rdi, r12
        test ecx, ecx
        jz .done
    .cp:
        movzx edx, byte [rsi]
        mov byte [rdi], dl
        inc rsi
        inc rdi
        dec ecx
        jnz .cp
    .done:
        jmp .out
    .fail:
        test rax, rax
        js .out
        mov rax, -proto.KDP_ERR_BAD_LEN
    .out:
        add rsp, 24
        pop r13
        pop r12
        pop rbx
        ret

    // kdp_read_mem(cli=rdi, addr=rsi, out_buf=rdx, len=ecx, out_fault=r8) -> rax (read_len or <0)
    kdp_read_mem:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 40
        mov rbx, rdi
        mov r12, rdx                    // out_buf
        mov r13d, ecx                   // len
        mov r14, r8                     // out_fault
        mov rax, qword [rbx + KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], 0          // space = 0
        mov dword [rsp + 12], 0         // flags = 0
        mov qword [rsp + 16], rsi       // addr
        mov dword [rsp + 24], ecx       // len
        mov dword [rsp + 28], 0
        mov esi, proto.KDP_MSG_READ_MEM
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        mov r9d, 32
        call client_rpc
        cmp rax, 24
        jl .fail
        lea r8, [rbx + KdpClient.rx_buf + proto.KDP_HEADER_BYTES]
        mov eax, dword [r8 + 12]        // read_len
        mov edx, dword [r8 + 16]        // fault_reason
        test r14, r14
        jz .no_flt_ptr
        mov dword [r14], edx
    .no_flt_ptr:
        cmp eax, r13d
        jbe .cp_ok
        mov eax, r13d
    .cp_ok:
        mov ecx, eax
        lea rsi, [r8 + 24]
        mov rdi, r12
        test ecx, ecx
        jz .out
    .cp:
        movzx edx, byte [rsi]
        mov byte [rdi], dl
        inc rsi
        inc rdi
        dec ecx
        jnz .cp
        jmp .out
    .fail:
        test rax, rax
        js .out
        mov rax, -proto.KDP_ERR_BAD_LEN
    .out:
        add rsp, 40
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // kdp_write_mem(cli=rdi, addr=rsi, in_buf=rdx, len=ecx, out_fault=r8) -> rax (written or <0)
    kdp_write_mem:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 296                    // [rsp..rsp+31]=header, [rsp+32..rsp+287]=data(<=256B)
        mov rbx, rdi
        mov r12, rdx                    // in_buf
        mov r13d, ecx                   // len
        mov r14, r8                     // out_fault
        cmp r13d, 256
        ja .bad_len
        mov rax, qword [rbx + KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], 0          // space = 0
        mov dword [rsp + 12], 0         // flags = 0
        mov qword [rsp + 16], rsi       // addr
        mov dword [rsp + 24], r13d      // len
        mov dword [rsp + 28], 0
        test r13d, r13d
        jz .do_rpc
        xor ecx, ecx
    .cp_in:
        movzx eax, byte [r12 + rcx]
        mov byte [rsp + 32 + rcx], al
        inc ecx
        cmp ecx, r13d
        jb .cp_in
    .do_rpc:
        mov rdi, rbx
        mov esi, proto.KDP_MSG_WRITE_MEM
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        lea r9d, [r13d + 32]
        call client_rpc
        cmp rax, 16
        jl .fail
        lea r8, [rbx + KdpClient.rx_buf + proto.KDP_HEADER_BYTES]
        mov eax, dword [r8 + 8]         // written
        mov edx, dword [r8 + 12]        // fault_reason
        test r14, r14
        jz .out
        mov dword [r14], edx
        jmp .out
    .bad_len:
        mov rax, -proto.KDP_ERR_BAD_LEN
        jmp .out
    .fail:
        test rax, rax
        js .out
        mov rax, -proto.KDP_ERR_BAD_LEN
    .out:
        add rsp, 296
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // kdp_bp_set(cli=rdi, kind=esi, size=edx, addr=rcx, explicit_req_id=r8) -> rax (bp_id or <0)
    kdp_bp_set:
        push rbx
        sub rsp, 32
        mov rbx, rdi
        mov rax, qword [rbx + KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], esi
        mov dword [rsp + 12], edx
        mov qword [rsp + 16], rcx
        mov rcx, r8                     // explicit_req_id (0 = auto)
        mov esi, proto.KDP_MSG_BP_SET
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        mov r8, rsp
        mov r9d, 24
        call client_rpc
        cmp rax, 8
        jl .fail
        mov eax, dword [rbx + KdpClient.rx_buf + proto.KDP_HEADER_BYTES + 0]
        jmp .out
    .fail:
        test rax, rax
        js .out
        mov rax, -proto.KDP_ERR_BAD_LEN
    .out:
        add rsp, 32
        pop rbx
        ret

    // kdp_bp_clear(cli=rdi, bp_id=esi) -> rax (0 or <0)
    kdp_bp_clear:
        push rbx
        sub rsp, 24
        mov rbx, rdi
        mov rax, qword [rbx + KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], esi
        mov dword [rsp + 12], 0
        mov esi, proto.KDP_MSG_BP_CLEAR
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        mov r9d, 16
        call client_rpc
        test rax, rax
        js .out
        xor eax, eax
    .out:
        add rsp, 24
        pop rbx
        ret

    // kdp_wp_set(cli=rdi, access=esi, size=edx, addr=rcx) -> rax (wp_id or <0)
    kdp_wp_set:
        push rbx
        sub rsp, 32
        mov rbx, rdi
        mov rax, qword [rbx + KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], esi
        mov dword [rsp + 12], edx
        mov qword [rsp + 16], rcx
        mov esi, proto.KDP_MSG_WP_SET
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        mov r9d, 24
        call client_rpc
        cmp rax, 8
        jl .fail
        mov eax, dword [rbx + KdpClient.rx_buf + proto.KDP_HEADER_BYTES + 0]
        jmp .out
    .fail:
        test rax, rax
        js .out
        mov rax, -proto.KDP_ERR_BAD_LEN
    .out:
        add rsp, 32
        pop rbx
        ret

    // kdp_wp_clear(cli=rdi, wp_id=esi) -> rax (0 or <0)
    kdp_wp_clear:
        push rbx
        sub rsp, 24
        mov rbx, rdi
        mov rax, qword [rbx + KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], esi
        mov dword [rsp + 12], 0
        mov esi, proto.KDP_MSG_WP_CLEAR
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        mov r9d, 16
        call client_rpc
        test rax, rax
        js .out
        xor eax, eax
    .out:
        add rsp, 24
        pop rbx
        ret

    // kdp_step(cli=rdi, count=esi) -> rax (0 or <0)
    kdp_step:
        push rbx
        sub rsp, 24
        mov rbx, rdi
        mov rax, qword [rbx + KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], esi
        mov dword [rsp + 12], 0
        mov esi, proto.KDP_MSG_STEP
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        mov r9d, 16
        call client_rpc
        test rax, rax
        js .out
        xor eax, eax
    .out:
        add rsp, 24
        pop rbx
        ret

    // kdp_continue(cli=rdi) -> rax (0 or <0)
    kdp_continue:
        push rbx
        sub rsp, 24
        mov rbx, rdi
        mov rax, qword [rbx + KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], 0
        mov dword [rsp + 12], 0
        mov esi, proto.KDP_MSG_CONTINUE
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        mov r9d, 16
        call client_rpc
        test rax, rax
        js .out
        xor eax, eax
    .out:
        add rsp, 24
        pop rbx
        ret

    // kdp_detach(cli=rdi) -> rax (0 or <0)
    kdp_detach:
        push rbx
        sub rsp, 16
        mov rbx, rdi
        mov qword [rsp + 0], 0
        mov esi, proto.KDP_MSG_DETACH
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        mov r9d, 8
        call client_rpc
        test rax, rax
        js .out
        xor eax, eax
    .out:
        add rsp, 16
        pop rbx
        ret

    // kdp_write_regs(cli=rdi, bank=esi, pairs=rdx, count=ecx) -> rax (written or <0)
    // Max 16 pairs (256 bytes + 16 header = 272 bytes)
    kdp_write_regs:
        push rbx
        sub rsp, 304
        mov rbx, rdi
        cmp ecx, 16
        ja .bad
        mov rax, qword [rbx + KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], esi
        mov dword [rsp + 12], ecx
        mov r9d, ecx
        shl r9d, 4                      // count * 16
        test r9d, r9d
        jz .send
        lea rdi, [rsp + 16]
        mov rsi, rdx
        mov eax, r9d
    .cp:
        movzx edx, byte [rsi]
        mov byte [rdi], dl
        inc rsi
        inc rdi
        dec eax
        jnz .cp
    .send:
        add r9d, 16
        mov rdi, rbx
        mov esi, proto.KDP_MSG_WRITE_REGS
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        call client_rpc
        cmp rax, 8
        jl .fail
        mov eax, dword [rbx + KdpClient.rx_buf + proto.KDP_HEADER_BYTES + 4]
        jmp .out
    .bad:
        mov rax, -proto.KDP_ERR_BAD_ARGS
        jmp .out
    .fail:
        test rax, rax
        js .out
        mov rax, -proto.KDP_ERR_BAD_LEN
    .out:
        add rsp, 304
        pop rbx
        ret

    // kdp_core_info(cli=rdi, out_info=rsi) -> rax (0 or <0)
    kdp_core_info:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        mov esi, proto.KDP_MSG_CORE_INFO
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        xor r8d, r8d
        xor r9d, r9d
        call client_rpc
        cmp rax, proto.KdpCoreInfo.SIZE
        jl .fail
        lea rsi, [rbx + KdpClient.rx_buf + proto.KDP_HEADER_BYTES]
        mov rdi, r12
        mov ecx, proto.KdpCoreInfo.SIZE
    .cp:
        movzx edx, byte [rsi]
        mov byte [rdi], dl
        inc rsi
        inc rdi
        dec ecx
        jnz .cp
        xor eax, eax
        jmp .out
    .fail:
        test rax, rax
        js .out
        mov rax, -proto.KDP_ERR_BAD_LEN
    .out:
        pop r12
        pop rbx
        ret

    // kdp_select_core(cli=rdi, core_id=esi) -> rax (0 or <0)
    kdp_select_core:
        push rbx
        sub rsp, 24
        mov rbx, rdi
        mov rax, qword [rbx + KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], esi
        mov dword [rsp + 12], 0
        mov esi, proto.KDP_MSG_SELECT_CORE
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        mov r9d, 16
        call client_rpc
        test rax, rax
        js .out
        xor eax, eax
    .out:
        add rsp, 24
        pop rbx
        ret

    // kdp_bp_set_cond(cli=rdi, bp_id=esi, ksp_ptr=rdx, ksp_len=ecx) -> rax (0 or <0)
    kdp_bp_set_cond:
        push rbx
        sub rsp, 304
        mov rbx, rdi
        cmp ecx, 256
        ja .bad
        mov rax, qword [rbx + KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], esi
        mov dword [rsp + 12], ecx
        mov r9d, ecx
        test ecx, ecx
        jz .send
        lea rdi, [rsp + 16]
        mov rsi, rdx
    .cp:
        movzx eax, byte [rsi]
        mov byte [rdi], al
        inc rsi
        inc rdi
        dec ecx
        jnz .cp
    .send:
        add r9d, 16
        mov rdi, rbx
        mov esi, proto.KDP_MSG_BP_SET_COND
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        call client_rpc
        test rax, rax
        js .out
        xor eax, eax
        jmp .out
    .bad:
        mov rax, -proto.KDP_ERR_BAD_ARGS
    .out:
        add rsp, 304
        pop rbx
        ret

    // kdp_step_flags(cli=rdi, count=esi, flags=edx) -> rax (0 or <0)
    kdp_step_flags:
        push rbx
        sub rsp, 24
        mov rbx, rdi
        mov rax, qword [rbx + KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], esi
        mov dword [rsp + 12], edx
        mov esi, proto.KDP_MSG_STEP
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        mov r9d, 16
        call client_rpc
        test rax, rax
        js .out
        xor eax, eax
    .out:
        add rsp, 24
        pop rbx
        ret

    // kdp_halt(cli=rdi) -> rax (0 or <0)
    kdp_halt:
        push rbx
        sub rsp, 16
        mov rbx, rdi
        mov qword [rsp + 0], 0
        mov esi, proto.KDP_MSG_HALT
        xor edx, edx                    // KDP_STREAM_CONTROL == 0
        xor ecx, ecx
        mov r8, rsp
        mov r9d, 8
        call client_rpc
        cmp rax, 16
        jl .fail
        mov rax, qword [rbx + KdpClient.rx_buf + proto.KDP_HEADER_BYTES + 8]
        mov qword [rbx + KdpClient.stop_gen], rax
        xor eax, eax
        jmp .out
    .fail:
        test rax, rax
        js .out
        mov rax, -proto.KDP_ERR_BAD_LEN
    .out:
        add rsp, 16
        pop rbx
        ret
end
end
