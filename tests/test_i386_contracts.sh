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


# Explicit internal calling convention: private helper may return PC in ebx
# with stack_args 0; deviations still require declared outputs/clobbers.
cat >"$TMP/internal.asm" <<'ASM'
bits 32
contract pc_thunk
	internal
	stack_args 0
	outputs ebx
	stack_max 0
	stack_net 0
end
region text, exec
pc_thunk:
	mov ebx, dword [esp]
	ret
end
ASM
for tgt in sysv_x86 win32_x86; do
	"$SAPPHIRE" check --contracts --emit obj -t "$tgt" "$TMP/internal.asm" >"$TMP/internal_${tgt}.out"
	check_has "$TMP/internal_${tgt}.out" '[PROVEN  ]'
done

# A declared clobber override is also accepted for an internal helper.
cat >"$TMP/internal_clobber.asm" <<'ASM'
bits 32
contract pc_clobber
	internal
	stack_args 0
	clobbers ebx
	stack_max 0
	stack_net 0
end
region text, exec
pc_clobber:
	mov ebx, dword [esp]
	ret
end
ASM
"$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/internal_clobber.asm" >"$TMP/internal_clobber.out"
check_has "$TMP/internal_clobber.out" '[PROVEN  ]'

# Existing private helpers that omit stack_args remain internal by default.
cat >"$TMP/legacy_internal.asm" <<'ASM'
bits 32
contract legacy_thunk
	outputs ebx
	stack_max 0
	stack_net 0
end
region text, exec
legacy_thunk:
	mov ebx, dword [esp]
	ret
end
ASM
"$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/legacy_internal.asm" >"$TMP/legacy_internal.out"
check_has "$TMP/legacy_internal.out" '[PROVEN  ]'

# Internal never makes an undeclared callee-saved clobber valid.
cat >"$TMP/internal_undeclared.asm" <<'ASM'
bits 32
contract undeclared_thunk
	internal
	stack_args 0
	stack_max 0
	stack_net 0
end
region text, exec
undeclared_thunk:
	mov ebx, dword [esp]
	ret
end
ASM
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/internal_undeclared.asm" >"$TMP/internal_undeclared.out" 2>&1; then
	echo "FAIL: internal helper with undeclared ebx clobber was proven" >&2
	exit 1
fi
check_has "$TMP/internal_undeclared.out" 'unpermitted register clobber (ebx)'

# Internal never relaxes an exported C boundary: direct export or exported alias.
cat >"$TMP/internal_export.asm" <<'ASM'
bits 32
contract helper
	internal
	stack_args 0
	outputs ebx
	stack_max 0
	stack_net 0
end
export helper, function
region text, exec
helper:
	mov ebx, dword [esp]
	ret
end
ASM
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/internal_export.asm" >"$TMP/internal_export.out" 2>&1; then
	echo "FAIL: internal relaxed a directly exported C boundary" >&2
	exit 1
fi
check_has "$TMP/internal_export.out" 'callee-saved GP register is not preserved'

cat >"$TMP/internal_alias.asm" <<'ASM'
bits 32
contract helper
	internal
	stack_args 0
	outputs ebx
	stack_max 0
	stack_net 0
end
export public_alias, function
alias public_alias = helper
region text, exec
helper:
	mov ebx, dword [esp]
	ret
end
ASM
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/internal_alias.asm" >"$TMP/internal_alias.out" 2>&1; then
	echo "FAIL: internal relaxed an exported alias C boundary" >&2
	exit 1
fi
check_has "$TMP/internal_alias.out" 'callee-saved GP register is not preserved'

# Internal never relaxes a selected export wrapped by `sapphire export`.
cat >"$TMP/internal_selected.asm" <<'ASM'
bits 32
contract helper
	internal
	stack_args 0
	outputs ebx
	stack_max 0
	stack_net 0
end
region text, exec
helper:
	mov ebx, dword [esp]
	ret
