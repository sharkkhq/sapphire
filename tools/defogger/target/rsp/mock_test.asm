// tools/defogger/target/rsp/mock_test.asm — Pure-assembly mock-peer replay & RSP protocol stress tests
// Pure Kyogre assembly, W^X ELF64 executable, zero libc, zero QEMU dependency.
// Usage: mock_test <path/to/qemu_a64_golden.rsp>

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/str.asm" as str

import "defogger/target/rsp/types.asm" as t
import "defogger/target/rsp/proto.asm" as proto
import "defogger/target/rsp/xml.asm" as xml
import "defogger/target/rsp/client.asm" as rcli

// ---- Mock Transport State ----
struct MockPeer
    in_buf:    u64              // +0  peer->client bytes
    in_len:    u64              // +8
    in_pos:    u64              // +16
    out_buf:   u64              // +24 client->peer capture buffer
    out_cap:   u64              // +32
    out_len:   u64              // +40
    max_chunk: u64              // +48 max bytes returned per read_fn (1 = split every byte!)
end
assert MockPeer.SIZE == 56

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

// ---- Local Contracts ----
contract mock_read
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, flags
    stack_max 32
    stack_net 0
end
contract mock_write
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, flags
    stack_max 32
    stack_net 0
end
contract mock_close
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end
contract console_cb
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8, flags
    stack_max 32
    stack_net 0
end
contract print_cstr
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end
contract fail_msg
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 48
    noreturn
end
contract setup_mock
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8, flags
    stack_max 96
    stack_net 0
end
contract run_golden_replay
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1600
    stack_net 0
end
contract mock_xi_read
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, flags
    stack_max 32
    stack_net 0
end

// ---- Entry Point ----
_start:
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv
    and rsp, -16

    // Setup vtable
    lea rax, [mock_read]
    mov qword [g_vt + t.RspTransport.read_fn], rax
    lea rax, [mock_write]
    mov qword [g_vt + t.RspTransport.write_fn], rax
    lea rax, [mock_close]
    mov qword [g_vt + t.RspTransport.close_fn], rax

    // =========================================================================
    // TEST 1 & 2: Golden QEMU transcript replay (normal chunks + 1-byte split!)
    // =========================================================================
    cmp r12, 2
    jb .skip_golden
    mov rsi, qword [r13 + 8]        // transcript file path
    mov edi, sys.AT_FDCWD
    mov edx, sys.O_RDONLY | sys.O_CLOEXEC
    xor ecx, ecx
    call linux.openat
    cmp rax, 0
    jl .fail_open
    mov r14, rax                    // fd
    // Read file into g_file_buf
    xor r15d, r15d                  // total_read
.rf_lp:
    mov edi, r14d
    lea rsi, [g_file_buf]
    add rsi, r15
    mov edx, 262144
    sub rdx, r15
    call linux.read
    cmp rax, 0
    jle .rf_done
    add r15, rax
    cmp r15, 262144
    jb .rf_lp
.rf_done:
    mov edi, r14d
    call linux.close

    // Parse all "< <hex>\n" lines into g_peer_in
    xor ebx, ebx                    // file pos
    xor r14d, r14d                  // peer_in_len
.parse_tr:
    cmp rbx, r15
    jae .tr_parsed
    // Find end of line
    mov r8, rbx
.eol:
    cmp rbx, r15
    jae .got_eol
    lea rcx, [g_file_buf]
    cmp byte [rcx + rbx], 10
    je .got_eol
    inc rbx
    jmp .eol
.got_eol:
    mov r9, rbx
    sub r9, r8                      // line_len
    cmp rbx, r15
    jae .no_nl_inc
    inc rbx
.no_nl_inc:
    cmp r9, 4
    jb .parse_tr
    lea rcx, [g_file_buf]
    cmp byte [rcx + r8], '<'
    jne .parse_tr
    cmp byte [rcx + r8 + 1], ' '
    jne .parse_tr
    // Decode hex [r8+2 .. r8+r9) into g_peer_in + r14
    lea rdi, [g_peer_in]
    add rdi, r14
    lea rsi, [rcx + r8 + 2]
    lea rdx, [r9 - 2]
    call proto.hex_decode
    cmp rax, 0
    jl .fail_tr_parse
    add r14, rax
    jmp .parse_tr

.tr_parsed:
    // Pass 1: normal read chunks (4096 bytes)
    lea rdi, [g_peer_in]
    mov rsi, r14
    mov edx, 4096
    call run_golden_replay
    lea rdi, [s_pass_golden1]
    call print_cstr

    // Pass 2: split EVERY frame at EVERY single byte boundary (max_chunk = 1)!
    lea rdi, [g_peer_in]
    mov rsi, r14
    mov edx, 1
    call run_golden_replay
    lea rdi, [s_pass_golden2]
    call print_cstr

