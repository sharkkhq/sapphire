#!/usr/bin/env bash
# tests/test_std_crypto_classical.sh — Dual-Arch Verification Suite for std/crypto/classical/
# Modules: substitution, polyalphabetic, transposition, digraph, enigma, lorenz, chaocipher
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_crypto_classical.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_crypto_classical.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/crypto/classical/substitution.hydro
	std/crypto/classical/polyalphabetic.hydro
	std/crypto/classical/transposition.hydro
	std/crypto/classical/digraph.hydro
	std/crypto/classical/enigma.hydro
	std/crypto/classical/lorenz.hydro
	std/crypto/classical/chaocipher.hydro
)

echo "=== 1. Warning Header, 0-Byte Import & Layer 1 Freestanding Purity ==="
for m in "${MODULES[@]}"; do
	if ! head -n 3 "$m" | grep -q 'WARNING: HISTORICAL / CLASSICAL CIPHER — FOR EDUCATION, COMPATIBILITY & RESEARCH ONLY'; then
		echo "FAIL: $m missing mandatory top warning comment"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains svc/syscall/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '(abi\.s5|\br15\b|\bx28\b|\bx18\b)'; then
		echo "FAIL: $m touches reserved pin/platform register"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\bimport\b'; then
		echo "FAIL: $m has unexpected imports"
		exit 1
	fi
done

cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/classical/substitution.hydro" as sub
import "std/crypto/classical/polyalphabetic.hydro" as poly
import "std/crypto/classical/transposition.hydro" as trans
import "std/crypto/classical/digraph.hydro" as dig
import "std/crypto/classical/enigma.hydro" as enigma
import "std/crypto/classical/lorenz.hydro" as lorenz
import "std/crypto/classical/chaocipher.hydro" as chao
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: all 7 modules have warning header, 0-byte import on 4 ABIs, and Layer 1 freestanding purity."

echo "=== 2. Direct Per-Module 4-ABI Pin-Safe Contract, Lint & Format Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: all 7 modules passed 4-ABI --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt with 0 findings."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 7 Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/crypto/classical/substitution.hydro" as sub
import "std/crypto/classical/polyalphabetic.hydro" as poly
import "std/crypto/classical/transposition.hydro" as trans
import "std/crypto/classical/digraph.hydro" as dig
import "std/crypto/classical/enigma.hydro" as enigma
import "std/crypto/classical/lorenz.hydro" as lorenz
import "std/crypto/classical/chaocipher.hydro" as chao

org 0x400000

emit sub.rodata
emit trans.rodata
emit dig.rodata
emit enigma.rodata
emit lorenz.rodata

emit sub.text
emit poly.text
emit trans.text
emit dig.text
emit enigma.text
emit lorenz.text
emit chao.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Hydro emits contracts for every public and private typed routine.
contracts=$(for m in "${MODULES[@]}"; do grep -hE '^(export )?function ' "${m%.asm}.hydro"; done | wc -l)
if [ "$contracts" -lt 55 ] || [ "$(printf '%s\n' "$check_out" | grep -c "$contracts proven, 0 violated, 0 unproven, 0 findings")" -ne 4 ]; then
	echo "FAIL: expected '$contracts proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: $contracts/$contracts contracts PROVEN ($((contracts * 4))/$((contracts * 4)) across 4 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 7 Classical Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/classical/substitution.hydro" as sub
import "std/crypto/classical/polyalphabetic.hydro" as poly
import "std/crypto/classical/transposition.hydro" as trans
import "std/crypto/classical/digraph.hydro" as dig
import "std/crypto/classical/enigma.hydro" as enigma
import "std/crypto/classical/lorenz.hydro" as lorenz
import "std/crypto/classical/chaocipher.hydro" as chao

region text
export function check_ffi_1(
	ap: *const sub.AffineParams,
	pp: *const poly.PolyParams,
	rp: *const trans.RailParams,
	cp: *const trans.ColumnarParams,
	adp: *const trans.AdfgvxParams,
	buf: *u8
): usize
	sub.caesar_encrypt(buf, 16, buf, 3)
	sub.caesar_decrypt(buf, 16, buf, 3)
	sub.rot13(buf, 16, buf)
	sub.rot47(buf, 16, buf)
	sub.atbash(buf, 16, buf)
	local b1: bool = sub.affine_encrypt(ap)
	local b2: bool = sub.affine_decrypt(ap)
	sub.mono_substitute(buf, 16, buf, buf)
	local pn1: usize, pb1: bool = sub.polybius_encode(buf, 16, buf, 32)
	local pn2: usize, pb2: bool = sub.polybius_decode(buf, 16, buf, 32)

	local b3: bool = poly.vigenere_encrypt(pp)
	local b4: bool = poly.vigenere_decrypt(pp)
	local b5: bool = poly.beaufort(pp)
	local b6: bool = poly.autokey_encrypt(pp)
	local b7: bool = poly.autokey_decrypt(pp)
	poly.vernam_xor(buf, 16, buf, buf)

	local b8: bool = trans.rail_fence_encrypt(rp)
	local b9: bool = trans.rail_fence_decrypt(rp)
	local b10: bool = trans.scytale_encrypt(rp)
	local b11: bool = trans.scytale_decrypt(rp)
	local b12: bool = trans.columnar_encrypt(cp)
	local b13: bool = trans.columnar_decrypt(cp)
	local an1: usize, ab1: bool = trans.adfgvx_encrypt(adp)
	local an2: usize, ab2: bool = trans.adfgvx_decrypt(adp)
	return an2
end

