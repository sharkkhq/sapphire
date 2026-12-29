#!/usr/bin/env bash
# tests/hydro/test_m6_inliner.sh — Milestone 6 Cross-Module Multi-Stmt, Void, Nested & Fast-Path+Cold-Call Inliner Suite
# Mirrors exact Chai VM hot paths: val_is_obj, val_obj_kind, val_as_i64, gc_root_push, cached str_hash,
# diamond imports, private slow-path calls, 5-arg Win64 cold calls, mutable params, caller defer isolation & Defogger proof.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
DEFOG="${DEFOG:-$ROOT/defogger}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_hydro_m6.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Create Multi-Module Chai-Style VM Fixture (core.hydro <- mid.hydro <- vm.hydro) ==="
cat > "$TMP/core.hydro" <<'EOF'
module_version 1, 0, 0

export const TAG_SHIFT: u64 = 48
export const TAG_INT: u64   = 0xfff9
export const TAG_OBJ: u64   = 0xfffe
export const PTR_MASK: u64  = 0x0000ffffffffffff

export struct ObjHdr
	kind: u32
	hash: u32
end

export enum ValTag: u32
	Int = 1
	Str = 7
end

export struct StrObj
	hdr:  ObjHdr
	len:  u64
	data: *const u8
end

export struct GcRt
	roots:     *u64
	root_len:  u64
	root_cap:  u64
	slow_hits: u64
end

region text

// Private depth-2 pure leaf helper (retained by M6A parser!)
function _val_is_obj(v: u64): bool
	return (v >> TAG_SHIFT) == TAG_OBJ
end

// Private slow-path function (NOT exported — must be qualified as core._gc_root_grow_slow!)
// Uses 5 arguments to stress Win64 NFLG_HAS_WIDE_CALL (`outargs 48`) propagation!
function _gc_root_grow_slow(rt: *GcRt, v: u64, tag_a: u64, tag_b: u64, tag_c: u64)
	rt.slow_hits += 1 + tag_a + tag_b + tag_c
	if rt.root_len < rt.root_cap then
		rt.roots[rt.root_len] = v
		rt.root_len += 1
	end
end

// Private loop slow path for string hashing (loop stays out-of-line!)
function _str_hash_slow(s: *StrObj): u32
	local h: u32 = 2166136261
	local i: u64 = 0
	while i < s.len do
		local b: u32 = s.data[i] as u32
		h = (h ^ b) * 16777619
		i += 1
	end
	if h == 0 then
		h = 1
	end
	s.hdr.hash = h
	return h
end

// 1. Chai pattern: cross-module nested leaf + multi-stmt if + ptr deref
export function val_obj_kind(v: u64): u32
	if not _val_is_obj(v) then
		return 0
	end
	local p: *const ObjHdr = (v & PTR_MASK) as *const ObjHdr
	return p.kind
end

// 2. Chai pattern: cross-module multi-stmt unboxing with local + sign extension
export function val_as_i64(v: u64): i64
	local tag: u64 = v >> TAG_SHIFT
	if tag ~= TAG_INT then
		return -1
	end
	local raw: u32 = (v & 0xffffffff) as u32
	return (raw as i32) as i64
end

// 3. Chai pattern: cross-module void fast-path + 5-arg private cold slow-path call!
export function gc_root_push(rt: *GcRt, v: u64)
	local n: u64 = rt.root_len
	if n < rt.root_cap then
		rt.roots[n] = v
		rt.root_len = n + 1
		return
	end
	_gc_root_grow_slow(rt, v, 1, 2, 3)
end

// 4. Chai pattern: cached hash fast-path + out-of-line loop slow-path!
export function str_hash(s: *StrObj): u32
	local h: u32 = s.hdr.hash
	if h ~= 0 then
		return h
	end
	return _str_hash_slow(s)
end

// Exported depth-2 pure leaf helper (tests diamond-import exported depth-2 inheritance!)
export function val_is_obj_pub(v: u64): bool
	return (v >> TAG_SHIFT) == TAG_OBJ
end

