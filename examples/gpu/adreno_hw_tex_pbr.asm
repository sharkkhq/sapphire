// examples/gpu/adreno_hw_tex_pbr.asm — Bare-Metal Adreno X1-85 TPL1 Hardware Texturing + Fragment PBR
// ZERO Vulkan, ZERO OpenGL, ZERO D3D12, ZERO Mesa, ZERO libc!
// 100% pure self-hosted Sapphire AArch64 assembly:
//   1. Generates a 64x64 architectural tile RGBA8 texture via `std/image/proc.hydro`, compresses it
//      losslessly to QOI (`qoi.encode`), and decodes it (`qoi.decode`) into Adreno GPU VRAM.
//   2. Declares a portable `shader vertex` + textured PBR `shader fragment` compiled AT ASSEMBLY TIME
//      to BOTH bare-metal `adreno_a7xx` (Cat5 `sam.f32`) AND Khronos `spirv10` (`OpImageSampleImplicitLod`)!
//   3. Drives Adreno A7xx hardware 3D rasterization + 8-varying VPC + TPL1 hardware bilinear texture
//      sampling + per-pixel GGX/Blinn-Phong PBR fragment lighting + TILE6_3 Z32 depth in ONE IB1!
//
// Build: ./sapphire build --target aarch64 examples/gpu/adreno_hw_tex_pbr.asm -o adreno_hw_tex_pbr
// Run:   ./adreno_hw_tex_pbr          (prints stats & verifies live TPL1 textured PBR pixels)
//        ./adreno_hw_tex_pbr --ppm    (writes 256x256 P6 PPM to stdout)

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/mem.hydro" as mem
import "std/fmt.hydro" as fmt
import "std/os/linux.asm" as linux
import "std/image/types.asm" as it
import "std/image/proc.hydro" as iproc
import "std/image/qoi.hydro" as qoi
import "std/math/math3d.hydro" as m3d
import "std/image/ppm.hydro" as ppm
import "std/gpu/types.asm" as gt
import "std/gpu/mem.hydro" as gmem
import "std/gpu/adreno/pm4_regs.asm" as pm4r
import "std/gpu/adreno/a7xx_3d_regs.asm" as r3d
import "std/gpu/adreno/pm4.hydro" as pm4
import "std/gpu/adreno/compute.hydro" as adcs
import "std/gpu/adreno/cmd.hydro" as acmd
import "std/gpu/adreno/gfx.hydro" as gfx
import "std/gpu/dxg/rt.asm" as dxgrt
import "std/gpu/backend/adreno_dxg.asm" as gpu

