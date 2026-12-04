// std/net/https.asm — Layer 2: Dual-Arch Linux TCP + TLS 1.3 + HTTP/1.1 Transport Glue
// Dependencies: std/net/tls13.asm, std/net/http.asm, std/os/net_linux.asm, std/os/linux.asm, std/crypto/csprng.asm.
// Emits 0 bytes on import. 100% pure portable `do ... end` (`aapcs64`, `sysv_x64`).
// Regions: text

import "std/net/tls13.asm" as tls
import "std/net/http.asm" as http
import "std/os/net_linux.asm" as net
import "std/os/linux.asm" as linux
import "std/crypto/csprng.asm" as csprng

if_arch x86
    bits 64
end

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// Internal helper: read exactly `n` bytes from `fd` into `dst`.
// Returns 1 on full read, 0 on clean EOF at byte 0, -1 on error or truncated EOF.
contract https_recv_exact
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 96
    stack_net 0
end

// hydro: function https_handshake_fd(conn: *tls.Tls13Conn, fd: i32, buf: *u8, buf_cap: usize): bool
contract https_handshake_fd
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 7424
    stack_net 0
end

// hydro: function https_send_fd(conn: *tls.Tls13Conn, fd: i32, data: *const u8, len: usize, rec_buf: *u8, rec_cap: usize): isize
contract https_send_fd
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 1280
    stack_net 0
end

// hydro: function https_recv_fd(conn: *tls.Tls13Conn, fd: i32, out: *u8, out_cap: usize, rec_buf: *u8, rec_cap: usize): isize
contract https_recv_fd
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 7424
    stack_net 0
end

// hydro: function https_close_fd(conn: *tls.Tls13Conn, fd: i32, rec_buf: *u8, rec_cap: usize)
contract https_close_fd
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 1216
    stack_net 0
end

// ============================================================================
// Implementation Region
// ============================================================================
region text, align=16

// ---- Internal: https_recv_exact(fd, dst, n) -> 1 (ok), 0 (clean EOF at byte 0), -1 (err) ----
align 16
https_recv_exact:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        let fd_s @ abi.s0, dst_s @ abi.s1, got_s @ abi.s2, want_s @ abi.s3, res_s @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            fd_s = a0
            dst_s = a1
            want_s = a2
            got_s = 0
            res_s = 1

            while got_s <u want_s do
                a0 = fd_s
                a1 = dst_s
                a1 += got_s
                a2 = want_s
                a2 -= got_s
                invoke net.net_recv_some
                if rv >s 0 then
                    got_s += rv
                else
                    if rv == 0 then
                        if got_s == 0 then
                            res_s = 0
                        else
                            res_s = -1
                        end
                        break
                    else
                        // Retry on -EINTR (-4)
                        t0 = -4
                        if rv ~= t0 then
                            res_s = -1
                            break
                        end
                    end
                end
            end
            rv = res_s
        end
        ret
    end

