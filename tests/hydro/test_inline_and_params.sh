#!/usr/bin/env bash
# tests/hydro/test_inline_and_params.sh — Milestone U5 Unit 2:
#   - Contextual `inline function` / `export inline function` (4x budget, recursive fallback)
#   - Internal Hydro functions with 7..12 parameters (portable frame.xargs pack)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_hydro_inl_prm.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

[ "$X64_CAN_RUN" -eq 1 ] || { echo "FAIL: x86_64 runner unavailable" >&2; exit 1; }
[ "$A64_CAN_RUN" -eq 1 ] || { echo "FAIL: aarch64/qemu runner unavailable" >&2; exit 1; }

make_runner() {
	# make_runner <module.asm> <harness.asm> <target> <bin>
	local modasm="$1" harn="$2" target="$3" bin="$4"
	cat > "$harn" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "$modasm" as prog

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
	"$SAP" build --target "$target" "$harn" -o "$bin"
	chmod +x "$bin"
}

make_runner_with_mod() {
	# make_runner_with_mod <mod_alias> <mod.asm> <app.asm> <target> <bin>
	local mod_alias="$1" modasm="$2" appasm="$3" target="$4" bin="$5"
	local harn="$TMP/multi_h_${mod_alias}_${target}.asm"
	cat > "$harn" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "$modasm" as $mod_alias
import "$appasm" as prog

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

emit $mod_alias.text
emit prog.text
_end:
align 4096
_mem_end:
EOF
	"$SAP" build --target "$target" -I "$TMP" "$harn" -o "$bin"
	chmod +x "$bin"
}

echo "=== 1. Contextual inline function / export inline function / recursive fallback ==="
cat > "$TMP/inline_suite.hydro" <<'EOF'
module_version 1, 0, 0
region text

struct Box
	inline: u64
	value: u64
end

// `inline` remains usable as an ordinary function name (contextual keyword)
function inline(x: u64): u64
	return x + 2
end

inline function Box.mix(self: *const Box, a: u64, b: u64, c: u64, d: u64, e: u64): u64
	return self.inline + self.value + a + b + c + d + e
end

function local_named_inline(): u64
	local inline: u64 = 7
	return inline + 3
end

// Medium body (> default 48-node auto-inline budget, < explicit 192 budget)
inline function big(x: u64): u64
	local a: u64 = x + 1
	local b: u64 = x * 2
	local c: u64 = a ^ b
	if c > 100 then
		a += 3
		b += 5
		c = (a * 2) + (b * 3) + (x ^ 7)
		c += a
		c += b
		c += 11
		c += 13
		c += 17
		c += 19
		c += 23
		c += 29
	end
	return a + b + c
end

// Exported explicit-inline function: keeps standalone label AND inlines internally
export inline function exported_inl(x: u64): u64
	local t: u64 = x * 3
	if t > 10 then
		t += 4
		t += 5
		t += 6
		t += 7
		t += 8
		t += 9
		t += 10
		t += 11
		t += 12
		t += 13
		t += 14
		t += 15
		t += 16
		t += 17
		t += 18
		t += 19
		t += 20
		t += 21
		t += 22
		t += 23
	end
	return t + 1
end

// Recursive explicit-inline function must fall back to normal invoke safely
inline function fact(n: u64): u64
	if n <= 1 then
		return 1
	end
	return n * fact(n - 1)
end

export function hydro_main(): u64
	local inline_val: u64 = 40
	local via_fn: u64 = inline(inline_val)
	local s: Box = { inline = 7, value = 8 }
	local mixv: u64 = s:mix(1, 2, 3, 4, 5)
	local loc: u64 = local_named_inline()
	if via_fn ~= 42 then
		return 10
	end
	if s.inline ~= 7 then
		return 11
	end
	if s.value ~= 8 then
		return 12
	end
	if mixv ~= 30 then
		return 13
	end
	if loc ~= 10 then
		return 14
	end
	local r1: u64 = big(100)
	local r2: u64 = exported_inl(10)
	local r3: u64 = fact(5)
	if r1 ~= 1652 then
		return 15
	end
	if r2 ~= 301 then
		return 16
	end
	if r3 ~= 120 then
		return 17
	end
	return 42
