#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tests/test_common.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

printf 'import "std/unicode/grapheme.hydro" as grapheme\n' > "$work/import.asm"
for abi in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"${SAPPHIRE:-./sapphire}" build -t "$abi" "$work/import.asm" -o "$work/$abi.bin"
	test "$(wc -c < "$work/$abi.bin")" -eq 0
	echo "$abi: 0-byte import"
done

if ! output=$("${SAPPHIRE:-./sapphire}" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --check-unemitted --std-pin --pin-safe --lint --fmt --contracts --failures-only std/unicode/grapheme.hydro 2>&1); then
	printf '%s\n' "$output"
	exit 1
fi
hits=$(printf '%s\n' "$output" | grep -c '# check summary: .* proven, 0 violated, 0 unproven, 0 findings' || true)
if [[ $hits -ne 6 ]]; then
	printf '%s\n' "$output"
	exit 1
fi
printf '%s\n' "$output"

cat > "$work/test.hydro" <<'HYDRO'
import "std/unicode/grapheme.hydro" as grapheme
import "std/unicode/utf.hydro" as utf

region text
function expect(it: *grapheme.GraphemeIter, start: usize, len: usize): bool
	local actual_start, actual_len = grapheme.grapheme_next(it)
	return actual_start == start and actual_len == len
end

function append(src: *u8, pos: usize, cp: u32): usize
	return pos + utf.utf8_encode(cp, &src[pos])
end

