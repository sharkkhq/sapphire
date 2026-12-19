#!/usr/bin/env bash
set -euo pipefail

SAP="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
DEFOGGER="${DEFOGGER:-./defogger}"
QEMU_A64="${QEMU_A64:-qemu-aarch64}"
TMP="$(mktemp -d /tmp/opencode/opt_inline_264.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0
ok()  { pass=$((pass + 1)); echo "  PASS: $1"; }
bad() { fail=$((fail + 1)); echo "  FAIL: $1" >&2; }

# Extract listing slice between `<label>:` and the next top-level `<sym>:` (excluding local `.foo:` labels)
extract_fn_lst() {
	local lst="$1" sym="$2"
	awk -v sym="$sym" '
		$0 ~ ("^[0-9a-fA-F]+[[:space:]]+" sym ":") { in_fn=1; print; next }
		in_fn && /^[0-9a-fA-F]+[[:space:]]+[A-Za-z_][A-Za-z0-9_.]*:/ { exit }
		in_fn { print }
	' "$lst"
}

echo "=== Issue #264: Cross-Module Tiny Leaf Function Inlining (<=8 insns, --opt max) ==="

# ---------------------------------------------------------------------------
# 1. Cross-module Sapphire library + caller (1..8-insn leaves, module consts,
#    post-inline peephole folding, alias resolution, .defogger -g sidecar)
# ---------------------------------------------------------------------------
cat > "$TMP/leaf_mod.asm" <<'EOF'
TAG_STR  = 3
TAG_MASK = 7
HDR_OFF  = 8

region text
	// 1-insn leaf
	contract leaf1_inc
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	align 4
	leaf1_inc:
		do
			let x @ abi.arg0, r @ abi.ret0
			r := x
			r += 1
			ret
		end

	// Cross-module constant expression leaf (val_is_str: (v & TAG_MASK) == TAG_STR)
	contract val_is_str
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end
	align 4
	val_is_str:
		do
			let v @ abi.arg0, r @ abi.ret0, t0 @ abi.t0
			t0 = v
			t0 &= TAG_MASK
			r = 0
			if t0 == TAG_STR then
				// keep straight-line version below; use branchless in val_is_str_bl
			end
			ret
		end

	// Branchless cross-module constant leaf (val_tag_mix: ((v & TAG_MASK) ^ TAG_STR) + HDR_OFF)
	contract val_tag_mix
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end
	align 4
	val_tag_mix:
		do
			let v @ abi.arg0, r @ abi.ret0, t0 @ abi.t0
			t0 = v
			t0 &= TAG_MASK
			t0 ^= TAG_STR
			t0 += HDR_OFF
			r := t0
			ret
		end

	// Memory-load leaf using module-scoped offset constant
	contract load_hdr
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	align 4
	load_hdr:
		do
			let p @ abi.arg0, r @ abi.ret0
			r = mem64[p + HDR_OFF]
			ret
		end

	// Exact 8-instruction straight-line leaf (boundary: MUST inline)
	contract leaf8_exact
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end
	align 4
	leaf8_exact:
		do
			let x @ abi.arg0, r @ abi.ret0, t0 @ abi.t0
			t0 = x
			t0 += 1
			t0 ^= 0x0F
			t0 += 3
			t0 ^= 0xFF
			t0 += 5
			t0 += 7
			r := t0
			ret
		end

	// 9-instruction straight-line leaf (exceeds OPT_TINY_INLINE_MAX_INSNS=8: MUST NOT inline)
	contract leaf9_too_big
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end
	align 4
	leaf9_too_big:
		do
			let x @ abi.arg0, r @ abi.ret0, t0 @ abi.t0
			t0 = x
			t0 += 1
			t0 ^= 0x0F
			t0 += 3
			t0 ^= 0xFF
			t0 += 5
			t0 += 7
			t0 ^= 0x3F
			t0 += 9
			r := t0
			ret
		end

	alias inc_alias = leaf1_inc
end
EOF

cat > "$TMP/cross_mod_main.asm" <<'EOF'
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "leaf_mod.asm" as lm

org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)

emit lm.text

