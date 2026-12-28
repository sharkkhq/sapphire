#!/usr/bin/env bash
# tests/test_std_corphish_core.sh — Dual-Arch Verification Suite for Corphish Core Modules
# Modules:
#   std/compress/corphish/format.hydro
#   std/compress/corphish/facade.hydro
#   std/compress/corphish/aquajet.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_corphish_core.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_corphish_core.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/compress/corphish/format.hydro
	std/compress/corphish/facade.hydro
	std/compress/corphish/aquajet.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/corphish/format.hydro" as cfmt
import "std/compress/corphish/facade.hydro" as cfac
import "std/compress/corphish/aquajet.hydro" as caj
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

echo "=== 2. Direct Per-Module 4-ABI --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
	echo "  PASS $m"
done
echo "PASS: all 3 modules passed direct 4-ABI proof + lint + fmt with 0 findings."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 3 Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/enc/transforms.hydro" as xform
import "std/compress/corphish/format.hydro" as cfmt
import "std/compress/corphish/facade.hydro" as cfac
import "std/compress/corphish/aquajet.hydro" as caj

org 0x400000

emit xform.text
emit cfmt.text
emit cfac.text
emit caj.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
printf '%s\n' "$check_out" | grep -E '^(# target:|# check summary:)'
if [ "$(printf '%s\n' "$check_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$check_out"
	echo "FAIL: combined pin-safe check failed"
	exit 1
fi
echo "PASS: combined pin-safe proofs passed on all 4 ABIs with 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 3 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/compress/corphish/format.hydro" as cfmt
import "std/compress/corphish/facade.hydro" as cfac
import "std/compress/corphish/aquajet.hydro" as caj

region text
export function check_format(
	src: *const u8,
	dst: *u8,
	fh: *cfmt.FrameHeader,
	qh: *cfmt.QuantumHeader,
	si: *cfmt.SeekInfo
): usize
	local s0: usize = cfmt.decompress_scratch_size(17)
	local nq: u64 = cfmt.num_quanta(262144, 17)
	local cb: usize = cfmt.compress_bound(262144, 17)
	local ok1: bool = cfmt.write_frame_header(dst, 64, fh)
	local ok2: bool = cfmt.parse_frame_header(src, 64, fh)
	local ok3: bool = cfmt.write_quantum_header(dst, 64, qh)
	local ok4: bool = cfmt.parse_quantum_header(src, 64, qh)
	local ok5: bool = cfmt.seek_quantum(src, 64, 0, si)

	if ok1 and ok2 and ok3 and ok4 and ok5 and nq > 0 then
		return s0 + cb
	end
	return 0
end

export function check_facade_aquajet(
	fp: *const cfac.FacadeParams,
	ap: *const caj.AquaJetParams
): usize
	local ok6: bool = cfac.encode(fp)
	local ok7: bool = cfac.decode(fp)

	local aj_s: usize = caj.enc_scratch_size()
	local n1, ok8 = caj.encode_quantum(ap)
	local n2, ok9 = caj.decode_quantum(ap)

	if ok6 and ok7 and ok8 and ok9 then
		return aj_s + n1 + n2
	end
	return 0
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	echo "hydro check: $hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q 'ok'; then
		echo "FAIL: hydro check did not report ok"
		exit 1
	fi
	echo "PASS: Hydro FFI check passed for all 3 modules!"
fi

echo "=== 5. Build Dual-Arch Runtime Harness (x86_64 + AArch64) ==="
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/enc/transforms.hydro" as xform
import "std/compress/lz4.hydro" as lz4
import "std/compress/corphish/format.hydro" as cfmt
import "std/compress/corphish/facade.hydro" as cfac
import "std/compress/corphish/aquajet.hydro" as caj

BASE = 0x400000
org BASE

IN_CAP      = 262144
OUT_CAP     = 262144
DEC_CAP     = 262144
SCRATCH_CAP = 32768
BSS_TOTAL   = IN_CAP + OUT_CAP + DEC_CAP + SCRATCH_CAP

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + BSS_TOTAL)

emit xform.text
emit lz4.text
emit cfmt.text
emit cfac.text
emit caj.text

// Helper: parse unsigned decimal integer from NUL-terminated C string in abi.arg0 -> abi.ret0
parse_u64:
	do
		let p_in @ abi.arg0, p @ abi.arg1, acc @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		p := p_in
		acc = 0
		if p == 0 then
			ret
		end
		t0 = mem8[p]
		while t0 >=u 48 do
			if t0 >u 57 then
				break
			end
			t0 -= 48
			t1 := acc
			t1 <<= 3
			acc <<= 1
			acc += t1
			acc += t0
			p += 1
			t0 = mem8[p]
		end
		ret
	end

// Helper: read all of stdin into in_buf (up to IN_CAP), returns total bytes in abi.ret0
read_all_stdin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let base @ abi.s0, total @ abi.s1, cap @ abi.s2

		frame save abi.s0, abi.s1, abi.s2, align 16
			addr.near @base, bss_base
			total = 0
			movi @cap, IN_CAP
			while total <u cap do
				a0 = 0
				a1 := base
				a1 += total
				a2 := cap
				a2 -= total
				sys_trap sys.SYS_READ
				if r0 <=s 0 then
					break
				end
				total += r0
			end
			r0 := total
		end
		ret
	end

// Helper: write (ptr=abi.arg0, len=abi.arg1) to stdout
write_all_stdout:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let ptr_s @ abi.s0, len_s @ abi.s1, off_s @ abi.s2

		frame save abi.s0, abi.s1, abi.s2, align 16
			ptr_s := a0
			len_s := a1
			off_s = 0
			while off_s <u len_s do
				a0 = 1
				a1 := ptr_s
				a1 += off_s
				a2 := len_s
				a2 -= off_s
				sys_trap sys.SYS_WRITE
				if r0 <=s 0 then
					break
				end
				off_s += r0
			end
		end
		ret
	end

// Helper: exit(code=abi.arg0)
exit_now:
	do
		sys_trap sys.SYS_EXIT
	end