end
end
EOF

"$HYDRO" compile --reproducible "$TMP/inline_suite.hydro" -o "$TMP/inline.asm"

# Control compile without the explicit `inline` modifiers: medium bodies must NOT auto-inline
sed -e 's/^inline function big/function big/' \
    -e 's/^export inline function exported_inl/export function exported_inl/' \
    "$TMP/inline_suite.hydro" > "$TMP/inline_ctrl.hydro"
"$HYDRO" compile --reproducible "$TMP/inline_ctrl.hydro" -o "$TMP/inline_ctrl.asm"
grep -q 'invoke big' "$TMP/inline_ctrl.asm" || { echo "FAIL: control big was unexpectedly auto-inlined" >&2; exit 1; }
grep -q 'invoke exported_inl' "$TMP/inline_ctrl.asm" || { echo "FAIL: control exported_inl was unexpectedly auto-inlined" >&2; exit 1; }

# Explicit inline functions: standalone labels exist, internal call sites have zero invoke
grep -q '^big:' "$TMP/inline.asm" || { echo "FAIL: missing standalone label big:" >&2; exit 1; }
grep -q '^exported_inl:' "$TMP/inline.asm" || { echo "FAIL: missing standalone label exported_inl:" >&2; exit 1; }
grep -q '^inline:' "$TMP/inline.asm" || { echo "FAIL: missing standalone label inline:" >&2; exit 1; }
grep -q '^Box__mix:' "$TMP/inline.asm" || { echo "FAIL: missing standalone label Box__mix:" >&2; exit 1; }
grep -q '^fact:' "$TMP/inline.asm" || { echo "FAIL: missing standalone label fact:" >&2; exit 1; }
if grep -q 'invoke big' "$TMP/inline.asm"; then echo "FAIL: big was not inlined" >&2; exit 1; fi
if grep -q 'invoke exported_inl' "$TMP/inline.asm"; then echo "FAIL: exported_inl was not inlined" >&2; exit 1; fi
if grep -q 'invoke Box__mix' "$TMP/inline.asm"; then echo "FAIL: Box__mix was not inlined" >&2; exit 1; fi
grep -q 'invoke fact' "$TMP/inline.asm" || { echo "FAIL: recursive inline fact did not fall back to invoke" >&2; exit 1; }
echo "  PASS: contextual inline names, explicit inline 4x budget, export standalone label, recursive fallback"

make_runner "$TMP/inline.asm" "$TMP/inline_h.asm" sysv_x64 "$TMP/inline_x64"
make_runner "$TMP/inline.asm" "$TMP/inline_h.asm" aapcs64 "$TMP/inline_a64"
set +e
run_x64 "$TMP/inline_x64"; RC_X64=$?
run_a64 "$TMP/inline_a64"; RC_A64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: inline_x64 exited $RC_X64 (expected 42)" >&2; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: inline_a64 exited $RC_A64 (expected 42)" >&2; exit 1; }
echo "  PASS: inline suite runtime exact on sysv_x64 and aapcs64 (both exit 42)"

echo "=== 2. Internal Hydro functions with 7..12 parameters ==="
cat > "$TMP/params_suite.hydro" <<'EOF'
module_version 1, 0, 0
region text

function f7(a: u64, b: i64, c: u32, d: bool, p: *u8, e: f64, g: i64): u64
	local sum: u64 = a
	sum += b as u64
	sum += c as u64
	if d then
		sum += 10
	end
	sum += p[0] as u64
	sum += (e * 4.0) as u64
	sum += g as u64
	return sum
end

function inner8(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, h: u64): u64
	return a * 1 + b * 2 + c * 3 + d * 4 + e * 5 + f * 6 + g * 7 + h * 8
