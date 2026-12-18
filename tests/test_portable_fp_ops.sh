#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

KY="${SAPPHIRE:-./sapphire}"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_portable_fp_ops.XXXXXX")"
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

# Pure portable FP library (checked across sysv_x64, aapcs64, win64_x64, darwin_a64)
cat > "$TMP/fp_lib.asm" << 'EOF'
// Portable scalar FP intrinsics library (0 if_arch, 6-ABI clean)

contract check_unary
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 128
	stack_net 0
end

contract check_bin_arith
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 128
	stack_net 0
end

contract check_bin_cmp
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 128
	stack_net 0
end

contract check_non_reserved
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

contract check_edge_parity
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 128
	stack_net 0
end

region text, align=16

// out_buf (abi.arg0) receives u64 results for cross-arch bit-equality verification
check_unary:
	do
		let out @ abi.s0, a @ abi.s1, b @ abi.s2, exp @ abi.s3, r @ abi.ret0
		let a0 @ abi.arg0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			out = a0

			// 1. f32_sqrt(9.0f) == 3.0f (0x40400000), upper 32 bits zeroed
			movi @a, 0xdeadbeef41100000
			b = f32_sqrt(a)
			mem64[out + 0] = b
			movi @exp, 0x40400000
			if b ~= exp then
				r = 1
				goto .done
			end
			// dst == src aliasing
			movi @a, 0x40100000 // 2.25f -> 1.5f (0x3fc00000)
			a = f32_sqrt(a)
			mem64[out + 8] = a
			movi @exp, 0x3fc00000
			if a ~= exp then
				r = 2
				goto .done
			end

			// 2. f64_sqrt(2.25) == 1.5 (0x3ff8000000000000)
			movi @a, 0x4002000000000000
			b = f64_sqrt(a)
			mem64[out + 16] = b
			movi @exp, 0x3ff8000000000000
			if b ~= exp then
				r = 3
				goto .done
			end
			// dst == src aliasing: sqrt(16.0) == 4.0
			movi @a, 0x4030000000000000
			a = f64_sqrt(a)
			mem64[out + 24] = a
			movi @exp, 0x4010000000000000
			if a ~= exp then
				r = 4
				goto .done
			end

			// 3. f32_to_f64(-1.5f) == -1.5 (0xbff8000000000000)
			movi @a, 0xbfc00000
			b = f32_to_f64(a)
			mem64[out + 32] = b
			movi @exp, 0xbff8000000000000
			if b ~= exp then
				r = 5
				goto .done
			end
			// dst == src
			a = f32_to_f64(a)
			if a ~= exp then
				r = 6
				goto .done
			end

			// 4. f64_to_f32(-1.5) == -1.5f (0xbfc00000)
			movi @a, 0xbff8000000000000
			b = f64_to_f32(a)
			mem64[out + 40] = b
			movi @exp, 0xbfc00000
			if b ~= exp then
				r = 7
				goto .done
			end
			// dst == src
			a = f64_to_f32(a)
			if a ~= exp then
				r = 8
				goto .done
			end

			// 5. i64_to_f32(-42) == -42.0f (0xc2280000)
			movi @a, -42
			b = i64_to_f32(a)
			mem64[out + 48] = b
			movi @exp, 0xc2280000
			if b ~= exp then
				r = 9
				goto .done
			end
			// dst == src
			a = i64_to_f32(a)
			if a ~= exp then
				r = 10
				goto .done
			end

			// 6. i64_to_f64(-123456789) == -123456789.0 (0xc19d6f3454000000)
			movi @a, -123456789
			b = i64_to_f64(a)
			mem64[out + 56] = b
			movi @exp, 0xc19d6f3454000000
			if b ~= exp then
				r = 11
				goto .done
			end
			// dst == src
			a = i64_to_f64(a)
			if a ~= exp then
				r = 12
				goto .done
			end

			// 7. f32_to_i64(-3.75f) == -3 (truncation toward zero)
			movi @a, 0xc0700000
			b = f32_to_i64(a)
			mem64[out + 64] = b
			movi @exp, -3
			if b ~= exp then
				r = 13
				goto .done
			end
			// dst == src: +3.75f -> 3
			movi @a, 0x40700000
			a = f32_to_i64(a)
			mem64[out + 72] = a
			if a ~= 3 then
				r = 14
				goto .done
			end

			// 8. f64_to_i64(-987654321.75) == -987654321
			movi @a, 0xc1cd6f3458e00000
			b = f64_to_i64(a)
			mem64[out + 80] = b
			movi @exp, -987654321
			if b ~= exp then
				r = 15
				goto .done
			end
			// dst == src: +42.9 -> 42
			movi @a, 0x4045733333333333
			a = f64_to_i64(a)
			mem64[out + 88] = a
			if a ~= 42 then
				r = 16
				goto .done
			end

			r = 0
			.done:
		end
		ret
	end

