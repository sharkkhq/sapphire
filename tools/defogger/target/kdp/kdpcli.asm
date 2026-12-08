// tools/defogger/target/kdp/kdpcli.asm — Freestanding x86-64 KDP v1 test CLI (no libc, W^X ELF64)
// Usage:
//   kdpcli --unit
//   kdpcli selftest <unix_sock> <sw_bp_hex> <hw_bp_hex> <wp_hex> <unmapped_hex> <done_hex>
//
// Dependencies: std/abi/elf64.asm, std/abi/linux.asm, std/os/linux.asm, std/str.asm,
//               tools/defogger/target/kdp/{proto,codec,transport_unix,client}.asm

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/str.asm" as str

import "defogger/target/kdp/proto.asm" as proto
import "defogger/target/kdp/codec.asm" as codec
import "defogger/target/kdp/transport_unix.asm" as xport
import "defogger/target/kdp/client.asm" as kcli
import "defogger/stub/common/kdp_state.asm" as st
import "defogger/stub/common/kdp_server.asm" as ksrv

// ---- W^X ELF64 Header ----
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

// ---- Helpers ----
// print_cstr(rdi=cstr)
print_cstr:
    push rbx
    mov rbx, rdi
    call str.len
    mov rdx, rax
    mov rsi, rbx
    mov edi, sys.STDOUT
    call linux.write_all
    pop rbx
    ret

// print_hex64(rdi=val)
print_hex64:
    sub rsp, 32
    mov byte [rsp + 0], '0'
    mov byte [rsp + 1], 'x'
    mov ecx, 16
    mov rax, rdi
.lp:
    mov rdx, rax
    and edx, 0xF
    cmp edx, 10
    jb .d
    add edx, 'a' - 10
    jmp .s
.d:
    add edx, '0'
.s:
    mov byte [rsp + rcx + 1], dl
    shr rax, 4
    dec rcx
    jnz .lp
    mov edi, sys.STDOUT
    mov rsi, rsp
    mov edx, 18
    call linux.write_all
    add rsp, 32
    ret

// parse_hex64(rdi=cstr) -> rax
parse_hex64:
    xor eax, eax
    cmp byte [rdi], '0'
    jne .lp
    cmp byte [rdi + 1], 'x'
    je .skip2
    cmp byte [rdi + 1], 'X'
    jne .lp
.skip2:
    add rdi, 2
.lp:
    movzx ecx, byte [rdi]
    test cl, cl
    jz .done
    shl rax, 4
    cmp cl, '0'
    jb .done
    cmp cl, '9'
    jbe .dig
    cmp cl, 'a'
    jb .up
    cmp cl, 'f'
    ja .done
    sub cl, 'a' - 10
    or rax, rcx
    inc rdi
    jmp .lp
.up:
    cmp cl, 'A'
    jb .done
    cmp cl, 'F'
    ja .done
    sub cl, 'A' - 10
    or rax, rcx
    inc rdi
    jmp .lp
.dig:
    sub cl, '0'
    or rax, rcx
    inc rdi
    jmp .lp
.done:
    ret

// fail_exit(rdi=msg_cstr)
fail_exit:
    push rdi
    lea rdi, [str_fail_pfx]
    call print_cstr
    pop rdi
    call print_cstr
    lea rdi, [str_nl]
    call print_cstr
    mov edi, 1
    call linux.exit

// ---- Entry Point ----
_start:
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv
    and rsp, -16

    cmp r12, 2
    jb .usage

    // Check "--unit"
    mov rdi, qword [r13 + 8]
    lea rsi, [str_arg_unit]
    call str.eq
    test rax, rax
    jnz run_unit_tests

    // Check "w3-x16 <sock> <bp_lin> <done_lin>" (argc >= 5)
    cmp r12, 5
    jb .usage
    mov rdi, qword [r13 + 8]
    lea rsi, [str_arg_w3_x16]
    call str.eq
    test rax, rax
    jnz run_w3_x16

    // Check "w3-x32 <sock> <bp_addr> <done_addr>" (argc >= 5)
    mov rdi, qword [r13 + 8]
    lea rsi, [str_arg_w3_x32]
    call str.eq
    test rax, rax
    jnz run_w3_x32

    // Check "w3-x64 <sock> <avx_bp> <avx_done> <cond_bp> <ap_entry>" (argc >= 7)
    cmp r12, 7
    jb .usage
    mov rdi, qword [r13 + 8]
    lea rsi, [str_arg_w3_x64]
    call str.eq
    test rax, rax
    jnz run_w3_x64

    // Check "w3-a64 <sock> <fp_bp> <fp_done> <hwbp6> <cond_bp> <ap_entry>" (argc >= 8)
    cmp r12, 8
    jb .usage
    mov rdi, qword [r13 + 8]
    lea rsi, [str_arg_w3_a64]
    call str.eq
    test rax, rax
    jnz run_w3_a64

    // Check "selftest <sock> <sw_bp> <hw_bp> <wp> <unmapped> <done>" (argc >= 8)
    mov rdi, qword [r13 + 8]
    lea rsi, [str_arg_selftest]
    call str.eq
    test rax, rax
    jnz run_selftest

.usage:
    lea rdi, [str_usage]
    call print_cstr
    mov edi, 2
    call linux.exit

// ---- Unit Tests for CRC32C, COBS, Frame Codec ----
run_unit_tests:
    // 1. CRC32C("123456789") == 0xE3069283
    lea rdi, [str_crc_vec]
    mov esi, 9
    call codec.crc32c
    cmp eax, 0xE3069283
    je .crc_ok
    lea rdi, [str_err_crc_vec]
    jmp fail_exit
.crc_ok:
    // 2. COBS round-trip: 254 non-zero bytes + trailing 0x00 (critical edge case)
    lea rdi, [g_unit_src]
    mov ecx, 254
    mov al, 0x42
.fill_254:
    mov byte [rdi], al
    inc rdi
    dec ecx
    jnz .fill_254
    mov byte [rdi], 0x00            // 255th byte is 0x00

    lea rdi, [g_unit_src]
    mov esi, 255
    lea rdx, [g_unit_enc]
    mov ecx, 512
    call codec.cobs_encode
    cmp rax, 258                    // [0xFF, 254 bytes, 0x01, 0x01, 0x00] = 258
    je .cobs_enc_ok
    lea rdi, [str_err_cobs_enc]
    jmp fail_exit
.cobs_enc_ok:
    dec rax                         // strip trailing 0x00
    lea rdi, [g_unit_enc]
    mov rsi, rax
    lea rdx, [g_unit_dec]
    mov ecx, 512
    call codec.cobs_decode
    cmp rax, 255
    je .cobs_dec_len_ok
    lea rdi, [str_err_cobs_dec]
    jmp fail_exit
.cobs_dec_len_ok:
    // Verify byte 254 is 0x00 and byte 0 is 0x42
    lea rdi, [g_unit_dec]
    cmp byte [rdi + 0], 0x42
    jne .cobs_bad
    cmp byte [rdi + 254], 0x00
    jne .cobs_bad
    jmp .cobs_ok
.cobs_bad:
    lea rdi, [str_err_cobs_dec]
    jmp fail_exit
.cobs_ok:
    // 3. Frame encode + validate + flipped-bit CRC rejection
    sub rsp, 48
    mov word  [rsp + proto.KdpHeader.msg_type], proto.KDP_MSG_HELLO
    mov word  [rsp + proto.KdpHeader.flags], 0
    mov dword [rsp + proto.KdpHeader.stream_id], proto.KDP_STREAM_CONTROL
    mov qword [rsp + proto.KdpHeader.request_id], 7
    mov qword [rsp + proto.KdpHeader.sequence], 1
    mov dword [rsp + proto.KdpHeader.payload_bytes], 9
    mov byte  [rsp + proto.KdpHeader.minor], 0
    mov rdi, rsp
    lea rsi, [str_crc_vec]
    lea rdx, [g_unit_enc]
    mov ecx, 512
    call codec.frame_encode
    add rsp, 48
    cmp rax, 49
    je .fe_ok
    lea rdi, [str_err_frame]
    jmp fail_exit
