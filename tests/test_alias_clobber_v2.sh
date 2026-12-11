#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_alclob_v2.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== [alias-clobber] v2 regression suite (#98) ==="

# 1. Cross-ABI single-target detection: --target sysv_x64 catches aapcs64 (x0) & (x1),
#    and --target aapcs64 catches sysv_x64 (rdx)
cat > "$TMP/cross_a64_bugs.asm" <<'EOF'
org 0x400000
bug_x0_read:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		a0 = 10
		r0 = 20
		t0 = a0
		ret
	end

bug_x1_read:
	do
		let a1 @ abi.arg1, r1 @ abi.ret1, t0 @ abi.t0
		a1 = 10
		r1 = 20
		t0 = a1
		ret
	end

bug_x0_ret:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		r0 = 42
		a0 = 99
		t0 = a0
		ret
	end
EOF

if "$KY" check --target sysv_x64 "$TMP/cross_a64_bugs.asm" > "$TMP/cross_x64.out" 2>&1; then
	echo "FAIL: --target sysv_x64 missed aapcs64 alias-clobber bugs"; exit 1
fi
test "$(grep -c '\[alias-clobber\]' "$TMP/cross_x64.out")" -eq 3
grep -q 'aapcs64 (x0)' "$TMP/cross_x64.out"
grep -q 'aapcs64 (x1)' "$TMP/cross_x64.out"

cat > "$TMP/cross_x64_bugs.asm" <<'EOF'
org 0x400000
bug_rdx_read:
	do
		let a2 @ abi.arg2, r1 @ abi.ret1, t0 @ abi.t0
		a2 = 10
		r1 = 20
		t0 = a2
		ret
	end

bug_rdx_ret:
	do
		let a2 @ abi.arg2, r1 @ abi.ret1, t0 @ abi.t0
		r1 = 42
		a2 = 99
		t0 = a2
		ret
	end
EOF

if "$KY" check --target aapcs64 "$TMP/cross_x64_bugs.asm" > "$TMP/cross_a64.out" 2>&1; then
	echo "FAIL: --target aapcs64 missed sysv_x64 (rdx) alias-clobber bugs"; exit 1
fi
test "$(grep -c '\[alias-clobber\]' "$TMP/cross_a64.out")" -eq 2
grep -q 'sysv_x64 (rdx)' "$TMP/cross_a64.out"
echo "  PASS 1: cross-ABI single-target detection (sysv_x64 <-> aapcs64)"

# 2. invoke / tail_invoke pre-call input check & post-call output seeding
cat > "$TMP/invoke_bugs.asm" <<'EOF'
org 0x400000
contract takes_a0
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
takes_a0:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		ret
	end

contract takes_a2
	inputs    abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
takes_a2:
	do
		let a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		r0 = 1
		r1 := a2
		ret
	end

// Pre-call: r0 clobbers a0 before invoke takes_a0
caller_pre_a0:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = 5
			r0 = 1
			invoke takes_a0
		end
		ret
	end

// Pre-call: r1 clobbers a2 before invoke takes_a2 (sysv_x64 rdx)
caller_pre_a2:
	do
		let a2 @ abi.arg2, r1 @ abi.ret1
		frame save abi.lr, align 16
			a2 = 5
			r1 = 1
			invoke takes_a2
		end
		ret
	end

// Pre-call tail_invoke: r0 clobbers a0 before tail_invoke takes_a0
caller_tail_a0:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		a0 = 5
		r0 = 1
		tail_invoke takes_a0
	end

// Post-call: invoke takes_a0 returns r0, then a0 = 99 clobbers r0 before ret
caller_post_r0:
	do
		let a0 @ abi.arg0, t0 @ abi.t0
		frame save abi.lr, align 16
			a0 = 7
			invoke takes_a0
			a0 = 99
			t0 = a0
		end
		ret
	end

// Post-call: invoke takes_a2 returns r0, r1, then a1 & a2 clobber r1 before ret
caller_post_r1:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		frame save abi.lr, align 16
			a2 = 7
			invoke takes_a2
			a1 = 11
			a2 = 22
			t0 = a1
			t0 += a2
		end
		ret
	end
EOF

for tgt in sysv_x64 aapcs64; do
	if "$KY" check --target "$tgt" "$TMP/invoke_bugs.asm" > "$TMP/inv_$tgt.out" 2>&1; then
		echo "FAIL: $tgt missed invoke/tail_invoke alias-clobber bugs"; exit 1
	fi
	test "$(grep -c '\[alias-clobber\]' "$TMP/inv_$tgt.out")" -eq 6
	grep -q 'aapcs64 (x0)' "$TMP/inv_$tgt.out"
	grep -q 'aapcs64 (x1)' "$TMP/inv_$tgt.out"
	grep -q 'sysv_x64 (rdx)' "$TMP/inv_$tgt.out"
done
echo "  PASS 2: invoke / tail_invoke pre-call input & post-call output tracking"

# 3. al_copy (`r0 := a0` / `r0 = a0`) followed by mutating arg before ret
cat > "$TMP/copy_bugs.asm" <<'EOF'
org 0x400000
copy_elide_mut:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		a0 += 1
		ret
	end

copy_assign_mut:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 = a0                     // advise:ignore redundant-move
		a0 += 1
		ret
	end

copy_r1_a1_mut:
	do
		let a1 @ abi.arg1, r1 @ abi.ret1
		r1 := a1
		a1 += 1
		ret
	end

