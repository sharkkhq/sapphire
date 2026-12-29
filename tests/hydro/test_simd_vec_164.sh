#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

KY="$ROOT/sapphire"
HYDRO="$ROOT/hydro"
TMP="$(mktemp -d /tmp/opencode/hydro_simd_164.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/simd_vec.hydro" << 'EOF'
type Vec3 = f32x3

export struct PondParams
	pitch_px: u32
	pos: f32x3
	phase: f32
end

const assert(sizeof(f32x2) == 8)
const assert(sizeof(f32x3) == 12)
const assert(sizeof(f32x4) == 16)
const assert(sizeof(i32x2) == 8)
const assert(sizeof(i32x3) == 12)
const assert(sizeof(i32x4) == 16)
const assert(sizeof(u32x2) == 8)
const assert(sizeof(u32x3) == 12)
const assert(sizeof(u32x4) == 16)
const assert(alignof(f32x2) == 4)
const assert(alignof(f32x3) == 4)
const assert(alignof(f32x4) == 4)
const assert(alignof(i32x4) == 4)
const assert(alignof(u32x4) == 4)
const assert(offsetof(PondParams, pitch_px) == 0)
const assert(offsetof(PondParams, pos) == 4)
const assert(offsetof(PondParams, phase) == 16)
const assert(sizeof(PondParams) == 20)
const assert(alignof(PondParams) == 4)

