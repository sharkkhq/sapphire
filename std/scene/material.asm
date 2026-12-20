// std/scene/material.asm — Layer 0/1: Freestanding Reusable PBR Material Format (`.kmat`)
// Dependencies: Layer 1 only (std/parse.asm). Zero OS, zero graphics-API dependencies.
// Emits 0 bytes on import, preserves x18. All routines contract-verified by sapphire advise --contracts.
//
// Provides:
//   - MaterialPbr (64 bytes = 4 x vec4, std140/GPU-uniform aligned, 1:1 with glTF 2.0 metallic-roughness)
//   - Binary `.kmat` container (16B KmatHeader + N * 64B MaterialPbr) pack & zero-copy validated parse
//   - Human-readable text `.kmat` parser (`key = value`, `#` comments, CRLF/LF safe) via std/parse.asm
//   - GGX microfacet + Schlick Fresnel PBR surface shader (`shade_lit`) with zero powf/expf

module_version 1, 0, 0

// ============================================================================
// Layer 0: Portable Constants & Structs (dual-arch aarch64/x86)
// ============================================================================

KMAT_MAGIC              = 0x54414d4b    // "KMAT" little-endian
KMAT_VERSION            = 1
MAT_TEX_NONE            = 0xffffffff

MAT_ALPHA_OPAQUE        = 0
MAT_ALPHA_MASK          = 1
MAT_ALPHA_BLEND         = 2

MAT_FLAG_DOUBLE_SIDED   = (1 << 0)
MAT_FLAG_UNLIT          = (1 << 1)
MAT_FLAG_ALPHA_SHIFT    = 2
MAT_FLAG_ALPHA_MASK     = (3 << 2)
MAT_FLAG_HAS_BASE_TEX   = (1 << 4)
MAT_FLAG_HAS_MR_TEX     = (1 << 5)
MAT_FLAG_HAS_NORMAL_TEX = (1 << 6)
MAT_FLAGS_VALID_MASK    = 0x7f

// 16-byte binary `.kmat` library header
struct KmatHeader
	magic:    u32       // +0  KMAT_MAGIC ("KMAT")
	version:  u16       // +4  KMAT_VERSION (1)
	flags:    u16       // +6  must be 0
	count:    u32       // +8  number of MaterialPbr records following header
	reserved: u32       // +12 must be 0
end
assert KmatHeader.SIZE == 16

// 64-byte GPU-uniform-aligned PBR Metallic-Roughness material (4 x vec4)
struct MaterialPbr
	base_r:         f32 // +0   linear baseColorFactor.r [0..1]
	base_g:         f32 // +4   linear baseColorFactor.g [0..1]
	base_b:         f32 // +8   linear baseColorFactor.b [0..1]
	base_a:         f32 // +12  linear baseColorFactor.a [0..1]
	emissive_r:     f32 // +16  linear emissiveFactor.r [>= 0]
	emissive_g:     f32 // +20  linear emissiveFactor.g [>= 0]
	emissive_b:     f32 // +24  linear emissiveFactor.b [>= 0]
	metallic:       f32 // +28  metallicFactor [0..1]
	roughness:      f32 // +32  roughnessFactor [0..1]
	ao_strength:    f32 // +36  occlusion strength [0..1]
	alpha_cutoff:   f32 // +40  alpha cutoff for MAT_ALPHA_MASK [0..1]
	ior:            f32 // +44  index of refraction [1.0..5.0]
	flags:          u32 // +48  MAT_FLAG_* bitfield
	base_color_tex: u32 // +52  texture index or MAT_TEX_NONE
	mr_tex:         u32 // +56  metallic-roughness texture index or MAT_TEX_NONE
	normal_tex:     u32 // +60  normal texture index or MAT_TEX_NONE
end
assert MaterialPbr.SIZE == 64

import "std/parse.asm" as prs

