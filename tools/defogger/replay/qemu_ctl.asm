// tools/defogger/replay/qemu_ctl.asm — Layer 2: QEMU icount RSP reverse controller module
// Consumed by kdbrec (`kdbrec qemu-ctl --unix <sock> [-e|-ex "<cmd>"]...`).
// Commands: si, cont, bs (reverse-stepi), bc (reverse-continue),
//           hbp <hex_addr>, rmhbp <hex_addr>, reg <idx>, mem <hex_addr> <len>
// Zero hidden globals: caller supplies QemuCtlWork*.
// Regions: rodata, text

import "std/abi/linux.asm" as sys
import "defogger/target/rsp/types.asm" as t
import "defogger/target/rsp/client.asm" as rspc
import "defogger/target/rsp/transport_linux.asm" as rsptr
import "defogger/replay/qemu.asm" as qrev

if_arch x86
    bits 64
end

struct QemuCtlWork
    vt:      u8[t.RspTransport.SIZE]
    tr:      u8[rsptr.LinuxTransport.SIZE]
    ctx:     u8[t.RspCtx.SIZE]
    stop:    u8[t.RspStopReply.SIZE]
    rx_buf:  u8[8192]
    pkt_buf: u8[8192]
    tx_buf:  u8[8192]
end

if_arch x86_64
    contract _q_wr_str
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r11, flags
        stack_max 0
        stack_net 0
    end
    contract _q_wr_cstr
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r11, flags
        stack_max 16
        stack_net 0
    end
    contract _q_wr_u64_hex
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8, r11, flags
        stack_max 48
        stack_net 0
    end
    contract _q_wr_u64_dec
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8, r11, flags
        stack_max 48
        stack_net 0
    end
    contract _q_cstr_eq
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _q_parse_num
        inputs    rdi
        outputs   rax, rdx
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract run
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1600
        stack_net 0
    end
end

region rodata, align=8
s_opt_unix:  byte "--unix", 0
s_opt_e: byte "-e", 0
s_opt_ex:    byte "-ex", 0
s_ok_si:     byte "SI_OK sig=", 0
s_ok_cont:   byte "CONT_OK sig=", 0
s_ok_bs:     byte "BS_OK sig=", 0
s_ok_bc:     byte "BC_OK sig=", 0
s_ok_hbp:    byte "HBP_OK", 10, 0
s_ok_rmhbp:  byte "RMHBP_OK", 10, 0
s_reg_pfx:   byte "REG ", 0
s_eq_hex:    byte "=0x", 0
s_mem_pfx:   byte "MEM 0x", 0
s_eq:        byte "=", 0
s_err_conn:  byte "ERR_CONNECT", 10, 0
s_err_cmd:   byte "ERR_CMD", 10, 0
s_nl:        byte 10
s_hex:       byte "0123456789abcdef"
end