region text
	export function add_f4(a: f32x4, b: f32x4): f32x4
		return a + b
	end

	export function mul_f3(a: f32x3, b: f32x3): f32x3
		return a * b
	end

	export function mix_f2(a: f32x2, b: f32x2): (f32x2, u64)
		return a + b, 99
	end

	export function sum6_mix(k: u64, a: f32x2, b: f32x3, c: f32x4, d: i32x3, e: u32x4): u64
		local s1: f32 = a.x + a.y + b.x + b.y + b.z + c.x + c.y + c.z + c.w
		local s2: i32 = d.x + d.y + d.z
		local s3: u32 = e.x + e.y + e.z + e.w
		return k + (s1 as u64) + (s2 as u64) + (s3 as u64)
	end

	export function read_const_swz(p: *const f32x4): f32x3
		return p.bgr
	end

	export function bump_ptr_swz(p: *f32x4)
		p.xy += f32x2(10.0, 20.0)
		p.w *= 2.0
	end

	// Regression #3: unused f32x3 param must not clobber promoted hot f32 locals
	export function unused_vec_param(unused: f32x3, a: f32, b: f32, c: f32): f32
		local x: f32 = a + b
		local y: f32 = b + c
		local z: f32 = x * y
		local w: f32 = z + a + b + c
		return x + y + z + w
	end

	// Regression #4: standalone single-lane swizzle compound assignment (0 vector spills)
	export function scale_w_only(p: *f32x4)
		p.w *= 2.0
	end

	// Regression #5: return p[i] on *const f32x4
	export function load_vec_idx(p: *const f32x4, i: usize): f32x4
		return p[i]
	end

	export function ret_one(): usize
		return 1
	end

	// Regression #1: f(x4, g(w4)) where g takes a vector and returns scalar
	export function sum_f4_scalar(w: f32x4): f32
		return w.x + w.y + w.z + w.w
	end

	export function scale_f4_by_arg(x: f32x4, s: f32): f32x4
		return x * s
	end

	// Regression #7: side-effecting helper for NK_EXPR_STMT vector ctor
	export function bump_cnt(p: *u64): f32
		p.* += 1
		return 1.0
	end

	export function test_all(): u64
		// 1. Constructors: splat, component, flattening, type alias
		local s4: f32x4 = f32x4(2.5)
		if s4.x ~= 2.5 or s4.y ~= 2.5 or s4.z ~= 2.5 or s4.w ~= 2.5 then return 1 end

		local rgb: Vec3 = Vec3(1.0, 2.0, 3.0)
		local rgba: f32x4 = f32x4(rgb, 4.0)
		if rgba ~= f32x4(1.0, 2.0, 3.0, 4.0) then return 2 end

		local ab: f32x4 = f32x4(rgba.xy, rgba.wz)
		if ab ~= f32x4(1.0, 2.0, 4.0, 3.0) then return 3 end

		local i3: i32x3 = i32x3(i32x2(10, -20), 30)
		if i3.x ~= 10 or i3.y ~= -20 or i3.z ~= 30 then return 4 end

		// 2. Float elementwise ops + scalar broadcast + unary -
		local a4: f32x4 = f32x4(2.0, 4.0, 6.0, 8.0)
		local b4: f32x4 = f32x4(1.0, 2.0, 3.0, 4.0)
		if (a4 + b4) ~= f32x4(3.0, 6.0, 9.0, 12.0) then return 5 end
		if (a4 - b4) ~= f32x4(1.0, 2.0, 3.0, 4.0) then return 6 end
		if (a4 * b4) ~= f32x4(2.0, 8.0, 18.0, 32.0) then return 7 end
		if (a4 / b4) ~= f32x4(2.0, 2.0, 2.0, 2.0) then return 8 end
		if (b4 * 2.0) ~= a4 then return 9 end
		if (2.0 * b4) ~= a4 then return 10 end
		if (-b4) ~= f32x4(-1.0, -2.0, -3.0, -4.0) then return 11 end

		// 3. Integer elementwise ops (i32x4 & u32x4), unary ~, non-trapping div
		local ia: i32x4 = i32x4(100, -100, -2147483648, 7)
		local ib: i32x4 = i32x4(10, 4, -1, 0)
		local idiv: i32x4 = ia / ib
		if idiv.x ~= 10 or idiv.y ~= -25 or idiv.z ~= -2147483648 or idiv.w ~= 0 then return 12 end

		local imul: i32x4 = i32x4(3, -4, 5, -6) * i32x4(7, 8, -9, -10)
		if imul ~= i32x4(21, -32, -45, 60) then return 13 end

		local unot: u32x2 = ~u32x2(0, 0xffff0000)
		if unot.x ~= 0xffffffff or unot.y ~= 0x0000ffff then return 14 end

		local udiv: u32x3 = u32x3(100, 50, 7) / u32x3(10, 0, 2)
		if udiv.x ~= 10 or udiv.y ~= 0 or udiv.z ~= 3 then return 15 end

		// 4. Builtins: dot, min, max, clamp
		local df: f32 = dot(f32x3(1.0, 2.0, 3.0), f32x3(4.0, 5.0, 6.0))
		if df ~= 32.0 then return 16 end
		local df4: f32 = dot(f32x4(1.0, 2.0, 3.0, 4.0), f32x4(2.0, 3.0, 4.0, 5.0))
		if df4 ~= 40.0 then return 17 end
		local di: i32 = dot(i32x3(2, -3, 4), i32x3(5, 6, -7))
		if di ~= -36 then return 18 end
		local du: u32 = dot(u32x2(3, 4), u32x2(5, 6))
		if du ~= 39 then return 19 end

		local fmn: f32x4 = min(f32x4(1.0, 5.0, -2.0, 4.0), f32x4(3.0, 2.0, -1.0, 4.0))
		if fmn ~= f32x4(1.0, 2.0, -2.0, 4.0) then return 20 end
		local fmx: f32x4 = max(f32x4(1.0, 5.0, -2.0, 4.0), f32x4(3.0, 2.0, -1.0, 4.0))
		if fmx ~= f32x4(3.0, 5.0, -1.0, 4.0) then return 21 end

		local imn: i32x4 = min(i32x4(-5, 10, -100, 0), i32x4(5, -10, -50, 1))
		if imn ~= i32x4(-5, -10, -100, 0) then return 22 end
		local imx: i32x4 = max(i32x4(-5, 10, -100, 0), i32x4(5, -10, -50, 1))
		if imx ~= i32x4(5, 10, -50, 1) then return 23 end

		// Unsigned min/max across 0x80000000 boundary!
		local umn: u32x2 = min(u32x2(0x80000001, 5), u32x2(10, 0xffffffff))
		if umn.x ~= 10 or umn.y ~= 5 then return 24 end
		local umx: u32x2 = max(u32x2(0x80000001, 5), u32x2(10, 0xffffffff))
		if umx.x ~= 0x80000001 or umx.y ~= 0xffffffff then return 25 end

		local cl: f32x4 = clamp(f32x4(-2.0, 0.5, 3.0, 1.0), 0.0, 1.0)
		if cl ~= f32x4(0.0, 0.5, 1.0, 1.0) then return 26 end
		local cli: i32x3 = clamp(i32x3(-10, 5, 20), i32x3(0, 0, 0), i32x3(10, 10, 10))
		if cli ~= i32x3(0, 5, 10) then return 27 end

		// 5. Swizzles (including '0'/'1' const lanes) & mutable swizzle lvalues
		local sw1: f32x4 = rgb.rgb1
		if sw1 ~= f32x4(1.0, 2.0, 3.0, 1.0) then return 28 end
		local sw2: f32x3 = rgb.x0z
		if sw2 ~= f32x3(1.0, 0.0, 3.0) then return 29 end
		local sw3: i32x4 = i3.x1y0
		if sw3 ~= i32x4(10, 1, -20, 0) then return 30 end

		local mv: f32x4 = f32x4(1.0, 2.0, 3.0, 4.0)
		mv.x = 10.0
		mv.zw = f32x2(30.0, 40.0)
		mv.zy -= f32x2(5.0, 1.0)
		if mv ~= f32x4(10.0, 1.0, 25.0, 40.0) then return 31 end

		// Pointer auto-deref swizzle read & write
		local bgr: f32x3 = read_const_swz(&mv)
		if bgr ~= f32x3(25.0, 1.0, 10.0) then return 32 end
		bump_ptr_swz(&mv)
		if mv ~= f32x4(20.0, 21.0, 25.0, 80.0) then return 33 end

		// 6. Struct layout & *x3 non-overwrite of adjacent field
		local pond: PondParams = { pitch_px = 640, pos = f32x3(1.0, 2.0, 3.0), phase = 7.5 }
		pond.pos = f32x3(4.0, 5.0, 6.0)
		pond.pos.z += 10.0
		if pond.pitch_px ~= 640 or pond.phase ~= 7.5 then return 34 end
		if pond.pos ~= f32x3(4.0, 5.0, 16.0) then return 35 end

		// 7. Calling convention: nested calls, 2-value *x2 return, 6-arg mixed vector call
		local nc: f32x4 = add_f4(add_f4(a4, b4), f32x4(1.0))
		if nc ~= f32x4(4.0, 7.0, 10.0, 13.0) then return 36 end
		local m3: f32x3 = mul_f3(f32x3(2.0, 3.0, 4.0), f32x3(5.0, 6.0, 7.0))
		if m3 ~= f32x3(10.0, 18.0, 28.0) then return 37 end

		local m2, tag = mix_f2(f32x2(1.0, 2.0), f32x2(3.0, 4.0))
		if m2 ~= f32x2(4.0, 6.0) or tag ~= 99 then return 38 end

		local s6: u64 = sum6_mix(
			100,
			f32x2(1.0, 2.0),
			f32x3(3.0, 4.0, 5.0),
			f32x4(6.0, 7.0, 8.0, 9.0),
			i32x3(10, 20, 30),
			u32x4(1, 2, 3, 4)
		)
		// 100 + (1+2+3+4+5+6+7+8+9=45) + 60 + 10 = 215
		if s6 ~= 215 then return 39 end

		// 8. Audit regressions (#1..#7)
		// #1: vdepth propagation through expr: n * (2.0 * dot(a, b)), f(x4, g(w4)), f32x4(1.0, (u+w).x, ...), (u.x0y1).z
		local r1: f32x4 = a4 * (2.0 * dot(f32x2(1.0, 2.0), f32x2(3.0, 4.0)))
		// dot = 11.0, 2*11 = 22.0 -> (44, 88, 132, 176)
		if r1 ~= f32x4(44.0, 88.0, 132.0, 176.0) then return 41 end

		local r2: f32x4 = scale_f4_by_arg(b4, sum_f4_scalar(a4))
		// sum(a4) = 20.0 -> (20, 40, 60, 80)
		if r2 ~= f32x4(20.0, 40.0, 60.0, 80.0) then return 43 end

		local r3: f32x4 = f32x4(1.0, (a4 + b4).x, (a4 - b4).y, (a4 * b4).z)
		if r3 ~= f32x4(1.0, 3.0, 2.0, 18.0) then return 44 end

		local r4: f32 = (a4.x0y1).z
		if r4 ~= 4.0 then return 45 end

		// #2: (-2.0) * v and (1.0 + 1.0) * v recursive untyped float concretization
		if ((-2.0) * b4) ~= f32x4(-2.0, -4.0, -6.0, -8.0) then return 46 end
		if ((1.0 + 1.0) * b4) ~= f32x4(2.0, 4.0, 6.0, 8.0) then return 47 end

		// #3: unused f32x3 param must not clobber hot f32 locals
		// x=3, y=5, z=15, w=21 -> 3+5+15+21 = 44.0
		if unused_vec_param(rgb, 1.0, 2.0, 3.0) ~= 44.0 then return 48 end

		// #4: standalone p.w *= 2.0 + integer single-lane bitwise/shift/div compound swizzle
		local sw_p: f32x4 = f32x4(1.0, 2.0, 3.0, 5.0)
		scale_w_only(&sw_p)
		if sw_p.w ~= 10.0 then return 49 end

		local uv: u32x4 = u32x4(8, 7, 6, 3)
		uv.x |= 2
		uv.y &= 3
		uv.z ^= 5
		uv.w <<= 2
		uv.x >>= 1
		if uv ~= u32x4(5, 3, 3, 12) then return 50 end

		local ivs: i32x2 = i32x2(-20, 15)
		ivs.x /= 2
		if ivs ~= i32x2(-10, 15) then return 51 end

		// #5: return p[i] + p[f() + g()].x = 99.0
		local arr: [3]f32x4
		arr[0] = f32x4(1.0, 2.0, 3.0, 4.0)
		arr[1] = f32x4(5.0, 6.0, 7.0, 8.0)
		arr[2] = f32x4(9.0, 10.0, 11.0, 12.0)
		local ld1: f32x4 = load_vec_idx(&arr[0], 1)
		if ld1 ~= f32x4(5.0, 6.0, 7.0, 8.0) then return 52 end
		arr[ret_one() + ret_one()].x = 99.0
		if arr[2].x ~= 99.0 or arr[2].y ~= 10.0 then return 53 end

		// #7: NK_EXPR_STMT with TY_VEC expression evaluates all 4 side effects
		local cnt: u64 = 0
		f32x4(bump_cnt(&cnt), bump_cnt(&cnt), bump_cnt(&cnt), bump_cnt(&cnt))
		if cnt ~= 4 then return 54 end

		// Compound equality in boolean expression
		if a4 == f32x4(2.0, 4.0, 6.0, 8.0) and a4 ~= b4 then
			return 42
		end
		return 40
	end
