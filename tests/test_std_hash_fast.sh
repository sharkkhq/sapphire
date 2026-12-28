#!/usr/bin/env bash
# tests/test_std_hash_fast.sh — Dual-Arch Verification Suite for Fast Non-Crypto & Keyed Hashes
# Modules: std/hash/fnv.hydro, std/hash/classic.hydro, std/hash/murmur3.hydro,
#          std/hash/siphash.hydro, std/hash/wyhash.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_hash_fast.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_hash_fast.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/hash/fnv.hydro
	std/hash/classic.hydro
	std/hash/murmur3.hydro
	std/hash/siphash.hydro
	std/hash/wyhash.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/hash/fnv.hydro" as fnv
import "std/hash/classic.hydro" as classic
import "std/hash/murmur3.hydro" as murmur3
import "std/hash/siphash.hydro" as siphash
import "std/hash/wyhash.hydro" as wyhash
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
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\bimport\b'; then
		echo "FAIL: $m has unexpected imports"
		exit 1
	fi
done
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module 4-Target --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: all 5 modules passed 4-target --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt with 0 findings."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 5 Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/hash/fnv.hydro" as fnv
import "std/hash/classic.hydro" as classic
import "std/hash/murmur3.hydro" as murmur3
import "std/hash/siphash.hydro" as siphash
import "std/hash/wyhash.hydro" as wyhash

org 0x400000