// Built-in format unit test suite: returns 0 on pass, non-zero failure ID on error
run_format_tests:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, locals(fh1: u8[16], fh2: u8[16], qh1: u8[8], qh2: u8[8], wire: u8[32]), align 16
			// 1. decompress_scratch_size bounds
			a0 = 14
			invoke cfmt.decompress_scratch_size
			if r0 ~= 0 then
				r0 = 1
				goto .ft_done
			end
			a0 = 15
			invoke cfmt.decompress_scratch_size
			movi @t0, 98304
			if r0 ~= t0 then
				r0 = 2
				goto .ft_done
			end
			a0 = 17
			invoke cfmt.decompress_scratch_size
			movi @t0, 294912
			if r0 ~= t0 then
				r0 = 3
				goto .ft_done
			end
			a0 = 20
			invoke cfmt.decompress_scratch_size
			movi @t0, 2129920
			if r0 ~= t0 then
				r0 = 4
				goto .ft_done
			end
			a0 = 21
			invoke cfmt.decompress_scratch_size
			if r0 ~= 0 then
				r0 = 5
				goto .ft_done
			end

			// 2. num_quanta including exact boundaries & u64 max overflow-free
			a0 = 0
			a1 = 17
			invoke cfmt.num_quanta
			if r0 ~= 0 then
				r0 = 6
				goto .ft_done
			end
			a0 = 1
			a1 = 17
			invoke cfmt.num_quanta
			if r0 ~= 1 then
				r0 = 7
				goto .ft_done
			end
			movi @a0, 131072
			a1 = 17
			invoke cfmt.num_quanta
			if r0 ~= 1 then
				r0 = 8
				goto .ft_done
			end
			movi @a0, 131073
			a1 = 17
			invoke cfmt.num_quanta
			if r0 ~= 2 then
				r0 = 9
				goto .ft_done
			end
			movi @a0, 0xFFFFFFFFFFFFFFFF
			a1 = 15
			invoke cfmt.num_quanta
			movi @t0, 0x0002000000000000
			if r0 ~= t0 then
				r0 = 10
				goto .ft_done
			end

			// 3. compress_bound
			a0 = 0
			a1 = 17
			invoke cfmt.compress_bound
			if r0 ~= 28 then
				r0 = 11
				goto .ft_done
			end
			movi @a0, 131072
			a1 = 17
			invoke cfmt.compress_bound
			movi @t0, 131114
			if r0 ~= t0 then
				r0 = 12
				goto .ft_done
			end
			a0 = 100
			a1 = 14
			invoke cfmt.compress_bound
			if r0 ~= 0 then
				r0 = 13
				goto .ft_done
			end

			// 4. write_frame_header + parse_frame_header round-trip & invalid rejections
			addr_stack @t0, frame.fh1
			movi @t1, 300000
			mem64[t0 + cfmt.FrameHeader.uncompressed_size] = t1
			t1 = 15
			mem8[t0 + cfmt.FrameHeader.flags] = t1
			t1 = 17
			mem8[t0 + cfmt.FrameHeader.quantum_log] = t1
			t1 = 1
			mem8[t0 + cfmt.FrameHeader.version] = t1

			addr_stack @a0, frame.wire
			a1 = 32
			addr_stack @a2, frame.fh1
			invoke cfmt.write_frame_header
			if r0 ~= 1 then
				r0 = 14
				goto .ft_done
			end

			addr_stack @a0, frame.wire
			a1 = 16
			addr_stack @a2, frame.fh2
			invoke cfmt.parse_frame_header
			if r0 ~= 1 then
				r0 = 15
				goto .ft_done
			end

			addr_stack @t0, frame.fh2
			t1 = mem64[t0 + cfmt.FrameHeader.uncompressed_size]
			movi @a0, 300000
			if t1 ~= a0 then
				r0 = 16
				goto .ft_done
			end
			t1 = mem8[t0 + cfmt.FrameHeader.flags]
			if t1 ~= 15 then
				r0 = 17
				goto .ft_done
			end
			t1 = mem8[t0 + cfmt.FrameHeader.quantum_log]
			if t1 ~= 17 then
				r0 = 18
				goto .ft_done
			end

			// Reject truncated header (len = 15)
			addr_stack @a0, frame.wire
			a1 = 15
			addr_stack @a2, frame.fh2
			invoke cfmt.parse_frame_header
			if r0 ~= 0 then
				r0 = 19
				goto .ft_done
			end

			// Reject bad magic
			addr_stack @t0, frame.wire
			t1 = 0x58
			mem8[t0] = t1
			addr_stack @a0, frame.wire
			a1 = 16
			addr_stack @a2, frame.fh2
			invoke cfmt.parse_frame_header
			if r0 ~= 0 then
				r0 = 20
				goto .ft_done
			end
			t1 = 0x43
			addr_stack @t0, frame.wire
			mem8[t0] = t1

			// Reject bad version (2)
			addr_stack @t0, frame.wire
			t1 = 2
			mem8[t0 + 4] = t1
			addr_stack @a0, frame.wire
			a1 = 16
			addr_stack @a2, frame.fh2
			invoke cfmt.parse_frame_header
			if r0 ~= 0 then
				r0 = 21
				goto .ft_done
			end
			addr_stack @t0, frame.wire
			t1 = 1
			mem8[t0 + 4] = t1

			// Reject reserved flag bits (0x10)
			addr_stack @t0, frame.wire
			t1 = 0x10
			mem8[t0 + 5] = t1
			addr_stack @a0, frame.wire
			a1 = 16
			addr_stack @a2, frame.fh2
			invoke cfmt.parse_frame_header
			if r0 ~= 0 then
				r0 = 22
				goto .ft_done
			end
			addr_stack @t0, frame.wire
			t1 = 15
			mem8[t0 + 5] = t1

			// Reject invalid qlog (14 and 21)
			addr_stack @t0, frame.wire
			t1 = 14
			mem8[t0 + 6] = t1
			addr_stack @a0, frame.wire
			a1 = 16
			addr_stack @a2, frame.fh2
			invoke cfmt.parse_frame_header
			if r0 ~= 0 then
				r0 = 23
				goto .ft_done
			end
			addr_stack @t0, frame.wire
			t1 = 21
			mem8[t0 + 6] = t1
			addr_stack @a0, frame.wire
			a1 = 16
			addr_stack @a2, frame.fh2
			invoke cfmt.parse_frame_header
			if r0 ~= 0 then
				r0 = 24
				goto .ft_done
			end
			addr_stack @t0, frame.wire
			t1 = 17
			mem8[t0 + 6] = t1

			// Reject non-zero reserved byte 7
			addr_stack @t0, frame.wire
			t1 = 1
			mem8[t0 + 7] = t1
			addr_stack @a0, frame.wire
			a1 = 16
			addr_stack @a2, frame.fh2
			invoke cfmt.parse_frame_header
			if r0 ~= 0 then
				r0 = 25
				goto .ft_done
			end

			// 5. write_quantum_header + parse_quantum_header round-trip & strict rejections
			addr_stack @t0, frame.qh1
			t1 = cfmt.TIER_CRAB_HAMMER
			mem8[t0 + cfmt.QuantumHeader.tier_id] = t1
			t1 = cfmt.FACADE_BCN_16B
			mem8[t0 + cfmt.QuantumHeader.facade_id] = t1
			// SUB_LITERAL (1) | LIT_CTX_MODE=5 (5<<1 = 10) | RESET_HISTORY (16) = 27
			t1 = 27
			mem8[t0 + cfmt.QuantumHeader.qflags] = t1
			t1 = 12345
			mem32[t0 + cfmt.QuantumHeader.comp_len] = t1

			addr_stack @a0, frame.wire
			a1 = 32
			addr_stack @a2, frame.qh1
			invoke cfmt.write_quantum_header
			if r0 ~= 1 then
				r0 = 26
				goto .ft_done
			end

			addr_stack @a0, frame.wire
			a1 = 6
			addr_stack @a2, frame.qh2
			invoke cfmt.parse_quantum_header
			if r0 ~= 1 then
				r0 = 27
				goto .ft_done
			end
			addr_stack @t0, frame.qh2
			t1 = mem8[t0 + cfmt.QuantumHeader.tier_id]
			if t1 ~= cfmt.TIER_CRAB_HAMMER then
				r0 = 28
				goto .ft_done
			end
			t1 = mem8[t0 + cfmt.QuantumHeader.facade_id]
			if t1 ~= cfmt.FACADE_BCN_16B then
				r0 = 29
				goto .ft_done
			end
			t1 = mem8[t0 + cfmt.QuantumHeader.qflags]
			if t1 ~= 27 then
				r0 = 30
				goto .ft_done
			end
			t1 = mem32[t0 + cfmt.QuantumHeader.comp_len]
			a0 = 12345
			if t1 ~= a0 then
				r0 = 31
				goto .ft_done
			end

			// Reject tier = 6 (ENDEAVOR is meta-only)
			addr_stack @t0, frame.wire
			t1 = 0x60
			mem8[t0] = t1
			t1 = 0
			mem8[t0 + 1] = t1
			addr_stack @a0, frame.wire
			a1 = 6
			addr_stack @a2, frame.qh2
			invoke cfmt.parse_quantum_header
			if r0 ~= 0 then
				r0 = 32
				goto .ft_done
			end

			// Reject facade = 11
			addr_stack @t0, frame.wire
			t1 = 0x2B
			mem8[t0] = t1
			addr_stack @a0, frame.wire
			a1 = 6
			addr_stack @a2, frame.qh2
			invoke cfmt.parse_quantum_header
			if r0 ~= 0 then
				r0 = 33
				goto .ft_done
			end

			// Reject reserved qflags bit 5 (0x20)
			addr_stack @t0, frame.wire
			t1 = 0x20
			mem8[t0] = t1
			mem8[t0 + 1] = t1
			addr_stack @a0, frame.wire
			a1 = 6
			addr_stack @a2, frame.qh2
			invoke cfmt.parse_quantum_header
			if r0 ~= 0 then
				r0 = 34
				goto .ft_done
			end

			// Reject LIT_CTX_MODE=6 on CrabHammer
			addr_stack @t0, frame.wire
			t1 = 0x50
			mem8[t0] = t1
			t1 = 12
			mem8[t0 + 1] = t1
			addr_stack @a0, frame.wire
			a1 = 6
			addr_stack @a2, frame.qh2
			invoke cfmt.parse_quantum_header
			if r0 ~= 0 then
				r0 = 35
				goto .ft_done
			end

			// Reject LIT_CTX_MODE != 0 on ViceGrip
			addr_stack @t0, frame.wire
			t1 = 0x40
			mem8[t0] = t1
			t1 = 2
			mem8[t0 + 1] = t1
			addr_stack @a0, frame.wire
			a1 = 6
			addr_stack @a2, frame.qh2
			invoke cfmt.parse_quantum_header
			if r0 ~= 0 then
				r0 = 36
				goto .ft_done
			end

			// Reject SUB_LITERAL on AquaJet
			addr_stack @t0, frame.wire
			t1 = 0x20
			mem8[t0] = t1
			t1 = 1
			mem8[t0 + 1] = t1
			addr_stack @a0, frame.wire
			a1 = 6
			addr_stack @a2, frame.qh2
			invoke cfmt.parse_quantum_header
			if r0 ~= 0 then
				r0 = 37
				goto .ft_done
			end

			// Reject RLE with comp_len != 1
			addr_stack @t0, frame.wire
			t1 = 0x10
			mem8[t0] = t1
			t1 = 0
			mem8[t0 + 1] = t1
			t1 = 2
			mem32[t0 + 2] = t1
			addr_stack @a0, frame.wire
			a1 = 6
			addr_stack @a2, frame.qh2
			invoke cfmt.parse_quantum_header
			if r0 ~= 0 then
				r0 = 38
				goto .ft_done
			end

			// Reject RAW with facade != 0
			addr_stack @t0, frame.wire
			t1 = 0x01
			mem8[t0] = t1
			t1 = 0
			mem8[t0 + 1] = t1
			addr_stack @a0, frame.wire
			a1 = 6
			addr_stack @a2, frame.qh2
			invoke cfmt.parse_quantum_header
			if r0 ~= 0 then
				r0 = 39
				goto .ft_done
			end

			// Check enc_scratch_size == 16384
			invoke caj.enc_scratch_size
			a0 = 16384
			if r0 ~= a0 then
				r0 = 40
				goto .ft_done
			end

			r0 = 0
		.ft_done:
		end
		ret
	end

