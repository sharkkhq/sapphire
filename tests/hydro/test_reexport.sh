#!/usr/bin/env bash
# tests/hydro/test_reexport.sh — Issue #330: Explicit public re-exports and nested module namespaces without wrappers
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="$ROOT/sapphire"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_reexport.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

A64_RUNNER=()
A64_MODE=""
if [ "$HOST_ARCH" = "aarch64" ]; then
	A64_MODE="NATIVE"
else
	QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
	if [ -n "$QEMU_A64" ]; then
		A64_RUNNER=("$QEMU_A64")
		A64_MODE="EMULATED"
	fi
fi

X64_RUNNER=()
X64_MODE=""
if [ "$HOST_ARCH" = "x86_64" ]; then
	X64_MODE="NATIVE"
else
	QEMU_X64="$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)"
	if [ -n "$QEMU_X64" ]; then
		X64_RUNNER=("$QEMU_X64")
		X64_MODE="EMULATED"
	fi
fi

"$KY" build --opt safe --target aapcs64 tools/hydro/hydro.asm -o "$TMP/hydro_a64"
"$KY" build --opt safe --target sysv_x64 tools/hydro/hydro.asm -o "$TMP/hydro_x64"
chmod +x "$TMP/hydro_a64" "$TMP/hydro_x64"

run_hydro_both() {
	local in_file="$1"
	local out_file="$2"
	shift 2
	if [ -n "$X64_MODE" ]; then
		"${X64_RUNNER[@]}" "$TMP/hydro_x64" compile --reproducible "$@" "$in_file" -o "$out_file"
	fi
	if [ -n "$A64_MODE" ]; then
		"${A64_RUNNER[@]}" "$TMP/hydro_a64" compile --reproducible "$@" "$in_file" -o "${out_file}.a64"
		if [ -n "$X64_MODE" ]; then
			cmp "$out_file" "${out_file}.a64"
		else
			cp "${out_file}.a64" "$out_file"
		fi
	fi
}

check_hydro() {
	if [ -n "$X64_MODE" ]; then
		"${X64_RUNNER[@]}" "$TMP/hydro_x64" check "$@"
	else
		"${A64_RUNNER[@]}" "$TMP/hydro_a64" check "$@"
	fi
}

expect_fail() {
	local label="$1"
	local file="$2"
	local want="$3"
	local out=""
	set +e
	if [ -n "$X64_MODE" ]; then
		out="$("${X64_RUNNER[@]}" "$TMP/hydro_x64" check "$file" 2>&1)"
	else
		out="$("${A64_RUNNER[@]}" "$TMP/hydro_a64" check "$file" 2>&1)"
	fi
	local rc=$?
	set -e
	if [ "$rc" -eq 0 ]; then
		echo "FAIL [$label]: expected failure, got success"
		exit 1
	fi
	if ! printf '%s' "$out" | grep -q "$want"; then
		echo "FAIL [$label]: expected '$want' in stderr, got:"
		echo "$out"
		exit 1
	fi
	echo "  PASS [$label]: rejected ($want)"
}

echo "=== 1. Public Facade: export import, nested module namespaces, export from, diamond identity ==="
mkdir -p "$TMP/p1"

cat > "$TMP/p1/secret.hydro" << 'EOF'
region text
export function leak(): u64
	return 99
end
end
EOF

cat > "$TMP/p1/grid.hydro" << 'EOF'
export struct Cell
	col: u64
	row: u64
end

region text
export function Cell.score(self: *const Cell): u64
	return self.col + self.row
end

export function place(c: *const Cell): u64
	return c:score() + 2
end
end
EOF

cat > "$TMP/p1/layout.hydro" << 'EOF'
export import "grid.hydro" as grid
export const GAP: u64 = 3

region text
export function measure(w: u64, h: u64): u64
	return w + h + GAP
end
end
EOF

cat > "$TMP/p1/types.hydro" << 'EOF'
export const PAD: u64 = 4

export enum Mode: u32
	Fixed = 1
	Auto = 5
end

export struct Rect
	w: u64
	h: u64
end

export struct Tree
	id: u64
	box: Rect
end

region text
export function Tree.area(self: *const Tree): u64
	return self.box.w * self.box.h
end
end
EOF

cat > "$TMP/p1/widgets.hydro" << 'EOF'
import "types.hydro" as t