if_arch aarch64

	// ============================================================================
	// Machine-Checkable Contracts
	// ============================================================================

	contract init_default
		inputs    x0
		outputs   none
		clobbers  x1, x2, flags
		stack_max 0
		stack_net 0
	end

	contract init_gltf_default
		inputs    x0
		outputs   none
		clobbers  x1, x2, flags
		stack_max 0
		stack_net 0
	end

	contract is_finite_in_range
		inputs    v0, v1, v2
		outputs   x0
		clobbers  x1, flags
		stack_max 0
		stack_net 0
	end

	contract validate
		inputs    x0
		outputs   x0
		clobbers  x1..x5, v0..v2, flags
		stack_max 32
		stack_net 0
	end

	contract pack_kmat
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x1..x7, x9..x12, v0..v2, flags
		stack_max 80
		stack_net 0
	end

	contract parse_kmat
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x1..x7, x9..x12, v0..v2, flags
		stack_max 80
		stack_net 0
	end

	contract parse_text
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x15, v0..v4, flags
		stack_max 112
		stack_net 0
	end

	contract shade_lit
		inputs    x0, x1, x2, x3, x4, x5
		outputs   none
		clobbers  x0..x7, x9, v0..v7, v16..v31, flags
		stack_max 0
		stack_net 0
	end

	// ============================================================================
	// Implementation (Freestanding AArch64, ASIMD)
	// ============================================================================

	region text, requires=asimd, align=16

	align 8
	mat_f32_consts:
		f32 0.0             // [0]
		f32 1.0             // [4]
		f32 0.5             // [8]
		f32 1.5             // [12]
		f32 5.0             // [16]
		f32 1000000.0       // [20] max finite emissive bound
		f32 0.04            // [24] min GGX roughness
		f32 0.318309886     // [28] exact 1 / pi
		f32 0.14            // [32] hemisphere ambient term
		f32 1e-6            // [36] linear NdotV epsilon
		f32 2.8             // [40] directional key light radiance
		f32 1e-20           // [44] squared vector length epsilon
		f32 0.96            // [48] 1 - 0.04

		// Text `.kmat` keyword strings (NUL-terminated)
	k_base_color:   byte "base_color", 0
	k_emissive:     byte "emissive", 0
	k_metallic:     byte "metallic", 0
	k_roughness:    byte "roughness", 0
	k_ao:           byte "ao", 0
	k_alpha_mode:   byte "alpha_mode", 0
	k_alpha_cutoff: byte "alpha_cutoff", 0
	k_ior:          byte "ior", 0
	k_double_sided: byte "double_sided", 0
	k_unlit:        byte "unlit", 0
	k_base_tex:     byte "base_color_tex", 0
	k_mr_tex:       byte "mr_tex", 0
	k_normal_tex:   byte "normal_tex", 0
	v_opaque:       byte "opaque", 0
	v_mask:         byte "mask", 0
	v_blend:        byte "blend", 0
	v_true:         byte "true", 0
	v_false:        byte "false", 0
	v_none:         byte "none", 0

	align 4
	// init_default(x0=MaterialPbr*)
	// Friendly PBR default: white dielectric (metallic=0.0, roughness=0.5, ao=1.0, ior=1.5).
	init_default:
		cbz x0, .ret
		movi w1, 0x3f800000                 // 1.0f
		str w1,  [x0, MaterialPbr.base_r]
		str w1,  [x0, MaterialPbr.base_g]
		str w1,  [x0, MaterialPbr.base_b]
		str w1,  [x0, MaterialPbr.base_a]
		str wzr, [x0, MaterialPbr.emissive_r]
		str wzr, [x0, MaterialPbr.emissive_g]
		str wzr, [x0, MaterialPbr.emissive_b]
		str wzr, [x0, MaterialPbr.metallic]
		movi w2, 0x3f000000                 // 0.5f
		str w2,  [x0, MaterialPbr.roughness]
		str w1,  [x0, MaterialPbr.ao_strength]
		str w2,  [x0, MaterialPbr.alpha_cutoff]
		movi w2, 0x3fc00000                 // 1.5f
		str w2,  [x0, MaterialPbr.ior]
		str wzr, [x0, MaterialPbr.flags]
		movi w1, MAT_TEX_NONE
		str w1,  [x0, MaterialPbr.base_color_tex]
		str w1,  [x0, MaterialPbr.mr_tex]
		str w1,  [x0, MaterialPbr.normal_tex]
	.ret:
		ret

		// init_gltf_default(x0=MaterialPbr*)
		// Exact glTF 2.0 spec default (metallicFactor=1.0, roughnessFactor=1.0, baseColor=(1,1,1,1)).
	init_gltf_default:
		cbz x0, .ret
		movi w1, 0x3f800000                 // 1.0f
		str w1,  [x0, MaterialPbr.base_r]
		str w1,  [x0, MaterialPbr.base_g]
		str w1,  [x0, MaterialPbr.base_b]
		str w1,  [x0, MaterialPbr.base_a]
		str wzr, [x0, MaterialPbr.emissive_r]
		str wzr, [x0, MaterialPbr.emissive_g]
		str wzr, [x0, MaterialPbr.emissive_b]
		str w1,  [x0, MaterialPbr.metallic]
		str w1,  [x0, MaterialPbr.roughness]
		str w1,  [x0, MaterialPbr.ao_strength]
		movi w2, 0x3f000000                 // 0.5f
		str w2,  [x0, MaterialPbr.alpha_cutoff]
		movi w2, 0x3fc00000                 // 1.5f
		str w2,  [x0, MaterialPbr.ior]
		str wzr, [x0, MaterialPbr.flags]
		movi w1, MAT_TEX_NONE
		str w1,  [x0, MaterialPbr.base_color_tex]
		str w1,  [x0, MaterialPbr.mr_tex]
		str w1,  [x0, MaterialPbr.normal_tex]
	.ret:
		ret

		// is_finite_in_range(s0=val, s1=lo, s2=hi) -> x0=1 if finite and lo <= val <= hi, else 0
		// Explicitly checks IEEE-754 exponent bits to reject NaN and +/-Inf without AArch64 fcmp NaN traps.
	is_finite_in_range:
		fmov w0, s0
		movi w1, 0x7f800000
		and w0, w0, w1
		cmp w0, w1
		b.eq .bad
		fcmp s0, s1
		b.vs .bad
		b.lt .bad
		fcmp s0, s2
		b.vs .bad
		b.gt .bad
		mov x0, 1
		ret
	.bad:
		mov x0, 0
		ret

		// validate(x0=MaterialPbr*) -> x0=1 valid / 0 invalid
	validate:
		frame save x30, x19 align 16
			cbz x0, .bad
			mov x19, x0
			adr x5, mat_f32_consts

			// base_color RGBA in [0.0, 1.0]
			ldr s1, [x5, 0]                 // 0.0
			ldr s2, [x5, 4]                 // 1.0
			ldr s0, [x19, MaterialPbr.base_r]
			bl is_finite_in_range
			cbz x0, .bad
			ldr s0, [x19, MaterialPbr.base_g]
			bl is_finite_in_range
			cbz x0, .bad
			ldr s0, [x19, MaterialPbr.base_b]
			bl is_finite_in_range
			cbz x0, .bad
			ldr s0, [x19, MaterialPbr.base_a]
			bl is_finite_in_range
			cbz x0, .bad

			// metallic, roughness, ao_strength, alpha_cutoff in [0.0, 1.0]
			ldr s0, [x19, MaterialPbr.metallic]
			bl is_finite_in_range
			cbz x0, .bad
			ldr s0, [x19, MaterialPbr.roughness]
			bl is_finite_in_range
			cbz x0, .bad
			ldr s0, [x19, MaterialPbr.ao_strength]
			bl is_finite_in_range
			cbz x0, .bad
			ldr s0, [x19, MaterialPbr.alpha_cutoff]
			bl is_finite_in_range
			cbz x0, .bad

			// emissive RGB in [0.0, 1e6] (allows HDR emissive factors)
			adr x5, mat_f32_consts
			ldr s1, [x5, 0]                 // 0.0
			ldr s2, [x5, 20]                // 1e6
			ldr s0, [x19, MaterialPbr.emissive_r]
			bl is_finite_in_range
			cbz x0, .bad
			ldr s0, [x19, MaterialPbr.emissive_g]
			bl is_finite_in_range
			cbz x0, .bad
			ldr s0, [x19, MaterialPbr.emissive_b]
			bl is_finite_in_range
			cbz x0, .bad

			// ior in [1.0, 5.0]
			adr x5, mat_f32_consts
			ldr s1, [x5, 4]                 // 1.0
			ldr s2, [x5, 16]                // 5.0
			ldr s0, [x19, MaterialPbr.ior]
			bl is_finite_in_range
			cbz x0, .bad

			// Flags: reserved bits clear, alpha_mode <= 2, HAS_*_TEX coherent with MAT_TEX_NONE
			ldr w1, [x19, MaterialPbr.flags]
			tst w1, ~MAT_FLAGS_VALID_MASK
			b.ne .bad
			ubfx w2, w1, MAT_FLAG_ALPHA_SHIFT, 2
			cmp w2, MAT_ALPHA_BLEND
			b.hi .bad

			// Coherence: HAS_BASE_TEX <-> (base_color_tex != MAT_TEX_NONE)
			ldr w2, [x19, MaterialPbr.base_color_tex]
			cmp w2, -1
			cset w3, ne
			ubfx w4, w1, 4, 1
			cmp w3, w4
			b.ne .bad

			// Coherence: HAS_MR_TEX <-> (mr_tex != MAT_TEX_NONE)
			ldr w2, [x19, MaterialPbr.mr_tex]
			cmp w2, -1
			cset w3, ne
			ubfx w4, w1, 5, 1
			cmp w3, w4
			b.ne .bad

			// Coherence: HAS_NORMAL_TEX <-> (normal_tex != MAT_TEX_NONE)
			ldr w2, [x19, MaterialPbr.normal_tex]
			cmp w2, -1
			cset w3, ne
			ubfx w4, w1, 6, 1
			cmp w3, w4
			b.ne .bad

			mov x0, 1
			b .done
		.bad:
			mov x0, 0
		.done:
		end
		ret

		// pack_kmat(x0=dst, x1=dst_cap, x2=mats*, x3=count) -> x0=bytes_written (0 on fail)
	pack_kmat:
		frame save x30, x19..x23 align 16
			cbz x0, .fail
			cbz x2, .fail
			cbz x3, .fail
			mov x4, 0x00ffffff              // cap count to prevent 64-bit overflow
			cmp x3, x4
			b.hi .fail
			lsl x5, x3, 6                   // count * 64
			add x5, x5, KmatHeader.SIZE
			cmp x5, x1
			b.hi .fail

			mov x19, x0                     // dst
			mov x20, x2                     // mats*
			mov x21, x3                     // count
			mov x22, x5                     // total_bytes

			// Validate every MaterialPbr before mutating dst
			mov x23, 0
		.val_lp:
			cmp x23, x21
			b.hs .emit
			add x0, x20, x23, lsl 6
			bl validate
			cbz x0, .fail
			add x23, x23, 1
			b .val_lp

		.emit:
			// Write 16-byte KmatHeader (alignment-safe u32/u16 stores)
			movi w4, KMAT_MAGIC
			str w4,  [x19, KmatHeader.magic]
			mov w4, KMAT_VERSION
			strh w4, [x19, KmatHeader.version]
			strh wzr, [x19, KmatHeader.flags]
			str w21, [x19, KmatHeader.count]
			str wzr, [x19, KmatHeader.reserved]

			// Copy count * 16 dwords
			add x9, x19, KmatHeader.SIZE
			mov x10, x20
			lsl x11, x21, 4                 // dwords = count * 16
		.cpy_lp:
			cbz x11, .ok
			ldr w12, [x10], 4
			str w12, [x9], 4
			sub x11, x11, 1
			b .cpy_lp
		.ok:
			mov x0, x22
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// parse_kmat(x0=src, x1=src_len, x2=mats_out*, x3=max_mats) -> x0=count (>=0) or -1 on fail
	parse_kmat:
		frame save x30, x19..x23 align 16
			cbz x0, .fail
			cbz x2, .fail
			cmp x1, KmatHeader.SIZE
			b.lo .fail

			ldr w4,  [x0, KmatHeader.magic]
			movi w5, KMAT_MAGIC
			cmp w4, w5
			b.ne .fail
			ldrh w4, [x0, KmatHeader.version]
			cmp w4, KMAT_VERSION
			b.ne .fail
			ldrh w4, [x0, KmatHeader.flags]
			cbnz w4, .fail
			ldr w4,  [x0, KmatHeader.reserved]
			cbnz w4, .fail
			ldr w21, [x0, KmatHeader.count] // u32 zero-extended to x21
			cbz x21, .fail
			cmp x21, x3
			b.hi .fail
			lsl x5, x21, 6                  // (u64)count * 64
			add x5, x5, KmatHeader.SIZE
			cmp x5, x1
			b.hi .fail

			mov x19, x0                     // src
			mov x20, x2                     // mats_out*

			// Copy count * 16 dwords using alignment-safe 32-bit loads/stores
			add x9, x19, KmatHeader.SIZE
			mov x10, x20
			lsl x11, x21, 4
		.cpy_lp:
			cbz x11, .val_start
			ldr w12, [x9], 4
			str w12, [x10], 4
			sub x11, x11, 1
			b .cpy_lp

		.val_start:
			mov x22, 0
		.val_lp:
			cmp x22, x21
			b.hs .ok
			add x0, x20, x22, lsl 6
			bl validate
			cbz x0, .fail
			add x22, x22, 1
			b .val_lp

		.ok:
			mov x0, x21
			b .done
		.fail:
			mov x0, -1
		.done:
		end
		ret

		// parse_text(x0=src, x1=src_len, x2=MaterialPbr*) -> x0=1 ok / 0 fail
		// Parses human-readable `.kmat` key-value text starting from init_default.
		// Supports `#` comments, CRLF/LF, and keys:
		//   base_color, emissive, metallic, roughness, ao, alpha_mode, alpha_cutoff,
		//   ior, double_sided, unlit, base_color_tex, mr_tex, normal_tex.
	parse_text:
		frame save x30, x19..x26 align 16
			cbz x0, .fail
			cbz x2, .fail
			mov x19, x0                     // cur
			add x20, x0, x1                 // end
			mov x21, x2                     // MaterialPbr*

			mov x0, x21
			bl init_default

		.line_lp:
			// Skip leading whitespace (space, tab, CR, LF)
		.skip_ws:
			cmp x19, x20
			b.hs .eof
			ldrb w3, [x19]
			cmp w3, ' '
			b.eq .ws_nx
			cmp w3, 9
			b.eq .ws_nx
			cmp w3, 13
			b.eq .ws_nx
			cmp w3, 10
			b.eq .ws_nx
			b .line_start
		.ws_nx:
			add x19, x19, 1
			b .skip_ws

		.line_start:
			// Skip `#` comment to EOL
			cmp w3, '#'
			b.ne .parse_key
		.skip_cmt:
			cmp x19, x20
			b.hs .eof
			ldrb w3, [x19], 1
			cmp w3, 10
			b.ne .skip_cmt
			b .line_lp

		.parse_key:
			mov x22, x19                    // key_start
		.key_lp:
			cmp x19, x20
			b.hs .key_end
			ldrb w3, [x19]
			cmp w3, 'a'
			b.lo .chk_key_und
			cmp w3, 'z'
			b.ls .key_adv
		.chk_key_und:
			cmp w3, '_'
			b.eq .key_adv
			cmp w3, '0'
			b.lo .key_end
			cmp w3, '9'
			b.ls .key_adv
			b .key_end
		.key_adv:
			add x19, x19, 1
			b .key_lp
		.key_end:
			cmp x22, x19
			b.eq .fail                      // empty key
			mov x23, x19                    // key_end

			// Skip horizontal ws, require '='
		.eq_ws:
			cmp x19, x20
			b.hs .fail
			ldrb w3, [x19]
			cmp w3, ' '
			b.eq .eq_ws_nx
			cmp w3, 9
			b.ne .chk_eq
		.eq_ws_nx:
			add x19, x19, 1
			b .eq_ws
		.chk_eq:
			cmp w3, '='
			b.ne .fail
			add x19, x19, 1

			// Find end of logical line (x24 = line_end before '#' or '\r' or '\n')
			mov x24, x19
		.le_lp:
			cmp x24, x20
			b.hs .le_found
			ldrb w3, [x24]
			cmp w3, 10
			b.eq .le_found
			cmp w3, 13
			b.eq .le_found
			cmp w3, '#'
			b.eq .le_found
			add x24, x24, 1
			b .le_lp
		.le_found:
			// Trim trailing horizontal ws from [x19..x24)
		.tr_lp:
			cmp x24, x19
			b.ls .tr_done
			ldrb w3, [x24, -1]
			cmp w3, ' '
			b.eq .tr_dec
			cmp w3, 9
			b.ne .tr_done
		.tr_dec:
			sub x24, x24, 1
			b .tr_lp
		.tr_done:
			// Skip leading horizontal ws on value
		.vl_lp:
			cmp x19, x24
			b.hs .fail                      // empty value
			ldrb w3, [x19]
			cmp w3, ' '
			b.eq .vl_inc
			cmp w3, 9
			b.ne .dispatch_key
		.vl_inc:
			add x19, x19, 1
			b .vl_lp

		.dispatch_key:
			// ---- base_color = r g b [a] ----
			mov x0, x22
			mov x1, x23
			adr x2, k_base_color
			bl prs.tok_eq
			cbz x0, .k_emissive
			mov x0, x19
			mov x1, x24
			bl prs.scan_f32
			cbz x0, .fail
			str s0, [x21, MaterialPbr.base_r]
			mov x1, x24
			bl prs.skip_hws_req
			cbz x0, .fail
			mov x1, x24
			bl prs.scan_f32
			cbz x0, .fail
			str s0, [x21, MaterialPbr.base_g]
			mov x1, x24
			bl prs.skip_hws_req
			cbz x0, .fail
			mov x1, x24
			bl prs.scan_f32
			cbz x0, .fail
			str s0, [x21, MaterialPbr.base_b]
			mov x19, x0
			cmp x19, x24
			b.eq .base_a_def
			mov x0, x19
			mov x1, x24
			bl prs.skip_hws_req
			cbz x0, .fail
			mov x1, x24
			bl prs.scan_f32
			cbz x0, .fail
			str s0, [x21, MaterialPbr.base_a]
			mov x19, x0
			b .expect_eol
		.base_a_def:
			movi w4, 0x3f800000
			str w4, [x21, MaterialPbr.base_a]
			b .expect_eol

			// ---- emissive = r g b ----
		.k_emissive:
			mov x0, x22
			mov x1, x23
			adr x2, k_emissive
			bl prs.tok_eq
			cbz x0, .k_metallic
			mov x0, x19
			mov x1, x24
			bl prs.scan_f32
			cbz x0, .fail
			str s0, [x21, MaterialPbr.emissive_r]
			mov x1, x24
			bl prs.skip_hws_req
			cbz x0, .fail
			mov x1, x24
			bl prs.scan_f32
			cbz x0, .fail
			str s0, [x21, MaterialPbr.emissive_g]
			mov x1, x24
			bl prs.skip_hws_req
			cbz x0, .fail
			mov x1, x24
			bl prs.scan_f32
			cbz x0, .fail
			str s0, [x21, MaterialPbr.emissive_b]
			mov x19, x0
			b .expect_eol

			// ---- single scalar float keys ----
		.k_metallic:
			mov x25, MaterialPbr.metallic
			mov x0, x22
			mov x1, x23
			adr x2, k_metallic
			bl prs.tok_eq
			cbnz x0, .parse_scalar_f32
			mov x25, MaterialPbr.roughness
			mov x0, x22
			mov x1, x23
			adr x2, k_roughness
			bl prs.tok_eq
			cbnz x0, .parse_scalar_f32
			mov x25, MaterialPbr.ao_strength
			mov x0, x22
			mov x1, x23
			adr x2, k_ao
			bl prs.tok_eq
			cbnz x0, .parse_scalar_f32
			mov x25, MaterialPbr.alpha_cutoff
			mov x0, x22
			mov x1, x23
			adr x2, k_alpha_cutoff
			bl prs.tok_eq
			cbnz x0, .parse_scalar_f32
			mov x25, MaterialPbr.ior
			mov x0, x22
			mov x1, x23
			adr x2, k_ior
			bl prs.tok_eq
			cbz x0, .k_alpha_mode
		.parse_scalar_f32:
			mov x0, x19
			mov x1, x24
			bl prs.scan_f32
			cbz x0, .fail
			str s0, [x21, x25]
			mov x19, x0
			b .expect_eol

			// ---- alpha_mode = opaque | mask | blend ----
		.k_alpha_mode:
			mov x0, x22
			mov x1, x23
			adr x2, k_alpha_mode
			bl prs.tok_eq
			cbz x0, .k_bools
			mov w25, MAT_ALPHA_OPAQUE
			mov x0, x19
			mov x1, x24
			adr x2, v_opaque
			bl prs.tok_eq
			cbnz x0, .set_alpha
			mov w25, MAT_ALPHA_MASK
			mov x0, x19
			mov x1, x24
			adr x2, v_mask
			bl prs.tok_eq
			cbnz x0, .set_alpha
			mov w25, MAT_ALPHA_BLEND
			mov x0, x19
			mov x1, x24
			adr x2, v_blend
			bl prs.tok_eq
			cbz x0, .fail
		.set_alpha:
			ldr w4, [x21, MaterialPbr.flags]
			bic w4, w4, MAT_FLAG_ALPHA_MASK
			orr w4, w4, w25, lsl MAT_FLAG_ALPHA_SHIFT
			str w4, [x21, MaterialPbr.flags]
			mov x19, x24
			b .expect_eol

			// ---- boolean flags: double_sided, unlit ----
		.k_bools:
			mov w25, MAT_FLAG_DOUBLE_SIDED
			mov x0, x22
			mov x1, x23
			adr x2, k_double_sided
			bl prs.tok_eq
			cbnz x0, .parse_bool
			mov w25, MAT_FLAG_UNLIT
			mov x0, x22
			mov x1, x23
			adr x2, k_unlit
			bl prs.tok_eq
			cbz x0, .k_tex
		.parse_bool:
			mov x0, x19
			mov x1, x24
			adr x2, v_true
			bl prs.tok_eq
			cbnz x0, .bool_true
			mov x0, x19
			mov x1, x24
			adr x2, v_false
			bl prs.tok_eq
			cbz x0, .fail
			ldr w4, [x21, MaterialPbr.flags]
			bic w4, w4, w25
			str w4, [x21, MaterialPbr.flags]
			mov x19, x24
			b .expect_eol
		.bool_true:
			ldr w4, [x21, MaterialPbr.flags]
			orr w4, w4, w25
			str w4, [x21, MaterialPbr.flags]
			mov x19, x24
			b .expect_eol

			// ---- texture indices: base_color_tex, mr_tex, normal_tex ----
		.k_tex:
			mov x25, MaterialPbr.base_color_tex
			mov w26, MAT_FLAG_HAS_BASE_TEX
			mov x0, x22
			mov x1, x23
			adr x2, k_base_tex
			bl prs.tok_eq
			cbnz x0, .parse_tex
			mov x25, MaterialPbr.mr_tex
			mov w26, MAT_FLAG_HAS_MR_TEX
			mov x0, x22
			mov x1, x23
			adr x2, k_mr_tex
			bl prs.tok_eq
			cbnz x0, .parse_tex
			mov x25, MaterialPbr.normal_tex
			mov w26, MAT_FLAG_HAS_NORMAL_TEX
			mov x0, x22
			mov x1, x23
			adr x2, k_normal_tex
			bl prs.tok_eq
			cbz x0, .fail                   // reject unknown key!
		.parse_tex:
			mov x0, x19
			mov x1, x24
			adr x2, v_none
			bl prs.tok_eq
			cbz x0, .tex_num
			movi w4, MAT_TEX_NONE
			str w4, [x21, x25]
			ldr w4, [x21, MaterialPbr.flags]
			bic w4, w4, w26
			str w4, [x21, MaterialPbr.flags]
			mov x19, x24
			b .expect_eol
		.tex_num:
			mov x0, x19
			mov x1, x24
			bl prs.scan_u32
			cbz x0, .fail
			cmp w1, -1
			b.eq .fail                      // 0xffffffff reserved for MAT_TEX_NONE
			str w1, [x21, x25]
			ldr w4, [x21, MaterialPbr.flags]
			orr w4, w4, w26
			str w4, [x21, MaterialPbr.flags]
			mov x19, x0

		.expect_eol:
			cmp x19, x24
			b.ne .fail                      // trailing garbage on value line
			// Advance past comment/CR/LF to next line
		.adv_eol:
			cmp x19, x20
			b.hs .eof
			ldrb w3, [x19], 1
			cmp w3, 10
			b.ne .adv_eol
			b .line_lp

		.eof:
			mov x0, x21
			bl validate
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// shade_lit(x0=MaterialPbr*, x1=nrm3*, x2=view3*, x3=light3*, x4=vcol4_or_null, x5=out_rgba4*)
		// Evaluates GGX microfacet NDF + Schlick Fresnel + metallic-roughness diffuse/specular + ambient + emissive.
		// Convention: nrm3 = outward surface normal, view3 = surface-to-eye, light3 = surface-to-light.
		// All vectors defensively normalized; roughness clamped to [0.04, 1.0]; double-sided flips backfacing N.
		// Output clamped to [0, 1] linear RGBA. Zero powf/expf calls!
	shade_lit:
		adr x9, mat_f32_consts
		ldr s28, [x9, 0]                    // 0.0
		ldr s29, [x9, 4]                    // 1.0
		ldr s30, [x9, 36]                   // 1e-6 linear eps
		ldr s31, [x9, 44]                   // 1e-20 squared length eps

		// Albedo = base_color * (vcol4 ? vcol4 : (1,1,1,1)) -> s16, s17, s18, s19
		ldr s16, [x0, MaterialPbr.base_r]
		ldr s17, [x0, MaterialPbr.base_g]
		ldr s18, [x0, MaterialPbr.base_b]
		ldr s19, [x0, MaterialPbr.base_a]
		cbz x4, .no_vcol
		ldr s0, [x4, 0]
		ldr s1, [x4, 4]
		ldr s2, [x4, 8]
		ldr s3, [x4, 12]
		fmul s16, s16, s0
		fmul s17, s17, s1
		fmul s18, s18, s2
		fmul s19, s19, s3
	.no_vcol:
		// Unlit fast path: clamp(albedo.rgb + emissive.rgb, 0..1), alpha = clamp(albedo.a, 0..1)
		ldr w6, [x0, MaterialPbr.flags]
		tst w6, MAT_FLAG_UNLIT
		b.eq .lit_path
		ldr s0, [x0, MaterialPbr.emissive_r]
		ldr s1, [x0, MaterialPbr.emissive_g]
		ldr s2, [x0, MaterialPbr.emissive_b]
		fadd s16, s16, s0
		fadd s17, s17, s1
		fadd s18, s18, s2
		b .clamp_store

	.lit_path:
		// Load & normalize N (s0,s1,s2), V (s3,s4,s5), L (s6,s7,s20)
		// Reject non-finite squared length (NaN/+Inf) as well as <= 1e-20
		ldr s0, [x1, 0]
		ldr s1, [x1, 4]
		ldr s2, [x1, 8]
		fmul s21, s0, s0
		fmadd s21, s1, s1, s21
		fmadd s21, s2, s2, s21
		fmov w7, s21
		movi w9, 0x7f800000
		and w7, w7, w9
		cmp w7, w9
		b.eq .n_def
		fcmp s21, s31
		b.gt .n_norm
	.n_def:
		fmov s0, s28
		fmov s1, s29
		fmov s2, s28
		b .load_v
	.n_norm:
		fsqrt s21, s21
		fdiv s21, s29, s21
		fmul s0, s0, s21
		fmul s1, s1, s21
		fmul s2, s2, s21

	.load_v:
		ldr s3, [x2, 0]
		ldr s4, [x2, 4]
		ldr s5, [x2, 8]
		fmul s21, s3, s3
		fmadd s21, s4, s4, s21
		fmadd s21, s5, s5, s21
		fmov w7, s21
		and w7, w7, w9
		cmp w7, w9
		b.eq .v_def
		fcmp s21, s31
		b.gt .v_norm
	.v_def:
		fmov s3, s28
		fmov s4, s28
		fmov s5, s29
		b .load_l
	.v_norm:
		fsqrt s21, s21
		fdiv s21, s29, s21
		fmul s3, s3, s21
		fmul s4, s4, s21
		fmul s5, s5, s21

	.load_l:
		ldr s6,  [x3, 0]
		ldr s7,  [x3, 4]
		ldr s20, [x3, 8]
		fmul s21, s6, s6
		fmadd s21, s7, s7, s21
		fmadd s21, s20, s20, s21
		fmov w7, s21
		and w7, w7, w9
		cmp w7, w9
		b.eq .l_def
		fcmp s21, s31
		b.gt .l_norm
	.l_def:
		fmov s6, s28
		fmov s7, s29
		fmov s20, s28
		b .check_ds
	.l_norm:
		fsqrt s21, s21
		fdiv s21, s29, s21
		fmul s6,  s6,  s21
		fmul s7,  s7,  s21
		fmul s20, s20, s21

	.check_ds:
		adr x9, mat_f32_consts              // restore consts base after using w9 as mask
		// NdotV = dot(N, V); if DOUBLE_SIDED and NdotV < 0, flip N = -N
		fmul s21, s0, s3
		fmadd s21, s1, s4, s21
		fmadd s21, s2, s5, s21              // s21 = NdotV
		tst w6, MAT_FLAG_DOUBLE_SIDED
		b.eq .ndv_clamp
		fcmp s21, s28
		b.ge .ndv_clamp
		fneg s0, s0
		fneg s1, s1
		fneg s2, s2
		fneg s21, s21
	.ndv_clamp:
		fmax s21, s21, s30                  // s21 = max(NdotV, 1e-6)

		// NdotL = max(dot(N, L), 0.0) -> s22
		fmul s22, s0, s6
		fmadd s22, s1, s7, s22
		fmadd s22, s2, s20, s22
		fmax s22, s22, s28                  // s22 = NdotL

		// Half vector H = normalize(V + L) -> (s23, s24, s25)
		fadd s23, s3, s6
		fadd s24, s4, s7
		fadd s25, s5, s20
		fmul s26, s23, s23
		fmadd s26, s24, s24, s26
		fmadd s26, s25, s25, s26
		fcmp s26, s31
		b.gt .h_norm
		fmov s23, s0
		fmov s24, s1
		fmov s25, s2
		b .brdf
	.h_norm:
		fsqrt s26, s26
		fdiv s26, s29, s26
		fmul s23, s23, s26
		fmul s24, s24, s26
		fmul s25, s25, s26

	.brdf:
		// NdotH -> s26, VdotH -> s27
		fmul s26, s0, s23
		fmadd s26, s1, s24, s26
		fmadd s26, s2, s25, s26
		fmax s26, s26, s28                  // s26 = NdotH

		fmul s27, s3, s23
		fmadd s27, s4, s24, s27
		fmadd s27, s5, s25, s27
		fmax s27, s27, s28                  // s27 = VdotH

		// Metallic (s0), roughness clamped >= 0.04 (s1), alpha = r*r (s2), a2 = alpha*alpha (s3)
		ldr s0, [x0, MaterialPbr.metallic]
		ldr s1, [x0, MaterialPbr.roughness]
		ldr s4, [x9, 24]                    // 0.04
		fmax s1, s1, s4
		fmul s2, s1, s1                     // alpha
		fmul s3, s2, s2                     // a2

		// GGX NDF: D = a2 / (pi * ((NdotH^2)*(a2 - 1) + 1)^2) -> s5
		// Since roughness >= 0.04, a2 >= 2.56e-6 so denom >= a2 > 0 without clamping denom^2 to 1e-6!
		fmul s5, s26, s26                   // NdotH^2
		fsub s6, s3, s29                    // a2 - 1
		fmadd s6, s5, s6, s29               // denom = NdotH^2*(a2-1) + 1
		fmul s6, s6, s6                     // denom^2 >= 6.5e-12
		ldr s7, [x9, 28]                    // 1 / pi
		fmul s5, s3, s7
		fdiv s5, s5, s6                     // s5 = D

		// Smith-Schlick G approximation (k = (r+1)^2 / 8) -> s6
		// G_vis = D * G / (4 * NdotV * NdotL) simplified with Smith height-correlated denominator:
		// G1(x) = x / (x*(1-k) + k) => G / (4*NdotV*NdotL) = 0.25 / ((NdotV*(1-k)+k)*(NdotL*(1-k)+k))
		fadd s6, s1, s29                    // r + 1
		fmul s6, s6, s6
		ldr s7, [x9, 8]                     // 0.5
		fmul s6, s6, s7                     // * 0.5
		fmul s6, s6, s7                     // * 0.25
		fmul s6, s6, s7                     // k = (r+1)^2 / 8
		fsub s7, s29, s6                    // 1 - k
		fmadd s23, s21, s7, s6              // g_v = NdotV*(1-k) + k
		fmadd s24, s22, s7, s6              // g_l = NdotL*(1-k) + k
		fmul s23, s23, s24
		fmax s23, s23, s30
		ldr s7, [x9, 8]                     // 0.5
		fmul s7, s7, s7                     // 0.25
		fmul s5, s5, s7
		fdiv s5, s5, s23                    // s5 = D * G / (4 * NdotV * NdotL)

		// Schlick Fresnel power: fres = (1 - VdotH)^5 (3 muls!) -> s6
		fsub s6, s29, s27                   // u = 1 - VdotH
		fmul s7, s6, s6                     // u^2
		fmul s7, s7, s7                     // u^4
		fmul s6, s7, s6                     // u^5

		// Dielectric F0 from MaterialPbr.ior: F0_d = ((ior - 1) / (ior + 1))^2 (= 0.04 at ior=1.5)
		ldr s4, [x0, MaterialPbr.ior]
		fsub s20, s4, s29                   // ior - 1
		fadd s4, s4, s29                    // ior + 1
		fdiv s4, s20, s4
		fmul s4, s4, s4                     // s4 = F0_dielectric

		// F0 = mix(F0_dielectric, albedo.rgb, metallic) -> (s23, s24, s25)
		fsub s7, s29, s0                    // 1 - metallic
		fmul s20, s4, s7                    // F0_d * (1 - metallic)
		fmadd s23, s16, s0, s20             // F0.r
		fmadd s24, s17, s0, s20             // F0.g
		fmadd s25, s18, s0, s20             // F0.b

		// F = F0 + (1 - F0) * fres -> (s23, s24, s25)
		fsub s26, s29, s23
		fmadd s23, s26, s6, s23
		fsub s26, s29, s24
		fmadd s24, s26, s6, s24
		fsub s26, s29, s25
		fmadd s25, s26, s6, s25

		// Diffuse weight: kd = (1 - metallic) * NdotL * (I / pi) + ambient * ao
		// Specular weight: ks = D * G / (4 * NdotV * NdotL) * NdotL * I  (single key light I = 2.8!)
		ldr s26, [x0, MaterialPbr.ao_strength]
		ldr s27, [x9, 32]                   // 0.14 ambient
		fmul s26, s26, s27                  // amb = 0.14 * ao
		ldr s27, [x9, 28]                   // exact 1 / pi
		ldr s4,  [x9, 40]                   // key light radiance I = 2.8
		fmul s20, s7, s22                   // (1 - metallic) * NdotL
		fmul s20, s20, s27                  // * (1 / pi)
		fmadd s20, s20, s4, s26             // * I + ambient

		// Specular scalar = s5 * NdotL * I -> s5
		fmul s5, s5, s22
		fmul s5, s5, s4

		// Final color = albedo * (diffuse+ambient) + F * spec + emissive -> (s16, s17, s18)
		ldr s0, [x0, MaterialPbr.emissive_r]
		ldr s1, [x0, MaterialPbr.emissive_g]
		ldr s2, [x0, MaterialPbr.emissive_b]
		fmul s16, s16, s20
		fmadd s16, s23, s5, s16
		fadd s16, s16, s0

		fmul s17, s17, s20
		fmadd s17, s24, s5, s17
		fadd s17, s17, s1

		fmul s18, s18, s20
		fmadd s18, s25, s5, s18
		fadd s18, s18, s2

	.clamp_store:
		// NaN-safe clamp RGBA to [0.0, 1.0] (fmaxnm/fminnm convert NaN -> 0.0) and store to out_rgba4*
		fmaxnm s16, s16, s28
		fminnm s16, s16, s29
		fmaxnm s17, s17, s28
		fminnm s17, s17, s29
		fmaxnm s18, s18, s28
		fminnm s18, s18, s29
		fmaxnm s19, s19, s28
		fminnm s19, s19, s29
		str s16, [x5, 0]
		str s17, [x5, 4]
		str s18, [x5, 8]
		str s19, [x5, 12]
		ret

	end

