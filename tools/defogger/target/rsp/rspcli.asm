// tools/defogger/target/rsp/rspcli.asm — Standalone native x86-64 CLI driver for the kdb RSP client
// Pure Sapphire assembly, W^X ELF64 executable, zero libc.
// Usage: rspcli (--tcp <port> | --unix <path>) [--transcript <file>] [-e|-ex <cmd>]...
// Commands: describe, regs, reg <name|num>, setreg <name|num> <hex>,
//           mem <addr> <len>, wmem <addr> <hexbytes>, wmemx <addr> <hexbytes>,
//           break/unbreak/hbreak/unhbreak <addr> [kind],
//           watch/unwatch/rwatch/unrwatch/awatch/unawatch <addr> <len>,
//           step, cont, threads, monitor <cmd>, interrupt, detach, kill

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/fmt.hydro" as fmt

import "defogger/target/rsp/types.asm" as t
import "defogger/target/rsp/proto.asm" as proto
import "defogger/target/rsp/xml.asm" as xml
import "defogger/target/rsp/client.asm" as rcli
import "defogger/target/rsp/transport_linux.asm" as tr

MAX_BATCH     = 64
MAX_REGS      = 4096
STR_POOL_CAP  = 131072
XML_SCRATCH   = 524288
RX_BUF_CAP    = 8192
PKT_BUF_CAP   = 32768
TX_BUF_CAP    = 32768
MEM_BUF_CAP   = 8192

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

// ---- Local Contracts ----
contract io_write
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 16
    stack_net 0
end
contract io_cstr
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end
contract io_nl
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end
contract io_hex64
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end
contract io_dec64
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 104
    stack_net 0
end
contract parse_num_span
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8, flags
    stack_max 32
    stack_net 0
end
contract print_stop
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end
contract _next_tok
    inputs    rdi, rsi, rdx
    outputs   rax, rdx, rcx
    clobbers  r8, flags
    stack_max 0
    stack_net 0
end
contract _span_cstr_eq
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end
contract _default_bp_kind
    inputs    none
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end
contract _resolve_reg
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end
contract exec_cmd
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2048
    stack_net 0
end

// ---- Entry Point ----
_start:
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv
    and rsp, -16

    mov dword [g_mode], 0           // 1=tcp, 2=unix
    mov qword [g_port], 0
    mov qword [g_unix_path], 0
    mov qword [g_transcript], 0
    mov dword [g_batch_cnt], 0
    mov dword [g_log_fd], -1
    mov dword [g_has_xml], 0

    // Parse CLI args
    mov ebx, 1
.arg_lp:
    cmp rbx, r12
    jae .args_done
    mov r15, qword [r13 + rbx * 8]

    mov rdi, r15
    lea rsi, [s_opt_tcp]
    call str.eq
    test rax, rax
    jnz .opt_tcp

    mov rdi, r15
    lea rsi, [s_opt_unix]
    call str.eq
    test rax, rax
    jnz .opt_unix

    mov rdi, r15
    lea rsi, [s_opt_tr]
    call str.eq
    test rax, rax
    jnz .opt_tr

	mov rdi, r15
	lea rsi, [s_opt_e]
	call str.eq
	test rax, rax
	jnz .opt_ex

    mov rdi, r15
    lea rsi, [s_opt_ex]
    call str.eq
    test rax, rax
    jnz .opt_ex

    inc rbx
    jmp .arg_lp

.opt_tcp:
    inc rbx
    cmp rbx, r12
    jae .usage_err
    mov rdi, qword [r13 + rbx * 8]
    call str.len
    mov rdi, qword [r13 + rbx * 8]
    mov rsi, rax
    call parse_num_span
    test edx, edx
    jz .usage_err
    mov dword [g_mode], 1
    mov qword [g_port], rax
    inc rbx
    jmp .arg_lp

.opt_unix:
    inc rbx
    cmp rbx, r12
    jae .usage_err
    mov rax, qword [r13 + rbx * 8]
    mov dword [g_mode], 2
    mov qword [g_unix_path], rax
    inc rbx
    jmp .arg_lp

.opt_tr:
    inc rbx
    cmp rbx, r12
    jae .usage_err
    mov rax, qword [r13 + rbx * 8]
    mov qword [g_transcript], rax
    inc rbx
    jmp .arg_lp

.opt_ex:
    inc rbx
    cmp rbx, r12
    jae .usage_err
    mov eax, dword [g_batch_cnt]
    cmp eax, MAX_BATCH
    jae .usage_err
    mov rcx, qword [r13 + rbx * 8]
    lea rdx, [g_batch_ptrs]
    mov qword [rdx + rax * 8], rcx
    inc eax
    mov dword [g_batch_cnt], eax
    inc rbx
    jmp .arg_lp

.args_done:
    cmp dword [g_mode], 0
    je .usage_err

    // Connect transport
    lea rdi, [g_vt]
    call tr.init_vtable

    cmp dword [g_mode], 1
    je .conn_tcp
    lea rdi, [g_tr]
    mov rsi, qword [g_unix_path]
    call tr.connect_unix
    jmp .conn_chk
