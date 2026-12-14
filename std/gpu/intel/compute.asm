// std/gpu/intel/compute.asm — Layer 1: Freestanding Intel Gen8..Xe3 Compute Dispatch & State Builder
// Dependencies: Layer 0 (std/gpu/types.asm, std/gpu/intel/mi_regs.asm), Layer 1 (std/gpu/intel/cmd.asm).
// Strictly freestanding: 0 OS imports, 0 syscalls, 0 bytes emitted on import, dual-arch pin-safe.

module_version 1, 0, 0

import "../types.asm" as gt
import "mi_regs.asm" as mi
import "cmd.asm" as icmd

SURFACE_STATE_STRIDE = 64
BINDING_TABLE_ALIGN  = 32
IDD_FLAG_BARRIER     = 1 << 16
IDD_REG_COUNT_SHIFT  = 20

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function mocs_for_gen(gen: u32): u32
contract mocs_for_gen
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function pat_for_gen(gen: u32): u32
contract pat_for_gen
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function slm_enum_for_gen(slm_bytes: u32, gen: u32): u32
contract slm_enum_for_gen
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_surface_state(out_state: *u8, gpu_va: u64, size_bytes: u32, mocs: u32): i64
contract write_surface_state
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_binding_table(out_table: *u32, base_surface_off: u32, count: u32): i64
contract write_binding_table
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function write_interface_descriptor_gen(out_desc: *u8, kernel_off: u64, binding_table_off: u32, threads_per_tg: u32, slm_bytes: u32, gen_and_flags: u32): i64
contract write_interface_descriptor_gen
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function write_interface_descriptor(out_desc: *u8, kernel_off: u64, binding_table_off: u32, threads_per_tg: u32, slm_bytes: u32): i64
contract write_interface_descriptor
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function emit_pipeline_select(stream: *u8): i64
contract emit_pipeline_select
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_cfe_state(stream: *u8, max_threads: u32, scratch_bytes: u32): i64
contract emit_cfe_state
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_dispatch_gen(stream: *u8, desc: *const u8, emit_flush: u32, gen: u32): i64
contract emit_dispatch_gen
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function emit_dispatch(stream: *u8, desc: *const u8, emit_flush: u32): i64
contract emit_dispatch
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// ============================================================================
// Portable Implementation (0 bytes emitted until caller writes `emit compute.text`)
// ============================================================================

region text, align=16

// Returns the platform write-back (WB) MOCS table index for a given IntelGen.
// Gen8 Broadwell uses raw 6-bit MOCS value 0x3c (0x3c << 1 = 0x78: WB | L3+LLC/eLLC).
mocs_for_gen:
	do
		let gen @ abi.arg0, t0 @ abi.t0, res @ abi.ret0
		movi @t0, 0xffffffff
		gen = gen & t0
		if gen <u mi.IntelGen.GEN9 then
			res = 0x3c
		elseif gen <u mi.IntelGen.GEN12 then
			res = mi.MOCS_GEN9_WB
		elseif gen <u mi.IntelGen.GEN125 then
			res = mi.MOCS_GEN12_WB
		elseif gen == mi.IntelGen.GEN127 then
			res = mi.MOCS_MTL_WB
		elseif gen <u mi.IntelGen.XE2 then
			res = mi.MOCS_DG2_WB
		else
			res = mi.MOCS_XE2_WB
		end
		ret
	end

// Returns the platform coherent Xe VM_BIND PAT index for a given IntelGen.
pat_for_gen:
	do
		let gen @ abi.arg0, t0 @ abi.t0, res @ abi.ret0
		movi @t0, 0xffffffff
		gen = gen & t0
		if gen <u mi.IntelGen.GEN125 then
			res = mi.PAT_GEN12_COH
		elseif gen == mi.IntelGen.GEN127 then
			res = mi.PAT_MTL_COH
		elseif gen <u mi.IntelGen.XE2 then
			res = mi.PAT_DG2_COH
		else
			res = mi.PAT_XE2_COH
		end
		ret
	end