end
ASM
if "$SAPPHIRE" export -t sysv_x86 --allow-non-c-abi "$TMP/internal_selected.asm::helper" \
	--emit-asm "$TMP/internal_selected_wrap.asm" -o "$TMP/internal_selected.o" 2>"$TMP/internal_sel.err"; then
	echo "FAIL: internal relaxed a selected export C boundary" >&2
	exit 1
fi
check_has "$TMP/internal_sel.err" 'callee-saved GP register is not preserved'
test ! -e "$TMP/internal_selected_wrap.asm"
test ! -e "$TMP/internal_selected.o"

# Internal skips C argument cleanup, but stack_net still must match the body.
cat >"$TMP/internal_cleanup.asm" <<'ASM'
bits 32
contract custom_cleanup
	internal
	stack_args 0
	outputs eax
	stack_max 0
	stack_net -4
end
region text, exec
custom_cleanup:
	mov eax, 1
	ret 4
end
ASM
"$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/internal_cleanup.asm" >"$TMP/internal_cleanup.out"
check_has "$TMP/internal_cleanup.out" '[PROVEN  ]'
sed '/internal/d' "$TMP/internal_cleanup.asm" >"$TMP/c_cleanup.asm"
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/c_cleanup.asm" >"$TMP/c_cleanup.out" 2>&1; then
	echo "FAIL: C boundary accepted mismatched sret cleanup" >&2
	exit 1
fi
check_has "$TMP/c_cleanup.out" 'stack_net violates i386 C argument cleanup'
sed '/stack_net/d' "$TMP/internal_cleanup.asm" >"$TMP/internal_nonet.asm"
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/internal_nonet.asm" >"$TMP/internal_nonet.out" 2>&1; then
	echo "FAIL: internal ret 4 without stack_net was proven" >&2
	exit 1
fi
check_has "$TMP/internal_nonet.out" 'net stack displacement -4 != expected 0'

# Ordinary i386 PIC idiom: call-to-next-label then pop consumes the pushed
# return address without unbalancing the stack or losing EBX preservation.
cat >"$TMP/call_next.asm" <<'ASM'
bits 32
contract probe_inline
	stack_args 0
	outputs eax
	clobbers flags
	stack_max 16
	stack_net 0
end
contract pc_inline
	internal
	stack_args 0
	outputs ebx
	stack_max 4
	stack_net 0
end
region text, exec
probe_inline:
	push ebx
	call .base
.base:
	pop ebx
	mov eax, 7
	pop ebx
	ret
pc_inline:
	call .here
.here:
	pop ebx
	ret
end
ASM
for tgt in sysv_x86 win32_x86; do
	"$SAPPHIRE" check --contracts --emit obj -t "$tgt" "$TMP/call_next.asm" >"$TMP/call_next_${tgt}.out"
	if ! check_has "$TMP/call_next_${tgt}.out" '2 proven, 0 violated, 0 unproven'; then
		cat "$TMP/call_next_${tgt}.out" >&2
		echo "FAIL: call-to-next PIC idiom was not proven on $tgt" >&2
		exit 1
	fi
done

# Soundness: a call to the next label still pushes a word and is only a
# fallthrough when no bytes intervene before the target label.
cat >"$TMP/call_next_unbalanced.asm" <<'ASM'
bits 32
contract bad_balance
	stack_args 0
	outputs eax
	stack_max 4
	stack_net 0
end
region text, exec
bad_balance:
	mov eax, 1
	call .next
.next:
	ret
end
ASM
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/call_next_unbalanced.asm" >"$TMP/call_next_unbalanced.out" 2>&1; then
	echo "FAIL: call-to-next left an unbalanced return address" >&2
	exit 1
fi
check_has "$TMP/call_next_unbalanced.out" 'net stack displacement 4 != expected 0'

cat >"$TMP/call_next_gap.asm" <<'ASM'
bits 32
contract bad_target
	internal
	stack_args 0
	outputs ebx
	stack_max 4
	stack_net 0
