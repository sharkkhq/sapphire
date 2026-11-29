// examples/gpu/amd_pbr_viewer.asm — Interactive Bare-Metal AMD RDNA 2 Wayland/X11 3D PBR Viewer
// ZERO Vulkan, ZERO OpenGL, ZERO Mesa, ZERO libwayland-client, ZERO libX11, ZERO libc!
// 100% pure self-hosted Kyogre x86-64 assembly + portable RDNA 2 Wave32 shaders:
//   - Unified zero-dep Linux windowing (`std/os/linux_window.asm`: native Wayland + X11 fallback)
//   - Bare-metal GFX10.3 3D rasterizer (`std/gpu/amd/gfx.asm`) with PKT3_DRAW_INDEX_2 (u32 indices),
//     Z32_FLOAT hardware depth (SW_64KB_Z_X), hardware MIMG bilinear `image_sample` (T#/S#), and
//     zero-swizzle BGRA8/XRGB8888 direct render target (`color_swap = 1`)!
//   - Live SSE2 camera orbit + world-locked PBR specular lighting!
//
// Controls:
//   Left-drag / WASD / Arrow keys : orbit camera
//   Space                         : pause / resume auto-spin
//   R                             : reset camera
//   Esc / Q / Window Close        : exit cleanly
//
// CLI flags:
//   --wayland      force native Wayland backend
//   --x11          force native X11 backend
//   --dev <path>   select DRM render node (e.g. /dev/dri/renderD129)
//   --frames <N>   render N frames then exit (useful for automated tests)

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/drm.asm" as drm
import "std/abi/wayland.asm" as wl
import "std/mem.asm" as mem
import "std/os/linux.asm" as linux
import "std/os/wayland.asm" as wayland
import "std/os/x11.asm" as x11
import "std/os/linux_window.asm" as lwin
import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_regs.asm" as ag10r
import "std/gpu/amd/gfx10_3d_regs.asm" as ag3d
import "std/gpu/amd/pm4.asm" as apm4
import "std/gpu/amd/gfx.asm" as agfx
import "std/gpu/drm/amdgpu_rt.asm" as amdgpu

WIN_W      = 512
WIN_H      = 512
IMG_PIXELS = WIN_W * WIN_H
FB_BYTES   = IMG_PIXELS * 4
TEX_W      = 64
TEX_H      = 64
TEX_BYTES  = TEX_W * TEX_H * 4
BG_XRGB    = 0xff121622         // deep midnight slate XRGB8888 (R=18, G=22, B=34)
Z_CLEAR    = 0x3f800000         // 1.0f

// ============================================================================
// Portable Vertex & Textured Fragment PBR Shaders (identical to Adreno & RDNA 2)
// ============================================================================
shader vertex viewer_vs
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

shader fragment viewer_fs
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

    (v16, v17, v18, v19) = sample2d(albedo, v7, v8)

    v9  = fmul(v4, v4)
    v9  = fma(v5, v5, v9)
    v9  = fma(v6, v6, v9)
    v10 = 0.0001
    v9  = fadd(v9, v10)
    v9  = frsq(v9)
    v4  = fmul(v4, v9)
    v5  = fmul(v5, v9)
    v6  = fmul(v6, v9)

    v10 = u_lx
    v11 = fmul(v4, v10)
    v10 = u_ly
    v11 = fma(v5, v10, v11)
    v10 = u_lz
    v11 = fma(v6, v10, v11)
    v12 = 0.0
    v11 = fmax(v11, v12)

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
contract fast_sin_f32
    inputs    xmm0
    outputs   xmm0
    clobbers  rax, xmm1..xmm5, flags
    stack_max 0
    stack_net 0
end

contract update_camera_uniforms
    inputs    rdi, rsi, xmm0, xmm1
    outputs   none
    clobbers  rax, xmm0..xmm11, flags
    stack_max 48
    stack_net 0
end

contract gen_tile_texture
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract parse_u32
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rdi, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Pure SSE2 Math & Procedural Texture Helpers
// ============================================================================

