// std/net/http.asm — Layer 1: Freestanding Dual-Arch HTTP/1.1 Parser, Builder & IPv4 Parser
// Dependencies: none (zero OS/syscall references, 100% freestanding, fuzzable)
// Regions: text
//
// Supported on BOTH x86_64 and aarch64!
// All functions are strictly bounds-checked against caller-supplied buffer lengths.
//
// Return codes for http_parse_request / http_parse_response:
//   HTTP_OK          =  0  (complete headers + full Content-Length body present)
//   HTTP_INCOMPLETE  =  1  (need more bytes from socket)
//   HTTP_ERR         = -1  (malformed HTTP syntax / overflow)

if_arch x86
    bits 64
end

HTTP_OK         = 0
HTTP_INCOMPLETE = 1
HTTP_ERR        = -1

HTTP_METHOD_UNKNOWN = 0
HTTP_METHOD_GET     = 1
HTTP_METHOD_POST    = 2
HTTP_METHOD_PUT     = 3
HTTP_METHOD_DELETE  = 4
HTTP_METHOD_HEAD    = 5
HTTP_METHOD_OPTIONS = 6

HTTP_WS_UPGRADE_LEN = 129

struct HttpRequest
    method_id:       u32        // +0
    keep_alive:      u32        // +4  (1 = HTTP/1.1 default or Connection: keep-alive, 0 = close)
    method_off:      u32        // +8
    method_len:      u32        // +12
    path_off:        u32        // +16 (path without query string)
    path_len:        u32        // +20
    query_off:       u32        // +24 (after '?', or 0 if none)
    query_len:       u32        // +28
    host_off:        u32        // +32
    host_len:        u32        // +36
    ctype_off:       u32        // +40
    ctype_len:       u32        // +44
    hdr_end:         u32        // +48 (offset right after "\r\n\r\n")
    header_count:    u32        // +52
    body_off:        u32        // +56
    body_len:        u32        // +60
    content_length:  u64        // +64
end
assert HttpRequest.SIZE == 72

struct HttpResponse
    status_code:     u32        // +0  (e.g. 200, 404, 500)
    has_clen:        u32        // +4  (1 if Content-Length header was present)
    is_chunked:      u32        // +8  (1 if Transfer-Encoding: chunked)
    hdr_end:         u32        // +12 (offset right after "\r\n\r\n")
    body_off:        u32        // +16
    body_len:        u32        // +20
    content_length:  u64        // +24
end
assert HttpResponse.SIZE == 32

if_arch x86_64
    contract _http_ieq_x
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rax, rcx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _http_app_x
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rax, rsi, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract _http_app_cstr_x
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rax, rsi, r8..r10, flags
        stack_max 0
        stack_net 0
    end
    contract _http_app_u64_x
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    // http_parse_ipv4(rdi=str, rsi=len) -> rax = net-order u32 (0..0xFFFFFFFF) or -1
    contract http_parse_ipv4
        inputs    rdi, rsi
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    // http_parse_request(rdi=buf, rsi=len, rdx=HttpRequest*) -> rax = HTTP_OK / HTTP_INCOMPLETE / HTTP_ERR
    contract http_parse_request
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    // http_parse_response(rdi=buf, rsi=len, rdx=HttpResponse*) -> rax = HTTP_OK / HTTP_INCOMPLETE / HTTP_ERR
    contract http_parse_response
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    // http_build_response(rdi=out, rsi=cap, rdx=status, rcx=ctype_cstr, r8=body, r9=body_len) -> rax = written len or -1
    contract http_build_response
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end
    // http_build_request(rdi=out, rsi=cap, rdx=method_cstr, rcx=host_cstr, r8=path_cstr, r9=body_cstr_or_null) -> rax = written len or -1
    contract http_build_request
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end
    // http_find_header(rdi=buf, rsi=hdr_end, rdx=name, rcx=name_len) -> (rax=val_ptr, rdx=val_len) or (0, 0)
    contract http_find_header
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx
        clobbers  rax, rdx, rsi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    // http_build_ws_upgrade_response(rdi=accept_key28, rsi=dst, rdx=cap) -> rax = 129 or -1
    contract http_build_ws_upgrade_response
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rax, rcx, r8, flags
        stack_max 0
        stack_net 0
    end
elseif_arch aarch64
    contract _http_ieq_a
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x0, x3..x5, flags
        stack_max 0
        stack_net 0
    end
    contract _http_app_a
        inputs    x0, x1, x2, x3, x4
        outputs   x0
        clobbers  x0, x1, x5..x7, flags
        stack_max 0
        stack_net 0
    end
    contract _http_app_cstr_a
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x0, x1, x4..x7, flags
        stack_max 0
        stack_net 0
    end
    contract _http_app_u64_a
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x0..x11, flags
        stack_max 64
        stack_net 0
    end
    contract http_parse_ipv4
        inputs    x0, x1
        outputs   x0
        clobbers  x0..x12, flags
        stack_max 0
        stack_net 0
    end
    contract http_parse_request
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x0..x15, flags
        stack_max 128
        stack_net 0
    end
    contract http_parse_response
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x0..x15, flags
        stack_max 128
        stack_net 0
    end
    contract http_build_response
        inputs    x0, x1, x2, x3, x4, x5
        outputs   x0
        clobbers  x0..x15, flags
        stack_max 160
        stack_net 0
    end
    contract http_build_request
        inputs    x0, x1, x2, x3, x4, x5
        outputs   x0
        clobbers  x0..x15, flags
        stack_max 160
        stack_net 0
    end
    // http_find_header(x0=buf, x1=hdr_end, x2=name, x3=name_len) -> (x0=val_ptr, x1=val_len) or (0, 0)
    contract http_find_header
        inputs    x0, x1, x2, x3
        outputs   x0, x1
        clobbers  x0, x1, x4..x11, flags
        stack_max 0
        stack_net 0
    end
    // http_build_ws_upgrade_response(x0=accept_key28, x1=dst, x2=cap) -> x0 = 129 or -1
    contract http_build_ws_upgrade_response
        inputs    x0, x1, x2
        outputs   x0
        clobbers  x0, x3..x6, flags
        stack_max 0
        stack_net 0
    end
else
    assert 0
end