check_bin_arith:
	do
		let out @ abi.s0, a @ abi.s1, b @ abi.s2, c @ abi.s3, exp @ abi.s4
		let a0 @ abi.arg0, r @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			out = a0

			// f32: a = 6.5f (0x40d00000), b = -2.0f (0xc0000000)
			movi @a, 0x40d00000
			movi @b, 0xc0000000

			// f32_add(6.5, -2.0) == 4.5f (0x40900000)
			c = f32_add(a, b)
			mem64[out + 0] = c
			movi @exp, 0x40900000
			if c ~= exp then
				r = 20
				goto .done
			end
			// f32_sub(6.5, -2.0) == 8.5f (0x41080000)
			c = f32_sub(a, b)
			mem64[out + 8] = c
			movi @exp, 0x41080000
			if c ~= exp then
				r = 21
				goto .done
			end
			// f32_mul(6.5, -2.0) == -13.0f (0xc1500000)
			c = f32_mul(a, b)
			mem64[out + 16] = c
			movi @exp, 0xc1500000
			if c ~= exp then
				r = 22
				goto .done
			end
			// f32_div(6.5, -2.0) == -3.25f (0xc0500000)
			c = f32_div(a, b)
			mem64[out + 24] = c
			movi @exp, 0xc0500000
			if c ~= exp then
				r = 23
				goto .done
			end
			// f32_min(6.5, -2.0) == -2.0f (0xc0000000)
			c = f32_min(a, b)
			mem64[out + 32] = c
			movi @exp, 0xc0000000
			if c ~= exp then
				r = 24
				goto .done
			end
			// f32_max(6.5, -2.0) == 6.5f (0x40d00000)
			c = f32_max(a, b)
			mem64[out + 40] = c
			movi @exp, 0x40d00000
			if c ~= exp then
				r = 25
				goto .done
			end

			// Aliasing checks on f32: dst == a, dst == b, a == b, dst == a == b
			c = a
			c = f32_add(c, b) // 4.5f
			movi @exp, 0x40900000
			if c ~= exp then
				r = 26
				goto .done
			end
			c = b
			c = f32_sub(a, c) // 8.5f
			movi @exp, 0x41080000
			if c ~= exp then
				r = 27
				goto .done
			end
			c = f32_add(b, b) // -4.0f (0xc0800000)
			movi @exp, 0xc0800000
			if c ~= exp then
				r = 28
				goto .done
			end
			c = f32_mul(c, c) // 16.0f (0x41800000)
			movi @exp, 0x41800000
			if c ~= exp then
				r = 29
				goto .done
			end

			// f64: a = 6.5 (0x401a000000000000), b = -2.0 (0xc000000000000000)
			movi @a, 0x401a000000000000
			movi @b, 0xc000000000000000

			// f64_add == 4.5 (0x4012000000000000)
			c = f64_add(a, b)
			mem64[out + 48] = c
			movi @exp, 0x4012000000000000
			if c ~= exp then
				r = 30
				goto .done
			end
			// f64_sub == 8.5 (0x4021000000000000)
			c = f64_sub(a, b)
			mem64[out + 56] = c
			movi @exp, 0x4021000000000000
			if c ~= exp then
				r = 31
				goto .done
			end
			// f64_mul == -13.0 (0xc02a000000000000)
			c = f64_mul(a, b)
			mem64[out + 64] = c
			movi @exp, 0xc02a000000000000
			if c ~= exp then
				r = 32
				goto .done
			end
			// f64_div == -3.25 (0xc00a000000000000)
			c = f64_div(a, b)
			mem64[out + 72] = c
			movi @exp, 0xc00a000000000000
			if c ~= exp then
				r = 33
				goto .done
			end
			// f64_min == -2.0
			c = f64_min(a, b)
			mem64[out + 80] = c
			if c ~= b then
				r = 34
				goto .done
			end
			// f64_max == 6.5
			c = f64_max(a, b)
			mem64[out + 88] = c
			if c ~= a then
				r = 35
				goto .done
			end

			// Aliasing checks on f64: dst == a, dst == b, dst == a == b
			c = a
			c = f64_div(c, b) // -3.25
			movi @exp, 0xc00a000000000000
			if c ~= exp then
				r = 36
				goto .done
			end
			c = b
			c = f64_sub(a, c) // 8.5
			movi @exp, 0x4021000000000000
			if c ~= exp then
				r = 37
				goto .done
			end
			c = b
			c = f64_mul(c, c) // 4.0 (0x4010000000000000)
			movi @exp, 0x4010000000000000
			if c ~= exp then
				r = 38
				goto .done
			end

			// Inf check: f64_max(-Inf, +Inf) == +Inf, f64_min(-Inf, +Inf) == -Inf
			movi @a, 0xfff0000000000000
			movi @b, 0x7ff0000000000000
			c = f64_max(a, b)
			mem64[out + 96] = c
			if c ~= b then
				r = 39
				goto .done
			end
			c = f64_min(a, b)
			mem64[out + 104] = c
			if c ~= a then
				r = 40
				goto .done
			end

			r = 0
			.done:
		end
		ret
	end