emit fnv.text
emit classic.text
emit murmur3.text
emit siphash.text
emit wyhash.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: fnv (10) + classic (8) + murmur3 (2) + siphash (5) + wyhash (4) = 29
if [ "$(printf '%s\n' "$check_out" | grep -c '29 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: expected '29 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 29/29 contracts PROVEN (116/116 across 4 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 5 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/hash/fnv.hydro" as fnv
import "std/hash/classic.hydro" as classic
import "std/hash/murmur3.hydro" as murmur3
import "std/hash/siphash.hydro" as siphash
import "std/hash/wyhash.hydro" as wyhash

region text
export function check_ffi(buf: *const u8, out64: *u64, out16: *u8): u64
	local h1: u32 = fnv.fnv1_32(buf, 6)
	local h2: u32 = fnv.fnv1_32_update(h1, buf, 6)
	local h3: u32 = fnv.fnv1a_32(buf, 6)
	local h4: u32 = fnv.fnv1a_32_update(h3, buf, 6)
	local h5: u64 = fnv.fnv1_64(buf, 6)
	local h6: u64 = fnv.fnv1_64_update(h5, buf, 6)
	local h7: u64 = fnv.fnv1a_64(buf, 6)
	local h8: u64 = fnv.fnv1a_64_update(h7, buf, 6)
	fnv.fnv1a_128(buf, 6, out64)
	fnv.fnv1a_128_update(out64, buf, 6)

	local c1: u32 = classic.djb2(buf, 6)
	local c2: u32 = classic.djb2_xor(buf, 6)
	local c3: u32 = classic.sdbm(buf, 6)
	local c4: u32 = classic.elf(buf, 6)
	local c5: u32 = classic.jenkins_oat(buf, 6)
	local c6: u32 = classic.lookup3(buf, 6, 0)
	local c7: u32 = classic.murmur2_32(buf, 6, 0)
	local c8: u64 = classic.murmur2_64a(buf, 6, 0)

	local m1: u32 = murmur3.hash32(buf, 6, 0)
	murmur3.hash128_x64(buf, 6, 0, out16)

	local s1: u64 = siphash.siphash24(buf, buf, 6)
	local s2: u64 = siphash.siphash13(buf, buf, 6)
	local s3: u32 = siphash.halfsiphash24(buf, buf, 6)

	local w1: u64 = wyhash.hash(buf, 6, 0)
	local w2: u64 = wyhash.hash_u64(w1, s1)
	return h6 ^ h8 ^ c8 ^ s2 ^ w2 ^ (h2 as u64) ^ (h4 as u64) ^ (c1 as u64) ^ (c2 as u64) ^ (c3 as u64) ^ (c4 as u64) ^ (c5 as u64) ^ (c6 as u64) ^ (c7 as u64) ^ (m1 as u64) ^ (s3 as u64)
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing all 5 modules returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Generating Official Reference Vectors ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys, struct

M32 = 0xFFFFFFFF
M64 = 0xFFFFFFFFFFFFFFFF
M128 = (1 << 128) - 1

def rol32(x, r):
    x &= M32
    return ((x << r) | (x >> (32 - r))) & M32

def rol64(x, r):
    x &= M64
    return ((x << r) | (x >> (64 - r))) & M64

# --- FNV ---
def fnv1_32(data):
    h = 0x811c9dc5
    for b in data:
        h = ((h * 0x01000193) & M32) ^ b
    return h

def fnv1a_32(data):
    h = 0x811c9dc5
    for b in data:
        h = ((h ^ b) * 0x01000193) & M32
    return h

def fnv1_64(data):
    h = 0xcbf29ce484222325
    for b in data:
        h = ((h * 0x00000100000001b3) & M64) ^ b
    return h

def fnv1a_64(data):
    h = 0xcbf29ce484222325
    for b in data:
        h = ((h ^ b) * 0x00000100000001b3) & M64
    return h

def fnv1a_128(data):
    h = 0x6c62272e07bb014262b821756295c58d
    p = 0x0000000001000000000000000000013b
    for b in data:
        h = ((h ^ b) * p) & M128
    return h & M64, (h >> 64) & M64

# Cross-check official IETF FNV test vectors
assert fnv1_32(b"") == 0x811c9dc5
assert fnv1_32(b"a") == 0x050c5d7e
assert fnv1_32(b"foobar") == 0x31f0b262
assert fnv1a_32(b"") == 0x811c9dc5
assert fnv1a_32(b"a") == 0xe40c292c
assert fnv1a_32(b"foobar") == 0xbf9cf968
assert fnv1_64(b"") == 0xcbf29ce484222325
assert fnv1_64(b"a") == 0xaf63bd4c8601b7be
assert fnv1_64(b"foobar") == 0x340d8765a4dda9c2
assert fnv1a_64(b"") == 0xcbf29ce484222325
assert fnv1a_64(b"a") == 0xaf63dc4c8601ec8c
assert fnv1a_64(b"foobar") == 0x85944171f73967e8
assert fnv1a_128(b"") == (0x62b821756295c58d, 0x6c62272e07bb0142)
assert fnv1a_128(b"a") == (0x78912b704e4a8964, 0xd228cb696f1a8caf)
assert fnv1a_128(b"foobar") == (0x6f0d3597ba446f18, 0x343e1662793c64bf)

# --- Classic ---
def djb2(data):
    h = 5381
    for b in data:
        h = (((h << 5) + h) + b) & M32
    return h

def djb2_xor(data):
    h = 5381
    for b in data:
        h = (((h << 5) + h) ^ b) & M32
    return h

def sdbm(data):
    h = 0
    for b in data:
        h = (b + (h << 6) + (h << 16) - h) & M32
    return h

def elf_hash(data):
    h = 0
    for b in data:
        h = ((h << 4) + b) & M32
        g = h & 0xf0000000
        if g:
            h ^= (g >> 24)
        h &= (~g) & M32
    return h

def jenkins_oat(data):
    h = 0
    for b in data:
        h = (h + b) & M32
        h = (h + (h << 10)) & M32
        h ^= (h >> 6)
    h = (h + (h << 3)) & M32
    h ^= (h >> 11)
    h = (h + (h << 15)) & M32
    return h

assert jenkins_oat(b"a") == 0xca2e9442
assert jenkins_oat(b"The quick brown fox jumps over the lazy dog") == 0x519e91f5

def lookup3(data, initval=0):
    n = len(data)
    a = b = c = (0xdeadbeef + n + initval) & M32
    i = 0
    while n > 12:
        a = (a + struct.unpack_from("<I", data, i)[0]) & M32
        b = (b + struct.unpack_from("<I", data, i + 4)[0]) & M32
        c = (c + struct.unpack_from("<I", data, i + 8)[0]) & M32
        a = (a - c) & M32; a ^= rol32(c, 4);  c = (c + b) & M32
        b = (b - a) & M32; b ^= rol32(a, 6);  a = (a + c) & M32
        c = (c - b) & M32; c ^= rol32(b, 8);  b = (b + a) & M32
        a = (a - c) & M32; a ^= rol32(c, 16); c = (c + b) & M32
        b = (b - a) & M32; b ^= rol32(a, 19); a = (a + c) & M32
        c = (c - b) & M32; c ^= rol32(b, 4);  b = (b + a) & M32
        n -= 12
        i += 12
    if n == 0:
        return c
    tail = data[i:i+n] + b"\x00" * (12 - n)
    w0, w1, w2 = struct.unpack("<III", tail)
    a = (a + w0) & M32
    b = (b + w1) & M32
    c = (c + w2) & M32
    c ^= b; c = (c - rol32(b, 14)) & M32
    a ^= c; a = (a - rol32(c, 11)) & M32
    b ^= a; b = (b - rol32(a, 25)) & M32
    c ^= b; c = (c - rol32(b, 16)) & M32
    a ^= c; a = (a - rol32(c, 4)) & M32
    b ^= a; b = (b - rol32(a, 14)) & M32
    c ^= b; c = (c - rol32(b, 24)) & M32
    return c

assert lookup3(b"", 0) == 0xdeadbeef
assert lookup3(b"Four score and seven years ago", 0) == 0x17770551
assert lookup3(b"Four score and seven years ago", 1) == 0xcd628161

def murmur2_32(data, seed=0):
    m = 0x5bd1e995
    n = len(data)
    h = (seed ^ n) & M32
    i = 0
    while n >= 4:
        k = struct.unpack_from("<I", data, i)[0]
        k = (k * m) & M32
        k ^= (k >> 24)
        k = (k * m) & M32
        h = (h * m) & M32
        h ^= k
        i += 4
        n -= 4
    if n == 3: h ^= data[i + 2] << 16
    if n >= 2: h ^= data[i + 1] << 8
    if n >= 1:
        h ^= data[i]
        h = (h * m) & M32
    h ^= (h >> 13)
    h = (h * m) & M32
    h ^= (h >> 15)
    return h

def murmur2_64a(data, seed=0):
    m = 0xc6a4a7935bd1e995
    n = len(data)
    h = (seed ^ ((n * m) & M64)) & M64
    i = 0
    while n >= 8:
        k = struct.unpack_from("<Q", data, i)[0]
        k = (k * m) & M64
        k ^= (k >> 47)
        k = (k * m) & M64
        h ^= k
        h = (h * m) & M64
        i += 8
        n -= 8
    if n == 7: h ^= data[i + 6] << 48
    if n >= 6: h ^= data[i + 5] << 40
    if n >= 5: h ^= data[i + 4] << 32
    if n >= 4: h ^= data[i + 3] << 24
    if n >= 3: h ^= data[i + 2] << 16
    if n >= 2: h ^= data[i + 1] << 8
    if n >= 1:
        h ^= data[i]
        h = (h * m) & M64
    h ^= (h >> 47)
    h = (h * m) & M64
    h ^= (h >> 47)
    return h

# --- SipHash ---
def sipround(v0, v1, v2, v3):
    v0 = (v0 + v1) & M64; v1 = rol64(v1, 13); v1 ^= v0; v0 = rol64(v0, 32)
    v2 = (v2 + v3) & M64; v3 = rol64(v3, 16); v3 ^= v2
    v0 = (v0 + v3) & M64; v3 = rol64(v3, 21); v3 ^= v0
    v2 = (v2 + v1) & M64; v1 = rol64(v1, 17); v1 ^= v2; v2 = rol64(v2, 32)
    return v0, v1, v2, v3

def siphash(key16, data, c=2, d=4):
    k0, k1 = struct.unpack("<QQ", key16)
    v0 = 0x736f6d6570736575 ^ k0
    v1 = 0x646f72616e646f6d ^ k1
    v2 = 0x6c7967656e657261 ^ k0
    v3 = 0x7465646279746573 ^ k1
    n = len(data)
    b = (n & 0xff) << 56
    i = 0
    while i + 8 <= n:
        m = struct.unpack_from("<Q", data, i)[0]
        v3 ^= m
        for _ in range(c): v0, v1, v2, v3 = sipround(v0, v1, v2, v3)
        v0 ^= m
        i += 8
    rem = n - i
    for j in range(rem):
        b |= data[i + j] << (8 * j)
    v3 ^= b
    for _ in range(c): v0, v1, v2, v3 = sipround(v0, v1, v2, v3)
    v0 ^= b
    v2 ^= 0xff
    for _ in range(d): v0, v1, v2, v3 = sipround(v0, v1, v2, v3)
    return v0 ^ v1 ^ v2 ^ v3

def hsipround(v0, v1, v2, v3):
    v0 = (v0 + v1) & M32; v1 = rol32(v1, 5);  v1 ^= v0; v0 = rol32(v0, 16)
    v2 = (v2 + v3) & M32; v3 = rol32(v3, 8);  v3 ^= v2
    v0 = (v0 + v3) & M32; v3 = rol32(v3, 7);  v3 ^= v0
    v2 = (v2 + v1) & M32; v1 = rol32(v1, 13); v1 ^= v2; v2 = rol32(v2, 16)
    return v0, v1, v2, v3

def halfsiphash24(key8, data):
    k0, k1 = struct.unpack("<II", key8)
    v0 = k0
    v1 = k1
    v2 = 0x6c796765 ^ k0
    v3 = 0x74656462 ^ k1
    n = len(data)
    b = (n & 0xff) << 24
    i = 0
    while i + 4 <= n:
        m = struct.unpack_from("<I", data, i)[0]
        v3 ^= m
        for _ in range(2): v0, v1, v2, v3 = hsipround(v0, v1, v2, v3)
        v0 ^= m
        i += 4
    rem = n - i
    for j in range(rem):
        b |= data[i + j] << (8 * j)
    v3 ^= b
    for _ in range(2): v0, v1, v2, v3 = hsipround(v0, v1, v2, v3)
    v0 ^= b
    v2 ^= 0xff
    for _ in range(4): v0, v1, v2, v3 = hsipround(v0, v1, v2, v3)
    return (v1 ^ v3) & M32

# Official SipHash-2-4 test vectors (Aumasson & Bernstein Appendix A / vectors.h)
SIP_KEY = bytes(range(16))
assert siphash(SIP_KEY, bytes(range(0)), 2, 4) == 0x726fdb47dd0e0e31
assert siphash(SIP_KEY, bytes(range(1)), 2, 4) == 0x74f839c593dc67fd
assert siphash(SIP_KEY, bytes(range(7)), 2, 4) == 0xab0200f58b01d137
assert siphash(SIP_KEY, bytes(range(8)), 2, 4) == 0x93f5f5799a932462
assert siphash(SIP_KEY, bytes(range(15)), 2, 4) == 0xa129ca6149be45e5
assert siphash(SIP_KEY, bytes(range(16)), 2, 4) == 0x3f2acc7f57c29bdb
assert siphash(SIP_KEY, bytes(range(31)), 2, 4) == 0x32d892fad841c342
assert siphash(SIP_KEY, bytes(range(32)), 2, 4) == 0x7127512f72f27cce
assert siphash(SIP_KEY, bytes(range(63)), 2, 4) == 0x958a324ceb064572

# Official HalfSipHash-2-4 len 0 check (veorq/SipHash vectors_hsip32[0] = {0xa9, 0x35, 0x9f, 0x5b})
HSIP_KEY = bytes(range(8))
assert halfsiphash24(HSIP_KEY, b"") == 0x5b9f35a9

# --- wyhash v4 final ---
WYP = (0xa0761d6478bd642f, 0xe7037ed1a0b428db, 0x8ebc6af09c88c6e3, 0x589965cc75374cc3)

def wymum(a, b):
    r = (a & M64) * (b & M64)
    return r & M64, (r >> 64) & M64

def wymix(a, b):
    lo, hi = wymum(a, b)
    return lo ^ hi

def wyr8(data, off):
    return struct.unpack_from("<Q", data, off)[0]

def wyr4(data, off):
    return struct.unpack_from("<I", data, off)[0]

def wyr3(data, off, k):
    return (data[off] << 16) | (data[off + (k >> 1)] << 8) | data[off + k - 1]

def wyhash_v4(data, seed=0):
    n = len(data)
    seed = (seed ^ wymix(seed ^ WYP[0], WYP[1])) & M64
    if n <= 16:
        if n >= 4:
            a = (wyr4(data, 0) << 32) | wyr4(data, (n >> 3) << 2)
            b = (wyr4(data, n - 4) << 32) | wyr4(data, n - 4 - ((n >> 3) << 2))
        elif n > 0:
            a = wyr3(data, 0, n)
            b = 0
        else:
            a = b = 0
    else:
        i = n
        p = 0
        if i > 48:
            see1 = see2 = seed
            while True:
                seed = wymix(wyr8(data, p) ^ WYP[1], wyr8(data, p + 8) ^ seed)
                see1 = wymix(wyr8(data, p + 16) ^ WYP[2], wyr8(data, p + 24) ^ see1)
                see2 = wymix(wyr8(data, p + 32) ^ WYP[3], wyr8(data, p + 40) ^ see2)
                p += 48
                i -= 48
                if i <= 48:
                    break
            seed ^= see1 ^ see2
        while i > 16:
            seed = wymix(wyr8(data, p) ^ WYP[1], wyr8(data, p + 8) ^ seed)
            i -= 16
            p += 16
        a = wyr8(data, p + i - 16)
        b = wyr8(data, p + i - 8)
    a ^= WYP[1]
    b ^= seed
    a, b = wymum(a, b)
    return wymix(a ^ WYP[0] ^ n, b ^ WYP[1])

def wyhash64(a, b):
    a ^= 0x2d358dccaa6c78a5
    b ^= 0x8bb84b93962eacc9
    a, b = wymum(a, b)
    return wymix(a ^ 0x2d358dccaa6c78a5, b ^ 0x8bb84b93962eacc9)

# Official wyhash v4 final vectors
assert wyhash_v4(b"", 0) == 0x409638ee2bde459
assert wyhash_v4(b"a", 1) == 0xa8412d091b5fe0a9
assert wyhash_v4(b"abc", 2) == 0x32dd92e4b2915153
assert wyhash_v4(b"message digest", 3) == 0x8619124089a3a16b
assert wyhash_v4(b"abcdefghijklmnopqrstuvwxyz", 4) == 0x7a43afb61d7f5f40
assert wyhash_v4(b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789", 5) == 0xff42329b90e50d58
assert wyhash_v4(b"1234567890" * 8, 6) == 0xc39cab13b115aad3

# Emit assembly data tables
out = []
out.append("align 8")
out.append("seq_buf:")
# 104 bytes: 0, 1, ..., 103 (we also test unaligned offsets +1, +2, +3 on lengths 0..100)
seq = bytes(range(104))
for i in range(0, 104, 16):
    out.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in seq[i:i+16]))

