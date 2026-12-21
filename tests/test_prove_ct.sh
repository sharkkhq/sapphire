#!/usr/bin/env bash
# Test suite for Sapphire Constant-Time Non-Interference Verifier (`--check-ct`)
# Covers both sysv_x64 and aapcs64 across positive proofs and fail-closed negative violations.
set -euo pipefail

SAP="${SAPPHIRE:-./sapphire}"
TMPDIR="$(mktemp -d /tmp/opencode/test_prove_ct.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT

PASS=0
FAIL=0

ok() {
	echo "  [PASS] $1"
	PASS=$((PASS + 1))
}

fail() {
	echo "  [FAIL] $1" >&2
	FAIL=$((FAIL + 1))
}

expect_proven() {
	local name="$1"
	local file="$2"
	shift 2
	local out
	if out=$("$SAP" prove --check-ct --target sysv_x64,aapcs64 "$@" "$file" 2>&1); then
		if echo "$out" | grep -q '\[PROVEN' && ! echo "$out" | grep -qE '\[VIOLATED\]|\[UNPROVEN\]'; then
			ok "$name"
			return
		fi
	fi
	echo "$out" >&2
	fail "$name (expected PROVEN on sysv_x64,aapcs64)"
}

expect_violated_both() {
	local name="$1"
	local file="$2"
	local reason="$3"
	shift 3
	for tgt in sysv_x64 aapcs64; do
		local out rc=0
		out=$("$SAP" prove --check-ct --target "$tgt" "$@" "$file" 2>&1) || rc=$?
		if [ "$rc" -ne 0 ] && echo "$out" | grep -q '\[VIOLATED\]' && echo "$out" | grep -q "$reason"; then
			ok "$name ($tgt)"
		else
			echo "$out" >&2
			fail "$name ($tgt: expected rc!=0 + [VIOLATED] + '$reason', got rc=$rc)"
		fi
	done
}

expect_unproven_both() {
	local name="$1"
	local file="$2"
	local reason="$3"
	shift 3
	for tgt in sysv_x64 aapcs64; do
		local out rc=0
		out=$("$SAP" prove --check-ct --target "$tgt" "$@" "$file" 2>&1) || rc=$?
		if [ "$rc" -ne 0 ] && echo "$out" | grep -q '\[UNPROVEN\]' && echo "$out" | grep -q "$reason"; then
			ok "$name ($tgt)"
		else
			echo "$out" >&2
			fail "$name ($tgt: expected rc!=0 + [UNPROVEN] + '$reason', got rc=$rc)"
		fi
	done
}

echo "=== Constant-Time Non-Interference Verification Tests (--check-ct) ==="

# 1. All 7 routines in std/crypto/ct.asm on sysv_x64 & aapcs64
expect_proven "std/crypto/ct.asm (all 7 primitives)" std/crypto/ct.asm --check-unemitted

# 2. `sapphire check --prove --check-ct` routing
out=$("$SAP" check --prove --check-ct --check-unemitted --target sysv_x64,aapcs64 std/crypto/ct.asm 2>&1)
if echo "$out" | grep -q '7 proven, 0 violated, 0 unproven'; then
	ok "sapphire check --prove --check-ct routing"
else
	echo "$out" >&2
	fail "sapphire check --prove --check-ct routing"
fi

# 3. Positive: branchless cmov/csel, self-clearing xor/eor, secret_mem loop, untainted call, default inputs
cat > "$TMPDIR/pos_ct.asm" <<'EOF'
contract default_secret_alu
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// prove: secret abi.arg0, abi.arg1, abi.arg2
contract branchless_cmov_csel
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// prove: secret abi.arg0
contract self_clear_safe_branch
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// prove: secret_mem abi.arg0
contract secret_mem_sum_loop
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract pub_helper
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// prove: secret abi.arg1
contract call_pub_helper_preserves_ct
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

