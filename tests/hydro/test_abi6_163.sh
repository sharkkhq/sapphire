#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

KY="$ROOT/sapphire"
HYDRO="$ROOT/hydro"
TMP="$(mktemp -d /tmp/opencode/hydro_abi6_163.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. hydro version & target profile provenance ==="
"$HYDRO" version | grep -q 'win64_x64, win64_a64'
"$HYDRO" version --toml | grep -q '"darwin_x64", "win64_x64", "win64_a64"'

cat > "$TMP/abi6.hydro" << 'EOF'
export struct Acc
	base: u64
end

region text
	export function sum5(a: u64, b: u64, c: u64, d: u64, e: u64): u64
		return a + b * 2 + c * 3 + d * 4 + e * 5
	end

	export function sum6(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64): u64
		return a + b * 10 + c * 100 + d * 1000 + e * 10000 + f * 100000
	end

	// Sub-64-bit signed & unsigned normalization on 5th & 6th params
	export function norm6(a: u8, b: u16, c: u32, d: i8, e: i16, f: u8): i64
		local s: i64 = (a as i64) + (b as i64) + (c as i64) + (d as i64) + (e as i64) + (f as i64)
		return s
	end

	// 6-arg method call (self + 5 explicit args)
	export function Acc.mix6(self: *Acc, a: u64, b: u64, c: u64, d: u64, e: u64): u64
		self.base = self.base + a + b + c + d + e
		return self.base
	end

	// Float + GP mix (verifies XMM6-15 preservation on win64_x64)
	export function fp_mix(a: f64, b: f64, c: f64, d: f64): f64
		local x: f64 = a * b + c
		local y: f64 = x - d
		return y * 2.0
	end

	export "c" function c_entry(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64): u64
		return sum6(a, b, c, d, e, f)
	end

	export function test_all(): u64
		// Direct 5-arg and 6-arg calls
		local r5: u64 = sum5(1, 2, 3, 4, 5)
		if r5 ~= 55 then return 1 end

		local r6: u64 = sum6(1, 2, 3, 4, 5, 6)
		if r6 ~= 654321 then return 2 end

		// Spill-path nested 6-arg calls + div/mod/shift args
		local sh: u64 = 2
		local rn: u64 = sum6(
			sum5(1, 0, 0, 0, 1),
			(20 / 10),
			(33 % 30),
			(1 << sh),
			sum5(0, 0, 0, 0, 1),
			sum6(6, 0, 0, 0, 0, 0)
		)
		if rn ~= 654326 then return 3 end

		// Sub-64-bit signed/unsigned normalization on args 5..6
		local n6: i64 = norm6(10, 20, 30, -5, -15, 2)
		if n6 ~= 42 then return 4 end

		// 6-arg method call
		local acc: Acc = { base = 100 }
		local rm: u64 = acc:mix6(1, 2, 3, 4, 5)
		if rm ~= 115 then return 5 end

		// Export "c" 6-arg wrapper
		if c_entry(2, 3, 4, 5, 6, 7) ~= 765432 then return 6 end

		// Float callee-save sanity
		local fv: f64 = fp_mix(3.0, 4.0, 5.0, 2.0)
		if fv ~= 30.0 then return 7 end

		return 42
	end
end
EOF

for tgt in portable sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$HYDRO" check -t "$tgt" "$TMP/abi6.hydro" >/dev/null
	"$HYDRO" compile --reproducible -t "$tgt" "$TMP/abi6.hydro" -o "$TMP/abi6_${tgt}.asm"
	grep -q "target=${tgt}$" "$TMP/abi6_${tgt}.asm" \
		|| { echo "FAIL: missing target=${tgt} in provenance"; exit 1; }
done
echo "  PASS: hydro check & compile succeed with exact target= provenance for all 7 profiles"

echo "=== 2. 6-ABI Contract Proofs (portable + concrete targets + --emit exe) ==="
cat > "$TMP/chk_wrap.asm" << 'EOF'
import "abi6_portable.asm" as m
emit m.text
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$KY" check --target "$abi" --contracts -I "$TMP" "$TMP/chk_wrap.asm" >/dev/null \
		|| { echo "FAIL: portable output failed --contracts on $abi"; exit 1; }
done

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	cat > "$TMP/chk_${abi}.asm" << EOF
import "abi6_${abi}.asm" as m
emit m.text
EOF
	"$KY" check --target "$abi" --contracts -I "$TMP" "$TMP/chk_${abi}.asm" >/dev/null \
		|| { echo "FAIL: concrete -t $abi output failed --contracts on $abi"; exit 1; }