export function check_ffi_2(
	pfp: *const dig.PlayfairParams,
	fsp: *const dig.FourSquareParams,
	est: *enigma.EnigmaState,
	ecfg: *const enigma.EnigmaConfig,
	buf: *u8
): u8
	dig.playfair_build_key(buf, 8, buf)
	local dn1: usize, db1: bool = dig.playfair_encrypt(pfp)
	local dn2: usize, db2: bool = dig.playfair_decrypt(pfp)
	local dn3: usize, db3: bool = dig.four_square_encrypt(fsp)
	local dn4: usize, db4: bool = dig.four_square_decrypt(fsp)
	local h1: bool = dig.hill_encrypt_2x2(buf, 4, buf, buf)
	local h2: bool = dig.hill_decrypt_2x2(buf, 4, buf, buf)
	local h3: bool = dig.hill_encrypt_3x3(buf, 6, buf, buf)
	local h4: bool = dig.hill_decrypt_3x3(buf, 6, buf, buf)

	local eok: bool = enigma.init(est, ecfg)
	local ec: u8 = enigma.step_and_crypt_char(est, 65)
	enigma.process(est, buf, 16, buf)
	return ec
end

export function check_ffi_3(
	lst: *lorenz.LorenzState,
	cst: *chao.ChaoState,
	buf: *u8
): u8
	local lok: bool = lorenz.init(lst, buf, buf)
	lorenz.process_5bit(lst, buf, 16, buf)
	local ic: u8 = lorenz.ascii_to_ita2(65)
	local ac: u8 = lorenz.ita2_to_ascii(ic)

	local cok: bool = chao.init(cst, buf, buf)
	chao.encrypt(cst, buf, 16, buf)
	chao.decrypt(cst, buf, 16, buf)
	return ac
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing all 7 modules returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Dual-Arch Runtime Verification (sysv_x64 native + aapcs64 QEMU) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/abi/linux.asm" as sys
import "std/crypto/classical/substitution.hydro" as sub
import "std/crypto/classical/polyalphabetic.hydro" as poly
import "std/crypto/classical/transposition.hydro" as trans
import "std/crypto/classical/digraph.hydro" as dig
import "std/crypto/classical/enigma.hydro" as enigma
import "std/crypto/classical/lorenz.hydro" as lorenz
import "std/crypto/classical/chaocipher.hydro" as chao

org 0x400000

emit elf.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