// Private slow path for val_eq
function _eq_slow(a: u64, b: u64): bool
	local x: u64 = a ^ b
	local i: u64 = 0
	while i < 2 do
		x = (x + 1) - 1
		i += 1
	end
	return x == 0
end

// Diamond-import test: calls EXPORTED val_is_obj_pub at depth 2 + private _eq_slow cold call + Enum.Variant!
export function val_is_str_eq(a: u64, b: u64): bool
	if not val_is_obj_pub(a) then
		return false
	end
	local p: *const ObjHdr = (a & PTR_MASK) as *const ObjHdr
	if p.kind ~= (ValTag.Str as u32) then
		return false
	end
	if a == b then
		return true
	end
	return _eq_slow(a, b)
end

// 5. Mutable param + local + compound assign (must preserve call-by-value!)
export function mutate_param(x: u64, y: u64): u64
	local acc: u64 = 10
	x += y
	acc += x
	return acc
end

end
EOF

# Diamond intermediate module importing core.hydro under a DIFFERENT alias (`c1`)!
cat > "$TMP/mid.hydro" <<'EOF'
module_version 1, 0, 0
import "core.hydro" as c1

region text
	export function mid_push(rt: *c1.GcRt, v: u64)
		c1.gc_root_push(rt, v)
	end
end
EOF

cat > "$TMP/vm.hydro" <<'EOF'
module_version 1, 0, 0
import "mid.hydro" as mid
import "core.hydro" as core

region text

function inc_on_defer(p: *u64)
	p.* += 1000
end

// Caller with active `defer` calling multi-stmt inlined function with early `return`:
// inline `return` MUST NOT trigger caller's `defer`!
export function test_defer_isolation(rt: *core.GcRt, defer_cnt: *u64, v: u64): u32
	defer inc_on_defer(defer_cnt)
	core.gc_root_push(rt, v)
	local k: u32 = core.val_obj_kind(v)
	return k
end

export function test_cbv_and_alias(p: *u64): u64
	local x: u64 = 7
	p.* = x
	local r: u64 = core.mutate_param(x, 5)
	// x must still be 7 (NOT mutated to 12!), r = 10 + (7 + 5) = 22
	return r * 100 + x
end

const HALF = 0.5

function scale_inl(x: f32, factor: f32): f32
	local r: f32 = x
	r *= factor
	return r
end

export function vm_dispatch(rt: *core.GcRt, s: *core.StrObj, int_v: u64, obj_v: u64): u64
	// All 4 Chai hot calls + diamond depth-2 val_is_str_eq MUST inline directly here!
	core.gc_root_push(rt, int_v)
	local k1: u32 = core.val_obj_kind(obj_v)
	local k2: u32 = core.val_obj_kind(int_v)
	local iv: i64 = core.val_as_i64(int_v)
	local h1: u32 = core.str_hash(s)
	local h2: u32 = core.str_hash(s)
	if h1 ~= h2 then
		return 999999
	end
	if not core.val_is_str_eq(obj_v, obj_v) then
		return 888888
	end
	return (k1 as u64) + (k2 as u64) + (iv as u64) + (h1 as u64)
end

