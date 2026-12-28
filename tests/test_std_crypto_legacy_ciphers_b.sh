#!/usr/bin/env bash
# tests/test_std_crypto_legacy_ciphers_b.sh — Dual-Arch Verification Suite
# Modules: std/crypto/legacy/{idea,cast5,tea,skipjack,magma,zipcrypto,a51}.asm
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_crypto_legacy_ciphers_b.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_crypto_legacy_ciphers_b.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/crypto/legacy/idea.hydro
	std/crypto/legacy/cast5.hydro
	std/crypto/legacy/tea.hydro
	std/crypto/legacy/skipjack.hydro
	std/crypto/legacy/magma.hydro
	std/crypto/legacy/zipcrypto.hydro
	std/crypto/legacy/a51.hydro
)

echo "=== 1. Legacy Warning Banner, Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
for m in "${MODULES[@]}"; do
	if ! head -n 3 "$m" | grep -qF '// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY'; then
		echo "FAIL: $m missing required legacy warning banner in first 3 lines"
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

cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/legacy/idea.hydro" as idea
import "std/crypto/legacy/cast5.hydro" as cast5
import "std/crypto/legacy/tea.hydro" as tea
import "std/crypto/legacy/skipjack.hydro" as skipjack
import "std/crypto/legacy/magma.hydro" as magma
import "std/crypto/legacy/zipcrypto.hydro" as zipcrypto
import "std/crypto/legacy/a51.hydro" as a51
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: warning banners verified; 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: all 7 modules passed direct check with 0 violated, 0 unproven, 0 findings on all 4 ABIs."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 7 Modules (+ crc32) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/hash/crc32.hydro" as crc32
import "std/crypto/legacy/idea.hydro" as idea
import "std/crypto/legacy/cast5.hydro" as cast5
import "std/crypto/legacy/tea.hydro" as tea
import "std/crypto/legacy/skipjack.hydro" as skipjack
import "std/crypto/legacy/magma.hydro" as magma
import "std/crypto/legacy/zipcrypto.hydro" as zipcrypto
import "std/crypto/legacy/a51.hydro" as a51

org 0x400000

emit crc32.rodata
emit cast5.rodata
emit skipjack.rodata
emit magma.rodata

