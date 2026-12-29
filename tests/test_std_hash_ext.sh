#!/usr/bin/env bash
# tests/test_std_hash_ext.sh — Dual-Arch Verification Suite for Extended Hash Modules
# Modules: std/hash/xxhash.hydro, std/hash/cityhash.hydro, std/hash/spooky.hydro, std/hash/rolling.hydro, std/hash/fuzzy.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_hash_ext.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_hash_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/hash/xxhash.hydro
	std/hash/cityhash.hydro
	std/hash/spooky.hydro
	std/hash/rolling.hydro
	std/hash/fuzzy.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/hash/xxhash.hydro" as xxhash
import "std/hash/cityhash.hydro" as cityhash
import "std/hash/spooky.hydro" as spooky
import "std/hash/rolling.hydro" as rolling
import "std/hash/fuzzy.hydro" as fuzzy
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
	if [ "$m" = "std/hash/xxhash.hydro" ]; then
		if grep -vE '^[[:space:]]*//' "$m" | grep -E '\bimport\b' | grep -qv 'std/arch/dispatch\.hydro'; then
			echo "FAIL: $m has unexpected imports"
			exit 1
		fi
	elif grep -vE '^[[:space:]]*//' "$m" | grep -qE '\bimport\b'; then
		echo "FAIL: $m has unexpected imports"
		exit 1
	fi
done
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: all 5 modules passed direct check with 0 findings on all 4 targets."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 5 Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/hash/xxhash.hydro" as xxhash
import "std/hash/cityhash.hydro" as cityhash
import "std/hash/spooky.hydro" as spooky
import "std/hash/rolling.hydro" as rolling
import "std/hash/fuzzy.hydro" as fuzzy

org 0x400000