export function hydro_main(): u64
	local roots: [2]u64
	local rt: core.GcRt = { roots = &roots[0], root_len = 0, root_cap = 2, slow_hits = 0 }
	local txt: [3]u8
	txt[0] = 97
	txt[1] = 98
	txt[2] = 99
	local s: core.StrObj = { hdr = { kind = 7, hash = 0 }, len = 3, data = &txt[0] }

	local obj_v: u64 = (core.TAG_OBJ << core.TAG_SHIFT) | ((&s.hdr as u64) & core.PTR_MASK)
	local int_v: u64 = (core.TAG_INT << core.TAG_SHIFT) | 123

	// First dispatch: fast-path push (root_len 0->1), obj_kind=7, int_kind=0, val_as_i64=123, str_hash slow then cached
	local r1: u64 = vm_dispatch(&rt, &s, int_v, obj_v)
	if rt.root_len ~= 1 or rt.slow_hits ~= 0 then return 1 end
	if s.hdr.hash == 0 then return 2 end

	// Expected FNV-1a-32("abc") = 0x1a47e90b = 440920331
	local expected_h: u32 = 440920331
	if s.hdr.hash ~= expected_h then return 3 end
	if r1 ~= (7 + 0 + 123 + (expected_h as u64)) then return 4 end

	// Second push hits fast path via mid (root_len 1->2)
	mid.mid_push(&rt, obj_v)
	if rt.root_len ~= 2 or rt.slow_hits ~= 0 then return 5 end

	// Third push overflows cap -> hits private 5-arg cold slow path core._gc_root_grow_slow (+1+1+2+3 == +7)
	// Also tests caller defer isolation (defer must fire ONCE at test_defer_isolation exit, NOT inside gc_root_push!)
	local dcnt: u64 = 0
	local dk: u32 = test_defer_isolation(&rt, &dcnt, obj_v)
	if dk ~= 7 then return 6 end
	if rt.slow_hits ~= 7 then return 7 end
	if dcnt ~= 1000 then return 8 end

	// Mutable param & CBV test: 22 * 100 + 7 == 2207
	local tmp: u64 = 0
	if test_cbv_and_alias(&tmp) ~= 2207 then return 9 end

	// Negative i32 unboxing via val_as_i64: -42
	local neg_v: u64 = (core.TAG_INT << core.TAG_SHIFT) | ((-42 as i32) as u32 as u64)
	if core.val_as_i64(neg_v) ~= -42 then return 10 end

	// Untyped float const HALF = 0.5 passed to f32 inline param: 10.0 * 0.5 == 5
	if (scale_inl(10.0 as f32, HALF) as u64) ~= 5 then return 11 end

	return 42
end

end
EOF

"$HYDRO" compile --reproducible -I "$TMP" "$TMP/core.hydro" -o "$TMP/core.asm"
"$HYDRO" compile --reproducible -I "$TMP" "$TMP/mid.hydro"  -o "$TMP/mid.asm"
"$HYDRO" compile --reproducible -I "$TMP" "$TMP/vm.hydro"   -o "$TMP/vm.asm"

echo "=== 2. Verify Inlining in vm.asm (Zero invoke core.{val_obj_kind,val_as_i64,gc_root_push,str_hash}; Exact core. Cold Calls!) ==="
python3 - "$TMP/vm.asm" <<'PY'
import re, sys
asm = open(sys.argv[1]).read()
def get_fn(name):
    m = re.search(rf"^{name}:\n(.*?)(?=\n[a-zA-Z_][a-zA-Z0-9_]*:\n|\n// @hydro-provenance)", asm, re.S | re.M)
    assert m, f"missing {name}"
    return m.group(1)

f_vm = get_fn("vm_dispatch")
for hot in ("core.val_obj_kind", "core.val_as_i64", "core.gc_root_push", "core.str_hash", "_val_is_obj", "core.val_is_str_eq", "val_is_obj_pub"):
    assert f"invoke {hot}" not in f_vm, f"FAIL: {hot} was NOT inlined in vm_dispatch:\n{f_vm}"
assert "invoke core._gc_root_grow_slow" in f_vm, f"FAIL: cold slow path not qualified as core._gc_root_grow_slow:\n{f_vm}"
assert "invoke core._str_hash_slow" in f_vm, f"FAIL: cold slow path not qualified as core._str_hash_slow:\n{f_vm}"
assert "invoke core._eq_slow" in f_vm, f"FAIL: diamond depth-2 cold slow path not qualified as core._eq_slow:\n{f_vm}"
assert "c1." not in f_vm, f"FAIL: stale diamond alias c1 leaked into vm_dispatch:\n{f_vm}"
assert "outargs 48" in f_vm, f"FAIL: 5-arg cold call inside 2-arg inlined gc_root_push missing Win64 outargs 48:\n{f_vm}"
print("  PASS: All 4 Chai hot calls + diamond depth-2 val_is_str_eq/val_is_obj_pub + Enum.Variant INLINED; cold paths core._*; Win64 outargs 48!")
PY

