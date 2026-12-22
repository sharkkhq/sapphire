#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tests/test_common.sh
sap=$(realpath "${SAPPHIRE:-./sapphire}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
abis=sysv_x64,aapcs64,darwin_x64,darwin_a64,win64_x64,win64_a64
echo 'import "std/storage/atomic_file.asm" as atomic' > "$tmp/import.asm"
for target in ${abis//,/ }; do
    "$sap" build -t "$target" "$tmp/import.asm" -o "$tmp/import.bin"
    test ! -s "$tmp/import.bin"
done
"$sap" check --profile stdlib --failures-only -t "$abis" std/storage/atomic_file.asm
"$sap" check --contracts --failures-only -t win64_x64,win64_a64 tests/windows/atomic_file.asm
"$sap" check --contracts --failures-only -t sysv_x64,aapcs64 tests/fixtures/atomic/linux.asm
for target in sysv_x64 aapcs64; do
    "$sap" build -t "$target" tests/fixtures/atomic/linux.asm -o "$tmp/$target"
    chmod +x "$tmp/$target"
    mkdir -p "$tmp/$target-run/nested"
    (
        cd "$tmp/$target-run"
        if [[ $target == sysv_x64 ]]; then run_x64 "$tmp/$target"; else run_a64 "$tmp/$target"; fi
        test -f nested/empty && test ! -s nested/empty
        rm nested/empty
        rmdir nested
        test -z "$(ls -A)"
    )
done
# Force a partial write then EFBIG, without relying on a full disk. The 11-byte
# seed fits, and the 18-byte replacement fails before publication.
if [[ $(uname -m) == x86_64 ]]; then
    python3 - "$tmp" <<'PY'
import pathlib, resource, signal, subprocess, sys
root = pathlib.Path(sys.argv[1])
folder = root/'failure'
(folder/'nested').mkdir(parents=True)
def limit():
    signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
    resource.setrlimit(resource.RLIMIT_FSIZE, (12, 12))
p = subprocess.run([root/'sysv_x64'], cwd=folder, preexec_fn=limit, timeout=5)
assert p.returncode == 12, p.returncode
old = folder/'nested'/'atomic-file-test.bin'
assert old.read_bytes() == b'old-content'
assert list(old.parent.iterdir()) == [old]
PY
fi
echo 'PASS: atomic replacement, write failure, cleanup and idempotent deletion'
