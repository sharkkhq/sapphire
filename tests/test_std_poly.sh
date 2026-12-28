#!/usr/bin/env bash
# tests/test_std_poly.sh — Dual-Arch (aapcs64 + sysv_x64) Freestanding L1 Q[x] & RealAlg Test Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP=$(mktemp -d /tmp/opencode/test_std_poly.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_poly.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Layer 1 Freestanding & 0-Byte Import Check (aapcs64 + sysv_x64) ==="
for mod in std/math/poly.hydro std/math/poly.hydro; do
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
if grep -qE 'unown/' std/math/poly.hydro std/math/poly.hydro; then
	echo "FAIL: std/math/poly must not depend on unown/*"
	exit 1
fi

cat > "$TMP/import_only.asm" <<'EOF'
import "std/math/poly.hydro" as poly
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
	--check-unemitted --std-pin --pin-safe --lint --fmt std/math/poly.hydro)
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
import "std/math/poly.hydro" as poly

region text

function _up_build(a: *seg.SegAlloc, p: *poly.UPoly, cs: *const i64, n: u32): bool
	local x: poly.UPoly
	local tmp: poly.UPoly
	local cp: poly.UPoly
	local z: br.BigRat
	local c: br.BigRat
	poly.up_init(&x)
	poly.up_init(&tmp)
	poly.up_init(&cp)
	br.br_init(&z)
	br.br_init(&c)
	defer poly.up_free(a, &x)
	defer poly.up_free(a, &tmp)
	defer poly.up_free(a, &cp)
	defer br.br_free(a, &z)
	defer br.br_free(a, &c)
	if n == 0 then
		br.br_set_zero(&z)
		return poly.up_set_const(a, p, &z)
	end
	if not poly.up_set_x(a, &x) then
		return false
	end
	br.br_set_zero(&z)
	if not poly.up_set_const(a, p, &z) then
		return false
	end
	local i = n
	while i > 0 do
		i = i - 1
		if not poly.up_mul(a, &tmp, p, &x) then
			return false
		end
		local _set = br.br_set_i64(a, &c, cs[i], 1)
		if not poly.up_set_const(a, &cp, &c) then
			return false
		end
		if not poly.up_add(a, p, &tmp, &cp) then
			return false
		end
	end
	return true
end

function _up_is_ints(a: *seg.SegAlloc, p: *const poly.UPoly, cs: *const i64, n: u32): bool
	if p.*.len ~= n then
		return false
	end
	local t: br.BigRat
	br.br_init(&t)
	defer br.br_free(a, &t)
	local pc = p.*.coeffs
	local i: u32 = 0
	while i < n do
		local _s = br.br_set_i64(a, &t, cs[i], 1)
		local c, ok = br.br_cmp(a, &pc[i], &t)
		if not ok then
			return false
		end
		if c ~= 0 then
			return false
		end
		i = i + 1
	end
	return true
end

function _br_is_i64(a: *seg.SegAlloc, x: *const br.BigRat, n: i64, d: i64): bool
	local t: br.BigRat
	br.br_init(&t)
	defer br.br_free(a, &t)
	if not br.br_set_i64(a, &t, n, d) then
		return false
	end
	local c, ok = br.br_cmp(a, x, &t)
	return ok and (c == 0)
end

function _fmt_ra_is(a: *seg.SegAlloc, r: *const poly.RealAlg, expected: *const u8, elen: u64): bool
	local o: ob.OutBuf
	ob.init(&o, a)
	defer ob.destroy(&o)
	if not poly.ra_fmt(a, r, &o) then
		return false
	end
	if ob.len(&o) ~= elen then
		return false
	end
	return smem.eq(ob.data(&o), expected, elen as usize)
end

function _cmp_ra(a: *seg.SegAlloc, x: *const poly.RealAlg, y: *const poly.RealAlg): i32
	local c, ok = poly.ra_cmp(a, x, y)
	if not ok then
		return 100
	end
	return c
end

