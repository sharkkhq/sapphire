#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

fail() { echo "  [FAIL] $*" >&2; exit 1; }
pass() { echo "  [PASS] $*"; }

cat > "$TMP/api.asm" <<'EOF'
module_version 1, 0, 0
// hydro: function typed(a: u32, b: *u8): u32
contract typed
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_args 8
	stack_net 0
end
contract words
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_args 3 * abi.PTR_SIZE
	stack_net 0
end
contract wide
	outputs abi.ret0, edx
	clobbers abi.volatile_gp, flags
	stack_args 0
	stack_net 0
end
contract sret
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_args 8
	stack_net -4
end
contract unknown
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
if_arch x86
region text, exec, align=16
typed:
	mov eax, 0
	ret
words:
	mov eax, 0
	ret
wide:
	xor eax, eax
	xor edx, edx
	ret
sret:
	mov eax, [esp + 4]
	ret 4
unknown:
	ret
end
end
EOF

for tgt in sysv_x86 win32_x86; do
	hdr="$TMP/${tgt}.h"
	def="$TMP/${tgt}.def"
	obj="$TMP/${tgt}.o"
	syms=typed,words,wide
	"$SAPPHIRE" export --target "$tgt" --header "$hdr" --def "$def" \
		"$TMP/api.asm::$syms" -o "$obj" \
		|| fail "$tgt: export failed"
	test -s "$obj" || fail "$tgt: object is empty"
	grep -Eq '^uint32_t typed\(uint32_t a, uint8_t \*b\);$' "$hdr" \
		|| fail "$tgt: explicit Hydro prototype was not emitted"
	grep -Eq '^uint32_t words\(uint32_t arg0, uint32_t arg1, uint32_t arg2\);$' "$hdr" \
		|| fail "$tgt: stack-word fallback prototype is not uint32_t based"
	grep -Eq '^uint64_t wide\(void\);$' "$hdr" \
		|| fail "$tgt: edx:eax pair is not represented as uint64_t"
	for sym in ${syms//,/ }; do
		grep -Eq "^[[:space:]]*${sym}[[:space:]]*$" "$def" \
			|| fail "$tgt: --def does not retain plain name $sym"
	done
	cc -std=c99 -Wall -Wextra -Werror -include "$hdr" -fsyntax-only -x c /dev/null \
		|| fail "$tgt: generated header is not valid C99 (32-bit)"
	pass "$tgt: C-ABI validation, prototypes, stack words, edx:eax, sret and .def names"
done

for bad in unknown sret; do
	if "$SAPPHIRE" export --target sysv_x86 --header "$TMP/bad.h" \
		"$TMP/api.asm::$bad" -o "$TMP/bad.o" >"$TMP/bad.err" 2>&1; then
		fail "sysv_x86 --header accepted unrepresentable '$bad'"
	fi
	grep -qi 'cannot represent.*C prototype\|unknown\|unrepresentable' "$TMP/bad.err" \
		|| fail "sysv_x86 --header failure lacks diagnostic"
done
pass "sysv_x86 rejects ambiguous signatures and hidden pointer inference"

cat > "$TMP/uncontracted.asm" <<'EOF'
region text, exec
plain:
	ret
end
EOF
"$SAPPHIRE" export --target sysv_x86 "$TMP/uncontracted.asm::plain" -o "$TMP/plain.o"
test -s "$TMP/plain.o" || fail "sysv_x86 uncontracted symbol export changed"
pass "sysv_x86 retains uncontracted export when --header is absent"

cat > "$TMP/legacy.asm" <<'EOF'
// hydro: function legacy(a: u64): u64
contract legacy
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
region text, exec
legacy:
	mov eax, 0
	ret
end
EOF
"$SAPPHIRE" export --target sysv_x64 --header "$TMP/legacy.h" "$TMP/legacy.asm::legacy" -o "$TMP/legacy.o"
grep -Eq '^uint64_t legacy\(uint64_t a\);$' "$TMP/legacy.h" \
	|| fail "64-bit Hydro prototype changed"
pass "sysv_x64 header output remains unchanged"

cat > "$TMP/violated.asm" <<'EOF'
module_version 1, 0, 0
contract liar
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_args 0
	stack_net 0
end
if_arch x86
region text, exec
liar:
	xor esi, esi
	ret
end
end
EOF

for tgt in sysv_x86 win32_x86; do
	viol_out="$TMP/violated_${tgt}.o"
	viol_hdr="$TMP/violated_${tgt}.h"
	viol_def="$TMP/violated_${tgt}.def"
	viol_asm="$TMP/violated_${tgt}.asm"
	if "$SAPPHIRE" export --target "$tgt" --header "$viol_hdr" --def "$viol_def" \
		--emit-asm "$viol_asm" "$TMP/violated.asm::liar" -o "$viol_out" \
		>"$TMP/violated_${tgt}.err" 2>&1; then
		fail "$tgt: export accepted a VIOLATED contract"
	fi
	grep -q '\[VIOLATED\].*liar' "$TMP/violated_${tgt}.err" \
		|| fail "$tgt: export violation lacks verifier diagnostic"
	grep -q 'export refused' "$TMP/violated_${tgt}.err" \
		|| fail "$tgt: export violation lacks refusal diagnostic"
	for output in "$viol_out" "$viol_hdr" "$viol_def" "$viol_asm"; do
		test ! -e "$output" || fail "$tgt: VIOLATED export wrote $output"
	done

	printf 'keep' > "$viol_out"
	if "$SAPPHIRE" export --target "$tgt" "$TMP/violated.asm::liar" -o "$viol_out" \
		>"$TMP/violated_stale_${tgt}.err" 2>&1; then
		fail "$tgt: refused export unexpectedly succeeded with stale output present"
	fi
	[ "$(cat "$viol_out")" = keep ] || fail "$tgt: refused export changed pre-existing output"

	"$SAPPHIRE" export --target "$tgt" --allow-contract-violations \
		"$TMP/violated.asm::liar" -o "$TMP/allowed_${tgt}.o" \
		>"$TMP/allowed_${tgt}.err" 2>&1
	test -s "$TMP/allowed_${tgt}.o" || fail "$tgt: explicit VIOLATED override emitted no object"
	grep -q '\[VIOLATED\].*liar' "$TMP/allowed_${tgt}.err" \
		|| fail "$tgt: override hid VIOLATED diagnostic"

	aux_hdr="$TMP/aux_${tgt}.h"
	aux_def="$TMP/aux_${tgt}.def"
	aux_asm="$TMP/aux_${tgt}.asm"
	"$SAPPHIRE" export --target "$tgt" --header "$aux_hdr" --def "$aux_def" \
		--emit-asm "$aux_asm" "$TMP/api.asm::typed"
	for output in "$aux_hdr" "$aux_def" "$aux_asm"; do
		test -s "$output" || fail "$tgt: generated-only export omitted $output"
	done
	pass "$tgt: VIOLATED contracts are atomic, overridable, and generated-only output is verified"
done

echo "=== ALL I386 EXPORT CHECKS PASSED ==="
