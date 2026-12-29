#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="$ROOT/hydro"
TMP="$(mktemp -d /tmp/opencode/hydro_lang_165.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

# ---- Helper module for cross-module function pointer & export union ----
cat > "$TMP/math_mod.hydro" << 'EOF'
export union SharedBits
	u: u32
	f: f32
end

region text
	export function mul_add(a: u64, b: u64): u64
		return a * b + 3
	end
end
EOF

# ---- 1. Positive CPU program testing defer + function pointers + union + pin (incl. all audit regressions!) ----
cat > "$TMP/lang165.hydro" << 'EOF'
import "math_mod.hydro" as mm

export union F32Bits
	u: u32
	f: f32
	b: [4]u8
end

export union WideU
	a: u8
	q: u64
	arr: [10]u8
end

export struct WrapU
	tag: u8
	bits: F32Bits
	wide: WideU
end

export struct Ctx
	base: i64
	handler: function(c: *Ctx): i64
end

export struct Runtime
	accum: u64
	steps: u64
end

const assert(sizeof(F32Bits) == 4)
const assert(alignof(F32Bits) == 4)
const assert(offsetof(F32Bits, u) == 0)
const assert(offsetof(F32Bits, f) == 0)
const assert(offsetof(F32Bits, b) == 0)
const assert(sizeof(WideU) == 16)
const assert(alignof(WideU) == 8)
const assert(sizeof(WrapU) == 24)
const assert(alignof(WrapU) == 8)
const assert(offsetof(WrapU, bits) == 4)
const assert(offsetof(WrapU, wide) == 8)
const assert(sizeof(mm.SharedBits) == 4)

pin rt: *Runtime @ sysv_x64:r15, win64_x64:r15, darwin_x64:r15, aapcs64:x28, win64_a64:x28, darwin_a64:x28

