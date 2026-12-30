#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tests/test_common.sh
sap=$(realpath "${SAPPHIRE:-./sapphire}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
abis=sysv_x64,aapcs64,darwin_x64,darwin_a64,win64_x64,win64_a64
printf 'import "std/os/fs.asm" as files\n' > "$tmp/import.asm"
for target in ${abis//,/ }; do
    "$sap" build -t "$target" "$tmp/import.asm" -o "$tmp/import.bin"
    test ! -s "$tmp/import.bin"
done
"$sap" check --profile stdlib --failures-only -t "$abis" std/os/fs.asm
./hydro check std/os/fs.hydro
for target in sysv_x64 aapcs64; do
    "$sap" build -t "$target" tests/fixtures/track1/positional.asm -o "$tmp/$target"
    chmod +x "$tmp/$target"
    mkdir "$tmp/$target-run"
    (cd "$tmp/$target-run"; if [[ $target == sysv_x64 ]]; then run_x64 "$tmp/$target"; else run_a64 "$tmp/$target"; fi)
    python3 - "$tmp/$target-run/positional.bin" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); assert p.stat().st_size == 0x10000000a
with p.open('rb') as f:
 f.seek(0x100000005); assert f.read(5) == bytes([1,2,3,4,5])
PY
done
python3 - "$tmp/sysv_x64" "$tmp/positional-bench" <<'PY'
import os, pathlib, statistics, subprocess, sys, time
binary, folder = sys.argv[1:]; pathlib.Path(folder).mkdir()
results = {2: [], 3: []}
for _ in range(3):
 for mode in (2, 3):
  start = time.perf_counter(); subprocess.run([binary, *(['x'] * (mode - 1))], cwd=folder, check=True); results[mode].append(time.perf_counter()-start)
raw, exact = (statistics.median(results[n]) for n in (2,3))
assert exact < raw * 3, (raw, exact)
print(f'PASS: positional throughput raw={raw:.4f}s exact={exact:.4f}s ratio={exact/raw:.2f}')
PY
for target in sysv_x64 aapcs64; do
    mkdir "$tmp/$target-concurrent"
    (cd "$tmp/$target-concurrent"; if [[ $target == sysv_x64 ]]; then run_x64 "$tmp/$target" x x x; else run_a64 "$tmp/$target" x x x; fi)
    python3 - "$tmp/$target-concurrent/positional.bin" <<'PY'
import pathlib, sys
with pathlib.Path(sys.argv[1]).open('rb') as f:
 f.seek(0x100); assert f.read(5)==bytes([1,2,3,4,5]); f.seek(0x200); assert f.read(5)==bytes([6,7,8,9,10])
PY
done
echo 'PASS: injected positional I/O, sparse offsets, EOF, overflow and 6-ABI checks'
