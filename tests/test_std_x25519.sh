#!/usr/bin/env bash
# tests/test_std_x25519.sh — Dual-Arch (aapcs64 + sysv_x64) GF(2^255 - 19) & RFC 7748 X25519 Suite
set -euo pipefail

KYOGRE="${KYOGRE:-./kyogre}"
QEMU_X64="${QEMU_X64:-/usr/local/bin/qemu-x86_64}"
TMP=$(mktemp -d /tmp/opencode/kyogre_x25519_XXXXXX 2>/dev/null || mktemp -d /tmp/kyogre_x25519_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/fe25519.asm" as fe
import "std/crypto/x25519.asm" as x25519
EOF

for tgt in aapcs64 sysv_x64; do
    "$KYOGRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt"
done

# Layer 1 freestanding check: zero OS imports, zero svc/syscall instructions
for f in std/crypto/fe25519.asm std/crypto/x25519.asm; do
    if sed 's://.*::' "$f" | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b'; then
        echo "FAIL: $f contains OS dependency or syscall/svc"
        exit 1
    fi
done
echo "PASS: Layer 1 freestanding check (0 OS imports, 0 svc/syscall)"

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/crypto/fe25519.asm" as fe
import "std/crypto/x25519.asm" as x25519
emit fe.text
emit x25519.text
EOF

OUT=$("$KYOGRE" check --target sysv_x64,aapcs64 --contracts "$TMP/check_contracts.asm")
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
if [ "$PROVEN_TOTAL" -lt 40 ]; then
    echo "FAIL: expected >=40 PROVEN entries across both targets (got $PROVEN_TOTAL)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on sysv_x64 and aapcs64 ($PROVEN_TOTAL total proven, 0 violated, 0 unproven, 0 findings)"

echo "=== 3. Freestanding W^X ELF64 Runtime Verification (RFC 7748 + GF(2^255-19)) ==="
cat > "$TMP/test_x25519_rt.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/crypto/fe25519.asm" as fe
import "std/crypto/x25519.asm" as x25519

if_arch x86
    bits 64
end

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

contract exit_code
    inputs    abi.arg0
    clobbers  abi.syscall_clobbers
    noreturn
end

contract mem_eq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract mem_copy
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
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

align 16
_start:
    if_arch x86
        and rsp, -16
    end
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        let iter @ abi.s0
        frame save abi.lr, abi.s0, locals(fa: fe.Fe25519, fb: fe.Fe25519, fc: fe.Fe25519, fd: fe.Fe25519, tmp32: u8[32]), align 16

            // ---- Test 1: RFC 7748 §5.2 Vector 1 ----
            addr.near @a0, out_buf
            addr.near @a1, v1_scalar
            addr.near @a2, v1_u
            invoke x25519.x25519_scalarmult
            if rv ~= 1 then
                a0 = 1
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, v1_exp
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 2
                invoke exit_code
            end

            // ---- Test 2: RFC 7748 §5.2 Vector 2 ----
            addr.near @a0, out_buf
            addr.near @a1, v2_scalar
            addr.near @a2, v2_u
            invoke x25519.x25519_scalarmult
            if rv ~= 1 then
                a0 = 3
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, v2_exp
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 4
                invoke exit_code
            end

            // ---- Test 3: RFC 7748 §5.2 Iterated Vector (1 and 1,000 iterations) ----
            addr.near @a0, iter_k
            addr.near @a1, base_9
            a2 = 32
            invoke mem_copy
            addr.near @a0, iter_u
            addr.near @a1, base_9
            a2 = 32
            invoke mem_copy

            // Iteration 1
            addr.near @a0, out_buf
            addr.near @a1, iter_k
            addr.near @a2, iter_u
            invoke x25519.x25519_scalarmult
            if rv ~= 1 then
                a0 = 5
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, iter1_exp
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 6
                invoke exit_code
            end
            // u = old k; k = out_buf
            addr.near @a0, iter_u
            addr.near @a1, iter_k
            a2 = 32
            invoke mem_copy
            addr.near @a0, iter_k
            addr.near @a1, out_buf
            a2 = 32
            invoke mem_copy

            // Iterations 2..1000 (999 more)
            iter = 999
            while iter ~= 0 do
                addr.near @a0, out_buf
                addr.near @a1, iter_k
                addr.near @a2, iter_u
                invoke x25519.x25519_scalarmult
                if rv ~= 1 then
                    a0 = 7
                    invoke exit_code
                end
                addr.near @a0, iter_u
                addr.near @a1, iter_k
                a2 = 32
                invoke mem_copy
                addr.near @a0, iter_k
                addr.near @a1, out_buf
                a2 = 32
                invoke mem_copy
                iter -= 1
            end

            addr.near @a0, iter_k
            addr.near @a1, iter1000_exp
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 8
                invoke exit_code
            end

            // ---- Test 4: RFC 7748 §6.1 Alice & Bob ECDH ----
            // Alice public key
            addr.near @a0, alice_pub
            addr.near @a1, alice_priv
            invoke x25519.x25519_base
            if rv ~= 1 then
                a0 = 9
                invoke exit_code
            end
            addr.near @a0, alice_pub
            addr.near @a1, alice_pub_exp
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 10
                invoke exit_code
            end

            // Bob public key
            addr.near @a0, bob_pub
            addr.near @a1, bob_priv
            invoke x25519.x25519_base
            if rv ~= 1 then
                a0 = 11
                invoke exit_code
            end
            addr.near @a0, bob_pub
            addr.near @a1, bob_pub_exp
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 12
                invoke exit_code
            end

            // Shared secret: Alice(alice_priv, bob_pub)
            addr.near @a0, out_buf
            addr.near @a1, alice_priv
            addr.near @a2, bob_pub
            invoke x25519.x25519_scalarmult
            if rv ~= 1 then
                a0 = 13
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, shared_exp
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 14
                invoke exit_code
            end

            // Shared secret: Bob(bob_priv, alice_pub)
            addr.near @a0, out_buf
            addr.near @a1, bob_priv
            addr.near @a2, alice_pub
            invoke x25519.x25519_scalarmult
            if rv ~= 1 then
                a0 = 15
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, shared_exp
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 16
                invoke exit_code
            end

            // ---- Test 5: Low-order points (u = 0 and u = 1) return ok = 0 ----
            addr.near @a0, out_buf
            addr.near @a1, alice_priv
            addr.near @a2, low_order_0
            invoke x25519.x25519_scalarmult
            if rv ~= 0 then
                a0 = 17
                invoke exit_code
            end

            addr.near @a0, out_buf
            addr.near @a1, alice_priv
            addr.near @a2, low_order_1
            invoke x25519.x25519_scalarmult
            if rv ~= 0 then
                a0 = 18
                invoke exit_code
            end

            // ---- Test 6: fe_invert sanity (a * fe_invert(a) == 1) ----
            addr_stack @a0, frame.fa
            addr.near @a1, v1_u
            invoke fe.fe_frombytes

            addr_stack @a0, frame.fb
            addr_stack @a1, frame.fa
            invoke fe.fe_invert

            addr_stack @a0, frame.fc
            addr_stack @a1, frame.fa
            addr_stack @a2, frame.fb
            invoke fe.fe_mul

            addr_stack @a0, frame.tmp32
            addr_stack @a1, frame.fc
            invoke fe.fe_tobytes

            addr_stack @a0, frame.tmp32
            addr.near @a1, low_order_1
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 19
                invoke exit_code
            end

            // ---- Test 7: fe_pow22523 sanity (y = a^((p-5)/8) => y^8 * a^4 == 1) ----
            addr_stack @a0, frame.fb
            addr_stack @a1, frame.fa
            invoke fe.fe_pow22523

            // fb = y^8 (3 squarings)
            addr_stack @a0, frame.fb
            addr_stack @a1, frame.fb
            invoke fe.fe_sq
            addr_stack @a0, frame.fb
            addr_stack @a1, frame.fb
            invoke fe.fe_sq
            addr_stack @a0, frame.fb
            addr_stack @a1, frame.fb
            invoke fe.fe_sq

            // fc = a^4 (2 squarings)
            addr_stack @a0, frame.fc
            addr_stack @a1, frame.fa
            invoke fe.fe_sq
            addr_stack @a0, frame.fc
            addr_stack @a1, frame.fc
            invoke fe.fe_sq

            // fd = y^8 * a^4 == a^(p-1) == 1
            addr_stack @a0, frame.fd
            addr_stack @a1, frame.fb
            addr_stack @a2, frame.fc
            invoke fe.fe_mul

            addr_stack @a0, frame.tmp32
            addr_stack @a1, frame.fd
            invoke fe.fe_tobytes

            addr_stack @a0, frame.tmp32
            addr.near @a1, low_order_1
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 20
                invoke exit_code
            end

            // ---- Test 8: fe_iszero, fe_isnegative, fe_neg, fe_cmov, canonical p == 0 ----
            // Load p = 2^255 - 19 -> fe_iszero must return 1!
            addr_stack @a0, frame.fa
            addr.near @a1, field_p_bytes
            invoke fe.fe_frombytes
            addr_stack @a0, frame.fa
            invoke fe.fe_iszero
            if rv ~= 1 then
                a0 = 21
                invoke exit_code
            end

            // fe_one -> iszero == 0, isnegative == 1; fe_neg(1) = p-1 (even) -> isnegative == 0
            addr_stack @a0, frame.fa
            invoke fe.fe_one
            addr_stack @a0, frame.fa
            invoke fe.fe_iszero
            if rv ~= 0 then
                a0 = 22
                invoke exit_code
            end
            addr_stack @a0, frame.fa
            invoke fe.fe_isnegative
            if rv ~= 1 then
                a0 = 23
                invoke exit_code
            end
            addr_stack @a0, frame.fb
            addr_stack @a1, frame.fa
            invoke fe.fe_neg
            addr_stack @a0, frame.fb
            invoke fe.fe_isnegative
            if rv ~= 0 then
                a0 = 24
                invoke exit_code
            end
            // fa + fb == 0
            addr_stack @a0, frame.fc
            addr_stack @a1, frame.fa
            addr_stack @a2, frame.fb
            invoke fe.fe_add
            addr_stack @a0, frame.fc
            invoke fe.fe_iszero
            if rv ~= 1 then
                a0 = 25
                invoke exit_code
            end

            // fe_cmov: cond=0 keeps dst (0), cond=1 moves src (1)
            addr_stack @a0, frame.fc
            addr_stack @a1, frame.fa
            a2 = 0
            invoke fe.fe_cmov
            addr_stack @a0, frame.fc
            invoke fe.fe_iszero
            if rv ~= 1 then
                a0 = 26
                invoke exit_code
            end
            addr_stack @a0, frame.fc
            addr_stack @a1, frame.fa
            a2 = 1
            invoke fe.fe_cmov
            addr_stack @a0, frame.fc
            invoke fe.fe_iszero
            if rv ~= 0 then
                a0 = 27
                invoke exit_code
            end

            a0 = 0
            invoke exit_code
        end
    end

emit fe.text
emit x25519.text

// ---- Read-only RFC 7748 Test Vectors ----
align 16
v1_scalar:
    byte 0xa5, 0x46, 0xe3, 0x6b, 0xf0, 0x52, 0x7c, 0x9d
    byte 0x3b, 0x16, 0x15, 0x4b, 0x82, 0x46, 0x5e, 0xdd
    byte 0x62, 0x14, 0x4c, 0x0a, 0xc1, 0xfc, 0x5a, 0x18
    byte 0x50, 0x6a, 0x22, 0x44, 0xba, 0x44, 0x9a, 0xc4

v1_u:
    byte 0xe6, 0xdb, 0x68, 0x67, 0x58, 0x30, 0x30, 0xdb
    byte 0x35, 0x94, 0xc1, 0xa4, 0x24, 0xb1, 0x5f, 0x7c
    byte 0x72, 0x66, 0x24, 0xec, 0x26, 0xb3, 0x35, 0x3b
    byte 0x10, 0xa9, 0x03, 0xa6, 0xd0, 0xab, 0x1c, 0x4c

v1_exp:
    byte 0xc3, 0xda, 0x55, 0x37, 0x9d, 0xe9, 0xc6, 0x90
    byte 0x8e, 0x94, 0xea, 0x4d, 0xf2, 0x8d, 0x08, 0x4f
    byte 0x32, 0xec, 0xcf, 0x03, 0x49, 0x1c, 0x71, 0xf7
    byte 0x54, 0xb4, 0x07, 0x55, 0x77, 0xa2, 0x85, 0x52

v2_scalar:
    byte 0x4b, 0x66, 0xe9, 0xd4, 0xd1, 0xb4, 0x67, 0x3c
    byte 0x5a, 0xd2, 0x26, 0x91, 0x95, 0x7d, 0x6a, 0xf5
    byte 0xc1, 0x1b, 0x64, 0x21, 0xe0, 0xea, 0x01, 0xd4
    byte 0x2c, 0xa4, 0x16, 0x9e, 0x79, 0x18, 0xba, 0x0d

v2_u:
    byte 0xe5, 0x21, 0x0f, 0x12, 0x78, 0x68, 0x11, 0xd3
    byte 0xf4, 0xb7, 0x95, 0x9d, 0x05, 0x38, 0xae, 0x2c
    byte 0x31, 0xdb, 0xe7, 0x10, 0x6f, 0xc0, 0x3c, 0x3e
    byte 0xfc, 0x4c, 0xd5, 0x49, 0xc7, 0x15, 0xa4, 0x93

v2_exp:
    byte 0x95, 0xcb, 0xde, 0x94, 0x76, 0xe8, 0x90, 0x7d
    byte 0x7a, 0xad, 0xe4, 0x5c, 0xb4, 0xb8, 0x73, 0xf8
    byte 0x8b, 0x59, 0x5a, 0x68, 0x79, 0x9f, 0xa1, 0x52
    byte 0xe6, 0xf8, 0xf7, 0x64, 0x7a, 0xac, 0x79, 0x57

base_9:
    byte 0x09, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00

iter1_exp:
    byte 0x42, 0x2c, 0x8e, 0x7a, 0x62, 0x27, 0xd7, 0xbc
    byte 0xa1, 0x35, 0x0b, 0x3e, 0x2b, 0xb7, 0x27, 0x9f
    byte 0x78, 0x97, 0xb8, 0x7b, 0xb6, 0x85, 0x4b, 0x78
    byte 0x3c, 0x60, 0xe8, 0x03, 0x11, 0xae, 0x30, 0x79

iter1000_exp:
    byte 0x68, 0x4c, 0xf5, 0x9b, 0xa8, 0x33, 0x09, 0x55
    byte 0x28, 0x00, 0xef, 0x56, 0x6f, 0x2f, 0x4d, 0x3c
    byte 0x1c, 0x38, 0x87, 0xc4, 0x93, 0x60, 0xe3, 0x87
    byte 0x5f, 0x2e, 0xb9, 0x4d, 0x99, 0x53, 0x2c, 0x51

alice_priv:
    byte 0x77, 0x07, 0x6d, 0x0a, 0x73, 0x18, 0xa5, 0x7d
    byte 0x3c, 0x16, 0xc1, 0x72, 0x51, 0xb2, 0x66, 0x45
    byte 0xdf, 0x4c, 0x2f, 0x87, 0xeb, 0xc0, 0x99, 0x2a
    byte 0xb1, 0x77, 0xfb, 0xa5, 0x1d, 0xb9, 0x2c, 0x2a

alice_pub_exp:
    byte 0x85, 0x20, 0xf0, 0x09, 0x89, 0x30, 0xa7, 0x54
    byte 0x74, 0x8b, 0x7d, 0xdc, 0xb4, 0x3e, 0xf7, 0x5a
    byte 0x0d, 0xbf, 0x3a, 0x0d, 0x26, 0x38, 0x1a, 0xf4
    byte 0xeb, 0xa4, 0xa9, 0x8e, 0xaa, 0x9b, 0x4e, 0x6a

bob_priv:
    byte 0x5d, 0xab, 0x08, 0x7e, 0x62, 0x4a, 0x8a, 0x4b
    byte 0x79, 0xe1, 0x7f, 0x8b, 0x83, 0x80, 0x0e, 0xe6
    byte 0x6f, 0x3b, 0xb1, 0x29, 0x26, 0x18, 0xb6, 0xfd
    byte 0x1c, 0x2f, 0x8b, 0x27, 0xff, 0x88, 0xe0, 0xeb

bob_pub_exp:
    byte 0xde, 0x9e, 0xdb, 0x7d, 0x7b, 0x7d, 0xc1, 0xb4
    byte 0xd3, 0x5b, 0x61, 0xc2, 0xec, 0xe4, 0x35, 0x37
    byte 0x3f, 0x83, 0x43, 0xc8, 0x5b, 0x78, 0x67, 0x4d
    byte 0xad, 0xfc, 0x7e, 0x14, 0x6f, 0x88, 0x2b, 0x4f

shared_exp:
    byte 0x4a, 0x5d, 0x9d, 0x5b, 0xa4, 0xce, 0x2d, 0xe1
    byte 0x72, 0x8e, 0x3b, 0xf4, 0x80, 0x35, 0x0f, 0x25
    byte 0xe0, 0x7e, 0x21, 0xc9, 0x47, 0xd1, 0x9e, 0x33
    byte 0x76, 0xf0, 0x9b, 0x3c, 0x1e, 0x16, 0x17, 0x42

low_order_0:
    fill 32, 0

low_order_1:
    byte 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00

// p = 2^255 - 19 = 0x7fffffff...ffffffed (little-endian)
field_p_bytes:
    byte 0xed, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
    byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
    byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
    byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x7f

align 0x1000
text_end:

rw_start:
out_buf:    fill 32, 0
iter_k:     fill 32, 0
iter_u:     fill 32, 0
alice_pub:  fill 32, 0
bob_pub:    fill 32, 0
file_end:
mem_end:
EOF

"$KYOGRE" build --target aapcs64 "$TMP/test_x25519_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
"$TMP/test_a64"
echo "PASS: aapcs64 native W^X ELF64 runtime (RFC 7748 §5.2 V1/V2/1+1000-iter + §6.1 ECDH + low-order + fe25519)"

"$KYOGRE" build --target sysv_x64 "$TMP/test_x25519_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
"$QEMU_X64" "$TMP/test_x64"
echo "PASS: sysv_x64 qemu-x86_64 W^X ELF64 runtime (RFC 7748 §5.2 V1/V2/1+1000-iter + §6.1 ECDH + low-order + fe25519)"

echo "ALL TESTS PASSED!"
