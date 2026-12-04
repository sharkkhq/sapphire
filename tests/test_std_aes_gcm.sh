#!/usr/bin/env bash
# tests/test_std_aes_gcm.sh — Dual-Arch (aapcs64 + sysv_x64) FIPS 197 AES-128/256 & NIST SP 800-38D GCM AEAD Suite
set -euo pipefail

KYOGRE="${KYOGRE:-./kyogre}"
QEMU_X64="${QEMU_X64:-/usr/local/bin/qemu-x86_64}"
TMP=$(mktemp -d /tmp/opencode/kyogre_aes_gcm_XXXXXX 2>/dev/null || mktemp -d /tmp/kyogre_aes_gcm_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/aes_gcm.asm" as aes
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

# Layer 1 freestanding check: 0 OS imports, 0 svc/syscall instructions
if grep -qE '^\s*import\b' std/crypto/aes_gcm.asm; then
    echo "FAIL: std/crypto/aes_gcm.asm has import statements (must be Layer 1 freestanding)"
    exit 1
fi
if grep -qE '^\s*(svc|syscall)\b' std/crypto/aes_gcm.asm; then
    echo "FAIL: std/crypto/aes_gcm.asm contains svc/syscall instructions"
    exit 1
fi
echo "PASS: Layer 1 freestanding (0 imports, 0 svc/syscall)"

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/crypto/aes_gcm.asm" as aes
emit aes.text
emit aes.rodata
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
if [ "$PROVEN_TOTAL" -lt 28 ]; then
    echo "FAIL: expected >=28 PROVEN entries across both targets (got $PROVEN_TOTAL)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on sysv_x64 and aapcs64 ($PROVEN_TOTAL total proven, 0 violated, 0 unproven, 0 findings)"

echo "=== 3. Python Reference Cross-Check of FIPS 197 & NIST SP 800-38D Test Vectors ==="
python3 - <<'PY'
import ctypes, ctypes.util

lib = ctypes.CDLL(ctypes.util.find_library("crypto") or "libcrypto.so.3")
lib.EVP_CIPHER_CTX_new.restype = ctypes.c_void_p
lib.EVP_CIPHER_CTX_free.argtypes = [ctypes.c_void_p]
lib.EVP_aes_128_ecb.restype = ctypes.c_void_p
lib.EVP_aes_256_ecb.restype = ctypes.c_void_p
lib.EVP_aes_128_gcm.restype = ctypes.c_void_p
lib.EVP_aes_256_gcm.restype = ctypes.c_void_p
lib.EVP_EncryptInit_ex.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
lib.EVP_EncryptUpdate.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.POINTER(ctypes.c_int), ctypes.c_char_p, ctypes.c_int]
lib.EVP_EncryptFinal_ex.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.POINTER(ctypes.c_int)]
lib.EVP_CIPHER_CTX_set_padding.argtypes = [ctypes.c_void_p, ctypes.c_int]
lib.EVP_CIPHER_CTX_ctrl.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_void_p]

def aes_ecb(key, pt):
    ctx = lib.EVP_CIPHER_CTX_new()
    cipher = lib.EVP_aes_128_ecb() if len(key) == 16 else lib.EVP_aes_256_ecb()
    assert lib.EVP_EncryptInit_ex(ctx, cipher, None, key, None) == 1
    lib.EVP_CIPHER_CTX_set_padding(ctx, 0)
    out = ctypes.create_string_buffer(len(pt) + 16)
    n = ctypes.c_int()
    assert lib.EVP_EncryptUpdate(ctx, out, ctypes.byref(n), pt, len(pt)) == 1
    lib.EVP_CIPHER_CTX_free(ctx)
    return out.raw[:n.value]

