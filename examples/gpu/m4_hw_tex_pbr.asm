// examples/gpu/m4_hw_tex_pbr.asm — Phase 4 Live Apple M4 Hardware Texturing + Fragment PBR Proof (Zero-C Mach-O!)
// Uses the VERBATIM IDENTICAL portable `shader vertex tex_pbr_vs` + `shader fragment tex_pbr_fs`,
// 4x4 column-major MVP, PBR lighting uniforms, 64x64 warm/cool checkerboard albedo, and 36-vertex cube
// as Qualcomm Adreno X1-85 & AMD RDNA 2 — lowered via `emit ... as apple_msl` on Apple M4 10-core GPU!
//
// Build & run (ZERO C compiler, ZERO linker, ZERO libc):
//   ./kyogre build --target darwin_a64 --gpu apple_msl examples/gpu/m4_hw_tex_pbr.asm -o m4_tex_pbr
//   codesign -s - -f m4_tex_pbr && chmod +x m4_tex_pbr && ./m4_tex_pbr [out.ppm]

org 0x100000000

import "std/abi/darwin.asm" as dsys
import "std/macho64_exe.asm" as mo_exe
import "std/gpu/apple/metal_rt.asm" as mtl
import "std/gpu/apple/metal_gfx.asm" as gfx

IMG_W      = 256
IMG_H      = 256
IMG_PIXELS = IMG_W * IMG_H
TEX_W      = 64
TEX_H      = 64
BG_RGBA    = 0xff1e1410

// ============================================================================
// Portable Vertex & Textured Fragment PBR Shaders (verbatim identical to Adreno X1-85 & AMD RDNA 2!)
// ============================================================================
shader vertex tex_pbr_vs
    uniform m00 @ 0
    uniform m10 @ 1
    uniform m20 @ 2
    uniform m30 @ 3
    uniform m01 @ 4
    uniform m11 @ 5
    uniform m21 @ 6
    uniform m31 @ 7
    uniform m02 @ 8
    uniform m12 @ 9
    uniform m22 @ 10
    uniform m32 @ 11
    uniform m03 @ 12
    uniform m13 @ 13
    uniform m23 @ 14
    uniform m33 @ 15

    v8  = in_col.x
    v9  = in_col.y
    v10 = in_col.z
    v12 = in_col.w
    v11 = in_pos.w
    v13 = 0.0
    v14 = 0.0
    v15 = 1.0

    v0  = in_pos.x
    v1  = in_pos.y
    v2  = in_pos.z

    v20 = m03
    v21 = m00
    v4  = fma(v21, v0, v20)
    v21 = m01
    v4  = fma(v21, v1, v4)
    v21 = m02
    v4  = fma(v21, v2, v4)

    v20 = m13
    v21 = m10
    v5  = fma(v21, v0, v20)
    v21 = m11
    v5  = fma(v21, v1, v5)
    v21 = m12
    v5  = fma(v21, v2, v5)

    v20 = m23
    v21 = m20
    v6  = fma(v21, v0, v20)
    v21 = m21
    v6  = fma(v21, v1, v6)
    v21 = m22
    v6  = fma(v21, v2, v6)

    v20 = m33
    v21 = m30
    v7  = fma(v21, v0, v20)
    v21 = m31
    v7  = fma(v21, v1, v7)
    v21 = m32
    v7  = fma(v21, v2, v7)
    end_shader
end

