#!/usr/bin/env bash
# tests/test_std_chacha20.sh — Dual-Arch (aapcs64 + sysv_x64) CSPRNG & RFC 8439 ChaCha20-Poly1305 AEAD Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/sapphire_chacha20_XXXXXX 2>/dev/null || mktemp -d /tmp/sapphire_chacha20_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte-on-Import Check (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/random_linux.asm" as rng
import "std/crypto/chacha20_poly1305.hydro" as cc
EOF

for tgt in aapcs64 sysv_x64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt"
done

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/crypto/random_linux.asm" as rng
import "std/crypto/chacha20_poly1305.hydro" as cc
emit rng.text
emit cc.text
EOF

OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/check_contracts.asm")
echo "$OUT"
if echo "$OUT" | grep -qE "VIOLATED|UNPROVEN"; then
    echo "FAIL: contract violation or unproven routine detected"
    exit 1
fi
SUM_COUNT=$(echo "$OUT" | grep -c "0 violated, 0 unproven, 0 findings" || true)
if [ "$SUM_COUNT" -ne 2 ]; then
    echo "FAIL: expected clean check summaries for both targets (got $SUM_COUNT)"
    exit 1
fi
PROVEN_TOTAL=$(echo "$OUT" | grep -c "^\[PROVEN" || true)
if [ "$PROVEN_TOTAL" -lt 12 ]; then
    echo "FAIL: expected >=12 PROVEN entries across both targets (got $PROVEN_TOTAL)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on sysv_x64 and aapcs64 ($PROVEN_TOTAL total proven, 0 violated, 0 unproven, 0 findings)"

echo "=== 3. Freestanding W^X ELF64 Runtime Verification (RFC 8439 + CSPRNG) ==="
cat > "$TMP/test_chacha20_rt.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/crypto/random_linux.asm" as rng
import "std/crypto/chacha20_poly1305.hydro" as cc


org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

// Helper: exit_code(code: u64)
contract exit_code
    inputs    abi.arg0
    clobbers  abi.syscall_clobbers
    noreturn
end

// Helper: mem_eq(a: *const u8, b: *const u8, len: usize) -> ret0 = 1 if equal, 0 else
contract mem_eq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// Helper: mem_fill(dst: *u8, val: u8, len: usize)
contract mem_fill
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg3, flags
    stack_max 0
    stack_net 0
end

// Helper: mem_copy(dst: *u8, src: *const u8, len: usize)
contract mem_copy
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end

// Helper: mem_all_eq(buf: *const u8, val: u8, len: usize) -> ret0 = 1 if all bytes == val
contract mem_all_eq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end

align 4
exit_code:
    do
        let code @ abi.arg0
        if_arch aarch64
            mov x8, linux.SYS_EXIT_GROUP
            svc 0
        elseif_arch x86
            mov eax, linux.SYS_EXIT_GROUP
            syscall
        end
    end

align 4
mem_eq:
    do
        let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
        let i @ abi.arg3, ba @ abi.t0, bb @ abi.t1, rv @ abi.ret0
        i = 0
        while i <u n do
            ba = mem8[pa + i]
            bb = mem8[pb + i]
            if ba ~= bb then
                rv = 0
                ret
            end
            i += 1
        end
        rv = 1
        ret
    end

align 4
mem_fill:
    do
        let dst @ abi.arg0, val @ abi.arg1, n @ abi.arg2
        let i @ abi.arg3
        i = 0
        while i <u n do
            mem8[dst + i] = val
            i += 1
        end
        ret
    end

align 4
mem_copy:
    do
        let dst @ abi.arg0, src @ abi.arg1, n @ abi.arg2
        let i @ abi.arg3, b @ abi.t0
        i = 0
        while i <u n do
            b = mem8[src + i]
            mem8[dst + i] = b
            i += 1
        end
        ret
    end

align 4
mem_all_eq:
    do
        let buf @ abi.arg0, val @ abi.arg1, n @ abi.arg2
        let i @ abi.arg3, b @ abi.t0, rv @ abi.ret0
        i = 0
        while i <u n do
            b = mem8[buf + i]
            if b ~= val then
                rv = 0
                ret
            end
            i += 1
        end
        rv = 1
        ret
    end