.conn_tcp:
    lea rdi, [g_tr]
    mov esi, dword [g_port]
    call tr.connect_tcp_loopback
.conn_chk:
    cmp rax, 0
    jl .conn_fail

    // Optional transcript log
    mov rsi, qword [g_transcript]
    test rsi, rsi
    jz .no_tr
    mov edi, sys.AT_FDCWD
    mov edx, sys.O_WRCREAT | sys.O_CLOEXEC
    mov ecx, 0x1A4                  // 0644
    call linux.openat
    cmp rax, 0
    jl .no_tr
    mov dword [g_log_fd], eax
    lea rdi, [g_tr]
    mov esi, eax
    call tr.set_log_fd
.no_tr:

    // Initialize RspCtx
    lea rdi, [g_ctx]
    lea rsi, [g_vt]
    lea rdx, [g_tr]
    call rcli.init

    lea rdi, [g_ctx]
    lea rsi, [g_rx_buf]
    mov edx, RX_BUF_CAP
    lea rcx, [g_pkt_buf]
    mov r8d, PKT_BUF_CAP
    call rcli.set_rx_pkt

    lea rdi, [g_ctx]
    lea rsi, [g_tx_buf]
    mov edx, TX_BUF_CAP
    call rcli.set_tx

    // Initialize register table
    lea rdi, [g_regtab]
    lea rsi, [g_regs]
    mov edx, MAX_REGS
    lea rcx, [g_str_pool]
    mov r8d, STR_POOL_CAP
    call xml.regtab_init

    // Handshake: qSupported, QStartNoAckMode, vCont?, '?'
    lea rdi, [g_ctx]
    lea rsi, [g_stop]
    call rcli.handshake
    cmp rax, 0
    jl .proto_fail

    // Fetch target.xml if supported
    test dword [g_ctx + t.RspCtx.features], t.RSP_FEAT_XFER_FEAT
    jz .skip_xml
    lea rdi, [g_ctx]
    lea rsi, [g_regtab]
    lea rdx, [g_xml_scratch]
    mov ecx, XML_SCRATCH
    call xml.fetch_target_xml
    test rax, rax
    jl .skip_xml
    mov dword [g_has_xml], 1
.skip_xml:

    // Run -e/-ex batch commands if provided
    mov eax, dword [g_batch_cnt]
    test eax, eax
    jz .stdin_mode

    xor ebx, ebx
.batch_lp:
    cmp ebx, dword [g_batch_cnt]
    jae .exit_ok
    lea rdx, [g_batch_ptrs]
    mov r14, qword [rdx + rbx * 8]
    mov rdi, r14
    call str.len
    mov rdi, r14
    mov rsi, rax
    call exec_cmd
    cmp rax, 0
    jl .cmd_fail
    inc ebx
    jmp .batch_lp

.stdin_mode:
    // Read lines from stdin
    xor r14d, r14d                  // line_len = 0
.stdin_lp:
    xor edi, edi
    lea rsi, [g_line_buf]
    add rsi, r14
    mov edx, 1
    call linux.read
    test rax, rax
    jle .stdin_eof
    lea rcx, [g_line_buf]
    movzx eax, byte [rcx + r14]
    cmp eax, 10
    je .stdin_exec
    cmp eax, 13
    je .stdin_lp
    inc r14
    cmp r14, 1020
    jb .stdin_lp
.stdin_exec:
    test r14, r14
    jz .stdin_lp
    lea rdi, [g_line_buf]
    mov rsi, r14
    call exec_cmd
    xor r14d, r14d
    cmp rax, 0
    jl .cmd_fail
    jmp .stdin_lp
.stdin_eof:
    test r14, r14
    jz .exit_ok
    lea rdi, [g_line_buf]
    mov rsi, r14
    call exec_cmd
    cmp rax, 0
    jl .cmd_fail

.exit_ok:
    lea rdi, [g_tr]
    call tr.close_fn
    mov edi, dword [g_log_fd]
    cmp edi, 0
    jl .do_exit0
    call linux.close
.do_exit0:
    xor edi, edi
    call linux.exit

.usage_err:
    lea rdi, [s_usage]
    call io_cstr
    mov edi, 2
    call linux.exit

.conn_fail:
    lea rdi, [s_err_conn]
    call io_cstr
    mov edi, 1
    call linux.exit

.proto_fail:
    lea rdi, [s_err_proto]
    call io_cstr
    mov edi, 1
    call linux.exit

.cmd_fail:
    lea rdi, [s_err_cmd]
    call io_cstr
    lea rdi, [g_tr]
    call tr.close_fn
    mov edi, 1
    call linux.exit

// ---- Formatting & I/O Helpers ----
io_write:
    mov rdx, rsi
    mov rsi, rdi
    mov edi, sys.STDOUT
    call linux.write_all
    ret

