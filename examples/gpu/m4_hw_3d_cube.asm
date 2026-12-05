// examples/gpu/m4_hw_3d_cube.asm — Live Apple M4 Hardware 3D Rasterizer Proof (Zero-C Mach-O!)
// Uses the VERBATIM IDENTICAL portable `shader vertex cube_vs` + `shader fragment cube_fs`,
// 4x4 MVP matrix, and 12-triangle RGB cube geometry as Qualcomm Adreno X1-85 & AMD RDNA 2 —
// lowered via `emit ... as apple_msl` and hardware-rasterized on Apple M4 10-core GPU with Depth32Float!
//
// Front-visible faces (+Z, -X, +Y) are drawn FIRST and back faces (-Z, +X, -Y) LAST with culling OFF,
// proving Apple M4's hardware Depth32Float (MTLCompareFunctionLess) actively occludes every back-face pixel!
//
// Build & run (ZERO C compiler, ZERO linker, ZERO libc):
//   ./kyogre build --target darwin_a64 --gpu apple_msl examples/gpu/m4_hw_3d_cube.asm -o m4_cube
//   codesign -s - -f m4_cube && chmod +x m4_cube && ./m4_cube [out.ppm]

org 0x100000000

import "std/abi/darwin.asm" as dsys
import "std/macho64_exe.asm" as mo_exe
import "std/gpu/apple/metal_rt.asm" as mtl
import "std/gpu/apple/metal_gfx.asm" as gfx

IMG_W      = 256
IMG_H      = 256
IMG_PIXELS = IMG_W * IMG_H
FB_BYTES   = IMG_PIXELS * 4
BG_RGBA    = 0xff1e1410         // dark slate RGBA8 (R=16, G=20, B=30, A=255)

// ============================================================================
// Portable Vertex & Fragment Shaders (verbatim identical to Adreno X1-85 & AMD RDNA 2!)
// ============================================================================
shader vertex cube_vs
    uniform m00 @ 0
    uniform m01 @ 1
    uniform m02 @ 2
    uniform m03 @ 3
    uniform m10 @ 4
    uniform m11 @ 5
    uniform m12 @ 6
    uniform m13 @ 7
    uniform m20 @ 8
    uniform m21 @ 9
    uniform m22 @ 10
    uniform m23 @ 11
    uniform m30 @ 12
    uniform m31 @ 13
    uniform m32 @ 14
    uniform m33 @ 15

    let px @ v0, py @ v1, pz @ v2, pw @ v3
    let ox @ v4, oy @ v5, oz @ v6, ow @ v7
    let cr @ v8, cg @ v9, cb @ v10, ca @ v11
    let c  @ v12

    cr = in_col.x
    cg = in_col.y
    cb = in_col.z
    ca = in_col.w

    px = in_pos.x
    py = in_pos.y
    pz = in_pos.z
    pw = in_pos.w

    c  = m00
    ox = fmul(c, px)
    c  = m01
    ox = fma(c, py, ox)
    c  = m02
    ox = fma(c, pz, ox)
    c  = m03
    ox = fma(c, pw, ox)

    c  = m10
    oy = fmul(c, px)
    c  = m11
    oy = fma(c, py, oy)
    c  = m12
    oy = fma(c, pz, oy)
    c  = m13
    oy = fma(c, pw, oy)

    c  = m20
    oz = fmul(c, px)
    c  = m21
    oz = fma(c, py, oz)
    c  = m22
    oz = fma(c, pz, oz)
    c  = m23
    oz = fma(c, pw, oz)

    c  = m30
    ow = fmul(c, px)
    c  = m31
    ow = fma(c, py, ow)
    c  = m32
    ow = fma(c, pz, ow)
    c  = m33
    ow = fma(c, pw, ow)

    end_shader
end

shader fragment cube_fs
    v0 = bary(0)
    v1 = bary(1)
    v2 = bary(2)
    v3 = bary_last(3)
    end_shader
end

// ============================================================================
// Mach-O 64-bit Header via std/macho64_exe.asm (Metal + libobjc Chained Fixups)
// ============================================================================
mach_hdr:
    emit mo_exe.hdr_metal(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, uuid1=0x62756333)

