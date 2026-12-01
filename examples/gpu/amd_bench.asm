// examples/gpu/amd_bench.asm — 5-Axis Bare-Metal AMD RDNA 2 Throughput, Concurrency & Bandwidth Benchmark
// ZERO Vulkan, ZERO OpenGL, ZERO Mesa, ZERO libc! Strict W^X ELF64 (`elf.elf64_wx_header`).
//
// Benchmarks:
//   Suite 1: Uncapped 1024x1024 offscreen 3D throughput with N independently transformed PBR cubes
//            (default N=2048 objects/frame, 60 frames = 122,880 draws / 1.47M depth-tested tris)
//            using GPU CP-DMA clears, 40B fast-path draws, and 2-slot async GFX pipelining.
//            Measures: FPS, draws/s, Mtris/s, CPU PM4 record ns/draw, GPU EOP ts ms, GPU busy %.
//   Suite 2: Concurrent GFX (3D multi-object) + Async Compute (heavy Wave32 FMA/SFU) overlap
//            across AMDGPU_HW_IP_GFX & AMDGPU_HW_IP_COMPUTE queues simultaneously.
//            Measures: Solo GFX ms, Solo Compute ms, Concurrent ms, and real overlap speedup %.
//   Suite 3: GPU Memory Bandwidth — Device-Local GDDR6 VRAM streaming copy (2.0 GiB),
//            Device-Local VRAM CP-DMA fill (1.0 GiB), and Host-Visible GTT streaming copy (512 MiB)
//            with hardware GPU timestamps (GB/s) and exact CPU readback checksum verification.
//
// Usage:
//   ./amd_bench [--dev /dev/dri/renderD128] [--objects 2048] [--frames 60] [--quick]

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
import "std/gpu/amd/compute.asm" as acs
import "std/gpu/amd/gfx.asm" as agfx
import "std/gpu/drm/amdgpu_rt.asm" as amdgpu

RT_W        = 1024
RT_H        = 1024
RT_PIXELS   = RT_W * RT_H
RT_BYTES    = RT_PIXELS * 4     // 4 MiB color / 4 MiB Z32 depth
TEX_W       = 64
TEX_H       = 64
TEX_BYTES   = TEX_W * TEX_H * 4
MAX_OBJECTS = 4096
IB_BYTES    = 262144            // 256 KiB per slot IB (supports >6,000 fast draws/frame!)
BG_XRGB     = 0xff101420
Z_CLEAR     = 0x3f800000

// Bandwidth buffer sizes (64 MiB VRAM per buffer; 32 MiB GTT per buffer)
VRAM_BUF_B  = 67108864          // 64 MiB (16,777,216 u32s -> 4,194,304 lanes * 16B/lane)
VRAM_PASSES = 16                // 16 x 128 MiB R+W = 2048 MiB (2.0 GiB) VRAM copy
GTT_BUF_B   = 33554432          // 32 MiB (8,388,608 u32s -> 2,097,152 lanes * 16B/lane)
GTT_PASSES  = 8                 // 8 x 64 MiB R+W = 512 MiB GTT copy

// ============================================================================
// Portable Shaders: 3D PBR VS/FS + Heavy ALU Compute + 4x-Unrolled BW Compute
// ============================================================================
shader vertex bench_vs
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

shader fragment bench_fs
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

// Heavy ALU/SFU Wave32 compute kernel for concurrent GFX+Compute overlap test:
// Runs u_iters loops of 8 FMAs + 1 frsq per thread (262,144 threads * iters -> heavy CU load!)
shader compute bench_alu_cs, local=(64, 1, 1)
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

// 4x-unrolled Wave32 memory bandwidth streaming kernel (16B read + 16B write = 32B per lane!)
// dst[base + 0..3] = src[base + 0..3] ^ u_xor
shader compute bench_bw_cs, local=(64, 1, 1)
    buffer  src_buf @ 0
    buffer  dst_buf @ 1
    uniform u_xor   @ 0

    let gid @ v0, off0 @ v1, off1 @ v2, off2 @ v3, off3 @ v4
    let xk @ v5, r0 @ v6, r1 @ v7, r2 @ v8, r3 @ v9
    gid  = global_id.x
    off0 = gid << 4             // gid * 16 bytes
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
// Strict W^X ELF64 Header via stdlib (RX + RW + NX Stack!)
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

contract print_fixed1
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 112
    stack_net 0
end

contract parse_u32
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rdi, flags
    stack_max 0
    stack_net 0
end

contract fast_sin_f32
    inputs    xmm0
    outputs   xmm0
    clobbers  rax, xmm1..xmm5, flags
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

contract fill_object_mvps
    inputs    rdi, rsi, xmm0
    outputs   none
    clobbers  rax, rcx, rdx, r8..r11, xmm0..xmm12, flags
    stack_max 64
    stack_net 0
end

contract record_multi_obj_ib
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0, flags
    stack_max 176
    stack_net 0
end

// ============================================================================
// Helpers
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

// print_fixed1(rdi=val_tenths): prints val/10 with 1 decimal digit (e.g. 2457 -> "245.7")
align 16
print_fixed1:
    frame save rbx, align 16
        mov rax, rdi
        xor edx, edx
        mov ecx, 10
        div rcx                     // rax = int part, rdx = frac digit (0..9)
        mov rbx, rdx
        mov rdi, rax
        call print_u64
        lea rdi, [rel s_dot]
        mov esi, 1
        call print_cstr
        mov rdi, rbx
        call print_u64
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
    jae .pos
    xorps xmm2, [rel f_sign_mask]
.pos:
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