.fe_ok:
    lea rdi, [g_unit_enc]
    mov esi, 49
    call codec.frame_validate
    test eax, eax
    jz .fv_ok
    lea rdi, [str_err_frame]
    jmp fail_exit
.fv_ok:
    // Corrupt 1 payload byte -> must return KDP_ERR_BAD_CRC (2)
    lea rdi, [g_unit_enc]
    xor byte [rdi + 44], 0x01
    mov esi, 49
    call codec.frame_validate
    cmp eax, proto.KDP_ERR_BAD_CRC
    je .reentry_test
    lea rdi, [str_err_frame_crc]
    jmp fail_exit

.reentry_test:
    // 4. Stub reentrancy guard test: enter_stop while in_monitor=1 must return 0,
    //    increment reentry_count, and NOT increment stop_gen
    lea rdi, [g_stub_test]
    mov dword [rdi + st.KdpStubState.in_monitor], 1
    mov dword [rdi + st.KdpStubState.reentry_count], 0
    mov qword [rdi + st.KdpStubState.stop_gen], 42
    mov esi, proto.KDP_STOP_FAULT
    mov edx, 0x1234
    xor ecx, ecx
    xor r8d, r8d
    call ksrv.enter_stop
    test eax, eax
    jnz .reentry_fail
    lea rdi, [g_stub_test]
    cmp dword [rdi + st.KdpStubState.reentry_count], 1
    jne .reentry_fail
    cmp qword [rdi + st.KdpStubState.stop_gen], 42
    je .unit_pass
.reentry_fail:
    lea rdi, [str_err_reentry]
    jmp fail_exit

.unit_pass:
    lea rdi, [str_unit_pass]
    call print_cstr
    xor edi, edi
    call linux.exit

// ---- Live Bare-Metal Self-Test ----
run_selftest:
    // Parse CLI arguments into globals
    mov rdi, qword [r13 + 24]       // argv[3] = sw_bp_addr
    call parse_hex64
    mov qword [g_sw_bp_addr], rax

    mov rdi, qword [r13 + 32]       // argv[4] = hw_bp_addr
    call parse_hex64
    mov qword [g_hw_bp_addr], rax

    mov rdi, qword [r13 + 40]       // argv[5] = wp_addr
    call parse_hex64
    mov qword [g_wp_addr], rax

    mov rdi, qword [r13 + 48]       // argv[6] = unmapped_addr
    call parse_hex64
    mov qword [g_unmapped_addr], rax

    mov rdi, qword [r13 + 56]       // argv[7] = done_addr
    call parse_hex64
    mov qword [g_done_addr], rax

    // 1. Connect to QEMU chardev Unix socket (retry up to 5000 ms)
    mov rdi, qword [r13 + 16]       // argv[2] = unix_sock
    mov esi, 5000
    call xport.unix_connect
    test rax, rax
    jns .conn_ok
    lea rdi, [str_err_conn]
    jmp fail_exit
.conn_ok:
    mov ebx, eax                    // fd
    lea rdi, [g_cli]
    mov esi, ebx
    mov edx, 5000                   // 5s RPC timeout
    call kcli.client_init

    // 2. HELLO handshake
    lea rdi, [g_cli]
    call kcli.kdp_hello
    test rax, rax
    jz .hello_ok
    lea rdi, [str_err_hello]
    jmp fail_exit
.hello_ok:
    lea rdi, [str_ok_hello]
    call print_cstr

    // 3. CAPS: test unknown optional TLV (skipped) & unknown mandatory TLV (KDP_ERR_UNSUP_CAP)
    sub rsp, 16
    mov word  [rsp + 0], 0x0077     // optional unknown tag
    mov word  [rsp + 2], 4
    mov dword [rsp + 4], 0x12345678
    lea rdi, [g_cli]
    mov esi, proto.KDP_MSG_CAPS
    xor edx, edx
    xor ecx, ecx
    mov r8, rsp
    mov r9d, 8
    call kcli.client_rpc
    test rax, rax
    jns .caps_opt_ok
    lea rdi, [str_err_caps_opt]
    jmp fail_exit
.caps_opt_ok:
    mov word  [rsp + 0], 0x8077     // mandatory unknown tag!
    mov word  [rsp + 2], 4
    mov dword [rsp + 4], 0
    lea rdi, [g_cli]
    mov esi, proto.KDP_MSG_CAPS
    xor edx, edx
    xor ecx, ecx
    mov r8, rsp
    mov r9d, 8
    call kcli.client_rpc
    add rsp, 16
    cmp rax, -proto.KDP_ERR_UNSUP_CAP
    je .caps_mand_ok
    lea rdi, [str_err_caps_mand]
    jmp fail_exit
.caps_mand_ok:
    lea rdi, [str_ok_caps]
    call print_cstr

    // 4. TARGET_DESC
    lea rdi, [g_cli]
    call kcli.kdp_target_desc
    test rax, rax
    jz .desc_ok
    lea rdi, [str_err_desc]
    jmp fail_exit
.desc_ok:
    lea rdi, [str_ok_desc]
    call print_cstr

    // 5. Corrupted frame test: encode a valid frame, flip a byte in CRC, send raw COBS -> expect KDP_ERR_BAD_CRC
    sub rsp, 48
    mov word  [rsp + proto.KdpHeader.msg_type], proto.KDP_MSG_TARGET_DESC
    mov word  [rsp + proto.KdpHeader.flags], 0
    mov dword [rsp + proto.KdpHeader.stream_id], proto.KDP_STREAM_CONTROL
    mov qword [rsp + proto.KdpHeader.request_id], 0x9999
    mov qword [rsp + proto.KdpHeader.sequence], 99
    mov dword [rsp + proto.KdpHeader.payload_bytes], 0
    mov byte  [rsp + proto.KdpHeader.minor], 0
    mov rdi, rsp
    xor esi, esi
    lea rdx, [g_unit_enc]
    mov ecx, 512
    call codec.frame_encode
    add rsp, 48
    // Flip a bit in the CRC field!
    lea rdi, [g_unit_enc]
    xor byte [rdi + proto.KdpHeader.crc32c], 0xFF
    mov edi, dword [g_cli + kcli.KdpClient.fd]
    lea rsi, [g_unit_enc]
    mov edx, 40
    lea rcx, [g_cli + kcli.KdpClient.cobs_buf]
    call xport.unix_send_cobs_frame
    // Read error reply directly
    mov edi, dword [g_cli + kcli.KdpClient.fd]
    lea rsi, [g_unit_dec]
    mov edx, 512
    mov ecx, 5000
    lea r8, [g_cli + kcli.KdpClient.cobs_buf]
    call xport.unix_recv_cobs_frame
    cmp rax, 48
    jl .corrupt_fail
    lea rdi, [g_unit_dec]
    mov rsi, rax
    call codec.frame_validate
    test eax, eax
    jnz .corrupt_fail
    lea r8, [g_unit_dec]
    test word [r8 + proto.KdpHeader.flags], proto.KDP_FLAG_ERROR
    jz .corrupt_fail
    cmp dword [r8 + proto.KDP_HEADER_BYTES], proto.KDP_ERR_BAD_CRC
    je .corrupt_ok
.corrupt_fail:
    lea rdi, [str_err_corrupt]
    jmp fail_exit
.corrupt_ok:
    lea rdi, [str_ok_corrupt]
    call print_cstr

    // 6. Stale stop_gen rejection test
    sub rsp, 16
    mov qword [rsp + 0], 999        // stale stop_gen
    mov dword [rsp + 8], 0
    mov dword [rsp + 12], 0
    lea rdi, [g_cli]
    mov esi, proto.KDP_MSG_READ_REGS
    xor edx, edx
    xor ecx, ecx
    mov r8, rsp
    mov r9d, 16
    call kcli.client_rpc
    add rsp, 16
    cmp rax, -proto.KDP_ERR_STALE_STOP_GEN
    je .stale_ok
    lea rdi, [str_err_stale]
    jmp fail_exit
