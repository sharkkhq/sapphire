#!/usr/bin/env bash
# Test suite for Sapphire Advisor Idiomatic Linter & Mode Composition (Phase 3 / Milestone B)
set -euo pipefail

SAPPHIRE="$(realpath "${SAPPHIRE:-./sapphire}")"
TMP="${TMPDIR:-/tmp/opencode}/sapphire_test_advise_lint_$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

ok() {
	PASS=$((PASS + 1))
	echo "  PASS: $1"
}

fail() {
	FAIL=$((FAIL + 1))
	echo "  FAIL: $1"
}

echo "=== Sapphire Advisor Linter Tests (15 Rules + Actuation + Modes) ==="

# ----------------------------------------------------------------------------
# 1. Tier-1: redundant-bits64 + --lint --fix
# ----------------------------------------------------------------------------
cat > "$TMP/t_bits64.asm" <<'EOF'
if_arch x86
	bits 64
end

region text
entry:
	do
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_bits64.asm")"
if echo "$OUT" | grep -q '\[redundant-bits64\]' && echo "$OUT" | grep -q 'default to 64-bit mode'; then
	ok "rule 1 [redundant-bits64] fires with plain-English message"
else
	fail "rule 1 [redundant-bits64] failed: $OUT"
fi

"$SAPPHIRE" advise --target sysv_x64 --lint --fix "$TMP/t_bits64.asm" >/dev/null
if ! grep -q 'bits 64' "$TMP/t_bits64.asm" && "$SAPPHIRE" check --target sysv_x64 --lint "$TMP/t_bits64.asm" >/dev/null; then
	ok "rule 1 [redundant-bits64] --lint --fix removes guard and passes check --lint"
else
	fail "rule 1 [redundant-bits64] --fix failed"
fi

# ----------------------------------------------------------------------------
# 2. Tier-1: redundant-sys-trap-guard + --lint --fix
# ----------------------------------------------------------------------------
cat > "$TMP/t_systrap.asm" <<'EOF'
import "std/abi/linux.asm" as sys

region text
do_exit:
	do
		let code @ abi.arg0
		code = 0
		if_arch x86
			sys_trap sys.SYS_EXIT
		elseif_arch aarch64
			sys_trap sys.SYS_EXIT
		end
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_systrap.asm")"
if echo "$OUT" | grep -q '\[redundant-sys-trap-guard\]' && echo "$OUT" | grep -q 'sys_trap works directly'; then
	ok "rule 2 [redundant-sys-trap-guard] fires"
else
	fail "rule 2 [redundant-sys-trap-guard] failed: $OUT"
fi

"$SAPPHIRE" advise --target sysv_x64 --lint --fix "$TMP/t_systrap.asm" >/dev/null
if ! grep -q 'if_arch' "$TMP/t_systrap.asm" && grep -q 'sys_trap sys.SYS_EXIT' "$TMP/t_systrap.asm" && "$SAPPHIRE" build --target sysv_x64 "$TMP/t_systrap.asm" -o "$TMP/t_systrap.bin"; then
	ok "rule 2 [redundant-sys-trap-guard] --fix collapses wrapper and builds cleanly"
else
	fail "rule 2 [redundant-sys-trap-guard] --fix failed"
fi

# ----------------------------------------------------------------------------
# 3. Tier-1: contract-volatile-gp + --lint --fix (preserves flags)
# ----------------------------------------------------------------------------
cat > "$TMP/t_volgp.asm" <<'EOF'
contract work
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

region text
work:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		r0 := x
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_volgp.asm")"
if echo "$OUT" | grep -q '\[contract-volatile-gp\]' && echo "$OUT" | grep -q 'abi.volatile_gp'; then
	ok "rule 3 [contract-volatile-gp] fires"
else
	fail "rule 3 [contract-volatile-gp] failed: $OUT"
fi

"$SAPPHIRE" advise --target sysv_x64 --lint --fix "$TMP/t_volgp.asm" >/dev/null
if grep -q 'clobbers  abi.volatile_gp, flags' "$TMP/t_volgp.asm" && "$SAPPHIRE" check --target sysv_x64 --contracts --lint "$TMP/t_volgp.asm" >/dev/null; then
	ok "rule 3 [contract-volatile-gp] --fix collapses to abi.volatile_gp, flags and passes check --contracts --lint"
else
	fail "rule 3 [contract-volatile-gp] --fix failed: $(cat "$TMP/t_volgp.asm")"
fi

# ----------------------------------------------------------------------------
# 4. Tier-1: dead-import + --lint --fix (ignores mentions inside comments/strings)
# ----------------------------------------------------------------------------
cat > "$TMP/t_deadimp.asm" <<'EOF'
import "std/abi/linux.asm" as unused_sys
// unused_sys.SYS_EXIT in comment must not count as usage

region rodata
	byte "unused_sys.SYS_EXIT in string", 0
end

region text
entry:
	do
		ret
	end
end
emit rodata
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_deadimp.asm")"
if echo "$OUT" | grep -q '\[dead-import\]' && echo "$OUT" | grep -q "Unused import 'unused_sys'"; then
	ok "rule 4 [dead-import] fires even when alias appears in comments/strings"
else
	fail "rule 4 [dead-import] failed: $OUT"
fi

"$SAPPHIRE" advise --target sysv_x64 --lint --fix "$TMP/t_deadimp.asm" >/dev/null
if ! grep -q 'import ' "$TMP/t_deadimp.asm" && "$SAPPHIRE" check --target sysv_x64 --lint "$TMP/t_deadimp.asm" >/dev/null; then
	ok "rule 4 [dead-import] --fix removes unused import and passes check --lint"
else
	fail "rule 4 [dead-import] --fix failed"
fi

# ----------------------------------------------------------------------------
# 5. Tier-1: relative-package-import + --lint --fix (using local sapphire.toml)
# ----------------------------------------------------------------------------
mkdir -p "$TMP/pkgproj/libs/mylib" "$TMP/pkgproj/app"
cat > "$TMP/pkgproj/sapphire.toml" <<'EOF'
[packages]
mylib = "libs/mylib"
EOF
cat > "$TMP/pkgproj/libs/mylib/helper.asm" <<'EOF'
HELPER_VAL = 42
EOF
cat > "$TMP/pkgproj/app/main.asm" <<'EOF'
import "../libs/mylib/helper.asm" as h

region text
entry:
	do
		let r0 @ abi.ret0
		r0 = h.HELPER_VAL
		ret
	end
end
emit text
EOF

OUT="$(cd "$TMP/pkgproj" && "$OLDPWD/$SAPPHIRE" advise --target sysv_x64 --lint app/main.asm 2>/dev/null || "$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/pkgproj/app/main.asm")"
if echo "$OUT" | grep -q '\[relative-package-import\]' && echo "$OUT" | grep -q '"mylib/helper.asm"'; then
	ok "rule 5 [relative-package-import] fires with package path"
else
	fail "rule 5 [relative-package-import] failed: $OUT"
fi

