// examples/gpu/amd_pbr_viewer.asm — Zero-Copy DMA-BUF Bare-Metal AMD RDNA 2 Wayland/X11 PBR Viewer
// ZERO Vulkan, ZERO OpenGL, ZERO Mesa, ZERO libwayland-client, ZERO libX11, ZERO libc!
// 100% pure self-hosted Kyogre x86-64 assembly showcasing Kyogre's stdlib upgrades:
//   1. Strict W^X ELF64 binary (`elf.elf64_wx_header`: RX PT_LOAD + RW PT_LOAD + NX PT_GNU_STACK)
//   2. GPU-side CP DMA clears (`PKT3_DMA_DATA` constant fill for color & Z32 depth — zero CPU clear!)
//   3. Zero-copy DMA-BUF Wayland scanout (`amdgpu_bo_export_dmabuf` + `zwp_linux_dmabuf_v1` — zero
//      per-frame CPU pixel copies; GPU renders directly into Wayland compositor scanout buffers,
//      with automatic X11/SHM fallback when running under `--x11`)
//   4. Asynchronous double-buffered CPU/GPU pipelining (2 in-flight slots: per-slot DMA-BUF BO,
//      per-slot IB, per-slot uniform buffers, implicit kernel DMA-BUF fence sync via
//      `AMDGPU_CHUNK_ID_BO_HANDLES` — no immediate post-submit `amdgpu_wait_cs` stall!)
//   5. Smooth CLOCK_MONOTONIC delta-time orbit, dynamic tiling/floating resize, and 32px chrome!
//
// Controls:
//   Left-drag (viewport) / WASD / Arrow keys : orbit camera
//   Left-drag (titlebar)                     : move window (Wayland)
//   Click [X] / Esc / Q / Window Close       : exit cleanly
//   Space                                    : pause / resume auto-spin
//   R                                        : reset camera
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

INIT_W      = 640
INIT_H      = 640
MAX_W       = 2048
MAX_H       = 2048
CHROME_H    = 32                // 32px chrome: 32 * stride(mult of 256B) is always 256B-aligned for CB0!
TEX_W       = 64
TEX_H       = 64
TEX_BYTES   = TEX_W * TEX_H * 4
SLAB_BYTES  = 18874368          // 18 MiB private GPU slab (Z32 depth 16MiB + shaders/VB/IB/uniforms)
MAX_FB_B    = MAX_W * MAX_H * 4 // 16 MiB per exportable DMA-BUF framebuffer BO (2x = double-buffered)
BG_XRGB     = 0xff121622        // deep midnight slate XRGB8888 (R=18, G=22, B=34)
BAR_BG      = 0xff1b2130        // sleek dark titlebar background
BAR_TOP     = 0xff2c354c        // top 1px highlight
BAR_DIV     = 0xff313c56        // bottom 1px divider
CLOSE_BG    = 0xff44232c        // subtle crimson close button fill
CLOSE_FG    = 0xffe8eefc        // crisp close X glyph & title text
ACCENT_1    = 0xff46d0e8        // cyan accent dot
ACCENT_2    = 0xffe07b42        // terracotta accent dot
Z_CLEAR     = 0x3f800000        // 1.0f
FRAME_NS    = 16666667          // 60 FPS target period in ns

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
// Strict W^X ELF64 Header (RX PT_LOAD + RW PT_LOAD + NX PT_GNU_STACK) via stdlib!
// ============================================================================
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=text_end - ehdr, rw_vaddr=text_end, rw_filesz=0, rw_memsz=mem_end - text_end)

// ============================================================================
// Contracts
// ============================================================================
contract now_mono_ns
    inputs    none
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r11, flags
    stack_max 48
    stack_net 0
end

contract fast_sin_f32
    inputs    xmm0
    outputs   xmm0
    clobbers  rax, xmm1..xmm5, flags
    stack_max 0
    stack_net 0
end

contract update_camera_uniforms
    inputs    rdi, rsi, xmm0, xmm1, xmm2, xmm3
    outputs   none
    clobbers  rax, xmm0..xmm13, flags
    stack_max 64
    stack_net 0
end

contract gen_tile_texture
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract draw_glyph_5x7
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, r8..r11, flags
    stack_max 48
    stack_net 0
end

contract draw_titlebar
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 112
    stack_net 0
end

contract rebuild_slot_ibs
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0, flags
    stack_max 352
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
// Monotonic Clock, Pure SSE2 Math, Texture & Static Titlebar Chrome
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
fast_sin_f32:
    movss xmm1, xmm0
    mulss xmm1, [rel f_inv_2pi]
    cvtss2si eax, xmm1
    cvtsi2ss xmm1, eax
    mulss xmm1, [rel f_2pi]
    subss xmm0, xmm1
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
    movss xmm1, xmm0
    mulss xmm1, xmm1
    movss xmm2, [rel f_s7]
    mulss xmm2, xmm1
    addss xmm2, [rel f_s5]
    mulss xmm2, xmm1
    addss xmm2, [rel f_s3]
    mulss xmm2, xmm1
    addss xmm2, [rel f_one]
    mulss xmm0, xmm2
    ret