io_cstr:
    push rbx
    mov rbx, rdi
    call str.len
    mov rdx, rax
    mov rsi, rbx
    mov edi, sys.STDOUT
    call linux.write_all
    pop rbx
    ret

io_nl:
    sub rsp, 16
    mov byte [rsp], 10
    mov edi, sys.STDOUT
    lea rsi, [rsp]
    mov edx, 1
    call linux.write_all
    add rsp, 16
    ret

io_hex64:
    sub rsp, 32
    mov byte [rsp], '0'
    mov byte [rsp + 1], 'x'
    mov rsi, rdi
    lea rdi, [rsp + 2]
    call proto.hex_fmt_u64
    lea rsi, [rax + 2]
    lea rdi, [rsp]
    call io_write
    add rsp, 32
    ret

io_dec64:
    sub rsp, 32
    mov rdx, rdi
    lea rdi, [rsp]
    mov esi, 32
    call fmt.u64_dec
    mov rsi, rax
    lea rdi, [rsp]
    call io_write
    add rsp, 32
    ret

// parse_num_span(ptr=rdi, len=rsi) -> rax = val, edx = 1 if ok else 0
parse_num_span:
    test rsi, rsi
    jz .bad
    cmp rsi, 2
    jb .dec
    cmp byte [rdi], '0'
    jne .dec
    mov al, byte [rdi + 1]
    cmp al, 'x'
    je .hex
    cmp al, 'X'
    je .hex
.dec:
    xor eax, eax
    xor ecx, ecx
.dlp:
    cmp rcx, rsi
    jae .ok
    movzx r8d, byte [rdi + rcx]
    sub r8d, '0'
    cmp r8d, 9
    ja .bad
    imul rax, rax, 10
    add rax, r8
    inc rcx
    jmp .dlp
.hex:
    add rdi, 2
    sub rsi, 2
    test rsi, rsi
    jz .bad
    push rsi
    call proto.hex_parse_u64
    pop rsi
    cmp rdx, rsi
    jne .bad
.ok:
    mov edx, 1
    ret
.bad:
    xor eax, eax
    xor edx, edx
    ret

// print_stop(stop=rdi)
print_stop:
    push rbx
    mov rbx, rdi
    lea rdi, [s_stop_pfx]
    call io_cstr
    mov eax, dword [rbx + t.RspStopReply.kind]
    cmp eax, t.RSP_STOP_SWBREAK
    je .k_sw
    cmp eax, t.RSP_STOP_HWBREAK
    je .k_hw
    cmp eax, t.RSP_STOP_WATCH_WRITE
    je .k_ww
    cmp eax, t.RSP_STOP_WATCH_READ
    je .k_wr
    cmp eax, t.RSP_STOP_WATCH_ACCESS
    je .k_wa
    cmp eax, t.RSP_STOP_EXITED
    je .k_ex
    cmp eax, t.RSP_STOP_TERMINATED
    je .k_tm
    lea rdi, [s_sk_sig]
    jmp .k_pr
.k_sw:
    lea rdi, [s_sk_sw]
    jmp .k_pr
.k_hw:
    lea rdi, [s_sk_hw]
    jmp .k_pr
.k_ww:
    lea rdi, [s_sk_ww]
    jmp .k_pr
.k_wr:
    lea rdi, [s_sk_wr]
    jmp .k_pr
.k_wa:
    lea rdi, [s_sk_wa]
    jmp .k_pr
.k_ex:
    lea rdi, [s_sk_ex]
    jmp .k_pr
.k_tm:
    lea rdi, [s_sk_tm]
.k_pr:
    call io_cstr
    lea rdi, [s_sig_eq]
    call io_cstr
    mov edi, dword [rbx + t.RspStopReply.signal]
    call io_dec64
    cmp dword [rbx + t.RspStopReply.has_watch], 0
    je .no_w
    lea rdi, [s_watch_eq]
    call io_cstr
    mov rdi, qword [rbx + t.RspStopReply.watch_addr]
    call io_hex64
.no_w:
    call io_nl
    pop rbx
    ret

// Internal helper: next_tok(line=rdi, len=rsi, pos=rdx) -> rax=tok_ptr (0 if none), rdx=tok_len, rcx=new_pos
_next_tok:
    mov rcx, rdx
.ws:
    cmp rcx, rsi
    jae .none
    movzx eax, byte [rdi + rcx]
    cmp eax, ' '
    je .ws_inc
    cmp eax, 9
    je .ws_inc
    jmp .start
.ws_inc:
    inc rcx
    jmp .ws
.start:
    mov r8, rcx
.scan:
    cmp rcx, rsi
    jae .end
    movzx eax, byte [rdi + rcx]
    cmp eax, ' '
    je .end
    cmp eax, 9
    je .end
    inc rcx
    jmp .scan
.end:
    lea rax, [rdi + r8]
    mov rdx, rcx
    sub rdx, r8
    ret