// Caller with frame + locals calling cross-module leaves + alias + 8-insn boundary
contract run_inlined_suite
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
run_inlined_suite:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, sv0 @ abi.s0, sv1 @ abi.s1, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, locals(pair: u64[2]), align 16
			sv0 = a0
			// Store test values in stack local
			addr_stack @t0, frame.pair
			mem64[t0] = sv0
			a0 = sv0
			a0 += 100
			mem64[t0 + 8] = a0

			// 1. Direct cross-module 1-insn leaf
			a0 = sv0
			invoke lm.leaf1_inc
			sv1 = r0

			// 2. Alias cross-module 1-insn leaf
			a0 = sv1
			invoke lm.inc_alias
			sv1 = r0

			// 3. Cross-module constant-expression leaf
			a0 = sv1
			invoke lm.val_tag_mix
			sv1 += r0

			// 4. Cross-module memory-load leaf
			addr_stack @a0, frame.pair
			invoke lm.load_hdr
			sv1 += r0

			// 5. Boundary 8-insn leaf
			a0 = sv1
			invoke lm.leaf8_exact
			r0 := r0
		end
		ret
	end

// Caller invoking 9-insn leaf (MUST NOT inline)
contract run_too_big_caller
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
run_too_big_caller:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke lm.leaf9_too_big
		end
		ret
	end

// Entry: writes 16 bytes (2 u64 results) to stdout and exits 0
contract main
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, locals(out: u64[2]), align 16
			a0 = 41
			invoke run_inlined_suite
			addr_stack @t0, frame.out
			mem64[t0] = r0

			a0 = 41
			invoke run_too_big_caller
			addr_stack @t0, frame.out
			mem64[t0 + 8] = r0

			a0 = 1
			addr_stack @a1, frame.out
			a2 = 16
			sys_trap lsys.SYS_WRITE
			r0 = 0
		end
		ret
	end

align hex.PAGE_SIZE
text_end:
emit hex.footer
mem_end:
EOF

for tgt in sysv_x64 aapcs64; do
	for lvl in none safe max; do
		"$SAP" build --target "$tgt" --opt "$lvl" "$TMP/cross_mod_main.asm" \
			-o "$TMP/cm_${tgt}_${lvl}" -l "$TMP/cm_${tgt}_${lvl}.lst"
		chmod +x "$TMP/cm_${tgt}_${lvl}"
	done
done

# Verify call/bl eliminated in run_inlined_suite under --opt max, preserved under --opt none & safe
for tgt in sysv_x64 aapcs64; do
	call_re='[[:space:]]call[[:space:]]'
	[ "$tgt" = "aapcs64" ] && call_re='[[:space:]]bl[[:space:]]'

	if extract_fn_lst "$TMP/cm_${tgt}_max.lst" run_inlined_suite | grep -qE "$call_re"; then
		bad "$tgt: run_inlined_suite still has call/bl under --opt max"
	else
		ok "$tgt: run_inlined_suite eliminated all 5 cross-module leaf call/bl under --opt max"
	fi

	if extract_fn_lst "$TMP/cm_${tgt}_safe.lst" run_inlined_suite | grep -qE "$call_re"; then
		ok "$tgt: run_inlined_suite preserved call/bl under --opt safe"
	else
		bad "$tgt: run_inlined_suite unexpectedly inlined under --opt safe"
	fi

	if extract_fn_lst "$TMP/cm_${tgt}_none.lst" run_inlined_suite | grep -qE "$call_re"; then
		ok "$tgt: run_inlined_suite preserved call/bl under --opt none"
	else
		bad "$tgt: run_inlined_suite unexpectedly inlined under --opt none"
	fi

	if extract_fn_lst "$TMP/cm_${tgt}_max.lst" run_too_big_caller | grep -qE "$call_re"; then
		ok "$tgt: 9-insn leaf9_too_big NOT inlined under --opt max"
	else
		bad "$tgt: 9-insn leaf9_too_big was erroneously inlined under --opt max"
	fi
done

# Runtime differential: x64 none == safe == max == a64 none == safe == max
"$TMP/cm_sysv_x64_none" > "$TMP/out_x64_none.bin"
"$TMP/cm_sysv_x64_safe" > "$TMP/out_x64_safe.bin"
"$TMP/cm_sysv_x64_max"  > "$TMP/out_x64_max.bin"
if cmp -s "$TMP/out_x64_none.bin" "$TMP/out_x64_safe.bin" && cmp -s "$TMP/out_x64_none.bin" "$TMP/out_x64_max.bin"; then
	ok "sysv_x64 cross-module runtime bit-identical (none == safe == max)"
else
	bad "sysv_x64 cross-module runtime mismatch!"
