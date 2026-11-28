// examples/gpu/adreno_gltf_render.asm — Live Adreno X1-85 Hardware 3D GLB 2.0 + `.kmat` PBR Renderer
//
// End-to-end bare-metal silicon proof combining:
//   - std/gfx/gltf.asm      : parses an embedded 2-node, 2-mesh, 2-material GLB 2.0 binary asset,
//                             resolves parent-child node world transforms (SceneRoot -> GemNode + PedestalNode),
//                             extracts interleaved POSITION+NORMAL + u16 indices, and bakes GGX-lit Adreno vertices
//   - std/gfx/material.asm  : parses a human-readable `.kmat` material override, round-trips it through
//                             binary `.kmat` (pack -> parse -> validate), and shades with GGX + Schlick Fresnel
//   - std/gpu/adreno/gfx.asm: rasterizes BOTH GLB nodes in one PM4 IB1 onto Qualcomm Adreno X1-85 hardware 3D
//                             silicon with first-class `shader vertex` + `shader fragment` and TILE6_3 Z32 depth!
//
// Usage:
//   ./adreno_gltf_render        # prints GLB/KMAT parse & live GPU rasterization stats
//   ./adreno_gltf_render --ppm  # writes 256x256 P6 PPM (196,623 bytes) to stdout

import "std/abi/linux.asm" as sys
import "std/abi/elf64.asm" as elf
import "std/mem.asm" as mem
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
import "std/parse.asm" as prs
import "std/json.asm" as json
import "std/gfx/material.asm" as mat
import "std/gfx/math3d.asm" as m3d
import "std/gfx/gltf.asm" as gltf
import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "std/gpu/adreno/pm4_regs.asm" as pm4r
import "std/gpu/adreno/pm4.asm" as pm4
import "std/gpu/adreno/compute.asm" as adcs
import "std/gpu/adreno/cmd.asm" as acmd
import "std/gpu/adreno/gfx.asm" as gfx
import "std/gpu/dxg/rt.asm" as dxgrt
import "std/gpu/backend/adreno_dxg.asm" as gpu

// ============================================================================
// First-Class Vertex & Fragment Shaders (Compiled to Native A7xx ir3)
// ============================================================================

shader vertex scene_vs
    // Uniforms u0..u15 = 4x4 row-major VP matrix (world-space vertices baked by gltf_bake_adreno_verts)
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

    // Copy in_col (aliases v0..v3) BEFORE loading in_pos into v0..v3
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

shader fragment scene_fs
    v0 = bary(0)
    v1 = bary(1)
    v2 = bary(2)
    v3 = bary_last(3)
    end_shader
end

org 0x400000

IMG_W      = 256
IMG_H      = 256
IMG_PIXELS = IMG_W * IMG_H
FB_BYTES   = IMG_PIXELS * 4
BG_RGBA    = 0xff221812     // deep charcoal-blue RGBA8
Z_CLEAR    = 0x3f800000     // 1.0f

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC, elf.EM_AARCH64
    dword elf.EV_CURRENT
    qword _start, phdr - ehdr, 0
    dword 0
    word elf.Elf64Ehdr.SIZE, elf.Elf64Phdr.SIZE, 1, 0, 0, 0
phdr:
    dword elf.PT_LOAD, elf.PF_R | elf.PF_W | elf.PF_X
    qword 0, ehdr, ehdr, file_end - ehdr, mem_end - ehdr, 0x1000

align 4
_start:
    // Check argv[1] == "--ppm"
    ldr x9, [sp]
    mov x20, 0
    cmp x9, 2
    b.lt .args_done
    ldr x10, [sp, 16]
    addr x11, s_flag_ppm
    mov x12, 0
.cmp_arg:
    ldrb w13, [x10, x12]
    ldrb w14, [x11, x12]
    cmp w13, w14
    b.ne .args_done
    cbz w13, .set_ppm
    add x12, x12, 1
    b .cmp_arg
.set_ppm:
    mov x20, 1