.none:
    xor eax, eax
    xor edx, edx
    ret

// Internal helper: _span_cstr_eq(span=rdi, len=rsi, cstr=rdx) -> eax=1/0
_span_cstr_eq:
    xor ecx, ecx
.lp:
    cmp rcx, rsi
    jae .end
    mov al, byte [rdx + rcx]
    test al, al
    jz .no
    cmp al, byte [rdi + rcx]
    jne .no
    inc rcx
    jmp .lp
.end:
    cmp byte [rdx + rcx], 0
    jne .no
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

// Internal helper: _default_bp_kind() -> rax = 4 if aarch64 else 1
_default_bp_kind:
    cmp dword [g_regtab + t.RspRegTable.arch_id], t.RSP_ARCH_AARCH64
    je .a64
    mov eax, 1
    ret
.a64:
    mov eax, 4
    ret

// Internal helper: _resolve_reg(ptr=rdi, len=rsi) -> rax = regnum (or -1), rdx = byte_size (or 8)
_resolve_reg:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    lea rdi, [g_regtab]
    mov rsi, rbx
    mov rdx, r12
    call xml.regtab_find_by_name
    test rax, rax
    jz .try_num
    mov ecx, dword [rax + t.RspRegDesc.bitsize]
    add ecx, 7
    shr ecx, 3
    mov eax, dword [rax + t.RspRegDesc.regnum]
    mov rdx, rcx
    pop r12
    pop rbx
    ret
.try_num:
    mov rdi, rbx
    mov rsi, r12
    call parse_num_span
    test edx, edx
    jz .bad
    mov edx, 8
    pop r12
    pop rbx
    ret
.bad:
    mov rax, -1
    xor edx, edx
    pop r12
    pop rbx
    ret

// exec_cmd(line=rdi, len=rsi) -> rax = 0 or <0
exec_cmd:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 512
    // [rsp+0]=line, [rsp+8]=len, [rsp+16]=pos, [rsp+24]=cmd_ptr, [rsp+32]=cmd_len
    // [rsp+40]=arg1_ptr, [rsp+48]=arg1_len, [rsp+56]=arg2_ptr, [rsp+64]=arg2_len
    // [rsp+80..495]=local scratch (416 bytes)
    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    xor edx, edx
    call _next_tok
    test rax, rax
    jz .ok
    mov qword [rsp + 24], rax
    mov qword [rsp + 32], rdx
    mov qword [rsp + 16], rcx

    // Parse arg1
    mov rdi, qword [rsp + 0]
    mov rsi, qword [rsp + 8]
    mov rdx, qword [rsp + 16]
    call _next_tok
    mov qword [rsp + 40], rax
    mov qword [rsp + 48], rdx
    mov qword [rsp + 16], rcx

    // Parse arg2
    mov rdi, qword [rsp + 0]
    mov rsi, qword [rsp + 8]
    mov rdx, qword [rsp + 16]
    call _next_tok
    mov qword [rsp + 56], rax
    mov qword [rsp + 64], rdx

    // Dispatch command
    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_describe]
    call _span_cstr_eq
    test eax, eax
    jnz .do_describe

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_regs]
    call _span_cstr_eq
    test eax, eax
    jnz .do_regs

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_reg]
    call _span_cstr_eq
    test eax, eax
    jnz .do_reg

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_setreg]
    call _span_cstr_eq
    test eax, eax
    jnz .do_setreg

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_mem]
    call _span_cstr_eq
    test eax, eax
    jnz .do_mem

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_wmem]
    call _span_cstr_eq
    test eax, eax
    jnz .do_wmem

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_wmemx]
    call _span_cstr_eq
    test eax, eax
    jnz .do_wmemx

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_break]
    call _span_cstr_eq
    test eax, eax
    jnz .do_break

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_unbreak]
    call _span_cstr_eq
    test eax, eax
    jnz .do_unbreak

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_hbreak]
    call _span_cstr_eq
    test eax, eax
    jnz .do_hbreak

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_unhbreak]
    call _span_cstr_eq
    test eax, eax
    jnz .do_unhbreak

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_watch]
    call _span_cstr_eq
    test eax, eax
    jnz .do_watch

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_unwatch]
    call _span_cstr_eq
    test eax, eax
    jnz .do_unwatch

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_rwatch]
    call _span_cstr_eq
    test eax, eax
    jnz .do_rwatch

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_awatch]
    call _span_cstr_eq
    test eax, eax
    jnz .do_awatch

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_step]
    call _span_cstr_eq
    test eax, eax
    jnz .do_step

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_cont]
    call _span_cstr_eq
    test eax, eax
    jnz .do_cont

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_threads]
    call _span_cstr_eq
    test eax, eax
    jnz .do_threads

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_monitor]
    call _span_cstr_eq
    test eax, eax
    jnz .do_monitor

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_interrupt]
    call _span_cstr_eq
    test eax, eax
    jnz .do_interrupt

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_detach]
    call _span_cstr_eq
    test eax, eax
    jnz .do_detach

    mov rdi, qword [rsp + 24]
    mov rsi, qword [rsp + 32]
    lea rdx, [s_cmd_kill]
    call _span_cstr_eq
    test eax, eax
    jnz .do_kill

    lea rdi, [s_err_unk_cmd]
    call io_cstr
    mov rax, -1
    jmp .done