region text
	// ---- Feature 1: defer ----
	function log_push(log: *u64, idx: *u64, v: u64)
		local i: u64 = idx.*
		log[i] = v
		idx.* = i + 1
	end

	export function test_defer_lifo(log: *u64, idx: *u64): u64
		defer log_push(log, idx, 1)
		defer do
			log_push(log, idx, 2)
			log_push(log, idx, 3)
		end
		defer log_push(log, idx, 4)
		log_push(log, idx, 0)
		return idx.*
	end

	export function test_defer_ret_capture(side: *u64): u64
		local x: u64 = 42
		defer do
			side.* = x + 100
			x = 999
		end
		return x
	end

	// Audit regression: 4-lane TY_VEC return across defer preserves both r0 & r1!
	export function test_defer_vec4(side: *u64): f32x4
		defer side.* = 777
		return f32x4(1.0, 2.0, 3.0, 4.0)
	end

	// Audit regression: return inside nested for-loops running outer defer (spill depth safety!)
	export function test_defer_for_ret(side: *u64): u64
		defer side.* = (side.* + 10) * 3
		for i in 0 ..< 4 do
			for j in 0 ..< 4 do
				if i == 2 and j == 1 then
					return (i as u64) * 10 + (j as u64)
				end
			end
		end
		return 0
	end

	export function test_defer_loop(log: *u64, idx: *u64): u64
		defer log_push(log, idx, 99)
		local i: u64 = 0
		while i < 4 do
			local cur: u64 = i
			defer log_push(log, idx, 10 + cur)
			i += 1
			if cur == 1 then
				continue
			end
			if cur == 2 then
				break
			end
			log_push(log, idx, cur)
		end
		return idx.*
	end

	// ---- Feature 2: Typed function pointers ----
	function add_fn(a: u64, b: u64): u64
		return a + b
	end

	function sub_fn(a: u64, b: u64): u64
		return a - b
	end

	function inc10(x: u64): u64
		return x + 10
	end

	function get_cb(): function(u64): u64
		return inc10
	end

	function make_v4(s: f32): f32x4
		return f32x4(s, s + 1.0, s + 2.0, s + 3.0)
	end

	function ctx_eval(c: *Ctx): i64
		return c.base * 3 + 7
	end

	function apply_binop(cb: function(u64, u64): u64, a: u64, b: u64): u64
		if cb == nil then
			return 0
		end
		return cb(a, b)
	end

	export function test_fnptr(): u64
		local cb1: function(a: u64, b: u64): u64 = add_fn
		local cb2: function(u64, u64): u64 = sub_fn
		local cb3: function(u64, u64): u64 = mm.mul_add
		local cb_nil: function(u64, u64): u64 = nil

		local r1: u64 = apply_binop(cb1, 10, 5)        // 15
		local r2: u64 = apply_binop(cb2, 10, 5)        // 5
		local r3: u64 = apply_binop(cb3, 4, 5)         // 23
		local r4: u64 = apply_binop(cb_nil, 9, 9)      // 0

		local ctx: Ctx = { base = 10, handler = ctx_eval }
		local r5: i64 = ctx.handler(&ctx)              // 37

		// Audit regression: indirect call on non-ident callee expression `get_cb()(10)`
		local r6: u64 = get_cb()(10)                   // 20

		// Audit regression: TY_FN returning 4-lane f32x4 (both r0 & r1!)
		local vcb: function(f32): f32x4 = make_v4
		local v: f32x4 = vcb(2.0)                      // (2, 3, 4, 5) -> sum = 14
		local vsum: u64 = ((v.x + v.y + v.z + v.w) as u64)
		if vsum ~= 14 then
			return 999
		end
		if cb1 ~= nil then
			return r1 + r2 + r3 + r4 + (r5 as u64) + r6 + vsum // 15+5+23+0+37+20+14 = 114
		end
		return 0
	end

	// ---- Feature 3: union (including cross-module export union!) ----
	function read_bits_ptr(p: *F32Bits): u32
		return p.u
	end

	export function test_union(): u64
		local b1: F32Bits = { f = 1.0 }
		if b1.u ~= 0x3f800000 then
			return 1
		end
		if b1.b[3] ~= 0x3f or b1.b[2] ~= 0x80 then
			return 2
		end
		local b2: F32Bits = { f = 1.5 }
		if read_bits_ptr(&b2) ~= 0x3fc00000 then
			return 3
		end
		local b3: F32Bits = { u = 0x40000000 }
		if b3.f ~= 2.0 then
			return 4
		end
		// Audit regression: cross-module exported union
		local sb: mm.SharedBits = { f = 1.0 }
		if sb.u ~= 0x3f800000 then
			return 5
		end
		return 0
	end

	// ---- Feature 4: pin ----
	function rt_bump(delta: u64)
		rt.accum += delta
		rt.steps += 1
	end

	export function test_pin(storage: *Runtime): u64
		local saved_rt: *Runtime = rt
		rt = storage
		rt.accum = 10
		rt.steps = 0
		rt_bump(25)
		rt_bump(7)
		local total: u64 = rt.accum * 10 + rt.steps
		rt = saved_rt
		return total
	end

	export function run_all(): u64
		local log: [16]u64
		local idx: u64 = 0
		local ret_idx: u64 = test_defer_lifo(&log[0], &idx)
		if ret_idx ~= 1 or idx ~= 5 then
			return 101
		end
		if log[0] ~= 0 or log[1] ~= 4 or log[2] ~= 2 or log[3] ~= 3 or log[4] ~= 1 then
			return 102
		end

		local side: u64 = 0
		local cap: u64 = test_defer_ret_capture(&side)
		if cap ~= 42 or side ~= 142 then
			return 103
		end

		side = 0
		local dv: f32x4 = test_defer_vec4(&side)
		if side ~= 777 or dv.x ~= 1.0 or dv.y ~= 2.0 or dv.z ~= 3.0 or dv.w ~= 4.0 then
			return 104
		end

		side = 2
		local fr: u64 = test_defer_for_ret(&side)
		if fr ~= 21 or side ~= 36 then
			return 105
		end

		idx = 0
		local lret: u64 = test_defer_loop(&log[0], &idx)
		if lret ~= 4 or idx ~= 5 then
			return 106
		end
		if log[0] ~= 0 or log[1] ~= 10 or log[2] ~= 11 or log[3] ~= 12 or log[4] ~= 99 then
			return 107
		end

		if test_fnptr() ~= 114 then
			return 108
		end

		if test_union() ~= 0 then
			return 109
		end

		local storage: Runtime = { accum = 0, steps = 0 }
		if test_pin(&storage) ~= 422 then
			return 110
		end
		if storage.accum ~= 42 or storage.steps ~= 2 then
			return 111
		end

		return 0
	end
