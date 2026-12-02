// std/os/net_linux.asm — Layer 2: Dual-Arch Linux TCP/UDP Networking & DNS Resolver
// Dependencies: Layer 0 (std/abi/linux.asm), Layer 1 (std/net/http.asm, std/net/dns.asm), Layer 2 (std/os/linux.asm)
// Regions: text
//
// Supported on BOTH x86_64 and aarch64!
// Provides clean zero-dependency socket helpers:
//   net_tcp_listen(ipv4_net_u32, port_host_u16, backlog) -> listen_fd or -errno
//   net_tcp_accept(listen_fd, nonblock_flag)             -> client_fd or -errno
//   net_tcp_connect(ipv4_net_u32, port_host_u16)         -> sock_fd or -errno
//   net_send_all(fd, buf, len)                           -> bytes sent or -errno
//   net_recv_some(fd, buf, len)                          -> bytes read, 0=EOF, or -errno
//   net_resolve_ipv4(host_cstr)                          -> net-order IPv4 u32 or -1
//     (handles "localhost", dotted-quad IPv4 directly, or live UDP DNS A-record query to 1.1.1.1:53)

import "../abi/linux.asm" as sys
import "../net/http.asm" as http
import "../net/dns.asm" as dns
import "linux.asm" as linux

if_arch x86
    bits 64
end

if_arch x86_64
    contract net_tcp_listen
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract net_tcp_accept
        inputs    rdi, rsi
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract net_tcp_connect
        inputs    rdi, rsi
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract net_send_all
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract net_recv_some
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16
        stack_net 0
    end
    contract net_resolve_ipv4
        inputs    rdi
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1280
        stack_net 0
    end
elseif_arch aarch64
    contract net_tcp_listen
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x0..x12, flags
        stack_max 96
        stack_net 0
    end
    contract net_tcp_accept
        inputs    x0, x1
        outputs   x0
        clobbers  x0..x10, flags
        stack_max 32
        stack_net 0
    end
    contract net_tcp_connect
        inputs    x0, x1
        outputs   x0
        clobbers  x0..x12, flags
        stack_max 80
        stack_net 0
    end
    contract net_send_all
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x0..x12, flags
        stack_max 48
        stack_net 0
    end
    contract net_recv_some
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x0..x10, flags
        stack_max 16
        stack_net 0
    end
    contract net_resolve_ipv4
        inputs    x0
        outputs   x0
        clobbers  x0..x15, flags
        stack_max 1280
        stack_net 0
    end
else
    assert 0
end