// ---- describe ----
.do_describe:
    lea rdi, [s_desc_arch]
    call io_cstr
    mov eax, dword [g_regtab + t.RspRegTable.arch_name_len]
    test eax, eax
    jz .desc_arch_unk
    mov ecx, dword [g_regtab + t.RspRegTable.arch_name_off]
    lea rdi, [g_str_pool]
    add rdi, rcx
    mov esi, eax
    call io_write
    jmp .desc_rest
.desc_arch_unk:
    lea rdi, [s_unknown]
    call io_cstr
.desc_rest:
    lea rdi, [s_desc_feat]
    call io_cstr
    mov edi, dword [g_ctx + t.RspCtx.features]
    call io_hex64
    lea rdi, [s_desc_pkt]
    call io_cstr
    mov edi, dword [g_ctx + t.RspCtx.packet_size]
    call io_dec64
    lea rdi, [s_desc_noack]
    call io_cstr
    mov edi, dword [g_ctx + t.RspCtx.no_ack]
    call io_dec64
    lea rdi, [s_desc_regs]
    call io_cstr
    mov edi, dword [g_regtab + t.RspRegTable.regs_count]
    call io_dec64
    call io_nl
    jmp .ok

// ---- regs ----
.do_regs:
    lea rdi, [g_avail_bits]
    mov esi, 1024
    call mem.zero
    lea rdi, [g_ctx]
    lea rsi, [g_mem_buf]
    mov edx, MEM_BUF_CAP
    lea rcx, [g_avail_bits]
    call rcli.read_all_regs
    test rax, rax
    jl .done
    mov r12, rax                    // g_len
    mov r13d, dword [g_regtab + t.RspRegTable.regs_count]
    test r13d, r13d
    jz .regs_raw
    // Print first up to 40 registers from target.xml
    cmp r13d, 40
    jbe .regs_cnt_ok
    mov r13d, 40
.regs_cnt_ok:
    xor ebx, ebx
.regs_lp:
    cmp ebx, r13d
    jae .ok
    imul r14, rbx, t.RspRegDesc.SIZE
    lea rax, [g_regs]
    add r14, rax
    // Print name=
    mov eax, dword [r14 + t.RspRegDesc.name_off]
    lea rdi, [g_str_pool]
    add rdi, rax
    movzx esi, word [r14 + t.RspRegDesc.name_len]
    call io_write
    lea rdi, [s_eq]
    call io_cstr
    // Check if reg lies within g_len and all bytes available
    mov r15d, dword [r14 + t.RspRegDesc.g_offset]
    mov ecx, dword [r14 + t.RspRegDesc.bitsize]
    add ecx, 7
    shr ecx, 3                      // byte_size
    lea rax, [r15 + rcx]
    cmp rax, r12
    ja .reg_unav
    // Check avail_bits for [r15 .. r15+rcx-1]
    xor r8d, r8d
.av_chk:
    cmp r8, rcx
    jae .reg_av_ok
    lea r9, [r15 + r8]
    mov r10, r9
    shr r10, 3
    and r9d, 7
    lea r11, [g_avail_bits]
    movzx eax, byte [r11 + r10]
    bt eax, r9d
    jnc .reg_unav
    inc r8
    jmp .av_chk
.reg_av_ok:
    cmp ecx, 8
    ja .reg_raw_hex
    // Little-endian integer value up to 8 bytes
    xor edi, edi
    xor r8d, r8d
    lea r11, [g_mem_buf]
    add r11, r15
.le_lp:
    cmp r8, rcx
    jae .le_pr
    movzx eax, byte [r11 + r8]
    push rcx
    mov ecx, r8d
    shl ecx, 3
    shl rax, cl
    pop rcx
    or rdi, rax
    inc r8
    jmp .le_lp
.le_pr:
    call io_hex64
    call io_nl
    jmp .regs_next
.reg_raw_hex:
    cmp ecx, 64
    jbe .rh_ok
    mov ecx, 64
.rh_ok:
    lea rdi, [rsp + 80]
    lea rsi, [g_mem_buf]
    add rsi, r15
    mov rdx, rcx
    call proto.hex_encode
    lea rdi, [rsp + 80]
    mov rsi, rax
    call io_write
    call io_nl
    jmp .regs_next
.reg_unav:
    lea rdi, [s_unavail]
    call io_cstr
.regs_next:
    inc ebx
    jmp .regs_lp

.regs_raw:
    lea rdi, [s_g_raw]
    call io_cstr
    mov rdi, r12
    call io_dec64
    call io_nl
    jmp .ok

