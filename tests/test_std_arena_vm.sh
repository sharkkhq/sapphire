#!/usr/bin/env bash
# tests/test_std_arena_vm.sh — Dual-Arch (sysv_x64 + aapcs64) verification of std/alloc/arena_vm
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_std_arena_vm.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import Guarantee (sysv_x64 & aapcs64) ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/alloc/arena_vm.hydro" as avm
EOF
for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import verified."

echo "=== 2. Standalone Pin-Safe Contract & Lint/Fmt Proof ==="
"$KY" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt std/alloc/arena_vm.hydro

echo "=== 3. Dual-Arch Runtime Verification (alloc, align64, high_water alloc_zero, overflow, save/restore, double-free) ==="
cat > "$TMP/test_avm.hydro" <<'EOF'
import "std/alloc/arena_vm.hydro" as avm

region text

export function run_tests(): i64
	local a: avm.ArenaVm
	if avm.init(&a, 4096) ~= avm.OK then return 1 end
	if avm.capacity(&a) ~= 4096 then return 2 end
	if avm.used(&a) ~= 0 then return 3 end

	// 1. Basic alloc + dirtying + reset + high_water selective alloc_zero
	local p1: *u8 = avm.alloc(&a, 128)
	if (p1 as usize) == 0 then return 4 end
	for i in 0 ..< 128 do p1[i] = 0xAA end

	// 2. 64-byte cache-line alignment
	local p64: *u8 = avm.alloc_aligned(&a, 64, 64)
	if (p64 as usize) == 0 then return 5 end
	if ((p64 as usize) & 63) ~= 0 then return 6 end

	// 3. Invalid alignment / huge size rejection
	if (avm.alloc_aligned(&a, 16, 24) as usize) ~= 0 then return 7 end
	if (avm.alloc_aligned(&a, 16, 8192) as usize) ~= 0 then return 8 end
	if (avm.alloc(&a, 0x4000000000000000 as usize) as usize) ~= 0 then return 9 end

	// 4. Nested save / restore across overflow blocks
	local mk: avm.ArenaMark
	avm.save(&a, &mk)
	local big1: *u8 = avm.alloc(&a, 16384)
	if (big1 as usize) == 0 then return 10 end
	big1[0] = 0x55; big1[16383] = 0x77
	local big2: *u8 = avm.alloc_aligned(&a, 8192, 64)
	if (big2 as usize) == 0 or ((big2 as usize) & 63) ~= 0 then return 11 end
	avm.restore(&a, &mk)
	if (a.overflow_head as usize) ~= 0 then return 12 end
	if avm.used(&a) ~= mk.pos then return 13 end

	// 5. reset + alloc_zero must zero recycled bytes (< high_water) AND fresh bytes (>= high_water)
	avm.reset(&a)
	if avm.used(&a) ~= 0 then return 14 end
	local z: *u8 = avm.alloc_zero(&a, 512)
	if (z as usize) == 0 then return 15 end
	for j in 0 ..< 512 do
		if z[j] ~= 0 then return 16 end
	end

	// 6. Zero-size alloc returns valid 8-byte aligned pointer
	local z0: *u8 = avm.alloc(&a, 0)
	if (z0 as usize) == 0 or ((z0 as usize) & 7) ~= 0 then return 17 end

	// 7. Idempotent free
	avm.free(&a)
	avm.free(&a)
	if avm.capacity(&a) ~= 0 then return 18 end
	return 0
end

end
EOF

"$HYDRO" compile -t portable "$TMP/test_avm.hydro" -o "$TMP/test_avm.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as mem
import "std/os/vm.asm" as vm
import "std/alloc/arena_vm.hydro" as avm
import "$TMP/test_avm.asm" as tv

pin rt @ sysv_x64:r15, aapcs64:x28

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

align 4
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke tv.run_tests
		a0 := r0
		if_arch x86
			mov eax, 60
			syscall
		elseif_arch aarch64
			mov x8, #93
			svc #0
		end
	end

emit mem.text
emit vm.text
emit avm.text
emit tv.text

align 4096
text_end:
mem_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts --failures-only "$TMP/harness.asm"
"$KY" build --target sysv_x64 --prune --opt max "$TMP/harness.asm" -o "$TMP/t_x64"
chmod +x "$TMP/t_x64"
run_x64 "$TMP/t_x64"
"$KY" build --target aapcs64 --prune --opt max "$TMP/harness.asm" -o "$TMP/t_a64"
chmod +x "$TMP/t_a64"
run_a64 "$TMP/t_a64"
echo "PASS: test_std_arena_vm (sysv_x64 & aapcs64)"