fi

if command -v "$QEMU_A64" >/dev/null 2>&1; then
	"$QEMU_A64" "$TMP/cm_aapcs64_none" > "$TMP/out_a64_none.bin"
	"$QEMU_A64" "$TMP/cm_aapcs64_safe" > "$TMP/out_a64_safe.bin"
	"$QEMU_A64" "$TMP/cm_aapcs64_max"  > "$TMP/out_a64_max.bin"
	if cmp -s "$TMP/out_x64_none.bin" "$TMP/out_a64_none.bin" \
	   && cmp -s "$TMP/out_a64_none.bin" "$TMP/out_a64_safe.bin" \
	   && cmp -s "$TMP/out_a64_none.bin" "$TMP/out_a64_max.bin"; then
		ok "aapcs64 QEMU + cross-arch runtime bit-identical (x64 == a64 none == safe == max)"
	else
		bad "aapcs64 QEMU runtime mismatch!"
	fi
else
	echo "  SKIP: $QEMU_A64 not available"
fi

# Verify --opt max --prune -g .defogger sidecar loads cleanly in ./defogger
"$SAP" build --target sysv_x64 --opt max --prune -g "$TMP/cm_x64.defogger" "$TMP/cross_mod_main.asm" -o "$TMP/cm_x64_g"
chmod +x "$TMP/cm_x64_g"
"$TMP/cm_x64_g" > "$TMP/out_x64_g.bin"
if cmp -s "$TMP/out_x64_none.bin" "$TMP/out_x64_g.bin"; then
	ok "sysv_x64 --opt max --prune -g runtime bit-identical"
else
	bad "sysv_x64 --opt max --prune -g runtime mismatch"
fi
if [ -x "$DEFOGGER" ]; then
	if "$DEFOGGER" -g "$TMP/cm_x64.defogger" -e "quit" >/dev/null 2>&1; then
		ok "defogger loaded --opt max --prune -g .defogger sidecar cleanly"
	else
		bad "defogger failed to load --opt max --prune -g .defogger sidecar"
	fi
fi

# ---------------------------------------------------------------------------
# 2. Hydro-compiled cross-module tiny leaf helpers (val_is_str / val_as_str / gc_root_mark)
# ---------------------------------------------------------------------------
if [ -x "$HYDRO" ]; then
	cat > "$TMP/rt_val.hydro" <<'EOF'
region text
export function val_is_str(v: u64): u64
	return (v & 7) ^ 3
end

export function val_as_str(v: u64): u64
	return v & 0xFFFFFFFFFFFFFFF8
end

export function gc_root_mark(slot: *u64, mark: u64): u64
	local old: u64 = slot[0]
	slot[0] = old | mark
	return old
end
end
EOF

	cat > "$TMP/rt_user.hydro" <<'EOF'
import "rt_val.hydro" as rv

region text
export function use_helpers(v: u64, slot: *u64): u64
	local tag: u64 = rv.val_is_str(v)
	local p: u64 = rv.val_as_str(v)
	local prev: u64 = rv.gc_root_mark(slot, tag | 1)
	return p + prev + tag
end
end
EOF

	"$HYDRO" compile "$TMP/rt_val.hydro" -o "$TMP/rt_val.asm"
	"$HYDRO" compile "$TMP/rt_user.hydro" -o "$TMP/rt_user.asm"

	cat > "$TMP/hydro_harness.asm" <<'EOF'
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "rt_val.asm" as rv
import "rt_user.asm" as ru

org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)

emit rv.text
emit ru.text

contract main
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, locals(slot: u64, out: u64[2]), align 16
			addr_stack @t0, frame.slot
			a0 = 0x100
			mem64[t0] = a0
			a0 = 0x2003
			a1 = t0
			invoke ru.use_helpers
			addr_stack @t0, frame.out
			mem64[t0] = r0
			addr_stack @a0, frame.slot
			a1 = mem64[a0]
			mem64[t0 + 8] = a1

			a0 = 1
			addr_stack @a1, frame.out
			a2 = 16
			sys_trap lsys.SYS_WRITE
			r0 = 0
		end
		ret
	end