region text
function _private_helper(x: u64): u64
	return x + 1
end

export function find(tree: *const t.Tree): u64
	return tree.id + tree:area()
end
end
EOF

cat > "$TMP/p1/ui.hydro" << 'EOF'
import "secret.hydro" as secret
export import "layout.hydro" as layout
export from "types.hydro" { Tree, Rect, Mode, PAD }
export from "widgets.hydro" { find }
EOF

cat > "$TMP/p1/app.hydro" << 'EOF'
import "ui.hydro" as ui
import "types.hydro" as raw_types

region text
export function main_calc(): u64
	// Diamond identity: raw_types.Tree and ui.Tree are the exact same canonical type
	local r: ui.Rect = { w = 3, h = 4 }
	local t: raw_types.Tree = { id = 10, box = r }
	local a: u64 = ui.find(&t)
	local b: u64 = ui.Tree.area(&t)
	local m: u64 = ui.layout.measure(2, 1)
	local c: ui.layout.grid.Cell = { col = 1, row = 2 }
	local g: u64 = ui.layout.grid.place(&c)
	// a = 10 + 12 = 22; b = 12; m = 2+1+3 = 6; g = (1+2)+2 = 5; PAD = 4; Auto = 5
	// 22 + 6 + 5 + 4 + 5 = 42 (and b == 12)
	if b ~= 12 then return 1 end
	return a + m + g + ui.PAD + (ui.Mode.Auto as u64)
end
end
EOF

# 1a. Source-only `hydro check`
check_hydro "$TMP/p1/app.hydro" >/dev/null
echo "  PASS: hydro check works from sources alone across facade, nested modules & diamond"

# 1b. Compile all modules to .asm (byte-identical across x64 & a64)
for m in secret grid layout types widgets ui app; do
	run_hydro_both "$TMP/p1/${m}.hydro" "$TMP/p1/${m}.asm"
done

# 1c. Verify ui.asm has zero thunks / no duplicate code emission
if grep -q '^find:' "$TMP/p1/ui.asm" || grep -q '^measure:' "$TMP/p1/ui.asm"; then
	echo "FAIL: ui.asm emitted wrapper thunk or duplicate definition!"
	cat "$TMP/p1/ui.asm"
	exit 1
fi
grep -q '^alias find = __hydro_reexp_' "$TMP/p1/ui.asm"
grep -q '^alias Tree = __hydro_reexp_' "$TMP/p1/ui.asm"
grep -q '^alias Tree__area = __hydro_reexp_' "$TMP/p1/ui.asm"
grep -q '^alias layout__measure = layout.measure' "$TMP/p1/ui.asm"
grep -q '^alias layout__grid__place = layout.grid__place' "$TMP/p1/ui.asm"
echo "  PASS: ui.asm emits zero-byte Sapphire aliases with no wrappers or duplicate code"

# 1d. Verify Sapphire contract check & native execution
cat > "$TMP/p1/run_x64.asm" << EOF
org 0x400000
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "$TMP/p1/grid.hydro" as grid
import "$TMP/p1/layout.hydro" as layout
import "$TMP/p1/types.hydro" as types
import "$TMP/p1/widgets.hydro" as widgets
import "$TMP/p1/ui.hydro" as ui
import "$TMP/p1/app.hydro" as app

ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=0)

emit grid.text
emit layout.text
emit types.text
emit widgets.text
emit app.text

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke app.main_calc
		a0 := r0
		sys_trap sys.SYS_EXIT_GROUP
	end

align 0x1000
text_end:
rw_start:
EOF

"$KY" check --target sysv_x64 --contracts --failures-only "$TMP/p1/app.hydro" >/dev/null
"$KY" check --target aapcs64 --contracts --failures-only "$TMP/p1/app.hydro" >/dev/null
if [ -n "$X64_MODE" ]; then
	"$KY" build --target sysv_x64 "$TMP/p1/run_x64.asm" -o "$TMP/p1/bin_x64"
	chmod +x "$TMP/p1/bin_x64"
	set +e
	"${X64_RUNNER[@]}" "$TMP/p1/bin_x64"
	rc=$?
	set -e
	if [ "$rc" -ne 42 ]; then
		echo "FAIL: x64 execution returned $rc, expected 42"
		exit 1
	fi
