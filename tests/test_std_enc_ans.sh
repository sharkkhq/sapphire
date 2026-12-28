#!/usr/bin/env bash
# tests/test_std_enc_ans.sh — Dual-Arch Verification Suite for std/enc/rans.hydro & std/enc/fse.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_enc_ans.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_enc_ans.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/enc/rans.hydro
	std/enc/fse.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/enc/rans.hydro" as rans
import "std/enc/fse.hydro" as fse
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

echo "=== 2. Direct Per-Module --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: both modules passed direct check with 0 violated, 0 unproven, 0 findings on all 4 targets."

echo "=== 3. Combined Pin-Safe Contract Proofs Across Both Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/enc/rans.hydro" as rans
import "std/enc/fse.hydro" as fse

org 0x400000

emit rans.text
emit fse.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
printf '%s\n' "$check_out" | grep -E '^(# target:|# check summary:)'
if [ "$(printf '%s\n' "$check_out" | grep -c '19 proven, 0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	printf '%s\n' "$check_out"
	echo "FAIL: expected '19 proven, 0 violated, 0 unproven, 0 findings' on all 3 targets"
	exit 1
fi
echo "PASS: 19/19 contracts PROVEN (57/57 across 3 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing Both Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/enc/rans.hydro" as rans
import "std/enc/fse.hydro" as fse

region text
export function check_rans_ffi(
	counts: *const u32,
	rnorm: *rans.RansNorm,
	renc: *rans.RansEncTable,
	rdec: *rans.RansDecTable,
	rp: *const rans.RansParams,
	rdp: *const rans.RansDecParams
): usize
	local ok1: bool = rans.normalize_freqs(counts, 256, rnorm)
	local ok2: bool = rans.build_enc_table(rnorm, renc)
	local ok3: bool = rans.build_dec_table(rnorm, rdec)
	local e1: usize, e1_ok: bool = rans.encode_1way(rp)
	local d1: bool = rans.decode_1way(rdp)
	local e4: usize, e4_ok: bool = rans.encode_4way(rp)
	local d4: bool = rans.decode_4way(rdp)
	local e8: usize, e8_ok: bool = rans.encode_8way(rp)
	local d8: bool = rans.decode_8way(rdp)
	if ok1 and ok2 and ok3 and e1_ok and d1 and e4_ok and d4 and e8_ok and d8 then
		return e1 + e4 + e8
	end
	return 0
end

export function check_fse_ffi(
	counts: *const u32,
	fnorm: *fse.FseNorm,
	fdt: *fse.FseDTable,
	fct: *fse.FseCTable,
	fp: *const fse.FseParams
): usize
	local ok4: bool = fse.normalize_counts(counts, 255, 11, fnorm)
	local ok5: bool = fse.build_dtable(fnorm, fdt)
	local ok6: bool = fse.build_ctable(fnorm, fct)
	local fe: usize, fe_ok: bool = fse.encode(fp)
	local fd: usize, fd_ok: bool = fse.decode(fp)
	if ok4 and ok5 and ok6 and fe_ok and fd_ok then
		return fe + fd
	end
	return 0
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "hydro check: $hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q 'ok'; then
		echo "FAIL: hydro check did not report ok"
		exit 1
	fi
	echo "PASS: Hydro FFI check passed for both rans.asm and fse.asm!"
fi

echo "=== 5. Build Dual-Arch Runtime Harness (x86_64 + AArch64) ==="
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/enc/rans.hydro" as rans
import "std/enc/fse.hydro" as fse

BASE = 0x400000
org BASE

IN_CAP    = 131072
ENC_CAP   = 131072
DEC_CAP   = 131072
WORK_CAP  = 65536
BSS_TOTAL = IN_CAP + ENC_CAP + DEC_CAP + WORK_CAP

// Offsets inside WORK buffer:
OFF_COUNTS = 0      // u32[256] = 1024
OFF_RNORM  = 1024   // RansNorm = 512
OFF_RENC   = 1536   // RansEncTable = 3840
OFF_RDEC   = 5376   // RansDecTable = 5120
OFF_FNORM  = 10496  // FseNorm = 520 (pad to 11024)
OFF_FDT    = 11024  // FseDTable = 16392 (pad to 27424)
OFF_FCT    = 27424  // FseCTable = 10248 (pad to 37680)
OFF_PARAMS = 37680  // Params = 40
OFF_DPARMS = 37728  // DecParams = 40
OFF_OUT8   = 37776  // 8-byte stdout buffer

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + BSS_TOTAL)