check_bin_cmp:
	do
		let out @ abi.s0, a @ abi.s1, b @ abi.s2, c @ abi.s3, nan @ abi.s4
		let a0 @ abi.arg0, r @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			out = a0

			// ---- f32 comparisons ----
			movi @a, 0xbf800000 // -1.0f
			movi @b, 0x3f800000 // +1.0f
			movi @nan, 0x7fc00000 // qNaN f32

			c = f32_cmp_eq(a, b)
			mem64[out + 0] = c
			if c ~= 0 then
				r = 50
				goto .done
			end
			c = f32_cmp_eq(a, a)
			mem64[out + 8] = c
			if c ~= 1 then
				r = 51
				goto .done
			end
			c = f32_cmp_lt(a, b)
			mem64[out + 16] = c
			if c ~= 1 then
				r = 52
				goto .done
			end
			c = f32_cmp_lt(b, a)
			if c ~= 0 then
				r = 53
				goto .done
			end
			c = f32_cmp_lt(a, a)
			if c ~= 0 then
				r = 54
				goto .done
			end
			c = f32_cmp_le(a, b)
			mem64[out + 24] = c
			if c ~= 1 then
				r = 55
				goto .done
			end
			c = f32_cmp_le(a, a)
			if c ~= 1 then
				r = 56
				goto .done
			end
			c = f32_cmp_le(b, a)
			if c ~= 0 then
				r = 57
				goto .done
			end

			// -0.0f == +0.0f
			movi @a, 0x80000000
			b = 0
			c = f32_cmp_eq(a, b)
			if c ~= 1 then
				r = 58
				goto .done
			end
			c = f32_cmp_lt(a, b)
			if c ~= 0 then
				r = 59
				goto .done
			end
			c = f32_cmp_le(a, b)
			if c ~= 1 then
				r = 60
				goto .done
			end

			// f32 NaN comparisons MUST all return 0
			movi @a, 0x3f800000
			c = f32_cmp_eq(nan, a)
			if c ~= 0 then
				r = 61
				goto .done
			end
			c = f32_cmp_eq(a, nan)
			if c ~= 0 then
				r = 62
				goto .done
			end
			c = f32_cmp_eq(nan, nan)
			if c ~= 0 then
				r = 63
				goto .done
			end
			c = f32_cmp_lt(nan, a)
			if c ~= 0 then
				r = 64
				goto .done
			end
			c = f32_cmp_lt(a, nan)
			if c ~= 0 then
				r = 65
				goto .done
			end
			c = f32_cmp_lt(nan, nan)
			if c ~= 0 then
				r = 66
				goto .done
			end
			c = f32_cmp_le(nan, a)
			if c ~= 0 then
				r = 67
				goto .done
			end
			c = f32_cmp_le(a, nan)
			if c ~= 0 then
				r = 68
				goto .done
			end
			c = f32_cmp_le(nan, nan)
			if c ~= 0 then
				r = 69
				goto .done
			end

			// ---- f64 comparisons ----
			movi @a, 0xbff0000000000000 // -1.0
			movi @b, 0x3ff0000000000000 // +1.0
			movi @nan, 0x7ff8000000000000 // qNaN f64

			c = f64_cmp_eq(a, b)
			mem64[out + 32] = c
			if c ~= 0 then
				r = 70
				goto .done
			end
			c = f64_cmp_eq(a, a)
			mem64[out + 40] = c
			if c ~= 1 then
				r = 71
				goto .done
			end
			c = f64_cmp_lt(a, b)
			mem64[out + 48] = c
			if c ~= 1 then
				r = 72
				goto .done
			end
			c = f64_cmp_lt(b, a)
			if c ~= 0 then
				r = 73
				goto .done
			end
			c = f64_cmp_lt(a, a)
			if c ~= 0 then
				r = 74
				goto .done
			end
			c = f64_cmp_le(a, b)
			mem64[out + 56] = c
			if c ~= 1 then
				r = 75
				goto .done
			end
			c = f64_cmp_le(a, a)
			if c ~= 1 then
				r = 76
				goto .done
			end
			c = f64_cmp_le(b, a)
			if c ~= 0 then
				r = 77
				goto .done
			end

			// -0.0 == +0.0
			movi @a, 0x8000000000000000
			b = 0
			c = f64_cmp_eq(a, b)
			if c ~= 1 then
				r = 78
				goto .done
			end
			c = f64_cmp_lt(a, b)
			if c ~= 0 then
				r = 79
				goto .done
			end
			c = f64_cmp_le(a, b)
			if c ~= 1 then
				r = 80
				goto .done
			end

			// f64 NaN comparisons MUST all return 0
			movi @a, 0x3ff0000000000000
			c = f64_cmp_eq(nan, a)
			if c ~= 0 then
				r = 81
				goto .done
			end
			c = f64_cmp_eq(a, nan)
			if c ~= 0 then
				r = 82
				goto .done
			end
			c = f64_cmp_eq(nan, nan)
			if c ~= 0 then
				r = 83
				goto .done
			end
			c = f64_cmp_lt(nan, a)
			if c ~= 0 then
				r = 84
				goto .done
			end
			c = f64_cmp_lt(a, nan)
			if c ~= 0 then
				r = 85
				goto .done
			end
			c = f64_cmp_lt(nan, nan)
			if c ~= 0 then
				r = 86
				goto .done
			end
			c = f64_cmp_le(nan, a)
			if c ~= 0 then
				r = 87
				goto .done
			end
			c = f64_cmp_le(a, nan)
			if c ~= 0 then
				r = 88
				goto .done
			end
			c = f64_cmp_le(nan, nan)
			if c ~= 0 then
				r = 89
				goto .done
			end

			// Aliasing on cmp: dst == a, dst == b
			movi @a, 0xbff0000000000000
			movi @b, 0x3ff0000000000000
			a = f64_cmp_lt(a, b)
			if a ~= 1 then
				r = 90
				goto .done
			end
			movi @a, 0xbff0000000000000
			b = f64_cmp_le(a, b)
			if b ~= 1 then
				r = 91
				goto .done
			end

			r = 0
			.done:
		end
		ret
	end

