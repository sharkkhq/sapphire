#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tests/test_common.sh
sap=$(realpath "${SAPPHIRE:-./sapphire}")
fixture=tests/fixtures/track1/metadata.asm
tmp=$(mktemp -d)
win64_detect
run_windows() {
	cmd.exe /d /c check.exe
}
win_tmp=''
cleanup() {
	rm -rf "$tmp"
	if [[ -n $win_tmp ]]; then
		# Windows on ARM may briefly retain the emulated x64 image after exit.
		rm -rf "$win_tmp" 2>/dev/null || { sleep 1; rm -rf "$win_tmp"; }
	fi
}
trap cleanup EXIT
sapphire_zero_import "$sap" std/os/fs.asm "$tmp"
"$sap" check --contracts --failures-only -t "${SIX_ABI_LIST// /,}" "$fixture"
for target in $SIX_ABI_LIST; do
	echo "metadata: $target"
	"$sap" build -t "$target" "$fixture" -o "$tmp/$target.exe"
	root=$tmp
	case $target in
		sysv_x64) runner=run_x64 ;;
		aapcs64) runner=run_a64 ;;
		win64_x64|win64_a64)
			# This flat PE fixture maps raw offsets to identical RVAs. Pruning must
			# preserve every import address slot, even on non-Windows build hosts.
			python3 - "$tmp/$target.exe" <<'PY'
from pathlib import Path
from struct import unpack_from
import sys

image = Path(sys.argv[1]).read_bytes()
def word(offset):
    return unpack_from('<I', image, offset)[0]

optional = word(60) + 24
entry = word(optional + 120)
while word(entry):
    lookup, address = word(entry), word(entry + 16)
    while word(lookup):
        assert image[lookup:lookup+8] == image[address:address+8], 'PE lookup/address slot mismatch'
        lookup += 8
        address += 8
    assert image[address:address+8] == bytes(8), 'missing PE import terminator'
    entry += 20
PY
			if [[ $target == win64_x64 && $WIN64_X64_CAN_RUN == 0 ]] || [[ $target == win64_a64 && $WIN64_A64_CAN_RUN == 0 ]]; then continue; fi
			if [[ -z $win_tmp ]]; then win_tmp=$(win64_mktemp_dir sapphire_metadata); fi
			root=$win_tmp
			runner=run_windows ;;
		*) continue ;;
	esac
	mkdir -p "$root/$target/held"
	printf abc > "$root/$target/held/data"
	cp "$tmp/$target.exe" "$root/$target/check.exe"
	chmod +x "$root/$target/check.exe"
	if [[ $target == win64_* ]]; then
		(cd "$root/$target" && cmd.exe /c mklink /J existing held >/dev/null)
	else
		ln -s held "$root/$target/existing"
	fi
	status=0
	(cd "$root/$target" && "$runner" ./check.exe) || status=$?
	if [[ $target == win64_* && $status == 77 ]]; then
		echo "SKIP: Windows denied symlink creation; junction and metadata cases passed"
	elif [[ $status != 0 ]]; then
		echo "FAIL: $target metadata case $status" >&2
		exit "$status"
	fi
done
