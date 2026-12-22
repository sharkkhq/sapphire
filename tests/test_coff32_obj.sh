#!/usr/bin/env bash
set -euo pipefail

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_coff32_obj.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
pass() { echo "  [PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $1"; FAIL=$((FAIL + 1)); }

require_tool() {
	if ! command -v "$1" >/dev/null 2>&1; then
		echo "SKIP: required tool '$1' not found in PATH"
		exit 0
	fi
}

require_tool clang
require_tool lld-link
require_tool llvm-readobj
require_tool llvm-objdump
require_tool llvm-nm
require_tool llvm-objcopy

GNU_LD="${GNU_I386_LD:-$(command -v i686-w64-mingw32-ld || echo ld)}"
HAVE_GNU_LD=0
if command -v "$GNU_LD" >/dev/null 2>&1 && "$GNU_LD" -V 2>/dev/null | grep -q 'i386pe'; then
	HAVE_GNU_LD=1
fi

if [ ! -x "$SAPPHIRE" ]; then
	echo "SKIP: Sapphire binary not executable at $SAPPHIRE"
	exit 0
fi

# 1. Full i386 COFF symbol/relocation/decorations inspector object.
cat > "$TMP/inspect32.asm" <<'EOF'
bits 32

dll_import k32, "KERNEL32.dll"
	Sleep, stdcall 4
	GetTickCount
end

extern c_ext_add, function

MAGIC32 = 0x1234
export MAGIC32
export compute_sum, function
export call_helper, function
export public_alias, function
export long_exported_function_name, function
export data_val, object
export ro_val, object

alias public_alias = compute_sum

region rodata, alloc, align=4
ro_val:
	dword 0x11223344
end

region data, write, align=4
data_val:
	dword 0x55667788
end

region text, exec, align=16
_helper_mul:
	push ebp
	mov ebp, esp
	mov eax, dword [ebp + 8]
	imul eax, dword [ebp + 12]
	pop ebp
	ret

compute_sum:
	push ebp
	mov ebp, esp
	mov eax, dword [ebp + 8]
	add eax, dword [ebp + 12]
	add eax, dword [data_val]
	add eax, dword [ro_val]
	add eax, dword [__imp__Sleep]
	pop ebp
	ret

call_helper:
	push ebp
	mov ebp, esp
	sub esp, 4
	mov eax, dword [ebp + 12]
	push eax
	mov eax, dword [ebp + 8]
	push eax
	call c_ext_add
	add esp, 8
	mov dword [ebp - 4], eax
	mov eax, dword [ebp + 12]
	push eax
	mov eax, dword [ebp + 8]
	push eax
	call _helper_mul
	add esp, 8
	add eax, dword [ebp - 4]
	call dword [__imp__GetTickCount]
	add eax, 1
	mov esp, ebp
	pop ebp
	ret

long_exported_function_name:
	mov eax, MAGIC32
	ret
end
EOF

# 2. Linkable library object (no undefined externs) for lld-link / GNU ld tests.
cat > "$TMP/link32.asm" <<'EOF'
bits 32

MAGIC32 = 0x1234
export MAGIC32
export compute_sum, function
export call_helper, function
export public_alias, function
export long_exported_function_name, function
export data_val, object
export ro_val, object

alias public_alias = compute_sum

region rodata, alloc, align=4
ro_val:
	dword 0x11223344
end

region data, write, align=4
data_val:
	dword 0x55667788
end

region text, exec, align=16
_helper_mul:
	push ebp
	mov ebp, esp
	mov eax, dword [ebp + 8]
	imul eax, dword [ebp + 12]
	pop ebp
	ret

compute_sum:
	push ebp
	mov ebp, esp
	mov eax, dword [ebp + 8]
	add eax, dword [ebp + 12]
	add eax, dword [data_val]
	add eax, dword [ro_val]
	pop ebp
	ret