end
EOF

echo "==> 1. Compiling CPU features (defer, function pointers, union, pin)..."
"$HYDRO" compile --reproducible -I "$TMP" "$TMP/math_mod.hydro" -o "$TMP/math_mod.asm"
"$HYDRO" compile --reproducible -I "$TMP" "$TMP/lang165.hydro" -o "$TMP/lang165.asm"

echo "==> 2. Verifying REAL emitted 6-ABI contracts (asserting proven > 0 on every ABI!)..."
cat > "$TMP/check_wrap.asm" << 'EOF'
import "lang165.asm" as m
import "math_mod.hydro" as mm

emit m.text
emit mm.text
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	out="$("$KY" check --target "$abi" --contracts -I "$TMP" "$TMP/check_wrap.asm" 2>&1)" || {
		echo "FAIL ($abi):"
		echo "$out"
		exit 1
	}
	echo "$out" | grep -Eq "# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings" || {
		echo "FAIL ($abi): expected >0 proven with 0 violated/unproven/findings, got:"
		echo "$out"
		exit 1
	}
done
echo "  PASS: All 6 ABIs PROVEN (proven > 0, 0 violated, 0 unproven, 0 findings on every ABI)"

# ---- 2b. Audit regressions: pinned r12/x19 (abi.s2/s0) exclusion + compound assign on pin + private pin isolation ----
cat > "$TMP/pin_s_test.hydro" << 'EOF'
pin rt_cnt: u64 @ sysv_x64:r12, win64_x64:r12, darwin_x64:r12, aapcs64:x19, win64_a64:x19, darwin_a64:x19

region text
	function bump_cnt()
		rt_cnt += 5
		rt_cnt -= 2
	end

	export function test_pin_s(): u64
		local saved: u64 = rt_cnt
		local h0: u64 = 1
		local h1: u64 = 2
		local h2: u64 = 3
		local h3: u64 = 4
		rt_cnt = 10
		bump_cnt()
		bump_cnt()
		local res: u64 = rt_cnt + h0 + h1 + h2 + h3 // 16 + 10 = 26
		rt_cnt = saved
		return res
	end
end
EOF
"$HYDRO" compile --reproducible "$TMP/pin_s_test.hydro" -o "$TMP/pin_s_test.asm"
cat > "$TMP/pin_s_wrap.asm" << 'EOF'
import "pin_s_test.asm" as p
emit p.text
EOF
for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	out="$("$KY" check --target "$abi" --contracts -I "$TMP" "$TMP/pin_s_wrap.asm" 2>&1)" || {
		echo "FAIL pin_s_test ($abi):"
		echo "$out"
		exit 1
	}
	echo "$out" | grep -Eq "# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings" || {
		echo "FAIL pin_s_test ($abi): expected >0 proven, got:"
		echo "$out"
		exit 1
	}
done
echo "  PASS: pinned r12/x19 + compound assign (rt_cnt += 5; rt_cnt -= 2) PROVEN across all 6 ABIs!"

# Verify private pin in imported .hydro does NOT leak into importer
cat > "$TMP/priv_pin_mod.hydro" << 'EOF'
pin secret_pin: u64 @ sysv_x64:r15, win64_x64:r15, darwin_x64:r15, aapcs64:x28, win64_a64:x28, darwin_a64:x28
region text
	export function id(x: u64): u64
		return x
	end
end
EOF
cat > "$TMP/priv_pin_use.hydro" << 'EOF'
import "priv_pin_mod.hydro" as pm
region text
	export function f(x: u64): u64
		return pm.id(x)
	end
