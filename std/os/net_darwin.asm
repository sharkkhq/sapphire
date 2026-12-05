// std/os/net_darwin.asm — Layer 2: macOS ARM64 BSD TCP/UDP Networking (raw XNU syscalls)
// Target: `darwin_a64` (Apple Silicon ARM64).
// Dependencies: Layer 0 (std/abi/darwin.asm), Layer 2 (std/os/darwin.asm).
// Zero libc, zero hidden globals, 0 bytes emitted on import, 100% contract-verified.
//
// Matches std/os/net_linux.asm core surface:
//   net_tcp_listen(ipv4_net_u32, port_host_u16, backlog) -> listen_fd or -errno
//   net_tcp_accept(listen_fd, nonblock_flag)             -> client_fd or -errno
//   net_tcp_connect(ipv4_net_u32, port_host_u16)         -> sock_fd or -errno
//   net_send_all(fd, buf, len)                           -> bytes sent or -errno
//   net_recv_some(fd, buf, len)                          -> bytes read, 0=EOF, or -errno
//   net_getsockname_port(fd)                             -> host-order u16 port or -errno
//   net_set_nonblock(fd)                                 -> 0 or -errno

import "../abi/darwin.asm" as dar
import "../net/http.asm" as http
import "../net/dns.asm" as dns
import "darwin.asm" as dos
import "kqueue_darwin.asm" as kq

if_abi darwin_a64

contract net_set_nonblock
    inputs    x0
    outputs   x0
    clobbers  x1, x2, x9, x16, flags
    stack_max 16
    stack_net 0
end

contract net_getsockname_port
    inputs    x0
    outputs   x0
    clobbers  x1, x2, x9, x16, flags
    stack_max 48
    stack_net 0
end

contract net_tcp_listen
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x5, x9, x16, flags
    stack_max 112
    stack_net 0
end

contract net_tcp_accept
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2, x9, x16, flags
    stack_max 48
    stack_net 0
end

contract net_tcp_connect
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x3, x9, x16, flags
    stack_max 96
    stack_net 0
end

contract net_send_all
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x5, x9, x16, flags
    stack_max 64
    stack_net 0
end

contract net_recv_some
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x5, x9, x16, flags
    stack_max 16
    stack_net 0
end

contract net_resolve_ipv4
    inputs    x0
    outputs   x0
    clobbers  x1..x16, flags
    stack_max 1280
    stack_net 0
end

region text, align=16

// net_set_nonblock(x0=fd) -> x0=0 or -errno
align 4
net_set_nonblock:
    mov x9, x0
    mov x1, dar.F_GETFL
    mov x2, 0
    mov x16, dar.SYS_FCNTL
    svc 0x80
    b.cs .snb_err
    orr x2, x0, dar.O_NONBLOCK
    mov x0, x9
    mov x1, dar.F_SETFL
    mov x16, dar.SYS_FCNTL
    svc 0x80
    b.cs .snb_err
    mov x0, 0
    ret
.snb_err:
    neg x0, x0
    ret

// net_getsockname_port(x0=fd) -> x0=host_u16_port or -errno
align 4
net_getsockname_port:
    frame locals(sa: dar.SockAddrIn, slen: u32), align 16
        mov w9, dar.SockAddrIn.SIZE
        str w9, [sp, frame.slen]
        add x1, sp, frame.sa
        add x2, sp, frame.slen
        mov x16, dar.SYS_GETSOCKNAME
        svc 0x80
        b.cs .gsn_err
        ldrh w0, [sp, frame.sa + dar.SockAddrIn.sin_port]
        rev16 w0, w0                    // network big-endian -> host u16
        b .gsn_done
    .gsn_err:
        neg x0, x0
    .gsn_done:
    end
    ret

// net_tcp_listen(x0=ipv4_net_u32, x1=port_host_u16, x2=backlog) -> x0=listen_fd or -errno
align 4
net_tcp_listen:
    frame save x19..x22, x29, x30, locals(sa: dar.SockAddrIn, one: u32), align 16
        mov w19, w0                     // ipv4_net
        mov w20, w1                     // port_host
        mov w21, w2                     // backlog

        mov x0, dar.AF_INET
        mov x1, dar.SOCK_STREAM
        mov x2, 0
        mov x16, dar.SYS_SOCKET
        svc 0x80
        b.cs .tl_err
        mov x22, x0                     // fd

        // setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, 4)
        mov w9, 1
        str w9, [sp, frame.one]
        mov x0, x22
        mov x1, dar.SOL_SOCKET
        mov x2, dar.SO_REUSEADDR
        add x3, sp, frame.one
        mov x4, 4
        mov x16, dar.SYS_SETSOCKOPT
        svc 0x80

        // Fill Darwin SockAddrIn (sin_len=16, sin_family=AF_INET)
        str xzr, [sp, frame.sa + 0]
        str xzr, [sp, frame.sa + 8]
        mov w9, dar.SockAddrIn.SIZE
        strb w9, [sp, frame.sa + dar.SockAddrIn.sin_len]
        mov w9, dar.AF_INET
        strb w9, [sp, frame.sa + dar.SockAddrIn.sin_family]
        rev16 w9, w20
        strh w9, [sp, frame.sa + dar.SockAddrIn.sin_port]
        str w19, [sp, frame.sa + dar.SockAddrIn.sin_addr]

        // bind(fd, &sa, 16)
        mov x0, x22
        add x1, sp, frame.sa
        mov x2, dar.SockAddrIn.SIZE
        mov x16, dar.SYS_BIND
        svc 0x80
        b.cs .tl_close_err

        // listen(fd, backlog)
        mov x0, x22
        mov w1, w21
        mov x16, dar.SYS_LISTEN
        svc 0x80
        b.cs .tl_close_err

        mov x0, x22
        b .tl_done
    .tl_close_err:
        neg x19, x0
        mov x0, x22
        bl dos.close
        mov x0, x19
        b .tl_done
    .tl_err:
        neg x0, x0
    .tl_done:
    end
    ret