end

function outer10(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, h: u64, i: u64, j: u64): u64
	return inner8(a, b, c, d, e, f, g, h) + i + j
end

function sum12(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, h: u64, i: u64, j: u64, k: u64, l: u64): u64
	return a + b + c + d + e + f + g + h + i + j + k + l
end

function mix10(a: u64, b: i64, c: i32, d: *u8, e: f64, flag: bool, g: u64, h: i64, i: u32, j: bool): u64
	local sum: u64 = a
	sum += b as u64
	sum += (c as i64) as u64
	sum += d[0] as u64
	sum += (e * 2.0) as u64
	if flag then
		sum += 100
	end
	sum += g
	sum += h as u64
	sum += i as u64
	if j then
		sum += 1000
	end
	return sum
end

function nested_caller(a: u64, b: u64): u64
	local buf: [1]u8
	buf[0] = 7
	// Nested 8-param call inside a 10-param call argument expression must not clobber pack
	return mix10(a, -3, -5, &buf[0], 1.5, true, inner8(1, 1, 1, 1, 1, 1, 1, 1), 9, 10, false) + b
end

function rec8(n: u64, a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64): u64
	if n == 0 then
		return a + b + c + d + e + f + g
	end
	return rec8(n - 1, a + 1, b + 2, c + 3, d + 4, e + 5, f + 6, g + 7)
end

export function hydro_main(): u64
	local buf: [2]u8
	buf[0] = 5
	buf[1] = 9
	if f7(10, -5, 7, true, &buf[0], 1.5, -3) ~= 30 then
		return 11
	end
	if sum12(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12) ~= 78 then
		return 12
	end
	if outer10(1, 1, 1, 1, 1, 1, 1, 1, 100, 200) ~= 336 then
		return 13
	end
	local m: u64 = mix10(11, -7, -13, &buf[0], 3.5, true, 17, -19, 23, true)
	if m ~= 1124 then
		return 14
	end
	if nested_caller(21, 30) ~= 208 then
		return 15
	end
	if rec8(4, 1, 1, 1, 1, 1, 1, 1) ~= 119 then
		return 16
	end
	return 42
end
end
EOF

"$HYDRO" compile --reproducible "$TMP/params_suite.hydro" -o "$TMP/params.asm"

echo "  Checking strict Sapphire contracts on 7..12 param suite (sysv_x64 + aapcs64)..."
CHK_OUT="$("$SAP" check --check-unemitted --target sysv_x64,aapcs64 --contracts "$TMP/params.asm" 2>&1)"
printf '%s\n' "$CHK_OUT" | grep -q '0 violated, 0 unproven, 0 findings' || {
	echo "FAIL: contract verification failed:" >&2
	printf '%s\n' "$CHK_OUT" >&2
	exit 1
}
[ "$(printf '%s\n' "$CHK_OUT" | grep -c '0 violated, 0 unproven, 0 findings')" -eq 2 ] || {
	echo "FAIL: expected contract summaries for both sysv_x64 and aapcs64:" >&2
	printf '%s\n' "$CHK_OUT" >&2
	exit 1
}
if printf '%s\n' "$CHK_OUT" | grep -q '\[VIOLATED\]\|\[UNPROVEN\]'; then
	echo "FAIL: found violated/unproven contract:" >&2
	printf '%s\n' "$CHK_OUT" >&2
	exit 1
fi
if printf '%s\n' "$CHK_OUT" | grep -q '0 proven,'; then
	echo "FAIL: contracts were not actually checked (0 proven):" >&2
	printf '%s\n' "$CHK_OUT" >&2
	exit 1
fi
echo "  PASS: sysv_x64 + aapcs64 contracts proven (0 violated, 0 unproven, 0 findings)"

