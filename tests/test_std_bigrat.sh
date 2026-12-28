#!/usr/bin/env bash
# tests/test_std_bigrat.sh — Dual-Arch (aapcs64 + sysv_x64) Freestanding L1 BigInt/BigRat/DeltaRat Test Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP=$(mktemp -d /tmp/opencode/test_std_bigrat.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_bigrat.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Layer 1 Freestanding & 0-Byte Import Check (aapcs64 + sysv_x64) ==="
for mod in std/math/bigrat.hydro std/math/bigrat.hydro; do
	if grep -qE 'std/os/' "$mod"; then
		echo "FAIL: $mod must not import std/os/* (Layer 1 freestanding)"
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
if grep -qE 'unown/' std/math/bigrat.hydro std/math/bigrat.hydro; then
	echo "FAIL: std/math/bigrat must not depend on unown/*"
	exit 1
fi

cat > "$TMP/import_only.asm" <<'EOF'
import "std/math/bigrat.hydro" as br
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
	--check-unemitted --std-pin --pin-safe --lint --fmt std/math/bigrat.hydro)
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
import "std/mem.hydro" as smem
import "std/ds/outbuf.hydro" as ob
import "std/math/bigrat.hydro" as br

region text

function _is_i64(a: *seg.SegAlloc, x: *const br.BigInt, v: i64): bool
	local t: br.BigInt
	br.bi_init(&t)
	defer br.bi_free(a, &t)
	br.bi_set_i64(&t, v)
	return br.bi_cmp(x, &t) == 0
end

function _fmt_bi_is(a: *seg.SegAlloc, x: *const br.BigInt, expected: *const u8, elen: u64): bool
	local o: ob.OutBuf
	ob.init(&o, a)
	defer ob.destroy(&o)
	if not br.bi_fmt_dec(a, x, &o) then
		return false
	end
	if ob.len(&o) ~= elen then
		return false
	end
	return smem.eq(ob.data(&o), expected, elen as usize)
end

function _fmt_br_is(a: *seg.SegAlloc, r: *const br.BigRat, expected: *const u8, elen: u64): bool
	local o: ob.OutBuf
	ob.init(&o, a)
	defer ob.destroy(&o)
	if not br.br_fmt(a, r, &o) then
		return false
	end
	if ob.len(&o) ~= elen then
		return false
	end
	return smem.eq(ob.data(&o), expected, elen as usize)
end

function _br_cmp_of(a: *seg.SegAlloc, x: *const br.BigRat, y: *const br.BigRat): i32
	local c, ok = br.br_cmp(a, x, y)
	if not ok then
		return 100
	end
	return c
end

function _dr_cmp_of(a: *seg.SegAlloc, x: *const br.DeltaRat, y: *const br.DeltaRat): i32
	local c, ok = br.dr_cmp(a, x, y)
	if not ok then
		return 100
	end
	return c
end