// ============================================================================
// Unified Portable Vertex & Textured Fragment PBR Shaders
// Vertex layout (32 bytes = 2x vec4):
//   in_pos = (px, py, pz, u)    [r0.xyzw]
//   in_col = (nx, ny, nz, v)    [r1.xyzw] (aliases v0..v3 -> copy before writing v0..v3!)
// Varyings (8 scalars in VPC slots 0..7):
//   v8..v11  (loc 0..3) = (nx, ny, nz, u)
//   v12..v15 (loc 4..7) = (v, 0.0, 0.0, 1.0)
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

    // Copy in_col (nx, ny, nz, v) first because r1 aliases v0..v3!
    v8  = in_col.x
    v9  = in_col.y
    v10 = in_col.z
    v12 = in_col.w
    v11 = in_pos.w                      // u -> VPC slot 3
    v13 = 0.0
    v14 = 0.0
    v15 = 1.0

    // Read local/world position (px, py, pz) into v0..v2
    v0  = in_pos.x
    v1  = in_pos.y
    v2  = in_pos.z

    // clip.x = m00*px + m01*py + m02*pz + m03 -> v4 (scratch v20..v21 outside varying range v8..v19)
    v20 = m03
    v21 = m00
    v4  = fma(v21, v0, v20)
    v21 = m01
    v4  = fma(v21, v1, v4)
    v21 = m02
    v4  = fma(v21, v2, v4)

    // clip.y = m10*px + m11*py + m12*pz + m13 -> v5
    v20 = m13
    v21 = m10
    v5  = fma(v21, v0, v20)
    v21 = m11
    v5  = fma(v21, v1, v5)
    v21 = m12
    v5  = fma(v21, v2, v5)

    // clip.z = m20*px + m21*py + m22*pz + m23 -> v6
    v20 = m23
    v21 = m20
    v6  = fma(v21, v0, v20)
    v21 = m21
    v6  = fma(v21, v1, v6)
    v21 = m22
    v6  = fma(v21, v2, v6)

    // clip.w = m30*px + m31*py + m32*pz + m33 -> v7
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
    // Uniforms u0..u7: light dir (lx,ly,lz), half-vec (hx,hy,hz), ambient, spec_gain
    uniform u_lx   @ 0
    uniform u_ly   @ 1
    uniform u_lz   @ 2
    uniform u_hx   @ 3
    uniform u_hy   @ 4
    uniform u_hz   @ 5
    uniform u_amb  @ 6
    uniform u_spec @ 7
    texture albedo @ 0

    // Perspective barycentric interpolation of normal (nx,ny,nz) and UV (u,v)
    v4  = bary(0)                       // nx
    v5  = bary(1)                       // ny
    v6  = bary(2)                       // nz
    v7  = bary(3)                       // u
    v8  = bary_last(4)                  // v (releases VPC!)

    // Hardware Adreno TPL1 bilinear 2D texture sample -> v16..v19 (R, G, B, A)
    (v16, v17, v18, v19) = sample2d(albedo, v7, v8)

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

    // NdotL = max(0.0, dot(N, L))
    v10 = u_lx
    v11 = fmul(v4, v10)
    v10 = u_ly
    v11 = fma(v5, v10, v11)
    v10 = u_lz
    v11 = fma(v6, v10, v11)
    v12 = 0.0
    v11 = fmax(v11, v12)                // ndl

    // NdotH = max(0.0, dot(N, H)); GGX-like tight specular = (NdotH)^16 * u_spec
    v10 = u_hx
    v13 = fmul(v4, v10)
    v10 = u_hy
    v13 = fma(v5, v10, v13)
    v10 = u_hz
    v13 = fma(v6, v10, v13)
    v13 = fmax(v13, v12)
    v13 = fmul(v13, v13)                // ^2
    v13 = fmul(v13, v13)                // ^4
    v13 = fmul(v13, v13)                // ^8
    v13 = fmul(v13, v13)                // ^16
    v10 = u_spec
    v13 = fmul(v13, v10)
    // Mask specular when NdotL == 0
    if f32 v11 <= v12 then
        v13 = 0.0
    end

    // Final lit color: clamp(albedo * (ambient + 0.90 * NdotL) + spec, 0.0, 1.0)
    v10 = 0.90
    v14 = u_amb
    v14 = fma(v11, v10, v14)            // diff_term = amb + 0.90 * ndl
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

bits 64
org 0x400000

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
    word elf.EM_AARCH64
    dword elf.EV_CURRENT
    qword _start
    qword phdr - ehdr
    qword 0
    dword 0
    word elf.Elf64Ehdr.SIZE
    word elf.Elf64Phdr.SIZE
    word 1
    word 0, 0, 0
assert $ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword file_end - ehdr
    qword 0x1000

RT_W  = 256
RT_H  = 256
TEX_W = 64
TEX_H = 64

WS_DEV      = 0
WS_SLAB     = 256
WS_ARENA    = 320
WS_DRAW     = 384
WS_EXT      = 512
WS_TEXD     = 576
WS_PM4      = 608
WS_FENCE    = 640
WS_IMGINFO  = 2048
WS_IMGDESC  = 2112
WS_IMGLEN   = 2208
WS_CMDBUF   = 704
WS_VS_C     = 800
WS_FS_C     = 864
WS_B_COLOR  = 1024
WS_B_DEPTH  = 1088
WS_B_TEX    = 1152
WS_B_VS     = 1216
WS_B_FS     = 1280
WS_B_VBIB   = 1344
WS_B_IB1    = 1408
WS_MAT_P    = 1536
WS_MAT_V    = 1600
WS_MAT_VP   = 1664
WS_MAT_M    = 1728
WS_RAW_TEX  = 4096
WS_QOI_BUF  = 24576
WS_PPM_OUT  = 65536

align 4
die:
    b linux.exit

print_cstr:
    frame save x30, x19 align 16
        mov x19, x0
        mov x2, 0
    .l:
        ldrb w3, [x19, x2]
        cbz w3, .w
        add x2, x2, 1
        b .l
    .w:
        mov x0, sys.STDOUT
        mov x1, x19
        bl linux.write_all
    end
    ret