.skip_golden:

    // =========================================================================
    // TEST 3: Corrupted checksum -> NAK ('-') -> retransmit (peer->client)
    // =========================================================================
    lea rdi, [s_in_bad_csum]
    mov esi, S_IN_BAD_CSUM_LEN
    mov edx, 1                      // 1-byte split too!
    call setup_mock
    lea rdi, [g_ctx]
    lea rsi, [g_tmp_buf]
    mov edx, 256
    call proto.recv_packet
    cmp rax, 2
    jne .fail_t3
    cmp byte [g_tmp_buf], 'O'
    jne .fail_t3
    cmp byte [g_tmp_buf + 1], 'K'
    jne .fail_t3
    // Verify client sent '-' then '+'
    cmp qword [g_peer + MockPeer.out_len], 2
    jne .fail_t3
    cmp byte [g_peer_out], '-'
    jne .fail_t3
    cmp byte [g_peer_out + 1], '+'
    jne .fail_t3
    lea rdi, [s_pass_t3]
    call print_cstr

    // =========================================================================
    // TEST 4: Client->peer NAK retransmit recovery (2 NAKs then ACK + OK)
    // =========================================================================
    lea rdi, [s_in_nak_retry]
    mov esi, S_IN_NAK_RETRY_LEN
    mov edx, 1
    call setup_mock
    lea rdi, [g_ctx]
    call rcli.rsp_detach
    test rax, rax
    jnz .fail_t4
    // Client sent "$D#44" (5 bytes) 3 times + "+" (1 byte) = 16 bytes
    cmp qword [g_peer + MockPeer.out_len], 16
    jne .fail_t4
    lea rdi, [s_pass_t4]
    call print_cstr

    // =========================================================================
    // TEST 5: No-Ack mode (QStartNoAckMode) & checksum error without NAK
    // =========================================================================
    lea rdi, [s_in_noack_bad]
    mov esi, S_IN_NOACK_BAD_LEN
    mov edx, 1
    call setup_mock
    mov dword [g_ctx + t.RspCtx.no_ack], 1
    lea rdi, [g_ctx]
    lea rsi, [g_tmp_buf]
    mov edx, 256
    call proto.recv_packet
    cmp rax, t.RSP_ERR_CHECKSUM
    jne .fail_t5
    // Must NOT have sent '-' in no-ack mode
    cmp qword [g_peer + MockPeer.out_len], 0
    jne .fail_t5
    lea rdi, [s_pass_t5]
    call print_cstr

    // =========================================================================
    // TEST 6: RLE decode + escaped literal * } $ # + overflow protection
    // =========================================================================
    // Frame payload: "0* 42" -> "000042" (csum: '0'+'*'+' '+'4'+'2' = 0x30+0x2a+0x20+0x34+0x32 = 0xe0)
    lea rdi, [s_in_rle]
    mov esi, S_IN_RLE_LEN
    mov edx, 1
    call setup_mock
    mov dword [g_ctx + t.RspCtx.no_ack], 1
    lea rdi, [g_ctx]
    lea rsi, [g_tmp_buf]
    mov edx, 256
    call proto.recv_packet
    cmp rax, 6
    jne .fail_t6
    lea rdi, [g_tmp_buf]
    lea rsi, [s_exp_rle]
    mov edx, 6
    call mem.eq
    test rax, rax
    jz .fail_t6
    // RLE overflow check (out_cap = 3 < 6)
    lea rdi, [s_in_rle]
    mov esi, S_IN_RLE_LEN
    mov edx, 1
    call setup_mock
    mov dword [g_ctx + t.RspCtx.no_ack], 1
    lea rdi, [g_ctx]
    lea rsi, [g_tmp_buf]
    mov edx, 3
    call proto.recv_packet
    cmp rax, t.RSP_ERR_OVERFLOW
    jne .fail_t6
    // Escaped literals: "}\x04}\x03}]}\x0a" -> "$#}*"
    // csum = 4*0x7d + 0x04 + 0x03 + 0x5d + 0x0a = 0x1f4 + 0x6e = 0x262 -> 0x62
    lea rdi, [s_in_esc]
    mov esi, S_IN_ESC_LEN
    mov edx, 1
    call setup_mock
    mov dword [g_ctx + t.RspCtx.no_ack], 1
    lea rdi, [g_ctx]
    lea rsi, [g_tmp_buf]
    mov edx, 256
    call proto.recv_packet
    cmp rax, 4
    jne .fail_t6
    cmp byte [g_tmp_buf + 0], '$'
    jne .fail_t6
    cmp byte [g_tmp_buf + 1], '#'
    jne .fail_t6
    cmp byte [g_tmp_buf + 2], '}'
    jne .fail_t6
    cmp byte [g_tmp_buf + 3], '*'
    jne .fail_t6
    lea rdi, [s_pass_t6]
    call print_cstr

    // =========================================================================
    // TEST 7: Binary X escaping + unsupported empty reply ($#00)
    // =========================================================================
    lea rdi, [s_in_unsup]
    mov esi, S_IN_UNSUP_LEN
    mov edx, 1
    call setup_mock
    lea rdi, [g_ctx]
    mov esi, 0x1000
    lea rdx, [s_bin_special]
    mov ecx, 4
    call rcli.rsp_write_mem_bin
    cmp rax, t.RSP_ERR_UNSUPPORTED
    jne .fail_t7
    lea rdi, [s_pass_t7]
    call print_cstr

    // =========================================================================
    // TEST 8: 'O' console packet + T stop reply with swbreak, multiprocess tid, inline reg
    // =========================================================================
    lea rdi, [s_in_console_stop]
    mov esi, S_IN_CONSOLE_STOP_LEN
    mov edx, 1
    call setup_mock
    mov dword [g_ctx + t.RspCtx.no_ack], 1
    mov qword [g_console_len], 0
    lea rdi, [g_ctx]
    lea rsi, [console_cb]
    xor edx, edx
    call rcli.rsp_set_console_cb
    lea rdi, [g_ctx]
    lea rsi, [g_stop]
    call rcli.rsp_recv_stop
    test rax, rax
    jnz .fail_t8
    // Console should be "Hi!" (3 bytes)
    cmp qword [g_console_len], 3
    jne .fail_t8
    cmp byte [g_console_buf + 0], 'H'
    jne .fail_t8
    cmp byte [g_console_buf + 1], 'i'
    jne .fail_t8
    cmp byte [g_console_buf + 2], '!'
    jne .fail_t8
    // Stop reply checks
    cmp dword [g_stop + t.RspStopReply.kind], t.RSP_STOP_SWBREAK
    jne .fail_t8
    cmp dword [g_stop + t.RspStopReply.signal], 5
    jne .fail_t8
    cmp dword [g_stop + t.RspStopReply.pid], 1
    jne .fail_t8
    cmp dword [g_stop + t.RspStopReply.tid], 2
    jne .fail_t8
    cmp dword [g_stop + t.RspStopReply.inline_cnt], 2
    jne .fail_t8
    // First inline reg (0x10) available; second (0x11) unavailable ('xx')!
    cmp dword [g_stop + t.RspStopReply.inline_regs + t.RspInlineReg.avail], 1
    jne .fail_t8
    cmp dword [g_stop + t.RspStopReply.inline_regs + t.RspInlineReg.SIZE + t.RspInlineReg.avail], 0
    jne .fail_t8
    lea rdi, [s_pass_t8]
    call print_cstr

    // =========================================================================
    // TEST 9: Unavailable registers ('xx') in p and g — Unknown stays unknown!
    // =========================================================================
    lea rdi, [s_in_unavail_p]
    mov esi, S_IN_UNAVAIL_P_LEN
    mov edx, 1
    call setup_mock
    mov dword [g_ctx + t.RspCtx.no_ack], 1
    lea rdi, [g_ctx]
    mov esi, 0x10
    lea rdx, [g_tmp_buf]
    mov ecx, 16
    call rcli.rsp_read_reg
    cmp rax, t.RSP_ERR_UNAVAIL
    jne .fail_t9

    lea rdi, [s_in_unavail_g]
    mov esi, S_IN_UNAVAIL_G_LEN
    mov edx, 1
    call setup_mock
    mov dword [g_ctx + t.RspCtx.no_ack], 1
    lea rdi, [g_avail_bits]
    mov esi, 64
    call mem.zero
    lea rdi, [g_ctx]
    lea rsi, [g_tmp_buf]
    mov edx, 64
    lea rcx, [g_avail_bits]
    call rcli.rsp_read_all_regs
    cmp rax, 12
    jne .fail_t9
    cmp rdx, 4                      // 4 unavailable bytes (offsets 4..7)
    jne .fail_t9
    // avail_bits byte 0 should be 0x0F (bits 0..3 set, 4..7 clear); byte 1 should be 0x0F (bits 8..11 set)
    cmp byte [g_avail_bits + 0], 0x0F
    jne .fail_t9
    cmp byte [g_avail_bits + 1], 0x0F
    jne .fail_t9
    lea rdi, [s_pass_t9]
    call print_cstr

    // =========================================================================
    // TEST 10: qRcmd monitor output + Ctrl-C 0x03 interrupt
    // =========================================================================
    lea rdi, [s_in_rcmd]
    mov esi, S_IN_RCMD_LEN
    mov edx, 1
    call setup_mock
    mov dword [g_ctx + t.RspCtx.no_ack], 1
    lea rdi, [g_ctx]
    lea rsi, [s_rcmd_arg]
    mov edx, 4
    lea rcx, [g_tmp_buf]
    mov r8d, 256
    call rcli.rsp_rcmd
    cmp rax, 4
    jne .fail_t10
    cmp byte [g_tmp_buf + 0], 'o'
    jne .fail_t10
    cmp byte [g_tmp_buf + 3], '!'
    jne .fail_t10

    lea rdi, [s_in_intr]
    mov esi, S_IN_INTR_LEN
    mov edx, 1
    call setup_mock
    mov dword [g_ctx + t.RspCtx.no_ack], 1
    lea rdi, [g_ctx]
    lea rsi, [g_stop]
    call rcli.rsp_interrupt
    test rax, rax
    jnz .fail_t10
    cmp byte [g_peer_out], 0x03
    jne .fail_t10
    cmp dword [g_stop + t.RspStopReply.signal], 2
    jne .fail_t10
    lea rdi, [s_pass_t10]
    call print_cstr

    // =========================================================================
    // TEST 11: Bounded target.xml parser (x86-64 + unknown feat + entity/depth rejection)
    // =========================================================================
    lea rdi, [g_regtab]
    lea rsi, [g_regs]
    mov edx, 512
    lea rcx, [g_str_pool]
    mov r8d, 65536
    call xml.regtab_init
    lea rdi, [g_regtab]
    lea rsi, [s_xml_x64]
    mov edx, S_XML_X64_LEN
    xor ecx, ecx
    xor r8d, r8d
    xor r9d, r9d
    call xml.parse_doc
    test rax, rax
    jnz .fail_t11
    cmp dword [g_regtab + t.RspRegTable.arch_id], t.RSP_ARCH_X86_64
    jne .fail_t11
    cmp dword [g_regtab + t.RspRegTable.regs_count], 5
    jne .fail_t11
    // Verify explicit regnum="58" for fs_base
    lea rdi, [g_regtab]
    lea rsi, [s_reg_fsbase]
    mov edx, 7
    call xml.regtab_find_by_name
    test rax, rax
    jz .fail_t11
    cmp dword [rax + t.RspRegDesc.regnum], 58
    jne .fail_t11

    // Reject <!ENTITY ...>
    lea rdi, [g_regtab]
    lea rsi, [g_regs]
    mov edx, 512
    lea rcx, [g_str_pool]
    mov r8d, 65536
    call xml.regtab_init
    lea rdi, [g_regtab]
    lea rsi, [s_xml_entity]
    mov edx, S_XML_ENTITY_LEN
    xor ecx, ecx
    xor r8d, r8d
    xor r9d, r9d
    call xml.parse_doc
    cmp rax, t.RSP_ERR_XML_ENTITY
    jne .fail_t11

    // Reject excessive xi:include depth (>4)
    lea rax, [mock_xi_read]
    mov qword [g_vt + t.RspTransport.read_fn], rax
    lea rdi, [g_peer]
    mov esi, MockPeer.SIZE
    call mem.zero
    mov qword [g_peer + MockPeer.out_buf], 0
    lea rdi, [g_ctx]
    lea rsi, [g_vt]
    lea rdx, [g_peer]
    call rcli.rsp_init
    lea rdi, [g_ctx]
    lea rsi, [g_rx_buf]
    mov edx, 4096
    lea rcx, [g_pkt_buf]
    mov r8d, 16384
    call rcli.rsp_set_rx_pkt
    lea rdi, [g_ctx]
    lea rsi, [g_tx_buf]
    mov edx, 16384
    call rcli.rsp_set_tx
    mov dword [g_ctx + t.RspCtx.no_ack], 1

    lea rdi, [g_regtab]
    lea rsi, [g_regs]
    mov edx, 512
    lea rcx, [g_str_pool]
    mov r8d, 65536
    call xml.regtab_init
    lea rdi, [g_regtab]
    lea rsi, [s_xml_loop]
    mov edx, S_XML_LOOP_LEN
    lea rcx, [g_ctx]
    lea r8, [g_xml_scratch]
    mov r9d, 65536
    call xml.parse_doc
    cmp rax, t.RSP_ERR_XML_DEPTH
    jne .fail_t11
    lea rdi, [s_pass_t11]
    call print_cstr

    lea rdi, [s_all_pass]
    call print_cstr
    xor edi, edi
    call linux.exit