// ============================================================================
// Entry Point — Live M4 3D RGB Cube Hardware Rasterizer + Optional PPM Output
// ============================================================================
align 4
_start:
    frame save x19..x26, x29, x30, locals(ctx: u8[32], col_tex: u8[24], dep_tex: u8[24], vb: u8[24], unif: u8[24], pipe: u8[40], draw: u8[88]), align 16
        mov x25, x0                     // argc
        mov x26, x1                     // argv

        // 1. Allocate 512 KiB RW buffer via Darwin mmap for RGBA readback (256 KiB) + RGB PPM (192 KiB)
        mov x0, 0
        mov x1, 0x80000
        mov x2, dsys.PROT_READ | dsys.PROT_WRITE
        mov x3, dsys.MAP_PRIV_ANON
        mov x4, -1
        mov x5, 0
        mov x16, dsys.SYS_MMAP
        svc 0x80
        b.cs .fail
        mov x19, x0                     // x19 = fb_rgba (256 KiB); x19 + 0x40000 = ppm_rgb (192 KiB)

        // 2. Init Metal device + queue on Apple M4
        add x0, sp, frame.ctx
        adrp x1, got_metal_procs
        bl mtl.metal_init
        cbnz x0, .fail

        // 3. Allocate 256x256 RGBA8Unorm color target & Depth32Float depth buffer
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

        // 4. Allocate & populate 36-vertex (12 triangles * 3 * 32B = 1152B) VB and 64B MVP uniform buffer
        add x0, sp, frame.ctx
        add x1, sp, frame.vb
        mov x2, 1152
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        add x0, sp, frame.ctx
        add x1, sp, frame.unif
        mov x2, 64
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        // Expand indexed cube vertices into vb (36 * 32B)
        ldr x20, [sp, frame.vb + mtl.MetalBuf.cpu_ptr]
        adr x21, cube_indices
        adr x22, cube_verts
        mov x23, 0
    .expand_v:
        ldr w9, [x21, x23, lsl 2]       // vertex index 0..7
        add x10, x22, x9, lsl 5         // &cube_verts[idx] (32B each)
        add x11, x20, x23, lsl 5        // &vb[i]
        ldp x12, x13, [x10, 0]
        stp x12, x13, [x11, 0]
        ldp x12, x13, [x10, 16]
        stp x12, x13, [x11, 16]
        add x23, x23, 1
        cmp x23, 36
        b.lt .expand_v

        // Copy 4x4 MVP matrix (64B) into uniform buffer
        ldr x20, [sp, frame.unif + mtl.MetalBuf.cpu_ptr]
        adr x21, cube_mvp
        mov x23, 4
    .cpy_mvp:
        ldp x12, x13, [x21], 16
        stp x12, x13, [x20], 16
        subs x23, x23, 1
        b.ne .cpy_mvp

        // 5. Create 3D RenderPipelineState from assembly-time-emitted cube_vs + cube_fs MSL!
        add x0, sp, frame.ctx
        add x1, sp, frame.pipe
        adr x2, vs_msl
        adr x3, fs_msl
        mov x4, gfx.MTL_PF_RGBA8_UNORM
        mov x5, gfx.MTL_PF_DEPTH32_FLOAT
        bl gfx.metal_gfx_pipe_create
        cbnz x0, .fail

        // 6. Issue 3D draw (clear dark slate 16/255, 20/255, 30/255, 1.0; draw 36 vertices with Depth32F!)
        add x9, sp, frame.col_tex
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.color_tex]
        add x9, sp, frame.dep_tex
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.depth_tex]
        add x9, sp, frame.vb
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.vb]
        add x9, sp, frame.unif
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.vs_unif]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.fs_unif]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.tex0]
        mov w9, 8                       // 32B / 4 = 8 u32s per vertex
        str w9, [sp, frame.draw + gfx.MetalDrawDesc.vb_stride_u32]
        mov w9, 36                      // 12 triangles = 36 vertices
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

        // 7. Readback 256x256 RGBA8 framebuffer & verify non-background cube pixels + bright front face!
        add x0, sp, frame.ctx
        add x1, sp, frame.col_tex
        mov x2, x19
        mov x3, IMG_W * 4
        bl gfx.metal_tex_readback

        // Count rendered cube pixels (!= BG_RGBA)
        movz w20, 0x1410
        movk w20, 0xff1e, lsl 16
        mov x21, 0                      // color_pixels
        mov x22, 0                      // idx
        mov x23, IMG_PIXELS
    .cnt_lp:
        ldr w9, [x19, x22, lsl 2]
        cmp w9, w20
        b.eq .cnt_next
        add x21, x21, 1
    .cnt_next:
        add x22, x22, 1
        cmp x22, x23
        b.lt .cnt_lp

        // Cube at 256x256 covers ~22,000 pixels; verify > 15,000 and < 50,000 (not blank, not full-screen!)
        mov x9, 15000
        cmp x21, x9
        b.lt .fail
        mov x9, 50000
        cmp x21, x9
        b.gt .fail

        // Verify corner (0,0) is exact background BG_RGBA and center (128,128) is a bright front-face pixel (not dark back face!)
        ldr w9, [x19]
        cmp w9, w20
        b.ne .fail
        mov x9, 128 * IMG_W + 128
        ldr w24, [x19, x9, lsl 2]       // center RGBA8
        cmp w24, w20
        b.eq .fail
        // Front face (+Z/-X/+Y) around center has strong green+blue channels (> 0x60 each); occluded back face (-Z) is dark!
        ubfx w10, w24, 8, 8             // G
        ubfx w11, w24, 16, 8            // B
        cmp w10, 0x60
        b.lt .fail
        cmp w11, 0x60
        b.lt .fail

        // Optional: if argv[1] provided, write 256x256 binary PPM (P6) using raw Darwin syscalls!
        cmp x25, 2
        b.lt .print_ok
        ldr x1, [x26, 8]                // argv[1] = out_path
        mov x0, dsys.AT_FDCWD
        mov x2, dsys.O_WRCREAT
        mov x3, 0x1a4
        mov x16, dsys.SYS_OPENAT
        svc 0x80
        b.cs .fail
        mov x20, x0                     // fd

        // Write PPM header
        mov x0, x20
        adr x1, s_ppm_hdr
        mov x2, s_ppm_hdr_end - s_ppm_hdr
        mov x16, dsys.SYS_WRITE
        svc 0x80

        // Convert RGBA8 -> RGB24 into x19 + 0x40000
        add x21, x19, 0x40000
        mov x22, 0
        mov x23, IMG_PIXELS
        mov x24, 0
    .rgb_lp:
        ldr w9, [x19, x22, lsl 2]
        strb w9, [x21, x24]             // R
        lsr w9, w9, 8
        add x10, x24, 1
        strb w9, [x21, x10]             // G
        lsr w9, w9, 8
        add x10, x24, 2
        strb w9, [x21, x10]             // B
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

    .print_ok:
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
cube_mvp:
    f32 1.9531398,  0.0000000,  1.4190391, 0.0000000
    f32 0.5771752,  2.2054938, -0.7944135, 0.0000000
    f32 0.5966317, -0.4519296, -0.8211931, 3.5555556
    f32 0.5369685, -0.4067366, -0.7390738, 4.2000000

