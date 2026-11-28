// examples/gpu/adreno_hw_3d_cube.asm — Track 4: Live Bare-Metal Adreno X1-85 Hardware 3D Rasterizer Proof
//
// Proves the complete freestanding A7xx hardware 3D graphics pipeline in pure Kyogre assembly:
//   - First-class `shader vertex` (4x4 perspective MVP transform via u0..u15) lowered via `emit ... as adreno_a7xx`
//   - First-class `shader fragment` (`bary(0..2)` + `bary_last(3)` perspective-correct hardware interpolation)
//   - Indexed DMA 3D draw (`CP_DRAW_INDX_OFFSET` with 8 vertices, 12 triangles = 36 u32 indices)
//   - Hardware Z32_FLOAT depth buffer (`FUNC_LESS`, front faces submitted BEFORE back faces so hardware Z-test
//     must genuinely occlude all 3 back faces)
//   - Zero raw WDDM ioctls or hand-encoded ir3 opcodes; built cleanly on `std/gpu/` + `std/gpu/adreno/gfx.asm`
//
// Usage:
//   ./adreno_hw_3d_cube        # prints hardware 3D stats & sample pixels to stdout
//   ./adreno_hw_3d_cube --ppm  # writes 256x256 P6 PPM (196,623 bytes) to stdout

import "std/abi/linux.asm" as sys
import "std/abi/elf64.asm" as elf
import "std/mem.asm" as mem
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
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