copy_r1_a2_mut:
	do
		let a2 @ abi.arg2, r1 @ abi.ret1
		r1 := a2
		a2 += 1
		ret
	end
EOF

for tgt in sysv_x64 aapcs64; do
	if "$KY" check --target "$tgt" "$TMP/copy_bugs.asm" > "$TMP/copy_$tgt.out" 2>&1; then
		echo "FAIL: $tgt missed al_copy mutation alias-clobber bugs"; exit 1
	fi
	test "$(grep -c '\[alias-clobber\]' "$TMP/copy_$tgt.out")" -eq 4
done
echo "  PASS 3: al_copy handoff + subsequent arg mutation detection"

# 4. Local .label: / goto / match-goto propagation
cat > "$TMP/goto_bugs.asm" <<'EOF'
org 0x400000
goto_direct_clob:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		r0 = 1
		a0 = 99
		t0 = a0
		goto .done
		r0 = 2
	.done:
		ret
	end

goto_branch_clob:
	do
		let a0 @ abi.arg0, cond @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		if cond == 0 then
			r0 = 1
			a0 = 99
			t0 = a0
			goto .done
		end
		r0 = 2
	.done:
		ret
	end

match_goto_clob:
	do
		let a0 @ abi.arg0, tag @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		r0 = 1
		a0 = 99
		t0 = a0
		match tag
			when 1 goto .done
		end
		r0 = 2
	.done:
		ret
	end
EOF

for tgt in sysv_x64 aapcs64; do
	if "$KY" check --target "$tgt" "$TMP/goto_bugs.asm" > "$TMP/goto_$tgt.out" 2>&1; then
		echo "FAIL: $tgt missed goto/.label alias-clobber bugs"; exit 1
	fi
	test "$(grep -c '\[alias-clobber\]' "$TMP/goto_$tgt.out")" -eq 3
done
echo "  PASS 4: local .label: / goto / match-goto propagation"

# 5. `sapphire advise --lint` runs check_alias_clobber (and respects --hide)
"$KY" advise --lint --target sysv_x64 "$TMP/cross_a64_bugs.asm" > "$TMP/lint.out" 2>&1 || true
test "$(grep -c '\[alias-clobber\]' "$TMP/lint.out")" -eq 3

"$KY" advise --lint --target sysv_x64 --hide alias-clobber "$TMP/cross_a64_bugs.asm" > "$TMP/lint_hide.out" 2>&1 || true
test "$(grep -c '\[alias-clobber\]' "$TMP/lint_hide.out" || true)" -eq 0
echo "  PASS 5: advise --lint catches [alias-clobber] and respects --hide"

# 6. Raw `ret` immediately following `do ... end`
cat > "$TMP/raw_ret_bug.asm" <<'EOF'
org 0x400000
raw_ret_clob:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		r0 = 42
		a0 = 1
		t0 = a0
	end
	ret
EOF

for tgt in sysv_x64 aapcs64; do
	if "$KY" check --target "$tgt" "$TMP/raw_ret_bug.asm" > "$TMP/rawret_$tgt.out" 2>&1; then
		echo "FAIL: $tgt missed raw ret after do..end"; exit 1
	fi
	test "$(grep -c '\[alias-clobber\]' "$TMP/rawret_$tgt.out")" -eq 1
done
echo "  PASS 6: raw ret after do ... end detection"

# 7. Clean positive cases: 0 false positives across both targets
cat > "$TMP/clean_v2.asm" <<'EOF'
org 0x400000
contract ret_r0
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
ret_r0:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		ret
	end

contract takes_none
	inputs    none
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
takes_none:
	do
		ret
	end

contract ret_multi_args
	inputs    abi.arg0
	outputs   abi.ret0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
ret_multi_args:
	do
		let r0 @ abi.ret0, a1 @ abi.arg1, a2 @ abi.arg2
		r0 = 1
		a1 = 2
		a2 = 3
		ret
	end

contract void_caller
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end
void_caller:
	do
		let a0 @ abi.arg0, t0 @ abi.t0
		frame save abi.lr, align 16
			invoke ret_r0
			a0 = 123
			t0 = a0
		end
		ret
	end

clean_all:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, sv0 @ abi.s0
		frame save abi.lr, abi.s0, align 16
			// Handoff + reading both sides
			invoke ret_r0
			a0 := r0
			t0 = a0
			t0 += r0

			// Save r0 before reusing a0, then restore r0
			invoke ret_r0
			sv0 = r0
			a0 = 1
			r0 = sv0

			// Call with inputs none after setting r0
			a0 = 1
			r0 = 2
			invoke takes_none

			// Multi-return via abi.arg1, abi.arg2 (not abi.ret1)
			a0 = 5
			invoke ret_multi_args
			t0 = a1
			t0 += a2

			// Early error jump with clean r0
			if a1 == 0 then
				r0 = -1
				goto .done
			end
			a0 = 7
			r0 := a0
		.done:
		end
		ret
	end
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/clean_v2.asm" > "$TMP/clean.out" 2>&1
test "$(grep -c '\[alias-clobber\]' "$TMP/clean.out" || true)" -eq 0
echo "  PASS 7: clean positive cases (0 false positives on sysv_x64 & aapcs64)"

echo "=== ALL [alias-clobber] v2 TESTS PASSED ==="