// ---- reg <name|num> ----
.do_reg:
    mov rdi, qword [rsp + 40]
    mov rsi, qword [rsp + 48]
    test rdi, rdi
    jz .err_arg
    call _resolve_reg
    cmp rax, 0
    jl .err_arg
    mov r12, rax                    // regnum
    lea rdi, [g_ctx]
    mov rsi, r12
    lea rdx, [rsp + 80]
    mov ecx, 128
    call rcli.read_reg
    cmp rax, t.RSP_ERR_UNAVAIL
    je .p_unav
    cmp rax, 0
    jl .done
    mov r13, rax                    // decoded_bytes
    mov rdi, qword [rsp + 40]
    mov rsi, qword [rsp + 48]
    call io_write
    lea rdi, [s_eq]
    call io_cstr
    cmp r13, 8
    ja .p_hex
    xor edi, edi
    xor r8d, r8d
.ple:
    cmp r8, r13
    jae .p_pr
    movzx eax, byte [rsp + 80 + r8]
    mov ecx, r8d
    shl ecx, 3
    shl rax, cl
    or rdi, rax
    inc r8
    jmp .ple
.p_pr:
    call io_hex64
    call io_nl
    jmp .ok
.p_hex:
    lea rdi, [rsp + 224]
    lea rsi, [rsp + 80]
    mov rdx, r13
    call proto.hex_encode
    lea rdi, [rsp + 224]
    mov rsi, rax
    call io_write
    call io_nl
    jmp .ok
.p_unav:
    mov rdi, qword [rsp + 40]
    mov rsi, qword [rsp + 48]
    call io_write
    lea rdi, [s_eq]
    call io_cstr
    lea rdi, [s_unavail]
    call io_cstr
    jmp .ok

// ---- setreg <name|num> <hexval> ----
.do_setreg:
    mov rdi, qword [rsp + 40]
    mov rsi, qword [rsp + 48]
    test rdi, rdi
    jz .err_arg
    call _resolve_reg
    test rax, rax
    jl .err_arg
    mov r12, rax                    // regnum
    mov r13, rdx                    // byte_size
    mov rdi, qword [rsp + 56]
    mov rsi, qword [rsp + 64]
    test rdi, rdi
    jz .err_arg
    call parse_num_span
    test edx, edx
    jz .err_arg
    // Store little-endian bytes at [rsp+80]
    mov qword [rsp + 80], rax
    cmp r13, 8
    jbe .sr_ok
    mov r13d, 8
.sr_ok:
    lea rdi, [g_ctx]
    mov rsi, r12
    lea rdx, [rsp + 80]
    mov rcx, r13
    call rcli.write_reg
    cmp rax, 0
    jl .done
    lea rdi, [s_ok_nl]
    call io_cstr
    jmp .ok

// ---- mem <addr> <len> ----
.do_mem:
    mov rdi, qword [rsp + 40]
    mov rsi, qword [rsp + 48]
    test rdi, rdi
    jz .err_arg
    call parse_num_span
    test edx, edx
    jz .err_arg
    mov r12, rax                    // addr
    mov rdi, qword [rsp + 56]
    mov rsi, qword [rsp + 64]
    test rdi, rdi
    jz .err_arg
    call parse_num_span
    test edx, edx
    jz .err_arg
    cmp rax, 128
    jbe .mem_cap_ok
    mov eax, 128
.mem_cap_ok:
    mov r13, rax                    // len
    lea rdi, [g_ctx]
    mov rsi, r12
    mov rdx, r13
    lea rcx, [rsp + 80]
    call rcli.read_mem
    cmp rax, 0
    jl .done
    mov r14, rax                    // bytes_read
    lea rdi, [s_mem_pfx]
    call io_cstr
    mov rdi, r12
    call io_hex64
    lea rdi, [s_colon_sp]
    call io_cstr
    lea rdi, [rsp + 224]
    lea rsi, [rsp + 80]
    mov rdx, r14
    call proto.hex_encode
    lea rdi, [rsp + 224]
    mov rsi, rax
    call io_write
    call io_nl
    jmp .ok

// ---- wmem / wmemx <addr> <hexbytes> ----
.do_wmem:
    xor r15d, r15d                  // hex M
    jmp .wmem_common
.do_wmemx:
    mov r15d, 1                     // binary X
.wmem_common:
    mov rdi, qword [rsp + 40]
    mov rsi, qword [rsp + 48]
    test rdi, rdi
    jz .err_arg
    call parse_num_span
    test edx, edx
    jz .err_arg
    mov r12, rax                    // addr
    mov rsi, qword [rsp + 56]
    mov rdx, qword [rsp + 64]
    test rsi, rsi
    jz .err_arg
    cmp rdx, 256
    ja .err_arg
    lea rdi, [rsp + 80]
    call proto.hex_decode
    test rax, rax
    jl .done
    mov r13, rax                    // byte_len
    lea rdi, [g_ctx]
    mov rsi, r12
    lea rdx, [rsp + 80]
    mov rcx, r13
    test r15d, r15d
    jnz .call_x
    call rcli.write_mem
    jmp .wmem_chk
