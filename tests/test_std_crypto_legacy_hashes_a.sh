#!/usr/bin/env bash
# tests/test_std_crypto_legacy_hashes_a.sh — Dual-Arch Verification Suite for Legacy Hash Modules
# Modules: std/crypto/legacy/{md2,md4,md5,sha0,sha1,ntlm}.asm
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_legacy_hashes_a.XXXXXX 2>/dev/null || mktemp -d /tmp/test_legacy_hashes_a.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/crypto/legacy/md2.hydro
	std/crypto/legacy/md4.hydro
	std/crypto/legacy/md5.hydro
	std/crypto/legacy/sha0.hydro
	std/crypto/legacy/sha1.hydro
	std/crypto/legacy/ntlm.hydro
)

echo "=== 1. Zero-Byte-on-Import, Warning Banner & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/legacy/md2.hydro" as md2
import "std/crypto/legacy/md4.hydro" as md4
import "std/crypto/legacy/md5.hydro" as md5
import "std/crypto/legacy/sha0.hydro" as sha0
import "std/crypto/legacy/sha1.hydro" as sha1
import "std/crypto/legacy/ntlm.hydro" as ntlm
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
	if ! head -n 3 "$m" | grep -q 'WARNING: BROKEN / LEGACY CRYPTOGRAPHY'; then
		echo "FAIL: $m missing legacy warning banner"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains svc/syscall/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5 (violates pin-safety)"
		exit 1
	fi
done
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; warning banners & Layer 1 purity verified."

echo "=== 2. Direct Per-Module 4-ABI --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: all 6 modules passed direct 4-ABI check with 0 violated, 0 unproven, 0 findings."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 6 Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/crypto/legacy/md2.hydro" as md2
import "std/crypto/legacy/md4.hydro" as md4
import "std/crypto/legacy/md5.hydro" as md5
import "std/crypto/legacy/sha0.hydro" as sha0
import "std/crypto/legacy/sha1.hydro" as sha1
import "std/crypto/legacy/ntlm.hydro" as ntlm

org 0x400000

