#!/usr/bin/env bash
# tests/test_std_hw_iommu.sh — Dual-Arch (sysv_x64 + aapcs64 + darwin_a64) Intel VT-d & ARM SMMUv3 IOMMU Suite (Issue #120)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/test_std_hw_iommu.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_hw_iommu.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 0/1 Freestanding Check ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/hw/iommu.hydro" as iommu
EOF

for abi in sysv_x64 aapcs64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

if grep -rnE 'import[[:space:]]+"std/(os|abi/(linux|darwin|win32))' std/hw/iommu.hydro; then
	echo "FAIL: std/hw/iommu.hydro imports OS module"
	exit 1
fi
if grep -rnE '(^|[[:space:]])(svc|syscall|sys_trap)([[:space:]]|$)' std/hw/iommu.hydro; then
	echo "FAIL: std/hw/iommu.hydro contains svc/syscall/sys_trap"
	exit 1
fi
if grep -rn 'abi\.s5' std/hw/iommu.hydro; then
	echo "FAIL: abi.s5 found in std/hw/iommu.hydro"
	exit 1
fi
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64 and 100% Layer 0/1 freestanding + pin-safe."

echo "=== 2. Direct Per-File --no-simd --contracts --lint --fmt --pin-safe Gate ==="
mod_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe std/hw/iommu.hydro)
echo "$mod_out"
if [ "$(printf '%s\n' "$mod_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	echo "FAIL: std/hw/iommu.hydro failed per-file --contracts --lint --fmt --pin-safe gate"
	exit 1
fi
echo "PASS: Direct per-file gate clean (0 findings on all 3 targets)."

echo "=== 3. Combined Pin-Safe Contract Proof (sysv_x64, aapcs64, darwin_a64) ==="
cat > "$TMP/check_pin.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/hw/iommu.hydro" as iommu

org 0x400000

emit iommu.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt "$TMP/check_pin.asm")
echo "$check_out"
if [ "$(printf '%s\n' "$check_out" | grep -c '17 proven, 0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	echo "FAIL: expected '17 proven, 0 violated, 0 unproven, 0 findings' on all 3 targets"
	exit 1
fi
echo "PASS: 17/17 contracts PROVEN with 0 violated, 0 unproven, 0 findings on all 3 targets!"

if [ -x ./hydro ]; then
	echo "=== 4. Hydro FFI Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/hw/iommu.hydro" as iommu

region text
export function check_vtd(re: *iommu.VtdRootEntry, ce: *iommu.VtdContextEntry): u64
	iommu.vtd_root_set(re, 0x100000)
	iommu.vtd_ctx_set(ce, 0x200000, 7, true)
	local pte: u64 = iommu.vtd_slpte_make(0x300000, iommu.VTD_PTE_R | iommu.VTD_PTE_W | iommu.VTD_PTE_SNP)
	local flush: bool = iommu.vtd_needs_pwc_flush(0x200)
	local off: u32 = iommu.vtd_iotlb_reg_offset(0x2000)
	if flush then
		return pte + (off as u64)
	end
	return pte
end

export function check_smmu(ste: *iommu.SmmuSte, cd: *iommu.SmmuCd, cmd: *iommu.SmmuCmd, ev: *const iommu.SmmuEvent): u64
	iommu.smmu_ste_set_stage1(ste, 0x100040)
	iommu.smmu_ste_set_bypass(ste)
	iommu.smmu_cd_set(cd, 0x200000, 16, 42, 0xff)
	iommu.smmu_cmd_cfgi_ste(cmd, 0x102, true)
	iommu.smmu_cmd_cfgi_all(cmd)
	iommu.smmu_cmd_tlbi_nh_all(cmd, 9)
	iommu.smmu_cmd_tlbi_nh_va(cmd, 42, 0x10000000, true)
	iommu.smmu_cmd_sync(cmd)
	local code: u8 = iommu.smmu_event_code(ev)
	local sid: u32 = iommu.smmu_event_sid(ev)
	local iova: u64 = iommu.smmu_event_iova(ev)
	return iova + (sid as u64) + (code as u64)
end
end
EOF
	hydro_out=$(./hydro check "$TMP/check_hydro.hydro")
	echo "$hydro_out"
	echo "PASS: ./hydro check succeeded importing and calling all 16 std/hw/iommu.hydro functions!"
fi

echo "=== 5. Dual-Arch Runtime Vector, Alignment Guard & Narrow-Param Masking Suite (--no-simd) ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/hw/iommu.hydro" as iommu

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// Compile-time structural & constant assertions
assert iommu.VTD_VER == 0x00
assert iommu.VTD_CAP == 0x08
assert iommu.VTD_ECAP == 0x10
assert iommu.VTD_GCMD == 0x18
assert iommu.VTD_GSTS == 0x1c
assert iommu.VTD_RTADDR == 0x20
assert iommu.VTD_CCMD == 0x28
assert iommu.VTD_FSTS == 0x34
assert iommu.VTD_FECTL == 0x38
assert iommu.VTD_FEDATA == 0x3c
assert iommu.VTD_FEADDR == 0x40
assert iommu.VtdRootEntry.SIZE == 16
assert iommu.VtdContextEntry.SIZE == 16

assert iommu.SMMU_IDR0 == 0x00
assert iommu.SMMU_IDR1 == 0x04
assert iommu.SMMU_CR0 == 0x20
assert iommu.SMMU_CR0ACK == 0x24
assert iommu.SMMU_CR1 == 0x28
assert iommu.SMMU_CR2 == 0x2c
assert iommu.SMMU_GERROR == 0x60
assert iommu.SMMU_GERRORN == 0x64
assert iommu.SMMU_STRTAB_BASE == 0x80
assert iommu.SMMU_STRTAB_BASE_CFG == 0x88
assert iommu.SMMU_CMDQ_BASE == 0x90
assert iommu.SMMU_CMDQ_PROD == 0x98
assert iommu.SMMU_CMDQ_CONS == 0x9c
assert iommu.SMMU_EVENTQ_BASE == 0xa0
assert iommu.SMMU_EVENTQ_PROD == 0xa8
assert iommu.SMMU_EVENTQ_CONS == 0xac
assert iommu.CMD_CFGI_STE == 0x03
assert iommu.CMD_CFGI_ALL == 0x04
assert iommu.CMD_TLBI_NH_ALL == 0x10
assert iommu.CMD_TLBI_NH_VA == 0x12
assert iommu.CMD_SYNC == 0x46
assert iommu.SmmuSte.SIZE == 64
assert iommu.SmmuCd.SIZE == 64
assert iommu.SmmuCmd.SIZE == 16
assert iommu.SmmuEvent.SIZE == 32

emit iommu.text

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		// ---- 1. VT-d vtd_root_set (valid + misaligned + null) ----
		addr.near @a0, buf_root
		movi @a1, 0x0000000123456000
		invoke iommu.vtd_root_set

		addr.near @t0, buf_root
		t1 = mem64[t0 + iommu.VtdRootEntry.lo]
		movi @a1, 0x0000000123456001
		if t1 ~= a1 then
			a0 = 1
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.VtdRootEntry.hi]
		if t1 ~= 0 then
			a0 = 2
			goto .exit_code
		end

		// Misaligned ctp_phys must clear entry to 0 (Present=0)
		addr.near @a0, buf_root
		movi @a1, 0x0000000123456001
		invoke iommu.vtd_root_set
		addr.near @t0, buf_root
		t1 = mem64[t0 + iommu.VtdRootEntry.lo]
		if t1 ~= 0 then
			a0 = 3
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.VtdRootEntry.hi]
		if t1 ~= 0 then
			a0 = 4
			goto .exit_code
		end

		// Null pointer guard
		a0 = 0
		movi @a1, 0x1000
		invoke iommu.vtd_root_set

		// ---- 2. VT-d vtd_ctx_set (48b, 39b, narrow-param masking, misaligned, null) ----
		addr.near @a0, buf_ctx
		movi @a1, 0x0000000234567000
		movi @a2, 0x1234
		a3 = 1
		invoke iommu.vtd_ctx_set

		addr.near @t0, buf_ctx
		t1 = mem64[t0 + iommu.VtdContextEntry.lo]
		movi @a1, 0x0000000234567001
		if t1 ~= a1 then
			a0 = 5
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.VtdContextEntry.hi]
		movi @a1, (0x1234 << 8) | iommu.VTD_CTX_AW_48
		if t1 ~= a1 then
			a0 = 6
			goto .exit_code
		end

		// Narrow param masking: dirty upper bits in domain_id (u16) and aw_48bit (bool, low byte 0x00)
		addr.near @a0, buf_ctx
		movi @a1, 0x0000000234567000
		movi @a2, 0xdeadbeef00005678
		movi @a3, 0xdeadbeef00000100
		invoke iommu.vtd_ctx_set

		addr.near @t0, buf_ctx
		t1 = mem64[t0 + iommu.VtdContextEntry.hi]
		movi @a1, (0x5678 << 8) | iommu.VTD_CTX_AW_39
		if t1 ~= a1 then
			a0 = 7
			goto .exit_code
		end

		// Misaligned slptptr_phys must clear entry to 0
		addr.near @a0, buf_ctx
		movi @a1, 0x0000000234567008
		a2 = 1
		a3 = 1
		invoke iommu.vtd_ctx_set
		addr.near @t0, buf_ctx
		t1 = mem64[t0 + iommu.VtdContextEntry.lo]
		if t1 ~= 0 then
			a0 = 8
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.VtdContextEntry.hi]
		if t1 ~= 0 then
			a0 = 9
			goto .exit_code
		end

		// Null pointer guard
		a0 = 0
		movi @a1, 0x1000
		a2 = 1
		a3 = 1
		invoke iommu.vtd_ctx_set

		// ---- 3. VT-d vtd_slpte_make (valid, superpage, misaligned) ----
		movi @a0, 0x0000000345678000
		movi @a1, iommu.VTD_PTE_R | iommu.VTD_PTE_W | iommu.VTD_PTE_SNP
		invoke iommu.vtd_slpte_make
		movi @t0, 0x0000000345678803
		if r0 ~= t0 then
			a0 = 10
			goto .exit_code
		end

		movi @a0, 0x0000000400000000
		movi @a1, iommu.VTD_PTE_R | iommu.VTD_PTE_W | iommu.VTD_PTE_SUPER
		invoke iommu.vtd_slpte_make
		movi @t0, 0x0000000400000083
		if r0 ~= t0 then
			a0 = 11
			goto .exit_code
		end

		// Misaligned phys -> 0
		movi @a0, 0x0000000345678004
		a1 = iommu.VTD_PTE_R | iommu.VTD_PTE_W
		invoke iommu.vtd_slpte_make
		if r0 ~= 0 then
			a0 = 12
			goto .exit_code
		end

		// ---- 4. VT-d vtd_needs_pwc_flush & vtd_iotlb_reg_offset ----
		movi @a0, 0x0000000000000200
		invoke iommu.vtd_needs_pwc_flush
		if r0 ~= 1 then
			a0 = 13
			goto .exit_code
		end

		movi @a0, 0x0000000000000201
		invoke iommu.vtd_needs_pwc_flush
		if r0 ~= 0 then
			a0 = 14
			goto .exit_code
		end

		movi @a0, (0x20 << 8) | 1
		invoke iommu.vtd_iotlb_reg_offset
		movi @t0, 0x208
		if r0 ~= t0 then
			a0 = 15
			goto .exit_code
		end

		movi @a0, 0xffff00000003ffff
		invoke iommu.vtd_iotlb_reg_offset
		movi @t0, 0x3ff8
		if r0 ~= t0 then
			a0 = 16
			goto .exit_code
		end

		// ---- 5. SMMUv3 smmu_ste_set_stage1 & smmu_ste_set_bypass ----
		addr.near @a0, buf_ste
		movi @a1, 0x0000000100002040
		invoke iommu.smmu_ste_set_stage1

		addr.near @t0, buf_ste
		t1 = mem64[t0 + iommu.SmmuSte.dw0]
		movi @a1, 0x000000010000204b
		if t1 ~= a1 then
			a0 = 17
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.SmmuSte.dw1]
		movi @a1, iommu.SMMU_STE_S1_DW1
		if t1 ~= a1 then
			a0 = 18
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.SmmuSte.dw2]
		if t1 ~= 0 then
			a0 = 19
			goto .exit_code
		end

		// Misaligned cd_phys (32B aligned, not 64B) must zero STE
		addr.near @a0, buf_ste
		movi @a1, 0x0000000100002020
		invoke iommu.smmu_ste_set_stage1
		addr.near @t0, buf_ste
		t1 = mem64[t0 + iommu.SmmuSte.dw0]
		if t1 ~= 0 then
			a0 = 20
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.SmmuSte.dw1]
		if t1 ~= 0 then
			a0 = 21
			goto .exit_code
		end

		// Bypass STE
		addr.near @a0, buf_ste
		invoke iommu.smmu_ste_set_bypass
		addr.near @t0, buf_ste
		t1 = mem64[t0 + iommu.SmmuSte.dw0]
		if t1 ~= 0x09 then
			a0 = 22
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.SmmuSte.dw1]
		if t1 ~= 0 then
			a0 = 23
			goto .exit_code
		end

		// Null pointer guards
		a0 = 0
		a1 = 0x40
		invoke iommu.smmu_ste_set_stage1
		a0 = 0
		invoke iommu.smmu_ste_set_bypass

		// ---- 6. SMMUv3 smmu_cd_set (valid, narrow-param masking, misaligned, null) ----
		addr.near @a0, buf_cd
		movi @a1, 0x0000000200004000
		movi @a2, 0xdeadbeef000000d0
		movi @a3, 0xdeadbeef00001234
		movi @a4, 0x00000000000000ff
		invoke iommu.smmu_cd_set

		addr.near @t0, buf_cd
		t1 = mem64[t0 + iommu.SmmuCd.dw0]
		movi @a1, iommu.SMMU_CD_DW0_BASE | 16 | (0x1234 << 48)
		if t1 ~= a1 then
			a0 = 24
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.SmmuCd.dw1]
		movi @a1, 0x0000000200004000
		if t1 ~= a1 then
			a0 = 25
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.SmmuCd.dw2]
		if t1 ~= 0 then
			a0 = 26
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.SmmuCd.dw3]
		if t1 ~= 0xff then
			a0 = 27
			goto .exit_code
		end

		// Misaligned ttbr0_phys must zero CD
		addr.near @a0, buf_cd
		movi @a1, 0x0000000200004040
		a2 = 16
		a3 = 1
		a4 = 0xff
		invoke iommu.smmu_cd_set
		addr.near @t0, buf_cd
		t1 = mem64[t0 + iommu.SmmuCd.dw0]
		if t1 ~= 0 then
			a0 = 28
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.SmmuCd.dw3]
		if t1 ~= 0 then
			a0 = 29
			goto .exit_code
		end

		// Null pointer guard
		a0 = 0
		movi @a1, 0x1000
		a2 = 16
		a3 = 1
		a4 = 0xff
		invoke iommu.smmu_cd_set

		// ---- 7. SMMUv3 Command Builders ----
		// CMD_CFGI_STE (dirty upper bits in sid & leaf)
		addr.near @a0, buf_cmd
		movi @a1, 0xdeadbeef00000102
		movi @a2, 0xdeadbeef00000001
		invoke iommu.smmu_cmd_cfgi_ste
		addr.near @t0, buf_cmd
		t1 = mem64[t0 + iommu.SmmuCmd.dw0]
		movi @a1, (0x00000102 << 32) | iommu.CMD_CFGI_STE
		if t1 ~= a1 then
			a0 = 30
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.SmmuCmd.dw1]
		if t1 ~= 1 then
			a0 = 31
			goto .exit_code
		end

		// CMD_CFGI_STE leaf=false with dirty upper bits
		addr.near @a0, buf_cmd
		a1 = 5
		movi @a2, 0xdeadbeef00000100
		invoke iommu.smmu_cmd_cfgi_ste
		addr.near @t0, buf_cmd
		t1 = mem64[t0 + iommu.SmmuCmd.dw1]
		if t1 ~= 0 then
			a0 = 32
			goto .exit_code
		end

		// CMD_CFGI_ALL
		addr.near @a0, buf_cmd
		invoke iommu.smmu_cmd_cfgi_all
		addr.near @t0, buf_cmd
		t1 = mem64[t0 + iommu.SmmuCmd.dw0]
		if t1 ~= iommu.CMD_CFGI_ALL then
			a0 = 33
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.SmmuCmd.dw1]
		if t1 ~= 31 then
			a0 = 34
			goto .exit_code
		end

		// CMD_TLBI_NH_ALL (dirty upper bits in vmid)
		addr.near @a0, buf_cmd
		movi @a1, 0xdeadbeef0000abcd
		invoke iommu.smmu_cmd_tlbi_nh_all
		addr.near @t0, buf_cmd
		t1 = mem64[t0 + iommu.SmmuCmd.dw0]
		movi @a1, (0xabcd << 32) | iommu.CMD_TLBI_NH_ALL
		if t1 ~= a1 then
			a0 = 35
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.SmmuCmd.dw1]
		if t1 ~= 0 then
			a0 = 36
			goto .exit_code
		end

		// CMD_TLBI_NH_VA (dirty asid, unaligned low iova bits, leaf=1)
		addr.near @a0, buf_cmd
		movi @a1, 0xdeadbeef00000042
		movi @a2, 0x0000001234567abc
		a3 = 1
		invoke iommu.smmu_cmd_tlbi_nh_va
		addr.near @t0, buf_cmd
		t1 = mem64[t0 + iommu.SmmuCmd.dw0]
		movi @a1, (0x0042 << 48) | iommu.CMD_TLBI_NH_VA
		if t1 ~= a1 then
			a0 = 37
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.SmmuCmd.dw1]
		movi @a1, 0x0000001234567001
		if t1 ~= a1 then
			a0 = 38
			goto .exit_code
		end

		// CMD_TLBI_NH_VA leaf=false with dirty upper bits
		addr.near @a0, buf_cmd
		a1 = 0x42
		movi @a2, 0x0000001234567fff
		movi @a3, 0xdeadbeef00000100
		invoke iommu.smmu_cmd_tlbi_nh_va
		addr.near @t0, buf_cmd
		t1 = mem64[t0 + iommu.SmmuCmd.dw1]
		movi @a1, 0x0000001234567000
		if t1 ~= a1 then
			a0 = 39
			goto .exit_code
		end

		// CMD_SYNC
		addr.near @a0, buf_cmd
		invoke iommu.smmu_cmd_sync
		addr.near @t0, buf_cmd
		t1 = mem64[t0 + iommu.SmmuCmd.dw0]
		if t1 ~= iommu.CMD_SYNC then
			a0 = 40
			goto .exit_code
		end
		t1 = mem64[t0 + iommu.SmmuCmd.dw1]
		if t1 ~= 0 then
			a0 = 41
			goto .exit_code
		end

		// ---- 8. SMMUv3 Event Decoder ----
		addr.near @t0, buf_ev
		movi @t1, (0x00000308 << 32) | 0x10
		mem64[t0 + iommu.SmmuEvent.dw0] = t1
		t1 = 0
		mem64[t0 + iommu.SmmuEvent.dw1] = t1
		movi @t1, 0x00000000deadb000
		mem64[t0 + iommu.SmmuEvent.dw2] = t1
		t1 = 0
		mem64[t0 + iommu.SmmuEvent.dw3] = t1

		addr.near @a0, buf_ev
		invoke iommu.smmu_event_code
		if r0 ~= 0x10 then
			a0 = 42
			goto .exit_code
		end

		addr.near @a0, buf_ev
		invoke iommu.smmu_event_sid
		movi @t0, 0x308
		if r0 ~= t0 then
			a0 = 43
			goto .exit_code
		end

		addr.near @a0, buf_ev
		invoke iommu.smmu_event_iova
		movi @t0, 0x00000000deadb000
		if r0 ~= t0 then
			a0 = 44
			goto .exit_code
		end

		// Null pointer guards on event decoders
		a0 = 0
		invoke iommu.smmu_event_code
		if r0 ~= 0 then
			a0 = 45
			goto .exit_code
		end
		a0 = 0
		invoke iommu.smmu_event_sid
		if r0 ~= 0 then
			a0 = 46
			goto .exit_code
		end
		a0 = 0
		invoke iommu.smmu_event_iova
		if r0 ~= 0 then
			a0 = 47
			goto .exit_code
		end

		a0 = 0
	.exit_code:
		sys_trap lsys.SYS_EXIT
	end