end
EOF

echo "=== 1. Compile & 6-ABI Contract Proofs ==="
"$HYDRO" check "$TMP/simd_vec.hydro"
"$HYDRO" compile --reproducible "$TMP/simd_vec.hydro" -o "$TMP/simd_vec.asm"

cat > "$TMP/chk_wrap.asm" << 'EOF'
import "simd_vec.asm" as m
emit m.text
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$KY" check --target "$abi" --contracts -I "$TMP" "$TMP/chk_wrap.asm" >/dev/null \
		|| { echo "FAIL: --contracts failed on $abi"; exit 1; }
done
echo "  PASS: 100% contracts PROVEN on all 6 ABIs"

echo "=== 2. Dual-Arch Runtime Execution (sysv_x64 native + aapcs64 QEMU) ==="
cat > "$TMP/host_wrap.asm" << 'EOF'
import "std/host_exe.asm" as host
import "simd_vec.asm" as m

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		tail_invoke m.test_all
	end

emit m.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

"$KY" build --target sysv_x64 -I "$TMP" "$TMP/host_wrap.asm" -o "$TMP/run_x64"
chmod +x "$TMP/run_x64"
set +e
"$TMP/run_x64"
rc=$?
set -e
if [ "$rc" -ne 42 ]; then
	echo "FAIL: sysv_x64 runtime returned $rc (expected 42)"
	exit 1