// _memeq(a, b, len) -> 1 if equal, 0 otherwise
_memeq:
	do
		let p0 @ abi.arg0, p1 @ abi.arg1, len @ abi.arg2, rv @ abi.ret0
		let ba @ abi.t0, bb @ abi.t1
		while len ~= 0 do
			ba = mem8[p0]
			bb = mem8[p1]
			if ba ~= bb then
				rv = 0
				ret
			end
			p0 += 1
			p1 += 1
			len -= 1
		end
		rv = 1
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, idx @ abi.s3, t0 @ abi.t0, t1 @ abi.t1

		frame locals(buf1: u8[320], buf2: u8[320], buf3: u8[320], tbl1: u8[32], tbl2: u8[32], ap: sub.AffineParams, pp: poly.PolyParams, rp: trans.RailParams, cp: trans.ColumnarParams, adp: trans.AdfgvxParams, pfp: dig.PlayfairParams, fsp: dig.FourSquareParams, ecfg: enigma.EnigmaConfig, est: enigma.EnigmaState, lst: lorenz.LorenzState, lp501: u8[512], lpos: u8[16], cst: chao.ChaoState), align 16
			// ================================================================
			// 1. SUBSTITUTION: Caesar, ROT13, ROT47, Atbash, Affine, Mono, Polybius
			// ================================================================
			addr_stack @p0, frame.buf1
			addr_stack @p1, frame.buf2

			// Caesar shift=3
			addr.near @a0, str_hello
			a1 = 17
			a2 = p0
			a3 = 3
			invoke sub.caesar_encrypt
			a0 = p0
			addr.near @a1, str_hello_c3
			a2 = 17
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 1
				invoke _exit_code
			end
			a0 = p0
			a1 = 17
			a2 = p1
			a3 = 3
			invoke sub.caesar_decrypt
			a0 = p1
			addr.near @a1, str_hello
			a2 = 17
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 2
				invoke _exit_code
			end

			// ROT13
			addr.near @a0, str_hello
			a1 = 17
			a2 = p0
			invoke sub.rot13
			a0 = p0
			addr.near @a1, str_hello_r13
			a2 = 17
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 3
				invoke _exit_code
			end
			a0 = p0
			a1 = 17
			a2 = p1
			invoke sub.rot13
			a0 = p1
			addr.near @a1, str_hello
			a2 = 17
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 4
				invoke _exit_code
			end

			// ROT47
			addr.near @a0, str_hello
			a1 = 17
			a2 = p0
			invoke sub.rot47
			a0 = p0
			a1 = 17
			a2 = p1
			invoke sub.rot47
			a0 = p1
			addr.near @a1, str_hello
			a2 = 17
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 5
				invoke _exit_code
			end

			// Atbash
			addr.near @a0, str_atb_in
			a1 = 10
			a2 = p0
			invoke sub.atbash
			a0 = p0
			addr.near @a1, str_atb_out
			a2 = 10
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 6
				invoke _exit_code
			end

			// Affine (a=5, b=8): "AFFINECIPHER" -> "IHHWVCSWFRCP"
			addr_stack @p2, frame.ap
			addr.near @t0, str_aff_in
			mem64[p2 + sub.AffineParams.src] = t0
			t0 = 12
			mem64[p2 + sub.AffineParams.len] = t0
			mem64[p2 + sub.AffineParams.dst] = p0
			t0 = 5
			mem32[p2 + sub.AffineParams.a] = t0
			t0 = 8
			mem32[p2 + sub.AffineParams.b] = t0
			a0 = p2
			invoke sub.affine_encrypt
			if rv0 ~= 1 then
				a0 = 7
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, str_aff_out
			a2 = 12
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 8
				invoke _exit_code
			end
			mem64[p2 + sub.AffineParams.src] = p0
			mem64[p2 + sub.AffineParams.dst] = p1
			a0 = p2
			invoke sub.affine_decrypt
			if rv0 ~= 1 then
				a0 = 9
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, str_aff_in
			a2 = 12
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 10
				invoke _exit_code
			end

			// Affine negative: reject gcd(a, 26) != 1 (a=2 and a=13)
			t0 = 2
			mem32[p2 + sub.AffineParams.a] = t0
			a0 = p2
			invoke sub.affine_encrypt
			if rv0 ~= 0 then
				a0 = 11
				invoke _exit_code
			end
			t0 = 13
			mem32[p2 + sub.AffineParams.a] = t0
			a0 = p2
			invoke sub.affine_decrypt
			if rv0 ~= 0 then
				a0 = 12
				invoke _exit_code
			end

			// Monoalphabetic substitute (reversed alphabet == Atbash)
			addr.near @a0, str_atb_in
			a1 = 10
			a2 = p0
			addr.near @a3, str_rev_alpha
			invoke sub.mono_substitute
			a0 = p0
			addr.near @a1, str_atb_out
			a2 = 10
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 13
				invoke _exit_code
			end

			// Polybius 5x5: "HELLO" -> "2315313134" -> "HELLO"
			addr.near @a0, str_poly_in
			a1 = 5
			a2 = p0
			a3 = 32
			invoke sub.polybius_encode
			if rv1 ~= 1 then
				a0 = 14
				invoke _exit_code
			end
			if rv0 ~= 10 then
				a0 = 15
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, str_poly_out
			a2 = 10
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 16
				invoke _exit_code
			end
			a0 = p0
			a1 = 10
			a2 = p1
			a3 = 32
			invoke sub.polybius_decode
			if rv1 ~= 1 then
				a0 = 17
				invoke _exit_code
			end
			if rv0 ~= 5 then
				a0 = 18
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, str_poly_in
			a2 = 5
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 19
				invoke _exit_code
			end

			// ================================================================
			// 2. POLYALPHABETIC: Vigenere, Beaufort, Autokey, Vernam XOR
			// ================================================================
			addr_stack @p2, frame.pp

			// Vigenere: key "LEMON", "ATTACKATDAWN" -> "LXFOPVEFRNHR"
			addr.near @t0, str_vig_in
			mem64[p2 + poly.PolyParams.src] = t0
			t0 = 12
			mem64[p2 + poly.PolyParams.len] = t0
			mem64[p2 + poly.PolyParams.dst] = p0
			addr.near @t0, str_vig_key
			mem64[p2 + poly.PolyParams.key] = t0
			t0 = 5
			mem64[p2 + poly.PolyParams.key_len] = t0
			a0 = p2
			invoke poly.vigenere_encrypt
			if rv0 ~= 1 then
				a0 = 20
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, str_vig_out
			a2 = 12
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 21
				invoke _exit_code
			end
			mem64[p2 + poly.PolyParams.src] = p0
			mem64[p2 + poly.PolyParams.dst] = p1
			a0 = p2
			invoke poly.vigenere_decrypt
			if rv0 ~= 1 then
				a0 = 22
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, str_vig_in
			a2 = 12
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 23
				invoke _exit_code
			end

			// Beaufort (reciprocal): key "FORTIFICATION", "DEFENDTHEEASTWALLOFTHECASTLE" -> "CKMPVCPVWPIWUJOGIUAPVWRIWUUK"
			addr.near @t0, str_bft_in
			mem64[p2 + poly.PolyParams.src] = t0
			t0 = 28
			mem64[p2 + poly.PolyParams.len] = t0
			mem64[p2 + poly.PolyParams.dst] = p0
			addr.near @t0, str_bft_key
			mem64[p2 + poly.PolyParams.key] = t0
			t0 = 13
			mem64[p2 + poly.PolyParams.key_len] = t0
			a0 = p2
			invoke poly.beaufort
			if rv0 ~= 1 then
				a0 = 24
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, str_bft_out
			a2 = 28
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 25
				invoke _exit_code
			end
			mem64[p2 + poly.PolyParams.src] = p0
			mem64[p2 + poly.PolyParams.dst] = p1
			a0 = p2
			invoke poly.beaufort
			if rv0 ~= 1 then
				a0 = 26
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, str_bft_in
			a2 = 28
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 27
				invoke _exit_code
			end

			// Autokey: key "QUEENLY", "ATTACKATDAWN" -> "QNXEPVYTWTWP"
			addr.near @t0, str_vig_in
			mem64[p2 + poly.PolyParams.src] = t0
			t0 = 12
			mem64[p2 + poly.PolyParams.len] = t0
			mem64[p2 + poly.PolyParams.dst] = p0
			addr.near @t0, str_auto_key
			mem64[p2 + poly.PolyParams.key] = t0
			t0 = 7
			mem64[p2 + poly.PolyParams.key_len] = t0
			a0 = p2
			invoke poly.autokey_encrypt
			if rv0 ~= 1 then
				a0 = 28
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, str_auto_out
			a2 = 12
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 29
				invoke _exit_code
			end
			mem64[p2 + poly.PolyParams.src] = p0
			mem64[p2 + poly.PolyParams.dst] = p1
			a0 = p2
			invoke poly.autokey_decrypt
			if rv0 ~= 1 then
				a0 = 30
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, str_vig_in
			a2 = 12
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 31
				invoke _exit_code
			end

			// Vernam XOR round-trip
			addr.near @a0, str_hello
			a1 = 17
			addr.near @a2, str_rev_alpha
			a3 = p0
			invoke poly.vernam_xor
			a0 = p0
			a1 = 17
			addr.near @a2, str_rev_alpha
			a3 = p1
			invoke poly.vernam_xor
			a0 = p1
			addr.near @a1, str_hello
			a2 = 17
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 32
				invoke _exit_code
			end

			// ================================================================
			// 3. TRANSPOSITION: Rail Fence, Scytale, Columnar, ADFGVX
			// ================================================================
			addr_stack @p2, frame.rp

			// Rail Fence (rails=3): "WEAREDISCOVEREDFLEEATONCE" -> "WECRLTEERDSOEEFEAOCAIVDEN"
			addr.near @t0, str_rf_in
			mem64[p2 + trans.RailParams.src] = t0
			t0 = 25
			mem64[p2 + trans.RailParams.len] = t0
			mem64[p2 + trans.RailParams.dst] = p0
			t0 = 3
			mem64[p2 + trans.RailParams.rails] = t0
			a0 = p2
			invoke trans.rail_fence_encrypt
			if rv0 ~= 1 then
				a0 = 33
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, str_rf_out
			a2 = 25
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 34
				invoke _exit_code
			end
			mem64[p2 + trans.RailParams.src] = p0
			mem64[p2 + trans.RailParams.dst] = p1
			a0 = p2
			invoke trans.rail_fence_decrypt
			if rv0 ~= 1 then
				a0 = 35
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, str_rf_in
			a2 = 25
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 36
				invoke _exit_code
			end

			// Rail Fence reject rails < 2
			t0 = 1
			mem64[p2 + trans.RailParams.rails] = t0
			a0 = p2
			invoke trans.rail_fence_encrypt
			if rv0 ~= 0 then
				a0 = 37
				invoke _exit_code
			end

			// Scytale (cols=4): "IAMHURTVERYBADLYHELP" -> "IUEAHARRDEMTYLLHVBYP"
			addr.near @t0, str_scy_in
			mem64[p2 + trans.RailParams.src] = t0
			t0 = 20
			mem64[p2 + trans.RailParams.len] = t0
			mem64[p2 + trans.RailParams.dst] = p0
			t0 = 4
			mem64[p2 + trans.RailParams.rails] = t0
			a0 = p2
			invoke trans.scytale_encrypt
			if rv0 ~= 1 then
				a0 = 38
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, str_scy_out
			a2 = 20
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 39
				invoke _exit_code
			end
			mem64[p2 + trans.RailParams.src] = p0
			mem64[p2 + trans.RailParams.dst] = p1
			a0 = p2
			invoke trans.scytale_decrypt
			if rv0 ~= 1 then
				a0 = 40
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, str_scy_in
			a2 = 20
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 41
				invoke _exit_code
			end

			// Columnar Transposition (key "BANANA" with duplicate chars!)
			addr_stack @p2, frame.cp
			addr.near @t0, str_rf_in
			mem64[p2 + trans.ColumnarParams.src] = t0
			t0 = 25
			mem64[p2 + trans.ColumnarParams.len] = t0
			mem64[p2 + trans.ColumnarParams.dst] = p0
			addr.near @t0, str_col_key
			mem64[p2 + trans.ColumnarParams.key] = t0
			t0 = 6
			mem64[p2 + trans.ColumnarParams.key_len] = t0
			a0 = p2
			invoke trans.columnar_encrypt
			if rv0 ~= 1 then
				a0 = 42
				invoke _exit_code
			end
			mem64[p2 + trans.ColumnarParams.src] = p0
			mem64[p2 + trans.ColumnarParams.dst] = p1
			a0 = p2
			invoke trans.columnar_decrypt
			if rv0 ~= 1 then
				a0 = 43
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, str_rf_in
			a2 = 25
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 44
				invoke _exit_code
			end

			// ADFGVX: grid "PH0QG64MEA1YL2NOFDXKR3CVS5ZW7BJ9UTI8", key "GERMAN", "ATTACKAT1200AM"
			addr_stack @p2, frame.adp
			addr.near @t0, str_adfgvx_in
			mem64[p2 + trans.AdfgvxParams.src] = t0
			t0 = 14
			mem64[p2 + trans.AdfgvxParams.len] = t0
			mem64[p2 + trans.AdfgvxParams.dst] = p0
			t0 = 64
			mem64[p2 + trans.AdfgvxParams.dst_cap] = t0
			addr.near @t0, str_adfgvx_grid
			mem64[p2 + trans.AdfgvxParams.grid36] = t0
			addr.near @t0, str_adfgvx_key
			mem64[p2 + trans.AdfgvxParams.key] = t0
			t0 = 6
			mem64[p2 + trans.AdfgvxParams.key_len] = t0
			a0 = p2
			invoke trans.adfgvx_encrypt
			if rv1 ~= 1 then
				a0 = 45
				invoke _exit_code
			end
			if rv0 ~= 28 then
				a0 = 46
				invoke _exit_code
			end
			mem64[p2 + trans.AdfgvxParams.src] = p0
			t0 = 28
			mem64[p2 + trans.AdfgvxParams.len] = t0
			mem64[p2 + trans.AdfgvxParams.dst] = p1
			a0 = p2
			invoke trans.adfgvx_decrypt
			if rv1 ~= 1 then
				a0 = 47
				invoke _exit_code
			end
			if rv0 ~= 14 then
				a0 = 48
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, str_adfgvx_in
			a2 = 14
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 49
				invoke _exit_code
			end

			// ================================================================
			// 4. DIGRAPH & MATRIX: Playfair, Four-Square, Hill 2x2, Hill 3x3
			// ================================================================
			// Playfair: key "PLAYFAIR EXAMPLE", "HIDETHEGOLDINTHETREESTUMP" -> "BMODZBXDNABEKUDMUIXMMOUVIF"
			addr.near @a0, str_pf_key
			a1 = 16
			addr_stack @a2, frame.tbl1
			invoke dig.playfair_build_key

			addr_stack @p2, frame.pfp
			addr.near @t0, str_pf_in
			mem64[p2 + dig.PlayfairParams.src] = t0
			t0 = 25
			mem64[p2 + dig.PlayfairParams.len] = t0
			mem64[p2 + dig.PlayfairParams.dst] = p0
			t0 = 64
			mem64[p2 + dig.PlayfairParams.dst_cap] = t0
			addr_stack @t0, frame.tbl1
			mem64[p2 + dig.PlayfairParams.table25] = t0
			a0 = p2
			invoke dig.playfair_encrypt
			if rv1 ~= 1 then
				a0 = 50
				invoke _exit_code
			end
			if rv0 ~= 26 then
				a0 = 51
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, str_pf_out
			a2 = 26
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 52
				invoke _exit_code
			end
			mem64[p2 + dig.PlayfairParams.src] = p0
			t0 = 26
			mem64[p2 + dig.PlayfairParams.len] = t0
			mem64[p2 + dig.PlayfairParams.dst] = p1
			a0 = p2
			invoke dig.playfair_decrypt
			if rv1 ~= 1 then
				a0 = 53
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, str_pf_dec
			a2 = 26
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 54
				invoke _exit_code
			end

			// Four-Square: keys "EXAMPLE", "KEYWORD", "HELPMEOBIWANKENOBI" -> "FYGMKYHOBXMFKKKIMD"
			addr.near @a0, str_fs_k1
			a1 = 7
			addr_stack @a2, frame.tbl1
			invoke dig.playfair_build_key
			addr.near @a0, str_fs_k2
			a1 = 7
			addr_stack @a2, frame.tbl2
			invoke dig.playfair_build_key

			addr_stack @p2, frame.fsp
			addr.near @t0, str_fs_in
			mem64[p2 + dig.FourSquareParams.src] = t0
			t0 = 18
			mem64[p2 + dig.FourSquareParams.len] = t0
			mem64[p2 + dig.FourSquareParams.dst] = p0
			t0 = 64
			mem64[p2 + dig.FourSquareParams.dst_cap] = t0
			addr_stack @t0, frame.tbl1
			mem64[p2 + dig.FourSquareParams.top_right25] = t0
			addr_stack @t0, frame.tbl2
			mem64[p2 + dig.FourSquareParams.bot_left25] = t0
			a0 = p2
			invoke dig.four_square_encrypt
			if rv1 ~= 1 then
				a0 = 55
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, str_fs_out
			a2 = 18
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 56
				invoke _exit_code
			end
			mem64[p2 + dig.FourSquareParams.src] = p0
			mem64[p2 + dig.FourSquareParams.dst] = p1
			a0 = p2
			invoke dig.four_square_decrypt
			if rv1 ~= 1 then
				a0 = 57
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, str_fs_in
			a2 = 18
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 58
				invoke _exit_code
			end

			// Hill 2x2: mat=[3,3,2,5], "HELP" -> "HIAT" -> "HELP"
			addr.near @a0, str_h2_in
			a1 = 4
			a2 = p0
			addr.near @a3, mat_h2_ok
			invoke dig.hill_encrypt_2x2
			if rv0 ~= 1 then
				a0 = 59
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, str_h2_out
			a2 = 4
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 60
				invoke _exit_code
			end
			a0 = p0
			a1 = 4
			a2 = p1
			addr.near @a3, mat_h2_ok
			invoke dig.hill_decrypt_2x2
			if rv0 ~= 1 then
				a0 = 61
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, str_h2_in
			a2 = 4
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 62
				invoke _exit_code
			end
			// Reject non-invertible 2x2 matrix (det=0)
			addr.near @a0, str_h2_in
			a1 = 4
			a2 = p0
			addr.near @a3, mat_h2_bad
			invoke dig.hill_encrypt_2x2
			if rv0 ~= 0 then
				a0 = 63
				invoke _exit_code
			end

			// Hill 3x3: GYBNQKURP, "ACT" -> "POH" -> "ACT"
			addr.near @a0, str_h3_in
			a1 = 3
			a2 = p0
			addr.near @a3, mat_h3_ok
			invoke dig.hill_encrypt_3x3
			if rv0 ~= 1 then
				a0 = 64
				invoke _exit_code
			end
			a0 = p0
			addr.near @a1, str_h3_out
			a2 = 3
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 65
				invoke _exit_code
			end
			a0 = p0
			a1 = 3
			a2 = p1
			addr.near @a3, mat_h3_ok
			invoke dig.hill_decrypt_3x3
			if rv0 ~= 1 then
				a0 = 66
				invoke _exit_code
			end
			a0 = p1
			addr.near @a1, str_h3_in
			a2 = 3
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 67
				invoke _exit_code
			end
			// Reject non-invertible 3x3 matrix
			addr.near @a0, str_h3_in
			a1 = 3
			a2 = p0
			addr.near @a3, mat_h3_bad
			invoke dig.hill_decrypt_3x3
			if rv0 ~= 0 then
				a0 = 68
				invoke _exit_code
			end

			// ================================================================
			// 5. ENIGMA I / M3 / M4 AUTHENTIC HISTORICAL VECTORS
			// ================================================================
			addr_stack @p2, frame.ecfg
			// Zero ecfg (42 bytes)
			idx = 0
			t0 = 0
			while idx <u 42 do
				mem8[p2 + idx] = t0
				idx += 1
			end

			// (a) Enigma I: Rotors I-II-III, UKW-B, Ring AAA, Pos AAA: "AAAAA" -> "BDZGO"
			t0 = enigma.Rotor.I
			mem8[p2 + 0] = t0
			t0 = enigma.Rotor.II
			mem8[p2 + 1] = t0
			t0 = enigma.Rotor.III
			mem8[p2 + 2] = t0
			t0 = enigma.Reflector.UKW_B
			mem8[p2 + enigma.EnigmaConfig.reflector] = t0
			t0 = 0
			mem8[p2 + enigma.EnigmaConfig.is_m4] = t0

			addr_stack @a0, frame.est
			a1 = p2
			invoke enigma.init
			if rv0 ~= 1 then
				a0 = 70
				invoke _exit_code
			end
			addr_stack @a0, frame.est
			addr.near @a1, str_enigma_in
			a2 = 5
			a3 = p0
			invoke enigma.process
			a0 = p0
			addr.near @a1, str_enigma_out
			a2 = 5
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 71
				invoke _exit_code
			end

			// (b) Exact Double-Stepping Anomaly: ADU -> ADV -> AEW -> BFX
			t0 = 0
			mem8[p2 + enigma.EnigmaConfig.pos + 0] = t0	// A
			t0 = 3
			mem8[p2 + enigma.EnigmaConfig.pos + 1] = t0	// D
			t0 = 20
			mem8[p2 + enigma.EnigmaConfig.pos + 2] = t0	// U
			addr_stack @a0, frame.est
			a1 = p2
			invoke enigma.init

			// Step 1 -> ADV (0, 3, 21)
			addr_stack @a0, frame.est
			a1 = 65
			invoke enigma.step_and_crypt_char
			addr_stack @t1, frame.est
			t1 += enigma.EnigmaState.pos
			t0 = mem8[t1 + 0]
			if t0 ~= 0 then
				a0 = 72
				invoke _exit_code
			end
			t0 = mem8[t1 + 1]
			if t0 ~= 3 then
				a0 = 73
				invoke _exit_code
			end
			t0 = mem8[t1 + 2]
			if t0 ~= 21 then
				a0 = 74
				invoke _exit_code
			end

			// Step 2 -> AEW (0, 4, 22)
			addr_stack @a0, frame.est
			a1 = 65
			invoke enigma.step_and_crypt_char
			addr_stack @t1, frame.est
			t1 += enigma.EnigmaState.pos
			t0 = mem8[t1 + 0]
			if t0 ~= 0 then
				a0 = 75
				invoke _exit_code
			end
			t0 = mem8[t1 + 1]
			if t0 ~= 4 then
				a0 = 76
				invoke _exit_code
			end
			t0 = mem8[t1 + 2]
			if t0 ~= 22 then
				a0 = 77
				invoke _exit_code
			end

			// Step 3 -> BFX (1, 5, 23) — middle rotor double-steps!
			addr_stack @a0, frame.est
			a1 = 65
			invoke enigma.step_and_crypt_char
			addr_stack @t1, frame.est
			t1 += enigma.EnigmaState.pos
			t0 = mem8[t1 + 0]
			if t0 ~= 1 then
				a0 = 78
				invoke _exit_code
			end
			t0 = mem8[t1 + 1]
			if t0 ~= 5 then
				a0 = 79
				invoke _exit_code
			end
			t0 = mem8[t1 + 2]
			if t0 ~= 23 then
				a0 = 80
				invoke _exit_code
			end

			// (c) Operation Barbarossa (1941) authentic vector:
			// Rotors II-IV-V, UKW-B, Ring BUL (1,20,11), Pos BLA (1,11,0), Plugboard AV BS CG DL FU HZ IN KM OW RX
			t0 = enigma.Rotor.II
			mem8[p2 + 0] = t0
			t0 = enigma.Rotor.IV
			mem8[p2 + 1] = t0
			t0 = enigma.Rotor.V
			mem8[p2 + 2] = t0
			t0 = 1
			mem8[p2 + enigma.EnigmaConfig.rings + 0] = t0
			t0 = 20
			mem8[p2 + enigma.EnigmaConfig.rings + 1] = t0
			t0 = 11
			mem8[p2 + enigma.EnigmaConfig.rings + 2] = t0
			t0 = 1
			mem8[p2 + enigma.EnigmaConfig.pos + 0] = t0
			t0 = 11
			mem8[p2 + enigma.EnigmaConfig.pos + 1] = t0
			t0 = 0
			mem8[p2 + enigma.EnigmaConfig.pos + 2] = t0
			t0 = enigma.Reflector.UKW_B
			mem8[p2 + enigma.EnigmaConfig.reflector] = t0
			t0 = 0
			mem8[p2 + enigma.EnigmaConfig.is_m4] = t0
			addr.near @a2, barb_plug
			idx = 0
			while idx <u 26 do
				t0 = mem8[a2 + idx]
				t1 = p2
				t1 += enigma.EnigmaConfig.plugboard
				mem8[t1 + idx] = t0
				idx += 1
			end

			addr_stack @a0, frame.est
			a1 = p2
			invoke enigma.init
			if rv0 ~= 1 then
				a0 = 81
				invoke _exit_code
			end
			addr_stack @a0, frame.est
			addr.near @a1, str_barb_ct
			a2 = 15
			a3 = p0
			invoke enigma.process
			a0 = p0
			addr.near @a1, str_barb_pt
			a2 = 15
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 82
				invoke _exit_code
			end

			// (d) Enigma M4 compatibility + reciprocity: Beta-I-II-III + UKW-B-Thin (Ring AAAA, Pos AAAA) == M3 "BDZGO"!
			idx = 0
			t0 = 0
			while idx <u 42 do
				mem8[p2 + idx] = t0
				idx += 1
			end
			t0 = enigma.Rotor.BETA
			mem8[p2 + 0] = t0
			t0 = enigma.Rotor.I
			mem8[p2 + 1] = t0
			t0 = enigma.Rotor.II
			mem8[p2 + 2] = t0
			t0 = enigma.Rotor.III
			mem8[p2 + 3] = t0
			t0 = enigma.Reflector.UKW_B_THIN
			mem8[p2 + enigma.EnigmaConfig.reflector] = t0
			t0 = 1
			mem8[p2 + enigma.EnigmaConfig.is_m4] = t0

			addr_stack @a0, frame.est
			a1 = p2
			invoke enigma.init
			if rv0 ~= 1 then
				a0 = 83
				invoke _exit_code
			end
			addr_stack @a0, frame.est
			addr.near @a1, str_enigma_in
			a2 = 5
			a3 = p0
			invoke enigma.process
			a0 = p0
			addr.near @a1, str_enigma_out
			a2 = 5
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 84
				invoke _exit_code
			end
			// Re-init & decrypt "BDZGO" -> "AAAAA" (M4 reciprocity)
			addr_stack @a0, frame.est
			a1 = p2
			invoke enigma.init
			addr_stack @a0, frame.est
			a1 = p0
			a2 = 5
			a3 = p1
			invoke enigma.process
			a0 = p1
			addr.near @a1, str_enigma_in
			a2 = 5
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 85
				invoke _exit_code
			end

			// ================================================================
			// 6. LORENZ SZ40/42: 12-wheel stepping, mu61/mu37 psi-gating, 300-symbol reciprocity & ITA2
			// ================================================================
			addr_stack @p2, frame.lp501
			// Deterministic non-trivial 501 pin pattern
			idx = 0
			while idx <u 501 do
				t0 = idx
				t1 = idx
				t1 >>= 2
				t0 ~= t1
				t1 = idx
				t1 >>= 5
				t0 += t1
				t0 &= 1
				mem8[p2 + idx] = t0
				idx += 1
			end
			// Force mu61[0]=0, mu37[0]=0 for first step psi-gating check, mu61[1]=1, mu37[1]=1
			t0 = 0
			mem8[p2 + 403] = t0	// mu61[0] = 0
			mem8[p2 + 464] = t0	// mu37[0] = 0 -> psi wheels MUST NOT step on char 0!
			t0 = 1
			mem8[p2 + 404] = t0	// mu61[1] = 1 -> mu37 steps on char 1
			mem8[p2 + 465] = t0	// mu37[1] = 1 -> psi wheels step on char 2!

			addr_stack @a2, frame.lpos
			idx = 0
			t0 = 0
			while idx <u 12 do
				mem8[a2 + idx] = t0
				idx += 1
			end

			// Prepare 300 5-bit symbols in buf3
			addr_stack @a3, frame.buf3
			idx = 0
			while idx <u 300 do
				t0 = idx
				t0 &= 31
				mem8[a3 + idx] = t0
				idx += 1
			end

			// Step 1 char and verify mu37[0]==0 gated Psi wheels (pos[5..9] stay 0) while Chi[0..4] & mu61 stepped to 1!
			addr_stack @a0, frame.lst
			a1 = p2
			addr_stack @a2, frame.lpos
			invoke lorenz.init
			if rv0 ~= 1 then
				a0 = 90
				invoke _exit_code
			end
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.buf3
			a2 = 1
			a3 = p0
			invoke lorenz.process_5bit

			addr_stack @t1, frame.lst
			t1 += lorenz.LorenzState.pos
			t0 = mem8[t1 + 0]	// chi0 == 1
			if t0 ~= 1 then
				a0 = 91
				invoke _exit_code
			end
			t0 = mem8[t1 + 5]	// psi0 == 0 (gated by mu37[0]==0!)
			if t0 ~= 0 then
				a0 = 92
				invoke _exit_code
			end
			t0 = mem8[t1 + 10]	// mu61 == 1
			if t0 ~= 1 then
				a0 = 93
				invoke _exit_code
			end
			t0 = mem8[t1 + 11]	// mu37 == 0 (gated by mu61[0]==0!)
			if t0 ~= 0 then
				a0 = 94
				invoke _exit_code
			end

			// Full 300-symbol encrypt + re-init + decrypt reciprocity!
			addr_stack @a0, frame.lst
			a1 = p2
			addr_stack @a2, frame.lpos
			invoke lorenz.init
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.buf3
			a2 = 300
			a3 = p0
			invoke lorenz.process_5bit

			addr_stack @a0, frame.lst
			a1 = p2
			addr_stack @a2, frame.lpos
			invoke lorenz.init
			addr_stack @a0, frame.lst
			a1 = p0
			a2 = 300
			a3 = p1
			invoke lorenz.process_5bit

			a0 = p1
			addr_stack @a1, frame.buf3
			a2 = 300
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 95
				invoke _exit_code
			end

			// ITA2 round-trip on A..Z
			idx = 65
			while idx <=u 90 do
				a0 = idx
				invoke lorenz.ascii_to_ita2
				if rv0 >=u 32 then
					a0 = 96
					invoke _exit_code
				end
				a0 = rv0
				invoke lorenz.ita2_to_ascii
				if rv0 ~= idx then
					a0 = 97
					invoke _exit_code
				end
				idx += 1
			end

			// ================================================================
			// 7. CHAOCIPHER: Exact John F. Byrne 1918 Exhibit 1 Vector
			// ================================================================
			addr_stack @a0, frame.cst
			addr.near @a1, str_chao_left
			addr.near @a2, str_chao_right
			invoke chao.init
			if rv0 ~= 1 then
				a0 = 100
				invoke _exit_code
			end
			addr_stack @a0, frame.cst
			addr.near @a1, str_chao_pt
			a2 = 28
			a3 = p0
			invoke chao.encrypt
			a0 = p0
			addr.near @a1, str_chao_ct
			a2 = 28
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 101
				invoke _exit_code
			end

			// Re-init & decrypt Exhibit 1 ciphertext -> plaintext
			addr_stack @a0, frame.cst
			addr.near @a1, str_chao_left
			addr.near @a2, str_chao_right
			invoke chao.init
			addr_stack @a0, frame.cst
			a1 = p0
			a2 = 28
			a3 = p1
			invoke chao.decrypt
			a0 = p1
			addr.near @a1, str_chao_pt
			a2 = 28
			invoke _memeq
			if rv0 ~= 1 then
				a0 = 102
				invoke _exit_code
			end

			// All checks passed!
			a0 = 0
			invoke _exit_code
		end
	end