(cd "$TMP/pkgproj" && "$SAPPHIRE" advise --target sysv_x64 --lint --fix app/main.asm >/dev/null)
if grep -q 'import "mylib/helper.asm" as h' "$TMP/pkgproj/app/main.asm" && (cd "$TMP/pkgproj" && "$SAPPHIRE" check --target sysv_x64 --lint app/main.asm >/dev/null); then
	ok "rule 5 [relative-package-import] --fix rewrites to package import and passes check --lint"
else
	fail "rule 5 [relative-package-import] --fix failed: $(cat "$TMP/pkgproj/app/main.asm")"
fi

# ----------------------------------------------------------------------------
# 6. Tier-1: hydro-annotation-drift + --lint --fix
# ----------------------------------------------------------------------------
cat > "$TMP/t_hydro.asm" <<'EOF'
// hydro: function old_name(x: u64): u64
contract new_name
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end

region text
new_name:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		r0 := x
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_hydro.asm")"
if echo "$OUT" | grep -q '\[hydro-annotation-drift\]' && echo "$OUT" | grep -q "names 'old_name' but the contract below is 'new_name'"; then
	ok "rule 6 [hydro-annotation-drift] fires"
else
	fail "rule 6 [hydro-annotation-drift] failed: $OUT"
fi

"$SAPPHIRE" advise --target sysv_x64 --lint --fix "$TMP/t_hydro.asm" >/dev/null
if grep -q '// hydro: function new_name(x: u64): u64' "$TMP/t_hydro.asm" && "$SAPPHIRE" check --target sysv_x64 --lint "$TMP/t_hydro.asm" >/dev/null; then
	ok "rule 6 [hydro-annotation-drift] --fix syncs hydro annotation"
else
	fail "rule 6 [hydro-annotation-drift] --fix failed"
fi

# ----------------------------------------------------------------------------
# 7. Tier-1: tail-jump-alias + --lint --fix (and negative: exported label)
# ----------------------------------------------------------------------------
cat > "$TMP/t_tail.asm" <<'EOF'
export exp_tramp

region text
real_impl:
	do
		ret
	end

my_wrap:
	jmp real_impl

exp_tramp:
	jmp real_impl
end
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --emit obj --lint "$TMP/t_tail.asm")"
if echo "$OUT" | grep -q '\[tail-jump-alias\]' && echo "$OUT" | grep -q "alias my_wrap = real_impl" && ! echo "$OUT" | grep -q "exp_tramp"; then
	ok "rule 7 [tail-jump-alias] fires on non-exported trampoline and skips exported label"
else
	fail "rule 7 [tail-jump-alias] failed: $OUT"
fi

"$SAPPHIRE" advise --target sysv_x64 --emit obj --lint --fix "$TMP/t_tail.asm" >/dev/null
if grep -q 'alias my_wrap = real_impl' "$TMP/t_tail.asm" && "$SAPPHIRE" build --target sysv_x64 --emit obj "$TMP/t_tail.asm" -o "$TMP/t_tail.o"; then
	ok "rule 7 [tail-jump-alias] --fix replaces jump with alias and builds cleanly"
else
	fail "rule 7 [tail-jump-alias] --fix failed: $(cat "$TMP/t_tail.asm")"
fi

# ----------------------------------------------------------------------------
# 8. Tier-2: prefix-stutter (positive, negative edge cases, and --fix --unsafe!)
# ----------------------------------------------------------------------------
cat > "$TMP/sha256.asm" <<'EOF'
export sha256_c_api

// hydro: function sha256_update(x: u64): u64
contract sha256_update
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end

region text
sha256_update:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		r0 := x
		ret
	end

// Private symbol (must NOT fire)
_sha256_helper:
	do
		invoke sha256_update
		ret
	end

// Exported C symbol (must NOT fire)
sha256_c_api:
	do
		ret
	end

// Stripped name collides with reserved keyword / reg (must NOT fire)
sha256_reserve:
	do
		ret
	end
sha256_emit:
	do
		ret
	end
sha256_str:
	do
		ret
	end
sha256_goto:
	do
		ret
	end
sha256_continue:
	do
		ret
	end
sha256_fill:
	do
		ret
	end
end
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --emit obj --lint "$TMP/sha256.asm")"
if echo "$OUT" | grep -q '\[prefix-stutter\]' \
	&& echo "$OUT" | grep -q "'sha256_update' repeats the 'sha256' module name; prefer 'update'" \
	&& ! echo "$OUT" | grep -q '_sha256_helper' \
	&& ! echo "$OUT" | grep -q 'sha256_c_api' \
	&& ! echo "$OUT" | grep -q 'sha256_reserve' \
	&& ! echo "$OUT" | grep -q 'sha256_emit' \
	&& ! echo "$OUT" | grep -q 'sha256_str' \
	&& ! echo "$OUT" | grep -q 'sha256_goto' \
	&& ! echo "$OUT" | grep -q 'sha256_continue' \
	&& ! echo "$OUT" | grep -q 'sha256_fill'; then
	ok "rule 8 [prefix-stutter] fires on sha256_update and skips private/export/reserved collisions"
else
	fail "rule 8 [prefix-stutter] failed: $OUT"
fi

# Safe `--fix` (without --unsafe) must NOT rename Tier-2 prefix-stutter
cp "$TMP/sha256.asm" "$TMP/sha256.orig"
"$SAPPHIRE" advise --target sysv_x64 --emit obj --lint --fix "$TMP/sha256.asm" >/dev/null
if cmp -s "$TMP/sha256.asm" "$TMP/sha256.orig"; then
	ok "rule 8 [prefix-stutter] is NOT modified by safe --fix without --unsafe"
else
	fail "rule 8 [prefix-stutter] was unexpectedly modified without --unsafe"
fi

# `--lint --fix --unsafe` renames label, contract, hydro comment, and internal invoke AND builds cleanly!
"$SAPPHIRE" advise --target sysv_x64 --emit obj --lint --fix --unsafe "$TMP/sha256.asm" >/dev/null
if grep -q '^// hydro: function update(x: u64): u64$' "$TMP/sha256.asm" \
	&& grep -q '^contract update$' "$TMP/sha256.asm" \
	&& grep -q '^update:$' "$TMP/sha256.asm" \
	&& grep -q 'invoke update' "$TMP/sha256.asm" \
	&& "$SAPPHIRE" build --target sysv_x64 --emit obj "$TMP/sha256.asm" -o "$TMP/sha256.o" \
	&& "$SAPPHIRE" check --target sysv_x64 --emit obj --lint "$TMP/sha256.asm" >/dev/null; then
	ok "rule 8 [prefix-stutter] --fix --unsafe renames label+contract+hydro+call and builds/checks cleanly"
else
	fail "rule 8 [prefix-stutter] --fix --unsafe failed: $(cat "$TMP/sha256.asm")"
fi

# Negative test: *_regs.asm is exempt from prefix-stutter
cat > "$TMP/gpu_regs.asm" <<'EOF'
gpu_regs_status = 1
region text
entry:
	do
		ret
	end