// fast_sin_f32(xmm0=angle_rad) -> xmm0=sin(angle_rad)
// Range-reduces to [-pi/2, pi/2] and evaluates degree-7 minimax/Taylor polynomial (< 2e-5 error).
align 16
fast_sin_f32:
    // x = x - round(x / 2pi) * 2pi -> [-pi, pi]
    movss xmm1, xmm0
    mulss xmm1, [rel f_inv_2pi]
    cvtss2si eax, xmm1
    cvtsi2ss xmm1, eax
    mulss xmm1, [rel f_2pi]
    subss xmm0, xmm1
    // Fold |x| > pi/2 via x = sign(x)*pi - x
    movss xmm1, xmm0
    andps xmm1, [rel f_abs_mask]
    comiss xmm1, [rel f_half_pi]
    jbe .poly
    movss xmm2, [rel f_pi]
    xorps xmm3, xmm3
    comiss xmm0, xmm3
    jae .pos_fold
    xorps xmm2, [rel f_sign_mask]
.pos_fold:
    subss xmm2, xmm0
    movss xmm0, xmm2
.poly:
    // sin(x) ~= x * (1 + x^2 * (-1/6 + x^2 * (1/120 + x^2 * (-1/5040))))
    movss xmm1, xmm0
    mulss xmm1, xmm1            // x^2
    movss xmm2, [rel f_s7]
    mulss xmm2, xmm1
    addss xmm2, [rel f_s5]
    mulss xmm2, xmm1
    addss xmm2, [rel f_s3]
    mulss xmm2, xmm1
    addss xmm2, [rel f_one]
    mulss xmm0, xmm2
    ret