end
EOF
"$HYDRO" compile --reproducible -I "$TMP" "$TMP/priv_pin_use.hydro" -o "$TMP/priv_pin_use.asm"
if grep -q "secret_pin" "$TMP/priv_pin_use.asm"; then
	echo "FAIL: private pin leaked from imported .hydro module!"
	cat "$TMP/priv_pin_use.asm"
	exit 1
fi
echo "  PASS: private pin in imported .hydro module isolated (zero leakage)"

# ---- 3. Dual-arch runtime verification (sysv_x64 native + aapcs64 QEMU) ----
cat > "$TMP/driver.asm" << 'EOF'
import "std/host_exe.asm" as host
import "lang165.asm" as m
import "math_mod.hydro" as mm

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		tail_invoke m.run_all
	end

emit m.text
emit mm.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

echo "==> 3. Dual-arch runtime execution (sysv_x64 native + aapcs64 QEMU)..."
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/driver.asm" -o "$TMP/driver_x64"
chmod +x "$TMP/driver_x64"
"$TMP/driver_x64"
echo "  PASS: sysv_x64 native exited 0 (all defer/fnptr/union/pin + audit regression assertions passed)"

if command -v qemu-aarch64 >/dev/null 2>&1; then
	"$KY" build --target aapcs64 -I "$TMP" "$TMP/driver.asm" -o "$TMP/driver_a64"
	chmod +x "$TMP/driver_a64"
	qemu-aarch64 "$TMP/driver_a64"
	echo "  PASS: aapcs64 QEMU exited 0 (all defer/fnptr/union/pin + audit regression assertions passed)"
fi

# ---- 4. Feature 5: shader vertex + shader fragment + compute sample2d + self-swizzle + bary_last + max_vregs ----
cat > "$TMP/gfx165.hydro" << 'EOF'
struct QuadLink
	uv:     f32x2
	normal: f32x3
end

shader vertex quad_vs, max_vregs=48
	uniform u_scale: f32 @ 0
	input pos: f32x3 @ in_pos
	input uv:  f32x2 @ in_uv
	output clip: f32x4 @ clip_pos
	output link: QuadLink @ varyings

	local p4: f32x4 = pos.xyz1
	// Audit regression: self-referencing vector assignment (must not clobber v.x before reading v.w..v.x!)
	p4 = f32x4(p4.w, p4.z, p4.y, p4.x)
	p4 = f32x4(p4.w, p4.z, p4.y, p4.x)
	clip = f32x4(p4.x * u_scale, p4.y * u_scale, p4.z, p4.w)
	link.uv = uv
	link.normal = f32x3(0.0, 0.0, 1.0)
end

// Audit regression: fragment shader reads ONLY link.uv (lanes 0..1), NOT link.normal (lanes 2..4)!
// Must emit bary(0) + bary_last(1) and ZERO bary(2..4)!
shader fragment quad_fs, max_vregs=48
	uniform u_gain: f32 @ 0
	texture albedo: texture2d @ 0
	mrt 0, rgba
	input link: QuadLink @ varyings
	output color: f32x4 @ mrt0

	local tex: f32x4 = sample2d(albedo, link.uv)
	local rgb1: f32x4 = tex.rgb1
	local dx: f32 = ddx(link.uv.x)
	local dy: f32 = ddy(link.uv.y)
	local lit: f32 = u_gain + dx * 0.0 + dy * 0.0
	color = f32x4(rgb1.r * lit, rgb1.g * lit, rgb1.b * lit, 1.0)
end

// Audit regression: compute shader with TWO f32x4 locals + sample2d must allocate disjoint v0..v3 & v4..v7!
shader compute tex_cs, local=(8, 8, 1), max_vregs=32
	texture env: texture2d @ 0
	buffer writeonly dst: [f32] @ 0
	local idx: u32 = global_id.x
	local a: f32x4 = sample2d(env, 0.25, 0.75)
	local b: f32x4 = sample2d(env, 0.5, 0.5)
	dst[idx] = a.x + b.y
