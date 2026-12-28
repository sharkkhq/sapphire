#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
SAPPHIRE=${SAPPHIRE:-./sapphire}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

abis=sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64
printf 'import "std/audio/whismur.hydro" as wh\nimport "std/audio/whismur_output.hydro" as output\n' > "$tmp/import.asm"
for target in ${abis//,/ }; do
	"$SAPPHIRE" build -t "$target" "$tmp/import.asm" -o "$tmp/import.bin"
	test ! -s "$tmp/import.bin"
done
"$SAPPHIRE" check --target "$abis" --check-unemitted --std-pin --pin-safe --lint --fmt std/audio/whismur.hydro
if [[ -x ${HYDRO:-./hydro} ]]; then
	cat > "$tmp/client.hydro" <<'EOF'
import "std/audio/whismur_types.asm" as wt
import "std/audio/whismur.hydro" as wh
region text
export function mix(engine: *wt.Engine, destination: *f32, capacity: usize, frames: u32): i32
	return wh.render(engine, destination, capacity, frames)
end
end
EOF
	"${HYDRO:-./hydro}" check "$tmp/client.hydro"
fi
for target in sysv_x64 aapcs64; do
	"$SAPPHIRE" build -t "$target" tests/test_std_whismur.asm -o "$tmp/$target"
	chmod +x "$tmp/$target"
done
run_x64 "$tmp/sysv_x64"
run_a64 "$tmp/aapcs64"
echo 'PASS: Whismur serial and concurrent stereo rendering'
bash tests/test_whismur_commands.sh
bash tests/test_whismur_reduce.sh
bash tests/test_whismur_output.sh