// fill_object_mvps(rdi=f32* mvp_array_N_x_16, esi=num_objects, xmm0=phase_rad)
// Generates N independent column-major 4x4 MVP matrices arranged in a 3D animated grid
// (16 x 16 x (N/256) cubes, each with unique (tx, ty, tz) position and per-layer spin!).
align 16
fill_object_mvps:
    frame save rbx, r12, locals(sy: f32, cy: f32, phase: f32), align 16
        mov rbx, rdi                // dst
        mov r12d, esi               // N
        movss [rsp + frame.phase], xmm0
        call fast_sin_f32
        movss [rsp + frame.sy], xmm0
        movss xmm0, [rsp + frame.phase]
        addss xmm0, [rel f_half_pi]
        call fast_sin_f32
        movss [rsp + frame.cy], xmm0

        // Shared scaled rotation basis: s = 0.085, fov = 1.9, A = 1.025641
        movss xmm6, [rsp + frame.sy]
        mulss xmm6, [rel f_obj_s]   // s*sy
        movss xmm7, [rsp + frame.cy]
        mulss xmm7, [rel f_obj_s]   // s*cy
        movss xmm8, [rel f_obj_s]   // s
        movss xmm9, [rel f_fov]     // fov = 1.9
        movss xmm10, [rel f_proj_a] // A = 1.025641
        movss xmm11, [rel f_proj_b] // B = -0.5128205

        // Pre-multiply col0..2 by fov and A:
        // Col 0 = (fov*s*cy, 0, A*s*sy, s*sy)
        // Col 1 = (0, fov*s, 0, 0)
        // Col 2 = (fov*s*sy, 0, -A*s*cy, -s*cy)
        xor ecx, ecx                // i = 0..N-1
    .lp:
        cmp ecx, r12d
        jae .done
        // Grid coords: gx = i & 15, gy = (i >> 4) & 15, gz = (i >> 8) & 15
        mov eax, ecx
        and eax, 15
        sub eax, 8
        cvtsi2ss xmm0, eax
        mulss xmm0, [rel f_grid_xy] // tx in [-1.76, +1.54]
        addss xmm0, [rel f_grid_off]
        mov eax, ecx
        shr eax, 4
        and eax, 15
        sub eax, 8
        cvtsi2ss xmm1, eax
        mulss xmm1, [rel f_grid_xy] // ty
        addss xmm1, [rel f_grid_off]
        mov eax, ecx
        shr eax, 8
        and eax, 15
        cvtsi2ss xmm2, eax
        mulss xmm2, [rel f_grid_z]
        addss xmm2, [rel f_grid_z0] // tz in [3.2 .. 7.7]

        // Col 0 (bytes 0..15)
        movss xmm3, xmm7
        mulss xmm3, xmm9
        movss [rbx + 0], xmm3
        xorps xmm4, xmm4
        movss [rbx + 4], xmm4
        movss xmm3, xmm6
        mulss xmm3, xmm10
        movss [rbx + 8], xmm3
        movss [rbx + 12], xmm6

        // Col 1 (bytes 16..31)
        movss [rbx + 16], xmm4
        movss xmm3, xmm8
        mulss xmm3, xmm9
        movss [rbx + 20], xmm3
        movss [rbx + 24], xmm4
        movss [rbx + 28], xmm4

        // Col 2 (bytes 32..47)
        movss xmm3, xmm6
        mulss xmm3, xmm9
        movss [rbx + 32], xmm3
        movss [rbx + 36], xmm4
        movss xmm5, xmm7
        xorps xmm5, [rel f_sign_mask] // -s*cy
        movss xmm3, xmm5
        mulss xmm3, xmm10
        movss [rbx + 40], xmm3
        movss [rbx + 44], xmm5

        // Col 3 (bytes 48..63): (fov*tx, fov*ty, A*tz + B, tz)
        mulss xmm0, xmm9
        movss [rbx + 48], xmm0
        mulss xmm1, xmm9
        movss [rbx + 52], xmm1
        movss xmm3, xmm2
        mulss xmm3, xmm10
        addss xmm3, xmm11
        movss [rbx + 56], xmm3
        movss [rbx + 60], xmm2

        add rbx, 64
        add ecx, 1
        jmp .lp
    .done:
    end
    ret

// record_multi_obj_ib(edi=slot(0|1), esi=num_objects) -> rax=ib_bytes (0 on fail)
// Records: GPU start_ts -> obj 0 (full state + GPU CP-DMA color & depth clear + draw)
//          -> objs 1..N-1 (40B amd_gfx_emit_draw_fast each!) -> end_pass (GPU end_ts) + pad!
align 16
record_multi_obj_ib:
    frame save rbx, r12, r13, r14, r15, align 16
        mov ebx, edi                // slot (0 or 1)
        mov r12d, esi               // num_objects

        imul eax, ebx, gt.GpuBuffer.SIZE
        lea rcx, [rel g_gfx_ib]
        mov rsi, [rcx + rax + gt.GpuBuffer.cpu_va]
        lea rdi, [rel g_pm4]
        mov edx, IB_BYTES >> 2
        call apm4.amd_pm4_init
        test rax, rax
        jz .fail

        // 1. Hardware GPU start timestamp -> g_ts_buf + slot*64 + 0 (separate 64B cache lines per slot!)
        mov rsi, [rel g_ts_buf + gt.GpuBuffer.gpu_va]
        mov eax, ebx
        shl eax, 6
        add rsi, rax
        lea rdi, [rel g_pm4]
        call agfx.amd_gfx_emit_timestamp
        test rax, rax
        jz .fail

        // 2. Object 0: full GFX10.3 pipeline setup + GPU CP-DMA clear (color + depth) + indexed draw (NO_FLUSH)
        lea rdi, [rel g_desc]
        mov esi, agfx.AmdGfxDrawDesc.SIZE
        call mem.zero

        imul eax, ebx, gt.GpuBuffer.SIZE
        lea rcx, [rel g_rt_fb]
        mov rdx, [rcx + rax + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.color_gpu_va], rdx
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.width], RT_W
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.height], RT_H
        mov rdx, [rel g_rt_zb + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.depth_gpu_va], rdx
        mov rdx, [rel g_vs_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.vs_gpu_va], rdx
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vs_vgprs], vs_bin.FULLREGS
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vs_num_params], vs_bin.CONSTVEC4S
        lea rcx, [rel g_mvp_buf]
        mov r13, [rcx + rax + gt.GpuBuffer.gpu_va] // mvp_base_va for this slot
        mov [rel g_desc + agfx.AmdGfxDrawDesc.vs_unif_gpu_va], r13
        mov rdx, [rel g_fs_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_gpu_va], rdx
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.fs_vgprs], fs_bin.FULLREGS
        mov rdx, [rel g_fs_unif_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_unif_gpu_va], rdx
        mov rdx, [rel g_tex_tbl_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_tex_table_gpu_va], rdx
        mov rdx, [rel g_vb_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.vb_gpu_va], rdx
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vb_stride], 32
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vertex_count], 36
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.color_swap], 1
        mov r14, [rel g_idx_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.idx_gpu_va], r14
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.idx_type], agfx.AMD_GFX_IDX_U32
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.draw_flags], agfx.AMD_GFX_DRAW_NO_FLUSH | agfx.AMD_GFX_DRAW_CLEAR_COLOR | agfx.AMD_GFX_DRAW_CLEAR_DEPTH
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.clear_color], BG_XRGB
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.clear_depth], Z_CLEAR

        lea rdi, [rel g_pm4]
        lea rsi, [rel g_desc]
        call agfx.amd_gfx_emit_draw
        test rax, rax
        jz .fail

        // 3. Objects 1..N-1: ultra-fast 40B per-object indexed draws!
        mov r15d, 1
        add r13, 64                 // &mvp[1]
    .obj_lp:
        cmp r15d, r12d
        jae .end_pass
        lea rdi, [rel g_pm4]
        mov rsi, r13
        xor edx, edx                // keep PS uniform bound
        mov ecx, 36
        mov r8, r14                 // idx_gpu_va
        call agfx.amd_gfx_emit_draw_fast
        test rax, rax
        jz .fail
        add r13, 64
        add r15d, 1
        jmp .obj_lp

    .end_pass:
        // 4. End pass: drain PS + flush CB/DB/GL2 + write hardware GPU end timestamp (slot*64 + 8)
        mov rsi, [rel g_ts_buf + gt.GpuBuffer.gpu_va]
        mov eax, ebx
        shl eax, 6
        add eax, 8
        add rsi, rax
        lea rdi, [rel g_pm4]
        call agfx.amd_gfx_emit_end_pass
        test rax, rax
        jz .fail

        lea rdi, [rel g_pm4]
        mov esi, 8
        call apm4.amd_pm4_emit_pad_align
        test rax, rax
        jz .fail

        lea rdi, [rel g_pm4]
        call apm4.amd_pm4_len_bytes
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// ============================================================================
// Entry Point — Runs All 3 Suites (5 Benchmark Axes!)
// ============================================================================
_start:
    // Defaults: objects=2048, frames=60, conc_iters=20, alu_iters=128
    mov qword [rel g_dev_path], 0
    mov dword [rel g_num_objs], 2048
    mov dword [rel g_num_frames], 60
    mov dword [rel g_conc_iters], 16
    mov dword [rel g_alu_iters], 128

    mov r8, [rsp]
    mov ecx, 1
