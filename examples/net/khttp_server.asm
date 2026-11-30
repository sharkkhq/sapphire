// examples/net/khttp_server.asm — Zero-Dependency Strict W^X Epoll HTTP/1.1 + Crypto API Server
// Pure self-hosted Kyogre x86-64 assembly composing:
//   std/os/linux.asm (epoll_create1/ctl/wait, clock_gettime, mmap)
//   std/os/net_linux.asm + std/net/http.asm (HTTP/1.1 Keep-Alive)
//   std/crypto/{sha256,blake2b,blake3,argon2}.asm (live cryptographic endpoints!)
//
// Usage:
//   ./khttp_server            # listens on 127.0.0.1:8080
//   ./khttp_server 18080      # listens on 127.0.0.1:18080
//
// Endpoints:
//   GET  /                    -> endpoint directory (JSON)
//   GET  /health              -> {"status":"ok","server":"kyogre-http","wx":true}
//   GET  /metrics             -> {"requests":N,"bytes_in":B1,"bytes_out":B2,"uptime_ms":T}
//   POST /hash                -> hashes request body with SHA-256, BLAKE2b-256 & BLAKE3-256
//   POST /argon2              -> derives Argon2id (64 KiB, t=2, p=1) of request body

bits 64
org 0x400000

import "../../std/abi/elf64.asm" as elf
import "../../std/abi/linux.asm" as sys
import "../../std/mem.asm" as mem
import "../../std/os/linux.asm" as linux
import "../../std/simd/cpu.asm" as cpu
import "../../std/net/http.asm" as http
import "../../std/net/dns.asm" as dns
import "../../std/os/net_linux.asm" as net
import "../../std/crypto/sha256.asm" as sha
import "../../std/crypto/blake2b.asm" as b2b
import "../../std/crypto/blake3.asm" as blake3
import "../../std/crypto/argon2.asm" as a2

MAX_CONNS     = 64
CONN_RX_CAP   = 8176
CONN_SLOT_SZ  = 8192            // power-of-2 (1 << 13): fd:i32(+0), rx_len:u32(+4), pad:u64(+8), rx_buf[8176](+16)
RESP_BUF_CAP  = 4096
BODY_BUF_CAP  = 2048
ARGON_MEM_B   = 65536
DEFAULT_PORT  = 8080

// Strict W^X ELF64 Header
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=text_end - ehdr, rw_vaddr=text_end, rw_filesz=0, rw_memsz=mem_end - text_end)

// ============================================================================
// Contracts
// ============================================================================
contract now_ms
    inputs    none
    outputs   rax
    clobbers  rax, rcx, rdx, rsi, rdi, r11, flags
    stack_max 48
    stack_net 0
end

contract app_cstr
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rax, rcx, rsi, r8, flags
    stack_max 0
    stack_net 0
end

contract app_u64
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rax, rcx, rdx, rsi, r8..r11, flags
    stack_max 48
    stack_net 0
end

contract app_hex32
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rax, rcx, rdx, rsi, r8..r10, flags
    stack_max 0
    stack_net 0
end

contract path_eq
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rax, rcx, r8, flags
    stack_max 0
    stack_net 0
end

contract handle_request
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm15, flags
    stack_max 6400
    stack_net 0
end

// ============================================================================
// Helpers
// ============================================================================
align 16
now_ms:
    frame locals(ts: sys.Timespec), align 16
        mov edi, sys.CLOCK_MONOTONIC
        lea rsi, [rsp + frame.ts]
        call linux.clock_gettime
        mov rax, [rsp + frame.ts + sys.Timespec.tv_sec]
        imul rax, rax, 1000
        mov rcx, [rsp + frame.ts + sys.Timespec.tv_nsec]
        mov rsi, rax
        mov rax, rcx
        xor edx, edx
        mov ecx, 1000000
        div rcx
        add rax, rsi
    end
    ret

