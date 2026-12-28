#!/usr/bin/env bash
# tests/test_std_crypto_legacy_ciphers_a.sh — Dual-Arch Verification Suite for Legacy Symmetric Ciphers
# Modules: std/crypto/legacy/{des,rc4,rc2,rc5,rc6,blowfish}.asm
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_legacy_ciphers_a.XXXXXX 2>/dev/null || mktemp -d /tmp/test_legacy_ciphers_a.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/crypto/legacy/des.hydro
	std/crypto/legacy/rc4.hydro
	std/crypto/legacy/rc2.hydro
	std/crypto/legacy/rc5.hydro
	std/crypto/legacy/rc6.hydro
	std/crypto/legacy/blowfish.hydro
)

echo "=== 1. Zero-Byte-on-Import, Warning Banner & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/legacy/des.hydro" as des
import "std/crypto/legacy/rc4.hydro" as rc4
import "std/crypto/legacy/rc2.hydro" as rc2
import "std/crypto/legacy/rc5.hydro" as rc5
import "std/crypto/legacy/rc6.hydro" as rc6
import "std/crypto/legacy/blowfish.hydro" as blowfish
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

import "std/crypto/legacy/des.hydro" as des
import "std/crypto/legacy/rc4.hydro" as rc4
import "std/crypto/legacy/rc2.hydro" as rc2
import "std/crypto/legacy/rc5.hydro" as rc5
import "std/crypto/legacy/rc6.hydro" as rc6
import "std/crypto/legacy/blowfish.hydro" as blowfish

org 0x400000

emit des.rodata
emit rc2.rodata
emit rc5.rodata
emit rc6.rodata
emit blowfish.rodata

