#!/usr/bin/env bash
# tests/test_std_p384.sh — Dual-Arch (sysv_x64 + aapcs64) NIST P-384 (secp384r1) ECDSA Suite
set -euo pipefail

KYOGRE="${KYOGRE:-./kyogre}"
QEMU_A64="${QEMU_A64:-qemu-aarch64}"
QEMU_X64="${QEMU_X64:-qemu-x86_64}"
HOST_ARCH="$(uname -m)"
TMP=$(mktemp -d /tmp/opencode/kyogre_p384_XXXXXX 2>/dev/null || mktemp -d /tmp/kyogre_p384_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check (sysv_x64 & aapcs64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/p384.asm" as p384
EOF

for tgt in sysv_x64 aapcs64; do
    "$KYOGRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt"
done

# Layer 1 freestanding check: zero OS imports, zero svc/syscall instructions
if sed 's://.*::' std/crypto/p384.asm | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b'; then
    echo "FAIL: std/crypto/p384.asm contains OS dependency or syscall/svc"
    exit 1
fi
echo "PASS: Layer 1 freestanding check (0 OS imports, 0 svc/syscall)"

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/crypto/p384.asm" as p384
emit p384.rodata
emit p384.text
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
if [ "$PROVEN_TOTAL" -lt 58 ]; then
    echo "FAIL: expected >=58 PROVEN entries across both targets (got $PROVEN_TOTAL)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on sysv_x64 and aapcs64 ($PROVEN_TOTAL total proven, 0 violated, 0 unproven, 0 findings)"

echo "=== 3. Generate Real OpenSSL secp384r1 Signatures (SHA-384 & SHA-256) + Python Reference Vectors ==="
# Generate a fresh secp384r1 private key and public key with OpenSSL
openssl ecparam -name secp384r1 -genkey -noout -out "$TMP/key.pem" 2>/dev/null
openssl ec -in "$TMP/key.pem" -pubout -outform DER -out "$TMP/pub.der" 2>/dev/null

# Sign a message digest with SHA-384 (48 bytes) via OpenSSL
printf "Kyogre NIST P-384 SHA-384 OpenSSL interop test vector" > "$TMP/msg384.bin"
openssl dgst -sha384 -binary "$TMP/msg384.bin" > "$TMP/hash384.bin"
openssl pkeyutl -sign -inkey "$TMP/key.pem" -in "$TMP/hash384.bin" -out "$TMP/sig384.der"

# Sign a message digest with SHA-256 (32 bytes, will be left-zero-padded to 48 bytes) via OpenSSL
printf "Kyogre NIST P-384 SHA-256 padded OpenSSL interop test vector" > "$TMP/msg256.bin"
openssl dgst -sha256 -binary "$TMP/msg256.bin" > "$TMP/hash256.bin"
openssl pkeyutl -sign -inkey "$TMP/key.pem" -in "$TMP/hash256.bin" -out "$TMP/sig256.der"

# Double-check both signatures with OpenSSL itself
openssl pkeyutl -verify -pubin -inkey "$TMP/pub.der" -keyform DER -in "$TMP/hash384.bin" -sigfile "$TMP/sig384.der" >/dev/null
openssl pkeyutl -verify -pubin -inkey "$TMP/pub.der" -keyform DER -in "$TMP/hash256.bin" -sigfile "$TMP/sig256.der" >/dev/null

python3 - "$TMP" "$TMP/vectors.inc" <<'PYEOF'
import hashlib, os, sys

tmp_dir = sys.argv[1]
out_inc = sys.argv[2]

p  = 0xfffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffeffffffff0000000000000000ffffffff
n  = 0xffffffffffffffffffffffffffffffffffffffffffffffffc7634d81f4372ddf581a0db248b0a77aecec196accc52973
b  = 0xb3312fa7e23ee7e4988e056be3f82d19181d9c6efe8141120314088f5013875ac656398d8a2ed19d2a85c8edd3ec2aef
Gx = 0xaa87ca22be8b05378eb1c71ef320ad746e1d3b628ba79b9859f741e082542a385502f25dbf55296c3a545e3872760ab7
Gy = 0x3617de4a96262c6f5d9e98bf9292dc29f8f41dbd289a147ce9da3113b5f0b8c00a60b1ce1d7e819d7a431d7c90ea0e5f

def pt_add(P, Q):
    if P is None: return Q
    if Q is None: return P
    x1, y1 = P
    x2, y2 = Q
    if x1 == x2:
        if (y1 + y2) % p == 0:
            return None
        lam = (3 * x1 * x1 - 3) * pow(2 * y1, -1, p) % p
    else:
        lam = (y2 - y1) * pow(x2 - x1, -1, p) % p
    x3 = (lam * lam - x1 - x2) % p
    y3 = (lam * (x1 - x3) - y1) % p
    return (x3, y3)

def pt_mul(k, P):
    R = None
    Q = P
    while k > 0:
        if k & 1:
            R = pt_add(R, Q)
        Q = pt_add(Q, Q)
        k >>= 1
    return R

def be48(x): return x.to_bytes(48, 'big')
def sec1(P): return b'\x04' + be48(P[0]) + be48(P[1])

# Minimal DER helpers for OpenSSL SubjectPublicKeyInfo and ECDSA-Sig-Value
def parse_der_tlv(data, off=0):
    tag = data[off]
    off += 1
    ln = data[off]
    off += 1
    if ln & 0x80:
        nbytes = ln & 0x7f
        ln = int.from_bytes(data[off:off+nbytes], 'big')
        off += nbytes
    return tag, data[off:off+ln], off + ln

def parse_spki_pub97(der):
    tag, body, _ = parse_der_tlv(der, 0)
    assert tag == 0x30
    _, _, off = parse_der_tlv(body, 0)  # AlgorithmIdentifier
    tag, bitstr, _ = parse_der_tlv(body, off)
    assert tag == 0x03 and bitstr[0] == 0x00
    pub = bitstr[1:]
    assert len(pub) == 97 and pub[0] == 0x04
    return pub

def parse_ecdsa_sig96(der):
    tag, body, _ = parse_der_tlv(der, 0)
    assert tag == 0x30
    tag_r, rb, off = parse_der_tlv(body, 0)
    tag_s, sb, _ = parse_der_tlv(body, off)
    assert tag_r == 0x02 and tag_s == 0x02
    r = int.from_bytes(rb, 'big')
    s = int.from_bytes(sb, 'big')
    return be48(r) + be48(s)

G = (Gx, Gy)

# 1. Known generator multiples: 1*G, 2*G, 3*G, (n-1)*G
P1G = pt_mul(1, G)
P2G = pt_mul(2, G)
P3G = pt_mul(3, G)
Pnm1G = pt_mul(n - 1, G)
assert P1G == G
assert Pnm1G == (Gx, p - Gy)

# 2. RFC 6979 Appendix A.2.6 (ECDSA P-384, SHA-384, message "sample")
x_rfc = 0x6B9D3DAD2E1B8C1C05B19875B6659F4DE23C3B667BF297BA9AA47740787137D896D5724E4C70A825F872C9EA60D2EDF5
U_rfc = (
    0xEC3A4E415B4E19A4568618029F427FA5DA9A8BC4AE92E02E06AAE5286B300C64DEF8F0EA9055866064A254515480BC13,
    0x8015D9B72D7D57244EA8EF9AC0C621896708A59367F9DFB9F54CA84B3F1C9DB1288B231C3AE0D4FE7344FD2533264720,
)
assert pt_mul(x_rfc, G) == U_rfc
h_rfc = hashlib.sha384(b"sample").digest()
k_rfc = 0x94ED910D1A099DAD3254E9242AE85ABDE4BA15168EAF0CA87A555FD56D10FBCA2907E3E83BA95368623B8C4686915CF9
r_rfc = 0x94EDBB92A5ECB8AAD4736E56C691916B3F88140666CE9FA73D64C4EA95AD133C81A648152E44ACF96E36DD1E80FABE46
s_rfc = 0x99EF4AEB15F178CEA1FE40DB2603138F130E740A19624526203B6351D0A3A94FA329C145786E679E7B82C71A38628AC8
R_rfc = pt_mul(k_rfc, G)
assert R_rfc[0] % n == r_rfc
z_rfc = int.from_bytes(h_rfc, 'big') % n
assert (pow(k_rfc, -1, n) * (z_rfc + r_rfc * x_rfc)) % n == s_rfc

# 3. Real OpenSSL secp384r1 key + SHA-384 and SHA-256 (left-zero-padded) signatures
ossl_pub97 = parse_spki_pub97(open(os.path.join(tmp_dir, "pub.der"), "rb").read())
ossl_hash384 = open(os.path.join(tmp_dir, "hash384.bin"), "rb").read()
assert len(ossl_hash384) == 48
ossl_sig384 = parse_ecdsa_sig96(open(os.path.join(tmp_dir, "sig384.der"), "rb").read())

ossl_hash256_raw = open(os.path.join(tmp_dir, "hash256.bin"), "rb").read()
assert len(ossl_hash256_raw) == 32
ossl_hash256_pad48 = b"\x00" * 16 + ossl_hash256_raw
ossl_sig256 = parse_ecdsa_sig96(open(os.path.join(tmp_dir, "sig256.der"), "rb").read())

# Cross-verify OpenSSL signatures in Python too
Qx = int.from_bytes(ossl_pub97[1:49], 'big')
Qy = int.from_bytes(ossl_pub97[49:97], 'big')
assert (Qy * Qy - (Qx**3 - 3*Qx + b)) % p == 0
for h48, s96 in [(ossl_hash384, ossl_sig384), (ossl_hash256_pad48, ossl_sig256)]:
    rv = int.from_bytes(s96[:48], 'big')
    sv = int.from_bytes(s96[48:], 'big')
    w = pow(sv, -1, n)
    u1 = (int.from_bytes(h48, 'big') % n) * w % n
    u2 = rv * w % n
    R = pt_add(pt_mul(u1, G), pt_mul(u2, (Qx, Qy)))
    assert R is not None and (R[0] % n) == rv

# 4. Negative test inputs
off_curve = sec1((U_rfc[0], (U_rfc[1] + 1) % p))
assert ((U_rfc[1] + 1)**2 - (U_rfc[0]**3 - 3*U_rfc[0] + b)) % p != 0
bad_prefix_02 = b'\x02' + be48(U_rfc[0]) + be48(U_rfc[1])
bad_prefix_03 = b'\x03' + be48(U_rfc[0]) + be48(U_rfc[1])
bad_prefix_00 = b'\x00' + be48(U_rfc[0]) + be48(U_rfc[1])
x_eq_p = b'\x04' + be48(p) + be48(U_rfc[1])
y_eq_p = b'\x04' + be48(U_rfc[0]) + be48(p)

def emit_bytes(f, label, data):
    f.write(f"{label}:\n")
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        f.write("    byte " + ", ".join(f"0x{c:02x}" for c in chunk) + "\n")

with open(out_inc, "w") as f:
    emit_bytes(f, "v_s1", be48(1))
    emit_bytes(f, "v_s2", be48(2))
    emit_bytes(f, "v_s3", be48(3))
    emit_bytes(f, "v_snm1", be48(n - 1))
    emit_bytes(f, "v_P1G", sec1(P1G))
    emit_bytes(f, "v_P2G", sec1(P2G))
    emit_bytes(f, "v_P3G", sec1(P3G))
    emit_bytes(f, "v_Pnm1G", sec1(Pnm1G))

    emit_bytes(f, "v_rfc_x", be48(x_rfc))
    emit_bytes(f, "v_rfc_U", sec1(U_rfc))
    emit_bytes(f, "v_rfc_h", h_rfc)
    emit_bytes(f, "v_rfc_k", be48(k_rfc))
    emit_bytes(f, "v_rfc_sig", be48(r_rfc) + be48(s_rfc))

    emit_bytes(f, "v_ossl_pub", ossl_pub97)
    emit_bytes(f, "v_ossl_h384", ossl_hash384)
    emit_bytes(f, "v_ossl_sig384", ossl_sig384)
    emit_bytes(f, "v_ossl_h256", ossl_hash256_pad48)
    emit_bytes(f, "v_ossl_sig256", ossl_sig256)

    emit_bytes(f, "v_zero48", b"\x00" * 48)
    emit_bytes(f, "v_n48", be48(n))
    emit_bytes(f, "v_np1_48", be48(n + 1))
    emit_bytes(f, "v_off_curve", off_curve)
    emit_bytes(f, "v_bad_prefix_02", bad_prefix_02)
    emit_bytes(f, "v_bad_prefix_03", bad_prefix_03)
    emit_bytes(f, "v_bad_prefix_00", bad_prefix_00)
    emit_bytes(f, "v_x_eq_p", x_eq_p)
    emit_bytes(f, "v_y_eq_p", y_eq_p)
    emit_bytes(f, "v_sig_r0", b"\x00" * 48 + be48(s_rfc))
    emit_bytes(f, "v_sig_s0", be48(r_rfc) + b"\x00" * 48)
    emit_bytes(f, "v_sig_rn", be48(n) + be48(s_rfc))
    emit_bytes(f, "v_sig_sn", be48(r_rfc) + be48(n))

print("PASS: Python cross-checked generator multiples, RFC 6979 A.2.6, and live OpenSSL SHA-384/SHA-256 signatures")
PYEOF

echo "=== 4. Freestanding W^X ELF64 Runtime Verification (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_p384_rt.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/crypto/p384.asm" as p384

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
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0
        frame save abi.lr, locals(buf97: u8[97], buf96: u8[96], buf48: u8[48]), align 16
            // ================================================================
            // Test 1: Known generator multiples: 1*G, 2*G, 3*G, (n-1)*G
            // ================================================================
            addr.near @a0, v_s1
            addr_stack @a1, frame.buf97
            invoke p384.p384_pubkey
            if rv ~= 1 then
                a0 = 1
                invoke exit_code
            end
            addr_stack @a0, frame.buf97
            addr.near @a1, v_P1G
            a2 = 97
            invoke mem_eq
            if rv ~= 1 then
                a0 = 2
                invoke exit_code
            end

            addr.near @a0, v_s2
            addr_stack @a1, frame.buf97
            invoke p384.p384_pubkey
            if rv ~= 1 then
                a0 = 3
                invoke exit_code
            end
            addr_stack @a0, frame.buf97
            addr.near @a1, v_P2G
            a2 = 97
            invoke mem_eq
            if rv ~= 1 then
                a0 = 4
                invoke exit_code
            end

            addr.near @a0, v_s3
            addr_stack @a1, frame.buf97
            invoke p384.p384_pubkey
            if rv ~= 1 then
                a0 = 5
                invoke exit_code
            end
            addr_stack @a0, frame.buf97
            addr.near @a1, v_P3G
            a2 = 97
            invoke mem_eq
            if rv ~= 1 then
                a0 = 6
                invoke exit_code
            end

            addr.near @a0, v_snm1
            addr_stack @a1, frame.buf97
            invoke p384.p384_pubkey
            if rv ~= 1 then
                a0 = 7
                invoke exit_code
            end
            addr_stack @a0, frame.buf97
            addr.near @a1, v_Pnm1G
            a2 = 97
            invoke mem_eq
            if rv ~= 1 then
                a0 = 8
                invoke exit_code
            end

            // ================================================================
            // Test 2: RFC 6979 A.2.6 — pubkey + sign_k + verify
            // ================================================================
            addr.near @a0, v_rfc_x
            addr_stack @a1, frame.buf97
            invoke p384.p384_pubkey
            if rv ~= 1 then
                a0 = 9
                invoke exit_code
            end
            addr_stack @a0, frame.buf97
            addr.near @a1, v_rfc_U
            a2 = 97
            invoke mem_eq
            if rv ~= 1 then
                a0 = 10
                invoke exit_code
            end

            addr.near @a0, v_rfc_x
            addr.near @a1, v_rfc_h
            addr.near @a2, v_rfc_k
            addr_stack @a3, frame.buf96
            invoke p384.p384_ecdsa_sign_k
            if rv ~= 1 then
                a0 = 11
                invoke exit_code
            end
            addr_stack @a0, frame.buf96
            addr.near @a1, v_rfc_sig
            a2 = 96
            invoke mem_eq
            if rv ~= 1 then
                a0 = 12
                invoke exit_code
            end

            addr.near @a0, v_rfc_U
            addr.near @a1, v_rfc_h
            addr_stack @a2, frame.buf96
            invoke p384.p384_ecdsa_verify
            if rv ~= 1 then
                a0 = 13
                invoke exit_code
            end

            // ================================================================
            // Test 3: Real OpenSSL secp384r1 signatures (SHA-384 & SHA-256 padded)
            // ================================================================
            addr.near @a0, v_ossl_pub
            addr.near @a1, v_ossl_h384
            addr.near @a2, v_ossl_sig384
            invoke p384.p384_ecdsa_verify
            if rv ~= 1 then
                a0 = 14
                invoke exit_code
            end

            addr.near @a0, v_ossl_pub
            addr.near @a1, v_ossl_h256
            addr.near @a2, v_ossl_sig256
            invoke p384.p384_ecdsa_verify
            if rv ~= 1 then
                a0 = 15
                invoke exit_code
            end

            // ================================================================
            // Negative Security Tests (ALL must return 0!)
            // ================================================================

            // N1: p384_pubkey rejects scalar 0, n, n+1
            addr.near @a0, v_zero48
            addr_stack @a1, frame.buf97
            invoke p384.p384_pubkey
            if rv ~= 0 then
                a0 = 20
                invoke exit_code
            end
            addr.near @a0, v_n48
            addr_stack @a1, frame.buf97
            invoke p384.p384_pubkey
            if rv ~= 0 then
                a0 = 21
                invoke exit_code
            end
            addr.near @a0, v_np1_48
            addr_stack @a1, frame.buf97
            invoke p384.p384_pubkey
            if rv ~= 0 then
                a0 = 22
                invoke exit_code
            end

            // N2: p384_ecdsa_sign_k rejects priv==0, priv==n, k==0, k==n
            addr.near @a0, v_zero48
            addr.near @a1, v_rfc_h
            addr.near @a2, v_rfc_k
            addr_stack @a3, frame.buf96
            invoke p384.p384_ecdsa_sign_k
            if rv ~= 0 then
                a0 = 23
                invoke exit_code
            end
            addr.near @a0, v_n48
            addr.near @a1, v_rfc_h
            addr.near @a2, v_rfc_k
            addr_stack @a3, frame.buf96
            invoke p384.p384_ecdsa_sign_k
            if rv ~= 0 then
                a0 = 24
                invoke exit_code
            end
            addr.near @a0, v_rfc_x
            addr.near @a1, v_rfc_h
            addr.near @a2, v_zero48
            addr_stack @a3, frame.buf96
            invoke p384.p384_ecdsa_sign_k
            if rv ~= 0 then
                a0 = 25
                invoke exit_code
            end
            addr.near @a0, v_rfc_x
            addr.near @a1, v_rfc_h
            addr.near @a2, v_n48
            addr_stack @a3, frame.buf96
            invoke p384.p384_ecdsa_sign_k
            if rv ~= 0 then
                a0 = 26
                invoke exit_code
            end

            // N3: p384_ecdsa_verify rejects r==0, s==0, r==n, s==n
            addr.near @a0, v_rfc_U
            addr.near @a1, v_rfc_h
            addr.near @a2, v_sig_r0
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 27
                invoke exit_code
            end
            addr.near @a0, v_rfc_U
            addr.near @a1, v_rfc_h
            addr.near @a2, v_sig_s0
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 28
                invoke exit_code
            end
            addr.near @a0, v_rfc_U
            addr.near @a1, v_rfc_h
            addr.near @a2, v_sig_rn
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 29
                invoke exit_code
            end
            addr.near @a0, v_rfc_U
            addr.near @a1, v_rfc_h
            addr.near @a2, v_sig_sn
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 30
                invoke exit_code
            end

            // N4: p384_ecdsa_verify rejects off-curve, bad prefixes (0x02/0x03/0x00), Qx>=p, Qy>=p, wrong pubkey
            addr.near @a0, v_off_curve
            addr.near @a1, v_rfc_h
            addr.near @a2, v_rfc_sig
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 31
                invoke exit_code
            end
            addr.near @a0, v_bad_prefix_02
            addr.near @a1, v_rfc_h
            addr.near @a2, v_rfc_sig
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 32
                invoke exit_code
            end
            addr.near @a0, v_bad_prefix_03
            addr.near @a1, v_rfc_h
            addr.near @a2, v_rfc_sig
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 33
                invoke exit_code
            end
            addr.near @a0, v_bad_prefix_00
            addr.near @a1, v_rfc_h
            addr.near @a2, v_rfc_sig
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 34
                invoke exit_code
            end
            addr.near @a0, v_x_eq_p
            addr.near @a1, v_rfc_h
            addr.near @a2, v_rfc_sig
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 35
                invoke exit_code
            end
            addr.near @a0, v_y_eq_p
            addr.near @a1, v_rfc_h
            addr.near @a2, v_rfc_sig
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 36
                invoke exit_code
            end
            addr.near @a0, v_ossl_pub
            addr.near @a1, v_rfc_h
            addr.near @a2, v_rfc_sig
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 37
                invoke exit_code
            end

            // N5: p384_ecdsa_verify rejects bit-flipped hash
            addr_stack @a0, frame.buf48
            addr.near @a1, v_rfc_h
            a2 = 48
            invoke mem_copy
            t0 = mem8[stack + frame.buf48 + 23]
            t0 ~= 1
            mem8[stack + frame.buf48 + 23] = t0
            addr.near @a0, v_rfc_U
            addr_stack @a1, frame.buf48
            addr.near @a2, v_rfc_sig
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 38
                invoke exit_code
            end

            // N6: p384_ecdsa_verify rejects bit-flipped sig (r and s)
            addr_stack @a0, frame.buf96
            addr.near @a1, v_rfc_sig
            a2 = 96
            invoke mem_copy
            t0 = mem8[stack + frame.buf96 + 11]
            t0 ~= 1
            mem8[stack + frame.buf96 + 11] = t0
            addr.near @a0, v_rfc_U
            addr.near @a1, v_rfc_h
            addr_stack @a2, frame.buf96
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 39
                invoke exit_code
            end

            addr_stack @a0, frame.buf96
            addr.near @a1, v_rfc_sig
            a2 = 96
            invoke mem_copy
            t0 = mem8[stack + frame.buf96 + 95]
            t0 ~= 1
            mem8[stack + frame.buf96 + 95] = t0
            addr.near @a0, v_rfc_U
            addr.near @a1, v_rfc_h
            addr_stack @a2, frame.buf96
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 40
                invoke exit_code
            end

            // N7: p384_ecdsa_verify rejects bit-flipped pubkey
            addr_stack @a0, frame.buf97
            addr.near @a1, v_rfc_U
            a2 = 97
            invoke mem_copy
            t0 = mem8[stack + frame.buf97 + 30]
            t0 ~= 1
            mem8[stack + frame.buf97 + 30] = t0
            addr_stack @a0, frame.buf97
            addr.near @a1, v_rfc_h
            addr.near @a2, v_rfc_sig
            invoke p384.p384_ecdsa_verify
            if rv ~= 0 then
                a0 = 41
                invoke exit_code
            end

            // All tests passed!
            a0 = 0
            invoke exit_code
        end
    end

emit p384.rodata
emit p384.text

align 8
EOF

cat "$TMP/vectors.inc" >> "$TMP/test_p384_rt.asm"

cat >> "$TMP/test_p384_rt.asm" <<'EOF'
align 0x1000
text_end:
rw_start:
    qword 0
file_end:
mem_end:
EOF

"$KYOGRE" build --target sysv_x64 "$TMP/test_p384_rt.asm" -o "$TMP/test_p384_x64"
chmod +x "$TMP/test_p384_x64"
if [ "$HOST_ARCH" = "x86_64" ]; then
    "$TMP/test_p384_x64"
    echo "PASS: sysv_x64 native W^X ELF64 runtime (gen multiples + RFC 6979 A.2.6 + OpenSSL SHA-384/SHA-256 + 22 negative tests)"
else
    "$QEMU_X64" "$TMP/test_p384_x64"
    echo "PASS: sysv_x64 QEMU W^X ELF64 runtime (gen multiples + RFC 6979 A.2.6 + OpenSSL SHA-384/SHA-256 + 22 negative tests)"
fi

"$KYOGRE" build --target aapcs64 "$TMP/test_p384_rt.asm" -o "$TMP/test_p384_a64"
chmod +x "$TMP/test_p384_a64"
if [ "$HOST_ARCH" = "aarch64" ]; then
    "$TMP/test_p384_a64"
    echo "PASS: aapcs64 native W^X ELF64 runtime (gen multiples + RFC 6979 A.2.6 + OpenSSL SHA-384/SHA-256 + 22 negative tests)"
else
    "$QEMU_A64" "$TMP/test_p384_a64"
    echo "PASS: aapcs64 QEMU W^X ELF64 runtime (gen multiples + RFC 6979 A.2.6 + OpenSSL SHA-384/SHA-256 + 22 negative tests)"
fi

echo "ALL P-384 ECDSA TESTS PASSED!"
