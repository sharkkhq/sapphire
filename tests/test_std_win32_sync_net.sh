#!/usr/bin/env bash
# tests/test_std_win32_sync_net.sh — Dual-Arch Win32 Sync (SRWLock/CondVar/InitOnce/WaitOnAddress) & Winsock2 Suite
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
SEED="$ROOT/bootstrap/kyogre"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_win32_sync_net.XXXXXX)"
WIN_TMP=""
cleanup() {
    rm -rf "$TMP"
    if [ -n "$WIN_TMP" ] && [ -d "$WIN_TMP" ]; then
        rm -rf "$WIN_TMP" 2>/dev/null || true
    fi
}
trap cleanup EXIT

echo "=== 1. Zero-Byte Import & 42/42 Dual-Arch Contract Verification ==="
cat > "$TMP/imp_sn.asm" <<'EOF'
import "std/os/sync_win32.asm" as wsync
import "std/os/net_win32.asm" as wnet
EOF
for t in win64_a64 win64_x64; do
    "$KY" build --target "$t" "$TMP/imp_sn.asm" -o "$TMP/imp_${t}.bin"
    "$SEED" build --target "$t" "$TMP/imp_sn.asm" -o "$TMP/imp_${t}_s.bin"
    test "$(wc -c < "$TMP/imp_${t}.bin")" -eq 0
    test "$(wc -c < "$TMP/imp_${t}_s.bin")" -eq 0
done

cat > "$TMP/chk_sn.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0x1000
import "std/os/sync_win32.asm" as wsync
import "std/os/net_win32.asm" as wnet
emit wsync.text
emit wsync.futex_text
emit wnet.text
emit wsync.iat
emit wsync.futex_iat
emit wnet.iat
emit wsync.idt
emit wsync.futex_idt
emit wnet.idt
emit wsync.rdata
emit wsync.futex_rdata
emit wnet.rdata
EOF
"$KY" check --target win64_a64,win64_x64 --contracts "$TMP/chk_sn.asm"
echo "PASS: 0-byte import & 42/42 contracts PROVEN on win64_a64 & win64_x64."

echo "=== 2. Build Dual-Arch Win32 Sync + Winsock2 Live Test Executable ==="
cat > "$TMP/win32_sn_test.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0

import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/pe64_exe.asm" as peexe
import "std/os/win32_io.asm" as wio
import "std/os/win32_proc.asm" as wproc
import "std/os/sync_win32.asm" as wsync
import "std/os/net_win32.asm" as wnet

struct SharedState, layout=c
    srw:        w32.SrwLock           // +0
    cv:         w32.ConditionVariable // +8
    once:       wsync.WinOnce         // +16
    counter:    u64                   // +24
    once_runs:  u64                   // +32
    ready:      u32                   // +40
    futex_word: u32                   // +44
    tcp_port:   u32                   // +48
    client_ok:  u32                   // +52
end

emit peexe.headers(machine=pe.PE_HOST_MACHINE, entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=0x2000, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)

text_start:
emit wio.text
emit wproc.text
emit wsync.text
emit wsync.futex_text
emit wnet.text