// app_cstr(rdi=buf, rsi=pos, rdx=cstr) -> rax=new_pos
align 16
app_cstr:
    xor ecx, ecx
.lp:
    mov r8b, [rdx + rcx]
    test r8b, r8b
    jz .done
    mov [rdi + rsi], r8b
    add rsi, 1
    add rcx, 1
    jmp .lp
.done:
    mov rax, rsi
    ret

// app_u64(rdi=buf, rsi=pos, rdx=val) -> rax=new_pos
align 16
app_u64:
    frame locals(tmp: u8[24]), align 16
        lea r8, [rsp + frame.tmp + 24]
        mov rax, rdx
        mov r9d, 10
        test rax, rax
        jnz .dl
        sub r8, 1
        mov byte [r8], '0'
        jmp .cp
    .dl:
        xor edx, edx
        div r9
        add dl, '0'
        sub r8, 1
        mov [r8], dl
        test rax, rax
        jnz .dl
    .cp:
        lea r10, [rsp + frame.tmp + 24]
    .cl:
        cmp r8, r10
        jae .ok
        mov r11b, [r8]
        mov [rdi + rsi], r11b
        add rsi, 1
        add r8, 1
        jmp .cl
    .ok:
        mov rax, rsi
    end
    ret

// app_hex32(rdi=buf, rsi=pos, rdx=bytes32) -> rax=new_pos
align 16
app_hex32:
    lea r8, [rel hex_tbl]
    xor ecx, ecx
.lp:
    cmp ecx, 32
    jae .done
    movzx eax, byte [rdx + rcx]
    mov r9d, eax
    shr r9d, 4
    mov r10b, [r8 + r9]
    mov [rdi + rsi], r10b
    and eax, 15
    mov r10b, [r8 + rax]
    mov [rdi + rsi + 1], r10b
    add rsi, 2
    add ecx, 1
    jmp .lp
.done:
    mov rax, rsi
    ret

// path_eq(rdi=buf_ptr, rsi=buf_len, rdx=cstr) -> rax=1 if equal else 0
align 16
path_eq:
    xor ecx, ecx
.lp:
    movzx r8d, byte [rdx + rcx]
    test r8d, r8d
    jz .end_c
    cmp rcx, rsi
    jae .no
    movzx eax, byte [rdi + rcx]
    cmp eax, r8d
    jne .no
    add rcx, 1
    jmp .lp
.end_c:
    cmp rcx, rsi
    jne .no
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