call_helper:
	push ebp
	mov ebp, esp
	sub esp, 4
	mov eax, dword [ebp + 12]
	push eax
	mov eax, dword [ebp + 8]
	push eax
	call _helper_mul
	add esp, 8
	mov dword [ebp - 4], eax
	mov eax, dword [ebp + 12]
	push eax
	mov eax, dword [ebp + 8]
	push eax
	call compute_sum
	add esp, 8
	add eax, dword [ebp - 4]
	mov esp, ebp
	pop ebp
	ret

long_exported_function_name:
	mov eax, MAGIC32
	ret
end
EOF

cat > "$TMP/driver.c" <<'EOF'
#include <stdint.h>
extern uint32_t compute_sum(uint32_t a, uint32_t b);
extern uint32_t call_helper(uint32_t a, uint32_t b);
extern uint32_t public_alias(uint32_t a, uint32_t b);
extern uint32_t long_exported_function_name(void);
extern uint32_t data_val;
extern uint32_t ro_val;

uint32_t mainCRTStartup(void) {
	uint32_t v = compute_sum(10, 20);
	v += call_helper(3, 4);
	v += public_alias(1, 2);
	v += long_exported_function_name();
	v += data_val + ro_val;
	return (int)v;
}
EOF

echo "=== Testing i386 COFF object serialization (win32_x86) ==="
"$SAPPHIRE" build --target win32_x86 --emit obj --dllexport "$TMP/inspect32.asm" -o "$TMP/inspect32.obj"
"$SAPPHIRE" build --target win32_x86 --emit obj --dllexport "$TMP/link32.asm" -o "$TMP/link32_drectve.obj"
"$SAPPHIRE" build --target win32_x86 --emit obj "$TMP/link32.asm" -o "$TMP/link32_plain.obj"

llvm-readobj --file-header --relocs --symbols "$TMP/inspect32.obj" > "$TMP/inspect32.txt"
llvm-readobj --file-header "$TMP/inspect32.obj" > "$TMP/header.txt"
grep -q "Machine: IMAGE_FILE_MACHINE_I386" "$TMP/header.txt" \
	&& pass "i386 COFF header IMAGE_FILE_MACHINE_I386" \
	|| fail "i386 COFF header machine"

for sym in _compute_sum _call_helper _public_alias _data_val _ro_val _MAGIC32 _helper_mul _long_exported_function_name _c_ext_add __imp__Sleep@4 __imp__GetTickCount; do
	if grep -q "Name: $sym\$" "$TMP/inspect32.txt"; then
		pass "symbol $sym"
	else
		fail "missing symbol $sym"
	fi
done
if grep -q "Name: __helper_mul\$" "$TMP/inspect32.txt"; then
	fail "local label _helper_mul was wrongly decorated"
else
	pass "local label left undecorated"
fi
if grep -q "Name: __imp__Sleep@4\$" "$TMP/inspect32.txt" \
	&& ! grep -q "Name: _Sleep" "$TMP/inspect32.txt"; then
	pass "stdcall IAT name __imp__Sleep@4 without extra underscore"
else
	fail "stdcall IAT symbol decoration"
fi
if grep -q "Name: __imp__GetTickCount\$" "$TMP/inspect32.txt"; then
	pass "cdecl IAT name __imp__GetTickCount unchanged"
else
	fail "cdecl IAT symbol decoration"
fi
grep -q "Name: @feat.00" "$TMP/inspect32.txt" \
	&& pass "@feat.00 SafeSEH compatibility marker" \
	|| fail "missing @feat.00 marker"

grep -q "IMAGE_REL_I386_DIR32" "$TMP/inspect32.txt" \
	&& pass "R_386_32 -> IMAGE_REL_I386_DIR32" \
	|| fail "missing IMAGE_REL_I386_DIR32 relocation"
grep -q "IMAGE_REL_I386_REL32" "$TMP/inspect32.txt" \
	&& pass "R_386_PC32/PLT32 -> IMAGE_REL_I386_REL32" \
	|| fail "missing IMAGE_REL_I386_REL32 relocation"