fi
if [ -n "$A64_MODE" ]; then
	"$KY" build --target aapcs64 "$TMP/p1/run_x64.asm" -o "$TMP/p1/bin_a64"
	chmod +x "$TMP/p1/bin_a64"
	set +e
	"${A64_RUNNER[@]}" "$TMP/p1/bin_a64"
	rc=$?
	set -e
	if [ "$rc" -ne 42 ]; then
		echo "FAIL: a64 execution returned $rc, expected 42"
		exit 1
	fi
fi
echo "  PASS: generated Sapphire .asm proven and executed (exit 42)"

echo "=== 2. Consumer importing compiled ui.asm (round-trip through Sapphire .asm aliases) ==="
cat > "$TMP/p1/app_from_asm.hydro" << 'EOF'
import "ui.asm" as ui
import "types.hydro" as raw_types

region text
export function main_calc(): u64
	local r: ui.Rect = { w = 3, h = 4 }
	local t: raw_types.Tree = { id = 10, box = r }
	local a: u64 = ui.find(&t)
	local m: u64 = ui.layout.measure(2, 1)
	local c: ui.layout.grid.Cell = { col = 1, row = 2 }
	local g: u64 = ui.layout.grid.place(&c)
	return a + m + g + ui.PAD + (ui.Mode.Auto as u64)
end
end
EOF
run_hydro_both "$TMP/p1/app_from_asm.hydro" "$TMP/p1/app_from_asm.asm"
"$KY" check --target sysv_x64,aapcs64 --contracts --failures-only "$TMP/p1/app_from_asm.asm" >/dev/null
echo "  PASS: compiled ui.asm round-trips re-exports and nested namespaces cleanly"

echo "=== 3. Move definition between private files (update ONLY ui.hydro; unchanged app.hydro) ==="
cat > "$TMP/p1/widgets_v2.hydro" << 'EOF'
import "types.hydro" as t
region text
export function find(tree: *const t.Tree): u64
	return tree.id + tree:area()
end
end
EOF
cat > "$TMP/p1/widgets.hydro" << 'EOF'
region text
export function unrelated(): u64
	return 0
end
end
EOF
cat > "$TMP/p1/ui.hydro" << 'EOF'
import "secret.hydro" as secret
export import "layout.hydro" as layout
export from "types.hydro" { Tree, Rect, Mode, PAD }
export from "widgets_v2.hydro" { find }
EOF
check_hydro "$TMP/p1/app.hydro" >/dev/null
run_hydro_both "$TMP/p1/widgets_v2.hydro" "$TMP/p1/widgets_v2.asm"
run_hydro_both "$TMP/p1/ui.hydro" "$TMP/p1/ui.asm"
run_hydro_both "$TMP/p1/app.hydro" "$TMP/p1/app.asm"
cat > "$TMP/p1/run_v2.asm" << EOF
org 0x400000
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "$TMP/p1/grid.hydro" as grid
import "$TMP/p1/layout.hydro" as layout
import "$TMP/p1/types.hydro" as types
import "$TMP/p1/widgets_v2.hydro" as widgets_v2
import "$TMP/p1/ui.hydro" as ui
import "$TMP/p1/app.hydro" as app

ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=0)

emit grid.text
emit layout.text
emit types.text
emit widgets_v2.text
emit app.text

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke app.main_calc
		a0 := r0
		sys_trap sys.SYS_EXIT_GROUP
	end

align 0x1000
text_end:
rw_start:
EOF
if [ -n "$X64_MODE" ]; then
	"$KY" build --target sysv_x64 "$TMP/p1/run_v2.asm" -o "$TMP/p1/bin_v2"
	chmod +x "$TMP/p1/bin_v2"
	set +e
	"${X64_RUNNER[@]}" "$TMP/p1/bin_v2"
	rc=$?
	set -e
	if [ "$rc" -ne 42 ]; then
		echo "FAIL: moved-definition execution returned $rc, expected 42"
		exit 1
	fi
fi
echo "  PASS: moved definition across private files with unchanged consumer (exit 42)"

echo "=== 4. Transitive re-exports (a -> b -> c -> consumer) ==="
mkdir -p "$TMP/p4"
cat > "$TMP/p4/a.hydro" << 'EOF'
export const V: u64 = 42
region text
export function get_v(): u64
	return V