function _ra_cmp_rat(a: *seg.SegAlloc, x: *const poly.RealAlg, n: i64, d: i64): i32
	local r: poly.RealAlg
	poly.ra_init(&r)
	defer poly.ra_free(a, &r)
	local v: br.BigRat
	br.br_init(&v)
	defer br.br_free(a, &v)
	if not br.br_set_i64(a, &v, n, d) then
		return 100
	end
	if not poly.ra_set_rat(a, &r, &v) then
		return 100
	end
	return _cmp_ra(a, x, &r)
end

function _ra_fmt_rat_is(a: *seg.SegAlloc, n: i64, d: i64, expected: *const u8, elen: u64): bool
	local r: poly.RealAlg
	poly.ra_init(&r)
	defer poly.ra_free(a, &r)
	local v: br.BigRat
	br.br_init(&v)
	defer br.br_free(a, &v)
	if not br.br_set_i64(a, &v, n, d) then
		return false
	end
	if not poly.ra_set_rat(a, &r, &v) then
		return false
	end
	return _fmt_ra_is(a, &r, expected, elen)
end

function _sign_at(a: *seg.SegAlloc, p: *const poly.UPoly, alpha: *const poly.RealAlg): i32
	local sg, ok = poly.ra_eval_poly_sign(a, p, alpha)
	if not ok then
		return 100
	end
	return sg
end

function _sturm_count_i64(a: *seg.SegAlloc, p: *const poly.UPoly, ln: i64, ld: i64, hn: i64, hd: i64): i32
	local lo: br.BigRat
	local hi: br.BigRat
	br.br_init(&lo)
	br.br_init(&hi)
	defer br.br_free(a, &lo)
	defer br.br_free(a, &hi)
	if not br.br_set_i64(a, &lo, ln, ld) then
		return 100
	end
	if not br.br_set_i64(a, &hi, hn, hd) then
		return 100
	end
	local c, ok = poly.sturm_count_open(a, p, &lo, &hi)
	if not ok then
		return 100
	end
	return c as i32
end

function _free_roots(a: *seg.SegAlloc, ptr: *u8, len: u32)
	if (ptr as u64) ~= 0 then
		local arr = ptr as *poly.RealAlg
		local i: u32 = 0
		while i < len do
			poly.ra_free(a, &arr[i])
			i = i + 1
		end
		seg.seg_free(a, ptr)
	end
end

