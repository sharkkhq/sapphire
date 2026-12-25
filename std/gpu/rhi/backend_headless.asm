// std/gpu/rhi/backend_headless.asm — Layer 1: Freestanding Deterministic Offscreen GPU Backend (All 6 ABIs)
// Dependencies: std/gpu/rhi/device.asm (Layer 0), std/gpu/shader_ir.asm (Layer 1) ONLY.
// Zero OS imports, zero syscalls, zero global mutable state, zero GPU hardware required.
// Emits 0 bytes on import. Pin-safe (never touches r15/x28/x18), <= 4 GP args, // hydro: annotated.
//
// Backs buffers and RGBA8/BGRA8/RGBA32F/D32F/R32U textures from the caller's arena_ptr,
// executes ShaderIr compute and VS/FS streams via a deterministic IEEE-754 software interpreter,
// and rasterizes triangles with edge functions, perspective-correct barycentrics, and D32F Z-buffer.

module_version 1, 0, 0

import "std/gpu/rhi/device.asm" as gd
import "std/gpu/shader_ir.asm" as shir

// ---- Headless Resource Limits ----
HL_MAX_BUFS     = 32
HL_MAX_TEXS     = 16
HL_MAX_PIPES    = 16
HL_MAX_VREGS    = 128
HL_MAX_VARYINGS = 16
HL_MAX_CF_DEPTH = 32

// ---- Internal Resource Table Entries (layout=c) ----
struct HlBufSlot, layout=c
	ptr:   u64
	size:  u64
	gen:   u32
	alive: u32
end
assert HlBufSlot.SIZE == 24

struct HlTexSlot, layout=c
	ptr:    u64
	size:   u64
	width:  u32
	height: u32
	format: u32
	gen:    u32
	alive:  u32
	_pad0:  u32
end
assert HlTexSlot.SIZE == 40

struct HlPipeSlot, layout=c
	cs_or_vs:    u64
	fs:          u64
	kind:        u32
	cull_mode:   u32
	front_face:  u32
	depth_cmp:   u32
	depth_write: u32
	vb_stride:   u32
	gen:         u32
	alive:       u32
end
assert HlPipeSlot.SIZE == 48

// ---- Headless Device State (allocated at start of caller arena, 2256 bytes) ----
struct HlState, layout=c
	ops:   gd.GfxBackendOps
	_pad0: u64
	bufs:  HlBufSlot[HL_MAX_BUFS]
	texs:  HlTexSlot[HL_MAX_TEXS]
	pipes: HlPipeSlot[HL_MAX_PIPES]
end
assert HlState.SIZE == 2384
assert HlState.ops == 0
assert HlState.bufs == 208
assert HlState.texs == 976
assert HlState.pipes == 1616