.fail_open:
    lea rdi, [s_f_open]
    call fail_msg
.fail_tr_parse:
    lea rdi, [s_f_tr]
    call fail_msg
.fail_t3:
    lea rdi, [s_f_t3]
    call fail_msg
.fail_t4:
    lea rdi, [s_f_t4]
    call fail_msg
.fail_t5:
    lea rdi, [s_f_t5]
    call fail_msg
.fail_t6:
    lea rdi, [s_f_t6]
    call fail_msg
.fail_t7:
    lea rdi, [s_f_t7]
    call fail_msg
.fail_t8:
    lea rdi, [s_f_t8]
    call fail_msg
.fail_t9:
    lea rdi, [s_f_t9]
    call fail_msg
.fail_t10:
    lea rdi, [s_f_t10]
    call fail_msg
.fail_t11:
    lea rdi, [s_f_t11]
    call fail_msg

// ---- Mock Transport Callbacks ----
mock_read:
    mov rax, qword [rdi + MockPeer.in_len]
    sub rax, qword [rdi + MockPeer.in_pos]
    jz .eof
    cmp rax, rdx
    jbe .c1
    mov rax, rdx
.c1:
    mov r8, qword [rdi + MockPeer.max_chunk]
    cmp rax, r8
    jbe .c2
    mov rax, r8
