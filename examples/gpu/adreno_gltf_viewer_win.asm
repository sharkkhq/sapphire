// examples/gpu/adreno_gltf_viewer_win.asm — Live Windows 11 ARM64 Adreno X1-85 glTF 2.0 + TPL1 Textured PBR Viewer (.exe)
// ZERO MSVC, ZERO clang, ZERO linker, ZERO CRT, ZERO D3D12, ZERO Vulkan, ZERO DXIL, ZERO HLSL!
// 100% pure selfhosted Sapphire AArch64 assembly:
//   1. Parses an embedded multi-mesh glTF 2.0 GLB (POSITION + NORMAL + TEXCOORD_0 + 3-node scene graph)
//      via std/parse.hydro + std/json.hydro + std/scene/gltf.hydro
//   2. Encodes & round-trip parses a reusable `.kmat` PBR material via std/scene/material.hydro
//   3. Generates a 64x64 architectural emerald & copper-gold PBR tile -> QOI encode -> QOI decode
//      directly into Adreno GPU VRAM via std/image/{proc,qoi}.asm
//   4. Declares unified portable `shader vertex` + `shader fragment` shaders using `texture` + `sample2d`
//      (lowerable to BOTH `adreno_a7xx` AND `spirv10`!), lowered at assembly time into PE32+ .rdata
//   5. Drives live Qualcomm Adreno X1-85 3D hardware rasterizer (std/gpu/adreno/gfx.hydro + adreno_win32.asm):
//        - Native hardware BGRA8 (`color_swap = 1`) for zero-copy Win32 `StretchDIBits`
//        - Hardware `TILE6_3` Z32_FLOAT depth buffer shared across both glTF meshes in ONE PM4 IB1
//        - Hardware `TPL1` bilinear texture sampling (`sam.f32`) + per-pixel Blinn-Phong PBR shading
//   6. Displays a live 640x640 interactive Win32 turntable window (SPACE=pause, ESC=exit) OR renders &
//      verifies the hero frame headlessly with `--snapshot <path.ppm>`
//
// Build:
//   ./sapphire build --target aarch64 examples/gpu/adreno_gltf_viewer_win.asm -o adreno_gltf_viewer.exe
// Usage on Windows 11 ARM64:
//   adreno_gltf_viewer.exe                        (live interactive 640x640 window; SPACE=pause, ESC=exit)
//   adreno_gltf_viewer.exe --snapshot out.ppm     (headless hero-frame verify + 384x384 P6 PPM)

bits 64
org 0

import "std/abi/pe64.asm" as pe
import "std/pe64_exe.asm" as peexe
import "std/abi/win32.asm" as w32
import "std/mem.hydro" as mem
import "std/cli.hydro" as cli
import "std/os/win32_io.asm" as wio
import "std/os/win32_window.asm" as wnd
import "std/parse.hydro" as prs
import "std/json.hydro" as json
import "std/scene/material.hydro" as mat
import "std/math/math3d.hydro" as m3d
import "std/image/types.asm" as it
import "std/image/proc.hydro" as iproc
import "std/image/qoi.hydro" as qoi
import "std/scene/gltf.hydro" as gltf
import "std/image/ppm.hydro" as ppm
import "std/gpu/types.asm" as gt
import "std/gpu/mem.hydro" as gmem
import "std/gpu/adreno/pm4_regs.asm" as pm4r
import "std/gpu/adreno/a7xx_3d_regs.asm" as r3d
import "std/gpu/adreno/pm4.hydro" as pm4
import "std/gpu/adreno/compute.hydro" as adcs
import "std/gpu/adreno/cmd.hydro" as acmd
import "std/gpu/adreno/gfx.hydro" as gfx
import "std/gpu/backend/adreno_win32.asm" as gpu

// ============================================================================
// Portable Graphics Shaders: Multi-Mesh glTF Vertex + TPL1 Textured Fragment PBR
//   Vertex layout (32B): in_pos = (wx, wy, wz, u), in_col = (wnx, wny, wnz, v)
//   VPC varyings (8):    loc 0..3 = (wnx, wny, wnz, u), loc 4..7 = (v, 0, 0, 1)
// ============================================================================
shader vertex gltf_pbr_vs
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

    // Copy in_col (wnx, wny, wnz, v) before writing v0..v3 (r1 aliases v0..v3 on Adreno!)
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

shader fragment gltf_pbr_fs
    // c[0..3]:  key light dir (lx, ly, lz) in object/scene space + ambient
    // c[4..7]:  Blinn-Phong half vector (hx, hy, hz) + specular gain
    // c[8..11]: material baseColor tint (tr, tg, tb) + texture blend factor (tex_mix)
    uniform u_lx   @ 0
    uniform u_ly   @ 1
    uniform u_lz   @ 2
    uniform u_amb  @ 3
    uniform u_hx   @ 4
    uniform u_hy   @ 5
    uniform u_hz   @ 6
    uniform u_spec @ 7
    uniform u_tr   @ 8
    uniform u_tg   @ 9
    uniform u_tb   @ 10
    uniform u_tmix @ 11
    texture albedo @ 0

    // Interpolate world normal (nx,ny,nz) and UV (u,v) via hardware VPC barycentrics
    v4 = bary(0)
    v5 = bary(1)
    v6 = bary(2)
    v7 = bary(3)
    v8 = bary_last(4)

    // Hardware Adreno TPL1 bilinear 2D texture sample -> v16..v19 (R, G, B, A)
    (v16, v17, v18, v19) = sample2d(albedo, v7, v8)

    // Blend texture albedo with per-mesh material baseColor: base = lerp(tint, tex * tint, u_tmix)
    v20 = u_tr
    v21 = u_tg
    v22 = u_tb
    v23 = u_tmix
    v24 = 1.0
    v25 = fsub(v24, v23)                // 1 - tmix

    // channel = tint * (1 - tmix) + (tex * tint) * tmix = tint * (1 - tmix + tex * tmix)
    v16 = fma(v16, v23, v25)
    v17 = fma(v17, v23, v25)
    v18 = fma(v18, v23, v25)
    v16 = fmul(v16, v20)
    v17 = fmul(v17, v21)
    v18 = fmul(v18, v22)

    // Normalize interpolated normal N = (v4, v5, v6)
    v9  = fmul(v4, v4)
    v9  = fma(v5, v5, v9)
    v9  = fma(v6, v6, v9)
    v10 = 0.0001
    v9  = fadd(v9, v10)
    v9  = frsq(v9)
    v4  = fmul(v4, v9)
    v5  = fmul(v5, v9)
    v6  = fmul(v6, v9)

    // Diffuse: ndl = max(dot(N, L), 0.0)
    v10 = u_lx
    v11 = u_ly
    v12 = u_lz
    v13 = fmul(v4, v10)
    v13 = fma(v5, v11, v13)
    v13 = fma(v6, v12, v13)
    v14 = 0.0
    v13 = fmax(v13, v14)

    // Specular: ndh^16 * u_spec (warm metallic sheen)
    v10 = u_hx
    v11 = u_hy
    v12 = u_hz
    v15 = fmul(v4, v10)
    v15 = fma(v5, v11, v15)
    v15 = fma(v6, v12, v15)
    v15 = fmax(v15, v14)
    v15 = fmul(v15, v15)
    v15 = fmul(v15, v15)
    v15 = fmul(v15, v15)
    v15 = fmul(v15, v15)
    v10 = u_spec
    v15 = fmul(v15, v10)
    if f32 v13 <= v14 then
        v15 = 0.0                       // mask specular on backfacing unlit surfaces
    end

    // Combine ambient + diffuse + tinted metallic specular, clamp to [0, 1]
    v11 = u_amb
    v12 = 0.92
    v13 = fma(v13, v12, v11)

    v14 = 0.45
    v26 = fmul(v15, v14)                // soft albedo-tinted specular + white highlight
    v0  = fma(v16, v13, v15)
    v1  = fma(v17, v13, v15)
    v2  = fma(v18, v13, v26)

    v10 = 1.0
    v0  = fmin(v0, v10)
    v1  = fmin(v1, v10)
    v2  = fmin(v2, v10)
    v3  = 1.0
    end_shader
end

