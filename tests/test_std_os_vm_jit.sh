#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

for target in sysv_x64 aapcs64; do
	"$SAPPHIRE" check --profile stdlib --std-pin --pin-safe --check-unemitted --target "$target" std/os/vm.hydro | grep '0 violated, 0 unproven, 0 findings'
done
printf 'import "std/os/vm.hydro" as vm\n' > "$TMP/import.asm"
for target in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/import.asm" -o "$TMP/import-$target"
	test ! -s "$TMP/import-$target"
done
printf 'import "std/os/vm.hydro" as vm\nemit vm.text\nif_abi win64\nemit vm.iat\nemit vm.idt\nemit vm.rdata\nend\n' > "$TMP/emit.asm"
for target in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/emit.asm" -o "$TMP/emit-$target"
	test -s "$TMP/emit-$target"
done

cat > "$TMP/main.hydro" <<'EOF'
import "std/os/vm.hydro" as vm
import "std/os/fs.hydro" as files

region text

function ordinary(context: *u8, value: u64): u64
	local base = context as *u64
	return base[0] + value
end

function emit_code(code: *u8)
	local words = code as *u32
	asm portable (in(code = code @ abi.arg0), clobber(abi.t0)) [=[
		if_abi sysv_x64
			mov dword [@code], 0x078b48
			mov dword [@code + 3], 0xc3f00148
		elseif_abi aapcs64
			movz w9, 0xf940, lsl 16
			str w9, [@code]
			movz w9, 0x8b01, lsl 16
			str w9, [@code, 4]
			movz w9, 0x03c0
			movk w9, 0xd65f, lsl 16
			str w9, [@code, 8]
		end
	]=]
end

function hex(byte: u8): u64
	if byte >= 48 and byte <= 57 then return (byte - 48) as u64 end
	if byte >= 97 and byte <= 102 then return (byte - 87) as u64 end
	if byte >= 65 and byte <= 70 then return (byte - 55) as u64 end
	return ~0 as u64
end

function maps(code: *u8, mode: u8): i64
	local data: [16384]u8
	local fd = files.open_ro("/proc/self/maps")
	if fd < 0 then return -1 end
	local length = files.read(fd, &data[0], 16384)
	files.close(fd)
	if length <= 0 then return -2 end
	local i: usize = 0
	while i < length as usize do
		local address: u64 = 0
		while i < length as usize and data[i] ~= 45 do
			local digit = hex(data[i])
			if digit == (~0 as u64) then return -3 end
			address = address * 16 + digit
			i = i + 1
		end
		while i < length as usize and data[i] ~= 32 do i = i + 1 end
		i = i + 1
		if address == code as u64 then
			local third: u8 = 45
			if mode == 45 then third = 120 end
			if data[i] ~= 114 or data[i + 1] ~= mode or data[i + 2] ~= third or data[i + 3] ~= 112 then return -4 end
			return 1
		end
		while i < length as usize and data[i] ~= 10 do i = i + 1 end
		i = i + 1
	end
	return 0
end

export function main(): i64
	local slab: vm.Slab
	local bad: vm.Slab
	local cb: vm.Callback
	local context: u64 = 9
	if vm.init(&slab) ~= 0 or vm.page_size() ~= 4096 then return 1 end
	if vm.alloc(&slab, 0, 0 as *const vm.JitProcs) ~= vm.INVALID then return 2 end
	if vm.alloc(&slab, 0x7fffffffffff0000, 0 as *const vm.JitProcs) ~= vm.NOMEM then return 3 end
	if vm.alloc(&slab, 16, 0 as *const vm.JitProcs) ~= 0 then return 4 end
	if not vm.writable(&slab) or vm.executable(&slab) or (slab.code as usize % vm.page_size()) ~= 0 then return 5 end
	if maps(slab.code, 119) ~= 1 then return 6 end
	if vm.register(&cb, ordinary, &context as *u8) ~= 0 then return 7 end
	local status, value = vm.invoke(&cb, 5)
	if status ~= 0 or value ~= 14 then return 7 end
	if vm.register_code(&cb, &slab, 0, &context as *u8) ~= vm.INVALID then return 8 end
	local code = vm.code(&slab)
	if code == 0 as *u8 then return 9 end
	emit_code(code)
	if vm.seal(&slab) ~= 0 or not vm.executable(&slab) or vm.writable(&slab) then return 10 end
	if vm.code(&slab) ~= 0 as *u8 then return 11 end
	if maps(code, 45) ~= 1 then return 12 end
	if vm.register_code(&cb, &slab, 16, &context as *u8) ~= vm.INVALID then return 13 end
	if vm.register_code(&cb, &slab, 0, &context as *u8) ~= 0 then return 14 end
	local code_status, code_value = vm.invoke(&cb, 5)
	if code_status ~= 0 or code_value ~= 14 then return 15 end
	if vm.write_begin(&slab) ~= 0 or not vm.writable(&slab) then return 16 end
	if maps(code, 119) ~= 1 then return 17 end
	if vm.seal(&slab) ~= 0 or maps(code, 45) ~= 1 then return 18 end
	bad = slab
	bad.state = 1
	bad.code = 1 as *u8
	if vm.seal(&bad) ~= -22 or bad.state ~= 1 then return 19 end
	bad.state = 2
	if vm.write_begin(&bad) ~= -22 or bad.state ~= 2 then return 20 end
	if vm.release(&slab) ~= 0 or slab.code ~= 0 as *u8 then return 21 end
	if maps(code, 45) ~= 0 then return 22 end
	if vm.release(&slab) ~= 0 then return 23 end
	if vm.alloc(&slab, 4097, 0 as *const vm.JitProcs) ~= 0 then return 24 end
	if vm.release(&slab) ~= 0 then return 25 end
	if vm.register(&cb, nil, 0 as *u8) ~= 0 then return 26 end
	local empty_status, empty_value = vm.invoke(&cb, 5)
	if empty_status ~= vm.INVALID or empty_value ~= 0 then return 26 end
	return 0
end
end
EOF

for target in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$target" "$TMP/main.hydro" -o "$TMP/$target"
	chmod +x "$TMP/$target"
	if [[ $target == sysv_x64 ]]; then run_x64 "$TMP/$target"; else
		if [[ $HOST_ARCH != aarch64 && -z $A64_QEMU ]]; then echo 'SKIP: aapcs64 runtime (no qemu-aarch64)'; continue; fi
		run_a64 "$TMP/$target"
	fi
	echo "PASS: $target Hydro W^X JIT"
done
