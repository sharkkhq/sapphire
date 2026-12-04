#!/usr/bin/env bash
# tests/test_std_tls13_record.sh — Dual-Arch (aapcs64 + sysv_x64) RFC 8446 TLS 1.3 Key Schedule & Record Layer Suite
set -euo pipefail

KYOGRE="${KYOGRE:-./kyogre}"
QEMU_X64="${QEMU_X64:-/usr/local/bin/qemu-x86_64}"
TMP=$(mktemp -d /tmp/opencode/kyogre_tls13_rec_XXXXXX 2>/dev/null || mktemp -d /tmp/kyogre_tls13_rec_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/net/tls13_record.asm" as tls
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
if sed 's://.*::' std/net/tls13_record.asm | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b'; then
    echo "FAIL: std/net/tls13_record.asm contains OS dependency or syscall/svc"
    exit 1
fi
echo "PASS: Layer 1 freestanding (0 OS imports, 0 svc/syscall)"

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/crypto/sha256.asm" as sha
import "std/crypto/aes_gcm.asm" as aes
import "std/crypto/chacha20_poly1305.asm" as cc
import "std/net/tls13_record.asm" as tls
emit sha.text
emit aes.rodata
emit aes.text
emit cc.text
emit tls.rodata
emit tls.text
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
if [ "$PROVEN_TOTAL" -lt 80 ]; then
    echo "FAIL: expected >=80 PROVEN entries across both targets (got $PROVEN_TOTAL)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on sysv_x64 and aapcs64 ($PROVEN_TOTAL total proven, 0 violated, 0 unproven, 0 findings)"

echo "=== 3. Python Reference Cross-Check & Vector Generation (RFC 8448 §3 + RFC 8446 §5/§7) ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import ctypes, ctypes.util, hashlib, hmac, struct, sys

# ---- Pure-Python RFC 5869 HKDF-SHA256 & RFC 8446 §7.1 ----
def hkdf_extract(salt: bytes, ikm: bytes) -> bytes:
    return hmac.new(salt, ikm, hashlib.sha256).digest()

def hkdf_expand(prk: bytes, info: bytes, length: int) -> bytes:
    out = b""
    t = b""
    ctr = 1
    while len(out) < length:
        t = hmac.new(prk, t + info + bytes([ctr]), hashlib.sha256).digest()
        out += t
        ctr += 1
    return out[:length]

def hkdf_expand_label(secret: bytes, label: bytes, ctx: bytes, length: int) -> bytes:
    lbl = b"tls13 " + label
    info = struct.pack("!HB", length, len(lbl)) + lbl + struct.pack("!B", len(ctx)) + ctx
    return hkdf_expand(secret, info, length)

def derive_secret(secret: bytes, label: bytes, thash: bytes) -> bytes:
    return hkdf_expand_label(secret, label, thash, 32)

# ---- OpenSSL AES-128-GCM & ChaCha20-Poly1305 via ctypes ----
lib = ctypes.CDLL(ctypes.util.find_library("crypto") or "libcrypto.so.3")
lib.EVP_CIPHER_CTX_new.restype = ctypes.c_void_p
lib.EVP_CIPHER_CTX_free.argtypes = [ctypes.c_void_p]
lib.EVP_aes_128_gcm.restype = ctypes.c_void_p
lib.EVP_chacha20_poly1305.restype = ctypes.c_void_p
lib.EVP_EncryptInit_ex.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
lib.EVP_EncryptUpdate.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.POINTER(ctypes.c_int), ctypes.c_char_p, ctypes.c_int]
lib.EVP_EncryptFinal_ex.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.POINTER(ctypes.c_int)]
lib.EVP_CIPHER_CTX_ctrl.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_void_p]

def aead_seal(cipher_id: int, key: bytes, nonce: bytes, aad: bytes, pt: bytes) -> bytes:
    ctx = lib.EVP_CIPHER_CTX_new()
    cipher = lib.EVP_aes_128_gcm() if cipher_id == 0x1301 else lib.EVP_chacha20_poly1305()
    assert lib.EVP_EncryptInit_ex(ctx, cipher, None, None, None) == 1
    assert lib.EVP_CIPHER_CTX_ctrl(ctx, 0x9, len(nonce), None) == 1
    assert lib.EVP_EncryptInit_ex(ctx, None, None, key, nonce) == 1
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
    return out.raw[:n2.value] + tag.raw

def tls13_nonce(iv: bytes, seq: int) -> bytes:
    seq_b = b"\x00\x00\x00\x00" + struct.pack("!Q", seq)
    return bytes(a ^ b for a, b in zip(iv, seq_b))

