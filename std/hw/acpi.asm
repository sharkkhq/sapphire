// std/hw/acpi.asm — Layer 1: Checksum-Verified, Bounds-Checked ACPI Table Definitions & Walkers
// Dependencies: none (genuinely freestanding, 0 bytes on import, pin-safe)
// Covers: RSDP v1/v2, RSDT, XSDT, MADT, MCFG, HPET, FADT, SPCR, DMAR, IVRS, IORT, BGRT, SRAT, GAS
// Regions: text

module_version 1, 0, 0

// ---- Table Signatures (little-endian) ----
RSDP_SIGNATURE = 0x2052545020445352 // "RSD PTR "
SIG_RSDT       = 0x54445352 // "RSDT"
SIG_XSDT       = 0x54445358 // "XSDT"
SIG_MADT       = 0x43495041 // "APIC"
SIG_MCFG       = 0x4746434d // "MCFG"
SIG_HPET       = 0x54455048 // "HPET"
SIG_FADT       = 0x50434146 // "FACP"
SIG_SPCR       = 0x52435053 // "SPCR"
SIG_DMAR       = 0x52414d44 // "DMAR"
SIG_IVRS       = 0x53525649 // "IVRS"
SIG_IORT       = 0x54524f49 // "IORT"
SIG_BGRT       = 0x54524742 // "BGRT"
SIG_SRAT       = 0x54415253 // "SRAT"
SIG_GTDT       = 0x54445447 // "GTDT"
SIG_PPTT       = 0x54545050 // "PPTT"

// ---- Generic Address Structure (GAS) Address Spaces ----
GAS_SYSTEM_MEM = 0 // advise:ignore enum-opportunity
GAS_SYSTEM_IO  = 1
GAS_PCI_CFG    = 2
GAS_EC         = 3
GAS_SMBUS      = 4
GAS_FFH        = 0x7f

// ---- MADT Subtable Types ----
MADT_LAPIC               = 0 // advise:ignore enum-opportunity
MADT_IOAPIC              = 1
MADT_ISO                 = 2
MADT_NMI_SRC             = 3
MADT_LAPIC_NMI           = 4
MADT_LAPIC_ADDR_OVERRIDE = 5
MADT_X2APIC              = 9
MADT_GICC                = 11 // advise:ignore enum-opportunity
MADT_GICD                = 12
MADT_GIC_MSI_FRAME       = 13
MADT_GICR                = 14
MADT_GIC_ITS             = 15

// ---- DMAR Remapping Structure Types ----
DMAR_DRHD = 0 // advise:ignore enum-opportunity
DMAR_RMRR = 1
DMAR_ATSR = 2
DMAR_RHSA = 3
DMAR_ANDD = 4
DMAR_SATC = 5

// ---- IORT Node Types ----
IORT_ITS_GROUP       = 0 // advise:ignore enum-opportunity
IORT_NAMED_COMPONENT = 1
IORT_ROOT_COMPLEX    = 2
IORT_SMMU_V1_V2      = 3
IORT_SMMU_V3         = 4
IORT_PMCG            = 5
IORT_RMR             = 6

// ---- SRAT Subtable Types ----
SRAT_LAPIC_AFFINITY  = 0 // advise:ignore enum-opportunity
SRAT_MEM_AFFINITY    = 1
SRAT_X2APIC_AFFINITY = 2
SRAT_GICC_AFFINITY   = 3

// ---- Wire-Packed ACPI Structures ----
struct Gas
	space_id:    u8
	bit_width:   u8
	bit_offset:  u8
	access_size: u8
	address:     u64
end
assert Gas.SIZE == 12

struct RsdpV1
	signature: u64
	checksum:  u8
	oem_id:    u8[6]
	revision:  u8
	rsdt_addr: u32
end
assert RsdpV1.SIZE == 20

struct RsdpV2
	signature:    u64
	checksum:     u8
	oem_id:       u8[6]
	revision:     u8
	rsdt_addr:    u32
	length:       u32
	xsdt_addr:    u64
	ext_checksum: u8
	reserved:     u8[3]
end
assert RsdpV2.SIZE == 36

struct SdtHeader
	signature:        u32
	length:           u32
	revision:         u8
	checksum:         u8
	oem_id:           u8[6]
	oem_table_id:     u64
	oem_revision:     u32
	creator_id:       u32
	creator_revision: u32
end
assert SdtHeader.SIZE == 36

struct MadtHeader
	sdt:        u8[36]
	lapic_addr: u32
	flags:      u32
end
assert MadtHeader.SIZE == 44