echo "=== 2b. Reclaimed Slow-Path TY_FN Indirect Call FP Clobber Propagation (6 ABIs) ==="
cat > "$TMP/vm_hook_core.hydro" <<'EOF'
module_version 1, 0, 0
export struct VmHook
	hook:     function(u64): u64
	fast_val: u64
end
region text
function _dispatch_slow(vm: *VmHook, x: u64): u64
	local r: u64 = x
	local i: u64 = 0
	while i < 2 do
		r = vm.hook(r)
		i += 1
	end
	return r
end
export function dispatch(vm: *VmHook, x: u64): u64
	if x ~= 0 then
		return vm.fast_val + x
	end
	return _dispatch_slow(vm, x)
end
end
EOF
cat > "$TMP/vm_hook_user.hydro" <<'EOF'
module_version 1, 0, 0
import "vm_hook_core.hydro" as vc
region text
export function run_step(vm: *vc.VmHook, x: u64): u64
	return vc.dispatch(vm, x)
end
end
EOF
"$HYDRO" compile --reproducible -I "$TMP" "$TMP/vm_hook_core.hydro" -o "$TMP/vm_hook_core.asm"
"$HYDRO" compile --reproducible -I "$TMP" "$TMP/vm_hook_user.hydro" -o "$TMP/vm_hook_user.asm"
"$SAP" check --check-unemitted --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 --contracts "$TMP/vm_hook_user.asm" >/dev/null
echo "  PASS: Reclaimed slow-path TY_FN indirect call propagates abi.volatile across all 6 ABIs!"

echo "=== 3. Verify Strict 6-ABI Contracts (sysv_x64, aapcs64, win64_x64, win64_a64, darwin_x64, darwin_a64) ==="
"$SAP" check --check-unemitted --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 --contracts "$TMP/vm.asm" >/dev/null
echo "  PASS: vm.asm + core.asm + mid.asm pass ALL 6 ABIs with 0 violations!"

echo "=== 4. Dual-Arch Native x86-64 & QEMU AArch64 Execution + Defogger -g Live Proof ==="
cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "$TMP/core.hydro" as core
import "$TMP/mid.hydro" as mid
import "$TMP/vm.asm" as vm

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_end, mem_end=_mem_end)

align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke vm.hydro_main
		a0 := r0
		sys_trap sys.SYS_EXIT
	end

emit core.text
emit mid.text
emit vm.text
_end:
align 4096
_mem_end:
EOF

"$SAP" build --target sysv_x64 -g "$TMP/vm_x64.defogger" "$TMP/harness.asm" -o "$TMP/vm_x64"
"$SAP" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/vm_a64"
chmod +x "$TMP/vm_x64" "$TMP/vm_a64"

set +e
run_x64 "$TMP/vm_x64"; RC_X64=$?
run_a64 "$TMP/vm_a64"; RC_A64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: vm_x64 exited $RC_X64 (expected 42)" >&2; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: vm_a64 exited $RC_A64 (expected 42)" >&2; exit 1; }
echo "  PASS: vm_x64 (NATIVE) == 42 and vm_a64 (QEMU) == 42"

if [ -x "$DEFOG" ]; then
	DF_OUT=$("$DEFOG" -g "$TMP/vm_x64.defogger" \
		-e "run $TMP/vm_x64" \
		-e "break vm.vm_dispatch" \
		-e "continue" \
		-e "finish" \
		-e "assert reg.rax 440920461 =" \
		-e "quit" 2>&1)
	if echo "$DF_OUT" | grep -qi "ASSERT.*FAIL\|error:"; then
		echo "FAIL: Defogger assertion failed:" >&2
		echo "$DF_OUT" >&2
		exit 1
	fi
	echo "  PASS: Defogger live breakpoint + Kscript assert (vm_dispatch ret0 == 440920461) verified!"
fi

