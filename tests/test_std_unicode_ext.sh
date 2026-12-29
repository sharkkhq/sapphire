#!/usr/bin/env bash
# tests/test_std_unicode_ext.sh — Dual-Arch Verification Suite for std/unicode/{case,norm,props}.asm
# Checks:
#   1. 0-byte import for all 3 modules across all 6 canonical ABIs + Layer 1 purity
#   2. Standalone --check-unemitted --std-pin --pin-safe --lint --fmt on all 3 modules across all 6 ABIs
#   3. Dual-arch Linux runtime tests (sysv_x64 + aapcs64 under qemu) for case, normalization, and properties
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
source "$ROOT/tests/test_common.sh"

ALL_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"
ALL_LIST="sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64"
MODULES="std/unicode/case.hydro std/unicode/norm.hydro std/unicode/props.hydro"

TMP="$(mktemp -d /tmp/opencode/test_std_unicode_ext.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_unicode_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Purity (all 3 modules x 6 ABIs) ==="
for mod in $MODULES; do
	alias="m_$(basename "$mod" .hydro)"
	cat > "$TMP/import_only.asm" <<EOF
import "$mod" as $alias
EOF
	for tgt in $ALL_LIST; do
		"$KY" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${alias}_${tgt}.bin"
		sz=$(wc -c < "$TMP/imp_${alias}_${tgt}.bin")
		if [ "$sz" -ne 0 ]; then
			echo "FAIL: import of $mod emitted $sz bytes on $tgt (expected 0)"
			exit 1
		fi
	done
	stripped="$(sed 's://.*::' "$ROOT/$mod")"
	if [ "$mod" = "std/unicode/props.hydro" ]; then
		if printf '%s\n' "$stripped" | grep -E '^\s*(import|include)\b' | grep -qvE '^\s*include\s+once\s+"props_data\.inc"\s*$'; then
			echo "FAIL: $mod has forbidden import/include directives (Layer 1 must be freestanding)"
			exit 1
		fi
		data_stripped="$(sed 's://.*::' "$ROOT/std/unicode/props_data.inc")"
		if printf '%s\n' "$data_stripped" | grep -qE '^\s*(import|include)\b|\b(svc|syscall|sys_trap)\b'; then
			echo "FAIL: std/unicode/props_data.inc violates Layer 1 purity"
			exit 1
		fi
	elif printf '%s\n' "$stripped" | grep -qE '^\s*(import|include)\b'; then
		echo "FAIL: $mod has forbidden import/include directives (Layer 1 must be freestanding)"
		exit 1
	fi
	if printf '%s
' "$stripped" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $mod has OS syscall instructions (Layer 1 must be freestanding)"
		exit 1
	fi
	if printf '%s
' "$stripped" | grep -q 'abi\.s5'; then
		echo "FAIL: $mod touches abi.s5 (pin-safety violation)"
		exit 1
	fi
	if printf '%s
' "$stripped" | grep -qE '^\s*region\s+(data|bss)\b'; then
		echo "FAIL: $mod declares mutable data/bss region"
		exit 1
	fi
	echo "PASS: $mod 0-byte import on all 6 ABIs; Layer 1 freestanding & pin-safe."
done

