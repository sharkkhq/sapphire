// std/gfx/material.asm — Layer 0/1: Freestanding Reusable PBR Material Format (`.kmat`)
// Dependencies: none (zero OS, zero graphics-API dependencies). Emits 0 bytes on import.
// Preserves x18 (Windows ARM64 TEB). All routines contract-verified by kyogre advise --contracts.
//
// Provides:
//   - MaterialPbr (64 bytes = 4 x vec4, std140/GPU-uniform aligned, 1:1 with glTF 2.0 metallic-roughness)
//   - Binary `.kmat` container (16B KmatHeader + N * 64B MaterialPbr) pack & zero-copy validated parse
//   - Human-readable text `.kmat` parser (`key = value`, `#` comments, CRLF/LF safe)
//   - Reusable freestanding `mat_parse_f32` / `mat_parse_u32` (also consumed by std/gfx/gltf.asm)
//   - GGX microfacet + Schlick Fresnel PBR surface shader (`mat_shade_lit`) with zero powf/expf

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

if_arch aarch64

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract mat_init_default
    inputs    x0
    outputs   none
    clobbers  x1, x2, flags
    stack_max 0
    stack_net 0
end

contract mat_init_gltf_default
    inputs    x0
    outputs   none
    clobbers  x1, x2, flags
    stack_max 0
    stack_net 0
end

contract mat_is_finite_range
    inputs    v0, v1, v2
    outputs   x0
    clobbers  x1, flags
    stack_max 0
    stack_net 0
end

contract mat_validate
    inputs    x0
    outputs   x0
    clobbers  x1..x5, v0..v2, flags
    stack_max 32
    stack_net 0
end

contract mat_pack_kmat
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9..x12, v0..v2, flags
    stack_max 80
    stack_net 0
end

contract mat_parse_kmat
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, x9..x12, v0..v2, flags
    stack_max 80
    stack_net 0
end

contract mat_parse_u32
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x6, flags
    stack_max 0
    stack_net 0
end

contract mat_parse_f32
    inputs    x0, x1
    outputs   x0, v0
    clobbers  x1..x7, x9..x15, v1..v2, flags
    stack_max 0
    stack_net 0
end

contract mat_tok_eq
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x3..x6, flags
    stack_max 0
    stack_net 0
end

contract mat_skip_hws_req
    inputs    x0, x1
    outputs   x0
    clobbers  x2, flags
    stack_max 0
    stack_net 0
end

contract mat_parse_text
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x15, v0..v4, flags
    stack_max 112
    stack_net 0
end

contract mat_shade_lit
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

align 8
mat_f64_10:
    f64 10.0
    f64 0.1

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
// mat_init_default(x0=MaterialPbr*)
// Friendly PBR default: white dielectric (metallic=0.0, roughness=0.5, ao=1.0, ior=1.5).
mat_init_default:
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

// mat_init_gltf_default(x0=MaterialPbr*)
// Exact glTF 2.0 spec default (metallicFactor=1.0, roughnessFactor=1.0, baseColor=(1,1,1,1)).
mat_init_gltf_default:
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

// mat_is_finite_range(s0=val, s1=lo, s2=hi) -> x0=1 if finite and lo <= val <= hi, else 0
// Explicitly checks IEEE-754 exponent bits to reject NaN and +/-Inf without AArch64 fcmp NaN traps.
mat_is_finite_range:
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

