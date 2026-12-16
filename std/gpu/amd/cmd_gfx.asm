// std/gpu/amd/cmd_gfx.asm — Layer 1: Unified Zero-Cost 3D Graphics Command Encoder for AMD RDNA 2/3 (x86-64)
// Dependencies: Layer 0 (types.asm, pm4_regs.asm), Layer 1 (pm4.asm, compute.asm, gfx.asm).
// Zero OS/kernel dependencies; 0 bytes emitted on import; 0 runtime struct marshalling (GpuRenderPass
// and GpuViewport match AmdGfxDrawDesc and AmdGfxViewport byte-for-byte!).
// All routines are 100% contract-verified by sapphire advise --contracts.

module_version 1, 0, 0

if_arch x86_64
	bits 64

	import "../types.asm" as gt
	import "pm4_regs.asm" as apm4r
	import "gfx10_regs.asm" as ag10r
	import "pm4.asm" as apm4
	import "gfx.asm" as agfx

	// ============================================================================
	// Machine-Checkable Contracts (x86-64 SysV AMD64)
	// ============================================================================

	contract tex_write_desc
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, r8..r11, flags
		stack_max 16
		stack_net 0
	end

	contract begin_pass
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0, flags
		stack_max 192
		stack_net 0
	end

	contract set_viewport
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0, xmm1, flags
		stack_max 112
		stack_net 0
	end

	contract bind_index_buf
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 80
		stack_net 0
	end

	contract bind_fs_tex
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end

	contract bind_vs_vb
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end

	contract bind_vs_buf
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end

	contract bind_fs_buf
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end

	contract draw_fast
		inputs    rdi, rsi, rdx, rcx, r8
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end

	contract draw_indirect
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end

	contract end_pass
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 96
		stack_net 0
	end

	contract gfx_timestamp
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 80
		stack_net 0
	end

	contract barrier_indirect
		inputs    rdi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 96
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=16

	// tex_write_desc(rdi=AmdGfxTexSlot* out_slot, rsi=GpuTexDesc* tex) -> rax=GPU_OK/-err
	tex_write_desc:
		test rdi, rdi
		jz .bad
		test rsi, rsi
		jz .bad
		mov eax, [rsi + gt.GpuTexDesc.width]
		mov ecx, [rsi + gt.GpuTexDesc.height]
		mov r8d, [rsi + gt.GpuTexDesc.filter]
		mov r9d, [rsi + gt.GpuTexDesc.wrap]
		mov rsi, [rsi + gt.GpuTexDesc.gpu_va]
		mov edx, eax
		call agfx.write_tex_desc
		test rax, rax
		jz .bad
		xor eax, eax
		ret
	.bad:
		mov rax, gt.GPU_ERR_INVALID
		ret

		// begin_pass(rdi=GpuCmdBuf* cb, rsi=GpuRenderPass* pass) -> rax=GPU_OK/-err
		// Zero struct translation: GpuRenderPass has exact byte parity with AmdGfxDrawDesc!
	begin_pass:
		frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
			test rdi, rdi
			jz .bad
			test rsi, rsi
			jz .bad
			mov rbx, rdi
			mov eax, [rbx + gt.GpuCmdBuf.err]
			test eax, eax
			jnz .sticky

			mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
			mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
			mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
			mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

			lea rdi, [rsp + frame.s]
			call agfx.emit_draw
			test rax, rax
			jz .ovf

			mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
			shl rax, 2
			mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
			xor eax, eax
			jmp .done
		.ovf:
			mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
			mov rax, gt.GPU_ERR_OVERFLOW
			jmp .done
		.sticky:
			movsxd rax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// set_viewport(rdi=GpuCmdBuf* cb, rsi=GpuViewport* vp) -> rax=GPU_OK/-err
	set_viewport:
		frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
			test rdi, rdi
			jz .bad
			test rsi, rsi
			jz .bad
			mov rbx, rdi
			mov eax, [rbx + gt.GpuCmdBuf.err]
			test eax, eax
			jnz .sticky

			mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
			mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
			mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
			mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

			lea rdi, [rsp + frame.s]
			call agfx.emit_viewport
			test rax, rax
			jz .ovf

			mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
			shl rax, 2
			mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
			xor eax, eax
			jmp .done
		.ovf:
			mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
			mov rax, gt.GPU_ERR_OVERFLOW
			jmp .done
		.sticky:
			movsxd rax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// bind_index_buf(rdi=GpuCmdBuf* cb, rsi=idx_gpu_va, edx=idx_count) -> rax=GPU_OK/-err
	bind_index_buf:
		frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
			test rdi, rdi
			jz .bad
			mov rbx, rdi
			mov eax, [rbx + gt.GpuCmdBuf.err]
			test eax, eax
			jnz .sticky

			mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
			mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
			mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
			mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

			lea rdi, [rsp + frame.s]
			call apm4.emit_index_base
			test rax, rax
			jz .ovf

			mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
			shl rax, 2
			mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
			xor eax, eax
			jmp .done
		.ovf:
			mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
			mov rax, gt.GPU_ERR_OVERFLOW
			jmp .done
		.sticky:
			movsxd rax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// draw_fast(rdi=GpuCmdBuf* cb, rsi=vs_unif_va, rdx=fs_unif_va, ecx=count, r8=idx_va) -> rax=GPU_OK/-err
	draw_fast:
		frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
			test rdi, rdi
			jz .bad
			mov rbx, rdi
			mov eax, [rbx + gt.GpuCmdBuf.err]
			test eax, eax
			jnz .sticky

			mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
			mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
			mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
			mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

			lea rdi, [rsp + frame.s]
			call agfx.emit_draw_fast
			test rax, rax
			jz .ovf

			mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
			shl rax, 2
			mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
			xor eax, eax
			jmp .done
		.ovf:
			mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
			mov rax, gt.GPU_ERR_OVERFLOW
			jmp .done
		.sticky:
			movsxd rax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// draw_indirect(rdi=GpuCmdBuf* cb, rsi=vs_unif_va_or_0, rdx=ind_va, ecx=byte_off) -> rax=GPU_OK/-err
	draw_indirect:
		frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
			test rdi, rdi
			jz .bad
			mov rbx, rdi
			mov eax, [rbx + gt.GpuCmdBuf.err]
			test eax, eax
			jnz .sticky

			mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
			mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
			mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
			mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

			lea rdi, [rsp + frame.s]
			call agfx.emit_draw_indirect
			test rax, rax
			jz .ovf

			mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
			shl rax, 2
			mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
			xor eax, eax
			jmp .done
		.ovf:
			mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
			mov rax, gt.GPU_ERR_OVERFLOW
			jmp .done
		.sticky:
			movsxd rax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// end_pass(rdi=GpuCmdBuf* cb, rsi=optional_ts_gpu_va) -> rax=GPU_OK/-err
	end_pass:
		frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
			test rdi, rdi
			jz .bad
			mov rbx, rdi
			mov eax, [rbx + gt.GpuCmdBuf.err]
			test eax, eax
			jnz .sticky

			mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
			mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
			mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
			mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

			lea rdi, [rsp + frame.s]
			call agfx.emit_end_pass
			test rax, rax
			jz .ovf

			mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
			shl rax, 2
			mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
			xor eax, eax
			jmp .done
		.ovf:
			mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
			mov rax, gt.GPU_ERR_OVERFLOW
			jmp .done
		.sticky:
			movsxd rax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// gfx_timestamp(rdi=GpuCmdBuf* cb, rsi=ts_gpu_va) -> rax=GPU_OK/-err
	gfx_timestamp:
		frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
			test rdi, rdi
			jz .bad
			mov rbx, rdi
			mov eax, [rbx + gt.GpuCmdBuf.err]
			test eax, eax
			jnz .sticky

			mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
			mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
			mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
			mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

			lea rdi, [rsp + frame.s]
			call agfx.emit_timestamp
			test rax, rax
			jz .ovf

			mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
			shl rax, 2
			mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
			xor eax, eax
			jmp .done
		.ovf:
			mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
			mov rax, gt.GPU_ERR_OVERFLOW
			jmp .done
		.sticky:
			movsxd rax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// barrier_indirect(rdi=GpuCmdBuf* cb) -> rax=GPU_OK/-err
		// Emits full Compute -> L1/L2 -> GFX + PFP_SYNC_ME synchronization for GPU-driven indirect draws.
	barrier_indirect:
		frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
			test rdi, rdi
			jz .bad
			mov rbx, rdi
			mov eax, [rbx + gt.GpuCmdBuf.err]
			test eax, eax
			jnz .sticky

			mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
			mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
			mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
			mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

			lea rdi, [rsp + frame.s]
			mov esi, ag10r.CS_PARTIAL_FLUSH
			mov edx, apm4r.EVENT_INDEX_PARTIAL_FLUSH
			mov ecx, apm4r.PM4_SHADER_TYPE_COMPUTE
			call apm4.emit_event_write
			test rax, rax
			jz .ovf
			lea rdi, [rsp + frame.s]
			mov esi, apm4r.GCR_GLK_INV | apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
			xor edx, edx
			call apm4.emit_acquire_mem
			test rax, rax
			jz .ovf
			lea rdi, [rsp + frame.s]
			call apm4.emit_pfp_sync_me
			test rax, rax
			jz .ovf

			mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
			shl rax, 2
			mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
			xor eax, eax
			jmp .done
		.ovf:
			mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
			mov rax, gt.GPU_ERR_OVERFLOW
			jmp .done
		.sticky:
			movsxd rax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// bind_fs_tex(rdi=GpuCmdBuf* cb, rsi=tex_table_gpu_va) -> rax=GPU_OK/-err
	bind_fs_tex:
		frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
			test rdi, rdi
			jz .bad
			mov rbx, rdi
			mov eax, [rbx + gt.GpuCmdBuf.err]
			test eax, eax
			jnz .sticky

			mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
			mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
			mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
			mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

			lea rdi, [rsp + frame.s]
			call agfx.emit_bind_fs_tex
			test rax, rax
			jz .ovf

			mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
			shl rax, 2
			mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
			xor eax, eax
			jmp .done
		.ovf:
			mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
			mov rax, gt.GPU_ERR_OVERFLOW
			jmp .done
		.sticky:
			movsxd rax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// bind_vs_vb(rdi=GpuCmdBuf* cb, rsi=vb_gpu_va, edx=vb_stride) -> rax=GPU_OK/-err
	bind_vs_vb:
		frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
			test rdi, rdi
			jz .bad
			mov rbx, rdi
			mov eax, [rbx + gt.GpuCmdBuf.err]
			test eax, eax
			jnz .sticky

			mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
			mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
			mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
			mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

			lea rdi, [rsp + frame.s]
			call agfx.emit_bind_vs_vb
			test rax, rax
			jz .ovf

			mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
			shl rax, 2
			mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
			xor eax, eax
			jmp .done
		.ovf:
			mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
			mov rax, gt.GPU_ERR_OVERFLOW
			jmp .done
		.sticky:
			movsxd rax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// bind_vs_buf(rdi=GpuCmdBuf* cb, esi=slot(0..3), rdx=buf_gpu_va) -> rax=GPU_OK/-err
	bind_vs_buf:
		frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
			test rdi, rdi
			jz .bad
			mov rbx, rdi
			mov eax, [rbx + gt.GpuCmdBuf.err]
			test eax, eax
			jnz .sticky

			mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
			mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
			mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
			mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

			lea rdi, [rsp + frame.s]
			call agfx.emit_bind_vs_buf
			test rax, rax
			jz .ovf

			mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
			shl rax, 2
			mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
			xor eax, eax
			jmp .done
		.ovf:
			mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
			mov rax, gt.GPU_ERR_OVERFLOW
			jmp .done
		.sticky:
			movsxd rax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

		// bind_fs_buf(rdi=GpuCmdBuf* cb, esi=slot(0..3), rdx=buf_gpu_va) -> rax=GPU_OK/-err
	bind_fs_buf:
		frame save rbx, locals(s: apm4.AmdPm4Stream), align 16
			test rdi, rdi
			jz .bad
			mov rbx, rdi
			mov eax, [rbx + gt.GpuCmdBuf.err]
			test eax, eax
			jnz .sticky

			mov rax, [rbx + gt.GpuCmdBuf.ib_cpu_va]
			mov [rsp + frame.s + apm4.AmdPm4Stream.base], rax
			mov rax, [rbx + gt.GpuCmdBuf.cursor_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.dwords], rax
			mov rax, [rbx + gt.GpuCmdBuf.ib_cap_bytes]
			shr rax, 2
			mov [rsp + frame.s + apm4.AmdPm4Stream.cap], rax

			lea rdi, [rsp + frame.s]
			call agfx.emit_bind_fs_buf
			test rax, rax
			jz .ovf

			mov rax, [rsp + frame.s + apm4.AmdPm4Stream.dwords]
			shl rax, 2
			mov [rbx + gt.GpuCmdBuf.cursor_bytes], rax
			xor eax, eax
			jmp .done
		.ovf:
			mov dword [rbx + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
			mov rax, gt.GPU_ERR_OVERFLOW
			jmp .done
		.sticky:
			movsxd rax, eax
			jmp .done
		.bad:
			mov rax, gt.GPU_ERR_INVALID
		.done:
		end
		ret

	end
end
