#!/usr/bin/env bash
# tests/test_std_enc_bits.sh — Dual-Arch Verification Suite for Issue #114
# Modules: std/enc/bitstream.hydro, std/enc/huffman.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_enc_bits.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_enc_bits.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/enc/bitstream.hydro
	std/enc/huffman.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/enc/bitstream.hydro" as bs
import "std/enc/huffman.hydro" as huff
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
done
if grep -vE '^[[:space:]]*//' std/enc/bitstream.hydro | grep -qE '\bimport\b'; then
	echo "FAIL: std/enc/bitstream.hydro has unexpected imports"
	exit 1
fi
if grep -vE '^[[:space:]]*//' std/enc/huffman.hydro | grep -E '\bimport\b' | grep -qv 'std/enc/bitstream\.hydro'; then
	echo "FAIL: std/enc/huffman.hydro has non-bitstream import"
	exit 1
fi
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
echo "PASS: both modules passed direct --no-simd --contracts --lint --fmt --pin-safe with 0 findings on all 3 targets."

echo "=== 3. Combined Pin-Safe Contract Proofs Across Both Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/enc/bitstream.hydro" as bs
import "std/enc/huffman.hydro" as huff

org 0x400000

emit bs.text
emit huff.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: bitstream (15) + huffman (7) = 22
if [ "$(printf '%s\n' "$check_out" | grep -c '22 proven, 0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	echo "FAIL: expected '22 proven, 0 violated, 0 unproven, 0 findings' on all 3 targets"
	exit 1
fi
echo "PASS: 22/22 contracts PROVEN (66/66 across 3 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing Both Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/enc/bitstream.hydro" as bs
import "std/enc/huffman.hydro" as huff

region text
export function check_ffi(
	br: *bs.BitReader,
	bw: *bs.BitWriter,
	tbl: *huff.HuffTable,
	src: *const u8,
	dst: *u8
): isize
	bs.reader_init(br, src, 64)
	local rem: u64 = bs.bits_remaining(br)
	local pm_v: u32, pm_ok: bool = bs.peek_msb(br, 5)
	local rm_v: u32, rm_ok: bool = bs.read_msb(br, 5)
	local pl_v: u32, pl_ok: bool = bs.peek_lsb(br, 5)
	local rl_v: u32, rl_ok: bool = bs.read_lsb(br, 5)
	local sm_ok: bool = bs.skip_msb(br, 3)
	local sl_ok: bool = bs.skip_lsb(br, 3)
	bs.align_byte(br)

	bs.writer_init(bw, dst, 64)
	local wm_ok: bool = bs.write_msb(bw, 0x15, 5)
	local fm_n: usize = bs.flush_msb(bw)
	local wl_ok: bool = bs.write_lsb(bw, 0x15, 5)
	local fl_n: usize = bs.flush_lsb(bw)
	local wb_n: usize = bs.writer_bytes(bw)

	local ok_b: bool = huff.build_canonical(src, 8, tbl)
	local dm_s: u32, dm_ok: bool = huff.decode_symbol_msb(tbl, br)
	local dl_s: u32, dl_ok: bool = huff.decode_symbol_lsb(tbl, br)
	local em_ok: bool = huff.encode_symbol_msb(tbl, bw, 0)
	local el_ok: bool = huff.encode_symbol_lsb(tbl, bw, 0)
	local c_n: isize = huff.compress_bytes(tbl, src, 16, dst, 64)
	local d_n: isize = huff.decompress_bytes(tbl, src, 16, dst, 64, 16)
	return c_n + d_n
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing both std/enc/bitstream.hydro and std/enc/huffman.hydro returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Dual-Arch Runtime Verification (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/enc/bitstream.hydro" as bs
import "std/enc/huffman.hydro" as huff

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

// Helper: exit with status code in abi.arg0
_exit_code:
	do
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		// ====================================================================
		// Test 1: Unaligned 1..32-bit MSB write / peek / read / EOF round-trip
		// ====================================================================
		addr.near @a0, bw_mem
		addr.near @a1, io_buf
		a2 = 16
		invoke bs.writer_init

		// Write 1b(1), 3b(5), 7b(0x5A), 13b(0x1ABC), 32b(0xDEADBEEF), 5b(0x16) = 61 bits
		// Also pass noisy upper bits in val to verify masking!
		addr.near @t0, c_noisy1
		a1 = mem32[t0]
		addr.near @a0, bw_mem
		a2 = 1
		invoke bs.write_msb
		if r0 == 0 then
			a0 = 1
			invoke _exit_code
		end

		addr.near @t0, c_noisy5
		a1 = mem32[t0]
		addr.near @a0, bw_mem
		a2 = 3
		invoke bs.write_msb
		if r0 == 0 then
			a0 = 2
			invoke _exit_code
		end

		addr.near @a0, bw_mem
		a1 = 0x5A
		a2 = 7
		invoke bs.write_msb
		if r0 == 0 then
			a0 = 3
			invoke _exit_code
		end

		addr.near @a0, bw_mem
		a1 = 0x1ABC
		a2 = 13
		invoke bs.write_msb
		if r0 == 0 then
			a0 = 4
			invoke _exit_code
		end

		addr.near @t0, c_deadbeef
		a1 = mem32[t0]
		addr.near @a0, bw_mem
		a2 = 32
		invoke bs.write_msb
		if r0 == 0 then
			a0 = 5
			invoke _exit_code
		end

		addr.near @a0, bw_mem
		a1 = 0x16
		a2 = 5
		invoke bs.write_msb
		if r0 == 0 then
			a0 = 6
			invoke _exit_code
		end

		addr.near @a0, bw_mem
		invoke bs.flush_msb
		if r0 ~= 8 then
			a0 = 7
			invoke _exit_code
		end

		addr.near @a0, bw_mem
		invoke bs.writer_bytes
		if r0 ~= 8 then
			a0 = 8
			invoke _exit_code
		end

		// Read back MSB
		addr.near @a0, br_mem
		addr.near @a1, io_buf
		a2 = 8
		invoke bs.reader_init

		addr.near @a0, br_mem
		invoke bs.bits_remaining
		if r0 ~= 64 then
			a0 = 9
			invoke _exit_code
		end

		// Peek 1 bit -> (1, true), bits_remaining still 64
		addr.near @a0, br_mem
		a1 = 1
		invoke bs.peek_msb
		if r1 == 0 then
			a0 = 10
			invoke _exit_code
		end
		if r0 ~= 1 then
			a0 = 11
			invoke _exit_code
		end
		addr.near @a0, br_mem
		invoke bs.bits_remaining
		if r0 ~= 64 then
			a0 = 12
			invoke _exit_code
		end

		// Read 1, 3, 7, 13, 32, 5, 3 bits
		addr.near @a0, br_mem
		a1 = 1
		invoke bs.read_msb
		if r1 == 0 then
			a0 = 13
			invoke _exit_code
		end
		if r0 ~= 1 then
			a0 = 13
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 3
		invoke bs.read_msb
		if r1 == 0 then
			a0 = 14
			invoke _exit_code
		end
		if r0 ~= 5 then
			a0 = 14
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 7
		invoke bs.read_msb
		if r1 == 0 then
			a0 = 15
			invoke _exit_code
		end
		if r0 ~= 0x5A then
			a0 = 15
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 13
		invoke bs.read_msb
		if r1 == 0 then
			a0 = 16
			invoke _exit_code
		end
		t0 = 0x1ABC
		if r0 ~= t0 then
			a0 = 16
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 32
		invoke bs.read_msb
		if r1 == 0 then
			a0 = 17
			invoke _exit_code
		end
		addr.near @t1, c_deadbeef
		t0 = mem32[t1]
		if r0 ~= t0 then
			a0 = 17
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 5
		invoke bs.read_msb
		if r1 == 0 then
			a0 = 18
			invoke _exit_code
		end
		if r0 ~= 0x16 then
			a0 = 18
			invoke _exit_code
		end

		// Remaining 3 zero-pad bits
		addr.near @a0, br_mem
		a1 = 3
		invoke bs.read_msb
		if r1 == 0 then
			a0 = 19
			invoke _exit_code
		end
		if r0 ~= 0 then
			a0 = 19
			invoke _exit_code
		end

		// EOF check + invalid nbits (0, 33)
		addr.near @a0, br_mem
		a1 = 1
		invoke bs.read_msb
		if r1 ~= 0 then
			a0 = 20
			invoke _exit_code
		end
		addr.near @t0, br_mem
		t1 = mem32[t0 + bs.BitReader.eof]
		if t1 ~= 1 then
			a0 = 21
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 0
		invoke bs.peek_msb
		if r1 ~= 0 then
			a0 = 22
			invoke _exit_code
		end
		addr.near @a0, br_mem
		a1 = 33
		invoke bs.peek_msb
		if r1 ~= 0 then
			a0 = 22
			invoke _exit_code
		end

		// ====================================================================
		// Test 2: skip_msb + align_byte
		// ====================================================================
		addr.near @a0, br_mem
		addr.near @a1, align_vec
		a2 = 4
		invoke bs.reader_init

		// Read 3 bits from byte 0 (0xA5), skip 10 bits (into byte 1), align_byte -> byte 2 (0x3C)
		addr.near @a0, br_mem
		a1 = 3
		invoke bs.read_msb
		if r1 == 0 then
			a0 = 23
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 10
		invoke bs.skip_msb
		if r0 == 0 then
			a0 = 24
			invoke _exit_code
		end

		addr.near @a0, br_mem
		invoke bs.align_byte

		addr.near @a0, br_mem
		a1 = 8
		invoke bs.read_msb
		if r1 == 0 then
			a0 = 25
			invoke _exit_code
		end
		if r0 ~= 0x3C then
			a0 = 25
			invoke _exit_code
		end

		// skip_msb past EOF must fail
		addr.near @a0, br_mem
		a1 = 16
		invoke bs.skip_msb
		if r0 ~= 0 then
			a0 = 26
			invoke _exit_code
		end

		// ====================================================================
		// Test 3: MSB Writer overflow stickiness
		// ====================================================================
		addr.near @a0, bw_mem
		addr.near @a1, io_buf
		a2 = 2
		invoke bs.writer_init

		addr.near @a0, bw_mem
		a1 = 0x1234
		a2 = 16
		invoke bs.write_msb
		if r0 == 0 then
			a0 = 27
			invoke _exit_code
		end

		addr.near @a0, bw_mem
		a1 = 0xFF
		a2 = 8
		invoke bs.write_msb
		if r0 ~= 0 then
			a0 = 28
			invoke _exit_code
		end

		// Sticky: another write must also fail, flush_msb and writer_bytes must return 0
		addr.near @a0, bw_mem
		a1 = 1
		a2 = 1
		invoke bs.write_msb
		if r0 ~= 0 then
			a0 = 29
			invoke _exit_code
		end
		addr.near @a0, bw_mem
		invoke bs.flush_msb
		if r0 ~= 0 then
			a0 = 30
			invoke _exit_code
		end
		addr.near @a0, bw_mem
		invoke bs.writer_bytes
		if r0 ~= 0 then
			a0 = 31
			invoke _exit_code
		end

		// ====================================================================
		// Test 4: Unaligned 1..32-bit LSB write / peek / read / skip / align / overflow
		// ====================================================================
		addr.near @a0, bw_mem
		addr.near @a1, io_buf
		a2 = 16
		invoke bs.writer_init

		addr.near @a0, bw_mem
		a1 = 1
		a2 = 1
		invoke bs.write_lsb
		if r0 == 0 then
			a0 = 32
			invoke _exit_code
		end

		addr.near @a0, bw_mem
		a1 = 5
		a2 = 3
		invoke bs.write_lsb
		if r0 == 0 then
			a0 = 32
			invoke _exit_code
		end

		addr.near @a0, bw_mem
		a1 = 0x5A
		a2 = 7
		invoke bs.write_lsb
		if r0 == 0 then
			a0 = 32
			invoke _exit_code
		end

		addr.near @a0, bw_mem
		a1 = 0x1ABC
		a2 = 13
		invoke bs.write_lsb
		if r0 == 0 then
			a0 = 32
			invoke _exit_code
		end

		addr.near @t0, c_cafebabe
		a1 = mem32[t0]
		addr.near @a0, bw_mem
		a2 = 32
		invoke bs.write_lsb
		if r0 == 0 then
			a0 = 32
			invoke _exit_code
		end

		addr.near @a0, bw_mem
		a1 = 0x16
		a2 = 5
		invoke bs.write_lsb
		if r0 == 0 then
			a0 = 32
			invoke _exit_code
		end

		addr.near @a0, bw_mem
		invoke bs.flush_lsb
		if r0 ~= 8 then
			a0 = 33
			invoke _exit_code
		end

		addr.near @a0, br_mem
		addr.near @a1, io_buf
		a2 = 8
		invoke bs.reader_init

		// Peek then read LSB
		addr.near @a0, br_mem
		a1 = 4
		invoke bs.peek_lsb
		if r1 == 0 then
			a0 = 34
			invoke _exit_code
		end
		// Low 1 bit is 1, next 3 bits are 5 (0b101) -> 0b1011 = 11
		if r0 ~= 11 then
			a0 = 34
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 1
		invoke bs.read_lsb
		if r1 == 0 then
			a0 = 35
			invoke _exit_code
		end
		if r0 ~= 1 then
			a0 = 35
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 3
		invoke bs.read_lsb
		if r1 == 0 then
			a0 = 36
			invoke _exit_code
		end
		if r0 ~= 5 then
			a0 = 36
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 7
		invoke bs.read_lsb
		if r1 == 0 then
			a0 = 37
			invoke _exit_code
		end
		if r0 ~= 0x5A then
			a0 = 37
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 13
		invoke bs.read_lsb
		if r1 == 0 then
			a0 = 38
			invoke _exit_code
		end
		t0 = 0x1ABC
		if r0 ~= t0 then
			a0 = 38
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 32
		invoke bs.read_lsb
		if r1 == 0 then
			a0 = 39
			invoke _exit_code
		end
		addr.near @t1, c_cafebabe
		t0 = mem32[t1]
		if r0 ~= t0 then
			a0 = 39
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 5
		invoke bs.read_lsb
		if r1 == 0 then
			a0 = 40
			invoke _exit_code
		end
		if r0 ~= 0x16 then
			a0 = 40
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 3
		invoke bs.read_lsb
		if r1 == 0 then
			a0 = 41
			invoke _exit_code
		end
		if r0 ~= 0 then
			a0 = 41
			invoke _exit_code
		end

		addr.near @a0, br_mem
		a1 = 1
		invoke bs.read_lsb
		if r1 ~= 0 then
			a0 = 42
			invoke _exit_code
		end

		// LSB skip_lsb + align_byte
		addr.near @a0, br_mem
		addr.near @a1, align_vec
		a2 = 4
		invoke bs.reader_init

		addr.near @a0, br_mem
		a1 = 3
		invoke bs.read_lsb
		addr.near @a0, br_mem
		a1 = 10
		invoke bs.skip_lsb
		if r0 == 0 then
			a0 = 43
			invoke _exit_code
		end
		addr.near @a0, br_mem
		invoke bs.align_byte
		addr.near @a0, br_mem
		a1 = 8
		invoke bs.read_lsb
		if r1 == 0 then
			a0 = 44
			invoke _exit_code
		end
		if r0 ~= 0x3C then
			a0 = 44
			invoke _exit_code
		end

		// LSB writer overflow stickiness
		addr.near @a0, bw_mem
		addr.near @a1, io_buf
		a2 = 1
		invoke bs.writer_init
		addr.near @a0, bw_mem
		a1 = 0xAB
		a2 = 8
		invoke bs.write_lsb
		if r0 == 0 then
			a0 = 45
			invoke _exit_code
		end
		addr.near @a0, bw_mem
		a1 = 0xCD
		a2 = 8
		invoke bs.write_lsb
		if r0 ~= 0 then
			a0 = 46
			invoke _exit_code
		end
		addr.near @a0, bw_mem
		invoke bs.flush_lsb
		if r0 ~= 0 then
			a0 = 47
			invoke _exit_code
		end

		// ====================================================================
		// Test 5: Huffman Kraft-inequality & validation rejection
		// ====================================================================
		// Oversubscribed {1, 1, 1}
		addr.near @a0, lens_oversub
		a1 = 3
		addr.near @a2, huff_tbl
		invoke huff.build_canonical
		if r0 ~= 0 then
			a0 = 50
			invoke _exit_code
		end

		// All-zero {0, 0, 0, 0}
		addr.near @a0, lens_zero
		a1 = 4
		addr.near @a2, huff_tbl
		invoke huff.build_canonical
		if r0 ~= 0 then
			a0 = 51
			invoke _exit_code
		end

		// Length 16 > MAX_BITS
		addr.near @a0, lens_toolong
		a1 = 2
		addr.near @a2, huff_tbl
		invoke huff.build_canonical
		if r0 ~= 0 then
			a0 = 52
			invoke _exit_code
		end

		// num_syms == 0 and num_syms == 289
		addr.near @a0, lens_single
		a1 = 0
		addr.near @a2, huff_tbl
		invoke huff.build_canonical
		if r0 ~= 0 then
			a0 = 53
			invoke _exit_code
		end
		addr.near @a0, lens_single
		a1 = 289
		addr.near @a2, huff_tbl
		invoke huff.build_canonical
		if r0 ~= 0 then
			a0 = 54
			invoke _exit_code
		end

		// ====================================================================
		// Test 6: Single-symbol Huffman tree {1}
		// ====================================================================
		addr.near @a0, lens_single
		a1 = 1
		addr.near @a2, huff_tbl
		invoke huff.build_canonical
		if r0 == 0 then
			a0 = 55
			invoke _exit_code
		end

		addr.near @a0, bw_mem
		addr.near @a1, io_buf
		a2 = 16
		invoke bs.writer_init
		addr.near @a0, huff_tbl
		addr.near @a1, bw_mem
		a2 = 0
		invoke huff.encode_symbol_msb
		if r0 == 0 then
			a0 = 56
			invoke _exit_code
		end
		// Out-of-range symbol rejected
		addr.near @a0, huff_tbl
		addr.near @a1, bw_mem
		a2 = 1
		invoke huff.encode_symbol_msb
		if r0 ~= 0 then
			a0 = 57
			invoke _exit_code
		end
		addr.near @a0, bw_mem
		invoke bs.flush_msb
		if r0 ~= 1 then
			a0 = 58
			invoke _exit_code
		end

		addr.near @a0, br_mem
		addr.near @a1, io_buf
		a2 = 1
		invoke bs.reader_init
		addr.near @a0, huff_tbl
		addr.near @a1, br_mem
		invoke huff.decode_symbol_msb
		if r1 == 0 then
			a0 = 59
			invoke _exit_code
		end
		if r0 ~= 0 then
			a0 = 59
			invoke _exit_code
		end

		// ====================================================================
		// Test 7: RFC 1951 canonical tree {3, 3, 3, 3, 3, 2, 4, 4} MSB & LSB
		// ====================================================================
		addr.near @a0, lens_rfc1951
		a1 = 8
		addr.near @a2, huff_tbl
		invoke huff.build_canonical
		if r0 == 0 then
			a0 = 60
			invoke _exit_code
		end

		// Verify canonical enc_code[5] == 0 (00), enc_code[0] == 2 (010), enc_code[7] == 15 (1111)
		addr.near @sv0, huff_tbl
		t0 = mem32[sv0 + huff.HuffTable.enc_code + 20]
		if t0 ~= 0 then
			a0 = 61
			invoke _exit_code
		end
		t0 = mem32[sv0 + huff.HuffTable.enc_code + 0]
		if t0 ~= 2 then
			a0 = 62
			invoke _exit_code
		end
		t0 = mem32[sv0 + huff.HuffTable.enc_code + 28]
		if t0 ~= 15 then
			a0 = 63
			invoke _exit_code
		end

		// Encode 0..7 MSB, decode 0..7 MSB
		addr.near @a0, bw_mem
		addr.near @a1, io_buf
		a2 = 16
		invoke bs.writer_init

		sv1 = 0
		while sv1 <u 8 do
			addr.near @a0, huff_tbl
			addr.near @a1, bw_mem
			a2 := sv1
			invoke huff.encode_symbol_msb
			if r0 == 0 then
				a0 = 64
				invoke _exit_code
			end
			sv1 += 1
		end
		addr.near @a0, bw_mem
		invoke bs.flush_msb
		sv2 := r0

		addr.near @a0, br_mem
		addr.near @a1, io_buf
		a2 := sv2
		invoke bs.reader_init

		sv1 = 0
		while sv1 <u 8 do
			addr.near @a0, huff_tbl
			addr.near @a1, br_mem
			invoke huff.decode_symbol_msb
			if r1 == 0 then
				a0 = 65
				invoke _exit_code
			end
			if r0 ~= sv1 then
				a0 = 66
				invoke _exit_code
			end
			sv1 += 1
		end

		// Encode 0..7 LSB (DEFLATE bit-reversed), decode 0..7 LSB
		addr.near @a0, bw_mem
		addr.near @a1, io_buf
		a2 = 16
		invoke bs.writer_init

		sv1 = 0
		while sv1 <u 8 do
			addr.near @a0, huff_tbl
			addr.near @a1, bw_mem
			a2 := sv1
			invoke huff.encode_symbol_lsb
			if r0 == 0 then
				a0 = 67
				invoke _exit_code
			end
			sv1 += 1
		end
		addr.near @a0, bw_mem
		invoke bs.flush_lsb
		sv2 := r0

		addr.near @a0, br_mem
		addr.near @a1, io_buf
		a2 := sv2
		invoke bs.reader_init

		sv1 = 0
		while sv1 <u 8 do
			addr.near @a0, huff_tbl
			addr.near @a1, br_mem
			invoke huff.decode_symbol_lsb
			if r1 == 0 then
				a0 = 68
				invoke _exit_code
			end
			if r0 ~= sv1 then
				a0 = 69
				invoke _exit_code
			end
			sv1 += 1
		end

		// ====================================================================
		// Test 8: Full 256-symbol byte alphabet tree (all length 8)
		// ====================================================================
		addr.near @sv0, lens_256
		sv1 = 0
		t0 = 8
		while sv1 <u 256 do
			mem8[sv0 + sv1] = t0
			sv1 += 1
		end

		addr.near @a0, lens_256
		a1 = 256
		addr.near @a2, huff_tbl
		invoke huff.build_canonical
		if r0 == 0 then
			a0 = 70
			invoke _exit_code
		end

		addr.near @sv0, plain_256
		sv1 = 0
		while sv1 <u 256 do
			mem8[sv0 + sv1] = sv1
			sv1 += 1
		end

		addr.near @a0, huff_tbl
		addr.near @a1, plain_256
		a2 = 256
		addr.near @a3, comp_buf
		a4 = 512
		invoke huff.compress_bytes
		if r0 ~= 256 then
			a0 = 71
			invoke _exit_code
		end

		addr.near @a0, huff_tbl
		addr.near @a1, comp_buf
		a2 = 256
		addr.near @a3, decomp_buf
		a4 = 512
		a5 = 256
		invoke huff.decompress_bytes
		if r0 ~= 256 then
			a0 = 72
			invoke _exit_code
		end

		addr.near @sv0, decomp_buf
		sv1 = 0
		while sv1 <u 256 do
			t0 = mem8[sv0 + sv1]
			if t0 ~= sv1 then
				a0 = 73
				invoke _exit_code
			end
			sv1 += 1
		end

		// ====================================================================
		// Test 9: Skewed byte compress_bytes / decompress_bytes + error cases
		// ====================================================================
		// Zero lens_256, then set 'a'=1, 'b'=2, 'c'=3, 'd'=3
		addr.near @sv0, lens_256
		sv1 = 0
		t0 = 0
		while sv1 <u 256 do
			mem8[sv0 + sv1] = t0
			sv1 += 1
		end
		t0 = 1
		mem8[sv0 + 97] = t0
		t0 = 2
		mem8[sv0 + 98] = t0
		t0 = 3
		mem8[sv0 + 99] = t0
		t0 = 3
		mem8[sv0 + 100] = t0

		addr.near @a0, lens_256
		a1 = 256
		addr.near @a2, huff_tbl
		invoke huff.build_canonical
		if r0 == 0 then
			a0 = 74
			invoke _exit_code
		end

		// "abacadaaabbbcccddd" (18 bytes: 7*'a'(7b) + 4*'b'(8b) + 4*'c'(12b) + 3*'d'(9b) = 36 bits -> 5 bytes)
		addr.near @a0, huff_tbl
		addr.near @a1, sample_msg
		a2 = 18
		addr.near @a3, comp_buf
		a4 = 64
		invoke huff.compress_bytes
		if r0 ~= 5 then
			a0 = 75
			invoke _exit_code
		end
		sv2 := r0

		// Decompress exact 18 symbols
		addr.near @a0, huff_tbl
		addr.near @a1, comp_buf
		a2 := sv2
		addr.near @a3, decomp_buf
		a4 = 64
		a5 = 18
		invoke huff.decompress_bytes
		if r0 ~= 18 then
			a0 = 76
			invoke _exit_code
		end

		// Verify byte-for-byte match
		addr.near @sv0, sample_msg
		addr.near @sv1, decomp_buf
		sv3 = 0
		while sv3 <u 18 do
			t0 = mem8[sv0 + sv3]
			t1 = mem8[sv1 + sv3]
			if t0 ~= t1 then
				a0 = 77
				invoke _exit_code
			end
			sv3 += 1
		end

		// Truncated stream (only 2 bytes for 18 symbols) must return -1
		addr.near @a0, huff_tbl
		addr.near @a1, comp_buf
		a2 = 2
		addr.near @a3, decomp_buf
		a4 = 64
		a5 = 18
		invoke huff.decompress_bytes
		t0 = -1
		if r0 ~= t0 then
			a0 = 78
			invoke _exit_code
		end

		// Destination capacity too small in decompress_bytes must return -1
		addr.near @a0, huff_tbl
		addr.near @a1, comp_buf
		a2 := sv2
		addr.near @a3, decomp_buf
		a4 = 10
		a5 = 18
		invoke huff.decompress_bytes
		t0 = -1
		if r0 ~= t0 then
			a0 = 79
			invoke _exit_code
		end

		// Destination capacity too small in compress_bytes must return -1
		addr.near @a0, huff_tbl
		addr.near @a1, sample_msg
		a2 = 18
		addr.near @a3, comp_buf
		a4 = 2
		invoke huff.compress_bytes
		t0 = -1
		if r0 ~= t0 then
			a0 = 80
			invoke _exit_code
		end

		// Unmapped symbol ('z') in compress_bytes must return -1
		addr.near @a0, huff_tbl
		addr.near @a1, bad_msg
		a2 = 3
		addr.near @a3, comp_buf
		a4 = 64
		invoke huff.compress_bytes
		t0 = -1
		if r0 ~= t0 then
			a0 = 81
			invoke _exit_code
		end

		// All tests passed!
		a0 = 0
		invoke _exit_code
	end

emit bs.text
emit huff.text

align 8
c_noisy1:
	dword 0xFFFFFFFD
c_noisy5:
	dword 0xFFFF0005
c_deadbeef:
	dword 0xDEADBEEF
c_cafebabe:
	dword 0xCAFEBABE
align_vec:
	byte 0xA5, 0x5A, 0x3C, 0xC3
lens_oversub:
	byte 1, 1, 1
lens_zero:
	byte 0, 0, 0, 0
lens_toolong:
	byte 1, 16
lens_single:
	byte 1
lens_rfc1951:
	byte 3, 3, 3, 3, 3, 2, 4, 4
sample_msg:
	byte "abacadaaabbbcccddd"
bad_msg:
	byte "abz"

align 0x1000
_text_end:

region bss_data, nobits, align=0x1000
br_mem:
	reserve u8[40]
bw_mem:
	reserve u8[40]
io_buf:
	reserve u8[64]
lens_256:
	reserve u8[256]
plain_256:
	reserve u8[256]
comp_buf:
	reserve u8[512]
decomp_buf:
	reserve u8[512]
huff_tbl:
	reserve u8[2160]
_mem_end:
end

emit bss_data
EOF

if [ "$X64_CAN_RUN" -eq 1 ]; then
	"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
	chmod +x "$TMP/test_x64"
	run_x64 "$TMP/test_x64"
	echo "PASS: sysv_x64 runtime suite passed (all 9 test groups)!"
else
	echo "SKIP: sysv_x64 runtime execution unavailable on this host"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
	chmod +x "$TMP/test_a64"
	run_a64 "$TMP/test_a64"
	echo "PASS: aapcs64 runtime suite passed (all 9 test groups)!"
else
	echo "SKIP: aapcs64 runtime execution unavailable on this host"
fi

echo "ALL TESTS PASSED: std/enc/bitstream.hydro & std/enc/huffman.hydro"
