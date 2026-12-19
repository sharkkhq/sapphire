#!/usr/bin/env bash
# Test suite for Issue #266: --intent static diagnostics for
#   - cold-arm-pressure
#   - hot-loop-tiny-callee
#   - large-stack-frame
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_advise_266.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $*" >&2; FAIL=$((FAIL + 1)); }

assert_contains() {
	local out="$1" needle="$2" label="$3"
	if printf '%s\n' "$out" | grep -qF -- "$needle"; then
		ok
	else
		fail "$label (expected '$needle')"
		printf '  output:\n%s\n' "$out" >&2
	fi
}

assert_not_contains() {
	local out="$1" needle="$2" label="$3"
	if printf '%s\n' "$out" | grep -qF -- "$needle"; then
		fail "$label (unexpected '$needle')"
		printf '  output:\n%s\n' "$out" >&2
	else
		ok
	fi
}

assert_matches() {
	local out="$1" pattern="$2" label="$3"
	if printf '%s\n' "$out" | grep -Eq -- "$pattern"; then
		ok
	else
		fail "$label (expected regex '$pattern')"
		printf '  output:\n%s\n' "$out" >&2
	fi
}

cat > "$TMP/tiny_ok.asm" <<'EOF'
region text
tiny_leaf:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = a0
		r0 := t0
		ret
	end
end
EOF

cat > "$TMP/tiny_other.asm" <<'EOF'
region text
big_leaf:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = a0
		t1 = t0
		r0 = t1
		r0 += 1
		r0 += 1
		r0 += 1
		r0 += 1
		r0 += 1
		r0 += 1
		ret
	end
nonleaf:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		if_arch x86
			call big_leaf
		elseif_arch aarch64
			bl big_leaf
		end
		t0 = a0
		r0 = t0
		ret
	end
other_fn:
	do
		ret
	end
mixed_tail:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = a0
		r0 := t0
		if_arch x86
			jmp other_fn
		elseif_arch aarch64
			b other_fn
		end
		ret
	end
end
EOF

cat > "$TMP/main.asm" <<EOF
import "$TMP/tiny_ok.asm" as tiny
region text

cold_helper:
	do
		ret
	end

hot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame locals(tmp: u64), align 16
		.L_lp:
			t0 = mem64[stack + frame.tmp]
			mem64[stack + frame.tmp] = t0
			t0 = mem64[stack + frame.tmp]
			mem64[stack + frame.tmp] = t0
			t0 = mem64[stack + frame.tmp]
			mem64[stack + frame.tmp] = t0
			if a0 == 0 then
				if_arch x86
					call cold_helper
				elseif_arch aarch64
					bl cold_helper
				end
			end
			if_arch x86
				call tiny.tiny_leaf
			elseif_arch aarch64
				bl tiny.tiny_leaf
			end
			a0 -= 1
			if a0 ~= 0 then
				goto .L_lp
			end
			r0 := a0
			ret
		end
	end

big_approach:
	do
		frame locals(buf: u8[3600]), align 16
			ret
		end
	end

big_exceed:
	do
		frame locals(buf: u8[4200]), align 16
			ret
		end
	end

big_6144:
	do
		frame locals(buf: u8[6144]), align 16
			ret
		end
	end

small_caller:
	do
		frame locals(x: u64), align 16
			if_arch x86
				call big_6144
			elseif_arch aarch64
				bl big_6144
			end
			ret
		end
	end

end
emit text
emit tiny.text
EOF

COLD_X=$(grep -n 'call cold_helper' "$TMP/main.asm" | head -1 | cut -d: -f1)
COLD_A=$(grep -n 'bl cold_helper' "$TMP/main.asm" | head -1 | cut -d: -f1)