// Non-reserved check: f32_add and f64_sqrt remain valid `let` names when not followed by `(`
check_non_reserved:
	do
		let f32_add @ abi.s0, f64_sqrt @ abi.s1, r @ abi.ret0
		let a0 @ abi.arg0
		frame save abi.lr, abi.s0, abi.s1, align 16
			f32_add = a0
			f64_sqrt = f32_add
			r = f64_sqrt
		end
		ret
	end

// Issue #234: exact x86-64 <-> AArch64 bit parity on NaN, +-0.0, +-Inf, +-2^63
check_edge_parity:
	do
		let out @ abi.s0, a @ abi.s1, b @ abi.s2, c @ abi.s3, exp @ abi.s4
		let a0 @ abi.arg0, r @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			out = a0

			// f32 min/max signed zeros: min(-0,+0)==-0, min(+0,-0)==-0, max(-0,+0)==+0, max(+0,-0)==+0
			movi @a, 0x80000000
			b = 0
			c = f32_min(a, b)
			mem64[out + 0] = c
			if c ~= a then
				r = 101
				goto .done
			end
			c = f32_min(b, a)
			mem64[out + 8] = c
			if c ~= a then
				r = 102
				goto .done
			end
			c = f32_max(a, b)
			mem64[out + 16] = c
			if c ~= b then
				r = 103
				goto .done
			end
			c = f32_max(b, a)
			mem64[out + 24] = c
			if c ~= b then
				r = 104
				goto .done
			end

			// f32 min/max NaN (IEEE minNum/maxNum): returns non-NaN; both NaN -> first operand
			movi @a, 0x7fc00001
			movi @b, 0x3f800000
			c = f32_min(a, b)
			mem64[out + 32] = c
			if c ~= b then
				r = 105
				goto .done
			end
			c = f32_min(b, a)
			mem64[out + 40] = c
			if c ~= b then
				r = 106
				goto .done
			end
			c = f32_max(a, b)
			mem64[out + 48] = c
			if c ~= b then
				r = 107
				goto .done
			end
			c = f32_max(b, a)
			mem64[out + 56] = c
			if c ~= b then
				r = 108
				goto .done
			end
			movi @b, 0x7fc00002
			c = f32_min(a, b)
			mem64[out + 64] = c
			if c ~= a then
				r = 109
				goto .done
			end

			// f64 min/max signed zeros & NaN
			movi @a, 0x8000000000000000
			b = 0
			c = f64_min(a, b)
			mem64[out + 72] = c
			if c ~= a then
				r = 110
				goto .done
			end
			c = f64_min(b, a)
			mem64[out + 80] = c
			if c ~= a then
				r = 111
				goto .done
			end
			c = f64_max(a, b)
			mem64[out + 88] = c
			if c ~= b then
				r = 112
				goto .done
			end
			c = f64_max(b, a)
			mem64[out + 96] = c
			if c ~= b then
				r = 113
				goto .done
			end
			movi @a, 0x7ff8000000000001
			movi @b, 0x3ff0000000000000
			c = f64_min(a, b)
			mem64[out + 104] = c
			if c ~= b then
				r = 114
				goto .done
			end
			c = f64_min(b, a)
			mem64[out + 112] = c
			if c ~= b then
				r = 115
				goto .done
			end
			c = f64_max(a, b)
			mem64[out + 120] = c
			if c ~= b then
				r = 116
				goto .done
			end
			c = f64_max(b, a)
			mem64[out + 128] = c
			if c ~= b then
				r = 117
				goto .done
			end
			movi @b, 0x7ff8000000000002
			c = f64_max(a, b)
			mem64[out + 136] = c
			if c ~= a then
				r = 118
				goto .done
			end

			// f32_to_i64: NaN -> 0, -NaN -> 0, +Inf/+2^63 -> INT64_MAX, -Inf/-2^63 -> INT64_MIN
			movi @a, 0x7fc00000
			c = f32_to_i64(a)
			mem64[out + 144] = c
			if c ~= 0 then
				r = 119
				goto .done
			end
			movi @a, 0xffc00000
			a = f32_to_i64(a)
			if a ~= 0 then
				r = 120
				goto .done
			end
			movi @a, 0x7f800000 // +Inf
			c = f32_to_i64(a)
			mem64[out + 152] = c
			movi @exp, 0x7fffffffffffffff
			if c ~= exp then
				r = 121
				goto .done
			end
			movi @a, 0x5f000000 // +2^63 f32
			a = f32_to_i64(a)
			if a ~= exp then
				r = 122
				goto .done
			end
			movi @a, 0xff800000 // -Inf
			c = f32_to_i64(a)
			mem64[out + 160] = c
			movi @exp, 0x8000000000000000
			if c ~= exp then
				r = 123
				goto .done
			end
			movi @a, 0xdf000000 // -2^63 f32
			c = f32_to_i64(a)
			mem64[out + 168] = c
			if c ~= exp then
				r = 124
				goto .done
			end

			// f64_to_i64: NaN -> 0, -NaN -> 0, +Inf/+2^63 -> INT64_MAX, -Inf/-2^63 -> INT64_MIN
			movi @a, 0x7ff8000000000000
			c = f64_to_i64(a)
			mem64[out + 176] = c
			if c ~= 0 then
				r = 125
				goto .done
			end
			movi @a, 0xfff8000000000000
			a = f64_to_i64(a)
			if a ~= 0 then
				r = 126
				goto .done
			end
			movi @a, 0x7ff0000000000000 // +Inf
			c = f64_to_i64(a)
			mem64[out + 184] = c
			movi @exp, 0x7fffffffffffffff
			if c ~= exp then
				r = 127
				goto .done
			end
			movi @a, 0x43e0000000000000 // +2^63 f64
			a = f64_to_i64(a)
			if a ~= exp then
				r = 128
				goto .done
			end
			movi @a, 0xfff0000000000000 // -Inf
			c = f64_to_i64(a)
			mem64[out + 192] = c
			movi @exp, 0x8000000000000000
			if c ~= exp then
				r = 129
				goto .done
			end
			movi @a, 0xc3e0000000000000 // -2^63 f64
			c = f64_to_i64(a)
			mem64[out + 200] = c
			if c ~= exp then
				r = 130
				goto .done
			end

			r = 0
			.done:
		end
		ret
	end

