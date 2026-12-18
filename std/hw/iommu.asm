// std/hw/iommu.asm — Layer 0/1: Intel VT-d & ARM SMMUv3 IOMMU Registers, Descriptors & Pure Builders
// Dependencies: none (genuinely freestanding, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

// ---- Intel VT-d MMIO Register Offsets ----
VTD_VER    = 0x00
VTD_CAP    = 0x08
VTD_ECAP   = 0x10
VTD_GCMD   = 0x18
VTD_GSTS   = 0x1c
VTD_RTADDR = 0x20
VTD_CCMD   = 0x28
VTD_FSTS   = 0x34
VTD_FECTL  = 0x38
VTD_FEDATA = 0x3c
VTD_FEADDR = 0x40

// ---- Intel VT-d CAP & ECAP Bitfields ----
VTD_CAP_RWBF       = 1 << 4
VTD_CAP_SAGAW_39   = 1 << 9
VTD_CAP_SAGAW_48   = 1 << 10
VTD_CAP_MGAW_SHIFT = 16
VTD_CAP_MGAW_MASK  = 0x3f
VTD_CAP_FRO_SHIFT  = 24
VTD_CAP_FRO_MASK   = 0x3ff
VTD_CAP_NFR_SHIFT  = 40
VTD_CAP_NFR_MASK   = 0xff

VTD_ECAP_C         = 1 << 0
VTD_ECAP_QI        = 1 << 1
VTD_ECAP_PT        = 1 << 6
VTD_ECAP_IRO_SHIFT = 8
VTD_ECAP_IRO_MASK  = 0x3ff

// ---- Intel VT-d Global Command / Status Bits ----
VTD_GCMD_WBF     = 1 << 27
VTD_GCMD_SRTP    = 1 << 30
VTD_GCMD_TE      = 1 << 31
VTD_GSTS_WBF     = 1 << 27
VTD_GSTS_SRTP    = 1 << 30
VTD_GSTS_TE      = 1 << 31
VTD_GSTS_PERSIST = 0x86800000

// ---- Intel VT-d Context-Cache & IOTLB Invalidation Bits ----
VTD_CCMD_ICC          = 1 << 63
VTD_CCMD_CIRG_GLOBAL  = 1 << 61
VTD_CCMD_CIRG_DOMAIN  = 2 << 61

VTD_IOTLB_IVT         = 1 << 63
VTD_IOTLB_IIRG_GLOBAL = 1 << 60
VTD_IOTLB_IIRG_DOMAIN = 2 << 60
VTD_IOTLB_DR          = 1 << 49
VTD_IOTLB_DW          = 1 << 48
VTD_IOTLB_DID_SHIFT   = 32

// ---- Intel VT-d Root/Context Entry & Second-Level PTE Bits ----
VTD_ROOT_PRESENT        = 1 << 0
VTD_CTX_PRESENT         = 1 << 0
VTD_CTX_TT_UNTRANSLATED = 0 << 2
VTD_CTX_TT_PASS_THROUGH = 2 << 2
VTD_CTX_AW_39           = 1
VTD_CTX_AW_48           = 2
VTD_CTX_DID_SHIFT       = 8

VTD_PTE_R     = 1 << 0
VTD_PTE_W     = 1 << 1
VTD_PTE_SUPER = 1 << 7
VTD_PTE_SNP   = 1 << 11

VTD_ADDR_MASK = 0x000ffffffffff000

// ---- ARM SMMUv3 MMIO Register Offsets ----
SMMU_IDR0            = 0x00
SMMU_IDR1            = 0x04
SMMU_IDR5            = 0x14
SMMU_CR0             = 0x20
SMMU_CR0ACK          = 0x24
SMMU_CR1             = 0x28
SMMU_CR2             = 0x2c
SMMU_GERROR          = 0x60
SMMU_GERRORN         = 0x64
SMMU_STRTAB_BASE     = 0x80
SMMU_STRTAB_BASE_CFG = 0x88
SMMU_CMDQ_BASE       = 0x90
SMMU_CMDQ_PROD       = 0x98
SMMU_CMDQ_CONS       = 0x9c
SMMU_EVENTQ_BASE     = 0xa0
SMMU_EVENTQ_PROD     = 0xa8
SMMU_EVENTQ_CONS     = 0xac

