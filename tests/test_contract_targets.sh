#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SAPPHIRE=${SAPPHIRE:-$ROOT/sapphire}
STAGE=$(mktemp -d "${TMPDIR:-/tmp}/sapphire-contract-targets.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT

cat >"$STAGE/targets.asm" <<'ASM'
contract target
	inputs rdi
	outputs rax
	clobbers rcx
	stack_max 0
	stack_net 0
end
contract other
	inputs rdi
	outputs rax
	clobbers rdx
	stack_max 0
	stack_net 0
end
contract known_call
	inputs rdi
	outputs rax
	clobbers r10, r11, rcx
	stack_max 8
	stack_net 0
end
contract known_tail
	inputs rdi
	outputs rax
	clobbers r10, r11, rcx
	stack_max 0
	stack_net 0
end
contract known_bad
	inputs rdi
	outputs rax
	clobbers r11
	stack_max 8
	stack_net 0
end
contract known_missing
	outputs rax
	clobbers r11, rcx
	stack_max 8
	stack_net 0
end
contract known_join
	inputs rdi, rsi
	outputs rax
	clobbers r10, r11, rcx, flags
	stack_max 8
	stack_net 0
end
contract known_join_bad
	inputs rdi, rsi
	outputs rax
	clobbers r11, rcx, flags
	stack_max 8
	stack_net 0
end
contract known_join_tail
	inputs rdi, rsi
	outputs rax
	clobbers r11, rcx, flags
	stack_max 0
	stack_net 0
end
contract known_join_tail_bad
	inputs rdi, rsi
	outputs rax
	clobbers r11, rcx, flags
	stack_max 0
	stack_net 0
end
contract overwritten_tail
	inputs rdi, rsi
	outputs rax
	clobbers r11
	stack_max 0
	stack_net 0
end
contract overwritten
	inputs rdi, rsi
	outputs rax
	clobbers r11, rcx
	stack_max 8
	stack_net 0
end
contract partial
	inputs rdi
	outputs rax
	clobbers r11, rcx
	stack_max 8
	stack_net 0
end
contract clobbered
	inputs rdi
	outputs rax
	clobbers r11, rcx
	stack_max 8
	stack_net 0
end
contract null_target
	inputs rdi
	outputs rax
	clobbers r11
	stack_max 8
	stack_net 0
end
contract local_target
	inputs rdi
	outputs rax
	clobbers r11
	stack_max 0
	stack_net 0
end
contract known_uncontracted
	inputs rdi
	outputs rax
	clobbers r11
	stack_max 8
	stack_net 0
end
contract annotated
	inputs rdi, rsi
	outputs rax
	clobbers rcx
	stack_max 8
	stack_net 0
end
region text, exec
known_call:
	lea r11, [rel target]
	mov r10, r11
	mov r10, r10
	mov r11, 0
	call r10
	ret
known_tail:
	lea r11, [rel target]
	mov r10, r11
	jmp r10
known_bad:
	lea r11, [rel target]
	call r11
	ret
known_missing:
	lea r11, [rel target]
	call r11
	ret
known_join:
	test rsi, rsi
	jz .one
	lea r11, [rel target]
	jmp .join
.one:
	lea r11, [rel target]
.join:
	mov r10, r11
	call r10
	ret
known_join_bad:
	test rsi, rsi
	jz .one
	lea r11, [rel target]
	jmp .join
.one:
	lea r11, [rel other]
.join:
	call r11
	ret
known_join_tail:
	test rsi, rsi
	jz .one
	lea r11, [rel target]
	jmp .join
.one:
	lea r11, [rel target]
.join:
	jmp r11
known_join_tail_bad:
	test rsi, rsi
	jz .one
	lea r11, [rel target]
	jmp .join
.one:
	lea r11, [rel other]
.join:
	jmp r11
overwritten_tail:
	lea r11, [rel target]
	mov r11, rsi
	jmp r11
overwritten:
	lea r11, [rel target]
	mov r11, rsi
	call r11
	ret
partial:
	lea r11, [rel target]
	mov r11d, r11d
	call r11
	ret
clobbered:
	lea rcx, [rel target]
	call target
	call rcx
	ret
null_target:
	lea r11, [rel target]
	xor r11, r11
	call r11
	ret
local_target:
	lea r11, [rel .inside]
	jmp r11
	mov rax, 0
.inside:
	mov rax, rdi
	ret
known_uncontracted:
	lea r11, [rel uncontracted]
	call r11
	ret
annotated:
	call rsi // advise:contract target
	ret
target:
	mov rax, rdi
	ret
other:
	mov rax, rdi
	ret
uncontracted:
	ret
end
ASM

expect() {
	local name=$1 status=$2 reason=${3:-} output="$STAGE/$1.out"
	local result=0
	"$SAPPHIRE" check -t sysv_x64 --emit obj --contracts --only "$name" "$STAGE/targets.asm" >"$output" 2>&1 || result=$?
	if ! grep -Eq "\[$status *\].*$name" "$output"; then
		cat "$output" >&2
		echo "FAIL: $name expected $status (exit $result)" >&2
		exit 1
	fi
	if [[ -n "$reason" ]] && ! grep -Fq "$reason" "$output"; then
		cat "$output" >&2
		echo "FAIL: $name expected $reason" >&2
		exit 1
	fi
	if [[ "$status" == PROVEN && $result -ne 0 || "$status" != PROVEN && $result -ne 1 ]]; then
		cat "$output" >&2
		exit 1
	fi
}

expect known_call PROVEN
expect known_tail PROVEN
expect known_bad VIOLATED 'rcx'
expect known_missing VIOLATED 'input'
expect known_join PROVEN
expect known_join_bad UNPROVEN 'indirect control transfer'
expect known_join_tail PROVEN
expect known_join_tail_bad UNPROVEN 'indirect control transfer'
expect overwritten_tail UNPROVEN 'indirect control transfer'
expect overwritten UNPROVEN 'indirect control transfer'
expect partial UNPROVEN 'indirect control transfer'
expect clobbered UNPROVEN 'indirect control transfer'
expect null_target UNPROVEN 'indirect control transfer'
expect local_target PROVEN
expect known_uncontracted UNPROVEN 'uncontracted'
expect annotated PROVEN

# Every implicit or secondary destination kills a previously known address.
while IFS='|' read -r reg insn; do
	cat >"$STAGE/targets.asm" <<ASM
contract target
	stack_net 0
end
contract changed
	inputs rdi, rdx
	clobbers abi.volatile, rbp, flags
	stack_net 0
end
region text, exec
changed:
	lea $reg, [rel target]
	$insn
	call $reg
	ret
target:
	ret
end
ASM
	expect changed UNPROVEN
done <<'CASES'
r11|mulx r10, r11, rdi
rax|lahf
rax|xlatb
rdx|rdpkru
rdx|rdpru
rdi|insb
rsi|outsb
rcx|rep insd
rbp|enter 0, 0
CASES
cat >"$STAGE/foreign.asm" <<'ASM'
module_version 1, 0, 0
contract foreign
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
region text, exec
foreign:
	mov rax, rcx
	ret
end
ASM

cat >"$STAGE/bridge.asm" <<'ASM'
org 0 // advise:abi win64_x64
import "foreign.asm" as api // advise:abi win64_x64
emit api.text
contract bridge
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end
bridge:
	mov rcx, rdi
	lea r11, [rel api.foreign]
	jmp shared
	ret
shared:
	sub rsp, 40
	call r11
	add rsp, 40
	ret
ASM

check=("$SAPPHIRE" check -t sysv_x64 --profile fast)
"${check[@]}" --failures-only "$STAGE/bridge.asm" | tee "$STAGE/good.out"
grep -q '2 proven, 0 violated, 0 unproven, 0 findings' "$STAGE/good.out"
reject() {
	local edit=$1 reason=$2
	sed "$edit" "$STAGE/bridge.asm" >"$STAGE/bad.asm"
	if "${check[@]}" "$STAGE/bad.asm" >"$STAGE/bad.out" 2>&1 || ! grep -Fq "$reason" "$STAGE/bad.out"; then
		cat "$STAGE/bad.out" >&2
		echo "FAIL: $edit expected $reason" >&2
		exit 1
	fi
}
reject 's/mov rcx, rdi/mov rdx, rdi/' 'unavailable contract input'
reject 's/mov rcx, rdi/mov rcx, rsi/' 'unavailable contract input'
reject 's/rsp, 40/rsp, 8/g' 'win64-missing-shadow-space'
reject 's/rsp, 40/rsp, 32/g' 'call-stack-unaligned'
reject 's/jmp shared/jmp r11/' 'shadow space'
reject 's/mov rcx, rdi/mov [rsp - 8], rdi\n\tmov rcx, rdi/' 'red-zone-violation'
reject 's/sub rsp, 40/sub rsp, 4104/;s/add rsp, 40/add rsp, 4104/' 'win64-stack-probe-missing'
reject 's/win64_x64/aapcs64/' 'matching target architecture'
reject 's/win64_x64/win32_x86/' 'matching target architecture'
reject 's/abi win64_x64/abi/' 'expected a concrete contract ABI'
reject 's/call r11/call api.foreign/;s/rsp, 40/rsp, 8/g' 'win64-missing-shadow-space'

# Vary home space independently of alignment and compare with the ABI model.
python3 - "$SAPPHIRE" "$STAGE" <<'PY'
import json, pathlib, struct, subprocess, sys

compiler, stage = sys.argv[1], pathlib.Path(sys.argv[2])
source = (stage / 'bridge.asm').read_text()
for depth in (8, 16, 24, 32, 40, 48, 56, 72):
    path = stage / 'variant.asm'
    path.write_text(source.replace('rsp, 40', f'rsp, {depth}'))
    run = subprocess.run([compiler, 'check', '--profile', 'fast', '-t', 'sysv_x64', '--json', path],
                         stdout=subprocess.PIPE, text=True)
    expected = set()
    if depth < 32:
        expected.add('win64-missing-shadow-space')
    if depth % 16 != 8:
        expected.add('call-stack-unaligned')
    actual = {f['rule'] for f in json.loads(run.stdout)['findings']}
    assert actual == expected and run.returncode == bool(expected), (depth, actual)

# Compare the emitted Defogger contract masks with both native profiles.
def build(name, target):
    out = stage / name
    subprocess.run([compiler, 'build', '-t', target, '--debug', stage / (name + '.asm'), '-o', out], check=True)
    data = (stage / (name + '.defogger')).read_bytes()
    count, = struct.unpack_from('<I', data, 12)
    tables = struct.iter_unpack('<IIQQII', data[80:80 + count * 32])
    _, _, start, size, rows, stride = next(t for t in tables if t[0] == 8)
    assert stride == 96 and size == stride * rows
    return [struct.unpack_from('<6Q', data, start + i * stride + 24) for i in range(rows)]

mixed = build('bridge', 'sysv_x64')
assert mixed[0] == build('foreign', 'win64_x64')[0]
assert mixed[1] == build('foreign', 'sysv_x64')[0]
assert mixed[0] != mixed[1]
PY

# In the reverse direction a SysV callee may destroy Win64 nonvolatiles.
cat >"$STAGE/reverse.asm" <<'ASM'
contract native
	clobbers abi.volatile, flags
	stack_net 0
end
native:
	ret
contract callback_body // advise:abi win64_x64
	clobbers abi.volatile, flags
	stack_net 0
end
callback_body:
	frame align 16
		call native
	end
	ret
ASM
if "${check[@]}" "$STAGE/reverse.asm" >"$STAGE/reverse.out"; then
	echo 'FAIL: Win64 caller did not preserve SysV volatile registers' >&2
	exit 1
fi
grep -Eq 'VIOLATED.*callback_body.*rsi.*rdi.*xmm6.*xmm15' "$STAGE/reverse.out"
sed 's/frame align/frame save rdi, rsi, xmm6..xmm15, align/' "$STAGE/reverse.asm" >"$STAGE/saved.asm"
"${check[@]}" --failures-only "$STAGE/saved.asm"

"${check[@]}" -D SAP_WINDOWS_X64 --failures-only "$ROOT/src/sapphire.asm"
printf 'contract targets: OK\n'