shader vertex cube_vs
    // Uniforms u0..u15 = 4x4 perspective MVP matrix (row-major)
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

    // Register convention matching std/gpu/adreno/gfx.asm:
    //   in_pos.{x,y,z,w} = r0.xyzw, in_col.{x,y,z,w} = r1.xyzw (v0..v3)
    //   out_pos (v4..v7 = r2.xyzw -> VPC loc 4..7), out_col (v8..v11 = r3.xyzw -> VPC loc 0..3)
    let px @ v0, py @ v1, pz @ v2, pw @ v3
    let ox @ v4, oy @ v5, oz @ v6, ow @ v7
    let cr @ v8, cg @ v9, cb @ v10, ca @ v11
    let c  @ v12

    // Forward vertex RGBA color to r3.xyzw before loading in_pos into v0..v3
    cr = in_col.x
    cg = in_col.y
    cb = in_col.z
    ca = in_col.w

    px = in_pos.x
    py = in_pos.y
    pz = in_pos.z
    pw = in_pos.w

    // clip.x = dot(row0, in_pos)
    c  = m00
    ox = fmul(c, px)
    c  = m01
    ox = fma(c, py, ox)
    c  = m02
    ox = fma(c, pz, ox)
    c  = m03
    ox = fma(c, pw, ox)

    // clip.y = dot(row1, in_pos)
    c  = m10
    oy = fmul(c, px)
    c  = m11
    oy = fma(c, py, oy)
    c  = m12
    oy = fma(c, pz, oy)
    c  = m13
    oy = fma(c, pw, oy)

    // clip.z = dot(row2, in_pos)
    c  = m20
    oz = fmul(c, px)
    c  = m21
    oz = fma(c, py, oz)
    c  = m22
    oz = fma(c, pz, oz)
    c  = m23
    oz = fma(c, pw, oz)

    // clip.w = dot(row3, in_pos)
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
    // Perspective-correct hardware barycentric interpolation of VPC slots 0..3 -> v0..v3 (r1.xyzw = MRT0)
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
BG_RGBA    = 0xff1e1410     // dark slate RGBA8 (R=16, G=20, B=30, A=255)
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
    ldr x9, [sp]                // argc
    mov x20, 0                  // ppm_mode = 0
    cmp x9, 2
    b.lt .args_done
    ldr x10, [sp, 16]           // argv[1]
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

    // 1. Open GPU device & allocate 1 MiB slab + linear arena
    addr x0, g_dev
    bl gpu.dev_open
    mov x19, 10
    cbnz x0, .fail

    addr x0, g_dev
    movi x1, 1024 * 1024
    mov w2, 0
    addr x3, g_slab
    bl gpu.slab_alloc
    mov x19, 11
    cbnz x0, .fail

    addr x0, g_arena
    addr x1, g_slab
    bl gmem.gpu_arena_init

    // 2. Suballocate GPU buffers (VS, FS, VB, IB, PM4 IB1, Timestamps, Color FB, Depth Z32)
    addr x0, g_arena
    movi x1, vs_bin.SIZE
    mov x2, 128
    mov w3, 0
    addr x4, g_vs_buf
    bl gmem.gpu_arena_alloc
    mov x19, 12
    cbnz x0, .fail

    addr x0, g_arena
    movi x1, fs_bin.SIZE
    mov x2, 128
    mov w3, 0
    addr x4, g_fs_buf
    bl gmem.gpu_arena_alloc
    mov x19, 13
    cbnz x0, .fail

    addr x0, g_arena
    movi x1, cube_verts_end - cube_verts
    mov x2, 64
    mov w3, 0
    addr x4, g_vb_buf
    bl gmem.gpu_arena_alloc
    mov x19, 14
    cbnz x0, .fail

    addr x0, g_arena
    movi x1, cube_indices_end - cube_indices
    mov x2, 64
    mov w3, 0
    addr x4, g_idx_buf
    bl gmem.gpu_arena_alloc
    mov x19, 15
    cbnz x0, .fail

    addr x0, g_arena
    mov x1, 64
    mov x2, 64
    mov w3, 0
    addr x4, g_ts_buf
    bl gmem.gpu_arena_alloc
    mov x19, 16
    cbnz x0, .fail

    addr x0, g_arena
    mov x1, 8192
    mov x2, 64
    mov w3, 0
    addr x4, g_ib_buf
    bl gmem.gpu_arena_alloc
    mov x19, 17
    cbnz x0, .fail

    addr x0, g_arena
    movi x1, FB_BYTES
    movi x2, 65536
    mov w3, 0
    addr x4, g_fb_buf
    bl gmem.gpu_arena_alloc
    mov x19, 18
    cbnz x0, .fail

    addr x0, g_arena
    movi x1, FB_BYTES
    movi x2, 65536
    mov w3, 0
    addr x4, g_zb_buf
    bl gmem.gpu_arena_alloc
    mov x19, 19
    cbnz x0, .fail

    // 3. Upload compiled shaders, geometry, clear color FB & Z32 depth buffer (1.0f)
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

    addr x0, g_vb_buf
    mov x1, 0
    addr x2, cube_verts
    movi x3, cube_verts_end - cube_verts
    bl gmem.gpu_buf_upload

    addr x0, g_idx_buf
    mov x1, 0
    addr x2, cube_indices
    movi x3, cube_indices_end - cube_indices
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

    // 4. Record PM4 command buffer: timestamp(t0) -> gfx_emit_draw -> timestamp(t1)
    addr x0, g_pm4
    addr x9, g_ib_buf
    ldr x1, [x9, gt.GpuBuffer.cpu_va]
    mov x2, 2048
    bl pm4.pm4_init

    addr x0, g_pm4
    mov w1, pm4r.RB_DONE_TS
    addr x9, g_ts_buf
    ldr x2, [x9, gt.GpuBuffer.gpu_va]
    bl pm4.pm4_emit_event_write7_alwayson
    mov x19, 20
    cbz x0, .fail

    // Populate GfxDrawDesc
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

    addr x10, g_vb_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gfx.GfxDrawDesc.vb_gpu_va]
    movi w11, cube_verts_end - cube_verts
    str w11, [x9, gfx.GfxDrawDesc.vb_size]
    mov w11, 32
    str w11, [x9, gfx.GfxDrawDesc.vb_stride]

    addr x10, g_idx_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gfx.GfxDrawDesc.ib_gpu_va]
    mov w11, 36
    str w11, [x9, gfx.GfxDrawDesc.vertex_count]

    addr x11, cube_mvp
    str x11, [x9, gfx.GfxDrawDesc.vs_consts_ptr]
    mov w11, 4
    str w11, [x9, gfx.GfxDrawDesc.vs_const_upload_vec4s]

    addr x0, g_pm4
    mov x1, x9
    bl gfx.gfx_emit_draw
    mov x19, 21
    cbz x0, .fail

    addr x0, g_pm4
    mov w1, pm4r.RB_DONE_TS
    addr x9, g_ts_buf
    ldr x2, [x9, gt.GpuBuffer.gpu_va]
    add x2, x2, 8
    bl pm4.pm4_emit_event_write7_alwayson
    mov x19, 22
    cbz x0, .fail

    // 5. Submit IB1 to Adreno X1-85 & wait for hardware completion
    addr x9, g_cmd
    addr x10, g_ib_buf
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
    mov x19, 23
    cbnz x0, .fail

    addr x0, g_dev
    addr x1, g_fence
    bl gpu.wait
    mov x19, 24
    cbnz x0, .fail

    addr x0, g_dev
    addr x1, g_slab
    mov x2, 0
    mov x3, 0
    bl gpu.slab_sync_host

    // 6. Output either P6 PPM (--ppm) or human-readable verification report
    cbz x20, .print_report

    // Write P6 PPM header + 256x256 RGB24 converted from RGBA8 framebuffer
    mov x0, 1
    addr x1, s_ppm_hdr
    mov x2, s_ppm_hdr_end - s_ppm_hdr
    bl linux.write_all

    addr x9, g_fb_buf
    ldr x21, [x9, gt.GpuBuffer.cpu_va]      // src RGBA8*
    addr x22, g_rgb_buf                     // dst RGB24*
    movi x23, IMG_PIXELS
