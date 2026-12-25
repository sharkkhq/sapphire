// std/gpu/backend_gpuapple_msl_abidarwin_x64.asm — Static Zero-Cost GPU Backend Selector (macOS x86-64 Metal)
// Selected automatically by: import "std/gpu/backend.asm" as gpu (with --target darwin_x64 --gpu apple_msl)
// Mirrors std/gpu/backend_gpuapple_msl_abidarwin_a64.asm identically for darwin_x64.
// Zero hidden mutable globals; 100% PIC; 0 bytes emitted on import; pin-safe (zero r15/x28).

module_version 1, 0, 0

import "../mem.asm" as mem
import "types.asm" as gt
import "apple/metal_rt.asm" as mtl
import "apple/metal_gfx.asm" as mgfx

METAL_MAX_SLABS = 8

PKT_DISPATCH  = 1
PKT_BARRIER   = 2
PKT_WRITE32   = 3
PKT_WRITE64   = 4
PKT_TIMESTAMP = 5

struct GpuDevice
	mctx:       mtl.MetalCtx            // +0..31   (32B)
	info:       gt.GpuDeviceInfo        // +32..79  (48B)
	fence_val:  u64                     // +80..87  (8B)
	slab_count: u32                     // +88..91
	_pad0:      u32                     // +92..95
	slab_va:    u64[METAL_MAX_SLABS]    // +96..159
	slab_sz:    u64[METAL_MAX_SLABS]    // +160..223
	slab_mtl:   u64[METAL_MAX_SLABS]    // +224..287
end
assert GpuDevice.SIZE == 288
assert GpuDevice.info == 32
assert GpuDevice.fence_val == 80
assert GpuDevice.slab_va == 96
assert GpuDevice.slab_sz == 160
assert GpuDevice.slab_mtl == 224

GpuDevice_SIZE = GpuDevice.SIZE

alias cmd_begin_pass     = mgfx.cmd_begin_pass
alias cmd_bind_index_buf = mgfx.cmd_bind_index_buf
alias cmd_draw_fast      = mgfx.cmd_draw_fast
alias cmd_end_pass       = mgfx.cmd_end_pass