align hex.PAGE_SIZE
text_end:
emit hex.footer
mem_end:
EOF

	for tgt in sysv_x64 aapcs64; do
		"$SAP" build --target "$tgt" --opt none "$TMP/hydro_harness.asm" -o "$TMP/hy_${tgt}_none" -l "$TMP/hy_${tgt}_none.lst"
		"$SAP" build --target "$tgt" --opt max  "$TMP/hydro_harness.asm" -o "$TMP/hy_${tgt}_max"  -l "$TMP/hy_${tgt}_max.lst"
		chmod +x "$TMP/hy_${tgt}_none" "$TMP/hy_${tgt}_max"
		call_re='[[:space:]]call[[:space:]]'
		[ "$tgt" = "aapcs64" ] && call_re='[[:space:]]bl[[:space:]]'
		if extract_fn_lst "$TMP/hy_${tgt}_max.lst" use_helpers | grep -qE "$call_re"; then
			bad "Hydro ($tgt): use_helpers still has call/bl under --opt max"
		else
			ok "Hydro ($tgt): cross-module val_is_str/val_as_str/gc_root_mark inlined into use_helpers under --opt max"
		fi
	done

	"$TMP/hy_sysv_x64_none" > "$TMP/hy_x64_none.bin"
	"$TMP/hy_sysv_x64_max"  > "$TMP/hy_x64_max.bin"
	if cmp -s "$TMP/hy_x64_none.bin" "$TMP/hy_x64_max.bin"; then
		ok "Hydro sysv_x64 runtime bit-identical (none == max)"
	else
		bad "Hydro sysv_x64 runtime mismatch"
	fi
	if command -v "$QEMU_A64" >/dev/null 2>&1; then
		"$QEMU_A64" "$TMP/hy_aapcs64_none" > "$TMP/hy_a64_none.bin"
		"$QEMU_A64" "$TMP/hy_aapcs64_max"  > "$TMP/hy_a64_max.bin"
		if cmp -s "$TMP/hy_x64_none.bin" "$TMP/hy_a64_none.bin" && cmp -s "$TMP/hy_a64_none.bin" "$TMP/hy_a64_max.bin"; then
			ok "Hydro aapcs64 QEMU runtime bit-identical (x64 == a64 none == max)"
		else
			bad "Hydro aapcs64 QEMU runtime mismatch"
		fi
	fi
fi

# ---------------------------------------------------------------------------
# 3. Negative cases: MUST NOT inline under --opt max (x86-64 + AArch64)
# ---------------------------------------------------------------------------
cat > "$TMP/neg_x64.asm" <<'EOF'
import "std/host_exe.asm" as hex
org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)

align 4
tiny_ok:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		r0 += 1
		ret
	end

// 1. Branch inside callee
align 4
neg_branch:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 = 0
		if a0 ~= 0 then
			r0 = 1
		end
		ret
	end

// 2. Nested call inside callee
align 4
neg_nested_call:
	do
		frame save abi.lr, align 16
			invoke tiny_ok
		end
		ret
	end

// 3. push/pop inside callee
align 4
neg_push_pop:
	push rbx
	mov rax, rdi
	pop rbx
	ret

// 4. rsp read inside callee
align 4
neg_rsp:
	mov rax, [rsp]
	ret

// 5. [rip + sym] inside callee
align 4
neg_rip:
	mov rax, [rip + glob_val]
	ret

// 6. symbol address immediate inside callee
align 4
neg_sym_imm:
	mov rax, glob_val
	ret

// 7. ret imm
align 4
neg_ret_imm:
	mov rax, rdi
	ret 8

// Callers (portable do)
align 4
call_neg_branch:
	do
		frame save abi.lr, align 16
			invoke neg_branch
		end
		ret
	end

align 4
call_neg_nested:
	do
		frame save abi.lr, align 16
			invoke neg_nested_call
		end
		ret
	end

align 4
call_neg_push_pop:
	do
		frame save abi.lr, align 16
			invoke neg_push_pop
		end
		ret
	end

align 4
call_neg_rsp:
	do
		frame save abi.lr, align 16
			invoke neg_rsp
		end
		ret
	end

align 4
call_neg_rip:
	do
		frame save abi.lr, align 16
			invoke neg_rip
		end
		ret
	end

align 4
call_neg_sym_imm:
	do
		frame save abi.lr, align 16
			invoke neg_sym_imm
		end
		ret
	end

align 4
call_neg_ret_imm:
	do
		frame save abi.lr, align 16
			invoke neg_ret_imm
		end
		ret
	end

// 8. Raw SN_SUGAR == 0 call site (outside do)
align 4
call_raw_sugar0:
	call tiny_ok
	ret