end
EOF

# Linux dual-arch driver that imports fp_lib.asm and dumps all raw 64-bit results
cat > "$TMP/fp_exe.asm" << EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "$TMP/fp_lib.asm" as fplib

org 0x400000

emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

contract fail_exit
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

fail_exit:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let buf @ abi.s0
		addr.near @buf, out_buf

		a0 = buf
		invoke fplib.check_unary
		if r0 ~= 0 then
			a0 := r0
			invoke fail_exit
		end

		a0 = buf
		a0 += 96
		invoke fplib.check_bin_arith
		if r0 ~= 0 then
			a0 := r0
			invoke fail_exit
		end

		a0 = buf
		a0 += 208
		invoke fplib.check_bin_cmp
		if r0 ~= 0 then
			a0 := r0
			invoke fail_exit
		end

		a0 = 77
		invoke fplib.check_non_reserved
		if r0 ~= 77 then
			a0 = 99
			invoke fail_exit
		end

		a0 = buf
		a0 += 272
		invoke fplib.check_edge_parity
		if r0 ~= 0 then
			a0 := r0
			invoke fail_exit
		end

		// Write raw 480-byte result buffer to stdout for exact cross-arch bit comparison
		a0 = 1
		a1 = buf
		a2 = 480
		sys_trap sys.SYS_WRITE

		a0 = 0
		sys_trap sys.SYS_EXIT
	end

