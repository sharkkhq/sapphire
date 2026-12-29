#!/usr/bin/env bash
# tests/hydro/test_m2_sema_interop.sh — Milestone 2 Sema Soundness & Interop ABI Verification Suite
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_hydro_m2.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

expect_err() {
	local desc="$1"
	local src="$2"
	local out
	if out=$(printf '%s\n' "$src" | "$HYDRO" check - 2>&1); then
		echo "FAIL: expected compile error for: $desc" >&2
		echo "$out" >&2
		exit 1
	fi
	echo "  PASS: rejected $desc"
}

echo "=== 1. Negative Sema Soundness Locks (M2A) ==="
expect_err "void fn assigned to u64 local" '
region text
function v() end
function f(): u64
	local x: u64 = v()
	return x
end
end'

expect_err "void fn inferred local" '
region text
function v() end
function f()
	local x = v()
end
end'

expect_err "cyclic const declaration (no SIGSEGV)" '
const A: u64 = A
region text
function f(): u64 return A end
end'

expect_err "mutually cyclic const declarations" '
const A: u64 = B + 1
const B: u64 = A + 1
region text
function f(): u64 return A end
end'

expect_err "const u64 initialized with float literal" '
const X: u64 = 1.5
region text
function f(): u64 return X end
end'

expect_err "const f64 initialized with int literal" '
const F: f64 = 1
region text
function f(): f64 return F end
end'

expect_err "const assert non-bool integer" '
const assert(42)
region text
function f(): u64 return 0 end
end'

expect_err "recursive by-value struct cycle" '
struct S
	next: S
end
region text
function f(): u64 return sizeof(S) as u64 end
end'

expect_err "mutually recursive by-value struct cycle" '
struct A
	b: B
end
struct B
	a: A
end
region text
function f(): u64 return sizeof(A) as u64 end
end'

expect_err "zero-length array [0]u8" '
struct Z
	arr: [0]u8
end
region text
function f(): u64 return 0 end
end'

expect_err "fn pointer with > 7 params" '
region text
function f(cb: function(u64, u64, u64, u64, u64, u64, u64, u64): u64): u64
	return 0
end
end'

expect_err "silently dropping 2nd return value" '
region text
function f(a: u64, b: u64): u64
	local q = divmod_u64(a, b)
	return q
end
end'

expect_err "missing return path in non-void function" '
region text
function f(c: bool): u64
	if c then return 1 end
end
end'

expect_err "flow-insensitive uninitialized local across if/else" '
region text
function f(c: bool): u64
	local x: u64
	if c then x = 1 else return x end
	return x
end
end'

expect_err "uninitialized local assigned only in while loop" '
region text
function f(c: bool): u64
	local x: u64
	while c do x = 1 end
	return x
end
end'

expect_err "uninitialized local assigned only in defer" '
region text
function f(): u64
	local x: u64
	defer x = 1
	return x
end
end'

expect_err "taking address of rvalue &(1 + 2)" '
region text
function f(): *u64
	return &(1 + 2)
end
end'

expect_err "taking address of const" '
const K: u64 = 7
region text
function f(): *const u64
	return &K
end
end'

expect_err "private namespace type leaked in exported function" '
namespace priv
	struct Secret
		x: u64
	end
end
region text
export function leak(p: *priv.Secret): u64
	return p.x
end
end'

expect_err "private type leaked in export struct field" '
struct Hidden
	x: u64
end
export struct Pub
	h: Hidden
end
region text
function f(): u64 return 0 end
end'

echo "=== 2. Positive Sema Features (Forward Struct, Const Cast/Signed, Exhaustive Enum Match, Flow Init) ==="
cat > "$TMP/pos_m2.hydro" <<'EOF'
const assert((-1) < 0)
const assert((-5) <= (-1))
const X_MASK: u64 = (0x1234 as u8) as u64
const assert(X_MASK == 0x34)
const B_EQ = (1 == 1)
const if B_EQ then
	const OK_BRANCH: u64 = 1
end
const assert(OK_BRANCH == 1)

// Forward by-value struct field + forward qualified namespace alias
struct Outer
	inner: Inner
	tail:  u64
	ali:   ns.Word
end
struct Inner
	a: u32
	b: u32
end
namespace ns
	type Word = u64
end
const assert(sizeof(Outer) == 24)
const assert(offsetof(Outer, inner) == 0)
const assert(offsetof(Outer, tail) == 8)
const assert(offsetof(Outer, ali) == 16)

export enum Color: u8
	Red   = 0
	Green = 1
	Blue  = 2
end

region text
	function set_out(p: *u64)
		p.* = 99
	end

	export function test_all(c: bool, col: Color): u64
		// Flow-sensitive definite assignment across exhaustive if/else
		local x: u64
		if c then
			x = 10
		else
			x = 20
		end
		// Address-taken out-param initialization
		local y: u64
		set_out(&y)
		// Exhaustive match with explicit else satisfies definite-return & Sapphire contracts
		match col
		when .Red then
			return x + y + 1
		when .Green then
			return x + y + 2
		when .Blue then
			return x + y + 3
		else
			return 0
		end
	end
end
EOF
"$HYDRO" compile "$TMP/pos_m2.hydro" -o "$TMP/pos_m2.asm"
"$SAP" check --check-unemitted --target sysv_x64,aapcs64,win64_x64,darwin_a64 --contracts "$TMP/pos_m2.asm" >/dev/null
echo "  PASS: positive M2A features compile & pass 4-ABI contracts"

echo "=== 3. Interop: Bare Packed .asm Struct, Inline /* ... */ Comments, Contract-in-Region, Cross-ABI Facade ==="
cat > "$TMP/packed_mod.asm" <<'EOF'
// Bare struct in Sapphire is packed (size=9, b at offset 1)
struct BarePacked
	a: u8
	b: u64
end
assert BarePacked.SIZE == 9
assert BarePacked.b == 1

struct AlignedC, layout=c
	a: u8
	b: u64
end
assert AlignedC.SIZE == 16
assert AlignedC.b == 8

FOO = /* inline comment */ 42

region text
	// hydro: function fp_in_reg(x: u64): u64
	contract fp_in_reg
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  /* inline comment */ abi.volatile, flags
		stack_net 0
	end
	fp_in_reg:
		do
			let a0 @ abi.arg0, r0 @ abi.ret0
			r0 := a0
			ret
		end
end
EOF

cat > "$TMP/use_packed.hydro" <<EOF
import "$TMP/packed_mod.asm" as pm
import "std/os/fs.asm" as osfs

const assert(sizeof(pm.BarePacked) == 9)
const assert(offsetof(pm.BarePacked, b) == 1)
const assert(sizeof(pm.AlignedC) == 16)
const assert(offsetof(pm.AlignedC, b) == 8)
const assert(pm.FOO == 42)

region text
	export function call_reg(x: u64): u64
		return pm.fp_in_reg(x)
	end
	export function call_fs(fd: i64, p: *const u8, n: usize): isize
		return osfs.write(fd, p, n)
	end
end
EOF
"$HYDRO" compile "$TMP/use_packed.hydro" -o "$TMP/use_packed.asm"
"$SAP" check --check-unemitted --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 --contracts "$TMP/use_packed.asm" >/dev/null
echo "  PASS: bare packed .asm struct, inline /* */, contract-in-region & 6-ABI osfs facade"

echo "=== ALL MILESTONE 2 SEMA & INTEROP TESTS PASSED ==="