end
region text, exec
bad_target:
	call .target
	nop
.target:
	pop ebx
	ret
end
ASM
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/call_next_gap.asm" >"$TMP/call_next_gap.out" 2>&1; then
	echo "FAIL: non-adjacent call target was modeled as call-to-next" >&2
	exit 1
fi
check_has "$TMP/call_next_gap.out" 'net stack displacement -4 != expected 0'

# Pre-ret stack depth: call-to-next must consume its pushed word before ret;
# ret imm cleanup cannot hide a substituted return address.
cat >"$TMP/next_ret4.asm" <<'ASM'
bits 32
contract next_ret4
	stack_args 0
	outputs eax
	clobbers flags
	stack_max 4
	stack_net 0
end
region text, exec
next_ret4:
	mov eax, 0
	call .next
.next:
	ret 4
end
ASM
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/next_ret4.asm" >"$TMP/next_ret4.out" 2>&1; then
	echo "FAIL: call-to-next; ret 4 was proven with a substituted return address" >&2
	exit 1
fi
check_has "$TMP/next_ret4.out" 'ret requires the entry return address at the top of the stack'

cat >"$TMP/next_ret_net4.asm" <<'ASM'
bits 32
contract next_ret_net4
	internal
	stack_args 0
	outputs eax
	clobbers flags
	stack_max 4
	stack_net 4
end
region text, exec
next_ret_net4:
	mov eax, 0
	call .next
.next:
	ret
end
ASM
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/next_ret_net4.asm" >"$TMP/next_ret_net4.out" 2>&1; then
	echo "FAIL: call-to-next; ret was proven with stack_net 4" >&2
	exit 1
fi
check_has "$TMP/next_ret_net4.out" 'ret requires the entry return address at the top of the stack'

# Negative stack depth from pop/add must not be laundered back to zero.
cat >"$TMP/evil_pop.asm" <<'ASM'
bits 32
contract evil_pop
	stack_args 0
	outputs eax
	clobbers flags
	stack_max 4
	stack_net 0
end
region text, exec
evil_pop:
	pop eax
	push 0
	ret
end
ASM
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/evil_pop.asm" >"$TMP/evil_pop.out" 2>&1; then
	echo "FAIL: pop eax; push 0; ret was proven" >&2
	exit 1
fi
check_has "$TMP/evil_pop.out" 'stack pointer moves past the entry return address'

cat >"$TMP/evil_add.asm" <<'ASM'
bits 32
contract evil_add
	stack_args 0
	outputs eax
	clobbers flags
	stack_max 4
	stack_net 0
end
region text, exec
evil_add:
	add esp, 4
	sub esp, 4
	ret
end
ASM
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/evil_add.asm" >"$TMP/evil_add.out" 2>&1; then
	echo "FAIL: add esp, 4; sub esp, 4; ret was proven" >&2
	exit 1
fi
check_has "$TMP/evil_add.out" 'stack pointer moves past the entry return address'

# PIC push width follows each instruction's mode (SN_BITS >> 3), not AP_WORD.
cat >"$TMP/mixed_widths.asm" <<'ASM'
bits 16
contract mode16
	outputs ax
	clobbers flags
	stack_max 2
	stack_net 0
end
mode16:
	call .next16
.next16:
	pop ax
	ret
bits 32
contract mode32
	outputs eax
	clobbers flags
	stack_max 4
	stack_net 0
end
mode32:
	call .next32
.next32:
	pop eax
	ret
ASM
"$SAPPHIRE" check --contracts -t x86 "$TMP/mixed_widths.asm" >"$TMP/mixed_widths.out"
if ! check_has "$TMP/mixed_widths.out" '2 proven, 0 violated, 0 unproven'; then
	cat "$TMP/mixed_widths.out" >&2
	echo "FAIL: mixed 16/32-bit call-to-next widths were not proven" >&2
	exit 1
fi