// ============================================================================
// Constants
// ============================================================================
RT_W       = 384
RT_H       = 384
WIN_W      = 640
WIN_H      = 640
RT_PIXELS  = RT_W * RT_H
RT_BYTES   = RT_PIXELS * 4
RGB_BYTES  = RT_PIXELS * 3
TEX_W      = 64
TEX_H      = 64
TEX_BYTES  = TEX_W * TEX_H * 4
SLAB_BYTES = 2 * 1024 * 1024            // 2 MiB GPU slab (color + Z32 + tex + shaders + meshes + IB1)
BG_BGRA    = 0xff10161e                 // BGRA8: B=0x1e, G=0x16, R=0x10, A=0xff -> dark slate #10161e
Z_CLEAR    = 0x3f800000                 // 1.0f

struct ViewerApp
    snap_path:  u64
    qoi_bytes:  u64
    scratch:    u64                     // 64 KiB vmem_alloc scratch: +0=GltfAsset, +12288=vtmp, +16384=raw_tex, +32768=qoi_buf
    angle_f32:  f32
    prev_t_f32: f32
    paused:     u32
    space_prev: u32
end

SCR_ASSET   = 0
SCR_VTMP    = 12288
SCR_RAW_TEX = 16384
SCR_QOI_BUF = 32768
SCR_BYTES   = 65536

// ============================================================================
// PE32+ ARM64 Headers (RVA == FileOffset across .text, .rdata, .data)
// ============================================================================
emit peexe.headers(machine=pe.IMAGE_FILE_MACHINE_ARM64, entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=DATA_VSIZE, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)

// ============================================================================
// .text Section
// ============================================================================
text_start:

emit mem.text
emit cli.text
emit wio.text
emit wnd.text
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
emit mat.text
emit m3d.text
emit iproc.text
emit qoi.text
emit gltf.text
emit ppm.text
emit gmem.text
emit pm4.text
emit adcs.text
emit acmd.text
emit gfx.text
emit gpu.text

// pack_gltf_tex_verts(x0=GltfVertex* src, w1=count, x2=Mat4* world, x3=void* dst_32b)
// Transforms glTF positions/normals into scene space and packs 32B GPU vertices:
//   (wx, wy, wz, u, wnx, wny, wnz, v)
align 4
pack_gltf_tex_verts:
    frame save x29, x30, x19..x23, locals(nmat: u8[48], p3: u8[16], n3: u8[16]) align 16
        mov x19, x0                     // src GltfVertex*
        mov w20, w1                     // count
        mov x21, x2                     // world Mat4*
        mov x22, x3                     // dst 32B*
        mov w23, 0

        add x0, sp, frame.nmat
        mov x1, x21
        bl m3d.mat3_normal_from_mat4

.pv_lp:
        cmp w23, w20
        b.hs .pv_done

        // Transform position: world * (px, py, pz, 1) -> p3
        add x0, sp, frame.p3
        mov x1, x21
        mov x2, x19                     // &src->px
        bl m3d.mat4_transform_point3

        // Transform normal: nmat * (nx, ny, nz) -> n3, then normalize
        add x0, sp, frame.n3
        add x1, sp, frame.nmat
        add x2, x19, gltf.GltfVertex.nx
        bl m3d.mat3_transform_vec3

        ldr s0, [sp, frame.n3 + 0]
        ldr s1, [sp, frame.n3 + 4]
        ldr s2, [sp, frame.n3 + 8]
        fmul s3, s0, s0
        fmadd s3, s1, s1, s3
        fmadd s3, s2, s2, s3
        movi w9, 0x38d1b717             // 1e-4f
        fmov s4, w9
        fadd s3, s3, s4
        fsqrt s3, s3
        movi w9, 0x3f800000             // 1.0f
        fmov s4, w9
        fdiv s3, s4, s3
        fmul s0, s0, s3
        fmul s1, s1, s3
        fmul s2, s2, s3

        // Store 32B GPU vertex: (wx, wy, wz, u, wnx, wny, wnz, v)
        ldr w4, [sp, frame.p3 + 0]
        ldr w5, [sp, frame.p3 + 4]
        ldr w6, [sp, frame.p3 + 8]
        ldr w7, [x19, gltf.GltfVertex.u]
        str w4, [x22, 0]
        str w5, [x22, 4]
        str w6, [x22, 8]
        str w7, [x22, 12]
        str s0, [x22, 16]
        str s1, [x22, 20]
        str s2, [x22, 24]
        ldr w7, [x19, gltf.GltfVertex.v]
        str w7, [x22, 28]

        add x19, x19, gltf.GltfVertex.SIZE
        add x22, x22, 32
        add w23, w23, 1
        b .pv_lp
.pv_done:
    end
    ret

// normalize3_store(x0=dst3*, s0=x, s1=y, s2=z)
align 4
normalize3_store:
    fmul s3, s0, s0
    fmadd s3, s1, s1, s3
    fmadd s3, s2, s2, s3
    movi w9, 0x38d1b717                 // 1e-4f
    fmov s4, w9
    fadd s3, s3, s4
    fsqrt s3, s3
    movi w9, 0x3f800000
    fmov s4, w9
    fdiv s3, s4, s3
    fmul s0, s0, s3
    fmul s1, s1, s3
    fmul s2, s2, s3
    str s0, [x0, 0]
    str s1, [x0, 4]
    str s2, [x0, 8]
    ret

