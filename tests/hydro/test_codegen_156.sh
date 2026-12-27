#!/usr/bin/env bash
# Dual-arch execution, disassembly, & advise --intent test suite for Issue #156:
#   1. Direct portable ptr[idx] reads/writes without frame.e0 spill/reload (incl. negative i32 param index)
#   2. Power-of-two integer * and *= strength reduction (signed & unsigned, commutative, *1/*0/non-pow2 guards)
#   3. Small pure private leaf function inlining (expr, cond_jump if, nested calls, side-effect-once)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT_DIR"

source tests/test_common.sh

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/hydro_156.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/prog.hydro" <<'EOF'
region text

// Small pure private leaf functions (eligible for automatic inlining)
function clip_finite(v: f32): bool
	return v >= -1.0e15 and 1.0e15 >= v
end

function dbl_u64(x: u64): u64
	return x + x
end

function sq_i64(x: i64): i64
	return x * x
end

function zero_discard(x: i64): i64
	return 0
end

function sum3(a: u64, b: u64, c: u64): u64
	return a + b + c
end

// Side-effecting counter helper (export "c" so never inlined, tests exact-once arg eval)
export "c" function bump(ctr: *i64): i64
	local v: i64 = ctr[0] + 1
	ctr[0] = v
	return v
end

// 1. Zero-spill indexed clear & sum loops
export function rt3d_clear(color: *u32, depth: *u32, n: u64, row_col: u32): u32
	local i: u64 = 0
	while i < n do
		color[i] = row_col
		depth[i] = 1065353216
		i += 1
	end
	return color[n - 1]
end

export function sum_i16_neg(mid: *i16, idx: i32): i32
	// idx = -1 passed as i32 parameter must sign-extend cleanly for [base + idx * 2]!
	return (mid[idx] as i32) + (mid[0] as i32)
end

// 2. Pow2 integer multiply & compound *= (signed & unsigned, commutative, edge cases)
export function pow2_muls(x: u32, s: i32): i64
	local a: u32 = x * 256
	local b: u32 = 512 * x
	local c: u32 = x * 1
	local d: u32 = x * 0
	a *= 4
	local e: i32 = s * 16
	local f: i32 = 8 * s
	e *= 2
	local g: i32 = s * -2
	return (a as i64) + (b as i64) + (c as i64) + (d as i64) + (e as i64) + (f as i64) + (g as i64)
end

// 3. Inlined private leaf predicate + nested leaf calls + side-effect-once verification
export function check_inlines(v: f32, ctr: *i64): i64
	local ok: i64 = 0
	if clip_finite(v) then
		ok = 10
	end
	local s: i64 = sq_i64(bump(ctr))
	local z: i64 = zero_discard(bump(ctr))
	local n: u64 = sum3(dbl_u64(3), dbl_u64(4), 5)
	return ok + s + z + (n as i64)
end

// Carbon adversarial regression tests (Bugs #1, #4, #5):
struct Pair156
	x: i64
	y: i64
end

function Pair156.sum(self: *const Pair156): i64
	return self.x + self.y
end

function get_elem_p(p: *const i64, idx: usize): i64
	return p[idx]
end

export function ret_leaf_with_call(ctr: *i64): u64
	return sum3(1, 2, bump(ctr) as u64)
end

export function ret_neg1_i32(): i32
	return -1
end

export function check_carbon_regs(dummy: i64, arr: *const i64, k: usize, i32_mid: *const i32, ctr: *i64): i64
	local p: Pair156 = { x = 10, y = 32 }
	local acc: i64 = dummy + 1
	acc += p:sum()
	local e: i64 = get_elem_p(arr, k)
	local idx: i32 = ret_neg1_i32()
	local v: i32 = i32_mid[idx]
	local rc: u64 = ret_leaf_with_call(ctr)
	return acc + e + (v as i64) + (rc as i64)
end

export function hydro_main(): u64
	local col: [8]u32
	local dep: [8]u32
	local last: u32 = rt3d_clear(&col[0], &dep[0], 8, 77)
	if last ~= 77 then return 1 end
	if col[3] ~= 77 then return 2 end
	if dep[5] ~= 1065353216 then return 3 end

	local arr: [4]i16
	arr[0] = -10
	arr[1] = 25
	arr[2] = 40
	local neg_sum: i32 = sum_i16_neg(&arr[1], -1)
	if neg_sum ~= 15 then return 4 end

	// x = 3, s = -5:
	// a = (3*256)*4 = 3072, b = 512*3 = 1536, c = 3, d = 0
	// e = (-5*16)*2 = -160, f = 8*-5 = -40, g = -5*-2 = 10
	// sum = 3072 + 1536 + 3 - 160 - 40 + 10 = 4421
	if pow2_muls(3, -5) ~= 4421 then return 5 end

	local ctr: i64 = 1
	// bump #1 -> ctr=2, sq(2)=4; bump #2 -> ctr=3, zero_discard=0; sum3(6,8,5)=19; clip_finite(1.5)=10
	// total = 10 + 4 + 0 + 19 = 33, ctr must be 3 (exact-once eval!)
	local res: i64 = check_inlines(1.5, &ctr)
	if res ~= 33 then return 6 end
	if ctr ~= 3 then return 7 end

	// Non-finite / out-of-range value -> clip_finite returns false
	local res2: i64 = check_inlines(2.0e20, &ctr)
	// bump #3 -> ctr=4, sq(4)=16; bump #4 -> ctr=5, zero_discard=0; sum3=19; clip_finite=0 -> 35
	if res2 ~= 35 then return 8 end
	if ctr ~= 5 then return 9 end

	// Carbon regression checks: inlined pointer/method params, return leaf_fn(..., call()), sub-64b call idx
	local a64: [3]i64
	a64[0] = 100
	a64[1] = 200
	a64[2] = 300
	local a32: [2]i32
	a32[0] = -7
	a32[1] = 11
	// dummy=5 -> acc=6 + p:sum()(42)=48; e=a64[2]=300; v=a32[0]=-7; bump->ctr=6 -> rc=1+2+6=9
	// total = 48 + 300 - 7 + 9 = 350
	local cr: i64 = check_carbon_regs(5, &a64[0], 2, &a32[1], &ctr)
	if cr ~= 350 then return 10 end
	if ctr ~= 6 then return 11 end

	return 42
