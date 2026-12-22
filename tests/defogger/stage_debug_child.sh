#!/usr/bin/env bash
# Build the owned WOW64 debug fixture and stage its native PowerShell test.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=${1:-.}
mkdir -p "$out"

for tool in llvm-dlltool clang lld-link; do
	if ! command -v "$tool" >/dev/null; then
		if [[ ${CI_GROUP:-} == core ]]; then echo "FAIL: missing $tool"; exit 1; fi
		echo "SKIP: $tool needed for the Windows debug fixture"; exit 0
	fi
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/k32.def" <<'EOF'
LIBRARY KERNEL32.dll
EXPORTS
GetStdHandle@4
WriteFile@20
ReadFile@20
ExitProcess@4
Sleep@4
CreateThread@24
GetCurrentThreadId@0
EOF
llvm-dlltool -k -m i386 -d "$tmp/k32.def" -l "$tmp/k32.lib"
# Preserve C frames (including leaf targets); only the software call chain omits EBP.
clang --target=i686-pc-windows-msvc -ffreestanding -fno-builtin -O1 \
	-fno-omit-frame-pointer -mno-omit-leaf-frame-pointer \
	-c tests/defogger/fixtures/windows-debug/fixture.c -o "$tmp/child.obj"
lld-link /entry:start /machine:x86 /largeaddressaware /subsystem:console /nodefaultlib \
	"/out:$out/debug32.exe" "$tmp/child.obj" "$tmp/k32.lib"
cat > "$tmp/console.def" <<'EOF'
LIBRARY KERNEL32.dll
EXPORTS
GetStdHandle
GetCommandLineA
OpenEventA
CreateProcessA
WaitForMultipleObjects
WaitForSingleObject
GetExitCodeProcess
AttachConsole
FreeConsole
GetConsoleWindow
ExitProcess
EOF
printf 'LIBRARY USER32.dll\nEXPORTS\nPostMessageW\n' > "$tmp/user.def"
for lib in console user; do
	llvm-dlltool -m i386:x86-64 -d "$tmp/$lib.def" -l "$tmp/$lib.lib"
done
clang --target=x86_64-pc-windows-msvc -ffreestanding -O2 -fno-stack-protector \
	-c tests/defogger/fixtures/windows-debug/console.c -o "$tmp/console.obj"
lld-link /entry:start /machine:x64 /subsystem:console /nodefaultlib \
	"/out:$out/console.exe" "$tmp/console.obj" "$tmp/console.lib" "$tmp/user.lib"
cp tests/defogger/test_windows_debug.ps1 "$out/test_windows_debug.ps1"
echo 'PASS: owned WOW64 debug fixture and PowerShell test staged'