.c2:
    push rax
    push rdi
    mov rcx, qword [rdi + MockPeer.in_buf]
    add rcx, qword [rdi + MockPeer.in_pos]
    mov rdi, rsi
    mov rsi, rcx
    mov rdx, rax
    call mem.copy
    pop rdi
    pop rax
    add qword [rdi + MockPeer.in_pos], rax
    ret
.eof:
    xor eax, eax
    ret

mock_write:
    mov rax, qword [rdi + MockPeer.out_buf]
    test rax, rax
    jz .ok_nocap
    mov r8, qword [rdi + MockPeer.out_len]
    lea rcx, [r8 + rdx]
    cmp rcx, qword [rdi + MockPeer.out_cap]
    ja .ok_nocap
    push rdx
    push rdi
    lea rdi, [rax + r8]
    // rsi = buf, rdx = len
    call mem.copy
    pop rdi
    pop rdx
    add qword [rdi + MockPeer.out_len], rdx
.ok_nocap:
    mov rax, rdx
    ret

mock_close:
    xor eax, eax
    ret

// Special mock reader that endlessly returns "$l<xi:include href=\"a\"/>#54" to test XML depth limit
mock_xi_read:
    // Return 1 byte at a time cycling through s_in_xi_loop
    mov rax, qword [rdi + MockPeer.in_pos]
    cmp rax, S_IN_XI_LOOP_LEN
    jb .ok_pos
    xor eax, eax