// Test vectors
str_hello:
	byte "Hello, World! 123"
str_hello_c3:
	byte "Khoor, Zruog! 123"
str_hello_r13:
	byte "Uryyb, Jbeyq! 123"
str_atb_in:
	byte "AbCdEfZyXw"
str_atb_out:
	byte "ZyXwVuAbCd"
str_rev_alpha:
	byte "ZYXWVUTSRQPONMLKJIHGFEDCBA"
str_aff_in:
	byte "AFFINECIPHER"
str_aff_out:
	byte "IHHWVCSWFRCP"
str_poly_in:
	byte "HELLO"
str_poly_out:
	byte "2315313134"
str_vig_in:
	byte "ATTACKATDAWN"
str_vig_key:
	byte "LEMON"
str_vig_out:
	byte "LXFOPVEFRNHR"
str_bft_in:
	byte "DEFENDTHEEASTWALLOFTHECASTLE"
str_bft_key:
	byte "FORTIFICATION"
str_bft_out:
	byte "CKMPVCPVWPIWUJOGIUAPVWRIWUUK"
str_auto_key:
	byte "QUEENLY"
str_auto_out:
	byte "QNXEPVYTWTWP"
str_rf_in:
	byte "WEAREDISCOVEREDFLEEATONCE"
str_rf_out:
	byte "WECRLTEERDSOEEFEAOCAIVDEN"