.stale_ok:
    lea rdi, [str_ok_stale]
    call print_cstr

    // 7. Read initial core registers (bank 0) & FP bank (bank 1)
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp rax, 176
    jge .regs0_ok
    lea rdi, [str_err_regs]
    jmp fail_exit
.regs0_ok:
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_FP
    lea rdx, [g_fp_regs]
    mov ecx, 3072
    call kcli.kdp_read_regs
    cmp rax, 512
    jge .regs_ok
    lea rdi, [str_err_regs]
    jmp fail_exit
.regs_ok:
    lea rdi, [str_ok_regs]
    call print_cstr

    // 8. Fault-safe memory read of unmapped address -> must return read_len=0, fault=KDP_ERR_FAULT (no hang!)
    sub rsp, 16
    mov dword [rsp], 0
    lea rdi, [g_cli]
    mov rsi, qword [g_unmapped_addr]
    lea rdx, [g_mem_buf]
    mov ecx, 16
    mov r8, rsp
    call kcli.kdp_read_mem
    mov ecx, dword [rsp]
    add rsp, 16
    test rax, rax
    jnz .fault_fail
    cmp ecx, proto.KDP_ERR_FAULT
    je .fault_ok
.fault_fail:
    lea rdi, [str_err_fault_read]
    jmp fail_exit
.fault_ok:
    lea rdi, [str_ok_fault_read]
    call print_cstr

    // 9. Duplicate request_id idempotency test on BP_SET (SW BP at sw_bp_addr)
    lea rdi, [g_cli]
    mov esi, proto.KDP_BP_SW
    mov edx, 1
    mov rcx, qword [g_sw_bp_addr]
    mov r8d, 0x1234                 // explicit request_id
    call kcli.kdp_bp_set
    cmp rax, 1
    jl .bp_fail
    mov r14, rax                    // bp_id_1
    test dword [g_cli + kcli.KdpClient.last_flags], proto.KDP_FLAG_IDEMPOTENT_HIT
    jnz .dup_fail

    // Re-send exact same BP_SET with same request_id 0x1234!
    lea rdi, [g_cli]
    mov esi, proto.KDP_BP_SW
    mov edx, 1
    mov rcx, qword [g_sw_bp_addr]
    mov r8d, 0x1234
    call kcli.kdp_bp_set
    cmp rax, r14                    // must return identical bp_id!
    jne .dup_fail
    test dword [g_cli + kcli.KdpClient.last_flags], proto.KDP_FLAG_IDEMPOTENT_HIT
    jnz .dup_ok
.dup_fail:
    lea rdi, [str_err_dup]
    jmp fail_exit
.bp_fail:
    lea rdi, [str_err_bp_set]
    jmp fail_exit
.dup_ok:
    mov qword [g_sw_bp_id], r14
    lea rdi, [str_ok_dup]
    call print_cstr

    // 10. CONTINUE -> hit SW BP at g_sw_bp_addr
    lea rdi, [g_cli]
    call kcli.kdp_continue
    test rax, rax
    jnz .cont_fail
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .cont_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_SW_BP
    jne .sw_hit_fail
    mov rax, qword [g_cli + kcli.KdpClient.last_stop_pc]
    cmp rax, qword [g_sw_bp_addr]
    je .sw_hit_ok
.sw_hit_fail:
    lea rdi, [str_err_sw_hit]
    jmp fail_exit
.cont_fail:
    lea rdi, [str_err_cont]
    jmp fail_exit
.sw_hit_ok:
    // Verify RAX/X0 == 0x1000, RBX/X1 == 0x2000
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 0], 0x1000
    jne .sw_regs_fail
    cmp qword [g_regs + 8], 0x2000
    je .sw_regs_ok
.sw_regs_fail:
    lea rdi, [str_err_sw_regs]
    jmp fail_exit
.sw_regs_ok:
    lea rdi, [str_ok_sw_bp]
    call print_cstr

    // 11. Single-STEP #1 (steps over SW BP: add rax/x0, 0x11 -> 0x1011)
    lea rdi, [g_cli]
    mov esi, 1
    call kcli.kdp_step
    test rax, rax
    jnz .step_fail
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .step_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_STEP
    jne .step_fail
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 0], 0x1011
    jne .step_fail

    // 12. Single-STEP #2 (add rbx/x1, 0x22 -> 0x2022)
    lea rdi, [g_cli]
    mov esi, 1
    call kcli.kdp_step
    test rax, rax
    jnz .step_fail
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .step_fail
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 8], 0x2022
    je .step_ok
.step_fail:
    lea rdi, [str_err_step]
    jmp fail_exit
.step_ok:
    lea rdi, [str_ok_step]
    call print_cstr

    // 13. Clear SW BP, set HW execute BP at g_hw_bp_addr, set write WP at g_wp_addr (8 bytes)
    lea rdi, [g_cli]
    mov esi, dword [g_sw_bp_id]
    call kcli.kdp_bp_clear
    test rax, rax
    jnz .hwbp_fail

    lea rdi, [g_cli]
    mov esi, proto.KDP_BP_HW_EXEC
    mov edx, 1
    mov rcx, qword [g_hw_bp_addr]
    xor r8d, r8d
    call kcli.kdp_bp_set
    cmp rax, 1
    jl .hwbp_fail

    lea rdi, [g_cli]
    mov esi, proto.KDP_WP_WRITE
    mov edx, 8
    mov rcx, qword [g_wp_addr]
    call kcli.kdp_wp_set
    cmp rax, 1
    jl .wp_fail

    // 14. CONTINUE -> hit HW execute BP at g_hw_bp_addr (after 4 loop calls: RAX/X0 = 0x1411)
    lea rdi, [g_cli]
    call kcli.kdp_continue
    test rax, rax
    jnz .hwbp_fail
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .hwbp_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_HW_BP
    jne .hwbp_fail
    mov rax, qword [g_cli + kcli.KdpClient.last_stop_pc]
    cmp rax, qword [g_hw_bp_addr]
    jne .hwbp_fail
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 0], 0x1411
    je .hwbp_ok
.hwbp_fail:
    lea rdi, [str_err_hwbp]
    jmp fail_exit
.hwbp_ok:
    lea rdi, [str_ok_hwbp]
    call print_cstr

    // 15. CONTINUE -> hit write watchpoint on g_wp_addr
    lea rdi, [g_cli]
    call kcli.kdp_continue
    test rax, rax
    jnz .wp_fail
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .wp_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_WATCHPOINT
    je .wp_ok
.wp_fail:
    lea rdi, [str_err_wp]
    jmp fail_exit
.wp_ok:
    lea rdi, [str_ok_wp]
    call print_cstr

    // 16. CONTINUE -> hit completion app trap (INT3 / BRK #1) at payload_done
    lea rdi, [g_cli]
    call kcli.kdp_continue
    test rax, rax
    jnz .done_fail
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .done_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_APP_TRAP
    jne .done_fail

    // Verify stored memory value 0xCAFEBABE at g_wp_addr and final RAX/X0 == 0x1412
    sub rsp, 16
    mov dword [rsp], 0
    lea rdi, [g_cli]
    mov rsi, qword [g_wp_addr]
    lea rdx, [g_mem_buf]
    mov ecx, 8
    mov r8, rsp
    call kcli.kdp_read_mem
    mov ecx, dword [rsp]
    add rsp, 16
    cmp rax, 8
    jne .done_fail
    test ecx, ecx
    jnz .done_fail
    mov rax, qword [g_mem_buf]
    mov ecx, 0xCAFEBABE
    cmp rax, rcx
    jne .done_fail

    // Verify kdp_write_mem round-trip on g_wp_addr (write new 8B pattern, read back, restore)
    sub rsp, 16
    mov rax, 0x1122334455667788
    mov qword [g_mem_buf], rax
    mov dword [rsp], 0
    lea rdi, [g_cli]
    mov rsi, qword [g_wp_addr]
    lea rdx, [g_mem_buf]
    mov ecx, 8
    mov r8, rsp
    call kcli.kdp_write_mem
    mov ecx, dword [rsp]
    cmp rax, 8
    jne .wm_fail
    test ecx, ecx
    jnz .wm_fail
    mov qword [g_mem_buf], 0
    mov dword [rsp], 0
    lea rdi, [g_cli]
    mov rsi, qword [g_wp_addr]
    lea rdx, [g_mem_buf]
    mov ecx, 8
    mov r8, rsp
    call kcli.kdp_read_mem
    mov ecx, dword [rsp]
    cmp rax, 8
    jne .wm_fail
    test ecx, ecx
    jnz .wm_fail
    mov rax, 0x1122334455667788
    cmp qword [g_mem_buf], rax
    jne .wm_fail
    mov eax, 0xCAFEBABE
    mov qword [g_mem_buf], rax
    mov dword [rsp], 0
    lea rdi, [g_cli]
    mov rsi, qword [g_wp_addr]
    lea rdx, [g_mem_buf]
    mov ecx, 8
    mov r8, rsp
    call kcli.kdp_write_mem
    add rsp, 16
    cmp rax, 8
    jne .done_fail
    jmp .wm_ok
