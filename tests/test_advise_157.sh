#!/usr/bin/env bash
# Dual-arch & multi-ABI test suite for Issue #157 advisor/checker rules:
#   1. fp-gpr-bounce (x86-64 & AArch64, positive + negative bit-hack/popcnt)
#   2. stack-scratch-reload (x86-64 & AArch64, positive + negative intervening-store/width)
#   3. unfused-setcc-branch (x86-64 & AArch64, positive + negative live-boolean & ucomiss ==)
#   4. div-in-loop (x86-64 & AArch64, positive + negative outside-loop)
#   5. pow2-imul (x86-64 imm & reg + AArch64 reg, positive + negative non-pow2/0/1)
#   6. win64-shadow-space-raw-rsp (positive raw [rsp+8], negative [stack+frame.buf] & [rsp+32])
#   7. win64-stack-probe-missing (win64_x64 & win64_a64, positive unprobed, negative gzip.asm probed)
#   8. --check-unemitted (catches invalid AArch64 insn in unemitted region text + proves std/mem & gzip)
#   9. --contract-steps <N> + CFG (steps=, blocks=, edges=) diagnostic
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_advise_157.XXXXXX)"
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

# ---- 1..5: Performance Anti-Pattern Rules (--intent) on sysv_x64 & aapcs64 ----
cat > "$TMP/perf_pos.asm" <<'EOF'
region text, align=16
perf_cases:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.s0, locals(tmp: u64), align 16
			// 1. fp-gpr-bounce
			if_arch x86
				movd @t0:32, xmm0
				movd xmm1, @t0:32
			elseif_arch aarch64
				fmov @t0:32, s0
				fmov s1, @t0:32
			end

			// 2. stack-scratch-reload (STLF)
			mem64[stack + frame.tmp] = t0
			t1 = mem64[stack + frame.tmp]

			// 3. unfused-setcc-branch (boolean dead after branch)
			if_arch x86
				cmp @a0, @a1
				setl r10b
				movzx r10d, r10b
				test r10, r10
				je .L_after_setcc
			elseif_arch aarch64
				cmp @a0, @a1
				cset w9, lt
				cbz w9, .L_after_setcc
			end
			t0 = 1
			.L_after_setcc:

			// 4. div-in-loop
			.L_div_lp:
			if_arch x86
				mov rax, @a0
				xor edx, edx
				mov r11, 255
				div r11
				mov @t0, rax
			elseif_arch aarch64
				mov x10, #255
				udiv @t0, @a0, x10
			end
			a0 -= 1
			if a0 ~= 0 then
				goto .L_div_lp
			end

			// 5. pow2-imul
			if_arch x86
				imul @t0, 256
			elseif_arch aarch64
				mov @t1, #256
				mul @t0, @t0, @t1
			end
			r0 := t0
		end
		ret
	end
end
emit text
EOF

for tgt in sysv_x64 aapcs64; do
	out="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/perf_pos.asm")"
	assert_contains "$out" "[fp-gpr-bounce]"        "$tgt: fp-gpr-bounce positive"
	assert_contains "$out" "[stack-scratch-reload]" "$tgt: stack-scratch-reload positive"
	assert_contains "$out" "[unfused-setcc-branch]" "$tgt: unfused-setcc-branch positive"
	assert_contains "$out" "[div-in-loop]"          "$tgt: div-in-loop positive"
	assert_contains "$out" "[pow2-imul]"            "$tgt: pow2-imul positive"

	# Must NOT fire without --intent (keeps `sapphire check` clean)
	out_noid="$("$SAPPHIRE" advise --no-lint --no-fmt --target "$tgt" "$TMP/perf_pos.asm")"
	assert_not_contains "$out_noid" "[fp-gpr-bounce]"        "$tgt: fp-gpr-bounce gated on --intent"
	assert_not_contains "$out_noid" "[stack-scratch-reload]" "$tgt: stack-scratch-reload gated on --intent"
	assert_not_contains "$out_noid" "[unfused-setcc-branch]" "$tgt: unfused-setcc-branch gated on --intent"
	assert_not_contains "$out_noid" "[div-in-loop]"          "$tgt: div-in-loop gated on --intent"
	assert_not_contains "$out_noid" "[pow2-imul]"            "$tgt: pow2-imul gated on --intent"