str_scy_in:
	byte "IAMHURTVERYBADLYHELP"
str_scy_out:
	byte "IUEAHARRDEMTYLLHVBYP"
str_col_key:
	byte "BANANA"
str_adfgvx_in:
	byte "ATTACKAT1200AM"
str_adfgvx_grid:
	byte "PH0QG64MEA1YL2NOFDXKR3CVS5ZW7BJ9UTI8"
str_adfgvx_key:
	byte "GERMAN"
str_pf_key:
	byte "PLAYFAIR EXAMPLE"
str_pf_in:
	byte "HIDETHEGOLDINTHETREESTUMP"
str_pf_out:
	byte "BMODZBXDNABEKUDMUIXMMOUVIF"
str_pf_dec:
	byte "HIDETHEGOLDINTHETREXESTUMP"
str_fs_k1:
	byte "EXAMPLE"
str_fs_k2:
	byte "KEYWORD"
str_fs_in:
	byte "HELPMEOBIWANKENOBI"
str_fs_out:
	byte "FYNFNEHWBXAFFOKHMD"
str_h2_in:
	byte "HELP"
str_h2_out:
	byte "HIAT"
mat_h2_ok:
	byte 3, 3, 2, 5
mat_h2_bad:
	byte 2, 4, 1, 2
str_h3_in:
	byte "ACT"