// Encodes Shared Local Memory size in bytes to the hardware IDD SharedLocalMemorySize enum:
//   Gen8 (<90): linear 4KB powers-of-two (0=0K, 1=4K, 2=8K, 4=16K, 8=32K, 16=64K).
//   Gen9..Xe3 (>=90): logarithmic (0=0K, 1=1K, 2=2K, 3=4K, 4=8K, 5=16K, 6=32K, 7=64K;
//                     Xe2/Xe3 also supports 10=96K, 11=128K).
slm_enum_for_gen:
	do
		let slm @ abi.arg0, gen @ abi.arg1, t0 @ abi.t0, res @ abi.ret0
		movi @t0, 0xffffffff
		slm = slm & t0
		gen = gen & t0
		if slm == 0 then
			res = 0
			ret
		end
		slm = slm - 1
		slm = slm >> 10
		if gen <u mi.IntelGen.GEN9 then
			if slm <=u 3 then
				res = 1
			elseif slm <=u 7 then
				res = 2
			elseif slm <=u 15 then
				res = 4
			elseif slm <=u 31 then
				res = 8
			else
				res = 16
			end
			ret
		end
		if slm == 0 then
			res = 1
		elseif slm <=u 1 then
			res = 2
		elseif slm <=u 3 then
			res = 3
		elseif slm <=u 7 then
			res = 4
		elseif slm <=u 15 then
			res = 5
		elseif slm <=u 31 then
			res = 6
		elseif slm <=u 63 then
			res = 7
		elseif gen >=u mi.IntelGen.XE2 then
			if slm <=u 95 then
				res = 10
			else
				res = 11
			end
		else
			res = 7
		end
		ret
	end

// Builds a 64-byte Gen12/Xe RENDER_SURFACE_STATE for a RAW storage buffer.
write_surface_state:
	do
		let out @ abi.arg0, va @ abi.arg1, sz @ abi.arg2, mocs @ abi.arg3, idx @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if out == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		movi @t0, 0xffffffff
		sz = sz & t0
		if sz == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		// Zero all 16 dwords
		idx = 0
		t0 = 0
		while idx <u 16 do
			mem32[out + idx * 4] = t0
			idx = idx + 1
		end

		// DW0: SURFTYPE_BUFFER | SURF_FMT_RAW
		movi @t0, mi.SURF_TYPE_BUFFER | mi.SURF_FMT_RAW
		mem32[out + mi.RenderSurfaceState.dw0] = t0

		// DW1: MOCS in bits [30:25]
		t0 := mocs
		t0 = t0 & 0x3f
		t0 = t0 << 25
		mem32[out + mi.RenderSurfaceState.dw1] = t0

		// Size-1 split across Gen12/Xe buffer dimensions:
		//   DW2[13:0]  = width  = (sz - 1) & 0x7f
		//   DW2[29:16] = height = ((sz - 1) >> 7) & 0x3fff
		//   DW3[31:21] = depth  = ((sz - 1) >> 21) & 0x7ff
		t1 := sz
		t1 = t1 - 1
		t0 := t1
		t0 = t0 & 0x7f
		idx := t1
		idx = idx >> 7
		idx = idx & 0x3fff
		idx = idx << 16
		t0 = t0 | idx
		mem32[out + mi.RenderSurfaceState.dw2] = t0

		t0 := t1
		t0 = t0 >> 21
		t0 = t0 & 0x7ff
		t0 = t0 << 21
		mem32[out + mi.RenderSurfaceState.dw3] = t0

		// DW8..DW9: 64-bit Surface Base Address
		mem32[out + mi.RenderSurfaceState.dw8] = va
		t0 := va
		t0 = t0 >> 32
		mem32[out + mi.RenderSurfaceState.dw9] = t0

		res = gt.GPU_OK
		ret
	end