end
emit text
EOF
OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/gpu_regs.asm")"
if ! echo "$OUT" | grep -q '\[prefix-stutter\]'; then
	ok "rule 8 [prefix-stutter] skips *_regs.asm files"
else
	fail "rule 8 [prefix-stutter] unexpectedly fired on *_regs.asm: $OUT"
fi

# ----------------------------------------------------------------------------
# 9 & 10. Tier-2: c-ism-naming & posix-cruft
# ----------------------------------------------------------------------------
cat > "$TMP/t_naming.asm" <<'EOF'
NULL = 0
foo_t = 1
buf_cap = 2
_priv_t = 3

region text
wcwidth:
	do
		ret
	end
strcasecmp:
	do
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_naming.asm")"
if echo "$OUT" | grep -q '\[c-ism-naming\]' \
	&& echo "$OUT" | grep -q "'foo_t'" \
	&& echo "$OUT" | grep -q "'NULL'" \
	&& echo "$OUT" | grep -q "'buf_cap'" \
	&& ! echo "$OUT" | grep -q "'_priv_t'" \
	&& echo "$OUT" | grep -q '\[posix-cruft\]' \
	&& echo "$OUT" | grep -q "'wcwidth'" \
	&& echo "$OUT" | grep -q "'strcasecmp'"; then
	ok "rules 9 [c-ism-naming] and 10 [posix-cruft] fire cleanly and skip _-prefixed symbols"
else
	fail "rules 9/10 failed: $OUT"
fi

# ----------------------------------------------------------------------------
# 11. Tier-2: std-pin-safety (--pin-safe and check --pin-safe)
# ----------------------------------------------------------------------------
cat > "$TMP/t_pin.asm" <<'EOF'
region text
bad_pin:
	do
		let p @ abi.s5
		p = 1
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint --pin-safe "$TMP/t_pin.asm")"
if echo "$OUT" | grep -q '\[std-pin-safety\]' && echo "$OUT" | grep -q 'Avoid abi.s5'; then
	ok "rule 11 [std-pin-safety] fires under --pin-safe"
else
	fail "rule 11 [std-pin-safety] failed: $OUT"
fi

set +e
"$SAPPHIRE" check --target sysv_x64 --pin-safe "$TMP/t_pin.asm" >/dev/null 2>&1
RC=$?
set -e
if [ "$RC" -ne 0 ]; then
	ok "rule 11 [std-pin-safety] fails sapphire check --pin-safe (rc=$RC)"
else
	fail "rule 11 [std-pin-safety] check --pin-safe unexpectedly exited 0"
fi

# ----------------------------------------------------------------------------
# 12. Tier-2: match-opportunity
# ----------------------------------------------------------------------------
cat > "$TMP/t_match.asm" <<'EOF'
region text
dispatch:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		if x == 0 then
			r0 = 10
		elseif x == 1 then
			r0 = 20
		elseif x == 2 then
			r0 = 30
		elseif x == 3 then
			r0 = 40
		else
			r0 = 0
		end
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_match.asm")"
if echo "$OUT" | grep -q '\[match-opportunity\]' && echo "$OUT" | grep -q "Consider using 'match x' instead of a 4-branch"; then
	ok "rule 12 [match-opportunity] fires on 4-branch if/elseif chain"
else
	fail "rule 12 [match-opportunity] failed: $OUT"
fi

# ----------------------------------------------------------------------------
# 13. Tier-2: enum-opportunity
# ----------------------------------------------------------------------------
cat > "$TMP/t_enum.asm" <<'EOF'
TOK_EOF = 0
TOK_IDENT = 1
TOK_NUM = 2
TOK_STR = 3

region text
entry:
	do
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_enum.asm")"
if echo "$OUT" | grep -q '\[enum-opportunity\]' && echo "$OUT" | grep -q "4 sequential 'TOK' constants into an 'enum'"; then
	ok "rule 13 [enum-opportunity] fires on 4 sequential prefixed constants"
else
	fail "rule 13 [enum-opportunity] failed: $OUT"
fi

# ----------------------------------------------------------------------------
# 14. Tier-2: manual-prologue
# ----------------------------------------------------------------------------
cat > "$TMP/t_pro.asm" <<'EOF'
region text
hand_fn:
	push rbx
	sub rsp, 32
	add rsp, 32
	pop rbx
	ret
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_pro.asm")"
if echo "$OUT" | grep -q '\[manual-prologue\]' && echo "$OUT" | grep -q "frame save"; then
	ok "rule 14 [manual-prologue] fires on push rbx + sub rsp"
else
	fail "rule 14 [manual-prologue] failed: $OUT"
fi

# ----------------------------------------------------------------------------
# 15. Tier-2: manual-iat-table
# ----------------------------------------------------------------------------
cat > "$TMP/t_iat.asm" <<'EOF'
region iat
	qword 0
end
region idt
	dword 0
end
region text
entry:
	do
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_iat.asm")"
if echo "$OUT" | grep -q '\[manual-iat-table\]' && echo "$OUT" | grep -q "Use 'dll_import'"; then
	ok "rule 15 [manual-iat-table] fires on hand-written iat + idt regions"
else
	fail "rule 15 [manual-iat-table] failed: $OUT"
fi

# Facade re-exporting impl.iat / impl.idt via emit must NOT trigger manual-iat-table
cat > "$TMP/t_iat_impl.asm" <<'EOF'
region iat
	qword 0
end
region idt
	dword 0
end
EOF
cat > "$TMP/t_iat_facade.asm" <<'EOF'
import "t_iat_impl.asm" as impl
region iat
	emit impl.iat
end
region idt
	emit impl.idt
end
region text
entry:
	do
		ret
	end
end
emit text
EOF
OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_iat_facade.asm")"
if ! echo "$OUT" | grep -q '\[manual-iat-table\]'; then
	ok "rule 15 [manual-iat-table] skips facade re-exports using emit"
else
	fail "rule 15 [manual-iat-table] falsely fired on facade: $OUT"
fi

# ----------------------------------------------------------------------------
# 16. Suppressions: // advise:ignore <rule> and --hide <rule>
# ----------------------------------------------------------------------------
cat > "$TMP/t_sup.asm" <<'EOF'
if_arch x86 // advise:ignore redundant-bits64
	bits 64
end
TOK_A = 0
TOK_B = 1
TOK_C = 2
TOK_D = 3
region text
entry:
	do
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_sup.asm")"
if ! echo "$OUT" | grep -q '\[redundant-bits64\]' && echo "$OUT" | grep -q '\[enum-opportunity\]'; then
	ok "// advise:ignore <rule> suppresses only the annotated rule"
else
	fail "// advise:ignore failed: $OUT"
fi

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint --hide enum-opportunity "$TMP/t_sup.asm")"
if ! echo "$OUT" | grep -q '\[enum-opportunity\]'; then
	ok "--hide <rule> suppresses the hidden rule"