print_u64:
    frame save x30, locals(b: u8[32]) align 16
        mov x2, x0
        add x0, sp, frame.b
        mov x1, 32
        bl fmt.u64_dec
        mov x2, x0
        mov x0, sys.STDOUT
        add x1, sp, frame.b
        bl linux.write_all
    end
    ret

_start:
    // Check optional `--ppm` flag
    ldr x19, [sp, 0]                    // argc
    mov x28, 0                          // want_ppm = 0
    cmp x19, 2
    b.lo .no_ppm
    ldr x0, [sp, 16]                    // argv[1]
    ldrb w1, [x0, 0]
    cmp w1, '-'
    b.ne .no_ppm
    ldrb w1, [x0, 1]
    cmp w1, '-'
    b.ne .no_ppm
    ldrb w1, [x0, 2]
    cmp w1, 'p'
    cset x28, eq
.no_ppm:

    // Allocate 2 MiB RW workspace for host structs + QOI round-trip buffers + PPM output
    mov x0, 2097152
    mov x1, sys.PROT_READ | sys.PROT_WRITE
    bl linux.mmap_anon
    cmp x0, 0
    b.gt .ws_ok
    mov x0, 1
    b die
.ws_ok:
    mov x19, x0

    // 1. Generate 64x64 architectural tile texture -> QOI encode -> verify round-trip!
    add x0, x19, WS_RAW_TEX
    mov x1, TEX_W
    mov x2, TEX_H
    bl iproc.generate_pbr_tile
    cbz x0, .err_img

    add x0, x19, WS_IMGDESC
    mov x1, it.EncodeDesc.SIZE
    bl mem.zero
    str xzr, [x19, WS_IMGLEN]
    add x9, x19, WS_RAW_TEX
    str x9, [x19, WS_IMGDESC + it.EncodeDesc.src]
    add x9, x19, WS_QOI_BUF
    str x9, [x19, WS_IMGDESC + it.EncodeDesc.dst]
    mov x9, 32768
    str x9, [x19, WS_IMGDESC + it.EncodeDesc.dst_capacity]
    add x9, x19, WS_IMGLEN
    str x9, [x19, WS_IMGDESC + it.EncodeDesc.out_bytes]
    mov w9, TEX_W
    str w9, [x19, WS_IMGDESC + it.EncodeDesc.width]
    mov w9, TEX_H
    str w9, [x19, WS_IMGDESC + it.EncodeDesc.height]
    mov w9, it.FMT_RGBA8
    str w9, [x19, WS_IMGDESC + it.EncodeDesc.src_format]
    add x0, x19, WS_IMGDESC
    bl qoi.encode
    cbnz w0, .err_img
    ldr x27, [x19, WS_IMGLEN]           // qoi_bytes
    cbz x27, .err_img

    // 2. Open Adreno X1-85 GPU via /dev/dxg and allocate 2 MiB GPU slab
    mov x0, x19
    bl gpu.dev_open
    cbnz x0, .err_open

    mov x0, x19
    mov x1, 2097152
    mov x2, 0
    add x3, x19, WS_SLAB
    bl gpu.slab_alloc
    cbnz x0, .err_slab

    add x0, x19, WS_ARENA
    add x1, x19, WS_SLAB
    bl gmem.arena_init
    cbnz x0, .err_gpu

    add x0, x19, WS_ARENA
    mov x1, 262144
    mov x2, 4096
    mov x3, 0
    add x4, x19, WS_B_COLOR
    bl gmem.arena_alloc
    cbnz x0, .err_gpu

    add x0, x19, WS_ARENA
    mov x1, 262144
    mov x2, 4096
    mov x3, 0
    add x4, x19, WS_B_DEPTH
    bl gmem.arena_alloc
    cbnz x0, .err_gpu

    add x0, x19, WS_ARENA
    mov x1, 16384
    mov x2, 4096
    mov x3, 0
    add x4, x19, WS_B_TEX
    bl gmem.arena_alloc
    cbnz x0, .err_gpu

    add x0, x19, WS_ARENA
    mov x1, 4096
    mov x2, 128
    mov x3, 0
    add x4, x19, WS_B_VS
    bl gmem.arena_alloc
    cbnz x0, .err_gpu

    add x0, x19, WS_ARENA
    mov x1, 8192
    mov x2, 128
    mov x3, 0
    add x4, x19, WS_B_FS
    bl gmem.arena_alloc
    cbnz x0, .err_gpu

    add x0, x19, WS_ARENA
    mov x1, 4096
    mov x2, 64
    mov x3, 0
    add x4, x19, WS_B_VBIB
    bl gmem.arena_alloc
    cbnz x0, .err_gpu

    add x0, x19, WS_ARENA
    mov x1, 16384
    mov x2, 256
    mov x3, 0
    add x4, x19, WS_B_IB1
    bl gmem.arena_alloc
    cbnz x0, .err_gpu

    // 3. Clear color RT & depth buffer
    add x0, x19, WS_B_COLOR
    mov x1, 0
    movi w2, 0xff1e1610
    movi x3, RT_W * RT_H
    bl gmem.buf_fill_u32
    add x0, x19, WS_B_DEPTH
    mov x1, 0
    movi w2, 0x3f800000
    movi x3, RT_W * RT_H
    bl gmem.buf_fill_u32

    // 4. Decode QOI directly into Adreno GPU texture VRAM (`tex_buf.cpu_va`)!
    add x0, x19, WS_IMGDESC
    mov x1, it.DecodeDesc.SIZE
    bl mem.zero
    add x9, x19, WS_QOI_BUF
    str x9, [x19, WS_IMGDESC + it.DecodeDesc.src]
    str x27, [x19, WS_IMGDESC + it.DecodeDesc.src_len]
    ldr x9, [x19, WS_B_TEX + gt.GpuBuffer.cpu_va]
    str x9, [x19, WS_IMGDESC + it.DecodeDesc.dst]
    mov x9, 16384
    str x9, [x19, WS_IMGDESC + it.DecodeDesc.dst_capacity]
    add x9, x19, WS_IMGINFO
    str x9, [x19, WS_IMGDESC + it.DecodeDesc.info_out]
    mov w9, it.FMT_RGBA8
    str w9, [x19, WS_IMGDESC + it.DecodeDesc.desired_format]
    add x0, x19, WS_IMGDESC
    bl qoi.decode
    cbnz w0, .err_img

    add x0, x19, WS_RAW_TEX
    ldr x1, [x19, WS_B_TEX + gt.GpuBuffer.cpu_va]
    mov x2, 16384
    bl mem.eq
    cbz x0, .err_img

    // 5. Upload VS & FS ir3 machine code + textured cube VB & IB
    ldr x0, [x19, WS_B_VS + gt.GpuBuffer.cpu_va]
    adr x1, vs_bin
    mov x2, vs_bin.SIZE
    bl mem.copy

    ldr x0, [x19, WS_B_FS + gt.GpuBuffer.cpu_va]
    adr x1, fs_bin
    mov x2, fs_bin.SIZE
    bl mem.copy

    ldr x0, [x19, WS_B_VBIB + gt.GpuBuffer.cpu_va]
    adr x1, cube_verts
    mov x2, CUBE_VERTS_BYTES
    bl mem.copy
    ldr x0, [x19, WS_B_VBIB + gt.GpuBuffer.cpu_va]
    add x0, x0, 1024
    adr x1, cube_indices
    mov x2, CUBE_IDX_BYTES
    bl mem.copy

    // 6. Compute MVP matrix via std/math/math3d.hydro + copy FS PBR uniforms
    add x0, x19, WS_MAT_P
    adr x1, f_fovy
    ldr s0, [x1, 0]
    ldr s1, [x1, 4]
    ldr s2, [x1, 8]
    ldr s3, [x1, 12]
    bl m3d.mat4_perspective_rh_zo

    add x0, x19, WS_MAT_V
    adr x1, f_eye
    adr x2, f_tgt
    adr x3, f_up
    bl m3d.mat4_look_at_rh

    add x0, x19, WS_MAT_VP
    add x1, x19, WS_MAT_P
    add x2, x19, WS_MAT_V
    bl m3d.mat4_mul

    add x0, x19, WS_VS_C
    add x1, x19, WS_MAT_M
    add x2, x19, WS_MAT_VP
    adr x3, f_angles
    ldr s0, [x3, 0]
    ldr s1, [x3, 4]
    bl m3d.mat4_spin_mvp

    add x0, x19, WS_FS_C
    adr x1, f_fs_consts
    mov x2, 32
    bl mem.copy

    // 7. Populate GfxDrawDesc + GfxDrawExt (8 varyings, 1 TPL1 bilinear texture!)
    add x20, x19, WS_DRAW
    mov x0, x20
    mov x1, gfx.GfxDrawDesc.SIZE
    bl mem.zero

    ldr x0, [x19, WS_B_COLOR + gt.GpuBuffer.gpu_va]
    str x0, [x20, gfx.GfxDrawDesc.color_gpu_va]
    mov w0, RT_W * 4
    str w0, [x20, gfx.GfxDrawDesc.color_pitch]
    mov w0, RT_W
    str w0, [x20, gfx.GfxDrawDesc.width]
    mov w0, RT_H
    str w0, [x20, gfx.GfxDrawDesc.height]
    mov w0, RT_W * 4
    str w0, [x20, gfx.GfxDrawDesc.depth_pitch]
    ldr x0, [x19, WS_B_DEPTH + gt.GpuBuffer.gpu_va]
    str x0, [x20, gfx.GfxDrawDesc.depth_gpu_va]

    ldr x0, [x19, WS_B_VS + gt.GpuBuffer.gpu_va]
    str x0, [x20, gfx.GfxDrawDesc.vs_gpu_va]
    mov w0, vs_bin.INSTRLEN
    str w0, [x20, gfx.GfxDrawDesc.vs_instrlen]
    mov w0, vs_bin.FULLREGS
    str w0, [x20, gfx.GfxDrawDesc.vs_full_regs]
    mov w0, vs_bin.CONSTVEC4S
    str w0, [x20, gfx.GfxDrawDesc.vs_const_vec4s]
    mov w0, 4
    str w0, [x20, gfx.GfxDrawDesc.vs_const_upload_vec4s]
    add x0, x19, WS_VS_C
    str x0, [x20, gfx.GfxDrawDesc.vs_consts_ptr]

    ldr x0, [x19, WS_B_FS + gt.GpuBuffer.gpu_va]
    str x0, [x20, gfx.GfxDrawDesc.fs_gpu_va]
    mov w0, fs_bin.INSTRLEN
    str w0, [x20, gfx.GfxDrawDesc.fs_instrlen]
    movi w0, fs_bin.FULLREGS | (fs_bin.BRANCHSTACK << 16)
    str w0, [x20, gfx.GfxDrawDesc.fs_full_regs]
    mov w0, fs_bin.CONSTVEC4S
    str w0, [x20, gfx.GfxDrawDesc.fs_const_vec4s]
    mov w0, 2
    str w0, [x20, gfx.GfxDrawDesc.fs_const_upload_vec4s]
    add x0, x19, WS_FS_C
    str x0, [x20, gfx.GfxDrawDesc.fs_consts_ptr]

    ldr x1, [x19, WS_B_VBIB + gt.GpuBuffer.gpu_va]
    str x1, [x20, gfx.GfxDrawDesc.vb_gpu_va]
    mov w0, CUBE_VERTS_BYTES
    str w0, [x20, gfx.GfxDrawDesc.vb_size]
    mov w0, 32
    str w0, [x20, gfx.GfxDrawDesc.vb_stride]
    add x0, x1, 1024
    str x0, [x20, gfx.GfxDrawDesc.ib_gpu_va]
    mov w0, 36
    str w0, [x20, gfx.GfxDrawDesc.vertex_count]
    str wzr, [x20, gfx.GfxDrawDesc.cull_mode]

    add x21, x19, WS_TEXD
    ldr x0, [x19, WS_B_TEX + gt.GpuBuffer.gpu_va]
    str x0, [x21, gfx.GfxTexDesc.gpu_va]
    mov w0, TEX_W
    str w0, [x21, gfx.GfxTexDesc.width]
    mov w0, TEX_H
    str w0, [x21, gfx.GfxTexDesc.height]
    mov w0, TEX_W * 4
    str w0, [x21, gfx.GfxTexDesc.pitch]
    mov w0, r3d.A6XX_TEX_LINEAR
    str w0, [x21, gfx.GfxTexDesc.filter]
    mov w0, r3d.A6XX_TEX_REPEAT
    str w0, [x21, gfx.GfxTexDesc.wrap]
    str wzr, [x21, gfx.GfxTexDesc.pad0]

    add x22, x19, WS_EXT
    mov w0, 8
    str w0, [x22, gfx.GfxDrawExt.num_varyings]
    mov w0, 2
    str w0, [x22, gfx.GfxDrawExt.num_attrs]
    str wzr, [x22, gfx.GfxDrawExt.color_swap]
    mov w0, 1
    str w0, [x22, gfx.GfxDrawExt.tex_count]
    str x21, [x22, gfx.GfxDrawExt.tex_ptr]
    ldr x0, [x19, WS_B_IB1 + gt.GpuBuffer.cpu_va]
    add x0, x0, 12288
    add x0, x0, 64                          // 64B-aligned TPL1 descriptor scratch (320B inside 16 KiB IB1 buf)
    str x0, [x22, gfx.GfxDrawExt.desc_cpu_va]
    ldr x0, [x19, WS_B_IB1 + gt.GpuBuffer.gpu_va]
    add x0, x0, 12288
    add x0, x0, 64
    str x0, [x22, gfx.GfxDrawExt.desc_gpu_va]

    // 8. Record PM4 IB1 (timestamps + gfx_emit_draw_ex + final cache flush) and submit to live Adreno X1-85!
    add x23, x19, WS_PM4
    mov x0, x23
    ldr x1, [x19, WS_B_IB1 + gt.GpuBuffer.cpu_va]
    mov x2, 3072
    bl pm4.init

    ldr x24, [x19, WS_B_IB1 + gt.GpuBuffer.gpu_va]
    add x24, x24, 12288

    mov x0, x23
    mov w1, pm4r.RB_DONE_TS
    mov x2, x24
    bl pm4.emit_event_write7_alwayson
    cbz x0, .err_pm4

    mov x0, x23
    mov x1, x20
    mov x2, x22
    bl gfx.emit_draw_ex
    cbz x0, .err_pm4

    mov x0, x23
    mov w1, pm4r.RB_DONE_TS
    add x2, x24, 8
    bl pm4.emit_event_write7_alwayson
    cbz x0, .err_pm4

    mov x0, x23
    bl pm4.emit_wait_mem_writes
    mov x0, x23
    bl pm4.emit_wait_for_idle
    dsb sy

    ldr x25, [x23, pm4.Pm4Stream.dwords]
    lsl x25, x25, 2
    add x1, x19, WS_CMDBUF
    ldr x0, [x19, WS_B_IB1 + gt.GpuBuffer.gpu_va]
    str x0, [x1, gt.GpuCmdBuf.ib_gpu_va]
    ldr x0, [x19, WS_B_IB1 + gt.GpuBuffer.cpu_va]
    str x0, [x1, gt.GpuCmdBuf.ib_cpu_va]
    mov x0, 12288
    str x0, [x1, gt.GpuCmdBuf.ib_cap_bytes]
    str x25, [x1, gt.GpuCmdBuf.cursor_bytes]
    mov w0, 1
    str w0, [x1, gt.GpuCmdBuf.dispatch_count]
    str wzr, [x1, gt.GpuCmdBuf.flags]
    str wzr, [x1, gt.GpuCmdBuf.err]
    mov x0, x19
    add x2, x19, WS_FENCE
    bl gpu.submit
    cbnz x0, .err_sub

    mov x0, x19
    add x1, x19, WS_FENCE
    bl gpu.wait
    cbnz x0, .err_wait

    mov x0, x19
    add x1, x19, WS_SLAB
    mov x2, 0
    mov x3, 0
    bl gpu.slab_sync_host

    // 9. Inspect live Adreno X1-85 framebuffer pixels!
    ldr x20, [x19, WS_B_COLOR + gt.GpuBuffer.cpu_va]
    ldr x21, [x19, WS_B_DEPTH + gt.GpuBuffer.cpu_va]
    mov x22, 0                          // color_pixels
    mov x23, 0                          // depth_pixels
    mov x24, 0                          // emerald_px (G > R+15 && G > B)
    mov x25, 0                          // copper_gold_px (R > B+25)
    movi w26, 0xff1e1610                // clear color
    movi w9, 0x3f800000                 // clear depth
    mov x10, 0
    mov x11, RT_W * RT_H