// update_camera_uniforms(rdi=mvp_out, rsi=pbr_out, xmm0=yaw, xmm1=pitch, xmm2=fov_x, xmm3=x_shift)
align 16
update_camera_uniforms:
    frame save rbx, r12, locals(sy: f32, cy: f32, sp: f32, cp: f32, fx: f32, xs: f32), align 16
        mov rbx, rdi
        mov r12, rsi
        movss [rsp + frame.sp], xmm1
        movss [rsp + frame.cy], xmm0
        movss [rsp + frame.fx], xmm2
        movss [rsp + frame.xs], xmm3

        call fast_sin_f32
        movss [rsp + frame.sy], xmm0
        movss xmm0, [rsp + frame.cy]
        addss xmm0, [rel f_half_pi]
        call fast_sin_f32
        movss [rsp + frame.cy], xmm0

        movss xmm0, [rsp + frame.sp]
        movss [rsp + frame.cp], xmm0
        call fast_sin_f32
        movss [rsp + frame.sp], xmm0
        movss xmm0, [rsp + frame.cp]
        addss xmm0, [rel f_half_pi]
        call fast_sin_f32
        movss [rsp + frame.cp], xmm0

        movss xmm6,  [rsp + frame.sy]
        movss xmm7,  [rsp + frame.cy]
        movss xmm8,  [rsp + frame.sp]
        movss xmm9,  [rsp + frame.cp]
        movss xmm10, [rel f_fov]
        movss xmm11, [rel f_proj_a]
        movss xmm12, [rsp + frame.fx]
        movss xmm13, [rsp + frame.xs]

        // Col 0
        movss xmm1, xmm9
        mulss xmm1, xmm6
        movss xmm0, xmm12
        mulss xmm0, xmm7
        movss xmm2, xmm13
        mulss xmm2, xmm1
        addss xmm0, xmm2
        movss [rbx + 0], xmm0
        movss xmm0, xmm10
        mulss xmm0, xmm8
        mulss xmm0, xmm6
        movss [rbx + 4], xmm0
        movss xmm0, xmm11
        mulss xmm0, xmm1
        movss [rbx + 8], xmm0
        movss [rbx + 12], xmm1

        // Col 1
        movss xmm1, xmm8
        xorps xmm1, [rel f_sign_mask]
        movss xmm0, xmm13
        mulss xmm0, xmm1
        movss [rbx + 16], xmm0
        movss xmm0, xmm10
        mulss xmm0, xmm9
        movss [rbx + 20], xmm0
        movss xmm0, xmm11
        mulss xmm0, xmm1
        movss [rbx + 24], xmm0
        movss [rbx + 28], xmm1

        // Col 2
        movss xmm1, xmm9
        mulss xmm1, xmm7
        xorps xmm1, [rel f_sign_mask]
        movss xmm0, xmm12
        mulss xmm0, xmm6
        movss xmm2, xmm13
        mulss xmm2, xmm1
        addss xmm0, xmm2
        movss [rbx + 32], xmm0
        movss xmm0, xmm10
        mulss xmm0, xmm8
        mulss xmm0, xmm7
        xorps xmm0, [rel f_sign_mask]
        movss [rbx + 36], xmm0
        movss xmm0, xmm11
        mulss xmm0, xmm1
        movss [rbx + 40], xmm0
        movss [rbx + 44], xmm1

        // Col 3
        movss xmm1, [rel f_zdist]
        movss xmm0, xmm13
        mulss xmm0, xmm1
        movss [rbx + 48], xmm0
        xorps xmm0, xmm0
        movss [rbx + 52], xmm0
        movss xmm0, [rel f_proj_z3]
        movss [rbx + 56], xmm0
        movss [rbx + 60], xmm1

        // World-locked Light L and Half-vector H rotated into object space via R^T
        movss xmm0, [rel f_lx]
        movss xmm1, [rel f_ly]
        movss xmm2, [rel f_lz]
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
        movss xmm3, xmm9
        mulss xmm3, xmm1
        movss xmm4, xmm8
        mulss xmm4, xmm2
        addss xmm3, xmm4
        movss [r12 + 4], xmm3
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