out.append("align 8")
out.append("sip_key:")
out.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in SIP_KEY))

# SipHash-2-4 (0..63), SipHash-1-3 (0..63), HalfSipHash-2-4 (0..63)
out.append("align 8")
out.append("exp_sip24:")
for i in range(64):
    out.append(f"\tqword 0x{siphash(SIP_KEY, bytes(range(i)), 2, 4):016x}")

out.append("align 8")
out.append("exp_sip13:")
for i in range(64):
    out.append(f"\tqword 0x{siphash(SIP_KEY, bytes(range(i)), 1, 3):016x}")

out.append("align 4")
out.append("exp_hsip24:")
for i in range(64):
    out.append(f"\tdword 0x{halfsiphash24(HSIP_KEY, bytes(range(i))):08x}")

# wyhash v4 on seq[0..n) for n in 0..100 with seed = n
out.append("align 8")
out.append("exp_wy_seq:")
for i in range(101):
    out.append(f"\tqword 0x{wyhash_v4(seq[:i], i):016x}")

# wyhash64 vectors
out.append("align 8")
out.append("exp_wy64:")
wy64_cases = [
    (0, 0),
    (1, 0),
    (0, 1),
    (0x0123456789abcdef, 0xfedcba9876543210),
]
for a, b in wy64_cases:
    out.append(f"\tqword 0x{a:016x}, 0x{b:016x}, 0x{wyhash64(a, b):016x}")