# ---- 1. Positive tests on BOTH sysv_x64 and aapcs64 (text + --json) ----
for tgt in sysv_x64 aapcs64; do
	out="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/main.asm" 2>&1 || true)"
	if [ "$tgt" = sysv_x64 ]; then
		cold_line="$COLD_X"
		approach_sz="3608"
		exceed_sz="4216"
		large_sz="6152"
	else
		cold_line="$COLD_A"
		approach_sz="3600"
		exceed_sz="4208"
		large_sz="6144"
	fi

	assert_contains "$out" "[cold-arm-pressure]" "$tgt: cold-arm-pressure fires"
	assert_matches  "$out" "Loop has 6 stack-traffic ops; cold branch arm at line $cold_line holds [0-9]+ live registers" "$tgt: cold-arm-pressure message (spills + cold arm line + live regs)"
	assert_contains "$out" "[hot-loop-tiny-callee]" "$tgt: hot-loop-tiny-callee fires"
	assert_contains "$out" "tiny_leaf" "$tgt: hot-loop-tiny-callee names callee"
	assert_matches  "$out" "tiny leaf '[^']*tiny_leaf' \\([0-9]+ insns\\)\\." "$tgt: hot-loop-tiny-callee message (callee + insn count)"

	explain="$("$SAPPHIRE" advise --intent --explain --no-lint --no-fmt --target "$tgt" "$TMP/main.asm" 2>&1 || true)"
	assert_contains "$explain" "Outline the cold branch arm into a separate helper (@cold / noinline) to cut loop spill traffic." "$tgt: cold-arm-pressure canonical guidance (--explain)"
	assert_contains "$explain" "Inline this tiny leaf helper (or build with --opt max) to eliminate loop call overhead." "$tgt: hot-loop-tiny-callee canonical guidance (--explain)"
	assert_contains "$explain" "Consider shrinking local stack buffers, outlining large scratch storage, or moving cold buffers out of hot frames." "$tgt: large-stack-frame canonical guidance (--explain)"

	assert_contains "$out" "[large-stack-frame]" "$tgt: large-stack-frame fires"
	assert_contains "$out" "Function 'main.big_approach' allocates ${approach_sz}B stack frame (approaches 4095B portable single-instruction limit)." "$tgt: large-stack-frame approaching exact size"
	assert_contains "$out" "Function 'main.big_exceed' allocates ${exceed_sz}B stack frame (exceeds 4095B portable single-instruction limit)." "$tgt: large-stack-frame exceeding exact size"
	assert_contains "$out" "Function 'main.big_6144' allocates ${large_sz}B stack frame (exceeds 4095B portable single-instruction limit)." "$tgt: large-stack-frame 6144 exact size"
	assert_not_contains "$out" "main.small_caller" "$tgt: small caller calling large callee is NOT flagged"

	json="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --json --target "$tgt" "$TMP/main.asm" 2>&1 || true)"
	assert_contains "$json" '"rule":"cold-arm-pressure"' "$tgt: JSON schema includes cold-arm-pressure"
	assert_contains "$json" '"rule":"hot-loop-tiny-callee"' "$tgt: JSON schema includes hot-loop-tiny-callee"
	assert_contains "$json" '"rule":"large-stack-frame"' "$tgt: JSON schema includes large-stack-frame"
	assert_contains "$json" 'stack-traffic ops; cold branch arm at line' "$tgt: JSON cold-arm message"
	assert_contains "$json" "allocates ${approach_sz}B stack frame" "$tgt: JSON large-stack-frame message"
done

# ---- 2. Gate tests: no --intent => zero findings for all 3 rules ----
for tgt in sysv_x64 aapcs64; do
	out_check="$("$SAPPHIRE" check --target "$tgt" "$TMP/main.asm" 2>&1 || true)"
	assert_not_contains "$out_check" "[cold-arm-pressure]" "$tgt: check without --intent has 0 cold-arm-pressure"
	assert_not_contains "$out_check" "[hot-loop-tiny-callee]" "$tgt: check without --intent has 0 hot-loop-tiny-callee"
	assert_not_contains "$out_check" "[large-stack-frame]" "$tgt: check without --intent has 0 large-stack-frame"

	out_lint="$("$SAPPHIRE" advise --lint --target "$tgt" "$TMP/main.asm" 2>&1 || true)"
	assert_not_contains "$out_lint" "[cold-arm-pressure]" "$tgt: advise --lint without --intent has 0 cold-arm-pressure"
	assert_not_contains "$out_lint" "[hot-loop-tiny-callee]" "$tgt: advise --lint without --intent has 0 hot-loop-tiny-callee"
	assert_not_contains "$out_lint" "[large-stack-frame]" "$tgt: advise --lint without --intent has 0 large-stack-frame"