if_arch aarch64
    align 4
    fail:
        b wio.exit_process

    // Worker 1: SRWLock contention (5000 increments) + InitOnce race
    align 4
    worker_mutex_once:
        frame save x29, x30, x19, x20 align 16
            mov x19, x0                     // SharedState*
            movi x20, 5000
        .wmo_lp:
            add x0, x19, SharedState.srw
            bl wsync.mutex_lock
            ldr x9, [x19, SharedState.counter]
            add x9, x9, 1
            str x9, [x19, SharedState.counter]
            add x0, x19, SharedState.srw
            bl wsync.mutex_unlock
            subs x20, x20, 1
            b.ne .wmo_lp

            add x0, x19, SharedState.once
            bl wsync.once_begin
            cbz x0, .wmo_done
            ldr x9, [x19, SharedState.once_runs]
            add x9, x9, 1
            str x9, [x19, SharedState.once_runs]
            add x0, x19, SharedState.once
            bl wsync.once_finish
        .wmo_done:
            mov w0, 0
        end
        ret

    // Worker 2: CondVar producer + WaitOnAddress waker
    align 4
    worker_cv_futex:
        frame save x29, x30, x19 align 16
            mov x19, x0
            mov w0, 10
            bl wio.sleep_ms
            add x0, x19, SharedState.srw
            bl wsync.mutex_lock
            mov w9, 42
            str w9, [x19, SharedState.ready]
            add x0, x19, SharedState.srw
            bl wsync.mutex_unlock
            add x0, x19, SharedState.cv
            bl wsync.cond_wake_one

            mov w0, 10
            bl wio.sleep_ms
            mov w9, 1
            str w9, [x19, SharedState.futex_word]
            dmb ish
            add x0, x19, SharedState.futex_word
            bl wsync.wake_address_one
            mov w0, 0
        end
        ret

    // Worker 3: Winsock2 TCP loopback client
    align 4
    worker_tcp_client:
        frame save x29, x30, x19, x20, locals(buf: u8[32]) align 16
            mov x19, x0
            movi w0, 0x0100007F             // 127.0.0.1 net order
            ldr w1, [x19, SharedState.tcp_port]
            bl wnet.net_tcp_connect
            mov x20, x0
            cmp x20, -1
            b.eq .wtc_done

            mov x0, x20
            addr x1, s_ping
            mov x2, 10
            bl wnet.net_send_all
            cmp x0, 10
            b.ne .wtc_close

            mov x0, x20
            add x1, sp, frame.buf
            mov x2, 16
            bl wnet.net_recv_some
            cmp x0, 10
            b.ne .wtc_close
            ldrb w9, [sp, frame.buf + 0]
            cmp w9, 'P'
            b.ne .wtc_close
            ldrb w9, [sp, frame.buf + 1]
            cmp w9, 'O'
            b.ne .wtc_close
            mov w9, 1
            str w9, [x19, SharedState.client_ok]
        .wtc_close:
            mov x0, x20
            bl wnet.net_close
        .wtc_done:
            mov w0, 0
        end
        ret

    align 4
    main_entry:
        frame save x29, x30, x19..x24, locals(con: wio.WinConsole, th: u64[4], pfd: w32.WsaPollFd, dst_sa: w32.SockAddrIn, src_sa: w32.SockAddrIn, cmp_zero: u32, rbuf: u8[32]) align 16
            add x19, sp, frame.con
            mov x0, x19
            bl wio.con_init

            addr x20, g_shared              // SharedState*
            add x0, x20, SharedState.srw
            bl wsync.mutex_init
            add x0, x20, SharedState.cv
            bl wsync.cond_init
            add x0, x20, SharedState.once
            bl wsync.once_init

            // Quick trylock & shared rwlock sanity
            add x0, x20, SharedState.srw
            bl wsync.mutex_trylock
            cmp x0, 1
            b.eq .ok1
            mov w0, 1
            bl fail
        .ok1:
            add x0, x20, SharedState.srw
            bl wsync.mutex_unlock
            add x0, x20, SharedState.srw
            bl wsync.rwlock_lock_shared
            add x0, x20, SharedState.srw
            bl wsync.rwlock_unlock_shared

            // 1. 4-thread SRWLock contention + InitOnce race
            mov x21, 0
        .sp_lp:
            addr x0, worker_mutex_once
            mov x1, x20
            mov x2, 0
            bl wproc.thread_create
            cbnz x0, .sp_ok
            mov w0, 2
            bl fail
        .sp_ok:
            add x9, sp, frame.th
            str x0, [x9, x21, lsl 3]
            add x21, x21, 1
            cmp x21, 4
            b.lo .sp_lp

            mov w0, 4
            add x1, sp, frame.th
            mov w2, 1
            mov w3, w32.INFINITE
            bl wproc.wait_multiple
            cmp w0, w32.WAIT_OBJECT_0
            b.eq .ok3
            mov w0, 3
            bl fail
        .ok3:
            mov x21, 0
        .cl_lp:
            add x9, sp, frame.th
            ldr x0, [x9, x21, lsl 3]
            bl wproc.thread_close
            add x21, x21, 1
            cmp x21, 4
            b.lo .cl_lp

            ldr x9, [x20, SharedState.counter]
            movi x10, 20000
            cmp x9, x10
            b.eq .ok4
            mov w0, 4
            bl fail
        .ok4:
            ldr x9, [x20, SharedState.once_runs]
            cmp x9, 1
            b.eq .ok5
            mov w0, 5
            bl fail
        .ok5:

            // 2. CondVar + WaitOnAddress (api-ms-win-core-synch-l1-2-0.dll)
            addr x0, worker_cv_futex
            mov x1, x20
            mov x2, 0
            bl wproc.thread_create
            mov x21, x0
            cbnz x21, .ok6
            mov w0, 6
            bl fail
        .ok6:
            add x0, x20, SharedState.srw
            bl wsync.mutex_lock
        .cv_lp:
            ldr w9, [x20, SharedState.ready]
            cbnz w9, .cv_got
            add x0, x20, SharedState.cv
            add x1, x20, SharedState.srw
            mov w2, 5000
            bl wsync.cond_wait
            cmp x0, 1
            b.eq .cv_lp
            mov w0, 7
            bl fail
        .cv_got:
            add x0, x20, SharedState.srw
            bl wsync.mutex_unlock
            ldr w9, [x20, SharedState.ready]
            cmp w9, 42
            b.eq .ok8
            mov w0, 8
            bl fail
        .ok8:
            str wzr, [sp, frame.cmp_zero]
        .fx_lp:
            ldr w9, [x20, SharedState.futex_word]
            cbnz w9, .fx_got
            add x0, x20, SharedState.futex_word
            add x1, sp, frame.cmp_zero
            mov x2, 4
            mov w3, 5000
            bl wsync.wait_on_address
            cmp x0, 1
            b.eq .fx_lp
            mov w0, 9
            bl fail
        .fx_got:
            mov x0, x21
            mov w1, w32.INFINITE
            bl wproc.thread_join
            mov x0, x21
            bl wproc.thread_close

            // 3. Event + Semaphore
            mov w0, 1
            mov w1, 0
            bl wsync.event_create
            mov x21, x0
            cbnz x21, .ok10
            mov w0, 10
            bl fail
        .ok10:
            mov x0, x21
            mov w1, 0
            bl wsync.event_wait
            cmp w0, w32.WAIT_TIMEOUT
            b.eq .ok11
            mov w0, 11
            bl fail
        .ok11:
            mov x0, x21
            bl wsync.event_set
            mov x0, x21
            mov w1, 0
            bl wsync.event_wait
            cmp w0, w32.WAIT_OBJECT_0
            b.eq .ok12
            mov w0, 12
            bl fail
        .ok12:
            mov x0, x21
            bl wsync.event_reset
            mov x0, x21
            bl wsync.handle_close

            mov w0, 0
            mov w1, 4
            bl wsync.sem_create
            mov x21, x0
            cbnz x21, .ok13
            mov w0, 13
            bl fail
        .ok13:
            mov x0, x21
            mov w1, 2
            bl wsync.sem_post
            mov x0, x21
            mov w1, 0
            bl wsync.sem_wait
            cmp w0, w32.WAIT_OBJECT_0
            b.eq .ok14
            mov w0, 14
            bl fail
        .ok14:
            mov x0, x21
            mov w1, 0
            bl wsync.sem_wait
            mov x0, x21
            mov w1, 0
            bl wsync.sem_wait
            cmp w0, w32.WAIT_TIMEOUT
            b.eq .ok15
            mov w0, 15
            bl fail
        .ok15:
            mov x0, x21
            bl wsync.handle_close

            // 4. Winsock2 init + DNS/IPv4 resolution
            bl wnet.net_init
            cbz x0, .ok16
            mov w0, 16
            bl fail
        .ok16:
            addr x0, s_localhost
            bl wnet.net_resolve_ipv4
            movi w9, 0x0100007F
            cmp w0, w9
            b.eq .ok17
            mov w0, 17
            bl fail
        .ok17:
            addr x0, s_ip127
            bl wnet.net_resolve_ipv4
            movi w9, 0x0100007F
            cmp w0, w9
            b.eq .ok18
            mov w0, 18
            bl fail
        .ok18:

            // 5. TCP loopback server + WSAPoll + client thread
            movi w0, 0x0100007F
            mov w1, 0                       // ephemeral port
            mov w2, 8
            bl wnet.net_tcp_listen
            mov x21, x0                     // listen_sock
            cmp x21, -1
            b.ne .ok19
            mov w0, 19
            bl fail
        .ok19:
            mov x0, x21
            bl wnet.net_sock_port
            cmp x0, 0
            b.gt .ok20
            mov w0, 20
            bl fail
        .ok20:
            str w0, [x20, SharedState.tcp_port]

            addr x0, worker_tcp_client
            mov x1, x20
            mov x2, 0
            bl wproc.thread_create
            mov x22, x0                     // client thread

            str x21, [sp, frame.pfd + w32.WsaPollFd.fd]
            mov w9, w32.POLLIN
            strh w9, [sp, frame.pfd + w32.WsaPollFd.events]
            strh wzr, [sp, frame.pfd + w32.WsaPollFd.revents]
            add x0, sp, frame.pfd
            mov w1, 1
            mov w2, 5000
            bl wnet.net_poll
            cmp x0, 1
            b.eq .ok21
            mov w0, 21
            bl fail
        .ok21:
            mov x0, x21
            mov w1, 0
            bl wnet.net_tcp_accept
            mov x23, x0                     // client_sock
            cmp x23, -1
            b.ne .ok22
            mov w0, 22
            bl fail
        .ok22:
            mov x0, x23
            add x1, sp, frame.rbuf
            mov x2, 16
            bl wnet.net_recv_some
            cmp x0, 10
            b.eq .ok23
            mov w0, 23
            bl fail
        .ok23:
            ldrb w9, [sp, frame.rbuf + 0]
            cmp w9, 'P'
            b.eq .ok24
            mov w0, 24
            bl fail
        .ok24:
            mov x0, x23
            addr x1, s_pong
            mov x2, 10
            bl wnet.net_send_all
            cmp x0, 10
            b.eq .ok25
            mov w0, 25
            bl fail
        .ok25:
            mov x0, x23
            bl wnet.net_close
            mov x0, x21
            bl wnet.net_close

            mov x0, x22
            mov w1, w32.INFINITE
            bl wproc.thread_join
            mov x0, x22
            bl wproc.thread_close
            ldr w9, [x20, SharedState.client_ok]
            cmp w9, 1
            b.eq .ok26
            mov w0, 26
            bl fail
        .ok26:

            // 6. UDP loopback sendto / recvfrom
            bl wnet.net_udp_socket
            mov x21, x0
            cmp x21, -1
            b.ne .ok27
            mov w0, 27
            bl fail
        .ok27:
            mov x0, x21
            movi w1, 0x0100007F
            mov w2, 0
            bl wnet.net_udp_bind
            cbz x0, .ok28
            mov w0, 28
            bl fail
        .ok28:
            mov x0, x21
            bl wnet.net_sock_port
            mov w24, w0
            bl wnet.net_udp_socket
            mov x22, x0

            str xzr, [sp, frame.dst_sa + 0]
            str xzr, [sp, frame.dst_sa + 8]
            mov w9, w32.AF_INET
            strh w9, [sp, frame.dst_sa + w32.SockAddrIn.sin_family]
            rev16 w10, w24
            strh w10, [sp, frame.dst_sa + w32.SockAddrIn.sin_port]
            movi w9, 0x0100007F
            str w9, [sp, frame.dst_sa + w32.SockAddrIn.sin_addr]

            mov x0, x22
            addr x1, s_udp
            mov w2, 6
            add x3, sp, frame.dst_sa
            bl wnet.net_udp_sendto
            cmp x0, 6
            b.eq .ok29
            mov w0, 29
            bl fail
        .ok29:
            mov x0, x21
            add x1, sp, frame.rbuf
            mov w2, 16
            add x3, sp, frame.src_sa
            bl wnet.net_udp_recvfrom
            cmp x0, 6
            b.eq .ok30
            mov w0, 30
            bl fail
        .ok30:
            ldrb w9, [sp, frame.rbuf + 0]
            cmp w9, 'U'
            b.eq .ok31
            mov w0, 31
            bl fail
        .ok31:
            mov x0, x21
            bl wnet.net_close
            mov x0, x22
            bl wnet.net_close
            bl wnet.net_cleanup
            cbz x0, .ok32
            mov w0, 32
            bl fail
        .ok32:
            mov x0, x19
            addr x1, s_pass
            bl wio.con_puts
            mov w0, 0
            bl wio.exit_process
        end
        ret