// net_tcp_accept(x0=listen_fd, x1=nonblock_flag) -> x0=client_fd or -errno
align 4
net_tcp_accept:
    frame save x19, x20, x29, x30, align 16
        mov x19, x0
        mov x20, x1
    .ta_retry:
        mov x0, x19
        mov x1, 0
        mov x2, 0
        mov x16, dar.SYS_ACCEPT
        svc 0x80
        b.cs .ta_chk
        cbz x20, .ta_done
        mov x19, x0
        bl net_set_nonblock
        mov x0, x19
        b .ta_done
    .ta_chk:
        cmp x0, dar.EINTR
        b.eq .ta_retry
        neg x0, x0
    .ta_done:
    end
    ret

// net_tcp_connect(x0=ipv4_net_u32, x1=port_host_u16) -> x0=sock_fd or -errno
align 4
net_tcp_connect:
    frame save x19..x21, x29, x30, locals(sa: dar.SockAddrIn), align 16
        mov w19, w0                     // ipv4_net
        mov w20, w1                     // port_host

        mov x0, dar.AF_INET
        mov x1, dar.SOCK_STREAM
        mov x2, 0
        mov x16, dar.SYS_SOCKET
        svc 0x80
        b.cs .tc_err
        mov x21, x0                     // fd

        str xzr, [sp, frame.sa + 0]
        str xzr, [sp, frame.sa + 8]
        mov w9, dar.SockAddrIn.SIZE
        strb w9, [sp, frame.sa + dar.SockAddrIn.sin_len]
        mov w9, dar.AF_INET
        strb w9, [sp, frame.sa + dar.SockAddrIn.sin_family]
        rev16 w9, w20
        strh w9, [sp, frame.sa + dar.SockAddrIn.sin_port]
        str w19, [sp, frame.sa + dar.SockAddrIn.sin_addr]

    .tc_retry:
        mov x0, x21
        add x1, sp, frame.sa
        mov x2, dar.SockAddrIn.SIZE
        mov x16, dar.SYS_CONNECT
        svc 0x80
        b.cs .tc_chk
        mov x0, x21
        b .tc_done
    .tc_chk:
        cmp x0, dar.EINTR
        b.eq .tc_retry
        neg x19, x0
        mov x0, x21
        bl dos.close
        mov x0, x19
        b .tc_done
    .tc_err:
        neg x0, x0
    .tc_done:
    end
    ret

// net_send_all(x0=fd, x1=buf, x2=len) -> x0=total_sent or -errno
align 4
net_send_all:
    frame save x19..x22, align 16
        mov x19, x0                     // fd
        mov x20, x1                     // cur ptr
        mov x21, x2                     // rem
        mov x22, 0                      // total sent
    .ns_lp:
        cbz x21, .ns_ok
        mov x0, x19
        mov x1, x20
        mov x2, x21
        mov x3, 0                       // flags
        mov x4, 0                       // dest_addr
        mov x5, 0                       // addrlen
        mov x16, dar.SYS_SENDTO
        svc 0x80
        b.cs .ns_chk
        add x20, x20, x0
        sub x21, x21, x0
        add x22, x22, x0
        b .ns_lp
    .ns_chk:
        cmp x0, dar.EINTR
        b.eq .ns_lp
        neg x0, x0
        b .ns_done
    .ns_ok:
        mov x0, x22
    .ns_done:
    end
    ret

// net_recv_some(x0=fd, x1=buf, x2=len) -> x0=bytes_read (0=EOF) or -errno
align 4
net_recv_some:
    mov x9, x0
.nr_retry:
    mov x0, x9
    mov x3, 0
    mov x4, 0
    mov x5, 0
    mov x16, dar.SYS_RECVFROM
    svc 0x80
    b.cs .nr_chk
    ret
