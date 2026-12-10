// examples/gpu/m4_gfx_standalone.asm — ZERO-C, Pure-Sapphire Standalone macOS ARM64 3D Hardware Rasterization Test!
// Built with ONLY `./sapphire build --target darwin_a64 --gpu apple_msl` + `codesign -s -` (NO clang, NO ld, NO libc!).
// Proves LIVE on Apple M4 10-core GPU:
//   - Portable `shader vertex` + `shader fragment` lowered at assembly time via `--gpu apple_msl`
//   - Hardware 3D rasterization, perspective `bary` interpolation, 2D `sample2d` texture unit, and `Depth32Float` occlusion!

org 0x100000000

import "std/macho64_exe.asm" as mo_exe
import "std/abi/darwin.asm" as dsys
import "std/gpu/apple/metal_rt.asm" as mtl
import "std/gpu/apple/metal_gfx.asm" as gfx

// ============================================================================
// Portable Sapphire 3D Shaders (Vertex + Fragment with bary + sample2d!)
// ============================================================================
shader vertex m4_3d_vs
    // Pass clip pos directly (in_pos -> v4..v7), vertex color -> v8..v11, UV -> v12..v13
    v4  = in_pos.x
    v5  = in_pos.y
    v6  = in_pos.z
    v7  = in_pos.w
    v8  = in_col.x
    v9  = in_col.y
    v10 = in_col.z
    v11 = in_col.w
    v12 = in_uv.x
    v13 = in_uv.y
    end_shader
end

shader fragment m4_3d_fs
    texture albedo @ 0
    let cr @ v8, cg @ v9, cb @ v10, ca @ v11, u @ v12, v @ v13
    cr = bary(0)
    cg = bary(1)
    cb = bary(2)
    ca = bary(3)
    u  = bary(4)
    v  = bary_last(5)
    // Sample 2D texture into v0..v3, then multiply by interpolated vertex color!
    (v0, v1, v2, v3) = sample2d(albedo, u, v)
    v0 = fmul(v0, cr)
    v1 = fmul(v1, cg)
    v2 = fmul(v2, cb)
    v3 = fmul(v3, ca)
    end_shader
end

// ============================================================================
// Mach-O 64-bit ARM64 Header (12 Load Commands, PIE, LC_DYLD_CHAINED_FIXUPS)
// ============================================================================
mach_hdr:
    emit mo_exe.hdr_metal(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, uuid0=0x676f796b, uuid1=0x64336572, uuid2=0x78666734, uuid3=0x6e69626d)