align 4096
text_end:

region bss, nobits
buf_root:
	reserve u8[iommu.VtdRootEntry.SIZE]
buf_ctx:
	reserve u8[iommu.VtdContextEntry.SIZE]
buf_ste:
	reserve u8[iommu.SmmuSte.SIZE]
buf_cd:
	reserve u8[iommu.SmmuCd.SIZE]
buf_cmd:
	reserve u8[iommu.SmmuCmd.SIZE]
buf_ev:
	reserve u8[iommu.SmmuEvent.SIZE]
end

emit bss
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/rt_x64"
chmod +x "$TMP/rt_x64"
if [ "$X64_CAN_RUN" -eq 1 ]; then
	run_x64 "$TMP/rt_x64"
	echo "PASS: sysv_x64 native runtime test passed (all 47 assertions)!"
else
	echo "SKIP: sysv_x64 execution unavailable on this host"
fi

"$SAPPHIRE" build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/rt_a64"
chmod +x "$TMP/rt_a64"
if [ "$A64_CAN_RUN" -eq 1 ]; then
	run_a64 "$TMP/rt_a64"
	echo "PASS: aapcs64 qemu-aarch64 runtime test passed (all 47 assertions)!"
else
	echo "SKIP: aapcs64 execution unavailable on this host"
fi

echo "ALL std/hw/iommu.hydro TESTS PASSED!"
