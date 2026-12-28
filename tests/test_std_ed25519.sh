#!/usr/bin/env bash
# tests/test_std_ed25519.sh — Dual-Arch (aapcs64 + sysv_x64) RFC 8032 Ed25519 Digital Signature Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/sapphire_ed25519_XXXXXX 2>/dev/null || mktemp -d /tmp/sapphire_ed25519_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Check (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/fe25519.hydro" as fe
import "std/crypto/sha512.hydro" as s512
import "std/crypto/ed25519.hydro" as ed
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
for f in std/crypto/ed25519.hydro; do
    if sed 's://.*::' "$f" | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b'; then
        echo "FAIL: $f contains OS dependency or syscall/svc"
        exit 1
    fi
done
echo "PASS: Layer 1 freestanding check (0 OS imports, 0 svc/syscall)"

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/crypto/fe25519.hydro" as fe
import "std/crypto/sha512.hydro" as s512
import "std/crypto/ed25519.hydro" as ed
emit s512.rodata
emit ed.rodata
emit fe.text
emit s512.text
emit ed.text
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
if [ "$PROVEN_TOTAL" -lt 80 ]; then
    echo "FAIL: expected >=80 PROVEN entries across both targets (got $PROVEN_TOTAL)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on sysv_x64 and aapcs64 ($PROVEN_TOTAL total proven, 0 violated, 0 unproven, 0 findings)"

echo "=== 3. Generate & Verify RFC 8032 §7.1 Test Vectors via Python ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import hashlib, sys

p = (1 << 255) - 19
L = (1 << 252) + 27742317777372353535851937790883648493
d = (-121665 * pow(121666, p - 2, p)) % p

def inv(x): return pow(x, p - 2, p)
def point_add(P, Q):
    X1, Y1, Z1, T1 = P
    X2, Y2, Z2, T2 = Q
    A = ((Y1 - X1) * (Y2 - X2)) % p
    B = ((Y1 + X1) * (Y2 + X2)) % p
    C = (T1 * 2 * d * T2) % p
    D = (Z1 * 2 * Z2) % p
    E, F, G, H = (B - A) % p, (D - C) % p, (D + C) % p, (B + A) % p
    return ((E * F) % p, (G * H) % p, (F * G) % p, (E * H) % p)

def point_mul(s, P):
    Q = (0, 1, 1, 0)
    while s > 0:
        if s & 1:
            Q = point_add(Q, P)
        P = point_add(P, P)
        s >>= 1
    return Q

def point_compress(P):
    zinv = inv(P[2])
    x = (P[0] * zinv) % p
    y = (P[1] * zinv) % p
    return int.to_bytes(y | ((x & 1) << 255), 32, 'little')

Bx = 15112221349535400772501151409588531511454012693041857206046113283949847762202
By = 46316835694926478169428394003475163141307993866256225615783033603165251855960
B = (Bx, By, 1, (Bx * By) % p)

def sign(seed, msg):
    h = hashlib.sha512(seed).digest()
    a = int.from_bytes(h[:32], 'little')
    a &= (1 << 254) - 8
    a |= (1 << 254)
    prefix = h[32:]
    pub = point_compress(point_mul(a, B))
    r = int.from_bytes(hashlib.sha512(prefix + msg).digest(), 'little') % L
    R = point_compress(point_mul(r, B))
    k = int.from_bytes(hashlib.sha512(R + pub + msg).digest(), 'little') % L
    S = (r + k * a) % L
    return pub, R + S.to_bytes(32, 'little')

