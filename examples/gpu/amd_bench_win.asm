// examples/gpu/amd_bench_win.asm — Interactive Visual Bare-Metal AMD RDNA 2 3D Stress Benchmark
// ZERO Vulkan, ZERO OpenGL, ZERO Mesa, ZERO libwayland-client, ZERO libX11, ZERO libc!
// 100% pure self-hosted Kyogre x86-64 assembly showcasing:
//   - Real procedural 3D PBR meshes from std/gfx/mesh.asm:
//       Hero Gold Torus (1152 tris) + Orbit Toruses (360 tris) + Smooth UV Spheres (320 tris)
//       + Faceted Diamond Crystals (12 tris) + Micro-Tiled PBR Cubes (12 tris)
//   - Exact view-space rotated normals, metallic specular PBR, Fresnel rim glow, and 8 material palettes
//   - Uncapped zero-copy DMA-BUF Wayland scanout (with automatic X11/SHM fallback)
//   - GPU CP-DMA clears (color + Z32 depth), 56B fast-path multi-mesh draws, 2-slot async GFX pipelining
//   - Live toggleable Concurrent Async Compute (AMDGPU_HW_IP_COMPUTE Wave32 FMA/SFU alongside GFX)
//   - Real hardware BOTTOM_OF_PIPE_TS GPU utilization % + live GDDR6 VRAM streaming bandwidth (GB/s)
//   - Strict W^X ELF64 (`elf.elf64_wx_header`) + 64px live telemetry HUD (`std/gfx/font5x7.asm`)
//
// Interactive Controls:
//   1 / 2 / 3 / 4 / 5       : set object count (64 / 256 / 512 / 1024 / 2048; or --objects 4096)
//   M                       : cycle mesh mix (MIX GALAXY / TORUS / SPHERE / CRYSTAL / CUBE)
//   C                       : toggle concurrent Async Compute workload on AMDGPU_HW_IP_COMPUTE
//   B                       : re-run live GDDR6 VRAM streaming bandwidth burst (GB/s)
//   Left-drag / Arrows / AD : orbit 3D camera
//   W / S                   : zoom camera in / out
//   Space                   : pause / resume galaxy orbit
//   R                       : reset camera
//   Left-drag top bar       : move window (Wayland)
//   Click [X] / Esc / Q     : exit cleanly
//
// CLI flags:
//   --wayland               force native Wayland backend
//   --x11                   force native X11 backend
//   --dev <path>            select DRM render node (e.g. /dev/dri/renderD129)
//   --objects <N>           initial object count (2..4096, default 512)
//   --compute               enable concurrent async compute on startup
//   --frames <N>            render N frames then exit (for automated tests)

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
import "std/gfx/mesh.asm" as mesh
import "std/gfx/font5x7.asm" as f57
import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_regs.asm" as ag10r
import "std/gpu/amd/gfx10_3d_regs.asm" as ag3d
import "std/gpu/amd/pm4.asm" as apm4
import "std/gpu/amd/compute.asm" as acs
import "std/gpu/amd/gfx.asm" as agfx
import "std/gpu/drm/amdgpu_rt.asm" as amdgpu

INIT_W          = 1152
INIT_H          = 768
MAX_W           = 3840
MAX_H           = 2160
CHROME_H        = 64                // 64px two-row HUD bar (64 * stride is 16 KiB aligned for CB0!)
TEX_W           = 64
TEX_H           = 64
TEX_BYTES       = TEX_W * TEX_H * 4
MAX_OBJECTS     = 4096
SUB_RADAR_MAX   = 512               // Top-right radar sub-viewport objects (in --multi / V mode)
SUB_HERO_MAX    = 64                // Bottom-right hero close-up sub-viewport objects
SLOT_MVP_BYTES  = (MAX_OBJECTS + SUB_RADAR_MAX + SUB_HERO_MAX) * 64
IB_BYTES        = 327680            // 320 KiB per GFX slot IB (fits >5,000 56B fast draws + 3 viewports!)
MAX_FB_B        = 3840 * 2176 * 4   // 31.9 MiB per exportable 4K DMA-BUF BO (3x = tear-free triple-buffered!)
SLAB_BYTES      = 46137344          // 44 MiB private GPU slab (4K Z32 depth + 3x IBs + 3x MVPs + shaders)
VRAM_BW_B       = 33554432          // 32 MiB per VRAM BW buffer (32 passes x 64 MiB R+W = 2048 MiB)
VRAM_BW_PASSES  = 32
VRAM_BW_GROUPS  = 32768             // VRAM_BW_B / 1024 (64 lanes * 16B = 1024B/group)
VRAM_BW_TOTAL   = 2147483648        // VRAM_BW_B * 2 * VRAM_BW_PASSES = 2048 MiB (2.0 GiB)
PRESENT_NS      = 8000000           // Present to Wayland at ~125 Hz (tear-free, zero socket flood) while GPU renders UNCAPPED!
CS_GROUPS       = 2048              // 131,072 Wave32 threads for live concurrent async compute
CS_ITERS        = 24                // ~1.5-2.0 ms ALU/SFU burst on RX 6700 XT

// Palette & HUD Colors (XRGB8888)
BG_XRGB         = 0xff0b0f1a        // deep cosmic space navy
HUD_BG          = 0xff131928        // sleek dark HUD header
HUD_ROW2        = 0xff0f1422        // slightly darker telemetry strip
HUD_TOP         = 0xff28344e        // 1px top highlight
HUD_DIV         = 0xff2c3956        // 1px divider
HUD_PILL        = 0xff1d273d        // subtle badge fill
HUD_PILL_ON     = 0xff193b34        // emerald active badge fill
CLOSE_BG        = 0xff4c222d        // crimson close button
COL_WHITE       = 0xffeef3ff
COL_MUTED       = 0xff8c9bb8
COL_CYAN        = 0xff46d8f0
COL_GOLD        = 0xfff6c14c
COL_GREEN       = 0xff3ee08e
COL_ORANGE      = 0xfff08a46
COL_PINK        = 0xfff46aa0
Z_CLEAR         = 0x3f800000        // 1.0f

// ============================================================================
// Portable Shaders: Exact View-Space Normal PBR VS/FS + Async ALU & BW Compute
// ============================================================================
shader vertex vbench_vs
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

    v0  = in_pos.x
    v1  = in_pos.y
    v2  = in_pos.z
    v11 = in_pos.w                  // u -> bary(3)
    v16 = in_col.x                  // nx
    v17 = in_col.y                  // ny
    v18 = in_col.z                  // nz
    v12 = in_col.w                  // v -> bary(4)
    v13 = 0.0
    v14 = 0.0
    v15 = 1.0

    // Clip X + view-scaled normal X (using row 0 of MVP)
    v20 = m03
    v21 = m00
    v4  = fma(v21, v0, v20)
    v8  = fmul(v21, v16)
    v21 = m01
    v4  = fma(v21, v1, v4)
    v8  = fma(v21, v17, v8)
    v21 = m02
    v4  = fma(v21, v2, v4)
    v8  = fma(v21, v18, v8)

    // Clip Y + view-scaled normal Y (using row 1 of MVP)
    v20 = m13
    v21 = m10
    v5  = fma(v21, v0, v20)
    v9  = fmul(v21, v16)
    v21 = m11
    v5  = fma(v21, v1, v5)
    v9  = fma(v21, v17, v9)
    v21 = m12
    v5  = fma(v21, v2, v5)
    v9  = fma(v21, v18, v9)

    // Clip Z (row 2 of MVP)
    v20 = m23
    v21 = m20
    v6  = fma(v21, v0, v20)
    v21 = m21
    v6  = fma(v21, v1, v6)
    v21 = m22
    v6  = fma(v21, v2, v6)

    // Clip W + view normal Z (row 3 of MVP = exact R_view row 2!)
    v20 = m33
    v21 = m30
    v7  = fma(v21, v0, v20)
    v10 = fmul(v21, v16)
    v21 = m31
    v7  = fma(v21, v1, v7)
    v10 = fma(v21, v17, v10)
    v21 = m32
    v7  = fma(v21, v2, v7)
    v10 = fma(v21, v18, v10)
    end_shader
end

shader fragment vbench_fs
    uniform u_lx     @ 0
    uniform u_ly     @ 1
    uniform u_lz     @ 2
    uniform u_hx     @ 3
    uniform u_hy     @ 4
    uniform u_hz     @ 5
    uniform u_amb    @ 6
    uniform u_spec   @ 7
    uniform u_cr     @ 8
    uniform u_cg     @ 9
    uniform u_cb     @ 10
    uniform u_rim    @ 11
    uniform u_inv_fx @ 12
    uniform u_inv_fy @ 13
    texture albedo   @ 0

    v4  = bary(0)
    v5  = bary(1)
    v6  = bary(2)
    v7  = bary(3)
    v8  = bary_last(4)

    // Hardware MIMG 2D texture sample (brushed metallic micro-detail)
    (v16, v17, v18, v19) = sample2d(albedo, v7, v8)

    // Un-project exact view-space normal & normalize
    v10 = u_inv_fx
    v4  = fmul(v4, v10)
    v10 = u_inv_fy
    v5  = fmul(v5, v10)
    v9  = fmul(v4, v4)
    v9  = fma(v5, v5, v9)
    v9  = fma(v6, v6, v9)
    v10 = 0.0001
    v9  = fadd(v9, v10)
    v9  = frsq(v9)
    v4  = fmul(v4, v9)
    v5  = fmul(v5, v9)
    v6  = fmul(v6, v9)

    // Key light diffuse: ndotl = max(0, dot(N, L))
    v10 = u_lx
    v11 = fmul(v4, v10)
    v10 = u_ly
    v11 = fma(v5, v10, v11)
    v10 = u_lz
    v11 = fma(v6, v10, v11)
    v12 = 0.0
    v11 = fmax(v11, v12)

    // Cool studio fill bounce from lower-left-front: (-0.55, -0.45, -0.70)
    v10 = -0.55
    v22 = fmul(v4, v10)
    v10 = -0.45
    v22 = fma(v5, v10, v22)
    v10 = -0.70
    v22 = fma(v6, v10, v22)
    v22 = fmax(v22, v12)
    v10 = 0.24
    v22 = fmul(v22, v10)

    // Blinn-Phong specular: pow(max(0, dot(N, H)), 16) * u_spec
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

    // Fresnel rim glow: (1 - max(0, -N.z))^2 * u_rim
    v20 = fsub(v12, v6)
    v20 = fmax(v20, v12)
    v15 = 1.0
    v21 = fsub(v15, v20)
    v21 = fmul(v21, v21)
    v10 = u_rim
    v21 = fmul(v21, v10)

    // Combine: albedo * mat_tint * (amb + 0.88*ndotl + fill) + metallic spec + rim
    v10 = 0.88
    v14 = u_amb
    v14 = fma(v11, v10, v14)
    v14 = fadd(v14, v22)

    // R channel
    v23 = u_cr
    v0  = fmul(v16, v23)
    v0  = fmul(v0, v14)
    v10 = 0.65
    v24 = 0.35
    v25 = fma(v23, v24, v10)
    v0  = fma(v13, v25, v0)
    v25 = fma(v23, v10, v24)
    v0  = fma(v21, v25, v0)
    v0  = fmin(v0, v15)

    // G channel
    v23 = u_cg
    v1  = fmul(v17, v23)
    v1  = fmul(v1, v14)
    v25 = fma(v23, v24, v10)
    v1  = fma(v13, v25, v1)
    v25 = fma(v23, v10, v24)
    v1  = fma(v21, v25, v1)
    v1  = fmin(v1, v15)

    // B channel
    v23 = u_cb
    v2  = fmul(v18, v23)
    v2  = fmul(v2, v14)
    v25 = fma(v23, v24, v10)
    v2  = fma(v13, v25, v2)
    v25 = fma(v23, v10, v24)
    v2  = fma(v21, v25, v2)
    v2  = fmin(v2, v15)

    v3  = 1.0
    end_shader
end

// Heavy Wave32 ALU/SFU compute kernel for live Concurrent GFX + Async Compute mode
shader compute vbench_alu_cs, local=(64, 1, 1)
    buffer  out_buf @ 0
    uniform u_iters @ 0

    let gid @ v0, i @ v1, n @ v2, a @ v3, b @ v4, c @ v5, d @ v6, k1 @ v7, k2 @ v8, off @ v9
    gid = global_id.x
    n   = u_iters
    a   = u32_to_f32(gid)
    k1  = 0.0001
    a   = fmul(a, k1)
    b   = 1.000123
    c   = 0.999871
    d   = 0.5
    k1  = 1.00001
    k2  = 0.00037
    i   = 0
    while u32 i < n do
        a = fma(a, c, k2)
        b = fma(b, c, a)
        d = fma(d, k1, b)
        a = fma(d, c, k2)
        b = fma(a, k1, d)
        d = fadd(d, k1)
        d = frsq(d)
        a = fma(a, d, b)
        b = fma(b, d, k2)
        i = i + 1
    end
    d   = fadd(a, b)
    n   = f32_to_u32(d)
    off = gid << 2
    store32 out_buf[off], n
    end_shader
end

// 4x-unrolled Wave32 GDDR6 VRAM streaming bandwidth kernel (16B read + 16B write = 32B/lane)
shader compute vbench_bw_cs, local=(64, 1, 1)
    buffer  src_buf @ 0
    buffer  dst_buf @ 1
    uniform u_xor   @ 0

    let gid @ v0, off0 @ v1, off1 @ v2, off2 @ v3, off3 @ v4
    let xk @ v5, r0 @ v6, r1 @ v7, r2 @ v8, r3 @ v9
    gid  = global_id.x
    off0 = gid << 4
    off1 = off0 + 4
    off2 = off0 + 8
    off3 = off0 + 12
    xk   = u_xor
    r0   = load32 src_buf[off0]
    r1   = load32 src_buf[off1]
    r2   = load32 src_buf[off2]
    r3   = load32 src_buf[off3]
    r0   = r0 ^ xk
    r1   = r1 ^ xk
    r2   = r2 ^ xk
    r3   = r3 ^ xk
    store32 dst_buf[off0], r0
    store32 dst_buf[off1], r1
    store32 dst_buf[off2], r2
    store32 dst_buf[off3], r3
    end_shader
end

// ============================================================================
// Strict W^X ELF64 Header (RX PT_LOAD + RW PT_LOAD + NX PT_GNU_STACK)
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

contract parse_u32
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rdi, flags
    stack_max 0
    stack_net 0
end