// update_camera_uniforms(rdi=f32[16] mvp_out, rsi=f32[8] pbr_out, xmm0=yaw, xmm1=pitch)
// Writes column-major 4x4 MVP and object-space world-locked light L + half-vector H!
align 16
update_camera_uniforms:
    frame save rbx, r12, locals(sy: f32, cy: f32, sp: f32, cp: f32), align 16
        mov rbx, rdi                // mvp_out
        mov r12, rsi                // pbr_out
        movss [rsp + frame.sp], xmm1 // temp stash pitch
        movss [rsp + frame.cy], xmm0 // temp stash yaw

        // sy = sin(yaw), cy = sin(yaw + pi/2)
        call fast_sin_f32
        movss [rsp + frame.sy], xmm0
        movss xmm0, [rsp + frame.cy]
        addss xmm0, [rel f_half_pi]
        call fast_sin_f32
        movss [rsp + frame.cy], xmm0

        // sp = sin(pitch), cp = sin(pitch + pi/2)
        movss xmm0, [rsp + frame.sp]
        movss [rsp + frame.cp], xmm0
        call fast_sin_f32
        movss [rsp + frame.sp], xmm0
        movss xmm0, [rsp + frame.cp]
        addss xmm0, [rel f_half_pi]
        call fast_sin_f32
        movss [rsp + frame.cp], xmm0

        // Load sy=xmm6, cy=xmm7, sp=xmm8, cp=xmm9, fov=xmm10 (2.2), A=xmm11 (1.025641)
        movss xmm6, [rsp + frame.sy]
        movss xmm7, [rsp + frame.cy]
        movss xmm8, [rsp + frame.sp]
        movss xmm9, [rsp + frame.cp]
        movss xmm10, [rel f_fov]
        movss xmm11, [rel f_proj_a]

        // Col 0: (fov*cy, fov*sp*sy, A*cp*sy, cp*sy)
        movss xmm0, xmm10
        mulss xmm0, xmm7
        movss [rbx + 0], xmm0
        movss xmm0, xmm10
        mulss xmm0, xmm8
        mulss xmm0, xmm6
        movss [rbx + 4], xmm0
        movss xmm1, xmm9
        mulss xmm1, xmm6            // cp*sy
        movss xmm0, xmm11
        mulss xmm0, xmm1
        movss [rbx + 8], xmm0
        movss [rbx + 12], xmm1

        // Col 1: (0, fov*cp, -A*sp, -sp)
        xorps xmm0, xmm0
        movss [rbx + 16], xmm0
        movss xmm0, xmm10
        mulss xmm0, xmm9
        movss [rbx + 20], xmm0
        movss xmm1, xmm8
        xorps xmm1, [rel f_sign_mask] // -sp
        movss xmm0, xmm11
        mulss xmm0, xmm1
        movss [rbx + 24], xmm0
        movss [rbx + 28], xmm1

        // Col 2: (fov*sy, -fov*sp*cy, -A*cp*cy, -cp*cy)
        movss xmm0, xmm10
        mulss xmm0, xmm6
        movss [rbx + 32], xmm0
        movss xmm0, xmm10
        mulss xmm0, xmm8
        mulss xmm0, xmm7
        xorps xmm0, [rel f_sign_mask]
        movss [rbx + 36], xmm0
        movss xmm1, xmm9
        mulss xmm1, xmm7
        xorps xmm1, [rel f_sign_mask] // -cp*cy
        movss xmm0, xmm11
        mulss xmm0, xmm1
        movss [rbx + 40], xmm0
        movss [rbx + 44], xmm1

        // Col 3: (0, 0, A*4.2 + B, 4.2)
        xorps xmm0, xmm0
        movss [rbx + 48], xmm0
        movss [rbx + 52], xmm0
        movss xmm0, [rel f_proj_z3]
        movss [rbx + 56], xmm0
        movss xmm0, [rel f_zdist]
        movss [rbx + 60], xmm0

        // Rotate view-space Light Lv=(0.40, 0.70, 0.59) and Half-vec Hv=(0.20, 0.37, 0.90) by R^T into object space!
        // R^T * v = (cy*vx + sp*sy*vy - cp*sy*vz,  cp*vy + sp*vz,  sy*vx - sp*cy*vy + cp*cy*vz)
        // Light L:
        movss xmm0, [rel f_lx]
        movss xmm1, [rel f_ly]
        movss xmm2, [rel f_lz]
        // L_obj.x = cy*vx + sp*sy*vy - cp*sy*vz
        movss xmm3, xmm7
        mulss xmm3, xmm0
        movss xmm4, xmm8
        mulss xmm4, xmm6
        mulss xmm4, xmm1
        addss xmm3, xmm4
        movss xmm4, xmm9
        mulss xmm4, xmm6
        mulss xmm4, xmm2
        subss xmm3, xmm4
        movss [r12 + 0], xmm3
        // L_obj.y = cp*vy + sp*vz
        movss xmm3, xmm9
        mulss xmm3, xmm1
        movss xmm4, xmm8
        mulss xmm4, xmm2
        addss xmm3, xmm4
        movss [r12 + 4], xmm3
        // L_obj.z = sy*vx - sp*cy*vy + cp*cy*vz
        movss xmm3, xmm6
        mulss xmm3, xmm0
        movss xmm4, xmm8
        mulss xmm4, xmm7
        mulss xmm4, xmm1
        subss xmm3, xmm4
        movss xmm4, xmm9
        mulss xmm4, xmm7
        mulss xmm4, xmm2
        addss xmm3, xmm4
        movss [r12 + 8], xmm3

        // Half-vector H:
        movss xmm0, [rel f_hx]
        movss xmm1, [rel f_hy]
        movss xmm2, [rel f_hz]
        movss xmm3, xmm7
        mulss xmm3, xmm0
        movss xmm4, xmm8
        mulss xmm4, xmm6
        mulss xmm4, xmm1
        addss xmm3, xmm4
        movss xmm4, xmm9
        mulss xmm4, xmm6
        mulss xmm4, xmm2
        subss xmm3, xmm4
        movss [r12 + 12], xmm3
        movss xmm3, xmm9
        mulss xmm3, xmm1
        movss xmm4, xmm8
        mulss xmm4, xmm2
        addss xmm3, xmm4
        movss [r12 + 16], xmm3
        movss xmm3, xmm6
        mulss xmm3, xmm0
        movss xmm4, xmm8
        mulss xmm4, xmm7
        mulss xmm4, xmm1
        subss xmm3, xmm4
        movss xmm4, xmm9
        mulss xmm4, xmm7
        mulss xmm4, xmm2
        addss xmm3, xmm4
        movss [r12 + 20], xmm3

        movss xmm0, [rel f_amb]
        movss [r12 + 24], xmm0
        movss xmm0, [rel f_spec]
        movss [r12 + 28], xmm0
    end
    ret

// gen_tile_texture(rdi=u32* rgba_64x64): procedural warm terracotta & cool teal architectural ceramic tile
align 16
gen_tile_texture:
    xor ecx, ecx
.ty:
    xor edx, edx