end
end
EOF

# Build cross-arch hydro binaries & verify --reproducible byte-identical output
"$SAPPHIRE" build --target aapcs64 tools/hydro/hydro.asm -o "$TMP/hydro_a64"
"$SAPPHIRE" build --target sysv_x64 tools/hydro/hydro.asm -o "$TMP/hydro_x64"
chmod +x "$TMP/hydro_a64" "$TMP/hydro_x64"

run_a64 "$TMP/hydro_a64" compile --reproducible "$TMP/prog.hydro" -o "$TMP/prog_a64.asm"
run_x64 "$TMP/hydro_x64" compile --reproducible "$TMP/prog.hydro" -o "$TMP/prog_x64.asm"
cmp "$TMP/prog_a64.asm" "$TMP/prog_x64.asm"

# Inspect generated assembly for #156 invariants
python3 - "$TMP/prog_x64.asm" <<'PY'
import re, sys
src = open(sys.argv[1]).read()

def fn_body(name):
    m = re.search(rf"^{name}:\n(.*?)^\s*ret\b", src, re.M | re.S)
    assert m, f"missing function {name}"
    return m.group(1)

f_clr = fn_body("rt3d_clear")
assert "mem32[" in f_clr and "* 4] = t0" in f_clr, f"expected direct indexed store in rt3d_clear:\n{f_clr}"
assert "frame.e" not in f_clr, f"unexpected frame.e spill in rt3d_clear:\n{f_clr}"

f_mul = fn_body("pow2_muls")
assert "t0:32 <<= 8" in f_mul or "t0 <<= 8" in f_mul, "expected x * 256 -> <<= 8"
assert "t0:32 <<= 9" in f_mul or "t0 <<= 9" in f_mul, "expected 512 * x -> <<= 9"
assert "<<= 2" in f_mul, "expected *= 4 -> <<= 2"
assert "t0 <<= 4" in f_mul, "expected s * 16 -> <<= 4"
assert "t0 <<= 3" in f_mul, "expected 8 * s -> <<= 3"

f_inl = fn_body("check_inlines")
for dead in ("invoke clip_finite", "invoke sq_i64", "invoke zero_discard", "invoke sum3", "invoke dbl_u64"):
    assert dead not in f_inl, f"expected {dead} to be inlined in check_inlines:\n{f_inl}"
assert "invoke bump" in f_inl, "exported bump must still be called"
print("  PASS: codegen invariants verified (0 frame.e spills in rt3d_clear, pow2 shifts, leaf inlining)")
PY

# Audit emitted code with Issue #157 advisor --intent (0 pow2-imul!)
for tgt in sysv_x64 aapcs64; do
	adv="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --check-unemitted --target "$tgt" "$TMP/prog_x64.asm")"
	if printf '%s\n' "$adv" | grep -qF "[pow2-imul]"; then
		echo "FAIL: $tgt advise --intent still reported [pow2-imul]" >&2
		printf '%s\n' "$adv" >&2
		exit 1
	fi
done

# Build & execute standalone W^X ELF64 binaries on BOTH sysv_x64 and aapcs64
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "prog_x64.asm" as prog

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_bss + 4096)

align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke prog.hydro_main
		a0 := r0
		sys_trap sys.SYS_EXIT_GROUP
	end

emit prog.text
_text_end:
align 0x1000
_bss:
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/harness.asm" >/dev/null
"$SAPPHIRE" build --target sysv_x64 -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_x64"
"$SAPPHIRE" build --target aapcs64  -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_a64"
chmod +x "$TMP/run_x64" "$TMP/run_a64"

set +e
run_x64 "$TMP/run_x64"
rc_x64=$?
run_a64 "$TMP/run_a64"
rc_a64=$?
set -e

[ "$rc_x64" -eq 42 ] || { echo "FAIL: x64 exited $rc_x64 (expected 42)" >&2; exit 1; }
[ "$rc_a64" -eq 42 ] || { echo "FAIL: a64 exited $rc_a64 (expected 42)" >&2; exit 1; }
cat > "$TMP/annotation.hydro" <<'EOF'
module_version 1, 0, 0
region text
export function comment_only(a: u64, b: u64): u64
	asm [=[
		// prove: secret abi.arg0, abi.arg1
	]=]
	return a ^ b
end
end
EOF
"$HYDRO" compile --reproducible "$TMP/annotation.hydro" -o "$TMP/annotation.asm"
grep -q '// prove: secret abi.arg0, abi.arg1' "$TMP/annotation.asm"
if grep -q 'frame save' "$TMP/annotation.asm"; then
	echo 'FAIL: comment-only raw annotation forced register spills' >&2
	exit 1
fi
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/annotation.asm" >/dev/null

echo "PASS: test_codegen_156 (sysv_x64=$rc_x64, aapcs64=$rc_a64, contracts proven, 0 pow2-imul)"