end

region data, align=16
out_buf:
	fill 480, 0
end

emit fplib.text
emit text
_text_end:
align 4096
emit data
align 4096
_mem_end:
EOF

echo "=== 1. Contract checks across 4 ABIs (sysv_x64, aapcs64, win64_x64, darwin_a64) ==="
for abi in sysv_x64 aapcs64 win64_x64 darwin_a64; do
	out=$("$KY" check --target "$abi" --contracts --check-unemitted --lint --fmt "$TMP/fp_lib.asm")
	echo "$out"
	echo "$out" | grep -q "5 proven, 0 violated, 0 unproven, 0 findings" || { echo "FAIL: expected 5 proven on $abi" >&2; exit 1; }
done
echo "  PASS: contracts + lint + fmt proven on sysv_x64, aapcs64, win64_x64, darwin_a64"

echo "=== 2. Build & run on sysv_x64 (default & --opt max) ==="
"$KY" build --target sysv_x64 "$TMP/fp_exe.asm" -o "$TMP/fp_x64"
chmod +x "$TMP/fp_x64"
"$TMP/fp_x64" > "$TMP/out_x64.bin"

"$KY" build --target sysv_x64 --opt max "$TMP/fp_exe.asm" -o "$TMP/fp_x64_opt"
chmod +x "$TMP/fp_x64_opt"
"$TMP/fp_x64_opt" > "$TMP/out_x64_opt.bin"
cmp "$TMP/out_x64.bin" "$TMP/out_x64_opt.bin"
echo "  PASS: sysv_x64 runtime & --opt max bit-exact"