region text, align=16
if_arch x86_64
    _q_wr_str:
        mov rdx, rsi
        mov rsi, rdi
        mov edi, sys.STDOUT
        mov eax, sys.SYS_WRITE
        syscall
        ret

    _q_wr_cstr:
        xor esi, esi
    .wc_l:
        cmp byte [rdi + rsi], 0
        je .wc_go
        inc rsi
        jmp .wc_l
    .wc_go:
        jmp _q_wr_str

    _q_wr_u64_dec:
        sub rsp, 32
        mov rax, rdi
        lea r8, [rsp + 31]
        mov rcx, r8
    .wd_l:
        xor edx, edx
        mov esi, 10
        div rsi
        add dl, '0'
        mov byte [rcx], dl
        dec rcx
        test rax, rax
        jnz .wd_l
        lea rdi, [rcx + 1]
        mov rsi, r8
        sub rsi, rcx
        call _q_wr_str
        add rsp, 32
        ret

    _q_wr_u64_hex:
        sub rsp, 32
        mov rax, rdi
        lea r8, [rel s_hex]
        mov ecx, 16
    .wh_l:
        dec ecx
        mov rdx, rax
        and edx, 0x0f
        mov dl, byte [r8 + rdx]
        mov byte [rsp + rcx], dl
        shr rax, 4
        test ecx, ecx
        jnz .wh_l
        xor ecx, ecx
    .wh_s:
        cmp ecx, 15
        jae .wh_e
        cmp byte [rsp + rcx], '0'
        jne .wh_e
        inc ecx
        jmp .wh_s
    .wh_e:
        lea rdi, [rsp + rcx]
        mov esi, 16
        sub esi, ecx
        call _q_wr_str
        add rsp, 32
        ret

    _q_cstr_eq:
        xor ecx, ecx
    .ce_l:
        mov al, byte [rdi + rcx]
        mov dl, byte [rsi + rcx]
        cmp al, dl
        jne .ce_n
        test al, al
        jz .ce_y
        inc rcx
        jmp .ce_l
    .ce_y:
        mov eax, 1
        ret
    .ce_n:
        xor eax, eax
        ret

    _q_parse_num:
        mov rdx, rdi
    .pn_sp:
        cmp byte [rdx], ' '
        jne .pn_chk
        inc rdx
        jmp .pn_sp
    .pn_chk:
        xor eax, eax
        cmp byte [rdx], '0'
        jne .pn_dec
        cmp byte [rdx + 1], 'x'
        je .pn_hex
        cmp byte [rdx + 1], 'X'
        jne .pn_dec
    .pn_hex:
        add rdx, 2
    .pn_hl:
        movzx ecx, byte [rdx]
        cmp cl, '0'
        jb .pn_done
        cmp cl, '9'
        jbe .pn_hd
        cmp cl, 'a'
        jb .pn_hu
        cmp cl, 'f'
        ja .pn_done
        sub cl, 'a' - 10
        jmp .pn_ha
    .pn_hu:
        cmp cl, 'A'
        jb .pn_done
        cmp cl, 'F'
        ja .pn_done
        sub cl, 'A' - 10
        jmp .pn_ha
    .pn_hd:
        sub cl, '0'
    .pn_ha:
        shl rax, 4
        or rax, rcx
        inc rdx
        jmp .pn_hl
    .pn_dec:
        movzx ecx, byte [rdx]
        cmp cl, '0'
        jb .pn_done
        cmp cl, '9'
        ja .pn_done
        sub cl, '0'
        imul rax, rax, 10
        add rax, rcx
        inc rdx
        jmp .pn_dec
    .pn_done:
        ret

    // qemu_ctl_run(rdi=QemuCtlWork*, rsi=argc, rdx=argv) -> rax=0(ok) or 1(err)
    // Expects argv[0]="kdbrec", argv[1]="qemu-ctl", argv[2..]=options (--unix <sock>, -ex <cmd>...)
    run:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 136
        // [rsp+72] = QemuCtlWork*
        mov qword [rsp + 72], rdi
        mov r12, rsi                    // argc
        mov r13, rdx                    // argv

        xor r14d, r14d                  // sock_path = 0
        mov ebx, 2
    .arg_scan:
        cmp rbx, r12
        jae .do_conn
        mov rdi, qword [r13 + rbx * 8]
        lea rsi, [rel s_opt_unix]
        call _q_cstr_eq
        test eax, eax
        jz .arg_n
        inc rbx
        cmp rbx, r12
        jae .do_conn
        mov r14, qword [r13 + rbx * 8]
    .arg_n:
        inc rbx
        jmp .arg_scan

    .do_conn:
        test r14, r14
        jz .err_exit

        mov rbp, qword [rsp + 72]       // QemuCtlWork*
        lea rdi, [rbp + QemuCtlWork.vt]
        call rsptr.init_vtable
        mov dword [rbp + QemuCtlWork.tr + rsptr.LinuxTransport.fd], -1
        mov dword [rbp + QemuCtlWork.tr + rsptr.LinuxTransport.log_fd], -1

        lea rdi, [rbp + QemuCtlWork.tr]
        mov rsi, r14
        call rsptr.connect_unix
        test rax, rax
        js .conn_fail

        lea rdi, [rbp + QemuCtlWork.ctx]
        lea rsi, [rbp + QemuCtlWork.vt]
        lea rdx, [rbp + QemuCtlWork.tr]
        call rspc.init

        lea rdi, [rbp + QemuCtlWork.ctx]
        lea rsi, [rbp + QemuCtlWork.rx_buf]
        mov edx, 8192
        lea rcx, [rbp + QemuCtlWork.pkt_buf]
        mov r8d, 8192
        call rspc.set_rx_pkt

        lea rdi, [rbp + QemuCtlWork.ctx]
        lea rsi, [rbp + QemuCtlWork.tx_buf]
        mov edx, 8192
        call rspc.set_tx

        lea rdi, [rbp + QemuCtlWork.ctx]
        lea rsi, [rbp + QemuCtlWork.stop]
        call rspc.handshake
        test rax, rax
        js .conn_fail

        // Execute -e/-ex commands in order
        mov ebx, 2
    .ex_loop:
        cmp rbx, r12
        jae .ok_exit
        mov rdi, qword [r13 + rbx * 8]
		lea rsi, [rel s_opt_e]
		call _q_cstr_eq
		test eax, eax
		jnz .ex_command
		mov rdi, qword [r13 + rbx * 8]
        lea rsi, [rel s_opt_ex]
        call _q_cstr_eq
        test eax, eax
        jz .ex_next
	.ex_command:
        inc rbx
        cmp rbx, r12
        jae .ok_exit
        mov r15, qword [r13 + rbx * 8]  // cmd_cstr
        mov rbp, qword [rsp + 72]       // QemuCtlWork*

        // Dispatch: si, cont, bs, bc, hbp, rmhbp, reg, mem
        cmp byte [r15 + 0], 's'
        jne .c_cont
        cmp byte [r15 + 1], 'i'
        jne .c_cont
        lea rdi, [rbp + QemuCtlWork.ctx]
        lea rsi, [rbp + QemuCtlWork.stop]
        call rspc.step
        test rax, rax
        js .cmd_fail
        lea rdi, [rel s_ok_si]
        call _q_wr_cstr
        mov edi, dword [rbp + QemuCtlWork.stop + t.RspStopReply.signal]
        call _q_wr_u64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _q_wr_str
        jmp .ex_next

    .c_cont:
        cmp byte [r15 + 0], 'c'
        jne .c_bs
        cmp byte [r15 + 1], 'o'
        jne .c_bs
        lea rdi, [rbp + QemuCtlWork.ctx]
        lea rsi, [rbp + QemuCtlWork.stop]
        call rspc.cont
        test rax, rax
        js .cmd_fail
        lea rdi, [rel s_ok_cont]
        call _q_wr_cstr
        mov edi, dword [rbp + QemuCtlWork.stop + t.RspStopReply.signal]
        call _q_wr_u64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _q_wr_str
        jmp .ex_next

    .c_bs:
        cmp byte [r15 + 0], 'b'
        jne .c_hbp
        cmp byte [r15 + 1], 's'
        jne .c_bc
        lea rdi, [rbp + QemuCtlWork.ctx]
        lea rsi, [rbp + QemuCtlWork.stop]
        call qrev.reverse_step
        test rax, rax
        js .cmd_fail
        lea rdi, [rel s_ok_bs]
        call _q_wr_cstr
        mov edi, dword [rbp + QemuCtlWork.stop + t.RspStopReply.signal]
        call _q_wr_u64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _q_wr_str
        jmp .ex_next

    .c_bc:
        cmp byte [r15 + 1], 'c'
        jne .c_hbp
        lea rdi, [rbp + QemuCtlWork.ctx]
        lea rsi, [rbp + QemuCtlWork.stop]
        call qrev.reverse_continue
        test rax, rax
        js .cmd_fail
        lea rdi, [rel s_ok_bc]
        call _q_wr_cstr
        mov edi, dword [rbp + QemuCtlWork.stop + t.RspStopReply.signal]
        call _q_wr_u64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _q_wr_str
        jmp .ex_next

    .c_hbp:
        cmp byte [r15 + 0], 'h'
        jne .c_rmhbp
        cmp byte [r15 + 1], 'b'
        jne .c_rmhbp
        lea rdi, [r15 + 3]
        call _q_parse_num
        lea rdi, [rbp + QemuCtlWork.ctx]
        mov esi, t.RSP_BP_HW
        mov rdx, rax
        mov ecx, 1
        call rspc.insert_bp
        test rax, rax
        js .cmd_fail
        lea rdi, [rel s_ok_hbp]
        call _q_wr_cstr
        jmp .ex_next

    .c_rmhbp:
        cmp byte [r15 + 0], 'r'
        jne .c_mem
        cmp byte [r15 + 1], 'm'
        jne .c_reg
        lea rdi, [r15 + 5]
        call _q_parse_num
        lea rdi, [rbp + QemuCtlWork.ctx]
        mov esi, t.RSP_BP_HW
        mov rdx, rax
        mov ecx, 1
        call rspc.remove_bp
        test rax, rax
        js .cmd_fail
        lea rdi, [rel s_ok_rmhbp]
        call _q_wr_cstr
        jmp .ex_next

    .c_reg:
        cmp byte [r15 + 1], 'e'
        jne .c_mem
        lea rdi, [r15 + 3]
        call _q_parse_num
        mov qword [rsp + 0], rax        // reg_idx
        mov qword [rsp + 8], 0
        lea rdi, [rbp + QemuCtlWork.ctx]
        mov rsi, rax
        lea rdx, [rsp + 8]
        mov ecx, 8
        call rspc.read_reg
        test rax, rax
        js .cmd_fail
        lea rdi, [rel s_reg_pfx]
        call _q_wr_cstr
        mov rdi, qword [rsp + 0]
        call _q_wr_u64_dec
        lea rdi, [rel s_eq_hex]
        call _q_wr_cstr
        mov rdi, qword [rsp + 8]
        call _q_wr_u64_hex
        lea rdi, [rel s_nl]
        mov esi, 1
        call _q_wr_str
        jmp .ex_next

    .c_mem:
        cmp byte [r15 + 0], 'm'
        jne .ex_next
        lea rdi, [r15 + 3]
        call _q_parse_num
        mov qword [rsp + 0], rax        // addr
        mov rdi, rdx
        call _q_parse_num
        test rax, rax
        jnz .cm_l
        mov eax, 4
    .cm_l:
        cmp rax, 32
        jbe .cm_do
        mov eax, 32
    .cm_do:
        mov qword [rsp + 8], rax        // len
        lea rdi, [rbp + QemuCtlWork.ctx]
        mov rsi, qword [rsp + 0]
        lea rdx, [rsp + 16]
        mov rcx, rax
        call rspc.read_mem
        test rax, rax
        js .cmd_fail
        lea rdi, [rel s_mem_pfx]
        call _q_wr_cstr
        mov rdi, qword [rsp + 0]
        call _q_wr_u64_hex
        lea rdi, [rel s_eq]
        call _q_wr_cstr
        xor ebp, ebp
    .cm_p:
        cmp rbp, qword [rsp + 8]
        jae .cm_pd
        movzx eax, byte [rsp + 16 + rbp]
        lea r8, [rel s_hex]
        mov edx, eax
        shr edx, 4
        mov dl, byte [r8 + rdx]
        mov byte [rsp + 64], dl
        and eax, 0x0f
        mov al, byte [r8 + rax]
        mov byte [rsp + 65], al
        lea rdi, [rsp + 64]
        mov esi, 2
        call _q_wr_str
        inc rbp
        jmp .cm_p
    .cm_pd:
        lea rdi, [rel s_nl]
        mov esi, 1
        call _q_wr_str

    .ex_next:
        inc rbx
        jmp .ex_loop

    .conn_fail:
        lea rdi, [rel s_err_conn]
        call _q_wr_cstr
        jmp .err_exit
    .cmd_fail:
        lea rdi, [rel s_err_cmd]
        call _q_wr_cstr
    .err_exit:
        mov eax, 1
        jmp .qcr_ret
    .ok_exit:
        mov rbp, qword [rsp + 72]
        lea rdi, [rbp + QemuCtlWork.tr]
        call rsptr.close_fn
        xor eax, eax
    .qcr_ret:
        add rsp, 136
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
end
end
