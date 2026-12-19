#!/usr/bin/env bash
# tests/defogger/test_wb_abi_doctor_267.sh — Issue #267 Regression Suite
# Verifies defogger-wb doctor RULE_ABI_CALLEE_CLOB on x86-64 & AArch64:
#   1. .rodata blobs inside PF_X PT_LOAD (with 0xE8 CALL-like & mov rbx/ret bytes) -> 0 false positives
#   2. Internal shared exit labels (vmf_exit) inside callee-saved functions -> 0 false positives
#   3. Hydro-compiled multi-exit + dense match/jump-table functions -> 0 false positives
#   4. Genuine ABI callee-saved clobber bugs (linear + diamond partial-save) -> STILL PROVEN!
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d /tmp/opencode/test_wb_267.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

HOST_ARCH="$(uname -m)"
if [[ "$HOST_ARCH" == "aarch64" || "$HOST_ARCH" == "arm64" ]]; then
    HOST_ABI="aapcs64"
else
    HOST_ABI="sysv_x64"
fi

WB="${WB:-$TMP/defogger-wb}"
if [[ ! -x "$WB" ]]; then
    "$SAP" build --target "$HOST_ABI" "$ROOT/tools/defogger/wb/main.asm" -o "$WB"
    chmod +x "$WB"
fi

# ---- 1 & 2. .rodata blob with 0xE8 CALL-like bytes + internal vmf_exit label (x64 & a64) ----
cat > "$TMP/blob_and_exit.asm" <<'EOF'
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=text_end)

contract callee_work
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract vmf_run
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

region text, align=16
callee_work:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, sv0 @ abi.s0, sv1 @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sv0 := a0
			sv1 := sv0
			sv1 += 7
			if sv0 == 0 then
				r0 = 1
			else
				r0 := sv0
				r0 += sv1
			end
		end
		ret
	end

vmf_run:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv0 := a0
			sv1 := sv0
			sv1 += 1
			sv2 := sv1
			sv2 += 2
			if sv0 == 0 then
				r0 = 0
				goto vmf_exit
			end
			if sv0 == 1 then
				r0 := sv2
				goto vmf_exit
			end
			a0 := sv2
			invoke callee_work
			r0 += sv1
		vmf_exit:
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = 5
			invoke vmf_run
			a0 := r0
			sys_trap lsys.SYS_EXIT
		end
	end
end

region rodata, align=16
_intl_tbl_blob:
	// Craft bytes containing x86-64 `call rel32` (0xE8) targeting both inside this blob
	// and backwards into `callee_work` past its prologue, plus `mov ebx, imm32; ret` (0xBB ... 0xC3)
	byte 0xe8, 0x05, 0x00, 0x00, 0x00
	byte 0xbb, 0x11, 0x22, 0x33, 0x44, 0xc3
	byte 0xe8, 0xa0, 0xff, 0xff, 0xff
	byte 0x48, 0xc7, 0xc3, 0x01, 0x00, 0x00, 0x00, 0xc3
	byte 0x41, 0x5c, 0x41, 0x5d, 0x41, 0x5e, 0x41, 0x5f, 0xc3
	// AArch64-looking `bl` + `add x19, x0, x1; ret` bytes
	dword 0x94000002, 0x8b010013, 0xd65f03c0, 0x97ffffe0
end

emit text
emit rodata
text_end:
EOF

# ---- 3. Hydro-compiled multi-exit + dense match/jump-table function ----
cat > "$TMP/hydro_jt.hydro" <<'EOF'
module_version 1, 0, 0

region text

function _helper(x: u64, y: u64): u64
	return (x * 3) + (y ^ 5)
end

export function dispatch_jt(tag: u64, a: u64, b: u64): u64
	if tag == 99 then
		return 0
	end
	local acc: u64 = _helper(a, b)
	match tag
		when 0 then return acc + 10
		when 1 then return _helper(acc, a) + 1
		when 2 then return _helper(acc, b) + 2
		when 3 then return _helper(acc + 1, a ^ b) + 3
		when 4 then return acc * 5 + b
		when 5 then return _helper(a, acc) + 5
		when 6 then return (acc ^ a) + b + 6
		when 7 then return _helper(b, acc) + 7
		when 8 then return acc + a + b + 8
		when 9 then return _helper(a + 1, b + 2) + acc
		else return acc ^ 0x55
	end