def tls13_seal_raw(cipher_id: int, key: bytes, iv: bytes, seq: int, inner_pt: bytes) -> bytes:
    hdr = struct.pack("!BBBH", 0x17, 0x03, 0x03, len(inner_pt) + 16)
    ct_tag = aead_seal(cipher_id, key, tls13_nonce(iv, seq), hdr, inner_pt)
    return hdr + ct_tag

# ---- Official RFC 8448 §3 (Simple 1-RTT Handshake) Exact Vectors ----
empty_hash = hashlib.sha256(b"").digest()
early_secret = hkdf_extract(bytes(32), bytes(32))
assert early_secret.hex() == "33ad0a1c607ec03b09e6cd9893680ce210adf300aa1f2660e1b22e10f170f92a"

shared_secret = bytes.fromhex("8bd4054fb55b9d63fdfbacf9f04b9f0d35e6d63f537563efd46272900f89492d")
sh_hash       = bytes.fromhex("860c06edc07858ee8e78f0e7428c58edd6b43f2ca3e6e95f02ed063cf0e1cad8")
cv_hash       = bytes.fromhex("6f2615a108c702c5678f54fc9dbab69716c076189c48250cebeac3576c3611ba")
sf_hash       = bytes.fromhex("9608102a0f1ccc6db6250b7b7e417b1a000eaada3daae4777a7686c9ff83df13")

derived_hs = derive_secret(early_secret, b"derived", empty_hash)
hs_secret  = hkdf_extract(derived_hs, shared_secret)
c_hs       = derive_secret(hs_secret, b"c hs traffic", sh_hash)
s_hs       = derive_secret(hs_secret, b"s hs traffic", sh_hash)
s_hs_key   = hkdf_expand_label(s_hs, b"key", b"", 16)
s_hs_iv    = hkdf_expand_label(s_hs, b"iv", b"", 12)

s_fin_key  = hkdf_expand_label(s_hs, b"finished", b"", 32)
s_fin_vd   = hmac.new(s_fin_key, cv_hash, hashlib.sha256).digest()

derived_ms = derive_secret(hs_secret, b"derived", empty_hash)
master_sec = hkdf_extract(derived_ms, bytes(32))
c_ap       = derive_secret(master_sec, b"c ap traffic", sf_hash)
s_ap       = derive_secret(master_sec, b"s ap traffic", sf_hash)
c_ap_key   = hkdf_expand_label(c_ap, b"key", b"", 16)
c_ap_iv    = hkdf_expand_label(c_ap, b"iv", b"", 12)
s_ap_key   = hkdf_expand_label(s_ap, b"key", b"", 16)
s_ap_iv    = hkdf_expand_label(s_ap, b"iv", b"", 12)

# Verify exact RFC 8448 §3 published hex values
assert hs_secret.hex()  == "1dc826e93606aa6fdc0aadc12f741b01046aa6b99f691ed221a9f0ca043fbeac"
assert c_hs.hex()       == "b3eddb126e067f35a780b3abf45e2d8f3b1a950738f52e9600746a0e27a55a21"
assert s_hs.hex()       == "b67b7d690cc16c4e75e54213cb2d37b4e9c912bcded9105d42befd59d391ad38"
assert s_hs_key.hex()   == "3fce516009c21727d0f2e4e86ee403bc"
assert s_hs_iv.hex()    == "5d313eb2671276ee13000b30"
assert master_sec.hex() == "18df06843d13a08bf2a449844c5f8a478001bc4d4c627984d5a41da8d0402919"
assert c_ap.hex()       == "9e40646ce79a7f9dc05af8889bce6552875afa0b06df0087f792ebb7c17504a5"
assert s_ap.hex()       == "a11af9f05531f856ad47116b45a950328204b4f44bfb6b3a4b4f1f3fcb631643"
assert c_ap_key.hex()   == "17422dda596ed5d9acd890e3c63f5051"
assert c_ap_iv.hex()    == "5b78923dee08579033e523d9"
assert s_ap_key.hex()   == "9f02283b6c9c07efc26bb9f2ac92e356"
assert s_ap_iv.hex()    == "cf782b88dd83549aadf1e984"

# KeyUpdate on c_ap
c_ap_upd     = hkdf_expand_label(c_ap, b"traffic upd", b"", 32)
c_ap_upd_key = hkdf_expand_label(c_ap_upd, b"key", b"", 16)
c_ap_upd_iv  = hkdf_expand_label(c_ap_upd, b"iv", b"", 12)

# ChaCha20-Poly1305 key/iv from s_ap
cc_key = hkdf_expand_label(s_ap, b"key", b"", 32)
cc_iv  = hkdf_expand_label(s_ap, b"iv", b"", 12)

