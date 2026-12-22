#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

KY="${SAPPHIRE:-./sapphire}"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_portable_hw.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

expect_fail() {
	local desc="$1"
	local target="$2"
	local expect_pat="$3"
	local src="$4"
	local err_file="$TMP/err.txt"
	if "$KY" build --target "$target" "$src" -o "$TMP/neg_out.bin" >"$TMP/neg_out.txt" 2>"$err_file"; then
		echo "FAIL: expected failure for [$desc] ($target), but build succeeded" >&2
		exit 1
	fi
	if ! grep -qiE "$expect_pat" "$err_file"; then
		echo "FAIL: [$desc] ($target) diagnostic did not match /$expect_pat/:" >&2
		cat "$err_file" >&2
		exit 1
	fi
	echo "  PASS (neg $target): $desc"
}

cat > "$TMP/hw_test.asm" << 'EOF'
// Dual-arch runtime + contract test for portable hardware primitives (Issue #101)
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe

org 0x400000

emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

contract fail_exit
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract test_bswap
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract test_bitscan
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

contract test_rotate
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract test_mmio
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract test_barrier_cache
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

region text, align=16

fail_exit:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
		ret
	end

test_bswap:
	do
		let x @ abi.arg0, y @ abi.arg1, exp @ abi.arg2, r @ abi.ret0
		frame save abi.lr, align 16
			// bswap16(0) == 0
			x = 0
			y = bswap16(x)
			if y ~= 0 then
				r = 1
				goto .done
			end

			// bswap16(0x1234) == 0x3412 (dst != src)
			movi @x, 0x1234
			y = bswap16(x)
			movi @exp, 0x3412
			if y ~= exp then
				r = 2
				goto .done
			end

			// bswap16 zeroes upper 48 bits (dst == src)
			movi @x, 0xdeadbeef1234
			x = bswap16(x)
			if x ~= exp then
				r = 3
				goto .done
			end

			// bswap32(0x12345678) == 0x78563412 (dst != src)
			movi @x, 0x12345678
			y = bswap32(x)
			movi @exp, 0x78563412
			if y ~= exp then
				r = 4
				goto .done
			end

			// bswap32 zeroes upper 32 bits (dst == src)
			movi @x, 0xffffffff12345678
			x = bswap32(x)
			if x ~= exp then
				r = 5
				goto .done
			end

			// bswap64(0x0123456789abcdef) == 0xefcdab8967452301 (dst != src and dst == src)
			movi @x, 0x0123456789abcdef
			y = bswap64(x)
			movi @exp, 0xefcdab8967452301
			if y ~= exp then
				r = 6
				goto .done
			end
			y = bswap64(y)
			if y ~= x then
				r = 7
				goto .done
			end
			r = 0
			.done:
		end
		ret
	end

