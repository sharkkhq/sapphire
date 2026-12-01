// tools/kdb/replay/qemu_ctl.asm — Standalone pure-assembly QEMU icount RSP reverse controller
// Pure Kyogre x86-64 W^X ELF64 executable, zero libc.
// Usage: qemu_ctl --unix <sock> [-ex "<cmd>"]...
// Commands: si, cont, bs (reverse-stepi), bc (reverse-continue),
//           hbp <hex_addr>, rmhbp <hex_addr>, reg <idx>, mem <hex_addr> <len>

bits 64
org 0x400000

import "std/abi/linux.asm" as sys
import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/str.asm" as str
import "tools/kdb/target/rsp/types.asm" as t
import "tools/kdb/target/rsp/proto.asm" as proto
import "tools/kdb/target/rsp/client.asm" as rspc
import "tools/kdb/target/rsp/transport_linux.asm" as rsptr
import "tools/kdb/replay/qemu.asm" as qrev

if_arch x86
    bits 64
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
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

align 8
s_opt_unix:  byte "--unix", 0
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

align 16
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

    _start:
        mov r12, qword [rsp]            // argc
        lea r13, [rsp + 8]              // argv
        and rsp, -16
        sub rsp, 128

        xor r14d, r14d                  // sock_path = 0
        mov ebx, 1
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

        lea rdi, [rel g_vt]
        call rsptr.init_vtable
        mov dword [rel g_tr + rsptr.LinuxTransport.fd], -1
        mov dword [rel g_tr + rsptr.LinuxTransport.log_fd], -1

        lea rdi, [rel g_tr]
        mov rsi, r14
        call rsptr.connect_unix
        test rax, rax
        js .conn_fail

        lea rdi, [rel g_ctx]
        lea rsi, [rel g_vt]
        lea rdx, [rel g_tr]
        call rspc.rsp_init

        lea rdi, [rel g_ctx]
        lea rsi, [rel g_rx_buf]
        mov edx, 8192
        lea rcx, [rel g_pkt_buf]
        mov r8d, 8192
        call rspc.rsp_set_rx_pkt

        lea rdi, [rel g_ctx]
        lea rsi, [rel g_tx_buf]
        mov edx, 8192
        call rspc.rsp_set_tx

        lea rdi, [rel g_ctx]
        lea rsi, [rel g_stop]
        call rspc.rsp_handshake
        test rax, rax
        js .conn_fail

        // Execute -ex commands in order
        mov ebx, 1
    .ex_loop:
        cmp rbx, r12
        jae .ok_exit
        mov rdi, qword [r13 + rbx * 8]
        lea rsi, [rel s_opt_ex]
        call _q_cstr_eq
        test eax, eax
        jz .ex_next
        inc rbx
        cmp rbx, r12
        jae .ok_exit
        mov r15, qword [r13 + rbx * 8]  // cmd_cstr

        // Dispatch: si, cont, bs, bc, hbp, rmhbp, reg, mem
        cmp byte [r15 + 0], 's'
        jne .c_cont
        cmp byte [r15 + 1], 'i'
        jne .c_cont
        lea rdi, [rel g_ctx]
        lea rsi, [rel g_stop]
        call rspc.rsp_step
        test rax, rax
        js .cmd_fail
        lea rdi, [rel s_ok_si]
        call _q_wr_cstr
        mov edi, dword [rel g_stop + t.RspStopReply.signal]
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
        lea rdi, [rel g_ctx]
        lea rsi, [rel g_stop]
        call rspc.rsp_continue
        test rax, rax
        js .cmd_fail
        lea rdi, [rel s_ok_cont]
        call _q_wr_cstr
        mov edi, dword [rel g_stop + t.RspStopReply.signal]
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
        lea rdi, [rel g_ctx]
        lea rsi, [rel g_stop]
        call qrev.qemu_rsp_reverse_step
        test rax, rax
        js .cmd_fail
        lea rdi, [rel s_ok_bs]
        call _q_wr_cstr
        mov edi, dword [rel g_stop + t.RspStopReply.signal]
        call _q_wr_u64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _q_wr_str
        jmp .ex_next

    .c_bc:
        cmp byte [r15 + 1], 'c'
        jne .c_hbp
        lea rdi, [rel g_ctx]
        lea rsi, [rel g_stop]
        call qrev.qemu_rsp_reverse_continue
        test rax, rax
        js .cmd_fail
        lea rdi, [rel s_ok_bc]
        call _q_wr_cstr
        mov edi, dword [rel g_stop + t.RspStopReply.signal]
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
        lea rdi, [rel g_ctx]
        mov esi, t.RSP_BP_HW
        mov rdx, rax
        mov ecx, 1
        call rspc.rsp_insert_bp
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
        lea rdi, [rel g_ctx]
        mov esi, t.RSP_BP_HW
        mov rdx, rax
        mov ecx, 1
        call rspc.rsp_remove_bp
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
        lea rdi, [rel g_ctx]
        mov rsi, rax
        lea rdx, [rsp + 8]
        mov ecx, 8
        call rspc.rsp_read_reg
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
        lea rdi, [rel g_ctx]
        mov rsi, qword [rsp + 0]
        lea rdx, [rsp + 16]
        mov rcx, rax
        call rspc.rsp_read_mem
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
        mov edi, 1
        mov eax, sys.SYS_EXIT_GROUP
        syscall
    .ok_exit:
        lea rdi, [rel g_tr]
        call rsptr.close_fn
        xor edi, edi
        mov eax, sys.SYS_EXIT_GROUP
        syscall
end

emit mem.text
emit str.text
emit linux.text
emit linux.ipc
emit linux.net
emit proto.text
emit rspc.text
emit rspc.rodata
emit rsptr.text
emit qrev.text
emit qrev.rodata

align 4096
text_end:

rw_start:
    qword 0
file_end:

region bss, address=file_end
g_vt:      reserve t.RspTransport, align=8
g_tr:      reserve rsptr.LinuxTransport, align=8
g_ctx:     reserve t.RspCtx, align=8
g_stop:    reserve t.RspStopReply, align=8
g_rx_buf:  reserve u8[8192], align=16
g_pkt_buf: reserve u8[8192], align=16
g_tx_buf:  reserve u8[8192], align=16
bss_end:   reserve u8[1], align=1
end