done

# ---- 3. --hide <rule> suppresses each rule independently ----
for tgt in sysv_x64 aapcs64; do
	out="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" \
		--hide cold-arm-pressure --hide hot-loop-tiny-callee --hide large-stack-frame \
		"$TMP/main.asm" 2>&1 || true)"
	assert_not_contains "$out" "[cold-arm-pressure]" "$tgt: --hide cold-arm-pressure"
	assert_not_contains "$out" "[hot-loop-tiny-callee]" "$tgt: --hide hot-loop-tiny-callee"
	assert_not_contains "$out" "[large-stack-frame]" "$tgt: --hide large-stack-frame"

	out_hide_one="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" \
		--hide cold-arm-pressure "$TMP/main.asm" 2>&1 || true)"
	assert_not_contains "$out_hide_one" "[cold-arm-pressure]" "$tgt: --hide cold-arm-pressure alone suppresses it"
	assert_contains "$out_hide_one" "[hot-loop-tiny-callee]" "$tgt: --hide cold-arm-pressure leaves tiny-callee active"
	assert_contains "$out_hide_one" "[large-stack-frame]" "$tgt: --hide cold-arm-pressure leaves large-stack-frame active"
done

# ---- 4. // advise:ignore <rule> suppression ----
cat > "$TMP/pos_cold.asm" <<'EOF'
region text
cold_helper:
	do
		ret
	end
pos_cold:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame locals(tmp: u64), align 16
		.L_lp:
			t0 = mem64[stack + frame.tmp]
			mem64[stack + frame.tmp] = t0
			t0 = mem64[stack + frame.tmp]
			mem64[stack + frame.tmp] = t0
			t0 = mem64[stack + frame.tmp]
			mem64[stack + frame.tmp] = t0
			if a0 == 0 then
				if_arch x86
					call cold_helper
				elseif_arch aarch64
					bl cold_helper
				end
			end
			a0 -= 1
			if a0 ~= 0 then
				goto .L_lp
			end
			r0 := a0
			ret
		end
	end
end
emit text
EOF
sed 's/\.L_lp:/.L_lp: \/\/ advise:ignore cold-arm-pressure/' "$TMP/pos_cold.asm" > "$TMP/sup_cold.asm"

cat > "$TMP/sup_tiny.asm" <<EOF
import "$TMP/tiny_ok.asm" as tiny
region text
sup_tiny:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		.L:
			if_arch x86
				call tiny.tiny_leaf // advise:ignore hot-loop-tiny-callee
			elseif_arch aarch64
				bl tiny.tiny_leaf // advise:ignore hot-loop-tiny-callee
			end
			a0 -= 1
			if a0 ~= 0 then
				goto .L
			end
			r0 := a0
			ret
		end
	end
end
emit text
emit tiny.text
EOF

cat > "$TMP/sup_frame.asm" <<'EOF'
region text
sup_big: // advise:ignore large-stack-frame
	do
		frame locals(buf: u8[6144]), align 16
			ret
		end
	end
end
emit text
EOF

for tgt in sysv_x64 aapcs64; do
	out_pos="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/pos_cold.asm" 2>&1 || true)"
	assert_contains "$out_pos" "[cold-arm-pressure]" "$tgt: qualifying intra-loop cold branch arm fires"
	out_c="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/sup_cold.asm" 2>&1 || true)"
	assert_not_contains "$out_c" "[cold-arm-pressure]" "$tgt: // advise:ignore cold-arm-pressure"
	out_t="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/sup_tiny.asm" 2>&1 || true)"
	assert_not_contains "$out_t" "[hot-loop-tiny-callee]" "$tgt: // advise:ignore hot-loop-tiny-callee"
	out_f="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/sup_frame.asm" 2>&1 || true)"
	assert_not_contains "$out_f" "[large-stack-frame]" "$tgt: // advise:ignore large-stack-frame"