contract init_trig_lut
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
    stack_max 48
    stack_net 0
end

contract gen_brushed_metal_tex
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract update_material_palettes
    inputs    xmm0, xmm1
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8, xmm0..xmm3, flags
    stack_max 0
    stack_net 0
end

contract fill_galaxy_mvps
    inputs    rdi, rsi, xmm0, xmm1, xmm2, xmm3, xmm4, xmm5
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm15, flags
    stack_max 192
    stack_net 0
end

contract draw_hud_bar
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 352
    stack_net 0
end

contract measure_vram_bw
    inputs    none
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 320
    stack_net 0
end

contract record_slot_ib
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0, xmm1, flags
    stack_max 448
    stack_net 0
end

contract rebuild_all_slots
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
    stack_max 544
    stack_net 0
end

// ============================================================================
// Core Helpers: Clock, LUT, Procedural Brushed-Metal Texture & PBR Materials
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

// Precompute 1024-entry sin(2*pi*i/1024) LUT for ultra-fast per-object orbital transforms
align 16
init_trig_lut:
    frame save rbx, r12, align 16
        lea rbx, [rel g_sin_lut]
        xor r12d, r12d
    .lp:
        cvtsi2ss xmm0, r12d
        mulss xmm0, [rel f_lut_step]
        call mesh.mesh_sin_f32
        movss [rbx + r12 * 4], xmm0
        add r12d, 1
        cmp r12d, 1024
        jb .lp
    end
    ret

// Procedural 64x64 brushed metallic micro-grid texture (high-contrast albedo in [0.76..1.00])
align 16
gen_brushed_metal_tex:
    xor ecx, ecx                    // y = 0..63
.ty:
    xor edx, edx                    // x = 0..63
.tx:
    // Subtle brushed horizontal grain + crisp tech panel seam every 16px
    mov r8d, edx
    and r8d, 15
    mov r9d, ecx
    and r9d, 15
    mov eax, 232
    // Brushed streak modulation
    mov r10d, ecx
    imul r10d, r10d, 17
    xor r10d, edx
    and r10d, 15
    add eax, r10d                   // 232..247
    // Subtle specular highlight diagonal
    mov r10d, edx
    add r10d, ecx
    and r10d, 31
    cmp r10d, 3
    jae .chk_seam
    add eax, 8
.chk_seam:
    test r8d, r8d
    jz .seam
    test r9d, r9d
    jz .seam
    jmp .clamp
.seam:
    mov eax, 152                    // crisp recessed metallic panel groove
.clamp:
    cmp eax, 255
    jbe .pack
    mov eax, 255
.pack:
    mov r10d, eax
    mov r11d, eax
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

// update_material_palettes(xmm0=inv_fx, xmm1=inv_fy)
// Writes all 8 PBR material FS uniform blocks (8 x 64B) into g_fs_mats_buf!
align 16
update_material_palettes:
    mov rdi, [rel g_fs_mats_buf + gt.GpuBuffer.cpu_va]
    lea rsi, [rel mat_palette_rgb]
    xor ecx, ecx
.lp:
    // Shared view-space key light L & half-vector H (camera looks along +Z; front normals have N.z < 0)
    mov eax, [rel f_lx]
    mov [rdi + 0], eax
    mov eax, [rel f_ly]
    mov [rdi + 4], eax
    mov eax, [rel f_lz]
    mov [rdi + 8], eax
    mov eax, [rel f_hx]
    mov [rdi + 12], eax
    mov eax, [rel f_hy]
    mov [rdi + 16], eax
    mov eax, [rel f_hz]
    mov [rdi + 20], eax
    mov eax, [rel f_amb]
    mov [rdi + 24], eax
    mov eax, [rel f_spec]
    mov [rdi + 28], eax
    // Per-material RGB tint + Fresnel rim + inv_fx/inv_fy
    mov eax, [rsi + 0]
    mov [rdi + 32], eax
    mov eax, [rsi + 4]
    mov [rdi + 36], eax
    mov eax, [rsi + 8]
    mov [rdi + 40], eax
    mov eax, [rsi + 12]
    mov [rdi + 44], eax             // u_rim
    movss [rdi + 48], xmm0          // u_inv_fx
    movss [rdi + 52], xmm1          // u_inv_fy
    mov dword [rdi + 56], 0
    mov dword [rdi + 60], 0
    add rdi, 64
    add rsi, 16
    add ecx, 1
    cmp ecx, 8
    jb .lp
    sfence
    ret

// fill_galaxy_mvps(rdi=f32* out_Nx16, esi=N, xmm0=time_rad, xmm1=yaw, xmm2=pitch, xmm3=cam_dist, xmm4=fx, xmm5=fy)
// Computes N independent 4x4 column-major MVPs for the Hero Centerpiece + 3D Swirling Galaxy!
// Uses g_sin_lut[0..1023] so 4,096 objects update in ~0.2 ms on CPU!
align 16
fill_galaxy_mvps:
    frame save rbx, r12, r13, r14, r15, locals(fx: f32, fy: f32, cdist: f32, t_rad: f32, v00: f32, v01: f32, v02: f32, v10: f32, v11: f32, v12: f32, v20: f32, v21: f32, v22: f32, obj_s: f32, inv_n: f32, t_idx: u32, wx: f32, wy: f32, wz: f32, scale: f32, m00: f32, m01: f32, m02: f32, m10: f32, m11: f32, m12: f32, m20: f32, m21: f32), align 16
        mov rbx, rdi                // dst MVP array
        mov r12d, esi               // N
        movss [rsp + frame.t_rad], xmm0
        movss [rsp + frame.cdist], xmm3
        movss [rsp + frame.fx], xmm4
        movss [rsp + frame.fy], xmm5

        // Convert time_rad to LUT angle units (t * 1024 / 2pi)
        mulss xmm0, [rel f_rad_to_lut]
        cvttss2si eax, xmm0
        mov [rsp + frame.t_idx], eax

        // Compute Camera View Rotation V = RotX(-pitch) * RotY(yaw) via LUT
        lea r14, [rel g_sin_lut]
        movss xmm0, xmm1
        mulss xmm0, [rel f_rad_to_lut]
        cvttss2si eax, xmm0
        and eax, 1023
        movss xmm6, [r14 + rax * 4] // sy
        add eax, 256
        and eax, 1023
        movss xmm7, [r14 + rax * 4] // cy

        movss xmm0, xmm2
        mulss xmm0, [rel f_rad_to_lut]
        cvttss2si eax, xmm0
        and eax, 1023
        movss xmm8, [r14 + rax * 4] // sp
        add eax, 256
        and eax, 1023
        movss xmm9, [r14 + rax * 4] // cp

        // Row 0 of V: (cy, 0, sy)
        movss [rsp + frame.v00], xmm7
        xorps xmm0, xmm0
        movss [rsp + frame.v01], xmm0
        movss [rsp + frame.v02], xmm6
        // Row 1 of V: (sp*sy, cp, sp*cy)
        movss xmm0, xmm8
        mulss xmm0, xmm6
        movss [rsp + frame.v10], xmm0
        movss [rsp + frame.v11], xmm9
        movss xmm0, xmm8
        mulss xmm0, xmm7
        movss [rsp + frame.v12], xmm0
        // Row 2 of V: (-cp*sy, -sp, cp*cy)
        movss xmm0, xmm9
        mulss xmm0, xmm6
        xorps xmm0, [rel f_sign_mask]
        movss [rsp + frame.v20], xmm0
        movss xmm0, xmm8
        xorps xmm0, [rel f_sign_mask]
        movss [rsp + frame.v21], xmm0
        movss xmm0, xmm9
        mulss xmm0, xmm7
        movss [rsp + frame.v22], xmm0

        // Adaptive satellite scale based on object count N
        mov eax, [rel f_sat_s_64]
        cmp r12d, 64
        jbe .sc_set
        mov eax, [rel f_sat_s_256]
        cmp r12d, 256
        jbe .sc_set
        mov eax, [rel f_sat_s_512]
        cmp r12d, 512
        jbe .sc_set
        mov eax, [rel f_sat_s_1024]
        cmp r12d, 1024
        jbe .sc_set
        mov eax, [rel f_sat_s_2048]
        cmp r12d, 2048
        jbe .sc_set
        mov eax, [rel f_sat_s_4096]
    .sc_set:
        mov [rsp + frame.obj_s], eax

        // inv_n = 1.0 / max(1, N - 2)
        lea eax, [r12d - 2]
        cmp eax, 1
        jae .in_ok
        mov eax, 1
    .in_ok:
        cvtsi2ss xmm0, eax
        movss xmm1, [rel f_one]
        divss xmm1, xmm0
        movss [rsp + frame.inv_n], xmm1

        mov r15d, [rsp + frame.t_idx]
        xor r13d, r13d              // i = 0..N-1
    .obj_lp:
        cmp r13d, r12d
        jae .done

        test r13d, r13d
        jnz .chk_hero1
        // Object 0: Large Hero Gold Torus at origin (0, 0, 0)
        xorps xmm0, xmm0
        movss [rsp + frame.wx], xmm0
        movss [rsp + frame.wy], xmm0
        movss [rsp + frame.wz], xmm0
        mov eax, [rel f_hero0_s]
        mov [rsp + frame.scale], eax
        mov eax, r15d               // ay = t * 0.75
        imul eax, eax, 3
        sar eax, 2
        mov ecx, r15d               // ax = t * 0.5
        sar ecx, 1
        jmp .build_rot

    .chk_hero1:
        cmp r13d, 1
        jne .sat_obj
        // Object 1: Inner Hero Cyan Crystal spinning inside the Torus
        xorps xmm0, xmm0
        movss [rsp + frame.wx], xmm0
        movss [rsp + frame.wy], xmm0
        movss [rsp + frame.wz], xmm0
        mov eax, [rel f_hero1_s]
        mov [rsp + frame.scale], eax
        mov eax, r15d
        neg eax
        shl eax, 1                  // ay = -2 * t
        mov ecx, r15d
        sar ecx, 2                  // ax = 0.25 * t
        jmp .build_rot

    .sat_obj:
        // Objects 2..N-1: Multi-arm 3D spiral galaxy with harmonic wave height
        lea eax, [r13d - 2]
        cvtsi2ss xmm0, eax
        mulss xmm0, [rsp + frame.inv_n]     // u in [0, 1)
        sqrtss xmm1, xmm0                   // sqrt(u) for uniform 2D disk density
        // radius = 1.95 + 4.15 * sqrt(u)
        movss xmm2, xmm1
        mulss xmm2, [rel f_gal_rspan]
        addss xmm2, [rel f_gal_rmin]        // rad

        // Inner objects orbit faster (Kepler-ish swirl): orbit_speed = (4 - (i & 3))
        mov ecx, r13d
        and ecx, 3
        mov edx, 4
        sub edx, ecx
        mov eax, r15d
        mul edx
        sar eax, 3                          // gentle orbital drift
        mov ecx, r13d
        imul ecx, ecx, 391                  // golden angle in 1024-LUT units!
        add eax, ecx
        and eax, 1023
        movss xmm3, [r14 + rax * 4]         // sin(orb)
        lea edx, [eax + 256]
        and edx, 1023
        movss xmm4, [r14 + rdx * 4]         // cos(orb)

        // wx = rad * cos(orb), wz = rad * sin(orb)
        movss xmm5, xmm2
        mulss xmm5, xmm4
        movss [rsp + frame.wx], xmm5
        movss xmm5, xmm2
        mulss xmm5, xmm3
        movss [rsp + frame.wz], xmm5

        // wy = 0.55 * sin(3*orb + t) + vertical shell band
        lea ecx, [eax + eax * 2]
        add ecx, r15d
        and ecx, 1023
        movss xmm5, [r14 + rcx * 4]
        mulss xmm5, [rel f_gal_wave]
        mov eax, r13d
        and eax, 7
        sub eax, 3
        cvtsi2ss xmm6, eax
        mulss xmm6, [rel f_gal_band]
        addss xmm5, xmm6
        movss [rsp + frame.wy], xmm5

        // Scale with subtle per-object size variation (0.85x..1.25x)
        mov eax, r13d
        and eax, 3
        cvtsi2ss xmm6, eax
        mulss xmm6, [rel f_svar_step]
        addss xmm6, [rel f_svar_base]
        mulss xmm6, [rsp + frame.obj_s]
        movss [rsp + frame.scale], xmm6

        // Per-object independent tumble (ay, ax)
        mov eax, r13d
        imul eax, eax, 137
        add eax, r15d
        mov ecx, r13d
        imul ecx, ecx, 73
        mov edx, r15d
        sar edx, 1
        add ecx, edx

    .build_rot:
        // Local rotation M = scale * RotY(ay) * RotX(ax)
        // RotY(ay)*RotX(ax):
        //   col0 = ( cy,      0,  -sy     )
        //   col1 = ( sy*sx,  cx,   cy*sx  )
        //   col2 = ( sy*cx, -sx,   cy*cx  )
        and eax, 1023
        movss xmm0, [r14 + rax * 4]         // sy
        add eax, 256
        and eax, 1023
        movss xmm1, [r14 + rax * 4]         // cy

        and ecx, 1023
        movss xmm2, [r14 + rcx * 4]         // sx
        add ecx, 256
        and ecx, 1023
        movss xmm3, [r14 + rcx * 4]         // cx

        movss xmm4, [rsp + frame.scale]
        // Store scaled M columns in locals: m00..m21, plus m22 in xmm9
        movss xmm5, xmm1
        mulss xmm5, xmm4
        movss [rsp + frame.m00], xmm5       // s*cy
        xorps xmm5, xmm5
        movss [rsp + frame.m10], xmm5       // 0
        movss xmm5, xmm0
        mulss xmm5, xmm4
        xorps xmm5, [rel f_sign_mask]
        movss [rsp + frame.m20], xmm5       // -s*sy

        movss xmm5, xmm0
        mulss xmm5, xmm2
        mulss xmm5, xmm4
        movss [rsp + frame.m01], xmm5       // s*sy*sx
        movss xmm5, xmm3
        mulss xmm5, xmm4
        movss [rsp + frame.m11], xmm5       // s*cx
        movss xmm5, xmm1
        mulss xmm5, xmm2
        mulss xmm5, xmm4
        movss [rsp + frame.m21], xmm5       // s*cy*sx

        movss xmm6, xmm0
        mulss xmm6, xmm3
        mulss xmm6, xmm4                    // m02 = s*sy*cx
        movss xmm7, xmm2
        mulss xmm7, xmm4
        xorps xmm7, [rel f_sign_mask]       // m12 = -s*sx
        movss xmm8, xmm1
        mulss xmm8, xmm3
        mulss xmm8, xmm4                    // m22 = s*cy*cx

        // Load projection constants
        movss xmm12, [rsp + frame.fx]
        movss xmm13, [rsp + frame.fy]
        movss xmm14, [rel f_proj_a]

        // --- Column 0 of MVP = P * V * M_col0 (note m10 = 0!) ---
        movss xmm0, [rsp + frame.m00]
        movss xmm1, [rsp + frame.m20]
        // rx = v00*m00 + v02*m20
        movss xmm2, [rsp + frame.v00]
        mulss xmm2, xmm0
        movss xmm3, [rsp + frame.v02]
        mulss xmm3, xmm1
        addss xmm2, xmm3
        mulss xmm2, xmm12
        movss [rbx + 0], xmm2
        // ry = v10*m00 + v12*m20
        movss xmm2, [rsp + frame.v10]
        mulss xmm2, xmm0
        movss xmm3, [rsp + frame.v12]
        mulss xmm3, xmm1
        addss xmm2, xmm3
        mulss xmm2, xmm13
        movss [rbx + 4], xmm2
        // rz = v20*m00 + v22*m20
        movss xmm2, [rsp + frame.v20]
        mulss xmm2, xmm0
        movss xmm3, [rsp + frame.v22]
        mulss xmm3, xmm1
        addss xmm2, xmm3
        movss xmm3, xmm2
        mulss xmm3, xmm14
        movss [rbx + 8], xmm3
        movss [rbx + 12], xmm2

        // --- Column 1 of MVP = P * V * M_col1 ---
        movss xmm0, [rsp + frame.m01]
        movss xmm1, [rsp + frame.m11]
        movss xmm2, [rsp + frame.m21]
        // rx = v00*m01 + v02*m21 (v01=0)
        movss xmm3, [rsp + frame.v00]
        mulss xmm3, xmm0
        movss xmm4, [rsp + frame.v02]
        mulss xmm4, xmm2
        addss xmm3, xmm4
        mulss xmm3, xmm12
        movss [rbx + 16], xmm3
        // ry = v10*m01 + v11*m11 + v12*m21
        movss xmm3, [rsp + frame.v10]
        mulss xmm3, xmm0
        movss xmm4, [rsp + frame.v11]
        mulss xmm4, xmm1
        addss xmm3, xmm4
        movss xmm4, [rsp + frame.v12]
        mulss xmm4, xmm2
        addss xmm3, xmm4
        mulss xmm3, xmm13
        movss [rbx + 20], xmm3
        // rz = v20*m01 + v21*m11 + v22*m21
        movss xmm3, [rsp + frame.v20]
        mulss xmm3, xmm0
        movss xmm4, [rsp + frame.v21]
        mulss xmm4, xmm1
        addss xmm3, xmm4
        movss xmm4, [rsp + frame.v22]
        mulss xmm4, xmm2
        addss xmm3, xmm4
        movss xmm4, xmm3
        mulss xmm4, xmm14
        movss [rbx + 24], xmm4
        movss [rbx + 28], xmm3

        // --- Column 2 of MVP = P * V * M_col2 (m02=xmm6, m12=xmm7, m22=xmm8) ---
        movss xmm3, [rsp + frame.v00]
        mulss xmm3, xmm6
        movss xmm4, [rsp + frame.v02]
        mulss xmm4, xmm8
        addss xmm3, xmm4
        mulss xmm3, xmm12
        movss [rbx + 32], xmm3

        movss xmm3, [rsp + frame.v10]
        mulss xmm3, xmm6
        movss xmm4, [rsp + frame.v11]
        mulss xmm4, xmm7
        addss xmm3, xmm4
        movss xmm4, [rsp + frame.v12]
        mulss xmm4, xmm8
        addss xmm3, xmm4
        mulss xmm3, xmm13
        movss [rbx + 36], xmm3

        movss xmm3, [rsp + frame.v20]
        mulss xmm3, xmm6
        movss xmm4, [rsp + frame.v21]
        mulss xmm4, xmm7
        addss xmm3, xmm4
        movss xmm4, [rsp + frame.v22]
        mulss xmm4, xmm8
        addss xmm3, xmm4
        movss xmm4, xmm3
        mulss xmm4, xmm14
        movss [rbx + 40], xmm4
        movss [rbx + 44], xmm3

        // --- Column 3 of MVP = P * (V * w + (0, 0, cam_dist)) ---
        movss xmm0, [rsp + frame.wx]
        movss xmm1, [rsp + frame.wy]
        movss xmm2, [rsp + frame.wz]
        // tx = v00*wx + v02*wz
        movss xmm3, [rsp + frame.v00]
        mulss xmm3, xmm0
        movss xmm4, [rsp + frame.v02]
        mulss xmm4, xmm2
        addss xmm3, xmm4
        mulss xmm3, xmm12
        movss [rbx + 48], xmm3
        // ty = v10*wx + v11*wy + v12*wz + y_lift (centers galaxy cleanly in viewport!)
        movss xmm3, [rsp + frame.v10]
        mulss xmm3, xmm0
        movss xmm4, [rsp + frame.v11]
        mulss xmm4, xmm1
        addss xmm3, xmm4
        movss xmm4, [rsp + frame.v12]
        mulss xmm4, xmm2
        addss xmm3, xmm4
        addss xmm3, [rel f_cam_ylift]
        mulss xmm3, xmm13
        movss [rbx + 52], xmm3
        // tz = v20*wx + v21*wy + v22*wz + cdist
        movss xmm3, [rsp + frame.v20]
        mulss xmm3, xmm0
        movss xmm4, [rsp + frame.v21]
        mulss xmm4, xmm1
        addss xmm3, xmm4
        movss xmm4, [rsp + frame.v22]
        mulss xmm4, xmm2
        addss xmm3, xmm4
        addss xmm3, [rsp + frame.cdist]
        movss xmm4, xmm3
        mulss xmm4, xmm14
        addss xmm4, [rel f_proj_b]
        movss [rbx + 56], xmm4
        movss [rbx + 60], xmm3

        add rbx, 64
        add r13d, 1
        jmp .obj_lp

    .done:
    end
    ret

