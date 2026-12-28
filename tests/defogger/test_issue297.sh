#!/usr/bin/env bash
# Build an owned 32-bit target and a 64-bit observer. The native runner ships
# beside them, so the same artifacts can be tested on a separate Windows host.
set -euo pipefail
cd "$(dirname "$0")/../.."
sap=${SAPPHIRE:-./sapphire}
hydro=${HYDRO:-./hydro}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
out=${1:-$tmp/windows}
mkdir -p "$out"
"$hydro" compile --reproducible tools/defogger/wb/session.hydro -o "$tmp/workbench.asm"
"$hydro" compile --reproducible tools/defogger/wb/session.hydro -o "$tmp/workbench.again.asm"
cmp "$tmp/workbench.asm" "$tmp/workbench.again.asm"
src=tools/defogger/target/windows/session
"$hydro" compile -t win64_x64 --reproducible "$src.hydro" -o "$tmp/session.asm"
"$hydro" compile -t win64_x64 --reproducible "$src.hydro" -o "$tmp/session.again.asm"
cmp "$tmp/session.asm" "$tmp/session.again.asm"
"$hydro" compile -t win64_x64 --reproducible tools/defogger/target/windows/wb_host.hydro -o "$tmp/wb_host.asm"
"$hydro" compile -t win64_x64 --reproducible tools/defogger/target/windows/wb_host.hydro -o "$tmp/wb_host.again.asm"
cmp "$tmp/wb_host.asm" "$tmp/wb_host.again.asm"
"$sap" check --profile strict -t win64_x64 tools/defogger/main.asm > "$tmp/proof"
grep -Eq '[1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings' "$tmp/proof"
revision=$(sh tools/defogger/revision.sh)
"$sap" build -t win64_x64 ${revision:+"$revision"} tools/defogger/main.asm -o "$out/defogger.exe"
version=$(awk -F '"' '/^sapphire = / {print $2}' version.toml)
commit=${revision##*0x}
printf 'defogger %s (commit %s)\n' "$version" "${commit:-unknown}" >"$out/version.txt"
for tool in llvm-dlltool llvm-readobj clang lld-link; do
	if ! command -v "$tool" >/dev/null; then
		if [[ ${CI_GROUP:-} == core ]]; then echo "FAIL: missing $tool"; exit 1; fi
		echo "SKIP: $tool needed for the Windows fixture"; exit 0
	fi
done
llvm-readobj --coff-imports "$out/defogger.exe" > "$tmp/imports"
for fn in OpenProcess CloseHandle IsWow64Process VirtualQueryEx ReadProcessMemory; do
	grep -q "Symbol: $fn " "$tmp/imports"
done
# The complete application can launch its own child processes. Verify that
# the default observer itself depends exclusively on read-only process APIs.
"$sap" build -t win64_x64 tests/defogger/fixtures/windows/observer.asm -o "$tmp/observer.exe"
llvm-readobj --coff-imports "$tmp/observer.exe" > "$tmp/observer.imports"
if grep -Eq 'Symbol: (WriteProcessMemory|SuspendThread|ResumeThread|TerminateProcess|DebugActiveProcess|VirtualProtectEx|SetThreadContext|GetThreadContext|Wow64GetThreadContext|Wow64SetThreadContext|NtSetInformationThread) ' "$tmp/observer.imports"; then
	echo 'FAIL: observer requests invasive APIs'; exit 1
fi
cat > "$tmp/fixture.c" <<'EOF'
__declspec(dllimport) void *__stdcall GetStdHandle(int);
__declspec(dllimport) int __stdcall WriteFile(void *, const void *, unsigned, unsigned *, void *);
__declspec(dllimport) int __stdcall ReadFile(void *, void *, unsigned, unsigned *, void *);
__declspec(dllimport) void __stdcall ExitProcess(unsigned);
static volatile unsigned char marker[] = {0x53,0x61,0x70,0x00,0xff,0x19};
void start(void) {
    char address[12] = "0x00000000\n";
    unsigned value = (unsigned)marker, count = 0;
    for (unsigned i=0; i<8; ++i) address[9-i] = "0123456789abcdef"[(value >> (4*i)) & 15];
    if (!WriteFile(GetStdHandle(-11), address, 11, &count, 0) || count != 11) ExitProcess(2);
    char token;
    if (!ReadFile(GetStdHandle(-10), &token, 1, &count, 0) || count != 1) ExitProcess(3);
    ExitProcess(token == 'x' && marker[0] == 0x53 ? 0 : 4);
}
EOF
printf 'LIBRARY KERNEL32.dll\nEXPORTS\nGetStdHandle@4\nWriteFile@20\nReadFile@20\nExitProcess@4\n' > "$tmp/k32.def"
llvm-dlltool -k -m i386 -d "$tmp/k32.def" -l "$tmp/k32.lib"
clang --target=i686-pc-windows-msvc -ffreestanding -O2 -c "$tmp/fixture.c" -o "$tmp/child.obj"
lld-link /entry:start /machine:x86 /largeaddressaware /subsystem:console /nodefaultlib \
	"/out:$out/child32.exe" "$tmp/child.obj" "$tmp/k32.lib"
lld-link /entry:start /machine:x86 /largeaddressaware:no /subsystem:console /nodefaultlib \
	"/out:$out/child2g.exe" "$tmp/child.obj" "$tmp/k32.lib"
cp tests/defogger/test_windows_wb.ps1 tests/defogger/test_issue297.ps1 "$out/"
echo 'PASS: Win64 observer contracts, imports, reproducibility and owned WOW64 child build'