// ---- Public: https_handshake_fd(conn, fd, buf, buf_cap) -> bool ----
// Splits caller scratch `buf` into [0..half) for rx records and [half..buf_cap) for tx records.
// Recommend buf_cap >= 34000 (handles max 16645B rx record + full server tx flight).
align 16
https_handshake_fd:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, fd_s @ abi.s1, buf_s @ abi.s2
        let rx_cap_s @ abi.s3, tx_buf_s @ abi.s4, tx_cap_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(io: tls.Tls13Io, ok: u64), align 16
            conn_s = a0
            fd_s = a1
            buf_s = a2
            t0 = 0
            mem64[stack + frame.ok] = t0

            if a3 >=u 1024 then
                rx_cap_s = a3
                rx_cap_s >>= 1
                tx_buf_s = buf_s
                tx_buf_s += rx_cap_s
                tx_cap_s = a3
                tx_cap_s -= rx_cap_s

                // If client in INIT state, emit and send ClientHello first
                t0 = 1
                a0 = mem32[conn_s + tls.Tls13Conn.role]
                a1 = mem32[conn_s + tls.Tls13Conn.state]
                if a0 == tls.TLS_ROLE_CLIENT then
                    if a1 == tls.TLS_ST_INIT then
                        a0 = conn_s
                        a1 = tx_buf_s
                        a2 = tx_cap_s
                        invoke tls.tls13_client_start
                        if rv1 == 0 then
                            t0 = 0
                        else
                            a2 = rv0
                            a0 = fd_s
                            a1 = tx_buf_s
                            invoke net.net_send_all
                            if rv0 <s 0 then
                                t0 = 0
                            else
                                t0 = 1
                            end
                        end
                    end
                end

                // Drive record receive / feed / flush loop until TLS_ESTABLISHED
                if t0 ~= 0 then
                    a0 = 1
                    while a0 ~= 0 do
                        // Read 5-byte TLS record header
                        a0 = fd_s
                        a1 = buf_s
                        a2 = 5
                        invoke https_recv_exact
                        if rv0 ~= 1 then
                            break
                        end

                        // Parse frag_len (be16)
                        t0 = mem8[buf_s + 3]
                        t0 <<= 8
                        t1 = mem8[buf_s + 4]
                        t0 |= t1
                        t1 = t0
                        t1 += 5
                        if t1 >u rx_cap_s then
                            break
                        end

                        // Read frag_len payload bytes
                        if t0 ~= 0 then
                            a0 = fd_s
                            a1 = buf_s
                            a1 += 5
                            a2 = t0
                            invoke https_recv_exact
                            if rv0 ~= 1 then
                                break
                            end
                        end

                        // Prepare Tls13Io
                        mem64[stack + frame.io + tls.Tls13Io.tx_buf] = tx_buf_s
                        mem64[stack + frame.io + tls.Tls13Io.tx_cap] = tx_cap_s
                        t0 = 0
                        mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
                        mem64[stack + frame.io + tls.Tls13Io.app_buf] = t0
                        mem64[stack + frame.io + tls.Tls13Io.app_cap] = t0
                        mem64[stack + frame.io + tls.Tls13Io.app_len] = t0

                        // Compute rec_len = 5 + frag_len and feed record
                        t0 = mem8[buf_s + 3]
                        t0 <<= 8
                        t1 = mem8[buf_s + 4]
                        t0 |= t1
                        t0 += 5

                        a0 = conn_s
                        a1 = buf_s
                        a2 = t0
                        addr_stack @a3, frame.io
                        invoke tls.tls13_feed_record

                        // Flush any outgoing handshake records first (e.g. client Finished or server flight)
                        t1 = rv0
                        a2 = mem64[stack + frame.io + tls.Tls13Io.tx_len]
                        if a2 ~= 0 then
                            mem64[stack + frame.ok] = t1        // temporarily save status
                            a0 = fd_s
                            a1 = tx_buf_s
                            invoke net.net_send_all
                            if rv0 <s 0 then
                                t0 = 0
                                mem64[stack + frame.ok] = t0
                                break
                            end
                            t1 = mem64[stack + frame.ok]
                            t0 = 0
                            mem64[stack + frame.ok] = t0
                        end

                        if t1 == tls.TLS_ESTABLISHED then
                            t0 = 1
                            mem64[stack + frame.ok] = t0
                            break
                        end
                        if t1 ~= tls.TLS_OK then
                            break
                        end
                        a0 = 1
                    end
                end
            end

            rv0 = mem64[stack + frame.ok]
        end
        ret
    end

// ---- Public: https_send_fd(conn, fd, data, len, rec_buf, rec_cap) -> isize ----
align 16
https_send_fd:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, fd_s @ abi.s1, data_s @ abi.s2
        let len_s @ abi.s3, rbuf_s @ abi.s4, rcap_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(sent: u64, max_chunk: u64, res: u64), align 16
            conn_s = a0
            fd_s = a1
            data_s = a2
            len_s = a3
            rbuf_s = a4
            rcap_s = a5
            t0 = -1
            mem64[stack + frame.res] = t0

            if rcap_s >=u 23 then
                t0 = rcap_s
                t0 -= 22
                t1 = 16384
                if t0 >u t1 then
                    t0 = t1
                end
                mem64[stack + frame.max_chunk] = t0
                t0 = 0
                mem64[stack + frame.sent] = t0

                t1 = 1
                while t1 ~= 0 do
                    t0 = mem64[stack + frame.sent]
                    if t0 >=u len_s then
                        mem64[stack + frame.res] = t0
                        break
                    end
                    a2 = len_s
                    a2 -= t0
                    a3 = mem64[stack + frame.max_chunk]
                    if a2 >u a3 then
                        a2 = a3
                    end
                    a0 = conn_s
                    a1 = data_s
                    a1 += t0
                    a3 = rbuf_s
                    a4 = rcap_s
                    invoke tls.tls13_write_app
                    if rv1 == 0 then
                        break
                    end

                    a2 = rv0
                    a0 = fd_s
                    a1 = rbuf_s
                    invoke net.net_send_all
                    if rv0 <s 0 then
                        break
                    end

                    t0 = mem64[stack + frame.sent]
                    a2 = len_s
                    a2 -= t0
                    a3 = mem64[stack + frame.max_chunk]
                    if a2 >u a3 then
                        a2 = a3
                    end
                    t0 += a2
                    mem64[stack + frame.sent] = t0
                    t1 = 1
                end
            end

            rv0 = mem64[stack + frame.res]
        end
        ret
    end

