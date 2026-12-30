#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d /tmp/opencode/test_std_net_web.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee & Layer 1 Freestanding Check ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/net/url.hydro" as url
import "std/net/http.hydro" as http
import "std/net/http_chunked.hydro" as chunked
import "std/net/ws.hydro" as ws
EOF

for abi in aapcs64 sysv_x64; do
    ./sapphire build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
    sz=$(wc -c < "$TMP/imp_${abi}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
        exit 1
    fi
done

# Layer 1 freestanding check: no OS imports, no svc/syscall/sys_trap instructions
if grep -rnE 'import[[:space:]]+"std/(os|abi/linux)' std/net/url.hydro std/net/http.hydro std/net/http_chunked.hydro std/net/ws.hydro; then
    echo "FAIL: Layer 1 module imports OS/Linux module"
    exit 1
fi
if grep -rnE '(^|[[:space:]])(svc|syscall|sys_trap)([[:space:]]|$)' std/net/url.hydro std/net/http.hydro std/net/http_chunked.hydro std/net/ws.hydro; then
    echo "FAIL: Layer 1 module contains svc/syscall/sys_trap"
    exit 1
fi
echo "PASS: Import-only emits 0 bytes on both aapcs64 and sysv_x64, and all 4 modules are 100% Layer 1 freestanding."

echo "=== 2. Dual-Arch Contract Verification (./sapphire check --target sysv_x64,aapcs64 --contracts) ==="
cat > "$TMP/check_all.asm" <<'EOF'
import "std/net/url.hydro" as url
import "std/net/http.hydro" as http
import "std/net/http_chunked.hydro" as chunked
import "std/net/ws.hydro" as ws
import "std/enc/codec.hydro" as codec

org 0x400000

emit codec.rodata
emit ws.rodata
emit codec.text
emit url.text
emit http.text
emit chunked.text
emit ws.text
EOF

check_out=$(./sapphire check --target sysv_x64,aapcs64 --contracts "$TMP/check_all.asm")
echo "$check_out"
proven_x64=$(printf '%s\n' "$check_out" | awk '/^# target: sysv_x64/{f=1;next} /^# target:/{f=0} f && /^\[PROVEN/ && $3 ~ /^(url|http|chunked|ws|codec)\./' | wc -l)
proven_a64=$(printf '%s\n' "$check_out" | awk '/^# target: aapcs64/{f=1;next} /^# target:/{f=0} f && /^\[PROVEN/ && $3 ~ /^(url|http|chunked|ws|codec)\./' | wc -l)
if [ "$proven_x64" -ne 36 ] || [ "$proven_a64" -ne 36 ]; then
    echo "FAIL: expected 36 PROVEN contracts on both targets (got sysv_x64=$proven_x64, aapcs64=$proven_a64)"
    exit 1
fi
if printf '%s\n' "$check_out" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    echo "FAIL: found VIOLATED or UNPROVEN contracts"
    exit 1
fi
if [ "$(printf '%s\n' "$check_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 2 ]; then
    echo "FAIL: expected '0 violated, 0 unproven, 0 findings' on BOTH targets"
    exit 1
fi
echo "PASS: 36/36 contracts PROVEN with 0 violations, 0 unproven, 0 findings on BOTH targets!"

echo "=== 2b. Pin-Safety Check (pin rt @ sysv_x64:r15, aapcs64:x28) ==="
cat > "$TMP/check_http_pin.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/net/http.hydro" as http

org 0x400000
emit http.text
EOF
pin_out=$(./sapphire check --target sysv_x64,aapcs64 --contracts "$TMP/check_http_pin.asm")
if [ "$(printf '%s\n' "$pin_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 2 ]; then
    echo "$pin_out"
    echo "FAIL: std/net/http.hydro failed pin-safety check under r15/x28"
    exit 1
fi
if grep -rn 'abi\.s5' std/net/http.hydro std/net/ws.hydro; then
    echo "FAIL: abi.s5 found in std/net/http.hydro or std/net/ws.hydro"
    exit 1
fi
echo "PASS: std/net/http.hydro passed pin-safety check (0 errors, 0 findings) and neither http.asm nor ws.asm references abi.s5!"

echo "=== 3. Freestanding W^X ELF64 Dual-Arch Runtime Test Suite ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/enc/codec.hydro" as codec
import "std/net/url.hydro" as url
import "std/net/http.hydro" as http
import "std/net/http_chunked.hydro" as chunked
import "std/net/ws.hydro" as ws


org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit codec.rodata
emit ws.rodata

// ---- Read-Only Test Vectors ----
align 8
s_url1:         byte "https://example.com/a/b?k=v#top"
s_url1_len = 31
assert $ - s_url1 == s_url1_len

s_url2:         byte "http://[::1]:8080/api"
s_url2_len = 21
assert $ - s_url2 == s_url2_len

s_url3:         byte "ws://localhost/chat"
s_url3_len = 19
assert $ - s_url3 == s_url3_len

s_bad_port:     byte "http://example.com:99999/x"
s_bad_port_len = 26
assert $ - s_bad_port == s_bad_port_len

s_bad_host:     byte "http:///missing-host"
s_bad_host_len = 20
assert $ - s_bad_host == s_bad_host_len

s_bad_ctrl:     byte "http://bad host/x"
s_bad_ctrl_len = 17
assert $ - s_bad_ctrl == s_bad_ctrl_len

s_bad_v6:       byte "http://[::1/x"
s_bad_v6_len = 13
assert $ - s_bad_v6 == s_bad_v6_len

s_pct_raw:      byte "Hello World! ~a-z_0.9/%"
s_pct_raw_len = 23
assert $ - s_pct_raw == s_pct_raw_len

s_pct_enc:      byte "Hello%20World%21%20~a-z_0.9%2F%25"
s_pct_enc_len = 33
assert $ - s_pct_enc == s_pct_enc_len

s_pct_bad:      byte "abc%ZZdef"
s_pct_bad_len = 9
assert $ - s_pct_bad == s_pct_bad_len

s_pct_trunc:    byte "abc%2"
s_pct_trunc_len = 5
assert $ - s_pct_trunc == s_pct_trunc_len

s_chk_in:       byte "5;ext=1", 13, 10, "Hello", 13, 10, "7;foo=bar", 13, 10, ", World", 13, 10, "0", 13, 10, "X-Check: ok", 13, 10, "X-End: 1", 13, 10, 13, 10
s_chk_in_len = 64
assert $ - s_chk_in == s_chk_in_len

s_chk_exp:      byte "Hello, World"
s_chk_exp_len = 12
assert $ - s_chk_exp == s_chk_exp_len

s_chk_badhex:   byte "ZZ", 13, 10
s_chk_badhex_len = 4
assert $ - s_chk_badhex == s_chk_badhex_len

s_chk_barelf:   byte "5", 10, "Hello", 13, 10
s_chk_barelf_len = 9
assert $ - s_chk_barelf == s_chk_barelf_len

s_chk_ovf:      byte "10000000000000000", 13, 10
s_chk_ovf_len = 19
assert $ - s_chk_ovf == s_chk_ovf_len

s_chk_rt:       byte "SapphireWeb"
s_chk_rt_len = 11
assert $ - s_chk_rt == s_chk_rt_len

s_ws_ckey:      byte "dGhlIHNhbXBsZSBub25jZQ=="
s_ws_ckey_len = 24
assert $ - s_ws_ckey == s_ws_ckey_len

s_ws_akey:      byte "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="
assert $ - s_ws_akey == 28

s_ws_msg:       byte "hello"
s_ws_msg_len = 5
assert $ - s_ws_msg == s_ws_msg_len

s_ws_bad_rsv:      byte 0xC1, 0x00
s_ws_bad_frag_ctl: byte 0x09, 0x00
s_ws_bad_big_ctl:  byte 0x89, 0x7E, 0x00, 0x7E
s_ws_bad_msb64:    byte 0x82, 0x7F, 0x80, 0, 0, 0, 0, 0, 0, 0

// ---- HTTP + WebSocket Upgrade Handshake Vectors ----
s_http_ws_req:
    byte "GET /chat HTTP/1.1", 13, 10
    byte "Host: example.com:8080", 13, 10
    byte "Upgrade: websocket", 13, 10
    byte "Connection: Upgrade", 13, 10
    byte "sec-websocket-key:  ", 9, "dGhlIHNhbXBsZSBub25jZQ==", 9, "  ", 13, 10
    byte "X-Empty:  ", 9, 13, 10
    byte "X-Dup: first", 13, 10
    byte "X-Dup: second", 13, 10
    byte 13, 10
    byte "X-Body: fake", 13, 10
s_http_ws_req_len = 193
assert $ - s_http_ws_req == s_http_ws_req_len

s_http_obs_fold:
    byte "GET / HTTP/1.1", 13, 10
    byte "X-Fold: a", 13, 10
    byte " continued", 13, 10
    byte 13, 10
s_http_obs_fold_len = 41
assert $ - s_http_obs_fold == s_http_obs_fold_len

s_http_bare_lf:
    byte "GET / HTTP/1.1", 13, 10
    byte "X-Bad: 1", 10
    byte "X-After: 2", 13, 10
    byte 13, 10
s_http_bare_lf_len = 39
assert $ - s_http_bare_lf == s_http_bare_lf_len

s_http_nocolon:
    byte "GET / HTTP/1.1", 13, 10
    byte "MalformedLine", 13, 10
    byte "X-After: 2", 13, 10
    byte 13, 10
s_http_nocolon_len = 45
assert $ - s_http_nocolon == s_http_nocolon_len

s_hdr_ws_key:   byte "Sec-WebSocket-Key"
s_hdr_ws_acc:   byte "sec-websocket-accept"
s_hdr_host:     byte "HOST"
s_hdr_host_val: byte "example.com:8080"
s_hdr_upg:      byte "upgrade"
s_hdr_upg_val:  byte "websocket"
s_hdr_conn:     byte "CONNECTION"
s_hdr_conn_val: byte "Upgrade"
s_hdr_empty:    byte "x-empty"
s_hdr_dup:      byte "x-dup"
s_hdr_dup_val:  byte "first"
s_hdr_body:     byte "X-Body"
s_hdr_miss:     byte "X-Missing"
s_hdr_fold:     byte "X-Fold"
s_hdr_after:    byte "X-After"
s_ws_akey_cr:   byte "s3pPLMBiTxaQ9k", 13, "GzzhZRbK+xOo="
s_ws_akey_lf:   byte "s3pPLMBiTxaQ9k", 10, "GzzhZRbK+xOo="
s_ws_akey_nul:  byte "s3pPLMBiTxaQ9k", 0,  "GzzhZRbK+xOo="

// ---- Loopback Host/Origin & WS Buffer Test Vectors ----
s_lh_lc:        byte "localhost"
s_lh_uc:        byte "LOCALHOST"
s_lh_p8080:     byte "localhost:8080"
s_lh_p9000:     byte "localhost:9000"
s_lh_p0:        byte "localhost:0"
s_lh_p65535:    byte "localhost:65535"
s_lh_p65536:    byte "localhost:65536"
s_lh_pslash:    byte "localhost:8080/a"
s_lh_pempty:    byte "localhost:"
s_lh_pplus:     byte "localhost:+80"
s_lh_space:     byte "localhost "
s_lh_evil:      byte "localhost.evil.com"
s_lh_dom:       byte "evil.com"
s_lh_user:      byte "user@localhost"
s_lh_v4:        byte "127.0.0.1"
s_lh_v4_3000:   byte "127.0.0.1:3000"
s_lh_v4_bad:    byte "127.0.0.2"
s_lh_v4_evil:   byte "127.0.0.1.evil.com"
s_lh_v6:        byte "[::1]"
s_lh_v6_8080:   byte "[::1]:8080"

s_lo_http:      byte "http://localhost:8080"
s_lo_https:     byte "https://127.0.0.1:443"
s_lo_v6_uc:     byte "HTTP://[::1]:3000"
s_lo_https_uc:  byte "HTTPS://LOCALHOST"
s_lo_slash:     byte "http://localhost:8080/"
s_lo_ftp:       byte "ftp://localhost:8080"
s_lo_evil:      byte "http://localhost.evil.com"
s_lo_user:      byte "http://user@localhost"
s_lo_p9000:     byte "http://localhost:9000"
s_lo_noport:    byte "http://localhost"
s_lo_empty:     byte "http://"

s_rx_init:      byte "0123456789"
s_rx_after:     byte "3456789"
s_tx_a:         byte "abcdefghij"
s_tx_b:         byte "0123456789"
s_tx_mid:       byte "ghij"
s_tx_merged:    byte "ghij0123456789"
s_tx_xy:        byte "XY"
s_tx_xyz:       byte "XYZ"

emit codec.text
emit url.text
emit http.text
emit chunked.text
emit ws.text

// Helper: fail(code) -> exit_group(code)
contract fail
    inputs    abi.arg0
    clobbers  abi.syscall_clobbers
    noreturn
end
fail:
    do
        let code @ abi.arg0
        if_arch aarch64
            sys_trap lsys.SYS_EXIT_GROUP
        elseif_arch x86
            sys_trap lsys.SYS_EXIT_GROUP
        end
    end

// Helper: memeq(a, b, len) -> 1 if equal, 0 otherwise
contract memeq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
memeq:
    do
        let pa @ abi.arg0, pb @ abi.arg1, len @ abi.arg2
        let idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1
        let out @ abi.ret0

        idx = 0
        while idx <u len do
            ba = mem8[pa + idx]
            bb = mem8[pb + idx]
            if ba ~= bb then
                out = 0
                ret
            end
            idx += 1
        end
        out = 1
        ret
    end

// ---- Test 1: URL parser + percent encode/decode ----
contract test_url
    inputs    none
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end
test_url:
    do
        let u @ abi.s0, buf1 @ abi.s1, buf2 @ abi.s2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            addr.near @u, url_out
            addr.near @buf1, work_buf1
            addr.near @buf2, work_buf2

            // 1a. https://example.com/a/b?k=v#top
            addr.near @a0, s_url1
            a1 = s_url1_len
            a2 = u
            invoke url.parse
            if r0 ~= 1 then
                r0 = 10
            else
                // Verify port=443, has_port=0, is_ipv6=0
                t0 = mem16[u + url.Url.port]
                if t0 ~= 443 then
                    r0 = 11
                else
                    t0 = mem8[u + url.Url.has_port]
                    t1 = mem8[u + url.Url.is_ipv6]
                    t0 |= t1
                    if t0 ~= 0 then
                        r0 = 12
                    else
                        // scheme="https" (off=0, len=5), host="example.com" (off=8, len=11)
                        // path="/a/b" (off=19, len=4), query="k=v" (off=24, len=3), frag="top" (off=28, len=3)
                        t0 = mem32[u + url.Url.scheme_len]
                        if t0 ~= 5 then
                            r0 = 13
                        else
                            t0 = mem32[u + url.Url.host_off]
                            t1 = mem32[u + url.Url.host_len]
                            if t0 ~= 8 then
                                r0 = 14
                            else
                                if t1 ~= 11 then
                                    r0 = 15
                                else
                                    t0 = mem32[u + url.Url.path_off]
                                    t1 = mem32[u + url.Url.path_len]
                                    if t0 ~= 19 then
                                        r0 = 16
                                    else
                                        if t1 ~= 4 then
                                            r0 = 17
                                        else
                                            t0 = mem32[u + url.Url.query_off]
                                            t1 = mem32[u + url.Url.query_len]
                                            if t0 ~= 24 then
                                                r0 = 18
                                            else
                                                if t1 ~= 3 then
                                                    r0 = 19
                                                else
                                                    t0 = mem32[u + url.Url.frag_off]
                                                    t1 = mem32[u + url.Url.frag_len]
                                                    if t0 ~= 28 then
                                                        r0 = 20
                                                    else
                                                        if t1 ~= 3 then
                                                            r0 = 21
                                                        else
                                                            r0 = 0
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            if r0 ~= 0 then
                // early fail via return value
            else
                // 1b. http://[::1]:8080/api
                addr.near @a0, s_url2
                a1 = s_url2_len
                a2 = u
                invoke url.parse
                if r0 ~= 1 then
                    r0 = 22
                else
                    t0 = mem16[u + url.Url.port]
                    t1 = 8080
                    if t0 ~= t1 then
                        r0 = 23
                    else
                        t0 = mem8[u + url.Url.has_port]
                        t1 = mem8[u + url.Url.is_ipv6]
                        if t0 ~= 1 then
                            r0 = 24
                        else
                            if t1 ~= 1 then
                                r0 = 25
                            else
                                // host interior "::1" at off=8, len=3
                                t0 = mem32[u + url.Url.host_off]
                                t1 = mem32[u + url.Url.host_len]
                                if t0 ~= 8 then
                                    r0 = 26
                                else
                                    if t1 ~= 3 then
                                        r0 = 27
                                    else
                                        r0 = 0
                                    end
                                end
                            end
                        end
                    end
                end
            end

            if r0 == 0 then
                // 1c. ws://localhost/chat -> default port 80
                addr.near @a0, s_url3
                a1 = s_url3_len
                a2 = u
                invoke url.parse
                if r0 ~= 1 then
                    r0 = 28
                else
                    t0 = mem16[u + url.Url.port]
                    t1 = mem8[u + url.Url.has_port]
                    if t0 ~= 80 then
                        r0 = 29
                    else
                        if t1 ~= 0 then
                            r0 = 30
                        else
                            r0 = 0
                        end
                    end
                end
            end

            // 1d. Reject invalid URLs (bad port, empty host, control char, unclosed IPv6)
            if r0 == 0 then
                addr.near @a0, s_bad_port
                a1 = s_bad_port_len
                a2 = u
                invoke url.parse
                if r0 ~= 0 then
                    r0 = 31
                else
                    addr.near @a0, s_bad_host
                    a1 = s_bad_host_len
                    a2 = u
                    invoke url.parse
                    if r0 ~= 0 then
                        r0 = 32
                    else
                        addr.near @a0, s_bad_ctrl
                        a1 = s_bad_ctrl_len
                        a2 = u
                        invoke url.parse
                        if r0 ~= 0 then
                            r0 = 33
                        else
                            addr.near @a0, s_bad_v6
                            a1 = s_bad_v6_len
                            a2 = u
                            invoke url.parse
                            if r0 ~= 0 then
                                r0 = 34
                            else
                                r0 = 0
                            end
                        end
                    end
                end
            end

            // 1e. Percent encode + decode round-trip & invalid %ZZ rejection
            if r0 == 0 then
                addr.near @a0, s_pct_raw
                a1 = s_pct_raw_len
                a2 = buf1
                a3 = 256
                invoke url.percent_encode
                if r1 ~= 1 then
                    r0 = 35
                else
                    if r0 ~= s_pct_enc_len then
                        r0 = 36
                    else
                        a0 = buf1
                        addr.near @a1, s_pct_enc
                        a2 = s_pct_enc_len
                        invoke memeq
                        if r0 ~= 1 then
                            r0 = 37
                        else
                            // Decode back -> must equal s_pct_raw
                            a0 = buf1
                            a1 = s_pct_enc_len
                            a2 = buf2
                            a3 = 256
                            invoke url.percent_decode
                            if r1 ~= 1 then
                                r0 = 38
                            else
                                if r0 ~= s_pct_raw_len then
                                    r0 = 39
                                else
                                    a0 = buf2
                                    addr.near @a1, s_pct_raw
                                    a2 = s_pct_raw_len
                                    invoke memeq
                                    if r0 ~= 1 then
                                        r0 = 40
                                    else
                                        // Reject %ZZ
                                        addr.near @a0, s_pct_bad
                                        a1 = s_pct_bad_len
                                        a2 = buf2
                                        a3 = 256
                                        invoke url.percent_decode
                                        if r1 ~= 0 then
                                            r0 = 41
                                        else
                                            // Reject truncated %2
                                            addr.near @a0, s_pct_trunc
                                            a1 = s_pct_trunc_len
                                            a2 = buf2
                                            a3 = 256
                                            invoke url.percent_decode
                                            if r1 ~= 0 then
                                                r0 = 42
                                            else
                                                r0 = 0
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// ---- Test 2: Streaming HTTP Chunked Decoder (whole + 1B-at-a-time + errors + encode round-trip) ----
contract test_chunked
    inputs    none
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end
test_chunked:
    do
        let dec @ abi.s0, buf1 @ abi.s1, buf2 @ abi.s2, cons @ abi.s3, idx @ abi.s4, out_tot @ abi.s5
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            addr.near @dec, chunk_dec
            addr.near @buf1, work_buf1
            addr.near @buf2, work_buf2
            addr.near @cons, consumed_slot

            // 2a. Whole-buffer feed: multi-chunk + chunk-ext + trailers
            a0 = dec
            invoke chunked.init
            a0 = dec
            addr.near @a1, s_chk_in
            a2 = s_chk_in_len
            a3 = buf1
            a4 = 256
            a5 = cons
            invoke chunked.feed
            if r1 ~= chunked.CHUNK_DONE then
                r0 = 50
            else
                if r0 ~= s_chk_exp_len then
                    r0 = 51
                else
                    t0 = mem64[cons]
                    if t0 ~= s_chk_in_len then
                        r0 = 52
                    else
                        a0 = buf1
                        addr.near @a1, s_chk_exp
                        a2 = s_chk_exp_len
                        invoke memeq
                        if r0 ~= 1 then
                            r0 = 53
                        else
                            r0 = 0
                        end
                    end
                end
            end

            // 2b. 1-byte-at-a-time streaming feed!
            if r0 == 0 then
                a0 = dec
                invoke chunked.init
                idx = 0
                out_tot = 0
                while idx <u s_chk_in_len do
                    a0 = dec
                    addr.near @a1, s_chk_in
                    a1 += idx
                    a2 = 1
                    a3 = buf2
                    a3 += out_tot
                    a4 = 256
                    a4 -= out_tot
                    a5 = cons
                    invoke chunked.feed
                    out_tot += r0
                    t0 = mem64[cons]
                    if t0 ~= 1 then
                        r0 = 54
                        break
                    end
                    idx += 1
                    if idx <u s_chk_in_len then
                        if r1 ~= chunked.CHUNK_NEED_MORE then
                            r0 = 55
                            break
                        end
                    else
                        if r1 ~= chunked.CHUNK_DONE then
                            r0 = 56
                            break
                        end
                    end
                    r0 = 0
                end
                if r0 == 0 then
                    if out_tot ~= s_chk_exp_len then
                        r0 = 57
                    else
                        a0 = buf2
                        addr.near @a1, s_chk_exp
                        a2 = s_chk_exp_len
                        invoke memeq
                        if r0 ~= 1 then
                            r0 = 58
                        else
                            r0 = 0
                        end
                    end
                end
            end

            // 2c. Reject malformed hex, bare LF, and 64-bit hex overflow
            if r0 == 0 then
                a0 = dec
                invoke chunked.init
                a0 = dec
                addr.near @a1, s_chk_badhex
                a2 = s_chk_badhex_len
                a3 = buf1
                a4 = 256
                a5 = cons
                invoke chunked.feed
                t0 = chunked.CHUNK_ERR
                if r1 ~= t0 then
                    r0 = 59
                else
                    a0 = dec
                    invoke chunked.init
                    a0 = dec
                    addr.near @a1, s_chk_barelf
                    a2 = s_chk_barelf_len
                    a3 = buf1
                    a4 = 256
                    a5 = cons
                    invoke chunked.feed
                    t0 = chunked.CHUNK_ERR
                    if r1 ~= t0 then
                        r0 = 60
                    else
                        a0 = dec
                        invoke chunked.init
                        a0 = dec
                        addr.near @a1, s_chk_ovf
                        a2 = s_chk_ovf_len
                        a3 = buf1
                        a4 = 256
                        a5 = cons
                        invoke chunked.feed
                        t0 = chunked.CHUNK_ERR
                        if r1 ~= t0 then
                            r0 = 61
                        else
                            r0 = 0
                        end
                    end
                end
            end

            // 2d. encode round-trip (data chunk + terminal 0-chunk -> decode)
            if r0 == 0 then
                addr.near @a0, s_chk_rt
                a1 = s_chk_rt_len
                a2 = buf1
                a3 = 256
                invoke chunked.encode
                if r1 ~= 1 then
                    r0 = 62
                else
                    idx = r0
                    a0 = buf1
                    a1 = 0
                    a2 = buf1
                    a2 += idx
                    a3 = 256
                    a3 -= idx
                    invoke chunked.encode
                    if r1 ~= 1 then
                        r0 = 63
                    else
                        idx += r0
                        a0 = dec
                        invoke chunked.init
                        a0 = dec
                        a1 = buf1
                        a2 = idx
                        a3 = buf2
                        a4 = 256
                        a5 = cons
                        invoke chunked.feed
                        if r1 ~= chunked.CHUNK_DONE then
                            r0 = 64
                        else
                            if r0 ~= s_chk_rt_len then
                                r0 = 65
                            else
                                a0 = buf2
                                addr.near @a1, s_chk_rt
                                a2 = s_chk_rt_len
                                invoke memeq
                                if r0 ~= 1 then
                                    r0 = 66
                                else
                                    r0 = 0
                                end
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// ---- Test 3: RFC 6455 WebSockets (SHA-1 + Accept Key + Framing + Masking + Errors) ----
contract test_ws
    inputs    none
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1120
    stack_net 0
end
test_ws:
    do
        let frm @ abi.s0, buf1 @ abi.s1, buf2 @ abi.s2, n @ abi.s3, i @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            addr.near @frm, ws_frame
            addr.near @buf1, work_buf1
            addr.near @buf2, work_buf2

            // 3a. Exact RFC 6455 §1.3 Sec-WebSocket-Accept vector
            addr.near @a0, s_ws_ckey
            a1 = s_ws_ckey_len
            a2 = buf1
            a3 = 64
            invoke ws.accept_key
            if r1 ~= 1 then
                r0 = 70
            else
                if r0 ~= 28 then
                    r0 = 71
                else
                    a0 = buf1
                    addr.near @a1, s_ws_akey
                    a2 = 28
                    invoke memeq
                    if r0 ~= 1 then
                        r0 = 72
                    else
                        r0 = 0
                    end
                end
            end

            // 3b. Short masked TEXT frame encode -> decode -> unmask
            if r0 == 0 then
                a0 = ws.WS_FIN + ws.WS_OP_TEXT + ws.WS_MASK
                movi @a1, 0x37FA213D
                addr.near @a2, s_ws_msg
                a3 = s_ws_msg_len
                a4 = buf1
                a5 = 512
                invoke ws.encode_frame
                if r1 ~= 1 then
                    r0 = 73
                else
                    n = r0
                    // Expected length: 2 + 4 (mask) + 5 = 11
                    if n ~= 11 then
                        r0 = 74
                    else
                        // Truncated frame must return WS_INCOMPLETE
                        a0 = buf1
                        a1 = n
                        a1 -= 1
                        a2 = frm
                        invoke ws.decode_header
                        if r0 ~= ws.WS_INCOMPLETE then
                            r0 = 75
                        else
                            // Full frame must return WS_OK
                            a0 = buf1
                            a1 = n
                            a2 = frm
                            invoke ws.decode_header
                            if r0 ~= ws.WS_OK then
                                r0 = 76
                            else
                                t0 = mem8[frm + ws.WsFrame.fin]
                                t1 = mem8[frm + ws.WsFrame.opcode]
                                if t0 ~= 1 then
                                    r0 = 77
                                else
                                    if t1 ~= ws.WS_OP_TEXT then
                                        r0 = 78
                                    else
                                        t0 = mem64[frm + ws.WsFrame.hdr_len]
                                        t1 = mem64[frm + ws.WsFrame.payload_len]
                                        if t0 ~= 6 then
                                            r0 = 79
                                        else
                                            if t1 ~= 5 then
                                                r0 = 80
                                            else
                                                // Unmask payload in-place
                                                a0 = buf1
                                                a0 += t0
                                                a1 = t1
                                                a2 = mem32[frm + ws.WsFrame.mask_key]
                                                invoke ws.unmask
                                                a0 = buf1
                                                a0 += 6
                                                addr.near @a1, s_ws_msg
                                                a2 = 5
                                                invoke memeq
                                                if r0 ~= 1 then
                                                    r0 = 81
                                                else
                                                    r0 = 0
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            // 3c. Medium (300B -> 16-bit extended len) masked BIN frame round-trip
            if r0 == 0 then
                i = 0
                while i <u 300 do
                    t0 = i
                    t0 &= 0xFF
                    mem8[buf2 + i] = t0
                    i += 1
                end
                a0 = ws.WS_FIN + ws.WS_OP_BIN + ws.WS_MASK
                movi @a1, 0xCAFEBABE
                a2 = buf2
                a3 = 300
                a4 = buf1
                a5 = 512
                invoke ws.encode_frame
                if r1 ~= 1 then
                    r0 = 82
                else
                    // Expected total: 4 (2+2) + 4 (mask) + 300 = 308
                    n = r0
                    if n ~= 308 then
                        r0 = 83
                    else
                        a0 = buf1
                        a1 = n
                        a2 = frm
                        invoke ws.decode_header
                        if r0 ~= ws.WS_OK then
                            r0 = 84
                        else
                            t0 = mem64[frm + ws.WsFrame.hdr_len]
                            t1 = mem64[frm + ws.WsFrame.payload_len]
                            if t0 ~= 8 then
                                r0 = 85
                            else
                                if t1 ~= 300 then
                                    r0 = 86
                                else
                                    a0 = buf1
                                    a0 += 8
                                    a1 = 300
                                    a2 = mem32[frm + ws.WsFrame.mask_key]
                                    invoke ws.unmask
                                    a0 = buf1
                                    a0 += 8
                                    a1 = buf2
                                    a2 = 300
                                    invoke memeq
                                    if r0 ~= 1 then
                                        r0 = 87
                                    else
                                        r0 = 0
                                    end
                                end
                            end
                        end
                    end
                end
            end

            // 3d. Unmasked PING and CLOSE control frames
            if r0 == 0 then
                a0 = ws.WS_FIN + ws.WS_OP_PING
                a1 = 0
                addr.near @a2, s_ws_msg
                a3 = 5
                a4 = buf1
                a5 = 512
                invoke ws.encode_frame
                if r1 ~= 1 then
                    r0 = 88
                else
                    a0 = buf1
                    a1 = r0
                    a2 = frm
                    invoke ws.decode_header
                    if r0 ~= ws.WS_OK then
                        r0 = 89
                    else
                        t0 = mem8[frm + ws.WsFrame.opcode]
                        t1 = mem8[frm + ws.WsFrame.masked]
                        if t0 ~= ws.WS_OP_PING then
                            r0 = 90
                        else
                            if t1 ~= 0 then
                                r0 = 91
                            else
                                // CLOSE frame with empty payload
                                a0 = ws.WS_FIN + ws.WS_OP_CLOSE
                                a1 = 0
                                a2 = buf2
                                a3 = 0
                                a4 = buf1
                                a5 = 512
                                invoke ws.encode_frame
                                if r1 ~= 1 then
                                    r0 = 92
                                else
                                    a0 = buf1
                                    a1 = r0
                                    a2 = frm
                                    invoke ws.decode_header
                                    if r0 ~= ws.WS_OK then
                                        r0 = 93
                                    else
                                        t0 = mem8[frm + ws.WsFrame.opcode]
                                        if t0 ~= ws.WS_OP_CLOSE then
                                            r0 = 94
                                        else
                                            r0 = 0
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end

            // 3e. Protocol error rejection: RSV!=0, fragmented control, control>125B, 64-bit MSB set
            if r0 == 0 then
                addr.near @a0, s_ws_bad_rsv
                a1 = 2
                a2 = frm
                invoke ws.decode_header
                t0 = ws.WS_ERR
                if r0 ~= t0 then
                    r0 = 95
                else
                    addr.near @a0, s_ws_bad_frag_ctl
                    a1 = 2
                    a2 = frm
                    invoke ws.decode_header
                    t0 = ws.WS_ERR
                    if r0 ~= t0 then
                        r0 = 96
                    else
                        addr.near @a0, s_ws_bad_big_ctl
                        a1 = 4
                        a2 = frm
                        invoke ws.decode_header
                        t0 = ws.WS_ERR
                        if r0 ~= t0 then
                            r0 = 97
                        else
                            addr.near @a0, s_ws_bad_msb64
                            a1 = 10
                            a2 = frm
                            invoke ws.decode_header
                            t0 = ws.WS_ERR
                            if r0 ~= t0 then
                                r0 = 98
                            else
                                r0 = 0
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// ---- Test 4: HTTP Generic Header Lookup & 101 WebSocket Upgrade E2E ----
contract test_http_ws
    inputs    none
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end
test_http_ws:
    do
        let req @ abi.s0, resp @ abi.s1, buf1 @ abi.s2, buf2 @ abi.s3, hdr_end @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            addr.near @req, http_req_slot
            addr.near @resp, http_resp_slot
            addr.near @buf1, work_buf1
            addr.near @buf2, work_buf2

            // 4a. Parse HTTP/1.1 WebSocket upgrade request
            addr.near @a0, s_http_ws_req
            a1 = s_http_ws_req_len
            a2 = req
            invoke http.parse_request
            if r0 ~= http.HTTP_OK then
                a0 = 100
                invoke fail
            end
            hdr_end = mem32[req + http.HttpRequest.hdr_end]

            // 4b. Find mixed-case Sec-WebSocket-Key with SP/HTAB OWS on both ends
            addr.near @a0, s_http_ws_req
            a1 = hdr_end
            addr.near @a2, s_hdr_ws_key
            a3 = 17
            invoke http.find_header
            if r0 == 0 then
                a0 = 101
                invoke fail
            end
            if r1 ~= 24 then
                a0 = 102
                invoke fail
            end

            // 4c. Derive RFC 6455 Sec-WebSocket-Accept directly from found header span
            a0 := r0
            a1 := r1
            a2 = buf1
            a3 = 64
            invoke ws.accept_key
            if r1 ~= 1 then
                a0 = 103
                invoke fail
            end
            if r0 ~= 28 then
                a0 = 104
                invoke fail
            end

            // 4d. Build 101 Switching Protocols upgrade response (exact cap=129 + canary)
            t0 = 0x5A
            mem8[buf2 + 129] = t0
            a0 = buf1
            a1 = buf2
            a2 = 129
            invoke http.build_ws_upgrade
            if r0 ~= http.HTTP_WS_UPGRADE_LEN then
                a0 = 105
                invoke fail
            end
            t0 = mem8[buf2 + 129]
            if t0 ~= 0x5A then
                a0 = 106
                invoke fail
            end

            // 4e. Round-trip built 101 response through parse_response + find_header
            a0 = buf2
            a1 = http.HTTP_WS_UPGRADE_LEN
            a2 = resp
            invoke http.parse_response
            if r0 ~= http.HTTP_OK then
                a0 = 107
                invoke fail
            end
            t0 = mem32[resp + http.HttpResponse.status_code]
            if t0 ~= 101 then
                a0 = 108
                invoke fail
            end
            t0 = mem32[resp + http.HttpResponse.hdr_end]
            if t0 ~= 129 then
                a0 = 109
                invoke fail
            end
            t0 = mem32[resp + http.HttpResponse.body_len]
            if t0 ~= 0 then
                a0 = 110
                invoke fail
            end

            // Verify Sec-WebSocket-Accept matches RFC 6455 vector
            a0 = buf2
            a1 = 129
            addr.near @a2, s_hdr_ws_acc
            a3 = 20
            invoke http.find_header
            if r0 == 0 then
                a0 = 111
                invoke fail
            end
            if r1 ~= 28 then
                a0 = 112
                invoke fail
            end
            a0 := r0
            addr.near @a1, s_ws_akey
            a2 = 28
            invoke memeq
            if r0 ~= 1 then
                a0 = 113
                invoke fail
            end

            // Verify Upgrade & Connection headers on built response
            a0 = buf2
            a1 = 129
            addr.near @a2, s_hdr_upg
            a3 = 7
            invoke http.find_header
            if r1 ~= 9 then
                a0 = 114
                invoke fail
            end
            a0 := r0
            addr.near @a1, s_hdr_upg_val
            a2 = 9
            invoke memeq
            if r0 ~= 1 then
                a0 = 115
                invoke fail
            end

            a0 = buf2
            a1 = 129
            addr.near @a2, s_hdr_conn
            a3 = 10
            invoke http.find_header
            if r1 ~= 7 then
                a0 = 116
                invoke fail
            end
            a0 := r0
            addr.near @a1, s_hdr_conn_val
            a2 = 7
            invoke memeq
            if r0 ~= 1 then
                a0 = 117
                invoke fail
            end

            // 4f. Header lookup edge cases: colon in value, empty value (non-NULL,0), duplicate first, body barrier, miss
            addr.near @a0, s_http_ws_req
            a1 = s_http_ws_req_len
            addr.near @a2, s_hdr_host
            a3 = 4
            invoke http.find_header
            if r1 ~= 16 then
                a0 = 118
                invoke fail
            end
            a0 := r0
            addr.near @a1, s_hdr_host_val
            a2 = 16
            invoke memeq
            if r0 ~= 1 then
                a0 = 119
                invoke fail
            end

            // Present empty header -> (non-NULL, 0)
            addr.near @a0, s_http_ws_req
            a1 = s_http_ws_req_len
            addr.near @a2, s_hdr_empty
            a3 = 7
            invoke http.find_header
            if r0 == 0 then
                a0 = 120
                invoke fail
            end
            if r1 ~= 0 then
                a0 = 121
                invoke fail
            end

            // Duplicate header returns first occurrence ("first")
            addr.near @a0, s_http_ws_req
            a1 = s_http_ws_req_len
            addr.near @a2, s_hdr_dup
            a3 = 5
            invoke http.find_header
            if r1 ~= 5 then
                a0 = 122
                invoke fail
            end
            a0 := r0
            addr.near @a1, s_hdr_dup_val
            a2 = 5
            invoke memeq
            if r0 ~= 1 then
                a0 = 123
                invoke fail
            end

            // Header-like line in body after \r\n\r\n must NOT match
            addr.near @a0, s_http_ws_req
            a1 = s_http_ws_req_len
            addr.near @a2, s_hdr_body
            a3 = 6
            invoke http.find_header
            if r0 ~= 0 then
                a0 = 124
                invoke fail
            end
            if r1 ~= 0 then
                a0 = 125
                invoke fail
            end

            // Missing header -> (0, 0)
            addr.near @a0, s_http_ws_req
            a1 = hdr_end
            addr.near @a2, s_hdr_miss
            a3 = 9
            invoke http.find_header
            if r0 ~= 0 then
                a0 = 126
                invoke fail
            end

            // obs-fold continuation rejected -> (0, 0)
            addr.near @a0, s_http_obs_fold
            a1 = s_http_obs_fold_len
            addr.near @a2, s_hdr_fold
            a3 = 6
            invoke http.find_header
            if r0 ~= 0 then
                a0 = 127
                invoke fail
            end

            // Bare LF before target rejected -> (0, 0)
            addr.near @a0, s_http_bare_lf
            a1 = s_http_bare_lf_len
            addr.near @a2, s_hdr_after
            a3 = 7
            invoke http.find_header
            if r0 ~= 0 then
                a0 = 128
                invoke fail
            end

            // Malformed no-colon line before target rejected -> (0, 0)
            addr.near @a0, s_http_nocolon
            a1 = s_http_nocolon_len
            addr.near @a2, s_hdr_after
            a3 = 7
            invoke http.find_header
            if r0 ~= 0 then
                a0 = 129
                invoke fail
            end

            // NULL / zero-length inputs -> (0, 0)
            a0 = 0
            a1 = 10
            addr.near @a2, s_hdr_host
            a3 = 4
            invoke http.find_header
            if r0 ~= 0 then
                a0 = 130
                invoke fail
            end

            // 4g. Builder negative & injection checks: cap=128, NULL ptrs, CR/LF/NUL in accept_key
            t0 = 0xCC
            mem8[buf2] = t0
            a0 = buf1
            a1 = buf2
            a2 = 128
            invoke http.build_ws_upgrade
            t0 = -1
            if r0 ~= t0 then
                a0 = 131
                invoke fail
            end
            t0 = mem8[buf2]
            if t0 ~= 0xCC then
                a0 = 132
                invoke fail
            end

            a0 = 0
            a1 = buf2
            a2 = 256
            invoke http.build_ws_upgrade
            t0 = -1
            if r0 ~= t0 then
                a0 = 133
                invoke fail
            end

            a0 = buf1
            a1 = 0
            a2 = 256
            invoke http.build_ws_upgrade
            t0 = -1
            if r0 ~= t0 then
                a0 = 134
                invoke fail
            end

            addr.near @a0, s_ws_akey_cr
            a1 = buf2
            a2 = 256
            invoke http.build_ws_upgrade
            t0 = -1
            if r0 ~= t0 then
                a0 = 135
                invoke fail
            end

            addr.near @a0, s_ws_akey_lf
            a1 = buf2
            a2 = 256
            invoke http.build_ws_upgrade
            t0 = -1
            if r0 ~= t0 then
                a0 = 136
                invoke fail
            end

            addr.near @a0, s_ws_akey_nul
            a1 = buf2
            a2 = 256
            invoke http.build_ws_upgrade
            t0 = -1
            if r0 ~= t0 then
                a0 = 137
                invoke fail
            end

            r0 = 0
        end
        ret
    end

// ---- Test 5: HTTP Loopback Host & Origin Validator (Issue #78) ----
contract test_loopback
    inputs    none
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end
test_loopback:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0

        frame save abi.lr, align 16
            // 5a. Valid loopback hosts
            addr.near @a0, s_lh_lc
            a1 = 9
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 1 then
                a0 = 140
                invoke fail
            end

            addr.near @a0, s_lh_uc
            a1 = 9
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 1 then
                a0 = 141
                invoke fail
            end

            addr.near @a0, s_lh_p8080
            a1 = 14
            movi @a2, 8080
            invoke http.is_loopback_host
            if r0 ~= 1 then
                a0 = 142
                invoke fail
            end

            addr.near @a0, s_lh_p8080
            a1 = 14
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 1 then
                a0 = 143
                invoke fail
            end

            addr.near @a0, s_lh_v4
            a1 = 9
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 1 then
                a0 = 144
                invoke fail
            end

            addr.near @a0, s_lh_v4_3000
            a1 = 14
            movi @a2, 3000
            invoke http.is_loopback_host
            if r0 ~= 1 then
                a0 = 145
                invoke fail
            end

            addr.near @a0, s_lh_v6
            a1 = 5
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 1 then
                a0 = 146
                invoke fail
            end

            addr.near @a0, s_lh_v6_8080
            a1 = 10
            movi @a2, 8080
            invoke http.is_loopback_host
            if r0 ~= 1 then
                a0 = 147
                invoke fail
            end

            addr.near @a0, s_lh_p65535
            a1 = 15
            movi @a2, 65535
            invoke http.is_loopback_host
            if r0 ~= 1 then
                a0 = 148
                invoke fail
            end

            // 5b. Rejected hosts
            addr.near @a0, s_lh_evil
            a1 = 18
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 149
                invoke fail
            end

            addr.near @a0, s_lh_dom
            a1 = 8
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 150
                invoke fail
            end

            addr.near @a0, s_lh_v4_bad
            a1 = 9
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 151
                invoke fail
            end

            addr.near @a0, s_lh_v4_evil
            a1 = 18
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 152
                invoke fail
            end

            addr.near @a0, s_lh_p0
            a1 = 11
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 153
                invoke fail
            end

            addr.near @a0, s_lh_p65536
            a1 = 15
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 154
                invoke fail
            end

            addr.near @a0, s_lh_pslash
            a1 = 16
            movi @a2, 8080
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 155
                invoke fail
            end

            addr.near @a0, s_lh_user
            a1 = 14
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 156
                invoke fail
            end

            addr.near @a0, s_lh_p9000
            a1 = 14
            movi @a2, 8080
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 157
                invoke fail
            end

            addr.near @a0, s_lh_lc
            a1 = 9
            movi @a2, 8080
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 158
                invoke fail
            end

            addr.near @a0, s_lh_space
            a1 = 10
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 159
                invoke fail
            end

            addr.near @a0, s_lh_pempty
            a1 = 10
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 160
                invoke fail
            end

            addr.near @a0, s_lh_pplus
            a1 = 13
            a2 = 80
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 161
                invoke fail
            end

            addr.near @a0, s_lh_lc
            a1 = 0
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 162
                invoke fail
            end

            a0 = 0
            a1 = 9
            a2 = 0
            invoke http.is_loopback_host
            if r0 ~= 0 then
                a0 = 163
                invoke fail
            end

            // 5c. Valid loopback origins
            addr.near @a0, s_lo_http
            a1 = 21
            movi @a2, 8080
            invoke http.is_loopback_origin
            if r0 ~= 1 then
                a0 = 164
                invoke fail
            end

            addr.near @a0, s_lo_https
            a1 = 21
            a2 = 443
            invoke http.is_loopback_origin
            if r0 ~= 1 then
                a0 = 165
                invoke fail
            end

            addr.near @a0, s_lo_v6_uc
            a1 = 17
            movi @a2, 3000
            invoke http.is_loopback_origin
            if r0 ~= 1 then
                a0 = 166
                invoke fail
            end

            addr.near @a0, s_lo_https_uc
            a1 = 17
            a2 = 0
            invoke http.is_loopback_origin
            if r0 ~= 1 then
                a0 = 167
                invoke fail
            end

            // 5d. Rejected origins
            addr.near @a0, s_lo_slash
            a1 = 22
            movi @a2, 8080
            invoke http.is_loopback_origin
            if r0 ~= 0 then
                a0 = 168
                invoke fail
            end

            addr.near @a0, s_lo_ftp
            a1 = 20
            movi @a2, 8080
            invoke http.is_loopback_origin
            if r0 ~= 0 then
                a0 = 169
                invoke fail
            end

            addr.near @a0, s_lo_evil
            a1 = 25
            a2 = 0
            invoke http.is_loopback_origin
            if r0 ~= 0 then
                a0 = 170
                invoke fail
            end

            addr.near @a0, s_lo_user
            a1 = 21
            a2 = 0
            invoke http.is_loopback_origin
            if r0 ~= 0 then
                a0 = 171
                invoke fail
            end

            addr.near @a0, s_lo_p9000
            a1 = 21
            movi @a2, 8080
            invoke http.is_loopback_origin
            if r0 ~= 0 then
                a0 = 172
                invoke fail
            end

            addr.near @a0, s_lo_noport
            a1 = 16
            movi @a2, 8080
            invoke http.is_loopback_origin
            if r0 ~= 0 then
                a0 = 173
                invoke fail
            end

            addr.near @a0, s_lo_empty
            a1 = 7
            a2 = 0
            invoke http.is_loopback_origin
            if r0 ~= 0 then
                a0 = 174
                invoke fail
            end

            a0 = 0
            a1 = 21
            movi @a2, 8080
            invoke http.is_loopback_origin
            if r0 ~= 0 then
                a0 = 175
                invoke fail
            end

            r0 = 0
        end
        ret
    end

// ---- Test 6: WS rx_shift & Bounded Non-Blocking TxQueue (Issue #78) ----
contract test_ws_buffers
    inputs    none
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end
test_ws_buffers:
    do
        let buf1 @ abi.s0, txq @ abi.s1, i @ abi.s2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            addr.near @buf1, work_buf1
            addr.near @txq, ws_txq_slot

            // 6a. rx_shift: overlap compaction (consumed=3 < len/2=5)
            addr.near @a0, s_rx_init
            i = 0
            while i <u 10 do
                t0 = mem8[a0 + i]
                mem8[buf1 + i] = t0
                i += 1
            end
            a0 = buf1
            a1 = 10
            a2 = 3
            invoke ws.rx_shift
            if r0 ~= 7 then
                a0 = 180
                invoke fail
            end
            a0 = buf1
            addr.near @a1, s_rx_after
            a2 = 7
            invoke memeq
            if r0 ~= 1 then
                a0 = 181
                invoke fail
            end

            // consumed == 0 -> unchanged len
            a0 = buf1
            a1 = 7
            a2 = 0
            invoke ws.rx_shift
            if r0 ~= 7 then
                a0 = 182
                invoke fail
            end

            // exact drain (consumed == len) -> 0
            a0 = buf1
            a1 = 7
            a2 = 7
            invoke ws.rx_shift
            if r0 ~= 0 then
                a0 = 183
                invoke fail
            end

            // over-drain (consumed > len) -> 0
            a0 = buf1
            a1 = 7
            a2 = 12
            invoke ws.rx_shift
            if r0 ~= 0 then
                a0 = 184
                invoke fail
            end

            // NULL buf -> 0
            a0 = 0
            a1 = 10
            a2 = 3
            invoke ws.rx_shift
            if r0 ~= 0 then
                a0 = 185
                invoke fail
            end

            // 6b. TxQueue: init, append, partial advance, auto-compact, overflow, full drain
            a0 = txq
            a1 = buf1
            a2 = 16
            invoke ws.tx_init

            a0 = txq
            invoke ws.tx_pending
            if r0 ~= 0 then
                a0 = 186
                invoke fail
            end
            if r1 ~= 0 then
                a0 = 187
                invoke fail
            end

            // Append 10 bytes ("abcdefghij")
            a0 = txq
            addr.near @a1, s_tx_a
            a2 = 10
            invoke ws.tx_append
            if r0 ~= 1 then
                a0 = 188
                invoke fail
            end

            a0 = txq
            invoke ws.tx_pending
            if r0 ~= buf1 then
                a0 = 189
                invoke fail
            end
            if r1 ~= 10 then
                a0 = 190
                invoke fail
            end
            a0 := r0
            addr.near @a1, s_tx_a
            a2 = 10
            invoke memeq
            if r0 ~= 1 then
                a0 = 191
                invoke fail
            end

            // Partial advance by 6 -> 4 bytes left ("ghij") at buf1 + 6
            a0 = txq
            a1 = 6
            invoke ws.tx_advance

            a0 = txq
            invoke ws.tx_pending
            t0 = buf1
            t0 += 6
            if r0 ~= t0 then
                a0 = 192
                invoke fail
            end
            if r1 ~= 4 then
                a0 = 193
                invoke fail
            end
            a0 := r0
            addr.near @a1, s_tx_mid
            a2 = 4
            invoke memeq
            if r0 ~= 1 then
                a0 = 194
                invoke fail
            end

            // Append 10 more bytes ("0123456789"): tail=10, cap-tail=6 < 10, but cap-4=12 >= 10 -> auto-compacts!
            a0 = txq
            addr.near @a1, s_tx_b
            a2 = 10
            invoke ws.tx_append
            if r0 ~= 1 then
                a0 = 195
                invoke fail
            end

            a0 = txq
            invoke ws.tx_pending
            if r0 ~= buf1 then
                a0 = 196
                invoke fail
            end
            if r1 ~= 14 then
                a0 = 197
                invoke fail
            end
            a0 := r0
            addr.near @a1, s_tx_merged
            a2 = 14
            invoke memeq
            if r0 ~= 1 then
                a0 = 198
                invoke fail
            end

            // Overflow rejection when genuinely full (only 2 bytes free, try 3)
            a0 = txq
            addr.near @a1, s_tx_xyz
            a2 = 3
            invoke ws.tx_append
            if r0 ~= 0 then
                a0 = 199
                invoke fail
            end
            a0 = txq
            invoke ws.tx_pending
            if r1 ~= 14 then
                a0 = 200
                invoke fail
            end

            // Exact fill of remaining 2 bytes ("XY") -> 16/16
            a0 = txq
            addr.near @a1, s_tx_xy
            a2 = 2
            invoke ws.tx_append
            if r0 ~= 1 then
                a0 = 201
                invoke fail
            end
            a0 = txq
            invoke ws.tx_pending
            if r1 ~= 16 then
                a0 = 202
                invoke fail
            end

            // Full drain resets head = tail = 0
            a0 = txq
            a1 = 16
            invoke ws.tx_advance
            a0 = txq
            invoke ws.tx_pending
            if r0 ~= 0 then
                a0 = 203
                invoke fail
            end
            if r1 ~= 0 then
                a0 = 204
                invoke fail
            end
            t0 = mem64[txq + ws.TxQueue.head]
            t1 = mem64[txq + ws.TxQueue.tail]
            t0 |= t1
            if t0 ~= 0 then
                a0 = 205
                invoke fail
            end

            // Invalid args rejected cleanly
            a0 = 0
            addr.near @a1, s_tx_xy
            a2 = 2
            invoke ws.tx_append
            if r0 ~= 0 then
                a0 = 206
                invoke fail
            end

            a0 = txq
            a1 = 0
            a2 = 2
            invoke ws.tx_append
            if r0 ~= 0 then
                a0 = 207
                invoke fail
            end

            r0 = 0
        end
        ret
    end

// Entry point
_start:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0

        frame save abi.lr, align 16
            invoke test_url
            if r0 ~= 0 then
                a0 := r0
                invoke fail
            end

            invoke test_chunked
            if r0 ~= 0 then
                a0 := r0
                invoke fail
            end

            invoke test_ws
            if r0 ~= 0 then
                a0 := r0
                invoke fail
            end

            invoke test_http_ws
            if r0 ~= 0 then
                a0 := r0
                invoke fail
            end

            invoke test_loopback
            if r0 ~= 0 then
                a0 := r0
                invoke fail
            end

            invoke test_ws_buffers
            if r0 ~= 0 then
                a0 := r0
                invoke fail
            end

            a0 = 0
            invoke fail
        end
    end

align 0x1000
text_end:
rw_start:
file_end:

// ---- Writable BSS ----
align 16
url_out:        fill 48, 0
chunk_dec:      fill 24, 0
ws_frame:       fill 24, 0
ws_txq_slot:    fill 32, 0
http_req_slot:  fill 80, 0
http_resp_slot: fill 40, 0
consumed_slot:  fill 8, 0
work_buf1:      fill 512, 0
work_buf2:      fill 512, 0
mem_end:
EOF

for abi in aapcs64 sysv_x64; do
    ./sapphire build --target "$abi" "$TMP/runtime_test.asm" -o "$TMP/test_web_${abi}"
    chmod +x "$TMP/test_web_${abi}"
done

echo "Running aapcs64..."
run_a64 "$TMP/test_web_aapcs64"
echo "PASS: aapcs64 runtime suite passed (exit 0)!"

echo "Running sysv_x64 via run_x64..."
run_x64 "$TMP/test_web_sysv_x64"
echo "PASS: sysv_x64 qemu-x86_64 runtime suite passed (exit 0)!"

echo "=== ALL STD/NET WEB TESTS PASSED ==="