// draw_glyph_5x7(rdi=u32* fb, esi=stride_px, edx=x0, ecx=y0, r8d=glyph_idx, r9d=color)
align 16
draw_glyph_5x7:
    frame save rbx, r12, r13, r14, align 16
        lea r10, [rel font_5x7]
        imul eax, r8d, 7
        add r10, rax
        xor r11d, r11d
    .ry:
        movzx ebx, byte [r10 + r11]
        xor r12d, r12d
    .rx:
        mov r13d, 4
        sub r13d, r12d
        mov eax, ebx
        push rcx
        mov ecx, r13d
        shr eax, cl
        pop rcx
        test eax, 1
        jz .nx_x
        lea eax, [ecx + r11d * 2]
        mov r13d, edx
        mul esi
        mov edx, r13d
        lea r14d, [edx + r12d * 2]
        add eax, r14d
        mov [rdi + rax * 4], r9d
        mov [rdi + rax * 4 + 4], r9d
        add eax, esi
        mov [rdi + rax * 4], r9d
        mov [rdi + rax * 4 + 4], r9d
    .nx_x:
        add r12d, 1
        cmp r12d, 5
        jb .rx
        add r11d, 1
        cmp r11d, 7
        jb .ry
    end
    ret

// draw_titlebar(rdi=u32* fb, esi=stride_px, edx=vis_w)
// Renders the 32px dark titlebar chrome ONCE per resize directly into rows [0..32) of each DMA-BUF BO!
// Because GPU CP-DMA clear & rendering target rows [32..cur_h), this titlebar stays intact with ZERO per-frame CPU writes!
align 16
draw_titlebar:
    frame save rbx, r12, r13, r14, r15, align 16
        mov rbx, rdi                // fb
        mov r12d, esi               // stride_px (gpu_w)
        mov r15d, edx               // vis_w (cur_w)

        // 1. Fill top 32 rows with BAR_BG, row 0 with BAR_TOP, row 31 with BAR_DIV
        xor r13d, r13d
    .bar_y:
        mov eax, r13d
        mul r12d
        lea rdi, [rbx + rax * 4]
        mov r14d, BAR_BG
        test r13d, r13d
        jnz .chk_div
        mov r14d, BAR_TOP
        jmp .fill_bar
    .chk_div:
        cmp r13d, CHROME_H - 1
        jne .fill_bar
        mov r14d, BAR_DIV
    .fill_bar:
        xor ecx, ecx
    .bar_x:
        mov [rdi + rcx * 4], r14d
        add ecx, 1
        cmp ecx, r15d
        jb .bar_x
        add r13d, 1
        cmp r13d, CHROME_H
        jb .bar_y

        // 2. Two crisp accent dots (x=14..21 cyan, x=26..33 terracotta, y=12..19)
        mov r13d, 12
    .dot_y:
        mov eax, r13d
        mul r12d
        lea rdi, [rbx + rax * 4]
        mov ecx, 14
    .dot1_x:
        mov dword [rdi + rcx * 4], ACCENT_1
        add ecx, 1
        cmp ecx, 22
        jb .dot1_x
        mov ecx, 26
    .dot2_x:
        mov dword [rdi + rcx * 4], ACCENT_2
        add ecx, 1
        cmp ecx, 34
        jb .dot2_x
        add r13d, 1
        cmp r13d, 20
        jb .dot_y

        // 3. Draw title string "KYOGRE RDNA2 PBR" at x=46, y=9
        lea r13, [rel title_glyphs]
        mov r14d, 46
        xor ecx, ecx
    .ttl_lp:
        movzx r8d, byte [r13 + rcx]
        cmp r8d, 0xff
        je .ttl_done
        lea eax, [r14d + 12]
        lea edx, [r15d - 40]
        cmp eax, edx
        jae .ttl_done
        cmp r8d, 0xfe
        je .ttl_sp
        push rcx
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 9
        mov r9d, CLOSE_FG
        call draw_glyph_5x7
        pop rcx
    .ttl_sp:
        add r14d, 12
        add ecx, 1
        jmp .ttl_lp
    .ttl_done:

        // 4. Close button [X] at right: x in [vis_w-28 .. vis_w-6), y in [5 .. 27)
        lea r14d, [r15d - 28]
        mov r13d, 5
    .cls_y:
        mov eax, r13d
        mul r12d
        lea rdi, [rbx + rax * 4]
        mov ecx, r14d
        lea edx, [r15d - 6]
    .cls_x:
        mov dword [rdi + rcx * 4], CLOSE_BG
        add ecx, 1
        cmp ecx, edx
        jb .cls_x
        add r13d, 1
        cmp r13d, 27
        jb .cls_y
        // 10x10 X cross at (vis_w-22, 11)
        lea r14d, [r15d - 22]
        xor ecx, ecx
    .x_lp:
        lea eax, [ecx + 11]
        mul r12d
        lea edx, [r14d + ecx]
        add edx, eax
        mov dword [rbx + rdx * 4], CLOSE_FG
        mov dword [rbx + rdx * 4 + 4], CLOSE_FG
        mov edx, 9
        sub edx, ecx
        add edx, r14d
        add edx, eax
        mov dword [rbx + rdx * 4], CLOSE_FG
        mov dword [rbx + rdx * 4 + 4], CLOSE_FG
        add ecx, 1
        cmp ecx, 10
        jb .x_lp
    end
    ret

