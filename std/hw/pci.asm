// std/hw/pci.asm — Layer 1: PCIe ECAM Address Math & Cycle-Bounded Capability Walkers
// Dependencies: std/abi/pci.asm (genuinely freestanding, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

import "std/abi/pci.asm" as pci_abi

// hydro: function ecam_offset(bus: u8, device: u8, function: u8, reg: u16): u64
contract ecam_offset
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function ecam_addr(ecam_base: u64, bus: u8, device: u8, function: u8, reg: u16): u64
if_abi win64_x64
	contract ecam_addr
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end
else
	contract ecam_addr
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end
end

// hydro: function next_capability(cfg: *const u8, cfg_len: usize, cur_off: u16): u16
contract next_capability
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function find_capability(cfg: *const u8, cfg_len: usize, cap_id: u8): u16
contract find_capability
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function next_ext_capability(cfg: *const u8, cfg_len: usize, cur_off: u16): u16
contract next_ext_capability
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function find_ext_capability(cfg: *const u8, cfg_len: usize, ext_cap_id: u16): u16
contract find_ext_capability
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

// hydro: function bar_is_64bit(bar_val: u32): bool
contract bar_is_64bit
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function bar_is_io(bar_val: u32): bool
contract bar_is_io
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

ecam_offset:
	do
		let bus @ abi.arg0, dev @ abi.arg1, func @ abi.arg2, reg @ abi.arg3
		let acc @ abi.ret0, tmp @ abi.t0

		tmp = bus
		tmp &= 0xff
		tmp <<= pci_abi.ECAM_BUS_SHIFT
		acc = tmp

		tmp = dev
		tmp &= 0x1f
		tmp <<= pci_abi.ECAM_DEV_SHIFT
		acc |= tmp

		tmp = func
		tmp &= 0x7
		tmp <<= pci_abi.ECAM_FUNC_SHIFT
		acc |= tmp

		tmp = reg
		tmp &= 0xfff
		acc |= tmp
		ret
	end

ecam_addr:
	if_abi win64_x64
		do native
			mov eax, edx
			and eax, 0xff
			shl rax, pci_abi.ECAM_BUS_SHIFT
			mov r10d, r8d
			and r10d, 0x1f
			shl r10, pci_abi.ECAM_DEV_SHIFT
			or rax, r10
			mov r10d, r9d
			and r10d, 0x7
			shl r10, pci_abi.ECAM_FUNC_SHIFT
			or rax, r10
			mov r10, qword [rsp + 40]
			and r10d, 0xfff
			or rax, r10
			add rax, rcx
			cmp rax, rcx
			jae .ok_win64
			xor eax, eax
			.ok_win64:
			ret
		end
else
	do
		let base @ abi.arg0, bus @ abi.arg1, dev @ abi.arg2, func @ abi.arg3, reg @ abi.arg4
		let acc @ abi.ret0, off @ abi.t0, tmp @ abi.t1

		off = bus
		off &= 0xff
		off <<= pci_abi.ECAM_BUS_SHIFT

		tmp = dev
		tmp &= 0x1f
		tmp <<= pci_abi.ECAM_DEV_SHIFT
		off |= tmp

		tmp = func
		tmp &= 0x7
		tmp <<= pci_abi.ECAM_FUNC_SHIFT
		off |= tmp

		tmp = reg
		tmp &= 0xfff
		off |= tmp

		tmp = base
		tmp += off
		if tmp <u base then
			acc = 0
			ret
		end
		acc = tmp
		ret
	end
	end

next_capability:
	do
		let cfg @ abi.arg0, cfg_len @ abi.arg1, cur @ abi.arg2
		let out @ abi.ret0, tmp @ abi.t0, nxt @ abi.t1

		cur &= 0xffff
		if cfg == 0 then
			out = 0
			ret
		end
		if cfg_len <u 64 then
			out = 0
			ret
		end
		if cur == 0 then
			tmp = mem16[cfg + pci_abi.CFG_STATUS]
			tmp &= pci_abi.STATUS_CAP_LIST
			if tmp == 0 then
				out = 0
				ret
			end
			nxt = mem8[cfg + pci_abi.CFG_CAP_PTR]
			nxt &= 0xfc
		else
			if cur <u 0x40 then
				out = 0
				ret
			end
			if cur >=u 256 then
				out = 0
				ret
			end
			tmp = cur
			tmp += 2
			if tmp >u cfg_len then
				out = 0
				ret
			end
			tmp = cfg
			tmp += cur
			nxt = mem8[tmp + 1]
			nxt &= 0xfc
		end
		if nxt <u 0x40 then
			out = 0
			ret
		end
		if nxt >=u 256 then
			out = 0
			ret
		end
		if nxt == cur then
			out = 0
			ret
		end
		tmp = nxt
		tmp += 2
		if tmp >u cfg_len then
			out = 0
			ret
		end
		out = nxt
		ret
	end

