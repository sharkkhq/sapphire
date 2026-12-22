#!/usr/bin/env bash
# tests/test_i386_heap.sh — std/i386/heap.asm contracts, PIC ELF and Win32 PE
# runtime differential tests (Linux i386 dlopen + Win32 LoadLibraryA).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_i386_heap.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

PASS=0
FAIL=0
pass() { echo "  [PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $1" >&2; FAIL=$((FAIL + 1)); }

test -x "$SAPPHIRE"

SYMS="stable_init,stable_push,stable_push_tie,stable_pop,stable_peek,stable_decrease_key,stable_increase_key,stable_remove,stable_heapify,stable_clear,stable_len"

echo "=== 1. Source invariants and 0-byte import ==="
grep -qE '^module_version 1, 0, 0$' std/i386/heap.asm \
	&& pass "module_version present" \
	|| fail "missing module_version 1, 0, 0"
if grep -qE '^[[:space:]]*(import|include)\b' std/i386/heap.asm; then
	fail "std/i386/heap.asm must be self-contained (no import/include)"
else
	pass "no imports/includes"
fi
if grep -qE '^[[:space:]]*region[[:space:]]+(data|bss)\b' std/i386/heap.asm; then
	fail "std/i386/heap.asm must have zero mutable globals"
else
	pass "no data/bss regions"
fi
if grep -q 'out_key' std/i386/heap.asm && grep -q 'stable_remove' std/i386/heap.asm; then
	pass "out-pointer stable_remove shape present"
else
	fail "missing C out-pointer shape"
fi
if grep -q 'CAP_MAX' std/i386/heap.asm; then
	fail "hardcoded capacity ceiling must be derived from pointer-span checks"
else
	pass "capacity validation derives from byte-span representability"
fi

for tgt in sysv_x86 win32_x86; do
	cat > "$TMP/import_only.asm" <<'EOF'
import "std/i386/heap.asm" as heap
EOF
	"$SAPPHIRE" build -t "$tgt" "$TMP/import_only.asm" -o "$TMP/import_only_$tgt.bin"
	sz=$(wc -c < "$TMP/import_only_$tgt.bin")
	if [ "$sz" -eq 0 ]; then
		pass "import-only emits 0 bytes on $tgt"
	else
		fail "import-only emitted $sz bytes on $tgt"
	fi
done

echo "=== 2. Contract, lint and format verification (sysv_x86 + win32_x86) ==="
if "$SAPPHIRE" check -t sysv_x86,win32_x86 --contracts --emit obj --lint --fmt \
	std/i386/heap.asm >"$TMP/check.out" 2>&1; then
	cat "$TMP/check.out"
	if [ "$(grep -c '^\[PROVEN  \]' "$TMP/check.out")" -eq 30 ] \
		&& [ "$(grep -c '^# check summary: 15 proven, 0 violated, 0 unproven, 0 findings$' "$TMP/check.out")" -eq 2 ]; then
		pass "15/15 PROVEN on both i386 targets (0 findings)"
	else
		fail "unexpected contract summary"
	fi
else
	cat "$TMP/check.out"
	fail "sapphire check failed for std/i386/heap.asm"
fi

echo "=== 3. sysv_x86 PIC ELF32 library and runtime differential C caller ==="
"$SAPPHIRE" export -t sysv_x86 --header "$TMP/heap.h" "std/i386/heap.asm::$SYMS" -o "$TMP/heap_linux.o"
if readelf -rW "$TMP/heap_linux.o" | grep -q 'R_386'; then
	fail "sysv_x86 object contains relocations (not PIC-clean)"
else
	pass "sysv_x86 object has no relocations"
fi
if gcc -m32 -shared -nostdlib -Wl,-z,text,-z,defs "$TMP/heap_linux.o" -o "$TMP/libi386heap.so"; then
	pass "sysv_x86 shared library links with -z text,-z defs and no libc"
	if readelf -d "$TMP/libi386heap.so" | grep -q 'TEXTREL'; then
		fail "sysv_x86 shared library has TEXTREL"
	else
		pass "sysv_x86 shared library is TEXTREL-free"
	fi
else
	fail "sysv_x86 shared library link failed"
fi