.pack_rgb:
    ldr w0, [x21], 4
    strb w0, [x22, 0]
    lsr w1, w0, 8
    strb w1, [x22, 1]
    lsr w2, w0, 16
    strb w2, [x22, 2]
    add x22, x22, 3
    subs x23, x23, 1
    b.ne .pack_rgb

    mov x0, 1
    addr x1, g_rgb_buf
    movi x2, IMG_PIXELS * 3
    bl linux.write_all
    b .cleanup

.print_report:
    // Count rendered pixels (pixel != BG_RGBA) and depth-written pixels (z != Z_CLEAR)
    addr x9, g_fb_buf
    ldr x21, [x9, gt.GpuBuffer.cpu_va]
    addr x9, g_zb_buf
    ldr x22, [x9, gt.GpuBuffer.cpu_va]
    movi w23, BG_RGBA
    movi w24, Z_CLEAR
    mov x25, 0                  // color_changed
    mov x26, 0                  // depth_changed
    movi x27, IMG_PIXELS
.cnt_lp:
    ldr w0, [x21], 4
    ldr w1, [x22], 4
    cmp w0, w23
    cinc x25, x25, ne
    cmp w1, w24
    cinc x26, x26, ne
    subs x27, x27, 1
    b.ne .cnt_lp

    // Read Always-On GPU ticks (t1 - t0)
    addr x9, g_ts_buf
    ldr x10, [x9, gt.GpuBuffer.cpu_va]
    ldr x0, [x10, 0]
    ldr x1, [x10, 8]
    sub x27, x1, x0             // ticks

    addr x0, s_out_1
    bl print_cstr
    mov x0, x25
    bl print_u64
    addr x0, s_out_2
    bl print_cstr
    mov x0, x26
    bl print_u64
    addr x0, s_out_3
    bl print_cstr
    mov x0, x27
    bl print_u64
    addr x0, s_out_4
    bl print_cstr

    // Sample center pixel (128,128) hex RGBA
    addr x9, g_fb_buf
    ldr x10, [x9, gt.GpuBuffer.cpu_va]
    movi x11, (128 * IMG_W + 128) * 4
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

// Small stdout helpers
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
emit gmem.text
emit pm4.text
emit adcs.text
emit acmd.text
emit gfx.text
emit dxgrt.text
emit gpu.text

// ============================================================================
// Compiled Adreno A7xx Shader Binaries & 3D Cube Geometry
// ============================================================================

align 128
vs_bin:
    emit cube_vs as adreno_a7xx

align 128
fs_bin:
    emit cube_fs as adreno_a7xx

align 16
// Perspective MVP = P(fov=45, n=1, f=10) * T(0,0,-4.2) * Rx(24 deg) * Ry(36 deg)
cube_mvp:
    f32 1.9531398,  0.0000000,  1.4190391, 0.0000000
    f32 0.5771752,  2.2054938, -0.7944135, 0.0000000
    f32 0.5966317, -0.4519296, -0.8211931, 3.5555556
    f32 0.5369685, -0.4067366, -0.7390738, 4.2000000