make_runner "$TMP/params.asm" "$TMP/params_h.asm" sysv_x64 "$TMP/params_x64"
make_runner "$TMP/params.asm" "$TMP/params_h.asm" aapcs64 "$TMP/params_a64"
set +e
run_x64 "$TMP/params_x64"; RC_X64=$?
run_a64 "$TMP/params_a64"; RC_A64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: params_x64 exited $RC_X64 (expected 42)" >&2; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: params_a64 exited $RC_A64 (expected 42)" >&2; exit 1; }
echo "  PASS: 7/8/10/12-param suite runtime exact on sysv_x64 and aapcs64 (both exit 42)"

echo "=== 3. Negative Tests: C ABI / extern asm still capped at 6 parameters ==="
cat > "$TMP/neg_export_c.hydro" <<'EOF'
module_version 1, 0, 0
region text
export "c" function bad(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64): u64
	return a + b + c + d + e + f + g
end
end
EOF
cat > "$TMP/neg_extern_c.hydro" <<'EOF'
module_version 1, 0, 0
extern "c" function bad(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64): u64
region text
export function hydro_main(): u64
	return 0
end
end
EOF

set +e
OUT1="$("$HYDRO" check "$TMP/neg_export_c.hydro" 2>&1)"; RC1=$?
OUT2="$("$HYDRO" check "$TMP/neg_extern_c.hydro" 2>&1)"; RC2=$?
set -e
[ "$RC1" -ne 0 ] || { echo "FAIL: export c >6 params unexpectedly accepted" >&2; exit 1; }
[ "$RC2" -ne 0 ] || { echo "FAIL: extern c >6 params unexpectedly accepted" >&2; exit 1; }
printf '%s\n' "$OUT1" | grep -q 'exceeds maximum of 6 parameters' || { echo "FAIL: export c diagnostic missing: $OUT1" >&2; exit 1; }
printf '%s\n' "$OUT2" | grep -q 'exceeds maximum of 6 parameters' || { echo "FAIL: extern c diagnostic missing: $OUT2" >&2; exit 1; }
echo "  PASS: export \"c\" and extern \"c\" >6 params rejected with clear diagnostics"

echo "=== 4. Contextual noinline function / export noinline function & high-fan-in auto-inline cap ==="
cat > "$TMP/noinline_and_cap.hydro" <<'EOF'
module_version 1, 0, 0
region text

struct Rec
	noinline: u64
end

// `noinline` remains usable as an ordinary function/param/local/field identifier
function noinline(noinline: u64): u64
	local v: u64 = noinline + 5
	return v
end

// Trivial 1-line leaf marked `noinline`: must ALWAYS emit invoke (never INL_EXPR)
noinline function tiny_noinl(x: u64): u64
	return x + 1
end

// Exported trivial leaf marked `export noinline`: must ALWAYS emit invoke
export noinline function exp_noinl(x: u64): u64
	return x * 2
end

// Void leaf marked `noinline`: must ALWAYS emit invoke (never INL_STMTS)
noinline function bump_noinl(p: *u64, delta: u64)
	p[0] = p[0] + delta
end

// Ordinary small non-inline INL_EXPR helper: auto-inlines up to 32 sites per caller, then caps
function auto_inc(x: u64): u64
	return x + 1
end

// Ordinary small non-inline INL_STMTS void helper: auto-inlines up to 32 sites per caller, then caps
function auto_bump(p: *u64)
	p[0] = p[0] + 1
end

// Explicit `inline function` helper: honors generous budget even at 40+ call sites
inline function forced_inc(x: u64): u64
	return x + 1
end

function test_auto_expr_cap(x: u64): u64
	local acc: u64 = x
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	acc = auto_inc(acc)
	return acc
end

function test_auto_stmt_cap(p: *u64)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
	auto_bump(p)
end

function test_explicit_inline_40(x: u64): u64
	local acc: u64 = x
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	acc = forced_inc(acc)
	return acc
end

function local_named_noinline(): u64
	local noinline: u64 = 10
	return noinline + 5
end