// ---- Shader Invocation Context (176 bytes, stack-allocated per draw/dispatch) ----
struct HlExecCtx, layout=c
	shader:      u64
		buf_ptrs:    u64[4]
		buf_sizes:   u64[4]
		unif_ptr:    u64
		unif_size:   u64
		push_ptr:    u64
		push_bytes:  u32
		prim_id:     u32
		sys_vals:    u32[9]
		instance_id: u32
		vb_vert_ptr:   u64
		bary_ptr:      u64
		tex0_slot:     u64
		dev_state:     u64
		vb_vert_avail: u64
	end
	assert HlExecCtx.SIZE == 184
	assert HlExecCtx.buf_ptrs == 8
	assert HlExecCtx.buf_sizes == 40
	assert HlExecCtx.sys_vals == 104
	assert HlExecCtx.vb_vert_ptr == 144
	assert HlExecCtx.bary_ptr == 152
	assert HlExecCtx.vb_vert_avail == 176

	// ---- Post-Transform Vertex Output (64 bytes) ----
	struct HlVertOut, layout=c
		sx:    u32
		sy:    u32
		ndc_z: u32
		inv_w: u32
		var:   u32[HL_MAX_VARYINGS]
	end
	assert HlVertOut.SIZE == 80
	assert HlVertOut.var == 16

	// ---- Public Contracts (<= 4 GP args, pin-safe across all 6 ABIs) ----

	// hydro: function get_ops(out_ops: *gd.GfxBackendOps)
	contract get_ops
		inputs    abi.arg0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function dev_init(dev: *gd.GfxDevice, desc: *const gd.GfxDeviceDesc): i32
	contract dev_init
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function dev_close(dev: *gd.GfxDevice): i32
	contract dev_close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function buf_create(dev: *gd.GfxDevice, desc: *const gd.GfxBufferDesc, out_h: *gd.GfxHandle): i32
	contract buf_create
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function buf_destroy(dev: *gd.GfxDevice, handle: u64): i32
	contract buf_destroy
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function buf_upload(dev: *gd.GfxDevice, handle: u64, src: *const u8, len: usize): i32
	contract buf_upload
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function buf_readback(dev: *gd.GfxDevice, handle: u64, dst: *u8, len: usize): i32
	contract buf_readback
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function tex_create(dev: *gd.GfxDevice, desc: *const gd.GfxTexDesc, out_h: *gd.GfxHandle): i32
	contract tex_create
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function tex_destroy(dev: *gd.GfxDevice, handle: u64): i32
	contract tex_destroy
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function tex_readback(dev: *gd.GfxDevice, handle: u64, dst: *u8, dst_cap: usize): i32
	contract tex_readback
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function pipe_create(dev: *gd.GfxDevice, desc: *const gd.GfxPipelineDesc, out_h: *gd.GfxHandle): i32
	contract pipe_create
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function pipe_destroy(dev: *gd.GfxDevice, handle: u64): i32
	contract pipe_destroy
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function cmd_begin(dev: *gd.GfxDevice, cmd: *gd.GfxCmdBuf): i32
	contract cmd_begin
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function cmd_end(cmd: *gd.GfxCmdBuf): i32
	contract cmd_end
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function cmd_submit(dev: *gd.GfxDevice, cmd: *gd.GfxCmdBuf): i32
	contract cmd_submit
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function cmd_wait(dev: *gd.GfxDevice, cmd: *gd.GfxCmdBuf): i32
	contract cmd_wait
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function cmd_dispatch(cmd: *gd.GfxCmdBuf, desc: *const gd.GfxDispatchDesc): i32
	contract cmd_dispatch
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1792
		stack_net 0
	end

	// hydro: function cmd_begin_pass(cmd: *gd.GfxCmdBuf, desc: *const gd.GfxPassDesc): i32
	contract cmd_begin_pass
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	// hydro: function cmd_draw(cmd: *gd.GfxCmdBuf, desc: *const gd.GfxDrawDesc): i32
	contract cmd_draw
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 3584
		stack_net 0
	end

	// hydro: function cmd_end_pass(cmd: *gd.GfxCmdBuf): i32
	contract cmd_end_pass
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function cmd_barrier(cmd: *gd.GfxCmdBuf, flags: u32): i32
	contract cmd_barrier
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function swap_init(dev: *gd.GfxDevice, sc: *gd.GfxSwapchain, desc: *const gd.GfxSwapchainDesc): i32
	contract swap_init
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	// hydro: function swap_acquire(sc: *gd.GfxSwapchain, out_tex: *gd.GfxHandle): i32
	contract swap_acquire
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function swap_present(sc: *gd.GfxSwapchain, tex: u64): i32
	contract swap_present
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function swap_resize(sc: *gd.GfxSwapchain, width: u32, height: u32): i32
	contract swap_resize
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	// hydro: function swap_destroy(sc: *gd.GfxSwapchain): i32
	contract swap_destroy
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	// ---- Internal Helper Contracts ----

	contract _memzero
		inputs    abi.arg0, abi.arg1
		clobbers  abi.arg0, abi.arg1, abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract _memcpy
		inputs    abi.arg0, abi.arg1, abi.arg2
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract _arena_alloc
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _lookup_buf
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _lookup_tex
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _lookup_pipe
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _f32_binop
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _f32_unop
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _f32_cmp
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _f32_pack_rgba8
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract _cmp_val
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 64
		stack_net 0
	end

	contract _exec_shader
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 896
		stack_net 0
	end

	contract _raster_tri
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1792
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=16
		emit_once shir.packed_math

	// ---- Portable Memory & Arena Helpers ----

	_memzero:
		do
			let dst @ abi.arg0, n @ abi.arg1, z @ abi.t0
			z = 0
			while n ~= 0 do
				mem8[dst] = z
				dst += 1
				n -= 1
			end
			ret
		end

	_memcpy:
		do
			let dst @ abi.arg0, src @ abi.arg1, n @ abi.arg2, b @ abi.t0
			while n ~= 0 do
				b = mem8[src]
				mem8[dst] = b
				src += 1
				dst += 1
				n -= 1
			end
			ret
		end

	// _arena_alloc(arg0=GfxDevice*, arg1=size) -> ret0=ptr or 0 on OOM (overflow-safe)
	_arena_alloc:
		do
			let dev @ abi.arg0, sz @ abi.arg1, used @ abi.arg2, cap @ abi.t0, rem @ abi.t1, res @ abi.ret0
			if sz == 0 then
				sz = 16
			end
			used = mem64[dev + gd.GfxDevice.arena_used]
			cap = mem64[dev + gd.GfxDevice.arena_cap]
			if used >u cap then
				res = 0
				ret
			end
			rem := cap
			rem -= used
			// Reject before sz += 15 so alignment can never wrap u64
			if sz >u rem then
				res = 0
				ret
			end
			movi @cap, 0xFFFFFFFFFFFFFFE0
			if sz >u cap then
				res = 0
				ret
			end
			sz += 15
			sz &= -16
			if sz >u rem then
				res = 0
				ret
			end
			rem := used
			rem += sz
			mem64[dev + gd.GfxDevice.arena_used] = rem
			res = mem64[dev + gd.GfxDevice.arena_ptr]
			res += used
			ret
		end

	// _lookup_buf(arg0=HlState*, arg1=handle_u64) -> ret0=HlBufSlot* or 0
	_lookup_buf:
		do
			let st @ abi.arg0, h @ abi.arg1, idx @ abi.t0, gen @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			idx:32 := h:32
			gen := h
			gen >>= 32
			if idx:32 == 0 then
				res = 0
				ret
			end
			if idx:32 >u HL_MAX_BUFS then
				res = 0
				ret
			end
			idx -= 1
			gen = HlBufSlot.SIZE
			idx *= gen
			idx += HlState.bufs
			res := st
			res += idx
			gen := h
			gen >>= 32
			idx = mem32[res + HlBufSlot.alive]
			if idx:32 == 0 then
				res = 0
				ret
			end
			idx = mem32[res + HlBufSlot.gen]
			if idx:32 ~= gen:32 then
				res = 0
				ret
			end
			ret
		end

	// _lookup_tex(arg0=HlState*, arg1=handle_u64) -> ret0=HlTexSlot* or 0
	_lookup_tex:
		do
			let st @ abi.arg0, h @ abi.arg1, idx @ abi.t0, gen @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			idx:32 := h:32
			gen := h
			gen >>= 32
			if idx:32 == 0 then
				res = 0
				ret
			end
			if idx:32 >u HL_MAX_TEXS then
				res = 0
				ret
			end
			idx -= 1
			gen = HlTexSlot.SIZE
			idx *= gen
			idx += HlState.texs
			res := st
			res += idx
			gen := h
			gen >>= 32
			idx = mem32[res + HlTexSlot.alive]
			if idx:32 == 0 then
				res = 0
				ret
			end
			idx = mem32[res + HlTexSlot.gen]
			if idx:32 ~= gen:32 then
				res = 0
				ret
			end
			ret
		end

	// _lookup_pipe(arg0=HlState*, arg1=handle_u64) -> ret0=HlPipeSlot* or 0
	_lookup_pipe:
		do
			let st @ abi.arg0, h @ abi.arg1, idx @ abi.t0, gen @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			idx:32 := h:32
			gen := h
			gen >>= 32
			if idx:32 == 0 then
				res = 0
				ret
			end
			if idx:32 >u HL_MAX_PIPES then
				res = 0
				ret
			end
			idx -= 1
			gen = HlPipeSlot.SIZE
			idx *= gen
			idx += HlState.pipes
			res := st
			res += idx
			gen := h
			gen >>= 32
			idx = mem32[res + HlPipeSlot.alive]
			if idx:32 == 0 then
				res = 0
				ret
			end
			idx = mem32[res + HlPipeSlot.gen]
			if idx:32 ~= gen:32 then
				res = 0
				ret
			end
			ret
		end

	// ---- Deterministic IEEE-754 f32 Leaf Helpers (SSE2 on x86-64, FP on AArch64) ----

	// _f32_binop(arg0=a_bits, arg1=b_bits, arg2=op: 0=add,1=sub,2=mul,3=div,4=min,5=max) -> ret0=bits
	_f32_binop:
		if_arch x86_64
			if_abi win64_x64
				movd xmm0, ecx
				movd xmm1, edx
				mov eax, r8d
			else
				movd xmm0, edi
				movd xmm1, esi
				mov eax, edx
			end
			cmp eax, 0
			je .b_add
			cmp eax, 1
			je .b_sub
			cmp eax, 2
			je .b_mul
			cmp eax, 3
			je .b_div
			cmp eax, 4
			je .b_min
			maxss xmm0, xmm1
			movd eax, xmm0
			ret
		.b_add:
			addss xmm0, xmm1
			movd eax, xmm0
			ret
		.b_sub:
			subss xmm0, xmm1
			movd eax, xmm0
			ret
		.b_mul:
			mulss xmm0, xmm1
			movd eax, xmm0
			ret
		.b_div:
			divss xmm0, xmm1
			movd eax, xmm0
			ret
		.b_min:
			minss xmm0, xmm1
			movd eax, xmm0
			ret
		elseif_arch aarch64
			fmov s0, w0
			fmov s1, w1
			cmp w2, 0
			b.eq .b_add
			cmp w2, 1
			b.eq .b_sub
			cmp w2, 2
			b.eq .b_mul
			cmp w2, 3
			b.eq .b_div
			cmp w2, 4
			b.eq .b_min
			fmax s0, s0, s1
			fmov w0, s0
			ret
		.b_add:
			fadd s0, s0, s1
			fmov w0, s0
			ret
		.b_sub:
			fsub s0, s0, s1
			fmov w0, s0
			ret
		.b_mul:
			fmul s0, s0, s1
			fmov w0, s0
			ret
		.b_div:
			fdiv s0, s0, s1
			fmov w0, s0
			ret
		.b_min:
			fmin s0, s0, s1
			fmov w0, s0
			ret
		end

		// _f32_unop(arg0=a_bits, arg1=op: 0=sqrt,1=floor,2=u32_to_f32,3=f32_to_u32,4=s32_to_f32,5=f32_to_s32,6=rcp,7=rsq,8=sat)
	_f32_unop:
		if_arch x86_64
			if_abi win64_x64
				mov eax, ecx
				mov r9d, edx
			else
				mov eax, edi
				mov r9d, esi
			end
			cmp r9d, 0
			je .u_sqrt
			cmp r9d, 1
			je .u_floor
			cmp r9d, 2
			je .u_u2f
			cmp r9d, 3
			je .u_f2u
			cmp r9d, 4
			je .u_s2f
			cmp r9d, 5
			je .u_f2s
			cmp r9d, 6
			je .u_rcp
			cmp r9d, 7
			je .u_rsq
			movd xmm0, eax
			xorps xmm1, xmm1
			maxss xmm0, xmm1
			mov eax, 0x3F800000
			movd xmm1, eax
			minss xmm0, xmm1
			movd eax, xmm0
			ret
		.u_sqrt:
			movd xmm0, eax
			sqrtss xmm0, xmm0
			movd eax, xmm0
			ret
		.u_floor:
			mov r9d, eax
			and r9d, 0x7FFFFFFF
			test r9d, r9d
			jz .u_floor_ret
			cmp r9d, 0x4B000000
			jae .u_floor_ret
			movd xmm0, eax
			cvttss2si eax, xmm0
			cvtsi2ss xmm1, eax
			ucomiss xmm0, xmm1
			jae .u_floor_done
			sub eax, 1
			cvtsi2ss xmm1, eax
		.u_floor_done:
			movd eax, xmm1
		.u_floor_ret:
			ret
		.u_u2f:
			mov eax, eax
			cvtsi2ss xmm0, rax
			movd eax, xmm0
			ret
		.u_f2u:
			movd xmm0, eax
			cvttss2si rax, xmm0
			mov eax, eax
			ret
		.u_s2f:
			cvtsi2ss xmm0, eax
			movd eax, xmm0
			ret
		.u_f2s:
			movd xmm0, eax
			cvttss2si eax, xmm0
			ret
		.u_rcp:
			movd xmm1, eax
			mov eax, 0x3F800000
			movd xmm0, eax
			divss xmm0, xmm1
			movd eax, xmm0
			ret
		.u_rsq:
			movd xmm1, eax
			sqrtss xmm1, xmm1
			mov eax, 0x3F800000
			movd xmm0, eax
			divss xmm0, xmm1
			movd eax, xmm0
			ret
		elseif_arch aarch64
			cmp w1, 0
			b.eq .u_sqrt
			cmp w1, 1
			b.eq .u_floor
			cmp w1, 2
			b.eq .u_u2f
			cmp w1, 3
			b.eq .u_f2u
			cmp w1, 4
			b.eq .u_s2f
			cmp w1, 5
			b.eq .u_f2s
			cmp w1, 6
			b.eq .u_rcp
			cmp w1, 7
			b.eq .u_rsq
			fmov s0, w0
			mov w9, 0
			fmov s1, w9
			fmax s0, s0, s1
			movz w9, 0x3F80, lsl 16
			fmov s1, w9
			fmin s0, s0, s1
			fmov w0, s0
			ret
		.u_sqrt:
			fmov s0, w0
			fsqrt s0, s0
			fmov w0, s0
			ret
		.u_floor:
			fmov s0, w0
			frintm s0, s0
			fmov w0, s0
			ret
		.u_u2f:
			ucvtf s0, w0
			fmov w0, s0
			ret
		.u_f2u:
			fmov s0, w0
			fcvtzu w0, s0
			ret
		.u_s2f:
			scvtf s0, w0
			fmov w0, s0
			ret
		.u_f2s:
			fmov s0, w0
			fcvtzs w0, s0
			ret
		.u_rcp:
			fmov s1, w0
			movz w9, 0x3F80, lsl 16
			fmov s0, w9
			fdiv s0, s0, s1
			fmov w0, s0
			ret
		.u_rsq:
			fmov s1, w0
			fsqrt s1, s1
			movz w9, 0x3F80, lsl 16
			fmov s0, w9
			fdiv s0, s0, s1
			fmov w0, s0
			ret
		end

		// _f32_cmp(arg0=a_bits, arg1=b_bits, arg2=SH_CMP_*: 0=LT,1=LE,2=GT,3=GE,4=EQ,5=NE) -> ret0=0/1
	_f32_cmp:
		if_arch x86_64
			if_abi win64_x64
				movd xmm0, ecx
				movd xmm1, edx
				mov r9d, r8d
			else
				movd xmm0, edi
				movd xmm1, esi
				mov r9d, edx
			end
			xor eax, eax
			test r9d, r9d
			jz .c_lt
			cmp r9d, 1
			je .c_le
			cmp r9d, 2
			je .c_gt
			cmp r9d, 3
			je .c_ge
			cmp r9d, 4
			je .c_eq
			ucomiss xmm0, xmm1
			jp .c_one
			jne .c_one
			ret
		.c_lt:
			ucomiss xmm0, xmm1
			jp .c_ret
			jb .c_one
			ret
		.c_le:
			ucomiss xmm0, xmm1
			jp .c_ret
			jbe .c_one
			ret
		.c_gt:
			ucomiss xmm0, xmm1
			jp .c_ret
			ja .c_one
			ret
		.c_ge:
			ucomiss xmm0, xmm1
			jp .c_ret
			jae .c_one
			ret
		.c_eq:
			ucomiss xmm0, xmm1
			jp .c_ret
			je .c_one
		.c_ret:
			ret
		.c_one:
			mov eax, 1
			ret
		elseif_arch aarch64
			fmov s0, w0
			fmov s1, w1
			mov w0, 0
			cbz w2, .c_lt
			cmp w2, 1
			b.eq .c_le
			cmp w2, 2
			b.eq .c_gt
			cmp w2, 3
			b.eq .c_ge
			cmp w2, 4
			b.eq .c_eq
			fcmp s0, s1
			b.vs .c_one
			b.ne .c_one
			ret
		.c_lt:
			fcmp s0, s1
			b.vs .c_ret
			b.mi .c_one
			ret
		.c_le:
			fcmp s0, s1
			b.vs .c_ret
			b.ls .c_one
			ret
		.c_gt:
			fcmp s0, s1
			b.vs .c_ret
			b.gt .c_one
			ret
		.c_ge:
			fcmp s0, s1
			b.vs .c_ret
			b.ge .c_one
			ret
		.c_eq:
			fcmp s0, s1
			b.vs .c_ret
			b.eq .c_one
		.c_ret:
			ret
		.c_one:
			mov w0, 1
			ret
		end

		// _f32_pack_rgba8(arg0=r_f32, arg1=g_f32, arg2=b_f32, arg3=a_f32) -> ret0=u32 RGBA8
	_f32_pack_rgba8:
		do
			let sr @ abi.s0, sg @ abi.s1, sb @ abi.s2, sa @ abi.s3, acc @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
				sr := a0
				sg := a1
				sb := a2
				sa := a3
				// R
				a0 := sr
				a1 = 8
				invoke _f32_unop
				a0 := r0
				movi @a1, 0x437F0000
				a2 = 2
				invoke _f32_binop
				a0 := r0
				movi @a1, 0x3F000000
				a2 = 0
				invoke _f32_binop
				a0 := r0
				a1 = 3
				invoke _f32_unop
				acc := r0
				acc &= 0xFF
				// G
				a0 := sg
				a1 = 8
				invoke _f32_unop
				a0 := r0
				movi @a1, 0x437F0000
				a2 = 2
				invoke _f32_binop
				a0 := r0
				movi @a1, 0x3F000000
				a2 = 0
				invoke _f32_binop
				a0 := r0
				a1 = 3
				invoke _f32_unop
				r0 &= 0xFF
				r0 <<= 8
				acc |= r0
				// B
				a0 := sb
				a1 = 8
				invoke _f32_unop
				a0 := r0
				movi @a1, 0x437F0000
				a2 = 2
				invoke _f32_binop
				a0 := r0
				movi @a1, 0x3F000000
				a2 = 0
				invoke _f32_binop
				a0 := r0
				a1 = 3
				invoke _f32_unop
				r0 &= 0xFF
				r0 <<= 16
				acc |= r0
				// A
				a0 := sa
				a1 = 8
				invoke _f32_unop
				a0 := r0
				movi @a1, 0x437F0000
				a2 = 2
				invoke _f32_binop
				a0 := r0
				movi @a1, 0x3F000000
				a2 = 0
				invoke _f32_binop
				a0 := r0
				a1 = 3
				invoke _f32_unop
				r0 &= 0xFF
				r0 <<= 24
				acc |= r0
				r0 := acc
			end
			ret
		end

	// _cmp_val(arg0=val0, arg1=val1, arg2=cmp | (cmptype << 8)) -> ret0=0/1
	_cmp_val:
		do
			let val0 @ abi.arg0, val1 @ abi.arg1, imm @ abi.arg2, va @ abi.arg3
			let cmp_op @ abi.t0, cmp_ty @ abi.t1, res @ abi.ret0
			frame save abi.lr, align 16
				cmp_op := imm
				cmp_op &= 0xFF
				cmp_ty := imm
				cmp_ty >>= 8
				cmp_ty &= 0xFF
				if cmp_ty == shir.SH_CMPTYPE_F32 then
					imm := cmp_op
					invoke _f32_cmp
				elseif cmp_ty == shir.SH_CMPTYPE_S32 then
					va := val0
					res = 0
					match cmp_op
						when shir.SH_CMP_LT then
							if va:32 <s val1:32 then
								res = 1
							end
						when shir.SH_CMP_LE then
							if va:32 <=s val1:32 then
								res = 1
							end
						when shir.SH_CMP_GT then
							if va:32 >s val1:32 then
								res = 1
							end
						when shir.SH_CMP_GE then
							if va:32 >=s val1:32 then
								res = 1
							end
						when shir.SH_CMP_EQ then
							if va:32 == val1:32 then
								res = 1
							end
						else
							if va:32 ~= val1:32 then
								res = 1
							end
					end
				else
					va := val0
					res = 0
					match cmp_op
						when shir.SH_CMP_LT then
							if va:32 <u val1:32 then
								res = 1
							end
						when shir.SH_CMP_LE then
							if va:32 <=u val1:32 then
								res = 1
							end
						when shir.SH_CMP_GT then
							if va:32 >u val1:32 then
								res = 1
							end
						when shir.SH_CMP_GE then
							if va:32 >=u val1:32 then
								res = 1
							end
						when shir.SH_CMP_EQ then
							if va:32 == val1:32 then
								res = 1
							end
						else
							if va:32 ~= val1:32 then
								res = 1
							end
					end
				end
			end
			ret
		end

	// ============================================================================
	// Deterministic ShaderIr Software Interpreter (Compute / Vertex / Fragment)
	// _exec_shader(arg0=HlExecCtx*, arg1=u32* vregs_out[HL_MAX_VREGS]) -> ret0=GFX_OK/-err
	// ============================================================================

	_exec_shader:
		do
			let ctx @ abi.s0, vregs @ abi.s1, pc @ abi.s2, t_op @ abi.s3, tmp_s @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(ops_ptr: u64, ops_cnt: u64, loop_stack: u64[HL_MAX_CF_DEPTH], loop_sp: u64, cur_dst: u64, cur_s0: u64, cur_s1: u64, cur_imm: u64), align 16
				ctx := a0
				vregs := a1

				a0 := vregs
				a1 = HL_MAX_VREGS * 4
				invoke _memzero

				t0 = mem64[ctx + HlExecCtx.shader]
				if t0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				t1 = mem64[t0 + shir.ShaderIr.ops]
				mem64[stack + frame.ops_ptr] = t1
				t1 = mem64[t0 + shir.ShaderIr.count]
				mem64[stack + frame.ops_cnt] = t1
				t0 = 0
				mem64[stack + frame.loop_sp] = t0
				pc = 0

				.loop:
				t0 = mem64[stack + frame.ops_cnt]
				if pc >=u t0 then
					r0 = gd.GFX_OK
					goto .done
				end
				t1 = mem64[stack + frame.ops_ptr]
				t0 := pc
				t0 <<= 3
				t1 += t0
				t_op = mem8[t1 + shir.ShaderIrOp.op]
				t0 = mem8[t1 + shir.ShaderIrOp.dst]
				mem64[stack + frame.cur_dst] = t0
				t0 = mem8[t1 + shir.ShaderIrOp.src0]
				mem64[stack + frame.cur_s0] = t0
				t0 = mem8[t1 + shir.ShaderIrOp.src1]
				mem64[stack + frame.cur_s1] = t0
				t0 = mem32[t1 + shir.ShaderIrOp.imm32]
				mem64[stack + frame.cur_imm] = t0
				pc += 1

				if t_op == shir.SH_OP_END then
					r0 = gd.GFX_OK
					goto .done
				end

				// Strict vreg bounds validation (<u HL_MAX_VREGS = 128) for all opcodes
				t0 = mem64[stack + frame.cur_dst]
				if t0 >=u HL_MAX_VREGS then
					r0 = gd.GFX_ERR_OUT_OF_RANGE
					goto .done
				end
				t0 = mem64[stack + frame.cur_s1]
				if t0 >=u HL_MAX_VREGS then
					r0 = gd.GFX_ERR_OUT_OF_RANGE
					goto .done
				end
				if t_op ~= shir.SH_OP_LOAD_PC_U32 then
					t0 = mem64[stack + frame.cur_s0]
					if t0 >=u HL_MAX_VREGS then
						r0 = gd.GFX_ERR_OUT_OF_RANGE
						goto .done
					end
				end

				match t_op
					when shir.SH_OP_MOV_IMM then
						t0 = mem64[stack + frame.cur_dst]
						t1 = mem64[stack + frame.cur_imm]
						if t0 <u HL_MAX_VREGS then
							mem32[vregs + t0 * 4] = t1
						end
					when shir.SH_OP_MOV_REG then
						t0 = mem64[stack + frame.cur_s0]
						t1 = 0
						if t0 <u HL_MAX_VREGS then
							t1 = mem32[vregs + t0 * 4]
						end
						t0 = mem64[stack + frame.cur_dst]
						if t0 <u HL_MAX_VREGS then
							mem32[vregs + t0 * 4] = t1
						end
					when shir.SH_OP_MOV_UNIFORM then
						t0 = mem64[stack + frame.cur_s0]
						a3 = mem64[ctx + HlExecCtx.unif_ptr]
						a1 = mem64[ctx + HlExecCtx.unif_size]
						t1 := t0
						t1 <<= 2
						a2 := t1
						a2 += 4
						r0 = 0
						if a3 ~= 0 then
							if a2 <=u a1 then
								r0 = mem32[a3 + t1]
							end
						end
						t0 = mem64[stack + frame.cur_dst]
						if t0 <u HL_MAX_VREGS then
							mem32[vregs + t0 * 4] = r0
						end
					when shir.SH_OP_MOV_SYS then
						t0 = mem64[stack + frame.cur_s0]
						a3 = 0
						if t0 <u 9 then
							a1 := t0
							a1 <<= 2
							a1 += HlExecCtx.sys_vals
							a3 = mem32[ctx + a1]
						elseif t0 == shir.SH_SYS_INSTANCE_ID then
							a3 = mem32[ctx + HlExecCtx.instance_id]
						elseif t0 == shir.SH_SYS_PRIM_ID then
							a3 = mem32[ctx + HlExecCtx.prim_id]
						elseif t0 >=u shir.SH_SYS_IN_POS_X then
							if t0 <=u shir.SH_SYS_IN_UV_W then
								a1 = mem64[ctx + HlExecCtx.vb_vert_ptr]
								a2 = mem64[ctx + HlExecCtx.vb_vert_avail]
								if a1 ~= 0 then
									t1 := t0
									t1 -= shir.SH_SYS_IN_POS_X
									t1 <<= 2
									a0 := t1
									a0 += 4
									if a0 <=u a2 then
										a3 = mem32[a1 + t1]
									end
								end
							end
						end
						t0 = mem64[stack + frame.cur_dst]
						if t0 <u HL_MAX_VREGS then
							mem32[vregs + t0 * 4] = a3
						end
					when shir.SH_OP_ADD_U32 then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						t0 = mem32[vregs + a0 * 4]
						t1 = mem32[vregs + a1 * 4]
						t0:32 += t1:32
						a2 = mem64[stack + frame.cur_dst]
						mem32[vregs + a2 * 4] = t0
					when shir.SH_OP_SUB_U32 then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						t0 = mem32[vregs + a0 * 4]
						t1 = mem32[vregs + a1 * 4]
						t0:32 -= t1:32
						a2 = mem64[stack + frame.cur_dst]
						mem32[vregs + a2 * 4] = t0
					when shir.SH_OP_MUL_U32 then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						t0 = mem32[vregs + a0 * 4]
						t1 = mem32[vregs + a1 * 4]
						t0:32 *= t1:32
						a2 = mem64[stack + frame.cur_dst]
						mem32[vregs + a2 * 4] = t0
					when shir.SH_OP_AND_U32 then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						t0 = mem32[vregs + a0 * 4]
						t1 = mem32[vregs + a1 * 4]
						t0:32 &= t1:32
						a2 = mem64[stack + frame.cur_dst]
						mem32[vregs + a2 * 4] = t0
					when shir.SH_OP_OR_U32 then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						t0 = mem32[vregs + a0 * 4]
						t1 = mem32[vregs + a1 * 4]
						t0:32 |= t1:32
						a2 = mem64[stack + frame.cur_dst]
						mem32[vregs + a2 * 4] = t0
					when shir.SH_OP_XOR_U32 then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						t0 = mem32[vregs + a0 * 4]
						t1 = mem32[vregs + a1 * 4]
						t0:32 ~= t1:32
						a2 = mem64[stack + frame.cur_dst]
						mem32[vregs + a2 * 4] = t0
					when shir.SH_OP_SHL_U32_IMM then
						a0 = mem64[stack + frame.cur_s0]
						t0 = mem32[vregs + a0 * 4]
						t1 = mem64[stack + frame.cur_imm]
						t1 &= 31
						while t1 ~= 0 do
							t0:32 <<= 1
							t1 -= 1
						end
						a2 = mem64[stack + frame.cur_dst]
						mem32[vregs + a2 * 4] = t0
					when shir.SH_OP_SHR_U32_IMM then
						a0 = mem64[stack + frame.cur_s0]
						t0 = mem32[vregs + a0 * 4]
						t1 = mem64[stack + frame.cur_imm]
						t1 &= 31
						while t1 ~= 0 do
							t0:32 >>= 1
							t1 -= 1
						end
						a2 = mem64[stack + frame.cur_dst]
						mem32[vregs + a2 * 4] = t0
					when shir.SH_OP_ADD_U32_IMM then
						a0 = mem64[stack + frame.cur_s0]
						t0 = mem32[vregs + a0 * 4]
						t1 = mem64[stack + frame.cur_imm]
						t0:32 += t1:32
						a2 = mem64[stack + frame.cur_dst]
						mem32[vregs + a2 * 4] = t0
					when shir.SH_OP_AND_U32_IMM then
						a0 = mem64[stack + frame.cur_s0]
						t0 = mem32[vregs + a0 * 4]
						t1 = mem64[stack + frame.cur_imm]
						t0:32 &= t1:32
						a2 = mem64[stack + frame.cur_dst]
						mem32[vregs + a2 * 4] = t0
					when shir.SH_OP_OR_U32_IMM then
						a0 = mem64[stack + frame.cur_s0]
						t0 = mem32[vregs + a0 * 4]
						t1 = mem64[stack + frame.cur_imm]
						t0:32 |= t1:32
						a2 = mem64[stack + frame.cur_dst]
						mem32[vregs + a2 * 4] = t0
					when shir.SH_OP_STORE_U32 then
						a0 = mem64[stack + frame.cur_dst]
						if a0 <u 4 then
							t0 := a0
							t0 <<= 3
							a1 := t0
							a1 += HlExecCtx.buf_ptrs
							a2 = mem64[ctx + a1]
							a1 := t0
							a1 += HlExecCtx.buf_sizes
							a3 = mem64[ctx + a1]
							t0 = mem64[stack + frame.cur_s0]
							t0 = mem32[vregs + t0 * 4]
							t1 := t0
							t1 += 4
							if a2 ~= 0 then
								if t1 <=u a3 then
									a1 = mem64[stack + frame.cur_s1]
									a1 = mem32[vregs + a1 * 4]
									mem32[a2 + t0] = a1
								end
							end
						end
					when shir.SH_OP_LOAD_U32 then
						t0 = mem64[stack + frame.cur_s0]
						r0 = 0
						if t0 <u 4 then
							t0 <<= 3
							a1 := t0
							a1 += HlExecCtx.buf_ptrs
							a2 = mem64[ctx + a1]
							a1 := t0
							a1 += HlExecCtx.buf_sizes
							a3 = mem64[ctx + a1]
							t0 = mem64[stack + frame.cur_s1]
							t0 = mem32[vregs + t0 * 4]
							t1 := t0
							t1 += 4
							if a2 ~= 0 then
								if t1 <=u a3 then
									r0 = mem32[a2 + t0]
								end
							end
						end
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FADD then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem32[vregs + a1 * 4]
						a2 = 0
						invoke _f32_binop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FSUB then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem32[vregs + a1 * 4]
						a2 = 1
						invoke _f32_binop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FMUL then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem32[vregs + a1 * 4]
						a2 = 2
						invoke _f32_binop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FMIN then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem32[vregs + a1 * 4]
						a2 = 4
						invoke _f32_binop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FMAX then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem32[vregs + a1 * 4]
						a2 = 5
						invoke _f32_binop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_DOT4_I8, shir.SH_OP_DOT4_U8 then
						a3 = mem64[stack + frame.cur_imm]
						if a3 >=u HL_MAX_VREGS then
							r0 = gd.GFX_ERR_OUT_OF_RANGE
							goto .done
						end
						a0 := t_op
						a1 = mem64[stack + frame.cur_s0]
						a2 = mem64[stack + frame.cur_s1]
						a1:32 = mem32[vregs + a1 * 4]
						a2:32 = mem32[vregs + a2 * 4]
						a3:32 = mem32[vregs + a3 * 4]
						invoke shir.eval_dot4
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0:32
					when shir.SH_OP_FMA then
						a1 = mem64[stack + frame.cur_imm]
						if a1 >=u HL_MAX_VREGS then
							r0 = gd.GFX_ERR_OUT_OF_RANGE
							goto .done
						end
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem32[vregs + a1 * 4]
						a2 = 2
						invoke _f32_binop
						a0 := r0
						a1 = mem64[stack + frame.cur_imm]
						a1 = mem32[vregs + a1 * 4]
						a2 = 0
						invoke _f32_binop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FNEG then
						a0 = mem64[stack + frame.cur_s0]
						t0 = mem32[vregs + a0 * 4]
						movi @t1, 0x80000000
						t0:32 ~= t1:32
						a2 = mem64[stack + frame.cur_dst]
						mem32[vregs + a2 * 4] = t0
					when shir.SH_OP_FABS then
						a0 = mem64[stack + frame.cur_s0]
						t0 = mem32[vregs + a0 * 4]
						movi @t1, 0x7FFFFFFF
						t0:32 &= t1:32
						a2 = mem64[stack + frame.cur_dst]
						mem32[vregs + a2 * 4] = t0
					when shir.SH_OP_FRCP then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = 6
						invoke _f32_unop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FRSQ then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = 7
						invoke _f32_unop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FSQRT then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = 0
						invoke _f32_unop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FFLOOR then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = 1
						invoke _f32_unop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_U32_TO_F32 then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = 2
						invoke _f32_unop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_F32_TO_U32 then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = 3
						invoke _f32_unop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_S32_TO_F32 then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = 4
						invoke _f32_unop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_F32_TO_S32 then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = 5
						invoke _f32_unop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_BARY_F then
						t0 = mem64[stack + frame.cur_s0]
						a3 = mem64[ctx + HlExecCtx.bary_ptr]
						r0 = 0
						if a3 ~= 0 then
							if t0 <u HL_MAX_VARYINGS then
								r0 = mem32[a3 + t0 * 4]
							end
						end
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_SELECT then
						a0 = mem64[stack + frame.cur_s0]
						t0 = mem32[vregs + a0 * 4]
						if t0:32 ~= 0 then
							a1 = mem64[stack + frame.cur_s1]
						else
							a1 = mem64[stack + frame.cur_imm]
							if a1 >=u HL_MAX_VREGS then
								r0 = gd.GFX_ERR_OUT_OF_RANGE
								goto .done
							end
						end
						t1 = mem32[vregs + a1 * 4]
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = t1
					when shir.SH_OP_CMP then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem32[vregs + a1 * 4]
						a2 = mem64[stack + frame.cur_imm]
						invoke _cmp_val
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FADD_IMM then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem64[stack + frame.cur_imm]
						a2 = 0
						invoke _f32_binop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FSUB_IMM then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem64[stack + frame.cur_imm]
						a2 = 1
						invoke _f32_binop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FMUL_IMM then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem64[stack + frame.cur_imm]
						a2 = 2
						invoke _f32_binop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FMIN_IMM then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem64[stack + frame.cur_imm]
						a2 = 4
						invoke _f32_binop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FMAX_IMM then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem64[stack + frame.cur_imm]
						a2 = 5
						invoke _f32_binop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_FSAT then
						a0 = mem64[stack + frame.cur_s0]
						a0 = mem32[vregs + a0 * 4]
						a1 = 8
						invoke _f32_unop
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_IF then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem32[vregs + a1 * 4]
						a2 = mem64[stack + frame.cur_imm]
						invoke _cmp_val
						if r0 == 0 then
							tmp_s = 1
							a0 = mem64[stack + frame.ops_ptr]
							a1 = mem64[stack + frame.ops_cnt]
							while pc <u a1 do
								t0 := pc
								t0 <<= 3
								t1 = mem8[a0 + t0]
								pc += 1
								if t1 == shir.SH_OP_IF then
									tmp_s += 1
								elseif t1 == shir.SH_OP_ENDIF then
									tmp_s -= 1
									if tmp_s == 0 then
										break
									end
								elseif t1 == shir.SH_OP_ELSE then
									if tmp_s == 1 then
										break
									end
								end
							end
						end
					when shir.SH_OP_ELSE then
						tmp_s = 1
						a0 = mem64[stack + frame.ops_ptr]
						a1 = mem64[stack + frame.ops_cnt]
						while pc <u a1 do
							t0 := pc
							t0 <<= 3
							t1 = mem8[a0 + t0]
							pc += 1
							if t1 == shir.SH_OP_IF then
								tmp_s += 1
							elseif t1 == shir.SH_OP_ENDIF then
								tmp_s -= 1
								if tmp_s == 0 then
									break
								end
							end
						end
					when shir.SH_OP_WHILE_BEGIN then
						t0 = mem64[stack + frame.loop_sp]
						if t0 >=u HL_MAX_CF_DEPTH then
							r0 = gd.GFX_ERR_OUT_OF_RANGE
							goto .done
						end
						addr_stack @a0, frame.loop_stack
						mem64[a0 + t0 * 8] = pc
						t0 += 1
						mem64[stack + frame.loop_sp] = t0
					when shir.SH_OP_WHILE_COND then
						a0 = mem64[stack + frame.cur_s0]
						a1 = mem64[stack + frame.cur_s1]
						a0 = mem32[vregs + a0 * 4]
						a1 = mem32[vregs + a1 * 4]
						a2 = mem64[stack + frame.cur_imm]
						invoke _cmp_val
						if r0 == 0 then
							t0 = mem64[stack + frame.loop_sp]
							if t0 >u 0 then
								t0 -= 1
								mem64[stack + frame.loop_sp] = t0
							end
							tmp_s = 1
							a0 = mem64[stack + frame.ops_ptr]
							a1 = mem64[stack + frame.ops_cnt]
							while pc <u a1 do
								t0 := pc
								t0 <<= 3
								t1 = mem8[a0 + t0]
								pc += 1
								if t1 == shir.SH_OP_WHILE_BEGIN then
									tmp_s += 1
								elseif t1 == shir.SH_OP_WHILE_END then
									tmp_s -= 1
									if tmp_s == 0 then
										break
									end
								end
							end
						end
					when shir.SH_OP_WHILE_END then
						t0 = mem64[stack + frame.loop_sp]
						if t0 >u 0 then
							t0 -= 1
							addr_stack @a0, frame.loop_stack
							pc = mem64[a0 + t0 * 8]
						end
					when shir.SH_OP_LOAD_PC_U32 then
						// imm32 is byte offset; add vregs[src0] when src0 != 0xFF (NONE)
						t1 = mem64[stack + frame.cur_imm]
						t0 = mem64[stack + frame.cur_s0]
						if t0 ~= 0xFF then
							if t0 >=u HL_MAX_VREGS then
								r0 = gd.GFX_ERR_OUT_OF_RANGE
								goto .done
							end
							a2 = mem32[vregs + t0 * 4]
							t1 += a2
						end
						a3 = mem64[ctx + HlExecCtx.push_ptr]
						a1 = mem32[ctx + HlExecCtx.push_bytes]
						r0 = 0
						if a3 ~= 0 then
							if a1 >=u 4 then
								a2 := a1
								a2 -= 4
								if t1 <=u a2 then
									r0 = mem32[a3 + t1]
								end
							end
						end
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					when shir.SH_OP_ATOMIC_ADD_U32 then
						t0 = mem64[stack + frame.cur_imm]
						r0 = 0
						if t0 <u 4 then
							t0 <<= 3
							a1 := t0
							a1 += HlExecCtx.buf_ptrs
							a2 = mem64[ctx + a1]
							a1 := t0
							a1 += HlExecCtx.buf_sizes
							a3 = mem64[ctx + a1]
							t0 = mem64[stack + frame.cur_s0]
							t0 = mem32[vregs + t0 * 4]
							t1 := t0
							t1 += 4
							if a2 ~= 0 then
								if t1 <=u a3 then
									r0 = mem32[a2 + t0]
									a1 = mem64[stack + frame.cur_s1]
									a1 = mem32[vregs + a1 * 4]
									a1:32 += r0:32
									mem32[a2 + t0] = a1
								end
							end
						end
						t0 = mem64[stack + frame.cur_dst]
						mem32[vregs + t0 * 4] = r0
					else
						// Declarative/no-op ops (ENDIF, BARRIER, SHARED_BYTES, FS_OUT, etc.)
				end
				goto .loop

				.done:
			end
			ret
		end

	// ============================================================================
	// Edge-Function Triangle Rasterizer with Perspective-Correct Barycentrics & Z-Buffer
	// _raster_tri(arg0=HlVertOut[3]*, arg1=HlExecCtx* fs_ctx, arg2=HlTexSlot* color, arg3=u64[2]* {depth, pipe})
	// ============================================================================

	_raster_tri:
		do
			let v0p @ abi.s0, v1p @ abi.s1, v2p @ abi.s2, tmp1 @ abi.s3, tmp2 @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(verts: u64, fs_ctx: u64, color_s: u64, depth_s: u64, pipe_s: u64, fb_w: u64, fb_h: u64, area_f: u32, inv_area_f: u32, min_x: u64, max_x: u64, min_y: u64, max_y: u64, cur_x: u64, cur_y: u64, px_f: u32, py_f: u32, e0_f: u32, e1_f: u32, e2_f: u32, b0_f: u32, b1_f: u32, b2_f: u32, z_f: u32, pw0_f: u32, pw1_f: u32, pw2_f: u32, neg_area: u32, interp_var: u32[HL_MAX_VARYINGS], fs_vregs: u32[HL_MAX_VREGS]), align 16
				mem64[stack + frame.verts] = a0
				mem64[stack + frame.fs_ctx] = a1
				mem64[stack + frame.color_s] = a2
				t0 = mem64[a3 + 0]
				mem64[stack + frame.depth_s] = t0
				t0 = mem64[a3 + 8]
				mem64[stack + frame.pipe_s] = t0

				if a2 ~= 0 then
					t0 = mem32[a2 + HlTexSlot.width]
					t1 = mem32[a2 + HlTexSlot.height]
				else
					a2 = mem64[stack + frame.depth_s]
					if a2 == 0 then
						r0 = gd.GFX_OK
						goto .tri_done
					end
					t0 = mem32[a2 + HlTexSlot.width]
					t1 = mem32[a2 + HlTexSlot.height]
				end
				mem64[stack + frame.fb_w] = t0
				mem64[stack + frame.fb_h] = t1

				// Verify depth attachment matches framebuffer dimensions and D32_FLOAT format
				a2 = mem64[stack + frame.depth_s]
				if a2 ~= 0 then
					a0 = mem32[a2 + HlTexSlot.format]
					if a0 ~= gd.GFX_FMT_D32_FLOAT then
						r0 = gd.GFX_ERR_INVAL
						goto .tri_done
					end
					a0 = mem32[a2 + HlTexSlot.width]
					if a0 ~= t0 then
						r0 = gd.GFX_ERR_INVAL
						goto .tri_done
					end
					a0 = mem32[a2 + HlTexSlot.height]
					if a0 ~= t1 then
						r0 = gd.GFX_ERR_INVAL
						goto .tri_done
					end
				end

				v0p = mem64[stack + frame.verts]
				v1p := v0p
				v1p += HlVertOut.SIZE
				v2p := v1p
				v2p += HlVertOut.SIZE

				// Signed 2x area = (x1 - x0)*(y2 - y0) - (y1 - y0)*(x2 - x0)
				a0 = mem32[v1p + HlVertOut.sx]
				a1 = mem32[v0p + HlVertOut.sx]
				a2 = 1
				invoke _f32_binop
				tmp1 := r0

				a0 = mem32[v2p + HlVertOut.sy]
				a1 = mem32[v0p + HlVertOut.sy]
				a2 = 1
				invoke _f32_binop
				a1 := r0
				a0 := tmp1
				a2 = 2
				invoke _f32_binop
				tmp1 := r0

				a0 = mem32[v1p + HlVertOut.sy]
				a1 = mem32[v0p + HlVertOut.sy]
				a2 = 1
				invoke _f32_binop
				tmp2 := r0

				a0 = mem32[v2p + HlVertOut.sx]
				a1 = mem32[v0p + HlVertOut.sx]
				a2 = 1
				invoke _f32_binop
				a1 := r0
				a0 := tmp2
				a2 = 2
				invoke _f32_binop

				a1 := r0
				a0 := tmp1
				a2 = 1
				invoke _f32_binop
				mem32[stack + frame.area_f] = r0

				// Reject NaN area (area != area)
				a0 := r0
				a1 := r0
				a2 = shir.SH_CMP_EQ
				invoke _f32_cmp
				if r0 == 0 then
					r0 = gd.GFX_OK
					goto .tri_done
				end

				a0 = mem32[stack + frame.area_f]
				a1 = 0
				a2 = shir.SH_CMP_EQ
				invoke _f32_cmp
				if r0 ~= 0 then
					r0 = gd.GFX_OK
					goto .tri_done
				end

				a0 = mem32[stack + frame.area_f]
				a1 = 0
				a2 = shir.SH_CMP_LT
				invoke _f32_cmp
				mem32[stack + frame.neg_area] = r0
				tmp1 := r0

				t0 = mem64[stack + frame.pipe_s]
				t1 = mem32[t0 + HlPipeSlot.cull_mode]
				a0 = mem32[t0 + HlPipeSlot.front_face]
				if t1 == gd.GFX_CULL_BACK then
					if a0 == gd.GFX_FRONT_CCW then
						if tmp1 == 0 then
							r0 = gd.GFX_OK
							goto .tri_done
						end
					else
						if tmp1 ~= 0 then
							r0 = gd.GFX_OK
							goto .tri_done
						end
					end
				elseif t1 == gd.GFX_CULL_FRONT then
					if a0 == gd.GFX_FRONT_CCW then
						if tmp1 ~= 0 then
							r0 = gd.GFX_OK
							goto .tri_done
						end
					else
						if tmp1 == 0 then
							r0 = gd.GFX_OK
							goto .tri_done
						end
					end
				end

				a0 = mem32[stack + frame.area_f]
				a1 = 6
				invoke _f32_unop
				mem32[stack + frame.inv_area_f] = r0

				// Bounding box [min_x..max_x] x [min_y..max_y]
				a0 = mem32[v0p + HlVertOut.sx]
				a1 = mem32[v1p + HlVertOut.sx]
				a2 = 4
				invoke _f32_binop
				a0 := r0
				a1 = mem32[v2p + HlVertOut.sx]
				a2 = 4
				invoke _f32_binop
				a0 := r0
				a1 = 1
				invoke _f32_unop
				a0 := r0
				a1 = 5
				invoke _f32_unop
				if r0:32 <s 0 then
					r0 = 0
				end
				mem64[stack + frame.min_x] = r0

				a0 = mem32[v0p + HlVertOut.sx]
				a1 = mem32[v1p + HlVertOut.sx]
				a2 = 5
				invoke _f32_binop
				a0 := r0
				a1 = mem32[v2p + HlVertOut.sx]
				a2 = 5
				invoke _f32_binop
				a0 := r0
				a1 = 1
				invoke _f32_unop
				a0 := r0
				a1 = 5
				invoke _f32_unop
				t0 = mem64[stack + frame.fb_w]
				t0 -= 1
				if r0:32 <s 0 then
					r0 = gd.GFX_OK
					goto .tri_done
				end
				if r0 >u t0 then
					r0 := t0
				end
				mem64[stack + frame.max_x] = r0

				a0 = mem32[v0p + HlVertOut.sy]
				a1 = mem32[v1p + HlVertOut.sy]
				a2 = 4
				invoke _f32_binop
				a0 := r0
				a1 = mem32[v2p + HlVertOut.sy]
				a2 = 4
				invoke _f32_binop
				a0 := r0
				a1 = 1
				invoke _f32_unop
				a0 := r0
				a1 = 5
				invoke _f32_unop
				if r0:32 <s 0 then
					r0 = 0
				end
				mem64[stack + frame.min_y] = r0

				a0 = mem32[v0p + HlVertOut.sy]
				a1 = mem32[v1p + HlVertOut.sy]
				a2 = 5
				invoke _f32_binop
				a0 := r0
				a1 = mem32[v2p + HlVertOut.sy]
				a2 = 5
				invoke _f32_binop
				a0 := r0
				a1 = 1
				invoke _f32_unop
				a0 := r0
				a1 = 5
				invoke _f32_unop
				t0 = mem64[stack + frame.fb_h]
				t0 -= 1
				if r0:32 <s 0 then
					r0 = gd.GFX_OK
					goto .tri_done
				end
				if r0 >u t0 then
					r0 := t0
				end
				mem64[stack + frame.max_y] = r0

				t0 = mem64[stack + frame.min_y]
				mem64[stack + frame.cur_y] = t0
				.y_loop:
				t0 = mem64[stack + frame.cur_y]
				t1 = mem64[stack + frame.max_y]
				if t0 >u t1 then
					r0 = gd.GFX_OK
					goto .tri_done
				end
				a0 := t0
				a1 = 2
				invoke _f32_unop
				a0 := r0
				movi @a1, 0x3F000000
				a2 = 0
				invoke _f32_binop
				mem32[stack + frame.py_f] = r0

				t0 = mem64[stack + frame.min_x]
				mem64[stack + frame.cur_x] = t0
				.x_loop:
				t0 = mem64[stack + frame.cur_x]
				t1 = mem64[stack + frame.max_x]
				if t0 >u t1 then
					t0 = mem64[stack + frame.cur_y]
					t0 += 1
					mem64[stack + frame.cur_y] = t0
					goto .y_loop
				end

				a0 := t0
				a1 = 2
				invoke _f32_unop
				a0 := r0
				movi @a1, 0x3F000000
				a2 = 0
				invoke _f32_binop
				mem32[stack + frame.px_f] = r0

				// e0 = (x2 - x1)*(py - y1) - (y2 - y1)*(px - x1)
				a0 = mem32[v2p + HlVertOut.sx]
				a1 = mem32[v1p + HlVertOut.sx]
				a2 = 1
				invoke _f32_binop
				tmp1 := r0
				a0 = mem32[stack + frame.py_f]
				a1 = mem32[v1p + HlVertOut.sy]
				a2 = 1
				invoke _f32_binop
				a1 := r0
				a0 := tmp1
				a2 = 2
				invoke _f32_binop
				tmp1 := r0
				a0 = mem32[v2p + HlVertOut.sy]
				a1 = mem32[v1p + HlVertOut.sy]
				a2 = 1
				invoke _f32_binop
				tmp2 := r0
				a0 = mem32[stack + frame.px_f]
				a1 = mem32[v1p + HlVertOut.sx]
				a2 = 1
				invoke _f32_binop
				a1 := r0
				a0 := tmp2
				a2 = 2
				invoke _f32_binop
				a1 := r0
				a0 := tmp1
				a2 = 1
				invoke _f32_binop
				mem32[stack + frame.e0_f] = r0

				// e1 = (x0 - x2)*(py - y2) - (y0 - y2)*(px - x2)
				a0 = mem32[v0p + HlVertOut.sx]
				a1 = mem32[v2p + HlVertOut.sx]
				a2 = 1
				invoke _f32_binop
				tmp1 := r0
				a0 = mem32[stack + frame.py_f]
				a1 = mem32[v2p + HlVertOut.sy]
				a2 = 1
				invoke _f32_binop
				a1 := r0
				a0 := tmp1
				a2 = 2
				invoke _f32_binop
				tmp1 := r0
				a0 = mem32[v0p + HlVertOut.sy]
				a1 = mem32[v2p + HlVertOut.sy]
				a2 = 1
				invoke _f32_binop
				tmp2 := r0
				a0 = mem32[stack + frame.px_f]
				a1 = mem32[v2p + HlVertOut.sx]
				a2 = 1
				invoke _f32_binop
				a1 := r0
				a0 := tmp2
				a2 = 2
				invoke _f32_binop
				a1 := r0
				a0 := tmp1
				a2 = 1
				invoke _f32_binop
				mem32[stack + frame.e1_f] = r0

				// e2 = (x1 - x0)*(py - y0) - (y1 - y0)*(px - x0)
				a0 = mem32[v1p + HlVertOut.sx]
				a1 = mem32[v0p + HlVertOut.sx]
				a2 = 1
				invoke _f32_binop
				tmp1 := r0
				a0 = mem32[stack + frame.py_f]
				a1 = mem32[v0p + HlVertOut.sy]
				a2 = 1
				invoke _f32_binop
				a1 := r0
				a0 := tmp1
				a2 = 2
				invoke _f32_binop
				tmp1 := r0
				a0 = mem32[v1p + HlVertOut.sy]
				a1 = mem32[v0p + HlVertOut.sy]
				a2 = 1
				invoke _f32_binop
				tmp2 := r0
				a0 = mem32[stack + frame.px_f]
				a1 = mem32[v0p + HlVertOut.sx]
				a2 = 1
				invoke _f32_binop
				a1 := r0
				a0 := tmp2
				a2 = 2
				invoke _f32_binop
				a1 := r0
				a0 := tmp1
				a2 = 1
				invoke _f32_binop
				mem32[stack + frame.e2_f] = r0

				t0 = mem32[stack + frame.neg_area]
				if t0 == 0 then
					a2 = shir.SH_CMP_GE
				else
					a2 = shir.SH_CMP_LE
				end
				tmp1 := a2
				a0 = mem32[stack + frame.e0_f]
				a1 = 0
				invoke _f32_cmp
				if r0 == 0 then
					goto .next_x
				end
				a0 = mem32[stack + frame.e1_f]
				a1 = 0
				a2 := tmp1
				invoke _f32_cmp
				if r0 == 0 then
					goto .next_x
				end
				a0 = mem32[stack + frame.e2_f]
				a1 = 0
				a2 := tmp1
				invoke _f32_cmp
				if r0 == 0 then
					goto .next_x
				end

				// Screen-space barycentrics
				a0 = mem32[stack + frame.e0_f]
				a1 = mem32[stack + frame.inv_area_f]
				a2 = 2
				invoke _f32_binop
				mem32[stack + frame.b0_f] = r0

				a0 = mem32[stack + frame.e1_f]
				a1 = mem32[stack + frame.inv_area_f]
				a2 = 2
				invoke _f32_binop
				mem32[stack + frame.b1_f] = r0

				a0 = mem32[stack + frame.e2_f]
				a1 = mem32[stack + frame.inv_area_f]
				a2 = 2
				invoke _f32_binop
				mem32[stack + frame.b2_f] = r0

				// Interpolated depth z = b0*z0 + b1*z1 + b2*z2
				a0 = mem32[stack + frame.b0_f]
				a1 = mem32[v0p + HlVertOut.ndc_z]
				a2 = 2
				invoke _f32_binop
				tmp1 := r0
				a0 = mem32[stack + frame.b1_f]
				a1 = mem32[v1p + HlVertOut.ndc_z]
				a2 = 2
				invoke _f32_binop
				a1 := r0
				a0 := tmp1
				a2 = 0
				invoke _f32_binop
				tmp1 := r0
				a0 = mem32[stack + frame.b2_f]
				a1 = mem32[v2p + HlVertOut.ndc_z]
				a2 = 2
				invoke _f32_binop
				a1 := r0
				a0 := tmp1
				a2 = 0
				invoke _f32_binop
				mem32[stack + frame.z_f] = r0

				// Clip fragments outside [0.0, 1.0] (also rejects NaN z_f)
				a0 := r0
				a1 = 0
				a2 = shir.SH_CMP_GE
				invoke _f32_cmp
				if r0 == 0 then
					goto .next_x
				end
				a0 = mem32[stack + frame.z_f]
				movi @a1, 0x3F800000
				a2 = shir.SH_CMP_LE
				invoke _f32_cmp
				if r0 == 0 then
					goto .next_x
				end

				// Depth test
				t0 = mem64[stack + frame.depth_s]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.cur_y]
					a1 = mem64[stack + frame.fb_w]
					a0 *= a1
					a1 = mem64[stack + frame.cur_x]
					a0 += a1
					a1 = mem64[t0 + HlTexSlot.ptr]
					a1 = mem32[a1 + a0 * 4]
					a0 = mem32[stack + frame.z_f]
					t1 = mem64[stack + frame.pipe_s]
					t1 = mem32[t1 + HlPipeSlot.depth_cmp]
					if t1 == gd.GFX_CMP_NEVER then
						goto .next_x
					elseif t1 ~= gd.GFX_CMP_ALWAYS then
						if t1 == gd.GFX_CMP_LESS then
							a2 = shir.SH_CMP_LT
						elseif t1 == gd.GFX_CMP_LEQUAL then
							a2 = shir.SH_CMP_LE
						elseif t1 == gd.GFX_CMP_GREATER then
							a2 = shir.SH_CMP_GT
						elseif t1 == gd.GFX_CMP_GEQUAL then
							a2 = shir.SH_CMP_GE
						else
							a2 = shir.SH_CMP_EQ
						end
						invoke _f32_cmp
						if r0 == 0 then
							goto .next_x
						end
					end
				end

				// Perspective-correct barycentrics
				a0 = mem32[stack + frame.b0_f]
				a1 = mem32[v0p + HlVertOut.inv_w]
				a2 = 2
				invoke _f32_binop
				mem32[stack + frame.pw0_f] = r0
				tmp1 := r0

				a0 = mem32[stack + frame.b1_f]
				a1 = mem32[v1p + HlVertOut.inv_w]
				a2 = 2
				invoke _f32_binop
				mem32[stack + frame.pw1_f] = r0
				a1 := r0
				a0 := tmp1
				a2 = 0
				invoke _f32_binop
				tmp1 := r0

				a0 = mem32[stack + frame.b2_f]
				a1 = mem32[v2p + HlVertOut.inv_w]
				a2 = 2
				invoke _f32_binop
				mem32[stack + frame.pw2_f] = r0
				a1 := r0
				a0 := tmp1
				a2 = 0
				invoke _f32_binop
				a0 := r0
				a1 = 6
				invoke _f32_unop
				tmp1 := r0

				a0 = mem32[stack + frame.pw0_f]
				a1 := tmp1
				a2 = 2
				invoke _f32_binop
				mem32[stack + frame.pw0_f] = r0

				a0 = mem32[stack + frame.pw1_f]
				a1 := tmp1
				a2 = 2
				invoke _f32_binop
				mem32[stack + frame.pw1_f] = r0

				a0 = mem32[stack + frame.pw2_f]
				a1 := tmp1
				a2 = 2
				invoke _f32_binop
				mem32[stack + frame.pw2_f] = r0

				// Interpolate 12 varying slots
				tmp2 = 0
				while tmp2 <u HL_MAX_VARYINGS do
					t0 := tmp2
					t0 <<= 2
					t0 += HlVertOut.var
					a0 = mem32[stack + frame.pw0_f]
					a1 = mem32[v0p + t0]
					a2 = 2
					invoke _f32_binop
					tmp1 := r0

					t0 := tmp2
					t0 <<= 2
					t0 += HlVertOut.var
					a0 = mem32[stack + frame.pw1_f]
					a1 = mem32[v1p + t0]
					a2 = 2
					invoke _f32_binop
					a1 := r0
					a0 := tmp1
					a2 = 0
					invoke _f32_binop
					tmp1 := r0

					t0 := tmp2
					t0 <<= 2
					t0 += HlVertOut.var
					a0 = mem32[stack + frame.pw2_f]
					a1 = mem32[v2p + t0]
					a2 = 2
					invoke _f32_binop
					a1 := r0
					a0 := tmp1
					a2 = 0
					invoke _f32_binop

					addr_stack @a1, frame.interp_var
					mem32[a1 + tmp2 * 4] = r0
					tmp2 += 1
				end

				// Execute Fragment Shader
				a0 = mem64[stack + frame.fs_ctx]
				t0 = mem64[a0 + HlExecCtx.shader]
				if t0 ~= 0 then
					addr_stack @t1, frame.interp_var
					mem64[a0 + HlExecCtx.bary_ptr] = t1
					addr_stack @a1, frame.fs_vregs
					invoke _exec_shader
				end

				// Write depth
				t0 = mem64[stack + frame.depth_s]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.pipe_s]
					t1 = mem32[t1 + HlPipeSlot.depth_write]
					if t1 ~= 0 then
						a0 = mem64[stack + frame.cur_y]
						a1 = mem64[stack + frame.fb_w]
						a0 *= a1
						a1 = mem64[stack + frame.cur_x]
						a0 += a1
						a1 = mem64[t0 + HlTexSlot.ptr]
						a2 = mem32[stack + frame.z_f]
						mem32[a1 + a0 * 4] = a2
					end
				end

				// Write color
				t0 = mem64[stack + frame.color_s]
				if t0 ~= 0 then
					tmp1 = mem64[stack + frame.cur_y]
					t1 = mem64[stack + frame.fb_w]
					tmp1 *= t1
					t1 = mem64[stack + frame.cur_x]
					tmp1 += t1
					t1 = mem32[t0 + HlTexSlot.format]
					tmp2 = mem64[t0 + HlTexSlot.ptr]
					if t1 == gd.GFX_FMT_RGBA8_UNORM then
						a0 = mem32[stack + frame.fs_vregs + 0]
						a1 = mem32[stack + frame.fs_vregs + 4]
						a2 = mem32[stack + frame.fs_vregs + 8]
						a3 = mem32[stack + frame.fs_vregs + 12]
						invoke _f32_pack_rgba8
						mem32[tmp2 + tmp1 * 4] = r0
					elseif t1 == gd.GFX_FMT_BGRA8_UNORM then
						a0 = mem32[stack + frame.fs_vregs + 8]
						a1 = mem32[stack + frame.fs_vregs + 4]
						a2 = mem32[stack + frame.fs_vregs + 0]
						a3 = mem32[stack + frame.fs_vregs + 12]
						invoke _f32_pack_rgba8
						mem32[tmp2 + tmp1 * 4] = r0
					elseif t1 == gd.GFX_FMT_RGBA32_FLOAT then
						tmp1 <<= 4
						tmp2 += tmp1
						a0 = mem32[stack + frame.fs_vregs + 0]
						mem32[tmp2 + 0] = a0
						a0 = mem32[stack + frame.fs_vregs + 4]
						mem32[tmp2 + 4] = a0
						a0 = mem32[stack + frame.fs_vregs + 8]
						mem32[tmp2 + 8] = a0
						a0 = mem32[stack + frame.fs_vregs + 12]
						mem32[tmp2 + 12] = a0
					elseif t1 == gd.GFX_FMT_R32_UINT then
						a0 = mem32[stack + frame.fs_vregs + 0]
						mem32[tmp2 + tmp1 * 4] = a0
					end
				end

				.next_x:
				t0 = mem64[stack + frame.cur_x]
				t0 += 1
				mem64[stack + frame.cur_x] = t0
				goto .x_loop

				.tri_done:
			end
			ret
		end

	// ============================================================================
	// Public Backend Operations Table & 25 Entry Points
	// ============================================================================

	get_ops:
		do
			let out @ abi.arg0, fn_p @ abi.t0
			if out == 0 then
				ret
			end
			addr.near @fn_p, dev_init
			mem64[out + gd.GfxBackendOps.dev_init] = fn_p
			addr.near @fn_p, dev_close
			mem64[out + gd.GfxBackendOps.dev_close] = fn_p
			addr.near @fn_p, buf_create
			mem64[out + gd.GfxBackendOps.buf_create] = fn_p
			addr.near @fn_p, buf_destroy
			mem64[out + gd.GfxBackendOps.buf_destroy] = fn_p
			addr.near @fn_p, buf_upload
			mem64[out + gd.GfxBackendOps.buf_upload] = fn_p
			addr.near @fn_p, buf_readback
			mem64[out + gd.GfxBackendOps.buf_readback] = fn_p
			addr.near @fn_p, tex_create
			mem64[out + gd.GfxBackendOps.tex_create] = fn_p
			addr.near @fn_p, tex_destroy
			mem64[out + gd.GfxBackendOps.tex_destroy] = fn_p
			addr.near @fn_p, tex_readback
			mem64[out + gd.GfxBackendOps.tex_readback] = fn_p
			addr.near @fn_p, pipe_create
			mem64[out + gd.GfxBackendOps.pipe_create] = fn_p
			addr.near @fn_p, pipe_destroy
			mem64[out + gd.GfxBackendOps.pipe_destroy] = fn_p
			addr.near @fn_p, cmd_begin
			mem64[out + gd.GfxBackendOps.cmd_begin] = fn_p
			addr.near @fn_p, cmd_end
			mem64[out + gd.GfxBackendOps.cmd_end] = fn_p
			addr.near @fn_p, cmd_submit
			mem64[out + gd.GfxBackendOps.cmd_submit] = fn_p
			addr.near @fn_p, cmd_wait
			mem64[out + gd.GfxBackendOps.cmd_wait] = fn_p
			addr.near @fn_p, cmd_dispatch
			mem64[out + gd.GfxBackendOps.cmd_dispatch] = fn_p
			addr.near @fn_p, cmd_begin_pass
			mem64[out + gd.GfxBackendOps.cmd_begin_pass] = fn_p
			addr.near @fn_p, cmd_draw
			mem64[out + gd.GfxBackendOps.cmd_draw] = fn_p
			addr.near @fn_p, cmd_end_pass
			mem64[out + gd.GfxBackendOps.cmd_end_pass] = fn_p
			addr.near @fn_p, cmd_barrier
			mem64[out + gd.GfxBackendOps.cmd_barrier] = fn_p
			addr.near @fn_p, swap_init
			mem64[out + gd.GfxBackendOps.swap_init] = fn_p
			addr.near @fn_p, swap_acquire
			mem64[out + gd.GfxBackendOps.swap_acquire] = fn_p
			addr.near @fn_p, swap_present
			mem64[out + gd.GfxBackendOps.swap_present] = fn_p
			addr.near @fn_p, swap_resize
			mem64[out + gd.GfxBackendOps.swap_resize] = fn_p
			addr.near @fn_p, swap_destroy
			mem64[out + gd.GfxBackendOps.swap_destroy] = fn_p
			ret
		end

	dev_init:
		do
			let dev @ abi.s0, desc @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.lr, align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a1 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				dev := a0
				desc := a1
				t0 = mem64[desc + gd.GfxDeviceDesc.arena_ptr]
				t1 = mem64[desc + gd.GfxDeviceDesc.arena_cap]
				if t0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if t1 <u HlState.SIZE then
					r0 = gd.GFX_ERR_OOM
					goto .done
				end
				a0 := dev
				a1 = gd.GfxDevice.SIZE
				invoke _memzero
				a0 = mem64[desc + gd.GfxDeviceDesc.arena_ptr]
				a1 = HlState.SIZE
				invoke _memzero
				a0 = mem64[desc + gd.GfxDeviceDesc.arena_ptr]
				invoke get_ops
				t0 = mem64[desc + gd.GfxDeviceDesc.arena_ptr]
				t1 = mem64[desc + gd.GfxDeviceDesc.arena_cap]
				mem64[dev + gd.GfxDevice.ops] = t0
				mem64[dev + gd.GfxDevice.backend_state] = t0
				mem64[dev + gd.GfxDevice.arena_ptr] = t0
				mem64[dev + gd.GfxDevice.arena_cap] = t1
				t0 = HlState.SIZE
				mem64[dev + gd.GfxDevice.arena_used] = t0
				t0 = gd.GFX_BACKEND_HEADLESS
				mem32[dev + gd.GfxDevice.backend_kind] = t0
				t0 = mem32[desc + gd.GfxDeviceDesc.flags]
				mem32[dev + gd.GfxDevice.flags] = t0
				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	dev_close:
		do
			let dev @ abi.arg0, z @ abi.t0, r0 @ abi.ret0
			if dev == 0 then
				r0 = gd.GFX_ERR_INVAL
				ret
			end
			z = 0
			mem64[dev + gd.GfxDevice.backend_state] = z
			mem64[dev + gd.GfxDevice.arena_used] = z
			r0 = gd.GFX_OK
			ret
		end

	buf_create:
		do
			let dev @ abi.s0, desc @ abi.s1, out_h @ abi.s2, slot @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a1 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a2 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				dev := a0
				desc := a1
				out_h := a2
				t0 = mem64[dev + gd.GfxDevice.backend_state]
				if t0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				a0 = 0
				slot := t0
				slot += HlState.bufs
				while a0 <u HL_MAX_BUFS do
					t1 = mem32[slot + HlBufSlot.alive]
					if t1 == 0 then
						break
					end
					slot += HlBufSlot.SIZE
					a0 += 1
				end
				if a0 >=u HL_MAX_BUFS then
					r0 = gd.GFX_ERR_OOM
					goto .done
				end
				t1 := a0
				t1 += 1
				mem32[out_h + gd.GfxHandle.id] = t1
				a0 := dev
				a1 = mem64[desc + gd.GfxBufferDesc.size]
				invoke _arena_alloc
				if r0 == 0 then
					r0 = 0
					mem64[out_h] = r0
					r0 = gd.GFX_ERR_OOM
					goto .done
				end
				mem64[slot + HlBufSlot.ptr] = r0
				a1 = mem64[desc + gd.GfxBufferDesc.size]
				mem64[slot + HlBufSlot.size] = a1
				t0 = mem64[desc + gd.GfxBufferDesc.init_data]
				if t0 ~= 0 then
					a0 := r0
					a1 := t0
					a2 = mem64[desc + gd.GfxBufferDesc.size]
					invoke _memcpy
				else
					a0 := r0
					a1 = mem64[desc + gd.GfxBufferDesc.size]
					invoke _memzero
				end
				t0 = mem32[slot + HlBufSlot.gen]
				t0 += 1
				mem32[slot + HlBufSlot.gen] = t0
				t1 = 1
				mem32[slot + HlBufSlot.alive] = t1
				mem32[out_h + gd.GfxHandle.gen] = t0
				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	buf_destroy:
		do
			let dev @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, align 16
				if dev == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				dev = mem64[dev + gd.GfxDevice.backend_state]
				invoke _lookup_buf
				if r0 == 0 then
					r0 = gd.GFX_ERR_BAD_HANDLE
					goto .done
				end
				t0 = 0
				mem32[r0 + HlBufSlot.alive] = t0
				t0 = mem32[r0 + HlBufSlot.gen]
				t0 += 1
				mem32[r0 + HlBufSlot.gen] = t0
				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	buf_upload:
		do
			let src_s @ abi.s0, len_s @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.lr, align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a2 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				src_s := a2
				len_s := a3
				a0 = mem64[a0 + gd.GfxDevice.backend_state]
				invoke _lookup_buf
				if r0 == 0 then
					r0 = gd.GFX_ERR_BAD_HANDLE
					goto .done
				end
				t0 = mem64[r0 + HlBufSlot.size]
				if len_s >u t0 then
					r0 = gd.GFX_ERR_OUT_OF_RANGE
					goto .done
				end
				a0 = mem64[r0 + HlBufSlot.ptr]
				a1 := src_s
				a2 := len_s
				invoke _memcpy
				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	buf_readback:
		do
			let dst_s @ abi.s0, len_s @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.lr, align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a2 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				dst_s := a2
				len_s := a3
				a0 = mem64[a0 + gd.GfxDevice.backend_state]
				invoke _lookup_buf
				if r0 == 0 then
					r0 = gd.GFX_ERR_BAD_HANDLE
					goto .done
				end
				t0 = mem64[r0 + HlBufSlot.size]
				if len_s >u t0 then
					r0 = gd.GFX_ERR_OUT_OF_RANGE
					goto .done
				end
				a1 = mem64[r0 + HlBufSlot.ptr]
				a0 := dst_s
				a2 := len_s
				invoke _memcpy
				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	tex_create:
		do
			let dev @ abi.s0, desc @ abi.s1, out_h @ abi.s2, slot @ abi.s3, total_b @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a1 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a2 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				dev := a0
				desc := a1
				out_h := a2
				t0 = mem32[desc + gd.GfxTexDesc.width]
				t1 = mem32[desc + gd.GfxTexDesc.height]
				if t0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if t1 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				movi @a0, 65535
				if t0 >u a0 then
					r0 = gd.GFX_ERR_OUT_OF_RANGE
					goto .done
				end
				if t1 >u a0 then
					r0 = gd.GFX_ERR_OUT_OF_RANGE
					goto .done
				end
				a0 = mem32[desc + gd.GfxTexDesc.format]
				if a0 == gd.GFX_FMT_RGBA32_FLOAT then
					a1 = 16
				elseif a0 == gd.GFX_FMT_RGBA8_UNORM then
					a1 = 4
				elseif a0 == gd.GFX_FMT_BGRA8_UNORM then
					a1 = 4
				elseif a0 == gd.GFX_FMT_D32_FLOAT then
					a1 = 4
				elseif a0 == gd.GFX_FMT_R32_UINT then
					a1 = 4
				else
					r0 = gd.GFX_ERR_UNSUPPORTED
					goto .done
				end
				total_b := t0
				total_b *= t1
				total_b *= a1

				t0 = mem64[dev + gd.GfxDevice.backend_state]
				if t0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				a0 = 0
				slot := t0
				slot += HlState.texs
				while a0 <u HL_MAX_TEXS do
					t1 = mem32[slot + HlTexSlot.alive]
					if t1 == 0 then
						break
					end
					slot += HlTexSlot.SIZE
					a0 += 1
				end
				if a0 >=u HL_MAX_TEXS then
					r0 = gd.GFX_ERR_OOM
					goto .done
				end
				t1 := a0
				t1 += 1
				mem32[out_h + gd.GfxHandle.id] = t1
				a0 := dev
				a1 := total_b
				invoke _arena_alloc
				if r0 == 0 then
					r0 = 0
					mem64[out_h] = r0
					r0 = gd.GFX_ERR_OOM
					goto .done
				end
				mem64[slot + HlTexSlot.ptr] = r0
				mem64[slot + HlTexSlot.size] = total_b
				t0 = mem32[desc + gd.GfxTexDesc.width]
				mem32[slot + HlTexSlot.width] = t0
				t0 = mem32[desc + gd.GfxTexDesc.height]
				mem32[slot + HlTexSlot.height] = t0
				t0 = mem32[desc + gd.GfxTexDesc.format]
				mem32[slot + HlTexSlot.format] = t0
				a0 := r0
				a1 := total_b
				invoke _memzero
				t0 = mem32[slot + HlTexSlot.gen]
				t0 += 1
				mem32[slot + HlTexSlot.gen] = t0
				t1 = 1
				mem32[slot + HlTexSlot.alive] = t1
				mem32[out_h + gd.GfxHandle.gen] = t0
				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	tex_destroy:
		do
			let dev @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, align 16
				if dev == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				dev = mem64[dev + gd.GfxDevice.backend_state]
				invoke _lookup_tex
				if r0 == 0 then
					r0 = gd.GFX_ERR_BAD_HANDLE
					goto .done
				end
				t0 = 0
				mem32[r0 + HlTexSlot.alive] = t0
				t0 = mem32[r0 + HlTexSlot.gen]
				t0 += 1
				mem32[r0 + HlTexSlot.gen] = t0
				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	tex_readback:
		do
			let dst_s @ abi.s0, cap_s @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.lr, align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a2 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				dst_s := a2
				cap_s := a3
				a0 = mem64[a0 + gd.GfxDevice.backend_state]
				invoke _lookup_tex
				if r0 == 0 then
					r0 = gd.GFX_ERR_BAD_HANDLE
					goto .done
				end
				t0 = mem64[r0 + HlTexSlot.size]
				if cap_s <u t0 then
					r0 = gd.GFX_ERR_OUT_OF_RANGE
					goto .done
				end
				a1 = mem64[r0 + HlTexSlot.ptr]
				a0 := dst_s
				a2 := t0
				invoke _memcpy
				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	pipe_create:
		do
			let desc @ abi.s0, out_h @ abi.s1, slot @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a1 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a2 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				desc := a1
				out_h := a2
				t0 = mem64[a0 + gd.GfxDevice.backend_state]
				if t0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				a0 = 0
				slot := t0
				slot += HlState.pipes
				while a0 <u HL_MAX_PIPES do
					t1 = mem32[slot + HlPipeSlot.alive]
					if t1 == 0 then
						break
					end
					slot += HlPipeSlot.SIZE
					a0 += 1
				end
				if a0 >=u HL_MAX_PIPES then
					r0 = gd.GFX_ERR_OOM
					goto .done
				end
				t0 = mem64[desc + gd.GfxPipelineDesc.cs_or_vs]
				mem64[slot + HlPipeSlot.cs_or_vs] = t0
				t0 = mem64[desc + gd.GfxPipelineDesc.fs]
				mem64[slot + HlPipeSlot.fs] = t0
				t0 = mem32[desc + gd.GfxPipelineDesc.kind]
				mem32[slot + HlPipeSlot.kind] = t0
				t0 = mem32[desc + gd.GfxPipelineDesc.cull_mode]
				mem32[slot + HlPipeSlot.cull_mode] = t0
				t0 = mem32[desc + gd.GfxPipelineDesc.front_face]
				mem32[slot + HlPipeSlot.front_face] = t0
				t0 = mem32[desc + gd.GfxPipelineDesc.depth_cmp]
				mem32[slot + HlPipeSlot.depth_cmp] = t0
				t0 = mem32[desc + gd.GfxPipelineDesc.depth_write]
				mem32[slot + HlPipeSlot.depth_write] = t0
				t0 = mem32[desc + gd.GfxPipelineDesc.vb_stride]
				if t0 == 0 then
					t0 = 32
				end
				mem32[slot + HlPipeSlot.vb_stride] = t0
				t0 = mem32[slot + HlPipeSlot.gen]
				t0 += 1
				mem32[slot + HlPipeSlot.gen] = t0
				t1 = 1
				mem32[slot + HlPipeSlot.alive] = t1
				t1 := a0
				t1 += 1
				mem32[out_h + gd.GfxHandle.id] = t1
				mem32[out_h + gd.GfxHandle.gen] = t0
				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	pipe_destroy:
		do
			let dev @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, align 16
				if dev == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				dev = mem64[dev + gd.GfxDevice.backend_state]
				invoke _lookup_pipe
				if r0 == 0 then
					r0 = gd.GFX_ERR_BAD_HANDLE
					goto .done
				end
				t0 = 0
				mem32[r0 + HlPipeSlot.alive] = t0
				t0 = mem32[r0 + HlPipeSlot.gen]
				t0 += 1
				mem32[r0 + HlPipeSlot.gen] = t0
				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	cmd_begin:
		do
			let dev @ abi.s0, cmd @ abi.s1, a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.lr, align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a1 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				dev := a0
				cmd := a1
				a0 := cmd
				a1 = gd.GfxCmdBuf.SIZE
				invoke _memzero
				mem64[cmd + gd.GfxCmdBuf.dev] = dev
				t0 = 1
				mem32[cmd + gd.GfxCmdBuf.in_recording] = t0
				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	cmd_end:
		do
			let cmd @ abi.arg0, z @ abi.t0, r0 @ abi.ret0
			if cmd == 0 then
				r0 = gd.GFX_ERR_INVAL
				ret
			end
			z = 0
			mem32[cmd + gd.GfxCmdBuf.in_recording] = z
			mem32[cmd + gd.GfxCmdBuf.in_pass] = z
			r0 = gd.GFX_OK
			ret
		end

	cmd_submit:
		do
			let dev @ abi.arg0, cmd @ abi.arg1, r0 @ abi.ret0
			if dev == 0 then
				r0 = gd.GFX_ERR_INVAL
				ret
			end
			if cmd == 0 then
				r0 = gd.GFX_ERR_INVAL
				ret
			end
			r0 = gd.GFX_OK
			ret
		end

	cmd_wait:
		do
			let dev @ abi.arg0, cmd @ abi.arg1, r0 @ abi.ret0
			if dev == 0 then
				r0 = gd.GFX_ERR_INVAL
				ret
			end
			if cmd == 0 then
				r0 = gd.GFX_ERR_INVAL
				ret
			end
			r0 = gd.GFX_OK
			ret
		end

	cmd_barrier:
		do
			let cmd @ abi.arg0, r0 @ abi.ret0
			if cmd == 0 then
				r0 = gd.GFX_ERR_INVAL
				ret
			end
			r0 = gd.GFX_OK
			ret
		end

	cmd_dispatch:
		do
			let cmd @ abi.s0, desc @ abi.s1, st @ abi.s2, sh @ abi.s3, idx @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(ctx: HlExecCtx, vregs: u32[HL_MAX_VREGS], gx: u64, gy: u64, gz: u64, lx: u64, ly: u64, lz: u64, wg_x: u64, wg_y: u64, wg_z: u64, lc_x: u64, lc_y: u64, lc_z: u64), align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a1 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				cmd := a0
				desc := a1
				t0 = mem64[cmd + gd.GfxCmdBuf.dev]
				if t0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				st = mem64[t0 + gd.GfxDevice.backend_state]

				addr_stack @a0, frame.ctx
				a1 = HlExecCtx.SIZE
				invoke _memzero
				mem64[stack + frame.ctx + HlExecCtx.dev_state] = st

				a0 := st
				a1 = mem64[desc + gd.GfxDispatchDesc.pipeline]
				invoke _lookup_pipe
				if r0 == 0 then
					r0 = gd.GFX_ERR_BAD_HANDLE
					goto .done
				end
				sh = mem64[r0 + HlPipeSlot.cs_or_vs]
				if sh == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				mem64[stack + frame.ctx + HlExecCtx.shader] = sh

				// Bind buf0..buf3
				idx = 0
				while idx <u 4 do
					t0 := idx
					t0 <<= 3
					t0 += gd.GfxDispatchDesc.buf0
					a1 = mem64[desc + t0]
					if a1 ~= 0 then
						a0 := st
						invoke _lookup_buf
						if r0 == 0 then
							r0 = gd.GFX_ERR_BAD_HANDLE
							goto .done
						end
						t0 := r0
						addr_stack @a0, frame.ctx
						a0 += HlExecCtx.buf_ptrs
						t1 = mem64[t0 + HlBufSlot.ptr]
						mem64[a0 + idx * 8] = t1
						addr_stack @a0, frame.ctx
						a0 += HlExecCtx.buf_sizes
						t1 = mem64[t0 + HlBufSlot.size]
						mem64[a0 + idx * 8] = t1
					end
					idx += 1
				end

				// Bind uniform buffer
				a1 = mem64[desc + gd.GfxDispatchDesc.uniform_buf]
				if a1 ~= 0 then
					a0 := st
					invoke _lookup_buf
					if r0 == 0 then
						r0 = gd.GFX_ERR_BAD_HANDLE
						goto .done
					end
					t0 = mem64[r0 + HlBufSlot.ptr]
					mem64[stack + frame.ctx + HlExecCtx.unif_ptr] = t0
					t0 = mem64[r0 + HlBufSlot.size]
					mem64[stack + frame.ctx + HlExecCtx.unif_size] = t0
				end

				t0 = mem64[desc + gd.GfxDispatchDesc.push_ptr]
				mem64[stack + frame.ctx + HlExecCtx.push_ptr] = t0
				t0 = mem32[desc + gd.GfxDispatchDesc.push_bytes]
				mem32[stack + frame.ctx + HlExecCtx.push_bytes] = t0

				t0 = mem32[desc + gd.GfxDispatchDesc.grid_x]
				if t0 == 0 then
					t0 = 1
				end
				mem64[stack + frame.gx] = t0
				t0 = mem32[desc + gd.GfxDispatchDesc.grid_y]
				if t0 == 0 then
					t0 = 1
				end
				mem64[stack + frame.gy] = t0
				t0 = mem32[desc + gd.GfxDispatchDesc.grid_z]
				if t0 == 0 then
					t0 = 1
				end
				mem64[stack + frame.gz] = t0

				t0 = mem32[sh + shir.ShaderIr.local_x]
				if t0 == 0 then
					t0 = 1
				end
				mem64[stack + frame.lx] = t0
				t0 = mem32[sh + shir.ShaderIr.local_y]
				if t0 == 0 then
					t0 = 1
				end
				mem64[stack + frame.ly] = t0
				t0 = mem32[sh + shir.ShaderIr.local_z]
				if t0 == 0 then
					t0 = 1
				end
				mem64[stack + frame.lz] = t0

				t0 = 0
				mem64[stack + frame.wg_z] = t0
				.wgz_lp:
				t0 = mem64[stack + frame.wg_z]
				t1 = mem64[stack + frame.gz]
				if t0 >=u t1 then
					r0 = gd.GFX_OK
					goto .done
				end
				t0 = 0
				mem64[stack + frame.wg_y] = t0
				.wgy_lp:
				t0 = mem64[stack + frame.wg_y]
				t1 = mem64[stack + frame.gy]
				if t0 >=u t1 then
					t0 = mem64[stack + frame.wg_z]
					t0 += 1
					mem64[stack + frame.wg_z] = t0
					goto .wgz_lp
				end
				t0 = 0
				mem64[stack + frame.wg_x] = t0
				.wgx_lp:
				t0 = mem64[stack + frame.wg_x]
				t1 = mem64[stack + frame.gx]
				if t0 >=u t1 then
					t0 = mem64[stack + frame.wg_y]
					t0 += 1
					mem64[stack + frame.wg_y] = t0
					goto .wgy_lp
				end
				t0 = 0
				mem64[stack + frame.lc_z] = t0
				.lcz_lp:
				t0 = mem64[stack + frame.lc_z]
				t1 = mem64[stack + frame.lz]
				if t0 >=u t1 then
					t0 = mem64[stack + frame.wg_x]
					t0 += 1
					mem64[stack + frame.wg_x] = t0
					goto .wgx_lp
				end
				t0 = 0
				mem64[stack + frame.lc_y] = t0
				.lcy_lp:
				t0 = mem64[stack + frame.lc_y]
				t1 = mem64[stack + frame.ly]
				if t0 >=u t1 then
					t0 = mem64[stack + frame.lc_z]
					t0 += 1
					mem64[stack + frame.lc_z] = t0
					goto .lcz_lp
				end
				t0 = 0
				mem64[stack + frame.lc_x] = t0
				.lcx_lp:
				t0 = mem64[stack + frame.lc_x]
				t1 = mem64[stack + frame.lx]
				if t0 >=u t1 then
					t0 = mem64[stack + frame.lc_y]
					t0 += 1
					mem64[stack + frame.lc_y] = t0
					goto .lcy_lp
				end

				// Populate sys_vals[0..8]
				mem32[stack + frame.ctx + HlExecCtx.sys_vals + 0] = t0
				t1 = mem64[stack + frame.wg_x]
				mem32[stack + frame.ctx + HlExecCtx.sys_vals + 12] = t1
				a0 = mem64[stack + frame.lx]
				t1 *= a0
				t1 += t0
				mem32[stack + frame.ctx + HlExecCtx.sys_vals + 24] = t1

				t0 = mem64[stack + frame.lc_y]
				mem32[stack + frame.ctx + HlExecCtx.sys_vals + 4] = t0
				t1 = mem64[stack + frame.wg_y]
				mem32[stack + frame.ctx + HlExecCtx.sys_vals + 16] = t1
				a0 = mem64[stack + frame.ly]
				t1 *= a0
				t1 += t0
				mem32[stack + frame.ctx + HlExecCtx.sys_vals + 28] = t1

				t0 = mem64[stack + frame.lc_z]
				mem32[stack + frame.ctx + HlExecCtx.sys_vals + 8] = t0
				t1 = mem64[stack + frame.wg_z]
				mem32[stack + frame.ctx + HlExecCtx.sys_vals + 20] = t1
				a0 = mem64[stack + frame.lz]
				t1 *= a0
				t1 += t0
				mem32[stack + frame.ctx + HlExecCtx.sys_vals + 32] = t1

				addr_stack @a0, frame.ctx
				addr_stack @a1, frame.vregs
				invoke _exec_shader

				t0 = mem64[stack + frame.lc_x]
				t0 += 1
				mem64[stack + frame.lc_x] = t0
				goto .lcx_lp

				.done:
			end
			ret
		end

	cmd_begin_pass:
		do
			let cmd @ abi.s0, desc @ abi.s1, st @ abi.s2, slot @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a1 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				cmd := a0
				desc := a1
				t0 = mem64[cmd + gd.GfxCmdBuf.dev]
				if t0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				st = mem64[t0 + gd.GfxDevice.backend_state]

				// Validate color and depth handles & dimensions before starting pass
				slot = 0
				a1 = mem64[desc + gd.GfxPassDesc.color_tex]
				if a1 ~= 0 then
					a0 := st
					invoke _lookup_tex
					if r0 == 0 then
						r0 = gd.GFX_ERR_BAD_HANDLE
						goto .done
					end
					slot := r0
				end
				a1 = mem64[desc + gd.GfxPassDesc.depth_tex]
				if a1 ~= 0 then
					a0 := st
					invoke _lookup_tex
					if r0 == 0 then
						r0 = gd.GFX_ERR_BAD_HANDLE
						goto .done
					end
					t0 = mem32[r0 + HlTexSlot.format]
					if t0 ~= gd.GFX_FMT_D32_FLOAT then
						r0 = gd.GFX_ERR_INVAL
						goto .done
					end
					if slot ~= 0 then
						t0 = mem32[r0 + HlTexSlot.width]
						t1 = mem32[slot + HlTexSlot.width]
						if t0 ~= t1 then
							r0 = gd.GFX_ERR_INVAL
							goto .done
						end
						t0 = mem32[r0 + HlTexSlot.height]
						t1 = mem32[slot + HlTexSlot.height]
						if t0 ~= t1 then
							r0 = gd.GFX_ERR_INVAL
							goto .done
						end
					end
				end

				t0 = mem64[desc + gd.GfxPassDesc.color_tex]
				mem64[cmd + gd.GfxCmdBuf.cur_color] = t0
				t0 = mem64[desc + gd.GfxPassDesc.depth_tex]
				mem64[cmd + gd.GfxCmdBuf.cur_depth] = t0
				t0 = 1
				mem32[cmd + gd.GfxCmdBuf.in_pass] = t0

				t0 = mem32[desc + gd.GfxPassDesc.color_load]
				if t0 == gd.GFX_LOAD_CLEAR then
					if slot ~= 0 then
						t0 = mem32[slot + HlTexSlot.format]
						if t0 == gd.GFX_FMT_RGBA8_UNORM then
							a0 = mem32[desc + gd.GfxPassDesc.clear_r]
							a1 = mem32[desc + gd.GfxPassDesc.clear_g]
							a2 = mem32[desc + gd.GfxPassDesc.clear_b]
							a3 = mem32[desc + gd.GfxPassDesc.clear_a]
							invoke _f32_pack_rgba8
							a1 := r0
							a0 = mem64[slot + HlTexSlot.ptr]
							t0 = mem32[slot + HlTexSlot.width]
							t1 = mem32[slot + HlTexSlot.height]
							t0 *= t1
							while t0 ~= 0 do
								mem32[a0] = a1
								a0 += 4
								t0 -= 1
							end
						elseif t0 == gd.GFX_FMT_BGRA8_UNORM then
							a0 = mem32[desc + gd.GfxPassDesc.clear_b]
							a1 = mem32[desc + gd.GfxPassDesc.clear_g]
							a2 = mem32[desc + gd.GfxPassDesc.clear_r]
							a3 = mem32[desc + gd.GfxPassDesc.clear_a]
							invoke _f32_pack_rgba8
							a1 := r0
							a0 = mem64[slot + HlTexSlot.ptr]
							t0 = mem32[slot + HlTexSlot.width]
							t1 = mem32[slot + HlTexSlot.height]
							t0 *= t1
							while t0 ~= 0 do
								mem32[a0] = a1
								a0 += 4
								t0 -= 1
							end
						elseif t0 == gd.GFX_FMT_R32_UINT then
							a1 = mem32[desc + gd.GfxPassDesc.clear_r]
							a0 = mem64[slot + HlTexSlot.ptr]
							t0 = mem32[slot + HlTexSlot.width]
							t1 = mem32[slot + HlTexSlot.height]
							t0 *= t1
							while t0 ~= 0 do
								mem32[a0] = a1
								a0 += 4
								t0 -= 1
							end
						elseif t0 == gd.GFX_FMT_RGBA32_FLOAT then
							a0 = mem64[slot + HlTexSlot.ptr]
							t0 = mem32[slot + HlTexSlot.width]
							t1 = mem32[slot + HlTexSlot.height]
							t0 *= t1
							while t0 ~= 0 do
								a1 = mem32[desc + gd.GfxPassDesc.clear_r]
								mem32[a0 + 0] = a1
								a1 = mem32[desc + gd.GfxPassDesc.clear_g]
								mem32[a0 + 4] = a1
								a1 = mem32[desc + gd.GfxPassDesc.clear_b]
								mem32[a0 + 8] = a1
								a1 = mem32[desc + gd.GfxPassDesc.clear_a]
								mem32[a0 + 12] = a1
								a0 += 16
								t0 -= 1
							end
						end
					end
				end

				t0 = mem32[desc + gd.GfxPassDesc.depth_load]
				if t0 == gd.GFX_LOAD_CLEAR then
					a1 = mem64[desc + gd.GfxPassDesc.depth_tex]
					if a1 ~= 0 then
						a0 := st
						invoke _lookup_tex
						if r0 ~= 0 then
							slot := r0
							a0 = mem64[slot + HlTexSlot.ptr]
							t0 = mem32[slot + HlTexSlot.width]
							t1 = mem32[slot + HlTexSlot.height]
							t0 *= t1
							a1 = mem32[desc + gd.GfxPassDesc.clear_depth]
							while t0 ~= 0 do
								mem32[a0] = a1
								a0 += 4
								t0 -= 1
							end
						end
					end
				end

				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	cmd_end_pass:
		do
			let cmd @ abi.arg0, z @ abi.t0, r0 @ abi.ret0
			if cmd == 0 then
				r0 = gd.GFX_ERR_INVAL
				ret
			end
			z = 0
			mem32[cmd + gd.GfxCmdBuf.in_pass] = z
			r0 = gd.GFX_OK
			ret
		end

	cmd_draw:
		do
			let cmd @ abi.s0, desc @ abi.s1, st @ abi.s2, corner @ abi.s3, vout @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(vs_ctx: HlExecCtx, fs_ctx: HlExecCtx, vregs: u32[HL_MAX_VREGS], tri_verts: HlVertOut[3], ras_aux: u64[2], color_slot: u64, depth_slot: u64, pipe_slot: u64, vb_ptr: u64, vb_size: u64, vb_stride: u64, fb_w_f: u32, fb_h_f: u32, v_idx: u64, v_end: u64, tri_i: u64, tri_bad: u32), align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a1 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				cmd := a0
				desc := a1
				t0 = mem64[cmd + gd.GfxCmdBuf.dev]
				if t0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				st = mem64[t0 + gd.GfxDevice.backend_state]

				a0 := st
				a1 = mem64[desc + gd.GfxDrawDesc.pipeline]
				invoke _lookup_pipe
				if r0 == 0 then
					r0 = gd.GFX_ERR_BAD_HANDLE
					goto .done
				end
				mem64[stack + frame.pipe_slot] = r0
				t0 = mem32[r0 + HlPipeSlot.vb_stride]
				mem64[stack + frame.vb_stride] = t0

				t0 = 0
				mem64[stack + frame.color_slot] = t0
				mem64[stack + frame.depth_slot] = t0
				a1 = mem64[cmd + gd.GfxCmdBuf.cur_color]
				if a1 ~= 0 then
					a0 := st
					invoke _lookup_tex
					if r0 == 0 then
						r0 = gd.GFX_ERR_BAD_HANDLE
						goto .done
					end
					mem64[stack + frame.color_slot] = r0
				end
				a1 = mem64[cmd + gd.GfxCmdBuf.cur_depth]
				if a1 ~= 0 then
					a0 := st
					invoke _lookup_tex
					if r0 == 0 then
						r0 = gd.GFX_ERR_BAD_HANDLE
						goto .done
					end
					mem64[stack + frame.depth_slot] = r0
				end

				t0 = mem64[stack + frame.color_slot]
				if t0 == 0 then
					t0 = mem64[stack + frame.depth_slot]
				end
				if t0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				a0 = mem32[t0 + HlTexSlot.width]
				a1 = 2
				invoke _f32_unop
				mem32[stack + frame.fb_w_f] = r0
				t0 = mem64[stack + frame.color_slot]
				if t0 == 0 then
					t0 = mem64[stack + frame.depth_slot]
				end
				a0 = mem32[t0 + HlTexSlot.height]
				a1 = 2
				invoke _f32_unop
				mem32[stack + frame.fb_h_f] = r0

				t0 = 0
				mem64[stack + frame.vb_ptr] = t0
				mem64[stack + frame.vb_size] = t0
				a1 = mem64[desc + gd.GfxDrawDesc.vertex_buf]
				if a1 ~= 0 then
					a0 := st
					invoke _lookup_buf
					if r0 == 0 then
						r0 = gd.GFX_ERR_BAD_HANDLE
						goto .done
					end
					t0 = mem64[r0 + HlBufSlot.ptr]
					mem64[stack + frame.vb_ptr] = t0
					t0 = mem64[r0 + HlBufSlot.size]
					mem64[stack + frame.vb_size] = t0
				end

				addr_stack @a0, frame.vs_ctx
				a1 = HlExecCtx.SIZE
				invoke _memzero
				addr_stack @a0, frame.fs_ctx
				a1 = HlExecCtx.SIZE
				invoke _memzero

				t0 = mem64[stack + frame.pipe_slot]
				t1 = mem64[t0 + HlPipeSlot.cs_or_vs]
				mem64[stack + frame.vs_ctx + HlExecCtx.shader] = t1
				t1 = mem64[t0 + HlPipeSlot.fs]
				mem64[stack + frame.fs_ctx + HlExecCtx.shader] = t1
				mem64[stack + frame.vs_ctx + HlExecCtx.dev_state] = st
				mem64[stack + frame.fs_ctx + HlExecCtx.dev_state] = st

				a1 = mem64[desc + gd.GfxDrawDesc.uniform_buf]
				if a1 ~= 0 then
					a0 := st
					invoke _lookup_buf
					if r0 == 0 then
						r0 = gd.GFX_ERR_BAD_HANDLE
						goto .done
					end
					t0 = mem64[r0 + HlBufSlot.ptr]
					t1 = mem64[r0 + HlBufSlot.size]
					mem64[stack + frame.vs_ctx + HlExecCtx.unif_ptr] = t0
					mem64[stack + frame.vs_ctx + HlExecCtx.unif_size] = t1
					mem64[stack + frame.fs_ctx + HlExecCtx.unif_ptr] = t0
					mem64[stack + frame.fs_ctx + HlExecCtx.unif_size] = t1
				end

				t0 = mem64[desc + gd.GfxDrawDesc.push_ptr]
				mem64[stack + frame.vs_ctx + HlExecCtx.push_ptr] = t0
				mem64[stack + frame.fs_ctx + HlExecCtx.push_ptr] = t0
				t0 = mem32[desc + gd.GfxDrawDesc.push_bytes]
				if t0 >u gd.GFX_MAX_PUSH_BYTES then
					t0 = gd.GFX_MAX_PUSH_BYTES
				end
				mem32[stack + frame.vs_ctx + HlExecCtx.push_bytes] = t0
				mem32[stack + frame.fs_ctx + HlExecCtx.push_bytes] = t0

				t0 = mem32[desc + gd.GfxDrawDesc.first_vertex]
				t1 = mem32[desc + gd.GfxDrawDesc.vertex_count]
				t1 += t0
				mem64[stack + frame.v_idx] = t0
				mem64[stack + frame.v_end] = t1
				t0 = 0
				mem64[stack + frame.tri_i] = t0

				.tri_loop:
				t0 = mem64[stack + frame.v_idx]
				t0 += 3
				t1 = mem64[stack + frame.v_end]
				if t0 >u t1 then
					r0 = gd.GFX_OK
					goto .done
				end

				t0 = 0
				mem32[stack + frame.tri_bad] = t0
				corner = 0
				addr_stack @vout, frame.tri_verts
				while corner <u 3 do
					t0 = mem64[stack + frame.v_idx]
					t0 += corner
					mem32[stack + frame.vs_ctx + HlExecCtx.sys_vals + 24] = t0
					t1 = mem64[stack + frame.vb_ptr]
					a1 = 0
					if t1 ~= 0 then
						a0 = mem64[stack + frame.vb_stride]
						a0 *= t0
						a2 = mem64[stack + frame.vb_size]
						if a0 <u a2 then
							t1 += a0
							a1 := a2
							a1 -= a0
						else
							t1 = 0
						end
					end
					mem64[stack + frame.vs_ctx + HlExecCtx.vb_vert_ptr] = t1
					mem64[stack + frame.vs_ctx + HlExecCtx.vb_vert_avail] = a1

					addr_stack @a0, frame.vs_ctx
					addr_stack @a1, frame.vregs
					invoke _exec_shader

					// Reject behind-camera or NaN w (require v3 > 0.0)
					a0 = mem32[stack + frame.vregs + 12]
					a1 = 0
					a2 = shir.SH_CMP_GT
					invoke _f32_cmp
					if r0 == 0 then
						t0 = 1
						mem32[stack + frame.tri_bad] = t0
						break
					end

					// Perspective divide: inv_w = 1.0 / v3
					a0 = mem32[stack + frame.vregs + 12]
					a1 = 6
					invoke _f32_unop
					mem32[vout + HlVertOut.inv_w] = r0

					// sx = (v0 * inv_w * 0.5 + 0.5) * fb_w
					a0 = mem32[stack + frame.vregs + 0]
					a1 = mem32[vout + HlVertOut.inv_w]
					a2 = 2
					invoke _f32_binop
					a0 := r0
					movi @a1, 0x3F000000
					a2 = 2
					invoke _f32_binop
					a0 := r0
					movi @a1, 0x3F000000
					a2 = 0
					invoke _f32_binop
					a0 := r0
					a1 = mem32[stack + frame.fb_w_f]
					a2 = 2
					invoke _f32_binop
					mem32[vout + HlVertOut.sx] = r0

					// sy = (0.5 - v1 * inv_w * 0.5) * fb_h
					a0 = mem32[stack + frame.vregs + 4]
					a1 = mem32[vout + HlVertOut.inv_w]
					a2 = 2
					invoke _f32_binop
					a0 := r0
					movi @a1, 0x3F000000
					a2 = 2
					invoke _f32_binop
					a1 := r0
					movi @a0, 0x3F000000
					a2 = 1
					invoke _f32_binop
					a0 := r0
					a1 = mem32[stack + frame.fb_h_f]
					a2 = 2
					invoke _f32_binop
					mem32[vout + HlVertOut.sy] = r0

					// ndc_z = v2 * inv_w
					a0 = mem32[stack + frame.vregs + 8]
					a1 = mem32[vout + HlVertOut.inv_w]
					a2 = 2
					invoke _f32_binop
					mem32[vout + HlVertOut.ndc_z] = r0

					// Copy varyings v4..v15 -> vout.var[0..11]
					t0 = 0
					addr_stack @a0, frame.vregs
					a0 += 16
					a2 := vout
					a2 += HlVertOut.var
					while t0 <u HL_MAX_VARYINGS do
						a1 = mem32[a0 + t0 * 4]
						mem32[a2 + t0 * 4] = a1
						t0 += 1
					end

					vout += HlVertOut.SIZE
					corner += 1
				end

				t0 = mem32[stack + frame.tri_bad]
				if t0 == 0 then
					t0 = mem64[stack + frame.tri_i]
					mem32[stack + frame.fs_ctx + HlExecCtx.prim_id] = t0
					t0 = mem64[stack + frame.depth_slot]
					mem64[stack + frame.ras_aux + 0] = t0
					t0 = mem64[stack + frame.pipe_slot]
					mem64[stack + frame.ras_aux + 8] = t0

					addr_stack @a0, frame.tri_verts
					addr_stack @a1, frame.fs_ctx
					a2 = mem64[stack + frame.color_slot]
					addr_stack @a3, frame.ras_aux
					invoke _raster_tri
					if r0 ~= 0 then
						goto .done
					end
				end

				t0 = mem64[stack + frame.v_idx]
				t0 += 3
				mem64[stack + frame.v_idx] = t0
				t0 = mem64[stack + frame.tri_i]
				t0 += 1
				mem64[stack + frame.tri_i] = t0
				goto .tri_loop

				.done:
			end
			ret
		end

	// ---- Headless Offscreen Swapchain ----

	swap_init:
		do
			let dev @ abi.s0, sc @ abi.s1, desc @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.lr, locals(td: gd.GfxTexDesc), align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a1 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a2 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				dev := a0
				sc := a1
				desc := a2
				a0 := sc
				a1 = gd.GfxSwapchain.SIZE
				invoke _memzero
				mem64[sc + gd.GfxSwapchain.dev] = dev
				t0 = mem32[desc + gd.GfxSwapchainDesc.width]
				mem32[sc + gd.GfxSwapchain.width] = t0
				mem32[stack + frame.td + gd.GfxTexDesc.width] = t0
				t0 = mem32[desc + gd.GfxSwapchainDesc.height]
				mem32[sc + gd.GfxSwapchain.height] = t0
				mem32[stack + frame.td + gd.GfxTexDesc.height] = t0
				t0 = 1
				mem32[stack + frame.td + gd.GfxTexDesc.depth] = t0
				mem32[stack + frame.td + gd.GfxTexDesc.mip_levels] = t0
				t0 = mem32[desc + gd.GfxSwapchainDesc.format]
				if t0 == gd.GFX_FMT_UNDEFINED then
					t0 = gd.GFX_FMT_RGBA8_UNORM
				end
				mem32[sc + gd.GfxSwapchain.format] = t0
				mem32[stack + frame.td + gd.GfxTexDesc.format] = t0
				t0 = gd.GFX_TEX_COLOR_ATTACHMENT | gd.GFX_TEX_TRANSFER_SRC
				mem32[stack + frame.td + gd.GfxTexDesc.usage] = t0
				t0 = 0
				mem32[stack + frame.td + gd.GfxTexDesc.filter] = t0
				mem32[stack + frame.td + gd.GfxTexDesc._pad0] = t0
				t0 = 1
				mem32[sc + gd.GfxSwapchain.image_count] = t0
				a0 := dev
				addr_stack @a1, frame.td
				a2 := sc
				a2 += gd.GfxSwapchain.cur_tex
				invoke tex_create
				.done:
			end
			ret
		end

	swap_acquire:
		do
			let sc @ abi.arg0, out_t @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
			if sc == 0 then
				r0 = gd.GFX_ERR_INVAL
				ret
			end
			if out_t == 0 then
				r0 = gd.GFX_ERR_INVAL
				ret
			end
			t0 = mem64[sc + gd.GfxSwapchain.cur_tex]
			mem64[out_t] = t0
			r0 = gd.GFX_OK
			ret
		end

	swap_present:
		do
			let sc @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.s0, abi.lr, align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				sc := a0
				t0 = mem64[sc + gd.GfxSwapchain.dev]
				if t0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				a0 = mem64[t0 + gd.GfxDevice.backend_state]
				invoke _lookup_tex
				if r0 == 0 then
					r0 = gd.GFX_ERR_BAD_HANDLE
					goto .done
				end
				t0 = mem32[sc + gd.GfxSwapchain.cur_index]
				t0 += 1
				mem32[sc + gd.GfxSwapchain.cur_index] = t0
				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	swap_resize:
		do
			let sc @ abi.s0, nw @ abi.s1, nh @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.lr, locals(td: gd.GfxTexDesc), align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a1 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				if a2 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				movi @t0, 65535
				if a1 >u t0 then
					r0 = gd.GFX_ERR_OUT_OF_RANGE
					goto .done
				end
				if a2 >u t0 then
					r0 = gd.GFX_ERR_OUT_OF_RANGE
					goto .done
				end
				sc := a0
				nw := a1
				nh := a2
				a0 = mem64[sc + gd.GfxSwapchain.dev]
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				a1 = mem64[sc + gd.GfxSwapchain.cur_tex]
				if a1 ~= 0 then
					invoke tex_destroy
				end
				t0 = 0
				mem64[sc + gd.GfxSwapchain.cur_tex] = t0
				mem32[sc + gd.GfxSwapchain.width] = nw
				mem32[sc + gd.GfxSwapchain.height] = nh
				mem32[stack + frame.td + gd.GfxTexDesc.width] = nw
				mem32[stack + frame.td + gd.GfxTexDesc.height] = nh
				t0 = 1
				mem32[stack + frame.td + gd.GfxTexDesc.depth] = t0
				mem32[stack + frame.td + gd.GfxTexDesc.mip_levels] = t0
				t0 = mem32[sc + gd.GfxSwapchain.format]
				mem32[stack + frame.td + gd.GfxTexDesc.format] = t0
				t0 = gd.GFX_TEX_COLOR_ATTACHMENT | gd.GFX_TEX_TRANSFER_SRC
				mem32[stack + frame.td + gd.GfxTexDesc.usage] = t0
				t0 = 0
				mem32[stack + frame.td + gd.GfxTexDesc.filter] = t0
				mem32[stack + frame.td + gd.GfxTexDesc._pad0] = t0
				a0 = mem64[sc + gd.GfxSwapchain.dev]
				addr_stack @a1, frame.td
				a2 := sc
				a2 += gd.GfxSwapchain.cur_tex
				invoke tex_create
				if r0 ~= 0 then
					t0 = 0
					mem64[sc + gd.GfxSwapchain.cur_tex] = t0
				end
				.done:
			end
			ret
		end

	swap_destroy:
		do
			let sc @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
			frame save abi.s0, abi.lr, align 16
				if a0 == 0 then
					r0 = gd.GFX_ERR_INVAL
					goto .done
				end
				sc := a0
				a0 = mem64[sc + gd.GfxSwapchain.dev]
				a1 = mem64[sc + gd.GfxSwapchain.cur_tex]
				if a1 ~= 0 then
					invoke tex_destroy
				end
				a0 := sc
				a1 = gd.GfxSwapchain.SIZE
				invoke _memzero
				r0 = gd.GFX_OK
				.done:
			end
			ret
		end

	end