// handle_request(rdi=client_fd, rsi=rx_buf, rdx=HttpRequest*) -> rax=bytes_sent (or <0 on err)
align 16
handle_request:
    frame save rbx, r12, r13, r14, r15, locals(d_sha: u8[32], d_b2b: u8[32], d_b3: u8[32], a2p: a2.Argon2Params), align 16
        mov r12, rdi                    // fd
        mov r13, rsi                    // rx_buf
        mov r14, rdx                    // req*

        add qword [rel g_req_count], 1

        // Route by path
        mov eax, [r14 + http.HttpRequest.path_off]
        lea rbx, [r13 + rax]            // path_ptr
        mov r15d, [r14 + http.HttpRequest.path_len]

        // 1. GET /health
        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rel s_p_health]
        call path_eq
        test eax, eax
        jnz .rt_health

        // 2. GET /metrics
        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rel s_p_metrics]
        call path_eq
        test eax, eax
        jnz .rt_metrics

        // 3. POST /hash
        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rel s_p_hash]
        call path_eq
        test eax, eax
        jnz .rt_hash

        // 4. POST /argon2
        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rel s_p_argon2]
        call path_eq
        test eax, eax
        jnz .rt_argon2

        // 5. GET /
        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rel s_p_root]
        call path_eq
        test eax, eax
        jnz .rt_root

        // 404 Not Found
        lea r8, [rel s_j_404]
        mov r9d, s_j_404_end - s_j_404
        mov edx, 404
        jmp .send_json

    .rt_root:
        lea r8, [rel s_j_root]
        mov r9d, s_j_root_end - s_j_root
        mov edx, 200
        jmp .send_json

    .rt_health:
        lea r8, [rel s_j_health]
        mov r9d, s_j_health_end - s_j_health
        mov edx, 200
        jmp .send_json

    .rt_metrics:
        call now_ms
        sub rax, [rel g_start_ms]
        mov rbx, rax                    // uptime_ms
        lea rdi, [rel g_body_buf]
        xor esi, esi
        lea rdx, [rel s_m1]
        call app_cstr
        mov rsi, rax
        mov rdx, [rel g_req_count]
        call app_u64
        mov rsi, rax
        lea rdx, [rel s_m2]
        call app_cstr
        mov rsi, rax
        mov rdx, [rel g_bytes_in]
        call app_u64
        mov rsi, rax
        lea rdx, [rel s_m3]
        call app_cstr
        mov rsi, rax
        mov rdx, [rel g_bytes_out]
        call app_u64
        mov rsi, rax
        lea rdx, [rel s_m4]
        call app_cstr
        mov rsi, rax
        mov rdx, rbx
        call app_u64
        mov rsi, rax
        lea rdx, [rel s_jend]
        call app_cstr
        lea r8, [rel g_body_buf]
        mov r9, rax
        mov edx, 200
        jmp .send_json

    .rt_hash:
        mov eax, [r14 + http.HttpRequest.body_off]
        lea rbx, [r13 + rax]            // body_ptr
        mov r15d, [r14 + http.HttpRequest.body_len]

        // Compute SHA-256, BLAKE2b-256, BLAKE3-256 on request body (SHA-NI / AVX2 when available)!
        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rsp + frame.d_sha]
        cmp dword [rel g_has_shani], 0
        je .h_sha_sc
        call sha.sha256_hash_shani      // advise:ignore cpu-feature-mismatch
        jmp .h_b2b
    .h_sha_sc:
        call sha.sha256_hash
    .h_b2b:
        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rsp + frame.d_b2b]
        mov ecx, 32
        cmp dword [rel g_has_avx2], 0
        je .h_b2b_sc
        call b2b.blake2b_hash_avx2      // advise:ignore cpu-feature-mismatch
        jmp .h_b3
    .h_b2b_sc:
        call b2b.blake2b_hash
    .h_b3:
        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rsp + frame.d_b3]
        mov ecx, 32
        cmp dword [rel g_has_avx2], 0
        je .h_b3_sc
        call blake3.blake3_hash_avx2    // advise:ignore cpu-feature-mismatch
        jmp .h_json
    .h_b3_sc:
        call blake3.blake3_hash
    .h_json:

        // Build JSON response
        lea rdi, [rel g_body_buf]
        xor esi, esi
        lea rdx, [rel s_h1]
        call app_cstr
        mov rsi, rax
        mov rdx, r15
        call app_u64
        mov rsi, rax
        lea rdx, [rel s_h2]
        call app_cstr
        mov rsi, rax
        lea rdx, [rsp + frame.d_sha]
        call app_hex32
        mov rsi, rax
        lea rdx, [rel s_h3]
        call app_cstr
        mov rsi, rax
        lea rdx, [rsp + frame.d_b2b]
        call app_hex32
        mov rsi, rax
        lea rdx, [rel s_h4]
        call app_cstr
        mov rsi, rax
        lea rdx, [rsp + frame.d_b3]
        call app_hex32
        mov rsi, rax
        lea rdx, [rel s_jstr_end]
        call app_cstr
        lea r8, [rel g_body_buf]
        mov r9, rax
        mov edx, 200
        jmp .send_json

    .rt_argon2:
        mov eax, [r14 + http.HttpRequest.body_off]
        lea rbx, [r13 + rax]
        mov r15d, [r14 + http.HttpRequest.body_len]

        mov [rsp + frame.a2p + a2.Argon2Params.pwd], rbx
        mov [rsp + frame.a2p + a2.Argon2Params.pwd_len], r15d
        lea rax, [rel s_a2_salt]
        mov [rsp + frame.a2p + a2.Argon2Params.salt], rax
        mov dword [rsp + frame.a2p + a2.Argon2Params.salt_len], 16
        mov qword [rsp + frame.a2p + a2.Argon2Params.secret], 0
        mov dword [rsp + frame.a2p + a2.Argon2Params.secret_len], 0
        mov qword [rsp + frame.a2p + a2.Argon2Params.ad], 0
        mov dword [rsp + frame.a2p + a2.Argon2Params.ad_len], 0
        lea rax, [rsp + frame.d_b3]
        mov [rsp + frame.a2p + a2.Argon2Params.out], rax
        mov dword [rsp + frame.a2p + a2.Argon2Params.out_len], 32
        mov dword [rsp + frame.a2p + a2.Argon2Params.t_cost], 2
        mov dword [rsp + frame.a2p + a2.Argon2Params.m_cost], 64
        mov dword [rsp + frame.a2p + a2.Argon2Params.lanes], 1
        mov dword [rsp + frame.a2p + a2.Argon2Params.type], a2.ARGON2_ID

        lea rdi, [rsp + frame.a2p]
        mov rsi, [rel g_argon_work]
        mov edx, ARGON_MEM_B
        cmp dword [rel g_has_avx2], 0
        je .a2_sc
        call a2.argon2_hash_avx2        // advise:ignore cpu-feature-mismatch
        jmp .a2_json
    .a2_sc:
        call a2.argon2_hash
    .a2_json:

        lea rdi, [rel g_body_buf]
        xor esi, esi
        lea rdx, [rel s_a1]
        call app_cstr
        mov rsi, rax
        lea rdx, [rsp + frame.d_b3]
        call app_hex32
        mov rsi, rax
        lea rdx, [rel s_jstr_end]
        call app_cstr
        lea r8, [rel g_body_buf]
        mov r9, rax
        mov edx, 200

    .send_json:
        lea rdi, [rel g_resp_buf]
        mov esi, RESP_BUF_CAP
        lea rcx, [rel s_ct_json]
        call http.http_build_response
        test rax, rax
        js .ret
        mov r15, rax
        add [rel g_bytes_out], r15
        mov rdi, r12
        lea rsi, [rel g_resp_buf]
        mov rdx, r15
        call net.net_send_all
    .ret:
    end
    ret