align 16
_start:
    if_arch x86
        and rsp, -16
    end
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let ap_ptr @ abi.s0, acc_rng @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(ap: cc.AeadParams, sxp: cc.StreamXorParams), align 16

            // ---- Test 1: RFC 8439 §2.3.2 ChaCha20 Block ----
            addr.near @a0, v232_key
            a1 = 1
            addr.near @a2, v232_nonce
            addr.near @a3, out_buf
            invoke cc.block

            addr.near @a0, out_buf
            addr.near @a1, v232_exp
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 1
                invoke exit_code
            end

            // ---- Test 2: RFC 8439 §2.4.2 ChaCha20 Encryption (114 bytes) ----
            addr_stack @a0, frame.sxp
            addr.near @t0, v232_key
            mem64[a0 + cc.StreamXorParams.key] = t0
            addr.near @t0, v242_nonce
            mem64[a0 + cc.StreamXorParams.nonce] = t0
            addr.near @t0, v242_pt
            mem64[a0 + cc.StreamXorParams.src] = t0
            addr.near @t0, out_buf
            mem64[a0 + cc.StreamXorParams.dst] = t0
            t0 = 114
            mem64[a0 + cc.StreamXorParams.len] = t0
            t0 = 1
            mem32[a0 + cc.StreamXorParams.counter] = t0:32
            t0 = 0
            mem32[a0 + cc.StreamXorParams.pad0] = t0:32
            invoke cc.stream_xor

            addr.near @a0, out_buf
            addr.near @a1, v242_ct
            a2 = 114
            invoke mem_eq
            if rv ~= 1 then
                a0 = 2
                invoke exit_code
            end

            // Test 2b: In-place ChaCha20 decryption (src == dst) recovers exact plaintext
            addr_stack @a0, frame.sxp
            addr.near @t0, out_buf
            mem64[a0 + cc.StreamXorParams.src] = t0
            mem64[a0 + cc.StreamXorParams.dst] = t0
            invoke cc.stream_xor

            addr.near @a0, out_buf
            addr.near @a1, v242_pt
            a2 = 114
            invoke mem_eq
            if rv ~= 1 then
                a0 = 3
                invoke exit_code
            end

            // ---- Test 3: RFC 8439 §2.5.2 Poly1305 MAC ----
            addr.near @a0, v252_key
            addr.near @a1, v252_msg
            a2 = 34
            addr.near @a3, tag_buf
            invoke cc.mac

            addr.near @a0, tag_buf
            addr.near @a1, v252_tag
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 4
                invoke exit_code
            end

            // ---- Test 4: RFC 8439 §2.8.2 AEAD Seal ----
            addr_stack @ap_ptr, frame.ap
            addr.near @t0, v282_key
            mem64[ap_ptr + cc.AeadParams.key] = t0
            addr.near @t0, v282_nonce
            mem64[ap_ptr + cc.AeadParams.nonce] = t0
            addr.near @t0, v282_aad
            mem64[ap_ptr + cc.AeadParams.aad] = t0
            t0 = 12
            mem64[ap_ptr + cc.AeadParams.aad_len] = t0
            addr.near @t0, v242_pt
            mem64[ap_ptr + cc.AeadParams.src] = t0
            addr.near @t0, ct_buf
            mem64[ap_ptr + cc.AeadParams.dst] = t0
            t0 = 114
            mem64[ap_ptr + cc.AeadParams.len] = t0
            addr.near @t0, tag_buf
            mem64[ap_ptr + cc.AeadParams.tag] = t0

            a0 = ap_ptr
            invoke cc.seal
            if rv ~= 1 then
                a0 = 5
                invoke exit_code
            end

            addr.near @a0, ct_buf
            addr.near @a1, v282_ct
            a2 = 114
            invoke mem_eq
            if rv ~= 1 then
                a0 = 6
                invoke exit_code
            end

            addr.near @a0, tag_buf
            addr.near @a1, v282_tag
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 7
                invoke exit_code
            end

            // ---- Test 5: RFC 8439 §2.8.2 AEAD Open (out-of-place & in-place) ----
            addr.near @t0, ct_buf
            mem64[ap_ptr + cc.AeadParams.src] = t0
            addr.near @t0, out_buf
            mem64[ap_ptr + cc.AeadParams.dst] = t0
            a0 = ap_ptr
            invoke cc.open
            if rv ~= 1 then
                a0 = 8
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, v242_pt
            a2 = 114
            invoke mem_eq
            if rv ~= 1 then
                a0 = 9
                invoke exit_code
            end

            // In-place AEAD open (src == dst == out_buf containing ciphertext)
            addr.near @a0, out_buf
            addr.near @a1, ct_buf
            a2 = 114
            invoke mem_copy
            addr.near @t0, out_buf
            mem64[ap_ptr + cc.AeadParams.src] = t0
            mem64[ap_ptr + cc.AeadParams.dst] = t0
            a0 = ap_ptr
            invoke cc.open
            if rv ~= 1 then
                a0 = 10
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, v242_pt
            a2 = 114
            invoke mem_eq
            if rv ~= 1 then
                a0 = 11
                invoke exit_code
            end

            // ---- Test 6: Tampered ciphertext bit -> fails (0) AND zeroes dst ----
            addr.near @a0, out_buf
            a1 = 0xaa
            a2 = 114
            invoke mem_fill

            addr.near @t0, ct_buf
            t1 = mem8[t0 + 17]
            t1 ~= 0x01
            mem8[t0 + 17] = t1

            addr.near @t0, ct_buf
            mem64[ap_ptr + cc.AeadParams.src] = t0
            addr.near @t0, out_buf
            mem64[ap_ptr + cc.AeadParams.dst] = t0
            a0 = ap_ptr
            invoke cc.open
            if rv ~= 0 then
                a0 = 12
                invoke exit_code
            end
            addr.near @a0, out_buf
            a1 = 0
            a2 = 114
            invoke mem_all_eq
            if rv ~= 1 then
                a0 = 13
                invoke exit_code
            end
            // Restore ct_buf[17]
            addr.near @t0, ct_buf
            t1 = mem8[t0 + 17]
            t1 ~= 0x01
            mem8[t0 + 17] = t1

            // ---- Test 7: Tampered AAD bit -> fails (0) AND zeroes dst ----
            addr.near @a0, aad_mut
            addr.near @a1, v282_aad
            a2 = 12
            invoke mem_copy
            addr.near @t0, aad_mut
            t1 = mem8[t0 + 5]
            t1 ~= 0x80
            mem8[t0 + 5] = t1

            addr.near @a0, out_buf
            a1 = 0xaa
            a2 = 114
            invoke mem_fill

            addr.near @t0, aad_mut
            mem64[ap_ptr + cc.AeadParams.aad] = t0
            a0 = ap_ptr
            invoke cc.open
            if rv ~= 0 then
                a0 = 14
                invoke exit_code
            end
            addr.near @a0, out_buf
            a1 = 0
            a2 = 114
            invoke mem_all_eq
            if rv ~= 1 then
                a0 = 15
                invoke exit_code
            end
            // Restore AAD pointer
            addr.near @t0, v282_aad
            mem64[ap_ptr + cc.AeadParams.aad] = t0

            // ---- Test 8: Tampered tag bit -> fails (0) AND zeroes dst ----
            addr.near @t0, tag_buf
            t1 = mem8[t0 + 15]
            t1 ~= 0x01
            mem8[t0 + 15] = t1

            addr.near @a0, out_buf
            a1 = 0xaa
            a2 = 114
            invoke mem_fill

            a0 = ap_ptr
            invoke cc.open
            if rv ~= 0 then
                a0 = 16
                invoke exit_code
            end
            addr.near @a0, out_buf
            a1 = 0
            a2 = 114
            invoke mem_all_eq
            if rv ~= 1 then
                a0 = 17
                invoke exit_code
            end

            // ---- Test 9: fill_bytes(len=0) & fill_bytes(len=300) with guard bands ----
            addr.near @a0, rng_guard_pre
            a1 = 0xcc
            a2 = 16
            invoke mem_fill
            addr.near @a0, rng_buf
            a1 = 0
            a2 = 300
            invoke mem_fill
            addr.near @a0, rng_guard_post
            a1 = 0xcc
            a2 = 16
            invoke mem_fill

            // len = 0
            addr.near @a0, rng_buf
            a1 = 0
            invoke rng.fill_bytes
            if rv ~= 0 then
                a0 = 18
                invoke exit_code
            end
            addr.near @a0, rng_buf
            a1 = 0
            a2 = 300
            invoke mem_all_eq
            if rv ~= 1 then
                a0 = 19
                invoke exit_code
            end

            // len = 300 (> 256 bytes)
            addr.near @a0, rng_buf
            a1 = 300
            invoke rng.fill_bytes
            if rv ~= 0 then
                a0 = 20
                invoke exit_code
            end

            // Verify guard bands untouched
            addr.near @a0, rng_guard_pre
            a1 = 0xcc
            a2 = 16
            invoke mem_all_eq
            if rv ~= 1 then
                a0 = 21
                invoke exit_code
            end
            addr.near @a0, rng_guard_post
            a1 = 0xcc
            a2 = 16
            invoke mem_all_eq
            if rv ~= 1 then
                a0 = 22
                invoke exit_code
            end

            // Verify output is non-zero
            addr.near @a0, rng_buf
            a1 = 0
            a2 = 300
            invoke mem_all_eq
            if rv ~= 0 then
                a0 = 23
                invoke exit_code
            end

            // ---- Test 10: u64() returns (val, 1) ----
            invoke rng.u64
            if r1 ~= 1 then
                a0 = 24
                invoke exit_code
            end
            acc_rng = rv
            invoke rng.u64
            if r1 ~= 1 then
                a0 = 25
                invoke exit_code
            end
            acc_rng |= rv
            if acc_rng == 0 then
                a0 = 26
                invoke exit_code
            end

            a0 = 0
            invoke exit_code
        end
    end