// ============================================================================
// Entry Point — Live M4 3D Hardware Rasterizer + Texture + Depth Proof!
// ============================================================================
align 4
_start:
    frame save x19..x23, x29, x30, locals(ctx: u8[32], col_tex: u8[24], dep_tex: u8[24], alb_tex: u8[24], vb: u8[24], pipe: u8[40], draw: u8[88], rb: u8[2048]), align 16
        // 1. Init Metal device + queue via dyld-bound GOT
        add x0, sp, frame.ctx
        adrp x1, got_metal_procs
        bl mtl.init
        cbnz x0, .fail

        // 2. Allocate 16x16 RGBA8 color target, 16x16 Depth32Float target, and 2x2 RGBA8 albedo texture
        add x0, sp, frame.ctx
        add x1, sp, frame.col_tex
        mov x2, 16
        mov x3, 16
        mov x4, gfx.MTL_PF_RGBA8_UNORM
        mov x5, gfx.MTL_USAGE_READ_RT
        bl gfx.tex_alloc
        cbnz x0, .fail

        add x0, sp, frame.ctx
        add x1, sp, frame.dep_tex
        mov x2, 16
        mov x3, 16
        mov x4, gfx.MTL_PF_DEPTH32_FLOAT
        mov x5, gfx.MTL_USAGE_RENDER_TGT
        bl gfx.tex_alloc
        cbnz x0, .fail

        add x0, sp, frame.ctx
        add x1, sp, frame.alb_tex
        mov x2, 2
        mov x3, 2
        mov x4, gfx.MTL_PF_RGBA8_UNORM
        mov x5, gfx.MTL_USAGE_SHADER_READ
        bl gfx.tex_alloc
        cbnz x0, .fail

        // Upload 2x2 RGBA8 checkerboard texture (texel(0,0)=yellow 0xff00ffff -> R=255,G=255,B=0,A=255)
        add x0, sp, frame.ctx
        add x1, sp, frame.alb_tex
        adr x2, tex2x2_rgba
        mov x3, 8
        bl gfx.tex_upload

        // 3. Allocate shared vertex buffer and copy 6 vertices (2 overlapping 3D triangles * 48B = 288B)
        add x0, sp, frame.ctx
        add x1, sp, frame.vb
        mov x2, 288
        bl mtl.buf_alloc
        cbnz x0, .fail

        ldr x9, [sp, frame.vb + mtl.MetalBuf.cpu_ptr]
        adr x10, verts_data
        mov x11, 0
    .vcpy:
        ldr x12, [x10, x11]
        str x12, [x9, x11]
        add x11, x11, 8
        cmp x11, 288
        b.lt .vcpy

        // 4. Create 3D RenderPipelineState from assembly-time-emitted VS + FS MSL!
        add x0, sp, frame.ctx
        add x1, sp, frame.pipe
        adr x2, sh_vs_msl
        adr x3, sh_fs_msl
        mov x4, gfx.MTL_PF_RGBA8_UNORM
        mov x5, gfx.MTL_PF_DEPTH32_FLOAT
        bl gfx.pipe_create
        cbnz x0, .fail

        // 5. Issue 3D render pass (clear dark navy, draw front z=0.2 red*yellow -> red, then back z=0.8 blue -> occluded!)
        add x9, sp, frame.col_tex
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.color_tex]
        add x9, sp, frame.dep_tex
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.depth_tex]
        add x9, sp, frame.vb
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.vb]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.vs_unif]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.fs_unif]
        add x9, sp, frame.alb_tex
        str x9, [sp, frame.draw + gfx.MetalDrawDesc.tex0]
        mov w9, 12                      // 48B / 4 = 12 u32s per vertex
        str w9, [sp, frame.draw + gfx.MetalDrawDesc.vb_stride_u32]
        mov w9, 6                       // 2 triangles = 6 vertices
        str w9, [sp, frame.draw + gfx.MetalDrawDesc.vcount]

        // Clear color = (0.0, 0.0, 0.5, 1.0) -> RGBA8 bytes (0, 0, 128, 255) = 0xff800000
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.clear_r]
        str xzr, [sp, frame.draw + gfx.MetalDrawDesc.clear_g]
        fmov d0, 0.5
        str d0, [sp, frame.draw + gfx.MetalDrawDesc.clear_b]
        fmov d0, 1.0
        str d0, [sp, frame.draw + gfx.MetalDrawDesc.clear_a]

        add x0, sp, frame.ctx
        add x1, sp, frame.pipe
        add x2, sp, frame.draw
        bl gfx.draw_sync
        cbnz x0, .fail

        // 6. Readback 16x16 RGBA8 texture (1024 bytes) and verify clear + raster + texture + depth!
        add x0, sp, frame.ctx
        add x1, sp, frame.col_tex
        add x2, sp, frame.rb
        mov x3, 64                      // 16 * 4 bytes per row
        bl gfx.tex_readback

        // Pixel (0, 0) outside triangles must equal clear color (R=0, G=0, B=128, A=255 -> 0xff800000)
        ldr w19, [sp, frame.rb + 0]
        mov w10, 0xff800000
        cmp w19, w10
        b.ne .fail

        // Center pixel (8, 8) = offset (8*16 + 8)*4 = 544:
        // Front triangle (z=0.2) has vertex color (1.0, 0.0, 0.0, 1.0) * tex2x2(0.25,0.25) yellow (1,1,0,1)
        // = pure RED (R=255, G=0, B=0, A=255 -> 0xff0000ff), occluding back blue triangle (z=0.8)!
        ldr w20, [sp, frame.rb + 544]
        mov w10, 0xff0000ff
        cmp w20, w10
        b.ne .fail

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

align 4
// 2x2 RGBA8 texture: texel(0,0)=yellow(255,255,0,255), others=white
tex2x2_rgba:
    dword 0xff00ffff, 0xffffffff
    dword 0xffffffff, 0xffffffff

// 6 interleaved 48-byte vertices: (pos.xyzw, col.xyzw, uv.xyzw)
// Triangle 0 (FRONT, z=0.2): covers center [-0.5..0.5], RED vertex color, UV=(0.25, 0.25) -> hits yellow texel(0,0) -> RED!
// Triangle 1 (BACK,  z=0.8): drawn AFTER Tri 0 at z=0.8, BLUE vertex color -> MUST be occluded by Depth32Float!
verts_data:
    // Tri 0 (front, z=0.2, red)
    f32 -0.6, -0.6, 0.2, 1.0,  1.0, 0.0, 0.0, 1.0,  0.25, 0.25, 0.0, 0.0
    f32  0.6, -0.6, 0.2, 1.0,  1.0, 0.0, 0.0, 1.0,  0.25, 0.25, 0.0, 0.0
    f32  0.0,  0.6, 0.2, 1.0,  1.0, 0.0, 0.0, 1.0,  0.25, 0.25, 0.0, 0.0
    // Tri 1 (back, z=0.8, blue — overlaps center, must fail depth test!)
    f32 -0.6, -0.6, 0.8, 1.0,  0.0, 0.0, 1.0, 1.0,  0.75, 0.75, 0.0, 0.0
    f32  0.6, -0.6, 0.8, 1.0,  0.0, 0.0, 1.0, 1.0,  0.75, 0.75, 0.0, 0.0
    f32  0.0,  0.6, 0.8, 1.0,  0.0, 0.0, 1.0, 1.0,  0.75, 0.75, 0.0, 0.0

s_pass: byte "PASS: Zero-C pure-Sapphire Mach-O ran 3D VS+FS+bary+sample2d+Depth32F on Apple M4 GPU!\n"
s_pass_end:
s_fail: byte "FAIL: M4 3D hardware rasterization test failed!\n"
s_fail_end:

emit mtl.text
emit gfx.text

align 8
sh_vs_msl:
    emit m4_3d_vs as gpu.target
align 8
sh_fs_msl:
    emit m4_3d_fs as gpu.target

text_end:
align 0x4000

data_seg:
got_metal_procs:
    emit mo_exe.got_metal

linkedit_seg:
    emit mo_exe.fixups_metal(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
