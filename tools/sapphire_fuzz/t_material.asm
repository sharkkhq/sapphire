// tools/sapphire_fuzz/t_material.asm
// Fuzz target "material" — tests std/scene/material.hydro (.kmat binary/text round-trip, NaN/Inf/flag
// validation, GGX shading finiteness on degenerate vectors) AND (on AArch64) std/math/math3d.hydro
// (M^T * N == I inverse-transpose algebraic identity + dst==src aliasing bit-identity).

import "std/mem.hydro" as mem
if_arch aarch64
    import "std/math/math3d.hydro" as m3d
end
import "std/scene/material.hydro" as mat
import "core.asm" as fc

if_arch x86
    bits 64
end

region text, align=16

txt_sample:
    byte "# fuzz kmat\nbase_color = 0.85 0.42 0.15 1.0\nemissive = 0.02 0.01 0.0\n"
    byte "metallic = 0.75\nroughness = 0.28\nao = 0.95\nior = 1.52\n"
    byte "alpha_mode = mask\nalpha_cutoff = 0.4\ndouble_sided = true\nbase_color_tex = 2\n"
TXT_LEN = 199
assert $ - txt_sample == TXT_LEN

err_txt:   byte "material: valid .kmat text failed parse_text or validate", 0
err_pack:  byte "material: pack_kmat -> parse_kmat round-trip mismatch", 0
err_val:   byte "material: validate accepted NaN/Inf/bad-flag material", 0
err_shade: byte "material: shade_lit produced NaN/Inf/out-of-range RGBA", 0
err_nrm:   byte "math3d: M_3x3^T * mat3_normal_from_mat4(M) != I_3x3", 0
err_alias: byte "math3d: dst==src aliasing mismatch", 0

align 4
f_1:       f32 1.0
f_0:       f32 0.0
f_1p01:    f32 1.001
f_tol:     f32 2e-3
f_scale:   f32 0.25
f_0p01:    f32 0.01

// Small dual-arch scalar f32 helpers
if_arch aarch64
align 4
u64_to_f32_0p01:
    ucvtf s0, x0
    adr x1, f_0p01
    ldr s1, [x1]
    fmul s0, s0, s1
    fmov w0, s0
    ret

align 4
i64_to_f32:
    scvtf s0, x0
    fmov w0, s0
    ret

// check_rgba_range(x0=f32[4]*) -> x0=1 ok / 0 fail
align 4
check_rgba_range:
    adr x1, f_0
    ldr s8, [x1]
    adr x1, f_1p01
    ldr s9, [x1]
    mov x2, 0
.lp:
    ldr s0, [x0, x2, lsl 2]
    fcmp s0, s8
    b.vs .bad
    b.lt .bad
    fcmp s0, s9
    b.gt .bad
    add x2, x2, 1
    cmp x2, 4
    b.lo .lp
    mov x0, 1
    ret
.bad:
    mov x0, 0
    ret

elseif_arch x86_64
align 16
u64_to_f32_0p01:
    cvtsi2ss xmm0, rdi
    mulss xmm0, dword [rel f_0p01]
    movd eax, xmm0
    ret

align 16
i64_to_f32:
    cvtsi2ss xmm0, rdi
    movd eax, xmm0
    ret

align 16
check_rgba_range:
    movss xmm1, dword [rel f_0]
    movss xmm2, dword [rel f_1p01]
    xor ecx, ecx
.lp:
    movss xmm0, dword [rdi + rcx*4]
    ucomiss xmm0, xmm1
    jp .bad
    jb .bad
    ucomiss xmm0, xmm2
    ja .bad
    inc rcx
    cmp rcx, 4
    jb .lp
    mov eax, 1
    ret
.bad:
    xor eax, eax
    ret
end

