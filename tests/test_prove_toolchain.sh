#!/usr/bin/env bash
# tests/test_prove_toolchain.sh — Fast CI formal verification gate (FV-2B)
# Part 1: std/math/{math,ops,f64_bits}.asm — formal requires/ensures, --check-arith,
#         cross-ABI --equiv, and --opt-equiv safe.
# Part 2: src/sys_common.asm — formal ensures/writes + --check-mem, --equiv, --opt-equiv safe.
# Part 3: tools/hydro/hydro.asm — formal ensures, --equiv, and --opt-equiv safe for the
#         canonical pin0/identity/hex helpers.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE_BIN:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_prove_toolchain.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

declare -a PIDS=() NAMES=()
start() {
	local name="$1"
	shift
	"$@" > "$TMP/$name.log" 2>&1 &
	PIDS+=("$!")
	NAMES+=("$name")
}

# ---- Part 1: std/math ----
MATH_OPS_OPS="shl_mask64,shr_mask64,sar_mask64,shl_mask32,shr_mask32,sar_mask32,rotl64,rotr64,rotl32,rotr32,bswap32,bswap64"
MATH_OPS_DIV="divrem_u64,div_u64_checked,mod_u64_checked,div_s64_checked,mod_s64_checked,floor_div_s64,floor_mod_s64"
MATH_OPS_ALL="$MATH_OPS_DIV,$MATH_OPS_OPS"

start math_prove "$KY" prove --check-unemitted --target sysv_x64,aapcs64 "$ROOT/std/math/math.hydro"
start math_equiv "$KY" prove --check-unemitted --equiv --target sysv_x64,aapcs64 "$ROOT/std/math/math.hydro"
start math_opt "$KY" prove --check-unemitted --opt-equiv safe --target sysv_x64,aapcs64 "$ROOT/std/math/math.hydro"

start ops_prove "$KY" prove --check-unemitted --target sysv_x64,aapcs64 --only "$MATH_OPS_OPS" "$ROOT/std/math/ops.hydro"
start ops_arith "$KY" prove --check-unemitted --check-arith --target sysv_x64,aapcs64 --only "$MATH_OPS_DIV" "$ROOT/std/math/ops.hydro"
start ops_equiv "$KY" prove --check-unemitted --equiv --target sysv_x64,aapcs64 --only "$MATH_OPS_OPS" "$ROOT/std/math/ops.hydro"
start ops_opt "$KY" prove --check-unemitted --opt-equiv safe --target sysv_x64,aapcs64 --only "$MATH_OPS_ALL" "$ROOT/std/math/ops.hydro"

start f64_prove "$KY" prove --check-unemitted --target sysv_x64,aapcs64 --only neg,abs,is_nan,is_finite "$ROOT/std/math/f64_bits.hydro"
start f64_equiv "$KY" prove --check-unemitted --equiv --target sysv_x64,aapcs64 --only neg,abs,is_nan,is_finite "$ROOT/std/math/f64_bits.hydro"
start f64_opt "$KY" prove --check-unemitted --opt-equiv safe --target sysv_x64,aapcs64 --only neg,abs,is_nan,is_finite "$ROOT/std/math/f64_bits.hydro"

# ---- Part 2: src/scan_common.hydro ----
SYS_COMMON_FNS="tolower_char,is_ident_start,is_ident_char,i128_fits_signed,i128_fits_unsigned,i128_fits_data_width,i128_cmp,semver_caret_matches,solver_proc_init"

start sys_prove "$KY" prove --check-unemitted --check-mem --target sysv_x64,aapcs64 --only "$SYS_COMMON_FNS" "$ROOT/src/scan_common.hydro"
start sys_equiv "$KY" prove --check-unemitted --equiv --target sysv_x64,aapcs64 --only "$SYS_COMMON_FNS" "$ROOT/src/scan_common.hydro"
start sys_opt "$KY" prove --check-unemitted --opt-equiv safe --target sysv_x64,aapcs64 --only "$SYS_COMMON_FNS" "$ROOT/src/scan_common.hydro"

# ---- Part 2b: Sapphire encoder & optimizer predicates (src/sapphire.asm) ----
SAPPHIRE_FNS="is_r64,is_zr_gp,is_sp_gp,mod_to_shift,mod_to_ext,check_imm_width,reg_size,is_gp_sz,is_gp,imm_fits_s8_for_sz,imm_fits_store_sz"

start sap_prove "$KY" prove --target sysv_x64,aapcs64 --only "$SAPPHIRE_FNS" "$ROOT/src/sapphire.asm"
start sap_equiv "$KY" prove --equiv --target sysv_x64,aapcs64 --only "$SAPPHIRE_FNS" "$ROOT/src/sapphire.asm"
start sap_opt "$KY" prove --opt-equiv safe --target sysv_x64,aapcs64 --only "$SAPPHIRE_FNS" "$ROOT/src/sapphire.asm"

