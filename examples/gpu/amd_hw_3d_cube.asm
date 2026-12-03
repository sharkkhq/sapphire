// examples/gpu/amd_hw_3d_cube.asm — Phase 3 Live AMD RDNA 2 Bare-Metal Hardware 3D Rasterizer Proof
// Uses the EXACT SAME portable `shader vertex cube_vs` + `shader fragment cube_fs`, 4x4 MVP matrix,
// and 12-triangle RGB cube geometry as Adreno X1-85 — lowered via `emit ... as amd_rdna2` and
// hardware-rasterized on Radeon RX 6700 XT (AMDGPU_HW_IP_GFX) with Z32_FLOAT (SW_64KB_Z) depth!
//
// Front-visible faces (+Z, -X, +Y) are drawn FIRST and back faces (-Z, +X, -Y) LAST with culling OFF,
// proving the GFX10.3 hardware Depth Block (DB, FRAG_LESS) actively occludes every back-face pixel!
//
// Build & run:
//   ./kyogre build --target x86 examples/gpu/amd_hw_3d_cube.asm -o /tmp/amd_cube && chmod +x /tmp/amd_cube && /tmp/amd_cube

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
BG_RGBA    = 0xff1e1410         // dark slate RGBA8 (R=16, G=20, B=30, A=255)
Z_CLEAR    = 0x3f800000         // 1.0f (swizzle-invariant constant fill!)

// ============================================================================
// Portable Vertex & Fragment Shaders (verbatim identical to Adreno X1-85!)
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

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC, elf.EM_X86_64
    dword elf.EV_CURRENT
    qword _start, phdr - ehdr, 0
    dword 0
    word elf.Elf64Ehdr.SIZE, elf.Elf64Phdr.SIZE, 1, 0, 0, 0
assert $ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    dword elf.PT_LOAD, elf.PF_R | elf.PF_W | elf.PF_X
    qword 0, ehdr, ehdr, file_end - ehdr, mem_end - ehdr, 0x1000
assert $ - phdr == elf.Elf64Phdr.SIZE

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

contract _start
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, xmm0, flags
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

_start:
    // Parse CLI flags: --ppm and/or --dev <path>
    xor eax, eax
    mov [rel g_ppm_mode], eax
    mov [rel g_dev_path], rax
    mov r8, [rsp]               // argc
    mov ecx, 1                  // i = 1
.arg_lp:
    cmp rcx, r8
    jge .args_done
    mov r9, [rsp + 8 + rcx * 8] // argv[i]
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

    // 2. Allocate 1 MiB host-visible GPU slab (IB + VS + FS + VB + MVP + FB + ZB)
    lea rdi, [rel g_dev]
    mov esi, 1048576
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_SHADER_CODE
    lea rcx, [rel g_slab]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail2

    // 3. Sub-allocate GPU buffers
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
    lea r8, [rel g_unif_buf]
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

    // 64 KiB-aligned Z32_FLOAT depth buffer (SW_64KB_Z)
    lea rdi, [rel g_arena]
    mov esi, FB_BYTES
    mov edx, 65536
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_zb_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    // 4. Upload VS, FS, MVP matrix, expand 36 cube vertices, clear FB & ZB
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

    lea rdi, [rel g_unif_buf]
    xor esi, esi
    lea rdx, [rel cube_mvp]
    mov ecx, 64
    call gmem.gpu_buf_upload
    test rax, rax
    jnz .fail3

    // Expand 36 indexed vertices (32B each) directly into g_vb_buf.cpu_va
    mov r8, [rel g_vb_buf + gt.GpuBuffer.cpu_va]
    lea r9, [rel cube_indices]
    lea r10, [rel cube_verts]
    xor ecx, ecx