// render_gpu_frame(s0 = turntable_yaw_rad) -> x0 = 0 on ok, negative on error
align 4
render_gpu_frame:
    frame save x29, x30, x19..x24, locals(ang: f32) align 16
        str s0, [sp, frame.ang]

        // 1. Compute turntable MVP = VP * rot_y(yaw) * rot_x(pitch)
        addr x0, g_vs_consts
        addr x1, g_mat_m
        addr x2, g_mat_vp
        ldr s0, [sp, frame.ang]
        addr x9, f_pitch
        ldr s1, [x9]
        bl m3d.mat4_spin_mvp

        // Rotate key light & view vector into scene space by inverse yaw (-yaw) so lighting stays studio-fixed!
        ldr s0, [sp, frame.ang]
        fneg s0, s0
        bl m3d.sincos_f32               // s0=sin(-y), s1=cos(-y)
        addr x9, f_light_cam
        ldr s2, [x9, 0]                 // lx0
        ldr s3, [x9, 4]                 // ly0
        ldr s4, [x9, 8]                 // lz0
        fmul s5, s2, s1
        fmadd s5, s4, s0, s5            // lx' = lx0*cos + lz0*sin
        fmul s6, s4, s1
        fmsub s6, s2, s0, s6            // lz' = lz0*cos - lx0*sin

        // Store normalized scene-space light L -> g_fs_ped[0..2] & g_fs_gem[0..2]
        addr x0, g_fs_ped
        fmov s7, s0                     // save sin(-y)
        fmov s16, s1                    // save cos(-y)
        fmov s0, s5
        fmov s1, s3
        fmov s2, s6
        bl normalize3_store

        // View direction V = R_y(-yaw) * (0, 0.14, 0.99), Half vector H = normalize(L + V)
        addr x9, f_view_cam
        ldr s2, [x9, 0]                 // vx0 = 0
        ldr s3, [x9, 4]                 // vy0 = 0.14
        ldr s4, [x9, 8]                 // vz0 = 0.99
        fmul s5, s2, s16
        fmadd s5, s4, s7, s5            // vx'
        fmul s6, s4, s16
        fmsub s6, s2, s7, s6            // vz'

        addr x9, g_fs_ped
        ldr s0, [x9, 0]
        ldr s1, [x9, 4]
        ldr s2, [x9, 8]
        fadd s0, s0, s5
        fadd s1, s1, s3
        fadd s2, s2, s6
        add x0, x9, 16                  // g_fs_ped[4..6] = H
        bl normalize3_store

        // Copy L & H into g_fs_gem[0..6]
        addr x9, g_fs_ped
        addr x10, g_fs_gem
        ldr x0, [x9, 0]
        str x0, [x10, 0]
        ldr w0, [x9, 8]
        str w0, [x10, 8]
        ldr x0, [x9, 16]
        str x0, [x10, 16]
        ldr w0, [x9, 24]
        str w0, [x10, 24]

        // 2. Clear color RT (BGRA8 dark slate) & Z32 depth buffer (1.0f)
        addr x0, g_b_color
        mov x1, 0
        movi w2, BG_BGRA
        movi x3, RT_PIXELS
        bl gmem.buf_fill_u32

        addr x0, g_b_depth
        mov x1, 0
        movi w2, Z_CLEAR
        movi x3, RT_PIXELS
        bl gmem.buf_fill_u32

        // 3. Build single PM4 IB1 with TWO hardware-textured PBR draws sharing Z32 depth!
        addr x19, g_pm4
        mov x0, x19
        addr x9, g_b_ib1
        ldr x1, [x9, gt.GpuBuffer.cpu_va]
        mov x2, 3072
        bl pm4.init

        addr x9, g_b_ib1
        ldr x20, [x9, gt.GpuBuffer.gpu_va]
        add x20, x20, 12288             // timestamp scratch @ IB1 + 12288

        mov x0, x19
        mov w1, pm4r.RB_DONE_TS
        mov x2, x20
        bl pm4.emit_event_write7_alwayson
        cbz x0, .rgf_err

        // Populate common GfxDrawDesc + GfxDrawExt (color_swap=1 BGRA8, 8 varyings, 1 TPL1 texture!)
        addr x21, g_draw
        mov x0, x21
        mov x1, gfx.GfxDrawDesc.SIZE
        bl mem.zero

        addr x9, g_b_color
        ldr x0, [x9, gt.GpuBuffer.gpu_va]
        str x0, [x21, gfx.GfxDrawDesc.color_gpu_va]
        mov w0, RT_W * 4
        str w0, [x21, gfx.GfxDrawDesc.color_pitch]
        mov w0, RT_W
        str w0, [x21, gfx.GfxDrawDesc.width]
        mov w0, RT_H
        str w0, [x21, gfx.GfxDrawDesc.height]
        mov w0, RT_W * 4
        str w0, [x21, gfx.GfxDrawDesc.depth_pitch]
        addr x9, g_b_depth
        ldr x0, [x9, gt.GpuBuffer.gpu_va]
        str x0, [x21, gfx.GfxDrawDesc.depth_gpu_va]

        addr x9, g_b_vs
        ldr x0, [x9, gt.GpuBuffer.gpu_va]
        str x0, [x21, gfx.GfxDrawDesc.vs_gpu_va]
        mov w0, vs_bin.INSTRLEN
        str w0, [x21, gfx.GfxDrawDesc.vs_instrlen]
        mov w0, vs_bin.FULLREGS
        str w0, [x21, gfx.GfxDrawDesc.vs_full_regs]
        mov w0, vs_bin.CONSTVEC4S
        str w0, [x21, gfx.GfxDrawDesc.vs_const_vec4s]
        mov w0, 4
        str w0, [x21, gfx.GfxDrawDesc.vs_const_upload_vec4s]
        addr x0, g_vs_consts
        str x0, [x21, gfx.GfxDrawDesc.vs_consts_ptr]

        addr x9, g_b_fs
        ldr x0, [x9, gt.GpuBuffer.gpu_va]
        str x0, [x21, gfx.GfxDrawDesc.fs_gpu_va]
        mov w0, fs_bin.INSTRLEN
        str w0, [x21, gfx.GfxDrawDesc.fs_instrlen]
        movi w0, fs_bin.FULLREGS | (fs_bin.BRANCHSTACK << 16)
        str w0, [x21, gfx.GfxDrawDesc.fs_full_regs]
        mov w0, fs_bin.CONSTVEC4S
        str w0, [x21, gfx.GfxDrawDesc.fs_const_vec4s]
        mov w0, 3                       // 3 vec4s (L+amb, H+spec, tint+tmix)
        str w0, [x21, gfx.GfxDrawDesc.fs_const_upload_vec4s]
        mov w0, 32
        str w0, [x21, gfx.GfxDrawDesc.vb_stride]
        str wzr, [x21, gfx.GfxDrawDesc.cull_mode]

        addr x22, g_texd
        addr x9, g_b_tex
        ldr x0, [x9, gt.GpuBuffer.gpu_va]
        str x0, [x22, gfx.GfxTexDesc.gpu_va]
        mov w0, TEX_W
        str w0, [x22, gfx.GfxTexDesc.width]
        mov w0, TEX_H
        str w0, [x22, gfx.GfxTexDesc.height]
        mov w0, TEX_W * 4
        str w0, [x22, gfx.GfxTexDesc.pitch]
        mov w0, r3d.A6XX_TEX_LINEAR
        str w0, [x22, gfx.GfxTexDesc.filter]
        mov w0, r3d.A6XX_TEX_REPEAT
        str w0, [x22, gfx.GfxTexDesc.wrap]
        str wzr, [x22, gfx.GfxTexDesc.pad0]

        addr x23, g_ext
        mov w0, 8
        str w0, [x23, gfx.GfxDrawExt.num_varyings]
        mov w0, 2
        str w0, [x23, gfx.GfxDrawExt.num_attrs]
        mov w0, 1                       // color_swap = 1 (BGRA8 for native Win32 StretchDIBits!)
        str w0, [x23, gfx.GfxDrawExt.color_swap]
        mov w0, 1
        str w0, [x23, gfx.GfxDrawExt.tex_count]
        str x22, [x23, gfx.GfxDrawExt.tex_ptr]
        addr x9, g_b_ib1
        ldr x0, [x9, gt.GpuBuffer.cpu_va]
        add x0, x0, 12288
        add x0, x0, 64                  // 64B-aligned TPL1 descriptor scratch (320B)
        str x0, [x23, gfx.GfxDrawExt.desc_cpu_va]
        ldr x0, [x9, gt.GpuBuffer.gpu_va]
        add x0, x0, 12288
        add x0, x0, 64
        str x0, [x23, gfx.GfxDrawExt.desc_gpu_va]

        // Draw 1: glTF PedestalNode (textured QOI emerald/copper-gold architectural tile + .kmat tint)
        addr x0, g_fs_ped
        str x0, [x21, gfx.GfxDrawDesc.fs_consts_ptr]
        addr x9, g_b_vb_ped
        ldr x0, [x9, gt.GpuBuffer.gpu_va]
        str x0, [x21, gfx.GfxDrawDesc.vb_gpu_va]
        addr x9, g_cnt_ped
        ldr w0, [x9, 0]
        lsl w0, w0, 5
        str w0, [x21, gfx.GfxDrawDesc.vb_size]
        ldr w0, [x9, 4]
        str w0, [x21, gfx.GfxDrawDesc.vertex_count]
        addr x9, g_b_ib_ped
        ldr x0, [x9, gt.GpuBuffer.gpu_va]
        str x0, [x21, gfx.GfxDrawDesc.ib_gpu_va]

        mov x0, x19
        mov x1, x21
        mov x2, x23
        bl gfx.emit_draw_ex
        cbz x0, .rgf_err

        // Draw 2: glTF GemNode (faceted metallic BrushedGold octahedron floating above pedestal)
        addr x0, g_fs_gem
        str x0, [x21, gfx.GfxDrawDesc.fs_consts_ptr]
        addr x9, g_b_vb_gem
        ldr x0, [x9, gt.GpuBuffer.gpu_va]
        str x0, [x21, gfx.GfxDrawDesc.vb_gpu_va]
        addr x9, g_cnt_gem
        ldr w0, [x9, 0]
        lsl w0, w0, 5
        str w0, [x21, gfx.GfxDrawDesc.vb_size]
        ldr w0, [x9, 4]
        str w0, [x21, gfx.GfxDrawDesc.vertex_count]
        addr x9, g_b_ib_gem
        ldr x0, [x9, gt.GpuBuffer.gpu_va]
        str x0, [x21, gfx.GfxDrawDesc.ib_gpu_va]

        mov x0, x19
        mov x1, x21
        mov x2, x23
        bl gfx.emit_draw_ex
        cbz x0, .rgf_err

        mov x0, x19
        mov w1, pm4r.RB_DONE_TS
        add x2, x20, 8
        bl pm4.emit_event_write7_alwayson
        cbz x0, .rgf_err

        mov x0, x19
        bl pm4.emit_wait_mem_writes
        mov x0, x19
        bl pm4.emit_wait_for_idle
        dsb sy

        // 4. Submit IB1 to Adreno X1-85 via Windows 11 D3DKMT & sync host cache
        mov x0, x19
        bl pm4.len_bytes
        mov x24, x0

        addr x1, g_cmd
        addr x9, g_b_ib1
        ldr x0, [x9, gt.GpuBuffer.gpu_va]
        str x0, [x1, gt.GpuCmdBuf.ib_gpu_va]
        ldr x0, [x9, gt.GpuBuffer.cpu_va]
        str x0, [x1, gt.GpuCmdBuf.ib_cpu_va]
        mov x0, 12288
        str x0, [x1, gt.GpuCmdBuf.ib_cap_bytes]
        str x24, [x1, gt.GpuCmdBuf.cursor_bytes]
        mov w0, 1
        str w0, [x1, gt.GpuCmdBuf.dispatch_count]
        str wzr, [x1, gt.GpuCmdBuf.flags]
        str wzr, [x1, gt.GpuCmdBuf.err]

        addr x0, g_dev
        addr x2, g_fence
        bl gpu.submit
        cbnz x0, .rgf_ret

        addr x0, g_dev
        addr x1, g_fence
        bl gpu.wait
        cbnz x0, .rgf_ret

        addr x0, g_dev
        addr x1, g_slab
        mov x2, 0
        mov x3, 0
        bl gpu.slab_sync_host
        mov x0, 0
        b .rgf_ret