# Record protection reference vectors:
pt_hello = b"GET / HTTP/1.1\r\nHost: kyogre.dev\r\n\r\n"  # 36 bytes
assert len(pt_hello) == 36
# AES-128-GCM seq=0,1,2 with c_ap
aes_rec0 = tls13_seal_raw(0x1301, c_ap_key, c_ap_iv, 0, pt_hello + bytes([23]))
aes_rec1 = tls13_seal_raw(0x1301, c_ap_key, c_ap_iv, 1, pt_hello + bytes([23]))
aes_rec2 = tls13_seal_raw(0x1301, c_ap_key, c_ap_iv, 2, pt_hello + bytes([23]))
assert aes_rec0 != aes_rec1 and aes_rec1 != aes_rec2

# AES-128-GCM after KeyUpdate (seq=0)
aes_upd_rec0 = tls13_seal_raw(0x1301, c_ap_upd_key, c_ap_upd_iv, 0, pt_hello + bytes([23]))

# ChaCha20-Poly1305 seq=0,1 with s_ap
cc_rec0 = tls13_seal_raw(0x1303, cc_key, cc_iv, 0, pt_hello + bytes([23]))
cc_rec1 = tls13_seal_raw(0x1303, cc_key, cc_iv, 1, pt_hello + bytes([23]))
assert cc_rec0 != cc_rec1

# Zero-padded record (AES-128-GCM, seq=0 with s_hs): pt_pad || TLS_CT_HANDSHAKE (22) || 0x00 * 7
pt_pad = b"padded-handshake"  # 16 bytes
assert len(pt_pad) == 16
aes_padded_rec = tls13_seal_raw(0x1301, s_hs_key, s_hs_iv, 0, pt_pad + bytes([22]) + bytes(7))

# All-zero inner plaintext record (AES-128-GCM, seq=1 with s_hs): 0x00 * 8 (valid tag, MUST be rejected!)
aes_allzero_rec = tls13_seal_raw(0x1301, s_hs_key, s_hs_iv, 1, bytes(8))

# Valid record at seq=1 with s_hs (must STILL open after all-zero & tampered rejections!)
pt_after = b"still-seq-1"  # 11 bytes
aes_seq1_valid = tls13_seal_raw(0x1301, s_hs_key, s_hs_iv, 1, pt_after + bytes([23]))

def emit_bytes(f, name: str, data: bytes):
    f.write(f"align 8\n{name}:\n")
    for i in range(0, len(data), 16):
        chunk = ", ".join(f"0x{b:02x}" for b in data[i:i+16])
        f.write(f"    byte {chunk}\n")

with open(sys.argv[1], "w") as f:
    emit_bytes(f, "v_early", early_secret)
    emit_bytes(f, "v_shared", shared_secret)
    emit_bytes(f, "v_sh_hash", sh_hash)
    emit_bytes(f, "v_cv_hash", cv_hash)
    emit_bytes(f, "v_sf_hash", sf_hash)
    emit_bytes(f, "v_hs_sec", hs_secret)
    emit_bytes(f, "v_c_hs", c_hs)
    emit_bytes(f, "v_s_hs", s_hs)
    emit_bytes(f, "v_s_hs_key", s_hs_key)
    emit_bytes(f, "v_s_hs_iv", s_hs_iv)
    emit_bytes(f, "v_s_fin_vd", s_fin_vd)
    emit_bytes(f, "v_master", master_sec)
    emit_bytes(f, "v_c_ap", c_ap)
    emit_bytes(f, "v_s_ap", s_ap)
    emit_bytes(f, "v_c_ap_key", c_ap_key)
    emit_bytes(f, "v_c_ap_iv", c_ap_iv)
    emit_bytes(f, "v_c_ap_upd", c_ap_upd)
    emit_bytes(f, "v_c_ap_upd_key", c_ap_upd_key)
    emit_bytes(f, "v_c_ap_upd_iv", c_ap_upd_iv)
    emit_bytes(f, "v_cc_key", cc_key)
    emit_bytes(f, "v_cc_iv", cc_iv)
    emit_bytes(f, "v_pt_hello", pt_hello)
    emit_bytes(f, "v_aes_rec0", aes_rec0)
    emit_bytes(f, "v_aes_rec1", aes_rec1)
    emit_bytes(f, "v_aes_rec2", aes_rec2)
    emit_bytes(f, "v_aes_upd_rec0", aes_upd_rec0)
    emit_bytes(f, "v_cc_rec0", cc_rec0)
    emit_bytes(f, "v_cc_rec1", cc_rec1)
    emit_bytes(f, "v_pt_pad", pt_pad)
    emit_bytes(f, "v_aes_padded_rec", aes_padded_rec)
    emit_bytes(f, "v_aes_allzero_rec", aes_allzero_rec)
    emit_bytes(f, "v_pt_after", pt_after)
    emit_bytes(f, "v_aes_seq1_valid", aes_seq1_valid)