// ---- Public: https_recv_fd(conn, fd, out, out_cap, rec_buf, rec_cap) -> isize ----
// Skips post-handshake NewSessionTicket / CCS / KeyUpdate records seamlessly.
// Returns >0 decrypted bytes, 0 on close_notify or clean EOF, -1 on error.
align 16
https_recv_fd:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let conn_s @ abi.s0, fd_s @ abi.s1, out_s @ abi.s2
        let ocap_s @ abi.s3, rbuf_s @ abi.s4, rcap_s @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(io: tls.Tls13Io, tx_tmp: u8[64], res: u64, st_save: u64), align 16
            conn_s = a0
            fd_s = a1
            out_s = a2
            ocap_s = a3
            rbuf_s = a4
            rcap_s = a5
            t0 = -1
            mem64[stack + frame.res] = t0

            if rcap_s >=u 32 then
                t0 = 1
                while t0 ~= 0 do
                    // Read 5-byte TLS record header
                    a0 = fd_s
                    a1 = rbuf_s
                    a2 = 5
                    invoke https_recv_exact
                    if rv0 == 0 then
                        t1 = 0
                        mem64[stack + frame.res] = t1
                        break
                    end
                    if rv0 <s 0 then
                        break
                    end

                    // Parse frag_len
                    t0 = mem8[rbuf_s + 3]
                    t0 <<= 8
                    t1 = mem8[rbuf_s + 4]
                    t0 |= t1
                    t1 = t0
                    t1 += 5
                    if t1 >u rcap_s then
                        break
                    end

                    if t0 ~= 0 then
                        a0 = fd_s
                        a1 = rbuf_s
                        a1 += 5
                        a2 = t0
                        invoke https_recv_exact
                        if rv0 ~= 1 then
                            break
                        end
                    end

                    // Prepare Tls13Io
                    addr_stack @t0, frame.tx_tmp
                    mem64[stack + frame.io + tls.Tls13Io.tx_buf] = t0
                    t0 = 64
                    mem64[stack + frame.io + tls.Tls13Io.tx_cap] = t0
                    t0 = 0
                    mem64[stack + frame.io + tls.Tls13Io.tx_len] = t0
                    mem64[stack + frame.io + tls.Tls13Io.app_buf] = out_s
                    mem64[stack + frame.io + tls.Tls13Io.app_cap] = ocap_s
                    mem64[stack + frame.io + tls.Tls13Io.app_len] = t0

                    t0 = mem8[rbuf_s + 3]
                    t0 <<= 8
                    t1 = mem8[rbuf_s + 4]
                    t0 |= t1
                    t0 += 5

                    a0 = conn_s
                    a1 = rbuf_s
                    a2 = t0
                    addr_stack @a3, frame.io
                    invoke tls.tls13_feed_record
                    mem64[stack + frame.st_save] = rv0

                    // Flush KeyUpdate response if generated
                    a2 = mem64[stack + frame.io + tls.Tls13Io.tx_len]
                    if a2 ~= 0 then
                        a0 = fd_s
                        addr_stack @a1, frame.tx_tmp
                        invoke net.net_send_all
                        if rv0 <s 0 then
                            break
                        end
                    end

                    t1 = mem64[stack + frame.st_save]
                    if t1 == tls.TLS_CLOSED then
                        t0 = 0
                        mem64[stack + frame.res] = t0
                        break
                    end
                    if t1 <s 0 then
                        break
                    end
                    t0 = mem64[stack + frame.io + tls.Tls13Io.app_len]
                    if t0 ~= 0 then
                        mem64[stack + frame.res] = t0
                        break
                    end
                    // Otherwise (e.g. NewSessionTicket / CCS / KeyUpdate), keep reading
                    t0 = 1
                end
            end

            rv0 = mem64[stack + frame.res]
        end
        ret
    end

// ---- Public: https_close_fd(conn, fd, rec_buf, rec_cap) ----
align 16
https_close_fd:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let fd_s @ abi.s0, rbuf_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            fd_s = a1
            rbuf_s = a2
            a1 = a2
            a2 = a3
            invoke tls.tls13_write_close_notify
            if rv1 ~= 0 then
                a2 = rv0
                a0 = fd_s
                a1 = rbuf_s
                invoke net.net_send_all
            end
        end
        ret
    end

end
