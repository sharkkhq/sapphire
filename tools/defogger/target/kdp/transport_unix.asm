// tools/defogger/target/kdp/transport_unix.asm — Linux x86-64 Unix domain socket transport for KDP v1
// Connects to QEMU -chardev socket,path=...,server=on,wait=off and exchanges COBS-framed KDP packets.
// Dependencies: std/abi/linux.asm, std/os/linux.asm, tools/defogger/target/kdp/codec.asm
// Regions: text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "defogger/target/kdp/codec.asm" as codec

if_arch x86
    bits 64
end

SYS_POLL      = 7
SYS_NANOSLEEP = 35
SYS_SOCKET    = 41
SYS_CONNECT   = 42

if_arch x86_64
    contract unix_connect
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract unix_close
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16
        stack_net 0
    end
    contract unix_send_all
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract unix_send_cobs_frame
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract unix_recv_cobs_frame
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
end

region text
if_arch x86_64
    // unix_connect(path_cstr=rdi, retry_ms=rsi) -> rax (fd >= 0, or -errno)
    unix_connect:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 144                    // [rsp..rsp+109]=sockaddr_un(110B), [rsp+112..127]=timespec

        mov r12, rdi                    // path_cstr
        mov r13, rsi                    // remaining retry_ms

        // Zero sockaddr_un (112 bytes)
        mov rdi, rsp
        xor eax, eax
        mov ecx, 14
    .z_lp:
        mov qword [rdi], rax
        add rdi, 8
        dec ecx
        jnz .z_lp

        // sun_family = AF_UNIX (1)
        mov word [rsp + 0], sys.AF_UNIX
        // Copy path into sun_path (+2, max 107 chars + NUL)
        lea rdi, [rsp + 2]
        mov rsi, r12
        mov ecx, 107
    .cp_path:
        movzx eax, byte [rsi]
        mov byte [rdi], al
        test al, al
        jz .path_done
        inc rsi
        inc rdi
        dec ecx
        jnz .cp_path
    .path_done:
        // Compute addrlen = 2 + path_len + 1
        mov r14, rdi
        sub r14, rsp
        inc r14

    .try_conn:
        // socket(AF_UNIX, SOCK_STREAM, 0)
        mov eax, SYS_SOCKET
        mov edi, sys.AF_UNIX
        mov esi, sys.SOCK_STREAM
        xor edx, edx
        syscall
        test rax, rax
        js .ret_err
        mov rbx, rax                    // fd

        // connect(fd, &sockaddr_un, addrlen)
        mov eax, SYS_CONNECT
        mov rdi, rbx
        mov rsi, rsp
        mov rdx, r14
        syscall
        test rax, rax
        jz .ok

        // Failed: close fd and retry if retry_ms > 0
        mov r12, rax                    // save -errno
        mov rdi, rbx
        call linux.close
        test r13, r13
        jle .fail_saved
        // nanosleep(25ms)
        mov qword [rsp + 112], 0
        mov qword [rsp + 120], 25000000
        mov eax, SYS_NANOSLEEP
        lea rdi, [rsp + 112]
        xor esi, esi
        syscall
        sub r13, 25
        jmp .try_conn

    .ok:
        mov rax, rbx
        jmp .out
    .fail_saved:
        mov rax, r12
    .ret_err:
    .out:
        add rsp, 144
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // unix_close(fd=rdi) -> rax
    unix_close:
        call linux.close
        ret

    // unix_send_all(fd=rdi, buf=rsi, len=rdx) -> rax (0 on success, or -errno)
    unix_send_all:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
    .lp:
        test r13, r13
        jz .ok
        mov rdi, rbx
        mov rsi, r12
        mov rdx, r13
        call linux.write
        test rax, rax
        js .err
        jz .err_eof
        add r12, rax
        sub r13, rax
        jmp .lp
    .ok:
        xor eax, eax
        jmp .out
    .err_eof:
        mov rax, -sys.EPIPE
    .err:
    .out:
        pop r13
        pop r12
        pop rbx
        ret

    // unix_send_cobs_frame(fd=rdi, raw_buf=rsi, raw_len=rdx, cobs_buf=rcx) -> rax (0 or -errno)
    // cobs_buf must be >= 3680 bytes (caller-provided scratch, zero large stack frame).
    unix_send_cobs_frame:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rcx
        mov rdi, rsi
        mov rsi, rdx
        mov rdx, r12
        mov ecx, 3680
        call codec.cobs_encode
        test rax, rax
        js .fail_len
        mov rdi, rbx
        mov rsi, r12
        mov rdx, rax
        call unix_send_all
        jmp .out
    .fail_len:
        mov rax, -sys.EINVAL
    .out:
        pop r12
        pop rbx
        ret

    // unix_recv_cobs_frame(fd=rdi, out_raw=rsi, out_cap=rdx, timeout_ms=rcx, cobs_buf=r8) -> rax (decoded len or <0)
    // cobs_buf must be >= 3680 bytes (caller-provided scratch, zero large stack frame).
    unix_recv_cobs_frame:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 24                     // [rsp+0]=pollfd(8B), [rsp+8]=byte

        mov rbx, rdi                    // fd
        mov rbp, r8                     // cobs_buf
        mov r12, rsi                    // out_raw
        mov r13, rdx                    // out_cap
        mov r14, rcx                    // timeout_ms
        xor r15d, r15d                  // cobs_len

    .rx_lp:
        // poll(&pollfd, 1, timeout_ms)
        mov dword [rsp + 0], ebx
        mov word  [rsp + 4], sys.POLLIN
        mov word  [rsp + 6], 0
        mov eax, SYS_POLL
        mov rdi, rsp
        mov esi, 1
        mov rdx, r14
        syscall
        test rax, rax
        jle .timeout_or_err

        // read(fd, &byte, 1)
        mov rdi, rbx
        lea rsi, [rsp + 8]
        mov edx, 1
        call linux.read
        test rax, rax
        jle .eof_or_err

        movzx eax, byte [rsp + 8]
        test al, al
        jz .delim
        cmp r15d, 3648
        jae .overflow
        mov byte [rbp + r15], al
        inc r15d
        jmp .rx_lp

    .delim:
        test r15d, r15d
        jz .rx_lp                       // skip leading/empty 0x00 delimiter

        mov rdi, rbp
        mov rsi, r15
        mov rdx, r12
        mov rcx, r13
        call codec.cobs_decode
        jmp .out

    .timeout_or_err:
        mov rax, -sys.EAGAIN
        jmp .out
    .eof_or_err:
        mov rax, -sys.EIO
        jmp .out
    .overflow:
        mov rax, -sys.ERANGE
    .out:
        add rsp, 24
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
end
end
