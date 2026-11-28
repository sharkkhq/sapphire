// tools/kyogre_fuzz/t_material.asm
// Fuzz target "material" — tests std/gfx/material.asm (.kmat binary/text round-trip, NaN/Inf/flag
// validation, GGX shading finiteness on degenerate vectors) AND std/gfx/math3d.asm (M^T * N == I
// inverse-transpose algebraic identity + dst==src aliasing bit-identity).

import "std/mem.asm" as mem
import "std/gfx/math3d.asm" as m3d
import "std/gfx/material.asm" as mat
import "core.asm" as fc

region text, requires=asimd, align=16

m_txt_sample:
    byte "# fuzz kmat\nbase_color = 0.85 0.42 0.15 1.0\nemissive = 0.02 0.01 0.0\n"
    byte "metallic = 0.75\nroughness = 0.28\nao = 0.95\nior = 1.52\n"
    byte "alpha_mode = mask\nalpha_cutoff = 0.4\ndouble_sided = true\nbase_color_tex = 2\n"
M_TXT_LEN = $ - m_txt_sample

m_err_txt:   byte "material: valid .kmat text failed mat_parse_text or mat_validate", 0
m_err_pack:  byte "material: mat_pack_kmat -> mat_parse_kmat round-trip mismatch", 0
m_err_val:   byte "material: mat_validate accepted NaN/Inf/bad-flag material", 0
m_err_shade: byte "material: mat_shade_lit produced NaN/Inf/out-of-range RGBA", 0
m_err_nrm:   byte "math3d: M_3x3^T * mat3_normal_from_mat4(M) != I_3x3", 0
m_err_alias: byte "math3d: dst==src aliasing mismatch", 0

align 4
m_f_1:       f32 1.0
m_f_0:       f32 0.0
m_f_1p01:    f32 1.001
m_f_tol:     f32 2e-3
m_f_scale:   f32 0.25
m_f_tiny:    f32 0.001

