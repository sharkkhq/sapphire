#!/usr/bin/env bash
# tests/test_i386_net.sh — std/i386/net.asm (sysv_x86 PIC ELF + win32_x86 COFF)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
FIX="$ROOT/tests/fixtures/i386/net"
TMP="$(mktemp -d /tmp/opencode/test_i386_net.XXXXXX 2>/dev/null || mktemp -d /tmp/test_i386_net.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

pass() { echo "  [PASS] $*"; }
fail() { echo "  [FAIL] $*" >&2; exit 1; }

[ -x "$SAPPHIRE" ] || fail "sapphire not executable at $SAPPHIRE (run make)"
for tool in readelf gcc clang lld-link llvm-dlltool llvm-readobj llvm-nm; do
	command -v "$tool" >/dev/null 2>&1 || fail "required tool '$tool' not found"
done

SYMS="tcp_listen,tcp_listen_shared,tcp_listen_ex,tcp_listen6,tcp_listen6_shared,tcp_listen6_ex,local_port,close,init,cleanup"

echo "=== 1. Contract proofs, zero-byte import and PIC/COFF object checks ==="
for tgt in sysv_x86 win32_x86; do
	"$SAPPHIRE" check --contracts --check-unemitted --emit obj -t "$tgt" std/i386/net.asm \
		>"$TMP/check_${tgt}.out" || {
		cat "$TMP/check_${tgt}.out" >&2
		fail "$tgt: contract check failed"
	}
	grep -q '10 proven, 0 violated, 0 unproven, 0 findings' "$TMP/check_${tgt}.out" \
		|| fail "$tgt: expected 10 proven contracts"
done
pass "sysv_x86 and win32_x86 contracts proven (10 each)"

cat > "$TMP/import_only.asm" <<'EOF'
import "std/i386/net.asm" as net
EOF
"$SAPPHIRE" build -t sysv_x86 --emit obj "$TMP/import_only.asm" -o "$TMP/import_sysv.o"
"$SAPPHIRE" build -t win32_x86 --emit obj "$TMP/import_only.asm" -o "$TMP/import_win.obj"
if readelf -SW "$TMP/import_sysv.o" | grep -q '\.text'; then
	fail "sysv_x86 import-only object emitted a .text section"
fi
if llvm-readobj --sections "$TMP/import_win.obj" | grep -q 'Name:'; then
	fail "win32_x86 import-only object emitted sections"
fi
pass "import-only emits 0 bytes on both targets"

"$SAPPHIRE" export -t sysv_x86 --header "$TMP/net.h" --def "$TMP/net_sysv.def" \
	--emit-asm "$TMP/wrap_sysv.asm" "std/i386/net.asm::$SYMS" -o "$TMP/net_sysv.o"
"$SAPPHIRE" export -t win32_x86 --header "$TMP/netw.h" --def "$TMP/netw.def" \
	--emit-asm "$TMP/wrap_win.asm" "std/i386/net.asm::$SYMS" -o "$TMP/net_win.obj"

"$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/wrap_sysv.asm" \
	>"$TMP/wrap_sysv.check"
"$SAPPHIRE" check --contracts --emit obj -t win32_x86 "$TMP/wrap_win.asm" \
	>"$TMP/wrap_win.check"
grep -q '10 proven, 0 violated, 0 unproven, 0 findings' "$TMP/wrap_sysv.check" \
	|| fail "sysv_x86 export wrapper contracts failed"
grep -q '10 proven, 0 violated, 0 unproven, 0 findings' "$TMP/wrap_win.check" \
	|| fail "win32_x86 export wrapper contracts failed"

for sym in tcp_listen tcp_listen_shared tcp_listen_ex tcp_listen6 tcp_listen6_shared tcp_listen6_ex local_port close init cleanup; do
	grep -q "^int32_t ${sym}(" "$TMP/net.h" || fail "C header missing ${sym}"
	grep -q "^int32_t ${sym}(" "$TMP/netw.h" || fail "Windows C header missing ${sym}"
done
grep -q 'tcp_listen6(const uint8_t \*addr, uint16_t port_host, int32_t backlog)' "$TMP/net.h" \
	|| fail "C header pointer width/signature mismatch"
pass "exported C headers and wrappers verified"

readelf -h "$TMP/net_sysv.o" | grep -q 'Machine:.*Intel 80386' \
	|| fail "sysv_x86 object is not i386 ELF"
readelf -rW "$TMP/net_sysv.o" | grep -q 'There are no relocations in this file.' \
	|| fail "sysv_x86 object unexpectedly contains relocations"
llvm-readobj --symbols "$TMP/net_win.obj" > "$TMP/net_win.syms"
for sym in _tcp_listen _tcp_listen_shared _tcp_listen_ex _tcp_listen6 _tcp_listen6_shared _tcp_listen6_ex _local_port _close _init _cleanup; do
	grep -q "Name: ${sym}\$" "$TMP/net_win.syms" || fail "win32_x86 object missing ${sym}"
done
for imp in '__imp__WSAStartup@8' '__imp__WSACleanup@0' '__imp__WSAGetLastError@0' \
	'__imp__socket@12' '__imp__closesocket@4' '__imp__setsockopt@20' \
	'__imp__bind@12' '__imp__listen@8' '__imp__getsockname@12'; do
	grep -q "Name: ${imp}\$" "$TMP/net_win.syms" || fail "win32_x86 object missing ${imp}"