// rebuild_slot_ibs(edi=win_w, esi=win_h, edx=gpu_w, ecx=gpu_h) -> rax=1 ok / 0 fail
// Re-records BOTH async ring slots' PM4 IBs (with GPU-side PKT3_DMA_DATA color+depth clears!),
// draws the 32px titlebar ONCE into both DMA-BUF BOs, and (re)creates Wayland DMA-BUF wl_buffers!
align 16
rebuild_slot_ibs:
    frame save rbx, r12, r13, r14, r15, align 16
        mov r12d, edi               // win_w
        mov r13d, esi               // win_h
        mov r14d, edx               // gpu_w (256B linear pitch = gpu_w * 4)
        mov r15d, ecx               // gpu_h = win_h - CHROME_H

        // Drain any in-flight GPU work before touching titlebar / rebuilding IBs & DMA-BUF wl_buffers
        xor ebx, ebx
    .drain_lp:
        cmp dword [rel g_in_flight + rbx * 4], 0
        je .drain_nx
        lea rdi, [rel g_dev]
        xor esi, esi
        xor edx, edx
        mov rcx, [rel g_seq + rbx * 8]
        mov r8, drm.AMDGPU_TIMEOUT_INFINITE
        call amdgpu.amdgpu_wait_cs
        mov dword [rel g_in_flight + rbx * 4], 0
    .drain_nx:
        add ebx, 1
        cmp ebx, 2
        jb .drain_lp

        // Compute byte offset of row CHROME_H (= 32 * gpu_w * 4, guaranteed 256B-aligned!)
        mov eax, r14d
        shl eax, 7                  // 32 * 4 = 128 = 1 << 7!
        mov [rel g_cb_yoff], eax

        xor ebx, ebx                // slot = 0, 1
    .slot_lp:
        // Draw static 32px titlebar chrome into top 32 rows of slot's DMA-BUF BO!
        imul eax, ebx, gt.GpuSlab.SIZE
        lea rdi, [rel g_fb_slab]
        mov rdi, [rdi + rax + gt.GpuSlab.cpu_va]
        mov esi, r14d
        mov edx, r12d
        call draw_titlebar
        sfence

        // Recreate zero-copy Wayland DMA-BUF wl_buffer if compositor supports zwp_linux_dmabuf_v1!
        cmp dword [rel g_use_dmabuf], 0
        je .rec_ib
        mov esi, [rel g_wl_buf_id + rbx * 4]
        test esi, esi
        jz .mk_wl_buf
        lea rdi, [rel g_win]
        call lwin.win_destroy_buffer
        mov dword [rel g_wl_buf_id + rbx * 4], 0
    .mk_wl_buf:
        lea rdi, [rel g_win]
        mov esi, [rel g_dmabuf_fd + rbx * 4]
        mov edx, r12d               // visible window width
        mov ecx, r13d               // visible window height
        mov r8d, r14d
        shl r8d, 2                  // linear stride = gpu_w * 4 (multiple of 256B!)
        mov r9d, drm.DRM_FORMAT_XRGB8888
        call lwin.win_create_dmabuf_buffer
        test eax, eax
        jz .fail
        mov [rel g_wl_buf_id + rbx * 4], eax

    .rec_ib:
        // Record slot's GFX10.3 PM4 IB: GPU-side PKT3_DMA_DATA color+depth clears + indexed 3D PBR draw!
        imul eax, ebx, gt.GpuBuffer.SIZE
        lea rcx, [rel g_ib_buf]
        mov rsi, [rcx + rax + gt.GpuBuffer.cpu_va]
        lea rdi, [rel g_pm4]
        mov edx, 2048
        call apm4.amd_pm4_init
        test rax, rax
        jz .fail

        lea rdi, [rel g_desc]
        mov esi, agfx.AmdGfxDrawDesc.SIZE
        call mem.zero

        // Color target = g_fb_slab[slot].gpu_va + 32 * stride (renders straight below titlebar!)
        imul eax, ebx, gt.GpuSlab.SIZE
        lea rcx, [rel g_fb_slab]
        mov rax, [rcx + rax + gt.GpuSlab.gpu_va]
        mov ecx, [rel g_cb_yoff]
        add rax, rcx
        mov [rel g_desc + agfx.AmdGfxDrawDesc.color_gpu_va], rax
        mov [rel g_desc + agfx.AmdGfxDrawDesc.width], r14d
        mov [rel g_desc + agfx.AmdGfxDrawDesc.height], r15d
        mov rax, [rel g_zb_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.depth_gpu_va], rax
        mov rax, [rel g_vs_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.vs_gpu_va], rax
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vs_vgprs], vs_bin.FULLREGS
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vs_num_params], vs_bin.CONSTVEC4S

        // Per-slot VS & FS uniform buffers (enables lockstep-free async CPU/GPU pipelining!)
        imul eax, ebx, gt.GpuBuffer.SIZE
        lea rcx, [rel g_vs_unif_buf]
        mov rdx, [rcx + rax + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.vs_unif_gpu_va], rdx
        lea rcx, [rel g_fs_unif_buf]
        mov rdx, [rcx + rax + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_unif_gpu_va], rdx

        mov rax, [rel g_fs_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_gpu_va], rax
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.fs_vgprs], fs_bin.FULLREGS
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
        // GPU-SIDE CP DMA CLEARS FOR BOTH COLOR & DEPTH (ZERO CPU CLEAR!)
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.draw_flags], agfx.AMD_GFX_DRAW_CLEAR_COLOR | agfx.AMD_GFX_DRAW_CLEAR_DEPTH
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.clear_color], BG_XRGB
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.clear_depth], Z_CLEAR

        lea rdi, [rel g_pm4]
        lea rsi, [rel g_desc]
        call agfx.amd_gfx_emit_draw
        test rax, rax
        jz .fail
        lea rdi, [rel g_pm4]
        mov esi, 8
        call apm4.amd_pm4_emit_pad_align
        test rax, rax
        jz .fail
        lea rdi, [rel g_pm4]
        call apm4.amd_pm4_len_bytes
        mov [rel g_ib_bytes + rbx * 4], eax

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
    mov r8, [rsp]
    lea rax, [rsp + 16 + r8 * 8]
    mov [rel g_envp], rax

    mov dword [rel g_win_mode], lwin.LINUX_WIN_AUTO
    mov qword [rel g_dev_path], 0
    mov dword [rel g_max_frames], 0
    mov dword [rel g_dmabuf_fd + 0], -1
    mov dword [rel g_dmabuf_fd + 4], -1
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

    // 1. Open Wayland or X11 window (adopts Hyprland tiled size automatically on Wayland!)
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

    // Check if zero-copy Wayland DMA-BUF presentation is available!
    lea rdi, [rel g_win]
    call lwin.win_has_dmabuf
    mov [rel g_use_dmabuf], eax

    // Only allocate CPU staging buffer when falling back to X11/SHM (zero extra RAM on DMA-BUF path!)
    test eax, eax
    jnz .open_gpu
    mov edi, MAX_FB_B
    mov esi, sys.PROT_READ | sys.PROT_WRITE
    call linux.mmap_anon
    cmp rax, -4095
    jae .fail_gpu
    mov [rel g_x11_fb], rax

