#!/usr/bin/env bash
# i386 async file jobs (#310 / #292): native ELF32 PIC + PE32 runtime.
set -euo pipefail
ulimit -c 0 2>/dev/null || true
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
TMP="$(mktemp -d /tmp/opencode/test_i386_async_file.XXXXXX 2>/dev/null || mktemp -d /tmp/test_i386_async_file.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

cat >"$TMP/import.asm" <<'EOF'
import "std/i386/async_file.asm" as af
assert af.AsyncFileJob.SIZE == 32
assert af.AsyncFileJob.ALIGN == 4
assert af.AsyncFileJob.op == 0
assert af.AsyncFileJob.result == 12
assert af.KIND_READ == 1
assert af.KIND_WRITE == 2
assert af.KIND_COPY == 3
assert af.WAIT_FOREVER_LO == 0xffffffff
assert af.WAIT_FOREVER_HI == 0xffffffff
assert af.ERR_IO == -1005
assert af.ERR_IN_USE == -1006
EOF
for t in sysv_x86 win32_x86; do
	"$SAP" build --emit obj -t "$t" "$TMP/import.asm" -o "$TMP/zero-$t.obj"
	size -A "$TMP/zero-$t.obj" >"$TMP/sections"
	awk '$1 == ".text" && $2 != 0 {exit 1}' "$TMP/sections"
	"$SAP" check --contracts --lint --fmt --check-unemitted --emit obj -t "$t" --failures-only std/i386/async_file.asm >"$TMP/check-$t.log"
	grep '0 violated, 0 unproven, 0 findings' "$TMP/check-$t.log"
done

"$SAP" advise --intent --contracts --check-unemitted --emit obj -t sysv_x86 std/i386/async_file.asm >"$TMP/intent"
if grep -F '[call-stack-unaligned]' "$TMP/intent"; then exit 1; fi
symbols=init,read_start,write_start,copy_start,poll,wait,release,abandon,start_read,start_write,start_copy
"$SAP" export -t sysv_x86 --header "$TMP/api.h" --def "$TMP/api.def" "std/i386/async_file.asm::$symbols" -o "$TMP/async.o" >"$TMP/export-linux.log" 2>&1
readelf -h "$TMP/async.o" >"$TMP/elf-header"
grep -q 'Intel 80386' "$TMP/elf-header"
readelf -rW "$TMP/async.o" >"$TMP/relocations"
if grep -w R_386_32 "$TMP/relocations"; then exit 1; fi
grep -q 'R_386_PLT32.*pthread_create' "$TMP/relocations"
if ! cc -m32 -x c -o "$TMP/probe" - <<<'int main(void){return 0;}' 2>/dev/null || ! "$TMP/probe"; then
	if [[ ${CI_GROUP:-} == core ]]; then echo 'FAIL: missing Linux i386 runtime'; exit 1; fi
	echo 'SKIP: missing Linux i386 runtime'
else
	gcc -m32 -shared -pthread "$TMP/async.o" -Wl,-z,text -Wl,-z,defs -o "$TMP/libasync-file.so"
	readelf -d "$TMP/libasync-file.so" >"$TMP/dynamic"
	if grep -q TEXTREL "$TMP/dynamic"; then exit 1; fi
	gcc -m32 -Wall -Wextra -Werror -I"$TMP" -O2 -pthread tests/fixtures/i386/async_file/linux.c -ldl -o "$TMP/linux-caller"
	mkdir -p "$TMP/linux-runtime"
	timeout 30 "$TMP/linux-caller" "$TMP/libasync-file.so" "$TMP/linux-runtime"
	gcc -m32 -shared -pthread -fPIC -O2 "$TMP/async.o" tests/fixtures/i386/async_file/linux_faults.c \
		-Wl,-z,text,-z,defs,--wrap=free,--wrap=write,--wrap=close,--wrap=rename -o "$TMP/faults.so"
	timeout 30 "$TMP/linux-caller" "$TMP/faults.so" "$TMP/linux-runtime"
fi

"$SAP" export -t win32_x86 --header "$TMP/win-api.h" --def "$TMP/async.def" "std/i386/async_file.asm::$symbols" -o "$TMP/async.obj"
llvm-readobj --file-header "$TMP/async.obj" >"$TMP/coff-header"
grep -q 'IMAGE_FILE_MACHINE_I386' "$TMP/coff-header"
for header in "$TMP/api.h" "$TMP/win-api.h"; do
	grep -Fq 'int32_t wait(AsyncFileJob *job, uint64_t timeout_ns)' "$header"
	grep -Fq 'int32_t start_write(AsyncFileJob *job,' "$header"
done

WIN="$TMP/windows"; mkdir -p "$WIN"
cat >"$WIN/kernel32.def" <<'EOF'
LIBRARY KERNEL32.dll
EXPORTS
CreateThread@24
CloseHandle@4
WaitForSingleObject@8
Sleep@4
SuspendThread@4
ResumeThread@4
CreateFileA@28
ReadFile@20
WriteFile@20
MoveFileExA@12
DeleteFileA@4
GetLastError@0
GetTickCount@0
CreateEventA@16
SetEvent@4
InitializeCriticalSection@4
DeleteCriticalSection@4
EnterCriticalSection@4
LeaveCriticalSection@4
CreateNamedPipeA@32
ConnectNamedPipe@8
VirtualAlloc@16
VirtualFree@12
VirtualProtect@16
LoadLibraryA@4
GetProcAddress@8
FreeLibrary@4
ExitProcess@4
GetModuleHandleA@4
GetModuleFileNameA@12
GetCommandLineA@0
GetStdHandle@4
EOF
cat >"$WIN/msvcrt.def" <<'EOF'
LIBRARY MSVCRT.dll
EXPORTS
malloc
calloc
realloc
free
memcpy
strlen
EOF
llvm-dlltool -k -m i386 -d "$WIN/kernel32.def" -l "$WIN/kernel32.lib"
llvm-dlltool -k -m i386 -d "$WIN/msvcrt.def" -l "$WIN/msvcrt.lib"
lld-link /dll /machine:x86 /noentry /def:"$TMP/async.def" /out:"$WIN/async_file32.dll" "$TMP/async.obj" "$WIN/kernel32.lib" "$WIN/msvcrt.lib"
clang --target=i686-pc-windows-msvc -I"$TMP" -ffreestanding -fno-builtin -fno-stack-protector -O2 -Wall -Wextra -Werror -c tests/fixtures/i386/async_file/windows_caller.c -o "$WIN/windows_caller.obj"
llvm-nm --undefined-only "$WIN/windows_caller.obj" >"$TMP/undefined"
if grep -Eq ' (memset|memcpy|malloc|free|__.*mul|__.*div)' "$TMP/undefined"; then exit 1; fi
lld-link /entry:start /subsystem:console /nodefaultlib /machine:x86 /out:"$WIN/async_file_caller.exe" "$WIN/windows_caller.obj" "$WIN/kernel32.lib"
for image in async_file32.dll async_file_caller.exe; do
	llvm-readobj --file-header "$WIN/$image" >"$TMP/pe-header"
	grep -q 'IMAGE_FILE_MACHINE_I386' "$TMP/pe-header"
done
if [ -n "${SAPPHIRE_WINDOWS_STAGE:-}" ]; then
 mkdir -p "$SAPPHIRE_WINDOWS_STAGE/i386-async"
 cp "$WIN/async_file32.dll" "$WIN/async_file_caller.exe" "$SAPPHIRE_WINDOWS_STAGE/i386-async/"
fi
printf 'PASS: i386 async_file Linux runtime + PE32 binaries\n'