.ok_pos:
    lea r8, [s_in_xi_loop]
    mov cl, byte [r8 + rax]
    mov byte [rsi], cl
    inc rax
    mov qword [rdi + MockPeer.in_pos], rax
    mov eax, 1
    ret

console_cb:
    mov rax, qword [g_console_len]
    lea rcx, [rax + rdx]
    cmp rcx, 256
    ja .done
    push rdx
    lea rdi, [g_console_buf]
    add rdi, rax
    call mem.copy
    pop rdx
    add qword [g_console_len], rdx
.done:
    ret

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

fail_msg:
    call print_cstr
    mov edi, 1
    call linux.exit

// setup_mock(in_ptr=rdi, in_len=rsi, max_chunk=rdx)
setup_mock:
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    lea rdi, [g_peer]
    mov esi, MockPeer.SIZE
    call mem.zero
    mov qword [g_peer + MockPeer.in_buf], r12
    mov qword [g_peer + MockPeer.in_len], r13
    lea rax, [g_peer_out]
    mov qword [g_peer + MockPeer.out_buf], rax
    mov qword [g_peer + MockPeer.out_cap], 65536
    mov qword [g_peer + MockPeer.max_chunk], r14
    lea rdi, [g_ctx]
    lea rsi, [g_vt]
    lea rdx, [g_peer]
    call rcli.rsp_init
    lea rdi, [g_ctx]
    lea rsi, [g_rx_buf]
    mov edx, 4096
    lea rcx, [g_pkt_buf]
    mov r8d, 16384
    call rcli.rsp_set_rx_pkt
    lea rdi, [g_ctx]
    lea rsi, [g_tx_buf]
    mov edx, 16384
    call rcli.rsp_set_tx
    pop r14
    pop r13
    pop r12
    ret