find_capability:
	do
		let cfg @ abi.arg0, cfg_len @ abi.arg1, want @ abi.arg2
		let off @ abi.arg3, steps @ abi.s0, idx @ abi.s1
		let vbase @ abi.t0, tmp @ abi.t1, out @ abi.ret0

		want &= 0xff
		if cfg == 0 then
			out = 0
			ret
		end
		if cfg_len <u 64 then
			out = 0
			ret
		end
		tmp = mem16[cfg + pci_abi.CFG_STATUS]
		tmp &= pci_abi.STATUS_CAP_LIST
		if tmp == 0 then
			out = 0
			ret
		end
		off = mem8[cfg + pci_abi.CFG_CAP_PTR]
		off &= 0xfc

		frame save abi.s0, abi.s1, locals(visited: u8[64]), align 16
			addr_stack @vbase, frame.visited
			idx = 0
			tmp = 0
			while idx <u 64 do
				mem64[vbase + idx] = tmp
				idx += 8
			end

			steps = 0
			while steps <u pci_abi.MAX_CAP_STEPS do
				if off <u 0x40 then
					goto .not_found
				end
				if off >=u 256 then
					goto .not_found
				end
				tmp = off
				tmp += 2
				if tmp >u cfg_len then
					goto .not_found
				end
				idx = off
				idx >>= 2
				tmp = mem8[vbase + idx]
				if tmp ~= 0 then
					goto .not_found
				end
				tmp = 1
				mem8[vbase + idx] = tmp

				tmp = mem8[cfg + off]
				if tmp == want then
					out = off
					goto .done
				end
				tmp = cfg
				tmp += off
				off = mem8[tmp + 1]
				off &= 0xfc
				steps += 1
			end
			.not_found:
			out = 0
			.done:
		end
		ret
	end

next_ext_capability:
	do
		let cfg @ abi.arg0, cfg_len @ abi.arg1, cur @ abi.arg2
		let out @ abi.ret0, hdr @ abi.t0, nxt @ abi.t1

		cur &= 0xffff
		if cfg == 0 then
			out = 0
			ret
		end
		if cfg_len <u 0x104 then
			out = 0
			ret
		end
		if cur == 0 then
			hdr = mem32[cfg + pci_abi.EXT_CAP_START]
			if hdr == 0 then
				out = 0
				ret
			end
			movi @nxt, 0xffffffff
			if hdr == nxt then
				out = 0
				ret
			end
			out = pci_abi.EXT_CAP_START
			ret
		end
		if cur <u pci_abi.EXT_CAP_START then
			out = 0
			ret
		end
		movi @nxt, pci_abi.EXT_CAP_LIMIT
		if cur >=u nxt then
			out = 0
			ret
		end
		nxt = cur
		nxt += 4
		if nxt >u cfg_len then
			out = 0
			ret
		end
		hdr = mem32[cfg + cur]
		if hdr == 0 then
			out = 0
			ret
		end
		movi @nxt, 0xffffffff
		if hdr == nxt then
			out = 0
			ret
		end
		nxt = hdr
		nxt >>= 20
		nxt &= 0xffc
		if nxt <u pci_abi.EXT_CAP_START then
			out = 0
			ret
		end
		movi @hdr, pci_abi.EXT_CAP_LIMIT
		if nxt >=u hdr then
			out = 0
			ret
		end
		if nxt == cur then
			out = 0
			ret
		end
		hdr = nxt
		hdr += 4
		if hdr >u cfg_len then
			out = 0
			ret
		end
		hdr = mem32[cfg + nxt]
		if hdr == 0 then
			out = 0
			ret
		end
		movi @cur, 0xffffffff
		if hdr == cur then
			out = 0
			ret
		end
		out = nxt
		ret
	end

find_ext_capability:
	do
		let cfg @ abi.arg0, cfg_len @ abi.arg1, want @ abi.arg2
		let off @ abi.arg3, steps @ abi.s0, i @ abi.s1
		let sbase @ abi.t0, tmp @ abi.t1, out @ abi.ret0

		want &= 0xffff
		if cfg == 0 then
			out = 0
			ret
		end
		if cfg_len <u 0x104 then
			out = 0
			ret
		end

		frame save abi.s0, abi.s1, locals(seen: u16[96]), align 16
			addr_stack @sbase, frame.seen
			off = pci_abi.EXT_CAP_START
			steps = 0
			while steps <u pci_abi.MAX_EXT_CAP_STEPS do
				if off <u pci_abi.EXT_CAP_START then
					goto .not_found
				end
				movi @tmp, pci_abi.EXT_CAP_LIMIT
				if off >=u tmp then
					goto .not_found
				end
				tmp = off
				tmp += 4
				if tmp >u cfg_len then
					goto .not_found
				end
				i = 0
				while i <u steps do
					tmp = mem16[sbase + i * 2]
					if tmp == off then
						goto .not_found
					end
					i += 1
				end
				mem16[sbase + steps * 2] = off

				tmp = mem32[cfg + off]
				if tmp == 0 then
					goto .not_found
				end
				movi @i, 0xffffffff
				if tmp == i then
					goto .not_found
				end
				i = tmp
				i &= 0xffff
				if i == want then
					out = off
					goto .done
				end
				off = tmp
				off >>= 20
				off &= 0xffc
				steps += 1
			end
			.not_found:
			out = 0
			.done:
		end
		ret
	end

bar_is_64bit:
	do
		let val @ abi.arg0, out @ abi.ret0, tmp @ abi.t0
		tmp = val
		tmp &= pci_abi.BAR_IO_SPACE
		if tmp ~= 0 then
			out = 0
			ret
		end
		tmp = val
		tmp &= pci_abi.BAR_MEM_TYPE_MASK
		if tmp == pci_abi.BAR_MEM_64 then
			out = 1
		else
			out = 0
		end
		ret
	end

bar_is_io:
	do
		let val @ abi.arg0, out @ abi.ret0
		out := val
		out &= pci_abi.BAR_IO_SPACE
		ret
	end
end