.args_done:

    // 1. Parse embedded GLB 2.0 binary asset using freestanding std/gfx/gltf.asm
    addr x0, glb_asset
    movi x1, glb_asset_end - glb_asset
    addr x2, g_asset
    bl gltf.gltf_parse_glb
    mov x19, 1
    cbz x0, .fail

    // 2. Parse reusable text `.kmat` material -> pack to binary `.kmat` -> reparse & validate!
    addr x0, emerald_kmat_txt
    movi x1, emerald_kmat_txt_end - emerald_kmat_txt
    addr x2, g_kmat_tmp
    bl mat.mat_parse_text
    mov x19, 2
    cbz x0, .fail

    addr x0, g_kmat_bin
    mov x1, 256
    addr x2, g_kmat_tmp
    mov x3, 1
    bl mat.mat_pack_kmat
    mov x19, 3
    cbz x0, .fail
    mov x21, x0                 // x21 = kmat_bytes (80)

    addr x0, g_kmat_bin
    mov x1, x21
    addr x2, g_pedestal_mat
    mov x3, 1
    bl mat.mat_parse_kmat
    mov x19, 4
    cmp x0, 1
    b.ne .fail

    // 3. Node 1 (GemNode): resolve world transform, extract GLB prim 0, bake GGX vertices w/ GLB BrushedGold
    addr x0, g_asset
    mov x1, 1                   // GemNode (child of SceneRoot)
    addr x2, g_m_gem
    bl gltf.gltf_node_world_matrix
    mov x19, 5
    cbz x0, .fail

    addr x0, g_asset
    mov x1, 0                   // prim 0 (OctaGem)
    addr x2, g_vtmp
    mov x3, 64
    addr x4, g_idx_gem
    mov x5, 64
    addr x6, g_cnt_gem
    bl gltf.gltf_extract_primitive
    mov x19, 6
    cbz x0, .fail

    addr x0, g_vtmp
    addr x9, g_cnt_gem
    ldr w1, [x9, 0]
    addr x2, g_asset
    movi x10, gltf.GltfAsset.materials
    add x2, x2, x10             // GLB material[0] = BrushedGold
    addr x3, g_m_gem
    addr x4, scene_cam_pos
    addr x5, scene_light_dir
    addr x6, g_av_gem
    bl gltf.gltf_bake_adreno_verts
    mov x19, 7
    cbz x0, .fail

    // 4. Node 2 (PedestalNode): resolve world transform, extract GLB prim 1, bake GGX vertices w/ `.kmat` Emerald
    addr x0, g_asset
    mov x1, 2                   // PedestalNode (child of SceneRoot)
    addr x2, g_m_ped
    bl gltf.gltf_node_world_matrix
    mov x19, 8
    cbz x0, .fail

    addr x0, g_asset
    mov x1, 1                   // prim 1 (Pedestal)
    addr x2, g_vtmp
    mov x3, 64
    addr x4, g_idx_ped
    mov x5, 64
    addr x6, g_cnt_ped
    bl gltf.gltf_extract_primitive
    mov x19, 9
    cbz x0, .fail

    addr x0, g_vtmp
    addr x9, g_cnt_ped
    ldr w1, [x9, 0]
    addr x2, g_pedestal_mat     // round-tripped `.kmat` material override!
    addr x3, g_m_ped
    addr x4, scene_cam_pos
    addr x5, scene_light_dir
    addr x6, g_av_ped
    bl gltf.gltf_bake_adreno_verts
    mov x19, 10
    cbz x0, .fail

    // 5. Open Adreno X1-85 & allocate 1 MiB slab + linear arena
    addr x0, g_dev
    bl gpu.dev_open
    mov x19, 11
    cbnz x0, .fail

    addr x0, g_dev
    movi x1, 1024 * 1024
    mov w2, 0
    addr x3, g_slab
    bl gpu.slab_alloc
    mov x19, 12
    cbnz x0, .fail

    addr x0, g_arena
    addr x1, g_slab
    bl gmem.gpu_arena_init

    // Suballocate shaders, 2x VB/IB pairs, timestamps, PM4 IB1, color FB, and Z32 depth buffer
    addr x0, g_arena
    movi x1, vs_bin.SIZE
    mov x2, 128
    mov w3, 0
    addr x4, g_vs_buf
    bl gmem.gpu_arena_alloc
    addr x0, g_arena
    movi x1, fs_bin.SIZE
    mov x2, 128
    mov w3, 0
    addr x4, g_fs_buf
    bl gmem.gpu_arena_alloc
    addr x0, g_arena
    mov x1, 2048
    mov x2, 64
    mov w3, 0
    addr x4, g_vb1_buf
    bl gmem.gpu_arena_alloc
    addr x0, g_arena
    mov x1, 256
    mov x2, 64
    mov w3, 0
    addr x4, g_ib1_buf
    bl gmem.gpu_arena_alloc
    addr x0, g_arena
    mov x1, 2048
    mov x2, 64
    mov w3, 0
    addr x4, g_vb2_buf
    bl gmem.gpu_arena_alloc
    addr x0, g_arena
    mov x1, 256
    mov x2, 64
    mov w3, 0
    addr x4, g_ib2_buf
    bl gmem.gpu_arena_alloc
    addr x0, g_arena
    mov x1, 64
    mov x2, 64
    mov w3, 0
    addr x4, g_ts_buf
    bl gmem.gpu_arena_alloc
    addr x0, g_arena
    movi x1, 16384
    mov x2, 64
    mov w3, 0
    addr x4, g_cmd_buf
    bl gmem.gpu_arena_alloc
    addr x0, g_arena
    movi x1, FB_BYTES
    movi x2, 65536
    mov w3, 0
    addr x4, g_fb_buf
    bl gmem.gpu_arena_alloc
    addr x0, g_arena
    movi x1, FB_BYTES
    movi x2, 65536
    mov w3, 0
    addr x4, g_zb_buf
    bl gmem.gpu_arena_alloc
    mov x19, 13
    cbnz x0, .fail

    // Upload compiled shaders, baked GLB geometry, clear FB + Z32 depth
    addr x0, g_vs_buf
    mov x1, 0
    addr x2, vs_bin
    movi x3, vs_bin.SIZE
    bl gmem.gpu_buf_upload
    addr x0, g_fs_buf
    mov x1, 0
    addr x2, fs_bin
    movi x3, fs_bin.SIZE
    bl gmem.gpu_buf_upload

    addr x0, g_vb1_buf
    mov x1, 0
    addr x2, g_av_gem
    addr x9, g_cnt_gem
    ldr w3, [x9, 0]
    lsl x3, x3, 5               // * 32B AdrenoVertex
    bl gmem.gpu_buf_upload
    addr x0, g_ib1_buf
    mov x1, 0
    addr x2, g_idx_gem
    addr x9, g_cnt_gem
    ldr w3, [x9, 4]
    lsl x3, x3, 2               // * 4B u32 index
    bl gmem.gpu_buf_upload

    addr x0, g_vb2_buf
    mov x1, 0
    addr x2, g_av_ped
    addr x9, g_cnt_ped
    ldr w3, [x9, 0]
    lsl x3, x3, 5
    bl gmem.gpu_buf_upload
    addr x0, g_ib2_buf
    mov x1, 0
    addr x2, g_idx_ped
    addr x9, g_cnt_ped
    ldr w3, [x9, 4]
    lsl x3, x3, 2
    bl gmem.gpu_buf_upload

    addr x0, g_ts_buf
    mov x1, 0
    mov x2, 64
    bl gmem.gpu_buf_zero
    addr x0, g_fb_buf
    mov x1, 0
    movi w2, BG_RGBA
    movi x3, IMG_PIXELS
    bl gmem.gpu_buf_fill_u32
    addr x0, g_zb_buf
    mov x1, 0
    movi w2, Z_CLEAR
    movi x3, IMG_PIXELS
    bl gmem.gpu_buf_fill_u32

    // 6. Record ONE PM4 command buffer drawing BOTH GLB nodes sharing the same TILE6_3 Z32 depth buffer!
    addr x0, g_pm4
    addr x9, g_cmd_buf
    ldr x1, [x9, gt.GpuBuffer.cpu_va]
    mov x2, 4096
    bl pm4.pm4_init

    addr x0, g_pm4
    mov w1, pm4r.RB_DONE_TS
    addr x9, g_ts_buf
    ldr x2, [x9, gt.GpuBuffer.gpu_va]
    bl pm4.pm4_emit_event_write7_alwayson
    mov x19, 14
    cbz x0, .fail

    // Common GfxDrawDesc fields
    addr x0, g_gdesc
    mov x1, gfx.GfxDrawDesc.SIZE
    bl mem.zero
    addr x9, g_gdesc
    addr x10, g_fb_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gfx.GfxDrawDesc.color_gpu_va]
    mov w11, IMG_W * 4
    str w11, [x9, gfx.GfxDrawDesc.color_pitch]
    addr x10, g_zb_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gfx.GfxDrawDesc.depth_gpu_va]
    mov w11, IMG_W * 4
    str w11, [x9, gfx.GfxDrawDesc.depth_pitch]
    mov w11, IMG_W
    str w11, [x9, gfx.GfxDrawDesc.width]
    mov w11, IMG_H
    str w11, [x9, gfx.GfxDrawDesc.height]
    addr x10, g_vs_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gfx.GfxDrawDesc.vs_gpu_va]
    movi w11, vs_bin.INSTRLEN
    str w11, [x9, gfx.GfxDrawDesc.vs_instrlen]
    movi w11, vs_bin.FULLREGS
    str w11, [x9, gfx.GfxDrawDesc.vs_full_regs]
    movi w11, vs_bin.CONSTVEC4S
    str w11, [x9, gfx.GfxDrawDesc.vs_const_vec4s]
    addr x10, g_fs_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gfx.GfxDrawDesc.fs_gpu_va]
    movi w11, fs_bin.INSTRLEN
    str w11, [x9, gfx.GfxDrawDesc.fs_instrlen]
    movi w11, fs_bin.FULLREGS
    str w11, [x9, gfx.GfxDrawDesc.fs_full_regs]
    movi w11, fs_bin.CONSTVEC4S
    str w11, [x9, gfx.GfxDrawDesc.fs_const_vec4s]
    mov w11, 32
    str w11, [x9, gfx.GfxDrawDesc.vb_stride]
    addr x11, scene_vp
    str x11, [x9, gfx.GfxDrawDesc.vs_consts_ptr]
    mov w11, 4
    str w11, [x9, gfx.GfxDrawDesc.vs_const_upload_vec4s]

    // Draw 1: Node 1 (OctaGem with GLB BrushedGold PBR material)
    addr x10, g_vb1_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gfx.GfxDrawDesc.vb_gpu_va]
    addr x10, g_cnt_gem
    ldr w11, [x10, 0]
    lsl w11, w11, 5
    str w11, [x9, gfx.GfxDrawDesc.vb_size]
    ldr w11, [x10, 4]
    str w11, [x9, gfx.GfxDrawDesc.vertex_count]
    addr x10, g_ib1_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gfx.GfxDrawDesc.ib_gpu_va]
    addr x0, g_pm4
    mov x1, x9
    bl gfx.gfx_emit_draw
    mov x19, 15
    cbz x0, .fail

    // Draw 2: Node 2 (Pedestal with `.kmat` Emerald-Chrome override material, sharing Z32 depth!)
    addr x9, g_gdesc
    addr x10, g_vb2_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gfx.GfxDrawDesc.vb_gpu_va]
    addr x10, g_cnt_ped
    ldr w11, [x10, 0]
    lsl w11, w11, 5
    str w11, [x9, gfx.GfxDrawDesc.vb_size]
    ldr w11, [x10, 4]
    str w11, [x9, gfx.GfxDrawDesc.vertex_count]
    addr x10, g_ib2_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gfx.GfxDrawDesc.ib_gpu_va]
    addr x0, g_pm4
    mov x1, x9
    bl gfx.gfx_emit_draw
    mov x19, 16
    cbz x0, .fail

    addr x0, g_pm4
    mov w1, pm4r.RB_DONE_TS
    addr x9, g_ts_buf
    ldr x2, [x9, gt.GpuBuffer.gpu_va]
    add x2, x2, 8
    bl pm4.pm4_emit_event_write7_alwayson
    mov x19, 17
    cbz x0, .fail

    // 7. Submit IB1 to Adreno X1-85 & wait
    addr x9, g_cmd
    addr x10, g_cmd_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gt.GpuCmdBuf.ib_gpu_va]
    ldr x11, [x10, gt.GpuBuffer.cpu_va]
    str x11, [x9, gt.GpuCmdBuf.ib_cpu_va]
    ldr x11, [x10, gt.GpuBuffer.size]
    str x11, [x9, gt.GpuCmdBuf.ib_cap_bytes]
    addr x0, g_pm4
    bl pm4.pm4_len_bytes
    str x0, [x9, gt.GpuCmdBuf.cursor_bytes]
    str wzr, [x9, gt.GpuCmdBuf.err]
    dsb sy

    addr x0, g_dev
    addr x1, g_cmd
    addr x2, g_fence
    bl gpu.submit
    mov x19, 18
    cbnz x0, .fail
    addr x0, g_dev
    addr x1, g_fence
    bl gpu.wait
    mov x19, 19
    cbnz x0, .fail
    addr x0, g_dev
    addr x1, g_slab
    mov x2, 0
    mov x3, 0
    bl gpu.slab_sync_host

    // 8. Output P6 PPM (--ppm) or verification summary
    cbz x20, .print_report
    mov x0, 1
    addr x1, s_ppm_hdr
    mov x2, s_ppm_hdr_end - s_ppm_hdr
    bl linux.write_all

    addr x9, g_fb_buf
    ldr x22, [x9, gt.GpuBuffer.cpu_va]
    addr x23, g_rgb_buf
    movi x24, IMG_PIXELS