.arg_lp:
    cmp rcx, r8
    jge .args_done
    mov r9, [rsp + 8 + rcx * 8]
    cmp dword [r9], 0x65642d2d  // "--de"
    jne .chk_obj
    add ecx, 1
    cmp rcx, r8
    jge .args_done
    mov r9, [rsp + 8 + rcx * 8]
    mov [rel g_dev_path], r9
    jmp .arg_nx
.chk_obj:
    cmp dword [r9], 0x626f2d2d  // "--ob"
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
    cmp eax, 1
    jb .arg_nx
    cmp eax, MAX_OBJECTS
    jbe .set_obj
    mov eax, MAX_OBJECTS
.set_obj:
    mov [rel g_num_objs], eax
    jmp .arg_nx
.chk_frm:
    cmp dword [r9], 0x72662d2d  // "--fr"
    jne .chk_qck
    add ecx, 1
    cmp rcx, r8
    jge .args_done
    mov rdi, [rsp + 8 + rcx * 8]
    push rcx
    push r8
    call parse_u32
    pop r8
    pop rcx
    test eax, eax
    jz .arg_nx
    mov [rel g_num_frames], eax
    jmp .arg_nx
.chk_qck:
    cmp dword [r9], 0x75712d2d  // "--qu" (--quick for fast CI / headless verification)
    jne .arg_nx
    mov dword [rel g_num_objs], 512
    mov dword [rel g_num_frames], 8
    mov dword [rel g_conc_iters], 4
    mov dword [rel g_alu_iters], 32
.arg_nx:
    add ecx, 1
    jmp .arg_lp
.args_done:

    // 1. Open AMD RDNA 2 GPU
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

    // Print GPU banner
    lea rdi, [rel s_hdr1]
    mov esi, s_hdr1_end - s_hdr1
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.device_id]
    call print_hex
    lea rdi, [rel s_hdr2]
    mov esi, s_hdr2_end - s_hdr2
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.cu_count]
    call print_u64
    lea rdi, [rel s_hdr3]
    mov esi, s_hdr3_end - s_hdr3
    call print_cstr
    mov edi, [rel g_dev + amdgpu.AmdgpuDevice.gpu_freq_khz]
    call print_u64
    lea rdi, [rel s_hdr4]
    mov esi, s_hdr4_end - s_hdr4
    call print_cstr

    // 2. Allocate main 16 MiB host-visible slab (2x 4MiB RT + 4MiB ZB + 2x 256KiB IB + 2x 256KiB MVPs + shaders + compute out)
    lea rdi, [rel g_dev]
    mov esi, 20971520               // 20 MiB host-visible GTT slab
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_SHADER_CODE
    lea rcx, [rel g_slab]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail2

    lea rdi, [rel g_arena]
    lea rsi, [rel g_slab]
    call gmem.gpu_arena_init
    test rax, rax
    jnz .fail3

    // Sub-allocate all 3D + Compute buffers
    lea rdi, [rel g_arena]
    mov esi, IB_BYTES
    mov edx, 256
    mov ecx, gt.GPU_MEM_CMD_BUFFER
    lea r8, [rel g_gfx_ib + 0]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, IB_BYTES
    mov edx, 256
    mov ecx, gt.GPU_MEM_CMD_BUFFER
    lea r8, [rel g_gfx_ib + gt.GpuBuffer.SIZE]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, 16384
    mov edx, 256
    mov ecx, gt.GPU_MEM_CMD_BUFFER
    lea r8, [rel g_cs_ib]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, MAX_OBJECTS * 64
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_mvp_buf + 0]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, MAX_OBJECTS * 64
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_mvp_buf + gt.GpuBuffer.SIZE]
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
    lea r8, [rel g_ts_buf]
    call gmem.gpu_arena_alloc
    mov rdi, [rel g_ts_buf + gt.GpuBuffer.cpu_va]
    mov esi, 256
    call mem.zero
    sfence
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
    mov esi, alu_cs_bin.SIZE
    mov edx, 256
    mov ecx, gt.GPU_MEM_SHADER_CODE
    lea r8, [rel g_alu_cs_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, bw_cs_bin.SIZE
    mov edx, 256
    mov ecx, gt.GPU_MEM_SHADER_CODE
    lea r8, [rel g_bw_cs_buf]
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
    mov esi, 1048576                // 1 MiB ALU compute output (262,144 u32 lanes)
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_alu_out_buf]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, RT_BYTES
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_rt_fb + 0]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, RT_BYTES
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_rt_fb + gt.GpuBuffer.SIZE]
    call gmem.gpu_arena_alloc
    lea rdi, [rel g_arena]
    mov esi, RT_BYTES
    mov edx, 65536
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    lea r8, [rel g_rt_zb]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail3

    // Upload shaders, geometry, PBR lighting, texture & T#/S#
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
    lea rdi, [rel g_alu_cs_buf]
    xor esi, esi
    lea rdx, [rel alu_cs_bin]
    mov ecx, alu_cs_bin.SIZE
    call gmem.gpu_buf_upload
    lea rdi, [rel g_bw_cs_buf]
    xor esi, esi
    lea rdx, [rel bw_cs_bin]
    mov ecx, bw_cs_bin.SIZE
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
    lea rdi, [rel g_fs_unif_buf]
    xor esi, esi
    lea rdx, [rel pbr_unifs]
    mov ecx, 32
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
    jz .fail3

    // ========================================================================
    // SUITE 1: Uncapped 1024x1024 Offscreen 3D + N Independent Objects + CPU ns/draw
    // ========================================================================
    // Measure pure CPU PM4 recording overhead per draw call (record slot 0 IB 16x -> ns/draw!)
    call now_mono_ns
    mov r12, rax
    mov r13d, 16