.open_gpu:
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

    // 3. Allocate 18 MiB private GPU slab (Z32 depth + shaders/VB/IB/uniforms)
    lea rdi, [rel g_dev]
    mov esi, SLAB_BYTES
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_SHADER_CODE
    lea rcx, [rel g_slab]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail_bo

    // Allocate 2x 16 MiB exportable DMA-BUF framebuffer BOs (double-buffered for async pipelining!)
    lea rdi, [rel g_dev]
    mov esi, MAX_FB_B
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_EXPORTABLE
    lea rcx, [rel g_fb_slab + 0]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail_init

    lea rdi, [rel g_dev]
    mov esi, MAX_FB_B
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_EXPORTABLE
    lea rcx, [rel g_fb_slab + gt.GpuSlab.SIZE]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail_init

    // Export PRIME DMA-BUF fds for zero-copy Wayland scanout when available
    cmp dword [rel g_use_dmabuf], 0
    je .suballoc
    lea rdi, [rel g_dev]
    lea rsi, [rel g_fb_slab + 0]
    call amdgpu.amdgpu_bo_export_dmabuf
    test rax, rax
    js .dmabuf_fallback
    mov [rel g_dmabuf_fd + 0], eax
    lea rdi, [rel g_dev]
    lea rsi, [rel g_fb_slab + gt.GpuSlab.SIZE]
    call amdgpu.amdgpu_bo_export_dmabuf
    test rax, rax
    js .dmabuf_fallback
    mov [rel g_dmabuf_fd + 4], eax
    jmp .suballoc
.dmabuf_fallback:
    mov dword [rel g_use_dmabuf], 0