done

# Cross-target EXE1 build
cat > "$TMP/exe_wrap.asm" << 'EOF'
import "abi6_portable.asm" as m
export _start
region text, exec, align=16
_start:
	do
		tail_invoke m.test_all
	end
emit m.text
end
EOF
"$KY" build --emit exe --target sysv_x64 -I "$TMP" "$TMP/exe_wrap.asm" -o "$TMP/abi6_x64.exe1"
"$KY" build --emit exe --target aapcs64 -I "$TMP" "$TMP/exe_wrap.asm" -o "$TMP/abi6_a64.exe1"
echo "  PASS: 100% contracts PROVEN on all 6 ABIs (portable & concrete) + --emit exe builds cleanly"

echo "=== 3. All 6 Host OS Native Executables (ELF64 / Mach-O 64 / PE32+) via std/host_exe.asm ==="
cat > "$TMP/host_wrap.asm" << 'EOF'
import "std/host_exe.asm" as host
import "abi6_portable.asm" as m

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		tail_invoke m.test_all
	end

emit m.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
for abi in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"$KY" build --target "$abi" -I "$TMP" "$TMP/host_wrap.asm" -o "$TMP/abi6_${abi}.bin"
done
head -c 2 "$TMP/abi6_win64_x64.bin" | grep -q 'MZ' || { echo "FAIL: invalid win64_x64 PE header"; exit 1; }
head -c 2 "$TMP/abi6_win64_a64.bin" | grep -q 'MZ' || { echo "FAIL: invalid win64_a64 PE header"; exit 1; }
grep -q 'outargs 48' "$TMP/abi6_win64_x64.asm" || { echo "FAIL: missing outargs 48 for win64_x64 6-arg caller"; exit 1; }
grep -q 'mov \[rsp + 32\], @t0' "$TMP/abi6_win64_x64.asm" || { echo "FAIL: missing [rsp + 32] arg5 store"; exit 1; }
grep -q 'mov \[rsp + 40\], @t0' "$TMP/abi6_win64_x64.asm" || { echo "FAIL: missing [rsp + 40] arg6 store"; exit 1; }
grep -q 'mov @t0, \[rsp + 40\]' "$TMP/abi6_win64_x64.asm" || { echo "FAIL: missing [rsp + 40] arg5 load"; exit 1; }
grep -q 'mov @t1, \[rsp + 48\]' "$TMP/abi6_win64_x64.asm" || { echo "FAIL: missing [rsp + 48] arg6 load"; exit 1; }
echo "  PASS: All 6 host executables (ELF64 x64/a64, Mach-O x64/a64, PE32+ x64/a64) built cleanly"

echo "=== 4. Interop if_abi / if_arch Predicate Evaluation (win64_x64, win64_a64, darwin_x64) ==="
cat > "$TMP/plat_mod.asm" << 'EOF'
if_abi win64_x64
	PLAT_ID = 101
elseif_abi win64_a64
	PLAT_ID = 102
elseif_abi darwin_x64
	PLAT_ID = 103
elseif_abi darwin_a64
	PLAT_ID = 104
else
	PLAT_ID = 100
end

if_arch aarch64
	IS_A64 = 1
else
	IS_A64 = 0
end
EOF

cat > "$TMP/use_plat.hydro" << 'EOF'
import "plat_mod.asm" as pm

region text
	export function get_plat(): u64
		return pm.PLAT_ID + pm.IS_A64 * 1000
	end
end
EOF

"$HYDRO" compile -t win64_x64 -I "$TMP" "$TMP/use_plat.hydro" -o "$TMP/p_wx64.asm"
"$HYDRO" compile -t win64_a64 -I "$TMP" "$TMP/use_plat.hydro" -o "$TMP/p_wa64.asm"
"$HYDRO" compile -t darwin_x64 -I "$TMP" "$TMP/use_plat.hydro" -o "$TMP/p_dx64.asm"
grep -q '101' "$TMP/p_wx64.asm" || { echo "FAIL: win64_x64 PLAT_ID != 101"; exit 1; }
grep -q '102' "$TMP/p_wa64.asm" || { echo "FAIL: win64_a64 PLAT_ID != 102"; exit 1; }
grep -q '103' "$TMP/p_dx64.asm" || { echo "FAIL: darwin_x64 PLAT_ID != 103"; exit 1; }
echo "  PASS: if_abi / if_arch interop predicates match for win64_x64, win64_a64, darwin_x64"