.pack_rgb:
    ldr w0, [x22], 4
    strb w0, [x23, 0]
    lsr w1, w0, 8
    strb w1, [x23, 1]
    lsr w2, w0, 16
    strb w2, [x23, 2]
    add x23, x23, 3
    subs x24, x24, 1
    b.ne .pack_rgb
    mov x0, 1
    addr x1, g_rgb_buf
    movi x2, IMG_PIXELS * 3
    bl linux.write_all
    b .cleanup

.print_report:
    addr x9, g_fb_buf
    ldr x22, [x9, gt.GpuBuffer.cpu_va]
    addr x9, g_zb_buf
    ldr x23, [x9, gt.GpuBuffer.cpu_va]
    movi w24, BG_RGBA
    movi w25, Z_CLEAR
    mov x26, 0                  // color_pixels
    mov x27, 0                  // depth_pixels
    movi x28, IMG_PIXELS
.cnt_lp:
    ldr w0, [x22], 4
    ldr w1, [x23], 4
    cmp w0, w24
    cinc x26, x26, ne
    cmp w1, w25
    cinc x27, x27, ne
    subs x28, x28, 1
    b.ne .cnt_lp

    addr x9, g_ts_buf
    ldr x10, [x9, gt.GpuBuffer.cpu_va]
    ldr x0, [x10, 0]
    ldr x1, [x10, 8]
    sub x28, x1, x0             // gpu_ticks

    addr x0, s_r1
    bl print_cstr
    addr x9, g_asset
    ldr w0, [x9, gltf.GltfAsset.num_meshes]
    bl print_u64
    addr x0, s_r2
    bl print_cstr
    addr x9, g_asset
    ldr w0, [x9, gltf.GltfAsset.num_nodes]
    bl print_u64
    addr x0, s_r3
    bl print_cstr
    mov x0, x21                 // kmat_bytes
    bl print_u64
    addr x0, s_r4
    bl print_cstr
    mov x0, x26                 // color_pixels
    bl print_u64
    addr x0, s_r5
    bl print_cstr
    mov x0, x27                 // depth_pixels
    bl print_u64
    addr x0, s_r6
    bl print_cstr
    mov x0, x28                 // gpu_ticks
    bl print_u64
    addr x0, s_r7
    bl print_cstr
    // Sample gold gem pixel (128, 96) and emerald pedestal pixel (128, 184)
    addr x9, g_fb_buf
    ldr x10, [x9, gt.GpuBuffer.cpu_va]
    movi x11, (96 * IMG_W + 128) * 4
    ldr w0, [x10, x11]
    bl print_hex32
    addr x0, s_r8
    bl print_cstr
    addr x9, g_fb_buf
    ldr x10, [x9, gt.GpuBuffer.cpu_va]
    movi x11, (184 * IMG_W + 128) * 4
    ldr w0, [x10, x11]
    bl print_hex32
    addr x0, s_nl
    bl print_cstr