align 16
// 8 RGB Cube vertices: (pos.xyzw, color.rgba), stride = 32 bytes
cube_verts:
    f32 -1.0, -1.0, -1.0, 1.0,   0.10, 0.15, 0.35, 1.0   // 0: back-bottom-left
    f32  1.0, -1.0, -1.0, 1.0,   0.95, 0.15, 0.15, 1.0   // 1: back-bottom-right  (red)
    f32  1.0,  1.0, -1.0, 1.0,   0.95, 0.90, 0.15, 1.0   // 2: back-top-right     (yellow)
    f32 -1.0,  1.0, -1.0, 1.0,   0.15, 0.90, 0.25, 1.0   // 3: back-top-left      (green)
    f32 -1.0, -1.0,  1.0, 1.0,   0.15, 0.45, 0.95, 1.0   // 4: front-bottom-left  (blue)
    f32  1.0, -1.0,  1.0, 1.0,   0.95, 0.20, 0.85, 1.0   // 5: front-bottom-right (magenta)
    f32  1.0,  1.0,  1.0, 1.0,   0.98, 0.98, 0.98, 1.0   // 6: front-top-right    (white)
    f32 -1.0,  1.0,  1.0, 1.0,   0.15, 0.92, 0.95, 1.0   // 7: front-top-left     (cyan)
cube_verts_end:

align 16
// 12 triangles = 36 u32 indices.
// Front-visible faces (+Z, -X, +Y) are drawn FIRST; back faces (-Z, +X, -Y) are drawn LAST
// so hardware Z32_FLOAT depth testing (FUNC_LESS) must actively occlude every back-face pixel!
cube_indices:
    // Front (+Z): 4,5,6, 4,6,7
    dword 4, 5, 6,  4, 6, 7
    // Left (-X): 0,4,7, 0,7,3
    dword 0, 4, 7,  0, 7, 3
    // Top (+Y): 3,7,6, 3,6,2
    dword 3, 7, 6,  3, 6, 2
    // Back (-Z): 1,0,3, 1,3,2 (occluded by Z32 depth!)
    dword 1, 0, 3,  1, 3, 2
    // Right (+X): 5,1,2, 5,2,6 (occluded by Z32 depth!)
    dword 5, 1, 2,  5, 2, 6
    // Bottom (-Y): 0,1,5, 0,5,4 (occluded by Z32 depth!)
    dword 0, 1, 5,  0, 5, 4
cube_indices_end:

s_flag_ppm: byte "--ppm", 0
s_ppm_hdr:  byte "P6", 10, "256 256", 10, "255", 10
s_ppm_hdr_end:
s_out_1:    byte "ADRENO_HW_3D_CUBE: color_pixels=", 0
s_out_2:    byte " depth_pixels=", 0
s_out_3:    byte " gpu_ticks=", 0
s_out_4:    byte " center_rgba=0x", 0
s_nl:       byte 10, 0

align 8
file_end:
region bss, address=file_end
    g_dev:     reserve gpu.GpuDevice, align=16
    g_slab:    reserve gt.GpuSlab, align=16
    g_arena:   reserve gt.GpuArena, align=16
    g_vs_buf:  reserve gt.GpuBuffer, align=16
    g_fs_buf:  reserve gt.GpuBuffer, align=16
    g_vb_buf:  reserve gt.GpuBuffer, align=16
    g_idx_buf: reserve gt.GpuBuffer, align=16
    g_ts_buf:  reserve gt.GpuBuffer, align=16
    g_ib_buf:  reserve gt.GpuBuffer, align=16
    g_fb_buf:  reserve gt.GpuBuffer, align=16
    g_zb_buf:  reserve gt.GpuBuffer, align=16
    g_pm4:     reserve pm4.Pm4Stream, align=16
    g_gdesc:   reserve gfx.GfxDrawDesc, align=16
    g_cmd:     reserve gt.GpuCmdBuf, align=16
    g_fence:   reserve gt.GpuFence, align=16
    g_rgb_buf: reserve u8[IMG_PIXELS * 3], align=16
end
mem_end = g_rgb_buf + IMG_PIXELS * 3
