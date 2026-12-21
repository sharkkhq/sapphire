// std/gpu/adreno/gfx.asm — Layer 1: Freestanding Adreno A7xx Hardware 3D Rasterizer Pipeline (AArch64)
// Dependencies: Layer 0 (pm4_regs.asm, a7xx_3d_regs.asm), Layer 1 (pm4.asm).
// Zero OS/kernel dependencies; 0 bytes emitted on import; preserves x18.
// Drives the Qualcomm Adreno A7xx fixed-function 3D rasterizer directly in sysmem mode:
//   VFD (2x vec4 vertex attrs: in_pos->r0.xyzw, in_col->r1.xyzw; note in_col aliases v0..v3!)
//   -> SP VS (outputs out_col->r3.xyzw @ VPC loc 0..3, out_pos->r2.xyzw @ VPC loc 4..7)
//   -> VPC / PC / GRAS (clipping, perspective divide, hardware viewport transform, triangle setup)
//   -> SP FS (hardware perspective barycentric ij in r0.xy, bary.f -> r1.xyzw RGBA output)
//   -> RB MRT0 (linear FMT6_8_8_8_8_UNORM RGBA8) + optional TILE6_3 macrotiled Z32_FLOAT depth!
// All routines are contract-verified by sapphire advise --contracts.

module_version 1, 0, 0