def emit_bytes(name: str, data: bytes) -> str:
    lines = [f"{name}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("    byte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

# Official RFC 8032 §7.1 TEST 1 (empty message)
t1_seed = bytes.fromhex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60")
t1_pub, t1_sig = sign(t1_seed, b"")
assert t1_pub.hex() == "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"
assert t1_sig.hex() == (
    "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155"
    "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b"
)

# Official RFC 8032 §7.1 TEST 2 (1-byte message 0x72)
t2_seed = bytes.fromhex("4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb")
t2_msg = bytes.fromhex("72")
t2_pub, t2_sig = sign(t2_seed, t2_msg)
assert t2_pub.hex() == "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c"
assert t2_sig.hex() == (
    "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da"
    "085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00"
)

# Official RFC 8032 §7.1 TEST 3 (2-byte message 0xaf82)
t3_seed = bytes.fromhex("c5aa8df43f9f837bedb7442f31dcb7b166d38535076f094b85ce3a2e0b4458f7")
t3_msg = bytes.fromhex("af82")
t3_pub, t3_sig = sign(t3_seed, t3_msg)
assert t3_pub.hex() == "fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025"
assert t3_sig.hex() == (
    "6291d657deec24024827e69c3abe01a30ce548a284743a445e3680d7db5ac3ac"
    "18ff9b538d16f290ae67f760984dc6594a7c15e9716ed28dc027beceea1ec40a"
)

# Official RFC 8032 §7.1 TEST SHA(abc) (64-byte SHA-512("abc") message)
tsha_seed = bytes.fromhex("833fe62409237b9d62ec77587520911e9a759cec1d19755b7da901b96dca3d42")
tsha_msg = hashlib.sha512(b"abc").digest()
tsha_pub, tsha_sig = sign(tsha_seed, tsha_msg)
assert tsha_pub.hex() == "ec172b93ad5e563bf4932c70e1245034c35467ef2efd4d64ebf819683467e2bf"
assert tsha_sig.hex() == (
    "dc2a4459e7369633a52b1bf277839a00201009a3efbf3ecb69bea2186c26b589"
    "09351fc9ac90b3ecfdfbc7c66431e0303dca179c138ac17ad9bef1177331a704"
)

# 1024-byte multi-block message with RFC 8032 §7.1 TEST 1024 seed
t1024_seed = bytes.fromhex("f5e5767cf153319517630f226876b86c8160cc583bc013744c6bf255f5cc0ee5")
t1024_msg = bytes((i * 37 + 13) & 0xff for i in range(1024))
t1024_pub, t1024_sig = sign(t1024_seed, t1024_msg)
assert t1024_pub.hex() == "278117fc144c72340f67d0f2316e8386ceffbf2b2428c9c51fef7c597f1d426e"

# Malleated TEST 1 signature with S' = S + L (still < 2^256, non-canonical S >= L!)
t1_S = int.from_bytes(t1_sig[32:], 'little')
t1_S_plus_L = t1_S + L
assert t1_S_plus_L < (1 << 256)
t1_sig_noncanon = t1_sig[:32] + t1_S_plus_L.to_bytes(32, 'little')

# Non-canonical public key y = p = 2^255 - 19
noncanon_pub = p.to_bytes(32, 'little')

with open(sys.argv[1], "w") as f:
    f.write(emit_bytes("t1_seed", t1_seed))
    f.write(emit_bytes("t1_pub_exp", t1_pub))
    f.write(emit_bytes("t1_sig_exp", t1_sig))
    f.write(emit_bytes("t1_sig_noncanon", t1_sig_noncanon))

    f.write(emit_bytes("t2_seed", t2_seed))
    f.write(emit_bytes("t2_msg", t2_msg))
    f.write(emit_bytes("t2_pub_exp", t2_pub))
    f.write(emit_bytes("t2_sig_exp", t2_sig))

    f.write(emit_bytes("t3_seed", t3_seed))
    f.write(emit_bytes("t3_msg", t3_msg))
    f.write(emit_bytes("t3_pub_exp", t3_pub))
    f.write(emit_bytes("t3_sig_exp", t3_sig))

    f.write(emit_bytes("tsha_seed", tsha_seed))
    f.write(emit_bytes("tsha_msg", tsha_msg))
    f.write(emit_bytes("tsha_pub_exp", tsha_pub))
    f.write(emit_bytes("tsha_sig_exp", tsha_sig))

    f.write(emit_bytes("t1024_seed", t1024_seed))
    f.write(emit_bytes("t1024_msg", t1024_msg))
    f.write(emit_bytes("t1024_pub_exp", t1024_pub))
    f.write(emit_bytes("t1024_sig_exp", t1024_sig))

    f.write(emit_bytes("noncanon_pub", noncanon_pub))

print("PASS: Python reference vectors verified against RFC 8032 §7.1")
PYEOF

echo "=== 4. Freestanding W^X ELF64 Runtime Verification (aapcs64 + sysv_x64) ==="
cat > "$TMP/test_ed25519_rt.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/crypto/fe25519.hydro" as fe
import "std/crypto/sha512.hydro" as s512
import "std/crypto/ed25519.hydro" as ed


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
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv @ abi.ret0, t0 @ abi.t0

        frame save abi.lr, locals(ed_sp: ed.SignParams), align 16
            // ---- TEST 1: RFC 8032 §7.1 empty message "" ----
            addr.near @a0, pub_buf
            addr.near @a1, t1_seed
            invoke ed.pubkey

            addr.near @a0, pub_buf
            addr.near @a1, t1_pub_exp
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 1
                invoke exit_code
            end

            addr_stack @a0, frame.ed_sp
            addr.near @t0, sig_buf
            mem64[a0 + ed.SignParams.sig] = t0
            t0 = 0
            mem64[a0 + ed.SignParams.msg] = t0
            mem64[a0 + ed.SignParams.msg_len] = t0
            addr.near @t0, t1_seed
            mem64[a0 + ed.SignParams.seed] = t0
            addr.near @t0, pub_buf
            mem64[a0 + ed.SignParams.pub] = t0
            invoke ed.sign

            addr.near @a0, sig_buf
            addr.near @a1, t1_sig_exp
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 2
                invoke exit_code
            end

            addr.near @a0, sig_buf
            a1 = 0
            a2 = 0
            addr.near @a3, pub_buf
            invoke ed.verify
            if rv ~= 1 then
                a0 = 3
                invoke exit_code
            end

            // ---- TEST 2: RFC 8032 §7.1 1-byte message 0x72 ----
            addr.near @a0, pub_buf
            addr.near @a1, t2_seed
            invoke ed.pubkey

            addr.near @a0, pub_buf
            addr.near @a1, t2_pub_exp
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 4
                invoke exit_code
            end

            addr_stack @a0, frame.ed_sp
            addr.near @t0, sig_buf
            mem64[a0 + ed.SignParams.sig] = t0
            addr.near @t0, t2_msg
            mem64[a0 + ed.SignParams.msg] = t0
            t0 = 1
            mem64[a0 + ed.SignParams.msg_len] = t0
            addr.near @t0, t2_seed
            mem64[a0 + ed.SignParams.seed] = t0
            addr.near @t0, pub_buf
            mem64[a0 + ed.SignParams.pub] = t0
            invoke ed.sign

            addr.near @a0, sig_buf
            addr.near @a1, t2_sig_exp
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 5
                invoke exit_code
            end

            addr.near @a0, sig_buf
            addr.near @a1, t2_msg
            a2 = 1
            addr.near @a3, pub_buf
            invoke ed.verify
            if rv ~= 1 then
                a0 = 6
                invoke exit_code
            end

            // ---- TEST 3: RFC 8032 §7.1 2-byte message 0xaf82 ----
            addr.near @a0, pub_buf
            addr.near @a1, t3_seed
            invoke ed.pubkey

            addr.near @a0, pub_buf
            addr.near @a1, t3_pub_exp
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 7
                invoke exit_code
            end

            addr_stack @a0, frame.ed_sp
            addr.near @t0, sig_buf
            mem64[a0 + ed.SignParams.sig] = t0
            addr.near @t0, t3_msg
            mem64[a0 + ed.SignParams.msg] = t0
            t0 = 2
            mem64[a0 + ed.SignParams.msg_len] = t0
            addr.near @t0, t3_seed
            mem64[a0 + ed.SignParams.seed] = t0
            addr.near @t0, pub_buf
            mem64[a0 + ed.SignParams.pub] = t0
            invoke ed.sign

            addr.near @a0, sig_buf
            addr.near @a1, t3_sig_exp
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 8
                invoke exit_code
            end

            addr.near @a0, sig_buf
            addr.near @a1, t3_msg
            a2 = 2
            addr.near @a3, pub_buf
            invoke ed.verify
            if rv ~= 1 then
                a0 = 9
                invoke exit_code
            end

            // ---- TEST SHA(abc): RFC 8032 §7.1 64-byte SHA-512("abc") message ----
            addr.near @a0, pub_buf
            addr.near @a1, tsha_seed
            invoke ed.pubkey

            addr.near @a0, pub_buf
            addr.near @a1, tsha_pub_exp
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 10
                invoke exit_code
            end

            addr_stack @a0, frame.ed_sp
            addr.near @t0, sig_buf
            mem64[a0 + ed.SignParams.sig] = t0
            addr.near @t0, tsha_msg
            mem64[a0 + ed.SignParams.msg] = t0
            t0 = 64
            mem64[a0 + ed.SignParams.msg_len] = t0
            addr.near @t0, tsha_seed
            mem64[a0 + ed.SignParams.seed] = t0
            addr.near @t0, pub_buf
            mem64[a0 + ed.SignParams.pub] = t0
            invoke ed.sign

            addr.near @a0, sig_buf
            addr.near @a1, tsha_sig_exp
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 11
                invoke exit_code
            end

            addr.near @a0, sig_buf
            addr.near @a1, tsha_msg
            a2 = 64
            addr.near @a3, pub_buf
            invoke ed.verify
            if rv ~= 1 then
                a0 = 12
                invoke exit_code
            end

            // ---- TEST 1024: 1024-byte multi-block message ----
            addr.near @a0, pub_buf
            addr.near @a1, t1024_seed
            invoke ed.pubkey

            addr.near @a0, pub_buf
            addr.near @a1, t1024_pub_exp
            a2 = 32
            invoke mem_eq
            if rv ~= 1 then
                a0 = 13
                invoke exit_code
            end

            addr_stack @a0, frame.ed_sp
            addr.near @t0, sig_buf
            mem64[a0 + ed.SignParams.sig] = t0
            addr.near @t0, t1024_msg
            mem64[a0 + ed.SignParams.msg] = t0
            t0 = 1024
            mem64[a0 + ed.SignParams.msg_len] = t0
            addr.near @t0, t1024_seed
            mem64[a0 + ed.SignParams.seed] = t0
            addr.near @t0, pub_buf
            mem64[a0 + ed.SignParams.pub] = t0
            invoke ed.sign

            addr.near @a0, sig_buf
            addr.near @a1, t1024_sig_exp
            a2 = 64
            invoke mem_eq
            if rv ~= 1 then
                a0 = 14
                invoke exit_code
            end

            addr.near @a0, sig_buf
            addr.near @a1, t1024_msg
            a2 = 1024
            addr.near @a3, pub_buf
            invoke ed.verify
            if rv ~= 1 then
                a0 = 15
                invoke exit_code
            end

            // ---- Negative Verification Checks (must all return 0) ----
            // Prepare mutable copies of TEST 3 (msg, pub, sig)
            addr.near @a0, mut_msg
            addr.near @a1, t3_msg
            a2 = 2
            invoke mem_copy

            addr.near @a0, mut_pub
            addr.near @a1, t3_pub_exp
            a2 = 32
            invoke mem_copy

            addr.near @a0, mut_sig
            addr.near @a1, t3_sig_exp
            a2 = 64
            invoke mem_copy

            // 1. Bit-flipped message -> 0
            addr.near @a0, mut_msg
            t0 = mem8[a0 + 0]
            t0 ~= 1
            mem8[a0 + 0] = t0

            addr.near @a0, mut_sig
            addr.near @a1, mut_msg
            a2 = 2
            addr.near @a3, mut_pub
            invoke ed.verify
            if rv ~= 0 then
                a0 = 16
                invoke exit_code
            end
            // Restore msg
            addr.near @a0, mut_msg
            t0 = mem8[a0 + 0]
            t0 ~= 1
            mem8[a0 + 0] = t0

            // 2. Bit-flipped R (sig[0]) -> 0
            addr.near @a0, mut_sig
            t0 = mem8[a0 + 0]
            t0 ~= 1
            mem8[a0 + 0] = t0

            addr.near @a0, mut_sig
            addr.near @a1, mut_msg
            a2 = 2
            addr.near @a3, mut_pub
            invoke ed.verify
            if rv ~= 0 then
                a0 = 17
                invoke exit_code
            end
            // Restore R
            addr.near @a0, mut_sig
            t0 = mem8[a0 + 0]
            t0 ~= 1
            mem8[a0 + 0] = t0

            // 3. Bit-flipped S (sig[32]) -> 0
            addr.near @a0, mut_sig
            t0 = mem8[a0 + 32]
            t0 ~= 1
            mem8[a0 + 32] = t0

            addr.near @a0, mut_sig
            addr.near @a1, mut_msg
            a2 = 2
            addr.near @a3, mut_pub
            invoke ed.verify
            if rv ~= 0 then
                a0 = 18
                invoke exit_code
            end
            // Restore S
            addr.near @a0, mut_sig
            t0 = mem8[a0 + 32]
            t0 ~= 1
            mem8[a0 + 32] = t0

            // 4. Bit-flipped pub32 -> 0
            addr.near @a0, mut_pub
            t0 = mem8[a0 + 0]
            t0 ~= 1
            mem8[a0 + 0] = t0

            addr.near @a0, mut_sig
            addr.near @a1, mut_msg
            a2 = 2
            addr.near @a3, mut_pub
            invoke ed.verify
            if rv ~= 0 then
                a0 = 19
                invoke exit_code
            end

            // 5. Non-canonical S >= L (S + L on TEST 1) -> 0
            addr.near @a0, t1_sig_noncanon
            a1 = 0
            a2 = 0
            addr.near @a3, t1_pub_exp
            invoke ed.verify
            if rv ~= 0 then
                a0 = 20
                invoke exit_code
            end

            // 6. Non-canonical pub32 (y = p >= p) -> 0
            addr.near @a0, t1_sig_exp
            a1 = 0
            a2 = 0
            addr.near @a3, noncanon_pub
            invoke ed.verify
            if rv ~= 0 then
                a0 = 21
                invoke exit_code
            end

            a0 = 0
            invoke exit_code
        end
    end

emit s512.rodata
emit ed.rodata
emit fe.text
emit s512.text
emit ed.text

align 16
EOF

cat "$TMP/vectors.inc" >> "$TMP/test_ed25519_rt.asm"

cat >> "$TMP/test_ed25519_rt.asm" <<'EOF'
align 0x1000
text_end:

rw_start:
pub_buf: fill 32, 0
sig_buf: fill 64, 0
mut_msg: fill 16, 0
mut_pub: fill 32, 0
mut_sig: fill 64, 0
file_end:
mem_end:
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/test_ed25519_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 W^X ELF64 runtime (RFC 8032 §7.1 TEST 1/2/3/SHA(abc)/1024B + negative checks)"

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_ed25519_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 qemu-x86_64 W^X ELF64 runtime (RFC 8032 §7.1 TEST 1/2/3/SHA(abc)/1024B + negative checks)"

echo "ALL TESTS PASSED!"
