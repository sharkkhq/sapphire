#!/usr/bin/env bash
# win32_x86 COFF dll_import: stdcall @N decoration, cdecl imports, synthesized
# callback contracts/checker support, dynamic import count, and rejection paths.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_stdcall_i386.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

PASS=0
FAIL=0

pass() { echo "  [PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $1" >&2; FAIL=$((FAIL + 1)); }

if [ ! -x "$SAPPHIRE" ]; then
	echo "SKIP: sapphire not executable at $SAPPHIRE"
	exit 0
fi

if ! command -v llvm-readobj >/dev/null 2>&1; then
	echo "SKIP: llvm-readobj not available"
	exit 0
fi

cat > "$TMP/imports.asm" <<'EOF'
bits 32

dll_import k32, "KERNEL32.dll"
	Sleep, stdcall 4
	GetCurrentProcessId, stdcall 0
	wsprintfA, cdecl
	lstrlenA
	lstrlenW, cdecl 4
end

region text, exec, align=16
export touch_imports, function
touch_imports:
	push 25
	call [iat_Sleep]
	call [iat_GetCurrentProcessId]
	ret
end
EOF

"$SAPPHIRE" build --target win32_x86 --emit obj "$TMP/imports.asm" -o "$TMP/imports.obj" >"$TMP/build.out" 2>"$TMP/build.err" || {
	cat "$TMP/build.err"
	fail "win32_x86 COFF object build failed"
	exit 1
}
pass "win32_x86 COFF object built"

llvm-readobj --symbols "$TMP/imports.obj" > "$TMP/symbols.txt"
grep -q 'Name: __imp__Sleep@4$' "$TMP/symbols.txt" \
	&& pass "stdcall 4 -> __imp__Sleep@4" \
	|| fail "missing __imp__Sleep@4"
grep -q 'Name: __imp__GetCurrentProcessId@0$' "$TMP/symbols.txt" \
	&& pass "stdcall 0 -> __imp__GetCurrentProcessId@0" \
	|| fail "missing __imp__GetCurrentProcessId@0"
grep -q 'Name: __imp__wsprintfA$' "$TMP/symbols.txt" \
	&& pass "cdecl -> __imp__wsprintfA (no @N)" \
	|| fail "missing undecorated __imp__wsprintfA"
grep -q 'Name: __imp__lstrlenA$' "$TMP/symbols.txt" \
	&& pass "bare win32_x86 import defaults to cdecl -> __imp__lstrlenA" \
	|| fail "missing undecorated __imp__lstrlenA"
grep -q 'Name: __imp__lstrlenW$' "$TMP/symbols.txt" \
	&& pass "cdecl 4 -> __imp__lstrlenW (caller-cleaned, no @N)" \
	|| fail "missing undecorated __imp__lstrlenW"
grep -q 'Name: __imp_Sleep' "$TMP/symbols.txt" \
	&& fail "win32_x86 emitted single-underscore __imp_Sleep" \
	|| pass "no single-underscore win32_x86 IAT names"
llvm-readobj --file-header "$TMP/imports.obj" | grep -q 'Machine: IMAGE_FILE_MACHINE_I386' \
	&& pass "COFF machine is IMAGE_FILE_MACHINE_I386" \
	|| fail "COFF machine is not i386"

# Synthesized contracts must be usable by the default check mode (raw ST_OUT_FMT).
cat > "$TMP/check.asm" <<'EOF'
bits 32

dll_import k32, "KERNEL32.dll"
	Sleep, stdcall 4
	GetCurrentProcessId, stdcall 0
end

contract use_imports
	inputs    none
	outputs   eax
	clobbers  abi.volatile_gp, flags
	stack_args 0
	stack_max 16
	stack_net 0
end

region text, exec, align=16
use_imports:
	push 25
	call [iat_Sleep]
	call [iat_GetCurrentProcessId]
	ret
end
EOF

if "$SAPPHIRE" check --contracts --target win32_x86 "$TMP/check.asm" >"$TMP/check.out" 2>"$TMP/check.err"; then
	pass "sapphire check --contracts -t win32_x86 accepts stdcall fixture"
	grep -q '\[PROVEN  \]' "$TMP/check.out" \
		&& pass "checker proved use_imports with direct call [iat_Sleep]" \
		|| { cat "$TMP/check.out" "$TMP/check.err"; fail "checker did not prove use_imports"; }
else
	cat "$TMP/check.out" "$TMP/check.err"
	fail "default check --contracts -t win32_x86 failed on stdcall fixture"
fi

# Dynamic function table: >256 explicit imports must not hit a fixed cap.
{
	echo 'bits 32'
	echo 'dll_import big, "KERNEL32.dll"'
	for i in $(seq 0 299); do
		echo "	Imp$i, stdcall 4"
	done
	echo 'end'
} > "$TMP/many.asm"
if "$SAPPHIRE" build --target win32_x86 --emit obj "$TMP/many.asm" -o "$TMP/many.obj" >"$TMP/many.out" 2>"$TMP/many.err"; then
	llvm-readobj --symbols "$TMP/many.obj" > "$TMP/many.syms"
	grep -q 'Name: __imp__Imp299@4$' "$TMP/many.syms" \
		&& pass "300 imports handled without artificial cap" \
		|| fail "300th import missing from COFF symbols"
else
	cat "$TMP/many.err"
	fail "300-import object build failed"
fi