emit rng.text
emit cc.text

// ---- Read-only RFC 8439 Test Vectors ----
align 16
v232_key:
    byte 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07
    byte 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f
    byte 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17
    byte 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f

v232_nonce:
    byte 0x00, 0x00, 0x00, 0x09, 0x00, 0x00, 0x00, 0x4a, 0x00, 0x00, 0x00, 0x00

v232_exp:
    byte 0x10, 0xf1, 0xe7, 0xe4, 0xd1, 0x3b, 0x59, 0x15, 0x50, 0x0f, 0xdd, 0x1f, 0xa3, 0x20, 0x71, 0xc4
    byte 0xc7, 0xd1, 0xf4, 0xc7, 0x33, 0xc0, 0x68, 0x03, 0x04, 0x22, 0xaa, 0x9a, 0xc3, 0xd4, 0x6c, 0x4e
    byte 0xd2, 0x82, 0x64, 0x46, 0x07, 0x9f, 0xaa, 0x09, 0x14, 0xc2, 0xd7, 0x05, 0xd9, 0x8b, 0x02, 0xa2
    byte 0xb5, 0x12, 0x9c, 0xd1, 0xde, 0x16, 0x4e, 0xb9, 0xcb, 0xd0, 0x83, 0xe8, 0xa2, 0x50, 0x3c, 0x4e

