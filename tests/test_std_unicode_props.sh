#!/usr/bin/env bash
# tests/test_std_unicode_props.sh — Issue #176 verification:
#   - 0-byte import & opt-in region rodata_props / text_props isolation
#   - 5-ABI checks (sysv_x64, aapcs64, darwin_a64, darwin_x64, win64_a64) with 0 findings on emitted props
#   - ./hydro check importing std/unicode.hydro
#   - Dual-arch (sysv_x64 + aapcs64) runtime tests:
#     * ASCII, Latin-Extended, Greek, Cyrillic, CJK, astral Emoji, Private Use, Surrogates,
#       Unassigned, Combining Marks (Mn/Mc/Me), Connectors (Pc), Currency (Sc), Whitespace,
#       ID_Start, ID_Continue
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

PROPS_ABIS="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_a64"
MOD="std/unicode.hydro"

TMP="$(mktemp -d /tmp/opencode/test_std_unicode_props.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/unicode.hydro" as u
EOF
for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_a64; do
	"$KY" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
if grep -qE '^\s*(syscall|svc|sys_trap)\b' "$ROOT/$MOD"; then
	echo "FAIL: $MOD contains OS syscall/svc/sys_trap"
	exit 1
fi
echo "PASS: 0-byte import; Layer 1 pure."