.rgf_err:
        mov x0, -1
.rgf_ret:
    end
    ret

// ============================================================================
// Main Entry Point
// ============================================================================
align 4
main_entry:
    frame save x29, x30, x19..x26, locals(ppm_hdr: u8[32]) align 16
        addr x19, g_app
        addr x20, g_con

        // 1. Console I/O & CLI `--snapshot <path.ppm>` parsing
        mov x0, x20
        bl wio.con_init
        bl wio.get_cmdline
        addr x1, s_flag_snap
        addr x2, g_snap_buf
        mov x3, 256
        bl cli.cmdline_find_flag
        str x0, [x19, ViewerApp.snap_path]

        // 2. Allocate 64 KiB CPU scratch (GltfAsset + vtmp + raw_tex + qoi_buf) & parse embedded GLB 2.0
        movi x0, SCR_BYTES
        bl wio.vmem_alloc
        cbnz x0, .scr_ok
        mov x3, -1
        addr x2, s_st_glb
        b .fail
.scr_ok:
        str x0, [x19, ViewerApp.scratch]

        addr x0, glb_asset
        movi x1, glb_asset_end - glb_asset
        ldr x2, [x19, ViewerApp.scratch]
        bl gltf.parse_glb
        cbnz x0, .glb_ok
        mov x3, -1
        addr x2, s_st_glb
        b .fail
.glb_ok:
        // Encode & round-trip parse reusable `.kmat` PBR material for pedestal
        addr x0, ped_kmat_txt
        movi x1, ped_kmat_txt_end - ped_kmat_txt
        addr x2, g_ped_mat
        bl mat.parse_text
        cbnz x0, .kmat_txt_ok
        mov x3, -2
        addr x2, s_st_kmat
        b .fail
.kmat_txt_ok:
        addr x0, g_kmat_bin
        mov x1, 256
        addr x2, g_ped_mat
        mov w3, 1
        bl mat.pack_kmat
        cbnz x0, .kmat_wr_ok
        mov x3, -3
        addr x2, s_st_kmat
        b .fail
.kmat_wr_ok:
        mov x1, x0
        addr x0, g_kmat_bin
        addr x2, g_ped_mat
        mov w3, 1
        bl mat.parse_kmat
        cmp x0, 1
        b.eq .kmat_ok
        mov x3, -4
        addr x2, s_st_kmat
        b .fail
.kmat_ok:
        // 3. Generate 64x64 procedural PBR tile -> QOI encode (round-trip decoded into GPU VRAM later!)
        ldr x0, [x19, ViewerApp.scratch]
        add x0, x0, SCR_RAW_TEX
        mov w1, TEX_W
        mov w2, TEX_H
        bl iproc.generate_pbr_tile
        cbnz x0, .gen_ok
        mov x3, -1
        addr x2, s_st_img
        b .fail
.gen_ok:
        addr x0, g_imged
        mov x1, it.EncodeDesc.SIZE
        bl mem.zero
        str xzr, [x19, ViewerApp.qoi_bytes]
        addr x10, g_imged
        ldr x9, [x19, ViewerApp.scratch]
        add x11, x9, SCR_RAW_TEX
        str x11, [x10, it.EncodeDesc.src]
        add x11, x9, SCR_QOI_BUF
        str x11, [x10, it.EncodeDesc.dst]
        movi x11, 24576
        str x11, [x10, it.EncodeDesc.dst_capacity]
        add x11, x19, ViewerApp.qoi_bytes
        str x11, [x10, it.EncodeDesc.out_bytes]
        mov w11, TEX_W
        str w11, [x10, it.EncodeDesc.width]
        mov w11, TEX_H
        str w11, [x10, it.EncodeDesc.height]
        mov w11, it.FMT_RGBA8
        str w11, [x10, it.EncodeDesc.src_format]
        mov x0, x10
        bl qoi.encode
        cbz w0, .qoi_ok
        mov x3, -2
        addr x2, s_st_img
        b .fail
.qoi_ok:

        // 4. Resolve glTF scene graph transforms & extract + pack textured GPU vertices for both meshes
        ldr x0, [x19, ViewerApp.scratch]
        mov w1, 1                       // Node 1: GemNode
        addr x2, g_mat_gem
        bl gltf.node_world_matrix
        cbnz x0, .gem_m_ok
        mov x3, -5
        addr x2, s_st_glb
        b .fail
.gem_m_ok:
        ldr x0, [x19, ViewerApp.scratch]
        mov w1, 0                       // Primitive 0: OctaGem
        add x2, x0, SCR_VTMP
        mov w3, 64
        addr x4, g_idx_gem
        mov w5, 64
        addr x6, g_cnt_gem
        bl gltf.extract_primitive
        cbnz x0, .gem_e_ok
        mov x3, -6
        addr x2, s_st_glb
        b .fail
.gem_e_ok:
        ldr x0, [x19, ViewerApp.scratch]
        add x0, x0, SCR_VTMP
        addr x9, g_cnt_gem
        ldr w1, [x9, 0]
        addr x2, g_mat_gem
        addr x3, g_av_gem
        bl pack_gltf_tex_verts

        ldr x0, [x19, ViewerApp.scratch]
        mov w1, 2                       // Node 2: PedestalNode
        addr x2, g_mat_ped
        bl gltf.node_world_matrix
        cbnz x0, .ped_m_ok
        mov x3, -7
        addr x2, s_st_glb
        b .fail
.ped_m_ok:
        ldr x0, [x19, ViewerApp.scratch]
        mov w1, 1                       // Primitive 1: Pedestal
        add x2, x0, SCR_VTMP
        mov w3, 64
        addr x4, g_idx_ped
        mov w5, 64
        addr x6, g_cnt_ped
        bl gltf.extract_primitive
        cbnz x0, .ped_e_ok
        mov x3, -8
        addr x2, s_st_glb
        b .fail