else
	fail "--hide <rule> failed: $OUT"
fi

# ----------------------------------------------------------------------------
# 17. Diff preview (--lint --diff) & Combined actuation (--fix = lint + fmt)
# ----------------------------------------------------------------------------
cat > "$TMP/t_combo.asm" <<'EOF'
if_arch x86
    bits 64
end

region text
entry:
    do
        ret
    end
end
emit text
EOF
cp "$TMP/t_combo.asm" "$TMP/t_combo.orig"

DIFF_OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint --diff "$TMP/t_combo.asm")"
if echo "$DIFF_OUT" | grep -q '^--- ' && echo "$DIFF_OUT" | grep -q '^-if_arch x86' && cmp -s "$TMP/t_combo.asm" "$TMP/t_combo.orig"; then
	ok "--lint --diff emits unified diff without modifying file"
else
	fail "--lint --diff failed: $DIFF_OUT"
fi

# Default `sapphire advise` runs proven + lint + fmt together!
DEF_OUT="$("$SAPPHIRE" advise --target sysv_x64 "$TMP/t_combo.asm")"
if echo "$DEF_OUT" | grep -q '\[redundant-bits64\]' && echo "$DEF_OUT" | grep -q '\[indent-style\]'; then
	ok "default sapphire advise runs lint + fmt together"
else
	fail "default sapphire advise missing lint or fmt: $DEF_OUT"
fi

# `--no-lint --no-fmt` suppresses both lint and fmt!
SUP_OUT="$("$SAPPHIRE" advise --target sysv_x64 --no-lint --no-fmt "$TMP/t_combo.asm")"
if ! echo "$SUP_OUT" | grep -q '\[redundant-bits64\]' && ! echo "$SUP_OUT" | grep -q '\[indent-style\]'; then
	ok "--no-lint --no-fmt suppresses both lint and fmt"
else
	fail "--no-lint --no-fmt failed: $SUP_OUT"
fi

# `sapphire check --lint` fails non-zero before --fix
set +e
"$SAPPHIRE" check --target sysv_x64 --lint "$TMP/t_combo.asm" >/dev/null 2>&1
RC=$?
set -e
if [ "$RC" -ne 0 ]; then
	ok "sapphire check --lint fails non-zero on lint findings (rc=$RC)"
else
	fail "sapphire check --lint unexpectedly exited 0"
fi

# Combined `--fix` (default advise mode = lint + fmt in ONE pass!)
"$SAPPHIRE" advise --target sysv_x64 --fix "$TMP/t_combo.asm" >/dev/null
if ! grep -q 'bits 64' "$TMP/t_combo.asm" \
	&& grep -q $'^\tdo$' "$TMP/t_combo.asm" \
	&& "$SAPPHIRE" check --target sysv_x64 --lint --fmt "$TMP/t_combo.asm" >/dev/null; then
	ok "combined --fix applies lint edits AND single-tab fmt cleanly, then passes check --lint --fmt"
else
	fail "combined --fix failed: $(cat -A "$TMP/t_combo.asm")"
fi

# ----------------------------------------------------------------------------
# 18. Tier-1 Proven Autofixes: direct-match-dispatch, redundant-move, branch-to-next
# ----------------------------------------------------------------------------
cat > "$TMP/t_dmd.asm" <<'EOF'
region text
dispatch:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		match x
			when 1 then
				goto .one
			when 2, 3 then // fast path
				goto .two_three
			else
				r0 = 0
				ret
		end
		.one:
		r0 = 10
		ret
		.two_three:
		r0 = 20
		ret
	end
end
emit text
EOF
cp "$TMP/t_dmd.asm" "$TMP/t_dmd.orig"

DMD_DIFF="$("$SAPPHIRE" advise --target sysv_x64 --diff "$TMP/t_dmd.asm")"
if echo "$DMD_DIFF" | grep -q '^+.*when 1 goto \.one$' \
	&& echo "$DMD_DIFF" | grep -q '^+.*when 2, 3 goto \.two_three // fast path$' \
	&& cmp -s "$TMP/t_dmd.asm" "$TMP/t_dmd.orig"; then
	ok "proven [direct-match-dispatch] --diff previews collapse without modifying file"
else
	fail "proven [direct-match-dispatch] --diff failed: $DMD_DIFF"
fi

"$SAPPHIRE" advise --target sysv_x64 --fix "$TMP/t_dmd.asm" >/dev/null
if grep -q $'^\t\t\twhen 1 goto \.one$' "$TMP/t_dmd.asm" \
	&& grep -q $'^\t\t\twhen 2, 3 goto \.two_three // fast path$' "$TMP/t_dmd.asm" \
	&& ! grep -q 'when .* then' "$TMP/t_dmd.asm" \
	&& "$SAPPHIRE" build --target sysv_x64 "$TMP/t_dmd.asm" -o "$TMP/t_dmd.bin" \
	&& "$SAPPHIRE" check --target sysv_x64 "$TMP/t_dmd.asm" >/dev/null \
	&& "$SAPPHIRE" check --target aapcs64 "$TMP/t_dmd.asm" >/dev/null; then
	ok "proven [direct-match-dispatch] --fix collapses arms, builds, and passes check on x64+a64"
else
	fail "proven [direct-match-dispatch] --fix failed: $(cat "$TMP/t_dmd.asm")"
fi

cat > "$TMP/t_rmov.asm" <<'EOF'
region text
rmov_fn:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		x = x
		r0 := x
		ret
	end

rmov_raw:
	mov rax, rax
	ret
end
emit text
EOF
cp "$TMP/t_rmov.asm" "$TMP/t_rmov.orig"

RMOV_DIFF="$("$SAPPHIRE" advise --target sysv_x64 --diff "$TMP/t_rmov.asm")"
if echo "$RMOV_DIFF" | grep -q '^-.*x = x$' \
	&& echo "$RMOV_DIFF" | grep -q '^-.*mov rax, rax$' \
	&& cmp -s "$TMP/t_rmov.asm" "$TMP/t_rmov.orig"; then
	ok "proven [redundant-move] --diff previews deleting self-copies without modifying file"
else
	fail "proven [redundant-move] --diff failed: $RMOV_DIFF"
fi

"$SAPPHIRE" advise --target sysv_x64 --fix "$TMP/t_rmov.asm" >/dev/null
if ! grep -q 'x = x' "$TMP/t_rmov.asm" \
	&& ! grep -q 'mov rax, rax' "$TMP/t_rmov.asm" \
	&& "$SAPPHIRE" build --target sysv_x64 "$TMP/t_rmov.asm" -o "$TMP/t_rmov.bin" \
	&& "$SAPPHIRE" check --target sysv_x64 "$TMP/t_rmov.asm" >/dev/null; then
	ok "proven [redundant-move] --fix deletes self-copies, builds, and passes check"
else
	fail "proven [redundant-move] --fix failed: $(cat "$TMP/t_rmov.asm")"
fi

