#!/usr/bin/env bash
# tests/test_std_compress_legacy_b.sh — Dual-Arch Verification Suite for Classic/Historical Compressors:
#   std/compress/legacy/arith.hydro
#   std/compress/legacy/lzh.hydro
#   std/compress/legacy/pkzip_legacy.hydro
#   std/compress/legacy/ppmd.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_compress_legacy_b.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_compress_legacy_b.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/compress/legacy/arith.hydro
	std/compress/legacy/lzh.hydro
	std/compress/legacy/pkzip_legacy.hydro
	std/compress/legacy/ppmd.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/legacy/arith.hydro" as arith
import "std/compress/legacy/lzh.hydro" as lzh
import "std/compress/legacy/pkzip_legacy.hydro" as pkz
import "std/compress/legacy/ppmd.hydro" as ppmd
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
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
	summary=$(printf '%s\n' "$out" | grep -m1 '^# check summary:')
	echo "  $m: $summary (x4 targets)"
done
echo "PASS: all 4 modules passed direct check with 0 violated, 0 unproven, 0 findings on all 4 targets."

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Check Importing All 4 Legacy Compression Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/compress/legacy/arith.hydro" as arith
import "std/compress/legacy/lzh.hydro" as lzh
import "std/compress/legacy/pkzip_legacy.hydro" as pkz
import "std/compress/legacy/ppmd.hydro" as ppmd

region text
export function check_all_ffi(
	ap: *const arith.ArithParams,
	lp: *const lzh.LzhParams,
	zp: *const pkz.PkzipLegacyParams,
	pp: *const ppmd.PpmdParams
): usize
	local s1: usize = arith.scratch_size(1)
	local a_c: usize, a_ok1: bool = arith.compress(ap)
	local a_d: usize, a_ok2: bool = arith.decompress(ap)

	local s2: usize = lzh.scratch_size(5)
	local l_c: usize, l_ok1: bool = lzh.compress(lp)
	local l_d: usize, l_ok2: bool = lzh.decompress(lp)

	local s3: usize = pkz.scratch_size()
	local z1_c: usize, z1_ok: bool = pkz.shrink_compress(zp)
	local z1_d: usize, z1_dok: bool = pkz.shrink_decompress(zp)
	local z2_c: usize, z2_ok: bool = pkz.reduce_compress(zp)
	local z2_d: usize, z2_dok: bool = pkz.reduce_decompress(zp)
	local z3_c: usize, z3_ok: bool = pkz.implode_compress(zp)
	local z3_d: usize, z3_dok: bool = pkz.implode_decompress(zp)

	local s4: usize = ppmd.min_scratch_size()
	local p_c: usize, p_ok1: bool = ppmd.compress(pp)
	local p_d: usize, p_ok2: bool = ppmd.decompress(pp)

	if a_ok1 and a_ok2 and l_ok1 and l_ok2 and z1_ok and z1_dok and z2_ok and z2_dok and z3_ok and z3_dok and p_ok1 and p_ok2 then
		return s1 + s2 + s3 + s4 + a_c + a_d + l_c + l_d + z1_c + z1_d + z2_c + z2_d + z3_c + z3_d + p_c + p_d
	end
	return 0
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "  hydro check: $hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q 'ok'; then
		echo "FAIL: hydro check did not report ok"
		exit 1
	fi
	echo "PASS: Hydro FFI check passed for all 4 modules!"
fi

echo "=== 4. Build Dual-Arch Runtime Harness (x86_64 + AArch64) ==="
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/enc/bitstream.hydro" as bs
import "std/enc/huffman.hydro" as huff
import "std/enc/range_coder.hydro" as rc
import "std/compress/legacy/arith.hydro" as arith
import "std/compress/legacy/lzh.hydro" as lzh
import "std/compress/legacy/pkzip_legacy.hydro" as pkz
import "std/compress/legacy/ppmd.hydro" as ppmd

BASE = 0x400000
org BASE

IN_CAP      = 65536
ENC_CAP     = 131072
DEC_CAP     = 65536
SCRATCH_CAP = 524288
WORK_CAP    = 1024
BSS_TOTAL   = IN_CAP + ENC_CAP + DEC_CAP + SCRATCH_CAP + WORK_CAP

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + BSS_TOTAL)

emit bs.text
emit huff.text
emit rc.text
emit arith.text
emit lzh.text
emit pkz.text
emit ppmd.text