// Writes `count` binding table entries (each 32-bit surface state offset, 64B aligned & stride).
write_binding_table:
	do
		let out @ abi.arg0, base_off @ abi.arg1, cnt @ abi.arg2, idx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if out == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		movi @t0, 0xffffffff
		base_off = base_off & t0
		cnt = cnt & t0
		t1 := base_off
		t1 = t1 & 63
		if t1 ~= 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		idx = 0
		t0 := base_off
		while idx <u cnt do
			mem32[out + idx * 4] = t0
			t0 = t0 + SURFACE_STATE_STRIDE
			idx = idx + 1
		end
		res = gt.GPU_OK
		ret
	end

// Builds a Gen-aware 32-byte INTERFACE_DESCRIPTOR_DATA record.
// gen_and_flags: low 16 bits = IntelGen (80..300), bit 16 = IDD_FLAG_BARRIER.
//   Gen8/Gen9/Gen12.0 (<=120): 48-bit KernelStartPointer (DW0[31:6], DW1[15:0]), BT in DW4[15:5],
//     CURBE Read Length = 1 in DW5[31:16], Threads/SLM/Barrier in DW6, CrossThreadReadLen = 9 in DW7[7:0].
//   Gen12.5/Xe2/Xe3 (>=125): 32-bit KernelStartPointer (DW0[31:6]), BT in DW4[20:5],
//     Threads/SLM/Barrier in DW5, Xe3 RegistersPerThread=3 (128 GRFs) in DW2[30:26].
write_interface_descriptor_gen:
	do
		let p_out @ abi.arg0, p_kern @ abi.arg1, p_bt @ abi.arg2
		let p_thr @ abi.arg3, p_slm @ abi.arg4, p_gf @ abi.arg5
		let out @ abi.s0, kern @ abi.s1, bt @ abi.s2, thr @ abi.s3, gf @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			if p_out == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			movi @t0, 0xffffffff
			p_bt = p_bt & t0
			p_thr = p_thr & t0
			p_slm = p_slm & t0
			p_gf = p_gf & t0
			t1 := p_kern
			t1 = t1 & 63
			if t1 ~= 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			t1 := p_bt
			t1 = t1 & 31
			if t1 ~= 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			out := p_out
			kern := p_kern
			bt := p_bt
			thr := p_thr
			gf := p_gf

			// Compute generation-appropriate SLM enum in res
			p_out := p_slm
			p_kern := gf
			p_kern = p_kern & 0xffff
			invoke slm_enum_for_gen

			t1 := gf
			t1 = t1 & 0xffff
			if t1 <=u mi.IntelGen.GEN12 then
				// Gen8 / Gen9 / Gen12.0 layout
				t0 := kern
				t0 = t0 & -64
				mem32[out + mi.InterfaceDescriptor.kernel_start_lo] = t0
				t0 := kern
				t0 = t0 >> 32
				t0 = t0 & 0xffff
				mem32[out + mi.InterfaceDescriptor.kernel_start_hi] = t0
				t0 = 0
				mem32[out + mi.InterfaceDescriptor.dw2] = t0
				mem32[out + mi.InterfaceDescriptor.sampler_state_ptr] = t0
				t0 := bt
				movi @t1, 0xffe0
				t0 = t0 & t1
				mem32[out + mi.InterfaceDescriptor.binding_table_ptr] = t0
				// DW5: CURBE Read Length = 1 in [31:16]
				movi @t0, 1 << 16
				mem32[out + mi.InterfaceDescriptor.dw5] = t0
				// DW6: Threads[9:0] | SLM[20:16] | BarrierEnable[21]
				t0 := thr
				t0 = t0 & 0x3ff
				res = res & 0x1f
				res = res << 16
				t0 = t0 | res
				t1 := gf
				t1 = t1 & IDD_FLAG_BARRIER
				if t1 ~= 0 then
					movi @t1, 1 << 21
					t0 = t0 | t1
				end
				mem32[out + mi.InterfaceDescriptor.dw6] = t0
				// DW7: Cross-Thread Constant Data Read Length = 9 in [7:0]
				t0 = 9
				mem32[out + mi.InterfaceDescriptor.dw7] = t0
			else
				// Gen12.5 / Xe2 / Xe3 layout
				t0 := kern
				t0 = t0 & -64
				mem32[out + mi.InterfaceDescriptor.kernel_start_lo] = t0
				t0 = 0
				mem32[out + mi.InterfaceDescriptor.kernel_start_hi] = t0
				if t1 >=u mi.IntelGen.XE3 then
					p_bt := gf
					p_bt = p_bt >> IDD_REG_COUNT_SHIFT
					p_bt = p_bt & 0xfff
					if p_bt == 0 then
						t0 = 3
					else
						t0 := p_bt
						t0 = t0 + 31
						t0 = t0 >> 5
						t0 = t0 - 1
						if t0 >u 31 then
							t0 = 31
						end
					end
					t0 = t0 << 26
				else
					t0 = 0
				end
				mem32[out + mi.InterfaceDescriptor.dw2] = t0
				t0 = 0
				mem32[out + mi.InterfaceDescriptor.sampler_state_ptr] = t0
				t0 := bt
				movi @p_bt, 0x1fffe0
				t0 = t0 & p_bt
				mem32[out + mi.InterfaceDescriptor.binding_table_ptr] = t0
				// DW5: Threads[9:0] | SLM[20:16] | BarrierEnable[21] (Gen12.5) | NumberOfBarriers[30:28]
				t0 := thr
				t0 = t0 & 0x3ff
				res = res & 0x1f
				res = res << 16
				t0 = t0 | res
				p_bt := gf
				p_bt = p_bt & IDD_FLAG_BARRIER
				if p_bt ~= 0 then
					if t1 <u mi.IntelGen.XE2 then
						movi @p_bt, (1 << 21) | (1 << 28)
					else
						movi @p_bt, 1 << 28
					end
					t0 = t0 | p_bt
				end
				mem32[out + mi.InterfaceDescriptor.dw5] = t0
				t0 = 0
				mem32[out + mi.InterfaceDescriptor.dw6] = t0
				mem32[out + mi.InterfaceDescriptor.dw7] = t0
			end
			res = gt.GPU_OK
			.done:
		end
		ret
	end

