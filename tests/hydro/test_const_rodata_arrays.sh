#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
source tests/test_common.sh
SAP=${SAPPHIRE:-./sapphire}
HY=${HYDRO:-./hydro}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/shared.hydro" <<'EOF'
module_version 1, 0, 0
export const shared_values: [2]u16 = { 12, 65535, }
EOF
cat > "$TMP/tables.hydro" <<'EOF'
module_version 1, 0, 0
import "shared.hydro" as other
const base = 7
const octets: [4]u8 = { 255, base * 6, }
const halves: [2]u16 = { 5, 0xabcd }
const wide: [2]u64 = { 0, 0xfedcba9876543210 }
const assert(sizeof(wide) == 16)
const assert(sizeof(other.shared_values) == 4)
const negative: [2]i32 = { 0, -12345 }
const flags_table: [2]bool = { false, true }
const singles: [2]f32 = { 0.5, -later_single }
const doubles: [2]f64 = { 1.0, later }
const later: f64 = 2.5
const later_single = 1.25
region text
const full_words: [2]u32 = { 1, 0xdeadbeef }
export function verify(i: usize): u64
	local p: *const u8 = &octets[0]
	local q: *const u16 = &halves[i]
	local r: *const u16 = &other.shared_values[i]
	if p[0] ~= 255 or octets[i] ~= 42 or octets[3] ~= 0 then return 1 end
	if q[0] ~= 0xabcd or halves[0] ~= 5 then return 2 end
	if full_words[i] ~= 0xdeadbeef then return 3 end
	if wide[i] ~= 0xfedcba9876543210 then return 4 end
	if negative[i] ~= -12345 then return 5 end
	if not flags_table[i] or flags_table[0] then return 6 end
	if singles[i] ~= -1.25 or doubles[i] ~= 2.5 then return 7 end
	if r[0] ~= 65535 or other.shared_values[0] ~= 12 then return 8 end
	if ((&wide[i] as usize) & 7) ~= 0 then return 9 end
	return 0
end
end
EOF

for arch in x64 a64; do
	target=sysv_x64
	if [[ $arch == a64 ]]; then target=aapcs64; fi
	"$SAP" build -t "$target" tools/hydro/hydro.asm -o "$TMP/hydro_$arch"
	chmod +x "$TMP/hydro_$arch"
	"run_$arch" "$TMP/hydro_$arch" compile --reproducible -I "$TMP" "$TMP/tables.hydro" -o "$TMP/$arch.asm"
done
"$HY" compile --reproducible -I "$TMP" "$TMP/tables.hydro" -o "$TMP/tables.asm"
cmp "$TMP/x64.asm" "$TMP/a64.asm"
cmp "$TMP/tables.asm" "$TMP/a64.asm"
for directive in byte word dword qword; do
	grep -q "^[[:space:]]*$directive " "$TMP/tables.asm"
done
grep -q 'addr @t0, octets' "$TMP/tables.asm"

for ext in asm hydro; do
	printf 'import "tables.%s" as prog\n' "$ext" > "$TMP/import.asm"
	"$SAP" build -t aapcs64 -I "$TMP" "$TMP/import.asm" -o "$TMP/empty"
	test ! -s "$TMP/empty"
	cat > "$TMP/main.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "shared.hydro" as shared
import "tables.$ext" as prog
org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_bss + 4096)
align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		a0 = 1
		invoke prog.verify
		a0 := r0
		sys_trap sys.SYS_EXIT_GROUP
	end
emit prog.text
fill 0x140001, 0
emit prog.rodata
emit shared.rodata
_text_end:
align 4096
_bss:
EOF
	for arch in x64 a64; do
		target=sysv_x64
		if [[ $arch == a64 ]]; then target=aapcs64; fi
		"$SAP" build --no-legacy-hydro-text -t "$target" -I "$TMP" "$TMP/main.asm" -o "$TMP/run"
		chmod +x "$TMP/run"
		"run_$arch" "$TMP/run" || { echo "FAIL: $ext $target exited $?" >&2; exit 1; }
	done
done

reject() {
	if "$HY" check -I "$TMP" - > "$TMP/log" 2>&1; then
		echo "FAIL: expected $1" >&2; exit 1
	fi
	grep -Eq "$1" "$TMP/log" || { cat "$TMP/log" >&2; exit 1; }
}
reject 'read-only|cannot write' <<'EOF'
const tbl: [2]u8 = { 0 }
function bad(i: usize)
	tbl[i] = 1
end
EOF
reject 'type mismatch' <<'EOF'
import "shared.hydro" as other
function bad(): *u16
	return &other.shared_values[0]
end
EOF
reject 'invalid type cast' <<'EOF'
const tbl: [2]u8 = { 0 }
function bad(): *u8
	return (&tbl[1]) as *u8
end
EOF
reject 'cannot write' <<'EOF'
import "shared.hydro" as other
function bad()
	other.shared_values[1] += 1
end
EOF
reject 'cyclic constant declaration' <<'EOF'
const tbl: [1]f64 = { first }
const first: f64 = second
const second: f64 = first
EOF
reject 'too many' <<< 'const tbl: [1]u8 = { 1, 2 }'
reject 'type mismatch' <<< 'const tbl: [1]bool = { 123 }'
reject 'compile-time constant' <<'EOF'
function runtime(): u64
	return 1
end
const tbl: [1]u64 = { runtime() }
EOF
echo 'PASS: constant arrays (text/direct, x64/a64, deterministic output, read-only storage)'
