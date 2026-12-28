#!/usr/bin/env bash
# tests/test_std_crypto_ciphers_a.sh — Dual-Arch Verification Suite
# Modules: std/crypto/xchacha20.hydro, std/crypto/salsa20.hydro,
#          std/crypto/twofish.hydro, std/crypto/serpent.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_crypto_ciphers_a.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_crypto_ciphers_a.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/crypto/xchacha20.hydro
	std/crypto/salsa20.hydro
	std/crypto/twofish.hydro
	std/crypto/serpent.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/xchacha20.hydro" as xchacha20
import "std/crypto/salsa20.hydro" as salsa20
import "std/crypto/twofish.hydro" as twofish
import "std/crypto/serpent.hydro" as serpent
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for m in "${MODULES[@]}"; do
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains svc/syscall/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5 (violates pin-safety)"
		exit 1
	fi
done
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: all 4 modules passed direct check with 0 violated, 0 unproven, 0 findings on all 4 ABIs."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 4 Modules (+ chacha20_poly1305 & ct) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/crypto/ct.hydro" as ct
import "std/crypto/chacha20_poly1305.hydro" as cc
import "std/crypto/xchacha20.hydro" as xchacha20
import "std/crypto/salsa20.hydro" as salsa20
import "std/crypto/twofish.hydro" as twofish
import "std/crypto/serpent.hydro" as serpent

org 0x400000