region text
if_arch x86_64
    // Internal helper: ascii case-insensitive compare (rdi=a, rsi=b, rdx=len) -> eax=1 if equal else 0
    align 16
    _http_ieq_x:
        xor ecx, ecx
    .lp:
        cmp rcx, rdx
        jae .yes
        movzx eax, byte [rdi + rcx]
        movzx r8d, byte [rsi + rcx]
        cmp eax, 'A'
        jb .a_ok
        cmp eax, 'Z'
        ja .a_ok
        or eax, 0x20
    .a_ok:
        cmp r8d, 'A'
        jb .b_ok
        cmp r8d, 'Z'
        ja .b_ok
        or r8d, 0x20
    .b_ok:
        cmp eax, r8d
        jne .no
        add rcx, 1
        jmp .lp
    .yes:
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // Internal helper: append raw bytes (rdi=dst, rsi=pos, rdx=cap, rcx=src, r8=n) -> rax=new_pos or -1
    align 16
    _http_app_x:
        lea rax, [rsi + r8]
        cmp rax, rdx
        ja .ovf
        xor r9d, r9d
    .lp8:
        lea r10, [r9 + 8]
        cmp r10, r8
        ja .lp
        mov r10, qword [rcx + r9]
        mov qword [rdi + rsi], r10
        add rsi, 8
        add r9, 8
        jmp .lp8
    .lp:
        cmp r9, r8
        jae .ok
        mov r10b, [rcx + r9]
        mov [rdi + rsi], r10b
        add rsi, 1
        add r9, 1
        jmp .lp
    .ok:
        mov rax, rsi
        ret
    .ovf:
        mov rax, -1
        ret

    // Internal helper: append NUL-terminated cstr (rdi=dst, rsi=pos, rdx=cap, rcx=cstr) -> rax=new_pos or -1
    align 16
    _http_app_cstr_x:
        xor r8d, r8d
    .ln:
        cmp byte [rcx + r8], 0
        je _http_app_x
        add r8, 1
        jmp .ln

    // Internal helper: append unsigned decimal u64 (rdi=dst, rsi=pos, rdx=cap, rcx=val) -> rax=new_pos or -1
    align 16
    _http_app_u64_x:
        frame locals(tmp: u8[24]), align 16
            mov r10, rdx            // cap
            mov r11, rsi            // pos
            lea r8, [rsp + frame.tmp + 24]
            mov rax, rcx
            mov r9d, 10
            test rax, rax
            jnz .div_lp
            sub r8, 1
            mov byte [r8], '0'
            jmp .copy
        .div_lp:
            xor edx, edx
            div r9
            add dl, '0'
            sub r8, 1
            mov [r8], dl
            test rax, rax
            jnz .div_lp
        .copy:
            lea r9, [rsp + frame.tmp + 24]
            sub r9, r8              // len
            mov rsi, r11
            mov rdx, r10
            mov rcx, r8
            mov r8, r9
            call _http_app_x
        end
        ret

    // http_parse_ipv4(rdi=str, rsi=len) -> rax = net-order u32 (byte0 in low bits!) or -1
    align 16
    http_parse_ipv4:
        xor ecx, ecx                // pos
        xor r8d, r8d                // octet_idx (0..3)
        xor r9d, r9d                // result u32
    .oct:
        cmp rcx, rsi
        jae .bad
        xor eax, eax                // val
        xor edx, edx                // digits
    .dig:
        cmp rcx, rsi
        jae .end_oct
        movzx r10d, byte [rdi + rcx]
        cmp r10d, '.'
        je .end_oct
        sub r10d, '0'
        cmp r10d, 9
        ja .bad
        imul eax, eax, 10
        add eax, r10d
        cmp eax, 255
        ja .bad
        add edx, 1
        cmp edx, 3
        ja .bad
        add rcx, 1
        jmp .dig
    .end_oct:
        test edx, edx
        jz .bad
        // Store octet r8 at shift (r8 * 8) -> little-endian memory order = network byte order!
        mov r11d, ecx
        mov ecx, r8d
        shl ecx, 3
        shl eax, cl
        or r9d, eax
        mov ecx, r11d
        add r8d, 1
        cmp r8d, 4
        je .done_check
        cmp rcx, rsi
        jae .bad
        cmp byte [rdi + rcx], '.'
        jne .bad
        add rcx, 1
        jmp .oct
    .done_check:
        cmp rcx, rsi
        jne .bad
        mov eax, r9d
        ret
    .bad:
        mov rax, -1
        ret

    // http_parse_request(rdi=buf, rsi=len, rdx=HttpRequest*) -> rax
    align 16
    http_parse_request:
        frame save rbx, r12, r13, r14, r15, align 16
            mov r12, rdi            // buf
            mov r13, rsi            // len
            mov r14, rdx            // req*

            // Zero HttpRequest (72 bytes = 9 qwords)
            xor eax, eax
            xor ecx, ecx
        .zlp:
            mov [r14 + rcx * 8], rax
            add ecx, 1
            cmp ecx, 9
            jb .zlp
            mov dword [r14 + HttpRequest.keep_alive], 1

            // 1. Find "\r\n\r\n" header terminator
            cmp r13, 4
            jb .incomp
            xor rcx, rcx
            lea r8, [r13 - 3]
        .find_end:
            cmp rcx, r8
            jae .incomp
            cmp dword [r12 + rcx], 0x0a0d0a0d
            je .found_end
            add rcx, 1
            jmp .find_end
        .found_end:
            lea r15, [rcx + 4]      // hdr_end
            mov [r14 + HttpRequest.hdr_end], r15d

            // 2. Parse request line: METHOD SP TARGET SP HTTP/1.x CRLF
            xor rbx, rbx            // cursor
            // Method
            mov [r14 + HttpRequest.method_off], ebx
        .m_lp:
            cmp rbx, r15
            jae .bad
            movzx eax, byte [r12 + rbx]
            cmp eax, ' '
            je .m_end
            cmp eax, 13
            je .bad
            cmp eax, 10
            je .bad
            add rbx, 1
            jmp .m_lp
        .m_end:
            test rbx, rbx
            jz .bad
            mov [r14 + HttpRequest.method_len], ebx
            // Classify method
            cmp rbx, 3
            jne .m_chk4
            cmp byte [r12], 'G'
            jne .m_put
            cmp word [r12 + 1], 0x5445  // "ET"
            jne .m_done
            mov dword [r14 + HttpRequest.method_id], HTTP_METHOD_GET
            jmp .m_done
        .m_put:
            cmp byte [r12], 'P'
            jne .m_done
            cmp word [r12 + 1], 0x5455  // "UT"
            jne .m_done
            mov dword [r14 + HttpRequest.method_id], HTTP_METHOD_PUT
            jmp .m_done
        .m_chk4:
            cmp rbx, 4
            jne .m_chk6
            cmp dword [r12], 0x54534f50     // "POST"
            jne .m_head
            mov dword [r14 + HttpRequest.method_id], HTTP_METHOD_POST
            jmp .m_done
        .m_head:
            cmp dword [r12], 0x44414548     // "HEAD"
            jne .m_done
            mov dword [r14 + HttpRequest.method_id], HTTP_METHOD_HEAD
            jmp .m_done
        .m_chk6:
            cmp rbx, 6
            jne .m_done
            cmp dword [r12], 0x454c4544     // "DELE"
            jne .m_done
            cmp word [r12 + 4], 0x4554      // "TE"
            jne .m_done
            mov dword [r14 + HttpRequest.method_id], HTTP_METHOD_DELETE
        .m_done:
            add rbx, 1                      // skip ' '
            mov [r14 + HttpRequest.path_off], ebx
            mov r8, rbx                     // path_start
            xor r9d, r9d                    // found_q = 0
        .p_lp:
            cmp rbx, r15
            jae .bad
            movzx eax, byte [r12 + rbx]
            cmp eax, ' '
            je .p_end
            cmp eax, 13
            je .bad
            cmp eax, 10
            je .bad
            cmp eax, '?'
            jne .p_next
            test r9d, r9d
            jnz .p_next
            mov r9d, 1
            mov rcx, rbx
            sub rcx, r8
            mov [r14 + HttpRequest.path_len], ecx
            lea rcx, [rbx + 1]
            mov [r14 + HttpRequest.query_off], ecx
        .p_next:
            add rbx, 1
            jmp .p_lp
        .p_end:
            test r9d, r9d
            jnz .p_has_q
            mov rcx, rbx
            sub rcx, r8
            test rcx, rcx
            jz .bad
            mov [r14 + HttpRequest.path_len], ecx
            jmp .ver_chk
        .p_has_q:
            mov ecx, [r14 + HttpRequest.query_off]
            mov rax, rbx
            sub rax, rcx
            mov [r14 + HttpRequest.query_len], eax
        .ver_chk:
            add rbx, 1                      // skip ' '
            lea rcx, [rbx + 10]
            cmp rcx, r15
            ja .bad
            cmp dword [r12 + rbx], 0x50545448   // "HTTP"
            jne .bad
            cmp word [r12 + rbx + 4], 0x312f    // "/1"
            jne .bad
            cmp byte [r12 + rbx + 6], '.'
            jne .bad
            movzx eax, byte [r12 + rbx + 7]
            cmp eax, '0'
            jne .ver_11
            mov dword [r14 + HttpRequest.keep_alive], 0
            jmp .ver_crlf
        .ver_11:
            cmp eax, '1'
            jne .bad
        .ver_crlf:
            cmp word [r12 + rbx + 8], 0x0a0d
            jne .bad
            add rbx, 10

            // 3. Parse header lines until rbx >= hdr_end - 2
            lea r10, [r15 - 2]
        .hdr_lp:
            cmp rbx, r10
            jae .hdr_done
            mov r8, rbx                     // name_start
            // Find ':' and '\r\n'
            mov r9, -1                      // colon_pos
        .hl_scan:
            cmp rbx, r15
            jae .bad
            cmp word [r12 + rbx], 0x0a0d
            je .hl_eol
            cmp r9, -1
            jne .hl_nx
            cmp byte [r12 + rbx], ':'
            jne .hl_nx
            mov r9, rbx
        .hl_nx:
            add rbx, 1
            jmp .hl_scan
        .hl_eol:
            cmp r9, -1
            je .bad
            add dword [r14 + HttpRequest.header_count], 1
            // name = [r8, r9), val_start = r9 + 1 (skip leading spaces/tabs), val_end = rbx
            mov rcx, r9
            sub rcx, r8                     // name_len
            lea r11, [r9 + 1]
        .trim_l:
            cmp r11, rbx
            jae .trim_done
            movzx eax, byte [r12 + r11]
            cmp eax, ' '
            je .tl_adv
            cmp eax, 9
            jne .trim_done
        .tl_adv:
            add r11, 1
            jmp .trim_l
        .trim_done:
            // Check Host (len 4)
            cmp rcx, 4
            jne .chk_clen
            lea rdi, [r12 + r8]
            lea rsi, [rel _s_host]
            mov edx, 4
            call _http_ieq_x
            test eax, eax
            jz .next_hdr
            mov [r14 + HttpRequest.host_off], r11d
            mov rax, rbx
            sub rax, r11
            mov [r14 + HttpRequest.host_len], eax
            jmp .next_hdr
        .chk_clen:
            // Check Content-Length (len 14)
            cmp rcx, 14
            jne .chk_ctype
            lea rdi, [r12 + r8]
            lea rsi, [rel _s_clen]
            mov edx, 14
            call _http_ieq_x
            test eax, eax
            jz .next_hdr
            xor rax, rax
            mov rdx, r11
            cmp rdx, rbx
            jae .bad
        .cl_lp:
            cmp rdx, rbx
            jae .cl_ok
            movzx r8d, byte [r12 + rdx]
            sub r8d, '0'
            cmp r8d, 9
            ja .bad
            imul rax, rax, 10
            add rax, r8
            cmp rax, 0x10000000             // 256 MiB sanity cap
            ja .bad
            add rdx, 1
            jmp .cl_lp
        .cl_ok:
            mov [r14 + HttpRequest.content_length], rax
            jmp .next_hdr
        .chk_ctype:
            // Check Content-Type (len 12)
            cmp rcx, 12
            jne .chk_conn
            lea rdi, [r12 + r8]
            lea rsi, [rel _s_ctype]
            mov edx, 12
            call _http_ieq_x
            test eax, eax
            jz .next_hdr
            mov [r14 + HttpRequest.ctype_off], r11d
            mov rax, rbx
            sub rax, r11
            mov [r14 + HttpRequest.ctype_len], eax
            jmp .next_hdr
        .chk_conn:
            // Check Connection (len 10)
            cmp rcx, 10
            jne .next_hdr
            lea rdi, [r12 + r8]
            lea rsi, [rel _s_conn]
            mov edx, 10
            call _http_ieq_x
            test eax, eax
            jz .next_hdr
            mov rax, rbx
            sub rax, r11
            cmp rax, 5
            jne .next_hdr
            lea rdi, [r12 + r11]
            lea rsi, [rel _s_close]
            mov edx, 5
            call _http_ieq_x
            test eax, eax
            jz .next_hdr
            mov dword [r14 + HttpRequest.keep_alive], 0
        .next_hdr:
            add rbx, 2                      // skip CRLF
            lea r10, [r15 - 2]
            jmp .hdr_lp

        .hdr_done:
            // 4. Verify body length against content_length
            mov [r14 + HttpRequest.body_off], r15d
            mov rax, [r14 + HttpRequest.content_length]
            mov rcx, r13
            sub rcx, r15                    // avail body bytes
            cmp rcx, rax
            jb .incomp
            mov [r14 + HttpRequest.body_len], eax
            xor eax, eax                    // HTTP_OK
            jmp .ret
        .incomp:
            mov eax, HTTP_INCOMPLETE
            jmp .ret
        .bad:
            mov rax, HTTP_ERR
        .ret:
        end
        ret

    // http_parse_response(rdi=buf, rsi=len, rdx=HttpResponse*) -> rax
    align 16
    http_parse_response:
        frame save rbx, r12, r13, r14, r15, align 16
            mov r12, rdi
            mov r13, rsi
            mov r14, rdx

            xor eax, eax
            mov [r14 + 0], rax
            mov [r14 + 8], rax
            mov [r14 + 16], rax
            mov [r14 + 24], rax

            cmp r13, 4
            jb .incomp
            xor rcx, rcx
            lea r8, [r13 - 3]
        .find_end:
            cmp rcx, r8
            jae .incomp
            cmp dword [r12 + rcx], 0x0a0d0a0d
            je .found_end
            add rcx, 1
            jmp .find_end
        .found_end:
            lea r15, [rcx + 4]
            mov [r14 + HttpResponse.hdr_end], r15d

            // Status line: "HTTP/1.x NNN ..."
            cmp r15, 14
            jb .bad
            cmp dword [r12], 0x50545448     // "HTTP"
            jne .bad
            cmp word [r12 + 4], 0x312f      // "/1"
            jne .bad
            cmp byte [r12 + 6], '.'
            jne .bad
            cmp byte [r12 + 8], ' '
            jne .bad
            // Parse 3-digit status code at [9..11]
            movzx eax, byte [r12 + 9]
            sub eax, '0'
            cmp eax, 9
            ja .bad
            imul eax, eax, 100
            movzx ecx, byte [r12 + 10]
            sub ecx, '0'
            cmp ecx, 9
            ja .bad
            imul ecx, ecx, 10
            add eax, ecx
            movzx ecx, byte [r12 + 11]
            sub ecx, '0'
            cmp ecx, 9
            ja .bad
            add eax, ecx
            mov [r14 + HttpResponse.status_code], eax

            // Advance past status line CRLF
            mov ebx, 12
        .skip_sl:
            cmp rbx, r15
            jae .bad
            cmp word [r12 + rbx], 0x0a0d
            je .sl_ok
            add rbx, 1
            jmp .skip_sl
        .sl_ok:
            add rbx, 2
            lea r10, [r15 - 2]
        .hdr_lp:
            cmp rbx, r10
            jae .hdr_done
            mov r8, rbx
            mov r9, -1
        .hl_sc:
            cmp rbx, r15
            jae .bad
            cmp word [r12 + rbx], 0x0a0d
            je .hl_eol
            cmp r9, -1
            jne .hl_nx
            cmp byte [r12 + rbx], ':'
            jne .hl_nx
            mov r9, rbx
        .hl_nx:
            add rbx, 1
            jmp .hl_sc
        .hl_eol:
            cmp r9, -1
            je .bad
            mov rcx, r9
            sub rcx, r8
            lea r11, [r9 + 1]
        .tl:
            cmp r11, rbx
            jae .tl_ok
            cmp byte [r12 + r11], ' '
            jne .tl_ok
            add r11, 1
            jmp .tl
        .tl_ok:
            cmp rcx, 14
            jne .chk_te
            lea rdi, [r12 + r8]
            lea rsi, [rel _s_clen]
            mov edx, 14
            call _http_ieq_x
            test eax, eax
            jz .nx_h
            xor rax, rax
            mov rdx, r11
            cmp rdx, rbx
            jae .bad
        .cl_l:
            cmp rdx, rbx
            jae .cl_s
            movzx r8d, byte [r12 + rdx]
            sub r8d, '0'
            cmp r8d, 9
            ja .bad
            imul rax, rax, 10
            add rax, r8
            add rdx, 1
            jmp .cl_l
        .cl_s:
            mov [r14 + HttpResponse.content_length], rax
            mov dword [r14 + HttpResponse.has_clen], 1
            jmp .nx_h
        .chk_te:
            cmp rcx, 17
            jne .nx_h
            lea rdi, [r12 + r8]
            lea rsi, [rel _s_te]
            mov edx, 17
            call _http_ieq_x
            test eax, eax
            jz .nx_h
            mov dword [r14 + HttpResponse.is_chunked], 1
        .nx_h:
            add rbx, 2
            lea r10, [r15 - 2]
            jmp .hdr_lp
        .hdr_done:
            mov [r14 + HttpResponse.body_off], r15d
            mov rcx, r13
            sub rcx, r15
            cmp dword [r14 + HttpResponse.has_clen], 0
            je .no_clen
            mov rax, [r14 + HttpResponse.content_length]
            cmp rcx, rax
            jb .incomp
            mov [r14 + HttpResponse.body_len], eax
            xor eax, eax
            jmp .ret
        .no_clen:
            mov [r14 + HttpResponse.body_len], ecx
            xor eax, eax
            jmp .ret
        .incomp:
            mov eax, HTTP_INCOMPLETE
            jmp .ret
        .bad:
            mov rax, HTTP_ERR
        .ret:
        end
        ret

    // http_build_response(rdi=out, rsi=cap, rdx=status, rcx=ctype_cstr, r8=body, r9=body_len) -> rax=total_len or -1
    align 16
    http_build_response:
        frame save rbx, r12, r13, r14, r15, locals(s_ctype: u64, s_body: u64, s_blen: u64), align 16
            mov r12, rdi                // out
            mov r13, rsi                // cap
            mov r14, rdx                // status
            mov [rsp + frame.s_ctype], rcx
            mov [rsp + frame.s_body], r8
            mov [rsp + frame.s_blen], r9

            // "HTTP/1.1 "
            xor esi, esi
            mov rdi, r12
            mov rdx, r13
            lea rcx, [rel _s_h11]
            call _http_app_cstr_x
            test rax, rax
            js .fail
            mov r15, rax

            // status code
            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            mov rcx, r14
            call _http_app_u64_x
            test rax, rax
            js .fail
            mov r15, rax

            // reason phrase
            lea rcx, [rel _s_r_ok]
            cmp r14d, 200
            je .got_r
            lea rcx, [rel _s_r_bad]
            cmp r14d, 400
            je .got_r
            lea rcx, [rel _s_r_nf]
            cmp r14d, 404
            je .got_r
            lea rcx, [rel _s_r_err]
        .got_r:
            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            call _http_app_cstr_x
            test rax, rax
            js .fail
            mov r15, rax

            // "Content-Type: " + ctype
            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            lea rcx, [rel _s_h_ct]
            call _http_app_cstr_x
            test rax, rax
            js .fail
            mov r15, rax

            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            mov rcx, [rsp + frame.s_ctype]
            call _http_app_cstr_x
            test rax, rax
            js .fail
            mov r15, rax

            // "\r\nContent-Length: " + body_len + "\r\nServer: kyogre/1.0\r\nConnection: keep-alive\r\n\r\n"
            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            lea rcx, [rel _s_h_cl]
            call _http_app_cstr_x
            test rax, rax
            js .fail
            mov r15, rax

            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            mov rcx, [rsp + frame.s_blen]
            call _http_app_u64_x
            test rax, rax
            js .fail
            mov r15, rax

            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            lea rcx, [rel _s_h_tail]
            call _http_app_cstr_x
            test rax, rax
            js .fail
            mov r15, rax

            // Append body if len > 0
            mov r8, [rsp + frame.s_blen]
            test r8, r8
            jz .ok
            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            mov rcx, [rsp + frame.s_body]
            call _http_app_x
            test rax, rax
            js .fail
            mov r15, rax
        .ok:
            mov rax, r15
            jmp .done
        .fail:
            mov rax, -1
        .done:
        end
        ret

    // http_build_request(rdi=out, rsi=cap, rdx=method, rcx=host, r8=path, r9=body_cstr_or_null) -> rax=len or -1
    align 16
    http_build_request:
        frame save rbx, r12, r13, r14, r15, locals(s_host: u64, s_path: u64, s_body: u64, s_blen: u64), align 16
            mov r12, rdi
            mov r13, rsi
            mov [rsp + frame.s_host], rcx
            mov [rsp + frame.s_path], r8
            mov [rsp + frame.s_body], r9

            // Compute body_len if body != NULL
            xor eax, eax
            test r9, r9
            jz .blen_ok
        .bl_lp:
            cmp byte [r9 + rax], 0
            je .blen_ok
            add rax, 1
            jmp .bl_lp
        .blen_ok:
            mov [rsp + frame.s_blen], rax

            // method + " " + path + " HTTP/1.1\r\nHost: " + host
            xor esi, esi
            mov rdi, r12
            mov rcx, rdx
            mov rdx, r13
            call _http_app_cstr_x
            test rax, rax
            js .fail
            mov r15, rax

            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            lea rcx, [rel _s_sp]
            call _http_app_cstr_x
            test rax, rax
            js .fail
            mov r15, rax

            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            mov rcx, [rsp + frame.s_path]
            call _http_app_cstr_x
            test rax, rax
            js .fail
            mov r15, rax

            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            lea rcx, [rel _s_rq_mid]
            call _http_app_cstr_x
            test rax, rax
            js .fail
            mov r15, rax

            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            mov rcx, [rsp + frame.s_host]
            call _http_app_cstr_x
            test rax, rax
            js .fail
            mov r15, rax

            mov r14, [rsp + frame.s_blen]
            test r14, r14
            jz .no_body

            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            lea rcx, [rel _s_rq_post]
            call _http_app_cstr_x
            test rax, rax
            js .fail
            mov r15, rax

            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            mov rcx, r14
            call _http_app_u64_x
            test rax, rax
            js .fail
            mov r15, rax

            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            lea rcx, [rel _s_rq_end]
            call _http_app_cstr_x
            test rax, rax
            js .fail
            mov r15, rax

            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            mov rcx, [rsp + frame.s_body]
            mov r8, r14
            call _http_app_x
            test rax, rax
            js .fail
            jmp .done

        .no_body:
            mov rdi, r12
            mov rsi, r15
            mov rdx, r13
            lea rcx, [rel _s_rq_end]
            call _http_app_cstr_x
            test rax, rax
            js .fail
            jmp .done
        .fail:
            mov rax, -1
        .done:
        end
        ret

    // http_find_header(rdi=buf, rsi=hdr_end, rdx=name, rcx=name_len) -> (rax=val_ptr, rdx=val_len) or (0, 0)
    // Case-insensitive RFC 9112 header lookup over HTTP/1.1 request or response headers.
    // Skips the start-line, enforces CRLF boundaries, rejects obs-fold/bare CR/LF/missing-colon lines
    // encountered before a match, trims leading & trailing SP/HTAB from value, and returns (non-NULL, 0)
    // for present empty headers vs (0, 0) on miss.
    align 16
    http_find_header:
        test rdi, rdi
        jz .miss
        test rdx, rdx
        jz .miss
        test rcx, rcx
        jz .miss
        cmp rsi, 2
        jb .miss
        sub rsi, 1                  // rsi = limit = hdr_end - 1
        xor r8d, r8d                // r8 = pos
    .skip_start:
        cmp r8, rsi
        jae .miss
        movzx eax, byte [rdi + r8]
        cmp eax, 13
        je .start_cr
        cmp eax, 10
        je .miss
        add r8, 1
        jmp .skip_start
    .start_cr:
        movzx eax, byte [rdi + r8 + 1]
        cmp eax, 10
        jne .miss
        add r8, 2                   // past start-line CRLF
    .hdr_loop:
        cmp r8, rsi
        jae .miss
        movzx eax, byte [rdi + r8]
        cmp eax, 13
        je .maybe_end
        cmp eax, 10
        je .miss
        cmp eax, 32
        je .miss                    // reject obs-fold continuation line
        cmp eax, 9
        je .miss
        mov r9, r8                  // r9 = line_start
        mov r10, -1                 // r10 = colon_pos (-1 = unseen)
    .scan_line:
        cmp r8, rsi
        jae .miss
        movzx eax, byte [rdi + r8]
        cmp eax, 13
        je .line_cr
        cmp eax, 10
        je .miss
        cmp eax, ':'
        jne .scan_next
        cmp r10, -1
        jne .scan_next
        mov r10, r8
    .scan_next:
        add r8, 1
        jmp .scan_line
    .maybe_end:
        movzx eax, byte [rdi + r8 + 1]
        cmp eax, 10
        je .miss                    // reached blank line "\r\n"
        jmp .miss                   // bare CR at line start -> invalid
    .line_cr:
        movzx eax, byte [rdi + r8 + 1]
        cmp eax, 10
        jne .miss
        cmp r10, -1
        je .miss                    // malformed header line without ':'
        mov r11, r10
        sub r11, r9                 // name len on this line
        cmp r11, rcx
        jne .next_line
        xor r11d, r11d              // k = 0; r9 advances to colon_pos on full match
    .cmp_lp:
        cmp r11, rcx
        jae .matched
        movzx eax, byte [rdi + r9]
        movzx r10d, byte [rdx + r11]
        cmp eax, 'A'
        jb .ca_ok
        cmp eax, 'Z'
        ja .ca_ok
        add eax, 32
    .ca_ok:
        cmp r10d, 'A'
        jb .cb_ok
        cmp r10d, 'Z'
        ja .cb_ok
        add r10d, 32
    .cb_ok:
        cmp eax, r10d
        jne .next_line
        add r9, 1
        add r11, 1
        jmp .cmp_lp
    .next_line:
        add r8, 2                   // past line CRLF
        jmp .hdr_loop
    .matched:
        // Reject if immediately following line is an obs-fold continuation (SP/HTAB)
        lea r10, [r8 + 2]
        cmp r10, rsi
        ja .no_fold                 // next line start >= hdr_end
        movzx eax, byte [rdi + r10]
        cmp eax, 32
        je .miss
        cmp eax, 9
        je .miss
    .no_fold:
        // r9 == colon_pos, r8 == eol
        add r9, 1                   // val_start = colon_pos + 1
    .trim_l:
        cmp r9, r8
        jae .trim_r
        movzx eax, byte [rdi + r9]
        cmp eax, 32
        je .trim_l_adv
        cmp eax, 9
        jne .trim_r
    .trim_l_adv:
        add r9, 1
        jmp .trim_l
    .trim_r:
        cmp r8, r9
        jbe .ret_hit
        lea r10, [r8 - 1]
        movzx eax, byte [rdi + r10]
        cmp eax, 32
        je .trim_r_dec
        cmp eax, 9
        jne .ret_hit
    .trim_r_dec:
        mov r8, r10
        jmp .trim_r
    .ret_hit:
        lea rax, [rdi + r9]
        mov rdx, r8
        sub rdx, r9
        ret
    .miss:
        xor eax, eax
        xor edx, edx
        ret

    // http_build_ws_upgrade_response(rdi=accept_key28, rsi=dst, rdx=cap) -> rax = 129 or -1
    // Emits RFC 6455 §4.2.2 101 Switching Protocols response; validates pointers, cap >= 129,
    // and rejects CR/LF/NUL in accept_key[0..28) before writing to dst.
    align 16
    http_build_ws_upgrade_response:
        test rdi, rdi
        jz .fail
        test rsi, rsi
        jz .fail
        cmp rdx, HTTP_WS_UPGRADE_LEN
        jb .fail
        xor ecx, ecx
    .chk:
        movzx eax, byte [rdi + rcx]
        test eax, eax
        jz .fail
        cmp eax, 13
        je .fail
        cmp eax, 10
        je .fail
        add rcx, 1
        cmp rcx, 28
        jb .chk
        lea r8, [rel _s_ws_up_pre]
        xor ecx, ecx
    .cp1:
        movzx eax, byte [r8 + rcx]
        mov byte [rsi + rcx], al
        add rcx, 1
        cmp rcx, 97
        jb .cp1
        xor ecx, ecx
    .cp2:
        movzx eax, byte [rdi + rcx]
        mov byte [rsi + rcx + 97], al
        add rcx, 1
        cmp rcx, 28
        jb .cp2
        mov dword [rsi + 125], 0x0a0d0a0d
        mov eax, HTTP_WS_UPGRADE_LEN
        ret
    .fail:
        mov rax, -1
        ret