shader fragment tex_pbr_fs
    uniform u_lx   @ 0
    uniform u_ly   @ 1
    uniform u_lz   @ 2
    uniform u_hx   @ 3
    uniform u_hy   @ 4
    uniform u_hz   @ 5
    uniform u_amb  @ 6
    uniform u_spec @ 7
    texture albedo @ 0

    v4  = bary(0)
    v5  = bary(1)
    v6  = bary(2)
    v7  = bary(3)
    v8  = bary_last(4)

    (v16, v17, v18, v19) = sample2d(albedo, v7, v8)

    v9  = fmul(v4, v4)
    v9  = fma(v5, v5, v9)
    v9  = fma(v6, v6, v9)
    v10 = 0.0001
    v9  = fadd(v9, v10)
    v9  = frsq(v9)
    v4  = fmul(v4, v9)
    v5  = fmul(v5, v9)
    v6  = fmul(v6, v9)

    v10 = u_lx
    v11 = fmul(v4, v10)
    v10 = u_ly
    v11 = fma(v5, v10, v11)
    v10 = u_lz
    v11 = fma(v6, v10, v11)
    v12 = 0.0
    v11 = fmax(v11, v12)

    v10 = u_hx
    v13 = fmul(v4, v10)
    v10 = u_hy
    v13 = fma(v5, v10, v13)
    v10 = u_hz
    v13 = fma(v6, v10, v13)
    v13 = fmax(v13, v12)
    v13 = fmul(v13, v13)
    v13 = fmul(v13, v13)
    v13 = fmul(v13, v13)
    v13 = fmul(v13, v13)
    v10 = u_spec
    v13 = fmul(v13, v10)
    if f32 v11 <= v12 then
        v13 = 0.0
    end

    v10 = 0.90
    v14 = u_amb
    v14 = fma(v11, v10, v14)
    v15 = 1.0
    v0  = fma(v16, v14, v13)
    v0  = fmin(v0, v15)
    v1  = fma(v17, v14, v13)
    v1  = fmin(v1, v15)
    v2  = fma(v18, v14, v13)
    v2  = fmin(v2, v15)
    v3  = 1.0
    end_shader
end

// ============================================================================
// Mach-O 64-bit Header via std/macho64_exe.asm
// ============================================================================
mach_hdr:
    emit mo_exe.hdr_metal(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, uuid1=0x72627034)