emit des.text
emit rc4.text
emit rc2.text
emit rc5.text
emit rc6.text
emit blowfish.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: des(20) + rc4(15) + rc2(4) + rc5(4) + rc6(5) + blowfish(10) = 58
if [ "$(printf '%s\n' "$check_out" | grep -c '58 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: expected '58 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 58/58 contracts PROVEN (232/232 across 4 targets) with 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 6 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/legacy/des.hydro" as des
import "std/crypto/legacy/rc4.hydro" as rc4
import "std/crypto/legacy/rc2.hydro" as rc2
import "std/crypto/legacy/rc5.hydro" as rc5
import "std/crypto/legacy/rc6.hydro" as rc6
import "std/crypto/legacy/blowfish.hydro" as blowfish

region text
export function check_des_ffi(
	dk: *des.DesKey,
	tk: *des.TripleDesKey,
	xk: *des.DesxKey,
	cp: *const des.DesCbcParams,
	buf: *u8
): bool
	des.init(dk, buf)
	local w: bool = des.is_weak_key(buf)
	des.encrypt_block(dk, buf, buf)
	des.decrypt_block(dk, buf, buf)
	local c1: bool = des.cbc_encrypt(cp)
	local c2: bool = des.cbc_decrypt(cp)
	des.init_3des(tk, buf)
	des.encrypt_block_3des(tk, buf, buf)
	des.decrypt_block_3des(tk, buf, buf)
	local c3: bool = des.cbc_encrypt_3des(cp)
	local c4: bool = des.cbc_decrypt_3des(cp)
	des.init_desx(xk, buf)
	des.encrypt_block_desx(xk, buf, buf)
	des.decrypt_block_desx(xk, buf, buf)
	return w
end

export function check_rc4_ffi(
	r4: *rc4.Rc4State,
	sp: *rc4.SpritzState,
	buf: *u8
): bool
	local ok4: bool = rc4.init(r4, buf, 8)
	rc4.drop(r4, 768)
	rc4.xor(r4, buf, buf, 16)
	rc4.spritz_init(sp)
	rc4.spritz_absorb(sp, buf, 3)
	rc4.spritz_squeeze(sp, buf, 8)
	rc4.spritz_hash(buf, 3, buf, 32)
	return ok4
end

export function check_rc_bf_ffi(
	k2: *rc2.Rc2Key,
	k5: *rc5.Rc5Key,
	k6: *rc6.Rc6Key,
	kb: *blowfish.BlowfishKey,
	buf: *u8
): bool
	local ok2: bool = rc2.init(k2, buf, 8, 64)
	rc2.encrypt_block(k2, buf, buf)
	rc2.decrypt_block(k2, buf, buf)

	local ok5: bool = rc5.init(k5, buf, 16, 12)
	rc5.encrypt_block(k5, buf, buf)
	rc5.decrypt_block(k5, buf, buf)

	local ok6: bool = rc6.init(k6, buf, 16)
	rc6.encrypt_block(k6, buf, buf)
	rc6.decrypt_block(k6, buf, buf)

	local okb: bool = blowfish.init(kb, buf, 8)
	blowfish.encrypt_block(kb, buf, buf)
	blowfish.decrypt_block(kb, buf, buf)
	blowfish.eks_init(kb, buf, 8, buf)
	blowfish.eks_expand_key(kb, buf, 8)
	return okb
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

echo "=== 5. Generating Official Test Vectors & OpenSSL 3DES-CBC Cross-Check ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys, subprocess

def fmt_bytes(label, data: bytes) -> str:
    lines = [f"{label}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

out = []

# 1. DES, 3DES-CBC (live OpenSSL), DESX, Weak Keys
out.append(fmt_bytes("des_k1", bytes.fromhex("133457799bbcdff1")))
out.append(fmt_bytes("des_pt1", bytes.fromhex("0123456789abcdef")))
out.append(fmt_bytes("des_ct1", bytes.fromhex("85e813540f0ab405")))

out.append(fmt_bytes("des_k2", bytes.fromhex("0101010101010101")))
out.append(fmt_bytes("des_pt2", bytes.fromhex("95f8a5e5dd31d900")))
out.append(fmt_bytes("des_ct2", bytes.fromhex("8000000000000000")))

out.append(fmt_bytes("des_weak_1", bytes.fromhex("0101010101010101")))
out.append(fmt_bytes("des_weak_2", bytes.fromhex("fefefefefefefefe")))
out.append(fmt_bytes("des_semi_1", bytes.fromhex("01fe01fe01fe01fe")))
out.append(fmt_bytes("des_semi_2", bytes.fromhex("1fe01fe00ef10ef1")))

# Live OpenSSL 3DES-EDE3-CBC cross-check (24 bytes = 3 blocks)
tdes_key_hex = "0123456789abcdef23456789abcdef01456789abcdef0123"
tdes_iv_hex = "0011223344556677"
tdes_pt = b"The quick brown fox jump"  # 24 bytes
proc = subprocess.run(
    ["openssl", "enc", "-des-ede3-cbc", "-K", tdes_key_hex, "-iv", tdes_iv_hex, "-nopad"],
    input=tdes_pt, capture_output=True, check=True
)
tdes_ct = proc.stdout
assert len(tdes_ct) == 24
out.append(fmt_bytes("tdes_key", bytes.fromhex(tdes_key_hex)))
out.append(fmt_bytes("tdes_iv", bytes.fromhex(tdes_iv_hex)))
out.append(fmt_bytes("tdes_pt", tdes_pt))
out.append(fmt_bytes("tdes_ct", tdes_ct))

# DESX key24: K || K1 || K2
out.append(fmt_bytes("desx_key", bytes.fromhex("133457799bbcdff100112233445566778899aabbccddeeff")))

# 2. RC4 (RFC 6229 + classic) & Spritz (Rivest & Schuldt 2014)
out.append(fmt_bytes("rc4_k1", b"Key"))
out.append(fmt_bytes("rc4_pt1", b"Plaintext"))
out.append(fmt_bytes("rc4_ct1", bytes.fromhex("bbf316e8d940af0ad3")))

out.append(fmt_bytes("rc4_k2", b"Wiki"))
out.append(fmt_bytes("rc4_pt2", b"pedia"))
out.append(fmt_bytes("rc4_ct2", bytes.fromhex("1021bf0420")))

out.append(fmt_bytes("rc4_k3", b"Secret"))
out.append(fmt_bytes("rc4_pt3", b"Attack at dawn"))
out.append(fmt_bytes("rc4_ct3", bytes.fromhex("45a01f645fc35b383552544b9bf5")))

# RFC 6229 40-bit key 0102030405: verify offset 0 and offset 768 in Python
def py_rc4_stream(key: bytes, n: int) -> bytes:
    S = list(range(256))
    j = 0
    for i in range(256):
        j = (j + S[i] + key[i % len(key)]) & 0xff
        S[i], S[j] = S[j], S[i]
    i = j = 0
    res = bytearray()
    for _ in range(n):
        i = (i + 1) & 0xff
        j = (j + S[i]) & 0xff
        S[i], S[j] = S[j], S[i]
        res.append(S[(S[i] + S[j]) & 0xff])
    return bytes(res)

rfc6229_k = bytes.fromhex("0102030405")
rfc6229_ks = py_rc4_stream(rfc6229_k, 784)
assert rfc6229_ks[:16].hex() == "b2396305f03dc027ccc3524a0a1118a8"
assert rfc6229_ks[768:784].hex() == "eb62638d4f0ba1fe9fca20e05bf8ff2b"
out.append(fmt_bytes("rc4_rfc_k", rfc6229_k))
out.append(fmt_bytes("rc4_zeros16", bytes(16)))
out.append(fmt_bytes("rc4_rfc_off0", rfc6229_ks[:16]))
out.append(fmt_bytes("rc4_rfc_off768", rfc6229_ks[768:784]))

# Spritz Rivest & Schuldt 2014 Appendix E official vectors
out.append(fmt_bytes("sp_in_abc", b"ABC"))
out.append(fmt_bytes("sp_out_abc", bytes.fromhex("779a8e01f9e9cbc0")))
out.append(fmt_bytes("sp_hash_abc", bytes.fromhex("028fa2b48b934a18")))

out.append(fmt_bytes("sp_in_spam", b"spam"))
out.append(fmt_bytes("sp_out_spam", bytes.fromhex("f0609a1df143cebf")))
out.append(fmt_bytes("sp_hash_spam", bytes.fromhex("acbba0813f300d3a")))

out.append(fmt_bytes("sp_in_arcfour", b"arcfour"))
out.append(fmt_bytes("sp_out_arcfour", bytes.fromhex("1afa8b5ee337dbc7")))
out.append(fmt_bytes("sp_hash_arcfour", bytes.fromhex("ff8cf268094c87b9")))

# 3. RFC 2268 Section 6 RC2 official vectors
out.append(fmt_bytes("rc2_k1", bytes.fromhex("0000000000000000")))
out.append(fmt_bytes("rc2_pt1", bytes.fromhex("0000000000000000")))
out.append(fmt_bytes("rc2_ct1", bytes.fromhex("ebb773f993278eff")))

out.append(fmt_bytes("rc2_k2", bytes.fromhex("ffffffffffffffff")))
out.append(fmt_bytes("rc2_pt2", bytes.fromhex("ffffffffffffffff")))
out.append(fmt_bytes("rc2_ct2", bytes.fromhex("278b27e42e2f0d49")))

out.append(fmt_bytes("rc2_k3", bytes.fromhex("3000000000000000")))
out.append(fmt_bytes("rc2_pt3", bytes.fromhex("1000000000000001")))
out.append(fmt_bytes("rc2_ct3", bytes.fromhex("30649edf9be7d2c2")))

out.append(fmt_bytes("rc2_k4", bytes.fromhex("88bca90e90875a7f0f79c384627bafb2")))
out.append(fmt_bytes("rc2_ct4_64", bytes.fromhex("1a807d272bbe5db1")))
out.append(fmt_bytes("rc2_ct4_128", bytes.fromhex("2269552ab0f85ca6")))

out.append(fmt_bytes("rc2_k5", bytes.fromhex("88bca90e90875a7f0f79c384627bafb216f80a6f85920584c42fceb0be255daf1e")))
out.append(fmt_bytes("rc2_ct5_129", bytes.fromhex("5b78d3a43dfff1f1")))

# 4. RFC 2040 / Rivest RC5-32/12/16 official vectors
out.append(fmt_bytes("rc5_k1", bytes.fromhex("00000000000000000000000000000000")))
out.append(fmt_bytes("rc5_pt1", bytes.fromhex("0000000000000000")))
out.append(fmt_bytes("rc5_ct1", bytes.fromhex("21a5dbee154b8f6d")))

out.append(fmt_bytes("rc5_k2", bytes.fromhex("915f4619be41b2516355a50110a9ce91")))
out.append(fmt_bytes("rc5_ct2", bytes.fromhex("f7c013ac5b2b8952")))

out.append(fmt_bytes("rc5_k3", bytes.fromhex("783348e75aeb0f2fd7b169bb8dc16787")))
out.append(fmt_bytes("rc5_ct3", bytes.fromhex("2f42b3b70369fc92")))

# 5. RC6-32/20 AES submission official vectors (128, 192, 256-bit keys)
out.append(fmt_bytes("rc6_pt", bytes.fromhex("02132435465768798a9bacbdcedfe0f1")))
out.append(fmt_bytes("rc6_k128", bytes.fromhex("0123456789abcdef0112233445566778")))
out.append(fmt_bytes("rc6_ct128", bytes.fromhex("524e192f4715c6231f51f6367ea43f18")))

out.append(fmt_bytes("rc6_k192", bytes.fromhex("0123456789abcdef0112233445566778899aabbccddeeff0")))
out.append(fmt_bytes("rc6_ct192", bytes.fromhex("688329d019e505041e52e92af95291d4")))

out.append(fmt_bytes("rc6_k256", bytes.fromhex("0123456789abcdef0112233445566778899aabbccddeeff01032547698badcfe")))
out.append(fmt_bytes("rc6_ct256", bytes.fromhex("c8241816f0d7e48920ad16a1674e5d48")))

# 6. Schneier Blowfish official test vectors + Eksblowfish salt
out.append(fmt_bytes("bf_k1", bytes.fromhex("0000000000000000")))
out.append(fmt_bytes("bf_pt1", bytes.fromhex("0000000000000000")))
out.append(fmt_bytes("bf_ct1", bytes.fromhex("4ef997456198dd78")))

out.append(fmt_bytes("bf_k2", bytes.fromhex("ffffffffffffffff")))
out.append(fmt_bytes("bf_pt2", bytes.fromhex("ffffffffffffffff")))
out.append(fmt_bytes("bf_ct2", bytes.fromhex("51866fd5b85ecb8a")))

out.append(fmt_bytes("bf_k3", bytes.fromhex("0123456789abcdef")))
out.append(fmt_bytes("bf_pt3", bytes.fromhex("1111111111111111")))
out.append(fmt_bytes("bf_ct3", bytes.fromhex("61f9c3802281b096")))

out.append(fmt_bytes("bf_k4", bytes.fromhex("f0e1d2c3b4a59687")))
out.append(fmt_bytes("bf_pt4", bytes.fromhex("fedcba9876543210")))
out.append(fmt_bytes("bf_ct4", bytes.fromhex("e87a244e2cc85e82")))

out.append(fmt_bytes("bf_salt16", bytes.fromhex("00112233445566778899aabbccddeeff")))

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out))
PYEOF