echo "=== 2. Emitted Props Check (--no-simd --pin-safe --contracts) ==="
cat > "$TMP/emit_props.asm" <<'EOF'
import "std/unicode.hydro" as u
org 0x400000
emit u.rodata_props
emit u.text_props
EOF
out=$("$KY" check --target "$PROPS_ABIS" --no-simd --pin-safe --contracts "$TMP/emit_props.asm" 2>&1)
for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_a64; do
	summary=$(printf '%s\n' "$out" | awk -v t="# target: $tgt" '
		$0 == t { in_t = 1; next }
		/^# target: / { in_t = 0 }
		in_t && /^# check summary:/ { print }
	')
	if ! printf '%s\n' "$summary" | grep -q '5 proven, 0 violated, 0 unproven, 0 findings'; then
		echo "FAIL [$tgt]: $summary"
		printf '%s\n' "$out"
		exit 1
	fi
	echo "PASS [$tgt]: $summary"
done

echo "=== 3. Hydro FFI Check ==="
cat > "$TMP/hydro_imp.hydro" <<'EOF'
import "std/unicode.hydro" as u

function main(): i32
	return 0
end
EOF
hydro_out=$("$HYDRO" check "$TMP/hydro_imp.hydro" 2>&1)
if [ "$hydro_out" != "ok" ]; then
	echo "FAIL: ./hydro check returned: $hydro_out"
	exit 1
fi
echo "PASS: ./hydro check -> ok."

echo "=== 4. Dual-Arch Linux Runtime Test (sysv_x64 + aapcs64) ==="
cat > "$TMP/test_uprops_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/unicode.hydro" as u

VADDR = 0x400000
org VADDR

emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

contract exit_with
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

exit_with:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

_start:
	do
		let a0 @ abi.arg0
		let r0 @ abi.ret0

		// 1. ASCII General Categories & Properties
		// 'A' (0x41) -> GC_LU, id_start=1, id_continue=1, ws=0, emoji=0
		a0 = 0x41
		invoke u.unicode_general_category
		if r0 ~= u.GC_LU then
			a0 = 1
			invoke exit_with
		end
		a0 = 0x41
		invoke u.unicode_is_id_start
		if r0 ~= 1 then
			a0 = 2
			invoke exit_with
		end
		a0 = 0x41
		invoke u.unicode_is_emoji
		if r0 ~= 0 then
			a0 = 3
			invoke exit_with
		end

		// 'z' (0x7A) -> GC_LL
		a0 = 0x7A
		invoke u.unicode_general_category
		if r0 ~= u.GC_LL then
			a0 = 4
			invoke exit_with
		end

		// '5' (0x35) -> GC_ND, id_start=0, id_continue=1, emoji=1
		a0 = 0x35
		invoke u.unicode_general_category
		if r0 ~= u.GC_ND then
			a0 = 5
			invoke exit_with
		end
		a0 = 0x35
		invoke u.unicode_is_id_start
		if r0 ~= 0 then
			a0 = 6
			invoke exit_with
		end
		a0 = 0x35
		invoke u.unicode_is_id_continue
		if r0 ~= 1 then
			a0 = 7
			invoke exit_with
		end

		// '_' (0x5F) -> GC_PC, id_start=0, id_continue=1
		a0 = 0x5F
		invoke u.unicode_general_category
		if r0 ~= u.GC_PC then
			a0 = 8
			invoke exit_with
		end
		a0 = 0x5F
		invoke u.unicode_is_id_start
		if r0 ~= 0 then
			a0 = 9
			invoke exit_with
		end
		a0 = 0x5F
		invoke u.unicode_is_id_continue
		if r0 ~= 1 then
			a0 = 10
			invoke exit_with
		end

		// '$' (0x24) -> GC_SC
		a0 = 0x24
		invoke u.unicode_general_category
		if r0 ~= u.GC_SC then
			a0 = 11
			invoke exit_with
		end

		// 2. Latin-Extended: U+00C9 ('É' -> GC_LU), U+00DF ('ß' -> GC_LL), U+00A0 (NBSP -> GC_ZS, ws=1), U+00B7 (Other_ID_Continue)
		a0 = 0x00C9
		invoke u.unicode_general_category
		if r0 ~= u.GC_LU then
			a0 = 12
			invoke exit_with
		end
		a0 = 0x00C9
		invoke u.unicode_is_id_start
		if r0 ~= 1 then
			a0 = 13
			invoke exit_with
		end

		a0 = 0x00DF
		invoke u.unicode_general_category
		if r0 ~= u.GC_LL then
			a0 = 14
			invoke exit_with
		end

		a0 = 0x00A0
		invoke u.unicode_general_category
		if r0 ~= u.GC_ZS then
			a0 = 15
			invoke exit_with
		end
		a0 = 0x00A0
		invoke u.unicode_is_whitespace
		if r0 ~= 1 then
			a0 = 16
			invoke exit_with
		end

		a0 = 0x00B7
		invoke u.unicode_is_id_continue
		if r0 ~= 1 then
			a0 = 17
			invoke exit_with
		end

		// 3. Greek & Cyrillic: U+0391 ('Α' -> GC_LU), U+03B1 ('α' -> GC_LL), U+0414 ('Д' -> GC_LU), U+0436 ('ж' -> GC_LL)
		movi @a0, 0x0391
		invoke u.unicode_general_category
		if r0 ~= u.GC_LU then
			a0 = 18
			invoke exit_with
		end
		movi @a0, 0x03B1
		invoke u.unicode_general_category
		if r0 ~= u.GC_LL then
			a0 = 19
			invoke exit_with
		end
		movi @a0, 0x0414
		invoke u.unicode_general_category
		if r0 ~= u.GC_LU then
			a0 = 20
			invoke exit_with
		end
		movi @a0, 0x0436
		invoke u.unicode_is_id_start
		if r0 ~= 1 then
			a0 = 21
			invoke exit_with
		end

		// 4. CJK & Ideographic Space: U+4E2D ('中' -> GC_LO, id_start=1), U+3000 (GC_ZS, ws=1)
		movi @a0, 0x4E2D
		invoke u.unicode_general_category
		if r0 ~= u.GC_LO then
			a0 = 22
			invoke exit_with
		end
		movi @a0, 0x4E2D
		invoke u.unicode_is_id_start
		if r0 ~= 1 then
			a0 = 23
			invoke exit_with
		end
		movi @a0, 0x3000
		invoke u.unicode_is_whitespace
		if r0 ~= 1 then
			a0 = 24
			invoke exit_with
		end

		// 5. Combining Marks, Connectors, Currency
		// U+0301 Combining Acute Accent -> GC_MN, id_start=0, id_continue=1
		movi @a0, 0x0301
		invoke u.unicode_general_category
		if r0 ~= u.GC_MN then
			a0 = 25
			invoke exit_with
		end
		movi @a0, 0x0301
		invoke u.unicode_is_id_start
		if r0 ~= 0 then
			a0 = 26
			invoke exit_with
		end
		movi @a0, 0x0301
		invoke u.unicode_is_id_continue
		if r0 ~= 1 then
			a0 = 27
			invoke exit_with
		end

		// U+203F Undertie -> GC_PC, id_continue=1
		movi @a0, 0x203F
		invoke u.unicode_general_category
		if r0 ~= u.GC_PC then
			a0 = 28
			invoke exit_with
		end
		movi @a0, 0x203F
		invoke u.unicode_is_id_continue
		if r0 ~= 1 then
			a0 = 29
			invoke exit_with
		end

		// U+20AC Euro -> GC_SC
		movi @a0, 0x20AC
		invoke u.unicode_general_category
		if r0 ~= u.GC_SC then
			a0 = 30
			invoke exit_with
		end

		// 6. Astral Emoji: U+1F600 (Grinning Face), U+1F680 (Rocket), U+1F9E0 (Brain), U+2764 (Heart)
		movi @a0, 0x1F600
		invoke u.unicode_general_category
		if r0 ~= u.GC_SO then
			a0 = 31
			invoke exit_with
		end
		movi @a0, 0x1F600
		invoke u.unicode_is_emoji
		if r0 ~= 1 then
			a0 = 32
			invoke exit_with
		end
		movi @a0, 0x1F680
		invoke u.unicode_is_emoji
		if r0 ~= 1 then
			a0 = 33
			invoke exit_with
		end
		movi @a0, 0x1F9E0
		invoke u.unicode_is_emoji
		if r0 ~= 1 then
			a0 = 34
			invoke exit_with
		end
		movi @a0, 0x2764
		invoke u.unicode_is_emoji
		if r0 ~= 1 then
			a0 = 35
			invoke exit_with
		end

		// 7. Surrogates (GC_CS), Private Use (GC_CO), Unassigned & Out-of-range (GC_CN)
		movi @a0, 0xD800
		invoke u.unicode_general_category
		if r0 ~= u.GC_CS then
			a0 = 36
			invoke exit_with
		end
		movi @a0, 0xDFFF
		invoke u.unicode_general_category
		if r0 ~= u.GC_CS then
			a0 = 37
			invoke exit_with
		end
		movi @a0, 0xE000
		invoke u.unicode_general_category
		if r0 ~= u.GC_CO then
			a0 = 38
			invoke exit_with
		end
		movi @a0, 0x100000
		invoke u.unicode_general_category
		if r0 ~= u.GC_CO then
			a0 = 39
			invoke exit_with
		end
		movi @a0, 0x0378
		invoke u.unicode_general_category
		if r0 ~= u.GC_CN then
			a0 = 40
			invoke exit_with
		end
		movi @a0, 0x10FFFF
		invoke u.unicode_general_category
		if r0 ~= u.GC_CN then
			a0 = 41
			invoke exit_with
		end
		movi @a0, 0x110000
		invoke u.unicode_general_category
		if r0 ~= u.GC_CN then
			a0 = 42
			invoke exit_with
		end

		a0 = 0
		invoke exit_with
	end

emit u.rodata_props
emit u.text_props
_text_end:
align 4096
_mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/test_uprops_rt.asm" -o "$TMP/test_uprops_x64"
chmod +x "$TMP/test_uprops_x64"
run_x64 "$TMP/test_uprops_x64"
echo "PASS: sysv_x64 runtime test passed."

"$KY" build --target aapcs64 "$TMP/test_uprops_rt.asm" -o "$TMP/test_uprops_a64"
chmod +x "$TMP/test_uprops_a64"
run_a64 "$TMP/test_uprops_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime test passed."

echo "ALL TESTS PASSED: std/unicode.hydro props (#176)"