test_bitscan:
	do
		let x @ abi.arg0, y @ abi.arg1, r @ abi.ret0
		frame save abi.lr, align 16
			// clz32(0) == 32, clz64(0) == 64
			x = 0
			y = clz32(x)
			if y ~= 32 then
				r = 10
				goto .done
			end
			y = clz64(x)
			if y ~= 64 then
				r = 11
				goto .done
			end

			// ctz32(0) == 32, ctz64(0) == 64
			y = ctz32(x)
			if y ~= 32 then
				r = 12
				goto .done
			end
			y = ctz64(x)
			if y ~= 64 then
				r = 13
				goto .done
			end

			// popcnt32(0) == 0, popcnt64(0) == 0
			y = popcnt32(x)
			if y ~= 0 then
				r = 14
				goto .done
			end
			y = popcnt64(x)
			if y ~= 0 then
				r = 15
				goto .done
			end

			// x = 1
			x = 1
			y = clz32(x)
			if y ~= 31 then
				r = 16
				goto .done
			end
			y = clz64(x)
			if y ~= 63 then
				r = 17
				goto .done
			end
			y = ctz32(x)
			if y ~= 0 then
				r = 18
				goto .done
			end
			y = ctz64(x)
			if y ~= 0 then
				r = 19
				goto .done
			end
			y = popcnt32(x)
			if y ~= 1 then
				r = 20
				goto .done
			end
			y = popcnt64(x)
			if y ~= 1 then
				r = 21
				goto .done
			end

			// x = 0x80000000
			movi @x, 0x80000000
			y = clz32(x)
			if y ~= 0 then
				r = 22
				goto .done
			end
			y = ctz32(x)
			if y ~= 31 then
				r = 23
				goto .done
			end
			y = popcnt32(x)
			if y ~= 1 then
				r = 24
				goto .done
			end

			// x = 0xffffffff (and upper bits set for 32-bit isolation)
			movi @x, 0xffffffff00000010
			y = clz32(x)
			if y ~= 27 then
				r = 25
				goto .done
			end
			y = ctz32(x)
			if y ~= 4 then
				r = 26
				goto .done
			end
			y = popcnt32(x)
			if y ~= 1 then
				r = 27
				goto .done
			end
			y = popcnt64(x)
			if y ~= 33 then
				r = 28
				goto .done
			end

			// x = 1 << 63
			movi @x, 0x8000000000000000
			y = clz64(x)
			if y ~= 0 then
				r = 29
				goto .done
			end
			y = ctz64(x)
			if y ~= 63 then
				r = 30
				goto .done
			end
			y = popcnt64(x)
			if y ~= 1 then
				r = 31
				goto .done
			end

			// x = ~0
			x = -1
			y = clz64(x)
			if y ~= 0 then
				r = 32
				goto .done
			end
			y = ctz64(x)
			if y ~= 0 then
				r = 33
				goto .done
			end
			y = popcnt32(x)
			if y ~= 32 then
				r = 34
				goto .done
			end
			y = popcnt64(x)
			if y ~= 64 then
				r = 35
				goto .done
			end

			// Arbitrary pattern: 0x0123456789abcdef has 32 set bits
			movi @x, 0x0123456789abcdef
			y = popcnt64(x)
			if y ~= 32 then
				r = 36
				goto .done
			end
			r = 0
			.done:
		end
		ret
	end

test_rotate:
	do
		let x @ abi.arg0, y @ abi.arg1, exp @ abi.arg2, r @ abi.ret0
		frame save abi.lr, align 16
			// rol32/ror32 with k=0 (including upper-bit zeroing)
			movi @x, 0xdeadbeef12345678
			y = rol32(x, 0)
			movi @exp, 0x12345678
			if y ~= exp then
				r = 40
				goto .done
			end
			x = ror32(x, 0)
			if x ~= exp then
				r = 41
				goto .done
			end

			// rol32(0x12345678, 1) == 0x2468acf0
			movi @x, 0x12345678
			y = rol32(x, 1)
			movi @exp, 0x2468acf0
			if y ~= exp then
				r = 42
				goto .done
			end

			// rol32(0x12345678, ROT_K) with forward-referenced constant ROT_K = 7 -> 0x1a2b3c09
			y = rol32(x, ROT_K)
			movi @exp, 0x1a2b3c09
			if y ~= exp then
				r = 43
				goto .done
			end

			// ror32(y, ROT_K) round-trips back to 0x12345678
			y = ror32(y, ROT_K)
			movi @exp, 0x12345678
			if y ~= exp then
				r = 44
				goto .done
			end

			// rol32(x, 31) == ror32(x, 1) == 0x091a2b3c
			y = rol32(x, 31)
			movi @exp, 0x091a2b3c
			if y ~= exp then
				r = 45
				goto .done
			end
			y = ror32(x, 1)
			if y ~= exp then
				r = 46
				goto .done
			end

			// rol64/ror64: k=0, k=1, k=7, k=63
			movi @x, 0x0123456789abcdef
			y = rol64(x, 0)
			if y ~= x then
				r = 47
				goto .done
			end
			y = ror64(x, 0)
			if y ~= x then
				r = 48
				goto .done
			end
			y = rol64(x, 7)
			movi @exp, 0x91a2b3c4d5e6f780
			if y ~= exp then
				r = 49
				goto .done
			end
			y = ror64(y, 7)
			if y ~= x then
				r = 50
				goto .done
			end
			y = rol64(x, 63)
			exp = ror64(x, 1)
			if y ~= exp then
				r = 51
				goto .done
			end
			r = 0
			.done:
		end
		ret
	end

