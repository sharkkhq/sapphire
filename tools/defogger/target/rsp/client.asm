// tools/defogger/target/rsp/client.asm — Pure high-level GDB RSP client (no OS calls)
// Implements qSupported, QStartNoAckMode, vCont?, ?, g/G, p/P, m/M/X, c/s/vCont,
// Z0-Z4/z, H, qfThreadInfo/qsThreadInfo, T/S/W/X stop replies, O console, qRcmd, D, k, Ctrl-C.
// Dependencies: tools/defogger/target/rsp/types.asm, tools/defogger/target/rsp/proto.asm, std/mem.asm
// Regions: text, rodata

import "std/mem.asm" as mem
import "defogger/target/rsp/types.asm" as t
import "defogger/target/rsp/proto.asm" as proto

if_arch x86
    bits 64
end

if_arch x86_64
    contract rsp_init
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rsi, rdi, r8, flags
        stack_max 48
        stack_net 0
    end
    contract _eq
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  r8, flags
        stack_max 0
        stack_net 0
    end
    contract _check_ok
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, r8, flags
        stack_max 32
        stack_net 0
    end
    contract _parse_tid
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8, flags
        stack_max 48
        stack_net 0
    end
    contract _bp_op
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract rsp_set_rx_pkt
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   none
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract rsp_set_tx
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract rsp_set_console_cb
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract rsp_parse_stop
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract rsp_recv_stop
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1280
        stack_net 0
    end
    contract rsp_query_halt
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1344
        stack_net 0
    end
    contract rsp_handshake
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1408
        stack_net 0
    end
    contract rsp_read_all_regs
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract rsp_write_all_regs
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract rsp_read_reg
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 288
        stack_net 0
    end
    contract rsp_read_regs_bulk
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract rsp_write_reg
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 288
        stack_net 0
    end
    contract rsp_read_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract rsp_write_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract rsp_write_mem_bin
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract rsp_continue
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1344
        stack_net 0
    end
    contract rsp_step
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1344
        stack_net 0
    end
    contract rsp_vcont
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1408
        stack_net 0
    end
    contract rsp_insert_bp
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract rsp_remove_bp
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract rsp_set_thread
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 288
        stack_net 0
    end
    contract rsp_list_threads
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 288
        stack_net 0
    end
    contract rsp_rcmd
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract rsp_detach
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract rsp_kill
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end
    contract rsp_interrupt
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1344
        stack_net 0
    end
    contract rsp_set_nonstop
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 288
        stack_net 0
    end
    contract rsp_ack_vstopped
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 224
        stack_net 0
    end
    contract rsp_reverse_step
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1344
        stack_net 0
    end
    contract rsp_reverse_continue
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1344
        stack_net 0
    end
end

region rodata
    s_qsupported:
        byte "qSupported:multiprocess+;swbreak+;hwbreak+;vContSupported+;qXfer:features:read+;qXfer:memory-map:read+;QNonStop+;ReverseStep+;ReverseContinue+"
    S_QSUPP_LEN = 143

    s_noack_cmd:    byte "QStartNoAckMode"
    S_NOACK_LEN = 15

    s_nonstop_on:   byte "QNonStop:1"
    s_nonstop_off:  byte "QNonStop:0"
    S_NONSTOP_LEN = 10

    s_vstopped:     byte "vStopped"
    S_VSTOPPED_LEN = 8

    s_rev_step:     byte "bs"
    s_rev_cont:     byte "bc"

    s_vcont_q:      byte "vCont?"
    S_VCONT_Q_LEN = 6

    s_vcont_c:      byte "vCont;c"
    s_vcont_s:      byte "vCont;s"
    s_vcont_pfx:    byte "vCont;"

    s_qfthread:     byte "qfThreadInfo"
    s_qsthread:     byte "qsThreadInfo"
    s_qrcmd_pfx:    byte "qRcmd,"

    // qSupported response tokens
    s_tok_pktsize:  byte "PacketSize="
    s_tok_noack:    byte "QStartNoAckMode+"
    s_tok_xfer:     byte "qXfer:features:read+"
    s_tok_memmap:   byte "qXfer:memory-map:read+"
    s_tok_nonstop:  byte "QNonStop+"
    s_tok_rstep:    byte "ReverseStep+"
    s_tok_rcont:    byte "ReverseContinue+"
    s_tok_swbrk:    byte "swbreak+"
    s_tok_hwbrk:    byte "hwbreak+"
    s_tok_vcont:    byte "vContSupported+"
    s_tok_mproc:    byte "multiprocess+"

    // Stop reply keys
    s_key_thread:   byte "thread"
    s_key_swbreak:  byte "swbreak"
    s_key_hwbreak:  byte "hwbreak"
    s_key_watch:    byte "watch"
    s_key_rwatch:   byte "rwatch"
    s_key_awatch:   byte "awatch"
end