emit crc32.text
emit idea.text
emit cast5.text
emit tea.text
emit skipjack.text
emit magma.text
emit zipcrypto.text
emit a51.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: crc32 (2) + idea (6) + cast5 (11) + tea (6) + skipjack (5) + magma (8) + zipcrypto (5) + a51 (6) = 49
if [ "$(printf '%s\n' "$check_out" | grep -c '49 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: expected '49 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 49/49 contracts PROVEN (196/196 across 4 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 7 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/legacy/idea.hydro" as idea
import "std/crypto/legacy/cast5.hydro" as cast5
import "std/crypto/legacy/tea.hydro" as tea
import "std/crypto/legacy/skipjack.hydro" as skipjack
import "std/crypto/legacy/magma.hydro" as magma
import "std/crypto/legacy/zipcrypto.hydro" as zipcrypto
import "std/crypto/legacy/a51.hydro" as a51

region text
export function check_block_ffi(
	ik: *idea.IdeaKey,
	ck: *cast5.Cast5Key,
	mk: *magma.MagmaKey,
	wbuf: *u32,
	buf: *u8
): bool
	idea.init(ik, buf)
	idea.encrypt_block(ik, buf, buf)
	idea.decrypt_block(ik, buf, buf)

	local c_ok: bool = cast5.init(ck, buf, 16)
	cast5.encrypt_block(ck, buf, buf)
	cast5.decrypt_block(ck, buf, buf)

	tea.encrypt_block(wbuf, wbuf)
	tea.decrypt_block(wbuf, wbuf)
	local x_ok: bool = tea.xxtea_encrypt(wbuf, 4, wbuf)
	local xd_ok: bool = tea.xxtea_decrypt(wbuf, 4, wbuf)

	skipjack.encrypt_block(buf, buf, buf)
	skipjack.decrypt_block(buf, buf, buf)

	magma.init(mk, buf)
	magma.init_with_sbox(mk, buf, buf)
	magma.encrypt_block(mk, buf, buf)
	magma.decrypt_block(mk, buf, buf)

	return c_ok and x_ok and xd_ok
end

export function check_stream_ffi(
	zs: *zipcrypto.ZipCryptoState,
	a5: *a51.A51State,
	buf: *u8
): bool
	zipcrypto.init(zs, buf, 8)
	zipcrypto.encrypt(zs, buf, buf, 16)
	zipcrypto.decrypt(zs, buf, buf, 16)

	a51.init(a5, buf, 0x134)
	a51.keystream_bits(a5, buf, 114)
	a51.gsm_burst(buf, 0x134, buf, buf)

	return true
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing all 7 modules returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Dual-Arch Runtime Verification (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/hash/crc32.hydro" as crc32
import "std/crypto/legacy/idea.hydro" as idea
import "std/crypto/legacy/cast5.hydro" as cast5
import "std/crypto/legacy/tea.hydro" as tea
import "std/crypto/legacy/skipjack.hydro" as skipjack
import "std/crypto/legacy/magma.hydro" as magma
import "std/crypto/legacy/zipcrypto.hydro" as zipcrypto
import "std/crypto/legacy/a51.hydro" as a51

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=scratch_buf + 4096)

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
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
			addr.near @p0, scratch_buf
			p1 = p0
			p1 += 512
			p2 = p1
			p2 += 256
			p3 = p2
			p3 += 256

			// ================================================================
			// 1. IDEA: key=00010002..0008, pt=0000000100020003 -> 11FBED2B01986DE5
			// ================================================================
			a0 = p0
			addr.near @a1, idea_key
			invoke idea.init

			a0 = p0
			addr.near @a1, idea_pt
			a2 = p1
			invoke idea.encrypt_block

			a0 = p1
			addr.near @a1, idea_ct
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 10
				invoke _exit_code
			end

			a0 = p0
			a1 = p1
			a2 = p2
			invoke idea.decrypt_block

			a0 = p2
			addr.near @a1, idea_pt
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 11
				invoke _exit_code
			end

			// IDEA zero-key & zero-block round-trip (0 -> 65536 edge case)
			a0 = p0
			addr.near @a1, zeros32
			invoke idea.init

			a0 = p0
			addr.near @a1, zeros32
			a2 = p1
			invoke idea.encrypt_block

			a0 = p0
			a1 = p1
			a2 = p2
			invoke idea.decrypt_block

			a0 = p2
			addr.near @a1, zeros32
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 12
				invoke _exit_code
			end

			// ================================================================
			// 2. CAST-128 (CAST5): RFC 2144 Appendix B.1 (128, 80, 40-bit + bounds)
			// ================================================================
			// Bounds checks: len 4 and len 17 must return false (0)
			a0 = p0
			addr.near @a1, cast5_key
			a2 = 4
			invoke cast5.init
			if rv ~= 0 then
				a0 = 20
				invoke _exit_code
			end

			a0 = p0
			addr.near @a1, cast5_key
			a2 = 17
			invoke cast5.init
			if rv ~= 0 then
				a0 = 21
				invoke _exit_code
			end

			// 128-bit key (16 rounds)
			a0 = p0
			addr.near @a1, cast5_key
			a2 = 16
			invoke cast5.init
			if rv ~= 1 then
				a0 = 22
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, cast5_pt
			a2 = p1
			invoke cast5.encrypt_block
			a0 = p1
			addr.near @a1, cast5_ct128
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 23
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke cast5.decrypt_block
			a0 = p2
			addr.near @a1, cast5_pt
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 24
				invoke _exit_code
			end

			// 80-bit key (12 rounds)
			a0 = p0
			addr.near @a1, cast5_key
			a2 = 10
			invoke cast5.init
			if rv ~= 1 then
				a0 = 25
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, cast5_pt
			a2 = p1
			invoke cast5.encrypt_block
			a0 = p1
			addr.near @a1, cast5_ct80
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 26
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke cast5.decrypt_block
			a0 = p2
			addr.near @a1, cast5_pt
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 27
				invoke _exit_code
			end

			// 40-bit key (12 rounds)
			a0 = p0
			addr.near @a1, cast5_key
			a2 = 5
			invoke cast5.init
			if rv ~= 1 then
				a0 = 28
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, cast5_pt
			a2 = p1
			invoke cast5.encrypt_block
			a0 = p1
			addr.near @a1, cast5_ct40
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 29
				invoke _exit_code
			end
			a0 = p0
			a1 = p1
			a2 = p2
			invoke cast5.decrypt_block
			a0 = p2
			addr.near @a1, cast5_pt
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 30
				invoke _exit_code
			end

			// ================================================================
			// 3. TEA & XXTEA
			// ================================================================
			// TEA zero vector
			t0 = 0
			mem32[p1 + 0] = t0:32
			mem32[p1 + 4] = t0:32
			addr.near @a0, zeros32
			a1 = p1
			invoke tea.encrypt_block
			a0 = p1
			addr.near @a1, tea_ct_zero
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 31
				invoke _exit_code
			end
			addr.near @a0, zeros32
			a1 = p1
			invoke tea.decrypt_block
			a0 = p1
			addr.near @a1, zeros32
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 32
				invoke _exit_code
			end

			// TEA non-zero vector
			addr.near @a0, tea_pt_nz
			t0 = mem32[a0 + 0]
			t1 = mem32[a0 + 4]
			mem32[p1 + 0] = t0:32
			mem32[p1 + 4] = t1:32
			addr.near @a0, tea_key_nz
			a1 = p1
			invoke tea.encrypt_block
			a0 = p1
			addr.near @a1, tea_ct_nz
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 33
				invoke _exit_code
			end
			addr.near @a0, tea_key_nz
			a1 = p1
			invoke tea.decrypt_block
			a0 = p1
			addr.near @a1, tea_pt_nz
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 34
				invoke _exit_code
			end

			// XXTEA bounds (n < 2 -> false)
			a0 = p1
			a1 = 1
			addr.near @a2, xxtea_key
			invoke tea.xxtea_encrypt
			if rv ~= 0 then
				a0 = 35
				invoke _exit_code
			end
			a0 = p1
			a1 = 0
			addr.near @a2, xxtea_key
			invoke tea.xxtea_decrypt
			if rv ~= 0 then
				a0 = 36
				invoke _exit_code
			end

			// XXTEA n=4 vector
			addr.near @a0, xxtea_pt
			t0 = mem32[a0 + 0]
			mem32[p1 + 0] = t0:32
			t0 = mem32[a0 + 4]
			mem32[p1 + 4] = t0:32
			t0 = mem32[a0 + 8]
			mem32[p1 + 8] = t0:32
			t0 = mem32[a0 + 12]
			mem32[p1 + 12] = t0:32

			a0 = p1
			a1 = 4
			addr.near @a2, xxtea_key
			invoke tea.xxtea_encrypt
			if rv ~= 1 then
				a0 = 37
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, xxtea_ct
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 38
				invoke _exit_code
			end

			a0 = p1
			a1 = 4
			addr.near @a2, xxtea_key
			invoke tea.xxtea_decrypt
			if rv ~= 1 then
				a0 = 39
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, xxtea_pt
			a2 = 16
			invoke _memeq
			if rv ~= 1 then
				a0 = 40
				invoke _exit_code
			end

			// ================================================================
			// 4. NSA Skipjack: key=00998877665544332211, pt=33221100ddccbbaa -> 2587cae27a12d300
			// ================================================================
			addr.near @a0, sj_key
			addr.near @a1, sj_pt
			a2 = p1
			invoke skipjack.encrypt_block
			a0 = p1
			addr.near @a1, sj_ct
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 41
				invoke _exit_code
			end

			addr.near @a0, sj_key
			a1 = p1
			a2 = p2
			invoke skipjack.decrypt_block
			a0 = p2
			addr.near @a1, sj_pt
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 42
				invoke _exit_code
			end

			// ================================================================
			// 5. GOST R 34.12-2015 Magma + Custom S-box
			// ================================================================
			a0 = p0
			addr.near @a1, magma_key
			invoke magma.init

			a0 = p0
			addr.near @a1, magma_pt
			a2 = p1
			invoke magma.encrypt_block
			a0 = p1
			addr.near @a1, magma_ct
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 50
				invoke _exit_code
			end

			a0 = p0
			a1 = p1
			a2 = p2
			invoke magma.decrypt_block
			a0 = p2
			addr.near @a1, magma_pt
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 51
				invoke _exit_code
			end

			// Custom S-box round-trip
			a0 = p0
			addr.near @a1, magma_key
			addr.near @a2, magma_custom_sbox
			invoke magma.init_with_sbox

			a0 = p0
			addr.near @a1, magma_pt
			a2 = p1
			invoke magma.encrypt_block

			a0 = p0
			a1 = p1
			a2 = p2
			invoke magma.decrypt_block

			a0 = p2
			addr.near @a1, magma_pt
			a2 = 8
			invoke _memeq
			if rv ~= 1 then
				a0 = 52
				invoke _exit_code
			end

			// ================================================================
			// 6. PKZIP ZipCrypto
			// ================================================================
			a0 = p0
			addr.near @a1, zip_pw
			a2 = 8
			invoke zipcrypto.init

			a0 = p0
			addr.near @a1, zip_pt
			a2 = p1
			a3 = 13
			invoke zipcrypto.encrypt

			a0 = p1
			addr.near @a1, zip_ct
			a2 = 13
			invoke _memeq
			if rv ~= 1 then
				a0 = 60
				invoke _exit_code
			end

			a0 = p0
			addr.near @a1, zip_pw
			a2 = 8
			invoke zipcrypto.init

			a0 = p0
			a1 = p1
			a2 = p2
			a3 = 13
			invoke zipcrypto.decrypt

			a0 = p2
			addr.near @a1, zip_pt
			a2 = 13
			invoke _memeq
			if rv ~= 1 then
				a0 = 61
				invoke _exit_code
			end

			// ================================================================
			// 7. GSM A5/1: key=1223456789ABCDEF, frame=0x134
			// ================================================================
			addr.near @a0, a51_key
			a1 = 0x134
			a2 = p1
			a3 = p2
			invoke a51.gsm_burst

			a0 = p1
			addr.near @a1, a51_ab
			a2 = 15
			invoke _memeq
			if rv ~= 1 then
				a0 = 70
				invoke _exit_code
			end

			a0 = p2
			addr.near @a1, a51_ba
			a2 = 15
			invoke _memeq
			if rv ~= 1 then
				a0 = 71
				invoke _exit_code
			end

			// All checks passed!
			a0 = 0
			invoke _exit_code
		end
	end

align 16
zeros32:
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0

idea_key:
	byte 0x00, 0x01, 0x00, 0x02, 0x00, 0x03, 0x00, 0x04
	byte 0x00, 0x05, 0x00, 0x06, 0x00, 0x07, 0x00, 0x08
idea_pt:
	byte 0x00, 0x00, 0x00, 0x01, 0x00, 0x02, 0x00, 0x03
idea_ct:
	byte 0x11, 0xfb, 0xed, 0x2b, 0x01, 0x98, 0x6d, 0xe5

cast5_key:
	byte 0x01, 0x23, 0x45, 0x67, 0x12, 0x34, 0x56, 0x78
	byte 0x23, 0x45, 0x67, 0x89, 0x34, 0x56, 0x78, 0x9a
cast5_pt:
	byte 0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef
cast5_ct128:
	byte 0x23, 0x8b, 0x4f, 0xe5, 0x84, 0x7e, 0x44, 0xb2
cast5_ct80:
	byte 0xeb, 0x6a, 0x71, 0x1a, 0x2c, 0x02, 0x27, 0x1b
cast5_ct40:
	byte 0x7a, 0xc8, 0x16, 0xd1, 0x6e, 0x9b, 0x30, 0x2e

align 4
tea_ct_zero:
	dword 0x41ea3a0a, 0x94baa940
tea_key_nz:
	dword 0x00112233, 0x44556677, 0x8899aabb, 0xccddeeff
tea_pt_nz:
	dword 0x01234567, 0x89abcdef
tea_ct_nz:
	dword 0x126c6b92, 0xc0653a3e

xxtea_key:
	dword 0x01234567, 0x89abcdef, 0xfedcba98, 0x76543210
xxtea_pt:
	dword 0x01020304, 0x05060708, 0x090a0b0c, 0x0d0e0f10
xxtea_ct:
	dword 0xd41febb8, 0x83221318, 0x4280f195, 0xd6f28f72

sj_key:
	byte 0x00, 0x99, 0x88, 0x77, 0x66, 0x55, 0x44, 0x33, 0x22, 0x11
sj_pt:
	byte 0x33, 0x22, 0x11, 0x00, 0xdd, 0xcc, 0xbb, 0xaa
sj_ct:
	byte 0x25, 0x87, 0xca, 0xe2, 0x7a, 0x12, 0xd3, 0x00

magma_key:
	byte 0xff, 0xee, 0xdd, 0xcc, 0xbb, 0xaa, 0x99, 0x88
	byte 0x77, 0x66, 0x55, 0x44, 0x33, 0x22, 0x11, 0x00
	byte 0xf0, 0xf1, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7
	byte 0xf8, 0xf9, 0xfa, 0xfb, 0xfc, 0xfd, 0xfe, 0xff
magma_pt:
	byte 0xfe, 0xdc, 0xba, 0x98, 0x76, 0x54, 0x32, 0x10
magma_ct:
	byte 0x4e, 0xe9, 0x01, 0xe5, 0xc2, 0xd8, 0xca, 0x3d

magma_custom_sbox:
	byte 4, 10, 9, 2, 13, 8, 0, 14, 6, 11, 1, 12, 7, 15, 5, 3
	byte 14, 11, 4, 12, 6, 13, 15, 10, 2, 3, 8, 1, 0, 7, 5, 9
	byte 5, 8, 1, 13, 10, 3, 4, 2, 14, 15, 12, 7, 6, 0, 9, 11
	byte 7, 13, 10, 1, 0, 8, 9, 15, 14, 4, 6, 12, 11, 2, 5, 3
	byte 6, 12, 7, 1, 5, 15, 13, 8, 4, 10, 9, 14, 0, 3, 11, 2
	byte 4, 11, 10, 0, 7, 2, 1, 13, 3, 6, 8, 5, 9, 12, 15, 14
	byte 13, 11, 4, 1, 3, 15, 5, 9, 0, 10, 14, 7, 6, 8, 2, 12
	byte 1, 15, 13, 0, 5, 7, 10, 4, 9, 2, 3, 14, 6, 11, 8, 12

zip_pw:
	byte "password"
zip_pt:
	byte "Hello, PKZIP!"
zip_ct:
	byte 0xa6, 0x89, 0xb2, 0x4a, 0xc5, 0x22, 0xa4, 0x1f
	byte 0x9d, 0xe7, 0x59, 0x4b, 0x08

a51_key:
	byte 0x12, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef
a51_ab:
	byte 0x53, 0x4e, 0xaa, 0x58, 0x2f, 0xe8, 0x15, 0x1a
	byte 0xb6, 0xe1, 0x85, 0x5a, 0x72, 0x8c, 0x00
a51_ba:
	byte 0x24, 0xfd, 0x35, 0xa3, 0x5d, 0x5f, 0xb6, 0x52
	byte 0x6d, 0x32, 0xf9, 0x06, 0xdf, 0x1a, 0xc0

emit crc32.rodata
emit cast5.rodata
emit skipjack.rodata
emit magma.rodata

emit crc32.text
emit idea.text
emit cast5.text
emit tea.text
emit skipjack.text
emit magma.text
emit zipcrypto.text
emit a51.text

_text_end:
align 4096
scratch_buf:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime verification (IDEA, CAST5 128/80/40, TEA/XXTEA, Skipjack, Magma, ZipCrypto, A5/1)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime verification (IDEA, CAST5 128/80/40, TEA/XXTEA, Skipjack, Magma, ZipCrypto, A5/1)!"

echo "ALL TESTS PASSED: tests/test_std_crypto_legacy_ciphers_b.sh"