.ped_e_ok:
        ldr x0, [x19, ViewerApp.scratch]
        add x0, x0, SCR_VTMP
        addr x9, g_cnt_ped
        ldr w1, [x9, 0]
        addr x2, g_mat_ped
        addr x3, g_av_ped
        bl pack_gltf_tex_verts

        // 5. Compute camera VP matrix via std/math/math3d.hydro + prepare per-mesh PBR material uniforms
        addr x0, g_mat_p
        addr x9, f_cam_proj
        ldr s0, [x9, 0]                 // fovy
        ldr s1, [x9, 4]                 // aspect
        ldr s2, [x9, 8]                 // near
        ldr s3, [x9, 12]                // far
        bl m3d.mat4_perspective_rh_zo

        addr x0, g_mat_v
        addr x1, f_cam_eye
        addr x2, f_cam_tgt
        addr x3, f_cam_up
        bl m3d.mat4_look_at_rh

        addr x0, g_mat_vp
        addr x1, g_mat_p
        addr x2, g_mat_v
        bl m3d.mat4_mul

        // Pedestal FS uniforms: amb=0.22, spec=0.55, tint from round-tripped `.kmat`, tmix=1.0 (full TPL1 tile!)
        addr x9, g_fs_ped
        addr x10, f_ped_params
        ldr w0, [x10, 0]
        str w0, [x9, 12]                // u_amb
        ldr w0, [x10, 4]
        str w0, [x9, 28]                // u_spec
        ldr w0, [x10, 8]
        str w0, [x9, 44]                // u_tmix
        addr x10, g_ped_mat
        ldr w0, [x10, mat.MaterialPbr.base_r]
        str w0, [x9, 32]
        ldr w0, [x10, mat.MaterialPbr.base_g]
        str w0, [x9, 36]
        ldr w0, [x10, mat.MaterialPbr.base_b]
        str w0, [x9, 40]

        // Gem FS uniforms: amb=0.26, spec=0.95, tint from GLB material[0] (BrushedGold), tmix=0.40
        addr x9, g_fs_gem
        addr x10, f_gem_params
        ldr w0, [x10, 0]
        str w0, [x9, 12]                // u_amb
        ldr w0, [x10, 4]
        str w0, [x9, 28]                // u_spec
        ldr w0, [x10, 8]
        str w0, [x9, 44]                // u_tmix
        ldr x10, [x19, ViewerApp.scratch]
        movi x11, gltf.GltfAsset.materials
        add x10, x10, x11
        ldr w0, [x10, mat.MaterialPbr.base_r]
        str w0, [x9, 32]
        ldr w0, [x10, mat.MaterialPbr.base_g]
        str w0, [x9, 36]
        ldr w0, [x10, mat.MaterialPbr.base_b]
        str w0, [x9, 40]

        // 6. Open Qualcomm Adreno X1-85 via Windows 11 D3DKMT & allocate 2 MiB GPU slab
        addr x0, g_dev
        bl gpu.dev_open
        cbz x0, .gpu_open_ok
        mov x3, x0
        addr x2, s_st_gpu
        b .fail
.gpu_open_ok:
        addr x0, g_dev
        movi x1, SLAB_BYTES
        mov w2, 0
        addr x3, g_slab
        bl gpu.slab_alloc
        cbz x0, .slab_ok
        mov x3, x0
        addr x2, s_st_slab
        b .fail
.slab_ok:
        addr x0, g_arena
        addr x1, g_slab
        bl gmem.arena_init

        // Suballocate color RT, Z32 depth RT, 64x64 texture, VS, FS, 2x VB/IB, and IB1+desc scratch
        addr x0, g_arena
        movi x1, RT_BYTES
        movi x2, 4096
        mov w3, 0
        addr x4, g_b_color
        bl gmem.arena_alloc
        cbnz x0, .arena_fail

        addr x0, g_arena
        movi x1, RT_BYTES
        movi x2, 4096
        mov w3, 0
        addr x4, g_b_depth
        bl gmem.arena_alloc
        cbnz x0, .arena_fail

        addr x0, g_arena
        movi x1, TEX_BYTES
        movi x2, 4096
        mov w3, 0
        addr x4, g_b_tex
        bl gmem.arena_alloc
        cbnz x0, .arena_fail

        addr x0, g_arena
        mov x1, 4096
        mov x2, 128
        mov w3, 0
        addr x4, g_b_vs
        bl gmem.arena_alloc
        cbnz x0, .arena_fail

        addr x0, g_arena
        mov x1, 8192
        mov x2, 128
        mov w3, 0
        addr x4, g_b_fs
        bl gmem.arena_alloc
        cbnz x0, .arena_fail

        addr x0, g_arena
        mov x1, 2048
        mov x2, 64
        mov w3, 0
        addr x4, g_b_vb_ped
        bl gmem.arena_alloc
        cbnz x0, .arena_fail

        addr x0, g_arena
        mov x1, 256
        mov x2, 64
        mov w3, 0
        addr x4, g_b_ib_ped
        bl gmem.arena_alloc
        cbnz x0, .arena_fail

        addr x0, g_arena
        mov x1, 2048
        mov x2, 64
        mov w3, 0
        addr x4, g_b_vb_gem
        bl gmem.arena_alloc
        cbnz x0, .arena_fail

        addr x0, g_arena
        mov x1, 256
        mov x2, 64
        mov w3, 0
        addr x4, g_b_ib_gem
        bl gmem.arena_alloc
        cbnz x0, .arena_fail

        addr x0, g_arena
        movi x1, 16384
        mov x2, 256
        mov w3, 0
        addr x4, g_b_ib1
        bl gmem.arena_alloc
        cbz x0, .arena_ok
.arena_fail:
        mov x3, x0
        addr x2, s_st_slab
        b .teardown_err_msg
.arena_ok:
        // 7. Decode QOI directly into Adreno GPU VRAM & verify bit-exact round-trip!
        addr x0, g_imgdd
        mov x1, it.DecodeDesc.SIZE
        bl mem.zero
        addr x10, g_imgdd
        ldr x9, [x19, ViewerApp.scratch]
        add x11, x9, SCR_QOI_BUF
        str x11, [x10, it.DecodeDesc.src]
        ldr x11, [x19, ViewerApp.qoi_bytes]
        str x11, [x10, it.DecodeDesc.src_len]
        addr x9, g_b_tex
        ldr x11, [x9, gt.GpuBuffer.cpu_va]
        str x11, [x10, it.DecodeDesc.dst]
        movi x11, TEX_BYTES
        str x11, [x10, it.DecodeDesc.dst_capacity]
        addr x11, g_imginfo
        str x11, [x10, it.DecodeDesc.info_out]
        mov w11, it.FMT_RGBA8
        str w11, [x10, it.DecodeDesc.desired_format]
        mov x0, x10
        bl qoi.decode
        cbz w0, .qoi_dec_ok
        mov x3, -3
        addr x2, s_st_img
        b .teardown_err_msg
.qoi_dec_ok:
        ldr x0, [x19, ViewerApp.scratch]
        add x0, x0, SCR_RAW_TEX
        addr x9, g_b_tex
        ldr x1, [x9, gt.GpuBuffer.cpu_va]
        movi x2, TEX_BYTES
        bl mem.eq
        cbnz x0, .qoi_eq_ok
        mov x3, -4
        addr x2, s_st_img
        b .teardown_err_msg
.qoi_eq_ok:
        // Upload VS, FS, and both glTF meshes (VB + IB) into GPU VRAM
        addr x9, g_b_vs
        ldr x0, [x9, gt.GpuBuffer.cpu_va]
        addr x1, vs_bin
        mov x2, vs_bin.SIZE
        bl mem.copy

        addr x9, g_b_fs
        ldr x0, [x9, gt.GpuBuffer.cpu_va]
        addr x1, fs_bin
        mov x2, fs_bin.SIZE
        bl mem.copy

        addr x9, g_b_vb_ped
        ldr x0, [x9, gt.GpuBuffer.cpu_va]
        addr x1, g_av_ped
        addr x10, g_cnt_ped
        ldr w2, [x10, 0]
        lsl x2, x2, 5
        bl mem.copy

        addr x9, g_b_ib_ped
        ldr x0, [x9, gt.GpuBuffer.cpu_va]
        addr x1, g_idx_ped
        addr x10, g_cnt_ped
        ldr w2, [x10, 4]
        lsl x2, x2, 2
        bl mem.copy

        addr x9, g_b_vb_gem
        ldr x0, [x9, gt.GpuBuffer.cpu_va]
        addr x1, g_av_gem
        addr x10, g_cnt_gem
        ldr w2, [x10, 0]
        lsl x2, x2, 5
        bl mem.copy

        addr x9, g_b_ib_gem
        ldr x0, [x9, gt.GpuBuffer.cpu_va]
        addr x1, g_idx_gem
        addr x10, g_cnt_gem
        ldr w2, [x10, 4]
        lsl x2, x2, 2
        bl mem.copy

        // Branch on `--snapshot <path.ppm>` vs Live Interactive Win32 Window
        ldr x9, [x19, ViewerApp.snap_path]
        cbz x9, .live_mode

        // ---- Headless Hero-Frame Verification + PPM Snapshot Mode ----
        addr x9, f_hero_yaw
        ldr s0, [x9]
        bl render_gpu_frame
        cbz x0, .snap_ren_ok
        mov x3, x0
        addr x2, s_st_sub
        b .teardown_err_msg