echo "=== 3. Build & run on aapcs64 (default & --opt max) + cross-arch bit parity ==="
"$KY" build --target aapcs64 "$TMP/fp_exe.asm" -o "$TMP/fp_a64"
chmod +x "$TMP/fp_a64"
"$KY" build --target aapcs64 --opt max "$TMP/fp_exe.asm" -o "$TMP/fp_a64_opt"
chmod +x "$TMP/fp_a64_opt"

if command -v qemu-aarch64 >/dev/null 2>&1; then
	qemu-aarch64 "$TMP/fp_a64" > "$TMP/out_a64.bin"
	qemu-aarch64 "$TMP/fp_a64_opt" > "$TMP/out_a64_opt.bin"
	cmp "$TMP/out_a64.bin" "$TMP/out_a64_opt.bin"
	cmp "$TMP/out_x64.bin" "$TMP/out_a64.bin"
	echo "  PASS: aapcs64 runtime, --opt max & exact bit-parity with sysv_x64"
else
	echo "  SKIP: qemu-aarch64 not installed"
fi

echo "=== 4. Expand verification (expected native instructions, 0 calls) ==="
"$KY" expand --target sysv_x64 "$TMP/fp_exe.asm" > "$TMP/fp_x64.exp"
"$KY" expand --target aapcs64 "$TMP/fp_exe.asm" > "$TMP/fp_a64.exp"
for insn in sqrtss sqrtsd cvtss2sd cvtsd2ss cvtsi2ss cvtsi2sd cvttss2si cvttsd2si addss subss mulss divss addsd subsd mulsd divsd ucomiss ucomisd orps orpd andps andpd cmpss cmpsd; do
	grep -qE "\b${insn}\b" "$TMP/fp_x64.exp" || { echo "FAIL: missing $insn in sysv_x64 expand" >&2; exit 1; }
done
for insn in fsqrt fcvt scvtf fcvtzs fadd fsub fmul fdiv fminnm fmaxnm fcmp cset; do
	grep -qE "\b${insn}\b" "$TMP/fp_a64.exp" || { echo "FAIL: missing $insn in aapcs64 expand" >&2; exit 1; }
done
echo "  PASS: expand verified for all 26 intrinsics on both x86-64 and AArch64"

echo "=== 5. Negative tests ==="
cat > "$TMP/neg_w32.asm" << 'EOF'
f:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		r:32 = f64_add(a, b)
		ret
	end
EOF
expect_fail "f64_add with :32 dst" sysv_x64 "malformed" "$TMP/neg_w32.asm"
expect_fail "f64_add with :32 dst" aapcs64 "malformed" "$TMP/neg_w32.asm"

cat > "$TMP/neg_arity1.asm" << 'EOF'
f:
	do
		let a @ abi.arg0, r @ abi.ret0
		r = f64_add(a)
		ret
	end
EOF
expect_fail "f64_add missing 2nd arg" sysv_x64 "malformed" "$TMP/neg_arity1.asm"

cat > "$TMP/neg_arity2.asm" << 'EOF'
f:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		r = f64_sqrt(a, b)
		ret
	end
EOF
expect_fail "f64_sqrt with 2 args" aapcs64 "malformed" "$TMP/neg_arity2.asm"

cat > "$TMP/neg_imm.asm" << 'EOF'
f:
	do
		let a @ abi.arg0, r @ abi.ret0
		r = f32_add(a, 1)
		ret
	end
EOF
expect_fail "f32_add with imm arg" sysv_x64 "malformed" "$TMP/neg_imm.asm"

echo "ALL PORTABLE FP OPS TESTS PASSED!"