align 4
_start:
    frame save x19..x27, x29, x30, locals(ctx: u8[32], col_tex: u8[24], dep_tex: u8[24], alb_tex: u8[24], vb: u8[24], vs_u: u8[24], fs_u: u8[24], pipe: u8[40], draw: u8[88]), align 16
        mov x25, x0                     // argc
        mov x26, x1                     // argv

        // 1. Allocate 512 KiB RW scratch buffer via Darwin mmap:
        //    +0x00000: 256 KiB RGBA8 readback
        //    +0x40000: 192 KiB RGB24 PPM
        //    +0x70000: 16 KiB 64x64 RGBA8 procedural checkerboard albedo
        mov x0, 0
        mov x1, 0x80000
        mov x2, dsys.PROT_READ | dsys.PROT_WRITE
        mov x3, dsys.MAP_PRIV_ANON
        mov x4, -1
        mov x5, 0
        mov x16, dsys.SYS_MMAP
        svc 0x80
        b.cs .fail
        mov x19, x0

        // Generate 64x64 warm/cool 8x8 checkerboard texture at x19 + 0x70000
        add x20, x19, 0x70000
        movz w21, 0x78f0
        movk w21, 0xff28, lsl 16        // warm orange RGBA8 (R=240, G=120, B=40, A=255)
        movz w22, 0xa828
        movk w22, 0xfff0, lsl 16        // cool cyan RGBA8   (R=40,  G=168, B=240, A=255)
        mov x23, 0                      // y = 0..63
    .tex_y:
        mov x24, 0                      // x = 0..63
    .tex_x:
        lsr x9, x23, 3
        lsr x10, x24, 3
        eor x9, x9, x10
        tst x9, 1
        csel w11, w21, w22, eq
        lsl x12, x23, 6
        add x12, x12, x24
        str w11, [x20, x12, lsl 2]
        add x24, x24, 1
        cmp x24, TEX_W
        b.lt .tex_x
        add x23, x23, 1
        cmp x23, TEX_H
        b.lt .tex_y

        // 2. Init Metal device + queue on Apple M4
        add x0, sp, frame.ctx
        adrp x1, got_metal_procs
        bl mtl.metal_init
        cbnz x0, .fail

        // 3. Allocate 256x256 color/depth targets and 64x64 albedo texture
        add x0, sp, frame.ctx
        add x1, sp, frame.col_tex
        mov x2, IMG_W
        mov x3, IMG_H
        mov x4, gfx.MTL_PF_RGBA8_UNORM
        mov x5, gfx.MTL_USAGE_READ_RT
        bl gfx.metal_tex_alloc
        cbnz x0, .fail

        add x0, sp, frame.ctx
        add x1, sp, frame.dep_tex
        mov x2, IMG_W
        mov x3, IMG_H
        mov x4, gfx.MTL_PF_DEPTH32_FLOAT
        mov x5, gfx.MTL_USAGE_RENDER_TGT
        bl gfx.metal_tex_alloc
        cbnz x0, .fail

        add x0, sp, frame.ctx
        add x1, sp, frame.alb_tex
        mov x2, TEX_W
        mov x3, TEX_H
        mov x4, gfx.MTL_PF_RGBA8_UNORM
        mov x5, gfx.MTL_USAGE_SHADER_READ
        bl gfx.metal_tex_alloc
        cbnz x0, .fail

        add x0, sp, frame.ctx
        add x1, sp, frame.alb_tex
        add x2, x19, 0x70000
        mov x3, TEX_W * 4
        bl gfx.metal_tex_upload

        // 4. Allocate & populate VB (36*32=1152B), VS uniforms (64B), FS uniforms (64B)
        add x0, sp, frame.ctx
        add x1, sp, frame.vb
        mov x2, 1152
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        add x0, sp, frame.ctx
        add x1, sp, frame.vs_u
        mov x2, 64
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        add x0, sp, frame.ctx
        add x1, sp, frame.fs_u
        mov x2, 64
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        ldr x20, [sp, frame.vb + mtl.MetalBuf.cpu_ptr]
        adr x21, cube_vbo
        mov x22, 72                     // 72 * 16B = 1152B
    .cpy_vb:
        ldp x12, x13, [x21], 16
        stp x12, x13, [x20], 16
        subs x22, x22, 1
        b.ne .cpy_vb

        ldr x20, [sp, frame.vs_u + mtl.MetalBuf.cpu_ptr]
        adr x21, cube_mvp_cm
        mov x22, 4
    .cpy_vu:
        ldp x12, x13, [x21], 16
        stp x12, x13, [x20], 16
        subs x22, x22, 1
        b.ne .cpy_vu

        ldr x20, [sp, frame.fs_u + mtl.MetalBuf.cpu_ptr]
        adr x21, pbr_unifs
        ldp x12, x13, [x21, 0]
        stp x12, x13, [x20, 0]
        ldp x12, x13, [x21, 16]
        stp x12, x13, [x20, 16]

        // 5. Compile & draw PBR textured cube on Apple M4 10-core GPU
        add x0, sp, frame.ctx
        add x1, sp, frame.pipe
        adr x2, vs_msl
        adr x3, fs_msl
        mov x4, gfx.MTL_PF_RGBA8_UNORM
        mov x5, gfx.MTL_PF_DEPTH32_FLOAT
        bl gfx.metal_gfx_pipe_create
        cbnz x0, .fail

        add x9, sp, frame.col_tex
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.color_tex]
        add x9, sp, frame.dep_tex
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.depth_tex]
        add x9, sp, frame.vb
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.vb]
        add x9, sp, frame.vs_u
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.vs_unif]
        add x9, sp, frame.fs_u
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.fs_unif]
        add x9, sp, frame.alb_tex
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.tex0]
        mov w9, 8
        str w9, [sp, frame.draw + gfx.MetalDrawDesc.vb_stride_u32]
        mov w9, 36
        str w9, [sp, frame.draw + gfx.MetalDrawDesc.vcount]

        adr x9, clear_slate
        ldp d0, d1, [x9, 0]
        ldp d2, d3, [x9, 16]
        str d0, [sp, frame.draw + gfx.MetalDrawDesc.clear_r]
        str d1, [sp, frame.draw + gfx.MetalDrawDesc.clear_g]
        str d2, [sp, frame.draw + gfx.MetalDrawDesc.clear_b]
        str d3, [sp, frame.draw + gfx.MetalDrawDesc.clear_a]

        add x0, sp, frame.ctx
        add x1, sp, frame.pipe
        add x2, sp, frame.draw
        bl gfx.metal_gfx_draw_sync
        cbnz x0, .fail

        // 6. Readback 256x256 RGBA8 and verify BOTH warm (R > B+20) AND cool (B > R+20) PBR lit tiles!
        add x0, sp, frame.ctx
        add x1, sp, frame.col_tex
        mov x2, x19
        mov x3, IMG_W * 4
        bl gfx.metal_tex_readback

        movz w20, 0x1410
        movk w20, 0xff1e, lsl 16
        mov x21, 0                      // warm_px
        mov x22, 0                      // cool_px
        mov x23, 0                      // idx
        mov x24, IMG_PIXELS
    .chk_lp:
        ldr w9, [x19, x23, lsl 2]
        cmp w9, w20
        b.eq .chk_nx
        and w10, w9, 0xff               // R
        ubfx w11, w9, 16, 8             // B
        add w12, w11, 20
        cmp w10, w12
        b.le .chk_cool
        add x21, x21, 1
        b .chk_nx
    .chk_cool:
        add w12, w10, 20
        cmp w11, w12
        b.le .chk_nx
        add x22, x22, 1
    .chk_nx:
        add x23, x23, 1
        cmp x23, x24
        b.lt .chk_lp

        mov x9, 3000
        cmp x21, x9
        b.lt .fail
        cmp x22, x9
        b.lt .fail

        // Optional PPM dump if argv[1] given
        cmp x25, 2
        b.lt .ok
        ldr x1, [x26, 8]
        mov x0, dsys.AT_FDCWD
        mov x2, dsys.O_WRCREAT
        mov x3, 0x1a4
        mov x16, dsys.SYS_OPENAT
        svc 0x80
        b.cs .fail
        mov x20, x0
        mov x0, x20
        adr x1, s_ppm_hdr
        mov x2, s_ppm_hdr_end - s_ppm_hdr
        mov x16, dsys.SYS_WRITE
        svc 0x80
        add x21, x19, 0x40000
        mov x22, 0
        mov x23, IMG_PIXELS
        mov x24, 0
    .rgb_lp:
        ldr w9, [x19, x22, lsl 2]
        strb w9, [x21, x24]
        lsr w9, w9, 8
        add x10, x24, 1
        strb w9, [x21, x10]
        lsr w9, w9, 8
        add x10, x24, 2
        strb w9, [x21, x10]
        add x24, x24, 3
        add x22, x22, 1
        cmp x22, x23
        b.lt .rgb_lp
        mov x0, x20
        mov x1, x21
        mov x2, IMG_PIXELS * 3
        mov x16, dsys.SYS_WRITE
        svc 0x80
        mov x0, x20
        mov x16, dsys.SYS_CLOSE
        svc 0x80

    .ok:
        mov x0, 1
        adr x1, s_pass
        mov x2, s_pass_end - s_pass
        mov x16, dsys.SYS_WRITE
        svc 0x80
        mov x0, 0
        mov x16, dsys.SYS_EXIT
        svc 0x80

    .fail:
        mov x0, 2
        adr x1, s_fail
        mov x2, s_fail_end - s_fail
        mov x16, dsys.SYS_WRITE
        svc 0x80
        mov x0, 1
        mov x16, dsys.SYS_EXIT
        svc 0x80
    end
    ret