.snap_ren_ok:
        addr x0, g_dev
        bl gpu.exec_state
        cmp x0, 1
        b.eq .snap_active
        mov x3, x0
        addr x2, s_st_ver
        b .teardown_err_msg
.snap_active:
        // Verify rendered BGRA8 color pixels, Z32 depth pixels, emerald & copper-gold TPL1 texels!
        addr x9, g_b_color
        ldr x10, [x9, gt.GpuBuffer.cpu_va]
        addr x9, g_b_depth
        ldr x11, [x9, gt.GpuBuffer.cpu_va]
        movi w12, BG_BGRA
        movi w13, Z_CLEAR
        mov x21, 0                      // fg color pixels
        mov x22, 0                      // depth pixels
        mov x23, 0                      // emerald pixels (G > R + 12)
        mov x24, 0                      // warm gold/copper pixels (R > G + 12)
        movi x14, RT_PIXELS
.v_lp:
        ldr w0, [x10], 4
        ldr w1, [x11], 4
        cmp w1, w13
        cinc x22, x22, ne
        cmp w0, w12
        b.eq .v_nx
        add x21, x21, 1
        // BGRA8: B=[7:0], G=[15:8], R=[23:16]
        ubfx w2, w0, 16, 8              // R
        ubfx w3, w0, 8, 8               // G
        add w4, w2, 12
        cmp w3, w4
        b.ls .v_not_em
        add x23, x23, 1
        b .v_nx
.v_not_em:
        add w4, w3, 12
        cmp w2, w4
        b.ls .v_nx
        add x24, x24, 1
.v_nx:
        subs x14, x14, 1
        b.ne .v_lp

        movi x9, 20000
        cmp x21, x9
        b.lo .snap_vfail
        cmp x21, x22
        b.ne .snap_vfail
        cmp x23, 2000
        b.lo .snap_vfail
        cmp x24, 4000
        b.lo .snap_vfail

        // Pack BGRA8 -> RGB24 P6 PPM via std/image/ppm.hydro (`is_bgra = 1`) and write to `--snapshot` path!
        movi x0, RGB_BYTES
        bl wio.vmem_alloc
        mov x25, x0
        cbnz x25, .vmem_ok
        mov x3, -1
        addr x2, s_st_ppm
        b .teardown_err_msg
.vmem_ok:
        mov x0, x25
        addr x9, g_b_color
        ldr x1, [x9, gt.GpuBuffer.cpu_va]
        mov w2, RT_W
        mov w3, RT_H
        mov w4, RT_W * 4
        mov w5, 1                       // is_bgra = 1!
        mov w6, 0
        bl ppm.pack_rgba8

        add x0, sp, frame.ppm_hdr
        mov w1, RT_W
        mov w2, RT_H
        bl ppm.write_header
        mov x2, x0
        ldr x0, [x19, ViewerApp.snap_path]
        add x1, sp, frame.ppm_hdr
        mov x3, x25
        movi x4, RGB_BYTES
        bl wio.file_write_two
        mov x26, x0

        mov x0, x25
        bl wio.vmem_free

        cbnz x26, .snap_ok_msg
        mov x3, -2
        addr x2, s_st_ppm
        b .teardown_err_msg
.snap_vfail:
        mov x3, x21
        addr x2, s_st_ver
        b .teardown_err_msg
.snap_ok_msg:
        mov x0, x20
        addr x1, s_snap_ok
        bl wio.con_puts
        b .teardown_ok

        // ---- Live Interactive 640x640 Win32 Window Mode ----
.live_mode:
        bl wio.get_module_handle
        mov x1, x0
        addr x0, g_win
        addr x2, s_win_cls
        addr x3, s_win_title
        mov w4, WIN_W
        mov w5, WIN_H
        mov w6, 1                       // show = 1
        addr x7, g_input
        bl wnd.create
        cbnz x0, .have_win
        mov x3, 0
        addr x2, s_st_win
        b .teardown_err_msg
.have_win:
        mov x22, x0                     // hwnd

        mov x0, x20
        addr x1, s_live_msg
        bl wio.con_puts
        addr x0, g_clk
        bl wio.clock_init

.live_loop:
        addr x0, g_win
        bl wnd.poll_events
        cbz w0, .teardown_ok

        // SPACE toggles turntable orbit pause
        addr x0, g_input
        mov w1, w32.VK_SPACE
        bl wnd.key_down
        ldr w9, [x19, ViewerApp.space_prev]
        str w0, [x19, ViewerApp.space_prev]
        cbz w0, .no_toggle
        cbnz w9, .no_toggle
        ldr w10, [x19, ViewerApp.paused]
        eor w10, w10, 1
        str w10, [x19, ViewerApp.paused]
.no_toggle:
        addr x0, g_clk
        bl wio.clock_elapsed_f32
        ldr s2, [x19, ViewerApp.prev_t_f32]
        str s0, [x19, ViewerApp.prev_t_f32]
        ldr w10, [x19, ViewerApp.paused]
        cbnz w10, .do_frame
        fsub s0, s0, s2                 // frame dt (prevents angle jump after unpausing)
        addr x9, f_orbit_speed
        ldr s1, [x9]
        ldr s3, [x19, ViewerApp.angle_f32]
        fmadd s3, s0, s1, s3
        str s3, [x19, ViewerApp.angle_f32]
.do_frame:
        ldr s0, [x19, ViewerApp.angle_f32]
        bl render_gpu_frame
        cbz x0, .do_blit
        mov x3, x0
        addr x2, s_st_sub
        b .teardown_err_msg
.do_blit:
        addr x9, g_input
        ldr w23, [x9, wnd.WinInput.client_w]
        ldr w24, [x9, wnd.WinInput.client_h]
        cbz w23, .live_loop
        cbz w24, .live_loop
        mov x0, x22
        bl wnd.get_dc
        cbz x0, .live_loop
        mov x25, x0
        addr x9, g_b_color
        ldr x1, [x9, gt.GpuBuffer.cpu_va]
        mov w2, RT_W
        mov w3, RT_H
        mov w4, w23
        mov w5, w24
        bl gpu.gdi_blit_bgra
        mov x0, x22
        mov x1, x25
        bl wnd.release_dc
        b .live_loop

.teardown_err_msg:
        mov x25, x2
        mov x26, x3
        addr x0, g_dev
        addr x1, g_slab
        bl gpu.slab_free
        addr x0, g_dev
        bl gpu.dev_close
        ldr x0, [x19, ViewerApp.scratch]
        cbz x0, .td_nof1
        bl wio.vmem_free
.td_nof1:
        mov x2, x25
        mov x3, x26
        b .fail

.teardown_ok:
        addr x0, g_dev
        addr x1, g_slab
        bl gpu.slab_free
        addr x0, g_dev
        bl gpu.dev_close
        ldr x0, [x19, ViewerApp.scratch]
        cbz x0, .td_nof2
        bl wio.vmem_free
.td_nof2:
        mov w0, 0
        bl wio.exit_process

.fail:
        mov x0, x20
        addr x1, s_err_pfx
        bl wio.con_fail
    end

align 0x1000
text_end:

// ============================================================================
// .rdata Section (Composed PE32+ Imports, Native Adreno A7xx Shaders, GLB 2.0, Strings)
// ============================================================================
rdata_start:
iat_start:
emit wio.iat
emit wnd.iat
emit gpu.iat
iat_end:

idt_start:
emit wio.idt
emit wnd.idt
emit gpu.idt
fill 20, 0
idt_end:

emit wio.rdata
emit wnd.rdata
emit gpu.rdata

// Assembly-time lowered native Adreno A7xx `ir3` Vertex & TPL1 Textured Fragment PBR Shaders!
align 128
vs_bin:
    emit gltf_pbr_vs as adreno_a7xx

align 128
fs_bin:
    emit gltf_pbr_fs as adreno_a7xx