emit rans.text
emit fse.text

_exit_code:
	do
		let a0 @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

// Write 8-byte LE u64 in arg0 to stdout, then exit 0
_write_u64_and_exit:
	do
		let val @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let p @ abi.t0, off @ abi.t1

		addr.near @p, bss_base
		movi @off, IN_CAP + ENC_CAP + DEC_CAP + OFF_OUT8
		p += off
		mem64[p] = val

		a0 = 1
		a1 := p
		a2 = 8
		sys_trap sys.SYS_WRITE

		a0 = 0
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_mode @ abi.s0, s_inlen @ abi.s1, s_in @ abi.s2, s_work @ abi.s3, s_tlog @ abi.s4

		// Read argv[1] from Linux initial stack
		if_arch x86_64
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
		s_mode = mem8[t1]
		s_tlog = mem8[t1 + 1]

		addr.near @s_in, bss_base
		s_work := s_in
		movi @t0, IN_CAP + ENC_CAP + DEC_CAP
		s_work += t0

		// Negative test modes don't need stdin
		if s_mode == 'r' then
			goto .rans_neg_tests
		end
		if s_mode == 'n' then
			goto .fse_neg_tests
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
			a0 = 2
			invoke _exit_code
		end
		s_inlen += r0
		goto .read_loop
		.read_done:

		// Build histogram in work + OFF_COUNTS
		t0 = 0
		t1 = 0
		while t0 <u 1024 do
			mem64[s_work + t0] = t1
			t0 += 8
		end

		if s_inlen == 0 then
			// Uniform counts for empty-input test
			t0 = 0
			t1 = 1
			while t0 <u 256 do
				a0 := t0
				a0 <<= 2
				mem32[s_work + a0] = t1
				t0 += 1
			end
		else
			t0 = 0
			while t0 <u s_inlen do
				a0 = mem8[s_in + t0]
				a0 <<= 2
				t1 = mem32[s_work + a0]
				t1 += 1
				mem32[s_work + a0] = t1
				t0 += 1
			end
		end

		if s_mode == 'f' then
			goto .fse_roundtrip
		end

		// ---- rANS 1-way / 4-way / 8-way round-trip ----
		a0 := s_work
		a1 = 256
		a2 := s_work
		movi @t0, OFF_RNORM
		a2 += t0
		invoke rans.normalize_freqs
		if r0 == 0 then
			a0 = 10
			invoke _exit_code
		end

		a0 := s_work
		movi @t0, OFF_RNORM
		a0 += t0
		a1 := s_work
		movi @t0, OFF_RENC
		a1 += t0
		invoke rans.build_enc_table
		if r0 == 0 then
			a0 = 11
			invoke _exit_code
		end

		a0 := s_work
		movi @t0, OFF_RNORM
		a0 += t0
		a1 := s_work
		movi @t0, OFF_RDEC
		a1 += t0
		invoke rans.build_dec_table
		if r0 == 0 then
			a0 = 12
			invoke _exit_code
		end

		// Fill RansParams at s_work + OFF_PARAMS
		t0 := s_work
		movi @t1, OFF_PARAMS
		t0 += t1
		mem64[t0 + rans.RansParams.src] = s_in
		mem64[t0 + rans.RansParams.src_len] = s_inlen
		a1 := s_in
		movi @t1, IN_CAP
		a1 += t1
		mem64[t0 + rans.RansParams.dst] = a1
		movi @t1, ENC_CAP
		mem64[t0 + rans.RansParams.dst_cap] = t1
		a1 := s_work
		movi @t1, OFF_RENC
		a1 += t1
		mem64[t0 + rans.RansParams.table] = a1

		a0 := t0
		if s_mode == '1' then
			invoke rans.encode_1way
		elseif s_mode == '4' then
			invoke rans.encode_4way
		elseif s_mode == '8' then
			invoke rans.encode_8way
		else
			a0 = 13
			invoke _exit_code
		end
		if r1 == 0 then
			a0 = 14
			invoke _exit_code
		end
		// Save enc_len in s_tlog
		s_tlog := r0

		// Fill RansDecParams at s_work + OFF_DPARMS
		t0 := s_work
		movi @t1, OFF_DPARMS
		t0 += t1
		a1 := s_in
		movi @t1, IN_CAP
		a1 += t1
		mem64[t0 + rans.RansDecParams.src] = a1
		mem64[t0 + rans.RansDecParams.src_len] = s_tlog
		a1 := s_in
		movi @t1, IN_CAP + ENC_CAP
		a1 += t1
		mem64[t0 + rans.RansDecParams.dst] = a1
		mem64[t0 + rans.RansDecParams.out_len] = s_inlen
		a1 := s_work
		movi @t1, OFF_RDEC
		a1 += t1
		mem64[t0 + rans.RansDecParams.table] = a1

		a0 := t0
		if s_mode == '1' then
			invoke rans.decode_1way
		elseif s_mode == '4' then
			invoke rans.decode_4way
		else
			invoke rans.decode_8way
		end
		if r0 == 0 then
			a0 = 15
			invoke _exit_code
		end

		// Byte-for-byte compare dec_buf vs s_in
		a1 := s_in
		movi @t1, IN_CAP + ENC_CAP
		a1 += t1
		t0 = 0
		while t0 <u s_inlen do
			a2 = mem8[s_in + t0]
			a3 = mem8[a1 + t0]
			if a2 ~= a3 then
				a0 = 16
				invoke _exit_code
			end
			t0 += 1
		end

		a0 := s_tlog
		invoke _write_u64_and_exit

		// ---- FSE round-trip ----
		.fse_roundtrip:
		// Parse table_log from argv[1][1]: '5'..'9' -> 5..9, 'a'..'c' -> 10..12, 0 -> 11
		if s_tlog == 0 then
			s_tlog = 11
		elseif s_tlog >=u '5' then
			if s_tlog <=u '9' then
				s_tlog -= '0'
			elseif s_tlog >=u 'a' then
				s_tlog -= 'a'
				s_tlog += 10
			end
		end

		a0 := s_work
		a1 = 255
		a2 := s_tlog
		a3 := s_work
		movi @t0, OFF_FNORM
		a3 += t0
		invoke fse.normalize_counts
		if r0 == 0 then
			a0 = 20
			invoke _exit_code
		end

		a0 := s_work
		movi @t0, OFF_FNORM
		a0 += t0
		a1 := s_work
		movi @t0, OFF_FDT
		a1 += t0
		invoke fse.build_dtable
		if r0 == 0 then
			a0 = 21
			invoke _exit_code
		end

		a0 := s_work
		movi @t0, OFF_FNORM
		a0 += t0
		a1 := s_work
		movi @t0, OFF_FCT
		a1 += t0
		invoke fse.build_ctable
		if r0 == 0 then
			a0 = 22
			invoke _exit_code
		end

		// Encode
		t0 := s_work
		movi @t1, OFF_PARAMS
		t0 += t1
		mem64[t0 + fse.FseParams.src] = s_in
		mem64[t0 + fse.FseParams.src_len] = s_inlen
		a1 := s_in
		movi @t1, IN_CAP
		a1 += t1
		mem64[t0 + fse.FseParams.dst] = a1
		movi @t1, ENC_CAP
		mem64[t0 + fse.FseParams.dst_cap] = t1
		a1 := s_work
		movi @t1, OFF_FCT
		a1 += t1
		mem64[t0 + fse.FseParams.table] = a1

		a0 := t0
		invoke fse.encode
		if r1 == 0 then
			a0 = 23
			invoke _exit_code
		end
		s_tlog := r0

		// Decode
		t0 := s_work
		movi @t1, OFF_DPARMS
		t0 += t1
		a1 := s_in
		movi @t1, IN_CAP
		a1 += t1
		mem64[t0 + fse.FseParams.src] = a1
		mem64[t0 + fse.FseParams.src_len] = s_tlog
		a1 := s_in
		movi @t1, IN_CAP + ENC_CAP
		a1 += t1
		mem64[t0 + fse.FseParams.dst] = a1
		movi @t1, DEC_CAP
		mem64[t0 + fse.FseParams.dst_cap] = t1
		a1 := s_work
		movi @t1, OFF_FDT
		a1 += t1
		mem64[t0 + fse.FseParams.table] = a1

		a0 := t0
		invoke fse.decode
		if r1 == 0 then
			a0 = 24
			invoke _exit_code
		end
		if r0 ~= s_inlen then
			a0 = 25
			invoke _exit_code
		end

		// Byte-for-byte compare
		a1 := s_in
		movi @t1, IN_CAP + ENC_CAP
		a1 += t1
		t0 = 0
		while t0 <u s_inlen do
			a2 = mem8[s_in + t0]
			a3 = mem8[a1 + t0]
			if a2 ~= a3 then
				a0 = 26
				invoke _exit_code
			end
			t0 += 1
		end

		a0 := s_tlog
		invoke _write_u64_and_exit

		// ---- rANS Negative Tests ----
		.rans_neg_tests:
		// 1. All-zero counts rejected by normalize_freqs
		t0 = 0
		t1 = 0
		while t0 <u 1024 do
			mem64[s_work + t0] = t1
			t0 += 8
		end
		a0 := s_work
		a1 = 256
		a2 := s_work
		movi @t0, OFF_RNORM
		a2 += t0
		invoke rans.normalize_freqs
		if r0 ~= 0 then
			a0 = 30
			invoke _exit_code
		end

		// 2. Bad sum != 4096 rejected by build_enc_table and build_dec_table
		t0 := s_work
		movi @t1, OFF_RNORM
		t0 += t1
		t1 = 1000
		mem16[t0] = t1
		a0 := t0
		a1 := s_work
		movi @t1, OFF_RENC
		a1 += t1
		invoke rans.build_enc_table
		if r0 ~= 0 then
			a0 = 31
			invoke _exit_code
		end
		a0 := s_work
		movi @t1, OFF_RNORM
		a0 += t1
		a1 := s_work
		movi @t1, OFF_RDEC
		a1 += t1
		invoke rans.build_dec_table
		if r0 ~= 0 then
			a0 = 32
			invoke _exit_code
		end

		// Build valid 2-symbol table ('A'=65, 'B'=66) and 64-byte payload
		t0 = 65
		t0 <<= 2
		t1 = 48
		mem32[s_work + t0] = t1
		t0 = 66
		t0 <<= 2
		t1 = 16
		mem32[s_work + t0] = t1
		a0 := s_work
		a1 = 256
		a2 := s_work
		movi @t0, OFF_RNORM
		a2 += t0
		invoke rans.normalize_freqs
		if r0 == 0 then
			a0 = 33
			invoke _exit_code
		end
		a0 := s_work
		movi @t0, OFF_RNORM
		a0 += t0
		a1 := s_work
		movi @t0, OFF_RENC
		a1 += t0
		invoke rans.build_enc_table
		if r0 == 0 then
			a0 = 34
			invoke _exit_code
		end
		a0 := s_work
		movi @t0, OFF_RNORM
		a0 += t0
		a1 := s_work
		movi @t0, OFF_RDEC
		a1 += t0
		invoke rans.build_dec_table
		if r0 == 0 then
			a0 = 35
			invoke _exit_code
		end

		// Fill 64 bytes of alternating 'A','A','A','B' in s_in
		t0 = 0
		while t0 <u 64 do
			t1 := t0
			t1 &= 3
			if t1 == 3 then
				a0 = 66
			else
				a0 = 65
			end
			mem8[s_in + t0] = a0
			t0 += 1
		end

		// 3. dst_cap too small rejected by encode_1way and encode_4way
		t0 := s_work
		movi @t1, OFF_PARAMS
		t0 += t1
		mem64[t0 + rans.RansParams.src] = s_in
		t1 = 64
		mem64[t0 + rans.RansParams.src_len] = t1
		a1 := s_in
		movi @t1, IN_CAP
		a1 += t1
		mem64[t0 + rans.RansParams.dst] = a1
		t1 = 3
		mem64[t0 + rans.RansParams.dst_cap] = t1
		a1 := s_work
		movi @t1, OFF_RENC
		a1 += t1
		mem64[t0 + rans.RansParams.table] = a1
		a0 := t0
		invoke rans.encode_1way
		if r1 ~= 0 then
			a0 = 36
			invoke _exit_code
		end
		t0 := s_work
		movi @t1, OFF_PARAMS
		t0 += t1
		t1 = 15
		mem64[t0 + rans.RansParams.dst_cap] = t1
		a0 := t0
		invoke rans.encode_4way
		if r1 ~= 0 then
			a0 = 37
			invoke _exit_code
		end

		// Encode valid 1-way stream into enc_buf
		t0 := s_work
		movi @t1, OFF_PARAMS
		t0 += t1
		movi @t1, ENC_CAP
		mem64[t0 + rans.RansParams.dst_cap] = t1
		a0 := t0
		invoke rans.encode_1way
		if r1 == 0 then
			a0 = 38
			invoke _exit_code
		end
		s_tlog := r0

		// 4. Truncated stream rejected by decode_1way
		t0 := s_work
		movi @t1, OFF_DPARMS
		t0 += t1
		a1 := s_in
		movi @t1, IN_CAP
		a1 += t1
		mem64[t0 + rans.RansDecParams.src] = a1
		t1 := s_tlog
		t1 -= 1
		mem64[t0 + rans.RansDecParams.src_len] = t1
		a1 := s_in
		movi @t1, IN_CAP + ENC_CAP
		a1 += t1
		mem64[t0 + rans.RansDecParams.dst] = a1
		t1 = 64
		mem64[t0 + rans.RansDecParams.out_len] = t1
		a1 := s_work
		movi @t1, OFF_RDEC
		a1 += t1
		mem64[t0 + rans.RansDecParams.table] = a1
		a0 := t0
		invoke rans.decode_1way
		if r0 ~= 0 then
			a0 = 39
			invoke _exit_code
		end

		// 5. Extra trailing byte rejected by decode_1way
		t0 := s_work
		movi @t1, OFF_DPARMS
		t0 += t1
		t1 := s_tlog
		t1 += 1
		mem64[t0 + rans.RansDecParams.src_len] = t1
		a0 := t0
		invoke rans.decode_1way
		if r0 ~= 0 then
			a0 = 40
			invoke _exit_code
		end

		// 6. Flipped byte in stream rejected by decode_1way
		a1 := s_in
		movi @t1, IN_CAP
		a1 += t1
		t0 = mem8[a1 + 4]
		t0 ^= 0xFF
		mem8[a1 + 4] = t0
		t0 := s_work
		movi @t1, OFF_DPARMS
		t0 += t1
		mem64[t0 + rans.RansDecParams.src_len] = s_tlog
		a0 := t0
		invoke rans.decode_1way
		if r0 ~= 0 then
			a0 = 41
			invoke _exit_code
		end

		// 7. Initial state < BYTE_L rejected by decode_1way
		a1 := s_in
		movi @t1, IN_CAP
		a1 += t1
		t0 = 1234
		mem32[a1] = t0
		t0 := s_work
		movi @t1, OFF_DPARMS
		t0 += t1
		a0 := t0
		invoke rans.decode_1way
		if r0 ~= 0 then
			a0 = 42
			invoke _exit_code
		end

		a0 = 0
		invoke _exit_code

		// ---- FSE Negative Tests ----
		.fse_neg_tests:
		// 1. All-zero counts rejected
		t0 = 0
		t1 = 0
		while t0 <u 1024 do
			mem64[s_work + t0] = t1
			t0 += 8
		end
		a0 := s_work
		a1 = 255
		a2 = 10
		a3 := s_work
		movi @t0, OFF_FNORM
		a3 += t0
		invoke fse.normalize_counts
		if r0 ~= 0 then
			a0 = 50
			invoke _exit_code
		end

		// 2. Invalid table_log (4 and 13) rejected
		t0 = 10
		mem32[s_work] = t0
		a0 := s_work
		a1 = 255
		a2 = 4
		a3 := s_work
		movi @t0, OFF_FNORM
		a3 += t0
		invoke fse.normalize_counts
		if r0 ~= 0 then
			a0 = 51
			invoke _exit_code
		end
		a0 := s_work
		a1 = 255
		a2 = 13
		a3 := s_work
		movi @t0, OFF_FNORM
		a3 += t0
		invoke fse.normalize_counts
		if r0 ~= 0 then
			a0 = 52
			invoke _exit_code
		end

		// 3. Too many active symbols (40 > 32) for table_log = 5 rejected
		t0 = 0
		t1 = 5
		while t0 <u 40 do
			a0 := t0
			a0 <<= 2
			mem32[s_work + a0] = t1
			t0 += 1
		end
		a0 := s_work
		a1 = 255
		a2 = 5
		a3 := s_work
		movi @t0, OFF_FNORM
		a3 += t0
		invoke fse.normalize_counts
		if r0 ~= 0 then
			a0 = 53
			invoke _exit_code
		end

		// 4. Bad norm sum rejected by build_dtable and build_ctable
		t0 := s_work
		movi @t1, OFF_FNORM
		t0 += t1
		t1 = 0
		a0 = 0
		while a0 <u 520 do
			mem64[t0 + a0] = t1
			a0 += 8
		end
		t1 = 100
		mem16[t0] = t1
		t1 = 255
		mem32[t0 + fse.FseNorm.max_sym] = t1
		t1 = 8
		mem32[t0 + fse.FseNorm.table_log] = t1
		a0 := t0
		a1 := s_work
		movi @t1, OFF_FDT
		a1 += t1
		invoke fse.build_dtable
		if r0 ~= 0 then
			a0 = 54
			invoke _exit_code
		end
		a0 := s_work
		movi @t1, OFF_FNORM
		a0 += t1
		a1 := s_work
		movi @t1, OFF_FCT
		a1 += t1
		invoke fse.build_ctable
		if r0 ~= 0 then
			a0 = 55
			invoke _exit_code
		end

		// Build valid FSE table (table_log=8) for 'A'(65), 'B'(66) and 64-byte payload
		t0 = 0
		t1 = 0
		while t0 <u 1024 do
			mem64[s_work + t0] = t1
			t0 += 8
		end
		t0 = 65
		t0 <<= 2
		t1 = 48
		mem32[s_work + t0] = t1
		t0 = 66
		t0 <<= 2
		t1 = 16
		mem32[s_work + t0] = t1
		a0 := s_work
		a1 = 255
		a2 = 8
		a3 := s_work
		movi @t0, OFF_FNORM
		a3 += t0
		invoke fse.normalize_counts
		if r0 == 0 then
			a0 = 56
			invoke _exit_code
		end
		a0 := s_work
		movi @t0, OFF_FNORM
		a0 += t0
		a1 := s_work
		movi @t0, OFF_FDT
		a1 += t0
		invoke fse.build_dtable
		if r0 == 0 then
			a0 = 57
			invoke _exit_code
		end
		a0 := s_work
		movi @t0, OFF_FNORM
		a0 += t0
		a1 := s_work
		movi @t0, OFF_FCT
		a1 += t0
		invoke fse.build_ctable
		if r0 == 0 then
			a0 = 58
			invoke _exit_code
		end

		t0 = 0
		while t0 <u 64 do
			t1 := t0
			t1 &= 3
			if t1 == 3 then
				a0 = 66
			else
				a0 = 65
			end
			mem8[s_in + t0] = a0
			t0 += 1
		end

		// 5. dst_cap too small rejected by fse.encode
		t0 := s_work
		movi @t1, OFF_PARAMS
		t0 += t1
		mem64[t0 + fse.FseParams.src] = s_in
		t1 = 64
		mem64[t0 + fse.FseParams.src_len] = t1
		a1 := s_in
		movi @t1, IN_CAP
		a1 += t1
		mem64[t0 + fse.FseParams.dst] = a1
		t1 = 2
		mem64[t0 + fse.FseParams.dst_cap] = t1
		a1 := s_work
		movi @t1, OFF_FCT
		a1 += t1
		mem64[t0 + fse.FseParams.table] = a1
		a0 := t0
		invoke fse.encode
		if r1 ~= 0 then
			a0 = 59
			invoke _exit_code
		end

		// Encode valid FSE stream
		t0 := s_work
		movi @t1, OFF_PARAMS
		t0 += t1
		movi @t1, ENC_CAP
		mem64[t0 + fse.FseParams.dst_cap] = t1
		a0 := t0
		invoke fse.encode
		if r1 == 0 then
			a0 = 60
			invoke _exit_code
		end
		s_tlog := r0

		// 6. Truncated stream (only 2 bytes: 1B header + 1B < table_log bits) rejected by fse.decode
		t0 := s_work
		movi @t1, OFF_DPARMS
		t0 += t1
		a1 := s_in
		movi @t1, IN_CAP
		a1 += t1
		mem64[t0 + fse.FseParams.src] = a1
		t1 = 2
		mem64[t0 + fse.FseParams.src_len] = t1
		a1 := s_in
		movi @t1, IN_CAP + ENC_CAP
		a1 += t1
		mem64[t0 + fse.FseParams.dst] = a1
		movi @t1, DEC_CAP
		mem64[t0 + fse.FseParams.dst_cap] = t1
		a1 := s_work
		movi @t1, OFF_FDT
		a1 += t1
		mem64[t0 + fse.FseParams.table] = a1
		a0 := t0
		invoke fse.decode
		if r1 ~= 0 then
			a0 = 61
			invoke _exit_code
		end

		// 7. dst_cap < orig_len rejected by fse.decode
		t0 := s_work
		movi @t1, OFF_DPARMS
		t0 += t1
		mem64[t0 + fse.FseParams.src_len] = s_tlog
		t1 = 32
		mem64[t0 + fse.FseParams.dst_cap] = t1
		a0 := t0
		invoke fse.decode
		if r1 ~= 0 then
			a0 = 62
			invoke _exit_code
		end

		// 8. Missing sentinel (last byte == 0) rejected by fse.decode
		a1 := s_in
		movi @t1, IN_CAP
		a1 += t1
		t1 := s_tlog
		t1 -= 1
		t0 = 0
		mem8[a1 + t1] = t0
		t0 := s_work
		movi @t1, OFF_DPARMS
		t0 += t1
		movi @t1, DEC_CAP
		mem64[t0 + fse.FseParams.dst_cap] = t1
		a0 := t0
		invoke fse.decode
		if r1 ~= 0 then
			a0 = 63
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
echo "PASS: built dual-arch harness_x64 and harness_a64."

