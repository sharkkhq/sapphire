// examples/gpu/amd_hw_tex_pbr.asm — Phase 4 Live AMD RDNA 2 Bare-Metal Hardware Texturing + Fragment PBR
// ZERO Vulkan, ZERO OpenGL, ZERO Mesa, ZERO libc!
// Uses the EXACT SAME portable `shader vertex tex_pbr_vs` + `shader fragment tex_pbr_fs`
// (normal interpolation + `sample2d` hardware bilinear texture fetch + Blinn-Phong/GGX PBR specular)
// as Adreno X1-85 — lowered at assembly time via `emit ... as amd_rdna2` (MIMG `image_sample` +
// 256-bit `SQ_IMG_RSRC` T# + 128-bit `SQ_IMG_SAMP` S#) and rendered on Radeon RX 6700 XT / 610M!
//
// Build & run:
//   ./kyogre build --target x86 examples/gpu/amd_hw_tex_pbr.asm -o /tmp/amd_tex && chmod +x /tmp/amd_tex && /tmp/amd_tex
//   /tmp/amd_tex --ppm > /tmp/amd_tex.ppm

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/drm.asm" as drm
import "std/mem.asm" as mem
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_regs.asm" as ag10r
import "std/gpu/amd/gfx10_3d_regs.asm" as ag3d
import "std/gpu/amd/pm4.asm" as apm4
import "std/gpu/amd/gfx.asm" as agfx
import "std/gpu/drm/amdgpu_rt.asm" as amdgpu

IMG_W      = 256
IMG_H      = 256
IMG_PIXELS = IMG_W * IMG_H
FB_BYTES   = IMG_PIXELS * 4
TEX_W      = 64
TEX_H      = 64
TEX_PIXELS = TEX_W * TEX_H
TEX_BYTES  = TEX_PIXELS * 4
BG_RGBA    = 0xff1e1410         // dark slate RGBA8 (R=16, G=20, B=30, A=255)
Z_CLEAR    = 0x3f800000         // 1.0f

// ============================================================================
// Portable Vertex & Textured Fragment PBR Shaders (verbatim identical to Adreno X1-85!)
// Vertex layout (32 bytes = 2x vec4):
//   in_pos = (px, py, pz, u)
//   in_col = (nx, ny, nz, v)
// Varyings:
//   param0 (v8..v11)  = (nx, ny, nz, u)
//   param1 (v12..v15) = (v, 0.0, 0.0, 1.0)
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

    // Hardware GFX10.3 MIMG bilinear 2D texture sample -> v16..v19 (R, G, B, A)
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
    v11 = fmax(v11, v12)

    // NdotH = max(0.0, dot(N, H)); tight specular = (NdotH)^16 * u_spec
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

    // Final lit color: clamp(albedo * (ambient + 0.90 * NdotL) + spec, 0.0, 1.0)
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
// Standalone x86-64 ELF64 Executable Header
// ============================================================================
ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
    word elf.EM_X86_64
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
    dword elf.PF_R | elf.PF_W | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword mem_end - ehdr
    qword 0x1000

// ============================================================================
// Contracts
// ============================================================================
contract print_cstr
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 16
    stack_net 0
end

contract print_u64
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract print_hex
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 80
    stack_net 0
end

contract gen_tile_texture
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract _start
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r12, xmm0, flags
    noreturn
end

align 16
print_cstr:
    frame save align 16
        mov rdx, rsi
        mov rsi, rdi
        mov edi, sys.STDOUT
        call linux.write_all
    end
    ret

align 16
print_u64:
    frame save locals(buf: u8[32]), align 16
        mov rdx, rdi
        lea rdi, [rsp + frame.buf]
        mov esi, 32
        call fmt.u64_dec
        test rdx, rdx
        jz .done
        mov rdx, rax
        lea rsi, [rsp + frame.buf]
        mov edi, sys.STDOUT
        call linux.write_all
    .done:
    end
    ret

align 16
print_hex:
    frame save locals(buf: u8[32]), align 16
        mov rdx, rdi
        lea rdi, [rsp + frame.buf]
        mov esi, 32
        call fmt.u64_hex
        test rdx, rdx
        jz .done
        mov rdx, rax
        lea rsi, [rsp + frame.buf]
        mov edi, sys.STDOUT
        call linux.write_all
    .done:
    end
    ret