// ---- ARM SMMUv3 CR0 / CR0ACK Bits ----
SMMU_CR0_SMMUEN = 1 << 0
SMMU_CR0_PRIQEN = 1 << 1
SMMU_CR0_EVTQEN = 1 << 2
SMMU_CR0_CMDQEN = 1 << 3

// ---- ARM SMMUv3 STE & CD Descriptor Constants ----
SMMU_STE_V          = 1 << 0
SMMU_STE_CFG_BYPASS = 4 << 1
SMMU_STE_CFG_S1     = 5 << 1
SMMU_STE_S1_DW1     = 0x000000d6
SMMU_STE_CD_MASK    = 0x000fffffffffffc0

// CD dw0 defaults: A(46)|R(45)|AA64(41)|AFFD(35)|IPS=48b(34:32=5)|V(31)|EPD1(30)|SH0=IS(13:12=3)|OR0=WB(11:10=1)|IR0=WB(9:8=1)
SMMU_CD_DW0_BASE  = 0x0000620dc0003500
SMMU_CD_TTB0_MASK = 0x000ffffffffff000

// ---- ARM SMMUv3 Command Opcodes ----
CMD_CFGI_STE    = 0x03
CMD_CFGI_ALL    = 0x04
CMD_TLBI_NH_ALL = 0x10
CMD_TLBI_NH_VA  = 0x12
CMD_SYNC        = 0x46

// ---- Wire-Packed Intel VT-d & ARM SMMUv3 Structures ----
struct VtdRootEntry
	lo: u64
	hi: u64
end
assert VtdRootEntry.SIZE == 16

struct VtdContextEntry
	lo: u64
	hi: u64
end
assert VtdContextEntry.SIZE == 16

struct SmmuSte
	dw0: u64
	dw1: u64
	dw2: u64
	dw3: u64
	dw4: u64
	dw5: u64
	dw6: u64
	dw7: u64
end
assert SmmuSte.SIZE == 64

struct SmmuCd
	dw0: u64
	dw1: u64
	dw2: u64
	dw3: u64
	dw4: u64
	dw5: u64
	dw6: u64
	dw7: u64
end
assert SmmuCd.SIZE == 64

struct SmmuCmd
	dw0: u64
	dw1: u64
end
assert SmmuCmd.SIZE == 16

struct SmmuEvent
	dw0: u64
	dw1: u64
	dw2: u64
	dw3: u64
end
assert SmmuEvent.SIZE == 32

// ---- Intel VT-d Pure Helper Contracts ----

// hydro: function vtd_root_set(entry: *VtdRootEntry, ctp_phys: u64)
contract vtd_root_set
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function vtd_ctx_set(entry: *VtdContextEntry, slptptr_phys: u64, domain_id: u16, aw_48bit: bool)
contract vtd_ctx_set
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function vtd_slpte_make(phys: u64, flags: u64): u64
contract vtd_slpte_make
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function vtd_needs_pwc_flush(ecap: u64): bool
contract vtd_needs_pwc_flush
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function vtd_iotlb_reg_offset(ecap: u64): u32
contract vtd_iotlb_reg_offset
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// ---- ARM SMMUv3 Pure Helper Contracts ----

// hydro: function smmu_ste_set_stage1(ste: *SmmuSte, cd_phys: u64)
contract smmu_ste_set_stage1
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function smmu_ste_set_bypass(ste: *SmmuSte)
contract smmu_ste_set_bypass
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function smmu_cd_set(cd: *SmmuCd, ttbr0_phys: u64, tcr_t0sz: u8, asid: u16, mair: u64)
if_abi win64_x64
	contract smmu_cd_set
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end
else
	contract smmu_cd_set
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end
end