.cleanup:
    addr x0, g_dev
    addr x1, g_slab
    bl gpu.slab_free
    addr x0, g_dev
    bl gpu.dev_close
    mov x0, 0
    bl linux.exit
.fail:
    mov x0, x19
    bl linux.exit

print_cstr:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    mov x2, 0
.len_lp:
    ldrb w1, [x19, x2]
    cbz w1, .len_ok
    add x2, x2, 1
    b .len_lp
.len_ok:
    mov x0, 1
    mov x1, x19
    bl linux.write_all
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

print_u64:
    stp x29, x30, [sp, -48]!
    mov x2, x0
    add x0, sp, 16
    mov x1, 32
    bl fmt.u64_dec
    mov x2, x0
    mov x0, 1
    add x1, sp, 16
    bl linux.write_all
    ldp x29, x30, [sp], 48
    ret

print_hex32:
    stp x29, x30, [sp, -48]!
    mov x2, x0
    add x0, sp, 16
    mov x1, 32
    bl fmt.u64_hex
    mov x2, x0
    mov x0, 1
    add x1, sp, 16
    bl linux.write_all
    ldp x29, x30, [sp], 48
    ret

emit mem.text
emit fmt.text
emit linux.text
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
emit mat.text
emit m3d.text
emit gltf.text
emit gmem.text
emit pm4.text
emit adcs.text
emit acmd.text
emit gfx.text
emit dxgrt.text
emit gpu.text