assert vs_bin.SIZE > 0
assert (vs_bin.SIZE & 127) == 0
assert fs_bin.SIZE > 0
assert (fs_bin.SIZE & 127) == 0

align 16
f_cam_proj:    f32 0.7853982, 1.0, 0.1, 20.0
f_cam_eye:     f32 0.0, 0.55, 4.1
f_cam_tgt:     f32 0.0, -0.05, 0.0
f_cam_up:      f32 0.0, 1.0, 0.0
f_light_cam:   f32 0.48, 0.72, 0.50, 0.0
f_view_cam:    f32 0.0, 0.14, 0.99, 0.0
f_pitch:       f32 0.14
f_hero_yaw:    f32 0.52
f_orbit_speed: f32 0.75
// (u_amb, u_spec, u_tmix)
f_ped_params:  f32 0.24, 0.52, 1.0
f_gem_params:  f32 0.26, 0.95, 0.35

// Reusable `.kmat` PBR material override for PedestalNode (neutral warm-white tint to showcase full TPL1 QOI tile!)
ped_kmat_txt:
    byte "# Sapphire PBR pedestal material (.kmat)", 10
    byte "base_color = 1.0 1.0 1.0 1.0", 10
    byte "emissive = 0.0 0.0 0.0", 10
    byte "metallic = 0.35", 10
    byte "roughness = 0.28", 10
    byte "ao = 1.0", 10
    byte "ior = 1.5", 10
    byte "alpha_mode = opaque", 10
    byte "double_sided = false", 10
ped_kmat_txt_end:

// Spec-compliant embedded GLB 2.0 binary asset:
//   bufferViews:
//     0: OctaGem verts (24 * 32B = 768B @ 0, stride 32: pos@0, nrm@12, uv0@24)
//     1: OctaGem indices (24 * 2B = 48B @ 768)
//     2: Pedestal verts (24 * 32B = 768B @ 816, stride 32: pos@0, nrm@12, uv0@24)
//     3: Pedestal indices (36 * 2B = 72B @ 1584)
//   Total BIN = 1656B (4-byte aligned!)
align 4
glb_asset:
    dword gltf.GLB_MAGIC, gltf.GLB_VERSION, glb_asset_end - glb_asset
    dword glb_json_end - glb_json, gltf.GLB_CHUNK_JSON
glb_json:
    byte "{\"asset\":{\"version\":\"2.0\",\"generator\":\"sapphire\"},\"bufferViews\":[{\"buffer\":0,\"byteOffset\":0,\"byteL"
    byte "ength\":768,\"byteStride\":32},{\"buffer\":0,\"byteOffset\":768,\"byteLength\":48},{\"buffer\":0,\"byteOffse"
    byte "t\":816,\"byteLength\":768,\"byteStride\":32},{\"buffer\":0,\"byteOffset\":1584,\"byteLength\":72}],\"access"
    byte "ors\":[{\"bufferView\":0,\"byteOffset\":0,\"componentType\":5126,\"count\":24,\"type\":\"VEC3\"},{\"bufferView"
    byte "\":0,\"byteOffset\":12,\"componentType\":5126,\"count\":24,\"type\":\"VEC3\"},{\"bufferView\":0,\"byteOffset\""
    byte ":24,\"componentType\":5126,\"count\":24,\"type\":\"VEC2\"},{\"bufferView\":1,\"byteOffset\":0,\"componentType"
    byte "\":5123,\"count\":24,\"type\":\"SCALAR\"},{\"bufferView\":2,\"byteOffset\":0,\"componentType\":5126,\"count\""
    byte ":24,\"type\":\"VEC3\"},{\"bufferView\":2,\"byteOffset\":12,\"componentType\":5126,\"count\":24,\"type\":\"VEC3"
    byte "\"},{\"bufferView\":2,\"byteOffset\":24,\"componentType\":5126,\"count\":24,\"type\":\"VEC2\"},{\"bufferView\""
    byte ":3,\"byteOffset\":0,\"componentType\":5123,\"count\":36,\"type\":\"SCALAR\"}],\"materials\":[{\"name\":\"Brush"
    byte "edGold\",\"pbrMetallicRoughness\":{\"baseColorFactor\":[1.0,0.78,0.24,1.0],\"metallicFactor\":0.92,\"roughn"
    byte "essFactor\":0.24}},{\"name\":\"TilePedestal\",\"pbrMetallicRoughness\":{\"baseColorFactor\":[1.0,1.0,1.0,1.0"
    byte "],\"metallicFactor\":0.3,\"roughnessFactor\":0.3}}],\"meshes\":[{\"name\":\"OctaGem\",\"primitives\":[{\"attri"
    byte "butes\":{\"POSITION\":0,\"NORMAL\":1,\"TEXCOORD_0\":2},\"indices\":3,\"material\":0}]},{\"name\":\"Pedestal\""
    byte ",\"primitives\":[{\"attributes\":{\"POSITION\":4,\"NORMAL\":5,\"TEXCOORD_0\":6},\"indices\":7,\"material\":1}"
    byte "]}],\"nodes\":[{\"name\":\"SceneRoot\",\"children\":[1,2],\"rotation\":[0.08,0.20,0.0,0.9765]},{\"name\":\"Ge"
    byte "mNode\",\"mesh\":0,\"translation\":[0.0,0.68,0.0],\"scale\":[0.74,0.74,0.74]},{\"name\":\"PedestalNode\",\"m"
    byte "esh\":1,\"translation\":[0.0,-0.48,0.0],\"scale\":[1.15,0.62,1.15]}]}"
glb_json_end:
assert ((glb_json_end - glb_json) & 3) == 0

    dword glb_bin_end - glb_bin, gltf.GLB_CHUNK_BIN
