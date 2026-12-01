// tools/kdb/target/kdp/kdpcli.asm — Freestanding x86-64 KDP v1 test CLI (no libc, W^X ELF64)
// Usage:
//   kdpcli --unit
//   kdpcli selftest <unix_sock> <sw_bp_hex> <hw_bp_hex> <wp_hex> <unmapped_hex> <done_hex>
//
// Dependencies: std/abi/elf64.asm, std/abi/linux.asm, std/os/linux.asm, std/str.asm,
//               tools/kdb/target/kdp/{proto,codec,transport_unix,client}.asm

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/str.asm" as str

import "proto.asm" as proto
import "codec.asm" as codec
import "transport_unix.asm" as xport
import "client.asm" as kcli
import "../../stub/common/kdp_state.asm" as st
import "../../stub/common/kdp_server.asm" as ksrv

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

    // Check "selftest <sock> <sw_bp> <hw_bp> <wp> <unmapped> <done>" (argc == 8)
    cmp r12, 8
    jb .usage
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
    mov rdx, 0x1234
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
    mov edx, proto.KDP_STREAM_CONTROL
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
    mov edx, proto.KDP_STREAM_CONTROL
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
    call xport.unix_send_cobs_frame
    // Read error reply directly
    mov edi, dword [g_cli + kcli.KdpClient.fd]
    lea rsi, [g_unit_dec]
    mov edx, 512
    mov ecx, 5000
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
    mov edx, proto.KDP_STREAM_CONTROL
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
    mov r8, 0x1234                  // explicit request_id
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
    mov r8, 0x1234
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
    mov rcx, 0xCAFEBABE
    cmp rax, rcx
    jne .done_fail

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

text_end:

// ---- Writable Data & BSS ----
align 4096
rw_start:
file_end:

region bss, address=file_end
    g_cli:           reserve u8[7280], align=8
    g_regs:          reserve u8[512],  align=8
    g_fp_regs:       reserve u8[3072], align=8
    g_mem_buf:       reserve u8[64],   align=8
    g_unit_src:      reserve u8[512],  align=8
    g_unit_enc:      reserve u8[512],  align=8
    g_unit_dec:      reserve u8[512],  align=8
    g_sw_bp_addr:    reserve u64,      align=8
    g_hw_bp_addr:    reserve u64,      align=8
    g_wp_addr:       reserve u64,      align=8
    g_unmapped_addr: reserve u64,      align=8
    g_done_addr:     reserve u64,      align=8
    g_sw_bp_id:      reserve u64,      align=8
    g_stub_test:     reserve u8[14224], align=8
bss_end:
end