default_secret_alu:
	do
		let a @ abi.arg0, b @ abi.arg1, res @ abi.ret0
		res := a
		res ^= b
		ret
	end

branchless_cmov_csel:
	do
		let cond @ abi.arg0, a @ abi.arg1, b @ abi.arg2, res @ abi.ret0
		if_arch x86
			test @cond, @cond
			mov @res, @b
			cmovne @res, @a
		elseif_arch aarch64
			cmp @cond, #0
			csel @res, @a, @b, ne
		end
		ret
	end

self_clear_safe_branch:
	do
		let x @ abi.arg0, res @ abi.ret0
		if_arch x86
			xor @x, @x
		elseif_arch aarch64
			eor @x, @x, @x
		end
		// x is now statically cleared (0), so branching on x is constant-time!
		if x == 0 then
			res = 42
			ret
		end
		res = 0
		ret
	end

secret_mem_sum_loop:
	do
		let ptr @ abi.arg0, len @ abi.arg1
		let acc @ abi.t0, b @ abi.t1, i @ abi.arg2, p @ abi.arg3, res @ abi.ret0
		acc = 0
		i = 0
		while i <u len do
			p := ptr
			p += i
			b = mem8[p]
			acc ^= b
			i += 1
		end
		res := acc
		ret
	end

pub_helper:
	do
		let x @ abi.arg0, res @ abi.ret0
		res := x
		res += 1
		ret
	end

call_pub_helper_preserves_ct:
	do
		let pub_x @ abi.arg0, sec_y @ abi.arg1, saved @ abi.s0, res @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			saved := sec_y
			// Call with untainted pub_x (abi.arg0)
			invoke pub_helper
			res ^= saved
		end
		ret
	end
EOF
expect_proven "positive suite (default inputs, cmov/csel, self-clear, secret_mem loop, pub call)" "$TMPDIR/pos_ct.asm"

# 4. Negative 1: Secret-dependent branch
cat > "$TMPDIR/neg_branch.asm" <<'EOF'
// prove: secret abi.arg0
contract leaky_branch
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

leaky_branch:
	do
		let secret @ abi.arg0, res @ abi.ret0
		if secret == 0 then
			res = 1
			ret
		end
		res = 2
		ret
	end
EOF
expect_violated_both "negative: secret-dependent branch" "$TMPDIR/neg_branch.asm" "secret-dependent branch"

# 5. Negative 2: Secret-dependent cache-timing lookup (SBOX[secret])
cat > "$TMPDIR/neg_sbox.asm" <<'EOF'
// prove: secret abi.arg1
contract leaky_sbox
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

leaky_sbox:
	do
		let sbox @ abi.arg0, secret @ abi.arg1, res @ abi.ret0
		res = mem8[sbox + secret]
		ret
	end
EOF
expect_violated_both "negative: secret-dependent cache-timing SBOX lookup" "$TMPDIR/neg_sbox.asm" "secret-dependent memory address"

# 6. Negative 3: Secret-dependent variable-latency division
cat > "$TMPDIR/neg_div.asm" <<'EOF'
// prove: secret abi.arg0
contract leaky_div
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

leaky_div:
	do
		let secret @ abi.arg0, pub_d @ abi.arg1, res @ abi.ret0
		if_arch x86
			mov rax, @secret
			xor edx, edx
			div @pub_d
		elseif_arch aarch64
			udiv @res, @secret, @pub_d
		end
		ret
	end
EOF
expect_violated_both "negative: secret-dependent division" "$TMPDIR/neg_div.asm" "secret-dependent division"

# 7. Negative 4: Secret leaked through stack spill into a branch
cat > "$TMPDIR/neg_spill.asm" <<'EOF'
// prove: secret abi.arg0
contract leaky_spill
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

leaky_spill:
	do
		let secret @ abi.arg0, tmp @ abi.t0, res @ abi.ret0
		frame locals(slot: u64), align 16
			mem64[stack + frame.slot] = secret
			tmp = mem64[stack + frame.slot]
			if tmp == 0 then
				res = 1
				goto .done
			end
			res = 2
			.done:
		end
		ret
	end