struct MadtEntryHeader
	entry_type: u8
	length:     u8
end
assert MadtEntryHeader.SIZE == 2

struct MadtLapic
	entry_type: u8
	length:     u8
	acpi_uid:   u8
	apic_id:    u8
	flags:      u32
end
assert MadtLapic.SIZE == 8

struct MadtIoapic
	entry_type: u8
	length:     u8
	ioapic_id:  u8
	reserved:   u8
	ioapic_addr: u32
	gsi_base:   u32
end
assert MadtIoapic.SIZE == 12

struct MadtIso
	entry_type: u8
	length:     u8
	bus:        u8
	source:     u8
	gsi:        u32
	flags:      u16
end
assert MadtIso.SIZE == 10

struct MadtGicc
	entry_type:          u8
	length:              u8
	reserved0:           u16
	cpu_iface_num:       u32
	acpi_uid:            u32
	flags:               u32
	parking_ver:         u32
	perf_gsiv:           u32
	parked_addr:         u64
	base_addr:           u64
	gicv_addr:           u64
	gich_addr:           u64
	vgic_maint_gsiv:     u32
	gicr_base_addr:      u64
	mpidr:               u64
	power_eff_class:     u8
	reserved1:           u8
	spe_overflow_irq:    u16
end
assert MadtGicc.SIZE == 80

struct MadtGicd
	entry_type:  u8
	length:      u8
	reserved0:   u16
	gic_id:      u32
	base_addr:   u64
	sys_vec_base: u32
	gic_version: u8
	reserved1:   u8[3]
end
assert MadtGicd.SIZE == 24

struct McfgHeader
	sdt:      u8[36]
	reserved: u64
end
assert McfgHeader.SIZE == 44

struct McfgEntry
	base_addr:     u64
	segment_group: u16
	start_bus:     u8
	end_bus:       u8
	reserved:      u32
end
assert McfgEntry.SIZE == 16

struct HpetTable
	sdt:             u8[36]
	event_timer_id:  u32
	base_address:    u8[12]
	hpet_number:     u8
	min_clock_tick:  u16
	page_protection: u8
end
assert HpetTable.SIZE == 56

struct FadtHeader
	sdt:               u8[36]
	firmware_ctrl:     u32
	dsdt:              u32
	reserved0:         u8
	preferred_pm:      u8
	sci_int:           u16
	smi_cmd:           u32
	acpi_enable:       u8
	acpi_disable:      u8
	s4bios_req:        u8
	pstate_cnt:        u8
	pm1a_evt_blk:      u32
	pm1b_evt_blk:      u32
	pm1a_cnt_blk:      u32
	pm1b_cnt_blk:      u32
	pm2_cnt_blk:       u32
	pm_tmr_blk:        u32
	gpe0_blk:          u32
	gpe1_blk:          u32
	pm1_evt_len:       u8
	pm1_cnt_len:       u8
	pm2_cnt_len:       u8
	pm_tmr_len:        u8
	gpe0_blk_len:      u8
	gpe1_blk_len:      u8
	gpe1_base:         u8
	cst_cnt:           u8
	p_lvl2_lat:        u16
	p_lvl3_lat:        u16
	flush_size:        u16
	flush_stride:      u16
	duty_offset:       u8
	duty_width:        u8
	day_alrm:          u8
	mon_alrm:          u8
	century:           u8
	iapc_boot_arch:    u16
	reserved1:         u8
	flags:             u32
	reset_reg:         u8[12]
	reset_value:       u8
	arm_boot_arch:     u16
	fadt_minor_ver:    u8
	x_firmware_ctrl:   u64
	x_dsdt:            u64
end
assert FadtHeader.SIZE == 148

struct SpcrTable
	sdt:             u8[36]
	interface_type:  u8
	reserved0:       u8[3]
	base_address:    u8[12]
	interrupt_type:  u8
	irq:             u8
	gsiv:            u32
	baud_rate:       u8
	parity:          u8
	stop_bits:       u8
	flow_control:    u8
	terminal_type:   u8
	language:        u8
	pci_device_id:   u16
	pci_vendor_id:   u16
	pci_bus:         u8
	pci_device:      u8
	pci_function:    u8
	pci_flags:       u32
	pci_segment:     u8
	uart_clock_freq: u32
end
assert SpcrTable.SIZE == 80

struct DmarHeader
	sdt:        u8[36]
	host_width: u8
	flags:      u8
	reserved:   u8[10]
end
assert DmarHeader.SIZE == 48

