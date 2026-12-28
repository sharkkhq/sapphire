#!/usr/bin/env bash
# tests/test_std_crypto_ext.sh — Dual-Arch Verification Suite for Issue #115
# Modules: std/crypto/rsa.hydro, std/crypto/whirlpool.hydro, std/crypto/xtea.hydro, std/crypto/isaac.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_crypto_ext.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_crypto_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/crypto/rsa.hydro
	std/crypto/whirlpool.hydro
	std/crypto/xtea.hydro
	std/crypto/isaac.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/rsa.hydro" as rsa
import "std/crypto/whirlpool.hydro" as whirlpool
import "std/crypto/xtea.hydro" as xtea
import "std/crypto/isaac.hydro" as isaac
EOF

for abi in sysv_x64 aapcs64 darwin_a64; do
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
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module --no-simd --contracts --lint --fmt --pin-safe Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: all 4 modules passed direct --no-simd --contracts --lint --fmt --pin-safe with 0 findings on all 3 targets."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 4 Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/crypto/rsa.hydro" as rsa
import "std/crypto/whirlpool.hydro" as whirlpool
import "std/crypto/xtea.hydro" as xtea
import "std/crypto/isaac.hydro" as isaac

org 0x400000

emit whirlpool.rodata
emit rsa.text
emit whirlpool.text
emit xtea.text
emit isaac.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: rsa (10) + whirlpool (7) + xtea (10) + isaac (5) = 32
if [ "$(printf '%s\n' "$check_out" | grep -c '32 proven, 0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	echo "FAIL: expected '32 proven, 0 violated, 0 unproven, 0 findings' on all 3 targets"
	exit 1
fi
echo "PASS: 32/32 contracts PROVEN (96/96 across 3 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 4 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/rsa.hydro" as rsa
import "std/crypto/whirlpool.hydro" as whirlpool
import "std/crypto/xtea.hydro" as xtea
import "std/crypto/isaac.hydro" as isaac

region text
export function check_ffi(
	rp: *const rsa.ModexpParams,
	ws: *whirlpool.State,
	ist: *isaac.IsaacState,
	key4: *const u32,
	blk: *u32,
	buf: *u8
): u32
	local r_ok: bool = rsa.modexp(rp)

	whirlpool.init(ws)
	whirlpool.update(ws, buf, 16)
	whirlpool.finish(ws, buf)
	whirlpool.hash(buf, 16, buf)

	xtea.encrypt_block(key4, blk, 32)
	xtea.decrypt_block(key4, blk, 32)
	local xb1: bool = xtea.encrypt_be(buf, buf, 16, 32)
	local xb2: bool = xtea.decrypt_be(buf, buf, 16, 32)
	local xl1: bool = xtea.encrypt_le(buf, buf, 16, 32)
	local xl2: bool = xtea.decrypt_le(buf, buf, 16, 32)

	isaac.init(ist, key4, 4)
	local w: u32 = isaac.next_u32(ist)
	isaac.fill_bytes(ist, buf, 16)
	return w
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing all 4 modules returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Generating Verified Reference Vectors (RSA 512/1024/2048, Whirlpool, XTEA, ISAAC) ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys, hashlib, struct

def is_probable_prime(n):
    if n < 2: return False
    for p in (2,3,5,7,11,13,17,19,23,29,31,37,41,43,47):
        if n == p: return True
        if n % p == 0: return False
    d = n - 1
    s = 0
    while d % 2 == 0:
        d //= 2
        s += 1
    for a in (2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37):
        x = pow(a, d, n)
        if x == 1 or x == n - 1:
            continue
        for _ in range(s - 1):
            x = pow(x, 2, n)
            if x == n - 1:
                break
        else:
            return False
    return True

def gen_prime(bits, tag):
    nbytes = bits // 8
    raw = bytearray()
    ctr = 0
    while len(raw) < nbytes:
        raw.extend(hashlib.sha512(f"{tag}:{ctr}".encode()).digest())
        ctr += 1
    raw = raw[:nbytes]
    raw[0] |= 0xC0
    raw[-1] |= 1
    cand = int.from_bytes(raw, 'big')
    while not is_probable_prime(cand):
        cand += 2
    return cand

def fmt_bytes(label, data: bytes) -> str:
    lines = [f"{label}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

# Bob Jenkins ISAAC readable.c reference
class IsaacRef:
    def __init__(self, seed_words=None):
        self.randrsl = [0] * 256
        self.mm = [0] * 256
        self.aa = 0
        self.bb = 0
        self.cc = 0
        if seed_words:
            for i, w in enumerate(seed_words[:256]):
                self.randrsl[i] = w & 0xFFFFFFFF
        self._randinit()

    @staticmethod
    def _mix(a, b, c, d, e, f, g, h):
        M = 0xFFFFFFFF
        a ^= (b << 11) & M; d = (d + a) & M; b = (b + c) & M
        b ^= (c >> 2)  & M; e = (e + b) & M; c = (c + d) & M
        c ^= (d << 8)  & M; f = (f + c) & M; d = (d + e) & M
        d ^= (e >> 16) & M; g = (g + d) & M; e = (e + f) & M
        e ^= (f << 10) & M; h = (h + e) & M; f = (f + g) & M
        f ^= (g >> 4)  & M; a = (a + f) & M; g = (g + h) & M
        g ^= (h << 8)  & M; b = (b + g) & M; h = (h + a) & M
        h ^= (a >> 9)  & M; c = (c + h) & M; a = (a + b) & M
        return a, b, c, d, e, f, g, h

    def isaac(self):
        M = 0xFFFFFFFF
        self.cc = (self.cc + 1) & M
        self.bb = (self.bb + self.cc) & M
        for i in range(256):
            x = self.mm[i]
            r = i & 3
            if r == 0: self.aa ^= (self.aa << 13) & M
            elif r == 1: self.aa ^= (self.aa >> 6) & M
            elif r == 2: self.aa ^= (self.aa << 2) & M
            else: self.aa ^= (self.aa >> 16) & M
            self.aa = (self.mm[(i + 128) & 255] + self.aa) & M
            y = (self.mm[(x >> 2) & 255] + self.aa + self.bb) & M
            self.mm[i] = y
            self.bb = (self.mm[(y >> 10) & 255] + x) & M
            self.randrsl[i] = self.bb

    def _randinit(self):
        M = 0xFFFFFFFF
        a = b = c = d = e = f = g = h = 0x9e3779b9
        for _ in range(4):
            a, b, c, d, e, f, g, h = self._mix(a, b, c, d, e, f, g, h)
        for i in range(0, 256, 8):
            a=(a+self.randrsl[i+0])&M; b=(b+self.randrsl[i+1])&M; c=(c+self.randrsl[i+2])&M; d=(d+self.randrsl[i+3])&M
            e=(e+self.randrsl[i+4])&M; f=(f+self.randrsl[i+5])&M; g=(g+self.randrsl[i+6])&M; h=(h+self.randrsl[i+7])&M
            a, b, c, d, e, f, g, h = self._mix(a, b, c, d, e, f, g, h)
            self.mm[i:i+8] = [a, b, c, d, e, f, g, h]
        for i in range(0, 256, 8):
            a=(a+self.mm[i+0])&M; b=(b+self.mm[i+1])&M; c=(c+self.mm[i+2])&M; d=(d+self.mm[i+3])&M
            e=(e+self.mm[i+4])&M; f=(f+self.mm[i+5])&M; g=(g+self.mm[i+6])&M; h=(h+self.mm[i+7])&M
            a, b, c, d, e, f, g, h = self._mix(a, b, c, d, e, f, g, h)
            self.mm[i:i+8] = [a, b, c, d, e, f, g, h]
        self.isaac()

out = []

# RSA 512, 1024, 2048 keypairs
e_bytes = (65537).to_bytes(3, 'big')
out.append(fmt_bytes("rsa_exp_e", e_bytes))

for bits in (512, 1024, 2048):
    nbytes = bits // 8
    p = gen_prime(bits // 2, f"rsa{bits}_p")
    q = gen_prime(bits // 2, f"rsa{bits}_q")
    n = p * q
    phi = (p - 1) * (q - 1)
    d = pow(65537, -1, phi)
    m_bytes = hashlib.sha512(f"msg_{bits}".encode()).digest()
    m_padded = b"\x00" * (nbytes - len(m_bytes)) + m_bytes
    m = int.from_bytes(m_padded, 'big')
    c = pow(m, 65537, n)
    assert pow(c, d, n) == m
    out.append(fmt_bytes(f"rsa{bits}_n", n.to_bytes(nbytes, 'big')))
    out.append(fmt_bytes(f"rsa{bits}_d", d.to_bytes(nbytes, 'big')))
    out.append(fmt_bytes(f"rsa{bits}_m", m_padded))
    out.append(fmt_bytes(f"rsa{bits}_c", c.to_bytes(nbytes, 'big')))

# Even modulus (invalid)
even_n = bytearray(64)
even_n[0] = 0x80
even_n[63] = 0xFE
out.append(fmt_bytes("rsa_even_n", bytes(even_n)))

# Official Whirlpool ISO/IEC 10118-3 vectors
out.append(fmt_bytes("wp_exp_empty", bytes.fromhex("19FA61D75522A4669B44E39C1D2E1726C530232130D407F89AFEE0964997F7A73E83BE698B288FEBCF88E3E03C4F0757EA8964E59B63D93708B138CC42A66EB3")))
out.append(fmt_bytes("wp_exp_a",     bytes.fromhex("8ACA2602792AEC6F11A67206531FB7D7F0DFF59413145E6973C45001D0087B42D11BC645413AEFF63A42391A39145A591A92200D560195E53B478584FDAE231A")))
out.append(fmt_bytes("wp_exp_abc",   bytes.fromhex("4E2448A4C6F486BB16B6562C73B4020BF3043E3A731BCE721AE1B303D97E6D4C7181EEBDB6C57E277D0E34957114CBD6C797FC9D95D8B582D225292076D4EEF5")))

# XTEA official BE & LE vectors
out.append(fmt_bytes("xtea_key", bytes.fromhex("000102030405060708090a0b0c0d0e0f")))
out.append(fmt_bytes("xtea_pt",  bytes.fromhex("4142434445464748")))
out.append(fmt_bytes("xtea_ct_be", bytes.fromhex("497df3d072612cb5")))
out.append(fmt_bytes("xtea_ct_le", bytes.fromhex("cae7697e006ee921")))

# ISAAC zero-seed (block 1 + block 2 matching Bob Jenkins randvect.txt!) and non-zero seed
i0 = IsaacRef()
b1_first4 = i0.randrsl[:4]
i0.isaac()
b2_first4 = i0.randrsl[:4]
assert b2_first4[0] == 0xf650e4c8
out.append("isaac_zero_b1:\n\tdword " + ", ".join(f"0x{w:08x}" for w in b1_first4) + "\n")
out.append("isaac_zero_b2:\n\tdword " + ", ".join(f"0x{w:08x}" for w in b2_first4) + "\n")

seed_words = [0x12345678, 0x9abcdef0, 0x0fedcba9, 0x87654321]
isd = IsaacRef(seed_words)
out.append("isaac_seed:\n\tdword " + ", ".join(f"0x{w:08x}" for w in seed_words) + "\n")
out.append("isaac_seeded_exp:\n\tdword " + ", ".join(f"0x{w:08x}" for w in isd.randrsl[:4]) + "\n")
fill_exp = b"".join(struct.pack("<I", w) for w in isd.randrsl[4:8])[:13]
out.append(fmt_bytes("isaac_fill_exp", fill_exp))

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out))
PYEOF

echo "=== 6. Dual-Arch Runtime Verification (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/crypto/rsa.hydro" as rsa
import "std/crypto/whirlpool.hydro" as whirlpool
import "std/crypto/xtea.hydro" as xtea
import "std/crypto/isaac.hydro" as isaac

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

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

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2

		frame locals(rp: u8[56], wp_st: u8[152], ist: u8[2064], out_buf: u8[256], tmp_buf: u8[256]), align 16
			// ================================================================
			// 1. XTEA: BE official vector, LE official vector, multi-block, invalid len
			// ================================================================
			addr_stack @p0, frame.out_buf
			addr.near @p1, xtea_pt
			t0 = mem64[p1]
			mem64[p0] = t0

			addr.near @a0, xtea_key
			a1 = p0
			a2 = 8
			a3 = 0
			invoke xtea.encrypt_be
			if rv ~= 1 then
				a0 = 10
				invoke _exit_code
			end

			a0 = p0
			addr.near @a1, xtea_ct_be
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 11
				invoke _exit_code
			end

			addr.near @a0, xtea_key
			a1 = p0
			a2 = 8
			a3 = 32
			invoke xtea.decrypt_be
			if rv ~= 1 then
				a0 = 12
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, xtea_pt
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 13
				invoke _exit_code
			end

			// LE encrypt + verify + decrypt
			addr.near @a0, xtea_key
			a1 = p0
			a2 = 8
			a3 = 32
			invoke xtea.encrypt_le
			if rv ~= 1 then
				a0 = 14
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, xtea_ct_le
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 15
				invoke _exit_code
			end
			addr.near @a0, xtea_key
			a1 = p0
			a2 = 8
			a3 = 32
			invoke xtea.decrypt_le
			if rv ~= 1 then
				a0 = 16
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, xtea_pt
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 17
				invoke _exit_code
			end

			// Reject unaligned length (len = 7)
			addr.near @a0, xtea_key
			a1 = p0
			a2 = 7
			a3 = 32
			invoke xtea.encrypt_be
			if rv ~= 0 then
				a0 = 18
				invoke _exit_code
			end

			// ================================================================
			// 2. ISAAC: zero-seed block 1 + block 2 (randvect.txt) + seeded + fill_bytes
			// ================================================================
			addr_stack @p0, frame.ist
			a0 = p0
			a1 = 0
			a2 = 0
			invoke isaac.init

			// Check first 4 words of block 1
			addr.near @p1, isaac_zero_b1
			p2 = 0
			while p2 <u 4 do
				a0 = p0
				invoke isaac.next_u32
				t0 = mem32[p1 + p2 * 4]
				if rv ~= t0 then
					a0 = 20
					invoke _exit_code
				end
				p2 += 1
			end

			// Advance remaining 252 words of block 1
			p2 = 0
			while p2 <u 252 do
				a0 = p0
				invoke isaac.next_u32
				p2 += 1
			end

			// Check first 4 words of block 2 (Bob Jenkins randvect.txt: f650e4c8, ...)
			addr.near @p1, isaac_zero_b2
			p2 = 0
			while p2 <u 4 do
				a0 = p0
				invoke isaac.next_u32
				t0 = mem32[p1 + p2 * 4]
				if rv ~= t0 then
					a0 = 21
					invoke _exit_code
				end
				p2 += 1
			end

			// Non-zero seed + fill_bytes
			a0 = p0
			addr.near @a1, isaac_seed
			a2 = 4
			invoke isaac.init

			addr.near @p1, isaac_seeded_exp
			p2 = 0
			while p2 <u 4 do
				a0 = p0
				invoke isaac.next_u32
				t0 = mem32[p1 + p2 * 4]
				if rv ~= t0 then
					a0 = 22
					invoke _exit_code
				end
				p2 += 1
			end

			a0 = p0
			addr_stack @a1, frame.out_buf
			a2 = 13
			invoke isaac.fill_bytes

			addr_stack @a0, frame.out_buf
			addr.near @a1, isaac_fill_exp
			a2 = 13
			invoke _memeq
			if rv ~= 1 then
				a0 = 23
				invoke _exit_code
			end

			// ================================================================
			// 3. Whirlpool: "", "a", "abc", and streaming "a" + "bc"
			// ================================================================
			addr_stack @p0, frame.out_buf

			// ""
			addr.near @a0, str_abc
			a1 = 0
			a2 = p0
			invoke whirlpool.hash
			a0 = p0
			addr.near @a1, wp_exp_empty
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 30
				invoke _exit_code
			end

			// "a"
			addr.near @a0, str_abc
			a1 = 1
			a2 = p0
			invoke whirlpool.hash
			a0 = p0
			addr.near @a1, wp_exp_a
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 31
				invoke _exit_code
			end

			// "abc" one-shot
			addr.near @a0, str_abc
			a1 = 3
			a2 = p0
			invoke whirlpool.hash
			a0 = p0
			addr.near @a1, wp_exp_abc
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 32
				invoke _exit_code
			end

			// Streaming "a" + "bc"
			addr_stack @p1, frame.wp_st
			a0 = p1
			invoke whirlpool.init
			a0 = p1
			addr.near @a1, str_abc
			a2 = 1
			invoke whirlpool.update
			a0 = p1
			addr.near @a1, str_abc
			a1 += 1
			a2 = 2
			invoke whirlpool.update
			a0 = p1
			a1 = p0
			invoke whirlpool.finish

			a0 = p0
			addr.near @a1, wp_exp_abc
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 33
				invoke _exit_code
			end

			// ================================================================
			// 4. RSA modexp: 512-bit, 1024-bit, 2048-bit encrypt + private decrypt + error guards
			// ================================================================
			addr_stack @p0, frame.rp
			addr_stack @p1, frame.out_buf
			addr_stack @p2, frame.tmp_buf

			// --- RSA-512 encrypt: m^e mod n == c ---
			mem64[p0 + rsa.ModexpParams.out] = p1
			addr.near @t0, rsa512_m
			mem64[p0 + rsa.ModexpParams.base] = t0
			t0 = 64
			mem64[p0 + rsa.ModexpParams.base_len] = t0
			addr.near @t0, rsa_exp_e
			mem64[p0 + rsa.ModexpParams.exp] = t0
			t0 = 3
			mem64[p0 + rsa.ModexpParams.exp_len] = t0
			addr.near @t0, rsa512_n
			mem64[p0 + rsa.ModexpParams.mod_n] = t0
			t0 = 64
			mem64[p0 + rsa.ModexpParams.mod_len] = t0
			a0 = p0
			invoke rsa.modexp
			if rv ~= 1 then
				a0 = 40
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, rsa512_c
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 41
				invoke _exit_code
			end

			// --- RSA-512 private decrypt: c^d mod n == m ---
			mem64[p0 + rsa.ModexpParams.out] = p2
			mem64[p0 + rsa.ModexpParams.base] = p1
			addr.near @t0, rsa512_d
			mem64[p0 + rsa.ModexpParams.exp] = t0
			t0 = 64
			mem64[p0 + rsa.ModexpParams.exp_len] = t0
			a0 = p0
			invoke rsa.modexp
			if rv ~= 1 then
				a0 = 42
				invoke _exit_code
			end
			a0 = p2
			addr.near @a1, rsa512_m
			a2 = 64
			invoke _memeq
			if rv ~= 1 then
				a0 = 43
				invoke _exit_code
			end

			// --- RSA-1024 encrypt & private decrypt ---
			mem64[p0 + rsa.ModexpParams.out] = p1
			addr.near @t0, rsa1024_m
			mem64[p0 + rsa.ModexpParams.base] = t0
			t0 = 128
			mem64[p0 + rsa.ModexpParams.base_len] = t0
			addr.near @t0, rsa_exp_e
			mem64[p0 + rsa.ModexpParams.exp] = t0
			t0 = 3
			mem64[p0 + rsa.ModexpParams.exp_len] = t0
			addr.near @t0, rsa1024_n
			mem64[p0 + rsa.ModexpParams.mod_n] = t0
			t0 = 128
			mem64[p0 + rsa.ModexpParams.mod_len] = t0
			a0 = p0
			invoke rsa.modexp
			if rv ~= 1 then
				a0 = 44
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, rsa1024_c
			a2 = 128
			invoke _memeq
			if rv ~= 1 then
				a0 = 45
				invoke _exit_code
			end

			mem64[p0 + rsa.ModexpParams.out] = p2
			mem64[p0 + rsa.ModexpParams.base] = p1
			addr.near @t0, rsa1024_d
			mem64[p0 + rsa.ModexpParams.exp] = t0
			t0 = 128
			mem64[p0 + rsa.ModexpParams.exp_len] = t0
			a0 = p0
			invoke rsa.modexp
			if rv ~= 1 then
				a0 = 46
				invoke _exit_code
			end
			a0 = p2
			addr.near @a1, rsa1024_m
			a2 = 128
			invoke _memeq
			if rv ~= 1 then
				a0 = 47
				invoke _exit_code
			end

			// --- RSA-2048 encrypt & full 2048-bit private decrypt ---
			mem64[p0 + rsa.ModexpParams.out] = p1
			addr.near @t0, rsa2048_m
			mem64[p0 + rsa.ModexpParams.base] = t0
			t0 = 256
			mem64[p0 + rsa.ModexpParams.base_len] = t0
			addr.near @t0, rsa_exp_e
			mem64[p0 + rsa.ModexpParams.exp] = t0
			t0 = 3
			mem64[p0 + rsa.ModexpParams.exp_len] = t0
			addr.near @t0, rsa2048_n
			mem64[p0 + rsa.ModexpParams.mod_n] = t0
			t0 = 256
			mem64[p0 + rsa.ModexpParams.mod_len] = t0
			a0 = p0
			invoke rsa.modexp
			if rv ~= 1 then
				a0 = 48
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, rsa2048_c
			a2 = 256
			invoke _memeq
			if rv ~= 1 then
				a0 = 49
				invoke _exit_code
			end

			mem64[p0 + rsa.ModexpParams.out] = p2
			mem64[p0 + rsa.ModexpParams.base] = p1
			addr.near @t0, rsa2048_d
			mem64[p0 + rsa.ModexpParams.exp] = t0
			t0 = 256
			mem64[p0 + rsa.ModexpParams.exp_len] = t0
			a0 = p0
			invoke rsa.modexp
			if rv ~= 1 then
				a0 = 50
				invoke _exit_code
			end
			a0 = p2
			addr.near @a1, rsa2048_m
			a2 = 256
			invoke _memeq
			if rv ~= 1 then
				a0 = 51
				invoke _exit_code
			end

			// --- RSA negative tests: reject even modulus & out-of-range mod_len ---
			addr.near @t0, rsa_even_n
			mem64[p0 + rsa.ModexpParams.mod_n] = t0
			t0 = 64
			mem64[p0 + rsa.ModexpParams.mod_len] = t0
			a0 = p0
			invoke rsa.modexp
			if rv ~= 0 then
				a0 = 52
				invoke _exit_code
			end

			addr.near @t0, rsa512_n
			mem64[p0 + rsa.ModexpParams.mod_n] = t0
			t0 = 63
			mem64[p0 + rsa.ModexpParams.mod_len] = t0
			a0 = p0
			invoke rsa.modexp
			if rv ~= 0 then
				a0 = 53
				invoke _exit_code
			end

			t0 = 513
			mem64[p0 + rsa.ModexpParams.mod_len] = t0
			a0 = p0
			invoke rsa.modexp
			if rv ~= 0 then
				a0 = 54
				invoke _exit_code
			end

			// All checks passed!
			a0 = 0
			invoke _exit_code
		end
	end

str_abc:
	byte "abc"
EOF
cat "$TMP/vectors.inc" >> "$TMP/test_runtime.asm"
cat >> "$TMP/test_runtime.asm" <<'EOF'

emit whirlpool.rodata
emit rsa.text
emit whirlpool.text
emit xtea.text
emit isaac.text

_text_end:
align 4096
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime verification (RSA 512/1024/2048, Whirlpool ISO/NESSIE, XTEA BE/LE, ISAAC Jenkins)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime verification (RSA 512/1024/2048, Whirlpool ISO/NESSIE, XTEA BE/LE, ISAAC Jenkins)!"

echo "ALL TESTS PASSED: tests/test_std_crypto_ext.sh"