// gen_tile_texture(rdi=u32* rgba_64x64): procedural architectural ceramic tile albedo (64x64 RGBA8)
// 4x4 grid of 16x16 tiles alternating warm terracotta and cool teal-slate with dark mortar grout lines.
align 16
gen_tile_texture:
    xor ecx, ecx                // y = 0..63
.ty_lp:
    xor edx, edx                // x = 0..63
.tx_lp:
    mov r8d, edx
    and r8d, 15                 // lx = x & 15
    mov r9d, ecx
    and r9d, 15                 // ly = y & 15
    // Grout line on lx == 0 || ly == 0 || lx == 15 || ly == 15
    test r8d, r8d
    jz .grout
    test r9d, r9d
    jz .grout
    cmp r8d, 15
    je .grout
    cmp r9d, 15
    je .grout
    // Checkerboard tile polarity: ((x >> 4) ^ (y >> 4)) & 1
    mov r10d, edx
    shr r10d, 4
    mov r11d, ecx
    shr r11d, 4
    xor r10d, r11d
    test r10d, 1
    jnz .tile_teal
    // Warm terracotta tile with subtle bevel gradient (R=210+ly*2, G=112+lx*2, B=68+ly)
    lea eax, [r9d * 2 + 210]
    lea r10d, [r8d * 2 + 112]
    lea r11d, [r9d + 68]
    jmp .pack
.tile_teal:
    // Cool slate-teal tile with bevel gradient (R=56+lx*2, G=168+ly*3, B=196+lx*2)
    lea eax, [r8d * 2 + 56]
    lea r10d, [r9d + r9d * 2 + 168]
    lea r11d, [r8d * 2 + 196]
    jmp .pack
.grout:
    // Dark charcoal mortar (R=34, G=38, B=44)
    mov eax, 34
    mov r10d, 38
    mov r11d, 44
.pack:
    and eax, 0xff
    and r10d, 0xff
    and r11d, 0xff
    shl r10d, 8
    shl r11d, 16
    or eax, r10d
    or eax, r11d
    or eax, 0xff000000
    // dst[y*64 + x]
    mov r10d, ecx
    shl r10d, 6
    add r10d, edx
    mov [rdi + r10 * 4], eax
    add edx, 1
    cmp edx, TEX_W
    jb .tx_lp
    add ecx, 1
    cmp ecx, TEX_H
    jb .ty_lp
    ret

_start:
    // Parse CLI flags: --ppm and/or --dev <path>
    xor eax, eax
    mov [rel g_ppm_mode], eax
    mov [rel g_dev_path], rax
    mov r8, [rsp]
    mov ecx, 1
.arg_lp:
    cmp rcx, r8
    jge .args_done
    mov r9, [rsp + 8 + rcx * 8]
    cmp dword [r9], 0x70702d2d  // "--pp"
    jne .chk_dev
    cmp word [r9 + 4], 0x006d   // "m\0"
    jne .chk_dev
    mov dword [rel g_ppm_mode], 1
    jmp .arg_nx
.chk_dev:
    cmp dword [r9], 0x65642d2d  // "--de"
    jne .arg_nx
    cmp word [r9 + 4], 0x0076   // "v\0"
    jne .arg_nx
    add ecx, 1
    cmp rcx, r8
    jge .args_done
    mov r9, [rsp + 8 + rcx * 8]
    mov [rel g_dev_path], r9
.arg_nx:
    add ecx, 1
    jmp .arg_lp
.args_done:

    // 1. Open requested render node (--dev <path>) or auto-select discrete AMD RDNA2 GPU
    mov rsi, [rel g_dev_path]
    test rsi, rsi
    jz .open_auto
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_open_path
    jmp .open_chk