emit md2.text
emit md4.text
emit md5.text
emit sha0.text
emit sha1.text
emit ntlm.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: md2(6) + md4(5) + md5(6) + sha0(5) + sha1(6) + ntlm(3) = 31
if [ "$(printf '%s\n' "$check_out" | grep -c '31 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: expected '31 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 31/31 contracts PROVEN (124/124 across 4 targets) with 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 6 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/legacy/md2.hydro" as md2
import "std/crypto/legacy/md4.hydro" as md4
import "std/crypto/legacy/md5.hydro" as md5
import "std/crypto/legacy/sha0.hydro" as sha0
import "std/crypto/legacy/sha1.hydro" as sha1
import "std/crypto/legacy/ntlm.hydro" as ntlm

region text
export function check_md_ffi(
	c2: *md2.Md2Ctx,
	c4: *md4.Md4Ctx,
	c5: *md5.Md5Ctx,
	h5: *const md5.HmacParams,
	buf: *u8
): u32
	md2.init(c2)
	md2.update(c2, buf, 16)
	md2.finish(c2, buf)
	md2.hash(buf, 16, buf)

	md4.init(c4)
	md4.update(c4, buf, 16)
	md4.finish(c4, buf)
	md4.hash(buf, 16, buf)

	md5.init(c5)
	md5.update(c5, buf, 16)
	md5.finish(c5, buf)
	md5.hash(buf, 16, buf)
	md5.hmac(h5)
	return 0
end

export function check_sha_ntlm_ffi(
	s0: *sha0.Sha0Ctx,
	s1: *sha1.Sha1Ctx,
	h1: *const sha1.HmacParams,
	buf: *u8
): u32
	sha0.init(s0)
	sha0.update(s0, buf, 16)
	sha0.finish(s0, buf)
	sha0.hash(buf, 16, buf)

	sha1.init(s1)
	sha1.update(s1, buf, 16)
	sha1.finish(s1, buf)
	sha1.hash(buf, 16, buf)
	sha1.hmac(h1)

	ntlm.ntlm_hash(buf, 8, buf)
	ntlm.lm_hash(buf, 8, buf)
	return 0
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing all 6 modules returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Generating Official RFC/FIPS/NTLM/LM & Python hashlib Reference Vectors ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys, hashlib, hmac as py_hmac

def fmt_bytes(label, data: bytes) -> str:
    lines = [f"{label}:"]
    if len(data) == 0:
        lines.append("\tbyte 0")
    else:
        for i in range(0, len(data), 16):
            chunk = data[i:i+16]
            lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

out = []

# Shared 7 RFC 1319/1320/1321 test messages
rfc_msgs = [
    b"",
    b"a",
    b"abc",
    b"message digest",
    b"abcdefghijklmnopqrstuvwxyz",
    b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789",
    b"12345678901234567890123456789012345678901234567890123456789012345678901234567890",
]
for i, m in enumerate(rfc_msgs):
    out.append(fmt_bytes(f"rfc_msg_{i}", m))

# 1. RFC 1319 MD2 all 7 official vectors
md2_exp = [
    "8350e5a3e24c153df2275c9f80692773",
    "32ec01ec4a6dac72c0ab96fb34c0b5d1",
    "da853b0d3f88d99b30283a69e6ded6bb",
    "ab4f496bfb2a530b219ff33031fe06b0",
    "4e8ddff3650292ab5a4108c3aa47940b",
    "da33def2a42df13975352846c30338cd",
    "d5976f79d83d3a0dc9806c3c66f3efd8",
]
for i, h in enumerate(md2_exp):
    out.append(fmt_bytes(f"md2_exp_{i}", bytes.fromhex(h)))

# 2. RFC 1320 MD4 all 7 official vectors
md4_exp = [
    "31d6cfe0d16ae931b73c59d7e0c089c0",
    "bde52cb31de33e46245e05fbdbd6fb24",
    "a448017aaf21d8525fc10ae87aa6729d",
    "d9130a8164549fe818874806e1c7014b",
    "d79e1c308aa5bbcdeea8ed63df412da9",
    "043f8582f241db351ce627e153e7f0e4",
    "e33b4ddc9c38f2199c3e7b164fcc0536",
]
for i, h in enumerate(md4_exp):
    out.append(fmt_bytes(f"md4_exp_{i}", bytes.fromhex(h)))

# 3. RFC 1321 MD5 all 7 official vectors (cross-checked with Python hashlib.md5!)
md5_exp = [
    "d41d8cd98f00b204e9800998ecf8427e",
    "0cc175b9c0f1b6a831c399e269772661",
    "900150983cd24fb0d6963f7d28e17f72",
    "f96b697d7cb7938d525a2f31aaf161d0",
    "c3fcd3d76192e4007dfb496cca67e13b",
    "d174ab98d277d9f5a5611c2c9f419d9f",
    "57edf4a22be3c955ac49da2e2107b67a",
]
for i, (m, h) in enumerate(zip(rfc_msgs, md5_exp)):
    assert hashlib.md5(m).hexdigest() == h
    out.append(fmt_bytes(f"md5_exp_{i}", bytes.fromhex(h)))

# Multi-block Python hashlib cross-check payload (200 bytes)
big_msg = bytes((i * 37 + 13) & 0xff for i in range(200))
out.append(fmt_bytes("big_msg", big_msg))
out.append(fmt_bytes("md5_big_exp", hashlib.md5(big_msg).digest()))
out.append(fmt_bytes("sha1_big_exp", hashlib.sha1(big_msg).digest()))

# RFC 2202 HMAC-MD5 & HMAC-SHA1 vectors (Cases 1, 2, 3, 6)
hmac_cases = [
    (bytes([0x0b]*16), b"Hi There",
     "9294727a3638bb1c13f48ef8158bfc9d", None),
    (b"Jefe", b"what do ya want for nothing?",
     "750c783e6ab0b503eaa86e310a5db738", "effcdf6ae5eb2fa2d27416d5f184df9c259a7c79"),
    (bytes([0xaa]*16), bytes([0xdd]*50),
     "56be34521d144c88dbb8c733f0e8b3f6", None),
    (bytes([0xaa]*80), b"Test Using Larger Than Block-Size Key - Hash Key First",
     "6b1ab7fe4bd7bf8f0b62e6ce61b9d0cd", "aa4ae5e15272d00e95705637ce8a3b55ed402112"),
]
# SHA-1 RFC 2202 Case 1 (20-byte 0x0b key) & Case 3 (20-byte 0xaa key)
hmac_sha1_c1_key = bytes([0x0b]*20)
hmac_sha1_c1_exp = "b617318655057264e28bc0b6fb378c8ef146be00"
assert py_hmac.new(hmac_sha1_c1_key, b"Hi There", hashlib.sha1).hexdigest() == hmac_sha1_c1_exp
out.append(fmt_bytes("hmac_s1_k1", hmac_sha1_c1_key))
out.append(fmt_bytes("hmac_s1_e1", bytes.fromhex(hmac_sha1_c1_exp)))

hmac_sha1_c3_key = bytes([0xaa]*20)
hmac_sha1_c3_exp = "125d7342b9ac11cd91a39af48aa17b4f63f175d3"
assert py_hmac.new(hmac_sha1_c3_key, bytes([0xdd]*50), hashlib.sha1).hexdigest() == hmac_sha1_c3_exp
out.append(fmt_bytes("hmac_s1_k3", hmac_sha1_c3_key))
out.append(fmt_bytes("hmac_s1_e3", bytes.fromhex(hmac_sha1_c3_exp)))

for idx, (k, d, exp_m5, exp_s1) in enumerate(hmac_cases):
    assert py_hmac.new(k, d, hashlib.md5).hexdigest() == exp_m5
    out.append(fmt_bytes(f"hmac_k_{idx}", k))
    out.append(fmt_bytes(f"hmac_d_{idx}", d))
    out.append(fmt_bytes(f"hmac_m5_e_{idx}", bytes.fromhex(exp_m5)))
    if exp_s1 is not None:
        assert py_hmac.new(k, d, hashlib.sha1).hexdigest() == exp_s1
        out.append(fmt_bytes(f"hmac_s1_e_{idx}", bytes.fromhex(exp_s1)))

# 4. FIPS 180 SHA-0 & FIPS 180-1 SHA-1 official vectors
sha_msg_2 = b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
out.append(fmt_bytes("sha_msg_2", sha_msg_2))

sha0_exp = [
    "f96cea198ad1dd5617ac084a3d92c6107708c0ef",
    "0164b8a914cd2a5e74c4f7ff082c4d97f1edf880",
    "d2516ee1acfa5baf33dfc1c471e438449ef134c8",
]
for i, h in enumerate(sha0_exp):
    out.append(fmt_bytes(f"sha0_exp_{i}", bytes.fromhex(h)))

sha1_msgs = [b"", b"abc", sha_msg_2]
sha1_exp = [
    "da39a3ee5e6b4b0d3255bfef95601890afd80709",
    "a9993e364706816aba3e25717850c26c9cd0d89d",
    "84983e441c3bd26ebaae4aa1f95129e5e54670f1",
]
for i, (m, h) in enumerate(zip(sha1_msgs, sha1_exp)):
    assert hashlib.sha1(m).hexdigest() == h
    out.append(fmt_bytes(f"sha1_exp_{i}", bytes.fromhex(h)))

# 5. Official NTLM & LM test vectors
ntlm_cases = [
    ("empty",    b"",         "31d6cfe0d16ae931b73c59d7e0c089c0", "aad3b435b51404eeaad3b435b51404ee"),
    ("password", b"Password", "a4f49c406510bdcab6824ee7c30fd852", "e52cac67419a9a224a3b108f3fa6cb6d"),
    ("123456",   b"123456",   "32ed87bdb5fdc5e9cba88547376818d4", "44efce164ab921caaad3b435b51404ee"),
    ("admin",    b"admin",    "209c6174da490caeb422f3fa5a7ae634", "f0d412bd764ffe81aad3b435b51404ee"),
    ("secret01", b"SecREt01", "cd06ca7c7e10c99b1d33b7485a2ed808", "ff3750bcc2b22412c2265b23734e0dac"),
]
for name, pw, nt_hex, lm_hex in ntlm_cases:
    out.append(fmt_bytes(f"pw_{name}", pw))
    out.append(fmt_bytes(f"nt_{name}", bytes.fromhex(nt_hex)))
    out.append(fmt_bytes(f"lm_{name}", bytes.fromhex(lm_hex)))

# UTF-8 non-ASCII NTLM check: "café" (UTF-8: 63 61 66 c3 a9 -> UTF-16LE: 63 00 61 00 66 00 e9 00)
# MD4(b"c\x00a\x00f\x00\xe9\x00") computed via pure Python MD4 reference:
def py_md4(data: bytes) -> bytes:
    import struct
    ml = len(data) * 8
    data += b"\x80"
    while (len(data) % 64) != 56:
        data += b"\x00"
    data += struct.pack("<Q", ml)
    a, b, c, d = 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476
    def rol(x, s): return ((x << s) | (x >> (32 - s))) & 0xffffffff
    for off in range(0, len(data), 64):
        X = struct.unpack("<16I", data[off:off+64])
        aa, bb, cc, dd = a, b, c, d
        for i in range(16):
            s = [3, 7, 11, 19][i & 3]
            f = (b & c) | (~b & d)
            a = rol((a + f + X[i]) & 0xffffffff, s)
            a, b, c, d = d, a, b, c
        r2 = [0,4,8,12,1,5,9,13,2,6,10,14,3,7,11,15]
        for i in range(16):
            s = [3, 5, 9, 13][i & 3]
            g = (b & c) | (b & d) | (c & d)
            a = rol((a + g + X[r2[i]] + 0x5a827999) & 0xffffffff, s)
            a, b, c, d = d, a, b, c
        r3 = [0,8,4,12,2,10,6,14,1,9,5,13,3,11,7,15]
        for i in range(16):
            s = [3, 9, 11, 15][i & 3]
            h = b ^ c ^ d
            a = rol((a + h + X[r3[i]] + 0x6ed9eba1) & 0xffffffff, s)
            a, b, c, d = d, a, b, c
        a = (a + aa) & 0xffffffff
        b = (b + bb) & 0xffffffff
        c = (c + cc) & 0xffffffff
        d = (d + dd) & 0xffffffff
    return struct.pack("<4I", a, b, c, d)

# Cross-verify our py_md4 on "Password" UTF-16LE
assert py_md4("Password".encode("utf-16le")).hex() == "a4f49c406510bdcab6824ee7c30fd852"
pw_utf8 = "café".encode("utf-8")
out.append(fmt_bytes("pw_utf8", pw_utf8))
out.append(fmt_bytes("nt_utf8", py_md4("café".encode("utf-16le"))))

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out))
PYEOF

