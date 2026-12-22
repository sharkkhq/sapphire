#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_i386_proc.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

echo 'import "std/i386/proc.asm" as proc' >"$TMP/import.asm"
for target in sysv_x86 win32_x86; do
	"$SAP" build -t "$target" --emit obj "$TMP/import.asm" -o "$TMP/import.obj"
	llvm-readobj --sections "$TMP/import.obj" > "$TMP/sections"
	if grep -qE 'Name: \.(text|data|bss)' "$TMP/sections"; then
		echo "FAIL: import emitted storage for $target" >&2
		exit 1
	fi
	"$SAP" check --contracts --emit obj -t "$target" std/i386/proc.asm >"$TMP/check-$target"
	grep -q '3 proven, 0 violated, 0 unproven, 0 findings' "$TMP/check-$target"
done

"$SAP" export -t sysv_x86 --header "$TMP/proc.h" std/i386/proc.asm::detached_query,spawn_detached,detached_close \
	-o "$TMP/proc.o"
readelf -h "$TMP/proc.o" | grep -q 'Intel 80386'
readelf -rW "$TMP/proc.o" >"$TMP/relocs"
if grep -q 'R_386_32' "$TMP/relocs"; then
	echo 'FAIL: Linux i386 process code has an absolute text/data relocation' >&2
	exit 1
fi
objdump -d "$TMP/proc.o" >"$TMP/proc.dis"
grep -q 'b8 37 00 00 00' "$TMP/proc.dis"
grep -q 'b9 06 04 00 00' "$TMP/proc.dis"
grep -q 'ba 03 00 00 00' "$TMP/proc.dis"

if printf 'int main(void){return 0;}\n' | cc -m32 -x c - -o "$TMP/probe" 2>/dev/null && "$TMP/probe"; then
	cc -m32 -shared -nostdlib "$TMP/proc.o" -Wl,-z,text,-z,defs -o "$TMP/proc.so"
	"$SAP" export -t sysv_x86 tests/fixtures/i386/proc/library.asm::checked_call -o "$TMP/call.o"
	cc -m32 -I"$TMP" -std=c11 -Wall -Wextra -Werror "$ROOT/tests/fixtures/i386/proc/caller.c" "$TMP/call.o" -ldl -o "$TMP/caller"
	(cd "$TMP" && ./caller)
elif [[ ${CI_GROUP:-} == core ]]; then
	echo 'FAIL: CI_GROUP=core requires a runnable 32-bit Linux C runtime' >&2
	exit 1
else
	echo 'SKIP: runnable 32-bit Linux C runtime unavailable'
fi

command -v llvm-readobj >/dev/null
command -v lld-link >/dev/null
"$SAP" export -t win32_x86 --header "$TMP/proc.h" --dllexport std/i386/proc.asm::detached_query,spawn_detached,detached_close \
	-o "$TMP/proc.obj"
"$SAP" export -t win32_x86 tests/fixtures/i386/proc/library.asm::checked_call \
	-o "$TMP/call.obj"
llvm-readobj --file-header "$TMP/proc.obj" | grep -q 'IMAGE_FILE_MACHINE_I386'
llvm-readobj --symbols "$TMP/proc.obj" >"$TMP/symbols"
grep -q 'Name: __imp__CreateProcessA@40' "$TMP/symbols"
grep -q 'Name: __imp__InitializeProcThreadAttributeList@16' "$TMP/symbols"
if command -v llvm-dlltool >/dev/null && command -v clang >/dev/null; then
	cat >"$TMP/kernel32.def" <<'DEF'
LIBRARY KERNEL32.dll
EXPORTS
LoadLibraryA@4
GetProcAddress@8
ExitProcess@4
GetCurrentProcess@0
IsProcessInJob@12
QueryInformationJobObject@20
GetLastError@0
CreateProcessA@40
CloseHandle@4
ResumeThread@4
TerminateProcess@8
InitializeProcThreadAttributeList@16
UpdateProcThreadAttribute@28
DeleteProcThreadAttributeList@4
LocalAlloc@8
LocalFree@4
CreateJobObjectA@8
AssignProcessToJobObject@8
WaitForSingleObject@8
GetExitCodeProcess@8
GetStdHandle@4
CreatePipe@16
ReadFile@20
DEF
	llvm-dlltool -k -m i386 -d "$TMP/kernel32.def" -l "$TMP/kernel32.lib"
	lld-link /dll /machine:x86 /noentry /out:"$TMP/proc.dll" "$TMP/proc.obj" "$TMP/kernel32.lib"
	clang --target=i686-pc-windows-msvc -I"$TMP" -ffreestanding -O2 -c "$ROOT/tests/fixtures/i386/proc/caller.c" -o "$TMP/caller.obj"
	lld-link /entry:start /subsystem:console /nodefaultlib /machine:x86 /out:"$TMP/caller.exe" "$TMP/caller.obj" "$TMP/call.obj" "$TMP/kernel32.lib"
	if [[ -n ${SAPPHIRE_WINDOWS_STAGE:-} ]]; then
		mkdir -p "$SAPPHIRE_WINDOWS_STAGE/i386-proc"
		cp "$TMP/proc.dll" "$TMP/caller.exe" "$SAPPHIRE_WINDOWS_STAGE/i386-proc/"
	fi
	if [[ ${SAPPHIRE_TEST_WINE:-0} == 1 ]] && command -v wine >/dev/null; then
		WINEDEBUG=-all WINEPREFIX="$TMP/wine" wine "$TMP/caller.exe"
		WINEPREFIX="$TMP/wine" wineserver -w
	fi
else
	echo 'SKIP: Win32 PE link needs llvm-dlltool and clang'
fi

echo 'PASS: i386 detached process ABI, ELF PIC and Win32 COFF/PE'
