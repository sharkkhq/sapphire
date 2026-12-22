#!/usr/bin/env bash
# Build the owned WOW64 allocation fixture and stage its native PowerShell test.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=${1:-.}
mkdir -p "$out"

for tool in llvm-dlltool clang lld-link; do
	if ! command -v "$tool" >/dev/null; then
		if [[ ${CI_GROUP:-} == core ]]; then echo "FAIL: missing $tool"; exit 1; fi
		echo "SKIP: $tool needed for the Windows allocation fixture"; exit 0
	fi
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/kernel32.def" <<'EOF'
LIBRARY KERNEL32.dll
EXPORTS
GetStdHandle@4
ReadFile@20
WriteFile@20
ExitProcess@4
GetCurrentThreadId@0
HeapCreate@12
CreateEventA@16
CreateThread@24
SetEvent@4
WaitForSingleObject@8
EOF
cat > "$tmp/ntdll.def" <<'EOF'
LIBRARY ntdll.dll
EXPORTS
NtAllocateVirtualMemory@24
NtFreeVirtualMemory@16
RtlAllocateHeap@12
RtlReAllocateHeap@16
RtlFreeHeap@12
EOF
for lib in kernel32 ntdll; do
	llvm-dlltool -k -m i386 -d "$tmp/$lib.def" -l "$tmp/$lib.lib"
done
# Preserve the helper frame and a single call site for each allocation loop.
clang --target=i686-pc-windows-msvc -ffreestanding -fno-builtin -O1 \
	-fno-omit-frame-pointer -fno-unroll-loops -fno-optimize-sibling-calls \
	-c tests/defogger/fixtures/windows-allocation/fixture.c -o "$tmp/child.obj"
lld-link /entry:start /machine:x86 /largeaddressaware /subsystem:console /nodefaultlib \
	"/out:$out/alloc32.exe" "$tmp/child.obj" "$tmp/kernel32.lib" "$tmp/ntdll.lib"
cp tests/defogger/test_windows_allocation.ps1 "$out/test_windows_allocation.ps1"
echo 'PASS: owned WOW64 allocation fixture and PowerShell test staged'