.exp_v:
    mov eax, [r9 + rcx * 4]
    shl eax, 5                  // corner_idx * 32
    lea r11, [r10 + rax]
    mov rax, [r11 + 0]
    mov [r8 + 0], rax
    mov rax, [r11 + 8]
    mov [r8 + 8], rax
    mov rax, [r11 + 16]
    mov [r8 + 16], rax
    mov rax, [r11 + 24]
    mov [r8 + 24], rax
    add r8, 32
    add ecx, 1
    cmp ecx, 36
    jb .exp_v
    sfence

    // Clear color buffer to BG_RGBA and depth buffer to 1.0f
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
    mov rax, [rel g_unif_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + agfx.AmdGfxDrawDesc.vs_unif_gpu_va], rax
    mov rax, [rel g_fs_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_gpu_va], rax
    mov dword [rel g_desc + agfx.AmdGfxDrawDesc.fs_vgprs], fs_bin.FULLREGS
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

    // 7. Either dump P6 PPM (--ppm) or print verification report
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
    xor r10d, r10d              // color_changed
    xor r11d, r11d              // depth_changed
    xor ecx, ecx
.cnt_lp:
    cmp dword [r8 + rcx * 4], BG_RGBA
    je .cnt_z
    add r10d, 1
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

    // Verify rendered cube pixels, hardware Z32 depth match, and front-face occlusion at center (128,128)
    cmp r10d, 30000
    jb .fail7
    cmp r10d, r11d
    jne .fail8
    mov eax, [r8 + (128 * IMG_W + 128) * 4]
    mov ecx, eax
    and ecx, 0xff               // R < 100 (cyan front face, not reddish/magenta back face)
    cmp ecx, 100
    jae .fail9
    mov ecx, eax
    shr ecx, 8
    and ecx, 0xff               // G > 180
    cmp ecx, 180
    jbe .fail9
    shr eax, 16
    and eax, 0xff               // B > 200
    cmp eax, 200
    jbe .fail9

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
    mov edi, [rel g_depth_px]
    call print_u64
    lea rdi, [rel s_ok4]
    mov esi, s_ok4_end - s_ok4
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
    jmp .fail_cleanup
.fail2: mov edi, 2
    jmp .fail_close
.fail1: mov edi, 1
    call linux.exit

.fail_cleanup:
    push rdi
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call amdgpu.amdgpu_bo_free
    pop rdi
.fail_close:
    push rdi
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    pop rdi
    call linux.exit

emit mem.text
emit fmt.text
emit linux.text
emit gmem.text
emit apm4.text
emit agfx.text
emit amdgpu.text

align 256
vs_bin:
    emit cube_vs as amd_rdna2

align 256
fs_bin:
    emit cube_fs as amd_rdna2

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
s_ok1:     byte "AMD_RDNA2_HW_3D_CUBE_PROVEN: dev=0x"
s_ok1_end:
s_ok2:     byte " color_pixels="
s_ok2_end:
s_ok3:     byte " depth_pixels="
s_ok3_end:
s_ok4:     byte " center_rgba=0x"
s_ok4_end:
s_nl:      byte 10

align 16
file_end:
region bss, address=file_end
    g_dev:      reserve amdgpu.AmdgpuDevice, align=16
    g_slab:     reserve gt.GpuSlab, align=16
    g_arena:    reserve gt.GpuArena, align=16
    g_ib_buf:   reserve gt.GpuBuffer, align=16
    g_vs_buf:   reserve gt.GpuBuffer, align=16
    g_fs_buf:   reserve gt.GpuBuffer, align=16
    g_unif_buf: reserve gt.GpuBuffer, align=16
    g_vb_buf:   reserve gt.GpuBuffer, align=16
    g_fb_buf:   reserve gt.GpuBuffer, align=16
    g_zb_buf:   reserve gt.GpuBuffer, align=16
    g_pm4:      reserve apm4.AmdPm4Stream, align=16
    g_desc:     reserve agfx.AmdGfxDrawDesc, align=16
    g_seq:      reserve u64, align=8
    g_dev_path: reserve u64, align=8
    g_ppm_mode: reserve u32, align=4
    g_color_px: reserve u32, align=4
    g_depth_px: reserve u32, align=4
    g_rgb_buf:  reserve u8[IMG_PIXELS * 3], align=16
mem_end:
end
