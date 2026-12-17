// std/gpu/amd/gfx.asm — Layer 1: Freestanding AMD RDNA 2 (GFX10.3) Hardware 3D Rasterizer (x86-64)
// Dependencies: Layer 0 (pm4_regs.asm, gfx10_regs.asm, gfx10_3d_regs.asm), Layer 1 (pm4.asm).
// Zero OS/kernel dependencies, zero hidden allocations, 0 bytes emitted on import.
// Drives the GFX10.3 fixed-function 3D rasterizer directly on AMDGPU_HW_IP_GFX:
//   Legacy Wave32 VS (vertex_id * stride + attr_off global_load, exp param0..2 + exp pos0 done)
//   -> PA/SC (hardware clipping, perspective divide, viewport transform, triangle setup, culling)
//   -> Wave32 PS (hardware v_interp_p1/p2_f32 perspective barycentrics, exp mrt0 32_ABGR done vm)
//   -> CB MRT0 (256B-aligned linear RGBA8/BGRA8) + optional DB Z32_FLOAT (64KB_Z) depth test!
// All routines are contract-verified by sapphire advise --contracts.

module_version 1, 0, 0

import "pm4_regs.asm" as apm4r
import "gfx10_regs.asm" as ag10r
import "gfx10_3d_regs.asm" as ag3d
import "pm4.asm" as apm4

// Caller-owned AMD RDNA 2 Hardware 3D Draw Descriptor (128 bytes)
struct AmdGfxDrawDesc
	color_gpu_va:   u64         // +0   256B-aligned linear RGBA8/BGRA8 render target GPU VA
	width:          u32         // +8   width in pixels (64..16384, multiple of 64 for 256B linear pitch)
	height:         u32         // +12  height in pixels (1..16384)
	depth_gpu_va:   u64         // +16  0 = depth disabled, nonzero = 64 KiB-aligned Z32_FLOAT (SW_64KB_Z) VA
	vs_gpu_va:      u64         // +24  256B-aligned Wave32 VS RDNA2 code GPU VA
	vs_vgprs:       u32         // +32  VS VGPR count (<vs>.FULLREGS, 8..256)
	vs_num_params:  u32         // +36  VS param export count (<vs>.CONSTVEC4S, 1..3)
	vs_unif_gpu_va: u64         // +40  optional 4B-aligned VS uniform buffer GPU VA (s[4:5])
	fs_gpu_va:      u64         // +48  256B-aligned Wave32 FS RDNA2 code GPU VA
	fs_vgprs:       u32         // +56  FS VGPR count (<fs>.FULLREGS, 8..256)
	cull_mode:      u32         // +60  0=none, 1=cull_back, 2=cull_front
	fs_unif_gpu_va: u64         // +64  optional 4B-aligned FS uniform buffer GPU VA (s[4:5])
	vb_gpu_va:      u64         // +72  4B-aligned vertex buffer GPU VA (s[0:1])
	vb_stride:      u32         // +80  bytes per vertex (s2, e.g. 32 for pos+col, 48 for pos+col+uv)
	vertex_count:   u32         // +84  vertex count for DRAW_INDEX_AUTO (>= 3)
	color_swap:          u32    // +88  0=SWAP_STD (RGBA8), 1=SWAP_ALT (BGRA8)
	_pad0:               u32    // +92
	fs_tex_table_gpu_va: u64    // +96  optional 16B-aligned FS T#/S# descriptor table GPU VA (s[0:1], 48B/slot)
	idx_gpu_va:          u64    // +104 optional 2B/4B-aligned index buffer GPU VA (used when idx_type != 0)
	idx_type:            u32    // +112 0=auto/non-indexed, 1=u16 (DRAW_INDEX_2), 2=u32 (DRAW_INDEX_2)
	draw_flags:          u32    // +116 bit0=NO_CLEAR_STATE, bit1=NO_FLUSH, bit2=CLEAR_COLOR, bit3=CLEAR_DEPTH
	clear_color:         u32    // +120 GPU CP-DMA clear color (used when draw_flags & CLEAR_COLOR)
	clear_depth:         u32    // +124 GPU CP-DMA clear depth u32 bits (used when draw_flags & CLEAR_DEPTH)
end
assert AmdGfxDrawDesc.SIZE == 128
assert AmdGfxDrawDesc.vs_gpu_va == 24
assert AmdGfxDrawDesc.fs_gpu_va == 48
assert AmdGfxDrawDesc.vb_gpu_va == 72
assert AmdGfxDrawDesc.fs_tex_table_gpu_va == 96
assert AmdGfxDrawDesc.idx_gpu_va == 104
assert AmdGfxDrawDesc.clear_color == 120

AMD_GFX_IDX_NONE            = 0
AMD_GFX_IDX_U16             = 1
AMD_GFX_IDX_U32             = 2
AMD_GFX_COLOR_R32F          = 4     // Linear 32-bit IEEE-754 float single-channel color target (4 bytes/pixel)
AMD_GFX_DRAW_NO_CLEAR_STATE = 1
AMD_GFX_DRAW_NO_FLUSH       = 2
AMD_GFX_DRAW_CLEAR_COLOR    = 4
AMD_GFX_DRAW_CLEAR_DEPTH    = 8
AMD_GFX_DRAW_STATE_ONLY     = 16  // Bind pipeline + clears + NUM_INSTANCES/INDEX_TYPE; caller emits viewports & draws!
AMD_GFX_DRAW_BLEND_PREMUL   = 32  // CB_BLEND0_CONTROL = ONE / ONE_MINUS_SRC_ALPHA (0x65010501)
AMD_GFX_DRAW_BLEND_ADDITIVE = 64  // CB_BLEND0_CONTROL = ONE / ONE (0x61010101)
AMD_GFX_DRAW_DEPTH_NO_WRITE = 128 // DB_DEPTH_CONTROL omits Z_WRITE_ENABLE (transparent pass)
AMD_GFX_DRAW_PS_MULTI_BUF   = 256 // Fragment shader uses >1 storage buffer (PS USER_SGPR=12)
AMD_GFX_DRAW_REVZ           = 512 // Reversed-Z depth compare (FRAG_GREATER instead of FRAG_LESS)
AMD_GFX_DRAW_KILL_ENABLE    = 1024 // Enable PS lane kill / discard (DB_SHADER_CONTROL.KILL_ENABLE)
AMD_GFX_DRAW_BLEND_ALPHA    = 2048 // CB_BLEND0_CONTROL = SRC_ALPHA / ONE_MINUS_SRC_ALPHA (0x65010504)

// GFX10.3 Texture + Sampler Descriptor Slot (48 bytes: 32B T# + 16B S#)
struct AmdGfxTexSlot
	rsrc: u32[8]                // +0   SQ_IMG_RSRC_WORD0..7 (T#)
	samp: u32[4]                // +32  SQ_IMG_SAMP_WORD0..3 (S#)
end
assert AmdGfxTexSlot.SIZE == 48

// GFX10.3 Sub-Viewport / Draw Region Rect (16 bytes)
struct AmdGfxViewport
	x: u32                      // +0   left pixel coordinate (>= 0)
	y: u32                      // +4   top pixel coordinate (>= 0)
	w: u32                      // +8   region width in pixels (> 0)
	h: u32                      // +12  region height in pixels (> 0)
end
assert AmdGfxViewport.SIZE == 16

AMD_TEX_FILTER_NEAREST  = 0
AMD_TEX_FILTER_BILINEAR = 1
AMD_TEX_CLAMP_REPEAT    = 0
AMD_TEX_CLAMP_EDGE      = 1