if printf '#include <dlfcn.h>\nint main(void){return 0;}\n' | gcc -m32 -x c - -ldl -o "$TMP/probe32" 2>/dev/null && "$TMP/probe32"; then
	gcc -m32 -std=c99 -O2 -Wall -Wextra -I"$TMP" \
		tests/fixtures/i386/heap/differential.c -ldl -o "$TMP/heap_linux_test"
	(cd "$TMP" && ./heap_linux_test ./libi386heap.so)
	pass "Linux i386 dlopen differential model (deterministic + 700 random steps)"
else
	if [[ ${CI_GROUP:-} == core ]]; then
		fail "core CI requires a runnable gcc -m32 loader"
	else
		echo "  [SKIP] no runnable gcc -m32 host (build succeeded)"
	fi
fi

echo "=== 4. win32_x86 COFF cdecl DLL and Win32 PE runtime differential C caller ==="
if ! command -v lld-link >/dev/null 2>&1 || ! command -v llvm-dlltool >/dev/null 2>&1 \
	|| ! command -v clang >/dev/null 2>&1 || ! command -v llvm-readobj >/dev/null 2>&1; then
	echo "  [SKIP] Windows cross-tools unavailable (lld-link/llvm-dlltool/clang/llvm-readobj)"
else
	"$SAPPHIRE" export -t win32_x86 --header "$TMP/heap.h" --def "$TMP/i386heap.def" \
		"std/i386/heap.asm::$SYMS" -o "$TMP/heap_win.obj"
	if lld-link /dll /machine:x86 /noentry /def:"$TMP/i386heap.def" \
		/out:"$TMP/i386heap.dll" "$TMP/heap_win.obj"; then
		pass "win32_x86 COFF DLL linked with plain .def exports"
	else
		fail "win32_x86 DLL link failed"
	fi
	llvm-readobj --coff-exports "$TMP/i386heap.dll" > "$TMP/exports.txt"
	for sym in ${SYMS//,/ }; do
		grep -q "Name: $sym\$" "$TMP/exports.txt" || fail "missing Win32 export $sym"
	done
	if grep -q 'Name: _stable_init' "$TMP/exports.txt"; then
		fail "Win32 DLL exported decorated _stable_init"
	else
		pass "Win32 DLL exports all 11 plain stable_* names"
	fi

	printf 'LIBRARY KERNEL32.dll\nEXPORTS\nLoadLibraryA@4\nGetProcAddress@8\nExitProcess@4\n' > "$TMP/kernel32.def"
	llvm-dlltool -k -m i386 -d "$TMP/kernel32.def" -l "$TMP/kernel32.lib"
	clang --target=i686-pc-windows-msvc -std=c99 -ffreestanding -fno-builtin -O2 \
		-I"$TMP" -c tests/fixtures/i386/heap/differential.c \
		-o "$TMP/heap_win_test.obj"
	lld-link /entry:start /subsystem:console /nodefaultlib /machine:x86 \
		/out:"$TMP/heap_test.exe" "$TMP/heap_win_test.obj" "$TMP/kernel32.lib"
	pass "Win32 PE differential caller linked (LoadLibraryA/GetProcAddress)"

	if [ -n "${SAPPHIRE_WINDOWS_STAGE:-}" ]; then
		mkdir -p "$SAPPHIRE_WINDOWS_STAGE/i386-heap"
		cp "$TMP/heap_test.exe" "$TMP/i386heap.dll" "$SAPPHIRE_WINDOWS_STAGE/i386-heap/"
		pass "staged Win32 PE files into $SAPPHIRE_WINDOWS_STAGE/i386-heap"
	fi

	if [ "${SAPPHIRE_TEST_WINE:-0}" = 1 ]; then
		if command -v wine >/dev/null 2>&1; then
			if (cd "$TMP" && WINEPREFIX="$TMP/wine" WINEDEBUG=-all \
				WINEDLLOVERRIDES='mscoree,mshtml=' timeout 180 wine ./heap_test.exe); then
				pass "Win32 PE LoadLibraryA differential model under Wine (exit 0)"
			else
				rc=$?
				fail "Win32 PE differential test under Wine failed (exit $rc)"
			fi
			WINEPREFIX="$TMP/wine" wineserver -w >/dev/null 2>&1 || true
		else
			fail "SAPPHIRE_TEST_WINE=1 requested but wine is unavailable"
		fi
	else
		echo "  [SKIP] Wine not auto-run (set SAPPHIRE_TEST_WINE=1 to run explicitly)"
	fi
fi

echo "i386_heap: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
