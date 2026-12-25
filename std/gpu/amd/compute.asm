// std/gpu/amd/compute.asm — Layer 1: Freestanding AMD RDNA 2/3 Compute Dispatch Emitter (Dual-Arch sysv_x64 + aapcs64)
// Dependencies: Layer 0 (pm4_regs.asm, gfx10_regs.asm), Layer 1 (pm4.asm struct AmdPm4Stream).
// Zero OS/kernel dependencies, zero hidden allocations, 0 bytes emitted on import, dual-arch pin-safe.
// All routines are contract-verified by sapphire check --contracts --target sysv_x64,aapcs64.

module_version 1, 0, 0

import "pm4_regs.asm" as apm4r
import "gfx10_regs.asm" as ag10r
import "pm4.asm" as apm4

// Dispatch flags for emit_dispatch_flags
AMD_CS_FLAG_NO_FLUSH = 1        // skip post-dispatch barrier
AMD_CS_FLAG_L1_ONLY  = 2        // GLV+GL1 inv only (keep GL2 hot)
AMD_CS_FLAG_WAVE64   = 4        // RDNA2 Wave64 dispatch (4-VGPR granularity, CS_W32_EN=0)

// Caller-owned AMD RDNA 2/3 Wave32 compute dispatch descriptor (104 bytes)
struct AmdCsDispatchDesc
	shader_gpu_va: u64          // +0   256B-aligned RDNA2/3 code GPU VA
	vgprs:         u32          // +8   VGPR count (<lbl>.FULLREGS, 8..256)
	lds_blocks:    u32          // +12  512B LDS blocks (<lbl>.CONSTVEC4S, 0..128)
	local_x:       u32          // +16  workgroup local size X (1..1024)
	local_y:       u32          // +20  workgroup local size Y (1..1024)
	local_z:       u32          // +24  workgroup local size Z (1..1024)
	grid_x:        u32          // +28  dispatch grid X (>= 1)
	grid_y:        u32          // +32  dispatch grid Y (>= 1)
	grid_z:        u32          // +36  dispatch grid Z (>= 1)
	buf_va:        u64[4]       // +40..71  4x 64-bit buffer GPU VAs (s0..s7)
	uniforms:      u32[8]       // +72..103 8x 32-bit scalar uniforms (s8..s15)
end
assert AmdCsDispatchDesc.SIZE == 104
assert AmdCsDispatchDesc.buf_va == 40
assert AmdCsDispatchDesc.uniforms == 72

