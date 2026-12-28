#!/usr/bin/env bash
# tests/test_std_hw.sh — Dual-Arch (sysv_x64 + aapcs64 + darwin_a64) Freestanding Hardware,
# Firmware, Storage & Arch Definitions Suite (Issue #108)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/test_std_hw.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_hw.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/abi/pci.asm
	std/hw/pci.hydro
	std/hw/acpi.hydro
	std/hw/fdt.hydro
	std/abi/uefi.asm
	std/hw/virtio.hydro
	std/storage/gpt.hydro
	std/hw/nvme.hydro
	std/hw/ahci.asm
	std/arch/x86_64.asm
	std/arch/aarch64.asm
)

echo "=== 1. Zero-Byte-on-Import & Layer 0/1 Freestanding Check ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/abi/pci.asm" as pci_abi
import "std/hw/pci.hydro" as pci
import "std/hw/acpi.hydro" as acpi
import "std/hw/fdt.hydro" as fdt
import "std/abi/uefi.asm" as uefi
import "std/hw/virtio.hydro" as virtio
import "std/storage/gpt.hydro" as gpt
import "std/hw/nvme.hydro" as nvme
import "std/hw/ahci.asm" as ahci
import "std/arch/x86_64.asm" as x64
import "std/arch/aarch64.asm" as a64
EOF

for abi in sysv_x64 aapcs64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

if grep -rnE 'import[[:space:]]+"std/(os|abi/(linux|darwin|win32))' "${MODULES[@]}"; then
	echo "FAIL: Layer 0/1 module imports OS module"
	exit 1
fi
if grep -rnE '(^|[[:space:]])(svc|syscall|sys_trap)([[:space:]]|$)' "${MODULES[@]}"; then
	echo "FAIL: Layer 0/1 module contains svc/syscall/sys_trap"
	exit 1
fi
if grep -rn 'abi\.s5' "${MODULES[@]}"; then
	echo "FAIL: abi.s5 found in Layer 0/1 std/ module"
	exit 1
fi
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64 and 100% Layer 0/1 freestanding + pin-safe."

echo "=== 2. Combined Contracts, Pin-Safety, --no-simd, --lint, --fmt (sysv_x64, aapcs64, darwin_a64) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/hash/crc32.hydro" as crc32
import "std/hw/pci.hydro" as pci
import "std/hw/acpi.hydro" as acpi
import "std/hw/fdt.hydro" as fdt
import "std/hw/virtio.hydro" as virtio
import "std/storage/gpt.hydro" as gpt
import "std/hw/nvme.hydro" as nvme

org 0x400000