// ============================================================================
// Live 64px Two-Row Telemetry HUD Header (via std/gfx/font5x7.asm!)
// ============================================================================
// draw_hud_bar(rdi=u32* fb, esi=stride_px, edx=vis_w)
align 16
draw_hud_bar:
    frame save rbx, r12, r13, r14, r15, align 16
        mov rbx, rdi                // fb
        mov r12d, esi               // stride_px
        mov r15d, edx               // vis_w

        // 1. Background rows: [0..32) HUD_BG, [32..64) HUD_ROW2, 1px top/mid/bottom dividers
        mov rdi, rbx
        mov esi, r12d
        xor edx, edx                // x=0, y=0
        mov ecx, 32 << 16
        or ecx, r15d
        mov r8d, HUD_BG
        mov r9d, r15d
        call f57.font5x7_fill_rect

        mov rdi, rbx
        mov esi, r12d
        mov edx, 32 << 16           // x=0, y=32
        mov ecx, 32 << 16
        or ecx, r15d
        mov r8d, HUD_ROW2
        mov r9d, r15d
        call f57.font5x7_fill_rect

        // Top 1px highlight (y=0), Row divider (y=31), Bottom divider (y=63)
        mov rdi, rbx
        mov esi, r12d
        xor edx, edx
        mov ecx, 1 << 16
        or ecx, r15d
        mov r8d, HUD_TOP
        mov r9d, r15d
        call f57.font5x7_fill_rect

        mov rdi, rbx
        mov esi, r12d
        mov edx, 31 << 16
        mov ecx, 1 << 16
        or ecx, r15d
        mov r8d, HUD_DIV
        mov r9d, r15d
        call f57.font5x7_fill_rect

        mov rdi, rbx
        mov esi, r12d
        mov edx, 63 << 16
        mov ecx, 1 << 16
        or ecx, r15d
        mov r8d, HUD_DIV
        mov r9d, r15d
        call f57.font5x7_fill_rect

        // 2. Accent dots (cyan + gold) at y=11..19
        mov rdi, rbx
        mov esi, r12d
        mov edx, (11 << 16) | 12
        mov ecx, (8 << 16) | 8
        mov r8d, COL_CYAN
        mov r9d, r15d
        call f57.font5x7_fill_rect

        mov rdi, rbx
        mov esi, r12d
        mov edx, (11 << 16) | 24
        mov ecx, (8 << 16) | 8
        mov r8d, COL_GOLD
        mov r9d, r15d
        call f57.font5x7_fill_rect

        // 3. Row 1 Title: "KYOGRE RDNA2 BENCH" (2x)
        mov rdi, rbx
        mov esi, r12d
        mov edx, 42
        mov ecx, 9
        lea r8, [rel s_hud_title]
        mov r9, f57.FONT5X7_SCALE_2X | COL_WHITE
        call f57.font5x7_draw_str
        lea r14d, [eax + 18]

        // Badge: OBJS:<N>
        mov eax, r15d
        sub eax, 160
        cmp r14d, eax
        jae .draw_close
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 12
        lea r8, [rel s_hud_objs]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 9
        mov r8d, [rel g_num_objects]
        mov r9, f57.FONT5X7_SCALE_2X | COL_GOLD
        call f57.font5x7_draw_u64
        lea r14d, [eax + 16]

        // Badge: MESH:<MIX|TORUS|SPHERE|CRYSTAL|CUBE>
        mov eax, r15d
        sub eax, 140
        cmp r14d, eax
        jae .draw_close
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 12
        lea r8, [rel s_hud_mesh]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov r13d, eax
        mov ecx, [rel g_mesh_mode]
        lea r8, [rel s_mesh_mix]
        cmp ecx, 1
        jne .m2
        lea r8, [rel s_mesh_torus]
        jmp .m_draw
    .m2:
        cmp ecx, 2
        jne .m3
        lea r8, [rel s_mesh_sphere]
        jmp .m_draw
    .m3:
        cmp ecx, 3
        jne .m4
        lea r8, [rel s_mesh_cryst]
        jmp .m_draw
    .m4:
        cmp ecx, 4
        jne .m_draw
        lea r8, [rel s_mesh_cube]
    .m_draw:
        mov rdi, rbx
        mov esi, r12d
        mov edx, r13d
        mov ecx, 9
        mov r9, f57.FONT5X7_SCALE_2X | COL_CYAN
        call f57.font5x7_draw_str
        lea r14d, [eax + 16]

        // Badge: ASYNC-CS ON/OFF
        mov eax, r15d
        sub eax, 140
        cmp r14d, eax
        jae .draw_close
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 12
        lea r8, [rel s_hud_cs]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov r13d, eax
        lea r8, [rel s_off]
        mov r9, f57.FONT5X7_SCALE_2X | COL_MUTED
        cmp dword [rel g_async_cs], 0
        je .cs_draw
        lea r8, [rel s_on]
        mov r9, f57.FONT5X7_SCALE_2X | COL_GREEN
    .cs_draw:
        mov rdi, rbx
        mov esi, r12d
        mov edx, r13d
        mov ecx, 9
        call f57.font5x7_draw_str
        lea r14d, [eax + 16]

        // Badge: VIEW: 1VP / 3VP (multi-region split-viewport!)
        mov eax, r15d
        sub eax, 130
        cmp r14d, eax
        jae .draw_close
        lea r8, [rel s_vp1]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        cmp dword [rel g_multi_vp], 0
        je .vp_draw
        lea r8, [rel s_vp3]
        mov r9, f57.FONT5X7_SCALE_2X | COL_PINK
    .vp_draw:
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 9
        call f57.font5x7_draw_str
        lea r14d, [eax + 14]

        // Badge: DMABUF or SHM
        mov eax, r15d
        sub eax, 100
        cmp r14d, eax
        jae .draw_close
        lea r8, [rel s_shm]
        mov r9, f57.FONT5X7_SCALE_1X | COL_ORANGE
        cmp dword [rel g_use_dmabuf], 0
        je .db_draw
        lea r8, [rel s_dmabuf]
        mov r9, f57.FONT5X7_SCALE_1X | COL_GREEN
    .db_draw:
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 12
        call f57.font5x7_draw_str

    .draw_close:
        // Consistent stdlib crimson [X] close button matching lwin.win_handle_chrome!
        mov rdi, rbx
        mov esi, r12d
        mov edx, r15d
        call f57.font5x7_draw_close_btn

        // 4. Row 2 Live Telemetry Strip (y=36, bold 2x values on wide windows >= 1000px!)
        mov r13, f57.FONT5X7_SCALE_1X
        cmp r15d, 1000
        jb .sc2_ok
        mov r13, f57.FONT5X7_SCALE_2X
    .sc2_ok:
        mov r14d, 14

        // FPS:<tenths>
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 39
        lea r8, [rel s_m_fps]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 35
        mov r8, [rel g_hud_fps_d10]
        mov r9d, COL_GREEN
        or r9, r13
        call f57.font5x7_draw_fixed1
        lea r14d, [eax + 14]

        // MTRI/S:<tenths>
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 39
        lea r8, [rel s_m_mtri]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 35
        mov r8, [rel g_hud_mtri_d10]
        mov r9d, COL_CYAN
        or r9, r13
        call f57.font5x7_draw_fixed1
        lea r14d, [eax + 14]

        // KDRAW/S:<u64>
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 39
        lea r8, [rel s_m_kdrw]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 35
        mov r8, [rel g_hud_kdraws]
        mov r9d, COL_GOLD
        or r9, r13
        call f57.font5x7_draw_u64
        lea r14d, [eax + 14]

        // GPU:<pct>%
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 39
        lea r8, [rel s_m_gpu]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 35
        mov r8, [rel g_hud_gpu_pct]
        mov r9d, COL_PINK
        or r9, r13
        call f57.font5x7_draw_u64
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 39
        lea r8, [rel s_pct]
        mov r9, f57.FONT5X7_SCALE_1X | COL_PINK
        call f57.font5x7_draw_str
        lea r14d, [eax + 14]

        // CPU:<ns>NS/D
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 39
        lea r8, [rel s_m_cpu]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 35
        mov r8, [rel g_hud_ns_draw]
        mov r9d, COL_ORANGE
        or r9, r13
        call f57.font5x7_draw_u64
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 39
        lea r8, [rel s_nsd]
        mov r9, f57.FONT5X7_SCALE_1X | COL_ORANGE
        call f57.font5x7_draw_str
        lea r14d, [eax + 14]

        // VRAM:<tenths>GB/S
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 39
        lea r8, [rel s_m_vram]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 35
        mov r8, [rel g_vram_bw_d10]
        mov r9d, COL_CYAN
        or r9, r13
        call f57.font5x7_draw_fixed1
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 39
        lea r8, [rel s_gbs]
        mov r9, f57.FONT5X7_SCALE_1X | COL_CYAN
        call f57.font5x7_draw_str

        // 5. Key hint micro-strip on Row 2 bottom (y=53, 1x subtle text)
        mov rdi, rbx
        mov esi, r12d
        mov edx, 14
        mov ecx, 53
        lea r8, [rel s_hints]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
    end
    ret