// mat_validate(x0=MaterialPbr*) -> x0=1 valid / 0 invalid
mat_validate:
    frame save x30, x19 align 16
        cbz x0, .bad
        mov x19, x0
        adr x5, mat_f32_consts

        // base_color RGBA in [0.0, 1.0]
        ldr s1, [x5, 0]                 // 0.0
        ldr s2, [x5, 4]                 // 1.0
        ldr s0, [x19, MaterialPbr.base_r]
        bl mat_is_finite_range
        cbz x0, .bad
        ldr s0, [x19, MaterialPbr.base_g]
        bl mat_is_finite_range
        cbz x0, .bad
        ldr s0, [x19, MaterialPbr.base_b]
        bl mat_is_finite_range
        cbz x0, .bad
        ldr s0, [x19, MaterialPbr.base_a]
        bl mat_is_finite_range
        cbz x0, .bad

        // metallic, roughness, ao_strength, alpha_cutoff in [0.0, 1.0]
        ldr s0, [x19, MaterialPbr.metallic]
        bl mat_is_finite_range
        cbz x0, .bad
        ldr s0, [x19, MaterialPbr.roughness]
        bl mat_is_finite_range
        cbz x0, .bad
        ldr s0, [x19, MaterialPbr.ao_strength]
        bl mat_is_finite_range
        cbz x0, .bad
        ldr s0, [x19, MaterialPbr.alpha_cutoff]
        bl mat_is_finite_range
        cbz x0, .bad

        // emissive RGB in [0.0, 1e6] (allows HDR emissive factors)
        adr x5, mat_f32_consts
        ldr s1, [x5, 0]                 // 0.0
        ldr s2, [x5, 20]                // 1e6
        ldr s0, [x19, MaterialPbr.emissive_r]
        bl mat_is_finite_range
        cbz x0, .bad
        ldr s0, [x19, MaterialPbr.emissive_g]
        bl mat_is_finite_range
        cbz x0, .bad
        ldr s0, [x19, MaterialPbr.emissive_b]
        bl mat_is_finite_range
        cbz x0, .bad

        // ior in [1.0, 5.0]
        adr x5, mat_f32_consts
        ldr s1, [x5, 4]                 // 1.0
        ldr s2, [x5, 16]                // 5.0
        ldr s0, [x19, MaterialPbr.ior]
        bl mat_is_finite_range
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

// mat_pack_kmat(x0=dst, x1=dst_cap, x2=mats*, x3=count) -> x0=bytes_written (0 on fail)
mat_pack_kmat:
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
        bl mat_validate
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

// mat_parse_kmat(x0=src, x1=src_len, x2=mats_out*, x3=max_mats) -> x0=count (>=0) or -1 on fail
mat_parse_kmat:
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
        bl mat_validate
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

// mat_parse_u32(x0=ptr, x1=end) -> x0=next_ptr (0 on fail), x1=u32_val
// Parses unsigned decimal integer with strict u32 overflow checking.
mat_parse_u32:
    cmp x0, x1
    b.hs .fail
    ldrb w2, [x0]
    sub w3, w2, '0'
    cmp w3, 9
    b.hi .fail
    mov x4, 0                           // acc (u64)
    mov x5, 10
    movi x6, 0xffffffff
.lp:
    cmp x0, x1
    b.hs .ok
    ldrb w2, [x0]
    sub w3, w2, '0'
    cmp w3, 9
    b.hi .ok
    madd x4, x4, x5, x3
    cmp x4, x6
    b.hi .fail
    add x0, x0, 1
    b .lp
.ok:
    mov x1, x4
    ret
.fail:
    mov x0, 0
    mov x1, 0
    ret

// mat_parse_f32(x0=ptr, x1=end) -> x0=next_ptr (0 on fail), s0=f32 value
// Parses [+-]? digits (.digits)? ([eE][+-]?digits)? using a 19-digit u64 significand +
// exact signed decimal exponent so arbitrary leading/trailing zero runs never overflow f64.
mat_parse_f32:
    cmp x0, x1
    b.hs .fail
    mov w2, 0                           // neg = 0
    ldrb w3, [x0]
    cmp w3, '-'
    b.ne .chk_plus
    mov w2, 1
    add x0, x0, 1
    b .digits
.chk_plus:
    cmp w3, '+'
    b.ne .digits
    add x0, x0, 1
.digits:
    mov x12, 0                          // mant (u64, up to 19 significant digits)
    mov w13, 0                          // sig_digits (0..19)
    mov w14, 0                          // dec_exp (signed i32)
    mov w4, 0                           // saw_digit = 0
    mov x15, 10