def aes_gcm(key, iv, aad, pt):
    ctx = lib.EVP_CIPHER_CTX_new()
    cipher = lib.EVP_aes_128_gcm() if len(key) == 16 else lib.EVP_aes_256_gcm()
    assert lib.EVP_EncryptInit_ex(ctx, cipher, None, None, None) == 1
    assert lib.EVP_CIPHER_CTX_ctrl(ctx, 0x9, len(iv), None) == 1
    assert lib.EVP_EncryptInit_ex(ctx, None, None, key, iv) == 1
    n = ctypes.c_int()
    if aad:
        assert lib.EVP_EncryptUpdate(ctx, None, ctypes.byref(n), aad, len(aad)) == 1
    out = ctypes.create_string_buffer(len(pt) + 16)
    n2 = ctypes.c_int()
    if pt:
        assert lib.EVP_EncryptUpdate(ctx, out, ctypes.byref(n2), pt, len(pt)) == 1
    n3 = ctypes.c_int()
    assert lib.EVP_EncryptFinal_ex(ctx, out, ctypes.byref(n3)) == 1
    tag = ctypes.create_string_buffer(16)
    assert lib.EVP_CIPHER_CTX_ctrl(ctx, 0x10, 16, tag) == 1
    lib.EVP_CIPHER_CTX_free(ctx)
    return out.raw[:n2.value], tag.raw

k128 = bytes.fromhex("000102030405060708090a0b0c0d0e0f")
k256 = bytes.fromhex("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")
pt_blk = bytes.fromhex("00112233445566778899aabbccddeeff")
assert aes_ecb(k128, pt_blk).hex() == "69c4e0d86a7b0430d8cdb78070b4c55a"
assert aes_ecb(k256, pt_blk).hex() == "8ea2b7ca516745bfeafc49904b496089"

k3 = bytes.fromhex("feffe9928665731c6d6a8f9467308308")
k15 = k3 + k3
iv3 = bytes.fromhex("cafebabefacedbaddecaf888")
pt3 = bytes.fromhex("d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b391aafd255")
pt4 = pt3[:60]
aad4 = bytes.fromhex("feedfacedeadbeeffeedfacedeadbeefabaddad2")

assert aes_gcm(bytes(16), bytes(12), b"", b"") == (b"", bytes.fromhex("58e2fccefa7e3061367f1d57a4e7455a"))
assert aes_gcm(bytes(16), bytes(12), b"", bytes(16)) == (bytes.fromhex("0388dace60b6a392f328c2b971b2fe78"), bytes.fromhex("ab6e47d42cec13bdf53a67b21257bddf"))
assert aes_gcm(k3, iv3, b"", pt3) == (
    bytes.fromhex("42831ec2217774244b7221b784d0d49ce3aa212f2c02a4e035c17e2329aca12e21d514b25466931c7d8f6a5aac84aa051ba30b396a0aac973d58e091473f5985"),
    bytes.fromhex("4d5c2af327cd64a62cf35abd2ba6fab4"),
)
assert aes_gcm(k3, iv3, aad4, pt4) == (
    bytes.fromhex("42831ec2217774244b7221b784d0d49ce3aa212f2c02a4e035c17e2329aca12e21d514b25466931c7d8f6a5aac84aa051ba30b396a0aac973d58e091"),
    bytes.fromhex("5bc94fbc3221a5db94fae95ae7121a47"),
)
assert aes_gcm(bytes(32), bytes(12), b"", b"") == (b"", bytes.fromhex("530f8afbc74536b9a963b4f1c4cb738b"))
assert aes_gcm(bytes(32), bytes(12), b"", bytes(16)) == (bytes.fromhex("cea7403d4d606b6e074ec5d3baf39d18"), bytes.fromhex("d0d1c8a799996bf0265b98b5d48ab919"))
assert aes_gcm(k15, iv3, b"", pt3) == (
    bytes.fromhex("522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662898015ad"),
    bytes.fromhex("b094dac5d93471bdec1a502270e3cc6c"),
)
assert aes_gcm(k15, iv3, aad4, pt4) == (
    bytes.fromhex("522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662"),
    bytes.fromhex("76fc6ece0f4e1768cddf8853bb2d551b"),
)
print("PASS: Python/OpenSSL reference cross-checked all 10 FIPS 197 + NIST SP 800-38D vectors")
PY

echo "=== 4. Freestanding W^X ELF64 Runtime Verification (FIPS 197 + NIST SP 800-38D) ==="
cat > "$TMP/test_aes_gcm_rt.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/crypto/aes_gcm.asm" as aes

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