.open_auto:
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_open_auto
.open_chk:
    test rax, rax
    jnz .fail1

    // 2. Allocate 1 MiB host-visible GPU slab
    lea rdi, [rel g_dev]
    mov esi, 1048576
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_SHADER_CODE
    lea rcx, [rel g_slab]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail2

    // 3. Sub-allocate GPU buffers (IB, VS, FS, VS_UNIF, FS_UNIF, TEX_TABLE, TEX, VB, FB, ZB)
    lea rdi, [rel g_arena]
    lea rsi, [rel g_slab]
    call gmem.gpu_arena_init
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, 8192
    mov edx, 256
    mov ecx, gt.GPU_MEM_CMD_BUFFER
    lea r8, [rel g_ib_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, vs_bin.SIZE
    mov edx, 256
    mov ecx, gt.GPU_MEM_SHADER_CODE
    lea r8, [rel g_vs_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, fs_bin.SIZE
    mov edx, 256
    mov ecx, gt.GPU_MEM_SHADER_CODE
    lea r8, [rel g_fs_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_vs_unif_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_fs_unif_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_tex_tbl_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, TEX_BYTES
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_tex_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, 36 * 32
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_vb_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, FB_BYTES
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_fb_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_arena]
    mov esi, FB_BYTES
    mov edx, 65536
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_zb_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    // 4. Upload VS, FS, MVP (col-major), PBR lighting uniforms, VB (36 verts), procedural 64x64 texture & T#/S#
    lea rdi, [rel g_vs_buf]
    xor esi, esi
    lea rdx, [rel vs_bin]
    mov ecx, vs_bin.SIZE
    call gmem.gpu_buf_upload
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_fs_buf]
    xor esi, esi
    lea rdx, [rel fs_bin]
    mov ecx, fs_bin.SIZE
    call gmem.gpu_buf_upload
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_vs_unif_buf]
    xor esi, esi
    lea rdx, [rel cube_mvp_cm]
    mov ecx, 64
    call gmem.gpu_buf_upload
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_fs_unif_buf]
    xor esi, esi
    lea rdx, [rel pbr_unifs]
    mov ecx, 32
    call gmem.gpu_buf_upload
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_vb_buf]
    xor esi, esi
    lea rdx, [rel cube_vbo]
    mov ecx, 36 * 32
    call gmem.gpu_buf_upload
    test rax, rax
    jnz .fail3

    // Generate 64x64 RGBA8 procedural tile texture directly into GPU buffer
    mov rdi, [rel g_tex_buf + gt.GpuBuffer.cpu_va]
    call gen_tile_texture

    // Build GFX10.3 linear RGBA8 2D T# + bilinear REPEAT S# in g_tex_tbl_buf slot 0
    mov rdi, [rel g_tex_tbl_buf + gt.GpuBuffer.cpu_va]
    mov rsi, [rel g_tex_buf + gt.GpuBuffer.gpu_va]
    mov edx, TEX_W
    mov ecx, TEX_H
    mov r8d, agfx.AMD_TEX_FILTER_BILINEAR
    xor r9d, r9d                // agfx.AMD_TEX_CLAMP_REPEAT = 0
    call agfx.amd_gfx_write_tex_desc
    test rax, rax
    jz .fail4
    sfence

    // Clear color buffer and depth buffer
    lea rdi, [rel g_fb_buf]
    xor esi, esi
    mov edx, BG_RGBA
    mov ecx, IMG_PIXELS
    call gmem.gpu_buf_fill_u32
    test rax, rax
    jnz .fail3

    lea rdi, [rel g_zb_buf]
    xor esi, esi
    mov edx, Z_CLEAR
    mov ecx, IMG_PIXELS
    call gmem.gpu_buf_fill_u32
    test rax, rax
    jnz .fail3

    // 5. Build GFX10.3 3D PM4 command buffer
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_ib_buf + gt.GpuBuffer.cpu_va]
    mov edx, 2048
    call apm4.amd_pm4_init
    test rax, rax
    jz .fail4

    lea rdi, [rel g_desc]
    mov esi, agfx.AmdGfxDrawDesc.SIZE
    call mem.zero
    mov rax, [rel g_fb_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + agfx.AmdGfxDrawDesc.color_gpu_va], rax
    mov dword [rel g_desc + agfx.AmdGfxDrawDesc.width], IMG_W
    mov dword [rel g_desc + agfx.AmdGfxDrawDesc.height], IMG_H
    mov rax, [rel g_zb_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + agfx.AmdGfxDrawDesc.depth_gpu_va], rax
    mov rax, [rel g_vs_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + agfx.AmdGfxDrawDesc.vs_gpu_va], rax
    mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vs_vgprs], vs_bin.FULLREGS
    mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vs_num_params], vs_bin.CONSTVEC4S
    mov rax, [rel g_vs_unif_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + agfx.AmdGfxDrawDesc.vs_unif_gpu_va], rax
    mov rax, [rel g_fs_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_gpu_va], rax
    mov dword [rel g_desc + agfx.AmdGfxDrawDesc.fs_vgprs], fs_bin.FULLREGS
    mov rax, [rel g_fs_unif_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_unif_gpu_va], rax
    mov rax, [rel g_tex_tbl_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_tex_table_gpu_va], rax
    mov rax, [rel g_vb_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + agfx.AmdGfxDrawDesc.vb_gpu_va], rax
    mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vb_stride], 32
    mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vertex_count], 36

    lea rdi, [rel g_pm4]
    lea rsi, [rel g_desc]
    call agfx.amd_gfx_emit_draw
    test rax, rax
    jz .fail4

    lea rdi, [rel g_pm4]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    test rax, rax
    jz .fail4

    // 6. Submit IB to AMDGPU_HW_IP_GFX (0) ring 0 and wait
    lea rdi, [rel g_pm4]
    call apm4.amd_pm4_len_bytes
    mov r8d, eax
    lea rdi, [rel g_dev]
    xor esi, esi                // drm.AMDGPU_HW_IP_GFX = 0
    xor edx, edx
    mov rcx, [rel g_ib_buf + gt.GpuBuffer.gpu_va]
    lea r9, [rel g_seq]
    call amdgpu.amdgpu_submit_ib
    test rax, rax
    jnz .fail5

    lea rdi, [rel g_dev]
    xor esi, esi                // drm.AMDGPU_HW_IP_GFX = 0
    xor edx, edx
    mov rcx, [rel g_seq]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    test rax, rax
    jnz .fail6

    // 7. Either dump P6 PPM (--ppm) or verify textured PBR output
    cmp dword [rel g_ppm_mode], 0
    je .report

    lea rdi, [rel s_ppm_hdr]
    mov esi, s_ppm_hdr_end - s_ppm_hdr
    call print_cstr

    mov r8, [rel g_fb_buf + gt.GpuBuffer.cpu_va]
    lea r9, [rel g_rgb_buf]
    mov ecx, IMG_PIXELS