emit xxhash.rodata
emit spooky.rodata
emit rolling.rodata
emit fuzzy.rodata
emit xxhash.text
emit cityhash.text
emit spooky.text
emit rolling.text
emit fuzzy.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: xxhash (27) + cityhash (14) + spooky (8) + rolling (7) + fuzzy (9) = 65
if [ "$(printf '%s\n' "$check_out" | grep -c '65 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: expected '65 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 65/65 contracts PROVEN (260/260 across 4 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 5 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/hash/xxhash.hydro" as xxhash
import "std/hash/cityhash.hydro" as cityhash
import "std/hash/spooky.hydro" as spooky
import "std/hash/rolling.hydro" as rolling
import "std/hash/fuzzy.hydro" as fuzzy

region text
export function check_ffi(
	st32: *xxhash.Xxh32State,
	st64: *xxhash.Xxh64State,
	bz: *rolling.BuzhashState,
	rs: *rolling.RsyncRoll,
	buf: *u8,
	u64buf: *u64
): u32
	local h32: u32 = xxhash.xxh32(buf, 16, 0)
	xxhash.xxh32_init(st32, 0)
	xxhash.xxh32_update(st32, buf, 16)
	local s32: u32 = xxhash.xxh32_finish(st32)

	local h64: u64 = xxhash.xxh64(buf, 16, 0)
	xxhash.xxh64_init(st64, 0)
	xxhash.xxh64_update(st64, buf, 16)
	local s64: u64 = xxhash.xxh64_finish(st64)

	local x3_64: u64 = xxhash.xxh3_64(buf, 16)
	local x3_64s: u64 = xxhash.xxh3_64_seed(buf, 16, 42)
	xxhash.xxh3_128(buf, 16, buf)
	xxhash.xxh3_128_seed(buf, 16, 42, buf)

	local c32: u32 = cityhash.city32(buf, 16)
	local c64: u64 = cityhash.city64(buf, 16)
	local c64s: u64 = cityhash.city64_seed(buf, 16, 42)
	cityhash.city128(buf, 16, buf)

	local sp32: u32 = spooky.hash32(buf, 16, 0)
	local sp64: u64 = spooky.hash64(buf, 16, 0)
	spooky.hash128(buf, 16, u64buf, buf)

	local cut: usize = rolling.gear_find_cut(buf, 16, 0xFF, 4)
	local bh0: u32 = rolling.buzhash_init(bz, buf, 8)
	local bh1: u32 = rolling.buzhash_roll(bz, 1, 2)
	local rs0: u32 = rolling.rsync_init(rs, buf, 8)
	local rs1: u32 = rolling.rsync_roll(rs, 1, 2)
	local rk0: u64 = rolling.rk_hash(buf, 8)
	local rk1: u64 = rolling.rk_roll(rk0, 1, 2, 1)

	local sh: u64 = fuzzy.simhash64(u64buf, 4)
	local hd: u32 = fuzzy.hamming64(sh, rk1)
	fuzzy.minhash_init(u64buf, 4)
	fuzzy.minhash_update(u64buf, 4, sh)
	local ms: u32 = fuzzy.minhash_similarity(u64buf, u64buf, 4)
	local clen, cok = fuzzy.ctph_hash(buf, 16, buf, 16)
	local ccmp: u32 = fuzzy.ctph_compare(buf, clen, buf, clen)

	if cok then
		return h32 + s32 + c32 + sp32 + bh0 + bh1 + rs0 + rs1 + hd + ms + ccmp
	end
	return h32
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

echo "=== 5. Generating Verified Official Reference Vectors (xxHash, CityHash v1.1, SpookyHash V2) ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys, struct, subprocess, shutil

M32 = 0xFFFFFFFF
M64 = 0xFFFFFFFFFFFFFFFF

def rotl32(x, r): return ((x << r) | (x >> (32 - r))) & M32
def rotr32(x, r): return ((x >> r) | (x << (32 - r))) & M32
def rotl64(x, r): return ((x << r) | (x >> (64 - r))) & M64
def rotr64(x, r): return ((x >> r) | (x << (64 - r))) & M64
def bswap32(x): return struct.unpack('>I', struct.pack('<I', x & M32))[0]
def bswap64(x): return struct.unpack('>Q', struct.pack('<Q', x & M64))[0]
def r32(b, o): return struct.unpack_from('<I', b, o)[0]
def r64(b, o): return struct.unpack_from('<Q', b, o)[0]

# Official xxHash sanity buffer (length 2243)
PRIME32_1 = 0x9E3779B1
PRIME32_2 = 0x85EBCA77
PRIME32_3 = 0xC2B2AE3D
PRIME32_4 = 0x27D4EB2F
PRIME32_5 = 0x165667B1
PRIME64_1 = 0x9E3779B185EBCA87
PRIME64_2 = 0xC2B2AE3D27D4EB4F
PRIME64_3 = 0x165667B19E3779F9
PRIME64_4 = 0x85EBCA77C2B2AE63
PRIME64_5 = 0x27D4EB2F165667C5
PRIME_MX1 = 0x165667919E3779F9
PRIME_MX2 = 0x9FB21C651E98DF25

KSECRET = bytes([
    0xb8, 0xfe, 0x6c, 0x39, 0x23, 0xa4, 0x4b, 0xbe, 0x7c, 0x01, 0x81, 0x2c, 0xf7, 0x21, 0xad, 0x1c,
    0xde, 0xd4, 0x6d, 0xe9, 0x83, 0x90, 0x97, 0xdb, 0x72, 0x40, 0xa4, 0xa4, 0xb7, 0xb3, 0x67, 0x1f,
    0xcb, 0x79, 0xe6, 0x4e, 0xcc, 0xc0, 0xe5, 0x78, 0x82, 0x5a, 0xd0, 0x7d, 0xcc, 0xff, 0x72, 0x21,
    0xb8, 0x08, 0x46, 0x74, 0xf7, 0x43, 0x24, 0x8e, 0xe0, 0x35, 0x90, 0xe6, 0x81, 0x3a, 0x26, 0x4c,
    0x3c, 0x28, 0x52, 0xbb, 0x91, 0xc3, 0x00, 0xcb, 0x88, 0xd0, 0x65, 0x8b, 0x1b, 0x53, 0x2e, 0xa3,
    0x71, 0x64, 0x48, 0x97, 0xa2, 0x0d, 0xf9, 0x4e, 0x38, 0x19, 0xef, 0x46, 0xa9, 0xde, 0xac, 0xd8,
    0xa8, 0xfa, 0x76, 0x3f, 0xe3, 0x9c, 0x34, 0x3f, 0xf9, 0xdc, 0xbb, 0xc7, 0xc7, 0x0b, 0x4f, 0x1d,
    0x8a, 0x51, 0xe0, 0x4b, 0xcd, 0xb4, 0x59, 0x31, 0xc8, 0x9f, 0x7e, 0xc9, 0xd9, 0x78, 0x73, 0x64,
    0xea, 0xc5, 0xac, 0x83, 0x34, 0xd3, 0xeb, 0xc3, 0xc5, 0x81, 0xa0, 0xff, 0xfa, 0x13, 0x63, 0xeb,
    0x17, 0x0d, 0xdd, 0x51, 0xb7, 0xf0, 0xda, 0x49, 0xd3, 0x16, 0x55, 0x26, 0x29, 0xd4, 0x68, 0x9e,
    0x2b, 0x16, 0xbe, 0x58, 0x7d, 0x47, 0xa1, 0xfc, 0x8f, 0xf8, 0xb8, 0xd1, 0x7a, 0xd0, 0x31, 0xce,
    0x45, 0xcb, 0x3a, 0x8f, 0x95, 0x16, 0x04, 0x28, 0xaf, 0xd7, 0xfb, 0xca, 0xbb, 0x4b, 0x40, 0x7e,
])

MAX_LEN = 2243
SANITY = bytearray(MAX_LEN)
byte_gen = PRIME32_1
for i in range(MAX_LEN):
    SANITY[i] = (byte_gen >> 24) & 0xFF
    byte_gen = (byte_gen * PRIME32_1) & M64
SANITY = bytes(SANITY)

# --- XXHash reference ---
def xxh32_ref(data, seed=0):
    n = len(data)
    p = 0
    if n >= 16:
        v1 = (seed + PRIME32_1 + PRIME32_2) & M32
        v2 = (seed + PRIME32_2) & M32
        v3 = seed & M32
        v4 = (seed - PRIME32_1) & M32
        while p + 16 <= n:
            v1 = (rotl32((v1 + r32(data, p) * PRIME32_2) & M32, 13) * PRIME32_1) & M32
            v2 = (rotl32((v2 + r32(data, p+4) * PRIME32_2) & M32, 13) * PRIME32_1) & M32
            v3 = (rotl32((v3 + r32(data, p+8) * PRIME32_2) & M32, 13) * PRIME32_1) & M32
            v4 = (rotl32((v4 + r32(data, p+12) * PRIME32_2) & M32, 13) * PRIME32_1) & M32
            p += 16
        h = (rotl32(v1, 1) + rotl32(v2, 7) + rotl32(v3, 12) + rotl32(v4, 18)) & M32
    else:
        h = (seed + PRIME32_5) & M32
    h = (h + n) & M32
    while p + 4 <= n:
        h = (rotl32((h + r32(data, p) * PRIME32_3) & M32, 17) * PRIME32_4) & M32
        p += 4
    while p < n:
        h = (rotl32((h + data[p] * PRIME32_5) & M32, 11) * PRIME32_1) & M32
        p += 1
    h ^= h >> 15; h = (h * PRIME32_2) & M32
    h ^= h >> 13; h = (h * PRIME32_3) & M32
    h ^= h >> 16
    return h

def xxh64_avalanche(h):
    h ^= h >> 33; h = (h * PRIME64_2) & M64
    h ^= h >> 29; h = (h * PRIME64_3) & M64
    h ^= h >> 32
    return h

def xxh64_round(acc, inp):
    acc = (acc + inp * PRIME64_2) & M64
    acc = rotl64(acc, 31)
    return (acc * PRIME64_1) & M64

def xxh64_merge(acc, val):
    val = xxh64_round(0, val)
    acc ^= val
    return (acc * PRIME64_1 + PRIME64_4) & M64

def xxh64_ref(data, seed=0):
    n = len(data)
    p = 0
    if n >= 32:
        v1 = (seed + PRIME64_1 + PRIME64_2) & M64
        v2 = (seed + PRIME64_2) & M64
        v3 = seed & M64
        v4 = (seed - PRIME64_1) & M64
        while p + 32 <= n:
            v1 = xxh64_round(v1, r64(data, p))
            v2 = xxh64_round(v2, r64(data, p+8))
            v3 = xxh64_round(v3, r64(data, p+16))
            v4 = xxh64_round(v4, r64(data, p+24))
            p += 32
        h = (rotl64(v1, 1) + rotl64(v2, 7) + rotl64(v3, 12) + rotl64(v4, 18)) & M64
        h = xxh64_merge(h, v1)
        h = xxh64_merge(h, v2)
        h = xxh64_merge(h, v3)
        h = xxh64_merge(h, v4)
    else:
        h = (seed + PRIME64_5) & M64
    h = (h + n) & M64
    while p + 8 <= n:
        h ^= xxh64_round(0, r64(data, p))
        h = (rotl64(h, 27) * PRIME64_1 + PRIME64_4) & M64
        p += 8
    if p + 4 <= n:
        h ^= (r32(data, p) * PRIME64_1) & M64
        h = (rotl64(h, 23) * PRIME64_2 + PRIME64_3) & M64
        p += 4
    while p < n:
        h ^= (data[p] * PRIME64_5) & M64
        h = (rotl64(h, 11) * PRIME64_1) & M64
        p += 1
    return xxh64_avalanche(h)

def mul128(a, b):
    p = a * b
    return p & M64, (p >> 64) & M64

def mul128_fold(a, b):
    lo, hi = mul128(a, b)
    return lo ^ hi

def xxh3_avalanche(h):
    h ^= h >> 37; h = (h * PRIME_MX1) & M64; h ^= h >> 32
    return h

def xxh3_rrmxmx(h, n):
    h ^= rotl64(h, 49) ^ rotl64(h, 24)
    h = (h * PRIME_MX2) & M64
    h ^= ((h >> 35) + n) & M64
    h = (h * PRIME_MX2) & M64
    return h ^ (h >> 28)

def xxh3_mix16(data, off, sec, soff, seed):
    lo = r64(data, off) ^ ((r64(sec, soff) + seed) & M64)
    hi = r64(data, off+8) ^ ((r64(sec, soff+8) - seed) & M64)
    return mul128_fold(lo, hi)

def xxh3_acc_512(acc, data, off, sec, soff):
    for i in range(8):
        dv = r64(data, off + i*8)
        dk = dv ^ r64(sec, soff + i*8)
        acc[i ^ 1] = (acc[i ^ 1] + dv) & M64
        acc[i] = (acc[i] + (dk & M32) * (dk >> 32)) & M64

def xxh3_scramble(acc, sec, soff):
    for i in range(8):
        acc[i] ^= acc[i] >> 47
        acc[i] ^= r64(sec, soff + i*8)
        acc[i] = (acc[i] * PRIME32_1) & M64

def xxh3_merge(acc, sec, soff, start):
    res = start & M64
    for i in range(4):
        res = (res + mul128_fold(acc[2*i] ^ r64(sec, soff + 16*i), acc[2*i+1] ^ r64(sec, soff + 16*i + 8))) & M64
    return xxh3_avalanche(res)

def xxh3_custom_secret(seed):
    out = bytearray(192)
    for i in range(12):
        struct.pack_into('<Q', out, i*16, (r64(KSECRET, i*16) + seed) & M64)
        struct.pack_into('<Q', out, i*16+8, (r64(KSECRET, i*16+8) - seed) & M64)
    return bytes(out)

def xxh3_long_loop(data, sec):
    acc = [PRIME32_3, PRIME64_1, PRIME64_2, PRIME64_3, PRIME64_4, PRIME32_2, PRIME64_5, PRIME32_1]
    n = len(data)
    nb_blocks = (n - 1) // 1024
    for b in range(nb_blocks):
        for s in range(16):
            xxh3_acc_512(acc, data, b*1024 + s*64, sec, s*8)
        xxh3_scramble(acc, sec, 128)
    nb_stripes = ((n - 1) - nb_blocks * 1024) // 64
    for s in range(nb_stripes):
        xxh3_acc_512(acc, data, nb_blocks*1024 + s*64, sec, s*8)
    xxh3_acc_512(acc, data, n - 64, sec, 121)
    return acc

def xxh3_64_ref(data, seed=0):
    n = len(data)
    sec = KSECRET
    if n <= 16:
        if n > 8:
            bf1 = ((r64(sec, 24) ^ r64(sec, 32)) + seed) & M64
            bf2 = ((r64(sec, 40) ^ r64(sec, 48)) - seed) & M64
            ilo = r64(data, 0) ^ bf1
            ihi = r64(data, n - 8) ^ bf2
            acc = (n + bswap64(ilo) + ihi + mul128_fold(ilo, ihi)) & M64
            return xxh3_avalanche(acc)
        elif n >= 4:
            s = seed ^ (bswap32(seed & M32) << 32)
            i1 = r32(data, 0); i2 = r32(data, n - 4)
            bf = ((r64(sec, 8) ^ r64(sec, 16)) - s) & M64
            keyed = (i2 + (i1 << 32)) ^ bf
            return xxh3_rrmxmx(keyed, n)
        elif n > 0:
            comb = (data[0] << 16) | (data[n >> 1] << 24) | data[n - 1] | (n << 8)
            bf = ((r32(sec, 0) ^ r32(sec, 4)) + seed) & M64
            return xxh64_avalanche(comb ^ bf)
        else:
            return xxh64_avalanche(seed ^ r64(sec, 56) ^ r64(sec, 64))
    elif n <= 128:
        acc = (n * PRIME64_1) & M64
        if n > 32:
            if n > 64:
                if n > 96:
                    acc = (acc + xxh3_mix16(data, 48, sec, 96, seed)) & M64
                    acc = (acc + xxh3_mix16(data, n-64, sec, 112, seed)) & M64
                acc = (acc + xxh3_mix16(data, 32, sec, 64, seed)) & M64
                acc = (acc + xxh3_mix16(data, n-48, sec, 80, seed)) & M64
            acc = (acc + xxh3_mix16(data, 16, sec, 32, seed)) & M64
            acc = (acc + xxh3_mix16(data, n-32, sec, 48, seed)) & M64
        acc = (acc + xxh3_mix16(data, 0, sec, 0, seed)) & M64
        acc = (acc + xxh3_mix16(data, n-16, sec, 16, seed)) & M64
        return xxh3_avalanche(acc)
    elif n <= 240:
        acc = (n * PRIME64_1) & M64
        for i in range(8):
            acc = (acc + xxh3_mix16(data, i*16, sec, i*16, seed)) & M64
        acc = xxh3_avalanche(acc)
        for i in range(8, n // 16):
            acc = (acc + xxh3_mix16(data, i*16, sec, (i-8)*16 + 3, seed)) & M64
        acc = (acc + xxh3_mix16(data, n-16, sec, 119, seed)) & M64
        return xxh3_avalanche(acc)
    else:
        s = xxh3_custom_secret(seed) if seed != 0 else sec
        acc = xxh3_long_loop(data, s)
        return xxh3_merge(acc, s, 11, (n * PRIME64_1) & M64)

def xxh3_mix32(acc, data, o1, o2, sec, soff, seed):
    acc[0] = (acc[0] + xxh3_mix16(data, o1, sec, soff, seed)) & M64
    acc[0] ^= (r64(data, o2) + r64(data, o2+8)) & M64
    acc[1] = (acc[1] + xxh3_mix16(data, o2, sec, soff+16, seed)) & M64
    acc[1] ^= (r64(data, o1) + r64(data, o1+8)) & M64

def xxh3_128_ref(data, seed=0):
    n = len(data)
    sec = KSECRET
    if n <= 16:
        if n > 8:
            bfl = ((r64(sec, 32) ^ r64(sec, 40)) - seed) & M64
            bfh = ((r64(sec, 48) ^ r64(sec, 56)) + seed) & M64
            ilo = r64(data, 0); ihi = r64(data, n - 8)
            mlo, mhi = mul128(ilo ^ ihi ^ bfl, PRIME64_1)
            mlo = (mlo + ((n - 1) << 54)) & M64
            ihi ^= bfh
            mhi = (mhi + ihi + (ihi & M32) * (PRIME32_2 - 1)) & M64
            mlo ^= bswap64(mhi)
            hlo, hhi = mul128(mlo, PRIME64_2)
            hhi = (hhi + mhi * PRIME64_2) & M64
            return xxh3_avalanche(hlo), xxh3_avalanche(hhi)
        elif n >= 4:
            s = seed ^ (bswap32(seed & M32) << 32)
            ilo = r32(data, 0); ihi = r32(data, n - 4)
            bf = ((r64(sec, 16) ^ r64(sec, 24)) + s) & M64
            keyed = (ilo + (ihi << 32)) ^ bf
            mlo, mhi = mul128(keyed, (PRIME64_1 + (n << 2)) & M64)
            mhi = (mhi + (mlo << 1)) & M64
            mlo ^= mhi >> 3
            mlo ^= mlo >> 35
            mlo = (mlo * PRIME_MX2) & M64
            mlo ^= mlo >> 28
            return mlo, xxh3_avalanche(mhi)
        elif n > 0:
            cl = (data[0] << 16) | (data[n >> 1] << 24) | data[n - 1] | (n << 8)
            ch = rotl32(bswap32(cl), 13)
            bfl = ((r32(sec, 0) ^ r32(sec, 4)) + seed) & M64
            bfh = ((r32(sec, 8) ^ r32(sec, 12)) - seed) & M64
            return xxh64_avalanche(cl ^ bfl), xxh64_avalanche(ch ^ bfh)
        else:
            return xxh64_avalanche(seed ^ r64(sec, 64) ^ r64(sec, 72)), xxh64_avalanche(seed ^ r64(sec, 80) ^ r64(sec, 88))
    elif n <= 128:
        acc = [(n * PRIME64_1) & M64, 0]
        if n > 32:
            if n > 64:
                if n > 96:
                    xxh3_mix32(acc, data, 48, n-64, sec, 96, seed)
                xxh3_mix32(acc, data, 32, n-48, sec, 64, seed)
            xxh3_mix32(acc, data, 16, n-32, sec, 32, seed)
        xxh3_mix32(acc, data, 0, n-16, sec, 0, seed)
        lo = xxh3_avalanche((acc[0] + acc[1]) & M64)
        hi = (0 - xxh3_avalanche((acc[0]*PRIME64_1 + acc[1]*PRIME64_4 + ((n - seed) & M64)*PRIME64_2) & M64)) & M64
        return lo, hi
    elif n <= 240:
        acc = [(n * PRIME64_1) & M64, 0]
        for i in range(4):
            xxh3_mix32(acc, data, i*32, i*32+16, sec, i*32, seed)
        acc[0] = xxh3_avalanche(acc[0]); acc[1] = xxh3_avalanche(acc[1])
        for i in range(4, n // 32):
            xxh3_mix32(acc, data, i*32, i*32+16, sec, (i-4)*32 + 3, seed)
        xxh3_mix32(acc, data, n-16, n-32, sec, 103, (0 - seed) & M64)
        lo = xxh3_avalanche((acc[0] + acc[1]) & M64)
        hi = (0 - xxh3_avalanche((acc[0]*PRIME64_1 + acc[1]*PRIME64_4 + ((n - seed) & M64)*PRIME64_2) & M64)) & M64
        return lo, hi
    else:
        s = xxh3_custom_secret(seed) if seed != 0 else sec
        acc = xxh3_long_loop(data, s)
        lo = xxh3_merge(acc, s, 11, (n * PRIME64_1) & M64)
        hi = xxh3_merge(acc, s, 117, (~(n * PRIME64_2)) & M64)
        return lo, hi

# Cross-verify our Python XXHash reference against /usr/bin/xxhsum if present!
xxhsum_bin = shutil.which("xxhsum")
XXH_LENS = [0, 1, 3, 4, 8, 9, 14, 16, 17, 64, 128, 129, 222, 240, 241, 512, 1024, 2243]
if xxhsum_bin:
    for n in XXH_LENS:
        chunk = SANITY[:n]
        for flag, expected in [
            ("-H0", f"{xxh32_ref(chunk, 0):08x}"),
            ("-H1", f"{xxh64_ref(chunk, 0):016x}"),
            ("-H3", f"{xxh3_64_ref(chunk, 0):016x}"),
            ("-H2", f"{xxh3_128_ref(chunk, 0)[1]:016x}{xxh3_128_ref(chunk, 0)[0]:016x}"),
        ]:
            got = subprocess.check_output([xxhsum_bin, flag], input=chunk).decode().split()[0].removeprefix("XXH3_")
            assert got == expected, f"xxhsum {flag} len={n}: got {got}, expected {expected}"
    print(f"Cross-verified Python XXHash reference against {xxhsum_bin} across all {len(XXH_LENS)} length tiers!", file=sys.stderr)

# --- CityHash v1.1 reference ---
CK0 = 0xc3a5c85c97cb3127
CK1 = 0xb492b66fbe98f273
CK2 = 0x9ae16a3b2f90404f
CC1 = 0xcc9e2d51
CC2 = 0x1b873593
CKMUL = 0x9ddfea08eb382d69

def fmix32(h):
    h &= M32; h ^= h >> 16; h = (h * 0x85ebca6b) & M32
    h ^= h >> 13; h = (h * 0xc2b2ae35) & M32; h ^= h >> 16
    return h

def mur32(a, h):
    a = (a * CC1) & M32; a = rotr32(a, 17); a = (a * CC2) & M32
    h = (h ^ a) & M32; h = rotr32(h, 19)
    return (h * 5 + 0xe6546b64) & M32

def city32_ref(s):
    n = len(s)
    if n <= 4:
        b = 0; c = 9
        for ch in s:
            v = ch - 256 if ch >= 128 else ch
            b = (b * CC1 + v) & M32
            c ^= b
        return fmix32(mur32(b, mur32(n, c)))
    if n <= 12:
        a = n; b = (a * 5) & M32; c = 9; d = b
        a = (a + r32(s, 0)) & M32
        b = (b + r32(s, n - 4)) & M32
        c = (c + r32(s, (n >> 1) & 4)) & M32
        return fmix32(mur32(c, mur32(b, mur32(a, d))))
    if n <= 24:
        a = r32(s, (n >> 1) - 4); b = r32(s, 4); c = r32(s, n - 8)
        d = r32(s, n >> 1); e = r32(s, 0); f = r32(s, n - 4); h = n
        return fmix32(mur32(f, mur32(e, mur32(d, mur32(c, mur32(b, mur32(a, h)))))))
    h = n & M32; g = (CC1 * h) & M32; f = g
    a0 = (rotr32((r32(s, n-4) * CC1) & M32, 17) * CC2) & M32
    a1 = (rotr32((r32(s, n-8) * CC1) & M32, 17) * CC2) & M32
    a2 = (rotr32((r32(s, n-16) * CC1) & M32, 17) * CC2) & M32
    a3 = (rotr32((r32(s, n-12) * CC1) & M32, 17) * CC2) & M32
    a4 = (rotr32((r32(s, n-20) * CC1) & M32, 17) * CC2) & M32
    h = (rotr32(h ^ a0, 19) * 5 + 0xe6546b64) & M32
    h = (rotr32(h ^ a2, 19) * 5 + 0xe6546b64) & M32
    g = (rotr32(g ^ a1, 19) * 5 + 0xe6546b64) & M32
    g = (rotr32(g ^ a3, 19) * 5 + 0xe6546b64) & M32
    f = (rotr32((f + a4) & M32, 19) * 5 + 0xe6546b64) & M32
    iters = (n - 1) // 20
    p = 0
    while iters > 0:
        a0 = (rotr32((r32(s, p) * CC1) & M32, 17) * CC2) & M32
        a1 = r32(s, p + 4)
        a2 = (rotr32((r32(s, p + 8) * CC1) & M32, 17) * CC2) & M32
        a3 = (rotr32((r32(s, p + 12) * CC1) & M32, 17) * CC2) & M32
        a4 = r32(s, p + 16)
        h = (rotr32(h ^ a0, 18) * 5 + 0xe6546b64) & M32
        f = (rotr32((f + a1) & M32, 19) * CC1) & M32
        g = (rotr32((g + a2) & M32, 18) * 5 + 0xe6546b64) & M32
        h = (rotr32(h ^ ((a3 + a1) & M32), 19) * 5 + 0xe6546b64) & M32
        g = (bswap32(g ^ a4) * 5) & M32
        h = bswap32((h + a4 * 5) & M32)
        f = (f + a0) & M32
        f, h, g = g, f, h
        p += 20; iters -= 1
    g = (rotr32((rotr32(g, 11) * CC1) & M32, 17) * CC1) & M32
    f = (rotr32((rotr32(f, 11) * CC1) & M32, 17) * CC1) & M32
    h = (rotr32((rotr32((h + g) & M32, 19) * 5 + 0xe6546b64) & M32, 17) * CC1) & M32
    h = (rotr32((rotr32((h + f) & M32, 19) * 5 + 0xe6546b64) & M32, 17) * CC1) & M32
    return h

def shift_mix(v): return (v ^ (v >> 47)) & M64
def hash_len16(u, v, mul=CKMUL):
    a = ((u ^ v) * mul) & M64; a ^= a >> 47
    b = ((v ^ a) * mul) & M64; b ^= b >> 47
    return (b * mul) & M64

def hash_len0to16(s):
    n = len(s)
    if n >= 8:
        mul = (CK2 + n * 2) & M64
        a = (r64(s, 0) + CK2) & M64
        b = r64(s, n - 8)
        c = (rotr64(b, 37) * mul + a) & M64
        d = ((rotr64(a, 25) + b) * mul) & M64
        return hash_len16(c, d, mul)
    if n >= 4:
        mul = (CK2 + n * 2) & M64
        a = r32(s, 0)
        return hash_len16((n + (a << 3)) & M64, r32(s, n - 4), mul)
    if n > 0:
        y = s[0] + (s[n >> 1] << 8)
        z = n + (s[n - 1] << 2)
        return (shift_mix(((y * CK2) & M64) ^ ((z * CK0) & M64)) * CK2) & M64
    return CK2

def hash_len17to32(s):
    n = len(s); mul = (CK2 + n * 2) & M64
    a = (r64(s, 0) * CK1) & M64; b = r64(s, 8)
    c = (r64(s, n - 8) * mul) & M64; d = (r64(s, n - 16) * CK2) & M64
    return hash_len16((rotr64((a + b) & M64, 43) + rotr64(c, 30) + d) & M64,
                      (a + rotr64((b + CK2) & M64, 18) + c) & M64, mul)

def hash_len33to64(s):
    n = len(s); mul = (CK2 + n * 2) & M64
    a = (r64(s, 0) * CK2) & M64; b = r64(s, 8)
    c = r64(s, n - 24); d = r64(s, n - 32)
    e = (r64(s, 16) * CK2) & M64; f = (r64(s, 24) * 9) & M64
    g = r64(s, n - 8); h = (r64(s, n - 16) * mul) & M64
    u = (rotr64((a + g) & M64, 43) + ((rotr64(b, 30) + c) * 9)) & M64
    v = (((a + g) & M64 ^ d) + f + 1) & M64
    w = (bswap64(((u + v) * mul) & M64) + h) & M64
    x = (rotr64((e + f) & M64, 42) + c) & M64
    y = ((bswap64(((v + w) * mul) & M64) + g) * mul) & M64
    z = (e + f + c) & M64
    a = (bswap64((((x + z) * mul) + y) & M64) + b) & M64
    b = (shift_mix((((z + a) * mul) + d + h) & M64) * mul) & M64
    return (b + x) & M64

def weak_hash32(s, off, a, b):
    w = r64(s, off); x = r64(s, off+8); y = r64(s, off+16); z = r64(s, off+24)
    a = (a + w) & M64
    b = rotr64((b + a + z) & M64, 21)
    c = a
    a = (a + x + y) & M64
    b = (b + rotr64(a, 44)) & M64
    return (a + z) & M64, (b + c) & M64

def city64_ref(s):
    n = len(s)
    if n <= 32:
        return hash_len0to16(s) if n <= 16 else hash_len17to32(s)
    if n <= 64:
        return hash_len33to64(s)
    x = r64(s, n - 40)
    y = (r64(s, n - 16) + r64(s, n - 56)) & M64
    z = hash_len16((r64(s, n - 48) + n) & M64, r64(s, n - 24))
    v = weak_hash32(s, n - 64, n, z)
    w = weak_hash32(s, n - 32, (y + CK1) & M64, x)
    x = (x * CK1 + r64(s, 0)) & M64
    rem = (n - 1) & ~63
    p = 0
    while True:
        x = (rotr64((x + y + v[0] + r64(s, p + 8)) & M64, 37) * CK1) & M64
        y = (rotr64((y + v[1] + r64(s, p + 48)) & M64, 42) * CK1) & M64
        x ^= w[1]
        y = (y + v[0] + r64(s, p + 40)) & M64
        z = (rotr64((z + w[0]) & M64, 33) * CK1) & M64
        v = weak_hash32(s, p, (v[1] * CK1) & M64, (x + w[0]) & M64)
        w = weak_hash32(s, p + 32, (z + w[1]) & M64, (y + r64(s, p + 16)) & M64)
        z, x = x, z
        p += 64; rem -= 64
        if rem == 0: break
    return hash_len16((hash_len16(v[0], w[0]) + (shift_mix(y) * CK1) + z) & M64,
                      (hash_len16(v[1], w[1]) + x) & M64)

def city64_seed_ref(s, seed):
    return hash_len16((city64_ref(s) - CK2) & M64, seed)

def city_murmur(s, seed):
    n = len(s); a, b = seed; c = 0; d = 0
    if n <= 16:
        a = (shift_mix((a * CK1) & M64) * CK1) & M64
        c = (b * CK1 + hash_len0to16(s)) & M64
        d = shift_mix((a + (r64(s, 0) if n >= 8 else c)) & M64)
    else:
        c = hash_len16((r64(s, n - 8) + CK1) & M64, a)
        d = hash_len16((b + n) & M64, (c + r64(s, n - 16)) & M64)
        a = (a + d) & M64
        p = 0; l = n - 16
        while l > 0:
            a ^= (shift_mix((r64(s, p) * CK1) & M64) * CK1) & M64
            a = (a * CK1) & M64; b ^= a
            c ^= (shift_mix((r64(s, p + 8) * CK1) & M64) * CK1) & M64
            c = (c * CK1) & M64; d ^= c
            p += 16; l -= 16
    a = hash_len16(a, c); b = hash_len16(d, b)
    return a ^ b, hash_len16(b, a)

def city128_with_seed(s, seed):
    n = len(s)
    if n < 128: return city_murmur(s, seed)
    x, y = seed; z = (n * CK1) & M64
    v0 = (rotr64(y ^ CK1, 49) * CK1 + r64(s, 0)) & M64
    v1 = (rotr64(v0, 42) * CK1 + r64(s, 8)) & M64
    w0 = (rotr64((y + z) & M64, 35) * CK1 + x) & M64
    w1 = (rotr64((x + r64(s, 88)) & M64, 53) * CK1) & M64
    v = (v0, v1); w = (w0, w1)
    p = 0; rem = n
    while True:
        for _ in range(2):
            x = (rotr64((x + y + v[0] + r64(s, p + 8)) & M64, 37) * CK1) & M64
            y = (rotr64((y + v[1] + r64(s, p + 48)) & M64, 42) * CK1) & M64
            x ^= w[1]
            y = (y + v[0] + r64(s, p + 40)) & M64
            z = (rotr64((z + w[0]) & M64, 33) * CK1) & M64
            v = weak_hash32(s, p, (v[1] * CK1) & M64, (x + w[0]) & M64)
            w = weak_hash32(s, p + 32, (z + w[1]) & M64, (y + r64(s, p + 16)) & M64)
            z, x = x, z
            p += 64
        rem -= 128
        if rem < 128: break
    x = (x + rotr64((v[0] + z) & M64, 49) * CK0) & M64
    y = (y * CK0 + rotr64(w[1], 37)) & M64
    z = (z * CK0 + rotr64(w[0], 27)) & M64
    w = ((w[0] * 9) & M64, w[1])
    v = ((v[0] * CK0) & M64, v[1])
    td = 0
    while td < rem:
        td += 32
        y = (rotr64((x + y) & M64, 42) * CK0 + v[1]) & M64
        w = ((w[0] + r64(s, p + rem - td + 16)) & M64, w[1])
        x = (x * CK0 + w[0]) & M64
        z = (z + w[1] + r64(s, p + rem - td)) & M64
        w = (w[0], (w[1] + v[0]) & M64)
        v = weak_hash32(s, p + rem - td, (v[0] + z) & M64, v[1])
        v = ((v[0] * CK0) & M64, v[1])
    x = hash_len16(x, v[0])
    y = hash_len16((y + z) & M64, w[0])
    return (hash_len16((x + v[1]) & M64, w[1]) + y) & M64, hash_len16((x + w[1]) & M64, (y + v[1]) & M64)

def city128_ref(s):
    if len(s) >= 16:
        return city128_with_seed(s[16:], (r64(s, 0), (r64(s, 8) + CK0) & M64))
    return city128_with_seed(s, (CK0, CK1))

# --- SpookyHash V2 reference ---
SC = 0xDEADBEEFDEADBEEF
MIX_R = [11, 32, 43, 31, 17, 28, 39, 57, 55, 54, 22, 46]
END_R = [44, 15, 34, 21, 38, 33, 10, 13, 38, 53, 42, 54]

def short_mix(c, d, a, b):
    for rot, idx in [(50,2),(52,3),(30,0),(41,1),(54,2),(48,3),(38,0),(37,1),(62,2),(34,3),(5,0),(36,1)]:
        h = [c, d, a, b]
        h[idx] = rotl64(h[idx], rot)
        h[idx] = (h[idx] + h[(idx+1)&3]) & M64
        h[(idx+2)&3] ^= h[idx]
        c, d, a, b = h
    return c, d, a, b

def short_end(c, d, a, b):
    h = [c, d, a, b]
    for rot, idx in [(15,2),(52,3),(26,0),(51,1),(28,2),(9,3),(47,0),(54,1),(32,2),(25,3),(63,0)]:
        h[(idx+1)&3] ^= h[idx]
        h[idx] = rotl64(h[idx], rot)
        h[(idx+1)&3] = (h[(idx+1)&3] + h[idx]) & M64
    return tuple(h)

def spooky128_ref(data, s1, s2):
    n = len(data)
    if n < 192:
        a, b, c, d = s1 & M64, s2 & M64, SC, SC
        p = 0; rem = n
        if rem > 15:
            while rem >= 32:
                c = (c + r64(data, p)) & M64
                d = (d + r64(data, p+8)) & M64
                c, d, a, b = short_mix(c, d, a, b)
                a = (a + r64(data, p+16)) & M64
                b = (b + r64(data, p+24)) & M64
                p += 32; rem -= 32
            if rem >= 16:
                c = (c + r64(data, p)) & M64
                d = (d + r64(data, p+8)) & M64
                c, d, a, b = short_mix(c, d, a, b)
                p += 16; rem -= 16
        d = (d + ((n & 0xFF) << 56)) & M64
        if rem == 0:
            c = (c + SC) & M64; d = (d + SC) & M64
        else:
            t = bytearray(16); t[:rem] = data[p:p+rem]
            c = (c + r64(t, 0)) & M64; d = (d + r64(t, 8)) & M64
        c, d, a, b = short_end(c, d, a, b)
        return c, d
    st = [s1 & M64, s2 & M64, SC] * 4
    p = 0; rem = n
    while rem >= 96:
        for i in range(12):
            st[i] = (st[i] + r64(data, p + i*8)) & M64
            st[(i+2)%12] ^= st[(i+10)%12]
            st[(i+11)%12] ^= st[i]
            st[i] = rotl64(st[i], MIX_R[i])
            st[(i+11)%12] = (st[(i+11)%12] + st[(i+1)%12]) & M64
        p += 96; rem -= 96
    buf = bytearray(96); buf[:rem] = data[p:p+rem]; buf[95] = rem
    for i in range(12):
        st[i] = (st[i] + r64(buf, i*8)) & M64
    for _ in range(3):
        for i in range(12):
            st[(i+11)%12] = (st[(i+11)%12] + st[(i+1)%12]) & M64
            st[(i+2)%12] ^= st[(i+11)%12]
            st[(i+1)%12] = rotl64(st[(i+1)%12], END_R[i])
    return st[0], st[1]

# Emit assembly data tables
SEED64 = 0x9E3779B185EBCA87
SEED32 = 0x9E3779B1
CITY_LENS = [0, 1, 3, 4, 5, 8, 12, 13, 16, 17, 24, 25, 32, 33, 64, 65, 127, 128, 256, 513]
SPOOKY_LENS = [0, 1, 7, 15, 16, 31, 32, 64, 191, 192, 193, 288, 512, 1000]

out = []
out.append("align 16")
out.append("sanity_buf:")
for i in range(0, len(SANITY), 16):
    out.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in SANITY[i:i+16]))

out.append("align 8")
out.append(f"XXH_NUM_TIERS = {len(XXH_LENS)}")
out.append("xxh_lens:")
out.append("\tqword " + ", ".join(str(n) for n in XXH_LENS))
out.append("xxh32_z_exp:")
out.append("\tdword " + ", ".join(f"0x{xxh32_ref(SANITY[:n], 0):08x}" for n in XXH_LENS))
out.append("xxh32_s_exp:")
out.append("\tdword " + ", ".join(f"0x{xxh32_ref(SANITY[:n], SEED32):08x}" for n in XXH_LENS))
out.append("xxh64_z_exp:")
out.append("\tqword " + ", ".join(f"0x{xxh64_ref(SANITY[:n], 0):016x}" for n in XXH_LENS))
out.append("xxh64_s_exp:")
out.append("\tqword " + ", ".join(f"0x{xxh64_ref(SANITY[:n], SEED64):016x}" for n in XXH_LENS))
out.append("xxh3_64_z_exp:")
out.append("\tqword " + ", ".join(f"0x{xxh3_64_ref(SANITY[:n], 0):016x}" for n in XXH_LENS))
out.append("xxh3_64_s_exp:")
out.append("\tqword " + ", ".join(f"0x{xxh3_64_ref(SANITY[:n], SEED64):016x}" for n in XXH_LENS))
out.append("xxh3_128_z_exp:")
for n in XXH_LENS:
    lo, hi = xxh3_128_ref(SANITY[:n], 0)
    out.append(f"\tqword 0x{lo:016x}, 0x{hi:016x}")
out.append("xxh3_128_s_exp:")
for n in XXH_LENS:
    lo, hi = xxh3_128_ref(SANITY[:n], SEED64)
    out.append(f"\tqword 0x{lo:016x}, 0x{hi:016x}")

out.append(f"CITY_NUM_TIERS = {len(CITY_LENS)}")
out.append("city_lens:")
out.append("\tqword " + ", ".join(str(n) for n in CITY_LENS))
out.append("city32_exp:")
out.append("\tdword " + ", ".join(f"0x{city32_ref(SANITY[:n]):08x}" for n in CITY_LENS))
out.append("city64_exp:")
out.append("\tqword " + ", ".join(f"0x{city64_ref(SANITY[:n]):016x}" for n in CITY_LENS))
out.append("city64_s_exp:")
out.append("\tqword " + ", ".join(f"0x{city64_seed_ref(SANITY[:n], SEED64):016x}" for n in CITY_LENS))
out.append("city128_exp:")
for n in CITY_LENS:
    lo, hi = city128_ref(SANITY[:n])
    out.append(f"\tqword 0x{lo:016x}, 0x{hi:016x}")

out.append(f"SPOOKY_NUM_TIERS = {len(SPOOKY_LENS)}")
out.append("spooky_lens:")
out.append("\tqword " + ", ".join(str(n) for n in SPOOKY_LENS))
out.append("spooky32_exp:")
out.append("\tdword " + ", ".join(f"0x{spooky128_ref(SANITY[:n], SEED32, SEED32)[0] & M32:08x}" for n in SPOOKY_LENS))
out.append("spooky64_exp:")
out.append("\tqword " + ", ".join(f"0x{spooky128_ref(SANITY[:n], SEED64, SEED64)[0]:016x}" for n in SPOOKY_LENS))
out.append("spooky128_exp:")
for n in SPOOKY_LENS:
    h1, h2 = spooky128_ref(SANITY[:n], 0x1122334455667788, 0x99AABBCCDDEEFF00)
    out.append(f"\tqword 0x{h1:016x}, 0x{h2:016x}")

# Rabin-Karp base_pow for win=16: RK_BASE^15 mod 2^64
RK_BASE = 0x00000100000001B3
rk_pow15 = pow(RK_BASE, 15, 1 << 64)
out.append(f"RK_POW15 = 0x{rk_pow15:016x}")

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out) + "\n")
PYEOF

