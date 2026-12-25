#!/usr/bin/env bash
# Produce a self-contained native test directory using the Linux cross-tools.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=${1:-build/windows}
mkdir -p "$out"
export SAPPHIRE_WINDOWS_STAGE="$(cd "$out" && pwd)"
for abi in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"${SAPPHIRE:-./sapphire}" build -t "$abi" tests/fixtures/portable/call_leaf.asm -o "$out/$abi.bin"
done
"${SAPPHIRE:-./sapphire}" build -t win64_a64 src/sapphire.asm -o "$out/sapphire.exe"
"${SAPPHIRE:-./sapphire}" build -t sysv_x64 -D SAP_WINDOWS_X64 src/sapphire.asm -o "$out/sapphire-x64.exe"
bash tests/test_i386_interop.sh
for module in heap net lock proc async_file; do
	bash "tests/test_i386_${module}.sh"
done
bash tests/defogger/test_issue308.sh "$out/observer"
python3 tools/package_windows.py "$out/observer/defogger.exe" "$out/defogger.zip"
"${SAPPHIRE:-./sapphire}" build -t win64_x64 tests/windows/net_bind.asm -o "$out/net-bind.exe"
"${SAPPHIRE:-./sapphire}" build -t win64_x64 tests/windows/net_dns.asm -o "$out/net-dns.exe"
"${SAPPHIRE:-./sapphire}" build -t win64_x64 tests/windows/async_file_win64.asm -o "$out/async-file.exe"
"${SAPPHIRE:-./sapphire}" build -t win64_x64 tests/windows/lock.asm -o "$out/lock.exe"
"${SAPPHIRE:-./sapphire}" build -t win64_x64 tests/windows/detached.asm -o "$out/detached.exe"
"${SAPPHIRE:-./sapphire}" build -t win64_x64 tests/windows/atomic_file.asm -o "$out/atomic.exe"
cp tests/windows/atomic_file.ps1 "$out/"
cp tests/windows/run_async_file_win64.ps1 "$out/"
cp tests/windows/run.ps1 "$out/"