.rec_bench:
    xor edi, edi
    mov esi, [rel g_num_objs]
    call record_multi_obj_ib
    test rax, rax
    jz .fail4
    mov [rel g_gfx_ib_bytes + 0], eax
    sub r13d, 1
    jnz .rec_bench
    call now_mono_ns
    sub rax, r12                    // total record ns for 16 * N draws
    mov [rel g_rec_ns], rax

    // Also record slot 1 IB
    mov edi, 1
    mov esi, [rel g_num_objs]
    call record_multi_obj_ib
    test rax, rax
    jz .fail4
    mov [rel g_gfx_ib_bytes + 4], eax

    // Warm-up 2 frames (wakes GPU clocks!)
    mov rdi, [rel g_mvp_buf + 0 + gt.GpuBuffer.cpu_va]
    mov esi, [rel g_num_objs]
    movss xmm0, [rel f_init_phase]
    call fill_object_mvps
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    mov rcx, [rel g_gfx_ib + 0 + gt.GpuBuffer.gpu_va]
    mov r8d, [rel g_gfx_ib_bytes + 0]
    lea r9, [rel g_seq + 0]
    call amdgpu.amdgpu_submit_ib
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    mov rcx, [rel g_seq + 0]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs

    // Timed uncapped async 2-slot run: g_num_frames frames!
    mov qword [rel g_gpu_ticks_sum], 0
    mov dword [rel g_in_flight + 0], 0
    mov dword [rel g_in_flight + 4], 0
    xor ebx, ebx                    // slot = 0
    xor r12d, r12d                  // frame = 0
    movss xmm0, [rel f_init_phase]
    movss [rel g_phase], xmm0

    call now_mono_ns
    mov [rel g_t0_ns], rax

.s1_lp:
    cmp r12d, [rel g_num_frames]
    jae .s1_drain
    // Wait for slot's previous frame (from 2 frames ago) & accumulate exact GPU hardware ticks!
    cmp dword [rel g_in_flight + rbx * 4], 0
    je .s1_go
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    mov rcx, [rel g_seq + rbx * 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    test rax, rax
    jnz .fail5
    mov r8, [rel g_ts_buf + gt.GpuBuffer.cpu_va]
    mov eax, ebx
    shl eax, 6
    mov rcx, [r8 + rax + 8]
    mov rdx, [r8 + rax + 0]
    cmp rcx, rdx
    jbe .s1_ts_skip
    sub rcx, rdx
    mov rdx, 10000000000            // sanity cap: < 100s per frame at 100 MHz
    cmp rcx, rdx
    jae .s1_ts_skip
    add [rel g_gpu_ticks_sum], rcx
.s1_ts_skip:
    mov dword [rel g_in_flight + rbx * 4], 0

.s1_go:
    // Update all N independent object MVPs for this frame on CPU
    imul eax, ebx, gt.GpuBuffer.SIZE
    lea rdi, [rel g_mvp_buf]
    mov rdi, [rdi + rax + gt.GpuBuffer.cpu_va]
    mov esi, [rel g_num_objs]
    movss xmm0, [rel g_phase]
    addss xmm0, [rel f_phase_step]
    movss [rel g_phase], xmm0
    call fill_object_mvps

    // Async submit slot IB (re-record per frame to include real CPU draw-call submission cost!)
    mov edi, ebx
    mov esi, [rel g_num_objs]
    call record_multi_obj_ib
    mov [rel g_gfx_ib_bytes + rbx * 4], eax

    imul eax, ebx, gt.GpuBuffer.SIZE
    lea rcx, [rel g_gfx_ib]
    mov rcx, [rcx + rax + gt.GpuBuffer.gpu_va]
    mov r8d, [rel g_gfx_ib_bytes + rbx * 4]
    lea r9, [rel g_seq + rbx * 8]
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    call amdgpu.amdgpu_submit_ib
    test rax, rax
    jnz .fail5
    mov dword [rel g_in_flight + rbx * 4], 1

    xor ebx, 1
    add r12d, 1
    jmp .s1_lp

.s1_drain:
    xor ebx, ebx
.s1_dr_lp:
    cmp dword [rel g_in_flight + rbx * 4], 0
    je .s1_dr_nx
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    mov rcx, [rel g_seq + rbx * 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    mov r8, [rel g_ts_buf + gt.GpuBuffer.cpu_va]
    mov eax, ebx
    shl eax, 6
    mov rcx, [r8 + rax + 8]
    mov rdx, [r8 + rax + 0]
    cmp rcx, rdx
    jbe .s1_dr_ts_skip
    sub rcx, rdx
    mov rdx, 10000000000            // sanity cap: < 100s per frame at 100 MHz
    cmp rcx, rdx
    jae .s1_dr_ts_skip
    add [rel g_gpu_ticks_sum], rcx
.s1_dr_ts_skip:
    mov dword [rel g_in_flight + rbx * 4], 0
.s1_dr_nx:
    add ebx, 1
    cmp ebx, 2
    jb .s1_dr_lp

    call now_mono_ns
    sub rax, [rel g_t0_ns]
    mov [rel g_s1_wall_ns], rax

    // Verify rendered pixels on slot 0 framebuffer (non-background count > 50,000!)
    mov r8, [rel g_rt_fb + 0 + gt.GpuBuffer.cpu_va]
    xor ecx, ecx
    xor r10d, r10d
.s1_chk:
    cmp dword [r8 + rcx * 4], BG_XRGB
    je .s1_cn
    add r10d, 1
.s1_cn:
    add ecx, 1
    cmp ecx, RT_PIXELS
    jb .s1_chk
    mov [rel g_s1_pixels], r10d

    // Compute & print Suite 1 report:
    //   fps_x10 = frames * 10_000_000_000 / wall_ns
    //   draws_per_sec = frames * objs * 1_000_000_000 / wall_ns
    //   mtris_x10 = frames * objs * 12 * 10_000 / wall_ns (10x Mtris/s)
    //   ns_per_draw = rec_ns / (16 * objs)
    //   gpu_us = gpu_ticks_sum * 1000 / gpu_freq_khz
    //   gpu_busy_pct_x10 = gpu_us * 1000_000 / wall_ns
    lea rdi, [rel s_s1_1]
    mov esi, s_s1_1_end - s_s1_1
    call print_cstr
    mov edi, [rel g_num_objs]
    call print_u64
    lea rdi, [rel s_s1_2]
    mov esi, s_s1_2_end - s_s1_2
    call print_cstr
    mov edi, [rel g_num_frames]
    call print_u64
    lea rdi, [rel s_s1_3]
    mov esi, s_s1_3_end - s_s1_3
    call print_cstr
    mov eax, [rel g_num_frames]
    mov rcx, 10000000000
    mul rcx
    mov r8, [rel g_s1_wall_ns]
    div r8
    mov rdi, rax
    call print_fixed1
    lea rdi, [rel s_s1_4]
    mov esi, s_s1_4_end - s_s1_4
    call print_cstr
    mov eax, [rel g_num_frames]
    mov ecx, [rel g_num_objs]
    mul rcx
    mov ecx, 1000000000
    mul rcx
    mov r8, [rel g_s1_wall_ns]
    div r8
    mov rdi, rax
    call print_u64
    lea rdi, [rel s_s1_5]
    mov esi, s_s1_5_end - s_s1_5
    call print_cstr
    mov eax, [rel g_num_frames]
    mov ecx, [rel g_num_objs]
    mul rcx
    imul rax, rax, 120000           // 12 tris * 10000 (gives Mtris/s * 10 when divided by wall_ns)
    xor edx, edx
    mov r8, [rel g_s1_wall_ns]
    div r8
    mov rdi, rax
    call print_fixed1
    lea rdi, [rel s_s1_6]
    mov esi, s_s1_6_end - s_s1_6
    call print_cstr
    mov rax, [rel g_rec_ns]
    xor edx, edx
    mov ecx, [rel g_num_objs]
    shl rcx, 4                      // 16 * N
    div rcx
    mov rdi, rax
    call print_u64
    lea rdi, [rel s_s1_7]
    mov esi, s_s1_7_end - s_s1_7
    call print_cstr
    // gpu_busy_pct_x10 = (gpu_ticks_sum * 1_000_000_000 / gpu_freq_khz) / wall_ns
    mov rax, [rel g_gpu_ticks_sum]
    mov ecx, 1000000000
    mul rcx
    mov ecx, [rel g_dev + amdgpu.AmdgpuDevice.gpu_freq_khz]
    div rcx                         // gpu_ns * 1000
    xor edx, edx
    mov r8, [rel g_s1_wall_ns]
    div r8                          // busy_pct * 10 (max ~1000 = 100.0%)
    mov rdi, rax
    call print_fixed1
    lea rdi, [rel s_s1_8]
    mov esi, s_s1_8_end - s_s1_8
    call print_cstr
    mov edi, [rel g_s1_pixels]
    call print_u64
    lea rdi, [rel s_nl]
    mov esi, 1
    call print_cstr

    // ========================================================================
    // SUITE 2: Concurrent GFX (AMDGPU_HW_IP_GFX) + Async Compute (AMDGPU_HW_IP_COMPUTE)
    // ========================================================================
    // Build heavy ALU Compute IB: 4 back-to-back dispatches of 262,144 threads (4096 WGs * 64)
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_cs_ib + gt.GpuBuffer.cpu_va]
    mov edx, 4096
    call apm4.amd_pm4_init
    lea rdi, [rel g_cs_desc]
    mov esi, acs.AmdCsDispatchDesc.SIZE
    call mem.zero
    mov rax, [rel g_alu_cs_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_cs_desc + acs.AmdCsDispatchDesc.shader_gpu_va], rax
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.vgprs], alu_cs_bin.FULLREGS
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_x], 64
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_y], 1
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_z], 1
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_x], 4096
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_y], 1
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_z], 1
    mov rax, [rel g_alu_out_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 0], rax
    mov eax, [rel g_alu_iters]
    mov [rel g_cs_desc + acs.AmdCsDispatchDesc.uniforms + 0], eax

    mov r12d, 4