str_h3_out:
	byte "POH"
mat_h3_ok:
	byte 6, 24, 1, 13, 16, 10, 20, 17, 15
mat_h3_bad:
	byte 2, 4, 6, 1, 2, 3, 0, 0, 1
str_enigma_in:
	byte "AAAAA"
str_enigma_out:
	byte "BDZGO"
// Operation Barbarossa (1941) plugboard: AV BS CG DL FU HZ IN KM OW RX
// A=0<->V=21, B=1<->S=18, C=2<->G=6, D=3<->L=11, F=5<->U=20, H=7<->Z=25, I=8<->N=13, K=10<->M=12, O=14<->W=22, R=17<->X=23
barb_plug:
	byte 21, 18, 6, 11, 4, 20, 2, 25, 13, 9, 12, 3, 10, 8, 22, 15, 16, 23, 1, 19, 5, 0, 14, 17, 24, 7
str_barb_ct:
	byte "EDPUDNRGYSZRCXN"
str_barb_pt:
	byte "AUFKLXABTEILUNG"
str_chao_left:
	byte "HXUCZVAMDSLKPEFJRIGTWOBNYQ"
str_chao_right:
	byte "PTLNBQDEOYSFAVZKGJRIHWXUMC"
str_chao_pt:
	byte "WELLDONEISBETTERTHANWELLSAID"
str_chao_ct:
	byte "OAHQHCNYNXTSZJRRHJBYHQKSOUJY"

emit sub.rodata
emit trans.rodata
emit dig.rodata
emit enigma.rodata
emit lorenz.rodata

emit sub.text
emit poly.text
emit trans.text
emit dig.text
emit enigma.text
emit lorenz.text
emit chao.text

_text_end:
align 4096
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime verification (all 7 modules + historical Enigma/Lorenz/Chaocipher vectors)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime verification (all 7 modules + historical Enigma/Lorenz/Chaocipher vectors)!"

echo "ALL TESTS PASSED: tests/test_std_crypto_classical.sh"