// ============================================================================
// Live GDDR6 VRAM Streaming Bandwidth Probe (16 passes x 32 MiB R+W = 512 MiB)
// ============================================================================
// measure_vram_bw() -> rax = tenths of GB/s (e.g. 2568 = 256.8 GB/s)
align 16
measure_vram_bw:
    frame save rbx, r12, locals(seq: u64), align 16
        lea rdi, [rel g_pm4]
        mov rsi, [rel g_bw_ib_buf + gt.GpuBuffer.cpu_va]
        mov edx, 4096
        call apm4.amd_pm4_init
        test rax, rax
        jz .zero

        // 4-pass warmup to wake GPU memory clocks before timing
        xor ebx, ebx
    .warm_lp:
        lea rdi, [rel g_cs_desc]
        mov esi, acs.AmdCsDispatchDesc.SIZE
        call mem.zero
        mov rax, [rel g_bw_cs_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_cs_desc + acs.AmdCsDispatchDesc.shader_gpu_va], rax
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.vgprs], bw_cs_bin.FULLREGS
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.lds_blocks], 0
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_x], 64
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_y], 1
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_z], 1
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_x], VRAM_BW_GROUPS
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_y], 1
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_z], 1
        mov rax, [rel g_vram_a + gt.GpuSlab.gpu_va]
        mov rcx, [rel g_vram_b + gt.GpuSlab.gpu_va]
        mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 0], rax
        mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 8], rcx
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.uniforms + 0], 0x5a5a5a5a
        lea rdi, [rel g_pm4]
        lea rsi, [rel g_cs_desc]
        call acs.amd_cs_emit_dispatch
        test rax, rax
        jz .zero
        lea rdi, [rel g_pm4]
        call acs.amd_cs_emit_barrier
        test rax, rax
        jz .zero
        add ebx, 1
        cmp ebx, 4
        jb .warm_lp

        // Timestamp t0 (offset +48 in g_ts_buf; slots 0..2 use offsets 0..47)
        lea rdi, [rel g_pm4]
        mov rsi, [rel g_ts_buf + gt.GpuBuffer.gpu_va]
        add rsi, 48
        call agfx.amd_gfx_emit_timestamp

        // 16 passes of 32 MiB R + 32 MiB W (1.0 GiB total!)
        xor ebx, ebx
    .p_lp:
        lea rdi, [rel g_cs_desc]
        mov esi, acs.AmdCsDispatchDesc.SIZE
        call mem.zero
        mov rax, [rel g_bw_cs_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_cs_desc + acs.AmdCsDispatchDesc.shader_gpu_va], rax
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.vgprs], bw_cs_bin.FULLREGS
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.lds_blocks], 0
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_x], 64
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_y], 1
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_z], 1
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_x], VRAM_BW_GROUPS
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_y], 1
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_z], 1
        mov rax, [rel g_vram_a + gt.GpuSlab.gpu_va]
        mov rcx, [rel g_vram_b + gt.GpuSlab.gpu_va]
        test ebx, 1
        jz .dir_ab
        mov rdx, rax
        mov rax, rcx
        mov rcx, rdx
    .dir_ab:
        mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 0], rax
        mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 8], rcx
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.uniforms + 0], 0x5a5a5a5a
        lea rdi, [rel g_pm4]
        lea rsi, [rel g_cs_desc]
        call acs.amd_cs_emit_dispatch
        test rax, rax
        jz .zero
        add ebx, 1
        cmp ebx, VRAM_BW_PASSES
        jb .p_lp

        // Barrier + Timestamp t1 (offset +56)
        lea rdi, [rel g_pm4]
        call acs.amd_cs_emit_barrier
        lea rdi, [rel g_pm4]
        mov rsi, [rel g_ts_buf + gt.GpuBuffer.gpu_va]
        add rsi, 56
        call agfx.amd_gfx_emit_timestamp
        lea rdi, [rel g_pm4]
        mov esi, 8
        call apm4.amd_pm4_emit_pad_align
        lea rdi, [rel g_pm4]
        call apm4.amd_pm4_len_bytes
        mov ebx, eax

        // Submit on AMDGPU_HW_IP_COMPUTE & wait
        lea rdi, [rel g_dev]
        mov esi, drm.AMDGPU_HW_IP_COMPUTE
        xor edx, edx
        mov rcx, [rel g_bw_ib_buf + gt.GpuBuffer.gpu_va]
        mov r8d, ebx
        lea r9, [rsp + frame.seq]
        call amdgpu.amdgpu_submit_ib
        test rax, rax
        jnz .zero
        lea rdi, [rel g_dev]
        mov esi, drm.AMDGPU_HW_IP_COMPUTE
        xor edx, edx
        mov rcx, [rsp + frame.seq]
        mov r8, drm.AMDGPU_TIMEOUT_INFINITE
        call amdgpu.amdgpu_wait_cs

        // Compute tenths of GB/s = (VRAM_BW_TOTAL * ts_khz / 100000) / dt_ticks
        mov rcx, [rel g_ts_buf + gt.GpuBuffer.cpu_va]
        mov rax, [rcx + 56]
        sub rax, [rcx + 48]
        cmp rax, 1
        jbe .zero
        mov r12, rax                // dt_ticks
        mov eax, VRAM_BW_TOTAL
        mov ecx, [rel g_ts_khz]
        mul rcx
        mov ecx, 100000
        xor edx, edx
        div rcx
        xor edx, edx
        div r12
        jmp .done
    .zero:
        xor eax, eax
    .done:
    end
    ret

