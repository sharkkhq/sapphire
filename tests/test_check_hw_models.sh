#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"

TMP="$(mktemp -d /tmp/opencode/test_check_hw_models.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

expect_proven() {
	local name="$1"
	local target="$2"
	local body="$3"
	local f="$TMP/${name}.asm"
	printf '%s\n' "$body" > "$f"
	if "$KY" check --target "$target" --contracts "$f" > "$TMP/${name}.out" 2>&1; then
		if grep -q '0 violated, 0 unproven, 0 findings' "$TMP/${name}.out"; then
			PASS=$((PASS + 1))
			return 0
		fi
	fi
	echo "FAIL (expected PROVEN): $name [$target]"
	cat "$TMP/${name}.out"
	FAIL=$((FAIL + 1))
}

expect_violated() {
	local name="$1"
	local target="$2"
	local expect_pat="$3"
	local body="$4"
	local f="$TMP/${name}.asm"
	printf '%s\n' "$body" > "$f"
	if "$KY" check --target "$target" --contracts "$f" > "$TMP/${name}.out" 2>&1; then
		echo "FAIL (expected VIOLATED, got PASS): $name [$target]"
		cat "$TMP/${name}.out"
		FAIL=$((FAIL + 1))
		return 0
	fi
	if grep -q 'VIOLATED' "$TMP/${name}.out" && grep -qE "$expect_pat" "$TMP/${name}.out"; then
		PASS=$((PASS + 1))
		return 0
	fi
	echo "FAIL (expected VIOLATED matching '$expect_pat'): $name [$target]"
	cat "$TMP/${name}.out"
	FAIL=$((FAIL + 1))
}

echo "=== 1. AArch64 Positive Contract Models ==="

expect_proven a64_lse_ldop_swp aapcs64 '
contract f_ldadd
	inputs x0, x2
	outputs x1
	clobbers x1
	stack_max 0
	stack_net 0
end
contract f_ldaddal
	inputs x0, x2
	outputs x1
	clobbers x1
	stack_max 0
	stack_net 0
end
contract f_ldops
	inputs x0, x2
	outputs x1
	clobbers x1
	stack_max 0
	stack_net 0
end
contract f_swp
	inputs x0, x2
	outputs x1
	clobbers x1
	stack_max 0
	stack_net 0
end
contract f_ldadd_xzr
	inputs x0, x1
	clobbers none
	stack_max 0
	stack_net 0
end
f_ldadd:
	ldadd x0, x1, [x2]
	ret
f_ldaddal:
	ldaddal x0, x1, [x2]
	ret
f_ldops:
	ldclr x0, x1, [x2]
	ldeor x0, x1, [x2]
	ldset x0, x1, [x2]
	ldsmax x0, x1, [x2]
	ldsmin x0, x1, [x2]
	ldumax x0, x1, [x2]
	ldumin x0, x1, [x2]
	ret
f_swp:
	swpal x0, x1, [x2]
	ret
f_ldadd_xzr:
	ldadd x0, xzr, [x1]
	ret
'

expect_proven a64_lse_stop aapcs64 '
contract f_stop
	inputs x0, x1
	clobbers none
	stack_max 0
	stack_net 0
end
f_stop:
	stadd x0, [x1]
	staddl x0, [x1]
	stclr x0, [x1]
	steor x0, [x1]
	stset x0, [x1]
	stsmax x0, [x1]
	stsmin x0, [x1]
	stumax x0, [x1]
	stumin x0, [x1]
	ret
'

expect_proven a64_lse_cas_casp aapcs64 '
contract f_cas
	inputs x0, x1, x2
	outputs x0
	clobbers x0
	stack_max 0
	stack_net 0
end
contract f_casp
	inputs x0, x1, x2, x3, x4
	outputs x0, x1
	clobbers x0, x1
	stack_max 0
	stack_net 0
end
f_cas:
	casal x0, x1, [x2]
	ret
f_casp:
	caspal x0, x1, x2, x3, [x4]
	ret
'

expect_proven a64_pair_loads aapcs64 '
contract f_ldxp
	inputs x0
	outputs x1, x2
	clobbers x1, x2
	stack_max 0
	stack_net 0
end
contract f_ldaxp
	inputs x0
	outputs x1, x2
	clobbers x1, x2
	stack_max 0
	stack_net 0
end
contract f_ldpsw
	inputs x0
	outputs x1, x2
	clobbers x1, x2
	stack_max 0
	stack_net 0
end
f_ldxp:
	ldxp x1, x2, [x0]
	ret
f_ldaxp:
	ldaxp x1, x2, [x0]
	ret
f_ldpsw:
	ldpsw x1, x2, [x0]
	ret
'

expect_proven a64_nodst_and_flags aapcs64 '
contract f_nodst
	inputs x0, x1
	clobbers none
	stack_max 0
	stack_net 0