// 9. Indirect call
align 4
call_indirect:
	do
		let fn_p @ abi.arg0
		frame save abi.lr, align 16
			invoke_ind @fn_p
		end
		ret
	end

align 4
main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align 8
glob_val: qword 0x12345678
align hex.PAGE_SIZE
text_end:
emit hex.footer
mem_end:
EOF

"$SAP" build --target sysv_x64 --opt max "$TMP/neg_x64.asm" -o "$TMP/neg_x64" -l "$TMP/neg_x64.lst"
for fn in call_neg_branch call_neg_nested call_neg_push_pop call_neg_rsp call_neg_rip call_neg_sym_imm call_neg_ret_imm call_raw_sugar0 call_indirect; do
	if extract_fn_lst "$TMP/neg_x64.lst" "$fn" | grep -qE '[[:space:]]call[[:space:]]'; then
		ok "x86-64 negative guard preserved call in $fn"
	else
		bad "x86-64 negative guard FAILED: $fn was erroneously inlined!"
	fi
done

cat > "$TMP/neg_a64.asm" <<'EOF'
import "std/host_exe.asm" as hex
org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)

align 4
tiny_ok:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		r0 += 1
		ret
	end

// 1. Branch inside callee
align 4
neg_branch:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 = 0
		if a0 ~= 0 then
			r0 = 1
		end
		ret
	end

// 2. Nested bl inside callee
align 4
neg_nested:
	do
		frame save abi.lr, align 16
			invoke tiny_ok
		end
		ret
	end

// 3. sp access
align 4
neg_sp:
	ldr x0, [sp]
	ret

// 4. x30 (lr) read
align 4
neg_lr:
	mov x0, x30
	ret

// 5. adr
align 4
neg_adr:
	adr x0, glob_val
	ret

// 6. adrp
align 4
neg_adrp:
	adrp x0, glob_val
	ret

// 7. ldr literal
align 4
neg_ldr_lit:
	ldr x0, glob_val
	ret

// 8. frame callee
align 4
neg_frame:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.s0, align 16
			r0 := a0
			r0 += 1
		end
		ret
	end

align 4
call_neg_branch:
	do
		frame save abi.lr, align 16
			invoke neg_branch
		end
		ret
	end

align 4
call_neg_nested:
	do
		frame save abi.lr, align 16
			invoke neg_nested
		end
		ret
	end

align 4
call_neg_sp:
	do
		frame save abi.lr, align 16
			invoke neg_sp
		end
		ret
	end

align 4
call_neg_lr:
	do
		frame save abi.lr, align 16
			invoke neg_lr
		end
		ret
	end

align 4
call_neg_adr:
	do
		frame save abi.lr, align 16
			invoke neg_adr
		end
		ret
	end

align 4
call_neg_adrp:
	do
		frame save abi.lr, align 16
			invoke neg_adrp
		end
		ret
	end

align 4
call_neg_ldr_lit:
	do
		frame save abi.lr, align 16
			invoke neg_ldr_lit
		end
		ret
	end

align 4
call_neg_frame:
	do
		frame save abi.lr, align 16
			invoke neg_frame
		end
		ret
	end

// 9. Raw SN_SUGAR == 0 call site
align 4
call_raw_sugar0:
	bl tiny_ok
	ret

// 10. Indirect call (blr)
align 4
call_indirect:
	do
		let fn_p @ abi.arg0
		frame save abi.lr, align 16
			invoke_ind @fn_p
		end
		ret
	end

align 4
main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align 8
glob_val: qword 0x12345678
align hex.PAGE_SIZE
text_end:
emit hex.footer
mem_end:
EOF

"$SAP" build --target aapcs64 --opt max "$TMP/neg_a64.asm" -o "$TMP/neg_a64" -l "$TMP/neg_a64.lst"
for fn in call_neg_branch call_neg_nested call_neg_sp call_neg_lr call_neg_adr call_neg_adrp call_neg_ldr_lit call_neg_frame call_raw_sugar0; do
	if extract_fn_lst "$TMP/neg_a64.lst" "$fn" | grep -qE '[[:space:]]bl[[:space:]]'; then
		ok "AArch64 negative guard preserved bl in $fn"
	else
		bad "AArch64 negative guard FAILED: $fn was erroneously inlined!"
	fi