echo "=== 5. Dual-Arch Runtime Execution (sysv_x64 native + aapcs64 QEMU) ==="
cat > "$TMP/run_wrap.asm" << 'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "abi6_portable.asm" as m

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke m.test_all
		a0 := r0
		invoke osproc.exit
	end

emit m.text
emit osproc.text
text_end:
align 4096
mem_end:
EOF

"$KY" build --target sysv_x64 -I "$TMP" "$TMP/run_wrap.asm" -o "$TMP/run_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/run_wrap.asm" -o "$TMP/run_a64"
chmod +x "$TMP/run_x64" "$TMP/run_a64"

set +e
run_x64 "$TMP/run_x64"
rc_x64=$?
run_a64 "$TMP/run_a64"
rc_a64=$?
set -e
if [ "$rc_x64" -ne 42 ] || [ "$rc_a64" -ne 42 ]; then
	echo "FAIL: runtime check failed (x64=$rc_x64, a64=$rc_a64, expected 42)"
	exit 1
fi
echo "  PASS: dual-arch runtime checks (5/6-arg, nested spill, sub-64b norm, methods, FP) PASS (rc=42)"

echo "=== 6. Soundness Regression Checks (Carbon Audit #163) ==="
# (a) asm portable @ abi.arg4 rejected on win64_x64 & portable, allowed on concrete sysv_x64
cat > "$TMP/asm_a4.hydro" << 'EOF'
region text
	export function f(x: u64): u64
		local y: u64 = 0
		asm portable (in(a = x @ abi.arg4), out(b = y @ abi.ret0), clobber(flags)) [=[
			b := a
		]=]
		return y
	end
end
EOF
! "$HYDRO" check -t win64_x64 "$TMP/asm_a4.hydro" >/dev/null 2>&1 || { echo "FAIL: accepted abi.arg4 on win64_x64"; exit 1; }
! "$HYDRO" check -t portable "$TMP/asm_a4.hydro" >/dev/null 2>&1 || { echo "FAIL: accepted abi.arg4 on portable"; exit 1; }
"$HYDRO" compile -t sysv_x64 "$TMP/asm_a4.hydro" -o "$TMP/asm_a4_x64.asm"
"$KY" check --target sysv_x64 --check-unemitted --contracts "$TMP/asm_a4_x64.asm" >/dev/null

# (b) export "c" / extern "c" rejects f32/f64 params & returns (no silent GP bitcast at C ABI)
cat > "$TMP/bad_cfp.hydro" << 'EOF'
region text
	export "c" function bad_f(x: f64): u64
		return 0
	end
end
EOF
! "$HYDRO" check -t win64_x64 "$TMP/bad_cfp.hydro" >/dev/null 2>&1 || { echo "FAIL: accepted export \"c\" f64 param"; exit 1; }

# (c) Direct .hydro import propagates NFLG_USES_FP / SFLG_FP_CLOBBERS across all 6 ABIs
cat > "$TMP/fp_lib.hydro" << 'EOF'
region text
	export function pure_int(x: u64): u64
		return x + 1
	end
	export function helper_fp(v: f64): f64
		return v * 2.0
	end
end
EOF
cat > "$TMP/fp_user.hydro" << 'EOF'
import "fp_lib.hydro" as fl
region text
	export function call_int(x: u64): u64
		return fl.pure_int(x)
	end
end
EOF
"$HYDRO" compile -t portable -I "$TMP" "$TMP/fp_lib.hydro" -o "$TMP/fp_lib.asm"
"$HYDRO" compile -t portable -I "$TMP" "$TMP/fp_user.hydro" -o "$TMP/fp_user.asm"
cat > "$TMP/fp_imp_wrap.asm" << 'EOF'
import "fp_lib.asm" as fl
import "fp_user.asm" as fu
emit fl.text
emit fu.text
EOF
for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$KY" check --target "$abi" --contracts -I "$TMP" "$TMP/fp_imp_wrap.asm" >/dev/null \
		|| { echo "FAIL: direct .hydro FP clobber propagation failed on $abi"; exit 1; }
done
echo "  PASS: Carbon audit checks (asm arg4/5, C-ABI float reject, .hydro FP clobber propagation) PASS"
echo "=== ALL ISSUE #163 HYDRO 6-ABI TESTS PASSED ==="
