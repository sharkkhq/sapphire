#!/usr/bin/env bash
# tests/test_i386_lock.sh — std/i386/lock.asm verification suite (Issue #310 part 3 / #290)
# Covers: 0-byte import, direct sysv_x86+win32_x86 contract/lint/fmt/pin-safe gate,
# i386 export headers/objects, Linux 32-bit PIC shared library with native C caller
# plus 32/64 interop against std/os/lock.asm, Windows PE32 DLL + freestanding C caller,
# and optional staging for the Windows lab VM.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
TMP="$(mktemp -d /tmp/opencode/test_i386_lock.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

PASS=0
FAIL=0
pass() { echo "  [PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $1" >&2; FAIL=$((FAIL + 1)); exit 1; }

[ -x "$SAPPHIRE" ] || fail "sapphire not executable at $SAPPHIRE"

echo "=== 1. Zero-Byte Import & Layout Assertions ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/i386/lock.asm" as lock

assert lock.Lock.SIZE == 20
assert lock.Lock.ALIGN == 4
assert lock.LockHolder.SIZE == 80
assert lock.BUSY == 1
assert lock.UNKNOWN == 2
assert lock.ERR_IO == -5
assert lock.ERR_CLOSED == -9
assert lock.ERR_STATE == -16
assert lock.ERR_INVAL == -22
assert lock.ERR_LABEL == -34
assert lock.STATE_INVALID == 3
if_abi sysv_x86
	assert lock.LockHolder.ALIGN == 4
elseif_abi win32_x86
	assert lock.LockHolder.ALIGN == 8
end
EOF
"$SAPPHIRE" build --target sysv_x86 "$TMP/imp.asm" -o "$TMP/imp_sysv.bin"
sz="$(wc -c < "$TMP/imp_sysv.bin" | tr -d ' ')"
[ "$sz" -eq 0 ] || fail "import-only sysv_x86 emitted $sz bytes (expected 0)"
"$SAPPHIRE" build --target win32_x86 --emit obj "$TMP/imp.asm" -o "$TMP/impw.obj"
if llvm-readobj --sections "$TMP/impw.obj" | grep -q 'Name:'; then
	fail "import-only win32_x86 COFF emitted sections"
fi
if llvm-nm "$TMP/impw.obj" | grep -Eq ' [Tt] '; then
	fail "import-only win32_x86 COFF emitted code symbols"
fi
pass "std/i386/lock.asm emits no code on import (sysv_x86 0-byte; win32_x86 empty COFF)"

echo "=== 2. Direct 32-bit Contract, Lint, Format & Pin-Safe Gate ==="
"$SAPPHIRE" check --target sysv_x86 --check-unemitted --contracts --lint --fmt --pin-safe --failures-only \
	std/i386/lock.asm
"$SAPPHIRE" check --target win32_x86 --check-unemitted --contracts --lint --fmt --pin-safe --failures-only \
	std/i386/lock.asm
pass "sysv_x86 and win32_x86 direct gates report 0 findings"

echo "=== 3. i386 Export Objects & C Header ==="
"$SAPPHIRE" export --target sysv_x86 \
	std/i386/lock.asm::open,try,try_labeled,acquire,acquire_labeled,release,close,holder \
	--header "$TMP/lock32.h" --emit-asm "$TMP/lock32_wrap.asm" -o "$TMP/lock32.o"
if ! readelf -h "$TMP/lock32.o" | grep -q 'Machine:.*Intel 80386'; then
	fail "sysv_x86 export is not EM_386"
fi
if ! readelf -r "$TMP/lock32.o" | grep -q 'There are no relocations'; then
	fail "sysv_x86 PIC export contains relocations"
fi
for sym in open try try_labeled acquire acquire_labeled release close holder; do
	readelf -sW "$TMP/lock32.o" | grep -Eq "GLOBAL +DEFAULT +1 ${sym}$" \
		|| fail "sysv_x86 export missing global FUNC ${sym}"
	grep -Eq "int32_t ${sym}\\(" "$TMP/lock32.h" \
		|| fail "generated header missing ${sym} prototype"
done
grep -Eq '^int32_t open\(Lock \*lock, const uint8_t \*path\);$' "$TMP/lock32.h" \
	|| fail "open prototype mismatch"