// ============================================================================
// Entry Point (Multi-Client Epoll Event Loop)
// ============================================================================
_start:
    // Optional argv[1] port
    mov r12d, DEFAULT_PORT
    cmp qword [rsp], 2
    jb .port_ok
    mov rsi, [rsp + 16]
    xor eax, eax
.p_lp:
    movzx ecx, byte [rsi]
    test ecx, ecx
    jz .p_done
    sub ecx, '0'
    cmp ecx, 9
    ja .port_ok
    imul eax, eax, 10
    add eax, ecx
    add rsi, 1
    jmp .p_lp
.p_done:
    test eax, eax
    jz .port_ok
    mov r12d, eax
.port_ok:
    call cpu.has_sha_ni
    mov [rel g_has_shani], eax
    call cpu.has_avx2
    mov [rel g_has_avx2], eax
    call now_ms
    mov [rel g_start_ms], rax

    // Allocate 64 KiB Argon2id working memory + connection table via mmap
    mov edi, ARGON_MEM_B
    mov esi, sys.PROT_READ | sys.PROT_WRITE
    call linux.mmap_anon
    mov [rel g_argon_work], rax

    mov edi, MAX_CONNS * CONN_SLOT_SZ
    mov esi, sys.PROT_READ | sys.PROT_WRITE
    call linux.mmap_anon
    mov [rel g_conns], rax
    // Mark all slots free (fd = -1)
    xor ecx, ecx