.tx:
    mov r8d, edx
    and r8d, 15
    mov r9d, ecx
    and r9d, 15
    test r8d, r8d
    jz .grout
    test r9d, r9d
    jz .grout
    cmp r8d, 15
    je .grout
    cmp r9d, 15
    je .grout
    mov r10d, edx
    shr r10d, 4
    mov r11d, ecx
    shr r11d, 4
    xor r10d, r11d
    test r10d, 1
    jnz .teal
    lea eax, [r9d * 2 + 215]
    lea r10d, [r8d * 2 + 110]
    lea r11d, [r9d + 64]
    jmp .pack
.teal:
    lea eax, [r8d * 2 + 48]
    lea r10d, [r9d + r9d * 2 + 168]
    lea r11d, [r8d * 2 + 202]
    jmp .pack
.grout:
    mov eax, 32
    mov r10d, 36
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
    mov r10d, ecx
    shl r10d, 6
    add r10d, edx
    mov [rdi + r10 * 4], eax
    add edx, 1
    cmp edx, TEX_W
    jb .tx
    add ecx, 1
    cmp ecx, TEX_H
    jb .ty
    ret

// parse_u32(rdi=cstr) -> rax=val
parse_u32:
    xor eax, eax
    test rdi, rdi
    jz .done
.lp:
    movzx ecx, byte [rdi]
    sub ecx, '0'
    cmp ecx, 9
    ja .done
    imul eax, eax, 10
    add eax, ecx
    add rdi, 1
    jmp .lp
.done:
    ret

// ============================================================================
// Entry Point
// ============================================================================
_start:
    // Save envp = &argv[argc + 1]
    mov r8, [rsp]               // argc
    lea rax, [rsp + 16 + r8 * 8]
    mov [rel g_envp], rax

    // Parse CLI flags: --wayland, --x11, --dev <path>, --frames <N>
    mov dword [rel g_win_mode], lwin.LINUX_WIN_AUTO
    mov qword [rel g_dev_path], 0
    mov dword [rel g_max_frames], 0
    mov ecx, 1
.arg_lp:
    cmp rcx, r8
    jge .args_done
    mov r9, [rsp + 8 + rcx * 8]
    cmp dword [r9], 0x61772d2d  // "--wa"
    jne .chk_x11
    mov dword [rel g_win_mode], lwin.LINUX_WIN_WAYLAND
    jmp .arg_nx
.chk_x11:
    cmp dword [r9], 0x31782d2d  // "--x1"
    jne .chk_dev
    mov dword [rel g_win_mode], lwin.LINUX_WIN_X11
    jmp .arg_nx
.chk_dev:
    cmp dword [r9], 0x65642d2d  // "--de"
    jne .chk_frm
    add ecx, 1
    cmp rcx, r8
    jge .args_done
    mov r9, [rsp + 8 + rcx * 8]
    mov [rel g_dev_path], r9
    jmp .arg_nx
.chk_frm:
    cmp dword [r9], 0x72662d2d  // "--fr"
    jne .arg_nx
    add ecx, 1
    cmp rcx, r8
    jge .args_done
    mov rdi, [rsp + 8 + rcx * 8]
    push rcx
    push r8
    call parse_u32
    pop r8
    pop rcx
    mov [rel g_max_frames], eax
.arg_nx:
    add ecx, 1
    jmp .arg_lp
.args_done:

    // 1. Open Wayland or X11 window (512x512)
    mov ecx, [rel g_win_mode]
    shl ecx, 24
    or ecx, WIN_W
    lea rdi, [rel g_win]
    lea rsi, [rel g_inp]
    mov rdx, [rel g_envp]
    mov r8d, WIN_H
    lea r9, [rel s_title]
    call lwin.win_open_backend
    test rax, rax
    jnz .fail_win

    // 2. Open AMD RDNA 2 GPU
    mov rsi, [rel g_dev_path]
    test rsi, rsi
    jz .gpu_auto
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_open_path
    jmp .gpu_chk