done
if extract_fn_lst "$TMP/neg_a64.lst" call_indirect | grep -qE '[[:space:]]blr[[:space:]]'; then
	ok "AArch64 negative guard preserved blr in call_indirect"
else
	bad "AArch64 negative guard FAILED: call_indirect lost blr!"
fi

# ---------------------------------------------------------------------------
# 4. Object mode (--emit obj --opt max): same-region inline + assert + match
# ---------------------------------------------------------------------------
cat > "$TMP/obj_inline.asm" <<'EOF'
region text, alloc, exec
	export obj_caller

	contract obj_leaf
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end
	align 4
	obj_leaf:
		do
			let x @ abi.arg0, r @ abi.ret0, t0 @ abi.t0
			t0 = x
			t0 += 7
			t0 ^= 3
			r := t0
			ret
		end

	contract obj_caller
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end
	align 4
	obj_caller:
		do
			let a0 @ abi.arg0, r0 @ abi.ret0
			frame save abi.lr, align 16
				match a0
					when 1 then
						a0 = 10
						invoke obj_leaf
					when 2 then
						a0 = 20
						invoke obj_leaf
					else
						a0 = 30
						invoke obj_leaf
				end
			end
			ret
		end
	assert obj_caller - obj_leaf > 0
end
EOF

for tgt in sysv_x64 aapcs64; do
	"$SAP" build --emit obj --target "$tgt" --opt max "$TMP/obj_inline.asm" -o "$TMP/obj_${tgt}.o" -l "$TMP/obj_${tgt}.lst"
	call_re='[[:space:]]call[[:space:]]'
	[ "$tgt" = "aapcs64" ] && call_re='[[:space:]]bl[[:space:]]'
	if extract_fn_lst "$TMP/obj_${tgt}.lst" obj_caller | grep -qE "$call_re"; then
		bad "Object mode ($tgt): obj_caller still has call/bl under --emit obj --opt max"
	else
		ok "Object mode ($tgt): obj_caller inlined all 3 match-arm calls + remapped assert/match cleanly"
	fi
done

# ---------------------------------------------------------------------------
# 5. Peer & Adversarial Review Regression Tests (#264 hardening)
# ---------------------------------------------------------------------------

# 5a. Cross-module AArch64 AMEM_REG shift AO_G materialization (callee SHIFT=3 vs caller SHIFT=0)
cat > "$TMP/a64_shift_mod.asm" <<'EOF'
SHIFT = 3

region text
	align 4
	load_scaled:
		ldr x0, [x0, x1, lsl SHIFT]
		ret
end
EOF

cat > "$TMP/a64_shift_main.asm" <<'EOF'
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "a64_shift_mod.asm" as sm

SHIFT = 0

org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)

emit sm.text

align 4
call_scaled:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke sm.load_scaled
		end
		ret
	end

align 4
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, locals(arr: u64[4], out: u64), align 16
			addr_stack @t0, frame.arr
			movi @a0, 0x1111111111111111
			mem64[t0] = a0
			movi @a0, 0x2222222222222222
			mem64[t0 + 8] = a0
			movi @a0, 0x3333333333333333
			mem64[t0 + 16] = a0
			movi @a0, 0x4444444444444444
			mem64[t0 + 24] = a0

			a0 = t0
			a1 = 2
			invoke call_scaled
			addr_stack @t0, frame.out
			mem64[t0] = r0

			a0 = 1
			a1 = t0
			a2 = 8
			sys_trap lsys.SYS_WRITE
			r0 = 0
		end
		ret
	end

align hex.PAGE_SIZE
text_end:
emit hex.footer
mem_end:
EOF

"$SAP" build --target aapcs64 --opt none "$TMP/a64_shift_main.asm" -o "$TMP/a64_sh_none" -l "$TMP/a64_sh_none.lst"
"$SAP" build --target aapcs64 --opt max  "$TMP/a64_shift_main.asm" -o "$TMP/a64_sh_max"  -l "$TMP/a64_sh_max.lst"
chmod +x "$TMP/a64_sh_none" "$TMP/a64_sh_max"
if extract_fn_lst "$TMP/a64_sh_max.lst" call_scaled | grep -qE '[[:space:]]bl[[:space:]]'; then
	bad "AArch64 AMEM_REG AO_G: call_scaled was not inlined under --opt max"
else
	ok "AArch64 AMEM_REG AO_G: call_scaled inlined under --opt max"
