#!/usr/bin/env bash
# tests/test_addr_region_emit_and_hydro_depfile.sh — Verify:
#   1. Sapphire `emit` of pure-reserve/align/label regions inside `region ..., address=<expr>`
#      (and rejection of non-nobits statements emitted inside `address=`)
#   2. Hydro `compile -MF <depfile> [-MT <target>]` deduplicated Make depfile generation
#   3. Hydro direct `std/os/fs.asm::dir_walk_*` FFI via facade `// hydro:` annotations
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
HYDRO="${HYDRO:-./hydro}"

TMP=$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_core_up.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Sapphire emit inside address= region (x64 + a64 + negative check) ==="
cat > "$TMP/bss_mod.asm" <<'EOF'
module_version 1, 0, 0
region bss, nobits
	align 16
buf_a:
	reserve u8[64]
buf_b:
	reserve u64[4]
end
region bad_code
	ret
end
EOF

cat > "$TMP/good.asm" <<EOF
import "$TMP/bss_mod.asm" as m
org 0x400000
_start:
	nop
text_end:
region bss, nobits, address=text_end
	emit m.bss
mem_end:
end
assert m.buf_a == ((text_end + 15) & ~15)
assert m.buf_b == m.buf_a + 64
assert mem_end == m.buf_b + 32
EOF

cat > "$TMP/bad.asm" <<EOF
import "$TMP/bss_mod.asm" as m
org 0x400000
_start:
	nop
text_end:
region bss, nobits, address=text_end
	emit m.bad_code
mem_end:
end
EOF

./sapphire build --target sysv_x64 "$TMP/good.asm" -o "$TMP/good_x64.bin"
./sapphire build --target aapcs64  "$TMP/good.asm" -o "$TMP/good_a64.bin"
if ./sapphire build --target sysv_x64 "$TMP/bad.asm" -o "$TMP/bad.bin" 2>"$TMP/bad.err"; then
	echo "FAIL: bad emit inside address= unexpectedly succeeded" >&2
	exit 1
fi
grep -q "unsupported statement inside 'address=' region" "$TMP/bad.err"

cat > "$TMP/reemit_before.asm" <<EOF
import "$TMP/bss_mod.asm" as m
org 0x400000
_start:
	nop
emit m.bss
text_end:
region overlay, nobits, address=0x500000
	emit m.bss
end
EOF
if ./sapphire build --target sysv_x64 "$TMP/reemit_before.asm" -o "$TMP/reemit1.bin" 2>"$TMP/reemit1.err"; then
	echo "FAIL: re-emitting already-emitted region inside address= (before) unexpectedly succeeded" >&2
	exit 1
fi
grep -q "already been emitted" "$TMP/reemit1.err"

cat > "$TMP/reemit_after.asm" <<EOF
import "$TMP/bss_mod.asm" as m
org 0x400000
_start:
	nop
region overlay, nobits, address=0x500000
	emit m.bss
end
emit m.bss
EOF
if ./sapphire build --target sysv_x64 "$TMP/reemit_after.asm" -o "$TMP/reemit2.bin" 2>"$TMP/reemit2.err"; then
	echo "FAIL: re-emitting already-emitted region inside address= (after) unexpectedly succeeded" >&2
	exit 1
fi
grep -q "region already emitted; cannot emit inside 'address=' region" "$TMP/reemit2.err"
echo "PASS: emit inside address= region verified on x64 & a64 (code & duplicate emit rejected)."

echo "=== 2. Hydro compile -MF <depfile> [-MT <target>] ==="
"$HYDRO" compile --reproducible tools/bifrost/ui2d.hydro -o "$TMP/ui2d.asm" -MF "$TMP/ui2d.d" -MT custom/target.asm
test -f "$TMP/ui2d.d"
grep -q "^custom/target\.asm: tools/bifrost/ui2d\.hydro " "$TMP/ui2d.d"
grep -q "std/bifrost/types\.asm" "$TMP/ui2d.d"
grep -q "std/bifrost/bifrost\.asm" "$TMP/ui2d.d"
# Default target without -MT must use -o path
"$HYDRO" compile --reproducible tools/bifrost/ui2d.hydro -o "$TMP/ui2d2.asm" -MF "$TMP/ui2d2.d"
grep -q "^$TMP/ui2d2\.asm: tools/bifrost/ui2d\.hydro " "$TMP/ui2d2.d"
# Escaping of ':', space, '#', and '$' in -MT target
"$HYDRO" compile --reproducible tools/bifrost/ui2d.hydro -o "$TMP/ui2d3.asm" -MF "$TMP/ui2d3.d" -MT 'C:/a#b c$d.asm'
grep -Fq 'C\:/a\#b\ c$$d.asm: tools/bifrost/ui2d.hydro ' "$TMP/ui2d3.d"
# Multiple -MT flags accumulate space-separated targets
"$HYDRO" compile --reproducible tools/bifrost/ui2d.hydro -o "$TMP/ui2d4.asm" -MF "$TMP/ui2d4.d" -MT foo.asm -MT bar.asm
grep -q "^foo\.asm bar\.asm: tools/bifrost/ui2d\.hydro " "$TMP/ui2d4.d"
# -MF on `check` must be rejected
if "$HYDRO" check tools/bifrost/ui2d.hydro -MF "$TMP/bad.d" 2>/dev/null; then
	echo "FAIL: -MF on hydro check should fail" >&2
	exit 1