elseif_arch x86_64
	if_abi win64_x64
		contract init_default
			inputs    rcx
			outputs   none
			clobbers  abi.volatile_gp, flags
			stack_max 32
			stack_net 0
		end

		contract init_gltf_default
			inputs    rcx
			outputs   none
			clobbers  abi.volatile_gp, flags
			stack_max 32
			stack_net 0
		end

		contract validate
			inputs    rcx
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm2, flags
			stack_max 64
			stack_net 0
		end

		contract pack_kmat
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm2, flags
			stack_max 128
			stack_net 0
		end

		contract parse_kmat
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm2, flags
			stack_max 128
			stack_net 0
		end

		contract parse_text
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm2, flags
			stack_max 416
			stack_net 0
		end

		contract shade_lit
			inputs    rcx, rdx, r8, r9
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		contract is_finite_in_range
			inputs    xmm0, xmm1, xmm2
			outputs   rax
			clobbers  flags
			stack_max 0
			stack_net 0
		end

		contract _mat_prs_tok_eq
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, r8, r9, r10, flags
			stack_max 48
			stack_net 0
		end

		contract _mat_prs_scan_f32
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, r8..r11, xmm1, xmm2, flags
			stack_max 192
			stack_net 0
		end

		contract _mat_prs_skip_hws_req
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, r8, flags
			stack_max 48
			stack_net 0
		end

		contract _mat_prs_scan_u32
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8, r9, r11, flags
			stack_max 48
			stack_net 0
		end

		// ============================================================================
		// Machine-Checkable Contracts (x86-64 SysV AMD64)
		// ============================================================================

		contract _mat_init_default
			inputs    rdi
			outputs   none
			clobbers  rax, rcx, flags
			stack_max 0
			stack_net 0
		end

		contract _mat_init_gltf_default
			inputs    rdi
			outputs   none
			clobbers  rax, rcx, flags
			stack_max 0
			stack_net 0
		end


		contract _mat_validate
			inputs    rdi
			outputs   rax
			clobbers  rcx, rdx, rsi, xmm0..xmm2, flags
			stack_max 32
			stack_net 0
		end

		contract _mat_pack_kmat
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, xmm0..xmm2, flags
			stack_max 96
			stack_net 0
		end

		contract _mat_parse_kmat
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, xmm0..xmm2, flags
			stack_max 96
			stack_net 0
		end

		contract _mat_parse_text
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm2, flags
			stack_max 384
			stack_net 0
		end

		contract _mat_shade_lit
			inputs    rdi, rsi, rdx, rcx, r8, r9
			outputs   none
			clobbers  rax, r10, xmm0..xmm15, flags
			stack_max 16
			stack_net 0
		end

	else
		// ============================================================================
		// Machine-Checkable Contracts (x86-64 SysV AMD64)
		// ============================================================================

		contract init_default
			inputs    rdi
			outputs   none
			clobbers  rax, rcx, flags
			stack_max 0
			stack_net 0
		end

		contract init_gltf_default
			inputs    rdi
			outputs   none
			clobbers  rax, rcx, flags
			stack_max 0
			stack_net 0
		end

		contract is_finite_in_range
			inputs    xmm0, xmm1, xmm2
			outputs   rax
			clobbers  flags
			stack_max 0
			stack_net 0
		end

		contract validate
			inputs    rdi
			outputs   rax
			clobbers  rcx, rdx, rsi, xmm0..xmm2, flags
			stack_max 32
			stack_net 0
		end

		contract pack_kmat
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, xmm0..xmm2, flags
			stack_max 96
			stack_net 0
		end

		contract parse_kmat
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, xmm0..xmm2, flags
			stack_max 96
			stack_net 0
		end

		contract parse_text
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm2, flags
			stack_max 192
			stack_net 0
		end

		contract shade_lit
			inputs    rdi, rsi, rdx, rcx, r8, r9
			outputs   none
			clobbers  rax, r10, xmm0..xmm15, flags
			stack_max 16
			stack_net 0
		end

	end

	// ============================================================================
	// Implementation (Freestanding x86-64, SSE2)
	// ============================================================================

	region text, requires=sse2, align=16

	if_abi win64_x64
		align 16
		_mat_prs_tok_eq:
			mov rcx, rdi
			mov r8, rdx
			mov rdx, rsi
			sub rsp, 40
			call prs.tok_eq
			add rsp, 40
			ret

			align 16
		_mat_prs_scan_f32:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call prs.scan_f32
			add rsp, 40
			ret

			align 16
		_mat_prs_skip_hws_req:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call prs.skip_hws_req
			add rsp, 40
			ret

			align 16
		_mat_prs_scan_u32:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call prs.scan_u32
			add rsp, 40
			ret
	end

	align 16
	mat_f32_consts:
		f32 0.0             // [0]
		f32 1.0             // [4]
		f32 0.5             // [8]
		f32 1.5             // [12]
		f32 5.0             // [16]
		f32 1000000.0       // [20] max finite emissive bound
		f32 0.04            // [24] min GGX roughness
		f32 0.318309886     // [28] exact 1 / pi
		f32 0.14            // [32] hemisphere ambient term
		f32 1e-6            // [36] linear NdotV epsilon
		f32 2.8             // [40] directional key light radiance
		f32 1e-20           // [44] squared vector length epsilon
		f32 0.96            // [48] 1 - 0.04
		f32 0.25            // [52] 0.25
		f32 0.125           // [56] 1 / 8

		align 16
	mat_sign_mask:
		dword 0x80000000, 0, 0, 0

		// Text `.kmat` keyword strings (NUL-terminated)
	k_base_color:   byte "base_color", 0
	k_emissive:     byte "emissive", 0
	k_metallic:     byte "metallic", 0
	k_roughness:    byte "roughness", 0
	k_ao:           byte "ao", 0
	k_alpha_mode:   byte "alpha_mode", 0
	k_alpha_cutoff: byte "alpha_cutoff", 0
	k_ior:          byte "ior", 0
	k_double_sided: byte "double_sided", 0
	k_unlit:        byte "unlit", 0
	k_base_tex:     byte "base_color_tex", 0
	k_mr_tex:       byte "mr_tex", 0
	k_normal_tex:   byte "normal_tex", 0
	v_opaque:       byte "opaque", 0
	v_mask:         byte "mask", 0
	v_blend:        byte "blend", 0
	v_true:         byte "true", 0
	v_false:        byte "false", 0
	v_none:         byte "none", 0

	align 16
	// init_default(rdi=MaterialPbr*)
	// Friendly PBR default: white dielectric (metallic=0.0, roughness=0.5, ao=1.0, ior=1.5).
	if_abi win64_x64
		align 16
		init_default:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			call _mat_init_default
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_mat_init_default:
		else
		init_default:
	end
		test rdi, rdi
		jz .ret
		mov eax, 0x3f800000                     // 1.0f
		mov dword [rdi + MaterialPbr.base_r], eax
		mov dword [rdi + MaterialPbr.base_g], eax
		mov dword [rdi + MaterialPbr.base_b], eax
		mov dword [rdi + MaterialPbr.base_a], eax
		xor ecx, ecx                            // 0.0f / 0
		mov dword [rdi + MaterialPbr.emissive_r], ecx
		mov dword [rdi + MaterialPbr.emissive_g], ecx
		mov dword [rdi + MaterialPbr.emissive_b], ecx
		mov dword [rdi + MaterialPbr.metallic], ecx
		mov dword [rdi + MaterialPbr.roughness], 0x3f000000    // 0.5f
		mov dword [rdi + MaterialPbr.ao_strength], eax         // 1.0f
		mov dword [rdi + MaterialPbr.alpha_cutoff], 0x3f000000 // 0.5f
		mov dword [rdi + MaterialPbr.ior], 0x3fc00000          // 1.5f
		mov dword [rdi + MaterialPbr.flags], ecx
		mov eax, MAT_TEX_NONE
		mov dword [rdi + MaterialPbr.base_color_tex], eax
		mov dword [rdi + MaterialPbr.mr_tex], eax
		mov dword [rdi + MaterialPbr.normal_tex], eax
	.ret:
		ret

		align 16
		// init_gltf_default(rdi=MaterialPbr*)
		// Exact glTF 2.0 spec default (metallicFactor=1.0, roughnessFactor=1.0, baseColor=(1,1,1,1)).
		if_abi win64_x64
			align 16
		init_gltf_default:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			call _mat_init_gltf_default
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_mat_init_gltf_default:
		else
		init_gltf_default:
		end
		test rdi, rdi
		jz .ret
		mov eax, 0x3f800000                     // 1.0f
		mov dword [rdi + MaterialPbr.base_r], eax
		mov dword [rdi + MaterialPbr.base_g], eax
		mov dword [rdi + MaterialPbr.base_b], eax
		mov dword [rdi + MaterialPbr.base_a], eax
		xor ecx, ecx                            // 0.0f / 0
		mov dword [rdi + MaterialPbr.emissive_r], ecx
		mov dword [rdi + MaterialPbr.emissive_g], ecx
		mov dword [rdi + MaterialPbr.emissive_b], ecx
		mov dword [rdi + MaterialPbr.metallic], eax            // 1.0f
		mov dword [rdi + MaterialPbr.roughness], eax           // 1.0f
		mov dword [rdi + MaterialPbr.ao_strength], eax         // 1.0f
		mov dword [rdi + MaterialPbr.alpha_cutoff], 0x3f000000 // 0.5f
		mov dword [rdi + MaterialPbr.ior], 0x3fc00000          // 1.5f
		mov dword [rdi + MaterialPbr.flags], ecx
		mov eax, MAT_TEX_NONE
		mov dword [rdi + MaterialPbr.base_color_tex], eax
		mov dword [rdi + MaterialPbr.mr_tex], eax
		mov dword [rdi + MaterialPbr.normal_tex], eax
	.ret:
		ret

		align 16
		// is_finite_in_range(xmm0=val, xmm1=lo, xmm2=hi) -> rax=1 if finite and lo <= val <= hi, else 0
		// Explicitly checks IEEE-754 exponent bits to reject NaN and +/-Inf.
	is_finite_in_range:
		movd eax, xmm0
		and eax, 0x7f800000
		cmp eax, 0x7f800000
		je .bad
		ucomiss xmm0, xmm1
		jp .bad
		jb .bad
		ucomiss xmm0, xmm2
		jp .bad
		ja .bad
		mov eax, 1
		ret
	.bad:
		xor eax, eax
		ret

		align 16
		// validate(rdi=MaterialPbr*) -> rax=1 valid / 0 invalid
		if_abi win64_x64
			align 16
		validate:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			call _mat_validate
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_mat_validate:
		else
		validate:
		end
		frame save rbx, align 16
			test rdi, rdi
			jz .bad
			mov rbx, rdi

			// base_color RGBA in [0.0, 1.0]
			movss xmm1, dword [rel mat_f32_consts + 0]     // 0.0
			movss xmm2, dword [rel mat_f32_consts + 4]     // 1.0
			movss xmm0, dword [rbx + MaterialPbr.base_r]
			call is_finite_in_range
			test eax, eax
			jz .bad
			movss xmm0, dword [rbx + MaterialPbr.base_g]
			call is_finite_in_range
			test eax, eax
			jz .bad
			movss xmm0, dword [rbx + MaterialPbr.base_b]
			call is_finite_in_range
			test eax, eax
			jz .bad
			movss xmm0, dword [rbx + MaterialPbr.base_a]
			call is_finite_in_range
			test eax, eax
			jz .bad

			// metallic, roughness, ao_strength, alpha_cutoff in [0.0, 1.0]
			movss xmm0, dword [rbx + MaterialPbr.metallic]
			call is_finite_in_range
			test eax, eax
			jz .bad
			movss xmm0, dword [rbx + MaterialPbr.roughness]
			call is_finite_in_range
			test eax, eax
			jz .bad
			movss xmm0, dword [rbx + MaterialPbr.ao_strength]
			call is_finite_in_range
			test eax, eax
			jz .bad
			movss xmm0, dword [rbx + MaterialPbr.alpha_cutoff]
			call is_finite_in_range
			test eax, eax
			jz .bad

			// emissive RGB in [0.0, 1e6] (allows HDR emissive factors)
			movss xmm2, dword [rel mat_f32_consts + 20]    // 1e6
			movss xmm0, dword [rbx + MaterialPbr.emissive_r]
			call is_finite_in_range
			test eax, eax
			jz .bad
			movss xmm0, dword [rbx + MaterialPbr.emissive_g]
			call is_finite_in_range
			test eax, eax
			jz .bad
			movss xmm0, dword [rbx + MaterialPbr.emissive_b]
			call is_finite_in_range
			test eax, eax
			jz .bad

			// ior in [1.0, 5.0]
			movss xmm1, dword [rel mat_f32_consts + 4]     // 1.0
			movss xmm2, dword [rel mat_f32_consts + 16]    // 5.0
			movss xmm0, dword [rbx + MaterialPbr.ior]
			call is_finite_in_range
			test eax, eax
			jz .bad

			// Flags: reserved bits clear, alpha_mode <= 2, HAS_*_TEX coherent with MAT_TEX_NONE
			mov ecx, dword [rbx + MaterialPbr.flags]
			test ecx, (~MAT_FLAGS_VALID_MASK) & 0xffffffff
			jnz .bad
			mov edx, ecx
			shr edx, MAT_FLAG_ALPHA_SHIFT
			and edx, 3
			cmp edx, MAT_ALPHA_BLEND
			ja .bad

			// Coherence: HAS_BASE_TEX <-> (base_color_tex != MAT_TEX_NONE)
			xor edx, edx
			cmp dword [rbx + MaterialPbr.base_color_tex], -1
			setne dl
			mov esi, ecx
			shr esi, 4
			and esi, 1
			cmp edx, esi
			jne .bad

			// Coherence: HAS_MR_TEX <-> (mr_tex != MAT_TEX_NONE)
			xor edx, edx
			cmp dword [rbx + MaterialPbr.mr_tex], -1
			setne dl
			mov esi, ecx
			shr esi, 5
			and esi, 1
			cmp edx, esi
			jne .bad

			// Coherence: HAS_NORMAL_TEX <-> (normal_tex != MAT_TEX_NONE)
			xor edx, edx
			cmp dword [rbx + MaterialPbr.normal_tex], -1
			setne dl
			mov esi, ecx
			shr esi, 6
			and esi, 1
			cmp edx, esi
			jne .bad

			mov eax, 1
			jmp .done
		.bad:
			xor eax, eax
		.done:
		end
		ret

		align 16
		// pack_kmat(rdi=dst, rsi=dst_cap, rdx=mats*, rcx=count) -> rax=bytes_written (0 on fail)
		if_abi win64_x64
			align 16
		pack_kmat:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _mat_pack_kmat
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_mat_pack_kmat:
		else
		pack_kmat:
		end
		frame save rbx, r12, r13, r14, locals(total_bytes: u64), align 16
			test rdi, rdi
			jz .fail
			test rdx, rdx
			jz .fail
			test rcx, rcx
			jz .fail
			cmp rcx, 0x00ffffff                 // cap count to prevent 64-bit overflow
			ja .fail
			mov rax, rcx
			shl rax, 6                          // count * 64
			add rax, KmatHeader.SIZE
			cmp rax, rsi
			ja .fail

			mov r12, rdi                        // dst
			mov r13, rdx                        // mats*
			mov r14, rcx                        // count
			mov [rsp + frame.total_bytes], rax  // total_bytes

			// Validate every MaterialPbr before mutating dst
			xor ebx, ebx
		.val_lp:
			cmp rbx, r14
			jae .emit
			mov rdi, rbx
			shl rdi, 6
			add rdi, r13
			if_abi win64_x64
				call _mat_validate
			else
				call validate
			end
			test eax, eax
			jz .fail
			inc rbx
			jmp .val_lp

		.emit:
			// Write 16-byte KmatHeader (alignment-safe u32/u16 stores)
			mov dword [r12 + KmatHeader.magic], KMAT_MAGIC
			mov word [r12 + KmatHeader.version], KMAT_VERSION
			mov word [r12 + KmatHeader.flags], 0
			mov dword [r12 + KmatHeader.count], r14d
			mov dword [r12 + KmatHeader.reserved], 0

			// Copy count * 16 dwords
			lea rdi, [r12 + KmatHeader.SIZE]
			mov rsi, r13
			mov rcx, r14
			shl rcx, 4                          // dwords = count * 16
		.cpy_lp:
			test rcx, rcx
			jz .ok
			mov eax, dword [rsi]
			mov dword [rdi], eax
			add rsi, 4
			add rdi, 4
			dec rcx
			jmp .cpy_lp
		.ok:
			mov rax, [rsp + frame.total_bytes]
			jmp .done
		.fail:
			xor eax, eax
		.done:
		end
		ret

		align 16
		// parse_kmat(rdi=src, rsi=src_len, rdx=mats_out*, rcx=max_mats) -> rax=count (>=0) or -1 on fail
		if_abi win64_x64
			align 16
		parse_kmat:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _mat_parse_kmat
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_mat_parse_kmat:
		else
		parse_kmat:
		end
		frame save rbx, r12, r13, r14, align 16
			test rdi, rdi
			jz .fail
			test rdx, rdx
			jz .fail
			cmp rsi, KmatHeader.SIZE
			jb .fail

			cmp dword [rdi + KmatHeader.magic], KMAT_MAGIC
			jne .fail
			cmp word [rdi + KmatHeader.version], KMAT_VERSION
			jne .fail
			cmp word [rdi + KmatHeader.flags], 0
			jne .fail
			cmp dword [rdi + KmatHeader.reserved], 0
			jne .fail
			mov r14d, dword [rdi + KmatHeader.count] // u32 zero-extended to r14
			test r14, r14
			jz .fail
			cmp r14, rcx
			ja .fail
			mov rax, r14
			shl rax, 6                          // (u64)count * 64
			add rax, KmatHeader.SIZE
			cmp rax, rsi
			ja .fail

			mov r12, rdi                        // src
			mov r13, rdx                        // mats_out*

			// Copy count * 16 dwords using alignment-safe 32-bit loads/stores
			lea rsi, [r12 + KmatHeader.SIZE]
			mov rdi, r13
			mov rcx, r14
			shl rcx, 4
		.cpy_lp:
			test rcx, rcx
			jz .val_start
			mov eax, dword [rsi]
			mov dword [rdi], eax
			add rsi, 4
			add rdi, 4
			dec rcx
			jmp .cpy_lp

		.val_start:
			xor ebx, ebx
		.val_lp:
			cmp rbx, r14
			jae .ok
			mov rdi, rbx
			shl rdi, 6
			add rdi, r13
			if_abi win64_x64
				call _mat_validate
			else
				call validate
			end
			test eax, eax
			jz .fail
			inc rbx
			jmp .val_lp

		.ok:
			mov rax, r14
			jmp .done
		.fail:
			mov rax, -1
		.done:
		end
		ret

		align 16
		// parse_text(rdi=src, rsi=src_len, rdx=MaterialPbr*) -> rax=1 ok / 0 fail
		// Parses human-readable `.kmat` key-value text starting from init_default.
		if_abi win64_x64
			align 16
		parse_text:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _mat_parse_text
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_mat_parse_text:
		else
		parse_text:
		end
		frame save rbx, rbp, r12, r13, r14, locals(tmp_off: u64, tmp_flag: u64, key_end: u64), align 16
			test rdi, rdi
			jz .fail
			test rdx, rdx
			jz .fail
			mov rbx, rdi                        // cur
			lea r12, [rdi + rsi]                // end
			mov r13, rdx                        // MaterialPbr*

			mov rdi, r13
			if_abi win64_x64
				call _mat_init_default
			else
				call init_default
			end

		.line_lp:
			// Skip leading whitespace (space, tab, CR, LF)
		.skip_ws:
			cmp rbx, r12
			jae .eof
			movzx ecx, byte [rbx]
			cmp ecx, ' '
			je .ws_nx
			cmp ecx, 9
			je .ws_nx
			cmp ecx, 13
			je .ws_nx
			cmp ecx, 10
			je .ws_nx
			jmp .line_start
		.ws_nx:
			inc rbx
			jmp .skip_ws

		.line_start:
			// Skip `#` comment to EOL
			cmp ecx, '#'
			jne .parse_key
		.skip_cmt:
			cmp rbx, r12
			jae .eof
			movzx ecx, byte [rbx]
			inc rbx
			cmp ecx, 10
			jne .skip_cmt
			jmp .line_lp

		.parse_key:
			mov r14, rbx                        // key_start
		.key_lp:
			cmp rbx, r12
			jae .key_end
			movzx ecx, byte [rbx]
			cmp ecx, 'a'
			jb .chk_key_und
			cmp ecx, 'z'
			jbe .key_adv
		.chk_key_und:
			cmp ecx, '_'
			je .key_adv
			cmp ecx, '0'
			jb .key_end
			cmp ecx, '9'
			jbe .key_adv
			jmp .key_end
		.key_adv:
			inc rbx
			jmp .key_lp
		.key_end:
			cmp r14, rbx
			je .fail                            // empty key
			mov [rsp + frame.key_end], rbx      // key_end

			// Skip horizontal ws, require '='
		.eq_ws:
			cmp rbx, r12
			jae .fail
			movzx ecx, byte [rbx]
			cmp ecx, ' '
			je .eq_ws_nx
			cmp ecx, 9
			jne .chk_eq
		.eq_ws_nx:
			inc rbx
			jmp .eq_ws
		.chk_eq:
			cmp ecx, '='
			jne .fail
			inc rbx

			// Find end of logical line (rbp = line_end before '#' or '\r' or '\n')
			mov rbp, rbx
		.le_lp:
			cmp rbp, r12
			jae .le_found
			movzx ecx, byte [rbp]
			cmp ecx, 10
			je .le_found
			cmp ecx, 13
			je .le_found
			cmp ecx, '#'
			je .le_found
			inc rbp
			jmp .le_lp
		.le_found:
			// Trim trailing horizontal ws from [rbx..rbp)
		.tr_lp:
			cmp rbp, rbx
			jbe .tr_done
			movzx ecx, byte [rbp - 1]
			cmp ecx, ' '
			je .tr_dec
			cmp ecx, 9
			jne .tr_done
		.tr_dec:
			dec rbp
			jmp .tr_lp
		.tr_done:
			// Skip leading horizontal ws on value
		.vl_lp:
			cmp rbx, rbp
			jae .fail                           // empty value
			movzx ecx, byte [rbx]
			cmp ecx, ' '
			je .vl_inc
			cmp ecx, 9
			jne .dispatch_key
		.vl_inc:
			inc rbx
			jmp .vl_lp

		.dispatch_key:
			// ---- base_color = r g b [a] ----
			mov rdi, r14
			mov rsi, [rsp + frame.key_end]
			lea rdx, [rel k_base_color]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jz .k_emissive
			mov rdi, rbx
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_scan_f32
			else
				call prs.scan_f32
			end
			test rax, rax
			jz .fail
			movss dword [r13 + MaterialPbr.base_r], xmm0
			mov rdi, rax
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_skip_hws_req
			else
				call prs.skip_hws_req
			end
			test rax, rax
			jz .fail
			mov rdi, rax
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_scan_f32
			else
				call prs.scan_f32
			end
			test rax, rax
			jz .fail
			movss dword [r13 + MaterialPbr.base_g], xmm0
			mov rdi, rax
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_skip_hws_req
			else
				call prs.skip_hws_req
			end
			test rax, rax
			jz .fail
			mov rdi, rax
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_scan_f32
			else
				call prs.scan_f32
			end
			test rax, rax
			jz .fail
			movss dword [r13 + MaterialPbr.base_b], xmm0
			mov rbx, rax
			cmp rbx, rbp
			je .base_a_def
			mov rdi, rbx
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_skip_hws_req
			else
				call prs.skip_hws_req
			end
			test rax, rax
			jz .fail
			mov rdi, rax
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_scan_f32
			else
				call prs.scan_f32
			end
			test rax, rax
			jz .fail
			movss dword [r13 + MaterialPbr.base_a], xmm0
			mov rbx, rax
			jmp .expect_eol
		.base_a_def:
			mov dword [r13 + MaterialPbr.base_a], 0x3f800000
			jmp .expect_eol

			// ---- emissive = r g b ----
		.k_emissive:
			mov rdi, r14
			mov rsi, [rsp + frame.key_end]
			lea rdx, [rel k_emissive]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jz .k_metallic
			mov rdi, rbx
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_scan_f32
			else
				call prs.scan_f32
			end
			test rax, rax
			jz .fail
			movss dword [r13 + MaterialPbr.emissive_r], xmm0
			mov rdi, rax
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_skip_hws_req
			else
				call prs.skip_hws_req
			end
			test rax, rax
			jz .fail
			mov rdi, rax
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_scan_f32
			else
				call prs.scan_f32
			end
			test rax, rax
			jz .fail
			movss dword [r13 + MaterialPbr.emissive_g], xmm0
			mov rdi, rax
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_skip_hws_req
			else
				call prs.skip_hws_req
			end
			test rax, rax
			jz .fail
			mov rdi, rax
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_scan_f32
			else
				call prs.scan_f32
			end
			test rax, rax
			jz .fail
			movss dword [r13 + MaterialPbr.emissive_b], xmm0
			mov rbx, rax
			jmp .expect_eol

			// ---- single scalar float keys ----
		.k_metallic:
			mov qword [rsp + frame.tmp_off], MaterialPbr.metallic
			mov rdi, r14
			mov rsi, [rsp + frame.key_end]
			lea rdx, [rel k_metallic]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jnz .parse_scalar_f32
			mov qword [rsp + frame.tmp_off], MaterialPbr.roughness
			mov rdi, r14
			mov rsi, [rsp + frame.key_end]
			lea rdx, [rel k_roughness]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jnz .parse_scalar_f32
			mov qword [rsp + frame.tmp_off], MaterialPbr.ao_strength
			mov rdi, r14
			mov rsi, [rsp + frame.key_end]
			lea rdx, [rel k_ao]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jnz .parse_scalar_f32
			mov qword [rsp + frame.tmp_off], MaterialPbr.alpha_cutoff
			mov rdi, r14
			mov rsi, [rsp + frame.key_end]
			lea rdx, [rel k_alpha_cutoff]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jnz .parse_scalar_f32
			mov qword [rsp + frame.tmp_off], MaterialPbr.ior
			mov rdi, r14
			mov rsi, [rsp + frame.key_end]
			lea rdx, [rel k_ior]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jz .k_alpha_mode
		.parse_scalar_f32:
			mov rdi, rbx
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_scan_f32
			else
				call prs.scan_f32
			end
			test rax, rax
			jz .fail
			mov rcx, [rsp + frame.tmp_off]
			movss dword [r13 + rcx], xmm0
			mov rbx, rax
			jmp .expect_eol

			// ---- alpha_mode = opaque | mask | blend ----
		.k_alpha_mode:
			mov rdi, r14
			mov rsi, [rsp + frame.key_end]
			lea rdx, [rel k_alpha_mode]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jz .k_bools
			mov qword [rsp + frame.tmp_off], MAT_ALPHA_OPAQUE
			mov rdi, rbx
			mov rsi, rbp
			lea rdx, [rel v_opaque]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jnz .set_alpha
			mov qword [rsp + frame.tmp_off], MAT_ALPHA_MASK
			mov rdi, rbx
			mov rsi, rbp
			lea rdx, [rel v_mask]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jnz .set_alpha
			mov qword [rsp + frame.tmp_off], MAT_ALPHA_BLEND
			mov rdi, rbx
			mov rsi, rbp
			lea rdx, [rel v_blend]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jz .fail
		.set_alpha:
			mov ecx, dword [r13 + MaterialPbr.flags]
			and ecx, ~MAT_FLAG_ALPHA_MASK
			mov edx, dword [rsp + frame.tmp_off]
			shl edx, MAT_FLAG_ALPHA_SHIFT
			or ecx, edx
			mov dword [r13 + MaterialPbr.flags], ecx
			mov rbx, rbp
			jmp .expect_eol

			// ---- boolean flags: double_sided, unlit ----
		.k_bools:
			mov qword [rsp + frame.tmp_off], MAT_FLAG_DOUBLE_SIDED
			mov rdi, r14
			mov rsi, [rsp + frame.key_end]
			lea rdx, [rel k_double_sided]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jnz .parse_bool
			mov qword [rsp + frame.tmp_off], MAT_FLAG_UNLIT
			mov rdi, r14
			mov rsi, [rsp + frame.key_end]
			lea rdx, [rel k_unlit]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jz .k_tex
		.parse_bool:
			mov rdi, rbx
			mov rsi, rbp
			lea rdx, [rel v_true]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jnz .bool_true
			mov rdi, rbx
			mov rsi, rbp
			lea rdx, [rel v_false]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jz .fail
			mov ecx, dword [r13 + MaterialPbr.flags]
			mov edx, dword [rsp + frame.tmp_off]
			not edx
			and ecx, edx
			mov dword [r13 + MaterialPbr.flags], ecx
			mov rbx, rbp
			jmp .expect_eol
		.bool_true:
			mov ecx, dword [r13 + MaterialPbr.flags]
			or ecx, dword [rsp + frame.tmp_off]
			mov dword [r13 + MaterialPbr.flags], ecx
			mov rbx, rbp
			jmp .expect_eol

			// ---- texture indices: base_color_tex, mr_tex, normal_tex ----
		.k_tex:
			mov qword [rsp + frame.tmp_off], MaterialPbr.base_color_tex
			mov qword [rsp + frame.tmp_flag], MAT_FLAG_HAS_BASE_TEX
			mov rdi, r14
			mov rsi, [rsp + frame.key_end]
			lea rdx, [rel k_base_tex]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jnz .parse_tex
			mov qword [rsp + frame.tmp_off], MaterialPbr.mr_tex
			mov qword [rsp + frame.tmp_flag], MAT_FLAG_HAS_MR_TEX
			mov rdi, r14
			mov rsi, [rsp + frame.key_end]
			lea rdx, [rel k_mr_tex]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jnz .parse_tex
			mov qword [rsp + frame.tmp_off], MaterialPbr.normal_tex
			mov qword [rsp + frame.tmp_flag], MAT_FLAG_HAS_NORMAL_TEX
			mov rdi, r14
			mov rsi, [rsp + frame.key_end]
			lea rdx, [rel k_normal_tex]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jz .fail                            // reject unknown key!
		.parse_tex:
			mov rdi, rbx
			mov rsi, rbp
			lea rdx, [rel v_none]
			if_abi win64_x64
				call _mat_prs_tok_eq
			else
				call prs.tok_eq
			end
			test rax, rax
			jz .tex_num
			mov rcx, [rsp + frame.tmp_off]
			mov dword [r13 + rcx], MAT_TEX_NONE
			mov ecx, dword [r13 + MaterialPbr.flags]
			mov edx, dword [rsp + frame.tmp_flag]
			not edx
			and ecx, edx
			mov dword [r13 + MaterialPbr.flags], ecx
			mov rbx, rbp
			jmp .expect_eol
		.tex_num:
			mov rdi, rbx
			mov rsi, rbp
			if_abi win64_x64
				call _mat_prs_scan_u32
			else
				call prs.scan_u32
			end
			test rax, rax
			jz .fail
			cmp edx, -1
			je .fail                            // 0xffffffff reserved for MAT_TEX_NONE
			mov rcx, [rsp + frame.tmp_off]
			mov dword [r13 + rcx], edx
			mov ecx, dword [r13 + MaterialPbr.flags]
			or ecx, dword [rsp + frame.tmp_flag]
			mov dword [r13 + MaterialPbr.flags], ecx
			mov rbx, rax

		.expect_eol:
			cmp rbx, rbp
			jne .fail                           // trailing garbage on value line
			// Advance past comment/CR/LF to next line
		.adv_eol:
			cmp rbx, r12
			jae .eof
			movzx ecx, byte [rbx]
			inc rbx
			cmp ecx, 10
			jne .adv_eol
			jmp .line_lp

		.eof:
			mov rdi, r13
			if_abi win64_x64
				call _mat_validate
			else
				call validate
			end
			jmp .done
		.fail:
			xor eax, eax
		.done:
		end
		ret

		align 16
		// shade_lit(rdi=MaterialPbr*, rsi=nrm3*, rdx=view3*, rcx=light3*, r8=vcol4_or_null, r9=out_rgba4*)
		// Evaluates GGX microfacet NDF + Schlick Fresnel + metallic-roughness diffuse/specular + ambient + emissive.
		// Convention: nrm3 = outward surface normal, view3 = surface-to-eye, light3 = surface-to-light.
		// All vectors defensively normalized; roughness clamped to [0.04, 1.0]; double-sided flips backfacing N.
		// Output clamped to [0, 1] linear RGBA (NaN-safe). Zero powf/expf calls!
		if_abi win64_x64
			align 16
		shade_lit:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			mov r8, [rsp + 224]
			mov r9, [rsp + 232]
			call _mat_shade_lit
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_mat_shade_lit:
		else
		shade_lit:
		end
		sub rsp, 16

		// Albedo = base_color * (vcol4 ? vcol4 : (1,1,1,1)) -> xmm12..xmm15
		movss xmm12, dword [rdi + MaterialPbr.base_r]
		movss xmm13, dword [rdi + MaterialPbr.base_g]
		movss xmm14, dword [rdi + MaterialPbr.base_b]
		movss xmm15, dword [rdi + MaterialPbr.base_a]
		test r8, r8
		jz .no_vcol
		mulss xmm12, dword [r8 + 0]
		mulss xmm13, dword [r8 + 4]
		mulss xmm14, dword [r8 + 8]
		mulss xmm15, dword [r8 + 12]
	.no_vcol:
		// Unlit fast path: clamp(albedo.rgb + emissive.rgb, 0..1), alpha = clamp(albedo.a, 0..1)
		mov r10d, dword [rdi + MaterialPbr.flags]
		test r10d, MAT_FLAG_UNLIT
		jz .lit_path
		addss xmm12, dword [rdi + MaterialPbr.emissive_r]
		addss xmm13, dword [rdi + MaterialPbr.emissive_g]
		addss xmm14, dword [rdi + MaterialPbr.emissive_b]
		jmp .clamp_store

	.lit_path:
		// Spill albedo to [rsp+0..12] so xmm0..xmm15 are free for vector/BRDF math
		movss dword [rsp + 0], xmm12
		movss dword [rsp + 4], xmm13
		movss dword [rsp + 8], xmm14
		movss dword [rsp + 12], xmm15

		// Load & normalize N (xmm0,xmm1,xmm2), V (xmm3,xmm4,xmm5), L (xmm6,xmm7,xmm8)
		// Reject non-finite squared length (NaN/+Inf) as well as <= 1e-20
		movss xmm0, dword [rsi + 0]
		movss xmm1, dword [rsi + 4]
		movss xmm2, dword [rsi + 8]
		movss xmm9, xmm0
		mulss xmm9, xmm0
		movss xmm10, xmm1
		mulss xmm10, xmm1
		addss xmm9, xmm10
		movss xmm10, xmm2
		mulss xmm10, xmm2
		addss xmm9, xmm10
		movd eax, xmm9
		and eax, 0x7f800000
		cmp eax, 0x7f800000
		je .n_def
		ucomiss xmm9, dword [rel mat_f32_consts + 44]
		ja .n_norm
	.n_def:
		xorps xmm0, xmm0
		movss xmm1, dword [rel mat_f32_consts + 4]
		xorps xmm2, xmm2
		jmp .load_v
	.n_norm:
		sqrtss xmm9, xmm9
		movss xmm10, dword [rel mat_f32_consts + 4]
		divss xmm10, xmm9
		mulss xmm0, xmm10
		mulss xmm1, xmm10
		mulss xmm2, xmm10

	.load_v:
		movss xmm3, dword [rdx + 0]
		movss xmm4, dword [rdx + 4]
		movss xmm5, dword [rdx + 8]
		movss xmm9, xmm3
		mulss xmm9, xmm3
		movss xmm10, xmm4
		mulss xmm10, xmm4
		addss xmm9, xmm10
		movss xmm10, xmm5
		mulss xmm10, xmm5
		addss xmm9, xmm10
		movd eax, xmm9
		and eax, 0x7f800000
		cmp eax, 0x7f800000
		je .v_def
		ucomiss xmm9, dword [rel mat_f32_consts + 44]
		ja .v_norm
	.v_def:
		xorps xmm3, xmm3
		xorps xmm4, xmm4
		movss xmm5, dword [rel mat_f32_consts + 4]
		jmp .load_l
	.v_norm:
		sqrtss xmm9, xmm9
		movss xmm10, dword [rel mat_f32_consts + 4]
		divss xmm10, xmm9
		mulss xmm3, xmm10
		mulss xmm4, xmm10
		mulss xmm5, xmm10

	.load_l:
		movss xmm6, dword [rcx + 0]
		movss xmm7, dword [rcx + 4]
		movss xmm8, dword [rcx + 8]
		movss xmm9, xmm6
		mulss xmm9, xmm6
		movss xmm10, xmm7
		mulss xmm10, xmm7
		addss xmm9, xmm10
		movss xmm10, xmm8
		mulss xmm10, xmm8
		addss xmm9, xmm10
		movd eax, xmm9
		and eax, 0x7f800000
		cmp eax, 0x7f800000
		je .l_def
		ucomiss xmm9, dword [rel mat_f32_consts + 44]
		ja .l_norm
	.l_def:
		xorps xmm6, xmm6
		movss xmm7, dword [rel mat_f32_consts + 4]
		xorps xmm8, xmm8
		jmp .check_ds
	.l_norm:
		sqrtss xmm9, xmm9
		movss xmm10, dword [rel mat_f32_consts + 4]
		divss xmm10, xmm9
		mulss xmm6, xmm10
		mulss xmm7, xmm10
		mulss xmm8, xmm10

	.check_ds:
		// NdotV = dot(N, V); if DOUBLE_SIDED and NdotV < 0, flip N = -N
		movss xmm9, xmm0
		mulss xmm9, xmm3
		movss xmm10, xmm1
		mulss xmm10, xmm4
		addss xmm9, xmm10
		movss xmm10, xmm2
		mulss xmm10, xmm5
		addss xmm9, xmm10                       // xmm9 = NdotV
		test r10d, MAT_FLAG_DOUBLE_SIDED
		jz .ndv_clamp
		ucomiss xmm9, dword [rel mat_f32_consts + 0]
		jae .ndv_clamp
		xorps xmm0, [rel mat_sign_mask]
		xorps xmm1, [rel mat_sign_mask]
		xorps xmm2, [rel mat_sign_mask]
		xorps xmm9, [rel mat_sign_mask]
	.ndv_clamp:
		maxss xmm9, dword [rel mat_f32_consts + 36] // xmm9 = max(NdotV, 1e-6)

		// NdotL = max(dot(N, L), 0.0) -> xmm10
		movss xmm10, xmm0
		mulss xmm10, xmm6
		movss xmm11, xmm1
		mulss xmm11, xmm7
		addss xmm10, xmm11
		movss xmm11, xmm2
		mulss xmm11, xmm8
		addss xmm10, xmm11
		maxss xmm10, dword [rel mat_f32_consts + 0] // xmm10 = NdotL

		// Half vector H = normalize(V + L) -> overwrite L in (xmm6, xmm7, xmm8)
		addss xmm6, xmm3
		addss xmm7, xmm4
		addss xmm8, xmm5
		movss xmm11, xmm6
		mulss xmm11, xmm6
		movss xmm12, xmm7
		mulss xmm12, xmm7
		addss xmm11, xmm12
		movss xmm12, xmm8
		mulss xmm12, xmm8
		addss xmm11, xmm12
		ucomiss xmm11, dword [rel mat_f32_consts + 44]
		ja .h_norm
		movss xmm6, xmm0
		movss xmm7, xmm1
		movss xmm8, xmm2
		jmp .brdf
	.h_norm:
		sqrtss xmm11, xmm11
		movss xmm12, dword [rel mat_f32_consts + 4]
		divss xmm12, xmm11
		mulss xmm6, xmm12
		mulss xmm7, xmm12
		mulss xmm8, xmm12

	.brdf:
		// NdotH -> xmm11, VdotH -> xmm12
		movss xmm11, xmm0
		mulss xmm11, xmm6
		movss xmm13, xmm1
		mulss xmm13, xmm7
		addss xmm11, xmm13
		movss xmm13, xmm2
		mulss xmm13, xmm8
		addss xmm11, xmm13
		maxss xmm11, dword [rel mat_f32_consts + 0] // xmm11 = NdotH

		movss xmm12, xmm3
		mulss xmm12, xmm6
		movss xmm13, xmm4
		mulss xmm13, xmm7
		addss xmm12, xmm13
		movss xmm13, xmm5
		mulss xmm13, xmm8
		addss xmm12, xmm13
		maxss xmm12, dword [rel mat_f32_consts + 0] // xmm12 = VdotH

		// Metallic (xmm0), roughness clamped >= 0.04 (xmm1), alpha = r*r (xmm2), a2 = alpha*alpha (xmm3)
		movss xmm0, dword [rdi + MaterialPbr.metallic]
		movss xmm1, dword [rdi + MaterialPbr.roughness]
		maxss xmm1, dword [rel mat_f32_consts + 24] // 0.04
		movss xmm2, xmm1
		mulss xmm2, xmm1                            // alpha
		movss xmm3, xmm2
		mulss xmm3, xmm2                            // a2

		// GGX NDF: D = a2 / (pi * ((NdotH^2)*(a2 - 1) + 1)^2) -> xmm5
		movss xmm5, xmm11
		mulss xmm5, xmm11                           // NdotH^2
		movss xmm6, xmm3
		subss xmm6, dword [rel mat_f32_consts + 4]  // a2 - 1
		mulss xmm6, xmm5
		addss xmm6, dword [rel mat_f32_consts + 4]  // denom = NdotH^2*(a2-1) + 1
		mulss xmm6, xmm6                            // denom^2
		movss xmm5, xmm3
		mulss xmm5, dword [rel mat_f32_consts + 28] // a2 * (1 / pi)
		divss xmm5, xmm6                            // xmm5 = D

		// Smith-Schlick G approximation (k = (r+1)^2 / 8)
		// G_vis = D * G / (4 * NdotV * NdotL) = D * 0.25 / max((NdotV*(1-k)+k)*(NdotL*(1-k)+k), 1e-6)
		movss xmm6, xmm1
		addss xmm6, dword [rel mat_f32_consts + 4]  // r + 1
		mulss xmm6, xmm6
		mulss xmm6, dword [rel mat_f32_consts + 56] // k = (r+1)^2 / 8
		movss xmm7, dword [rel mat_f32_consts + 4]
		subss xmm7, xmm6                            // 1 - k
		movss xmm13, xmm9
		mulss xmm13, xmm7
		addss xmm13, xmm6                           // g_v = NdotV*(1-k) + k
		movss xmm14, xmm10
		mulss xmm14, xmm7
		addss xmm14, xmm6                           // g_l = NdotL*(1-k) + k
		mulss xmm13, xmm14
		maxss xmm13, dword [rel mat_f32_consts + 36]
		mulss xmm5, dword [rel mat_f32_consts + 52] // * 0.25
		divss xmm5, xmm13                           // xmm5 = D * G / (4 * NdotV * NdotL)

		// Schlick Fresnel power: fres = (1 - VdotH)^5 (3 muls!) -> xmm6
		movss xmm6, dword [rel mat_f32_consts + 4]
		subss xmm6, xmm12                           // u = 1 - VdotH
		movss xmm7, xmm6
		mulss xmm7, xmm6                            // u^2
		mulss xmm7, xmm7                            // u^4
		mulss xmm6, xmm7                            // u^5

		// Dielectric F0 from MaterialPbr.ior: F0_d = ((ior - 1) / (ior + 1))^2
		movss xmm4, dword [rdi + MaterialPbr.ior]
		movss xmm8, xmm4
		subss xmm8, dword [rel mat_f32_consts + 4]  // ior - 1
		addss xmm4, dword [rel mat_f32_consts + 4]  // ior + 1
		divss xmm8, xmm4
		movss xmm4, xmm8
		mulss xmm4, xmm8                            // xmm4 = F0_dielectric

		// Reload albedo -> (xmm12, xmm13, xmm14, xmm15)
		movss xmm12, dword [rsp + 0]
		movss xmm13, dword [rsp + 4]
		movss xmm14, dword [rsp + 8]
		movss xmm15, dword [rsp + 12]

		// F0 = mix(F0_dielectric, albedo.rgb, metallic) -> (xmm1, xmm2, xmm3)
		movss xmm7, dword [rel mat_f32_consts + 4]
		subss xmm7, xmm0                            // 1 - metallic
		movss xmm8, xmm4
		mulss xmm8, xmm7                            // F0_d * (1 - metallic)

		movss xmm1, xmm12
		mulss xmm1, xmm0
		addss xmm1, xmm8                            // F0.r
		movss xmm2, xmm13
		mulss xmm2, xmm0
		addss xmm2, xmm8                            // F0.g
		movss xmm3, xmm14
		mulss xmm3, xmm0
		addss xmm3, xmm8                            // F0.b

		// F = F0 + (1 - F0) * fres -> (xmm1, xmm2, xmm3)
		movss xmm4, dword [rel mat_f32_consts + 4]
		movss xmm8, xmm4
		subss xmm8, xmm1
		mulss xmm8, xmm6
		addss xmm1, xmm8

		movss xmm8, xmm4
		subss xmm8, xmm2
		mulss xmm8, xmm6
		addss xmm2, xmm8

		movss xmm8, xmm4
		subss xmm8, xmm3
		mulss xmm8, xmm6
		addss xmm3, xmm8

		// Diffuse weight: kd = (1 - metallic) * NdotL * (I / pi) + ambient * ao -> xmm8
		movss xmm6, dword [rdi + MaterialPbr.ao_strength]
		mulss xmm6, dword [rel mat_f32_consts + 32] // amb = 0.14 * ao
		movss xmm8, xmm7                            // 1 - metallic
		mulss xmm8, xmm10                           // * NdotL
		mulss xmm8, dword [rel mat_f32_consts + 28] // * (1 / pi)
		mulss xmm8, dword [rel mat_f32_consts + 40] // * I (2.8)
		addss xmm8, xmm6                            // + ambient

		// Specular scalar = xmm5 * NdotL * I -> xmm5
		mulss xmm5, xmm10
		mulss xmm5, dword [rel mat_f32_consts + 40]

		// Final color = albedo * (diffuse+ambient) + F * spec + emissive -> (xmm12, xmm13, xmm14)
		mulss xmm12, xmm8
		mulss xmm1, xmm5
		addss xmm12, xmm1
		addss xmm12, dword [rdi + MaterialPbr.emissive_r]

		mulss xmm13, xmm8
		mulss xmm2, xmm5
		addss xmm13, xmm2
		addss xmm13, dword [rdi + MaterialPbr.emissive_g]

		mulss xmm14, xmm8
		mulss xmm3, xmm5
		addss xmm14, xmm3
		addss xmm14, dword [rdi + MaterialPbr.emissive_b]

	.clamp_store:
		// NaN-safe clamp RGBA to [0.0, 1.0]: maxss x, 0.0 then minss x, 1.0 maps NaN -> 0.0
		movss xmm0, dword [rel mat_f32_consts + 0]
		movss xmm1, dword [rel mat_f32_consts + 4]
		maxss xmm12, xmm0
		minss xmm12, xmm1
		maxss xmm13, xmm0
		minss xmm13, xmm1
		maxss xmm14, xmm0
		minss xmm14, xmm1
		maxss xmm15, xmm0
		minss xmm15, xmm1
		movss dword [r9 + 0], xmm12
		movss dword [r9 + 4], xmm13
		movss dword [r9 + 8], xmm14
		movss dword [r9 + 12], xmm15
		add rsp, 16
		ret

	end
end