_exit_code:
	do
		let a0 @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_write_u64_and_exit:
	do
		let val @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let p @ abi.t0, off @ abi.t1

		addr.near @p, bss_base
		movi @off, IN_CAP + ENC_CAP + DEC_CAP + SCRATCH_CAP + 256
		p += off
		mem64[p] = val

		a0 = 1
		a1 := p
		a2 = 8
		sys_trap sys.SYS_WRITE

		a0 = 0
		sys_trap sys.SYS_EXIT
	end

// _memeq(a, b, len) -> 1 if equal else 0
_memeq:
	do
		let p1 @ abi.arg0, p2 @ abi.arg1, n @ abi.arg2
		let i @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		i = 0
		while i <u n do
			t0 = mem8[p1 + i]
			t1 = mem8[p2 + i]
			if t0 ~= t1 then
				res = 0
				ret
			end
			i += 1
		end
		res = 1
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_m0 @ abi.s0, s_m1 @ abi.s1, s_in @ abi.s2, s_inlen @ abi.s3, s_work @ abi.s4

		if_arch x86
			mov @t0, [rsp]
			mov @t1, [rsp + 16]
		elseif_arch aarch64
			ldr @t0, [sp]
			ldr @t1, [sp, #16]
		end
		if t0 <u 2 then
			a0 = 1
			invoke _exit_code
		end
		s_m0 = mem8[t1]
		s_m1 = mem8[t1 + 1]

		addr.near @s_in, bss_base
		s_work := s_in
		movi @t0, IN_CAP + ENC_CAP + DEC_CAP + SCRATCH_CAP
		s_work += t0

		// Negative test modes (second char == 'n')
		if s_m1 == 'n' then
			if s_m0 == 'a' then
				goto .arith_neg
			elseif s_m0 == 'l' then
				goto .lzh_neg
			elseif s_m0 == 'p' then
				goto .pkz_neg
			elseif s_m0 == 'm' then
				goto .ppmd_neg
			end
			a0 = 2
			invoke _exit_code
		end

		// Read all stdin into s_in
		s_inlen = 0
		.read_loop:
		movi @t0, IN_CAP
		t0 -= s_inlen
		if t0 == 0 then
			goto .read_done
		end
		a0 = 0
		a1 := s_in
		a1 += s_inlen
		a2 := t0
		sys_trap sys.SYS_READ
		if r0 == 0 then
			goto .read_done
		end
		if r0 <s 0 then
			a0 = 3
			invoke _exit_code
		end
		s_inlen += r0
		goto .read_loop
		.read_done:

		// Helper pointers in s_work:
		//   s_work + 0..63: compress params
		//   s_work + 64..127: decompress params
		//   enc_buf = s_in + IN_CAP
		//   dec_buf = s_in + IN_CAP + ENC_CAP
		//   scratch = s_in + IN_CAP + ENC_CAP + DEC_CAP

		// ---- ARITH (a0, a1) ----
		if s_m0 == 'a' then
			a0 = 0
			if s_m1 == '1' then
				a0 = 1
			end
			mem64[s_work + arith.ArithParams.src] = s_in
			mem64[s_work + arith.ArithParams.src_len] = s_inlen
			t0 := s_in
			movi @t1, IN_CAP
			t0 += t1
			mem64[s_work + arith.ArithParams.dst] = t0
			movi @t1, ENC_CAP
			mem64[s_work + arith.ArithParams.dst_cap] = t1
			t0 := s_in
			movi @t1, IN_CAP + ENC_CAP + DEC_CAP
			t0 += t1
			mem64[s_work + arith.ArithParams.scratch] = t0
			movi @t1, SCRATCH_CAP
			mem64[s_work + arith.ArithParams.scratch_len] = t1
			mem32[s_work + arith.ArithParams.order] = a0

			a0 := s_work
			invoke arith.compress
			if r1 == 0 then
				a0 = 10
				invoke _exit_code
			end
			mem64[s_work + 128] = r0

			// Decompress
			t0 := s_in
			movi @t1, IN_CAP
			t0 += t1
			a3 := s_work
			a3 += 64
			mem64[a3 + arith.ArithParams.src] = t0
			mem64[a3 + arith.ArithParams.src_len] = r0
			t0 := s_in
			movi @t1, IN_CAP + ENC_CAP
			t0 += t1
			mem64[a3 + arith.ArithParams.dst] = t0
			movi @t1, DEC_CAP
			mem64[a3 + arith.ArithParams.dst_cap] = t1
			t0 := s_in
			movi @t1, IN_CAP + ENC_CAP + DEC_CAP
			t0 += t1
			mem64[a3 + arith.ArithParams.scratch] = t0
			movi @t1, SCRATCH_CAP
			mem64[a3 + arith.ArithParams.scratch_len] = t1
			t0 = 0
			mem32[a3 + arith.ArithParams.order] = t0

			a0 := a3
			invoke arith.decompress
			if r1 == 0 then
				a0 = 11
				invoke _exit_code
			end
			if r0 ~= s_inlen then
				a0 = 12
				invoke _exit_code
			end
			a0 := s_in
			a1 := s_in
			movi @t1, IN_CAP + ENC_CAP
			a1 += t1
			a2 := s_inlen
			invoke _memeq
			if r0 == 0 then
				a0 = 13
				invoke _exit_code
			end
			a0 = mem64[s_work + 128]
			invoke _write_u64_and_exit
		end

		// ---- LZH (l5, l6, l7) ----
		if s_m0 == 'l' then
			a0 := s_m1
			a0 -= '0'
			mem64[s_work + lzh.LzhParams.src] = s_in
			mem64[s_work + lzh.LzhParams.src_len] = s_inlen
			t0 := s_in
			movi @t1, IN_CAP
			t0 += t1
			mem64[s_work + lzh.LzhParams.dst] = t0
			movi @t1, ENC_CAP
			mem64[s_work + lzh.LzhParams.dst_cap] = t1
			t0 := s_in
			movi @t1, IN_CAP + ENC_CAP + DEC_CAP
			t0 += t1
			mem64[s_work + lzh.LzhParams.scratch] = t0
			movi @t1, SCRATCH_CAP
			mem64[s_work + lzh.LzhParams.scratch_len] = t1
			mem32[s_work + lzh.LzhParams.method] = a0
			mem64[s_work + 136] = a0

			a0 := s_work
			invoke lzh.compress
			if r1 == 0 then
				a0 = 20
				invoke _exit_code
			end
			mem64[s_work + 128] = r0

			a3 := s_work
			a3 += 64
			t0 := s_in
			movi @t1, IN_CAP
			t0 += t1
			mem64[a3 + lzh.LzhParams.src] = t0
			mem64[a3 + lzh.LzhParams.src_len] = r0
			t0 := s_in
			movi @t1, IN_CAP + ENC_CAP
			t0 += t1
			mem64[a3 + lzh.LzhParams.dst] = t0
			movi @t1, DEC_CAP
			mem64[a3 + lzh.LzhParams.dst_cap] = t1
			t0 := s_in
			movi @t1, IN_CAP + ENC_CAP + DEC_CAP
			t0 += t1
			mem64[a3 + lzh.LzhParams.scratch] = t0
			movi @t1, SCRATCH_CAP
			mem64[a3 + lzh.LzhParams.scratch_len] = t1
			t0 = mem64[s_work + 136]
			mem32[a3 + lzh.LzhParams.method] = t0

			a0 := a3
			invoke lzh.decompress
			if r1 == 0 then
				a0 = 21
				invoke _exit_code
			end
			if r0 ~= s_inlen then
				a0 = 22
				invoke _exit_code
			end
			a0 := s_in
			a1 := s_in
			movi @t1, IN_CAP + ENC_CAP
			a1 += t1
			a2 := s_inlen
			invoke _memeq
			if r0 == 0 then
				a0 = 23
				invoke _exit_code
			end
			a0 = mem64[s_work + 128]
			invoke _write_u64_and_exit
		end

		// ---- PKZIP LEGACY (s0=shrink, r1/r4=reduce, i0/i3=implode) ----
		if s_m0 == 's' then
			goto .do_pkz
		elseif s_m0 == 'r' then
			goto .do_pkz
		elseif s_m0 == 'i' then
			goto .do_pkz
		end
		goto .check_ppmd

		.do_pkz:
		a0 := s_m1
		a0 -= '0'
		mem64[s_work + pkz.PkzipLegacyParams.src] = s_in
		mem64[s_work + pkz.PkzipLegacyParams.src_len] = s_inlen
		t0 := s_in
		movi @t1, IN_CAP
		t0 += t1
		mem64[s_work + pkz.PkzipLegacyParams.dst] = t0
		movi @t1, ENC_CAP
		mem64[s_work + pkz.PkzipLegacyParams.dst_cap] = t1
		t0 := s_in
		movi @t1, IN_CAP + ENC_CAP + DEC_CAP
		t0 += t1
		mem64[s_work + pkz.PkzipLegacyParams.scratch] = t0
		movi @t1, SCRATCH_CAP
		mem64[s_work + pkz.PkzipLegacyParams.scratch_len] = t1
		mem32[s_work + pkz.PkzipLegacyParams.flags] = a0
		mem64[s_work + pkz.PkzipLegacyParams.orig_len] = s_inlen
		mem64[s_work + 136] = a0

		a0 := s_work
		if s_m0 == 's' then
			invoke pkz.shrink_compress
		elseif s_m0 == 'r' then
			invoke pkz.reduce_compress
		else
			invoke pkz.implode_compress
		end
		if r1 == 0 then
			a0 = 30
			invoke _exit_code
		end
		mem64[s_work + 128] = r0

		a3 := s_work
		a3 += 64
		t0 := s_in
		movi @t1, IN_CAP
		t0 += t1
		mem64[a3 + pkz.PkzipLegacyParams.src] = t0
		mem64[a3 + pkz.PkzipLegacyParams.src_len] = r0
		t0 := s_in
		movi @t1, IN_CAP + ENC_CAP
		t0 += t1
		mem64[a3 + pkz.PkzipLegacyParams.dst] = t0
		movi @t1, DEC_CAP
		mem64[a3 + pkz.PkzipLegacyParams.dst_cap] = t1
		t0 := s_in
		movi @t1, IN_CAP + ENC_CAP + DEC_CAP
		t0 += t1
		mem64[a3 + pkz.PkzipLegacyParams.scratch] = t0
		movi @t1, SCRATCH_CAP
		mem64[a3 + pkz.PkzipLegacyParams.scratch_len] = t1
		t0 = mem64[s_work + 136]
		mem32[a3 + pkz.PkzipLegacyParams.flags] = t0
		mem64[a3 + pkz.PkzipLegacyParams.orig_len] = s_inlen

		a0 := a3
		if s_m0 == 's' then
			invoke pkz.shrink_decompress
		elseif s_m0 == 'r' then
			invoke pkz.reduce_decompress
		else
			invoke pkz.implode_decompress
		end
		if r1 == 0 then
			a0 = 31
			invoke _exit_code
		end
		if r0 ~= s_inlen then
			a0 = 32
			invoke _exit_code
		end
		a0 := s_in
		a1 := s_in
		movi @t1, IN_CAP + ENC_CAP
		a1 += t1
		a2 := s_inlen
		invoke _memeq
		if r0 == 0 then
			a0 = 33
			invoke _exit_code
		end
		a0 = mem64[s_work + 128]
		invoke _write_u64_and_exit

		// ---- PPMd (p2, p4, p6) ----
		.check_ppmd:
		if s_m0 == 'p' then
			a0 := s_m1
			a0 -= '0'
			mem64[s_work + ppmd.PpmdParams.src] = s_in
			mem64[s_work + ppmd.PpmdParams.src_len] = s_inlen
			t0 := s_in
			movi @t1, IN_CAP
			t0 += t1
			mem64[s_work + ppmd.PpmdParams.dst] = t0
			movi @t1, ENC_CAP
			mem64[s_work + ppmd.PpmdParams.dst_cap] = t1
			t0 := s_in
			movi @t1, IN_CAP + ENC_CAP + DEC_CAP
			t0 += t1
			mem64[s_work + ppmd.PpmdParams.scratch] = t0
			movi @t1, SCRATCH_CAP
			mem64[s_work + ppmd.PpmdParams.scratch_len] = t1
			mem32[s_work + ppmd.PpmdParams.order] = a0
			mem64[s_work + ppmd.PpmdParams.orig_len] = s_inlen
			mem64[s_work + 136] = a0

			a0 := s_work
			invoke ppmd.compress
			if r1 == 0 then
				a0 = 40
				invoke _exit_code
			end
			mem64[s_work + 128] = r0

			a3 := s_work
			a3 += 64
			t0 := s_in
			movi @t1, IN_CAP
			t0 += t1
			mem64[a3 + ppmd.PpmdParams.src] = t0
			mem64[a3 + ppmd.PpmdParams.src_len] = r0
			t0 := s_in
			movi @t1, IN_CAP + ENC_CAP
			t0 += t1
			mem64[a3 + ppmd.PpmdParams.dst] = t0
			movi @t1, DEC_CAP
			mem64[a3 + ppmd.PpmdParams.dst_cap] = t1
			t0 := s_in
			movi @t1, IN_CAP + ENC_CAP + DEC_CAP
			t0 += t1
			mem64[a3 + ppmd.PpmdParams.scratch] = t0
			movi @t1, SCRATCH_CAP
			mem64[a3 + ppmd.PpmdParams.scratch_len] = t1
			t0 = mem64[s_work + 136]
			mem32[a3 + ppmd.PpmdParams.order] = t0
			mem64[a3 + ppmd.PpmdParams.orig_len] = s_inlen

			a0 := a3
			invoke ppmd.decompress
			if r1 == 0 then
				a0 = 41
				invoke _exit_code
			end
			if r0 ~= s_inlen then
				a0 = 42
				invoke _exit_code
			end
			a0 := s_in
			a1 := s_in
			movi @t1, IN_CAP + ENC_CAP
			a1 += t1
			a2 := s_inlen
			invoke _memeq
			if r0 == 0 then
				a0 = 43
				invoke _exit_code
			end
			a0 = mem64[s_work + 128]
			invoke _write_u64_and_exit
		end

		a0 = 99
		invoke _exit_code

		// ====================================================================
		// Negative & Edge-Case Tests
		// ====================================================================

		.arith_neg:
		// 1. scratch_size(2) == 0
		a0 = 2
		invoke arith.scratch_size
		if r0 ~= 0 then
			a0 = 50
			invoke _exit_code
		end
		// 2. null params -> fail
		a0 = 0
		invoke arith.compress
		if r1 ~= 0 then
			a0 = 51
			invoke _exit_code
		end
		a0 = 0
		invoke arith.decompress
		if r1 ~= 0 then
			a0 = 52
			invoke _exit_code
		end
		// 3. corrupt order byte (= 7) in stream -> fail
		t0 = 7
		mem8[s_in] = t0
		t0 = 5
		mem8[s_in + 1] = t0
		mem64[s_work + arith.ArithParams.src] = s_in
		t0 = 10
		mem64[s_work + arith.ArithParams.src_len] = t0
		t0 := s_in
		movi @t1, IN_CAP
		t0 += t1
		mem64[s_work + arith.ArithParams.dst] = t0
		t0 = 64
		mem64[s_work + arith.ArithParams.dst_cap] = t0
		t0 := s_in
		movi @t1, IN_CAP + ENC_CAP + DEC_CAP
		t0 += t1
		mem64[s_work + arith.ArithParams.scratch] = t0
		movi @t1, SCRATCH_CAP
		mem64[s_work + arith.ArithParams.scratch_len] = t1
		a0 := s_work
		invoke arith.decompress
		if r1 ~= 0 then
			a0 = 53
			invoke _exit_code
		end
		// 4. truncated range stream (order=0, len=10, only 3 bytes after header) -> fail
		t0 = 0
		mem8[s_in] = t0
		t0 = 10
		mem8[s_in + 1] = t0
		t0 = 5
		mem64[s_work + arith.ArithParams.src_len] = t0
		a0 := s_work
		invoke arith.decompress
		if r1 ~= 0 then
			a0 = 54
			invoke _exit_code
		end
		// 5. dst_cap overflow (orig_len=10, dst_cap=4) -> fail
		t0 = 4
		mem64[s_work + arith.ArithParams.dst_cap] = t0
		t0 = 16
		mem64[s_work + arith.ArithParams.src_len] = t0
		a0 := s_work
		invoke arith.decompress
		if r1 ~= 0 then
			a0 = 55
			invoke _exit_code
		end
		a0 = 0
		invoke _exit_code

		.lzh_neg:
		// 1. invalid method 4 -> scratch_size == 0
		a0 = 4
		invoke lzh.scratch_size
		if r0 ~= 0 then
			a0 = 60
			invoke _exit_code
		end
		// 2. truncated 1-byte stream -> fail
		mem64[s_work + lzh.LzhParams.src] = s_in
		t0 = 1
		mem64[s_work + lzh.LzhParams.src_len] = t0
		t0 := s_in
		movi @t1, IN_CAP
		t0 += t1
		mem64[s_work + lzh.LzhParams.dst] = t0
		t0 = 64
		mem64[s_work + lzh.LzhParams.dst_cap] = t0
		t0 := s_in
		movi @t1, IN_CAP + ENC_CAP + DEC_CAP
		t0 += t1
		mem64[s_work + lzh.LzhParams.scratch] = t0
		movi @t1, SCRATCH_CAP
		mem64[s_work + lzh.LzhParams.scratch_len] = t1
		t0 = 5
		mem32[s_work + lzh.LzhParams.method] = t0
		a0 := s_work
		invoke lzh.decompress
		if r1 ~= 0 then
			a0 = 61
			invoke _exit_code
		end
		// 3. corrupt non-zero blocksize with all 0xFF bytes -> fail
		t0 = 0xFF
		a0 = 0
		while a0 <u 16 do
			mem8[s_in + a0] = t0
			a0 += 1
		end
		t0 = 16
		mem64[s_work + lzh.LzhParams.src_len] = t0
		a0 := s_work
		invoke lzh.decompress
		if r1 ~= 0 then
			a0 = 62
			invoke _exit_code
		end
		a0 = 0
		invoke _exit_code

		.pkz_neg:
		// 1. Reduce invalid factor 0 & 5 -> fail
		mem64[s_work + pkz.PkzipLegacyParams.src] = s_in
		t0 = 16
		mem64[s_work + pkz.PkzipLegacyParams.src_len] = t0
		t0 := s_in
		movi @t1, IN_CAP
		t0 += t1
		mem64[s_work + pkz.PkzipLegacyParams.dst] = t0
		t0 = 64
		mem64[s_work + pkz.PkzipLegacyParams.dst_cap] = t0
		t0 := s_in
		movi @t1, IN_CAP + ENC_CAP + DEC_CAP
		t0 += t1
		mem64[s_work + pkz.PkzipLegacyParams.scratch] = t0
		movi @t1, SCRATCH_CAP
		mem64[s_work + pkz.PkzipLegacyParams.scratch_len] = t1
		t0 = 0
		mem32[s_work + pkz.PkzipLegacyParams.flags] = t0
		t0 = 16
		mem64[s_work + pkz.PkzipLegacyParams.orig_len] = t0
		a0 := s_work
		invoke pkz.reduce_compress
		if r1 ~= 0 then
			a0 = 70
			invoke _exit_code
		end
		t0 = 5
		mem32[s_work + pkz.PkzipLegacyParams.flags] = t0
		a0 := s_work
		invoke pkz.reduce_decompress
		if r1 ~= 0 then
			a0 = 71
			invoke _exit_code
		end
		// 2. Shrink corrupt first code >= 256 (0xFF, 0xFF -> code 511) -> fail
		t0 = 0xFF
		mem8[s_in] = t0
		mem8[s_in + 1] = t0
		t0 = 2
		mem64[s_work + pkz.PkzipLegacyParams.src_len] = t0
		a0 := s_work
		invoke pkz.shrink_decompress
		if r1 ~= 0 then
			a0 = 72
			invoke _exit_code
		end
		// 3. Implode truncated stream -> fail
		t0 = 0
		mem32[s_work + pkz.PkzipLegacyParams.flags] = t0
		a0 := s_work
		invoke pkz.implode_decompress
		if r1 ~= 0 then
			a0 = 73
			invoke _exit_code
		end
		a0 = 0
		invoke _exit_code

		.ppmd_neg:
		// 1. invalid order 1 & 17 -> fail
		mem64[s_work + ppmd.PpmdParams.src] = s_in
		t0 = 16
		mem64[s_work + ppmd.PpmdParams.src_len] = t0
		t0 := s_in
		movi @t1, IN_CAP
		t0 += t1
		mem64[s_work + ppmd.PpmdParams.dst] = t0
		t0 = 64
		mem64[s_work + ppmd.PpmdParams.dst_cap] = t0
		t0 := s_in
		movi @t1, IN_CAP + ENC_CAP + DEC_CAP
		t0 += t1
		mem64[s_work + ppmd.PpmdParams.scratch] = t0
		movi @t1, SCRATCH_CAP
		mem64[s_work + ppmd.PpmdParams.scratch_len] = t1
		t0 = 1
		mem32[s_work + ppmd.PpmdParams.order] = t0
		t0 = 16
		mem64[s_work + ppmd.PpmdParams.orig_len] = t0
		a0 := s_work
		invoke ppmd.compress
		if r1 ~= 0 then
			a0 = 80
			invoke _exit_code
		end
		t0 = 17
		mem32[s_work + ppmd.PpmdParams.order] = t0
		a0 := s_work
		invoke ppmd.decompress
		if r1 ~= 0 then
			a0 = 81
			invoke _exit_code
		end
		// 2. corrupt range stream (first byte != 0) -> fail
		t0 = 4
		mem32[s_work + ppmd.PpmdParams.order] = t0
		t0 = 0xAB
		mem8[s_in] = t0
		a0 := s_work
		invoke ppmd.decompress
		if r1 ~= 0 then
			a0 = 82
			invoke _exit_code
		end
		// 3. dst_cap < orig_len -> fail
		t0 = 0
		mem8[s_in] = t0
		t0 = 4
		mem64[s_work + ppmd.PpmdParams.dst_cap] = t0
		a0 := s_work
		invoke ppmd.decompress
		if r1 ~= 0 then
			a0 = 83
			invoke _exit_code
		end
		a0 = 0
		invoke _exit_code
	end

file_end:
align 4096
bss_base:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/harness_x64"
chmod +x "$TMP/harness_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/harness_a64"
chmod +x "$TMP/harness_a64"
echo "PASS: built dual-arch harness (x86_64 + AArch64)."

# Generate test corpora:
# 1. empty (0 bytes)
: > "$TMP/empty.bin"
# 2. single byte (1 byte)
printf 'Z' > "$TMP/one.bin"
# 3. English prose (~6 KiB, realistic literary text with rich Order-1..6 structure)
python3 - <<'PY' > "$TMP/english.txt"
para = (
    "In the beginning of digital data compression, pioneers discovered that natural "
    "language carries tremendous statistical redundancy across letters, words, and "
    "phrases. When an encoder predicts the next character from its preceding context, "
    "common English sequences such as 'the ', 'tion', 'ing ', and 'and ' require far "
    "fewer bits than rare symbols. Arithmetic coding maps an entire message onto a "
    "subinterval of the unit line, while Lempel-Ziv sliding windows replace repeated "
    "substrings with compact distance-length pointers. Prediction by Partial Matching "
    "combines adaptive higher-order context trees with escape probabilities and "
    "exclusion masks to achieve remarkable compression ratios on prose.\n"
)
# Repeat with slight variations so LZ windows and PPMd contexts both get realistic work
out = []
for i in range(10):
    out.append(f"Section {i+1}: " + para)
print("".join(out), end="")
PY

# 4. Binary / mixed data (2 KiB)
python3 - <<'PY' > "$TMP/binary.bin"
import sys
data = bytearray()
for i in range(2048):
    data.append((i * 73 + (i >> 3) * 19 + (i % 17) * 5) & 0xFF)
sys.stdout.buffer.write(data)
PY

# 5. Large diverse text (~30 KiB) specifically to overflow Shrink's 8192-code dictionary and trigger (256, 2) partial clear!
python3 - <<'PY' > "$TMP/shrink_big.txt"
words = [
    "alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel",
    "india", "juliet", "kilo", "lima", "mike", "november", "oscar", "papa",
    "quebec", "romeo", "sierra", "tango", "uniform", "victor", "whiskey", "xray",
    "yankee", "zulu", "sapphire", "hydro", "defogger", "kyogre", "portable", "contract"
]
out = []
x = 1234567
for i in range(4200):
    x = (x * 1103515245 + 12345) & 0x7FFFFFFF
    w = words[(x >> 16) % len(words)]
    sep = " " if (i % 11) else "\n"
    out.append(w + str((x >> 8) % 97) + sep)
print("".join(out), end="")
PY

run_case() {
	local arch="$1"
	local mode="$2"
	local infile="$3"
	local out_hex
	if [ "$arch" = "x64" ]; then
		out_hex=$("$TMP/harness_x64" "$mode" < "$infile" | od -An -tx8 -N8 | tr -d ' \n')
	else
		out_hex=$(run_a64 "$TMP/harness_a64" "$mode" < "$infile" | od -An -tx8 -N8 | tr -d ' \n')
	fi
	printf '%d' "0x${out_hex}"
}

ENGLEN=$(wc -c < "$TMP/english.txt")
BINLEN=$(wc -c < "$TMP/binary.bin")
BIGLEN=$(wc -c < "$TMP/shrink_big.txt")

for arch in x64 a64; do
	echo "=== 5.${arch}. Runtime Tests on ${arch} ==="

	# Negative tests
	for neg in an ln pn mn; do
		if [ "$arch" = "x64" ]; then
			"$TMP/harness_x64" "$neg"
		else
			run_a64 "$TMP/harness_a64" "$neg"
		fi
	done
	echo "  [${arch}] PASS: all 4 negative/bounds test suites (an, ln, pn, mn)"

	# Empty & 1-byte round-trips across all 4 modules
	for mode in a0 a1 l5 l6 l7 s0 r1 r4 i0 i3 p2 p4 p6; do
		_=$(run_case "$arch" "$mode" "$TMP/empty.bin")
		_=$(run_case "$arch" "$mode" "$TMP/one.bin")
	done
	echo "  [${arch}] PASS: empty (0B) & tiny (1B) round-trips across all 13 codec modes"

	# 1. Arithmetic Order-0 vs Order-1 on English prose
	c_a0=$(run_case "$arch" a0 "$TMP/english.txt")
	c_a1=$(run_case "$arch" a1 "$TMP/english.txt")
	_=$(run_case "$arch" a1 "$TMP/binary.bin")
	echo "  [${arch}] Arith English (${ENGLEN}B): Order-0=${c_a0}B, Order-1=${c_a1}B"
	if [ "$c_a1" -ge "$c_a0" ]; then
		echo "FAIL [${arch}]: expected Order-1 ($c_a1) < Order-0 ($c_a0) on English prose!"
		exit 1
	fi

	# 2. LHA -lh5-, -lh6-, -lh7-
	c_l5=$(run_case "$arch" l5 "$TMP/english.txt")
	c_l6=$(run_case "$arch" l6 "$TMP/english.txt")
	c_l7=$(run_case "$arch" l7 "$TMP/english.txt")
	_=$(run_case "$arch" l5 "$TMP/binary.bin")
	echo "  [${arch}] LHA English (${ENGLEN}B): -lh5-=${c_l5}B, -lh6-=${c_l6}B, -lh7-=${c_l7}B"
	if [ "$c_l5" -ge $((ENGLEN / 2)) ] || [ "$c_l6" -ge $((ENGLEN / 2)) ] || [ "$c_l7" -ge $((ENGLEN / 2)) ]; then
		echo "FAIL [${arch}]: LHA compression ratio too weak on English prose!"
		exit 1
	fi

	# 3. PKZIP Legacy: Shrink (incl. partial clear!), Reduce (f=1,4), Implode (4K+2 & 8K+3)
	c_sh=$(run_case "$arch" s0 "$TMP/english.txt")
	c_sh_big=$(run_case "$arch" s0 "$TMP/shrink_big.txt")
	c_r1=$(run_case "$arch" r1 "$TMP/english.txt")
	c_r4=$(run_case "$arch" r4 "$TMP/english.txt")
	c_i0=$(run_case "$arch" i0 "$TMP/english.txt")
	c_i3=$(run_case "$arch" i3 "$TMP/english.txt")
	_=$(run_case "$arch" i3 "$TMP/binary.bin")
	echo "  [${arch}] PKZIP English (${ENGLEN}B): Shrink=${c_sh}B, Reduce1=${c_r1}B, Reduce4=${c_r4}B, Implode4K2=${c_i0}B, Implode8K3=${c_i3}B"
	echo "  [${arch}] PKZIP Shrink partial-clear corpus (${BIGLEN}B): ${c_sh_big}B"
	if [ "$c_sh" -ge $((ENGLEN / 2)) ] || [ "$c_r4" -ge $((ENGLEN * 60 / 100)) ] || [ "$c_i3" -ge $((ENGLEN / 2)) ]; then
		echo "FAIL [${arch}]: PKZIP legacy compression ratio too weak!"
		exit 1
	fi

	# 4. PPMd (Order 2, 4, 6)
	c_p2=$(run_case "$arch" p2 "$TMP/english.txt")
	c_p4=$(run_case "$arch" p4 "$TMP/english.txt")
	c_p6=$(run_case "$arch" p6 "$TMP/english.txt")
	_=$(run_case "$arch" p4 "$TMP/binary.bin")
	pct_p4=$((c_p4 * 100 / ENGLEN))
	pct_p6=$((c_p6 * 100 / ENGLEN))
	echo "  [${arch}] PPMd English (${ENGLEN}B): Ord2=${c_p2}B, Ord4=${c_p4}B (${pct_p4}%), Ord6=${c_p6}B (${pct_p6}%)"
	if [ "$pct_p4" -ge 35 ] || [ "$pct_p6" -ge 35 ]; then
		echo "FAIL [${arch}]: PPMd compression ratio expected < 35% on English prose (got Ord4=${pct_p4}%, Ord6=${pct_p6}%)"
		exit 1
	fi
done

echo "=== ALL CLASSIC/HISTORICAL COMPRESSION TESTS PASSED (x86_64 + AArch64)! ==="