// run_golden_replay(in_ptr=rdi, in_len=rsi, max_chunk=rdx)
run_golden_replay:
    push rbx
    sub rsp, 64
    call setup_mock

    lea rdi, [g_regtab]
    lea rsi, [g_regs]
    mov edx, 512
    lea rcx, [g_str_pool]
    mov r8d, 65536
    call xml.regtab_init

    // 1. Handshake
    lea rdi, [g_ctx]
    lea rsi, [g_stop]
    call rcli.rsp_handshake
    test rax, rax
    jnz .fail

    // 2. target.xml
    lea rdi, [g_ctx]
    lea rsi, [g_regtab]
    lea rdx, [g_xml_scratch]
    mov ecx, 262144
    call xml.fetch_target_xml
    test rax, rax
    jnz .fail
    cmp dword [g_regtab + t.RspRegTable.arch_id], t.RSP_ARCH_AARCH64
    jne .fail
    cmp dword [g_regtab + t.RspRegTable.regs_count], 238
    jne .fail

    // 3. threads
    lea rdi, [g_ctx]
    lea rsi, [rsp]
    mov edx, 8
    call rcli.rsp_list_threads
    cmp rax, 1
    jne .fail

    // 4. break 0x40200014 4 + cont
    lea rdi, [g_ctx]
    mov esi, t.RSP_BP_SW
    mov edx, 0x40200014
    mov ecx, 4
    call rcli.rsp_insert_bp
    test rax, rax
    jnz .fail
    lea rdi, [g_ctx]
    lea rsi, [g_stop]
    call rcli.rsp_continue
    test rax, rax
    jnz .fail

    // 5. Read pc(32), x0(0), x1(1), x2(2)
    lea rdi, [g_ctx]
    mov esi, 32
    lea rdx, [rsp]
    mov ecx, 8
    call rcli.rsp_read_reg
    cmp rax, 8
    jne .fail
    cmp qword [rsp], 0x40200014
    jne .fail

    lea rdi, [g_ctx]
    xor esi, esi
    lea rdx, [rsp]
    mov ecx, 8
    call rcli.rsp_read_reg
    cmp rax, 8
    jne .fail
    cmp qword [rsp], 0x56781234
    jne .fail

    lea rdi, [g_ctx]
    mov esi, 1
    lea rdx, [rsp]
    mov ecx, 8
    call rcli.rsp_read_reg
    cmp rax, 8
    jne .fail
    mov eax, 0xdeadbeef
    cmp qword [rsp], rax
    jne .fail

    lea rdi, [g_ctx]
    mov esi, 2
    lea rdx, [rsp]
    mov ecx, 8
    call rcli.rsp_read_reg
    cmp rax, 8
    jne .fail
    cmp qword [rsp], 0x40300000
    jne .fail

    // 6. unbreak + step
    lea rdi, [g_ctx]
    mov esi, t.RSP_BP_SW
    mov edx, 0x40200014
    mov ecx, 4
    call rcli.rsp_remove_bp
    test rax, rax
    jnz .fail
    lea rdi, [g_ctx]
    lea rsi, [g_stop]
    call rcli.rsp_step
    test rax, rax
    jnz .fail

    // 7. watch 0x40300000 8 + cont -> verify watch stop!
    lea rdi, [g_ctx]
    mov esi, t.RSP_WP_WRITE
    mov edx, 0x40300000
    mov ecx, 8
    call rcli.rsp_insert_bp
    test rax, rax
    jnz .fail
    lea rdi, [g_ctx]
    lea rsi, [g_stop]
    call rcli.rsp_continue
    test rax, rax
    jnz .fail
    cmp dword [g_stop + t.RspStopReply.kind], t.RSP_STOP_WATCH_WRITE
    jne .fail
    cmp qword [g_stop + t.RspStopReply.watch_addr], 0x40300000
    jne .fail

    // 8. unwatch + step + read mem 0x40300000 (8 bytes == 0x56781234)
    lea rdi, [g_ctx]
    mov esi, t.RSP_WP_WRITE
    mov edx, 0x40300000
    mov ecx, 8
    call rcli.rsp_remove_bp
    test rax, rax
    jnz .fail
    lea rdi, [g_ctx]
    lea rsi, [g_stop]
    call rcli.rsp_step
    test rax, rax
    jnz .fail
    lea rdi, [g_ctx]
    mov esi, 0x40300000
    mov edx, 8
    lea rcx, [rsp]
    call rcli.rsp_read_mem
    cmp rax, 8
    jne .fail
    cmp qword [rsp], 0x56781234
    jne .fail

    // 9. wmem + mem + detach
    mov dword [rsp], 0xefbeadde
    lea rdi, [g_ctx]
    mov esi, 0x40300008
    lea rdx, [rsp]
    mov ecx, 4
    call rcli.rsp_write_mem
    test rax, rax
    jnz .fail
    lea rdi, [g_ctx]
    mov esi, 0x40300008
    mov edx, 4
    lea rcx, [rsp]
    call rcli.rsp_read_mem
    cmp rax, 4
    jne .fail
    cmp dword [rsp], 0xefbeadde
    jne .fail
    lea rdi, [g_ctx]
    call rcli.rsp_detach
    test rax, rax
    jnz .fail

    add rsp, 64
    pop rbx
    ret