fi
echo "  PASS: sysv_x64 native runtime returned 42"

if command -v qemu-aarch64 >/dev/null 2>&1; then
	"$KY" build --target aapcs64 -I "$TMP" "$TMP/host_wrap.asm" -o "$TMP/run_a64"
	chmod +x "$TMP/run_a64"
	set +e
	qemu-aarch64 "$TMP/run_a64"
	rc=$?
	set -e
	if [ "$rc" -ne 42 ]; then
		echo "FAIL: aapcs64 QEMU runtime returned $rc (expected 42)"
		exit 1
	fi
	echo "  PASS: aapcs64 QEMU runtime returned 42"
fi

echo "=== 3. Negative Sema Checks ==="
check_neg() {
	local name="$1"
	local code="$2"
	printf "%s\n" "$code" > "$TMP/neg_${name}.hydro"
	if "$HYDRO" check "$TMP/neg_${name}.hydro" >/dev/null 2>&1; then
		echo "FAIL: negative test '$name' unexpectedly passed!"
		exit 1
	fi
}

check_neg "mixed_swizzle" 'region text
	function f(v: f32x4): f32x2
		return v.xg
	end
end'

check_neg "dup_lval" 'region text
	function f(v: f32x4)
		v.xx = f32x2(1.0, 2.0)
	end
