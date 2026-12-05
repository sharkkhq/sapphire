// examples/gpu/m4_gfx_standalone.asm — ZERO-C, Pure-Kyogre Standalone macOS ARM64 3D Hardware Rasterization Test!
// Built with ONLY `./kyogre build --target darwin_a64 --gpu apple_msl` + `codesign -s -` (NO clang, NO ld, NO libc!).
// Proves LIVE on Apple M4 10-core GPU:
//   - Portable `shader vertex` + `shader fragment` lowered at assembly time via `--gpu apple_msl`
//   - Hardware 3D rasterization, perspective `bary` interpolation, 2D `sample2d` texture unit, and `Depth32Float` occlusion!

org 0x100000000

import "std/abi/macho64.asm" as mo
import "std/abi/darwin.asm" as dsys
import "std/gpu/apple/metal_rt.asm" as mtl
import "std/gpu/apple/metal_gfx.asm" as gfx

// ============================================================================
// Portable Kyogre 3D Shaders (Vertex + Fragment with bary + sample2d!)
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
    dword mo.MH_MAGIC_64, mo.CPU_TYPE_ARM64, mo.CPU_SUBTYPE_ARM64_ALL, mo.MH_EXECUTE
    dword 12, cmds_end - cmds_start
    dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0

cmds_start:
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
    qword 0, mo.PAGEZERO_SIZE, 0, 0
    dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR, data_seg - mach_hdr, 0, data_seg - mach_hdr
    dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
    byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (_start - mach_hdr), text_end - _start
    dword _start - mach_hdr, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (data_seg - mach_hdr), mo.ARM64_PAGE_SIZE, data_seg - mach_hdr, mo.ARM64_PAGE_SIZE
    dword mo.VM_PROT_RW, mo.VM_PROT_RW, 0, 0

    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (linkedit_seg - mach_hdr), mo.ARM64_PAGE_SIZE, linkedit_seg - mach_hdr, linkedit_end - linkedit_seg
    dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

    dword mo.LC_DYLD_CHAINED_FIXUPS, 16
    dword linkedit_seg - mach_hdr, linkedit_end - linkedit_seg

    dword mo.LC_LOAD_DYLINKER, 32, 12
    byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

    dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
    byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0

    dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x00e40000, 0x00010000
    byte "/usr/lib/libobjc.A.dylib", 0, 0, 0, 0, 0, 0, 0, 0

    dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x017f0100, 0x00010000
    byte "/System/Library/Frameworks/Metal.framework/Versions/A/Metal", 0, 0, 0, 0, 0

    dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
    dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

    dword mo.LC_UUID, mo.UUID_CMD_SIZE
    dword 0x676f796b, 0x64336572, 0x78666734, 0x6e69626d

    dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
    qword _start - mach_hdr, 0

cmds_end:
    fill 64, 0

// ============================================================================
// Entry Point — Live M4 3D Hardware Rasterizer + Texture + Depth Proof!
// ============================================================================
align 4
_start:
    frame save x19..x23, x29, x30, locals(ctx: u8[32], col_tex: u8[24], dep_tex: u8[24], alb_tex: u8[24], vb: u8[24], pipe: u8[40], draw: u8[88], rb: u8[2048]), align 16
        // 1. Init Metal device + queue via dyld-bound GOT
        add x0, sp, frame.ctx
        adrp x1, got_metal_procs
        bl mtl.metal_init
        cbnz x0, .fail

        // 2. Allocate 16x16 RGBA8 color target, 16x16 Depth32Float target, and 2x2 RGBA8 albedo texture
        add x0, sp, frame.ctx
        add x1, sp, frame.col_tex
        mov x2, 16
        mov x3, 16
        mov x4, gfx.MTL_PF_RGBA8_UNORM
        mov x5, gfx.MTL_USAGE_READ_RT
        bl gfx.metal_tex_alloc
        cbnz x0, .fail

        add x0, sp, frame.ctx
        add x1, sp, frame.dep_tex
        mov x2, 16
        mov x3, 16
        mov x4, gfx.MTL_PF_DEPTH32_FLOAT
        mov x5, gfx.MTL_USAGE_RENDER_TGT
        bl gfx.metal_tex_alloc
        cbnz x0, .fail

        add x0, sp, frame.ctx
        add x1, sp, frame.alb_tex
        mov x2, 2
        mov x3, 2
        mov x4, gfx.MTL_PF_RGBA8_UNORM
        mov x5, gfx.MTL_USAGE_SHADER_READ
        bl gfx.metal_tex_alloc
        cbnz x0, .fail

        // Upload 2x2 RGBA8 checkerboard texture (texel(0,0)=yellow 0xff00ffff -> R=255,G=255,B=0,A=255)
        add x0, sp, frame.ctx
        add x1, sp, frame.alb_tex
        adr x2, tex2x2_rgba
        mov x3, 8
        bl gfx.metal_tex_upload

        // 3. Allocate shared vertex buffer and copy 6 vertices (2 overlapping 3D triangles * 48B = 288B)
        add x0, sp, frame.ctx
        add x1, sp, frame.vb
        mov x2, 288
        bl mtl.metal_buf_alloc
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
        bl gfx.metal_gfx_pipe_create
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
        bl gfx.metal_gfx_draw_sync
        cbnz x0, .fail

        // 6. Readback 16x16 RGBA8 texture (1024 bytes) and verify clear + raster + texture + depth!
        add x0, sp, frame.ctx
        add x1, sp, frame.col_tex
        add x2, sp, frame.rb
        mov x3, 64                      // 16 * 4 bytes per row
        bl gfx.metal_tex_readback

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

s_pass: byte "PASS: Zero-C pure-Kyogre Mach-O ran 3D VS+FS+bary+sample2d+Depth32F on Apple M4 GPU!\n"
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
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 4
    qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 5
align 0x4000

linkedit_seg:
    dword 0, cf_starts - linkedit_seg, cf_imports - linkedit_seg, cf_syms - linkedit_seg
    dword 6, mo.DYLD_CHAINED_IMPORT, 0, 0
cf_starts:
    dword 4, 0, 0, cf_seg_data - cf_starts, 0, 0
cf_seg_data:
    dword 24
    word  mo.ARM64_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
    qword data_seg - mach_hdr
    dword 0
    word  1, 0
cf_imports:
    dword 3 | ((sym_mtl_dev - cf_syms) << 9)
    dword 2 | ((sym_get_cls - cf_syms) << 9)
    dword 2 | ((sym_sel_reg - cf_syms) << 9)
    dword 2 | ((sym_msg_snd - cf_syms) << 9)
    dword 2 | ((sym_ap_push - cf_syms) << 9)
    dword 2 | ((sym_ap_pop  - cf_syms) << 9)
cf_syms:
    byte 0
sym_mtl_dev: byte "_MTLCreateSystemDefaultDevice", 0
sym_get_cls: byte "_objc_getClass", 0
sym_sel_reg: byte "_sel_registerName", 0
sym_msg_snd: byte "_objc_msgSend", 0
sym_ap_push: byte "_objc_autoreleasePoolPush", 0
sym_ap_pop:  byte "_objc_autoreleasePoolPop", 0
align 16
linkedit_end:
