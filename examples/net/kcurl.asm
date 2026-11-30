// examples/net/kcurl.asm — Zero-Dependency Strict W^X HTTP/1.1 + DNS Client
// Pure self-hosted Kyogre x86-64 assembly composing std/net/{http,dns} & std/os/net_linux!
//
// Usage:
//   ./kcurl <host> <port> <path> [POST_body]
//   Examples:
//     ./kcurl 127.0.0.1 8080 /health
//     ./kcurl localhost 8080 /hash "hello world"
//     ./kcurl example.com 80 /

bits 64
org 0x400000

import "../../std/abi/elf64.asm" as elf
import "../../std/abi/linux.asm" as sys
import "../../std/os/linux.asm" as linux
import "../../std/net/http.asm" as http
import "../../std/net/dns.asm" as dns
import "../../std/os/net_linux.asm" as net

REQ_CAP  = 4096
RESP_CAP = 65536

// Strict W^X ELF64 Header
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=text_end - ehdr, rw_vaddr=text_end, rw_filesz=0, rw_memsz=mem_end - text_end)

_start:
    mov r12, [rsp]                  // argc
    cmp r12, 4
    jb .usage
    mov r13, [rsp + 16]             // host
    mov r14, [rsp + 24]             // port str
    mov r15, [rsp + 32]             // path
    xor ebx, ebx                    // body = NULL
    cmp r12, 5
    jb .parse_port
    mov rbx, [rsp + 40]             // POST body

.parse_port:
    xor eax, eax
    mov rsi, r14
.plp:
    movzx ecx, byte [rsi]
    test ecx, ecx
    jz .port_done
    sub ecx, '0'
    cmp ecx, 9
    ja .usage
    imul eax, eax, 10
    add eax, ecx
    add rsi, 1
    jmp .plp
.port_done:
    mov r14, rax                    // port u16

    // Resolve host (localhost / IPv4 / live RFC 1035 UDP DNS!)
    mov rdi, r13
    call net.net_resolve_ipv4
    test rax, rax
    js .err_dns

    // Connect TCP
    mov edi, eax
    mov esi, r14d
    call net.net_tcp_connect
    test rax, rax
    js .err_conn
    mov r12, rax                    // sock_fd

    // Build HTTP/1.1 request
    lea rdi, [rel g_req_buf]
    mov esi, REQ_CAP
    lea rdx, [rel s_get]
    test rbx, rbx
    jz .do_build
    lea rdx, [rel s_post]
.do_build:
    mov rcx, r13
    mov r8, r15
    mov r9, rbx
    call http.http_build_request
    test rax, rax
    js .err_conn

    // Send request
    mov rdi, r12
    lea rsi, [rel g_req_buf]
    mov rdx, rax
    call net.net_send_all
    test rax, rax
    js .err_conn

    // Receive response until Content-Length satisfied or EOF
    xor r14d, r14d                  // total_rx
.rx_lp:
    mov edx, RESP_CAP
    sub edx, r14d
    jz .rx_done
    mov rdi, r12
    lea rsi, [rel g_resp_buf]
    add rsi, r14
    call net.net_recv_some
    test rax, rax
    jle .rx_done
    add r14, rax
    lea rdi, [rel g_resp_buf]
    mov rsi, r14
    lea rdx, [rel g_resp]
    call http.http_parse_response
    test eax, eax                   // HTTP_OK == 0
    jnz .rx_lp
    cmp dword [rel g_resp + http.HttpResponse.has_clen], 1
    je .rx_done
    jmp .rx_lp

.rx_done:
    mov rdi, r12
    call linux.close

    lea rdi, [rel g_resp_buf]
    mov rsi, r14
    lea rdx, [rel g_resp]
    call http.http_parse_response
    test eax, eax                   // HTTP_OK == 0
    jnz .raw_out

    // Write parsed body + trailing newline to stdout
    mov eax, [rel g_resp + http.HttpResponse.body_off]
    lea rsi, [rel g_resp_buf]
    add rsi, rax
    mov edx, [rel g_resp + http.HttpResponse.body_len]
    mov edi, sys.STDOUT
    call linux.write_all
    mov edi, sys.STDOUT
    lea rsi, [rel s_nl]
    mov edx, 1
    call linux.write_all
    xor edi, edi
    jmp linux.exit

.raw_out:
    mov edi, sys.STDOUT
    lea rsi, [rel g_resp_buf]
    mov rdx, r14
    call linux.write_all
    xor edi, edi
    jmp linux.exit

.usage:
    mov edi, sys.STDERR
    lea rsi, [rel s_usage]
    mov edx, 48
    call linux.write_all
    mov edi, 2
    jmp linux.exit

.err_dns:
    mov edi, sys.STDERR
    lea rsi, [rel s_edns]
    mov edx, 27
    call linux.write_all
    mov edi, 1
    jmp linux.exit

.err_conn:
    mov edi, sys.STDERR
    lea rsi, [rel s_econn]
    mov edx, 27
    call linux.write_all
    mov edi, 1
    jmp linux.exit

s_get:   byte "GET", 0
s_post:  byte "POST", 0
s_nl:    byte 10
s_usage: byte "usage: kcurl <host> <port> <path> [POST_body]", 10, 0
s_edns:  byte "kcurl: DNS resolve failed", 10, 0
s_econn: byte "kcurl: TCP connect failed", 10, 0

emit linux.text
emit linux.ipc
emit linux.net
emit http.text
emit dns.text
emit net.text

align 0x1000
text_end:

region bss, address=text_end
    g_resp:     reserve http.HttpResponse, align=8
    g_req_buf:  reserve u8[REQ_CAP], align=16
    g_resp_buf: reserve u8[RESP_CAP], align=16
    mem_end:
end