struct DmarEntryHeader
	entry_type: u16
	length:     u16
end
assert DmarEntryHeader.SIZE == 4

struct IvrsHeader
	sdt:      u8[36]
	iv_info:  u32
	reserved: u64
end
assert IvrsHeader.SIZE == 48

struct IortHeader
	sdt:         u8[36]
	node_count:  u32
	node_offset: u32
	reserved:    u32
end
assert IortHeader.SIZE == 48

struct IortNodeHeader
	node_type:      u8
	length:         u16
	revision:       u8
	identifier:     u32
	mapping_count:  u32
	mapping_offset: u32
end
assert IortNodeHeader.SIZE == 16

struct BgrtTable
	sdt:        u8[36]
	version:    u16
	status:     u8
	image_type: u8
	image_addr: u64
	offset_x:   u32
	offset_y:   u32
end
assert BgrtTable.SIZE == 56

struct SratHeader
	sdt:       u8[36]
	reserved0: u32
	reserved1: u64
end
assert SratHeader.SIZE == 48

struct EntryView, layout=c
	entry_addr:  u64
	entry_type:  u16
	length:      u16
	next_offset: u32
end
assert EntryView.SIZE == 16

// hydro: function checksum_valid(table: *const u8, len: usize): bool
contract checksum_valid
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function validate_rsdp(table: *const u8, len: usize, out_rev: *u8): bool
contract validate_rsdp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function validate_sdt(table: *const u8, buf_len: usize, expected_sig: u32): bool
contract validate_sdt
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function xsdt_entry_count(xsdt: *const u8, buf_len: usize): usize
contract xsdt_entry_count
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function xsdt_entry_addr(xsdt: *const u8, buf_len: usize, index: usize): u64
contract xsdt_entry_addr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function rsdt_entry_count(rsdt: *const u8, buf_len: usize): usize
contract rsdt_entry_count
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function rsdt_entry_addr(rsdt: *const u8, buf_len: usize, index: usize): u64
contract rsdt_entry_addr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function madt_next_entry(madt: *const u8, buf_len: usize, offset: u32, out: *EntryView): bool
contract madt_next_entry
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function mcfg_entry_count(mcfg: *const u8, buf_len: usize): usize
contract mcfg_entry_count
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function mcfg_entry_at(mcfg: *const u8, buf_len: usize, index: usize): u64
contract mcfg_entry_at
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function dmar_next_entry(dmar: *const u8, buf_len: usize, offset: u32, out: *EntryView): bool
contract dmar_next_entry
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function iort_next_node(iort: *const u8, buf_len: usize, offset: u32, out: *EntryView): bool
contract iort_next_node
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

checksum_valid:
	do
		let table @ abi.arg0, len @ abi.arg1
		let sum @ abi.t0, b @ abi.t1, out @ abi.ret0

		if table == 0 then
			out = 0
			ret
		end
		if len == 0 then
			out = 0
			ret
		end
		sum = 0
		repeat
			b = mem8[table]
			sum += b
			table += 1
			len -= 1
		until len == 0
		sum &= 0xff
		if sum == 0 then
			out = 1
		else
			out = 0
		end
		ret
	end

validate_rsdp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let tmp @ abi.t0, tmp2 @ abi.t1, out @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let p_tbl @ abi.s0, p_len @ abi.s1, p_rev @ abi.s2

			if a0 == 0 then
				out = 0
				goto .done
			end
			if a1 <u RsdpV1.SIZE then
				out = 0
				goto .done
			end
			p_tbl = a0
			p_len = a1
			p_rev = a2

			tmp = mem64[p_tbl + RsdpV1.signature]
			movi @tmp2, RSDP_SIGNATURE
			if tmp ~= tmp2 then
				out = 0
				goto .done
			end

			a0 = p_tbl
			a1 = RsdpV1.SIZE
			invoke checksum_valid
			if out == 0 then
				goto .done
			end

			tmp = mem8[p_tbl + RsdpV1.revision]
			if tmp >=u 2 then
				if p_len <u RsdpV2.SIZE then
					out = 0
					goto .done
				end
				tmp2 = mem32[p_tbl + RsdpV2.length]
				if tmp2 <u RsdpV2.SIZE then
					out = 0
					goto .done
				end
				if tmp2 >u p_len then
					out = 0
					goto .done
				end
				a0 = p_tbl
				a1 = tmp2
				invoke checksum_valid
				if out == 0 then
					goto .done
				end
				tmp = mem8[p_tbl + RsdpV1.revision]
			end

			if p_rev ~= 0 then
				mem8[p_rev] = tmp
			end
			out = 1
			.done:
		end
		ret
	end