elseif_arch x86_64
    align 16
    fail:
        sub rsp, 40
        call wio.exit_process

    align 16
    worker_mutex_once:
        frame save rbx, r12, outargs 32 align 16
            mov rbx, rcx
            mov r12d, 5000
        .wmo_lp:
            lea rcx, [rbx + SharedState.srw]
            call wsync.mutex_lock
            add qword [rbx + SharedState.counter], 1
            lea rcx, [rbx + SharedState.srw]
            call wsync.mutex_unlock
            sub r12d, 1
            jnz .wmo_lp

            lea rcx, [rbx + SharedState.once]
            call wsync.once_begin
            test rax, rax
            jz .wmo_done
            add qword [rbx + SharedState.once_runs], 1
            lea rcx, [rbx + SharedState.once]
            call wsync.once_finish
        .wmo_done:
            xor eax, eax
        end
        ret

    align 16
    worker_cv_futex:
        frame save rbx, outargs 32 align 16
            mov rbx, rcx
            mov ecx, 10
            call wio.sleep_ms
            lea rcx, [rbx + SharedState.srw]
            call wsync.mutex_lock
            mov dword [rbx + SharedState.ready], 42
            lea rcx, [rbx + SharedState.srw]
            call wsync.mutex_unlock
            lea rcx, [rbx + SharedState.cv]
            call wsync.cond_wake_one

            mov ecx, 10
            call wio.sleep_ms
            mov dword [rbx + SharedState.futex_word], 1
            mfence
            lea rcx, [rbx + SharedState.futex_word]
            call wsync.wake_address_one
            xor eax, eax
        end
        ret

    align 16
    worker_tcp_client:
        frame save rbx, r12, outargs 32, locals(buf: u8[32]) align 16
            mov rbx, rcx
            mov ecx, 0x0100007F
            mov edx, [rbx + SharedState.tcp_port]
            call wnet.net_tcp_connect
            mov r12, rax
            cmp r12, -1
            je .wtc_done

            mov rcx, r12
            lea rdx, [rel s_ping]
            mov r8d, 10
            call wnet.net_send_all
            cmp rax, 10
            jne .wtc_close

            mov rcx, r12
            lea rdx, [rsp + frame.buf]
            mov r8d, 16
            call wnet.net_recv_some
            cmp rax, 10
            jne .wtc_close
            cmp byte [rsp + frame.buf + 0], 'P'
            jne .wtc_close
            cmp byte [rsp + frame.buf + 1], 'O'
            jne .wtc_close
            mov dword [rbx + SharedState.client_ok], 1
        .wtc_close:
            mov rcx, r12
            call wnet.net_close
        .wtc_done:
            xor eax, eax
        end
        ret

    align 16
    main_entry:
        frame save rbx, rdi, rsi, r12, r13, r14, outargs 48, locals(con: wio.WinConsole, th: u64[4], pfd: w32.WsaPollFd, dst_sa: w32.SockAddrIn, src_sa: w32.SockAddrIn, cmp_zero: u32, rbuf: u8[32]) align 16
            lea rbx, [rsp + frame.con]
            mov rcx, rbx
            call wio.con_init

            lea r12, [rel g_shared]
            lea rcx, [r12 + SharedState.srw]
            call wsync.mutex_init
            lea rcx, [r12 + SharedState.cv]
            call wsync.cond_init
            lea rcx, [r12 + SharedState.once]
            call wsync.once_init

            lea rcx, [r12 + SharedState.srw]
            call wsync.mutex_trylock
            cmp rax, 1
            je .ok1
            mov ecx, 1
            call fail
        .ok1:
            lea rcx, [r12 + SharedState.srw]
            call wsync.mutex_unlock
            lea rcx, [r12 + SharedState.srw]
            call wsync.rwlock_lock_shared
            lea rcx, [r12 + SharedState.srw]
            call wsync.rwlock_unlock_shared

            // 1. 4-thread SRWLock contention + InitOnce race
            xor r13d, r13d
        .sp_lp:
            lea rcx, [rel worker_mutex_once]
            mov rdx, r12
            xor r8d, r8d
            call wproc.thread_create
            test rax, rax
            jnz .sp_ok
            mov ecx, 2
            call fail
        .sp_ok:
            lea rdi, [rsp + frame.th]
            mov [rdi + r13 * 8], rax
            add r13, 1
            cmp r13, 4
            jb .sp_lp

            mov ecx, 4
            lea rdx, [rsp + frame.th]
            mov r8d, 1
            mov r9d, w32.INFINITE
            call wproc.wait_multiple
            cmp eax, w32.WAIT_OBJECT_0
            je .ok3
            mov ecx, 3
            call fail
        .ok3:
            xor r13d, r13d
        .cl_lp:
            lea rdi, [rsp + frame.th]
            mov rcx, [rdi + r13 * 8]
            call wproc.thread_close
            add r13, 1
            cmp r13, 4
            jb .cl_lp

            cmp qword [r12 + SharedState.counter], 20000
            je .ok4
            mov ecx, 4
            call fail
        .ok4:
            cmp qword [r12 + SharedState.once_runs], 1
            je .ok5
            mov ecx, 5
            call fail
        .ok5:

            // 2. CondVar + WaitOnAddress
            lea rcx, [rel worker_cv_futex]
            mov rdx, r12
            xor r8d, r8d
            call wproc.thread_create
            mov r13, rax
            test r13, r13
            jnz .ok6
            mov ecx, 6
            call fail
        .ok6:
            lea rcx, [r12 + SharedState.srw]
            call wsync.mutex_lock
        .cv_lp:
            cmp dword [r12 + SharedState.ready], 0
            jnz .cv_got
            lea rcx, [r12 + SharedState.cv]
            lea rdx, [r12 + SharedState.srw]
            mov r8d, 5000
            call wsync.cond_wait
            cmp rax, 1
            je .cv_lp
            mov ecx, 7
            call fail
        .cv_got:
            lea rcx, [r12 + SharedState.srw]
            call wsync.mutex_unlock
            cmp dword [r12 + SharedState.ready], 42
            je .ok8
            mov ecx, 8
            call fail
        .ok8:
            mov dword [rsp + frame.cmp_zero], 0
        .fx_lp:
            cmp dword [r12 + SharedState.futex_word], 0
            jnz .fx_got
            lea rcx, [r12 + SharedState.futex_word]
            lea rdx, [rsp + frame.cmp_zero]
            mov r8d, 4
            mov r9d, 5000
            call wsync.wait_on_address
            cmp rax, 1
            je .fx_lp
            mov ecx, 9
            call fail
        .fx_got:
            mov rcx, r13
            mov edx, w32.INFINITE
            call wproc.thread_join
            mov rcx, r13
            call wproc.thread_close

            // 3. Event + Semaphore
            mov ecx, 1
            xor edx, edx
            call wsync.event_create
            mov r13, rax
            test r13, r13
            jnz .ok10
            mov ecx, 10
            call fail
        .ok10:
            mov rcx, r13
            xor edx, edx
            call wsync.event_wait
            cmp eax, w32.WAIT_TIMEOUT
            je .ok11
            mov ecx, 11
            call fail
        .ok11:
            mov rcx, r13
            call wsync.event_set
            mov rcx, r13
            xor edx, edx
            call wsync.event_wait
            cmp eax, w32.WAIT_OBJECT_0
            je .ok12
            mov ecx, 12
            call fail
        .ok12:
            mov rcx, r13
            call wsync.event_reset
            mov rcx, r13
            call wsync.handle_close

            xor ecx, ecx
            mov edx, 4
            call wsync.sem_create
            mov r13, rax
            test r13, r13
            jnz .ok13
            mov ecx, 13
            call fail
        .ok13:
            mov rcx, r13
            mov edx, 2
            call wsync.sem_post
            mov rcx, r13
            xor edx, edx
            call wsync.sem_wait
            cmp eax, w32.WAIT_OBJECT_0
            je .ok14
            mov ecx, 14
            call fail
        .ok14:
            mov rcx, r13
            xor edx, edx
            call wsync.sem_wait
            mov rcx, r13
            xor edx, edx
            call wsync.sem_wait
            cmp eax, w32.WAIT_TIMEOUT
            je .ok15
            mov ecx, 15
            call fail
        .ok15:
            mov rcx, r13
            call wsync.handle_close

            // 4. Winsock2 init + DNS/IPv4 resolution
            call wnet.net_init
            test rax, rax
            jz .ok16
            mov ecx, 16
            call fail
        .ok16:
            lea rcx, [rel s_localhost]
            call wnet.net_resolve_ipv4
            cmp eax, 0x0100007F
            je .ok17
            mov ecx, 17
            call fail
        .ok17:
            lea rcx, [rel s_ip127]
            call wnet.net_resolve_ipv4
            cmp eax, 0x0100007F
            je .ok18
            mov ecx, 18
            call fail
        .ok18:

            // 5. TCP loopback server + WSAPoll + client thread
            mov ecx, 0x0100007F
            xor edx, edx
            mov r8d, 8
            call wnet.net_tcp_listen
            mov r13, rax
            cmp r13, -1
            jne .ok19
            mov ecx, 19
            call fail
        .ok19:
            mov rcx, r13
            call wnet.net_sock_port
            test rax, rax
            jg .ok20
            mov ecx, 20
            call fail
        .ok20:
            mov [r12 + SharedState.tcp_port], eax

            lea rcx, [rel worker_tcp_client]
            mov rdx, r12
            xor r8d, r8d
            call wproc.thread_create
            mov r14, rax

            mov [rsp + frame.pfd + w32.WsaPollFd.fd], r13
            mov word [rsp + frame.pfd + w32.WsaPollFd.events], w32.POLLIN
            mov word [rsp + frame.pfd + w32.WsaPollFd.revents], 0
            lea rcx, [rsp + frame.pfd]
            mov edx, 1
            mov r8d, 5000
            call wnet.net_poll
            cmp rax, 1
            je .ok21
            mov ecx, 21
            call fail
        .ok21:
            mov rcx, r13
            xor edx, edx
            call wnet.net_tcp_accept
            mov rdi, rax
            cmp rdi, -1
            jne .ok22
            mov ecx, 22
            call fail
        .ok22:
            mov rcx, rdi
            lea rdx, [rsp + frame.rbuf]
            mov r8d, 16
            call wnet.net_recv_some
            cmp rax, 10
            je .ok23
            mov ecx, 23
            call fail
        .ok23:
            cmp byte [rsp + frame.rbuf], 'P'
            je .ok24
            mov ecx, 24
            call fail
        .ok24:
            mov rcx, rdi
            lea rdx, [rel s_pong]
            mov r8d, 10
            call wnet.net_send_all
            cmp rax, 10
            je .ok25
            mov ecx, 25
            call fail
        .ok25:
            mov rcx, rdi
            call wnet.net_close
            mov rcx, r13
            call wnet.net_close

            mov rcx, r14
            mov edx, w32.INFINITE
            call wproc.thread_join
            mov rcx, r14
            call wproc.thread_close
            cmp dword [r12 + SharedState.client_ok], 1
            je .ok26
            mov ecx, 26
            call fail
        .ok26:

            // 6. UDP loopback sendto / recvfrom
            call wnet.net_udp_socket
            mov r13, rax
            cmp r13, -1
            jne .ok27
            mov ecx, 27
            call fail
        .ok27:
            mov rcx, r13
            mov edx, 0x0100007F
            xor r8d, r8d
            call wnet.net_udp_bind
            test rax, rax
            jz .ok28
            mov ecx, 28
            call fail
        .ok28:
            mov rcx, r13
            call wnet.net_sock_port
            mov esi, eax
            call wnet.net_udp_socket
            mov r14, rax

            mov qword [rsp + frame.dst_sa + 0], 0
            mov qword [rsp + frame.dst_sa + 8], 0
            mov word [rsp + frame.dst_sa + w32.SockAddrIn.sin_family], w32.AF_INET
            mov eax, esi
            bswap eax
            shr eax, 16
            mov [rsp + frame.dst_sa + w32.SockAddrIn.sin_port], ax
            mov dword [rsp + frame.dst_sa + w32.SockAddrIn.sin_addr], 0x0100007F

            mov rcx, r14
            lea rdx, [rel s_udp]
            mov r8d, 6
            lea r9, [rsp + frame.dst_sa]
            call wnet.net_udp_sendto
            cmp rax, 6
            je .ok29
            mov ecx, 29
            call fail
        .ok29:
            mov rcx, r13
            lea rdx, [rsp + frame.rbuf]
            mov r8d, 16
            lea r9, [rsp + frame.src_sa]
            call wnet.net_udp_recvfrom
            cmp rax, 6
            je .ok30
            mov ecx, 30
            call fail
        .ok30:
            cmp byte [rsp + frame.rbuf], 'U'
            je .ok31
            mov ecx, 31
            call fail
        .ok31:
            mov rcx, r13
            call wnet.net_close
            mov rcx, r14
            call wnet.net_close
            call wnet.net_cleanup
            test rax, rax
            jz .ok32
            mov ecx, 32
            call fail
        .ok32:
            mov rcx, rbx
            lea rdx, [rel s_pass]
            call wio.con_puts
            xor ecx, ecx
            call wio.exit_process
        end
        ret