run_case() {
	local arch="$1" mode="$2" infile="$3"
	local out
	if [ "$arch" = "x64" ]; then
		out=$("$TMP/harness_x64" "$mode" < "$infile" | od -An -tu8 -N8 | tr -d ' \n')
	else
		out=$(run_a64 "$TMP/harness_a64" "$mode" < "$infile" | od -An -tu8 -N8 | tr -d ' \n')
	fi
	printf '%s' "$out"
}

echo "=== 6. Generate Test Vectors ==="
python3 - "$TMP" <<'PY'
import os, sys, random

tmp = sys.argv[1]

# Empty
open(f"{tmp}/empty.bin", "wb").write(b"")

# Lengths 1..19 (all mod-4 and mod-8 tails)
for n in range(1, 20):
	data = bytes([(i * 37 + 13) & 0xFF for i in range(n)])
	open(f"{tmp}/len_{n}.bin", "wb").write(data)

# Single-symbol degenerate streams
open(f"{tmp}/single_1.bin", "wb").write(b"A")
open(f"{tmp}/single_17.bin", "wb").write(b"A" * 17)
open(f"{tmp}/single_4096.bin", "wb").write(b"A" * 4096)

# Extreme skew (freq=1 vs freq=4095)
open(f"{tmp}/skew_4096.bin", "wb").write(b"a" * 4095 + b"b")

