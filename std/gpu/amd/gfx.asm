// std/gpu/amd/gfx.asm — Layer 1: Freestanding AMD RDNA 2 (GFX10.3) Hardware 3D Rasterizer (Dual-Arch sysv_x64 + aapcs64)
// Dependencies: Layer 0 (pm4_regs.asm, gfx10_regs.asm, gfx10_3d_regs.asm), Layer 1 (pm4.asm).
// Zero OS/kernel dependencies, zero hidden allocations, 0 bytes emitted on import, pin-safe.
// Drives the GFX10.3 fixed-function 3D rasterizer directly on AMDGPU_HW_IP_GFX:
//   Legacy Wave32 VS (vertex_id * stride + attr_off global_load, exp param0..2 + exp pos0 done)
//   -> PA/SC (hardware clipping, perspective divide, viewport transform, triangle setup, culling)
//   -> Wave32 PS (hardware v_interp_p1/p2_f32 perspective barycentrics, exp mrt0 32_ABGR done vm)
//   -> CB MRT0 (256B-aligned linear color target, see contract below) + optional DB Z32_FLOAT (64KB_Z) depth test!
// All routines are contract-verified by sapphire check --target sysv_x64,aapcs64.
//
// Color attachment MRT0 contract (AmdGfxDrawDesc.color_swap selects a row of the color_formats table):
//   Inputs     : color_gpu_va (256B-aligned), width/height (1..16384), optional color_pitch (explicit
//                256B-aligned row stride in bytes; 0 = align256(width << log2(bpp))).
//   Encodings  : CB_COLOR0_BASE = color_gpu_va >> 8 (BASE_EXT = >> 40), CB_COLOR0_VIEW/ATTRIB/ATTRIB3 =
//                0 / 0 / MIP0_DEPTH(1) | RESOURCE_2D | RESOURCE_LEVEL, CB_COLOR0_DCC_CONTROL = 0,
//                CB_COLOR0_ATTRIB2 = ((pitch_bytes >> log2(bpp)) - 1) << 14 | (height - 1), and
//                CB_COLOR0_INFO / SPI_SHADER_COL_FORMAT / CB_TARGET_MASK / CB_SHADER_MASK /
//                SX_PS_DOWNCONVERT / SX_BLEND_OPT_EPSILON / blend gating straight from color_formats.
//   PS export  : 32_R for R32_UINT, 32_ABGR for R32F/RGBA32F, FP16_ABGR otherwise.
//                CB_TARGET_MASK excludes channels suppressed by draw_flags; CB_SHADER_MASK does not.
//   Constraints: linear 2D, single-sample, one mip level, no DCC/CMASK/FMASK metadata (pm4_verify
//                rejects those bits); (pitch_bytes >> log2(bpp)) <= 16384 bounds the row (R8 rows are
//                byte-granular, so widths round up to 256 pixels); AMD_GFX_DRAW_CLEAR_COLOR is a CP-DMA
//                dword fill. Bifrost encodes sRGB/SNORM and handles wider clear patterns separately.

module_version 1, 0, 0

import "pm4_regs.asm" as apm4r
import "gfx10_regs.asm" as ag10r
import "gfx10_3d_regs.asm" as ag3d
import "pm4.asm" as apm4

// Caller-owned AMD RDNA 2 Hardware 3D Draw Descriptor (128 bytes)
struct AmdGfxDrawDesc
	color_gpu_va:        u64    // +0   256B-aligned linear RGBA8/BGRA8 render target GPU VA
	width:               u32    // +8   width in pixels (1..16384)
	height:              u32    // +12  height in pixels (1..16384)
	depth_gpu_va:        u64    // +16  0 = depth disabled, nonzero = 64 KiB-aligned Z32_FLOAT (SW_64KB_Z) VA
	vs_gpu_va:           u64    // +24  256B-aligned Wave32 VS RDNA2 code GPU VA
	vs_vgprs:            u32    // +32  VS VGPR count (<vs>.FULLREGS, 8..256)
	vs_num_params:       u32    // +36  VS param export count (<vs>.CONSTVEC4S, 1..4)
	vs_unif_gpu_va:      u64    // +40  optional 4B-aligned VS uniform buffer GPU VA (s[4:5])
	fs_gpu_va:           u64    // +48  256B-aligned Wave32 FS RDNA2 code GPU VA
	fs_vgprs:            u32    // +56  FS VGPR count (<fs>.FULLREGS, 8..256)
	cull_mode:           u32    // +60  0=none, 1=cull_back, 2=cull_front
	fs_unif_gpu_va:      u64    // +64  optional 4B-aligned FS uniform buffer GPU VA (s[4:5])
	vb_gpu_va:           u64    // +72  4B-aligned vertex buffer GPU VA (s[0:1])
	vb_stride:           u32    // +80  bytes per vertex (s2, e.g. 32 for pos+col, 48 for pos+col+uv)
	vertex_count:        u32    // +84  vertex count for DRAW_INDEX_AUTO (>= 3)
	color_swap:          u32    // +88  AMD_GFX_COLOR_* selector (0xffffffff = none)
	color_pitch:         u32    // +92  optional explicit 256B-aligned row stride in bytes (0 = align256(width * bpp))
	fs_tex_table_gpu_va: u64    // +96  optional 16B-aligned FS T#/S# descriptor table GPU VA (s[0:1], 48B/slot)
	idx_gpu_va:          u64    // +104 optional 1B/2B/4B-aligned index buffer GPU VA (used when idx_type != 0)
	idx_type:            u32    // +112 0=auto/non-indexed, 1=u16 (DRAW_INDEX_2), 2=u32 (DRAW_INDEX_2), 3=u8 (DRAW_INDEX_2)
	draw_flags:          u32    // +116 bit0=NO_CLEAR_STATE, bit1=NO_FLUSH, bit2=CLEAR_COLOR, bit3=CLEAR_DEPTH
	clear_color:         u32    // +120 GPU CP-DMA clear color (used when draw_flags & CLEAR_COLOR)
	clear_depth:         u32    // +124 GPU CP-DMA clear depth u32 bits (used when draw_flags & CLEAR_DEPTH)
end
assert AmdGfxDrawDesc.SIZE == 128
assert AmdGfxDrawDesc.vs_gpu_va == 24
assert AmdGfxDrawDesc.fs_gpu_va == 48
assert AmdGfxDrawDesc.vb_gpu_va == 72
assert AmdGfxDrawDesc.color_pitch == 92
assert AmdGfxDrawDesc.fs_tex_table_gpu_va == 96
assert AmdGfxDrawDesc.idx_gpu_va == 104
assert AmdGfxDrawDesc.clear_color == 120

AMD_GFX_IDX_NONE            = 0 // advise:ignore enum-opportunity
AMD_GFX_IDX_U16             = 1
AMD_GFX_IDX_U32             = 2
AMD_GFX_IDX_U8              = 3

// AmdGfxDrawDesc.color_swap selectors (linear 2D targets, 256B-aligned base, 256B-aligned row
// pitch, no DCC/CMASK/FMASK metadata): 0 RGBA8, 1 BGRA8, 2 RGBA16F, 3 R32_UINT,
// 4 R32F (32-bit IEEE-754 float, single channel, 4 bytes/pixel),
// 5 RGBA32F, 6 RG16F, 7 R8 UNORM, 8 RGBA8 sRGB, 9 RGBA8 SNORM,
// 10 RGB10A2 UNORM, 11 R11G11B10F, AMD_GFX_COLOR_NONE (GPU_COLOR_NONE) = depth-only pass with no color attachment.
AMD_GFX_COLOR_R32F          = 4 // advise:ignore enum-opportunity
AMD_GFX_COLOR_RGBA32F       = 5     // Linear 4x IEEE-754 binary32 color target (16 bytes/pixel)
AMD_GFX_COLOR_RG16F         = 6     // Linear 2x IEEE-754 binary16 color target (4 bytes/pixel)
AMD_GFX_COLOR_R8            = 7     // Linear 8-bit UNORM single-channel target (1 byte/pixel; needs 256B row pitch)
AMD_GFX_COLOR_RGBA8_SRGB    = 8     // COLOR_8_8_8_8 with hardware sRGB encode on write (4 bytes/pixel)
AMD_GFX_COLOR_RGBA8_SNORM   = 9     // COLOR_8_8_8_8 signed normalized, hardware clamp to [-1,1] (4 bytes/pixel)
AMD_GFX_COLOR_RGB10A2 = 10
AMD_GFX_COLOR_R11G11B10F = 11
AMD_GFX_COLOR_COUNT = AMD_GFX_COLOR_R11G11B10F + 1
AMD_GFX_COLOR_NONE          = 0xffffffff // Depth-only pass, no color attachment (GPU_COLOR_NONE)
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

AMD_GFX_DRAW_VRS_2X1 = 4096
AMD_GFX_DRAW_VRS_1X2 = 8192
AMD_GFX_DRAW_VRS_2X2 = AMD_GFX_DRAW_VRS_2X1 | AMD_GFX_DRAW_VRS_1X2
AMD_GFX_DRAW_NO_VRS_REG = 16384 // Other generations lack the GFX10.3 override register.

AMD_GFX_DRAW_EQUATION = 32768 // Bits 5..6 select min, max, subtract or reverse subtract.

// One RGBA suppression nibble per attachment. Zero preserves all format channels.
AMD_GFX_DRAW_COLOR_SHIFT = 16
AMD_GFX_DRAW_COLOR_BITS = 0xffff << AMD_GFX_DRAW_COLOR_SHIFT

// GFX10.3 final combiner (not in the generated register subset).
_DB_VRS_OVERRIDE_CNTL = 0x28064
_VRS_OVERRIDE = 1
_VRS_RATE_X = 1 << 4
_VRS_RATE_Y = 1 << 6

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
// Portable wrap modes accepted by write_tex_desc (std/gpu GPU_TEX_WRAP_*).
AMD_TEX_CLAMP_REPEAT    = 0 // advise:ignore enum-opportunity
AMD_TEX_CLAMP_EDGE      = 1
AMD_TEX_CLAMP_MIRROR    = 2
AMD_TEX_CLAMP_BORDER    = 3

// CB_COLOR0_INFO.NUMBER_TYPE (V_028C70_NUMBER_TYPE) field values. UNORM/UINT/FLOAT are already
// exercised by the RGBA8/R32_UINT/R32F targets; SNORM/SRGB complete the 8-bit normalized set.
AMD_COLOR_NUMBER_UNORM = 0 // advise:ignore enum-opportunity
AMD_COLOR_NUMBER_SNORM = 1
AMD_COLOR_NUMBER_UINT  = 4
AMD_COLOR_NUMBER_SRGB  = 6
AMD_COLOR_NUMBER_FLOAT = 7

AMD_BLEND_ALPHA = 0x65010504
AMD_BLEND_PREMUL = 0x65010501
AMD_BLEND_ADDITIVE = 0x61010101
AMD_BLEND_OPT_DISABLED = 0x06000600
AMD_BLEND_OPT_ADD = 0x01770177

