#!/usr/bin/env bash
# tests/test_std_rsa_verify.sh — Dual-Arch (aapcs64 + sysv_x64) RFC 8017 RSA-2048/4096 Verification Suite
# Tests RSASSA-PSS (SHA-256, SHA-384 & SHA-512, MGF1, sLen=hLen) and strict RSASSA-PKCS1-v1_5 (SHA-256, SHA-384 & SHA-512).
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
if [ -z "${QEMU_X64+x}" ]; then
    if [ "$(uname -m)" = "x86_64" ]; then
        QEMU_X64=""
    else
        QEMU_X64="$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)"
    fi
fi
TMP=$(mktemp -d /tmp/opencode/sapphire_rsa_XXXXXX 2>/dev/null || mktemp -d /tmp/sapphire_rsa_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/sha256.hydro" as s256
import "std/crypto/sha512.hydro" as s512
import "std/crypto/rsa_verify.hydro" as rsa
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

# Layer 1 freestanding check: zero OS imports, zero svc/syscall instructions
if sed 's://.*::' std/crypto/rsa_verify.hydro | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b'; then
    echo "FAIL: std/crypto/rsa_verify.hydro contains OS dependency or syscall/svc"
    exit 1
fi
echo "PASS: Layer 1 freestanding check (0 OS imports, 0 svc/syscall)"

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/crypto/sha256.hydro" as s256
import "std/crypto/sha512.hydro" as s512
import "std/crypto/rsa_verify.hydro" as rsa
emit s512.rodata
emit rsa.rodata
emit s256.text
emit s512.text
emit rsa.text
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
if [ "$PROVEN_TOTAL" -lt 76 ]; then
    echo "FAIL: expected >=76 PROVEN entries across both targets (got $PROVEN_TOTAL)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on sysv_x64 and aapcs64 ($PROVEN_TOTAL total proven, 0 violated, 0 unproven, 0 findings)"

echo "=== 3. Generate Real RSA-2048 & RSA-4096 Keys + OpenSSL/RFC 8017 Signatures ==="
python3 - "$TMP" "$TMP/vectors.inc" <<'PYEOF'
import hashlib, os, re, subprocess, sys

tmp_dir = sys.argv[1]
out_inc = sys.argv[2]

def gen_rsa_key(bits: int, name: str):
    pem = os.path.join(tmp_dir, f"{name}.pem")
    subprocess.run(["openssl", "genrsa", "-out", pem, str(bits)],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    txt = subprocess.check_output(["openssl", "rsa", "-in", pem, "-text", "-noout"], text=True)
    def parse_hex_field(label: str) -> int:
        m = re.search(rf"{label}:\s*\n((?:\s+[0-9a-fA-F:]+\n)+)", txt)
        assert m, f"failed to parse {label}"
        hex_str = re.sub(r"[^0-9a-fA-F]", "", m.group(1))
        return int(hex_str, 16)
    n = parse_hex_field("modulus")
    d = parse_hex_field("privateExponent")
    m_e = re.search(r"publicExponent:\s*(\d+)", txt)
    e = int(m_e.group(1))
    assert n.bit_length() == bits
    return pem, n, e, d

def openssl_sign_pss(pem: str, msg: bytes, digest: str, saltlen: int) -> bytes:
    msg_p = os.path.join(tmp_dir, "msg.bin")
    sig_p = os.path.join(tmp_dir, "sig.bin")
    with open(msg_p, "wb") as f:
        f.write(msg)
    subprocess.run([
        "openssl", "dgst", f"-{digest}", "-sign", pem,
        "-sigopt", "rsa_padding_mode:pss",
        "-sigopt", f"rsa_pss_saltlen:{saltlen}",
        "-sigopt", f"rsa_mgf1_md:{digest}",
        "-out", sig_p, msg_p
    ], check=True)
    with open(sig_p, "rb") as f:
        return f.read()

def openssl_sign_pkcs1(pem: str, msg: bytes, digest: str) -> bytes:
    msg_p = os.path.join(tmp_dir, "msg.bin")
    sig_p = os.path.join(tmp_dir, "sig.bin")
    with open(msg_p, "wb") as f:
        f.write(msg)
    subprocess.run([
        "openssl", "dgst", f"-{digest}", "-sign", pem,
        "-out", sig_p, msg_p
    ], check=True)
    with open(sig_p, "rb") as f:
        return f.read()

def mgf1(seed: bytes, mask_len: int, hash_fn) -> bytes:
    out = bytearray()
    ctr = 0
    while len(out) < mask_len:
        out.extend(hash_fn(seed + ctr.to_bytes(4, "big")).digest())
        ctr += 1
    return bytes(out[:mask_len])

def emsa_pss_encode(msg: bytes, em_bits: int, hash_fn, s_len: int, trailer: int = 0xBC) -> bytes:
    h_len = hash_fn().digest_size
    em_len = (em_bits + 7) // 8
    m_hash = hash_fn(msg).digest()
    salt = bytes((i * 17 + 3) & 0xff for i in range(s_len))
    h = hash_fn(b"\x00" * 8 + m_hash + salt).digest()
    ps = b"\x00" * (em_len - s_len - h_len - 2)
    db = ps + b"\x01" + salt
    db_mask = mgf1(h, em_len - h_len - 1, hash_fn)
    masked_db = bytearray(a ^ b for a, b in zip(db, db_mask))
    unused = 8 * em_len - em_bits
    if unused:
        masked_db[0] &= (0xFF >> unused)
    return bytes(masked_db) + h + bytes([trailer])

def emit_bytes(name: str, data: bytes) -> str:
    lines = [f"{name}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("    byte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

msg = b"Sapphire Wave 4 Lane 3: RFC 8017 RSA-2048/4096 PSS & PKCS#1 v1.5 test vector!"
msg_flip = bytearray(msg)
msg_flip[12] ^= 0x01
msg_flip = bytes(msg_flip)

# 1. Real RSA-2048 key (e = 65537)
pem2048, n2048, e2048, d2048 = gen_rsa_key(2048, "rsa2048")
assert e2048 == 65537
n2048_bytes = n2048.to_bytes(256, "big")
n2048_even = bytearray(n2048_bytes)
n2048_even[-1] &= 0xFE
n2048_even = bytes(n2048_even)

sig2048_pss256 = openssl_sign_pss(pem2048, msg, "sha256", 32)
sig2048_pss384 = openssl_sign_pss(pem2048, msg, "sha384", 48)
sig2048_pss512 = openssl_sign_pss(pem2048, msg, "sha512", 64)
sig2048_pkcs1  = openssl_sign_pkcs1(pem2048, msg, "sha256")
sig2048_pkcs1_384 = openssl_sign_pkcs1(pem2048, msg, "sha384")
sig2048_pkcs1_512 = openssl_sign_pkcs1(pem2048, msg, "sha512")
assert all(len(s) == 256 for s in (sig2048_pss256, sig2048_pss384, sig2048_pss512, sig2048_pkcs1, sig2048_pkcs1_384, sig2048_pkcs1_512))

# Expected EM for direct rsa_modexp_pub verification
em2048_pkcs1_exp = pow(int.from_bytes(sig2048_pkcs1, "big"), e2048, n2048).to_bytes(256, "big")

# Bit-flipped signatures
def flip_sig(s: bytes) -> bytes:
    b = bytearray(s)
    b[100] ^= 0x80
    return bytes(b)

sig2048_pss256_flip    = flip_sig(sig2048_pss256)
sig2048_pss384_flip    = flip_sig(sig2048_pss384)
sig2048_pkcs1_384_flip = flip_sig(sig2048_pkcs1_384)
sig2048_pkcs1_512_flip = flip_sig(sig2048_pkcs1_512)

# Bad 0xBC trailer (signed with real d2048 so RSA decrypts cleanly to trailer 0xBD)
em_bad_bc = emsa_pss_encode(msg, 2047, hashlib.sha256, 32, trailer=0xBD)
sig2048_bad_bc = pow(int.from_bytes(em_bad_bc, "big"), d2048, n2048).to_bytes(256, "big")

em_bad_bc_384 = emsa_pss_encode(msg, 2047, hashlib.sha384, 48, trailer=0xBD)
sig2048_pss384_bad_bc = pow(int.from_bytes(em_bad_bc_384, "big"), d2048, n2048).to_bytes(256, "big")

# Wrong salt length (signed with real d2048)
em_bad_slen = emsa_pss_encode(msg, 2047, hashlib.sha256, 20, trailer=0xBC)
sig2048_bad_slen = pow(int.from_bytes(em_bad_slen, "big"), d2048, n2048).to_bytes(256, "big")

em_bad_slen_384 = emsa_pss_encode(msg, 2047, hashlib.sha384, 32, trailer=0xBC)
sig2048_pss384_bad_slen = pow(int.from_bytes(em_bad_slen_384, "big"), d2048, n2048).to_bytes(256, "big")

# Bleichenbacher trailing-garbage PKCS#1 blocks (valid DigestInfo + hash placed early, followed by garbage!)
digest_info_sha256 = bytes.fromhex("3031300d060960864801650304020105000420")
digest_info_sha384 = bytes.fromhex("3041300d060960864801650304020205000430")
digest_info_sha512 = bytes.fromhex("3051300d060960864801650304020305000440")

def make_bleich_sig(di: bytes, mh: bytes) -> bytes:
    t_der = di + mh
    em = b"\x00\x01" + (b"\xff" * 8) + b"\x00" + t_der + (b"\xaa" * (256 - 2 - 8 - 1 - len(t_der)))
    assert len(em) == 256
    return pow(int.from_bytes(em, "big"), d2048, n2048).to_bytes(256, "big")

sig2048_bleich     = make_bleich_sig(digest_info_sha256, hashlib.sha256(msg).digest())
sig2048_bleich_384 = make_bleich_sig(digest_info_sha384, hashlib.sha384(msg).digest())
sig2048_bleich_512 = make_bleich_sig(digest_info_sha512, hashlib.sha512(msg).digest())

# 2. Real RSA-4096 key (e = 65537)
pem4096, n4096, e4096, d4096 = gen_rsa_key(4096, "rsa4096")
assert e4096 == 65537
n4096_bytes = n4096.to_bytes(512, "big")

sig4096_pss256    = openssl_sign_pss(pem4096, msg, "sha256", 32)
sig4096_pss384    = openssl_sign_pss(pem4096, msg, "sha384", 48)
sig4096_pkcs1     = openssl_sign_pkcs1(pem4096, msg, "sha256")
sig4096_pkcs1_384 = openssl_sign_pkcs1(pem4096, msg, "sha384")
sig4096_pkcs1_512 = openssl_sign_pkcs1(pem4096, msg, "sha512")
assert all(len(s) == 512 for s in (sig4096_pss256, sig4096_pss384, sig4096_pkcs1, sig4096_pkcs1_384, sig4096_pkcs1_512))

with open(out_inc, "w") as f:
    f.write(f"MSG_LEN = {len(msg)}\n")
    f.write(emit_bytes("msg_valid", msg))
    f.write(emit_bytes("msg_flip", msg_flip))
    f.write(emit_bytes("n2048", n2048_bytes))
    f.write(emit_bytes("n2048_even", n2048_even))
    f.write(emit_bytes("sig2048_pss256", sig2048_pss256))
    f.write(emit_bytes("sig2048_pss256_flip", sig2048_pss256_flip))
    f.write(emit_bytes("sig2048_pss384", sig2048_pss384))
    f.write(emit_bytes("sig2048_pss384_flip", sig2048_pss384_flip))
    f.write(emit_bytes("sig2048_pss512", sig2048_pss512))
    f.write(emit_bytes("sig2048_pkcs1", sig2048_pkcs1))
    f.write(emit_bytes("sig2048_pkcs1_384", sig2048_pkcs1_384))
    f.write(emit_bytes("sig2048_pkcs1_384_flip", sig2048_pkcs1_384_flip))
    f.write(emit_bytes("sig2048_pkcs1_512", sig2048_pkcs1_512))
    f.write(emit_bytes("sig2048_pkcs1_512_flip", sig2048_pkcs1_512_flip))
    f.write(emit_bytes("em2048_pkcs1_exp", em2048_pkcs1_exp))
    f.write(emit_bytes("sig2048_bad_bc", sig2048_bad_bc))
    f.write(emit_bytes("sig2048_pss384_bad_bc", sig2048_pss384_bad_bc))
    f.write(emit_bytes("sig2048_bad_slen", sig2048_bad_slen))
    f.write(emit_bytes("sig2048_pss384_bad_slen", sig2048_pss384_bad_slen))
    f.write(emit_bytes("sig2048_bleich", sig2048_bleich))
    f.write(emit_bytes("sig2048_bleich_384", sig2048_bleich_384))
    f.write(emit_bytes("sig2048_bleich_512", sig2048_bleich_512))
    f.write(emit_bytes("n4096", n4096_bytes))
    f.write(emit_bytes("sig4096_pss256", sig4096_pss256))
    f.write(emit_bytes("sig4096_pss384", sig4096_pss384))
    f.write(emit_bytes("sig4096_pkcs1", sig4096_pkcs1))
    f.write(emit_bytes("sig4096_pkcs1_384", sig4096_pkcs1_384))
    f.write(emit_bytes("sig4096_pkcs1_512", sig4096_pkcs1_512))

print("PASS: Generated real RSA-2048 & RSA-4096 keys and OpenSSL-verified signatures")
PYEOF

echo "=== 4. Freestanding W^X ELF64 Runtime Verification (aapcs64 + sysv_x64) ==="
cat > "$TMP/test_rsa_rt.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/crypto/sha256.hydro" as s256
import "std/crypto/sha512.hydro" as s512
import "std/crypto/rsa_verify.hydro" as rsa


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

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv @ abi.ret0
        let tmp @ abi.t0
        let pp @ abi.s0

        frame save abi.lr, abi.s0, locals(params: rsa.RsaVerifyParams, mp: rsa.ModexpPubParams), align 16
            addr_stack @pp, frame.params

            // ---- Test 1: Direct rsa_modexp_pub (RSA-2048, e=65537) ----
            addr_stack @a0, frame.mp
            addr.near @tmp, em_out
            mem64[a0 + rsa.ModexpPubParams.out] = tmp
            addr.near @tmp, sig2048_pkcs1
            mem64[a0 + rsa.ModexpPubParams.sig] = tmp
            addr.near @tmp, n2048
            mem64[a0 + rsa.ModexpPubParams.mod_n] = tmp
            tmp = 256
            mem64[a0 + rsa.ModexpPubParams.mod_len] = tmp
            movi @tmp, 65537
            mem64[a0 + rsa.ModexpPubParams.exp_e] = tmp
            invoke rsa.rsa_modexp_pub
            if rv ~= 1 then
                a0 = 1
                invoke exit_code
            end
            addr.near @a0, em_out
            addr.near @a1, em2048_pkcs1_exp
            a2 = 256
            invoke mem_eq
            if rv ~= 1 then
                a0 = 2
                invoke exit_code
            end

            // ---- Test 2: Valid RSA-2048 verify_pss_sha256 -> 1 ----
            addr.near @tmp, n2048
            mem64[pp + rsa.RsaVerifyParams.mod_n] = tmp
            tmp = 256
            mem64[pp + rsa.RsaVerifyParams.mod_len] = tmp
            movi @tmp, 65537
            mem64[pp + rsa.RsaVerifyParams.exp_e] = tmp
            addr.near @tmp, sig2048_pss256
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            tmp = 256
            mem64[pp + rsa.RsaVerifyParams.sig_len] = tmp
            addr.near @tmp, msg_valid
            mem64[pp + rsa.RsaVerifyParams.msg] = tmp
            tmp = MSG_LEN
            mem64[pp + rsa.RsaVerifyParams.msg_len] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha256
            if rv ~= 1 then
                a0 = 3
                invoke exit_code
            end

            // ---- Test 3: Valid RSA-2048 verify_pss_sha512 -> 1 ----
            addr.near @tmp, sig2048_pss512
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha512
            if rv ~= 1 then
                a0 = 4
                invoke exit_code
            end

            // ---- Test 4: Valid RSA-2048 verify_pkcs1_sha256 -> 1 ----
            addr.near @tmp, sig2048_pkcs1
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha256
            if rv ~= 1 then
                a0 = 5
                invoke exit_code
            end

            // ---- Test 5: Valid RSA-4096 verify_pss_sha256 -> 1 ----
            addr.near @tmp, n4096
            mem64[pp + rsa.RsaVerifyParams.mod_n] = tmp
            tmp = 512
            mem64[pp + rsa.RsaVerifyParams.mod_len] = tmp
            addr.near @tmp, sig4096_pss256
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            tmp = 512
            mem64[pp + rsa.RsaVerifyParams.sig_len] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha256
            if rv ~= 1 then
                a0 = 6
                invoke exit_code
            end

            // ---- Test 6: Valid RSA-4096 verify_pkcs1_sha256 -> 1 ----
            addr.near @tmp, sig4096_pkcs1
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha256
            if rv ~= 1 then
                a0 = 7
                invoke exit_code
            end

            // ---- Negative Test 7: Bit-flipped message -> 0 (PSS-256, PSS-512, PKCS1-256) ----
            addr.near @tmp, n2048
            mem64[pp + rsa.RsaVerifyParams.mod_n] = tmp
            tmp = 256
            mem64[pp + rsa.RsaVerifyParams.mod_len] = tmp
            mem64[pp + rsa.RsaVerifyParams.sig_len] = tmp
            addr.near @tmp, msg_flip
            mem64[pp + rsa.RsaVerifyParams.msg] = tmp

            addr.near @tmp, sig2048_pss256
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha256
            if rv ~= 0 then
                a0 = 8
                invoke exit_code
            end

            addr.near @tmp, sig2048_pss512
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha512
            if rv ~= 0 then
                a0 = 9
                invoke exit_code
            end

            addr.near @tmp, sig2048_pkcs1
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha256
            if rv ~= 0 then
                a0 = 10
                invoke exit_code
            end

            // Restore valid message
            addr.near @tmp, msg_valid
            mem64[pp + rsa.RsaVerifyParams.msg] = tmp

            // ---- Negative Test 8: Bit-flipped signature -> 0 ----
            addr.near @tmp, sig2048_pss256_flip
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha256
            if rv ~= 0 then
                a0 = 11
                invoke exit_code
            end

            // ---- Negative Test 9: sig >= N (sig == N) -> 0 ----
            addr.near @tmp, n2048
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha256
            if rv ~= 0 then
                a0 = 12
                invoke exit_code
            end

            // ---- Negative Test 10: Even modulus -> 0 ----
            addr.near @tmp, n2048_even
            mem64[pp + rsa.RsaVerifyParams.mod_n] = tmp
            addr.near @tmp, sig2048_pss256
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha256
            if rv ~= 0 then
                a0 = 13
                invoke exit_code
            end

            // Restore valid n2048
            addr.near @tmp, n2048
            mem64[pp + rsa.RsaVerifyParams.mod_n] = tmp

            // ---- Negative Test 11: Bad 0xBC trailer (0xBD) -> 0 ----
            addr.near @tmp, sig2048_bad_bc
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha256
            if rv ~= 0 then
                a0 = 14
                invoke exit_code
            end

            // ---- Negative Test 12: Bleichenbacher trailing-garbage PKCS#1 block -> 0 ----
            addr.near @tmp, sig2048_bleich
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha256
            if rv ~= 0 then
                a0 = 15
                invoke exit_code
            end

            // ---- Negative Test 13: Wrong PSS salt length (sLen=20 != 32) -> 0 ----
            addr.near @tmp, sig2048_bad_slen
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha256
            if rv ~= 0 then
                a0 = 16
                invoke exit_code
            end

            // ---- Negative Test 14: sig_len != mod_len -> 0 ----
            addr.near @tmp, sig2048_pss256
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            tmp = 255
            mem64[pp + rsa.RsaVerifyParams.sig_len] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha256
            if rv ~= 0 then
                a0 = 17
                invoke exit_code
            end

            // ---- Negative Test 15: Invalid even exponent (e=2) -> 0 ----
            tmp = 256
            mem64[pp + rsa.RsaVerifyParams.sig_len] = tmp
            tmp = 2
            mem64[pp + rsa.RsaVerifyParams.exp_e] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha256
            if rv ~= 0 then
                a0 = 18
                invoke exit_code
            end

            // Restore e = 65537, n2048, msg_valid
            movi @tmp, 65537
            mem64[pp + rsa.RsaVerifyParams.exp_e] = tmp

            // ---- Test 16: Valid RSA-2048 verify_pss_sha384 -> 1 ----
            addr.near @tmp, sig2048_pss384
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha384
            if rv ~= 1 then
                a0 = 19
                invoke exit_code
            end

            // ---- Test 17: Valid RSA-2048 verify_pkcs1_sha384 -> 1 ----
            addr.near @tmp, sig2048_pkcs1_384
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha384
            if rv ~= 1 then
                a0 = 20
                invoke exit_code
            end

            // ---- Test 18: Valid RSA-2048 verify_pkcs1_sha512 -> 1 ----
            addr.near @tmp, sig2048_pkcs1_512
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha512
            if rv ~= 1 then
                a0 = 21
                invoke exit_code
            end

            // ---- Test 19: Valid RSA-4096 PSS-SHA384, PKCS1-SHA384, PKCS1-SHA512 -> 1 ----
            addr.near @tmp, n4096
            mem64[pp + rsa.RsaVerifyParams.mod_n] = tmp
            tmp = 512
            mem64[pp + rsa.RsaVerifyParams.mod_len] = tmp
            mem64[pp + rsa.RsaVerifyParams.sig_len] = tmp

            addr.near @tmp, sig4096_pss384
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha384
            if rv ~= 1 then
                a0 = 22
                invoke exit_code
            end

            addr.near @tmp, sig4096_pkcs1_384
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha384
            if rv ~= 1 then
                a0 = 23
                invoke exit_code
            end

            addr.near @tmp, sig4096_pkcs1_512
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha512
            if rv ~= 1 then
                a0 = 24
                invoke exit_code
            end

            // Restore n2048
            addr.near @tmp, n2048
            mem64[pp + rsa.RsaVerifyParams.mod_n] = tmp
            tmp = 256
            mem64[pp + rsa.RsaVerifyParams.mod_len] = tmp
            mem64[pp + rsa.RsaVerifyParams.sig_len] = tmp

            // ---- Negative Test 20: Bit-flipped message -> 0 (PSS-384, PKCS1-384, PKCS1-512) ----
            addr.near @tmp, msg_flip
            mem64[pp + rsa.RsaVerifyParams.msg] = tmp

            addr.near @tmp, sig2048_pss384
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha384
            if rv ~= 0 then
                a0 = 25
                invoke exit_code
            end

            addr.near @tmp, sig2048_pkcs1_384
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha384
            if rv ~= 0 then
                a0 = 26
                invoke exit_code
            end

            addr.near @tmp, sig2048_pkcs1_512
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha512
            if rv ~= 0 then
                a0 = 27
                invoke exit_code
            end

            // Restore valid message
            addr.near @tmp, msg_valid
            mem64[pp + rsa.RsaVerifyParams.msg] = tmp

            // ---- Negative Test 21: Bit-flipped signatures -> 0 (PSS-384, PKCS1-384, PKCS1-512) ----
            addr.near @tmp, sig2048_pss384_flip
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha384
            if rv ~= 0 then
                a0 = 28
                invoke exit_code
            end

            addr.near @tmp, sig2048_pkcs1_384_flip
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha384
            if rv ~= 0 then
                a0 = 29
                invoke exit_code
            end

            addr.near @tmp, sig2048_pkcs1_512_flip
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha512
            if rv ~= 0 then
                a0 = 30
                invoke exit_code
            end

            // ---- Negative Test 22: Tampered padding (PSS-384 bad 0xBC, bad sLen; PKCS1-384/512 Bleichenbacher) -> 0 ----
            addr.near @tmp, sig2048_pss384_bad_bc
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha384
            if rv ~= 0 then
                a0 = 31
                invoke exit_code
            end

            addr.near @tmp, sig2048_pss384_bad_slen
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha384
            if rv ~= 0 then
                a0 = 32
                invoke exit_code
            end

            addr.near @tmp, sig2048_bleich_384
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha384
            if rv ~= 0 then
                a0 = 33
                invoke exit_code
            end

            addr.near @tmp, sig2048_bleich_512
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha512
            if rv ~= 0 then
                a0 = 34
                invoke exit_code
            end

            // ---- Negative Test 23: Cross-algorithm rejection -> 0 ----
            addr.near @tmp, sig2048_pkcs1_384
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha512
            if rv ~= 0 then
                a0 = 35
                invoke exit_code
            end

            addr.near @tmp, sig2048_pkcs1_512
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pkcs1_sha384
            if rv ~= 0 then
                a0 = 36
                invoke exit_code
            end

            addr.near @tmp, sig2048_pss512
            mem64[pp + rsa.RsaVerifyParams.sig] = tmp
            a0 = pp
            invoke rsa.verify_pss_sha384
            if rv ~= 0 then
                a0 = 37
                invoke exit_code
            end

            a0 = 0
            invoke exit_code
        end
    end

emit s512.rodata
emit rsa.rodata
emit s256.text
emit s512.text
emit rsa.text

align 16
EOF

cat "$TMP/vectors.inc" >> "$TMP/test_rsa_rt.asm"

cat >> "$TMP/test_rsa_rt.asm" <<'EOF'
align 0x1000
text_end:

rw_start:
em_out: fill 512, 0
file_end:
mem_end:
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/test_rsa_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 W^X ELF64 runtime (RSA-2048 & RSA-4096 PSS-SHA256/384/512, PKCS1-SHA256/384/512 + all negative security tests)"

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_rsa_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
if [ -n "$QEMU_X64" ]; then
    "$QEMU_X64" "$TMP/test_x64"
else
    "$TMP/test_x64"
fi
echo "PASS: sysv_x64 W^X ELF64 runtime (RSA-2048 & RSA-4096 PSS-SHA256/384/512, PKCS1-SHA256/384/512 + all negative security tests)"

echo "ALL TESTS PASSED!"