if_arch aarch64
// math3d_check_one(x0=FuzzCtx*, x1=op_idx) -> x0=0 ok / 1 fail
align 4
math3d_check_one:
    frame save x30, x19..x26, locals(t3: f32[3], q4: f32[4], s3: f32[3], m4: f32[16], n3: f32[9]) align 16
        mov x19, x0
        mov x20, x1
        ldr x21, [x19, fc.FuzzCtx.frame_base]
        add x22, sp, frame.t3
        add x23, sp, frame.q4
        add x24, sp, frame.s3
        adr x0, f_scale
        ldr s10, [x0]
        mov x25, 0
    .mk_t:
        mov x0, x19
        mov x1, 0
        mov x2, 20
        bl fc.prng_range
        sub x0, x0, 10
        scvtf s0, x0
        fmul s0, s0, s10
        str s0, [x22, x25, lsl 2]
        add x25, x25, 1
        cmp x25, 3
        b.lo .mk_t

        fmov s11, wzr
        mov x25, 0
    .mk_q:
        mov x0, x19
        mov x1, 0
        mov x2, 16
        bl fc.prng_range
        sub x0, x0, 8
        cmp x25, 3
        b.ne .q_st
        mov x0, 5
    .q_st:
        scvtf s0, x0
        str s0, [x23, x25, lsl 2]
        fmadd s11, s0, s0, s11
        add x25, x25, 1
        cmp x25, 4
        b.lo .mk_q
        fsqrt s11, s11
        adr x0, f_1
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

        mov x25, 0
    .mk_s:
        mov x0, x19
        mov x1, 1
        mov x2, 8
        bl fc.prng_range
        scvtf s0, x0
        fmul s0, s0, s10
        mov x0, x19
        mov x1, 40
        bl fc.prng_pct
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
        bl fc.call_target
        cbnz x0, .fail

        add x26, sp, frame.n3
        str x26, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, m3d.mat3_normal_from_mat4
        bl fc.call_target
        cbnz x0, .fail

        adr x0, f_tol
        ldr s13, [x0]
        adr x0, f_1
        ldr s14, [x0]
        mov x2, 0
    .chk_i:
        mov x3, 0
    .chk_j:
        add x4, x25, x2, lsl 4
        mov x5, 12
        madd x5, x3, x5, x26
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

        str x25, [x21, fc.AbiFrame.in_x0]
        str x25, [x21, fc.AbiFrame.in_x1]
        mov x0, x19
        adr x1, m3d.mat3_normal_from_mat4
        bl fc.call_target
        cbnz x0, .fail
        mov x0, x25
        mov x1, x26
        mov x2, 36
        bl mem.eq
        cmp x0, 1
        b.ne .bad_alias
        mov x0, 0
        b .done
    .bad_nrm:
        mov x0, x19
        adr x1, err_nrm
        mov x2, x20
        mov x3, 0
        bl fc.set_fail
        b .done
    .bad_alias:
        mov x0, x19
        adr x1, err_alias
        mov x2, x20
        mov x3, 0
        bl fc.set_fail
        b .done
    .fail:
        mov x0, 1
    .done:
    end
    ret
elseif_arch x86_64
align 16
math3d_check_one:
    xor eax, eax
    ret
end