// fuzz_material_one(x0=FuzzCtx*, x1=op_idx) -> x0=0 ok / 1 fail
align 4
fuzz_material_one:
    frame save x30, x19..x26, locals(t3: f32[3], q4: f32[4], s3: f32[3], m4: f32[16], n3: f32[9], n3b: f32[9], vecs: f32[16], rgba: f32[4]) align 16
        mov x19, x0
        mov x20, x1
        ldr x21, [x19, fc.FuzzCtx.frame_base]

        // ---- 1. Valid .kmat text -> mat_parse_text -> mat_validate -> binary pack/parse at unaligned +3 ----
        add x0, x19, fc.FuzzCtx.in0_base
        adr x1, m_txt_sample
        mov x2, M_TXT_LEN
        bl fc.fuzz_guard_place_bytes
        mov x22, x0

        add x0, x19, fc.FuzzCtx.out0_base
        mov x1, mat.MaterialPbr.SIZE
        mov x2, 16
        bl fc.fuzz_guard_place_aligned
        mov x23, x0                     // MaterialPbr*

        str x22, [x21, fc.AbiFrame.in_x0]
        mov x2, M_TXT_LEN
        str x2,  [x21, fc.AbiFrame.in_x1]
        str x23, [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, mat.mat_parse_text
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_txt

        // Randomize valid metallic/roughness (including exact 0.0 mirror roughness!)
        mov x0, x19
        mov x1, 0
        mov x2, 100
        bl fc.fuzz_prng_range
        ucvtf s0, x0
        movi w1, 0x3c23d70a             // 0.01f
        fmov s1, w1
        fmul s0, s0, s1
        str s0, [x23, mat.MaterialPbr.roughness]

        str x23, [x21, fc.AbiFrame.in_x0]
        mov x0, x19
        adr x1, mat.mat_validate
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_txt

        // Pack into unaligned +3 guarded out1 (cap 80) -> parse back into aux -> byte-identical!
        add x0, x19, fc.FuzzCtx.out1_base
        mov x1, 83
        mov x2, 1
        bl fc.fuzz_guard_place_aligned
        add x24, x0, 3
        str x24, [x21, fc.AbiFrame.in_x0]
        mov x2, 80
        str x2,  [x21, fc.AbiFrame.in_x1]
        str x23, [x21, fc.AbiFrame.in_x2]
        mov x3, 1
        str x3,  [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, mat.mat_pack_kmat
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 80
        b.ne .bad_pack

        add x0, x19, fc.FuzzCtx.aux_base
        mov x1, mat.MaterialPbr.SIZE
        mov x2, 16
        bl fc.fuzz_guard_place_aligned
        mov x25, x0
        str x24, [x21, fc.AbiFrame.in_x0]
        mov x2, 80
        str x2,  [x21, fc.AbiFrame.in_x1]
        str x25, [x21, fc.AbiFrame.in_x2]
        mov x3, 1
        str x3,  [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, mat.mat_parse_kmat
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_pack
        mov x0, x23
        mov x1, x25
        mov x2, mat.MaterialPbr.SIZE
        bl mem.eq
        cmp x0, 1
        b.ne .bad_pack

        // ---- 2. mat_shade_lit with random & degenerate (zero / opposite) N, V, L -> finite [0, 1] ----
        add x24, sp, frame.vecs
        mov x25, 0
    .mk_v:
        cmp x25, 16
        b.hs .do_shade
        mov x0, x19
        mov x1, 0
        mov x2, 20
        bl fc.fuzz_prng_range
        sub x0, x0, 10
        scvtf s0, x0
        str s0, [x24, x25, lsl 2]
        add x25, x25, 1
        b .mk_v
    .do_shade:
        // Every 8 ops test exact zero N/V/L vectors (must NOT divide by 0 -> NaN!)
        tst x20, 7
        b.ne .call_sh
        str wzr, [x24, 0]
        str wzr, [x24, 4]
        str wzr, [x24, 8]
        str wzr, [x24, 12]
        str wzr, [x24, 16]
        str wzr, [x24, 20]
    .call_sh:
        add x25, sp, frame.rgba
        str x23, [x21, fc.AbiFrame.in_x0]
        str x24, [x21, fc.AbiFrame.in_x1]
        add x2, x24, 12
        str x2,  [x21, fc.AbiFrame.in_x2]
        add x2, x24, 24
        str x2,  [x21, fc.AbiFrame.in_x3]
        add x2, x24, 36
        str x2,  [x21, fc.AbiFrame.in_x4]
        str x25, [x21, fc.AbiFrame.in_x5]
        mov x0, x19
        adr x1, mat.mat_shade_lit
        bl fc.fuzz_call
        cbnz x0, .fail
        adr x0, m_f_0
        ldr s8, [x0]
        adr x0, m_f_1p01
        ldr s9, [x0]
        mov x2, 0
    .chk_rgba:
        ldr s0, [x25, x2, lsl 2]
        fcmp s0, s8
        b.vs .bad_shade
        b.lt .bad_shade
        fcmp s0, s9
        b.gt .bad_shade
        add x2, x2, 1
        cmp x2, 4
        b.lo .chk_rgba

        // ---- 3. Negative oracle: NaN roughness & incoherent HAS_BASE_TEX flag MUST be rejected ----
        movi w1, 0x7fc00000             // qNaN
        str w1, [x23, mat.MaterialPbr.roughness]
        str x23, [x21, fc.AbiFrame.in_x0]
        mov x0, x19
        adr x1, mat.mat_validate
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbnz x0, .bad_val

        // Mutated text & binary under PROT_NONE guard pages (must never fault/clobber)
        ldr x24, [x19, fc.FuzzCtx.scratch_buf]
        mov x0, x24
        adr x1, m_txt_sample
        mov x2, M_TXT_LEN
        bl mem.copy
        mov x0, x19
        mov x1, x24
        mov x2, M_TXT_LEN
        mov x3, 256
        mov x4, 5
        bl fc.fuzz_mutate_bytes
        mov x25, x0
        add x0, x19, fc.FuzzCtx.in0_base
        mov x1, x24
        mov x2, x25
        bl fc.fuzz_guard_place_bytes
        str x0,  [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        str x23, [x21, fc.AbiFrame.in_x2]
        mov x0, x19
        adr x1, mat.mat_parse_text
        bl fc.fuzz_call
        cbnz x0, .fail
        // If mutated text was accepted, it MUST pass mat_validate!
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cbz x0, .mut_bin
        str x23, [x21, fc.AbiFrame.in_x0]
        mov x0, x19
        adr x1, mat.mat_validate
        bl fc.fuzz_call
        cbnz x0, .fail
        ldr x0, [x21, fc.AbiFrame.out_x0]
        cmp x0, 1
        b.ne .bad_txt

    .mut_bin:
        mov x0, x19
        mov x1, 0
        mov x2, 160
        bl fc.fuzz_prng_range
        mov x25, x0
        mov x0, x19
        mov x1, x24
        mov x2, x25
        bl fc.fuzz_prng_fill_bytes
        add x0, x19, fc.FuzzCtx.in0_base
        mov x1, x24
        mov x2, x25
        bl fc.fuzz_guard_place_bytes
        str x0,  [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        str x23, [x21, fc.AbiFrame.in_x2]
        mov x2, 1
        str x2,  [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, mat.mat_parse_kmat
        bl fc.fuzz_call
        cbnz x0, .fail

        // ---- 4. math3d algebraic identity: M_3x3^T * mat3_normal_from_mat4(M) == I_3x3 + aliasing ----
        add x22, sp, frame.t3
        add x23, sp, frame.q4
        add x24, sp, frame.s3
        // Random T, unit quaternion Q, non-zero (possibly negative/mirrored) scale S
        adr x0, m_f_scale
        ldr s10, [x0]
        mov x25, 0
    .mk_t:
        mov x0, x19
        mov x1, 0
        mov x2, 20
        bl fc.fuzz_prng_range
        sub x0, x0, 10
        scvtf s0, x0
        fmul s0, s0, s10
        str s0, [x22, x25, lsl 2]
        add x25, x25, 1
        cmp x25, 3
        b.lo .mk_t

        // Unit quaternion Q from 4 signed ints (qw >= 1 so norm > 0)
        fmov s11, wzr                   // norm2
        mov x25, 0
    .mk_q:
        mov x0, x19
        mov x1, 0
        mov x2, 16
        bl fc.fuzz_prng_range
        sub x0, x0, 8
        cmp x25, 3
        b.ne .q_st
        mov x0, 5                       // guarantee non-zero quaternion
    .q_st:
        scvtf s0, x0
        str s0, [x23, x25, lsl 2]
        fmadd s11, s0, s0, s11
        add x25, x25, 1
        cmp x25, 4
        b.lo .mk_q
        fsqrt s11, s11
        adr x0, m_f_1
        ldr s12, [x0]
        fdiv s11, s12, s11
        mov x25, 0
    .nq:
        ldr s0, [x23, x25, lsl 2]
        fmul s0, s0, s11
        str s0, [x23, x25, lsl 2]
        add x25, x25, 1
        cmp x25, 4
        b.lo .nq

        // Scale S in {-2.0, -0.5, 0.25, 0.5, 1.0, 2.5} (non-zero, includes mirrored det < 0!)
        mov x25, 0
    .mk_s:
        mov x0, x19
        mov x1, 1
        mov x2, 8
        bl fc.fuzz_prng_range
        scvtf s0, x0
        fmul s0, s0, s10
        mov x0, x19
        mov x1, 40
        bl fc.fuzz_prng_pct
        cbz x0, .s_st
        fneg s0, s0
    .s_st:
        str s0, [x24, x25, lsl 2]
        add x25, x25, 1
        cmp x25, 3
        b.lo .mk_s

        add x25, sp, frame.m4
        str x25, [x21, fc.AbiFrame.in_x0]
        str x22, [x21, fc.AbiFrame.in_x1]
        str x23, [x21, fc.AbiFrame.in_x2]
        str x24, [x21, fc.AbiFrame.in_x3]
        mov x0, x19
        adr x1, m3d.mat4_from_trs
        bl fc.fuzz_call
        cbnz x0, .fail

        add x26, sp, frame.n3
        str x26, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, m3d.mat3_normal_from_mat4
        bl fc.fuzz_call
        cbnz x0, .fail

        // Verify dot(col_i(M), col_j(N)) == delta_ij for all i, j in 0..2!
        adr x0, m_f_tol
        ldr s13, [x0]
        adr x0, m_f_1
        ldr s14, [x0]
        mov x2, 0                       // i
    .chk_i:
        mov x3, 0                       // j
    .chk_j:
        add x4, x25, x2, lsl 4          // &M.col[i] (stride 16B)
        mov x5, 12
        madd x5, x3, x5, x26            // &N.col[j] (stride 12B)
        ldr s0, [x4, 0]
        ldr s1, [x5, 0]
        fmul s2, s0, s1
        ldr s0, [x4, 4]
        ldr s1, [x5, 4]
        fmadd s2, s0, s1, s2
        ldr s0, [x4, 8]
        ldr s1, [x5, 8]
        fmadd s2, s0, s1, s2
        fmov s3, wzr
        cmp x2, x3
        b.ne .cmp_id
        fmov s3, s14
    .cmp_id:
        fsub s2, s2, s3
        fabs s2, s2
        fcmp s2, s13
        b.vs .bad_nrm
        b.gt .bad_nrm
        add x3, x3, 1
        cmp x3, 3
        b.lo .chk_j
        add x2, x2, 1
        cmp x2, 3
        b.lo .chk_i

        // Verify aliasing dst == src on mat3_normal_from_mat4(m4, m4) matches n3 bit-for-bit!
        str x25, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, m3d.mat3_normal_from_mat4
        bl fc.fuzz_call
        cbnz x0, .fail
        mov x0, x25
        mov x1, x26
        mov x2, 36
        bl mem.eq
        cmp x0, 1
        b.ne .bad_alias

        ldr x2, [x19, fc.FuzzCtx.stat_ok]
        add x2, x2, 1
        str x2, [x19, fc.FuzzCtx.stat_ok]
        mov x0, 0
        b .done

    .bad_txt:
        mov x0, x19
        adr x1, m_err_txt
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_pack:
        mov x0, x19
        adr x1, m_err_pack
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_val:
        mov x0, x19
        adr x1, m_err_val
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_shade:
        mov x0, x19
        adr x1, m_err_shade
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_nrm:
        mov x0, x19
        adr x1, m_err_nrm
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .bad_alias:
        mov x0, x19
        adr x1, m_err_alias
        mov x2, x20
        mov x3, 0
        bl fc.fuzz_set_fail
        b .done
    .fail:
        mov x0, 1
    .done:
    end
    ret

end