grep -Eq '^int32_t acquire_labeled\(Lock \*lock, uint64_t timeout_ns, const uint8_t \*label, size_t label_len\);$' "$TMP/lock32.h" \
	|| fail "acquire_labeled prototype mismatch"
grep -Eq 'uint64_t acquired_ns;' "$TMP/lock32.h" || fail "LockHolder u64 field missing in header"
pass "sysv_x86 PIC ELF32 object, no relocations, and C99 header verified"

"$SAPPHIRE" export --target win32_x86 \
	std/i386/lock.asm::open,try,try_labeled,acquire,acquire_labeled,release,close,holder \
	--def "$TMP/lock32.def" --dllexport -o "$TMP/lockw32.obj"
for sym in open try try_labeled acquire acquire_labeled release close holder; do
	llvm-nm "$TMP/lockw32.obj" | grep -Eq " T _${sym}$" \
		|| fail "win32_x86 export missing _${sym}"
	grep -Eq "^[[:space:]]*${sym}$" "$TMP/lock32.def" \
		|| fail "win32_x86 .def missing ${sym}"
done
llvm-readobj --file-header "$TMP/lockw32.obj" | grep -q 'IMAGE_FILE_MACHINE_I386' \
	|| fail "win32_x86 export is not i386 COFF"
pass "win32_x86 COFF i386 object and plain-name .def verified"

echo "=== 4. Linux 32-bit PIC Shared Library + C Caller + 32/64 Interop ==="
HAVE_M32=0
if printf '#include <dlfcn.h>\nint main(void){return 0;}\n' | gcc -m32 -x c - -ldl -o "$TMP/probe32" 2>/dev/null && "$TMP/probe32"; then
	HAVE_M32=1
