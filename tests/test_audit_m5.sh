#!/usr/bin/env bash
# Regression suite for Milestone 5A: 6-ABI portable correctness (darwin_a64 sys_trap,
# win64_x64 alias/shadow, 6-ABI pin/assert_distinct, += exprs) and emitted-code optimality
# (direct if-goto, flags-safe mov r32 imm32, named-0 folding, dead-branch suppression).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SH="${SAPPHIRE:-./sapphire}"
SEED="./bootstrap/sapphire"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_audit_m5.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== M5.1: darwin_a64 sys_trap emits mov x16 + svc 0x80 & proves contract ==="
cat > "$TMP/dar_sys.asm" <<'EOF'
contract my_sys
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end
my_sys:
	do
		let code @ abi.arg0
		sys_trap 1
		ret
	end
EOF
"$SH" build --target darwin_a64 "$TMP/dar_sys.asm" -o "$TMP/dar_sys.bin"
"$SEED" build --target darwin_a64 "$TMP/dar_sys.asm" -o "$TMP/dar_sys_c.bin"
cmp "$TMP/dar_sys.bin" "$TMP/dar_sys_c.bin"
dis=$("$SH" disasm --target aarch64 "$TMP/dar_sys.bin")
echo "$dis" | grep -q "mov x16"
echo "$dis" | grep -q "svc 0x80"
out=$("$SH" check --target aapcs64,darwin_a64 --contracts "$TMP/dar_sys.asm")
printf '%s\n' "$out" | grep -q "0 violated, 0 unproven, 0 findings"
echo "  PASS: darwin_a64 sys_trap == mov x16; svc 0x80 (seed == selfhost, contracts PROVEN)"

echo "=== M5.2: win64_x64 alias-clobber & auto-32B shadow cross-arch frame check ==="
cat > "$TMP/win64_ok.asm" <<'EOF'
contract two_ret
	inputs    none
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
two_ret:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1
		r0 = 1
		r1 = 2
		ret
	end

contract takes_3
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
takes_3:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		ret
	end

contract caller // advise:ignore win64-stack-probe-missing
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 4160
	stack_net 0
end
caller:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, locals(buf: u8[4080]), align 16
			invoke two_ret
			a0 := r0
			a1 := r1
			a2 = 99
			invoke takes_3
			addr_stack @r0, frame.buf
		end
		ret
	end
EOF
out=$("$SH" check --target win64_x64,aapcs64 --contracts "$TMP/win64_ok.asm")
printf '%s\n' "$out" | grep -q "0 violated, 0 unproven, 0 findings"
"$SH" build --target win64_x64 "$TMP/win64_ok.asm" -o "$TMP/w64_sh.bin"
w64_dis=$("$SH" disasm --target x86 --bits 64 "$TMP/w64_sh.bin")
echo "$w64_dis" | grep -q "sub rsp, 0x1000"
echo "$w64_dis" | grep -q "test dword \[rsp\], 0x0"
echo "$w64_dis" | grep -q "lea rax, \[rsp + 0x20\]"
# Sub-4KiB Win64 frame (no guard-page probes) remains byte-identical with C17 bootstrap seed
sed 's/u8\[4080\]/u8[64]/' "$TMP/win64_ok.asm" > "$TMP/win64_small.asm"
"$SH" build --target win64_x64 "$TMP/win64_small.asm" -o "$TMP/w64_sm_sh.bin"
"$SEED" build --target win64_x64 "$TMP/win64_small.asm" -o "$TMP/w64_sm_c.bin"
cmp "$TMP/w64_sm_sh.bin" "$TMP/w64_sm_c.bin"
echo "  PASS: win64_x64 arg1/ret1 alias, 4080B auto-probed frame & sub-4KiB seed parity pass with 0 findings"

echo "=== M5.3: 6-ABI pin conflict caught across non-active targets ==="
cat > "$TMP/pin6.asm" <<'EOF'
pin mypin @ win64_x64:rdi, darwin_a64:x20
f:
	do
		let bad @ abi.s2
		bad = 1
		ret
	end
EOF
set +e
"$SH" build --target sysv_x64 "$TMP/pin6.asm" -o "$TMP/pin6.bin" 2>"$TMP/pin6.err"
rc=$?
set -e
[ "$rc" -ne 0 ] || { echo "FAIL: 6-ABI pin conflict was not caught from sysv_x64!" >&2; exit 1; }
echo "  PASS: 6-ABI pin conflict on win64_x64:rdi caught even under --target sysv_x64"

echo "=== M5.4: += general constant exprs, mov r32 imm32, direct if-goto, named-0, dead-jump elision ==="
cat > "$TMP/opt.asm" <<'EOF'
ZERO_C = 0
C = 10
f:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		a0 += 1 + 2
		a0 += (C + 2)
		r0 = 0
		r0 = 42
		movi @r0, 0x811c9dc5
		if a0 == ZERO_C then
			goto .done
		end
		if a0 == 1 then
			ret
		else
			r0 = 7
		end
		.done:
		ret
	end
EOF
"$SH" build --target sysv_x64 "$TMP/opt.asm" -o "$TMP/opt_x64.bin"
"$SEED" build --target sysv_x64 "$TMP/opt.asm" -o "$TMP/opt_x64_c.bin"
cmp "$TMP/opt_x64.bin" "$TMP/opt_x64_c.bin"
xdis=$("$SH" disasm --target x86 --bits 64 "$TMP/opt_x64.bin")
echo "$xdis" | grep -q "mov eax, 0x0"
echo "$xdis" | grep -q "mov eax, 0x2a"
echo "$xdis" | grep -q "mov eax, 0x811c9dc5"
echo "$xdis" | grep -q "test rdi, rdi"
if echo "$xdis" | grep -q "jmp"; then
	echo "FAIL: unexpected trampoline/dead jmp in x86-64 opt.asm:" >&2
	printf '%s\n' "$xdis" >&2
	exit 1
fi

"$SH" build --target aapcs64 "$TMP/opt.asm" -o "$TMP/opt_a64.bin"
"$SEED" build --target aapcs64 "$TMP/opt.asm" -o "$TMP/opt_a64_c.bin"
cmp "$TMP/opt_a64.bin" "$TMP/opt_a64_c.bin"
adis=$("$SH" disasm --target aarch64 "$TMP/opt_a64.bin")
echo "$adis" | grep -q "cbz x0,"
if echo "$adis" | grep -qE ":[[:space:]]+b "; then
	echo "FAIL: unexpected trampoline/dead b in AArch64 opt.asm:" >&2
	printf '%s\n' "$adis" >&2
	exit 1
fi
echo "  PASS: x86-64 & AArch64 emitted code optimal and 100% seed == selfhost byte-identical"
echo "ALL M5 REGRESSION TESTS PASSED!"