echo "=== 6. Dual-Arch Runtime Verification (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/crypto/legacy/md2.hydro" as md2
import "std/crypto/legacy/md4.hydro" as md4
import "std/crypto/legacy/md5.hydro" as md5
import "std/crypto/legacy/sha0.hydro" as sha0
import "std/crypto/legacy/sha1.hydro" as sha1
import "std/crypto/legacy/ntlm.hydro" as ntlm

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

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
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0
		let t0 @ abi.t0
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2

		frame locals(out_buf: u8[32], ctx_buf: u8[128], hp: md5.HmacParams), align 16
			addr_stack @p0, frame.out_buf
			addr_stack @p1, frame.ctx_buf
			addr_stack @p2, frame.hp

			// ================================================================
			// 1. RFC 1319 MD2 — all 7 official vectors + streaming update
			// ================================================================
			addr.near @a0, rfc_msg_0
			a1 = 0
			a2 = p0
			invoke md2.hash
			a0 = p0
			addr.near @a1, md2_exp_0
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 10
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_1
			a1 = 1
			a2 = p0
			invoke md2.hash
			a0 = p0
			addr.near @a1, md2_exp_1
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 11
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_2
			a1 = 3
			a2 = p0
			invoke md2.hash
			a0 = p0
			addr.near @a1, md2_exp_2
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 12
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_3
			a1 = 14
			a2 = p0
			invoke md2.hash
			a0 = p0
			addr.near @a1, md2_exp_3
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 13
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_4
			a1 = 26
			a2 = p0
			invoke md2.hash
			a0 = p0
			addr.near @a1, md2_exp_4
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 14
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_5
			a1 = 62
			a2 = p0
			invoke md2.hash
			a0 = p0
			addr.near @a1, md2_exp_5
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 15
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_6
			a1 = 80
			a2 = p0
			invoke md2.hash
			a0 = p0
			addr.near @a1, md2_exp_6
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 16
				invoke _exit_code
			end

			// MD2 streaming (split 62-byte msg as 7 + 19 + 36)
			a0 = p1
			invoke md2.init
			a0 = p1
			addr.near @a1, rfc_msg_5
			a2 = 7
			invoke md2.update
			a0 = p1
			addr.near @a1, rfc_msg_5
			a1 += 7
			a2 = 19
			invoke md2.update
			a0 = p1
			addr.near @a1, rfc_msg_5
			a1 += 26
			a2 = 36
			invoke md2.update
			a0 = p1
			a1 = p0
			invoke md2.finish
			a0 = p0
			addr.near @a1, md2_exp_5
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 17
				invoke _exit_code
			end

			// ================================================================
			// 2. RFC 1320 MD4 — all 7 official vectors + streaming update
			// ================================================================
			addr.near @a0, rfc_msg_0
			a1 = 0
			a2 = p0
			invoke md4.hash
			a0 = p0
			addr.near @a1, md4_exp_0
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 20
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_1
			a1 = 1
			a2 = p0
			invoke md4.hash
			a0 = p0
			addr.near @a1, md4_exp_1
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 21
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_2
			a1 = 3
			a2 = p0
			invoke md4.hash
			a0 = p0
			addr.near @a1, md4_exp_2
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 22
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_3
			a1 = 14
			a2 = p0
			invoke md4.hash
			a0 = p0
			addr.near @a1, md4_exp_3
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 23
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_4
			a1 = 26
			a2 = p0
			invoke md4.hash
			a0 = p0
			addr.near @a1, md4_exp_4
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 24
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_5
			a1 = 62
			a2 = p0
			invoke md4.hash
			a0 = p0
			addr.near @a1, md4_exp_5
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 25
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_6
			a1 = 80
			a2 = p0
			invoke md4.hash
			a0 = p0
			addr.near @a1, md4_exp_6
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 26
				invoke _exit_code
			end

			// MD4 streaming (split 80-byte msg as 13 + 67)
			a0 = p1
			invoke md4.init
			a0 = p1
			addr.near @a1, rfc_msg_6
			a2 = 13
			invoke md4.update
			a0 = p1
			addr.near @a1, rfc_msg_6
			a1 += 13
			a2 = 67
			invoke md4.update
			a0 = p1
			a1 = p0
			invoke md4.finish
			a0 = p0
			addr.near @a1, md4_exp_6
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 27
				invoke _exit_code
			end

			// ================================================================
			// 3. RFC 1321 MD5 — all 7 vectors + Python cross-check + RFC 2202 HMAC-MD5
			// ================================================================
			addr.near @a0, rfc_msg_0
			a1 = 0
			a2 = p0
			invoke md5.hash
			a0 = p0
			addr.near @a1, md5_exp_0
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 30
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_1
			a1 = 1
			a2 = p0
			invoke md5.hash
			a0 = p0
			addr.near @a1, md5_exp_1
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 31
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_2
			a1 = 3
			a2 = p0
			invoke md5.hash
			a0 = p0
			addr.near @a1, md5_exp_2
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 32
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_3
			a1 = 14
			a2 = p0
			invoke md5.hash
			a0 = p0
			addr.near @a1, md5_exp_3
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 33
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_4
			a1 = 26
			a2 = p0
			invoke md5.hash
			a0 = p0
			addr.near @a1, md5_exp_4
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 34
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_5
			a1 = 62
			a2 = p0
			invoke md5.hash
			a0 = p0
			addr.near @a1, md5_exp_5
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 35
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_6
			a1 = 80
			a2 = p0
			invoke md5.hash
			a0 = p0
			addr.near @a1, md5_exp_6
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 36
				invoke _exit_code
			end

			addr.near @a0, big_msg
			a1 = 200
			a2 = p0
			invoke md5.hash
			a0 = p0
			addr.near @a1, md5_big_exp
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 37
				invoke _exit_code
			end

			// RFC 2202 HMAC-MD5 Case 1
			addr.near @t0, hmac_k_0
			mem64[p2 + md5.HmacParams.key] = t0
			t0 = 16
			mem64[p2 + md5.HmacParams.key_len] = t0
			addr.near @t0, hmac_d_0
			mem64[p2 + md5.HmacParams.msg] = t0
			t0 = 8
			mem64[p2 + md5.HmacParams.msg_len] = t0
			mem64[p2 + md5.HmacParams.out] = p0
			a0 = p2
			invoke md5.hmac
			a0 = p0
			addr.near @a1, hmac_m5_e_0
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 38
				invoke _exit_code
			end

			// RFC 2202 HMAC-MD5 Case 2 ("Jefe")
			addr.near @t0, hmac_k_1
			mem64[p2 + md5.HmacParams.key] = t0
			t0 = 4
			mem64[p2 + md5.HmacParams.key_len] = t0
			addr.near @t0, hmac_d_1
			mem64[p2 + md5.HmacParams.msg] = t0
			t0 = 28
			mem64[p2 + md5.HmacParams.msg_len] = t0
			mem64[p2 + md5.HmacParams.out] = p0
			a0 = p2
			invoke md5.hmac
			a0 = p0
			addr.near @a1, hmac_m5_e_1
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 39
				invoke _exit_code
			end

			// RFC 2202 HMAC-MD5 Case 3
			addr.near @t0, hmac_k_2
			mem64[p2 + md5.HmacParams.key] = t0
			t0 = 16
			mem64[p2 + md5.HmacParams.key_len] = t0
			addr.near @t0, hmac_d_2
			mem64[p2 + md5.HmacParams.msg] = t0
			t0 = 50
			mem64[p2 + md5.HmacParams.msg_len] = t0
			mem64[p2 + md5.HmacParams.out] = p0
			a0 = p2
			invoke md5.hmac
			a0 = p0
			addr.near @a1, hmac_m5_e_2
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 40
				invoke _exit_code
			end

			// RFC 2202 HMAC-MD5 Case 6 (80-byte key > 64)
			addr.near @t0, hmac_k_3
			mem64[p2 + md5.HmacParams.key] = t0
			t0 = 80
			mem64[p2 + md5.HmacParams.key_len] = t0
			addr.near @t0, hmac_d_3
			mem64[p2 + md5.HmacParams.msg] = t0
			t0 = 54
			mem64[p2 + md5.HmacParams.msg_len] = t0
			mem64[p2 + md5.HmacParams.out] = p0
			a0 = p2
			invoke md5.hmac
			a0 = p0
			addr.near @a1, hmac_m5_e_3
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 41
				invoke _exit_code
			end

			// ================================================================
			// 4. FIPS 180 SHA-0 — official vectors + streaming
			// ================================================================
			addr.near @a0, rfc_msg_0
			a1 = 0
			a2 = p0
			invoke sha0.hash
			a0 = p0
			addr.near @a1, sha0_exp_0
			a2 = 20
			invoke _memeq
			if rv ~= 1 then
				a0 = 50
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_2
			a1 = 3
			a2 = p0
			invoke sha0.hash
			a0 = p0
			addr.near @a1, sha0_exp_1
			a2 = 20
			invoke _memeq
			if rv ~= 1 then
				a0 = 51
				invoke _exit_code
			end

			addr.near @a0, sha_msg_2
			a1 = 56
			a2 = p0
			invoke sha0.hash
			a0 = p0
			addr.near @a1, sha0_exp_2
			a2 = 20
			invoke _memeq
			if rv ~= 1 then
				a0 = 52
				invoke _exit_code
			end

			// SHA-0 streaming
			a0 = p1
			invoke sha0.init
			a0 = p1
			addr.near @a1, sha_msg_2
			a2 = 21
			invoke sha0.update
			a0 = p1
			addr.near @a1, sha_msg_2
			a1 += 21
			a2 = 35
			invoke sha0.update
			a0 = p1
			a1 = p0
			invoke sha0.finish
			a0 = p0
			addr.near @a1, sha0_exp_2
			a2 = 20
			invoke _memeq
			if rv ~= 1 then
				a0 = 53
				invoke _exit_code
			end

			// ================================================================
			// 5. FIPS 180-1 SHA-1 + Python cross-check + RFC 2202 HMAC-SHA1
			// ================================================================
			addr.near @a0, rfc_msg_0
			a1 = 0
			a2 = p0
			invoke sha1.hash
			a0 = p0
			addr.near @a1, sha1_exp_0
			a2 = 20
			invoke _memeq
			if rv ~= 1 then
				a0 = 60
				invoke _exit_code
			end

			addr.near @a0, rfc_msg_2
			a1 = 3
			a2 = p0
			invoke sha1.hash
			a0 = p0
			addr.near @a1, sha1_exp_1
			a2 = 20
			invoke _memeq
			if rv ~= 1 then
				a0 = 61
				invoke _exit_code
			end

			addr.near @a0, sha_msg_2
			a1 = 56
			a2 = p0
			invoke sha1.hash
			a0 = p0
			addr.near @a1, sha1_exp_2
			a2 = 20
			invoke _memeq
			if rv ~= 1 then
				a0 = 62
				invoke _exit_code
			end

			addr.near @a0, big_msg
			a1 = 200
			a2 = p0
			invoke sha1.hash
			a0 = p0
			addr.near @a1, sha1_big_exp
			a2 = 20
			invoke _memeq
			if rv ~= 1 then
				a0 = 63
				invoke _exit_code
			end

			// RFC 2202 HMAC-SHA1 Case 1
			addr.near @t0, hmac_s1_k1
			mem64[p2 + sha1.HmacParams.key] = t0
			t0 = 20
			mem64[p2 + sha1.HmacParams.key_len] = t0
			addr.near @t0, hmac_d_0
			mem64[p2 + sha1.HmacParams.msg] = t0
			t0 = 8
			mem64[p2 + sha1.HmacParams.msg_len] = t0
			mem64[p2 + sha1.HmacParams.out] = p0
			a0 = p2
			invoke sha1.hmac
			a0 = p0
			addr.near @a1, hmac_s1_e1
			a2 = 20
			invoke _memeq
			if rv ~= 1 then
				a0 = 64
				invoke _exit_code
			end

			// RFC 2202 HMAC-SHA1 Case 2 ("Jefe")
			addr.near @t0, hmac_k_1
			mem64[p2 + sha1.HmacParams.key] = t0
			t0 = 4
			mem64[p2 + sha1.HmacParams.key_len] = t0
			addr.near @t0, hmac_d_1
			mem64[p2 + sha1.HmacParams.msg] = t0
			t0 = 28
			mem64[p2 + sha1.HmacParams.msg_len] = t0
			mem64[p2 + sha1.HmacParams.out] = p0
			a0 = p2
			invoke sha1.hmac
			a0 = p0
			addr.near @a1, hmac_s1_e_1
			a2 = 20
			invoke _memeq
			if rv ~= 1 then
				a0 = 65
				invoke _exit_code
			end

			// RFC 2202 HMAC-SHA1 Case 3
			addr.near @t0, hmac_s1_k3
			mem64[p2 + sha1.HmacParams.key] = t0
			t0 = 20
			mem64[p2 + sha1.HmacParams.key_len] = t0
			addr.near @t0, hmac_d_2
			mem64[p2 + sha1.HmacParams.msg] = t0
			t0 = 50
			mem64[p2 + sha1.HmacParams.msg_len] = t0
			mem64[p2 + sha1.HmacParams.out] = p0
			a0 = p2
			invoke sha1.hmac
			a0 = p0
			addr.near @a1, hmac_s1_e3
			a2 = 20
			invoke _memeq
			if rv ~= 1 then
				a0 = 66
				invoke _exit_code
			end

			// RFC 2202 HMAC-SHA1 Case 6 (80-byte key > 64)
			addr.near @t0, hmac_k_3
			mem64[p2 + sha1.HmacParams.key] = t0
			t0 = 80
			mem64[p2 + sha1.HmacParams.key_len] = t0
			addr.near @t0, hmac_d_3
			mem64[p2 + sha1.HmacParams.msg] = t0
			t0 = 54
			mem64[p2 + sha1.HmacParams.msg_len] = t0
			mem64[p2 + sha1.HmacParams.out] = p0
			a0 = p2
			invoke sha1.hmac
			a0 = p0
			addr.near @a1, hmac_s1_e_3
			a2 = 20
			invoke _memeq
			if rv ~= 1 then
				a0 = 67
				invoke _exit_code
			end

			// ================================================================
			// 6. NTLM & LM — official test vectors + UTF-8 non-ASCII NTLM
			// ================================================================
			addr.near @a0, pw_empty
			a1 = 0
			a2 = p0
			invoke ntlm.ntlm_hash
			a0 = p0
			addr.near @a1, nt_empty
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 70
				invoke _exit_code
			end

			addr.near @a0, pw_empty
			a1 = 0
			a2 = p0
			invoke ntlm.lm_hash
			a0 = p0
			addr.near @a1, lm_empty
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 71
				invoke _exit_code
			end

			addr.near @a0, pw_password
			a1 = 8
			a2 = p0
			invoke ntlm.ntlm_hash
			a0 = p0
			addr.near @a1, nt_password
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 72
				invoke _exit_code
			end

			addr.near @a0, pw_password
			a1 = 8
			a2 = p0
			invoke ntlm.lm_hash
			a0 = p0
			addr.near @a1, lm_password
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 73
				invoke _exit_code
			end

			addr.near @a0, pw_123456
			a1 = 6
			a2 = p0
			invoke ntlm.ntlm_hash
			a0 = p0
			addr.near @a1, nt_123456
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 74
				invoke _exit_code
			end

			addr.near @a0, pw_123456
			a1 = 6
			a2 = p0
			invoke ntlm.lm_hash
			a0 = p0
			addr.near @a1, lm_123456
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 75
				invoke _exit_code
			end

			addr.near @a0, pw_admin
			a1 = 5
			a2 = p0
			invoke ntlm.ntlm_hash
			a0 = p0
			addr.near @a1, nt_admin
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 76
				invoke _exit_code
			end

			addr.near @a0, pw_admin
			a1 = 5
			a2 = p0
			invoke ntlm.lm_hash
			a0 = p0
			addr.near @a1, lm_admin
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 77
				invoke _exit_code
			end

			addr.near @a0, pw_secret01
			a1 = 8
			a2 = p0
			invoke ntlm.ntlm_hash
			a0 = p0
			addr.near @a1, nt_secret01
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 78
				invoke _exit_code
			end

			addr.near @a0, pw_secret01
			a1 = 8
			a2 = p0
			invoke ntlm.lm_hash
			a0 = p0
			addr.near @a1, lm_secret01
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 79
				invoke _exit_code
			end

			// UTF-8 "café" (5 UTF-8 bytes -> 4 UTF-16LE code units)
			addr.near @a0, pw_utf8
			a1 = 5
			a2 = p0
			invoke ntlm.ntlm_hash
			a0 = p0
			addr.near @a1, nt_utf8
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 80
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

emit md2.text
emit md4.text
emit md5.text
emit sha0.text
emit sha1.text
emit ntlm.text

_text_end:
align 4096
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime verification (MD2, MD4, MD5+HMAC, SHA-0, SHA-1+HMAC, NTLM+LM)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime verification (MD2, MD4, MD5+HMAC, SHA-0, SHA-1+HMAC, NTLM+LM)!"

echo "ALL TESTS PASSED: tests/test_std_crypto_legacy_hashes_a.sh"
