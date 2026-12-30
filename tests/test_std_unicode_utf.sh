#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tests/test_common.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

printf 'import "std/unicode/utf.hydro" as utf\n' > "$work/import.asm"
for abi in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"${SAPPHIRE:-./sapphire}" build -t "$abi" "$work/import.asm" -o "$work/$abi.bin"
	test "$(wc -c < "$work/$abi.bin")" -eq 0
	echo "$abi: 0-byte import"
done

"${SAPPHIRE:-./sapphire}" check \
	--target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt --contracts --failures-only \
	std/unicode/utf.hydro

cat > "$work/both_emit.asm" <<'ASM'
import "std/unicode.hydro" as uni
import "std/unicode/utf.hydro" as utf
emit uni.rodata
emit utf.text
emit uni.text
ASM
for abi in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"${SAPPHIRE:-./sapphire}" build -t "$abi" "$work/both_emit.asm" -o "$work/both_$abi.bin"
done

cat > "$work/test.hydro" <<'HYDRO'
import "std/unicode/utf.hydro" as utf

region text
export function main(argc: u64, argv: **const u8, envp: **const u8): i64
	local bytes: [32]u8
	local wide: [8]u16
	local scalars: [4]u32
	local p = &bytes[1]
	local cp: u32 = 0
	while cp <= 0x110000 do
		local n = utf.utf8_encode(cp, p)
		local le = utf.utf16le_encode(cp, &p[4], 4)
		local be = utf.utf16be_encode(cp, &p[8], 4)
		if (cp >= 0xd800 and cp <= 0xdfff) or cp > 0x10ffff then
			if n ~= 0 or le ~= 0 or be ~= 0 then return 1 end
		else
			if n == 0 or n ~= utf.utf8_encoded_len(cp) or le ~= utf.utf16_encoded_len(cp) * 2 or be ~= le then return 2 end
			local back, size = utf.utf8_decode_prev(p, n)
			if back ~= cp or size ~= n then return 3 end
			local left, ln = utf.utf16le_decode(&p[4], le)
			local right, rn = utf.utf16be_decode(&p[8], be)
			if left ~= cp or right ~= cp or ln ~= le or rn ~= be then return 4 end
		end
		cp += 1
	end
	local i: usize = 0
	while i < 9 do p[i] = 65; i += 1 end
	p[9] = 0xf0; p[10] = 0x90; p[11] = 0x80; p[12] = 66
	local count, valid = utf.utf8_count(p, 13)
	if valid or count ~= 9 or utf.validate_utf8(p, 13) or not utf.validate_utf8(p, 9) then return 5 end
	local bad, prefix = utf.utf8_decode_lossy(&p[9], 4)
	if bad ~= 0xfffd or prefix ~= 3 then return 6 end
	local _, short = utf.utf8_decode_lossy(&p[9], 2)
	if short ~= 2 then return 7 end
	p[10] = 0x8f
	local _, overlong = utf.utf8_decode_lossy(&p[9], 4)
	local _, reverse = utf.utf8_decode_prev(p, 12)
	if overlong ~= 1 or reverse ~= 0 then return 8 end
	wide[1] = 99
	local units, ok = utf.utf8_to_utf16le_z(&p[8], 5, &wide[0], 8)
	if ok or units ~= 1 or wide[0] ~= 65 or wide[1] ~= 0 then return 9 end
	p[10] = 0x90; p[12] = 0x80; wide[1] = 99; wide[2] = 77
	local limited, fits = utf.utf8_to_utf16le_z_lossy(&p[8], 5, &wide[0], 3)
	if fits or limited ~= 1 or wide[1] ~= 0 or wide[2] ~= 77 then return 10 end
	local empty, success = utf.utf8_to_utf16le_z(nil, 1, &wide[0], 1)
	if success or empty ~= 0 or wide[0] ~= 0 then return 11 end
	local points, decoded = utf.utf8_to_utf32(&p[8], 5, &scalars[0], 2)
	if not decoded or points ~= 2 or scalars[0] ~= 65 or scalars[1] ~= 0x10000 then return 12 end
	scalars[0] = 0xfeff
	local written, encoded = utf.utf32_to_utf16be(&scalars[0], 2, p, 6)
	if not encoded or written ~= 6 or not utf.utf16be_has_bom(p, 6) or p[2] ~= 0xd8 or p[4] ~= 0xdc then return 13 end
	local kept, complete = utf.utf16be_to_utf8_strict(p, 6, &p[8], 7)
	if not complete or kept ~= 7 or not utf.utf8_has_bom(&p[8], 7) then return 14 end
	if utf.utf16be_to_utf8(p, 6, &p[8], 7) ~= 4 or p[8] ~= 0xf0 then return 15 end
	local replaced, lossy = utf.utf16be_to_utf8_lossy(&p[2], 3, &p[8], 6)
	if not lossy or replaced ~= 6 or p[8] ~= 0xef or p[11] ~= 0xef then return 16 end
	scalars[1] = 0xd800
	local strict, clean = utf.utf32_to_utf8(&scalars[0], 2, p, 6)
	local repaired, done = utf.utf32_to_utf8_lossy(&scalars[0], 2, p, 6)
	if clean or strict ~= 3 or not done or repaired ~= 6 or p[5] ~= 0xbd then return 17 end
	local zero, accepted = utf.utf8_to_utf16be_strict(nil, 0, nil, 0)
	if not accepted or zero ~= 0 then return 18 end
	wide[0] = 42
	local wrap_u, wrap_ok = utf.utf8_to_utf16le_z(&p[8], 1, &wide[0], 0x8000000000000001)
	if wrap_ok or wrap_u ~= 0 or wide[0] ~= 0 then return 19 end
	local st: utf.Utf8State
	utf.utf8_init(&st)
	local s0, c0 = utf.utf8_feed_resync(&st, 0xe2)
	local s1, c1 = utf.utf8_feed_resync(&st, 0x82)
	local s2, c2 = utf.utf8_feed_resync(&st, 0xac)
	if s0 ~= -1 or not c0 or s1 ~= -1 or not c1 or s2 ~= 0x20ac or not c2 then return 20 end
	local s3 = utf.utf8_feed(&st, 0xe2)
	local sf = utf.utf8_flush(&st)
	if s3 ~= -1 or sf ~= 0xfffd or utf.utf8_flush(&st) ~= -1 then return 21 end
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
	echo "$abi: UTF round trips and malformed input passed"
done