.pack_rgb:
    mov eax, [r8]
    mov [r9], al
    shr eax, 8
    mov [r9 + 1], al
    shr eax, 8
    mov [r9 + 2], al
    add r8, 4
    add r9, 3
    sub ecx, 1
    jnz .pack_rgb

    lea rdi, [rel g_rgb_buf]
    mov esi, IMG_PIXELS * 3
    call print_cstr
    jmp .cleanup

.report:
    mov r8, [rel g_fb_buf + gt.GpuBuffer.cpu_va]
    mov r9, [rel g_zb_buf + gt.GpuBuffer.cpu_va]
    xor r10d, r10d              // color_px
    xor r11d, r11d              // depth_px
    xor edx, edx                // warm_px (R > B + 40: sunlit terracotta tiles)
    xor esi, esi                // cool_px (B > R + 40: sunlit teal tiles)
    xor ecx, ecx
.cnt_lp:
    mov eax, [r8 + rcx * 4]
    cmp eax, BG_RGBA
    je .cnt_z
    add r10d, 1
    // Classify warm (terracotta) vs cool (teal) textured pixels to prove real T#/S# texture sampling
    mov edi, eax
    and edi, 0xff               // R
    shr eax, 16
    and eax, 0xff               // B
    add eax, 40
    cmp edi, eax
    jbe .chk_cool
    add edx, 1
    jmp .cnt_z
.chk_cool:
    sub eax, 40                 // restore B
    add edi, 40                 // R + 40
    cmp eax, edi
    jbe .cnt_z
    add esi, 1
.cnt_z:
    cmp dword [r9 + rcx * 4], Z_CLEAR
    je .cnt_nx
    add r11d, 1
.cnt_nx:
    add ecx, 1
    cmp ecx, IMG_PIXELS
    jb .cnt_lp

    mov [rel g_color_px], r10d
    mov [rel g_depth_px], r11d
    mov [rel g_warm_px], edx
    mov [rel g_cool_px], esi

    // Verify full cube coverage, exact Z32 depth match, and both warm+cool textured tile regions!
    cmp r10d, 30000
    jb .fail7
    cmp r10d, r11d
    jne .fail8
    cmp edx, 5000
    jb .fail9
    cmp esi, 5000
    jb .fail9

    lea rdi, [rel s_ok1]
    mov esi, s_ok1_end - s_ok1
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.device_id]
    call print_hex
    lea rdi, [rel s_ok2]
    mov esi, s_ok2_end - s_ok2
    call print_cstr
    mov edi, [rel g_color_px]
    call print_u64
    lea rdi, [rel s_ok3]
    mov esi, s_ok3_end - s_ok3
    call print_cstr
    mov edi, [rel g_warm_px]
    call print_u64
    lea rdi, [rel s_ok4]
    mov esi, s_ok4_end - s_ok4
    call print_cstr
    mov edi, [rel g_cool_px]
    call print_u64
    lea rdi, [rel s_ok5]
    mov esi, s_ok5_end - s_ok5
    call print_cstr
    mov r8, [rel g_fb_buf + gt.GpuBuffer.cpu_va]
    mov edi, [r8 + (128 * IMG_W + 128) * 4]
    call print_hex
    lea rdi, [rel s_nl]
    mov esi, 1
    call print_cstr