// run_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0 ok / 1 fail
align 4
run_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_fr @ abi.s2, s_mat @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vecs: f32[16], rgba: f32[4], f_p0: u64, f_p1: u64), align 16
            s_ctx = a0
            s_op = a1
            s_fr = mem64[s_ctx + fc.FuzzCtx.frame_base]

            while a0 == a0 do
                // ---- 1. Valid .kmat text -> parse_text -> validate -> binary pack/parse at unaligned +3 ----
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                addr.near @a1, txt_sample
                a2 = TXT_LEN
                invoke fc.guard_place_bytes
                s_tmp = r0

                a0 = s_ctx
                a0 += fc.FuzzCtx.out0_base
                a1 = mat.MaterialPbr.SIZE
                a2 = 16
                invoke fc.guard_place_aligned
                s_mat = r0              // MaterialPbr*

                mem64[s_fr + fc.AbiFrame.in_x0] = s_tmp
                t0 = TXT_LEN
                mem64[s_fr + fc.AbiFrame.in_x1] = t0
                mem64[s_fr + fc.AbiFrame.in_x2] = s_mat
                a0 = s_ctx
                addr.near @a1, mat.parse_text
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_txt
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end

                // Randomize valid roughness (including exact 0.0 mirror roughness!)
                a0 = s_ctx
                a1 = 0
                a2 = 100
                invoke fc.prng_range
                a0 := r0
                invoke u64_to_f32_0p01
                mem32[s_mat + mat.MaterialPbr.roughness] = r0:32

                mem64[s_fr + fc.AbiFrame.in_x0] = s_mat
                a0 = s_ctx
                addr.near @a1, mat.validate
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_txt
                    a2 = s_op
                    a3 = 1
                    invoke fc.set_fail
                    break
                end

                // Pack into unaligned +3 guarded out1 (cap 80) -> parse back into aux -> byte-identical!
                a0 = s_ctx
                a0 += fc.FuzzCtx.out1_base
                a1 = 83
                a2 = 1
                invoke fc.guard_place_aligned
                r0 += 3
                s_tmp = r0              // packed*
                mem64[s_fr + fc.AbiFrame.in_x0] = s_tmp
                t0 = 80
                mem64[s_fr + fc.AbiFrame.in_x1] = t0
                mem64[s_fr + fc.AbiFrame.in_x2] = s_mat
                t0 = 1
                mem64[s_fr + fc.AbiFrame.in_x3] = t0
                a0 = s_ctx
                addr.near @a1, mat.pack_kmat
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 80 then
                    a0 = s_ctx
                    addr.near @a1, err_pack
                    a2 = s_op
                    a3 = t0
                    invoke fc.set_fail
                    break
                end

                a0 = s_ctx
                a0 += fc.FuzzCtx.aux_base
                a1 = mat.MaterialPbr.SIZE
                a2 = 16
                invoke fc.guard_place_aligned
                mem64[stack + frame.f_p0] = r0
                mem64[s_fr + fc.AbiFrame.in_x0] = s_tmp
                t0 = 80
                mem64[s_fr + fc.AbiFrame.in_x1] = t0
                mem64[s_fr + fc.AbiFrame.in_x2] = r0
                t0 = 1
                mem64[s_fr + fc.AbiFrame.in_x3] = t0
                a0 = s_ctx
                addr.near @a1, mat.parse_kmat
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_pack
                    a2 = s_op
                    a3 = 1
                    invoke fc.set_fail
                    break
                end
                a0 = s_mat
                a1 = mem64[stack + frame.f_p0]
                a2 = mat.MaterialPbr.SIZE
                invoke mem.eq
                if r0 ~= 1 then
                    a0 = s_ctx
                    addr.near @a1, err_pack
                    a2 = s_op
                    a3 = 2
                    invoke fc.set_fail
                    break
                end

                // ---- 2. shade_lit with random & degenerate vectors -> finite [0, 1] ----
                s_tmp = 0
                while s_tmp <u 16 do
                    a0 = s_ctx
                    a1 = 0
                    a2 = 20
                    invoke fc.prng_range
                    r0 -= 10
                    a0 := r0
                    invoke i64_to_f32
                    addr_stack @t0, frame.vecs
                    mem32[t0 + s_tmp * 4] = r0:32
                    s_tmp += 1
                end
                t0 = s_op
                t0 &= 7
                if t0 == 0 then
                    addr_stack @t0, frame.vecs
                    t1 = 0
                    mem32[t0 + 0] = t1:32
                    mem32[t0 + 4] = t1:32
                    mem32[t0 + 8] = t1:32
                    mem32[t0 + 12] = t1:32
                    mem32[t0 + 16] = t1:32
                    mem32[t0 + 20] = t1:32
                end
                addr_stack @t0, frame.vecs
                addr_stack @t1, frame.rgba
                mem64[s_fr + fc.AbiFrame.in_x0] = s_mat
                mem64[s_fr + fc.AbiFrame.in_x1] = t0
                t0 += 12
                mem64[s_fr + fc.AbiFrame.in_x2] = t0
                t0 += 12
                mem64[s_fr + fc.AbiFrame.in_x3] = t0
                t0 += 12
                mem64[s_fr + fc.AbiFrame.in_x4] = t0
                mem64[s_fr + fc.AbiFrame.in_x5] = t1
                a0 = s_ctx
                addr.near @a1, mat.shade_lit
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                addr_stack @a0, frame.rgba
                invoke check_rgba_range
                if r0 == 0 then
                    a0 = s_ctx
                    addr.near @a1, err_shade
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end

                // ---- 3. Negative oracle: NaN roughness MUST be rejected ----
                movi @t0, 0x7fc00000
                mem32[s_mat + mat.MaterialPbr.roughness] = t0:32
                mem64[s_fr + fc.AbiFrame.in_x0] = s_mat
                a0 = s_ctx
                addr.near @a1, mat.validate
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, err_val
                    a2 = s_op
                    a3 = 0
                    invoke fc.set_fail
                    break
                end

                // Mutated text & binary under PROT_NONE guard pages
                s_tmp = mem64[s_ctx + fc.FuzzCtx.scratch_buf]
                a0 = s_tmp
                addr.near @a1, txt_sample
                a2 = TXT_LEN
                invoke mem.copy
                a0 = s_ctx
                a1 = s_tmp
                a2 = TXT_LEN
                a3 = 256
                a4 = 5
                invoke fc.mutate_bytes
                mem64[stack + frame.f_p0] = r0
                a2 = r0
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                a1 = s_tmp
                invoke fc.guard_place_bytes
                mem64[s_fr + fc.AbiFrame.in_x0] = r0
                t0 = mem64[stack + frame.f_p0]
                mem64[s_fr + fc.AbiFrame.in_x1] = t0
                mem64[s_fr + fc.AbiFrame.in_x2] = s_mat
                a0 = s_ctx
                addr.near @a1, mat.parse_text
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end
                t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                if t0 ~= 0 then
                    mem64[s_fr + fc.AbiFrame.in_x0] = s_mat
                    a0 = s_ctx
                    addr.near @a1, mat.validate
                    invoke fc.call_target
                    if r0 ~= 0 then
                        break
                    end
                    t0 = mem64[s_fr + fc.AbiFrame.out_x0]
                    if t0 ~= 1 then
                        a0 = s_ctx
                        addr.near @a1, err_txt
                        a2 = s_op
                        a3 = 2
                        invoke fc.set_fail
                        break
                    end
                end

                a0 = s_ctx
                a1 = 0
                a2 = 160
                invoke fc.prng_range
                mem64[stack + frame.f_p0] = r0
                a2 = r0
                a0 = s_ctx
                a1 = s_tmp
                invoke fc.prng_fill_bytes
                a0 = s_ctx
                a0 += fc.FuzzCtx.in0_base
                a1 = s_tmp
                a2 = mem64[stack + frame.f_p0]
                invoke fc.guard_place_bytes
                mem64[s_fr + fc.AbiFrame.in_x0] = r0
                t0 = mem64[stack + frame.f_p0]
                mem64[s_fr + fc.AbiFrame.in_x1] = t0
                mem64[s_fr + fc.AbiFrame.in_x2] = s_mat
                t0 = 1
                mem64[s_fr + fc.AbiFrame.in_x3] = t0
                a0 = s_ctx
                addr.near @a1, mat.parse_kmat
                invoke fc.call_target
                if r0 ~= 0 then
                    break
                end

                // ---- 4. math3d identity & aliasing check (AArch64; no-op on x86-64) ----
                a0 = s_ctx
                a1 = s_op
                invoke math3d_check_one
                if r0 ~= 0 then
                    break
                end

                t0 = mem64[s_ctx + fc.FuzzCtx.stat_ok]
                t0 += 1
                mem64[s_ctx + fc.FuzzCtx.stat_ok] = t0
                r0 = 0
                break
            end
        end
        ret
    end

end