done
llvm-readobj --file-header "$TMP/net_win.obj" | grep -q 'Machine: IMAGE_FILE_MACHINE_I386' \
	|| fail "win32_x86 object is not COFF i386"
pass "sysv_x86 ELF has no relocations; win32_x86 COFF has cdecl exports and stdcall IAT imports"

echo "=== 2. Linux i386 PIC shared library + real C caller ==="
gcc -m32 -shared -nostdlib -Wl,-z,text -Wl,-soname,libsap_i386_net.so \
	"$TMP/net_sysv.o" -o "$TMP/libsap_i386_net.so" \
	|| fail "gcc -m32 cannot link a 32-bit Linux shared library"
if readelf -d "$TMP/libsap_i386_net.so" | grep -q 'TEXTREL'; then
	fail "Linux shared library has TEXTREL"
fi
readelf -rW "$TMP/libsap_i386_net.so" | grep -q 'There are no relocations in this file.' \
	|| fail "Linux shared library has unexpected dynamic relocations"
printf '#include <dlfcn.h>\nint main(void){return 0;}\n' \
	| gcc -m32 -x c - -ldl -o "$TMP/probe32" 2>/dev/null \
	|| fail "gcc -m32 cannot compile a 32-bit Linux test binary"
"$TMP/probe32" || fail "gcc -m32 test binary cannot run on this host"
gcc -m32 -O2 -Wall -Wextra -Werror -I"$TMP" "$FIX/linux_caller.c" \
	-L"$TMP" -lsap_i386_net -Wl,-rpath,'$ORIGIN' -o "$TMP/linux_caller"
(cd "$TMP" && ./linux_caller) || fail "32-bit Linux C caller failed"
pass "Linux i386 C caller: exclusive contention, shared opt-in, mode mask vectors, IPv4/IPv6 traffic, restart"

echo "=== 3. Win32 i386 DLL + real C PE caller ==="
llvm-dlltool -k -m i386 -d "$FIX/ws2_32.def" -l "$TMP/ws2_32.lib"
lld-link /dll /machine:x86 /noentry /out:"$TMP/net.dll" \
	/def:"$TMP/netw.def" "$TMP/net_win.obj" "$TMP/ws2_32.lib"
llvm-readobj --coff-exports "$TMP/net.dll" > "$TMP/net_exports.txt"
for sym in tcp_listen tcp_listen_shared tcp_listen_ex tcp_listen6 tcp_listen6_shared \
	tcp_listen6_ex local_port close init cleanup; do
	grep -q "Name: ${sym}\$" "$TMP/net_exports.txt" || fail "DLL missing export ${sym}"
done
llvm-readobj --coff-imports "$TMP/net.dll" > "$TMP/net_imports.txt"
grep -q 'Name: WS2_32.dll' "$TMP/net_imports.txt" || fail "DLL missing WS2_32 dependency"
grep -q 'Symbol: setsockopt' "$TMP/net_imports.txt" || fail "DLL missing setsockopt import"
pass "Win32 i386 DLL exports all plain cdecl names and imports stdcall ws2_32"

{
	echo 'LIBRARY net.dll'
	cat "$TMP/netw.def"
} > "$TMP/net_import.def"
llvm-dlltool -m i386 -d "$TMP/net_import.def" -l "$TMP/net.lib"
cat > "$TMP/kernel32.def" <<'EOF'
LIBRARY KERNEL32.dll
EXPORTS
ExitProcess@4
EOF
llvm-dlltool -k -m i386 -d "$TMP/kernel32.def" -l "$TMP/kernel32.lib"

clang --target=i686-pc-windows-msvc -ffreestanding -fno-builtin -O2 \
	-Wall -Wextra -Werror -I"$TMP" -c "$FIX/win32_caller.c" -o "$TMP/win32_caller.obj"
if llvm-nm "$TMP/win32_caller.obj" | grep -Eq ' U _(memset|memcpy|memmove|strlen)$'; then
	fail "Win32 C caller unexpectedly requires CRT helpers"
fi
lld-link /entry:start /subsystem:console /nodefaultlib /machine:x86 \
	/out:"$TMP/win32_caller.exe" "$TMP/win32_caller.obj" "$TMP/net.lib" \
	"$TMP/ws2_32.lib" "$TMP/kernel32.lib"
llvm-readobj --file-header "$TMP/win32_caller.exe" | grep -q 'Machine: IMAGE_FILE_MACHINE_I386' \
	|| fail "Win32 caller PE is not i386"
llvm-readobj --coff-imports "$TMP/win32_caller.exe" > "$TMP/caller_imports.txt"
grep -q 'Name: net.dll' "$TMP/caller_imports.txt" || fail "Win32 caller does not import net.dll"
pass "Win32 i386 PE caller built and imports net.dll (cdecl) plus ws2_32 (stdcall)"

if [ -n "${SAPPHIRE_WINDOWS_STAGE:-}" ]; then
	stage="$SAPPHIRE_WINDOWS_STAGE/i386-net"
	mkdir -p "$stage"
	cp "$TMP/net.dll" "$TMP/win32_caller.exe" "$stage/"
	pass "staged Win32 DLL and PE caller in $stage"
fi

echo "=== I386 NET CHECKS PASSED ==="