elseif_arch aarch64
    align 4
    // _http_ieq_a(x0=a, x1=b, x2=len) -> x0=1 if case-insensitive equal else 0
    _http_ieq_a:
        mov x3, 0
    .lp:
        cmp x3, x2
        b.hs .yes
        ldrb w4, [x0, x3]
        ldrb w5, [x1, x3]
        cmp w4, 'A'
        b.lo .a_ok
        cmp w4, 'Z'
        b.hi .a_ok
        orr w4, w4, 0x20
    .a_ok:
        cmp w5, 'A'
        b.lo .b_ok
        cmp w5, 'Z'
        b.hi .b_ok
        orr w5, w5, 0x20
    .b_ok:
        cmp w4, w5
        b.ne .no
        add x3, x3, 1
        b .lp
    .yes:
        mov x0, 1
        ret
    .no:
        mov x0, 0
        ret

    // _http_app_a(x0=dst, x1=pos, x2=cap, x3=src, x4=n) -> x0=new_pos or -1
    _http_app_a:
        add x5, x1, x4
        cmp x5, x2
        b.hi .ovf
        mov x6, 0
    .lp:
        cmp x6, x4
        b.hs .ok
        ldrb w7, [x3, x6]
        strb w7, [x0, x1]
        add x1, x1, 1
        add x6, x6, 1
        b .lp
    .ok:
        mov x0, x1
        ret
    .ovf:
        mov x0, -1
        ret

    // _http_app_cstr_a(x0=dst, x1=pos, x2=cap, x3=cstr) -> x0=new_pos or -1
    _http_app_cstr_a:
        mov x4, 0
    .ln:
        ldrb w5, [x3, x4]
        cbz w5, _http_app_a
        add x4, x4, 1
        b .ln

    // _http_app_u64_a(x0=dst, x1=pos, x2=cap, x3=val) -> x0=new_pos or -1
    _http_app_u64_a:
        frame save x30, locals(tmp: u8[24]), align 16
            add x8, sp, frame.tmp + 24
            mov x9, 10
            cbnz x3, .dl
            sub x8, x8, 1
            mov w10, '0'
            strb w10, [x8]
            b .cp
        .dl:
            udiv x10, x3, x9
            msub x11, x10, x9, x3
            add w11, w11, '0'
            sub x8, x8, 1
            strb w11, [x8]
            mov x3, x10
            cbnz x3, .dl
        .cp:
            add x4, sp, frame.tmp + 24
            sub x4, x4, x8
            mov x3, x8
            bl _http_app_a
        end
        ret

    // http_parse_ipv4(x0=str, x1=len) -> x0=net-order u32 or -1
    http_parse_ipv4:
        mov x2, 0                   // pos
        mov x3, 0                   // oct_idx
        mov w4, 0                   // res
        mov w9, 10
    .oct:
        cmp x2, x1
        b.hs .bad
        mov w5, 0                   // val
        mov w6, 0                   // digits
    .dig:
        cmp x2, x1
        b.hs .eoct
        ldrb w7, [x0, x2]
        cmp w7, '.'
        b.eq .eoct
        sub w7, w7, '0'
        cmp w7, 9
        b.hi .bad
        madd w5, w5, w9, w7
        cmp w5, 255
        b.hi .bad
        add w6, w6, 1
        cmp w6, 3
        b.hi .bad
        add x2, x2, 1
        b .dig
    .eoct:
        cbz w6, .bad
        lsl w8, w3, 3
        lsl w5, w5, w8
        orr w4, w4, w5
        add x3, x3, 1
        cmp x3, 4
        b.eq .chk
        cmp x2, x1
        b.hs .bad
        ldrb w7, [x0, x2]
        cmp w7, '.'
        b.ne .bad
        add x2, x2, 1
        b .oct
    .chk:
        cmp x2, x1
        b.ne .bad
        mov w0, w4
        ret
    .bad:
        mov x0, -1
        ret

    // http_parse_request(x0=buf, x1=len, x2=HttpRequest*) -> x0
    http_parse_request:
        frame save x19, x20, x21, x22, x23, x24, x25, x26, x30, align 16
            mov x19, x0             // buf
            mov x20, x1             // len
            mov x21, x2             // req*

            mov x3, 0
        .zlp:
            str xzr, [x21, x3]
            add x3, x3, 8
            cmp x3, 72
            b.lo .zlp
            mov w4, 1
            str w4, [x21, HttpRequest.keep_alive]

            cmp x20, 4
            b.lo .incomp
            mov x3, 0
            sub x4, x20, 3
            movi w5, 0x0a0d0a0d
        .fend:
            cmp x3, x4
            b.hs .incomp
            ldr w6, [x19, x3]
            cmp w6, w5
            b.eq .fok
            add x3, x3, 1
            b .fend
        .fok:
            add x22, x3, 4          // hdr_end
            str w22, [x21, HttpRequest.hdr_end]

            mov x23, 0              // cursor
            str w23, [x21, HttpRequest.method_off]
        .mlp:
            cmp x23, x22
            b.hs .bad
            ldrb w4, [x19, x23]
            cmp w4, ' '
            b.eq .mend
            cmp w4, 13
            b.eq .bad
            cmp w4, 10
            b.eq .bad
            add x23, x23, 1
            b .mlp
        .mend:
            cbz x23, .bad
            str w23, [x21, HttpRequest.method_len]
            cmp x23, 3
            b.ne .m4
            ldrb w4, [x19]
            ldrh w5, [x19, 1]
            cmp w4, 'G'
            b.ne .mput
            movi w6, 0x5445
            cmp w5, w6
            b.ne .mdone
            mov w7, HTTP_METHOD_GET
            str w7, [x21, HttpRequest.method_id]
            b .mdone
        .mput:
            cmp w4, 'P'
            b.ne .mdone
            movi w6, 0x5455
            cmp w5, w6
            b.ne .mdone
            mov w7, HTTP_METHOD_PUT
            str w7, [x21, HttpRequest.method_id]
            b .mdone
        .m4:
            cmp x23, 4
            b.ne .m6
            ldr w4, [x19]
            movi w5, 0x54534f50
            cmp w4, w5
            b.ne .mhead
            mov w7, HTTP_METHOD_POST
            str w7, [x21, HttpRequest.method_id]
            b .mdone
        .mhead:
            movi w5, 0x44414548
            cmp w4, w5
            b.ne .mdone
            mov w7, HTTP_METHOD_HEAD
            str w7, [x21, HttpRequest.method_id]
            b .mdone
        .m6:
            cmp x23, 6
            b.ne .mdone
            ldr w4, [x19]
            movi w5, 0x454c4544
            cmp w4, w5
            b.ne .mdone
            ldrh w4, [x19, 4]
            movi w5, 0x4554
            cmp w4, w5
            b.ne .mdone
            mov w7, HTTP_METHOD_DELETE
            str w7, [x21, HttpRequest.method_id]
        .mdone:
            add x23, x23, 1
            str w23, [x21, HttpRequest.path_off]
            mov x24, x23            // path_start
            mov w25, 0              // found_q
        .plp:
            cmp x23, x22
            b.hs .bad
            ldrb w4, [x19, x23]
            cmp w4, ' '
            b.eq .pend
            cmp w4, 13
            b.eq .bad
            cmp w4, 10
            b.eq .bad
            cmp w4, '?'
            b.ne .pnx
            cbnz w25, .pnx
            mov w25, 1
            sub x5, x23, x24
            str w5, [x21, HttpRequest.path_len]
            add x5, x23, 1
            str w5, [x21, HttpRequest.query_off]
        .pnx:
            add x23, x23, 1
            b .plp
        .pend:
            cbnz w25, .phasq
            sub x5, x23, x24
            cbz x5, .bad
            str w5, [x21, HttpRequest.path_len]
            b .vchk
        .phasq:
            ldr w5, [x21, HttpRequest.query_off]
            sub x6, x23, x5
            str w6, [x21, HttpRequest.query_len]
        .vchk:
            add x23, x23, 1
            add x4, x23, 10
            cmp x4, x22
            b.hi .bad
            add x5, x19, x23
            ldr w6, [x5]
            movi w7, 0x50545448
            cmp w6, w7
            b.ne .bad
            ldrh w6, [x5, 4]
            movi w7, 0x312f
            cmp w6, w7
            b.ne .bad
            ldrb w6, [x5, 6]
            cmp w6, '.'
            b.ne .bad
            ldrb w6, [x5, 7]
            cmp w6, '0'
            b.ne .v11
            str wzr, [x21, HttpRequest.keep_alive]
            b .vcrlf
        .v11:
            cmp w6, '1'
            b.ne .bad
        .vcrlf:
            ldrh w6, [x5, 8]
            movi w7, 0x0a0d
            cmp w6, w7
            b.ne .bad
            add x23, x23, 10

            sub x26, x22, 2
        .hlp:
            cmp x23, x26
            b.hs .hdone
            mov x24, x23            // name_start
            mov x25, -1             // colon
            movi w7, 0x0a0d
        .hsc:
            cmp x23, x22
            b.hs .bad
            ldrh w4, [x19, x23]
            cmp w4, w7
            b.eq .heol
            cmn x25, 1
            b.ne .hnx
            ldrb w4, [x19, x23]
            cmp w4, ':'
            b.ne .hnx
            mov x25, x23
        .hnx:
            add x23, x23, 1
            b .hsc
        .heol:
            cmn x25, 1
            b.eq .bad
            ldr w4, [x21, HttpRequest.header_count]
            add w4, w4, 1
            str w4, [x21, HttpRequest.header_count]
            sub x10, x25, x24       // name_len
            add x11, x25, 1         // val_start
        .tl:
            cmp x11, x23
            b.hs .tlok
            ldrb w4, [x19, x11]
            cmp w4, ' '
            b.eq .tla
            cmp w4, 9
            b.ne .tlok
        .tla:
            add x11, x11, 1
            b .tl
        .tlok:
            // Preserve x10/x11 across _http_ieq_a (clobbers x0..x5)
            cmp x10, 4
            b.ne .c_cl
            add x0, x19, x24
            adr x1, _s_host
            mov x2, 4
            bl _http_ieq_a
            cbz x0, .nh
            str w11, [x21, HttpRequest.host_off]
            sub x4, x23, x11
            str w4, [x21, HttpRequest.host_len]
            b .nh
        .c_cl:
            cmp x10, 14
            b.ne .c_ct
            add x0, x19, x24
            adr x1, _s_clen
            mov x2, 14
            bl _http_ieq_a
            cbz x0, .nh
            mov x4, 0
            mov x5, x11
            cmp x5, x23
            b.hs .bad
            mov x6, 10
            movi x7, 0x10000000
        .cll:
            cmp x5, x23
            b.hs .clok
            ldrb w8, [x19, x5]
            sub w8, w8, '0'
            cmp w8, 9
            b.hi .bad
            madd x4, x4, x6, x8
            cmp x4, x7
            b.hi .bad
            add x5, x5, 1
            b .cll
        .clok:
            str x4, [x21, HttpRequest.content_length]
            b .nh
        .c_ct:
            cmp x10, 12
            b.ne .c_cn
            add x0, x19, x24
            adr x1, _s_ctype
            mov x2, 12
            bl _http_ieq_a
            cbz x0, .nh
            str w11, [x21, HttpRequest.ctype_off]
            sub x4, x23, x11
            str w4, [x21, HttpRequest.ctype_len]
            b .nh
        .c_cn:
            cmp x10, 10
            b.ne .nh
            add x0, x19, x24
            adr x1, _s_conn
            mov x2, 10
            bl _http_ieq_a
            cbz x0, .nh
            sub x4, x23, x11
            cmp x4, 5
            b.ne .nh
            add x0, x19, x11
            adr x1, _s_close
            mov x2, 5
            bl _http_ieq_a
            cbz x0, .nh
            str wzr, [x21, HttpRequest.keep_alive]
        .nh:
            add x23, x23, 2
            b .hlp
        .hdone:
            str w22, [x21, HttpRequest.body_off]
            ldr x4, [x21, HttpRequest.content_length]
            sub x5, x20, x22
            cmp x5, x4
            b.lo .incomp
            str w4, [x21, HttpRequest.body_len]
            mov x0, HTTP_OK
            b .ret
        .incomp:
            mov x0, HTTP_INCOMPLETE
            b .ret
        .bad:
            mov x0, HTTP_ERR
        .ret:
        end
        ret

    // http_parse_response(x0=buf, x1=len, x2=HttpResponse*) -> x0
    http_parse_response:
        frame save x19, x20, x21, x22, x23, x24, x25, x26, x30, align 16
            mov x19, x0
            mov x20, x1
            mov x21, x2

            stp xzr, xzr, [x21]
            stp xzr, xzr, [x21, 16]

            cmp x20, 4
            b.lo .incomp
            mov x3, 0
            sub x4, x20, 3
            movi w5, 0x0a0d0a0d
        .fe:
            cmp x3, x4
            b.hs .incomp
            ldr w6, [x19, x3]
            cmp w6, w5
            b.eq .fok
            add x3, x3, 1
            b .fe
        .fok:
            add x22, x3, 4
            str w22, [x21, HttpResponse.hdr_end]
            cmp x22, 14
            b.lo .bad
            ldr w4, [x19]
            movi w5, 0x50545448
            cmp w4, w5
            b.ne .bad
            ldrh w4, [x19, 4]
            movi w5, 0x312f
            cmp w4, w5
            b.ne .bad
            ldrb w4, [x19, 6]
            cmp w4, '.'
            b.ne .bad
            ldrb w4, [x19, 8]
            cmp w4, ' '
            b.ne .bad
            ldrb w4, [x19, 9]
            sub w4, w4, '0'
            cmp w4, 9
            b.hi .bad
            mov w5, 100
            mul w4, w4, w5
            ldrb w6, [x19, 10]
            sub w6, w6, '0'
            cmp w6, 9
            b.hi .bad
            mov w5, 10
            madd w4, w6, w5, w4
            ldrb w6, [x19, 11]
            sub w6, w6, '0'
            cmp w6, 9
            b.hi .bad
            add w4, w4, w6
            str w4, [x21, HttpResponse.status_code]

            mov x23, 12
            movi w7, 0x0a0d
        .sk:
            cmp x23, x22
            b.hs .bad
            ldrh w4, [x19, x23]
            cmp w4, w7
            b.eq .skok
            add x23, x23, 1
            b .sk
        .skok:
            add x23, x23, 2
            sub x26, x22, 2
        .hlp:
            cmp x23, x26
            b.hs .hdone
            mov x24, x23
            mov x25, -1
            movi w7, 0x0a0d
        .hsc:
            cmp x23, x22
            b.hs .bad
            ldrh w4, [x19, x23]
            cmp w4, w7
            b.eq .heol
            cmn x25, 1
            b.ne .hnx
            ldrb w4, [x19, x23]
            cmp w4, ':'
            b.ne .hnx
            mov x25, x23
        .hnx:
            add x23, x23, 1
            b .hsc
        .heol:
            cmn x25, 1
            b.eq .bad
            sub x10, x25, x24
            add x11, x25, 1
        .tl:
            cmp x11, x23
            b.hs .tlok
            ldrb w4, [x19, x11]
            cmp w4, ' '
            b.ne .tlok
            add x11, x11, 1
            b .tl
        .tlok:
            cmp x10, 14
            b.ne .cte
            add x0, x19, x24
            adr x1, _s_clen
            mov x2, 14
            bl _http_ieq_a
            cbz x0, .nh
            mov x4, 0
            mov x5, x11
            cmp x5, x23
            b.hs .bad
            mov x6, 10
        .cll:
            cmp x5, x23
            b.hs .cls
            ldrb w8, [x19, x5]
            sub w8, w8, '0'
            cmp w8, 9
            b.hi .bad
            madd x4, x4, x6, x8
            add x5, x5, 1
            b .cll
        .cls:
            str x4, [x21, HttpResponse.content_length]
            mov w4, 1
            str w4, [x21, HttpResponse.has_clen]
            b .nh
        .cte:
            cmp x10, 17
            b.ne .nh
            add x0, x19, x24
            adr x1, _s_te
            mov x2, 17
            bl _http_ieq_a
            cbz x0, .nh
            mov w4, 1
            str w4, [x21, HttpResponse.is_chunked]
        .nh:
            add x23, x23, 2
            b .hlp
        .hdone:
            str w22, [x21, HttpResponse.body_off]
            sub x5, x20, x22
            ldr w4, [x21, HttpResponse.has_clen]
            cbz w4, .nocl
            ldr x6, [x21, HttpResponse.content_length]
            cmp x5, x6
            b.lo .incomp
            str w6, [x21, HttpResponse.body_len]
            mov x0, HTTP_OK
            b .ret
        .nocl:
            str w5, [x21, HttpResponse.body_len]
            mov x0, HTTP_OK
            b .ret
        .incomp:
            mov x0, HTTP_INCOMPLETE
            b .ret
        .bad:
            mov x0, HTTP_ERR
        .ret:
        end
        ret

    // http_build_response(x0=out, x1=cap, x2=status, x3=ctype, x4=body, x5=blen) -> x0
    http_build_response:
        frame save x19, x20, x21, x22, x23, x24, x25, x30, align 16
            mov x19, x0
            mov x20, x1
            mov x21, x2
            mov x22, x3
            mov x23, x4
            mov x24, x5

            mov x0, x19
            mov x1, 0
            mov x2, x20
            adr x3, _s_h11
            bl _http_app_cstr_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            mov x0, x19
            mov x1, x25
            mov x2, x20
            mov x3, x21
            bl _http_app_u64_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            adr x3, _s_r_ok
            cmp w21, 200
            b.eq .gr
            adr x3, _s_r_bad
            cmp w21, 400
            b.eq .gr
            adr x3, _s_r_nf
            cmp w21, 404
            b.eq .gr
            adr x3, _s_r_err
        .gr:
            mov x0, x19
            mov x1, x25
            mov x2, x20
            bl _http_app_cstr_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            mov x0, x19
            mov x1, x25
            mov x2, x20
            adr x3, _s_h_ct
            bl _http_app_cstr_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            mov x0, x19
            mov x1, x25
            mov x2, x20
            mov x3, x22
            bl _http_app_cstr_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            mov x0, x19
            mov x1, x25
            mov x2, x20
            adr x3, _s_h_cl
            bl _http_app_cstr_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            mov x0, x19
            mov x1, x25
            mov x2, x20
            mov x3, x24
            bl _http_app_u64_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            mov x0, x19
            mov x1, x25
            mov x2, x20
            adr x3, _s_h_tail
            bl _http_app_cstr_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            cbz x24, .ok
            mov x0, x19
            mov x1, x25
            mov x2, x20
            mov x3, x23
            mov x4, x24
            bl _http_app_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0
        .ok:
            mov x0, x25
            b .done
        .fail:
            mov x0, -1
        .done:
        end
        ret

    // http_build_request(x0=out, x1=cap, x2=method, x3=host, x4=path, x5=body_cstr_or_null) -> x0
    http_build_request:
        frame save x19, x20, x21, x22, x23, x24, x25, x30, align 16
            mov x19, x0
            mov x20, x1
            mov x21, x3
            mov x22, x4
            mov x23, x5

            mov x24, 0
            cbz x23, .bl_ok
        .bl_l:
            ldrb w6, [x23, x24]
            cbz w6, .bl_ok
            add x24, x24, 1
            b .bl_l
        .bl_ok:
            mov x0, x19
            mov x1, 0
            mov x3, x2
            mov x2, x20
            bl _http_app_cstr_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            mov x0, x19
            mov x1, x25
            mov x2, x20
            adr x3, _s_sp
            bl _http_app_cstr_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            mov x0, x19
            mov x1, x25
            mov x2, x20
            mov x3, x22
            bl _http_app_cstr_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            mov x0, x19
            mov x1, x25
            mov x2, x20
            adr x3, _s_rq_mid
            bl _http_app_cstr_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            mov x0, x19
            mov x1, x25
            mov x2, x20
            mov x3, x21
            bl _http_app_cstr_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            cbz x24, .nb
            mov x0, x19
            mov x1, x25
            mov x2, x20
            adr x3, _s_rq_post
            bl _http_app_cstr_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            mov x0, x19
            mov x1, x25
            mov x2, x20
            mov x3, x24
            bl _http_app_u64_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            mov x0, x19
            mov x1, x25
            mov x2, x20
            adr x3, _s_rq_end
            bl _http_app_cstr_a
            cmp x0, 0
            b.lt .fail
            mov x25, x0

            mov x0, x19
            mov x1, x25
            mov x2, x20
            mov x3, x23
            mov x4, x24
            bl _http_app_a
            b .done
        .nb:
            mov x0, x19
            mov x1, x25
            mov x2, x20
            adr x3, _s_rq_end
            bl _http_app_cstr_a
            b .done
        .fail:
            mov x0, -1
        .done:
        end
        ret

    // http_find_header(x0=buf, x1=hdr_end, x2=name, x3=name_len) -> (x0=val_ptr, x1=val_len) or (0, 0)
    align 4
    http_find_header:
        cbz x0, .miss
        cbz x2, .miss
        cbz x3, .miss
        cmp x1, 2
        b.lo .miss
        sub x1, x1, 1               // x1 = limit = hdr_end - 1
        mov x4, 0                   // x4 = pos
    .skip_start:
        cmp x4, x1
        b.hs .miss
        ldrb w8, [x0, x4]
        cmp w8, 13
        b.eq .start_cr
        cmp w8, 10
        b.eq .miss
        add x4, x4, 1
        b .skip_start
    .start_cr:
        add x5, x4, 1
        ldrb w8, [x0, x5]
        cmp w8, 10
        b.ne .miss
        add x4, x4, 2               // past start-line CRLF
    .hdr_loop:
        cmp x4, x1
        b.hs .miss
        ldrb w8, [x0, x4]
        cmp w8, 13
        b.eq .miss                  // blank line "\r\n" or bare CR at line start
        cmp w8, 10
        b.eq .miss
        cmp w8, 32
        b.eq .miss                  // reject obs-fold continuation line
        cmp w8, 9
        b.eq .miss
        mov x5, x4                  // x5 = line_start
        mov x6, -1                  // x6 = colon_pos
    .scan_line:
        cmp x4, x1
        b.hs .miss
        ldrb w8, [x0, x4]
        cmp w8, 13
        b.eq .line_cr
        cmp w8, 10
        b.eq .miss
        cmp w8, ':'
        b.ne .scan_next
        cmn x6, 1
        b.ne .scan_next
        mov x6, x4
    .scan_next:
        add x4, x4, 1
        b .scan_line
    .line_cr:
        add x7, x4, 1
        ldrb w8, [x0, x7]
        cmp w8, 10
        b.ne .miss
        cmn x6, 1
        b.eq .miss                  // malformed header line without ':'
        sub x7, x6, x5              // name len on this line
        cmp x7, x3
        b.ne .next_line
        mov x7, 0                   // k = 0
    .cmp_lp:
        cmp x7, x3
        b.hs .matched
        add x10, x5, x7
        ldrb w8, [x0, x10]
        ldrb w9, [x2, x7]
        sub w11, w8, 65
        cmp w11, 25
        b.hi .ca_ok
        add w8, w8, 32
    .ca_ok:
        sub w11, w9, 65
        cmp w11, 25
        b.hi .cb_ok
        add w9, w9, 32
    .cb_ok:
        cmp w8, w9
        b.ne .next_line
        add x7, x7, 1
        b .cmp_lp
    .next_line:
        add x4, x4, 2
        b .hdr_loop
    .matched:
        // Reject if immediately following line is an obs-fold continuation (SP/HTAB)
        add x7, x4, 2
        cmp x7, x1
        b.hi .no_fold
        ldrb w8, [x0, x7]
        cmp w8, 32
        b.eq .miss
        cmp w8, 9
        b.eq .miss
    .no_fold:
        add x5, x6, 1               // val_start = colon_pos + 1; x4 = val_end (eol)
    .trim_l:
        cmp x5, x4
        b.hs .trim_r
        ldrb w8, [x0, x5]
        cmp w8, 32
        b.eq .trim_l_adv
        cmp w8, 9
        b.ne .trim_r
    .trim_l_adv:
        add x5, x5, 1
        b .trim_l
    .trim_r:
        cmp x4, x5
        b.ls .ret_hit
        sub x7, x4, 1
        ldrb w8, [x0, x7]
        cmp w8, 32
        b.eq .trim_r_dec
        cmp w8, 9
        b.ne .ret_hit
    .trim_r_dec:
        mov x4, x7
        b .trim_r
    .ret_hit:
        add x0, x0, x5
        sub x1, x4, x5
        ret
    .miss:
        mov x0, 0
        mov x1, 0
        ret

    // http_build_ws_upgrade_response(x0=accept_key28, x1=dst, x2=cap) -> x0 = 129 or -1
    align 4
    http_build_ws_upgrade_response:
        cbz x0, .fail
        cbz x1, .fail
        cmp x2, HTTP_WS_UPGRADE_LEN
        b.lo .fail
        mov x3, 0
    .chk:
        ldrb w4, [x0, x3]
        cbz w4, .fail
        cmp w4, 13
        b.eq .fail
        cmp w4, 10
        b.eq .fail
        add x3, x3, 1
        cmp x3, 28
        b.lo .chk
        adr x5, _s_ws_up_pre
        mov x3, 0
    .cp1:
        ldrb w4, [x5, x3]
        strb w4, [x1, x3]
        add x3, x3, 1
        cmp x3, 97
        b.lo .cp1
        add x6, x1, 97
        mov x3, 0
    .cp2:
        ldrb w4, [x0, x3]
        strb w4, [x6, x3]
        add x3, x3, 1
        cmp x3, 28
        b.lo .cp2
        mov w4, 13
        strb w4, [x1, 125]
        strb w4, [x1, 127]
        mov w4, 10
        strb w4, [x1, 126]
        strb w4, [x1, 128]
        mov x0, HTTP_WS_UPGRADE_LEN
        ret
    .fail:
        mov x0, -1
        ret