emit crc32.rodata
emit crc32.text
emit pci.text
emit acpi.text
emit fdt.text
emit virtio.text
emit gpt.text
emit nvme.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm")
echo "$check_out"
if [ "$(printf '%s\n' "$check_out" | grep -c '48 proven, 0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	echo "FAIL: expected '48 proven, 0 violated, 0 unproven, 0 findings' on all 3 targets"
	exit 1
fi
echo "PASS: 48/48 contracts PROVEN with 0 violated, 0 unproven, 0 findings on all 3 targets!"

echo "=== 2a. Per-File --no-simd --contracts --lint --fmt --pin-safe Gate ==="
for mod in "${MODULES[@]}"; do
	mod_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe "$mod")
	if [ "$(printf '%s\n' "$mod_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
		echo "$mod_out"
		echo "FAIL: $mod failed per-file --contracts --lint --fmt --pin-safe gate"
		exit 1
	fi
done
echo "PASS: All 11 modules passed per-file --no-simd --contracts --lint --fmt --pin-safe (0 findings on all 3 targets)!"

if [ -x ./hydro ]; then
	echo "=== 2b. Hydro FFI Check (all 11 modules) ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/abi/pci.asm" as pci_abi
import "std/hw/pci.hydro" as pci
import "std/hw/acpi.hydro" as acpi
import "std/hw/fdt.hydro" as fdt
import "std/abi/uefi.asm" as uefi
import "std/hw/virtio.hydro" as virtio
import "std/storage/gpt.hydro" as gpt
import "std/hw/nvme.hydro" as nvme
import "std/hw/ahci.asm" as ahci
import "std/arch/x86_64.asm" as x64
import "std/arch/aarch64.asm" as a64

region text
export function check_pci_acpi(buf: *const u8, rev: *u8, view: *acpi.EntryView): u64
	local off: u64 = pci.ecam_offset(1, 2, 3, 0x10)
	local addr: u64 = pci.ecam_addr(0xe0000000, 1, 2, 3, 0x10)
	local c1: u16 = pci.next_capability(buf, 256, 0)
	local c2: u16 = pci.find_capability(buf, 256, 0x10)
	local e1: u16 = pci.next_ext_capability(buf, 4096, 0)
	local e2: u16 = pci.find_ext_capability(buf, 4096, 1)
	local b64: bool = pci.bar_is_64bit(4)
	local bio: bool = pci.bar_is_io(1)
	local ok1: bool = acpi.checksum_valid(buf, 36)
	local ok2: bool = acpi.validate_rsdp(buf, 36, rev)
	local ok3: bool = acpi.validate_sdt(buf, 64, 0)
	local n1: usize = acpi.xsdt_entry_count(buf, 64)
	local a1: u64 = acpi.xsdt_entry_addr(buf, 64, 0)
	local n2: usize = acpi.rsdt_entry_count(buf, 64)
	local a2: u64 = acpi.rsdt_entry_addr(buf, 64, 0)
	local m1: bool = acpi.madt_next_entry(buf, 64, 0, view)
	local n3: usize = acpi.mcfg_entry_count(buf, 64)
	local a3: u64 = acpi.mcfg_entry_at(buf, 64, 0)
	local d1: bool = acpi.dmar_next_entry(buf, 64, 0, view)
	local i1: bool = acpi.iort_next_node(buf, 64, 0, view)
	if b64 and bio and ok1 and ok2 and ok3 and m1 and d1 and i1 then
		return off + addr + a1 + a2 + a3 + (c1 as u64) + (c2 as u64) + (e1 as u64) + (e2 as u64) + (n1 as u64) + (n2 as u64) + (n3 as u64)
	end
	return 0
end

export function check_fdt_virtio(buf: *const u8, info: *fdt.Info, rsv: *fdt.ReserveEntry, tok: *fdt.Token, q: *virtio.SplitQueue, desc: *virtio.VirtqDesc): i64
	local v32: u32 = fdt.read_be32(buf)
	local v64: u64 = fdt.read_be64(buf)
	local ok1: bool = fdt.parse_header(buf, 128, info)
	local ok2: bool = fdt.read_mem_rsv(buf, info, 0, rsv)
	local st: i64 = fdt.next_token(buf, info, 0, 0, tok)
	local idx: i32 = virtio.alloc_desc(q)
	local f1: bool = virtio.free_desc(q, 0)
	local s1: bool = virtio.submit_chain(q, 0)
	local ok_q: bool = virtio.queue_init(q, desc, buf as *u8, buf as *u8, 4)
	if ok1 and ok2 and ok_q and f1 and s1 and v32 == 0 and v64 == 0 then
		return st + (idx as i64)
	end
	return 0
end

export function check_storage_nvme(rw: *u8, ent: *const gpt.Entry, sqe: *nvme.Sqe, cqe: *const nvme.Cqe, prp: *u64, elem: *virtio.VirtqUsedElem): u64
	local m1: bool = gpt.is_protective_mbr(rw, 512)
	local m2: bool = gpt.build_protective_mbr(rw, 512, 2048)
	local c: u32 = gpt.compute_header_crc32(rw, 92)
	local v1: bool = gpt.validate_header(rw, 92, rw, 512)
	local v2: bool = gpt.finalize_header(rw, 92, rw, 512)
	local u1: bool = gpt.entry_is_used(ent)
	local pcnt: i32 = nvme.build_prp_list(sqe, 0x100000, 16384, prp, 0x200000, 4096)
	local ph: u32 = nvme.cqe_phase(cqe)
	local sc: u32 = nvme.cqe_status_code(cqe)
	local db: u64 = nvme.doorbell_offset(1, true, 0)
	local pu: bool = virtio.poll_used(0 as *virtio.SplitQueue, elem)
	if m1 and m2 and v1 and v2 and u1 and pu and pcnt >= 0 then
		return db + (c as u64) + (ph as u64) + (sc as u64)
	end
	return 0
end
end
EOF
	./hydro check "$TMP/check_hydro.hydro"
	echo "PASS: ./hydro check succeeded importing all 11 modules!"
fi

echo "=== 3. Dual-Arch Runtime Vector & Negative Bounds Test Suite (--no-simd) ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/hash/crc32.hydro" as crc32
import "std/abi/pci.asm" as pci_abi
import "std/hw/pci.hydro" as pci
import "std/hw/acpi.hydro" as acpi
import "std/hw/fdt.hydro" as fdt
import "std/abi/uefi.asm" as uefi
import "std/hw/virtio.hydro" as virtio
import "std/storage/gpt.hydro" as gpt
import "std/hw/nvme.hydro" as nvme
import "std/hw/ahci.asm" as ahci
import "std/arch/x86_64.asm" as x64
import "std/arch/aarch64.asm" as a64

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// Compile-time assertions on Layer 0 definitions
assert uefi.SystemTable.SIZE == 120
assert uefi.BootServices.SIZE == 376
assert uefi.GopModeInfo.SIZE == 36
assert uefi.EdidProtocol.SIZE == 16
assert uefi.LoadedImage.SIZE == 96
assert ahci.CmdHeader.SIZE == 32
assert ahci.PrdtEntry.SIZE == 16
assert ahci.CmdTableHeader.SIZE == 128
assert ahci.ReceivedFis.SIZE == 256
assert x64.DescriptorTableReg.SIZE == 10
assert x64.IdtEntry64.SIZE == 16
assert x64.Tss64.SIZE == 104
assert x64.PAGE_SIZE == 4096
assert x64.CR0_PG == (1 << 31)
assert a64.PAGE_SIZE == 4096
assert a64.INSN_SIZE == 4
assert a64.GICD_IROUTER == 0x6000

// ---- Read-Only DTB v17 Test Blob (big-endian) ----
// Header: 40B, pad 8B -> mem_rsvmap at 48 (32B: 1 entry + 1 terminator)
// dt_struct at 80 (112B), dt_strings at 192 (32B), totalsize = 224
align 8
v_dtb:
	// Header (40B)
	byte 0xd0, 0x0d, 0xfe, 0xed // magic
	byte 0x00, 0x00, 0x00, 0xe0 // totalsize = 224
	byte 0x00, 0x00, 0x00, 0x50 // off_dt_struct = 80
	byte 0x00, 0x00, 0x00, 0xc0 // off_dt_strings = 192
	byte 0x00, 0x00, 0x00, 0x30 // off_mem_rsvmap = 48
	byte 0x00, 0x00, 0x00, 0x11 // version = 17
	byte 0x00, 0x00, 0x00, 0x10 // last_comp_version = 16
	byte 0x00, 0x00, 0x00, 0x00 // boot_cpuid_phys = 0
	byte 0x00, 0x00, 0x00, 0x20 // size_dt_strings = 32
	byte 0x00, 0x00, 0x00, 0x70 // size_dt_struct = 112
	// 8B alignment padding to offset 48
	byte 0, 0, 0, 0, 0, 0, 0, 0
	// mem_rsvmap at 48 (32B): entry (0x80000000, 0x200000), terminator (0, 0)
	byte 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x20, 0x00, 0x00
	byte 0, 0, 0, 0, 0, 0, 0, 0
	byte 0, 0, 0, 0, 0, 0, 0, 0
	// dt_struct at 80 (112B):
	// [0] BEGIN_NODE "" (8B)
	byte 0x00, 0x00, 0x00, 0x01
	byte 0x00, 0x00, 0x00, 0x00
	// [8] PROP #address-cells (len=4, nameoff=0, val=2) (16B)
	byte 0x00, 0x00, 0x00, 0x03
	byte 0x00, 0x00, 0x00, 0x04
	byte 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x02
	// [24] PROP compatible (len=14, nameoff=15, "sapphire,virt\0" + 2B pad) (28B)
	byte 0x00, 0x00, 0x00, 0x03
	byte 0x00, 0x00, 0x00, 0x0e
	byte 0x00, 0x00, 0x00, 0x0f
	byte 's', 'a', 'p', 'p', 'h', 'i', 'r', 'e', ',', 'v', 'i', 'r', 't', 0, 0, 0
	// [52] BEGIN_NODE "mem@40000000" (12B + 4B = 20B)
	byte 0x00, 0x00, 0x00, 0x01
	byte 'm', 'e', 'm', '@', '4', '0', '0', '0', '0', '0', '0', '0', 0, 0, 0, 0
	// [72] PROP reg (len=8, nameoff=26, u64=0x40000000) (20B)
	byte 0x00, 0x00, 0x00, 0x03
	byte 0x00, 0x00, 0x00, 0x08
	byte 0x00, 0x00, 0x00, 0x1a
	byte 0x00, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00
	// [92] NOP (4B)
	byte 0x00, 0x00, 0x00, 0x04
	// [96] END_NODE (4B)
	byte 0x00, 0x00, 0x00, 0x02
	// [100] END_NODE (4B)
	byte 0x00, 0x00, 0x00, 0x02
	// [104] END (4B)
	byte 0x00, 0x00, 0x00, 0x09
	// [108] pad (4B)
	byte 0x00, 0x00, 0x00, 0x00
	// dt_strings at 192 (32B):
	// off 0:  "#address-cells\0" (15B)
	// off 15: "compatible\0"     (11B)
	// off 26: "reg\0"            (4B)
	// off 30: pad                (2B)
	byte '#', 'a', 'd', 'd', 'r', 'e', 's', 's', '-', 'c', 'e', 'l', 'l', 's', 0
	byte 'c', 'o', 'm', 'p', 'a', 't', 'i', 'b', 'l', 'e', 0
	byte 'r', 'e', 'g', 0, 0, 0
v_dtb_end:
assert (v_dtb_end - v_dtb) == 224

// Helper: compute & store ACPI checksum byte at (buf + csum_off) over len bytes
patch_acpi_csum:
	do
		let buf @ abi.arg0, len @ abi.arg1, csum_off @ abi.arg2
		let i @ abi.arg3, sum @ abi.t0, b @ abi.t1

		b = 0
		mem8[buf + csum_off] = b
		sum = 0
		i = 0
		while i <u len do
			b = mem8[buf + i]
			sum += b
			i += 1
		end
		b = 0
		b -= sum
		b &= 0xff
		mem8[buf + csum_off] = b
		ret
	end

// Helper: fail with exit code = arg0
fail_exit:
	do
		let code @ abi.arg0
		sys_trap lsys.SYS_EXIT_GROUP
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3

		// ================================================================
		// 1. PCIe ECAM + Standard & Extended Cap Walk + Cycle Detection
		// ================================================================
		a0 = 3
		a1 = 14
		a2 = 5
		a3 = 0x120
		invoke pci.ecam_offset
		movi @t0, 0x00375120
		if rv ~= t0 then
			a0 = 10
			invoke fail_exit
		end

		movi @a0, 0xe0000000
		a1 = 3
		a2 = 14
		a3 = 5
		a4 = 0x120
		invoke pci.ecam_addr
		movi @t0, 0xe0375120
		if rv ~= t0 then
			a0 = 11
			invoke fail_exit
		end

		// Overflow guard on ecam_addr
		movi @a0, 0xfffffffffffff000
		a1 = 1
		a2 = 0
		a3 = 0
		a4 = 0
		invoke pci.ecam_addr
		if rv ~= 0 then
			a0 = 12
			invoke fail_exit
		end

		// BAR helpers
		a0 = 0x0000000c
		invoke pci.bar_is_64bit
		if rv ~= 1 then
			a0 = 13
			invoke fail_exit
		end
		a0 = 0x0000c001
		invoke pci.bar_is_io
		if rv ~= 1 then
			a0 = 14
			invoke fail_exit
		end

		// Build 4096-byte PCIe config space
		addr.near @p0, bss_pci_cfg
		t0 = pci_abi.STATUS_CAP_LIST
		mem16[p0 + pci_abi.CFG_STATUS] = t0
		t0 = 0x40
		mem8[p0 + pci_abi.CFG_CAP_PTR] = t0

		// 0x40: PM (0x01) -> 0x50
		t0 = pci_abi.CAP_PM
		mem8[p0 + 0x40] = t0
		t0 = 0x50
		mem8[p0 + 0x41] = t0
		// 0x50: MSI (0x05) -> 0x70
		t0 = pci_abi.CAP_MSI
		mem8[p0 + 0x50] = t0
		t0 = 0x70
		mem8[p0 + 0x51] = t0
		// 0x70: PCIe (0x10) -> 0x90
		t0 = pci_abi.CAP_PCIE
		mem8[p0 + 0x70] = t0
		t0 = 0x90
		mem8[p0 + 0x71] = t0
		// 0x90: MSI-X (0x11) -> 0x00
		t0 = pci_abi.CAP_MSIX
		mem8[p0 + 0x90] = t0
		t0 = 0
		mem8[p0 + 0x91] = t0

		a0 = p0
		movi @a1, 4096
		a2 = pci_abi.CAP_MSIX
		invoke pci.find_capability
		if rv ~= 0x90 then
			a0 = 15
			invoke fail_exit
		end

		a0 = p0
		movi @a1, 4096
		a2 = pci_abi.CAP_PCIE
		invoke pci.find_capability
		if rv ~= 0x70 then
			a0 = 16
			invoke fail_exit
		end

		a0 = p0
		movi @a1, 4096
		a2 = pci_abi.CAP_SATA
		invoke pci.find_capability
		if rv ~= 0 then
			a0 = 17
			invoke fail_exit
		end

		// Standard cap cycle: 0x90 -> 0x50
		t0 = 0x50
		mem8[p0 + 0x91] = t0
		a0 = p0
		movi @a1, 4096
		a2 = pci_abi.CAP_SATA
		invoke pci.find_capability
		if rv ~= 0 then
			a0 = 18
			invoke fail_exit
		end

		// Extended capabilities: 0x100 AER -> 0x180 ReBAR -> 0x200 SR-IOV -> 0
		// Header = id | (ver << 16) | (next << 20)
		movi @t0, 0x18010001
		mem32[p0 + 0x100] = t0
		movi @t0, 0x20010015
		mem32[p0 + 0x180] = t0
		movi @t0, 0x00010010
		mem32[p0 + 0x200] = t0

		a0 = p0
		movi @a1, 4096
		a2 = pci_abi.EXT_CAP_REBAR
		invoke pci.find_ext_capability
		if rv ~= 0x180 then
			a0 = 19
			invoke fail_exit
		end

		a0 = p0
		movi @a1, 4096
		a2 = pci_abi.EXT_CAP_SRIOV
		invoke pci.find_ext_capability
		if rv ~= 0x200 then
			a0 = 20
			invoke fail_exit
		end

		a0 = p0
		movi @a1, 4096
		a2 = pci_abi.EXT_CAP_DOE
		invoke pci.find_ext_capability
		if rv ~= 0 then
			a0 = 21
			invoke fail_exit
		end

		// Extended cap cycle: 0x200 -> 0x100
		movi @t0, 0x10010010
		mem32[p0 + 0x200] = t0
		a0 = p0
		movi @a1, 4096
		a2 = pci_abi.EXT_CAP_DOE
		invoke pci.find_ext_capability
		if rv ~= 0 then
			a0 = 22
			invoke fail_exit
		end

		// ================================================================
		// 2. ACPI RSDP v2, XSDT, MADT, MCFG, DMAR, IORT
		// ================================================================
		// RSDP v2 (36B)
		addr.near @p0, bss_acpi_rsdp
		movi @t0, acpi.RSDP_SIGNATURE
		mem64[p0 + acpi.RsdpV2.signature] = t0
		t0 = 2
		mem8[p0 + acpi.RsdpV2.revision] = t0
		t0 = 36
		mem32[p0 + acpi.RsdpV2.length] = t0
		movi @t0, 0x12345678
		mem64[p0 + acpi.RsdpV2.xsdt_addr] = t0

		a0 = p0
		a1 = 20
		a2 = acpi.RsdpV1.checksum
		invoke patch_acpi_csum
		a0 = p0
		a1 = 36
		a2 = acpi.RsdpV2.ext_checksum
		invoke patch_acpi_csum

		addr.near @p1, bss_scratch
		a0 = p0
		a1 = 36
		a2 = p1
		invoke acpi.validate_rsdp
		if rv ~= 1 then
			a0 = 30
			invoke fail_exit
		end
		t0 = mem8[p1]
		if t0 ~= 2 then
			a0 = 31
			invoke fail_exit
		end

		// Corrupt extended checksum -> must fail
		t0 = mem8[p0 + acpi.RsdpV2.ext_checksum]
		t0 += 1
		mem8[p0 + acpi.RsdpV2.ext_checksum] = t0
		a0 = p0
		a1 = 36
		a2 = 0
		invoke acpi.validate_rsdp
		if rv ~= 0 then
			a0 = 32
			invoke fail_exit
		end

		// XSDT with 2 entries (36 + 16 = 52B)
		addr.near @p0, bss_acpi_tbl
		movi @t0, acpi.SIG_XSDT
		mem32[p0 + acpi.SdtHeader.signature] = t0
		t0 = 52
		mem32[p0 + acpi.SdtHeader.length] = t0
		movi @t0, 0x0000000100001000
		mem64[p0 + 36] = t0
		movi @t0, 0x0000000100002000
		mem64[p0 + 44] = t0
		a0 = p0
		a1 = 52
		a2 = acpi.SdtHeader.checksum
		invoke patch_acpi_csum

		a0 = p0
		a1 = 52
		invoke acpi.xsdt_entry_count
		if rv ~= 2 then
			a0 = 33
			invoke fail_exit
		end
		a0 = p0
		a1 = 52
		a2 = 1
		invoke acpi.xsdt_entry_addr
		movi @t0, 0x0000000100002000
		if rv ~= t0 then
			a0 = 34
			invoke fail_exit
		end
		// Out-of-bounds index
		a0 = p0
		a1 = 52
		a2 = 2
		invoke acpi.xsdt_entry_addr
		if rv ~= 0 then
			a0 = 35
			invoke fail_exit
		end

		// MADT: 44B header + LAPIC(8B) + IOAPIC(12B) + ISO(10B) = 74B
		movi @t0, acpi.SIG_MADT
		mem32[p0 + acpi.SdtHeader.signature] = t0
		t0 = 74
		mem32[p0 + acpi.SdtHeader.length] = t0
		// Entry 0 @44: LAPIC (type=0, len=8)
		t0 = acpi.MADT_LAPIC
		mem8[p0 + 44] = t0
		t0 = 8
		mem8[p0 + 45] = t0
		// Entry 1 @52: IOAPIC (type=1, len=12)
		t0 = acpi.MADT_IOAPIC
		mem8[p0 + 52] = t0
		t0 = 12
		mem8[p0 + 53] = t0
		// Entry 2 @64: ISO (type=2, len=10)
		t0 = acpi.MADT_ISO
		mem8[p0 + 64] = t0
		t0 = 10
		mem8[p0 + 65] = t0
		a0 = p0
		a1 = 74
		a2 = acpi.SdtHeader.checksum
		invoke patch_acpi_csum

		a0 = p0
		a1 = 74
		movi @a2, acpi.SIG_MADT
		invoke acpi.validate_sdt
		if rv ~= 1 then
			a0 = 36
			invoke fail_exit
		end

		addr.near @p1, bss_acpi_view
		a0 = p0
		a1 = 74
		a2 = 0
		a3 = p1
		invoke acpi.madt_next_entry
		if rv ~= 1 then
			a0 = 37
			invoke fail_exit
		end
		t0 = mem16[p1 + acpi.EntryView.entry_type]
		if t0 ~= acpi.MADT_LAPIC then
			a0 = 38
			invoke fail_exit
		end
		a2 = mem32[p1 + acpi.EntryView.next_offset]
		a0 = p0
		a1 = 74
		a3 = p1
		invoke acpi.madt_next_entry
		if rv ~= 1 then
			a0 = 39
			invoke fail_exit
		end
		t0 = mem16[p1 + acpi.EntryView.entry_type]
		if t0 ~= acpi.MADT_IOAPIC then
			a0 = 40
			invoke fail_exit
		end
		a2 = mem32[p1 + acpi.EntryView.next_offset]
		a0 = p0
		a1 = 74
		a3 = p1
		invoke acpi.madt_next_entry
		if rv ~= 1 then
			a0 = 41
			invoke fail_exit
		end
		t0 = mem16[p1 + acpi.EntryView.entry_type]
		if t0 ~= acpi.MADT_ISO then
			a0 = 42
			invoke fail_exit
		end
		a2 = mem32[p1 + acpi.EntryView.next_offset]
		a0 = p0
		a1 = 74
		a3 = p1
		invoke acpi.madt_next_entry
		if rv ~= 0 then
			a0 = 43
			invoke fail_exit
		end

		// MCFG: 44B + 2 * 16B = 76B
		movi @t0, acpi.SIG_MCFG
		mem32[p0 + acpi.SdtHeader.signature] = t0
		t0 = 76
		mem32[p0 + acpi.SdtHeader.length] = t0
		movi @t0, 0xe0000000
		mem64[p0 + 44] = t0
		movi @t0, 0xf0000000
		mem64[p0 + 60] = t0
		a0 = p0
		a1 = 76
		a2 = acpi.SdtHeader.checksum
		invoke patch_acpi_csum

		a0 = p0
		a1 = 76
		invoke acpi.mcfg_entry_count
		if rv ~= 2 then
			a0 = 44
			invoke fail_exit
		end
		a0 = p0
		a1 = 76
		a2 = 1
		invoke acpi.mcfg_entry_at
		if rv == 0 then
			a0 = 45
			invoke fail_exit
		end
		t0 = mem64[rv + acpi.McfgEntry.base_addr]
		movi @t1, 0xf0000000
		if t0 ~= t1 then
			a0 = 46
			invoke fail_exit
		end

		// DMAR: 48B + DRHD(16B) + RMRR(24B) = 88B
		movi @t0, acpi.SIG_DMAR
		mem32[p0 + acpi.SdtHeader.signature] = t0
		t0 = 88
		mem32[p0 + acpi.SdtHeader.length] = t0
		t0 = acpi.DMAR_DRHD
		mem16[p0 + 48] = t0
		t0 = 16
		mem16[p0 + 50] = t0
		t0 = acpi.DMAR_RMRR
		mem16[p0 + 64] = t0
		t0 = 24
		mem16[p0 + 66] = t0
		a0 = p0
		a1 = 88
		a2 = acpi.SdtHeader.checksum
		invoke patch_acpi_csum

		a0 = p0
		a1 = 88
		movi @a2, acpi.SIG_DMAR
		invoke acpi.validate_sdt
		if rv ~= 1 then
			a0 = 47
			invoke fail_exit
		end
		a0 = p0
		a1 = 88
		a2 = 0
		a3 = p1
		invoke acpi.dmar_next_entry
		if rv ~= 1 then
			a0 = 48
			invoke fail_exit
		end
		a2 = mem32[p1 + acpi.EntryView.next_offset]
		a0 = p0
		a1 = 88
		a3 = p1
		invoke acpi.dmar_next_entry
		if rv ~= 1 then
			a0 = 49
			invoke fail_exit
		end
		t0 = mem16[p1 + acpi.EntryView.entry_type]
		if t0 ~= acpi.DMAR_RMRR then
			a0 = 50
			invoke fail_exit
		end

		// IORT: 48B + ITS_GROUP(24B) + SMMU_V3(32B) = 104B
		movi @t0, acpi.SIG_IORT
		mem32[p0 + acpi.SdtHeader.signature] = t0
		t0 = 104
		mem32[p0 + acpi.SdtHeader.length] = t0
		t0 = 2
		mem32[p0 + acpi.IortHeader.node_count] = t0
		t0 = 48
		mem32[p0 + acpi.IortHeader.node_offset] = t0
		t0 = acpi.IORT_ITS_GROUP
		mem8[p0 + 48] = t0
		t0 = 24
		mem16[p0 + 49] = t0
		t0 = acpi.IORT_SMMU_V3
		mem8[p0 + 72] = t0
		t0 = 32
		mem16[p0 + 73] = t0
		a0 = p0
		a1 = 104
		a2 = acpi.SdtHeader.checksum
		invoke patch_acpi_csum

		a0 = p0
		a1 = 104
		a2 = 0
		a3 = p1
		invoke acpi.iort_next_node
		if rv ~= 1 then
			a0 = 51
			invoke fail_exit
		end
		a2 = mem32[p1 + acpi.EntryView.next_offset]
		a0 = p0
		a1 = 104
		a3 = p1
		invoke acpi.iort_next_node
		if rv ~= 1 then
			a0 = 52
			invoke fail_exit
		end
		t0 = mem16[p1 + acpi.EntryView.entry_type]
		if t0 ~= acpi.IORT_SMMU_V3 then
			a0 = 53
			invoke fail_exit
		end

		// ================================================================
		// 3. FDT / DTB v17 Header, MemRsv & Token Walking
		// ================================================================
		addr.near @p0, v_dtb
		addr.near @p1, bss_fdt_info
		addr.near @p2, bss_fdt_tok

		// Reject truncated buffer
		a0 = p0
		a1 = 32
		a2 = p1
		invoke fdt.parse_header
		if rv ~= 0 then
			a0 = 60
			invoke fail_exit
		end

		// Valid header
		a0 = p0
		a1 = 224
		a2 = p1
		invoke fdt.parse_header
		if rv ~= 1 then
			a0 = 61
			invoke fail_exit
		end
		t0 = mem32[p1 + fdt.Info.totalsize]
		if t0 ~= 224 then
			a0 = 62
			invoke fail_exit
		end

		// mem_rsvmap entry 0 & terminator at 1
		addr.near @p3, bss_scratch
		a0 = p0
		a1 = p1
		a2 = 0
		a3 = p3
		invoke fdt.read_mem_rsv
		if rv ~= 1 then
			a0 = 63
			invoke fail_exit
		end
		t0 = mem64[p3 + fdt.ReserveEntry.address]
		movi @t1, 0x80000000
		if t0 ~= t1 then
			a0 = 64
			invoke fail_exit
		end
		t0 = mem64[p3 + fdt.ReserveEntry.size]
		movi @t1, 0x00200000
		if t0 ~= t1 then
			a0 = 65
			invoke fail_exit
		end
		a0 = p0
		a1 = p1
		a2 = 1
		a3 = p3
		invoke fdt.read_mem_rsv
		if rv ~= 0 then
			a0 = 66
			invoke fail_exit
		end

		// Walk tokens: BEGIN_NODE("") -> PROP(#address-cells=2) -> PROP(compatible) ->
		// BEGIN_NODE(mem@40000000) -> PROP(reg=0x40000000) -> (NOP skipped) -> END_NODE -> END_NODE -> END
		a0 = p0
		a1 = p1
		a2 = 0
		a3 = 0
		a4 = p2
		invoke fdt.next_token
		if rv ~= 1 then
			a0 = 67
			invoke fail_exit
		end
		t0 = mem32[p2 + fdt.Token.kind]
		if t0 ~= fdt.TOKEN_BEGIN_NODE then
			a0 = 68
			invoke fail_exit
		end

		// PROP #address-cells
		a2 = mem32[p2 + fdt.Token.next_off]
		a3 = mem32[p2 + fdt.Token.depth]
		a0 = p0
		a1 = p1
		a4 = p2
		invoke fdt.next_token
		if rv ~= 1 then
			a0 = 69
			invoke fail_exit
		end
		a0 = mem64[p2 + fdt.Token.data_ptr]
		invoke fdt.read_be32
		if rv ~= 2 then
			a0 = 70
			invoke fail_exit
		end

		// PROP compatible
		a2 = mem32[p2 + fdt.Token.next_off]
		a3 = mem32[p2 + fdt.Token.depth]
		a0 = p0
		a1 = p1
		a4 = p2
		invoke fdt.next_token
		if rv ~= 1 then
			a0 = 71
			invoke fail_exit
		end
		t0 = mem32[p2 + fdt.Token.data_len]
		if t0 ~= 14 then
			a0 = 72
			invoke fail_exit
		end

		// BEGIN_NODE mem@40000000
		a2 = mem32[p2 + fdt.Token.next_off]
		a3 = mem32[p2 + fdt.Token.depth]
		a0 = p0
		a1 = p1
		a4 = p2
		invoke fdt.next_token
		if rv ~= 1 then
			a0 = 73
			invoke fail_exit
		end
		t0 = mem32[p2 + fdt.Token.depth]
		if t0 ~= 2 then
			a0 = 74
			invoke fail_exit
		end

		// PROP reg (8B big-endian 0x40000000)
		a2 = mem32[p2 + fdt.Token.next_off]
		a3 = mem32[p2 + fdt.Token.depth]
		a0 = p0
		a1 = p1
		a4 = p2
		invoke fdt.next_token
		if rv ~= 1 then
			a0 = 75
			invoke fail_exit
		end
		a0 = mem64[p2 + fdt.Token.data_ptr]
		invoke fdt.read_be64
		movi @t0, 0x40000000
		if rv ~= t0 then
			a0 = 76
			invoke fail_exit
		end

		// END_NODE (skips NOP automatically)
		a2 = mem32[p2 + fdt.Token.next_off]
		a3 = mem32[p2 + fdt.Token.depth]
		a0 = p0
		a1 = p1
		a4 = p2
		invoke fdt.next_token
		if rv ~= 1 then
			a0 = 77
			invoke fail_exit
		end
		t0 = mem32[p2 + fdt.Token.kind]
		if t0 ~= fdt.TOKEN_END_NODE then
			a0 = 78
			invoke fail_exit
		end

		// END_NODE (root)
		a2 = mem32[p2 + fdt.Token.next_off]
		a3 = mem32[p2 + fdt.Token.depth]
		a0 = p0
		a1 = p1
		a4 = p2
		invoke fdt.next_token
		if rv ~= 1 then
			a0 = 79
			invoke fail_exit
		end

		// END -> returns 0
		a2 = mem32[p2 + fdt.Token.next_off]
		a3 = mem32[p2 + fdt.Token.depth]
		a0 = p0
		a1 = p1
		a4 = p2
		invoke fdt.next_token
		if rv ~= 0 then
			a0 = 80
			invoke fail_exit
		end

		// Bad magic DTB rejected
		addr.near @p0, bss_scratch
		movi @t0, 0xdeadbeef
		mem32[p0] = t0
		a0 = p0
		a1 = 64
		a2 = p1
		invoke fdt.parse_header
		if rv ~= 0 then
			a0 = 81
			invoke fail_exit
		end

		// ================================================================
		// 4. VirtIO Split Virtqueue Ring Manager
		// ================================================================
		addr.near @p0, bss_vq
		addr.near @p1, bss_vq_desc
		addr.near @p2, bss_vq_avail
		addr.near @p3, bss_vq_used

		// Reject non-power-of-two queue_size = 3
		a0 = p0
		a1 = p1
		a2 = p2
		a3 = p3
		a4 = 3
		invoke virtio.queue_init
		if rv ~= 0 then
			a0 = 90
			invoke fail_exit
		end

		// Init queue_size = 4
		a0 = p0
		a1 = p1
		a2 = p2
		a3 = p3
		a4 = 4
		invoke virtio.queue_init
		if rv ~= 1 then
			a0 = 91
			invoke fail_exit
		end

		// Allocate all 4 descriptors, 5th fails with -1
		a0 = p0
		invoke virtio.alloc_desc
		if rv ~= 0 then
			a0 = 92
			invoke fail_exit
		end
		a0 = p0
		invoke virtio.alloc_desc
		if rv ~= 1 then
			a0 = 93
			invoke fail_exit
		end
		a0 = p0
		invoke virtio.alloc_desc
		if rv ~= 2 then
			a0 = 94
			invoke fail_exit
		end
		a0 = p0
		invoke virtio.alloc_desc
		if rv ~= 3 then
			a0 = 95
			invoke fail_exit
		end
		a0 = p0
		invoke virtio.alloc_desc
		t0 = -1
		if rv ~= t0 then
			a0 = 96
			invoke fail_exit
		end

		// Hydrogen reproducer: with ALL 4 descriptors allocated (num_free == 0),
		// 2-node cycle 0 -> 1 -> 0 and self-loop 2 -> 2 must fail with 0 and leave
		// num_free == 0 and desc[0].flags / desc[2].flags completely untouched!
		t0 = virtio.DESC_F_NEXT
		mem16[p1 + 0 + virtio.VirtqDesc.flags] = t0
		t0 = 1
		mem16[p1 + 0 + virtio.VirtqDesc.next] = t0
		t0 = virtio.DESC_F_NEXT
		mem16[p1 + 16 + virtio.VirtqDesc.flags] = t0
		t0 = 0
		mem16[p1 + 16 + virtio.VirtqDesc.next] = t0
		// Self-loop: 2 -> 2
		t0 = virtio.DESC_F_NEXT
		mem16[p1 + 32 + virtio.VirtqDesc.flags] = t0
		t0 = 2
		mem16[p1 + 32 + virtio.VirtqDesc.next] = t0

		a0 = p0
		a1 = 0
		invoke virtio.free_desc
		if rv ~= 0 then
			a0 = 97
			invoke fail_exit
		end
		t0 = mem16[p0 + virtio.SplitQueue.num_free]
		if t0 ~= 0 then
			a0 = 98
			invoke fail_exit
		end
		t0 = mem16[p1 + 0 + virtio.VirtqDesc.flags]
		if t0 ~= virtio.DESC_F_NEXT then
			a0 = 99
			invoke fail_exit
		end

		a0 = p0
		a1 = 2
		invoke virtio.free_desc
		if rv ~= 0 then
			a0 = 100
			invoke fail_exit
		end
		t0 = mem16[p0 + virtio.SplitQueue.num_free]
		if t0 ~= 0 then
			a0 = 101
			invoke fail_exit
		end
		t0 = mem16[p1 + 32 + virtio.VirtqDesc.flags]
		if t0 ~= virtio.DESC_F_NEXT then
			a0 = 102
			invoke fail_exit
		end

		// Break cycle on desc 1 -> now 0 -> 1 is valid acyclic chain; free_desc(0) frees both
		t0 = 0
		mem16[p1 + 16 + virtio.VirtqDesc.flags] = t0
		a0 = p0
		a1 = 0
		invoke virtio.free_desc
		if rv ~= 1 then
			a0 = 103
			invoke fail_exit
		end
		t0 = mem16[p0 + virtio.SplitQueue.num_free]
		if t0 ~= 2 then
			a0 = 104
			invoke fail_exit
		end

		// Re-init & test avail/used ring wraparound (6 submissions on 4-slot ring)
		a0 = p0
		a1 = p1
		a2 = p2
		a3 = p3
		a4 = 4
		invoke virtio.queue_init
		if rv ~= 1 then
			a0 = 100
			invoke fail_exit
		end

		// Submit 6 times (wraps avail ring)
		a5 = 0
		while a5 <u 6 do
			a0 = p0
			a1 = a5
			a1 &= 3
			invoke virtio.submit_chain
			if rv ~= 1 then
				a0 = 101
				invoke fail_exit
			end
			a5 += 1
		end
		t0 = mem16[p2 + virtio.VirtqAvailHeader.idx]
		if t0 ~= 6 then
			a0 = 102
			invoke fail_exit
		end

		// Simulate device writing 2 used completions at slots 0 and 1 (idx=2)
		t0 = 2
		mem32[p3 + 4] = t0
		t0 = 512
		mem32[p3 + 8] = t0
		t0 = 3
		mem32[p3 + 12] = t0
		t0 = 1024
		mem32[p3 + 16] = t0
		t0 = 2
		mem16[p3 + virtio.VirtqUsedHeader.idx] = t0

		addr.near @p1, bss_scratch
		a0 = p0
		a1 = p1
		invoke virtio.poll_used
		if rv ~= 1 then
			a0 = 103
			invoke fail_exit
		end
		t0 = mem32[p1 + virtio.VirtqUsedElem.id]
		if t0 ~= 2 then
			a0 = 104
			invoke fail_exit
		end
		a0 = p0
		a1 = p1
		invoke virtio.poll_used
		if rv ~= 1 then
			a0 = 105
			invoke fail_exit
		end
		t0 = mem32[p1 + virtio.VirtqUsedElem.len]
		if t0 ~= 1024 then
			a0 = 106
			invoke fail_exit
		end
		a0 = p0
		a1 = p1
		invoke virtio.poll_used
		if rv ~= 0 then
			a0 = 107
			invoke fail_exit
		end

		// ================================================================
		// 5. GPT Protective MBR + Header/Entries IEEE CRC32 Round-Trip
		// ================================================================
		addr.near @p0, bss_mbr
		// total_sectors <= 1 must set lba_count = 0 (not 0xffffffff)
		a0 = p0
		a1 = 512
		a2 = 1
		invoke gpt.build_protective_mbr
		if rv ~= 1 then
			a0 = 108
			invoke fail_exit
		end
		t1 = p0
		t1 += gpt.MBR_PART_OFFSET
		t0 = mem32[t1 + gpt.MbrPartition.lba_count]
		if t0 ~= 0 then
			a0 = 109
			invoke fail_exit
		end

		a0 = p0
		a1 = 512
		a2 = 2048
		invoke gpt.build_protective_mbr
		if rv ~= 1 then
			a0 = 110
			invoke fail_exit
		end
		a0 = p0
		a1 = 512
		invoke gpt.is_protective_mbr
		if rv ~= 1 then
			a0 = 111
			invoke fail_exit
		end
		// Corrupt MBR sig
		t0 = 0
		mem16[p0 + gpt.MBR_SIG_OFFSET] = t0
		a0 = p0
		a1 = 512
		invoke gpt.is_protective_mbr
		if rv ~= 0 then
			a0 = 112
			invoke fail_exit
		end

		// Build GPT Header + 4 Entries (512B)
		addr.near @p0, bss_gpt_hdr
		addr.near @p1, bss_gpt_entries
		movi @t0, gpt.SIGNATURE
		mem64[p0 + gpt.Header.signature] = t0
		movi @t0, gpt.REVISION_1_0
		mem32[p0 + gpt.Header.revision] = t0
		t0 = gpt.HEADER_SIZE
		mem32[p0 + gpt.Header.header_size] = t0
		t0 = 1
		mem64[p0 + gpt.Header.current_lba] = t0
		t0 = 2047
		mem64[p0 + gpt.Header.backup_lba] = t0
		t0 = 34
		mem64[p0 + gpt.Header.first_usable_lba] = t0
		t0 = 2014
		mem64[p0 + gpt.Header.last_usable_lba] = t0
		t0 = 2
		mem64[p0 + gpt.Header.entries_lba] = t0
		t0 = 4
		mem32[p0 + gpt.Header.num_entries] = t0
		t0 = gpt.ENTRY_SIZE
		mem32[p0 + gpt.Header.entry_size] = t0

		// Mark entry 0 as used (non-zero type_guid)
		movi @t0, 0x11d2f81fc12a7328
		mem64[p1 + gpt.Entry.type_guid] = t0
		t0 = 34
		mem64[p1 + gpt.Entry.first_lba] = t0
		t0 = 1024
		mem64[p1 + gpt.Entry.last_lba] = t0

		a0 = p0
		a1 = 92
		a2 = p1
		a3 = 512
		invoke gpt.finalize_header
		if rv ~= 1 then
			a0 = 113
			invoke fail_exit
		end
		a0 = p0
		a1 = 92
		a2 = p1
		a3 = 512
		invoke gpt.validate_header
		if rv ~= 1 then
			a0 = 114
			invoke fail_exit
		end
		a0 = p1
		invoke gpt.entry_is_used
		if rv ~= 1 then
			a0 = 115
			invoke fail_exit
		end
		a0 = p1
		a0 += gpt.ENTRY_SIZE
		invoke gpt.entry_is_used
		if rv ~= 0 then
			a0 = 116
			invoke fail_exit
		end

		// Corrupt 1 byte in GPT header -> must fail
		t0 = mem8[p0 + gpt.Header.disk_guid]
		t0 ~= 0xff
		mem8[p0 + gpt.Header.disk_guid] = t0
		a0 = p0
		a1 = 92
		a2 = p1
		a3 = 512
		invoke gpt.validate_header
		if rv ~= 0 then
			a0 = 117
			invoke fail_exit
		end
		// Restore header, corrupt 1 byte in entries -> must fail
		t0 = mem8[p0 + gpt.Header.disk_guid]
		t0 ~= 0xff
		mem8[p0 + gpt.Header.disk_guid] = t0
		t0 = mem8[p1 + 16]
		t0 ~= 1
		mem8[p1 + 16] = t0
		a0 = p0
		a1 = 92
		a2 = p1
		a3 = 512
		invoke gpt.validate_header
		if rv ~= 0 then
			a0 = 118
			invoke fail_exit
		end

		// ================================================================
		// 6. NVMe SQE/CQE & Multi-Page PRP List Builder
		// ================================================================
		addr.near @p0, bss_nvme_sqe
		addr.near @p1, bss_nvme_prp

		// 5-page transfer (20480 bytes) -> 4 PRP list entries
		a0 = p0
		movi @a1, 0x100000
		movi @a2, 20480
		a3 = p1
		movi @a4, 0x200000
		movi @a5, 4096
		invoke nvme.build_prp_list
		if rv ~= 4 then
			a0 = 120
			invoke fail_exit
		end
		t0 = mem64[p0 + nvme.Sqe.prp1]
		movi @t1, 0x100000
		if t0 ~= t1 then
			a0 = 121
			invoke fail_exit
		end
		t0 = mem64[p0 + nvme.Sqe.prp2]
		movi @t1, 0x200000
		if t0 ~= t1 then
			a0 = 122
			invoke fail_exit
		end
		t0 = mem64[p1 + 24]
		movi @t1, 0x104000
		if t0 ~= t1 then
			a0 = 123
			invoke fail_exit
		end

		// Invalid non-power-of-two page size -> -1
		a0 = p0
		movi @a1, 0x100000
		a2 = 512
		a3 = p1
		movi @a4, 0x200000
		movi @a5, 3000
		invoke nvme.build_prp_list
		t0 = -1
		if rv ~= t0 then
			a0 = 124
			invoke fail_exit
		end

		// Doorbell offset: qid=2, is_cq=1, dstrd=0 -> 0x1000 + (5 * 4) = 0x1014
		a0 = 2
		a1 = 1
		a2 = 0
		invoke nvme.doorbell_offset
		movi @t0, 0x1014
		if rv ~= t0 then
			a0 = 125
			invoke fail_exit
		end
		// Only bit 0 of a dirty bool is meaningful.
		a0 = 2
		movi @a1, 0x100000002
		a2 = 0
		invoke nvme.doorbell_offset
		movi @t0, 0x1010
		if rv ~= t0 then
			a0 = 128
			invoke fail_exit
		end

		// CQE phase & status code
		addr.near @p2, bss_scratch
		t0 = 0x0015 // phase=1, status_code=0x0a
		mem16[p2 + nvme.Cqe.status] = t0
		a0 = p2
		invoke nvme.cqe_phase
		if rv ~= 1 then
			a0 = 126
			invoke fail_exit
		end
		a0 = p2
		invoke nvme.cqe_status_code
		if rv ~= 0x0a then
			a0 = 127
			invoke fail_exit
		end

		// All checks passed!
		a0 = 0
		sys_trap lsys.SYS_EXIT_GROUP
	end

emit crc32.rodata
emit crc32.text
emit pci.text
emit acpi.text
emit fdt.text
emit virtio.text
emit gpt.text
emit nvme.text
align 4096
text_end:

region bss, nobits
bss_pci_cfg:
	reserve u8[4096]
bss_acpi_rsdp:
	reserve u8[64]
bss_acpi_tbl:
	reserve u8[256]
bss_acpi_view:
	reserve u8[32]
bss_fdt_info:
	reserve u8[64]
bss_fdt_tok:
	reserve u8[64]
bss_vq:
	reserve u8[64]
bss_vq_desc:
	reserve u8[128]
bss_vq_avail:
	reserve u8[64]
bss_vq_used:
	reserve u8[64]
bss_mbr:
	reserve u8[512]
bss_gpt_hdr:
	reserve u8[128]
bss_gpt_entries:
	reserve u8[512]
bss_nvme_sqe:
	reserve u8[64]
bss_nvme_prp:
	reserve u8[128]
bss_scratch:
	reserve u8[128]
end

emit bss
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
if [ "$X64_CAN_RUN" -eq 1 ]; then
	run_x64 "$TMP/test_x64"
	echo "PASS: sysv_x64 runtime hardware/firmware/storage test suite!"
else
	echo "SKIP: sysv_x64 execution unavailable on this host"
fi

"$SAPPHIRE" build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if [ "$A64_CAN_RUN" -eq 1 ]; then
	run_a64 "$TMP/test_a64"
	echo "PASS: aapcs64 runtime hardware/firmware/storage test suite!"
else
	echo "SKIP: aapcs64 execution unavailable on this host"
fi

echo "ALL std/hw + std/abi/{pci,uefi} + std/storage/gpt + std/arch CHECKS PASSED!"