validate_sdt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let tmp @ abi.t0, out @ abi.ret0

		frame save abi.lr, abi.s0, align 16
			let p_tbl @ abi.s0

			a2:32 = a2:32
			if a0 == 0 then
				out = 0
				goto .done
			end
			if a1 <u SdtHeader.SIZE then
				out = 0
				goto .done
			end
			p_tbl = a0
			if a2 ~= 0 then
				tmp = mem32[p_tbl + SdtHeader.signature]
				if tmp ~= a2 then
					out = 0
					goto .done
				end
			end
			tmp = mem32[p_tbl + SdtHeader.length]
			if tmp <u SdtHeader.SIZE then
				out = 0
				goto .done
			end
			if tmp >u a1 then
				out = 0
				goto .done
			end
			a0 = p_tbl
			a1 = tmp
			invoke checksum_valid
			.done:
		end
		ret
	end

xsdt_entry_count:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let out @ abi.ret0

		frame save abi.lr, abi.s0, align 16
			let p_tbl @ abi.s0
			p_tbl = a0
			movi @a2, SIG_XSDT
			invoke validate_sdt
			if out == 0 then
				goto .done
			end
			out = mem32[p_tbl + SdtHeader.length]
			out -= SdtHeader.SIZE
			out >>= 3
			.done:
		end
		ret
	end

xsdt_entry_addr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let tmp @ abi.t0, out @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, align 16
			let p_tbl @ abi.s0, p_idx @ abi.s1
			p_tbl = a0
			p_idx = a2
			invoke xsdt_entry_count
			if p_idx >=u out then
				out = 0
				goto .done
			end
			tmp = p_idx
			tmp <<= 3
			tmp += SdtHeader.SIZE
			out = mem64[p_tbl + tmp]
			.done:
		end
		ret
	end

rsdt_entry_count:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let out @ abi.ret0

		frame save abi.lr, abi.s0, align 16
			let p_tbl @ abi.s0
			p_tbl = a0
			movi @a2, SIG_RSDT
			invoke validate_sdt
			if out == 0 then
				goto .done
			end
			out = mem32[p_tbl + SdtHeader.length]
			out -= SdtHeader.SIZE
			out >>= 2
			.done:
		end
		ret
	end

rsdt_entry_addr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let tmp @ abi.t0, out @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, align 16
			let p_tbl @ abi.s0, p_idx @ abi.s1
			p_tbl = a0
			p_idx = a2
			invoke rsdt_entry_count
			if p_idx >=u out then
				out = 0
				goto .done
			end
			tmp = p_idx
			tmp <<= 2
			tmp += SdtHeader.SIZE
			out = mem32[p_tbl + tmp]
			.done:
		end
		ret
	end

madt_next_entry:
	do
		let madt @ abi.arg0, buf_len @ abi.arg1, off @ abi.arg2, view @ abi.arg3
		let sdt_len @ abi.arg4, elen @ abi.arg5
		let ptr @ abi.t0, tmp @ abi.t1, out @ abi.ret0

		off:32 = off:32
		if madt == 0 then
			out = 0
			ret
		end
		if view == 0 then
			out = 0
			ret
		end
		if buf_len <u MadtHeader.SIZE then
			out = 0
			ret
		end
		sdt_len = mem32[madt + SdtHeader.length]
		if sdt_len <u MadtHeader.SIZE then
			out = 0
			ret
		end
		if sdt_len >u buf_len then
			out = 0
			ret
		end
		if off == 0 then
			off = MadtHeader.SIZE
		end
		if off <u MadtHeader.SIZE then
			out = 0
			ret
		end
		tmp = off
		tmp += MadtEntryHeader.SIZE
		if tmp <u off then
			out = 0
			ret
		end
		if tmp >u sdt_len then
			out = 0
			ret
		end
		ptr = madt
		ptr += off
		elen = mem8[ptr + MadtEntryHeader.length]
		if elen <u MadtEntryHeader.SIZE then
			out = 0
			ret
		end
		tmp = off
		tmp += elen
		if tmp <u off then
			out = 0
			ret
		end
		if tmp >u sdt_len then
			out = 0
			ret
		end
		mem64[view + EntryView.entry_addr] = ptr
		ptr = mem8[ptr + MadtEntryHeader.entry_type]
		mem16[view + EntryView.entry_type] = ptr
		mem16[view + EntryView.length] = elen
		mem32[view + EntryView.next_offset] = tmp
		out = 1
		ret
	end