.fail:
    lea rdi, [s_f_golden]
    call fail_msg

// ---- Emit Modules ----
emit mem.text
emit str.text
emit linux.text
emit proto.text
emit xml.text
emit xml.rodata
emit rcli.text
emit rcli.rodata

// ---- Test Vectors & Messages ----
s_in_bad_csum:      byte "$OK#00$OK#9a"
S_IN_BAD_CSUM_LEN   = 12

s_in_nak_retry:     byte "--+$OK#9a"
S_IN_NAK_RETRY_LEN  = 9

s_in_noack_bad:     byte "$OK#00"
S_IN_NOACK_BAD_LEN  = 6

s_in_rle:           byte "$0* 42#e0"
S_IN_RLE_LEN        = 9
s_exp_rle:          byte "000042"

s_in_esc:           byte "$}", 0x04, "}", 0x03, "}]}\n#62"
S_IN_ESC_LEN        = 12

s_bin_special:      byte 0x24, 0x23, 0x7d, 0x2a
s_in_unsup:         byte "+$#00"
S_IN_UNSUP_LEN      = 5

// O486921 ("Hi!"): csum = 0x4f+0x34+0x38+0x36+0x39+0x32+0x31 = 0x187 -> 87
// T05swbreak:;thread:p1.2;10:01020304;11:xxxxxxxx;
// Let's compute exact csum for T05swbreak:;thread:p1.2;10:01020304;11:xxxxxxxx;
// sum: T(84)+0(48)+5(53)+s(115)+w(119)+b(98)+r(114)+e(101)+a(97)+k(107)+:(58)+;(59)
// +t(116)+h(104)+r(114)+e(101)+a(97)+d(100)+:(58)+p(112)+1(49)+.(46)+2(50)+;(59)
// +1(49)+0(48)+:(58)+0(48)+1(49)+0(48)+2(50)+0(48)+3(51)+0(48)+4(52)+;(59)
// +1(49)+1(49)+:(58)+8*x(960)+;(59) = 3655 = 0x0e47 -> 47
s_in_console_stop:  byte "$O486921#8d$T05swbreak:;thread:p1.2;10:01020304;11:xxxxxxxx;#02"
S_IN_CONSOLE_STOP_LEN = 63

// xxxxxxxxxxxxxxxx: 16 * 120 = 1920 = 0x780 -> 80
s_in_unavail_p:     byte "$xxxxxxxxxxxxxxxx#80"
S_IN_UNAVAIL_P_LEN  = 20

// 11223344xxxxxxxx55667788: 2*(49+50+51+52+53+54+55+56) + 8*120 = 840 + 960 = 1800 = 0x708 -> 08
s_in_unavail_g:     byte "$11223344xxxxxxxx55667788#08"
S_IN_UNAVAIL_G_LEN  = 28

s_rcmd_arg:         byte "info"
// O6f6b ("ok"): 0x4f+0x36+0x66+0x36+0x62 = 0x183 -> 83
// O3121 ("1!"): 0x4f+0x33+0x31+0x32+0x31 = 0x116 -> 16
// OK: 9a
s_in_rcmd:          byte "$O6f6b#83$O3121#16$OK#9a"
S_IN_RCMD_LEN       = 24

// T02: 84+48+50 = 182 = 0xb6
s_in_intr:          byte "$T02#b6"
S_IN_INTR_LEN       = 7