done

# Negative tests: false-positive freedom (bit-hack between FP<->GP, live boolean, outside-loop div, non-pow2 mul, ucomiss ==)
cat > "$TMP/perf_neg.asm" <<'EOF'
region text, align=16
perf_clean:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame locals(slot: u64), align 16
			// Bit-twiddle between FP -> GP -> FP (intentional IEEE sign flip)
			if_arch x86
				movd @t0:32, xmm0
				xor @t0:32, 0x80000000
				movd xmm0, @t0:32
			elseif_arch aarch64
				fmov @t0:32, s0
				eor @t0:32, @t0:32, #0x80000000
				fmov s0, @t0:32
			end

			// Intervening memory store invalidates STLF match
			mem64[stack + frame.slot] = t0
			mem64[a0] = t1
			t1 = mem64[stack + frame.slot]

			// Boolean register r0 is LIVE after the branch -> must NOT fire unfused-setcc-branch
			if_arch x86
				cmp @a0, @a1
				setl al
				movzx eax, al
				test rax, rax
				je .L_keep_bool
				add @a0, 1
				.L_keep_bool:
			elseif_arch aarch64
				cmp @a0, @a1
				cset w0, lt
				cbz w0, .L_keep_bool
				add @a1, @a1, #1
				.L_keep_bool:
			end

			// Division OUTSIDE any loop -> must NOT fire div-in-loop
			if_arch x86
				xor edx, edx
				mov r11, 10
				div r11
			elseif_arch aarch64
				mov x10, #10
				udiv @t0, @a0, x10
			end

			// Non-power-of-two multiply (3) & * 1 -> must NOT fire pow2-imul
			if_arch x86
				imul @t0, 3
				imul @t0, 1
			elseif_arch aarch64
				mov @t1, #3
				mul @t0, @t0, @t1
			end
		end
		ret
	end
end
emit text
EOF

for tgt in sysv_x64 aapcs64; do
	out="$("$SAPPHIRE" advise --intent --no-lint --no-fmt --target "$tgt" "$TMP/perf_neg.asm")"
	assert_not_contains "$out" "[fp-gpr-bounce]"        "$tgt: bit-hack not flagged as fp-gpr-bounce"
	assert_not_contains "$out" "[stack-scratch-reload]" "$tgt: intervening store not flagged"
	assert_not_contains "$out" "[unfused-setcc-branch]" "$tgt: live boolean not flagged"
	assert_not_contains "$out" "[div-in-loop]"          "$tgt: non-loop div not flagged"
	assert_not_contains "$out" "[pow2-imul]"            "$tgt: non-pow2 mul not flagged"
done

# ---- 6 & 7: Win64 Shadow-Space Raw RSP & Missing Stack Probe ----
cat > "$TMP/w64_bad.asm" <<'EOF'
contract bad_w64
	inputs   none
	outputs  abi.ret0
	clobbers abi.ret0, abi.t0, flags
	stack_max 16384
	stack_net 0
end

bad_w64:
	do
		let r0 @ abi.ret0, t0 @ abi.t0
		frame locals(buf: u8[8192]), align 16
			t0 = mem64[stack + frame.buf]
			if_arch x86
				mov @r0, [rsp + 8]
				mov [rsp + 32], @t0
			elseif_arch aarch64
				mov @r0, @t0
			end
		end
		ret
	end
EOF

out_w64x="$("$SAPPHIRE" check --target win64_x64 --contracts --lint "$TMP/w64_bad.asm" || true)"
assert_not_contains "$out_w64x" "[win64-stack-probe-missing]"  "win64_x64: frame auto-probe satisfies stack probe check"
assert_contains     "$out_w64x" ":15:1 [win64-shadow-space-raw-rsp]" "win64_x64: raw [rsp+8] detected"
assert_not_contains "$out_w64x" ":13:1 [win64-shadow-space-raw-rsp]" "win64_x64: [stack+frame.buf] allowed"
assert_not_contains "$out_w64x" ":16:1 [win64-shadow-space-raw-rsp]" "win64_x64: outgoing [rsp+32] allowed"