# ---- Part 3: tools/hydro/hydro.asm ----
# Plain names cover both interop.is_ident_start and fmt.is_ident_start (and is_ident_cont);
# pin0 state is declared canonically in tools/hydro/spine.asm.
HYDRO_FNS="is_ident_start,is_ident_cont,hex_val,slot_is_addr_taken,_di_word_start,_di_word_cont,is_vec_type,vec_type_for,is_int_type,is_float_type,is_ptr_type,is_scalar_type,sym_ht_mask,is_direct_rs_op,disp_ok,semver_caret_matches"

start hydro_prove "$KY" prove --target sysv_x64,aapcs64 --only "$HYDRO_FNS" "$ROOT/tools/hydro/hydro.asm"
start hydro_equiv "$KY" prove --equiv --target sysv_x64,aapcs64 --only "$HYDRO_FNS" "$ROOT/tools/hydro/hydro.asm"
start hydro_opt "$KY" prove --opt-equiv safe --target sysv_x64,aapcs64 --only "$HYDRO_FNS" "$ROOT/tools/hydro/hydro.asm"

failed=0
for i in "${!PIDS[@]}"; do
	if ! wait "${PIDS[$i]}"; then
		echo "FAIL: ${NAMES[$i]} command failed"
		cat "$TMP/${NAMES[$i]}.log"
		failed=1
	fi
done
[ "$failed" -eq 0 ] || exit 1

expect_summary() {
	local log="$1" needle="$2" want="${3:-1}"
	local got
	got=$(grep -Fxc -- "$needle" "$TMP/$log.log" || true)
	if [ "$got" -ne "$want" ]; then
		echo "FAIL: $log expected $want x '$needle' (got $got)"
		cat "$TMP/$log.log"
		exit 1
	fi
}

expect_summary math_prove '# prove summary: 9 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary math_equiv '# equiv summary: 9 proven, 0 violated, 0 unproven, 0 trusted'
expect_summary math_opt   '# opt-equiv summary: 18 proven, 0 violated, 0 unproven, 0 trusted'
echo "PASS: std/math/math.hydro — 9/9 requires/ensures proven, 9 equiv, 18 opt-equiv safe"

expect_summary ops_prove '# prove summary: 12 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary ops_arith '# prove summary: 7 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary ops_equiv '# equiv summary: 12 proven, 0 violated, 0 unproven, 0 trusted'
expect_summary ops_opt   '# opt-equiv summary: 38 proven, 0 violated, 0 unproven, 0 trusted'
echo "PASS: std/math/ops.hydro — 12/12 op ensures proven, 7/7 div/mod --check-arith zero #DE traps, 12 equiv, 38 opt-equiv safe"

expect_summary f64_prove '# prove summary: 4 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary f64_equiv '# equiv summary: 4 proven, 0 violated, 0 unproven, 0 trusted'
expect_summary f64_opt   '# opt-equiv summary: 8 proven, 0 violated, 0 unproven, 0 trusted'
echo "PASS: std/math/f64_bits.hydro — 4/4 bit routines proven, 4 equiv, 8 opt-equiv safe"

expect_summary sys_prove '# prove summary: 9 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary sys_equiv '# equiv summary: 9 proven, 0 violated, 0 unproven, 0 trusted'
expect_summary sys_opt   '# opt-equiv summary: 18 proven, 0 violated, 0 unproven, 0 trusted'
echo "PASS: src/sys_common.asm — 9/9 ensures/writes + --check-mem proven, 9 equiv, 18 opt-equiv safe"

expect_summary sap_prove '# prove summary: 11 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary sap_equiv '# equiv summary: 11 proven, 0 violated, 0 unproven, 0 trusted'
expect_summary sap_opt   '# opt-equiv summary: 22 proven, 0 violated, 0 unproven, 0 trusted'
echo "PASS: src/sapphire.asm (a64_enc/x86_enc/core_opt) — 11/11 ensures proven, 11 equiv, 22 opt-equiv safe"

expect_summary hydro_prove '# prove summary: 18 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary hydro_equiv '# equiv summary: 18 proven, 0 violated, 0 unproven, 0 trusted'
expect_summary hydro_opt   '# opt-equiv summary: 36 proven, 0 violated, 0 unproven, 0 trusted'
echo "PASS: tools/hydro/hydro.asm — 18/18 ensures proven, 18 equiv, 36 opt-equiv safe"

echo "ALL PROVE TOOLCHAIN TESTS PASSED"
