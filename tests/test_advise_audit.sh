#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_advise_audit.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

expect_contains() {
	local label="$1"
	local needle="$2"
	local hay="$3"
	if printf '%s\n' "$hay" | grep -qF "$needle"; then
		PASS=$((PASS + 1))
	else
		echo "FAIL: $label (expected '$needle')"
		echo "  output:"
		printf '%s\n' "$hay" | head -n 40
		FAIL=$((FAIL + 1))
	fi
}

expect_not_contains() {
	local label="$1"
	local needle="$2"
	local hay="$3"
	if printf '%s\n' "$hay" | grep -qF "$needle"; then
		echo "FAIL: $label (did NOT expect '$needle')"
		echo "  output:"
		printf '%s\n' "$hay" | head -n 40
		FAIL=$((FAIL + 1))
	else
		PASS=$((PASS + 1))
	fi
}

# ============================================================================
# 1. M0: Uncapped formatter (>70 nested blocks, huge expansion), lint elseif_abi
#    state machine, --check-unemitted with nobits, NEON vectorization FP fix,
#    accumulator-chain if/else FP fix, AVX vucomisd NaN guard
# ============================================================================
{
	echo "region text"
	echo "deep:"
	echo "do"
	echo "let a0 @ abi.arg0"
	for _ in $(seq 1 72); do echo "if a0 == 0 then"; done
	echo "a0 = 1"
	for _ in $(seq 1 72); do echo "end"; done
	echo "ret"
	echo "end"
	echo "end"
} > "$TMP/deep_fmt.asm"
OUT="$("$SAPPHIRE" advise --fmt --target sysv_x64 "$TMP/deep_fmt.asm" 2>&1 || true)"
expect_contains "M0 deep fmt (>64 nested blocks) completes without crash" "[indent-style]" "$OUT"
"$SAPPHIRE" advise --fmt --fix --target sysv_x64 "$TMP/deep_fmt.asm" >/dev/null
OUT="$("$SAPPHIRE" check --fmt --target sysv_x64 "$TMP/deep_fmt.asm" 2>&1)"
expect_contains "M0 deep fmt idempotent check passes (0 findings)" "0 findings" "$OUT"