.call_x:
    call rcli.write_mem_bin
.wmem_chk:
    cmp rax, 0
    jl .done
    lea rdi, [s_ok_nl]
    call io_cstr
    jmp .ok

// ---- Breakpoints & Watchpoints ----
.do_break:
    xor r14d, r14d
    mov r15d, 1                     // insert
    jmp .bp_common
.do_unbreak:
    xor r14d, r14d
    xor r15d, r15d
    jmp .bp_common
.do_hbreak:
    mov r14d, t.RSP_BP_HW
    mov r15d, 1
    jmp .bp_common
.do_unhbreak:
    mov r14d, t.RSP_BP_HW
    xor r15d, r15d
    jmp .bp_common
.do_watch:
    mov r14d, t.RSP_WP_WRITE
    mov r15d, 1
    jmp .bp_common
.do_unwatch:
    mov r14d, t.RSP_WP_WRITE
    xor r15d, r15d
    jmp .bp_common
.do_rwatch:
    mov r14d, t.RSP_WP_READ
    mov r15d, 1
    jmp .bp_common
.do_awatch:
    mov r14d, t.RSP_WP_ACCESS
    mov r15d, 1
.bp_common:
    mov rdi, qword [rsp + 40]
    mov rsi, qword [rsp + 48]
    test rdi, rdi
    jz .err_arg
    call parse_num_span
    test edx, edx
    jz .err_arg
    mov r12, rax                    // addr
    mov rdi, qword [rsp + 56]
    mov rsi, qword [rsp + 64]
    test rdi, rdi
    jz .bp_def_kind
    call parse_num_span
    test edx, edx
    jz .err_arg
    mov r13, rax
    jmp .bp_call
.bp_def_kind:
    call _default_bp_kind
    mov r13, rax
.bp_call:
    lea rdi, [g_ctx]
    mov rsi, r14
    mov rdx, r12
    mov rcx, r13
    test r15d, r15d
    jz .bp_rem
    call rcli.insert_bp
    jmp .bp_chk
.bp_rem:
    call rcli.remove_bp
.bp_chk:
    cmp rax, 0
    jl .done
    lea rdi, [s_ok_nl]
    call io_cstr
    jmp .ok

// ---- step / cont / interrupt ----
.do_step:
    lea rdi, [g_ctx]
    lea rsi, [g_stop]
    call rcli.step
    cmp rax, 0
    jl .done
    lea rdi, [g_stop]
    call print_stop
    jmp .ok

.do_cont:
    lea rdi, [g_ctx]
    lea rsi, [g_stop]
    call rcli.cont
    cmp rax, 0
    jl .done
    lea rdi, [g_stop]
    call print_stop
    jmp .ok

.do_interrupt:
    lea rdi, [g_ctx]
    lea rsi, [g_stop]
    call rcli.interrupt
    cmp rax, 0
    jl .done
    lea rdi, [g_stop]
    call print_stop
    jmp .ok

// ---- threads ----
.do_threads:
    lea rdi, [g_ctx]
    lea rsi, [rsp + 80]
    mov edx, 64
    call rcli.list_threads
    cmp rax, 0
    jl .done
    mov r12, rax
    lea rdi, [s_thr_pfx]
    call io_cstr
    xor ebx, ebx
.thr_lp:
    cmp rbx, r12
    jae .thr_nl
    test ebx, ebx
    jz .thr_nosp
    lea rdi, [s_sp]
    call io_cstr
.thr_nosp:
    mov edi, dword [rsp + 80 + rbx * 4]
    call io_dec64
    inc rbx
    jmp .thr_lp
.thr_nl:
    call io_nl
    jmp .ok

// ---- monitor <rest of line> ----
.do_monitor:
    mov rdi, qword [rsp + 40]
    test rdi, rdi
    jz .err_arg
    // Length = (line + len) - arg1_ptr
    mov rax, qword [rsp + 0]
    add rax, qword [rsp + 8]
    sub rax, rdi
    mov rdx, rax
    mov rsi, rdi
    lea rdi, [g_ctx]
    lea rcx, [g_mem_buf]
    mov r8d, MEM_BUF_CAP
    call rcli.rcmd
    cmp rax, 0
    jl .done
    lea rdi, [g_mem_buf]
    mov rsi, rax
    call io_write
    jmp .ok

// ---- detach / kill ----
.do_detach:
    lea rdi, [g_ctx]
    call rcli.detach
    cmp rax, 0
    jl .done
    lea rdi, [s_detached]
    call io_cstr
    jmp .ok

.do_kill:
    lea rdi, [g_ctx]
    call rcli.kill
    lea rdi, [s_killed]
    call io_cstr
    jmp .ok

.err_arg:
    mov rax, t.RSP_ERR_INVAL
    jmp .done
.ok:
    xor eax, eax