else
    assert 0
end

// Shared read-only protocol string constants
align 4
_s_host:    byte "host"
_s_clen:    byte "content-length"
_s_ctype:   byte "content-type"
_s_conn:    byte "connection"
_s_close:   byte "close"
_s_te:      byte "transfer-encoding"
_s_h11:     byte "HTTP/1.1 ", 0
_s_r_ok:    byte " OK", 13, 10, 0
_s_r_bad:   byte " Bad Request", 13, 10, 0
_s_r_nf:    byte " Not Found", 13, 10, 0
_s_r_err:   byte " Internal Server Error", 13, 10, 0
_s_h_ct:    byte "Content-Type: ", 0
_s_h_cl:    byte 13, 10, "Content-Length: ", 0
_s_h_tail:  byte 13, 10, "Server: kyogre/1.0", 13, 10, "Connection: keep-alive", 13, 10, 13, 10, 0
_s_sp:      byte " ", 0
_s_rq_mid:  byte " HTTP/1.1", 13, 10, "Host: ", 0
_s_rq_post: byte 13, 10, "Content-Type: application/json", 13, 10, "Content-Length: ", 0
_s_rq_end:  byte 13, 10, "User-Agent: kcurl/1.0", 13, 10, "Connection: close", 13, 10, 13, 10, 0
_s_ws_up_pre:
    byte "HTTP/1.1 101 Switching Protocols", 13, 10
    byte "Upgrade: websocket", 13, 10
    byte "Connection: Upgrade", 13, 10
    byte "Sec-WebSocket-Accept: "
assert $ - _s_ws_up_pre == 97
end