EOF
expect_violated_both "negative: secret leaked through stack spill into branch" "$TMPDIR/neg_spill.asm" "secret-dependent branch"

# 8. Negative 5: Byte loaded from secret_mem used in a conditional branch
cat > "$TMPDIR/neg_secmem_branch.asm" <<'EOF'
// prove: secret_mem abi.arg0
contract leaky_secmem_branch
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

leaky_secmem_branch:
	do
		let ptr @ abi.arg0, b @ abi.t0, res @ abi.ret0
		b = mem8[ptr]
		if b == 0 then
			res = 1
			ret
		end
		res = 0
		ret
	end
EOF
expect_violated_both "negative: byte loaded from secret_mem used in branch" "$TMPDIR/neg_secmem_branch.asm" "secret-dependent branch"

# 9. Negative 6: Secret-dependent indirect control flow
cat > "$TMPDIR/neg_indir.asm" <<'EOF'
contract cb_t
	callback
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// prove: secret abi.arg0
contract leaky_indir
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

leaky_indir:
	do
		let tgt @ abi.arg0
		frame save abi.lr, align 16
			invoke_ind @tgt // advise:contract cb_t
		end
		ret
	end
EOF
expect_violated_both "negative: secret-dependent indirect control flow" "$TMPDIR/neg_indir.asm" "secret-dependent indirect control flow" --only leaky_indir

# 10. Negative 7: Fail-closed UNPROVEN on direct call with secret arg
cat > "$TMPDIR/neg_call.asm" <<'EOF'
contract callee_fn
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// prove: secret abi.arg0
contract caller_passes_secret
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

callee_fn:
	do
		let x @ abi.arg0, res @ abi.ret0
		res := x
		ret
	end

caller_passes_secret:
	do
		frame save abi.lr, align 16
			invoke callee_fn
		end
		ret
	end
EOF
expect_unproven_both "negative: fail-closed UNPROVEN on call with secret arg" "$TMPDIR/neg_call.asm" "unverified callee with secret input" --only caller_passes_secret

expect_violated_x64() {
	local name="$1"
	local file="$2"
	local reason="$3"
	shift 3
	local out rc=0
	out=$("$SAP" prove --check-ct --target sysv_x64 "$@" "$file" 2>&1) || rc=$?
	if [ "$rc" -ne 0 ] && echo "$out" | grep -q '\[VIOLATED\]' && echo "$out" | grep -q "$reason"; then
		ok "$name (sysv_x64)"
	else
		echo "$out" >&2
		fail "$name (sysv_x64: expected rc!=0 + [VIOLATED] + '$reason', got rc=$rc)"
	fi
}

# 11. Adversarial P0 #1a: x86-64 partial 8-bit mov write launder (`mov al, 0`)
cat > "$TMPDIR/adv_p0_1_mov_al.asm" <<'EOF'
// prove: secret abi.arg0
contract adv_partial_mov_al
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

adv_partial_mov_al:
	mov rax, rdi
	mov al, 0
	test rax, rax
	jz .L
	mov rax, 1
	ret
	.L:
	mov rax, 2
	ret
EOF
expect_violated_x64 "adversarial P0 #1a: x86-64 partial mov al, 0 launder" "$TMPDIR/adv_p0_1_mov_al.asm" "secret-dependent branch"

# 12. Adversarial P0 #1b: x86-64 partial 8-bit self-xor launder (`xor al, al`)
cat > "$TMPDIR/adv_p0_1_xor_al.asm" <<'EOF'
// prove: secret abi.arg0
contract adv_partial_xor_al
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

adv_partial_xor_al:
	mov rax, rdi
	xor al, al
	test rax, rax
	jz .L
	mov rax, 1
	ret
	.L:
	mov rax, 2
	ret