.int_lp:
    cmp x0, x1
    b.hs .chk_seen
    ldrb w3, [x0]
    sub w5, w3, '0'
    cmp w5, 9
    b.hi .chk_dot
    mov w4, 1
    cbnz w13, .int_sig
    cbz w5, .int_adv                    // skip leading zeros
.int_sig:
    cmp w13, 19
    b.hs .int_extra
    madd x12, x12, x15, x5
    add w13, w13, 1
    b .int_adv
.int_extra:
    cmp w14, 4000
    b.ge .int_adv
    add w14, w14, 1                     // extra integer digit beyond 19
.int_adv:
    add x0, x0, 1
    b .int_lp

.chk_dot:
    cmp w3, '.'
    b.ne .chk_seen
    add x0, x0, 1
.frac_lp:
    cmp x0, x1
    b.hs .chk_seen
    ldrb w3, [x0]
    sub w5, w3, '0'
    cmp w5, 9
    b.hi .chk_seen
    mov w4, 1
    cbnz w13, .frac_sig
    cbnz w5, .frac_sig
    // Leading fractional zero before first significant digit
    cmp w14, -4000
    b.le .frac_adv
    sub w14, w14, 1
    b .frac_adv
.frac_sig:
    cmp w13, 19
    b.hs .frac_adv                      // ignore trailing frac digits past 19 sig digits
    madd x12, x12, x15, x5
    add w13, w13, 1
    sub w14, w14, 1
.frac_adv:
    add x0, x0, 1
    b .frac_lp

.chk_seen:
    cbz w4, .fail
    // Optional exponent [eE][+-]?digits
    mov w7, 0                           // signed exp_val = 0
    cmp x0, x1
    b.hs .apply_exp
    ldrb w3, [x0]
    cmp w3, 'e'
    b.eq .parse_exp
    cmp w3, 'E'
    b.ne .apply_exp
.parse_exp:
    add x0, x0, 1
    cmp x0, x1
    b.hs .fail
    mov w6, 0                           // exp_neg = 0
    ldrb w3, [x0]
    cmp w3, '-'
    b.ne .exp_plus
    mov w6, 1
    add x0, x0, 1
    b .exp_dig
.exp_plus:
    cmp w3, '+'
    b.ne .exp_dig
    add x0, x0, 1
.exp_dig:
    mov w9, 0                           // saw_exp_digit = 0
.exp_lp:
    cmp x0, x1
    b.hs .exp_done
    ldrb w3, [x0]
    sub w5, w3, '0'
    cmp w5, 9
    b.hi .exp_done
    mov w9, 1
    cmp w7, 1000
    b.hs .exp_skip
    mov w10, 10
    madd w7, w7, w10, w5
.exp_skip:
    add x0, x0, 1
    b .exp_lp
.exp_done:
    cbz w9, .fail
    cbz w6, .apply_exp
    neg w7, w7

.apply_exp:
    // Zero significand -> exact +/- 0.0f regardless of exponent
    cbnz x12, .nonzero
    fmov d0, xzr
    b .finish
.nonzero:
    // eff_exp = dec_exp + signed_exp; normalized magnitude ~ 10^(eff_exp + sig_digits - 1)
    add w14, w14, w7                    // eff_exp (signed)
    add w6, w14, w13
    sub w6, w6, 1                       // floor(log10(|val|))
    cmp w6, 39
    b.gt .fail                          // guaranteed > FLT_MAX (3.4e38)
    cmp w6, -47
    b.ge .scale_d0
    fmov d0, xzr                        // guaranteed underflow to 0.0f
    b .finish
.scale_d0:
    ucvtf d0, x12
    adr x11, mat_f64_10
    ldr d1, [x11, 0]                    // exact 10.0
    cmp w14, 0
    b.eq .finish
    b.lt .scale_neg
.scale_pos:
    cbz w14, .finish
    fmul d0, d0, d1
    sub w14, w14, 1
    b .scale_pos
.scale_neg:
    neg w14, w14