export function run_tests(): i64
	local pool: [65536]u8
	local al: seg.SegAlloc
	if not seg.seg_init(&al, &pool[0], 65536, 0 as *const seg.SegHooks) then
		return 1
	end

	local one: br.BigInt
	local x: br.BigInt
	local y: br.BigInt
	local z: br.BigInt
	local q: br.BigInt
	local r: br.BigInt
	local g: br.BigInt
	local p: br.BigInt
	br.bi_init(&one)
	br.bi_init(&x)
	br.bi_init(&y)
	br.bi_init(&z)
	br.bi_init(&q)
	br.bi_init(&r)
	br.bi_init(&g)
	br.bi_init(&p)
	br.bi_set_u64(&one, 1, 1)

	local s_i64min = "-9223372036854775808"
	local s_2p64 = "18446744073709551616"
	local s_sq = "340282366920938463426481119284349108225"
	local s_2p128 = "340282366920938463463374607431768211456"
	local s_n2p128 = "-340282366920938463463374607431768211456"
	local s_2p256 = "115792089237316195423570985008687907853269984665640564039457584007913129639936"
	local s_n2p256 = "-115792089237316195423570985008687907853269984665640564039457584007913129639936"
	local s_small = "12345678901234567890"
	local s_n12345 = "-12.345"
	local s_bad1 = "abc"
	local s_bad2 = "1.2.3"
	local s_bad3 = "-"
	local s_floor128 = "113427455640312821154458202477256070485"
	local s_ceil128 = "113427455640312821154458202477256070486"
	local s_nfloor128 = "-113427455640312821154458202477256070486"
	local s_nceil128 = "-113427455640312821154458202477256070485"
	local s_2p128_3 = "340282366920938463463374607431768211456/3"
	local s_n2p128_3 = "-340282366920938463463374607431768211456/3"
	local s_zero = "0"
	local s_one = "1"
	local s_neg34 = "-3/4"
	local s_pos34 = "3/4"
	local s_half = "1/2"
	local s_quarter = "1/4"
	local s_neg14 = "-1/4"
	local s_neg2469 = "-2469/200"
	local s_32 = "3/2"
	local s_neg56 = "-5/6"
	local s_65 = "6/5"
	local s_125 = "12/5"
	local s_49 = "4/9"
	local s_118 = "11/8"

	// ===== 1. 64-bit overflow boundaries =====
	br.bi_set_i64(&x, 9223372036854775807)
	if (br.bi_sign(&x) ~= 1) or (x.len ~= 0) or (x.val ~= 0x7fffffffffffffff) then
		return 10
	end
	if not br.bi_add(&al, &y, &x, &one) then
		return 11
	end
	if (y.sign ~= 1) or (y.len ~= 0) or (y.val ~= 0x8000000000000000) then
		return 12
	end

	br.bi_set_i64(&x, (-9223372036854775807 as i64) - 1)
	if (br.bi_sign(&x) ~= -1) or (x.len ~= 0) or (x.val ~= 0x8000000000000000) then
		return 13
	end
	if not br.bi_sub(&al, &y, &x, &one) then
		return 14
	end
	if (y.sign ~= -1) or (y.len ~= 0) or (y.val ~= 0x8000000000000001) then
		return 15
	end
	br.bi_set_i64(&x, (-9223372036854775807 as i64) - 1)
	if not _fmt_bi_is(&al, &x, &s_i64min[0], 20) then
		return 16
	end

	br.bi_set_u64(&x, 0xffffffffffffffff, 1)
	if (br.bi_sign(&x) ~= 1) or (x.len ~= 0) or (x.val ~= 0xffffffffffffffff) then
		return 17
	end
	if not br.bi_add(&al, &y, &x, &one) then
		return 18
	end
	if (y.sign ~= 1) or (y.len ~= 3) then
		return 19
	end
	local yl = y.limbs as *const u32
	if (yl[0] ~= 0) or (yl[1] ~= 0) or (yl[2] ~= 1) then
		return 20
	end
	if not _fmt_bi_is(&al, &y, &s_2p64[0], 20) then
		return 21
	end
	if not br.bi_sub(&al, &y, &y, &one) then
		return 22
	end
	if (y.sign ~= 1) or (y.len ~= 0) or (y.val ~= 0xffffffffffffffff) then
		return 23
	end

	// ===== 2. 128-bit/256-bit arithmetic & signed decimal formatting =====
	br.bi_set_u64(&x, 0xffffffffffffffff, 1)
	if not br.bi_mul(&al, &p, &x, &x) then
		return 30
	end
	if (p.sign ~= 1) or (p.len ~= 4) then
		return 31
	end
	local pl = p.limbs as *const u32
	if (pl[0] ~= 1) or (pl[1] ~= 0) or (pl[2] ~= 0xfffffffe) or (pl[3] ~= 0xffffffff) then
		return 32
	end
	if not _fmt_bi_is(&al, &p, &s_sq[0], 39) then
		return 33
	end

	if not br.bi_parse_dec(&al, &x, &s_2p128[0], 39) then
		return 34
	end
	if not br.bi_mul(&al, &p, &x, &x) then
		return 35
	end
	if not _fmt_bi_is(&al, &p, &s_2p256[0], 78) then
		return 36
	end
	if not br.bi_parse_dec(&al, &y, &s_n2p256[0], 79) then
		return 37
	end
	if br.bi_sign(&y) ~= -1 then
		return 38
	end
	br.bi_neg(&y)
	if br.bi_cmp(&y, &p) ~= 0 then
		return 39
	end
	br.bi_neg(&y)
	if not _fmt_bi_is(&al, &y, &s_n2p256[0], 79) then
		return 40
	end
	if not br.bi_parse_dec(&al, &y, &s_n2p128[0], 40) then
		return 41
	end
	if not _fmt_bi_is(&al, &y, &s_n2p128[0], 40) then
		return 42
	end

	// ===== 3. Euclidean divmod across all 4 sign combinations =====
	br.bi_set_i64(&x, 17)
	br.bi_set_i64(&y, 5)
	if not br.bi_divmod_euclid(&al, &q, &r, &x, &y) then
		return 50
	end
	if (not _is_i64(&al, &q, 3)) or (not _is_i64(&al, &r, 2)) then
		return 51
	end

	br.bi_set_i64(&x, -17)
	br.bi_set_i64(&y, 5)
	if not br.bi_divmod_euclid(&al, &q, &r, &x, &y) then
		return 52
	end
	if (not _is_i64(&al, &q, -4)) or (not _is_i64(&al, &r, 3)) then
		return 53
	end

	br.bi_set_i64(&x, 17)
	br.bi_set_i64(&y, -5)
	if not br.bi_divmod_euclid(&al, &q, &r, &x, &y) then
		return 54
	end
	if (not _is_i64(&al, &q, -3)) or (not _is_i64(&al, &r, 2)) then
		return 55
	end

	br.bi_set_i64(&x, -17)
	br.bi_set_i64(&y, -5)
	if not br.bi_divmod_euclid(&al, &q, &r, &x, &y) then
		return 56
	end
	if (not _is_i64(&al, &q, 4)) or (not _is_i64(&al, &r, 3)) then
		return 57
	end

	br.bi_set_i64(&x, -17)
	br.bi_set_i64(&y, 5)
	if not br.bi_divmod_trunc(&al, &q, &r, &x, &y) then
		return 58
	end
	if (not _is_i64(&al, &q, -3)) or (not _is_i64(&al, &r, -2)) then
		return 59
	end

	if not br.bi_parse_dec(&al, &x, &s_2p256[0], 78) then
		return 60
	end
	if not br.bi_parse_dec(&al, &y, &s_2p128[0], 39) then
		return 61
	end
	if not br.bi_divmod_euclid(&al, &q, &r, &x, &y) then
		return 62
	end
	if not _fmt_bi_is(&al, &q, &s_2p128[0], 39) then
		return 63
	end
	if not br.bi_is_zero(&r) then
		return 64
	end

	br.bi_neg(&x)
	if not br.bi_divmod_euclid(&al, &q, &r, &x, &y) then
		return 65
	end
	if not _fmt_bi_is(&al, &q, &s_n2p128[0], 40) then
		return 66
	end
	if not br.bi_is_zero(&r) then
		return 67
	end

	if not br.bi_parse_dec(&al, &x, &s_2p256[0], 78) then
		return 68
	end
	if not br.bi_parse_dec(&al, &z, &s_small[0], 20) then
		return 69
	end
	if not br.bi_add(&al, &x, &x, &z) then
		return 70
	end
	if not br.bi_divmod_euclid(&al, &q, &r, &x, &y) then
		return 71
	end
	if br.bi_sign(&r) < 0 then
		return 72
	end
	if br.bi_cmp(&r, &y) >= 0 then
		return 73
	end
	if not br.bi_mul(&al, &p, &q, &y) then
		return 74
	end
	if not br.bi_add(&al, &p, &p, &r) then
		return 75
	end
	if br.bi_cmp(&p, &x) ~= 0 then
		return 76
	end

	// ===== 4. GCD (64-bit fast path, zero, multi-limb) =====
	br.bi_set_i64(&x, 1071)
	br.bi_set_i64(&y, 462)
	if not br.bi_gcd(&al, &g, &x, &y) then
		return 80
	end
	if not _is_i64(&al, &g, 21) then
		return 81
	end

	br.bi_set_i64(&x, -1071)
	br.bi_set_i64(&y, 462)
	if not br.bi_gcd(&al, &g, &x, &y) then
		return 82
	end
	if not _is_i64(&al, &g, 21) then
		return 83
	end

	br.bi_set_zero(&x)
	br.bi_set_i64(&y, -42)
	if not br.bi_gcd(&al, &g, &x, &y) then
		return 84
	end
	if not _is_i64(&al, &g, 42) then
		return 85
	end

	if not br.bi_parse_dec(&al, &x, &s_2p256[0], 78) then
		return 86
	end
	if not br.bi_parse_dec(&al, &y, &s_2p128[0], 39) then
		return 87
	end
	if not br.bi_gcd(&al, &g, &x, &y) then
		return 88
	end
	if not _fmt_bi_is(&al, &g, &s_2p128[0], 39) then
		return 89
	end

	if not br.bi_sub(&al, &x, &x, &one) then
		return 90
	end
	if not br.bi_sub(&al, &y, &y, &one) then
		return 91
	end
	if not br.bi_gcd(&al, &g, &x, &y) then
		return 92
	end
	if br.bi_cmp(&g, &y) ~= 0 then
		return 93
	end

	// ===== 5. BigRat exact canonical rationals =====
	local ra: br.BigRat
	local rb: br.BigRat
	local rc: br.BigRat
	br.br_init(&ra)
	br.br_init(&rb)
	br.br_init(&rc)

	br.br_set_i64(&al, &ra, 6, -8)
	if br.br_sign(&ra) ~= -1 then
		return 100
	end
	if br.br_is_int(&ra) then
		return 101
	end
	if not _fmt_br_is(&al, &ra, &s_neg34[0], 4) then
		return 102
	end

	br.br_set_zero(&rb)
	if (not br.br_is_zero(&rb)) or (not br.br_is_int(&rb)) or (br.br_sign(&rb) ~= 0) then
		return 103
	end
	if not _fmt_br_is(&al, &rb, &s_zero[0], 1) then
		return 104
	end
	if not br.bi_is_one(br.br_den_c(&rb)) then
		return 105
	end
	if br.br_set_i64(&al, &rc, 1, 0) then
		return 106
	end

	if not br.br_parse_dec(&al, &rc, &s_n12345[0], 7) then
		return 107
	end
	if not _fmt_br_is(&al, &rc, &s_neg2469[0], 9) then
		return 108
	end
	if br.br_sign(&rc) ~= -1 then
		return 109
	end
	if br.bi_sign(br.br_num_c(&rc)) ~= -1 then
		return 110
	end
	if br.br_parse_dec(&al, &rc, &s_bad1[0], 3) then
		return 111
	end
	if br.br_parse_dec(&al, &rc, &s_bad2[0], 5) then
		return 112
	end
	if br.br_parse_dec(&al, &rc, &s_bad3[0], 1) then
		return 113
	end
	if br.br_parse_dec(&al, &rc, &s_bad3[0], 0) then
		return 114
	end

	if not br.br_parse_dec(&al, &rc, &s_n12345[0], 7) then
		return 115
	end
	if not br.br_floor(&al, &g, &rc) then
		return 116
	end
	if not _is_i64(&al, &g, -13) then
		return 117
	end
	if not br.br_ceil(&al, &g, &rc) then
		return 118
	end
	if not _is_i64(&al, &g, -12) then
		return 119
	end

	// Negative fraction comparisons
	br.br_set_i64(&al, &ra, -1, 2)
	br.br_set_i64(&al, &rb, 1, 3)
	if _br_cmp_of(&al, &ra, &rb) >= 0 then
		return 120
	end
	br.br_set_i64(&al, &ra, -5, 4)
	br.br_set_i64(&al, &rb, -1, 3)
	if _br_cmp_of(&al, &ra, &rb) >= 0 then
		return 121
	end
	br.br_set_i64(&al, &ra, -1, 2)
	br.br_set_i64(&al, &rb, -2, 4)
	if _br_cmp_of(&al, &ra, &rb) ~= 0 then
		return 122
	end
	br.br_set_i64(&al, &ra, 1, 3)
	br.br_set_i64(&al, &rb, 2, 7)
	if _br_cmp_of(&al, &ra, &rb) <= 0 then
		return 123
	end

	// Arithmetic on rationals
	br.br_set_i64(&al, &ra, 1, 3)
	br.br_set_i64(&al, &rb, 1, 6)
	if not br.br_add(&al, &rc, &ra, &rb) then
		return 125
	end
	if not _fmt_br_is(&al, &rc, &s_half[0], 3) then
		return 126
	end

	br.br_set_i64(&al, &ra, 1, 2)
	br.br_set_i64(&al, &rb, 3, 4)
	if not br.br_sub(&al, &rc, &ra, &rb) then
		return 127
	end
	if not _fmt_br_is(&al, &rc, &s_neg14[0], 4) then
		return 128
	end

	br.br_set_i64(&al, &ra, 2, 3)
	br.br_set_i64(&al, &rb, 9, 4)
	if not br.br_mul(&al, &rc, &ra, &rb) then
		return 129
	end
	if not _fmt_br_is(&al, &rc, &s_32[0], 3) then
		return 130
	end

	br.br_set_i64(&al, &ra, 2, 3)
	br.br_set_i64(&al, &rb, -4, 5)
	if not br.br_div(&al, &rc, &ra, &rb) then
		return 131
	end
	if not _fmt_br_is(&al, &rc, &s_neg56[0], 4) then
		return 132
	end
	br.br_set_zero(&rb)
	if br.br_div(&al, &rc, &ra, &rb) then
		return 133
	end

	br.br_set_i64(&al, &ra, -3, 4)
	br.br_abs(&ra)
	if not _fmt_br_is(&al, &ra, &s_pos34[0], 3) then
		return 134
	end
	br.br_neg(&ra)
	if not _fmt_br_is(&al, &ra, &s_neg34[0], 4) then
		return 135
	end

	// Aliasing: br_add(a, x, x, x)
	br.br_set_i64(&al, &ra, 3, 5)
	if not br.br_add(&al, &ra, &ra, &ra) then
		return 136
	end
	if not _fmt_br_is(&al, &ra, &s_65[0], 3) then
		return 137
	end
	if not br.br_add(&al, &ra, &ra, &ra) then
		return 138
	end
	if not _fmt_br_is(&al, &ra, &s_125[0], 4) then
		return 139
	end

	br.br_set_i64(&al, &ra, 2, 3)
	if not br.br_mul(&al, &ra, &ra, &ra) then
		return 140
	end
	if not _fmt_br_is(&al, &ra, &s_49[0], 3) then
		return 141
	end
	if not br.br_div(&al, &ra, &ra, &ra) then
		return 142
	end
	if not _fmt_br_is(&al, &ra, &s_one[0], 1) then
		return 143
	end

	br.br_set_i64(&al, &ra, 1, 2)
	br.br_set_i64(&al, &rb, 2, 3)
	br.br_set_i64(&al, &rc, 3, 4)
	if not br.br_add_mul(&al, &ra, &rb, &rc) then
		return 144
	end
	if not _fmt_br_is(&al, &ra, &s_one[0], 1) then
		return 145
	end
	if not br.br_is_int(&ra) then
		return 146
	end

	// Multi-limb rationals: 2^128, 2^128/3, negative floor/ceil
	if not br.bi_parse_dec(&al, &x, &s_2p128[0], 39) then
		return 147
	end
	if not br.br_set_bi(&al, &ra, &x) then
		return 148
	end
	if not br.br_is_int(&ra) then
		return 149
	end
	if not _fmt_br_is(&al, &ra, &s_2p128[0], 39) then
		return 150
	end
	br.br_set_i64(&al, &rb, 3, 1)
	if not br.br_div(&al, &rc, &ra, &rb) then
		return 151
	end
	if not _fmt_br_is(&al, &rc, &s_2p128_3[0], 41) then
		return 152
	end
	if not br.br_floor(&al, &g, &rc) then
		return 153
	end
	if not _fmt_bi_is(&al, &g, &s_floor128[0], 39) then
		return 154
	end
	if not br.br_ceil(&al, &g, &rc) then
		return 155
	end
	if not _fmt_bi_is(&al, &g, &s_ceil128[0], 39) then
		return 156
	end
	br.br_neg(&rc)
	if not _fmt_br_is(&al, &rc, &s_n2p128_3[0], 42) then
		return 157
	end
	if not br.br_floor(&al, &g, &rc) then
		return 158
	end
	if not _fmt_bi_is(&al, &g, &s_nfloor128[0], 40) then
		return 159
	end
	if not br.br_ceil(&al, &g, &rc) then
		return 160
	end
	if not _fmt_bi_is(&al, &g, &s_nceil128[0], 40) then
		return 161
	end

	// ===== 6. DeltaRat strict infinitesimal ordering & arithmetic =====
	local d1: br.DeltaRat
	local d2: br.DeltaRat
	local d3: br.DeltaRat
	br.dr_init(&d1)
	br.dr_init(&d2)
	br.dr_init(&d3)

	br.br_set_i64(&al, &ra, 1, 2)
	if not br.dr_set_rat(&al, &d1, &ra, -1) then
		return 170
	end
	if not br.dr_set_rat(&al, &d2, &ra, 0) then
		return 171
	end
	if not br.dr_set_rat(&al, &d3, &ra, 1) then
		return 172
	end
	if _dr_cmp_of(&al, &d1, &d2) >= 0 then
		return 173
	end
	if _dr_cmp_of(&al, &d1, &d3) >= 0 then
		return 174
	end
	if _dr_cmp_of(&al, &d2, &d3) >= 0 then
		return 175
	end
	if _dr_cmp_of(&al, &d2, &d1) <= 0 then
		return 176
	end
	if _dr_cmp_of(&al, &d1, &d1) ~= 0 then
		return 177
	end

	// Real part dominates: 2/3 - 100*eps > 1/2 + 100*eps
	br.br_set_i64(&al, &ra, 2, 3)
	br.br_set_i64(&al, &rb, 1, 2)
	br.dr_set_rat(&al, &d1, &ra, -100)
	br.dr_set_rat(&al, &d2, &rb, 100)
	if _dr_cmp_of(&al, &d1, &d2) <= 0 then
		return 178
	end

	// dr_set_rat_eps: 1/3 + eps*(1/2) strictly between 1/3 and 1/3 + eps
	br.br_set_i64(&al, &ra, 1, 3)
	br.br_set_i64(&al, &rb, 1, 2)
	if not br.dr_set_rat_eps(&al, &d1, &ra, &rb) then
		return 179
	end
	if not br.dr_set_rat(&al, &d2, &ra, 0) then
		return 180
	end
	if not br.dr_set_rat(&al, &d3, &ra, 1) then
		return 181
	end
	if _dr_cmp_of(&al, &d1, &d2) <= 0 then
		return 182
	end
	if _dr_cmp_of(&al, &d1, &d3) >= 0 then
		return 183
	end
	if not _fmt_br_is(&al, br.dr_d_c(&d1), &s_half[0], 3) then
		return 184
	end

	// dr_sub: (1/2 + eps) - (1/4 + eps*(1/2)) = 1/4 + eps*(1/2)
	br.br_set_i64(&al, &ra, 1, 2)
	br.br_set_i64(&al, &rb, 1, 4)
	br.br_set_i64(&al, &rc, 1, 2)
	br.dr_set_rat(&al, &d1, &ra, 1)
	if not br.dr_set_rat_eps(&al, &d2, &rb, &rc) then
		return 185
	end
	if not br.dr_sub(&al, &d3, &d1, &d2) then
		return 186
	end
	if not _fmt_br_is(&al, br.dr_v_c(&d3), &s_quarter[0], 3) then
		return 187
	end
	if not _fmt_br_is(&al, br.dr_d_c(&d3), &s_half[0], 3) then
		return 188
	end

	// dr_add_mul: (1/2 + eps) += (1/3 + eps*(1/2)) * (3/4) = 3/4 + eps*(11/8)
	br.br_set_i64(&al, &ra, 1, 2)
	br.br_set_i64(&al, &rb, 1, 3)
	br.br_set_i64(&al, &rc, 1, 2)
	br.dr_set_rat(&al, &d1, &ra, 1)
	if not br.dr_set_rat_eps(&al, &d2, &rb, &rc) then
		return 189
	end
	br.br_set_i64(&al, &ra, 3, 4)
	if not br.dr_add_mul(&al, &d1, &d2, &ra) then
		return 190
	end
	if not _fmt_br_is(&al, br.dr_v_c(&d1), &s_pos34[0], 3) then
		return 191
	end
	if not _fmt_br_is(&al, br.dr_d_c(&d1), &s_118[0], 4) then
		return 192
	end
	if not br.dr_copy(&al, &d3, &d1) then
		return 193
	end
	if _dr_cmp_of(&al, &d3, &d1) ~= 0 then
		return 194
	end

	// ===== 7. Exact 0-byte SegAlloc leak check =====
	br.bi_free(&al, &one)
	br.bi_free(&al, &x)
	br.bi_free(&al, &y)
	br.bi_free(&al, &z)
	br.bi_free(&al, &q)
	br.bi_free(&al, &r)
	br.bi_free(&al, &g)
	br.bi_free(&al, &p)
	br.br_free(&al, &ra)
	br.br_free(&al, &rb)
	br.br_free(&al, &rc)
	br.dr_free(&al, &d1)
	br.dr_free(&al, &d2)
	br.dr_free(&al, &d3)
	if al.bytes_used ~= 0 then
		return 200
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
import "std/math/bigrat.hydro" as br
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
emit br.text
emit br.rodata
emit drv.text
emit drv.rodata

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

echo "ALL std/math/bigrat TESTS PASSED"