end
contract f_msr_nzcv
	inputs x0
	clobbers flags
	stack_max 0
	stack_net 0
end
contract f_flg_ops
	inputs x0, x1
	outputs x2
	clobbers x2, flags
	stack_max 0
	stack_net 0
end
f_nodst:
	msr tpidr_el0, x0
	stlr x0, [x1]
	stlrb w0, [x1]
	stlrh w0, [x1]
	sturb w0, [x1]
	sturh w0, [x1]
	sttr x0, [x1]
	sttrb w0, [x1]
	sttrh w0, [x1]
	prfm pldl1keep, [x0]
	clrex
	yield
	wfe
	wfi
	sev
	sevl
	dc civac, x0
	ic ivau, x0
	at s1e1r, x0
	tlbi vmalle1
	ret
f_msr_nzcv:
	msr nzcv, x0
	ret
f_flg_ops:
	ccmn x0, x1, #0, eq
	adcs x2, x0, x1
	sbcs x2, x0, x1
	bics x2, x0, x1
	ret
'

expect_proven a64_lse_ldadd_writeonly_rt aapcs64 '
contract clob_x1
	clobbers x1
	stack_max 0
	stack_net 0
end
contract f
	inputs x0, x2
	outputs x1
	clobbers x1, x30
	stack_max 16
	stack_net 0
end
clob_x1:
	mov x1, #0
	ret