mcfg_entry_count:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let out @ abi.ret0

		frame save abi.lr, abi.s0, align 16
			let p_tbl @ abi.s0
			p_tbl = a0
			movi @a2, SIG_MCFG
			invoke validate_sdt
			if out == 0 then
				goto .done
			end
			out = mem32[p_tbl + SdtHeader.length]
			if out <u McfgHeader.SIZE then
				out = 0
				goto .done
			end
			out -= McfgHeader.SIZE
			out >>= 4
			.done:
		end
		ret
	end

mcfg_entry_at:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let tmp @ abi.t0, out @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, align 16
			let p_tbl @ abi.s0, p_idx @ abi.s1
			p_tbl = a0
			p_idx = a2
			invoke mcfg_entry_count
			if p_idx >=u out then
				out = 0
				goto .done
			end
			tmp = p_idx
			tmp <<= 4
			tmp += McfgHeader.SIZE
			out = p_tbl
			out += tmp
			.done:
		end
		ret
	end

dmar_next_entry:
	do
		let dmar @ abi.arg0, buf_len @ abi.arg1, off @ abi.arg2, view @ abi.arg3
		let sdt_len @ abi.arg4, elen @ abi.arg5
		let ptr @ abi.t0, tmp @ abi.t1, out @ abi.ret0

		off:32 = off:32
		if dmar == 0 then
			out = 0
			ret
		end
		if view == 0 then
			out = 0
			ret
		end
		if buf_len <u DmarHeader.SIZE then
			out = 0
			ret
		end
		sdt_len = mem32[dmar + SdtHeader.length]
		if sdt_len <u DmarHeader.SIZE then
			out = 0
			ret
		end
		if sdt_len >u buf_len then
			out = 0
			ret
		end
		if off == 0 then
			off = DmarHeader.SIZE
		end
		if off <u DmarHeader.SIZE then
			out = 0
			ret
		end
		tmp = off
		tmp += DmarEntryHeader.SIZE
		if tmp <u off then
			out = 0
			ret
		end
		if tmp >u sdt_len then
			out = 0
			ret
		end
		ptr = dmar
		ptr += off
		elen = mem16[ptr + DmarEntryHeader.length]
		if elen <u DmarEntryHeader.SIZE then
			out = 0
			ret
		end
		tmp = off
		tmp += elen
		if tmp <u off then
			out = 0
			ret
		end
		if tmp >u sdt_len then
			out = 0
			ret
		end
		mem64[view + EntryView.entry_addr] = ptr
		ptr = mem16[ptr + DmarEntryHeader.entry_type]
		mem16[view + EntryView.entry_type] = ptr
		mem16[view + EntryView.length] = elen
		mem32[view + EntryView.next_offset] = tmp
		out = 1
		ret
	end

iort_next_node:
	do
		let iort @ abi.arg0, buf_len @ abi.arg1, off @ abi.arg2, view @ abi.arg3
		let sdt_len @ abi.arg4, elen @ abi.arg5
		let ptr @ abi.t0, tmp @ abi.t1, out @ abi.ret0

		off:32 = off:32
		if iort == 0 then
			out = 0
			ret
		end
		if view == 0 then
			out = 0
			ret
		end
		if buf_len <u IortHeader.SIZE then
			out = 0
			ret
		end
		sdt_len = mem32[iort + SdtHeader.length]
		if sdt_len <u IortHeader.SIZE then
			out = 0
			ret
		end
		if sdt_len >u buf_len then
			out = 0
			ret
		end
		if off == 0 then
			off = mem32[iort + IortHeader.node_offset]
		end
		if off <u IortHeader.SIZE then
			out = 0
			ret
		end
		tmp = off
		tmp += IortNodeHeader.SIZE
		if tmp <u off then
			out = 0
			ret
		end
		if tmp >u sdt_len then
			out = 0
			ret
		end
		ptr = iort
		ptr += off
		elen = mem16[ptr + IortNodeHeader.length]
		if elen <u IortNodeHeader.SIZE then
			out = 0
			ret
		end
		tmp = off
		tmp += elen
		if tmp <u off then
			out = 0
			ret
		end
		if tmp >u sdt_len then
			out = 0
			ret
		end
		mem64[view + EntryView.entry_addr] = ptr
		ptr = mem8[ptr + IortNodeHeader.node_type]
		mem16[view + EntryView.entry_type] = ptr
		mem16[view + EntryView.length] = elen
		mem32[view + EntryView.next_offset] = tmp
		out = 1
		ret
	end
end