// ============================================================================
// Multi-Mesh & Multi-Region Fast-Path PM4 IB Recording (with GPU Timestamps!)
// ============================================================================
// record_slot_ib(edi=slot, esi=gpu_w, edx=gpu_h, ecx=num_objects) -> rax=ib_bytes (0 on fail)
// Uses AMD_GFX_DRAW_STATE_ONLY + amd_gfx_emit_viewport() so:
//   - Single mode: exact visible-window hardware viewport (0, 0, cur_w, gpu_h)
//   - Multi-region mode (g_multi_vp != 0): 3 independent live camera viewports in ONE pass:
//       Region 0 (left 70%):         Main interactive orbiting galaxy (N objects)
//       Region 1 (top-right 30%):    Top-down orbital radar (up to 512 objects)
//       Region 2 (bottom-right 30%): Hero macro close-up (up to 64 objects)
align 16
record_slot_ib:
    frame save rbx, r12, r13, r14, r15, locals(slot: u32, num_obj: u32, mesh_mode: u32, region_idx: u32, vs_base: u64, mats_base: u64, ts_base: u64, tot_tris: u64, vp: agfx.AmdGfxViewport), align 16
        mov [rsp + frame.slot], edi
        mov r14d, esi               // gpu_w
        mov r15d, edx               // gpu_h
        mov [rsp + frame.num_obj], ecx
        mov eax, [rel g_mesh_mode]
        mov [rsp + frame.mesh_mode], eax
        mov qword [rsp + frame.tot_tris], 0

        // Init PM4 stream for slot (cap in dwords = IB_BYTES / 4)
        imul eax, edi, gt.GpuBuffer.SIZE
        lea rcx, [rel g_ib_buf]
        mov rsi, [rcx + rax + gt.GpuBuffer.cpu_va]
        lea rdi, [rel g_pm4]
        mov edx, IB_BYTES >> 2
        call apm4.amd_pm4_init
        test rax, rax
        jz .fail

        // Per-slot VS uniform base & timestamp base (slot 0: +0/+8, slot 1: +16/+24, slot 2: +32/+40)
        mov eax, [rsp + frame.slot]
        imul ecx, eax, gt.GpuBuffer.SIZE
        lea rdx, [rel g_vs_unif_buf]
        mov rdx, [rdx + rcx + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.vs_base], rdx
        mov rdx, [rel g_fs_mats_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.mats_base], rdx
        shl eax, 4
        add rax, [rel g_ts_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.ts_base], rax

        // Record start GPU timestamp
        lea rdi, [rel g_pm4]
        mov rsi, rax
        call agfx.amd_gfx_emit_timestamp
        test rax, rax
        jz .fail

        // Bind full GFX10.3 pipeline + GPU CP-DMA color & Z32 depth clears (STATE_ONLY: no draw yet!)
        lea rdi, [rel g_desc]
        mov esi, agfx.AmdGfxDrawDesc.SIZE
        call mem.zero

        mov eax, [rsp + frame.slot]
        imul eax, eax, gt.GpuSlab.SIZE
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
        mov rax, [rsp + frame.vs_base]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.vs_unif_gpu_va], rax
        mov rax, [rel g_fs_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_gpu_va], rax
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.fs_vgprs], fs_bin.FULLREGS
        mov rax, [rsp + frame.mats_base]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_unif_gpu_va], rax
        mov rax, [rel g_tex_tbl_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_tex_table_gpu_va], rax
        mov rax, [rel g_vb_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.vb_gpu_va], rax
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vb_stride], 32
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.color_swap], 1
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.idx_type], agfx.AMD_GFX_IDX_U32
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.draw_flags], agfx.AMD_GFX_DRAW_CLEAR_COLOR | agfx.AMD_GFX_DRAW_CLEAR_DEPTH | agfx.AMD_GFX_DRAW_STATE_ONLY
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.clear_color], BG_XRGB
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.clear_depth], Z_CLEAR

        lea rdi, [rel g_pm4]
        lea rsi, [rel g_desc]
        call agfx.amd_gfx_emit_draw
        test rax, rax
        jz .fail

        // Loop over active draw regions: 1 region (full visible window) OR 3 regions (split-screen!)
        mov dword [rsp + frame.region_idx], 0
    .reg_lp:
        mov eax, [rsp + frame.region_idx]
        test eax, eax
        jnz .reg_sub1
        // Region 0: Full window (if !g_multi_vp) or Left 70% main pane (if g_multi_vp)
        mov dword [rsp + frame.vp + agfx.AmdGfxViewport.x], 0
        mov dword [rsp + frame.vp + agfx.AmdGfxViewport.y], 0
        mov ecx, [rel g_main_vp_w]
        mov [rsp + frame.vp + agfx.AmdGfxViewport.w], ecx
        mov [rsp + frame.vp + agfx.AmdGfxViewport.h], r15d
        mov rbx, [rsp + frame.vs_base]
        mov r13d, [rsp + frame.num_obj]
        jmp .reg_emit_vp

    .reg_sub1:
        cmp eax, 1
        jne .reg_sub2
        // Region 1: Top-Right 30% x 50% (Top-Down Orbital Radar)
        mov ecx, [rel g_sub_vp_x]
        mov [rsp + frame.vp + agfx.AmdGfxViewport.x], ecx
        mov dword [rsp + frame.vp + agfx.AmdGfxViewport.y], 0
        mov ecx, [rel g_sub_vp_w]
        mov [rsp + frame.vp + agfx.AmdGfxViewport.w], ecx
        mov ecx, [rel g_sub_vp_h]
        mov [rsp + frame.vp + agfx.AmdGfxViewport.h], ecx
        mov rbx, [rsp + frame.vs_base]
        add rbx, MAX_OBJECTS * 64
        mov r13d, [rsp + frame.num_obj]
        cmp r13d, SUB_RADAR_MAX
        jbe .reg_emit_vp
        mov r13d, SUB_RADAR_MAX
        jmp .reg_emit_vp

    .reg_sub2:
        // Region 2: Bottom-Right 30% x 50% (Hero Macro Close-Up)
        mov ecx, [rel g_sub_vp_x]
        mov [rsp + frame.vp + agfx.AmdGfxViewport.x], ecx
        mov ecx, [rel g_sub_vp_y2]
        mov [rsp + frame.vp + agfx.AmdGfxViewport.y], ecx
        mov ecx, [rel g_sub_vp_w]
        mov [rsp + frame.vp + agfx.AmdGfxViewport.w], ecx
        mov ecx, [rel g_sub_vp_h2]
        mov [rsp + frame.vp + agfx.AmdGfxViewport.h], ecx
        mov rbx, [rsp + frame.vs_base]
        add rbx, (MAX_OBJECTS + SUB_RADAR_MAX) * 64
        mov r13d, [rsp + frame.num_obj]
        cmp r13d, SUB_HERO_MAX
        jbe .reg_emit_vp
        mov r13d, SUB_HERO_MAX

    .reg_emit_vp:
        lea rdi, [rel g_pm4]
        lea rsi, [rsp + frame.vp]
        call agfx.amd_gfx_emit_viewport
        test rax, rax
        jz .fail

        // Emit all objects 0 .. r13d-1 inside this hardware viewport & scissor!
        xor r12d, r12d
    .drw_lp:
        cmp r12d, r13d
        jae .reg_next

        test r12d, r12d
        jnz .chk_obj1
        xor eax, eax                // obj 0 = Mesh 0 (Hero Torus)
        xor edx, edx                // Mat 0 = Burnished Gold
        jmp .emit_one
    .chk_obj1:
        cmp r12d, 1
        jne .sel_sat
        mov eax, 3                  // obj 1 = Mesh 3 (Hero Crystal)
        mov edx, 1                  // Mat 1 = Cyan Titanium
        jmp .emit_one
    .sel_sat:
        mov eax, [rsp + frame.mesh_mode]
        test eax, eax
        jnz .mode_fixed
        mov eax, r12d
        and eax, 3
        add eax, 1
    .mode_fixed:
        mov edx, r12d
        and edx, 7
    .emit_one:
        mov r10d, edx
        lea r9, [rel g_mesh_icnt]
        mov ecx, [r9 + rax * 4]
        lea r9, [rel g_mesh_ibva]
        mov r8, [r9 + rax * 8]

        mov eax, ecx
        xor edx, edx
        mov r9d, 3
        div r9d
        add [rsp + frame.tot_tris], rax

        mov edx, r10d
        shl edx, 6
        add rdx, [rsp + frame.mats_base]
        lea rdi, [rel g_pm4]
        mov rsi, rbx
        call agfx.amd_gfx_emit_draw_fast
        test rax, rax
        jz .fail

        add rbx, 64
        add r12d, 1
        jmp .drw_lp

    .reg_next:
        cmp dword [rel g_multi_vp], 0
        je .end_pass
        add dword [rsp + frame.region_idx], 1
        cmp dword [rsp + frame.region_idx], 3
        jb .reg_lp

    .end_pass:
        // Flush CB/DB caches ONCE at end of frame AND write EOP GPU timestamp (ts_base + 8)!
        lea rdi, [rel g_pm4]
        mov rsi, [rsp + frame.ts_base]
        add rsi, 8
        call agfx.amd_gfx_emit_end_pass
        test rax, rax
        jz .fail

        lea rdi, [rel g_pm4]
        mov esi, 8
        call apm4.amd_pm4_emit_pad_align
        test rax, rax
        jz .fail

        mov rax, [rsp + frame.tot_tris]
        mov [rel g_frame_tris], rax
        lea rdi, [rel g_pm4]
        call apm4.amd_pm4_len_bytes
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// rebuild_all_slots(edi=win_w, esi=win_h, edx=gpu_w, ecx=gpu_h, r8d=recreate_wl_bufs) -> rax=1 ok / 0 fail
// Drains in-flight work, recreates DMA-BUF wl_buffers ONLY on init/resize (r8d != 0),
// refreshes HUD across all 3 slots, and records all 3 slot IBs while measuring ns/draw!
align 16
rebuild_all_slots:
    frame save rbx, r12, r13, r14, r15, locals(t0: u64, rebuf: u32, pad0: u32), align 16
        mov r12d, edi               // win_w
        mov r13d, esi               // win_h
        mov r14d, edx               // gpu_w
        mov r15d, ecx               // gpu_h = win_h - CHROME_H
        mov [rsp + frame.rebuf], r8d

        // Drain any in-flight GFX + Async Compute work across all 3 slots
        xor ebx, ebx
    .drain_lp:
        lea r10, [rel g_in_flight]
        cmp dword [r10 + rbx * 4], 0
        je .drain_cs
        lea rdi, [rel g_dev]
        xor esi, esi
        xor edx, edx
        lea r10, [rel g_seq]
        mov rcx, [r10 + rbx * 8]
        mov r8, drm.AMDGPU_TIMEOUT_INFINITE
        call amdgpu.amdgpu_wait_cs
        lea r10, [rel g_in_flight]
        mov dword [r10 + rbx * 4], 0
    .drain_cs:
        lea r10, [rel g_cs_in_flight]
        cmp dword [r10 + rbx * 4], 0
        je .drain_nx
        lea rdi, [rel g_dev]
        mov esi, drm.AMDGPU_HW_IP_COMPUTE
        xor edx, edx
        lea r10, [rel g_cs_seq]
        mov rcx, [r10 + rbx * 8]
        mov r8, drm.AMDGPU_TIMEOUT_INFINITE
        call amdgpu.amdgpu_wait_cs
        lea r10, [rel g_cs_in_flight]
        mov dword [r10 + rbx * 4], 0
    .drain_nx:
        add ebx, 1
        cmp ebx, 3
        jb .drain_lp

        // Compute viewport region geometry (Single full-window OR 3-region split-screen!)
        //   Single: main_vp_w = win_w
        //   Multi:  main_vp_w = win_w * 7 / 10; sub_vp_x = main_vp_w + 2; sub_vp_w = win_w - sub_vp_x
        //           sub_vp_h = (gpu_h - 2) / 2; sub_vp_y2 = sub_vp_h + 2; sub_vp_h2 = gpu_h - sub_vp_y2
        mov eax, r12d
        cmp dword [rel g_multi_vp], 0
        je .vp_single
        imul eax, eax, 7
        xor edx, edx
        mov ecx, 10
        div ecx
        mov [rel g_main_vp_w], eax
        lea ecx, [eax + 2]
        mov [rel g_sub_vp_x], ecx
        mov edx, r12d
        sub edx, ecx
        mov [rel g_sub_vp_w], edx
        mov ecx, r15d
        sub ecx, 2
        shr ecx, 1
        mov [rel g_sub_vp_h], ecx
        lea edx, [ecx + 2]
        mov [rel g_sub_vp_y2], edx
        mov eax, r15d
        sub eax, edx
        mov [rel g_sub_vp_h2], eax
        jmp .vp_aspect
    .vp_single:
        mov [rel g_main_vp_w], eax
        mov dword [rel g_sub_vp_x], 0
        mov dword [rel g_sub_vp_w], 0
        mov dword [rel g_sub_vp_h], 0
        mov dword [rel g_sub_vp_y2], 0
        mov dword [rel g_sub_vp_h2], 0

    .vp_aspect:
        // True isotropic viewport scaling for Main Viewport (scales cleanly for wide AND tall windows!)
        mov eax, [rel g_main_vp_w]
        cvtsi2ss xmm4, eax          // main_w
        cvtsi2ss xmm5, r15d         // main_h (gpu_h)
        cmp eax, r15d
        jb .main_tall
        movss xmm0, xmm5
        divss xmm0, xmm4
        mulss xmm0, [rel f_fov_y]   // fx = fov * (h/w)
        movss xmm1, [rel f_fov_y]   // fy = fov
        jmp .main_set
    .main_tall:
        movss xmm0, [rel f_fov_y]   // fx = fov
        movss xmm1, xmm4
        divss xmm1, xmm5
        mulss xmm1, [rel f_fov_y]   // fy = fov * (w/h)
    .main_set:
        movss [rel g_fx], xmm0
        movss [rel g_fy], xmm1

        // Also compute isotropic (sub_fx, sub_fy) for sub-viewports when g_multi_vp != 0
        cmp dword [rel g_multi_vp], 0
        je .upd_mats
        mov eax, [rel g_sub_vp_w]
        mov ecx, [rel g_sub_vp_h]
        cvtsi2ss xmm4, eax
        cvtsi2ss xmm5, ecx
        cmp eax, ecx
        jb .sub_tall
        movss xmm2, xmm5
        divss xmm2, xmm4
        mulss xmm2, [rel f_fov_y]
        movss xmm3, [rel f_fov_y]
        jmp .sub_set
    .sub_tall:
        movss xmm2, [rel f_fov_y]
        movss xmm3, xmm4
        divss xmm3, xmm5
        mulss xmm3, [rel f_fov_y]
    .sub_set:
        movss [rel g_sub_fx], xmm2
        movss [rel g_sub_fy], xmm3

    .upd_mats:
        movss xmm2, [rel f_one]
        divss xmm2, xmm0
        movss xmm3, [rel f_one]
        divss xmm3, xmm1
        movss xmm0, xmm2
        movss xmm1, xmm3
        call update_material_palettes

        // Byte offset of row CHROME_H (= 64 * gpu_w * 4 = gpu_w << 8, guaranteed 256B-aligned!)
        mov eax, r14d
        shl eax, 8
        mov [rel g_cb_yoff], eax

        xor ebx, ebx
    .slot_lp:
        // Draw HUD bar into slot's DMA-BUF BO rows [0..64)
        imul eax, ebx, gt.GpuSlab.SIZE
        lea rdi, [rel g_fb_slab]
        mov rdi, [rdi + rax + gt.GpuSlab.cpu_va]
        mov esi, r14d
        mov edx, r12d
        call draw_hud_bar
        sfence

        // Recreate zero-copy Wayland DMA-BUF wl_buffer ONLY on init/resize (rebuf != 0)!
        cmp dword [rel g_use_dmabuf], 0
        je .rec_ib
        cmp dword [rsp + frame.rebuf], 0
        je .rec_ib
        lea r10, [rel g_wl_buf_id]
        mov esi, [r10 + rbx * 4]
        test esi, esi
        jz .mk_wl_buf
        lea rdi, [rel g_win]
        call lwin.win_destroy_buffer
        lea r10, [rel g_wl_buf_id]
        mov dword [r10 + rbx * 4], 0
    .mk_wl_buf:
        lea rdi, [rel g_win]
        lea r10, [rel g_dmabuf_fd]
        mov esi, [r10 + rbx * 4]
        mov edx, r12d
        mov ecx, r13d
        mov r8d, r14d
        shl r8d, 2
        mov r9d, drm.DRM_FORMAT_XRGB8888
        call lwin.win_create_dmabuf_buffer
        test eax, eax
        jz .fail
        lea r10, [rel g_wl_buf_id]
        mov [r10 + rbx * 4], eax

    .rec_ib:
        call now_mono_ns
        mov [rsp + frame.t0], rax

        mov edi, ebx
        mov esi, r14d
        mov edx, r15d
        mov ecx, [rel g_num_objects]
        call record_slot_ib
        test eax, eax
        jz .fail
        lea r10, [rel g_ib_bytes]
        mov [r10 + rbx * 4], eax

        call now_mono_ns
        sub rax, [rsp + frame.t0]
        mov ecx, [rel g_num_objects]
        xor edx, edx
        div rcx
        mov [rel g_hud_ns_draw], rax

        add ebx, 1
        cmp ebx, 3
        jb .slot_lp

        mov dword [rel g_hud_dirty], 0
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

    // Defaults
    mov dword [rel g_win_mode], lwin.LINUX_WIN_AUTO
    mov qword [rel g_dev_path], 0
    mov dword [rel g_max_frames], 0
    mov dword [rel g_num_objects], 512
    mov dword [rel g_mesh_mode], 0              // 0 = MIX GALAXY
    mov dword [rel g_async_cs], 0
    mov dword [rel g_dmabuf_fd + 0], -1
    mov dword [rel g_dmabuf_fd + 4], -1
    mov dword [rel g_dmabuf_fd + 8], -1

    // Parse CLI flags
    mov ecx, 1
.arg_lp:
    cmp rcx, r8
    jge .args_done
    mov r9, [rsp + 8 + rcx * 8]
    cmp dword [r9], 0x61772d2d                  // "--wa"
    jne .chk_x11
    mov dword [rel g_win_mode], lwin.LINUX_WIN_WAYLAND
    jmp .arg_nx
.chk_x11:
    cmp dword [r9], 0x31782d2d                  // "--x1"
    jne .chk_dev
    mov dword [rel g_win_mode], lwin.LINUX_WIN_X11
    jmp .arg_nx
.chk_dev:
    cmp dword [r9], 0x65642d2d                  // "--de"
    jne .chk_obj
    add ecx, 1
    cmp rcx, r8
    jge .args_done
    mov r9, [rsp + 8 + rcx * 8]
    mov [rel g_dev_path], r9
    jmp .arg_nx
.chk_obj:
    cmp dword [r9], 0x626f2d2d                  // "--ob"
    jne .chk_frm
    add ecx, 1
    cmp rcx, r8
    jge .args_done
    mov rdi, [rsp + 8 + rcx * 8]
    push rcx
    push r8
    call parse_u32
    pop r8
    pop rcx
    cmp eax, 2
    jae .obj_lo_ok
    mov eax, 2
.obj_lo_ok:
    cmp eax, MAX_OBJECTS
    jbe .obj_hi_ok
    mov eax, MAX_OBJECTS
.obj_hi_ok:
    mov [rel g_num_objects], eax
    jmp .arg_nx
.chk_frm:
    cmp dword [r9], 0x72662d2d                  // "--fr"
    jne .chk_cs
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
    jmp .arg_nx
.chk_cs:
    cmp dword [r9], 0x6f632d2d                  // "--co"
    jne .chk_mul
    mov dword [rel g_async_cs], 1
    jmp .arg_nx
.chk_mul:
    cmp dword [r9], 0x756d2d2d                  // "--mu" (--multi split-viewport!)
    jne .arg_nx
    mov dword [rel g_multi_vp], 1
.arg_nx:
    add ecx, 1
    jmp .arg_lp
.args_done:

    call init_trig_lut

    // 1. Open Wayland or X11 window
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

    lea rdi, [rel g_win]
    call lwin.win_has_dmabuf
    mov [rel g_use_dmabuf], eax

    // 2. Open AMD RDNA 2 GPU & query hardware timestamp clock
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
    jnz .fail_gpu
    mov eax, [rel g_dev + amdgpu.AmdgpuDevice.gpu_freq_khz]
    test eax, eax
    jnz .ts_ok
    mov eax, 100000
.ts_ok:
    mov [rel g_ts_khz], eax

    // 3. Allocate 24 MiB private GPU slab + 2x exportable DMA-BUF framebuffers + 2x 16 MiB VRAM BW BOs
    lea rdi, [rel g_dev]
    mov esi, SLAB_BYTES
    mov edx, gt.GPU_MEM_HOST_VISIBLE
    lea rcx, [rel g_slab]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail_gpu

    xor ebx, ebx
.fb_alloc_lp:
    lea rdi, [rel g_dev]
    mov esi, MAX_FB_B
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_EXPORTABLE
    imul eax, ebx, gt.GpuSlab.SIZE
    lea rcx, [rel g_fb_slab]
    add rcx, rax
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail_gpu
    cmp dword [rel g_use_dmabuf], 0
    je .fb_alloc_nx
    lea rdi, [rel g_dev]
    imul eax, ebx, gt.GpuSlab.SIZE
    lea rsi, [rel g_fb_slab]
    add rsi, rax
    call amdgpu.amdgpu_bo_export_dmabuf
    test rax, rax
    js .no_dmabuf
    lea r10, [rel g_dmabuf_fd]
    mov [r10 + rbx * 4], eax
    jmp .fb_alloc_nx
.no_dmabuf:
    mov dword [rel g_use_dmabuf], 0