.suballoc:
    lea rdi, [rel g_arena]
    lea rsi, [rel g_slab]
    call gmem.gpu_arena_init
    test rax, rax
    jnz .fail_init

    // Per-slot IBs (slot 0 & slot 1) + per-slot VS/FS uniform buffers (async double-buffering!)
    lea rdi, [rel g_arena]
    mov esi, 8192
    mov edx, 256
    mov ecx, gt.GPU_MEM_CMD_BUFFER
    lea r8, [rel g_ib_buf + 0]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 8192
    mov edx, 256
    mov ecx, gt.GPU_MEM_CMD_BUFFER
    lea r8, [rel g_ib_buf + gt.GpuBuffer.SIZE]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_vs_unif_buf + 0]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_vs_unif_buf + gt.GpuBuffer.SIZE]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_fs_unif_buf + 0]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_fs_unif_buf + gt.GpuBuffer.SIZE]
    call gmem.gpu_arena_alloc

    // Static assets (VS, FS, texture table, 64x64 texture, 24-vert VB, 36 u32 indices, 16MiB Z32 depth)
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
    mov esi, MAX_FB_B
    mov edx, 65536
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_zb_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail_init

    // 4. Upload static GPU resources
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

    // 5. Configure initial viewport, draw static titlebar into both BOs, create DMA-BUF wl_buffers, record both IBs!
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
    mov [rel g_cur_w], edi
    mov [rel g_cur_h], esi
    mov edx, edi
    add edx, 63
    and edx, -64
    cmp edx, MAX_W
    jbe .igw_ok
    mov edx, MAX_W
.igw_ok:
    mov ecx, esi
    sub ecx, CHROME_H
    cmp ecx, 64
    jae .igh_ok
    mov ecx, 64
.igh_ok:
    mov [rel g_gpu_w], edx
    mov [rel g_gpu_h], ecx
    call rebuild_slot_ibs
    test rax, rax
    jz .fail_init

    // Initial camera, slot=0, monotonic clock
    movss xmm0, [rel f_init_yaw]
    movss [rel g_yaw], xmm0
    movss xmm0, [rel f_init_pitch]
    movss [rel g_pitch], xmm0
    mov dword [rel g_spin], 1
    mov dword [rel g_slot], 0
    call now_mono_ns
    mov [rel g_prev_ns], rax

    // ========================================================================
    // Main Async Double-Buffered 60 FPS Render Loop (Zero CPU Clear, Zero Copy!)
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

    // Drain Wayland/X11 events non-blockingly
    lea rdi, [rel g_win]
    xor esi, esi
    call lwin.win_poll
    test rax, rax
    jnz .exit_ok

    cmp dword [rel g_inp + wl.LinuxInput.quit_req], 0
    jne .exit_ok
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_Q
    call lwin.win_key_down
    test eax, eax
    jnz .exit_ok

    // Handle dynamic compositor resize
    cmp dword [rel g_inp + wl.LinuxInput.resized], 0
    je .chk_space
    mov dword [rel g_inp + wl.LinuxInput.resized], 0
    mov esi, [rel g_inp + wl.LinuxInput.client_w]
    mov edx, [rel g_inp + wl.LinuxInput.client_h]
    cmp esi, 128
    jb .chk_space
    cmp edx, 128
    jb .chk_space
    cmp esi, MAX_W
    jbe .rw_ok
    mov esi, MAX_W
.rw_ok:
    cmp edx, MAX_H
    jbe .rh_ok
    mov edx, MAX_H
.rh_ok:
    cmp esi, [rel g_cur_w]
    jne .do_resize
    cmp edx, [rel g_cur_h]
    je .chk_space
.do_resize:
    mov [rel g_cur_w], esi
    mov [rel g_cur_h], edx
    lea rdi, [rel g_win]
    call lwin.win_resize
    test rax, rax
    jnz .exit_ok
    mov edi, [rel g_cur_w]
    mov esi, [rel g_cur_h]
    mov edx, edi
    add edx, 63
    and edx, -64
    cmp edx, MAX_W
    jbe .rgw_ok
    mov edx, MAX_W
.rgw_ok:
    mov ecx, esi
    sub ecx, CHROME_H
    cmp ecx, 64
    jae .rgh_ok
    mov ecx, 64
.rgh_ok:
    mov [rel g_gpu_w], edx
    mov [rel g_gpu_h], ecx
    call rebuild_slot_ibs
    test rax, rax
    jz .exit_ok

.chk_space:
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
    mov ecx, eax
    and dword [rel g_inp + wl.LinuxInput.mouse_buttons], 0xff
    test ecx, 0x100
    jz .chk_lmb_held
    mov r8d, [rel g_inp + wl.LinuxInput.mouse_x]
    mov r9d, [rel g_inp + wl.LinuxInput.mouse_y]
    cmp r9d, CHROME_H
    jae .chk_lmb_held
    mov edx, [rel g_cur_w]
    sub edx, 32
    cmp r8d, edx
    jae .exit_ok                    // clicked [X] close button!