print("PASS: Python/OpenSSL verified all RFC 8448 §3 key schedule & RFC 8446 §5 record vectors")
PYEOF

echo "=== 4. Freestanding W^X ELF64 Runtime Verification (aapcs64 native + sysv_x64 via qemu-x86_64) ==="
cat > "$TMP/test_tls13_rt.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/crypto/sha256.asm" as sha
import "std/crypto/aes_gcm.asm" as aes
import "std/crypto/chacha20_poly1305.asm" as cc
import "std/net/tls13_record.asm" as tls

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

align 4
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv0 @ abi.ret0, rv1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16

            // ---- Test 1: RFC 8448 §3 early_secret ----
            addr.near @a0, b_ks
            invoke tls.tls13_ks_init

            addr.near @a0, b_ks
            addr.near @a1, v_early
            a2 = 32
            invoke mem_eq
            if rv0 == 0 then
                a0 = 1
                invoke exit_code
            end

            // ---- Test 2: RFC 8448 §3 handshake_secret, c_hs, s_hs ----
            addr.near @a0, b_ks
            addr.near @a1, v_shared
            a2 = 32
            addr.near @a3, v_sh_hash
            invoke tls.tls13_ks_derive_handshake
            if rv0 == 0 then
                a0 = 2
                invoke exit_code
            end

            addr.near @a0, b_ks
            a0 += tls.Tls13KeySched.hs_secret
            addr.near @a1, v_hs_sec
            a2 = 32
            invoke mem_eq
            if rv0 == 0 then
                a0 = 3
                invoke exit_code
            end

            addr.near @a0, b_ks
            a0 += tls.Tls13KeySched.c_hs_secret
            addr.near @a1, v_c_hs
            a2 = 32
            invoke mem_eq
            if rv0 == 0 then
                a0 = 4
                invoke exit_code
            end

            addr.near @a0, b_ks
            a0 += tls.Tls13KeySched.s_hs_secret
            addr.near @a1, v_s_hs
            a2 = 32
            invoke mem_eq
            if rv0 == 0 then
                a0 = 5
                invoke exit_code
            end

            // ---- Test 3: RFC 8448 §3 server_hs_key & server_hs_iv ----
            addr.near @a0, b_tr_rx
            a1 = tls.TLS_AES_128_GCM_SHA256
            addr.near @a2, b_ks
            a2 += tls.Tls13KeySched.s_hs_secret
            invoke tls.tls13_traffic_init
            if rv0 == 0 then
                a0 = 6
                invoke exit_code
            end

            addr.near @a0, b_tr_rx
            a0 += tls.Tls13Traffic.key
            addr.near @a1, v_s_hs_key
            a2 = 16
            invoke mem_eq
            if rv0 == 0 then
                a0 = 7
                invoke exit_code
            end

            addr.near @a0, b_tr_rx
            a0 += tls.Tls13Traffic.iv
            addr.near @a1, v_s_hs_iv
            a2 = 12
            invoke mem_eq
            if rv0 == 0 then
                a0 = 8
                invoke exit_code
            end

            // ---- Test 4: RFC 8448 §3 master_secret, c_ap, s_ap ----
            addr.near @a0, b_ks
            addr.near @a1, v_sf_hash
            invoke tls.tls13_ks_derive_master
            if rv0 == 0 then
                a0 = 9
                invoke exit_code
            end

            addr.near @a0, b_ks
            a0 += tls.Tls13KeySched.master_secret
            addr.near @a1, v_master
            a2 = 32
            invoke mem_eq
            if rv0 == 0 then
                a0 = 10
                invoke exit_code
            end

            addr.near @a0, b_ks
            a0 += tls.Tls13KeySched.c_ap_secret
            addr.near @a1, v_c_ap
            a2 = 32
            invoke mem_eq
            if rv0 == 0 then
                a0 = 11
                invoke exit_code
            end

            addr.near @a0, b_ks
            a0 += tls.Tls13KeySched.s_ap_secret
            addr.near @a1, v_s_ap
            a2 = 32
            invoke mem_eq
            if rv0 == 0 then
                a0 = 12
                invoke exit_code
            end

            // ---- Test 5: RFC 8446 §4.4.4 server_finished verify_data ----
            addr.near @a0, b_ks
            a0 += tls.Tls13KeySched.s_hs_secret
            addr.near @a1, v_cv_hash
            addr.near @a2, b_fin
            invoke tls.tls13_finished_verify_data
            if rv0 == 0 then
                a0 = 13
                invoke exit_code
            end

            addr.near @a0, b_fin
            addr.near @a1, v_s_fin_vd
            a2 = 32
            invoke mem_eq
            if rv0 == 0 then
                a0 = 14
                invoke exit_code
            end

            // ---- Test 6: AES-128-GCM seal/open round-trips & multi-record seq 0, 1, 2 ----
            addr.near @a0, b_tr_tx
            a1 = tls.TLS_AES_128_GCM_SHA256
            addr.near @a2, b_ks
            a2 += tls.Tls13KeySched.c_ap_secret
            invoke tls.tls13_traffic_init
            if rv0 == 0 then
                a0 = 15
                invoke exit_code
            end

            addr.near @a0, b_tr_tx
            a0 += tls.Tls13Traffic.key
            addr.near @a1, v_c_ap_key
            a2 = 16
            invoke mem_eq
            if rv0 == 0 then
                a0 = 16
                invoke exit_code
            end

            addr.near @a0, b_tr_tx
            a0 += tls.Tls13Traffic.iv
            addr.near @a1, v_c_ap_iv
            a2 = 12
            invoke mem_eq
            if rv0 == 0 then
                a0 = 17
                invoke exit_code
            end

            addr.near @a0, b_tr_rx2
            a1 = tls.TLS_AES_128_GCM_SHA256
            addr.near @a2, b_ks
            a2 += tls.Tls13KeySched.c_ap_secret
            invoke tls.tls13_traffic_init
            if rv0 == 0 then
                a0 = 18
                invoke exit_code
            end

            // Record 0 (seq=0)
            addr.near @a0, b_tr_tx
            a1 = tls.TLS_CT_APPDATA
            addr.near @a2, v_pt_hello
            a3 = 36
            addr.near @a4, b_rec
            a5 = 256
            invoke tls.tls13_record_seal
            if rv1 == 0 then
                a0 = 19
                invoke exit_code
            end
            if rv0 ~= 58 then
                a0 = 20
                invoke exit_code
            end
            addr.near @a0, b_rec
            addr.near @a1, v_aes_rec0
            a2 = 58
            invoke mem_eq
            if rv0 == 0 then
                a0 = 21
                invoke exit_code
            end

            addr.near @a0, b_tr_rx2
            addr.near @a1, b_rec
            a2 = 58
            addr.near @a3, b_pt
            a4 = 256
            addr.near @a5, b_itype
            invoke tls.tls13_record_open
            if rv1 == 0 then
                a0 = 22
                invoke exit_code
            end
            if rv0 ~= 36 then
                a0 = 23
                invoke exit_code
            end
            addr.near @p0, b_itype
            t0 = mem8[p0]
            if t0 ~= tls.TLS_CT_APPDATA then
                a0 = 24
                invoke exit_code
            end
            addr.near @a0, b_pt
            addr.near @a1, v_pt_hello
            a2 = 36
            invoke mem_eq
            if rv0 == 0 then
                a0 = 25
                invoke exit_code
            end

            // Record 1 (seq=1)
            addr.near @a0, b_tr_tx
            a1 = tls.TLS_CT_APPDATA
            addr.near @a2, v_pt_hello
            a3 = 36
            addr.near @a4, b_rec
            a5 = 256
            invoke tls.tls13_record_seal
            if rv1 == 0 then
                a0 = 26
                invoke exit_code
            end
            addr.near @a0, b_rec
            addr.near @a1, v_aes_rec1
            a2 = 58
            invoke mem_eq
            if rv0 == 0 then
                a0 = 27
                invoke exit_code
            end
            addr.near @a0, b_tr_rx2
            addr.near @a1, b_rec
            a2 = 58
            addr.near @a3, b_pt
            a4 = 256
            addr.near @a5, b_itype
            invoke tls.tls13_record_open
            if rv1 == 0 then
                a0 = 28
                invoke exit_code
            end
            if rv0 ~= 36 then
                a0 = 29
                invoke exit_code
            end

            // Record 2 (seq=2)
            addr.near @a0, b_tr_tx
            a1 = tls.TLS_CT_APPDATA
            addr.near @a2, v_pt_hello
            a3 = 36
            addr.near @a4, b_rec
            a5 = 256
            invoke tls.tls13_record_seal
            if rv1 == 0 then
                a0 = 30
                invoke exit_code
            end
            addr.near @a0, b_rec
            addr.near @a1, v_aes_rec2
            a2 = 58
            invoke mem_eq
            if rv0 == 0 then
                a0 = 31
                invoke exit_code
            end
            addr.near @a0, b_tr_rx2
            addr.near @a1, b_rec
            a2 = 58
            addr.near @a3, b_pt
            a4 = 256
            addr.near @a5, b_itype
            invoke tls.tls13_record_open
            if rv1 == 0 then
                a0 = 32
                invoke exit_code
            end

            // Check seq == 3 on both TX and RX
            addr.near @p0, b_tr_tx
            t0 = mem64[p0 + tls.Tls13Traffic.seq]
            if t0 ~= 3 then
                a0 = 33
                invoke exit_code
            end
            addr.near @p0, b_tr_rx2
            t0 = mem64[p0 + tls.Tls13Traffic.seq]
            if t0 ~= 3 then
                a0 = 34
                invoke exit_code
            end

            // ---- Test 7: tls13_traffic_update_key (RFC 8446 §7.2 KeyUpdate) ----
            addr.near @a0, b_tr_tx
            invoke tls.tls13_traffic_update_key
            if rv0 == 0 then
                a0 = 35
                invoke exit_code
            end
            addr.near @a0, b_tr_rx2
            invoke tls.tls13_traffic_update_key
            if rv0 == 0 then
                a0 = 36
                invoke exit_code
            end

            addr.near @p0, b_tr_tx
            t0 = mem64[p0 + tls.Tls13Traffic.seq]
            if t0 ~= 0 then
                a0 = 37
                invoke exit_code
            end
            addr.near @a0, b_tr_tx
            a0 += tls.Tls13Traffic.secret
            addr.near @a1, v_c_ap_upd
            a2 = 32
            invoke mem_eq
            if rv0 == 0 then
                a0 = 38
                invoke exit_code
            end
            addr.near @a0, b_tr_tx
            a0 += tls.Tls13Traffic.key
            addr.near @a1, v_c_ap_upd_key
            a2 = 16
            invoke mem_eq
            if rv0 == 0 then
                a0 = 39
                invoke exit_code
            end
            addr.near @a0, b_tr_tx
            a0 += tls.Tls13Traffic.iv
            addr.near @a1, v_c_ap_upd_iv
            a2 = 12
            invoke mem_eq
            if rv0 == 0 then
                a0 = 40
                invoke exit_code
            end

            // Seal & open after KeyUpdate
            addr.near @a0, b_tr_tx
            a1 = tls.TLS_CT_APPDATA
            addr.near @a2, v_pt_hello
            a3 = 36
            addr.near @a4, b_rec
            a5 = 256
            invoke tls.tls13_record_seal
            if rv1 == 0 then
                a0 = 41
                invoke exit_code
            end
            addr.near @a0, b_rec
            addr.near @a1, v_aes_upd_rec0
            a2 = 58
            invoke mem_eq
            if rv0 == 0 then
                a0 = 42
                invoke exit_code
            end
            addr.near @a0, b_tr_rx2
            addr.near @a1, b_rec
            a2 = 58
            addr.near @a3, b_pt
            a4 = 256
            addr.near @a5, b_itype
            invoke tls.tls13_record_open
            if rv1 == 0 then
                a0 = 43
                invoke exit_code
            end
            if rv0 ~= 36 then
                a0 = 44
                invoke exit_code
            end

            // ---- Test 8: ChaCha20-Poly1305 (0x1303) seal/open & seq 0, 1 ----
            addr.near @a0, b_tr_tx
            a1 = tls.TLS_CHACHA20_POLY1305_SHA256
            addr.near @a2, b_ks
            a2 += tls.Tls13KeySched.s_ap_secret
            invoke tls.tls13_traffic_init
            if rv0 == 0 then
                a0 = 45
                invoke exit_code
            end
            addr.near @a0, b_tr_tx
            a0 += tls.Tls13Traffic.key
            addr.near @a1, v_cc_key
            a2 = 32
            invoke mem_eq
            if rv0 == 0 then
                a0 = 46
                invoke exit_code
            end
            addr.near @a0, b_tr_tx
            a0 += tls.Tls13Traffic.iv
            addr.near @a1, v_cc_iv
            a2 = 12
            invoke mem_eq
            if rv0 == 0 then
                a0 = 47
                invoke exit_code
            end

            addr.near @a0, b_tr_rx2
            a1 = tls.TLS_CHACHA20_POLY1305_SHA256
            addr.near @a2, b_ks
            a2 += tls.Tls13KeySched.s_ap_secret
            invoke tls.tls13_traffic_init
            if rv0 == 0 then
                a0 = 48
                invoke exit_code
            end

            // ChaCha20 record 0
            addr.near @a0, b_tr_tx
            a1 = tls.TLS_CT_APPDATA
            addr.near @a2, v_pt_hello
            a3 = 36
            addr.near @a4, b_rec
            a5 = 256
            invoke tls.tls13_record_seal
            if rv1 == 0 then
                a0 = 49
                invoke exit_code
            end
            addr.near @a0, b_rec
            addr.near @a1, v_cc_rec0
            a2 = 58
            invoke mem_eq
            if rv0 == 0 then
                a0 = 50
                invoke exit_code
            end
            addr.near @a0, b_tr_rx2
            addr.near @a1, b_rec
            a2 = 58
            addr.near @a3, b_pt
            a4 = 256
            addr.near @a5, b_itype
            invoke tls.tls13_record_open
            if rv1 == 0 then
                a0 = 51
                invoke exit_code
            end
            if rv0 ~= 36 then
                a0 = 52
                invoke exit_code
            end
            addr.near @a0, b_pt
            addr.near @a1, v_pt_hello
            a2 = 36
            invoke mem_eq
            if rv0 == 0 then
                a0 = 53
                invoke exit_code
            end

            // ChaCha20 record 1
            addr.near @a0, b_tr_tx
            a1 = tls.TLS_CT_APPDATA
            addr.near @a2, v_pt_hello
            a3 = 36
            addr.near @a4, b_rec
            a5 = 256
            invoke tls.tls13_record_seal
            if rv1 == 0 then
                a0 = 54
                invoke exit_code
            end
            addr.near @a0, b_rec
            addr.near @a1, v_cc_rec1
            a2 = 58
            invoke mem_eq
            if rv0 == 0 then
                a0 = 55
                invoke exit_code
            end
            addr.near @a0, b_tr_rx2
            addr.near @a1, b_rec
            a2 = 58
            addr.near @a3, b_pt
            a4 = 256
            addr.near @a5, b_itype
            invoke tls.tls13_record_open
            if rv1 == 0 then
                a0 = 56
                invoke exit_code
            end

            // ---- Test 9: Zero-padding stripping, all-zero rejection, and tamper rejection without advancing seq ----
            // b_tr_rx is initialized to s_hs (AES-128-GCM, seq=0).
            // Open padded record (5 hdr + 16 pt + 1 type + 7 zero pad + 16 tag = 45 bytes)
            addr.near @a0, b_tr_rx
            addr.near @a1, v_aes_padded_rec
            a2 = 45
            addr.near @a3, b_pt
            a4 = 256
            addr.near @a5, b_itype
            invoke tls.tls13_record_open
            if rv1 == 0 then
                a0 = 57
                invoke exit_code
            end
            if rv0 ~= 16 then
                a0 = 58
                invoke exit_code
            end
            addr.near @p0, b_itype
            t0 = mem8[p0]
            if t0 ~= tls.TLS_CT_HANDSHAKE then
                a0 = 59
                invoke exit_code
            end
            addr.near @a0, b_pt
            addr.near @a1, v_pt_pad
            a2 = 16
            invoke mem_eq
            if rv0 == 0 then
                a0 = 60
                invoke exit_code
            end

            // Now b_tr_rx.seq == 1. Try opening all-zero inner plaintext (5 + 8 + 16 = 29 bytes) -> MUST FAIL and keep seq == 1!
            addr.near @a0, b_tr_rx
            addr.near @a1, v_aes_allzero_rec
            a2 = 29
            addr.near @a3, b_pt
            a4 = 256
            addr.near @a5, b_itype
            invoke tls.tls13_record_open
            if rv1 ~= 0 then
                a0 = 61
                invoke exit_code
            end
            addr.near @p0, b_tr_rx
            t0 = mem64[p0 + tls.Tls13Traffic.seq]
            if t0 ~= 1 then
                a0 = 62
                invoke exit_code
            end

            // Copy v_aes_seq1_valid (5 + 11 + 1 + 16 = 33 bytes) to b_rec and tamper header byte 0 -> MUST FAIL, seq == 1
            addr.near @a0, b_rec
            addr.near @a1, v_aes_seq1_valid
            a2 = 33
            invoke mem_copy
            addr.near @p0, b_rec
            t0 = mem8[p0 + 0]
            t0 ~= 1
            mem8[p0 + 0] = t0
            addr.near @a0, b_tr_rx
            addr.near @a1, b_rec
            a2 = 33
            addr.near @a3, b_pt
            a4 = 256
            addr.near @a5, b_itype
            invoke tls.tls13_record_open
            if rv1 ~= 0 then
                a0 = 63
                invoke exit_code
            end
            addr.near @p0, b_tr_rx
            t0 = mem64[p0 + tls.Tls13Traffic.seq]
            if t0 ~= 1 then
                a0 = 64
                invoke exit_code
            end

            // Restore header byte 0 and tamper ciphertext byte 6 -> MUST FAIL, seq == 1
            addr.near @p0, b_rec
            t0 = mem8[p0 + 0]
            t0 ~= 1
            mem8[p0 + 0] = t0
            t0 = mem8[p0 + 6]
            t0 ~= 0x80
            mem8[p0 + 6] = t0
            addr.near @a0, b_tr_rx
            addr.near @a1, b_rec
            a2 = 33
            addr.near @a3, b_pt
            a4 = 256
            addr.near @a5, b_itype
            invoke tls.tls13_record_open
            if rv1 ~= 0 then
                a0 = 65
                invoke exit_code
            end
            addr.near @p0, b_tr_rx
            t0 = mem64[p0 + tls.Tls13Traffic.seq]
            if t0 ~= 1 then
                a0 = 66
                invoke exit_code
            end

            // Restore ciphertext byte 6 and tamper tag byte 32 -> MUST FAIL, seq == 1
            addr.near @p0, b_rec
            t0 = mem8[p0 + 6]
            t0 ~= 0x80
            mem8[p0 + 6] = t0
            t0 = mem8[p0 + 32]
            t0 ~= 0x01
            mem8[p0 + 32] = t0
            addr.near @a0, b_tr_rx
            addr.near @a1, b_rec
            a2 = 33
            addr.near @a3, b_pt
            a4 = 256
            addr.near @a5, b_itype
            invoke tls.tls13_record_open
            if rv1 ~= 0 then
                a0 = 67
                invoke exit_code
            end
            addr.near @p0, b_tr_rx
            t0 = mem64[p0 + tls.Tls13Traffic.seq]
            if t0 ~= 1 then
                a0 = 68
                invoke exit_code
            end

            // Restore tag byte 32 -> valid seq=1 record MUST STILL OPEN cleanly and advance seq to 2!
            addr.near @p0, b_rec
            t0 = mem8[p0 + 32]
            t0 ~= 0x01
            mem8[p0 + 32] = t0
            addr.near @a0, b_tr_rx
            addr.near @a1, b_rec
            a2 = 33
            addr.near @a3, b_pt
            a4 = 256
            addr.near @a5, b_itype
            invoke tls.tls13_record_open
            if rv1 == 0 then
                a0 = 69
                invoke exit_code
            end
            if rv0 ~= 11 then
                a0 = 70
                invoke exit_code
            end
            addr.near @a0, b_pt
            addr.near @a1, v_pt_after
            a2 = 11
            invoke mem_eq
            if rv0 == 0 then
                a0 = 71
                invoke exit_code
            end
            addr.near @p0, b_tr_rx
            t0 = mem64[p0 + tls.Tls13Traffic.seq]
            if t0 ~= 2 then
                a0 = 72
                invoke exit_code
            end

            // ---- Test 10: Sequence number exhaustion (seq == 0xFFFFFFFFFFFFFFFF) rejected ----
            addr.near @p0, b_tr_tx
            t0 = 0
            t0 = ~t0
            mem64[p0 + tls.Tls13Traffic.seq] = t0
            addr.near @a0, b_tr_tx
            a1 = tls.TLS_CT_APPDATA
            addr.near @a2, v_pt_hello
            a3 = 36
            addr.near @a4, b_rec
            a5 = 256
            invoke tls.tls13_record_seal
            if rv1 ~= 0 then
                a0 = 73
                invoke exit_code
            end

            a0 = 0
            invoke exit_code
        end
    end