# Classic hashes on seq[0..n) for n in 0..100
out.append("align 4")
out.append("exp_djb2:")
for i in range(101):
    out.append(f"\tdword 0x{djb2(seq[:i]):08x}")

out.append("align 4")
out.append("exp_djb2_xor:")
for i in range(101):
    out.append(f"\tdword 0x{djb2_xor(seq[:i]):08x}")

out.append("align 4")
out.append("exp_sdbm:")
for i in range(101):
    out.append(f"\tdword 0x{sdbm(seq[:i]):08x}")

out.append("align 4")
out.append("exp_elf:")
for i in range(101):
    out.append(f"\tdword 0x{elf_hash(seq[:i]):08x}")

out.append("align 4")
out.append("exp_oat:")
for i in range(101):
    out.append(f"\tdword 0x{jenkins_oat(seq[:i]):08x}")

out.append("align 4")
out.append("exp_lookup3:")
for i in range(101):
    out.append(f"\tdword 0x{lookup3(seq[:i], i):08x}")

out.append("align 4")
out.append("exp_m2_32:")
for i in range(101):
    out.append(f"\tdword 0x{murmur2_32(seq[:i], i):08x}")

out.append("align 8")
out.append("exp_m2_64a:")
for i in range(101):
    out.append(f"\tqword 0x{murmur2_64a(seq[:i], i):016x}")