.cnt_lp:
    cmp x10, x11
    b.hs .cnt_done
    ldr w12, [x20, x10, lsl 2]
    ldr w13, [x21, x10, lsl 2]
    cmp w12, w26
    b.eq .c_d
    add x22, x22, 1
    and w14, w12, 0xff                  // R
    ubfx w15, w12, 8, 8                 // G
    ubfx w16, w12, 16, 8                // B
    add w17, w14, 15
    cmp w15, w17
    b.ls .chk_cop
    cmp w15, w16
    b.ls .chk_cop
    add x24, x24, 1
    b .c_d
.chk_cop:
    add w17, w16, 25
    cmp w14, w17
    b.ls .c_d
    add x25, x25, 1
.c_d:
    cmp w13, w9
    b.eq .c_nx
    add x23, x23, 1
.c_nx:
    add x10, x10, 1
    b .cnt_lp

.cnt_done:
    cbz x28, .print_stats
    // --ppm mode: emit 256x256 P6 PPM to stdout
    add x0, x19, 65536
    mov w1, RT_W
    mov w2, RT_H
    bl ppm.write_header
    mov x26, x0                         // hdr_len
    add x0, x19, 65536
    add x0, x0, x26
    mov x1, x20
    mov w2, RT_W
    mov w3, RT_H
    mov w4, RT_W * 4
    mov w5, 0                           // RGBA (not BGRA)
    mov w6, 0
    bl ppm.pack_rgba8
    mov x0, sys.STDOUT
    add x1, x19, WS_PPM_OUT
    movi x2, RT_W * RT_H * 3
    add x2, x2, x26
    bl linux.write_all
    b .cleanup