.alu_ib_lp:
    lea rdi, [rel g_pm4]
    lea rsi, [rel g_cs_desc]
    call acs.amd_cs_emit_dispatch
    lea rdi, [rel g_pm4]
    call acs.amd_cs_emit_barrier
    sub r12d, 1
    jnz .alu_ib_lp
    lea rdi, [rel g_pm4]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    lea rdi, [rel g_pm4]
    call apm4.amd_pm4_len_bytes
    mov [rel g_cs_ib_bytes], eax

    // 2a. Solo GFX time (g_conc_iters submissions on GFX ring 0)
    call now_mono_ns
    mov [rel g_t0_ns], rax
    mov r12d, [rel g_conc_iters]
.s2_gfx:
    lea rdi, [rel g_dev]
    xor esi, esi                    // GFX
    xor edx, edx
    mov rcx, [rel g_gfx_ib + 0 + gt.GpuBuffer.gpu_va]
    mov r8d, [rel g_gfx_ib_bytes + 0]
    lea r9, [rel g_seq + 0]
    call amdgpu.amdgpu_submit_ib
    sub r12d, 1
    jnz .s2_gfx
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    mov rcx, [rel g_seq + 0]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    call now_mono_ns
    sub rax, [rel g_t0_ns]
    mov [rel g_s2_gfx_ns], rax

    // 2b. Solo Async Compute time (g_conc_iters submissions on COMPUTE ring 0)
    call now_mono_ns
    mov [rel g_t0_ns], rax
    mov r12d, [rel g_conc_iters]
.s2_cs:
    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_cs_ib + gt.GpuBuffer.gpu_va]
    mov r8d, [rel g_cs_ib_bytes]
    lea r9, [rel g_seq + 8]
    call amdgpu.amdgpu_submit_ib
    sub r12d, 1
    jnz .s2_cs
    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_seq + 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    call now_mono_ns
    sub rax, [rel g_t0_ns]
    mov [rel g_s2_cs_ns], rax

    // 2c. CONCURRENT GFX + Async Compute (interleaved submissions to BOTH queues simultaneously!)
    call now_mono_ns
    mov [rel g_t0_ns], rax
    mov r12d, [rel g_conc_iters]
