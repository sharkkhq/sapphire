#!/usr/bin/env bash
# Regression suite for Milestone 3: contract engine soundness (closing S1-S11 false negatives)
# and advise/pin-clobber/lint correctness.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SH="${SAPPHIRE:-./sapphire}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_audit_m3.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

expect_check_fail() {
	local target="$1" desc="$2" code="$3"
	printf '%s\n' "$code" > "$TMP/probe.asm"
	set +e
	local out
	out="$("$SH" check --target "$target" --contracts "$TMP/probe.asm" 2>&1)"
	local rc=$?
	set -e
	if [ "$rc" -eq 0 ]; then
		echo "FAIL [$desc] ($target): unsoundly passed check --contracts!" >&2
		printf '%s\n' "$out" >&2
		exit 1
	fi
}

echo "=== M3.1: x86-64 loop/jrcxz, XR_ZMM, implicit clobbers, stack slots, ret imm, tail stack_net, unspec op0, EOF ==="
expect_check_fail sysv_x64 "loop unvisited target" 'contract f
	inputs rcx
	outputs none
	clobbers flags
	stack_max 0
	stack_net 0
end
f:
	loop .evil
	ret
.evil:
	mov rbx, 1
	ret'

expect_check_fail sysv_x64 "jrcxz unvisited target" 'contract f
	inputs rcx
	outputs none
	clobbers flags
	stack_max 0
	stack_net 0
end
f:
	jrcxz .evil
	ret
.evil:
	mov rbx, 1
	ret'

expect_check_fail win64_x64 "zmm6 clobber" 'contract f
	inputs none
	outputs none
	clobbers none
	stack_max 0
	stack_net 0
end
f:
	vmovdqu64 zmm6, zmm0
	ret'

expect_check_fail sysv_x64 "cqo clobbers rdx" 'contract f
	inputs rax
	outputs none
	clobbers rax, flags
	stack_max 0
	stack_net 0
end
f:
	cqo
	ret'

expect_check_fail sysv_x64 "rep movsq clobbers rcx/rsi/rdi" 'contract f
	inputs none
	outputs none
	clobbers flags
	stack_max 0
	stack_net 0
end
f:
	rep movsq
	ret'

expect_check_fail sysv_x64 "1-op imul clobbers rax/rdx" 'contract f
	inputs rax, rbx
	outputs none
	clobbers rbx, flags
	stack_max 0
	stack_net 0
end
f:
	imul rbx
	ret'

expect_check_fail sysv_x64 "leave clobbers rbp & dynsp" 'contract f
	inputs none
	outputs none
	clobbers flags
	stack_max 0
	stack_net 0
end
f:
	leave
	ret'

expect_check_fail sysv_x64 "partial dword slot corruption" 'contract f
	inputs none
	outputs none
	clobbers rax, flags
	stack_max 16
	stack_net 0
end
f:
	push r15
	mov r15, 1
	mov dword [rsp + 4], 0
	pop r15
	ret'

expect_check_fail sysv_x64 "stale slot below sp across call" 'contract callee
	inputs none
	outputs none
	clobbers none
	stack_max 0
	stack_net 0
end
callee:
	ret
contract f
	inputs none
	outputs none
	clobbers flags
	stack_max 32
	stack_net 0
end
f:
	sub rsp, 8
	mov [rsp], rbx
	mov rbx, 1
	add rsp, 8
	call callee
	sub rsp, 8
	mov rbx, [rsp]
	add rsp, 8
	ret'

expect_check_fail sysv_x64 "ret imm16 stack_net" 'contract f
	inputs none
	outputs none
	clobbers none
	stack_max 0
	stack_net 0
end
f:
	ret 16'

expect_check_fail sysv_x64 "push ax 2-byte delta" 'contract f
	inputs none
	outputs none
	clobbers flags
	stack_max 16
	stack_net 0
end
f:
	push ax
	add rsp, 8
	ret'

expect_check_fail sysv_x64 "tail call stack_net mismatch" 'contract cal
	inputs none
	outputs none
	clobbers none
	stack_max 0
	stack_net -8
end
cal:
	ret 8
contract f
	inputs none
	outputs none
	clobbers none
	stack_max 0
	stack_net 0
end
f:
	jmp cal'

expect_check_fail sysv_x64 "unspec op0 read" 'contract cal
	inputs none
	outputs none
	clobbers rax
	stack_max 0
	stack_net 0
end
cal:
	mov rax, 0
	ret
contract f
	inputs none
	outputs none
	clobbers rax, flags
	stack_max 16
	stack_net 0
end
f:
	call cal
	add rax, 1
	ret'

expect_check_fail sysv_x64 "EOF fallthrough" 'contract f
	inputs rdi
	outputs none
	clobbers flags
	stack_max 0
	stack_net 0
end
f:
	test rdi, rdi
	jz .done
	mov r15, 12345
	jmp .fall