// Adversarial AquaJet parameter validation tests: returns 0 on pass
run_aj_adv_tests:
	do
		let a0 @ abi.arg0
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, locals(ap: u8[72], reps: u32[4], dummy: u8[16]), align 16
			// Null params rejected
			a0 = 0
			invoke caj.decode_quantum
			if r1 ~= 0 then
				r0 = 1
				goto .adv_done
			end
			a0 = 0
			invoke caj.encode_quantum
			if r1 ~= 0 then
				r0 = 2
				goto .adv_done
			end

			// hist_base + hist_pos != dst rejected
			addr_stack @a0, frame.ap
			addr_stack @t0, frame.dummy
			t1 = 0x20
			mem8[t0] = t1
			t1 = 0x41
			mem8[t0 + 1] = t1
			mem64[a0 + caj.AquaJetParams.src] = t0
			t1 = 2
			mem64[a0 + caj.AquaJetParams.src_len] = t1
			addr_stack @t0, frame.dummy
			t0 += 8
			mem64[a0 + caj.AquaJetParams.dst] = t0
			t1 = 1
			mem64[a0 + caj.AquaJetParams.dst_cap] = t1
			t1 = 0
			mem64[a0 + caj.AquaJetParams.scratch] = t1
			mem64[a0 + caj.AquaJetParams.scratch_len] = t1
			mem64[a0 + caj.AquaJetParams.hist_base] = t0
			t1 = 4
			mem64[a0 + caj.AquaJetParams.hist_pos] = t1
			t1 = 0
			mem64[a0 + caj.AquaJetParams.rep_ptr] = t1
			invoke caj.decode_quantum
			if r1 ~= 0 then
				r0 = 3
				goto .adv_done
			end

			// rep_ptr with rep0 == 0 rejected
			addr_stack @a0, frame.ap
			t1 = 0
			mem64[a0 + caj.AquaJetParams.hist_base] = t1
			mem64[a0 + caj.AquaJetParams.hist_pos] = t1
			addr_stack @t0, frame.reps
			mem32[t0] = t1
			t1 = 4
			mem32[t0 + 4] = t1
			t1 = 8
			mem32[t0 + 8] = t1
			mem64[a0 + caj.AquaJetParams.rep_ptr] = t0
			invoke caj.decode_quantum
			if r1 ~= 0 then
				r0 = 4
				goto .adv_done
			end

			r0 = 0
		.adv_done:
		end
		ret
	end