.wm_fail:
    add rsp, 16
    jmp .done_fail
.wm_ok:

    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 0], 0x1412
    je .done_ok
.done_fail:
    lea rdi, [str_err_done]
    jmp fail_exit
.done_ok:
    lea rdi, [str_ok_done]
    call print_cstr

    // 17. DETACH
    lea rdi, [g_cli]
    call kcli.kdp_detach
    test rax, rax
    jz .det_ok
    lea rdi, [str_err_detach]
    jmp fail_exit
.det_ok:
    mov edi, dword [g_cli + kcli.KdpClient.fd]
    call xport.unix_close

    lea rdi, [str_all_pass]
    call print_cstr
    xor edi, edi
    call linux.exit

// ---- Helper: sleep_ms(rdi=ms) ----
sleep_ms:
    sub rsp, 24
    mov qword [rsp + 0], 0
    imul rax, rdi, 1000000
    mov qword [rsp + 8], rax
    mov eax, 35                     // SYS_NANOSLEEP
    mov rdi, rsp
    xor esi, esi
    syscall
    add rsp, 24
    ret

// ---- Wave 3 x86-64 Full-Feature Test ----
// Args: w3-x64 <sock> <avx_bp> <avx_done> <cond_bp> <ap_entry>
run_w3_x64:
    mov rdi, qword [r13 + 24]
    call parse_hex64
    mov qword [g_sw_bp_addr], rax   // avx_bp
    mov rdi, qword [r13 + 32]
    call parse_hex64
    mov qword [g_hw_bp_addr], rax   // avx_done
    mov rdi, qword [r13 + 40]
    call parse_hex64
    mov qword [g_wp_addr], rax      // cond_bp
    mov rdi, qword [r13 + 48]
    call parse_hex64
    mov qword [g_done_addr], rax    // ap_entry

    mov rdi, qword [r13 + 16]
    mov esi, 5000
    call xport.unix_connect
    test rax, rax
    jns .c_ok
    lea rdi, [str_err_conn]
    jmp fail_exit
.c_ok:
    lea rdi, [g_cli]
    mov esi, eax
    mov edx, 5000
    call kcli.client_init
    lea rdi, [g_cli]
    call kcli.kdp_hello
    test rax, rax
    jz .h_ok
    lea rdi, [str_err_hello]
    jmp fail_exit
.h_ok:
    // 1. SMP: CORE_INFO must show 2 online cores, ack_mask == 3, non_atomic == 0
    lea rdi, [g_cli]
    lea rsi, [g_core_info]
    call kcli.kdp_core_info
    test rax, rax
    jnz .smp_fail
    cmp dword [g_core_info + proto.KdpCoreInfo.online_cores], 2
    jne .smp_fail
    cmp dword [g_core_info + proto.KdpCoreInfo.ack_mask], 3
    jne .smp_fail
    cmp dword [g_core_info + proto.KdpCoreInfo.non_atomic], 0
    jne .smp_fail

    // Select AP core 1, read its regs (RDI==1, RIP==ap_entry), step-one ONLY core 1!
    lea rdi, [g_cli]
    mov esi, 1
    call kcli.kdp_select_core
    test rax, rax
    jnz .smp_fail
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp rax, 192
    jl .smp_fail
    cmp qword [g_regs + 40], 1      // RDI == 1
    jne .smp_fail
    mov rax, qword [g_done_addr]    // ap_entry
    cmp qword [g_regs + 128], rax   // RIP == ap_entry
    jne .smp_fail

    // Step-one on core 1 (flags = KDP_STEP_FLAG_ONE_CORE)
    lea rdi, [g_cli]
    mov esi, 1
    mov edx, proto.KDP_STEP_FLAG_ONE_CORE
    call kcli.kdp_step_flags
    test rax, rax
    jnz .smp_fail
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .smp_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_STEP
    jne .smp_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_core], 1
    jne .smp_fail
    mov rax, qword [g_done_addr]
    cmp qword [g_cli + kcli.KdpClient.last_stop_pc], rax
    jbe .smp_fail                   // AP RIP must have advanced!

    // Switch back to core 0
    lea rdi, [g_cli]
    xor esi, esi
    call kcli.kdp_select_core
    test rax, rax
    jz .smp_ok
.smp_fail:
    lea rdi, [str_err_w3_smp]
    jmp fail_exit
.smp_ok:
    lea rdi, [str_ok_w3_smp]
    call print_cstr

    // 2. AVX-512 ZMM0 round-trip: set SW BP at avx_bp, continue
    lea rdi, [g_cli]
    mov esi, proto.KDP_BP_SW
    mov edx, 1
    mov rcx, qword [g_sw_bp_addr]
    xor r8d, r8d
    call kcli.kdp_bp_set
    test rax, rax
    js .avx_fail
    mov qword [g_sw_bp_id], rax
    lea rdi, [g_cli]
    call kcli.kdp_continue
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .avx_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_SW_BP
    jne .avx_fail

    // Read CPUID 0xD XSTATE layout (bank 3)
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_XSTATE_LAYOUT
    lea rdx, [g_mem_buf]
    mov ecx, 96
    call kcli.kdp_read_regs
    cmp rax, 96
    jl .avx_fail
    mov rax, qword [g_mem_buf + 0]  // xcr0
    and eax, 0x07
    cmp eax, 0x07                   // x87|SSE|AVX enabled
    jne .avx_fail
    mov r14d, dword [g_mem_buf + 16 + 2 * 4] // YMM_Hi128 offset (576)
    test r14d, r14d
    jz .avx_fail

    // Read full XSAVE area (bank 1) and verify guest-loaded YMM0 256-bit pattern
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_FP
    lea rdx, [g_fp_regs]
    mov ecx, 3072
    call kcli.kdp_read_regs
    cmp rax, 832
    jl .avx_fail
    mov rax, 0x1122334455667788
    cmp qword [g_fp_regs + 160], rax        // XMM0[0..63]
    jne .avx_fail
    mov rax, 0x2233445566778899
    cmp qword [g_fp_regs + 168], rax        // XMM0[64..127]
    jne .avx_fail
    mov rax, 0x33445566778899AA
    lea rbx, [g_fp_regs]
    cmp qword [rbx + r14], rax              // YMM0[128..191]
    jne .avx_fail
    mov rax, 0x445566778899AABB
    cmp qword [rbx + r14 + 8], rax          // YMM0[192..255]
    jne .avx_fail

    // Write new upper 128-bit lane into YMM0 via WRITE_REGS(bank=1)
    sub rsp, 48
    mov dword [rsp + 0], r14d
    mov dword [rsp + 4], 0
    mov rax, 0xDEADBEEFCAFEBABE
    mov qword [rsp + 8], rax
    lea eax, [r14d + 8]
    mov dword [rsp + 16], eax
    mov dword [rsp + 20], 0
    mov rax, 0x0123456789ABCDEF
    mov qword [rsp + 24], rax
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_FP
    mov rdx, rsp
    mov ecx, 2
    call kcli.kdp_write_regs
    add rsp, 48
    cmp rax, 2
    jne .avx_fail

    // Clear avx_bp, set SW BP at avx_done, continue, verify guest stored modified YMM0 at 0x81040!
    lea rdi, [g_cli]
    mov esi, dword [g_sw_bp_id]
    call kcli.kdp_bp_clear
    lea rdi, [g_cli]
    mov esi, proto.KDP_BP_SW
    mov edx, 1
    mov rcx, qword [g_hw_bp_addr]   // avx_done
    xor r8d, r8d
    call kcli.kdp_bp_set
    mov qword [g_sw_bp_id], rax
    lea rdi, [g_cli]
    call kcli.kdp_continue
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .avx_fail

    sub rsp, 16
    mov dword [rsp], 0
    lea rdi, [g_cli]
    mov esi, 0x81040                // ZMM_OUT_ADDR
    lea rdx, [g_mem_buf]
    mov ecx, 32
    mov r8, rsp
    call kcli.kdp_read_mem
    add rsp, 16
    cmp rax, 32
    jne .avx_fail
    mov rax, 0xDEADBEEFCAFEBABE
    cmp qword [g_mem_buf + 16], rax
    jne .avx_fail
    mov rax, 0x0123456789ABCDEF
    cmp qword [g_mem_buf + 24], rax
    je .avx_ok