contract mem_fill
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg3, flags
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
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let ap_ptr @ abi.s0, ctx_ptr @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(ap: aes.AesGcmParams, ctx: aes.AesCtx), align 16
            addr_stack @ap_ptr, frame.ap
            addr_stack @ctx_ptr, frame.ctx

            // ================================================================
            // Test 1: FIPS 197 Appendix C.1 (AES-128 block cipher, out-of-place & in-place)
            // ================================================================
            a0 = ctx_ptr
            addr.near @a1, fips_k128
            invoke aes.aes128_init

            a0 = ctx_ptr
            addr.near @a1, fips_pt
            addr.near @a2, out_buf
            invoke aes.aes_encrypt_block

            addr.near @a0, out_buf
            addr.near @a1, fips_c1_exp
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 1
                invoke exit_code
            end

            // In-place (in16 == out16)
            addr.near @a0, out_buf
            addr.near @a1, fips_pt
            a2 = 16
            invoke mem_copy
            a0 = ctx_ptr
            addr.near @a1, out_buf
            addr.near @a2, out_buf
            invoke aes.aes_encrypt_block
            addr.near @a0, out_buf
            addr.near @a1, fips_c1_exp
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 2
                invoke exit_code
            end

            // ================================================================
            // Test 2: FIPS 197 Appendix C.3 (AES-256 block cipher, out-of-place & in-place)
            // ================================================================
            a0 = ctx_ptr
            addr.near @a1, fips_k256
            invoke aes.aes256_init

            a0 = ctx_ptr
            addr.near @a1, fips_pt
            addr.near @a2, out_buf
            invoke aes.aes_encrypt_block

            addr.near @a0, out_buf
            addr.near @a1, fips_c3_exp
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 3
                invoke exit_code
            end

            addr.near @a0, out_buf
            addr.near @a1, fips_pt
            a2 = 16
            invoke mem_copy
            a0 = ctx_ptr
            addr.near @a1, out_buf
            addr.near @a2, out_buf
            invoke aes.aes_encrypt_block
            addr.near @a0, out_buf
            addr.near @a1, fips_c3_exp
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 4
                invoke exit_code
            end

            // ================================================================
            // Test 3: NIST SP 800-38D AES-128-GCM Test Case 1 (empty PT & AAD)
            // ================================================================
            addr.near @t0, zero32
            mem64[ap_ptr + aes.AesGcmParams.key] = t0
            mem64[ap_ptr + aes.AesGcmParams.nonce] = t0
            mem64[ap_ptr + aes.AesGcmParams.aad] = t0
            t0 = 0
            mem64[ap_ptr + aes.AesGcmParams.aad_len] = t0
            addr.near @t0, zero32
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            addr.near @t0, ct_buf
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            t0 = 0
            mem64[ap_ptr + aes.AesGcmParams.len] = t0
            addr.near @t0, tag_buf
            mem64[ap_ptr + aes.AesGcmParams.tag] = t0

            a0 = ap_ptr
            invoke aes.aes128_gcm_seal
            if rv ~= 1 then
                a0 = 5
                invoke exit_code
            end
            addr.near @a0, tag_buf
            addr.near @a1, tc1_tag
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 6
                invoke exit_code
            end
            a0 = ap_ptr
            invoke aes.aes128_gcm_open
            if rv ~= 1 then
                a0 = 7
                invoke exit_code
            end

            // ================================================================
            // Test 4: NIST SP 800-38D AES-128-GCM Test Case 2 (16B PT, empty AAD)
            // ================================================================
            addr.near @t0, zero32
            mem64[ap_ptr + aes.AesGcmParams.key] = t0
            mem64[ap_ptr + aes.AesGcmParams.nonce] = t0
            mem64[ap_ptr + aes.AesGcmParams.aad] = t0
            t0 = 0
            mem64[ap_ptr + aes.AesGcmParams.aad_len] = t0
            addr.near @t0, zero32
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            addr.near @t0, ct_buf
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            t0 = 16
            mem64[ap_ptr + aes.AesGcmParams.len] = t0
            addr.near @t0, tag_buf
            mem64[ap_ptr + aes.AesGcmParams.tag] = t0

            a0 = ap_ptr
            invoke aes.aes128_gcm_seal
            if rv ~= 1 then
                a0 = 8
                invoke exit_code
            end
            addr.near @a0, ct_buf
            addr.near @a1, tc2_ct
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 9
                invoke exit_code
            end
            addr.near @a0, tag_buf
            addr.near @a1, tc2_tag
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 10
                invoke exit_code
            end
            addr.near @t0, ct_buf
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            addr.near @t0, out_buf
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            a0 = ap_ptr
            invoke aes.aes128_gcm_open
            if rv ~= 1 then
                a0 = 11
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, zero32
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 12
                invoke exit_code
            end

            // ================================================================
            // Test 5: NIST SP 800-38D AES-128-GCM Test Case 3 (64B PT, empty AAD)
            // ================================================================
            addr.near @t0, tc3_key
            mem64[ap_ptr + aes.AesGcmParams.key] = t0
            addr.near @t0, tc3_iv
            mem64[ap_ptr + aes.AesGcmParams.nonce] = t0
            addr.near @t0, zero32
            mem64[ap_ptr + aes.AesGcmParams.aad] = t0
            t0 = 0
            mem64[ap_ptr + aes.AesGcmParams.aad_len] = t0
            addr.near @t0, tc3_pt
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            addr.near @t0, ct_buf
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            t0 = 64
            mem64[ap_ptr + aes.AesGcmParams.len] = t0
            addr.near @t0, tag_buf
            mem64[ap_ptr + aes.AesGcmParams.tag] = t0

            a0 = ap_ptr
            invoke aes.aes128_gcm_seal
            if rv ~= 1 then
                a0 = 13
                invoke exit_code
            end
            addr.near @a0, ct_buf
            addr.near @a1, tc3_ct
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 14
                invoke exit_code
            end
            addr.near @a0, tag_buf
            addr.near @a1, tc3_tag
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 15
                invoke exit_code
            end
            addr.near @t0, ct_buf
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            addr.near @t0, out_buf
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            a0 = ap_ptr
            invoke aes.aes128_gcm_open
            if rv ~= 1 then
                a0 = 16
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, tc3_pt
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 17
                invoke exit_code
            end

            // ================================================================
            // Test 6: NIST SP 800-38D AES-128-GCM Test Case 4 (60B PT + 20B AAD)
            //         + In-place (src == dst) seal + open round-trip
            // ================================================================
            addr.near @t0, tc3_key
            mem64[ap_ptr + aes.AesGcmParams.key] = t0
            addr.near @t0, tc3_iv
            mem64[ap_ptr + aes.AesGcmParams.nonce] = t0
            addr.near @t0, tc4_aad
            mem64[ap_ptr + aes.AesGcmParams.aad] = t0
            t0 = 20
            mem64[ap_ptr + aes.AesGcmParams.aad_len] = t0
            addr.near @t0, tc3_pt
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            addr.near @t0, ct_buf
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            t0 = 60
            mem64[ap_ptr + aes.AesGcmParams.len] = t0
            addr.near @t0, tag_buf
            mem64[ap_ptr + aes.AesGcmParams.tag] = t0

            a0 = ap_ptr
            invoke aes.aes128_gcm_seal
            if rv ~= 1 then
                a0 = 18
                invoke exit_code
            end
            addr.near @a0, ct_buf
            addr.near @a1, tc3_ct
            a2 = 60
            invoke mem_eq
            if rv ~= 1 then
                a0 = 19
                invoke exit_code
            end
            addr.near @a0, tag_buf
            addr.near @a1, tc4_tag
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 20
                invoke exit_code
            end

            // In-place seal + open (src == dst == out_buf)
            addr.near @a0, out_buf
            addr.near @a1, tc3_pt
            a2 = 60
            invoke mem_copy
            addr.near @t0, out_buf
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            a0 = ap_ptr
            invoke aes.aes128_gcm_seal
            if rv ~= 1 then
                a0 = 21
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, tc3_ct
            a2 = 60
            invoke mem_eq
            if rv ~= 1 then
                a0 = 22
                invoke exit_code
            end
            a0 = ap_ptr
            invoke aes.aes128_gcm_open
            if rv ~= 1 then
                a0 = 23
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, tc3_pt
            a2 = 60
            invoke mem_eq
            if rv ~= 1 then
                a0 = 24
                invoke exit_code
            end

            // ================================================================
            // Test 7: Tamper tests on AES-128-GCM TC4 (CT, AAD, Tag) -> 0 & zero dst
            // ================================================================
            // 7a: Tampered ciphertext bit
            addr.near @a0, out_buf
            a1 = 0xaa
            a2 = 60
            invoke mem_fill
            addr.near @t0, ct_buf
            t1 = mem8[t0 + 29]
            t1 ~= 0x04
            mem8[t0 + 29] = t1
            addr.near @t0, ct_buf
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            addr.near @t0, out_buf
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            a0 = ap_ptr
            invoke aes.aes128_gcm_open
            if rv ~= 0 then
                a0 = 25
                invoke exit_code
            end
            addr.near @a0, out_buf
            a1 = 0
            a2 = 60
            invoke mem_all_eq
            if rv ~= 1 then
                a0 = 26
                invoke exit_code
            end
            // Restore ct_buf[29]
            addr.near @t0, ct_buf
            t1 = mem8[t0 + 29]
            t1 ~= 0x04
            mem8[t0 + 29] = t1

            // 7b: Tampered AAD bit
            addr.near @a0, aad_mut
            addr.near @a1, tc4_aad
            a2 = 20
            invoke mem_copy
            addr.near @t0, aad_mut
            t1 = mem8[t0 + 19]
            t1 ~= 0x01
            mem8[t0 + 19] = t1
            addr.near @a0, out_buf
            a1 = 0xaa
            a2 = 60
            invoke mem_fill
            addr.near @t0, aad_mut
            mem64[ap_ptr + aes.AesGcmParams.aad] = t0
            a0 = ap_ptr
            invoke aes.aes128_gcm_open
            if rv ~= 0 then
                a0 = 27
                invoke exit_code
            end
            addr.near @a0, out_buf
            a1 = 0
            a2 = 60
            invoke mem_all_eq
            if rv ~= 1 then
                a0 = 28
                invoke exit_code
            end
            // Restore AAD pointer
            addr.near @t0, tc4_aad
            mem64[ap_ptr + aes.AesGcmParams.aad] = t0

            // 7c: Tampered tag bit
            addr.near @t0, tag_buf
            t1 = mem8[t0 + 0]
            t1 ~= 0x80
            mem8[t0 + 0] = t1
            addr.near @a0, out_buf
            a1 = 0xaa
            a2 = 60
            invoke mem_fill
            a0 = ap_ptr
            invoke aes.aes128_gcm_open
            if rv ~= 0 then
                a0 = 29
                invoke exit_code
            end
            addr.near @a0, out_buf
            a1 = 0
            a2 = 60
            invoke mem_all_eq
            if rv ~= 1 then
                a0 = 30
                invoke exit_code
            end

            // ================================================================
            // Test 8: NIST SP 800-38D AES-256-GCM Test Case 13 (empty PT & AAD)
            // ================================================================
            addr.near @t0, zero32
            mem64[ap_ptr + aes.AesGcmParams.key] = t0
            mem64[ap_ptr + aes.AesGcmParams.nonce] = t0
            mem64[ap_ptr + aes.AesGcmParams.aad] = t0
            t0 = 0
            mem64[ap_ptr + aes.AesGcmParams.aad_len] = t0
            addr.near @t0, zero32
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            addr.near @t0, ct_buf
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            t0 = 0
            mem64[ap_ptr + aes.AesGcmParams.len] = t0
            addr.near @t0, tag_buf
            mem64[ap_ptr + aes.AesGcmParams.tag] = t0

            a0 = ap_ptr
            invoke aes.aes256_gcm_seal
            if rv ~= 1 then
                a0 = 31
                invoke exit_code
            end
            addr.near @a0, tag_buf
            addr.near @a1, tc13_tag
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 32
                invoke exit_code
            end
            a0 = ap_ptr
            invoke aes.aes256_gcm_open
            if rv ~= 1 then
                a0 = 33
                invoke exit_code
            end

            // ================================================================
            // Test 9: NIST SP 800-38D AES-256-GCM Test Case 14 (16B PT, empty AAD)
            // ================================================================
            t0 = 16
            mem64[ap_ptr + aes.AesGcmParams.len] = t0
            a0 = ap_ptr
            invoke aes.aes256_gcm_seal
            if rv ~= 1 then
                a0 = 34
                invoke exit_code
            end
            addr.near @a0, ct_buf
            addr.near @a1, tc14_ct
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 35
                invoke exit_code
            end
            addr.near @a0, tag_buf
            addr.near @a1, tc14_tag
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 36
                invoke exit_code
            end
            addr.near @t0, ct_buf
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            addr.near @t0, out_buf
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            a0 = ap_ptr
            invoke aes.aes256_gcm_open
            if rv ~= 1 then
                a0 = 37
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, zero32
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 38
                invoke exit_code
            end

            // ================================================================
            // Test 10: NIST SP 800-38D AES-256-GCM Test Case 15 (64B PT, empty AAD)
            // ================================================================
            addr.near @t0, tc15_key
            mem64[ap_ptr + aes.AesGcmParams.key] = t0
            addr.near @t0, tc3_iv
            mem64[ap_ptr + aes.AesGcmParams.nonce] = t0
            addr.near @t0, zero32
            mem64[ap_ptr + aes.AesGcmParams.aad] = t0
            t0 = 0
            mem64[ap_ptr + aes.AesGcmParams.aad_len] = t0
            addr.near @t0, tc3_pt
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            addr.near @t0, ct_buf
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            t0 = 64
            mem64[ap_ptr + aes.AesGcmParams.len] = t0
            addr.near @t0, tag_buf
            mem64[ap_ptr + aes.AesGcmParams.tag] = t0

            a0 = ap_ptr
            invoke aes.aes256_gcm_seal
            if rv ~= 1 then
                a0 = 39
                invoke exit_code
            end
            addr.near @a0, ct_buf
            addr.near @a1, tc15_ct
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 40
                invoke exit_code
            end
            addr.near @a0, tag_buf
            addr.near @a1, tc15_tag
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 41
                invoke exit_code
            end
            addr.near @t0, ct_buf
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            addr.near @t0, out_buf
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            a0 = ap_ptr
            invoke aes.aes256_gcm_open
            if rv ~= 1 then
                a0 = 42
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, tc3_pt
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 43
                invoke exit_code
            end

            // ================================================================
            // Test 11: NIST SP 800-38D AES-256-GCM Test Case 16 (60B PT + 20B AAD)
            //          + In-place seal/open + Tamper/Zeroing
            // ================================================================
            addr.near @t0, tc4_aad
            mem64[ap_ptr + aes.AesGcmParams.aad] = t0
            t0 = 20
            mem64[ap_ptr + aes.AesGcmParams.aad_len] = t0
            addr.near @t0, tc3_pt
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            addr.near @t0, ct_buf
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            t0 = 60
            mem64[ap_ptr + aes.AesGcmParams.len] = t0

            a0 = ap_ptr
            invoke aes.aes256_gcm_seal
            if rv ~= 1 then
                a0 = 44
                invoke exit_code
            end
            addr.near @a0, ct_buf
            addr.near @a1, tc15_ct
            a2 = 60
            invoke mem_eq
            if rv ~= 1 then
                a0 = 45
                invoke exit_code
            end
            addr.near @a0, tag_buf
            addr.near @a1, tc16_tag
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 46
                invoke exit_code
            end

            // In-place round-trip
            addr.near @a0, out_buf
            addr.near @a1, tc3_pt
            a2 = 60
            invoke mem_copy
            addr.near @t0, out_buf
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            a0 = ap_ptr
            invoke aes.aes256_gcm_seal
            if rv ~= 1 then
                a0 = 47
                invoke exit_code
            end
            a0 = ap_ptr
            invoke aes.aes256_gcm_open
            if rv ~= 1 then
                a0 = 48
                invoke exit_code
            end
            addr.near @a0, out_buf
            addr.near @a1, tc3_pt
            a2 = 60
            invoke mem_eq
            if rv ~= 1 then
                a0 = 49
                invoke exit_code
            end

            // Tampered tag bit on AES-256-GCM -> fails (0) AND zeroes dst
            addr.near @t0, tag_buf
            t1 = mem8[t0 + 15]
            t1 ~= 0x01
            mem8[t0 + 15] = t1
            addr.near @a0, out_buf
            a1 = 0x55
            a2 = 60
            invoke mem_fill
            addr.near @t0, ct_buf
            mem64[ap_ptr + aes.AesGcmParams.src] = t0
            addr.near @t0, out_buf
            mem64[ap_ptr + aes.AesGcmParams.dst] = t0
            a0 = ap_ptr
            invoke aes.aes256_gcm_open
            if rv ~= 0 then
                a0 = 50
                invoke exit_code
            end
            addr.near @a0, out_buf
            a1 = 0
            a2 = 60
            invoke mem_all_eq
            if rv ~= 1 then
                a0 = 51
                invoke exit_code
            end

            a0 = 0
            invoke exit_code
        end
    end