end'

check_neg "const_lane_lval" 'region text
	function f(v: f32x4)
		v.x0 = f32x2(1.0, 2.0)
	end
end'

check_neg "oob_lane" 'region text
	function f(v: f32x3): f32
		return v.w
	end
end'

check_neg "const_ptr_swz_write" 'region text
	function f(p: *const f32x4)
		p.x = 1.0
	end
end'

check_neg "bitnot_f32x4" 'region text
	function f(v: f32x4): f32x4
		return ~v
	end
end'

check_neg "export_c_vec" 'region text
	export "c" function f(v: f32x4): u64
		return 0
	end
end'

check_neg "ret2_x3" 'region text
	function f(v: f32x3): (f32x3, u64)
		return v, 1
	end
end'

check_neg "ctor_bad_lanes" 'region text
	function f(): f32x4
		return f32x4(1.0, 2.0, 3.0)
	end
end'

check_neg "cast_to_vec" 'region text
	function f(x: u64): f32x4
		return x as f32x4
	end
end'

check_neg "cast_from_vec" 'region text
	function f(v: f32x4): u64
		return v as u64
	end
end'

check_neg "asm_vec_in" 'region text
	function f(v: f32x4): u64
		local r: u64 = 0
		asm portable (in(a0 = v), out(r0 = r)) [=[
			r0 := a0
		]=]
		return r
	end
end'

cat > "$TMP/bad_ffi.asm" << 'EOF'
// hydro: function bad_ret2(): (f32x3, u64)
EOF
cat > "$TMP/neg_ffi_ret2.hydro" << 'EOF'
import "bad_ffi.asm" as bf
region text
	function f(): u64
		local _, x = bf.bad_ret2()
		return x
	end
end
EOF
if "$HYDRO" check -I "$TMP" "$TMP/neg_ffi_ret2.hydro" >/dev/null 2>&1; then
	echo "FAIL: negative test 'ffi_ret2_x3' unexpectedly passed!"
	exit 1
fi

echo "  PASS: all 13 negative sema checks rejected"

echo "=== 3b. Cross-Module Implicit TY_VEC Copy Contract Proof (Regression #6) ==="
cat > "$TMP/pond_types.hydro" << 'EOF'
export struct PondParams
	pos: f32x4
	vel: f32x4
end
EOF
cat > "$TMP/imp_copy.hydro" << 'EOF'
import "pond_types.hydro" as sv

region text
	export function copy_pos(dst: *sv.PondParams, src: *const sv.PondParams)
		dst.pos = src.pos
	end
end
EOF
"$HYDRO" compile --reproducible -I "$TMP" "$TMP/imp_copy.hydro" -o "$TMP/imp_copy.asm"
cat > "$TMP/chk_imp_copy.asm" << 'EOF'
import "imp_copy.asm" as ic
emit ic.text
EOF
for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$KY" check --target "$abi" --contracts -I "$TMP" "$TMP/chk_imp_copy.asm" >/dev/null \
		|| { echo "FAIL: cross-module implicit TY_VEC copy failed --contracts on $abi"; exit 1; }
done
echo "  PASS: cross-module implicit TY_VEC copy PROVEN on all 6 ABIs"

echo "=== 4. Cross-Arch Determinism Check (hydro_x64 vs hydro_a64) ==="
if command -v qemu-aarch64 >/dev/null 2>&1; then
	"$KY" build --target aapcs64 "$ROOT/tools/hydro/hydro.asm" -o "$TMP/hydro_a64"
	chmod +x "$TMP/hydro_a64"
	qemu-aarch64 "$TMP/hydro_a64" compile --reproducible "$TMP/simd_vec.hydro" -o "$TMP/simd_vec_a64.asm"
	cmp "$TMP/simd_vec.asm" "$TMP/simd_vec_a64.asm" \
		|| { echo "FAIL: hydro_x64 and hydro_a64 emitted different .asm!"; exit 1; }
	echo "  PASS: hydro_x64 and hydro_a64 emitted byte-identical .asm"
fi

echo "PASS: test_simd_vec_164.sh"