v242_nonce:
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x4a, 0x00, 0x00, 0x00, 0x00

v242_pt:
    byte "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."

v242_ct:
    byte 0x6e, 0x2e, 0x35, 0x9a, 0x25, 0x68, 0xf9, 0x80, 0x41, 0xba, 0x07, 0x28, 0xdd, 0x0d, 0x69, 0x81
    byte 0xe9, 0x7e, 0x7a, 0xec, 0x1d, 0x43, 0x60, 0xc2, 0x0a, 0x27, 0xaf, 0xcc, 0xfd, 0x9f, 0xae, 0x0b
    byte 0xf9, 0x1b, 0x65, 0xc5, 0x52, 0x47, 0x33, 0xab, 0x8f, 0x59, 0x3d, 0xab, 0xcd, 0x62, 0xb3, 0x57
    byte 0x16, 0x39, 0xd6, 0x24, 0xe6, 0x51, 0x52, 0xab, 0x8f, 0x53, 0x0c, 0x35, 0x9f, 0x08, 0x61, 0xd8
    byte 0x07, 0xca, 0x0d, 0xbf, 0x50, 0x0d, 0x6a, 0x61, 0x56, 0xa3, 0x8e, 0x08, 0x8a, 0x22, 0xb6, 0x5e
    byte 0x52, 0xbc, 0x51, 0x4d, 0x16, 0xcc, 0xf8, 0x06, 0x81, 0x8c, 0xe9, 0x1a, 0xb7, 0x79, 0x37, 0x36
    byte 0x5a, 0xf9, 0x0b, 0xbf, 0x74, 0xa3, 0x5b, 0xe6, 0xb4, 0x0b, 0x8e, 0xed, 0xf2, 0x78, 0x5e, 0x42
    byte 0x87, 0x4d

