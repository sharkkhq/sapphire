#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"
TMP="$(mktemp -d /tmp/opencode/test_std_scene_lsht.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

printf 'import "std/scene/snapshot.hydro" as snapshot\n' > "$TMP/import.asm"
for target in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"$KY" build --target "$target" "$TMP/import.asm" -o "$TMP/import_$target.bin"
	test ! -s "$TMP/import_$target.bin"
done
"$KY" check --profile stdlib --target sysv_x64,aapcs64 std/scene/snapshot.hydro > "$TMP/contracts.log"
grep '^# check summary:' "$TMP/contracts.log"
[ "$(grep -Ec '^# check summary: [0-9]+ proven, 0 violated, 0 unproven, 0 findings$' "$TMP/contracts.log")" = 2 ]

python3 "$ROOT/examples/scene_snapshot/fixture.py" "$TMP"
COUNT="$(cat "$TMP/count")"
[ "$COUNT" -gt 0 ]

cat > "$TMP/reader.hydro" <<'EOF'
import "std/scene/snapshot.hydro" as snap

region text
	function _copy(dst: *u8, src: *const u8, length: usize)
		for i in 0 as usize ..< length do dst[i] = src[i] end
	end

	function _equal(a: *const u8, b: *const u8, length: usize): bool
		for i in 0 as usize ..< length do
			if a[i] ~= b[i] then return false end
		end
		return true
	end

	function _u32(p: *const u8): u32
		return (p[0] as u32) | ((p[1] as u32) << 8) | ((p[2] as u32) << 16) | ((p[3] as u32) << 24)
	end

	function _row(p: *const u8, index: usize): *const u8
		return ((p as usize) + index * 480) as *const u8
	end

	function _add(p: *const u8, off: usize): *const u8
		return ((p as usize) + off) as *const u8
	end

	export function run_tests(data: *const u8, seed: *const u8, count: usize): i32
		local dst: snap.Snapshot
		local before: [172]u8
		local raw: *u8 = (&dst) as *u8
		for i in 0 as usize ..< count do
			local row: *const u8 = _row(data, i)
			local length: usize = _u32(row) as usize
			local expected: i32 = _u32(_add(row, 4)) as i32
			local src: *const u8 = _add(row, 8)
			_copy(raw, seed, 172)
			if (src as usize & 3) ~= 1 then return 220 end
			if snap.decode(src, length, &dst) ~= expected then return (i + 1) as i32 end
			if expected ~= 0 then
				if not _equal(raw, seed, 172) then return (65 + i) as i32 end
			else
				if not _equal(raw, _add(row, 296), 172) then return (129 + i) as i32 end
			end
		end
		_copy(raw, seed, 172)
		if snap.decode(nil, 128, &dst) ~= snap.ERR_ARGUMENT then return 221 end
		if snap.decode(data, 128, nil) ~= snap.ERR_ARGUMENT then return 222 end
		if not _equal(raw, seed, 172) then return 223 end
		if snap.decode(_add(_row(data, 1), 8), 288, &dst) ~= 0 then return 224 end
		if snap.decode(_add(_row(data, 2), 8), 128, &dst) ~= 0 then return 225 end
		if dst.flags ~= 3 or dst.mask ~= 7 or dst.sky.intensity ~= 1.5 or dst.fog.density ~= 0.125 then return 226 end
		if snap.decode(_add(_row(data, 3), 8), 288, &dst) ~= 0 then return 227 end
		if dst.flags ~= 3 or dst.mask ~= 7 or dst.highlights.intensity ~= 3.0 or dst.shadows.strength ~= 0.75 then return 228 end
		_copy(&before[0], raw, 172)
		if snap.decode(_add(_row(data, 61), 8), 288, &dst) ~= snap.ERR_FIELD then return 229 end
		if not _equal(raw, &before[0], 172) then return 230 end
		return 0
	end
end
EOF
"$HYDRO" compile -t portable "$TMP/reader.hydro" -o "$TMP/reader.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/scene/snapshot.hydro" as snap
import "$TMP/reader.asm" as reader

pin rt @ sysv_x64:r15, aapcs64:x28
org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)
align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		addr.near @a0, fixtures
		addr.near @a1, seed
		a2 = $COUNT
		invoke reader.run_tests
		a0 := r0
		if_arch x86
			mov eax, 60
			syscall
		elseif_arch aarch64
			mov x8, #93
			svc #0
		end
	end

emit snap.text
emit reader.text
align 16
seed: incbin "$TMP/seed.bin"
byte 0
fixtures: incbin "$TMP/fixtures.bin"
text_end:
mem_end = text_end + 0x1000
EOF
"$KY" check --target sysv_x64,aapcs64 --contracts --failures-only "$TMP/harness.asm" > "$TMP/harness.log"
for target in sysv_x64 aapcs64; do
	"$KY" build --target "$target" --prune --opt max "$TMP/harness.asm" -o "$TMP/run_$target"
	chmod +x "$TMP/run_$target"
	set +e
	if [ "$target" = sysv_x64 ]; then
		if [ "$HOST_ARCH" = x86_64 ]; then "$TMP/run_$target"; else run_x64 "$TMP/run_$target"; fi
	else
		if [ "$HOST_ARCH" = aarch64 ]; then "$TMP/run_$target"; else run_a64 "$TMP/run_$target"; fi
	fi
	status=$?
	set -e
	if [ "$status" -ne 0 ]; then
		if [ "$COUNT" -le 62 ] && [ "$status" -ge 1 ] && [ "$status" -le "$COUNT" ]; then
			echo "FAIL: $target status mismatch for $(sed -n "${status}p" "$TMP/names")"
		elif [ "$COUNT" -le 62 ] && [ "$status" -ge 65 ] && [ "$status" -lt "$((65 + COUNT))" ]; then
			echo "FAIL: $target rollback for $(sed -n "$((status - 64))p" "$TMP/names")"
		elif [ "$COUNT" -le 62 ] && [ "$status" -ge 129 ] && [ "$status" -lt "$((129 + COUNT))" ]; then
			echo "FAIL: $target merged state for $(sed -n "$((status - 128))p" "$TMP/names")"
		else
			echo "FAIL: $target harness check $status"
		fi
		exit 1
	fi
	echo "PASS: $target, $COUNT writer/reference and Hydro reader fixtures"
done