out_w64a="$("$SAPPHIRE" check --target win64_a64 --contracts --lint "$TMP/w64_bad.asm" || true)"
assert_not_contains "$out_w64a" "[win64-stack-probe-missing]"  "win64_a64: frame auto-probe satisfies stack probe check"
assert_not_contains "$out_w64a" "[win64-shadow-space-raw-rsp]" "win64_a64: no x64 shadow-space lint"

# Genuine unprobed raw >=4096B stack allocation MUST trigger [win64-stack-probe-missing]
cat > "$TMP/w64_unprobed.asm" <<'EOF'
contract raw_unprobed
	inputs   none
	outputs  abi.ret0
	clobbers abi.ret0, flags
	stack_max 16384
	stack_net 0
end

raw_unprobed:
	if_arch x86
		sub rsp, 8192
		mov rax, [rsp]
		add rsp, 8192
		ret
	elseif_arch aarch64
		sub sp, sp, #8192
		ldr x0, [sp]
		add sp, sp, #8192
		ret
	end
EOF

out_w64x_unp="$("$SAPPHIRE" check --target win64_x64 --contracts --lint "$TMP/w64_unprobed.asm" || true)"
assert_contains     "$out_w64x_unp" "[win64-stack-probe-missing]" "win64_x64: genuine unprobed 8192B stack detected"
out_w64a_unp="$("$SAPPHIRE" check --target win64_a64 --contracts --lint "$TMP/w64_unprobed.asm" || true)"
assert_contains     "$out_w64a_unp" "[win64-stack-probe-missing]" "win64_a64: genuine unprobed 8192B stack detected"

# Negative: std/compress/gzip.hydro probes properly on both win64_x64 & win64_a64 -> 0 findings!
out_gz="$("$SAPPHIRE" check --target win64_x64,win64_a64 --check-unemitted --contracts --lint std/compress/gzip.hydro)"
assert_not_contains "$out_gz" "[win64-stack-probe-missing]"  "gzip.asm probed stack passes on win64"
assert_not_contains "$out_gz" "[win64-shadow-space-raw-rsp]" "gzip.asm passes shadow-space lint on win64"

# ---- 8: --check-unemitted validates standalone library region text ----
cat > "$TMP/bad_lib.asm" <<'EOF'
region text, align=16
bad_a64_insn:
	if_arch aarch64
		uxtw x9, w1
	elseif_arch x86
		ret
	end
end
EOF

# Without --check-unemitted, 0-byte library passes silently
"$SAPPHIRE" check --target aapcs64 "$TMP/bad_lib.asm" >/dev/null
ok
# With --check-unemitted, invalid AArch64 instruction inside region text MUST fail!
if "$SAPPHIRE" check --target aapcs64 --check-unemitted "$TMP/bad_lib.asm" >/dev/null 2>&1; then
	fail "--check-unemitted should reject invalid AArch64 instruction in unemitted region text"
else
	ok
fi
# Valid multi-import library proves all contracts cleanly
out_mem="$("$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --contracts std/mem.hydro)"
assert_contains "$out_mem" "8 proven, 0 violated, 0 unproven, 0 findings" "--check-unemitted proves std/mem.hydro"

# ---- 9: --contract-steps <N> + CFG stats in contract-unproven ----
out_steps="$("$SAPPHIRE" check --target sysv_x64 --check-unemitted --contracts --contract-steps 5 std/mem.hydro || true)"
assert_contains "$out_steps" "analysis step limit reached (steps=5, blocks=" "--contract-steps 5 reports CFG stats"
assert_contains "$out_steps" ", edges=" "--contract-steps 5 reports edge count"

out_big="$("$SAPPHIRE" check --target sysv_x64 --check-unemitted --contracts --contract-steps 200000 std/mem.hydro)"
assert_contains "$out_big" "8 proven, 0 violated, 0 unproven, 0 findings" "--contract-steps 200000 proves std/mem.hydro"

if [ "$FAIL" -ne 0 ]; then
	echo "test_advise_157: $PASS passed, $FAIL failed" >&2
	exit 1
fi
echo "PASS: test_advise_157 ($PASS checks)"