emit aes.text
emit aes.rodata

// ============================================================================
// Read-Only FIPS 197 & NIST SP 800-38D Test Vectors
// ============================================================================
align 16
zero32:
    fill 32, 0

fips_k128:
    byte 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07
    byte 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f

fips_k256:
    byte 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07
    byte 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f
    byte 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17
    byte 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f

fips_pt:
    byte 0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77
    byte 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff

fips_c1_exp:
    byte 0x69, 0xc4, 0xe0, 0xd8, 0x6a, 0x7b, 0x04, 0x30
    byte 0xd8, 0xcd, 0xb7, 0x80, 0x70, 0xb4, 0xc5, 0x5a

fips_c3_exp:
    byte 0x8e, 0xa2, 0xb7, 0xca, 0x51, 0x67, 0x45, 0xbf
    byte 0xea, 0xfc, 0x49, 0x90, 0x4b, 0x49, 0x60, 0x89

tc1_tag:
    byte 0x58, 0xe2, 0xfc, 0xce, 0xfa, 0x7e, 0x30, 0x61
    byte 0x36, 0x7f, 0x1d, 0x57, 0xa4, 0xe7, 0x45, 0x5a

tc2_ct:
    byte 0x03, 0x88, 0xda, 0xce, 0x60, 0xb6, 0xa3, 0x92
    byte 0xf3, 0x28, 0xc2, 0xb9, 0x71, 0xb2, 0xfe, 0x78