// ============================================================================
// Compiled Adreno A7xx Shaders, Camera VP, Reusable `.kmat`, & Embedded GLB 2.0
// ============================================================================

align 128
vs_bin:
    emit scene_vs as adreno_a7xx

align 128
fs_bin:
    emit scene_fs as adreno_a7xx

align 16
scene_vp:
    f32 2.4142136,  0.0000000,  0.0000000, 0.0000000
    f32 0.0000000,  2.3987753, -0.2725881, 0.3598163
    f32 0.0000000, -0.1231742, -1.0839330, 3.7215071
    f32 0.0000000, -0.1129097, -0.9936053, 4.4113815

align 16
scene_cam_pos:
    f32 0.0, 0.35, 4.4
scene_light_dir:
    f32 0.45, 0.65, 0.61

// Reusable human-readable `.kmat` material override for PedestalNode
emerald_kmat_txt:
    byte "# Reusable Kyogre PBR material (.kmat)", 10
    byte "base_color = 0.14 0.82 0.56 1.0", 10
    byte "emissive = 0.01 0.04 0.03", 10
    byte "metallic = 0.35", 10
    byte "roughness = 0.30", 10
    byte "ao = 1.0", 10
    byte "ior = 1.52", 10
    byte "alpha_mode = opaque", 10
    byte "double_sided = false", 10