fi
# -MF on stdin with neither -o nor -MT must fail with a clear diagnostic
if printf 'module_version 1, 0, 0\nregion text\nexport function hydro_main(): u64\nreturn 42\nend\nend\n' | \
	"$HYDRO" compile - -MF "$TMP/stdin_bad.d" 2>"$TMP/stdin_bad.err"; then
	echo "FAIL: -MF on stdin without -o/-MT should fail" >&2
	exit 1
fi
grep -q "requires -o <output> or -MT <target>" "$TMP/stdin_bad.err"
echo "PASS: Hydro -MF / -MT depfile generation verified (incl. repeated -MT and stdin guard)."

echo "=== 3. Hydro direct std/os/fs.asm DirWalker FFI (zero bridge!) ==="
cat > "$TMP/fs_walk.hydro" <<'EOF'
import "std/os/fs.asm" as osfs
region text
	export function walk_smoke(p: *const u8, s: *u8): i64
		local w: osfs.DirWalker
		local e: osfs.DirWalkEntry
		if osfs.dir_walk_init(&w, p, s, 4096 as usize, 1 as usize) < 0 then
			return -1
		end
		local rc: i64 = osfs.dir_walk_next(&w, &e)
		osfs.dir_walk_close(&w)
		return rc
	end
end
EOF
"$HYDRO" check "$TMP/fs_walk.hydro"
"$HYDRO" compile --reproducible "$TMP/fs_walk.hydro" -o "$TMP/fs_walk.asm" -MF "$TMP/fs_walk.d"
# Shadow-ABI probes (hash_ptr == 0, e.g. darwin_fs/win32_fs on Linux) must NOT leak into depfile
if grep -q "darwin_fs\|win32_fs" "$TMP/fs_walk.d"; then
	echo "FAIL: shadow-ABI probe leaked into depfile: $(cat "$TMP/fs_walk.d")" >&2
	exit 1
fi
echo "PASS: Hydro direct std/os/fs.asm DirWalker FFI + shadow-free depfile verified."

echo "=== 4. Sapphire check --emit obj (4-ABI proof + violation + region barrier) ==="
cat > "$TMP/obj_good.asm" <<'EOF'
module_version 1, 0, 0
TOP_CONST = 5
contract foo
	inputs abi.arg0
	outputs abi.ret0
	clobbers flags
	stack_max 0
	stack_net 0
end
region text, align=16
export foo
foo:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		ret
	end
end
EOF

cat > "$TMP/obj_bad_clob.asm" <<'EOF'
module_version 1, 0, 0
TOP_CONST = 5
contract bad
	inputs abi.arg0
	outputs abi.ret0
	clobbers flags
	stack_max 0
	stack_net 0
end
region text, align=16
export bad
bad:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = 42
		r0 := t0
		ret
	end
end
EOF

cat > "$TMP/obj_bad_fall.asm" <<'EOF'
module_version 1, 0, 0
contract fall_fn
	inputs none
	outputs none
	clobbers none
	stack_max 0
	stack_net 0
end
region text, align=16
export fall_fn
fall_fn:
	nop
end
region text2, align=16
helper:
	ret
end
EOF

out_good=$(./sapphire check --emit obj --target sysv_x64,aapcs64,win64_x64,darwin_a64 "$TMP/obj_good.asm")
cnt_good=$(printf '%s\n' "$out_good" | grep -c "1 proven, 0 violated, 0 unproven, 0 findings")
test "$cnt_good" -eq 4
if ./sapphire check --emit obj --target sysv_x64,aapcs64 "$TMP/obj_bad_clob.asm" > "$TMP/clob.out" 2>&1; then
	echo "FAIL: obj_bad_clob unexpectedly passed" >&2
	exit 1
fi
test "$(grep -c "1 violated" "$TMP/clob.out")" -eq 2
if ./sapphire check --emit obj --target sysv_x64 "$TMP/obj_bad_fall.asm" > "$TMP/fall.out" 2>&1; then
	echo "FAIL: obj_bad_fall unexpectedly passed" >&2
	exit 1
fi
grep -q "1 unproven" "$TMP/fall.out"
echo "PASS: Sapphire check --emit obj verified (4-ABI proof, violation & region barrier)."
echo "PASS: test_addr_region_emit_and_hydro_depfile.sh"