tc2_tag:
    byte 0xab, 0x6e, 0x47, 0xd4, 0x2c, 0xec, 0x13, 0xbd
    byte 0xf5, 0x3a, 0x67, 0xb2, 0x12, 0x57, 0xbd, 0xdf

tc3_key:
    byte 0xfe, 0xff, 0xe9, 0x92, 0x86, 0x65, 0x73, 0x1c
    byte 0x6d, 0x6a, 0x8f, 0x94, 0x67, 0x30, 0x83, 0x08

tc15_key:
    byte 0xfe, 0xff, 0xe9, 0x92, 0x86, 0x65, 0x73, 0x1c
    byte 0x6d, 0x6a, 0x8f, 0x94, 0x67, 0x30, 0x83, 0x08
    byte 0xfe, 0xff, 0xe9, 0x92, 0x86, 0x65, 0x73, 0x1c
    byte 0x6d, 0x6a, 0x8f, 0x94, 0x67, 0x30, 0x83, 0x08

tc3_iv:
    byte 0xca, 0xfe, 0xba, 0xbe, 0xfa, 0xce, 0xdb, 0xad, 0xde, 0xca, 0xf8, 0x88

tc3_pt:
    byte 0xd9, 0x31, 0x32, 0x25, 0xf8, 0x84, 0x06, 0xe5, 0xa5, 0x59, 0x09, 0xc5, 0xaf, 0xf5, 0x26, 0x9a
    byte 0x86, 0xa7, 0xa9, 0x53, 0x15, 0x34, 0xf7, 0xda, 0x2e, 0x4c, 0x30, 0x3d, 0x8a, 0x31, 0x8a, 0x72
    byte 0x1c, 0x3c, 0x0c, 0x95, 0x95, 0x68, 0x09, 0x53, 0x2f, 0xcf, 0x0e, 0x24, 0x49, 0xa6, 0xb5, 0x25
    byte 0xb1, 0x6a, 0xed, 0xf5, 0xaa, 0x0d, 0xe6, 0x57, 0xba, 0x63, 0x7b, 0x39, 0x1a, 0xaf, 0xd2, 0x55