.gpu_auto:
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_open_auto
.gpu_chk:
    test rax, rax
    jnz .fail_gpu

    // 3. Allocate 4 MiB host-visible GPU slab (512x512 FB=1MiB, ZB=1MiB + shaders/VB/IB/tex)
    lea rdi, [rel g_dev]
    mov esi, 4194304
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_SHADER_CODE
    lea rcx, [rel g_slab]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail_bo

    lea rdi, [rel g_arena]
    lea rsi, [rel g_slab]
    call gmem.gpu_arena_init
    test rax, rax
    jnz .fail_init

    // Sub-allocate all GPU buffers
    lea rdi, [rel g_arena]
    mov esi, 8192
    mov edx, 256
    mov ecx, gt.GPU_MEM_CMD_BUFFER
    lea r8, [rel g_ib_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, vs_bin.SIZE
    mov edx, 256
    mov ecx, gt.GPU_MEM_SHADER_CODE
    lea r8, [rel g_vs_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, fs_bin.SIZE
    mov edx, 256
    mov ecx, gt.GPU_MEM_SHADER_CODE
    lea r8, [rel g_fs_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_vs_unif_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_fs_unif_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_tex_tbl_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, TEX_BYTES
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_tex_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 24 * 32
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_vb_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 36 * 4
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_idx_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, FB_BYTES
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_fb_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, FB_BYTES
    mov edx, 65536
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_zb_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail_init

    // 4. Upload static GPU resources (VS, FS, 24-vert cube VB, 36 u32 indices, 64x64 texture, T#/S#)
    lea rdi, [rel g_vs_buf]
    xor esi, esi
    lea rdx, [rel vs_bin]
    mov ecx, vs_bin.SIZE
    call gmem.gpu_buf_upload
    lea rdi, [rel g_fs_buf]
    xor esi, esi
    lea rdx, [rel fs_bin]
    mov ecx, fs_bin.SIZE
    call gmem.gpu_buf_upload
    lea rdi, [rel g_vb_buf]
    xor esi, esi
    lea rdx, [rel cube_verts_24]
    mov ecx, 24 * 32
    call gmem.gpu_buf_upload
    lea rdi, [rel g_idx_buf]
    xor esi, esi
    lea rdx, [rel cube_idx_36]
    mov ecx, 36 * 4
    call gmem.gpu_buf_upload

    mov rdi, [rel g_tex_buf + gt.GpuBuffer.cpu_va]
    call gen_tile_texture

    mov rdi, [rel g_tex_tbl_buf + gt.GpuBuffer.cpu_va]
    mov rsi, [rel g_tex_buf + gt.GpuBuffer.gpu_va]
    mov edx, TEX_W
    mov ecx, TEX_H
    mov r8d, agfx.AMD_TEX_FILTER_BILINEAR
    xor r9d, r9d
    call agfx.amd_gfx_write_tex_desc
    test rax, rax
    jz .fail_init

    // 5. Pre-record static GFX10.3 indexed 3D draw IB (reused every frame; only uniforms + FB/ZB change!)
    // Render target uses color_swap=1 (BGRA8/XRGB8888) for ZERO-SWIZZLE Wayland/X11 presentation!
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_ib_buf + gt.GpuBuffer.cpu_va]
    mov edx, 2048
    call apm4.amd_pm4_init
    test rax, rax
    jz .fail_init

    lea rdi, [rel g_desc]
    mov esi, agfx.AmdGfxDrawDesc.SIZE
    call mem.zero
    mov rax, [rel g_fb_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + agfx.AmdGfxDrawDesc.color_gpu_va], rax
    mov dword [rel g_desc + agfx.AmdGfxDrawDesc.width], WIN_W
    mov dword [rel g_desc + agfx.AmdGfxDrawDesc.height], WIN_H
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
    mov dword [rel g_desc + agfx.AmdGfxDrawDesc.color_swap], 1 // BGRA8 / XRGB8888 directly!
    mov rax, [rel g_idx_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_desc + agfx.AmdGfxDrawDesc.idx_gpu_va], rax
    mov dword [rel g_desc + agfx.AmdGfxDrawDesc.idx_type], agfx.AMD_GFX_IDX_U32

    lea rdi, [rel g_pm4]
    lea rsi, [rel g_desc]
    call agfx.amd_gfx_emit_draw
    test rax, rax
    jz .fail_init
    lea rdi, [rel g_pm4]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    test rax, rax
    jz .fail_init
    lea rdi, [rel g_pm4]
    call apm4.amd_pm4_len_bytes
    mov [rel g_ib_bytes], eax

    // Initial camera state (yaw=0.62, pitch=0.38, auto_spin=1)
    movss xmm0, [rel f_init_yaw]
    movss [rel g_yaw], xmm0
    movss xmm0, [rel f_init_pitch]
    movss [rel g_pitch], xmm0
    mov dword [rel g_spin], 1
    mov dword [rel g_prev_space], 0
    mov dword [rel g_dragging], 0
    mov dword [rel g_frame_cnt], 0

    // ========================================================================
    // Main Interactive 60 FPS Render Loop
    // ========================================================================
.frame_lp:
    // Poll Wayland/X11 events (non-blocking 0ms -> paced via nanosleep after present)
    lea rdi, [rel g_win]
    xor esi, esi
    call lwin.win_poll
    test rax, rax
    jnz .exit_ok

    // Check quit (Escape, Q, or window close)
    cmp dword [rel g_inp + wl.LinuxInput.quit_req], 0
    jne .exit_ok
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_Q
    call lwin.win_key_down
    test eax, eax
    jnz .exit_ok

    // Space toggles auto-spin on rising edge
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_SPACE
    call lwin.win_key_down
    mov ecx, [rel g_prev_space]
    mov [rel g_prev_space], eax
    test eax, eax
    jz .chk_reset
    test ecx, ecx
    jnz .chk_reset
    xor dword [rel g_spin], 1

.chk_reset:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_R
    call lwin.win_key_down
    test eax, eax
    jz .chk_keys
    movss xmm0, [rel f_init_yaw]
    movss [rel g_yaw], xmm0
    movss xmm0, [rel f_init_pitch]
    movss [rel g_pitch], xmm0

.chk_keys:
    // Keyboard orbit: A/Left (-yaw), D/Right (+yaw), W/Up (+pitch), S/Down (-pitch)
    movss xmm0, [rel g_yaw]
    movss xmm1, [rel g_pitch]
    movss xmm2, [rel f_key_step]

    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_A
    call lwin.win_key_down
    test eax, eax
    jnz .yaw_dec
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_LEFT
    call lwin.win_key_down
    test eax, eax
    jz .chk_d
.yaw_dec:
    subss xmm0, xmm2
.chk_d:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_D
    call lwin.win_key_down
    test eax, eax
    jnz .yaw_inc
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_RIGHT
    call lwin.win_key_down
    test eax, eax
    jz .chk_w
.yaw_inc:
    addss xmm0, xmm2
.chk_w:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_W
    call lwin.win_key_down
    test eax, eax
    jnz .pit_inc
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_UP
    call lwin.win_key_down
    test eax, eax
    jz .chk_s
.pit_inc:
    addss xmm1, xmm2
.chk_s:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_S
    call lwin.win_key_down
    test eax, eax
    jnz .pit_dec
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_DOWN
    call lwin.win_key_down
    test eax, eax
    jz .chk_mouse
.pit_dec:
    subss xmm1, xmm2

.chk_mouse:
    // Left-button drag orbit
    test dword [rel g_inp + wl.LinuxInput.mouse_buttons], 1
    jz .no_drag
    mov eax, [rel g_inp + wl.LinuxInput.mouse_x]
    mov ecx, [rel g_inp + wl.LinuxInput.mouse_y]
    cmp dword [rel g_dragging], 0
    je .start_drag
    mov edx, eax
    sub edx, [rel g_last_mx]
    cvtsi2ss xmm3, edx
    mulss xmm3, [rel f_mouse_sens]
    addss xmm0, xmm3
    mov edx, ecx
    sub edx, [rel g_last_my]
    cvtsi2ss xmm3, edx
    mulss xmm3, [rel f_mouse_sens]
    addss xmm1, xmm3
.start_drag:
    mov [rel g_last_mx], eax
    mov [rel g_last_my], ecx
    mov dword [rel g_dragging], 1
    jmp .apply_cam
.no_drag:
    mov dword [rel g_dragging], 0
    cmp dword [rel g_spin], 0
    je .apply_cam
    addss xmm0, [rel f_spin_step]

.apply_cam:
    // Clamp pitch to [-1.35, +1.35] rad
    minss xmm1, [rel f_max_pitch]
    maxss xmm1, [rel f_min_pitch]
    movss [rel g_yaw], xmm0
    movss [rel g_pitch], xmm1

    // Update GPU MVP + world-locked PBR lighting uniforms
    mov rdi, [rel g_vs_unif_buf + gt.GpuBuffer.cpu_va]
    mov rsi, [rel g_fs_unif_buf + gt.GpuBuffer.cpu_va]
    call update_camera_uniforms

    // Clear 512x512 color & depth buffers
    lea rdi, [rel g_fb_buf]
    xor esi, esi
    mov edx, BG_XRGB
    mov ecx, IMG_PIXELS
    call gmem.gpu_buf_fill_u32
    lea rdi, [rel g_zb_buf]
    xor esi, esi
    mov edx, Z_CLEAR
    mov ecx, IMG_PIXELS
    call gmem.gpu_buf_fill_u32
    sfence

    // Submit pre-recorded GFX10.3 indexed 3D IB and wait for GPU completion
    lea rdi, [rel g_dev]
    xor esi, esi                // AMDGPU_HW_IP_GFX = 0
    xor edx, edx
    mov rcx, [rel g_ib_buf + gt.GpuBuffer.gpu_va]
    mov r8d, [rel g_ib_bytes]
    lea r9, [rel g_seq]
    call amdgpu.amdgpu_submit_ib
    test rax, rax
    jnz .exit_ok

    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    mov rcx, [rel g_seq]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    test rax, rax
    jnz .exit_ok

    // Zero-swizzle direct XRGB8888 presentation to Wayland or X11!
    lea rdi, [rel g_win]
    mov rsi, [rel g_fb_buf + gt.GpuBuffer.cpu_va]
    call lwin.win_present_xrgb32
    test rax, rax
    jnz .exit_ok

    // Optional --frames N stop condition
    add dword [rel g_frame_cnt], 1
    mov eax, [rel g_max_frames]
    test eax, eax
    jz .pace
    cmp [rel g_frame_cnt], eax
    jae .exit_ok

.pace:
    // ~60 FPS pacing inside win_poll (wakes immediately on keyboard/mouse/WM events!)
    lea rdi, [rel g_win]
    mov esi, 16
    call lwin.win_poll
    test rax, rax
    jnz .exit_ok
    jmp .frame_lp

.exit_ok:
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    lea rdi, [rel g_win]
    call lwin.win_close
    xor edi, edi
    call linux.exit

.fail_init:
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call amdgpu.amdgpu_bo_free
.fail_bo:
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
.fail_gpu:
    lea rdi, [rel g_win]
    call lwin.win_close
    mov edi, 2
    call linux.exit
.fail_win:
    mov edi, 1
    call linux.exit

// ============================================================================
// Imported Library Code Regions
// ============================================================================
emit mem.text
emit linux.text
emit linux.ipc
emit wayland.text
emit x11.text
emit lwin.text
emit gmem.text
emit apm4.text
emit agfx.text
emit amdgpu.text

// ============================================================================
// Read-Only Data: RDNA 2 VS/FS, Math Constants, 24-Vert Indexed Cube Mesh
// ============================================================================
align 256
vs_bin:
    emit viewer_vs as amd_rdna2
assert (vs_bin.SIZE & 255) == 0

align 256
fs_bin:
    emit viewer_fs as amd_rdna2
assert (fs_bin.SIZE & 255) == 0

align 16
f_abs_mask:   dword 0x7fffffff, 0, 0, 0
f_sign_mask:  dword 0x80000000, 0, 0, 0
f_pi:         f32 3.14159265
f_2pi:        f32 6.28318531
f_half_pi:    f32 1.57079633
f_inv_2pi:    f32 0.15915494
f_one:        f32 1.0
f_s3:         f32 -0.16666667
f_s5:         f32 0.008333333
f_s7:         f32 -0.0001984127
f_fov:        f32 2.2
f_zdist:      f32 4.2
f_proj_a:     f32 1.02564103
f_proj_z3:    f32 3.79487180        // 1.02564103 * 4.2 - 0.51282051
f_init_yaw:   f32 0.62
f_init_pitch: f32 0.38
f_spin_step:  f32 0.018
f_key_step:   f32 0.045
f_mouse_sens: f32 0.008
f_max_pitch:  f32 1.35
f_min_pitch:  f32 -1.35
f_lx:         f32 0.40
f_ly:         f32 0.70
f_lz:         f32 0.59
f_hx:         f32 0.20
f_hy:         f32 0.37
f_hz:         f32 0.90
f_amb:        f32 0.22
f_spec:       f32 0.60

// 24 unique vertices (4 per face x 6 faces, 32B each: pos.xyz, u, norm.xyz, v)
align 16
cube_verts_24:
    // Front (+Z): 0..3
    f32 -1.0, -1.0,  1.0, 0.0,   0.0,  0.0,  1.0, 1.0
    f32  1.0, -1.0,  1.0, 1.0,   0.0,  0.0,  1.0, 1.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  0.0,  1.0, 0.0
    f32 -1.0,  1.0,  1.0, 0.0,   0.0,  0.0,  1.0, 0.0
    // Left (-X): 4..7
    f32 -1.0, -1.0, -1.0, 0.0,  -1.0,  0.0,  0.0, 1.0
    f32 -1.0, -1.0,  1.0, 1.0,  -1.0,  0.0,  0.0, 1.0
    f32 -1.0,  1.0,  1.0, 1.0,  -1.0,  0.0,  0.0, 0.0
    f32 -1.0,  1.0, -1.0, 0.0,  -1.0,  0.0,  0.0, 0.0
    // Top (+Y): 8..11
    f32 -1.0,  1.0, -1.0, 0.0,   0.0,  1.0,  0.0, 0.0
    f32 -1.0,  1.0,  1.0, 0.0,   0.0,  1.0,  0.0, 1.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  1.0,  0.0, 1.0
    f32  1.0,  1.0, -1.0, 1.0,   0.0,  1.0,  0.0, 0.0
    // Back (-Z): 12..15
    f32  1.0, -1.0, -1.0, 0.0,   0.0,  0.0, -1.0, 1.0
    f32 -1.0, -1.0, -1.0, 1.0,   0.0,  0.0, -1.0, 1.0
    f32 -1.0,  1.0, -1.0, 1.0,   0.0,  0.0, -1.0, 0.0
    f32  1.0,  1.0, -1.0, 0.0,   0.0,  0.0, -1.0, 0.0
    // Right (+X): 16..19
    f32  1.0, -1.0,  1.0, 0.0,   1.0,  0.0,  0.0, 1.0
    f32  1.0, -1.0, -1.0, 1.0,   1.0,  0.0,  0.0, 1.0
    f32  1.0,  1.0, -1.0, 1.0,   1.0,  0.0,  0.0, 0.0
    f32  1.0,  1.0,  1.0, 0.0,   1.0,  0.0,  0.0, 0.0
    // Bottom (-Y): 20..23
    f32 -1.0, -1.0, -1.0, 0.0,   0.0, -1.0,  0.0, 0.0
    f32  1.0, -1.0, -1.0, 1.0,   0.0, -1.0,  0.0, 0.0
    f32  1.0, -1.0,  1.0, 1.0,   0.0, -1.0,  0.0, 1.0
    f32 -1.0, -1.0,  1.0, 0.0,   0.0, -1.0,  0.0, 1.0

// 36 u32 triangle indices (PKT3_DRAW_INDEX_2!)
align 16
cube_idx_36:
    dword  0,  1,  2,   0,  2,  3
    dword  4,  5,  6,   4,  6,  7
    dword  8,  9, 10,   8, 10, 11
    dword 12, 13, 14,  12, 14, 15
    dword 16, 17, 18,  16, 18, 19
    dword 20, 21, 22,  20, 22, 23

s_title: byte "Kyogre Bare-Metal RDNA 2 PBR Viewer", 0

align 16
file_end:
region bss, address=file_end
    g_win:          reserve lwin.LinuxWindow, align=16
    g_inp:          reserve wl.LinuxInput, align=16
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
    g_idx_buf:      reserve gt.GpuBuffer, align=16
    g_fb_buf:       reserve gt.GpuBuffer, align=16
    g_zb_buf:       reserve gt.GpuBuffer, align=16
    g_pm4:          reserve apm4.AmdPm4Stream, align=16
    g_desc:         reserve agfx.AmdGfxDrawDesc, align=16
    g_envp:         reserve u64, align=8
    g_dev_path:     reserve u64, align=8
    g_seq:          reserve u64, align=8
    g_ib_bytes:     reserve u32, align=4
    g_win_mode:     reserve u32, align=4
    g_max_frames:   reserve u32, align=4
    g_frame_cnt:    reserve u32, align=4
    g_spin:         reserve u32, align=4
    g_prev_space:   reserve u32, align=4
    g_dragging:     reserve u32, align=4
    g_last_mx:      reserve i32, align=4
    g_last_my:      reserve i32, align=4
    g_yaw:          reserve f32, align=4
    g_pitch:        reserve f32, align=4
    mem_end:
end