emit sha.text
emit aes.rodata
emit aes.text
emit cc.text
emit tls.rodata
emit tls.text
EOF
cat "$TMP/vectors.inc" >> "$TMP/test_tls13_rt.asm"
cat >> "$TMP/test_tls13_rt.asm" <<'EOF'

align 0x1000
text_end:
rw_start:

align 16
b_ks:
    fill tls.Tls13KeySched.SIZE, 0
align 16
b_tr_tx:
    fill tls.Tls13Traffic.SIZE, 0
align 16
b_tr_rx:
    fill tls.Tls13Traffic.SIZE, 0
align 16
b_tr_rx2:
    fill tls.Tls13Traffic.SIZE, 0
align 16
b_fin:
    fill 32, 0
align 16
b_rec:
    fill 256, 0
align 16
b_pt:
    fill 256, 0
align 16
b_itype:
    fill 16, 0

file_end:
align 0x1000
mem_end:
EOF

"$KYOGRE" build --target aapcs64 "$TMP/test_tls13_rt.asm" -o "$TMP/test_tls13_a64"
chmod +x "$TMP/test_tls13_a64"
"$TMP/test_tls13_a64"
echo "PASS: aapcs64 (NATIVE) W^X ELF64 runtime — all 10 TLS 1.3 RFC 8448 §3 + RFC 8446 §5/§7 suites passed!"

"$KYOGRE" build --target sysv_x64 "$TMP/test_tls13_rt.asm" -o "$TMP/test_tls13_x64"
chmod +x "$TMP/test_tls13_x64"
"$QEMU_X64" "$TMP/test_tls13_x64"
echo "PASS: sysv_x64 (qemu-x86_64) W^X ELF64 runtime — all 10 TLS 1.3 RFC 8448 §3 + RFC 8446 §5/§7 suites passed!"

echo "=== ALL std/net/tls13_record.asm TESTS PASSED ==="