export function hydro_main(): u64
	local r: Rec = { noinline = 3 }
	local a: u64 = noinline(10)
	if a ~= 15 then
		return 1
	end
	if local_named_noinline() ~= 15 then
		return 9
	end
	if r.noinline ~= 3 then
		return 2
	end
	local b: u64 = tiny_noinl(41)
	if b ~= 42 then
		return 3
	end
	local c: u64 = exp_noinl(21)
	if c ~= 42 then
		return 4
	end
	local cell: [1]u64
	cell[0] = 5
	bump_noinl(&cell[0], 7)
	if cell[0] ~= 12 then
		return 5
	end
	if test_auto_expr_cap(2) ~= 42 then
		return 6
	end
	cell[0] = 2
	test_auto_stmt_cap(&cell[0])
	if cell[0] ~= 42 then
		return 7
	end
	if test_explicit_inline_40(2) ~= 42 then
		return 8
	end
	return 42
end
end
EOF

"$HYDRO" compile --reproducible "$TMP/noinline_and_cap.hydro" -o "$TMP/noinline_and_cap.asm"

# Verify noinline functions ALWAYS emit invoke and keep standalone labels
grep -q '^tiny_noinl:' "$TMP/noinline_and_cap.asm" || { echo "FAIL: missing label tiny_noinl:" >&2; exit 1; }
grep -q '^exp_noinl:' "$TMP/noinline_and_cap.asm" || { echo "FAIL: missing label exp_noinl:" >&2; exit 1; }
grep -q '^bump_noinl:' "$TMP/noinline_and_cap.asm" || { echo "FAIL: missing label bump_noinl:" >&2; exit 1; }
grep -q '^noinline:' "$TMP/noinline_and_cap.asm" || { echo "FAIL: missing label noinline:" >&2; exit 1; }
grep -q 'invoke tiny_noinl' "$TMP/noinline_and_cap.asm" || { echo "FAIL: tiny_noinl was unexpectedly inlined" >&2; exit 1; }
grep -q 'invoke exp_noinl' "$TMP/noinline_and_cap.asm" || { echo "FAIL: exp_noinl was unexpectedly inlined" >&2; exit 1; }
grep -q 'invoke bump_noinl' "$TMP/noinline_and_cap.asm" || { echo "FAIL: bump_noinl was unexpectedly inlined" >&2; exit 1; }

# Verify high-fan-in auto-inlining cap: 40 calls -> 32 auto-inlined + 8 invoke
AUTO_EXPR_INV="$(grep -c 'invoke auto_inc' "$TMP/noinline_and_cap.asm" || true)"
AUTO_STMT_INV="$(grep -c 'invoke auto_bump' "$TMP/noinline_and_cap.asm" || true)"
FORCED_INV="$(grep -c 'invoke forced_inc' "$TMP/noinline_and_cap.asm" || true)"
[ "$AUTO_EXPR_INV" -eq 8 ] || { echo "FAIL: expected 8 invoke auto_inc (40 - 32 cap), got $AUTO_EXPR_INV" >&2; exit 1; }
[ "$AUTO_STMT_INV" -ge 8 ] || { echo "FAIL: expected >=8 invoke auto_bump (capped), got $AUTO_STMT_INV" >&2; exit 1; }
[ "$FORCED_INV" -eq 0 ] || { echo "FAIL: explicit inline forced_inc should inline all 40 sites, got $FORCED_INV invoke" >&2; exit 1; }
echo "  PASS: noinline always invokes, contextual identifier works, auto-inline capped (auto_inc=$AUTO_EXPR_INV, auto_bump=$AUTO_STMT_INV, forced_inc=$FORCED_INV)"

CHK_NOINL="$("$SAP" check --check-unemitted --target sysv_x64,aapcs64 --contracts "$TMP/noinline_and_cap.asm" 2>&1)"
[ "$(printf '%s\n' "$CHK_NOINL" | grep -c '0 violated, 0 unproven, 0 findings')" -eq 2 ] || {
	echo "FAIL: noinline_and_cap contract verification failed:" >&2
	printf '%s\n' "$CHK_NOINL" >&2
	exit 1
}