// ============================================================================
// GFX10.3 Color Attachment Format Table (structure-of-arrays, one dword per
// AmdGfxDrawDesc.color_swap selector). Selector rows, in AMD_GFX_COLOR_* order:
//   0 RGBA8, 1 BGRA8, 2 RGBA16F, 3 R32_UINT, 4 R32F,
//   5 RGBA32F, 6 RG16F, 7 R8, 8 RGBA8 sRGB, 9 RGBA8 SNORM, 10 RGB10A2, 11 R11G11B10F.
// Every row describes a 2D linear, single-sample target with CB_COLOR0_ATTRIB = 0
// (SWIZZLE_NONE, 1 sample), CB_COLOR0_VIEW = 0, CB_COLOR0_DCC_CONTROL = 0 and
// CB_COLOR0_INFO DCC_ENABLE/FAST_CLEAR clear (no DCC/CMASK/FMASK metadata).
// ============================================================================
region color_formats, align=4
// CB_COLOR0_INFO: FORMAT | NUMBER_TYPE | COMP_SWAP | BLEND_CLAMP/BYPASS | SIMPLE_FLOAT | ROUND_MODE
color_fmt_info:
	dword (ag3d.COLOR_8_8_8_8 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | ag3d.CB_COLOR0_INFO_BLEND_CLAMP_MASK | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK
	dword (ag3d.COLOR_8_8_8_8 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | ag3d.CB_COLOR0_INFO_BLEND_CLAMP_MASK | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK | (1 << ag3d.CB_COLOR0_INFO_COMP_SWAP_SHIFT)
	dword (ag3d.COLOR_16_16_16_16 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | (AMD_COLOR_NUMBER_FLOAT << ag3d.CB_COLOR0_INFO_NUMBER_TYPE_SHIFT) | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK | ag3d.CB_COLOR0_INFO_ROUND_MODE_MASK
	dword (ag3d.COLOR_32 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | (AMD_COLOR_NUMBER_UINT << ag3d.CB_COLOR0_INFO_NUMBER_TYPE_SHIFT) | ag3d.CB_COLOR0_INFO_BLEND_BYPASS_MASK
	dword (ag3d.COLOR_32 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | (AMD_COLOR_NUMBER_FLOAT << ag3d.CB_COLOR0_INFO_NUMBER_TYPE_SHIFT) | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK | ag3d.CB_COLOR0_INFO_ROUND_MODE_MASK
	dword (ag3d.COLOR_32_32_32_32 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | (AMD_COLOR_NUMBER_FLOAT << ag3d.CB_COLOR0_INFO_NUMBER_TYPE_SHIFT) | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK | ag3d.CB_COLOR0_INFO_ROUND_MODE_MASK
	dword (ag3d.COLOR_16_16 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | (AMD_COLOR_NUMBER_FLOAT << ag3d.CB_COLOR0_INFO_NUMBER_TYPE_SHIFT) | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK | ag3d.CB_COLOR0_INFO_ROUND_MODE_MASK
	dword (ag3d.COLOR_8 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | ag3d.CB_COLOR0_INFO_BLEND_CLAMP_MASK | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK
	dword (ag3d.COLOR_8_8_8_8 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | (AMD_COLOR_NUMBER_SRGB << ag3d.CB_COLOR0_INFO_NUMBER_TYPE_SHIFT) | ag3d.CB_COLOR0_INFO_BLEND_CLAMP_MASK | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK
	dword (ag3d.COLOR_8_8_8_8 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | (AMD_COLOR_NUMBER_SNORM << ag3d.CB_COLOR0_INFO_NUMBER_TYPE_SHIFT) | ag3d.CB_COLOR0_INFO_BLEND_CLAMP_MASK | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK
	assert $ - color_fmt_info == AMD_GFX_COLOR_RGB10A2 * 4
	dword (ag3d.COLOR_2_10_10_10 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | ag3d.CB_COLOR0_INFO_BLEND_CLAMP_MASK | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK
	dword (ag3d.COLOR_10_11_11 << ag3d.CB_COLOR0_INFO_FORMAT_SHIFT) | (AMD_COLOR_NUMBER_FLOAT << ag3d.CB_COLOR0_INFO_NUMBER_TYPE_SHIFT) | ag3d.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK | ag3d.CB_COLOR0_INFO_ROUND_MODE_MASK
	assert $ - color_fmt_info == AMD_GFX_COLOR_COUNT * 4
	// log2(bytes per pixel): 0 = 1 Bpp (R8), 2 = 4 Bpp, 3 = 8 Bpp, 4 = 16 Bpp (RGBA32F)
color_fmt_log2:
	dword 2, 2, 3, 2, 2, 4, 2, 0, 2, 2, 2, 2
	assert $ - color_fmt_log2 == AMD_GFX_COLOR_COUNT * 4
	// SPI_SHADER_COL_FORMAT.COL0: PS color export format (FP16_ABGR / 32_R / 32_ABGR)
color_fmt_spi:
	dword ag3d.SPI_SHADER_FP16_ABGR, ag3d.SPI_SHADER_FP16_ABGR, ag3d.SPI_SHADER_FP16_ABGR, ag3d.SPI_SHADER_32_R, ag3d.SPI_SHADER_32_ABGR
	dword ag3d.SPI_SHADER_32_ABGR, ag3d.SPI_SHADER_FP16_ABGR, ag3d.SPI_SHADER_FP16_ABGR, ag3d.SPI_SHADER_FP16_ABGR, ag3d.SPI_SHADER_FP16_ABGR
	dword ag3d.SPI_SHADER_FP16_ABGR, ag3d.SPI_SHADER_FP16_ABGR
	assert $ - color_fmt_spi == AMD_GFX_COLOR_COUNT * 4
	// CB_TARGET_MASK / CB_SHADER_MASK channel enables: 0x1 = R, 0x3 = RG, 0x7 = RGB, 0xf = RGBA
color_fmt_chan:
	dword 0xf, 0xf, 0xf, 0x1, 0x1, 0xf, 0x3, 0x1, 0xf, 0xf, 0xf, 0x7
	assert $ - color_fmt_chan == AMD_GFX_COLOR_COUNT * 4
	// SX_PS_DOWNCONVERT.MRT0: RT_EXPORT_8_8_8_8 (5) for 8-bit 4-channel targets, else NO_OPT (0)
color_fmt_down:
	dword 5, 5, 0, 0, 0, 0, 0, 0, 5, 5, 0, 0
	assert $ - color_fmt_down == AMD_GFX_COLOR_COUNT * 4
	// SX_BLEND_OPT_EPSILON.MRT0: 8BIT_FORMAT (7) for 8-bit 4-channel targets, else 0
color_fmt_eps:
	dword 7, 7, 0, 0, 0, 0, 0, 0, 7, 7, 0, 0
	assert $ - color_fmt_eps == AMD_GFX_COLOR_COUNT * 4

	// Matching CB and RB+ functions for RGB and alpha. Extended modes use ONE/ONE.
blend_control:
	dword 0, AMD_BLEND_ALPHA, AMD_BLEND_PREMUL, AMD_BLEND_ADDITIVE
	dword AMD_BLEND_ADDITIVE | (2 * 0x00200020), AMD_BLEND_ADDITIVE | (3 * 0x00200020)
	dword AMD_BLEND_ADDITIVE | 0x00200020, AMD_BLEND_ADDITIVE | (4 * 0x00200020)
	assert $ - blend_control == 8 * 4
blend_opt:
	dword AMD_BLEND_OPT_DISABLED, AMD_BLEND_OPT_ADD, AMD_BLEND_OPT_ADD, AMD_BLEND_OPT_ADD
	dword 0x03770377, 0x04770477, 0x02770277, 0x05770577
	assert $ - blend_opt == 8 * 4
end

// SQ_IMG_SAMP_WORD0: DISABLE_CUBE_WRAP and identical SQ_TEX_CLAMP for X/Y/Z.
_axes = 1 | (1 << 3) | (1 << 6)
region sampler_modes, align=4
sampler_word:
	dword 1 << 28 // repeat
	dword (1 << 28) | (2 * _axes) // last texel
	dword (1 << 28) | _axes // mirrored repeat
	dword (1 << 28) | (6 * _axes) // border
	assert $ - sampler_word == (AMD_TEX_CLAMP_BORDER + 1) * 4
end

if_abi linux

	// ============================================================================
	// Machine-Checkable Contracts (Portable Linux sysv_x64 & aapcs64)
	// ============================================================================

	contract _u32_half_f32
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract write_tex_desc
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_draw
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end

	contract emit_draw_fast
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_timestamp
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 48
		stack_net 0
	end

	contract emit_end_pass
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract emit_viewport
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract emit_draw_indirect
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_bind_vs_buf
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_bind_fs_buf
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_bind_fs_tex
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract emit_bind_vs_vb
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=16
		emit_once sampler_modes
		emit_once color_formats

	// _u32_half_f32(arg0=n in 0..8388607) -> ret0=IEEE-754 binary32 bits of (float)n * 0.5f
	// Exact integer-to-f32 conversion with zero FP/SIMD register clobbers across all ABIs.
	_u32_half_f32:
		do
			let n @ abi.arg0, exp @ abi.t0, mask @ abi.t1, res @ abi.ret0
			if n:32 == 0 then
				res = 0
				ret
			end
			exp:32 = 149                // 126 + 23
			movi @mask:32, 0x800000
			while n:32 <u mask:32 do
				n:32 <<= 1
				exp:32 -= 1
			end
			movi @mask:32, 0x7fffff
			n:32 &= mask:32
			exp:32 <<= 23
			n:32 |= exp:32
			res:32 = n:32
			ret
		end

	// write_tex_desc(arg0=AmdGfxTexSlot*, arg1=tex_gpu_va, arg2=width, arg3=height, arg4=filter, arg5=wrap) -> ret0=1/0
	// Writes a GFX10.3 linear RGBA8 UNORM 2D T# (32B) + S# (16B) descriptor slot.
	// width must be 64..16384 and a multiple of 64 (256B linear pitch); tex_gpu_va must be 256B-aligned.
	// wrap is a portable mode: AMD_TEX_CLAMP_REPEAT/EDGE/MIRROR/BORDER (0..3).
	write_tex_desc:
		do
			let slot @ abi.arg0, va @ abi.arg1, w @ abi.arg2, h @ abi.arg3, filt @ abi.arg4, wrp @ abi.arg5
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			if slot == 0 then
				res = 0
				ret
			end
			if va == 0 then
				res = 0
				ret
			end
			t0 := va
			t0 &= 255
			if t0 ~= 0 then
				res = 0
				ret
			end
			if w:32 <u 64 then
				res = 0
				ret
			end
			movi @t0:32, 16384
			if w:32 >u t0:32 then
				res = 0
				ret
			end
			t0:32 = w:32
			t0:32 &= 63
			if t0:32 ~= 0 then
				res = 0
				ret
			end
			if h:32 == 0 then
				res = 0
				ret
			end
			movi @t0:32, 16384
			if h:32 >u t0:32 then
				res = 0
				ret
			end
			if filt:32 >u 1 then
				res = 0
				ret
			end
			if wrp:32 >u AMD_TEX_CLAMP_BORDER then
				res = 0
				ret
			end

			w:32 -= 1                   // w - 1 (63..16383)
			h:32 -= 1                   // h - 1 (0..16383)

			// rsrc[0] = va >> 8
			t0 := va
			t0 >>= 8
			mem32[slot + 0] = t0:32

			// rsrc[1] = ((va >> 40) & 0xff) | (GFX10_FORMAT_8_8_8_8_UNORM=56 << 20) | (((w-1) & 3) << 30)
			t0 := va
			t0 >>= 40
			t0:32 &= 0xff
			movi @t1:32, 56 << 20
			t0:32 |= t1:32
			t1:32 = w:32
			t1:32 &= 3
			t1:32 <<= 30
			t0:32 |= t1:32
			mem32[slot + 4] = t0:32

			// rsrc[2] = ((w-1) >> 2) | ((h-1) << 14) | RESOURCE_LEVEL(1<<31)
			t0:32 = w:32
			t0:32 >>= 2
			t1:32 = h:32
			t1:32 <<= 14
			t0:32 |= t1:32
			movi @t1:32, 0x80000000
			t0:32 |= t1:32
			mem32[slot + 8] = t0:32

			// rsrc[3] = DST_SEL(X=4,Y=5,Z=6,W=7) | SW_MODE(LINEAR=0) | TYPE(SQ_RSRC_IMG_2D=9)
			movi @t0:32, 0x90000fac
			mem32[slot + 12] = t0:32

			// rsrc[4] = PITCH_MSB:DEPTH = pitch_texels - 1 = w - 1 (GFX10.3 linear 2D custom pitch in texels)
			mem32[slot + 16] = w:32

			// rsrc[5] = PERF_MOD(4 << 20), rsrc[6..7] = 0
			movi @t0:32, 4 << 20
			mem32[slot + 20] = t0:32
			t0:32 = 0
			mem32[slot + 24] = t0:32
			mem32[slot + 28] = t0:32

			t1:32 = wrp:32
			addr.near @t0, sampler_word
			t0:32 = mem32[t0 + t1 * 4]
			mem32[slot + 32] = t0:32

			// samp[1] = 0 (single mip: MIN_LOD=0, MAX_LOD=0)
			t0:32 = 0
			mem32[slot + 36] = t0:32

			// samp[2] = XY_MAG_FILTER(filter<<20) | XY_MIN_FILTER(filter<<22)
			t0:32 = filt:32
			t0:32 <<= 20
			t1:32 = filt:32
			t1:32 <<= 22
			t0:32 |= t1:32
			mem32[slot + 40] = t0:32

			// samp[3] = 0 (BORDER_COLOR_TYPE[31:30] = 0, transparent black)
			t0:32 = 0
			mem32[slot + 44] = t0:32

			res = 1
			ret
		end

	// emit_draw(arg0=AmdPm4Stream*, arg1=AmdGfxDrawDesc*) -> ret0=1 ok / 0 fail
	// Emits complete self-contained GFX10.3 3D pipeline state + DRAW_INDEX_AUTO + CB/DB cache flush.
	// Atomically rolls back stream->dwords on invalid inputs or buffer overflow.
	emit_draw:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let st @ abi.s0, desc @ abi.s1, saved_dw @ abi.s2
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ud: u32[16], color_pitch: u32, pitch_px: u32, blend: u32), align 16
				if a0 == 0 then
					res = 0
					goto .done
				end
				if a1 == 0 then
					res = 0
					goto .done
				end
				st := a0
				desc := a1
				saved_dw = mem64[st + apm4.AmdPm4Stream.dwords]

				// Validate render target, shaders, vertex buffer, and counts
				t0:32 = mem32[desc + AmdGfxDrawDesc.color_swap]
				movi @t1:32, AMD_GFX_COLOR_NONE
				if t0:32 == t1:32 then
					t0 = mem64[desc + AmdGfxDrawDesc.depth_gpu_va]
					if t0 == 0 then
						goto .fail_rb
					end
				else
					if t0:32 >=u AMD_GFX_COLOR_COUNT then
						goto .fail_rb
					end
					t0 = mem64[desc + AmdGfxDrawDesc.color_gpu_va]
					if t0 == 0 then
						goto .fail_rb
					end
					t0 &= 255
					if t0 ~= 0 then
						goto .fail_rb
					end
				end

				t0:32 = mem32[desc + AmdGfxDrawDesc.width]
				if t0:32 == 0 then
					goto .fail_rb
				end
				movi @t1:32, 16384
				if t0:32 >u t1:32 then
					goto .fail_rb
				end
				t0:32 = mem32[desc + AmdGfxDrawDesc.height]
				if t0:32 == 0 then
					goto .fail_rb
				end
				if t0:32 >u t1:32 then
					goto .fail_rb
				end
				// Resolve & validate linear color row stride from the format table:
				//   row_bytes = width << log2(bpp); an explicit color_pitch must be 256B-aligned and
				//   >= row_bytes; CB_COLOR0_ATTRIB2.MIP0_WIDTH stores (pitch_bytes >> log2(bpp)) - 1 in
				//   pixels, which must stay <= 16384 (so R8 needs 256-byte-granular rows).
				a2:32 = mem32[desc + AmdGfxDrawDesc.color_swap]
				movi @t1:32, AMD_GFX_COLOR_NONE
				if a2:32 ~= t1:32 then
					t0:32 = mem32[desc + AmdGfxDrawDesc.width]
					addr.near @a3, color_fmt_log2
					a3:32 = mem32[a3 + a2 * 4]
					t0:32 <<= a3:32
					a3:32 = t0:32               // row_bytes = width * bytes per pixel
					t0:32 = mem32[desc + AmdGfxDrawDesc.color_pitch]
					if t0:32 == 0 then
						t0:32 = a3:32
						t0:32 += 255
						t0:32 &= -256
					else
						t1:32 = t0:32
						t1:32 &= 255
						if t1:32 ~= 0 then
							goto .fail_rb
						end
						if t0:32 <u a3:32 then
							goto .fail_rb
						end
					end
					mem32[stack + frame.color_pitch] = t0:32
					addr.near @a3, color_fmt_log2
					a3:32 = mem32[a3 + a2 * 4]
					t0:32 >>= a3:32
					movi @t1:32, 16384
					if t0:32 >u t1:32 then
						goto .fail_rb
					end
					mem32[stack + frame.pitch_px] = t0:32
				else
					t0 = 0
					mem32[stack + frame.color_pitch] = t0:32
					mem32[stack + frame.pitch_px] = t0:32
				end
				t0 = mem64[desc + AmdGfxDrawDesc.depth_gpu_va]
				if t0 ~= 0 then
					movi @t1, 0xffff        // 64 KiB alignment for SW_64KB_Z
					t0 &= t1
					if t0 ~= 0 then
						goto .fail_rb
					end
				end
				t0 = mem64[desc + AmdGfxDrawDesc.vs_gpu_va]
				if t0 == 0 then
					goto .fail_rb
				end
				t0 &= 255
				if t0 ~= 0 then
					goto .fail_rb
				end
				t0 = mem64[desc + AmdGfxDrawDesc.fs_gpu_va]
				if t0 == 0 then
					goto .fail_rb
				end
				t0 &= 255
				if t0 ~= 0 then
					goto .fail_rb
				end
				t0:32 = mem32[desc + AmdGfxDrawDesc.vs_vgprs]
				if t0:32 == 0 then
					goto .fail_rb
				end
				if t0:32 >u 256 then
					goto .fail_rb
				end
				t0:32 = mem32[desc + AmdGfxDrawDesc.fs_vgprs]
				if t0:32 == 0 then
					goto .fail_rb
				end
				if t0:32 >u 256 then
					goto .fail_rb
				end
				t0:32 = mem32[desc + AmdGfxDrawDesc.vs_num_params]
				if t0:32 == 0 then
					goto .fail_rb
				end
				if t0:32 >u 5 then
					goto .fail_rb
				end
				t0 = mem64[desc + AmdGfxDrawDesc.vb_gpu_va]
				if t0 == 0 then
					goto .fail_rb
				end
				t0:32 = mem32[desc + AmdGfxDrawDesc.vb_stride]
				if t0:32 <u 16 then
					goto .fail_rb
				end
				t0:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
				t0:32 &= AMD_GFX_DRAW_STATE_ONLY
				if t0:32 == 0 then
					t1:32 = mem32[desc + AmdGfxDrawDesc.vertex_count]
					if t1:32 <u 3 then
						goto .fail_rb
					end
				end
				t1:32 = mem32[desc + AmdGfxDrawDesc.cull_mode]
				if t1:32 >u 2 then
					goto .fail_rb
				end
				t1:32 = mem32[desc + AmdGfxDrawDesc.idx_type]
				if t1:32 >u AMD_GFX_IDX_U8 then
					goto .fail_rb
				end
				if t0:32 == 0 then
					if t1:32 ~= 0 then
						t0 = mem64[desc + AmdGfxDrawDesc.idx_gpu_va]
						if t0 == 0 then
							goto .fail_rb
						end
					end
				end

				// 1. Context control + CLEAR_STATE baseline + cache invalidate (optional for multi-draw)
				t0:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
				t0:32 &= AMD_GFX_DRAW_NO_CLEAR_STATE
				if t0:32 == 0 then
					a0 := st
					invoke apm4.emit_context_control
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					invoke apm4.emit_clear_state
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, apm4r.GCR_GLI_INV_ALL | apm4r.GCR_GLK_INV | apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_INV
					a2 = 0                  // apm4r.PM4_SHADER_TYPE_GFX = 0
					invoke apm4.emit_acquire_mem
					if res == 0 then
						goto .fail_rb
					end
				end

				// 1b. Optional GPU-side CP DMA clears (PKT3_DMA_DATA constant fill, zero CPU writes!)
				t0:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
				t0:32 &= AMD_GFX_DRAW_CLEAR_COLOR | AMD_GFX_DRAW_CLEAR_DEPTH
				if t0:32 ~= 0 then
					t0:32 = mem32[stack + frame.color_pitch]
					t1:32 = mem32[desc + AmdGfxDrawDesc.height]
					t0 *= t1
					mem64[stack + frame.ud + 0] = t0
					t1:32 = mem32[desc + AmdGfxDrawDesc.color_swap]
					movi @t0:32, 0xffffffff
					if t1:32 ~= t0:32 then
						t0:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
						t0:32 &= AMD_GFX_DRAW_CLEAR_COLOR
						if t0:32 ~= 0 then
							a0 := st
							a1 = mem64[desc + AmdGfxDrawDesc.color_gpu_va]
							a2 = mem64[stack + frame.ud + 0]
							a3:32 = mem32[desc + AmdGfxDrawDesc.clear_color]
							a4 = 0          // PM4_SHADER_TYPE_GFX = 0
							invoke apm4.emit_dma_fill32
							if res == 0 then
								goto .fail_rb
							end
						end
					end
					t0:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
					t0:32 &= AMD_GFX_DRAW_CLEAR_DEPTH
					if t0:32 ~= 0 then
						a1 = mem64[desc + AmdGfxDrawDesc.depth_gpu_va]
						if a1 ~= 0 then
							// SW_64KB_Z Z32 macrotiles are 128x128 (64 KiB each): align both W and H to 128!
							t0:32 = mem32[desc + AmdGfxDrawDesc.width]
							t0:32 += 127
							t0:32 &= -128
							t1:32 = mem32[desc + AmdGfxDrawDesc.height]
							t1:32 += 127
							t1:32 &= -128
							t0 *= t1
							t0 <<= 2
							a2 := t0
							a0 := st
							a3:32 = mem32[desc + AmdGfxDrawDesc.clear_depth]
							a4 = 0
							invoke apm4.emit_dma_fill32
							if res == 0 then
								goto .fail_rb
							end
						end
					end
					// Invalidate GL2/CB/DB caches after CP DMA fill so rasterizer reads fresh cleared targets
					a0 := st
					movi @a1:32, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
					a2 = 0
					invoke apm4.emit_acquire_mem
					if res == 0 then
						goto .fail_rb
					end
				end

				// 2. Geometry engine, GFX10.3 preamble & legacy Wave32 VS pipeline stages
				a0 := st
				movi @a1:32, ag3d.GE_MIN_VTX_INDX
				a2 = 0
				invoke apm4.emit_set_uconfig_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.GE_INDX_OFFSET
				a2 = 0
				invoke apm4.emit_set_uconfig_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.GE_MAX_VTX_INDX
				movi @a2:32, 0xffffffff
				invoke apm4.emit_set_uconfig_reg1
				if res == 0 then
					goto .fail_rb
				end
				// UCONFIG register NOT cleared by CLEAR_STATE; must be 0 so DRAW_INDEX_AUTO doesn't restart on vertex 0!
				a0 := st
				movi @a1:32, ag3d.GE_MULTI_PRIM_IB_RESET_EN
				a2 = 0
				invoke apm4.emit_set_uconfig_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.VGT_INSTANCE_BASE_ID
				a2 = 0
				invoke apm4.emit_set_uconfig_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.GE_STEREO_CNTL
				a2 = 0
				invoke apm4.emit_set_uconfig_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.GE_USER_VGPR_EN
				a2 = 0
				invoke apm4.emit_set_uconfig_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.GE_CNTL
				movi @a2:32, (256 << ag3d.GE_CNTL_VERT_GRP_SIZE_SHIFT) | 128
				invoke apm4.emit_set_uconfig_reg1
				if res == 0 then
					goto .fail_rb
				end

				// Mesa GFX10.3 preamble SH registers (SPI request control + user accumulators)
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_REQ_CTRL_PS
				movi @a2:32, ag3d.SPI_SHADER_REQ_CTRL_PS_SOFT_GROUPING_EN_MASK | (3 << ag3d.SPI_SHADER_REQ_CTRL_PS_NUMBER_OF_REQUESTS_PER_CU_SHIFT)
				a3 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_REQ_CTRL_VS
				a2 = 0
				a3 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_reg1
				if res == 0 then
					goto .fail_rb
				end
				t0 = 0
				mem64[stack + frame.ud + 0] = t0
				mem64[stack + frame.ud + 8] = t0
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_USER_ACCUM_PS_0
				addr_stack @a2, frame.ud
				a3 = 4
				a4 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_regs
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_USER_ACCUM_VS_0
				addr_stack @a2, frame.ud
				a3 = 4
				a4 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_regs
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.DB_DFSM_CONTROL
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.DB_RMI_L2_CACHE_CONTROL
				movi @a2:32, 0x00150055
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.CB_RMI_GL2_CACHE_CONTROL
				movi @a2:32, 0x00555555
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_SC_NGG_MODE_CNTL
				a2 = 512
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.VGT_VERTEX_REUSE_BLOCK_CNTL
				a2 = 14
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.VGT_OUT_DEALLOC_CNTL
				a2 = 16
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.VGT_ESGS_RING_ITEMSIZE
				a2 = 1
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_SC_EDGERULE
				movi @a2:32, 0xaa99aaaa
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_SC_CONSERVATIVE_RASTERIZATION_CNTL
				movi @a2:32, 0x00100000
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_SU_SMALL_PRIM_FILTER_CNTL
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_CL_NANINF_CNTL
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_CL_VRS_CNTL
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				// Override after primitive and HTILE combiners. Reset on fine-rate rebinds.
				t0:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
				t0:32 >>= 12
				t0:32 &= 7
				if t0:32 >u 4 then
					goto .fail_rb
				elseif t0:32 ~= 4 then
					a2 = 0
					match t0
						when 1 then
							a2 = _VRS_OVERRIDE | _VRS_RATE_X
						when 2 then
							a2 = _VRS_OVERRIDE | _VRS_RATE_Y
						when 3 then
							a2 = _VRS_OVERRIDE | _VRS_RATE_X | _VRS_RATE_Y
					end
					a0 := st
					movi @a1:32, _DB_VRS_OVERRIDE_CNTL
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
				end
				a0 := st
				movi @a1:32, ag3d.PA_SC_BINNER_CNTL_1
				movi @a2:32, 63 | (1023 << ag3d.PA_SC_BINNER_CNTL_1_MAX_PRIM_PER_BATCH_SHIFT)
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SX_PS_DOWNCONVERT_CONTROL
				a2 = 0xff
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.VGT_SHADER_STAGES_EN
				movi @a2:32, ag3d.VGT_SHADER_STAGES_EN_VS_W32_EN_MASK | (2 << ag3d.VGT_SHADER_STAGES_EN_MAX_PRIMGRP_IN_WAVE_SHIFT)
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.VGT_GS_MODE
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.VGT_PRIMITIVEID_EN
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.VGT_REUSE_OFF
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.VGT_DRAW_PAYLOAD_CNTL
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				// Disable PBB binning (exact Mesa GFX10 disabled state: mode=3, 128x128, fpovs=63, opt=1, dis_sop=1, flush=1)
				a0 := st
				movi @a1:32, ag3d.PA_SC_BINNER_CNTL_0
				movi @a2:32, 3 | (2 << ag3d.PA_SC_BINNER_CNTL_0_BIN_SIZE_X_EXTEND_SHIFT) | (2 << ag3d.PA_SC_BINNER_CNTL_0_BIN_SIZE_Y_EXTEND_SHIFT) | ag3d.PA_SC_BINNER_CNTL_0_DISABLE_START_OF_PRIM_MASK | (63 << ag3d.PA_SC_BINNER_CNTL_0_FPOVS_PER_BATCH_SHIFT) | ag3d.PA_SC_BINNER_CNTL_0_OPTIMAL_BIN_SELECTION_MASK | ag3d.PA_SC_BINNER_CNTL_0_FLUSH_ON_BINNING_TRANSITION_MASK
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.VGT_GS_OUT_PRIM_TYPE
				a2 = 2                      // TRISTRIP
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.PA_SC_SHADER_CONTROL
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.PA_SC_MODE_CNTL_0
				movi @a2:32, ag3d.PA_SC_MODE_CNTL_0_VPORT_SCISSOR_ENABLE_MASK
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.PA_SC_MODE_CNTL_1
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.PA_SC_AA_CONFIG
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.PA_SC_AA_MASK_X0Y0_X1Y0
				movi @a2:32, 0xffffffff
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.PA_SC_AA_MASK_X0Y1_X1Y1
				movi @a2:32, 0xffffffff
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				// 3. Scissors (screen, window, generic, viewport0)
				// br = (height << 16) | width
				t0:32 = mem32[desc + AmdGfxDrawDesc.height]
				t0:32 <<= 16
				t1:32 = mem32[desc + AmdGfxDrawDesc.width]
				t0:32 |= t1:32
				mem32[stack + frame.ud + 0] = t0:32

				a0 := st
				movi @a1:32, ag3d.PA_SC_SCREEN_SCISSOR_TL
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_SC_SCREEN_SCISSOR_BR
				a2:32 = mem32[stack + frame.ud + 0]
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.PA_SC_WINDOW_SCISSOR_TL
				movi @a2:32, 0x80000000
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_SC_WINDOW_SCISSOR_BR
				a2:32 = mem32[stack + frame.ud + 0]
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.PA_SC_GENERIC_SCISSOR_TL
				movi @a2:32, 0x80000000
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_SC_GENERIC_SCISSOR_BR
				a2:32 = mem32[stack + frame.ud + 0]
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.PA_SC_VPORT_SCISSOR_0_TL
				movi @a2:32, 0x80000000
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_SC_VPORT_SCISSOR_0_BR
				a2:32 = mem32[stack + frame.ud + 0]
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.PA_SC_WINDOW_OFFSET
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_SU_HARDWARE_SCREEN_OFFSET
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_SC_CLIPRECT_RULE
				movi @a2:32, 0xffff
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				// 4. Viewport scale/offset (Y-down: xscale=w/2, xoff=w/2, yscale=-h/2, yoff=h/2, z=[0,1])
				a0:32 = mem32[desc + AmdGfxDrawDesc.width]
				invoke _u32_half_f32
				mem32[stack + frame.ud + 4] = res:32
				a2:32 = res:32
				a0 := st
				movi @a1:32, ag3d.PA_CL_VPORT_XSCALE
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_CL_VPORT_XOFFSET
				a2:32 = mem32[stack + frame.ud + 4]
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0:32 = mem32[desc + AmdGfxDrawDesc.height]
				invoke _u32_half_f32
				mem32[stack + frame.ud + 4] = res:32
				a2:32 = res:32
				movi @t0:32, 0x80000000     // -height / 2.0f
				a2:32 ^= t0:32
				a0 := st
				movi @a1:32, ag3d.PA_CL_VPORT_YSCALE
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_CL_VPORT_YOFFSET
				a2:32 = mem32[stack + frame.ud + 4]
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.PA_CL_VPORT_ZSCALE
				movi @a2:32, 0x3f800000     // 1.0f
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_CL_VPORT_ZOFFSET
				a2 = 0                      // 0.0f
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_SC_VPORT_ZMIN_0
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_SC_VPORT_ZMAX_0
				movi @a2:32, 0x3f800000
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				// Clip / VTE / Guardband / Setup / Culling
				a0 := st
				movi @a1:32, ag3d.PA_CL_CLIP_CNTL
				movi @a2:32, ag3d.PA_CL_CLIP_CNTL_DX_CLIP_SPACE_DEF_MASK | ag3d.PA_CL_CLIP_CNTL_DX_LINEAR_ATTR_CLIP_ENA_MASK
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_CL_VTE_CNTL
				a2 = 0x43f                  // X/Y/Z scale+offset ena | VTX_W0_FMT
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_CL_VS_OUT_CNTL
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_CL_GB_VERT_CLIP_ADJ
				movi @a2:32, 0x3f800000
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_CL_GB_VERT_DISC_ADJ
				movi @a2:32, 0x3f800000
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_CL_GB_HORZ_CLIP_ADJ
				movi @a2:32, 0x3f800000
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_CL_GB_HORZ_DISC_ADJ
				movi @a2:32, 0x3f800000
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.PA_SU_VTX_CNTL
				a2 = 5                      // PIX_CENTER=1 (half-pixel center) | ROUND_MODE=2
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				// PA_SU_SC_MODE_CNTL: VTX_WINDOW_OFFSET_ENABLE + optional cull_mode
				movi @a2:32, ag3d.PA_SU_SC_MODE_CNTL_VTX_WINDOW_OFFSET_ENABLE_MASK
				t0:32 = mem32[desc + AmdGfxDrawDesc.cull_mode]
				if t0:32 == 1 then
					a2:32 |= ag3d.PA_SU_SC_MODE_CNTL_CULL_BACK_MASK
				elseif t0:32 == 2 then
					a2:32 |= ag3d.PA_SU_SC_MODE_CNTL_CULL_FRONT_MASK
				end
				a0 := st
				movi @a1:32, ag3d.PA_SU_SC_MODE_CNTL
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				// 5. Vertex Shader (Wave32) SH registers + User Data s0..s15
				t0 = mem64[desc + AmdGfxDrawDesc.vs_gpu_va]
				t0 >>= 8
				mem32[stack + frame.ud + 0] = t0:32
				t0 >>= 32
				t0:32 &= 0xff
				mem32[stack + frame.ud + 4] = t0:32
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_PGM_LO_VS
				addr_stack @a2, frame.ud
				a3 = 2
				a4 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_regs
				if res == 0 then
					goto .fail_rb
				end

				// SPI_SHADER_PGM_RSRC1_VS & RSRC2_VS (VGPR_COMP_CNT=3 exposes hardware v3=instance_id!)
				t0:32 = mem32[desc + AmdGfxDrawDesc.vs_vgprs]
				t0:32 += 7
				t0:32 >>= 3
				t0:32 -= 1
				t0:32 &= 0x3f
				movi @t1:32, (0xc0 << ag3d.SPI_SHADER_PGM_RSRC1_VS_FLOAT_MODE_SHIFT) | (3 << ag3d.SPI_SHADER_PGM_RSRC1_VS_VGPR_COMP_CNT_SHIFT) | ag3d.SPI_SHADER_PGM_RSRC1_VS_MEM_ORDERED_MASK | ag3d.SPI_SHADER_PGM_RSRC1_VS_FWD_PROGRESS_MASK
				t0:32 |= t1:32
				mem32[stack + frame.ud + 0] = t0:32
				t0:32 = 16 << ag3d.SPI_SHADER_PGM_RSRC2_VS_USER_SGPR_SHIFT
				mem32[stack + frame.ud + 4] = t0:32
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_PGM_RSRC1_VS
				addr_stack @a2, frame.ud
				a3 = 2
				a4 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_regs
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_PGM_RSRC3_VS
				movi @a2:32, 0x003fffff     // WAVE_LIMIT=0x3f | CU_EN=0xffff (0 hangs SPI!)
				a3 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_PGM_RSRC4_VS
				movi @a2:32, 0x0000ffff
				a3 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_LATE_ALLOC_VS
				a2 = 0
				a3 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.GE_PC_ALLOC
				a2 = 0
				invoke apm4.emit_set_uconfig_reg1
				if res == 0 then
					goto .fail_rb
				end

				// VS USER_DATA 0..15:
				//   s[0:1]=vb_va, s2=vb_stride, s3=0, s[4:5]=vs_unif_va, s[6:7]=tex_tbl_va,
				//   s[8:9]=buf0 (default vs_unif_va), s[10:15]=buf1..3 (0; override via emit_bind_vs_buf)
				t0 = mem64[desc + AmdGfxDrawDesc.vb_gpu_va]
				mem32[stack + frame.ud + 0] = t0:32
				t0 >>= 32
				mem32[stack + frame.ud + 4] = t0:32
				t0:32 = mem32[desc + AmdGfxDrawDesc.vb_stride]
				mem32[stack + frame.ud + 8] = t0:32
				t0:32 = 0
				mem32[stack + frame.ud + 12] = t0:32
				t0 = mem64[desc + AmdGfxDrawDesc.vs_unif_gpu_va]
				mem32[stack + frame.ud + 16] = t0:32
				mem32[stack + frame.ud + 32] = t0:32
				t0 >>= 32
				mem32[stack + frame.ud + 20] = t0:32
				mem32[stack + frame.ud + 36] = t0:32
				t0 = mem64[desc + AmdGfxDrawDesc.fs_tex_table_gpu_va]
				mem32[stack + frame.ud + 24] = t0:32
				t0 >>= 32
				mem32[stack + frame.ud + 28] = t0:32
				t0:32 = 0
				mem32[stack + frame.ud + 40] = t0:32
				mem32[stack + frame.ud + 44] = t0:32
				mem32[stack + frame.ud + 48] = t0:32
				mem32[stack + frame.ud + 52] = t0:32
				mem32[stack + frame.ud + 56] = t0:32
				mem32[stack + frame.ud + 60] = t0:32
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_USER_DATA_VS_0
				addr_stack @a2, frame.ud
				a3 = 16
				a4 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_regs
				if res == 0 then
					goto .fail_rb
				end

				// SPI_VS_OUT_CONFIG & SPI_SHADER_POS_FORMAT
				a2:32 = mem32[desc + AmdGfxDrawDesc.vs_num_params]
				a2:32 -= 1
				a2:32 <<= ag3d.SPI_VS_OUT_CONFIG_VS_EXPORT_COUNT_SHIFT
				a0 := st
				movi @a1:32, ag3d.SPI_VS_OUT_CONFIG
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_POS_FORMAT
				a2 = ag3d.SPI_SHADER_4COMP
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				// 6. Fragment Shader (Wave32) SH registers + User Data + Interpolators
				t0 = mem64[desc + AmdGfxDrawDesc.fs_gpu_va]
				t0 >>= 8
				mem32[stack + frame.ud + 0] = t0:32
				t0 >>= 32
				t0:32 &= 0xff
				mem32[stack + frame.ud + 4] = t0:32
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_PGM_LO_PS
				addr_stack @a2, frame.ud
				a3 = 2
				a4 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_regs
				if res == 0 then
					goto .fail_rb
				end

				t0:32 = mem32[desc + AmdGfxDrawDesc.fs_vgprs]
				t0:32 += 7
				t0:32 >>= 3
				t0:32 -= 1
				t0:32 &= 0x3f
				movi @t1:32, (0xc0 << ag3d.SPI_SHADER_PGM_RSRC1_PS_FLOAT_MODE_SHIFT) | ag3d.SPI_SHADER_PGM_RSRC1_PS_MEM_ORDERED_MASK | ag3d.SPI_SHADER_PGM_RSRC1_PS_FWD_PROGRESS_MASK
				t0:32 |= t1:32
				mem32[stack + frame.ud + 0] = t0:32
				t0:32 = 6 << ag3d.SPI_SHADER_PGM_RSRC2_PS_USER_SGPR_SHIFT
				t1:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
				t1:32 &= AMD_GFX_DRAW_PS_MULTI_BUF
				if t1:32 ~= 0 then
					t0:32 = 12 << ag3d.SPI_SHADER_PGM_RSRC2_PS_USER_SGPR_SHIFT
				end
				mem32[stack + frame.ud + 4] = t0:32
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_PGM_RSRC1_PS
				addr_stack @a2, frame.ud
				a3 = 2
				a4 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_regs
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_PGM_RSRC3_PS
				movi @a2:32, 0x003fffff     // WAVE_LIMIT=0x3f | CU_EN=0xffff
				a3 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_PGM_RSRC4_PS
				movi @a2:32, 0x0000ffff
				a3 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_reg1
				if res == 0 then
					goto .fail_rb
				end

				// PS USER_DATA 0..5 (or 0..11 when AMD_GFX_DRAW_PS_MULTI_BUF):
				//   s[0:1]=fs_tex_table_va, s[2:3]=buf0 (0; bind via emit_bind_fs_buf),
				//   s[4:5]=fs_unif_va, s[6:11]=buf1..3 (0 when multi-buf)
				t0 = mem64[desc + AmdGfxDrawDesc.fs_tex_table_gpu_va]
				mem32[stack + frame.ud + 0] = t0:32
				t0 >>= 32
				mem32[stack + frame.ud + 4] = t0:32
				t0:32 = 0
				mem32[stack + frame.ud + 8] = t0:32
				mem32[stack + frame.ud + 12] = t0:32
				t0 = mem64[desc + AmdGfxDrawDesc.fs_unif_gpu_va]
				mem32[stack + frame.ud + 16] = t0:32
				t0 >>= 32
				mem32[stack + frame.ud + 20] = t0:32
				a3 = 6
				t1:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
				t1:32 &= AMD_GFX_DRAW_PS_MULTI_BUF
				if t1:32 ~= 0 then
					t0:32 = 0
					mem32[stack + frame.ud + 24] = t0:32
					mem32[stack + frame.ud + 28] = t0:32
					mem32[stack + frame.ud + 32] = t0:32
					mem32[stack + frame.ud + 36] = t0:32
					mem32[stack + frame.ud + 40] = t0:32
					mem32[stack + frame.ud + 44] = t0:32
					a3 = 12
				end
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_USER_DATA_PS_0
				addr_stack @a2, frame.ud
				a4 = apm4r.PM4_SHADER_TYPE_GFX
				invoke apm4.emit_set_sh_regs
				if res == 0 then
					goto .fail_rb
				end

				// Interpolators: PERSP_CENTER_ENA in v0/v1, PS_W32_EN, NUM_INTERP = vs_num_params
				a0 := st
				movi @a1:32, ag3d.SPI_PS_INPUT_ENA
				a2 = ag3d.SPI_PS_INPUT_ENA_PERSP_CENTER_ENA_MASK
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_PS_INPUT_ADDR
				a2 = ag3d.SPI_PS_INPUT_ENA_PERSP_CENTER_ENA_MASK
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a2:32 = mem32[desc + AmdGfxDrawDesc.vs_num_params]
				movi @t0:32, ag3d.SPI_PS_IN_CONTROL_PS_W32_EN_MASK
				a2:32 |= t0:32
				a0 := st
				movi @a1:32, ag3d.SPI_PS_IN_CONTROL
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_BARYC_CNTL
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_PS_INPUT_CNTL_0
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_PS_INPUT_CNTL_1
				a2 = 1
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_PS_INPUT_CNTL_2
				a2 = 2
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_PS_INPUT_CNTL_2 + 4
				a2 = 3
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_PS_INPUT_CNTL_2 + 8
				a2 = 4 | (1 << 10)
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				// PS color export format (SPI_SHADER_COL_FORMAT.COL0) from the format table:
				//   FP16_ABGR (4) for packed and half formats, 32_R (1) for R32_UINT,
				//   32_ABGR (9) for R32F/RGBA32F, 0 (disabled) for a depth-only pass.
				//   The fragment shader must export the matching component count; CB_SHADER_MASK
				//   carries it (color_fmt_chan: 0x1 R, 0x3 RG, 0xf RGBA).
				a2:32 = 0
				t0:32 = mem32[desc + AmdGfxDrawDesc.color_swap]
				movi @t1:32, AMD_GFX_COLOR_NONE
				if t0:32 ~= t1:32 then
					addr.near @t1, color_fmt_spi
					a2:32 = mem32[t1 + t0 * 4]
				end
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_COL_FORMAT
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.SPI_SHADER_Z_FORMAT
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				// 7. Linear color target MRT0, or disabled for depth-only
				t0:32 = mem32[desc + AmdGfxDrawDesc.color_swap]
				movi @t1:32, AMD_GFX_COLOR_NONE
				if t0:32 == t1:32 then
					a0 := st
					movi @a1:32, ag3d.CB_TARGET_MASK
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.CB_SHADER_MASK
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.CB_COLOR_CONTROL
					a2 = ag3d.CB_DISABLE << ag3d.CB_COLOR_CONTROL_MODE_SHIFT
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.CB_BLEND0_CONTROL
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.SX_PS_DOWNCONVERT
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.SX_BLEND_OPT_EPSILON
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.SX_BLEND_OPT_CONTROL
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.CB_COLOR0_INFO
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
				else
					// CB_TARGET_MASK / CB_SHADER_MASK channel enables from the format table
					t0:32 = mem32[desc + AmdGfxDrawDesc.color_swap]
					addr.near @t1, color_fmt_chan
					a2:32 = mem32[t1 + t0 * 4]
					t0:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
					t0:32 >>= AMD_GFX_DRAW_COLOR_SHIFT
					t0:32 ^= 15
					a2:32 &= t0:32
					a0 := st
					movi @a1:32, ag3d.CB_TARGET_MASK
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					t0:32 = mem32[desc + AmdGfxDrawDesc.color_swap]
					addr.near @t1, color_fmt_chan
					a2:32 = mem32[t1 + t0 * 4]
					a0 := st
					movi @a1:32, ag3d.CB_SHADER_MASK
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.CB_COLOR_CONTROL
					movi @a2:32, (ag3d.CB_NORMAL << ag3d.CB_COLOR_CONTROL_MODE_SHIFT) | (ag3d.ROP3_COPY << ag3d.CB_COLOR_CONTROL_ROP3_SHIFT)
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end

					a2:32 = 0
					t0:32 = mem32[desc + AmdGfxDrawDesc.color_swap]
					addr.near @t1, color_fmt_info
					t0:32 = mem32[t1 + t0 * 4]
					t0:32 &= ag3d.CB_COLOR0_INFO_BLEND_BYPASS_MASK
					if t0:32 == 0 then
						t0:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
						t1:32 = t0:32
						t1:32 &= AMD_GFX_DRAW_EQUATION
						if t1:32 ~= 0 then
							a2:32 = t0:32
							a2:32 >>= 5
							a2:32 &= 3
							a2:32 |= 4
						else
							t1:32 = t0:32
							t1:32 &= AMD_GFX_DRAW_BLEND_ALPHA
							t0:32 &= AMD_GFX_DRAW_BLEND_PREMUL | AMD_GFX_DRAW_BLEND_ADDITIVE
							if t1:32 ~= 0 then
								a2 = 1
							elseif t0:32 == AMD_GFX_DRAW_BLEND_ADDITIVE then
								a2 = 3
							elseif t0:32 ~= 0 then
								a2 = 2
							end
						end
					end
					mem32[stack + frame.blend] = a2:32
					addr.near @t1, blend_control
					a2:32 = mem32[t1 + a2 * 4]
					a0 := st
					movi @a1:32, ag3d.CB_BLEND0_CONTROL
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end

					// RB+ downconvert + blend-opt state from the format table (optimization hints only):
					//   SX_PS_DOWNCONVERT.MRT0 = V_028754_SX_RT_EXPORT_8_8_8_8 (5) for the 8-bit 4-channel
					//   targets (RGBA8/BGRA8/sRGB/SNORM), NO_OPT (0) for R8/RG16F/floats/integer targets.
					//   SX_BLEND_OPT_EPSILON.MRT0 = 8BIT_FORMAT (7) for those same 8-bit targets, else 0.
					t0:32 = mem32[desc + AmdGfxDrawDesc.color_swap]
					addr.near @t1, color_fmt_down
					a2:32 = mem32[t1 + t0 * 4]
					a0 := st
					movi @a1:32, ag3d.SX_PS_DOWNCONVERT
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					t0:32 = mem32[desc + AmdGfxDrawDesc.color_swap]
					addr.near @t1, color_fmt_eps
					a2:32 = mem32[t1 + t0 * 4]
					a0 := st
					movi @a1:32, ag3d.SX_BLEND_OPT_EPSILON
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.SX_BLEND_OPT_CONTROL
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					t0:32 = mem32[stack + frame.blend]
					addr.near @t1, blend_opt
					a2:32 = mem32[t1 + t0 * 4]
					a0 := st
					movi @a1:32, ag3d.SX_MRT0_BLEND_OPT
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end

					t0 = mem64[desc + AmdGfxDrawDesc.color_gpu_va]
					t0 >>= 8
					a2:32 = t0:32
					a0 := st
					movi @a1:32, ag3d.CB_COLOR0_BASE
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					t0 = mem64[desc + AmdGfxDrawDesc.color_gpu_va]
					t0 >>= 40
					t0:32 &= 0xff
					a2:32 = t0:32
					a0 := st
					movi @a1:32, ag3d.CB_COLOR0_BASE_EXT
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.CB_COLOR0_VIEW
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.CB_COLOR0_ATTRIB
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end

					// CB_COLOR0_INFO straight from the format table (FORMAT | NUMBER_TYPE | COMP_SWAP |
					// BLEND_CLAMP/BYPASS | SIMPLE_FLOAT | ROUND_MODE) — see the color_formats region.
					t0:32 = mem32[desc + AmdGfxDrawDesc.color_swap]
					addr.near @t1, color_fmt_info
					a2:32 = mem32[t1 + t0 * 4]
					a0 := st
					movi @a1:32, ag3d.CB_COLOR0_INFO
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end

					// CB_COLOR0_ATTRIB2: MIP0_WIDTH(pitch_px-1) | MIP0_HEIGHT(h-1)
					t0:32 = mem32[stack + frame.pitch_px]
					t0:32 -= 1
					t0:32 <<= ag3d.CB_COLOR0_ATTRIB2_MIP0_WIDTH_SHIFT
					a2:32 = mem32[desc + AmdGfxDrawDesc.height]
					a2:32 -= 1
					a2:32 |= t0:32
					a0 := st
					movi @a1:32, ag3d.CB_COLOR0_ATTRIB2
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end

					// CB_COLOR0_ATTRIB3: MIP0_DEPTH(1) | SW_LINEAR(0) | RESOURCE_2D(1) | RESOURCE_LEVEL(1)
					a0 := st
					movi @a1:32, ag3d.CB_COLOR0_ATTRIB3
					movi @a2:32, 1 | (apm4r.RADEON_RESOURCE_2D << ag3d.CB_COLOR0_ATTRIB3_RESOURCE_TYPE_SHIFT) | (1 << ag3d.CB_COLOR0_ATTRIB3_RESOURCE_LEVEL_SHIFT)
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.CB_COLOR0_DCC_CONTROL
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
				end

				// 8. Optional Hardware Depth Buffer (DB Z32_FLOAT, SW_64KB_Z)
				a0 := st
				movi @a1:32, ag3d.DB_RENDER_CONTROL
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.DB_RENDER_OVERRIDE
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.DB_RENDER_OVERRIDE2
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.DB_EQAA
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.DB_ALPHA_TO_MASK
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				movi @a2:32, ag3d.EARLY_Z_THEN_LATE_Z << ag3d.DB_SHADER_CONTROL_Z_ORDER_SHIFT
				t0:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
				t0:32 &= AMD_GFX_DRAW_KILL_ENABLE
				if t0:32 ~= 0 then
					a2:32 |= ag3d.DB_SHADER_CONTROL_KILL_ENABLE_MASK
				end
				a0 := st
				movi @a1:32, ag3d.DB_SHADER_CONTROL
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end
				a0 := st
				movi @a1:32, ag3d.DB_STENCIL_INFO
				a2 = 0
				invoke apm4.emit_set_context_reg1
				if res == 0 then
					goto .fail_rb
				end

				t0 = mem64[desc + AmdGfxDrawDesc.depth_gpu_va]
				if t0 ~= 0 then
					movi @a2:32, ag3d.DB_DEPTH_CONTROL_Z_ENABLE_MASK | ag3d.DB_DEPTH_CONTROL_Z_WRITE_ENABLE_MASK | (ag3d.FRAG_LESS << ag3d.DB_DEPTH_CONTROL_ZFUNC_SHIFT)
					t0:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
					t1:32 = t0:32
					t1:32 &= AMD_GFX_DRAW_REVZ
					if t1:32 ~= 0 then
						movi @a2:32, ag3d.DB_DEPTH_CONTROL_Z_ENABLE_MASK | ag3d.DB_DEPTH_CONTROL_Z_WRITE_ENABLE_MASK | (ag3d.FRAG_GREATER << ag3d.DB_DEPTH_CONTROL_ZFUNC_SHIFT)
					end
					t1:32 = t0:32
					t1:32 &= AMD_GFX_DRAW_DEPTH_NO_WRITE
					if t1:32 ~= 0 then
						movi @t1:32, ~ag3d.DB_DEPTH_CONTROL_Z_WRITE_ENABLE_MASK
						a2:32 &= t1:32
					end
					a0 := st
					movi @a1:32, ag3d.DB_DEPTH_CONTROL
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.DB_RESERVED_REG_2
					movi @a2:32, 1 << ag3d.DB_RESERVED_REG_2_RESOURCE_LEVEL_SHIFT
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.DB_Z_INFO
					movi @a2:32, ag3d.Z_32_FLOAT | (apm4r.ADDR_SW_64KB_Z_X << ag3d.DB_Z_INFO_SW_MODE_SHIFT) | ag3d.DB_Z_INFO_ZRANGE_PRECISION_MASK
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					t0 = mem64[desc + AmdGfxDrawDesc.depth_gpu_va]
					t0 >>= 8
					a2:32 = t0:32
					a0 := st
					movi @a1:32, ag3d.DB_Z_READ_BASE
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					t0 = mem64[desc + AmdGfxDrawDesc.depth_gpu_va]
					t0 >>= 8
					a2:32 = t0:32
					a0 := st
					movi @a1:32, ag3d.DB_Z_WRITE_BASE
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					t0 = mem64[desc + AmdGfxDrawDesc.depth_gpu_va]
					t0 >>= 40
					t0:32 &= 0xff
					a2:32 = t0:32
					a0 := st
					movi @a1:32, ag3d.DB_Z_READ_BASE_HI
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					t0 = mem64[desc + AmdGfxDrawDesc.depth_gpu_va]
					t0 >>= 40
					t0:32 &= 0xff
					a2:32 = t0:32
					a0 := st
					movi @a1:32, ag3d.DB_Z_WRITE_BASE_HI
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					t0:32 = mem32[desc + AmdGfxDrawDesc.height]
					t0:32 -= 1
					t0:32 <<= ag3d.DB_DEPTH_SIZE_XY_Y_MAX_SHIFT
					a2:32 = mem32[desc + AmdGfxDrawDesc.width]
					a2:32 -= 1
					a2:32 |= t0:32
					a0 := st
					movi @a1:32, ag3d.DB_DEPTH_SIZE_XY
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.DB_DEPTH_VIEW
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.DB_HTILE_SURFACE
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
				else
					a0 := st
					movi @a1:32, ag3d.DB_DEPTH_CONTROL
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
					a0 := st
					movi @a1:32, ag3d.DB_Z_INFO
					a2 = 0
					invoke apm4.emit_set_context_reg1
					if res == 0 then
						goto .fail_rb
					end
				end

				// 9. VGT_PRIMITIVE_TYPE = TRILIST (PKT3_SET_UCONFIG_REG_INDEX idx=1) + DRAW_INDEX_AUTO or DRAW_INDEX_2
				a0 := st
				movi @a1:32, ag3d.VGT_PRIMITIVE_TYPE
				a2 = apm4r.DI_PT_TRILIST
				a3 = 1
				invoke apm4.emit_set_uconfig_reg_idx1
				if res == 0 then
					goto .fail_rb
				end

				// If AMD_GFX_DRAW_STATE_ONLY: emit PKT3_NUM_INSTANCES(1) + optional PKT3_INDEX_TYPE and return!
				t0:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
				t0:32 &= AMD_GFX_DRAW_STATE_ONLY
				if t0:32 ~= 0 then
					t0 = mem64[st + apm4.AmdPm4Stream.dwords]
					t1 := t0
					t1 += 4
					a0 = mem64[st + apm4.AmdPm4Stream.cap]
					if t1 >u a0 then
						goto .fail_rb
					end
					a1 = mem64[st + apm4.AmdPm4Stream.base]
					t1 := t0
					t1 <<= 2
					a1 += t1
					movi @a2:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_NUM_INSTANCES << apm4r.PM4_OPCODE_SHIFT)
					mem32[a1 + 0] = a2:32
					a2:32 = 1
					mem32[a1 + 4] = a2:32
					t0 += 2
					a3:32 = mem32[desc + AmdGfxDrawDesc.idx_type]
					if a3:32 ~= 0 then
						a3:32 -= 1
						movi @a2:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (apm4r.PKT3_INDEX_TYPE << apm4r.PM4_OPCODE_SHIFT)
						mem32[a1 + 8] = a2:32
						mem32[a1 + 12] = a3:32
						t0 += 2
					end
					mem64[st + apm4.AmdPm4Stream.dwords] = t0
					res = 1
					goto .done
				end

				a3:32 = mem32[desc + AmdGfxDrawDesc.idx_type]
				if a3:32 == 0 then
					a0 := st
					a1:32 = mem32[desc + AmdGfxDrawDesc.vertex_count]
					a2 = 1
					invoke apm4.emit_draw_auto
					if res == 0 then
						goto .fail_rb
					end
				else
					a3:32 -= 1              // 1->VGT_INDEX_16(0), 2->VGT_INDEX_32(1), 3->VGT_INDEX_8(2)
					a0 := st
					a1 = mem64[desc + AmdGfxDrawDesc.idx_gpu_va]
					a2:32 = mem32[desc + AmdGfxDrawDesc.vertex_count]
					a4 = 1
					invoke apm4.emit_draw_index2
					if res == 0 then
						goto .fail_rb
					end
				end

				t0:32 = mem32[desc + AmdGfxDrawDesc.draw_flags]
				t0:32 &= AMD_GFX_DRAW_NO_FLUSH
				if t0:32 ~= 0 then
					res = 1
					goto .done
				end

				// 10. Drain PS -> flush & invalidate CB/DB -> EOP GL2 writeback so rendered pixels are host-visible
				a0 := st
				a1 = ag10r.PS_PARTIAL_FLUSH
				a2 = apm4r.EVENT_INDEX_PARTIAL_FLUSH
				a3 = 0                      // apm4r.PM4_SHADER_TYPE_GFX = 0
				invoke apm4.emit_event_write
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				a1 = ag10r.CACHE_FLUSH_AND_INV_TS_EVENT
				a2 = 0                      // EOP_DATA_SEL_DISCARD | EOP_DST_SEL_MEM = 0
				a3 = 0
				a4 = 0
				movi @a5:32, apm4r.RELEASE_MEM_GL2_WB | apm4r.RELEASE_MEM_GL2_INV
				invoke apm4.emit_release_mem
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
				a2 = 0                      // apm4r.PM4_SHADER_TYPE_GFX = 0
				invoke apm4.emit_acquire_mem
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

	// emit_draw_fast(arg0=AmdPm4Stream*, arg1=vs_unif_va_or_0, arg2=fs_unif_va_or_0, arg3=count, arg4=idx_va_or_0) -> ret0=1/0
	// Ultra-low-overhead state-preserving draw (inline leaf, zero calls!):
	//   - Optional 4-dw SET_SH_REG(SPI_SHADER_USER_DATA_VS_4..5) when arg1 != 0
	//   - Optional 4-dw SET_SH_REG(SPI_SHADER_USER_DATA_PS_4..5) when arg2 != 0
	//   - 6-dw PKT3_DRAW_INDEX_2 (when arg4 != 0) or 3-dw PKT3_DRAW_INDEX_AUTO (when arg4 == 0)
	// Typical indexed multi-object draw (unique VS MVP): ONLY 10 dwords (40 bytes) in ~4 ns CPU!
	emit_draw_fast:
		do
			let st @ abi.arg0, vs_u @ abi.arg1, fs_u @ abi.arg2, cnt @ abi.arg3, idx_va @ abi.arg4
			let dw @ abi.arg5, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			if cnt:32 == 0 then
				res = 0
				ret
			end
			dw = mem64[st + apm4.AmdPm4Stream.dwords]
			// Worst-case size = 4 + 4 + 6 = 14 dwords; check space up front for atomic guarantee
			scr := dw
			scr += 14
			ptr = mem64[st + apm4.AmdPm4Stream.cap]
			if scr >u ptr then
				res = 0
				ret
			end
			ptr = mem64[st + apm4.AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			scr := dw
			scr <<= 2
			ptr += scr

			// Optional VS uniform pointer (SPI_SHADER_USER_DATA_VS_4..5)
			if vs_u ~= 0 then
				movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
				mem32[ptr + 0] = scr:32
				movi @scr:32, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 16) - apm4r.SI_SH_REG_OFFSET) >> 2
				mem32[ptr + 4] = scr:32
				mem32[ptr + 8] = vs_u:32
				scr := vs_u
				scr >>= 32
				mem32[ptr + 12] = scr:32
				ptr += 16
				dw += 4
			end

			// Optional PS uniform pointer (SPI_SHADER_USER_DATA_PS_4..5)
			if fs_u ~= 0 then
				movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
				mem32[ptr + 0] = scr:32
				movi @scr:32, (ag3d.SPI_SHADER_USER_DATA_PS_4 - apm4r.SI_SH_REG_OFFSET) >> 2
				mem32[ptr + 4] = scr:32
				mem32[ptr + 8] = fs_u:32
				scr := fs_u
				scr >>= 32
				mem32[ptr + 12] = scr:32
				ptr += 16
				dw += 4
			end

			if idx_va ~= 0 then
				movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (4 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_2 << apm4r.PM4_OPCODE_SHIFT)
				mem32[ptr + 0] = scr:32
				mem32[ptr + 4] = cnt:32
				mem32[ptr + 8] = idx_va:32
				scr := idx_va
				scr >>= 32
				mem32[ptr + 12] = scr:32
				mem32[ptr + 16] = cnt:32
				scr:32 = apm4r.DI_SRC_SEL_DMA
				mem32[ptr + 20] = scr:32
				dw += 6
			else
				movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_AUTO << apm4r.PM4_OPCODE_SHIFT)
				mem32[ptr + 0] = scr:32
				mem32[ptr + 4] = cnt:32
				scr:32 = apm4r.DI_SRC_SEL_AUTO_INDEX
				mem32[ptr + 8] = scr:32
				dw += 3
			end
			mem64[st + apm4.AmdPm4Stream.dwords] = dw
			res = 1
			ret
		end

	// emit_timestamp(arg0=AmdPm4Stream*, arg1=ts_gpu_va_8b_aligned) -> ret0=1/0
	// Writes 64-bit GPU hardware timestamp (BOTTOM_OF_PIPE_TS) to ts_gpu_va.
	emit_timestamp:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let res @ abi.ret0
			frame save abi.lr, align 16
				if a0 == 0 then
					res = 0
					goto .done
				end
				if a1 == 0 then
					res = 0
					goto .done
				end
				a3 := a1
				a1 = ag10r.BOTTOM_OF_PIPE_TS
				movi @a2:32, apm4r.EOP_DATA_SEL_TIMESTAMP | apm4r.EOP_DST_SEL_MEM
				a4 = 0
				movi @a5:32, apm4r.RELEASE_MEM_GL2_WB | apm4r.RELEASE_MEM_GL2_INV
				invoke apm4.emit_release_mem
				.done:
			end
			ret
		end

	// emit_end_pass(arg0=AmdPm4Stream*, arg1=opt_ts_gpu_va_or_0) -> ret0=1/0
	// Drains PS, flushes CB/DB + GL2 writeback/invalidate, and optionally writes EOP GPU timestamp.
	emit_end_pass:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let st @ abi.s0, ts_va @ abi.s1, saved_dw @ abi.s2, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				if a0 == 0 then
					res = 0
					goto .done
				end
				st := a0
				ts_va := a1
				saved_dw = mem64[st + apm4.AmdPm4Stream.dwords]

				a0 := st
				a1 = ag10r.PS_PARTIAL_FLUSH
				a2 = apm4r.EVENT_INDEX_PARTIAL_FLUSH
				a3 = 0
				invoke apm4.emit_event_write
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				a1 = ag10r.CACHE_FLUSH_AND_INV_TS_EVENT
				a2 = 0                      // EOP_DATA_SEL_DISCARD = 0
				a3 := ts_va
				if ts_va ~= 0 then
					movi @a2:32, apm4r.EOP_DATA_SEL_TIMESTAMP | apm4r.EOP_DST_SEL_MEM
				end
				a4 = 0
				movi @a5:32, apm4r.RELEASE_MEM_GL2_WB | apm4r.RELEASE_MEM_GL2_INV
				invoke apm4.emit_release_mem
				if res == 0 then
					goto .fail_rb
				end

				a0 := st
				movi @a1:32, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
				a2 = 0
				invoke apm4.emit_acquire_mem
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

	// emit_viewport(arg0=AmdPm4Stream*, arg1=AmdGfxViewport*) -> ret0=1/0
	// Programs hardware viewport transform (PA_CL_VPORT_X/YSCALE/OFFSET) AND hardware
	// scissor clip rect (PA_SC_VPORT_SCISSOR_0_TL/BR) for exact visible-window scaling
	// or multiple independent draw regions within the same framebuffer pass!
	emit_viewport:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let st @ abi.s0, vp @ abi.s1, ndw @ abi.s2, ptr @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				if a0 == 0 then
					res = 0
					goto .done
				end
				if a1 == 0 then
					res = 0
					goto .done
				end
				st := a0
				vp := a1
				t0 = mem64[st + apm4.AmdPm4Stream.dwords]
				ndw := t0
				ndw += 14

				a0:32 = mem32[vp + AmdGfxViewport.w]
				if a0:32 == 0 then
					res = 0
					goto .done
				end
				a1:32 = mem32[vp + AmdGfxViewport.h]
				if a1:32 == 0 then
					res = 0
					goto .done
				end
				a2:32 = mem32[vp + AmdGfxViewport.x]
				a0:32 += a2:32              // x2 = x + w
				movi @t1:32, 16384
				if a0:32 >u t1:32 then
					res = 0
					goto .done
				end
				a3:32 = mem32[vp + AmdGfxViewport.y]
				a1:32 += a3:32              // y2 = y + h
				if a1:32 >u t1:32 then
					res = 0
					goto .done
				end

				// Need 4 + 6 + 4 = 14 dwords (atomic check)
				t1 = mem64[st + apm4.AmdPm4Stream.cap]
				if ndw >u t1 then
					res = 0
					goto .done
				end
				ptr = mem64[st + apm4.AmdPm4Stream.base]
				if ptr == 0 then
					res = 0
					goto .done
				end
				t0 <<= 2
				ptr += t0

				// Compute TL = x | (y<<16) | WINDOW_OFFSET_DISABLE(1<<31), BR = x2 | (y2<<16)
				a3:32 <<= 16
				a2:32 |= a3:32
				movi @t0:32, 0x80000000
				a2:32 |= t0:32              // TL
				a1:32 <<= 16
				a0:32 |= a1:32              // BR

				// 1. Atomic 4-dw SET_CONTEXT_REG: PA_SC_VPORT_SCISSOR_0_TL + BR (2 regs)
				movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
				mem32[ptr + 0] = t0:32
				movi @t1:32, (ag3d.PA_SC_VPORT_SCISSOR_0_TL - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
				mem32[ptr + 4] = t1:32
				mem32[ptr + 8] = a2:32
				mem32[ptr + 12] = a0:32

				// 2. Atomic 4-dw SET_CONTEXT_REG: PA_SC_WINDOW_SCISSOR_TL + BR (2 regs)
				mem32[ptr + 16] = t0:32
				movi @t1:32, (ag3d.PA_SC_WINDOW_SCISSOR_TL - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
				mem32[ptr + 20] = t1:32
				mem32[ptr + 24] = a2:32
				mem32[ptr + 28] = a0:32

				// 3. Atomic 6-dw SET_CONTEXT_REG: PA_CL_VPORT_XSCALE, XOFFSET, YSCALE, YOFFSET (4 regs)
				movi @t0:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (4 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
				mem32[ptr + 32] = t0:32
				movi @t1:32, (ag3d.PA_CL_VPORT_XSCALE - apm4r.SI_CONTEXT_REG_OFFSET) >> 2
				mem32[ptr + 36] = t1:32

				// XSCALE = w * 0.5f, XOFFSET = (2*x + w) * 0.5f
				a0:32 = mem32[vp + AmdGfxViewport.w]
				invoke _u32_half_f32
				mem32[ptr + 40] = res:32
				a0:32 = mem32[vp + AmdGfxViewport.x]
				a0:32 <<= 1
				t0:32 = mem32[vp + AmdGfxViewport.w]
				a0:32 += t0:32
				invoke _u32_half_f32
				mem32[ptr + 44] = res:32

				// YSCALE = -h * 0.5f, YOFFSET = (2*y + h) * 0.5f
				a0:32 = mem32[vp + AmdGfxViewport.h]
				invoke _u32_half_f32
				movi @t0:32, 0x80000000
				res:32 ^= t0:32
				mem32[ptr + 48] = res:32
				a0:32 = mem32[vp + AmdGfxViewport.y]
				a0:32 <<= 1
				t0:32 = mem32[vp + AmdGfxViewport.h]
				a0:32 += t0:32
				invoke _u32_half_f32
				mem32[ptr + 52] = res:32

				mem64[st + apm4.AmdPm4Stream.dwords] = ndw
				res = 1
				.done:
			end
			ret
		end

	// emit_draw_indirect(arg0=AmdPm4Stream*, arg1=vs_buf0_va_or_0, arg2=indirect_va, arg3=byte_off) -> ret0=1/0
	// Inline leaf (zero calls!): optional SET_SH_REG(VS_4..5) + PKT3_SET_BASE + PKT3_DRAW_INDEX_INDIRECT.
	// Targets VS_6/VS_7 for base_vertex/start_instance so VS_0..5 (vb_va, stride, vs_buf0_va) stay intact!
	// Caller binds index buffer once via apm4.emit_index_base() before indirect draws.
	emit_draw_indirect:
		do
			let st @ abi.arg0, vs_b0 @ abi.arg1, ind_va @ abi.arg2, boff @ abi.arg3
			let dw @ abi.arg4, ndw @ abi.arg5, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			if ind_va == 0 then
				res = 0
				ret
			end
			scr := ind_va
			scr &= 3
			if scr ~= 0 then
				res = 0
				ret
			end
			scr:32 = boff:32
			scr:32 &= 3
			if scr:32 ~= 0 then
				res = 0
				ret
			end
			dw = mem64[st + apm4.AmdPm4Stream.dwords]
			ptr = mem64[st + apm4.AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			ndw := dw
			ndw += 17                   // worst case: 4 (VS_4..5) + 4 (VS_8..9) + 4 (SET_BASE) + 5 (DRAW_INDEX_INDIRECT)
			scr = mem64[st + apm4.AmdPm4Stream.cap]
			if ndw >u scr then
				res = 0
				ret
			end
			scr := dw
			scr <<= 2
			ptr += scr

			// Optional VS_4..5 (vs_unif_va) + VS_8..9 (vs_buf0_va) update
			if vs_b0 ~= 0 then
				movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
				mem32[ptr + 0] = scr:32
				mem32[ptr + 16] = scr:32
				movi @scr:32, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 16) - apm4r.SI_SH_REG_OFFSET) >> 2
				mem32[ptr + 4] = scr:32
				movi @scr:32, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 32) - apm4r.SI_SH_REG_OFFSET) >> 2
				mem32[ptr + 20] = scr:32
				mem32[ptr + 8] = vs_b0:32
				mem32[ptr + 24] = vs_b0:32
				scr := vs_b0
				scr >>= 32
				mem32[ptr + 12] = scr:32
				mem32[ptr + 28] = scr:32
				ptr += 32
				dw += 8
			end

			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_BASE << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 0] = scr:32
			scr:32 = 1
			mem32[ptr + 4] = scr:32
			mem32[ptr + 8] = ind_va:32
			scr := ind_va
			scr >>= 32
			mem32[ptr + 12] = scr:32

			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (3 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_DRAW_INDEX_INDIRECT << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 16] = scr:32
			mem32[ptr + 20] = boff:32
			movi @scr:32, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 24) - apm4r.SI_SH_REG_OFFSET) >> 2
			mem32[ptr + 24] = scr:32
			movi @scr:32, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 28) - apm4r.SI_SH_REG_OFFSET) >> 2
			mem32[ptr + 28] = scr:32
			scr:32 = apm4r.DI_SRC_SEL_DMA
			mem32[ptr + 32] = scr:32
			dw += 9
			mem64[st + apm4.AmdPm4Stream.dwords] = dw
			res = 1
			ret
		end

	// emit_bind_vs_buf(arg0=AmdPm4Stream*, arg1=slot(0..3), arg2=buf_gpu_va) -> ret0=1/0
	// Binds VS storage buffer slot 0..3 to SPI_SHADER_USER_DATA_VS_(8 + slot*2 .. 9 + slot*2).
	emit_bind_vs_buf:
		do
			let st @ abi.arg0, slot @ abi.arg1, va @ abi.arg2
			let dw @ abi.arg3, ndw @ abi.arg4, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			if slot:32 >=u 4 then
				res = 0
				ret
			end
			dw = mem64[st + apm4.AmdPm4Stream.dwords]
			ptr = mem64[st + apm4.AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			ndw := dw
			ndw += 4
			scr = mem64[st + apm4.AmdPm4Stream.cap]
			if ndw >u scr then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 0] = scr:32
			scr:32 = slot:32
			scr:32 <<= 1
			movi @dw:32, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 32) - apm4r.SI_SH_REG_OFFSET) >> 2
			scr:32 += dw:32
			mem32[ptr + 4] = scr:32
			mem32[ptr + 8] = va:32
			scr := va
			scr >>= 32
			mem32[ptr + 12] = scr:32
			mem64[st + apm4.AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_bind_fs_buf(arg0=AmdPm4Stream*, arg1=slot(0..3), arg2=buf_gpu_va) -> ret0=1/0
	// Binds FS storage buffer slot 0 -> PS_2..3 (s[2:3]), slots 1..3 -> PS_6..11 (s[6:11]).
	emit_bind_fs_buf:
		do
			let st @ abi.arg0, slot @ abi.arg1, va @ abi.arg2
			let dw @ abi.arg3, ndw @ abi.arg4, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			if slot:32 >=u 4 then
				res = 0
				ret
			end
			dw = mem64[st + apm4.AmdPm4Stream.dwords]
			ptr = mem64[st + apm4.AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			ndw := dw
			ndw += 4
			scr = mem64[st + apm4.AmdPm4Stream.cap]
			if ndw >u scr then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			if slot:32 == 0 then
				movi @scr:32, ((ag3d.SPI_SHADER_USER_DATA_PS_0 + 8) - apm4r.SI_SH_REG_OFFSET) >> 2
			else
				scr:32 = slot:32
				scr:32 <<= 1
				movi @dw:32, ((ag3d.SPI_SHADER_USER_DATA_PS_0 + 16) - apm4r.SI_SH_REG_OFFSET) >> 2
				scr:32 += dw:32
			end
			movi @dw:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 0] = dw:32
			mem32[ptr + 4] = scr:32
			mem32[ptr + 8] = va:32
			scr := va
			scr >>= 32
			mem32[ptr + 12] = scr:32
			mem64[st + apm4.AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_bind_fs_tex(arg0=AmdPm4Stream*, arg1=tex_table_gpu_va) -> ret0=1/0
	// Rebinds PS texture descriptor table mid-pass (SPI_SHADER_USER_DATA_PS_0..1 = s[0:1]).
	emit_bind_fs_tex:
		do
			let st @ abi.arg0, va @ abi.arg1
			let dw @ abi.arg2, ndw @ abi.arg3, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			dw = mem64[st + apm4.AmdPm4Stream.dwords]
			ptr = mem64[st + apm4.AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			ndw := dw
			ndw += 4
			scr = mem64[st + apm4.AmdPm4Stream.cap]
			if ndw >u scr then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (2 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 0] = scr:32
			movi @scr:32, (ag3d.SPI_SHADER_USER_DATA_PS_0 - apm4r.SI_SH_REG_OFFSET) >> 2
			mem32[ptr + 4] = scr:32
			mem32[ptr + 8] = va:32
			scr := va
			scr >>= 32
			mem32[ptr + 12] = scr:32
			mem64[st + apm4.AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	// emit_bind_vs_vb(arg0=AmdPm4Stream*, arg1=vb_gpu_va, arg2=vb_stride) -> ret0=1/0
	// Rebinds VS vertex buffer VA & byte stride mid-pass (SPI_SHADER_USER_DATA_VS_0..2 = s[0:2]).
	emit_bind_vs_vb:
		do
			let st @ abi.arg0, va @ abi.arg1, stride @ abi.arg2
			let dw @ abi.arg3, ndw @ abi.arg4, ptr @ abi.t0, scr @ abi.t1, res @ abi.ret0
			if st == 0 then
				res = 0
				ret
			end
			dw = mem64[st + apm4.AmdPm4Stream.dwords]
			ptr = mem64[st + apm4.AmdPm4Stream.base]
			if ptr == 0 then
				res = 0
				ret
			end
			ndw := dw
			ndw += 5
			scr = mem64[st + apm4.AmdPm4Stream.cap]
			if ndw >u scr then
				res = 0
				ret
			end
			dw <<= 2
			ptr += dw
			movi @scr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (3 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_SH_REG << apm4r.PM4_OPCODE_SHIFT)
			mem32[ptr + 0] = scr:32
			movi @scr:32, (ag3d.SPI_SHADER_USER_DATA_VS_0 - apm4r.SI_SH_REG_OFFSET) >> 2
			mem32[ptr + 4] = scr:32
			mem32[ptr + 8] = va:32
			scr := va
			scr >>= 32
			mem32[ptr + 12] = scr:32
			mem32[ptr + 16] = stride:32
			mem64[st + apm4.AmdPm4Stream.dwords] = ndw
			res = 1
			ret
		end

	end
end