echo "=== 5. Dual-Arch Determinism Check (hydro_x64 == hydro_a64) ==="
"$SAP" build --target aapcs64 "$ROOT/tools/hydro/hydro.asm" -o "$TMP/hydro_a64"
chmod +x "$TMP/hydro_a64"
run_a64 "$TMP/hydro_a64" compile --reproducible -I "$TMP" "$TMP/vm.hydro" -o "$TMP/vm_a64_comp.asm"
cmp "$TMP/vm.asm" "$TMP/vm_a64_comp.asm"
echo "  PASS: hydro_x64 and hydro_a64 emit 100% byte-identical vm.asm!"

echo "=== 6. Issue #212: Register-Pressure & Per-Caller Expansion Budget Gate ==="
cat > "$TMP/gate212.hydro" <<'EOF'
module_version 1, 0, 0
region text

function trivial_leaf(x: u64): u64
	return (x * 3) + 1
end

function multi_local_helper(a: u64, b: u64): u64
	local u: u64 = (a ^ b) + 11
	local v: u64 = (a + b) * 3
	if u > v then
		local w: u64 = (u - v) ^ 7
		return w + 5
	end
	return (v - u) + (a & 15) + (b & 7)
end

// Heavily GP-spilled caller (>= 4 spilled GP locals): MUST gate multi_local_helper, MUST still inline trivial_leaf!
export function saturated_caller(a: u64, b: u64, c: u64, d: u64): u64
	local x0: u64 = a + 1
	local x1: u64 = b + 2
	local x2: u64 = c + 3
	local x3: u64 = d + 4
	local x4: u64 = a ^ b
	local x5: u64 = c ^ d
	local x6: u64 = a + c
	local x7: u64 = b + d
	local x8: u64 = (a * 2) + d
	local x9: u64 = (b * 2) + c
	local m1: u64 = multi_local_helper(x0, x1)
	local m2: u64 = multi_local_helper(x2, x3)
	local l1: u64 = trivial_leaf(x4)
	return x0 + x1 + x2 + x3 + x4 + x5 + x6 + x7 + x8 + x9 + m1 + m2 + l1
end

// Repeat-expansion caller (8 calls to ~35-node helper = ~280 > 160 budget): first few inline, rest stay out-of-line!
export function repeat_caller(a: u64, b: u64): u64
	local acc: u64 = 0
	acc += multi_local_helper(a + 1, b + 1)
	acc += multi_local_helper(a + 2, b + 2)
	acc += multi_local_helper(a + 3, b + 3)
	acc += multi_local_helper(a + 4, b + 4)
	acc += multi_local_helper(a + 5, b + 5)
	acc += multi_local_helper(a + 6, b + 6)
	acc += multi_local_helper(a + 7, b + 7)
	acc += multi_local_helper(a + 8, b + 8)
	return acc
end

end
EOF

"$HYDRO" compile --reproducible "$TMP/gate212.hydro" -o "$TMP/gate212.asm"
"$SAP" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 --check-unemitted --contracts --failures-only "$TMP/gate212.asm" >/dev/null
python3 - "$TMP/gate212.asm" <<'PY'
import sys, re
src = open(sys.argv[1]).read()
def fn_body(name):
    m = re.search(rf"^{name}:\n(.*?)(?=^\w+:\n|\Z)", src, re.S | re.M)
    assert m, f"missing {name}"
    return m.group(1)

sat = fn_body("saturated_caller")
assert "invoke trivial_leaf" not in sat, f"trivial_leaf should ALWAYS inline in saturated_caller:\n{sat}"
assert sat.count("invoke multi_local_helper") == 2, f"expected 2 gated invokes in saturated_caller, got {sat.count('invoke multi_local_helper')}"

rep = fn_body("repeat_caller")
n_inv = rep.count("invoke multi_local_helper")
assert 1 <= n_inv <= 6, f"expected per-caller budget to inline first few & gate remainder (1..6 invokes), got {n_inv}"
print(f"  PASS: #212 verified — saturated_caller gated 2/2 multi_local_helper & inlined trivial_leaf; repeat_caller gated {n_inv}/8 calls!")
PY

echo "=== ALL MILESTONE 6 INLINER TESTS PASSED ==="