make_runner "$TMP/noinline_and_cap.asm" "$TMP/noinl_h.asm" sysv_x64 "$TMP/noinl_x64"
make_runner "$TMP/noinline_and_cap.asm" "$TMP/noinl_h.asm" aapcs64 "$TMP/noinl_a64"
set +e
run_x64 "$TMP/noinl_x64"; RC_X64=$?
run_a64 "$TMP/noinl_a64"; RC_A64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: noinl_x64 exited $RC_X64 (expected 42)" >&2; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: noinl_a64 exited $RC_A64 (expected 42)" >&2; exit 1; }
echo "  PASS: noinline & high-fan-in cap runtime exact on sysv_x64 and aapcs64 (both exit 42)"

echo "=== 5. Cross-module .hydro -> .asm -> .hydro import of 7-param export function ==="
cat > "$TMP/xmod_p7.hydro" <<'EOF'
module_version 1, 0, 0
region text
export function sum7(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64): u64
	return a + b + c + d + e + f + g
end
end
EOF
cat > "$TMP/xmod_p7_app.hydro" <<'EOF'
module_version 1, 0, 0
import "xmod_p7.asm" as dep
region text
export function hydro_main(): u64
	local r: u64 = dep.sum7(1, 2, 3, 4, 5, 6, 7)
	if r ~= 28 then
		return 1
	end
	return 42
end
end
EOF
"$HYDRO" compile --reproducible "$TMP/xmod_p7.hydro" -o "$TMP/xmod_p7.asm"
"$HYDRO" compile --reproducible -I "$TMP" "$TMP/xmod_p7_app.hydro" -o "$TMP/xmod_p7_app.asm"
grep -q '^// hydro: function sum7(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64): u64$' "$TMP/xmod_p7.asm" || {
	echo "FAIL: missing 7-param // hydro: annotation in generated .asm" >&2; exit 1;
}
grep -q 'invoke dep\.sum7' "$TMP/xmod_p7_app.asm" || {
	echo "FAIL: caller did not invoke imported 7-param function" >&2; exit 1;
}
CHK_P7="$("$SAP" check --check-unemitted --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/xmod_p7_app.asm" 2>&1)"
[ "$(printf '%s\n' "$CHK_P7" | grep -c '0 violated, 0 unproven, 0 findings')" -eq 2 ] || {
	echo "FAIL: imported 7-param contract verification failed:" >&2
	printf '%s\n' "$CHK_P7" >&2
	exit 1
}
make_runner_with_mod dep "$TMP/xmod_p7.asm" "$TMP/xmod_p7_app.asm" sysv_x64 "$TMP/p7_x64"
make_runner_with_mod dep "$TMP/xmod_p7.asm" "$TMP/xmod_p7_app.asm" aapcs64 "$TMP/p7_a64"
set +e
run_x64 "$TMP/p7_x64"; RC_X64=$?
run_a64 "$TMP/p7_a64"; RC_A64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: p7_x64 exited $RC_X64 (expected 42)" >&2; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: p7_a64 exited $RC_A64 (expected 42)" >&2; exit 1; }

# Negative: hand-written .asm `// hydro: function` with 7 params remains rejected
cat > "$TMP/hand_p7.asm" <<'EOF'
module_version 1, 0, 0
// hydro: function bad7(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64): u64
region text
export bad7
bad7:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
end
EOF
cat > "$TMP/hand_p7_app.hydro" <<'EOF'
import "hand_p7.asm" as h
region text
export function hydro_main(): u64
	return h.bad7(1, 2, 3, 4, 5, 6, 7)