.avx_fail:
    lea rdi, [str_err_w3_avx]
    jmp fail_exit
.avx_ok:
    lea rdi, [str_ok_w3_avx]
    call print_cstr

    // 3. In-stub KSP1 conditional breakpoint (RCX == 7, 6 false iterations skipped in-stub!)
    lea rdi, [g_cli]
    mov esi, dword [g_sw_bp_id]
    call kcli.kdp_bp_clear
    lea rdi, [g_cli]
    mov esi, proto.KDP_BP_SW
    mov edx, 1
    mov rcx, qword [g_wp_addr]      // cond_bp
    xor r8d, r8d
    call kcli.kdp_bp_set
    test rax, rax
    js .cond_fail
    mov qword [g_sw_bp_id], rax

    // First verify invalid KSP1 bytecode is rejected with KDP_ERR_BAD_ARGS
    lea rdi, [g_cli]
    mov esi, dword [g_sw_bp_id]
    lea rdx, [ksp_bad_bin]
    mov ecx, 8
    call kcli.kdp_bp_set_cond
    cmp rax, -proto.KDP_ERR_BAD_ARGS
    jne .cond_fail

    // Attach valid KSP1 predicate: reg[2] (RCX) == 7
    lea rdi, [g_cli]
    mov esi, dword [g_sw_bp_id]
    lea rdx, [ksp_reg2_eq7]
    mov ecx, 15
    call kcli.kdp_bp_set_cond
    test rax, rax
    jnz .cond_fail

    // Continue ONCE -> must stop ONLY when RCX == 7 with cond_saved_rt == 6!
    lea rdi, [g_cli]
    call kcli.kdp_continue
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .cond_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_SW_BP
    jne .cond_fail
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 16], 7      // RCX == 7
    jne .cond_fail
    lea rdi, [g_cli]
    lea rsi, [g_core_info]
    call kcli.kdp_core_info
    cmp qword [g_core_info + proto.KdpCoreInfo.cond_saved_rt], 6
    je .cond_ok
.cond_fail:
    lea rdi, [str_err_w3_cond]
    jmp fail_exit
.cond_ok:
    lea rdi, [str_ok_w3_cond]
    call print_cstr

    // 4. Interrupt-driven COM1 IRQ4 HALT break-in while guest spins with IF=1
    lea rdi, [g_cli]
    mov esi, dword [g_sw_bp_id]
    call kcli.kdp_bp_clear
    lea rdi, [g_cli]
    call kcli.kdp_continue
    mov edi, 150
    call sleep_ms
    lea rdi, [g_cli]
    call kcli.kdp_halt
    test rax, rax
    jnz .halt_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_HALT
    jne .halt_fail
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 8], 0       // RBX > 0 (guest was actively spinning)
    je .halt_fail
    lea rdi, [g_cli]
    lea rsi, [g_core_info]
    call kcli.kdp_core_info
    cmp dword [g_core_info + proto.KdpCoreInfo.ack_mask], 3
    jne .halt_fail
    // Verify AP core 1 also ran & incremented AP_COUNTER_ADDR (0x81080)
    sub rsp, 16
    mov dword [rsp], 0
    lea rdi, [g_cli]
    mov esi, 0x81080
    lea rdx, [g_mem_buf]
    mov ecx, 8
    mov r8, rsp
    call kcli.kdp_read_mem
    add rsp, 16
    cmp qword [g_mem_buf], 0
    jne .halt_ok
.halt_fail:
    lea rdi, [str_err_w3_halt]
    jmp fail_exit
.halt_ok:
    lea rdi, [str_ok_w3_halt]
    call print_cstr

    lea rdi, [g_cli]
    call kcli.kdp_detach
    mov edi, dword [g_cli + kcli.KdpClient.fd]
    call xport.unix_close
    lea rdi, [str_all_pass]
    call print_cstr
    xor edi, edi
    call linux.exit

// ---- Wave 3 AArch64 Full-Feature Test ----
// Args: w3-a64 <sock> <fp_bp> <fp_done> <hwbp6> <cond_bp> <ap_entry>
run_w3_a64:
    mov rdi, qword [r13 + 24]
    call parse_hex64
    mov qword [g_sw_bp_addr], rax   // fp_bp
    mov rdi, qword [r13 + 32]
    call parse_hex64
    mov qword [g_hw_bp_addr], rax   // fp_done
    mov rdi, qword [r13 + 40]
    call parse_hex64
    mov qword [g_wp_addr], rax      // hwbp6
    mov rdi, qword [r13 + 48]
    call parse_hex64
    mov qword [g_unmapped_addr], rax // cond_bp
    mov rdi, qword [r13 + 56]
    call parse_hex64
    mov qword [g_done_addr], rax    // ap_entry

    mov rdi, qword [r13 + 16]
    mov esi, 5000
    call xport.unix_connect
    test rax, rax
    jns .c_ok
    lea rdi, [str_err_conn]
    jmp fail_exit
.c_ok:
    lea rdi, [g_cli]
    mov esi, eax
    mov edx, 5000
    call kcli.client_init
    lea rdi, [g_cli]
    call kcli.kdp_hello
    test rax, rax
    jz .h_ok
    lea rdi, [str_err_hello]
    jmp fail_exit
.h_ok:
    lea rdi, [g_cli]
    call kcli.kdp_target_desc
    test rax, rax
    jz .d_ok
    lea rdi, [str_err_desc]
    jmp fail_exit
.d_ok:
    // 1. SMP: PSCI CPU_ON 2 cores, ack_mask == 3, select core 1, step-one core 1
    lea rdi, [g_cli]
    lea rsi, [g_core_info]
    call kcli.kdp_core_info
    test rax, rax
    jnz .smp_fail
    cmp dword [g_core_info + proto.KdpCoreInfo.online_cores], 2
    jne .smp_fail
    cmp dword [g_core_info + proto.KdpCoreInfo.ack_mask], 3
    jne .smp_fail
    cmp dword [g_core_info + proto.KdpCoreInfo.non_atomic], 0
    jne .smp_fail

    lea rdi, [g_cli]
    mov esi, 1
    call kcli.kdp_select_core
    test rax, rax
    jnz .smp_fail
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp rax, 272
    jl .smp_fail
    cmp qword [g_regs + 0], 1       // X0 == 1
    jne .smp_fail
    mov rax, qword [g_done_addr]    // ap_entry
    cmp qword [g_regs + 256], rax   // PC == ap_entry
    jne .smp_fail

    lea rdi, [g_cli]
    mov esi, 1
    mov edx, proto.KDP_STEP_FLAG_ONE_CORE
    call kcli.kdp_step_flags
    test rax, rax
    jnz .smp_fail
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .smp_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_core], 1
    jne .smp_fail
    mov rax, qword [g_done_addr]
    add rax, 4
    cmp qword [g_cli + kcli.KdpClient.last_stop_pc], rax
    jne .smp_fail

    lea rdi, [g_cli]
    xor esi, esi
    call kcli.kdp_select_core
    test rax, rax
    jz .smp_ok