end
align 0x1000
text_end:

rdata_start:
iat_start:
emit wio.iat
emit wproc.iat
emit wsync.iat
emit wsync.futex_iat
emit wnet.iat
iat_end:

idt_start:
emit wio.idt
emit wproc.idt
emit wsync.idt
emit wsync.futex_idt
emit wnet.idt
fill 20, 0
idt_end:

emit wio.rdata
emit wproc.rdata
emit wsync.rdata
emit wsync.futex_rdata
emit wnet.rdata

s_localhost: cstr "localhost"
s_ip127:     cstr "127.0.0.1"
s_ping:      byte "PING_WIN64"
s_pong:      byte "PONG_WIN64"
s_udp:       byte "UDP_OK"
s_pass:      cstr "WIN32_SYNC_NET_OK\n"
align 0x1000
rdata_end:

data_start:
g_shared:
    fill SharedState.SIZE, 0
align 0x200
EOF

for t in win64_a64 win64_x64; do
    "$KY" build --target "$t" "$TMP/win32_sn_test.asm" -o "$TMP/wsn_${t}.exe"
    "$SEED" build --target "$t" "$TMP/win32_sn_test.asm" -o "$TMP/wsn_${t}_s.exe"
    cmp "$TMP/wsn_${t}.exe" "$TMP/wsn_${t}_s.exe"