end

end
EOF

"$HYDRO" compile --reproducible "$TMP/hydro_jt.hydro" -o "$TMP/hydro_jt.asm"

cat > "$TMP/hydro_jt_main.asm" <<EOF
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "$TMP/hydro_jt.asm" as hjt

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=text_end)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = 3
			a1 = 11
			a2 = 22
			invoke hjt.dispatch_jt
			a0 := r0
			sys_trap lsys.SYS_EXIT
		end
	end
end

emit text
emit hjt.text
text_end:
EOF

# ---- 4. Genuine ABI callee-saved clobber bugs (direct, diamond, tail-called, restore-then-clobber, pre-JT, tail-exit) ----
cat > "$TMP/real_clob_x64.asm" <<'EOF'
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=text_end)

region text, align=16
ok_leaf:
	mov rax, rdi
	ret

bad_direct:
	mov rbx, rdi
	add rbx, 1
	mov rax, rbx
	ret

bad_diamond:
	test rdi, rdi
	jz .unsaved
	push r12
	mov r12, rdi
	pop r12
	jmp .join
.unsaved:
	nop
.join:
	mov r12, rdi
	mov rax, r12
	ret

bad_tail_callee:
	mov r13, rdi
	mov rax, r13
	ret

caller_of_tail:
	jmp bad_tail_callee

bad_restore_then_clob:
	push r14
	mov r14, rdi
	pop r14
	mov r14, 1
	mov rax, r14
	ret

bad_pre_jt:
	mov r15, rdi
	lea rcx, [rip + .arm0]
	jmp rcx
.arm0:
	mov rax, r15
	ret

bad_tail_exit:
	mov rbx, rdi
	jmp ok_leaf

_start:
	mov rdi, 5
	call bad_direct
	mov rdi, rax
	call bad_diamond
	mov rdi, rax
	call caller_of_tail
	mov rdi, rax
	call bad_restore_then_clob
	mov rdi, rax
	call bad_pre_jt
	mov rdi, rax
	call bad_tail_exit
	mov rdi, rax
	mov eax, lsys.SYS_EXIT
	syscall
end

emit text
text_end:
EOF

cat > "$TMP/real_clob_a64.asm" <<'EOF'
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=text_end)

region text, align=16
ok_leaf:
	ret

bad_direct:
	add x19, x0, x1
	mov x0, x19
	ret

bad_diamond:
	cbz x0, .unsaved
	str x20, [sp, -16]!
	mov x20, x0
	ldr x20, [sp], 16
	b .join
.unsaved:
	nop
.join:
	add x20, x0, 1
	mov x0, x20
	ret

bad_tail_callee:
	add x21, x0, 1
	mov x0, x21
	ret

caller_of_tail:
	b bad_tail_callee

bad_restore_then_clob:
	stp x22, x23, [sp, -16]!
	mov x22, x0
	ldp x22, x23, [sp], 16
	mov x22, 1
	mov x0, x22
	ret

bad_pre_jt:
	mov x24, x0
	adr x9, .arm0
	br x9
.arm0:
	mov x0, x24
	ret

bad_tail_exit:
	mov x25, x0
	b ok_leaf

_start:
	mov x0, 5
	mov x1, 6
	bl bad_direct
	bl bad_diamond
	bl caller_of_tail
	bl bad_restore_then_clob
	bl bad_pre_jt
	bl bad_tail_exit
	mov x8, lsys.SYS_EXIT
	svc 0
end

emit text
text_end:
EOF

python3 - "$SAP" "$WB" "$TMP" <<'PY'
import json, os, subprocess, sys

SAP, WB, TMP = sys.argv[1:4]