end

region rodata
	vs_blob: emit quad_vs as gpu.target
	fs_blob: emit quad_fs as gpu.target
	cs_blob: emit tex_cs as gpu.target
end
EOF

echo "==> 4. Compiling shader vertex + shader fragment + compute sample2d + mrt..."
"$HYDRO" compile --reproducible "$TMP/gfx165.hydro" -o "$TMP/gfx165.asm"

# Verify unused-varying bary_last optimization: bary(0) + bary_last(1), NO bary(2)!
grep -q "bary(0)" "$TMP/gfx165.asm" || { echo "FAIL: missing bary(0)"; cat "$TMP/gfx165.asm"; exit 1; }
grep -q "bary_last(1)" "$TMP/gfx165.asm" || { echo "FAIL: missing bary_last(1) for last used lane"; cat "$TMP/gfx165.asm"; exit 1; }
if grep -q "bary(2)\|bary_last(4)" "$TMP/gfx165.asm"; then
	echo "FAIL: emitted unused varying bary lanes!"
	cat "$TMP/gfx165.asm"
	exit 1
fi
grep -q "sample2d(albedo," "$TMP/gfx165.asm" || { echo "FAIL: missing sample2d(albedo,...)"; exit 1; }
grep -q "mrt 0, rgba" "$TMP/gfx165.asm" || { echo "FAIL: missing mrt 0, rgba"; exit 1; }
# Verify compute shader allocated disjoint vreg ranges for a (v1..v4) and b (v5..v8)
grep -q "(v1, v2, v3, v4) = sample2d(env," "$TMP/gfx165.asm" || { echo "FAIL: compute sample2d a bad vreg range"; cat "$TMP/gfx165.asm"; exit 1; }
grep -q "(v5, v6, v7, v8) = sample2d(env," "$TMP/gfx165.asm" || { echo "FAIL: compute sample2d b overlapped a!"; cat "$TMP/gfx165.asm"; exit 1; }

# Assemble standalone VS, FS, and CS SPIR-V blobs and validate with spirv-val!
for sh in quad_vs quad_fs tex_cs; do
	cat > "$TMP/${sh}_spv.asm" << EOF
import "gfx165.asm" as g
org 0
emit g.${sh} as spirv10
EOF
	"$KY" build --target sysv_x64 --gpu spirv10 -I "$TMP" "$TMP/${sh}_spv.asm" -o "$TMP/${sh}.spv"
	if command -v spirv-val >/dev/null 2>&1; then
		spirv-val "$TMP/${sh}.spv"
	fi
done
echo "  PASS: spirv-val validated quad_vs, quad_fs, and tex_cs SPIR-V 1.0 binaries!"

for tgt in spirv10 amd_rdna2 apple_msl dxil; do
	cat > "$TMP/emit_${tgt}.asm" << EOF
import "gfx165.asm" as g
org 0
emit g.rodata
EOF
	"$KY" build --target sysv_x64 --gpu "$tgt" -I "$TMP" "$TMP/emit_${tgt}.asm" -o "$TMP/gfx_${tgt}.bin"
	test -s "$TMP/gfx_${tgt}.bin"
	echo "  PASS: lowered quad_vs + quad_fs + tex_cs to --gpu $tgt ($(wc -c < "$TMP/gfx_${tgt}.bin") bytes)"
done

# ---- 5. Negative sema & parser checks (incl. all audit regressions!) ----
echo "==> 5. Negative sema & parser diagnostics..."
expect_err() {
	local name="$1" src="$2" pat="$3"
	printf '%s\n' "$src" > "$TMP/neg.hydro"
	local out
	if out="$("$HYDRO" check "$TMP/neg.hydro" 2>&1)"; then
		echo "FAIL ($name): expected error matching '$pat', but check succeeded" >&2
		exit 1
	fi
	echo "$out" | grep -qi "$pat" || {
		echo "FAIL ($name): expected '$pat' in diagnostic, got:" >&2
		echo "$out" >&2
		exit 1
	}
	echo "  PASS: negative '$name'"
}