fi
if extract_fn_lst "$TMP/a64_sh_max.lst" call_scaled | grep -qE 'lsl[[:space:]]+(#)?3'; then
	ok "AArch64 AMEM_REG AO_G: materialized callee SHIFT=3 (not caller SHIFT=0)"
else
	bad "AArch64 AMEM_REG AO_G: failed to materialize callee SHIFT=3!"
fi
if command -v "$QEMU_A64" >/dev/null 2>&1; then
	"$QEMU_A64" "$TMP/a64_sh_none" > "$TMP/a64_sh_none.bin"
	"$QEMU_A64" "$TMP/a64_sh_max"  > "$TMP/a64_sh_max.bin"
	if cmp -s "$TMP/a64_sh_none.bin" "$TMP/a64_sh_max.bin"; then
		ok "AArch64 AMEM_REG AO_G: QEMU runtime bit-identical (none == max)"
	else
		bad "AArch64 AMEM_REG AO_G: QEMU runtime mismatch (silent miscompile!)"
	fi
fi

# 5b & 5c. Negative AArch64 guards: base x30 ([x30]), eretaa, paciasp, hint
cat > "$TMP/neg_a64_hard.asm" <<'EOF'
import "std/host_exe.asm" as hex
org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)

align 4
neg_mem_lr:
	ldr x0, [x30]
	ret

align 4
neg_eretaa:
	eretaa
	ret

align 4
neg_paciasp:
	paciasp
	ret

align 4
neg_hint:
	hint 25
	ret

align 4
call_neg_mem_lr:
	do
		frame save abi.lr, align 16
			invoke neg_mem_lr
		end
		ret
	end

align 4
call_neg_eretaa:
	do
		frame save abi.lr, align 16
			invoke neg_eretaa
		end
		ret
	end

align 4
call_neg_paciasp:
	do
		frame save abi.lr, align 16
			invoke neg_paciasp
		end
		ret
	end

align 4
call_neg_hint:
	do
		frame save abi.lr, align 16
			invoke neg_hint
		end
		ret
	end

align 4
main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align hex.PAGE_SIZE
text_end:
emit hex.footer
mem_end:
EOF

"$SAP" build --target aapcs64 --opt max "$TMP/neg_a64_hard.asm" -o "$TMP/neg_a64_hard" -l "$TMP/neg_a64_hard.lst"
for fn in call_neg_mem_lr call_neg_eretaa call_neg_paciasp call_neg_hint; do
	if extract_fn_lst "$TMP/neg_a64_hard.lst" "$fn" | grep -qE '[[:space:]]bl[[:space:]]'; then
		ok "AArch64 hardening guard preserved bl in $fn"
	else
		bad "AArch64 hardening guard FAILED: $fn was erroneously inlined!"
	fi
done

# 5d. Raw SN_SUGAR == 0 callee preserves raw instruction (not rewritten to xor eax, eax)
cat > "$TMP/raw_sugar_x64.asm" <<'EOF'
import "std/host_exe.asm" as hex
org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)

align 4
raw_const0:
	mov rax, 0
	ret

align 4
call_raw_const0:
	do
		frame save abi.lr, align 16
			invoke raw_const0
		end
		ret
	end

align 4
main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align hex.PAGE_SIZE
text_end:
emit hex.footer
mem_end:
EOF

"$SAP" build --target sysv_x64 --opt max "$TMP/raw_sugar_x64.asm" -o "$TMP/raw_sugar_x64" -l "$TMP/raw_sugar_x64.lst"
if extract_fn_lst "$TMP/raw_sugar_x64.lst" call_raw_const0 | grep -qE '[[:space:]]call[[:space:]]'; then
	bad "SN_SUGAR==0 callee: raw_const0 was not inlined under --opt max"
elif extract_fn_lst "$TMP/raw_sugar_x64.lst" call_raw_const0 | grep -qE 'xor[[:space:]]+eax,[[:space:]]*eax'; then
	bad "SN_SUGAR==0 callee: raw mov rax, 0 was erroneously rewritten to xor eax, eax!"
else
	ok "SN_SUGAR==0 callee: inlined and preserved raw mov rax, 0 without peephole mutation"
fi

# 5e. Cross-module Espresso NaN-box leaf with unsigned u64 constant >= 2^63 (0xFFFE000000000000)
cat > "$TMP/nanbox_mod.asm" <<'EOF'
TAG_STR  = 0xFFFE000000000000
TAG_MASK = 0xFFFF000000000000
PTR_MASK = 0x0000FFFFFFFFFFFF