llvm-objcopy --dump-section .drectve="$TMP/inspect32.drectve" "$TMP/inspect32.obj"
for exp in _compute_sum _call_helper _public_alias _long_exported_function_name _data_val,DATA _ro_val,DATA; do
	if grep -aq "/EXPORT:$exp" "$TMP/inspect32.drectve"; then
		pass ".drectve /EXPORT:$exp"
	else
		fail ".drectve missing /EXPORT:$exp"
	fi
done

# 3. lld-link default SafeSEH (no /safeseh:no) DLL + C driver exe.
if lld-link /dll /noentry /machine:x86 "/out:$TMP/lld32.dll" "$TMP/link32_drectve.obj" \
	>"$TMP/lld_dll.out" 2>"$TMP/lld_dll.err"; then
	if [ -s "$TMP/lld_dll.err" ]; then
		cat "$TMP/lld_dll.err"
		fail "lld-link DLL produced warnings/errors"
	else
		pass "lld-link default SafeSEH linked i386 DLL with 0 warnings/errors"
	fi
	llvm-readobj --coff-exports "$TMP/lld32.dll" > "$TMP/lld32.exports"
	for sym in compute_sum call_helper public_alias long_exported_function_name data_val ro_val; do
		grep -q "Name: $sym\$" "$TMP/lld32.exports" \
			&& pass "lld-link DLL exports $sym" \
			|| fail "lld-link DLL missing export $sym"
	done
else
	cat "$TMP/lld_dll.err"
	fail "lld-link default SafeSEH DLL link failed"
fi

clang --target=i686-pc-windows-msvc -ffreestanding -fno-stack-protector -mno-stack-arg-probe \
	-O2 -c "$TMP/driver.c" -o "$TMP/driver.obj"
if lld-link /subsystem:console /entry:mainCRTStartup /nodefaultlib /machine:x86 \
	"/out:$TMP/lld32.exe" "$TMP/driver.obj" "$TMP/link32_drectve.obj" \
	>"$TMP/lld_exe.out" 2>"$TMP/lld_exe.err"; then
	if [ -s "$TMP/lld_exe.err" ]; then
		cat "$TMP/lld_exe.err"
		fail "lld-link exe produced warnings/errors"
	else
		pass "lld-link default SafeSEH linked i386 C driver exe with 0 warnings/errors"
	fi
	llvm-objdump -d "$TMP/lld32.exe" > "$TMP/lld32.dis"
	grep -q "<call_helper>:" "$TMP/lld32.dis" \
		&& pass "linked i386 exe disassembles call_helper" \
		|| fail "linked i386 exe disassembly"
else
	cat "$TMP/lld_exe.err"
	fail "lld-link i386 exe link failed"
fi

# 4. Plain .def exports with lld-link and GNU ld -mi386pe.
cat > "$TMP/plain.def" <<'EOF'
LIBRARY link32.dll
EXPORTS
    compute_sum
    call_helper
    public_alias
    long_exported_function_name
    data_val DATA
    ro_val DATA
EOF

if lld-link /dll /noentry /machine:x86 "/def:$TMP/plain.def" "/out:$TMP/lld_def.dll" \
	"$TMP/link32_plain.obj" >"$TMP/lld_def.out" 2>"$TMP/lld_def.err"; then
	llvm-readobj --coff-exports "$TMP/lld_def.dll" > "$TMP/lld_def.exports"
	for sym in compute_sum call_helper public_alias long_exported_function_name data_val ro_val; do
		grep -q "Name: $sym\$" "$TMP/lld_def.exports" \
			&& pass "lld-link plain .def exports $sym" \
			|| fail "lld-link plain .def missing export $sym"
	done
else
	cat "$TMP/lld_def.err"
	fail "lld-link plain .def link failed"
fi