.scale_neg_lp:
    cbz w14, .finish
    fdiv d0, d0, d1                     // exact division by 10.0 avoids repeated 0.1 rounding drift
    sub w14, w14, 1
    b .scale_neg_lp
.finish:
    cbz w2, .cvt
    fneg d0, d0
.cvt:
    fcvt s0, d0
    // Reject non-finite result (Inf/NaN)
    fmov w5, s0
    movi w6, 0x7f800000
    and w5, w5, w6
    cmp w5, w6
    b.eq .fail
    ret
.fail:
    mov x0, 0
    fmov s0, wzr
    ret

// Internal helper (not exported): compare slice [x0..x1) to NUL-terminated cstr x2 -> x0=1/0
// Leaf helper; clobbers x3, x4, x5, flags.
mat_tok_eq:
    mov x3, x0
    mov x4, x2
.lp:
    ldrb w5, [x4], 1
    cbz w5, .end_str
    cmp x3, x1
    b.hs .no
    ldrb w6, [x3], 1
    cmp w5, w6
    b.ne .no
    b .lp
.end_str:
    cmp x3, x1
    b.ne .no
    mov x0, 1
    ret
.no:
    mov x0, 0
    ret

// mat_skip_hws_req(x0=cur, x1=end) -> x0=next_cur (0 if <1 horizontal ws or reaches end)
mat_skip_hws_req:
    cmp x0, x1
    b.hs .sh_no
    ldrb w2, [x0]
    cmp w2, ' '
    b.eq .sh_lp
    cmp w2, 9
    b.ne .sh_no
.sh_lp:
    add x0, x0, 1
    cmp x0, x1
    b.hs .sh_no
    ldrb w2, [x0]
    cmp w2, ' '
    b.eq .sh_lp
    cmp w2, 9
    b.eq .sh_lp
    ret
.sh_no:
    mov x0, 0
    ret