emit twofish.rodata
emit ct.text
emit cc.text
emit xchacha20.text
emit salsa20.text
emit twofish.text
emit serpent.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: ct (7) + chacha20_poly1305 (10) + xchacha20 (6) + salsa20 (8) + twofish (6) + serpent (5) = 42
if [ "$(printf '%s\n' "$check_out" | grep -c '42 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: expected '42 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 42/42 contracts PROVEN (168/168 across 4 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 4 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/xchacha20.hydro" as xchacha20
import "std/crypto/salsa20.hydro" as salsa20
import "std/crypto/twofish.hydro" as twofish
import "std/crypto/serpent.hydro" as serpent

region text
export function check_stream_ffi(
	xcp: *const xchacha20.XChaChaParams,
	xsp: *const xchacha20.XChaChaStreamParams,
	crp: *const xchacha20.ChaChaRoundsParams,
	ssp: *const salsa20.SalsaStreamParams,
	sbp: *const salsa20.SecretboxParams,
	buf: *u8
): bool
	xchacha20.hchacha20(buf, buf, buf)
	xchacha20.stream_xor_rounds(crp)
	xchacha20.stream_xor(xsp)
	local xc1: bool = xchacha20.seal(xcp)
	local xc2: bool = xchacha20.open(xcp)

	salsa20.core(buf, buf, 20)
	salsa20.hsalsa20(buf, buf, buf)
	salsa20.stream_xor(ssp)
	salsa20.xsalsa20_xor(ssp)
	local sb1: bool = salsa20.secretbox_seal(sbp)
	local sb2: bool = salsa20.secretbox_open(sbp)
	return xc1 and xc2 and sb1 and sb2
end

export function check_block_ffi(
	tfk: *twofish.TwofishKey,
	spk: *serpent.SerpentKey,
	buf: *u8
): bool
	local tf_ok: bool = twofish.init(tfk, buf, 16)
	twofish.encrypt_block(tfk, buf, buf)
	twofish.decrypt_block(tfk, buf, buf)

	local sp_ok: bool = serpent.init(spk, buf, 16)
	serpent.encrypt_block(spk, buf, buf)
	serpent.decrypt_block(spk, buf, buf)
	return tf_ok and sp_ok
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing all 4 modules returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Generating Official Test Vectors (XChaCha20, Salsa20/NaCl, Twofish, Serpent) ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys, struct

def rol32(x, n):
    return ((x << n) | (x >> (32 - n))) & 0xffffffff

def ror32(x, n):
    return ((x >> n) | (x << (32 - n))) & 0xffffffff

def fmt_bytes(label, data: bytes) -> str:
    lines = [f"{label}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

# ---- 1. XChaCha20 (draft-irtf-cfrg-xchacha §2.2.1 & §A.3.1) + ChaCha8/12/20 ----
def chacha_qr(s, a, b, c, d):
    s[a] = (s[a] + s[b]) & 0xffffffff; s[d] = rol32(s[d] ^ s[a], 16)
    s[c] = (s[c] + s[d]) & 0xffffffff; s[b] = rol32(s[b] ^ s[c], 12)
    s[a] = (s[a] + s[b]) & 0xffffffff; s[d] = rol32(s[d] ^ s[a], 8)
    s[c] = (s[c] + s[d]) & 0xffffffff; s[b] = rol32(s[b] ^ s[c], 7)

def chacha_rounds(state, rounds=20):
    s = list(state)
    for _ in range(rounds // 2):
        chacha_qr(s, 0, 4, 8, 12); chacha_qr(s, 1, 5, 9, 13)
        chacha_qr(s, 2, 6, 10, 14); chacha_qr(s, 3, 7, 11, 15)
        chacha_qr(s, 0, 5, 10, 15); chacha_qr(s, 1, 6, 11, 12)
        chacha_qr(s, 2, 7, 8, 13); chacha_qr(s, 3, 4, 9, 14)
    return s

def hchacha20(key, nonce16):
    st = list(struct.unpack("<4I8I4I", b"expand 32-byte k" + key + nonce16))
    s = chacha_rounds(st, 20)
    return struct.pack("<8I", *(s[0:4] + s[12:16]))

def chacha_xor(key, nonce12, data, counter=0, rounds=20):
    out = bytearray()
    for off in range(0, len(data), 64):
        st = list(struct.unpack("<4I8II3I", b"expand 32-byte k" + key + struct.pack("<I", counter) + nonce12))
        w = chacha_rounds(st, rounds)
        blk = struct.pack("<16I", *((w[i] + st[i]) & 0xffffffff for i in range(16)))
        chunk = data[off:off+64]
        out.extend(a ^ b for a, b in zip(chunk, blk))
        counter = (counter + 1) & 0xffffffff
    return bytes(out)

def poly1305(key32, msg):
    r = int.from_bytes(key32[:16], "little") & 0x0ffffffc0ffffffc0ffffffc0fffffff
    s = int.from_bytes(key32[16:32], "little")
    p = (1 << 130) - 5
    acc = 0
    for i in range(0, len(msg), 16):
        chunk = msg[i:i+16]
        n = int.from_bytes(chunk + b"\x01", "little")
        acc = ((acc + n) * r) % p
    return ((acc + s) & ((1 << 128) - 1)).to_bytes(16, "little")

def xchacha20_poly1305_seal(key, nonce24, aad, pt):
    subkey = hchacha20(key, nonce24[:16])
    n12 = b"\x00\x00\x00\x00" + nonce24[16:24]
    otk = chacha_xor(subkey, n12, b"\x00" * 64, counter=0)[:32]
    ct = chacha_xor(subkey, n12, pt, counter=1)
    pad_aad = b"\x00" * ((-len(aad)) % 16)
    pad_ct = b"\x00" * ((-len(ct)) % 16)
    mac_data = aad + pad_aad + ct + pad_ct + struct.pack("<QQ", len(aad), len(ct))
    return ct, poly1305(otk, mac_data)

# draft-irtf-cfrg-xchacha §2.2.1
hc_key = bytes(range(32))
hc_nonce = bytes.fromhex("000000090000004a0000000031415927")
hc_exp = bytes.fromhex("82413b4227b27bfed30e42508a877d73a0f9e4d58a74a853c12ec41326d3ecdc")
assert hchacha20(hc_key, hc_nonce) == hc_exp

# draft-irtf-cfrg-xchacha §A.3.1
xc_key = bytes(range(0x80, 0xa0))
xc_nonce = bytes(range(0x40, 0x58))
xc_aad = bytes.fromhex("50515253c0c1c2c3c4c5c6c7")
xc_pt = b"Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
xc_ct, xc_tag = xchacha20_poly1305_seal(xc_key, xc_nonce, xc_aad, xc_pt)
assert xc_tag == bytes.fromhex("c0875924c1c7987947deafd8780acf49")
assert len(xc_pt) == 114 and len(xc_ct) == 114

# ChaCha8 / ChaCha12 / ChaCha20 (RFC 8439 §2.4.2 key/nonce)
cc_key = bytes(range(32))
cc_nonce = bytes.fromhex("000000000000004a00000000")
cc_pt = b"\x00" * 64
cc20_exp = chacha_xor(cc_key, cc_nonce, cc_pt, counter=1, rounds=20)
cc12_exp = chacha_xor(cc_key, cc_nonce, cc_pt, counter=1, rounds=12)
cc8_exp = chacha_xor(cc_key, cc_nonce, cc_pt, counter=1, rounds=8)

# ---- 2. Salsa20 / HSalsa20 / XSalsa20 / NaCl secretbox ----
def salsa_qr(y, a, b, c, d):
    y[b] ^= rol32((y[a] + y[d]) & 0xffffffff, 7)
    y[c] ^= rol32((y[b] + y[a]) & 0xffffffff, 9)
    y[d] ^= rol32((y[c] + y[b]) & 0xffffffff, 13)
    y[a] ^= rol32((y[d] + y[c]) & 0xffffffff, 18)

def salsa_rounds(state, rounds=20):
    x = list(state)
    for _ in range(rounds // 2):
        salsa_qr(x, 0, 4, 8, 12); salsa_qr(x, 5, 9, 13, 1)
        salsa_qr(x, 10, 14, 2, 6); salsa_qr(x, 15, 3, 7, 11)
        salsa_qr(x, 0, 1, 2, 3); salsa_qr(x, 5, 6, 7, 4)
        salsa_qr(x, 10, 11, 8, 9); salsa_qr(x, 15, 12, 13, 14)
    return x

def hsalsa20(key, nonce16):
    c = struct.unpack("<4I", b"expand 32-byte k")
    k = struct.unpack("<8I", key)
    n = struct.unpack("<4I", nonce16)
    st = [c[0], k[0], k[1], k[2], k[3], c[1], n[0], n[1], n[2], n[3], c[2], k[4], k[5], k[6], k[7], c[3]]
    x = salsa_rounds(st, 20)
    return struct.pack("<8I", x[0], x[5], x[10], x[15], x[6], x[7], x[8], x[9])

def salsa20_xor(key, nonce8, data, counter=0):
    c = struct.unpack("<4I", b"expand 32-byte k")
    k = struct.unpack("<8I", key)
    n = struct.unpack("<2I", nonce8)
    out = bytearray()
    for off in range(0, len(data), 64):
        st = [c[0], k[0], k[1], k[2], k[3], c[1], n[0], n[1], counter & 0xffffffff, (counter >> 32) & 0xffffffff,
              c[2], k[4], k[5], k[6], k[7], c[3]]
        x = salsa_rounds(st, 20)
        blk = struct.pack("<16I", *((x[i] + st[i]) & 0xffffffff for i in range(16)))
        chunk = data[off:off+64]
        out.extend(a ^ b for a, b in zip(chunk, blk))
        counter += 1
    return bytes(out)

def secretbox_seal(key, nonce24, pt):
    subkey = hsalsa20(key, nonce24[:16])
    ks = salsa20_xor(subkey, nonce24[16:24], b"\x00" * (32 + len(pt)), counter=0)
    otk = ks[:32]
    ct = bytes(a ^ b for a, b in zip(pt, ks[32:]))
    tag = poly1305(otk, ct)
    return ct, tag

# Salsa20 eSTREAM set 1 vector 0 (key = 80 00..00, nonce = 00..00)
s20_key = b"\x80" + b"\x00" * 31
s20_nonce = b"\x00" * 8
s20_exp = salsa20_xor(s20_key, s20_nonce, b"\x00" * 64, counter=0)
# Known eSTREAM Salsa20/20 set 1 vector 0 first 16 bytes: e3be8fdd8beca2e3ea8ef9475b29a6e7
assert s20_exp[:16] == bytes.fromhex("e3be8fdd8beca2e3ea8ef9475b29a6e7")

# Official NaCl tests/secretbox.c vector (also tests HSalsa20 & XSalsa20!)
sb_key = bytes.fromhex("1b27556473e985d462cd51197a9a46c76009549eac6474f206c4ee0844f68389")
sb_nonce = bytes.fromhex("69696ee955b62b73cd62bda875fc73d68219e0036b7a0b37")
sb_pt = bytes.fromhex(
    "be075fc53c81f2d5cf141316ebeb0c7b5228c52a4c62cbd44b66849b64244ffc"
    "e5ecbaaf33bd751a1ac728d45e6c61296cdc3c01233561f41db66cce314adb31"
    "0e3be8250c46f06dceea3a7fa1348057e2f6556ad6b1318a024a838f21af1fde"
    "048977eb48f59ffd4924ca1c60902e52f0a089bc76897040e082f93776384864"
    "5e0705"
)
hs_exp = hsalsa20(sb_key, sb_nonce[:16])
xs_exp = salsa20_xor(hs_exp, sb_nonce[16:24], b"\x00" * 64, counter=0)
sb_ct, sb_tag = secretbox_seal(sb_key, sb_nonce, sb_pt)
assert sb_tag == bytes.fromhex("f3ffc7703f9400e52a7dfb4b3d3305d9")
assert len(sb_pt) == 131

# ---- 3. Twofish 128/192/256 (Schneier ecb_tbl.txt / NESSIE) ----
Q0_T = [
    [0x8,0x1,0x7,0xd,0x6,0xf,0x3,0x2,0x0,0xb,0x5,0x9,0xe,0xc,0xa,0x4],
    [0xe,0xc,0xb,0x8,0x1,0x2,0x3,0x5,0xf,0x4,0xa,0x6,0x7,0x0,0x9,0xd],
    [0xb,0xa,0x5,0xe,0x6,0xd,0x9,0x0,0xc,0x8,0xf,0x3,0x2,0x4,0x7,0x1],
    [0xd,0x7,0xf,0x4,0x1,0x2,0x6,0xe,0x9,0xb,0x3,0x0,0x8,0x5,0xc,0xa],
]
Q1_T = [
    [0x2,0x8,0xb,0xd,0xf,0x7,0x6,0xe,0x3,0x1,0x9,0x4,0x0,0xa,0xc,0x5],
    [0x1,0xe,0x2,0xb,0x4,0xc,0x3,0x7,0x6,0xd,0xa,0x5,0xf,0x9,0x0,0x8],
    [0x4,0xc,0x7,0x5,0x1,0x6,0x9,0xa,0x0,0xe,0xd,0x8,0x2,0xb,0x3,0xf],
    [0xb,0x9,0x5,0x1,0xc,0x3,0xd,0xe,0x6,0x4,0x7,0xf,0x2,0x0,0x8,0xa],
]
def qperm(x, t):
    a0, b0 = x >> 4, x & 0xf
    a1 = a0 ^ b0
    b1 = a0 ^ (((b0 >> 1) | ((b0 & 1) << 3)) & 0xf) ^ ((8 * a0) & 0xf)
    a2, b2 = t[0][a1], t[1][b1]
    a3 = a2 ^ b2
    b3 = a2 ^ (((b2 >> 1) | ((b2 & 1) << 3)) & 0xf) ^ ((8 * a2) & 0xf)
    a4, b4 = t[2][a3], t[3][b3]
    return (b4 << 4) | a4
Q = [[qperm(i, Q0_T) for i in range(256)], [qperm(i, Q1_T) for i in range(256)]]
def gf_mul(a, b, poly):
    r = 0
    for _ in range(8):
        if b & 1: r ^= a
        hi = a & 0x80
        a = (a << 1) & 0xff
        if hi: a ^= poly & 0xff
        b >>= 1
    return r
MDS = [[0x01,0xef,0x5b,0x5b],[0x5b,0xef,0xef,0x01],[0xef,0x5b,0x01,0xef],[0xef,0x01,0xef,0x5b]]
RS = [
    [0x01,0xa4,0x55,0x87,0x5a,0x58,0xdb,0x9e],
    [0xa4,0x56,0x82,0xf3,0x1e,0xc6,0x68,0xe5],
    [0x02,0xa1,0xfc,0xc1,0x47,0xae,0x3d,0x19],
    [0xa4,0x55,0x87,0x5a,0x58,0xdb,0x9e,0x03],
]
def tf_h(x, L):
    k = len(L)
    y = [(x >> (8*i)) & 0xff for i in range(4)]
    lb = [[(w >> (8*i)) & 0xff for i in range(4)] for w in L]
    if k == 4: y = [Q[1][y[0]]^lb[3][0], Q[0][y[1]]^lb[3][1], Q[0][y[2]]^lb[3][2], Q[1][y[3]]^lb[3][3]]
    if k >= 3: y = [Q[1][y[0]]^lb[2][0], Q[1][y[1]]^lb[2][1], Q[0][y[2]]^lb[2][2], Q[0][y[3]]^lb[2][3]]
    y = [Q[0][y[0]]^lb[1][0], Q[1][y[1]]^lb[1][1], Q[0][y[2]]^lb[1][2], Q[1][y[3]]^lb[1][3]]
    y = [Q[0][y[0]]^lb[0][0], Q[0][y[1]]^lb[0][1], Q[1][y[2]]^lb[0][2], Q[1][y[3]]^lb[0][3]]
    y = [Q[1][y[0]], Q[0][y[1]], Q[1][y[2]], Q[0][y[3]]]
    z = 0
    for r in range(4):
        acc = 0
        for c in range(4): acc ^= gf_mul(MDS[r][c], y[c], 0x169)
        z |= acc << (8*r)
    return z
def twofish_encrypt(key, pt):
    k = len(key) // 8
    words = list(struct.unpack(f"<{2*k}I", key))
    Me, Mo = words[0::2], words[1::2]
    S = []
    for i in range(k):
        chunk = key[8*i:8*i+8]
        w = 0
        for r in range(4):
            acc = 0
            for c in range(8): acc ^= gf_mul(RS[r][c], chunk[c], 0x14d)
            w |= acc << (8*r)
        S.insert(0, w)
    rk = []
    for i in range(20):
        A = tf_h((2*i) * 0x01010101, Me)
        B = rol32(tf_h((2*i + 1) * 0x01010101, Mo), 8)
        rk.append((A + B) & 0xffffffff)
        rk.append(rol32((A + 2*B) & 0xffffffff, 9))
    R = [w ^ rk[i] for i, w in enumerate(struct.unpack("<4I", pt))]
    for r in range(16):
        T0 = tf_h(R[0], S)
        T1 = tf_h(rol32(R[1], 8), S)
        F0 = (T0 + T1 + rk[2*r + 8]) & 0xffffffff
        F1 = (T0 + 2*T1 + rk[2*r + 9]) & 0xffffffff
        R[2] = ror32(R[2] ^ F0, 1)
        R[3] = rol32(R[3], 1) ^ F1
        R = [R[2], R[3], R[0], R[1]]
    out = [R[2] ^ rk[4], R[3] ^ rk[5], R[0] ^ rk[6], R[1] ^ rk[7]]
    return struct.pack("<4I", *out)

tf128_z_ct = bytes.fromhex("9f589f5cf6122c32b6bfec2f2ae8c35a")
tf192_z_ct = bytes.fromhex("efa71f788965bd4453f860178fc19101")
tf256_z_ct = bytes.fromhex("57ff739d4dc92c1bd7fc01700cc8216f")
assert twofish_encrypt(b"\x00"*16, b"\x00"*16) == tf128_z_ct
assert twofish_encrypt(b"\x00"*24, b"\x00"*16) == tf192_z_ct
assert twofish_encrypt(b"\x00"*32, b"\x00"*16) == tf256_z_ct

tf128_nz_k = bytes.fromhex("9f589f5cf6122c32b6bfec2f2ae8c35a")
tf128_nz_pt = bytes.fromhex("d491db16e7b1c39e86cb086b789f5419")
tf128_nz_ct = bytes.fromhex("019f9809de1711858faac3a3ba20fbc3")
assert twofish_encrypt(tf128_nz_k, tf128_nz_pt) == tf128_nz_ct

tf192_nz_k = bytes(range(1, 25))
tf192_nz_pt = bytes(range(0x10, 0x20))
tf192_nz_ct = twofish_encrypt(tf192_nz_k, tf192_nz_pt)

tf256_nz_k = bytes(range(1, 33))
tf256_nz_pt = bytes(range(0x20, 0x30))
tf256_nz_ct = twofish_encrypt(tf256_nz_k, tf256_nz_pt)

# ---- 4. Serpent 128/192/256 (NESSIE) ----
SERPENT_SBOX = [
    [3,8,15,1,10,6,5,11,14,13,4,2,7,0,9,12],
    [15,12,2,7,9,0,5,10,1,11,14,8,6,13,3,4],
    [8,6,7,9,3,12,10,15,13,1,14,4,0,11,5,2],
    [0,15,11,8,12,9,6,3,13,1,2,4,10,7,5,14],
    [1,15,8,3,12,0,11,6,2,5,4,10,9,14,7,13],
    [15,5,2,11,4,10,9,12,0,3,14,8,13,6,7,1],
    [7,2,12,5,8,4,6,11,14,9,1,15,13,3,10,0],
    [1,13,15,0,14,8,2,11,7,4,12,10,9,3,5,6],
]
def serpent_sbox_bs(words, idx):
    sb = SERPENT_SBOX[idx]
    out = [0, 0, 0, 0]
    for bit in range(32):
        n = ((words[0]>>bit)&1) | (((words[1]>>bit)&1)<<1) | (((words[2]>>bit)&1)<<2) | (((words[3]>>bit)&1)<<3)
        v = sb[n]
        for j in range(4):
            out[j] |= ((v >> j) & 1) << bit
    return out
def serpent_encrypt(key, pt):
    padded = bytearray(32)
    padded[:len(key)] = key
    if len(key) < 32: padded[len(key)] = 1
    w = list(struct.unpack("<8I", padded))
    for i in range(132):
        w.append(rol32(w[i] ^ w[i+3] ^ w[i+5] ^ w[i+7] ^ 0x9e3779b9 ^ i, 11))
    rk = [serpent_sbox_bs(w[8+4*r:12+4*r], (35-r)&7) for r in range(33)]
    x = list(struct.unpack("<4I", pt))
    for r in range(31):
        x = [x[i] ^ rk[r][i] for i in range(4)]
        x = serpent_sbox_bs(x, r & 7)
        x[0] = rol32(x[0], 13); x[2] = rol32(x[2], 3)
        x[1] ^= x[0] ^ x[2]; x[3] ^= x[2] ^ ((x[0] << 3) & 0xffffffff)
        x[1] = rol32(x[1], 1); x[3] = rol32(x[3], 7)
        x[0] ^= x[1] ^ x[3]; x[2] ^= x[3] ^ ((x[1] << 7) & 0xffffffff)
        x[0] = rol32(x[0], 5); x[2] = rol32(x[2], 22)
    x = [x[i] ^ rk[31][i] for i in range(4)]
    x = serpent_sbox_bs(x, 7)
    x = [x[i] ^ rk[32][i] for i in range(4)]
    return struct.pack("<4I", *x)

sp128_z_ct = bytes.fromhex("3620b17ae6a993d09618b8768266bae9")
sp192_z_ct = bytes.fromhex("a583ef976a292b406bbd5dc8256b0442")
sp256_z_ct = bytes.fromhex("49672ba898d98df95019180445491089")
assert serpent_encrypt(b"\x00"*16, b"\x00"*16) == sp128_z_ct
assert serpent_encrypt(b"\x00"*24, b"\x00"*16) == sp192_z_ct
assert serpent_encrypt(b"\x00"*32, b"\x00"*16) == sp256_z_ct

sp128_nz_k = bytes(range(0x00, 0x10))
sp128_nz_pt = bytes(range(0x10, 0x20))
sp128_nz_ct = serpent_encrypt(sp128_nz_k, sp128_nz_pt)

sp192_nz_k = bytes(range(0x00, 0x18))
sp192_nz_pt = bytes(range(0x20, 0x30))
sp192_nz_ct = serpent_encrypt(sp192_nz_k, sp192_nz_pt)

sp256_nz_k = bytes(range(0x00, 0x20))
sp256_nz_pt = bytes(range(0x30, 0x40))
sp256_nz_ct = serpent_encrypt(sp256_nz_k, sp256_nz_pt)

out = [
    fmt_bytes("zeros64", b"\x00" * 64),
    fmt_bytes("hc_key", hc_key),
    fmt_bytes("hc_nonce", hc_nonce),
    fmt_bytes("hc_exp", hc_exp),
    fmt_bytes("xc_key", xc_key),
    fmt_bytes("xc_nonce", xc_nonce),
    fmt_bytes("xc_aad", xc_aad),
    fmt_bytes("xc_pt", xc_pt),
    fmt_bytes("xc_ct", xc_ct),
    fmt_bytes("xc_tag", xc_tag),
    fmt_bytes("cc_key", cc_key),
    fmt_bytes("cc_nonce", cc_nonce),
    fmt_bytes("cc20_exp", cc20_exp),
    fmt_bytes("cc12_exp", cc12_exp),
    fmt_bytes("cc8_exp", cc8_exp),
    fmt_bytes("s20_key", s20_key),
    fmt_bytes("s20_nonce", s20_nonce),
    fmt_bytes("s20_exp", s20_exp),
    fmt_bytes("sb_key", sb_key),
    fmt_bytes("sb_nonce", sb_nonce),
    fmt_bytes("hs_exp", hs_exp),
    fmt_bytes("xs_exp", xs_exp),
    fmt_bytes("sb_pt", sb_pt),
    fmt_bytes("sb_ct", sb_ct),
    fmt_bytes("sb_tag", sb_tag),
    fmt_bytes("tf128_z_ct", tf128_z_ct),
    fmt_bytes("tf192_z_ct", tf192_z_ct),
    fmt_bytes("tf256_z_ct", tf256_z_ct),
    fmt_bytes("tf128_nz_k", tf128_nz_k),
    fmt_bytes("tf128_nz_pt", tf128_nz_pt),
    fmt_bytes("tf128_nz_ct", tf128_nz_ct),
    fmt_bytes("tf192_nz_k", tf192_nz_k),
    fmt_bytes("tf192_nz_pt", tf192_nz_pt),
    fmt_bytes("tf192_nz_ct", tf192_nz_ct),
    fmt_bytes("tf256_nz_k", tf256_nz_k),
    fmt_bytes("tf256_nz_pt", tf256_nz_pt),
    fmt_bytes("tf256_nz_ct", tf256_nz_ct),
    fmt_bytes("sp128_z_ct", sp128_z_ct),
    fmt_bytes("sp192_z_ct", sp192_z_ct),
    fmt_bytes("sp256_z_ct", sp256_z_ct),
    fmt_bytes("sp128_nz_k", sp128_nz_k),
    fmt_bytes("sp128_nz_pt", sp128_nz_pt),
    fmt_bytes("sp128_nz_ct", sp128_nz_ct),
    fmt_bytes("sp192_nz_k", sp192_nz_k),
    fmt_bytes("sp192_nz_pt", sp192_nz_pt),
    fmt_bytes("sp192_nz_ct", sp192_nz_ct),
    fmt_bytes("sp256_nz_k", sp256_nz_k),
    fmt_bytes("sp256_nz_pt", sp256_nz_pt),
    fmt_bytes("sp256_nz_ct", sp256_nz_ct),
]

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out))
PYEOF

echo "=== 6. Dual-Arch Runtime Verification (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/crypto/ct.hydro" as ct
import "std/crypto/chacha20_poly1305.hydro" as cc
import "std/crypto/xchacha20.hydro" as xchacha20
import "std/crypto/salsa20.hydro" as salsa20
import "std/crypto/twofish.hydro" as twofish
import "std/crypto/serpent.hydro" as serpent

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=tf_ks_buf + 8192)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

// _memeq(a, b, n) -> 1 if equal, 0 otherwise
_memeq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
		let rv @ abi.ret0, idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1
		idx = 0
		while idx <u n do
			ba = mem8[pa + idx]
			bb = mem8[pb + idx]
			if ba ~= bb then
				rv = 0
				ret
			end
			idx += 1
		end
		rv = 1
		ret
	end

// _is_all_zero(buf, n) -> 1 if all bytes are 0, 0 otherwise
_is_all_zero:
	do
		let buf @ abi.arg0, n @ abi.arg1
		let rv @ abi.ret0, idx @ abi.arg2, b @ abi.t0
		idx = 0
		while idx <u n do
			b = mem8[buf + idx]
			if b ~= 0 then
				rv = 0
				ret
			end
			idx += 1
		end
		rv = 1
		ret
	end

// _memset(buf, val, n)
_memset:
	do
		let buf @ abi.arg0, val @ abi.arg1, n @ abi.arg2
		let idx @ abi.arg3
		idx = 0
		while idx <u n do
			mem8[buf + idx] = val
			idx += 1
		end
		ret
	end

// _memcpy(dst, src, n)
_memcpy:
	do
		let dst @ abi.arg0, src @ abi.arg1, n @ abi.arg2
		let idx @ abi.arg3, b @ abi.t0
		idx = 0
		while idx <u n do
			b = mem8[src + idx]
			mem8[dst + idx] = b
			idx += 1
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0
		let t0 @ abi.t0
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3

		frame locals(params: u8[64], out_buf: u8[256], dec_buf: u8[256], tag_buf: u8[32], aad_buf: u8[32], sp_ks: u8[528]), align 16
			addr_stack @p0, frame.params
			addr_stack @p1, frame.out_buf
			addr_stack @p2, frame.dec_buf
			addr_stack @p3, frame.tag_buf

			// ================================================================
			// 1. XChaCha20: HChaCha20 §2.2.1, AEAD §A.3.1, tamper+wipe, stream_xor, ChaCha8/12/20
			// ================================================================
			addr.near @a0, hc_key
			addr.near @a1, hc_nonce
			a2 = p1
			invoke xchacha20.hchacha20

			a0 = p1
			addr.near @a1, hc_exp
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 10
				invoke _exit_code
			end

			// XChaCha20-Poly1305 seal (§A.3.1)
			addr.near @t0, xc_key
			mem64[p0 + xchacha20.XChaChaParams.key] = t0
			addr.near @t0, xc_nonce
			mem64[p0 + xchacha20.XChaChaParams.nonce] = t0
			addr.near @t0, xc_aad
			mem64[p0 + xchacha20.XChaChaParams.aad] = t0
			t0 = 12
			mem64[p0 + xchacha20.XChaChaParams.aad_len] = t0
			addr.near @t0, xc_pt
			mem64[p0 + xchacha20.XChaChaParams.src] = t0
			mem64[p0 + xchacha20.XChaChaParams.dst] = p1
			t0 = 114
			mem64[p0 + xchacha20.XChaChaParams.len] = t0
			mem64[p0 + xchacha20.XChaChaParams.tag] = p3

			a0 = p0
			invoke xchacha20.seal
			if rv ~= 1 then
				a0 = 11
				invoke _exit_code
			end

			a0 = p1
			addr.near @a1, xc_ct
			a2 = 114
			invoke _memeq
			if rv ~= 1 then
				a0 = 12
				invoke _exit_code
			end

			a0 = p3
			addr.near @a1, xc_tag
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 13
				invoke _exit_code
			end

			// XChaCha20-Poly1305 open (valid)
			mem64[p0 + xchacha20.XChaChaParams.src] = p1
			mem64[p0 + xchacha20.XChaChaParams.dst] = p2
			a0 = p0
			invoke xchacha20.open
			if rv ~= 1 then
				a0 = 14
				invoke _exit_code
			end

			a0 = p2
			addr.near @a1, xc_pt
			a2 = 114
			invoke _memeq
			if rv ~= 1 then
				a0 = 15
				invoke _exit_code
			end

			// Tampered tag rejection + plaintext wipe check
			a0 = p2
			a1 = 0xaa
			a2 = 114
			invoke _memset
			t0 = mem8[p3 + 0]
			t0 ^= 0x01
			mem8[p3 + 0] = t0

			a0 = p0
			invoke xchacha20.open
			if rv ~= 0 then
				a0 = 16
				invoke _exit_code
			end
			a0 = p2
			a1 = 114
			invoke _is_all_zero
			if rv ~= 1 then
				a0 = 17
				invoke _exit_code
			end

			// Restore tag, tamper AAD + plaintext wipe check
			t0 = mem8[p3 + 0]
			t0 ^= 0x01
			mem8[p3 + 0] = t0

			addr_stack @a0, frame.aad_buf
			addr.near @a1, xc_aad
			a2 = 12
			invoke _memcpy
			addr_stack @a0, frame.aad_buf
			t0 = mem8[a0 + 3]
			t0 ^= 0x80
			mem8[a0 + 3] = t0
			mem64[p0 + xchacha20.XChaChaParams.aad] = a0

			a0 = p2
			a1 = 0xbb
			a2 = 114
			invoke _memset

			a0 = p0
			invoke xchacha20.open
			if rv ~= 0 then
				a0 = 18
				invoke _exit_code
			end
			a0 = p2
			a1 = 114
			invoke _is_all_zero
			if rv ~= 1 then
				a0 = 19
				invoke _exit_code
			end

			// XChaCha20 stream_xor (counter=1 must match §A.3.1 ciphertext)
			addr.near @t0, xc_key
			mem64[p0 + xchacha20.XChaChaStreamParams.key] = t0
			addr.near @t0, xc_nonce
			mem64[p0 + xchacha20.XChaChaStreamParams.nonce] = t0
			addr.near @t0, xc_pt
			mem64[p0 + xchacha20.XChaChaStreamParams.src] = t0
			mem64[p0 + xchacha20.XChaChaStreamParams.dst] = p1
			t0 = 114
			mem64[p0 + xchacha20.XChaChaStreamParams.len] = t0
			t0 = 1
			mem32[p0 + xchacha20.XChaChaStreamParams.counter] = t0:32
			t0 = 0
			mem32[p0 + xchacha20.XChaChaStreamParams.pad0] = t0:32

			a0 = p0
			invoke xchacha20.stream_xor
			a0 = p1
			addr.near @a1, xc_ct
			a2 = 114
			invoke _memeq
			if rv ~= 1 then
				a0 = 20
				invoke _exit_code
			end

			// ChaCha20 / ChaCha12 / ChaCha8 via stream_xor_rounds
			addr.near @t0, cc_key
			mem64[p0 + xchacha20.ChaChaRoundsParams.key] = t0
			addr.near @t0, cc_nonce
			mem64[p0 + xchacha20.ChaChaRoundsParams.nonce] = t0
			addr.near @t0, zeros64
			mem64[p0 + xchacha20.ChaChaRoundsParams.src] = t0
			mem64[p0 + xchacha20.ChaChaRoundsParams.dst] = p1
			t0 = 64
			mem64[p0 + xchacha20.ChaChaRoundsParams.len] = t0
			t0 = 1
			mem32[p0 + xchacha20.ChaChaRoundsParams.counter] = t0:32

			t0 = 20
			mem32[p0 + xchacha20.ChaChaRoundsParams.rounds] = t0:32
			a0 = p0
			invoke xchacha20.stream_xor_rounds
			a0 = p1
			addr.near @a1, cc20_exp
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 21
				invoke _exit_code
			end

			t0 = 12
			mem32[p0 + xchacha20.ChaChaRoundsParams.rounds] = t0:32
			a0 = p0
			invoke xchacha20.stream_xor_rounds
			a0 = p1
			addr.near @a1, cc12_exp
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 22
				invoke _exit_code
			end

			t0 = 8
			mem32[p0 + xchacha20.ChaChaRoundsParams.rounds] = t0:32
			a0 = p0
			invoke xchacha20.stream_xor_rounds
			a0 = p1
			addr.near @a1, cc8_exp
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 23
				invoke _exit_code
			end

			// ================================================================
			// 2. Salsa20 / HSalsa20 / XSalsa20 / NaCl secretbox
			// ================================================================
			// Salsa20 stream_xor (eSTREAM set 1 vector 0)
			addr.near @t0, s20_key
			mem64[p0 + salsa20.SalsaStreamParams.key] = t0
			addr.near @t0, s20_nonce
			mem64[p0 + salsa20.SalsaStreamParams.nonce] = t0
			addr.near @t0, zeros64
			mem64[p0 + salsa20.SalsaStreamParams.src] = t0
			mem64[p0 + salsa20.SalsaStreamParams.dst] = p1
			t0 = 64
			mem64[p0 + salsa20.SalsaStreamParams.len] = t0
			t0 = 0
			mem64[p0 + salsa20.SalsaStreamParams.counter] = t0

			a0 = p0
			invoke salsa20.stream_xor
			a0 = p1
			addr.near @a1, s20_exp
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 30
				invoke _exit_code
			end

			// HSalsa20
			addr.near @a0, sb_key
			addr.near @a1, sb_nonce
			a2 = p1
			invoke salsa20.hsalsa20
			a0 = p1
			addr.near @a1, hs_exp
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 31
				invoke _exit_code
			end

			// XSalsa20 stream_xor
			addr.near @t0, sb_key
			mem64[p0 + salsa20.SalsaStreamParams.key] = t0
			addr.near @t0, sb_nonce
			mem64[p0 + salsa20.SalsaStreamParams.nonce] = t0
			addr.near @t0, zeros64
			mem64[p0 + salsa20.SalsaStreamParams.src] = t0
			mem64[p0 + salsa20.SalsaStreamParams.dst] = p1
			t0 = 64
			mem64[p0 + salsa20.SalsaStreamParams.len] = t0
			t0 = 0
			mem64[p0 + salsa20.SalsaStreamParams.counter] = t0

			a0 = p0
			invoke salsa20.xsalsa20_xor
			a0 = p1
			addr.near @a1, xs_exp
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 32
				invoke _exit_code
			end

			// NaCl secretbox_seal (official NaCl tests/secretbox.c vector)
			addr.near @t0, sb_key
			mem64[p0 + salsa20.SecretboxParams.key] = t0
			addr.near @t0, sb_nonce
			mem64[p0 + salsa20.SecretboxParams.nonce] = t0
			addr.near @t0, sb_pt
			mem64[p0 + salsa20.SecretboxParams.src] = t0
			mem64[p0 + salsa20.SecretboxParams.dst] = p1
			t0 = 131
			mem64[p0 + salsa20.SecretboxParams.len] = t0
			mem64[p0 + salsa20.SecretboxParams.tag] = p3

			a0 = p0
			invoke salsa20.secretbox_seal
			if rv ~= 1 then
				a0 = 33
				invoke _exit_code
			end

			a0 = p1
			addr.near @a1, sb_ct
			a2 = 131
			invoke _memeq
			if rv ~= 1 then
				a0 = 34
				invoke _exit_code
			end

			a0 = p3
			addr.near @a1, sb_tag
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 35
				invoke _exit_code
			end

			// NaCl secretbox_open (valid)
			mem64[p0 + salsa20.SecretboxParams.src] = p1
			mem64[p0 + salsa20.SecretboxParams.dst] = p2
			a0 = p0
			invoke salsa20.secretbox_open
			if rv ~= 1 then
				a0 = 36
				invoke _exit_code
			end

			a0 = p2
			addr.near @a1, sb_pt
			a2 = 131
			invoke _memeq
			if rv ~= 1 then
				a0 = 37
				invoke _exit_code
			end

			// NaCl secretbox_open tampered tag rejection + wipe
			a0 = p2
			a1 = 0xcc
			a2 = 131
			invoke _memset
			t0 = mem8[p3 + 15]
			t0 ^= 0x01
			mem8[p3 + 15] = t0

			a0 = p0
			invoke salsa20.secretbox_open
			if rv ~= 0 then
				a0 = 38
				invoke _exit_code
			end
			a0 = p2
			a1 = 131
			invoke _is_all_zero
			if rv ~= 1 then
				a0 = 39
				invoke _exit_code
			end

			// ================================================================
			// 3. Twofish 128/192/256 (Schneier ecb_tbl.txt / NESSIE)
			// ================================================================
			addr.near @p0, tf_ks_buf

			// Invalid key length rejection
			a0 = p0
			addr.near @a1, zeros64
			a2 = 15
			invoke twofish.init
			if rv ~= 0 then
				a0 = 40
				invoke _exit_code
			end

			// Twofish-128 zero key
			a0 = p0
			addr.near @a1, zeros64
			a2 = 16
			invoke twofish.init
			if rv ~= 1 then
				a0 = 41
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, zeros64
			a2 = p1
			invoke twofish.encrypt_block
			a0 = p1
			addr.near @a1, tf128_z_ct
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 42
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke twofish.decrypt_block
			a0 = p2
			addr.near @a1, zeros64
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 43
				invoke _exit_code
			end

			// Twofish-128 nonzero (Schneier ecb_tbl.txt I=3)
			a0 = p0
			addr.near @a1, tf128_nz_k
			a2 = 16
			invoke twofish.init
			if rv ~= 1 then
				a0 = 44
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, tf128_nz_pt
			a2 = p1
			invoke twofish.encrypt_block
			a0 = p1
			addr.near @a1, tf128_nz_ct
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 45
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke twofish.decrypt_block
			a0 = p2
			addr.near @a1, tf128_nz_pt
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 46
				invoke _exit_code
			end

			// Twofish-192 zero & nonzero
			a0 = p0
			addr.near @a1, zeros64
			a2 = 24
			invoke twofish.init
			if rv ~= 1 then
				a0 = 47
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, zeros64
			a2 = p1
			invoke twofish.encrypt_block
			a0 = p1
			addr.near @a1, tf192_z_ct
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 48
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke twofish.decrypt_block
			a0 = p2
			addr.near @a1, zeros64
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 49
				invoke _exit_code
			end

			a0 = p0
			addr.near @a1, tf192_nz_k
			a2 = 24
			invoke twofish.init
			if rv ~= 1 then
				a0 = 50
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, tf192_nz_pt
			a2 = p1
			invoke twofish.encrypt_block
			a0 = p1
			addr.near @a1, tf192_nz_ct
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 51
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke twofish.decrypt_block
			a0 = p2
			addr.near @a1, tf192_nz_pt
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 52
				invoke _exit_code
			end

			// Twofish-256 zero & nonzero
			a0 = p0
			addr.near @a1, zeros64
			a2 = 32
			invoke twofish.init
			if rv ~= 1 then
				a0 = 53
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, zeros64
			a2 = p1
			invoke twofish.encrypt_block
			a0 = p1
			addr.near @a1, tf256_z_ct
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 54
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke twofish.decrypt_block
			a0 = p2
			addr.near @a1, zeros64
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 55
				invoke _exit_code
			end

			a0 = p0
			addr.near @a1, tf256_nz_k
			a2 = 32
			invoke twofish.init
			if rv ~= 1 then
				a0 = 56
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, tf256_nz_pt
			a2 = p1
			invoke twofish.encrypt_block
			a0 = p1
			addr.near @a1, tf256_nz_ct
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 57
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke twofish.decrypt_block
			a0 = p2
			addr.near @a1, tf256_nz_pt
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 58
				invoke _exit_code
			end

			// ================================================================
			// 4. Serpent 128/192/256 (NESSIE)
			// ================================================================
			addr_stack @p0, frame.sp_ks

			// Invalid key length rejection
			a0 = p0
			addr.near @a1, zeros64
			a2 = 20
			invoke serpent.init
			if rv ~= 0 then
				a0 = 60
				invoke _exit_code
			end

			// Serpent-128 zero & nonzero
			a0 = p0
			addr.near @a1, zeros64
			a2 = 16
			invoke serpent.init
			if rv ~= 1 then
				a0 = 61
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, zeros64
			a2 = p1
			invoke serpent.encrypt_block
			a0 = p1
			addr.near @a1, sp128_z_ct
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 62
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke serpent.decrypt_block
			a0 = p2
			addr.near @a1, zeros64
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 63
				invoke _exit_code
			end

			a0 = p0
			addr.near @a1, sp128_nz_k
			a2 = 16
			invoke serpent.init
			if rv ~= 1 then
				a0 = 64
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, sp128_nz_pt
			a2 = p1
			invoke serpent.encrypt_block
			a0 = p1
			addr.near @a1, sp128_nz_ct
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 65
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke serpent.decrypt_block
			a0 = p2
			addr.near @a1, sp128_nz_pt
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 66
				invoke _exit_code
			end

			// Serpent-192 zero & nonzero
			a0 = p0
			addr.near @a1, zeros64
			a2 = 24
			invoke serpent.init
			if rv ~= 1 then
				a0 = 67
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, zeros64
			a2 = p1
			invoke serpent.encrypt_block
			a0 = p1
			addr.near @a1, sp192_z_ct
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 68
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke serpent.decrypt_block
			a0 = p2
			addr.near @a1, zeros64
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 69
				invoke _exit_code
			end

			a0 = p0
			addr.near @a1, sp192_nz_k
			a2 = 24
			invoke serpent.init
			if rv ~= 1 then
				a0 = 70
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, sp192_nz_pt
			a2 = p1
			invoke serpent.encrypt_block
			a0 = p1
			addr.near @a1, sp192_nz_ct
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 71
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke serpent.decrypt_block
			a0 = p2
			addr.near @a1, sp192_nz_pt
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 72
				invoke _exit_code
			end

			// Serpent-256 zero & nonzero
			a0 = p0
			addr.near @a1, zeros64
			a2 = 32
			invoke serpent.init
			if rv ~= 1 then
				a0 = 73
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, zeros64
			a2 = p1
			invoke serpent.encrypt_block
			a0 = p1
			addr.near @a1, sp256_z_ct
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 74
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke serpent.decrypt_block
			a0 = p2
			addr.near @a1, zeros64
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 75
				invoke _exit_code
			end

			a0 = p0
			addr.near @a1, sp256_nz_k
			a2 = 32
			invoke serpent.init
			if rv ~= 1 then
				a0 = 76
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, sp256_nz_pt
			a2 = p1
			invoke serpent.encrypt_block
			a0 = p1
			addr.near @a1, sp256_nz_ct
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 77
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke serpent.decrypt_block
			a0 = p2
			addr.near @a1, sp256_nz_pt
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 78
				invoke _exit_code
			end

			// All checks passed!
			a0 = 0
			invoke _exit_code
		end
	end
EOF
cat "$TMP/vectors.inc" >> "$TMP/test_runtime.asm"
cat >> "$TMP/test_runtime.asm" <<'EOF'

emit twofish.rodata
emit ct.text
emit cc.text
emit xchacha20.text
emit salsa20.text
emit twofish.text
emit serpent.text

_text_end:
align 4096
tf_ks_buf:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime verification (XChaCha20, Salsa20/NaCl, Twofish 128/192/256, Serpent 128/192/256)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime verification (XChaCha20, Salsa20/NaCl, Twofish 128/192/256, Serpent 128/192/256)!"

echo "ALL TESTS PASSED: tests/test_std_crypto_ciphers_a.sh"