region text
if_arch x86_64
    // net_tcp_listen(rdi=ipv4_net_u32, rsi=port_host_u16, rdx=backlog) -> rax=fd or -errno
    align 16
    net_tcp_listen:
        frame save rbx, r12, r13, r14, locals(sa: sys.SockAddrIn, one: u32), align 16
            mov r12d, edi               // ipv4_net
            mov r13d, esi               // port_host
            mov r14d, edx               // backlog

            mov edi, sys.AF_INET
            mov esi, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
            xor edx, edx
            call linux.socket
            test rax, rax
            js .ret
            mov rbx, rax                // fd

            // SO_REUSEADDR = 1
            mov dword [rsp + frame.one], 1
            mov rdi, rbx
            mov esi, sys.SOL_SOCKET
            mov edx, sys.SO_REUSEADDR
            lea rcx, [rsp + frame.one]
            mov r8d, 4
            call linux.setsockopt

            // Build SockAddrIn (port big-endian)
            mov qword [rsp + frame.sa + 0], 0
            mov qword [rsp + frame.sa + 8], 0
            mov word [rsp + frame.sa + sys.SockAddrIn.sin_family], sys.AF_INET
            mov eax, r13d
            bswap eax
            shr eax, 16
            mov [rsp + frame.sa + sys.SockAddrIn.sin_port], ax
            mov [rsp + frame.sa + sys.SockAddrIn.sin_addr], r12d

            mov rdi, rbx
            lea rsi, [rsp + frame.sa]
            mov edx, sys.SockAddrIn.SIZE
            call linux.bind
            test rax, rax
            js .fail_close

            mov rdi, rbx
            mov esi, r14d
            call linux.listen
            test rax, rax
            js .fail_close

            mov rax, rbx
            jmp .ret
        .fail_close:
            mov r12, rax
            mov rdi, rbx
            call linux.close
            mov rax, r12
        .ret:
        end
        ret

    // net_tcp_accept(rdi=listen_fd, rsi=nonblock_bool) -> rax=client_fd or -errno (sets TCP_NODELAY)
    align 16
    net_tcp_accept:
        frame save rbx, locals(one: u32), align 16
            mov ecx, sys.SOCK_CLOEXEC
            test esi, esi
            jz .go
            or ecx, sys.SOCK_NONBLOCK
        .go:
            xor esi, esi
            xor edx, edx
            call linux.accept4
            test rax, rax
            js .ret
            mov rbx, rax
            mov dword [rsp + frame.one], 1
            mov rdi, rbx
            mov esi, sys.IPPROTO_TCP
            mov edx, sys.TCP_NODELAY
            lea rcx, [rsp + frame.one]
            mov r8d, 4
            call linux.setsockopt
            mov rax, rbx
        .ret:
        end
        ret

    // net_tcp_connect(rdi=ipv4_net_u32, rsi=port_host_u16) -> rax=fd or -errno (sets TCP_NODELAY)
    align 16
    net_tcp_connect:
        frame save rbx, r12, r13, locals(sa: sys.SockAddrIn, one: u32), align 16
            mov r12d, edi
            mov r13d, esi

            mov edi, sys.AF_INET
            mov esi, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
            xor edx, edx
            call linux.socket
            test rax, rax
            js .ret
            mov rbx, rax

            mov qword [rsp + frame.sa + 0], 0
            mov qword [rsp + frame.sa + 8], 0
            mov word [rsp + frame.sa + sys.SockAddrIn.sin_family], sys.AF_INET
            mov eax, r13d
            bswap eax
            shr eax, 16
            mov [rsp + frame.sa + sys.SockAddrIn.sin_port], ax
            mov [rsp + frame.sa + sys.SockAddrIn.sin_addr], r12d

            mov rdi, rbx
            lea rsi, [rsp + frame.sa]
            mov edx, sys.SockAddrIn.SIZE
            call linux.connect
            test rax, rax
            js .fail_close
            mov dword [rsp + frame.one], 1
            mov rdi, rbx
            mov esi, sys.IPPROTO_TCP
            mov edx, sys.TCP_NODELAY
            lea rcx, [rsp + frame.one]
            mov r8d, 4
            call linux.setsockopt
            mov rax, rbx
            jmp .ret
        .fail_close:
            mov r12, rax
            mov rdi, rbx
            call linux.close
            mov rax, r12
        .ret:
        end
        ret

    // net_send_all(rdi=fd, rsi=buf, rdx=len) -> rax=total_sent or -errno (uses MSG_NOSIGNAL!)
    align 16
    net_send_all:
        frame save rbx, r12, r13, r14, align 16
            mov rbx, rdi                // fd
            mov r12, rsi                // cur
            mov r13, rdx                // rem
            mov r14, rdx                // total
        .lp:
            test r13, r13
            jz .ok
            mov rdi, rbx
            mov rsi, r12
            mov rdx, r13
            mov ecx, sys.MSG_NOSIGNAL
            xor r8d, r8d
            xor r9d, r9d
            call linux.sendto
            test rax, rax
            jg .adv
            jz .eio
            cmp rax, -sys.EINTR
            je .lp
            jmp .ret
        .adv:
            add r12, rax
            sub r13, rax
            jmp .lp
        .eio:
            mov rax, -sys.EIO
            jmp .ret
        .ok:
            mov rax, r14
        .ret:
        end
        ret

    // net_recv_some(rdi=fd, rsi=buf, rdx=len) -> rax=bytes_read, 0=EOF, or -errno
    align 16
    net_recv_some:
        frame align 16
            xor ecx, ecx
            xor r8d, r8d
            xor r9d, r9d
            call linux.recvfrom
        end
        ret

    // net_resolve_ipv4(rdi=host_cstr) -> rax=net-order u32 IPv4 or -1
    align 16
    net_resolve_ipv4:
        frame save rbx, r12, r13, locals(pkt: u8[512], resp: u8[512], sa: sys.SockAddrIn, pfd: sys.PollFd), align 16
            mov r12, rdi
            // Compute length
            xor rsi, rsi
        .ln:
            cmp byte [r12 + rsi], 0
            je .got_ln
            add rsi, 1
            jmp .ln
        .got_ln:
            // Fast path 1: "localhost" -> 127.0.0.1 (0x0100007f)
            cmp rsi, 9
            jne .try_ip
            cmp dword [r12], 0x61636f6c         // "loca"
            jne .try_ip
            cmp dword [r12 + 4], 0x736f686c     // "lhos"
            jne .try_ip
            cmp byte [r12 + 8], 't'
            jne .try_ip
            mov eax, 0x0100007f
            jmp .ret
        .try_ip:
            // Fast path 2: dotted-quad IPv4
            mov rdi, r12
            call http.http_parse_ipv4
            test rax, rax
            jns .ret

            // Path 3: Live RFC 1035 UDP DNS A-record query to 1.1.1.1:53 (timeout 2000 ms)
            lea rdi, [rsp + frame.pkt]
            mov esi, 512
            mov edx, 0x4b59                     // TXID "KY"
            mov rcx, r12
            call dns.dns_build_query_a
            test rax, rax
            js .fail
            mov r13, rax                        // query_len

            mov edi, sys.AF_INET
            mov esi, sys.SOCK_DGRAM | sys.SOCK_CLOEXEC
            xor edx, edx
            call linux.socket
            test rax, rax
            js .fail
            mov rbx, rax

            mov qword [rsp + frame.sa + 0], 0
            mov qword [rsp + frame.sa + 8], 0
            mov word [rsp + frame.sa + sys.SockAddrIn.sin_family], sys.AF_INET
            mov word [rsp + frame.sa + sys.SockAddrIn.sin_port], 0x3500     // port 53 BE
            mov dword [rsp + frame.sa + sys.SockAddrIn.sin_addr], 0x01010101 // 1.1.1.1

            mov rdi, rbx
            lea rsi, [rsp + frame.pkt]
            mov rdx, r13
            xor ecx, ecx
            lea r8, [rsp + frame.sa]
            mov r9d, sys.SockAddrIn.SIZE
            call linux.sendto
            test rax, rax
            js .fail_close

            // Poll up to 2000 ms for UDP reply
            mov [rsp + frame.pfd + sys.PollFd.fd], ebx
            mov word [rsp + frame.pfd + sys.PollFd.events], sys.POLLIN
            mov word [rsp + frame.pfd + sys.PollFd.revents], 0
            lea rdi, [rsp + frame.pfd]
            mov esi, 1
            mov edx, 2000
            call linux.poll
            cmp rax, 1
            jne .fail_close

            mov rdi, rbx
            lea rsi, [rsp + frame.resp]
            mov edx, 512
            xor ecx, ecx
            xor r8d, r8d
            xor r9d, r9d
            call linux.recvfrom
            mov r13, rax
            mov rdi, rbx
            call linux.close
            cmp r13, 12
            jl .fail

            lea rdi, [rsp + frame.resp]
            mov rsi, r13
            mov edx, 0x4b59
            call dns.dns_parse_response_a
            jmp .ret
        .fail_close:
            mov rdi, rbx
            call linux.close
        .fail:
            mov rax, -1
        .ret:
        end
        ret