.done:
    add rsp, 512
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Emit Imported Modules ----
emit mem.text
emit str.text
emit fmt.text
emit linux.text
emit linux.ipc
emit linux.net
emit proto.text
emit xml.text
emit xml.rodata
emit rcli.text
emit rcli.rodata
emit tr.text

// ---- Read-Only Data ----
s_opt_tcp:      byte "--tcp", 0
s_opt_unix:     byte "--unix", 0
s_opt_tr:       byte "--transcript", 0
s_opt_e: byte "-e", 0
s_opt_ex:       byte "-ex", 0

s_cmd_describe: byte "describe", 0
s_cmd_regs:     byte "regs", 0
s_cmd_reg:      byte "reg", 0
s_cmd_setreg:   byte "setreg", 0
s_cmd_mem:      byte "mem", 0
s_cmd_wmem:     byte "wmem", 0
s_cmd_wmemx:    byte "wmemx", 0
s_cmd_break:    byte "break", 0
s_cmd_unbreak:  byte "unbreak", 0
s_cmd_hbreak:   byte "hbreak", 0
s_cmd_unhbreak: byte "unhbreak", 0
s_cmd_watch:    byte "watch", 0
s_cmd_unwatch:  byte "unwatch", 0
s_cmd_rwatch:   byte "rwatch", 0
s_cmd_awatch:   byte "awatch", 0
s_cmd_step:     byte "step", 0
s_cmd_cont:     byte "cont", 0
s_cmd_threads:  byte "threads", 0
s_cmd_monitor:  byte "monitor", 0
s_cmd_interrupt:byte "interrupt", 0
s_cmd_detach:   byte "detach", 0
s_cmd_kill:     byte "kill", 0

s_usage:        byte "usage: rspcli (--tcp <port> | --unix <path>) [--transcript <file>] [-e|-ex <cmd>]...", 10, 0
s_err_conn:     byte "rspcli: connect failed", 10, 0
s_err_proto:    byte "rspcli: handshake failed", 10, 0
s_err_cmd:      byte "rspcli: command failed", 10, 0
s_err_unk_cmd:  byte "rspcli: unknown command", 10, 0

s_desc_arch:    byte "arch=", 0
s_desc_feat:    byte " features=", 0
s_desc_pkt:     byte " packet_size=", 0
s_desc_noack:   byte " no_ack=", 0
s_desc_regs:    byte " regs=", 0
s_unknown:      byte "unknown", 0
s_eq:           byte "=", 0
s_sp:           byte " ", 0
s_colon_sp:     byte ": ", 0
s_unavail:      byte "<unavailable>", 10, 0
s_g_raw:        byte "g_bytes=", 0
s_mem_pfx:      byte "mem ", 0
s_thr_pfx:      byte "threads:", 0
s_ok_nl:        byte "ok", 10, 0
s_detached:     byte "detached", 10, 0
s_killed:       byte "killed", 10, 0
s_stop_pfx:     byte "stop kind=", 0
s_sig_eq:       byte " sig=", 0
s_watch_eq:     byte " watch=", 0
s_sk_sig:       byte "signal", 0
s_sk_sw:        byte "swbreak", 0
s_sk_hw:        byte "hwbreak", 0
s_sk_ww:        byte "watch", 0
s_sk_wr:        byte "rwatch", 0
s_sk_wa:        byte "awatch", 0
s_sk_ex:        byte "exited", 0
s_sk_tm:        byte "terminated", 0

align 4096
text_end:

// ---- Writable Data & BSS ----
rw_start:
    qword 0
file_end:

region bss, address=file_end
    g_mode:         reserve u32, align=4
    g_log_fd:       reserve i32, align=4
    g_has_xml:      reserve u32, align=4
    g_batch_cnt:    reserve u32, align=4
    g_port:         reserve u64, align=8
    g_unix_path:    reserve u64, align=8
    g_transcript:   reserve u64, align=8
    g_batch_ptrs:   reserve u64[MAX_BATCH], align=8
    g_vt:           reserve t.RspTransport, align=8
    g_tr:           reserve tr.LinuxTransport, align=8
    g_ctx:          reserve t.RspCtx, align=8
    g_stop:         reserve t.RspStopReply, align=8
    g_regtab:       reserve t.RspRegTable, align=8
    g_regs:         reserve t.RspRegDesc[MAX_REGS], align=8
    g_str_pool:     reserve u8[STR_POOL_CAP], align=16
    g_xml_scratch:  reserve u8[XML_SCRATCH], align=16
    g_rx_buf:       reserve u8[RX_BUF_CAP], align=16
    g_pkt_buf:      reserve u8[PKT_BUF_CAP], align=16
    g_tx_buf:       reserve u8[TX_BUF_CAP], align=16
    g_mem_buf:      reserve u8[MEM_BUF_CAP], align=16
    g_avail_bits:   reserve u8[1024], align=16
    g_line_buf:     reserve u8[1024], align=16
    bss_end:        reserve u8[1], align=1
end