region text
	contract nb_from_str
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end
	align 4
	nb_from_str:
		do
			let p @ abi.arg0, r @ abi.ret0, t0 @ abi.t0
			movi @t0, TAG_STR
			r := p
			r |= t0
			ret
		end

	contract nb_as_str
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end
	align 4
	nb_as_str:
		do
			let v @ abi.arg0, r @ abi.ret0, t0 @ abi.t0
			movi @t0, PTR_MASK
			r := v
			r &= t0
			ret
		end

	contract nb_tag_xor
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end
	align 4
	nb_tag_xor:
		do
			let v @ abi.arg0, r @ abi.ret0, t0 @ abi.t0
			movi @t0, TAG_MASK
			r := v
			r &= t0
			movi @t0, TAG_STR
			r ^= t0
			ret
		end
end
EOF

cat > "$TMP/nanbox_main.asm" <<'EOF'
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "nanbox_mod.asm" as nb

org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)

emit nb.text

contract nanbox_roundtrip
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
nanbox_roundtrip:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, sv0 @ abi.s0, sv1 @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			invoke nb.nb_from_str
			sv0 = r0
			a0 = sv0
			invoke nb.nb_tag_xor
			sv1 = r0
			a0 = sv0
			invoke nb.nb_as_str
			r0 += sv1
		end
		ret
	end

contract main
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, locals(out: u64), align 16
			movi @a0, 0x00007F1234567890
			invoke nanbox_roundtrip
			addr_stack @t0, frame.out
			mem64[t0] = r0

			a0 = 1
			a1 = t0
			a2 = 8
			sys_trap lsys.SYS_WRITE
			r0 = 0
		end
		ret
	end

align hex.PAGE_SIZE
text_end:
emit hex.footer
mem_end:
EOF

for tgt in sysv_x64 aapcs64; do
	"$SAP" build --target "$tgt" --opt none "$TMP/nanbox_main.asm" -o "$TMP/nb_${tgt}_none" -l "$TMP/nb_${tgt}_none.lst"
	"$SAP" build --target "$tgt" --opt max  "$TMP/nanbox_main.asm" -o "$TMP/nb_${tgt}_max"  -l "$TMP/nb_${tgt}_max.lst"
	chmod +x "$TMP/nb_${tgt}_none" "$TMP/nb_${tgt}_max"
	call_re='[[:space:]]call[[:space:]]'
	[ "$tgt" = "aapcs64" ] && call_re='[[:space:]]bl[[:space:]]'
	if extract_fn_lst "$TMP/nb_${tgt}_max.lst" nanbox_roundtrip | grep -qE "$call_re"; then
		bad "NaN-box u64 >= 2^63 ($tgt): nanbox_roundtrip still has call/bl under --opt max"
	else
		ok "NaN-box u64 >= 2^63 ($tgt): all 3 cross-module 0xFFFE000000000000 leaves inlined under --opt max"
	fi
done

"$TMP/nb_sysv_x64_none" > "$TMP/nb_x64_none.bin"
"$TMP/nb_sysv_x64_max"  > "$TMP/nb_x64_max.bin"
if cmp -s "$TMP/nb_x64_none.bin" "$TMP/nb_x64_max.bin"; then
	ok "NaN-box u64 >= 2^63 (sysv_x64): runtime bit-identical (none == max)"
else
	bad "NaN-box u64 >= 2^63 (sysv_x64): runtime mismatch"
fi
if command -v "$QEMU_A64" >/dev/null 2>&1; then
	"$QEMU_A64" "$TMP/nb_aapcs64_none" > "$TMP/nb_a64_none.bin"
	"$QEMU_A64" "$TMP/nb_aapcs64_max"  > "$TMP/nb_a64_max.bin"
	if cmp -s "$TMP/nb_x64_none.bin" "$TMP/nb_a64_none.bin" && cmp -s "$TMP/nb_a64_none.bin" "$TMP/nb_a64_max.bin"; then
		ok "NaN-box u64 >= 2^63 (aapcs64 QEMU): runtime bit-identical (x64 == a64 none == max)"
	else
		bad "NaN-box u64 >= 2^63 (aapcs64 QEMU): runtime mismatch"
	fi
fi

echo "=== Summary: $pass passed, $fail failed ==="
[ "$fail" -eq 0 ]