test_mmio:
	do
		let p @ abi.arg0, v @ abi.arg1, exp @ abi.arg2, r @ abi.ret0
		frame save abi.lr, locals(buf: u8[64]), align 16
			addr_stack @p, frame.buf
			p += 32

			// Zero offset: mmio64
			movi @v, 0x1122334455667788
			mmio64[p] = v
			exp = mmio64[p]
			if exp ~= v then
				r = 60
				goto .done
			end

			// Positive aligned offsets: mmio32, mmio16, mmio8
			movi @v, 0xaabbccdd
			mmio32[p + 8] = v
			exp = mmio32[p + 8]
			if exp ~= v then
				r = 61
				goto .done
			end

			movi @v, 0x55aa
			mmio16[p + 12] = v
			exp = mmio16[p + 12]
			if exp ~= v then
				r = 62
				goto .done
			end

			v = 0x7f
			mmio8[p + 14] = v
			exp = mmio8[p + 14]
			if exp ~= v then
				r = 63
				goto .done
			end

			// Negative unscaled offsets [-256, -1] (ldur/stur on AArch64, ISV=1)
			movi @v, 0xfedcba9876543210
			mmio64[p - 8] = v
			exp = mmio64[p - 8]
			if exp ~= v then
				r = 64
				goto .done
			end

			movi @v, 0x13579bdf
			mmio32[p - 12] = v
			exp = mmio32[p - 12]
			if exp ~= v then
				r = 65
				goto .done
			end

			movi @v, 0xbeef
			mmio16[p - 14] = v
			exp = mmio16[p - 14]
			if exp ~= v then
				r = 66
				goto .done
			end

			v = 0x5a
			mmio8[p - 15] = v
			exp = mmio8[p - 15]
			if exp ~= v then
				r = 67
				goto .done
			end

			r = 0
			.done:
		end
		ret
	end

test_barrier_cache:
	do
		let p @ abi.arg0, v @ abi.arg1, r @ abi.ret0
		frame save abi.lr, locals(line: u8[64]), align 16
			addr_stack @p, frame.line
			v = 42
			mem64[p] = v
			barrier.r
			barrier.w
			barrier.rw
			barrier.io
			cache.clean @p
			cache.clean p
			cache.clean_inval @p
			cache.clean_inval p
			v = mem64[p]
			if v ~= 42 then
				r = 70
				goto .done
			end
			r = 0
			.done:
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		a0 = 0
		invoke test_bswap
		if r0 ~= 0 then
			a0 := r0
			invoke fail_exit
		end
		a0 = 0
		invoke test_bitscan
		if r0 ~= 0 then
			a0 := r0
			invoke fail_exit
		end
		a0 = 0
		invoke test_rotate
		if r0 ~= 0 then
			a0 := r0
			invoke fail_exit
		end
		a0 = 0
		invoke test_mmio
		if r0 ~= 0 then
			a0 := r0
			invoke fail_exit
		end
		a0 = 0
		invoke test_barrier_cache
		if r0 ~= 0 then
			a0 := r0
			invoke fail_exit
		end
		a0 = 0
		sys_trap sys.SYS_EXIT
	end

ROT_K = 7

end

emit text
_text_end:
align 4096
_mem_end:
EOF

echo "=== 1. Contract checks (sysv_x64 & aapcs64) ==="
"$KY" check --target sysv_x64 --contracts "$TMP/hw_test.asm"
"$KY" check --target aapcs64 --contracts "$TMP/hw_test.asm"
echo "  PASS: contracts proven on sysv_x64 & aapcs64"

