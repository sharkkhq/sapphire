// std/gpu/amd/pm4.asm — Layer 1: Freestanding AMD GFX10+ PM4 Type-3 Packet Emitter (Dual-Arch sysv_x64 + aapcs64)
// Dependencies: Layer 0 (std/gpu/amd/pm4_regs.asm, std/gpu/amd/gfx10_regs.asm).
// Zero OS/kernel dependencies, zero hidden allocations, 0 bytes emitted on import, pin-safe.
// All emitters validate capacity atomically before writing (never emit partial packets).
// All routines are contract-verified by sapphire check --target sysv_x64,aapcs64.

module_version 1, 0, 0

import "pm4_regs.asm" as apm4r
import "gfx10_regs.asm" as ag10r

// Caller-owned AMD PM4 command stream state (24 bytes)
struct AmdPm4Stream
	base:   u64                 // +0  pointer to caller u32[] command buffer
	dwords: u64                 // +8  dwords written so far
	cap:    u64                 // +16 capacity in dwords
end
assert AmdPm4Stream.SIZE == 24
assert AmdPm4Stream.dwords == 8
assert AmdPm4Stream.cap == 16

if_abi linux

	// ============================================================================
	// Machine-Checkable Contracts (Portable Linux sysv_x64 & aapcs64)
	// ============================================================================

	contract init
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract len_bytes
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	contract pkt3_hdr
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_nop
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_pad_align
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 32
		stack_net 0
	end

	contract emit_set_sh_reg1
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_set_sh_regs
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_set_context_reg1
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_set_uconfig_reg1
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_set_uconfig_reg_idx1
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_write_data32
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_write_data64
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_release_mem
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 32
		stack_net 0
	end

	contract emit_acquire_mem
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_event_write
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_dispatch_direct
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_context_control
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_clear_state
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_draw_auto
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_draw_index2
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_dma_fill32
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg2, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 32
		stack_net 0
	end

	contract emit_draw_index2_only
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_pfp_sync_me
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_index_base
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_set_base
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_draw_index_indirect
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=16

	// init(arg0=AmdPm4Stream*, arg1=u32* buf, arg2=cap_dwords) -> ret0=stream (or 0 if null)
	init:
		do
			let st @ abi.arg0, buf @ abi.arg1, cap @ abi.arg2
			let t0 @ abi.t0, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			if buf == 0 then
				res = 0
				ret
			end
			mem64[st + AmdPm4Stream.base] = buf
			t0 = 0
			mem64[st + AmdPm4Stream.dwords] = t0
			mem64[st + AmdPm4Stream.cap] = cap
			res := st
			ret
		end

	// len_bytes(arg0=AmdPm4Stream*) -> ret0=dwords*4 (0 if null)
	len_bytes:
		do
			let st @ abi.arg0, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			res = mem64[st + AmdPm4Stream.dwords]
			res <<= 2
			ret
		end

	// pkt3_hdr(arg0=op, arg1=payload_cnt, arg2=shader_type) -> ret0=Type-3 header
	// payload_cnt == 0 encodes count=0x3fff (header-only PKT3_NOP); otherwise count=(payload_cnt-1)&0x3fff.
	pkt3_hdr:
		do
			let op @ abi.arg0, pcnt @ abi.arg1, sht @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			if pcnt:32 == 0 then
				movi @t0:32, 0x3fff
			else
				t0:32 = pcnt:32
				t0:32 -= 1
				movi @t1:32, 0x3fff
				t0:32 &= t1:32
			end
			t0:32 <<= apm4r.PM4_COUNT_SHIFT
			movi @t1:32, 3 << apm4r.PM4_TYPE3_SHIFT
			t0:32 |= t1:32
			t1:32 = op:32
			t1:32 &= 0xff
			t1:32 <<= apm4r.PM4_OPCODE_SHIFT
			t0:32 |= t1:32
			t1:32 = sht:32
			t1:32 &= 1
			t1:32 <<= apm4r.PM4_SHADER_TYPE_SHIFT
			t0:32 |= t1:32
			res:32 = t0:32
			ret
		end

	// emit_nop(arg0=stream, arg1=total_dwords) -> ret0=1 ok / 0 fail
	// total_dwords == 0 is a no-op (returns 1).
	// total_dwords == 1 emits header-only PM4_PKT3_NOP_PAD (0xffff1000).
	// total_dwords >= 2 emits PKT3_NOP with (total_dwords - 1) zero payload dwords (max 16384 total).
	emit_nop:
		do
			let st @ abi.arg0, tot @ abi.arg1
			let tot64 @ abi.arg2, dw @ abi.arg3, ndw @ abi.arg4, ptr @ abi.arg5
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			tot64:32 = tot:32
			if tot64:32 == 0 then
				res = 1
				ret
			end
			movi @t0:32, 16384
			if tot64:32 >u t0:32 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += tot64
			if ndw <u dw then
				res = 0
				ret
			end
			t0 = mem64[st + AmdPm4Stream.cap]
			if ndw >u t0 then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			if tot64:32 == 1 then
				movi @t0:32, apm4r.PM4_PKT3_NOP_PAD
				mem32[ptr] = t0:32
				mem64[st + AmdPm4Stream.dwords] = ndw
				res = 1
				ret
			end
			// Header: type=3, count=(total_dwords - 2), op=PKT3_NOP
			t0:32 = tot64:32
			t0:32 -= 2
			t0:32 <<= apm4r.PM4_COUNT_SHIFT
			movi @t1:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_NOP << apm4r.PM4_OPCODE_SHIFT)
			t0:32 |= t1:32
			mem32[ptr] = t0:32
			t0:32 = tot64:32
			t0:32 -= 1
			ptr += 4
			t1:32 = 0
			while t0:32 ~= 0 do
				mem32[ptr] = t1:32
				ptr += 4
				t0:32 -= 1
			end
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_pad_align(arg0=stream, arg1=align_dwords) -> ret0=1 ok / 0 fail
	// Pads stream length up to a power-of-two multiple of align_dwords (1..16384).
	emit_pad_align:
		do
			let st @ abi.arg0, algn @ abi.arg1
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.lr, align 16
				if st == 0 then
					res = 0
					goto .done
				end
				t0:32 = algn:32
				if t0:32 == 0 then
					res = 0
					goto .done
				end
				movi @t1:32, 16384
				if t0:32 >u t1:32 then
					res = 0
					goto .done
				end
				t1:32 = t0:32
				t1:32 -= 1
				t0:32 &= t1:32
				if t0:32 ~= 0 then
					res = 0
					goto .done
				end
				t0 = mem64[st + AmdPm4Stream.dwords]
				t0:32 &= t1:32
				if t0:32 == 0 then
					res = 1
					goto .done
				end
				t1:32 = algn:32
				t1:32 -= t0:32
				algn:32 = t1:32
				invoke emit_nop
				.done:
			end
			ret
		end

	// emit_set_sh_reg1(arg0=stream, arg1=reg_byte_off, arg2=val, arg3=shader_type) -> ret0=1 ok / 0 fail
	emit_set_sh_reg1:
		do
			let st @ abi.arg0, reg @ abi.arg1, val @ abi.arg2, sht @ abi.arg3
			let dw @ abi.arg4, ndw @ abi.arg5, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			movi @scr:32, apm4r.SI_SH_REG_OFFSET
			if reg:32 <u scr:32 then
				res = 0
				ret
			end
			scr:32 = reg:32
			scr:32 &= 3
			if scr:32 ~= 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 3
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			// Header: PKT3(PKT3_SET_SH_REG, 1, shader_type) -> count=1 (2 payload dwords: reg_off + val)
			sht:32 &= 1
			sht:32 <<= apm4r.PM4_SHADER_TYPE_SHIFT
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
			sht:32 |= scr:32
			mem32[ptr] = sht:32
			movi @sht:32, apm4r.SI_SH_REG_OFFSET
			scr:32 = reg:32
			scr:32 -= sht:32
			scr:32 >>= 2
			mem32[ptr + 4] = scr:32
			mem32[ptr + 8] = val:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_set_sh_regs(arg0=stream, arg1=reg_byte_off, arg2=u32* vals, arg3=count, arg4=shader_type) -> ret0=1 ok / 0 fail
	emit_set_sh_regs:
		do
			let st @ abi.arg0, reg @ abi.arg1, vals @ abi.arg2, cnt @ abi.arg3, sht @ abi.arg4
			let cnt64 @ abi.arg5, dw @ abi.t0, ndw @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			if vals == 0 then
				res = 0
				ret
			end
			cnt64:32 = cnt:32
			if cnt64:32 == 0 then
				res = 0
				ret
			end
			movi @dw:32, 16382
			if cnt64:32 >u dw:32 then
				res = 0
				ret
			end
			movi @dw:32, apm4r.SI_SH_REG_OFFSET
			if reg:32 <u dw:32 then
				res = 0
				ret
			end
			dw:32 = reg:32
			dw:32 &= 3
			if dw:32 ~= 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += cnt64
			ndw += 2
			cnt = mem64[st + AmdPm4Stream.cap]
			if ndw >u cnt then
				res = 0
				ret
			end
			cnt = mem64[st + AmdPm4Stream.base]
			if cnt == 0 then
				res = 0
				ret
			end
			dw <<= 2
			cnt += dw
			// Compute reg_off before overwriting reg
			movi @dw:32, apm4r.SI_SH_REG_OFFSET
			reg:32 -= dw:32
			reg:32 >>= 2
			mem32[cnt + 4] = reg:32
			// Header: count = (1 + count) - 1 = count
			reg:32 = cnt64:32
			reg:32 <<= apm4r.PM4_COUNT_SHIFT
			sht:32 &= 1
			sht:32 <<= apm4r.PM4_SHADER_TYPE_SHIFT
			reg:32 |= sht:32
			movi @sht:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
			reg:32 |= sht:32
			mem32[cnt] = reg:32
			cnt += 8
			dw = 0
			while dw:32 <u cnt64:32 do
				reg:32 = mem32[vals + dw * 4]
				mem32[cnt + dw * 4] = reg:32
				dw += 1
			end
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_set_context_reg1(arg0=stream, arg1=reg_byte_off, arg2=val) -> ret0=1 ok / 0 fail
	emit_set_context_reg1:
		do
			let st @ abi.arg0, reg @ abi.arg1, val @ abi.arg2
			let dw @ abi.arg3, ndw @ abi.arg4, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			movi @scr:32, apm4r.SI_CONTEXT_REG_OFFSET
			if reg:32 <u scr:32 then
				res = 0
				ret
			end
			scr:32 = reg:32
			scr:32 &= 3
			if scr:32 ~= 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 3
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr] = scr:32
			movi @dw:32, apm4r.SI_CONTEXT_REG_OFFSET
			scr:32 = reg:32
			scr:32 -= dw:32
			scr:32 >>= 2
			mem32[ptr + 4] = scr:32
			mem32[ptr + 8] = val:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_set_uconfig_reg1(arg0=stream, arg1=reg_byte_off, arg2=val) -> ret0=1 ok / 0 fail
	emit_set_uconfig_reg1:
		do
			let st @ abi.arg0, reg @ abi.arg1, val @ abi.arg2
			let dw @ abi.arg3, ndw @ abi.arg4, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			movi @scr:32, apm4r.CIK_UCONFIG_REG_OFFSET
			if reg:32 <u scr:32 then
				res = 0
				ret
			end
			scr:32 = reg:32
			scr:32 &= 3
			if scr:32 ~= 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 3
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_UCONFIG_REG << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr] = scr:32
			movi @dw:32, apm4r.CIK_UCONFIG_REG_OFFSET
			scr:32 = reg:32
			scr:32 -= dw:32
			scr:32 >>= 2
			mem32[ptr + 4] = scr:32
			mem32[ptr + 8] = val:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_set_uconfig_reg_idx1(arg0=stream, arg1=reg_byte_off, arg2=val, arg3=index) -> ret0=1 ok / 0 fail
	emit_set_uconfig_reg_idx1:
		do
			let st @ abi.arg0, reg @ abi.arg1, val @ abi.arg2, idx @ abi.arg3
			let dw @ abi.arg4, ndw @ abi.arg5, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			movi @scr:32, apm4r.CIK_UCONFIG_REG_OFFSET
			if reg:32 <u scr:32 then
				res = 0
				ret
			end
			scr:32 = reg:32
			scr:32 &= 3
			if scr:32 ~= 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 3
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_UCONFIG_REG_INDEX << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr] = scr:32
			movi @dw:32, apm4r.CIK_UCONFIG_REG_OFFSET
			scr:32 = reg:32
			scr:32 -= dw:32
			scr:32 >>= 2
			idx:32 &= 0xf
			idx:32 <<= 28
			scr:32 |= idx:32
			mem32[ptr + 4] = scr:32
			mem32[ptr + 8] = val:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_write_data32(arg0=stream, arg1=gpu_va, arg2=val32, arg3=shader_type) -> ret0=1 ok / 0 fail
	// Emits 5-dword PKT3_WRITE_DATA (DST_SEL=MEMORY(5) | WR_CONFIRM, ME engine).
	emit_write_data32:
		do
			let st @ abi.arg0, va @ abi.arg1, val @ abi.arg2, sht @ abi.arg3
			let dw @ abi.arg4, ndw @ abi.arg5, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			scr := va
			scr &= 3
			if scr ~= 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 5
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			sht:32 &= 1
			sht:32 <<= apm4r.PM4_SHADER_TYPE_SHIFT
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (3 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_WRITE_DATA << apm4r.PM4_OPCODE_SHIFT)
			sht:32 |= scr:32
			mem32[ptr] = sht:32
			movi @scr:32, (apm4r.WRITE_DATA_DST_MEM_ASYNC << apm4r.WRITE_DATA_DST_SEL_SHIFT) | apm4r.WRITE_DATA_WR_CONFIRM | apm4r.WRITE_DATA_ENGINE_ME
			mem32[ptr + 4] = scr:32
			mem32[ptr + 8] = va:32
			scr := va
			scr >>= 32
			mem32[ptr + 12] = scr:32
			mem32[ptr + 16] = val:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_write_data64(arg0=stream, arg1=gpu_va, arg2=val64, arg3=shader_type) -> ret0=1 ok / 0 fail
	// Emits 6-dword PKT3_WRITE_DATA (DST_SEL=MEMORY(5) | WR_CONFIRM, ME engine).
	emit_write_data64:
		do
			let st @ abi.arg0, va @ abi.arg1, val @ abi.arg2, sht @ abi.arg3
			let dw @ abi.arg4, ndw @ abi.arg5, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			scr := va
			scr &= 3
			if scr ~= 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 6
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			sht:32 &= 1
			sht:32 <<= apm4r.PM4_SHADER_TYPE_SHIFT
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (4 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_WRITE_DATA << apm4r.PM4_OPCODE_SHIFT)
			sht:32 |= scr:32
			mem32[ptr] = sht:32
			movi @scr:32, (apm4r.WRITE_DATA_DST_MEM_ASYNC << apm4r.WRITE_DATA_DST_SEL_SHIFT) | apm4r.WRITE_DATA_WR_CONFIRM | apm4r.WRITE_DATA_ENGINE_ME
			mem32[ptr + 4] = scr:32
			mem32[ptr + 8] = va:32
			scr := va
			scr >>= 32
			mem32[ptr + 12] = scr:32
			mem32[ptr + 16] = val:32
			scr := val
			scr >>= 32
			mem32[ptr + 20] = scr:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_release_mem(arg0=stream, arg1=event_type, arg2=data_sel_word, arg3=gpu_va, arg4=data64, arg5=gcr_flags) -> ret0=1 ok / 0 fail
	// Emits GFX10+ 8-dword PKT3_RELEASE_MEM (count=6).
	// event_index is automatically 5 (EOP TS) for *_TS events and 6 for CS_DONE/PS_DONE.
	// data_sel_word: e.g. EOP_DATA_SEL_VALUE_32 | EOP_DST_SEL_MEM, or EOP_DATA_SEL_TIMESTAMP | EOP_DST_SEL_MEM.
	emit_release_mem:
		do
			let st @ abi.arg0, ev @ abi.arg1, dsel @ abi.arg2, va @ abi.arg3, data @ abi.arg4, gcr @ abi.arg5
			let ptr @ abi.s0, ndw @ abi.s1, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.s0, abi.s1, align 16
				if st == 0 then
					res = 0
					goto .done
				end
				t0 := va
				t0 &= 7
				if t0 ~= 0 then
					res = 0
					goto .done
				end
				t0 = mem64[st + AmdPm4Stream.dwords]
				ndw := t0
				ndw += 8
				t1 = mem64[st + AmdPm4Stream.cap]
				if ndw >u t1 then
					res = 0
					goto .done
				end
				ptr = mem64[st + AmdPm4Stream.base]
				if ptr == 0 then
					res = 0
					goto .done
				end
				t0 <<= 2
				ptr += t0

				// Header: PKT3(PKT3_RELEASE_MEM, 6, 0)
				movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (6 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_RELEASE_MEM << apm4r.PM4_OPCODE_SHIFT)
				mem32[ptr] = t0:32

				// Word 1: EVENT_TYPE | EVENT_INDEX(5 for TS, 6 for CS_DONE/PS_DONE) | gcr_flags
				t0:32 = apm4r.EVENT_INDEX_EOP
				if ev:32 == ag10r.CS_DONE then
					t0:32 = 6
				elseif ev:32 == ag10r.PS_DONE then
					t0:32 = 6
				end
				t0:32 <<= apm4r.EVENT_INDEX_SHIFT
				t1:32 = ev:32
				t1:32 &= 0x3f
				t0:32 |= t1:32
				t0:32 |= gcr:32
				mem32[ptr + 4] = t0:32

				// Word 2: data_sel / dst_sel / int_sel
				mem32[ptr + 8] = dsel:32
				// Words 3..4: address_lo, address_hi
				mem32[ptr + 12] = va:32
				t0 := va
				t0 >>= 32
				mem32[ptr + 16] = t0:32
				// Words 5..6: data_lo, data_hi
				mem32[ptr + 20] = data:32
				t0 := data
				t0 >>= 32
				mem32[ptr + 24] = t0:32
				// Word 7: int_ctxid = 0
				t0:32 = 0
				mem32[ptr + 28] = t0:32

				mem64[st + AmdPm4Stream.dwords] = ndw
				res = 1
				.done:
			end
			ret
		end

	// emit_acquire_mem(arg0=stream, arg1=gcr_cntl, arg2=shader_type | optional ACQUIRE_RENDER_TARGETS) -> ret0=1 ok / 0 fail
	// Emits GFX10+ 8-dword PKT3_ACQUIRE_MEM (count=6) covering full address space in ME.
	emit_acquire_mem:
		do
			let st @ abi.arg0, gcr @ abi.arg1, sht @ abi.arg2
			let dw @ abi.arg3, ndw @ abi.arg4, tmp @ abi.arg5, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 8
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			scr:32 = sht:32
			scr:32 &= 1
			scr:32 <<= apm4r.PM4_SHADER_TYPE_SHIFT
			movi @tmp:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (6 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_ACQUIRE_MEM << apm4r.PM4_OPCODE_SHIFT)
			scr:32 |= tmp:32
			mem32[ptr] = scr:32
			scr:32 = sht:32
			scr:32 &= apm4r.ACQUIRE_RENDER_TARGETS
			mem32[ptr + 4] = scr:32
			tmp:32 = 0
			movi @scr:32, 0xffffffff
			mem32[ptr + 8] = scr:32     // CP_COHER_SIZE
			scr:32 = 0xff
			mem32[ptr + 12] = scr:32    // CP_COHER_SIZE_HI (GFX10)
			mem32[ptr + 16] = tmp:32    // CP_COHER_BASE_LO
			mem32[ptr + 20] = tmp:32    // CP_COHER_BASE_HI
			scr:32 = 0xa
			mem32[ptr + 24] = scr:32    // POLL_INTERVAL
			mem32[ptr + 28] = gcr:32    // GCR_CNTL
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_event_write(arg0=stream, arg1=event_type, arg2=event_index, arg3=shader_type) -> ret0=1 ok / 0 fail
	emit_event_write:
		do
			let st @ abi.arg0, ev @ abi.arg1, idx @ abi.arg2, sht @ abi.arg3
			let dw @ abi.arg4, ndw @ abi.arg5, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 2
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			sht:32 &= 1
			sht:32 <<= apm4r.PM4_SHADER_TYPE_SHIFT
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_EVENT_WRITE << apm4r.PM4_OPCODE_SHIFT)
			sht:32 |= scr:32
			mem32[ptr] = sht:32
			scr:32 = ev:32
			scr:32 &= 0x3f
			sht:32 = idx:32
			sht:32 &= 0xf
			sht:32 <<= apm4r.EVENT_INDEX_SHIFT
			scr:32 |= sht:32
			mem32[ptr + 4] = scr:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_dispatch_direct(arg0=stream, arg1=gx, arg2=gy, arg3=gz, arg4=initiator) -> ret0=1 ok / 0 fail
	// Emits 5-dword PKT3_DISPATCH_DIRECT on compute shader path.
	emit_dispatch_direct:
		do
			let st @ abi.arg0, gx @ abi.arg1, gy @ abi.arg2, gz @ abi.arg3, init @ abi.arg4
			let dw @ abi.arg5, ndw @ abi.t0, ptr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			if gx:32 == 0 then
				res = 0
				ret
			end
			if gy:32 == 0 then
				res = 0
				ret
			end
			if gz:32 == 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 5
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @dw:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (3 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DISPATCH_DIRECT << apm4r.PM4_OPCODE_SHIFT) | (apm4r.PM4_SHADER_TYPE_COMPUTE << apm4r.PM4_SHADER_TYPE_SHIFT)
			mem32[ptr] = dw:32
			mem32[ptr + 4] = gx:32
			mem32[ptr + 8] = gy:32
			mem32[ptr + 12] = gz:32
			mem32[ptr + 16] = init:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_context_control(arg0=stream) -> ret0=1 ok / 0 fail
	emit_context_control:
		do
			let st @ abi.arg0, dw @ abi.arg1, ndw @ abi.arg2
			let ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 3
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_CONTEXT_CONTROL << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr] = scr:32
			movi @scr:32, 0x80000000
			mem32[ptr + 4] = scr:32
			mem32[ptr + 8] = scr:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_clear_state(arg0=stream) -> ret0=1 ok / 0 fail
	emit_clear_state:
		do
			let st @ abi.arg0, dw @ abi.arg1, ndw @ abi.arg2
			let ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 2
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_CLEAR_STATE << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr] = scr:32
			scr:32 = 0
			mem32[ptr + 4] = scr:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_draw_auto(arg0=stream, arg1=vertex_count, arg2=num_instances) -> ret0=1 ok / 0 fail
	// Emits PKT3_NUM_INSTANCES (2 dw) + PKT3_DRAW_INDEX_AUTO (3 dw) = 5 dwords.
	emit_draw_auto:
		do
			let st @ abi.arg0, vcnt @ abi.arg1, ninst @ abi.arg2
			let dw @ abi.arg3, ndw @ abi.arg4, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			if vcnt:32 == 0 then
				res = 0
				ret
			end
			if ninst:32 == 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 5
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_NUM_INSTANCES << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 0] = scr:32
			mem32[ptr + 4] = ninst:32
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_AUTO << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 8] = scr:32
			mem32[ptr + 12] = vcnt:32
			scr:32 = apm4r.DI_SRC_SEL_AUTO_INDEX
			mem32[ptr + 16] = scr:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_draw_index2(arg0=stream, arg1=idx_gpu_va, arg2=index_count, arg3=vgt_index_type(0=u16,1=u32), arg4=num_instances) -> ret0=1/0
	// Emits PKT3_NUM_INSTANCES (2 dw) + PKT3_INDEX_TYPE (2 dw) + PKT3_DRAW_INDEX_2 (6 dw) = 10 dwords.
	emit_draw_index2:
		do
			let st @ abi.arg0, va @ abi.arg1, icnt @ abi.arg2, itype @ abi.arg3, ninst @ abi.arg4
			let dw @ abi.arg5, ndw @ abi.t0, ptr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			if va == 0 then
				res = 0
				ret
			end
			if icnt:32 == 0 then
				res = 0
				ret
			end
			if ninst:32 == 0 then
				res = 0
				ret
			end
			if itype:32 >u 1 then
				res = 0
				ret
			end
			// Alignment check: 2B for u16, 4B for u32
			if itype:32 == 0 then
				dw := va
				dw &= 1
				if dw ~= 0 then
					res = 0
					ret
				end
			else
				dw := va
				dw &= 3
				if dw ~= 0 then
					res = 0
					ret
				end
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 10
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @dw:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_NUM_INSTANCES << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 0] = dw:32
			mem32[ptr + 4] = ninst:32
			movi @dw:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_INDEX_TYPE << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 8] = dw:32
			mem32[ptr + 12] = itype:32
			movi @dw:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (4 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_2 << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 16] = dw:32
			mem32[ptr + 20] = icnt:32   // max_index_count
			mem32[ptr + 24] = va:32     // idx_va_lo
			dw := va
			dw >>= 32
			mem32[ptr + 28] = dw:32     // idx_va_hi
			mem32[ptr + 32] = icnt:32   // index_count
			dw:32 = apm4r.DI_SRC_SEL_DMA
			mem32[ptr + 36] = dw:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_dma_fill32(arg0=stream, arg1=dst_gpu_va, arg2=size_bytes, arg3=fill_u32, arg4=shader_type) -> ret0=1/0
	// Emits one or more 7-dword GFX10+ PKT3_DMA_DATA constant-fill packets (CP_SYNC | SRC_DATA | DST_TC_L2).
	// Atomically rolls back stream->dwords on invalid inputs or buffer overflow.
	emit_dma_fill32:
		do
			let st @ abi.arg0, dst @ abi.arg1, rem @ abi.arg2, fval @ abi.arg3, hdr @ abi.arg4
			let chunk @ abi.arg5, saved_dw @ abi.s0, base @ abi.s1
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.s0, abi.s1, align 16
				if st == 0 then
					res = 0
					goto .done
				end
				if dst == 0 then
					res = 0
					goto .done
				end
				t0 := dst
				t0 &= 3
				if t0 ~= 0 then
					res = 0
					goto .done
				end
				if rem == 0 then
					res = 0
					goto .done
				end
				t0 := rem
				t0 &= 3
				if t0 ~= 0 then
					res = 0
					goto .done
				end
				saved_dw = mem64[st + AmdPm4Stream.dwords]
				base = mem64[st + AmdPm4Stream.base]
				if base == 0 then
					res = 0
					goto .done
				end
				hdr:32 &= 1
				hdr:32 <<= apm4r.PM4_SHADER_TYPE_SHIFT
				movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (5 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DMA_DATA << apm4r.PM4_OPCODE_SHIFT)
				hdr:32 |= t0:32

				while rem ~= 0 do
					t0 = mem64[st + AmdPm4Stream.dwords]
					t1 := t0
					t1 += 7
					chunk = mem64[st + AmdPm4Stream.cap]
					if t1 >u chunk then
						mem64[st + AmdPm4Stream.dwords] = saved_dw
						res = 0
						goto .done
					end
					movi @chunk, apm4r.DMA_DATA_MAX_CHUNK
					if rem <=u chunk then
						chunk := rem
					end
					mem64[st + AmdPm4Stream.dwords] = t1
					t0 <<= 2
					t0 += base
					mem32[t0 + 0] = hdr:32      // PKT3(PKT3_DMA_DATA, 5, shader_type)
					movi @t1:32, apm4r.DMA_DATA_CP_SYNC | apm4r.DMA_DATA_SRC_DATA | apm4r.DMA_DATA_DST_TC_L2
					mem32[t0 + 4] = t1:32
					mem32[t0 + 8] = fval:32     // src_lo = constant 32-bit fill pattern
					t1:32 = 0
					mem32[t0 + 12] = t1:32      // src_hi = 0
					mem32[t0 + 16] = dst:32     // dst_lo
					t1 := dst
					t1 >>= 32
					mem32[t0 + 20] = t1:32      // dst_hi
					mem32[t0 + 24] = chunk:32   // byte_count
					dst += chunk
					rem -= chunk
				end

				res = 1
				.done:
			end
			ret
		end

	// emit_draw_index2_only(arg0=stream, arg1=idx_gpu_va, arg2=index_count) -> ret0=1/0
	// Fast-path 6-dword PKT3_DRAW_INDEX_2 assuming NUM_INSTANCES and INDEX_TYPE are already bound.
	emit_draw_index2_only:
		do
			let st @ abi.arg0, va @ abi.arg1, icnt @ abi.arg2
			let dw @ abi.arg3, ndw @ abi.arg4, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			if va == 0 then
				res = 0
				ret
			end
			if icnt:32 == 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 6
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (4 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_2 << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 0] = scr:32
			mem32[ptr + 4] = icnt:32    // max_index_count
			mem32[ptr + 8] = va:32      // idx_va_lo
			scr := va
			scr >>= 32
			mem32[ptr + 12] = scr:32    // idx_va_hi
			mem32[ptr + 16] = icnt:32   // index_count
			scr:32 = apm4r.DI_SRC_SEL_DMA
			mem32[ptr + 20] = scr:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_pfp_sync_me(arg0=stream) -> ret0=1/0
	// Stalls PFP until ME completes prior ACQUIRE_MEM / DMA / Compute writes (required before indirect draws!).
	emit_pfp_sync_me:
		do
			let st @ abi.arg0, dw @ abi.arg1, ndw @ abi.arg2
			let ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 2
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_PFP_SYNC_ME << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 0] = scr:32
			scr:32 = 0
			mem32[ptr + 4] = scr:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_index_base(arg0=stream, arg1=idx_gpu_va, arg2=max_index_count) -> ret0=1/0
	// Emits PKT3_INDEX_BASE (3 dw) + PKT3_INDEX_BUFFER_SIZE (2 dw) = 5 dwords for indirect indexed draws.
	emit_index_base:
		do
			let st @ abi.arg0, va @ abi.arg1, mcnt @ abi.arg2
			let dw @ abi.arg3, ndw @ abi.arg4, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			if va == 0 then
				res = 0
				ret
			end
			scr := va
			scr &= 1
			if scr ~= 0 then
				res = 0
				ret
			end
			if mcnt:32 == 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 5
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_INDEX_BASE << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 0] = scr:32
			mem32[ptr + 4] = va:32
			scr := va
			scr >>= 32
			mem32[ptr + 8] = scr:32
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_INDEX_BUFFER_SIZE << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 12] = scr:32
			mem32[ptr + 16] = mcnt:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_set_base(arg0=stream, arg1=indirect_gpu_va) -> ret0=1/0
	// Emits 4-dword PKT3_SET_BASE (BASE_INDEX=1: DRAW_INDIRECT base address in GPU memory).
	emit_set_base:
		do
			let st @ abi.arg0, va @ abi.arg1
			let dw @ abi.arg2, ndw @ abi.arg3, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			if va == 0 then
				res = 0
				ret
			end
			scr := va
			scr &= 3
			if scr ~= 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 4
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_BASE << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 0] = scr:32
			scr:32 = 1
			mem32[ptr + 4] = scr:32
			mem32[ptr + 8] = va:32
			scr := va
			scr >>= 32
			mem32[ptr + 12] = scr:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_draw_index_indirect(arg0=stream, arg1=byte_off, arg2=base_vtx_sh_off, arg3=start_inst_sh_off) -> ret0=1/0
	// Emits 5-dword PKT3_DRAW_INDEX_INDIRECT reading AmdDrawIndexedIndirectCmd at (SET_BASE + byte_off).
	emit_draw_index_indirect:
		do
			let st @ abi.arg0, boff @ abi.arg1, bvtx @ abi.arg2, sinst @ abi.arg3
			let dw @ abi.arg4, ndw @ abi.arg5, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			scr:32 = boff:32
			scr:32 &= 3
			if scr:32 ~= 0 then
				res = 0
				ret
			end
			dw = mem64[st + AmdPm4Stream.dwords]
			ndw := dw
			ndw += 5
			ptr = mem64[st + AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (3 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_INDIRECT << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 0] = scr:32
			mem32[ptr + 4] = boff:32
			mem32[ptr + 8] = bvtx:32
			mem32[ptr + 12] = sinst:32
			scr:32 = apm4r.DI_SRC_SEL_DMA
			mem32[ptr + 16] = scr:32
			mem64[st + AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	end
end