EOF
expect_violated_x64 "adversarial P0 #1b: x86-64 partial xor al, al launder" "$TMPDIR/adv_p0_1_xor_al.asm" "secret-dependent branch"

# 13. Adversarial P0 #2a: Indexed stack-spill launder (`[rsp+rcx+8]` / `[sp, x1]`)
cat > "$TMPDIR/adv_p0_2_idx_stk.asm" <<'EOF'
// prove: secret abi.arg0
contract adv_indexed_stack_launder
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

adv_indexed_stack_launder:
	do
		if_arch x86
			sub rsp, 16
			mov qword [rsp + 8], rdi
			xor ecx, ecx
			mov rax, qword [rsp + rcx + 8]
			add rsp, 16
			test rax, rax
			jz .L
			mov rax, 1
			ret
			.L:
			mov rax, 2
			ret
		elseif_arch aarch64
			sub sp, sp, #16
			str x0, [sp, #8]
			mov x1, #8
			add x2, sp, x1
			ldr x0, [x2]
			add sp, sp, #16
			cbz x0, .L
			mov x0, #1
			ret
			.L:
			mov x0, #2
			ret
		end
	end
EOF
expect_violated_both "adversarial P0 #2a: indexed stack-spill launder" "$TMPDIR/adv_p0_2_idx_stk.asm" "secret-dependent branch"

# 14. Adversarial P0 #2b: Derived stack-pointer (`lea rbx, [rsp+8]` / `add x1, sp, #8`) launder
cat > "$TMPDIR/adv_p0_2_lea_stk.asm" <<'EOF'
// prove: secret abi.arg0
contract adv_lea_stack_launder
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

adv_lea_stack_launder:
	do
		if_arch x86
			sub rsp, 16
			mov qword [rsp + 8], rdi
			lea rcx, [rsp + 8]
			mov rax, qword [rcx]
			add rsp, 16
			test rax, rax
			jz .L
			mov rax, 1
			ret
			.L:
			mov rax, 2
			ret
		elseif_arch aarch64
			sub sp, sp, #16
			str x0, [sp, #8]
			mov x1, sp
			ldr x0, [x1, #8]
			add sp, sp, #16
			cbz x0, .L
			mov x0, #1
			ret
			.L:
			mov x0, #2
			ret
		end
	end
EOF
expect_violated_both "adversarial P0 #2b: derived stack-pointer launder" "$TMPDIR/adv_p0_2_lea_stk.asm" "secret-dependent branch"

# 15. Adversarial P0 #3: push/pop & stack-spill secret_mem pointer launder
cat > "$TMPDIR/adv_p0_3_push_secmem.asm" <<'EOF'
// prove: secret_mem abi.arg0
contract adv_push_pop_secmem
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

adv_push_pop_secmem:
	do
		if_arch x86
			push rdi
			pop rdi
			mov rax, qword [rdi]
			test rax, rax
			jz .L
			mov rax, 1
			ret
			.L:
			mov rax, 2
			ret
		elseif_arch aarch64
			str x0, [sp, #-16]!
			ldr x0, [sp], #16
			ldr x1, [x0]
			cbz x1, .L
			mov x0, #1
			ret
			.L:
			mov x0, #2
			ret
		end
	end
EOF
expect_violated_both "adversarial P0 #3: push/pop secret_mem pointer launder" "$TMPDIR/adv_p0_3_push_secmem.asm" "secret-dependent branch"

# 16. Adversarial P0 #4a: ALU (`and ptr, -16`) secret_mem pointer launder
cat > "$TMPDIR/adv_p0_4_alu_secmem.asm" <<'EOF'
// prove: secret_mem abi.arg0
contract adv_alu_secmem
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

adv_alu_secmem:
	do
		if_arch x86
			and rdi, -16
			mov rax, qword [rdi]
			test rax, rax
			jz .L
			mov rax, 1
			ret
			.L:
			mov rax, 2
			ret
		elseif_arch aarch64
			and x0, x0, #-16
			ldr x1, [x0]
			cbz x1, .L
			mov x0, #1
			ret
			.L:
			mov x0, #2
			ret
		end
	end
EOF
expect_violated_both "adversarial P0 #4a: ALU secret_mem pointer launder" "$TMPDIR/adv_p0_4_alu_secmem.asm" "secret-dependent branch"

# 17. Adversarial P0 #4b: cmov/csel secret_mem pointer launder
cat > "$TMPDIR/adv_p0_4_cmov_secmem.asm" <<'EOF'
// prove: secret_mem abi.arg0
contract adv_cmov_secmem
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

adv_cmov_secmem:
	do
		if_arch x86
			test rsi, rsi
			cmovne rdi, rsi
			mov rax, qword [rdi]
			test rax, rax
			jz .L
			mov rax, 1
			ret
			.L:
			mov rax, 2
			ret
		elseif_arch aarch64
			cmp x1, #0
			csel x0, x0, x1, ne
			ldr x2, [x0]
			cbz x2, .L
			mov x0, #1
			ret
			.L:
			mov x0, #2
			ret
		end
	end
EOF
expect_violated_both "adversarial P0 #4b: cmov/csel secret_mem pointer launder" "$TMPDIR/adv_p0_4_cmov_secmem.asm" "secret-dependent branch"

# 18. Adversarial P0 #5: Sub-64-bit stack store clear launder (`mov byte [rsp+8], 0` / `strb wzr, [sp, #8]`)
cat > "$TMPDIR/adv_p0_5_sub64_stk.asm" <<'EOF'
// prove: secret abi.arg0
contract adv_sub64_stack_clear
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

adv_sub64_stack_clear:
	do
		if_arch x86
			sub rsp, 16
			mov qword [rsp + 8], rdi
			mov byte [rsp + 8], 0
			mov rax, qword [rsp + 8]
			add rsp, 16
			test rax, rax
			jz .L
			mov rax, 1
			ret
			.L:
			mov rax, 2
			ret
		elseif_arch aarch64
			sub sp, sp, #16
			str x0, [sp, #8]
			strb wzr, [sp, #8]
			ldr x0, [sp, #8]
			add sp, sp, #16
			cbz x0, .L
			mov x0, #1
			ret
			.L:
			mov x0, #2
			ret
		end
	end
EOF
expect_violated_both "adversarial P0 #5: sub-64-bit stack store clear launder" "$TMPDIR/adv_p0_5_sub64_stk.asm" "secret-dependent branch"

# 19. Adversarial P0 #6: 512-byte mod-64 stack alias launder
cat > "$TMPDIR/adv_p0_6_mod64_stk.asm" <<'EOF'
// prove: secret abi.arg0
contract adv_mod64_stack_alias
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

adv_mod64_stack_alias:
	do
		if_arch x86
			sub rsp, 544
			mov qword [rsp + 8], rdi
			mov qword [rsp + 520], 0
			mov rax, qword [rsp + 8]
			add rsp, 544
			test rax, rax
			jz .L
			mov rax, 1
			ret
			.L:
			mov rax, 2
			ret
		elseif_arch aarch64
			sub sp, sp, #544
			str x0, [sp, #8]
			str xzr, [sp, #520]
			ldr x0, [sp, #8]
			add sp, sp, #544
			cbz x0, .L
			mov x0, #1
			ret
			.L:
			mov x0, #2
			ret
		end
	end
EOF
expect_violated_both "adversarial P0 #6: 512-byte mod-64 stack alias launder" "$TMPDIR/adv_p0_6_mod64_stk.asm" "secret-dependent branch"

# 19b. Adversarial P0 #7: sp_off divergence across CFG merge collapses stack_taint
cat > "$TMPDIR/adv_p0_7_spoff_merge.asm" <<'EOF'
// prove: secret abi.arg1
contract adv_spoff_merge_launder
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

adv_spoff_merge_launder:
	do
		if_arch x86
			test rdi, rdi
			jz .p0
			sub rsp, 32
			mov qword [rsp + 0], rsi
			jmp .merge
			.p0:
			sub rsp, 16
			mov qword [rsp + 0], 0
			.merge:
			mov rax, qword [rsp + 0]
			test rdi, rdi
			jz .e0
			add rsp, 32
			jmp .chk
			.e0:
			add rsp, 16
			.chk:
			test rax, rax
			jz .L
			mov rax, 1
			ret
			.L:
			mov rax, 2
			ret
		elseif_arch aarch64
			cbz x0, .p0
			sub sp, sp, #32
			str x1, [sp, #0]
			b .merge
			.p0:
			sub sp, sp, #16
			str xzr, [sp, #0]
			.merge:
			ldr x2, [sp, #0]
			cbz x0, .e0
			add sp, sp, #32
			b .chk
			.e0:
			add sp, sp, #16
			.chk:
			cbz x2, .L
			mov x0, #1
			ret
			.L:
			mov x0, #2
			ret
		end
	end
EOF
for tgt in sysv_x64 aapcs64; do
	out=""
	rc=0
	out=$("$SAP" prove --check-ct --target "$tgt" "$TMPDIR/adv_p0_7_spoff_merge.asm" 2>&1) || rc=$?
	if [ "$rc" -ne 0 ] && echo "$out" | grep -q '0 proven' && echo "$out" | grep -qE '1 violated|1 unproven'; then
		ok "adversarial P0 #7: sp_off divergence across CFG merge fails closed ($tgt)"
	else
		echo "$out" >&2
		fail "adversarial P0 #7: sp_off divergence across CFG merge ($tgt: expected fail-closed, got rc=$rc)"
	fi
done

# 20. Adversarial P0 #8: Fail-closed UNPROVEN on call while secret is spilled on stack
cat > "$TMPDIR/adv_p0_8_stk_call.asm" <<'EOF'
contract pub_callee
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// prove: secret abi.arg1
contract adv_call_with_stk_secret
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

pub_callee:
	do
		let x @ abi.arg0, res @ abi.ret0
		res := x
		ret
	end

adv_call_with_stk_secret:
	do
		let pub_x @ abi.arg0, sec_y @ abi.arg1, res @ abi.ret0
		frame save abi.lr, locals(spill: u64), align 16
			mem64[stack + frame.spill] = sec_y
			invoke pub_callee
		end
		ret
	end
EOF
expect_unproven_both "adversarial P0 #8: fail-closed UNPROVEN on call with secret spilled on stack" "$TMPDIR/adv_p0_8_stk_call.asm" "unverified callee with secret input" --only adv_call_with_stk_secret

# 21. Adversarial P1: Wide annotation window (>12 lines between contract and label)
cat > "$TMPDIR/adv_p1_wide_annot.asm" <<'EOF'
contract adv_wide_annot
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
// line 1 of doc comment
// line 2 of doc comment
// line 3 of doc comment
// line 4 of doc comment
// line 5 of doc comment
// line 6 of doc comment
// line 7 of doc comment
// line 8 of doc comment
// line 9 of doc comment
// line 10 of doc comment
// line 11 of doc comment
// line 12 of doc comment
// prove: secret abi.arg0
// line 14 of doc comment
// line 15 of doc comment
// line 16 of doc comment
// line 17 of doc comment
// line 18 of doc comment
// line 19 of doc comment
// line 20 of doc comment
// line 21 of doc comment
// line 22 of doc comment
adv_wide_annot:
	do
		let secret @ abi.arg0, res @ abi.ret0
		if secret == 0 then
			res = 1
			ret
		end
		res = 2
		ret
	end
EOF
expect_violated_both "adversarial P1: wide annotation window (>12 lines)" "$TMPDIR/adv_p1_wide_annot.asm" "secret-dependent branch"

echo "=== Summary: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