.cleanup:
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    xor edi, edi
    call linux.exit

.fail9: mov edi, 9
    jmp .fail_cleanup
.fail8: mov edi, 8
    jmp .fail_cleanup
.fail7: mov edi, 7
    jmp .fail_cleanup
.fail6: mov edi, 6
    jmp .fail_cleanup
.fail5: mov edi, 5
    jmp .fail_cleanup
.fail4: mov edi, 4
    jmp .fail_cleanup
.fail3: mov edi, 3
.fail_cleanup:
    mov r12d, edi
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    mov edi, r12d
    call linux.exit
.fail2:
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    mov edi, 2
    call linux.exit
.fail1:
    mov edi, 1
    call linux.exit

// ============================================================================
// Imported Library Code Regions
// ============================================================================
emit mem.text
emit fmt.text
emit linux.text
emit gmem.text
emit apm4.text
emit agfx.text
emit amdgpu.text

// ============================================================================
// Read-Only Data: RDNA 2 Wave32 VS/FS, Col-Major MVP, PBR Lighting, 36-Vert Textured Cube
// ============================================================================
align 256
vs_bin:
    emit tex_pbr_vs as amd_rdna2
assert (vs_bin.SIZE & 255) == 0

align 256
fs_bin:
    emit tex_pbr_fs as amd_rdna2
assert (fs_bin.SIZE & 255) == 0

// Column-major 4x4 MVP matrix (transpose of row-major cube_mvp, matching tex_pbr_vs uniform slots 0..15)
align 16
cube_mvp_cm:
    f32  1.9531398,  0.5771752,  0.5966317,  0.5369685   // col 0: m00, m10, m20, m30
    f32  0.0000000,  2.2054938, -0.4519296, -0.4067366   // col 1: m01, m11, m21, m31
    f32  1.4190391, -0.7944135, -0.8211931, -0.7390738   // col 2: m02, m12, m22, m32
    f32  0.0000000,  0.0000000,  3.5555556,  4.2000000   // col 3: m03, m13, m23, m33

// PBR fragment uniforms: L=(0.35, 0.72, 0.60), H=(0.12, 0.62, 0.78), amb=0.20, spec=0.55
align 16
pbr_unifs:
    f32  0.35, 0.72, 0.60, 0.12, 0.62, 0.78, 0.20, 0.55