# Positive PIC SRET: call-to-next saves/restores EBX and ret 4 cleans the
# hidden pointer within stack_args.
cat >"$TMP/pic_sret.asm" <<'ASM'
bits 32
contract pic_sret
	stack_args 4
	outputs eax
	clobbers flags
	stack_max 8
	stack_net -4
end
region text, exec
pic_sret:
	push ebx
	call .base_sret
.base_sret:
	pop ebx
	mov eax, dword [esp + 8]
	pop ebx
	ret 4
end
ASM
"$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/pic_sret.asm" >"$TMP/pic_sret.out"
check_has "$TMP/pic_sret.out" '[PROVEN  ]'

# Positive tail calls: normal and SRET stack footprints matching caller stack_args.
cat >"$TMP/tail_positive.asm" <<'ASM'
bits 32
contract tail_callee
	stack_args 4
	outputs eax
	stack_max 0
	stack_net 0
end
contract tail_wrapper
	stack_args 4
	outputs eax
	stack_max 0
	stack_net 0
end
contract sret_callee
	stack_args 4
	outputs eax
	stack_max 0
	stack_net -4
end
contract sret_wrapper
	stack_args 4
	outputs eax
	stack_max 0
	stack_net -4
end
region text, exec
tail_callee:
	mov eax, [esp + 4]
	ret
tail_wrapper:
	jmp tail_callee
sret_callee:
	mov eax, [esp + 4]
	ret 4
sret_wrapper:
	jmp sret_callee
end
ASM
"$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/tail_positive.asm" >"$TMP/tail_positive.out"
if ! check_has "$TMP/tail_positive.out" '4 proven, 0 violated, 0 unproven'; then
	cat "$TMP/tail_positive.out" >&2
	echo "FAIL: positive normal/SRET tail calls were not proven" >&2
	exit 1
fi

# Negative tail footprint: callee stack_args and cleanup must fit caller stack_args.
cat >"$TMP/tail_bad_args.asm" <<'ASM'
bits 32
contract tail_callee
	stack_args 4
	outputs eax
	stack_max 0
	stack_net 0
end
contract bad_tail_args
	stack_args 0
	outputs eax
	stack_max 0
	stack_net 0
end
region text, exec
tail_callee:
	mov eax, [esp + 4]
	ret
bad_tail_args:
	jmp tail_callee
end
ASM
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/tail_bad_args.asm" >"$TMP/tail_bad_args.out" 2>&1; then
	echo "FAIL: tail call requiring 4 stack bytes was proven with stack_args 0" >&2
	exit 1
fi
check_has "$TMP/tail_bad_args.out" 'tail call stack footprint exceeds caller stack_args'

cat >"$TMP/tail_bad_cleanup.asm" <<'ASM'
bits 32
contract clean_callee
	internal
	stack_args 0
	outputs eax
	stack_max 0
	stack_net -4
end
contract bad_tail_cleanup
	internal
	stack_args 0
	outputs eax
	stack_max 0
	stack_net -4
end
region text, exec
clean_callee:
	mov eax, 1
	ret 4
bad_tail_cleanup:
	jmp clean_callee
end
ASM
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/tail_bad_cleanup.asm" >"$TMP/tail_bad_cleanup.out" 2>&1; then
	echo "FAIL: tail callee cleanup beyond caller stack_args was proven" >&2
	exit 1
fi
check_has "$TMP/tail_bad_cleanup.out" 'tail call stack footprint exceeds caller stack_args'

cat >"$TMP/tail_bad_frame.asm" <<'ASM'
bits 32
contract tail_callee
	stack_args 4
	outputs eax
	stack_max 0
	stack_net 0
end
contract bad_tail_frame
	internal
	stack_args 4
	outputs eax
	stack_max 4
	stack_net 4
end
region text, exec
tail_callee:
	mov eax, [esp + 4]
	ret
bad_tail_frame:
	sub esp, 4
	jmp tail_callee
end
ASM
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/tail_bad_frame.asm" >"$TMP/tail_bad_frame.out" 2>&1; then
	echo "FAIL: nonempty-frame tail call was proven" >&2
	exit 1