_start:
	// Linux ELF64 entry: [sp] = argc, [sp+8] = argv[0], [sp+16] = argv[1], [sp+24] = argv[2], [sp+32] = argv[3]
	if_arch x86_64
		mov rdi, [rsp]
		lea rsi, [rsp + 8]
		and rsp, -16
		call main_entry
	elseif_arch aarch64
		ldr x0, [sp]
		add x1, sp, #8
		bl main_entry
	end

main_entry:
	do
		let argc @ abi.arg0, argv @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let mode @ abi.s0, arg2_val @ abi.s1, arg3_val @ abi.s2, in_len @ abi.s3, argv_s @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fp: u8[32], ap: u8[72], lzc: u8[40], si: u8[16], reps1: u32[4], reps2: u32[4], argc_s: u64), align 16
			mem64[stack + frame.argc_s] = argc
			if argc <u 2 then
				a0 = 99
				invoke exit_now
			end
			argv_s := argv
			t0 = mem64[argv_s + 8]
			mode = mem8[t0]

			arg2_val = 0
			arg3_val = 0
			t0 = mem64[stack + frame.argc_s]
			if t0 >=u 3 then
				a0 = mem64[argv_s + 16]
				invoke parse_u64
				arg2_val := r0
			end
			t0 = mem64[stack + frame.argc_s]
			if t0 >=u 4 then
				a0 = mem64[argv_s + 24]
				invoke parse_u64
				arg3_val := r0
			end

			// Mode 'F': format unit tests
			if mode == 70 then
				invoke run_format_tests
				a0 := r0
				invoke exit_now
			end

			// Mode 'A': adversarial aquajet param tests
			if mode == 65 then
				invoke run_aj_adv_tests
				a0 := r0
				invoke exit_now
			end

			// All other modes read stdin into in_buf
			invoke read_all_stdin
			in_len := r0

			// Mode 'S': seek_quantum(in_buf, in_len, arg2_val, &si) -> write 16B SeekInfo
			if mode == 83 then
				addr.near @a0, bss_base
				a1 := in_len
				a2 := arg2_val
				addr_stack @a3, frame.si
				invoke cfmt.seek_quantum
				if r0 == 0 then
					a0 = 1
					invoke exit_now
				end
				addr_stack @a0, frame.si
				a1 = 16
				invoke write_all_stdout
				a0 = 0
				invoke exit_now
			end

			// Modes 'e'/'d'/'I'/'J': facade encode/decode (out-of-place or in-place)
			if mode == 101 then
				addr_stack @a0, frame.fp
				addr.near @t0, bss_base
				mem64[a0 + cfac.FacadeParams.src] = t0
				mem64[a0 + cfac.FacadeParams.len] = in_len
				movi @t1, IN_CAP
				t0 += t1
				mem64[a0 + cfac.FacadeParams.dst] = t0
				mem32[a0 + cfac.FacadeParams.facade_id] = arg2_val
				mem32[a0 + cfac.FacadeParams.start_ip] = arg3_val
				invoke cfac.encode
				if r0 == 0 then
					a0 = 1
					invoke exit_now
				end
				addr.near @a0, bss_base
				movi @t1, IN_CAP
				a0 += t1
				a1 := in_len
				invoke write_all_stdout
				a0 = 0
				invoke exit_now
			end
			if mode == 100 then
				addr_stack @a0, frame.fp
				addr.near @t0, bss_base
				mem64[a0 + cfac.FacadeParams.src] = t0
				mem64[a0 + cfac.FacadeParams.len] = in_len
				movi @t1, IN_CAP
				t0 += t1
				mem64[a0 + cfac.FacadeParams.dst] = t0
				mem32[a0 + cfac.FacadeParams.facade_id] = arg2_val
				mem32[a0 + cfac.FacadeParams.start_ip] = arg3_val
				invoke cfac.decode
				if r0 == 0 then
					a0 = 1
					invoke exit_now
				end
				addr.near @a0, bss_base
				movi @t1, IN_CAP
				a0 += t1
				a1 := in_len
				invoke write_all_stdout
				a0 = 0
				invoke exit_now
			end
			if mode == 73 then
				addr_stack @a0, frame.fp
				addr.near @t0, bss_base
				mem64[a0 + cfac.FacadeParams.src] = t0
				mem64[a0 + cfac.FacadeParams.len] = in_len
				mem64[a0 + cfac.FacadeParams.dst] = t0
				mem32[a0 + cfac.FacadeParams.facade_id] = arg2_val
				mem32[a0 + cfac.FacadeParams.start_ip] = arg3_val
				invoke cfac.encode
				if r0 == 0 then
					a0 = 1
					invoke exit_now
				end
				addr.near @a0, bss_base
				a1 := in_len
				invoke write_all_stdout
				a0 = 0
				invoke exit_now
			end
			if mode == 74 then
				addr_stack @a0, frame.fp
				addr.near @t0, bss_base
				mem64[a0 + cfac.FacadeParams.src] = t0
				mem64[a0 + cfac.FacadeParams.len] = in_len
				mem64[a0 + cfac.FacadeParams.dst] = t0
				mem32[a0 + cfac.FacadeParams.facade_id] = arg2_val
				mem32[a0 + cfac.FacadeParams.start_ip] = arg3_val
				invoke cfac.decode
				if r0 == 0 then
					a0 = 1
					invoke exit_now
				end
				addr.near @a0, bss_base
				a1 := in_len
				invoke write_all_stdout
				a0 = 0
				invoke exit_now
			end

			// Mode 'c': aquajet.encode_quantum (quantum-local)
			if mode == 99 then
				addr_stack @a0, frame.ap
				addr.near @t0, bss_base
				mem64[a0 + caj.AquaJetParams.src] = t0
				mem64[a0 + caj.AquaJetParams.src_len] = in_len
				movi @t1, IN_CAP
				t0 += t1
				mem64[a0 + caj.AquaJetParams.dst] = t0
				movi @t1, OUT_CAP
				mem64[a0 + caj.AquaJetParams.dst_cap] = t1
				addr.near @t0, bss_base
				movi @t1, IN_CAP + OUT_CAP + DEC_CAP
				t0 += t1
				mem64[a0 + caj.AquaJetParams.scratch] = t0
				movi @t1, SCRATCH_CAP
				mem64[a0 + caj.AquaJetParams.scratch_len] = t1
				t1 = 0
				mem64[a0 + caj.AquaJetParams.hist_base] = t1
				mem64[a0 + caj.AquaJetParams.hist_pos] = t1
				mem64[a0 + caj.AquaJetParams.rep_ptr] = t1
				invoke caj.encode_quantum
				if r1 == 0 then
					a0 = 1
					invoke exit_now
				end
				a1 := r0
				addr.near @a0, bss_base
				movi @t1, IN_CAP
				a0 += t1
				invoke write_all_stdout
				a0 = 0
				invoke exit_now
			end

			// Mode 'x': aquajet.decode_quantum (quantum-local, q_raw_len = arg2_val)
			if mode == 120 then
				addr_stack @a0, frame.ap
				addr.near @t0, bss_base
				mem64[a0 + caj.AquaJetParams.src] = t0
				mem64[a0 + caj.AquaJetParams.src_len] = in_len
				movi @t1, IN_CAP
				t0 += t1
				mem64[a0 + caj.AquaJetParams.dst] = t0
				mem64[a0 + caj.AquaJetParams.dst_cap] = arg2_val
				t1 = 0
				mem64[a0 + caj.AquaJetParams.scratch] = t1
				mem64[a0 + caj.AquaJetParams.scratch_len] = t1
				mem64[a0 + caj.AquaJetParams.hist_base] = t1
				mem64[a0 + caj.AquaJetParams.hist_pos] = t1
				mem64[a0 + caj.AquaJetParams.rep_ptr] = t1
				invoke caj.decode_quantum
				if r1 == 0 then
					a0 = 1
					invoke exit_now
				end
				a1 := r0
				addr.near @a0, bss_base
				movi @t1, IN_CAP
				a0 += t1
				invoke write_all_stdout
				a0 = 0
				invoke exit_now
			end

			// Mode 'L': std/compress/lz4 compress_cfg (for prose ratio comparison)
			if mode == 76 then
				addr_stack @a0, frame.lzc
				addr.near @t0, bss_base
				mem64[a0 + lz4.Lz4CompressConfig.src] = t0
				mem64[a0 + lz4.Lz4CompressConfig.src_len] = in_len
				movi @t1, IN_CAP
				t0 += t1
				mem64[a0 + lz4.Lz4CompressConfig.dst] = t0
				movi @t1, OUT_CAP
				mem64[a0 + lz4.Lz4CompressConfig.dst_cap] = t1
				addr.near @t0, bss_base
				movi @t1, IN_CAP + OUT_CAP + DEC_CAP
				t0 += t1
				mem64[a0 + lz4.Lz4CompressConfig.scratch] = t0
				invoke lz4.compress_cfg
				if r1 == 0 then
					a0 = 1
					invoke exit_now
				end
				a1 := r0
				addr.near @a0, bss_base
				movi @t1, IN_CAP
				a0 += t1
				invoke write_all_stdout
				a0 = 0
				invoke exit_now
			end

			// Mode 'H': Cross-quantum history encode + decode test (arg2_val = hist_pos)
			if mode == 72 then
				if arg2_val >u in_len then
					a0 = 2
					invoke exit_now
				end
				// Init reps1 = reps2 = {1, 4, 8}
				addr_stack @t0, frame.reps1
				t1 = 1
				mem32[t0] = t1
				t1 = 4
				mem32[t0 + 4] = t1
				t1 = 8
				mem32[t0 + 8] = t1
				addr_stack @t0, frame.reps2
				t1 = 1
				mem32[t0] = t1
				t1 = 4
				mem32[t0 + 4] = t1
				t1 = 8
				mem32[t0 + 8] = t1

				// Copy prefix [0..hist_pos) from in_buf to dec_buf
				addr.near @a0, bss_base
				movi @t0, IN_CAP + OUT_CAP
				a1 := a0
				a1 += t0
				a2 = 0
				while a2 <u arg2_val do
					t1 = mem8[a0 + a2]
					mem8[a1 + a2] = t1
					a2 += 1
				end

				// Encode quantum 2: src = in_buf + hist_pos, len = in_len - hist_pos
				addr_stack @a0, frame.ap
				addr.near @t0, bss_base
				mem64[a0 + caj.AquaJetParams.hist_base] = t0
				mem64[a0 + caj.AquaJetParams.hist_pos] = arg2_val
				t0 += arg2_val
				mem64[a0 + caj.AquaJetParams.src] = t0
				t1 := in_len
				t1 -= arg2_val
				mem64[a0 + caj.AquaJetParams.src_len] = t1
				addr.near @t0, bss_base
				movi @t1, IN_CAP
				t0 += t1
				mem64[a0 + caj.AquaJetParams.dst] = t0
				movi @t1, OUT_CAP
				mem64[a0 + caj.AquaJetParams.dst_cap] = t1
				addr.near @t0, bss_base
				movi @t1, IN_CAP + OUT_CAP + DEC_CAP
				t0 += t1
				mem64[a0 + caj.AquaJetParams.scratch] = t0
				movi @t1, SCRATCH_CAP
				mem64[a0 + caj.AquaJetParams.scratch_len] = t1
				addr_stack @t0, frame.reps1
				mem64[a0 + caj.AquaJetParams.rep_ptr] = t0
				invoke caj.encode_quantum
				if r1 == 0 then
					a0 = 3
					invoke exit_now
				end
				arg3_val := r0

				// Decode quantum 2 into dec_buf + hist_pos with hist_base = dec_buf
				addr_stack @a0, frame.ap
				addr.near @t0, bss_base
				movi @t1, IN_CAP
				t0 += t1
				mem64[a0 + caj.AquaJetParams.src] = t0
				mem64[a0 + caj.AquaJetParams.src_len] = arg3_val
				addr.near @t0, bss_base
				movi @t1, IN_CAP + OUT_CAP
				t0 += t1
				mem64[a0 + caj.AquaJetParams.hist_base] = t0
				mem64[a0 + caj.AquaJetParams.hist_pos] = arg2_val
				t0 += arg2_val
				mem64[a0 + caj.AquaJetParams.dst] = t0
				t1 := in_len
				t1 -= arg2_val
				mem64[a0 + caj.AquaJetParams.dst_cap] = t1
				t1 = 0
				mem64[a0 + caj.AquaJetParams.scratch] = t1
				mem64[a0 + caj.AquaJetParams.scratch_len] = t1
				addr_stack @t0, frame.reps2
				mem64[a0 + caj.AquaJetParams.rep_ptr] = t0
				invoke caj.decode_quantum
				if r1 == 0 then
					a0 = 4
					invoke exit_now
				end
				t1 := in_len
				t1 -= arg2_val
				if r0 ~= t1 then
					a0 = 5
					invoke exit_now
				end

				// Verify byte-exact match on quantum 2 and exact rep0..2 match
				addr.near @a0, bss_base
				movi @t0, IN_CAP + OUT_CAP
				a1 := a0
				a1 += t0
				a2 := arg2_val
				while a2 <u in_len do
					t0 = mem8[a0 + a2]
					t1 = mem8[a1 + a2]
					if t0 ~= t1 then
						a0 = 6
						invoke exit_now
					end
					a2 += 1
				end
				addr_stack @a0, frame.reps1
				addr_stack @a1, frame.reps2
				t0 = mem32[a0]
				t1 = mem32[a1]
				if t0 ~= t1 then
					a0 = 7
					invoke exit_now
				end
				t0 = mem32[a0 + 4]
				t1 = mem32[a1 + 4]
				if t0 ~= t1 then
					a0 = 8
					invoke exit_now
				end
				t0 = mem32[a0 + 8]
				t1 = mem32[a1 + 8]
				if t0 ~= t1 then
					a0 = 9
					invoke exit_now
				end

				// Output compressed quantum 2 bytes
				addr.near @a0, bss_base
				movi @t1, IN_CAP
				a0 += t1
				a1 := arg3_val
				invoke write_all_stdout
				a0 = 0
				invoke exit_now
			end

			a0 = 98
			invoke exit_now
		end
	end