// mat_parse_text(x0=src, x1=src_len, x2=MaterialPbr*) -> x0=1 ok / 0 fail
// Parses human-readable `.kmat` key-value text starting from mat_init_default.
// Supports `#` comments, CRLF/LF, and keys:
//   base_color, emissive, metallic, roughness, ao, alpha_mode, alpha_cutoff,
//   ior, double_sided, unlit, base_color_tex, mr_tex, normal_tex.
mat_parse_text:
    frame save x30, x19..x26 align 16
        cbz x0, .fail
        cbz x2, .fail
        mov x19, x0                     // cur
        add x20, x0, x1                 // end
        mov x21, x2                     // MaterialPbr*

        mov x0, x21
        bl mat_init_default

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
        bl mat_tok_eq
        cbz x0, .k_emissive
        mov x0, x19
        mov x1, x24
        bl mat_parse_f32
        cbz x0, .fail
        str s0, [x21, MaterialPbr.base_r]
        mov x1, x24
        bl mat_skip_hws_req
        cbz x0, .fail
        mov x1, x24
        bl mat_parse_f32
        cbz x0, .fail
        str s0, [x21, MaterialPbr.base_g]
        mov x1, x24
        bl mat_skip_hws_req
        cbz x0, .fail
        mov x1, x24
        bl mat_parse_f32
        cbz x0, .fail
        str s0, [x21, MaterialPbr.base_b]
        mov x19, x0
        cmp x19, x24
        b.eq .base_a_def
        mov x0, x19
        mov x1, x24
        bl mat_skip_hws_req
        cbz x0, .fail
        mov x1, x24
        bl mat_parse_f32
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
        bl mat_tok_eq
        cbz x0, .k_metallic
        mov x0, x19
        mov x1, x24
        bl mat_parse_f32
        cbz x0, .fail
        str s0, [x21, MaterialPbr.emissive_r]
        mov x1, x24
        bl mat_skip_hws_req
        cbz x0, .fail
        mov x1, x24
        bl mat_parse_f32
        cbz x0, .fail
        str s0, [x21, MaterialPbr.emissive_g]
        mov x1, x24
        bl mat_skip_hws_req
        cbz x0, .fail
        mov x1, x24
        bl mat_parse_f32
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
        bl mat_tok_eq
        cbnz x0, .parse_scalar_f32
        mov x25, MaterialPbr.roughness
        mov x0, x22
        mov x1, x23
        adr x2, k_roughness
        bl mat_tok_eq
        cbnz x0, .parse_scalar_f32
        mov x25, MaterialPbr.ao_strength
        mov x0, x22
        mov x1, x23
        adr x2, k_ao
        bl mat_tok_eq
        cbnz x0, .parse_scalar_f32
        mov x25, MaterialPbr.alpha_cutoff
        mov x0, x22
        mov x1, x23
        adr x2, k_alpha_cutoff
        bl mat_tok_eq
        cbnz x0, .parse_scalar_f32
        mov x25, MaterialPbr.ior
        mov x0, x22
        mov x1, x23
        adr x2, k_ior
        bl mat_tok_eq
        cbz x0, .k_alpha_mode
    .parse_scalar_f32:
        mov x0, x19
        mov x1, x24
        bl mat_parse_f32
        cbz x0, .fail
        str s0, [x21, x25]
        mov x19, x0
        b .expect_eol

        // ---- alpha_mode = opaque | mask | blend ----
    .k_alpha_mode:
        mov x0, x22
        mov x1, x23
        adr x2, k_alpha_mode
        bl mat_tok_eq
        cbz x0, .k_bools
        mov w25, MAT_ALPHA_OPAQUE
        mov x0, x19
        mov x1, x24
        adr x2, v_opaque
        bl mat_tok_eq
        cbnz x0, .set_alpha
        mov w25, MAT_ALPHA_MASK
        mov x0, x19
        mov x1, x24
        adr x2, v_mask
        bl mat_tok_eq
        cbnz x0, .set_alpha
        mov w25, MAT_ALPHA_BLEND
        mov x0, x19
        mov x1, x24
        adr x2, v_blend
        bl mat_tok_eq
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
        bl mat_tok_eq
        cbnz x0, .parse_bool
        mov w25, MAT_FLAG_UNLIT
        mov x0, x22
        mov x1, x23
        adr x2, k_unlit
        bl mat_tok_eq
        cbz x0, .k_tex
    .parse_bool:
        mov x0, x19
        mov x1, x24
        adr x2, v_true
        bl mat_tok_eq
        cbnz x0, .bool_true
        mov x0, x19
        mov x1, x24
        adr x2, v_false
        bl mat_tok_eq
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
        bl mat_tok_eq
        cbnz x0, .parse_tex
        mov x25, MaterialPbr.mr_tex
        mov w26, MAT_FLAG_HAS_MR_TEX
        mov x0, x22
        mov x1, x23
        adr x2, k_mr_tex
        bl mat_tok_eq
        cbnz x0, .parse_tex
        mov x25, MaterialPbr.normal_tex
        mov w26, MAT_FLAG_HAS_NORMAL_TEX
        mov x0, x22
        mov x1, x23
        adr x2, k_normal_tex
        bl mat_tok_eq
        cbz x0, .fail                   // reject unknown key!
    .parse_tex:
        mov x0, x19
        mov x1, x24
        adr x2, v_none
        bl mat_tok_eq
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
        bl mat_parse_u32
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
        bl mat_validate
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// mat_shade_lit(x0=MaterialPbr*, x1=nrm3*, x2=view3*, x3=light3*, x4=vcol4_or_null, x5=out_rgba4*)
// Evaluates GGX microfacet NDF + Schlick Fresnel + metallic-roughness diffuse/specular + ambient + emissive.
// Convention: nrm3 = outward surface normal, view3 = surface-to-eye, light3 = surface-to-light.
// All vectors defensively normalized; roughness clamped to [0.04, 1.0]; double-sided flips backfacing N.
// Output clamped to [0, 1] linear RGBA. Zero powf/expf calls!
mat_shade_lit:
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
end