.print_stats:
    ldr x10, [x19, WS_B_IB1 + gt.GpuBuffer.cpu_va]
    add x10, x10, 12288
    ldr x11, [x10, 0]
    ldr x12, [x10, 8]
    sub x26, x12, x11                   // gpu_ticks

    adr x0, s_hdr
    bl print_cstr
    mov x0, x27
    bl print_u64
    adr x0, s_cpx
    bl print_cstr
    mov x0, x22
    bl print_u64
    adr x0, s_dpx
    bl print_cstr
    mov x0, x23
    bl print_u64
    adr x0, s_em
    bl print_cstr
    mov x0, x24
    bl print_u64
    adr x0, s_cop
    bl print_cstr
    mov x0, x25
    bl print_u64
    adr x0, s_tks
    bl print_cstr
    mov x0, x26
    bl print_u64
    adr x0, s_nl
    bl print_cstr

    // Strict live-silicon verification: color == depth > 20000 AND both emerald & copper/gold TPL1 texels present!
    mov x0, 20000
    cmp x22, x0
    b.lo .err_verify
    cmp x22, x23
    b.ne .err_verify
    cmp x24, 3000
    b.lo .err_verify
    cmp x25, 3000
    b.lo .err_verify

.cleanup:
    mov x0, x19
    add x1, x19, 256
    bl gpu.slab_free
    mov x0, x19
    bl gpu.dev_close
    mov x0, 0
    b die

