#!/usr/bin/env bash
# Dedicated regression suite for the Sapphire half of #331:
# scoped package manifests, [package] sapphire entries, transitive local
# dependencies, bare imports, isolation, diagnostics, and manifest relocation.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/sapphire_packages_331.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
PASS=0
pass() { echo "  [PASS] $*"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $*" >&2; exit 1; }
[ -x "$SAPPHIRE" ] || fail "sapphire binary not executable: $SAPPHIRE"
hex_of() { od -An -tx1 -v "$1" | tr -d ' \n'; }

make_workspace() {
	local p="$1"
	mkdir -p "$p/libs/a" "$p/libs/b" "$p/libs/shared" "$p/libs/a-util" "$p/libs/b-util"
	cat > "$p/sapphire.toml" <<'TOML'
[packages]
liba = "libs/a"
libb = "libs/b"
TOML
	cat > "$p/libs/a/sapphire.toml" <<'TOML'
[package]
sapphire = "lib.asm"
hydro = "lib.hydro"
[packages]
self = "."
shared = "../shared"
util = "../a-util"
TOML
	cat > "$p/libs/b/sapphire.toml" <<'TOML'
[package]
sapphire = "lib.asm"
hydro = "lib.hydro"
[packages]
shared = "../shared"
util = "../b-util"
TOML
	cat > "$p/libs/shared/sapphire.toml" <<'TOML'
[package]
sapphire = "shared.asm"
TOML
	printf 'SHARED_FLAG = 7\n' > "$p/libs/shared/shared.asm"
	printf 'A_UTIL = 11\n' > "$p/libs/a-util/u.asm"
	printf 'B_UTIL = 22\n' > "$p/libs/b-util/u.asm"
	cat > "$p/libs/a/lib.asm" <<'ASM'
import "util/u.asm" as u
import "shared" as s
import "self/extra.asm" as own
A_VAL = 91 + own.EXTRA + u.A_UTIL + s.SHARED_FLAG
ASM
	printf 'EXTRA = 9\n' > "$p/libs/a/extra.asm"
	cat > "$p/libs/b/lib.asm" <<'ASM'
import "util/u.asm" as u
import "shared" as s
B_VAL = 200 + u.B_UTIL + s.SHARED_FLAG
ASM
	cat > "$p/main.asm" <<'ASM'
import "liba" as a
import "libb" as b
dword a.A_VAL
dword b.B_VAL
ASM
}

echo "=== 1. Transitive local packages, bare entries, root + nested cwd, both targets ==="
P="$TMP/proj"; make_workspace "$P"
mkdir -p "$P/work/sub"
for tgt in sysv_x64 aapcs64; do
	(cd "$P" && "$SAPPHIRE" build --target "$tgt" main.asm -o "root_${tgt}.bin")
	[ "$(hex_of "$P/root_${tgt}.bin")" = "76000000e5000000" ] || fail "$tgt: root build bytes wrong: $(hex_of "$P/root_${tgt}.bin")"
	(cd "$P/work/sub" && "$SAPPHIRE" build --target "$tgt" ../../main.asm -o "$P/nested_${tgt}.bin")
	cmp -s "$P/root_${tgt}.bin" "$P/nested_${tgt}.bin" || fail "$tgt: nested cwd differs from root build"
	(cd "$P" && "$SAPPHIRE" check --target "$tgt" main.asm >/dev/null)
done
pass "library packages resolve local deps relative to their manifests from root and nested cwd on sysv_x64 + aapcs64"

echo "=== 2. Equivalent package paths identify the same module (single module in --map) ==="
sed -i 's|shared = "../shared"|shared = "../shared/."|' "$P/libs/b/sapphire.toml"
(cd "$P" && "$SAPPHIRE" build --target sysv_x64 main.asm -o equiv.bin -m equiv.map)
[ "$(hex_of "$P/equiv.bin")" = "76000000e5000000" ] || fail "equivalent package path changed bytes"
[ "$(grep -c '^module .*shared.asm' "$P/equiv.map")" -eq 1 ] || fail "shared.asm module was parsed more than once"
pass "canonically equivalent package paths resolve to one shared module"

echo "=== 3. Package-local aliases do not leak to host; explicit subpaths keep working ==="
cat > "$P/bare_leak.asm" <<'ASM'
import "shared" as s
dword s.SHARED_FLAG
ASM
cat > "$P/util_leak.asm" <<'ASM'
import "util/u.asm" as u
dword u.A_UTIL
ASM
(cd "$P" && "$SAPPHIRE" build --target sysv_x64 bare_leak.asm -o leak1.bin >/dev/null 2>&1) && fail "package-local 'shared' alias leaked into host"
(cd "$P" && "$SAPPHIRE" build --target sysv_x64 util_leak.asm -o leak2.bin >/dev/null 2>&1) && fail "package-local 'util' alias leaked into host"
cat > "$P/explicit.asm" <<'ASM'
import "liba/lib.asm" as a
import "liba/extra.asm" as e
dword a.A_VAL
dword e.EXTRA
ASM
(cd "$P" && "$SAPPHIRE" build --target sysv_x64 explicit.asm -o explicit.bin)
[ "$(hex_of "$P/explicit.bin")" = "7600000009000000" ] || fail "explicit package subpath bytes wrong: $(hex_of "$P/explicit.bin")"
pass "host sees only its direct [packages] mappings; explicit subpaths remain supported"

# The common dependency must not inherit the first consumer's private util alias.
cp "$P/libs/shared/shared.asm" "$TMP/shared.orig"
printf 'import "util/u.asm" as inherited\nSHARED_FLAG = 7\n' > "$P/libs/shared/shared.asm"
if (cd "$P" && "$SAPPHIRE" build --target sysv_x64 main.asm -o inherited.bin 2> inherited.err); then
	fail "a dependency inherited its consumer's private package mapping"
fi
grep -q 'shared.asm:' "$P/inherited.err" || fail "missing diagnostic in common dependency"
cp "$TMP/shared.orig" "$P/libs/shared/shared.asm"

echo "=== 4. Moving an entry file requires only the owning manifest edit ==="
cp "$P/main.asm" "$P/main.before.asm"
mv "$P/libs/a/lib.asm" "$P/libs/a/entry2.asm"
sed -i 's|sapphire = "lib.asm"|sapphire = "entry2.asm"|' "$P/libs/a/sapphire.toml"
(cd "$P" && "$SAPPHIRE" build --target sysv_x64 main.asm -o moved.bin)
cmp -s "$P/main.asm" "$P/main.before.asm" || fail "host root changed during entry relocation"
[ "$(hex_of "$P/moved.bin")" = "76000000e5000000" ] || fail "moved entry changed bytes"
pass "moving an entry file needs only its package manifest edit"

echo "=== 5. Explicit paths, std/, and -I interact deterministically ==="
mkdir -p "$P/incdir" "$P/explicit_sub"
printf 'EXTRA_E = 44\n' > "$P/incdir/extlib.asm"
printf 'V = 33\n' > "$P/explicit_sub/v.asm"
cat > "$P/mix.asm" <<'ASM'
import "std/abi/linux.asm" as lsys
import "liba" as a
import "explicit_sub/v.asm" as v
import "extlib.asm" as e
dword lsys.STDOUT
dword a.A_VAL
dword v.V
dword e.EXTRA_E
ASM
(cd "$P" && "$SAPPHIRE" build --target sysv_x64 -I incdir mix.asm -o mix.bin)
[ "$(hex_of "$P/mix.bin")" = "0100000076000000210000002c000000" ] || fail "std/-I/package mix bytes wrong: $(hex_of "$P/mix.bin")"
pass "explicit paths, package entries, std/ and -I compose without changing existing behavior"

echo "=== 6. Diagnostics: missing entry, missing entry file, cycle, duplicate binding ==="
DG="$TMP/diag"; mkdir -p "$DG/noentproj/noent" "$DG/badproj/badentry" "$DG/cycproj/cyc1" "$DG/cycproj/cyc2" "$DG/dupproj"
cat > "$DG/noentproj/sapphire.toml" <<'TOML'
[packages]
noent = "noent"
TOML
cat > "$DG/noentproj/noent/sapphire.toml" <<'TOML'
[packages]
x = "inner"
TOML
printf 'X = 1\n' > "$DG/noentproj/noent/x.asm"
cat > "$DG/noentproj/bare_noent.asm" <<'ASM'
import "noent" as n
dword n.X
ASM
cat > "$DG/noentproj/explicit_noent.asm" <<'ASM'
import "noent/x.asm" as n
dword n.X
ASM
(cd "$DG/noentproj" && "$SAPPHIRE" build --target sysv_x64 bare_noent.asm -o o1.bin 2> noent.err) && fail "missing package entry accepted"
grep -Fq "package 'noent' has no sapphire entry" "$DG/noentproj/noent.err" || fail "missing-entry diagnostic wording"
grep -Fq "noent/sapphire.toml" "$DG/noentproj/noent.err" || fail "missing-entry diagnostic missing manifest path"
grep -Fq "bare_noent.asm:1:" "$DG/noentproj/noent.err" || fail "missing-entry diagnostic missing location"
(cd "$DG/noentproj" && "$SAPPHIRE" build --target sysv_x64 explicit_noent.asm -o explicit_noent.bin) || fail "explicit subpath with entry-less manifest failed"

cat > "$DG/badproj/sapphire.toml" <<'TOML'
[packages]
badentry = "badentry"
TOML
cat > "$DG/badproj/badentry/sapphire.toml" <<'TOML'
[package]
sapphire = "nope.asm"
TOML
cat > "$DG/badproj/bare_badentry.asm" <<'ASM'
import "badentry" as b
dword 1
ASM
(cd "$DG/badproj" && "$SAPPHIRE" build --target sysv_x64 bare_badentry.asm -o o2.bin 2> badentry.err) && fail "missing entry file accepted"
grep -Fq "sapphire entry 'nope.asm' not found" "$DG/badproj/badentry.err" || fail "missing-entry-file diagnostic wording"
grep -Fq "badentry/sapphire.toml" "$DG/badproj/badentry.err" || fail "missing-entry-file diagnostic missing manifest path"

cat > "$DG/cycproj/sapphire.toml" <<'TOML'
[packages]
c1 = "cyc1"
TOML
cat > "$DG/cycproj/cyc1/sapphire.toml" <<'TOML'
[package]
sapphire = "m.asm"
[packages]
c2 = "../cyc2"
TOML
cat > "$DG/cycproj/cyc2/sapphire.toml" <<'TOML'
[package]
sapphire = "m.asm"
[packages]
c1 = "../cyc1"
TOML
printf 'C1 = 1\n' > "$DG/cycproj/cyc1/m.asm"
printf 'C2 = 2\n' > "$DG/cycproj/cyc2/m.asm"
printf 'nop\n' > "$DG/cycproj/ok.asm"
(cd "$DG/cycproj" && "$SAPPHIRE" build --target sysv_x64 ok.asm -o cyc.bin 2> cycle.err) && fail "package manifest cycle accepted"
grep -Fq "package manifest dependency cycle:" "$DG/cycproj/cycle.err" || fail "cycle diagnostic wording"
grep -Fq "cyc1/sapphire.toml" "$DG/cycproj/cycle.err" || fail "cycle diagnostic missing cyc1 manifest path"
grep -Fq "cyc2/sapphire.toml" "$DG/cycproj/cycle.err" || fail "cycle diagnostic missing cyc2 manifest path"
grep -Fq "cyc1/sapphire.toml -> cyc2/sapphire.toml -> cyc1/sapphire.toml" "$DG/cycproj/cycle.err" || fail "cycle diagnostic missing dependency chain"

cat > "$DG/dupproj/sapphire.toml" <<'TOML'
[packages]
a = "one"
a = "two"
TOML
printf 'nop\n' > "$DG/dupproj/ok.asm"
(cd "$DG/dupproj" && "$SAPPHIRE" build --target sysv_x64 ok.asm -o dup.bin 2> dup.err) && fail "duplicate package binding accepted"
grep -Fq "duplicate package name in sapphire.toml" "$DG/dupproj/dup.err" || fail "duplicate binding diagnostic wording"
grep -Fq "sapphire.toml:3:" "$DG/dupproj/dup.err" || fail "duplicate binding diagnostic missing manifest location"
pass "missing entries, missing entry files, cycles and duplicate bindings report manifest paths and dependency chains"

echo "=== 7. Package manifest entry is rejected when it escapes the package ==="
ESC="$TMP/esc"; mkdir -p "$ESC/pkg"
cat > "$ESC/sapphire.toml" <<'TOML'
[packages]
pkg = "pkg"
TOML
cat > "$ESC/pkg/sapphire.toml" <<'TOML'
[package]
sapphire = "../outside.asm"
TOML
printf 'OUT = 1\n' > "$ESC/outside.asm"
printf 'import "pkg" as p\ndword 1\n' > "$ESC/main.asm"
(cd "$ESC" && "$SAPPHIRE" build --target sysv_x64 main.asm -o o.bin 2> esc.err) && fail "escaping package entry accepted"
grep -Fq "package entry path must stay inside its package directory" "$ESC/esc.err" || fail "escaping entry diagnostic missing"
pass "package entry paths are constrained to their package directory"

echo "=== Results: $PASS passed ==="