f:
	stp x29, x30, [sp, #-16]!
	bl clob_x1
	ldadd x0, x1, [x2]
	ldp x29, x30, [sp], #16
	ret
'

echo "=== 2. AArch64 Negative Contract Models (must catch violations) ==="

expect_violated a64_neg_ldadd_rt aapcs64 'unpermitted register clobber.*x19' '
contract f
	inputs x0, x1
	clobbers none
	stack_max 0
	stack_net 0
end
f:
	ldadd x0, x19, [x1]
	ret
'

expect_violated a64_neg_swp_rt aapcs64 'unpermitted register clobber.*x19' '
contract f
	inputs x0, x1
	clobbers none
	stack_max 0
	stack_net 0
end
f:
	swpal x0, x19, [x1]
	ret
'

expect_violated a64_neg_ldadd_unsp_rs aapcs64 'meaningful read of undefined or unspecified register' '
contract clob_x2
	clobbers x2
	stack_max 0
	stack_net 0
end
contract f
	inputs x0
	outputs x1
	clobbers x1, x2, x30
	stack_max 16
	stack_net 0
end
clob_x2:
	mov x2, #0
	ret
f:
	stp x29, x30, [sp, #-16]!
	bl clob_x2
	ldadd x2, x1, [x0]
	ldp x29, x30, [sp], #16
	ret
'

expect_violated a64_neg_stadd_unsp_rs aapcs64 'meaningful read of undefined or unspecified register' '
contract clob_x2
	clobbers x2
	stack_max 0
	stack_net 0
end
contract f
	inputs x0
	clobbers x2, x30
	stack_max 16
	stack_net 0
end
clob_x2:
	mov x2, #0
	ret
f:
	stp x29, x30, [sp, #-16]!
	bl clob_x2
	stadd x2, [x0]
	ldp x29, x30, [sp], #16
	ret
'

expect_violated a64_neg_cas_unsp_rs aapcs64 'meaningful read of undefined or unspecified register' '
contract clob_x2
	clobbers x2
	stack_max 0
	stack_net 0
end
contract f
	inputs x0, x1
	outputs x2
	clobbers x2, x30
	stack_max 16
	stack_net 0
end
clob_x2:
	mov x2, #0
	ret
f:
	stp x29, x30, [sp, #-16]!
	bl clob_x2
	cas x2, x1, [x0]
	ldp x29, x30, [sp], #16
	ret
'

expect_violated a64_neg_casp_r1 aapcs64 'unpermitted register clobber.*x19' '
contract f
	inputs x18, x19, x2, x3, x4
	clobbers x18
	stack_max 0
	stack_net 0
end
f:
	casp x18, x19, x2, x3, [x4]
	ret
'

expect_violated a64_neg_ldxp_rt2 aapcs64 'unpermitted register clobber.*x19' '
contract f
	inputs x0
	clobbers x1
	stack_max 0
	stack_net 0
end
f:
	ldxp x1, x19, [x0]
	ret
'

expect_violated a64_neg_ldaxp_rt2 aapcs64 'unpermitted register clobber.*x19' '
contract f
	inputs x0
	clobbers x1
	stack_max 0
	stack_net 0
end
f:
	ldaxp x1, x19, [x0]
	ret
'

expect_violated a64_neg_ldpsw_rt2 aapcs64 'unpermitted register clobber.*x19' '
contract f
	inputs x0
	clobbers x1
	stack_max 0
	stack_net 0
end
f:
	ldpsw x1, x19, [x0]
	ret
'

expect_violated a64_neg_msr_nzcv aapcs64 'unpermitted flags clobber' '
contract f
	inputs x0
	clobbers none
	stack_max 0
	stack_net 0
end
f:
	msr nzcv, x0
	ret
'

expect_violated a64_neg_ccmn aapcs64 'unpermitted flags clobber' '
contract f
	inputs x0, x1
	clobbers none
	stack_max 0
	stack_net 0
end
f:
	ccmn x0, x1, #0, eq
	ret
'

expect_violated a64_neg_adcs aapcs64 'unpermitted flags clobber' '
contract f
	inputs x0, x1
	outputs x2
	clobbers x2
	stack_max 0
	stack_net 0
end
f:
	adcs x2, x0, x1
	ret
'

expect_violated a64_neg_sbcs aapcs64 'unpermitted flags clobber' '
contract f
	inputs x0, x1
	outputs x2
	clobbers x2
	stack_max 0
	stack_net 0
end
f:
	sbcs x2, x0, x1
	ret
'

expect_violated a64_neg_bics aapcs64 'unpermitted flags clobber' '
contract f
	inputs x0, x1
	outputs x2
	clobbers x2
	stack_max 0
	stack_net 0
end
f:
	bics x2, x0, x1
	ret
'

echo "=== 3. x86_64 Positive Contract Models ==="

expect_proven x64_implicit_outputs sysv_x64 '
contract f_rdmsr
	inputs rcx
	outputs rax, rdx
	clobbers rax, rdx
	stack_max 0
	stack_net 0
end
contract f_rdtsc
	outputs rax, rdx
	clobbers rax, rdx
	stack_max 0
	stack_net 0
end
contract f_rdpmc
	inputs rcx
	outputs rax, rdx
	clobbers rax, rdx
	stack_max 0
	stack_net 0
end
contract f_rdtscp
	outputs rax, rcx, rdx
	clobbers rax, rcx, rdx
	stack_max 0
	stack_net 0
end
contract f_cpuid
	inputs rax, rcx
	outputs rax, rbx, rcx, rdx
	clobbers rax, rbx, rcx, rdx
	stack_max 0
	stack_net 0
end
contract f_xgetbv
	inputs rcx
	outputs rax, rdx
	clobbers rax, rdx
	stack_max 0
	stack_net 0
end
f_rdmsr:
	rdmsr
	ret
f_rdtsc:
	rdtsc
	ret
f_rdpmc:
	rdpmc
	ret
f_rdtscp:
	rdtscp
	ret
f_cpuid:
	cpuid
	ret
f_xgetbv:
	xgetbv
	ret
'

expect_proven x64_cmpxchg_xadd_xchg sysv_x64 '
contract f_cmpxchg_mem
	inputs rdi, rsi, rax
	outputs rax
	clobbers rax, flags
	stack_max 0
	stack_net 0
end
contract f_cmpxchg_reg
	inputs rdi, rsi, rax
	outputs rax, rdi
	clobbers rax, rdi, flags
	stack_max 0
	stack_net 0
end
contract f_cmpxchg8b
	inputs rdi, rax, rdx, rbx, rcx
	outputs rax, rdx
	clobbers rax, rdx, flags
	stack_max 0
	stack_net 0
end
contract f_cmpxchg16b
	inputs rdi, rax, rdx, rbx, rcx
	outputs rax, rdx
	clobbers rax, rdx, flags
	stack_max 0
	stack_net 0
end
contract f_xadd_mem
	inputs rdi, rsi
	outputs rsi
	clobbers rsi, flags
	stack_max 0
	stack_net 0
end
contract f_xadd_reg
	inputs rdi, rsi
	outputs rdi, rsi
	clobbers rdi, rsi, flags
	stack_max 0
	stack_net 0
end
contract f_xchg
	inputs rax, rdi
	outputs rax, rdi
	clobbers rax, rdi
	stack_max 0
	stack_net 0
end
f_cmpxchg_mem:
	lock cmpxchg [rdi], rsi
	ret
f_cmpxchg_reg:
	cmpxchg rdi, rsi
	ret
f_cmpxchg8b:
	lock cmpxchg8b [rdi]
	ret
f_cmpxchg16b:
	lock cmpxchg16b [rdi]
	ret
f_xadd_mem:
	lock xadd [rdi], rsi
	ret
f_xadd_reg:
	xadd rdi, rsi
	ret
f_xchg:
	xchg rax, rdi
	ret
'

expect_proven x64_noflg_nodst sysv_x64 '
contract f_sys_noflg
	inputs rdi, rsi, rax, rcx, rdx
	clobbers none
	stack_max 0
	stack_net 0
end
contract f_in
	inputs rdx
	outputs rax
	clobbers rax
	stack_max 0
	stack_net 0
end
contract f_crc32
	inputs rax, rdi
	outputs rax
	clobbers rax
	stack_max 0
	stack_net 0
end
contract f_bt
	inputs rdi, rsi
	clobbers flags
	stack_max 0
	stack_net 0
end
f_sys_noflg:
	sfence
	lfence
	mfence
	pause
	clflush [rdi]
	clflushopt [rdi]
	clwb [rdi]
	wbinvd
	invd
	wbnoinvd
	invlpg [rdi]
	invpcid rdi, [rsi]
	prefetchnta [rdi]
	prefetcht0 [rdi]
	prefetcht1 [rdi]
	prefetcht2 [rdi]
	prefetchw [rdi]
	wrmsr
	xsetbv
	xsave [rdi]
	xsave64 [rdi]
	xsaveopt [rdi]
	xsaveopt64 [rdi]
	xsavec [rdi]
	xsavec64 [rdi]
	xsaves [rdi]
	xsaves64 [rdi]
	xrstor [rdi]
	xrstor64 [rdi]
	xrstors [rdi]
	xrstors64 [rdi]
	fxsave [rdi]
	fxsave64 [rdi]
	fxrstor [rdi]
	fxrstor64 [rdi]
	movnti [rdi], rsi
	out dx, al
	ret
f_in:
	in al, dx
	ret
f_crc32:
	crc32 rax, rdi
	ret
f_bt:
	bt rdi, rsi
	ret
'

echo "=== 4. x86_64 Negative Contract Models (must catch violations) ==="

expect_violated x64_neg_rdmsr_rdx sysv_x64 'unpermitted register clobber.*rdx' '
contract f
	inputs rcx
	clobbers rax
	stack_max 0
	stack_net 0
end
f:
	rdmsr
	ret
'

expect_violated x64_neg_rdtsc_rdx sysv_x64 'unpermitted register clobber.*rdx' '
contract f
	clobbers rax
	stack_max 0
	stack_net 0
end
f:
	rdtsc
	ret
'

expect_violated x64_neg_rdpmc_rdx sysv_x64 'unpermitted register clobber.*rdx' '
contract f
	inputs rcx
	clobbers rax
	stack_max 0
	stack_net 0
end
f:
	rdpmc
	ret
'

expect_violated x64_neg_rdtscp_rcx sysv_x64 'unpermitted register clobber.*rcx' '
contract f
	clobbers rax, rdx
	stack_max 0
	stack_net 0
end
f:
	rdtscp
	ret
'

expect_violated x64_neg_cmpxchg_rax sysv_x64 'unpermitted register clobber.*rax' '
contract f
	inputs rdi, rsi, rax
	clobbers flags
	stack_max 0
	stack_net 0
end
f:
	lock cmpxchg [rdi], rsi
	ret
'

expect_violated x64_neg_cmpxchg_dst sysv_x64 'unpermitted register clobber.*rbx' '
contract f
	inputs rbx, rsi, rax
	clobbers rax, flags
	stack_max 0
	stack_net 0
end
f:
	cmpxchg rbx, rsi
	ret
'

expect_violated x64_neg_cmpxchg8b_rdx sysv_x64 'unpermitted register clobber.*rdx' '
contract f
	inputs rdi, rax, rdx, rbx, rcx
	clobbers rax, flags
	stack_max 0
	stack_net 0
end
f:
	lock cmpxchg8b [rdi]
	ret
'

expect_violated x64_neg_cmpxchg16b_rdx sysv_x64 'unpermitted register clobber.*rdx' '
contract f
	inputs rdi, rax, rdx, rbx, rcx
	clobbers rax, flags
	stack_max 0
	stack_net 0
end
f:
	lock cmpxchg16b [rdi]
	ret
'

expect_violated x64_neg_xadd_mem_o1 sysv_x64 'unpermitted register clobber.*rbx' '
contract f
	inputs rdi, rbx
	clobbers flags
	stack_max 0
	stack_net 0
end
f:
	lock xadd [rdi], rbx
	ret
'

expect_violated x64_neg_xadd_reg_o1 sysv_x64 'unpermitted register clobber.*rbx' '
contract f
	inputs rdi, rbx
	clobbers rdi, flags
	stack_max 0
	stack_net 0
end
f:
	xadd rdi, rbx
	ret
'

expect_violated x64_neg_bt_flg sysv_x64 'unpermitted flags clobber' '
contract f
	inputs rdi, rsi
	clobbers none
	stack_max 0
	stack_net 0
end
f:
	bt rdi, rsi
	ret
'

echo ""
echo "test_check_hw_models: $PASS passed, $FAIL failed"
test "$FAIL" -eq 0
