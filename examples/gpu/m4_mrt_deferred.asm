// examples/gpu/m4_mrt_deferred.asm — Zero-C Apple M4 Multi-MRT Deferred/Visibility-Buffer Proof!
// Built with ONLY `./kyogre build --target darwin_a64 --gpu apple_msl` + `kyogre_sign` (NO clang, NO ld, NO codesign!).
// Proves LIVE on Apple M4 10-core GPU:
//   - MRT0: `mrt 0, rgba` -> RGBA16Float HDR target receiving unclamped 2.0h (0x4000) HDR float values
//   - MRT1: `mrt 1, r32u` -> R32Uint visibility buffer receiving exact `prim_id + 100` (100 / 101 / 0)

org 0x100000000

import "std/abi/darwin.asm" as dar
import "std/macho64_exe.asm" as mo_exe
import "std/os/darwin.asm" as dos
import "std/gpu/apple/metal_rt.asm" as mtl
import "std/gpu/apple/metal_gfx.asm" as gfx

shader vertex mrt_vs
    v4  = in_pos.x
    v5  = in_pos.y
    v6  = in_pos.z
    v7  = in_pos.w
    v8  = in_col.x
    v9  = in_col.y
    v10 = in_col.z
    v11 = in_col.w
    end_shader
end

shader fragment mrt_fs
    mrt 0, rgba
    mrt 1, r32u

    // MRT0 (v0..v3) = HDR interpolated color (> 1.0!)
    v0 = bary(0)
    v1 = bary(1)
    v2 = bary(2)
    v3 = bary_last(3)

    // MRT1 (v4) = raw u32 visibility ID = prim_id + 100
    v4 = prim_id
    v4 = v4 + 100
    end_shader
end

mach_hdr:
    emit mo_exe.hdr_metal(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, uuid1=0x74726d34)