# English text (~12 KiB)
para = (
	b"Asymmetric Numeral Systems (ANS) is a family of entropy coding methods "
	b"introduced by Jarek Duda, used in data compression since 2014 due to "
	b"improved performance compared to previously used methods. ANS combines "
	b"the compression ratio of arithmetic coding with a processing cost similar "
	b"to that of Huffman coding. In the tabled variant tANS (FSE), this is "
	b"achieved by constructing a finite-state machine to operate on a large "
	b"alphabet without using multiplication. In rANS, a single natural number "
	b"state encodes the entire stream with byte-aligned renormalization.\n"
)
open(f"{tmp}/english.bin", "wb").write(para * 24)

# All-256-symbol uniform
open(f"{tmp}/uniform_256.bin", "wb").write(bytes(range(256)) * 16)

# High-entropy pseudorandom (8 KiB)
rng = random.Random(0x5A991E)
open(f"{tmp}/random_8k.bin", "wb").write(rng.randbytes(8192))

# Large 64 KiB structured stream for rANS
open(f"{tmp}/large_64k.bin", "wb").write((para * 130)[:65536])

# Large 32 KiB structured stream for FSE
open(f"{tmp}/large_32k.bin", "wb").write((para * 65)[:32768])

# Skewed binary with 20 symbols for table_log=5 test
open(f"{tmp}/small_alpha.bin", "wb").write(b"aaaaaaaabbbbccde" * 200)
PY