.err_img:
    mov x0, 10
    b die
.err_gpu:
    mov x0, 11
    b die
.err_open:
    mov x0, 21
    b die
.err_slab:
    mov x0, 22
    b die
.err_sub:
    mov x0, 23
    b die
.err_wait:
    mov x0, 24
    b die
.err_pm4:
    mov x0, 12
    b die
.err_verify:
    mov x0, 13
    b die

// ---- Emitted Libraries & Compile-Time Lowered Unified Shaders ----
emit mem.text
emit fmt.text
emit linux.text
emit iproc.text
emit qoi.text
emit m3d.text
emit ppm.text
emit gmem.text
emit pm4.text
emit adcs.text
emit acmd.text
emit gfx.text
emit dxgrt.text
emit gpu.text

align 128
vs_bin: emit tex_pbr_vs as adreno_a7xx
align 128
fs_bin: emit tex_pbr_fs as adreno_a7xx
// Proof that the EXACT SAME vertex & fragment shaders also emit valid Khronos SPIR-V 1.0!
align 4
vs_spv: emit tex_pbr_vs as spirv10
align 4
fs_spv: emit tex_pbr_fs as spirv10
assert vs_spv.SIZE > 20
assert fs_spv.SIZE > 20

// ---- Scene Constants & 24-Vertex Textured Unit Cube (pos.xyz + u, nrm.xyz + v) ----
align 4
f_fovy:   f32 0.85, 1.0, 0.1, 50.0
f_eye:    f32 0.0, 1.35, 3.8
f_tgt:    f32 0.0, 0.0, 0.0
f_up:     f32 0.0, 1.0, 0.0
f_angles: f32 0.55, 0.32
// Light dir (0.52, 0.72, 0.46), half-vec (0.31, 0.57, 0.76), ambient=0.20, spec_gain=0.55
f_fs_consts:
    f32 0.52, 0.72, 0.46, 0.31, 0.57, 0.76, 0.20, 0.55