// hydro: function smmu_cmd_cfgi_ste(cmd: *SmmuCmd, sid: u32, leaf: bool)
contract smmu_cmd_cfgi_ste
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function smmu_cmd_cfgi_all(cmd: *SmmuCmd)
contract smmu_cmd_cfgi_all
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function smmu_cmd_tlbi_nh_all(cmd: *SmmuCmd, vmid: u16)
contract smmu_cmd_tlbi_nh_all
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function smmu_cmd_tlbi_nh_va(cmd: *SmmuCmd, asid: u16, iova: u64, leaf: bool)
contract smmu_cmd_tlbi_nh_va
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function smmu_cmd_sync(cmd: *SmmuCmd)
contract smmu_cmd_sync
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function smmu_event_code(ev: *const SmmuEvent): u8
contract smmu_event_code
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function smmu_event_sid(ev: *const SmmuEvent): u32
contract smmu_event_sid
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function smmu_event_iova(ev: *const SmmuEvent): u64
contract smmu_event_iova
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

vtd_root_set:
	do
		let entry @ abi.arg0, ctp @ abi.arg1
		let tmp @ abi.t0, mask @ abi.t1

		if entry == 0 then
			ret
		end
		tmp = ctp
		tmp &= 0xfff
		if tmp ~= 0 then
			tmp = 0
			mem64[entry + VtdRootEntry.lo] = tmp
			mem64[entry + VtdRootEntry.hi] = tmp
			ret
		end
		movi @mask, VTD_ADDR_MASK
		tmp = ctp
		tmp &= mask
		tmp |= VTD_ROOT_PRESENT
		mem64[entry + VtdRootEntry.lo] = tmp
		tmp = 0
		mem64[entry + VtdRootEntry.hi] = tmp
		ret
	end

vtd_ctx_set:
	do
		let entry @ abi.arg0, slpt @ abi.arg1, did @ abi.arg2, aw48 @ abi.arg3
		let lo_v @ abi.t0, hi_v @ abi.t1

		if entry == 0 then
			ret
		end
		lo_v = slpt
		lo_v &= 0xfff
		if lo_v ~= 0 then
			lo_v = 0
			mem64[entry + VtdContextEntry.lo] = lo_v
			mem64[entry + VtdContextEntry.hi] = lo_v
			ret
		end
		movi @hi_v, VTD_ADDR_MASK
		lo_v = slpt
		lo_v &= hi_v
		lo_v |= VTD_CTX_PRESENT

		hi_v = did
		hi_v &= 0xffff
		hi_v <<= VTD_CTX_DID_SHIFT
		aw48 &= 0xff
		if aw48 ~= 0 then
			hi_v |= VTD_CTX_AW_48
		else
			hi_v |= VTD_CTX_AW_39
		end
		mem64[entry + VtdContextEntry.hi] = hi_v
		mem64[entry + VtdContextEntry.lo] = lo_v
		ret
	end

vtd_slpte_make:
	do
		let phys @ abi.arg0, flg @ abi.arg1
		let tmp @ abi.t0, mask @ abi.t1, out @ abi.ret0

		tmp = phys
		tmp &= 0xfff
		if tmp ~= 0 then
			out = 0
			ret
		end
		movi @mask, VTD_ADDR_MASK
		tmp = phys
		tmp &= mask
		tmp |= flg
		out = tmp
		ret
	end

vtd_needs_pwc_flush:
	do
		let ecap @ abi.arg0, tmp @ abi.t0, out @ abi.ret0

		tmp = ecap
		tmp &= VTD_ECAP_C
		if tmp == 0 then
			out = 1
		else
			out = 0
		end
		ret
	end

vtd_iotlb_reg_offset:
	do
		let ecap @ abi.arg0, tmp @ abi.t0, out @ abi.ret0

		tmp = ecap
		tmp >>= VTD_ECAP_IRO_SHIFT
		tmp &= VTD_ECAP_IRO_MASK
		tmp <<= 4
		tmp += 8
		out = tmp
		ret
	end