# 1 & 2. .rodata blob + vmf_exit on both x64 and a64
for abi, tag in (("sysv_x64", "x64"), ("aapcs64", "a64")):
    b = os.path.join(TMP, f"blob_exit_{tag}")
    s = b + ".defogger"
    subprocess.run([SAP, "build", "--opt", "max", "--prune", "--target", abi, "-g", s,
                    os.path.join(TMP, "blob_and_exit.asm"), "-o", b], check=True)
    doc = json.loads(subprocess.check_output([WB, "doctor", b, "-g", s], text=True))
    clobs = [f for f in doc["findings"] if f["rule"] == "abi-callee-saved-clobber"]
    assert clobs == [], (tag, "blob_and_exit false positive:", clobs)
    fns = json.loads(subprocess.check_output([WB, "funcs", b, "-g", s], text=True))["functions"]
    fnames = {f["name"] for f in fns}
    assert "_intl_tbl_blob" not in fnames, (tag, fnames)
print("  PASS: .rodata blob (with 0xE8/mov rbx/ret bytes) & internal vmf_exit label -> 0 false ABI clobbers (x64+a64)")

# 3. Hydro multi-exit + jump-table function on both x64 and a64
for abi, tag in (("sysv_x64", "x64"), ("aapcs64", "a64")):
    subprocess.run([SAP, "check", "--target", abi, "--contracts",
                    os.path.join(TMP, "hydro_jt_main.asm")], check=True, stdout=subprocess.DEVNULL)
    b = os.path.join(TMP, f"hydro_jt_{tag}")
    s = b + ".defogger"
    subprocess.run([SAP, "build", "--opt", "max", "--prune", "--target", abi, "-g", s,
                    os.path.join(TMP, "hydro_jt_main.asm"), "-o", b], check=True)
    doc = json.loads(subprocess.check_output([WB, "doctor", b, "-g", s], text=True))
    clobs = [f for f in doc["findings"] if f["rule"] == "abi-callee-saved-clobber"]
    assert clobs == [], (tag, "hydro_jt false positive:", clobs)
print("  PASS: Hydro multi-exit + dense match/jump-table -> 0 false ABI clobbers (x64+a64)")

# 4. Genuine ABI callee-saved clobber bugs STILL PROVEN on both x64 and a64:
#    direct, diamond partial-save, tail-called callee, restore-then-clobber, pre-jump-table, and tail-call exit!
for abi, tag, src, exp_pairs in (
    ("sysv_x64", "x64", "real_clob_x64.asm", {
        ("bad_direct", 3),
        ("bad_diamond", 12),
        ("bad_tail_callee", 13),
        ("bad_restore_then_clob", 14),
        ("bad_pre_jt", 15),
        ("bad_tail_exit", 3),
    }),
    ("aapcs64",  "a64", "real_clob_a64.asm", {
        ("bad_direct", 19),
        ("bad_diamond", 20),
        ("bad_tail_callee", 21),
        ("bad_restore_then_clob", 22),
        ("bad_pre_jt", 24),
        ("bad_tail_exit", 25),
    }),
):
    b = os.path.join(TMP, f"real_clob_{tag}")
    s = b + ".defogger"
    subprocess.run([SAP, "build", "--target", abi, "-g", s,
                    os.path.join(TMP, src), "-o", b], check=True)
    fns = json.loads(subprocess.check_output([WB, "funcs", b, "-g", s], text=True))["functions"]
    by_va = {int(f["va"], 16): f["name"] for f in fns}
    doc = json.loads(subprocess.check_output([WB, "doctor", b, "-g", s], text=True))
    clobs = [f for f in doc["findings"] if f["rule"] == "abi-callee-saved-clobber" and f["tier"] == "PROVEN"]
    got_pairs = {(by_va.get(int(f["slice"][0]["va"], 16), "?"), f["state"]["aux"]) for f in clobs}
    assert exp_pairs.issubset(got_pairs), (tag, "missed genuine ABI clobber!", exp_pairs - got_pairs, got_pairs)
print("  PASS: direct, diamond, tail-called, restore-then-clobber, pre-JT & tail-exit ABI clobbers ALL PROVEN (x64+a64)")
PY

echo "=== ALL ISSUE #267 DEFOGGER-WB ABI DOCTOR REGRESSION TESTS PASSED ==="