# Conservative safety: inline label & cross-alias copy on aapcs64 must NOT be deleted by --fix
cat > "$TMP/t_rmov_safe.asm" <<'EOF'
region text
safe_alias:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		r0 = x
		ret
	end
end
emit text
EOF
cp "$TMP/t_rmov_safe.asm" "$TMP/t_rmov_safe.orig"
"$SAPPHIRE" advise --target aapcs64 --fix "$TMP/t_rmov_safe.asm" >/dev/null
if cmp -s "$TMP/t_rmov_safe.asm" "$TMP/t_rmov_safe.orig"; then
	ok "proven [redundant-move] --fix conservatively preserves cross-alias 'r0 = x' on aapcs64"
else
	fail "proven [redundant-move] --fix unexpectedly modified cross-alias copy"
fi

cat > "$TMP/t_b2n.asm" <<'EOF'
region text
b2n_raw:
	jmp .done
.done:
	ret
end
emit text
EOF
cp "$TMP/t_b2n.asm" "$TMP/t_b2n.orig"

B2N_DIFF="$("$SAPPHIRE" advise --target sysv_x64 --diff "$TMP/t_b2n.asm")"
if echo "$B2N_DIFF" | grep -q '^-.*jmp \.done$' \
	&& cmp -s "$TMP/t_b2n.asm" "$TMP/t_b2n.orig"; then
	ok "proven [branch-to-next] --diff previews deleting dead jmp without modifying file"
else
	fail "proven [branch-to-next] --diff failed: $B2N_DIFF"
fi

"$SAPPHIRE" advise --target sysv_x64 --fix "$TMP/t_b2n.asm" >/dev/null
if ! grep -q 'jmp \.done' "$TMP/t_b2n.asm" \
	&& "$SAPPHIRE" build --target sysv_x64 "$TMP/t_b2n.asm" -o "$TMP/t_b2n.bin" \
	&& "$SAPPHIRE" check --target sysv_x64 "$TMP/t_b2n.asm" >/dev/null; then
	ok "proven [branch-to-next] --fix deletes dead jmp, builds, and passes check (x64)"
else
	fail "proven [branch-to-next] --fix failed (x64): $(cat "$TMP/t_b2n.asm")"
fi

cat > "$TMP/t_b2n_a64.asm" <<'EOF'
region text
b2n_a64:
	b .done
.done:
	ret
end
emit text
EOF
"$SAPPHIRE" advise --target aapcs64 --fix "$TMP/t_b2n_a64.asm" >/dev/null
if ! grep -q 'b \.done' "$TMP/t_b2n_a64.asm" \
	&& "$SAPPHIRE" build --target aapcs64 "$TMP/t_b2n_a64.asm" -o "$TMP/t_b2n_a64.bin" \
	&& "$SAPPHIRE" check --target aapcs64 "$TMP/t_b2n_a64.asm" >/dev/null; then
	ok "proven [branch-to-next] --fix deletes dead b, builds, and passes check (a64)"
else
	fail "proven [branch-to-next] --fix failed (a64): $(cat "$TMP/t_b2n_a64.asm")"
fi

# Conservative safety: inline label on the jump line must NOT be deleted by --fix
cat > "$TMP/t_b2n_safe.asm" <<'EOF'
region text
b2n_inline: jmp .next
.next:
	ret
end
emit text
EOF
cp "$TMP/t_b2n_safe.asm" "$TMP/t_b2n_safe.orig"
"$SAPPHIRE" advise --target sysv_x64 --fix "$TMP/t_b2n_safe.asm" >/dev/null
if cmp -s "$TMP/t_b2n_safe.asm" "$TMP/t_b2n_safe.orig"; then
	ok "proven [branch-to-next] --fix conservatively preserves inline-labeled jump line"
else
	fail "proven [branch-to-next] --fix unexpectedly modified inline-labeled jump line"
fi

# ----------------------------------------------------------------------------
# 19. Tier-2: abi-div-clobber (abi.arg1/abi.arg2 read after x86 div/idiv)
# ----------------------------------------------------------------------------
cat > "$TMP/t_div_clob_w64.asm" <<'EOF'
region rodata
tbl:
	qword 0
end

region text
bad_div_w64:
	do
		let a0 @ abi.arg0, lut @ abi.arg1, val @ abi.arg2, hundred @ abi.t1
		addr @lut, tbl
		hundred = 100
		if_arch aarch64
			udiv @a0, @val, @hundred
		elseif_arch x86_64
			mov rax, @val
			xor edx, edx
			div @hundred
			nop // No operand storage; the implicit RDX hazard must survive.
			mov @a0, rdx
			mov @val, rax
		end
		a0 += lut
		ret
	end
end
emit rodata
emit text
EOF

OUT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_div_clob_w64.asm")"
if echo "$OUT" | grep -q '\[abi-div-clobber\]' && echo "$OUT" | grep -q 'rdx on x86-64'; then
	ok "rule [abi-div-clobber] fires on win64_x64 when abi.arg1 alias is read after x86 div"
else
	fail "rule [abi-div-clobber] failed on win64_x64: $OUT"
fi

OUT="$("$SAPPHIRE" advise --target aapcs64 --lint "$TMP/t_div_clob_w64.asm")"
if ! echo "$OUT" | grep -q '\[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] is silent on aapcs64"
else
	fail "rule [abi-div-clobber] unexpectedly fired on aapcs64: $OUT"
fi

cat > "$TMP/t_div_clob_sysv.asm" <<'EOF'
region rodata
tbl:
	qword 0
end

region text
bad_div_sysv:
	do
		let a0 @ abi.arg0, val @ abi.arg1, lut @ abi.arg2, hundred @ abi.t1
		addr @lut, tbl
		hundred = 100
		if_arch aarch64
			udiv @a0, @val, @hundred
		else
			mov rax, @val
			xor edx, edx
			div @hundred
			mov @a0, rdx
			mov @val, rax
		end
		a0 += lut
		ret
	end
end
emit rodata
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_div_clob_sysv.asm")"
if echo "$OUT" | grep -q '\[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] fires on sysv_x64 (abi.arg2) and handles if_arch aarch64 ... else div"
else
	fail "rule [abi-div-clobber] failed on sysv_x64 / else arm: $OUT"
fi

cat > "$TMP/t_div_clob_comment.asm" <<'EOF'
region rodata
tbl:
	qword 0
end

region text
ok_comment:
	do
		let a0 @ abi.arg0, lut @ abi.arg1, val @ abi.arg2, hundred @ abi.t1
		addr @lut, tbl
		hundred = 100
		if_arch aarch64
			udiv @a0, @val, @hundred
		elseif_arch x86_64
			mov rax, @val
			xor edx, edx
			div @hundred
			mov @a0, rdx
			mov @val, rax
		end
		a0 += 1 // mention lut in comment only
		ret
	end
end
emit rodata
emit text
EOF

OUT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_div_clob_comment.asm")"
if ! echo "$OUT" | grep -q '\[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] ignores alias mentions inside inline // comments"
else
	fail "rule [abi-div-clobber] falsely fired on inline comment: $OUT"
