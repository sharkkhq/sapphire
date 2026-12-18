#!/usr/bin/env bash
# tests/hydro/test_far_rodata_a64.sh — Regression suite for GitHub Issue #235:
#   Hydro must emit portable `addr @t0, sym` (adrp+add on AArch64, +-4 GiB) instead of
#   `addr.near` (+-1 MiB `adr`) for string literals and function-pointer symbols, so
#   binaries with >1 MiB between .text and .rodata/other text regions assemble and run.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
source tests/test_common.sh

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_far_rodata.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

if [ "$HOST_ARCH" != "x86_64" ] && [ -z "${X64_QEMU:-}" ]; then
	echo "FAIL: need an x86_64 runner (host=$HOST_ARCH, qemu=${X64_QEMU:-none})" >&2
	exit 1
fi
if [ "$HOST_ARCH" != "aarch64" ] && [ -z "${A64_QEMU:-}" ]; then
	echo "FAIL: need an aarch64 runner (host=$HOST_ARCH, qemu=${A64_QEMU:-none})" >&2
	exit 1
fi

# Far-away target function emitted in its own region so the harness can place it >1.2 MiB away.
cat > "$TMP/far_lib.asm" <<'EOF'
// hydro: function far_target(x: u64): u64
region libtext, align=16
contract far_target
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
end
far_target:
	do
		let a @ abi.arg0, r @ abi.ret0
		r := a
		r += 7
		ret
	end
end
EOF

cat > "$TMP/far.hydro" <<'EOF'
module_version 1, 0, 0
import "far_lib.asm" as lib

region text
export function fp_far(x: u64): u64
	local f: function(u64): u64 = lib.far_target
	return f(x)
end

export function get_str(): *const u8
	return "far-rodata-ok-235"
end

export function hydro_main(): u64
	local r: u64 = fp_far(35)
	if r ~= 42 then
		return 1
	end
	if fp_far(100) ~= 107 then
		return 6
	end
	local s: *const u8 = get_str()
	local n: u64 = 0
	local sum: u64 = 0
	while s[n] ~= 0 do
		sum += s[n] as u64
		n += 1
	end
	if n ~= 17 then
		return 2
	end
	if sum ~= 1455 then
		return 3
	end
	if s[0] ~= 102 then
		return 4
	end
	if s[16] ~= 53 then
		return 5
	end
	return 42
end
end
EOF

"$HYDRO" compile -I "$TMP" "$TMP/far.hydro" -o "$TMP/far.asm"

if grep -q "addr\.near @t0," "$TMP/far.asm"; then
	echo "FAIL: Hydro still emitted addr.near @t0 in far.asm:" >&2
	grep -n "addr\.near @t0," "$TMP/far.asm" >&2
	exit 1
fi
grep -q "addr @t0, lib\.far_target" "$TMP/far.asm" \
	|| { echo "FAIL: expected 'addr @t0, lib.far_target' in far.asm" >&2; exit 1; }
grep -q "addr @t0, _hstr_" "$TMP/far.asm" \
	|| { echo "FAIL: expected 'addr @t0, _hstr_' in far.asm" >&2; exit 1; }
echo "  PASS: emitted portable addr @t0 for function pointer and string constant"

# Harness emits prog.text, then 1.25 MiB of padding, then libtext and rodata.
# Both the function-pointer symbol and the string literal are >1 MiB from their references.
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "far_lib.asm" as fl
import "far.asm" as prog

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_bss + 4096)

align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke prog.hydro_main
		a0 := r0
		sys_trap sys.SYS_EXIT_GROUP
	end

emit prog.text
fill 0x140000, 0
emit fl.libtext
emit prog.rodata
_text_end:
align 0x1000
_bss:
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/harness.asm" >/dev/null
echo "  PASS: far harness strict contracts proven on sysv_x64 and aapcs64"

"$SAPPHIRE" build --target sysv_x64 -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_x64"
"$SAPPHIRE" build --target aapcs64  -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_a64"
chmod +x "$TMP/run_x64" "$TMP/run_a64"

for bin in "$TMP/run_x64" "$TMP/run_a64"; do
	sz="$(wc -c < "$bin")"
	if [ "$sz" -le $((0x140000)) ]; then
		echo "FAIL: $bin size $sz did not include >1.2 MiB padding" >&2
		exit 1
	fi
done

set +e
run_x64 "$TMP/run_x64"
rc_x64=$?
run_a64 "$TMP/run_a64"
rc_a64=$?
set -e

[ "$rc_x64" -eq 42 ] || { echo "FAIL: far-rodata sysv_x64 exited $rc_x64 (expected 42)" >&2; exit 1; }
[ "$rc_a64" -eq 42 ] || { echo "FAIL: far-rodata aapcs64 exited $rc_a64 (expected 42)" >&2; exit 1; }
echo "PASS: test_far_rodata_a64 (sysv_x64=$rc_x64, aapcs64=$rc_a64, string/function-pointer verified)"