done

# ---- 5. Negative tests: tiny-callee non-matches ----
cat > "$TMP/neg_tiny.asm" <<EOF
import "$TMP/tiny_ok.asm" as tiny
import "$TMP/tiny_other.asm" as other
region text
own_leaf:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = a0
		r0 := t0
		ret
	end
caller:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch x86
			call own_leaf
		elseif_arch aarch64
			bl own_leaf
		end
		if_arch x86
			call tiny.tiny_leaf
		elseif_arch aarch64
			bl tiny.tiny_leaf
		end
		.L:
			if_arch x86
				call other.big_leaf
			elseif_arch aarch64
				bl other.big_leaf
			end
			if_arch x86
				call other.nonleaf
			elseif_arch aarch64
				bl other.nonleaf
			end
			if_arch x86
				call other.mixed_tail
			elseif_arch aarch64
				bl other.mixed_tail
			end
			a0 -= 1
			if a0 ~= 0 then
				goto .L
			end
			r0 := a0
			ret
	end
end
emit text
emit tiny.text
emit other.text
EOF

for tgt in sysv_x64 aapcs64; do
	out="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/neg_tiny.asm" 2>&1 || true)"
	assert_not_contains "$out" "error:" "$tgt: neg_tiny compiles cleanly"
	assert_not_contains "$out" "[hot-loop-tiny-callee]" "$tgt: tiny-callee ignores same-module, >8-insn, non-leaf, mixed tail-jump, and outside-loop calls"
done

# ---- 6. Negative tests: cold-arm-pressure spills < 6 ----
cat > "$TMP/neg_cold.asm" <<'EOF'
region text
neg_cold:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		frame locals(tmp: u64), align 16
		.L:
			t0 = mem64[stack + frame.tmp]
			mem64[stack + frame.tmp] = t0
			t0 = mem64[stack + frame.tmp]
			mem64[stack + frame.tmp] = t0
			if a0 == 0 then
				t0 += 1
			end
			a0 -= 1
			if a0 ~= 0 then
				goto .L
			end
			r0 := a0
			ret
		end
	end
end
emit text
EOF

for tgt in sysv_x64 aapcs64; do
	out="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/neg_cold.asm" 2>&1 || true)"
	assert_not_contains "$out" "[cold-arm-pressure]" "$tgt: cold-arm-pressure skips loops with <6 stack-traffic ops"
done

# ---- 6b. Negative tests: branchless loop with >=6 stack spills has no cold arm ----
cat > "$TMP/neg_branchless.asm" <<'EOF'
region text
branchless_spills:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		frame locals(tmp: u64), align 16
		.L:
			t0 = mem64[stack + frame.tmp]
			mem64[stack + frame.tmp] = t0
			t0 = mem64[stack + frame.tmp]
			mem64[stack + frame.tmp] = t0
			t0 = mem64[stack + frame.tmp]
			mem64[stack + frame.tmp] = t0
			a0 -= 1
			if a0 ~= 0 then
				goto .L
			end
			r0 := a0
			ret
		end
	end
end
emit text
EOF

# ---- 6c. Negative tests: >=6 addr_stack (lea/add sp) ops are NOT stack memory traffic ----
cat > "$TMP/neg_addr_stack.asm" <<'EOF'
region text
lea_helper:
	do
		ret
	end
lea_loop:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame locals(tmp: u64), align 16
		.L:
			if_arch x86
				lea r8, [rsp + 8]
				lea r9, [rsp + 8]
				lea r10, [rsp + 8]
				lea r11, [rsp + 8]
				lea r12, [rsp + 8]
				lea r13, [rsp + 8]
			elseif_arch aarch64
				add x8, sp, #8
				add x9, sp, #8
				add x10, sp, #8
				add x11, sp, #8
				add x12, sp, #8
				add x13, sp, #8
			end
			if a0 == 0 then
				if_arch x86
					call lea_helper
				elseif_arch aarch64
					bl lea_helper
				end
			end
			a0 -= 1
			if a0 ~= 0 then
				goto .L
			end
			r0 := a0
			ret
		end
	end