smmu_ste_set_stage1:
	do
		let ste @ abi.arg0, cd @ abi.arg1
		let tmp @ abi.t0, zero @ abi.t1

		if ste == 0 then
			ret
		end
		zero = 0
		tmp = cd
		tmp &= 0x3f
		if tmp ~= 0 then
			mem64[ste + SmmuSte.dw0] = zero
			mem64[ste + SmmuSte.dw1] = zero
			mem64[ste + SmmuSte.dw2] = zero
			mem64[ste + SmmuSte.dw3] = zero
			mem64[ste + SmmuSte.dw4] = zero
			mem64[ste + SmmuSte.dw5] = zero
			mem64[ste + SmmuSte.dw6] = zero
			mem64[ste + SmmuSte.dw7] = zero
			ret
		end
		movi @tmp, SMMU_STE_S1_DW1
		mem64[ste + SmmuSte.dw1] = tmp
		mem64[ste + SmmuSte.dw2] = zero
		mem64[ste + SmmuSte.dw3] = zero
		mem64[ste + SmmuSte.dw4] = zero
		mem64[ste + SmmuSte.dw5] = zero
		mem64[ste + SmmuSte.dw6] = zero
		mem64[ste + SmmuSte.dw7] = zero
		movi @tmp, SMMU_STE_CD_MASK
		tmp &= cd
		zero = SMMU_STE_V | SMMU_STE_CFG_S1
		tmp |= zero
		mem64[ste + SmmuSte.dw0] = tmp
		ret
	end

smmu_ste_set_bypass:
	do
		let ste @ abi.arg0, tmp @ abi.t0

		if ste == 0 then
			ret
		end
		tmp = 0
		mem64[ste + SmmuSte.dw1] = tmp
		mem64[ste + SmmuSte.dw2] = tmp
		mem64[ste + SmmuSte.dw3] = tmp
		mem64[ste + SmmuSte.dw4] = tmp
		mem64[ste + SmmuSte.dw5] = tmp
		mem64[ste + SmmuSte.dw6] = tmp
		mem64[ste + SmmuSte.dw7] = tmp
		tmp = SMMU_STE_V | SMMU_STE_CFG_BYPASS
		mem64[ste + SmmuSte.dw0] = tmp
		ret
	end

smmu_cd_set:
	if_abi win64_x64
		do native
			test rcx, rcx
			jz .w64_done
			test rdx, 0xfff
			jz .w64_ok
			xor eax, eax
			mov qword [rcx + SmmuCd.dw0], rax
			mov qword [rcx + SmmuCd.dw1], rax
			mov qword [rcx + SmmuCd.dw2], rax
			mov qword [rcx + SmmuCd.dw3], rax
			mov qword [rcx + SmmuCd.dw4], rax
			mov qword [rcx + SmmuCd.dw5], rax
			mov qword [rcx + SmmuCd.dw6], rax
			mov qword [rcx + SmmuCd.dw7], rax
			ret
			.w64_ok:
			mov r10, SMMU_CD_DW0_BASE
			mov eax, r8d
			and eax, 0x3f
			or r10, rax
			mov eax, r9d
			and eax, 0xffff
			shl rax, 48
			or r10, rax
			mov r11, SMMU_CD_TTB0_MASK
			and r11, rdx
			mov qword [rcx + SmmuCd.dw1], r11
			xor eax, eax
			mov qword [rcx + SmmuCd.dw2], rax
			mov r11, qword [rsp + 40]
			mov qword [rcx + SmmuCd.dw3], r11
			mov qword [rcx + SmmuCd.dw4], rax
			mov qword [rcx + SmmuCd.dw5], rax
			mov qword [rcx + SmmuCd.dw6], rax
			mov qword [rcx + SmmuCd.dw7], rax
			mov qword [rcx + SmmuCd.dw0], r10
			.w64_done:
			ret
		end