fi

cat > "$TMP/t_div_clob_x86arm.asm" <<'EOF'
region rodata
tbl:
	qword 0
end

region text
bad_x86arm:
	do
		let a0 @ abi.arg0, lut @ abi.arg1, val @ abi.arg2, hundred @ abi.t1
		addr @lut, tbl
		hundred = 100
		if_arch aarch64
			udiv @a0, @val, @hundred
		elseif_arch x86_64
			mov rax, @val
			xor edx, edx
			div @hundred
			mov @a0, @lut
		end
		ret
	end
end
emit rodata
emit text
EOF

OUT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_div_clob_x86arm.asm")"
if echo "$OUT" | grep -q '\[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] catches x86-arm read of clobbered alias after div"
else
	fail "rule [abi-div-clobber] missed x86-arm read after div: $OUT"
fi

cat > "$TMP/t_div_clob_loop.asm" <<'EOF'
region rodata
tbl:
	qword 0
end

region text
bad_loop:
	do
		let a0 @ abi.arg0, lut @ abi.arg1, val @ abi.arg2, hundred @ abi.t1
		addr @lut, tbl
		hundred = 100
		while val >=u 100 do
			a0 += lut
			if_arch aarch64
				udiv @val, @val, @hundred
			elseif_arch x86_64
				mov rax, @val
				xor edx, edx
				div @hundred
				mov @val, rax
			end
		end
		ret
	end
end
emit rodata
emit text
EOF

OUT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_div_clob_loop.asm")"
if echo "$OUT" | grep -q '\[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] catches while loop back-edge read before div"
else
	fail "rule [abi-div-clobber] missed while loop back-edge read: $OUT"
fi

cat > "$TMP/t_div_clob_ignore.asm" <<'EOF'
region rodata
tbl:
	qword 0
end

region text
ignore_once:
	do
		let a0 @ abi.arg0, lut @ abi.arg1, val @ abi.arg2, hundred @ abi.t1
		addr @lut, tbl
		hundred = 100
		if_arch aarch64
			udiv @val, @val, @hundred
		elseif_arch x86_64
			mov rax, @val
			xor edx, edx
			div @hundred
			mov @val, rax
		end
		a0 += lut // advise:ignore abi-div-clobber
		a0 += lut
		ret
	end
end
emit rodata
emit text
EOF

OUT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_div_clob_ignore.asm")"
if echo "$OUT" | grep -q ':21:1 \[abi-div-clobber\]' && ! echo "$OUT" | grep -q ':20:1 \[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] // advise:ignore suppresses only annotated line and catches second read"
else
	fail "rule [abi-div-clobber] // advise:ignore behavior wrong: $OUT"
fi

cat > "$TMP/t_div_clob_ok.asm" <<'EOF'
region rodata
tbl:
	qword 0
end

region text
ok_div:
	do
		let a0 @ abi.arg0, q @ abi.arg1, val @ abi.arg2, lut @ abi.arg3
		let hundred @ abi.t1
		addr @lut, tbl
		hundred = 100
		if_arch aarch64
			udiv @q, @val, @hundred
			mov @val, @q
		elseif_arch x86_64
			mov rax, @val
			xor edx, edx
			div @hundred
			mov @a0, rdx
			mov @val, rax
		end
		a0 += lut
		q = 0
		a0 += q
		a0 += val
		ret
	end
end
emit rodata
emit text
EOF

OUT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_div_clob_ok.asm")"
if ! echo "$OUT" | grep -q '\[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] does not fire when restored in x86 arm or reassigned before read"
else
	fail "rule [abi-div-clobber] falsely fired on clean routine: $OUT"
fi

# ----------------------------------------------------------------------------
# 21. Milestone 1A Regressions: dead-import include, hydro Type.method, abi-div-clobber
# ----------------------------------------------------------------------------
cat > "$TMP/t_inc_helper.asm" <<'EOF'
region text
helper_exit:
	do
		let r0 @ abi.ret0
		r0 = lsys.SYS_EXIT
		ret
	end
end
EOF

cat > "$TMP/t_inc_root.asm" <<'EOF'
import "std/abi/linux.asm" as lsys
import "std/abi/darwin.asm" as dsys
include once "t_inc_helper.asm"
emit t_inc_helper.text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_inc_root.asm")"
if echo "$OUT" | grep -q "\[dead-import\]" && echo "$OUT" | grep -q "'dsys'" && ! echo "$OUT" | grep -q "'lsys'"; then
	ok "rule 4 [dead-import] respects include-unit usage (lsys live, dsys dead)"
else
	fail "rule 4 [dead-import] include-unit check failed: $OUT"
fi

cat > "$TMP/t_hydro_method.asm" <<'EOF'
// hydro: function Camera.perspective(self: *Camera)
contract Camera__perspective
	inputs    abi.arg0
	outputs   none
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function Camera.foo(self: *Camera)
contract Camera__bar
	inputs    abi.arg0
	outputs   none
	clobbers  flags
	stack_max 0
	stack_net 0
end

region text
Camera__perspective:
	do
		ret
	end
Camera__bar:
	do
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_hydro_method.asm")"
if echo "$OUT" | grep -q "'Camera.foo'" && ! echo "$OUT" | grep -q "'Camera.perspective'"; then
	ok "rule 6 [hydro-annotation-drift] matches Type.method to Type__method while flagging real mismatch"
else
	fail "rule 6 [hydro-annotation-drift] Type.method check failed: $OUT"
fi

cat > "$TMP/t_div_livein.asm" <<'EOF'
region text
livein_sysv:
	do
		let a0 @ abi.arg0, d @ abi.arg1, live @ abi.arg2
		if_arch x86_64
			mov rax, @a0
			xor edx, edx
			div @d
			mov @a0, rax
		elseif_arch aarch64
			nop
		end
		a0 += live
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_div_livein.asm")"
if echo "$OUT" | grep -q '\[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] catches live-in abi.arg2 read after div without prior mention (sysv_x64)"
else
	fail "rule [abi-div-clobber] missed live-in abi.arg2 on sysv_x64: $OUT"
fi

cat > "$TMP/t_div_livein_w64.asm" <<'EOF'
region text
livein_w64:
	do
		let a0 @ abi.arg0, live @ abi.arg1, d @ abi.arg2
		if_arch x86_64
			mov rax, @a0
			xor edx, edx
			div @d
			mov @a0, rax
		elseif_arch aarch64
			nop
		end
		a0 += live
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_div_livein_w64.asm")"
if echo "$OUT" | grep -q '\[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] catches live-in abi.arg1 read after div without prior mention (win64_x64)"
else
	fail "rule [abi-div-clobber] missed live-in abi.arg1 on win64_x64: $OUT"
fi