if_arch aarch64

	import "pm4_regs.asm" as pm4r
	import "a7xx_3d_regs.asm" as r3d
	import "pm4.asm" as pm4

	// Caller-supplied Adreno A7xx Hardware 3D Draw Descriptor (128 bytes)
	// Note: vs_full_regs / fs_full_regs may optionally pack branchstack (0..64) in upper 16 bits.
	// When depth_gpu_va != 0, hardware uses TILE6_3 macrotiled Z32_FLOAT:
	//   - depth_gpu_va must be 4096-byte aligned
	//   - depth_pitch must be a 256-byte multiple in [align_up(width, 64)*4 .. 0xfffc0]
	//   - backing allocation must be >= depth_pitch * align_up(height, 16) bytes
	struct GfxDrawDesc
		color_gpu_va:          u64      // +0   64B-aligned linear RGBA8 render target GPU VA
		color_pitch:           u32      // +8   bytes per row (64B multiple, width*4 .. 0x3fffc0)
		width:                 u32      // +12  render target width (1..16384)
		height:                u32      // +16  render target height (1..16384)
		depth_pitch:           u32      // +20  bytes per row for TILE6_3 Z32_FLOAT (256B mult, if depth != 0)
		depth_gpu_va:          u64      // +24  0 = depth disabled, nonzero = 4096B-aligned TILE6_3 Z32_FLOAT VA
		vs_gpu_va:             u64      // +32  128B-aligned VS ir3 code GPU VA
		vs_instrlen:           u32      // +40  VS size / 128
		vs_full_regs:          u32      // +44  [15:0]=VS full_regs (4..48), [31:16]=optional branchstack (0..64)
		vs_const_vec4s:        u32      // +48  VS const file vec4s (0..256)
		vs_const_upload_vec4s: u32      // +52  VS const vec4s to upload (<= align_up(vs_const_vec4s, 4))
		vs_consts_ptr:         u64      // +56  CPU pointer to VS constants (required if vs_const_upload_vec4s > 0)
		fs_gpu_va:             u64      // +64  128B-aligned FS ir3 code GPU VA
		fs_instrlen:           u32      // +72  FS size / 128
		fs_full_regs:          u32      // +76  [15:0]=FS full_regs (2..48), [31:16]=optional branchstack (0..64)
		fs_const_vec4s:        u32      // +80  FS const file vec4s (0..256)
		fs_const_upload_vec4s: u32      // +84  FS const vec4s to upload (<= align_up(fs_const_vec4s, 4))
		fs_consts_ptr:         u64      // +88  CPU pointer to FS constants (required if fs_const_upload_vec4s > 0)
		vb_gpu_va:             u64      // +96  4B-aligned vertex buffer GPU VA (stride B/vertex: vec4 pos + vec4 col)
		vb_size:               u32      // +104 vertex buffer byte size (>= 32)
		vb_stride:             u32      // +108 bytes per vertex (4B-aligned, 32..4095)
		ib_gpu_va:             u64      // +112 0 = non-indexed AUTO_INDEX, nonzero = 4B-aligned u32 index buffer VA
		vertex_count:          u32      // +120 vertex count (non-indexed) or index count (indexed)
		cull_mode:             u32      // +124 0=none, 1=cull_back, 2=cull_front
	end
	assert GfxDrawDesc.SIZE == 128
	assert GfxDrawDesc.vs_gpu_va == 32
	assert GfxDrawDesc.fs_gpu_va == 64
	assert GfxDrawDesc.vb_gpu_va == 96
	assert GfxDrawDesc.ib_gpu_va == 112

	// Linear RGBA8 2D Texture Descriptor for Adreno A7xx TPL1 (32 bytes)
	struct GfxTexDesc
		gpu_va: u64                     // +0   32B-aligned linear RGBA8 pixel buffer GPU VA
		width:  u32                     // +8   width in texels (1..16384)
		height: u32                     // +12  height in texels (1..16384)
		pitch:  u32                     // +16  row stride in bytes (>= width*4, 64B multiple)
		filter: u32                     // +20  0=NEAREST, 1=LINEAR
		wrap:   u32                     // +24  0=REPEAT, 1=CLAMP_TO_EDGE
		pad0:   u32                     // +28
	end
	assert GfxTexDesc.SIZE == 32

	// Optional Track 5 Extension Descriptor (40 bytes; zero fields use Track 4 defaults)
	struct GfxDrawExt
		num_varyings: u32               // +0   0 (default 4), or 4, 8, 12, 16 scalar VPC varyings (v8..v23)
		num_attrs:    u32               // +4   0 (default 2), or 2, 3 vec4 vertex attrs (in_pos, in_col, in_uv)
		color_swap:   u32               // +8   0=SWAP_WZYX (RGBA8), 1=SWAP_WXYZ (BGRA8 for Win32!)
		tex_count:    u32               // +12  0..16 bound FS textures
		tex_ptr:      u64               // +16  pointer to GfxTexDesc[tex_count]
		desc_cpu_va:  u64               // +24  optional 64B-aligned GPU-visible descriptor scratch CPU VA (>= 320B)
		desc_gpu_va:  u64               // +32  optional 64B-aligned GPU VA matching desc_cpu_va (for SP_FS_TEX_*_BASE)
	end
	assert GfxDrawExt.SIZE == 40

	// Optional Extended Render State Descriptor (64 bytes; zero fields use Track 4/5 defaults)
	struct GfxDrawState
		blend:       u32                // +0   0=OPAQUE, 1=ALPHA, 2=PREMUL, 3=ADDITIVE
		depth_cmp:   u32                // +4   0=AUTO(LESS), 1=LESS, 2=LEQUAL, 3=GREATER, 4=GEQUAL, 5=EQUAL, 6=ALWAYS, 7=NEVER
		depth_write: u32                // +8   0=AUTO(ON when depth!=0), 1=ON, 2=OFF
		mrt1_fmt:    u32                // +12  0=none, 1=RGBA8, 2=BGRA8, 5=R32U
		mrt1_gpu_va: u64                // +16  64B-aligned MRT1 GPU VA (required if mrt1_fmt != 0)
		mrt1_pitch:  u32                // +24  64B-aligned MRT1 pitch in bytes
		vp_w:        u32                // +28  0=full RT; else custom viewport width
		vp_x:        u32                // +32  custom viewport x
		vp_y:        u32                // +36  custom viewport y
		vp_h:        u32                // +40  custom viewport height
		sc_w:        u32                // +44  0=full RT; else custom scissor width
		sc_x:        i32                // +48  custom scissor x
		sc_y:        i32                // +52  custom scissor y
		sc_h:        u32                // +56  custom scissor height
		_pad0:       u32                // +60
	end
	assert GfxDrawState.SIZE == 64

	// Additional A7xx formats & MRT1 register offsets (Mesa 25.3 a6xx_enums.xml / a6xx.xml)
	FMT6_8_UNORM           = 0x03 // advise:ignore enum-opportunity
	FMT6_8_8_8_8_SNORM     = 0x32
	FMT6_32_FLOAT          = 0x4a
	FMT6_32_UINT           = 0x4b
	FMT6_16_16_16_16_FLOAT = 0x62
	FMT6_DXT1              = 0xb3
	FMT6_DXT5              = 0xb5
	FMT6_RGTC1             = 0xb6
	FMT6_RGTC2             = 0xba
	FMT6_BPTC_UFLOAT       = 0xbe
	FMT6_BPTC              = 0xc0
	FMT6_ASTC_4x4          = 0xc1
	SP_FS_MRT_COLOR_UINT   = 1 << 9
	A6XX_TEX_CONST_0_SRGB  = 1 << 21
	RB_MRT_CONTROL_1       = 0x8828 // advise:ignore enum-opportunity
	RB_MRT_BLEND_CONTROL_1 = 0x8829
	RB_MRT_BUF_INFO_1      = 0x882a
	RB_MRT_PITCH_1         = 0x882b
	RB_MRT_ARRAY_PITCH_1   = 0x882c
	RB_MRT_BASE_1          = 0x882d
	RB_MRT_BASE_GMEM_1     = 0x882f
	SP_FS_OUTPUT_1         = 0xa98f
	SP_FS_MRT_1            = 0xa997

	// ============================================================================
	// Machine-Checkable Contracts
	// ============================================================================

	// Optional flags in GfxDrawDesc.cull_mode[15:8] (bits [1:0] = cull 0..2; 0 = legacy full single-draw flush)
	GFX_FLAG_NO_FLUSH  = 1 << 8         // advise:ignore prefix-stutter
	GFX_FLAG_NO_PRE    = 1 << 9         // advise:ignore prefix-stutter
	GFX_FLAG_IDX16     = 1 << 10        // advise:ignore prefix-stutter

	contract emit_tex_state
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x7, x9..x15, flags
		stack_max 1376
		stack_net 0
	end

	contract emit_draw
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x7, x9..x15, v0, v1, flags
		stack_max 1504
		stack_net 0
	end

	contract emit_draw_ex
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x15, v0, v1, flags
		stack_max 1504
		stack_net 0
	end

	contract emit_draw_ex2
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x1..x7, x9..x15, v0, v1, flags
		stack_max 1504
		stack_net 0
	end

	contract emit_draw_fast
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x7, x9..x15, flags
		stack_max 112
		stack_net 0
	end

	contract emit_end_pass
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x15, flags
		stack_max 64
		stack_net 0
	end

	contract emit_memcpy
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 64
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=4

	// emit_tex_state(x0=Pm4Stream*, x1=GfxDrawExt*) -> x0=1 ok / 0 invalid or overflow
	// Builds & loads A6XX_TEX_MEMOBJ (16 dwords/tex, ST6_SHADER=0) and A6XX_TEX_SAMP (4 dwords/tex,
	// ST6_CONSTANTS=1) via CP_LOAD_STATE6_FRAG(SB6_FS_TEX=4), plus TPL1_MODE_CNTL=0.
	emit_tex_state:
		frame save x30, x19..x25, locals(memobj: u32[256], samp: u32[64]) align 16
			cbz x0, .fail_no_rb
			cbz x1, .fail_no_rb
			mov x19, x0                 // Pm4Stream*
			mov x20, x1                 // GfxDrawExt*
			ldr x25, [x19, pm4.Pm4Stream.dwords]
			ldr w21, [x20, GfxDrawExt.tex_count]
			cbz w21, .ok
			cmp w21, 16
			b.hi .fail
			ldr x22, [x20, GfxDrawExt.tex_ptr]
			cbz x22, .fail
			// Validate optional GPU descriptor scratch upfront (before emitting any PM4 words)
			ldr x9,  [x20, GfxDrawExt.desc_cpu_va]
			ldr x10, [x20, GfxDrawExt.desc_gpu_va]
			cbz x9, .chk_dir_gpu
			cbz x10, .fail
			tst x9, 7                   // 8B aligned for 64-bit descriptor copies
			b.ne .fail
			tst x10, 63                 // 64B aligned for SP_FS_TEX_CONST
			b.ne .fail
			b .zero_desc
		.chk_dir_gpu:
			cbnz x10, .fail
		.zero_desc:

			// Zero local descriptor tables (256+64 = 320 dwords = 1280 bytes)
			add x23, sp, frame.memobj
			mov x9, 0
		.z_lp:
			str xzr, [x23, x9]
			add x9, x9, 8
			cmp x9, 1280
			b.lo .z_lp

			// Validate & pack each GfxTexDesc[i] into memobj[i*16..+15] and samp[i*4..+3]
			add x24, sp, frame.samp
			mov w9, 0
		.t_lp:
			cmp w9, w21
			b.hs .emit_tex
			add x10, x22, x9, lsl 5     // &tex[i] (32B stride)
			ldr x11, [x10, GfxTexDesc.gpu_va]
			cbz x11, .fail
			tst x11, 31                 // 32B aligned for A6XX_TEX_MEMOBJ_4_BASE_LO (shr=5)
			b.ne .fail
			ldr w12, [x10, GfxTexDesc.width]
			ldr w13, [x10, GfxTexDesc.height]
			cbz w12, .fail
			cbz w13, .fail
			cmp w12, 16384
			b.hi .fail
			cmp w13, 16384
			b.hi .fail
			ldr w14, [x10, GfxTexDesc.pitch]
			ldr w6,  [x10, GfxTexDesc.pad0]     // optional bt.Format: 0/1=RGBA8, 2=BGRA8, 3=RGBA16F, 4=RGBA32F, 5=R32U, 6=D32F, 7=R8, 8=R32F, 10..22=sRGB/SNORM/BCn/ASTC
			cmp w6, 12
			b.lo .pitch_nonblock
			cmp w6, 22
			b.hi .pitch_nonblock
			// 4x4 block format: blocks_w = (width + 3) >> 2; 8B/blk for BC1(12)/BC1_SRGB(13)/BC4(16), else 16B/blk
			add w7, w12, 3
			lsr w7, w7, 2
			lsl w15, w7, 4
			lsl w7, w7, 3
			cmp w6, 12
			csel w15, w7, w15, eq
			cmp w6, 13
			csel w15, w7, w15, eq
			cmp w6, 16
			csel w15, w7, w15, eq
			b .pitch_chk
		.pitch_nonblock:
			lsl w15, w12, 2
			cmp w6, 7                           // R8: 1 byte per texel
			csel w15, w12, w15, eq
			lsl w7, w12, 3
			cmp w6, 3                           // RGBA16F: 8 bytes per texel
			csel w15, w7, w15, eq
			lsl w7, w12, 4
			cmp w6, 4                           // RGBA32F: 16 bytes per texel
			csel w15, w7, w15, eq
		.pitch_chk:
			cmp w14, w15
			b.lo .fail
			movi w15, 0x3fffc0          // max 64B-aligned stride fitting A6XX_TEX_CONST_2_PITCH[28:7]
			cmp w14, w15
			b.hi .fail
			tst w14, 63                 // 64B multiple pitch
			b.ne .fail
			ldr w4,  [x10, GfxTexDesc.filter]
			cmp w4, 0x1ff
			b.hi .fail
			ldr w5,  [x10, GfxTexDesc.wrap]
			and w15, w5, 0xffff         // lo16 = wrap mode (0=repeat, 1=clamp)
			cmp w15, 1
			b.hi .fail
			lsr w15, w5, 16             // hi16 = mip_levels (0 or 1 -> single mip)
			and w5,  w5, 1              // w5 = wrap mode
			cbz w15, .t_mip_one
			sub w15, w15, 1             // max_mip = mips - 1
			cmp w15, 15
			b.ls .t_mip_ok
			mov w15, 15
			b .t_mip_ok
		.t_mip_one:
			mov w15, 0
		.t_mip_ok:

			// Pack A6XX_TEX_MEMOBJ (16 dwords); select format + swap from pad0 (w6)
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (r3d.FMT6_8_8_8_8_UNORM << 22)
			cmp w6, 2
			b.ne .tf_rgba16f
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (r3d.FMT6_8_8_8_8_UNORM << 22) | (1 << 30)
			b .tf_ok
		.tf_rgba16f:
			cmp w6, 3
			b.ne .tf_rgba32f
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (FMT6_16_16_16_16_FLOAT << 22)
			b .tf_ok
		.tf_rgba32f:
			cmp w6, 4
			b.ne .tf_r8
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (r3d.FMT6_32_32_32_32_FLOAT << 22)
			b .tf_ok
		.tf_r8:
			cmp w6, 7
			b.ne .tf_r32u
			movi w7, (0 << 4) | (4 << 7) | (4 << 10) | (5 << 13) | (FMT6_8_UNORM << 22)
			b .tf_ok
		.tf_r32u:
			cmp w6, 5
			b.ne .tf_r32f
			movi w7, (0 << 4) | (4 << 7) | (4 << 10) | (5 << 13) | (FMT6_32_UINT << 22)
			b .tf_ok
		.tf_r32f:
			cmp w6, 8
			b.eq .tf_r32f_emit
			cmp w6, 6
			b.ne .tf_srgb8
		.tf_r32f_emit:
			movi w7, (0 << 4) | (4 << 7) | (4 << 10) | (5 << 13) | (FMT6_32_FLOAT << 22)
			b .tf_ok
		.tf_srgb8:
			cmp w6, 10
			b.ne .tf_snorm8
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (r3d.FMT6_8_8_8_8_UNORM << 22) | A6XX_TEX_CONST_0_SRGB
			b .tf_ok
		.tf_snorm8:
			cmp w6, 11
			b.ne .tf_bc1
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (FMT6_8_8_8_8_SNORM << 22)
			b .tf_ok
		.tf_bc1:
			cmp w6, 12
			b.ne .tf_bc1_srgb
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (FMT6_DXT1 << 22)
			b .tf_ok
		.tf_bc1_srgb:
			cmp w6, 13
			b.ne .tf_bc3
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (FMT6_DXT1 << 22) | A6XX_TEX_CONST_0_SRGB
			b .tf_ok
		.tf_bc3:
			cmp w6, 14
			b.ne .tf_bc3_srgb
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (FMT6_DXT5 << 22)
			b .tf_ok
		.tf_bc3_srgb:
			cmp w6, 15
			b.ne .tf_bc4
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (FMT6_DXT5 << 22) | A6XX_TEX_CONST_0_SRGB
			b .tf_ok
		.tf_bc4:
			cmp w6, 16
			b.ne .tf_bc5
			movi w7, (0 << 4) | (4 << 7) | (4 << 10) | (5 << 13) | (FMT6_RGTC1 << 22)
			b .tf_ok
		.tf_bc5:
			cmp w6, 17
			b.ne .tf_bc6h
			movi w7, (0 << 4) | (1 << 7) | (4 << 10) | (5 << 13) | (FMT6_RGTC2 << 22)
			b .tf_ok
		.tf_bc6h:
			cmp w6, 18
			b.ne .tf_bc7
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (5 << 13) | (FMT6_BPTC_UFLOAT << 22)
			b .tf_ok
		.tf_bc7:
			cmp w6, 19
			b.ne .tf_bc7_srgb
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (FMT6_BPTC << 22)
			b .tf_ok
		.tf_bc7_srgb:
			cmp w6, 20
			b.ne .tf_astc
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (FMT6_BPTC << 22) | A6XX_TEX_CONST_0_SRGB
			b .tf_ok
		.tf_astc:
			cmp w6, 21
			b.ne .tf_astc_srgb
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (FMT6_ASTC_4x4 << 22)
			b .tf_ok
		.tf_astc_srgb:
			cmp w6, 22
			b.ne .tf_ok
			movi w7, (0 << 4) | (1 << 7) | (2 << 10) | (3 << 13) | (FMT6_ASTC_4x4 << 22) | A6XX_TEX_CONST_0_SRGB
		.tf_ok:
			// A6XX_TEX_CONST_0_MIPLVLS[19:16] = max_mip (w15)
			orr w7, w7, w15, lsl 16
			add x6, x23, x9, lsl 6      // &memobj[i*16]
			str w7, [x6, 0]
			// dw1: WIDTH[14:0] | HEIGHT[29:15]
			orr w7, w12, w13, lsl 15
			str w7, [x6, 4]
			// dw2: PITCHALIGN=0 | PITCH[28:7] | TYPE=A6XX_TEX_2D(1)<<29
			lsl w7, w14, 7
			orr w7, w7, r3d.A6XX_TEX_2D << 29
			str w7, [x6, 8]
			// dw4: BASE_LO (bits 31:5), dw5: BASE_HI | DEPTH(1)<<17
			and w7, w11, 0xffffffe0
			str w7, [x6, 16]
			lsr x7, x11, 32
			and w7, w7, 0x1ffff
			orr w7, w7, 1 << 17
			str w7, [x6, 20]

			// Pack A6XX_TEX_SAMP (4 dwords):
			//   w4 = bt.Filter flags: bit0=MIN, [3:2]=MIP_F, [6:4]=ANISO(0..4), bit7=MAG_OVR, bit8=MAG
			//   w5 = wrap (0=REPEAT, 1=CLAMP), w15 = max_mip (0..15)
			add x6, x24, x9, lsl 4      // &samp[i*4]
			and w12, w4, 1              // min_f
			tst w4, 128                 // MAG_OVERRIDE?
			b.eq .ts_mag_same
			lsr w13, w4, 8
			and w13, w13, 1             // mag_f override
			b .ts_mag_ok
		.ts_mag_same:
			mov w13, w12
		.ts_mag_ok:
			lsr w14, w4, 4
			and w14, w14, 7             // aniso code (0..4)
			cmp w14, 4
			b.ls .ts_an_ok
			mov w14, 4
		.ts_an_ok:
			cbz w14, .ts_xy_ok
			mov w12, 2                  // A6XX_TEX_ANISO (2) for XY_MIN
			mov w13, 2                  // A6XX_TEX_ANISO (2) for XY_MAG
		.ts_xy_ok:
			lsr w11, w4, 2
			and w11, w11, 3             // mip_f (0=NONE, 1=NEAREST, 2=LINEAR)
			// dw0: MIPFILTER_LINEAR_NEAR[0] | XY_MAG[2:1] | XY_MIN[4:3] | WRAP_S/T/R[13:5] | ANISO[16:14]
			mov w7, 0
			cmp w11, 2
			b.ne .ts_mn_ok
			mov w7, 1
		.ts_mn_ok:
			orr w7, w7, w13, lsl 1
			orr w7, w7, w12, lsl 3
			orr w7, w7, w5, lsl 5
			orr w7, w7, w5, lsl 8
			orr w7, w7, w5, lsl 11
			orr w7, w7, w14, lsl 14
			str w7, [x6, 0]
			// dw1: CLAMPENABLE[0]=1 | MIPFILTER_LINEAR_FAR[1] | MAX_LOD[20:8] (5.8 ufixed -> max_mip << 16 when mip_f != 0)
			mov w7, 1
			cmp w11, 2
			b.ne .ts_mf_ok
			orr w7, w7, 2
		.ts_mf_ok:
			cbz w11, .ts_lod_ok
			orr w7, w7, w15, lsl 16
		.ts_lod_ok:
			str w7, [x6, 4]

			add w9, w9, 1
			b .t_lp

		.emit_tex:
			mov x0, x19
			movi w1, r3d.TPL1_MODE_CNTL_OFFSET
			mov w2, 2                   // ISAMMODE = GL (2), matching SP_MODE_CONTROL
			bl pm4.emit_pkt4_reg1
			cbz x0, .fail
			mov x0, x19
			movi w1, r3d.SP_PS_TSIZE_OFFSET
			mov w2, w21
			bl pm4.emit_pkt4_reg1
			cbz x0, .fail

			// If caller supplied a 64B-aligned GPU descriptor scratch buffer (validated upfront),
			// copy A6XX_TEX_SAMP (+0, 64B) & A6XX_TEX_CONST (+64, 256B) there and bind BOTH
			// CP_LOAD_STATE6_FRAG(SS6_INDIRECT) AND SP_FS_TEX_SAMP(0xa9e0)/SP_FS_TEX_CONST(0xa9e4)
			// exactly as Mesa fd6_texture.cc requires on Adreno A6xx/A7xx!
			ldr x9,  [x20, GfxDrawExt.desc_cpu_va]
			cbz x9, .emit_direct
			// Copy only active tex_count descriptors (samp -> desc+0, memobj -> desc+64 if <=4 else desc+256)
			lsl x14, x21, 4
			mov x11, 0
		.cp_samp:
			ldr x12, [x24, x11]
			str x12, [x9, x11]
			add x11, x11, 8
			cmp x11, x14
			b.lo .cp_samp
			mov x15, 64
			cmp w21, 4
			b.ls .cp_moff_ok
			mov x15, 256
		.cp_moff_ok:
			add x13, x9, x15
			lsl x14, x21, 6
			mov x11, 0
		.cp_mem:
			ldr x12, [x23, x11]
			str x12, [x13, x11]
			add x11, x11, 8
			cmp x11, x14
			b.lo .cp_mem
			dsb oshst

			mov x0, x19
			mov w1, r3d.CP_LOAD_STATE6_FRAG
			mov w2, r3d.SB6_FS_TEX
			mov w3, r3d.ST6_SHADER
			ldr x4, [x20, GfxDrawExt.desc_gpu_va]
			mov w5, w21
			bl pm4.emit_load_state6_indirect
			cbz x0, .fail
			mov x0, x19
			movi w1, r3d.SP_PS_SAMPLER_BASE_OFFSET
			ldr x2, [x20, GfxDrawExt.desc_gpu_va]
			bl pm4.emit_pkt4_reg2
			cbz x0, .fail

			mov x15, 64
			cmp w21, 4
			b.ls .gpu_moff_ok
			mov x15, 256
		.gpu_moff_ok:
			mov x0, x19
			mov w1, r3d.CP_LOAD_STATE6_FRAG
			mov w2, r3d.SB6_FS_TEX
			mov w3, r3d.ST6_CONSTANTS
			ldr x4, [x20, GfxDrawExt.desc_gpu_va]
			add x4, x4, x15
			mov w5, w21
			bl pm4.emit_load_state6_indirect
			cbz x0, .fail
			mov x15, 64
			cmp w21, 4
			b.ls .base_moff_ok
			mov x15, 256
		.base_moff_ok:
			mov x0, x19
			movi w1, r3d.SP_PS_TEXMEMOBJ_BASE_OFFSET
			ldr x2, [x20, GfxDrawExt.desc_gpu_va]
			add x2, x2, x15
			bl pm4.emit_pkt4_reg2
			cbz x0, .fail
			b .ok

		.emit_direct:
			// Fallback for PM4-only callers without GPU descriptor scratch: SS6_DIRECT
			mov x0, x19
			mov w1, r3d.CP_LOAD_STATE6_FRAG
			mov w2, r3d.SB6_FS_TEX
			mov w3, r3d.ST6_SHADER
			mov x4, x24                 // samp (4 dwords/unit)
			mov w5, w21
			lsl w6, w21, 2              // num_unit * 4 dwords
			bl pm4.emit_load_state6_raw
			cbz x0, .fail
			mov x0, x19
			mov w1, r3d.CP_LOAD_STATE6_FRAG
			mov w2, r3d.SB6_FS_TEX
			mov w3, r3d.ST6_CONSTANTS
			mov x4, x23                 // memobj (16 dwords/unit)
			mov w5, w21
			lsl w6, w21, 4              // num_unit * 16 dwords
			bl pm4.emit_load_state6_raw
			cbz x0, .fail
		.ok:
			mov x0, 1
			b .done
		.fail:
			str x25, [x19, pm4.Pm4Stream.dwords]
		.fail_no_rb:
			mov x0, 0
		.done:
		end
		ret

		// emit_draw(x0=Pm4Stream*, x1=GfxDrawDesc*) -> x0=1 ok / 0 invalid or overflow (atomic)
	emit_draw:
		mov x2, 0
		// fallthrough into emit_draw_ex

		// emit_draw_ex(x0=Pm4Stream*, x1=GfxDrawDesc*, x2=GfxDrawExt*_or_null) -> x0=1 ok / 0 fail (atomic)
	emit_draw_ex:
		mov x3, 0
		// fallthrough into emit_draw_ex2

		// emit_draw_ex2(x0=Pm4Stream*, x1=GfxDrawDesc*, x2=GfxDrawExt*_or_null, x3=GfxDrawState*_or_null) -> x0=1 ok / 0 fail (atomic)
		// Emits complete Adreno A7xx direct-sysmem 3D rasterization state, optional TPL1 textures,
		// multi-varying VPC (4/8/12 varyings), 2 or 3 vertex attributes, RGBA8/BGRA8/R32U MRT0+MRT1,
		// blend, depth compare/write, custom viewport/scissor, and draw!
	emit_draw_ex2:
		frame save x30, x19..x27, locals(ext_ptr: u64, st_ptr: u64, nvars: u32, nattrs: u32, cswap: u32, tcnt: u32) align 16
			mov x19, x0                 // Pm4Stream*
			mov x20, x1                 // GfxDrawDesc*
			str x2,  [sp, frame.ext_ptr]
			str x3,  [sp, frame.st_ptr]
			cbz x19, .ret_zero
			ldr x27, [x19, pm4.Pm4Stream.dwords]
			cbz x20, .fail

			// Parse optional GfxDrawExt defaults: nvars=4, nattrs=2, cswap=0, tcnt=0
			mov w9, 4
			mov w10, 2
			mov w11, 0
			mov w12, 0
			cbz x2, .ext_ok
			ldr w13, [x2, GfxDrawExt.num_varyings]
			cbz w13, .ext_a
			cmp w13, 4
			b.eq .ext_vok
			cmp w13, 8
			b.eq .ext_vok
			cmp w13, 12
			b.eq .ext_vok
			cmp w13, 16
			b.ne .fail
		.ext_vok:
			mov w9, w13
		.ext_a:
			ldr w13, [x2, GfxDrawExt.num_attrs]
			cbz w13, .ext_cs
			cmp w13, 2
			b.eq .ext_aok
			cmp w13, 3
			b.ne .fail
		.ext_aok:
			mov w10, w13
		.ext_cs:
			ldr w11, [x2, GfxDrawExt.color_swap]
			cmp w11, -1
			b.eq .ext_tc
			cmp w11, 3
			b.hi .fail
		.ext_tc:
			ldr w12, [x2, GfxDrawExt.tex_count]
			cmp w12, 16
			b.hi .fail
			cbz w12, .ext_ok
			ldr x13, [x2, GfxDrawExt.tex_ptr]
			cbz x13, .fail
		.ext_ok:
			str w9,  [sp, frame.nvars]
			str w10, [sp, frame.nattrs]
			str w11, [sp, frame.cswap]
			str w12, [sp, frame.tcnt]

			// Upfront complete validation (atomic: never mutates Pm4Stream on invalid GfxDrawDesc)
			ldr w22, [x20, GfxDrawDesc.width]
			ldr w23, [x20, GfxDrawDesc.height]
			cbz w22, .fail
			cbz w23, .fail
			cmp w22, 16384
			b.hi .fail
			cmp w23, 16384
			b.hi .fail

			ldr w11, [sp, frame.cswap]
			cmp w11, -1
			b.eq .val_color_none
			ldr x9, [x20, GfxDrawDesc.color_gpu_va]
			cbz x9, .fail
			tst x9, 63
			b.ne .fail
			ldr w9, [x20, GfxDrawDesc.color_pitch]
			cbz w9, .fail
			tst w9, 63
			b.ne .fail
			lsl w10, w22, 2                     // min color_pitch = width * 4
			cmp w9, w10
			b.lo .fail
			movi w10, 0x3fffc0                  // RB_MRT_PITCH max (16-bit << 6)
			cmp w9, w10
			b.hi .fail
			b .val_color_ok
		.val_color_none:
			ldr x9, [x20, GfxDrawDesc.depth_gpu_va]
			cbz x9, .fail                       // depth-only pass requires a depth buffer
		.val_color_ok:

			// Optional TILE6_3 Z32_FLOAT depth validation: 4096B base, 256B pitch, >= align_up(width,64)*4
			ldr x9, [x20, GfxDrawDesc.depth_gpu_va]
			cbz x9, .val_depth_ok
			tst x9, 4095
			b.ne .fail
			ldr w9, [x20, GfxDrawDesc.depth_pitch]
			cbz w9, .fail
			tst w9, 255
			b.ne .fail
			add w10, w22, 63
			and w10, w10, 0xffffffc0
			lsl w10, w10, 2                     // min depth_pitch = align_up(width, 64) * 4
			cmp w9, w10
			b.lo .fail
			movi w10, 0xfffc0                   // RB_DEPTH_BUFFER_PITCH max (14-bit << 6)
			cmp w9, w10
			b.hi .fail
		.val_depth_ok:

			ldr x9, [x20, GfxDrawDesc.vs_gpu_va]
			cbz x9, .fail
			tst x9, 127
			b.ne .fail
			ldr x9, [x20, GfxDrawDesc.fs_gpu_va]
			cbz x9, .fail
			tst x9, 127
			b.ne .fail
			ldr w9, [x20, GfxDrawDesc.vs_instrlen]
			cbz w9, .fail
			ldr w9, [x20, GfxDrawDesc.fs_instrlen]
			cbz w9, .fail

			// Validate VS/FS full_regs & optional upper-16-bit branchstack
			// Min VS full_regs = 3 + (nvars >> 2): 4 for 4 vars (r0..r3), 5 for 8 vars (r0..r4), 6 for 12 vars (r0..r5)
			ldr w9, [x20, GfxDrawDesc.vs_full_regs]
			and w10, w9, 0xffff
			lsr w11, w9, 16
			ldr w12, [sp, frame.nvars]
			lsr w12, w12, 2
			add w12, w12, 3
			cmp w10, w12
			b.lo .fail
			cmp w10, 48
			b.hi .fail
			cmp w11, 64
			b.hi .fail

			ldr w9, [x20, GfxDrawDesc.fs_full_regs]
			and w10, w9, 0xffff
			lsr w11, w9, 16
			cmp w10, 2
			b.lo .fail
			cmp w10, 48
			b.hi .fail
			cmp w11, 64
			b.hi .fail

			// Validate VS/FS const file sizes & upload counts against allocated CONSTLEN
			ldr w9, [x20, GfxDrawDesc.vs_const_vec4s]
			cmp w9, 256
			b.hi .fail
			add w10, w9, 3
			and w10, w10, 0xfffffffc            // allocated vec4s = align_up(vs_const_vec4s, 4)
			ldr w11, [x20, GfxDrawDesc.vs_const_upload_vec4s]
			cmp w11, w10
			b.hi .fail
			cbz w11, .val_vs_c_ok
			cmp w11, 128
			b.hi .fail
			ldr x12, [x20, GfxDrawDesc.vs_consts_ptr]
			cbz x12, .fail
		.val_vs_c_ok:

			ldr w9, [x20, GfxDrawDesc.fs_const_vec4s]
			cmp w9, 256
			b.hi .fail
			add w10, w9, 3
			and w10, w10, 0xfffffffc
			ldr w11, [x20, GfxDrawDesc.fs_const_upload_vec4s]
			cmp w11, w10
			b.hi .fail
			cbz w11, .val_fs_c_ok
			cmp w11, 128
			b.hi .fail
			ldr x12, [x20, GfxDrawDesc.fs_consts_ptr]
			cbz x12, .fail
		.val_fs_c_ok:

			// Validate VB, IB, vertex_count, and cull_mode
			ldr w9, [x20, GfxDrawDesc.vertex_count]
			cbz w9, .fail
			ldr x9, [x20, GfxDrawDesc.vb_gpu_va]
			cbz x9, .fail
			tst x9, 3
			b.ne .fail
			ldr w10, [sp, frame.nattrs]
			lsl w10, w10, 4                     // min bytes = nattrs * 16 (32 or 48)
			ldr w9, [x20, GfxDrawDesc.vb_size]
			cmp w9, w10
			b.lo .fail
			ldr w9, [x20, GfxDrawDesc.vb_stride]
			cmp w9, w10
			b.lo .fail
			cmp w9, 4095
			b.hi .fail
			tst w9, 3
			b.ne .fail
			ldr x9, [x20, GfxDrawDesc.ib_gpu_va]
			cbz x9, .val_ib_ok
			tst x9, 3
			b.ne .fail
		.val_ib_ok:
			ldr w9, [x20, GfxDrawDesc.cull_mode]
			mov w10, 0x703
			bic w10, w9, w10
			cbnz w10, .fail
			and w10, w9, 3
			cmp w10, 2
			b.hi .fail

			// Optional GfxDrawState validation (atomic before emitting any PM4)
			ldr x12, [sp, frame.st_ptr]
			cbz x12, .val_st_ok
			ldr w10, [x12, GfxDrawState.blend]
			cmp w10, 3
			b.hi .fail
			ldr w10, [x12, GfxDrawState.depth_cmp]
			cmp w10, 7
			b.hi .fail
			ldr w10, [x12, GfxDrawState.depth_write]
			cmp w10, 2
			b.hi .fail
			ldr w10, [x12, GfxDrawState.mrt1_fmt]
			cbz w10, .val_st_ok
			ldr w11, [sp, frame.cswap]
			cmp w11, -1
			b.eq .fail
			cmp w10, 1
			b.eq .val_mrt1_va
			cmp w10, 2
			b.eq .val_mrt1_va
			cmp w10, 5
			b.ne .fail
		.val_mrt1_va:
			ldr x10, [x12, GfxDrawState.mrt1_gpu_va]
			cbz x10, .fail
			tst x10, 63
			b.ne .fail
			ldr w10, [x12, GfxDrawState.mrt1_pitch]
			cbz w10, .fail
			tst w10, 63
			b.ne .fail
			lsl w11, w22, 2
			cmp w10, w11
			b.lo .fail
			movi w11, 0x3fffc0
			cmp w10, w11
			b.hi .fail
		.val_st_ok:

			// 1. Direct sysmem render pass preamble (skippable mid-pass via GFX_FLAG_NO_PRE!)
			mov x25, 1
			tst w9, GFX_FLAG_NO_PRE
			b.ne .skip_pre_inv

			mov x0, x19
			movi w1, pm4r.CP_SET_THREAD_BR | pm4r.CP_THREAD_CONTROL_0_CONCURRENT_BIN_DISABLE_MASK
			bl pm4.emit_thread_control
			mov x25, x0

			ldr w11, [sp, frame.cswap]
			cmp w11, -1
			b.eq .no_pre_col
			mov x0, x19
			mov w1, pm4r.CCU_INVALIDATE_COLOR
			bl pm4.emit_event_write7_bare
			and x25, x25, x0
		.no_pre_col:
			ldr x9, [x20, GfxDrawDesc.depth_gpu_va]
			cbz x9, .no_pre_dep
			mov x0, x19
			mov w1, pm4r.CCU_INVALIDATE_DEPTH
			bl pm4.emit_event_write7_bare
			and x25, x25, x0
		.no_pre_dep:
			mov x0, x19
			mov w1, pm4r.CACHE_INVALIDATE7
			bl pm4.emit_event_write7_bare
			and x25, x25, x0

			mov x0, x19
			bl pm4.emit_wait_for_idle
			and x25, x25, x0

			mov x0, x19
			bl pm4.emit_disable_draw_states
			and x25, x25, x0

			// Invalidate HLSQ shader state + WFI
			mov x0, x19
			movi w1, r3d.HLSQ_INVALIDATE_CMD_OFFSET
			movi w2, 0x0007ffff
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			bl pm4.emit_wait_for_idle
			and x25, x25, x0

			// Switch CP into direct 3D sysmem mode + bypass visibility stream
			mov x0, x19
			mov w1, pm4r.RM6_DIRECT_RENDER
			bl pm4.emit_set_marker
			and x25, x25, x0

			mov x0, x19
			mov w1, pm4r.CP_SET_VISIBILITY_OVERRIDE
			mov w2, 1
			bl pm4.emit_pkt7_1
			and x25, x25, x0

			mov x0, x19
			mov w1, pm4r.CP_SET_MODE
			mov w2, 0
			bl pm4.emit_pkt7_1
			and x25, x25, x0
		.skip_pre_inv:

			// 2. Direct sysmem binning & render control (A7xx)
			mov x0, x19
			movi w1, r3d.GRAS_BIN_CONTROL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.RB_BIN_CONTROL_OFFSET
			mov w2, 0                               // A7xx direct sysmem: RM6_DIRECT_RENDER selects sysmem
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.RB_UNKNOWN_8811_OFFSET
			mov w2, 0x10
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.RB_UNKNOWN_8812_OFFSET
			mov w2, 0x3ff                           // A7xx: all buffers in sysmem
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.RB_UNKNOWN_88F0_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.RB_UNKNOWN_8E06_OFFSET
			movi w2, 0x02080000                     // A740/X1-85 magic reg
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.RB_CCU_CNTL_OFFSET
			mov w2, (2 << 2) | (3 << 5)             // CONCURRENT_RESOLVE_2 | CONCURRENT_UNRESOLVE_FULL
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.RB_BLIT_CLEAR_MODE_OFFSET
			mov w2, 0                               // CLEAR_MODE_SYSMEM
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.RB_CCU_CNTL2_OFFSET
			movi w2, 0x180 << 23                    // CCU bypass: depth_off=0 (1.5MiB), color_off=1.5MiB (384KiB), FULL
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.SP_MODE_CONTROL_OFFSET
			mov w2, 5                               // CONSTANT_DEMOTION_ENABLE | ISAMMODE_GL(2)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.RB_WINDOW_OFFSET_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.RB_WINDOW_OFFSET2_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.SP_WINDOW_OFFSET_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.SP_TP_WINDOW_OFFSET_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.SP_PS_2D_WINDOW_OFFSET_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.SP_TP_RAS_MSAA_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.SP_TP_DEST_MSAA_CNTL_OFFSET
			mov w2, 4                               // MSAA_DISABLE
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.VFD_ADD_OFFSET_OFFSET
			mov w2, 1                               // VFD_ADD_OFFSET_VERTEX
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.PC_MODE_CNTL_OFFSET
			mov w2, 0x3f                            // A740/X1-85 PC_MODE_CNTL
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.RB_UNKNOWN_8E09_OFFSET
			mov w2, 4
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.GRAS_UNKNOWN_8007_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.RB_ALPHA_CONTROL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.VFD_MODE_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.RB_RENDER_CNTL_OFFSET
			mov w2, 0                               // TYPE_TILED=0, LR_TB=0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.GRAS_SU_RENDER_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.GRAS_SC_CNTL_OFFSET
			mov w2, 2                               // CCUSINGLECACHELINESIZE = 2 (bits [2:0])
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// Disable LRZ, FSR, MSAA (1x), dither, sRGB, sample counting
			mov x0, x19
			movi w1, r3d.GRAS_RAS_MSAA_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_DEST_MSAA_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_RAS_MSAA_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_DEST_MSAA_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_LRZ_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_LRZ_CNTL2_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_LRZ_DEPTH_BUFFER_INFO_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_LRZ_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_FSR_CONFIG_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_FSR_CONFIG_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_FSR_CONFIG_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_SAMPLE_COUNT_CONTROL_OFFSET
			mov w2, 1                               // disable sample counting
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_DITHER_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_DITHER_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_SRGB_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_SRGB_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// 3. Hardware 3D Viewport (X=[0..W], Y=[H..0] top-down NDC->screen, Z=[0..1]) & Scissors
			mov x0, x19
			movi w1, r3d.GRAS_CL_CNTL_OFFSET
			mov w2, 1 << 6                          // ZERO_GB_SCALE_Z = 1 ([0, 1] Z clip space)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.GRAS_CL_GUARDBAND_CLIP_ADJ_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// Compute f32 viewport (defaults to [0..width, 0..height], or custom GfxDrawState.vp_*)
			mov w9, 0
			mov w11, w22
			ldr x12, [sp, frame.st_ptr]
			cbz x12, .vp_x_calc
			ldr w13, [x12, GfxDrawState.vp_w]
			ldr w14, [x12, GfxDrawState.vp_h]
			cbz w13, .vp_x_calc
			cbz w14, .vp_x_calc
			ldr w9,  [x12, GfxDrawState.vp_x]
			mov w11, w13
		.vp_x_calc:
			ucvtf s0, w11
			movi w13, 0x3f000000                    // 0.5f
			fmov s1, w13
			fmul s0, s0, s1                         // s0 = half_w
			fmov w24, s0                            // w24 = f32(xscale)
			ucvtf s1, w9
			fadd s0, s0, s1                         // s0 = vp_x + half_w
			fmov w2, s0                             // w2 = f32(xoffset)

			mov x0, x19
			movi w1, r3d.GRAS_CL_VPORT_XOFFSET_0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_CL_VPORT_XSCALE_0
			mov w2, w24
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov w10, 0
			mov w11, w23
			ldr x12, [sp, frame.st_ptr]
			cbz x12, .vp_y_calc
			ldr w13, [x12, GfxDrawState.vp_w]
			ldr w14, [x12, GfxDrawState.vp_h]
			cbz w13, .vp_y_calc
			cbz w14, .vp_y_calc
			ldr w10, [x12, GfxDrawState.vp_y]
			mov w11, w14
		.vp_y_calc:
			ucvtf s0, w11
			movi w13, 0x3f000000                    // 0.5f
			fmov s1, w13
			fmul s0, s0, s1                         // s0 = half_h
			fmov w26, s0                            // w26 = f32(half_h)
			ucvtf s1, w10
			fadd s0, s0, s1                         // s0 = vp_y + half_h
			fmov w2, s0                             // w2 = f32(yoffset)

			mov x0, x19
			movi w1, r3d.GRAS_CL_VPORT_YOFFSET_0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_CL_VPORT_YSCALE_0
			eor w2, w26, 0x80000000                 // -half_h (top-down screen Y)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_CL_VPORT_ZOFFSET_0
			mov w2, 0                               // 0.0f
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_CL_VPORT_ZSCALE_0
			movi w2, 0x3f800000                     // 1.0f
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_CL_Z_CLAMP_MIN_0
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_CL_Z_CLAMP_MAX_0
			movi w2, 0x3f800000
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// Scissors: default TL=(0,0), BR=(width-1, height-1), or clamped GfxDrawState.sc_*
			mov w26, 0                              // tl_xy
			sub w9, w22, 1
			sub w10, w23, 1
			orr w24, w9, w10, lsl 16                // br_xy
			ldr x12, [sp, frame.st_ptr]
			cbz x12, .sc_emit
			ldr w13, [x12, GfxDrawState.sc_w]
			ldr w14, [x12, GfxDrawState.sc_h]
			cbz w13, .sc_emit
			cbz w14, .sc_emit
			ldr w11, [x12, GfxDrawState.sc_x]
			cmp w11, 0
			csel w11, wzr, w11, lt
			cmp w11, w9
			csel w11, w9, w11, hi
			ldr w15, [x12, GfxDrawState.sc_y]
			cmp w15, 0
			csel w15, wzr, w15, lt
			cmp w15, w10
			csel w15, w10, w15, hi
			orr w26, w11, w15, lsl 16               // tl_xy
			add w13, w11, w13
			sub w13, w13, 1
			cmp w13, w9
			csel w13, w9, w13, hi
			add w14, w15, w14
			sub w14, w14, 1
			cmp w14, w10
			csel w14, w10, w14, hi
			orr w24, w13, w14, lsl 16               // br_xy
		.sc_emit:
			mov x0, x19
			movi w1, r3d.GRAS_SC_WINDOW_SCISSOR_TL_OFFSET
			mov w2, w26
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_SC_WINDOW_SCISSOR_BR_OFFSET
			mov w2, w24
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_SC_VIEWPORT_SCISSOR_TL_0
			mov w2, w26
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_SC_VIEWPORT_SCISSOR_BR_0
			mov w2, w24
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_SC_SCREEN_SCISSOR_TL_0
			mov w2, w26
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_SC_SCREEN_SCISSOR_BR_0
			mov w2, w24
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// Triangle setup / cull mode (bits [1:0])
			ldr w9, [x20, GfxDrawDesc.cull_mode]
			and w9, w9, 3
			mov w2, 0
			cmp w9, 1
			mov w10, 2                              // CULL_BACK (bit 1)
			csel w2, w10, w2, eq
			cmp w9, 2
			mov w10, 1                              // CULL_FRONT (bit 0)
			csel w2, w10, w2, eq
			mov x0, x19
			movi w1, r3d.GRAS_SU_CNTL_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.GRAS_SU_CONSERVATIVE_RAS_CNTL_OFF
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.PC_DGEN_SU_CONSERVATIVE_RAS_CNTL
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.PC_RASTER_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.PC_RASTER_CNTL_V2_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.PC_POLYGON_MODE_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VPC_POLYGON_MODE2_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_UNKNOWN_8110_OFFSET
			mov w2, 2
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// 4. Disable unused shader stages (HS, DS, GS)
			mov x0, x19
			movi w1, r3d.SP_HS_CONFIG_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.HLSQ_HS_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_DS_CONFIG_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.HLSQ_DS_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_GS_CONFIG_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.HLSQ_GS_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// 5. Vertex Fetch & Decode (VFD): 1 interleaved VB, 2 or 3 vec4 float attrs -> r0, r1 [, r2]
			ldr w9, [sp, frame.nattrs]
			mov w2, 1
			orr w2, w2, w9, lsl 8                   // fetch_cnt = 1, decode_cnt = nattrs (2 or 3)
			mov x0, x19
			movi w1, r3d.VFD_CONTROL_0_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_CONTROL_1_OFFSET
			movi w2, 0xfcfcfcfc                     // all sysvals INVALID_REG
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_CONTROL_2_OFFSET
			movi w2, 0x0000fcfc
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_CONTROL_3_OFFSET
			movi w2, 0xfcfcfcfc
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_CONTROL_4_OFFSET
			mov w2, 0xfc
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_CONTROL_5_OFFSET
			mov w2, 0xfcfc
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_CONTROL_6_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_INDEX_OFFSET_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_INSTANCE_START_OFFSET_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// VFD_FETCH[0]: vertex buffer base, size, stride
			mov x0, x19
			movi w1, r3d.VFD_FETCH_0_BASE
			ldr x2, [x20, GfxDrawDesc.vb_gpu_va]
			bl pm4.emit_pkt4_reg2
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_FETCH_0_SIZE
			ldr w2, [x20, GfxDrawDesc.vb_size]
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_FETCH_0_STRIDE
			ldr w2, [x20, GfxDrawDesc.vb_stride]
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// VFD_DECODE[0]: idx=0, off=0, FMT6_32_32_32_32_FLOAT (0x82), FLOAT=1 -> r0.xyzw
			mov x0, x19
			movi w1, r3d.VFD_DECODE_0_INSTR
			movi w2, (r3d.FMT6_32_32_32_32_FLOAT << 20) | (1 << 30) | (1 << 31)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_DECODE_0_STEP_RATE
			mov w2, 1
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// VFD_DECODE[1]: idx=0, off=16, FMT6_32_32_32_32_FLOAT (0x82), FLOAT=1 -> r1.xyzw
			mov x0, x19
			movi w1, r3d.VFD_DECODE_1_INSTR
			movi w2, (16 << 5) | (r3d.FMT6_32_32_32_32_FLOAT << 20) | (1 << 30) | (1 << 31)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_DECODE_1_STEP_RATE
			mov w2, 1
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.VFD_DEST_CNTL_0
			mov w2, 0xf | (0 << 4)                  // r0.xyzw
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_DEST_CNTL_1
			mov w2, 0xf | (4 << 4)                  // r1.xyzw
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			ldr w9, [sp, frame.nattrs]
			cmp w9, 3
			b.ne .vfd_done
			// Optional 3rd vec4 vertex attribute (off=32 -> r2.xyzw = in_uv)
			mov x0, x19
			movi w1, r3d.VFD_DECODE_2_INSTR
			movi w2, (32 << 5) | (r3d.FMT6_32_32_32_32_FLOAT << 20) | (1 << 30) | (1 << 31)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_DECODE_2_STEP_RATE
			mov w2, 1
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VFD_DEST_CNTL_2
			mov w2, 0xf | (8 << 4)                  // r2.xyzw
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
		.vfd_done:

			// 6. Vertex Shader (SP_VS_*) + VPC Linkage (out_col=r3.xyzw @ loc 0..3, out_pos=r2.xyzw @ loc 4..7)
			ldr w9, [x20, GfxDrawDesc.vs_full_regs]
			and w2, w9, 0x3f
			lsl w2, w2, 7
			lsr w9, w9, 16
			and w9, w9, 0x7e                        // branchstack even-aligned (bits [19:14])
			orr w2, w2, w9, lsl 13
			movi w3, (1 << 20)                      // SP_VS_CTRL_REG0: MERGEDREGS(20), THREADMODE=MULTI(0)
			orr w2, w2, w3
			mov x0, x19
			movi w1, r3d.SP_VS_CTRL_REG0_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.SP_VS_OBJ_FIRST_EXEC_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_OBJ_START_OFFSET
			ldr x2, [x20, GfxDrawDesc.vs_gpu_va]
			bl pm4.emit_pkt4_reg2
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_PVT_MEM_PARAM_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_PVT_MEM_ADDR_OFFSET
			mov x2, 0
			bl pm4.emit_pkt4_reg2
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_PVT_MEM_SIZE_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_PVT_MEM_HW_STACK_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_VGPR_CONFIG_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_CONFIG_OFFSET
			mov w2, 0x100                           // ENABLED
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_INSTRLEN_OFFSET
			ldr w2, [x20, GfxDrawDesc.vs_instrlen]
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			ldr w2, [x20, GfxDrawDesc.vs_const_vec4s]
			add w2, w2, 3
			lsr w2, w2, 2                           // CONSTLEN shr=2 (units of 4 vec4s)
			and w2, w2, 0xff
			orr w2, w2, 0x100                       // HLSQ_VS_CNTL: constlen | ENABLED
			mov x0, x19
			movi w1, r3d.HLSQ_VS_CNTL_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// VS -> VPC outputs (matches ir3.asm IR3_REG_V0_BASE_VS = 12 [r3.x], disjoint from r0..r2 VFD inputs!):
			//   v4..v7   (clip_pos) = r4 (16), v8..v11  (loc 0..3)  = r5 (20),
			//   v12..v15 (loc 4..7) = r6 (24), v16..v19 (loc 8..11) = r7 (28),
			//   v20..v23 (loc 12..15) = r8 (32)
			//   nvars=4:  out[0]=r5(20)->loc0, out[1]=r4(16)->loc4
			//   nvars=8:  out[0]=r5(20)->loc0, out[1]=r6(24)->loc4, out[2]=r4(16)->loc8
			//   nvars=12: out[0]=r5(20)->loc0, out[1]=r6(24)->loc4, out[2]=r7(28)->loc8, out[3]=r4(16)->loc12
			//   nvars=16: out[0]=r5(20)->loc0, out[1]=r6(24)->loc4, out[2]=r7(28)->loc8, out[3]=r8(32)->loc12, out[4]=r4(16)->loc16
			ldr w3, [sp, frame.nvars]
			cmp w3, 4
			b.ne .vs_out_8
			mov x0, x19
			movi w1, r3d.SP_VS_OUT_0
			movi w2, (20 | (0xf << 8)) | ((16 | (0xf << 8)) << 16)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_VPC_DST_0
			mov w2, 0 | (4 << 8)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov w2, 2
			b .vs_prim_cntl
		.vs_out_8:
			mov x0, x19
			movi w1, r3d.SP_VS_OUT_0
			movi w2, (20 | (0xf << 8)) | ((24 | (0xf << 8)) << 16)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			ldr w3, [sp, frame.nvars]
			cmp w3, 8
			b.ne .vs_out_12
			mov x0, x19
			movi w1, r3d.SP_VS_OUT_1
			movi w2, 16 | (0xf << 8)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_VPC_DST_0
			movi w2, 0 | (4 << 8) | (8 << 16)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov w2, 3
			b .vs_prim_cntl
		.vs_out_12:
			ldr w3, [sp, frame.nvars]
			cmp w3, 12
			b.ne .vs_out_16
			mov x0, x19
			movi w1, r3d.SP_VS_OUT_1
			movi w2, (28 | (0xf << 8)) | ((16 | (0xf << 8)) << 16)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_VPC_DST_0
			movi w2, 0 | (4 << 8) | (8 << 16) | (12 << 24)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov w2, 4
			b .vs_prim_cntl
		.vs_out_16:
			mov x0, x19
			movi w1, r3d.SP_VS_OUT_1
			movi w2, (28 | (0xf << 8)) | ((32 | (0xf << 8)) << 16)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_OUT_1 + 1
			movi w2, 16 | (0xf << 8)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_VPC_DST_0
			movi w2, 0 | (4 << 8) | (8 << 16) | (12 << 24)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_VS_VPC_DST_0 + 1
			mov w2, 16
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov w2, 5
		.vs_prim_cntl:
			mov x0, x19
			movi w1, r3d.SP_VS_PRIMITIVE_CNTL_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// VPC / PC linkage (STRIDE = nvars + 4, POSLOC = nvars)
			mov x0, x19
			movi w1, r3d.PC_PRIMITIVE_CNTL_0_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VPC_PRIMITIVE_CNTL_0_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			ldr w3, [sp, frame.nvars]
			add w2, w3, 4
			orr w2, w2, w3, lsl 8
			orr w2, w2, 0xff << 16                  // STRIDE_IN_VPC=nvars+4, POSITIONLOC=nvars, PSIZELOC=0xff
			mov x0, x19
			movi w1, r3d.VPC_VS_PACK_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			ldr w3, [sp, frame.nvars]
			add w2, w3, 4                           // STRIDE_IN_VPC=nvars+4
			mov x0, x19
			movi w1, r3d.PC_VS_OUT_CNTL_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VPC_VS_CLIP_CNTL_OFFSET
			movi w2, 0x00ffff00                     // CLIP_MASK=0, DIST03=0xff, DIST47=0xff
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VPC_VS_CLIP_CNTL_V2_OFFSET
			movi w2, 0x00ffff00
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_VS_CL_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VPC_VS_LAYER_CNTL_OFFSET
			movi w2, 0x00ffffff                     // LAYERLOC=0xff, VIEWLOC=0xff, SHADINGRATELOC=0xff
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VPC_VS_LAYER_CNTL_V2_OFFSET
			movi w2, 0x00ffffff
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_VS_LAYER_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VPC_CNTL_0_OFFSET
			ldr w3, [sp, frame.nvars]
			movi w2, (0xff << 8) | (1 << 16) | (0xff << 24)
			orr w2, w2, w3                          // NUMNONPOSVAR=nvars, VARYING=1
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.PC_PS_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VPC_VARYING_INTERP_0
			mov w2, 0                               // smooth perspective interpolation for loc 0..15
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VPC_VARYING_PS_REPL_0
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			ldr w3, [sp, frame.nvars]
			mov w2, -1
			lsl w2, w2, w3                          // enable varying locs 0..nvars-1 (0xfffffff0 / 0xffffff00 / 0xfffff000)
			mov x0, x19
			movi w1, r3d.VPC_VAR_DISABLE_0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VPC_VAR_DISABLE_0 + 1
			movi w2, 0xffffffff
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VPC_VAR_DISABLE_0 + 2
			movi w2, 0xffffffff
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VPC_VAR_DISABLE_0 + 3
			movi w2, 0xffffffff
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.VPC_SO_DISABLE_OFFSET
			mov w2, 1
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// 7. Fragment Shader (SP_FS_*, HLSQ_CONTROL_*, GRAS_CNTL, RB_RENDER_CONTROL0)
			ldr w9, [x20, GfxDrawDesc.fs_full_regs]
			and w2, w9, 0x3f
			lsl w2, w2, 7
			lsr w9, w9, 16
			and w9, w9, 0x7e                        // branchstack even-aligned (bits [19:14])
			orr w2, w2, w9, lsl 13
			movi w3, (1 << 31) | (1 << 24) | (1 << 22) | (1 << 20)  // MERGEDREGS | UNK24 | VARYING | THREAD128
			orr w2, w2, w3
			mov x0, x19
			movi w1, r3d.SP_FS_CTRL_REG0_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			mov x0, x19
			movi w1, r3d.SP_FS_OBJ_FIRST_EXEC_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_FS_OBJ_START_OFFSET
			ldr x2, [x20, GfxDrawDesc.fs_gpu_va]
			bl pm4.emit_pkt4_reg2
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_FS_PVT_MEM_PARAM_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_FS_PVT_MEM_ADDR_OFFSET
			mov x2, 0
			bl pm4.emit_pkt4_reg2
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_FS_PVT_MEM_SIZE_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_FS_PVT_MEM_HW_STACK_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_FS_VGPR_CONFIG_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_PS_ALIASED_COMPONENTS_CTRL
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_PS_ALIASED_COMPONENTS
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.HLSQ_FS_UNKNOWN_A9AA_OFFSET
			mov w2, 0                               // fs_disable = false
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_FS_PREFETCH_CNTL_OFFSET
			movi w2, (0x1ff << 6) | (0x1ff << 16)   // A7xx CONSTSLOTID=0x1ff, CONSTSLOTID4COORD=0x1ff
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.HLSQ_UNKNOWN_A9AE_OFFSET
			movi w2, 2 | (1 << 8) | (1 << 9)        // sysval_regs_count=2 (r0.xy ij) | UNK8 | UNK9
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			ldr w9, [sp, frame.tcnt]
			mov w2, 0x100                           // ENABLED
			orr w2, w2, w9, lsl 9                   // NTEX = tex_count
			orr w2, w2, w9, lsl 17                  // NSAMP = tex_count
			mov x0, x19
			movi w1, r3d.SP_FS_CONFIG_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// Optional TPL1 FS texture & sampler descriptors (when ext != 0 && tex_count > 0)
			ldr w9, [sp, frame.tcnt]
			cbz w9, .fs_tex_done
			mov x0, x19
			ldr x1, [sp, frame.ext_ptr]
			bl emit_tex_state
			and x25, x25, x0
		.fs_tex_done:
			mov x0, x19
			movi w1, r3d.SP_FS_INSTRLEN_OFFSET
			ldr w2, [x20, GfxDrawDesc.fs_instrlen]
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			ldr w2, [x20, GfxDrawDesc.fs_const_vec4s]
			add w2, w2, 3
			lsr w2, w2, 2                           // CONSTLEN shr=2 (units of 4 vec4s)
			and w2, w2, 0xff
			orr w2, w2, 0x100                       // HLSQ_FS_CNTL: constlen | ENABLED
			mov x0, x19
			movi w1, r3d.HLSQ_FS_CNTL_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// FS barycentric interpolation inputs: IJ_PERSP_PIXEL in r0.x:r0.y!
			mov x0, x19
			movi w1, r3d.HLSQ_FS_CNTL_0_OFFSET
			mov w2, 1 | (1 << 1)                    // THREAD128 | VARYINGS
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.HLSQ_CONTROL_1_REG_OFFSET
			mov w2, 7                               // A7xx prim_alloc_threshold = 7
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.HLSQ_CONTROL_2_REG_OFFSET
			movi w2, 0xfcfcfcfc
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.HLSQ_CONTROL_3_REG_OFFSET
			movi w2, 0xfcfcfc00                     // IJ_PERSP_PIXEL = r0.x (0), others INVALID
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.HLSQ_CONTROL_4_REG_OFFSET
			movi w2, 0xfcfcfcfc
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.HLSQ_CONTROL_5_REG_OFFSET
			mov w2, 0xfcfc
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_CNTL_OFFSET
			mov w2, 1                               // IJ_PERSP_PIXEL = 1
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_RENDER_CONTROL0_OFFSET
			mov w2, 1 | (1 << 10)                   // IJ_PERSP_PIXEL | UNK10 (enable_varyings)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_RENDER_CONTROL1_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// 8. Color Output (MRT0 = linear RGBA8/BGRA8/R32_UINT, or disabled for depth-only)
			mov x0, x19
			movi w1, r3d.SP_FS_OUTPUT_CNTL0_OFFSET
			movi w2, 0xfcfcfc00                     // DEPTH/SAMPMASK/STENCILREF = INVALID
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_FS_OUTPUT_CNTL0_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			ldr w9, [sp, frame.cswap]
			cmp w9, -1
			b.ne .mrt0_enabled

			// Depth-only pass (GPU_COLOR_NONE): 0 MRTs, color write disabled
			mov x0, x19
			movi w1, r3d.SP_FS_OUTPUT_CNTL1_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_FS_OUTPUT_CNTL1_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_FS_RENDER_COMPONENTS_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_RENDER_COMPONENTS_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_BLEND_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_BLEND_CNTL_OFFSET
			movi w2, 0xffff << 16
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_MRT_CONTROL_0
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_MRT_BUF_INFO_0
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			b .mrt0_done

		.mrt0_enabled:
			// Check if MRT1 is active in GfxDrawState
			mov w24, 0                              // w24 = mrt1_fmt (0 = single RT)
			ldr x12, [sp, frame.st_ptr]
			cbz x12, .mrt_cnt_ok
			ldr w24, [x12, GfxDrawState.mrt1_fmt]
		.mrt_cnt_ok:
			mov w2, 1                               // 1 MRT
			cmp w24, 0
			mov w10, 2                              // 2 MRTs
			csel w2, w10, w2, ne
			mov x0, x19
			movi w1, r3d.SP_FS_OUTPUT_CNTL1_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov w2, 1
			cmp w24, 0
			mov w10, 2
			csel w2, w10, w2, ne
			mov x0, x19
			movi w1, r3d.RB_FS_OUTPUT_CNTL1_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// Compute render components mask: RT0[3:0] | RT1[7:4]
			ldr w9, [sp, frame.cswap]
			mov w26, 0xf                            // RT0 RGBA
			cmp w9, 3
			mov w10, 0x1                            // RT0 R only for R32_UINT
			csel w26, w10, w26, eq
			cbz w24, .rc_ok
			mov w10, 0xf0                           // RT1 RGBA
			cmp w24, 5
			mov w11, 0x10                           // RT1 R only for R32_UINT
			csel w10, w11, w10, eq
			orr w26, w26, w10
		.rc_ok:
			mov x0, x19
			movi w1, r3d.SP_FS_RENDER_COMPONENTS_OFFSET
			mov w2, w26
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_RENDER_COMPONENTS_OFFSET
			mov w2, w26
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.SP_FS_OUTPUT_0
			mov w2, 4                               // r1.x (full-precision vec4 RGBA or R32_UINT output)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			ldr w9, [sp, frame.cswap]
			mov w2, r3d.FMT6_8_8_8_8_UNORM
			cmp w9, 3
			mov w10, FMT6_32_UINT | SP_FS_MRT_COLOR_UINT // FMT6_32_UINT | COLOR_UINT (0x24b)
			csel w2, w10, w2, eq
			mov x0, x19
			movi w1, r3d.SP_FS_MRT_0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// Blend state on MRT0 (disabled when blend == 0 or MRT0 is integer R32_UINT)
			mov w26, 0                              // w26 = effective blend mode (0..3)
			ldr w9, [sp, frame.cswap]
			cmp w9, 3
			b.eq .blend_ok
			ldr x12, [sp, frame.st_ptr]
			cbz x12, .blend_ok
			ldr w26, [x12, GfxDrawState.blend]
		.blend_ok:
			mov w2, 1 << 8                          // SP_BLEND_CNTL.UNK8 (independent MRT blend)
			cmp w26, 0
			mov w10, (1 << 8) | 1                   // UNK8 | ENABLE_BLEND bit 0 for MRT0
			csel w2, w10, w2, ne
			mov x0, x19
			movi w1, r3d.SP_BLEND_CNTL_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			movi w2, (0xffff << 16) | (1 << 8)      // sample_mask = 0xffff | INDEPENDENT_BLEND
			cmp w26, 0
			orr w10, w2, 1                          // ENABLE_BLEND bit 0 for MRT0
			csel w2, w10, w2, ne
			mov x0, x19
			movi w1, r3d.RB_BLEND_CNTL_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			ldr w9, [sp, frame.cswap]
			mov w2, 0xf << 7                        // COMPONENT_ENABLE = 0xf (RGBA)
			cmp w9, 3
			mov w10, 0x1 << 7                       // COMPONENT_ENABLE = 0x1 (R) for R32_UINT
			csel w2, w10, w2, eq
			cmp w26, 0
			orr w10, w2, 3                          // BLEND(0) | BLEND2(1)
			csel w2, w10, w2, ne
			mov x0, x19
			movi w1, r3d.RB_MRT_CONTROL_0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			// RB_MRT_BLEND_CONTROL_0: ALPHA=0x07010706, PREMUL=0x07010701, ADDITIVE=0x01010106
			mov w2, 0
			cmp w26, 1
			b.ne .bl_premul
			movi w2, 0x07010706
			b .bl_emit
		.bl_premul:
			cmp w26, 2
			b.ne .bl_add
			movi w2, 0x07010701
			b .bl_emit
		.bl_add:
			cmp w26, 3
			b.ne .bl_emit
			movi w2, 0x01010106
		.bl_emit:
			mov x0, x19
			movi w1, r3d.RB_MRT_BLEND_CONTROL_0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_MRT_BUF_INFO_0
			ldr w9, [sp, frame.cswap]
			cmp w9, 3
			b.eq .mrt_r32u
			mov w2, r3d.FMT6_8_8_8_8_UNORM          // LINEAR, COLOR_SWAP[14:13] (0=RGBA8, 1=BGRA8)
			orr w2, w2, w9, lsl 13
			b .mrt_set_buf
		.mrt_r32u:
			mov w2, FMT6_32_UINT                    // FMT6_32_UINT, LINEAR, swap=0
		.mrt_set_buf:
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_MRT_PITCH_0
			ldr w2, [x20, GfxDrawDesc.color_pitch]
			lsr w2, w2, 6                           // pitch in 64-byte units
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_MRT_ARRAY_PITCH_0
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_MRT_BASE_0
			ldr x2, [x20, GfxDrawDesc.color_gpu_va]
			bl pm4.emit_pkt4_reg2
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_MRT_BASE_GMEM_0
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			// Optional MRT1 (e.g. R32_UINT object-ID picking or RGBA8/BGRA8 secondary RT -> FS r2.xyzw)
			cbz w24, .mrt0_done
			mov x0, x19
			movi w1, SP_FS_OUTPUT_1
			mov w2, 8                               // r2.x
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov w2, r3d.FMT6_8_8_8_8_UNORM
			cmp w24, 5
			mov w10, FMT6_32_UINT | SP_FS_MRT_COLOR_UINT
			csel w2, w10, w2, eq
			mov x0, x19
			movi w1, SP_FS_MRT_1
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov w2, 0xf << 7
			cmp w24, 5
			mov w10, 0x1 << 7
			csel w2, w10, w2, eq
			mov x0, x19
			movi w1, RB_MRT_CONTROL_1
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, RB_MRT_BLEND_CONTROL_1
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov w2, r3d.FMT6_8_8_8_8_UNORM
			cmp w24, 2
			orr w10, w2, 1 << 13                    // BGRA8 swap
			csel w2, w10, w2, eq
			cmp w24, 5
			mov w10, FMT6_32_UINT
			csel w2, w10, w2, eq
			mov x0, x19
			movi w1, RB_MRT_BUF_INFO_1
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			ldr x12, [sp, frame.st_ptr]
			ldr w2, [x12, GfxDrawState.mrt1_pitch]
			lsr w2, w2, 6
			mov x0, x19
			movi w1, RB_MRT_PITCH_1
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, RB_MRT_ARRAY_PITCH_1
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			ldr x12, [sp, frame.st_ptr]
			ldr x2, [x12, GfxDrawState.mrt1_gpu_va]
			mov x0, x19
			movi w1, RB_MRT_BASE_1
			bl pm4.emit_pkt4_reg2
			and x25, x25, x0
			mov x0, x19
			movi w1, RB_MRT_BASE_GMEM_1
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
		.mrt0_done:

			// 9. Optional Hardware Z32_FLOAT Depth Buffer (FUNC_LESS + Z write)
			mov x0, x19
			movi w1, r3d.RB_STENCIL_CONTROL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_SU_STENCIL_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_DEPTH_PLANE_CNTL_OFFSET
			mov w2, 0                               // EARLY_Z
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_SU_DEPTH_PLANE_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0

			ldr x9, [x20, GfxDrawDesc.depth_gpu_va]
			cbz x9, .no_depth

			// Depth enabled: Z_TEST_ENABLE | (z_write << 1) | (zfunc << 2) | Z_READ_ENABLE
			mov w9, r3d.FUNC_LESS
			mov w10, 1                              // Z_WRITE_ENABLE default ON
			ldr x12, [sp, frame.st_ptr]
			cbz x12, .z_cntl_emit
			ldr w11, [x12, GfxDrawState.depth_write]
			cmp w11, 2                              // DepthWrite.OFF
			csel w10, wzr, w10, eq
			ldr w11, [x12, GfxDrawState.depth_cmp]
			cmp w11, 2
			mov w13, r3d.FUNC_LEQUAL
			csel w9, w13, w9, eq
			cmp w11, 3
			mov w13, r3d.FUNC_GREATER
			csel w9, w13, w9, eq
			cmp w11, 4
			mov w13, r3d.FUNC_GEQUAL
			csel w9, w13, w9, eq
			cmp w11, 5
			mov w13, r3d.FUNC_EQUAL
			csel w9, w13, w9, eq
			cmp w11, 6
			mov w13, r3d.FUNC_ALWAYS
			csel w9, w13, w9, eq
			cmp w11, 7
			mov w13, r3d.FUNC_NEVER
			csel w9, w13, w9, eq
		.z_cntl_emit:
			mov w2, 1 | (1 << 6)                    // Z_TEST_ENABLE | Z_READ_ENABLE
			orr w2, w2, w10, lsl 1
			orr w2, w2, w9, lsl 2
			mov x0, x19
			movi w1, r3d.RB_DEPTH_CNTL_OFFSET
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_SU_DEPTH_CNTL_OFFSET
			mov w2, 1
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_DEPTH_BUFFER_INFO_OFFSET
			mov w2, r3d.DEPTH6_32 | (3 << 5)        // A7xx Z32_FLOAT + TILE6_3 (macrotiled; HW depth requires TILE6_3)
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_SU_DEPTH_BUFFER_INFO_OFFSET
			mov w2, r3d.DEPTH6_32
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_DEPTH_BUFFER_PITCH_OFFSET
			ldr w2, [x20, GfxDrawDesc.depth_pitch]
			lsr w2, w2, 6
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_DEPTH_BUFFER_ARRAY_PITCH_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_DEPTH_BUFFER_BASE_OFFSET
			ldr x2, [x20, GfxDrawDesc.depth_gpu_va]
			bl pm4.emit_pkt4_reg2
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_DEPTH_BUFFER_BASE_GMEM_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			b .depth_done
		.no_depth:
			mov x0, x19
			movi w1, r3d.RB_DEPTH_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_SU_DEPTH_CNTL_OFFSET
			mov w2, 0
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.RB_DEPTH_BUFFER_INFO_OFFSET
			mov w2, r3d.DEPTH6_NONE
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
			mov x0, x19
			movi w1, r3d.GRAS_SU_DEPTH_BUFFER_INFO_OFFSET
			mov w2, r3d.DEPTH6_NONE
			bl pm4.emit_pkt4_reg1
			and x25, x25, x0
		.depth_done:

			// 10. Upload optional VS & FS constants
			ldr w5, [x20, GfxDrawDesc.vs_const_upload_vec4s]
			cbz w5, .no_vs_c
			mov x0, x19
			mov w1, r3d.CP_LOAD_STATE6_GEOM
			mov w2, r3d.SB6_VS_SHADER
			mov w3, 0
			ldr x4, [x20, GfxDrawDesc.vs_consts_ptr]
			bl pm4.emit_load_state6_stage
			and x25, x25, x0
		.no_vs_c:
			ldr w5, [x20, GfxDrawDesc.fs_const_upload_vec4s]
			cbz w5, .no_fs_c
			mov x0, x19
			mov w1, pm4r.CP_LOAD_STATE6_FRAG
			mov w2, r3d.SB6_FS_SHADER
			mov w3, 0
			ldr x4, [x20, GfxDrawDesc.fs_consts_ptr]
			bl pm4.emit_load_state6_stage
			and x25, x25, x0
		.no_fs_c:

			// 11. Issue Hardware 3D Draw: CP_DRAW_INDX_OFFSET (indexed DMA or non-indexed AUTO_INDEX)
			ldr x4, [x20, GfxDrawDesc.ib_gpu_va]
			cbnz x4, .draw_indexed
			mov x0, x19
			movi w1, r3d.DI_PT_TRILIST | (r3d.DI_SRC_SEL_AUTO_INDEX << 6) | (r3d.DI_VIS_IGNORE << 8)
			mov w2, 1                               // 1 instance
			ldr w3, [x20, GfxDrawDesc.vertex_count]
			bl pm4.emit_draw_indx_offset
			and x25, x25, x0
			b .post_draw
		.draw_indexed:
			mov x0, x19
			ldr w9, [x20, GfxDrawDesc.cull_mode]
			movi w1, r3d.DI_PT_TRILIST | (r3d.DI_SRC_SEL_DMA << 6) | (r3d.DI_VIS_IGNORE << 8) | (r3d.DI_INDEX_SIZE_32 << 10)
			tst w9, GFX_FLAG_IDX16
			b.eq .idx_32
			movi w1, r3d.DI_PT_TRILIST | (r3d.DI_SRC_SEL_DMA << 6) | (r3d.DI_VIS_IGNORE << 8) | (r3d.DI_INDEX_SIZE_16 << 10)
		.idx_32:
			mov w2, 1
			ldr w3, [x20, GfxDrawDesc.vertex_count]
			mov w5, w3                              // max_indices = index_count
			bl pm4.emit_draw_indx_offset_dma
			and x25, x25, x0

		.post_draw:
			// 12. Flush RB CCU color & depth caches to sysmem + WMW + WFI (skippable via GFX_FLAG_NO_FLUSH!)
			ldr w9, [x20, GfxDrawDesc.cull_mode]
			tst w9, GFX_FLAG_NO_FLUSH
			b.ne .skip_post_flush

			ldr w11, [sp, frame.cswap]
			cmp w11, -1
			b.eq .no_fl_col
			mov x0, x19
			mov w1, pm4r.CCU_FLUSH_COLOR
			bl pm4.emit_event_write7_bare
			and x25, x25, x0
		.no_fl_col:
			ldr x9, [x20, GfxDrawDesc.depth_gpu_va]
			cbz x9, .no_fl_dep
			mov x0, x19
			mov w1, pm4r.CCU_FLUSH_DEPTH
			bl pm4.emit_event_write7_bare
			and x25, x25, x0
		.no_fl_dep:
			mov x0, x19
			bl pm4.emit_wait_mem_writes
			and x25, x25, x0

			mov x0, x19
			bl pm4.emit_wait_for_idle
			and x25, x25, x0
		.skip_post_flush:

			cbz x25, .fail
			mov x0, 1
			b .done

		.fail:
			str x27, [x19, pm4.Pm4Stream.dwords]
		.ret_zero:
			mov x0, 0
		.done:
		end
		ret

		// emit_draw_fast(x0=Pm4Stream*, x1=GfxDrawDesc*) -> x0=1 ok / 0 overflow or invalid (atomic)
		// Ultra-fast mid-pass draw for same-pipeline meshes: emits ONLY VB + VS/FS constants + CP_DRAW_INDX_OFFSET!
		// ZERO WFIs, ZERO CCU/UCHE/HLSQ flushes, ~16..36 dwords instead of 300+ dwords!
	emit_draw_fast:
		frame save x30, x19..x22, locals(vb_regs: u32[4]) align 16
			cbz x0, .f_zero
			cbz x1, .f_zero
			mov x19, x0
			mov x20, x1
			ldr x21, [x19, pm4.Pm4Stream.dwords]
			ldr w9, [x20, GfxDrawDesc.vertex_count]
			cbz w9, .f_fail
			ldr x9, [x20, GfxDrawDesc.vb_gpu_va]
			cbz x9, .f_fail
			mov x22, 1

			// 1. Batched VFD_FETCH_0_BASE[0..1], SIZE, STRIDE (0xa010..0xa013 -> 1 PKT4 = 5 dwords!)
			str w9,  [sp, frame.vb_regs + 0]
			lsr x9, x9, 32
			str w9,  [sp, frame.vb_regs + 4]
			ldr w9,  [x20, GfxDrawDesc.vb_size]
			str w9,  [sp, frame.vb_regs + 8]
			ldr w9,  [x20, GfxDrawDesc.vb_stride]
			str w9,  [sp, frame.vb_regs + 12]
			mov x0, x19
			movi w1, r3d.VFD_FETCH_0_BASE
			add x2, sp, frame.vb_regs
			mov w3, 4
			bl pm4.emit_pkt4_regs
			and x22, x22, x0

			// 2. Upload VS constants if requested
			ldr w5, [x20, GfxDrawDesc.vs_const_upload_vec4s]
			cbz w5, .f_no_vsc
			mov x0, x19
			mov w1, r3d.CP_LOAD_STATE6_GEOM
			mov w2, r3d.SB6_VS_SHADER
			mov w3, 0
			ldr x4, [x20, GfxDrawDesc.vs_consts_ptr]
			bl pm4.emit_load_state6_stage
			and x22, x22, x0
		.f_no_vsc:
			// 3. Upload FS constants if requested
			ldr w5, [x20, GfxDrawDesc.fs_const_upload_vec4s]
			cbz w5, .f_no_fsc
			mov x0, x19
			mov w1, r3d.CP_LOAD_STATE6_FRAG
			mov w2, r3d.SB6_FS_SHADER
			mov w3, 0
			ldr x4, [x20, GfxDrawDesc.fs_consts_ptr]
			bl pm4.emit_load_state6_stage
			and x22, x22, x0
		.f_no_fsc:
			// 4. CP_DRAW_INDX_OFFSET (indexed DMA 16/32-bit or non-indexed AUTO_INDEX)
			ldr x4, [x20, GfxDrawDesc.ib_gpu_va]
			cbnz x4, .f_idx
			mov x0, x19
			movi w1, r3d.DI_PT_TRILIST | (r3d.DI_SRC_SEL_AUTO_INDEX << 6) | (r3d.DI_VIS_IGNORE << 8)
			mov w2, 1
			ldr w3, [x20, GfxDrawDesc.vertex_count]
			bl pm4.emit_draw_indx_offset
			and x22, x22, x0
			b .f_chk
		.f_idx:
			mov x0, x19
			ldr w9, [x20, GfxDrawDesc.cull_mode]
			movi w1, r3d.DI_PT_TRILIST | (r3d.DI_SRC_SEL_DMA << 6) | (r3d.DI_VIS_IGNORE << 8) | (r3d.DI_INDEX_SIZE_32 << 10)
			tst w9, GFX_FLAG_IDX16
			b.eq .f_idx32
			movi w1, r3d.DI_PT_TRILIST | (r3d.DI_SRC_SEL_DMA << 6) | (r3d.DI_VIS_IGNORE << 8) | (r3d.DI_INDEX_SIZE_16 << 10)
		.f_idx32:
			mov w2, 1
			ldr w3, [x20, GfxDrawDesc.vertex_count]
			mov w5, w3
			bl pm4.emit_draw_indx_offset_dma
			and x22, x22, x0
		.f_chk:
			cbz x22, .f_fail
			mov x0, 1
			b .f_done
		.f_fail:
			str x21, [x19, pm4.Pm4Stream.dwords]
		.f_zero:
			mov x0, 0
		.f_done:
		end
		ret

		// emit_end_pass(x0=Pm4Stream*, w1=has_color, w2=has_depth) -> x0=1 ok / 0 overflow (atomic)
		// Emits pass-end RB CCU flush (color/depth as active) + WMW + WFI ONCE per render pass!
	emit_end_pass:
		frame save x30, x19..x22 align 16
			cbz x0, .e_zero
			mov x19, x0
			mov w20, w1
			mov w21, w2
			ldr x22, [x19, pm4.Pm4Stream.dwords]
			mov x0, x19
			mov x1, 6
			bl pm4.reserve_words
			cbz x0, .e_fail
			cbz w20, .e_no_col
			mov x0, x19
			mov w1, pm4r.CCU_FLUSH_COLOR
			bl pm4.emit_event_write7_bare
			cbz x0, .e_fail
		.e_no_col:
			cbz w21, .e_no_dep
			mov x0, x19
			mov w1, pm4r.CCU_FLUSH_DEPTH
			bl pm4.emit_event_write7_bare
			cbz x0, .e_fail
		.e_no_dep:
			mov x0, x19
			bl pm4.emit_wait_mem_writes
			cbz x0, .e_fail
			mov x0, x19
			bl pm4.emit_wait_for_idle
			cbz x0, .e_fail
			mov x0, 1
			b .e_done
		.e_fail:
			str x22, [x19, pm4.Pm4Stream.dwords]
		.e_zero:
			mov x0, 0
		.e_done:
		end
		ret

		// emit_memcpy(x0=Pm4Stream*, x1=dst_gpu_va, x2=src_gpu_va, w3=num_dwords) -> x0=1 ok / 0 fail (atomic)
		// Emits Adreno PM4 CP_MEMCPY (opcode 0x75): [dw_count, src_lo, src_hi, dst_lo, dst_hi] (6 dwords total).
	emit_memcpy:
		frame save x30, x19..x22 align 16
			cbz x0, .m_zero
			cbz x1, .m_zero
			cbz x2, .m_zero
			cbz w3, .m_zero
			tst x1, 3
			b.ne .m_zero
			tst x2, 3
			b.ne .m_zero
			mov x19, x0
			mov x20, x1                 // dst_gpu_va
			mov x21, x2                 // src_gpu_va
			mov w22, w3                 // num_dwords
			mov x1, 6
			bl pm4.reserve_words
			cbz x0, .m_zero
			mov w0, pm4r.CP_MEMCPY
			mov w1, 5
			bl pm4.pkt7_hdr
			mov w1, w0
			mov x0, x19
			bl pm4.push_word
			mov x0, x19
			mov w1, w22
			bl pm4.push_word
			mov x0, x19
			mov w1, w21
			bl pm4.push_word
			mov x0, x19
			lsr x1, x21, 32
			bl pm4.push_word
			mov x0, x19
			mov w1, w20
			bl pm4.push_word
			mov x0, x19
			lsr x1, x20, 32
			bl pm4.push_word
			mov x0, 1
			b .m_done
		.m_zero:
			mov x0, 0
		.m_done:
		end
		ret

	end
end
