#!/usr/bin/env bash
# tests/test_resolve.sh — Verify std/ auto-resolution, sapphire.toml [packages],
# project-root fallback, .. escape rejection, and negative TOML diagnostics
# across both self-hosted ./sapphire and C17 ./bootstrap/sapphire.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
SEED="$ROOT/bootstrap/sapphire"

TMP="$(mktemp -d /tmp/opencode/sapphire_resolve.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Automatic std/ resolution from outside repo (ZERO -I flags) ==="
mkdir -p "$TMP/isolated"
cat > "$TMP/isolated/use_std.asm" <<'EOF'
import "std/abi/linux.asm" as lsys
import "std/mem.hydro" as mem
qword lsys.AT_FDCWD
emit mem.text
EOF

(
    cd "$TMP/isolated"
    "$KY" build --target aapcs64 use_std.asm -o out_sh.bin
    "$SEED" build --target aapcs64 use_std.asm -o out_c17.bin
    cmp out_sh.bin out_c17.bin
    "$KY" build --target sysv_x64 use_std.asm -o out_sh_x64.bin
    "$SEED" build --target sysv_x64 use_std.asm -o out_c17_x64.bin
    cmp out_sh_x64.bin out_c17_x64.bin
)
echo "PASS: std/ auto-resolves from /tmp with zero -I flags (C17 == selfhost on aapcs64 + sysv_x64)"

echo "=== 2. sapphire.toml upward discovery & [packages] resolution ==="
mkdir -p "$TMP/proj/vendor/mathlib" "$TMP/proj/src/sub"
cat > "$TMP/proj/sapphire.toml" <<'EOF'
# Project manifest
[packages]
math = "vendor/mathlib"   # inline comment
EOF
cat > "$TMP/proj/vendor/mathlib/consts.asm" <<'EOF'
MAGIC = 0x12345678
EOF
cat > "$TMP/proj/src/sub/app.asm" <<'EOF'
import "math/consts.asm" as m
import "std/abi/linux.asm" as lsys
dword m.MAGIC
dword lsys.STDOUT
EOF

(
    cd "$TMP/proj/src/sub"
    "$KY" build --target aapcs64 app.asm -o "$TMP/proj_sh.bin"
    "$SEED" build --target aapcs64 app.asm -o "$TMP/proj_c17.bin"
    cmp "$TMP/proj_sh.bin" "$TMP/proj_c17.bin"
)
echo "PASS: upward sapphire.toml discovery + [packages] resolution matches C17 == selfhost"

echo "=== 3. Project root fallback (from invocation CWD without sapphire.toml) ==="
mkdir -p "$TMP/cwdproj/lib" "$TMP/cwdproj/apps"
cat > "$TMP/cwdproj/lib/val.asm" <<'EOF'
V = 0xCAFEBABE
EOF
cat > "$TMP/cwdproj/apps/main.asm" <<'EOF'
import "lib/val.asm" as v
dword v.V
EOF

(
    cd "$TMP/cwdproj"
    "$KY" build --target sysv_x64 apps/main.asm -o "$TMP/cwd_sh.bin"
    "$SEED" build --target sysv_x64 apps/main.asm -o "$TMP/cwd_c17.bin"
    cmp "$TMP/cwd_sh.bin" "$TMP/cwd_c17.bin"
)
echo "PASS: invocation CWD acts as project root fallback with zero -I flags"

echo "=== 4. Security: reject '..' traversal in std/ and [packages] ==="
cat > "$TMP/proj/src/sub/escape_std.asm" <<'EOF'
import "std/../README.md" as x
EOF
cat > "$TMP/proj/src/sub/escape_pkg.asm" <<'EOF'
import "math/../mathlib/consts.asm" as x
EOF

(
    cd "$TMP/proj/src/sub"
    ! "$KY" build --target aapcs64 escape_std.asm -o "$TMP/bad1.bin" 2>/dev/null
    ! "$SEED" build --target aapcs64 escape_std.asm -o "$TMP/bad1.bin" 2>/dev/null
    ! "$KY" build --target aapcs64 escape_pkg.asm -o "$TMP/bad2.bin" 2>/dev/null
    ! "$SEED" build --target aapcs64 escape_pkg.asm -o "$TMP/bad2.bin" 2>/dev/null
)
echo "PASS: '..' traversal in std/ and [packages] rejected by both selfhost and C17"