export function run_tests(): i64
	local pool: [131072]u8
	local al: seg.SegAlloc
	if not seg.seg_init(&al, &pool[0], 131072, 0 as *const seg.SegHooks) then
		return 1
	end

	local px: poly.UPoly
	local p1: poly.UPoly
	local p2: poly.UPoly
	local p3: poly.UPoly
	local pq: poly.UPoly
	local pr: poly.UPoly
	poly.up_init(&px)
	poly.up_init(&p1)
	poly.up_init(&p2)
	poly.up_init(&p3)
	poly.up_init(&pq)
	poly.up_init(&pr)
	local xv: br.BigRat
	local ov: br.BigRat
	local tval: br.BigRat
	local lo: br.BigRat
	local hi: br.BigRat
	br.br_init(&xv)
	br.br_init(&ov)
	br.br_init(&tval)
	br.br_init(&lo)
	br.br_init(&hi)

	local cs_a: [3]i64
	cs_a[0] = -2
	cs_a[1] = 1
	cs_a[2] = 1
	local cs_b: [2]i64
	cs_b[0] = -1
	cs_b[1] = 1
	local cs_x: [2]i64
	cs_x[0] = 0
	cs_x[1] = 1
	local cs_q: [3]i64
	cs_q[0] = 1
	cs_q[1] = 0
	cs_q[2] = 1
	local cs_r: [1]i64
	cs_r[0] = 2
	local cs_der: [2]i64
	cs_der[0] = 1
	cs_der[1] = 2
	local cs_sqf: [4]i64
	cs_sqf[0] = 2
	cs_sqf[1] = -3
	cs_sqf[2] = 0
	cs_sqf[3] = 1
	local cs_quad: [3]i64
	cs_quad[0] = -2
	cs_quad[1] = 0
	cs_quad[2] = 1
	local cs_cub: [4]i64
	cs_cub[0] = 1
	cs_cub[1] = -3
	cs_cub[2] = 0
	cs_cub[3] = 1
	local cs_q1: [2]i64
	cs_q1[0] = -1
	cs_q1[1] = 1
	local cs_q2: [2]i64
	cs_q2[0] = -2
	cs_q2[1] = 1
	local cs_zero: [1]i64
	cs_zero[0] = 0

	// ===== 1. Lifecycle, set_x, set_const, copy, neg, scale, monic =====
	if p1.len ~= 0 then
		return 10
	end
	if not poly.up_set_x(&al, &px) then
		return 11
	end
	if not _up_is_ints(&al, &px, &cs_x[0], 2) then
		return 12
	end
	if not _up_is_ints(&al, &px, &cs_x[0], 2) then
		return 13
	end
	local c7: br.BigRat
	br.br_init(&c7)
	local _c7 = br.br_set_i64(&al, &c7, 7, 1)
	if not poly.up_set_const(&al, &p1, &c7) then
		return 14
	end
	local one_i: i64 = 7
	if not _up_is_ints(&al, &p1, &one_i, 1) then
		return 15
	end
	if not poly.up_copy(&al, &p2, &p1) then
		return 16
	end
	poly.up_neg(&al, &p1)
	local neg7: i64 = -7
	if not _up_is_ints(&al, &p1, &neg7, 1) then
		return 17
	end
	if not _up_is_ints(&al, &p2, &one_i, 1) then
		return 18
	end
	br.br_free(&al, &c7)
	if not poly.up_set_const(&al, &p1, &xv) then
		return 19
	end
	if p1.len ~= 0 then
		return 20
	end

	// ===== 2. Q[x] add, sub, mul, deriv, divmod, gcd, sqfree =====
	if not _up_build(&al, &p1, &cs_a[0], 3) then
		return 30
	end
	if not _up_is_ints(&al, &p1, &cs_a[0], 3) then
		return 31
	end
	if not _up_build(&al, &p2, &cs_b[0], 2) then
		return 32
	end
	local cs_sum: [3]i64
	cs_sum[0] = -3
	cs_sum[1] = 2
	cs_sum[2] = 1
	if not poly.up_add(&al, &p3, &p1, &p2) then
		return 33
	end
	if not _up_is_ints(&al, &p3, &cs_sum[0], 3) then
		return 34
	end
	local cs_diff: [3]i64
	cs_diff[0] = -1
	cs_diff[1] = 0
	cs_diff[2] = 1
	if not poly.up_sub(&al, &p3, &p1, &p2) then
		return 35
	end
	if not _up_is_ints(&al, &p3, &cs_diff[0], 3) then
		return 36
	end
	if not poly.up_copy(&al, &p3, &p1) then
		return 37
	end
	if not poly.up_add(&al, &p3, &p3, &p2) then
		return 38
	end
	if not _up_is_ints(&al, &p3, &cs_sum[0], 3) then
		return 39
	end
	local cs_xp2: [2]i64
	cs_xp2[0] = 2
	cs_xp2[1] = 1
	if not _up_build(&al, &p3, &cs_xp2[0], 2) then
		return 40
	end
	if not poly.up_mul(&al, &pr, &p2, &p3) then
		return 41
	end
	if not _up_is_ints(&al, &pr, &cs_a[0], 3) then
		return 42
	end
	if not poly.up_deriv(&al, &pr, &p1) then
		return 43
	end
	if not _up_is_ints(&al, &pr, &cs_der[0], 2) then
		return 44
	end

	if not _up_build(&al, &p2, &cs_q[0], 3) then
		return 45
	end
	if not _up_build(&al, &p3, &cs_b[0], 2) then
		return 46
	end
	if not poly.up_divmod(&al, &pq, &pr, &p2, &p3) then
		return 47
	end
	local cs_quo: [2]i64
	cs_quo[0] = 1
	cs_quo[1] = 1
	if not _up_is_ints(&al, &pq, &cs_quo[0], 2) then
		return 48
	end
	if not _up_is_ints(&al, &pr, &cs_r[0], 1) then
		return 49
	end
	if poly.up_divmod(&al, &pq, &pq, &p2, &p3) then
		return 50
	end
	if not poly.up_set_const(&al, &p3, &xv) then
		return 51
	end
	if poly.up_divmod(&al, &pq, &pr, &p2, &p3) then
		return 52
	end

	if not _up_build(&al, &p1, &cs_a[0], 3) then
		return 53
	end
	if not _up_build(&al, &p2, &cs_diff[0], 3) then
		return 54
	end
	if not poly.up_gcd(&al, &pq, &p1, &p2) then
		return 55
	end
	if not _up_is_ints(&al, &pq, &cs_b[0], 2) then
		return 56
	end
	if not _up_build(&al, &p2, &cs_sqf[0], 4) then
		return 57
	end
	if not poly.up_sqfree(&al, &pq, &p2) then
		return 58
	end
	if not _up_is_ints(&al, &pq, &cs_a[0], 3) then
		return 59
	end
	if not poly.up_copy(&al, &pq, &p1) then
		return 60
	end
	if not br.br_set_i64(&al, &tval, 2, 1) then
		return 61
	end
	if not poly.up_scale(&al, &pq, &pq, &tval) then
		return 62
	end
	local cs_a2: [3]i64
	cs_a2[0] = -4
	cs_a2[1] = 2
	cs_a2[2] = 2
	if not _up_is_ints(&al, &pq, &cs_a2[0], 3) then
		return 63
	end
	if not poly.up_make_monic(&al, &pq) then
		return 64
	end
	if not _up_is_ints(&al, &pq, &cs_a[0], 3) then
		return 65
	end
	if not poly.up_scale(&al, &pq, &pq, &xv) then
		return 66
	end
	if pq.len ~= 0 then
		return 67
	end

	// ===== 3. eval_rat, sign_at_rat, cauchy_bound, sturm_count_open =====
	if not _up_build(&al, &p1, &cs_a[0], 3) then
		return 70
	end
	if not br.br_set_i64(&al, &xv, 3, 2) then
		return 71
	end
	if not poly.up_eval_rat(&al, &ov, &p1, &xv) then
		return 72
	end
	if not _br_is_i64(&al, &ov, 7, 4) then
		return 73
	end
	local sg1, ok1 = poly.up_sign_at_rat(&al, &p1, &xv)
	if (not ok1) or (sg1 <= 0) then
		return 74
	end
	if not br.br_set_i64(&al, &tval, -2, 1) then
		return 75
	end
	local sg2, ok2 = poly.up_sign_at_rat(&al, &p1, &tval)
	if (not ok2) or (sg2 ~= 0) then
		return 76
	end
	if not br.br_set_i64(&al, &tval, 0, 1) then
		return 77
	end
	local sg3, ok3 = poly.up_sign_at_rat(&al, &p1, &tval)
	if (not ok3) or (sg3 >= 0) then
		return 78
	end

	if not _up_build(&al, &p2, &cs_quad[0], 3) then
		return 79
	end
	if not poly.up_cauchy_bound(&al, &ov, &p2) then
		return 80
	end
	if not _br_is_i64(&al, &ov, 3, 1) then
		return 81
	end
	if _sturm_count_i64(&al, &p2, -2, 1, 2, 1) ~= 2 then
		return 82
	end
	if _sturm_count_i64(&al, &p2, -2, 1, 0, 1) ~= 1 then
		return 83
	end
	if _sturm_count_i64(&al, &p2, 1, 1, 2, 1) ~= 1 then
		return 84
	end
	if _sturm_count_i64(&al, &p2, 0, 1, 1, 1) ~= 0 then
		return 85
	end

	// ===== 4. Sturm isolation on x^2 - 2 (two irrational roots) =====
	local roots_ptr: *u8 = 0 as *u8
	local roots_len: u32 = 0
	local roots_cap: u32 = 0
	if not poly.sturm_isolate_roots(&al, &p2, &roots_ptr, &roots_len, &roots_cap) then
		return 90
	end
	if (roots_len ~= 2) or ((roots_ptr as u64) == 0) then
		return 91
	end
	local rarr = roots_ptr as *poly.RealAlg
	if (rarr[0].is_rat ~= 0) or (rarr[1].is_rat ~= 0) then
		return 92
	end
	if (rarr[0].root_idx ~= 1) or (rarr[1].root_idx ~= 2) then
		return 920
	end
	if _cmp_ra(&al, &rarr[0], &rarr[1]) ~= -1 then
		return 93
	end
	if (_ra_cmp_rat(&al, &rarr[0], -2, 1) <= 0) or (_ra_cmp_rat(&al, &rarr[0], -1, 1) >= 0) then
		return 94
	end
	if (_ra_cmp_rat(&al, &rarr[1], 1, 1) <= 0) or (_ra_cmp_rat(&al, &rarr[1], 2, 1) >= 0) then
		return 95
	end
	if _ra_cmp_rat(&al, &rarr[1], 3, 2) ~= -1 then
		return 96
	end
	if _ra_cmp_rat(&al, &rarr[1], 7, 5) ~= 1 then
		return 97
	end

	// Compare against an independently isolated copy for exact equality.
	local roots2_ptr: *u8 = 0 as *u8
	local roots2_len: u32 = 0
	local roots2_cap: u32 = 0
	if not poly.sturm_isolate_roots(&al, &p2, &roots2_ptr, &roots2_len, &roots2_cap) then
		return 98
	end
	if (roots2_len ~= 2) or ((roots2_ptr as u64) == 0) then
		return 99
	end
	local rarr2 = roots2_ptr as *poly.RealAlg
	if (_cmp_ra(&al, &rarr[0], &rarr2[0]) ~= 0) or (_cmp_ra(&al, &rarr[1], &rarr2[1]) ~= 0) then
		return 100
	end
	_free_roots(&al, roots2_ptr, roots2_len)

	// ra_fmt on rationals & irrationals.
	local s_sqrt2 = "(root-obj (+ (* 1.0 (^ x 2)) (- 2.0)) 2)"
	local s_negsqrt2 = "(root-obj (+ (* 1.0 (^ x 2)) (- 2.0)) 1)"
	local s_rat32 = "(/ 3.0 2.0)"
	local s_rat2 = "2.0"
	local s_ratneg12 = "(/ (- 1.0) 2.0)"
	if not _fmt_ra_is(&al, &rarr[1], &s_sqrt2[0], 40) then
		return 101
	end
	if not _fmt_ra_is(&al, &rarr[0], &s_negsqrt2[0], 40) then
		return 102
	end
	if not _ra_fmt_rat_is(&al, 3, 2, &s_rat32[0], 11) then
		return 103
	end
	if not _ra_fmt_rat_is(&al, 2, 1, &s_rat2[0], 3) then
		return 104
	end
	if not _ra_fmt_rat_is(&al, -1, 2, &s_ratneg12[0], 15) then
		return 105
	end
	local rq1: poly.RealAlg
	local rq2: poly.RealAlg
	poly.ra_init(&rq1)
	poly.ra_init(&rq2)
	if not br.br_set_i64(&al, &xv, -1, 2) then
		return 106
	end
	if not br.br_set_i64(&al, &ov, 1, 3) then
		return 107
	end
	if (not poly.ra_set_rat(&al, &rq1, &xv)) or (not poly.ra_set_rat(&al, &rq2, &ov)) then
		return 108
	end
	if _cmp_ra(&al, &rq1, &rq2) >= 0 then
		return 109
	end
	if _cmp_ra(&al, &rq2, &rq1) <= 0 then
		return 110
	end
	poly.ra_free(&al, &rq1)
	poly.ra_free(&al, &rq2)

	// ===== 5. Exact sign evaluation at irrational sqrt(2) =====
	if not _up_build(&al, &p1, &cs_q1[0], 2) then
		return 120
	end
	if not _up_build(&al, &p3, &cs_q2[0], 2) then
		return 121
	end
	if _sign_at(&al, &p2, &rarr[1]) ~= 0 then
		return 122
	end
	if _sign_at(&al, &p1, &rarr[1]) ~= 1 then
		return 123
	end
	if _sign_at(&al, &p3, &rarr[1]) ~= -1 then
		return 124
	end
	if _sign_at(&al, &p1, &rarr[0]) ~= -1 then
		return 125
	end
	_free_roots(&al, roots_ptr, roots_len)

	// ===== 6. Cubic x^3 - 3x + 1: 3 distinct irrational roots strictly ordered =====
	if not _up_build(&al, &p1, &cs_cub[0], 4) then
		return 130
	end
	local c_ptr: *u8 = 0 as *u8
	local c_len: u32 = 0
	local c_cap: u32 = 0
	if not poly.sturm_isolate_roots(&al, &p1, &c_ptr, &c_len, &c_cap) then
		return 131
	end
	if (c_len ~= 3) or ((c_ptr as u64) == 0) then
		return 132
	end
	local carr = c_ptr as *poly.RealAlg
	if (carr[0].is_rat ~= 0) or (carr[1].is_rat ~= 0) or (carr[2].is_rat ~= 0) then
		return 133
	end
	if (carr[0].root_idx ~= 1) or (carr[1].root_idx ~= 2) or (carr[2].root_idx ~= 3) then
		return 1330
	end
	if (_cmp_ra(&al, &carr[0], &carr[1]) ~= -1) or (_cmp_ra(&al, &carr[1], &carr[2]) ~= -1) or (_cmp_ra(&al, &carr[0], &carr[2]) ~= -1) then
		return 134
	end
	if (_ra_cmp_rat(&al, &carr[0], -2, 1) <= 0) or (_ra_cmp_rat(&al, &carr[0], -1, 1) >= 0) then
		return 135
	end
	if (_ra_cmp_rat(&al, &carr[1], 0, 1) <= 0) or (_ra_cmp_rat(&al, &carr[1], 1, 1) >= 0) then
		return 136
	end
	if (_ra_cmp_rat(&al, &carr[2], 1, 1) <= 0) or (_ra_cmp_rat(&al, &carr[2], 2, 1) >= 0) then
		return 137
	end
	if (_sign_at(&al, &p1, &carr[0]) ~= 0) or (_sign_at(&al, &p1, &carr[1]) ~= 0) or (_sign_at(&al, &p1, &carr[2]) ~= 0) then
		return 138
	end
	_free_roots(&al, c_ptr, c_len)

	// ===== 7. Null guards & negative bounds =====
	if poly.up_copy(&al, 0 as *poly.UPoly, &px) then
		return 140
	end
	if poly.up_eval_rat(&al, &ov, 0 as *poly.UPoly, &xv) then
		return 141
	end
	local sgn, okn = poly.ra_eval_poly_sign(&al, &p1, 0 as *const poly.RealAlg)
	if okn then
		return 142
	end
	if poly.sturm_isolate_roots(&al, &p1, 0 as **u8, &c_len, &c_cap) then
		return 143
	end

	// ===== 8. Exact 0-byte SegAlloc leak check =====
	poly.up_free(&al, &px)
	poly.up_free(&al, &p1)
	poly.up_free(&al, &p2)
	poly.up_free(&al, &p3)
	poly.up_free(&al, &pq)
	poly.up_free(&al, &pr)
	br.br_free(&al, &xv)
	br.br_free(&al, &ov)
	br.br_free(&al, &tval)
	br.br_free(&al, &lo)
	br.br_free(&al, &hi)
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
import "std/math/poly.hydro" as poly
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
emit poly.text
emit poly.rodata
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

echo "ALL std/math/poly TESTS PASSED"