end
end
EOF
cat > "$TMP/p4/b.hydro" << 'EOF'
export from "a.hydro" { V, get_v }
EOF
cat > "$TMP/p4/c.hydro" << 'EOF'
export from "b.hydro" { V, get_v }
EOF
cat > "$TMP/p4/consumer.hydro" << 'EOF'
import "c.hydro" as c
region text
export function run(): u64
	if c.V ~= 42 then return 1 end
	return c.get_v()
end
end
EOF
check_hydro "$TMP/p4/consumer.hydro" >/dev/null
for m in a b c consumer; do
	run_hydro_both "$TMP/p4/${m}.hydro" "$TMP/p4/${m}.asm"
done
"$KY" check --target sysv_x64,aapcs64 --contracts --failures-only "$TMP/p4/consumer.asm" >/dev/null
echo "  PASS: transitive re-exports check, compile & prove cleanly"

echo "=== 5. Negative Diagnostics (private, missing, wildcard, empty, collisions, cycles) ==="
mkdir -p "$TMP/neg"
cat > "$TMP/neg/src_a.hydro" << 'EOF'
region text
function hidden(): u64
	return 1
end
export function dup(): u64
	return 10
end
end
EOF
cat > "$TMP/neg/src_b.hydro" << 'EOF'
region text
export function dup(): u64
	return 20
end
end
EOF

# 5a. Ordinary import remains private
cat > "$TMP/neg/priv_imp_use.hydro" << EOF
import "$TMP/p1/ui.hydro" as ui
region text
export function f(): u64
	return ui.secret.leak()
end
end
EOF
expect_fail "private_import" "$TMP/neg/priv_imp_use.hydro" "unknown"

# 5b. Re-export private symbol
cat > "$TMP/neg/reexp_priv.hydro" << 'EOF'
export from "src_a.hydro" { hidden }
EOF
expect_fail "reexp_private" "$TMP/neg/reexp_priv.hydro" "cannot re-export private symbol 'hidden'"

# 5c. Missing symbol
cat > "$TMP/neg/reexp_miss.hydro" << 'EOF'
export from "src_a.hydro" { nonexistent }
EOF
expect_fail "reexp_missing" "$TMP/neg/reexp_miss.hydro" "not found"

# 5d. Wildcard rejected
cat > "$TMP/neg/reexp_wild.hydro" << 'EOF'
export from "src_a.hydro" { * }
EOF
expect_fail "reexp_wildcard" "$TMP/neg/reexp_wild.hydro" "wildcard re-export is not allowed"

# 5e. Empty export list rejected
cat > "$TMP/neg/reexp_empty.hydro" << 'EOF'
export from "src_a.hydro" { }
EOF
expect_fail "reexp_empty" "$TMP/neg/reexp_empty.hydro" "empty export list"

# 5f. Collision between two export from
cat > "$TMP/neg/col_two.hydro" << 'EOF'
export from "src_a.hydro" { dup }
export from "src_b.hydro" { dup }
EOF
expect_fail "collision_two_reexp" "$TMP/neg/col_two.hydro" "re-export collision for symbol 'dup'"

# 5g. Collision between export from and local declaration
cat > "$TMP/neg/col_local.hydro" << 'EOF'
export from "src_a.hydro" { dup }
region text
export function dup(): u64
	return 30
end
end
EOF
expect_fail "collision_local" "$TMP/neg/col_local.hydro" "re-export collision for symbol 'dup'"

# 5h. Collision between export import alias and export from
cat > "$TMP/neg/col_mod.hydro" << 'EOF'
export import "src_b.hydro" as dup
export from "src_a.hydro" { dup }
EOF
expect_fail "collision_mod_alias" "$TMP/neg/col_mod.hydro" "re-export collision for symbol 'dup'"

# 5i. Cycle with import chain
cat > "$TMP/neg/cyc_a.hydro" << 'EOF'
export from "cyc_b.hydro" { x }
EOF
cat > "$TMP/neg/cyc_b.hydro" << 'EOF'
export from "cyc_a.hydro" { x }
EOF
expect_fail "reexp_cycle" "$TMP/neg/cyc_a.hydro" "import chain:"

echo "ALL #330 RE-EXPORT TESTS PASSED!"