tc4_aad:
    byte 0xfe, 0xed, 0xfa, 0xce, 0xde, 0xad, 0xbe, 0xef, 0xfe, 0xed, 0xfa, 0xce, 0xde, 0xad, 0xbe, 0xef
    byte 0xab, 0xad, 0xda, 0xd2

tc3_ct:
    byte 0x42, 0x83, 0x1e, 0xc2, 0x21, 0x77, 0x74, 0x24, 0x4b, 0x72, 0x21, 0xb7, 0x84, 0xd0, 0xd4, 0x9c
    byte 0xe3, 0xaa, 0x21, 0x2f, 0x2c, 0x02, 0xa4, 0xe0, 0x35, 0xc1, 0x7e, 0x23, 0x29, 0xac, 0xa1, 0x2e
    byte 0x21, 0xd5, 0x14, 0xb2, 0x54, 0x66, 0x93, 0x1c, 0x7d, 0x8f, 0x6a, 0x5a, 0xac, 0x84, 0xaa, 0x05
    byte 0x1b, 0xa3, 0x0b, 0x39, 0x6a, 0x0a, 0xac, 0x97, 0x3d, 0x58, 0xe0, 0x91, 0x47, 0x3f, 0x59, 0x85

tc3_tag:
    byte 0x4d, 0x5c, 0x2a, 0xf3, 0x27, 0xcd, 0x64, 0xa6
    byte 0x2c, 0xf3, 0x5a, 0xbd, 0x2b, 0xa6, 0xfa, 0xb4

