#!/usr/bin/env bash
# tests/test_std_crypto_bcrypt.sh — Dual-Arch Verification Suite for std/crypto/bcrypt.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_crypto_bcrypt.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_crypto_bcrypt.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
if grep -vE '^[[:space:]]*//' std/crypto/bcrypt.hydro | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: std/crypto/bcrypt.hydro contains svc/syscall/sys_trap"
	exit 1
fi
if grep -vE '^[[:space:]]*//' std/crypto/bcrypt.hydro | grep -q 'abi\.s5'; then
	echo "FAIL: std/crypto/bcrypt.hydro touches abi.s5 (violates pin-safety)"
	exit 1
fi

cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/bcrypt.hydro" as bcrypt
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; Layer 1 freestanding & pin-safe."

echo "=== 2. Direct --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt std/crypto/bcrypt.hydro 2>&1)
echo "$out"
if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: direct check failed on std/crypto/bcrypt.hydro"
	exit 1
fi
echo "PASS: std/crypto/bcrypt.hydro passed direct check with 0 violated, 0 unproven, 0 findings on all 4 ABIs."

echo "=== 3. Combined Pin-Safe Contract Proofs (blowfish + ct + bcrypt) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/crypto/legacy/blowfish.hydro" as blowfish
import "std/crypto/ct.hydro" as ct
import "std/crypto/bcrypt.hydro" as bcrypt

org 0x400000

emit blowfish.rodata
emit bcrypt.rodata