end
emit text
EOF

for tgt in sysv_x64 aapcs64; do
	out="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/neg_branchless.asm" 2>&1 || true)"
	assert_not_contains "$out" "error:" "$tgt: neg_branchless compiles cleanly"
	assert_not_contains "$out" "[cold-arm-pressure]" "$tgt: branchless >=6-spill loop has 0 cold-arm-pressure"
	out="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/neg_addr_stack.asm" 2>&1 || true)"
	assert_not_contains "$out" "error:" "$tgt: neg_addr_stack compiles cleanly"
	assert_not_contains "$out" "[cold-arm-pressure]" "$tgt: >=6 addr_stack (lea/add sp) loop has 0 cold-arm-pressure"
done

# ---- 7. Negative tests: large-stack-frame <3584B even calling a 6144B callee ----
cat > "$TMP/neg_frame.asm" <<'EOF'
region text
big_callee:
	do
		frame locals(buf: u8[6144]), align 16
			ret
		end
	end
small_caller:
	do
		frame locals(x: u64), align 16
			if_arch x86
				call big_callee
			elseif_arch aarch64
				bl big_callee
			end
			ret
		end
	end
	mid_frame:
	do
		frame locals(buf: u8[1800]), align 16
			ret
		end
	end
end
emit text
EOF
# Fix indentation/label inside region (mid_frame must be at column 0)
sed -i 's/^\tmid_frame:/mid_frame:/' "$TMP/neg_frame.asm"

for tgt in sysv_x64 aapcs64; do
	out="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/neg_frame.asm" 2>&1 || true)"
	assert_not_contains "$out" "small_caller" "$tgt: large-stack-frame does not flag small caller of big callee"
	assert_not_contains "$out" "mid_frame" "$tgt: large-stack-frame does not flag 1800B frame"
done

# ---- 7b. Negative tests: mutually exclusive stack paths to shared epilogue ----
cat > "$TMP/neg_mutex_frame.asm" <<'EOF'
region text
mutex_frame:
	do
		if_arch x86
			cmp rdi, 0
			je .L_arm1_x
			sub rsp, 2048
			jmp .L_done_x
			.L_arm1_x:
			sub rsp, 2048
			.L_done_x:
			add rsp, 2048
			ret
		elseif_arch aarch64
			cmp x0, 0
			b.eq .L_arm1_a
			sub sp, sp, #2048
			b .L_done_a
			.L_arm1_a:
			sub sp, sp, #2048
			.L_done_a:
			add sp, sp, #2048
			ret
		end
	end
end
emit text
EOF
for tgt in sysv_x64 aapcs64; do
	out="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/neg_mutex_frame.asm" 2>&1 || true)"
	assert_not_contains "$out" "error:" "$tgt: neg_mutex_frame compiles cleanly"
	assert_not_contains "$out" "[large-stack-frame]" "$tgt: mutually exclusive 2048B stack paths do not double-count"
done

# ---- 8. Win64 probed >4096B frame (probes must not confuse stack-frame accounting) ----
cat > "$TMP/win64_frame.asm" <<'EOF'
region text
win_big:
	do
		frame locals(buf: u8[6144]), align 16
			ret
		end
	end
end
emit text
EOF
for tgt in win64_x64 win64_a64; do
	out="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/win64_frame.asm" 2>&1 || true)"
	if [ "$tgt" = win64_x64 ]; then
		assert_matches "$out" "Function 'win64_frame.win_big' allocates (6144|6152)B stack frame \\(exceeds 4095B portable single-instruction limit\\)\\." "$tgt: probed frame size detected"
	else
		assert_matches "$out" "Function 'win64_frame.win_big' allocates (6144|6152)B stack frame \\(exceeds 4095B portable single-instruction limit\\)\\." "$tgt: probed frame size detected"
	fi
done

if [ "$FAIL" -ne 0 ]; then
	echo "test_advise_266: $PASS passed, $FAIL failed"
	exit 1
fi
echo "PASS: test_advise_266 ($PASS checks)"