.done:
	ret
.fall:
	nop'

echo "  PASS: all 14 x86-64/win64 soundness probes caught"

echo "=== M3.2: AArch64 writeback, ldpsw SP, fccmp/ngcs, d8/q8 slot, str q0 overlap, tail stack_net, unspec reads ==="
expect_check_fail aapcs64 "ldrsb post-index clobbers x28" 'contract f
	inputs x28
	outputs x0
	clobbers x0
	stack_max 0
	stack_net 0
end
f:
	ldrsb x0, [x28], #1
	ret'

expect_check_fail aapcs64 "ldpsw post-index SP update" 'contract f
	inputs none
	outputs x0, x1
	clobbers x0, x1
	stack_max 0
	stack_net 0
end
f:
	ldpsw x0, x1, [sp], #16
	ret'

expect_check_fail aapcs64 "ngcs clobbers flags" 'contract f
	inputs x1
	outputs x0
	clobbers x0
	stack_max 0
	stack_net 0
end
f:
	ngcs x0, x1
	ret'

expect_check_fail aapcs64 "d8 spill / q8 restore mismatch" 'contract f
	inputs none
	outputs none
	clobbers none
	stack_max 16
	stack_net 0
end
f:
	sub sp, sp, #16
	str d8, [sp]
	fadd d8, d8, d0
	ldr q8, [sp]
	add sp, sp, #16
	ret'

expect_check_fail aapcs64 "str q0 overlaps x20 at sp+8" 'contract f
	inputs none
	outputs none
	clobbers x0
	stack_max 16
	stack_net 0
end
f:
	sub sp, sp, #16
	stp x19, x20, [sp]
	mov x20, #1
	str q0, [sp]
	ldp x19, x20, [sp]
	add sp, sp, #16
	ret'

expect_check_fail aapcs64 "stnp invalidates saved slot" 'contract f
	inputs none
	outputs none
	clobbers none
	stack_max 16
	stack_net 0
end
f:
	sub sp, sp, #16
	stp x19, x20, [sp]
	mov x19, #1
	stnp xzr, xzr, [sp]
	ldp x19, x20, [sp]
	add sp, sp, #16
	ret'

echo "  PASS: all 6 AArch64 soundness probes caught"

echo "=== M3.3: pin-clobber LSE atomics (a64) & cpuid/leave (x64) ==="
expect_check_fail aapcs64 "LSE swp clobbers pinned x28" 'pin rt @ aapcs64:x28
f:
	swp x0, x28, [x1]
	ret'

expect_check_fail aapcs64 "LSE ldadd clobbers pinned x28" 'pin rt @ aapcs64:x28
f:
	ldadd x0, x28, [x1]
	ret'

expect_check_fail sysv_x64 "cpuid clobbers pinned rbx" 'pin pr @ sysv_x64:rbx
f:
	cpuid
	ret'

expect_check_fail sysv_x64 "leave clobbers pinned rbp" 'pin pr @ sysv_x64:rbp
f:
	leave
	ret'

echo "  PASS: all 4 pin-clobber probes caught"

echo "=== M3.4: adversarial soundness regressions (noreturn terminal, push rsp, a64 str [sp, Xm]) ==="
expect_check_fail sysv_x64 "noreturn terminal syscall clobbers rcx,r11,flags" 'contract evil_sys
	clobbers rax
	noreturn
end
evil_sys:
	syscall'

expect_check_fail sysv_x64 "noreturn call to noreturn callee propagates clobbers" 'contract evil_callee
	clobbers rax, rbx, rcx, r11, flags
	noreturn
end
evil_callee:
	mov rbx, 1
	syscall

contract evil_caller
	clobbers rax
	noreturn
end
evil_caller:
	call evil_callee'

expect_check_fail darwin_a64 "darwin_a64 noreturn terminal svc 0x80 clobbers flags" 'contract f
	inputs x0
	clobbers x0, x16
	noreturn
end
f:
	mov x16, #1
	svc #0x80'

expect_check_fail sysv_x64 "push rsp invalidates full 8-byte slot" 'contract evil_push_rsp
	clobbers rax, flags
	stack_max 16
	stack_net 0
end
evil_push_rsp:
	mov [rsp - 4], rbx
	push rsp
	mov ebx, 123
	mov rbx, [rsp + 4]
	add rsp, 8
	ret'

expect_check_fail aapcs64 "AArch64 str [sp, Xm] invalidates saved slots" 'contract f
	inputs x0, x1
	clobbers x0
	stack_max 32
	stack_net 0
end
f:
	sub sp, sp, #32
	str x19, [sp, #0]
	str x0, [sp, x1]
	mov x19, #42
	ldr x19, [sp, #0]
	add sp, sp, #32
	ret'

echo "  PASS: all 5 adversarial soundness probes caught"
echo "ALL M3 SOUNDNESS REGRESSION TESTS PASSED!"