cat > "$TMP/lint_else_abi.asm" << 'EOF'
region text
f:
	frame save rbx, locals(x: u64), align 16
		if_abi win64_x64
			mov rax, [rsp + frame.x]
			mov rcx, [rsp + 16 * 2]
		elseif_abi sysv_x64
			mov rax, [rsp + 8]
		else
			mov rax, [rsp + 8]
		end
		if_arch aarch64
			ldr x0, [sp, #8]
		end
	end
	ret
end
emit text
EOF
OUT="$("$SAPPHIRE" check --lint --target win64_x64 "$TMP/lint_else_abi.asm" 2>&1)"
expect_not_contains "M0 elseif_abi->else & if_arch aarch64 & 16*2 produce 0 win64-shadow-space-raw-rsp FPs" "[win64-shadow-space-raw-rsp]" "$OUT"

cat > "$TMP/nobits_cu.asm" << 'EOF'
region bss, nobits
	reserve 64
end
region unused_lib
helper:
	ret
end
emit bss
EOF
OUT="$("$SAPPHIRE" check --target sysv_x64 --check-unemitted "$TMP/nobits_cu.asm" 2>&1)"
expect_contains "M0 --check-unemitted handles already-emitted nobits region cleanly" "0 findings" "$OUT"

cat > "$TMP/m0_intent_fp.asm" << 'EOF'
region text
neon_copy:
.lp:
	ldr q0, [x0], #16
	str q0, [x1], #16
	subs x2, x2, #1
	b.ne .lp
	ret

if_else_acc:
.lp2:
	cbz x1, .else_arm
	add x0, x0, x2
	b .join
.else_arm:
	add x0, x0, x3
.join:
	subs x4, x4, #1
	b.ne .lp2
	ret
end
emit text
EOF
OUT="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target aapcs64 "$TMP/m0_intent_fp.asm" 2>&1 || true)"
expect_not_contains "M0 already-vectorized NEON q0 loop does NOT false-fire vectorization" "[vectorization]" "$OUT"
expect_not_contains "M0 mutually exclusive if/else adds do NOT false-fire accumulator-chain" "[accumulator-chain]" "$OUT"

cat > "$TMP/m0_vucomi.asm" << 'EOF'
region text
fn_eq:
	vucomisd xmm0, xmm1
	align 4, 0x90
	sete al
	test al, al
	jne .hit
	ret
.hit:
	ret
end
emit text
EOF
OUT="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target sysv_x64 "$TMP/m0_vucomi.asm" 2>&1 || true)"
expect_not_contains "M0 AVX vucomisd + align 0x90 + sete preserves NaN guard" "[unfused-setcc-branch]" "$OUT"

# ============================================================================
# 2. M1: CFG un-escaping (shifts/imul/SSE/FP, cl-shift flag preservation,
#    STMT_ALIGN safe 0x90 vs unsafe 0xCC, self-xor CF_WREGS)
# ============================================================================
cat > "$TMP/m1_cfg_x64.asm" << 'EOF'
region text
cl_shift_preserves_flags:
	cmp rax, 0
	shl rdx, cl
	je .done
	ret
.done:
	ret

imul_kills_flags:
	cmp edx, 0
	jl .skip
	imul edx, edx, 48
.skip:
	add eax, 1
	ret

align_cc_escapes:
	mov rax, 0
	align 16, 0xCC
	ret
end
emit text
EOF
OUT="$("$SAPPHIRE" advise --no-lint --no-fmt --target sysv_x64 "$TMP/m1_cfg_x64.asm" 2>&1 || true)"
expect_contains "M1 imul un-escaped unlocks test-immediate-zero on cmp edx, 0" ":11:1 [test-immediate-zero]" "$OUT"
expect_not_contains "M1 align 16, 0xCC stays CFM_ESCAPES (does NOT unsoundly kill flags before trap)" ":19:1 [zero-idiom]" "$OUT"

# ============================================================================
# 3. M3: Sound Proven Rules (x86-64 & AArch64, positives & soundness traps)
# ============================================================================
cat > "$TMP/m3_x64.asm" << 'EOF'
region text
pos:
	xor rax, rax
	sub rbx, rbx
	lea rcx, [rcx]
	shl rdx, 0
	add rsi, 0
	and rdi, -1
	imul r8, r8, 1
	and r9, r9
	add eax, 1
	mov eax, eax
	ret

neg:
	add eax, 0
	and ebx, -1
	lea ecx, [rcx]
	shl edx, 0
	or rsi, 0
	je .L1
	bsf edi, r8d
	mov edi, edi
	mov al, 1
	mov eax, eax
	add r9d, 1
.L1:
	mov r9d, r9d
	xor r8, r8
	ret
end
emit text
EOF
OUT="$("$SAPPHIRE" advise --no-lint --no-fmt --target sysv_x64 "$TMP/m3_x64.asm" 2>&1 || true)"
expect_contains "M3 x64 xor rax, rax -> zero-idiom" ":3:1 [zero-idiom]" "$OUT"
expect_contains "M3 x64 sub rbx, rbx -> zero-idiom" ":4:1 [zero-idiom]" "$OUT"
expect_contains "M3 x64 lea rcx, [rcx] -> identity-op" ":5:1 [identity-op]" "$OUT"
expect_contains "M3 x64 shl rdx, 0 -> identity-op" ":6:1 [identity-op]" "$OUT"
expect_contains "M3 x64 add rsi, 0 -> identity-op" ":7:1 [identity-op]" "$OUT"
expect_contains "M3 x64 and rdi, -1 -> identity-op" ":8:1 [identity-op]" "$OUT"
expect_contains "M3 x64 imul r8, r8, 1 -> identity-op" ":9:1 [identity-op]" "$OUT"
expect_contains "M3 x64 and r9, r9 -> identity-op" ":10:1 [identity-op]" "$OUT"
expect_contains "M3 x64 add eax, 1; mov eax, eax -> redundant-zext32" ":12:1 [redundant-zext32]" "$OUT"
expect_not_contains "M3 x64 32-bit add eax, 0 is NOT identity-op" ":16:1 [identity-op]" "$OUT"
expect_not_contains "M3 x64 live flags or rsi, 0 is NOT identity-op" ":20:1 [identity-op]" "$OUT"
expect_not_contains "M3 x64 bsf + mov edi, edi is NOT redundant-zext32" ":23:1 [redundant-zext32]" "$OUT"
expect_not_contains "M3 x64 8-bit mov al, 1 + mov eax, eax is NOT redundant-zext32" ":25:1 [redundant-zext32]" "$OUT"
expect_not_contains "M3 x64 label before mov r9d, r9d blocks redundant-zext32" ":28:1 [redundant-zext32]" "$OUT"
expect_not_contains "M3 x64 xor r8, r8 (same 3B size) is NOT zero-idiom" ":29:1 [zero-idiom]" "$OUT"

cat > "$TMP/m3_a64.asm" << 'EOF'
region text
pos:
	mul x0, x1, x2
	sub x0, x4, x0
	cmp x5, xzr
	b.eq .Ldone
	tst x6, #8
	b.ne .Ldone
	add x7, x7, #0
	sub x8, x8, xzr
	and x9, x9, x9
	lsl x10, x10, #0
	add w11, w11, #1
	mov w11, w11
	ldrb w12, [x0]
	uxtb w12, w12
	mov x13, x14
	add x13, x13, #5
.Ldone:
	cmp x0, #0
	ret

neg:
	add w0, w0, #0
	orr w1, w1, w1
	str w2, [x0], #4
	mov w2, w2
	mul x4, x5, x6
	sub x7, x4, x8
	tst x9, #3
	b.eq .Lend
.Lend:
	cmp x0, #0
	ret
end
emit text
EOF
OUT="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target aapcs64 "$TMP/m3_a64.asm" 2>&1 || true)"
expect_contains "M3 a64 mul+sub -> msub" ":3:1 [multiply-add]" "$OUT"
expect_contains "M3 a64 cmp x5, xzr -> cbz" ":5:1 [zero-branch]" "$OUT"
expect_contains "M3 a64 tst x6, #8 -> tbnz" ":7:1 [zero-branch]" "$OUT"
expect_contains "M3 a64 add x7, x7, #0 -> identity-op" ":9:1 [identity-op]" "$OUT"
expect_contains "M3 a64 sub x8, x8, xzr -> identity-op" ":10:1 [identity-op]" "$OUT"
expect_contains "M3 a64 and x9, x9, x9 -> identity-op" ":11:1 [identity-op]" "$OUT"
expect_contains "M3 a64 lsl x10, x10, #0 -> identity-op" ":12:1 [identity-op]" "$OUT"
expect_contains "M3 a64 add w11; mov w11, w11 -> redundant-zext32" ":14:1 [redundant-zext32]" "$OUT"
expect_contains "M3 a64 ldrb w12; uxtb w12, w12 -> redundant-zext32" ":16:1 [redundant-zext32]" "$OUT"
expect_contains "M3 a64 mov x13, x14; add x13, x13, #5 -> redundant-mov-alu" ":17:1 [redundant-mov-alu]" "$OUT"
expect_not_contains "M3 a64 32-bit add w0, w0, #0 is NOT identity-op" ":24:1 [identity-op]" "$OUT"
expect_not_contains "M3 a64 str w2, [x0], #4 + mov w2, w2 is NOT redundant-zext32" ":27:1 [redundant-zext32]" "$OUT"
expect_not_contains "M3 a64 non-commutative mul+sub is NOT msub" ":28:1 [multiply-add]" "$OUT"
expect_not_contains "M3 a64 non-pow2 tst #3 is NOT tbz" ":30:1 [zero-branch]" "$OUT"

# ============================================================================
# 4. M2: 6-ABI Intelligence (x18, red-zone, Win64 shadow-space + invalidation,
#    AVX vmovdqu XMM6 save/restore, call-stack-unaligned under --intent)
# ============================================================================
cat > "$TMP/m2_a64.asm" << 'EOF'
region text
contract bad_x18_write
	inputs    none
	outputs   none
	clobbers  x18
	stack_net 0
end
bad_x18_write:
	mov x18, #1
	ret

contract bad_x18_saverestore
	inputs    none
	outputs   none
	clobbers  none
	stack_net 0
end
bad_x18_saverestore:
	stp x18, x29, [sp, #-16]!
	mov x18, #1
	ldp x18, x29, [sp], #16
	ret

contract ok_teb_read
	inputs    none
	outputs   x0
	clobbers  x0
	stack_net 0
end
ok_teb_read:
	mov x0, x18
	ldr x0, [x18, #48]
	ret

contract rz_16
	inputs    none
	outputs   x0
	clobbers  x0
	stack_net 0
end
rz_16:
	ldr x0, [sp, #-16]
	ret

contract rz_136
	inputs    none
	outputs   x0
	clobbers  x0
	stack_net 0
end
rz_136:
	ldr x0, [sp, #-136]
	ret
end
emit text
EOF
OUT_WA="$("$SAPPHIRE" check --target win64_a64 --contracts "$TMP/m2_a64.asm" 2>&1 || true)"
expect_contains "M2 win64_a64 flags direct x18 write" ":9:1 [platform-reg-x18]" "$OUT_WA"
expect_contains "M2 win64_a64 flags save/restore x18 write" ":20:1 [platform-reg-x18]" "$OUT_WA"
expect_not_contains "M2 win64_a64 allows TEB read from x18" ":31:1 [platform-reg-x18]" "$OUT_WA"
expect_contains "M2 win64_a64 flags -16 red-zone access (0B red zone)" ":42:1 [red-zone-violation]" "$OUT_WA"
expect_contains "M2 win64_a64 flags -136 red-zone access" ":52:1 [red-zone-violation]" "$OUT_WA"

OUT_DA="$("$SAPPHIRE" check --target darwin_a64 --contracts "$TMP/m2_a64.asm" 2>&1 || true)"
expect_contains "M2 darwin_a64 flags x18 write" ":9:1 [platform-reg-x18]" "$OUT_DA"
expect_not_contains "M2 darwin_a64 allows -16 (128B red zone)" ":42:1 [red-zone-violation]" "$OUT_DA"
expect_contains "M2 darwin_a64 flags -136 (>128B red zone)" ":52:1 [red-zone-violation]" "$OUT_DA"

OUT_LA="$("$SAPPHIRE" check --target aapcs64 --contracts "$TMP/m2_a64.asm" 2>&1 || true)"
expect_not_contains "M2 Linux aapcs64 allows x18" "[platform-reg-x18]" "$OUT_LA"
expect_contains "M2 Linux aapcs64 flags -16 (0B red zone)" ":42:1 [red-zone-violation]" "$OUT_LA"

cat > "$TMP/m2_x64.asm" << 'EOF'
contract win_cb
	callback
	inputs    rcx
	outputs   rax
	clobbers  abi.volatile, flags
	stack_net 0
end
region text
contract avx_xmm6_ok
	inputs    none
	outputs   none
	clobbers  flags
	stack_net 0
end
avx_xmm6_ok:
	sub rsp, 40
	vmovdqu oword [rsp], xmm6
	vpxor xmm6, xmm6, xmm6
	vmovdqu xmm6, oword [rsp]
	add rsp, 40
	ret

contract bad_noshadow
	inputs    rcx, rdx
	outputs   rax
	clobbers  abi.volatile, flags
	stack_net 0
end
bad_noshadow:
	sub rsp, 8
	call rdx // advise:contract win_cb
	add rsp, 8
	ret

contract bad_shadow_spill
	inputs    rcx, rdx
	outputs   rax
	clobbers  abi.volatile, flags
	stack_net 0
end
bad_shadow_spill:
	sub rsp, 40
	mov [rsp + 8], rbx
	mov rbx, 1
	call rdx // advise:contract win_cb
	mov rbx, [rsp + 8]
	add rsp, 40
	ret

contract bad_unaligned
	inputs    rcx, rdx
	outputs   rax
	clobbers  abi.volatile, flags
	stack_net 0
end
bad_unaligned:
	sub rsp, 32
	call rdx // advise:contract win_cb
	add rsp, 32
	ret

contract lea_ok_rz_bad
	inputs    none
	outputs   rax
	clobbers  rax
	stack_net 0
end
lea_ok_rz_bad:
	lea rax, [rsp - 16]
	mov rax, [rsp - 16]
	ret
end
emit text
EOF
OUT_WX="$("$SAPPHIRE" check --target win64_x64 --contracts "$TMP/m2_x64.asm" 2>&1 || true)"
expect_contains "M2 win64_x64 AVX vmovdqu xmm6 save/restore PROVEN" "[PROVEN  ] m2_x64.avx_xmm6_ok" "$OUT_WX"
expect_contains "M2 win64_x64 flags missing 32B shadow space on callback" ":31:1 [win64-missing-shadow-space]" "$OUT_WX"
expect_contains "M2 win64_x64 invalidates caller spill inside 32B shadow space" "[VIOLATED] m2_x64.bad_shadow_spill" "$OUT_WX"
expect_not_contains "M2 win64_x64 lea [rsp-16] is NOT red-zone violation" ":69:1 [red-zone-violation]" "$OUT_WX"
expect_contains "M2 win64_x64 mov [rsp-16] IS red-zone violation" ":70:1 [red-zone-violation]" "$OUT_WX"

OUT_SX="$("$SAPPHIRE" check --target sysv_x64 --contracts "$TMP/m2_x64.asm" 2>&1 || true)"
expect_not_contains "M2 sysv_x64 allows -16 (128B red zone)" "[red-zone-violation]" "$OUT_SX"
expect_not_contains "M2 sysv_x64 does NOT emit win64-missing-shadow-space" "[win64-missing-shadow-space]" "$OUT_SX"
expect_contains "M2 sysv_x64 keeps [rsp+8] spill valid across call" "[PROVEN  ] m2_x64.bad_shadow_spill" "$OUT_SX"

for variant in intact overlap narrow wrong_register; do
	store='mov byte [rsp + 32], 0'
	load='vmovdqu ymm15, yword [rsp]'
	case "$variant" in
		overlap) store='mov byte [rsp + 31], 0' ;;
		narrow) load='vmovdqu xmm15, oword [rsp]' ;;
		wrong_register) load='vmovdqu ymm14, yword [rsp]' ;;
	esac
	cat > "$TMP/vector.asm" <<EOF
region text
contract overwrite
	inputs none
	outputs none
	clobbers ymm15
	stack_net 0
end
overwrite:
	vpxor ymm15, ymm15, ymm15
	ret
contract preserve
	inputs none
	outputs none
	clobbers flags
	stack_net 0
end
preserve:
	sub rsp, 40
	vmovdqu yword [rsp], ymm15
	call overwrite
	$store
	$load
	add rsp, 40
	ret
end
emit text
EOF
	out=$("$SAPPHIRE" check --target sysv_x64 --contracts "$TMP/vector.asm" 2>&1 || true)
	if [ "$variant" = intact ]; then
		expect_contains "YMM restore across call" "[PROVEN  ] vector.preserve" "$out"
	else
		expect_contains "YMM restore rejects $variant" "[VIOLATED] vector.preserve" "$out"
	fi
done

OUT_WXI="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --contracts --target win64_x64 "$TMP/m2_x64.asm" 2>&1 || true)"
expect_contains "M2 --intent flags call-stack-unaligned (sdepth=32 % 16 != 8)" ":58:1 [call-stack-unaligned]" "$OUT_WXI"

# ============================================================================
# 5. M4: --intent Performance Anti-Patterns (x86-64 & AArch64)
# ============================================================================
cat > "$TMP/m4_x64.asm" << 'EOF'
region text
avx_bad:
	vpxor ymm0, ymm0, ymm0
	addss xmm1, xmm2
	ret

avx_vex128_ok:
	vpxor ymm0, ymm0, ymm0
	vaddss xmm1, xmm1, xmm2
	vzeroupper
	addss xmm1, xmm2
	ret

fdep_cases:
	popcnt rax, rbx
	xor ecx, ecx
	popcnt rcx, rbx
	cvtsi2sd xmm0, rdx
	xorps xmm1, xmm1
	cvtsi2sd xmm1, rdx
	ret

loop_patterns:
	mov rcx, 10
.lp:
	push rax
	cmp rdi, 0
	je .skip
	mov rax, rbx
.skip:
	cmp rsi, 0
	je .skip_mem
	mov rdx, [rsi]
.skip_mem:
	pop rax
	dec rcx
	jnz .lp
	ret

stlf_fp:
	sub rsp, 32
	movsd qword [rsp + 8], xmm0
	movsd xmm1, qword [rsp + 8]
	mov dword [rsp + 16], eax
	mov rbx, qword [rsp + 16]
	add rsp, 32
	ret
end
emit text
EOF
OUT_M4X="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target sysv_x64 "$TMP/m4_x64.asm" 2>&1 || true)"
expect_contains "M4 x64 avx-sse-transition fires on dirty YMM + legacy addss" ":4:1 [avx-sse-transition]" "$OUT_M4X"
expect_not_contains "M4 x64 VEX-128 vaddss does NOT fire avx-sse-transition" ":9:1 [avx-sse-transition]" "$OUT_M4X"
expect_not_contains "M4 x64 addss after vzeroupper does NOT fire avx-sse-transition" ":11:1 [avx-sse-transition]" "$OUT_M4X"
expect_contains "M4 x64 false-dependency fires on popcnt rax, rbx" ":15:1 [false-dependency]" "$OUT_M4X"
expect_not_contains "M4 x64 xor ecx, ecx breaks popcnt false-dependency" ":17:1 [false-dependency]" "$OUT_M4X"
expect_contains "M4 x64 false-dependency fires on cvtsi2sd xmm0, rdx" ":18:1 [false-dependency]" "$OUT_M4X"
expect_not_contains "M4 x64 xorps xmm1, xmm1 breaks cvtsi2sd false-dependency" ":20:1 [false-dependency]" "$OUT_M4X"
expect_contains "M4 x64 stack-push-pop-in-loop fires on push inside call-free loop" ":26:1 [stack-push-pop-in-loop]" "$OUT_M4X"
expect_contains "M4 x64 branchless-select fires on pure reg-only mov skip in loop" ":28:1 [branchless-select]" "$OUT_M4X"
expect_not_contains "M4 x64 branchless-select does NOT fire on memory load skip (NULL-deref safe!)" ":32:1 [branchless-select]" "$OUT_M4X"
expect_contains "M4 x64 stack-scratch-reload catches FP movsd spill/reload" ":43:1 [stack-scratch-reload]" "$OUT_M4X"
expect_contains "M4 x64 stack-scratch-reload catches mismatched-width STLF reload" ":45:1 [stack-scratch-reload]" "$OUT_M4X"

cat > "$TMP/m4_a64.asm" << 'EOF'
region text
loop_a64:
.lp:
	str x0, [sp, #-16]!
	cmp x1, #0
	b.eq .skip
	mov x2, x3
.skip:
	cmp x4, #0
	b.eq .skip_mem
	ldr x5, [x4]
.skip_mem:
	ldr x0, [sp], #16
	subs x6, x6, #1
	b.ne .lp
	ret

fp_reload_a64:
	sub sp, sp, #32
	str d0, [sp, #8]
	ldr d1, [sp, #8]
	add sp, sp, #32
	ret
end
emit text
EOF
OUT_M4A="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target aapcs64 "$TMP/m4_a64.asm" 2>&1 || true)"
expect_contains "M4 a64 stack-push-pop-in-loop fires on [sp, #-16]! inside call-free loop" ":4:1 [stack-push-pop-in-loop]" "$OUT_M4A"
expect_contains "M4 a64 branchless-select fires on pure reg-only mov skip in loop" ":6:1 [branchless-select]" "$OUT_M4A"
expect_not_contains "M4 a64 branchless-select does NOT fire on memory load skip" ":10:1 [branchless-select]" "$OUT_M4A"
expect_contains "M4 a64 stack-scratch-reload catches FP str/ldr d0/d1" ":21:1 [stack-scratch-reload]" "$OUT_M4A"

# ============================================================================
# 6. Adversarial Carbon Audit Regressions (P0/P1/P2 locks)
# ============================================================================
cat > "$TMP/carbon_x64.asm" << 'EOF'
region text
// P0 #2: 1-op imul ecx does NOT write ecx -> mov ecx, ecx is load-bearing!
imul1_not_zext:
	imul ecx
	mov ecx, ecx
	ret

// P0 #3: vmovdqu yword [rsp], ymm0 overwrites 32B ([rsp+0..31]) incl. saved rbx at [rsp+24]!
contract ymm_clobbers_rbx
	inputs    none
	outputs   none
	clobbers  xmm0, flags
	stack_net 0
end
ymm_clobbers_rbx:
	sub rsp, 40
	mov [rsp + 24], rbx
	mov rbx, 1
	vmovdqu yword [rsp], ymm0
	mov rbx, [rsp + 24]
	add rsp, 40
	ret

// P0 #4: push [rsp - 16] is a red-zone violation on win64_x64!
contract push_rz
	inputs    none
	outputs   none
	clobbers  rax
	stack_net 0
end
push_rz:
	push qword [rsp - 16]
	pop rax
	ret

// P1 #5: Cold block after `ret` jumping up to `.epilogue` is NOT a loop!
cold_tail_not_loop:
	push rbx
	cmp rdi, 0
	je .cold
.epilogue:
	pop rbx
	ret
.cold:
	mov eax, 1
	jmp .epilogue

// P1 #6 & #7: 8-bit mov al, bl is NOT branchless-select; mov rax, [rdi] & xor al, al & xorps xmm0, xmm2 do NOT break false-dependency!
fdep_and_bsel_traps:
	mov rcx, 10
.lp:
	cmp rdi, 0
	je .s8
	mov al, bl
.s8:
	dec rcx
	jnz .lp
	mov rax, [rdi]
	popcnt rax, rbx
	xor dl, dl
	popcnt rdx, rbx
	xorps xmm0, xmm2
	cvtsi2sd xmm0, rdi
	ret
end
emit text
EOF
OUT_CX="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --contracts --target win64_x64 "$TMP/carbon_x64.asm" 2>&1 || true)"
expect_not_contains "Carbon P0#2 1-op imul ecx + mov ecx, ecx is NOT redundant-zext32" ":5:1 [redundant-zext32]" "$OUT_CX"
expect_contains "Carbon P0#3 vmovdqu yword [rsp], ymm0 invalidates 32B (catches rbx at [rsp+24])" "[VIOLATED] carbon_x64.ymm_clobbers_rbx" "$OUT_CX"
expect_contains "Carbon P0#4 push [rsp - 16] caught as red-zone-violation on win64_x64" ":32:1 [red-zone-violation]" "$OUT_CX"
expect_not_contains "Carbon P1#5 cold tail jumping back across ret is NOT stack-push-pop-in-loop" ":42:1 [stack-push-pop-in-loop]" "$OUT_CX"
expect_not_contains "Carbon P1#6 8-bit mov al, bl is NOT branchless-select" ":52:1 [branchless-select]" "$OUT_CX"
expect_contains "Carbon P1#7 mov rax, [rdi] does NOT suppress popcnt false-dependency" ":59:1 [false-dependency]" "$OUT_CX"
expect_contains "Carbon P1#7 8-bit xor dl, dl does NOT suppress popcnt false-dependency" ":61:1 [false-dependency]" "$OUT_CX"
expect_contains "Carbon P1#7 non-self xorps xmm0, xmm2 does NOT suppress cvtsi2sd false-dependency" ":63:1 [false-dependency]" "$OUT_CX"

cat > "$TMP/carbon_a64.asm" << 'EOF'
region text
// P2 #12: undeclared x18 write on darwin_a64 reports BOTH contract-violation AND platform-reg-x18!
contract unperm_x18
	inputs    none
	outputs   none
	clobbers  none
	stack_net 0
end
unperm_x18:
	mov x18, #1
	ret

// P1 #6: NEON mov v0.16b, v1.16b after cbz is NOT branchless-select!
neon_cbz_not_bsel:
.lp:
	cbz x0, .sk
	mov v0.16b, v1.16b
.sk:
	subs x1, x1, #1
	b.ne .lp
	ret
end
emit text
EOF
OUT_CA="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --contracts --target darwin_a64 "$TMP/carbon_a64.asm" 2>&1 || true)"
expect_contains "Carbon P2#12 undeclared x18 write on darwin_a64 STILL emits platform-reg-x18" ":10:1 [platform-reg-x18]" "$OUT_CA"
expect_not_contains "Carbon P1#6 cbz + NEON mov v0.16b is NOT branchless-select" ":16:1 [branchless-select]" "$OUT_CA"

cat > "$TMP/carbon_lint.asm" << 'EOF'
region text
f1:
	frame save rbx, locals(x: u64), align 16
		repeat
			nop
		until rax == 0
		if_arch aarch64
			ldr x0, [sp, #8]
		elseif_arch x86_64
			mov rax, [rsp + 0b100000]
		else
			mov rax, [rsp + 8]
		end
	end
	ret
f2:
	mov rax, [rsp + 8]
	ret
end
emit text
EOF
OUT_CL="$("$SAPPHIRE" check --lint --target win64_x64 "$TMP/carbon_lint.asm" 2>&1 || true)"
expect_not_contains "Carbon P1#8 repeat..until + elseif_arch x86_64 + 0b100000 produce 0 win64-shadow-space-raw-rsp FPs" "[win64-shadow-space-raw-rsp]" "$OUT_CL"

# ============================================================================
# 7. Hydrogen Adversarial Audit Regressions (NEON multi-vec, x18 suppression,
#    block comments, export no-weaken, multi-target Stage-B, heapsort edits)
# ============================================================================

# 7.1 AArch64 ld2/ld3/ld4/ld1r/st2 vector clobbers & post-index writeback base clobber
cat > "$TMP/h_neon.asm" << 'EOF'
region text
contract neon_ld2_v
	inputs    x0
	outputs   none
	clobbers  v0
	stack_net 0
end
neon_ld2_v:
	ld2 {v0.16b, v1.16b}, [x0]
	ret

contract neon_ld3_wb
	inputs    x0
	outputs   none
	clobbers  v0, v1, v2
	stack_net 0
end
neon_ld3_wb:
	ld3 {v0.16b, v1.16b, v2.16b}, [x0], #48
	ret

contract neon_ld4_v
	inputs    x0
	outputs   none
	clobbers  v0, v1, v2
	stack_net 0
end
neon_ld4_v:
	ld4 {v0.16b, v1.16b, v2.16b, v3.16b}, [x0]
	ret

contract neon_ld1r_v
	inputs    x0
	outputs   none
	clobbers  none
	stack_net 0
end
neon_ld1r_v:
	ld1r {v2.16b}, [x0]
	ret

contract neon_st2_wb
	inputs    x0
	outputs   none
	clobbers  none
	stack_net 0
end
neon_st2_wb:
	st2 {v0.16b, v1.16b}, [x0], #32
	ret

contract neon_ld2_ok
	inputs    x0
	outputs   none
	clobbers  x0, v0, v1
	stack_net 0
end
neon_ld2_ok:
	ld2 {v0.16b, v1.16b}, [x0], #32
	ret
end
emit text
EOF
OUT_HN="$("$SAPPHIRE" check --target aapcs64 --contracts "$TMP/h_neon.asm" 2>&1 || true)"
expect_contains "H1 ld2 catches v1 clobber" "[VIOLATED] h_neon.neon_ld2_v" "$OUT_HN"
expect_contains "H1 ld3 post-index catches x0 writeback clobber" "[VIOLATED] h_neon.neon_ld3_wb" "$OUT_HN"
expect_contains "H1 ld4 catches v3 clobber" "[VIOLATED] h_neon.neon_ld4_v" "$OUT_HN"
expect_contains "H1 ld1r catches v2 clobber" "[VIOLATED] h_neon.neon_ld1r_v" "$OUT_HN"
expect_contains "H1 st2 post-index catches x0 writeback clobber" "[VIOLATED] h_neon.neon_st2_wb" "$OUT_HN"
expect_contains "H1 ld2 with x0, v0, v1 declared is PROVEN" "[PROVEN  ] h_neon.neon_ld2_ok" "$OUT_HN"

# 7.2 Suppressed / hidden contract-violation STILL catches x18 clobber on darwin_a64
cat > "$TMP/h_x18_sup.asm" << 'EOF'
region text
contract sup_x18 // advise:ignore contract-violation
	inputs    none
	outputs   none
	clobbers  none
	stack_net 0
end
sup_x18:
	mov x18, #1
	ret
end
emit text
EOF
OUT_HX1="$("$SAPPHIRE" check --target darwin_a64 --contracts "$TMP/h_x18_sup.asm" 2>&1 || true)"
expect_contains "H2 advise:ignore contract-violation STILL emits platform-reg-x18" "[platform-reg-x18]" "$OUT_HX1"
OUT_HX2="$("$SAPPHIRE" advise --no-lint --no-fmt --contracts --hide contract-violation --target darwin_a64 "$TMP/h_x18_sup.asm" 2>&1 || true)"
expect_contains "H2 --hide contract-violation STILL emits platform-reg-x18" "[platform-reg-x18]" "$OUT_HX2"

# 7.3 /* ... */ multi-line block comments produce 0 lint findings & stay untouched by --fix
cat > "$TMP/h_blkcmt.asm" << 'EOF'
/*
import "std/ds/bytebuf.asm" as unused_mod
if_arch x86
	bits 64
end
if_arch x86
	sys_trap
elseif_arch aarch64
	sys_trap
end
*/
region text
clean_fn:
	do
		let r0 @ abi.ret0
		r0 = 42
		ret
	end
end
emit text
EOF
cp "$TMP/h_blkcmt.asm" "$TMP/h_blkcmt.orig"
OUT_HB="$("$SAPPHIRE" check --lint --fmt --target sysv_x64 "$TMP/h_blkcmt.asm" 2>&1 || true)"
expect_contains "H3 multi-line block comment produces 0 lint/fmt findings" "0 findings" "$OUT_HB"
"$SAPPHIRE" advise --lint --fmt --fix --target sysv_x64 "$TMP/h_blkcmt.asm" >/dev/null 2>&1 || true
if cmp -s "$TMP/h_blkcmt.orig" "$TMP/h_blkcmt.asm"; then
	PASS=$((PASS + 1))
else
	echo "FAIL: H3 --fix mutated code inside /* ... */ block comment"
	FAIL=$((FAIL + 1))
fi

# 7.3b Mid-line inline /* ... */ comments preserve following code for lint rules
cat > "$TMP/h_inline_cmt.asm" << 'EOF'
if_arch /* inline cmt */ x86
	bits 64
end
region text
inline_fn:
	ret
end
emit text
EOF
OUT_HIC="$("$SAPPHIRE" check --lint --target sysv_x64 "$TMP/h_inline_cmt.asm" 2>&1 || true)"
expect_contains "H3b if_arch /* inline cmt */ x86 + bits 64 STILL catches redundant-bits64" "[redundant-bits64]" "$OUT_HIC"

# 7.4 Exported symbol & exported alias contracts are protected from --fix-contracts weakening (non-vacuous via --emit exe-lib)
cat > "$TMP/h_exp_ct.asm" << 'EOF'
module_version 1, 0, 0
export pub_api
region text, alloc, exec
contract pub_api
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0
	stack_net 0
end
pub_api:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = a0
		r0 := t0
		ret
	end
end
EOF
cp "$TMP/h_exp_ct.asm" "$TMP/h_exp_ct.orig"
"$SAPPHIRE" advise --emit exe-lib --contracts --no-lint --no-fmt --fix-contracts --fix --target sysv_x64 "$TMP/h_exp_ct.asm" >/dev/null 2>&1 || true
if cmp -s "$TMP/h_exp_ct.orig" "$TMP/h_exp_ct.asm"; then
	PASS=$((PASS + 1))
else
	echo "FAIL: H4 advise --emit exe-lib --fix-contracts weakened exported symbol contract"
	FAIL=$((FAIL + 1))
fi
OUT_HEXJ="$("$SAPPHIRE" fix --emit exe-lib --fix-contracts --json --write --target sysv_x64 "$TMP/h_exp_ct.asm" 2>&1 || true)"
expect_contains "H4 exported symbol non-vacuous: base_errors == 0" '"base_errors":0' "$OUT_HEXJ"
expect_contains "H4 exported symbol non-vacuous: base_violations == 1" '"base_violations":1' "$OUT_HEXJ"
expect_contains "H4 exported symbol refused weakening: committed == false" '"committed":false' "$OUT_HEXJ"
if cmp -s "$TMP/h_exp_ct.orig" "$TMP/h_exp_ct.asm"; then
	PASS=$((PASS + 1))
else
	echo "FAIL: H4 sapphire fix --emit exe-lib --fix-contracts weakened exported symbol contract"
	FAIL=$((FAIL + 1))
fi

cat > "$TMP/h_exp_alias.asm" << 'EOF'
module_version 1, 0, 0
export pub_alias
alias pub_alias = impl_fn
region text, alloc, exec
contract impl_fn
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0
	stack_net 0
end
impl_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = a0
		r0 := t0
		ret
	end
end
EOF
cp "$TMP/h_exp_alias.asm" "$TMP/h_exp_alias.orig"
OUT_HEAJ="$("$SAPPHIRE" fix --emit exe-lib --fix-contracts --json --write --target sysv_x64 "$TMP/h_exp_alias.asm" 2>&1 || true)"
expect_contains "H4b exported alias non-vacuous: base_errors == 0" '"base_errors":0' "$OUT_HEAJ"
expect_contains "H4b exported alias non-vacuous: base_violations == 1" '"base_violations":1' "$OUT_HEAJ"
expect_contains "H4b exported alias refused weakening: committed == false" '"committed":false' "$OUT_HEAJ"
if cmp -s "$TMP/h_exp_alias.orig" "$TMP/h_exp_alias.asm"; then
	PASS=$((PASS + 1))
else
	echo "FAIL: H4b sapphire fix --emit exe-lib --fix-contracts weakened exported alias target contract"
	FAIL=$((FAIL + 1))
fi

# 7.5 Multi-target `fix` repairs edits across BOTH sysv_x64 (if_arch x86) and aapcs64 (if_arch aarch64)
cat > "$TMP/h_multitgt.asm" << 'EOF'
region text
if_arch x86
contract x_only
	inputs    rdi
	outputs   rax
	clobbers  rax
	stack_net 0
end
x_only:
	mov rcx, rdi
	mov rax, rcx
	ret
elseif_arch aarch64
contract a_only
	inputs    x0
	outputs   x0
	clobbers  x0
	stack_net 0
end
a_only:
	mov x1, x0
	mov x0, x1
	ret
end
end
emit text
EOF
OUT_HMJ="$("$SAPPHIRE" fix --fix-contracts --json --write --target sysv_x64,aapcs64 "$TMP/h_multitgt.asm" 2>&1)"
expect_contains "H5 multi-target fix reaches 0 violations across BOTH sysv_x64 & aapcs64" '"final_violations":0' "$OUT_HMJ"
expect_contains "H5 multi-target fix proves BOTH if_arch contracts (final_proven=2)" '"final_proven":2' "$OUT_HMJ"
OUT_HM="$(cat "$TMP/h_multitgt.asm")"
expect_contains "H5 multi-target fix repaired x86 if_arch contract (rcx)" "rcx" "$OUT_HM"
expect_contains "H5 multi-target fix repaired a64 if_arch contract (x1)" "x1" "$OUT_HM"

# 7.6 Large batch of edits (>200 edits in one file) applied cleanly via heapsort
{
	echo "region text"
	echo "big_batch:"
	for i in $(seq 1 220); do
		echo "	mov rax, rax"
	done
	echo "	ret"
	echo "end"
	echo "emit text"
} > "$TMP/h_heapsort.asm"
"$SAPPHIRE" advise --no-lint --no-fmt --fix --target sysv_x64 "$TMP/h_heapsort.asm" >/dev/null 2>&1
OUT_HH="$(cat "$TMP/h_heapsort.asm")"
expect_not_contains "H6 >200 redundant-move edits applied cleanly via heapsort" "mov rax, rax" "$OUT_HH"
expect_contains "H6 big_batch ret preserved after >200 edits" "ret" "$OUT_HH"

if [ "$FAIL" -ne 0 ]; then
	echo "test_advise_audit: $PASS passed, $FAIL failed"
	exit 1
fi
echo "PASS: test_advise_audit ($PASS checks)"