emit blowfish.text
emit ct.text
emit bcrypt.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
if [ "$(printf '%s\n' "$check_out" | grep -c '23 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: expected '23 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 23/23 contracts PROVEN (92/92 across 4 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing std/crypto/bcrypt.hydro ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/bcrypt.hydro" as bcrypt

region text
export function check_bcrypt_ffi(p: *const bcrypt.BcryptParams, buf: *u8): bool
	local raw_ok: bool = bcrypt.hash_raw(p, buf)
	local mcf_ok: bool = bcrypt.hash_mcf(p)
	local ver_ok: bool = bcrypt.verify_mcf(buf, 3, buf, 60)
	local enc_n: usize, enc_ok: bool = bcrypt.b64_encode(buf, 16, buf, 22)
	local dec_n: usize, dec_ok: bool = bcrypt.b64_decode(buf, 22, buf, 16)
	return raw_ok and mcf_ok and ver_ok and enc_ok and dec_ok and (enc_n == 22) and (dec_n == 16)
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing std/crypto/bcrypt.hydro returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Dual-Arch Runtime Verification (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/crypto/legacy/blowfish.hydro" as blowfish
import "std/crypto/ct.hydro" as ct
import "std/crypto/bcrypt.hydro" as bcrypt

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
		let p_params @ abi.s0, p_salt @ abi.s1, p_out @ abi.s2, p_tmp @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv0 @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
			addr.near @p_params, scratch_buf
			p_salt = p_params
			p_salt += 64
			p_out = p_salt
			p_out += 64
			p_tmp = p_out
			p_tmp += 128

			// ================================================================
			// 1. b64_encode / b64_decode roundtrip & negative edge cases
			// ================================================================
			// Empty input
			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 0
			invoke bcrypt.b64_encode
			if rv1 ~= 1 then
				a0 = 1
				invoke _exit_code
			end
			if rv0 ~= 0 then
				a0 = 2
				invoke _exit_code
			end

			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 0
			invoke bcrypt.b64_decode
			if rv1 ~= 1 then
				a0 = 3
				invoke _exit_code
			end
			if rv0 ~= 0 then
				a0 = 4
				invoke _exit_code
			end

			// Invalid length (len % 4 == 1)
			addr.near @a0, vec1_mcf
			a0 += 7
			a1 = 5
			a2 = p_salt
			a3 = 16
			invoke bcrypt.b64_decode
			if rv1 ~= 0 then
				a0 = 5
				invoke _exit_code
			end

			// Invalid character '!'
			addr.near @a0, bad_b64
			a1 = 4
			a2 = p_salt
			a3 = 16
			invoke bcrypt.b64_decode
			if rv1 ~= 0 then
				a0 = 6
				invoke _exit_code
			end

			// Insufficient dst_cap for b64_encode
			addr.near @a0, zero_salt16
			a1 = 16
			a2 = p_tmp
			a3 = 21
			invoke bcrypt.b64_encode
			if rv1 ~= 0 then
				a0 = 7
				invoke _exit_code
			end

			// Decode 22-char salt from vec1_mcf & re-encode -> exact match
			addr.near @a0, vec1_mcf
			a0 += 7
			a1 = 22
			a2 = p_salt
			a3 = 16
			invoke bcrypt.b64_decode
			if rv1 ~= 1 then
				a0 = 8
				invoke _exit_code
			end
			if rv0 ~= 16 then
				a0 = 9
				invoke _exit_code
			end

			a0 = p_salt
			a1 = 16
			a2 = p_tmp
			a3 = 22
			invoke bcrypt.b64_encode
			if rv1 ~= 1 then
				a0 = 10
				invoke _exit_code
			end
			if rv0 ~= 22 then
				a0 = 11
				invoke _exit_code
			end
			a0 = p_tmp
			addr.near @a1, vec1_mcf
			a1 += 7
			a2 = 22
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 12
				invoke _exit_code
			end

			// ================================================================
			// 2. Vector 1: pw="", cost=6, salt="DCq7YPn5Rq63x1Lad4cll."
			//    Expected: $2b$06$DCq7YPn5Rq63x1Lad4cll.TV4S6ytwfsfvkgY8jIucDrjc8deX1s.
			// ================================================================
			t0 = 0
			mem64[p_params + bcrypt.BcryptParams.password] = t0
			mem64[p_params + bcrypt.BcryptParams.password_len] = t0
			mem64[p_params + bcrypt.BcryptParams.salt16] = p_salt
			t0 = 6
			mem32[p_params + bcrypt.BcryptParams.cost] = t0:32
			t0 = 0
			mem32[p_params + bcrypt.BcryptParams._pad] = t0:32
			mem64[p_params + bcrypt.BcryptParams.out60] = p_out
			a0 = p_params
			invoke bcrypt.hash_mcf
			if rv0 ~= 1 then
				a0 = 20
				invoke _exit_code
			end
			a0 = p_out
			addr.near @a1, vec1_mcf
			a2 = 60
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 21
				invoke _exit_code
			end

			// verify_mcf on $2b$ and $2a$
			a0 = 0
			a1 = 0
			addr.near @a2, vec1_mcf
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 1 then
				a0 = 22
				invoke _exit_code
			end
			a0 = 0
			a1 = 0
			addr.near @a2, vec1_mcf_2a
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 1 then
				a0 = 23
				invoke _exit_code
			end

			// ================================================================
			// 3. Vector 2: pw="abc", cost=4, zero salt
			//    Expected: $2b$04$......................ini1L2hXWkegMV822DC6vks..mWmZHK
			// ================================================================
			addr.near @t0, pw_abc
			mem64[p_params + bcrypt.BcryptParams.password] = t0
			t0 = 3
			mem64[p_params + bcrypt.BcryptParams.password_len] = t0
			addr.near @t0, zero_salt16
			mem64[p_params + bcrypt.BcryptParams.salt16] = t0
			t0 = 4
			mem32[p_params + bcrypt.BcryptParams.cost] = t0:32
			mem64[p_params + bcrypt.BcryptParams.out60] = p_out
			a0 = p_params
			invoke bcrypt.hash_mcf
			if rv0 ~= 1 then
				a0 = 30
				invoke _exit_code
			end
			a0 = p_out
			addr.near @a1, vec_abc_c4
			a2 = 60
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 31
				invoke _exit_code
			end

			// ================================================================
			// 4. Vector 3: pw="abc", cost=5, zero salt
			//    Expected: $2b$05$......................ev6gDwpVye3oMCUpLY85aTpfBNHD0Ga
			// ================================================================
			t0 = 5
			mem32[p_params + bcrypt.BcryptParams.cost] = t0:32
			a0 = p_params
			invoke bcrypt.hash_mcf
			if rv0 ~= 1 then
				a0 = 32
				invoke _exit_code
			end
			a0 = p_out
			addr.near @a1, vec_abc_c5
			a2 = 60
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 33
				invoke _exit_code
			end

			// ================================================================
			// 5. Vector 4: pw="a", cost=6 ($2a$ verify)
			// ================================================================
			addr.near @a0, pw_a
			a1 = 1
			addr.near @a2, vec_a_c6_2a
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 1 then
				a0 = 40
				invoke _exit_code
			end

			// ================================================================
			// 6. Vector 5: pw="abc", cost=6 ($2a$ verify) & cost=8 ($2b$ verify)
			// ================================================================
			addr.near @a0, pw_abc
			a1 = 3
			addr.near @a2, vec_abc_c6_2a
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 1 then
				a0 = 41
				invoke _exit_code
			end

			addr.near @a0, pw_abc
			a1 = 3
			addr.near @a2, vec_abc_c8_2b
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 1 then
				a0 = 42
				invoke _exit_code
			end

			// ================================================================
			// 7. Vector 6: pw="abcdefghijklmnopqrstuvwxyz", cost=6 ($2a$ verify)
			// ================================================================
			addr.near @a0, pw_alpha
			a1 = 26
			addr.near @a2, vec_alpha_c6_2a
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 1 then
				a0 = 43
				invoke _exit_code
			end

			// ================================================================
			// 8. Vector 7: pw="~!@#$%^&*()      ~!@#$%^&*()PNBFRD", cost=6 ($2a$)
			// ================================================================
			addr.near @a0, pw_sym
			a1 = 34
			addr.near @a2, vec_sym_c6_2a
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 1 then
				a0 = 44
				invoke _exit_code
			end

			// ================================================================
			// 9. Vector 8: 71 vs 72 vs 73-byte password truncation (cost=4)
			// ================================================================
			addr.near @a0, pw_a73
			a1 = 71
			addr.near @a2, vec_a71_c4
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 1 then
				a0 = 50
				invoke _exit_code
			end

			addr.near @a0, pw_a73
			a1 = 72
			addr.near @a2, vec_a72_c4
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 1 then
				a0 = 51
				invoke _exit_code
			end

			addr.near @a0, pw_a73
			a1 = 73
			addr.near @a2, vec_a72_c4
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 1 then
				a0 = 52
				invoke _exit_code
			end

			// 71 bytes must NOT match 72-byte hash
			addr.near @a0, pw_a73
			a1 = 71
			addr.near @a2, vec_a72_c4
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 0 then
				a0 = 53
				invoke _exit_code
			end

			// ================================================================
			// 10. $2y$ prefix acceptance & negative verify_mcf tests
			// ================================================================
			addr.near @a0, pw_abc
			a1 = 3
			addr.near @a2, vec_abc_c4_2y
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 1 then
				a0 = 60
				invoke _exit_code
			end

			// Wrong password must fail
			addr.near @a0, pw_abd
			a1 = 3
			addr.near @a2, vec_abc_c4
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 0 then
				a0 = 61
				invoke _exit_code
			end

			// Wrong prefix ($2x$) must fail
			addr.near @a0, pw_abc
			a1 = 3
			addr.near @a2, vec_abc_c4_bad_ver
			a3 = 60
			invoke bcrypt.verify_mcf
			if rv0 ~= 0 then
				a0 = 62
				invoke _exit_code
			end

			// Wrong MCF length (59) must fail
			addr.near @a0, pw_abc
			a1 = 3
			addr.near @a2, vec_abc_c4
			a3 = 59
			invoke bcrypt.verify_mcf
			if rv0 ~= 0 then
				a0 = 63
				invoke _exit_code
			end

			// ================================================================
			// 11. Invalid cost (<4 and >31) and null pointer rejection
			// ================================================================
			addr.near @t0, pw_abc
			mem64[p_params + bcrypt.BcryptParams.password] = t0
			t0 = 3
			mem64[p_params + bcrypt.BcryptParams.password_len] = t0
			addr.near @t0, zero_salt16
			mem64[p_params + bcrypt.BcryptParams.salt16] = t0
			mem64[p_params + bcrypt.BcryptParams.out60] = p_out

			// cost = 3 -> reject
			t0 = 3
			mem32[p_params + bcrypt.BcryptParams.cost] = t0:32
			a0 = p_params
			a1 = p_tmp
			invoke bcrypt.hash_raw
			if rv0 ~= 0 then
				a0 = 70
				invoke _exit_code
			end
			a0 = p_params
			invoke bcrypt.hash_mcf
			if rv0 ~= 0 then
				a0 = 71
				invoke _exit_code
			end

			// cost = 32 -> reject
			t0 = 32
			mem32[p_params + bcrypt.BcryptParams.cost] = t0:32
			a0 = p_params
			a1 = p_tmp
			invoke bcrypt.hash_raw
			if rv0 ~= 0 then
				a0 = 72
				invoke _exit_code
			end
			a0 = p_params
			invoke bcrypt.hash_mcf
			if rv0 ~= 0 then
				a0 = 73
				invoke _exit_code
			end

			// null pointers -> reject
			a0 = 0
			a1 = p_tmp
			invoke bcrypt.hash_raw
			if rv0 ~= 0 then
				a0 = 74
				invoke _exit_code
			end
			a0 = p_params
			a1 = 0
			invoke bcrypt.hash_raw
			if rv0 ~= 0 then
				a0 = 75
				invoke _exit_code
			end

			a0 = 0
			invoke _exit_code
		end
	end

emit blowfish.rodata
emit bcrypt.rodata
emit blowfish.text
emit ct.text
emit bcrypt.text

align 16
bad_b64:
	byte "abc!"
zero_salt16:
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
pw_a:
	byte "a"
pw_abc:
	byte "abc"
pw_abd:
	byte "abd"
pw_alpha:
	byte "abcdefghijklmnopqrstuvwxyz"
pw_sym:
	byte "~!@#$%^&*()      ~!@#$%^&*()PNBFRD"
pw_a73:
	byte "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"

vec1_mcf:
	byte "$2b$06$DCq7YPn5Rq63x1Lad4cll.TV4S6ytwfsfvkgY8jIucDrjc8deX1s."
vec1_mcf_2a:
	byte "$2a$06$DCq7YPn5Rq63x1Lad4cll.TV4S6ytwfsfvkgY8jIucDrjc8deX1s."
vec_abc_c4:
	byte "$2b$04$......................ini1L2hXWkegMV822DC6vks..mWmZHK"
vec_abc_c4_2y:
	byte "$2y$04$......................ini1L2hXWkegMV822DC6vks..mWmZHK"
vec_abc_c4_bad_ver:
	byte "$2x$04$......................ini1L2hXWkegMV822DC6vks..mWmZHK"
vec_abc_c5:
	byte "$2b$05$......................ev6gDwpVye3oMCUpLY85aTpfBNHD0Ga"
vec_a_c6_2a:
	byte "$2a$06$m0CrhHm10qJ3lXRY.5zDGO3rS2KdeeWLuGmsfGlMfOxih58VYVfxe"
vec_abc_c6_2a:
	byte "$2a$06$If6bvum7DFjUnE9p2uDeDu0YHzrHM6tf.iqN8.yx.jNN1ILEf7h0i"
vec_abc_c8_2b:
	byte "$2b$08$Ro0CUfOqk6cXEKf3dyaM7OhSCvnwM9s4wIX9JeLapehKK5YdLxKcm"
vec_alpha_c6_2a:
	byte "$2a$06$.rCVZVOThsIa97pEDOxvGuRRgzG64bvtJ0938xuqzv18d3ZpQhstC"
vec_sym_c6_2a:
	byte "$2a$06$fPIsBO8qRqkjj273rfaOI.HtSV9jLDpTbZn782DC6/t7qT67P6FfO"
vec_a71_c4:
	byte "$2b$04$....................../kkTo0sJHRQF1Fv2a.CehSTIhn5l3Mu"
vec_a72_c4:
	byte "$2b$04$.......................KyxKLMd5vyP1icw21wqSvz/XeB9gba"

align 16
_text_end:
scratch_buf = (_text_end + 4095) & ~4095
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime verification PASSED (all OpenBSD/Openwall bcrypt vectors + edge cases)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 runtime verification PASSED (QEMU AArch64, all OpenBSD/Openwall bcrypt vectors + edge cases)!"

echo "ALL BCRYPT TESTS PASSED!"
