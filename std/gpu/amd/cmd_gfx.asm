// std/gpu/amd/cmd_gfx.asm — Layer 1: Unified Zero-Cost 3D Graphics Command Encoder for AMD RDNA 2/3 (Dual-Arch sysv_x64 + aapcs64)
// Dependencies: Layer 0 (types.asm, pm4_regs.asm, gfx10_regs.asm), Layer 1 (pm4.asm, gfx.asm).
// Zero OS/kernel dependencies; 0 bytes emitted on import, pin-safe; 0 runtime struct marshalling (GpuRenderPass
// and GpuViewport match AmdGfxDrawDesc and AmdGfxViewport byte-for-byte!).
// All routines are 100% contract-verified by sapphire check --target sysv_x64,aapcs64.

module_version 1, 0, 0

if_abi linux

	import "../types.asm" as gt
	import "pm4_regs.asm" as apm4r
	import "gfx10_regs.asm" as ag10r
	import "pm4.asm" as apm4
	import "gfx.asm" as agfx

	// ============================================================================
	// Machine-Checkable Contracts (Portable Linux sysv_x64 & aapcs64)
	// ============================================================================

	contract tex_write_desc
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 32
		stack_net 0
	end

	contract begin_pass
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	contract set_viewport
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	contract bind_index_buf
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract bind_fs_tex
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract bind_vs_vb
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract bind_vs_buf
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract bind_fs_buf
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract draw_fast
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract draw_indirect
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract end_pass
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	contract gfx_timestamp
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	contract barrier_indirect
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=16

	// tex_write_desc(arg0=AmdGfxTexSlot* out_slot, arg1=GpuTexDesc* tex) -> ret0=GPU_OK/-err
	tex_write_desc:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let res @ abi.ret0
			frame save abi.lr, align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				a2:32 = mem32[a1 + gt.GpuTexDesc.width]
				a3:32 = mem32[a1 + gt.GpuTexDesc.height]
				a4:32 = mem32[a1 + gt.GpuTexDesc.filter]
				a5:32 = mem32[a1 + gt.GpuTexDesc.wrap]
				a1 = mem64[a1 + gt.GpuTexDesc.gpu_va]
				invoke agfx.write_tex_desc
				if res == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// begin_pass(arg0=GpuCmdBuf* cb, arg1=GpuRenderPass* pass) -> ret0=GPU_OK/-err
	// Zero struct translation: GpuRenderPass has exact byte parity with AmdGfxDrawDesc!
	begin_pass:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(s: apm4.AmdPm4Stream), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				cb := a0
				t0:32 = mem32[cb + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end

				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				addr_stack @a0, frame.s
				invoke agfx.emit_draw
				if res == 0 then
					t0:32 = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = t0:32
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// set_viewport(arg0=GpuCmdBuf* cb, arg1=GpuViewport* vp) -> ret0=GPU_OK/-err
	set_viewport:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(s: apm4.AmdPm4Stream), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				cb := a0
				t0:32 = mem32[cb + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end

				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				addr_stack @a0, frame.s
				invoke agfx.emit_viewport
				if res == 0 then
					t0:32 = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = t0:32
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// bind_index_buf(arg0=GpuCmdBuf* cb, arg1=idx_gpu_va, arg2=idx_count) -> ret0=GPU_OK/-err
	bind_index_buf:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(s: apm4.AmdPm4Stream), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				cb := a0
				t0:32 = mem32[cb + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end

				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				addr_stack @a0, frame.s
				invoke apm4.emit_index_base
				if res == 0 then
					t0:32 = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = t0:32
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// draw_fast(arg0=GpuCmdBuf* cb, arg1=vs_unif_va, arg2=fs_unif_va, arg3=count, arg4=idx_va) -> ret0=GPU_OK/-err
	draw_fast:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(s: apm4.AmdPm4Stream), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				cb := a0
				t0:32 = mem32[cb + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end

				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				addr_stack @a0, frame.s
				invoke agfx.emit_draw_fast
				if res == 0 then
					t0:32 = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = t0:32
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// draw_indirect(arg0=GpuCmdBuf* cb, arg1=vs_unif_va_or_0, arg2=ind_va, arg3=byte_off) -> ret0=GPU_OK/-err
	draw_indirect:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(s: apm4.AmdPm4Stream), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				cb := a0
				t0:32 = mem32[cb + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end

				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				addr_stack @a0, frame.s
				invoke agfx.emit_draw_indirect
				if res == 0 then
					t0:32 = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = t0:32
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// end_pass(arg0=GpuCmdBuf* cb, arg1=optional_ts_gpu_va) -> ret0=GPU_OK/-err
	end_pass:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(s: apm4.AmdPm4Stream), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				cb := a0
				t0:32 = mem32[cb + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end

				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				addr_stack @a0, frame.s
				invoke agfx.emit_end_pass
				if res == 0 then
					t0:32 = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = t0:32
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// gfx_timestamp(arg0=GpuCmdBuf* cb, arg1=ts_gpu_va) -> ret0=GPU_OK/-err
	gfx_timestamp:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(s: apm4.AmdPm4Stream), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				cb := a0
				t0:32 = mem32[cb + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end

				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				addr_stack @a0, frame.s
				invoke agfx.emit_timestamp
				if res == 0 then
					t0:32 = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = t0:32
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// barrier_indirect(arg0=GpuCmdBuf* cb) -> ret0=GPU_OK/-err
	// Emits full Compute -> L1/L2 -> GFX + PFP_SYNC_ME synchronization for GPU-driven indirect draws.
	barrier_indirect:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(s: apm4.AmdPm4Stream), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				cb := a0
				t0:32 = mem32[cb + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end

				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				addr_stack @a0, frame.s
				a1 = ag10r.CS_PARTIAL_FLUSH
				a2 = apm4r.EVENT_INDEX_PARTIAL_FLUSH
				a3 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke apm4.emit_event_write
				if res == 0 then
					goto .ovf
				end
				addr_stack @a0, frame.s
				movi @a1:32, apm4r.GCR_GLK_INV | apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
				a2 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke apm4.emit_acquire_mem
				if res == 0 then
					goto .ovf
				end
				addr_stack @a0, frame.s
				invoke apm4.emit_pfp_sync_me
				if res == 0 then
					goto .ovf
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				res = gt.GPU_OK
				goto .done
				.ovf:
				t0:32 = gt.GPU_ERR_OVERFLOW
				mem32[cb + gt.GpuCmdBuf.err] = t0:32
				res = gt.GPU_ERR_OVERFLOW
				.done:
			end
			ret
		end

	// bind_fs_tex(arg0=GpuCmdBuf* cb, arg1=tex_table_gpu_va) -> ret0=GPU_OK/-err
	bind_fs_tex:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(s: apm4.AmdPm4Stream), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				cb := a0
				t0:32 = mem32[cb + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end

				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				addr_stack @a0, frame.s
				invoke agfx.emit_bind_fs_tex
				if res == 0 then
					t0:32 = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = t0:32
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// bind_vs_vb(arg0=GpuCmdBuf* cb, arg1=vb_gpu_va, arg2=vb_stride) -> ret0=GPU_OK/-err
	bind_vs_vb:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(s: apm4.AmdPm4Stream), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				cb := a0
				t0:32 = mem32[cb + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end

				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				addr_stack @a0, frame.s
				invoke agfx.emit_bind_vs_vb
				if res == 0 then
					t0:32 = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = t0:32
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// bind_vs_buf(arg0=GpuCmdBuf* cb, arg1=slot(0..3), arg2=buf_gpu_va) -> ret0=GPU_OK/-err
	bind_vs_buf:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(s: apm4.AmdPm4Stream), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				cb := a0
				t0:32 = mem32[cb + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end

				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				addr_stack @a0, frame.s
				invoke agfx.emit_bind_vs_buf
				if res == 0 then
					t0:32 = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = t0:32
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// bind_fs_buf(arg0=GpuCmdBuf* cb, arg1=slot(0..3), arg2=buf_gpu_va) -> ret0=GPU_OK/-err
	bind_fs_buf:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cb @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, locals(s: apm4.AmdPm4Stream), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				cb := a0
				t0:32 = mem32[cb + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end

				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				addr_stack @a0, frame.s
				invoke agfx.emit_bind_fs_buf
				if res == 0 then
					t0:32 = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = t0:32
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	end
end