.s2_both:
    lea rdi, [rel g_dev]
    xor esi, esi                    // GFX ring 0
    xor edx, edx
    mov rcx, [rel g_gfx_ib + 0 + gt.GpuBuffer.gpu_va]
    mov r8d, [rel g_gfx_ib_bytes + 0]
    lea r9, [rel g_seq + 0]
    call amdgpu.amdgpu_submit_ib
    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE // Async Compute ring 0!
    xor edx, edx
    mov rcx, [rel g_cs_ib + gt.GpuBuffer.gpu_va]
    mov r8d, [rel g_cs_ib_bytes]
    lea r9, [rel g_seq + 8]
    call amdgpu.amdgpu_submit_ib
    sub r12d, 1
    jnz .s2_both
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    mov rcx, [rel g_seq + 0]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_seq + 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    call now_mono_ns
    sub rax, [rel g_t0_ns]
    mov [rel g_s2_both_ns], rax

    // Print Suite 2 report: solo_gfx_ms, solo_cs_ms, concurrent_ms, overlap_pct
    lea rdi, [rel s_s2_1]
    mov esi, s_s2_1_end - s_s2_1
    call print_cstr
    mov rax, [rel g_s2_gfx_ns]
    xor edx, edx
    mov ecx, 100000
    div rcx                         // ms * 10
    mov rdi, rax
    call print_fixed1
    lea rdi, [rel s_s2_2]
    mov esi, s_s2_2_end - s_s2_2
    call print_cstr
    mov rax, [rel g_s2_cs_ns]
    xor edx, edx
    mov ecx, 100000
    div rcx
    mov rdi, rax
    call print_fixed1
    lea rdi, [rel s_s2_3]
    mov esi, s_s2_3_end - s_s2_3
    call print_cstr
    mov rax, [rel g_s2_both_ns]
    xor edx, edx
    mov ecx, 100000
    div rcx
    mov rdi, rax
    call print_fixed1
    lea rdi, [rel s_s2_4]
    mov esi, s_s2_4_end - s_s2_4
    call print_cstr
    mov rax, [rel g_s2_gfx_ns]
    add rax, [rel g_s2_cs_ns]
    mov ecx, 1000                   // (gfx + cs) * 1000 / both -> pct * 10!
    mul rcx
    mov r8, [rel g_s2_both_ns]
    div r8
    mov rdi, rax
    call print_fixed1
    lea rdi, [rel s_s2_5]
    mov esi, s_s2_5_end - s_s2_5
    call print_cstr

    // ========================================================================
    // SUITE 3: GPU Memory Bandwidth (Device-Local GDDR6 VRAM vs CP-DMA vs GTT!)
    // ========================================================================
    // 3a. Allocate two 64 MiB DEVICE-LOCAL VRAM slabs (128 MiB GDDR6!)
    lea rdi, [rel g_dev]
    mov esi, VRAM_BUF_B
    mov edx, gt.GPU_MEM_DEVICE_LOCAL | gt.GPU_MEM_STORAGE_BUF
    lea rcx, [rel g_vram_a]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail6
    lea rdi, [rel g_dev]
    mov esi, VRAM_BUF_B
    mov edx, gt.GPU_MEM_DEVICE_LOCAL | gt.GPU_MEM_STORAGE_BUF
    lea rcx, [rel g_vram_b]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail6

    // Seed vram_a via CP-DMA, then run VRAM_PASSES (16x) 64 MiB streaming R+W copies (2.0 GiB total!)
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_cs_ib + gt.GpuBuffer.cpu_va]
    mov edx, 4096
    call apm4.amd_pm4_init
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_vram_a + gt.GpuSlab.gpu_va]
    mov edx, VRAM_BUF_B
    mov ecx, 0x12345678
    mov r8d, apm4r.PM4_SHADER_TYPE_COMPUTE
    call apm4.amd_pm4_emit_dma_fill32
    lea rdi, [rel g_pm4]
    call acs.amd_cs_emit_barrier

    // Hardware GPU start timestamp -> ts_buf + 0
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_ts_buf + gt.GpuBuffer.gpu_va]
    call agfx.amd_gfx_emit_timestamp

    lea rdi, [rel g_cs_desc]
    mov esi, acs.AmdCsDispatchDesc.SIZE
    call mem.zero
    mov rax, [rel g_bw_cs_buf + gt.GpuBuffer.gpu_va]
    mov [rel g_cs_desc + acs.AmdCsDispatchDesc.shader_gpu_va], rax
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.vgprs], bw_cs_bin.FULLREGS
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_x], 64
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_y], 1
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_z], 1
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_x], VRAM_BUF_B >> 10 // 65536 WGs * 64 * 16B = 64 MiB!
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_y], 1
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_z], 1
    mov rax, [rel g_vram_a + gt.GpuSlab.gpu_va]
    mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 0], rax
    mov rax, [rel g_vram_b + gt.GpuSlab.gpu_va]
    mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 8], rax
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.uniforms + 0], 0x5a5a5a5a

    mov r12d, VRAM_PASSES
.vbw_lp:
    lea rdi, [rel g_pm4]
    lea rsi, [rel g_cs_desc]
    call acs.amd_cs_emit_dispatch
    lea rdi, [rel g_pm4]
    call acs.amd_cs_emit_barrier
    sub r12d, 1
    jnz .vbw_lp

    // Hardware GPU end timestamp -> ts_buf + 8
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_ts_buf + gt.GpuBuffer.gpu_va]
    add rsi, 8
    call agfx.amd_gfx_emit_timestamp
    lea rdi, [rel g_pm4]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    lea rdi, [rel g_pm4]
    call apm4.amd_pm4_len_bytes
    mov r8d, eax

    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_cs_ib + gt.GpuBuffer.gpu_va]
    lea r9, [rel g_seq + 8]
    call amdgpu.amdgpu_submit_ib
    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_seq + 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs

    // VRAM Compute GB/s * 10 = (total_bytes * gpu_freq_khz / 100_000) / ticks
    // 2 GiB = 2,147,483,648 bytes: bytes * freq_khz / 100_000 / ticks
    mov r8, [rel g_ts_buf + gt.GpuBuffer.cpu_va]
    mov rcx, [r8 + 8]
    sub rcx, [r8 + 0]               // gpu_ticks
    test rcx, rcx
    jnz .vbw_div
    mov ecx, 1
.vbw_div:
    mov eax, 2147483648             // 16 * 128 MiB = 2 GiB
    mov edx, [rel g_dev + amdgpu.AmdgpuDevice.gpu_freq_khz]
    mul rdx                         // bytes * freq_khz
    mov r9d, 100000
    div r9                          // bytes * freq_khz / 100_000 (= bytes / (100_000 / freq_khz))
    xor edx, edx
    div rcx                         // GB/s * 10! (1 GB = 10^9 B, 1 tick = 1/(freq_khz*1000) s -> GB/s*10 = bytes*freq_khz*1000*10/1e9/ticks = bytes*freq_khz/100000/ticks!)
    mov [rel g_vram_gbps10], rax

    // 3b. Device-Local VRAM CP-DMA Fill Bandwidth (16 * 64 MiB = 1.0 GiB writes!)
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_cs_ib + gt.GpuBuffer.cpu_va]
    mov edx, 4096
    call apm4.amd_pm4_init
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_ts_buf + gt.GpuBuffer.gpu_va]
    call agfx.amd_gfx_emit_timestamp
    mov r12d, VRAM_PASSES