region text
if_arch x86_64
    // rsp_init(ctx=rdi, transport=rsi, userdata=rdx)
    rsp_init:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        mov esi, t.RspCtx.SIZE
        call mem.zero
        mov qword [rbx + t.RspCtx.transport], r12
        mov qword [rbx + t.RspCtx.userdata], r13
        mov dword [rbx + t.RspCtx.packet_size], t.RSP_DEFAULT_PKT_SIZE
        mov dword [rbx + t.RspCtx.max_retries], t.RSP_DEFAULT_RETRIES
        mov dword [rbx + t.RspCtx.cur_pid], -1
        mov dword [rbx + t.RspCtx.cur_tid], -1
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_set_rx_pkt(ctx=rdi, rx_buf=rsi, rx_cap=rdx, pkt_buf=rcx, pkt_cap=r8)
    rsp_set_rx_pkt:
        mov qword [rdi + t.RspCtx.rx_buf], rsi
        mov dword [rdi + t.RspCtx.rx_cap], edx
        mov dword [rdi + t.RspCtx.rx_pos], 0
        mov dword [rdi + t.RspCtx.rx_len], 0
        mov qword [rdi + t.RspCtx.pkt_buf], rcx
        mov dword [rdi + t.RspCtx.pkt_cap], r8d
        ret

    // rsp_set_tx(ctx=rdi, tx_buf=rsi, tx_cap=rdx)
    rsp_set_tx:
        mov qword [rdi + t.RspCtx.tx_buf], rsi
        mov dword [rdi + t.RspCtx.tx_cap], edx
        ret

    // rsp_set_console_cb(ctx=rdi, cb=rsi, userdata=rdx)
    rsp_set_console_cb:
        mov qword [rdi + t.RspCtx.on_console], rsi
        mov qword [rdi + t.RspCtx.console_ud], rdx
        ret

    // Internal helper: span_eq(a=rdi, a_len=rsi, b=rdx, b_len=rcx) -> eax=1/0
    _eq:
        cmp rsi, rcx
        jne .no
        xor eax, eax
    .lp:
        cmp rax, rsi
        jae .yes
        mov r8b, byte [rdi + rax]
        cmp r8b, byte [rdx + rax]
        jne .no
        inc rax
        jmp .lp
    .yes:
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // Internal helper: check_ok_or_err(ctx=rdi, pkt=rsi, len=rdx) -> rax = 0 (OK), RSP_ERR_UNSUPPORTED (empty), RSP_ERR_PEER (Enn), RSP_ERR_PROTO
    _check_ok:
        test rdx, rdx
        jz .unsup
        cmp rdx, 2
        jne .chk_e
        cmp byte [rsi], 'O'
        jne .chk_e
        cmp byte [rsi + 1], 'K'
        jne .chk_e
        xor eax, eax
        ret
    .chk_e:
        cmp byte [rsi], 'E'
        jne .proto
        mov dword [rdi + t.RspCtx.last_errno], 0
        cmp rdx, 3
        jb .peer
        push rdi
        lea rdi, [rsi + 1]
        mov rsi, rdx
        dec rsi
        call proto.hex_parse_u64
        pop rdi
        mov dword [rdi + t.RspCtx.last_errno], eax
    .peer:
        mov rax, t.RSP_ERR_PEER
        ret
    .unsup:
        mov rax, t.RSP_ERR_UNSUPPORTED
        ret
    .proto:
        mov rax, t.RSP_ERR_PROTO
        ret

    // Internal helper: parse_tid(ptr=rdi, len=rsi) -> eax = tid, edx = pid (-1 if not multiprocess)
    // Handles "<hex_tid>", "-1", and "p<hex_pid>.<hex_tid>"
    _parse_tid:
        push rbx
        push r12
        push r13
        mov r12, rdi
        mov r13, rsi
        mov ebx, -1             // pid = -1
        test r13, r13
        jz .zero
        cmp byte [r12], 'p'
        jne .plain
        inc r12
        dec r13
        // Parse pid up to '.'
        mov rdi, r12
        mov rsi, r13
        call proto.hex_parse_u64
        mov ebx, eax            // pid
        add r12, rdx
        sub r13, rdx
        test r13, r13
        jz .done_pid_only
        cmp byte [r12], '.'
        jne .done_pid_only
        inc r12
        dec r13
    .plain:
        cmp r13, 2
        jb .hex_tid
        cmp byte [r12], '-'
        jne .hex_tid
        cmp byte [r12 + 1], '1'
        jne .hex_tid
        mov eax, -1
        mov edx, ebx
        pop r13
        pop r12
        pop rbx
        ret
    .hex_tid:
        mov rdi, r12
        mov rsi, r13
        call proto.hex_parse_u64
        mov edx, ebx
        pop r13
        pop r12
        pop rbx
        ret
    .done_pid_only:
        mov eax, ebx
        mov edx, ebx
        pop r13
        pop r12
        pop rbx
        ret
    .zero:
        xor eax, eax
        mov edx, -1
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_parse_stop(pkt_ptr=rdi, pkt_len=rsi, out=rdx) -> rax = 0 or RSP_ERR_PROTO/PEER/UNSUPPORTED
    rsp_parse_stop:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48
        // [rsp+0] = pkt_ptr, [rsp+8] = pkt_len, [rsp+16] = out
        mov qword [rsp + 0], rdi
        mov qword [rsp + 8], rsi
        mov qword [rsp + 16], rdx

        // Zero RspStopReply
        mov rdi, rdx
        mov esi, t.RspStopReply.SIZE
        call mem.zero
        mov r12, qword [rsp + 16]
        mov dword [r12 + t.RspStopReply.pid], -1
        mov dword [r12 + t.RspStopReply.tid], -1

        mov r13, qword [rsp + 0] // pkt_ptr
        mov r14, qword [rsp + 8] // pkt_len
        test r14, r14
        jz .err_unsup

        movzx eax, byte [r13]
        cmp eax, 'E'
        je .err_peer
        cmp r14, 3
        jb .err_proto

        // Parse 2-hex-digit signal/status at pkt[1..2]
        lea rdi, [r13 + 1]
        mov esi, 2
        call proto.hex_parse_u64
        cmp rdx, 2
        jne .err_proto
        mov dword [r12 + t.RspStopReply.signal], eax

        movzx eax, byte [r13]
        cmp eax, 'S'
        je .kind_s
        cmp eax, 'T'
        je .kind_t
        cmp eax, 'W'
        je .kind_w
        cmp eax, 'X'
        je .kind_x
        jmp .err_proto

    .kind_s:
        mov dword [r12 + t.RspStopReply.kind], t.RSP_STOP_SIGNAL
        jmp .ok
    .kind_w:
        mov dword [r12 + t.RspStopReply.kind], t.RSP_STOP_EXITED
        jmp .ok
    .kind_x:
        mov dword [r12 + t.RspStopReply.kind], t.RSP_STOP_TERMINATED
        jmp .ok

    .kind_t:
        mov dword [r12 + t.RspStopReply.kind], t.RSP_STOP_SIGNAL
        // Parse key:val; pairs starting at offset 3
        mov r15d, 3
    .pair_lp:
        cmp r15, r14
        jae .ok
        // Find ':' and ';'
        mov rbx, r15            // key_start
    .find_col:
        cmp r15, r14
        jae .ok
        cmp byte [r13 + r15], ':'
        je .got_col
        inc r15
        jmp .find_col
    .got_col:
        mov r8, r15
        sub r8, rbx             // key_len
        inc r15                 // skip ':'
        mov r9, r15             // val_start
    .find_semi:
        cmp r15, r14
        jae .got_semi
        cmp byte [r13 + r15], ';'
        je .got_semi
        inc r15
        jmp .find_semi
    .got_semi:
        mov r10, r15
        sub r10, r9             // val_len
        cmp r15, r14
        jae .no_semi_inc
        inc r15                 // skip ';'
    .no_semi_inc:
        mov qword [rsp + 24], rbx // key_start
        mov qword [rsp + 32], r8  // key_len
        mov qword [rsp + 40], r9  // val_start
        // Save val_len in rbx
        mov rbx, r10

        // Check known keys:
        // "thread"
        mov rax, qword [rsp + 24]
        lea rdi, [r13 + rax]
        mov rsi, qword [rsp + 32]
        lea rdx, [s_key_thread]
        mov ecx, 6
        call _eq
        test eax, eax
        jnz .k_thread

        // "swbreak"
        mov rax, qword [rsp + 24]
        lea rdi, [r13 + rax]
        mov rsi, qword [rsp + 32]
        lea rdx, [s_key_swbreak]
        mov ecx, 7
        call _eq
        test eax, eax
        jnz .k_swbreak

        // "hwbreak"
        mov rax, qword [rsp + 24]
        lea rdi, [r13 + rax]
        mov rsi, qword [rsp + 32]
        lea rdx, [s_key_hwbreak]
        mov ecx, 7
        call _eq
        test eax, eax
        jnz .k_hwbreak

        // "watch"
        mov rax, qword [rsp + 24]
        lea rdi, [r13 + rax]
        mov rsi, qword [rsp + 32]
        lea rdx, [s_key_watch]
        mov ecx, 5
        call _eq
        test eax, eax
        jnz .k_watch

        // "rwatch"
        mov rax, qword [rsp + 24]
        lea rdi, [r13 + rax]
        mov rsi, qword [rsp + 32]
        lea rdx, [s_key_rwatch]
        mov ecx, 6
        call _eq
        test eax, eax
        jnz .k_rwatch

        // "awatch"
        mov rax, qword [rsp + 24]
        lea rdi, [r13 + rax]
        mov rsi, qword [rsp + 32]
        lea rdx, [s_key_awatch]
        mov ecx, 6
        call _eq
        test eax, eax
        jnz .k_awatch

        // Otherwise check if key is a hex register number (all hex digits)
        mov rax, qword [rsp + 24]
        lea rdi, [r13 + rax]
        mov rsi, qword [rsp + 32]
        test rsi, rsi
        jz .pair_lp
        call proto.hex_parse_u64
        cmp rdx, qword [rsp + 32]
        jne .pair_lp            // unknown non-hex key (e.g. "core"), skip
        // Store inline register if room
        mov ecx, dword [r12 + t.RspStopReply.inline_cnt]
        cmp ecx, t.RSP_MAX_INLINE_REGS
        jae .pair_lp
        // Cap val_len to 32 hex chars (16 bytes)
        cmp rbx, 32
        ja .pair_lp
        imul r8, rcx, t.RspInlineReg.SIZE
        lea r8, [r12 + t.RspStopReply.inline_regs + r8]
        mov dword [r8 + t.RspInlineReg.regnum], eax
        push r8
        lea rdi, [r8 + t.RspInlineReg.val]
        xor esi, esi            // avail_bits = NULL
        mov rax, qword [rsp + 48] // +40 shifted by 8
        lea rdx, [r13 + rax]
        mov rcx, rbx
        call proto.hex_decode_avail
        pop r8
        test rax, rax
        jl .pair_lp
        mov dword [r8 + t.RspInlineReg.len], eax
        test rdx, rdx
        jnz .inl_unavail
        mov dword [r8 + t.RspInlineReg.avail], 1
        jmp .inl_inc
    .inl_unavail:
        mov dword [r8 + t.RspInlineReg.avail], 0
    .inl_inc:
        inc dword [r12 + t.RspStopReply.inline_cnt]
        jmp .pair_lp

    .k_thread:
        mov rax, qword [rsp + 40]
        lea rdi, [r13 + rax]
        mov rsi, rbx
        call _parse_tid
        mov dword [r12 + t.RspStopReply.tid], eax
        mov dword [r12 + t.RspStopReply.pid], edx
        jmp .pair_lp
    .k_swbreak:
        mov dword [r12 + t.RspStopReply.kind], t.RSP_STOP_SWBREAK
        jmp .pair_lp
    .k_hwbreak:
        mov dword [r12 + t.RspStopReply.kind], t.RSP_STOP_HWBREAK
        jmp .pair_lp
    .k_watch:
        mov dword [r12 + t.RspStopReply.kind], t.RSP_STOP_WATCH_WRITE
        jmp .parse_watch_addr
    .k_rwatch:
        mov dword [r12 + t.RspStopReply.kind], t.RSP_STOP_WATCH_READ
        jmp .parse_watch_addr
    .k_awatch:
        mov dword [r12 + t.RspStopReply.kind], t.RSP_STOP_WATCH_ACCESS
    .parse_watch_addr:
        mov rax, qword [rsp + 40]
        lea rdi, [r13 + rax]
        mov rsi, rbx
        call proto.hex_parse_u64
        mov qword [r12 + t.RspStopReply.watch_addr], rax
        mov dword [r12 + t.RspStopReply.has_watch], 1
        jmp .pair_lp

    .ok:
        xor eax, eax
        jmp .done
    .err_unsup:
        mov rax, t.RSP_ERR_UNSUPPORTED
        jmp .done
    .err_peer:
        mov rax, t.RSP_ERR_PEER
        jmp .done
    .err_proto:
        mov rax, t.RSP_ERR_PROTO
    .done:
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_recv_stop(ctx=rdi, stop_out=rsi) -> rax = 0 or <0
    // Handles interleaved 'O<hex>' console output packets and async '%Stop:...' notifications
    // in QNonStop mode (acknowledging with vStopped).
    rsp_recv_stop:
        push rbx
        push r12
        push r13
        sub rsp, 1024           // console decode scratch (up to 1024 decoded bytes per O packet)
        mov r12, rdi            // ctx
        mov r13, rsi            // stop_out

        // If an async %Stop was already captured during a prior exchange, consume it first
        cmp dword [r12 + t.RspCtx.pending_stop], 0
        je .lp
        mov dword [r12 + t.RspCtx.pending_stop], 0
        lea rdi, [r12 + t.RspCtx.notif_buf]
        mov esi, dword [r12 + t.RspCtx.pending_stop_len]
        mov rdx, r13
        call rsp_parse_stop
        test rax, rax
        jl .fail
        mov rdi, r12
        call rsp_ack_vstopped
        jmp .upd_state

    .lp:
        mov rdi, r12
        mov rsi, qword [r12 + t.RspCtx.pkt_buf]
        mov edx, dword [r12 + t.RspCtx.pkt_cap]
        call proto.recv_packet_any
        test rax, rax
        jl .fail
        mov rbx, rax            // pkt_len
        mov rcx, qword [r12 + t.RspCtx.pkt_buf]

        // If this is an async '%' notification, handle "%Stop:<stop_reply>"
        cmp dword [r12 + t.RspCtx.last_was_notif], 0
        je .chk_console
        cmp rbx, 6
        jb .lp
        cmp byte [rcx + 0], 'S'
        jne .lp
        cmp byte [rcx + 1], 't'
        jne .lp
        cmp byte [rcx + 2], 'o'
        jne .lp
        cmp byte [rcx + 3], 'p'
        jne .lp
        cmp byte [rcx + 4], ':'
        jne .lp
        lea rdi, [rcx + 5]
        lea rsi, [rbx - 5]
        mov rdx, r13
        call rsp_parse_stop
        test rax, rax
        jl .fail
        mov rdi, r12
        call rsp_ack_vstopped
        jmp .upd_state

    .chk_console:
        // Empty packet means command unsupported (e.g. bs/bc on non-replay stub)
        test rbx, rbx
        jnz .chk_o
        mov rax, t.RSP_ERR_UNSUPPORTED
        jmp .fail
    .chk_o:
        // Check for console output packet: 'O' followed by even number of hex digits (NOT "OK")
        cmp rbx, 3
        jb .not_console
        cmp byte [rcx], 'O'
        jne .not_console
        movzx edi, byte [rcx + 1]
        call proto.hex_val
        test eax, eax
        jl .not_console
        // It is an 'O<hex>' console packet!
        mov rdx, rbx
        dec rdx                 // hex_len
        cmp rdx, 2048
        jbe .dec_len_ok
        mov edx, 2048
    .dec_len_ok:
        and rdx, -2
        lea rdi, [rsp]
        mov rsi, qword [r12 + t.RspCtx.pkt_buf]
        inc rsi
        call proto.hex_decode
        test rax, rax
        jl .lp                  // ignore malformed O
        mov r8, qword [r12 + t.RspCtx.on_console]
        test r8, r8
        jz .lp
        mov rdi, qword [r12 + t.RspCtx.console_ud]
        lea rsi, [rsp]
        mov rdx, rax
        call r8  // advise:contract t.rsp_console_cb
        jmp .lp

    .not_console:
        // In non-stop mode, vCont/c/s returns "OK" before the async "%Stop:..." notification
        cmp dword [r12 + t.RspCtx.nonstop], 0
        je .parse_reg
        cmp rbx, 2
        jne .parse_reg
        cmp byte [rcx], 'O'
        jne .parse_reg
        cmp byte [rcx + 1], 'K'
        je .lp
    .parse_reg:
        mov rdi, qword [r12 + t.RspCtx.pkt_buf]
        mov rsi, rbx
        mov rdx, r13
        call rsp_parse_stop
        test rax, rax
        jl .fail
    .upd_state:
        // Update ctx state & cur_tid/pid
        mov eax, dword [r13 + t.RspStopReply.kind]
        cmp eax, t.RSP_STOP_EXITED
        je .st_exit
        cmp eax, t.RSP_STOP_TERMINATED
        je .st_exit
        mov dword [r12 + t.RspCtx.state], t.RSP_STATE_STOPPED
        jmp .upd_tid
    .st_exit:
        mov dword [r12 + t.RspCtx.state], t.RSP_STATE_EXITED
    .upd_tid:
        mov eax, dword [r13 + t.RspStopReply.tid]
        cmp eax, -1
        je .ok
        mov dword [r12 + t.RspCtx.cur_tid], eax
        mov eax, dword [r13 + t.RspStopReply.pid]
        cmp eax, -1
        je .ok
        mov dword [r12 + t.RspCtx.cur_pid], eax
    .ok:
        xor eax, eax
    .fail:
        add rsp, 1024
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_query_halt(ctx=rdi, stop_out=rsi) -> rax = 0 or <0
    rsp_query_halt:
        push rbx
        push r12
        sub rsp, 16
        mov r12, rdi
        mov rbx, rsi
        mov byte [rsp], '?'
        mov rdi, r12
        lea rsi, [rsp]
        mov edx, 1
        xor ecx, ecx
        call proto.send_packet
        cmp rax, 0
        jl .done
        mov rdi, r12
        mov rsi, rbx
        call rsp_recv_stop
    .done:
        add rsp, 16
        pop r12
        pop rbx
        ret

    // rsp_handshake(ctx=rdi, stop_out=rsi) -> rax = 0 or <0
    // Negotiates qSupported, QStartNoAckMode, vCont?, and queries initial '?' (if stop_out != 0).
    rsp_handshake:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 16
        mov r12, rdi            // ctx
        mov r13, rsi            // stop_out (may be 0)

        // 1. Send qSupported
        mov rdi, r12
        lea rsi, [s_qsupported]
        mov edx, S_QSUPP_LEN
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        test rax, rax
        jl .fail
        mov r14, rax            // resp_len
        mov r15, qword [r12 + t.RspCtx.pkt_buf]

        // Parse ';'-delimited tokens
        xor ebx, ebx
    .tok_lp:
        cmp rbx, r14
        jae .qsupp_done
        mov r8, rbx             // tok_start
    .tok_scan:
        cmp rbx, r14
        jae .tok_end
        cmp byte [r15 + rbx], ';'
        je .tok_end
        inc rbx
        jmp .tok_scan
    .tok_end:
        mov r9, rbx
        sub r9, r8              // tok_len
        cmp rbx, r14
        jae .tok_noinc
        inc rbx
    .tok_noinc:
        mov qword [rsp + 0], r8
        mov qword [rsp + 8], r9

        // Check "PacketSize=" (11 bytes prefix)
        cmp r9, 11
        jbe .chk_noack
        lea rdi, [r15 + r8]
        mov esi, 11
        lea rdx, [s_tok_pktsize]
        mov ecx, 11
        call _eq
        test eax, eax
        jz .chk_noack
        mov r8, qword [rsp + 0]
        mov r9, qword [rsp + 8]
        lea rdi, [r15 + r8 + 11]
        lea rsi, [r9 - 11]
        call proto.hex_parse_u64
        cmp rax, 128
        jb .tok_lp
        // Cap to tx_cap - 16
        mov ecx, dword [r12 + t.RspCtx.tx_cap]
        sub ecx, 16
        cmp rax, rcx
        jbe .ps_set
        mov rax, rcx
    .ps_set:
        mov dword [r12 + t.RspCtx.packet_size], eax
        jmp .tok_lp

    .chk_noack:
        mov r8, qword [rsp + 0]
        lea rdi, [r15 + r8]
        mov rsi, qword [rsp + 8]
        lea rdx, [s_tok_noack]
        mov ecx, 16
        call _eq
        test eax, eax
        jz .chk_xfer
        or dword [r12 + t.RspCtx.features], t.RSP_FEAT_NOACK
        jmp .tok_lp

    .chk_xfer:
        mov r8, qword [rsp + 0]
        lea rdi, [r15 + r8]
        mov rsi, qword [rsp + 8]
        lea rdx, [s_tok_xfer]
        mov ecx, 20
        call _eq
        test eax, eax
        jz .chk_swbrk
        or dword [r12 + t.RspCtx.features], t.RSP_FEAT_XFER_FEAT
        jmp .tok_lp

    .chk_swbrk:
        mov r8, qword [rsp + 0]
        lea rdi, [r15 + r8]
        mov rsi, qword [rsp + 8]
        lea rdx, [s_tok_swbrk]
        mov ecx, 8
        call _eq
        test eax, eax
        jz .chk_hwbrk
        or dword [r12 + t.RspCtx.features], t.RSP_FEAT_SWBREAK
        jmp .tok_lp

    .chk_hwbrk:
        mov r8, qword [rsp + 0]
        lea rdi, [r15 + r8]
        mov rsi, qword [rsp + 8]
        lea rdx, [s_tok_hwbrk]
        mov ecx, 8
        call _eq
        test eax, eax
        jz .chk_vcont
        or dword [r12 + t.RspCtx.features], t.RSP_FEAT_HWBREAK
        jmp .tok_lp

    .chk_vcont:
        mov r8, qword [rsp + 0]
        lea rdi, [r15 + r8]
        mov rsi, qword [rsp + 8]
        lea rdx, [s_tok_vcont]
        mov ecx, 15
        call _eq
        test eax, eax
        jz .chk_mproc
        or dword [r12 + t.RspCtx.features], t.RSP_FEAT_VCONT
        jmp .tok_lp

    .chk_mproc:
        mov r8, qword [rsp + 0]
        lea rdi, [r15 + r8]
        mov rsi, qword [rsp + 8]
        lea rdx, [s_tok_mproc]
        mov ecx, 13
        call _eq
        test eax, eax
        jz .chk_memmap
        or dword [r12 + t.RspCtx.features], t.RSP_FEAT_MULTIPROCESS
        jmp .tok_lp

    .chk_memmap:
        mov r8, qword [rsp + 0]
        lea rdi, [r15 + r8]
        mov rsi, qword [rsp + 8]
        lea rdx, [s_tok_memmap]
        mov ecx, 22
        call _eq
        test eax, eax
        jz .chk_nonstop
        or dword [r12 + t.RspCtx.features], t.RSP_FEAT_XFER_MEMMAP
        jmp .tok_lp

    .chk_nonstop:
        mov r8, qword [rsp + 0]
        lea rdi, [r15 + r8]
        mov rsi, qword [rsp + 8]
        lea rdx, [s_tok_nonstop]
        mov ecx, 9
        call _eq
        test eax, eax
        jz .chk_rstep
        or dword [r12 + t.RspCtx.features], t.RSP_FEAT_NONSTOP
        jmp .tok_lp

    .chk_rstep:
        mov r8, qword [rsp + 0]
        lea rdi, [r15 + r8]
        mov rsi, qword [rsp + 8]
        lea rdx, [s_tok_rstep]
        mov ecx, 12
        call _eq
        test eax, eax
        jz .chk_rcont
        or dword [r12 + t.RspCtx.features], t.RSP_FEAT_REV_STEP
        jmp .tok_lp

    .chk_rcont:
        mov r8, qword [rsp + 0]
        lea rdi, [r15 + r8]
        mov rsi, qword [rsp + 8]
        lea rdx, [s_tok_rcont]
        mov ecx, 16
        call _eq
        test eax, eax
        jz .tok_lp
        or dword [r12 + t.RspCtx.features], t.RSP_FEAT_REV_CONT
        jmp .tok_lp

    .qsupp_done:
        // 2. If QStartNoAckMode+ supported, enable it
        test dword [r12 + t.RspCtx.features], t.RSP_FEAT_NOACK
        jz .skip_noack
        mov rdi, r12
        lea rsi, [s_noack_cmd]
        mov edx, S_NOACK_LEN
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        cmp rax, 0
        jl .fail
        mov rdi, r12
        mov rsi, qword [r12 + t.RspCtx.pkt_buf]
        mov rdx, rax
        call _check_ok
        test rax, rax
        jnz .skip_noack
        mov dword [r12 + t.RspCtx.no_ack], 1

    .skip_noack:
        // 3. Query vCont?
        mov rdi, r12
        lea rsi, [s_vcont_q]
        mov edx, S_VCONT_Q_LEN
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        test rax, rax
        jl .fail
        // Parse "vCont;c;C;s;S;t..."
        mov r14, rax
        mov r15, qword [r12 + t.RspCtx.pkt_buf]
        cmp r14, 5
        jb .skip_vcont
        xor ebx, ebx
    .vc_lp:
        cmp rbx, r14
        jae .skip_vcont
        cmp byte [r15 + rbx], ';'
        jne .vc_next
        lea rax, [rbx + 1]
        cmp rax, r14
        jae .skip_vcont
        movzx ecx, byte [r15 + rax]
        cmp ecx, 'c'
        je .vc_c
        cmp ecx, 's'
        je .vc_s
        cmp ecx, 't'
        je .vc_t
        jmp .vc_next
    .vc_c:
        or dword [r12 + t.RspCtx.features], t.RSP_FEAT_VCONT_C
        jmp .vc_next
    .vc_s:
        or dword [r12 + t.RspCtx.features], t.RSP_FEAT_VCONT_S
        jmp .vc_next
    .vc_t:
        or dword [r12 + t.RspCtx.features], t.RSP_FEAT_VCONT_T
    .vc_next:
        inc rbx
        jmp .vc_lp

    .skip_vcont:
        // 4. Query '?' if stop_out != 0
        test r13, r13
        jz .ok
        mov rdi, r12
        mov rsi, r13
        call rsp_query_halt
        jmp .done
    .ok:
        xor eax, eax
    .fail:
    .done:
        add rsp, 16
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_read_all_regs(ctx=rdi, out_buf=rsi, out_cap=rdx, avail_bits=rcx)
    //   -> rax = decoded_bytes (>=0) or <0, rdx = unavailable_byte_count
    rsp_read_all_regs:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 16
        mov r12, rdi            // ctx
        mov r13, rsi            // out_buf
        mov r14, rdx            // out_cap
        mov rbx, rcx            // avail_bits
        mov byte [rsp], 'g'
        mov rdi, r12
        lea rsi, [rsp]
        mov edx, 1
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        test rax, rax
        jl .fail_zero_rdx
        je .unsup
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        cmp byte [r8], 'E'
        je .peer
        mov rcx, rax            // hex_len
        shr rax, 1
        cmp rax, r14
        ja .ovf
        mov rdi, r13
        mov rsi, rbx
        mov rdx, r8
        call proto.hex_decode_avail
        jmp .done
    .unsup:
        mov rax, t.RSP_ERR_UNSUPPORTED
        xor edx, edx
        jmp .done
    .peer:
        mov rax, t.RSP_ERR_PEER
        xor edx, edx
        jmp .done
    .ovf:
        mov rax, t.RSP_ERR_OVERFLOW
    .fail_zero_rdx:
        xor edx, edx
    .done:
        add rsp, 16
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_write_all_regs(ctx=rdi, data=rsi, data_len=rdx) -> rax = 0 or <0
    rsp_write_all_regs:
        push rbx
        push r12
        push r13
        mov r12, rdi
        // Build "G<hex>" inside pkt_buf temporarily, then exchange into pkt_buf
        mov eax, dword [r12 + t.RspCtx.pkt_cap]
        lea rcx, [rdx * 2 + 1]
        cmp rcx, rax
        ja .ovf
        mov r13, qword [r12 + t.RspCtx.pkt_buf]
        mov byte [r13], 'G'
        lea rdi, [r13 + 1]
        // rsi=data, rdx=data_len
        call proto.hex_encode
        inc rax                 // req_len = 1 + 2*data_len
        mov rdi, r12
        mov rsi, r13
        mov rdx, rax
        xor ecx, ecx
        mov r8, r13
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        cmp rax, 0
        jl .done
        mov rdi, r12
        mov rsi, r13
        mov rdx, rax
        call _check_ok
        jmp .done
    .ovf:
        mov rax, t.RSP_ERR_OVERFLOW
    .done:
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_read_reg(ctx=rdi, regnum=rsi, out_buf=rdx, out_cap=rcx)
    //   -> rax = decoded_bytes (>=0) or RSP_ERR_UNAVAIL / RSP_ERR_UNSUPPORTED / <0
    rsp_read_reg:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 32
        mov r12, rdi            // ctx
        mov r13, rdx            // out_buf
        mov r14, rcx            // out_cap
        mov byte [rsp], 'p'
        lea rdi, [rsp + 1]
        // rsi = regnum
        call proto.hex_fmt_u64
        inc rax                 // req_len
        mov rdi, r12
        lea rsi, [rsp]
        mov rdx, rax
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        test rax, rax
        jl .done
        je .unsup
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        cmp byte [r8], 'E'
        je .peer
        mov rcx, rax
        shr rax, 1
        cmp rax, r14
        ja .ovf
        mov rdi, r13
        xor esi, esi            // avail_bits = NULL
        mov rdx, r8
        call proto.hex_decode_avail
        test rax, rax
        jl .done
        // Unknown stays unknown: if ANY byte was 'xx', return RSP_ERR_UNAVAIL (never 0!)
        test rdx, rdx
        jnz .unavail
        jmp .done
    .unavail:
        mov rax, t.RSP_ERR_UNAVAIL
        jmp .done
    .unsup:
        mov rax, t.RSP_ERR_UNSUPPORTED
        jmp .done
    .peer:
        mov rax, t.RSP_ERR_PEER
        jmp .done
    .ovf:
        mov rax, t.RSP_ERR_OVERFLOW
    .done:
        add rsp, 32
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_read_regs_bulk(ctx=rdi, reqs=rsi, count=rdx, g_buf=rcx, g_len=r8)
    //   -> rax = number of registers read (>=0) or fatal transport error (<0)
    // Additive bulk register read:
    //   1. Extracts any register covered by g_buf (g_offset != UNKNOWN && g_offset + out_cap <= g_len) with 0 packets.
    //   2. For remaining registers:
    //      - If no_ack != 0: pipelines framed $p<hex>#<cs> packets in tx_buf in batched waves.
    //      - If no_ack == 0: issues sequential rsp_read_reg (safe for ACK-mode peers like qemu-aarch64).
    rsp_read_regs_bulk:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 88
        // [rsp+0..23]  24B scratch for "p<hex>"
        // [rsp+24]     count (u64)
        // [rsp+32]     g_buf (u64)
        // [rsp+40]     g_len (u64)
        // [rsp+48]     ok_cnt (u64)
        // [rsp+56]     pending_cnt (u64)
        // [rsp+64]     wave_start (u64)
        // [rsp+72]     wave_end (u64)
        // [rsp+80]     tx_pos (u64)
        mov r12, rdi            // ctx
        mov r13, rsi            // reqs
        mov qword [rsp + 24], rdx
        mov qword [rsp + 32], rcx
        mov qword [rsp + 40], r8
        mov qword [rsp + 48], 0
        mov qword [rsp + 56], 0

        // Pass 1: satisfy from g_buf where available
        xor ebx, ebx
    .bulk_p1:
        cmp rbx, qword [rsp + 24]
        jae .bulk_p1_done
        imul r14, rbx, t.RspRegReadReq.SIZE
        lea r14, [r13 + r14]
        mov dword [r14 + t.RspRegReadReq.out_len], t.RSP_ERR_UNAVAIL
        mov rax, qword [rsp + 32]
        test rax, rax
        jz .bulk_p1_pend
        mov r8d, dword [r14 + t.RspRegReadReq.g_offset]
        cmp r8d, t.RSP_REG_GOFF_UNKNOWN
        je .bulk_p1_pend
        mov r9d, dword [r14 + t.RspRegReadReq.out_cap]
        lea rcx, [r8 + r9]
        cmp rcx, qword [rsp + 40]
        ja .bulk_p1_pend
        // Copy directly from g_buf + g_offset
        mov rdi, qword [r14 + t.RspRegReadReq.out_buf]
        lea rsi, [rax + r8]
        mov rdx, r9
        call mem.copy
        mov eax, dword [r14 + t.RspRegReadReq.out_cap]
        mov dword [r14 + t.RspRegReadReq.out_len], eax
        inc qword [rsp + 48]
        jmp .bulk_p1_nx
    .bulk_p1_pend:
        inc qword [rsp + 56]
    .bulk_p1_nx:
        inc rbx
        jmp .bulk_p1

    .bulk_p1_done:
        cmp qword [rsp + 56], 0
        je .bulk_ret_ok

        // Pass 2: fetch remaining registers via 'p' packets
        cmp dword [r12 + t.RspCtx.no_ack], 0
        jne .bulk_pipe

        // ACK-mode sequential path
        xor ebx, ebx
    .bulk_seq:
        cmp rbx, qword [rsp + 24]
        jae .bulk_ret_ok
        imul r14, rbx, t.RspRegReadReq.SIZE
        lea r14, [r13 + r14]
        cmp dword [r14 + t.RspRegReadReq.out_len], 0
        jge .bulk_seq_nx
        mov rdi, r12
        mov esi, dword [r14 + t.RspRegReadReq.regnum]
        mov rdx, qword [r14 + t.RspRegReadReq.out_buf]
        mov ecx, dword [r14 + t.RspRegReadReq.out_cap]
        call rsp_read_reg
        mov dword [r14 + t.RspRegReadReq.out_len], eax
        test rax, rax
        jns .bulk_seq_ok
        cmp rax, t.RSP_ERR_IO
        je .bulk_done
        cmp rax, t.RSP_ERR_EOF
        je .bulk_done
        jmp .bulk_seq_nx
    .bulk_seq_ok:
        inc qword [rsp + 48]
    .bulk_seq_nx:
        inc rbx
        jmp .bulk_seq

        // NoAckMode pipelined wave path
    .bulk_pipe:
        xor ebx, ebx            // cursor
    .bulk_wave:
        cmp rbx, qword [rsp + 24]
        jae .bulk_ret_ok
        mov qword [rsp + 64], rbx   // wave_start
        mov qword [rsp + 80], 0     // tx_pos
        xor ebp, ebp                // wave_pkt_cnt
    .bulk_pack:
        cmp rbx, qword [rsp + 24]
        jae .bulk_send
        cmp ebp, 64
        jae .bulk_send
        imul r14, rbx, t.RspRegReadReq.SIZE
        lea r14, [r13 + r14]
        cmp dword [r14 + t.RspRegReadReq.out_len], 0
        jge .bulk_pack_skip

        mov byte [rsp + 0], 'p'
        lea rdi, [rsp + 1]
        mov esi, dword [r14 + t.RspRegReadReq.regnum]
        call proto.hex_fmt_u64
        inc rax                     // req_len

        mov r9, qword [rsp + 80]    // tx_pos
        mov r10d, dword [r12 + t.RspCtx.tx_cap]
        sub r10, r9
        mov rdi, qword [r12 + t.RspCtx.tx_buf]
        add rdi, r9
        mov rsi, r10
        lea rdx, [rsp + 0]
        mov rcx, rax
        xor r8d, r8d
        call proto.frame_packet
        test rax, rax
        js .bulk_pack_full
        add qword [rsp + 80], rax
        inc ebp
    .bulk_pack_skip:
        inc rbx
        jmp .bulk_pack

    .bulk_pack_full:
        test ebp, ebp
        jnz .bulk_send
        mov rax, t.RSP_ERR_OVERFLOW
        jmp .bulk_done

    .bulk_send:
        mov qword [rsp + 72], rbx   // wave_end
        test ebp, ebp
        jz .bulk_wave
        mov rdi, r12
        mov rsi, qword [r12 + t.RspCtx.tx_buf]
        mov rdx, qword [rsp + 80]
        call proto.write_all
        test rax, rax
        js .bulk_done

        // Receive replies in order for wave_start..wave_end-1
        mov r15, qword [rsp + 64]
    .bulk_recv:
        cmp r15, qword [rsp + 72]
        jae .bulk_wave
        imul r14, r15, t.RspRegReadReq.SIZE
        lea r14, [r13 + r14]
        cmp dword [r14 + t.RspRegReadReq.out_len], 0
        jge .bulk_recv_nx

        mov rdi, r12
        mov rsi, qword [r12 + t.RspCtx.pkt_buf]
        mov edx, dword [r12 + t.RspCtx.pkt_cap]
        call proto.recv_packet
        test rax, rax
        js .bulk_done
        je .bulk_r_unsup
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        cmp byte [r8], 'E'
        je .bulk_r_peer
        mov rcx, rax
        shr rax, 1
        mov edx, dword [r14 + t.RspRegReadReq.out_cap]
        cmp rax, rdx
        ja .bulk_r_ovf
        mov rdi, qword [r14 + t.RspRegReadReq.out_buf]
        xor esi, esi
        mov rdx, r8
        call proto.hex_decode_avail
        test rax, rax
        js .bulk_r_store
        test rdx, rdx
        jnz .bulk_r_unavail
        inc qword [rsp + 48]
        jmp .bulk_r_store
    .bulk_r_unavail:
        mov eax, t.RSP_ERR_UNAVAIL
        jmp .bulk_r_store
    .bulk_r_unsup:
        mov eax, t.RSP_ERR_UNSUPPORTED
        jmp .bulk_r_store
    .bulk_r_peer:
        mov eax, t.RSP_ERR_PEER
        jmp .bulk_r_store
    .bulk_r_ovf:
        mov eax, t.RSP_ERR_OVERFLOW
    .bulk_r_store:
        mov dword [r14 + t.RspRegReadReq.out_len], eax
    .bulk_recv_nx:
        inc r15
        jmp .bulk_recv

    .bulk_ret_ok:
        mov rax, qword [rsp + 48]
    .bulk_done:
        add rsp, 88
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // rsp_write_reg(ctx=rdi, regnum=rsi, data=rdx, data_len=rcx) -> rax = 0 or <0
    rsp_write_reg:
        push rbx
        push r12
        push r13
        push r14
        mov r12, rdi            // ctx
        mov r13, rdx            // data
        mov r14, rcx            // data_len
        // Build "P<hex_regnum>=<hex_val>" in pkt_buf
        mov eax, dword [r12 + t.RspCtx.pkt_cap]
        lea r8, [r14 * 2 + 24]
        cmp r8, rax
        ja .ovf
        mov rbx, qword [r12 + t.RspCtx.pkt_buf]
        mov byte [rbx], 'P'
        lea rdi, [rbx + 1]
        // rsi = regnum
        call proto.hex_fmt_u64
        lea r8, [rax + 1]
        mov byte [rbx + r8], '='
        inc r8
        push r8
        lea rdi, [rbx + r8]
        mov rsi, r13
        mov rdx, r14
        call proto.hex_encode
        pop r8
        add r8, rax
        mov rdi, r12
        mov rsi, rbx
        mov rdx, r8
        xor ecx, ecx
        mov r8, rbx
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        cmp rax, 0
        jl .done
        mov rdi, r12
        mov rsi, rbx
        mov rdx, rax
        call _check_ok
        jmp .done
    .ovf:
        mov rax, t.RSP_ERR_OVERFLOW
    .done:
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_read_mem(ctx=rdi, addr=rsi, len=rdx, out_buf=rcx) -> rax = bytes_read (>=0) or <0
    rsp_read_mem:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 64             // [rsp+0..47] = req_buf, [rsp+48] = total_read
        mov r12, rdi            // ctx
        mov r13, rsi            // cur_addr
        mov r14, rdx            // rem_len
        mov r15, rcx            // out_ptr
        mov qword [rsp + 48], 0

    .chunk_lp:
        test r14, r14
        jz .done_ok
        // max_chunk = min(rem_len, (packet_size - 16) / 2, (pkt_cap - 16) / 2)
        mov eax, dword [r12 + t.RspCtx.packet_size]
        cmp eax, 64
        jae .ps1
        mov eax, 64
    .ps1:
        sub eax, 16
        shr eax, 1
        mov ecx, dword [r12 + t.RspCtx.pkt_cap]
        sub ecx, 16
        shr ecx, 1
        cmp eax, ecx
        jbe .ps2
        mov eax, ecx
    .ps2:
        mov rbx, r14
        cmp rbx, rax
        jbe .ps3
        mov rbx, rax
    .ps3:
        // Build "m<hex_addr>,<hex_len>"
        mov byte [rsp], 'm'
        lea rdi, [rsp + 1]
        mov rsi, r13
        call proto.hex_fmt_u64
        lea r8, [rax + 1]
        mov byte [rsp + r8], ','
        inc r8
        push r8
        lea rdi, [rsp + 8 + r8]
        mov rsi, rbx
        call proto.hex_fmt_u64
        pop r8
        add r8, rax

        mov rdi, r12
        lea rsi, [rsp]
        mov rdx, r8
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        test rax, rax
        jl .fail
        je .unsup
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        cmp byte [r8], 'E'
        je .peer
        mov rdi, r15
        mov rsi, r8
        mov rdx, rax
        call proto.hex_decode
        test rax, rax
        jl .fail
        cmp rax, rbx
        ja .proto
        add r13, rax
        add r15, rax
        sub r14, rax
        add qword [rsp + 48], rax
        // If peer returned fewer bytes than requested (short read at page boundary), stop cleanly
        cmp rax, rbx
        jb .done_ok
        jmp .chunk_lp

    .done_ok:
        mov rax, qword [rsp + 48]
        jmp .done
    .unsup:
        mov rax, t.RSP_ERR_UNSUPPORTED
        jmp .done
    .peer:
        mov rax, t.RSP_ERR_PEER
        jmp .done
    .proto:
        mov rax, t.RSP_ERR_PROTO
    .fail:
    .done:
        add rsp, 64
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_write_mem(ctx=rdi, addr=rsi, data=rdx, len=rcx) -> rax = 0 or <0
    rsp_write_mem:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 16
        mov r12, rdi            // ctx
        mov r13, rsi            // cur_addr
        mov r14, rdx            // data_ptr
        mov r15, rcx            // rem_len

    .chunk_lp:
        test r15, r15
        jz .ok
        // max_chunk = min(rem_len, (packet_size - 48) / 2, (pkt_cap - 48) / 2)
        mov eax, dword [r12 + t.RspCtx.packet_size]
        cmp eax, 80
        jae .p1
        mov eax, 80
    .p1:
        sub eax, 48
        shr eax, 1
        mov ecx, dword [r12 + t.RspCtx.pkt_cap]
        sub ecx, 48
        shr ecx, 1
        cmp eax, ecx
        jbe .p2
        mov eax, ecx
    .p2:
        mov rbx, r15
        cmp rbx, rax
        jbe .p3
        mov rbx, rax
    .p3:
        // Build "M<hex_addr>,<hex_len>:<hex_data>" in pkt_buf
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov qword [rsp], r8
        mov byte [r8], 'M'
        lea rdi, [r8 + 1]
        mov rsi, r13
        call proto.hex_fmt_u64
        lea r9, [rax + 1]
        mov r8, qword [rsp]
        mov byte [r8 + r9], ','
        inc r9
        mov qword [rsp + 8], r9
        lea rdi, [r8 + r9]
        mov rsi, rbx
        call proto.hex_fmt_u64
        mov r9, qword [rsp + 8]
        add r9, rax
        mov r8, qword [rsp]
        mov byte [r8 + r9], ':'
        inc r9
        mov qword [rsp + 8], r9
        lea rdi, [r8 + r9]
        mov rsi, r14
        mov rdx, rbx
        call proto.hex_encode
        mov r9, qword [rsp + 8]
        add r9, rax

        mov rdi, r12
        mov rsi, qword [rsp]
        mov rdx, r9
        xor ecx, ecx
        mov r8, rsi
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        cmp rax, 0
        jl .fail
        mov rdi, r12
        mov rsi, qword [rsp]
        mov rdx, rax
        call _check_ok
        test rax, rax
        jl .fail

        add r13, rbx
        add r14, rbx
        sub r15, rbx
        jmp .chunk_lp
    .ok:
        xor eax, eax
    .fail:
        add rsp, 16
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_write_mem_bin(ctx=rdi, addr=rsi, data=rdx, len=rcx) -> rax = 0 or RSP_ERR_UNSUPPORTED / <0
    // Uses binary 'X<addr>,<len>:<escaped_raw>' packet.
    rsp_write_mem_bin:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 16
        mov r12, rdi
        mov r13, rsi
        mov r14, rdx
        mov r15, rcx

    .chunk_lp:
        // Allow zero-length probe X<addr>,0: as well
        mov eax, dword [r12 + t.RspCtx.packet_size]
        cmp eax, 80
        jae .p1
        mov eax, 80
    .p1:
        sub eax, 48
        shr eax, 1              // conservative for worst-case 2x binary escaping
        mov ecx, dword [r12 + t.RspCtx.pkt_cap]
        sub ecx, 48
        cmp eax, ecx
        jbe .p2
        mov eax, ecx
    .p2:
        mov rbx, r15
        cmp rbx, rax
        jbe .p3
        mov rbx, rax
    .p3:
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov qword [rsp], r8
        mov byte [r8], 'X'
        lea rdi, [r8 + 1]
        mov rsi, r13
        call proto.hex_fmt_u64
        lea r9, [rax + 1]
        mov r8, qword [rsp]
        mov byte [r8 + r9], ','
        inc r9
        mov qword [rsp + 8], r9
        lea rdi, [r8 + r9]
        mov rsi, rbx
        call proto.hex_fmt_u64
        mov r9, qword [rsp + 8]
        add r9, rax
        mov r8, qword [rsp]
        mov byte [r8 + r9], ':'
        inc r9
        mov qword [rsp + 8], r9
        lea rdi, [r8 + r9]
        mov rsi, r14
        mov rdx, rbx
        call mem.copy
        mov r9, qword [rsp + 8]
        add r9, rbx

        mov rdi, r12
        mov rsi, qword [rsp]
        mov rdx, r9
        mov ecx, 1              // binary_escape = 1!
        mov r8, rsi
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        cmp rax, 0
        jl .fail
        mov rdi, r12
        mov rsi, qword [rsp]
        mov rdx, rax
        call _check_ok
        test rax, rax
        jl .fail

        add r13, rbx
        add r14, rbx
        sub r15, rbx
        test r15, r15
        jnz .chunk_lp
        xor eax, eax
    .fail:
        add rsp, 16
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_continue(ctx=rdi, stop_out=rsi) -> rax = 0 or <0
    rsp_continue:
        push rbx
        push r12
        sub rsp, 16
        mov r12, rdi
        mov rbx, rsi
        mov dword [r12 + t.RspCtx.state], t.RSP_STATE_RUNNING
        test dword [r12 + t.RspCtx.features], t.RSP_FEAT_VCONT_C
        jz .legacy_c
        mov rdi, r12
        lea rsi, [s_vcont_c]
        mov edx, 7
        xor ecx, ecx
        call proto.send_packet
        jmp .wait
    .legacy_c:
        mov byte [rsp], 'c'
        mov rdi, r12
        lea rsi, [rsp]
        mov edx, 1
        xor ecx, ecx
        call proto.send_packet
    .wait:
        cmp rax, 0
        jl .done
        mov rdi, r12
        mov rsi, rbx
        call rsp_recv_stop
    .done:
        add rsp, 16
        pop r12
        pop rbx
        ret

    // rsp_step(ctx=rdi, stop_out=rsi) -> rax = 0 or <0
    rsp_step:
        push rbx
        push r12
        sub rsp, 16
        mov r12, rdi
        mov rbx, rsi
        mov dword [r12 + t.RspCtx.state], t.RSP_STATE_RUNNING
        test dword [r12 + t.RspCtx.features], t.RSP_FEAT_VCONT_S
        jz .legacy_s
        mov rdi, r12
        lea rsi, [s_vcont_s]
        mov edx, 7
        xor ecx, ecx
        call proto.send_packet
        jmp .wait
    .legacy_s:
        mov byte [rsp], 's'
        mov rdi, r12
        lea rsi, [rsp]
        mov edx, 1
        xor ecx, ecx
        call proto.send_packet
    .wait:
        cmp rax, 0
        jl .done
        mov rdi, r12
        mov rsi, rbx
        call rsp_recv_stop
    .done:
        add rsp, 16
        pop r12
        pop rbx
        ret

    // rsp_set_nonstop(ctx=rdi, enable=rsi) -> rax = 0 or <0
    // Sends QNonStop:1 or QNonStop:0.
    rsp_set_nonstop:
        push rbx
        push r12
        mov r12, rdi
        mov rbx, rsi
        test rbx, rbx
        jz .ns_off
        lea rsi, [s_nonstop_on]
        jmp .ns_send
    .ns_off:
        lea rsi, [s_nonstop_off]
    .ns_send:
        mov rdi, r12
        mov edx, S_NONSTOP_LEN
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        test rax, rax
        jl .ns_done
        mov rdi, r12
        mov rsi, qword [r12 + t.RspCtx.pkt_buf]
        mov rdx, rax
        call _check_ok
        test rax, rax
        jnz .ns_done
        xor ecx, ecx
        test rbx, rbx
        setnz cl
        mov dword [r12 + t.RspCtx.nonstop], ecx
    .ns_done:
        pop r12
        pop rbx
        ret

    // rsp_ack_vstopped(ctx=rdi) -> rax = 0 or <0
    // Sends vStopped to acknowledge an async %Stop notification in QNonStop mode.
    rsp_ack_vstopped:
        push r12
        mov r12, rdi
        mov rdi, r12
        lea rsi, [s_vstopped]
        mov edx, S_VSTOPPED_LEN
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        test rax, rax
        js .vs_done
        xor eax, eax
    .vs_done:
        pop r12
        ret

    // rsp_reverse_step(ctx=rdi, stop_out=rsi) -> rax = 0 or <0
    // Sends 'bs' (reverse single-step, e.g. QEMU rr=replay).
    rsp_reverse_step:
        push rbx
        push r12
        mov r12, rdi
        mov rbx, rsi
        mov dword [r12 + t.RspCtx.state], t.RSP_STATE_RUNNING
        mov rdi, r12
        lea rsi, [s_rev_step]
        mov edx, 2
        xor ecx, ecx
        call proto.send_packet
        test rax, rax
        jl .rs_done
        mov rdi, r12
        mov rsi, rbx
        call rsp_recv_stop
    .rs_done:
        pop r12
        pop rbx
        ret

    // rsp_reverse_continue(ctx=rdi, stop_out=rsi) -> rax = 0 or <0
    // Sends 'bc' (reverse continue, e.g. QEMU rr=replay).
    rsp_reverse_continue:
        push rbx
        push r12
        mov r12, rdi
        mov rbx, rsi
        mov dword [r12 + t.RspCtx.state], t.RSP_STATE_RUNNING
        mov rdi, r12
        lea rsi, [s_rev_cont]
        mov edx, 2
        xor ecx, ecx
        call proto.send_packet
        test rax, rax
        jl .rc_done
        mov rdi, r12
        mov rsi, rbx
        call rsp_recv_stop
    .rc_done:
        pop r12
        pop rbx
        ret

    // rsp_vcont(ctx=rdi, act_ptr=rsi, act_len=rdx, stop_out=rcx) -> rax = 0 or <0
    rsp_vcont:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 80
        mov r12, rdi            // ctx
        mov r14, rsi            // act_ptr
        mov rbx, rdx            // act_len
        mov r13, rcx            // stop_out
        cmp rbx, 64
        ja .inval2
        lea rdi, [rsp]
        lea rsi, [s_vcont_pfx]
        mov edx, 6
        call mem.copy
        lea rdi, [rsp + 6]
        mov rsi, r14
        mov rdx, rbx
        call mem.copy
        mov dword [r12 + t.RspCtx.state], t.RSP_STATE_RUNNING
        mov rdi, r12
        lea rsi, [rsp]
        lea rdx, [rbx + 6]
        xor ecx, ecx
        call proto.send_packet
        cmp rax, 0
        jl .done2
        mov rdi, r12
        mov rsi, r13
        call rsp_recv_stop
        jmp .done2
    .inval2:
        mov rax, t.RSP_ERR_INVAL
    .done2:
        add rsp, 80
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // Internal helper: _bp_op(ctx=rdi, cmd_ch=rsi, bp_type=rdx, addr=rcx, kind=r8)
    _bp_op:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 64
        mov r12, rdi
        mov r13, rcx            // addr
        mov r14, r8             // kind
        cmp rdx, 4
        ja .inval
        mov byte [rsp], sil     // 'Z' or 'z'
        add dl, '0'
        mov byte [rsp + 1], dl
        mov byte [rsp + 2], ','
        lea rdi, [rsp + 3]
        mov rsi, r13
        call proto.hex_fmt_u64
        lea rbx, [rax + 3]
        mov byte [rsp + rbx], ','
        inc rbx
        lea rdi, [rsp + rbx]
        mov rsi, r14
        call proto.hex_fmt_u64
        add rbx, rax
        mov rdi, r12
        lea rsi, [rsp]
        mov rdx, rbx
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        cmp rax, 0
        jl .done
        mov rdi, r12
        mov rsi, qword [r12 + t.RspCtx.pkt_buf]
        mov rdx, rax
        call _check_ok
        jmp .done
    .inval:
        mov rax, t.RSP_ERR_INVAL
    .done:
        add rsp, 64
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_insert_bp(ctx=rdi, bp_type=rsi, addr=rdx, kind=rcx) -> rax = 0 or <0
    rsp_insert_bp:
        mov r8, rcx
        mov rcx, rdx
        mov rdx, rsi
        mov esi, 'Z'
        jmp _bp_op

    // rsp_remove_bp(ctx=rdi, bp_type=rsi, addr=rdx, kind=rcx) -> rax = 0 or <0
    rsp_remove_bp:
        mov r8, rcx
        mov rcx, rdx
        mov rdx, rsi
        mov esi, 'z'
        jmp _bp_op

    // rsp_set_thread(ctx=rdi, op_char=rsi, tid=rdx) -> rax = 0 or <0
    rsp_set_thread:
        push rbx
        push r12
        sub rsp, 32
        mov r12, rdi
        mov byte [rsp], 'H'
        mov byte [rsp + 1], sil
        cmp rdx, -1
        je .neg1
        lea rdi, [rsp + 2]
        mov rsi, rdx
        call proto.hex_fmt_u64
        lea rbx, [rax + 2]
        jmp .send
    .neg1:
        mov byte [rsp + 2], '-'
        mov byte [rsp + 3], '1'
        mov ebx, 4
    .send:
        mov rdi, r12
        lea rsi, [rsp]
        mov rdx, rbx
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        cmp rax, 0
        jl .done
        mov rdi, r12
        mov rsi, qword [r12 + t.RspCtx.pkt_buf]
        mov rdx, rax
        call _check_ok
    .done:
        add rsp, 32
        pop r12
        pop rbx
        ret

    // rsp_list_threads(ctx=rdi, tid_out=rsi, max_tids=rdx) -> rax = count (>=0) or <0
    // Sends qfThreadInfo, then qsThreadInfo until 'l'. Writes i32 tids into tid_out.
    rsp_list_threads:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 16
        mov r12, rdi            // ctx
        mov r13, rsi            // tid_out (i32[])
        mov r14, rdx            // max_tids
        xor r15d, r15d          // count = 0
        mov dword [rsp], 1      // first = 1

    .query_lp:
        mov rdi, r12
        cmp dword [rsp], 0
        je .use_qs
        lea rsi, [s_qfthread]
        mov dword [rsp], 0
        jmp .do_ex
    .use_qs:
        lea rsi, [s_qsthread]
    .do_ex:
        mov edx, 12
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        test rax, rax
        jl .fail
        je .unsup
        mov rbx, qword [r12 + t.RspCtx.pkt_buf]
        cmp byte [rbx], 'l'
        je .done_ok
        cmp byte [rbx], 'm'
        jne .done_ok
        // Parse comma-separated tids at rbx[1..rax-1]
        mov qword [rsp + 8], rax // pkt_len
        mov r8d, 1              // pos = 1
    .tid_lp:
        cmp r8, qword [rsp + 8]
        jae .query_lp
        mov r9, r8              // start
    .tid_scan:
        cmp r8, qword [rsp + 8]
        jae .tid_end
        cmp byte [rbx + r8], ','
        je .tid_end
        inc r8
        jmp .tid_scan
    .tid_end:
        mov r10, r8
        sub r10, r9             // len
        cmp r8, qword [rsp + 8]
        jae .tid_noinc
        inc r8
    .tid_noinc:
        push r8
        lea rdi, [rbx + r9]
        mov rsi, r10
        call _parse_tid
        pop r8
        cmp r15, r14
        jae .tid_lp
        mov dword [r13 + r15 * 4], eax
        inc r15
        jmp .tid_lp

    .done_ok:
        mov rax, r15
        jmp .done
    .unsup:
        mov rax, t.RSP_ERR_UNSUPPORTED
    .fail:
    .done:
        add rsp, 16
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_rcmd(ctx=rdi, cmd_ptr=rsi, cmd_len=rdx, out_buf=rcx, out_cap=r8)
    //   -> rax = decoded_out_len (>=0) or <0
    // Sends qRcmd,<hex_cmd>, collects O<hex> replies until OK (or single hex reply).
    rsp_rcmd:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 16
        mov r12, rdi            // ctx
        mov r13, rcx            // out_buf
        mov r14, r8             // out_cap
        xor r15d, r15d          // out_len = 0

        // Build "qRcmd,<hex_cmd>" in pkt_buf
        mov eax, dword [r12 + t.RspCtx.pkt_cap]
        lea r9, [rdx * 2 + 8]
        cmp r9, rax
        ja .ovf
        mov rbx, qword [r12 + t.RspCtx.pkt_buf]
        push rsi
        push rdx
        mov rdi, rbx
        lea rsi, [s_qrcmd_pfx]
        mov edx, 6
        call mem.copy
        pop rdx
        pop rsi
        lea rdi, [rbx + 6]
        call proto.hex_encode
        add rax, 6

        mov rdi, r12
        mov rsi, rbx
        mov rdx, rax
        xor ecx, ecx
        call proto.send_packet
        cmp rax, 0
        jl .fail

    .resp_lp:
        mov rdi, r12
        mov rsi, rbx
        mov edx, dword [r12 + t.RspCtx.pkt_cap]
        call proto.recv_packet
        test rax, rax
        jl .fail
        je .unsup
        // Check "OK"
        cmp rax, 2
        jne .chk_e
        cmp byte [rbx], 'O'
        jne .chk_e
        cmp byte [rbx + 1], 'K'
        je .done_ok
    .chk_e:
        cmp byte [rbx], 'E'
        je .peer
        // Check 'O<hex>' streaming chunk
        cmp byte [rbx], 'O'
        jne .single_hex
        lea rdx, [rax - 1]
        mov rcx, rdx
        shr rcx, 1
        lea r8, [r15 + rcx]
        cmp r8, r14
        ja .resp_lp             // truncate cleanly if caller buf full, keep draining until OK
        lea rdi, [r13 + r15]
        lea rsi, [rbx + 1]
        call proto.hex_decode
        cmp rax, 0
        jl .resp_lp
        add r15, rax
        jmp .resp_lp
    .single_hex:
        // Direct hex output reply (no OK follows)
        mov rcx, rax
        shr rcx, 1
        cmp rcx, r14
        ja .done_ok
        lea rdi, [r13 + r15]
        mov rsi, rbx
        mov rdx, rax
        call proto.hex_decode
        test rax, rax
        jl .done_ok
        add r15, rax
    .done_ok:
        mov rax, r15
        jmp .done
    .unsup:
        mov rax, t.RSP_ERR_UNSUPPORTED
        jmp .done
    .peer:
        mov rax, t.RSP_ERR_PEER
        jmp .done
    .ovf:
        mov rax, t.RSP_ERR_OVERFLOW
    .fail:
    .done:
        add rsp, 16
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_detach(ctx=rdi) -> rax = 0 or <0
    // In multiprocess+ mode, sends "D;<hex_pid>" (GDB RSP spec); otherwise sends "D".
    rsp_detach:
        push rbx
        push r12
        sub rsp, 32
        mov r12, rdi
        mov byte [rsp], 'D'
        mov ebx, 1
        test dword [r12 + t.RspCtx.features], t.RSP_FEAT_MULTIPROCESS
        jz .send
        mov byte [rsp + 1], ';'
        mov eax, dword [r12 + t.RspCtx.cur_pid]
        cmp eax, 0
        jg .have_pid
        mov eax, 1
    .have_pid:
        lea rdi, [rsp + 2]
        mov esi, eax
        call proto.hex_fmt_u64
        lea rbx, [rax + 2]
    .send:
        mov rdi, r12
        lea rsi, [rsp]
        mov rdx, rbx
        xor ecx, ecx
        mov r8, qword [r12 + t.RspCtx.pkt_buf]
        mov r9d, dword [r12 + t.RspCtx.pkt_cap]
        call proto.exchange
        cmp rax, 0
        jl .done
        mov rdi, r12
        mov rsi, qword [r12 + t.RspCtx.pkt_buf]
        mov rdx, rax
        call _check_ok
        mov dword [r12 + t.RspCtx.state], t.RSP_STATE_NONE
    .done:
        add rsp, 32
        pop r12
        pop rbx
        ret

    // rsp_kill(ctx=rdi) -> rax = 0 or <0
    rsp_kill:
        push r12
        sub rsp, 16
        mov r12, rdi
        mov byte [rsp], 'k'
        mov rdi, r12
        lea rsi, [rsp]
        mov edx, 1
        xor ecx, ecx
        call proto.send_packet
        mov dword [r12 + t.RspCtx.state], t.RSP_STATE_EXITED
        add rsp, 16
        pop r12
        ret

    // rsp_interrupt(ctx=rdi, stop_out=rsi) -> rax = 0 or <0
    rsp_interrupt:
        push rbx
        push r12
        mov r12, rdi
        mov rbx, rsi
        call proto.send_interrupt
        cmp rax, 0
        jl .done
        test rbx, rbx
        jz .done
        mov rdi, r12
        mov rsi, rbx
        call rsp_recv_stop
    .done:
        pop r12
        pop rbx
        ret
end
end
