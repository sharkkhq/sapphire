// tools/defogger/capture/perf/out.asm — Minimal stdout formatting & file-read helpers for kdbperf
// Dependencies: tools/defogger/capture/perf/abi.asm, tools/defogger/capture/perf/sys.asm
// Regions: rodata, text

import "defogger/capture/perf/abi.asm" as pabi
import "defogger/capture/perf/sys.asm" as psys

if_arch x86
    bits 64
end

if_arch x86_64
    contract out_str
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r11, flags
        stack_max 0
        stack_net 0
    end
    contract out_cstr
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r11, flags
        stack_max 8
        stack_net 0
    end
    contract out_nl
        inputs    none
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r11, flags
        stack_max 16
        stack_net 0
    end
    contract out_dec64
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8, r11, flags
        stack_max 48
        stack_net 0
    end
    contract out_hex64
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8, r11, flags
        stack_max 48
        stack_net 0
    end
    contract out_read_file
        inputs    rdi, rsi, rdx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
end

region rodata, align=8
out_hex_tab: byte "0123456789abcdef"
out_nl_ch:   byte "\n"
end

region text, align=16
if_arch x86_64
    // out_str(rdi=ptr, rsi=len)
    out_str:
        mov rdx, rsi
        mov rsi, rdi
        mov edi, 1
        mov eax, pabi.SYS_WRITE
        syscall
        ret

    // out_cstr(rdi=cstr)
    out_cstr:
        mov rsi, rdi
        xor edx, edx
    .oc_len:
        cmp byte [rsi + rdx], 0
        je .oc_wr
        inc rdx
        jmp .oc_len
    .oc_wr:
        mov edi, 1
        mov eax, pabi.SYS_WRITE
        syscall
        ret

    // out_nl()
    out_nl:
        mov edi, 1
        lea rsi, [out_nl_ch]
        mov edx, 1
        mov eax, pabi.SYS_WRITE
        syscall
        ret

    // out_dec64(rdi=u64)
    out_dec64:
        sub rsp, 40
        mov rax, rdi
        lea rdi, [rsp + 32]
        xor ecx, ecx
        test rax, rax
        jnz .od_lp
        dec rdi
        mov byte [rdi], '0'
        mov ecx, 1
        jmp .od_wr
    .od_lp:
        mov r8d, 10
    .od_div:
        xor edx, edx
        div r8
        add dl, '0'
        dec rdi
        mov byte [rdi], dl
        inc ecx
        test rax, rax
        jnz .od_div
    .od_wr:
        mov rsi, rdi
        mov rdx, rcx
        mov edi, 1
        mov eax, pabi.SYS_WRITE
        syscall
        add rsp, 40
        ret

    // out_hex64(rdi=u64) -> prints "0x" + 16 lowercase hex digits
    out_hex64:
        sub rsp, 40
        mov byte [rsp + 0], '0'
        mov byte [rsp + 1], 'x'
        lea r8, [out_hex_tab]
        mov ecx, 16
        lea rsi, [rsp + 2]
    .oh_lp:
        rol rdi, 4
        mov eax, edi
        and eax, 0x0f
        mov al, byte [r8 + rax]
        mov byte [rsi], al
        inc rsi
        dec ecx
        jnz .oh_lp
        mov edi, 1
        mov rsi, rsp
        mov edx, 18
        mov eax, pabi.SYS_WRITE
        syscall
        add rsp, 40
        ret

    // out_read_file(rdi=path_cstr, rsi=buf, rdx=cap) -> rax=0 or -1, rdx=bytes_read
    out_read_file:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 8
        mov r12, rsi                    // buf
        mov r13, rdx                    // cap
        xor r14d, r14d                  // total = 0

        call psys.sys_openat_ro
        test rax, rax
        js .rf_err
        mov rbx, rax                    // fd

    .rf_lp:
        mov rdx, r13
        sub rdx, r14
        jz .rf_close
        mov rdi, rbx
        lea rsi, [r12 + r14]
        call psys.sys_read
        cmp rax, 0
        jle .rf_close
        add r14, rax
        jmp .rf_lp

    .rf_close:
        mov rdi, rbx
        call psys.sys_close
        xor eax, eax
        mov rdx, r14
        jmp .rf_ret
    .rf_err:
        mov rax, -1
        xor edx, edx
    .rf_ret:
        add rsp, 8
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