.chk_lmb_held:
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
    jae .start_drag
    movss [rel g_yaw], xmm0
    movss [rel g_pitch], xmm1
    lea rdi, [rel g_win]
    call lwin.win_start_move
    movss xmm0, [rel g_yaw]
    movss xmm1, [rel g_pitch]
    jmp .apply_cam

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

    // ---- ASYNC DOUBLE-BUFFERED SUBMISSION (slot s = 0 or 1) ----
    // 1. Wait ONLY for slot s's PREVIOUS frame (from 2 frames ago; normally already complete!)
    mov ebx, [rel g_slot]
    cmp dword [rel g_in_flight + rbx * 4], 0
    je .slot_ready
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    mov rcx, [rel g_seq + rbx * 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    test rax, rax
    jnz .exit_ok
    mov dword [rel g_in_flight + rbx * 4], 0

.slot_ready:
    // 2. Write slot s's MVP + lighting uniforms while GPU may still be finishing slot (1 - s)!
    movss xmm0, [rel g_yaw]
    movss xmm1, [rel g_pitch]
    cvtsi2ss xmm2, dword [rel g_gpu_h]
    cvtsi2ss xmm4, dword [rel g_gpu_w]
    divss xmm2, xmm4
    mulss xmm2, [rel f_fov]
    mov eax, [rel g_cur_w]
    sub eax, [rel g_gpu_w]
    cvtsi2ss xmm3, eax
    divss xmm3, xmm4

    imul eax, ebx, gt.GpuBuffer.SIZE
    lea rdi, [rel g_vs_unif_buf]
    mov rdi, [rdi + rax + gt.GpuBuffer.cpu_va]
    lea rsi, [rel g_fs_unif_buf]
    mov rsi, [rsi + rax + gt.GpuBuffer.cpu_va]
    call update_camera_uniforms

    // 3. Submit slot s's IB asynchronously with shared DMA-BUF BO handle (attaches kernel implicit fence!)
    //    IB clears color & depth via GPU CP-DMA (PKT3_DMA_DATA) and rasterizes directly into g_fb_slab[s]!
    imul eax, ebx, gt.GpuBuffer.SIZE
    lea rdx, [rel g_ib_buf]
    mov rdx, [rdx + rax + gt.GpuBuffer.gpu_va]
    mov ecx, [rel g_ib_bytes + rbx * 4]
    imul eax, ebx, gt.GpuSlab.SIZE
    lea r8, [rel g_fb_slab]
    mov r8d, [r8 + rax + gt.GpuSlab.handle]
    lea r9, [rel g_seq + rbx * 8]
    lea rdi, [rel g_dev]
    xor esi, esi                    // AMDGPU_HW_IP_GFX = 0
    call amdgpu.amdgpu_submit_ib_bo
    test rax, rax
    jnz .exit_ok
    mov dword [rel g_in_flight + rbx * 4], 1

    // 4. Present!
    //    - Wayland DMA-BUF path: ZERO CPU PIXEL COPY, ZERO IMMEDIATE WAIT!
    //      Hyprland/Sway synchronizes directly on the kernel DMA-BUF fence!
    cmp dword [rel g_use_dmabuf], 0
    je .pres_fallback
    lea rdi, [rel g_win]
    mov esi, [rel g_wl_buf_id + rbx * 4]
    call lwin.win_present_buffer
    test rax, rax
    jnz .exit_ok
    jmp .flip_slot

.pres_fallback:
    // Non-DMA-BUF fallback (e.g. --x11): wait for slot s, compact strided rows into g_x11_fb, PutImage!
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    mov rcx, [rel g_seq + rbx * 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    test rax, rax
    jnz .exit_ok
    mov dword [rel g_in_flight + rbx * 4], 0

    imul eax, ebx, gt.GpuSlab.SIZE
    lea r12, [rel g_fb_slab]
    mov r12, [r12 + rax + gt.GpuSlab.cpu_va]
    mov r13, [rel g_x11_fb]
    mov r14d, [rel g_gpu_w]
    shl r14d, 2                     // src_stride_bytes
    mov r15d, [rel g_cur_w]
    shl r15d, 2                     // dst_row_bytes
    xor ecx, ecx
.fb_cp:
    cmp ecx, [rel g_cur_h]
    jae .fb_send
    push rcx
    mov rdi, r13
    mov rsi, r12
    mov edx, r15d
    call mem.copy
    pop rcx
    add r12, r14
    add r13, r15
    add ecx, 1
    jmp .fb_cp
.fb_send:
    lea rdi, [rel g_win]
    mov rsi, [rel g_x11_fb]
    call lwin.win_present_xrgb32
    test rax, rax
    jnz .exit_ok

.flip_slot:
    xor ebx, 1
    mov [rel g_slot], ebx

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
    // Drain both async slots before freeing BOs!
    xor ebx, ebx
.fin_drain:
    cmp dword [rel g_in_flight + rbx * 4], 0
    je .fin_nx
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    mov rcx, [rel g_seq + rbx * 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
.fin_nx:
    mov edi, [rel g_dmabuf_fd + rbx * 4]
    cmp edi, 0
    jl .fin_nx2
    call linux.close
.fin_nx2:
    add ebx, 1
    cmp ebx, 2
    jb .fin_drain

    lea rdi, [rel g_dev]
    lea rsi, [rel g_fb_slab + 0]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    lea rsi, [rel g_fb_slab + gt.GpuSlab.SIZE]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    mov rdi, [rel g_x11_fb]
    test rdi, rdi
    jz .close_w
    mov esi, MAX_FB_B
    call linux.munmap
.close_w:
    lea rdi, [rel g_win]
    call lwin.win_close
    xor edi, edi
    call linux.exit

.fail_init:
    lea rdi, [rel g_dev]
    lea rsi, [rel g_fb_slab + 0]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    lea rsi, [rel g_fb_slab + gt.GpuSlab.SIZE]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call amdgpu.amdgpu_bo_free
.fail_bo:
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
.fail_gpu:
    mov rdi, [rel g_x11_fb]
    test rdi, rdi
    jz .fg_w
    mov esi, MAX_FB_B
    call linux.munmap
.fg_w:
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
emit apm4.text
emit agfx.text
emit amdgpu.text

// ============================================================================
// Read-Only Data (Strict RX Segment): RDNA 2 VS/FS, Math Constants, Font, Mesh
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
f_lx:         f32 0.40
f_ly:         f32 0.70
f_lz:         f32 0.59
f_hx:         f32 0.20
f_hy:         f32 0.37
f_hz:         f32 0.90
f_amb:        f32 0.22
f_spec:       f32 0.60

font_5x7:
    byte 0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11 // 0: K
    byte 0x11, 0x11, 0x0a, 0x04, 0x04, 0x04, 0x04 // 1: Y
    byte 0x0e, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e // 2: O
    byte 0x0e, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0e // 3: G
    byte 0x1e, 0x11, 0x11, 0x1e, 0x14, 0x12, 0x11 // 4: R
    byte 0x1f, 0x10, 0x10, 0x1e, 0x10, 0x10, 0x1f // 5: E
    byte 0x1c, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1c // 6: D
    byte 0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11 // 7: N
    byte 0x0e, 0x11, 0x11, 0x1f, 0x11, 0x11, 0x11 // 8: A
    byte 0x0e, 0x11, 0x01, 0x06, 0x08, 0x10, 0x1f // 9: 2
    byte 0x1e, 0x11, 0x11, 0x1e, 0x10, 0x10, 0x10 // 10: P
    byte 0x1e, 0x11, 0x11, 0x1e, 0x11, 0x11, 0x1e // 11: B

title_glyphs:
    byte 0, 1, 2, 3, 4, 5, 0xfe, 4, 6, 7, 8, 9, 0xfe, 10, 11, 4, 0xff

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

s_title: byte "Kyogre Bare-Metal RDNA 2 PBR Viewer", 0

// ============================================================================
// Page-Separated Strict RW BSS Segment (Non-Executable!)
// ============================================================================
align 0x1000
text_end:
region bss, address=text_end
    g_win:            reserve lwin.LinuxWindow, align=16
    g_inp:            reserve wl.LinuxInput, align=16
    g_dev:            reserve amdgpu.AmdgpuDevice, align=16
    g_slab:           reserve gt.GpuSlab, align=16
    g_fb_slab:        reserve gt.GpuSlab[2], align=16
    g_arena:          reserve gt.GpuArena, align=16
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
    g_pm4:            reserve apm4.AmdPm4Stream, align=16
    g_desc:           reserve agfx.AmdGfxDrawDesc, align=16
    g_sleep_ts:       reserve sys.Timespec, align=8
    g_x11_fb:         reserve u64, align=8
    g_envp:           reserve u64, align=8
    g_dev_path:       reserve u64, align=8
    g_seq:            reserve u64[2], align=8
    g_prev_ns:        reserve u64, align=8
    g_frame_start_ns: reserve u64, align=8
    g_ib_bytes:       reserve u32[2], align=4
    g_in_flight:      reserve u32[2], align=4
    g_dmabuf_fd:      reserve i32[2], align=4
    g_wl_buf_id:      reserve u32[2], align=4
    g_use_dmabuf:     reserve u32, align=4
    g_slot:           reserve u32, align=4
    g_cb_yoff:        reserve u32, align=4
    g_win_mode:       reserve u32, align=4
    g_max_frames:     reserve u32, align=4
    g_frame_cnt:      reserve u32, align=4
    g_cur_w:          reserve u32, align=4
    g_cur_h:          reserve u32, align=4
    g_gpu_w:          reserve u32, align=4
    g_gpu_h:          reserve u32, align=4
    g_spin:           reserve u32, align=4
    g_prev_space:     reserve u32, align=4
    g_prev_lmb:       reserve u32, align=4
    g_dragging:       reserve u32, align=4
    g_last_mx:        reserve i32, align=4
    g_last_my:        reserve i32, align=4
    g_yaw:            reserve f32, align=4
    g_pitch:          reserve f32, align=4
    g_dt:             reserve f32, align=4
    mem_end:
end