// 36 vertices (32B each: pos.xyz, u, norm.xyz, v) — Front(+Z), Left(-X), Top(+Y) FIRST; Back/Right/Bottom LAST
align 16
cube_vbo:
    // Front (+Z): normal (0, 0, 1)
    f32 -1.0, -1.0,  1.0, 0.0,   0.0,  0.0,  1.0, 1.0
    f32  1.0, -1.0,  1.0, 1.0,   0.0,  0.0,  1.0, 1.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  0.0,  1.0, 0.0
    f32 -1.0, -1.0,  1.0, 0.0,   0.0,  0.0,  1.0, 1.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  0.0,  1.0, 0.0
    f32 -1.0,  1.0,  1.0, 0.0,   0.0,  0.0,  1.0, 0.0
    // Left (-X): normal (-1, 0, 0)
    f32 -1.0, -1.0, -1.0, 0.0,  -1.0,  0.0,  0.0, 1.0
    f32 -1.0, -1.0,  1.0, 1.0,  -1.0,  0.0,  0.0, 1.0
    f32 -1.0,  1.0,  1.0, 1.0,  -1.0,  0.0,  0.0, 0.0
    f32 -1.0, -1.0, -1.0, 0.0,  -1.0,  0.0,  0.0, 1.0
    f32 -1.0,  1.0,  1.0, 1.0,  -1.0,  0.0,  0.0, 0.0
    f32 -1.0,  1.0, -1.0, 0.0,  -1.0,  0.0,  0.0, 0.0
    // Top (+Y): normal (0, 1, 0)
    f32 -1.0,  1.0, -1.0, 0.0,   0.0,  1.0,  0.0, 0.0
    f32 -1.0,  1.0,  1.0, 0.0,   0.0,  1.0,  0.0, 1.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  1.0,  0.0, 1.0
    f32 -1.0,  1.0, -1.0, 0.0,   0.0,  1.0,  0.0, 0.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  1.0,  0.0, 1.0
    f32  1.0,  1.0, -1.0, 1.0,   0.0,  1.0,  0.0, 0.0
    // Back (-Z): normal (0, 0, -1)
    f32  1.0, -1.0, -1.0, 0.0,   0.0,  0.0, -1.0, 1.0
    f32 -1.0, -1.0, -1.0, 1.0,   0.0,  0.0, -1.0, 1.0
    f32 -1.0,  1.0, -1.0, 1.0,   0.0,  0.0, -1.0, 0.0
    f32  1.0, -1.0, -1.0, 0.0,   0.0,  0.0, -1.0, 1.0
    f32 -1.0,  1.0, -1.0, 1.0,   0.0,  0.0, -1.0, 0.0
    f32  1.0,  1.0, -1.0, 0.0,   0.0,  0.0, -1.0, 0.0
    // Right (+X): normal (1, 0, 0)
    f32  1.0, -1.0,  1.0, 0.0,   1.0,  0.0,  0.0, 1.0
    f32  1.0, -1.0, -1.0, 1.0,   1.0,  0.0,  0.0, 1.0
    f32  1.0,  1.0, -1.0, 1.0,   1.0,  0.0,  0.0, 0.0
    f32  1.0, -1.0,  1.0, 0.0,   1.0,  0.0,  0.0, 1.0
    f32  1.0,  1.0, -1.0, 1.0,   1.0,  0.0,  0.0, 0.0
    f32  1.0,  1.0,  1.0, 0.0,   1.0,  0.0,  0.0, 0.0
    // Bottom (-Y): normal (0, -1, 0)
    f32 -1.0, -1.0, -1.0, 0.0,   0.0, -1.0,  0.0, 0.0
    f32  1.0, -1.0, -1.0, 1.0,   0.0, -1.0,  0.0, 0.0
    f32  1.0, -1.0,  1.0, 1.0,   0.0, -1.0,  0.0, 1.0
    f32 -1.0, -1.0, -1.0, 0.0,   0.0, -1.0,  0.0, 0.0
    f32  1.0, -1.0,  1.0, 1.0,   0.0, -1.0,  0.0, 1.0
    f32 -1.0, -1.0,  1.0, 0.0,   0.0, -1.0,  0.0, 1.0

s_ppm_hdr:  byte "P6", 10, "256 256", 10, "255", 10
s_ppm_hdr_end:
s_ok1:      byte "AMD_RDNA2_HW_TEX_PBR_PROVEN: dev=0x"
s_ok1_end:
s_ok2:      byte " pixels="
s_ok2_end:
s_ok3:      byte " warm_tile_px="
s_ok3_end:
s_ok4:      byte " cool_tile_px="
s_ok4_end:
s_ok5:      byte " center_rgba=0x"
s_ok5_end:
s_nl:       byte 10

align 16
file_end:
region bss, address=file_end
    g_dev:          reserve amdgpu.AmdgpuDevice, align=16
    g_slab:         reserve gt.GpuSlab, align=16
    g_arena:        reserve gt.GpuArena, align=16
    g_ib_buf:       reserve gt.GpuBuffer, align=16
    g_vs_buf:       reserve gt.GpuBuffer, align=16
    g_fs_buf:       reserve gt.GpuBuffer, align=16
    g_vs_unif_buf:  reserve gt.GpuBuffer, align=16
    g_fs_unif_buf:  reserve gt.GpuBuffer, align=16
    g_tex_tbl_buf:  reserve gt.GpuBuffer, align=16
    g_tex_buf:      reserve gt.GpuBuffer, align=16
    g_vb_buf:       reserve gt.GpuBuffer, align=16
    g_fb_buf:       reserve gt.GpuBuffer, align=16
    g_zb_buf:       reserve gt.GpuBuffer, align=16
    g_pm4:          reserve apm4.AmdPm4Stream, align=16
    g_desc:         reserve agfx.AmdGfxDrawDesc, align=16
    g_seq:          reserve u64, align=8
    g_dev_path:     reserve u64, align=8
    g_ppm_mode:     reserve u32, align=4
    g_color_px:     reserve u32, align=4
    g_depth_px:     reserve u32, align=4
    g_warm_px:      reserve u32, align=4
    g_cool_px:      reserve u32, align=4
    g_rgb_buf:      reserve u8[IMG_PIXELS * 3], align=16
    mem_end:
end