.fb_alloc_nx:
    add ebx, 1
    cmp ebx, 3
    jb .fb_alloc_lp

    // 2x 16 MiB Device-Local VRAM BOs for live GDDR6 bandwidth measurement
    lea rdi, [rel g_dev]
    mov esi, VRAM_BW_B
    mov edx, gt.GPU_MEM_DEVICE_LOCAL
    lea rcx, [rel g_vram_a]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail_gpu
    lea rdi, [rel g_dev]
    mov esi, VRAM_BW_B
    mov edx, gt.GPU_MEM_DEVICE_LOCAL
    lea rcx, [rel g_vram_b]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail_gpu

    // 4. Carve sub-buffers out of g_slab
    lea rdi, [rel g_arena]
    lea rsi, [rel g_slab]
    call gmem.gpu_arena_init

    lea rdi, [rel g_arena]
    mov esi, MAX_FB_B
    mov edx, 65536
    xor ecx, ecx
    lea r8, [rel g_zb_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 65536
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_vb_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 65536
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_idx_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, TEX_BYTES
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_tex_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_tex_tbl_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 512
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_fs_mats_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 4096
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_vs_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 4096
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_fs_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 4096
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_alu_cs_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 4096
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_bw_cs_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 4096
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_cs_ib_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 16384
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_bw_ib_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, CS_GROUPS * 64 * 4
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_cs_out_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_ts_buf]
    call gmem.gpu_arena_alloc

    // Per-slot GFX IB (256 KiB each) + Per-slot VS MVP array (4096 x 64B = 256 KiB each)
    xor ebx, ebx
.slot_carve:
    imul eax, ebx, gt.GpuBuffer.SIZE
    lea rdi, [rel g_arena]
    mov esi, IB_BYTES
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_ib_buf]
    add r8, rax
    call gmem.gpu_arena_alloc

    imul eax, ebx, gt.GpuBuffer.SIZE
    lea rdi, [rel g_arena]
    mov esi, SLOT_MVP_BYTES
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_vs_unif_buf]
    add r8, rax
    call gmem.gpu_arena_alloc

    add ebx, 1
    cmp ebx, 3
    jb .slot_carve

    // 5. Upload RDNA 2 Shaders (VS, FS, ALU Compute, BW Compute)
    mov rdi, [rel g_vs_buf + gt.GpuBuffer.cpu_va]
    lea rsi, [rel vs_bin]
    mov edx, vs_bin.SIZE
    call mem.copy

    mov rdi, [rel g_fs_buf + gt.GpuBuffer.cpu_va]
    lea rsi, [rel fs_bin]
    mov edx, fs_bin.SIZE
    call mem.copy

    mov rdi, [rel g_alu_cs_buf + gt.GpuBuffer.cpu_va]
    lea rsi, [rel alu_cs_bin]
    mov edx, alu_cs_bin.SIZE
    call mem.copy

    mov rdi, [rel g_bw_cs_buf + gt.GpuBuffer.cpu_va]
    lea rsi, [rel bw_cs_bin]
    mov edx, bw_cs_bin.SIZE
    call mem.copy

    // 6. Generate 5 Real 3D Procedural Meshes into ONE shared VBO + IBO via std/gfx/mesh.asm!
    //   Mesh 0: Hero Torus (32x18, R=0.82, r=0.27)
    //   Mesh 1: Orbit Torus (18x10, R=0.68, r=0.25)
    //   Mesh 2: Smooth UV Sphere (16x10, r=0.72)
    //   Mesh 3: Faceted Crystal (6 sides, r=0.58, hh=1.08)
    //   Mesh 4: PBR Cube (h=0.58)
    mov r12, [rel g_vb_buf + gt.GpuBuffer.cpu_va]   // vb cpu cursor
    mov r13, [rel g_idx_buf + gt.GpuBuffer.cpu_va]  // ib cpu cursor
    mov r14, [rel g_idx_buf + gt.GpuBuffer.gpu_va]  // ib gpu cursor
    xor r15d, r15d                                  // base_vert

    // Mesh 0: Hero Torus
    mov [rel g_mesh_ibva + 0], r14
    mov rdi, r12
    mov rsi, r13
    mov edx, r15d
    mov ecx, 32
    mov r8d, 18
    movss xmm0, [rel f_ht_R]
    movss xmm1, [rel f_ht_r]
    call mesh.mesh_gen_torus_pnuv
    mov [rel g_mesh_icnt + 0], edx
    add r15d, eax
    shl rax, 5
    add r12, rax
    shl rdx, 2
    add r13, rdx
    add r14, rdx

    // Mesh 1: Orbit Torus
    mov [rel g_mesh_ibva + 8], r14
    mov rdi, r12
    mov rsi, r13
    mov edx, r15d
    mov ecx, 18
    mov r8d, 10
    movss xmm0, [rel f_ot_R]
    movss xmm1, [rel f_ot_r]
    call mesh.mesh_gen_torus_pnuv
    mov [rel g_mesh_icnt + 4], edx
    add r15d, eax
    shl rax, 5
    add r12, rax
    shl rdx, 2
    add r13, rdx
    add r14, rdx

    // Mesh 2: Smooth UV Sphere
    mov [rel g_mesh_ibva + 16], r14
    mov rdi, r12
    mov rsi, r13
    mov edx, r15d
    mov ecx, 16
    mov r8d, 10
    movss xmm0, [rel f_sph_r]
    call mesh.mesh_gen_sphere_pnuv
    mov [rel g_mesh_icnt + 8], edx
    add r15d, eax
    shl rax, 5
    add r12, rax
    shl rdx, 2
    add r13, rdx
    add r14, rdx

    // Mesh 3: Faceted Crystal
    mov [rel g_mesh_ibva + 24], r14
    mov rdi, r12
    mov rsi, r13
    mov edx, r15d
    mov ecx, 6
    movss xmm0, [rel f_cry_r]
    movss xmm1, [rel f_cry_hh]
    call mesh.mesh_gen_crystal_pnuv
    mov [rel g_mesh_icnt + 12], edx
    add r15d, eax
    shl rax, 5
    add r12, rax
    shl rdx, 2
    add r13, rdx
    add r14, rdx

    // Mesh 4: PBR Cube
    mov [rel g_mesh_ibva + 32], r14
    mov rdi, r12
    mov rsi, r13
    mov edx, r15d
    movss xmm0, [rel f_cube_h]
    call mesh.mesh_gen_cube_pnuv
    mov [rel g_mesh_icnt + 16], edx

    // 7. Generate Procedural Brushed Metallic Albedo Texture + T#/S# Descriptor
    mov rdi, [rel g_tex_buf + gt.GpuBuffer.cpu_va]
    call gen_brushed_metal_tex

    mov rdi, [rel g_tex_tbl_buf + gt.GpuBuffer.cpu_va]
    mov rsi, [rel g_tex_buf + gt.GpuBuffer.gpu_va]
    mov edx, TEX_W
    mov ecx, TEX_H
    mov r8d, agfx.AMD_TEX_FILTER_BILINEAR
    mov r9d, agfx.AMD_TEX_CLAMP_REPEAT
    call agfx.amd_gfx_write_tex_desc

    // 8. Pre-record Reusable Live Async Compute IB (AMDGPU_HW_IP_COMPUTE Wave32 ALU/SFU)
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_cs_ib_buf + gt.GpuBuffer.cpu_va]
    mov edx, 4096
    call apm4.amd_pm4_init
    lea rdi, [rel g_cs_desc]
    mov esi, acs.AmdCsDispatchDesc.SIZE
    call mem.zero
    mov rax, [rel g_alu_cs_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_cs_desc + acs.AmdCsDispatchDesc.shader_gpu_va], rax
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.vgprs], alu_cs_bin.FULLREGS
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.lds_blocks], 0
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_x], 64
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_y], 1
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_z], 1
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_x], CS_GROUPS
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_y], 1
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_z], 1
    mov rax, [rel g_cs_out_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 0], rax
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.uniforms + 0], CS_ITERS
    lea rdi, [rel g_pm4]
    lea rsi, [rel g_cs_desc]
    call acs.amd_cs_emit_dispatch
    lea rdi, [rel g_pm4]
    call acs.amd_cs_emit_barrier
    lea rdi, [rel g_pm4]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    lea rdi, [rel g_pm4]
    call apm4.amd_pm4_len_bytes
    mov [rel g_cs_ib_bytes], eax
    sfence

    // 9. Quick Startup GDDR6 VRAM Bandwidth Probe (~2-14 ms)
    call measure_vram_bw
    mov [rel g_vram_bw_d10], rax

    // 10. Initialize Camera, Window Dimensions & Slot IBs
    mov eax, [rel g_win + lwin.LinuxWindow.width]
    mov ecx, [rel g_win + lwin.LinuxWindow.height]
    cmp eax, 320
    jae .w_ok
    mov eax, 320
.w_ok:
    cmp eax, MAX_W
    jbe .w_hi
    mov eax, MAX_W
.w_hi:
    cmp ecx, 200
    jae .h_ok
    mov ecx, 200
.h_ok:
    cmp ecx, MAX_H
    jbe .h_hi
    mov ecx, MAX_H
.h_hi:
    mov [rel g_cur_w], eax
    mov [rel g_cur_h], ecx
    add eax, 63
    and eax, -64
    mov [rel g_gpu_w], eax
    mov edx, ecx
    sub edx, CHROME_H
    mov [rel g_gpu_h], edx

    mov dword [rel g_yaw], 0
    mov eax, [rel f_init_pitch]
    mov [rel g_pitch], eax
    mov eax, [rel f_init_dist]
    mov [rel g_cam_dist], eax
    mov dword [rel g_sim_t], 0
    mov dword [rel g_paused], 0
    mov dword [rel g_frame_cnt], 0
    mov dword [rel g_slot], 0
    mov dword [rel g_disp_slot], 2              // slot 2 starts as compositor front slot; GPU renders slots 0 & 1!
    mov dword [rel g_in_flight + 0], 0
    mov dword [rel g_in_flight + 4], 0
    mov dword [rel g_in_flight + 8], 0
    mov dword [rel g_cs_in_flight + 0], 0
    mov dword [rel g_cs_in_flight + 4], 0
    mov dword [rel g_cs_in_flight + 8], 0

    mov edi, [rel g_cur_w]
    mov esi, [rel g_cur_h]
    mov edx, [rel g_gpu_w]
    mov ecx, [rel g_gpu_h]
    mov r8d, 1                                  // create DMA-BUF wl_buffers on startup
    call rebuild_all_slots
    test rax, rax
    jz .fail_gpu

    call now_mono_ns
    mov [rel g_last_ns], rax
    mov [rel g_stat_t0], rax
    mov qword [rel g_last_present_ns], 0        // present very first rendered frame immediately!
    mov qword [rel g_stat_frames], 0
    mov qword [rel g_stat_gpu_ns], 0

// ============================================================================
// Uncapped Interactive Render + Async Compute + Live HUD Loop
// ============================================================================
.main_loop:
    lea rdi, [rel g_win]
    xor esi, esi                                // 0 ms non-blocking event poll!
    call lwin.win_poll
    test rax, rax
    jnz .cleanup

    // Consistent stdlib dynamic resize (auto-rescales up to 3840x2160!)
    lea rdi, [rel g_win]
    lea rsi, [rel g_inp]
    mov edx, MAX_W
    mov ecx, MAX_H
    call lwin.win_check_resize
    test rax, rax
    js .cleanup
    jz .chk_chrome
    mov eax, [rel g_win + lwin.LinuxWindow.width]
    mov ecx, [rel g_win + lwin.LinuxWindow.height]
    mov [rel g_cur_w], eax
    mov [rel g_cur_h], ecx
    mov edx, eax
    add edx, 63
    and edx, -64
    cmp edx, MAX_W
    jbe .rgw_ok
    mov edx, MAX_W
.rgw_ok:
    mov r8d, ecx
    sub r8d, CHROME_H
    cmp r8d, 64
    jae .rgh_ok
    mov r8d, 64
.rgh_ok:
    mov [rel g_gpu_w], edx
    mov [rel g_gpu_h], r8d
    mov edi, eax
    mov esi, ecx
    mov ecx, r8d
    mov r8d, 1                                  // recreate DMA-BUF wl_buffers on resize!
    call rebuild_all_slots
    test rax, rax
    jz .cleanup
    mov qword [rel g_last_present_ns], 0

.chk_chrome:
    // Consistent stdlib close button [X], compositor close, Esc, & titlebar drag!
    lea rdi, [rel g_win]
    lea rsi, [rel g_inp]
    mov edx, CHROME_H
    call lwin.win_handle_chrome
    cmp eax, 1
    je .cleanup
    cmp eax, 2
    jne .chk_keys
    mov dword [rel g_mouse_down], 0

.chk_keys:
    // Quit on Q (Esc & [X] already handled by win_handle_chrome!)
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_Q
    call lwin.win_key_down
    test rax, rax
    jnz .cleanup

    // Latched press-pulse keys (via win_key_pressed — never misses sub-frame key taps!)
    mov dword [rel g_need_rebuild], 0

    // Keys 1..5 -> 64 / 256 / 512 / 1024 / 2048 objects
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_1
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_k2
    mov dword [rel g_num_objects], 64
    mov dword [rel g_need_rebuild], 1
.chk_k2:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_2
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_k3
    mov dword [rel g_num_objects], 256
    mov dword [rel g_need_rebuild], 1
.chk_k3:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_3
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_k4
    mov dword [rel g_num_objects], 512
    mov dword [rel g_need_rebuild], 1
.chk_k4:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_4
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_k5
    mov dword [rel g_num_objects], 1024
    mov dword [rel g_need_rebuild], 1
.chk_k5:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_5
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_km
    mov dword [rel g_num_objects], 2048
    mov dword [rel g_need_rebuild], 1

.chk_km:
    // M: cycle mesh mix (0..4)
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_M
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_kc
    mov eax, [rel g_mesh_mode]
    add eax, 1
    cmp eax, 5
    jb .km_ok
    xor eax, eax
.km_ok:
    mov [rel g_mesh_mode], eax
    mov dword [rel g_need_rebuild], 1

.chk_kc:
    // C: toggle live Concurrent Async Compute
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_C
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_kv
    xor dword [rel g_async_cs], 1
    mov dword [rel g_hud_dirty], 3

.chk_kv:
    // V: toggle Multi-Region Split-Viewport (1VP <-> 3VP)
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_V
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_kb
    xor dword [rel g_multi_vp], 1
    mov dword [rel g_need_rebuild], 1

.chk_kb:
    // B: re-run live GDDR6 VRAM streaming bandwidth burst
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_B
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_sp
    call measure_vram_bw
    mov [rel g_vram_bw_d10], rax
    mov dword [rel g_hud_dirty], 3

.chk_sp:
    // Space: pause/resume orbital motion
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_SPACE
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_r
    xor dword [rel g_paused], 1

.chk_r:
    // R: reset camera
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_R
    call lwin.win_key_pressed
    test eax, eax
    jz .apply_reb
    mov dword [rel g_yaw], 0
    mov eax, [rel f_init_pitch]
    mov [rel g_pitch], eax
    mov eax, [rel f_init_dist]
    mov [rel g_cam_dist], eax