glb_bin:
    // BufferView 0: OctaGem (8 triangular faces * 3 verts = 24 verts, stride 32B: px,py,pz, nx,ny,nz, u,v)
    // Upper 4 faces
    f32  0.0,  1.0,  0.0,   0.57735,  0.57735,  0.57735,   0.5, 0.0
    f32  0.0,  0.0,  1.0,   0.57735,  0.57735,  0.57735,   0.0, 1.0
    f32  1.0,  0.0,  0.0,   0.57735,  0.57735,  0.57735,   1.0, 1.0

    f32  0.0,  1.0,  0.0,   0.57735,  0.57735, -0.57735,   0.5, 0.0
    f32  1.0,  0.0,  0.0,   0.57735,  0.57735, -0.57735,   0.0, 1.0
    f32  0.0,  0.0, -1.0,   0.57735,  0.57735, -0.57735,   1.0, 1.0

    f32  0.0,  1.0,  0.0,  -0.57735,  0.57735, -0.57735,   0.5, 0.0
    f32  0.0,  0.0, -1.0,  -0.57735,  0.57735, -0.57735,   0.0, 1.0
    f32 -1.0,  0.0,  0.0,  -0.57735,  0.57735, -0.57735,   1.0, 1.0

    f32  0.0,  1.0,  0.0,  -0.57735,  0.57735,  0.57735,   0.5, 0.0
    f32 -1.0,  0.0,  0.0,  -0.57735,  0.57735,  0.57735,   0.0, 1.0
    f32  0.0,  0.0,  1.0,  -0.57735,  0.57735,  0.57735,   1.0, 1.0

    // Lower 4 faces
    f32  0.0, -1.0,  0.0,   0.57735, -0.57735,  0.57735,   0.5, 1.0
    f32  1.0,  0.0,  0.0,   0.57735, -0.57735,  0.57735,   1.0, 0.0
    f32  0.0,  0.0,  1.0,   0.57735, -0.57735,  0.57735,   0.0, 0.0

    f32  0.0, -1.0,  0.0,   0.57735, -0.57735, -0.57735,   0.5, 1.0
    f32  0.0,  0.0, -1.0,   0.57735, -0.57735, -0.57735,   1.0, 0.0
    f32  1.0,  0.0,  0.0,   0.57735, -0.57735, -0.57735,   0.0, 0.0

    f32  0.0, -1.0,  0.0,  -0.57735, -0.57735, -0.57735,   0.5, 1.0
    f32 -1.0,  0.0,  0.0,  -0.57735, -0.57735, -0.57735,   1.0, 0.0
    f32  0.0,  0.0, -1.0,  -0.57735, -0.57735, -0.57735,   0.0, 0.0

    f32  0.0, -1.0,  0.0,  -0.57735, -0.57735,  0.57735,   0.5, 1.0
    f32  0.0,  0.0,  1.0,  -0.57735, -0.57735,  0.57735,   1.0, 0.0
    f32 -1.0,  0.0,  0.0,  -0.57735, -0.57735,  0.57735,   0.0, 0.0

    // BufferView 1: OctaGem 24 u16 indices (48B @ 768)
    word 0,1,2, 3,4,5, 6,7,8, 9,10,11, 12,13,14, 15,16,17, 18,19,20, 21,22,23

    // BufferView 2: Pedestal box (6 faces * 4 verts = 24 verts, stride 32B: px,py,pz, nx,ny,nz, u,v)
    // +Z front (UV tiled 2x1 for crisp architectural tiles!)
    f32 -1.0, -1.0,  1.0,   0.0,  0.0,  1.0,   0.0, 1.0
    f32  1.0, -1.0,  1.0,   0.0,  0.0,  1.0,   2.0, 1.0
    f32  1.0,  1.0,  1.0,   0.0,  0.0,  1.0,   2.0, 0.0
    f32 -1.0,  1.0,  1.0,   0.0,  0.0,  1.0,   0.0, 0.0
    // -Z back
    f32  1.0, -1.0, -1.0,   0.0,  0.0, -1.0,   0.0, 1.0
    f32 -1.0, -1.0, -1.0,   0.0,  0.0, -1.0,   2.0, 1.0
    f32 -1.0,  1.0, -1.0,   0.0,  0.0, -1.0,   2.0, 0.0
    f32  1.0,  1.0, -1.0,   0.0,  0.0, -1.0,   0.0, 0.0
    // +X right
    f32  1.0, -1.0,  1.0,   1.0,  0.0,  0.0,   0.0, 1.0
    f32  1.0, -1.0, -1.0,   1.0,  0.0,  0.0,   2.0, 1.0
    f32  1.0,  1.0, -1.0,   1.0,  0.0,  0.0,   2.0, 0.0
    f32  1.0,  1.0,  1.0,   1.0,  0.0,  0.0,   0.0, 0.0
    // -X left
    f32 -1.0, -1.0, -1.0,  -1.0,  0.0,  0.0,   0.0, 1.0
    f32 -1.0, -1.0,  1.0,  -1.0,  0.0,  0.0,   2.0, 1.0
    f32 -1.0,  1.0,  1.0,  -1.0,  0.0,  0.0,   2.0, 0.0
    f32 -1.0,  1.0, -1.0,  -1.0,  0.0,  0.0,   0.0, 0.0
    // +Y top (UV tiled 2x2!)
    f32 -1.0,  1.0,  1.0,   0.0,  1.0,  0.0,   0.0, 2.0
    f32  1.0,  1.0,  1.0,   0.0,  1.0,  0.0,   2.0, 2.0
    f32  1.0,  1.0, -1.0,   0.0,  1.0,  0.0,   2.0, 0.0
    f32 -1.0,  1.0, -1.0,   0.0,  1.0,  0.0,   0.0, 0.0
    // -Y bottom
    f32 -1.0, -1.0, -1.0,   0.0, -1.0,  0.0,   0.0, 2.0
    f32  1.0, -1.0, -1.0,   0.0, -1.0,  0.0,   2.0, 2.0
    f32  1.0, -1.0,  1.0,   0.0, -1.0,  0.0,   2.0, 0.0
    f32 -1.0, -1.0,  1.0,   0.0, -1.0,  0.0,   0.0, 0.0

    // BufferView 3: Pedestal 36 u16 indices (72B @ 1584)
    word  0, 1, 2,  0, 2, 3
    word  4, 5, 6,  4, 6, 7
    word  8, 9,10,  8,10,11
    word 12,13,14, 12,14,15
    word 16,17,18, 16,18,19
    word 20,21,22, 20,22,23
glb_bin_end:
glb_asset_end:
assert (glb_bin_end - glb_bin) == 1656

s_win_cls:   cstr "SapphireAdrenoGltfWnd"
s_win_title: cstr "Sapphire Bare-Metal Adreno X1-85 glTF 2.0 + TPL1 PBR Viewer (SPACE=pause, ESC=exit)"
s_flag_snap: cstr "--snapshot"
s_live_msg:  cstr "Sapphire Adreno X1-85 glTF 2.0 + TPL1 PBR Viewer live (SPACE=pause, ESC=exit)...\n"
s_snap_ok:   cstr "ADRENO_WIN32_GLTF_VIEWER_PROVEN\n"
s_err_pfx:   cstr "ADRENO_WIN32_GLTF_FAIL: "
s_st_glb:    cstr "ParseGLB"
s_st_kmat:   cstr "ParseKMAT"
s_st_img:    cstr "DecodeQOI"
s_st_gpu:    cstr "OpenAdrenoGPU"
s_st_slab:   cstr "AllocGPUSlab"
s_st_sub:    cstr "SubmitAndWait"
s_st_ver:    cstr "VerifyPixels"
s_st_ppm:    cstr "WritePPM"
s_st_win:    cstr "CreateWindow"

align 0x1000
rdata_end:

// ============================================================================
// .data Section (16 KiB Zero-Filled RAM, 512 Bytes on Disk)
// ============================================================================
data_start:
DATA_VSIZE = 0x4000

fill 0x200, 0

region demo_data, nobits, address=data_start + 0x200
    g_app:       reserve ViewerApp, align=16
    g_con:       reserve wio.WinConsole, align=8
    g_clk:       reserve wio.WinClock, align=8
    g_win:       reserve wnd.WinWindow, align=8
    g_input:     reserve u8[wnd.WIN_INPUT_SIZE], align=16
    g_snap_buf:  reserve u8[256], align=8
    g_dev:       reserve gpu.GpuDevice, align=16
    g_slab:      reserve gt.GpuSlab, align=8
    g_arena:     reserve gt.GpuArena, align=8
    g_b_color:   reserve gt.GpuBuffer, align=8
    g_b_depth:   reserve gt.GpuBuffer, align=8
    g_b_tex:     reserve gt.GpuBuffer, align=8
    g_b_vs:      reserve gt.GpuBuffer, align=8
    g_b_fs:      reserve gt.GpuBuffer, align=8
    g_b_vb_ped:  reserve gt.GpuBuffer, align=8
    g_b_ib_ped:  reserve gt.GpuBuffer, align=8
    g_b_vb_gem:  reserve gt.GpuBuffer, align=8
    g_b_ib_gem:  reserve gt.GpuBuffer, align=8
    g_b_ib1:     reserve gt.GpuBuffer, align=8
    g_draw:      reserve gfx.GfxDrawDesc, align=8
    g_ext:       reserve gfx.GfxDrawExt, align=8
    g_texd:      reserve gfx.GfxTexDesc, align=8
    g_pm4:       reserve pm4.Pm4Stream, align=8
    g_cmd:       reserve gt.GpuCmdBuf, align=8
    g_fence:     reserve gt.GpuFence, align=8
    g_imginfo:   reserve it.ImageInfo, align=8
    g_imged:     reserve it.EncodeDesc, align=8
    g_imgdd:     reserve it.DecodeDesc, align=8
    g_ped_mat:   reserve mat.MaterialPbr, align=8
    g_kmat_bin:  reserve u8[256], align=8
    g_mat_p:     reserve u8[64], align=16
    g_mat_v:     reserve u8[64], align=16
    g_mat_vp:    reserve u8[64], align=16
    g_mat_m:     reserve u8[64], align=16
    g_mat_gem:   reserve u8[64], align=16
    g_mat_ped:   reserve u8[64], align=16
    g_vs_consts: reserve u8[64], align=16
    g_fs_ped:    reserve u8[64], align=16
    g_fs_gem:    reserve u8[64], align=16
    g_cnt_gem:   reserve u32[4], align=8
    g_cnt_ped:   reserve u32[4], align=8
    g_idx_gem:   reserve u32[64], align=8
    g_idx_ped:   reserve u32[64], align=8
    g_av_gem:    reserve u8[64 * 32], align=16
    g_av_ped:    reserve u8[64 * 32], align=16
end