tc4_tag:
    byte 0x5b, 0xc9, 0x4f, 0xbc, 0x32, 0x21, 0xa5, 0xdb
    byte 0x94, 0xfa, 0xe9, 0x5a, 0xe7, 0x12, 0x1a, 0x47

tc13_tag:
    byte 0x53, 0x0f, 0x8a, 0xfb, 0xc7, 0x45, 0x36, 0xb9
    byte 0xa9, 0x63, 0xb4, 0xf1, 0xc4, 0xcb, 0x73, 0x8b

tc14_ct:
    byte 0xce, 0xa7, 0x40, 0x3d, 0x4d, 0x60, 0x6b, 0x6e
    byte 0x07, 0x4e, 0xc5, 0xd3, 0xba, 0xf3, 0x9d, 0x18

tc14_tag:
    byte 0xd0, 0xd1, 0xc8, 0xa7, 0x99, 0x99, 0x6b, 0xf0
    byte 0x26, 0x5b, 0x98, 0xb5, 0xd4, 0x8a, 0xb9, 0x19

tc15_ct:
    byte 0x52, 0x2d, 0xc1, 0xf0, 0x99, 0x56, 0x7d, 0x07, 0xf4, 0x7f, 0x37, 0xa3, 0x2a, 0x84, 0x42, 0x7d
    byte 0x64, 0x3a, 0x8c, 0xdc, 0xbf, 0xe5, 0xc0, 0xc9, 0x75, 0x98, 0xa2, 0xbd, 0x25, 0x55, 0xd1, 0xaa
    byte 0x8c, 0xb0, 0x8e, 0x48, 0x59, 0x0d, 0xbb, 0x3d, 0xa7, 0xb0, 0x8b, 0x10, 0x56, 0x82, 0x88, 0x38
    byte 0xc5, 0xf6, 0x1e, 0x63, 0x93, 0xba, 0x7a, 0x0a, 0xbc, 0xc9, 0xf6, 0x62, 0x89, 0x80, 0x15, 0xad