end
end
EOF
set +e
OUT_P7NEG="$("$HYDRO" check -I "$TMP" "$TMP/hand_p7_app.hydro" 2>&1)"; RC_P7NEG=$?
set -e
[ "$RC_P7NEG" -ne 0 ] || { echo "FAIL: hand-written .asm 7-param annotation unexpectedly accepted" >&2; exit 1; }
printf '%s\n' "$OUT_P7NEG" | grep -q 'exceeds maximum of 6 parameters' || {
	echo "FAIL: hand-written .asm 7-param diagnostic missing: $OUT_P7NEG" >&2; exit 1;
}
echo "  PASS: Hydro-generated .asm 7-param import proven & executed on x64/a64; hand-written .asm 7-param still rejected"

echo "=== 6. Cross-module export inline function inlines from .hydro import ==="
cat > "$TMP/xmod_inline.hydro" <<'EOF'
module_version 1, 0, 0
region text
export inline function xinl(x: u64): u64
	local a: u64 = x + 1
	local b: u64 = x * 2
	local c: u64 = a ^ b
	if c > 100 then
		a += 3
		a += 5
		a += 7
		a += 11
		a += 13
		a += 17
		a += 19
		a += 23
		a += 29
		a += 31
		a += 37
		a += 41
		a += 43
		a += 47
		a += 53
		a += 59
		a += 61
		a += 67
		a += 71
		a += 73
	end
	return a + b + c
end
end
EOF
cat > "$TMP/xmod_inline_app.hydro" <<'EOF'
module_version 1, 0, 0
import "xmod_inline.hydro" as xi
region text
export function hydro_main(): u64
	local r: u64 = xi.xinl(10)
	if r ~= 62 then
		return 1
	end
	return 42
end
end
EOF
"$HYDRO" compile --reproducible -I "$TMP" "$TMP/xmod_inline_app.hydro" -o "$TMP/xmod_inline_app.asm"
if grep -q 'invoke .*xinl' "$TMP/xmod_inline_app.asm"; then
	echo "FAIL: cross-module export inline function was not inlined" >&2
	exit 1
fi
make_runner "$TMP/xmod_inline_app.asm" "$TMP/xmod_inline_h.asm" sysv_x64 "$TMP/xinl_x64"
make_runner "$TMP/xmod_inline_app.asm" "$TMP/xmod_inline_h.asm" aapcs64 "$TMP/xinl_a64"
set +e
run_x64 "$TMP/xinl_x64"; RC_X64=$?
run_a64 "$TMP/xinl_a64"; RC_A64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: xinl_x64 exited $RC_X64 (expected 42)" >&2; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: xinl_a64 exited $RC_A64 (expected 42)" >&2; exit 1; }
echo "  PASS: cross-module export inline function retained, inlined (0 invoke), executed on x64/a64"

echo "=== 7. Cross-module export noinline function stays out-of-line ==="
cat > "$TMP/xmod_noinline.hydro" <<'EOF'
module_version 1, 0, 0
region text
export noinline function xno(x: u64): u64
	return x + 1
end
end
EOF
cat > "$TMP/xmod_noinline_app.hydro" <<'EOF'
module_version 1, 0, 0
import "xmod_noinline.hydro" as xn
region text
export function hydro_main(): u64
	local r: u64 = xn.xno(41)
	if r ~= 42 then
		return 1
	end
	return 42
end
end
EOF
"$HYDRO" compile --reproducible -I "$TMP" "$TMP/xmod_noinline.hydro" -o "$TMP/xmod_noinline.asm"
"$HYDRO" compile --reproducible -I "$TMP" "$TMP/xmod_noinline_app.hydro" -o "$TMP/xmod_noinline_app.asm"
grep -q '^xno:' "$TMP/xmod_noinline.asm" || { echo "FAIL: missing out-of-line xno label" >&2; exit 1; }
grep -q 'invoke xn\.xno' "$TMP/xmod_noinline_app.asm" || {
	echo "FAIL: cross-module export noinline function was unexpectedly inlined" >&2; exit 1;
}
make_runner_with_mod xn "$TMP/xmod_noinline.asm" "$TMP/xmod_noinline_app.asm" sysv_x64 "$TMP/xno_x64"
make_runner_with_mod xn "$TMP/xmod_noinline.asm" "$TMP/xmod_noinline_app.asm" aapcs64 "$TMP/xno_a64"
set +e
run_x64 "$TMP/xno_x64"; RC_X64=$?
run_a64 "$TMP/xno_a64"; RC_A64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: xno_x64 exited $RC_X64 (expected 42)" >&2; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: xno_a64 exited $RC_A64 (expected 42)" >&2; exit 1; }
echo "  PASS: cross-module export noinline function invoked out-of-line and executed on x64/a64"