echo "=== 2. Standalone Check Across All 6 ABIs (--check-unemitted --std-pin --pin-safe --lint --fmt) ==="
check_module() {
	local mod="$1" proven="$2" out hits
	if ! out=$("$KY" check --target "$ALL_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$mod" 2>&1); then
		printf '%s
' "$out"
		echo "FAIL: sapphire check failed on $mod"
		exit 1
	fi
	hits=$(printf '%s
' "$out" | grep -c "# check summary: $proven proven, 0 violated, 0 unproven, 0 findings" || true)
	if [ "$hits" -ne 6 ]; then
		printf '%s
' "$out"
		echo "FAIL: $mod expected 6 clean target summaries ($proven proven), got $hits"
		exit 1
	fi
	echo "PASS: $mod -> 6/6 ABIs ($proven proven, 0 violated, 0 unproven, 0 findings)."
}
check_module std/unicode/case.hydro 5
check_module std/unicode/norm.hydro 14
check_module std/unicode/props.hydro 5

echo "=== 3. Dual-Arch Linux Runtime Tests (sysv_x64 + aapcs64) ==="
cat > "$TMP/unicode_rt.asm" <<'ASM_EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/unicode/case.hydro" as ucase
import "std/unicode/norm.hydro" as unorm
import "std/unicode/props.hydro" as uprops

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

contract check_u32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.syscall_clobbers, flags
	stack_max 0
end

check_u32:
	do
		let got @ abi.arg0, exp @ abi.arg1, code @ abi.arg2
		if got ~= exp then
			got = code
			sys_trap sys.SYS_EXIT_GROUP
		end
		ret
	end

contract check_mem32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
	stack_max 0
end

check_mem32:
	do
		let ptr @ abi.arg0, idx @ abi.arg1, exp @ abi.arg2, code @ abi.arg3
		let t0 @ abi.t0
		t0 = idx
		t0 <<= 2
		t0 += ptr
		t0 = mem32[t0]
		if t0 ~= exp then
			ptr = code
			sys_trap sys.SYS_EXIT_GROUP
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2

		// ================= CASE =================
		movi @a0, 0x41
		invoke ucase.to_lower
		movi @a1, 0x61
		movi @a2, 1
		a0 = r0
		invoke check_u32
		movi @a0, 0x61
		invoke ucase.to_upper
		movi @a1, 0x41
		movi @a2, 2
		a0 = r0
		invoke check_u32
		movi @a0, 0x7a
		invoke ucase.to_lower
		movi @a1, 0x7a
		movi @a2, 3
		a0 = r0
		invoke check_u32
		movi @a0, 0x40
		invoke ucase.to_upper
		movi @a1, 0x40
		movi @a2, 4
		a0 = r0
		invoke check_u32
		movi @a0, 0xc9
		invoke ucase.to_lower
		movi @a1, 0xe9
		movi @a2, 5
		a0 = r0
		invoke check_u32
		movi @a0, 0xe9
		invoke ucase.to_upper
		movi @a1, 0xc9
		movi @a2, 6
		a0 = r0
		invoke check_u32
		movi @a0, 0xdf
		invoke ucase.to_upper
		movi @a1, 0xdf
		movi @a2, 7
		a0 = r0
		invoke check_u32
		movi @a0, 0xdf
		invoke ucase.to_lower
		movi @a1, 0xdf
		movi @a2, 8
		a0 = r0
		invoke check_u32
		movi @a0, 0x3a9
		invoke ucase.to_lower
		movi @a1, 0x3c9
		movi @a2, 9
		a0 = r0
		invoke check_u32
		movi @a0, 0x3c9
		invoke ucase.to_upper
		movi @a1, 0x3a9
		movi @a2, 10
		a0 = r0
		invoke check_u32
		movi @a0, 0x3a3
		invoke ucase.to_lower
		movi @a1, 0x3c3
		movi @a2, 11
		a0 = r0
		invoke check_u32
		movi @a0, 0x3c3
		invoke ucase.to_upper
		movi @a1, 0x3a3
		movi @a2, 12
		a0 = r0
		invoke check_u32
		movi @a0, 0x414
		invoke ucase.to_lower
		movi @a1, 0x434
		movi @a2, 13
		a0 = r0
		invoke check_u32
		movi @a0, 0x434
		invoke ucase.to_upper
		movi @a1, 0x414
		movi @a2, 14
		a0 = r0
		invoke check_u32
		movi @a0, 0x10400
		invoke ucase.to_lower
		movi @a1, 0x10428
		movi @a2, 15
		a0 = r0
		invoke check_u32
		movi @a0, 0x10428
		invoke ucase.to_upper
		movi @a1, 0x10400
		movi @a2, 16
		a0 = r0
		invoke check_u32
		movi @a0, 0x41
		invoke ucase.is_cased
		movi @a1, 0x1
		movi @a2, 17
		a0 = r0
		invoke check_u32
		movi @a0, 0x31
		invoke ucase.is_cased
		movi @a1, 0x0
		movi @a2, 18
		a0 = r0
		invoke check_u32
		movi @a0, 0x3a9
		invoke ucase.is_cased
		movi @a1, 0x1
		movi @a2, 19
		a0 = r0
		invoke check_u32
		movi @a0, 0x301
		invoke ucase.is_cased
		movi @a1, 0x0
		movi @a2, 20
		a0 = r0
		invoke check_u32
		movi @a0, 0x10400
		invoke ucase.is_cased
		movi @a1, 0x1
		movi @a2, 21
		a0 = r0
		invoke check_u32
		movi @a0, 0x301
		invoke ucase.is_case_ignorable
		movi @a1, 0x1
		movi @a2, 22
		a0 = r0
		invoke check_u32
		movi @a0, 0x27
		invoke ucase.is_case_ignorable
		movi @a1, 0x1
		movi @a2, 23
		a0 = r0
		invoke check_u32
		movi @a0, 0xad
		invoke ucase.is_case_ignorable
		movi @a1, 0x1
		movi @a2, 24
		a0 = r0
		invoke check_u32
		movi @a0, 0x41
		invoke ucase.is_case_ignorable
		movi @a1, 0x0
		movi @a2, 25
		a0 = r0
		invoke check_u32
		movi @a0, 0x20
		invoke ucase.is_case_ignorable
		movi @a1, 0x0
		movi @a2, 26
		a0 = r0
		invoke check_u32
		movi @a0, 0
		invoke ucase.table
		if r0 == 0 then
			movi @a0, 27
			invoke exit_with
		end
		a0 = r1
		movi @a1, 1460
		movi @a2, 28
		invoke check_u32
		movi @a0, 1
		invoke ucase.table
		if r0 == 0 then
			movi @a0, 29
			invoke exit_with
		end
		a0 = r1
		movi @a1, 1552
		movi @a2, 30
		invoke check_u32
		movi @a0, 2
		invoke ucase.table
		if r0 == 0 then
			movi @a0, 31
			invoke exit_with
		end
		a0 = r1
		movi @a1, 158
		movi @a2, 32
		invoke check_u32
		movi @a0, 3
		invoke ucase.table
		if r0 == 0 then
			movi @a0, 33
			invoke exit_with
		end
		a0 = r1
		movi @a1, 464
		movi @a2, 34
		invoke check_u32
		movi @a0, 0
		invoke ucase.table
		sv0 = r0
		a0 = sv0
		movi @a1, 0
		movi @a2, 65
		movi @a3, 35
		invoke check_mem32
		a0 = sv0
		movi @a1, 1
		movi @a2, 97
		movi @a3, 36
		invoke check_mem32
		movi @a0, 99
		invoke ucase.table
		if r0 ~= 0 then
			movi @a0, 37
			invoke exit_with
		end
		if r1 ~= 0 then
			movi @a0, 38
			invoke exit_with
		end
		// ================= NORM =================
		movi @a0, 0x61
		invoke unorm.ccc
		movi @a1, 0x0
		movi @a2, 39
		a0 = r0
		invoke check_u32
		movi @a0, 0x301
		invoke unorm.ccc
		movi @a1, 0xe6
		movi @a2, 40
		a0 = r0
		invoke check_u32
		movi @a0, 0x327
		invoke unorm.ccc
		movi @a1, 0xca
		movi @a2, 41
		a0 = r0
		invoke check_u32
		movi @a0, 0x31b
		invoke unorm.ccc
		movi @a1, 0xd8
		movi @a2, 42
		a0 = r0
		invoke check_u32
		movi @a0, 0x61
		movi @a1, 0x301
		invoke unorm.compose
		movi @a1, 0xe1
		movi @a2, 43
		a0 = r0
		invoke check_u32
		movi @a0, 0x65
		movi @a1, 0x302
		invoke unorm.compose
		movi @a1, 0xea
		movi @a2, 44
		a0 = r0
		invoke check_u32
		movi @a0, 0x1100
		movi @a1, 0x1161
		invoke unorm.compose
		movi @a1, 0xac00
		movi @a2, 45
		a0 = r0
		invoke check_u32
		movi @a0, 0xac00
		movi @a1, 0x11a8
		invoke unorm.compose
		movi @a1, 0xac01
		movi @a2, 46
		a0 = r0
		invoke check_u32
		movi @a0, 0xac01
		movi @a1, 0x11ab
		invoke unorm.compose
		movi @a1, 0x0
		movi @a2, 47
		a0 = r0
		invoke check_u32
		movi @a0, 0x61
		movi @a1, 0x327
		invoke unorm.compose
		movi @a1, 0x0
		movi @a2, 48
		a0 = r0
		invoke check_u32
		movi @a0, 0x4e2d
		movi @a1, 0x301
		invoke unorm.compose
		movi @a1, 0x0
		movi @a2, 49
		a0 = r0
		invoke check_u32
		movi @a0, 0xe9
		addr.near @a1, rw_out
		movi @a2, 4
		invoke unorm.decompose_canon
		movi @t0, 2
		if r0 ~= t0 then
			movi @a0, 50
			invoke exit_with
		end
		addr.near @t0, exp_65_301
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 51
		invoke check_mem32
		addr.near @t0, exp_65_301
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 52
		invoke check_mem32
		movi @a0, 0x1ebf
		addr.near @a1, rw_out
		movi @a2, 4
		invoke unorm.decompose_canon
		movi @t0, 3
		if r0 ~= t0 then
			movi @a0, 53
			invoke exit_with
		end
		addr.near @t0, exp_65_302_301
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 54
		invoke check_mem32
		addr.near @t0, exp_65_302_301
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 55
		invoke check_mem32
		addr.near @t0, exp_65_302_301
		movi @a2, 8
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 2
		movi @a3, 56
		invoke check_mem32
		movi @a0, 0xac00
		addr.near @a1, rw_out
		movi @a2, 4
		invoke unorm.decompose_canon
		movi @t0, 2
		if r0 ~= t0 then
			movi @a0, 57
			invoke exit_with
		end
		addr.near @t0, exp_1100_1161
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 58
		invoke check_mem32
		addr.near @t0, exp_1100_1161
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 59
		invoke check_mem32
		movi @a0, 0xd55c
		addr.near @a1, rw_out
		movi @a2, 4
		invoke unorm.decompose_canon
		movi @t0, 3
		if r0 ~= t0 then
			movi @a0, 60
			invoke exit_with
		end
		addr.near @t0, exp_1112_1161_11AB
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 61
		invoke check_mem32
		addr.near @t0, exp_1112_1161_11AB
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 62
		invoke check_mem32
		addr.near @t0, exp_1112_1161_11AB
		movi @a2, 8
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 2
		movi @a3, 63
		invoke check_mem32
		movi @a0, 0xd7a3
		addr.near @a1, rw_out
		movi @a2, 4
		invoke unorm.decompose_canon
		movi @t0, 3
		if r0 ~= t0 then
			movi @a0, 64
			invoke exit_with
		end
		addr.near @t0, exp_1112_1175_11C2
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 65
		invoke check_mem32
		addr.near @t0, exp_1112_1175_11C2
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 66
		invoke check_mem32
		addr.near @t0, exp_1112_1175_11C2
		movi @a2, 8
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 2
		movi @a3, 67
		invoke check_mem32
		movi @a0, 0x61
		addr.near @a1, rw_out
		movi @a2, 4
		invoke unorm.decompose_canon
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 68
			invoke exit_with
		end
		addr.near @t0, exp_single_61
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 69
		invoke check_mem32
		movi @a0, 0x4e2d
		addr.near @a1, rw_out
		movi @a2, 4
		invoke unorm.decompose_canon
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 70
			invoke exit_with
		end
		addr.near @t0, exp_single_4E2D
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 71
		invoke check_mem32
		movi @a0, 0x1ebf
		addr.near @a1, rw_out
		movi @a2, 2
		invoke unorm.decompose_canon
		movi @t0, 0
		if r0 ~= t0 then
			movi @a0, 72
			invoke exit_with
		end
		movi @a0, 0xe9
		movi @a1, 0
		movi @a2, 4
		invoke unorm.decompose_canon
		if r0 ~= 0 then
			movi @a0, 73
			invoke exit_with
		end
		movi @a0, 0xfb01
		addr.near @a1, rw_out
		movi @a2, 4
		invoke unorm.decompose_compat
		movi @t0, 2
		if r0 ~= t0 then
			movi @a0, 74
			invoke exit_with
		end
		addr.near @t0, exp_66_69
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 75
		invoke check_mem32
		addr.near @t0, exp_66_69
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 76
		invoke check_mem32
		movi @a0, 0xb2
		addr.near @a1, rw_out
		movi @a2, 4
		invoke unorm.decompose_compat
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 77
			invoke exit_with
		end
		addr.near @t0, exp_single_32
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 78
		invoke check_mem32
		movi @a0, 0x212b
		addr.near @a1, rw_out
		movi @a2, 4
		invoke unorm.decompose_compat
		movi @t0, 2
		if r0 ~= t0 then
			movi @a0, 79
			invoke exit_with
		end
		addr.near @t0, exp_41_30A
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 80
		invoke check_mem32
		addr.near @t0, exp_41_30A
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 81
		invoke check_mem32
		movi @a0, 0xfb01
		addr.near @a1, rw_out
		movi @a2, 1
		invoke unorm.decompose_compat
		if r0 ~= 0 then
			movi @a0, 82
			invoke exit_with
		end
		addr.near @a0, src_E9
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfd
		if r1 ~= 1 then
			movi @a0, 83
			invoke exit_with
		end
		movi @t0, 2
		if r0 ~= t0 then
			movi @a0, 84
			invoke exit_with
		end
		addr.near @t0, exp_65_301
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 85
		invoke check_mem32
		addr.near @t0, exp_65_301
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 86
		invoke check_mem32
		addr.near @a0, src_1EBF
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfd
		if r1 ~= 1 then
			movi @a0, 87
			invoke exit_with
		end
		movi @t0, 3
		if r0 ~= t0 then
			movi @a0, 88
			invoke exit_with
		end
		addr.near @t0, exp_65_302_301
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 89
		invoke check_mem32
		addr.near @t0, exp_65_302_301
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 90
		invoke check_mem32
		addr.near @t0, exp_65_302_301
		movi @a2, 8
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 2
		movi @a3, 91
		invoke check_mem32
		addr.near @a0, src_61_301_327
		movi @a1, 3
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfd
		if r1 ~= 1 then
			movi @a0, 92
			invoke exit_with
		end
		movi @t0, 3
		if r0 ~= t0 then
			movi @a0, 93
			invoke exit_with
		end
		addr.near @t0, exp_61_327_301
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 94
		invoke check_mem32
		addr.near @t0, exp_61_327_301
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 95
		invoke check_mem32
		addr.near @t0, exp_61_327_301
		movi @a2, 8
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 2
		movi @a3, 96
		invoke check_mem32
		addr.near @a0, src_AC00
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfd
		if r1 ~= 1 then
			movi @a0, 97
			invoke exit_with
		end
		movi @t0, 2
		if r0 ~= t0 then
			movi @a0, 98
			invoke exit_with
		end
		addr.near @t0, exp_1100_1161
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 99
		invoke check_mem32
		addr.near @t0, exp_1100_1161
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 100
		invoke check_mem32
		addr.near @a0, src_D55C
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfd
		if r1 ~= 1 then
			movi @a0, 101
			invoke exit_with
		end
		movi @t0, 3
		if r0 ~= t0 then
			movi @a0, 102
			invoke exit_with
		end
		addr.near @t0, exp_1112_1161_11AB
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 103
		invoke check_mem32
		addr.near @t0, exp_1112_1161_11AB
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 104
		invoke check_mem32
		addr.near @t0, exp_1112_1161_11AB
		movi @a2, 8
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 2
		movi @a3, 105
		invoke check_mem32
		addr.near @a0, src_D7A3
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfd
		if r1 ~= 1 then
			movi @a0, 106
			invoke exit_with
		end
		movi @t0, 3
		if r0 ~= t0 then
			movi @a0, 107
			invoke exit_with
		end
		addr.near @t0, exp_1112_1175_11C2
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 108
		invoke check_mem32
		addr.near @t0, exp_1112_1175_11C2
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 109
		invoke check_mem32
		addr.near @t0, exp_1112_1175_11C2
		movi @a2, 8
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 2
		movi @a3, 110
		invoke check_mem32
		addr.near @a0, src_212B
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfd
		if r1 ~= 1 then
			movi @a0, 111
			invoke exit_with
		end
		movi @t0, 2
		if r0 ~= t0 then
			movi @a0, 112
			invoke exit_with
		end
		addr.near @t0, exp_41_30A
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 113
		invoke check_mem32
		addr.near @t0, exp_41_30A
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 114
		invoke check_mem32
		addr.near @a0, src_AC00_11A8
		movi @a1, 2
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfd
		if r1 ~= 1 then
			movi @a0, 115
			invoke exit_with
		end
		movi @t0, 3
		if r0 ~= t0 then
			movi @a0, 116
			invoke exit_with
		end
		addr.near @t0, exp_1100_1161_11A8
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 117
		invoke check_mem32
		addr.near @t0, exp_1100_1161_11A8
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 118
		invoke check_mem32
		addr.near @t0, exp_1100_1161_11A8
		movi @a2, 8
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 2
		movi @a3, 119
		invoke check_mem32
		addr.near @a0, src_E9
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 120
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 121
			invoke exit_with
		end
		addr.near @t0, exp_single_E9
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 122
		invoke check_mem32
		addr.near @a0, src_1EBF
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 123
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 124
			invoke exit_with
		end
		addr.near @t0, exp_single_1EBF
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 125
		invoke check_mem32
		addr.near @a0, src_65_301
		movi @a1, 2
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 126
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 127
			invoke exit_with
		end
		addr.near @t0, exp_single_E9
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 128
		invoke check_mem32
		addr.near @a0, src_65_302_301
		movi @a1, 3
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 129
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 130
			invoke exit_with
		end
		addr.near @t0, exp_single_1EBF
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 131
		invoke check_mem32
		addr.near @a0, src_61_301_327
		movi @a1, 3
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 132
			invoke exit_with
		end
		movi @t0, 2
		if r0 ~= t0 then
			movi @a0, 133
			invoke exit_with
		end
		addr.near @t0, exp_61E1_327
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 134
		invoke check_mem32
		addr.near @t0, exp_61E1_327
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 135
		invoke check_mem32
		addr.near @a0, src_61_327_301
		movi @a1, 3
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 136
			invoke exit_with
		end
		movi @t0, 2
		if r0 ~= t0 then
			movi @a0, 137
			invoke exit_with
		end
		addr.near @t0, exp_61E1_327
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 138
		invoke check_mem32
		addr.near @t0, exp_61E1_327
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 139
		invoke check_mem32
		addr.near @a0, src_61_300_301
		movi @a1, 3
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 140
			invoke exit_with
		end
		movi @t0, 2
		if r0 ~= t0 then
			movi @a0, 141
			invoke exit_with
		end
		addr.near @t0, exp_E0_301
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 142
		invoke check_mem32
		addr.near @t0, exp_E0_301
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 143
		invoke check_mem32
		addr.near @a0, src_1100_1161
		movi @a1, 2
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 144
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 145
			invoke exit_with
		end
		addr.near @t0, exp_single_AC00
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 146
		invoke check_mem32
		addr.near @a0, src_1112_1161_11AB
		movi @a1, 3
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 147
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 148
			invoke exit_with
		end
		addr.near @t0, exp_single_D55C
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 149
		invoke check_mem32
		addr.near @a0, src_1112_1175_11C2
		movi @a1, 3
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 150
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 151
			invoke exit_with
		end
		addr.near @t0, exp_single_D7A3
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 152
		invoke check_mem32
		addr.near @a0, src_AC00
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 153
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 154
			invoke exit_with
		end
		addr.near @t0, exp_single_AC00
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 155
		invoke check_mem32
		addr.near @a0, src_D55C
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 156
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 157
			invoke exit_with
		end
		addr.near @t0, exp_single_D55C
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 158
		invoke check_mem32
		addr.near @a0, src_D7A3
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 159
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 160
			invoke exit_with
		end
		addr.near @t0, exp_single_D7A3
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 161
		invoke check_mem32
		addr.near @a0, src_AC00_11A8
		movi @a1, 2
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 162
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 163
			invoke exit_with
		end
		addr.near @t0, exp_single_AC01
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 164
		invoke check_mem32
		addr.near @a0, src_212B
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfc
		if r1 ~= 1 then
			movi @a0, 165
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 166
			invoke exit_with
		end
		addr.near @t0, exp_single_C5
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 167
		invoke check_mem32
		addr.near @a0, src_FB01
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfkd
		if r1 ~= 1 then
			movi @a0, 168
			invoke exit_with
		end
		movi @t0, 2
		if r0 ~= t0 then
			movi @a0, 169
			invoke exit_with
		end
		addr.near @t0, exp_66_69
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 170
		invoke check_mem32
		addr.near @t0, exp_66_69
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 171
		invoke check_mem32
		addr.near @a0, src_B2
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfkd
		if r1 ~= 1 then
			movi @a0, 172
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 173
			invoke exit_with
		end
		addr.near @t0, exp_single_32
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 174
		invoke check_mem32
		addr.near @a0, src_2460
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfkd
		if r1 ~= 1 then
			movi @a0, 175
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 176
			invoke exit_with
		end
		addr.near @t0, exp_single_31
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 177
		invoke check_mem32
		addr.near @a0, src_212B
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfkd
		if r1 ~= 1 then
			movi @a0, 178
			invoke exit_with
		end
		movi @t0, 2
		if r0 ~= t0 then
			movi @a0, 179
			invoke exit_with
		end
		addr.near @t0, exp_41_30A
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 180
		invoke check_mem32
		addr.near @t0, exp_41_30A
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 181
		invoke check_mem32
		addr.near @a0, src_FB01
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfkc
		if r1 ~= 1 then
			movi @a0, 182
			invoke exit_with
		end
		movi @t0, 2
		if r0 ~= t0 then
			movi @a0, 183
			invoke exit_with
		end
		addr.near @t0, exp_66_69
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 184
		invoke check_mem32
		addr.near @t0, exp_66_69
		movi @a2, 4
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 1
		movi @a3, 185
		invoke check_mem32
		addr.near @a0, src_B2
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfkc
		if r1 ~= 1 then
			movi @a0, 186
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 187
			invoke exit_with
		end
		addr.near @t0, exp_single_32
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 188
		invoke check_mem32
		addr.near @a0, src_B3
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfkc
		if r1 ~= 1 then
			movi @a0, 189
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 190
			invoke exit_with
		end
		addr.near @t0, exp_single_33
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 191
		invoke check_mem32
		addr.near @a0, src_2460
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfkc
		if r1 ~= 1 then
			movi @a0, 192
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 193
			invoke exit_with
		end
		addr.near @t0, exp_single_31
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 194
		invoke check_mem32
		addr.near @a0, src_212B
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 16
		invoke unorm.normalize_nfkc
		if r1 ~= 1 then
			movi @a0, 195
			invoke exit_with
		end
		movi @t0, 1
		if r0 ~= t0 then
			movi @a0, 196
			invoke exit_with
		end
		addr.near @t0, exp_single_C5
		movi @a2, 0
		t0 += a2
		t0 = mem32[t0]
		a2 = t0
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a3, 197
		invoke check_mem32
		addr.near @a0, src_E9
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 1
		invoke unorm.normalize_nfd
		if r0 ~= 0 then
			movi @a0, 198
			invoke exit_with
		end
		if r1 ~= 0 then
			movi @a0, 199
			invoke exit_with
		end
		addr.near @a0, src_E9
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 1
		invoke unorm.normalize_nfc
		if r0 ~= 0 then
			movi @a0, 200
			invoke exit_with
		end
		if r1 ~= 0 then
			movi @a0, 201
			invoke exit_with
		end
		addr.near @a0, src_FB01
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 1
		invoke unorm.normalize_nfkd
		if r0 ~= 0 then
			movi @a0, 202
			invoke exit_with
		end
		if r1 ~= 0 then
			movi @a0, 203
			invoke exit_with
		end
		addr.near @a0, src_FB01
		movi @a1, 1
		addr.near @a2, rw_out
		movi @a3, 1
		invoke unorm.normalize_nfkc
		if r0 ~= 0 then
			movi @a0, 204
			invoke exit_with
		end
		if r1 ~= 0 then
			movi @a0, 205
			invoke exit_with
		end
		movi @a0, 0
		movi @a1, 0
		movi @a2, 0
		movi @a3, 0
		invoke unorm.normalize_nfd
		if r0 ~= 0 then
			movi @a0, 206
			invoke exit_with
		end
		movi @t0, 1
		if r1 ~= t0 then
			movi @a0, 207
			invoke exit_with
		end
		movi @a0, 0
		movi @a1, 0
		movi @a2, 0
		movi @a3, 0
		invoke unorm.normalize_nfc
		if r0 ~= 0 then
			movi @a0, 208
			invoke exit_with
		end
		movi @t0, 1
		if r1 ~= t0 then
			movi @a0, 209
			invoke exit_with
		end
		movi @a0, 0
		movi @a1, 0
		movi @a2, 0
		movi @a3, 0
		invoke unorm.normalize_nfkd
		if r0 ~= 0 then
			movi @a0, 210
			invoke exit_with
		end
		movi @t0, 1
		if r1 ~= t0 then
			movi @a0, 211
			invoke exit_with
		end
		movi @a0, 0
		movi @a1, 0
		movi @a2, 0
		movi @a3, 0
		invoke unorm.normalize_nfkc
		if r0 ~= 0 then
			movi @a0, 212
			invoke exit_with
		end
		movi @t0, 1
		if r1 ~= t0 then
			movi @a0, 213
			invoke exit_with
		end
		movi @a0, 0
		invoke unorm.table
		if r0 == 0 then
			movi @a0, 214
			invoke exit_with
		end
		a0 = r1
		movi @a1, 393
		movi @a2, 215
		invoke check_u32
		movi @a0, 1
		invoke unorm.table
		if r0 == 0 then
			movi @a0, 216
			invoke exit_with
		end
		a0 = r1
		movi @a1, 2081
		movi @a2, 217
		invoke check_u32
		movi @a0, 2
		invoke unorm.table
		if r0 == 0 then
			movi @a0, 218
			invoke exit_with
		end
		a0 = r1
		movi @a1, 3848
		movi @a2, 219
		invoke check_u32
		movi @a0, 3
		invoke unorm.table
		if r0 == 0 then
			movi @a0, 220
			invoke exit_with
		end
		a0 = r1
		movi @a1, 961
		movi @a2, 221
		invoke check_u32
		movi @a0, 4
		invoke unorm.table
		if r0 == 0 then
			movi @a0, 222
			invoke exit_with
		end
		a0 = r1
		movi @a1, 5159
		movi @a2, 223
		invoke check_u32
		movi @a0, 99
		invoke unorm.table
		if r0 ~= 0 then
			movi @a0, 224
			invoke exit_with
		end
		if r1 ~= 0 then
			movi @a0, 225
			invoke exit_with
		end
		// ================= PROPS =================
		addr.near @a0, str_script_greek
		movi @a1, 12
		invoke uprops.lookup
		if r0 == 0 then
			movi @a0, 226
			invoke exit_with
		end
		if r1 == 0 then
			movi @a0, 227
			invoke exit_with
		end
		sv0 = r0
		sv1 = r1
		a0 = sv0
		a1 = sv1
		movi @a2, 0x3b1
		invoke uprops.contains
		movi @a1, 1
		movi @a2, 228
		a0 = r0
		invoke check_u32
		a0 = sv0
		a1 = sv1
		movi @a2, 0x41
		invoke uprops.contains
		movi @a1, 0
		movi @a2, 229
		a0 = r0
		invoke check_u32
		addr.near @a0, str_gc_nd
		movi @a1, 19
		invoke uprops.lookup
		if r0 == 0 then
			movi @a0, 230
			invoke exit_with
		end
		if r1 == 0 then
			movi @a0, 231
			invoke exit_with
		end
		sv0 = r0
		sv1 = r1
		a0 = sv0
		a1 = sv1
		movi @a2, 0x35
		invoke uprops.contains
		movi @a1, 1
		movi @a2, 232
		a0 = r0
		invoke check_u32
		a0 = sv0
		a1 = sv1
		movi @a2, 0x41
		invoke uprops.contains
		movi @a1, 0
		movi @a2, 233
		a0 = r0
		invoke check_u32
		addr.near @a0, str_gc_nd
		movi @a1, 19
		invoke uprops.lookup
		if r0 == 0 then
			movi @a0, 234
			invoke exit_with
		end
		if r1 == 0 then
			movi @a0, 235
			invoke exit_with
		end
		sv0 = r0
		sv1 = r1
		a0 = sv0
		a1 = sv1
		movi @a2, 0x665
		invoke uprops.contains
		movi @a1, 1
		movi @a2, 236
		a0 = r0
		invoke check_u32
		a0 = sv0
		a1 = sv1
		movi @a2, 0x41
		invoke uprops.contains
		movi @a1, 0
		movi @a2, 237
		a0 = r0
		invoke check_u32
		addr.near @a0, str_emoji
		movi @a1, 5
		invoke uprops.lookup
		if r0 == 0 then
			movi @a0, 238
			invoke exit_with
		end
		if r1 == 0 then
			movi @a0, 239
			invoke exit_with
		end
		sv0 = r0
		sv1 = r1
		a0 = sv0
		a1 = sv1
		movi @a2, 0x1f600
		invoke uprops.contains
		movi @a1, 1
		movi @a2, 240
		a0 = r0
		invoke check_u32
		a0 = sv0
		a1 = sv1
		movi @a2, 0x61
		invoke uprops.contains
		movi @a1, 0
		movi @a2, 241
		a0 = r0
		invoke check_u32
		addr.near @a0, str_id_start
		movi @a1, 8
		invoke uprops.lookup
		if r0 == 0 then
			movi @a0, 242
			invoke exit_with
		end
		if r1 == 0 then
			movi @a0, 243
			invoke exit_with
		end
		sv0 = r0
		sv1 = r1
		a0 = sv0
		a1 = sv1
		movi @a2, 0x41
		invoke uprops.contains
		movi @a1, 1
		movi @a2, 244
		a0 = r0
		invoke check_u32
		a0 = sv0
		a1 = sv1
		movi @a2, 0x35
		invoke uprops.contains
		movi @a1, 0
		movi @a2, 245
		a0 = r0
		invoke check_u32
		addr.near @a0, str_white_space
		movi @a1, 11
		invoke uprops.lookup
		if r0 == 0 then
			movi @a0, 246
			invoke exit_with
		end
		if r1 == 0 then
			movi @a0, 247
			invoke exit_with
		end
		sv0 = r0
		sv1 = r1
		a0 = sv0
		a1 = sv1
		movi @a2, 0x20
		invoke uprops.contains
		movi @a1, 1
		movi @a2, 248
		a0 = r0
		invoke check_u32
		a0 = sv0
		a1 = sv1
		movi @a2, 0x41
		invoke uprops.contains
		movi @a1, 0
		movi @a2, 249
		a0 = r0
		invoke check_u32
		addr.near @a0, str_lu
		movi @a1, 2
		invoke uprops.lookup
		if r0 == 0 then
			movi @a0, 250
			invoke exit_with
		end
		if r1 == 0 then
			movi @a0, 251
			invoke exit_with
		end
		sv0 = r0
		sv1 = r1
		a0 = sv0
		a1 = sv1
		movi @a2, 0x41
		invoke uprops.contains
		movi @a1, 1
		movi @a2, 252
		a0 = r0
		invoke check_u32
		a0 = sv0
		a1 = sv1
		movi @a2, 0x61
		invoke uprops.contains
		movi @a1, 0
		movi @a2, 253
		a0 = r0
		invoke check_u32
		addr.near @a0, str_non_existent
		movi @a1, 11
		invoke uprops.lookup
		if r0 ~= 0 then
			movi @a0, 254
			invoke exit_with
		end
		if r1 ~= 0 then
			movi @a0, 255
			invoke exit_with
		end
		addr.near @a0, str_basic_emoji
		movi @a1, 11
		invoke uprops.lookup_strings
		if r0 == 0 then
			movi @a0, 256
			invoke exit_with
		end
		if r1 == 0 then
			movi @a0, 257
			invoke exit_with
		end
		addr.near @a0, str_non_existent
		movi @a1, 11
		invoke uprops.lookup_strings
		if r0 ~= 0 then
			movi @a0, 258
			invoke exit_with
		end
		if r1 ~= 0 then
			movi @a0, 259
			invoke exit_with
		end
		invoke uprops.basic_emoji_ranges
		if r0 == 0 then
			movi @a0, 260
			invoke exit_with
		end
		sv0 = r0
		sv1 = r1
		a0 = sv1
		movi @a1, 173
		movi @a2, 261
		invoke check_u32
		a0 = sv0
		a1 = sv1
		movi @a2, 0x231a
		invoke uprops.contains
		a0 = r0
		movi @a1, 1
		movi @a2, 262
		invoke check_u32
		a0 = sv0
		a1 = sv1
		movi @a2, 0x231b
		invoke uprops.contains
		a0 = r0
		movi @a1, 1
		movi @a2, 263
		invoke check_u32
		a0 = sv0
		a1 = sv1
		movi @a2, 0x61
		invoke uprops.contains
		a0 = r0
		movi @a1, 0
		movi @a2, 264
		invoke check_u32

		// Unicode 17 additions not present in the legacy raw tables.
		movi @a0, 0x16eb8
		invoke ucase.to_lower
		a0 = r0
		movi @a1, 0x16ed3
		movi @a2, 265
		invoke check_u32
		movi @a0, 0xa7cf
		invoke ucase.to_upper
		a0 = r0
		movi @a1, 0xa7ce
		movi @a2, 266
		invoke check_u32
		movi @a0, 0x1aeb
		invoke unorm.ccc
		a0 = r0
		movi @a1, 234
		movi @a2, 267
		invoke check_u32
		movi @a0, 0xa7f1
		addr.near @a1, rw_out
		movi @a2, 1
		invoke unorm.decompose_compat
		a0 = r0
		movi @a1, 1
		movi @a2, 268
		invoke check_u32
		addr.near @a0, rw_out
		movi @a1, 0
		movi @a2, 0x53
		movi @a3, 269
		invoke check_mem32
		movi @a0, 0
		invoke exit_with
	end

align 4
src_E9:
	dword 0xe9

src_1EBF:
	dword 0x1ebf

src_61_301_327:
	dword 0x61, 0x301, 0x327

src_61_327_301:
	dword 0x61, 0x327, 0x301

src_61_300_301:
	dword 0x61, 0x300, 0x301

src_AC00:
	dword 0xac00

src_D55C:
	dword 0xd55c

src_D7A3:
	dword 0xd7a3

src_212B:
	dword 0x212b

src_AC00_11A8:
	dword 0xac00, 0x11a8

src_65_301:
	dword 0x65, 0x301

src_65_302_301:
	dword 0x65, 0x302, 0x301

src_1100_1161:
	dword 0x1100, 0x1161

src_1112_1161_11AB:
	dword 0x1112, 0x1161, 0x11ab

src_1112_1175_11C2:
	dword 0x1112, 0x1175, 0x11c2

src_FB01:
	dword 0xfb01

src_B2:
	dword 0xb2

src_B3:
	dword 0xb3

src_2460:
	dword 0x2460

exp_65_301:
	dword 0x65, 0x301

exp_65_302_301:
	dword 0x65, 0x302, 0x301

exp_1100_1161:
	dword 0x1100, 0x1161

exp_1112_1161_11AB:
	dword 0x1112, 0x1161, 0x11ab

exp_1112_1175_11C2:
	dword 0x1112, 0x1175, 0x11c2

exp_single_61:
	dword 0x61

exp_single_4E2D:
	dword 0x4e2d

exp_66_69:
	dword 0x66, 0x69

exp_single_32:
	dword 0x32

exp_single_33:
	dword 0x33

exp_single_31:
	dword 0x31

exp_41_30A:
	dword 0x41, 0x30a

exp_61_327_301:
	dword 0x61, 0x327, 0x301

exp_1100_1161_11A8:
	dword 0x1100, 0x1161, 0x11a8

exp_single_E9:
	dword 0xe9

exp_single_1EBF:
	dword 0x1ebf

exp_61E1_327:
	dword 0xe1, 0x327

exp_E0_301:
	dword 0xe0, 0x301

exp_single_AC00:
	dword 0xac00

exp_single_D55C:
	dword 0xd55c

exp_single_D7A3:
	dword 0xd7a3

exp_single_AC01:
	dword 0xac01

exp_single_C5:
	dword 0xc5

str_script_greek:
	byte "Script=Greek"

str_gc_nd:
	byte "General_Category=Nd"

str_emoji:
	byte "Emoji"

str_id_start:
	byte "ID_Start"

str_white_space:
	byte "White_Space"

str_lu:
	byte "Lu"

str_non_existent:
	byte "NonExistent"

str_basic_emoji:
	byte "Basic_Emoji"

emit ucase.rodata
emit ucase.text
emit unorm.rodata
emit unorm.text
emit uprops.rodata
emit uprops.text
_text_end:
align 0x1000
rw_out: fill 64, 0
_mem_end:

ASM_EOF

"$KY" build --target sysv_x64 "$TMP/unicode_rt.asm" -o "$TMP/unicode_rt_x64"
"$KY" build --target aapcs64 "$TMP/unicode_rt.asm" -o "$TMP/unicode_rt_a64"
chmod +x "$TMP/unicode_rt_x64" "$TMP/unicode_rt_a64"
run_x64 "$TMP/unicode_rt_x64"
echo "PASS: sysv_x64 runtime (case, norm, props) exit 0."
run_a64 "$TMP/unicode_rt_a64"
echo "PASS: aapcs64 runtime (case, norm, props) exit 0."

echo "ALL TESTS PASSED: std/unicode/{case,norm,props}.asm"