echo "=== 5. Negative sapphire.toml syntax & policy checks ==="
neg_toml() {
    local name="$1"
    local body="$2"
    local d="$TMP/neg_$name"
    mkdir -p "$d"
    printf '%s\n' "$body" > "$d/sapphire.toml"
    printf 'nop\n' > "$d/ok.asm"
    if (cd "$d" && "$KY" build --target sysv_x64 ok.asm -o out.bin 2>/dev/null); then
        echo "FAIL: selfhost accepted invalid sapphire.toml ($name)"; exit 1
    fi
    if (cd "$d" && "$SEED" build --target sysv_x64 ok.asm -o out.bin 2>/dev/null); then
        echo "FAIL: C17 seed accepted invalid sapphire.toml ($name)"; exit 1
    fi
}

neg_toml "unknown_section" '[other]'
neg_toml "top_level_kv" 'foo = "bar"'
neg_toml "reserved_std" $'[packages]\nstd = "my_std"'
neg_toml "abs_path" $'[packages]\nfoo = "/etc"'
neg_toml "dup_key" $'[packages]\nfoo = "a"\nfoo = "b"'
neg_toml "dup_section" $'[packages]\nfoo = "a"\n[packages]\nbar = "b"'
neg_toml "unclosed_quote" $'[packages]\nfoo = "bar'
neg_toml "trailing_garbage" $'[packages]\nfoo = "bar" baz'

echo "PASS: All 8 negative sapphire.toml cases rejected identically by selfhost and C17!"

echo "=== 6. CLI I/O error handling (directory input, -o /dev/full) ==="
mkdir -p "$TMP/io_dir"
if "$KY" build --target sysv_x64 "$TMP/io_dir" -o "$TMP/io_dir_out.bin" 2>/dev/null; then
    echo "FAIL: selfhost assembled a directory as input"; exit 1
fi
if [ -e "$TMP/io_dir_out.bin" ]; then
    echo "FAIL: selfhost created output file after directory input error"; exit 1
fi
if [ -w /dev/full ]; then
    printf 'nop\n' > "$TMP/io_ok.asm"
    if "$KY" build --target sysv_x64 "$TMP/io_ok.asm" -o /dev/full 2>/dev/null; then
        echo "FAIL: selfhost silently succeeded writing to /dev/full"; exit 1
    fi
fi
echo "PASS: CLI I/O errors (directory input, /dev/full) fail cleanly"

echo "=== 7. Uncapped [packages] (>64 entries, dynamic growth & duplicate check) ==="
mkdir -p "$TMP/bigpkg/pkgs/p001" "$TMP/bigpkg/pkgs/p065" "$TMP/bigpkg/pkgs/p130"
{
    echo "[packages]"
    for i in $(seq -w 1 130); do
        echo "pkg$i = \"pkgs/p$i\""
    done
} > "$TMP/bigpkg/sapphire.toml"
echo "V1 = 0x11111111" > "$TMP/bigpkg/pkgs/p001/c.asm"
echo "V65 = 0x65656565" > "$TMP/bigpkg/pkgs/p065/c.asm"
echo "V130 = 0x13001300" > "$TMP/bigpkg/pkgs/p130/c.asm"
cat > "$TMP/bigpkg/main.asm" <<'EOF'
import "pkg001/c.asm" as p1
import "pkg065/c.asm" as p65
import "pkg130/c.asm" as p130
dword p1.V1
dword p65.V65
dword p130.V130
EOF
(
    cd "$TMP/bigpkg"
    "$KY" build --target sysv_x64 main.asm -o "$TMP/bigpkg.bin"
)
expected_hex="111111116565656500130013"
actual_hex="$(od -An -tx1 -v "$TMP/bigpkg.bin" | tr -d ' \n')"
if [ "$actual_hex" != "$expected_hex" ]; then
    echo "FAIL: bigpkg.bin bytes mismatch (got $actual_hex, expected $expected_hex)"; exit 1
fi
# Verify duplicate after >64 entries is still rejected
mkdir -p "$TMP/bigpkg_dup"
cp "$TMP/bigpkg/sapphire.toml" "$TMP/bigpkg_dup/sapphire.toml"
echo 'pkg065 = "pkgs/other"' >> "$TMP/bigpkg_dup/sapphire.toml"
printf 'nop\n' > "$TMP/bigpkg_dup/ok.asm"
if (cd "$TMP/bigpkg_dup" && "$KY" build --target sysv_x64 ok.asm -o out.bin 2>/dev/null); then
    echo "FAIL: selfhost accepted duplicate package beyond 64 entries"; exit 1
fi
echo "PASS: 130-entry [packages] dynamically grows & resolves cleanly (no 64-entry cap)"