echo "=== 8. 8-param inline function (0 xargs/invoke) & call-free 8-param direct-arg (0 e-slots) + win64_x64 check ==="
cat > "$TMP/inl8_direct.hydro" <<'EOF'
module_version 1, 0, 0
region text
inline function inl_sum8(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, h: u64): u64
	local acc: u64 = a + b + c + d
	acc = acc + e + f + g + h
	return acc
end
noinline function direct_sum8(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, h: u64): u64
	return a + b + c + d + e + f + g + h
end
export function call_inl8(x: u64): u64
	return inl_sum8(x, 1, 2, 3, 4, 5, 6, 7)
end
export function call_direct8(x: u64): u64
	return direct_sum8(x, 1, 2, 3, 4, 5, 6, 7)
end
export function hydro_main(): u64
	local a: u64 = call_inl8(14)
	local b: u64 = call_direct8(14)
	if a ~= 42 then
		return 1
	end
	if b ~= 42 then
		return 2
	end
	return 42
end
end
EOF
"$HYDRO" compile --reproducible "$TMP/inl8_direct.hydro" -o "$TMP/inl8_direct.asm"
# call_inl8 must inline inl_sum8 with 0 invoke and 0 xargs
INL8_BLK="$(awk '/^call_inl8:/{f=1} /^call_direct8:/{f=0} f' "$TMP/inl8_direct.asm")"
if printf '%s\n' "$INL8_BLK" | grep -qE 'invoke inl_sum8|xargs'; then
	echo "FAIL: call_inl8 should inline 8-param inline function with 0 invoke and 0 xargs" >&2
	exit 1
fi
# call_direct8 must use 0 e-spill slots (locals(xargs: u64[3]) only)
DIR8_BLK="$(awk '/^call_direct8:/{f=1} /^hydro_main:/{f=0} f' "$TMP/inl8_direct.asm")"
if printf '%s\n' "$DIR8_BLK" | grep -q 'frame\.e0'; then
	echo "FAIL: call-free 8-param call_direct8 unexpectedly spilled to frame.e0" >&2
	exit 1
fi
CHK_W64="$("$SAP" check --check-unemitted --target sysv_x64,aapcs64,win64_x64 --contracts "$TMP/inl8_direct.asm" 2>&1)"
[ "$(printf '%s\n' "$CHK_W64" | grep -c '0 violated, 0 unproven, 0 findings')" -eq 3 ] || {
	echo "FAIL: inl8_direct 3-ABI (incl. win64_x64) contract check failed:" >&2
	printf '%s\n' "$CHK_W64" >&2
	exit 1
}
make_runner "$TMP/inl8_direct.asm" "$TMP/inl8_h.asm" sysv_x64 "$TMP/inl8_x64"
make_runner "$TMP/inl8_direct.asm" "$TMP/inl8_h.asm" aapcs64 "$TMP/inl8_a64"
set +e
run_x64 "$TMP/inl8_x64"; RC_X64=$?
run_a64 "$TMP/inl8_a64"; RC_A64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: inl8_x64 exited $RC_X64 (expected 42)" >&2; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: inl8_a64 exited $RC_A64 (expected 42)" >&2; exit 1; }
echo "  PASS: 8-param inline fn (0 invoke/xargs), 8-param direct-arg (0 e-slots), win64_x64 contract & x64/a64 runtime OK"

echo "=== ALL INLINE & PARAMS TESTS PASSED ==="