echo "=== 7. Dual-Arch Runtime Tests: rANS (1-way, 4-way, 8-way) ==="
for arch in x64 a64; do
	if [ "$arch" = "a64" ] && [ "$HOST_ARCH" != "aarch64" ] && [ -z "$A64_QEMU" ]; then
		echo "SKIP: qemu-aarch64 not available"
		continue
	fi
	echo "-- Testing rANS on $arch --"
	for mode in 1 4 8; do
		enc_empty=$(run_case "$arch" "$mode" "$TMP/empty.bin")
		[ "$enc_empty" -eq 0 ] || { echo "FAIL: rANS ${mode}-way empty expected 0, got $enc_empty"; exit 1; }

		for n in $(seq 1 19); do
			run_case "$arch" "$mode" "$TMP/len_${n}.bin" >/dev/null
		done

		for f in single_1.bin single_17.bin single_4096.bin skew_4096.bin uniform_256.bin random_8k.bin; do
			run_case "$arch" "$mode" "$TMP/$f" >/dev/null
		done

		eng_sz=$(wc -c < "$TMP/english.bin")
		eng_enc=$(run_case "$arch" "$mode" "$TMP/english.bin")
		max_ok=$((eng_sz * 65 / 100))
		if [ "$eng_enc" -ge "$max_ok" ]; then
			echo "FAIL: rANS ${mode}-way English compression ratio too poor ($eng_enc / $eng_sz >= 65%)"
			exit 1
		fi

		l64_enc=$(run_case "$arch" "$mode" "$TMP/large_64k.bin")
		echo "  $arch rANS ${mode}-way: english $eng_sz -> $eng_enc B ($((eng_enc * 100 / eng_sz))%), 64KiB -> $l64_enc B"
	done

	# rANS negative tests
	if [ "$arch" = "x64" ]; then
		"$TMP/harness_x64" r
	else
		run_a64 "$TMP/harness_a64" r
	fi
	echo "  $arch rANS negative tests: PASS"