elseif_arch aarch64
    align 4
    net_tcp_listen:
        frame save x19, x20, x21, x22, x30, locals(sa: sys.SockAddrIn, one: u32), align 16
            mov w19, w0
            mov w20, w1
            mov w21, w2

            mov x0, sys.AF_INET
            movi x1, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
            mov x2, 0
            bl linux.socket
            cmp x0, 0
            b.lt .ret
            mov x22, x0

            mov w4, 1
            str w4, [sp, frame.one]
            mov x0, x22
            mov x1, sys.SOL_SOCKET
            mov x2, sys.SO_REUSEADDR
            add x3, sp, frame.one
            mov x4, 4
            bl linux.setsockopt

            stp xzr, xzr, [sp, frame.sa]
            mov w4, sys.AF_INET
            strh w4, [sp, frame.sa + sys.SockAddrIn.sin_family]
            rev16 w5, w20
            strh w5, [sp, frame.sa + sys.SockAddrIn.sin_port]
            str w19, [sp, frame.sa + sys.SockAddrIn.sin_addr]

            mov x0, x22
            add x1, sp, frame.sa
            mov x2, sys.SockAddrIn.SIZE
            bl linux.bind
            cmp x0, 0
            b.lt .fc

            mov x0, x22
            mov w1, w21
            bl linux.listen
            cmp x0, 0
            b.lt .fc

            mov x0, x22
            b .ret
        .fc:
            mov x19, x0
            mov x0, x22
            bl linux.close
            mov x0, x19
        .ret:
        end
        ret

    align 4
    net_tcp_accept:
        frame save x30, align 16
            movi x3, sys.SOCK_CLOEXEC
            cbz w1, .go
            movi x4, sys.SOCK_NONBLOCK
            orr x3, x3, x4
        .go:
            mov x1, 0
            mov x2, 0
            bl linux.accept4
        end
        ret

    align 4
    net_tcp_connect:
        frame save x19, x20, x21, x30, locals(sa: sys.SockAddrIn), align 16
            mov w19, w0
            mov w20, w1

            mov x0, sys.AF_INET
            movi x1, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
            mov x2, 0
            bl linux.socket
            cmp x0, 0
            b.lt .ret
            mov x21, x0

            stp xzr, xzr, [sp, frame.sa]
            mov w4, sys.AF_INET
            strh w4, [sp, frame.sa + sys.SockAddrIn.sin_family]
            rev16 w5, w20
            strh w5, [sp, frame.sa + sys.SockAddrIn.sin_port]
            str w19, [sp, frame.sa + sys.SockAddrIn.sin_addr]

            mov x0, x21
            add x1, sp, frame.sa
            mov x2, sys.SockAddrIn.SIZE
            bl linux.connect
            cmp x0, 0
            b.lt .fc
            mov x0, x21
            b .ret
        .fc:
            mov x19, x0
            mov x0, x21
            bl linux.close
            mov x0, x19
        .ret:
        end
        ret

    align 4
    net_send_all:
        frame save x19, x20, x21, x22, x30, align 16
            mov x19, x0
            mov x20, x1
            mov x21, x2
            mov x22, x2
        .lp:
            cbz x21, .ok
            mov x0, x19
            mov x1, x20
            mov x2, x21
            movi x3, sys.MSG_NOSIGNAL
            mov x4, 0
            mov x5, 0
            bl linux.sendto
            cmp x0, 0
            b.gt .adv
            b.eq .eio
            cmn x0, sys.EINTR
            b.eq .lp
            b .ret
        .adv:
            add x20, x20, x0
            sub x21, x21, x0
            b .lp
        .eio:
            mov x0, -sys.EIO
            b .ret
        .ok:
            mov x0, x22
        .ret:
        end
        ret

    align 4
    net_recv_some:
        frame save x30, align 16
            mov x3, 0
            mov x4, 0
            mov x5, 0
            bl linux.recvfrom
        end
        ret

    align 4
    net_resolve_ipv4:
        frame save x19, x20, x21, x30, locals(pkt: u8[512], resp: u8[512], sa: sys.SockAddrIn, pfd: sys.PollFd), align 16
            mov x19, x0
            mov x1, 0
        .ln:
            ldrb w4, [x19, x1]
            cbz w4, .gl
            add x1, x1, 1
            b .ln
        .gl:
            cmp x1, 9
            b.ne .tip
            ldr w4, [x19]
            movi w5, 0x61636f6c
            cmp w4, w5
            b.ne .tip
            ldr w4, [x19, 4]
            movi w5, 0x736f686c
            cmp w4, w5
            b.ne .tip
            ldrb w4, [x19, 8]
            cmp w4, 't'
            b.ne .tip
            movi w0, 0x0100007f
            b .ret
        .tip:
            mov x0, x19
            bl http.http_parse_ipv4
            cmp x0, 0
            b.ge .ret

            add x0, sp, frame.pkt
            mov x1, 512
            movi x2, 0x4b59
            mov x3, x19
            bl dns.dns_build_query_a
            cmp x0, 0
            b.lt .fail
            mov x20, x0

            mov x0, sys.AF_INET
            movi x1, sys.SOCK_DGRAM | sys.SOCK_CLOEXEC
            mov x2, 0
            bl linux.socket
            cmp x0, 0
            b.lt .fail
            mov x21, x0

            add x4, sp, frame.sa
            stp xzr, xzr, [x4]
            mov w4, sys.AF_INET
            strh w4, [sp, frame.sa + sys.SockAddrIn.sin_family]
            movi w4, 0x3500
            strh w4, [sp, frame.sa + sys.SockAddrIn.sin_port]
            movi w4, 0x01010101
            str w4, [sp, frame.sa + sys.SockAddrIn.sin_addr]

            mov x0, x21
            add x1, sp, frame.pkt
            mov x2, x20
            mov x3, 0
            add x4, sp, frame.sa
            mov x5, sys.SockAddrIn.SIZE
            bl linux.sendto
            cmp x0, 0
            b.lt .fc

            str w21, [sp, frame.pfd + sys.PollFd.fd]
            mov w4, sys.POLLIN
            strh w4, [sp, frame.pfd + sys.PollFd.events]
            strh wzr, [sp, frame.pfd + sys.PollFd.revents]
            add x0, sp, frame.pfd
            mov x1, 1
            mov x2, 2000
            bl linux.poll
            cmp x0, 1
            b.ne .fc

            mov x0, x21
            add x1, sp, frame.resp
            mov x2, 512
            mov x3, 0
            mov x4, 0
            mov x5, 0
            bl linux.recvfrom
            mov x20, x0
            mov x0, x21
            bl linux.close
            cmp x20, 12
            b.lt .fail

            add x0, sp, frame.resp
            mov x1, x20
            movi x2, 0x4b59
            bl dns.dns_parse_response_a
            b .ret
        .fc:
            mov x0, x21
            bl linux.close
        .fail:
            mov x0, -1
        .ret:
        end
        ret
else
    assert 0
end
end
