#!/usr/bin/env bash
# tests/hydro/test_m3_codegen.sh — Milestone 3 CPU Codegen Correctness & Optimization Verification
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
DEFOG="${DEFOG:-$ROOT/defogger}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_hydro_m3.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Compile M3 Codegen Correctness & Perf Suite ==="
cat > "$TMP/m3.hydro" <<'EOF'
module_version 1, 0, 0

namespace math
	export const PI: f64 = 3.141592653589793
	export const HALF: f64 = 0.5
end

region text

// Leaf function for call-by-value aliasing test
export function add2(a: u64, b: u64): u64
	return a + b
end

// Leaf function with unused TY_VEC param (must NOT be inlined into scalar expr)
export function ignore_vec(v: f32x4): u64
	return 42
end

export function bump(p: *u64): u64
	p.* += 100
	return p.*
end

// Bug 1: namespaced float const RHS in binary op and comparison (no frame.e mismatch)
export function add_pi(x: f64): f64
	if x < math.PI then
		return x + math.PI
	end
	return x - math.HALF
end

// Bug 2: leaf inliner call-by-value aliasing
export function test_cbv_alias(): u64
	local x: u64 = 1
	return add2(x, bump(&x))
end

// Bug 4: defer with inline asm inside leaf function must not clobber promoted float locals
export function leaf_defer_asm(a: f64, b: f64): f64
	local acc: f64 = a + b
	if a > 0.0 then
		defer do
			asm portable (clobber(abi.volatile, flags)) [=[
				if_arch x86
					xorpd xmm2, xmm2
					xorpd xmm3, xmm3
				elseif_arch aarch64
					fmov d2, xzr
					fmov d3, xzr
				end
			]=]
		end
		acc = acc * 2.0
	end
	return acc + a
end

// Bug 5: unused TY_VEC param with side effects in args
export function side_f32(p: *u64, v: f32): f32
	p.* += 1
	return v
end

export function test_vec_param_side_effects(): u64
	local cnt: u64 = 0
	local r: u64 = ignore_vec(f32x4(
		side_f32(&cnt, 1.0),
		side_f32(&cnt, 2.0),
		side_f32(&cnt, 3.0),
		side_f32(&cnt, 4.0)
	))
	return r * 10 + cnt
end

// Bug 6: width-accurate u8/u16 variable & constant shifts
export function test_shifts(s8: u8, s16: u16, s32: u32): u64
	local a: u8 = 1
	local b: u8 = a << s8       // s8=9 => 1 << (9&7) = 2
	local c: u8 = a << 9        // const 9 => 1 << (9&7) = 2
	local d: u16 = 1
	local e: u16 = d << s16     // s16=17 => 1 << (17&15) = 2
	local f: u16 = d << 17      // const 17 => 1 << (17&15) = 2
	local g: u32 = 1
	local h: u32 = g << s32     // s32=33 => 1 << (33&31) = 2
	local k: u32 = g << 33      // const 33 => 1 << (33&31) = 2
	return (b as u64) + (c as u64) + (e as u64) + (f as u64) + (h as u64) + (k as u64)
end

// Bug 8: large local frame > 4095 bytes (must round cleanly to 4096 multiple on AArch64)
export function test_large_frame(v: u64): u64
	local big: [513]u64
	big[0] = v
	big[512] = v + 7
	return big[0] + big[512]
end

// Perf: Newton-Raphson & Horner polynomial FP spill elimination
export function test_fp_newton(x: f64): f64
	local y: f64 = 1.0
	for i in 0 ..< 8 do
		y = 0.5 * (y + x / y)
	end
	return y
end

// Perf: SIMD vec_expr zero-spill binary + NEON uminv equality
export function test_simd_ops(a: f32x4, b: f32x4): u64
	local c: f32x4 = (a + b) * f32x4(2.0, 2.0, 2.0, 2.0)
	local d: f32x4 = min(c, max(a, b))
	local eq: bool = (d == d)
	if eq then
		return (dot(a, b) as u64) + 1
	end
	return 0
end

// Perf: Constant folding + constant-bound for loop
export function test_const_fold_and_for(x: u64): u64
	local acc: u64 = (9 * 3) + (100 - 40) + (x & 0xff)
	for i in 0 ..< 10 do
		acc += i
	end
	return acc
end

// Bug 3: asm portable input calling wide-clobbering function
export function wide_helper(x: u64): u64
	local acc: u64 = x
	for i in 0 ..< 3 do
		acc = add2(acc, i)
	end
	return acc
end

export function test_asm_portable_in_call(x: u64): u64
	local out_v: u64 = 0
	asm portable (in(v = wide_helper(x) @ abi.t0), out(r = out_v @ abi.t0), clobber(flags)) [=[
		r += 1
	]=]
	return out_v
end

