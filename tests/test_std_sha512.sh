#!/usr/bin/env bash
# tests/test_std_sha512.sh — Dual-Arch (aapcs64 + sysv_x64) FIPS 180-4 SHA-512, RFC 4231 HMAC-SHA512 & RFC 5869 HKDF-SHA512 Suite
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
TMP=$(mktemp -d /tmp/opencode/sapphire_sha512_XXXXXX 2>/dev/null || mktemp -d /tmp/sapphire_sha512_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/sha512.hydro" as s512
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

# Layer 1 freestanding check: 0 OS imports and 0 svc/syscall instructions in std/crypto/sha512.hydro
if grep -qE '^[[:space:]]*import[[:space:]]' std/crypto/sha512.hydro; then
    echo "FAIL: std/crypto/sha512.hydro contains an import (violates Layer 1 freestanding)"
    exit 1
fi
if grep -qE '^[[:space:]]*(svc|syscall)\b' std/crypto/sha512.hydro; then
    echo "FAIL: std/crypto/sha512.hydro contains svc/syscall (violates Layer 1 freestanding)"
    exit 1
fi
echo "PASS: Layer 1 freestanding check (0 imports, 0 svc/syscall)"

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/crypto/sha512.hydro" as s512
emit s512.rodata
emit s512.text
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
if [ "$PROVEN_TOTAL" -lt 24 ]; then
    echo "FAIL: expected >=24 PROVEN entries across both targets (got $PROVEN_TOTAL)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on sysv_x64 and aapcs64 ($PROVEN_TOTAL total proven, 0 violated, 0 unproven, 0 findings)"

echo "=== 3. Generate & Verify FIPS 180-4 / RFC 4231 / RFC 5869 Reference Vectors via Python ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import hashlib, hmac, sys

def hkdf_extract(salt: bytes, ikm: bytes) -> bytes:
    if not salt:
        salt = b'\x00' * 64
    return hmac.new(salt, ikm, hashlib.sha512).digest()

def hkdf_expand(prk: bytes, info: bytes, length: int) -> bytes:
    okm = bytearray()
    t = b""
    counter = 1
    while len(okm) < length:
        t = hmac.new(prk, t + info + bytes([counter]), hashlib.sha512).digest()
        okm.extend(t)
        counter += 1
    return bytes(okm[:length])

def emit_bytes(name: str, data: bytes) -> str:
    lines = [f"{name}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("    byte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

# Official FIPS 180-4 SHA-512 vectors
d_empty = hashlib.sha512(b"").digest()
assert d_empty.hex() == (
    "cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce"
    "47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e"
)

d_abc = hashlib.sha512(b"abc").digest()
assert d_abc.hex() == (
    "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a"
    "2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f"
)

msg_112 = b"abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu"
assert len(msg_112) == 112
d_112 = hashlib.sha512(msg_112).digest()
assert d_112.hex() == (
    "8e959b75dae313da8cf4f72814fc143f8f7779c6eb9f7fa17299aeadb6889018"
    "501d289e4900f7e4331b99dec4b5433ac7d329eeb6dd26545e96e55b874be909"
)

msg_128 = bytes(range(128))
d_128 = hashlib.sha512(msg_128).digest()

msg_129 = bytes(range(129))
d_129 = hashlib.sha512(msg_129).digest()

# Official RFC 4231 HMAC-SHA512 vectors (cases 1, 2, 3, 6)
tc1_key = bytes([0x0b] * 20)
tc1_msg = b"Hi There"
tc1_mac = hmac.new(tc1_key, tc1_msg, hashlib.sha512).digest()
assert tc1_mac.hex() == (
    "87aa7cdea5ef619d4ff0b4241a1d6cb02379f4e2ce4ec2787ad0b30545e17cde"
    "daa833b7d6b8a702038b274eaea3f4e4be9d914eeb61f1702e696c203a126854"
)

tc2_key = b"Jefe"
tc2_msg = b"what do ya want for nothing?"
tc2_mac = hmac.new(tc2_key, tc2_msg, hashlib.sha512).digest()
assert tc2_mac.hex() == (
    "164b7a7bfcf819e2e395fbe73b56e0a387bd64222e831fd610270cd7ea250554"
    "9758bf75c05a994a6d034f65f8f0e6fdcaeab1a34d4a6b4b636e070a38bce737"
)

tc3_key = bytes([0xaa] * 20)
tc3_msg = bytes([0xdd] * 50)
tc3_mac = hmac.new(tc3_key, tc3_msg, hashlib.sha512).digest()
assert tc3_mac.hex() == (
    "fa73b0089d56a284efb0f0756c890be9b1b5dbdd8ee81a3655f83e33b2279d39"
    "bf3e848279a722c806b485a47e67c807b946a337bee8942674278859e13292fb"
)

tc6_key = bytes([0xaa] * 131)
tc6_msg = b"Test Using Larger Than Block-Size Key - Hash Key First"
tc6_mac = hmac.new(tc6_key, tc6_msg, hashlib.sha512).digest()
assert tc6_mac.hex() == (
    "80b24263c7c1a3ebb71493c1dd7be8b49b46d1f41b4aeec1121b013783f8f352"
    "6b56d037e05f2598bd0fd2215d6a1e5295e64f73f63f0aec8b915a985d786598"
)

# HKDF-SHA512 test case A: non-empty salt, info, multi-block okm_len = 100
hkdf_a_ikm  = bytes([0x0b] * 22)
hkdf_a_salt = bytes(range(13))
hkdf_a_info = bytes(range(0xf0, 0xfa))
hkdf_a_prk  = hkdf_extract(hkdf_a_salt, hkdf_a_ikm)
hkdf_a_okm  = hkdf_expand(hkdf_a_prk, hkdf_a_info, 100)

# HKDF-SHA512 test case B: empty/NULL salt, empty info, multi-block okm_len = 100
hkdf_b_prk  = hkdf_extract(b"", hkdf_a_ikm)
hkdf_b_okm  = hkdf_expand(hkdf_b_prk, b"", 100)

# Official FIPS 180-4 SHA-384 vectors
d384_empty = hashlib.sha384(b"").digest()
assert d384_empty.hex() == (
    "38b060a751ac96384cd9327eb1b1e36a21fdb71114be07434c0cc7bf63f6e1da"
    "274edebfe76f65fbd51ad2f14898b95b"
)

d384_abc = hashlib.sha384(b"abc").digest()
assert d384_abc.hex() == (
    "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed"
    "8086072ba1e7cc2358baeca134c825a7"
)

d384_112 = hashlib.sha384(msg_112).digest()
assert d384_112.hex() == (
    "09330c33f71147e83d192fc782cd1b4753111b173b3b05d22fa08086e3b0f712"
    "fcc7c71a557e2db966c3e9fa91746039"
)

msg_111 = bytes((i * 7 + 3) & 0xff for i in range(111))
d384_111 = hashlib.sha384(msg_111).digest()
msg_113 = bytes((i * 11 + 5) & 0xff for i in range(113))
d384_113 = hashlib.sha384(msg_113).digest()
d384_128 = hashlib.sha384(msg_128).digest()
canary16 = bytes([0xa5, 0x5a, 0xde, 0xad, 0xbe, 0xef, 0xca, 0xfe, 0x13, 0x37, 0x42, 0x24, 0x99, 0x66, 0x0f, 0xf0])

with open(sys.argv[1], "w") as f:
    f.write(emit_bytes("exp_empty", d_empty))
    f.write(emit_bytes("msg_abc", b"abc"))
    f.write(emit_bytes("exp_abc", d_abc))
    f.write(emit_bytes("msg_112", msg_112))
    f.write(emit_bytes("exp_112", d_112))
    f.write(emit_bytes("msg_128", msg_128))
    f.write(emit_bytes("exp_128", d_128))
    f.write(emit_bytes("msg_129", msg_129))
    f.write(emit_bytes("exp_129", d_129))
    f.write(emit_bytes("exp384_empty", d384_empty))
    f.write(emit_bytes("exp384_abc", d384_abc))
    f.write(emit_bytes("exp384_112", d384_112))
    f.write(emit_bytes("msg_111", msg_111))
    f.write(emit_bytes("exp384_111", d384_111))
    f.write(emit_bytes("msg_113", msg_113))
    f.write(emit_bytes("exp384_113", d384_113))
    f.write(emit_bytes("exp384_128", d384_128))
    f.write(emit_bytes("canary16_ref", canary16))
    f.write(emit_bytes("tc1_key", tc1_key))
    f.write(emit_bytes("tc1_msg", tc1_msg))
    f.write(emit_bytes("tc1_exp", tc1_mac))
    f.write(emit_bytes("tc2_key", tc2_key))
    f.write(emit_bytes("tc2_msg", tc2_msg))
    f.write(emit_bytes("tc2_exp", tc2_mac))
    f.write(emit_bytes("tc3_key", tc3_key))
    f.write(emit_bytes("tc3_msg", tc3_msg))
    f.write(emit_bytes("tc3_exp", tc3_mac))
    f.write(emit_bytes("tc6_key", tc6_key))
    f.write(emit_bytes("tc6_msg", tc6_msg))
    f.write(emit_bytes("tc6_exp", tc6_mac))
    f.write(emit_bytes("hkdf_a_ikm", hkdf_a_ikm))
    f.write(emit_bytes("hkdf_a_salt", hkdf_a_salt))
    f.write(emit_bytes("hkdf_a_info", hkdf_a_info))
    f.write(emit_bytes("hkdf_a_prk", hkdf_a_prk))
    f.write(emit_bytes("hkdf_a_okm", hkdf_a_okm))
    f.write(emit_bytes("hkdf_b_prk", hkdf_b_prk))
    f.write(emit_bytes("hkdf_b_okm", hkdf_b_okm))
print("PASS: Python reference vectors verified against FIPS 180-4 & RFC 4231")
PYEOF

echo "=== 4. Freestanding W^X ELF64 Runtime Verification (aapcs64 + sysv_x64) ==="
cat > "$TMP/test_sha512_rt.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/crypto/sha512.hydro" as s512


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
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, t0 @ abi.t0
        let rv @ abi.ret0
        let i @ abi.s0, p @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, locals(ctx: u8[216], hm_p: s512.HmacParams, ext_p: s512.HkdfExtractParams, exp_p: s512.HkdfExpandParams), align 16
            // ---- Test 1: SHA-512("") ----
            a0 = 0
            a1 = 0
            addr.near @a2, out_buf
            invoke s512.hash
            addr.near @a0, out_buf
            addr.near @a1, exp_empty
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 1
                invoke exit_code
            end

            // ---- Test 2: SHA-512("abc") ----
            addr.near @a0, msg_abc
            a1 = 3
            addr.near @a2, out_buf
            invoke s512.hash
            addr.near @a0, out_buf
            addr.near @a1, exp_abc
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 2
                invoke exit_code
            end

            // ---- Test 3: SHA-512(112-byte multi-block FIPS vector) ----
            addr.near @a0, msg_112
            a1 = 112
            addr.near @a2, out_buf
            invoke s512.hash
            addr.near @a0, out_buf
            addr.near @a1, exp_112
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 3
                invoke exit_code
            end

            // ---- Test 4: Streaming byte-by-byte SHA-512(msg_112) ----
            addr_stack @a0, frame.ctx
            invoke s512.init
            addr.near @p, msg_112
            i = 0
            while i <u 112 do
                addr_stack @a0, frame.ctx
                a1 = p
                a1 += i
                a2 = 1
                invoke s512.update
                i += 1
            end
            // Also verify 0-length update is a no-op
            addr_stack @a0, frame.ctx
            a1 = p
            a2 = 0
            invoke s512.update
            addr_stack @a0, frame.ctx
            addr.near @a1, out_buf
            invoke s512.finish
            addr.near @a0, out_buf
            addr.near @a1, exp_112
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 4
                invoke exit_code
            end

            // ---- Test 5: 128-byte boundary one-shot ----
            addr.near @a0, msg_128
            a1 = 128
            addr.near @a2, out_buf
            invoke s512.hash
            addr.near @a0, out_buf
            addr.near @a1, exp_128
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 5
                invoke exit_code
            end

            // ---- Test 6: 129-byte boundary one-shot ----
            addr.near @a0, msg_129
            a1 = 129
            addr.near @a2, out_buf
            invoke s512.hash
            addr.near @a0, out_buf
            addr.near @a1, exp_129
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 6
                invoke exit_code
            end

            // ---- Test 7: Chunked streaming (1 + 7 + 13 + 107 + 1 = 129 bytes) ----
            addr_stack @a0, frame.ctx
            invoke s512.init
            addr.near @p, msg_129

            addr_stack @a0, frame.ctx
            a1 = p
            a2 = 1
            invoke s512.update

            addr_stack @a0, frame.ctx
            a1 = p
            a1 += 1
            a2 = 7
            invoke s512.update

            addr_stack @a0, frame.ctx
            a1 = p
            a1 += 8
            a2 = 13
            invoke s512.update

            addr_stack @a0, frame.ctx
            a1 = p
            a1 += 21
            a2 = 107
            invoke s512.update

            addr_stack @a0, frame.ctx
            a1 = p
            a1 += 128
            a2 = 1
            invoke s512.update

            addr_stack @a0, frame.ctx
            addr.near @a1, out_buf
            invoke s512.finish
            addr.near @a0, out_buf
            addr.near @a1, exp_129
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 7
                invoke exit_code
            end

            // ---- Test 8: RFC 4231 HMAC-SHA512 Test Case 1 ----
            addr_stack @a0, frame.hm_p
            addr.near @t0, tc1_key
            mem64[a0 + s512.HmacParams.key] = t0
            t0 = 20
            mem64[a0 + s512.HmacParams.key_len] = t0
            addr.near @t0, tc1_msg
            mem64[a0 + s512.HmacParams.msg] = t0
            t0 = 8
            mem64[a0 + s512.HmacParams.msg_len] = t0
            addr.near @t0, out_buf
            mem64[a0 + s512.HmacParams.out] = t0
            invoke s512.hmac
            addr.near @a0, out_buf
            addr.near @a1, tc1_exp
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 8
                invoke exit_code
            end

            // ---- Test 9: RFC 4231 HMAC-SHA512 Test Case 2 ----
            addr_stack @a0, frame.hm_p
            addr.near @t0, tc2_key
            mem64[a0 + s512.HmacParams.key] = t0
            t0 = 4
            mem64[a0 + s512.HmacParams.key_len] = t0
            addr.near @t0, tc2_msg
            mem64[a0 + s512.HmacParams.msg] = t0
            t0 = 28
            mem64[a0 + s512.HmacParams.msg_len] = t0
            addr.near @t0, out_buf
            mem64[a0 + s512.HmacParams.out] = t0
            invoke s512.hmac
            addr.near @a0, out_buf
            addr.near @a1, tc2_exp
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 9
                invoke exit_code
            end

            // ---- Test 10: RFC 4231 HMAC-SHA512 Test Case 3 ----
            addr_stack @a0, frame.hm_p
            addr.near @t0, tc3_key
            mem64[a0 + s512.HmacParams.key] = t0
            t0 = 20
            mem64[a0 + s512.HmacParams.key_len] = t0
            addr.near @t0, tc3_msg
            mem64[a0 + s512.HmacParams.msg] = t0
            t0 = 50
            mem64[a0 + s512.HmacParams.msg_len] = t0
            addr.near @t0, out_buf
            mem64[a0 + s512.HmacParams.out] = t0
            invoke s512.hmac
            addr.near @a0, out_buf
            addr.near @a1, tc3_exp
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 10
                invoke exit_code
            end

            // ---- Test 11: RFC 4231 HMAC-SHA512 Test Case 6 (key_len = 131 > 128) ----
            addr_stack @a0, frame.hm_p
            addr.near @t0, tc6_key
            mem64[a0 + s512.HmacParams.key] = t0
            t0 = 131
            mem64[a0 + s512.HmacParams.key_len] = t0
            addr.near @t0, tc6_msg
            mem64[a0 + s512.HmacParams.msg] = t0
            t0 = 54
            mem64[a0 + s512.HmacParams.msg_len] = t0
            addr.near @t0, out_buf
            mem64[a0 + s512.HmacParams.out] = t0
            invoke s512.hmac
            addr.near @a0, out_buf
            addr.near @a1, tc6_exp
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 11
                invoke exit_code
            end

            // ---- Test 12: HKDF-SHA512 Extract + Expand (salt=13B, info=10B, okm=100B) ----
            addr_stack @a0, frame.ext_p
            addr.near @t0, hkdf_a_salt
            mem64[a0 + s512.HkdfExtractParams.salt] = t0
            t0 = 13
            mem64[a0 + s512.HkdfExtractParams.salt_len] = t0
            addr.near @t0, hkdf_a_ikm
            mem64[a0 + s512.HkdfExtractParams.ikm] = t0
            t0 = 22
            mem64[a0 + s512.HkdfExtractParams.ikm_len] = t0
            addr.near @t0, prk_buf
            mem64[a0 + s512.HkdfExtractParams.prk_out] = t0
            invoke s512.hkdf_extract
            addr.near @a0, prk_buf
            addr.near @a1, hkdf_a_prk
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 12
                invoke exit_code
            end

            addr_stack @a0, frame.exp_p
            addr.near @t0, prk_buf
            mem64[a0 + s512.HkdfExpandParams.prk] = t0
            addr.near @t0, hkdf_a_info
            mem64[a0 + s512.HkdfExpandParams.info] = t0
            t0 = 10
            mem64[a0 + s512.HkdfExpandParams.info_len] = t0
            addr.near @t0, okm_buf
            mem64[a0 + s512.HkdfExpandParams.okm_out] = t0
            t0 = 100
            mem64[a0 + s512.HkdfExpandParams.okm_len] = t0
            invoke s512.hkdf_expand
            if rv ~= 1 then
                a0 = 13
                invoke exit_code
            end
            addr.near @a0, okm_buf
            addr.near @a1, hkdf_a_okm
            a2 = 100
            invoke mem_eq
            if rv ~= 1 then
                a0 = 14
                invoke exit_code
            end

            // ---- Test 13: HKDF-SHA512 Extract (salt=NULL, salt_len=0) + Expand (info_len=0, okm=100B) ----
            addr_stack @a0, frame.ext_p
            t0 = 0
            mem64[a0 + s512.HkdfExtractParams.salt] = t0
            mem64[a0 + s512.HkdfExtractParams.salt_len] = t0
            addr.near @t0, hkdf_a_ikm
            mem64[a0 + s512.HkdfExtractParams.ikm] = t0
            t0 = 22
            mem64[a0 + s512.HkdfExtractParams.ikm_len] = t0
            addr.near @t0, prk_buf
            mem64[a0 + s512.HkdfExtractParams.prk_out] = t0
            invoke s512.hkdf_extract
            addr.near @a0, prk_buf
            addr.near @a1, hkdf_b_prk
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 15
                invoke exit_code
            end

            // Also test non-null salt pointer with salt_len=0
            addr_stack @a0, frame.ext_p
            addr.near @t0, hkdf_a_salt
            mem64[a0 + s512.HkdfExtractParams.salt] = t0
            t0 = 0
            mem64[a0 + s512.HkdfExtractParams.salt_len] = t0
            invoke s512.hkdf_extract
            addr.near @a0, prk_buf
            addr.near @a1, hkdf_b_prk
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 16
                invoke exit_code
            end

            addr_stack @a0, frame.exp_p
            addr.near @t0, prk_buf
            mem64[a0 + s512.HkdfExpandParams.prk] = t0
            t0 = 0
            mem64[a0 + s512.HkdfExpandParams.info] = t0
            mem64[a0 + s512.HkdfExpandParams.info_len] = t0
            addr.near @t0, okm_buf
            mem64[a0 + s512.HkdfExpandParams.okm_out] = t0
            t0 = 100
            mem64[a0 + s512.HkdfExpandParams.okm_len] = t0
            invoke s512.hkdf_expand
            if rv ~= 1 then
                a0 = 17
                invoke exit_code
            end
            addr.near @a0, okm_buf
            addr.near @a1, hkdf_b_okm
            a2 = 100
            invoke mem_eq
            if rv ~= 1 then
                a0 = 18
                invoke exit_code
            end

            // ---- Test 14: HKDF-SHA512 Expand length bounds (okm_len > 255*64 fails, okm_len == 0 succeeds) ----
            addr_stack @a0, frame.exp_p
            t0 = 16321
            mem64[a0 + s512.HkdfExpandParams.okm_len] = t0
            invoke s512.hkdf_expand
            if rv ~= 0 then
                a0 = 19
                invoke exit_code
            end

            addr_stack @a0, frame.exp_p
            t0 = 0
            mem64[a0 + s512.HkdfExpandParams.okm_len] = t0
            invoke s512.hkdf_expand
            if rv ~= 1 then
                a0 = 20
                invoke exit_code
            end

            // ---- Test 15: SHA-384("") + 16-byte canary overrun check ----
            a0 = 0
            a1 = 0
            addr.near @a2, out48_buf
            invoke s512.hash_384
            addr.near @a0, out48_buf
            addr.near @a1, exp384_empty
            a2 = s512.DIGEST_SIZE_384
            invoke mem_eq
            if rv ~= 1 then
                a0 = 21
                invoke exit_code
            end
            addr.near @a0, out48_canary
            addr.near @a1, canary16_ref
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 22
                invoke exit_code
            end

            // ---- Test 16: SHA-384("abc") + canary check ----
            addr.near @a0, msg_abc
            a1 = 3
            addr.near @a2, out48_buf
            invoke s512.hash_384
            addr.near @a0, out48_buf
            addr.near @a1, exp384_abc
            a2 = 48
            invoke mem_eq
            if rv ~= 1 then
                a0 = 23
                invoke exit_code
            end
            addr.near @a0, out48_canary
            addr.near @a1, canary16_ref
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 24
                invoke exit_code
            end

            // ---- Test 17: SHA-384(896-bit / 112-byte NIST two-block message) ----
            addr.near @a0, msg_112
            a1 = 112
            addr.near @a2, out48_buf
            invoke s512.hash_384
            addr.near @a0, out48_buf
            addr.near @a1, exp384_112
            a2 = 48
            invoke mem_eq
            if rv ~= 1 then
                a0 = 25
                invoke exit_code
            end

            // ---- Test 18: SHA-384 padding boundary 111B (streaming 37 + 74) ----
            addr_stack @a0, frame.ctx
            invoke s512.init_384
            addr.near @p, msg_111
            addr_stack @a0, frame.ctx
            a1 = p
            a2 = 37
            invoke s512.update_384
            addr_stack @a0, frame.ctx
            a1 = p
            a1 += 37
            a2 = 74
            invoke s512.update_384
            addr_stack @a0, frame.ctx
            addr.near @a1, out48_buf
            invoke s512.finish_384
            addr.near @a0, out48_buf
            addr.near @a1, exp384_111
            a2 = 48
            invoke mem_eq
            if rv ~= 1 then
                a0 = 26
                invoke exit_code
            end
            addr.near @a0, out48_canary
            addr.near @a1, canary16_ref
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 27
                invoke exit_code
            end

            // ---- Test 19: SHA-384 padding boundary 112B (streaming 1 + 110 + 1) ----
            addr_stack @a0, frame.ctx
            invoke s512.init_384
            addr.near @p, msg_112
            addr_stack @a0, frame.ctx
            a1 = p
            a2 = 1
            invoke s512.update_384
            addr_stack @a0, frame.ctx
            a1 = p
            a1 += 1
            a2 = 110
            invoke s512.update_384
            addr_stack @a0, frame.ctx
            a1 = p
            a1 += 111
            a2 = 1
            invoke s512.update_384
            addr_stack @a0, frame.ctx
            addr.near @a1, out48_buf
            invoke s512.finish_384
            addr.near @a0, out48_buf
            addr.near @a1, exp384_112
            a2 = 48
            invoke mem_eq
            if rv ~= 1 then
                a0 = 28
                invoke exit_code
            end
            addr.near @a0, out48_canary
            addr.near @a1, canary16_ref
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 29
                invoke exit_code
            end

            // ---- Test 20: SHA-384 padding boundary 113B (streaming 64 + 48 + 1) ----
            addr_stack @a0, frame.ctx
            invoke s512.init_384
            addr.near @p, msg_113
            addr_stack @a0, frame.ctx
            a1 = p
            a2 = 64
            invoke s512.update_384
            addr_stack @a0, frame.ctx
            a1 = p
            a1 += 64
            a2 = 48
            invoke s512.update_384
            addr_stack @a0, frame.ctx
            a1 = p
            a1 += 112
            a2 = 1
            invoke s512.update_384
            addr_stack @a0, frame.ctx
            addr.near @a1, out48_buf
            invoke s512.finish_384
            addr.near @a0, out48_buf
            addr.near @a1, exp384_113
            a2 = 48
            invoke mem_eq
            if rv ~= 1 then
                a0 = 30
                invoke exit_code
            end

            // ---- Test 21: SHA-384 full block 128B (streaming 111 + 1 + 16) + canary ----
            addr_stack @a0, frame.ctx
            invoke s512.init_384
            addr.near @p, msg_128
            addr_stack @a0, frame.ctx
            a1 = p
            a2 = 111
            invoke s512.update_384
            addr_stack @a0, frame.ctx
            a1 = p
            a1 += 111
            a2 = 1
            invoke s512.update_384
            addr_stack @a0, frame.ctx
            a1 = p
            a1 += 112
            a2 = 16
            invoke s512.update_384
            addr_stack @a0, frame.ctx
            addr.near @a1, out48_buf
            invoke s512.finish_384
            addr.near @a0, out48_buf
            addr.near @a1, exp384_128
            a2 = 48
            invoke mem_eq
            if rv ~= 1 then
                a0 = 31
                invoke exit_code
            end
            addr.near @a0, out48_canary
            addr.near @a1, canary16_ref
            a2 = 16
            invoke mem_eq
            if rv ~= 1 then
                a0 = 32
                invoke exit_code
            end

            a0 = 0
            invoke exit_code
        end
    end

emit s512.rodata
emit s512.text

align 16
EOF

cat "$TMP/vectors.inc" >> "$TMP/test_sha512_rt.asm"

cat >> "$TMP/test_sha512_rt.asm" <<'EOF'
align 0x1000
text_end:

rw_start:
out_buf: fill 128, 0
prk_buf: fill 64, 0
okm_buf: fill 128, 0
out48_buf: fill 48, 0
out48_canary:
    byte 0xa5, 0x5a, 0xde, 0xad, 0xbe, 0xef, 0xca, 0xfe
    byte 0x13, 0x37, 0x42, 0x24, 0x99, 0x66, 0x0f, 0xf0
file_end:
mem_end:
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/test_sha512_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 W^X ELF64 runtime (SHA-512 + SHA-384 FIPS 180-4 + streaming + boundaries + canary + RFC 4231 HMAC + RFC 5869 HKDF)"

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_sha512_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
if [ -n "$QEMU_X64" ]; then
    "$QEMU_X64" "$TMP/test_x64"
else
    "$TMP/test_x64"
fi
echo "PASS: sysv_x64 W^X ELF64 runtime (SHA-512 + SHA-384 FIPS 180-4 + streaming + boundaries + canary + RFC 4231 HMAC + RFC 5869 HKDF)"

echo "ALL TESTS PASSED!"