if [ "$HAVE_GNU_LD" -eq 1 ]; then
	if "$GNU_LD" -mi386pe --dll -e 0 -o "$TMP/gnu32.dll" "$TMP/link32_plain.obj" "$TMP/plain.def" \
		>"$TMP/gnu.out" 2>"$TMP/gnu.err"; then
		llvm-readobj --coff-exports "$TMP/gnu32.dll" > "$TMP/gnu32.exports"
		for sym in compute_sum call_helper public_alias long_exported_function_name data_val ro_val; do
			grep -q "Name: $sym\$" "$TMP/gnu32.exports" \
				&& pass "GNU ld -mi386pe plain .def exports $sym" \
				|| fail "GNU ld -mi386pe plain .def missing export $sym"
		done
	else
		cat "$TMP/gnu.err"
		fail "GNU ld -mi386pe link failed"
	fi
else
	echo "  [SKIP] GNU ld -mi386pe unavailable"
fi

# 5. Cross-module extern dedup keys on both name and stdcall metadata.
mkdir -p "$TMP/dup"
cat > "$TMP/dup/dup_a.asm" <<'EOF'
bits 32
dll_import k32a, "KERNEL32.dll"
	Sleep, stdcall 4
end
export dup_a_entry, function
region text, exec
dup_a_entry:
	mov eax, dword [__imp__Sleep]
	ret
end
EOF
cat > "$TMP/dup/dup_b.asm" <<'EOF'
bits 32
dll_import k32b, "KERNEL32.dll"
	Sleep, stdcall 4
end
export dup_b_entry, function
region text, exec
dup_b_entry:
	mov eax, dword [__imp__Sleep]
	ret
end
EOF
cat > "$TMP/dup/dup_root.asm" <<'EOF'
bits 32
import "dup_a.asm" as a
import "dup_b.asm" as b
export both_entry, function
region text, exec
both_entry:
	call a.dup_a_entry
	add eax, 1
	emit a.text
	emit b.text
end
EOF
"$SAPPHIRE" build --target win32_x86 --emit obj "$TMP/dup/dup_root.asm" -o "$TMP/dup_root.obj"
llvm-readobj --symbols "$TMP/dup_root.obj" > "$TMP/dup_root.syms"
DUP_COUNT="$(grep -c "Name: __imp__Sleep@4\$" "$TMP/dup_root.syms" || true)"
if [ "$DUP_COUNT" -eq 1 ]; then
	pass "cross-module identical __imp__Sleep@4 deduplicated to one symbol"
else
	fail "cross-module __imp__Sleep@4 dedup count=$DUP_COUNT (expected 1)"
fi

# Same raw extern name but different stdcall metadata must stay distinct.
cat > "$TMP/dup/mismatch_other.asm" <<'EOF'
bits 32
extern __imp__Sleep, object
export mismatch_other_entry, function
region text, exec
mismatch_other_entry:
	mov eax, dword [__imp__Sleep]
	ret
end
EOF
cat > "$TMP/dup/mismatch_root.asm" <<'EOF'
bits 32
dll_import k32, "KERNEL32.dll"
	Sleep, stdcall 4
end
import "mismatch_other.asm" as other
export mismatch_root_entry, function
region text, exec
mismatch_root_entry:
	mov eax, dword [__imp__Sleep]
	emit other.text
end
EOF
"$SAPPHIRE" build --target win32_x86 --emit obj "$TMP/dup/mismatch_root.asm" -o "$TMP/mismatch_root.obj"
llvm-readobj --symbols "$TMP/mismatch_root.obj" > "$TMP/mismatch_root.syms"
STDCALL_COUNT="$(grep -c "Name: __imp__Sleep@4\$" "$TMP/mismatch_root.syms" || true)"
CDECL_COUNT="$(grep -c "Name: __imp__Sleep\$" "$TMP/mismatch_root.syms" || true)"
if [ "$STDCALL_COUNT" -eq 1 ] && [ "$CDECL_COUNT" -eq 1 ]; then
	pass "cross-module same-name stdcall/cdecl externs kept distinct (@4 vs cdecl)"
else
	fail "cross-module mismatch dedup counts stdcall=$STDCALL_COUNT cdecl=$CDECL_COUNT"
fi

echo ""
echo "Summary: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