else
	do
		let cd @ abi.arg0, ttbr0 @ abi.arg1, t0sz @ abi.arg2
		let asid @ abi.arg3, mair @ abi.arg4
		let dw0 @ abi.t0, tmp @ abi.t1

		if cd == 0 then
			ret
		end
		tmp = ttbr0
		tmp &= 0xfff
		if tmp ~= 0 then
			tmp = 0
			mem64[cd + SmmuCd.dw0] = tmp
			mem64[cd + SmmuCd.dw1] = tmp
			mem64[cd + SmmuCd.dw2] = tmp
			mem64[cd + SmmuCd.dw3] = tmp
			mem64[cd + SmmuCd.dw4] = tmp
			mem64[cd + SmmuCd.dw5] = tmp
			mem64[cd + SmmuCd.dw6] = tmp
			mem64[cd + SmmuCd.dw7] = tmp
			ret
		end
		movi @dw0, SMMU_CD_DW0_BASE
		tmp = t0sz
		tmp &= 0x3f
		dw0 |= tmp
		tmp = asid
		tmp &= 0xffff
		tmp <<= 48
		dw0 |= tmp

		movi @tmp, SMMU_CD_TTB0_MASK
		tmp &= ttbr0
		mem64[cd + SmmuCd.dw1] = tmp
		tmp = 0
		mem64[cd + SmmuCd.dw2] = tmp
		mem64[cd + SmmuCd.dw3] = mair
		mem64[cd + SmmuCd.dw4] = tmp
		mem64[cd + SmmuCd.dw5] = tmp
		mem64[cd + SmmuCd.dw6] = tmp
		mem64[cd + SmmuCd.dw7] = tmp
		mem64[cd + SmmuCd.dw0] = dw0
		ret
	end
	end

smmu_cmd_cfgi_ste:
	do
		let cmd @ abi.arg0, sid @ abi.arg1, leaf @ abi.arg2
		let tmp @ abi.t0

		if cmd == 0 then
			ret
		end
		sid:32 = sid:32
		tmp = sid
		tmp <<= 32
		tmp |= CMD_CFGI_STE
		mem64[cmd + SmmuCmd.dw0] = tmp
		leaf &= 0xff
		if leaf ~= 0 then
			tmp = 1
		else
			tmp = 0
		end
		mem64[cmd + SmmuCmd.dw1] = tmp
		ret
	end

smmu_cmd_cfgi_all:
	do
		let cmd @ abi.arg0, tmp @ abi.t0

		if cmd == 0 then
			ret
		end
		tmp = CMD_CFGI_ALL
		mem64[cmd + SmmuCmd.dw0] = tmp
		tmp = 31
		mem64[cmd + SmmuCmd.dw1] = tmp
		ret
	end

smmu_cmd_tlbi_nh_all:
	do
		let cmd @ abi.arg0, vmid @ abi.arg1, tmp @ abi.t0

		if cmd == 0 then
			ret
		end
		tmp = vmid
		tmp &= 0xffff
		tmp <<= 32
		tmp |= CMD_TLBI_NH_ALL
		mem64[cmd + SmmuCmd.dw0] = tmp
		tmp = 0
		mem64[cmd + SmmuCmd.dw1] = tmp
		ret
	end

smmu_cmd_tlbi_nh_va:
	do
		let cmd @ abi.arg0, asid @ abi.arg1, iova @ abi.arg2, leaf @ abi.arg3
		let tmp @ abi.t0, mask @ abi.t1

		if cmd == 0 then
			ret
		end
		tmp = asid
		tmp &= 0xffff
		tmp <<= 48
		mask = CMD_TLBI_NH_VA
		tmp |= mask
		mem64[cmd + SmmuCmd.dw0] = tmp

		movi @mask, 0xfffffffffffff000
		tmp = iova
		tmp &= mask
		leaf &= 0xff
		if leaf ~= 0 then
			tmp |= 1
		end
		mem64[cmd + SmmuCmd.dw1] = tmp
		ret
	end

smmu_cmd_sync:
	do
		let cmd @ abi.arg0, tmp @ abi.t0

		if cmd == 0 then
			ret
		end
		tmp = CMD_SYNC
		mem64[cmd + SmmuCmd.dw0] = tmp
		tmp = 0
		mem64[cmd + SmmuCmd.dw1] = tmp
		ret
	end

smmu_event_code:
	do
		let ev @ abi.arg0, out @ abi.ret0

		if ev == 0 then
			out = 0
			ret
		end
		out = mem8[ev + SmmuEvent.dw0]
		ret
	end

smmu_event_sid:
	do
		let ev @ abi.arg0, out @ abi.ret0

		if ev == 0 then
			out = 0
			ret
		end
		out:32 = mem32[ev + SmmuEvent.dw0 + 4]
		ret
	end

smmu_event_iova:
	do
		let ev @ abi.arg0, out @ abi.ret0

		if ev == 0 then
			out = 0
			ret
		end
		out = mem64[ev + SmmuEvent.dw2]
		ret
	end
end