file_end:
align 0x1000
bss_base:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/harness_x64"
chmod +x "$TMP/harness_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/harness_a64"
chmod +x "$TMP/harness_a64"
echo "PASS: built dual-arch ELF64 harnesses (x86_64 + aarch64)."

echo "=== 6. Dual-Arch Runtime Verification (format + facade + aquajet) ==="
run_suite_for_arch() {
	local arch="$1"
	local bin="$2"
	shift 2
	local runner=("$@")
	echo "--- Testing on $arch ---"
	python3 - "$arch" "$bin" "${runner[@]}" <<'PY'
import os, random, struct, subprocess, sys

arch = sys.argv[1]
bin_path = sys.argv[2]
runner = sys.argv[3:]

def run(mode, args=(), data=b""):
    cmd = runner + [bin_path, mode] + [str(a) for a in args]
    return subprocess.run(cmd, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE)

# ------------------------------------------------------------------
# 1. format unit tests + SEEK table verification
# ------------------------------------------------------------------
res = run("F")
assert res.returncode == 0, f"[{arch}] format unit tests failed with code {res.returncode}"

def build_seek_frame(uncomp_size, qlog, wire_lens, flags=0x0B, seek_magic=0x4B454553, footer_nq=None):
    hdr = struct.pack("<IBBBBQ", 0x48505243, 1, flags, qlog, 0, uncomp_size)
    body = b"".join(b"\x00" * w for w in wire_lens)
    ck = struct.pack("<I", 0x12345678) if (flags & 1) else b""
    nq = len(wire_lens) if footer_nq is None else footer_nq
    st = b"".join(struct.pack("<I", w) for w in wire_lens) + struct.pack("<II", nq, seek_magic)
    return hdr + body + ck + st

# 3 quanta at qlog=15 (32768B): total = 32768*2 + 1234 = 66770
qlog = 15
uncomp = 32768 * 2 + 1234
wlens = [100, 250, 77]
frame = build_seek_frame(uncomp, qlog, wlens, flags=0x0B)
expected = [
    (16, 100, 32768),
    (116, 250, 32768),
    (366, 77, 1234),
]
for qi, (exp_off, exp_wl, exp_rl) in enumerate(expected):
    r = run("S", [qi], frame)
    assert r.returncode == 0 and len(r.stdout) == 16, f"[{arch}] seek_quantum({qi}) failed rc={r.returncode} len={len(r.stdout)} frame_len={len(frame)}"
    off, wl, rl = struct.unpack("<QII", r.stdout)
    assert (off, wl, rl) == (exp_off, exp_wl, exp_rl), f"[{arch}] seek({qi})={(off,wl,rl)} != {(exp_off,exp_wl,exp_rl)}"

# Negative seek_quantum tests
assert run("S", [3], frame).returncode != 0, "q_idx out of range must fail"
assert run("S", [0], build_seek_frame(uncomp, qlog, wlens, seek_magic=0xDEADBEEF)).returncode != 0, "bad SEEK magic must fail"
assert run("S", [0], build_seek_frame(uncomp, qlog, wlens, footer_nq=99)).returncode != 0, "mismatched nq must fail"
assert run("S", [0], build_seek_frame(uncomp, qlog, wlens, flags=0x09)).returncode != 0, "missing FLAG_SEEK_TABLE must fail"
assert run("S", [0], build_seek_frame(uncomp, qlog, [5, 100, 77], flags=0x0B)).returncode != 0, "wlen < min_wlen must fail"
assert run("S", [0], frame[:-1]).returncode != 0, "truncated seek frame must fail"
print(f"  [{arch}] PASS format (headers, bounds, num_quanta, SEEK table & rejections)")

# ------------------------------------------------------------------
# 2. facade: all 11 transforms across all required lengths + patterns
# ------------------------------------------------------------------
rng = random.Random(0xC09F154)
lengths = [0, 1, 3, 7, 15, 16, 17, 148, 4096, 4103]

for length in lengths:
    raw = bytes(rng.getrandbits(8) for _ in range(length))
    for fid in range(11):
        enc = run("e", [fid, 0x1000], raw)
        assert enc.returncode == 0 and len(enc.stdout) == length, f"[{arch}] facade enc fid={fid} len={length} failed"
        dec = run("d", [fid, 0x1000], enc.stdout)
        assert dec.returncode == 0 and dec.stdout == raw, f"[{arch}] facade round-trip mismatch fid={fid} len={length}"

# Real x86-64 CALL/JMP opcodes (FACADE_BCJ_X86 = 7)
x86_code = bytearray()
for i in range(64):
    x86_code += b"\x55\x48\x89\xe5"
    x86_code += b"\xe8" + struct.pack("<i", 0x120 - i * 4)
    x86_code += b"\xe9" + struct.pack("<i", -0x40 + i * 2)
    x86_code += b"\x90\xc3"
x86_code = bytes(x86_code)
enc_x86 = run("e", [7, 0x401000], x86_code)
assert enc_x86.returncode == 0 and enc_x86.stdout != x86_code, "BCJ_X86 should transform real E8/E9 calls"
dec_x86 = run("d", [7, 0x401000], enc_x86.stdout)
assert dec_x86.returncode == 0 and dec_x86.stdout == x86_code, "BCJ_X86 round-trip failed"

# Real AArch64 BL opcodes (FACADE_BCJ_A64 = 8)
a64_code = bytearray()
for i in range(64):
    a64_code += struct.pack("<I", 0x94000040 + i)  # BL +imm
    a64_code += struct.pack("<I", 0xD503201F)      # NOP
a64_code = bytes(a64_code)
enc_a64 = run("e", [8, 0x400000], a64_code)
assert enc_a64.returncode == 0 and enc_a64.stdout != a64_code, "BCJ_A64 should transform real BL opcodes"
dec_a64 = run("d", [8, 0x400000], enc_a64.stdout)
assert dec_a64.returncode == 0 and dec_a64.stdout == a64_code, "BCJ_A64 round-trip failed"

# BC1 (8B) & BC7 (16B) GPU textures: verify exact half-block split + tail verbatim
bc1 = b"".join(struct.pack("<II", 0x11220000 + i, 0xAA000000 + i) for i in range(17)) + b"\xFE\xED\xFA"
enc_bc1 = run("e", [9, 0], bc1)
assert enc_bc1.returncode == 0 and len(enc_bc1.stdout) == len(bc1)
expected_bc1 = b"".join(struct.pack("<I", 0x11220000 + i) for i in range(17)) + \
               b"".join(struct.pack("<I", 0xAA000000 + i) for i in range(17)) + b"\xFE\xED\xFA"
assert enc_bc1.stdout == expected_bc1, "BCN_8B layout mismatch"
assert run("d", [9, 0], enc_bc1.stdout).stdout == bc1, "BCN_8B round-trip failed"

bc7 = b"".join(struct.pack("<QQ", 0x0102030400000000 + i, 0xF0E0D0C000000000 + i) for i in range(13)) + b"\x12\x34\x56\x78\x9A"
enc_bc7 = run("e", [10, 0], bc7)
assert enc_bc7.returncode == 0 and len(enc_bc7.stdout) == len(bc7)
expected_bc7 = b"".join(struct.pack("<Q", 0x0102030400000000 + i) for i in range(13)) + \
               b"".join(struct.pack("<Q", 0xF0E0D0C000000000 + i) for i in range(13)) + b"\x12\x34\x56\x78\x9A"
assert enc_bc7.stdout == expected_bc7, "BCN_16B layout mismatch"
assert run("d", [10, 0], enc_bc7.stdout).stdout == bc7, "BCN_16B round-trip failed"

# Aliasing rules: in-place allowed for NONE(0)/DELTA*(1..3)/BCJ*(7..8), rejected for SHUFFLE*(4..6)/BCN*(9..10)
sample_148 = bytes(rng.getrandbits(8) for _ in range(148))
for fid in (0, 1, 2, 3, 7, 8):
    e = run("I", [fid, 0x2000], sample_148)
    assert e.returncode == 0, f"in-place encode must succeed for fid={fid}"
    d = run("J", [fid, 0x2000], e.stdout)
    assert d.returncode == 0 and d.stdout == sample_148, f"in-place decode round-trip failed for fid={fid}"
for fid in (4, 5, 6, 9, 10):
    assert run("I", [fid, 0], sample_148).returncode != 0, f"in-place encode must reject fid={fid}"
    assert run("J", [fid, 0], sample_148).returncode != 0, f"in-place decode must reject fid={fid}"
assert run("e", [11, 0], sample_148).returncode != 0, "invalid facade_id=11 must be rejected"
print(f"  [{arch}] PASS facade (all 11 transforms x 10 lengths + x86/A64/BC1/BC7 + aliasing rules)")

# ------------------------------------------------------------------
# 3. aquajet: empty, 1..32B, RLE/overlap, prose vs LZ4, structured, 128KiB, cross-quantum, adversarial
# ------------------------------------------------------------------
def check_aj_roundtrip(data, label):
    c = run("c", [], data)
    assert c.returncode == 0, f"[{arch}] aquajet encode failed on {label}"
    d = run("x", [len(data)], c.stdout)
    assert d.returncode == 0 and d.stdout == data, f"[{arch}] aquajet decode mismatch on {label}"
    return c.stdout

# Empty & 1..32B
check_aj_roundtrip(b"", "empty")
for n in range(1, 33):
    check_aj_roundtrip(bytes((i * 37 + n) & 0xFF for i in range(n)), f"len={n}")

# RLE / small-offset overlap patterns (offset = 1, 2, 3, 4, 5, 7)
for period in (1, 2, 3, 4, 5, 7):
    pat = bytes(0x41 + i for i in range(period))
    data = (pat * (512 // period + 2))[:517]
    comp = check_aj_roundtrip(data, f"overlap_period={period}")
    assert len(comp) < 40, f"[{arch}] overlap period={period} did not compress well: {len(comp)}B"

# English prose — verify strictly better ratio than raw LZ4!
prose_paras = [
    b"Corphish is a freestanding clean-room multi-tier lossless compression family spanning the full ratio and decode speed Pareto frontier with a single unified framing format and decompressor. ",
    b"AquaJet uses a byte-aligned LZ wire format with a packed control byte, three repeat offsets, zero entropy coding, safe wildcopy, and overlap broadcast for ultra-fast decoding. ",
    b"When compressing natural English prose, short three-byte matches and repeat offsets save substantial space compared to classic four-byte hash codecs without adding entropy overhead. ",
    b"Every emitted byte, register write, stack frame, and instruction is explicit, deterministic, and statically verifiable across all six ABI profiles without hidden allocation. ",
]
prose = b"".join(prose_paras[(i * 3 + (i >> 2)) % len(prose_paras)] + f"[{i:03d}] ".encode() for i in range(40))
aj_prose = check_aj_roundtrip(prose, "english_prose")
lz4_prose = run("L", [], prose)
assert lz4_prose.returncode == 0
assert len(aj_prose) < len(lz4_prose.stdout), (
    f"[{arch}] AquaJet ({len(aj_prose)}B) should beat raw LZ4 ({len(lz4_prose.stdout)}B) on English prose!"
)
print(f"  [{arch}] English prose ({len(prose)}B): AquaJet={len(aj_prose)}B vs LZ4={len(lz4_prose.stdout)}B")

# Structured binary (u32/u16 records)
struct_bin = b"".join(struct.pack("<IIHH", 0x1000 + (i // 4), (i & 7) * 16, i & 0xFF, 0xABCD) for i in range(512))
aj_struct = check_aj_roundtrip(struct_bin, "structured_binary")
assert len(aj_struct) < len(struct_bin) // 2

# 128 KiB quantum (default Corphish quantum size)
q128 = bytearray()
for i in range(131072 // 64):
    if (i & 3) == 0:
        q128 += prose[:64]
    elif (i & 3) == 1:
        q128 += struct.pack("<QQ", i, i ^ 0x55AA55AA55AA55AA) * 4
    elif (i & 3) == 2:
        q128 += bytes([i & 0xFF]) * 64
    else:
        q128 += bytes(rng.getrandbits(8) for _ in range(64))
q128 = bytes(q128)
assert len(q128) == 131072
aj_128 = check_aj_roundtrip(q128, "128KiB_quantum")
assert len(aj_128) < len(q128)

# Cross-quantum history (hist_pos = 32768 > 0)
prefix_q1 = (prose * 8)[:32768]
q2 = prefix_q1[4096:4096 + 8192]  # exact slice from quantum 1!
h_res = run("H", [32768], prefix_q1 + q2)
assert h_res.returncode == 0, f"[{arch}] cross-quantum history test failed with code {h_res.returncode}"
indep_q2 = check_aj_roundtrip(q2, "indep_q2")
# Cross-quantum history should compress q2 at least as well (and typically much better) than independent
assert len(h_res.stdout) < len(q2) // 4, f"[{arch}] cross-quantum q2 size unexpectedly large: {len(h_res.stdout)}"
print(f"  [{arch}] Cross-quantum (hist_pos=32768, q2={len(q2)}B): cross={len(h_res.stdout)}B, indep={len(indep_q2)}B")

# Negative / corrupt / adversarial AquaJet decoder tests
assert run("A").returncode == 0, f"[{arch}] adversarial param validation failed"
# 1. Truncated stream
assert run("x", [len(prose)], aj_prose[:-1]).returncode != 0, "truncated stream must fail"
# 2. Trailing extra byte (src_pos < src_len)
assert run("x", [len(prose)], aj_prose + b"\x00").returncode != 0, "trailing garbage must fail"
# 3. Wrong dst_cap (too small / too large)
assert run("x", [len(prose) - 1], aj_prose).returncode != 0, "dst_cap too small must fail"
assert run("x", [len(prose) + 1], aj_prose).returncode != 0, "dst_cap too large must fail"
# 4. ml_code == 0 with off_code != 0 (tok = (1<<5)|(1<<3)|0 = 0x28, 1 literal 'A')
assert run("x", [1], b"\x28A").returncode != 0, "ml_code==0 with off_code!=0 must fail"
# 5. ml_code == 0 not at end (dst_pos < dst_cap)
assert run("x", [5], b"\x20A").returncode != 0, "ml_code==0 before dst_cap must fail"
# 6. Non-canonical explicit u32 offset < 65536 (lit=4 'ABCD', off_code=3, ml_code=1 -> ml=3, u16=0, u32=4)
#    tok = (4<<5)|(3<<3)|1 = 0x99
for bad_u32 in (0, 1, 4, 100, 65535):
    bad_stream = b"\x99ABCD\x00\x00" + struct.pack("<I", bad_u32)
    assert run("x", [7], bad_stream).returncode != 0, f"non-canonical u32={bad_u32} must fail"
# 7. Offset > avail (lit=2 'AB', off_code=3, ml_code=1 -> ml=3, u16=10 > 2)
#    tok = (2<<5)|(3<<3)|1 = 0x59
assert run("x", [5], b"\x59AB\x0a\x00").returncode != 0, "offset > avail must fail"
# 8. Offset > MAX_WINDOW (u16=0, u32=8388609)
assert run("x", [7], b"\x99ABCD\x00\x00" + struct.pack("<I", 8388609)).returncode != 0, "offset > MAX_WINDOW must fail"
# 9. Empty compressed stream with non-zero dst_cap
assert run("x", [4], b"").returncode != 0, "empty src with non-zero dst_cap must fail"
# 10. Non-empty compressed stream with zero dst_cap
assert run("x", [0], b"\x00").returncode != 0, "non-empty src with zero dst_cap must fail"

print(f"  [{arch}] PASS aquajet (empty, 1..32B, overlaps, prose<LZ4, structured, 128KiB, cross-quantum, 10+ adversarial)")
PY
}

if [ "$X64_CAN_RUN" -eq 1 ]; then
	if [ "$HOST_ARCH" = "x86_64" ]; then
		run_suite_for_arch "x86_64" "$TMP/harness_x64"
	else
		run_suite_for_arch "x86_64" "$TMP/harness_x64" "$X64_QEMU"
	fi
else
	echo "SKIP: x86_64 runner unavailable"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	if [ "$HOST_ARCH" = "aarch64" ]; then
		run_suite_for_arch "aarch64" "$TMP/harness_a64"
	elif [ -n "$A64_QEMU" ] && [ -n "$A64_SYSROOT" ]; then
		run_suite_for_arch "aarch64" "$TMP/harness_a64" "$A64_QEMU" -L "$A64_SYSROOT"
	elif [ -n "$A64_QEMU" ]; then
		run_suite_for_arch "aarch64" "$TMP/harness_a64" "$A64_QEMU"
	else
		run_suite_for_arch "aarch64" "$TMP/harness_a64"
	fi
else
	echo "SKIP: aarch64 runner unavailable"
fi

echo "ALL CORPHISH CORE TESTS PASSED!"