align 16
clear_slate:
    f64 0.06274509803921569, 0.0784313725490196, 0.11764705882352941, 1.0

align 16
cube_mvp_cm:
    f32  1.9531398,  0.5771752,  0.5966317,  0.5369685
    f32  0.0000000,  2.2054938, -0.4519296, -0.4067366
    f32  1.4190391, -0.7944135, -0.8211931, -0.7390738
    f32  0.0000000,  0.0000000,  3.5555556,  4.2000000

align 16
pbr_unifs:
    f32  0.35, 0.72, 0.60, 0.12, 0.62, 0.78, 0.20, 0.55

align 16
cube_vbo:
    // Front (+Z)
    f32 -1.0, -1.0,  1.0, 0.0,   0.0,  0.0,  1.0, 1.0
    f32  1.0, -1.0,  1.0, 1.0,   0.0,  0.0,  1.0, 1.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  0.0,  1.0, 0.0
    f32 -1.0, -1.0,  1.0, 0.0,   0.0,  0.0,  1.0, 1.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  0.0,  1.0, 0.0
    f32 -1.0,  1.0,  1.0, 0.0,   0.0,  0.0,  1.0, 0.0
    // Left (-X)
    f32 -1.0, -1.0, -1.0, 0.0,  -1.0,  0.0,  0.0, 1.0
    f32 -1.0, -1.0,  1.0, 1.0,  -1.0,  0.0,  0.0, 1.0
    f32 -1.0,  1.0,  1.0, 1.0,  -1.0,  0.0,  0.0, 0.0
    f32 -1.0, -1.0, -1.0, 0.0,  -1.0,  0.0,  0.0, 1.0
    f32 -1.0,  1.0,  1.0, 1.0,  -1.0,  0.0,  0.0, 0.0
    f32 -1.0,  1.0, -1.0, 0.0,  -1.0,  0.0,  0.0, 0.0
    // Top (+Y)
    f32 -1.0,  1.0, -1.0, 0.0,   0.0,  1.0,  0.0, 0.0
    f32 -1.0,  1.0,  1.0, 0.0,   0.0,  1.0,  0.0, 1.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  1.0,  0.0, 1.0
    f32 -1.0,  1.0, -1.0, 0.0,   0.0,  1.0,  0.0, 0.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  1.0,  0.0, 1.0
    f32  1.0,  1.0, -1.0, 1.0,   0.0,  1.0,  0.0, 0.0
    // Back (-Z)
    f32  1.0, -1.0, -1.0, 0.0,   0.0,  0.0, -1.0, 1.0
    f32 -1.0, -1.0, -1.0, 1.0,   0.0,  0.0, -1.0, 1.0
    f32 -1.0,  1.0, -1.0, 1.0,   0.0,  0.0, -1.0, 0.0
    f32  1.0, -1.0, -1.0, 0.0,   0.0,  0.0, -1.0, 1.0
    f32 -1.0,  1.0, -1.0, 1.0,   0.0,  0.0, -1.0, 0.0
    f32  1.0,  1.0, -1.0, 0.0,   0.0,  0.0, -1.0, 0.0
    // Right (+X)
    f32  1.0, -1.0,  1.0, 0.0,   1.0,  0.0,  0.0, 1.0
    f32  1.0, -1.0, -1.0, 1.0,   1.0,  0.0,  0.0, 1.0
    f32  1.0,  1.0, -1.0, 1.0,   1.0,  0.0,  0.0, 0.0
    f32  1.0, -1.0,  1.0, 0.0,   1.0,  0.0,  0.0, 1.0
    f32  1.0,  1.0, -1.0, 1.0,   1.0,  0.0,  0.0, 0.0
    f32  1.0,  1.0,  1.0, 0.0,   1.0,  0.0,  0.0, 0.0
    // Bottom (-Y)
    f32 -1.0, -1.0, -1.0, 0.0,   0.0, -1.0,  0.0, 0.0
    f32  1.0, -1.0, -1.0, 1.0,   0.0, -1.0,  0.0, 0.0
    f32  1.0, -1.0,  1.0, 1.0,   0.0, -1.0,  0.0, 1.0
    f32 -1.0, -1.0, -1.0, 0.0,   0.0, -1.0,  0.0, 0.0
    f32  1.0, -1.0,  1.0, 1.0,   0.0, -1.0,  0.0, 1.0
    f32 -1.0, -1.0,  1.0, 0.0,   0.0, -1.0,  0.0, 1.0

s_ppm_hdr: byte "P6", 10, "256 256", 10, "255", 10
s_ppm_hdr_end:
s_pass:    byte "PASS: APPLE_M4_HW_TEX_PBR_PROVEN (verbatim Adreno/RDNA2 tex_pbr_vs + tex_pbr_fs + sample2d + Blinn-Phong PBR!)\n"
s_pass_end:
s_fail:    byte "FAIL: APPLE_M4_HW_TEX_PBR verification failed!\n"
s_fail_end:

emit mtl.text
emit gfx.text

align 8
vs_msl:
    emit tex_pbr_vs as gpu.target
align 8
fs_msl:
    emit tex_pbr_fs as gpu.target

text_end:
align 0x4000

data_seg:
got_metal_procs:
    emit mo_exe.got_metal

linkedit_seg:
    emit mo_exe.fixups_metal(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