# Module-scoped annotation: DIA_MOD selects only that module's __imp_<fn> symbol.
cat > "$TMP/dep.asm" <<'EOF'
bits 32
dll_import dep_dll, "KERNEL32.dll"
	Sleep, stdcall 4
end
EOF
cat > "$TMP/root.asm" <<'EOF'
bits 32
import "dep.asm" as dep
dll_import root_dll, "KERNEL32.dll"
	Sleep, stdcall 8
end
region text, exec, align=16
export root_fn, function
root_fn:
	call [iat_Sleep]
	ret
end
EOF
if "$SAPPHIRE" build --target win32_x86 --emit obj "$TMP/root.asm" -o "$TMP/root.obj" >"$TMP/root.out" 2>"$TMP/root.err"; then
	llvm-readobj --symbols "$TMP/root.obj" > "$TMP/root.syms"
	grep -q 'Name: __imp__Sleep@4$' "$TMP/root.syms" \
		&& grep -q 'Name: __imp__Sleep@8$' "$TMP/root.syms" \
		&& pass "SM_STDCALL annotation is scoped to DIA_MOD" \
		|| fail "per-module stdcall annotation collided across modules"
else
	cat "$TMP/root.err"
	fail "multi-module stdcall object build failed"
fi

# Negative: win32_x86 raw PE import tables are rejected cleanly.
if "$SAPPHIRE" build --target win32_x86 "$TMP/imports.asm" -o "$TMP/raw.bin" >"$TMP/raw.out" 2>"$TMP/raw.err"; then
	fail "raw win32_x86 dll_import unexpectedly succeeded"
else
	grep -q 'raw PE32 import tables are not supported for win32_x86' "$TMP/raw.err" \
		&& pass "raw win32_x86 import table rejected cleanly" \
		|| { cat "$TMP/raw.err"; fail "raw rejection diagnostic mismatch"; }
fi

# Negative: explicit convention in another ABI is rejected cleanly.
cat > "$TMP/other_abi.asm" <<'EOF'
dll_import k32, "KERNEL32.dll"
	Sleep, stdcall 4
end
EOF
if "$SAPPHIRE" build --target win64_x64 --emit obj "$TMP/other_abi.asm" -o "$TMP/other_abi.obj" >"$TMP/other_abi.out" 2>"$TMP/other_abi.err"; then
	fail "explicit stdcall on win64_x64 unexpectedly succeeded"
else
	grep -q 'explicit stdcall/cdecl imports require --target win32_x86' "$TMP/other_abi.err" \
		&& pass "explicit convention rejected on other ABI" \
		|| { cat "$TMP/other_abi.err"; fail "other-ABI rejection diagnostic mismatch"; }
fi

# Negative: bare dll_import on 32-bit SysV ABI is rejected cleanly.
cat > "$TMP/nonwin.asm" <<'EOF'
bits 32
dll_import k32, "KERNEL32.dll"
	Sleep
end
EOF
if "$SAPPHIRE" build --target sysv_x86 "$TMP/nonwin.asm" -o "$TMP/nonwin.bin" >"$TMP/nonwin.out" 2>"$TMP/nonwin.err"; then
	fail "dll_import on sysv_x86 unexpectedly succeeded"
else
	grep -q "dll_import' is only supported for Windows target profiles" "$TMP/nonwin.err" \
		&& pass "sysv_x86 dll_import rejected cleanly" \
		|| { cat "$TMP/nonwin.err"; fail "sysv_x86 rejection diagnostic mismatch"; }
fi

# Negative: malformed convention/operand rejected cleanly.
cat > "$TMP/bad_conv.asm" <<'EOF'
bits 32
dll_import k32, "KERNEL32.dll"
	Sleep, fastcall 4
end
EOF
if "$SAPPHIRE" build --target win32_x86 --emit obj "$TMP/bad_conv.asm" -o "$TMP/bad_conv.obj" >"$TMP/bad_conv.out" 2>"$TMP/bad_conv.err"; then
	fail "unsupported fastcall import unexpectedly succeeded"
else
	grep -q "expected 'stdcall <bytes>' or 'cdecl \[bytes\]'" "$TMP/bad_conv.err" \
		&& pass "malformed import convention rejected cleanly" \
		|| { cat "$TMP/bad_conv.err"; fail "malformed convention diagnostic mismatch"; }
fi

# Regression: 64-bit COFF behavior unchanged (single __imp_ prefix, no @N).
cat > "$TMP/legacy64.asm" <<'EOF'
bits 64
dll_import k32, "KERNEL32.dll"
	Sleep
	ExitProcess
end
region text, exec, align=16
export touch64, function
touch64:
	call [iat_Sleep]
	ret
end
EOF
if "$SAPPHIRE" build --target win64_x64 --emit obj "$TMP/legacy64.asm" -o "$TMP/legacy64.obj" >"$TMP/legacy64.out" 2>"$TMP/legacy64.err"; then
	llvm-readobj --symbols "$TMP/legacy64.obj" > "$TMP/legacy64.syms"
	grep -q 'Name: __imp_Sleep$' "$TMP/legacy64.syms" \
		&& grep -q 'Name: __imp_ExitProcess$' "$TMP/legacy64.syms" \
		&& pass "win64_x64 COFF dll_import remains __imp_<fn> without decoration" \
		|| fail "win64_x64 COFF symbols changed"
else
	cat "$TMP/legacy64.err"
	fail "win64_x64 regression build failed"
fi

echo "stdcall_i386: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