if_abi darwin_x64

	contract dev_open
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 128
		stack_net 0
	end

	contract dev_open_procs
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 128
		stack_net 0
	end

	contract dev_close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 64
		stack_net 0
	end

	contract slab_alloc
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 224
		stack_net 0
	end

	contract slab_free
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 96
		stack_net 0
	end

	contract slab_sync_host
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	contract pipeline_create
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract cmd_begin
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract cmd_dispatch
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract cmd_barrier
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract cmd_write32
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract cmd_write64
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract cmd_timestamp
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract cmd_marker32
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract cmd_end
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract submit
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 416
		stack_net 0
	end

	contract wait
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	contract poll
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	contract exec_state
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	contract fill_ops
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	region _be_text, exec, align=16

	dev_open_procs:
		test rdi, rdi
		jz _do_bad_early
		mov [rdi + GpuDevice.mctx + mtl.MetalCtx.procs], rsi
		// fall through into dev_open

	dev_open:
		frame save rbx, r12, align 16
			test rdi, rdi
			jz .do_bad
			mov rbx, rdi
			mov r12, [rbx + GpuDevice.mctx + mtl.MetalCtx.procs]
			test r12, r12
			jz .do_bad

			mov rdi, rbx
			mov esi, GpuDevice.SIZE
			call mem.zero

			mov rdi, rbx
			mov rsi, r12
			call mtl.init
			test rax, rax
			jnz .do_nodev

			mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.backend_id], gt.GPU_BACKEND_APPLE_METAL
			mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.vendor_id], 0x106b
			mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.max_wg_size], 1024
			mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.min_buf_align], 16
			mov dword [rbx + GpuDevice.info + gt.GpuDeviceInfo.shader_align], 64
			xor eax, eax
			jmp .do_done
		.do_bad:
			mov rax, gt.GPU_ERR_INVALID
			jmp .do_done
		.do_nodev:
			mov rax, gt.GPU_ERR_NO_DEVICE
		.do_done:
		end
		ret

	_do_bad_early:
		mov rax, gt.GPU_ERR_INVALID
		ret

	dev_close:
		frame save rbx, align 16
			test rdi, rdi
			jz .dc_bad
			mov esi, GpuDevice.SIZE
			call mem.zero
			xor eax, eax
			jmp .dc_done
		.dc_bad:
			mov rax, gt.GPU_ERR_INVALID
		.dc_done:
		end
		ret

	slab_alloc:
		frame save rbx, r12, r13, r14, locals(mbuf: u8[24], flags: u32, _p0: u32), align 16
			test rdi, rdi
			jz .sa_bad
			test rsi, rsi
			jz .sa_bad
			test rcx, rcx
			jz .sa_bad
			mov rbx, rdi
			mov r12, rsi
			mov [rsp + frame.flags], edx
			mov r13, rcx

			xor r14d, r14d
		.sa_find:
			cmp qword [rbx + GpuDevice.slab_mtl + r14 * 8], 0
			je .sa_slot
			inc r14
			cmp r14, METAL_MAX_SLABS
			jl .sa_find
			mov rax, gt.GPU_ERR_OOM
			jmp .sa_done

		.sa_slot:
			mov rdi, rbx
			lea rsi, [rsp + frame.mbuf]
			mov rdx, r12
			call mtl.buf_alloc
			test rax, rax
			jnz .sa_oom

			mov rcx, [rsp + frame.mbuf + mtl.MetalBuf.mtl_buf]
			mov rdx, [rsp + frame.mbuf + mtl.MetalBuf.cpu_ptr]
			mov [rbx + GpuDevice.slab_va + r14 * 8], rdx
			mov [rbx + GpuDevice.slab_sz + r14 * 8], r12
			mov [rbx + GpuDevice.slab_mtl + r14 * 8], rcx
			inc dword [rbx + GpuDevice.slab_count]

			mov [r13 + gt.GpuSlab.gpu_va], rdx
			mov [r13 + gt.GpuSlab.cpu_va], rdx
			mov [r13 + gt.GpuSlab.size], r12
			lea eax, [r14 + 1]
			mov [r13 + gt.GpuSlab.handle], eax
			mov dword [r13 + gt.GpuSlab.resource], 0
			mov eax, [rsp + frame.flags]
			mov [r13 + gt.GpuSlab.flags], eax
			mov dword [r13 + gt.GpuSlab.backend_tag], gt.GPU_BACKEND_APPLE_METAL
			mov qword [r13 + gt.GpuSlab._pad0], 0
			xor eax, eax
			jmp .sa_done
		.sa_bad:
			mov rax, gt.GPU_ERR_INVALID
			jmp .sa_done
		.sa_oom:
			mov rax, gt.GPU_ERR_OOM
		.sa_done:
		end
		ret

	slab_free:
		frame save rbx, r12, align 16
			test rdi, rdi
			jz .sf_bad
			test rsi, rsi
			jz .sf_bad
			mov rbx, rdi
			mov r12, rsi
			mov eax, [r12 + gt.GpuSlab.handle]
			test eax, eax
			jz .sf_bad
			dec eax
			cmp eax, METAL_MAX_SLABS
			jae .sf_bad
			mov qword [rbx + GpuDevice.slab_va + rax * 8], 0
			mov qword [rbx + GpuDevice.slab_sz + rax * 8], 0
			mov qword [rbx + GpuDevice.slab_mtl + rax * 8], 0
			cmp dword [rbx + GpuDevice.slab_count], 0
			je .sf_z
			dec dword [rbx + GpuDevice.slab_count]
		.sf_z:
			mov rdi, r12
			mov esi, gt.GpuSlab.SIZE
			call mem.zero
			xor eax, eax
			jmp .sf_done
		.sf_bad:
			mov rax, gt.GPU_ERR_INVALID
		.sf_done:
		end
		ret

	slab_sync_host:
		xor eax, eax
		ret

	pipeline_create:
		test rdi, rdi
		jz .pc_bad
		test rsi, rsi
		jz .pc_bad
		mov rdx, [rsi + gt.GpuShaderDesc.code_ptr]
		test rdx, rdx
		jz .pc_bad
		mov rcx, [rsi + gt.GpuShaderDesc.code_bytes]
		mov qword [rdi + gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va], 0
		mov [rdi + gt.GpuPipeline.code_buf + gt.GpuBuffer.cpu_va], rdx
		mov [rdi + gt.GpuPipeline.code_buf + gt.GpuBuffer.size], rcx
		mov qword [rdi + gt.GpuPipeline.code_buf + gt.GpuBuffer.offset], 0
		mov dword [rdi + gt.GpuPipeline.code_buf + gt.GpuBuffer.flags], 0
		mov dword [rdi + gt.GpuPipeline.code_buf + gt.GpuBuffer._pad0], 0
		mov [rdi + gt.GpuPipeline.code_bytes], rcx
		mov eax, [rsi + gt.GpuShaderDesc.local_x]
		test eax, eax
		jnz .lx_ok
		mov eax, 1
	.lx_ok:
		mov [rdi + gt.GpuPipeline.local_x], eax
		mov eax, [rsi + gt.GpuShaderDesc.local_y]
		test eax, eax
		jnz .ly_ok
		mov eax, 1
	.ly_ok:
		mov [rdi + gt.GpuPipeline.local_y], eax
		mov eax, [rsi + gt.GpuShaderDesc.local_z]
		test eax, eax
		jnz .lz_ok
		mov eax, 1
	.lz_ok:
		mov [rdi + gt.GpuPipeline.local_z], eax
		mov eax, [rsi + gt.GpuShaderDesc.num_bufs]
		mov [rdi + gt.GpuPipeline.num_bufs], eax
		xor eax, eax
		ret
	.pc_bad:
		mov rax, gt.GPU_ERR_INVALID
		ret

	cmd_begin:
		test rdi, rdi
		jz .cb_bad
		test rsi, rsi
		jz .cb_bad
		mov rdx, [rsi + gt.GpuBuffer.gpu_va]
		mov rcx, [rsi + gt.GpuBuffer.cpu_va]
		mov r8, [rsi + gt.GpuBuffer.size]
		test rcx, rcx
		jz .cb_bad
		cmp r8, 128
		jb .cb_bad
		mov [rdi + gt.GpuCmdBuf.ib_gpu_va], rdx
		mov [rdi + gt.GpuCmdBuf.ib_cpu_va], rcx
		mov [rdi + gt.GpuCmdBuf.ib_cap_bytes], r8
		mov qword [rdi + gt.GpuCmdBuf.cursor_bytes], 0
		mov dword [rdi + gt.GpuCmdBuf.dispatch_count], 0
		mov dword [rdi + gt.GpuCmdBuf.flags], 0
		mov dword [rdi + gt.GpuCmdBuf.err], 0
		xor eax, eax
		ret
	.cb_bad:
		mov rax, gt.GPU_ERR_INVALID
		ret

	cmd_dispatch:
		test rdi, rdi
		jz .cd_bad
		test rsi, rsi
		jz .cd_bad
		mov rdx, [rdi + gt.GpuCmdBuf.cursor_bytes]
		mov rcx, [rdi + gt.GpuCmdBuf.ib_cap_bytes]
		lea r8, [rdx + 104]
		cmp r8, rcx
		ja .cd_ovf
		mov r9, [rdi + gt.GpuCmdBuf.ib_cpu_va]
		add r9, rdx
		mov dword [r9 + 0], PKT_DISPATCH
		mov dword [r9 + 4], 104
		add r9, 8
		xor ecx, ecx
	.cd_cp:
		mov rax, [rsi + rcx * 8]
		mov [r9 + rcx * 8], rax
		inc rcx
		cmp rcx, 12
		jb .cd_cp
		mov [rdi + gt.GpuCmdBuf.cursor_bytes], r8
		inc dword [rdi + gt.GpuCmdBuf.dispatch_count]
		xor eax, eax
		ret
	.cd_ovf:
		mov dword [rdi + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
		mov rax, gt.GPU_ERR_OVERFLOW
		ret
	.cd_bad:
		mov rax, gt.GPU_ERR_INVALID
		ret

	cmd_barrier:
		test rdi, rdi
		jz .cbr_bad
		mov rdx, [rdi + gt.GpuCmdBuf.cursor_bytes]
		mov rcx, [rdi + gt.GpuCmdBuf.ib_cap_bytes]
		lea r8, [rdx + 8]
		cmp r8, rcx
		ja .cbr_ovf
		mov r9, [rdi + gt.GpuCmdBuf.ib_cpu_va]
		add r9, rdx
		mov dword [r9 + 0], PKT_BARRIER
		mov dword [r9 + 4], 8
		mov [rdi + gt.GpuCmdBuf.cursor_bytes], r8
		xor eax, eax
		ret
	.cbr_ovf:
		mov dword [rdi + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
		mov rax, gt.GPU_ERR_OVERFLOW
		ret
	.cbr_bad:
		mov rax, gt.GPU_ERR_INVALID
		ret

	cmd_marker32:
	cmd_write32:
		test rdi, rdi
		jz .cw32_bad
		mov rcx, [rdi + gt.GpuCmdBuf.cursor_bytes]
		mov r8, [rdi + gt.GpuCmdBuf.ib_cap_bytes]
		lea r9, [rcx + 24]
		cmp r9, r8
		ja .cw32_ovf
		mov r10, [rdi + gt.GpuCmdBuf.ib_cpu_va]
		add r10, rcx
		mov dword [r10 + 0], PKT_WRITE32
		mov dword [r10 + 4], 24
		mov [r10 + 8], rsi
		mov [r10 + 16], edx
		mov dword [r10 + 20], 0
		mov [rdi + gt.GpuCmdBuf.cursor_bytes], r9
		xor eax, eax
		ret
	.cw32_ovf:
		mov dword [rdi + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
		mov rax, gt.GPU_ERR_OVERFLOW
		ret
	.cw32_bad:
		mov rax, gt.GPU_ERR_INVALID
		ret

	cmd_write64:
		test rdi, rdi
		jz .cw64_bad
		mov rcx, [rdi + gt.GpuCmdBuf.cursor_bytes]
		mov r8, [rdi + gt.GpuCmdBuf.ib_cap_bytes]
		lea r9, [rcx + 24]
		cmp r9, r8
		ja .cw64_ovf
		mov r10, [rdi + gt.GpuCmdBuf.ib_cpu_va]
		add r10, rcx
		mov dword [r10 + 0], PKT_WRITE64
		mov dword [r10 + 4], 24
		mov [r10 + 8], rsi
		mov [r10 + 16], rdx
		mov [rdi + gt.GpuCmdBuf.cursor_bytes], r9
		xor eax, eax
		ret
	.cw64_ovf:
		mov dword [rdi + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
		mov rax, gt.GPU_ERR_OVERFLOW
		ret
	.cw64_bad:
		mov rax, gt.GPU_ERR_INVALID
		ret

	cmd_timestamp:
		test rdi, rdi
		jz .cts_bad
		mov rdx, [rdi + gt.GpuCmdBuf.cursor_bytes]
		mov rcx, [rdi + gt.GpuCmdBuf.ib_cap_bytes]
		lea r8, [rdx + 16]
		cmp r8, rcx
		ja .cts_ovf
		mov r9, [rdi + gt.GpuCmdBuf.ib_cpu_va]
		add r9, rdx
		mov dword [r9 + 0], PKT_TIMESTAMP
		mov dword [r9 + 4], 16
		mov [r9 + 8], rsi
		mov [rdi + gt.GpuCmdBuf.cursor_bytes], r8
		xor eax, eax
		ret
	.cts_ovf:
		mov dword [rdi + gt.GpuCmdBuf.err], gt.GPU_ERR_OVERFLOW
		mov rax, gt.GPU_ERR_OVERFLOW
		ret
	.cts_bad:
		mov rax, gt.GPU_ERR_INVALID
		ret

	cmd_end:
		test rdi, rdi
		jz .ce_bad
		mov eax, [rdi + gt.GpuCmdBuf.err]
		test eax, eax
		jnz .ce_err
		xor eax, eax
		ret
	.ce_err:
		movsxd rax, eax
		ret
	.ce_bad:
		mov rax, gt.GPU_ERR_INVALID
		ret

	submit:
		frame save rbx, r12, r13, r14, outargs 48, locals(mcmd: u8[24], mkern: u8[16], sel_pso: u64, sel_buf: u64, sel_bytes: u64, sel_disp: u64, out_fence: u64, cb: u64, cur: u64, end_p: u64, disp: u64, pipe: u64, slot: u64), align 16
			test rdi, rdi
			jz .sub_bad
			test rsi, rsi
			jz .sub_bad
			mov rbx, rdi
			mov [rsp + frame.cb], rsi
			mov [rsp + frame.out_fence], rdx
			mov r12, [rbx + GpuDevice.mctx + mtl.MetalCtx.procs]

			mov rdi, rbx
			lea rsi, [rsp + frame.mcmd]
			call mtl.cmd_begin
			test rax, rax
			jnz .sub_io

			lea rdi, [rel _am_sel_pso]
			mov rax, [r12 + mtl.MetalProcs.sel_register_name]
			call rax // advise:contract mtl.cb_mtl_1
			mov [rsp + frame.sel_pso], rax

			lea rdi, [rel _am_sel_buf]
			mov rax, [r12 + mtl.MetalProcs.sel_register_name]
			call rax // advise:contract mtl.cb_mtl_1
			mov [rsp + frame.sel_buf], rax

			lea rdi, [rel _am_sel_bytes]
			mov rax, [r12 + mtl.MetalProcs.sel_register_name]
			call rax // advise:contract mtl.cb_mtl_1
			mov [rsp + frame.sel_bytes], rax

			lea rdi, [rel _am_sel_disp]
			mov rax, [r12 + mtl.MetalProcs.sel_register_name]
			call rax // advise:contract mtl.cb_mtl_1
			mov [rsp + frame.sel_disp], rax

			mov rax, [rsp + frame.cb]
			mov r13, [rax + gt.GpuCmdBuf.ib_cpu_va]
			mov rcx, [rax + gt.GpuCmdBuf.cursor_bytes]
			add rcx, r13
			mov [rsp + frame.end_p], rcx
			mov r14, [rsp + frame.mcmd + mtl.MetalCmdBuf.enc]

		.sub_pkt_lp:
			cmp r13, [rsp + frame.end_p]
			jae .sub_commit
			mov eax, [r13 + 0]
			cmp eax, PKT_DISPATCH
			jne .sub_pkt_next

			lea rcx, [r13 + 8]
			mov [rsp + frame.disp], rcx
			mov rdx, [rcx + gt.GpuDispatch.pipeline_ptr]
			test rdx, rdx
			jz .sub_pkt_next
			mov [rsp + frame.pipe], rdx

			mov rdx, [rdx + gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va]
			test rdx, rdx
			jnz .sub_have_pso
			mov rdi, rbx
			lea rsi, [rsp + frame.mkern]
			mov rax, [rsp + frame.pipe]
			mov rdx, [rax + gt.GpuPipeline.code_buf + gt.GpuBuffer.cpu_va]
			lea rcx, [rel _am_fn_main]
			call mtl.compile_msl
			test rax, rax
			jnz .sub_io_end
			mov rdx, [rsp + frame.mkern + mtl.MetalKernel.pso]
			mov rax, [rsp + frame.pipe]
			mov [rax + gt.GpuPipeline.code_buf + gt.GpuBuffer.gpu_va], rdx

		.sub_have_pso:
			mov rdi, r14
			mov rsi, [rsp + frame.sel_pso]
			mov rax, [r12 + mtl.MetalProcs.objc_msg_send]
			call rax // advise:contract mtl.cb_mtl_3

			mov qword [rsp + frame.slot], 0
		.sub_buf_lp:
			mov rcx, [rsp + frame.slot]
			mov rax, [rsp + frame.disp]
			mov r8, [rax + gt.GpuDispatch.buf_va + rcx * 8]
			test r8, r8
			jz .sub_buf_nx

			xor r9d, r9d
		.sub_slab_scan:
			mov rdx, [rbx + GpuDevice.slab_mtl + r9 * 8]
			test rdx, rdx
			jz .sub_slab_nx
			mov r10, [rbx + GpuDevice.slab_va + r9 * 8]
			cmp r8, r10
			jb .sub_slab_nx
			mov rcx, r8
			sub rcx, r10
			cmp rcx, [rbx + GpuDevice.slab_sz + r9 * 8]
			jae .sub_slab_nx

			mov rdi, r14
			mov rsi, [rsp + frame.sel_buf]
			mov r8, [rsp + frame.slot]
			mov rax, [r12 + mtl.MetalProcs.objc_msg_send]
			call rax // advise:contract mtl.cb_mtl_5
			jmp .sub_buf_nx

		.sub_slab_nx:
			inc r9
			cmp r9, METAL_MAX_SLABS
			jl .sub_slab_scan

		.sub_buf_nx:
			inc qword [rsp + frame.slot]
			cmp qword [rsp + frame.slot], 4
			jl .sub_buf_lp

			mov rax, [rsp + frame.disp]
			mov ecx, [rax + gt.GpuDispatch.num_uniforms]
			test ecx, ecx
			jz .sub_no_unif
			shl rcx, 2
			mov rdi, r14
			mov rsi, [rsp + frame.sel_bytes]
			lea rdx, [rax + gt.GpuDispatch.uniforms]
			mov r8d, 4
			mov rax, [r12 + mtl.MetalProcs.objc_msg_send]
			call rax // advise:contract mtl.cb_mtl_5
		.sub_no_unif:

			mov rcx, [rsp + frame.disp]
			mov eax, [rcx + gt.GpuDispatch.grid_x]
			mov [rsp + 0], rax
			mov eax, [rcx + gt.GpuDispatch.grid_y]
			mov [rsp + 8], rax
			mov eax, [rcx + gt.GpuDispatch.grid_z]
			mov [rsp + 16], rax
			mov rcx, [rsp + frame.pipe]
			mov eax, [rcx + gt.GpuPipeline.local_x]
			mov [rsp + 24], rax
			mov eax, [rcx + gt.GpuPipeline.local_y]
			mov [rsp + 32], rax
			mov eax, [rcx + gt.GpuPipeline.local_z]
			mov [rsp + 40], rax

			mov rdi, r14
			mov rsi, [rsp + frame.sel_disp]
			mov rax, [r12 + mtl.MetalProcs.objc_msg_send]
			call rax // advise:contract mtl.cb_mtl_2

		.sub_pkt_next:
			mov eax, [r13 + 4]
			add r13, rax
			jmp .sub_pkt_lp

		.sub_commit:
			mov rdi, rbx
			lea rsi, [rsp + frame.mcmd]
			call mtl.cmd_submit_wait

			mov rax, [rsp + frame.cb]
			mov r13, [rax + gt.GpuCmdBuf.ib_cpu_va]
		.sub_post_lp:
			cmp r13, [rsp + frame.end_p]
			jae .sub_post_done
			mov eax, [r13 + 0]
			mov ecx, [r13 + 4]
			cmp eax, PKT_WRITE32
			jne .sub_p64
			mov rdx, [r13 + 8]
			mov r8d, [r13 + 16]
			mov [rdx], r8d
			jmp .sub_post_nx
		.sub_p64:
			cmp eax, PKT_WRITE64
			jne .sub_pts
			mov rdx, [r13 + 8]
			mov r8, [r13 + 16]
			mov [rdx], r8
			jmp .sub_post_nx
		.sub_pts:
			cmp eax, PKT_TIMESTAMP
			jne .sub_post_nx
			mov r8, [r13 + 8]
			rdtsc
			shl rdx, 32
			or rax, rdx
			mov [r8], rax
		.sub_post_nx:
			add r13, rcx
			jmp .sub_post_lp
		.sub_post_done:

			mov rax, [rbx + GpuDevice.fence_val]
			inc rax
			mov [rbx + GpuDevice.fence_val], rax
			mov rcx, [rsp + frame.out_fence]
			test rcx, rcx
			jz .sub_ok
			mov [rcx + gt.GpuFence.value], rax
			lea rdx, [rbx + GpuDevice.fence_val]
			mov [rcx + gt.GpuFence.fence_cpu_va], rdx
			mov dword [rcx + gt.GpuFence.sync_obj], 0
			mov dword [rcx + gt.GpuFence.backend_tag], gt.GPU_BACKEND_APPLE_METAL
		.sub_ok:
			xor eax, eax
			jmp .sub_done
		.sub_io_end:
			mov rdi, rbx
			lea rsi, [rsp + frame.mcmd]
			call mtl.cmd_submit_wait
		.sub_io:
			mov rax, gt.GPU_ERR_IO
			jmp .sub_done
		.sub_bad:
			mov rax, gt.GPU_ERR_INVALID
		.sub_done:
		end
		ret

	wait:
		xor eax, eax
		ret

	poll:
		xor eax, eax
		ret

	exec_state:
		mov eax, 1
		ret

	fill_ops:
		test rdi, rdi
		jz .fo_bad
		lea r10, [rel dev_open]
		mov [rdi + gt.GpuBackendOps.fn_dev_open], r10
		lea r10, [rel dev_close]
		mov [rdi + gt.GpuBackendOps.fn_dev_close], r10
		lea r10, [rel slab_alloc]
		mov [rdi + gt.GpuBackendOps.fn_slab_alloc], r10
		lea r10, [rel slab_free]
		mov [rdi + gt.GpuBackendOps.fn_slab_free], r10
		lea r10, [rel slab_sync_host]
		mov [rdi + gt.GpuBackendOps.fn_slab_sync_host], r10
		lea r10, [rel pipeline_create]
		mov [rdi + gt.GpuBackendOps.fn_pipeline_create], r10
		lea r10, [rel cmd_begin]
		mov [rdi + gt.GpuBackendOps.fn_cmd_begin], r10
		lea r10, [rel cmd_dispatch]
		mov [rdi + gt.GpuBackendOps.fn_cmd_dispatch], r10
		lea r10, [rel cmd_barrier]
		mov [rdi + gt.GpuBackendOps.fn_cmd_barrier], r10
		lea r10, [rel cmd_write32]
		mov [rdi + gt.GpuBackendOps.fn_cmd_write32], r10
		lea r10, [rel cmd_write64]
		mov [rdi + gt.GpuBackendOps.fn_cmd_write64], r10
		lea r10, [rel cmd_timestamp]
		mov [rdi + gt.GpuBackendOps.fn_cmd_timestamp], r10
		lea r10, [rel cmd_end]
		mov [rdi + gt.GpuBackendOps.fn_cmd_end], r10
		lea r10, [rel submit]
		mov [rdi + gt.GpuBackendOps.fn_submit], r10
		lea r10, [rel wait]
		mov [rdi + gt.GpuBackendOps.fn_wait], r10
		lea r10, [rel poll]
		mov [rdi + gt.GpuBackendOps.fn_poll], r10
		xor eax, eax
		ret
	.fo_bad:
		mov rax, gt.GPU_ERR_INVALID
		ret

	_am_sel_pso:   byte "setComputePipelineState:", 0
	_am_sel_buf:   byte "setBuffer:offset:atIndex:", 0
	_am_sel_bytes: byte "setBytes:length:atIndex:", 0
	_am_sel_disp:  byte "dispatchThreadgroups:threadsPerThreadgroup:", 0
	_am_fn_main:   byte "sapphire_main", 0
	end

end

// Standard unified backend regions: core, compute, text, gfx.
region core, exec, align=16
end

region compute, exec, align=16
end

region text, align=16
	emit mem.text
	emit mtl.text
if_abi darwin_x64
	emit _be_text
end
end

region gfx, exec, align=16
	emit mgfx.text
end
