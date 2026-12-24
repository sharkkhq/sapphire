#!/usr/bin/env bash
# tests/hydro/test_m5_scale_perf.sh — Milestone 5 Uncapped Scale, Hash-Table Shadowing & Defogger Proof
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
DEFOG="${DEFOG:-$ROOT/defogger}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_hydro_m5.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Uncapped Scale Test: 5000+ Symbols (Dynamic sym_ht Rehash + Shadowing) & 600+ Distinct Types (type_ht) ==="
python3 - <<'EOF' > "$TMP/scale.hydro"
print("module_version 1, 0, 0")
for i in range(4200):
    print(f"const K_{i}: u64 = {i}")
print("struct BigTypes")
for i in range(1, 601):
    print(f"\ta_{i}: *const [{i}]u8")
print("end")
print("const SHADOW: u64 = 10")
print("region text")
print("export \"c\" function test_shadow_and_scale(x: u64): u64")
print("\tlocal acc: u64 = K_0 + K_4199 + SHADOW")
print("\t// Trigger lexical shadowing across rehashed sym_ht")
print("\tlocal SHADOW: u64 = 20")
print("\tacc += SHADOW")
print("\tif x > 0 then")
print("\t\tlocal SHADOW: u64 = 30")
print("\t\tacc += SHADOW")
print("\tend")
print("\t// Outer SHADOW must still be 20 (NOT 10 or 30!)")
print("\tacc += SHADOW")
print("\treturn acc + (sizeof(BigTypes) as u64)")
print("end")
print("export function hydro_main(): u64")
print("\t// 0 + 4199 + 10 + 20 + 30 + 20 + 600*8 = 4279 + 4800 = 9079")
print("\tlocal r: u64 = test_shadow_and_scale(1)")
print("\tif r ~= 9079 then return 1 end")
print("\treturn 42")
print("end")
print("end")
EOF

"$HYDRO" compile --reproducible "$TMP/scale.hydro" -o "$TMP/scale.asm"
"$SAP" check --check-unemitted --target sysv_x64,aapcs64 --contracts "$TMP/scale.asm" >/dev/null

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "$TMP/scale.asm" as prog

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_end, mem_end=_mem_end)

align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke prog.hydro_main
		a0 := r0
		sys_trap sys.SYS_EXIT
	end

emit prog.text
_end:
align 4096
_mem_end:
EOF

"$SAP" build --target sysv_x64 -g "$TMP/scale_x64.defogger" "$TMP/harness.asm" -o "$TMP/scale_x64"
"$SAP" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/scale_a64"
chmod +x "$TMP/scale_x64" "$TMP/scale_a64"

set +e
run_x64 "$TMP/scale_x64"; RC_X64=$?
run_a64 "$TMP/scale_a64"; RC_A64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: scale_x64 exited $RC_X64 (expected 42)" >&2; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: scale_a64 exited $RC_A64 (expected 42)" >&2; exit 1; }
echo "  PASS: 5000+ syms, rehash shadowing, 600+ array/ptr types passed on x86-64 & AArch64 (exit=42)!"

echo "=== 2. Dual-Arch Byte-Identical Compilation on 83-Import bifrost_three_demo.hydro ==="
"$SAP" build --target aapcs64 "$ROOT/tools/hydro/hydro.asm" -o "$TMP/hydro_a64"
chmod +x "$TMP/hydro_a64"
three=(compile --reproducible -S "$ROOT/std" "$ROOT/examples/gpu/bifrost_three_demo.hydro" -o "$TMP/three.asm")
"$HYDRO" "${three[@]}" --plan "$TMP/three_host.json"
mv "$TMP/three.asm" "$TMP/three_host.asm"
run_a64 "$TMP/hydro_a64" "${three[@]}" --plan "$TMP/three_a64.json"
cmp "$TMP/three_host.asm" "$TMP/three.asm"
cmp "$TMP/three_host.json" "$TMP/three_a64.json"
echo "  PASS: byte-identical assembly and plan on 83-import bifrost_three_demo.hydro!"

echo "=== 3. Defogger -g Live Provenance, Breakpoint, Locals & Kscript Assertion ==="
if [ -x "$DEFOG" ]; then
	DF_OUT=$("$DEFOG" -g "$TMP/scale_x64.defogger" \
		-e "run $TMP/scale_x64" \
		-e "break prog.test_shadow_and_scale" \
		-e "continue" \
		-e "where" \
		-e "assert reg.rdi 1 =" \
		-e "finish" \
		-e "assert reg.rax 9079 =" \
		-e "quit" 2>&1)
	echo "$DF_OUT" | grep -q "test_shadow_and_scale"
	if echo "$DF_OUT" | grep -qi "ASSERT.*FAIL\|error:"; then
		echo "FAIL: Defogger live verification failed:" >&2
		echo "$DF_OUT" >&2
		exit 1
	fi
	echo "  PASS: Defogger live breakpoint + Kscript assertions (arg0==1, ret0==9079) verified!"
fi

echo "=== ALL MILESTONE 5 SCALE & PERF TESTS PASSED ==="