.apply_reb:
    cmp dword [rel g_need_rebuild], 0
    je .dt_step
    mov edi, [rel g_cur_w]
    mov esi, [rel g_cur_h]
    mov edx, [rel g_gpu_w]
    mov ecx, [rel g_gpu_h]
    xor r8d, r8d                                // keep existing DMA-BUF wl_buffers intact!
    call rebuild_all_slots
    mov qword [rel g_last_present_ns], 0        // present updated scene immediately!

.dt_step:
    // Real CLOCK_MONOTONIC delta time (clamped to <= 0.1s)
    call now_mono_ns
    mov rcx, rax
    sub rcx, [rel g_last_ns]
    mov [rel g_last_ns], rax
    cmp rcx, 100000000
    jbe .dt_ok
    mov ecx, 100000000
.dt_ok:
    cvtsi2ss xmm0, rcx
    mulss xmm0, [rel f_ns_to_sec]
    movss [rel g_dt], xmm0

    // Advance orbital simulation time if not paused
    cmp dword [rel g_paused], 0
    jne .cam_keys
    movss xmm1, [rel g_sim_t]
    addss xmm1, xmm0
    movss [rel g_sim_t], xmm1

.cam_keys:
    // Camera orbit (A/D/Left/Right) & zoom (W/S/Up/Down)
    movss xmm6, [rel g_dt]
    mulss xmm6, [rel f_key_rot_rate]
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_A
    call lwin.win_key_down
    test rax, rax
    jnz .rot_l
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_LEFT
    call lwin.win_key_down
    test rax, rax
    jz .chk_rkey
.rot_l:
    movss xmm0, [rel g_yaw]
    subss xmm0, xmm6
    movss [rel g_yaw], xmm0
.chk_rkey:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_D
    call lwin.win_key_down
    test rax, rax
    jnz .rot_r
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_RIGHT
    call lwin.win_key_down
    test rax, rax
    jz .chk_zoom
.rot_r:
    movss xmm0, [rel g_yaw]
    addss xmm0, xmm6
    movss [rel g_yaw], xmm0

.chk_zoom:
    movss xmm6, [rel g_dt]
    mulss xmm6, [rel f_zoom_rate]
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_W
    call lwin.win_key_down
    test rax, rax
    jnz .zoom_in
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_UP
    call lwin.win_key_down
    test rax, rax
    jz .chk_zout
.zoom_in:
    movss xmm0, [rel g_cam_dist]
    subss xmm0, xmm6
    comiss xmm0, [rel f_dist_min]
    jae .zi_ok
    movss xmm0, [rel f_dist_min]
.zi_ok:
    movss [rel g_cam_dist], xmm0
.chk_zout:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_S
    call lwin.win_key_down
    test rax, rax
    jnz .zoom_out
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_DOWN
    call lwin.win_key_down
    test rax, rax
    jz .chk_mouse
.zoom_out:
    movss xmm0, [rel g_cam_dist]
    addss xmm0, xmm6
    comiss xmm0, [rel f_dist_max]
    jbe .zo_ok
    movss xmm0, [rel f_dist_max]
.zo_ok:
    movss [rel g_cam_dist], xmm0

.chk_mouse:
    mov eax, [rel g_inp + wl.LinuxInput.mouse_buttons]
    and dword [rel g_inp + wl.LinuxInput.mouse_buttons], 0xff
    mov edx, eax
    and edx, 1
    test eax, 0x100
    jnz .m_press
    test edx, edx
    jz .m_up
    cmp dword [rel g_mouse_down], 0
    jne .m_drag
.m_press:
    mov eax, [rel g_inp + wl.LinuxInput.mouse_x]
    mov ecx, [rel g_inp + wl.LinuxInput.mouse_y]
    cmp ecx, CHROME_H
    jb .m_end                                   // chrome clicks already handled by win_handle_chrome!
    mov dword [rel g_mouse_down], 1
    mov [rel g_last_mx], eax
    mov [rel g_last_my], ecx
    jmp .m_end
.m_drag:
    mov eax, [rel g_inp + wl.LinuxInput.mouse_x]
    mov ecx, [rel g_inp + wl.LinuxInput.mouse_y]
    mov edx, eax
    sub edx, [rel g_last_mx]
    mov r8d, ecx
    sub r8d, [rel g_last_my]
    mov [rel g_last_mx], eax
    mov [rel g_last_my], ecx
    cvtsi2ss xmm0, edx
    mulss xmm0, [rel f_drag_sens]
    addss xmm0, [rel g_yaw]
    movss [rel g_yaw], xmm0
    cvtsi2ss xmm0, r8d
    mulss xmm0, [rel f_drag_sens]
    addss xmm0, [rel g_pitch]
    comiss xmm0, [rel f_pitch_max]
    jbe .pmx_ok
    movss xmm0, [rel f_pitch_max]
.pmx_ok:
    comiss xmm0, [rel f_pitch_min]
    jae .pmn_ok
    movss xmm0, [rel f_pitch_min]
.pmn_ok:
    movss [rel g_pitch], xmm0
    jmp .m_end
.m_up:
    mov dword [rel g_mouse_down], 0