done

echo "=== 8. Dual-Arch Runtime Tests: FSE (tANS) ==="
for arch in x64 a64; do
	if [ "$arch" = "a64" ] && [ "$HOST_ARCH" != "aarch64" ] && [ -z "$A64_QEMU" ]; then
		continue
	fi
	echo "-- Testing FSE on $arch --"
	enc_empty=$(run_case "$arch" f "$TMP/empty.bin")
	[ "$enc_empty" -eq 0 ] || { echo "FAIL: FSE empty expected 0, got $enc_empty"; exit 1; }

	for n in $(seq 1 19); do
		run_case "$arch" f "$TMP/len_${n}.bin" >/dev/null
	done

	for f in single_1.bin single_17.bin single_4096.bin skew_4096.bin uniform_256.bin random_8k.bin; do
		run_case "$arch" f "$TMP/$f" >/dev/null
	done

	# Test multiple table_log values: 5 (small alphabet), 8, 10, 11, 12
	run_case "$arch" f5 "$TMP/small_alpha.bin" >/dev/null
	for tlog_ch in 8 a b c; do
		run_case "$arch" "f${tlog_ch}" "$TMP/english.bin" >/dev/null
	done

	eng_sz=$(wc -c < "$TMP/english.bin")
	eng_enc=$(run_case "$arch" fb "$TMP/english.bin")
	max_ok=$((eng_sz * 65 / 100))
	if [ "$eng_enc" -ge "$max_ok" ]; then
		echo "FAIL: FSE English compression ratio too poor ($eng_enc / $eng_sz >= 65%)"
		exit 1
	fi

	l32_enc=$(run_case "$arch" fb "$TMP/large_32k.bin")
	echo "  $arch FSE (table_log=11): english $eng_sz -> $eng_enc B ($((eng_enc * 100 / eng_sz))%), 32KiB -> $l32_enc B"

	# FSE negative tests
	if [ "$arch" = "x64" ]; then
		"$TMP/harness_x64" n
	else
		run_a64 "$TMP/harness_a64" n
	fi
	echo "  $arch FSE negative tests: PASS"
done

echo "ALL std/enc/rans.hydro & std/enc/fse.hydro TESTS PASSED!"