align 4
cube_verts:
    // +Z front face (normal 0,0,1)
    f32 -1.0, -1.0,  1.0, 0.0,   0.0,  0.0,  1.0, 1.0
    f32  1.0, -1.0,  1.0, 1.0,   0.0,  0.0,  1.0, 1.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  0.0,  1.0, 0.0
    f32 -1.0,  1.0,  1.0, 0.0,   0.0,  0.0,  1.0, 0.0
    // -Z back face (normal 0,0,-1)
    f32  1.0, -1.0, -1.0, 0.0,   0.0,  0.0, -1.0, 1.0
    f32 -1.0, -1.0, -1.0, 1.0,   0.0,  0.0, -1.0, 1.0
    f32 -1.0,  1.0, -1.0, 1.0,   0.0,  0.0, -1.0, 0.0
    f32  1.0,  1.0, -1.0, 0.0,   0.0,  0.0, -1.0, 0.0
    // +X right face (normal 1,0,0)
    f32  1.0, -1.0,  1.0, 0.0,   1.0,  0.0,  0.0, 1.0
    f32  1.0, -1.0, -1.0, 1.0,   1.0,  0.0,  0.0, 1.0
    f32  1.0,  1.0, -1.0, 1.0,   1.0,  0.0,  0.0, 0.0
    f32  1.0,  1.0,  1.0, 0.0,   1.0,  0.0,  0.0, 0.0
    // -X left face (normal -1,0,0)
    f32 -1.0, -1.0, -1.0, 0.0,  -1.0,  0.0,  0.0, 1.0
    f32 -1.0, -1.0,  1.0, 1.0,  -1.0,  0.0,  0.0, 1.0
    f32 -1.0,  1.0,  1.0, 1.0,  -1.0,  0.0,  0.0, 0.0
    f32 -1.0,  1.0, -1.0, 0.0,  -1.0,  0.0,  0.0, 0.0
    // +Y top face (normal 0,1,0)
    f32 -1.0,  1.0,  1.0, 0.0,   0.0,  1.0,  0.0, 1.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  1.0,  0.0, 1.0
    f32  1.0,  1.0, -1.0, 1.0,   0.0,  1.0,  0.0, 0.0
    f32 -1.0,  1.0, -1.0, 0.0,   0.0,  1.0,  0.0, 0.0
    // -Y bottom face (normal 0,-1,0)
    f32 -1.0, -1.0, -1.0, 0.0,   0.0, -1.0,  0.0, 1.0
    f32  1.0, -1.0, -1.0, 1.0,   0.0, -1.0,  0.0, 1.0
    f32  1.0, -1.0,  1.0, 1.0,   0.0, -1.0,  0.0, 0.0
    f32 -1.0, -1.0,  1.0, 0.0,   0.0, -1.0,  0.0, 0.0
CUBE_VERTS_BYTES = $ - cube_verts

align 4
cube_indices:
    dword 0,1,2, 0,2,3
    dword 4,5,6, 4,6,7
    dword 8,9,10, 8,10,11
    dword 12,13,14, 12,14,15
    dword 16,17,18, 16,18,19
    dword 20,21,22, 20,22,23
CUBE_IDX_BYTES = $ - cube_indices

s_hdr: byte "ADRENO_HW_TPL1_TEX_PBR: qoi_bytes=", 0
s_cpx: byte " color_pixels=", 0
s_dpx: byte " depth_pixels=", 0
s_em:  byte " emerald_texels=", 0
s_cop: byte " copper_gold_texels=", 0
s_tks: byte " gpu_ticks=", 0
s_nl:  byte "\n", 0

file_end:
