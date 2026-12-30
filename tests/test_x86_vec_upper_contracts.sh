#!/usr/bin/env bash
set -euo pipefail

KY="${KY:-./sapphire}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

check_contains() {
	local desc="$1" needle="$2" hay="$3"
	if printf '%s\n' "$hay" | grep -Fq "$needle"; then
		echo "[PASS] $desc"
		PASS=$((PASS + 1))
	else
		echo "[FAIL] $desc"
		echo "  expected to find: $needle"
		echo "  actual output:"
		printf '%s\n' "$hay" | sed 's/^/    /'
		FAIL=$((FAIL + 1))
	fi
}

check_not_contains() {
	local desc="$1" needle="$2" hay="$3"
	if ! printf '%s\n' "$hay" | grep -Fq "$needle"; then
		echo "[PASS] $desc"
		PASS=$((PASS + 1))
	else
		echo "[FAIL] $desc"
		echo "  did NOT expect to find: $needle"
		echo "  actual output:"
		printf '%s\n' "$hay" | sed 's/^/    /'
		FAIL=$((FAIL + 1))
	fi
}

cat > "$TMP/upper_x64.asm" <<'EOF'
bits 64

// 1. vzeroupper with narrow ymm0 clobber MUST fail (ymm1.hi..ymm15.hi)
contract vzu_narrow_bad
	inputs none
	outputs none
	clobbers ymm0
	stack_net 0
end
vzu_narrow_bad:
	vpxor ymm0, ymm0, ymm0
	vzeroupper
	ret

// 2. vzeroupper with ymm0 + abi.upper_vec MUST pass on sysv_x64 and win64_x64
contract vzu_upper_ok
	inputs none
	outputs none
	clobbers ymm0, abi.upper_vec
	stack_net 0
end
vzu_upper_ok:
	vpxor ymm0, ymm0, ymm0
	vzeroupper
	ret

// 3. Win64 abi.volatile permits ymm0..ymm5 + vzeroupper while preserving xmm6..xmm15
contract vzu_volatile_ok
	inputs none
	outputs none
	clobbers abi.volatile, flags
	stack_net 0
end
vzu_volatile_ok:
	vpxor ymm0, ymm0, ymm0
	vpxor ymm5, ymm5, ymm5
	vzeroupper
	ret

// 4. abi.upper_vec MUST NOT mask lower-128 clobber of xmm6
contract vzu_clobber_xmm6_bad
	inputs none
	outputs none
	clobbers ymm0..ymm5, abi.upper_vec
	stack_net 0
end
vzu_clobber_xmm6_bad:
	vpxor ymm6, ymm6, ymm6
	vzeroupper
	ret

// 5. vzeroall clobbers both low and high lanes (ymm0..ymm15)
contract vza_only_upper_bad
	inputs none
	outputs none
	clobbers abi.upper_vec
	stack_net 0
end
vza_only_upper_bad:
	vzeroall
	ret

contract vza_only_xmm_bad
	inputs none
	outputs none
	clobbers xmm0..xmm15
	stack_net 0
end
vza_only_xmm_bad:
	vzeroall
	ret

contract vza_ymm_ok
	inputs none
	outputs none
	clobbers ymm0..ymm15
	stack_net 0
end
vza_ymm_ok:
	vzeroall
	ret

// 6. Call-clobber -> vzeroall -> defined output ymm0 MUST pass; vzeroupper alone MUST fail
contract clobber_all_vecs
	inputs none
	outputs none
	clobbers ymm0..ymm15
	stack_net 0
end
clobber_all_vecs:
	vzeroall
	ret

contract vza_redefines_output_ok
	inputs none
	outputs ymm0
	clobbers ymm0..ymm15
	stack_net 0
end
vza_redefines_output_ok:
	call clobber_all_vecs
	vzeroall
	ret

contract vzu_missing_xmm_output_bad
	inputs none
	outputs ymm0
	clobbers ymm0..ymm15
	stack_net 0
end
vzu_missing_xmm_output_bad:
	call clobber_all_vecs
	vzeroupper
	ret

// 7. Legacy SSE vs VEX-128 writes
contract sse_xmm0_ok
	inputs none
	outputs none
	clobbers xmm0
	stack_net 0
end
sse_xmm0_ok:
	xorps xmm0, xmm0
	ret

contract vex128_xmm0_bad
	inputs none
	outputs none
	clobbers xmm0
	stack_net 0
end
vex128_xmm0_bad:
	vxorps xmm0, xmm0, xmm0
	ret

contract vex128_ymm0_ok
	inputs none
	outputs none
	clobbers ymm0
	stack_net 0
end
vex128_ymm0_ok:
	vxorps xmm0, xmm0, xmm0
	ret

// 8. Save/restore: legacy SSE preserves ymm6.hi; VEX-128 zeroes ymm6.hi; YMM restores both
contract sse_save_restore_ok
	inputs none
	outputs none
	clobbers flags
	stack_net 0
end
sse_save_restore_ok:
	sub rsp, 32
	movdqu oword [rsp], xmm6
	xorps xmm6, xmm6
	movdqu xmm6, oword [rsp]
	add rsp, 32
	ret

contract vex128_restore_clobbers_hi_bad
	inputs none
	outputs none
	clobbers flags
	stack_net 0
end
vex128_restore_clobbers_hi_bad:
	sub rsp, 32
	movdqu oword [rsp], xmm6
	xorps xmm6, xmm6
	vmovdqu xmm6, oword [rsp]
	add rsp, 32
	ret

contract vex128_restore_upper_ok
	inputs none
	outputs none
	clobbers abi.upper_vec, flags
	stack_net 0
end
vex128_restore_upper_ok:
	sub rsp, 32
	movdqu oword [rsp], xmm6
	xorps xmm6, xmm6
	vmovdqu xmm6, oword [rsp]
	add rsp, 32
	ret

contract ymm_save_before_vzu_ok
	inputs none
	outputs none
	clobbers ymm0..ymm5, ymm7..ymm15, flags
	stack_net 0
end
ymm_save_before_vzu_ok:
	sub rsp, 32
	vmovdqu yword [rsp], ymm6
	vzeroupper
	vmovdqu ymm6, yword [rsp]
	add rsp, 32
	ret

contract ymm_save_after_vzu_bad
	inputs none
	outputs none
	clobbers ymm0..ymm5, ymm7..ymm15, flags
	stack_net 0
end
ymm_save_after_vzu_bad:
	sub rsp, 32
	vzeroupper
	vmovdqu yword [rsp], ymm6
	vmovdqu ymm6, yword [rsp]
	add rsp, 32
	ret

// 9. Callee upper-lane clobber propagation
contract callee_vzu
	inputs none
	outputs none
	clobbers abi.upper_vec
	stack_net 0
end
callee_vzu:
	vzeroupper
	ret

contract caller_missing_upper_bad
	inputs none
	outputs none
	clobbers none
	stack_net 0
end
caller_missing_upper_bad:
	call callee_vzu
	ret
EOF

OUT_SYSV="$("$KY" check -t sysv_x64 --contracts "$TMP/upper_x64.asm" 2>&1 || true)"
OUT_WIN64="$("$KY" check -t win64_x64 --contracts "$TMP/upper_x64.asm" 2>&1 || true)"

