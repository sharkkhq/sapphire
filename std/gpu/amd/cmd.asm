// std/gpu/amd/cmd.asm — Layer 1: OS-Independent AMD RDNA 2 Command Encoder & Pipeline Builder (Dual-Arch sysv_x64 + aapcs64)
// Dependencies: Layer 0 (types.asm, pm4_regs.asm, gfx10_regs.asm), Layer 1 (mem.asm, pm4.asm, compute.asm).
// Zero OS/kernel dependencies; 0 bytes emitted on import, pin-safe. All routines contract-verified.
// Exact API parity with std/gpu/adreno/cmd.asm.

module_version 1, 0, 0

if_abi linux

	import "../types.asm" as gt
	import "../mem.asm" as gmem
	import "pm4_regs.asm" as apm4r
	import "gfx10_regs.asm" as ag10r
	import "pm4.asm" as apm4
	import "compute.asm" as acs

	// ============================================================================
	// Machine-Checkable Contracts (Portable Linux sysv_x64 & aapcs64)
	// ============================================================================

	contract pipeline_init
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract pipeline_create
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end

	contract begin
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract dispatch
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 384
		stack_net 0
	end

	contract barrier
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	contract write32
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	contract write64
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	contract timestamp
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	contract marker32
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	contract finish
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	// ============================================================================
	// Implementation
	//   region core    : begin, finish (shared by compute & 3D)
	//   region compute : compute pipeline, dispatch, barrier, write32/64, timestamp, marker32
	// ============================================================================

	region core, exec, align=16

	// begin(arg0=GpuCmdBuf* cb, arg1=GpuBuffer* ib_buf) -> ret0=GPU_OK/-err
	begin:
		do
			let cb @ abi.arg0, ib @ abi.arg1, sz @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			if cb == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			if ib == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			t0 = mem64[ib + gt.GpuBuffer.gpu_va]
			t1 = mem64[ib + gt.GpuBuffer.cpu_va]
			sz = mem64[ib + gt.GpuBuffer.size]
			if t0 == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			if t1 == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			mem64[cb + gt.GpuCmdBuf.ib_gpu_va] = t0
			mem64[cb + gt.GpuCmdBuf.ib_cpu_va] = t1
			t0 &= 3
			if t0 ~= 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			t1 &= 3
			if t1 ~= 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			if sz <u 64 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			sz &= -4
			mem64[cb + gt.GpuCmdBuf.ib_cap_bytes] = sz
			t0 = 0
			mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
			mem32[cb + gt.GpuCmdBuf.dispatch_count] = t0:32
			mem32[cb + gt.GpuCmdBuf.flags] = t0:32
			mem32[cb + gt.GpuCmdBuf.err] = t0:32
			res = gt.GPU_OK
			ret
		end

	// finish(arg0=GpuCmdBuf* cb) -> ret0=GPU_OK/-err
	// Pads recorded PM4 IB to 8-dword alignment and returns sticky error if any.
	finish:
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
				a1 = 8
				invoke apm4.emit_pad_align
				if res == 0 then
					t0:32 = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = t0:32
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				if_arch x86_64
					sfence
				elseif_arch aarch64
					dsb sy
				end
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	end

	region compute, exec, align=16

	// pipeline_init(arg0=GpuPipeline* out, arg1=GpuShaderDesc* desc, arg2=GpuBuffer* code_buf) -> ret0=GPU_OK/-err
	pipeline_init:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let out @ abi.s0, desc @ abi.s1, cbuf @ abi.s2
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a2 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				out := a0
				desc := a1
				cbuf := a2

				// Validate RDNA 2 256B-aligned code size & VGPR/workgroup bounds
				t0 = mem64[desc + gt.GpuShaderDesc.code_ptr]
				t1 = mem64[desc + gt.GpuShaderDesc.code_bytes]
				if t0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if t1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0 := t1
				t0 &= 255
				if t0 ~= 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0 = mem64[cbuf + gt.GpuBuffer.size]
				if t1 >u t0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0 = mem64[cbuf + gt.GpuBuffer.gpu_va]
				t0 &= 255
				if t0 ~= 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0:32 = mem32[desc + gt.GpuShaderDesc.full_regs]
				if t0:32 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if t0:32 >u 256 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0:32 = mem32[desc + gt.GpuShaderDesc.local_x]
				if t0:32 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0:32 = mem32[desc + gt.GpuShaderDesc.local_y]
				if t0:32 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0:32 = mem32[desc + gt.GpuShaderDesc.local_z]
				if t0:32 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end

				// Upload shader code into code_buf[0..code_bytes)
				a0 := cbuf
				a1 = 0
				a2 = mem64[desc + gt.GpuShaderDesc.code_ptr]
				a3 = mem64[desc + gt.GpuShaderDesc.code_bytes]
				invoke gmem.buf_upload
				if res ~= 0 then
					goto .done
				end

				// Copy code_buf (40B) into out.code_buf
				t0 = mem64[cbuf + 0]
				mem64[out + 0] = t0
				t0 = mem64[cbuf + 8]
				mem64[out + 8] = t0
				t0 = mem64[cbuf + 16]
				mem64[out + 16] = t0
				t0 = mem64[cbuf + 24]
				mem64[out + 24] = t0
				t0 = mem64[cbuf + 32]
				mem64[out + 32] = t0

				// Copy metadata fields (desc[8..56) -> out[40..88), 48B)
				t0 = mem64[desc + 8]
				mem64[out + 40] = t0
				t0 = mem64[desc + 16]
				mem64[out + 48] = t0
				t0 = mem64[desc + 24]
				mem64[out + 56] = t0
				t0 = mem64[desc + 32]
				mem64[out + 64] = t0
				t0 = mem64[desc + 40]
				mem64[out + 72] = t0
				t0 = mem64[desc + 48]
				mem64[out + 80] = t0

				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// pipeline_create(arg0=GpuPipeline* out, arg1=GpuShaderDesc* desc, arg2=GpuArena* arena) -> ret0=GPU_OK/-err
	pipeline_create:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let out @ abi.s0, desc @ abi.s1, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(cbuf: gt.GpuBuffer), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a2 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				out := a0
				desc := a1

				a1 = mem64[desc + gt.GpuShaderDesc.code_bytes]
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0 := a1
				t0 &= 255
				if t0 ~= 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end

				a0 := a2
				a2 = 256
				a3 = gt.GPU_MEM_SHADER_CODE
				addr_stack @a4, frame.cbuf
				invoke gmem.arena_alloc
				if res ~= 0 then
					goto .done
				end

				a0 := out
				a1 := desc
				addr_stack @a2, frame.cbuf
				invoke pipeline_init
				.done:
			end
			ret
		end

	// dispatch(arg0=GpuCmdBuf* cb, arg1=GpuDispatch* disp) -> ret0=GPU_OK/-err
	dispatch:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cb @ abi.s0, disp @ abi.s1, pipe @ abi.s2
			let t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(s: apm4.AmdPm4Stream, d: acs.AmdCsDispatchDesc), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				cb := a0
				disp := a1
				t0:32 = mem32[cb + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end

				pipe = mem64[disp + gt.GpuDispatch.pipeline_ptr]
				if pipe == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0:32 = mem32[disp + gt.GpuDispatch.num_uniforms]
				if t0:32 >u gt.GPU_MAX_UNIFORMS then
					res = gt.GPU_ERR_INVALID
					goto .done
				end

				// Open PM4 stream view over cb's IB buffer
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cpu_va]
				mem64[stack + frame.s + apm4.AmdPm4Stream.base] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.dwords] = t0
				t0 = mem64[cb + gt.GpuCmdBuf.ib_cap_bytes]
				t0 >>= 2
				mem64[stack + frame.s + apm4.AmdPm4Stream.cap] = t0

				// Populate AmdCsDispatchDesc from GpuPipeline (pipe) + GpuDispatch (disp)
				t0 = mem64[pipe + gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va]
				mem64[stack + frame.d + acs.AmdCsDispatchDesc.shader_gpu_va] = t0
				t0:32 = mem32[pipe + gt.GpuPipeline.full_regs]
				mem32[stack + frame.d + acs.AmdCsDispatchDesc.vgprs] = t0:32
				t0:32 = mem32[pipe + gt.GpuPipeline.const_vec4s]
				mem32[stack + frame.d + acs.AmdCsDispatchDesc.lds_blocks] = t0:32
				t0:32 = mem32[pipe + gt.GpuPipeline.local_x]
				mem32[stack + frame.d + acs.AmdCsDispatchDesc.local_x] = t0:32
				t0:32 = mem32[pipe + gt.GpuPipeline.local_y]
				mem32[stack + frame.d + acs.AmdCsDispatchDesc.local_y] = t0:32
				t0:32 = mem32[pipe + gt.GpuPipeline.local_z]
				mem32[stack + frame.d + acs.AmdCsDispatchDesc.local_z] = t0:32
				t0:32 = mem32[disp + gt.GpuDispatch.grid_x]
				mem32[stack + frame.d + acs.AmdCsDispatchDesc.grid_x] = t0:32
				t0:32 = mem32[disp + gt.GpuDispatch.grid_y]
				mem32[stack + frame.d + acs.AmdCsDispatchDesc.grid_y] = t0:32
				t0:32 = mem32[disp + gt.GpuDispatch.grid_z]
				mem32[stack + frame.d + acs.AmdCsDispatchDesc.grid_z] = t0:32

				// Copy 4x buf_va (32B) + 8x uniforms (32B)
				t0 = mem64[disp + gt.GpuDispatch.buf_va + 0]
				mem64[stack + frame.d + acs.AmdCsDispatchDesc.buf_va + 0] = t0
				t0 = mem64[disp + gt.GpuDispatch.buf_va + 8]
				mem64[stack + frame.d + acs.AmdCsDispatchDesc.buf_va + 8] = t0
				t0 = mem64[disp + gt.GpuDispatch.buf_va + 16]
				mem64[stack + frame.d + acs.AmdCsDispatchDesc.buf_va + 16] = t0
				t0 = mem64[disp + gt.GpuDispatch.buf_va + 24]
				mem64[stack + frame.d + acs.AmdCsDispatchDesc.buf_va + 24] = t0

				t0 = mem64[disp + gt.GpuDispatch.uniforms + 0]
				mem64[stack + frame.d + acs.AmdCsDispatchDesc.uniforms + 0] = t0
				t0 = mem64[disp + gt.GpuDispatch.uniforms + 8]
				mem64[stack + frame.d + acs.AmdCsDispatchDesc.uniforms + 8] = t0
				t0 = mem64[disp + gt.GpuDispatch.uniforms + 16]
				mem64[stack + frame.d + acs.AmdCsDispatchDesc.uniforms + 16] = t0
				t0 = mem64[disp + gt.GpuDispatch.uniforms + 24]
				mem64[stack + frame.d + acs.AmdCsDispatchDesc.uniforms + 24] = t0

				addr_stack @a0, frame.s
				addr_stack @a1, frame.d
				a2:32 = mem32[disp + gt.GpuDispatch.flags]
				invoke acs.emit_dispatch_flags
				if res == 0 then
					t0:32 = gt.GPU_ERR_OVERFLOW
					mem32[cb + gt.GpuCmdBuf.err] = t0:32
					res = gt.GPU_ERR_OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				t0 <<= 2
				mem64[cb + gt.GpuCmdBuf.cursor_bytes] = t0
				t0:32 = mem32[cb + gt.GpuCmdBuf.dispatch_count]
				t0:32 += 1
				mem32[cb + gt.GpuCmdBuf.dispatch_count] = t0:32
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// barrier(arg0=GpuCmdBuf* cb, arg1=scope_flags) -> ret0=GPU_OK/-err
	barrier:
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
				if a1:32 == 0 then
					res = gt.GPU_OK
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
				invoke acs.emit_barrier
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

	// write32(arg0=GpuCmdBuf* cb, arg1=gpu_va, arg2=val32) -> ret0=GPU_OK/-err
	write32:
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
				a3 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke apm4.emit_write_data32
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

	// write64(arg0=GpuCmdBuf* cb, arg1=gpu_va, arg2=val64) -> ret0=GPU_OK/-err
	write64:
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
				a3 = apm4r.PM4_SHADER_TYPE_COMPUTE
				invoke apm4.emit_write_data64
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

	// timestamp(arg0=GpuCmdBuf* cb, arg1=gpu_va_8b_aligned) -> ret0=GPU_OK/-err
	timestamp:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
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

				a3 := a1                    // gpu_va
				addr_stack @a0, frame.s
				a1 = ag10r.BOTTOM_OF_PIPE_TS
				movi @a2:32, apm4r.EOP_DATA_SEL_TIMESTAMP | apm4r.EOP_DST_SEL_MEM
				a4 = 0
				movi @a5:32, apm4r.RELEASE_MEM_GL2_WB
				invoke apm4.emit_release_mem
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

	// marker32(arg0=GpuCmdBuf* cb, arg1=gpu_va_8b_aligned, arg2=val32) -> ret0=GPU_OK/-err
	marker32:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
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

				a3 := a1                    // gpu_va
				a4:32 = a2:32               // val32 (zero-extended into a4)
				addr_stack @a0, frame.s
				a1 = ag10r.BOTTOM_OF_PIPE_TS
				movi @a2:32, apm4r.EOP_DATA_SEL_VALUE_32 | apm4r.EOP_DST_SEL_MEM
				movi @a5:32, apm4r.RELEASE_MEM_GL2_WB
				invoke apm4.emit_release_mem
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