emerald_kmat_txt_end:

// Spec-compliant embedded GLB 2.0 binary asset (2,864 bytes):
//   SceneRoot (rotated) -> GemNode (OctaGem, BrushedGold PBR) + PedestalNode (Box, overridden by `.kmat`)
align 4
glb_asset:
    dword gltf.GLB_MAGIC, gltf.GLB_VERSION, glb_asset_end - glb_asset
    dword glb_json_end - glb_json, gltf.GLB_CHUNK_JSON
glb_json:
    byte "{\"asset\":{\"version\":\"2.0\",\"generator\":\"kyogre\"},\"bufferViews\":[{\"buffer\":0,\"byteOffset\":0,\"byteL"
    byte "ength\":576,\"byteStride\":24},{\"buffer\":0,\"byteOffset\":576,\"byteLength\":48},{\"buffer\":0,\"byteOffse"
    byte "t\":624,\"byteLength\":576,\"byteStride\":24},{\"buffer\":0,\"byteOffset\":1200,\"byteLength\":72}],\"access"
    byte "ors\":[{\"bufferView\":0,\"byteOffset\":0,\"componentType\":5126,\"count\":24,\"type\":\"VEC3\"},{\"bufferView"
    byte "\":0,\"byteOffset\":12,\"componentType\":5126,\"count\":24,\"type\":\"VEC3\"},{\"bufferView\":1,\"byteOffset\":"
    byte "0,\"componentType\":5123,\"count\":24,\"type\":\"SCALAR\"},{\"bufferView\":2,\"byteOffset\":0,\"componentType"
    byte "\":5126,\"count\":24,\"type\":\"VEC3\"},{\"bufferView\":2,\"byteOffset\":12,\"componentType\":5126,\"count\":24"
    byte ",\"type\":\"VEC3\"},{\"bufferView\":3,\"byteOffset\":0,\"componentType\":5123,\"count\":36,\"type\":\"SCALAR\"}]"
    byte ",\"materials\":[{\"name\":\"BrushedGold\",\"pbrMetallicRoughness\":{\"baseColorFactor\":[1.0,0.78,0.22,1.0"
    byte "],\"metallicFactor\":0.92,\"roughnessFactor\":0.24},\"emissiveFactor\":[0.05,0.02,0.0]},{\"name\":\"Slate"
    byte "Pedestal\",\"pbrMetallicRoughness\":{\"baseColorFactor\":[0.25,0.3,0.38,1.0],\"metallicFactor\":0.15,\"r"
    byte "oughnessFactor\":0.65}}],\"meshes\":[{\"name\":\"OctaGem\",\"primitives\":[{\"attributes\":{\"POSITION\":0,\"N"
    byte "ORMAL\":1},\"indices\":2,\"material\":0}]},{\"name\":\"Pedestal\",\"primitives\":[{\"attributes\":{\"POSITION\""
    byte ":3,\"NORMAL\":4},\"indices\":5,\"material\":1}]}],\"nodes\":[{\"name\":\"SceneRoot\",\"children\":[1,2],\"rotat"
    byte "ion\":[0.1650476,0.3007058,-0.052336,0.937876]},{\"name\":\"GemNode\",\"mesh\":0,\"translation\":[0.0,0.4"
    byte "2,0.0],\"scale\":[0.85,0.85,0.85]},{\"name\":\"PedestalNode\",\"mesh\":1,\"translation\":[0.0,-0.82,0.0],\""
    byte "scale\":[1.05,0.9,1.05]}]}   "
