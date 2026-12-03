// examples/gpu/amd_pbr_viewer.asm — Zero-Copy DMA-BUF Bare-Metal PBR Viewer on Unified Kyogre Graphics API
// ZERO Vulkan, ZERO OpenGL, ZERO Mesa, ZERO libwayland-client, ZERO libX11, ZERO libc, ZERO vendor register headers!
// Build:
//   ./kyogre build --target sysv_x64 --gpu amd_rdna2 examples/gpu/amd_pbr_viewer.asm -o /tmp/amd_pbr_viewer
//
// Showcases the unified zero-overhead Kyogre Graphics API:
//   - Assembly-time `--target sysv_x64 --gpu amd_rdna2` backend & math selection (`*_gpu*` / `*_abi*`)
//   - `emit viewer_vs as gpu.target` / `emit viewer_fs as gpu.target` + `gpu.SHADER_ALIGN` / `gpu.DEPTH_ALIGN`
//   - Unified 3D pass API (`gpu.cmd_begin_pass`, `gpu.cmd_set_viewport`, `gpu.cmd_draw_fast`, `gpu.cmd_end_pass`, `gpu.tex_write_desc`)
//   - Zero-copy N-slot async DMA-BUF swapchain (`std/gpu/swapchain.asm`: Wayland DMA-BUF + X11/SHM fallback + 32px chrome)
//   - Dual-arch `std/gfx/math3d.asm` (`m3d.orbit_mvp_f32`) + strict W^X ELF64 (`elf.elf64_wx_header`)
//
// Controls: Left-drag / WASD / Arrows = orbit | Space = pause | R = reset | [X]/Esc/Q = quit
// Flags:    --wayland | --x11 | --dev <path> | --frames <N>

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/wayland.asm" as wl
import "std/mem.asm" as mem
import "std/os/linux.asm" as linux
import "std/os/wayland.asm" as wayland
import "std/os/x11.asm" as x11
import "std/os/linux_window.asm" as lwin
import "std/gfx/font5x7.asm" as f57
import "std/gfx/math3d.asm" as m3d
import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "std/gpu/backend.asm" as gpu
import "std/gpu/swapchain.asm" as swap

INIT_W      = 640
INIT_H      = 640
MAX_W       = 3840
MAX_H       = 2160
CHROME_H    = 32
TEX_W       = 64
TEX_H       = 64
TEX_BYTES   = TEX_W * TEX_H * 4
MAX_FB_B    = 3840 * 2176 * 4
SLAB_BYTES  = 35651584
BG_XRGB     = 0xff121622
Z_CLEAR     = 0x3f800000
FRAME_NS    = 16666667

// ============================================================================
// Portable Vertex & Textured Fragment PBR Shaders (lowered via `gpu.target`)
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
// Strict W^X ELF64 Header (RX PT_LOAD + RW PT_LOAD + NX PT_GNU_STACK)
// ============================================================================
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=text_end - ehdr, rw_vaddr=text_end, rw_filesz=0, rw_memsz=mem_end - text_end)

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================
contract now_mono_ns
    inputs    none
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r11, flags
    stack_max 48
    stack_net 0
end

contract parse_u32
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rdi, flags
    stack_max 0
    stack_net 0
end

contract gen_tile_texture
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract rebuild_slot_ibs
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0, xmm1, flags
    stack_max 448
    stack_net 0
end

// ============================================================================
// Scene Helpers (Clock, CLI, Procedural Tile Texture, Portable 3D IB Recording)
// ============================================================================

align 16
now_mono_ns:
    frame locals(ts: sys.Timespec), align 16
        mov edi, sys.CLOCK_MONOTONIC
        lea rsi, [rsp + frame.ts]
        call linux.clock_gettime
        mov rax, [rsp + frame.ts + sys.Timespec.tv_sec]
        imul rax, rax, 1000000000
        add rax, [rsp + frame.ts + sys.Timespec.tv_nsec]
    end
    ret

align 16
parse_u32:
    xor eax, eax
.lp:
    movzx ecx, byte [rdi]
    sub ecx, '0'
    cmp ecx, 9
    ja .done
    imul rax, rax, 10
    add rax, rcx
    add rdi, 1
    jmp .lp