fi
check_has "$TMP/tail_bad_frame.out" 'tail call requires an empty stack frame'

# Non-tail callee cleanup must not drive the caller stack depth negative.
cat >"$TMP/bad_call_cleanup.asm" <<'ASM'
bits 32
contract clean_callee
	internal
	stack_args 0
	outputs eax
	stack_max 0
	stack_net -4
end
contract bad_call_cleanup
	stack_args 0
	outputs eax
	clobbers flags
	stack_max 4
	stack_net 0
end
region text, exec
clean_callee:
	mov eax, 1
	ret 4
bad_call_cleanup:
	call clean_callee
	sub esp, 4
	ret
end
ASM
if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/bad_call_cleanup.asm" >"$TMP/bad_call_cleanup.out" 2>&1; then
	echo "FAIL: callee cleanup underflow was laundered back to zero" >&2
	exit 1
fi
check_has "$TMP/bad_call_cleanup.out" 'callee cleanup makes stack depth negative'

# An internal contract label adjacent to an exported label at the same emitted
# address must be treated as public in either declaration order.
for order in export_first internal_first; do
	if [ "$order" = export_first ]; then
		labels=$'public_entry:\ninternal_helper:'
	else
		labels=$'internal_helper:\npublic_entry:'
	fi
	cat >"$TMP/adj_${order}.asm" <<ASM
bits 32
contract internal_helper
	internal
	stack_args 0
	outputs ebx
	stack_max 0
	stack_net 0
end
export public_entry, function
region text, exec
${labels}
	mov ebx, dword [esp]
	ret
end
ASM
	if "$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/adj_${order}.asm" >"$TMP/adj_${order}.out" 2>&1; then
		echo "FAIL: internal label adjacent to exported label ($order) was not public" >&2
		exit 1
	fi
	check_has "$TMP/adj_${order}.out" 'callee-saved GP register is not preserved'
done

# Same offset in a different emitted region is not the same public address.
cat >"$TMP/adj_diff_region.asm" <<'ASM'
bits 32
contract priv_helper
	internal
	stack_args 0
	outputs ebx
	stack_max 0
	stack_net 0
end
contract pub_entry
	stack_args 0
	outputs eax
	stack_max 0
	stack_net 0
end
export pub_entry, function
region one, exec
priv_helper:
	mov ebx, dword [esp]
	ret
end
region two, exec
pub_entry:
	mov eax, 1
	ret
end
ASM
"$SAPPHIRE" check --contracts --emit obj -t sysv_x86 "$TMP/adj_diff_region.asm" >"$TMP/adj_diff_region.out"
if ! check_has "$TMP/adj_diff_region.out" '2 proven, 0 violated, 0 unproven'; then
	cat "$TMP/adj_diff_region.out" >&2
	echo "FAIL: same offset in a different region was treated as public" >&2
	exit 1
fi

# Misuse diagnostics.
cat >"$TMP/internal_x64.asm" <<'ASM'
contract bad_internal
	internal
	stack_net 0
end
bad_internal:
	ret
ASM
if "$SAPPHIRE" check --contracts -t sysv_x64 "$TMP/internal_x64.asm" >"$TMP/internal_x64.out" 2>&1; then
	echo "FAIL: internal contract marker accepted on sysv_x64" >&2
	exit 1
fi
check_has "$TMP/internal_x64.out" 'internal contract marker requires an i386 ABI'

cat >"$TMP/internal_callback.asm" <<'ASM'
bits 32
contract bad_callback
	internal
	callback
	stack_args 0
end
region text
bad_callback:
	ret
end
ASM
if "$SAPPHIRE" check --contracts -t sysv_x86 "$TMP/internal_callback.asm" >"$TMP/internal_callback.out" 2>&1; then
	echo "FAIL: internal callback contract was accepted" >&2
	exit 1