// Builds a 32-byte Gen12.5 INTERFACE_DESCRIPTOR_DATA record (logarithmic SLM).
write_interface_descriptor:
	do
		let gf @ abi.arg5
		gf = mi.IntelGen.GEN125
		tail_invoke write_interface_descriptor_gen
	end

// Emits 1-dword PIPELINE_SELECT (GPGPU/Compute).
emit_pipeline_select:
	do
		let st @ abi.arg0, val @ abi.arg1
		movi @val, mi.CMD_PIPELINE_SELECT_GPGPU
		tail_invoke icmd.emit_dword
	end

// Emits 6-dword Gen12/Xe CFE_STATE packet atomically (DW1[9:0] MBZ masked).
emit_cfe_state:
	do
		let st @ abi.arg0, max_thr @ abi.arg1, scratch @ abi.arg2, base @ abi.arg3
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		movi @cap, 0xffffffff
		max_thr = max_thr & cap
		scratch = scratch & cap
		cur = mem64[st + icmd.BatchStream.dwords]
		cap = mem64[st + icmd.BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 6 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + icmd.BatchStream.base]
		movi @cap, mi.CMD_CFE_STATE_HDR
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW1: ScratchSpaceBuffer[31:10] (bits [9:0] MBZ)
		cap := scratch
		cap = cap & -1024
		mem32[base + cur * 4] = cap
		cur = cur + 1
		cap = 0
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW3: Maximum Number of Threads in bits [31:16]
		cap := max_thr
		cap = cap & 0xffff
		cap = cap << 16
		mem32[base + cur * 4] = cap
		cur = cur + 1
		cap = 0
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem64[st + icmd.BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

// Emits Gen-aware compute dispatch sequence atomically (restores BatchStream.dwords on overflow):
//   gen < 200: emits PIPELINE_SELECT(GPGPU) (omitted on Xe2/Xe3 where PIPELINE_SELECT is removed).
//   gen >= 125: STATE_COMPUTE_MODE + CFE_STATE + COMPUTE_WALKER (39 dw Gen12.5, 40 dw Xe2/Xe3).
//   gen <= 120: MEDIA_VFE_STATE + MEDIA_STATE_FLUSH.
//   emit_flush != 0: Gen-aware PIPE_CONTROL compute flush.
emit_dispatch_gen:
	do
		let p_st @ abi.arg0, p_desc @ abi.arg1, p_flush @ abi.arg2, p_gen @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let st @ abi.s0, desc @ abi.s1, flg @ abi.s2, gen @ abi.s3, saved_dw @ abi.s4
		let t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			if p_st == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_desc == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			movi @t0, 0xffffffff
			p_gen = p_gen & t0
			st := p_st
			desc := p_desc
			flg := p_flush
			gen := p_gen
			saved_dw = mem64[st + icmd.BatchStream.dwords]

			if gen <u mi.IntelGen.XE2 then
				p_st := st
				if gen <u mi.IntelGen.GEN9 then
					movi @p_desc, mi.CMD_PIPELINE_SELECT_GPGPU_GEN8
				else
					movi @p_desc, mi.CMD_PIPELINE_SELECT_GPGPU
				end
				invoke icmd.emit_dword
				if res ~= 0 then
					goto .rollback
				end
			end

			if gen >=u mi.IntelGen.GEN125 then
				p_st := st
				p_desc := gen
				invoke icmd.emit_state_compute_mode
				if res ~= 0 then
					goto .rollback
				end

				p_st := st
				p_desc = 64
				p_flush = 0
				invoke emit_cfe_state
				if res ~= 0 then
					goto .rollback
				end

				p_st := st
				p_desc := desc
				p_flush := gen
				invoke icmd.emit_compute_walker_gen
				if res ~= 0 then
					goto .rollback
				end
			else
				p_st := st
				p_desc = 64
				p_flush = 1
				p_gen = 10
				a4 = 0
				invoke icmd.emit_media_vfe_state
				if res ~= 0 then
					goto .rollback
				end

				p_st := st
				invoke icmd.emit_media_state_flush
				if res ~= 0 then
					goto .rollback
				end
			end

			if flg ~= 0 then
				p_st := st
				movi @p_desc, mi.PC_COMPUTE_FLUSH_FLAGS
				p_flush = 0
				p_gen = 0
				a4 = 0
				a5 := gen
				invoke icmd.emit_pipe_control_gen
				if res ~= 0 then
					goto .rollback
				end
			end

			res = gt.GPU_OK
			goto .done

			.rollback:
			mem64[st + icmd.BatchStream.dwords] = saved_dw
			.done:
		end
		ret
	end

// Emits PIPELINE_SELECT(GPGPU) + CFE_STATE + COMPUTE_WALKER + optional post-dispatch PIPE_CONTROL.
// Atomic: restores BatchStream.dwords on any error/overflow.
emit_dispatch:
	do
		let p_st @ abi.arg0, p_desc @ abi.arg1, p_flush @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let st @ abi.s0, desc @ abi.s1, flg @ abi.s2, saved_dw @ abi.s3
		let res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
			if p_st == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_desc == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			st := p_st
			desc := p_desc
			flg := p_flush
			saved_dw = mem64[st + icmd.BatchStream.dwords]

			invoke emit_pipeline_select
			if res ~= 0 then
				goto .rollback
			end

			p_st := st
			p_desc = 64
			p_flush = 0
			invoke emit_cfe_state
			if res ~= 0 then
				goto .rollback
			end

			p_st := st
			p_desc := desc
			invoke icmd.emit_compute_walker
			if res ~= 0 then
				goto .rollback
			end

			if flg ~= 0 then
				p_st := st
				movi @p_desc, mi.PC_COMPUTE_FLUSH_FLAGS
				p_flush = 0
				a3 = 0
				a4 = 0
				invoke icmd.emit_pipe_control
				if res ~= 0 then
					goto .rollback
				end
			end

			res = gt.GPU_OK
			goto .done

			.rollback:
			mem64[st + icmd.BatchStream.dwords] = saved_dw
			.done:
		end
		ret
	end

end