echo "=== 2. Build & run on sysv_x64 ==="
"$KY" build --target sysv_x64 "$TMP/hw_test.asm" -o "$TMP/hw_x64"
chmod +x "$TMP/hw_x64"
"$TMP/hw_x64"
echo "  PASS: sysv_x64 runtime"

echo "=== 3. Build & run on aapcs64 (qemu-aarch64) ==="
"$KY" build --target aapcs64 "$TMP/hw_test.asm" -o "$TMP/hw_a64"
chmod +x "$TMP/hw_a64"
if command -v qemu-aarch64 >/dev/null 2>&1; then
	qemu-aarch64 "$TMP/hw_a64"
	echo "  PASS: aapcs64 runtime (qemu-aarch64)"
else
	echo "  SKIP: qemu-aarch64 not installed"
fi

echo "=== 4. Disassembly / expand verification (ISV=1 MMIO, barriers, cache) ==="
"$KY" expand --target sysv_x64 "$TMP/hw_test.asm" > "$TMP/hw_x64.exp"
"$KY" expand --target aapcs64 "$TMP/hw_test.asm" > "$TMP/hw_a64.exp"

# x86-64 barriers & cache
grep -qE '\blfence\b' "$TMP/hw_x64.exp" || { echo "FAIL: missing lfence in x64 expand" >&2; exit 1; }
grep -qE '\bsfence\b' "$TMP/hw_x64.exp" || { echo "FAIL: missing sfence in x64 expand" >&2; exit 1; }
grep -qE '\bmfence\b' "$TMP/hw_x64.exp" || { echo "FAIL: missing mfence in x64 expand" >&2; exit 1; }
grep -qE '\bclflush\b' "$TMP/hw_x64.exp" || { echo "FAIL: missing clflush in x64 expand" >&2; exit 1; }

# AArch64 barriers & cache
grep -qE '\bdmb ishld\b' "$TMP/hw_a64.exp" || { echo "FAIL: missing dmb ishld in a64 expand" >&2; exit 1; }
grep -qE '\bdmb ishst\b' "$TMP/hw_a64.exp" || { echo "FAIL: missing dmb ishst in a64 expand" >&2; exit 1; }
grep -qE '\bdmb ish\b' "$TMP/hw_a64.exp" || { echo "FAIL: missing dmb ish in a64 expand" >&2; exit 1; }
grep -qE '\bdsb sy\b' "$TMP/hw_a64.exp" || { echo "FAIL: missing dsb sy in a64 expand" >&2; exit 1; }
grep -qE '\bdc cvac\b' "$TMP/hw_a64.exp" || { echo "FAIL: missing dc cvac in a64 expand" >&2; exit 1; }
grep -qE '\bdc civac\b' "$TMP/hw_a64.exp" || { echo "FAIL: missing dc civac in a64 expand" >&2; exit 1; }

# AArch64 MMIO ISV=1 check: build a standalone MMIO routine and verify single immediate-offset ldr/str/ldur/stur and NO register-indexed [xN, xM]
cat > "$TMP/mmio_only.asm" << 'EOF'
mmio_only:
	do
		let p @ abi.arg0, v @ abi.arg1, r @ abi.ret0
		mmio64[p] = v
		r = mmio64[p]
		mmio32[p + 8] = v
		r = mmio32[p + 8]
		mmio16[p + 12] = v
		r = mmio16[p + 12]
		mmio8[p + 14] = v
		r = mmio8[p + 14]
		mmio64[p - 8] = v
		r = mmio64[p - 8]
		mmio32[p - 12] = v
		r = mmio32[p - 12]
		mmio16[p - 14] = v
		r = mmio16[p - 14]
		mmio8[p - 15] = v
		r = mmio8[p - 15]
		ret
	end