.m_end:

    // ========================================================================
    // 2-Slot Asynchronous Double-Buffered GPU Pipeline (GFX + Optional Async CS)
    // ========================================================================
    mov r12d, [rel g_slot]

    // 1. Wait ONLY on THIS slot's previous submission (2 frames ago!) & collect hardware GPU ts!
    lea r10, [rel g_in_flight]
    cmp dword [r10 + r12 * 4], 0
    je .slot_ready
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    lea r10, [rel g_seq]
    mov rcx, [r10 + r12 * 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    lea r10, [rel g_in_flight]
    mov dword [r10 + r12 * 4], 0

    // Accumulate hardware GPU execution time (ns) from this completed slot's EOP timestamps!
    mov rax, [rel g_ts_buf + gt.GpuBuffer.cpu_va]
    mov ecx, r12d
    shl ecx, 4
    mov rdx, [rax + rcx + 8]
    sub rdx, [rax + rcx + 0]
    cmp rdx, 100000000
    jae .slot_ready
    // ns = ticks * 1_000_000 / ts_khz
    mov rax, rdx
    mov ecx, 1000000
    mul rcx
    mov ecx, [rel g_ts_khz]
    xor edx, edx
    div rcx
    add [rel g_stat_gpu_ns], rax
.slot_ready:

    // Also wait on this slot's previous async compute fence if it was active
    lea r10, [rel g_cs_in_flight]
    cmp dword [r10 + r12 * 4], 0
    je .cs_ready
    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    lea r10, [rel g_cs_seq]
    mov rcx, [r10 + r12 * 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    lea r10, [rel g_cs_in_flight]
    mov dword [r10 + r12 * 4], 0
.cs_ready:

    // 2. Periodically refresh live telemetry numbers every 200ms!
    call now_mono_ns
    mov rcx, rax
    sub rcx, [rel g_stat_t0]
    cmp rcx, 200000000
    jb .chk_hud_draw
    mov r13, rcx                    // window_ns
    mov r14, [rel g_stat_frames]
    test r14, r14
    jz .reset_stat
    // fps_d10 = frames * 10_000_000_000 / window_ns
    mov rax, r14
    mov rdx, 10000000000
    mul rdx
    div r13
    mov [rel g_hud_fps_d10], rax
    // kdraws = (fps_d10 * num_objects) / 10000
    mov ecx, [rel g_num_objects]
    mul rcx
    mov ecx, 10000
    xor edx, edx
    div rcx
    mov [rel g_hud_kdraws], rax
    // mtri_d10 = (fps_d10 * frame_tris) / 1_000_000
    mov rax, [rel g_hud_fps_d10]
    mov rcx, [rel g_frame_tris]
    mul rcx
    mov ecx, 1000000
    xor edx, edx
    div rcx
    mov [rel g_hud_mtri_d10], rax
    // gpu_pct = min(100, gpu_ns * 100 / window_ns)
    mov rax, [rel g_stat_gpu_ns]
    imul rax, rax, 100
    xor edx, edx
    div r13
    cmp rax, 100
    jbe .gpct_ok
    mov eax, 100
.gpct_ok:
    mov [rel g_hud_gpu_pct], rax
    mov dword [rel g_hud_dirty], 3
.reset_stat:
    call now_mono_ns
    mov [rel g_stat_t0], rax
    mov qword [rel g_stat_frames], 0
    mov qword [rel g_stat_gpu_ns], 0

.chk_hud_draw:
    // Redraw top 64px HUD bar in THIS free slot's BO when dirty (zero flicker, zero 3D copy!)
    cmp dword [rel g_hud_dirty], 0
    je .update_mvps
    imul eax, r12d, gt.GpuSlab.SIZE
    lea rdi, [rel g_fb_slab]
    mov rdi, [rdi + rax + gt.GpuSlab.cpu_va]
    mov esi, [rel g_gpu_w]
    mov edx, [rel g_cur_w]
    call draw_hud_bar
    sub dword [rel g_hud_dirty], 1

.update_mvps:
    // 3. Update Main Viewport (Region 0) MVPs into slot's uniform buffer!
    imul eax, r12d, gt.GpuBuffer.SIZE
    lea rcx, [rel g_vs_unif_buf]
    mov rdi, [rcx + rax + gt.GpuBuffer.cpu_va]
    mov esi, [rel g_num_objects]
    movss xmm0, [rel g_sim_t]
    movss xmm1, [rel g_yaw]
    movss xmm2, [rel g_pitch]
    movss xmm3, [rel g_cam_dist]
    movss xmm4, [rel g_fx]
    movss xmm5, [rel g_fy]
    call fill_galaxy_mvps

    // If Multi-Region Split-Viewport active: also populate Region 1 (Top-Down Radar) & Region 2 (Hero Macro)!
    cmp dword [rel g_multi_vp], 0
    je .mvps_flush
    // Region 1: Top-Down Orbital Radar (pitch = 1.48 rad, dist = 13.8)
    imul eax, r12d, gt.GpuBuffer.SIZE
    lea rcx, [rel g_vs_unif_buf]
    mov rdi, [rcx + rax + gt.GpuBuffer.cpu_va]
    add rdi, MAX_OBJECTS * 64
    mov esi, [rel g_num_objects]
    cmp esi, SUB_RADAR_MAX
    jbe .r1_cnt
    mov esi, SUB_RADAR_MAX
.r1_cnt:
    movss xmm0, [rel g_sim_t]
    xorps xmm1, xmm1                            // yaw = 0
    movss xmm2, [rel f_radar_pitch]             // looking straight down!
    movss xmm3, [rel f_radar_dist]
    movss xmm4, [rel g_sub_fx]
    movss xmm5, [rel g_sub_fy]
    call fill_galaxy_mvps

    // Region 2: Hero Centerpiece Macro Close-Up (tight dist = 4.6, gentle orbit)
    imul eax, r12d, gt.GpuBuffer.SIZE
    lea rcx, [rel g_vs_unif_buf]
    mov rdi, [rcx + rax + gt.GpuBuffer.cpu_va]
    add rdi, (MAX_OBJECTS + SUB_RADAR_MAX) * 64
    mov esi, [rel g_num_objects]
    cmp esi, SUB_HERO_MAX
    jbe .r2_cnt
    mov esi, SUB_HERO_MAX
.r2_cnt:
    movss xmm0, [rel g_sim_t]
    movss xmm1, [rel g_sim_t]
    mulss xmm1, [rel f_hero_orbit]
    movss xmm2, [rel f_hero_pitch]
    movss xmm3, [rel f_hero_dist]
    movss xmm4, [rel g_sub_fx]
    movss xmm5, [rel g_sub_fy]
    call fill_galaxy_mvps

.mvps_flush:
    sfence

    // 4. Async GFX submit with implicit DMA-BUF fence sync (NO immediate wait_cs!)
    //    amdgpu_submit_ib_bo(rdi=dev, esi=ip_type, rdx=ib_gpu_va, ecx=ib_bytes, r8d=bo_handle, r9=out_seq)
    imul eax, r12d, gt.GpuSlab.SIZE
    lea rcx, [rel g_fb_slab]
    mov r8d, [rcx + rax + gt.GpuSlab.handle]    // exportable fb bo_handle
    imul eax, r12d, gt.GpuBuffer.SIZE
    lea rcx, [rel g_ib_buf]
    mov rdx, [rcx + rax + gt.GpuBuffer.gpu_va]  // ib_gpu_va
    lea r10, [rel g_ib_bytes]
    mov ecx, [r10 + r12 * 4]                    // ib_bytes
    lea rdi, [rel g_dev]
    xor esi, esi                                // AMDGPU_HW_IP_GFX
    lea r10, [rel g_seq]
    lea r9, [r10 + r12 * 8]
    call amdgpu.amdgpu_submit_ib_bo
    test rax, rax
    jnz .cleanup
    lea r10, [rel g_in_flight]
    mov dword [r10 + r12 * 4], 1

    // 5. Optional Live Concurrent Async Compute dispatch on AMDGPU_HW_IP_COMPUTE!
    cmp dword [rel g_async_cs], 0
    je .present
    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_cs_ib_buf + gt.GpuBuffer.gpu_va]
    mov r8d, [rel g_cs_ib_bytes]
    lea r10, [rel g_cs_seq]
    lea r9, [r10 + r12 * 8]
    call amdgpu.amdgpu_submit_ib
    test rax, rax
    jnz .present
    lea r10, [rel g_cs_in_flight]
    mov dword [r10 + r12 * 4], 1

.present:
    // 6. Tear-free triple-buffered presentation!
    //    GPU renders UNCAPPED across the 2 non-displayed slots; every PRESENT_NS (8 ms = 125 Hz)
    //    we hand the newly-submitted slot to Wayland (implicit DMA-BUF fence sync) and protect it
    //    as g_disp_slot so CP-DMA clear NEVER overwrites the compositor's live scanout buffer!
    cmp dword [rel g_use_dmabuf], 0
    je .present_fallback
    call now_mono_ns
    mov rcx, rax
    sub rcx, [rel g_last_present_ns]
    cmp rcx, PRESENT_NS
    jb .next_slot
    mov [rel g_last_present_ns], rax
    mov [rel g_disp_slot], r12d
    lea rdi, [rel g_win]
    lea r10, [rel g_wl_buf_id]
    mov esi, [r10 + r12 * 4]
    call lwin.win_present_buffer
    jmp .next_slot

.present_fallback:
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    lea r10, [rel g_seq]
    mov rcx, [r10 + r12 * 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    lea r10, [rel g_in_flight]
    mov dword [r10 + r12 * 4], 0

    lea rdi, [rel g_win]
    call lwin.win_backbuf_ptr
    test rax, rax
    jz .next_slot
    mov rdi, rax
    imul eax, r12d, gt.GpuSlab.SIZE
    lea rcx, [rel g_fb_slab]
    mov rsi, [rcx + rax + gt.GpuSlab.cpu_va]
    mov r8d, [rel g_cur_w]
    shl r8d, 2
    mov r9d, [rel g_gpu_w]
    shl r9d, 2
    mov r10d, [rel g_cur_h]
.fb_row:
    push rdi
    push rsi
    push r8
    push r9
    push r10
    mov edx, r8d
    call mem.copy
    pop r10
    pop r9
    pop r8
    pop rsi
    pop rdi
    add rdi, r8
    add rsi, r9
    sub r10d, 1
    jnz .fb_row
    lea rdi, [rel g_win]
    call lwin.win_commit_backbuf

.next_slot:
    // Advance to next back slot in {0, 1, 2}, skipping g_disp_slot so compositor scanout is untouched!
    mov eax, r12d
.adv_slot:
    add eax, 1
    cmp eax, 3
    jb .adv_mod
    xor eax, eax
.adv_mod:
    cmp eax, [rel g_disp_slot]
    je .adv_slot
    mov [rel g_slot], eax
    add qword [rel g_stat_frames], 1
    add dword [rel g_frame_cnt], 1
    mov eax, [rel g_max_frames]
    test eax, eax
    jz .main_loop
    cmp [rel g_frame_cnt], eax
    jb .main_loop

.cleanup:
    xor ebx, ebx
.fin_wait:
    lea r10, [rel g_in_flight]
    cmp dword [r10 + rbx * 4], 0
    je .fin_cs
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    lea r10, [rel g_seq]
    mov rcx, [r10 + rbx * 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
.fin_cs:
    lea r10, [rel g_cs_in_flight]
    cmp dword [r10 + rbx * 4], 0
    je .fin_buf
    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    lea r10, [rel g_cs_seq]
    mov rcx, [r10 + rbx * 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
.fin_buf:
    lea r10, [rel g_wl_buf_id]
    mov esi, [r10 + rbx * 4]
    test esi, esi
    jz .fin_fd
    lea rdi, [rel g_win]
    call lwin.win_destroy_buffer
.fin_fd:
    lea r10, [rel g_dmabuf_fd]
    mov edi, [r10 + rbx * 4]
    cmp edi, 0
    jl .fin_fb
    call linux.close
.fin_fb:
    lea rdi, [rel g_dev]
    imul eax, ebx, gt.GpuSlab.SIZE
    lea rsi, [rel g_fb_slab]
    add rsi, rax
    call amdgpu.amdgpu_bo_free
    add ebx, 1
    cmp ebx, 3
    jb .fin_wait

    lea rdi, [rel g_dev]
    lea rsi, [rel g_vram_b]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    lea rsi, [rel g_vram_a]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    lea rdi, [rel g_win]
    call lwin.win_close
    xor edi, edi
    jmp linux.exit

.fail_gpu:
    lea rdi, [rel g_win]
    call lwin.win_close
.fail_win:
    mov edi, 1
    jmp linux.exit

// ============================================================================
// Constants, Materials, Strings & Compiled Shaders (all inside RX PT_LOAD!)
// ============================================================================
align 16
f_sign_mask:  dword 0x80000000, 0x80000000, 0x80000000, 0x80000000
f_one:        f32 1.0
f_lut_step:   f32 0.006135923       // 2*pi / 1024
f_rad_to_lut: f32 162.97466         // 1024 / (2*pi)
f_ns_to_sec:  f32 1.0e-9
f_fov_y:      f32 1.85
f_proj_a:     f32 1.0169492         // far/(far-near), near=0.5, far=30.0
f_proj_b:     f32 -0.5084746        // -near*far/(far-near)
f_init_pitch: f32 0.44
f_init_dist:  f32 9.2
f_cam_ylift:  f32 0.65
f_radar_pitch: f32 1.48
f_radar_dist: f32 13.8
f_hero_pitch: f32 0.25
f_hero_dist:  f32 4.6
f_hero_orbit: f32 0.45
f_dist_min:   f32 6.8
f_dist_max:   f32 18.0
f_pitch_min:  f32 -1.35
f_pitch_max:  f32 1.35
f_key_rot_rate: f32 1.4
f_zoom_rate:  f32 4.5
f_drag_sens:  f32 0.007

// Procedural Mesh Dimensions
f_ht_R:       f32 0.82
f_ht_r:       f32 0.27
f_ot_R:       f32 0.68
f_ot_r:       f32 0.25
f_sph_r:      f32 0.72
f_cry_r:      f32 0.58
f_cry_hh:     f32 1.08
f_cube_h:     f32 0.58

// Galaxy Layout & Adaptive Object Scales
f_hero0_s:    f32 1.45
f_hero1_s:    f32 0.62
f_gal_rmin:   f32 1.95
f_gal_rspan:  f32 4.15
f_gal_wave:   f32 0.85
f_gal_band:   f32 0.24
f_svar_base:  f32 0.82
f_svar_step:  f32 0.14
f_sat_s_64:   f32 0.44
f_sat_s_256:  f32 0.29
f_sat_s_512:  f32 0.23
f_sat_s_1024: f32 0.18
f_sat_s_2048: f32 0.145
f_sat_s_4096: f32 0.115

// View-Space Lighting (camera looks +Z; front normals have N.z < 0)
f_lx:         f32 0.501
f_ly:         f32 0.678
f_lz:         f32 -0.538
f_hx:         f32 0.285
f_hy:         f32 0.386
f_hz:         f32 -0.878
f_amb:        f32 0.16
f_spec:       f32 0.78

// 8 Curated Metallic / Iridescent PBR Material Palettes (r, g, b, rim_strength)
align 16
mat_palette_rgb:
    f32 1.00, 0.78, 0.26, 0.45      // 0: Burnished Gold (Hero Torus)
    f32 0.22, 0.86, 0.98, 0.52      // 1: Cyan Titanium (Hero Crystal)
    f32 0.96, 0.46, 0.22, 0.40      // 2: Molten Copper
    f32 0.20, 0.90, 0.54, 0.44      // 3: Emerald Jade
    f32 0.68, 0.40, 0.98, 0.48      // 4: Royal Amethyst
    f32 0.98, 0.34, 0.62, 0.46      // 5: Rose Chrome
    f32 0.28, 0.56, 0.98, 0.46      // 6: Cobalt Steel
    f32 0.84, 0.88, 0.96, 0.42      // 7: Pearl Silver

s_title:      byte "Kyogre RDNA2 Visual Bench", 0
s_hud_title:  byte "KYOGRE RDNA2 BENCH", 0
s_hud_objs:   byte "OBJS:", 0
s_hud_mesh:   byte "MESH:", 0
s_hud_cs:     byte "CS:", 0
s_mesh_mix:   byte "MIX", 0
s_mesh_torus: byte "TORUS", 0
s_mesh_sphere: byte "SPHERE", 0
s_mesh_cryst: byte "CRYST", 0
s_mesh_cube:  byte "CUBE", 0
s_on:         byte "ON", 0
s_off:        byte "OFF", 0
s_vp1:        byte "1VP", 0
s_vp3:        byte "3VP", 0
s_dmabuf:     byte "DMABUF", 0
s_shm:        byte "SHM", 0
s_m_fps:      byte "FPS:", 0
s_m_mtri:     byte "MTRI/S:", 0
s_m_kdrw:     byte "KDRAW/S:", 0
s_m_gpu:      byte "GPU:", 0
s_m_cpu:      byte "CPU:", 0
s_m_vram:     byte "VRAM:", 0
s_pct:        byte "%", 0
s_nsd:        byte "NS/D", 0
s_gbs:        byte "GB/S", 0
s_hints:      byte "[1-5] OBJS  [M] MESH  [C] ASYNC-CS  [V] 3-VIEW  [B] RE-BW  [DRAG/WASD] CAM  [SPACE] PAUSE  [ESC] QUIT", 0

align 256
vs_bin:     emit vbench_vs as amd_rdna2
align 256
fs_bin:     emit vbench_fs as amd_rdna2
align 256
alu_cs_bin: emit vbench_alu_cs as amd_rdna2
align 256
bw_cs_bin:  emit vbench_bw_cs as amd_rdna2

// Standard Library Regions (strictly inside RX PT_LOAD)
emit mem.text
emit linux.text
emit linux.ipc
emit wayland.text
emit x11.text
emit lwin.text
emit mesh.text
emit f57.text
emit gmem.text
emit apm4.text
emit acs.text
emit agfx.text
emit amdgpu.text

// Page boundary separating RX PT_LOAD (code+rodata) from RW PT_LOAD (zero-init BSS)!
align 0x1000
text_end:

// ============================================================================
// RW BSS Segment (Zero-Initialized by Linux Kernel — Strict W^X!)
// ============================================================================
region bss, address=text_end
    g_envp:          reserve u64, align=8
    g_dev_path:      reserve u64, align=8
    g_win_mode:      reserve u32, align=4
    g_max_frames:    reserve u32, align=4
    g_frame_cnt:     reserve u32, align=4
    g_num_objects:   reserve u32, align=4
    g_mesh_mode:     reserve u32, align=4
    g_async_cs:      reserve u32, align=4
    g_multi_vp:      reserve u32, align=4
    g_need_rebuild:  reserve u32, align=4
    g_use_dmabuf:    reserve u32, align=4
    g_ts_khz:        reserve u32, align=4
    g_cur_w:         reserve u32, align=4
    g_cur_h:         reserve u32, align=4
    g_gpu_w:         reserve u32, align=4
    g_gpu_h:         reserve u32, align=4
    g_main_vp_w:     reserve u32, align=4
    g_sub_vp_x:      reserve u32, align=4
    g_sub_vp_w:      reserve u32, align=4
    g_sub_vp_h:      reserve u32, align=4
    g_sub_vp_y2:     reserve u32, align=4
    g_sub_vp_h2:     reserve u32, align=4
    g_sub_fx:        reserve f32, align=4
    g_sub_fy:        reserve f32, align=4
    g_cb_yoff:       reserve u32, align=4
    g_slot:          reserve u32, align=4
    g_disp_slot:     reserve u32, align=4
    g_hud_dirty:     reserve u32, align=4
    g_cs_ib_bytes:   reserve u32, align=4
    g_dmabuf_fd:     reserve i32[3], align=4
    g_wl_buf_id:     reserve u32[3], align=4
    g_ib_bytes:      reserve u32[3], align=4
    g_in_flight:     reserve u32[3], align=4
    g_cs_in_flight:  reserve u32[3], align=4
    g_seq:           reserve u64[3], align=8
    g_cs_seq:        reserve u64[3], align=8

    g_yaw:           reserve f32, align=4
    g_pitch:         reserve f32, align=4
    g_cam_dist:      reserve f32, align=4
    g_sim_t:         reserve f32, align=4
    g_dt:            reserve f32, align=4
    g_fx:            reserve f32, align=4
    g_fy:            reserve f32, align=4
    g_paused:        reserve u32, align=4
    g_mouse_down:    reserve u32, align=4
    g_last_mx:       reserve i32, align=4
    g_last_my:       reserve i32, align=4
    g_prev_k1:       reserve u32, align=4
    g_prev_k2:       reserve u32, align=4
    g_prev_k3:       reserve u32, align=4
    g_prev_k4:       reserve u32, align=4
    g_prev_k5:       reserve u32, align=4
    g_prev_km:       reserve u32, align=4
    g_prev_kc:       reserve u32, align=4
    g_prev_kb:       reserve u32, align=4
    g_prev_space:    reserve u32, align=4

    g_last_ns:       reserve u64, align=8
    g_last_present_ns: reserve u64, align=8
    g_stat_t0:       reserve u64, align=8
    g_stat_frames:   reserve u64, align=8
    g_stat_gpu_ns:   reserve u64, align=8
    g_frame_tris:    reserve u64, align=8
    g_hud_fps_d10:   reserve u64, align=8
    g_hud_mtri_d10:  reserve u64, align=8
    g_hud_kdraws:    reserve u64, align=8
    g_hud_gpu_pct:   reserve u64, align=8
    g_hud_ns_draw:   reserve u64, align=8
    g_vram_bw_d10:   reserve u64, align=8

    g_mesh_ibva:     reserve u64[5], align=16
    g_mesh_icnt:     reserve u32[6], align=16
    g_sin_lut:       reserve f32[1024], align=16

    g_win:           reserve lwin.LinuxWindow, align=16
    g_inp:           reserve wl.LinuxInput, align=16
    g_dev:           reserve amdgpu.AmdgpuDevice, align=16
    g_slab:          reserve gt.GpuSlab, align=16
    g_fb_slab:       reserve gt.GpuSlab[3], align=16
    g_vram_a:        reserve gt.GpuSlab, align=16
    g_vram_b:        reserve gt.GpuSlab, align=16
    g_arena:         reserve gt.GpuArena, align=16
    g_zb_buf:        reserve gt.GpuBuffer, align=16
    g_vb_buf:        reserve gt.GpuBuffer, align=16
    g_idx_buf:       reserve gt.GpuBuffer, align=16
    g_tex_buf:       reserve gt.GpuBuffer, align=16
    g_tex_tbl_buf:   reserve gt.GpuBuffer, align=16
    g_fs_mats_buf:   reserve gt.GpuBuffer, align=16
    g_vs_buf:        reserve gt.GpuBuffer, align=16
    g_fs_buf:        reserve gt.GpuBuffer, align=16
    g_alu_cs_buf:    reserve gt.GpuBuffer, align=16
    g_bw_cs_buf:     reserve gt.GpuBuffer, align=16
    g_cs_ib_buf:     reserve gt.GpuBuffer, align=16
    g_bw_ib_buf:     reserve gt.GpuBuffer, align=16
    g_cs_out_buf:    reserve gt.GpuBuffer, align=16
    g_ts_buf:        reserve gt.GpuBuffer, align=16
    g_ib_buf:        reserve gt.GpuBuffer[3], align=16
    g_vs_unif_buf:   reserve gt.GpuBuffer[3], align=16
    g_pm4:           reserve apm4.AmdPm4Stream, align=16
    g_desc:          reserve agfx.AmdGfxDrawDesc, align=16
    g_cs_desc:       reserve acs.AmdCsDispatchDesc, align=16
    mem_end:
end