export function main(argc: u64, argv: **const u8, envp: **const u8): i64
	local bytes: [128]u8
	local it: grapheme.GraphemeIter
	grapheme.grapheme_init(nil, &bytes[0], 1)
	if expect(nil, 0, 0) ~= true then return 1 end
	grapheme.grapheme_init(&it, nil, 12)
	if it.src ~= nil or it.len ~= 12 or it.pos ~= 0 or not expect(&it, 0, 0) or it.pos ~= 0 then return 2 end
	if grapheme.grapheme_count(nil, 12) ~= 0 or grapheme.grapheme_count(&bytes[0], 0) ~= 0 then return 3 end
	grapheme.grapheme_init(&it, &bytes[0], 0)
	if not expect(&it, 0, 0) then return 4 end
	if not grapheme.is_grapheme_extend(0x0300) or not grapheme.is_grapheme_extend(0x036f) or grapheme.is_grapheme_extend(0x0370) then return 5 end
	if not grapheme.is_grapheme_extend(0x1ab0) or not grapheme.is_grapheme_extend(0x1aff) or grapheme.is_grapheme_extend(0x1b00) then return 6 end
	if not grapheme.is_grapheme_extend(0x1dc0) or not grapheme.is_grapheme_extend(0x1dff) or grapheme.is_grapheme_extend(0x1e00) then return 7 end
	if not grapheme.is_grapheme_extend(0x20d0) or not grapheme.is_grapheme_extend(0x20ff) or grapheme.is_grapheme_extend(0x2100) then return 8 end
	if not grapheme.is_grapheme_extend(0xfe00) or not grapheme.is_grapheme_extend(0xfe0f) or grapheme.is_grapheme_extend(0xfe10) then return 9 end
	if not grapheme.is_grapheme_extend(0xfe20) or not grapheme.is_grapheme_extend(0xfe2f) or grapheme.is_grapheme_extend(0xfe30) then return 10 end
	if not grapheme.is_grapheme_extend(0xe0100) or not grapheme.is_grapheme_extend(0xe01ef) or grapheme.is_grapheme_extend(0xe01f0) then return 11 end
	if not grapheme.is_grapheme_extend(0x1f3fb) or not grapheme.is_grapheme_extend(0x1f3ff) or grapheme.is_grapheme_extend(0x1f400) or grapheme.is_grapheme_extend(0x200d) then return 12 end
	local n: usize = 0
	n = append(&bytes[0], n, 0x41); n = append(&bytes[0], n, 0x0301); n = append(&bytes[0], n, 0x42); n = append(&bytes[0], n, 0x43)
	grapheme.grapheme_init(&it, &bytes[0], n)
	if it.src ~= &bytes[0] or it.len ~= n or it.pos ~= 0 or grapheme.grapheme_count(&bytes[0], n) ~= 3 then return 13 end
	if not expect(&it, 0, 3) or not expect(&it, 3, 1) or not expect(&it, 4, 1) or not expect(&it, 0, 0) or it.pos ~= 5 then return 14 end
	grapheme.grapheme_init(&it, &bytes[0], n)
	it.pos = n + 1
	if not expect(&it, 0, 0) or it.pos ~= n + 1 then return 15 end
	n = 0
	n = append(&bytes[0], n, 0x0d); n = append(&bytes[0], n, 0x0a); n = append(&bytes[0], n, 0x0a); n = append(&bytes[0], n, 0x0d); n = append(&bytes[0], n, 0x41); n = append(&bytes[0], n, 0x7f); n = append(&bytes[0], n, 0x0301); n = append(&bytes[0], n, 0x9f); n = append(&bytes[0], n, 0x2028); n = append(&bytes[0], n, 0x2029); n = append(&bytes[0], n, 0x200d)
	grapheme.grapheme_init(&it, &bytes[0], n)
	if not expect(&it, 0, 2) or not expect(&it, 2, 1) or not expect(&it, 3, 1) or not expect(&it, 4, 1) or not expect(&it, 5, 1) or not expect(&it, 6, 2) or not expect(&it, 8, 2) or not expect(&it, 10, 3) or not expect(&it, 13, 3) or not expect(&it, 16, 3) or not expect(&it, 0, 0) then return 16 end
	if grapheme.grapheme_count(&bytes[0], n) ~= 10 then return 17 end
	n = 0
	n = append(&bytes[0], n, 0x1100); n = append(&bytes[0], n, 0xa97c); n = append(&bytes[0], n, 0x1160); n = append(&bytes[0], n, 0xd7c6); n = append(&bytes[0], n, 0x11a8); n = append(&bytes[0], n, 0xd7fb); n = append(&bytes[0], n, 0xac00); n = append(&bytes[0], n, 0xac01); n = append(&bytes[0], n, 0x11a8); n = append(&bytes[0], n, 0x1100); n = append(&bytes[0], n, 0xac1c); n = append(&bytes[0], n, 0x1160); n = append(&bytes[0], n, 0x11a8); n = append(&bytes[0], n, 0xd7a3)
	grapheme.grapheme_init(&it, &bytes[0], n)
	if not expect(&it, 0, 18) or not expect(&it, 18, 3) or not expect(&it, 21, 6) or not expect(&it, 27, 12) or not expect(&it, 39, 3) or not expect(&it, 0, 0) then return 18 end
	if grapheme.grapheme_count(&bytes[0], n) ~= 5 then return 19 end
	n = 0
	n = append(&bytes[0], n, 0x1f600); n = append(&bytes[0], n, 0x0301); n = append(&bytes[0], n, 0xfe0f); n = append(&bytes[0], n, 0x200d); n = append(&bytes[0], n, 0x2600); n = append(&bytes[0], n, 0x200d); n = append(&bytes[0], n, 0x231a); n = append(&bytes[0], n, 0x200d); n = append(&bytes[0], n, 0x0301); n = append(&bytes[0], n, 0x1faff); n = append(&bytes[0], n, 0x0301); n = append(&bytes[0], n, 0x41); n = append(&bytes[0], n, 0x200d); n = append(&bytes[0], n, 0x2600)
	grapheme.grapheme_init(&it, &bytes[0], n)
	if not expect(&it, 0, 26) or not expect(&it, 26, 6) or not expect(&it, 32, 4) or not expect(&it, 36, 3) or not expect(&it, 0, 0) then return 20 end
	if grapheme.grapheme_count(&bytes[0], n) ~= 4 then return 21 end
	n = 0
	n = append(&bytes[0], n, 0x1f1e6); n = append(&bytes[0], n, 0x1f1e7); n = append(&bytes[0], n, 0x1f1e8); n = append(&bytes[0], n, 0x1f1e9); n = append(&bytes[0], n, 0x1f1ea); n = append(&bytes[0], n, 0x0301); n = append(&bytes[0], n, 0x1f1eb); n = append(&bytes[0], n, 0x1f1ff)
	grapheme.grapheme_init(&it, &bytes[0], n)
	if not expect(&it, 0, 8) or not expect(&it, 8, 8) or not expect(&it, 16, 6) or not expect(&it, 22, 8) or not expect(&it, 0, 0) then return 22 end
	if grapheme.grapheme_count(&bytes[0], n) ~= 4 then return 23 end
	n = 0
	n = append(&bytes[0], n, 0x1f000); n = append(&bytes[0], n, 0x0301); n = append(&bytes[0], n, 0x2600); n = append(&bytes[0], n, 0x200d); n = append(&bytes[0], n, 0x200d); n = append(&bytes[0], n, 0x1faff)
	grapheme.grapheme_init(&it, &bytes[0], n)
	if not expect(&it, 0, 6) or not expect(&it, 6, 9) or not expect(&it, 15, 4) or not expect(&it, 0, 0) then return 29 end
	n = 0
	n = append(&bytes[0], n, 0x1f1e6); n = append(&bytes[0], n, 0x200d); n = append(&bytes[0], n, 0x1f600)
	grapheme.grapheme_init(&it, &bytes[0], n)
	if not expect(&it, 0, 7) or not expect(&it, 7, 4) or not expect(&it, 0, 0) or grapheme.grapheme_count(&bytes[0], n) ~= 2 then return 30 end
	n = 0
	n = append(&bytes[0], n, 0x200b); n = append(&bytes[0], n, 0x0301); n = append(&bytes[0], n, 0x61); n = append(&bytes[0], n, 0x200c)
	grapheme.grapheme_init(&it, &bytes[0], n)
	if not expect(&it, 0, 3) or not expect(&it, 3, 2) or not expect(&it, 5, 4) or not expect(&it, 0, 0) or grapheme.grapheme_count(&bytes[0], n) ~= 3 then return 31 end
	bytes[0] = 0xf0; bytes[1] = 0x90; bytes[2] = 0x80; bytes[3] = 0x41
	grapheme.grapheme_init(&it, &bytes[0], 4)
	if not expect(&it, 0, 3) or not expect(&it, 3, 1) or not expect(&it, 0, 0) or grapheme.grapheme_count(&bytes[0], 4) ~= 2 then return 24 end
	bytes[0] = 0xed; bytes[1] = 0xa0; bytes[2] = 0x80
	grapheme.grapheme_init(&it, &bytes[0], 3)
	if not expect(&it, 0, 1) or not expect(&it, 1, 1) or not expect(&it, 2, 1) or not expect(&it, 0, 0) then return 25 end
	bytes[0] = 0xe2; bytes[1] = 0x82
	grapheme.grapheme_init(&it, &bytes[0], 2)
	if not expect(&it, 0, 2) or not expect(&it, 0, 0) then return 26 end
	local first: u32 = 0
	while first < 256 do
		local second: u32 = 0
		while second < 256 do
			bytes[0] = first as u8; bytes[1] = second as u8
			grapheme.grapheme_init(&it, &bytes[0], 2)
			local covered: usize = 0
			while covered < 2 do
				local start, width = grapheme.grapheme_next(&it)
				if start ~= covered or width == 0 or width > 2 - covered then return 27 end
				covered += width
			end
			if it.pos ~= 2 or not expect(&it, 0, 0) or grapheme.grapheme_count(&bytes[0], 2) == 0 then return 28 end
			second += 1
		end
		first += 1
	end
	return 0
end
end
HYDRO

for abi in sysv_x64 aapcs64; do
	"${HYDRO:-./hydro}" build -t "$abi" "$work/test.hydro" -o "$work/$abi"
	if [[ $abi == sysv_x64 && $X64_CAN_RUN == 1 ]]; then
		run_x64 "$work/$abi"
	elif [[ $abi == aapcs64 && ( $HOST_ARCH == aarch64 || -n $A64_QEMU ) ]]; then
		run_a64 "$work/$abi"
	else
		echo "$abi: built, runtime skipped (no runner)"
		continue
	fi
	echo "$abi: grapheme boundaries and malformed input passed"
done
