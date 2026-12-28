#!/usr/bin/env bash
# tests/test_prove_crypto.sh — Milestone FV-S2: Cryptographic Formal Verification Gate
# Mathematically proves core std/crypto/ primitives directly over emitted x86-64 AND
# AArch64 machine code:
#   - Constant-time non-interference (--check-ct): zero secret-dependent branches,
#     table lookups, or variable-time divides across ct, fe25519, chacha20_poly1305,
#     aes, aes_gcm, p256, p384, sha256, sha512.
#   - Memory safety (--check-mem) & functional contracts (requires/ensures/reads/writes
#     + inductive loop invariants & termination) on ct & fe25519.
#   - Cross-ABI semantic equivalence (--equiv --target sysv_x64,aapcs64) and
#     optimizer translation validation (--opt-equiv safe).
#   - Zero regressions across existing dual-arch crypto runtime test suites.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE_BIN:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_prove_crypto.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

declare -a PIDS=() NAMES=()
start() {
	local name="$1"
	shift
	"$@" > "$TMP/$name.log" 2>&1 &
	PIDS+=("$!")
	NAMES+=("$name")
}

# ---- Part 1: std/crypto/ct.hydro (ALL 7 routines: CT + mem + functional + equiv + opt-equiv) ----
CT_PURE="eq_u64,lt_u64,mask_nonzero,select_u64"
start ct_prove "$KY" prove --check-unemitted --check-ct --check-mem --target sysv_x64,aapcs64 "$ROOT/std/crypto/ct.hydro"
start ct_equiv "$KY" prove --check-unemitted --equiv --target sysv_x64,aapcs64 --only "$CT_PURE" "$ROOT/std/crypto/ct.hydro"
start ct_opt   "$KY" prove --check-unemitted --opt-equiv safe --target sysv_x64,aapcs64 --only "$CT_PURE" "$ROOT/std/crypto/ct.hydro"

# ---- Part 2: std/crypto/fe25519.hydro (13 CT + 10 mem + 3 equiv + 6 opt-equiv) ----
FE_CT="zero,one,copy,from_bytes,to_bytes,add,sub,neg,mul,square,mul_a24,cswap,cmov"
FE_MEM="zero,one,copy,from_bytes,to_bytes,add,sub,neg,cswap,cmov"
FE_PURE="zero,one,copy"
start fe_ct    "$KY" prove --check-unemitted --check-ct --target sysv_x64,aapcs64 --only "$FE_CT" "$ROOT/std/crypto/fe25519.hydro"
start fe_mem   "$KY" prove --check-unemitted --check-ct --check-mem --target sysv_x64,aapcs64 --only "$FE_MEM" "$ROOT/std/crypto/fe25519.hydro"
start fe_equiv "$KY" prove --check-unemitted --equiv --target sysv_x64,aapcs64 --only "$FE_PURE" "$ROOT/std/crypto/fe25519.hydro"
start fe_opt   "$KY" prove --check-unemitted --opt-equiv safe --target sysv_x64,aapcs64 --only "$FE_PURE" "$ROOT/std/crypto/fe25519.hydro"

# ---- Part 3: std/crypto/chacha20_poly1305.hydro (4 CT leaf primitives) ----
CHACHA_CT="chacha20_qround,poly1305_init,poly1305_block,poly1305_finish"
start chacha_ct "$KY" prove --check-unemitted --check-ct --target sysv_x64,aapcs64 --only "$CHACHA_CT" "$ROOT/std/crypto/chacha20_poly1305.hydro"

# ---- Part 4: std/crypto/aes.hydro & std/crypto/aes_gcm.hydro (bitsliced S-box + GHASH + MixCol) ----
AES_CT="_bp_gf256_inv,_aes_inv_mix_col,_aes_xor16,_aes_copy,_aes_dbl_be128,_aes_xts_mul_alpha,_aes_polyval_mul"
start aes_ct    "$KY" prove --check-unemitted --check-ct --target sysv_x64,aapcs64 --only "$AES_CT" "$ROOT/std/crypto/aes.hydro"
start aes_equiv "$KY" prove --check-unemitted --equiv --target sysv_x64,aapcs64 --only _aes_inv_mix_col "$ROOT/std/crypto/aes.hydro"
start aes_opt   "$KY" prove --check-unemitted --opt-equiv safe --target sysv_x64 --only _aes_inv_mix_col "$ROOT/std/crypto/aes.hydro"
start gcm_ct    "$KY" prove --check-unemitted --check-ct --target sysv_x64,aapcs64 --only _aes_sub_bytes,ghash_mul "$ROOT/std/crypto/aes_gcm.hydro"

# ---- Part 5: std/crypto/p256.hydro & std/crypto/p384.hydro (field arithmetic & point_cswap) ----
P256_CT="u256_zero,u256_copy,u256_from_be,u256_to_be,u256_is_zero,u256_cmp_lt,u256_eq,u256_reduce_once,u256_mod_add,u256_mod_sub,fp_add,fp_sub,point_cswap"
P256_PURE="u256_zero,u256_copy,u256_is_zero,u256_eq"
start p256_ct    "$KY" prove --check-unemitted --check-ct --target sysv_x64,aapcs64 --only "$P256_CT" "$ROOT/std/crypto/p256.hydro"
start p256_equiv "$KY" prove --check-unemitted --equiv --target sysv_x64,aapcs64 --only "$P256_PURE" "$ROOT/std/crypto/p256.hydro"
start p256_opt   "$KY" prove --check-unemitted --opt-equiv safe --target sysv_x64,aapcs64 --only "$P256_PURE" "$ROOT/std/crypto/p256.hydro"

