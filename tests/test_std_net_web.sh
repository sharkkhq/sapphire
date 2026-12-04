#!/usr/bin/env bash
set -euo pipefail

TMP=$(mktemp -d /tmp/opencode/test_std_net_web.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee & Layer 1 Freestanding Check ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/net/url.asm" as url
import "std/net/http_chunked.asm" as chunked
import "std/net/ws.asm" as ws
EOF

for abi in aapcs64 sysv_x64; do
    ./kyogre build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
    sz=$(wc -c < "$TMP/imp_${abi}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
        exit 1
    fi
done

# Layer 1 freestanding check: no OS imports, no svc/syscall/sys_trap instructions
if grep -rnE 'import[[:space:]]+"std/(os|abi/linux)' std/net/url.asm std/net/http_chunked.asm std/net/ws.asm; then
    echo "FAIL: Layer 1 module imports OS/Linux module"
    exit 1
fi
if grep -rnE '(^|[[:space:]])(svc|syscall|sys_trap)([[:space:]]|$)' std/net/url.asm std/net/http_chunked.asm std/net/ws.asm; then
    echo "FAIL: Layer 1 module contains svc/syscall/sys_trap"
    exit 1
fi
echo "PASS: Import-only emits 0 bytes on both aapcs64 and sysv_x64, and all 3 modules are 100% Layer 1 freestanding."

echo "=== 2. Dual-Arch Contract Verification (./kyogre check --target sysv_x64,aapcs64 --contracts) ==="
cat > "$TMP/check_all.asm" <<'EOF'
import "std/net/url.asm" as url
import "std/net/http_chunked.asm" as chunked
import "std/net/ws.asm" as ws
import "std/enc/codec.asm" as codec

if_arch x86
    bits 64
end
org 0x400000

emit codec.rodata
emit ws.rodata
emit codec.text
emit url.text
emit chunked.text
emit ws.text
EOF

check_out=$(./kyogre check --target sysv_x64,aapcs64 --contracts "$TMP/check_all.asm")
echo "$check_out"
proven_x64=$(printf '%s\n' "$check_out" | awk '/^# target: sysv_x64/{f=1;next} /^# target:/{f=0} f && /^\[PROVEN/' | wc -l)
proven_a64=$(printf '%s\n' "$check_out" | awk '/^# target: aapcs64/{f=1;next} /^# target:/{f=0} f && /^\[PROVEN/' | wc -l)
if [ "$proven_x64" -ne 18 ] || [ "$proven_a64" -ne 18 ]; then
    echo "FAIL: expected 18 PROVEN contracts on both targets (got sysv_x64=$proven_x64, aapcs64=$proven_a64)"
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
echo "PASS: 18/18 contracts PROVEN with 0 violations, 0 unproven, 0 findings on BOTH targets!"

echo "=== 3. Freestanding W^X ELF64 Dual-Arch Runtime Test Suite ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/enc/codec.asm" as codec
import "std/net/url.asm" as url
import "std/net/http_chunked.asm" as chunked
import "std/net/ws.asm" as ws

if_arch x86
    bits 64
end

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

s_chk_rt:       byte "KyogreWeb"
s_chk_rt_len = 9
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

emit codec.text
emit url.text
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
            invoke url.url_parse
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
                invoke url.url_parse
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
                invoke url.url_parse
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
                invoke url.url_parse
                if r0 ~= 0 then
                    r0 = 31
                else
                    addr.near @a0, s_bad_host
                    a1 = s_bad_host_len
                    a2 = u
                    invoke url.url_parse
                    if r0 ~= 0 then
                        r0 = 32
                    else
                        addr.near @a0, s_bad_ctrl
                        a1 = s_bad_ctrl_len
                        a2 = u
                        invoke url.url_parse
                        if r0 ~= 0 then
                            r0 = 33
                        else
                            addr.near @a0, s_bad_v6
                            a1 = s_bad_v6_len
                            a2 = u
                            invoke url.url_parse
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
                invoke url.url_percent_encode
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
                            invoke url.url_percent_decode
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
                                        invoke url.url_percent_decode
                                        if r1 ~= 0 then
                                            r0 = 41
                                        else
                                            // Reject truncated %2
                                            addr.near @a0, s_pct_trunc
                                            a1 = s_pct_trunc_len
                                            a2 = buf2
                                            a3 = 256
                                            invoke url.url_percent_decode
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
            invoke chunked.chunk_dec_init
            a0 = dec
            addr.near @a1, s_chk_in
            a2 = s_chk_in_len
            a3 = buf1
            a4 = 256
            a5 = cons
            invoke chunked.chunk_dec_feed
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
                invoke chunked.chunk_dec_init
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
                    invoke chunked.chunk_dec_feed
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
                invoke chunked.chunk_dec_init
                a0 = dec
                addr.near @a1, s_chk_badhex
                a2 = s_chk_badhex_len
                a3 = buf1
                a4 = 256
                a5 = cons
                invoke chunked.chunk_dec_feed
                t0 = chunked.CHUNK_ERR
                if r1 ~= t0 then
                    r0 = 59
                else
                    a0 = dec
                    invoke chunked.chunk_dec_init
                    a0 = dec
                    addr.near @a1, s_chk_barelf
                    a2 = s_chk_barelf_len
                    a3 = buf1
                    a4 = 256
                    a5 = cons
                    invoke chunked.chunk_dec_feed
                    t0 = chunked.CHUNK_ERR
                    if r1 ~= t0 then
                        r0 = 60
                    else
                        a0 = dec
                        invoke chunked.chunk_dec_init
                        a0 = dec
                        addr.near @a1, s_chk_ovf
                        a2 = s_chk_ovf_len
                        a3 = buf1
                        a4 = 256
                        a5 = cons
                        invoke chunked.chunk_dec_feed
                        t0 = chunked.CHUNK_ERR
                        if r1 ~= t0 then
                            r0 = 61
                        else
                            r0 = 0
                        end
                    end
                end
            end

            // 2d. chunk_encode round-trip (data chunk + terminal 0-chunk -> decode)
            if r0 == 0 then
                addr.near @a0, s_chk_rt
                a1 = s_chk_rt_len
                a2 = buf1
                a3 = 256
                invoke chunked.chunk_encode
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
                    invoke chunked.chunk_encode
                    if r1 ~= 1 then
                        r0 = 63
                    else
                        idx += r0
                        a0 = dec
                        invoke chunked.chunk_dec_init
                        a0 = dec
                        a1 = buf1
                        a2 = idx
                        a3 = buf2
                        a4 = 256
                        a5 = cons
                        invoke chunked.chunk_dec_feed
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
            invoke ws.ws_accept_key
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
                invoke ws.ws_encode_frame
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
                        invoke ws.ws_decode_header
                        if r0 ~= ws.WS_INCOMPLETE then
                            r0 = 75
                        else
                            // Full frame must return WS_OK
                            a0 = buf1
                            a1 = n
                            a2 = frm
                            invoke ws.ws_decode_header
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
                                                invoke ws.ws_unmask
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
                invoke ws.ws_encode_frame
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
                        invoke ws.ws_decode_header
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
                                    invoke ws.ws_unmask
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
                invoke ws.ws_encode_frame
                if r1 ~= 1 then
                    r0 = 88
                else
                    a0 = buf1
                    a1 = r0
                    a2 = frm
                    invoke ws.ws_decode_header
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
                                invoke ws.ws_encode_frame
                                if r1 ~= 1 then
                                    r0 = 92
                                else
                                    a0 = buf1
                                    a1 = r0
                                    a2 = frm
                                    invoke ws.ws_decode_header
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
                invoke ws.ws_decode_header
                t0 = ws.WS_ERR
                if r0 ~= t0 then
                    r0 = 95
                else
                    addr.near @a0, s_ws_bad_frag_ctl
                    a1 = 2
                    a2 = frm
                    invoke ws.ws_decode_header
                    t0 = ws.WS_ERR
                    if r0 ~= t0 then
                        r0 = 96
                    else
                        addr.near @a0, s_ws_bad_big_ctl
                        a1 = 4
                        a2 = frm
                        invoke ws.ws_decode_header
                        t0 = ws.WS_ERR
                        if r0 ~= t0 then
                            r0 = 97
                        else
                            addr.near @a0, s_ws_bad_msb64
                            a1 = 10
                            a2 = frm
                            invoke ws.ws_decode_header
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
consumed_slot:  fill 8, 0
work_buf1:      fill 512, 0
work_buf2:      fill 512, 0
mem_end:
EOF

for abi in aapcs64 sysv_x64; do
    ./kyogre build --target "$abi" "$TMP/runtime_test.asm" -o "$TMP/test_web_${abi}"
    chmod +x "$TMP/test_web_${abi}"
done

echo "Running aapcs64 natively..."
"$TMP/test_web_aapcs64"
echo "PASS: aapcs64 native runtime suite passed (exit 0)!"

echo "Running sysv_x64 under /usr/local/bin/qemu-x86_64..."
/usr/local/bin/qemu-x86_64 "$TMP/test_web_sysv_x64"
echo "PASS: sysv_x64 qemu-x86_64 runtime suite passed (exit 0)!"

echo "=== ALL STD/NET WEB TESTS PASSED ==="
