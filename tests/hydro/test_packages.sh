#!/usr/bin/env bash
# tests/hydro/test_packages.sh — Issue #331 (Hydro half): Local package entry points & transitive dependencies
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="$ROOT/sapphire"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_packages.XXXXXX")"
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

HYDRO_RUN() {
	if [ -n "$X64_MODE" ]; then
		"${X64_RUNNER[@]}" "$TMP/hydro_x64" "$@"
	else
		"${A64_RUNNER[@]}" "$TMP/hydro_a64" "$@"
	fi
}

expect_fail() {
	local label="$1"
	local dir="$2"
	local file="$3"
	local want="$4"
	local out=""
	set +e
	out="$(cd "$dir" && HYDRO_RUN check "$file" 2>&1)"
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

echo "=== 1. Transitive local packages, diamond identity, alias isolation, root & nested CWD ==="
mkdir -p "$TMP/proj/libs/a/src" "$TMP/proj/libs/b/src" "$TMP/proj/libs/core/src" \
	"$TMP/proj/libs/util_a" "$TMP/proj/libs/util_b" "$TMP/proj/nested/deep" "$TMP/proj/inc_dir"

# Host maps ONLY lib_a and lib_b (NOT core, NOT util_a, NOT util_b)
cat > "$TMP/proj/sapphire.toml" << 'EOF'
[packages]
lib_a = "libs/a"
lib_b = "libs/b"
EOF

cat > "$TMP/proj/libs/core/sapphire.toml" << 'EOF'
[package]
hydro = "src/core.hydro"
EOF

cat > "$TMP/proj/libs/core/src/core.hydro" << 'EOF'
export struct Token
	kind: u64
	weight: u64
end

region text
export function Token.total(self: *const Token): u64
	return self.kind + self.weight
end
end
EOF

cat > "$TMP/proj/libs/util_a/sapphire.toml" << 'EOF'
[package]
hydro = "util.hydro"
EOF

cat > "$TMP/proj/libs/util_a/util.hydro" << 'EOF'
export const BONUS: u64 = 10
EOF

cat > "$TMP/proj/libs/util_b/sapphire.toml" << 'EOF'
[package]
hydro = "util.hydro"
EOF

cat > "$TMP/proj/libs/util_b/util.hydro" << 'EOF'
export const BONUS: u64 = 20
EOF

cat > "$TMP/proj/libs/a/sapphire.toml" << 'EOF'
[package]
hydro = "src/a.hydro"

[packages]
core = "../core"
util = "../util_a"
EOF

cat > "$TMP/proj/libs/a/src/extra.hydro" << 'EOF'
export const EXTRA: u64 = 2
EOF

cat > "$TMP/proj/libs/a/src/a.hydro" << 'EOF'
import "core" as c
import "util" as u
export from "core" { Token }

region text
export function bonus_a(t: *const c.Token): u64
	return t:total() + u.BONUS
end
end
EOF

cat > "$TMP/proj/libs/b/sapphire.toml" << 'EOF'
[package]
hydro = "src/b.hydro"

[packages]
core = "../core"
util = "../util_b"
EOF

cat > "$TMP/proj/libs/b/src/b.hydro" << 'EOF'
import "core" as c
import "util" as u

region text
export function bonus_b(t: *const c.Token): u64
	return t:total() + u.BONUS
end
end
EOF

# Local relative file & -I file to test interaction with packages & std/
cat > "$TMP/proj/local_helper.hydro" << 'EOF'
export const LOCAL_K: u64 = 3
EOF

cat > "$TMP/proj/inc_dir/inc_helper.hydro" << 'EOF'
export const INC_K: u64 = 4
EOF

cat > "$TMP/proj/app.hydro" << 'EOF'
import "lib_a" as a
import "lib_b" as b
import "lib_a/src/extra.hydro" as ex
import "./local_helper.hydro" as loc
import "inc_helper.hydro" as inc
import "std/abi/linux.asm" as linux

region text
export function run_app(): u64
	// Diamond identity: a.Token IS core.Token, accepted directly by b.bonus_b without cast
	local tok: a.Token = { kind = 1, weight = 2 }
	// a.bonus_a = 3 + 10 = 13; b.bonus_b = 3 + 20 = 23; ex.EXTRA = 2; loc = 3; inc = 4
	local s: u64 = a.bonus_a(&tok) + b.bonus_b(&tok) + ex.EXTRA + loc.LOCAL_K + inc.INC_K
	if linux.SYS_EXIT_GROUP == 0 then return 0 end
	return s
end
end
EOF

# 1a. Check & compile with --plan from project root
(cd "$TMP/proj" && HYDRO_RUN check -S "$ROOT/std" -I inc_dir app.hydro >/dev/null)
(cd "$TMP/proj" && HYDRO_RUN compile --reproducible -S "$ROOT/std" -I inc_dir app.hydro -o "$TMP/app_root.asm" --plan "$TMP/plan_root.json")
if [ -n "$A64_MODE" ] && [ -n "$X64_MODE" ]; then
	(cd "$TMP/proj" && "${A64_RUNNER[@]}" "$TMP/hydro_a64" compile --reproducible -S "$ROOT/std" -I inc_dir app.hydro -o "$TMP/app_root_a64.asm")
	cmp "$TMP/app_root.asm" "$TMP/app_root_a64.asm"
fi
grep -q 'libs/core/src/core.hydro' "$TMP/plan_root.json"
grep -q 'libs/a/src/a.hydro' "$TMP/plan_root.json"
grep -q 'libs/b/src/b.hydro' "$TMP/plan_root.json"
echo "  PASS: project-root check, compile, byte-identical output & --plan resolved inputs"

# 1b. Check & compile from nested working directory
(cd "$TMP/proj/nested/deep" && HYDRO_RUN check -S "$ROOT/std" -I ../../inc_dir ../../app.hydro >/dev/null)
(cd "$TMP/proj/nested/deep" && HYDRO_RUN compile --reproducible -S "$ROOT/std" -I ../../inc_dir ../../app.hydro -o "$TMP/app_nested.asm" --plan "$TMP/plan_nested.json")
grep -q 'libs/core/src/core.hydro' "$TMP/plan_nested.json"
echo "  PASS: nested working directory check, compile & --plan"

# 1c. Verify --graph compilation can access resolved input paths for package & generated re-export imports
mkdir -p "$TMP/graph_out"
(cd "$TMP/proj" && HYDRO_RUN compile --graph --out-dir "$TMP/graph_out" -S "$ROOT/std" -I inc_dir app.hydro)
echo "  PASS: --graph compile succeeded across package entries and generated export-from imports"

echo "=== 2. Package-local aliases do NOT leak into host ==="
cat > "$TMP/proj/leak.hydro" << 'EOF'
import "core" as c
region text
export function f(): u64
	return 0
end
end
EOF
expect_fail "no_leak_transitive" "$TMP/proj" "leak.hydro" "cannot open imported file"

echo "=== 3. Move entry file requires ONLY manifest edit in owning package ==="
mkdir -p "$TMP/proj/libs/core/v2"
mv "$TMP/proj/libs/core/src/core.hydro" "$TMP/proj/libs/core/v2/entry.hydro"
cat > "$TMP/proj/libs/core/sapphire.toml" << 'EOF'
[package]
hydro = "v2/entry.hydro"
EOF
(cd "$TMP/proj" && HYDRO_RUN check -S "$ROOT/std" -I inc_dir app.hydro >/dev/null)
(cd "$TMP/proj/nested/deep" && HYDRO_RUN check -S "$ROOT/std" -I ../../inc_dir ../../app.hydro >/dev/null)
echo "  PASS: moved core entry with manifest-only edit (root & nested CWD)"

echo "=== 4. Negative Diagnostics (missing entry, missing file, ambiguous key, reserved std, cycle) ==="
mkdir -p "$TMP/neg/no_entry/pkg" "$TMP/neg/miss_file/pkg" "$TMP/neg/dup_key" "$TMP/neg/res_std" \
	"$TMP/neg/cyc/p1" "$TMP/neg/cyc/p2"

# 4a. Missing [package] hydro entry
cat > "$TMP/neg/no_entry/sapphire.toml" << 'EOF'
[packages]
p = "pkg"
EOF
cat > "$TMP/neg/no_entry/pkg/sapphire.toml" << 'EOF'
[package]
sapphire = "main.asm"
EOF
cat > "$TMP/neg/no_entry/app.hydro" << 'EOF'
import "p" as p
EOF
expect_fail "missing_hydro_entry" "$TMP/neg/no_entry" "app.hydro" "does not declare \[package\] hydro entry"

# 4b. Declared hydro entry file does not exist
cat > "$TMP/neg/miss_file/sapphire.toml" << 'EOF'
[packages]
p = "pkg"
EOF
cat > "$TMP/neg/miss_file/pkg/sapphire.toml" << 'EOF'
[package]
hydro = "does_not_exist.hydro"
EOF
cat > "$TMP/neg/miss_file/app.hydro" << 'EOF'
import "p" as p
EOF
expect_fail "missing_entry_file" "$TMP/neg/miss_file" "app.hydro" "not found (declared in"

# 4c. Duplicate / ambiguous binding in [packages]
cat > "$TMP/neg/dup_key/sapphire.toml" << 'EOF'
[packages]
p = "a"
p = "b"
EOF
cat > "$TMP/neg/dup_key/app.hydro" << 'EOF'
import "p" as p
EOF
expect_fail "ambiguous_pkg_key" "$TMP/neg/dup_key" "app.hydro" "duplicate/ambiguous key in manifest"

# 4d. Reserved 'std' in [packages]
cat > "$TMP/neg/res_std/sapphire.toml" << 'EOF'
[packages]
std = "fake_std"
EOF
cat > "$TMP/neg/res_std/app.hydro" << 'EOF'
import "foo" as f
EOF
expect_fail "reserved_std_pkg" "$TMP/neg/res_std" "app.hydro" "reserved package name 'std'"

# 4e. Package cycle with dependency chain
cat > "$TMP/neg/cyc/sapphire.toml" << 'EOF'
[packages]
p1 = "p1"
EOF
cat > "$TMP/neg/cyc/p1/sapphire.toml" << 'EOF'
[package]
hydro = "a.hydro"
[packages]
p2 = "../p2"
EOF
cat > "$TMP/neg/cyc/p1/a.hydro" << 'EOF'
import "p2" as b
EOF
cat > "$TMP/neg/cyc/p2/sapphire.toml" << 'EOF'
[package]
hydro = "b.hydro"
[packages]
p1 = "../p1"
EOF
cat > "$TMP/neg/cyc/p2/b.hydro" << 'EOF'
import "p1" as a
EOF
cat > "$TMP/neg/cyc/app.hydro" << 'EOF'
import "p1" as p1
EOF
expect_fail "pkg_cycle" "$TMP/neg/cyc" "app.hydro" "import chain:"

echo "ALL #331 HYDRO PACKAGE TESTS PASSED!"