P384_CT="u384_zero,u384_copy,u384_from_be,u384_to_be,u384_is_zero,u384_cmp_lt,u384_eq,u384_reduce_once,u384_mod_add,u384_mod_sub,fp_add,fp_sub,point_cswap"
P384_PURE="u384_zero,u384_copy,u384_is_zero,u384_eq"
start p384_ct    "$KY" prove --check-unemitted --check-ct --target sysv_x64,aapcs64 --only "$P384_CT" "$ROOT/std/crypto/p384.hydro"
start p384_equiv "$KY" prove --check-unemitted --equiv --target sysv_x64,aapcs64 --only "$P384_PURE" "$ROOT/std/crypto/p384.hydro"
start p384_opt   "$KY" prove --check-unemitted --opt-equiv safe --target sysv_x64,aapcs64 --only "$P384_PURE" "$ROOT/std/crypto/p384.hydro"

# ---- Part 6: std/crypto/sha256.hydro & std/crypto/sha512.hydro (CT compression) ----
start sha256_ct "$KY" prove --check-unemitted --check-ct --target sysv_x64,aapcs64 --only init,compress "$ROOT/std/crypto/sha256.hydro"
start sha512_ct "$KY" prove --check-unemitted --check-ct --target sysv_x64,aapcs64 --only init,init_384,compress "$ROOT/std/crypto/sha512.hydro"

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

expect_summary ct_prove '# prove summary: 7 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary ct_equiv '# equiv summary: 4 proven, 0 violated, 0 unproven, 0 trusted'
expect_summary ct_opt   '# opt-equiv summary: 8 proven, 0 violated, 0 unproven, 0 trusted'
echo "PASS: std/crypto/ct.hydro — 7/7 CT + mem + functional proven (x2 ISAs), 4 equiv, 8 opt-equiv safe"

expect_summary fe_ct    '# prove summary: 13 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary fe_mem   '# prove summary: 10 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary fe_equiv '# equiv summary: 3 proven, 0 violated, 0 unproven, 0 trusted'
expect_summary fe_opt   '# opt-equiv summary: 6 proven, 0 violated, 0 unproven, 0 trusted'
echo "PASS: std/crypto/fe25519.hydro — 13/13 CT + 10/10 mem proven (x2 ISAs), 3 equiv, 6 opt-equiv safe"

expect_summary chacha_ct '# prove summary: 4 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
echo "PASS: std/crypto/chacha20_poly1305.hydro — 4/4 CT primitives proven (x2 ISAs)"

expect_summary aes_ct    '# prove summary: 7 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary aes_equiv '# equiv summary: 1 proven, 0 violated, 0 unproven, 0 trusted'
expect_summary aes_opt   '# opt-equiv summary: 1 proven, 0 violated, 0 unproven, 0 trusted'
expect_summary gcm_ct    '# prove summary: 2 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
echo "PASS: std/crypto/{aes,aes_gcm}.asm — 9/9 CT (bitsliced S-box + GHASH + MixCol) proven (x2 ISAs), 1 equiv, 1 opt-equiv safe"

expect_summary p256_ct    '# prove summary: 13 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary p256_equiv '# equiv summary: 4 proven, 0 violated, 0 unproven, 0 trusted'
expect_summary p256_opt   '# opt-equiv summary: 8 proven, 0 violated, 0 unproven, 0 trusted'
echo "PASS: std/crypto/p256.hydro — 13/13 CT field/cswap proven (x2 ISAs), 4 equiv, 8 opt-equiv safe"

expect_summary p384_ct    '# prove summary: 13 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary p384_equiv '# equiv summary: 4 proven, 0 violated, 0 unproven, 0 trusted'
expect_summary p384_opt   '# opt-equiv summary: 8 proven, 0 violated, 0 unproven, 0 trusted'
echo "PASS: std/crypto/p384.hydro — 13/13 CT field/cswap proven (x2 ISAs), 4 equiv, 8 opt-equiv safe"

expect_summary sha256_ct '# prove summary: 2 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
expect_summary sha512_ct '# prove summary: 3 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' 2
echo "PASS: std/crypto/{sha256,sha512}.asm — 5/5 CT init+compress proven (x2 ISAs)"

# ---- Part 7: Existing dual-arch crypto regression suites (parallel) ----
PIDS=()
NAMES=()
for suite in \
	test_std_crypto_aes \
	test_std_aes_gcm \
	test_std_chacha20 \
	test_std_x25519 \
	test_std_ed25519 \
	test_std_p256 \
	test_std_p384 \
	test_std_sha512
do
	start "$suite" bash "$ROOT/tests/$suite.sh"
done

failed=0
for i in "${!PIDS[@]}"; do
	if ! wait "${PIDS[$i]}"; then
		echo "FAIL: regression suite ${NAMES[$i]} failed"
		cat "$TMP/${NAMES[$i]}.log"
		failed=1
	fi
done
[ "$failed" -eq 0 ] || exit 1
echo "PASS: all 8 dual-arch crypto runtime test suites passed (0 regressions)"

echo "ALL PROVE CRYPTO TESTS PASSED"