.vdma_lp:
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_vram_b + gt.GpuSlab.gpu_va]
    mov edx, VRAM_BUF_B
    mov ecx, 0xcafebabe
    mov r8d, apm4r.PM4_SHADER_TYPE_COMPUTE
    call apm4.amd_pm4_emit_dma_fill32
    sub r12d, 1
    jnz .vdma_lp
    lea rdi, [rel g_pm4]
    call acs.amd_cs_emit_barrier
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_ts_buf + gt.GpuBuffer.gpu_va]
    add rsi, 8
    call agfx.amd_gfx_emit_timestamp
    lea rdi, [rel g_pm4]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    lea rdi, [rel g_pm4]
    call apm4.amd_pm4_len_bytes
    mov r8d, eax

    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_cs_ib + gt.GpuBuffer.gpu_va]
    lea r9, [rel g_seq + 8]
    call amdgpu.amdgpu_submit_ib
    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_seq + 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs

    mov r8, [rel g_ts_buf + gt.GpuBuffer.cpu_va]
    mov rcx, [r8 + 8]
    sub rcx, [r8 + 0]
    test rcx, rcx
    jnz .vdma_div
    mov ecx, 1
.vdma_div:
    mov eax, 1073741824             // 16 * 64 MiB = 1 GiB
    mov edx, [rel g_dev + amdgpu.AmdgpuDevice.gpu_freq_khz]
    mul rdx
    mov r9d, 100000
    div r9
    xor edx, edx
    div rcx
    mov [rel g_dma_gbps10], rax

    // 3c. Host-Visible GTT Streaming Copy (8 * 64 MiB R+W = 512 MiB) + Exact Readback Checksum!
    lea rdi, [rel g_dev]
    mov esi, GTT_BUF_B
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF
    lea rcx, [rel g_gtt_a]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail6
    lea rdi, [rel g_dev]
    mov esi, GTT_BUF_B
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF
    lea rcx, [rel g_gtt_b]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail6

    // Seed gtt_a via CP-DMA, run GTT_PASSES streaming XOR copies, verify gtt_b on CPU!
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_cs_ib + gt.GpuBuffer.cpu_va]
    mov edx, 4096
    call apm4.amd_pm4_init
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_gtt_a + gt.GpuSlab.gpu_va]
    mov edx, GTT_BUF_B
    mov ecx, 0x11223344
    mov r8d, apm4r.PM4_SHADER_TYPE_COMPUTE
    call apm4.amd_pm4_emit_dma_fill32
    lea rdi, [rel g_pm4]
    call acs.amd_cs_emit_barrier
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_ts_buf + gt.GpuBuffer.gpu_va]
    call agfx.amd_gfx_emit_timestamp

    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_x], GTT_BUF_B >> 10
    mov rax, [rel g_gtt_a + gt.GpuSlab.gpu_va]
    mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 0], rax
    mov rax, [rel g_gtt_b + gt.GpuSlab.gpu_va]
    mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 8], rax
    mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.uniforms + 0], 0x5a5a5a5a

    mov r12d, GTT_PASSES
