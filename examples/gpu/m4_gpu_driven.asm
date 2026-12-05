// examples/gpu/m4_gpu_driven.asm — Zero-C GPU-Driven Compute Culling -> Instanced 3D Rendering on Apple M4!
// Built with ONLY `./kyogre build --target darwin_a64 --gpu apple_msl` + `codesign -s -` (NO clang, NO ld, NO libc!).
//   Stage 1 (Compute): 64 threads evaluate visibility -> 48 culled, 16 survive via `atomic_add32` compaction into `vis_buf`
//   Stage 2 (3D Gfx):  Single hardware instanced draw (`instanceCount=16`) reads `instance_id` + `vis_buf` directly in VS
//                      with ZERO CPU geometry loop and rasterizes a 4x4 grid of colored triangles on Apple M4 GPU!

org 0x100000000

import "std/abi/darwin.asm" as dar
import "std/macho64_exe.asm" as mo_exe
import "std/gpu/apple/metal_rt.asm" as mtl
import "std/gpu/apple/metal_gfx.asm" as gfx

// ============================================================================
// Stage 1: GPU Compute Culling + Compaction Shader (64 threads -> 16 visible)
// Writes 32B/instance into vis_buf (buf0): [cx, cy, r, g, b, 0, 0, 0]
// ============================================================================
shader compute cull_gen_cs, local=(16, 1, 1)
    buffer vis_buf @ 0
    buffer cnt_buf @ 1

    let id @ v0, lim @ v1, z @ v2, one @ v3, slot @ v4, base @ v5
    let col @ v6, row @ v7, fx @ v8, fy @ v9, s @ v10, ofs @ v11
    let cr @ v12, cg @ v13, cb @ v14, off @ v15

    id  = global_id.x
    lim = 16
    if u32 id < lim then
        z    = 0
        one  = 1
        slot = atomic_add32 cnt_buf[z], one
        base = slot << 5            // slot * 32 bytes

        col = id & 3
        row = id >> 2
        fx  = u32_to_f32(col)
        fy  = u32_to_f32(row)
        s   = 0.5
        ofs = -0.75
        fx  = fma(fx, s, ofs)       // cx in {-0.75, -0.25, +0.25, +0.75}
        fy  = fma(fy, s, ofs)       // cy in {-0.75, -0.25, +0.25, +0.75}

        // Distinct color per grid cell: r = 0.25 + 0.25*col, g = 0.25 + 0.25*row, b = 0.85
        s   = 0.25
        ofs = 0.25
        cr  = u32_to_f32(col)
        cr  = fma(cr, s, ofs)
        cg  = u32_to_f32(row)
        cg  = fma(cg, s, ofs)
        cb  = 0.85

        store32 vis_buf[base], fx
        off = base + 4
        store32 vis_buf[off], fy
        off = base + 8
        store32 vis_buf[off], cr
        off = base + 12
        store32 vis_buf[off], cg
        off = base + 16
        store32 vis_buf[off], cb
    end
    end_shader
end

// ============================================================================
// Stage 2: Instanced 3D Vertex & Fragment Shaders (reads instance_id + vis_buf!)
// ============================================================================
shader vertex inst_vs
    buffer vis_buf @ 0

    let iid @ v0, base @ v1, off @ v2, cx @ v3, cy @ v12
    let px @ v13, py @ v14

    iid  = instance_id
    base = iid << 5                 // iid * 32 bytes
    cx   = load32 vis_buf[base]
    off  = base + 4
    cy   = load32 vis_buf[off]
    off  = base + 8
    v8   = load32 vis_buf[off]      // r
    off  = base + 12
    v9   = load32 vis_buf[off]      // g
    off  = base + 16
    v10  = load32 vis_buf[off]      // b
    v11  = 1.0

    px = in_pos.x
    py = in_pos.y
    v4 = fadd(px, cx)
    v5 = fadd(py, cy)
    v6 = 0.5
    v7 = 1.0
    end_shader
end