fi
check_has "$TMP/internal_callback.out" 'internal and callback clauses are mutually exclusive'

# A PLT relocation may use a complete callback contract on that external.
# A bare extern, an incomplete signature or an offset is still unproven.
cat >"$TMP/plt.asm" <<'ASM'
extern consume
contract consume
	callback
	stack_args 12
	outputs eax
	clobbers ecx, edx, flags
	stack_net 0
end
contract wrapper
	stack_args 0
	outputs eax
	clobbers ecx, edx, flags
	stack_net 0
end
region text, exec
wrapper:
	push 3
	push 2
	push 1
	call plt(consume)
	add esp, 12
	ret
end
ASM
check_plt() {
	"$SAPPHIRE" check --contracts --check-unemitted --emit obj -t sysv_x86 "$1" >"$TMP/plt.out" 2>&1
}
check_plt "$TMP/plt.asm"
check_has "$TMP/plt.out" '1 proven, 0 violated, 0 unproven, 0 findings'
"$SAPPHIRE" check --fmt --check-unemitted --emit obj -t sysv_x86 "$TMP/plt.asm" >"$TMP/plt.fmt"
check_has "$TMP/plt.fmt" '0 findings'
# Check-only accepts intact pre-migration files. Formatting always rewrites
# those files canonically, and must not mask a mixed-indentation defect.
sed '4,$s/^/\t/' "$TMP/plt.asm" >"$TMP/legacy.asm"
"$SAPPHIRE" check --fmt --check-unemitted --emit obj -t sysv_x86 "$TMP/legacy.asm" >"$TMP/legacy.fmt"
check_has "$TMP/legacy.fmt" '0 findings'
sed 's/^\t\tpush 3/    push 3/' "$TMP/legacy.asm" >"$TMP/mixed.asm"
"$SAPPHIRE" check --fmt --check-unemitted --emit obj -t sysv_x86 "$TMP/mixed.asm" >"$TMP/mixed.fmt" || true
check_has "$TMP/mixed.fmt" '[indent-style]'
"$SAPPHIRE" fix --fmt-only --write --emit obj -t sysv_x86 "$TMP/legacy.asm"
cmp "$TMP/plt.asm" "$TMP/legacy.asm"
for edit in 's/plt(consume)/plt(consume + 4)/' '/stack_args 12/d' '/contract consume/,/^end/d'; do
	sed "$edit" "$TMP/plt.asm" >"$TMP/unknown.asm"
	if check_plt "$TMP/unknown.asm"; then echo 'FAIL: unbound PLT effects accepted'; exit 1; fi
	check_has "$TMP/plt.out" '[UNPROVEN]'
done
sed 's/stack_args 12/stack_args 16/' "$TMP/plt.asm" >"$TMP/short.asm"
if check_plt "$TMP/short.asm"; then echo 'FAIL: missing PLT argument accepted'; exit 1; fi
check_has "$TMP/plt.out" 'caller has fewer stack argument bytes'
sed '/contract wrapper/,/^end/s/ecx, edx/ecx/' "$TMP/plt.asm" >"$TMP/clobber.asm"
if check_plt "$TMP/clobber.asm"; then echo 'FAIL: PLT clobber accepted'; exit 1; fi
check_has "$TMP/plt.out" 'unpermitted register clobber (edx)'
sed -e '/call plt/i\	push 4' -e 's/add esp, 12/add esp, 16/' "$TMP/plt.asm" >"$TMP/misaligned.asm"
for source in plt misaligned; do
	"$SAPPHIRE" advise --intent --contracts --check-unemitted --emit obj -t sysv_x86 "$TMP/$source.asm" >"$TMP/$source.intent"
done
if check_has "$TMP/plt.intent" '[call-stack-unaligned]'; then
	echo 'FAIL: properly aligned cdecl PLT call flagged' >&2
	exit 1
fi
check_has "$TMP/misaligned.intent" '[call-stack-unaligned]'

echo "PASS: i386 contract stack and preservation checks"
