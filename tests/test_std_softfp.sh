#!/usr/bin/env bash
# tests/test_std_softfp.sh — Dual-Arch (aapcs64 + sysv_x64) Freestanding L1 Soft Float Test Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP=$(mktemp -d /tmp/opencode/test_std_softfp.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_softfp.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Layer 1 Freestanding & 0-Byte Import Check (aapcs64 + sysv_x64) ==="
for mod in std/math/softfp.hydro std/math/softfp.hydro; do
	if grep -qE 'std/os/' "$mod"; then
		echo "FAIL: $mod must not import std/os/* (Layer 1 freestanding)"
		exit 1
	fi
	if grep -qE 'unown/' "$mod"; then
		echo "FAIL: $mod must not depend on unown/*"
		exit 1
	fi
	if grep -qE 'sys_trap' "$mod"; then
		echo "FAIL: $mod must have zero syscalls (Layer 1 freestanding)"
		exit 1
	fi
	if grep -qE '^\s*region\s+(data|bss)\b' "$mod"; then
		echo "FAIL: $mod must have zero mutable globals"
		exit 1
	fi
	if ! grep -qE '^module_version 1, 0, 0$' "$mod"; then
		echo "FAIL: $mod must declare module_version 1, 0, 0"
		exit 1
	fi
done

cat > "$TMP/import_only.asm" <<'EOF'
import "std/math/softfp.hydro" as sfp
EOF

for tgt in aapcs64 sysv_x64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$SZ" -ne 0 ]; then
		echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import & Layer 1 freestanding checks passed on aapcs64 & sysv_x64"