cat > "$TMP/t_div_phys_restore.asm" <<'EOF'
region text
phys_restore:
	do
		let a0 @ abi.arg0, d @ abi.arg1, x @ abi.arg2
		if_arch x86_64
			mov rax, @a0
			cqo
			idiv @d
			xor edx, edx
		elseif_arch aarch64
			nop
		end
		a0 += x
		if_arch x86_64
			mov rax, @a0
			cwd
			mov rdx, rax
		elseif_arch aarch64
			nop
		end
		a0 += x
		if_arch x86_64
			mov rax, @a0
			mul @d
			sub edx, edx
		elseif_arch aarch64
			nop
		end
		a0 += x
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_div_phys_restore.asm")"
if ! echo "$OUT" | grep -q '\[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] clears clobber on physical rdx/edx restore (xor/mov/sub)"
else
	fail "rule [abi-div-clobber] falsely fired after physical rdx/edx restore: $OUT"
fi

cat > "$TMP/t_div_mul_ops.asm" <<'EOF'
region text
one_op_mul:
	do
		let a0 @ abi.arg0, d @ abi.arg1, live @ abi.arg2
		if_arch x86_64
			mov rax, @a0
			mul @d
		elseif_arch aarch64
			nop
		end
		a0 += live
		ret
	end
one_op_imul:
	do
		let a0 @ abi.arg0, d @ abi.arg1, live @ abi.arg2
		if_arch x86_64
			mov rax, @a0
			imul @d
		elseif_arch aarch64
			nop
		end
		a0 += live
		ret
	end
two_op_imul_ok:
	do
		let a0 @ abi.arg0, d @ abi.arg1, live @ abi.arg2
		if_arch x86_64
			mov rax, @a0
			imul rax, @d
			imul rax, @d, 3
		elseif_arch aarch64
			nop
		end
		a0 += live
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_div_mul_ops.asm")"
CNT="$(echo "$OUT" | grep -c '\[abi-div-clobber\]' || true)"
if [ "$CNT" -eq 2 ] && echo "$OUT" | grep -q ':11:1 \[abi-div-clobber\]' && echo "$OUT" | grep -q ':23:1 \[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] flags 1-op mul/imul and ignores 2/3-op imul"
else
	fail "rule [abi-div-clobber] mul/imul check failed (cnt=$CNT): $OUT"
fi

cat > "$TMP/t_div_port_ident_and_partial.asm" <<'EOF'
region text
port_ident_ok:
	do
		let a0 @ abi.arg0, cwd @ abi.arg1, live @ abi.arg2
		cwd = a0
		a0 += live
		ret
	end
partial_dl_clob:
	do
		let a0 @ abi.arg0, d @ abi.arg1, live @ abi.arg2
		if_arch x86_64
			mov rax, @a0
			xor edx, edx
			div @d
			mov dl, 0
		elseif_arch aarch64
			nop
		end
		a0 += live
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_div_port_ident_and_partial.asm")"
CNT="$(echo "$OUT" | grep -c '\[abi-div-clobber\]' || true)"
if [ "$CNT" -eq 1 ] && echo "$OUT" | grep -q ':20:1 \[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] ignores portable cwd/mul idents and does not clear clobber on partial dl/dx write"
else
	fail "rule [abi-div-clobber] portable-ident/partial-width check failed (cnt=$CNT): $OUT"
fi

# ----------------------------------------------------------------------------
# 22. Milestone C (1B) Regressions: Uncapped CFG dataflow [abi-div-clobber]
# ----------------------------------------------------------------------------

# 22a. 6+ abi.arg2 aliases in one routine (exceeding old 4-alias cap)
cat > "$TMP/t_div_many_aliases.asm" <<'EOF'
region text
many_aliases:
	do
		let a0 @ abi.arg0, d @ abi.arg1
		let r1 @ abi.arg2, r2 @ abi.arg2, r3 @ abi.arg2
		let r4 @ abi.arg2, r5 @ abi.arg2, r6 @ abi.arg2
		if_arch x86_64
			mov rax, @a0
			xor edx, edx
			div @d
			mov @a0, rax
		elseif_arch aarch64
			nop
		end
		a0 += r6
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_div_many_aliases.asm")"
CNT="$(echo "$OUT" | grep -c '\[abi-div-clobber\]' || true)"
if [ "$CNT" -eq 1 ] && echo "$OUT" | grep -q ':15:1 \[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] uncapped: tracks 6+ abi.arg2 aliases in one routine"
else
	fail "rule [abi-div-clobber] 6+ aliases test failed (cnt=$CNT): $OUT"
fi

# 22b. 70+ nested if blocks (exceeding old 64-block cap)
{
	echo "region text"
	echo "deep_nest:"
	echo "	do"
	echo "		let a0 @ abi.arg0, d @ abi.arg1, live @ abi.arg2"
	for k in $(seq 1 70); do
		echo "		if a0 ~= 0 then"
	done
	echo "			if_arch x86_64"
	echo "				mov rax, @a0"
	echo "				xor edx, edx"
	echo "				div @d"
	echo "				mov @a0, rax"
	echo "			elseif_arch aarch64"
	echo "				nop"
	echo "			end"
	echo "			a0 += live"
	for k in $(seq 1 70); do
		echo "		end"
	done
	echo "		ret"
	echo "	end"
	echo "end"
	echo "emit text"
} > "$TMP/t_div_deep_nest.asm"

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_div_deep_nest.asm")"
CNT="$(echo "$OUT" | grep -c '\[abi-div-clobber\]' || true)"
if [ "$CNT" -eq 1 ]; then
	ok "rule [abi-div-clobber] uncapped: handles 70+ nested if blocks cleanly"
else
	fail "rule [abi-div-clobber] 70+ nested if blocks failed (cnt=$CNT): $OUT"
fi

# 22c. Complex goto back-edge flowing div clobber to an earlier read
cat > "$TMP/t_div_goto_backedge.asm" <<'EOF'
region text
goto_backedge:
	do
		let a0 @ abi.arg0, d @ abi.arg1, live @ abi.arg2
		.again:
		a0 += live
		if a0 == 0 then
			goto .done
		end
		if_arch x86_64
			mov rax, @a0
			xor edx, edx
			div @d
			mov @a0, rax
		elseif_arch aarch64
			nop
		end
		goto .again
		.done:
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_div_goto_backedge.asm")"
CNT="$(echo "$OUT" | grep -c '\[abi-div-clobber\]' || true)"
if [ "$CNT" -eq 1 ] && echo "$OUT" | grep -q ':6:1 \[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] CFG back-edge catches goto loop read before div"
else
	fail "rule [abi-div-clobber] goto back-edge test failed (cnt=$CNT): $OUT"
fi

# 22d. Bare write-only destination `mov @rem:32, edx` extracts remainder without false positive
cat > "$TMP/t_div_rem_extract.asm" <<'EOF'
region text
extract_rem:
	do
		let a0 @ abi.arg0, d @ abi.arg1, rem @ abi.arg2
		if_arch x86_64
			mov rax, @a0
			xor edx, edx
			div @d
			mov @rem:32, edx
		elseif_arch aarch64
			nop
		end
		a0 += rem
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_div_rem_extract.asm")"
if ! echo "$OUT" | grep -q '\[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] allows bare write-only dest mov @rem:32, edx remainder extract"
else
	fail "rule [abi-div-clobber] falsely fired on mov @rem:32, edx: $OUT"