if_abi none
else

	// ============================================================================
	// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64)
	// ============================================================================

	contract _pm4_event_write
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _pm4_acquire_mem
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _pm4_set_sh_reg1
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _pm4_set_sh_regs
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _pm4_dispatch_direct
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_barrier
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 32
		stack_net 0
	end

	contract emit_barrier_l1
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 32
		stack_net 0
	end

	contract emit_dispatch
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 192
		stack_net 0
	end

	contract emit_dispatch_flags
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 192
		stack_net 0
	end

	// ============================================================================
	// Portable Implementation (sysv_x64 & aapcs64)
	// ============================================================================

	region text, align=16

	// _pm4_event_write(arg0=stream, arg1=event_type, arg2=event_index, arg3=shader_type) -> ret0=1/0
	_pm4_event_write:
		do
			let st @ abi.arg0, ev @ abi.arg1, idx @ abi.arg2, sht @ abi.arg3
			let dw @ abi.arg4, ndw @ abi.arg5, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			dw = mem64[st + apm4.AmdPm4Stream.dwords]
			ndw = dw
			ndw += 2
			ptr = mem64[st + apm4.AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + apm4.AmdPm4Stream.base]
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
			mem64[st + apm4.AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// _pm4_acquire_mem(arg0=stream, arg1=gcr_cntl, arg2=shader_type) -> ret0=1/0
	_pm4_acquire_mem:
		do
			let st @ abi.arg0, gcr @ abi.arg1, sht @ abi.arg2
			let dw @ abi.arg3, ndw @ abi.arg4, tmp @ abi.arg5, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			dw = mem64[st + apm4.AmdPm4Stream.dwords]
			ndw = dw
			ndw += 8
			ptr = mem64[st + apm4.AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + apm4.AmdPm4Stream.base]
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
			tmp:32 = 0
			mem32[ptr + 4] = tmp:32
			movi @scr:32, 0xffffffff
			mem32[ptr + 8] = scr:32
			scr:32 = 0xff
			mem32[ptr + 12] = scr:32
			mem32[ptr + 16] = tmp:32
			mem32[ptr + 20] = tmp:32
			scr:32 = 0xa
			mem32[ptr + 24] = scr:32
			mem32[ptr + 28] = gcr:32
			mem64[st + apm4.AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// _pm4_set_sh_reg1(arg0=stream, arg1=reg_byte_off, arg2=val, arg3=shader_type) -> ret0=1/0
	_pm4_set_sh_reg1:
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
			dw = mem64[st + apm4.AmdPm4Stream.dwords]
			ndw = dw
			ndw += 3
			ptr = mem64[st + apm4.AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + apm4.AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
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
			mem64[st + apm4.AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// _pm4_set_sh_regs(arg0=stream, arg1=reg_byte_off, arg2=vals, arg3=count, arg4=shader_type) -> ret0=1/0
	_pm4_set_sh_regs:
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
			dw = mem64[st + apm4.AmdPm4Stream.dwords]
			ndw = dw
			ndw += cnt64
			ndw += 2
			cnt = mem64[st + apm4.AmdPm4Stream.cap]
			if ndw >u cnt then
				res = 0
				ret
			end
			cnt = mem64[st + apm4.AmdPm4Stream.base]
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
			// Header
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
			mem64[st + apm4.AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// _pm4_dispatch_direct(arg0=stream, arg1=gx, arg2=gy, arg3=gz, arg4=initiator) -> ret0=1/0
	_pm4_dispatch_direct:
		do
			let st @ abi.arg0, gx @ abi.arg1, gy @ abi.arg2, gz @ abi.arg3, init @ abi.arg4
			let dw @ abi.arg5, ndw @ abi.t0, ptr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			dw = mem64[st + apm4.AmdPm4Stream.dwords]
			ndw = dw
			ndw += 5
			ptr = mem64[st + apm4.AmdPm4Stream.cap]
			if ndw >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + apm4.AmdPm4Stream.base]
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
			mem64[st + apm4.AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_barrier(arg0=AmdPm4Stream*) -> ret0=1 ok / 0 fail
	// Emits CS_PARTIAL_FLUSH + full GLV/GL1/GL2 writeback & invalidate on compute ring.
	emit_barrier:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let st @ abi.s0, res @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					res = 0
					goto .done
				end
				st = a0
				a1 = ag10r.CS_PARTIAL_FLUSH
				a2 = apm4r.EVENT_INDEX_PARTIAL_FLUSH
				a3 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke _pm4_event_write
				if res == 0 then
					goto .done
				end
				a0 = st
				movi @a1:32, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
				a2 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke _pm4_acquire_mem
				.done:
			end
			ret
		end

	// emit_barrier_l1(arg0=AmdPm4Stream*) -> ret0=1 ok / 0 fail
	// Emits CS_PARTIAL_FLUSH + GLV/GL1 invalidate only (keeps intermediate GPU buffers hot in GL2!).
	emit_barrier_l1:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let st @ abi.s0, res @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					res = 0
					goto .done
				end
				st = a0
				a1 = ag10r.CS_PARTIAL_FLUSH
				a2 = apm4r.EVENT_INDEX_PARTIAL_FLUSH
				a3 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke _pm4_event_write
				if res == 0 then
					goto .done
				end
				a0 = st
				movi @a1:32, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV
				a2 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke _pm4_acquire_mem
				.done:
			end
			ret
		end

	// emit_dispatch(arg0=AmdPm4Stream*, arg1=AmdCsDispatchDesc*) -> ret0=1 ok / 0 fail
	// Atomically rolls back stream->dwords if any packet overflows capacity.
	emit_dispatch:
		do
			let a2 @ abi.arg2
			a2 = 0
			tail_invoke emit_dispatch_flags
		end

	// emit_dispatch_flags(arg0=AmdPm4Stream*, arg1=AmdCsDispatchDesc*, arg2=flags) -> ret0=1 ok / 0 fail
	// flags: bit0=NO_FLUSH (skip barrier), bit1=L1_ONLY (GLV+GL1 inv, keep L2 hot), bit2=WAVE64 (4-VGPR gran, CS_W32_EN=0).
	emit_dispatch_flags:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let st @ abi.s0, desc @ abi.s1, saved_dw @ abi.s2, flg @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(regs: u32[16]), align 16
				if a0 == 0 then
					res = 0
					goto .done
				end
				if a1 == 0 then
					res = 0
					goto .done
				end
				st = a0
				desc = a1
				flg:32 = a2:32
				saved_dw = mem64[st + apm4.AmdPm4Stream.dwords]

				// Validate shader VA (256B aligned, nonzero), vgprs, lds_blocks, local & grid dims
				t0 = mem64[desc + AmdCsDispatchDesc.shader_gpu_va]
				if t0 == 0 then
					goto .fail_rb
				end
				t0 &= 255
				if t0 ~= 0 then
					goto .fail_rb
				end
				t0:32 = mem32[desc + AmdCsDispatchDesc.vgprs]
				if t0:32 == 0 then
					goto .fail_rb
				end
				if t0:32 >u 256 then
					goto .fail_rb
				end
				t0:32 = mem32[desc + AmdCsDispatchDesc.lds_blocks]
				if t0:32 >u 128 then
					goto .fail_rb
				end
				t0:32 = mem32[desc + AmdCsDispatchDesc.local_x]
				if t0:32 == 0 then
					goto .fail_rb
				end
				t1:32 = mem32[desc + AmdCsDispatchDesc.local_y]
				if t1:32 == 0 then
					goto .fail_rb
				end
				t0 *= t1
				if t0 >u 1024 then
					goto .fail_rb
				end
				t1:32 = mem32[desc + AmdCsDispatchDesc.local_z]
				if t1:32 == 0 then
					goto .fail_rb
				end
				t0 *= t1
				if t0 >u 1024 then
					goto .fail_rb
				end
				t0:32 = mem32[desc + AmdCsDispatchDesc.grid_x]
				if t0:32 == 0 then
					goto .fail_rb
				end
				t0:32 = mem32[desc + AmdCsDispatchDesc.grid_y]
				if t0:32 == 0 then
					goto .fail_rb
				end
				t0:32 = mem32[desc + AmdCsDispatchDesc.grid_z]
				if t0:32 == 0 then
					goto .fail_rb
				end

				// 1. Pre-dispatch cache acquire:
				//    - Default (flg == 0): flush/invalidate I/K/V/L1 and writeback+invalidate GL2 (never discard dirty GL2 lines).
				//    - L1_ONLY (bit1) / NO_FLUSH (bit0): keep GL2 + shader I-cache hot when chaining dispatches.
				t0:32 = flg:32
				t0:32 &= 3
				if t0:32 == 0 then
					a0 = st
					movi @a1:32, apm4r.GCR_GLI_INV_ALL | apm4r.GCR_GLK_INV | apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
					a2 = apm4r.PM4_SHADER_TYPE_COMPUTE
					invoke _pm4_acquire_mem
					if res == 0 then
						goto .fail_rb
					end
				end

				// 2. COMPUTE_PGM_LO / HI (va >> 8)
				t0 = mem64[desc + AmdCsDispatchDesc.shader_gpu_va]
				t0 >>= 8
				addr_stack @a2, frame.regs
				mem32[a2 + 0] = t0:32
				t0 >>= 32
				t0:32 &= 0xff
				mem32[a2 + 4] = t0:32
				a0 = st
				movi @a1:32, ag10r.COMPUTE_PGM_LO
				a3 = 2
				a4 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke _pm4_set_sh_regs
				if res == 0 then
					goto .fail_rb
				end

				// 3. COMPUTE_PGM_RSRC1 & COMPUTE_PGM_RSRC2
				t0:32 = mem32[desc + AmdCsDispatchDesc.vgprs]
				t1:32 = flg:32
				t1:32 &= AMD_CS_FLAG_WAVE64
				if t1:32 ~= 0 then
					// Wave64: 4-VGPR granularity ((vgprs + 3) >> 2) - 1, clamped 0..63
					t0:32 += 3
					t0:32 >>= 2
					t0:32 -= 1
					if t0:32 >u 63 then
						t0:32 = 63
					end
				else
					// Wave32: 8-VGPR granularity ((vgprs + 7) >> 3) - 1
					t0:32 += 7
					t0:32 >>= 3
					t0:32 -= 1
					t0:32 &= 0x3f
				end
				movi @t1:32, (0xc0 << ag10r.COMPUTE_PGM_RSRC1_FLOAT_MODE_SHIFT) | ag10r.COMPUTE_PGM_RSRC1_WGP_MODE_MASK | ag10r.COMPUTE_PGM_RSRC1_MEM_ORDERED_MASK | ag10r.COMPUTE_PGM_RSRC1_FWD_PROGRESS_MASK
				t0:32 |= t1:32
				addr_stack @a2, frame.regs
				mem32[a2 + 0] = t0:32

				t0:32 = mem32[desc + AmdCsDispatchDesc.lds_blocks]
				t0:32 &= 0x1ff
				t0:32 <<= ag10r.COMPUTE_PGM_RSRC2_LDS_SIZE_SHIFT
				movi @t1:32, (16 << ag10r.COMPUTE_PGM_RSRC2_USER_SGPR_SHIFT) | ag10r.COMPUTE_PGM_RSRC2_TGID_X_EN_MASK | ag10r.COMPUTE_PGM_RSRC2_TGID_Y_EN_MASK | ag10r.COMPUTE_PGM_RSRC2_TGID_Z_EN_MASK | (2 << ag10r.COMPUTE_PGM_RSRC2_TIDIG_COMP_CNT_SHIFT)
				t0:32 |= t1:32
				mem32[a2 + 4] = t0:32
				a0 = st
				movi @a1:32, ag10r.COMPUTE_PGM_RSRC1
				a3 = 2
				a4 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke _pm4_set_sh_regs
				if res == 0 then
					goto .fail_rb
				end

				// 4. COMPUTE_PGM_RSRC3 = 0, COMPUTE_RESOURCE_LIMITS = 0, COMPUTE_TMPRING_SIZE = 0
				a0 = st
				movi @a1:32, ag10r.COMPUTE_PGM_RSRC3
				a2 = 0
				a3 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke _pm4_set_sh_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 = st
				movi @a1:32, ag10r.COMPUTE_RESOURCE_LIMITS
				a2 = 0
				a3 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke _pm4_set_sh_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 = st
				movi @a1:32, ag10r.COMPUTE_TMPRING_SIZE
				a2 = 0
				a3 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke _pm4_set_sh_reg1
				if res == 0 then
					goto .fail_rb
				end

				// 5. COMPUTE_START_X/Y/Z = 0, COMPUTE_NUM_THREAD_X/Y/Z = local_x/y/z
				addr_stack @a2, frame.regs
				t0:32 = 0
				mem32[a2 + 0] = t0:32
				mem32[a2 + 4] = t0:32
				mem32[a2 + 8] = t0:32
				t0:32 = mem32[desc + AmdCsDispatchDesc.local_x]
				mem32[a2 + 12] = t0:32
				t0:32 = mem32[desc + AmdCsDispatchDesc.local_y]
				mem32[a2 + 16] = t0:32
				t0:32 = mem32[desc + AmdCsDispatchDesc.local_z]
				mem32[a2 + 20] = t0:32
				a0 = st
				movi @a1:32, ag10r.COMPUTE_START_X
				a3 = 6
				a4 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke _pm4_set_sh_regs
				if res == 0 then
					goto .fail_rb
				end

				// 6. COMPUTE_USER_DATA_0..15 (buf_va[0..3] in s0..s7 + uniforms[0..7] in s8..s15 = 16 dwords at desc+40)
				a0 = st
				movi @a1:32, ag10r.COMPUTE_USER_DATA_0
				a2 = desc
				a2 += AmdCsDispatchDesc.buf_va
				a3 = 16
				a4 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke _pm4_set_sh_regs
				if res == 0 then
					goto .fail_rb
				end

				// 7. PKT3_DISPATCH_DIRECT (Wave32: 0x8005 with CS_W32_EN; Wave64: 0x0005 without CS_W32_EN)
				a0 = st
				a1:32 = mem32[desc + AmdCsDispatchDesc.grid_x]
				a2:32 = mem32[desc + AmdCsDispatchDesc.grid_y]
				a3:32 = mem32[desc + AmdCsDispatchDesc.grid_z]
				t0:32 = flg:32
				t0:32 &= AMD_CS_FLAG_WAVE64
				if t0:32 ~= 0 then
					movi @a4:32, ag10r.COMPUTE_DISPATCH_INITIATOR_COMPUTE_SHADER_EN_MASK | ag10r.COMPUTE_DISPATCH_INITIATOR_FORCE_START_AT_000_MASK
				else
					movi @a4:32, ag10r.COMPUTE_DISPATCH_INITIATOR_COMPUTE_SHADER_EN_MASK | ag10r.COMPUTE_DISPATCH_INITIATOR_FORCE_START_AT_000_MASK | ag10r.COMPUTE_DISPATCH_INITIATOR_CS_W32_EN_MASK
				end
				invoke _pm4_dispatch_direct
				if res == 0 then
					goto .fail_rb
				end

				// 8. Select barrier mode: bit0=NO_FLUSH, bit1=L1_ONLY (L2 hot!), 0=full GL2 WB+INV
				t0:32 = flg:32
				t0:32 &= 1
				if t0:32 ~= 0 then
					res = 1
					goto .done
				end
				a0 = st
				t0:32 = flg:32
				t0:32 &= 2
				if t0:32 ~= 0 then
					invoke emit_barrier_l1
				else
					invoke emit_barrier
				end
				if res == 0 then
					goto .fail_rb
				end
				res = 1
				goto .done

				.fail_rb:
				mem64[st + apm4.AmdPm4Stream.dwords] = saved_dw
				res = 0
				.done:
			end
			ret
		end

	end
end