for pair in \
	"sysv_x64:$OUT_SYSV" \
	"win64_x64:$OUT_WIN64"; do
	abi="${pair%%:*}"
	out="${pair#*:}"
	check_contains "$abi: vzu_narrow_bad violated with ymm1.hi" "[VIOLATED] upper_x64.vzu_narrow_bad" "$out"
	vzu_narrow_line="$(printf '%s\n' "$out" | grep -F '[VIOLATED] upper_x64.vzu_narrow_bad' || true)"
	check_contains "$abi: vzu_narrow_bad reports ymm1.hi" "ymm1.hi" "$vzu_narrow_line"
	check_not_contains "$abi: vzu_narrow_bad does not report ymm0.hi" "ymm0.hi" "$vzu_narrow_line"
	check_contains "$abi: vzu_upper_ok proven" "[PROVEN  ] upper_x64.vzu_upper_ok" "$out"
	check_contains "$abi: vzu_volatile_ok proven" "[PROVEN  ] upper_x64.vzu_volatile_ok" "$out"
	check_contains "$abi: vzu_clobber_xmm6_bad violated (xmm6)" "[VIOLATED] upper_x64.vzu_clobber_xmm6_bad" "$out"
	check_contains "$abi: vza_only_upper_bad violated" "[VIOLATED] upper_x64.vza_only_upper_bad" "$out"
	check_contains "$abi: vza_only_xmm_bad violated" "[VIOLATED] upper_x64.vza_only_xmm_bad" "$out"
	check_contains "$abi: vza_ymm_ok proven" "[PROVEN  ] upper_x64.vza_ymm_ok" "$out"
	check_contains "$abi: vza_redefines_output_ok proven" "[PROVEN  ] upper_x64.vza_redefines_output_ok" "$out"
	check_contains "$abi: vzu_missing_xmm_output_bad violated" "[VIOLATED] upper_x64.vzu_missing_xmm_output_bad" "$out"
	check_contains "$abi: sse_xmm0_ok proven" "[PROVEN  ] upper_x64.sse_xmm0_ok" "$out"
	check_contains "$abi: vex128_xmm0_bad violated" "[VIOLATED] upper_x64.vex128_xmm0_bad" "$out"
	check_contains "$abi: vex128_ymm0_ok proven" "[PROVEN  ] upper_x64.vex128_ymm0_ok" "$out"
	check_contains "$abi: sse_save_restore_ok proven" "[PROVEN  ] upper_x64.sse_save_restore_ok" "$out"
	check_contains "$abi: vex128_restore_clobbers_hi_bad violated" "[VIOLATED] upper_x64.vex128_restore_clobbers_hi_bad" "$out"
	check_contains "$abi: vex128_restore_upper_ok proven" "[PROVEN  ] upper_x64.vex128_restore_upper_ok" "$out"
	check_contains "$abi: ymm_save_before_vzu_ok proven" "[PROVEN  ] upper_x64.ymm_save_before_vzu_ok" "$out"
	check_contains "$abi: ymm_save_after_vzu_bad violated" "[VIOLATED] upper_x64.ymm_save_after_vzu_bad" "$out"
	check_contains "$abi: caller_missing_upper_bad violated" "[VIOLATED] upper_x64.caller_missing_upper_bad" "$out"
done

# 10. 32-bit x86 (sysv_x86): ymm0.hi..ymm7.hi only
cat > "$TMP/upper_x86.asm" <<'EOF'
bits 32
contract vzu32_ok
	inputs none
	outputs none
	clobbers abi.upper_vec
	stack_net 0
end
vzu32_ok:
	vzeroupper
	ret

contract vzu32_bad
	inputs none
	outputs none
	clobbers none
	stack_net 0
end
vzu32_bad:
	vzeroupper
	ret
EOF
OUT_X86="$("$KY" check -t sysv_x86 --contracts "$TMP/upper_x86.asm" 2>&1 || true)"
check_contains "sysv_x86: vzu32_ok proven" "[PROVEN  ] upper_x86.vzu32_ok" "$OUT_X86"
vzu32_bad_line="$(printf '%s\n' "$OUT_X86" | grep -F '[VIOLATED] upper_x86.vzu32_bad' || true)"
check_contains "sysv_x86: vzu32_bad violated" "[VIOLATED] upper_x86.vzu32_bad" "$vzu32_bad_line"
check_contains "sysv_x86: vzu32_bad reports ymm7.hi" "ymm7.hi" "$vzu32_bad_line"
check_not_contains "sysv_x86: vzu32_bad does not report ymm8.hi" "ymm8.hi" "$vzu32_bad_line"

# 11. AArch64 portability: abi.upper_vec is a clean 0 mask
cat > "$TMP/upper_a64.asm" <<'EOF'
contract a64_upper_noop
	inputs none
	outputs none
	clobbers abi.upper_vec
	stack_net 0
end
a64_upper_noop:
	ret
EOF
OUT_A64="$("$KY" check -t aapcs64 --contracts "$TMP/upper_a64.asm" 2>&1 || true)"
check_contains "aapcs64: abi.upper_vec accepted and proven" "[PROVEN  ] upper_a64.a64_upper_noop" "$OUT_A64"

echo ""
echo "Summary: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