export function hydro_main(): u64
	// 1. CBV aliasing: 1 + 101 == 102 (NOT 202!)
	if test_cbv_alias() ~= 102 then return 1 end
	// 2. Namespaced float const: 1.0 + PI > 4.0
	if add_pi(1.0) < 4.14 or add_pi(1.0) > 4.15 then return 2 end
	if add_pi(5.0) < 4.49 or add_pi(5.0) > 4.51 then return 3 end
	// 3. Leaf defer asm must preserve promoted float locals: (3 + 4)*2 + 3 == 17.0
	local df: f64 = leaf_defer_asm(3.0, 4.0)
	if df < 16.99 or df > 17.01 then return 4 end
	// 4. TY_VEC param side effects: 42*10 + 4 == 424
	if test_vec_param_side_effects() ~= 424 then return 5 end
	// 5. Width-accurate shifts: 2*6 == 12
	if test_shifts(9, 17, 33) ~= 12 then return 6 end
	// 6. Large stack frame > 4095B: 10 + 17 == 27
	if test_large_frame(10) ~= 27 then return 7 end
	// 7. Newton sqrt(16.0) == 4.0
	local sq: f64 = test_fp_newton(16.0)
	if sq < 3.9999 or sq > 4.0001 then return 8 end
	// 8. SIMD dot((1,2,3,4),(2,3,4,5)) == 2+6+12+20 == 40 -> 41
	local sv: u64 = test_simd_ops(f32x4(1.0, 2.0, 3.0, 4.0), f32x4(2.0, 3.0, 4.0, 5.0))
	if sv ~= 41 then return 9 end
	// 9. Const fold + for: 27 + 60 + 5 + 45 == 137
	if test_const_fold_and_for(0x105) ~= 137 then return 10 end
	// 10. asm portable input calling wide_helper(10): (10+0+1+2)+1 == 14
	if test_asm_portable_in_call(10) ~= 14 then return 11 end
	return 42
end
end
EOF

"$HYDRO" compile --reproducible "$TMP/m3.hydro" -o "$TMP/m3.asm"

echo "=== 2. Verify 6-ABI Strict Contracts & Inspect Codegen Quality ==="
"$SAP" check --check-unemitted --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 --contracts "$TMP/m3.asm" >/dev/null
echo "  PASS: m3.asm passes strict contracts on ALL 6 ABIs!"

python3 - "$TMP/m3.asm" <<'PY'
import re, sys
asm = open(sys.argv[1]).read()
def get_fn(name):
    m = re.search(rf"^{name}:\n(.*?)(?=\n[a-zA-Z_][a-zA-Z0-9_]*:\n|\n// @hydro-provenance)", asm, re.S | re.M)
    assert m, f"missing {name}"
    return m.group(1)

f_newt = get_fn("test_fp_newton")
assert "frame.e0" not in f_newt, f"test_fp_newton still spills to frame.e0:\n{f_newt}"
f_for = get_fn("test_const_fold_and_for")
assert "t0 &= 255" in f_for or "&= 255" in f_for, f"missing immediate &= 255:\n{f_for}"
assert "87" in f_for, f"missing constant fold 27+60=87:\n{f_for}"
assert "frame.e0" not in f_for, f"constant-bound for loop still spills:\n{f_for}"
f_simd = get_fn("test_simd_ops")
assert "uminv" in f_simd, f"missing NEON uminv in test_simd_ops:\n{f_simd}"
print("  PASS: zero-spill FP Newton, const fold (87), imm &= 255, zero-spill const-for, NEON uminv verified!")
PY

echo "=== 3. Dual-Arch Native x86-64 & QEMU AArch64 Execution + Defogger -g Live Proof ==="
cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "$TMP/m3.asm" as prog

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_end, mem_end=_mem_end)

align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke prog.hydro_main
		a0 := r0
		sys_trap sys.SYS_EXIT
	end

emit prog.text
_end:
align 4096
_mem_end:
EOF

"$SAP" build --target sysv_x64 -g "$TMP/m3_x64.defogger" "$TMP/harness.asm" -o "$TMP/m3_x64"
"$SAP" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/m3_a64"
chmod +x "$TMP/m3_x64" "$TMP/m3_a64"

set +e
run_x64 "$TMP/m3_x64"; RC_X64=$?
run_a64 "$TMP/m3_a64"; RC_A64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: m3_x64 exited $RC_X64 (expected 42)" >&2; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: m3_a64 exited $RC_A64 (expected 42)" >&2; exit 1; }
echo "  PASS: m3_x64 (NATIVE) == 42 and m3_a64 (QEMU) == 42"

# Verify pin whitespace parsing + TY_FN @hydro-local nospace
cat > "$TMP/pin_ws.hydro" <<'EOF'
pin rt: u64 @ sysv_x64: rbx, aapcs64: x19, win64_x64: rbx, win64_a64: x19, darwin_x64: rbx, darwin_a64: x19
region text
	export function use_pin_and_fn(cb: function(u64, u64): u64, x: u64): u64
		local a: u64 = rt + x
		local b: u64 = a + 1
		local c: u64 = b + 2
		return cb(a, c)
	end
end
EOF
"$HYDRO" compile "$TMP/pin_ws.hydro" -o "$TMP/pin_ws.asm"
"$SAP" check --check-unemitted --target sysv_x64,aapcs64 --contracts "$TMP/pin_ws.asm" >/dev/null
grep -q "function(u64,u64):u64" "$TMP/pin_ws.asm" || { echo "FAIL: TY_FN @hydro-local still has spaces" >&2; exit 1; }
echo "  PASS: pin whitespace parsing & TY_FN nospace @hydro-local verified!"

# Defogger live sidecar & contract check
if [ -x "$DEFOG" ]; then
	"$DEFOG" -g "$TMP/m3_x64.defogger" -e "info contract prog.test_fp_newton" -e "quit" 2>&1 | grep -qi "test_fp_newton"
	echo "  PASS: Defogger -g sidecar verified prog.test_fp_newton contract!"
fi

echo "=== ALL MILESTONE 3 CODEGEN TESTS PASSED ==="
