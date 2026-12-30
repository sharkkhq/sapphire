#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tests/test_common.sh
sap=$(realpath "${SAPPHIRE:-./sapphire}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
abis=sysv_x64,aapcs64,darwin_x64,darwin_a64,win64_x64,win64_a64
"$sap" check --profile stdlib --failures-only -t "$abis" std/os/fs.asm
"$sap" check --profile stdlib --failures-only -t "$abis" std/storage/atomic_file.asm
for target in sysv_x64 aapcs64; do
    "$sap" build -t "$target" tests/fixtures/track1/open.asm -o "$tmp/$target"
    chmod +x "$tmp/$target"
    mkdir "$tmp/$target-run"; mkdir "$tmp/$target-run/held"
    : > "$tmp/$target-run/held/distinct"
    (cd "$tmp/$target-run"; if [[ $target == sysv_x64 ]]; then run_x64 "$tmp/$target"; else run_a64 "$tmp/$target"; fi)
    test "$(cat "$tmp/$target-run/held/child")" = ABC
    test "$(stat -c %a "$tmp/$target-run/held/child")" = 600
    test "$(cat "$tmp/$target-run/held/atomic")" = ABC
    test "$(stat -c %i "$tmp/$target-run/held/child")" = "$(stat -c %i "$tmp/$target-run/held/link")"
    mkdir "$tmp/$target-race"; mkdir "$tmp/$target-race/held"
    if [[ $target == sysv_x64 ]]; then runner=run_x64; else runner=run_a64; fi
    (
        cd "$tmp/$target-race"
        "$runner" "$tmp/$target" race &
        p1=$!
        "$runner" "$tmp/$target" race &
        p2=$!
        set +e
        wait "$p1"; s1=$?
        wait "$p2"; s2=$?
        set -e
        codes=$(printf '%s\n%s\n' "$s1" "$s2" | sort -n | tr '\n' ' ')
        test "$codes" = "0 17 "
        test -f "$tmp/$target-race/held/race"
    )
done
bash tests/test_std_atomic_file.sh
bash tests/test_std_atomic_publish.sh
echo 'PASS: open/identity, races, CLOEXEC, directory barriers and atomic sync injection'