tc15_tag:
    byte 0xb0, 0x94, 0xda, 0xc5, 0xd9, 0x34, 0x71, 0xbd
    byte 0xec, 0x1a, 0x50, 0x22, 0x70, 0xe3, 0xcc, 0x6c

tc16_tag:
    byte 0x76, 0xfc, 0x6e, 0xce, 0x0f, 0x4e, 0x17, 0x68
    byte 0xcd, 0xdf, 0x88, 0x53, 0xbb, 0x2d, 0x55, 0x1b

align 0x1000
text_end:

rw_start:
out_buf:        fill 128, 0
ct_buf:         fill 128, 0
tag_buf:        fill 32, 0
aad_mut:        fill 32, 0
file_end:
mem_end:
EOF

"$KYOGRE" build --target aapcs64 "$TMP/test_aes_gcm_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
"$TMP/test_a64"
echo "PASS: aapcs64 native W^X ELF64 runtime (FIPS 197 C.1/C.3 + NIST SP 800-38D TC 1-4 & 13-16 + in-place + tamper/zeroing)"

"$KYOGRE" build --target sysv_x64 "$TMP/test_aes_gcm_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
"$QEMU_X64" "$TMP/test_x64"
echo "PASS: sysv_x64 qemu-x86_64 W^X ELF64 runtime (FIPS 197 C.1/C.3 + NIST SP 800-38D TC 1-4 & 13-16 + in-place + tamper/zeroing)"

echo "ALL TESTS PASSED!"