glb_json_end:
    dword glb_bin_end - glb_bin, gltf.GLB_CHUNK_BIN
glb_bin:
    f32 0.000000, 1.150000, 0.000000, 0.626677, 0.463196, 0.626677
    f32 0.000000, 0.000000, 0.850000, 0.626677, 0.463196, 0.626677
    f32 0.850000, 0.000000, 0.000000, 0.626677, 0.463196, 0.626677
    f32 0.000000, 1.150000, 0.000000, 0.626677, 0.463196, -0.626677
    f32 0.850000, 0.000000, 0.000000, 0.626677, 0.463196, -0.626677
    f32 0.000000, 0.000000, -0.850000, 0.626677, 0.463196, -0.626677
    f32 0.000000, 1.150000, 0.000000, -0.626677, 0.463196, -0.626677
    f32 0.000000, 0.000000, -0.850000, -0.626677, 0.463196, -0.626677
    f32 -0.850000, 0.000000, 0.000000, -0.626677, 0.463196, -0.626677
    f32 0.000000, 1.150000, 0.000000, -0.626677, 0.463196, 0.626677
    f32 -0.850000, 0.000000, 0.000000, -0.626677, 0.463196, 0.626677
    f32 0.000000, 0.000000, 0.850000, -0.626677, 0.463196, 0.626677
    f32 0.000000, -1.150000, 0.000000, 0.626677, -0.463196, 0.626677
    f32 0.850000, 0.000000, 0.000000, 0.626677, -0.463196, 0.626677
    f32 0.000000, 0.000000, 0.850000, 0.626677, -0.463196, 0.626677
    f32 0.000000, -1.150000, 0.000000, 0.626677, -0.463196, -0.626677
    f32 0.000000, 0.000000, -0.850000, 0.626677, -0.463196, -0.626677
    f32 0.850000, 0.000000, 0.000000, 0.626677, -0.463196, -0.626677
    f32 0.000000, -1.150000, 0.000000, -0.626677, -0.463196, -0.626677
    f32 -0.850000, 0.000000, 0.000000, -0.626677, -0.463196, -0.626677
    f32 0.000000, 0.000000, -0.850000, -0.626677, -0.463196, -0.626677
    f32 0.000000, -1.150000, 0.000000, -0.626677, -0.463196, 0.626677
    f32 0.000000, 0.000000, 0.850000, -0.626677, -0.463196, 0.626677
    f32 -0.850000, 0.000000, 0.000000, -0.626677, -0.463196, 0.626677
    word 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11
    word 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23
    f32 -1.000000, -0.350000, 1.000000, 0.000000, 0.000000, 1.000000
    f32 1.000000, -0.350000, 1.000000, 0.000000, 0.000000, 1.000000
    f32 1.000000, 0.350000, 1.000000, 0.000000, 0.000000, 1.000000
    f32 -1.000000, 0.350000, 1.000000, 0.000000, 0.000000, 1.000000
    f32 1.000000, -0.350000, -1.000000, 0.000000, 0.000000, -1.000000
    f32 -1.000000, -0.350000, -1.000000, 0.000000, 0.000000, -1.000000
    f32 -1.000000, 0.350000, -1.000000, 0.000000, 0.000000, -1.000000
    f32 1.000000, 0.350000, -1.000000, 0.000000, 0.000000, -1.000000
    f32 1.000000, -0.350000, 1.000000, 1.000000, 0.000000, 0.000000
    f32 1.000000, -0.350000, -1.000000, 1.000000, 0.000000, 0.000000
    f32 1.000000, 0.350000, -1.000000, 1.000000, 0.000000, 0.000000
    f32 1.000000, 0.350000, 1.000000, 1.000000, 0.000000, 0.000000
    f32 -1.000000, -0.350000, -1.000000, -1.000000, 0.000000, 0.000000
    f32 -1.000000, -0.350000, 1.000000, -1.000000, 0.000000, 0.000000
    f32 -1.000000, 0.350000, 1.000000, -1.000000, 0.000000, 0.000000
    f32 -1.000000, 0.350000, -1.000000, -1.000000, 0.000000, 0.000000
    f32 -1.000000, 0.350000, 1.000000, 0.000000, 1.000000, 0.000000
    f32 1.000000, 0.350000, 1.000000, 0.000000, 1.000000, 0.000000
    f32 1.000000, 0.350000, -1.000000, 0.000000, 1.000000, 0.000000
    f32 -1.000000, 0.350000, -1.000000, 0.000000, 1.000000, 0.000000
    f32 -1.000000, -0.350000, -1.000000, 0.000000, -1.000000, 0.000000
    f32 1.000000, -0.350000, -1.000000, 0.000000, -1.000000, 0.000000
    f32 1.000000, -0.350000, 1.000000, 0.000000, -1.000000, 0.000000
    f32 -1.000000, -0.350000, 1.000000, 0.000000, -1.000000, 0.000000
    word 0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7
    word 8, 9, 10, 8, 10, 11, 12, 13, 14, 12, 14, 15
    word 16, 17, 18, 16, 18, 19, 20, 21, 22, 20, 22, 23