echo "=== 2. 6-ABI Pin-Safe Contract, Lint & Format Verification ==="
CHECK_OUT=$("$SAPPHIRE" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/math/softfp.hydro)
for tgt in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	summary=$(printf '%s\n' "$CHECK_OUT" | awk -v t="# target: $tgt" '
		$0 == t { in_t = 1; next }
		/^# target: / { in_t = 0 }
		in_t && /^# check summary:/ { print }
	')
	if [ -z "$summary" ]; then
		echo "FAIL: missing check summary for $tgt"
		exit 1
	fi
	if ! printf '%s\n' "$summary" | grep -qE '0 violated, 0 unproven, 0 findings'; then
		echo "FAIL: unexpected check summary for $tgt: $summary"
		exit 1
	fi
	echo "PASS: $tgt: $summary"
done

echo "=== 3. Dual-Arch Runtime Verification (sysv_x64 + aapcs64) ==="
cat > "$TMP/driver.hydro" <<'EOF'
module_version 1, 0, 0

import "std/alloc/seg.hydro" as seg
import "std/math/softfp.hydro" as sfp

region text

function _add_is(al: *seg.SegAlloc, fmt: *const sfp.FpFormat, rm: u32, a: u64, b: u64, want: u64): bool
	local v, ok = sfp.fp_add(al, fmt, rm, a, b)
	if not ok then
		return false
	end
	return v == want
end

function _sub_is(al: *seg.SegAlloc, fmt: *const sfp.FpFormat, rm: u32, a: u64, b: u64, want: u64): bool
	local v, ok = sfp.fp_sub(al, fmt, rm, a, b)
	if not ok then
		return false
	end
	return v == want
end

function _mul_is(al: *seg.SegAlloc, fmt: *const sfp.FpFormat, rm: u32, a: u64, b: u64, want: u64): bool
	local v, ok = sfp.fp_mul(al, fmt, rm, a, b)
	if not ok then
		return false
	end
	return v == want
end

function _div_is(al: *seg.SegAlloc, fmt: *const sfp.FpFormat, rm: u32, a: u64, b: u64, want: u64): bool
	local v, ok = sfp.fp_div(al, fmt, rm, a, b)
	if not ok then
		return false
	end
	return v == want
end

function _sqrt_is(al: *seg.SegAlloc, fmt: *const sfp.FpFormat, rm: u32, a: u64, want: u64): bool
	local v, ok = sfp.fp_sqrt(al, fmt, rm, a)
	if not ok then
		return false
	end
	return v == want
end

function _rti_is(al: *seg.SegAlloc, fmt: *const sfp.FpFormat, rm: u32, a: u64, want: u64): bool
	local v, ok = sfp.fp_rti(al, fmt, rm, a)
	if not ok then
		return false
	end
	return v == want
end

function _conv_is(al: *seg.SegAlloc, src_fmt: *const sfp.FpFormat, dst_fmt: *const sfp.FpFormat, rm: u32, a: u64, want: u64): bool
	local v, ok = sfp.fp_convert(al, src_fmt, dst_fmt, rm, a)
	if not ok then
		return false
	end
	return v == want
end

function _from_i64_is(al: *seg.SegAlloc, fmt: *const sfp.FpFormat, rm: u32, v_in: i64, want: u64): bool
	local v, ok = sfp.fp_from_i64(al, fmt, rm, v_in)
	if not ok then
		return false
	end
	return v == want
end

function _from_u64_is(al: *seg.SegAlloc, fmt: *const sfp.FpFormat, rm: u32, v_in: u64, want: u64): bool
	local v, ok = sfp.fp_from_u64(al, fmt, rm, v_in)
	if not ok then
		return false
	end
	return v == want
end

function _to_u64_is(al: *seg.SegAlloc, fmt: *const sfp.FpFormat, rm: u32, a: u64, want: u64): bool
	local v, ok = sfp.fp_to_u64(al, fmt, rm, a)
	if not ok then
		return false
	end
	return v == want
end

function _to_u64_rejects(al: *seg.SegAlloc, fmt: *const sfp.FpFormat, rm: u32, a: u64): bool
	local _, ok = sfp.fp_to_u64(al, fmt, rm, a)
	return not ok
end

function _to_i64_is(al: *seg.SegAlloc, fmt: *const sfp.FpFormat, rm: u32, a: u64, want: i64): bool
	local v, ok = sfp.fp_to_i64(al, fmt, rm, a)
	if not ok then
		return false
	end
	return v == want
end

function _to_i64_rejects(al: *seg.SegAlloc, fmt: *const sfp.FpFormat, rm: u32, a: u64): bool
	local _, ok = sfp.fp_to_i64(al, fmt, rm, a)
	return not ok
end

function _fma_f16_modes(al: *seg.SegAlloc, fmt: *const sfp.FpFormat): bool
	local rm: u32 = 0
	while rm < 5 do
		local v, ok = sfp.fp_fma(al, fmt, rm, 0x3c01, 0x3bfe, 0xbc00)
		if (not ok) or (v ~= 0x8010) then
			return false
		end
		rm = rm + 1
	end
	return true
end

function _fma_f32_modes(al: *seg.SegAlloc, fmt: *const sfp.FpFormat): bool
	local rm: u32 = 0
	while rm < 5 do
		local v, ok = sfp.fp_fma(al, fmt, rm, 0x3f800001, 0x3f7ffffe, 0xbf800000)
		if (not ok) or (v ~= 0xa8800000) then
			return false
		end
		rm = rm + 1
	end
	return true
end

function _fma_f64_modes(al: *seg.SegAlloc, fmt: *const sfp.FpFormat): bool
	local rm: u32 = 0
	while rm < 5 do
		local v, ok = sfp.fp_fma(al, fmt, rm, 0x3ff0000000000001, 0x3feffffffffffffe, 0xbff0000000000000)
		if (not ok) or (v ~= 0xb970000000000000) then
			return false
		end
		rm = rm + 1
	end
	return true
end

function _fma_special(al: *seg.SegAlloc, fmt: *const sfp.FpFormat): bool
	if true then
		local v, ok = sfp.fp_fma(al, fmt, sfp.RM_RNE, 0x3e00, 0x4000, 0x0000)
		if (not ok) or (v ~= 0x4200) then
			return false
		end
	end
	if true then
		local v, ok = sfp.fp_fma(al, fmt, sfp.RM_RNE, 0x7c00, 0x0000, 0x3c00)
		if (not ok) or (v ~= 0x7e00) then
			return false
		end
	end
	if true then
		local v, ok = sfp.fp_fma(al, fmt, sfp.RM_RNE, 0x7c00, 0x4000, 0xfc00)
		if (not ok) or (v ~= 0x7e00) then
			return false
		end
	end
	if true then
		local v, ok = sfp.fp_fma(al, fmt, sfp.RM_RNE, 0x7c00, 0x4000, 0x3c00)
		if (not ok) or (v ~= 0x7c00) then
			return false
		end
	end
	if true then
		local v, ok = sfp.fp_fma(al, fmt, sfp.RM_RNE, 0x3c00, 0x4000, 0x7c00)
		if (not ok) or (v ~= 0x7c00) then
			return false
		end
	end
	return true
end

export function run_tests(): i64
	local pool: [65536]u8
	local al: seg.SegAlloc
	if not seg.seg_init(&al, &pool[0], 65536, 0 as *const seg.SegHooks) then
		return 1
	end

	local f16: sfp.FpFormat
	f16.eb = 5
	f16.sb = 11
	local f32: sfp.FpFormat
	f32.eb = 8
	f32.sb = 24
	local f64: sfp.FpFormat
	f64.eb = 11
	f64.sb = 53

	// ===== 1. Format validation, constants & classification =====
	if (sfp.RM_RNE ~= 0) or (sfp.RM_RNA ~= 1) or (sfp.RM_RTP ~= 2) or (sfp.RM_RTN ~= 3) or (sfp.RM_RTZ ~= 4) then
		return 10
	end
	if (not sfp.is_valid_format(5, 11)) or (not sfp.is_valid_format(8, 8)) or (not sfp.is_valid_format(8, 24)) or (not sfp.is_valid_format(11, 53)) or (not sfp.is_valid_format(60, 4)) then
		return 11
	end
	if sfp.is_valid_format(1, 11) or sfp.is_valid_format(5, 1) or sfp.is_valid_format(60, 5) or sfp.is_valid_format(61, 2) or sfp.is_valid_format(5, 63) then
		return 12
	end
	if (sfp.pos_zero(5, 11) ~= 0) or (sfp.neg_zero(5, 11) ~= 0x8000) or (sfp.pos_inf(5, 11) ~= 0x7c00) or (sfp.neg_inf(5, 11) ~= 0xfc00) or (sfp.canonical_nan(5, 11) ~= 0x7e00) then
		return 13
	end
	if (sfp.pos_inf(8, 24) ~= 0x7f800000) or (sfp.neg_inf(8, 24) ~= 0xff800000) or (sfp.canonical_nan(8, 24) ~= 0x7fc00000) or (sfp.neg_zero(8, 24) ~= 0x80000000) then
		return 14
	end
	if (sfp.pos_inf(11, 53) ~= 0x7ff0000000000000) or (sfp.neg_inf(11, 53) ~= 0xfff0000000000000) or (sfp.canonical_nan(11, 53) ~= 0x7ff8000000000000) or (sfp.neg_zero(11, 53) ~= 0x8000000000000000) then
		return 15
	end
	if (not sfp.is_nan(0x7e00, 5, 11)) or sfp.is_nan(0x3c00, 5, 11) then
		return 16
	end
	if (not sfp.is_inf(0x7c00, 5, 11)) or sfp.is_inf(0xfbff, 5, 11) then
		return 17
	end
	if (not sfp.is_zero(0x8000, 5, 11)) or sfp.is_zero(0x0001, 5, 11) then
		return 18
	end
	if (not sfp.is_normal(0x3c00, 5, 11)) or sfp.is_normal(0x0001, 5, 11) or sfp.is_normal(0x7c00, 5, 11) then
		return 19
	end
	if (not sfp.is_subnormal(0x0001, 5, 11)) or sfp.is_subnormal(0x0400, 5, 11) or sfp.is_subnormal(0x7e00, 5, 11) then
		return 20
	end
	if (not sfp.is_neg(0x8000, 5, 11)) or sfp.is_neg(0x0000, 5, 11) or sfp.is_neg(0x7e00, 5, 11) then
		return 21
	end
	if (not sfp.is_pos(0x0000, 5, 11)) or sfp.is_pos(0x8000, 5, 11) or sfp.is_pos(0x7e00, 5, 11) then
		return 22
	end
	if (sfp.abs_bits(0xbc00, 5, 11) ~= 0x3c00) or (sfp.abs_bits(0x8000, 5, 11) ~= 0) or (sfp.neg_bits(0x0000, 5, 11) ~= 0x8000) or (sfp.neg_bits(0x3c00, 5, 11) ~= 0xbc00) then
		return 23
	end
	if (sfp.abs_bits(0x7e00, 5, 11) ~= 0x7e00) or (sfp.neg_bits(0x7e00, 5, 11) ~= 0x7e00) or (sfp.canonical_nan(1, 11) ~= 0) then
		return 24
	end
	if (not sfp.fp_eq(0x0000, 0x8000, 5, 11)) or sfp.fp_lt(0x0000, 0x8000, 5, 11) or (not sfp.fp_le(0x0000, 0x8000, 5, 11)) or (not sfp.fp_ge(0x8000, 0x0000, 5, 11)) or sfp.fp_gt(0x8000, 0x0000, 5, 11) then
		return 25
	end
	if (not sfp.fp_lt(0xbc00, 0x3c00, 5, 11)) or (not sfp.fp_lt(0x7bff, 0x7c00, 5, 11)) or (not sfp.fp_lt(0xfc00, 0xfbff, 5, 11)) or (not sfp.fp_lt(0x3c00, 0x4000, 5, 11)) or sfp.fp_lt(0x4000, 0x3c00, 5, 11) then
		return 26
	end
	if sfp.fp_eq(0x7e00, 0x7e00, 5, 11) or sfp.fp_lt(0x7e00, 0x3c00, 5, 11) or sfp.fp_le(0x7e00, 0x3c00, 5, 11) or sfp.fp_gt(0x7e00, 0x3c00, 5, 11) or sfp.fp_ge(0x7e00, 0x3c00, 5, 11) then
		return 27
	end
	if (sfp.fp_min(0x3c00, 0x4000, 5, 11) ~= 0x3c00) or (sfp.fp_max(0x3c00, 0x4000, 5, 11) ~= 0x4000) or (sfp.fp_min(0x7e00, 0x3c00, 5, 11) ~= 0x3c00) or (sfp.fp_max(0x7e00, 0x3c00, 5, 11) ~= 0x3c00) then
		return 28
	end
	if (sfp.fp_min(0x7e00, 0x7e00, 5, 11) ~= 0x7e00) or (sfp.fp_min(0x8000, 0x0000, 5, 11) ~= 0x8000) or (sfp.fp_max(0x8000, 0x0000, 5, 11) ~= 0x0000) or (sfp.fp_max(0x8000, 0x8000, 5, 11) ~= 0x8000) then
		return 29
	end

	// ===== 2. All 5 rounding modes: binary16, binary32, binary64 halfway ties =====
	if not _add_is(&al, &f16, sfp.RM_RNE, 0x3c00, 0x1000, 0x3c00) then
		return 30
	end
	if not _add_is(&al, &f16, sfp.RM_RNA, 0x3c00, 0x1000, 0x3c01) then
		return 31
	end
	if not _add_is(&al, &f16, sfp.RM_RTP, 0x3c00, 0x1000, 0x3c01) then
		return 32
	end
	if not _add_is(&al, &f16, sfp.RM_RTN, 0x3c00, 0x1000, 0x3c00) then
		return 33
	end
	if not _add_is(&al, &f16, sfp.RM_RTZ, 0x3c00, 0x1000, 0x3c00) then
		return 34
	end
	if not _add_is(&al, &f16, sfp.RM_RNE, 0xbc00, 0x9000, 0xbc00) then
		return 35
	end
	if not _add_is(&al, &f16, sfp.RM_RNA, 0xbc00, 0x9000, 0xbc01) then
		return 36
	end
	if not _add_is(&al, &f16, sfp.RM_RTP, 0xbc00, 0x9000, 0xbc00) then
		return 37
	end
	if not _add_is(&al, &f16, sfp.RM_RTN, 0xbc00, 0x9000, 0xbc01) then
		return 38
	end
	if not _add_is(&al, &f16, sfp.RM_RTZ, 0xbc00, 0x9000, 0xbc00) then
		return 39
	end
	if not _add_is(&al, &f32, sfp.RM_RNE, 0x3f800000, 0x33800000, 0x3f800000) then
		return 40
	end
	if not _add_is(&al, &f32, sfp.RM_RNA, 0x3f800000, 0x33800000, 0x3f800001) then
		return 41
	end
	if not _add_is(&al, &f32, sfp.RM_RTP, 0x3f800000, 0x33800000, 0x3f800001) then
		return 42
	end
	if not _add_is(&al, &f32, sfp.RM_RTN, 0x3f800000, 0x33800000, 0x3f800000) then
		return 43
	end
	if not _add_is(&al, &f32, sfp.RM_RTZ, 0x3f800000, 0x33800000, 0x3f800000) then
		return 44
	end
	if not _add_is(&al, &f32, sfp.RM_RNE, 0xbf800000, 0xb3800000, 0xbf800000) then
		return 45
	end
	if not _add_is(&al, &f32, sfp.RM_RNA, 0xbf800000, 0xb3800000, 0xbf800001) then
		return 46
	end
	if not _add_is(&al, &f32, sfp.RM_RTP, 0xbf800000, 0xb3800000, 0xbf800000) then
		return 47
	end
	if not _add_is(&al, &f32, sfp.RM_RTN, 0xbf800000, 0xb3800000, 0xbf800001) then
		return 48
	end
	if not _add_is(&al, &f32, sfp.RM_RTZ, 0xbf800000, 0xb3800000, 0xbf800000) then
		return 49
	end
	if not _add_is(&al, &f64, sfp.RM_RNE, 0x3ff0000000000000, 0x3ca0000000000000, 0x3ff0000000000000) then
		return 50
	end
	if not _add_is(&al, &f64, sfp.RM_RNA, 0x3ff0000000000000, 0x3ca0000000000000, 0x3ff0000000000001) then
		return 51
	end
	if not _add_is(&al, &f64, sfp.RM_RTP, 0x3ff0000000000000, 0x3ca0000000000000, 0x3ff0000000000001) then
		return 52
	end
	if not _add_is(&al, &f64, sfp.RM_RTN, 0x3ff0000000000000, 0x3ca0000000000000, 0x3ff0000000000000) then
		return 53
	end
	if not _add_is(&al, &f64, sfp.RM_RTZ, 0x3ff0000000000000, 0x3ca0000000000000, 0x3ff0000000000000) then
		return 54
	end
	if not _add_is(&al, &f64, sfp.RM_RNE, 0xbff0000000000000, 0xbca0000000000000, 0xbff0000000000000) then
		return 55
	end
	if not _add_is(&al, &f64, sfp.RM_RNA, 0xbff0000000000000, 0xbca0000000000000, 0xbff0000000000001) then
		return 56
	end
	if not _add_is(&al, &f64, sfp.RM_RTP, 0xbff0000000000000, 0xbca0000000000000, 0xbff0000000000000) then
		return 57
	end
	if not _add_is(&al, &f64, sfp.RM_RTN, 0xbff0000000000000, 0xbca0000000000000, 0xbff0000000000001) then
		return 58
	end
	if not _add_is(&al, &f64, sfp.RM_RTZ, 0xbff0000000000000, 0xbca0000000000000, 0xbff0000000000000) then
		return 59
	end

	// ===== 3. Basic arithmetic across binary16, binary32, binary64 =====
	if not _add_is(&al, &f16, sfp.RM_RNE, 0x3c00, 0x3c00, 0x4000) then
		return 60
	end
	if not _sub_is(&al, &f16, sfp.RM_RNE, 0x3c00, 0x4000, 0xbc00) then
		return 61
	end
	if not _mul_is(&al, &f16, sfp.RM_RNE, 0x3e00, 0x4000, 0x4200) then
		return 62
	end
	if not _div_is(&al, &f16, sfp.RM_RNE, 0x4200, 0x4000, 0x3e00) then
		return 63
	end
	if (not _add_is(&al, &f32, sfp.RM_RNE, 0x3f800000, 0x40000000, 0x40400000)) or (not _sub_is(&al, &f32, sfp.RM_RNE, 0x3f800000, 0x40000000, 0xbf800000)) then
		return 64
	end
	if (not _mul_is(&al, &f32, sfp.RM_RNE, 0x3fc00000, 0x40000000, 0x40400000)) or (not _div_is(&al, &f32, sfp.RM_RNE, 0x40400000, 0x40000000, 0x3fc00000)) then
		return 65
	end
	if (not _add_is(&al, &f64, sfp.RM_RNE, 0x3ff0000000000000, 0x4000000000000000, 0x4008000000000000)) or (not _sub_is(&al, &f64, sfp.RM_RNE, 0x3ff0000000000000, 0x4000000000000000, 0xbff0000000000000)) then
		return 66
	end
	if (not _mul_is(&al, &f64, sfp.RM_RNE, 0x3ff8000000000000, 0x4000000000000000, 0x4008000000000000)) or (not _div_is(&al, &f64, sfp.RM_RNE, 0x4008000000000000, 0x4000000000000000, 0x3ff8000000000000)) then
		return 67
	end

	// ===== 4. Subnormals, tininess-after-rounding & overflow =====
	if (not _add_is(&al, &f16, sfp.RM_RNE, 0x0001, 0x0001, 0x0002)) or (not _add_is(&al, &f16, sfp.RM_RNE, 0x03ff, 0x0001, 0x0400)) then
		return 70
	end
	if (not _add_is(&al, &f32, sfp.RM_RNE, 0x00000001, 0x00000001, 0x00000002)) or (not _add_is(&al, &f32, sfp.RM_RNE, 0x007fffff, 0x00000001, 0x00800000)) then
		return 71
	end
	if (not _add_is(&al, &f64, sfp.RM_RNE, 0x0000000000000001, 0x0000000000000001, 0x0000000000000002)) or (not _add_is(&al, &f64, sfp.RM_RNE, 0x000fffffffffffff, 0x0000000000000001, 0x0010000000000000)) then
		return 72
	end
	if not _mul_is(&al, &f16, sfp.RM_RNE, 0x3bff, 0x0400, 0x0400) then
		return 73
	end
	if not _mul_is(&al, &f16, sfp.RM_RNA, 0x3bff, 0x0400, 0x0400) then
		return 74
	end
	if not _mul_is(&al, &f16, sfp.RM_RTP, 0x3bff, 0x0400, 0x0400) then
		return 75
	end
	if not _mul_is(&al, &f16, sfp.RM_RTN, 0x3bff, 0x0400, 0x03ff) then
		return 76
	end
	if not _mul_is(&al, &f16, sfp.RM_RTZ, 0x3bff, 0x0400, 0x03ff) then
		return 77
	end
	if (not _add_is(&al, &f16, sfp.RM_RNE, 0x7bff, 0x7bff, 0x7c00)) or (not _add_is(&al, &f16, sfp.RM_RTN, 0x7bff, 0x7bff, 0x7bff)) or (not _add_is(&al, &f16, sfp.RM_RTZ, 0x7bff, 0x7bff, 0x7bff)) then
		return 78
	end
	if (not _add_is(&al, &f16, sfp.RM_RNE, 0xfbff, 0xfbff, 0xfc00)) or (not _add_is(&al, &f16, sfp.RM_RTP, 0xfbff, 0xfbff, 0xfbff)) or (not _add_is(&al, &f16, sfp.RM_RTZ, 0xfbff, 0xfbff, 0xfbff)) then
		return 79
	end
	if (not _mul_is(&al, &f32, sfp.RM_RNE, 0x7f7fffff, 0x40000000, 0x7f800000)) or (not _mul_is(&al, &f32, sfp.RM_RTZ, 0x7f7fffff, 0x40000000, 0x7f7fffff)) then
		return 80
	end
	if (not _mul_is(&al, &f64, sfp.RM_RNE, 0x7fefffffffffffff, 0x4000000000000000, 0x7ff0000000000000)) or (not _mul_is(&al, &f64, sfp.RM_RTZ, 0x7fefffffffffffff, 0x4000000000000000, 0x7fefffffffffffff)) then
		return 81
	end

	// ===== 5. Exact division rounding 1/3 across all modes =====
	if (not _div_is(&al, &f16, sfp.RM_RNE, 0x3c00, 0x4200, 0x3555)) or (not _div_is(&al, &f16, sfp.RM_RNA, 0x3c00, 0x4200, 0x3555)) or (not _div_is(&al, &f16, sfp.RM_RTP, 0x3c00, 0x4200, 0x3556)) or (not _div_is(&al, &f16, sfp.RM_RTN, 0x3c00, 0x4200, 0x3555)) or (not _div_is(&al, &f16, sfp.RM_RTZ, 0x3c00, 0x4200, 0x3555)) then
		return 85
	end
	if (not _div_is(&al, &f32, sfp.RM_RNE, 0x3f800000, 0x40400000, 0x3eaaaaab)) or (not _div_is(&al, &f32, sfp.RM_RNA, 0x3f800000, 0x40400000, 0x3eaaaaab)) or (not _div_is(&al, &f32, sfp.RM_RTP, 0x3f800000, 0x40400000, 0x3eaaaaab)) or (not _div_is(&al, &f32, sfp.RM_RTN, 0x3f800000, 0x40400000, 0x3eaaaaaa)) or (not _div_is(&al, &f32, sfp.RM_RTZ, 0x3f800000, 0x40400000, 0x3eaaaaaa)) then
		return 86
	end
	if (not _div_is(&al, &f64, sfp.RM_RNE, 0x3ff0000000000000, 0x4008000000000000, 0x3fd5555555555555)) or (not _div_is(&al, &f64, sfp.RM_RNA, 0x3ff0000000000000, 0x4008000000000000, 0x3fd5555555555555)) or (not _div_is(&al, &f64, sfp.RM_RTP, 0x3ff0000000000000, 0x4008000000000000, 0x3fd5555555555556)) or (not _div_is(&al, &f64, sfp.RM_RTN, 0x3ff0000000000000, 0x4008000000000000, 0x3fd5555555555555)) or (not _div_is(&al, &f64, sfp.RM_RTZ, 0x3ff0000000000000, 0x4008000000000000, 0x3fd5555555555555)) then
		return 87
	end

	// ===== 6. Exact sqrt across all formats & rounding modes =====
	if (not _sqrt_is(&al, &f16, sfp.RM_RNE, 0x4400, 0x4000)) or (not _sqrt_is(&al, &f16, sfp.RM_RNE, 0x3c00, 0x3c00)) or (not _sqrt_is(&al, &f16, sfp.RM_RNE, 0x0001, 0x0c00)) then
		return 90
	end
	if (not _sqrt_is(&al, &f16, sfp.RM_RNE, 0x0000, 0x0000)) or (not _sqrt_is(&al, &f16, sfp.RM_RNE, 0x8000, 0x8000)) then
		return 91
	end
	if (not _sqrt_is(&al, &f16, sfp.RM_RNE, 0x4000, 0x3da8)) or (not _sqrt_is(&al, &f16, sfp.RM_RNA, 0x4000, 0x3da8)) or (not _sqrt_is(&al, &f16, sfp.RM_RTP, 0x4000, 0x3da9)) or (not _sqrt_is(&al, &f16, sfp.RM_RTN, 0x4000, 0x3da8)) or (not _sqrt_is(&al, &f16, sfp.RM_RTZ, 0x4000, 0x3da8)) then
		return 92
	end
	if (not _sqrt_is(&al, &f32, sfp.RM_RNE, 0x40800000, 0x40000000)) or (not _sqrt_is(&al, &f32, sfp.RM_RNE, 0x80000000, 0x80000000)) then
		return 93
	end
	if (not _sqrt_is(&al, &f32, sfp.RM_RNE, 0x40000000, 0x3fb504f3)) or (not _sqrt_is(&al, &f32, sfp.RM_RNA, 0x40000000, 0x3fb504f3)) or (not _sqrt_is(&al, &f32, sfp.RM_RTP, 0x40000000, 0x3fb504f4)) or (not _sqrt_is(&al, &f32, sfp.RM_RTN, 0x40000000, 0x3fb504f3)) or (not _sqrt_is(&al, &f32, sfp.RM_RTZ, 0x40000000, 0x3fb504f3)) then
		return 94
	end
	if (not _sqrt_is(&al, &f64, sfp.RM_RNE, 0x4010000000000000, 0x4000000000000000)) then
		return 95
	end
	if (not _sqrt_is(&al, &f64, sfp.RM_RNE, 0x4000000000000000, 0x3ff6a09e667f3bcd)) or (not _sqrt_is(&al, &f64, sfp.RM_RNA, 0x4000000000000000, 0x3ff6a09e667f3bcd)) or (not _sqrt_is(&al, &f64, sfp.RM_RTP, 0x4000000000000000, 0x3ff6a09e667f3bcd)) or (not _sqrt_is(&al, &f64, sfp.RM_RTN, 0x4000000000000000, 0x3ff6a09e667f3bcc)) or (not _sqrt_is(&al, &f64, sfp.RM_RTZ, 0x4000000000000000, 0x3ff6a09e667f3bcc)) then
		return 96
	end
	if (not _sqrt_is(&al, &f16, sfp.RM_RNE, 0xbc00, 0x7e00)) or (not _sqrt_is(&al, &f16, sfp.RM_RNE, 0xfc00, 0x7e00)) or (not _sqrt_is(&al, &f16, sfp.RM_RNE, 0x7c00, 0x7c00)) then
		return 97
	end

	// ===== 7. Double-rounding-free FMA =====
	if not _fma_f16_modes(&al, &f16) then
		return 100
	end
	if not _fma_f32_modes(&al, &f32) then
		return 101
	end
	if not _fma_f64_modes(&al, &f64) then
		return 102
	end
	if not _fma_special(&al, &f16) then
		return 103
	end
	// Prove the separate mul+add sequence double-rounds to 0 while FMA is exact.
	if (not _mul_is(&al, &f16, sfp.RM_RNE, 0x3c01, 0x3bfe, 0x3c00)) or (not _add_is(&al, &f16, sfp.RM_RNE, 0x3c00, 0xbc00, 0x0000)) then
		return 104
	end
	if (not _mul_is(&al, &f32, sfp.RM_RNE, 0x3f800001, 0x3f7ffffe, 0x3f800000)) or (not _add_is(&al, &f32, sfp.RM_RNE, 0x3f800000, 0xbf800000, 0x00000000)) then
		return 105
	end
	if (not _mul_is(&al, &f64, sfp.RM_RNE, 0x3ff0000000000001, 0x3feffffffffffffe, 0x3ff0000000000000)) or (not _add_is(&al, &f64, sfp.RM_RNE, 0x3ff0000000000000, 0xbff0000000000000, 0x0000000000000000)) then
		return 106
	end

	// ===== 8. Signed zeros, NaN/Inf propagation, round-to-integral =====
	if (not _add_is(&al, &f16, sfp.RM_RNE, 0x0000, 0x8000, 0x0000)) or (not _add_is(&al, &f16, sfp.RM_RTP, 0x0000, 0x8000, 0x0000)) or (not _add_is(&al, &f16, sfp.RM_RTN, 0x0000, 0x8000, 0x8000)) or (not _add_is(&al, &f16, sfp.RM_RTZ, 0x0000, 0x8000, 0x0000)) then
		return 110
	end
	if (not _add_is(&al, &f16, sfp.RM_RNE, 0x8000, 0x8000, 0x8000)) or (not _add_is(&al, &f16, sfp.RM_RNE, 0xbc00, 0xfc00, 0xfc00)) then
		return 111
	end
	if (not _mul_is(&al, &f16, sfp.RM_RNE, 0x8000, 0x3c00, 0x8000)) or (not _mul_is(&al, &f16, sfp.RM_RNE, 0x8000, 0xbc00, 0x0000)) then
		return 112
	end
	if (not _div_is(&al, &f16, sfp.RM_RNE, 0x3c00, 0x8000, 0xfc00)) or (not _div_is(&al, &f16, sfp.RM_RNE, 0xbc00, 0x8000, 0x7c00)) then
		return 113
	end
	if (not _div_is(&al, &f16, sfp.RM_RNE, 0x0000, 0x0000, 0x7e00)) or (not _div_is(&al, &f16, sfp.RM_RNE, 0x7c00, 0x7c00, 0x7e00)) then
		return 114
	end
	if (not _add_is(&al, &f16, sfp.RM_RNE, 0x7c00, 0xfc00, 0x7e00)) or (not _add_is(&al, &f16, sfp.RM_RNE, 0x7c00, 0x7c00, 0x7c00)) then
		return 115
	end
	if (not _sub_is(&al, &f16, sfp.RM_RNE, 0x7c00, 0x7c00, 0x7e00)) or (not _sub_is(&al, &f16, sfp.RM_RNE, 0x7c00, 0xfc00, 0x7c00)) then
		return 116
	end
	if (not _mul_is(&al, &f16, sfp.RM_RNE, 0x7c00, 0x0000, 0x7e00)) or (not _mul_is(&al, &f16, sfp.RM_RNE, 0xfc00, 0x4000, 0xfc00)) then
		return 117
	end
	if (not _add_is(&al, &f16, sfp.RM_RNE, 0x7c01, 0x3c00, 0x7e00)) or (not _mul_is(&al, &f16, sfp.RM_RNE, 0x3c00, 0x7e00, 0x7e00)) or (not _sqrt_is(&al, &f16, sfp.RM_RNE, 0x7c01, 0x7e00)) then
		return 118
	end
	if (not _add_is(&al, &f16, sfp.RM_RNE, 0x0000, 0x0000, 0x0000)) or (not _add_is(&al, &f16, sfp.RM_RNE, 0x8000, 0x0000, 0x0000)) or (not _add_is(&al, &f16, sfp.RM_RTN, 0x8000, 0x0000, 0x8000)) then
		return 119
	end
	if (not _sub_is(&al, &f16, sfp.RM_RNE, 0x0000, 0x0000, 0x0000)) or (not _sub_is(&al, &f16, sfp.RM_RTN, 0x0000, 0x0000, 0x8000)) then
		return 120
	end
	if (not _rti_is(&al, &f16, sfp.RM_RNE, 0x3e00, 0x4000)) or (not _rti_is(&al, &f16, sfp.RM_RNA, 0x3e00, 0x4000)) or (not _rti_is(&al, &f16, sfp.RM_RTP, 0x3e00, 0x4000)) or (not _rti_is(&al, &f16, sfp.RM_RTN, 0x3e00, 0x3c00)) or (not _rti_is(&al, &f16, sfp.RM_RTZ, 0x3e00, 0x3c00)) then
		return 121
	end
	if (not _rti_is(&al, &f16, sfp.RM_RNE, 0xbe00, 0xc000)) or (not _rti_is(&al, &f16, sfp.RM_RNA, 0xbe00, 0xc000)) or (not _rti_is(&al, &f16, sfp.RM_RTP, 0xbe00, 0xbc00)) or (not _rti_is(&al, &f16, sfp.RM_RTN, 0xbe00, 0xc000)) or (not _rti_is(&al, &f16, sfp.RM_RTZ, 0xbe00, 0xbc00)) then
		return 122
	end
	if (not _rti_is(&al, &f16, sfp.RM_RNE, 0x3800, 0x0000)) or (not _rti_is(&al, &f16, sfp.RM_RNA, 0x3800, 0x3c00)) or (not _rti_is(&al, &f16, sfp.RM_RTP, 0x3800, 0x3c00)) or (not _rti_is(&al, &f16, sfp.RM_RTN, 0x3800, 0x0000)) or (not _rti_is(&al, &f16, sfp.RM_RTZ, 0x3800, 0x0000)) then
		return 123
	end
	if (not _rti_is(&al, &f16, sfp.RM_RNE, 0xb800, 0x8000)) or (not _rti_is(&al, &f16, sfp.RM_RNA, 0xb800, 0xbc00)) or (not _rti_is(&al, &f16, sfp.RM_RTP, 0xb800, 0x8000)) or (not _rti_is(&al, &f16, sfp.RM_RTN, 0xb800, 0xbc00)) or (not _rti_is(&al, &f16, sfp.RM_RTZ, 0xb800, 0x8000)) then
		return 124
	end
	if (not _rti_is(&al, &f16, sfp.RM_RNE, 0x7c01, 0x7e00)) or (not _rti_is(&al, &f16, sfp.RM_RNE, 0x7c00, 0x7c00)) or (not _rti_is(&al, &f16, sfp.RM_RNE, 0xfc00, 0xfc00)) or (not _rti_is(&al, &f16, sfp.RM_RNE, 0x8000, 0x8000)) then
		return 125
	end

	// ===== 9. Format conversion: f64 -> f32 -> f16, overflow & underflow =====
	if (not _conv_is(&al, &f64, &f32, sfp.RM_RNE, 0x7ff8000000000000, 0x7fc00000)) then
		return 130
	end
	if (not _conv_is(&al, &f64, &f32, sfp.RM_RNE, 0xfff0000000000000, 0xff800000)) or (not _conv_is(&al, &f64, &f16, sfp.RM_RNE, 0xfff0000000000000, 0xfc00)) then
		return 131
	end
	if (not _conv_is(&al, &f64, &f32, sfp.RM_RNE, 0x8000000000000000, 0x80000000)) or (not _conv_is(&al, &f64, &f16, sfp.RM_RNE, 0x8000000000000000, 0x8000)) then
		return 132
	end
	if (not _conv_is(&al, &f64, &f32, sfp.RM_RNE, 0x3ff8000000000000, 0x3fc00000)) or (not _conv_is(&al, &f32, &f16, sfp.RM_RNE, 0x3fc00000, 0x3e00)) or (not _conv_is(&al, &f64, &f16, sfp.RM_RNE, 0x3ff8000000000000, 0x3e00)) then
		return 133
	end
	if (not _conv_is(&al, &f64, &f32, sfp.RM_RNE, 0x3ff0000010000000, 0x3f800000)) or (not _conv_is(&al, &f64, &f32, sfp.RM_RNA, 0x3ff0000010000000, 0x3f800001)) or (not _conv_is(&al, &f64, &f32, sfp.RM_RTP, 0x3ff0000010000000, 0x3f800001)) or (not _conv_is(&al, &f64, &f32, sfp.RM_RTN, 0x3ff0000010000000, 0x3f800000)) or (not _conv_is(&al, &f64, &f32, sfp.RM_RTZ, 0x3ff0000010000000, 0x3f800000)) then
		return 134
	end
	if (not _conv_is(&al, &f64, &f32, sfp.RM_RNE, 0x4c70000000000000, 0x7f800000)) or (not _conv_is(&al, &f64, &f32, sfp.RM_RTN, 0x4c70000000000000, 0x7f7fffff)) or (not _conv_is(&al, &f64, &f32, sfp.RM_RTZ, 0x4c70000000000000, 0x7f7fffff)) then
		return 135
	end
	if (not _conv_is(&al, &f64, &f16, sfp.RM_RNE, 0x4c70000000000000, 0x7c00)) or (not _conv_is(&al, &f64, &f16, sfp.RM_RTN, 0x4c70000000000000, 0x7bff)) or (not _conv_is(&al, &f64, &f16, sfp.RM_RTZ, 0x4c70000000000000, 0x7bff)) then
		return 136
	end
	if (not _conv_is(&al, &f64, &f16, sfp.RM_RNE, 0x3e70000000000000, 0x0001)) then
		return 137
	end
	if (not _conv_is(&al, &f64, &f16, sfp.RM_RNE, 0x3e60000000000000, 0x0000)) or (not _conv_is(&al, &f64, &f16, sfp.RM_RNA, 0x3e60000000000000, 0x0001)) or (not _conv_is(&al, &f64, &f16, sfp.RM_RTP, 0x3e60000000000000, 0x0001)) or (not _conv_is(&al, &f64, &f16, sfp.RM_RTN, 0x3e60000000000000, 0x0000)) or (not _conv_is(&al, &f64, &f16, sfp.RM_RTZ, 0x3e60000000000000, 0x0000)) then
		return 138
	end
	if (not _conv_is(&al, &f32, &f16, sfp.RM_RNE, 0x7f7fffff, 0x7c00)) or (not _conv_is(&al, &f32, &f16, sfp.RM_RTZ, 0x7f7fffff, 0x7bff)) then
		return 139
	end

	// ===== 10. Integer conversions & out-of-range rejection =====
	local i64min = (-9223372036854775807 as i64) - 1
	if not _from_i64_is(&al, &f64, sfp.RM_RNE, i64min, 0xc3e0000000000000) then
		return 140
	end
	if not _from_i64_is(&al, &f32, sfp.RM_RNE, i64min, 0xdf000000) then
		return 141
	end
	if not _from_i64_is(&al, &f16, sfp.RM_RNE, i64min, 0xfc00) then
		return 142
	end
	if not _from_i64_is(&al, &f16, sfp.RM_RTZ, i64min, 0xfbff) then
		return 143
	end
	if not _from_i64_is(&al, &f64, sfp.RM_RNE, 9223372036854775807, 0x43e0000000000000) then
		return 144
	end
	if (not _from_i64_is(&al, &f16, sfp.RM_RNE, 0, 0x0000)) or (not _from_i64_is(&al, &f16, sfp.RM_RNE, -1, 0xbc00)) then
		return 145
	end
	if (not _from_u64_is(&al, &f16, sfp.RM_RNE, 2, 0x4000)) or (not _from_u64_is(&al, &f64, sfp.RM_RNE, 0xffffffffffffffff, 0x43f0000000000000)) then
		return 146
	end
	if (not _from_u64_is(&al, &f64, sfp.RM_RTZ, 0xffffffffffffffff, 0x43efffffffffffff)) or (not _from_u64_is(&al, &f64, sfp.RM_RTP, 0xffffffffffffffff, 0x43f0000000000000)) or (not _from_u64_is(&al, &f64, sfp.RM_RTN, 0xffffffffffffffff, 0x43efffffffffffff)) then
		return 147
	end
	if not _to_i64_is(&al, &f64, sfp.RM_RNE, 0xc3e0000000000000, i64min) then
		return 148
	end
	if (not _to_i64_rejects(&al, &f64, sfp.RM_RNE, 0x43e0000000000000)) or (not _to_i64_rejects(&al, &f64, sfp.RM_RNE, 0xc3e0000000000001)) or (not _to_i64_rejects(&al, &f64, sfp.RM_RNE, 0x7ff8000000000000)) or (not _to_i64_rejects(&al, &f64, sfp.RM_RNE, 0x7ff0000000000000)) then
		return 149
	end
	if (not _to_i64_is(&al, &f64, sfp.RM_RNE, 0x3ff8000000000000, 2)) or (not _to_i64_is(&al, &f64, sfp.RM_RNA, 0x3ff8000000000000, 2)) or (not _to_i64_is(&al, &f64, sfp.RM_RTP, 0x3ff8000000000000, 2)) or (not _to_i64_is(&al, &f64, sfp.RM_RTN, 0x3ff8000000000000, 1)) or (not _to_i64_is(&al, &f64, sfp.RM_RTZ, 0x3ff8000000000000, 1)) then
		return 150
	end
	if (not _to_i64_is(&al, &f64, sfp.RM_RNE, 0xbff8000000000000, -2)) or (not _to_i64_is(&al, &f64, sfp.RM_RNA, 0xbff8000000000000, -2)) or (not _to_i64_is(&al, &f64, sfp.RM_RTP, 0xbff8000000000000, -1)) or (not _to_i64_is(&al, &f64, sfp.RM_RTN, 0xbff8000000000000, -2)) or (not _to_i64_is(&al, &f64, sfp.RM_RTZ, 0xbff8000000000000, -1)) then
		return 151
	end
	if (not _to_i64_is(&al, &f64, sfp.RM_RNE, 0xbfe0000000000000, 0)) or (not _to_i64_is(&al, &f64, sfp.RM_RTN, 0xbfe0000000000000, -1)) or (not _to_i64_is(&al, &f64, sfp.RM_RTZ, 0xbfe0000000000000, 0)) then
		return 152
	end
	if not _to_u64_is(&al, &f64, sfp.RM_RNE, 0x43e0000000000000, ((1 as u64) << (63 as u64))) then
		return 153
	end
	if (not _to_u64_rejects(&al, &f64, sfp.RM_RNE, 0x43f0000000000000)) or (not _to_u64_rejects(&al, &f64, sfp.RM_RNE, 0xbff0000000000000)) or (not _to_u64_rejects(&al, &f64, sfp.RM_RNE, 0x7ff8000000000000)) or (not _to_u64_rejects(&al, &f64, sfp.RM_RNE, 0x7ff0000000000000)) then
		return 154
	end
	if (not _to_u64_is(&al, &f64, sfp.RM_RTZ, 0xbfe0000000000000, 0)) or (not _to_u64_is(&al, &f64, sfp.RM_RNE, 0xbfe0000000000000, 0)) or (not _to_u64_is(&al, &f64, sfp.RM_RTP, 0xbfe0000000000000, 0)) then
		return 155
	end
	if (not _to_u64_rejects(&al, &f64, sfp.RM_RTN, 0xbfe0000000000000)) or (not _to_u64_rejects(&al, &f64, sfp.RM_RNA, 0xbfe0000000000000)) then
		return 156
	end
	if not _to_u64_is(&al, &f64, sfp.RM_RNE, 0x8000000000000000, 0) then
		return 157
	end
	if not _to_i64_is(&al, &f16, sfp.RM_RNE, 0xc000, -2) then
		return 158
	end

	// ===== 11. Invalid formats / rounding modes fail closed =====
	if sfp.is_nan(0x7e00, 1, 11) or sfp.is_pos(0x3c00, 5, 63) then
		return 160
	end
	if true then
		local bad: sfp.FpFormat
		bad.eb = 1
		bad.sb = 11
		local _, ok = sfp.fp_add(&al, &bad, sfp.RM_RNE, 0, 0)
		if ok then
			return 161
		end
	end
	if true then
		local bad: sfp.FpFormat
		bad.eb = 60
		bad.sb = 5
		local _, ok = sfp.fp_mul(&al, &bad, sfp.RM_RNE, 0x3c00, 0x3c00)
		if ok then
			return 162
		end
	end
	if true then
		local _, ok = sfp.fp_div(&al, &f16, 5, 0x3c00, 0x3c00)
		if ok then
			return 163
		end
	end

	// ===== 12. Exact 0-byte SegAlloc leak check =====
	if al.bytes_used ~= 0 then
		return 250
	end
	return 0
end

end
EOF

"$HYDRO" compile --reproducible "$TMP/driver.hydro" -o "$TMP/driver.asm"

cat > "$TMP/runner.asm" <<EOF
import "std/host_exe.asm" as host
import "std/alloc/seg.hydro" as seg
import "std/mem.hydro" as smem
import "std/fmt.hydro" as sfmt
import "std/str.hydro" as sstr
import "std/ds/outbuf.hydro" as ob
import "std/math/bigrat.hydro" as big
import "std/math/softfp.hydro" as sfp
import "$TMP/driver.asm" as drv

org host.ORG_BASE

emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		tail_invoke drv.run_tests
	end

emit seg.text
emit smem.text
emit sfmt.text
emit sstr.text
emit ob.text
emit big.text
emit big.rodata
emit sfp.text
emit drv.text

align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/runner.asm" -o "$TMP/runner_x64"
chmod +x "$TMP/runner_x64"
if run_x64 "$TMP/runner_x64"; then
	echo "PASS: sysv_x64 runtime verification passed"
else
	rc=$?
	echo "FAIL: sysv_x64 runtime verification failed (exit $rc)"
	exit 1
fi

"$SAPPHIRE" build --target aapcs64 "$TMP/runner.asm" -o "$TMP/runner_a64"
chmod +x "$TMP/runner_a64"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "$A64_QEMU" ]; then
	if run_a64 "$TMP/runner_a64"; then
		echo "PASS: aapcs64 runtime verification passed"
	else
		rc=$?
		echo "FAIL: aapcs64 runtime verification failed (exit $rc)"
		exit 1
	fi
else
	echo "PASS: aapcs64 binary assembled cleanly (no qemu-aarch64 on host)"
fi

echo "ALL std/math/softfp TESTS PASSED"
