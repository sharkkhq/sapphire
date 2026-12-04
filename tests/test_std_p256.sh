#!/usr/bin/env bash
# tests/test_std_p256.sh — Dual-Arch (aapcs64 + sysv_x64) NIST P-256 (secp256r1) ECDH & ECDSA Suite
set -euo pipefail

KYOGRE="${KYOGRE:-./kyogre}"
QEMU_X64="${QEMU_X64:-/usr/local/bin/qemu-x86_64}"
TMP=$(mktemp -d /tmp/opencode/kyogre_p256_XXXXXX 2>/dev/null || mktemp -d /tmp/kyogre_p256_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/p256.asm" as p256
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
for f in std/crypto/p256.asm; do
    if sed 's://.*::' "$f" | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b'; then
        echo "FAIL: $f contains OS dependency or syscall/svc"
        exit 1
    fi
done
echo "PASS: Layer 1 freestanding check (0 OS imports, 0 svc/syscall)"

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/crypto/p256.asm" as p256
emit p256.rodata
emit p256.text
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
if [ "$PROVEN_TOTAL" -lt 60 ]; then
    echo "FAIL: expected >=60 PROVEN entries across both targets (got $PROVEN_TOTAL)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on sysv_x64 and aapcs64 ($PROVEN_TOTAL total proven, 0 violated, 0 unproven, 0 findings)"

echo "=== 3. Cross-Check RFC 5903 §8.1 & RFC 6979 A.2.5 Vectors in Python ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import hashlib, sys

p = 0xffffffff00000001000000000000000000000000ffffffffffffffffffffffff
n = 0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551
b = 0x5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b
Gx = 0x6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296
Gy = 0x4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5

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

def be32(x): return x.to_bytes(32, 'big')
def sec1(P): return b'\x04' + be32(P[0]) + be32(P[1])

G = (Gx, Gy)

# ---- RFC 5903 §8.1 (NIST P-256 ECDH) ----
dA = 0xC88F01F510D9AC3F70A292DAA2316DE544E9AAB8AFE84049C62A9C57862D1433
QA_exp = (
    0xDAD0B65394221CF9B051E1FECA5787D098DFE637FC90B9EF945D0C3772581180,
    0x5271A0461CDB8252D61F1C456FA3E59AB1F45B33ACCF5F58389E0577B8990BB3,
)
dB = 0xC6EF9C5D78AE012A011164ACB397CE2088685D8F06BF9BE0B283AB46476BEE53
QB_exp = (
    0xD12DFB5289C8D4F81208B70270398C342296970A0BCCB74C736FC7554494BF63,
    0x56FBF3CA366CC23E8157854C13C58D6AAC23F046ADA30F8353E74F33039872AB,
)
Z_exp = 0xD6840F6B42F6EDAFD13116E0E12565202FEF8E9ECE7DCE03812464D04B9442DE

assert pt_mul(dA, G) == QA_exp
assert pt_mul(dB, G) == QB_exp
assert pt_mul(dA, QB_exp)[0] == Z_exp
assert pt_mul(dB, QA_exp)[0] == Z_exp

# ---- RFC 6979 Appendix A.2.5 (ECDSA P-256, SHA-256) ----
x_ecdsa = 0xC9AFA9D845BA75166B5C215767B1D6934E50C3DB36E89B127B8A622B120F6721
U_exp = (
    0x60FED4BA255A9D31C961EB74C6356D68C049B8923B61FA6CE669622E60F29FB6,
    0x7903FE1008B8BC99A41AE9E95628BC64F2F1B20C2D7E9F5177A3C294D4462299,
)
assert pt_mul(x_ecdsa, G) == U_exp

h_sample = hashlib.sha256(b"sample").digest()
k_sample = 0xA6E3C57DD01ABE90086538398355DD4C3B17AA873382B0F24D6129493D8AAD60
r_sample = 0xEFD48B2AACB6A8FD1140DD9CD45E81D69D2C877B56AAF991C34D0EA84EAF3716
s_sample = 0xF7CB1C942D657C41D436C7A1B6E29F65F3E900DBB9AFF4064DC4AB2F843ACDA8

R1 = pt_mul(k_sample, G)
assert R1[0] % n == r_sample
z1 = int.from_bytes(h_sample, 'big') % n
assert (pow(k_sample, -1, n) * (z1 + r_sample * x_ecdsa)) % n == s_sample

h_test = hashlib.sha256(b"test").digest()
k_test = 0xD16B6AE827F17175E040871A1C7EC3500192C4C92677336EC2537ACAEE0008E0
r_test = 0xF1ABB023518351CD71D881567B1EA663ED3EFCF6C5132B354F28D3B0B7D38367
s_test = 0x019F4113742A2B14BD25926B49C649155F267E60D3814B4C0CC84250E46F0083

R2 = pt_mul(k_test, G)
assert R2[0] % n == r_test
z2 = int.from_bytes(h_test, 'big') % n
assert (pow(k_test, -1, n) * (z2 + r_test * x_ecdsa)) % n == s_test

# Negative test inputs
off_curve = sec1((QA_exp[0], (QA_exp[1] + 1) % p))
assert ((QA_exp[1] + 1)**2 - (QA_exp[0]**3 - 3*QA_exp[0] + b)) % p != 0
bad_prefix = b'\x02' + be32(QA_exp[0]) + be32(QA_exp[1])
x_eq_p = b'\x04' + be32(p) + be32(QA_exp[1])

def emit_bytes(f, label, data):
    f.write(f"{label}:\n")
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        f.write("    byte " + ", ".join(f"0x{c:02x}" for c in chunk) + "\n")

with open(sys.argv[1], "w") as f:
    emit_bytes(f, "v_dA", be32(dA))
    emit_bytes(f, "v_QA", sec1(QA_exp))
    emit_bytes(f, "v_dB", be32(dB))
    emit_bytes(f, "v_QB", sec1(QB_exp))
    emit_bytes(f, "v_Z",  be32(Z_exp))

    emit_bytes(f, "v_ecdsa_x", be32(x_ecdsa))
    emit_bytes(f, "v_ecdsa_U", sec1(U_exp))
    emit_bytes(f, "v_h_sample", h_sample)
    emit_bytes(f, "v_k_sample", be32(k_sample))
    emit_bytes(f, "v_sig_sample", be32(r_sample) + be32(s_sample))
    emit_bytes(f, "v_h_test", h_test)
    emit_bytes(f, "v_k_test", be32(k_test))
    emit_bytes(f, "v_sig_test", be32(r_test) + be32(s_test))

    emit_bytes(f, "v_zero32", b"\x00" * 32)
    emit_bytes(f, "v_n32", be32(n))
    emit_bytes(f, "v_np1_32", be32(n + 1))
    emit_bytes(f, "v_off_curve", off_curve)
    emit_bytes(f, "v_bad_prefix", bad_prefix)
    emit_bytes(f, "v_x_eq_p", x_eq_p)
    emit_bytes(f, "v_sig_r0", b"\x00" * 32 + be32(s_sample))
    emit_bytes(f, "v_sig_s0", be32(r_sample) + b"\x00" * 32)
    emit_bytes(f, "v_sig_rn", be32(n) + be32(s_sample))
    emit_bytes(f, "v_sig_sn", be32(r_sample) + be32(n))

print("PASS: Python cross-checked all RFC 5903 §8.1 and RFC 6979 A.2.5 vectors")
PYEOF

echo "=== 4. Freestanding W^X ELF64 Runtime Verification (aapcs64 native + sysv_x64 QEMU) ==="
cat > "$TMP/test_p256_rt.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/crypto/p256.asm" as p256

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
        frame save abi.lr, locals(buf65: u8[65], buf64: u8[64], buf32: u8[32]), align 16
            // ================================================================
            // Test 1: RFC 5903 §8.1 — Alice pubkey derivation
            // ================================================================
            addr_stack @a0, frame.buf65
            addr.near @a1, v_dA
            invoke p256.p256_pubkey
            if rv ~= 1 then
                a0 = 1
                invoke exit_code
            end
            addr_stack @a0, frame.buf65
            addr.near @a1, v_QA
            a2 = 65
            invoke mem_eq
            if rv ~= 1 then
                a0 = 2
                invoke exit_code
            end

            // ================================================================
            // Test 2: RFC 5903 §8.1 — Bob pubkey derivation
            // ================================================================
            addr_stack @a0, frame.buf65
            addr.near @a1, v_dB
            invoke p256.p256_pubkey
            if rv ~= 1 then
                a0 = 3
                invoke exit_code
            end
            addr_stack @a0, frame.buf65
            addr.near @a1, v_QB
            a2 = 65
            invoke mem_eq
            if rv ~= 1 then
                a0 = 4
                invoke exit_code
            end

            // ================================================================
            // Test 3: RFC 5903 §8.1 — Alice ECDH(dA, QB) == Z
            // ================================================================
            addr_stack @a0, frame.buf32
            addr.near @a1, v_dA
            addr.near @a2, v_QB
            invoke p256.p256_ecdh
            if rv ~= 1 then
                a0 = 5
                invoke exit_code
            end
            addr_stack @a0, frame.buf32
            addr.near @a1, v_Z
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 6
                invoke exit_code
            end

            // ================================================================
            // Test 4: RFC 5903 §8.1 — Bob ECDH(dB, QA) == Z
            // ================================================================
            addr_stack @a0, frame.buf32
            addr.near @a1, v_dB
            addr.near @a2, v_QA
            invoke p256.p256_ecdh
            if rv ~= 1 then
                a0 = 7
                invoke exit_code
            end
            addr_stack @a0, frame.buf32
            addr.near @a1, v_Z
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 8
                invoke exit_code
            end

            // ================================================================
            // Test 5: RFC 6979 A.2.5 — Keypair pubkey derivation
            // ================================================================
            addr_stack @a0, frame.buf65
            addr.near @a1, v_ecdsa_x
            invoke p256.p256_pubkey
            if rv ~= 1 then
                a0 = 9
                invoke exit_code
            end
            addr_stack @a0, frame.buf65
            addr.near @a1, v_ecdsa_U
            a2 = 65
            invoke mem_eq
            if rv ~= 1 then
                a0 = 10
                invoke exit_code
            end

            // ================================================================
            // Test 6: RFC 6979 A.2.5 — "sample" sign_k + verify
            // ================================================================
            addr_stack @a0, frame.buf64
            addr.near @a1, v_h_sample
            addr.near @a2, v_ecdsa_x
            addr.near @a3, v_k_sample
            invoke p256.p256_ecdsa_sign_k
            if rv ~= 1 then
                a0 = 11
                invoke exit_code
            end
            addr_stack @a0, frame.buf64
            addr.near @a1, v_sig_sample
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 12
                invoke exit_code
            end
            addr.near @a0, v_ecdsa_U
            addr.near @a1, v_h_sample
            addr_stack @a2, frame.buf64
            invoke p256.p256_ecdsa_verify
            if rv ~= 1 then
                a0 = 13
                invoke exit_code
            end

            // ================================================================
            // Test 7: RFC 6979 A.2.5 — "test" sign_k + verify
            // ================================================================
            addr_stack @a0, frame.buf64
            addr.near @a1, v_h_test
            addr.near @a2, v_ecdsa_x
            addr.near @a3, v_k_test
            invoke p256.p256_ecdsa_sign_k
            if rv ~= 1 then
                a0 = 14
                invoke exit_code
            end
            addr_stack @a0, frame.buf64
            addr.near @a1, v_sig_test
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 15
                invoke exit_code
            end
            addr.near @a0, v_ecdsa_U
            addr.near @a1, v_h_test
            addr_stack @a2, frame.buf64
            invoke p256.p256_ecdsa_verify
            if rv ~= 1 then
                a0 = 16
                invoke exit_code
            end

            // ================================================================
            // Negative Security Tests (ALL must return 0!)
            // ================================================================

            // N1: p256_pubkey rejects scalar 0, n, n+1
            addr_stack @a0, frame.buf65
            addr.near @a1, v_zero32
            invoke p256.p256_pubkey
            if rv ~= 0 then
                a0 = 20
                invoke exit_code
            end
            addr_stack @a0, frame.buf65
            addr.near @a1, v_n32
            invoke p256.p256_pubkey
            if rv ~= 0 then
                a0 = 21
                invoke exit_code
            end
            addr_stack @a0, frame.buf65
            addr.near @a1, v_np1_32
            invoke p256.p256_pubkey
            if rv ~= 0 then
                a0 = 22
                invoke exit_code
            end

            // N2: p256_ecdh rejects scalar 0, scalar n, off-curve, bad prefix, X == p
            addr_stack @a0, frame.buf32
            addr.near @a1, v_zero32
            addr.near @a2, v_QB
            invoke p256.p256_ecdh
            if rv ~= 0 then
                a0 = 23
                invoke exit_code
            end
            addr_stack @a0, frame.buf32
            addr.near @a1, v_n32
            addr.near @a2, v_QB
            invoke p256.p256_ecdh
            if rv ~= 0 then
                a0 = 24
                invoke exit_code
            end
            addr_stack @a0, frame.buf32
            addr.near @a1, v_dA
            addr.near @a2, v_off_curve
            invoke p256.p256_ecdh
            if rv ~= 0 then
                a0 = 25
                invoke exit_code
            end
            addr_stack @a0, frame.buf32
            addr.near @a1, v_dA
            addr.near @a2, v_bad_prefix
            invoke p256.p256_ecdh
            if rv ~= 0 then
                a0 = 26
                invoke exit_code
            end
            addr_stack @a0, frame.buf32
            addr.near @a1, v_dA
            addr.near @a2, v_x_eq_p
            invoke p256.p256_ecdh
            if rv ~= 0 then
                a0 = 27
                invoke exit_code
            end

            // N3: p256_ecdsa_sign_k rejects priv==0, priv==n, k==0, k==n
            addr_stack @a0, frame.buf64
            addr.near @a1, v_h_sample
            addr.near @a2, v_zero32
            addr.near @a3, v_k_sample
            invoke p256.p256_ecdsa_sign_k
            if rv ~= 0 then
                a0 = 28
                invoke exit_code
            end
            addr_stack @a0, frame.buf64
            addr.near @a1, v_h_sample
            addr.near @a2, v_n32
            addr.near @a3, v_k_sample
            invoke p256.p256_ecdsa_sign_k
            if rv ~= 0 then
                a0 = 29
                invoke exit_code
            end
            addr_stack @a0, frame.buf64
            addr.near @a1, v_h_sample
            addr.near @a2, v_ecdsa_x
            addr.near @a3, v_zero32
            invoke p256.p256_ecdsa_sign_k
            if rv ~= 0 then
                a0 = 30
                invoke exit_code
            end
            addr_stack @a0, frame.buf64
            addr.near @a1, v_h_sample
            addr.near @a2, v_ecdsa_x
            addr.near @a3, v_n32
            invoke p256.p256_ecdsa_sign_k
            if rv ~= 0 then
                a0 = 31
                invoke exit_code
            end

            // N4: p256_ecdsa_verify rejects r==0, s==0, r==n, s==n
            addr.near @a0, v_ecdsa_U
            addr.near @a1, v_h_sample
            addr.near @a2, v_sig_r0
            invoke p256.p256_ecdsa_verify
            if rv ~= 0 then
                a0 = 32
                invoke exit_code
            end
            addr.near @a0, v_ecdsa_U
            addr.near @a1, v_h_sample
            addr.near @a2, v_sig_s0
            invoke p256.p256_ecdsa_verify
            if rv ~= 0 then
                a0 = 33
                invoke exit_code
            end
            addr.near @a0, v_ecdsa_U
            addr.near @a1, v_h_sample
            addr.near @a2, v_sig_rn
            invoke p256.p256_ecdsa_verify
            if rv ~= 0 then
                a0 = 34
                invoke exit_code
            end
            addr.near @a0, v_ecdsa_U
            addr.near @a1, v_h_sample
            addr.near @a2, v_sig_sn
            invoke p256.p256_ecdsa_verify
            if rv ~= 0 then
                a0 = 35
                invoke exit_code
            end

            // N5: p256_ecdsa_verify rejects off-curve pubkey, bad prefix pubkey, wrong pubkey
            addr.near @a0, v_off_curve
            addr.near @a1, v_h_sample
            addr.near @a2, v_sig_sample
            invoke p256.p256_ecdsa_verify
            if rv ~= 0 then
                a0 = 36
                invoke exit_code
            end
            addr.near @a0, v_bad_prefix
            addr.near @a1, v_h_sample
            addr.near @a2, v_sig_sample
            invoke p256.p256_ecdsa_verify
            if rv ~= 0 then
                a0 = 37
                invoke exit_code
            end
            addr.near @a0, v_QA
            addr.near @a1, v_h_sample
            addr.near @a2, v_sig_sample
            invoke p256.p256_ecdsa_verify
            if rv ~= 0 then
                a0 = 38
                invoke exit_code
            end

            // N6: p256_ecdsa_verify rejects bit-flipped hash
            addr_stack @a0, frame.buf32
            addr.near @a1, v_h_sample
            a2 = 32
            invoke mem_copy
            t0 = mem8[stack + frame.buf32 + 15]
            t0 ~= 1
            mem8[stack + frame.buf32 + 15] = t0
            addr.near @a0, v_ecdsa_U
            addr_stack @a1, frame.buf32
            addr.near @a2, v_sig_sample
            invoke p256.p256_ecdsa_verify
            if rv ~= 0 then
                a0 = 39
                invoke exit_code
            end

            // N7: p256_ecdsa_verify rejects bit-flipped sig (r and s)
            addr_stack @a0, frame.buf64
            addr.near @a1, v_sig_sample
            a2 = 64
            invoke mem_copy
            t0 = mem8[stack + frame.buf64 + 7]
            t0 ~= 1
            mem8[stack + frame.buf64 + 7] = t0
            addr.near @a0, v_ecdsa_U
            addr.near @a1, v_h_sample
            addr_stack @a2, frame.buf64
            invoke p256.p256_ecdsa_verify
            if rv ~= 0 then
                a0 = 40
                invoke exit_code
            end

            addr_stack @a0, frame.buf64
            addr.near @a1, v_sig_sample
            a2 = 64
            invoke mem_copy
            t0 = mem8[stack + frame.buf64 + 63]
            t0 ~= 1
            mem8[stack + frame.buf64 + 63] = t0
            addr.near @a0, v_ecdsa_U
            addr.near @a1, v_h_sample
            addr_stack @a2, frame.buf64
            invoke p256.p256_ecdsa_verify
            if rv ~= 0 then
                a0 = 41
                invoke exit_code
            end

            // N8: p256_ecdsa_verify rejects bit-flipped pubkey
            addr_stack @a0, frame.buf65
            addr.near @a1, v_ecdsa_U
            a2 = 65
            invoke mem_copy
            t0 = mem8[stack + frame.buf65 + 20]
            t0 ~= 1
            mem8[stack + frame.buf65 + 20] = t0
            addr_stack @a0, frame.buf65
            addr.near @a1, v_h_sample
            addr.near @a2, v_sig_sample
            invoke p256.p256_ecdsa_verify
            if rv ~= 0 then
                a0 = 42
                invoke exit_code
            end

            // All tests passed!
            a0 = 0
            invoke exit_code
        end
    end

emit p256.rodata
emit p256.text

align 8
EOF

cat "$TMP/vectors.inc" >> "$TMP/test_p256_rt.asm"

cat >> "$TMP/test_p256_rt.asm" <<'EOF'
align 0x1000
text_end:
rw_start:
    qword 0
file_end:
mem_end:
EOF

"$KYOGRE" build --target aapcs64 "$TMP/test_p256_rt.asm" -o "$TMP/test_p256_a64"
chmod +x "$TMP/test_p256_a64"
"$TMP/test_p256_a64"
echo "PASS: aapcs64 native W^X ELF64 runtime (RFC 5903 ECDH + RFC 6979 ECDSA + 22 negative tests)"

"$KYOGRE" build --target sysv_x64 "$TMP/test_p256_rt.asm" -o "$TMP/test_p256_x64"
chmod +x "$TMP/test_p256_x64"
"$QEMU_X64" "$TMP/test_p256_x64"
echo "PASS: sysv_x64 QEMU W^X ELF64 runtime (RFC 5903 ECDH + RFC 6979 ECDSA + 22 negative tests)"

echo "ALL P-256 ECDH & ECDSA TESTS PASSED!"