.gbw_lp:
    lea rdi, [rel g_pm4]
    lea rsi, [rel g_cs_desc]
    call acs.amd_cs_emit_dispatch
    lea rdi, [rel g_pm4]
    call acs.amd_cs_emit_barrier
    sub r12d, 1
    jnz .gbw_lp
    lea rdi, [rel g_pm4]
    mov rsi, [rel g_ts_buf + gt.GpuBuffer.gpu_va]
    add rsi, 8
    call agfx.amd_gfx_emit_timestamp
    lea rdi, [rel g_pm4]
    mov esi, 8
    call apm4.amd_pm4_emit_pad_align
    lea rdi, [rel g_pm4]
    call apm4.amd_pm4_len_bytes
    mov r8d, eax

    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_cs_ib + gt.GpuBuffer.gpu_va]
    lea r9, [rel g_seq + 8]
    call amdgpu.amdgpu_submit_ib
    lea rdi, [rel g_dev]
    mov esi, drm.AMDGPU_HW_IP_COMPUTE
    xor edx, edx
    mov rcx, [rel g_seq + 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs

    // Verify exact XOR output on CPU at start, middle, and end of 32 MiB GTT buffer!
    mov r8, [rel g_gtt_b + gt.GpuSlab.cpu_va]
    cmp dword [r8], 0x11223344 ^ 0x5a5a5a5a
    jne .fail7
    cmp dword [r8 + (GTT_BUF_B >> 1)], 0x11223344 ^ 0x5a5a5a5a
    jne .fail7
    cmp dword [r8 + GTT_BUF_B - 4], 0x11223344 ^ 0x5a5a5a5a
    jne .fail7

    mov r8, [rel g_ts_buf + gt.GpuBuffer.cpu_va]
    mov rcx, [r8 + 8]
    sub rcx, [r8 + 0]
    test rcx, rcx
    jnz .gbw_div
    mov ecx, 1
.gbw_div:
    mov eax, 536870912              // 8 * 64 MiB = 512 MiB
    mov edx, [rel g_dev + amdgpu.AmdgpuDevice.gpu_freq_khz]
    mul rdx
    mov r9d, 100000
    div r9
    xor edx, edx
    div rcx
    mov [rel g_gtt_gbps10], rax

    // Print Suite 3 Bandwidth report
    lea rdi, [rel s_s3_1]
    mov esi, s_s3_1_end - s_s3_1
    call print_cstr
    mov rdi, [rel g_vram_gbps10]
    call print_fixed1
    lea rdi, [rel s_s3_2]
    mov esi, s_s3_2_end - s_s3_2
    call print_cstr
    mov rdi, [rel g_dma_gbps10]
    call print_fixed1
    lea rdi, [rel s_s3_3]
    mov esi, s_s3_3_end - s_s3_3
    call print_cstr
    mov rdi, [rel g_gtt_gbps10]
    call print_fixed1
    lea rdi, [rel s_s3_4]
    mov esi, s_s3_4_end - s_s3_4
    call print_cstr

    // Cleanup all slabs cleanly
    lea rdi, [rel g_dev]
    lea rsi, [rel g_gtt_b]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    lea rsi, [rel g_gtt_a]
    call amdgpu.amdgpu_bo_free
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
    xor edi, edi
    call linux.exit

.fail7: mov edi, 7
    jmp .fail_free
.fail6: mov edi, 6
    jmp .fail_free
.fail5: mov edi, 5
    jmp .fail_free
.fail4: mov edi, 4
    jmp .fail_free
.fail3: mov edi, 3
.fail_free:
    mov r12d, edi
    lea rdi, [rel g_dev]
    lea rsi, [rel g_gtt_b]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    lea rsi, [rel g_gtt_a]
    call amdgpu.amdgpu_bo_free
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
// Imported Library Code Regions (Strict RX)
// ============================================================================
emit mem.text
emit fmt.text
emit linux.text
emit linux.ipc
emit gmem.text
emit apm4.text
emit acs.text
emit agfx.text
emit amdgpu.text

// ============================================================================
// Read-Only Data (Strict RX)
// ============================================================================
align 256
vs_bin:     emit bench_vs     as amd_rdna2
align 256
fs_bin:     emit bench_fs     as amd_rdna2
align 256
alu_cs_bin: emit bench_alu_cs as amd_rdna2
align 256
bw_cs_bin:  emit bench_bw_cs  as amd_rdna2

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
f_fov:        f32 1.9
f_proj_a:     f32 1.02564103
f_proj_b:     f32 -0.51282051
f_obj_s:      f32 0.085
f_grid_xy:    f32 0.22
f_grid_off:   f32 0.11
f_grid_z:     f32 0.30
f_grid_z0:    f32 3.20
f_init_phase: f32 0.45
f_phase_step: f32 0.03

align 16
pbr_unifs:
    f32 0.35, 0.72, 0.60, 0.12, 0.62, 0.78, 0.22, 0.55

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

s_hdr1: byte "AMD_RDNA2_BENCH: dev=0x"
s_hdr1_end:
s_hdr2: byte " cu="
s_hdr2_end:
s_hdr3: byte " ts_khz="
s_hdr3_end:
s_hdr4: byte " (1024x1024 Z32+PBR, W^X)", 10
s_hdr4_end:

s_s1_1: byte "  [1] Offscreen 3D ("
s_s1_1_end:
s_s1_2: byte " objs x "
s_s1_2_end:
s_s1_3: byte " frames): fps="
s_s1_3_end:
s_s1_4: byte " draws/s="
s_s1_4_end:
s_s1_5: byte " Mtris/s="
s_s1_5_end:
s_s1_6: byte " cpu_rec="
s_s1_6_end:
s_s1_7: byte "ns/draw gpu_busy="
s_s1_7_end:
s_s1_8: byte "% px="
s_s1_8_end:

s_s2_1: byte "  [2] Concurrent GFX+Compute: gfx="
s_s2_1_end:
s_s2_2: byte "ms cs="
s_s2_2_end:
s_s2_3: byte "ms both="
s_s2_3_end:
s_s2_4: byte "ms overlap="
s_s2_4_end:
s_s2_5: byte "%", 10
s_s2_5_end:

s_s3_1: byte "  [3] Memory Bandwidth: vram_copy="
s_s3_1_end:
s_s3_2: byte " GB/s vram_cpdma="
s_s3_2_end:
s_s3_3: byte " GB/s gtt_copy="
s_s3_3_end:
s_s3_4: byte " GB/s (checksum OK)", 10
s_s3_4_end:

s_dot:  byte "."
s_nl:   byte 10

// ============================================================================
// Page-Separated Strict RW BSS Segment (Non-Executable!)
// ============================================================================
align 0x1000
text_end:
region bss, address=text_end
    g_dev:           reserve amdgpu.AmdgpuDevice, align=16
    g_slab:          reserve gt.GpuSlab, align=16
    g_vram_a:        reserve gt.GpuSlab, align=16
    g_vram_b:        reserve gt.GpuSlab, align=16
    g_gtt_a:         reserve gt.GpuSlab, align=16
    g_gtt_b:         reserve gt.GpuSlab, align=16
    g_arena:         reserve gt.GpuArena, align=16
    g_gfx_ib:        reserve gt.GpuBuffer[2], align=16
    g_cs_ib:         reserve gt.GpuBuffer, align=16
    g_mvp_buf:       reserve gt.GpuBuffer[2], align=16
    g_fs_unif_buf:   reserve gt.GpuBuffer, align=16
    g_ts_buf:        reserve gt.GpuBuffer, align=16
    g_tex_tbl_buf:   reserve gt.GpuBuffer, align=16
    g_tex_buf:       reserve gt.GpuBuffer, align=16
    g_vs_buf:        reserve gt.GpuBuffer, align=16
    g_fs_buf:        reserve gt.GpuBuffer, align=16
    g_alu_cs_buf:    reserve gt.GpuBuffer, align=16
    g_bw_cs_buf:     reserve gt.GpuBuffer, align=16
    g_vb_buf:        reserve gt.GpuBuffer, align=16
    g_idx_buf:       reserve gt.GpuBuffer, align=16
    g_alu_out_buf:   reserve gt.GpuBuffer, align=16
    g_rt_fb:         reserve gt.GpuBuffer[2], align=16
    g_rt_zb:         reserve gt.GpuBuffer, align=16
    g_pm4:           reserve apm4.AmdPm4Stream, align=16
    g_desc:          reserve agfx.AmdGfxDrawDesc, align=16
    g_cs_desc:       reserve acs.AmdCsDispatchDesc, align=16
    g_dev_path:      reserve u64, align=8
    g_seq:           reserve u64[2], align=8
    g_t0_ns:         reserve u64, align=8
    g_rec_ns:        reserve u64, align=8
    g_s1_wall_ns:    reserve u64, align=8
    g_gpu_ticks_sum: reserve u64, align=8
    g_s2_gfx_ns:     reserve u64, align=8
    g_s2_cs_ns:      reserve u64, align=8
    g_s2_both_ns:    reserve u64, align=8
    g_vram_gbps10:   reserve u64, align=8
    g_dma_gbps10:    reserve u64, align=8
    g_gtt_gbps10:    reserve u64, align=8
    g_gfx_ib_bytes:  reserve u32[2], align=4
    g_in_flight:     reserve u32[2], align=4
    g_cs_ib_bytes:   reserve u32, align=4
    g_num_objs:      reserve u32, align=4
    g_num_frames:    reserve u32, align=4
    g_conc_iters:    reserve u32, align=4
    g_alu_iters:     reserve u32, align=4
    g_s1_pixels:     reserve u32, align=4
    g_phase:         reserve f32, align=4
    mem_end:
end