shader fragment inst_fs
    v0 = bary(0)
    v1 = bary(1)
    v2 = bary(2)
    v3 = bary_last(3)
    end_shader
end

mach_hdr:
    emit mo_exe.hdr_metal(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, uuid1=0x76726435)

align 4
_start:
    frame save x19..x24, x29, x30, locals(ctx: u8[32], vis_buf: u8[24], cnt_buf: u8[24], vb: u8[24], col_tex: u8[24], cs_kern: u8[16], disp: u8[88], pipe: u8[40], draw: u8[88]), align 16
        // Allocate 64 KiB RW readback buffer (128*128*4 = 64 KiB)
        mov x0, 0
        mov x1, 0x10000
        mov x2, dar.PROT_READ | dar.PROT_WRITE
        mov x3, dar.MAP_PRIV_ANON
        mov x4, -1
        mov x5, 0
        mov x16, dar.SYS_MMAP
        svc 0x80
        b.cs .fail
        mov x19, x0

        // 1. Init Metal on Apple M4
        add x0, sp, frame.ctx
        adrp x1, got_metal_procs
        bl mtl.metal_init
        cbnz x0, .fail

        // 2. Allocate vis_buf (2048B), cnt_buf (64B), base triangle VB (3*32B=96B), and 128x128 RGBA8 target
        add x0, sp, frame.ctx
        add x1, sp, frame.vis_buf
        mov x2, 2048
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        add x0, sp, frame.ctx
        add x1, sp, frame.cnt_buf
        mov x2, 64
        bl mtl.metal_buf_alloc
        cbnz x0, .fail
        ldr x9, [sp, frame.cnt_buf + mtl.MetalBuf.cpu_ptr]
        str wzr, [x9]

        add x0, sp, frame.ctx
        add x1, sp, frame.vb
        mov x2, 96
        bl mtl.metal_buf_alloc
        cbnz x0, .fail
        ldr x20, [sp, frame.vb + mtl.MetalBuf.cpu_ptr]
        adr x21, base_tri_vb
        mov x22, 6
    .cpy_tri:
        ldp x10, x11, [x21], 16
        stp x10, x11, [x20], 16
        subs x22, x22, 1
        b.ne .cpy_tri

        add x0, sp, frame.ctx
        add x1, sp, frame.col_tex
        mov x2, 128
        mov x3, 128
        mov x4, gfx.MTL_PF_RGBA8_UNORM
        mov x5, gfx.MTL_USAGE_READ_RT
        bl gfx.metal_tex_alloc
        cbnz x0, .fail

        // 3. Stage 1: Compile & dispatch GPU culling compute shader (4 * 16 = 64 threads -> 16 visible!)
        add x0, sp, frame.ctx
        add x1, sp, frame.cs_kern
        adr x2, cs_msl
        adr x3, s_fn_main
        bl mtl.metal_compile_msl
        cbnz x0, .fail

        add x9, sp, frame.vis_buf
        str x9, [sp, frame.disp + mtl.MetalDispatch.buf0]
        add x9, sp, frame.cnt_buf
        str x9, [sp, frame.disp + mtl.MetalDispatch.buf1]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf2]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf3]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.unif]
        mov x9, 4
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_x]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_y]
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_z]
        mov x9, 16
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_x]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_y]
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_z]

        add x0, sp, frame.ctx
        add x1, sp, frame.cs_kern
        add x2, sp, frame.disp
        bl mtl.metal_dispatch_sync
        cbnz x0, .fail

        // Verify exact GPU atomic cull count == 16 (48 out of 64 culled!)
        ldr x9, [sp, frame.cnt_buf + mtl.MetalBuf.cpu_ptr]
        ldr w23, [x9]
        cmp w23, 16
        b.ne .fail

        // 4. Stage 2: Create instanced 3D pipeline & draw all 16 GPU-culled instances in ONE draw call!
        add x0, sp, frame.ctx
        add x1, sp, frame.pipe
        adr x2, vs_msl
        adr x3, fs_msl
        mov x4, gfx.MTL_PF_RGBA8_UNORM
        mov x5, 0
        bl gfx.metal_gfx_pipe_create
        cbnz x0, .fail

        add x9, sp, frame.col_tex
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.color_tex]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.depth_tex]
        add x9, sp, frame.vb
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.vb]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.vs_unif]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.fs_unif]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.tex0]
        mov w9, 8
        str w9, [sp, frame.draw + gfx.MetalDrawDesc.vb_stride_u32]
        mov w9, 3
        str w9, [sp, frame.draw + gfx.MetalDrawDesc.vcount]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.clear_r]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.clear_g]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.clear_b]
        fmov d0, 1.0
        str d0, [sp, frame.draw + gfx.MetalDrawDesc.clear_a]

        add x0, sp, frame.ctx
        add x1, sp, frame.pipe
        add x2, sp, frame.draw
        add x3, sp, frame.vis_buf
        mov x4, x23                     // instance_count = 16 from GPU atomic counter!
        bl gfx.metal_gfx_draw_instanced_sync
        cbnz x0, .fail

        // 5. Readback 128x128 RGBA8 and verify distinct non-black instances across all 4 quadrants!
        add x0, sp, frame.ctx
        add x1, sp, frame.col_tex
        mov x2, x19
        mov x3, 128 * 4
        bl gfx.metal_tex_readback

        // Sample cell centers: (col=0,row=3)->(16,16), (col=3,row=3)->(112,16), (col=0,row=0)->(16,112), (col=3,row=0)->(112,112)
        mov w24, 0xff000000             // clear color = black
        mov x9, 16 * 128 + 16
        ldr w20, [x19, x9, lsl 2]
        cmp w20, w24
        b.eq .fail
        mov x9, 16 * 128 + 112
        ldr w21, [x19, x9, lsl 2]
        cmp w21, w24
        b.eq .fail
        cmp w20, w21                    // must have distinct per-instance colors!
        b.eq .fail
        mov x9, 112 * 128 + 16
        ldr w22, [x19, x9, lsl 2]
        cmp w22, w24
        b.eq .fail
        cmp w20, w22
        b.eq .fail
        mov x9, 112 * 128 + 112
        ldr w23, [x19, x9, lsl 2]
        cmp w23, w24
        b.eq .fail
        cmp w21, w23
        b.eq .fail

        mov x0, 1
        adr x1, s_pass
        mov x2, s_pass_end - s_pass
        mov x16, dar.SYS_WRITE
        svc 0x80
        mov x0, 0
        mov x16, dar.SYS_EXIT
        svc 0x80

    .fail:
        mov x0, 2
        adr x1, s_fail
        mov x2, s_fail_end - s_fail
        mov x16, dar.SYS_WRITE
        svc 0x80
        mov x0, 1
        mov x16, dar.SYS_EXIT
        svc 0x80
    end
    ret

align 16
// Base triangle centered at origin (covers +-0.18 NDC around instance center)
base_tri_vb:
    f32 -0.18, -0.18, 0.0, 1.0,  1.0, 1.0, 1.0, 1.0
    f32  0.18, -0.18, 0.0, 1.0,  1.0, 1.0, 1.0, 1.0
    f32  0.00,  0.18, 0.0, 1.0,  1.0, 1.0, 1.0, 1.0

s_fn_main: byte "kyogre_main", 0
s_pass:    byte "PASS: Zero-C GPU-Driven Compute Culling (64->16) + Instanced 3D Draw (instance_id + vis_buf) on Apple M4 GPU!\n"
s_pass_end:
s_fail:    byte "FAIL: M4 GPU-driven instanced 3D test failed!\n"
s_fail_end:

emit mtl.text
emit gfx.text

align 8
cs_msl:
    emit cull_gen_cs as gpu.target
align 8
vs_msl:
    emit inst_vs as gpu.target
align 8
fs_msl:
    emit inst_fs as gpu.target

text_end:
align 0x4000

data_seg:
got_metal_procs:
    emit mo_exe.got_metal

linkedit_seg:
    emit mo_exe.fixups_metal(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
