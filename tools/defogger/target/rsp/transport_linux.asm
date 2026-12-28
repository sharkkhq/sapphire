// tools/defogger/target/rsp/transport_linux.asm — Linux x86-64 TCP (127.0.0.1) & Unix-domain socket transport for RSP
// Implements RspTransport vtable (read_fn, write_fn, close_fn) with optional hex transcript logging.
// Dependencies: std/abi/linux.asm, std/os/linux.asm, std/mem.hydro, std/str.hydro,
//               tools/defogger/target/rsp/types.asm, tools/defogger/target/rsp/proto.asm
// Regions: text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "defogger/target/rsp/types.asm" as t
import "defogger/target/rsp/proto.asm" as proto

if_arch x86
    bits 64
end

struct LinuxTransport
    fd:     i32                 // +0  socket fd (-1 if closed)
    log_fd: i32                 // +4  optional transcript log fd (-1 if disabled)
end
assert LinuxTransport.SIZE == 8

if_arch x86_64
    contract init_vtable
        inputs    rdi
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract connect_tcp_loopback
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract connect_unix
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract set_log_fd
        inputs    rdi, rsi
        outputs   none
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _log_bytes
        inputs    rdi, rsi, rdx, rcx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1120
        stack_net 0
    end
    contract read_fn
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1200
        stack_net 0
    end
    contract write_fn
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1200
        stack_net 0
    end
    contract close_fn
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
end