s_xml_x64:
    byte "<?xml version=\"1.0\"?><!DOCTYPE target SYSTEM \"gdb-target.dtd\">"
    byte "<target><architecture>i386:x86-64</architecture>"
    byte "<feature name=\"org.gnu.gdb.i386.core\">"
    byte "<reg name=\"rax\" bitsize=\"64\" type=\"int64\"/>"
    byte "<reg name=\"rip\" bitsize=\"64\" type=\"code_ptr\"/>"
    byte "</feature>"
    byte "<feature name=\"org.gnu.gdb.i386.segments\">"
    byte "<reg name=\"fs_base\" bitsize=\"64\" regnum=\"58\" type=\"int\"/>"
    byte "</feature>"
    byte "<feature name=\"org.gnu.gdb.i386.sse\">"
    byte "<reg name=\"xmm0\" bitsize=\"128\" type=\"vec128\" group=\"vector\"/>"
    byte "</feature>"
    byte "<feature name=\"org.example.custom\">"
    byte "<reg name=\"cr3\" bitsize=\"64\" type=\"int\" group=\"system\"/>"
    byte "</feature></target>"
S_XML_X64_LEN = 574
s_reg_fsbase:       byte "fs_base"

s_xml_entity:       byte "<!DOCTYPE t [<!ENTITY x \"boom\">]><target/>"
S_XML_ENTITY_LEN    = 44

s_xml_loop:         byte "<target><xi:include href=\"a\"/></target>"
S_XML_LOOP_LEN      = 39

s_in_xi_loop:       byte "$l<xi:include href=\"a\"/>#bb"
S_IN_XI_LOOP_LEN    = 27

s_pass_golden1:     byte "[PASS] golden QEMU transcript replay (normal chunks)", 10, 0
s_pass_golden2:     byte "[PASS] golden QEMU transcript replay (1-byte split at every boundary)", 10, 0
s_pass_t3:          byte "[PASS] corrupted checksum -> NAK -> retransmit recovery", 10, 0
s_pass_t4:          byte "[PASS] client->peer NAK retransmit recovery", 10, 0
s_pass_t5:          byte "[PASS] no-ack mode checksum rejection without NAK", 10, 0
s_pass_t6:          byte "[PASS] RLE decode, escaped literals, and RLE overflow protection", 10, 0
s_pass_t7:          byte "[PASS] binary X escaping and unsupported-packet empty reply", 10, 0
s_pass_t8:          byte "[PASS] interleaved O console output + T stop reply (swbreak/tid/inline regs)", 10, 0
s_pass_t9:          byte "[PASS] unavailable registers ('xx') preserved as unavailable in p and g", 10, 0
s_pass_t10:         byte "[PASS] qRcmd streaming monitor output + Ctrl-C 0x03 interrupt", 10, 0
s_pass_t11:         byte "[PASS] bounded target.xml parser (x86-64, custom feat, entity & depth rejection)", 10, 0
s_all_pass:         byte "[PASS] all mock-peer RSP tests passed", 10, 0

s_f_open:           byte "[FAIL] open golden transcript", 10, 0
s_f_tr:             byte "[FAIL] parse golden transcript", 10, 0
s_f_golden:         byte "[FAIL] golden replay assertion", 10, 0
s_f_t3:             byte "[FAIL] test 3 (bad checksum)", 10, 0
s_f_t4:             byte "[FAIL] test 4 (nak retry)", 10, 0
s_f_t5:             byte "[FAIL] test 5 (no-ack)", 10, 0
s_f_t6:             byte "[FAIL] test 6 (rle/esc)", 10, 0
s_f_t7:             byte "[FAIL] test 7 (binary X/unsup)", 10, 0
s_f_t8:             byte "[FAIL] test 8 (console/stop)", 10, 0
s_f_t9:             byte "[FAIL] test 9 (unavail regs)", 10, 0
s_f_t10:            byte "[FAIL] test 10 (rcmd/intr)", 10, 0
s_f_t11:            byte "[FAIL] test 11 (bounded xml)", 10, 0

align 4096
text_end:

rw_start:
    qword 0
file_end:

region bss, address=file_end
    g_vt:           reserve t.RspTransport, align=8
    g_peer:         reserve MockPeer, align=8
    g_ctx:          reserve t.RspCtx, align=8
    g_stop:         reserve t.RspStopReply, align=8
    g_regtab:       reserve t.RspRegTable, align=8
    g_regs:         reserve t.RspRegDesc[512], align=8
    g_str_pool:     reserve u8[65536], align=16
    g_xml_scratch:  reserve u8[262144], align=16
    g_rx_buf:       reserve u8[4096], align=16
    g_pkt_buf:      reserve u8[16384], align=16
    g_tx_buf:       reserve u8[16384], align=16
    g_file_buf:     reserve u8[262144], align=16
    g_peer_in:      reserve u8[262144], align=16
    g_peer_out:     reserve u8[65536], align=16
    g_tmp_buf:      reserve u8[256], align=16
    g_avail_bits:   reserve u8[64], align=16
    g_console_buf:  reserve u8[256], align=16
    g_console_len:  reserve u64, align=8
    bss_end:        reserve u8[1], align=1
end