done
echo "PASS: Built win64_a64 & win64_x64 Sync/Net test EXEs (C17 vs selfhost byte-identical)."

echo "=== 3. Live Windows Native Execution (win64_a64 & win64_x64) ==="
win64_detect
if [ "$WIN64_A64_CAN_RUN" -eq 1 ] || [ "$WIN64_X64_CAN_RUN" -eq 1 ]; then
    WIN_TMP="$(win64_mktemp_dir kyogre_wsn)"
    for t in win64_a64 win64_x64; do
        if [ "$t" = "win64_a64" ] && [ "$WIN64_A64_CAN_RUN" -ne 1 ]; then continue; fi
        if [ "$t" = "win64_x64" ] && [ "$WIN64_X64_CAN_RUN" -ne 1 ]; then continue; fi
        cp "$TMP/wsn_${t}.exe" "$WIN_TMP/wsn_${t}.exe"
        chmod +x "$WIN_TMP/wsn_${t}.exe"
        OUT="$("$WIN_TMP/wsn_${t}.exe" | tr -d '\r')"
        if [ "$OUT" != "WIN32_SYNC_NET_OK" ]; then
            echo "FAIL ($t): output='$OUT' (expected WIN32_SYNC_NET_OK)"
            exit 1
        fi
        echo "PASS: Live Windows $t — 4-Thread SRWLock, CondVar, InitOnce, WaitOnAddress, Event/Sem & Winsock2 TCP/UDP/WSAPoll/DNS!"
    done
else
    echo "INFO: No WSL2 Windows interop detected; live Windows execution skipped."
fi

echo "ALL WIN32 SYNC & WINSOCK2 TESTS PASSED!"