.done:
    ret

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

// rebuild_slot_ibs(edi=win_w, esi=win_h) -> rax=1 ok / 0 fail
// Rebinds zero-copy swapchain (chrome + DMA-BUF wl_buffers) and records both slots via unified 3D API!
align 16
rebuild_slot_ibs:
    frame save rbx, r12, r13, locals(vp: gt.GpuViewport), align 16
        mov r12d, edi               // win_w
        mov r13d, esi               // win_h

        lea rdi, [rel g_swap]
        lea rsi, [rel g_dev]
        lea rdx, [rel g_win]
        mov ecx, r12d
        mov r8d, r13d
        lea r9, [rel s_hud_title]
        call swap.swap_rebind
        test rax, rax
        jnz .fail

        xor ebx, ebx                // slot = 0, 1
    .slot_lp:
        imul eax, ebx, gt.GpuCmdBuf.SIZE
        lea rdi, [rel g_cb]
        add rdi, rax
        imul eax, ebx, gt.GpuBuffer.SIZE
        lea rsi, [rel g_ib_buf]
        add rsi, rax
        call gpu.cmd_begin
        test rax, rax
        jnz .fail

        lea rdi, [rel g_pass]
        mov esi, gt.GpuRenderPass.SIZE
        call mem.zero

        imul eax, ebx, gt.GpuSlab.SIZE
        lea rcx, [rel g_swap + swap.GpuSwapchain.fb_slab]
        mov rax, [rcx + rax + gt.GpuSlab.gpu_va]
        mov ecx, [rel g_swap + swap.GpuSwapchain.cb_yoff]
        add rax, rcx
        mov [rel g_pass + gt.GpuRenderPass.color_gpu_va], rax
        mov eax, [rel g_swap + swap.GpuSwapchain.gpu_w]
        mov [rel g_pass + gt.GpuRenderPass.width], eax
        mov eax, [rel g_swap + swap.GpuSwapchain.gpu_h]
        mov [rel g_pass + gt.GpuRenderPass.height], eax
        mov rax, [rel g_zb_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_pass + gt.GpuRenderPass.depth_gpu_va], rax
        mov rax, [rel g_vs_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_pass + gt.GpuRenderPass.vs_gpu_va], rax
        mov dword [rel g_pass + gt.GpuRenderPass.vs_vgprs], vs_bin.FULLREGS
        mov dword [rel g_pass + gt.GpuRenderPass.vs_num_params], vs_bin.CONSTVEC4S

        imul eax, ebx, gt.GpuBuffer.SIZE
        lea rcx, [rel g_vs_unif_buf]
        mov rdx, [rcx + rax + gt.GpuBuffer.gpu_va]
        mov [rel g_pass + gt.GpuRenderPass.vs_unif_gpu_va], rdx
        lea rcx, [rel g_fs_unif_buf]
        mov rdx, [rcx + rax + gt.GpuBuffer.gpu_va]
        mov [rel g_pass + gt.GpuRenderPass.fs_unif_gpu_va], rdx

        mov rax, [rel g_fs_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_pass + gt.GpuRenderPass.fs_gpu_va], rax
        mov dword [rel g_pass + gt.GpuRenderPass.fs_vgprs], fs_bin.FULLREGS
        mov rax, [rel g_tex_tbl_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_pass + gt.GpuRenderPass.fs_tex_table_gpu_va], rax
        mov rax, [rel g_vb_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_pass + gt.GpuRenderPass.vb_gpu_va], rax
        mov dword [rel g_pass + gt.GpuRenderPass.vb_stride], 32
        mov dword [rel g_pass + gt.GpuRenderPass.vertex_count], 36
        mov dword [rel g_pass + gt.GpuRenderPass.color_swap], gt.GPU_COLOR_BGRA8
        mov rax, [rel g_idx_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_pass + gt.GpuRenderPass.idx_gpu_va], rax
        mov dword [rel g_pass + gt.GpuRenderPass.idx_type], gt.GPU_IDX_U32
        mov dword [rel g_pass + gt.GpuRenderPass.pass_flags], gt.GPU_PASS_CLEAR_COLOR | gt.GPU_PASS_CLEAR_DEPTH | gt.GPU_PASS_STATE_ONLY
        mov dword [rel g_pass + gt.GpuRenderPass.clear_color], BG_XRGB
        mov dword [rel g_pass + gt.GpuRenderPass.clear_depth], Z_CLEAR

        imul eax, ebx, gt.GpuCmdBuf.SIZE
        lea rdi, [rel g_cb]
        add rdi, rax
        lea rsi, [rel g_pass]
        call gpu.cmd_begin_pass
        test rax, rax
        jnz .fail

        mov dword [rsp + frame.vp + gt.GpuViewport.x], 0
        mov dword [rsp + frame.vp + gt.GpuViewport.y], 0
        mov [rsp + frame.vp + gt.GpuViewport.w], r12d
        mov eax, [rel g_swap + swap.GpuSwapchain.gpu_h]
        mov [rsp + frame.vp + gt.GpuViewport.h], eax
        imul eax, ebx, gt.GpuCmdBuf.SIZE
        lea rdi, [rel g_cb]
        add rdi, rax
        lea rsi, [rsp + frame.vp]
        call gpu.cmd_set_viewport
        test rax, rax
        jnz .fail

        imul eax, ebx, gt.GpuCmdBuf.SIZE
        lea rdi, [rel g_cb]
        add rdi, rax
        xor esi, esi
        xor edx, edx
        mov ecx, 36
        mov r8, [rel g_idx_buf + gt.GpuBuffer.gpu_va]
        call gpu.cmd_draw_fast
        test rax, rax
        jnz .fail

        imul eax, ebx, gt.GpuCmdBuf.SIZE
        lea rdi, [rel g_cb]
        add rdi, rax
        xor esi, esi
        call gpu.cmd_end_pass
        test rax, rax
        jnz .fail

        add ebx, 1
        cmp ebx, 2
        jb .slot_lp

        mov eax, 1
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// ============================================================================
// Entry Point
// ============================================================================
_start:
    mov r8, [rsp]
    lea rax, [rsp + 16 + r8 * 8]
    mov [rel g_envp], rax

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

    // 1. Open Wayland/X11 window & GPU device
    mov ecx, [rel g_win_mode]
    shl ecx, 24
    or ecx, INIT_W
    lea rdi, [rel g_win]
    lea rsi, [rel g_inp]
    mov rdx, [rel g_envp]
    mov r8d, INIT_H
    lea r9, [rel s_title]
    call lwin.win_open_backend
    test rax, rax
    jnz .fail_win

    lea rdi, [rel g_dev]
    mov rsi, [rel g_dev_path]
    call gpu.dev_open_path
    test rax, rax
    jnz .fail_gpu

    // 2. Initialize 2-slot zero-copy swapchain + private GPU resource slab
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    lea rdx, [rel g_win]
    mov ecx, 2
    mov r8d, MAX_FB_B
    mov r9d, CHROME_H
    call swap.swap_init
    test rax, rax
    jnz .fail_init

    lea rdi, [rel g_dev]
    mov esi, SLAB_BYTES
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_SHADER_CODE
    lea rcx, [rel g_slab]
    call gpu.slab_alloc
    test rax, rax
    jnz .fail_init

    lea rdi, [rel g_arena]
    lea rsi, [rel g_slab]
    call gmem.gpu_arena_init
    test rax, rax
    jnz .fail_init

    // 3. Sub-allocate per-slot IBs/uniforms + static VS/FS/texture/mesh/depth from arena
    lea rdi, [rel g_arena]
    mov esi, 8192
    mov edx, gpu.MIN_BUF_ALIGN
    mov ecx, gt.GPU_MEM_CMD_BUFFER
    lea r8, [rel g_ib_buf + 0]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 8192
    mov edx, gpu.MIN_BUF_ALIGN
    mov ecx, gt.GPU_MEM_CMD_BUFFER
    lea r8, [rel g_ib_buf + gt.GpuBuffer.SIZE]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, gpu.MIN_BUF_ALIGN
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_vs_unif_buf + 0]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, gpu.MIN_BUF_ALIGN
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_vs_unif_buf + gt.GpuBuffer.SIZE]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, gpu.MIN_BUF_ALIGN
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_fs_unif_buf + 0]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, gpu.MIN_BUF_ALIGN
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_fs_unif_buf + gt.GpuBuffer.SIZE]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, vs_bin.SIZE
    mov edx, gpu.SHADER_ALIGN
    mov ecx, gt.GPU_MEM_SHADER_CODE
    lea r8, [rel g_vs_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, fs_bin.SIZE
    mov edx, gpu.SHADER_ALIGN
    mov ecx, gt.GPU_MEM_SHADER_CODE
    lea r8, [rel g_fs_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, gpu.MIN_BUF_ALIGN
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_tex_tbl_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, TEX_BYTES
    mov edx, gpu.TEX_PITCH_ALIGN
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_tex_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 24 * 32
    mov edx, gpu.MIN_BUF_ALIGN
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_vb_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 36 * 4
    mov edx, gpu.MIN_BUF_ALIGN
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_idx_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, MAX_FB_B
    mov edx, gpu.DEPTH_ALIGN
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_zb_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail_init

    // 4. Upload static GPU resources + write portable texture descriptor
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

    mov rax, [rel g_tex_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_tex_desc + gt.GpuTexDesc.gpu_va], rax
    mov dword [rel g_tex_desc + gt.GpuTexDesc.width], TEX_W
    mov dword [rel g_tex_desc + gt.GpuTexDesc.height], TEX_H
    mov dword [rel g_tex_desc + gt.GpuTexDesc.pitch], TEX_W * 4
    mov dword [rel g_tex_desc + gt.GpuTexDesc.filter], gt.GPU_TEX_FILTER_LINEAR
    mov dword [rel g_tex_desc + gt.GpuTexDesc.wrap], gt.GPU_TEX_WRAP_REPEAT
    mov rdi, [rel g_tex_tbl_buf + gt.GpuBuffer.cpu_va]
    lea rsi, [rel g_tex_desc]
    call gpu.tex_write_desc
    test rax, rax
    jnz .fail_init

    // Upload static PBR lighting uniforms into both FS slots once
    mov rdi, [rel g_fs_unif_buf + gt.GpuBuffer.cpu_va]
    lea rsi, [rel fs_light_unifs]
    mov edx, 32
    call mem.copy
    mov rdi, [rel g_fs_unif_buf + gt.GpuBuffer.SIZE + gt.GpuBuffer.cpu_va]
    lea rsi, [rel fs_light_unifs]
    mov edx, 32
    call mem.copy

    // 5. Initial swapchain rebind + IB recording
    mov edi, [rel g_win + lwin.LinuxWindow.width]
    mov esi, [rel g_win + lwin.LinuxWindow.height]
    cmp edi, MAX_W
    jbe .iw_ok
    mov edi, MAX_W
.iw_ok:
    cmp esi, MAX_H
    jbe .ih_ok
    mov esi, MAX_H
.ih_ok:
    call rebuild_slot_ibs
    test rax, rax
    jz .fail_init

    movss xmm0, [rel f_init_yaw]
    movss [rel g_yaw], xmm0
    movss xmm0, [rel f_init_pitch]
    movss [rel g_pitch], xmm0
    mov dword [rel g_spin], 1
    call now_mono_ns
    mov [rel g_prev_ns], rax

    // ========================================================================
    // Main Async Double-Buffered 60 FPS Render Loop
    // ========================================================================
.frame_lp:
    call now_mono_ns
    mov [rel g_frame_start_ns], rax
    mov rcx, rax
    sub rcx, [rel g_prev_ns]
    mov [rel g_prev_ns], rax
    cvtsi2ss xmm0, rcx
    mulss xmm0, [rel f_ns_to_sec]
    maxss xmm0, [rel f_dt_min]
    minss xmm0, [rel f_dt_max]
    movss [rel g_dt], xmm0

    lea rdi, [rel g_win]
    xor esi, esi
    call lwin.win_poll
    test rax, rax
    jnz .exit_ok

    lea rdi, [rel g_win]
    lea rsi, [rel g_inp]
    mov edx, MAX_W
    mov ecx, MAX_H
    call lwin.win_check_resize
    test rax, rax
    js .exit_ok
    jz .chk_chrome
    mov edi, [rel g_win + lwin.LinuxWindow.width]
    mov esi, [rel g_win + lwin.LinuxWindow.height]
    call rebuild_slot_ibs
    test rax, rax
    jz .exit_ok

.chk_chrome:
    lea rdi, [rel g_win]
    lea rsi, [rel g_inp]
    mov edx, CHROME_H
    call lwin.win_handle_chrome
    cmp eax, 1
    je .exit_ok
    cmp eax, 2
    jne .chk_q
    mov dword [rel g_dragging], 0
.chk_q:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_Q
    call lwin.win_key_down
    test eax, eax
    jnz .exit_ok

    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_SPACE
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_reset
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
    movss xmm0, [rel g_yaw]
    movss xmm1, [rel g_pitch]
    movss xmm2, [rel f_key_rate]
    mulss xmm2, [rel g_dt]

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
    mov eax, [rel g_inp + wl.LinuxInput.mouse_buttons]
    and dword [rel g_inp + wl.LinuxInput.mouse_buttons], 0xff
    and eax, 1
    mov edx, [rel g_prev_lmb]
    mov [rel g_prev_lmb], eax
    test eax, eax
    jz .no_drag
    mov r8d, [rel g_inp + wl.LinuxInput.mouse_x]
    mov r9d, [rel g_inp + wl.LinuxInput.mouse_y]
    test edx, edx
    jnz .cont_drag
    cmp r9d, CHROME_H
    jb .apply_cam
    jmp .start_drag
.cont_drag:
    cmp dword [rel g_dragging], 0
    je .apply_cam
    mov edx, r8d
    sub edx, [rel g_last_mx]
    cvtsi2ss xmm3, edx
    mulss xmm3, [rel f_mouse_sens]
    addss xmm0, xmm3
    mov edx, r9d
    sub edx, [rel g_last_my]
    cvtsi2ss xmm3, edx
    mulss xmm3, [rel f_mouse_sens]
    addss xmm1, xmm3
.start_drag:
    mov [rel g_last_mx], r8d
    mov [rel g_last_my], r9d
    mov dword [rel g_dragging], 1
    jmp .apply_cam
.no_drag:
    mov dword [rel g_dragging], 0
    cmp dword [rel g_spin], 0
    je .apply_cam
    movss xmm3, [rel f_spin_rate]
    mulss xmm3, [rel g_dt]
    addss xmm0, xmm3

.apply_cam:
    minss xmm1, [rel f_max_pitch]
    maxss xmm1, [rel f_min_pitch]
    movss [rel g_yaw], xmm0
    movss [rel g_pitch], xmm1

    // Acquire next async swapchain slot -> update MVP via m3d.orbit_mvp_f32 -> submit & present!
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    call swap.swap_acquire
    test rax, rax
    js .exit_ok
    mov ebx, eax

    movss xmm0, [rel g_yaw]
    movss xmm1, [rel g_pitch]
    mov eax, [rel g_swap + swap.GpuSwapchain.win_w]
    mov ecx, [rel g_swap + swap.GpuSwapchain.gpu_h]
    cvtsi2ss xmm4, eax
    cvtsi2ss xmm5, ecx
    cmp eax, ecx
    jb .tall_aspect
    movss xmm2, xmm5
    divss xmm2, xmm4
    mulss xmm2, [rel f_fov]
    movss xmm3, [rel f_fov]
    jmp .cam_set
.tall_aspect:
    movss xmm2, [rel f_fov]
    movss xmm3, xmm4
    divss xmm3, xmm5
    mulss xmm3, [rel f_fov]
.cam_set:
    movss xmm4, [rel f_zdist]
    movss xmm5, [rel f_proj_a]
    movss xmm6, [rel f_proj_z3]
    imul eax, ebx, gt.GpuBuffer.SIZE
    lea rdi, [rel g_vs_unif_buf]
    mov rdi, [rdi + rax + gt.GpuBuffer.cpu_va]
    call m3d.orbit_mvp_f32

    imul eax, ebx, gt.GpuCmdBuf.SIZE
    lea rcx, [rel g_cb]
    add rcx, rax
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    lea rdx, [rel g_win]
    mov r8d, ebx
    call swap.swap_submit_present
    test rax, rax
    jnz .exit_ok

    add dword [rel g_frame_cnt], 1
    mov eax, [rel g_max_frames]
    test eax, eax
    jz .pace
    cmp [rel g_frame_cnt], eax
    jae .exit_ok

.pace:
    call now_mono_ns
    sub rax, [rel g_frame_start_ns]
    mov ecx, FRAME_NS
    sub rcx, rax
    test rcx, rcx
    jle .frame_lp
    mov qword [rel g_sleep_ts + sys.Timespec.tv_sec], 0
    mov [rel g_sleep_ts + sys.Timespec.tv_nsec], rcx
    lea rdi, [rel g_sleep_ts]
    xor esi, esi
    call linux.nanosleep
    jmp .frame_lp

.exit_ok:
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    lea rdx, [rel g_win]
    call swap.swap_destroy
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call gpu.slab_free
    lea rdi, [rel g_dev]
    call gpu.dev_close
    lea rdi, [rel g_win]
    call lwin.win_close
    xor edi, edi
    call linux.exit

.fail_init:
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    lea rdx, [rel g_win]
    call swap.swap_destroy
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call gpu.slab_free
    lea rdi, [rel g_dev]
    call gpu.dev_close
.fail_gpu:
    lea rdi, [rel g_win]
    call lwin.win_close
    mov edi, 2
    call linux.exit
.fail_win:
    mov edi, 1
    call linux.exit

// ============================================================================
// Imported Library Code Regions (Strict RX Segment)
// ============================================================================
emit mem.text
emit linux.text
emit linux.ipc
emit wayland.text
emit x11.text
emit lwin.text
emit gmem.text
emit f57.text
emit m3d.text
emit gpu.core
emit gpu.gfx
emit swap.text

// ============================================================================
// Read-Only Data (Strict RX Segment): Target-Selected Shaders, Constants, Mesh
// ============================================================================
align gpu.SHADER_ALIGN
vs_bin:
    emit viewer_vs as gpu.target
assert (vs_bin.SIZE & (gpu.SHADER_ALIGN - 1)) == 0

align gpu.SHADER_ALIGN
fs_bin:
    emit viewer_fs as gpu.target
assert (fs_bin.SIZE & (gpu.SHADER_ALIGN - 1)) == 0

align 16
f_fov:        f32 1.85
f_zdist:      f32 4.8
f_proj_a:     f32 1.02564103
f_proj_z3:    f32 4.41025641
f_init_yaw:   f32 0.62
f_init_pitch: f32 0.38
f_ns_to_sec:  f32 0.000000001
f_dt_min:     f32 0.0001
f_dt_max:     f32 0.05
f_spin_rate:  f32 0.65
f_key_rate:   f32 2.0
f_mouse_sens: f32 0.007
f_max_pitch:  f32 1.35
f_min_pitch:  f32 -1.35
fs_light_unifs:
    f32 0.40, 0.70, 0.59, 0.20, 0.37, 0.90, 0.22, 0.60

align 16
cube_verts_24:
    f32 -1.0, -1.0,  1.0, 0.0,   0.0,  0.0,  1.0, 1.0
    f32  1.0, -1.0,  1.0, 1.0,   0.0,  0.0,  1.0, 1.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  0.0,  1.0, 0.0
    f32 -1.0,  1.0,  1.0, 0.0,   0.0,  0.0,  1.0, 0.0

    f32 -1.0, -1.0, -1.0, 0.0,  -1.0,  0.0,  0.0, 1.0
    f32 -1.0, -1.0,  1.0, 1.0,  -1.0,  0.0,  0.0, 1.0
    f32 -1.0,  1.0,  1.0, 1.0,  -1.0,  0.0,  0.0, 0.0
    f32 -1.0,  1.0, -1.0, 0.0,  -1.0,  0.0,  0.0, 0.0

    f32 -1.0,  1.0, -1.0, 0.0,   0.0,  1.0,  0.0, 0.0
    f32 -1.0,  1.0,  1.0, 0.0,   0.0,  1.0,  0.0, 1.0
    f32  1.0,  1.0,  1.0, 1.0,   0.0,  1.0,  0.0, 1.0
    f32  1.0,  1.0, -1.0, 1.0,   0.0,  1.0,  0.0, 0.0

    f32  1.0, -1.0, -1.0, 0.0,   0.0,  0.0, -1.0, 1.0
    f32 -1.0, -1.0, -1.0, 1.0,   0.0,  0.0, -1.0, 1.0
    f32 -1.0,  1.0, -1.0, 1.0,   0.0,  0.0, -1.0, 0.0
    f32  1.0,  1.0, -1.0, 0.0,   0.0,  0.0, -1.0, 0.0

    f32  1.0, -1.0,  1.0, 0.0,   1.0,  0.0,  0.0, 1.0
    f32  1.0, -1.0, -1.0, 1.0,   1.0,  0.0,  0.0, 1.0
    f32  1.0,  1.0, -1.0, 1.0,   1.0,  0.0,  0.0, 0.0
    f32  1.0,  1.0,  1.0, 0.0,   1.0,  0.0,  0.0, 0.0

    f32 -1.0, -1.0, -1.0, 0.0,   0.0, -1.0,  0.0, 0.0
    f32  1.0, -1.0, -1.0, 1.0,   0.0, -1.0,  0.0, 0.0
    f32  1.0, -1.0,  1.0, 1.0,   0.0, -1.0,  0.0, 1.0
    f32 -1.0, -1.0,  1.0, 0.0,   0.0, -1.0,  0.0, 1.0

align 16
cube_idx_36:
    dword  0,  1,  2,   0,  2,  3
    dword  4,  5,  6,   4,  6,  7
    dword  8,  9, 10,   8, 10, 11
    dword 12, 13, 14,  12, 14, 15
    dword 16, 17, 18,  16, 18, 19
    dword 20, 21, 22,  20, 22, 23

s_title:     byte "Kyogre Bare-Metal RDNA 2 PBR Viewer", 0
s_hud_title: byte "KYOGRE RDNA2 PBR", 0

// ============================================================================
// Page-Separated Strict RW BSS Segment (Non-Executable!)
// ============================================================================
align 0x1000
text_end:
region bss, address=text_end
    g_win:            reserve lwin.LinuxWindow, align=16
    g_inp:            reserve wl.LinuxInput, align=16
    g_dev:            reserve u8[gpu.GpuDevice_SIZE], align=16
    g_swap:           reserve swap.GpuSwapchain, align=16
    g_slab:           reserve gt.GpuSlab, align=16
    g_arena:          reserve gt.GpuArena, align=16
    g_cb:             reserve gt.GpuCmdBuf[2], align=16
    g_ib_buf:         reserve gt.GpuBuffer[2], align=16
    g_vs_unif_buf:    reserve gt.GpuBuffer[2], align=16
    g_fs_unif_buf:    reserve gt.GpuBuffer[2], align=16
    g_vs_buf:         reserve gt.GpuBuffer, align=16
    g_fs_buf:         reserve gt.GpuBuffer, align=16
    g_tex_tbl_buf:    reserve gt.GpuBuffer, align=16
    g_tex_buf:        reserve gt.GpuBuffer, align=16
    g_vb_buf:         reserve gt.GpuBuffer, align=16
    g_idx_buf:        reserve gt.GpuBuffer, align=16
    g_zb_buf:         reserve gt.GpuBuffer, align=16
    g_pass:           reserve gt.GpuRenderPass, align=16
    g_tex_desc:       reserve gt.GpuTexDesc, align=16
    g_sleep_ts:       reserve sys.Timespec, align=8
    g_envp:           reserve u64, align=8
    g_dev_path:       reserve u64, align=8
    g_prev_ns:        reserve u64, align=8
    g_frame_start_ns: reserve u64, align=8
    g_win_mode:       reserve u32, align=4
    g_max_frames:     reserve u32, align=4
    g_frame_cnt:      reserve u32, align=4
    g_spin:           reserve u32, align=4
    g_prev_lmb:       reserve u32, align=4
    g_dragging:       reserve u32, align=4
    g_last_mx:        reserve i32, align=4
    g_last_my:        reserve i32, align=4
    g_yaw:            reserve f32, align=4
    g_pitch:          reserve f32, align=4
    g_dt:             reserve f32, align=4
    mem_end:
end