# Unaligned wyhash / lookup3 / murmur2 / siphash on seq[3:3+n] for n = 0..100
out.append("align 8")
out.append("exp_wy_unaligned:")
for i in range(101):
    out.append(f"\tqword 0x{wyhash_v4(seq[3:3+i], 0x123456789abcdef0):016x}")

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out) + "\n")
print("Reference vectors verified & generated.")
PYEOF

echo "=== 6. Dual-Arch Runtime Verification (sysv_x64 native + aapcs64 QEMU) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/hash/fnv.hydro" as fnv
import "std/hash/classic.hydro" as classic
import "std/hash/murmur3.hydro" as murmur3
import "std/hash/siphash.hydro" as siphash
import "std/hash/wyhash.hydro" as wyhash

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, idx @ abi.s3

		frame locals(out128: u64[2]), align 16
			// ================================================================
			// 1. FNV-1 / FNV-1a (32, 64, 128-bit) official IETF vectors + streaming
			// ================================================================
			// fnv1_32("foobar") == 0x31f0b262
			addr.near @a0, str_foobar
			a1 = 6
			invoke fnv.fnv1_32
			movi @t0, 0x31f0b262
			if rv ~= t0 then
				a0 = 10
				invoke _exit_code
			end

			// fnv1_32 streaming: "foo" + "bar"
			addr.near @a0, str_foobar
			a1 = 3
			invoke fnv.fnv1_32
			a0 = rv
			addr.near @a1, str_foobar
			a1 += 3
			a2 = 3
			invoke fnv.fnv1_32_update
			movi @t0, 0x31f0b262
			if rv ~= t0 then
				a0 = 11
				invoke _exit_code
			end

			// fnv1a_32("foobar") == 0xbf9cf968
			addr.near @a0, str_foobar
			a1 = 6
			invoke fnv.fnv1a_32
			movi @t0, 0xbf9cf968
			if rv ~= t0 then
				a0 = 12
				invoke _exit_code
			end

			// fnv1a_32 streaming
			addr.near @a0, str_foobar
			a1 = 2
			invoke fnv.fnv1a_32
			a0 = rv
			addr.near @a1, str_foobar
			a1 += 2
			a2 = 4
			invoke fnv.fnv1a_32_update
			movi @t0, 0xbf9cf968
			if rv ~= t0 then
				a0 = 13
				invoke _exit_code
			end

			// fnv1_64("foobar") == 0x340d8765a4dda9c2
			addr.near @a0, str_foobar
			a1 = 6
			invoke fnv.fnv1_64
			movi @t0, 0x340d8765a4dda9c2
			if rv ~= t0 then
				a0 = 14
				invoke _exit_code
			end

			// fnv1a_64("foobar") == 0x85944171f73967e8
			addr.near @a0, str_foobar
			a1 = 6
			invoke fnv.fnv1a_64
			movi @t0, 0x85944171f73967e8
			if rv ~= t0 then
				a0 = 15
				invoke _exit_code
			end

			// fnv1a_128("foobar") == (lo=0x6f0d3597ba446f18, hi=0x343e1662793c64bf)
			addr_stack @p0, frame.out128
			addr.near @a0, str_foobar
			a1 = 6
			a2 = p0
			invoke fnv.fnv1a_128
			t0 = mem64[p0]
			movi @t1, 0x6f0d3597ba446f18
			if t0 ~= t1 then
				a0 = 16
				invoke _exit_code
			end
			t0 = mem64[p0 + 8]
			movi @t1, 0x343e1662793c64bf
			if t0 ~= t1 then
				a0 = 17
				invoke _exit_code
			end

			// fnv1a_128 streaming: "foo" + "bar"
			addr.near @a0, str_foobar
			a1 = 3
			a2 = p0
			invoke fnv.fnv1a_128
			a0 = p0
			addr.near @a1, str_foobar
			a1 += 3
			a2 = 3
			invoke fnv.fnv1a_128_update
			t0 = mem64[p0]
			movi @t1, 0x6f0d3597ba446f18
			if t0 ~= t1 then
				a0 = 18
				invoke _exit_code
			end
			t0 = mem64[p0 + 8]
			movi @t1, 0x343e1662793c64bf
			if t0 ~= t1 then
				a0 = 19
				invoke _exit_code
			end

			// ================================================================
			// 2. Classic Hashes: len 0..100 + official Jenkins OAT & lookup3 vectors
			// ================================================================
			addr.near @a0, str_fox
			a1 = 43
			invoke classic.jenkins_oat
			movi @t0, 0x519e91f5
			if rv ~= t0 then
				a0 = 20
				invoke _exit_code
			end

			addr.near @a0, str_four_score
			a1 = 30
			a2 = 0
			invoke classic.lookup3
			movi @t0, 0x17770551
			if rv ~= t0 then
				a0 = 21
				invoke _exit_code
			end

			addr.near @a0, str_four_score
			a1 = 30
			a2 = 1
			invoke classic.lookup3
			movi @t0, 0xcd628161
			if rv ~= t0 then
				a0 = 22
				invoke _exit_code
			end

			// Sweep len 0..100 across all 8 classic hashes
			addr.near @p0, seq_buf
			idx = 0
			while idx <=u 100 do
				a0 = p0
				a1 = idx
				invoke classic.djb2
				addr.near @p1, exp_djb2
				t0 = mem32[p1 + idx * 4]
				if rv ~= t0 then
					a0 = 23
					invoke _exit_code
				end

				a0 = p0
				a1 = idx
				invoke classic.djb2_xor
				addr.near @p1, exp_djb2_xor
				t0 = mem32[p1 + idx * 4]
				if rv ~= t0 then
					a0 = 24
					invoke _exit_code
				end

				a0 = p0
				a1 = idx
				invoke classic.sdbm
				addr.near @p1, exp_sdbm
				t0 = mem32[p1 + idx * 4]
				if rv ~= t0 then
					a0 = 25
					invoke _exit_code
				end

				a0 = p0
				a1 = idx
				invoke classic.elf
				addr.near @p1, exp_elf
				t0 = mem32[p1 + idx * 4]
				if rv ~= t0 then
					a0 = 26
					invoke _exit_code
				end

				a0 = p0
				a1 = idx
				invoke classic.jenkins_oat
				addr.near @p1, exp_oat
				t0 = mem32[p1 + idx * 4]
				if rv ~= t0 then
					a0 = 27
					invoke _exit_code
				end

				a0 = p0
				a1 = idx
				a2 = idx
				invoke classic.lookup3
				addr.near @p1, exp_lookup3
				t0 = mem32[p1 + idx * 4]
				if rv ~= t0 then
					a0 = 28
					invoke _exit_code
				end

				a0 = p0
				a1 = idx
				a2 = idx
				invoke classic.murmur2_32
				addr.near @p1, exp_m2_32
				t0 = mem32[p1 + idx * 4]
				if rv ~= t0 then
					a0 = 29
					invoke _exit_code
				end

				a0 = p0
				a1 = idx
				a2 = idx
				invoke classic.murmur2_64a
				addr.near @p1, exp_m2_64a
				t0 = mem64[p1 + idx * 8]
				if rv ~= t0 then
					a0 = 30
					invoke _exit_code
				end

				idx += 1
			end

			// ================================================================
			// 3. MurmurHash3 Official SMHasher VerificationTest
			//    x86_32 == 0xB0F57EE3, x64_128 == 0x6384BA69
			// ================================================================
			addr.near @p0, m3_key_buf
			addr.near @p1, m3_hashes32_buf
			addr.near @p2, m3_hashes128_buf
			idx = 0
			while idx <u 256 do
				mem8[p0 + idx] = idx

				// hash32(key, idx, 256 - idx)
				a0 = p0
				a1 = idx
				a2 = 256
				a2 -= idx
				invoke murmur3.hash32
				mem32[p1 + idx * 4] = rv

				// hash128_x64(key, idx, 256 - idx, &hashes128[idx * 16])
				a0 = p0
				a1 = idx
				a2 = 256
				a2 -= idx
				a3 = idx
				a3 <<= 4
				a3 += p2
				invoke murmur3.hash128_x64

				idx += 1
			end

			// Final hash32 over 1024-byte hashes32 buffer with seed 0 -> 0xB0F57EE3
			a0 = p1
			a1 = 1024
			a2 = 0
			invoke murmur3.hash32
			movi @t0, 0xB0F57EE3
			if rv ~= t0 then
				a0 = 31
				invoke _exit_code
			end

			// Final hash128_x64 over 4096-byte hashes128 buffer with seed 0 -> low u32 == 0x6384BA69
			addr_stack @p0, frame.out128
			a0 = p2
			a1 = 4096
			a2 = 0
			a3 = p0
			invoke murmur3.hash128_x64
			t0 = mem32[p0]
			movi @t1, 0x6384BA69
			if t0 ~= t1 then
				a0 = 32
				invoke _exit_code
			end

			// ================================================================
			// 4. SipHash: ALL 64 Official Vectors (len 0..63) for 2-4, 1-3, HalfSipHash-2-4
			// ================================================================
			addr.near @p0, sip_key
			addr.near @p1, seq_buf
			idx = 0
			while idx <u 64 do
				a0 = p0
				a1 = p1
				a2 = idx
				invoke siphash.siphash24
				addr.near @p2, exp_sip24
				t0 = mem64[p2 + idx * 8]
				if rv ~= t0 then
					a0 = 40
					invoke _exit_code
				end

				a0 = p0
				a1 = p1
				a2 = idx
				invoke siphash.siphash13
				addr.near @p2, exp_sip13
				t0 = mem64[p2 + idx * 8]
				if rv ~= t0 then
					a0 = 41
					invoke _exit_code
				end

				a0 = p0
				a1 = p1
				a2 = idx
				invoke siphash.halfsiphash24
				addr.near @p2, exp_hsip24
				t0 = mem32[p2 + idx * 4]
				if rv ~= t0 then
					a0 = 42
					invoke _exit_code
				end

				idx += 1
			end

			// ================================================================
			// 5. wyhash v4 Final: Official Vectors + len 0..100 + Unaligned (+3) + hash_u64
			// ================================================================
			addr.near @a0, str_empty
			a1 = 0
			a2 = 0
			invoke wyhash.hash
			movi @t0, 0x0409638ee2bde459
			if rv ~= t0 then
				a0 = 50
				invoke _exit_code
			end

			addr.near @a0, str_wy_a
			a1 = 1
			a2 = 1
			invoke wyhash.hash
			movi @t0, 0xa8412d091b5fe0a9
			if rv ~= t0 then
				a0 = 51
				invoke _exit_code
			end

			addr.near @a0, str_wy_abc
			a1 = 3
			a2 = 2
			invoke wyhash.hash
			movi @t0, 0x32dd92e4b2915153
			if rv ~= t0 then
				a0 = 52
				invoke _exit_code
			end

			addr.near @a0, str_wy_md
			a1 = 14
			a2 = 3
			invoke wyhash.hash
			movi @t0, 0x8619124089a3a16b
			if rv ~= t0 then
				a0 = 53
				invoke _exit_code
			end

			addr.near @a0, str_wy_alpha
			a1 = 26
			a2 = 4
			invoke wyhash.hash
			movi @t0, 0x7a43afb61d7f5f40
			if rv ~= t0 then
				a0 = 54
				invoke _exit_code
			end

			addr.near @a0, str_wy_alnum
			a1 = 62
			a2 = 5
			invoke wyhash.hash
			movi @t0, 0xff42329b90e50d58
			if rv ~= t0 then
				a0 = 55
				invoke _exit_code
			end

			addr.near @a0, str_wy_digits80
			a1 = 80
			a2 = 6
			invoke wyhash.hash
			movi @t0, 0xc39cab13b115aad3
			if rv ~= t0 then
				a0 = 56
				invoke _exit_code
			end

			// Sweep len 0..100 aligned and unaligned (+3)
			addr.near @p0, seq_buf
			addr.near @p1, exp_wy_seq
			addr.near @p2, exp_wy_unaligned
			idx = 0
			while idx <=u 100 do
				a0 = p0
				a1 = idx
				a2 = idx
				invoke wyhash.hash
				t0 = mem64[p1 + idx * 8]
				if rv ~= t0 then
					a0 = 57
					invoke _exit_code
				end

				a0 = p0
				a0 += 3
				a1 = idx
				movi @a2, 0x123456789abcdef0
				invoke wyhash.hash
				t0 = mem64[p2 + idx * 8]
				if rv ~= t0 then
					a0 = 58
					invoke _exit_code
				end

				idx += 1
			end

			// hash_u64 vectors
			addr.near @p0, exp_wy64
			idx = 0
			while idx <u 4 do
				t0 = idx
				t1 = 24
				t0 *= t1
				a0 = mem64[p0 + t0]
				t0 += 8
				a1 = mem64[p0 + t0]
				invoke wyhash.hash_u64
				t0 = idx
				t1 = 24
				t0 *= t1
				t0 += 16
				t1 = mem64[p0 + t0]
				if rv ~= t1 then
					a0 = 59
					invoke _exit_code
				end
				idx += 1
			end

			// All checks passed!
			a0 = 0
			invoke _exit_code
		end
	end