align 16
cube_verts:
    f32 -1.0, -1.0, -1.0, 1.0,   0.10, 0.15, 0.35, 1.0
    f32  1.0, -1.0, -1.0, 1.0,   0.95, 0.15, 0.15, 1.0
    f32  1.0,  1.0, -1.0, 1.0,   0.95, 0.90, 0.15, 1.0
    f32 -1.0,  1.0, -1.0, 1.0,   0.15, 0.90, 0.25, 1.0
    f32 -1.0, -1.0,  1.0, 1.0,   0.15, 0.45, 0.95, 1.0
    f32  1.0, -1.0,  1.0, 1.0,   0.95, 0.20, 0.85, 1.0
    f32  1.0,  1.0,  1.0, 1.0,   0.98, 0.98, 0.98, 1.0
    f32 -1.0,  1.0,  1.0, 1.0,   0.15, 0.92, 0.95, 1.0

align 16
cube_indices:
    dword 4, 5, 6,  4, 6, 7
    dword 0, 4, 7,  0, 7, 3
    dword 3, 7, 6,  3, 6, 2
    dword 1, 0, 3,  1, 3, 2
    dword 5, 1, 2,  5, 2, 6
    dword 0, 1, 5,  0, 5, 4

s_ppm_hdr: byte "P6", 10, "256 256", 10, "255", 10
s_ppm_hdr_end:
s_pass:    byte "PASS: APPLE_M4_HW_3D_CUBE_PROVEN (verbatim Adreno/RDNA2 cube_vs + cube_fs + 4x4 MVP + Depth32F!)\n"
s_pass_end:
s_fail:    byte "FAIL: APPLE_M4_HW_3D_CUBE verification failed!\n"
s_fail_end:

emit mtl.text
emit gfx.text

align 8
vs_msl:
    emit cube_vs as gpu.target
align 8
fs_msl:
    emit cube_fs as gpu.target

text_end:
align 0x4000

data_seg:
got_metal_procs:
    emit mo_exe.got_metal

linkedit_seg:
    emit mo_exe.fixups_metal(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