fi
if [ "$HAVE_M32" -eq 1 ]; then
	RT="$TMP/linux"
	mkdir -p "$RT"
	cp "$TMP/lock32.o" "$RT/"
	gcc -m32 -shared -Wl,-z,text -Wl,-z,defs "$TMP/lock32.o" -o "$RT/libsap_lock32.so"
	if readelf -d "$RT/libsap_lock32.so" | grep -q 'TEXTREL'; then
		fail "shared library has TEXTREL"
	fi
	gcc -m32 -O2 -Wall -Wextra -Werror \
		"$ROOT/tests/fixtures/i386/lock/linux_caller.c" -ldl -o "$RT/linux_caller"
	"$SAPPHIRE" build --target sysv_x64 "$ROOT/tests/fixtures/lock/linux.asm" -o "$RT/lock_x64"
	chmod +x "$RT/lock_x64"
	cd "$RT"

	./linux_caller N "$RT/neg.lock" || fail "sysv_x86 negative API/state checks failed"
	./linux_caller W "$RT/reuse.lock" || fail "sysv_x86 timed acquire timeout check failed"
	./linux_caller A "$RT/after.lock" after32 || fail "sysv_x86 stale acquire failed"
	./linux_caller d "$RT/after.lock" || fail "sysv_x86 holder not free after release"

	# Release clear failure with successful unlocks leaves stale bytes but markers free.
	./linux_caller F "$RT/clearfail.lock" stale-clear || fail "release clear-failure marker protocol test failed"
	./linux_caller d "$RT/clearfail.lock" || fail "stale payload after clear failure made lock look held"
	./linux_caller A "$RT/clearfail.lock" fresh-clear || fail "new holder did not replace stale clear-failure payload"

	# Clock failure during bounded wait propagates ERR_IO instead of hanging/retrying.
	timeout 5 ./linux_caller Q "$RT/clockfail.lock" || fail "bounded wait did not propagate clock failure"

	# Owner death: killed 32-bit holder releases OS lock; stale metadata ignored.
	./linux_caller H "$RT/death32.lock" doomed32 >/dev/null 2>&1 &
	hpid=$!
	lok=0
	for _ in $(seq 1 300); do
		if ./lock_x64 T "$RT/death32.lock" doomed32 >"$RT/death32.pid" 2>/dev/null; then lok=1; break; fi
		sleep 0.01
	done
	[ "$lok" -eq 1 ] || fail "sysv_x86 holder not observable from 64-bit process"
	[ "$(tr -d '\r\n' < "$RT/death32.pid")" = "$hpid" ] || fail "cross-arch holder pid mismatch (32->64)"
	kill -9 "$hpid"; wait "$hpid" 2>/dev/null || true
	./lock_x64 d "$RT/death32.lock" || fail "64-bit holder diagnostics lied after 32-bit owner death"
	./lock_x64 A "$RT/death32.lock" after32death || fail "64-bit acquire after 32-bit owner death failed"

	# 64-bit owner death: 32-bit probe sees free and acquires after SIGKILL.
	./lock_x64 H "$RT/death64.lock" doomed64 >/dev/null 2>&1 &
	hpid=$!
	lok=0
	for _ in $(seq 1 300); do
		if ./linux_caller T "$RT/death64.lock" doomed64 >"$RT/death64.pid" 2>/dev/null; then lok=1; break; fi
		sleep 0.01
	done
	[ "$lok" -eq 1 ] || fail "64-bit holder not observable from sysv_x86 process"
	[ "$(tr -d '\r\n' < "$RT/death64.pid")" = "$hpid" ] || fail "cross-arch holder pid mismatch (64->32)"
	kill -9 "$hpid"; wait "$hpid" 2>/dev/null || true
	./linux_caller d "$RT/death64.lock" || fail "32-bit holder diagnostics lied after 64-bit owner death"
	./linux_caller A "$RT/death64.lock" after64death || fail "32-bit acquire after 64-bit owner death failed"

	# Paused waiter must recheck the monotonic deadline after sleep before retry.
	./linux_caller H "$RT/late.lock" late-holder >/dev/null 2>&1 &
	lhpid=$!
	lok=0
	for _ in $(seq 1 300); do
		if ./lock_x64 T "$RT/late.lock" late-holder >/dev/null 2>&1; then lok=1; break; fi
		sleep 0.01
	done
	[ "$lok" -eq 1 ] || fail "late-test holder never became observable"
	./linux_caller s "$RT/late.lock" late-waiter >"$RT/late.out" 2>/dev/null &
	wpid=$!
	for _ in $(seq 1 300); do
		if grep -q "WAIT" "$RT/late.out" 2>/dev/null; then break; fi
		sleep 0.01
	done
	grep -q "WAIT" "$RT/late.out" || fail "timed waiter never printed WAIT"
	sleep 0.05
	kill -STOP "$wpid"
	sleep 0.6
	kill -9 "$lhpid" 2>/dev/null || true
	wait "$lhpid" 2>/dev/null || true
	kill -CONT "$wpid"
	wait "$wpid" || fail "paused timed waiter failed"
	grep -q "TIMEOUT" "$RT/late.out" || fail "stopped waiter acquired after deadline"
	./linux_caller d "$RT/late.lock" || fail "lock not free after stopped waiter timeout"

	# Graceful cross-architecture handoff: each side waits for the other's brief holder.
	./lock_x64 h "$RT/grace1.lock" grace64 >/dev/null 2>&1 &
	gpid=$!
	sleep 0.03
	out="$(./linux_caller w "$RT/grace1.lock" wait32)" || fail "32-bit timed wait after 64-bit brief holder failed"
	[ "$out" = "ACQUIRED" ] || fail "unexpected 32-bit wait output '$out'"
	wait "$gpid" || fail "64-bit brief holder failed"

	./linux_caller h "$RT/grace2.lock" grace32 >/dev/null 2>&1 &
	gpid=$!
	sleep 0.03
	out="$(./lock_x64 w "$RT/grace2.lock" wait64)" || fail "64-bit timed wait after 32-bit brief holder failed"
	[ "$out" = "ACQUIRED" ] || fail "unexpected 64-bit wait output '$out'"
	wait "$gpid" || fail "32-bit brief holder failed"

	# Mixed 32/64-bit contention on one shared counter: 4 workers x 50 increments.
	printf '\0\0\0\0\0\0\0\0' > "$RT/data.bin"
	./linux_caller C "$RT/race.lock" w32a "$RT/data.bin" & p1=$!
	./linux_caller C "$RT/race.lock" w32b "$RT/data.bin" & p2=$!
	./lock_x64 C "$RT/race.lock" w64a "$RT/data.bin" & p3=$!
	./lock_x64 C "$RT/race.lock" w64b "$RT/data.bin" & p4=$!
	wait "$p1" || fail "32-bit worker 1 failed"
	wait "$p2" || fail "32-bit worker 2 failed"
	wait "$p3" || fail "64-bit worker 1 failed"
	wait "$p4" || fail "64-bit worker 2 failed"
	./linux_caller V "$RT/data.bin" || fail "mixed 32/64 shared counter lost updates"

	cd "$ROOT"
	pass "Linux sysv_x86 shared library, native C caller, 32/64 interop, death release, timeout & race"