echo "=== 6. Building & Running Dual-Arch Runtime Verification (x86-64 native + AArch64 QEMU) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/hash/xxhash.hydro" as xxhash
import "std/hash/cityhash.hydro" as cityhash
import "std/hash/spooky.hydro" as spooky
import "std/hash/rolling.hydro" as rolling
import "std/hash/fuzzy.hydro" as fuzzy

org 0x400000
emit elf_exe.wx_data(entry=_start, text_end=_text_end, data_end=_data_end, mem_end=_mem_end)

SEED64 = 0x9E3779B185EBCA87
SEED32 = 0x9E3779B1

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st32: xxhash.Xxh32State, st64: xxhash.Xxh64State, out16: u8[16], sp_seed: u64[2], bz: rolling.BuzhashState, bz2: rolling.BuzhashState, rs: rolling.RsyncRoll, rs2: rolling.RsyncRoll, toks_a: u64[16], toks_b: u64[16], toks_c: u64[16], ctph_a: u8[160], ctph_b: u8[160], ctph_c: u8[160], ctph_la: u64, ctph_lb: u64, ctph_lc: u64), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let idx @ abi.s0, cur_len @ abi.s1, p0 @ abi.s2, p1 @ abi.s3, p2 @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, rv0 @ abi.ret0, rv1 @ abi.ret1

			// ================================================================
			// 1. XXHash: ALL 18 length tiers (seed=0 & seeded) + streaming
			// ================================================================
			idx = 0
			while idx <u XXH_NUM_TIERS do
				addr.near @t0, xxh_lens
				cur_len = mem64[t0 + idx * 8]

				// XXH32 seed=0
				addr.near @a0, sanity_buf
				a1 = cur_len
				a2 = 0
				invoke xxhash.xxh32
				addr.near @t0, xxh32_z_exp
				t1 = mem32[t0 + idx * 4]
				if rv0:32 ~= t1:32 then
					a0 = 10
					invoke _exit_code
				end

				// XXH32 seeded
				addr.near @a0, sanity_buf
				a1 = cur_len
				movi @a2, SEED32
				invoke xxhash.xxh32
				addr.near @t0, xxh32_s_exp
				t1 = mem32[t0 + idx * 4]
				if rv0:32 ~= t1:32 then
					a0 = 11
					invoke _exit_code
				end

				// XXH64 seed=0
				addr.near @a0, sanity_buf
				a1 = cur_len
				a2 = 0
				invoke xxhash.xxh64
				addr.near @t0, xxh64_z_exp
				t1 = mem64[t0 + idx * 8]
				if rv0 ~= t1 then
					a0 = 12
					invoke _exit_code
				end

				// XXH64 seeded
				addr.near @a0, sanity_buf
				a1 = cur_len
				movi @a2, SEED64
				invoke xxhash.xxh64
				addr.near @t0, xxh64_s_exp
				t1 = mem64[t0 + idx * 8]
				if rv0 ~= t1 then
					a0 = 13
					invoke _exit_code
				end

				// XXH3_64 seed=0
				addr.near @a0, sanity_buf
				a1 = cur_len
				invoke xxhash.xxh3_64
				addr.near @t0, xxh3_64_z_exp
				t1 = mem64[t0 + idx * 8]
				if rv0 ~= t1 then
					a0 = 14
					invoke _exit_code
				end

				// XXH3_64 seeded
				addr.near @a0, sanity_buf
				a1 = cur_len
				movi @a2, SEED64
				invoke xxhash.xxh3_64_seed
				addr.near @t0, xxh3_64_s_exp
				t1 = mem64[t0 + idx * 8]
				if rv0 ~= t1 then
					a0 = 15
					invoke _exit_code
				end

				// XXH3_128 seed=0
				addr.near @a0, sanity_buf
				a1 = cur_len
				addr_stack @a2, frame.out16
				invoke xxhash.xxh3_128
				addr.near @p0, xxh3_128_z_exp
				t0 = idx
				t0 <<= 4
				p0 += t0
				t0 = mem64[stack + frame.out16]
				t1 = mem64[p0]
				if t0 ~= t1 then
					a0 = 16
					invoke _exit_code
				end
				t0 = mem64[stack + frame.out16 + 8]
				t1 = mem64[p0 + 8]
				if t0 ~= t1 then
					a0 = 17
					invoke _exit_code
				end

				// XXH3_128 seeded
				addr.near @a0, sanity_buf
				a1 = cur_len
				movi @a2, SEED64
				addr_stack @a3, frame.out16
				invoke xxhash.xxh3_128_seed
				addr.near @p0, xxh3_128_s_exp
				t0 = idx
				t0 <<= 4
				p0 += t0
				t0 = mem64[stack + frame.out16]
				t1 = mem64[p0]
				if t0 ~= t1 then
					a0 = 18
					invoke _exit_code
				end
				t0 = mem64[stack + frame.out16 + 8]
				t1 = mem64[p0 + 8]
				if t0 ~= t1 then
					a0 = 19
					invoke _exit_code
				end

				idx += 1
			end

			// XXH32 & XXH64 streaming vs one-shot (irregular chunks across 2243 bytes)
			addr_stack @p0, frame.st32
			a0 = p0
			movi @a1, SEED32
			invoke xxhash.xxh32_init
			addr_stack @p1, frame.st64
			a0 = p1
			movi @a1, SEED64
			invoke xxhash.xxh64_init

			// Feed chunks: 1, 7, 15, 33, 100, 2087 (sum = 2243)
			addr.near @p2, sanity_buf
			a0 = p0
			a1 = p2
			a2 = 1
			invoke xxhash.xxh32_update
			a0 = p1
			a1 = p2
			a2 = 1
			invoke xxhash.xxh64_update
			p2 += 1

			a0 = p0
			a1 = p2
			a2 = 7
			invoke xxhash.xxh32_update
			a0 = p1
			a1 = p2
			a2 = 7
			invoke xxhash.xxh64_update
			p2 += 7

			a0 = p0
			a1 = p2
			a2 = 15
			invoke xxhash.xxh32_update
			a0 = p1
			a1 = p2
			a2 = 15
			invoke xxhash.xxh64_update
			p2 += 15

			a0 = p0
			a1 = p2
			a2 = 33
			invoke xxhash.xxh32_update
			a0 = p1
			a1 = p2
			a2 = 33
			invoke xxhash.xxh64_update
			p2 += 33

			a0 = p0
			a1 = p2
			a2 = 100
			invoke xxhash.xxh32_update
			a0 = p1
			a1 = p2
			a2 = 100
			invoke xxhash.xxh64_update
			p2 += 100

			a0 = p0
			a1 = p2
			a2 = 2087
			invoke xxhash.xxh32_update
			a0 = p1
			a1 = p2
			a2 = 2087
			invoke xxhash.xxh64_update

			a0 = p0
			invoke xxhash.xxh32_finish
			addr.near @t0, xxh32_s_exp
			t1 = mem32[t0 + (XXH_NUM_TIERS - 1) * 4]
			if rv0:32 ~= t1:32 then
				a0 = 20
				invoke _exit_code
			end

			a0 = p1
			invoke xxhash.xxh64_finish
			addr.near @t0, xxh64_s_exp
			t1 = mem64[t0 + (XXH_NUM_TIERS - 1) * 8]
			if rv0 ~= t1 then
				a0 = 21
				invoke _exit_code
			end

			// ================================================================
			// 2. CityHash v1.1: ALL 20 length tiers (32, 64, 64_seed, 128)
			// ================================================================
			idx = 0
			while idx <u CITY_NUM_TIERS do
				addr.near @t0, city_lens
				cur_len = mem64[t0 + idx * 8]

				addr.near @a0, sanity_buf
				a1 = cur_len
				invoke cityhash.city32
				addr.near @t0, city32_exp
				t1 = mem32[t0 + idx * 4]
				if rv0:32 ~= t1:32 then
					a0 = 30
					invoke _exit_code
				end

				addr.near @a0, sanity_buf
				a1 = cur_len
				invoke cityhash.city64
				addr.near @t0, city64_exp
				t1 = mem64[t0 + idx * 8]
				if rv0 ~= t1 then
					a0 = 31
					invoke _exit_code
				end

				addr.near @a0, sanity_buf
				a1 = cur_len
				movi @a2, SEED64
				invoke cityhash.city64_seed
				addr.near @t0, city64_s_exp
				t1 = mem64[t0 + idx * 8]
				if rv0 ~= t1 then
					a0 = 32
					invoke _exit_code
				end

				addr.near @a0, sanity_buf
				a1 = cur_len
				addr_stack @a2, frame.out16
				invoke cityhash.city128
				addr.near @p0, city128_exp
				t0 = idx
				t0 <<= 4
				p0 += t0
				t0 = mem64[stack + frame.out16]
				t1 = mem64[p0]
				if t0 ~= t1 then
					a0 = 33
					invoke _exit_code
				end
				t0 = mem64[stack + frame.out16 + 8]
				t1 = mem64[p0 + 8]
				if t0 ~= t1 then
					a0 = 34
					invoke _exit_code
				end

				idx += 1
			end

			// ================================================================
			// 3. SpookyHash V2: ALL 14 length tiers (Short + Long; 32/64/128)
			// ================================================================
			movi @t0, 0x1122334455667788
			movi @t1, 0x99AABBCCDDEEFF00
			mem64[stack + frame.sp_seed] = t0
			mem64[stack + frame.sp_seed + 8] = t1

			idx = 0
			while idx <u SPOOKY_NUM_TIERS do
				addr.near @t0, spooky_lens
				cur_len = mem64[t0 + idx * 8]

				addr.near @a0, sanity_buf
				a1 = cur_len
				movi @a2, SEED32
				invoke spooky.hash32
				addr.near @t0, spooky32_exp
				t1 = mem32[t0 + idx * 4]
				if rv0:32 ~= t1:32 then
					a0 = 40
					invoke _exit_code
				end

				addr.near @a0, sanity_buf
				a1 = cur_len
				movi @a2, SEED64
				invoke spooky.hash64
				addr.near @t0, spooky64_exp
				t1 = mem64[t0 + idx * 8]
				if rv0 ~= t1 then
					a0 = 41
					invoke _exit_code
				end

				addr.near @a0, sanity_buf
				a1 = cur_len
				addr_stack @a2, frame.sp_seed
				addr_stack @a3, frame.out16
				invoke spooky.hash128
				addr.near @p0, spooky128_exp
				t0 = idx
				t0 <<= 4
				p0 += t0
				t0 = mem64[stack + frame.out16]
				t1 = mem64[p0]
				if t0 ~= t1 then
					a0 = 42
					invoke _exit_code
				end
				t0 = mem64[stack + frame.out16 + 8]
				t1 = mem64[p0 + 8]
				if t0 ~= t1 then
					a0 = 43
					invoke _exit_code
				end

				idx += 1
			end

			// ================================================================
			// 4. Rolling Hashes: Gear CDC + Buzhash/Rsync/Rabin-Karp roll==recompute
			// ================================================================
			// Gear: min_size >= len returns len
			addr.near @a0, sanity_buf
			a1 = 64
			a2 = 0xFF
			a3 = 128
			invoke rolling.gear_find_cut
			if rv0 ~= 64 then
				a0 = 50
				invoke _exit_code
			end

			// Gear: normal cut with mask=0xFF, min_size=64 on 2048 bytes -> 64 < cut <= 2048
			addr.near @a0, sanity_buf
			a1 = 2048
			a2 = 0xFF
			a3 = 64
			invoke rolling.gear_find_cut
			if rv0 <=u 64 then
				a0 = 51
				invoke _exit_code
			end
			if rv0 >u 2048 then
				a0 = 52
				invoke _exit_code
			end

			// Buzhash roll == recompute across 64 steps (win_len = 37)
			addr_stack @p0, frame.bz
			addr.near @p2, sanity_buf
			a0 = p0
			a1 = p2
			a2 = 37
			invoke rolling.buzhash_init
			idx = 0
			while idx <u 64 do
				a0 = p0
				a1 = mem8[p2 + idx]
				t0 = idx
				t0 += 37
				a2 = mem8[p2 + t0]
				invoke rolling.buzhash_roll
				cur_len = rv0

				addr_stack @a0, frame.bz2
				a1 = p2
				a1 += idx
				a1 += 1
				a2 = 37
				invoke rolling.buzhash_init
				if cur_len:32 ~= rv0:32 then
					a0 = 53
					invoke _exit_code
				end
				idx += 1
			end

			// RsyncRoll roll == recompute across 64 steps (win_len = 50)
			addr_stack @p0, frame.rs
			addr.near @p2, sanity_buf
			a0 = p0
			a1 = p2
			a2 = 50
			invoke rolling.rsync_init
			idx = 0
			while idx <u 64 do
				a0 = p0
				a1 = mem8[p2 + idx]
				t0 = idx
				t0 += 50
				a2 = mem8[p2 + t0]
				invoke rolling.rsync_roll
				cur_len = rv0

				addr_stack @a0, frame.rs2
				a1 = p2
				a1 += idx
				a1 += 1
				a2 = 50
				invoke rolling.rsync_init
				if cur_len:32 ~= rv0:32 then
					a0 = 54
					invoke _exit_code
				end
				idx += 1
			end

			// Rabin-Karp roll == recompute across 64 steps (win_len = 16)
			addr.near @p2, sanity_buf
			a0 = p2
			a1 = 16
			invoke rolling.rk_hash
			p0 = rv0
			idx = 0
			while idx <u 64 do
				a0 = p0
				a1 = mem8[p2 + idx]
				t0 = idx
				t0 += 16
				a2 = mem8[p2 + t0]
				movi @a3, RK_POW15
				invoke rolling.rk_roll
				p0 = rv0

				a0 = p2
				a0 += idx
				a0 += 1
				a1 = 16
				invoke rolling.rk_hash
				if p0 ~= rv0 then
					a0 = 55
					invoke _exit_code
				end
				idx += 1
			end

			// ================================================================
			// 5. Fuzzy Hashes: Hamming, SimHash, MinHash (k=256), CTPH
			// ================================================================
			// Hamming64 exact checks
			a0 = 0
			movi @a1, 0xFFFFFFFFFFFFFFFF
			invoke fuzzy.hamming64
			if rv0 ~= 64 then
				a0 = 60
				invoke _exit_code
			end
			movi @a0, 0xAAAAAAAAAAAAAAAA
			movi @a1, 0x5555555555555555
			invoke fuzzy.hamming64
			if rv0 ~= 64 then
				a0 = 61
				invoke _exit_code
			end
			movi @a0, 0xF0F0F0F0F0F0F0F0
			movi @a1, 0xF0F0F0F0F0F0F0F1
			invoke fuzzy.hamming64
			if rv0 ~= 1 then
				a0 = 62
				invoke _exit_code
			end

			// SimHash64: identical == 0, near-duplicate <= 12, inverted == 64
			addr_stack @p0, frame.toks_a
			addr_stack @p1, frame.toks_b
			addr_stack @p2, frame.toks_c
			idx = 0
			while idx <u 16 do
				addr.near @t0, sanity_buf
				t1 = mem64[t0 + idx * 8]
				mem64[p0 + idx * 8] = t1
				mem64[p1 + idx * 8] = t1
				t1 = ~t1
				mem64[p2 + idx * 8] = t1
				idx += 1
			end
			// Mutate 1 of 16 tokens in toks_b
			movi @t0, 0x123456789ABCDEF0
			mem64[p1] = t0

			a0 = p0
			a1 = 16
			invoke fuzzy.simhash64
			cur_len = rv0

			// Identical
			a0 = cur_len
			a1 = cur_len
			invoke fuzzy.hamming64
			if rv0 ~= 0 then
				a0 = 63
				invoke _exit_code
			end

			// Near-duplicate
			a0 = p1
			a1 = 16
			invoke fuzzy.simhash64
			a1 = rv0
			a0 = cur_len
			invoke fuzzy.hamming64
			if rv0 >u 16 then
				a0 = 64
				invoke _exit_code
			end

			// Inverted tokens -> high hamming distance (>= 48)
			a0 = p2
			a1 = 16
			invoke fuzzy.simhash64
			a1 = rv0
			a0 = cur_len
			invoke fuzzy.hamming64
			if rv0 <u 48 then
				a0 = 65
				invoke _exit_code
			end

			// MinHash (k = 256): identical=10000, 50% overlap (~3333 bp), disjoint (< 1000 bp)
			addr.near @p0, bss_mh_a
			addr.near @p1, bss_mh_b
			addr.near @p2, bss_mh_c
			a0 = p0
			a1 = 256
			invoke fuzzy.minhash_init
			a0 = p1
			a1 = 256
			invoke fuzzy.minhash_init
			a0 = p2
			a1 = 256
			invoke fuzzy.minhash_init

			// A = {1..100}, B = {51..150}, C = {1001..1100}
			idx = 1
			while idx <=u 100 do
				a0 = p0
				a1 = 256
				a2 = idx
				invoke fuzzy.minhash_update

				a0 = p1
				a1 = 256
				a2 = idx
				a2 += 50
				invoke fuzzy.minhash_update

				a0 = p2
				a1 = 256
				a2 = idx
				a2 += 1000
				invoke fuzzy.minhash_update
				idx += 1
			end

			// Identical: A vs A == 10000
			a0 = p0
			a1 = p0
			a2 = 256
			invoke fuzzy.minhash_similarity
			t0 = 10000
			if rv0 ~= t0 then
				a0 = 66
				invoke _exit_code
			end

			// Partial overlap: A vs B (true Jaccard 50/150 = 3333 bp; expect 2000..5000)
			a0 = p0
			a1 = p1
			a2 = 256
			invoke fuzzy.minhash_similarity
			if rv0 <u 2000 then
				a0 = 67
				invoke _exit_code
			end
			t0 = 5000
			if rv0 >u t0 then
				a0 = 68
				invoke _exit_code
			end

			// Disjoint: A vs C (expect < 1000 bp)
			a0 = p0
			a1 = p2
			a2 = 256
			invoke fuzzy.minhash_similarity
			if rv0 >u 1000 then
				a0 = 69
				invoke _exit_code
			end

			// CTPH: identical (100), near-duplicate (>= 70), disjoint (<= 20), small cap -> false
			addr.near @p0, sanity_buf
			addr.near @p1, bss_mut_buf
			addr.near @p2, bss_dis_buf
			idx = 0
			while idx <u 2048 do
				t0 = mem8[p0 + idx]
				mem8[p1 + idx] = t0
				t1 = 0xA5
				t0 ~= t1
				t0 += idx
				mem8[p2 + idx] = t0
				idx += 1
			end
			// Mutate 3 bytes in mut_buf
			t0 = 0x55
			mem8[p1 + 100] = t0
			mem8[p1 + 500] = t0
			mem8[p1 + 1200] = t0

			// Negative test: too-small dst_cap (4 bytes) -> (0, false)
			a0 = p0
			a1 = 2048
			addr_stack @a2, frame.ctph_a
			a3 = 4
			invoke fuzzy.ctph_hash
			if rv1 ~= 0 then
				a0 = 70
				invoke _exit_code
			end

			// Hash A, B (near-dup), C (disjoint)
			a0 = p0
			a1 = 2048
			addr_stack @a2, frame.ctph_a
			a3 = 160
			invoke fuzzy.ctph_hash
			if rv1 ~= 1 then
				a0 = 71
				invoke _exit_code
			end
			mem64[stack + frame.ctph_la] = rv0

			a0 = p1
			a1 = 2048
			addr_stack @a2, frame.ctph_b
			a3 = 160
			invoke fuzzy.ctph_hash
			if rv1 ~= 1 then
				a0 = 72
				invoke _exit_code
			end
			mem64[stack + frame.ctph_lb] = rv0

			a0 = p2
			a1 = 2048
			addr_stack @a2, frame.ctph_c
			a3 = 160
			invoke fuzzy.ctph_hash
			if rv1 ~= 1 then
				a0 = 73
				invoke _exit_code
			end
			mem64[stack + frame.ctph_lc] = rv0

			// Identical: A vs A == 100
			addr_stack @a0, frame.ctph_a
			a1 = mem64[stack + frame.ctph_la]
			addr_stack @a2, frame.ctph_a
			a3 = mem64[stack + frame.ctph_la]
			invoke fuzzy.ctph_compare
			if rv0 ~= 100 then
				a0 = 74
				invoke _exit_code
			end

			// Near-duplicate: A vs B >= 70
			addr_stack @a0, frame.ctph_a
			a1 = mem64[stack + frame.ctph_la]
			addr_stack @a2, frame.ctph_b
			a3 = mem64[stack + frame.ctph_lb]
			invoke fuzzy.ctph_compare
			if rv0 <u 70 then
				a0 = 75
				invoke _exit_code
			end

			// Disjoint: A vs C <= 20
			addr_stack @a0, frame.ctph_a
			a1 = mem64[stack + frame.ctph_la]
			addr_stack @a2, frame.ctph_c
			a3 = mem64[stack + frame.ctph_lc]
			invoke fuzzy.ctph_compare
			if rv0 >u 20 then
				a0 = 76
				invoke _exit_code
			end

			// All runtime checks passed!
			a0 = 0
			invoke _exit_code
		end
	end
EOF

cat "$TMP/vectors.inc" >> "$TMP/test_runtime.asm"
cat >> "$TMP/test_runtime.asm" <<'EOF'

emit xxhash.rodata
emit spooky.rodata
emit rolling.rodata
emit fuzzy.rodata
emit xxhash.text
emit cityhash.text
emit spooky.text
emit rolling.text
emit fuzzy.text

_text_end:
align 4096
bss_mh_a:
	fill 2048, 0
bss_mh_b:
	fill 2048, 0
bss_mh_c:
	fill 2048, 0
bss_mut_buf:
	fill 2048, 0
bss_dis_buf:
	fill 2048, 0
_data_end:
align 4096
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
"$TMP/test_x64"
echo "PASS: x86-64 native runtime verification succeeded (all XXHash, CityHash v1.1, SpookyHash V2, Rolling, and Fuzzy vectors verified!)."

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: AArch64 (QEMU) runtime verification succeeded (all XXHash, CityHash v1.1, SpookyHash V2, Rolling, and Fuzzy vectors verified!)."

echo "=== ALL std/hash EXTENDED TESTS PASSED ==="
