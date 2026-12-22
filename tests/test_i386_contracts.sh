#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SAPPHIRE=${SAPPHIRE:-$ROOT/sapphire}
TMP=$(mktemp -d /tmp/opencode/i386-contracts.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

check_has() {
	local out=$1 needle=$2
	grep -Fq "$needle" "$out"
}

cat >"$TMP/valid.asm" <<'ASM'
bits 32
contract preserve
	outputs eax
	stack_args 4
	stack_net 0
end
preserve:
	push ebx
	mov eax, [esp + 8]
	pop ebx
	ret
ASM

"$SAPPHIRE" check -t sysv_x86 --contracts "$TMP/valid.asm" >"$TMP/valid.out"
check_has "$TMP/valid.out" '[PROVEN  ]'

cat >"$TMP/bad_bounds.asm" <<'ASM'
bits 32
contract bad_bounds
	stack_args 4
	stack_net 0
end
bad_bounds:
	mov eax, [esp + 12]
	ret
ASM

"$SAPPHIRE" check -t sysv_x86 --contracts "$TMP/bad_bounds.asm" >"$TMP/bad_bounds.out" 2>&1 || true
if check_has "$TMP/bad_bounds.out" '[PROVEN  ]'; then
	echo "FAIL: out-of-range stack_args access was proven" >&2
	exit 1
fi

cat >"$TMP/bad_pop.asm" <<'ASM'
bits 32
contract bad_pop
	stack_args 0
	stack_net 0
end
bad_pop:
	push eax
	pop ebx
	ret
ASM

"$SAPPHIRE" check -t sysv_x86 --contracts "$TMP/bad_pop.asm" >"$TMP/bad_pop.out" 2>&1 || true
if check_has "$TMP/bad_pop.out" '[PROVEN  ]'; then
	echo "FAIL: push eax; pop ebx was proven" >&2
	exit 1
fi

cat >"$TMP/preserve.asm" <<'ASM'
bits 32
contract bad_preserve
	stack_args 0
	stack_net 0
end
bad_preserve:
	add ebx, 1
	ret
ASM

"$SAPPHIRE" check -t sysv_x86 --contracts "$TMP/preserve.asm" >"$TMP/preserve.out" 2>&1 || true
if check_has "$TMP/preserve.out" '[PROVEN  ]'; then
	echo "FAIL: callee-saved ebx corruption was proven" >&2
	exit 1
fi
if ! check_has "$TMP/preserve.out" 'callee-saved GP register is not preserved'; then
	echo "FAIL: preservation error was not classified distinctly" >&2
	exit 1
fi

cat >"$TMP/ret_write.asm" <<'ASM'
bits 32
contract ret_write
	stack_args 0
	stack_net 0
end
ret_write:
	mov [esp], eax
	ret
ASM

"$SAPPHIRE" check -t sysv_x86 --contracts "$TMP/ret_write.asm" >"$TMP/ret_write.out" 2>&1 || true
if check_has "$TMP/ret_write.out" '[PROVEN  ]'; then
	echo "FAIL: return-address overwrite was proven" >&2
	exit 1
fi

cat >"$TMP/slot_overlap.asm" <<'ASM'
bits 32
contract slot_overlap
	stack_args 0
	stack_net 0
end
slot_overlap:
	push ebx
	mov word [esp + 1], ax
	pop ebx
	ret
ASM

"$SAPPHIRE" check -t sysv_x86 --contracts "$TMP/slot_overlap.asm" >"$TMP/slot_overlap.out" 2>&1 || true
if check_has "$TMP/slot_overlap.out" '[PROVEN  ]'; then
	echo "FAIL: partial saved-slot overwrite was proven" >&2
	exit 1
fi

cat >"$TMP/iat_check.asm" <<'ASM'
bits 32
dll_import kernel32, "KERNEL32.dll"
	Sleep, stdcall 4
end
contract use_iat
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 4
	stack_net 0
end
region text, exec, align=16
use_iat:
	push 1
	call [iat_Sleep]
	ret
end
ASM

"$SAPPHIRE" check -t win32_x86 --contracts --check-unemitted "$TMP/iat_check.asm" >"$TMP/iat.out"
check_has "$TMP/iat.out" '[PROVEN  ]'

cat >"$TMP/iat_obj.asm" <<'ASM'
bits 32
dll_import kernel32, "KERNEL32.dll"
	Sleep, stdcall 4
end
region text, exec, align=16
export use_iat, function
use_iat:
	push 1
	call [iat_Sleep]
	ret
end
ASM

"$SAPPHIRE" build -t win32_x86 --emit obj "$TMP/iat_obj.asm" -o "$TMP/iat.obj"

echo "PASS: i386 contract stack and preservation checks"