region text
if_arch x86_64
    // init_vtable(vt=rdi) -> fills RspTransport with Linux socket callbacks
    init_vtable:
        lea rax, [read_fn]
        mov qword [rdi + t.RspTransport.read_fn], rax
        lea rax, [write_fn]
        mov qword [rdi + t.RspTransport.write_fn], rax
        lea rax, [close_fn]
        mov qword [rdi + t.RspTransport.close_fn], rax
        ret

    // set_log_fd(tr=rdi, log_fd=esi)
    set_log_fd:
        mov dword [rdi + LinuxTransport.log_fd], esi
        ret

    // Internal helper: _log_bytes(fd=edi, dir_ch=esi, buf=rdx, len=rcx)
    // Writes "<dir_ch> <hex>\n" in chunks up to 512 raw bytes per line.
    _log_bytes:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 1056           // 2 + 1024 + 1 = 1027 bytes
        mov r12d, edi           // log_fd
        mov r13d, esi           // dir_ch ('>' or '<')
        mov r14, rdx            // buf
        mov r15, rcx            // rem
    .lp:
        test r15, r15
        jz .done
        mov rbx, r15
        cmp rbx, 512
        jbe .len_ok
        mov ebx, 512
    .len_ok:
        mov byte [rsp + 0], r13b
        mov byte [rsp + 1], ' '
        lea rdi, [rsp + 2]
        mov rsi, r14
        mov rdx, rbx
        call proto.hex_encode
        mov byte [rsp + 2 + rax], 10
        lea rdx, [rax + 3]
        mov edi, r12d
        lea rsi, [rsp]
        call linux.write_all
        add r14, rbx
        sub r15, rbx
        jmp .lp
    .done:
        add rsp, 1056
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // connect_tcp_loopback(tr=rdi, port=esi) -> rax = 0 or <0 (-errno)
    connect_tcp_loopback:
        push rbx
        push r12
        sub rsp, 32             // [rsp+0..15] = SockAddrIn, [rsp+16] = optval (4)
        mov r12, rdi
        mov ebx, esi            // host-order port
        mov dword [r12 + LinuxTransport.fd], -1
        mov dword [r12 + LinuxTransport.log_fd], -1

        // socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0)
        mov edi, sys.AF_INET
        mov esi, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
        xor edx, edx
        call linux.socket
        cmp rax, 0
        jl .done
        mov dword [r12 + LinuxTransport.fd], eax

        // Set TCP_NODELAY = 1 for low-latency RSP framing
        mov dword [rsp + 16], 1
        mov edi, eax
        mov esi, sys.IPPROTO_TCP
        mov edx, sys.TCP_NODELAY
        lea rcx, [rsp + 16]
        mov r8d, 4
        call linux.setsockopt

        // Fill SockAddrIn for 127.0.0.1:port
        lea rdi, [rsp]
        mov esi, sys.SockAddrIn.SIZE
        call mem.zero
        mov word [rsp + sys.SockAddrIn.sin_family], sys.AF_INET
        // htons(port)
        mov eax, ebx
        rol ax, 8
        mov word [rsp + sys.SockAddrIn.sin_port], ax
        // 127.0.0.1 in network byte order = 0x0100007F
        mov dword [rsp + sys.SockAddrIn.sin_addr], 0x0100007F

        mov edi, dword [r12 + LinuxTransport.fd]
        lea rsi, [rsp]
        mov edx, sys.SockAddrIn.SIZE
        call linux.connect
        cmp rax, 0
        jge .ok
        // Close fd on connect failure
        push rax
        mov edi, dword [r12 + LinuxTransport.fd]
        call linux.close
        mov dword [r12 + LinuxTransport.fd], -1
        pop rax
        jmp .done
    .ok:
        xor eax, eax
    .done:
        add rsp, 32
        pop r12
        pop rbx
        ret

    // connect_unix(tr=rdi, path_cstr=rsi) -> rax = 0 or <0 (-errno)
    connect_unix:
        push rbx
        push r12
        push r13
        sub rsp, 128            // [rsp+0..109] = SockAddrUn
        mov r12, rdi
        mov r13, rsi            // path_cstr
        mov dword [r12 + LinuxTransport.fd], -1
        mov dword [r12 + LinuxTransport.log_fd], -1

        mov rdi, r13
        call str.len
        cmp rax, 107
        ja .inval
        mov rbx, rax            // path_len

        mov edi, sys.AF_UNIX
        mov esi, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
        xor edx, edx
        call linux.socket
        cmp rax, 0
        jl .done
        mov dword [r12 + LinuxTransport.fd], eax

        lea rdi, [rsp]
        mov esi, sys.SockAddrUn.SIZE
        call mem.zero
        mov word [rsp + sys.SockAddrUn.sun_family], sys.AF_UNIX
        lea rdi, [rsp + sys.SockAddrUn.sun_path]
        mov rsi, r13
        mov rdx, rbx
        call mem.copy

        mov edi, dword [r12 + LinuxTransport.fd]
        lea rsi, [rsp]
        lea edx, [ebx + 3]      // 2 (family) + path_len + 1 (NUL)
        call linux.connect
        cmp rax, 0
        jge .ok
        push rax
        mov edi, dword [r12 + LinuxTransport.fd]
        call linux.close
        mov dword [r12 + LinuxTransport.fd], -1
        pop rax
        jmp .done
    .inval:
        mov rax, -sys.EINVAL
        jmp .done
    .ok:
        xor eax, eax
    .done:
        add rsp, 128
        pop r13
        pop r12
        pop rbx
        ret

    // read_fn(ud=rdi, buf=rsi, cap=rdx) -> rax = bytes_read (>0), 0=EOF, <0=-errno
    read_fn:
        push rbx
        push r12
        push r13
        mov r12, rdi            // LinuxTransport*
        mov r13, rsi            // buf
        mov rbx, rdx            // cap
    .retry:
        mov edi, dword [r12 + LinuxTransport.fd]
        mov rsi, r13
        mov rdx, rbx
        call linux.read
        cmp rax, -sys.EINTR
        je .retry
        cmp rax, 0
        jle .done
        mov edi, dword [r12 + LinuxTransport.log_fd]
        cmp edi, 0
        jl .done
        push rax
        mov esi, '<'
        mov rdx, r13
        mov rcx, rax
        call _log_bytes
        pop rax
    .done:
        pop r13
        pop r12
        pop rbx
        ret

    // write_fn(ud=rdi, buf=rsi, len=rdx) -> rax = bytes_written (>0) or <0=-errno
    write_fn:
        push rbx
        push r12
        push r13
        mov r12, rdi
        mov r13, rsi
        mov rbx, rdx
    .retry:
        mov edi, dword [r12 + LinuxTransport.fd]
        mov rsi, r13
        mov rdx, rbx
        call linux.write
        cmp rax, -sys.EINTR
        je .retry
        cmp rax, 0
        jle .done
        mov edi, dword [r12 + LinuxTransport.log_fd]
        cmp edi, 0
        jl .done
        push rax
        mov esi, '>'
        mov rdx, r13
        mov rcx, rax
        call _log_bytes
        pop rax
    .done:
        pop r13
        pop r12
        pop rbx
        ret

    // close_fn(ud=rdi) -> rax = 0 or <0
    close_fn:
        push r12
        mov r12, rdi
        mov edi, dword [r12 + LinuxTransport.fd]
        cmp edi, 0
        jl .already
        call linux.close
        mov dword [r12 + LinuxTransport.fd], -1
        pop r12
        ret
    .already:
        xor eax, eax
        pop r12
        ret
end
end