if_arch x86_64

	// ============================================================================
	// Machine-Checkable Contracts (x86-64 SysV AMD64)
	// ============================================================================

	contract write_tex_desc
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rcx, rdx, r8..r11, flags
		stack_max 0
		stack_net 0
	end

	contract emit_draw
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0, flags
		stack_max 144
		stack_net 0
	end

	contract emit_draw_fast
		inputs    rdi, rsi, rdx, rcx, r8
		outputs   rax
		clobbers  r9, r10, r11, flags
		stack_max 0
		stack_net 0
	end

	contract emit_timestamp
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, r8..r11, flags
		stack_max 32
		stack_net 0
	end

	contract emit_end_pass
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 48
		stack_net 0
	end

	contract emit_viewport
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0, xmm1, flags
		stack_max 64
		stack_net 0
	end

	contract emit_draw_indirect
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  r8, r9, r10, r11, flags
		stack_max 0
		stack_net 0
	end

	contract emit_bind_vs_buf
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, r8, r9, r10, flags
		stack_max 0
		stack_net 0
	end

	contract emit_bind_fs_buf
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, r8, r9, r10, flags
		stack_max 0
		stack_net 0
	end

	contract emit_bind_fs_tex
		inputs    rdi, rsi
		outputs   rax
		clobbers  rcx, r8, r9, r10, flags
		stack_max 0
		stack_net 0
	end

	contract emit_bind_vs_vb
		inputs    rdi, rsi, rdx
		outputs   rax
		clobbers  rcx, r8, r9, r10, flags
		stack_max 0
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=16

	// write_tex_desc(rdi=AmdGfxTexSlot*, rsi=tex_gpu_va, edx=width, ecx=height, r8d=filter, r9d=clamp) -> rax=1/0
	// Writes a GFX10.3 linear RGBA8 UNORM 2D T# (32B) + S# (16B) descriptor slot.
	// width must be 64..8192 and a multiple of 64 (256B linear pitch); tex_gpu_va must be 256B-aligned.
	write_tex_desc:
		test rdi, rdi
		jz .tfail
		test rsi, rsi
		jz .tfail
		test rsi, 255
		jnz .tfail
		cmp edx, 64
		jb .tfail
		cmp edx, 8192
		ja .tfail
		test edx, 63
		jnz .tfail
		test ecx, ecx
		jz .tfail
		cmp ecx, 16384
		ja .tfail
		cmp r8d, 1
		ja .tfail
		cmp r9d, 1
		ja .tfail

		sub edx, 1                  // w - 1 (63..8191)
		sub ecx, 1                  // h - 1 (0..16383)

		// rsrc[0] = va >> 8
		mov rax, rsi
		shr rax, 8
		mov [rdi + 0], eax

		// rsrc[1] = ((va >> 40) & 0xff) | (GFX10_FORMAT_8_8_8_8_UNORM=56 << 20) | (((w-1) & 3) << 30)
		mov rax, rsi
		shr rax, 40
		and eax, 0xff
		or eax, 56 << 20
		mov r10d, edx
		and r10d, 3
		shl r10d, 30
		or eax, r10d
		mov [rdi + 4], eax

		// rsrc[2] = ((w-1) >> 2) | ((h-1) << 14) | RESOURCE_LEVEL(1<<31)
		mov eax, edx
		shr eax, 2
		mov r10d, ecx
		shl r10d, 14
		or eax, r10d
		or eax, 0x80000000
		mov [rdi + 8], eax

		// rsrc[3] = DST_SEL(X=4,Y=5,Z=6,W=7) | SW_MODE(LINEAR=0) | TYPE(SQ_RSRC_IMG_2D=9)
		mov dword [rdi + 12], 0x90000fac

		// rsrc[4] = DEPTH = pitch_texels - 1 = w - 1 (GFX10.3 linear 2D custom pitch in texels)
		mov [rdi + 16], edx

		// rsrc[5] = PERF_MOD(4 << 20), rsrc[6..7] = 0
		mov dword [rdi + 20], 4 << 20
		mov dword [rdi + 24], 0
		mov dword [rdi + 28], 0

		// samp[0]: CLAMP_X/Y/Z (0=WRAP, 2=CLAMP_LAST_TEXEL) | DISABLE_CUBE_WRAP(1<<28)
		xor eax, eax
		test r9d, r9d
		jz .clamp_wrap
		mov eax, 2 | (2 << 3) | (2 << 6)
	.clamp_wrap:
		or eax, 1 << 28
		mov [rdi + 32], eax

		// samp[1] = 0 (single mip: MIN_LOD=0, MAX_LOD=0)
		mov dword [rdi + 36], 0

		// samp[2] = XY_MAG_FILTER(filter<<20) | XY_MIN_FILTER(filter<<22)
		mov eax, r8d
		shl eax, 20
		mov r10d, r8d
		shl r10d, 22
		or eax, r10d
		mov [rdi + 40], eax

		// samp[3] = 0 (BORDER_COLOR_TRANS_BLACK)
		mov dword [rdi + 44], 0

		mov eax, 1
		ret
	.tfail:
		xor eax, eax
		ret

		// emit_draw(rdi=AmdPm4Stream*, rsi=AmdGfxDrawDesc*) -> rax=1 ok / 0 fail
		// Emits complete self-contained GFX10.3 3D pipeline state + DRAW_INDEX_AUTO + CB/DB cache flush.
		// Atomically rolls back stream->dwords on invalid inputs or buffer overflow.
	emit_draw:
		frame save rbx, r12, r13, locals(ud: u32[16]), align 16
			test rdi, rdi
			jz .fail_no_rb
			test rsi, rsi
			jz .fail_no_rb
			mov rbx, rdi                // stream
			mov r12, rsi                // desc
			mov r13, [rbx + apm4.AmdPm4Stream.dwords]

			// Validate render target, shaders, vertex buffer, and counts
			mov eax, [r12 + AmdGfxDrawDesc.color_swap]
			cmp eax, 0xffffffff
			je .val_depth_only
			cmp eax, AMD_GFX_COLOR_R32F
			ja .fail_rb
			mov rax, [r12 + AmdGfxDrawDesc.color_gpu_va]
			test rax, rax
			jz .fail_rb
			test rax, 255
			jnz .fail_rb
			jmp .val_dims
		.val_depth_only:
			cmp qword [r12 + AmdGfxDrawDesc.depth_gpu_va], 0
			je .fail_rb
		.val_dims:
			mov eax, [r12 + AmdGfxDrawDesc.width]
			cmp eax, 64
			jb .fail_rb
			cmp eax, 16384
			ja .fail_rb
			test eax, 63                // linear 256B pitch requirement (width*4 % 256 == 0)
			jnz .fail_rb
			mov eax, [r12 + AmdGfxDrawDesc.height]
			test eax, eax
			jz .fail_rb
			cmp eax, 16384
			ja .fail_rb
			mov rax, [r12 + AmdGfxDrawDesc.depth_gpu_va]
			test rax, rax
			jz .depth_va_ok
			test rax, 0xffff            // 64 KiB alignment for SW_64KB_Z
			jnz .fail_rb
		.depth_va_ok:
			mov rax, [r12 + AmdGfxDrawDesc.vs_gpu_va]
			test rax, rax
			jz .fail_rb
			test rax, 255
			jnz .fail_rb
			mov rax, [r12 + AmdGfxDrawDesc.fs_gpu_va]
			test rax, rax
			jz .fail_rb
			test rax, 255
			jnz .fail_rb
			mov eax, [r12 + AmdGfxDrawDesc.vs_vgprs]
			test eax, eax
			jz .fail_rb
			cmp eax, 256
			ja .fail_rb
			mov eax, [r12 + AmdGfxDrawDesc.fs_vgprs]
			test eax, eax
			jz .fail_rb
			cmp eax, 256
			ja .fail_rb
			mov eax, [r12 + AmdGfxDrawDesc.vs_num_params]
			test eax, eax
			jz .fail_rb
			cmp eax, 3
			ja .fail_rb
			cmp qword [r12 + AmdGfxDrawDesc.vb_gpu_va], 0
			je .fail_rb
			cmp dword [r12 + AmdGfxDrawDesc.vb_stride], 16
			jb .fail_rb
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_STATE_ONLY
			jnz .cnt_ok
			cmp dword [r12 + AmdGfxDrawDesc.vertex_count], 3
			jb .fail_rb
		.cnt_ok:
			cmp dword [r12 + AmdGfxDrawDesc.cull_mode], 2
			ja .fail_rb
			cmp dword [r12 + AmdGfxDrawDesc.idx_type], 2
			ja .fail_rb
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_STATE_ONLY
			jnz .idx_ok
			cmp dword [r12 + AmdGfxDrawDesc.idx_type], 0
			je .idx_ok
			cmp qword [r12 + AmdGfxDrawDesc.idx_gpu_va], 0
			je .fail_rb
		.idx_ok:

			// 1. Context control + CLEAR_STATE baseline + cache invalidate (optional for multi-draw)
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_NO_CLEAR_STATE
			jnz .skip_clear_state
			mov rdi, rbx
			call apm4.emit_context_control
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			call apm4.emit_clear_state
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, apm4r.GCR_GLI_INV_ALL | apm4r.GCR_GLK_INV | apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_INV
			xor edx, edx                // apm4r.PM4_SHADER_TYPE_GFX = 0
			call apm4.emit_acquire_mem
			test rax, rax
			jz .fail_rb
		.skip_clear_state:

			// 1b. Optional GPU-side CP DMA clears (PKT3_DMA_DATA constant fill, zero CPU writes!)
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_CLEAR_COLOR | AMD_GFX_DRAW_CLEAR_DEPTH
			jz .after_gpu_clears
			mov eax, [r12 + AmdGfxDrawDesc.width]
			mov ecx, [r12 + AmdGfxDrawDesc.height]
			mul ecx
			shl rax, 2                  // fb_bytes = width * height * 4 (8 for RGBA16F)
			cmp dword [r12 + AmdGfxDrawDesc.color_swap], 2
			jne .clr_sz_ok
			shl rax, 1
		.clr_sz_ok:
			mov [rsp + frame.ud + 0], rax
			cmp dword [r12 + AmdGfxDrawDesc.color_swap], 0xffffffff
			je .chk_clr_depth
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_CLEAR_COLOR
			jz .chk_clr_depth
			mov rdi, rbx
			mov rsi, [r12 + AmdGfxDrawDesc.color_gpu_va]
			mov rdx, [rsp + frame.ud + 0]
			mov ecx, [r12 + AmdGfxDrawDesc.clear_color]
			xor r8d, r8d                // PM4_SHADER_TYPE_GFX = 0
			call apm4.emit_dma_fill32
			test rax, rax
			jz .fail_rb
		.chk_clr_depth:
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_CLEAR_DEPTH
			jz .post_clr_sync
			mov rsi, [r12 + AmdGfxDrawDesc.depth_gpu_va]
			test rsi, rsi
			jz .post_clr_sync
			// SW_64KB_Z Z32 macrotiles are 128x128 (64 KiB each): align both W and H to 128!
			mov eax, [r12 + AmdGfxDrawDesc.width]
			add eax, 127
			and eax, -128
			mov edx, [r12 + AmdGfxDrawDesc.height]
			add edx, 127
			and edx, -128
			mul edx
			shl rax, 2
			mov rdx, rax
			mov rdi, rbx
			mov ecx, [r12 + AmdGfxDrawDesc.clear_depth]
			xor r8d, r8d
			call apm4.emit_dma_fill32
			test rax, rax
			jz .fail_rb
		.post_clr_sync:
			// Invalidate GL2/CB/DB caches after CP DMA fill so rasterizer reads fresh cleared targets
			mov rdi, rbx
			mov esi, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
			xor edx, edx
			call apm4.emit_acquire_mem
			test rax, rax
			jz .fail_rb
		.after_gpu_clears:

			// 2. Geometry engine, GFX10.3 preamble & legacy Wave32 VS pipeline stages
			mov rdi, rbx
			mov esi, ag3d.GE_MIN_VTX_INDX
			xor edx, edx
			call apm4.emit_set_uconfig_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.GE_INDX_OFFSET
			xor edx, edx
			call apm4.emit_set_uconfig_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.GE_MAX_VTX_INDX
			mov edx, 0xffffffff
			call apm4.emit_set_uconfig_reg1
			test rax, rax
			jz .fail_rb
			// UCONFIG register NOT cleared by CLEAR_STATE; must be 0 so DRAW_INDEX_AUTO doesn't restart on vertex 0!
			mov rdi, rbx
			mov esi, ag3d.GE_MULTI_PRIM_IB_RESET_EN
			xor edx, edx
			call apm4.emit_set_uconfig_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.VGT_INSTANCE_BASE_ID
			xor edx, edx
			call apm4.emit_set_uconfig_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.GE_STEREO_CNTL
			xor edx, edx
			call apm4.emit_set_uconfig_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.GE_USER_VGPR_EN
			xor edx, edx
			call apm4.emit_set_uconfig_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.GE_CNTL
			mov edx, (256 << ag3d.GE_CNTL_VERT_GRP_SIZE_SHIFT) | 128
			call apm4.emit_set_uconfig_reg1
			test rax, rax
			jz .fail_rb

			// Mesa GFX10.3 preamble SH registers (SPI request control + user accumulators)
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_REQ_CTRL_PS
			mov edx, ag3d.SPI_SHADER_REQ_CTRL_PS_SOFT_GROUPING_EN_MASK | (3 << ag3d.SPI_SHADER_REQ_CTRL_PS_NUMBER_OF_REQUESTS_PER_CU_SHIFT)
			mov ecx, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_REQ_CTRL_VS
			xor edx, edx
			mov ecx, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_reg1
			test rax, rax
			jz .fail_rb
			xor eax, eax
			mov [rsp + frame.ud + 0], rax
			mov [rsp + frame.ud + 8], rax
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_USER_ACCUM_PS_0
			lea rdx, [rsp + frame.ud]
			mov ecx, 4
			mov r8d, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_regs
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_USER_ACCUM_VS_0
			lea rdx, [rsp + frame.ud]
			mov ecx, 4
			mov r8d, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_regs
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.DB_DFSM_CONTROL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.DB_RMI_L2_CACHE_CONTROL
			mov edx, 0x00150055
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.CB_RMI_GL2_CACHE_CONTROL
			mov edx, 0x00555555
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SC_NGG_MODE_CNTL
			mov edx, 512
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.VGT_VERTEX_REUSE_BLOCK_CNTL
			mov edx, 14
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.VGT_OUT_DEALLOC_CNTL
			mov edx, 16
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.VGT_ESGS_RING_ITEMSIZE
			mov edx, 1
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SC_EDGERULE
			mov edx, 0xaa99aaaa
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SC_CONSERVATIVE_RASTERIZATION_CNTL
			mov edx, 0x00100000
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SU_SMALL_PRIM_FILTER_CNTL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_CL_NANINF_CNTL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_CL_VRS_CNTL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SC_BINNER_CNTL_1
			mov edx, 63 | (1023 << ag3d.PA_SC_BINNER_CNTL_1_MAX_PRIM_PER_BATCH_SHIFT)
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SX_PS_DOWNCONVERT_CONTROL
			mov edx, 0xff
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.VGT_SHADER_STAGES_EN
			mov edx, ag3d.VGT_SHADER_STAGES_EN_VS_W32_EN_MASK | (2 << ag3d.VGT_SHADER_STAGES_EN_MAX_PRIMGRP_IN_WAVE_SHIFT)
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.VGT_GS_MODE
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.VGT_PRIMITIVEID_EN
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.VGT_REUSE_OFF
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.VGT_DRAW_PAYLOAD_CNTL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			// Disable PBB binning (exact Mesa GFX10 disabled state: mode=3, 128x128, fpovs=63, opt=1, dis_sop=1, flush=1)
			mov rdi, rbx
			mov esi, ag3d.PA_SC_BINNER_CNTL_0
			mov edx, 3 | (2 << ag3d.PA_SC_BINNER_CNTL_0_BIN_SIZE_X_EXTEND_SHIFT) | (2 << ag3d.PA_SC_BINNER_CNTL_0_BIN_SIZE_Y_EXTEND_SHIFT) | ag3d.PA_SC_BINNER_CNTL_0_DISABLE_START_OF_PRIM_MASK | (63 << ag3d.PA_SC_BINNER_CNTL_0_FPOVS_PER_BATCH_SHIFT) | ag3d.PA_SC_BINNER_CNTL_0_OPTIMAL_BIN_SELECTION_MASK | ag3d.PA_SC_BINNER_CNTL_0_FLUSH_ON_BINNING_TRANSITION_MASK
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.VGT_GS_OUT_PRIM_TYPE
			mov edx, 2                  // TRISTRIP
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.PA_SC_SHADER_CONTROL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.PA_SC_MODE_CNTL_0
			mov edx, ag3d.PA_SC_MODE_CNTL_0_VPORT_SCISSOR_ENABLE_MASK
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.PA_SC_MODE_CNTL_1
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.PA_SC_AA_CONFIG
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.PA_SC_AA_MASK_X0Y0_X1Y0
			mov edx, 0xffffffff
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.PA_SC_AA_MASK_X0Y1_X1Y1
			mov edx, 0xffffffff
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			// 3. Scissors (screen, window, generic, viewport0)
			// br = (height << 16) | width
			mov eax, [r12 + AmdGfxDrawDesc.height]
			shl eax, 16
			or eax, [r12 + AmdGfxDrawDesc.width]
			mov [rsp + frame.ud + 0], eax

			mov rdi, rbx
			mov esi, ag3d.PA_SC_SCREEN_SCISSOR_TL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SC_SCREEN_SCISSOR_BR
			mov edx, [rsp + frame.ud + 0]
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.PA_SC_WINDOW_SCISSOR_TL
			mov edx, 0x80000000
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SC_WINDOW_SCISSOR_BR
			mov edx, [rsp + frame.ud + 0]
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.PA_SC_GENERIC_SCISSOR_TL
			mov edx, 0x80000000
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SC_GENERIC_SCISSOR_BR
			mov edx, [rsp + frame.ud + 0]
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.PA_SC_VPORT_SCISSOR_0_TL
			mov edx, 0x80000000
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SC_VPORT_SCISSOR_0_BR
			mov edx, [rsp + frame.ud + 0]
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.PA_SC_WINDOW_OFFSET
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SU_HARDWARE_SCREEN_OFFSET
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SC_CLIPRECT_RULE
			mov edx, 0xffff
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			// 4. Viewport scale/offset (Y-down: xscale=w/2, xoff=w/2, yscale=-h/2, yoff=h/2, z=[0,1])
			mov eax, [r12 + AmdGfxDrawDesc.width]
			cvtsi2ss xmm0, eax
			mulss xmm0, [rel agfx_f_half]
			movd edx, xmm0
			mov [rsp + frame.ud + 4], edx
			mov rdi, rbx
			mov esi, ag3d.PA_CL_VPORT_XSCALE
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_CL_VPORT_XOFFSET
			mov edx, [rsp + frame.ud + 4]
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov eax, [r12 + AmdGfxDrawDesc.height]
			cvtsi2ss xmm0, eax
			mulss xmm0, [rel agfx_f_half]
			movd edx, xmm0
			mov [rsp + frame.ud + 4], edx
			xor edx, 0x80000000         // -height / 2.0f
			mov rdi, rbx
			mov esi, ag3d.PA_CL_VPORT_YSCALE
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_CL_VPORT_YOFFSET
			mov edx, [rsp + frame.ud + 4]
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.PA_CL_VPORT_ZSCALE
			mov edx, 0x3f800000         // 1.0f
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_CL_VPORT_ZOFFSET
			xor edx, edx                // 0.0f
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SC_VPORT_ZMIN_0
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SC_VPORT_ZMAX_0
			mov edx, 0x3f800000
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			// Clip / VTE / Guardband / Setup / Culling
			mov rdi, rbx
			mov esi, ag3d.PA_CL_CLIP_CNTL
			mov edx, ag3d.PA_CL_CLIP_CNTL_DX_CLIP_SPACE_DEF_MASK | ag3d.PA_CL_CLIP_CNTL_DX_LINEAR_ATTR_CLIP_ENA_MASK
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_CL_VTE_CNTL
			mov edx, 0x43f              // X/Y/Z scale+offset ena | VTX_W0_FMT
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_CL_VS_OUT_CNTL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_CL_GB_VERT_CLIP_ADJ
			mov edx, 0x3f800000
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_CL_GB_VERT_DISC_ADJ
			mov edx, 0x3f800000
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_CL_GB_HORZ_CLIP_ADJ
			mov edx, 0x3f800000
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_CL_GB_HORZ_DISC_ADJ
			mov edx, 0x3f800000
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.PA_SU_VTX_CNTL
			mov edx, 5                  // PIX_CENTER=1 (half-pixel center) | ROUND_MODE=2
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			// PA_SU_SC_MODE_CNTL: VTX_WINDOW_OFFSET_ENABLE + optional cull_mode
			mov edx, ag3d.PA_SU_SC_MODE_CNTL_VTX_WINDOW_OFFSET_ENABLE_MASK
			mov eax, [r12 + AmdGfxDrawDesc.cull_mode]
			cmp eax, 1
			jne .chk_cull_f
			or edx, ag3d.PA_SU_SC_MODE_CNTL_CULL_BACK_MASK
			jmp .set_sc_mode
		.chk_cull_f:
			cmp eax, 2
			jne .set_sc_mode
			or edx, ag3d.PA_SU_SC_MODE_CNTL_CULL_FRONT_MASK
		.set_sc_mode:
			mov rdi, rbx
			mov esi, ag3d.PA_SU_SC_MODE_CNTL
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			// 5. Vertex Shader (Wave32) SH registers + User Data s0..s5
			mov rax, [r12 + AmdGfxDrawDesc.vs_gpu_va]
			shr rax, 8
			mov [rsp + frame.ud + 0], eax
			shr rax, 32
			and eax, 0xff
			mov [rsp + frame.ud + 4], eax
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_PGM_LO_VS
			lea rdx, [rsp + frame.ud]
			mov ecx, 2
			mov r8d, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_regs
			test rax, rax
			jz .fail_rb

			// SPI_SHADER_PGM_RSRC1_VS & RSRC2_VS (VGPR_COMP_CNT=3 exposes hardware v3=instance_id!)
			mov eax, [r12 + AmdGfxDrawDesc.vs_vgprs]
			add eax, 7
			shr eax, 3
			sub eax, 1
			and eax, 0x3f
			or eax, (0xc0 << ag3d.SPI_SHADER_PGM_RSRC1_VS_FLOAT_MODE_SHIFT) | (3 << ag3d.SPI_SHADER_PGM_RSRC1_VS_VGPR_COMP_CNT_SHIFT) | ag3d.SPI_SHADER_PGM_RSRC1_VS_MEM_ORDERED_MASK | ag3d.SPI_SHADER_PGM_RSRC1_VS_FWD_PROGRESS_MASK
			mov [rsp + frame.ud + 0], eax
			mov dword [rsp + frame.ud + 4], 16 << ag3d.SPI_SHADER_PGM_RSRC2_VS_USER_SGPR_SHIFT
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_PGM_RSRC1_VS
			lea rdx, [rsp + frame.ud]
			mov ecx, 2
			mov r8d, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_regs
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_PGM_RSRC3_VS
			mov edx, 0x003fffff         // WAVE_LIMIT=0x3f | CU_EN=0xffff (0 hangs SPI!)
			mov ecx, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_PGM_RSRC4_VS
			mov edx, 0x0000ffff
			mov ecx, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_LATE_ALLOC_VS
			xor edx, edx
			mov ecx, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.GE_PC_ALLOC
			xor edx, edx
			call apm4.emit_set_uconfig_reg1
			test rax, rax
			jz .fail_rb

			// VS USER_DATA 0..15:
			//   s[0:1]=vb_va, s2=vb_stride, s3=0, s[4:5]=vs_unif_va, s[6:7]=tex_tbl_va,
			//   s[8:9]=buf0 (default vs_unif_va), s[10:15]=buf1..3 (0; override via emit_bind_vs_buf)
			mov rax, [r12 + AmdGfxDrawDesc.vb_gpu_va]
			mov [rsp + frame.ud + 0], eax
			shr rax, 32
			mov [rsp + frame.ud + 4], eax
			mov eax, [r12 + AmdGfxDrawDesc.vb_stride]
			mov [rsp + frame.ud + 8], eax
			mov dword [rsp + frame.ud + 12], 0
			mov rax, [r12 + AmdGfxDrawDesc.vs_unif_gpu_va]
			mov [rsp + frame.ud + 16], eax
			mov [rsp + frame.ud + 32], eax
			shr rax, 32
			mov [rsp + frame.ud + 20], eax
			mov [rsp + frame.ud + 36], eax
			mov rax, [r12 + AmdGfxDrawDesc.fs_tex_table_gpu_va]
			mov [rsp + frame.ud + 24], eax
			shr rax, 32
			mov [rsp + frame.ud + 28], eax
			mov dword [rsp + frame.ud + 40], 0
			mov dword [rsp + frame.ud + 44], 0
			mov dword [rsp + frame.ud + 48], 0
			mov dword [rsp + frame.ud + 52], 0
			mov dword [rsp + frame.ud + 56], 0
			mov dword [rsp + frame.ud + 60], 0
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_USER_DATA_VS_0
			lea rdx, [rsp + frame.ud]
			mov ecx, 16
			mov r8d, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_regs
			test rax, rax
			jz .fail_rb

			// SPI_VS_OUT_CONFIG & SPI_SHADER_POS_FORMAT
			mov edx, [r12 + AmdGfxDrawDesc.vs_num_params]
			sub edx, 1
			shl edx, ag3d.SPI_VS_OUT_CONFIG_VS_EXPORT_COUNT_SHIFT
			mov rdi, rbx
			mov esi, ag3d.SPI_VS_OUT_CONFIG
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_POS_FORMAT
			mov edx, ag3d.SPI_SHADER_4COMP
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			// 6. Fragment Shader (Wave32) SH registers + User Data s4..s5 + Interpolators
			mov rax, [r12 + AmdGfxDrawDesc.fs_gpu_va]
			shr rax, 8
			mov [rsp + frame.ud + 0], eax
			shr rax, 32
			and eax, 0xff
			mov [rsp + frame.ud + 4], eax
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_PGM_LO_PS
			lea rdx, [rsp + frame.ud]
			mov ecx, 2
			mov r8d, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_regs
			test rax, rax
			jz .fail_rb

			mov eax, [r12 + AmdGfxDrawDesc.fs_vgprs]
			add eax, 7
			shr eax, 3
			sub eax, 1
			and eax, 0x3f
			or eax, (0xc0 << ag3d.SPI_SHADER_PGM_RSRC1_PS_FLOAT_MODE_SHIFT) | ag3d.SPI_SHADER_PGM_RSRC1_PS_MEM_ORDERED_MASK | ag3d.SPI_SHADER_PGM_RSRC1_PS_FWD_PROGRESS_MASK
			mov [rsp + frame.ud + 0], eax
			mov eax, 6 << ag3d.SPI_SHADER_PGM_RSRC2_PS_USER_SGPR_SHIFT
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_PS_MULTI_BUF
			jz .ps_usgpr_ok
			mov eax, 12 << ag3d.SPI_SHADER_PGM_RSRC2_PS_USER_SGPR_SHIFT
		.ps_usgpr_ok:
			mov [rsp + frame.ud + 4], eax
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_PGM_RSRC1_PS
			lea rdx, [rsp + frame.ud]
			mov ecx, 2
			mov r8d, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_regs
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_PGM_RSRC3_PS
			mov edx, 0x003fffff         // WAVE_LIMIT=0x3f | CU_EN=0xffff
			mov ecx, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_PGM_RSRC4_PS
			mov edx, 0x0000ffff
			mov ecx, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_reg1
			test rax, rax
			jz .fail_rb

			// PS USER_DATA 0..5 (or 0..11 when AMD_GFX_DRAW_PS_MULTI_BUF):
			//   s[0:1]=fs_tex_table_va, s[2:3]=buf0 (0; bind via emit_bind_fs_buf),
			//   s[4:5]=fs_unif_va, s[6:11]=buf1..3 (0 when multi-buf)
			mov rax, [r12 + AmdGfxDrawDesc.fs_tex_table_gpu_va]
			mov [rsp + frame.ud + 0], eax
			shr rax, 32
			mov [rsp + frame.ud + 4], eax
			mov dword [rsp + frame.ud + 8], 0
			mov dword [rsp + frame.ud + 12], 0
			mov rax, [r12 + AmdGfxDrawDesc.fs_unif_gpu_va]
			mov [rsp + frame.ud + 16], eax
			shr rax, 32
			mov [rsp + frame.ud + 20], eax
			mov ecx, 6
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_PS_MULTI_BUF
			jz .ps_ud_emit
			mov dword [rsp + frame.ud + 24], 0
			mov dword [rsp + frame.ud + 28], 0
			mov dword [rsp + frame.ud + 32], 0
			mov dword [rsp + frame.ud + 36], 0
			mov dword [rsp + frame.ud + 40], 0
			mov dword [rsp + frame.ud + 44], 0
			mov ecx, 12
		.ps_ud_emit:
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_USER_DATA_PS_0
			lea rdx, [rsp + frame.ud]
			mov r8d, apm4r.PM4_SHADER_TYPE_GFX
			call apm4.emit_set_sh_regs
			test rax, rax
			jz .fail_rb

			// Interpolators: PERSP_CENTER_ENA in v0/v1, PS_W32_EN, NUM_INTERP = vs_num_params
			mov rdi, rbx
			mov esi, ag3d.SPI_PS_INPUT_ENA
			mov edx, ag3d.SPI_PS_INPUT_ENA_PERSP_CENTER_ENA_MASK
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SPI_PS_INPUT_ADDR
			mov edx, ag3d.SPI_PS_INPUT_ENA_PERSP_CENTER_ENA_MASK
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov edx, [r12 + AmdGfxDrawDesc.vs_num_params]
			or edx, ag3d.SPI_PS_IN_CONTROL_PS_W32_EN_MASK
			mov rdi, rbx
			mov esi, ag3d.SPI_PS_IN_CONTROL
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SPI_BARYC_CNTL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SPI_PS_INPUT_CNTL_0
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SPI_PS_INPUT_CNTL_1
			mov edx, 1
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SPI_PS_INPUT_CNTL_2
			mov edx, 2
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			// PS color export format:
			//   RGBA8/BGRA8/RGBA16F: SPI_SHADER_FP16_ABGR (4)
			//   R32_UINT (3):        SPI_SHADER_32_R (1)
			//   R32F (4):            SPI_SHADER_32_ABGR (9, matches mrt rgba32f en=0xf with CB_TARGET_MASK=0x1)
			//   COLOR_NONE (depth):  0 (disabled)
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_COL_FORMAT
			mov edx, ag3d.SPI_SHADER_FP16_ABGR
			mov eax, [r12 + AmdGfxDrawDesc.color_swap]
			cmp eax, 3
			je .col_fmt_32r
			cmp eax, AMD_GFX_COLOR_R32F
			je .col_fmt_32abgr
			jmp .chk_col_fmt_none
		.col_fmt_32r:
			mov edx, ag3d.SPI_SHADER_32_R
			jmp .set_col_fmt
		.col_fmt_32abgr:
			mov edx, ag3d.SPI_SHADER_32_ABGR
			jmp .set_col_fmt
		.chk_col_fmt_none:
			cmp eax, 0xffffffff
			jne .set_col_fmt
			xor edx, edx
		.set_col_fmt:
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SPI_SHADER_Z_FORMAT
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			// 7. Color Target MRT0 (linear RGBA8/BGRA8/RGBA16F/R32_UINT, or disabled for depth-only)
			cmp dword [r12 + AmdGfxDrawDesc.color_swap], 0xffffffff
			jne .cb_mrt0_enabled
			mov rdi, rbx
			mov esi, ag3d.CB_TARGET_MASK
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.CB_SHADER_MASK
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.CB_COLOR_CONTROL
			mov edx, ag3d.CB_DISABLE << ag3d.CB_COLOR_CONTROL_MODE_SHIFT
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.CB_BLEND0_CONTROL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SX_PS_DOWNCONVERT
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SX_BLEND_OPT_EPSILON
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SX_BLEND_OPT_CONTROL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.CB_COLOR0_INFO
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			jmp .after_cb_mrt0

		.cb_mrt0_enabled:
			mov edx, 0xf
			mov eax, [r12 + AmdGfxDrawDesc.color_swap]
			cmp eax, 3
			je .cb_tmask_r
			cmp eax, AMD_GFX_COLOR_R32F
			jne .set_cb_tmask
		.cb_tmask_r:
			mov edx, 0x1
		.set_cb_tmask:
			mov rdi, rbx
			mov esi, ag3d.CB_TARGET_MASK
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov edx, 0xf
			mov eax, [r12 + AmdGfxDrawDesc.color_swap]
			cmp eax, 3
			je .cb_smask_r
			cmp eax, AMD_GFX_COLOR_R32F
			jne .set_cb_smask
		.cb_smask_r:
			mov edx, 0x1
		.set_cb_smask:
			mov rdi, rbx
			mov esi, ag3d.CB_SHADER_MASK
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.CB_COLOR_CONTROL
			mov edx, (ag3d.CB_NORMAL << ag3d.CB_COLOR_CONTROL_MODE_SHIFT) | (ag3d.ROP3_COPY << ag3d.CB_COLOR_CONTROL_ROP3_SHIFT)
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.CB_BLEND0_CONTROL
			xor edx, edx
			cmp dword [r12 + AmdGfxDrawDesc.color_swap], 3
			je .set_blend0
			mov eax, [r12 + AmdGfxDrawDesc.draw_flags]
			test eax, AMD_GFX_DRAW_BLEND_ALPHA
			jz .chk_premul_blend
			mov edx, 0x65010504         // ENABLE | SEP_ALPHA | SRC=SRC_ALPHA(4) | DST=1-SA(5) | ADD (A: ONE/1-SA)
			jmp .set_blend0
		.chk_premul_blend:
			test eax, AMD_GFX_DRAW_BLEND_PREMUL
			jz .chk_add_blend
			mov edx, 0x65010501         // ENABLE | SEP_ALPHA | SRC=ONE(1) | DST=1-SA(5) | ADD
			jmp .set_blend0
		.chk_add_blend:
			test eax, AMD_GFX_DRAW_BLEND_ADDITIVE
			jz .set_blend0
			mov edx, 0x61010101         // ENABLE | SEP_ALPHA | SRC=ONE(1) | DST=ONE(1) | ADD
		.set_blend0:
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			// RB+ downconvert + blend-opt state:
			//   RGBA8/BGRA8 (color_swap 0..1): SX_RT_EXPORT_8_8_8_8 (5), epsilon 8BIT (7)
			//   RGBA16F/R32_UINT (2..3):       SX_RT_EXPORT_NO_OPT  (0), epsilon 0
			mov rdi, rbx
			mov esi, ag3d.SX_PS_DOWNCONVERT
			mov edx, 5                  // V_028754_SX_RT_EXPORT_8_8_8_8
			cmp dword [r12 + AmdGfxDrawDesc.color_swap], 2
			jb .set_sx_down
			xor edx, edx
		.set_sx_down:
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SX_BLEND_OPT_EPSILON
			mov edx, 7                  // V_028758_8BIT_FORMAT
			cmp dword [r12 + AmdGfxDrawDesc.color_swap], 2
			jb .set_sx_eps
			xor edx, edx
		.set_sx_eps:
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SX_BLEND_OPT_CONTROL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.SX_MRT0_BLEND_OPT
			mov edx, 0x06000600         // OPT_COMB_BLEND_DISABLED (color & alpha)
			cmp dword [r12 + AmdGfxDrawDesc.color_swap], 3
			je .set_mrt_opt
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_BLEND_ALPHA | AMD_GFX_DRAW_BLEND_PREMUL | AMD_GFX_DRAW_BLEND_ADDITIVE
			jz .set_mrt_opt
			mov edx, 0x01770177         // PRESERVE_NONE_IGNORE_NONE + OPT_COMB_ADD (safe for ALPHA, PREMUL & ADDITIVE)
		.set_mrt_opt:
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			mov rax, [r12 + AmdGfxDrawDesc.color_gpu_va]
			shr rax, 8
			mov edx, eax
			mov rdi, rbx
			mov esi, ag3d.CB_COLOR0_BASE
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rax, [r12 + AmdGfxDrawDesc.color_gpu_va]
			shr rax, 40
			and eax, 0xff
			mov edx, eax
			mov rdi, rbx
			mov esi, ag3d.CB_COLOR0_BASE_EXT
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.CB_COLOR0_VIEW
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.CB_COLOR0_ATTRIB
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			// CB_COLOR0_INFO:
			//   color_swap 0..1: COLOR_8_8_8_8 | NUMBER_UNORM | BLEND_CLAMP | SIMPLE_FLOAT | COMP_SWAP
			//   color_swap 2:    COLOR_16_16_16_16 | NUMBER_FLOAT(7) | SIMPLE_FLOAT | ROUND_MODE (unclamped HDR!)
			//   color_swap 3:    COLOR_32 | NUMBER_UINT(4) | BLEND_BYPASS (R32_UINT ID/picking buffer!)
			//   color_swap 4:    COLOR_32 | NUMBER_FLOAT(7) | SIMPLE_FLOAT | ROUND_MODE (R32F linear shadow/depth!)
			mov eax, [r12 + AmdGfxDrawDesc.color_swap]
			cmp eax, 2
			je .cb_info_f16
			cmp eax, 3
			je .cb_info_r32u
			cmp eax, AMD_GFX_COLOR_R32F
			je .cb_info_r32f
			mov edx, (ag3d.COLOR_8_8_8_8 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | ag3d.CB_COLOR0_INFO_BLEND_CLAMP_MASK | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK
			shl eax, ag3d.CB_COLOR0_INFO_COMP_SWAP_SHIFT
			or edx, eax
			jmp .set_cb_info
		.cb_info_f16:
			mov edx, (ag3d.COLOR_16_16_16_16 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | (7 << ag3d.CB_COLOR0_INFO_NUMBER_TYPE_SHIFT) | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK | ag3d.CB_COLOR0_INFO_ROUND_MODE_MASK
			jmp .set_cb_info
		.cb_info_r32u:
			mov edx, (ag3d.COLOR_32 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | (4 << ag3d.CB_COLOR0_INFO_NUMBER_TYPE_SHIFT) | ag3d.CB_COLOR0_INFO_BLEND_BYPASS_MASK
			jmp .set_cb_info
		.cb_info_r32f:
			mov edx, (ag3d.COLOR_32 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | (7 << ag3d.CB_COLOR0_INFO_NUMBER_TYPE_SHIFT) | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK | ag3d.CB_COLOR0_INFO_ROUND_MODE_MASK
		.set_cb_info:
			mov rdi, rbx
			mov esi, ag3d.CB_COLOR0_INFO
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			// CB_COLOR0_ATTRIB2: MIP0_WIDTH(w-1) | MIP0_HEIGHT(h-1)
			mov eax, [r12 + AmdGfxDrawDesc.width]
			sub eax, 1
			shl eax, ag3d.CB_COLOR0_ATTRIB2_MIP0_WIDTH_SHIFT
			mov edx, [r12 + AmdGfxDrawDesc.height]
			sub edx, 1
			or edx, eax
			mov rdi, rbx
			mov esi, ag3d.CB_COLOR0_ATTRIB2
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			// CB_COLOR0_ATTRIB3: MIP0_DEPTH(1) | SW_LINEAR(0) | RESOURCE_2D(1) | RESOURCE_LEVEL(1)
			mov rdi, rbx
			mov esi, ag3d.CB_COLOR0_ATTRIB3
			mov edx, 1 | (apm4r.RADEON_RESOURCE_2D << ag3d.CB_COLOR0_ATTRIB3_RESOURCE_TYPE_SHIFT) | (1 << ag3d.CB_COLOR0_ATTRIB3_RESOURCE_LEVEL_SHIFT)
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.CB_COLOR0_DCC_CONTROL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

		.after_cb_mrt0:
			// 8. Optional Hardware Depth Buffer (DB Z32_FLOAT, SW_64KB_Z)
			mov rdi, rbx
			mov esi, ag3d.DB_RENDER_CONTROL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.DB_RENDER_OVERRIDE
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.DB_RENDER_OVERRIDE2
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.DB_EQAA
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.DB_ALPHA_TO_MASK
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.DB_SHADER_CONTROL
			mov edx, ag3d.EARLY_Z_THEN_LATE_Z << ag3d.DB_SHADER_CONTROL_Z_ORDER_SHIFT
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_KILL_ENABLE
			jz .set_db_sh_ctl
			or edx, ag3d.DB_SHADER_CONTROL_KILL_ENABLE_MASK
		.set_db_sh_ctl:
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.DB_STENCIL_INFO
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

			cmp qword [r12 + AmdGfxDrawDesc.depth_gpu_va], 0
			je .depth_off

			mov rdi, rbx
			mov esi, ag3d.DB_DEPTH_CONTROL
			mov edx, ag3d.DB_DEPTH_CONTROL_Z_ENABLE_MASK | ag3d.DB_DEPTH_CONTROL_Z_WRITE_ENABLE_MASK | (ag3d.FRAG_LESS << ag3d.DB_DEPTH_CONTROL_ZFUNC_SHIFT)
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_REVZ
			jz .chk_db_nowr
			mov edx, ag3d.DB_DEPTH_CONTROL_Z_ENABLE_MASK | ag3d.DB_DEPTH_CONTROL_Z_WRITE_ENABLE_MASK | (ag3d.FRAG_GREATER << ag3d.DB_DEPTH_CONTROL_ZFUNC_SHIFT)
		.chk_db_nowr:
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_DEPTH_NO_WRITE
			jz .set_db_ctl
			and edx, ~ag3d.DB_DEPTH_CONTROL_Z_WRITE_ENABLE_MASK
		.set_db_ctl:
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.DB_RESERVED_REG_2
			mov edx, 1 << ag3d.DB_RESERVED_REG_2_RESOURCE_LEVEL_SHIFT
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.DB_Z_INFO
			mov edx, ag3d.Z_32_FLOAT | (apm4r.ADDR_SW_64KB_Z_X << ag3d.DB_Z_INFO_SW_MODE_SHIFT) | ag3d.DB_Z_INFO_ZRANGE_PRECISION_MASK
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rax, [r12 + AmdGfxDrawDesc.depth_gpu_va]
			shr rax, 8
			mov edx, eax
			mov rdi, rbx
			mov esi, ag3d.DB_Z_READ_BASE
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rax, [r12 + AmdGfxDrawDesc.depth_gpu_va]
			shr rax, 8
			mov edx, eax
			mov rdi, rbx
			mov esi, ag3d.DB_Z_WRITE_BASE
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rax, [r12 + AmdGfxDrawDesc.depth_gpu_va]
			shr rax, 40
			and eax, 0xff
			mov edx, eax
			mov rdi, rbx
			mov esi, ag3d.DB_Z_READ_BASE_HI
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rax, [r12 + AmdGfxDrawDesc.depth_gpu_va]
			shr rax, 40
			and eax, 0xff
			mov edx, eax
			mov rdi, rbx
			mov esi, ag3d.DB_Z_WRITE_BASE_HI
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov eax, [r12 + AmdGfxDrawDesc.height]
			sub eax, 1
			shl eax, ag3d.DB_DEPTH_SIZE_XY_Y_MAX_SHIFT
			mov edx, [r12 + AmdGfxDrawDesc.width]
			sub edx, 1
			or edx, eax
			mov rdi, rbx
			mov esi, ag3d.DB_DEPTH_SIZE_XY
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.DB_DEPTH_VIEW
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.DB_HTILE_SURFACE
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			jmp .do_draw

		.depth_off:
			mov rdi, rbx
			mov esi, ag3d.DB_DEPTH_CONTROL
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb
			mov rdi, rbx
			mov esi, ag3d.DB_Z_INFO
			xor edx, edx
			call apm4.emit_set_context_reg1
			test rax, rax
			jz .fail_rb

		.do_draw:
			// 9. VGT_PRIMITIVE_TYPE = TRILIST (PKT3_SET_UCONFIG_REG_INDEX idx=1) + DRAW_INDEX_AUTO or DRAW_INDEX_2
			mov rdi, rbx
			mov esi, ag3d.VGT_PRIMITIVE_TYPE
			mov edx, apm4r.DI_PT_TRILIST
			mov ecx, 1
			call apm4.emit_set_uconfig_reg_idx1
			test rax, rax
			jz .fail_rb

			// If AMD_GFX_DRAW_STATE_ONLY: emit PKT3_NUM_INSTANCES(1) + optional PKT3_INDEX_TYPE and return!
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_STATE_ONLY
			jz .emit_actual_draw
			mov r9, [rbx + apm4.AmdPm4Stream.dwords]
			lea r10, [r9 + 4]
			cmp r10, [rbx + apm4.AmdPm4Stream.cap]
			ja .fail_rb
			mov r11, [rbx + apm4.AmdPm4Stream.base]
			lea r11, [r11 + r9 * 4]
			mov dword [r11 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_NUM_INSTANCES << apm4r.PM4_OPCODE_SHIFT)
			mov dword [r11 + 4], 1
			add r9, 2
			mov ecx, [r12 + AmdGfxDrawDesc.idx_type]
			test ecx, ecx
			jz .so_done
			sub ecx, 1
			mov dword [r11 + 8], (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_INDEX_TYPE << apm4r.PM4_OPCODE_SHIFT)
			mov [r11 + 12], ecx
			add r9, 2
		.so_done:
			mov [rbx + apm4.AmdPm4Stream.dwords], r9
			jmp .ok_done

		.emit_actual_draw:
			mov ecx, [r12 + AmdGfxDrawDesc.idx_type]
			test ecx, ecx
			jnz .draw_indexed
			mov rdi, rbx
			mov esi, [r12 + AmdGfxDrawDesc.vertex_count]
			mov edx, 1
			call apm4.emit_draw_auto
			test rax, rax
			jz .fail_rb
			jmp .post_draw

		.draw_indexed:
			sub ecx, 1                  // 1->VGT_INDEX_16(0), 2->VGT_INDEX_32(1)
			mov rdi, rbx
			mov rsi, [r12 + AmdGfxDrawDesc.idx_gpu_va]
			mov edx, [r12 + AmdGfxDrawDesc.vertex_count]
			mov r8d, 1
			call apm4.emit_draw_index2
			test rax, rax
			jz .fail_rb

		.post_draw:
			test dword [r12 + AmdGfxDrawDesc.draw_flags], AMD_GFX_DRAW_NO_FLUSH
			jnz .ok_done

			// 10. Drain PS -> flush & invalidate CB/DB -> EOP GL2 writeback so rendered pixels are host-visible
			mov rdi, rbx
			mov esi, ag10r.PS_PARTIAL_FLUSH
			mov edx, apm4r.EVENT_INDEX_PARTIAL_FLUSH
			xor ecx, ecx                // apm4r.PM4_SHADER_TYPE_GFX = 0
			call apm4.emit_event_write
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag10r.CACHE_FLUSH_AND_INV_TS_EVENT
			xor edx, edx                // EOP_DATA_SEL_DISCARD | EOP_DST_SEL_MEM = 0
			xor ecx, ecx
			xor r8d, r8d
			mov r9d, apm4r.RELEASE_MEM_GL2_WB | apm4r.RELEASE_MEM_GL2_INV
			call apm4.emit_release_mem
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
			xor edx, edx                // apm4r.PM4_SHADER_TYPE_GFX = 0
			call apm4.emit_acquire_mem
			test rax, rax
			jz .fail_rb

		.ok_done:
			mov eax, 1
			jmp .done

		.fail_rb:
			mov [rbx + apm4.AmdPm4Stream.dwords], r13
		.fail_no_rb:
			xor eax, eax
		.done:
		end
		ret

		// emit_draw_fast(rdi=AmdPm4Stream*, rsi=vs_unif_va_or_0, rdx=fs_unif_va_or_0, ecx=count, r8=idx_va_or_0) -> rax=1/0
		// Ultra-low-overhead state-preserving draw (inline leaf, zero calls!):
		//   - Optional 4-dw SET_SH_REG(SPI_SHADER_USER_DATA_VS_4..5) when rsi != 0
		//   - Optional 4-dw SET_SH_REG(SPI_SHADER_USER_DATA_PS_4..5) when rdx != 0
		//   - 6-dw PKT3_DRAW_INDEX_2 (when r8 != 0) or 3-dw PKT3_DRAW_INDEX_AUTO (when r8 == 0)
		// Typical indexed multi-object draw (unique VS MVP): ONLY 10 dwords (40 bytes) in ~4 ns CPU!
	emit_draw_fast:
		test rdi, rdi
		jz .fail
		test ecx, ecx
		jz .fail
		mov r9, [rdi + apm4.AmdPm4Stream.dwords]
		mov r10, [rdi + apm4.AmdPm4Stream.base]
		test r10, r10
		jz .fail
		// Worst-case size = 4 + 4 + 6 = 14 dwords; check space up front for atomic guarantee
		lea r11, [r9 + 14]
		cmp r11, [rdi + apm4.AmdPm4Stream.cap]
		ja .fail
		lea r10, [r10 + r9 * 4]

		// Optional VS uniform pointer (SPI_SHADER_USER_DATA_VS_4..5)
		test rsi, rsi
		jz .chk_ps
		mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
		mov dword [r10 + 4], ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 16) - apm4r.SI_SH_REG_OFFSET) >> 2
		mov [r10 + 8], esi
		mov rax, rsi
		shr rax, 32
		mov [r10 + 12], eax
		add r10, 16
		add r9, 4

	.chk_ps:
		// Optional PS uniform pointer (SPI_SHADER_USER_DATA_PS_4..5)
		test rdx, rdx
		jz .do_draw
		mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
		mov dword [r10 + 4], (ag3d.SPI_SHADER_USER_DATA_PS_4 - apm4r.SI_SH_REG_OFFSET) >> 2
		mov [r10 + 8], edx
		mov rax, rdx
		shr rax, 32
		mov [r10 + 12], eax
		add r10, 16
		add r9, 4

	.do_draw:
		test r8, r8
		jz .draw_auto
		mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (4 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_2 << apm4r.PM4_OPCODE_SHIFT)
		mov [r10 + 4], ecx
		mov [r10 + 8], r8d
		mov rax, r8
		shr rax, 32
		mov [r10 + 12], eax
		mov [r10 + 16], ecx
		mov dword [r10 + 20], apm4r.DI_SRC_SEL_DMA
		add r9, 6
		mov [rdi + apm4.AmdPm4Stream.dwords], r9
		mov eax, 1
		ret

	.draw_auto:
		mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_AUTO << apm4r.PM4_OPCODE_SHIFT)
		mov [r10 + 4], ecx
		mov dword [r10 + 8], apm4r.DI_SRC_SEL_AUTO_INDEX
		add r9, 3
		mov [rdi + apm4.AmdPm4Stream.dwords], r9
		mov eax, 1
		ret
	.fail:
		xor eax, eax
		ret

		// emit_timestamp(rdi=AmdPm4Stream*, rsi=ts_gpu_va_8b_aligned) -> rax=1/0
		// Writes 64-bit GPU hardware timestamp (BOTTOM_OF_PIPE_TS) to ts_gpu_va.
	emit_timestamp:
		frame align 16
			test rdi, rdi
			jz .fail
			test rsi, rsi
			jz .fail
			mov rcx, rsi
			mov esi, ag10r.BOTTOM_OF_PIPE_TS
			mov edx, apm4r.EOP_DATA_SEL_TIMESTAMP | apm4r.EOP_DST_SEL_MEM
			xor r8d, r8d
			mov r9d, apm4r.RELEASE_MEM_GL2_WB | apm4r.RELEASE_MEM_GL2_INV
			call apm4.emit_release_mem
			jmp .done
		.fail:
			xor eax, eax
		.done:
		end
		ret

		// emit_end_pass(rdi=AmdPm4Stream*, rsi=opt_ts_gpu_va_or_0) -> rax=1/0
		// Drains PS, flushes CB/DB + GL2 writeback/invalidate, and optionally writes EOP GPU timestamp.
	emit_end_pass:
		frame save rbx, r12, r13, align 16
			test rdi, rdi
			jz .fail_no_rb
			mov rbx, rdi
			mov r12, rsi
			mov r13, [rbx + apm4.AmdPm4Stream.dwords]

			mov rdi, rbx
			mov esi, ag10r.PS_PARTIAL_FLUSH
			mov edx, apm4r.EVENT_INDEX_PARTIAL_FLUSH
			xor ecx, ecx
			call apm4.emit_event_write
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, ag10r.CACHE_FLUSH_AND_INV_TS_EVENT
			xor edx, edx                // EOP_DATA_SEL_DISCARD = 0
			mov rcx, r12
			test r12, r12
			jz .do_rel
			mov edx, apm4r.EOP_DATA_SEL_TIMESTAMP | apm4r.EOP_DST_SEL_MEM
		.do_rel:
			xor r8d, r8d
			mov r9d, apm4r.RELEASE_MEM_GL2_WB | apm4r.RELEASE_MEM_GL2_INV
			call apm4.emit_release_mem
			test rax, rax
			jz .fail_rb

			mov rdi, rbx
			mov esi, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
			xor edx, edx
			call apm4.emit_acquire_mem
			test rax, rax
			jz .fail_rb

			mov eax, 1
			jmp .done
		.fail_rb:
			mov [rbx + apm4.AmdPm4Stream.dwords], r13
		.fail_no_rb:
			xor eax, eax
		.done:
		end
		ret

		// emit_viewport(rdi=AmdPm4Stream*, rsi=AmdGfxViewport*) -> rax=1/0
		// Programs hardware viewport transform (PA_CL_VPORT_X/YSCALE/OFFSET) AND hardware
		// scissor clip rect (PA_SC_VPORT_SCISSOR_0_TL/BR) for exact visible-window scaling
		// or multiple independent draw regions within the same framebuffer pass!
	emit_viewport:
		frame save rbx, r12, r13, align 16
			test rdi, rdi
			jz .fail_no_rb
			test rsi, rsi
			jz .fail_no_rb
			mov rbx, rdi                // stream
			mov r12, rsi                // AmdGfxViewport*
			mov r13, [rbx + apm4.AmdPm4Stream.dwords]

			mov eax, [r12 + AmdGfxViewport.w]
			test eax, eax
			jz .fail_rb
			mov ecx, [r12 + AmdGfxViewport.h]
			test ecx, ecx
			jz .fail_rb
			mov edx, [r12 + AmdGfxViewport.x]
			add eax, edx                // x2 = x + w
			cmp eax, 16384
			ja .fail_rb
			mov r8d, [r12 + AmdGfxViewport.y]
			add ecx, r8d                // y2 = y + h
			cmp ecx, 16384
			ja .fail_rb

			// Need 4 + 6 + 4 = 14 dwords (atomic check)
			lea r9, [r13 + 14]
			cmp r9, [rbx + apm4.AmdPm4Stream.cap]
			ja .fail_rb
			mov r10, [rbx + apm4.AmdPm4Stream.base]
			test r10, r10
			jz .fail_rb
			lea r10, [r10 + r13 * 4]

			// Compute TL = x | (y<<16) | WINDOW_OFFSET_DISABLE(1<<31), BR = x2 | (y2<<16)
			shl r8d, 16
			or edx, r8d
			or edx, 0x80000000          // TL
			shl ecx, 16
			or eax, ecx                 // BR

			// 1. Atomic 4-dw SET_CONTEXT_REG: PA_SC_VPORT_SCISSOR_0_TL + BR (2 regs)
			mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
			mov dword [r10 + 4], (ag3d.PA_SC_VPORT_SCISSOR_0_TL - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mov [r10 + 8], edx
			mov [r10 + 12], eax

			// 2. Atomic 4-dw SET_CONTEXT_REG: PA_SC_WINDOW_SCISSOR_TL + BR (2 regs)
			mov dword [r10 + 16], (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
			mov dword [r10 + 20], (ag3d.PA_SC_WINDOW_SCISSOR_TL - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
			mov [r10 + 24], edx
			mov [r10 + 28], eax

			// 3. Atomic 6-dw SET_CONTEXT_REG: PA_CL_VPORT_XSCALE, XOFFSET, YSCALE, YOFFSET (4 regs)
			mov dword [r10 + 32], (3 << apm4r.PM4_TYPE3_SHIFT) | (4 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
			mov dword [r10 + 36], (ag3d.PA_CL_VPORT_XSCALE - apm4r.SI_CONTEXT_REG_OFFSET) >> 2

			mov eax, [r12 + AmdGfxViewport.w]
			cvtsi2ss xmm0, eax
			mulss xmm0, [rel agfx_f_half]
			movd [r10 + 40], xmm0       // XSCALE = w * 0.5
			mov eax, [r12 + AmdGfxViewport.x]
			cvtsi2ss xmm1, eax
			addss xmm0, xmm1
			movd [r10 + 44], xmm0       // XOFFSET = x + w * 0.5

			mov eax, [r12 + AmdGfxViewport.h]
			cvtsi2ss xmm0, eax
			mulss xmm0, [rel agfx_f_half]
			movd edx, xmm0
			xor edx, 0x80000000
			mov [r10 + 48], edx         // YSCALE = -h * 0.5
			mov eax, [r12 + AmdGfxViewport.y]
			cvtsi2ss xmm1, eax
			addss xmm0, xmm1
			movd [r10 + 52], xmm0       // YOFFSET = y + h * 0.5

			mov [rbx + apm4.AmdPm4Stream.dwords], r9
			mov eax, 1
			jmp .done
		.fail_rb:
			mov [rbx + apm4.AmdPm4Stream.dwords], r13
		.fail_no_rb:
			xor eax, eax
		.done:
		end
		ret

		// emit_draw_indirect(rdi=AmdPm4Stream*, rsi=vs_buf0_va_or_0, rdx=indirect_va, ecx=byte_off) -> rax=1/0
		// Inline leaf (zero calls!): optional SET_SH_REG(VS_4..5) + PKT3_SET_BASE + PKT3_DRAW_INDEX_INDIRECT.
		// Targets VS_6/VS_7 for base_vertex/start_instance so VS_0..5 (vb_va, stride, vs_buf0_va) stay intact!
		// Caller binds index buffer once via amd_pm4_emit_index_base() before indirect draws.
	emit_draw_indirect:
		test rdi, rdi
		jz .fail
		test rdx, rdx
		jz .fail
		test rdx, 3
		jnz .fail
		test ecx, 3
		jnz .fail
		mov r8, [rdi + apm4.AmdPm4Stream.dwords]
		mov r10, [rdi + apm4.AmdPm4Stream.base]
		test r10, r10
		jz .fail
		lea r9, [r8 + 17]           // worst case: 4 (VS_4..5) + 4 (VS_8..9) + 4 (SET_BASE) + 5 (DRAW_INDEX_INDIRECT)
		cmp r9, [rdi + apm4.AmdPm4Stream.cap]
		ja .fail
		lea r10, [r10 + r8 * 4]

		// Optional VS_4..5 (vs_unif_va) + VS_8..9 (vs_buf0_va) update
		test rsi, rsi
		jz .set_base
		mov rax, rsi
		shr rax, 32
		mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
		mov dword [r10 + 4], ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 16) - apm4r.SI_SH_REG_OFFSET) >> 2
		mov [r10 + 8], esi
		mov [r10 + 12], eax
		mov dword [r10 + 16], (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
		mov dword [r10 + 20], ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 32) - apm4r.SI_SH_REG_OFFSET) >> 2
		mov [r10 + 24], esi
		mov [r10 + 28], eax
		add r10, 32
		add r8, 8

	.set_base:
		mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_BASE << apm4r.PM4_OPCODE_SHIFT)
		mov dword [r10 + 4], 1
		mov [r10 + 8], edx
		mov rax, rdx
		shr rax, 32
		mov [r10 + 12], eax

		mov dword [r10 + 16], (3 << apm4r.PM4_TYPE3_SHIFT) | (3 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_INDIRECT << apm4r.PM4_OPCODE_SHIFT)
		mov [r10 + 20], ecx
		mov dword [r10 + 24], ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 24) - apm4r.SI_SH_REG_OFFSET) >> 2
		mov dword [r10 + 28], ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 28) - apm4r.SI_SH_REG_OFFSET) >> 2
		mov dword [r10 + 32], apm4r.DI_SRC_SEL_DMA
		add r8, 9
		mov [rdi + apm4.AmdPm4Stream.dwords], r8
		mov eax, 1
		ret
	.fail:
		xor eax, eax
		ret

		// emit_bind_vs_buf(rdi=AmdPm4Stream*, esi=slot(0..3), rdx=buf_gpu_va) -> rax=1/0
		// Binds VS storage buffer slot 0..3 to SPI_SHADER_USER_DATA_VS_(8 + slot*2 .. 9 + slot*2).
	emit_bind_vs_buf:
		test rdi, rdi
		jz .fail
		cmp esi, 4
		jae .fail
		mov r8, [rdi + apm4.AmdPm4Stream.dwords]
		mov r10, [rdi + apm4.AmdPm4Stream.base]
		test r10, r10
		jz .fail
		lea r9, [r8 + 4]
		cmp r9, [rdi + apm4.AmdPm4Stream.cap]
		ja .fail
		lea r10, [r10 + r8 * 4]
		mov ecx, esi
		shl ecx, 1
		add ecx, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 32) - apm4r.SI_SH_REG_OFFSET) >> 2
		mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
		mov [r10 + 4], ecx
		mov [r10 + 8], edx
		mov rax, rdx
		shr rax, 32
		mov [r10 + 12], eax
		mov [rdi + apm4.AmdPm4Stream.dwords], r9
		mov eax, 1
		ret
	.fail:
		xor eax, eax
		ret

		// emit_bind_fs_buf(rdi=AmdPm4Stream*, esi=slot(0..3), rdx=buf_gpu_va) -> rax=1/0
		// Binds FS storage buffer slot 0 -> PS_2..3 (s[2:3]), slots 1..3 -> PS_6..11 (s[6:11]).
	emit_bind_fs_buf:
		test rdi, rdi
		jz .fail
		cmp esi, 4
		jae .fail
		mov r8, [rdi + apm4.AmdPm4Stream.dwords]
		mov r10, [rdi + apm4.AmdPm4Stream.base]
		test r10, r10
		jz .fail
		lea r9, [r8 + 4]
		cmp r9, [rdi + apm4.AmdPm4Stream.cap]
		ja .fail
		lea r10, [r10 + r8 * 4]
		mov ecx, ((ag3d.SPI_SHADER_USER_DATA_PS_0 + 8) - apm4r.SI_SH_REG_OFFSET) >> 2
		test esi, esi
		jz .reg_ok
		mov ecx, esi
		shl ecx, 1
		add ecx, ((ag3d.SPI_SHADER_USER_DATA_PS_0 + 16) - apm4r.SI_SH_REG_OFFSET) >> 2
	.reg_ok:
		mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
		mov [r10 + 4], ecx
		mov [r10 + 8], edx
		mov rax, rdx
		shr rax, 32
		mov [r10 + 12], eax
		mov [rdi + apm4.AmdPm4Stream.dwords], r9
		mov eax, 1
		ret
	.fail:
		xor eax, eax
		ret

		// emit_bind_fs_tex(rdi=AmdPm4Stream*, rsi=tex_table_gpu_va) -> rax=1/0
		// Rebinds PS texture descriptor table mid-pass (SPI_SHADER_USER_DATA_PS_0..1 = s[0:1]).
	emit_bind_fs_tex:
		test rdi, rdi
		jz .fail
		mov r8, [rdi + apm4.AmdPm4Stream.dwords]
		mov r10, [rdi + apm4.AmdPm4Stream.base]
		test r10, r10
		jz .fail
		lea r9, [r8 + 4]
		cmp r9, [rdi + apm4.AmdPm4Stream.cap]
		ja .fail
		lea r10, [r10 + r8 * 4]
		mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
		mov dword [r10 + 4], (ag3d.SPI_SHADER_USER_DATA_PS_0 - apm4r.SI_SH_REG_OFFSET) >> 2
		mov [r10 + 8], esi
		mov rax, rsi
		shr rax, 32
		mov [r10 + 12], eax
		mov [rdi + apm4.AmdPm4Stream.dwords], r9
		mov eax, 1
		ret
	.fail:
		xor eax, eax
		ret

		// emit_bind_vs_vb(rdi=AmdPm4Stream*, rsi=vb_gpu_va, edx=vb_stride) -> rax=1/0
		// Rebinds VS vertex buffer VA & byte stride mid-pass (SPI_SHADER_USER_DATA_VS_0..2 = s[0:2]).
	emit_bind_vs_vb:
		test rdi, rdi
		jz .fail
		mov r8, [rdi + apm4.AmdPm4Stream.dwords]
		mov r10, [rdi + apm4.AmdPm4Stream.base]
		test r10, r10
		jz .fail
		lea r9, [r8 + 5]
		cmp r9, [rdi + apm4.AmdPm4Stream.cap]
		ja .fail
		lea r10, [r10 + r8 * 4]
		mov dword [r10 + 0], (3 << apm4r.PM4_TYPE3_SHIFT) | (3 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
		mov dword [r10 + 4], (ag3d.SPI_SHADER_USER_DATA_VS_0 - apm4r.SI_SH_REG_OFFSET) >> 2
		mov [r10 + 8], esi
		mov rax, rsi
		shr rax, 32
		mov [r10 + 12], eax
		mov [r10 + 16], edx
		mov [rdi + apm4.AmdPm4Stream.dwords], r9
		mov eax, 1
		ret
	.fail:
		xor eax, eax
		ret

		align 4
	agfx_f_half:
		f32 0.5

	end
end