elif [ "${CI_GROUP:-}" = core ]; then
	fail "the core CI job requires a runnable gcc -m32 host"
else
	echo "  [INFO] runnable gcc -m32 host unavailable; skipped Linux runtime suite"
fi

echo "=== 5. Windows PE32 DLL + Freestanding C Caller ==="
HAVE_WIN_TOOLS=0
if command -v clang >/dev/null 2>&1 && command -v lld-link >/dev/null 2>&1 &&
   command -v llvm-dlltool >/dev/null 2>&1 && command -v llvm-readobj >/dev/null 2>&1; then
	HAVE_WIN_TOOLS=1
fi
if [ "$HAVE_WIN_TOOLS" -eq 1 ]; then
	WIN="$TMP/windows"
	mkdir -p "$WIN"
	cat > "$WIN/kernel32.def" <<'EOF'
LIBRARY KERNEL32.dll
EXPORTS
CreateFileA@28
CloseHandle@4
ReadFile@20
WriteFile@20
LockFileEx@24
UnlockFileEx@20
GetLastError@0
GetCurrentProcessId@0
GetSystemTimePreciseAsFileTime@4
QueryPerformanceCounter@4
QueryPerformanceFrequency@4
Sleep@4
LoadLibraryA@4
GetProcAddress@8
ExitProcess@4
CreateProcessA@40
WaitForSingleObject@8
TerminateProcess@8
GetExitCodeProcess@8
GetModuleFileNameA@12
GetTickCount64@0
GetStdHandle@4
GetCommandLineA@0
EOF
	llvm-dlltool -k -m i386 -d "$WIN/kernel32.def" -l "$WIN/kernel32.lib"
	lld-link /dll /machine:x86 /noentry /out:"$WIN/lock32.dll" \
		"$TMP/lockw32.obj" "$WIN/kernel32.lib"
	llvm-readobj --file-header "$WIN/lock32.dll" | grep -q 'IMAGE_FILE_MACHINE_I386' \
		|| fail "lock32.dll is not i386 PE32"
	for sym in open try try_labeled acquire acquire_labeled release close holder; do
		llvm-readobj --coff-exports "$WIN/lock32.dll" | grep -q "Name: ${sym}$" \
			|| fail "lock32.dll missing export ${sym}"
	done
	clang --target=i686-pc-windows-msvc -ffreestanding -fno-builtin -fno-stack-protector \
		-O2 -Wall -Wextra -Werror \
		-c "$ROOT/tests/fixtures/i386/lock/windows_caller.c" -o "$WIN/windows_caller.obj"
	if llvm-nm --undefined-only "$WIN/windows_caller.obj" | grep -Eq ' (memset|memcpy|memmove|malloc|free|__allmul|__udivdi3|__divdi3)$'; then
		fail "Windows C caller emitted CRT/compiler runtime helper references"
	fi
	lld-link /entry:start /subsystem:console /nodefaultlib /machine:x86 \
		/out:"$WIN/lock32_caller.exe" "$WIN/windows_caller.obj" "$WIN/kernel32.lib"
	llvm-readobj --file-header "$WIN/lock32_caller.exe" | grep -q 'IMAGE_FILE_MACHINE_I386' \
		|| fail "lock32_caller.exe is not i386 PE32"
	if [ -n "${SAPPHIRE_WINDOWS_STAGE:-}" ]; then
		mkdir -p "${SAPPHIRE_WINDOWS_STAGE}/i386-lock"
		cp "$WIN/lock32.dll" "$WIN/lock32_caller.exe" "${SAPPHIRE_WINDOWS_STAGE}/i386-lock/"
		echo "  [INFO] staged lock32.dll and lock32_caller.exe in ${SAPPHIRE_WINDOWS_STAGE}/i386-lock"
	fi
	pass "Windows PE32 lock32.dll and freestanding C caller built and verified"
else
	echo "  [INFO] clang/lld-link/llvm-dlltool/llvm-readobj unavailable; skipped Windows PE build"
fi

echo "i386_lock: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ] || exit 1
echo "ALL I386 LOCK TESTS PASSED!"