fi

cat > "$TMP/t_div_across_call.asm" <<'EOF'
region text
nop_helper:
	do
		ret
	end
div_then_call:
	do
		let a0 @ abi.arg0, d @ abi.arg1, live @ abi.arg2
		if_arch x86_64
			mov rax, @a0
			xor edx, edx
			div @d
			mov @a0, rax
		elseif_arch aarch64
			nop
		end
		invoke nop_helper
		a0 += live
		ret
	end
end
emit text
EOF

OUT="$("$SAPPHIRE" advise --target sysv_x64 --lint "$TMP/t_div_across_call.asm")"
if echo "$OUT" | grep -q '\[abi-div-clobber\]'; then
	ok "rule [abi-div-clobber] propagates clobber state across CFM_CALL (div -> invoke -> read)"
else
	fail "rule [abi-div-clobber] dropped clobber across invoke: $OUT"
fi

# ----------------------------------------------------------------------------
# 23. #278: statement-level raw physical ABI register hazards
# ----------------------------------------------------------------------------
cat > "$TMP/t_reg_clob_raw.asm" <<'EOF'
region text
raw_clob_rcx:
	do
		let m @ abi.arg0, q @ abi.ret0, v @ abi.arg1
		if_arch x86_64
			mov rcx, @v
			mov @q, @m
		elseif_arch aarch64
			nop
		end
		ret
	end
end
emit text
EOF
OUT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_reg_clob_raw.asm")"
if echo "$OUT" | grep -q ':7:1 \[abi-reg-clobber\]'; then
	ok "rule [abi-reg-clobber] catches raw rcx clobber before later @abi.arg0 read"
else
	fail "rule [abi-reg-clobber] missed raw rcx clobber: $OUT"
fi

cat > "$TMP/t_reg_clob_clean.asm" <<'EOF'
region text
raw_clean_rcx:
	do
		let m @ abi.arg0, q @ abi.ret0, v @ abi.arg1
		if_arch x86_64
			mov rcx, @v
			mov @m, @v
			mov @q, @m
		elseif_arch aarch64
			nop
		end
		ret
	end
end
emit text
EOF
OUT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_reg_clob_clean.asm")"
if ! echo "$OUT" | grep -q '\[abi-reg-clobber\]'; then
	ok "rule [abi-reg-clobber] clears hazard after whole alias redefinition"
else
	fail "rule [abi-reg-clobber] false positive after redefinition: $OUT"
fi

cat > "$TMP/t_reg_clob_partial.asm" <<'EOF'
region text
raw_partial_rcx:
	do
		let m @ abi.arg0, q @ abi.ret0
		if_arch x86_64
			mov rcx, 1
			mov cl, 2
			mov @q, @m
		elseif_arch aarch64
			nop
		end
		ret
	end
end
emit text
EOF
OUT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_reg_clob_partial.asm")"
if echo "$OUT" | grep -q '\[abi-reg-clobber\]'; then
	ok "rule [abi-reg-clobber] partial cl write does not restore clobbered rcx alias"
else
	fail "rule [abi-reg-clobber] lost partial-write hazard: $OUT"
fi

cat > "$TMP/t_reg_clob_pop.asm" <<'EOF'
region text
raw_pop_restore:
	do
		let a0 @ abi.arg0, q @ abi.ret0, v @ abi.arg1
		if_arch x86_64
			push rcx
			mov rcx, @v
			shl @q, cl
			pop rcx
		elseif_arch aarch64
			nop
		end
		q += a0
		ret
	end
end
emit text
EOF
OUT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_reg_clob_pop.asm")"
if ! echo "$OUT" | grep -q '\[abi-reg-clobber\]'; then
	ok "rule [abi-reg-clobber] clears push/pop restoration of rcx alias"
else
	fail "rule [abi-reg-clobber] false positive after pop restore: $OUT"
fi

cat > "$TMP/t_reg_clob_implicit.asm" <<'EOF'
region text
raw_implicit_rax:
	do
		let out @ abi.ret0, one @ abi.arg1
		if_arch x86_64
			mov rax, @one
			imul @one
			mov @out, rax
		elseif_arch aarch64
			nop
		end
		ret
	end
end
emit text
EOF
OUT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_reg_clob_implicit.asm")"
if ! echo "$OUT" | grep -q ':8:1 \[abi-reg-clobber\]'; then
	ok "rule [abi-reg-clobber] ignores value extracts/redefinitions after implicit rax writes"
else
	fail "rule [abi-reg-clobber] false positive on implicit rax extract: $OUT"
fi

cat > "$TMP/t_reg_clob_guard.asm" <<'EOF'
region text
raw_branch:
	do
		let m @ abi.arg0, q @ abi.ret0, v @ abi.arg1
		if_arch x86_64
			mov rcx, @v
		elseif_arch aarch64
			nop
		end
		if m == 0 then
			m = v
		end
		q = m
		ret
	end
end
emit text
EOF
OUT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_reg_clob_guard.asm")"
if echo "$OUT" | grep -q '\[abi-reg-clobber\]'; then
	ok "rule [abi-reg-clobber] treats partial conditional redefinition as may-clobbered"
else
	fail "rule [abi-reg-clobber] missed guarded/branched hazard: $OUT"
fi

cat > "$TMP/t_sysv_reg_guard.asm" <<'EOF'
region text
unguarded:
	do
		if_arch x86_64
			mov rdi, rsi
		elseif_arch aarch64
			nop
		end
		ret
	end
guarded:
	do
		if_arch x86_64
			if_abi win64_x64
				mov rcx, rdx
			else
				mov rdi, rsi
			end
		elseif_arch aarch64
			nop
		end
		ret
	end
end
emit text
EOF
OUT_DEFAULT="$("$SAPPHIRE" advise --target win64_x64 --lint "$TMP/t_sysv_reg_guard.asm")"
OUT="$("$SAPPHIRE" advise --target win64_x64 --lint --intent "$TMP/t_sysv_reg_guard.asm")"
CNT="$(echo "$OUT" | grep -c '\[abi-unguarded-sysv-reg\]' || true)"
if echo "$OUT_DEFAULT" | grep -q '\[abi-unguarded-sysv-reg\]'; then
	fail "rule [abi-unguarded-sysv-reg] must remain opt-in under --intent"
else
	ok "rule [abi-unguarded-sysv-reg] stays silent in default lint mode"
fi
if [ "$CNT" -eq 1 ] && echo "$OUT" | grep -q ':5:1 \[abi-unguarded-sysv-reg\]'; then
	ok "rule [abi-unguarded-sysv-reg] catches unguarded rdi/rsi and accepts if_abi guard"
else
	fail "rule [abi-unguarded-sysv-reg] guard behavior failed (count=$CNT): $OUT"
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