align 4
_start:
    frame save x19..x24, x29, x30, locals(ctx: u8[32], tex_hdr: u8[24], tex_vis: u8[24], vb: u8[24], pipe: u8[40], draw: u8[88], rb_hdr: u8[2048], rb_vis: u8[1024]), align 16
        // 1. Init Metal on Apple M4
        add x0, sp, frame.ctx
        adrp x1, got_metal_procs
        bl mtl.metal_init
        cbnz x0, .fail

        // 2. Allocate 16x16 RGBA16Float (MRT0) and 16x16 R32Uint (MRT1) render targets
        add x0, sp, frame.ctx
        add x1, sp, frame.tex_hdr
        mov x2, 16
        mov x3, 16
        mov x4, gfx.MTL_PF_RGBA16_FLOAT
        mov x5, gfx.MTL_USAGE_READ_RT
        bl gfx.metal_tex_alloc
        cbnz x0, .fail

        add x0, sp, frame.ctx
        add x1, sp, frame.tex_vis
        mov x2, 16
        mov x3, 16
        mov x4, gfx.MTL_PF_R32_UINT
        mov x5, gfx.MTL_USAGE_READ_RT
        bl gfx.metal_tex_alloc
        cbnz x0, .fail

        // 3. Upload 6 vertices (2 non-overlapping triangles: prim 0 left, prim 1 right, 32B/vert = 192B)
        add x0, sp, frame.ctx
        add x1, sp, frame.vb
        mov x2, 192
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        ldr x9, [sp, frame.vb + mtl.MetalBuf.cpu_ptr]
        adr x10, mrt_verts
        mov x11, 12
    .vcpy:
        ldp x12, x13, [x10], 16
        stp x12, x13, [x9], 16
        subs x11, x11, 1
        b.ne .vcpy

        // 4. Create Multi-MRT RenderPipelineState (cfmt = RGBA16F | (R32Uint << 16))
        add x0, sp, frame.ctx
        add x1, sp, frame.pipe
        adr x2, vs_msl
        adr x3, fs_msl
        movz x4, gfx.MTL_PF_RGBA16_FLOAT
        movk x4, gfx.MTL_PF_R32_UINT, lsl 16
        mov x5, 0
        bl gfx.metal_gfx_pipe_create
        cbnz x0, .fail

        // 5. Issue single Multi-MRT render pass
        add x9, sp, frame.tex_hdr
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.color_tex]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.depth_tex]
        add x9, sp, frame.vb
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.vb]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.vs_unif]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.fs_unif]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.tex0]
        mov w9, 8
        str w9, [sp, frame.draw + gfx.MetalDrawDesc.vb_stride_u32]
        mov w9, 6
        str w9, [sp, frame.draw + gfx.MetalDrawDesc.vcount]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.clear_r]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.clear_g]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.clear_b]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.clear_a]

        add x0, sp, frame.ctx
        add x1, sp, frame.pipe
        add x2, sp, frame.draw
        add x3, sp, frame.tex_vis
        bl gfx.metal_gfx_draw_mrt2_sync
        cbnz x0, .fail

        // 6. Readback BOTH MRT0 (16x16x8B = 2048B) and MRT1 (16x16x4B = 1024B)
        add x0, sp, frame.ctx
        add x1, sp, frame.tex_hdr
        add x2, sp, frame.rb_hdr
        mov x3, 128                     // 16 * 8 bytes/row
        bl gfx.metal_tex_readback

        add x0, sp, frame.ctx
        add x1, sp, frame.tex_vis
        add x2, sp, frame.rb_vis
        mov x3, 64                      // 16 * 4 bytes/row
        bl gfx.metal_tex_readback

        // Verify background (0,0): MRT1 == 0
        ldr w9, [sp, frame.rb_vis + 0]
        cbnz w9, .fail

        // Verify left triangle (x=4, y=8 -> pixel 8*16+4 = 132):
        //   MRT1[132] (offset 528) == 100 (prim_id 0 + 100)
        //   MRT0[132] (offset 1056): R == 0x4000 (2.0h HDR!), G == 0x3800 (0.5h)
        ldr w9, [sp, frame.rb_vis + 528]
        cmp w9, 100
        b.ne .fail
        ldrh w10, [sp, frame.rb_hdr + 1056]
        mov w12, 0x4000
        cmp w10, w12
        b.ne .fail
        ldrh w11, [sp, frame.rb_hdr + 1058]
        mov w12, 0x3800
        cmp w11, w12
        b.ne .fail

        // Verify right triangle (x=12, y=8 -> pixel 8*16+12 = 140):
        //   MRT1[140] (offset 560) == 101 (prim_id 1 + 100)
        //   MRT0[140] (offset 1120): G == 0x4000 (2.0h HDR!), B == 0x3c00 (1.0h)
        ldr w9, [sp, frame.rb_vis + 560]
        cmp w9, 101
        b.ne .fail
        ldrh w10, [sp, frame.rb_hdr + 1122]
        mov w12, 0x4000
        cmp w10, w12
        b.ne .fail
        ldrh w11, [sp, frame.rb_hdr + 1124]
        mov w12, 0x3c00
        cmp w11, w12
        b.ne .fail

        mov x0, 1
        adr x1, s_pass
        mov x2, s_pass_end - s_pass
        bl dos.write_all
        mov x0, 0
        bl dos.exit

    .fail:
        mov x0, 2
        adr x1, s_fail
        mov x2, s_fail_end - s_fail
        bl dos.write_all
        mov x0, 1
        bl dos.exit
    end
    ret

align 16
// 2 non-overlapping triangles:
//   Prim 0 (left half, covers x=4,y=8):  HDR color (2.0, 0.5, 0.0, 1.0)
//   Prim 1 (right half, covers x=12,y=8): HDR color (0.0, 2.0, 1.0, 1.0)
mrt_verts:
    f32 -0.9, -0.6, 0.5, 1.0,  2.0, 0.5, 0.0, 1.0
    f32 -0.1, -0.6, 0.5, 1.0,  2.0, 0.5, 0.0, 1.0
    f32 -0.5,  0.6, 0.5, 1.0,  2.0, 0.5, 0.0, 1.0
    f32  0.1, -0.6, 0.5, 1.0,  0.0, 2.0, 1.0, 1.0
    f32  0.9, -0.6, 0.5, 1.0,  0.0, 2.0, 1.0, 1.0
    f32  0.5,  0.6, 0.5, 1.0,  0.0, 2.0, 1.0, 1.0

s_pass: byte "PASS: Zero-C Multi-MRT (MRT0 RGBA16F HDR 2.0h + MRT1 R32Uint prim_id=100/101) on Apple M4 GPU!\n"
s_pass_end:
s_fail: byte "FAIL: M4 Multi-MRT deferred test failed!\n"
s_fail_end:

emit dos.text
emit mtl.text
emit gfx.text

align 8
vs_msl:
    emit mrt_vs as gpu.target
align 8
fs_msl:
    emit mrt_fs as gpu.target

text_end:
align 0x4000

data_seg:
got_metal_procs:
    emit mo_exe.got_metal

linkedit_seg:
    emit mo_exe.fixups_metal(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