.nr_chk:
    cmp x0, dar.EINTR
    b.eq .nr_retry
    neg x0, x0
    ret

end

// Optional DNS resolver region (`emit net.dns_text` alongside `http.text`, `dns.text`, `kq.text`)
region dns_text, align=16

// net_resolve_ipv4(x0=host_cstr) -> x0=net-order IPv4 u32 (0..0xffffffff) or -1 on error
// Handles "localhost", dotted-quad IPv4 directly, or live UDP DNS A-record query to 1.1.1.1:53 (2s kqueue timeout).
align 4
net_resolve_ipv4:
    frame save x19..x22, x29, x30, locals(pkt: u8[512], resp: u8[512], sa: dar.SockAddrIn, kev: dar.Kevent), align 16
        mov x19, x0
        mov x1, 0
    .r_len:
        ldrb w4, [x19, x1]
        cbz w4, .r_gotlen
        add x1, x1, 1
        b .r_len
    .r_gotlen:
        // Fast path: "localhost" (9 bytes) -> 127.0.0.1 (0x0100007f net-order LE)
        cmp x1, 9
        b.ne .r_tryip
        ldr w4, [x19]
        movz w5, 0x6f6c
        movk w5, 0x6163, lsl 16         // "loca"
        cmp w4, w5
        b.ne .r_tryip
        ldr w4, [x19, 4]
        movz w5, 0x686c
        movk w5, 0x736f, lsl 16         // "lhos"
        cmp w4, w5
        b.ne .r_tryip
        ldrb w4, [x19, 8]
        cmp w4, 't'
        b.ne .r_tryip
        movz w0, 0x007f
        movk w0, 0x0100, lsl 16
        b .r_done

    .r_tryip:
        mov x0, x19
        bl http.http_parse_ipv4
        cmp x0, 0
        b.ge .r_done

        // Build UDP DNS A-record query packet
        add x0, sp, frame.pkt
        mov x1, 512
        mov w2, 0x4b59                  // txid "KY"
        mov x3, x19
        bl dns.dns_build_query_a
        cmp x0, 0
        b.lt .r_fail
        mov x20, x0                     // pkt_len

        // socket(AF_INET, SOCK_DGRAM, 0)
        mov x0, dar.AF_INET
        mov x1, dar.SOCK_DGRAM
        mov x2, 0
        mov x16, dar.SYS_SOCKET
        svc 0x80
        b.cs .r_fail
        mov x21, x0                     // udp fd

        // Destination: 1.1.1.1:53 (Darwin SockAddrIn)
        str xzr, [sp, frame.sa + 0]
        str xzr, [sp, frame.sa + 8]
        mov w4, dar.SockAddrIn.SIZE
        strb w4, [sp, frame.sa + dar.SockAddrIn.sin_len]
        mov w4, dar.AF_INET
        strb w4, [sp, frame.sa + dar.SockAddrIn.sin_family]
        mov w4, 0x3500                  // htons(53)
        strh w4, [sp, frame.sa + dar.SockAddrIn.sin_port]
        mov w4, 0x01010101              // 1.1.1.1 (single logical-imm MOV!)
        str w4, [sp, frame.sa + dar.SockAddrIn.sin_addr]

        // sendto(fd, pkt, pkt_len, 0, &sa, 16)
        mov x0, x21
        add x1, sp, frame.pkt
        mov x2, x20
        mov x3, 0
        add x4, sp, frame.sa
        mov x5, dar.SockAddrIn.SIZE
        mov x16, dar.SYS_SENDTO
        svc 0x80
        b.cs .r_fail_fd

        // Wait up to 2000 ms for UDP reply via XNU kqueue
        bl kq.kq_create
        cmp x0, 0
        b.lt .r_fail_fd
        mov x22, x0                     // kq_fd
        mov x1, x21
        mov x2, 0
        bl kq.kq_add_read
        cbnz x0, .r_fail_kq
        mov x0, x22
        add x1, sp, frame.kev
        mov x2, 1
        mov x3, 2000                    // 2000 ms timeout
        bl kq.kq_wait_ms
        mov x20, x0
        mov x0, x22
        bl dos.close
        cmp x20, 1
        b.lt .r_fail_fd

        // recvfrom(fd, resp, 512, 0, NULL, NULL)
        mov x0, x21
        add x1, sp, frame.resp
        mov x2, 512
        mov x3, 0
        mov x4, 0
        mov x5, 0
        mov x16, dar.SYS_RECVFROM
        svc 0x80
        b.cs .r_fail_fd
        mov x20, x0                     // resp_len

        mov x0, x21
        bl dos.close

        add x0, sp, frame.resp
        mov x1, x20
        mov w2, 0x4b59
        bl dns.dns_parse_response_a
        b .r_done

    .r_fail_kq:
        mov x0, x22
        bl dos.close
    .r_fail_fd:
        mov x0, x21
        bl dos.close
    .r_fail:
        mov x0, -1
    .r_done:
    end
    ret

end

end