.init_slots:
    mov rax, rcx
    shl rax, 13
    add rax, [rel g_conns]
    mov dword [rax], -1
    add ecx, 1
    cmp ecx, MAX_CONNS
    jb .init_slots

    // Listen on 127.0.0.1:port
    mov edi, 0x0100007f
    mov esi, r12d
    mov edx, 64
    call net.net_tcp_listen
    test rax, rax
    js .fatal
    mov r13, rax                    // listen_fd

    // Create epoll instance & register listen_fd (data = 0xFFFFFFFF = sentinel for listener)
    mov edi, sys.EPOLL_CLOEXEC
    call linux.epoll_create1
    test rax, rax
    js .fatal
    mov r14, rax                    // epfd

    mov dword [rel g_ev_add + sys.EpollEvent.events], sys.EPOLLIN
    mov qword [rel g_ev_add + sys.EpollEvent.data], 0xffffffff
    mov rdi, r14
    mov esi, sys.EPOLL_CTL_ADD
    mov edx, r13d
    lea rcx, [rel g_ev_add]
    call linux.epoll_ctl

    // Print startup banner
    lea rdi, [rel g_body_buf]
    xor esi, esi
    lea rdx, [rel s_banner]
    call app_cstr
    mov rsi, rax
    mov rdx, r12
    call app_u64
    mov rsi, rax
    lea rdx, [rel s_nl]
    call app_cstr
    mov edi, sys.STDOUT
    lea rsi, [rel g_body_buf]
    mov rdx, rax
    call linux.write_all

    // Main epoll_wait event loop
.ev_loop:
    mov rdi, r14
    lea rsi, [rel g_events]
    mov edx, 32
    mov ecx, -1
    call linux.epoll_wait
    test rax, rax
    js .ev_loop
    mov r15, rax                    // nev
    xor ebx, ebx                    // i
.ev_iter:
    cmp rbx, r15
    jae .ev_loop
    imul rcx, rbx, sys.EpollEvent.SIZE
    lea r8, [rel g_events]
    add r8, rcx
    mov r9, [r8 + sys.EpollEvent.data]
    cmp r9, 0xffffffff
    jne .client_ev

    // Accept new client (non-blocking)
    mov rdi, r13
    mov esi, 1
    call net.net_tcp_accept
    test rax, rax
    js .ev_next
    mov r10, rax                    // cfd

    // Find free slot
    xor ecx, ecx
.find_slot:
    cmp ecx, MAX_CONNS
    jae .no_slot
    mov rax, rcx
    shl rax, 13
    add rax, [rel g_conns]
    cmp dword [rax], -1
    je .got_slot
    add ecx, 1
    jmp .find_slot
.no_slot:
    mov rdi, r10
    call linux.close
    jmp .ev_next
.got_slot:
    mov [rax], r10d                 // slot.fd = cfd
    mov dword [rax + 4], 0          // slot.rx_len = 0
    mov dword [rel g_ev_add + sys.EpollEvent.events], sys.EPOLLIN
    mov [rel g_ev_add + sys.EpollEvent.data], rcx
    mov rdi, r14
    mov esi, sys.EPOLL_CTL_ADD
    mov edx, r10d
    lea rcx, [rel g_ev_add]
    call linux.epoll_ctl
    jmp .ev_next