glb_bin_end:
glb_asset_end:

s_flag_ppm: byte "--ppm", 0
s_ppm_hdr:  byte "P6", 10, "256 256", 10, "255", 10
s_ppm_hdr_end:
s_r1:       byte "ADRENO_GLTF_KMAT_RENDER: glb_meshes=", 0
s_r2:       byte " glb_nodes=", 0
s_r3:       byte " kmat_bytes=", 0
s_r4:       byte " color_pixels=", 0
s_r5:       byte " depth_pixels=", 0
s_r6:       byte " gpu_ticks=", 0
s_r7:       byte " gem_rgba=0x", 0
s_r8:       byte " pedestal_rgba=0x", 0
s_nl:       byte 10, 0

align 8
file_end:
region bss, address=file_end
    g_asset:        reserve gltf.GltfAsset, align=16
    g_kmat_tmp:     reserve mat.MaterialPbr, align=16
    g_pedestal_mat: reserve mat.MaterialPbr, align=16
    g_kmat_bin:     reserve u8[256], align=16
    g_m_gem:        reserve u8[64], align=16
    g_m_ped:        reserve u8[64], align=16
    g_vtmp:         reserve u8[64 * gltf.GltfVertex.SIZE], align=16
    g_av_gem:       reserve u8[64 * gltf.AdrenoVertex.SIZE], align=16
    g_av_ped:       reserve u8[64 * gltf.AdrenoVertex.SIZE], align=16
    g_idx_gem:      reserve u32[64], align=16
    g_idx_ped:      reserve u32[64], align=16
    g_cnt_gem:      reserve u32[2], align=8
    g_cnt_ped:      reserve u32[2], align=8
    g_dev:          reserve gpu.GpuDevice, align=16
    g_slab:         reserve gt.GpuSlab, align=16
    g_arena:        reserve gt.GpuArena, align=16
    g_vs_buf:       reserve gt.GpuBuffer, align=16
    g_fs_buf:       reserve gt.GpuBuffer, align=16
    g_vb1_buf:      reserve gt.GpuBuffer, align=16
    g_ib1_buf:      reserve gt.GpuBuffer, align=16
    g_vb2_buf:      reserve gt.GpuBuffer, align=16
    g_ib2_buf:      reserve gt.GpuBuffer, align=16
    g_ts_buf:       reserve gt.GpuBuffer, align=16
    g_cmd_buf:      reserve gt.GpuBuffer, align=16
    g_fb_buf:       reserve gt.GpuBuffer, align=16
    g_zb_buf:       reserve gt.GpuBuffer, align=16
    g_pm4:          reserve pm4.Pm4Stream, align=16
    g_gdesc:        reserve gfx.GfxDrawDesc, align=16
    g_cmd:          reserve gt.GpuCmdBuf, align=16
    g_fence:        reserve gt.GpuFence, align=16
    g_rgb_buf:      reserve u8[IMG_PIXELS * 3], align=16
end
mem_end = g_rgb_buf + IMG_PIXELS * 3