EOF
"$KY" expand --target aapcs64 "$TMP/mmio_only.asm" > "$TMP/mmio_a64.exp"
grep -qE '\b(str|ldr)[bh]?\b.*\[x[0-9]+(, #?(0x)?[0-9a-f]+)?\]' "$TMP/mmio_a64.exp" || { echo "FAIL: missing immediate-offset ldr/str in a64 mmio_only" >&2; cat "$TMP/mmio_a64.exp" >&2; exit 1; }
grep -qE '\b(stur|ldur)[bh]?\b.*\[x[0-9]+, #?-?(0x)?[0-9a-f]+\]' "$TMP/mmio_a64.exp" || { echo "FAIL: missing unscaled ldur/stur in a64 mmio_only" >&2; cat "$TMP/mmio_a64.exp" >&2; exit 1; }
if grep -qE '\[x[0-9]+, *x[0-9]+' "$TMP/mmio_a64.exp"; then
	echo "FAIL: register-indexed addressing found in a64 mmio_only (violates ISV=1)!" >&2
	cat "$TMP/mmio_a64.exp" >&2
	exit 1
fi
echo "  PASS: x86-64 & AArch64 expand/ISV=1 verification"

echo "=== 5. Negative compile-time tests (both sysv_x64 & aapcs64) ==="
cat > "$TMP/neg_mmio_idx.asm" << 'EOF'
f:
	do
		let p @ abi.arg0, i @ abi.arg1, r @ abi.ret0
		r = mmio32[p + i]
		ret
	end
EOF

cat > "$TMP/neg_mmio_idx_scale.asm" << 'EOF'
f:
	do
		let p @ abi.arg0, i @ abi.arg1, r @ abi.ret0
		mmio32[p + i * 4] = r
		ret
	end
EOF

cat > "$TMP/neg_mmio_oob.asm" << 'EOF'
f:
	do
		let p @ abi.arg0, r @ abi.ret0
		r = mmio32[p + 100000]
		ret
	end
EOF

cat > "$TMP/neg_rol32_oob.asm" << 'EOF'
f:
	do
		let a @ abi.arg0, r @ abi.ret0
		r = rol32(a, 32)
		ret
	end
EOF

cat > "$TMP/neg_ror64_oob.asm" << 'EOF'
f:
	do
		let a @ abi.arg0, r @ abi.ret0
		r = ror64(a, 64)
		ret
	end
EOF

cat > "$TMP/neg_rol32_neg.asm" << 'EOF'
f:
	do
		let a @ abi.arg0, r @ abi.ret0
		r = rol32(a, -1)
		ret
	end
EOF

cat > "$TMP/neg_barrier_bad.asm" << 'EOF'
f:
	do
		barrier.bogus
		ret
	end
EOF

cat > "$TMP/neg_cache_bad.asm" << 'EOF'
f:
	do
		let p @ abi.arg0
		cache.bogus @p
		ret
	end
EOF

for tgt in sysv_x64 aapcs64; do
	expect_fail "mmio32[p + i]" "$tgt" "mmio|index" "$TMP/neg_mmio_idx.asm"
	expect_fail "mmio32[p + i * 4]" "$tgt" "mmio|index" "$TMP/neg_mmio_idx_scale.asm"
	expect_fail "mmio32[p + 100000]" "$tgt" "displacement|range" "$TMP/neg_mmio_oob.asm"
	expect_fail "rol32(a, 32)" "$tgt" "rotate|0\.\.width-1" "$TMP/neg_rol32_oob.asm"
	expect_fail "ror64(a, 64)" "$tgt" "rotate|0\.\.width-1" "$TMP/neg_ror64_oob.asm"
	expect_fail "rol32(a, -1)" "$tgt" "rotate|0\.\.width-1" "$TMP/neg_rol32_neg.asm"
	expect_fail "barrier.bogus" "$tgt" "barrier" "$TMP/neg_barrier_bad.asm"
	expect_fail "cache.bogus @p" "$tgt" "cache" "$TMP/neg_cache_bad.asm"
done

bash "$ROOT/tests/test_portable_var_umulh.sh"

echo "ALL PORTABLE HW TESTS PASSED"