.client_ev:
    // r9 = slot index; power-of-2 slot shift (8192 = 1 << 13)!
    mov rax, r9
    shl rax, 13
    add rax, [rel g_conns]
    mov rbp, rax                    // slot* (preserved across all calls!)
    mov edi, [rbp]                  // cfd
    test edi, edi
    js .ev_next

    mov ecx, [rbp + 4]              // rx_len
    mov edx, CONN_RX_CAP
    sub edx, ecx
    jz .close_slot
    lea rsi, [rbp + 16]
    add rsi, rcx
    call net.net_recv_some
    test rax, rax
    jle .close_slot

    add [rel g_bytes_in], rax
    add dword [rbp + 4], eax

    // Parse HTTP/1.1 request
    lea rdi, [rbp + 16]
    mov esi, [rbp + 4]
    lea rdx, [rel g_req]
    call http.http_parse_request
    cmp eax, http.HTTP_INCOMPLETE
    je .ev_next
    cmp eax, http.HTTP_OK
    jne .close_slot

    // Serve request!
    mov edi, [rbp]
    lea rsi, [rbp + 16]
    lea rdx, [rel g_req]
    call handle_request
    test rax, rax
    js .close_slot

    // Keep-Alive or close?
    cmp dword [rel g_req + http.HttpRequest.keep_alive], 0
    je .close_slot
    mov dword [rbp + 4], 0          // reset rx_len for next keep-alive request
    jmp .ev_next

.close_slot:
    mov edi, [rbp]
    mov dword [rbp], -1
    mov dword [rbp + 4], 0
    call linux.close
.ev_next:
    add rbx, 1
    jmp .ev_iter

.fatal:
    mov edi, 1
    jmp linux.exit

hex_tbl:     byte "0123456789abcdef"
s_banner:    byte "KYOGRE_HTTP_READY http://127.0.0.1:", 0
s_nl:        byte 10, 0
s_ct_json:   byte "application/json", 0
s_p_root:    byte "/", 0
s_p_health:  byte "/health", 0
s_p_metrics: byte "/metrics", 0
s_p_hash:    byte "/hash", 0
s_p_argon2:  byte "/argon2", 0
s_a2_salt:   byte "kyogre-http-2026"
s_j_root:    byte "{\"server\":\"kyogre-http\",\"endpoints\":[\"/health\",\"/metrics\",\"POST /hash\",\"POST /argon2\"]}"
s_j_root_end:
s_j_health:  byte "{\"status\":\"ok\",\"server\":\"kyogre-http\",\"arch\":\"x86_64\",\"wx\":true}"
s_j_health_end:
s_j_404:     byte "{\"error\":\"not found\"}"
s_j_404_end:
s_m1:        byte "{\"requests\":", 0
s_m2:        byte ",\"bytes_in\":", 0
s_m3:        byte ",\"bytes_out\":", 0
s_m4:        byte ",\"uptime_ms\":", 0
s_jend:      byte "}", 0
s_h1:        byte "{\"len\":", 0
s_h2:        byte ",\"sha256\":\"", 0
s_h3:        byte "\",\"blake2b\":\"", 0
s_h4:        byte "\",\"blake3\":\"", 0
s_a1:        byte "{\"algo\":\"argon2id\",\"m_kib\":64,\"t\":2,\"hash\":\"", 0
s_jstr_end:  byte "\"}", 0

emit mem.text
emit linux.text
emit linux.ipc
emit linux.net
emit cpu.text
emit http.text
emit dns.text
emit net.text
emit sha.text
emit sha.text_shani
emit b2b.text
emit b2b.text_avx2
emit blake3.text
emit blake3.text_avx2
emit a2.text
emit a2.text_avx2

align 0x1000
text_end:

region bss, address=text_end
    g_has_shani:  reserve u32, align=4
    g_has_avx2:   reserve u32, align=4
    g_start_ms:   reserve u64, align=8
    g_req_count:  reserve u64, align=8
    g_bytes_in:   reserve u64, align=8
    g_bytes_out:  reserve u64, align=8
    g_argon_work: reserve u64, align=8
    g_conns:      reserve u64, align=8
    g_req:        reserve http.HttpRequest, align=8
    g_ev_add:     reserve sys.EpollEvent, align=8
    g_events:     reserve u8[384], align=8          // 32 * 12 bytes
    g_body_buf:   reserve u8[BODY_BUF_CAP], align=16
    g_resp_buf:   reserve u8[RESP_BUF_CAP], align=16
    mem_end:
end