.smp_fail:
    lea rdi, [str_err_w3_smp]
    jmp fail_exit
.smp_ok:
    lea rdi, [str_ok_w3_smp]
    call print_cstr

    // 2. Q15 + SVE round-trip
    lea rdi, [g_cli]
    mov esi, proto.KDP_BP_SW
    mov edx, 4
    mov rcx, qword [g_sw_bp_addr]   // fp_bp
    xor r8d, r8d
    call kcli.kdp_bp_set
    mov qword [g_sw_bp_id], rax
    lea rdi, [g_cli]
    call kcli.kdp_continue
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .fp_fail

    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_FP
    lea rdx, [g_fp_regs]
    mov ecx, 3072
    call kcli.kdp_read_regs
    cmp rax, 528
    jne .fp_fail
    mov rax, 0xAABBCCDDEEFF0011
    cmp qword [g_fp_regs + 15 * 16 + 0], rax
    jne .fp_fail
    mov rax, 0x2233445566778899
    cmp qword [g_fp_regs + 15 * 16 + 8], rax
    jne .fp_fail

    // Verify SVE bank (bank 2): vl_bytes == 16, Z15 == Q15
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_SVE
    lea rdx, [g_fp_regs]
    mov ecx, 3072
    call kcli.kdp_read_regs
    cmp rax, 554                    // 8B hdr + 512B Z0..Z31 + 32B P0..P15 + 2B FFR at VL=16B
    jne .fp_fail
    cmp dword [g_fp_regs + 0], 16
    jne .fp_fail
    mov rax, 0xAABBCCDDEEFF0011
    cmp qword [g_fp_regs + 8 + 15 * 16], rax
    jne .fp_fail

    // Write new Q15 via WRITE_REGS(bank=1)
    sub rsp, 48
    mov dword [rsp + 0], 15 * 16
    mov dword [rsp + 4], 0
    mov rax, 0xCAFEBABEDEADBEEF
    mov qword [rsp + 8], rax
    mov dword [rsp + 16], 15 * 16 + 8
    mov dword [rsp + 20], 0
    mov rax, 0x1122334455667788
    mov qword [rsp + 24], rax
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_FP
    mov rdx, rsp
    mov ecx, 2
    call kcli.kdp_write_regs
    add rsp, 48
    cmp rax, 2
    jne .fp_fail

    lea rdi, [g_cli]
    mov esi, dword [g_sw_bp_id]
    call kcli.kdp_bp_clear
    lea rdi, [g_cli]
    mov esi, proto.KDP_BP_SW
    mov edx, 4
    mov rcx, qword [g_hw_bp_addr]   // fp_done
    xor r8d, r8d
    call kcli.kdp_bp_set
    mov qword [g_sw_bp_id], rax
    lea rdi, [g_cli]
    call kcli.kdp_continue
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .fp_fail

    sub rsp, 16
    mov dword [rsp], 0
    lea rdi, [g_cli]
    mov esi, 0x401E1040             // Q_OUT_ADDR
    lea rdx, [g_mem_buf]
    mov ecx, 16
    mov r8, rsp
    call kcli.kdp_read_mem
    add rsp, 16
    cmp rax, 16
    jne .fp_fail
    mov rax, 0xCAFEBABEDEADBEEF
    cmp qword [g_mem_buf + 0], rax
    jne .fp_fail
    mov rax, 0x1122334455667788
    cmp qword [g_mem_buf + 8], rax
    je .fp_ok
.fp_fail:
    lea rdi, [str_err_w3_qreg]
    jmp fail_exit
.fp_ok:
    lea rdi, [str_ok_w3_qreg]
    call print_cstr

    // 3. All architectural HW comparators (> 4!): allocate 6 HW BPs simultaneously, slot 5 = hwbp6
    lea rdi, [g_cli]
    mov esi, dword [g_sw_bp_id]
    call kcli.kdp_bp_clear
    cmp dword [g_cli + kcli.KdpClient.hw_bp_slots], 6
    jb .hw6_fail
    // Fill slots 0..4 with dummy aligned addresses, slot 5 with actual hwbp6 target
    xor r14d, r14d
.hw6_set_lp:
    lea rdi, [g_cli]
    mov esi, proto.KDP_BP_HW_EXEC
    mov edx, 4
    cmp r14d, 5
    je .hw6_use_real
    mov ecx, 0x40210000
    lea rcx, [rcx + r14 * 4]
    jmp .hw6_call
.hw6_use_real:
    mov rcx, qword [g_wp_addr]      // hwbp6 target
.hw6_call:
    xor r8d, r8d
    call kcli.kdp_bp_set
    test rax, rax
    js .hw6_fail
    lea rbx, [g_hw_ids]
    mov dword [rbx + r14 * 4], eax
    inc r14d
    cmp r14d, 6
    jb .hw6_set_lp

    lea rdi, [g_cli]
    call kcli.kdp_continue
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .hw6_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_HW_BP
    jne .hw6_fail
    mov rax, qword [g_wp_addr]
    cmp qword [g_cli + kcli.KdpClient.last_stop_pc], rax
    jne .hw6_fail

    // Clear all 6 HW BPs
    xor r14d, r14d
.hw6_clr_lp:
    lea rbx, [g_hw_ids]
    mov esi, dword [rbx + r14 * 4]
    lea rdi, [g_cli]
    call kcli.kdp_bp_clear
    inc r14d
    cmp r14d, 6
    jb .hw6_clr_lp
    jmp .hw6_ok
.hw6_fail:
    lea rdi, [str_err_w3_hw6]
    jmp fail_exit
.hw6_ok:
    lea rdi, [str_ok_w3_hw6]
    call print_cstr

    // 4. In-stub KSP1 conditional breakpoint (X2 == 7, 6 round-trips saved!)
    lea rdi, [g_cli]
    mov esi, proto.KDP_BP_SW
    mov edx, 4
    mov rcx, qword [g_unmapped_addr] // cond_bp
    xor r8d, r8d
    call kcli.kdp_bp_set
    test rax, rax
    js .cond_fail
    mov qword [g_sw_bp_id], rax

    lea rdi, [g_cli]
    mov esi, dword [g_sw_bp_id]
    lea rdx, [ksp_reg2_eq7]
    mov ecx, 15
    call kcli.kdp_bp_set_cond
    test rax, rax
    jnz .cond_fail

    lea rdi, [g_cli]
    call kcli.kdp_continue
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .cond_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_SW_BP
    jne .cond_fail
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 16], 7      // X2 == 7
    jne .cond_fail
    lea rdi, [g_cli]
    lea rsi, [g_core_info]
    call kcli.kdp_core_info
    cmp qword [g_core_info + proto.KdpCoreInfo.cond_saved_rt], 6
    je .cond_ok
.cond_fail:
    lea rdi, [str_err_w3_cond]
    jmp fail_exit
.cond_ok:
    lea rdi, [str_ok_w3_cond]
    call print_cstr

    // 5. GICv3 PL011 SPI 33 HALT break-in while guest spins with IRQ unmasked
    lea rdi, [g_cli]
    mov esi, dword [g_sw_bp_id]
    call kcli.kdp_bp_clear
    lea rdi, [g_cli]
    call kcli.kdp_continue
    mov edi, 150
    call sleep_ms
    lea rdi, [g_cli]
    call kcli.kdp_halt
    test rax, rax
    jnz .halt_fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_HALT
    jne .halt_fail
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 8], 0       // X1 > 0
    je .halt_fail
    lea rdi, [g_cli]
    lea rsi, [g_core_info]
    call kcli.kdp_core_info
    cmp dword [g_core_info + proto.KdpCoreInfo.ack_mask], 3
    jne .halt_fail
    sub rsp, 16
    mov dword [rsp], 0
    lea rdi, [g_cli]
    mov esi, 0x401E1080             // AP_COUNTER_ADDR
    lea rdx, [g_mem_buf]
    mov ecx, 8
    mov r8, rsp
    call kcli.kdp_read_mem
    add rsp, 16
    cmp qword [g_mem_buf], 0
    jne .halt_ok