v252_key:
    byte 0x85, 0xd6, 0xbe, 0x78, 0x57, 0x55, 0x6d, 0x33, 0x7f, 0x44, 0x52, 0xfe, 0x42, 0xd5, 0x06, 0xa8
    byte 0x01, 0x03, 0x80, 0x8a, 0xfb, 0x0d, 0xb2, 0xfd, 0x4a, 0xbf, 0xf6, 0xaf, 0x41, 0x49, 0xf5, 0x1b

v252_msg:
    byte "Cryptographic Forum Research Group"

v252_tag:
    byte 0xa8, 0x06, 0x1d, 0xc1, 0x30, 0x51, 0x36, 0xc6, 0xc2, 0x2b, 0x8b, 0xaf, 0x0c, 0x01, 0x27, 0xa9

v282_key:
    byte 0x80, 0x81, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89, 0x8a, 0x8b, 0x8c, 0x8d, 0x8e, 0x8f
    byte 0x90, 0x91, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0x9b, 0x9c, 0x9d, 0x9e, 0x9f

v282_nonce:
    byte 0x07, 0x00, 0x00, 0x00, 0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47

v282_aad:
    byte 0x50, 0x51, 0x52, 0x53, 0xc0, 0xc1, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7

v282_ct:
    byte 0xd3, 0x1a, 0x8d, 0x34, 0x64, 0x8e, 0x60, 0xdb, 0x7b, 0x86, 0xaf, 0xbc, 0x53, 0xef, 0x7e, 0xc2
    byte 0xa4, 0xad, 0xed, 0x51, 0x29, 0x6e, 0x08, 0xfe, 0xa9, 0xe2, 0xb5, 0xa7, 0x36, 0xee, 0x62, 0xd6
    byte 0x3d, 0xbe, 0xa4, 0x5e, 0x8c, 0xa9, 0x67, 0x12, 0x82, 0xfa, 0xfb, 0x69, 0xda, 0x92, 0x72, 0x8b
    byte 0x1a, 0x71, 0xde, 0x0a, 0x9e, 0x06, 0x0b, 0x29, 0x05, 0xd6, 0xa5, 0xb6, 0x7e, 0xcd, 0x3b, 0x36
    byte 0x92, 0xdd, 0xbd, 0x7f, 0x2d, 0x77, 0x8b, 0x8c, 0x98, 0x03, 0xae, 0xe3, 0x28, 0x09, 0x1b, 0x58
    byte 0xfa, 0xb3, 0x24, 0xe4, 0xfa, 0xd6, 0x75, 0x94, 0x55, 0x85, 0x80, 0x8b, 0x48, 0x31, 0xd7, 0xbc
    byte 0x3f, 0xf4, 0xde, 0xf0, 0x8e, 0x4b, 0x7a, 0x9d, 0xe5, 0x76, 0xd2, 0x65, 0x86, 0xce, 0xc6, 0x4b
    byte 0x61, 0x16

v282_tag:
    byte 0x1a, 0xe1, 0x0b, 0x59, 0x4f, 0x09, 0xe2, 0x6a, 0x7e, 0x90, 0x2e, 0xcb, 0xd0, 0x60, 0x06, 0x91

align 0x1000
text_end:

rw_start:
out_buf:        fill 256, 0
ct_buf:         fill 256, 0
tag_buf:        fill 32, 0
aad_mut:        fill 32, 0
rng_guard_pre:  fill 16, 0
rng_buf:        fill 300, 0
rng_guard_post: fill 16, 0
file_end:
mem_end:
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/test_chacha20_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 W^X ELF64 runtime (RFC 8439 §2.3.2/§2.4.2/§2.5.2/§2.8.2 + tamper/zeroing + CSPRNG)"

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_chacha20_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 qemu-x86_64 W^X ELF64 runtime (RFC 8439 §2.3.2/§2.4.2/§2.5.2/§2.8.2 + tamper/zeroing + CSPRNG)"

echo "ALL TESTS PASSED!"