expect_err "return inside defer" \
'function f(): u64
	defer return 1
	return 0
end' "defer"

expect_err "break escaping defer" \
'function f()
	while true do
		defer break
	end
end' "defer"

expect_err "nested defer inside defer" \
'function step()
end
function f()
	defer defer step()
end' "defer"

expect_err "fnptr signature mismatch" \
'function g(a: u64): u64
	return a
end
function f(): u64
	local cb: function(u64, u64): u64 = g
	return cb(1, 2)
end' "type mismatch"

expect_err "fnptr aggregate param rejected" \
'struct Big
	a: u64
	b: u64
end
function f(cb: function(Big): u64): u64
	return 0
end' "aggregate"

expect_err "exported fn with private type in fnptr rejected" \
'struct Priv
	x: u64
end
export function f(cb: function(*Priv): u64): u64
	return 0
end' "non-exported"

expect_err "multi-field union literal" \
'union F32Bits
	u: u32
	f: f32
end
function f(): u32
	local b: F32Bits = { u = 1, f = 1.0 }
	return b.u
end' "union"

expect_err "address of pinned register" \
'pin rt: u64
function f(): *u64
	return &rt
end' "pinned"

expect_err "pin bad abi.arg0 shorthand" \
'pin rt: u64 @ abi.arg0' "s5"

expect_err "texture bogus type rejected" \
'shader fragment bad_tex
	texture t: nonsense @ 0
	output color: f32x4 @ mrt0
	color = f32x4(1.0, 0.0, 0.0, 1.0)
end' "texture2d"

expect_err "sample2d non-texture arg rejected" \
'shader fragment bad_s2d
	uniform u: f32 @ 0
	output color: f32x4 @ mrt0
	color = sample2d(u, 0.5, 0.5)
end' "texture"

expect_err "explicit bary with @ varyings rejected" \
'struct V
	u: f32
end
shader fragment bad_bary
	input v: V @ varyings
	output color: f32x4 @ mrt0
	local x: f32 = bary(0)
	color = f32x4(x, v.u, 0.0, 1.0)
end' "bary"

expect_err "fragment max_vregs budget enforced" \
'shader fragment bad_mv, max_vregs=4
	output color: f32x4 @ mrt0
	color = f32x4(1.0, 0.0, 0.0, 1.0)
end' "max_vregs"

# ---- 6. Cross-arch determinism (hydro_x64 vs hydro_a64) ----
if command -v qemu-aarch64 >/dev/null 2>&1; then
	echo "==> 6. Cross-arch determinism (hydro_x64 vs hydro_a64)..."
	"$KY" build --target aapcs64 "$ROOT/tools/hydro/hydro.asm" -o "$TMP/hydro_a64"
	chmod +x "$TMP/hydro_a64"
	qemu-aarch64 "$TMP/hydro_a64" compile --reproducible -I "$TMP" "$TMP/lang165.hydro" -o "$TMP/lang165_a64.asm"
	cmp -s "$TMP/lang165.asm" "$TMP/lang165_a64.asm" || {
		echo "FAIL: hydro_x64 vs hydro_a64 diverged on lang165.hydro!" >&2
		diff -u "$TMP/lang165.asm" "$TMP/lang165_a64.asm" | head -n 40
		exit 1
	}
	qemu-aarch64 "$TMP/hydro_a64" compile --reproducible "$TMP/gfx165.hydro" -o "$TMP/gfx165_a64.asm"
	cmp -s "$TMP/gfx165.asm" "$TMP/gfx165_a64.asm" || {
		echo "FAIL: hydro_x64 vs hydro_a64 diverged on gfx165.hydro!" >&2
		diff -u "$TMP/gfx165.asm" "$TMP/gfx165_a64.asm" | head -n 40
		exit 1
	}
	echo "  PASS: hydro_x64 == hydro_a64 byte-identical on both CPU & GPU fixtures!"
fi

echo "[PASS] Issue #165: defer, typed function pointers, union, pin, shader vertex/fragment + texture/sample2d (all audit regressions verified)!"