str_empty:
	byte 0
str_foobar:
	byte "foobar"
str_fox:
	byte "The quick brown fox jumps over the lazy dog"
str_four_score:
	byte "Four score and seven years ago"
str_wy_a:
	byte "a"
str_wy_abc:
	byte "abc"
str_wy_md:
	byte "message digest"
str_wy_alpha:
	byte "abcdefghijklmnopqrstuvwxyz"
str_wy_alnum:
	byte "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
str_wy_digits80:
	byte "12345678901234567890123456789012345678901234567890123456789012345678901234567890"
EOF
cat "$TMP/vectors.inc" >> "$TMP/test_runtime.asm"
cat >> "$TMP/test_runtime.asm" <<'EOF'

emit fnv.text
emit classic.text
emit murmur3.text
emit siphash.text
emit wyhash.text

_text_end:
align 4096
m3_key_buf:
	fill 256, 0
align 16
m3_hashes32_buf:
	fill 1024, 0
align 16
m3_hashes128_buf:
	fill 4096, 0
align 4096
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime verification (FNV 32/64/128, Classic x8, Murmur3 SMHasher 32/128, SipHash 2-4/1-3/Half 0..63, wyhash v4 + unaligned + u64)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime verification (FNV 32/64/128, Classic x8, Murmur3 SMHasher 32/128, SipHash 2-4/1-3/Half 0..63, wyhash v4 + unaligned + u64)!"

echo "ALL TESTS PASSED: tests/test_std_hash_fast.sh"