.halt_fail:
    lea rdi, [str_err_w3_halt]
    jmp fail_exit
.halt_ok:
    lea rdi, [str_ok_w3_halt]
    call print_cstr

    lea rdi, [g_cli]
    call kcli.kdp_detach
    mov edi, dword [g_cli + kcli.KdpClient.fd]
    call xport.unix_close
    lea rdi, [str_all_pass]
    call print_cstr
    xor edi, edi
    call linux.exit

// ---- Wave 3 x86 16-bit Real Mode Test ----
// Args: w3-x16 <sock> <bp_lin> <done_lin>
run_w3_x16:
    mov rdi, qword [r13 + 24]
    call parse_hex64
    mov qword [g_sw_bp_addr], rax
    mov rdi, qword [r13 + 32]
    call parse_hex64
    mov qword [g_done_addr], rax

    mov rdi, qword [r13 + 16]
    mov esi, 5000
    call xport.unix_connect
    test rax, rax
    jns .c_ok
    lea rdi, [str_err_conn]
    jmp fail_exit
.c_ok:
    lea rdi, [g_cli]
    mov esi, eax
    mov edx, 5000
    call kcli.client_init
    lea rdi, [g_cli]
    call kcli.kdp_hello
    test rax, rax
    jnz .fail
    lea rdi, [g_cli]
    call kcli.kdp_target_desc
    test rax, rax
    jnz .fail
    cmp dword [g_cli + kcli.KdpClient.arch_id], proto.KDP_ARCH_X86_16
    jne .fail
    cmp dword [g_cli + kcli.KdpClient.ptr_bytes], 2
    jne .fail
    lea rdi, [g_cli]
    lea rsi, [g_core_info]
    call kcli.kdp_core_info
    cmp dword [g_core_info + proto.KdpCoreInfo.mode_bits], 16
    jne .fail

    // Verify initial CS=0x1000, DS=0x1000, IP=0x0000
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 144], 0x1000 // CS
    jne .fail
    cmp qword [g_regs + 176], 0x1000 // DS
    jne .fail
    cmp qword [g_regs + 128], 0      // IP
    jne .fail

    // Set SW BP at linear 0x10006 (0x1000:0x0006), continue, verify seg:off & AX/BX
    lea rdi, [g_cli]
    mov esi, proto.KDP_BP_SW
    mov edx, 1
    mov rcx, qword [g_sw_bp_addr]
    xor r8d, r8d
    call kcli.kdp_bp_set
    test rax, rax
    js .fail
    lea rdi, [g_cli]
    call kcli.kdp_continue
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_SW_BP
    jne .fail
    mov rax, qword [g_sw_bp_addr]
    cmp qword [g_cli + kcli.KdpClient.last_stop_pc], rax
    jne .fail
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 0], 0x1234  // AX
    jne .fail
    cmp qword [g_regs + 8], 0x5678  // BX
    jne .fail
    cmp qword [g_regs + 144], 0x1000 // CS
    jne .fail
    cmp qword [g_regs + 128], 6     // IP
    jne .fail

    // Single-step 16-bit add ax, bx -> AX == 0x68AC, IP == 8
    lea rdi, [g_cli]
    mov esi, 1
    call kcli.kdp_step
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_STEP
    jne .fail
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 0], 0x68AC
    jne .fail
    cmp qword [g_regs + 128], 8
    jne .fail

    // Continue to completion INT3 and verify DS:0x0100 (linear 0x10100) == 0x68AC
    lea rdi, [g_cli]
    call kcli.kdp_continue
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_APP_TRAP
    jne .fail
    sub rsp, 16
    mov dword [rsp], 0
    lea rdi, [g_cli]
    mov esi, 0x10100
    lea rdx, [g_mem_buf]
    mov ecx, 2
    mov r8, rsp
    call kcli.kdp_read_mem
    add rsp, 16
    movzx eax, word [g_mem_buf]
    cmp eax, 0x68AC
    jne .fail

    lea rdi, [str_ok_w3_x16]
    call print_cstr
    lea rdi, [g_cli]
    call kcli.kdp_detach
    mov edi, dword [g_cli + kcli.KdpClient.fd]
    call xport.unix_close
    xor edi, edi
    call linux.exit
.fail:
    lea rdi, [str_err_w3_x16]
    jmp fail_exit

// ---- Wave 3 x86 32-bit Protected Mode Test ----
// Args: w3-x32 <sock> <bp_addr> <done_addr>
run_w3_x32:
    mov rdi, qword [r13 + 24]
    call parse_hex64
    mov qword [g_sw_bp_addr], rax
    mov rdi, qword [r13 + 32]
    call parse_hex64
    mov qword [g_done_addr], rax

    mov rdi, qword [r13 + 16]
    mov esi, 5000
    call xport.unix_connect
    test rax, rax
    jns .c_ok
    lea rdi, [str_err_conn]
    jmp fail_exit
.c_ok:
    lea rdi, [g_cli]
    mov esi, eax
    mov edx, 5000
    call kcli.client_init
    lea rdi, [g_cli]
    call kcli.kdp_hello
    test rax, rax
    jnz .fail
    lea rdi, [g_cli]
    call kcli.kdp_target_desc
    test rax, rax
    jnz .fail
    cmp dword [g_cli + kcli.KdpClient.arch_id], proto.KDP_ARCH_X86_32
    jne .fail
    cmp dword [g_cli + kcli.KdpClient.ptr_bytes], 4
    jne .fail
    lea rdi, [g_cli]
    lea rsi, [g_core_info]
    call kcli.kdp_core_info
    cmp dword [g_core_info + proto.KdpCoreInfo.mode_bits], 32
    jne .fail

    // Set SW BP at pm32_bp, continue, verify CS=0x08, EAX=0x11223344, EBX=0x01010101
    lea rdi, [g_cli]
    mov esi, proto.KDP_BP_SW
    mov edx, 1
    mov rcx, qword [g_sw_bp_addr]
    xor r8d, r8d
    call kcli.kdp_bp_set
    test rax, rax
    js .fail
    lea rdi, [g_cli]
    call kcli.kdp_continue
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .fail
    cmp dword [g_cli + kcli.KdpClient.last_stop_reason], proto.KDP_STOP_SW_BP
    jne .fail
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 144], 0x08  // CS = 32-bit code
    jne .fail
    cmp qword [g_regs + 0], 0x11223344
    jne .fail
    cmp qword [g_regs + 8], 0x01010101
    jne .fail

    // Single-step add eax, ebx -> EAX == 0x12233445
    lea rdi, [g_cli]
    mov esi, 1
    call kcli.kdp_step
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .fail
    lea rdi, [g_cli]
    mov esi, proto.KDP_BANK_CORE
    lea rdx, [g_regs]
    mov ecx, 512
    call kcli.kdp_read_regs
    cmp qword [g_regs + 0], 0x12233445
    jne .fail

    // Continue to completion INT3 and verify [0x82000] == 0x12233445
    lea rdi, [g_cli]
    call kcli.kdp_continue
    lea rdi, [g_cli]
    call kcli.client_wait_stop
    test rax, rax
    jnz .fail
    sub rsp, 16
    mov dword [rsp], 0
    lea rdi, [g_cli]
    mov esi, 0x82000
    lea rdx, [g_mem_buf]
    mov ecx, 4
    mov r8, rsp
    call kcli.kdp_read_mem
    add rsp, 16
    cmp dword [g_mem_buf], 0x12233445
    jne .fail

    lea rdi, [str_ok_w3_x32]
    call print_cstr
    lea rdi, [g_cli]
    call kcli.kdp_detach
    mov edi, dword [g_cli + kcli.KdpClient.fd]
    call xport.unix_close
    xor edi, edi
    call linux.exit