echo "=== 6. Dual-Arch Runtime Verification (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/crypto/legacy/des.hydro" as des
import "std/crypto/legacy/rc4.hydro" as rc4
import "std/crypto/legacy/rc2.hydro" as rc2
import "std/crypto/legacy/rc5.hydro" as rc5
import "std/crypto/legacy/rc6.hydro" as rc6
import "std/crypto/legacy/blowfish.hydro" as blowfish

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_key_buf + 8192)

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
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let t0 @ abi.t0
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3

		frame locals(out_buf: u8[64], dec_buf: u8[64], iv_buf: u8[16], cbc_p: des.DesCbcParams), align 16
			addr_stack @p0, frame.out_buf
			addr_stack @p1, frame.dec_buf
			addr.near @p2, _key_buf
			addr_stack @p3, frame.cbc_p

			// ================================================================
			// 1. DES, Weak Keys, 3DES-CBC (OpenSSL cross-check), DESX
			// ================================================================
			a0 = p2
			addr.near @a1, des_k1
			invoke des.init

			a0 = p2
			addr.near @a1, des_pt1
			a2 = p0
			invoke des.encrypt_block
			a0 = p0
			addr.near @a1, des_ct1
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 10
				invoke _exit_code
			end

			a0 = p2
			a1 = p0
			a2 = p1
			invoke des.decrypt_block
			a0 = p1
			addr.near @a1, des_pt1
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 11
				invoke _exit_code
			end

			// DES Vector 2
			a0 = p2
			addr.near @a1, des_k2
			invoke des.init
			a0 = p2
			addr.near @a1, des_pt2
			a2 = p0
			invoke des.encrypt_block
			a0 = p0
			addr.near @a1, des_ct2
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 12
				invoke _exit_code
			end

			// Weak & semi-weak key detector
			addr.near @a0, des_weak_1
			invoke des.is_weak_key
			if rv ~= 1 then
				a0 = 13
				invoke _exit_code
			end
			addr.near @a0, des_weak_2
			invoke des.is_weak_key
			if rv ~= 1 then
				a0 = 14
				invoke _exit_code
			end
			addr.near @a0, des_semi_1
			invoke des.is_weak_key
			if rv ~= 1 then
				a0 = 15
				invoke _exit_code
			end
			addr.near @a0, des_semi_2
			invoke des.is_weak_key
			if rv ~= 1 then
				a0 = 16
				invoke _exit_code
			end
			addr.near @a0, des_k1
			invoke des.is_weak_key
			if rv ~= 0 then
				a0 = 17
				invoke _exit_code
			end

			// 3DES-EDE3-CBC vs live OpenSSL
			a0 = p2
			addr.near @a1, tdes_key
			invoke des.init_3des

			// Copy IV into iv_buf
			addr.near @a0, tdes_iv
			t0 = mem64[a0]
			mem64[stack + frame.iv_buf] = t0

			mem64[p3 + des.DesCbcParams.key] = p2
			addr_stack @t0, frame.iv_buf
			mem64[p3 + des.DesCbcParams.iv] = t0
			addr.near @t0, tdes_pt
			mem64[p3 + des.DesCbcParams.src] = t0
			mem64[p3 + des.DesCbcParams.dst] = p0
			t0 = 24
			mem64[p3 + des.DesCbcParams.len] = t0
			a0 = p3
			invoke des.cbc_encrypt_3des
			if rv ~= 1 then
				a0 = 18
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, tdes_ct
			a2 = 24
			invoke _memeq
			if rv ~= 1 then
				a0 = 19
				invoke _exit_code
			end

			// 3DES-CBC decrypt round-trip
			addr.near @a0, tdes_iv
			t0 = mem64[a0]
			mem64[stack + frame.iv_buf] = t0
			mem64[p3 + des.DesCbcParams.src] = p0
			mem64[p3 + des.DesCbcParams.dst] = p1
			a0 = p3
			invoke des.cbc_decrypt_3des
			if rv ~= 1 then
				a0 = 20
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, tdes_pt
			a2 = 24
			invoke _memeq
			if rv ~= 1 then
				a0 = 21
				invoke _exit_code
			end

			// Invalid CBC len (not multiple of 8) -> returns 0
			t0 = 7
			mem64[p3 + des.DesCbcParams.len] = t0
			a0 = p3
			invoke des.cbc_encrypt_3des
			if rv ~= 0 then
				a0 = 22
				invoke _exit_code
			end

			// DESX encrypt + decrypt round-trip
			a0 = p2
			addr.near @a1, desx_key
			invoke des.init_desx
			a0 = p2
			addr.near @a1, des_pt1
			a2 = p0
			invoke des.encrypt_block_desx
			a0 = p2
			a1 = p0
			a2 = p1
			invoke des.decrypt_block_desx
			a0 = p1
			addr.near @a1, des_pt1
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 23
				invoke _exit_code
			end

			// ================================================================
			// 2. RC4 (RFC 6229 + drop768) & Spritz (Rivest & Schuldt 2014)
			// ================================================================
			a0 = p2
			addr.near @a1, rc4_k1
			a2 = 3
			invoke rc4.init
			if rv ~= 1 then
				a0 = 30
				invoke _exit_code
			end
			a0 = p2
			addr.near @a1, rc4_pt1
			a2 = p0
			a3 = 9
			invoke rc4.xor
			a0 = p0
			addr.near @a1, rc4_ct1
			a2 = 9
			invoke _memeq
			if rv ~= 1 then
				a0 = 31
				invoke _exit_code
			end

			// RC4 "Wiki" / "pedia"
			a0 = p2
			addr.near @a1, rc4_k2
			a2 = 4
			invoke rc4.init
			a0 = p2
			addr.near @a1, rc4_pt2
			a2 = p0
			a3 = 5
			invoke rc4.xor
			a0 = p0
			addr.near @a1, rc4_ct2
			a2 = 5
			invoke _memeq
			if rv ~= 1 then
				a0 = 32
				invoke _exit_code
			end

			// RC4 "Secret" / "Attack at dawn"
			a0 = p2
			addr.near @a1, rc4_k3
			a2 = 6
			invoke rc4.init
			a0 = p2
			addr.near @a1, rc4_pt3
			a2 = p0
			a3 = 14
			invoke rc4.xor
			a0 = p0
			addr.near @a1, rc4_ct3
			a2 = 14
			invoke _memeq
			if rv ~= 1 then
				a0 = 33
				invoke _exit_code
			end

			// RFC 6229 offset 0 and drop(768)
			a0 = p2
			addr.near @a1, rc4_rfc_k
			a2 = 5
			invoke rc4.init
			a0 = p2
			addr.near @a1, rc4_zeros16
			a2 = p0
			a3 = 16
			invoke rc4.xor
			a0 = p0
			addr.near @a1, rc4_rfc_off0
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 34
				invoke _exit_code
			end

			a0 = p2
			addr.near @a1, rc4_rfc_k
			a2 = 5
			invoke rc4.init
			a0 = p2
			a1 = 768
			invoke rc4.drop
			a0 = p2
			addr.near @a1, rc4_zeros16
			a2 = p0
			a3 = 16
			invoke rc4.xor
			a0 = p0
			addr.near @a1, rc4_rfc_off768
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 35
				invoke _exit_code
			end

			// RC4 negative bounds
			a0 = p2
			addr.near @a1, rc4_k1
			a2 = 0
			invoke rc4.init
			if rv ~= 0 then
				a0 = 36
				invoke _exit_code
			end
			a0 = p2
			addr.near @a1, rc4_k1
			a2 = 257
			invoke rc4.init
			if rv ~= 0 then
				a0 = 37
				invoke _exit_code
			end

			// Spritz stream & hash vectors: "ABC", "spam", "arcfour"
			a0 = p2
			invoke rc4.spritz_init
			a0 = p2
			addr.near @a1, sp_in_abc
			a2 = 3
			invoke rc4.spritz_absorb
			a0 = p2
			a1 = p0
			a2 = 8
			invoke rc4.spritz_squeeze
			a0 = p0
			addr.near @a1, sp_out_abc
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 38
				invoke _exit_code
			end

			addr.near @a0, sp_in_abc
			a1 = 3
			a2 = p0
			a3 = 32
			invoke rc4.spritz_hash
			a0 = p0
			addr.near @a1, sp_hash_abc
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 39
				invoke _exit_code
			end

			a0 = p2
			invoke rc4.spritz_init
			a0 = p2
			addr.near @a1, sp_in_spam
			a2 = 4
			invoke rc4.spritz_absorb
			a0 = p2
			a1 = p0
			a2 = 8
			invoke rc4.spritz_squeeze
			a0 = p0
			addr.near @a1, sp_out_spam
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 40
				invoke _exit_code
			end

			addr.near @a0, sp_in_spam
			a1 = 4
			a2 = p0
			a3 = 32
			invoke rc4.spritz_hash
			a0 = p0
			addr.near @a1, sp_hash_spam
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 41
				invoke _exit_code
			end

			a0 = p2
			invoke rc4.spritz_init
			a0 = p2
			addr.near @a1, sp_in_arcfour
			a2 = 7
			invoke rc4.spritz_absorb
			a0 = p2
			a1 = p0
			a2 = 8
			invoke rc4.spritz_squeeze
			a0 = p0
			addr.near @a1, sp_out_arcfour
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 42
				invoke _exit_code
			end

			addr.near @a0, sp_in_arcfour
			a1 = 7
			a2 = p0
			a3 = 32
			invoke rc4.spritz_hash
			a0 = p0
			addr.near @a1, sp_hash_arcfour
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 43
				invoke _exit_code
			end

			// ================================================================
			// 3. RFC 2268 Section 6 RC2 (63, 64, 128, 129 effective bits)
			// ================================================================
			a0 = p2
			addr.near @a1, rc2_k1
			a2 = 8
			a3 = 63
			invoke rc2.init
			if rv ~= 1 then
				a0 = 50
				invoke _exit_code
			end
			a0 = p2
			addr.near @a1, rc2_pt1
			a2 = p0
			invoke rc2.encrypt_block
			a0 = p0
			addr.near @a1, rc2_ct1
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 51
				invoke _exit_code
			end
			a0 = p2
			a1 = p0
			a2 = p1
			invoke rc2.decrypt_block
			a0 = p1
			addr.near @a1, rc2_pt1
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 52
				invoke _exit_code
			end

			// RC2 Vector 2 (64-bit)
			a0 = p2
			addr.near @a1, rc2_k2
			a2 = 8
			a3 = 64
			invoke rc2.init
			a0 = p2
			addr.near @a1, rc2_pt2
			a2 = p0
			invoke rc2.encrypt_block
			a0 = p0
			addr.near @a1, rc2_ct2
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 53
				invoke _exit_code
			end

			// RC2 Vector 3 (64-bit)
			a0 = p2
			addr.near @a1, rc2_k3
			a2 = 8
			a3 = 64
			invoke rc2.init
			a0 = p2
			addr.near @a1, rc2_pt3
			a2 = p0
			invoke rc2.encrypt_block
			a0 = p0
			addr.near @a1, rc2_ct3
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 54
				invoke _exit_code
			end

			// RC2 Vector 6 (16B key, 64 effective bits)
			a0 = p2
			addr.near @a1, rc2_k4
			a2 = 16
			a3 = 64
			invoke rc2.init
			a0 = p2
			addr.near @a1, rc2_pt1
			a2 = p0
			invoke rc2.encrypt_block
			a0 = p0
			addr.near @a1, rc2_ct4_64
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 55
				invoke _exit_code
			end

			// RC2 Vector 7 (16B key, 128 effective bits)
			a0 = p2
			addr.near @a1, rc2_k4
			a2 = 16
			a3 = 128
			invoke rc2.init
			a0 = p2
			addr.near @a1, rc2_pt1
			a2 = p0
			invoke rc2.encrypt_block
			a0 = p0
			addr.near @a1, rc2_ct4_128
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 56
				invoke _exit_code
			end

			// RC2 Vector 8 (33B key, 129 effective bits)
			a0 = p2
			addr.near @a1, rc2_k5
			a2 = 33
			a3 = 129
			invoke rc2.init
			a0 = p2
			addr.near @a1, rc2_pt1
			a2 = p0
			invoke rc2.encrypt_block
			a0 = p0
			addr.near @a1, rc2_ct5_129
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 57
				invoke _exit_code
			end

			// RC2 negative bounds
			a0 = p2
			addr.near @a1, rc2_k1
			a2 = 0
			a3 = 64
			invoke rc2.init
			if rv ~= 0 then
				a0 = 58
				invoke _exit_code
			end
			a0 = p2
			addr.near @a1, rc2_k1
			a2 = 8
			a3 = 1025
			invoke rc2.init
			if rv ~= 0 then
				a0 = 59
				invoke _exit_code
			end

			// ================================================================
			// 4. RFC 2040 / Rivest RC5-32/12/16 official vectors
			// ================================================================
			a0 = p2
			addr.near @a1, rc5_k1
			a2 = 16
			a3 = 12
			invoke rc5.init
			if rv ~= 1 then
				a0 = 60
				invoke _exit_code
			end
			a0 = p2
			addr.near @a1, rc5_pt1
			a2 = p0
			invoke rc5.encrypt_block
			a0 = p0
			addr.near @a1, rc5_ct1
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 61
				invoke _exit_code
			end
			a0 = p2
			a1 = p0
			a2 = p1
			invoke rc5.decrypt_block
			a0 = p1
			addr.near @a1, rc5_pt1
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 62
				invoke _exit_code
			end

			// RC5 Vector 2
			a0 = p2
			addr.near @a1, rc5_k2
			a2 = 16
			a3 = 12
			invoke rc5.init
			a0 = p2
			addr.near @a1, rc5_ct1
			a2 = p0
			invoke rc5.encrypt_block
			a0 = p0
			addr.near @a1, rc5_ct2
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 63
				invoke _exit_code
			end

			// RC5 Vector 3
			a0 = p2
			addr.near @a1, rc5_k3
			a2 = 16
			a3 = 12
			invoke rc5.init
			a0 = p2
			addr.near @a1, rc5_ct2
			a2 = p0
			invoke rc5.encrypt_block
			a0 = p0
			addr.near @a1, rc5_ct3
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 64
				invoke _exit_code
			end

			// RC5 negative bounds
			a0 = p2
			addr.near @a1, rc5_k1
			a2 = 16
			a3 = 0
			invoke rc5.init
			if rv ~= 0 then
				a0 = 65
				invoke _exit_code
			end

			// ================================================================
			// 5. RC6-32/20 AES submission vectors (128, 192, 256-bit keys)
			// ================================================================
			a0 = p2
			addr.near @a1, rc6_k128
			a2 = 16
			invoke rc6.init
			if rv ~= 1 then
				a0 = 70
				invoke _exit_code
			end
			a0 = p2
			addr.near @a1, rc6_pt
			a2 = p0
			invoke rc6.encrypt_block
			a0 = p0
			addr.near @a1, rc6_ct128
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 71
				invoke _exit_code
			end
			a0 = p2
			a1 = p0
			a2 = p1
			invoke rc6.decrypt_block
			a0 = p1
			addr.near @a1, rc6_pt
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 72
				invoke _exit_code
			end

			// RC6 192-bit
			a0 = p2
			addr.near @a1, rc6_k192
			a2 = 24
			invoke rc6.init
			a0 = p2
			addr.near @a1, rc6_pt
			a2 = p0
			invoke rc6.encrypt_block
			a0 = p0
			addr.near @a1, rc6_ct192
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 73
				invoke _exit_code
			end

			// RC6 256-bit
			a0 = p2
			addr.near @a1, rc6_k256
			a2 = 32
			invoke rc6.init
			a0 = p2
			addr.near @a1, rc6_pt
			a2 = p0
			invoke rc6.encrypt_block
			a0 = p0
			addr.near @a1, rc6_ct256
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 74
				invoke _exit_code
			end
			a0 = p2
			a1 = p0
			a2 = p1
			invoke rc6.decrypt_block
			a0 = p1
			addr.near @a1, rc6_pt
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 75
				invoke _exit_code
			end

			// RC6 negative bounds
			a0 = p2
			addr.near @a1, rc6_k128
			a2 = 20
			invoke rc6.init
			if rv ~= 0 then
				a0 = 76
				invoke _exit_code
			end

			// ================================================================
			// 6. Schneier Blowfish official vectors + Eksblowfish
			// ================================================================
			a0 = p2
			addr.near @a1, bf_k1
			a2 = 8
			invoke blowfish.init
			if rv ~= 1 then
				a0 = 80
				invoke _exit_code
			end
			a0 = p2
			addr.near @a1, bf_pt1
			a2 = p0
			invoke blowfish.encrypt_block
			a0 = p0
			addr.near @a1, bf_ct1
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 81
				invoke _exit_code
			end
			a0 = p2
			a1 = p0
			a2 = p1
			invoke blowfish.decrypt_block
			a0 = p1
			addr.near @a1, bf_pt1
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 82
				invoke _exit_code
			end

			// Blowfish Vector 2
			a0 = p2
			addr.near @a1, bf_k2
			a2 = 8
			invoke blowfish.init
			a0 = p2
			addr.near @a1, bf_pt2
			a2 = p0
			invoke blowfish.encrypt_block
			a0 = p0
			addr.near @a1, bf_ct2
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 83
				invoke _exit_code
			end

			// Blowfish Vector 3
			a0 = p2
			addr.near @a1, bf_k3
			a2 = 8
			invoke blowfish.init
			a0 = p2
			addr.near @a1, bf_pt3
			a2 = p0
			invoke blowfish.encrypt_block
			a0 = p0
			addr.near @a1, bf_ct3
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 84
				invoke _exit_code
			end

			// Blowfish Vector 4
			a0 = p2
			addr.near @a1, bf_k4
			a2 = 8
			invoke blowfish.init
			a0 = p2
			addr.near @a1, bf_pt4
			a2 = p0
			invoke blowfish.encrypt_block
			a0 = p0
			addr.near @a1, bf_ct4
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 85
				invoke _exit_code
			end

			// Blowfish Eksblowfish setup + expand_key + round-trip
			a0 = p2
			addr.near @a1, bf_k3
			a2 = 8
			addr.near @a3, bf_salt16
			invoke blowfish.eks_init
			a0 = p2
			addr.near @a1, bf_k3
			a2 = 8
			invoke blowfish.eks_expand_key
			a0 = p2
			addr.near @a1, bf_salt16
			a2 = 16
			invoke blowfish.eks_expand_key
			a0 = p2
			addr.near @a1, bf_pt4
			a2 = p0
			invoke blowfish.encrypt_block
			a0 = p2
			a1 = p0
			a2 = p1
			invoke blowfish.decrypt_block
			a0 = p1
			addr.near @a1, bf_pt4
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 86
				invoke _exit_code
			end

			// Blowfish negative bounds
			a0 = p2
			addr.near @a1, bf_k1
			a2 = 3
			invoke blowfish.init
			if rv ~= 0 then
				a0 = 87
				invoke _exit_code
			end
			a0 = p2
			addr.near @a1, bf_k1
			a2 = 57
			invoke blowfish.init
			if rv ~= 0 then
				a0 = 88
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

emit des.rodata
emit rc2.rodata
emit rc5.rodata
emit rc6.rodata
emit blowfish.rodata

emit des.text
emit rc4.text
emit rc2.text
emit rc5.text
emit rc6.text
emit blowfish.text

_text_end:
align 4096
_key_buf:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime verification (DES/3DES-CBC/DESX, RC4/Spritz, RC2, RC5, RC6, Blowfish/Eksblowfish)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime verification (DES/3DES-CBC/DESX, RC4/Spritz, RC2, RC5, RC6, Blowfish/Eksblowfish)!"

echo "ALL TESTS PASSED: tests/test_std_crypto_legacy_ciphers_a.sh"
