#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT"
source tests/test_common.sh
TMP=$(mktemp -d "${TMPDIR:-/tmp}/hydro-byte-ops.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/ops.hydro" <<'EOF'
// Each bit identifies a high nibble with TOML whitespace or punctuation.
const lo_lut: [16]u8 = {2,0,2,2,0,0,0,2,0,1,1,24,10,29,2,0}
const hi_lut: [16]u8 = {1,0,2,4,0,8,0,16,0,0,0,0,0,0,0,0}
const nibble: u32 = 4
region text
noinline function scan(p: *const u8): u32
	local bytes = load_u8x16(p)
	local low = tbl(load_u8x16(&lo_lut[0]), bytes & 0x0f)
	local high = shuffle(load_u8x16(&hi_lut[0]), bytes >> nibble)
	return movemask(~cmpeq(low & high, u8x16(0)))
end

noinline function rotate(v: u8x16): u8x16
	return (v >> 4) | (v << 4)
end

export function main(): i64
	local input: [34]u8
	local output: [34]u8
	output[0] = 17
	output[33] = 19
	for seed in 0 ..< 256 do
		local mask: u32 = 0
		for lane in 0 ..< 32 do
			local x = (seed + lane * 53) as u8
			input[lane + 1] = x
			if lane < 16 then
				if x == 9 or x == 10 or x == 13 or x == 32 or x == 34 or x == 35 or x == 39 or x == 44 or x == 46 or x == 61 or x == 91 or x == 92 or x == 93 or x == 123 or x == 125 then
					mask = mask | ((1 as u32) << (lane as u32))
				end
			end
		end
		if scan(&input[1]) ~= mask then return 1 end
		local v = load_u8x16(&input[1])
		store_u8x16(&output[1], ((v >> 4) | (v << 2)) ^ ~u8x16(0x5a))
		store_u8x16(&output[17], cmpeq(v & 15, u8x16(7)))
		for lane in 0 ..< 16 do
			local x = input[lane + 1] as u32
			if output[lane + 1] ~= (((x >> 4) | (x << 2)) ^ 0xa5) as u8 then return 2 end
			local expected: u8 = 0
			if (x & 15) == 7 then expected = 255 end
			if output[lane + 17] ~= expected then return 3 end
		end
		local wide = load_u8x32(&input[1])
		local flags = cmpeq(wide & 7, u8x32(0))
		store_u8x32(&output[1], ~((wide >> 7) | (wide << 1)) ^ flags)
		for lane in 0 ..< 32 do
			local x = input[lane + 1] as u32
			local expected = (x >> 7) | (x << 1)
			if (x & 7) ~= 0 then expected = expected ^ 255 end
			if output[lane + 1] ~= (expected as u8) then return 4 end
		end
		if output[0] ~= 17 or output[33] ~= 19 then return 5 end
		if movemask(cmpeq(rotate(rotate(v)), v)) ~= 65535 then return 6 end
		store_u8x32(&input[2], load_u8x32(&input[1]))
		for lane in 0 ..< 32 do
			if input[lane + 2] ~= ((seed + lane * 53) as u8) then return 7 end
		end
	end
	return 0
end
end
EOF

cat > "$TMP/wrap.asm" <<'EOF'
import "std/host_exe.asm" as host
import "ops.asm" as m
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=m.main)
emit m.text
emit m.rodata
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

for target in sysv_x64 aapcs64; do
	./sapphire build -t "$target" tools/hydro/hydro.asm -o "$TMP/hydro-$target"
	chmod +x "$TMP/hydro-$target"
done
run_x64 "$TMP/hydro-sysv_x64" compile --reproducible "$TMP/ops.hydro" -o "$TMP/ops.asm"
run_a64 "$TMP/hydro-aapcs64" compile --reproducible "$TMP/ops.hydro" -o "$TMP/arm.asm"
cmp "$TMP/ops.asm" "$TMP/arm.asm"
./sapphire check --profile strict --check-unemitted --failures-only -t sysv_x64,aapcs64 "$TMP/ops.asm"
for target in sysv_x64 aapcs64; do
	for mode in text direct; do
		source_file="$TMP/wrap.asm"
		if [[ $mode == direct ]]; then source_file="$TMP/ops.hydro"; fi
		echo "byte SIMD: $target $mode"
		./sapphire build --no-cache --no-legacy-hydro-text -t "$target" -I "$TMP" "$source_file" -o "$TMP/run"
		chmod +x "$TMP/run"
		if [[ $target == aapcs64 ]]; then
			run_a64 "$TMP/run"
		elif [[ $HOST_ARCH != x86_64 ]] || ! grep -qw avx2 /proc/cpuinfo; then
			"${X64_QEMU:-qemu-x86_64}" -cpu max "$TMP/run"
		else
			"$TMP/run"
		fi
	done
done

for stmt in 'local x = v >> 0' 'local x = v << 8' 'local x = v >> n' 'local x = v & u8x32(0)' 'local x = cmpeq(v, u8x32(0))' 'store_u8x16(p, v)' 'store_u8x32(q, v)' 'local x = load_u8x16(n)'; do
	if echo "region text function f(v: u8x16, n: u8, p: *const u8, q: *u8) $stmt end end" | ./hydro check - >"$TMP/error" 2>&1; then
		echo "unexpectedly accepted: $stmt" >&2
		exit 1
	fi
	grep -q 'error:' "$TMP/error"
done
echo 'PASS: Hydro byte SIMD scanner'