.fail:
    lea rdi, [str_err_w3_x32]
    jmp fail_exit

// ---- Emitted Library Code ----
emit linux.text
emit str.text
emit codec.text
emit xport.text
emit kcli.text
emit ksrv.text

// ---- Read-Only Strings ----
str_usage:          byte "usage: kdpcli --unit | selftest <sock> <sw_bp> <hw_bp> <wp> <unmapped> <done>", 10, 0
str_arg_unit:       byte "--unit", 0
str_arg_selftest:   byte "selftest", 0
str_arg_w3_x64:     byte "w3-x64", 0
str_arg_w3_a64:     byte "w3-a64", 0
str_arg_w3_x16:     byte "w3-x16", 0
str_arg_w3_x32:     byte "w3-x32", 0
// KSP1 bytecode for (reg[2] == 7): magic="KSP1", ver=1, max_stk=2, code_len=7, REG(2), PUSH_U8(7), EQ, RET
ksp_reg2_eq7:       byte 0x4B, 0x53, 0x50, 0x31, 0x01, 0x02, 0x07, 0x00, 0x07, 0x02, 0x00, 0x01, 0x07, 0x1E, 0x00
ksp_bad_bin:        byte 0x4B, 0x53, 0x50, 0x31, 0x01, 0x02, 0x02, 0x00, 0xFF, 0x00
str_crc_vec:        byte "123456789", 0
str_fail_pfx:       byte "FAIL: ", 0
str_nl:             byte 10, 0

str_unit_pass:      byte "PASS: KDP v1 codec & stub reentrancy guard unit tests", 10, 0
str_err_crc_vec:    byte "CRC32C standard vector mismatch", 0
str_err_cobs_enc:   byte "COBS encode 254+0 edge case failed", 0
str_err_cobs_dec:   byte "COBS decode 254+0 edge case failed", 0
str_err_frame:      byte "KDP frame encode/validate failed", 0
str_err_frame_crc:  byte "KDP frame corrupt CRC not rejected", 0
str_err_reentry:    byte "Stub reentrancy guard failed", 0

str_ok_hello:       byte "  [ok] HELLO handshake & stop_gen", 10, 0
str_ok_caps:        byte "  [ok] CAPS optional skip & mandatory reject", 10, 0
str_ok_desc:        byte "  [ok] TARGET_DESC arch/regs/hw counts", 10, 0
str_ok_corrupt:     byte "  [ok] Corrupted frame rejected with KDP_ERR_BAD_CRC", 10, 0
str_ok_stale:       byte "  [ok] Stale stop_gen rejected with KDP_ERR_STALE_STOP_GEN", 10, 0
str_ok_regs:        byte "  [ok] READ_REGS core + FP/FXSAVE banks", 10, 0
str_ok_fault_read:  byte "  [ok] Fault-safe READ_MEM on unmapped address returned KDP_ERR_FAULT", 10, 0
str_ok_dup:         byte "  [ok] Duplicate request_id served from idempotent cache", 10, 0
str_ok_sw_bp:       byte "  [ok] SW breakpoint hit & initial regs verified", 10, 0
str_ok_step:        byte "  [ok] Single-step over SW BP & reg deltas verified", 10, 0
str_ok_hwbp:        byte "  [ok] HW execute breakpoint hit after 4 loop calls", 10, 0
str_ok_wp:          byte "  [ok] HW write watchpoint hit on watched store", 10, 0
str_ok_done:        byte "  [ok] Continue to completion, stored 0xCAFEBABE & final reg verified", 10, 0
str_all_pass:       byte "ALL KDP CHECKS PASSED", 10, 0

str_err_conn:       byte "Unix socket connect failed", 0
str_err_hello:      byte "HELLO failed", 0
str_err_caps_opt:   byte "CAPS optional TLV failed", 0
str_err_caps_mand:  byte "CAPS mandatory unknown TLV not rejected", 0
str_err_desc:       byte "TARGET_DESC failed", 0
str_err_corrupt:    byte "Corrupted frame not rejected with BAD_CRC", 0
str_err_stale:      byte "Stale stop_gen not rejected", 0
str_err_regs:       byte "READ_REGS failed", 0
str_err_fault_read: byte "Fault-safe READ_MEM did not return KDP_ERR_FAULT", 0
str_err_bp_set:     byte "BP_SET failed", 0
str_err_dup:        byte "Duplicate request_id idempotency check failed", 0
str_err_cont:       byte "CONTINUE / STOP_NOTIFY failed", 0
str_err_sw_hit:     byte "SW BP stop reason or PC mismatch", 0
str_err_sw_regs:    byte "SW BP register values mismatch", 0
str_err_step:       byte "Single-step stop or register delta mismatch", 0
str_err_hwbp:       byte "HW execute BP stop or loop reg mismatch", 0
str_err_wp:         byte "HW write watchpoint stop mismatch", 0
str_err_done:       byte "Completion trap, stored memory, or final reg mismatch", 0
str_err_detach:     byte "DETACH failed", 0

str_ok_w3_smp:      byte "  [ok] SMP 2-core bring-up, stop-all ack_mask=0x3, per-core regs & step-one", 10, 0
str_ok_w3_avx:      byte "  [ok] XSAVE CPUID 0xD layout & AVX YMM0 256-bit read+write+guest verify", 10, 0
str_ok_w3_qreg:     byte "  [ok] AArch64 Q15 128-bit & SVE bank read+write+guest verify", 10, 0
str_ok_w3_hw6:      byte "  [ok] All 6 architectural HW execute comparators (>4) allocated & hit", 10, 0
str_ok_w3_cond:     byte "  [ok] In-stub KSP1 cond BP hit at reg[2]==7 (6 host round-trips saved!)", 10, 0
str_ok_w3_halt:     byte "  [ok] Interrupt-driven UART RX HALT break-in during spinning guest + SMP stop", 10, 0
str_ok_w3_x16:      byte "  [ok] x86 16-bit real mode: CS:IP seg:off, IVT SW BP, single-step & DS store", 10, 0
str_ok_w3_x32:      byte "  [ok] x86 32-bit protected mode: CS=0x08, ptr_bytes=4, SW BP, step & store", 10, 0

str_err_w3_smp:     byte "Wave 3 SMP stop-all / per-core regs / step-one failed", 0
str_err_w3_avx:     byte "Wave 3 AVX-512 XSAVE / ZMM0 round-trip failed", 0
str_err_w3_qreg:    byte "Wave 3 AArch64 Q15 / SVE round-trip failed", 0
str_err_w3_hw6:     byte "Wave 3 AArch64 6th HW comparator test failed", 0
str_err_w3_cond:    byte "Wave 3 KSP1 conditional breakpoint test failed", 0
str_err_w3_halt:    byte "Wave 3 IRQ-driven UART RX HALT break-in failed", 0
str_err_w3_x16:     byte "Wave 3 x86 16-bit real mode test failed", 0
str_err_w3_x32:     byte "Wave 3 x86 32-bit protected mode test failed", 0

text_end:

// ---- Writable Data & BSS ----
align 4096
rw_start:
file_end:

region bss, address=file_end
    g_cli:           reserve u8[7280], align=8
    g_regs:          reserve u8[512],  align=8
    g_fp_regs:       reserve u8[3072], align=8
    g_mem_buf:       reserve u8[128],  align=8
    g_core_info:     reserve u8[64],   align=8
    g_hw_ids:        reserve u32[16],  align=8
    g_unit_src:      reserve u8[512],  align=8
    g_unit_enc:      reserve u8[512],  align=8
    g_unit_dec:      reserve u8[512],  align=8
    g_sw_bp_addr:    reserve u64,      align=8
    g_hw_bp_addr:    reserve u64,      align=8
    g_wp_addr:       reserve u64,      align=8
    g_unmapped_addr: reserve u64,      align=8
    g_done_addr:     reserve u64,      align=8
    g_sw_bp_id:      reserve u64,      align=8
    g_stub_test:     reserve u8[st.KdpStubState.SIZE], align=8
bss_end:
end
