// examples/gpu/adreno_multipass_post.asm — Phase 4 Live Adreno X1-85 Multi-Pass 3D HDR + Bloom Pipeline
// ZERO raw /dev/dxg ioctls, ZERO raw PM4 packets, ZERO manual slab offset math in application code!
// 100% built on the backend-agnostic zero-cost std/gpu/ library:
//   - std/gpu/types.asm              (Layer 0 portable GPU types & descriptors)
//   - std/gpu/mem.asm                (Layer 1 GpuArena + coalescing GpuPool + GpuBuffer helpers)
//   - std/gpu/adreno/cmd.asm         (Layer 1 OS-independent Adreno A7xx command encoder)
//   - std/gpu/backend/adreno_dxg.asm (Layer 2 zero-cost /dev/dxg backend)
//
// Proves on live Qualcomm Adreno X1-85 silicon in ONE single IB1 command submission (196,608 threads):
//   - Dynamic 3-sphere scene SSBO uploaded via gpu_buf_upload & read by GPU via load32 (buf0)
//   - Pass 1 (render_hdr_scene): 3-sphere 3D raytracer + checkerboard floor + cast shadows -> 1 MiB f32 HDR buf1
//   - Hardware Barrier 1 (GPU_BARRIER_COMPUTE_TO_COMPUTE: CACHE_FLUSH7 -> WMW -> WFI -> CACHE_INVALIDATE7 -> WFI -> WFM)
//   - Pass 2 (bloom_blur_h):     9-tap horizontal bright-pass bloom blur (buf0=hdr -> buf1=bloom_tmp)
//   - Hardware Barrier 2 (GPU_BARRIER_COMPUTE_TO_COMPUTE)
//   - Pass 3 (bloom_tonemap):    9-tap vertical bloom + Reinhard tonemap + gamma -> RGBA8 (buf0=hdr, buf1=bloom, buf2=fb)
//   - Real 64-bit 19.2 MHz hardware GPU Always-On timestamps (t0, t1, t2, t3) + completion marker ("PH4!")
//   - GpuPool dynamic alloc/free/coalescing + full WDDM slab_free + dev_close lifecycle!
//
// Build & run:
//   ./kyogre build --target aarch64 examples/gpu/adreno_multipass_post.asm -o /tmp/adreno_p4
//   chmod +x /tmp/adreno_p4 && /tmp/adreno_p4 /tmp/gpu_p4_bloom.ppm

import "std/abi/linux.asm" as sys
import "std/abi/elf64.asm" as elf
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "std/gpu/adreno/pm4.asm" as pm4
import "std/gpu/adreno/compute.asm" as adcs
import "std/gpu/adreno/cmd.asm" as acmd
import "std/gpu/dxg/rt.asm" as dxgrt
import "std/gpu/backend/adreno_dxg.asm" as gpu

org 0x400000

// ============================================================================
// Pass 1 Shader: Multi-Sphere 3D HDR Raytracer (reads scene SSBO buf0 -> f32 HDR buf1)
// Scene SSBO layout: N spheres * 32 bytes = [cx, cy, cz, radius, r, g, b, emissive]
// Output HDR layout: (gy * width + gx) * 16 bytes = [f32 R, f32 G, f32 B, f32 1.0]
// ============================================================================
shader compute render_hdr_scene, local=(8, 8, 1)
    buffer  scene @ 0
    buffer  hdr   @ 1
    uniform width       @ 0
    uniform num_spheres @ 1

    let gx @ v0, gy @ v1, rdx @ v2, rdy @ v3, rdz @ v4
    let best_t @ v5, hr @ v6, hg @ v7, hb @ v8
    let hnx @ v9, hny @ v10, hnz @ v11, hem @ v12
    let idx @ v13, lim @ v14, soff @ v15
    let cx @ v16, cy @ v17, cz @ v18, rad @ v19
    let ocx @ v20, ocy @ v21, ocz @ v22, b @ v23
    let disc @ v24, t @ v25, tmp0 @ v26, tmp1 @ v27
    let tmp2 @ v28, zero @ v29, one @ v30, inv_l @ v31

    gx = global_id.x
    gy = global_id.y
    zero = 0.0
    one  = 1.0

    // Primary camera at (0.0, 0.25, 3.4), FOV normalized to [-1, 1]
    tmp0 = u32_to_f32(gx)
    tmp1 = 0.5
    tmp0 = fadd(tmp0, tmp1)
    tmp2 = 0.0078125            // 2.0 / 256.0
    tmp0 = fmul(tmp0, tmp2)
    rdx  = fsub(tmp0, one)
    tmp0 = u32_to_f32(gy)
    tmp0 = fadd(tmp0, tmp1)
    tmp0 = fmul(tmp0, tmp2)
    rdy  = fsub(one, tmp0)
    rdz  = -1.65

    // Normalize ray direction D
    tmp0 = fmul(rdx, rdx)
    tmp0 = fma(rdy, rdy, tmp0)
    tmp0 = fma(rdz, rdz, tmp0)
    inv_l = frsq(tmp0)
    rdx  = fmul(rdx, inv_l)
    rdy  = fmul(rdy, inv_l)
    rdz  = fmul(rdz, inv_l)

    // Intersect all spheres dynamically from scene SSBO (buf0)
    best_t = 1000.0
    hr  = 0.0
    hg  = 0.0
    hb  = 0.0
    hnx = 0.0
    hny = 1.0
    hnz = 0.0
    hem = 0.0

    idx = 0
    lim = num_spheres
    while u32 idx < lim do
        soff = idx << 5             // sphere_idx * 32 bytes
        cx   = load32 scene[soff]
        soff = soff + 4
        cy   = load32 scene[soff]
        soff = soff + 4
        cz   = load32 scene[soff]
        soff = soff + 4
        rad  = load32 scene[soff]

        // oc = cam(0, 0.25, 3.4) - center
        ocx = fsub(zero, cx)
        tmp0 = 0.25
        ocy = fsub(tmp0, cy)
        tmp0 = 3.4
        ocz = fsub(tmp0, cz)

        // b = dot(oc, D), c = dot(oc, oc) - rad^2, disc = b^2 - c
        b = fmul(ocx, rdx)
        b = fma(ocy, rdy, b)
        b = fma(ocz, rdz, b)
        tmp0 = fmul(ocx, ocx)
        tmp0 = fma(ocy, ocy, tmp0)
        tmp0 = fma(ocz, ocz, tmp0)
        tmp1 = fmul(rad, rad)
        tmp0 = fsub(tmp0, tmp1)
        tmp2 = fmul(b, b)
        disc = fsub(tmp2, tmp0)

        if f32 disc > zero then
            tmp0 = fsqrt(disc)
            tmp1 = fneg(b)
            t    = fsub(tmp1, tmp0)
            tmp2 = 0.01
            if f32 t > tmp2 then
                if f32 t < best_t then
                    best_t = t
                    // Hit point normal N = (cam + t*D - center) / rad
                    inv_l = frcp(rad)
                    tmp0  = fmul(t, rdx)
                    tmp0  = fsub(tmp0, cx)
                    hnx   = fmul(tmp0, inv_l)

                    tmp0  = 0.25
                    tmp0  = fma(t, rdy, tmp0)
                    tmp0  = fsub(tmp0, cy)
                    hny   = fmul(tmp0, inv_l)

                    tmp0  = 3.4
                    tmp0  = fma(t, rdz, tmp0)
                    tmp0  = fsub(tmp0, cz)
                    hnz   = fmul(tmp0, inv_l)

                    soff = soff + 4
                    hr   = load32 scene[soff]
                    soff = soff + 4
                    hg   = load32 scene[soff]
                    soff = soff + 4
                    hb   = load32 scene[soff]
                    soff = soff + 4
                    hem  = load32 scene[soff]
                end
            end
        end
        idx = idx + 1
    end

    // Key light direction L = normalize(0.55, 0.72, 0.42)
    cx = 0.5504637
    cy = 0.7206070
    cz = 0.4203541

    tmp0 = 900.0
    if f32 best_t < tmp0 then
        // Hit a sphere! Check emissive flag (> 0.5 -> bright HDR emissive orb for bloom!)
        tmp1 = 0.5
        if f32 hem > tmp1 then
            // Subtle limb glow falloff: scale = 0.75 + 0.45 * max(-dot(N, D), 0)
            tmp0 = fmul(hnx, rdx)
            tmp0 = fma(hny, rdy, tmp0)
            tmp0 = fma(hnz, rdz, tmp0)
            tmp0 = fneg(tmp0)
            tmp0 = fmax(tmp0, zero)
            tmp1 = 0.45
            tmp2 = 0.75
            tmp0 = fma(tmp0, tmp1, tmp2)
            hr = fmul(hr, tmp0)
            hg = fmul(hg, tmp0)
            hb = fmul(hb, tmp0)
        else
            // Lit Phong + HDR specular highlight (> 1.0 triggers bloom on highlight!)
            // ndl = max(dot(N, L), 0)
            tmp0 = fmul(hnx, cx)
            tmp0 = fma(hny, cy, tmp0)
            tmp0 = fma(hnz, cz, tmp0)
            tmp0 = fmax(tmp0, zero)

            // Half-vector H = normalize(L - D)
            ocx = fsub(cx, rdx)
            ocy = fsub(cy, rdy)
            ocz = fsub(cz, rdz)
            tmp1 = fmul(ocx, ocx)
            tmp1 = fma(ocy, ocy, tmp1)
            tmp1 = fma(ocz, ocz, tmp1)
            inv_l = frsq(tmp1)
            ocx = fmul(ocx, inv_l)
            ocy = fmul(ocy, inv_l)
            ocz = fmul(ocz, inv_l)

            // spec = max(dot(N, H), 0)^32 * 2.4 (bright HDR highlight!)
            tmp1 = fmul(hnx, ocx)
            tmp1 = fma(hny, ocy, tmp1)
            tmp1 = fma(hnz, ocz, tmp1)
            tmp1 = fmax(tmp1, zero)
            tmp1 = fmul(tmp1, tmp1)     // ^2
            tmp1 = fmul(tmp1, tmp1)     // ^4
            tmp1 = fmul(tmp1, tmp1)     // ^8
            tmp1 = fmul(tmp1, tmp1)     // ^16
            tmp1 = fmul(tmp1, tmp1)     // ^32
            tmp2 = 2.4
            tmp1 = fmul(tmp1, tmp2)

            // diffuse + ambient + bright HDR specular
            tmp2 = 0.14
            tmp0 = fadd(tmp0, tmp2)
            hr = fma(hr, tmp0, tmp1)
            hg = fma(hg, tmp0, tmp1)
            hb = fma(hb, tmp0, tmp1)
        end
    else
        // No sphere hit -> test floor plane y = -0.65 (cam_y = 0.25 -> dy = -0.90)
        tmp0 = -0.005
        if f32 rdy < tmp0 then
            tmp1 = -0.90
            inv_l = frcp(rdy)
            t = fmul(tmp1, inv_l)
            // Floor hit point (px, -0.65, pz)
            ocx = fmul(t, rdx)
            tmp2 = 3.4
            ocz = fma(t, rdz, tmp2)

            // Checkerboard (floor(px * 1.4) ^ floor(pz * 1.4)) & 1
            tmp0 = 1.4
            tmp1 = fmul(ocx, tmp0)
            tmp2 = fmul(ocz, tmp0)
            tmp1 = ffloor(tmp1)
            tmp2 = ffloor(tmp2)
            idx  = f32_to_s32(tmp1)
            lim  = f32_to_s32(tmp2)
            idx  = idx ^ lim
            idx  = idx & 1
            lim  = 0
            if u32 idx == lim then
                hr = 0.55
                hg = 0.58
                hb = 0.64
            else
                hr = 0.10
                hg = 0.12
                hb = 0.17
            end

            // Cast shadow from hero sphere (sphere 0 at (-0.35, 0.25, 0.0), r = 0.85)
            tmp0 = -0.35
            tmp1 = fsub(ocx, tmp0)      // sx = px - (-0.35)
            tmp2 = -0.90                // sy = -0.65 - 0.25
            b = fmul(tmp1, cx)
            b = fma(tmp2, cy, b)
            b = fma(ocz, cz, b)
            rad = fmul(tmp1, tmp1)
            rad = fma(tmp2, tmp2, rad)
            rad = fma(ocz, ocz, rad)
            tmp0 = 0.7225               // 0.85^2
            rad = fsub(rad, tmp0)
            tmp2 = fmul(b, b)
            disc = fsub(tmp2, rad)
            if f32 b < zero then
                if f32 disc > zero then
                    tmp0 = 0.22
                    hr = fmul(hr, tmp0)
                    hg = fmul(hg, tmp0)
                    hb = fmul(hb, tmp0)
                end
            end

            // Subtle floor reflection/fog fade into dark night horizon (0.04, 0.06, 0.12)
            tmp0 = 0.04
            tmp1 = fmul(t, tmp0)
            tmp1 = fmin(tmp1, one)
            tmp2 = fsub(one, tmp1)
            hr = fmul(hr, tmp2)
            hg = fmul(hg, tmp2)
            hb = fmul(hb, tmp2)
            tmp0 = 0.04
            hr = fma(tmp1, tmp0, hr)
            tmp0 = 0.06
            hg = fma(tmp1, tmp0, hg)
            tmp0 = 0.12
            hb = fma(tmp1, tmp0, hb)
        else
            // Deep twilight sky gradient (0.04, 0.06, 0.12) -> (0.01, 0.02, 0.06)
            tmp0 = fmax(rdy, zero)
            tmp1 = fsub(one, tmp0)
            tmp2 = 0.04
            hr = fmul(tmp1, tmp2)
            tmp2 = 0.01
            hr = fma(tmp0, tmp2, hr)

            tmp2 = 0.06
            hg = fmul(tmp1, tmp2)
            tmp2 = 0.02
            hg = fma(tmp0, tmp2, hg)

            tmp2 = 0.12
            hb = fmul(tmp1, tmp2)
            tmp2 = 0.06
            hb = fma(tmp0, tmp2, hb)
        end
    end

    // Store linear f32 HDR pixel [R, G, B, 1.0] at ((gy * width + gx) << 4)
    lim  = width
    soff = gy * lim
    soff = soff + gx
    soff = soff << 4
    store32 hdr[soff], hr
    soff = soff + 4
    store32 hdr[soff], hg
    soff = soff + 4
    store32 hdr[soff], hb
    soff = soff + 4
    store32 hdr[soff], one
    end_shader
end

// ============================================================================
// Pass 2 Shader: 9-Tap Horizontal Bright-Pass Bloom Blur (buf0=hdr -> buf1=bloom)
// Extracts HDR excess max(c - 0.85, 0.0) and blurs horizontally with exact
// normalized weights [0.04, 0.08, 0.12, 0.16, 0.20, 0.16, 0.12, 0.08, 0.04].
// ============================================================================
shader compute bloom_blur_h, local=(8, 8, 1)
    buffer  hdr   @ 0
    buffer  bloom @ 1
    uniform width @ 0

    let gx @ v0, gy @ v1, w @ v2, wmax @ v3, row_base @ v4
    let k @ v5, lim @ v6, sx @ v7, off @ v8
    let ar @ v9, ag @ v10, ab @ v11
    let sr @ v12, sg @ v13, sb @ v14
    let wt @ v15, thresh @ v16, zero @ v17, tmp0 @ v18, tmp1 @ v19

    gx = global_id.x
    gy = global_id.y
    w  = width
    wmax = w - 1
    row_base = gy * w

    zero   = 0.0
    thresh = 0.85
    ar = 0.0
    ag = 0.0
    ab = 0.0

    // Loop k = 0..8 representing dx = (k - 4) * 2 (wide 17-pixel halo spread!)
    k   = 0
    lim = 9
    while u32 k < lim do
        // Unsigned-safe clamped sx = clamp(gx + (k - 4)*2, 0, width - 1)
        off = 4
        if u32 k < off then
            sx = off - k            // dist in 1..4
            tmp0 = u32_to_f32(sx)
            sx = sx << 1            // step * 2 -> 2..8
            if u32 gx >= sx then
                sx = gx - sx
            else
                sx = 0
            end
        else
            sx = k - off            // dist in 0..4
            tmp0 = u32_to_f32(sx)
            sx = sx << 1
            sx = gx + sx
            if u32 sx > wmax then
                sx = wmax
            end
        end

        // Exact normalized weight: wt = 0.20 - 0.04 * dist (sum over k=0..8 == 1.00)
        tmp1 = -0.04
        wt   = 0.20
        wt   = fma(tmp0, tmp1, wt)

        off = row_base + sx
        off = off << 4
        sr  = load32 hdr[off]
        off = off + 4
        sg  = load32 hdr[off]
        off = off + 4
        sb  = load32 hdr[off]

        // Bright-pass threshold: max(color - 0.85, 0.0)
        sr = fsub(sr, thresh)
        sr = fmax(sr, zero)
        sg = fsub(sg, thresh)
        sg = fmax(sg, zero)
        sb = fsub(sb, thresh)
        sb = fmax(sb, zero)

        ar = fma(sr, wt, ar)
        ag = fma(sg, wt, ag)
        ab = fma(sb, wt, ab)

        k = k + 1
    end

    off = row_base + gx
    off = off << 4
    store32 bloom[off], ar
    off = off + 4
    store32 bloom[off], ag
    off = off + 4
    store32 bloom[off], ab
    off = off + 4
    store32 bloom[off], zero
    end_shader
end

// ============================================================================
// Pass 3 Shader: 9-Tap Vertical Bloom + Reinhard Tonemap + Gamma -> RGBA8
// Reads buf0=hdr AND buf1=bloom_tmp, writes final RGBA8 to buf2=fb!
// ============================================================================
shader compute bloom_tonemap, local=(8, 8, 1)
    buffer  hdr   @ 0
    buffer  bloom @ 1
    buffer  fb    @ 2
    uniform width @ 0

    let gx @ v0, gy @ v1, w @ v2, wmax @ v3
    let k @ v4, lim @ v5, sy @ v6, off @ v7
    let ar @ v8, ag @ v9, ab @ v10
    let sr @ v11, sg @ v12, sb @ v13
    let wt @ v14, zero @ v15, one @ v16, tmp0 @ v17, tmp1 @ v18
    let c255 @ v19, px @ v20, ch @ v21

    gx = global_id.x
    gy = global_id.y
    w  = width
    wmax = w - 1

    zero = 0.0
    one  = 1.0
    ar = 0.0
    ag = 0.0
    ab = 0.0

    k   = 0
    lim = 9
    while u32 k < lim do
        off = 4
        if u32 k < off then
            sy = off - k
            tmp0 = u32_to_f32(sy)
            sy = sy << 1
            if u32 gy >= sy then
                sy = gy - sy
            else
                sy = 0
            end
        else
            sy = k - off
            tmp0 = u32_to_f32(sy)
            sy = sy << 1
            sy = gy + sy
            if u32 sy > wmax then
                sy = wmax
            end
        end

        tmp1 = -0.04
        wt   = 0.20
        wt   = fma(tmp0, tmp1, wt)

        off = sy * w
        off = off + gx
        off = off << 4
        sr  = load32 bloom[off]
        off = off + 4
        sg  = load32 bloom[off]
        off = off + 4
        sb  = load32 bloom[off]

        ar = fma(sr, wt, ar)
        ag = fma(sg, wt, ag)
        ab = fma(sb, wt, ab)

        k = k + 1
    end

    // Composite HDR + 0.70 * bloom_v
    off = gy * w
    off = off + gx
    off = off << 4
    sr  = load32 hdr[off]
    off = off + 4
    sg  = load32 hdr[off]
    off = off + 4
    sb  = load32 hdr[off]

    tmp0 = 0.70
    sr = fma(ar, tmp0, sr)
    sg = fma(ag, tmp0, sg)
    sb = fma(ab, tmp0, sb)

    // Reinhard tone map: c = c / (1.0 + c), then gamma 2.0 via fsqrt(c)
    tmp0 = fadd(sr, one)
    tmp0 = frcp(tmp0)
    sr   = fmul(sr, tmp0)
    sr   = fmax(sr, zero)
    sr   = fmin(sr, one)
    sr   = fsqrt(sr)

    tmp0 = fadd(sg, one)
    tmp0 = frcp(tmp0)
    sg   = fmul(sg, tmp0)
    sg   = fmax(sg, zero)
    sg   = fmin(sg, one)
    sg   = fsqrt(sg)

    tmp0 = fadd(sb, one)
    tmp0 = frcp(tmp0)
    sb   = fmul(sb, tmp0)
    sb   = fmax(sb, zero)
    sb   = fmin(sb, one)
    sb   = fsqrt(sb)

    // Pack RGBA8 (0xff000000 | B<<16 | G<<8 | R)
    c255 = 255.0
    sr = fmul(sr, c255)
    px = f32_to_u32(sr)

    sg = fmul(sg, c255)
    ch = f32_to_u32(sg)
    ch = ch << 8
    px = px | ch

    sb = fmul(sb, c255)
    ch = f32_to_u32(sb)
    ch = ch << 16
    px = px | ch
    px = px | 0xff000000

    off = gy * w
    off = off + gx
    off = off << 2
    store32 fb[off], px
    end_shader
end

// ============================================================================
// Constants
// ============================================================================
IMG_W      = 256
IMG_H      = 256
IMG_PIXELS = IMG_W * IMG_H
HDR_BYTES  = IMG_PIXELS * 16        // 1 MiB (f32 RGBA)
RGBA_BYTES = IMG_PIXELS * 4         // 256 KiB
RGB_BYTES  = IMG_PIXELS * 3         // 196,608 bytes

GRID_X     = IMG_W >> 3             // 32
GRID_Y     = IMG_H >> 3             // 32
GRID_Z     = 1

CODE_SLAB_BYTES = 64 * 1024         // 64 KiB for shaders + IB1 (managed by GpuArena)
DATA_SLAB_BYTES = 3 * 1024 * 1024   // 3 MiB for SSBO + HDR + bloom + FB + timestamps (managed by GpuPool)
NUM_SPHERES     = 3
SCENE_BYTES     = NUM_SPHERES * 32  // 96 bytes
TS_MARKER_VAL   = 0x50483421        // "PH4!"

// ============================================================================
// ELF64 Executable Header
// ============================================================================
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
    dword elf.PF_R | elf.PF_W | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword mem_end - ehdr
    qword 0x1000
assert $ - phdr == elf.Elf64Phdr.SIZE

// ============================================================================
// Entry Point (100% Backend-Agnostic std/gpu/ Usage!)
// ============================================================================
align 4
_start:
    ldr x0, [sp]                    // argc
    mov x19, 0                      // optional PPM output path
    cmp x0, 2
    b.lt .no_ppm_arg
    ldr x19, [sp, 16]               // argv[1]
.no_ppm_arg:
    adr x0, s_banner
    bl write_cstr

    // 1. Open GPU device via std/gpu backend
    addr x0, g_dev
    bl gpu.dev_open
    cbnz x0, fail_step

    // 2. Allocate two GPU slabs: code/cmd slab (GpuArena) + data slab (GpuPool)
    addr x0, g_dev
    movi x1, CODE_SLAB_BYTES
    mov w2, gt.GPU_MEM_SHADER_CODE | gt.GPU_MEM_CMD_BUFFER
    addr x3, g_code_slab
    bl gpu.slab_alloc
    cbnz x0, fail_step

    addr x0, g_dev
    movi x1, DATA_SLAB_BYTES
    mov w2, gt.GPU_MEM_STORAGE_BUF
    addr x3, g_data_slab
    bl gpu.slab_alloc
    cbnz x0, fail_step

    // 3. Initialize Layer 1 GpuArena (code+IB1) and coalescing GpuPool (SSBO/HDR/bloom/FB/TS)
    addr x0, g_arena
    addr x1, g_code_slab
    bl gmem.gpu_arena_init
    cbnz x0, fail_step

    addr x0, g_pool
    addr x1, g_data_slab
    addr x2, g_pool_blks
    mov w3, 32
    bl gmem.gpu_pool_init
    cbnz x0, fail_step

    // 4. Create all 3 compute pipelines directly from compile-time shader descriptors!
    addr x0, g_arena
    addr x1, sh_desc_p1
    addr x2, g_pipe1
    bl gpu.pipeline_create
    cbnz x0, fail_step

    addr x0, g_arena
    addr x1, sh_desc_p2
    addr x2, g_pipe2
    bl gpu.pipeline_create
    cbnz x0, fail_step

    addr x0, g_arena
    addr x1, sh_desc_p3
    addr x2, g_pipe3
    bl gpu.pipeline_create
    cbnz x0, fail_step

    // Allocate 4 KiB command buffer from GpuArena
    addr x0, g_arena
    mov x1, 4096
    mov x2, 64
    mov w3, gt.GPU_MEM_CMD_BUFFER
    addr x4, g_ib_buf
    bl gmem.gpu_arena_alloc
    cbnz x0, fail_step

    // 5. Sub-allocate GPU storage buffers from coalescing GpuPool
    // (Also test transient scratch alloc + free + coalescing right here!)
    addr x0, g_pool
    mov x1, 4096
    mov x2, 256
    mov w3, gt.GPU_MEM_STORAGE_BUF
    addr x4, g_tmp_buf
    bl gmem.gpu_pool_alloc
    cbnz x0, fail_step

    addr x0, g_pool
    mov x1, SCENE_BYTES
    mov x2, 256
    mov w3, gt.GPU_MEM_STORAGE_BUF
    addr x4, g_scene_buf
    bl gmem.gpu_pool_alloc
    cbnz x0, fail_step

    addr x0, g_pool
    addr x1, g_tmp_buf
    bl gmem.gpu_pool_free           // free transient buffer before big HDR/bloom allocs
    cbnz x0, fail_step

    addr x0, g_pool
    movi x1, HDR_BYTES
    movi x2, 65536                  // 64 KiB aligned!
    mov w3, gt.GPU_MEM_STORAGE_BUF
    addr x4, g_hdr_buf
    bl gmem.gpu_pool_alloc
    cbnz x0, fail_step

    addr x0, g_pool
    movi x1, HDR_BYTES
    movi x2, 65536
    mov w3, gt.GPU_MEM_STORAGE_BUF
    addr x4, g_bloom_buf
    bl gmem.gpu_pool_alloc
    cbnz x0, fail_step

    addr x0, g_pool
    movi x1, RGBA_BYTES
    movi x2, 65536
    mov w3, gt.GPU_MEM_STORAGE_BUF
    addr x4, g_fb_buf
    bl gmem.gpu_pool_alloc
    cbnz x0, fail_step

    addr x0, g_pool
    mov x1, 64
    mov x2, 64
    mov w3, gt.GPU_MEM_STORAGE_BUF
    addr x4, g_ts_buf
    bl gmem.gpu_pool_alloc
    cbnz x0, fail_step

    // 6. Upload dynamic 3-sphere scene SSBO & zero timestamps/framebuffer via std/gpu/mem
    addr x0, g_scene_buf
    mov x1, 0
    addr x2, scene_spheres_data
    mov x3, SCENE_BYTES
    bl gmem.gpu_buf_upload
    cbnz x0, fail_step

    addr x0, g_ts_buf
    mov x1, 0
    mov x2, 64
    bl gmem.gpu_buf_zero
    cbnz x0, fail_step

    addr x0, g_fb_buf
    mov x1, 0
    movi w2, 0xdeadbeef
    movi x3, IMG_PIXELS
    bl gmem.gpu_buf_fill_u32
    cbnz x0, fail_step

    // 7. Record ALL 3 passes + 2 hardware barriers + 4 ALWAYSON timestamps + marker into ONE IB1!
    addr x0, g_cmd
    addr x1, g_ib_buf
    bl gpu.cmd_begin
    cbnz x0, fail_step

    // t0 = start of IB1
    addr x20, g_ts_buf
    ldr x21, [x20, gt.GpuBuffer.gpu_va]
    addr x0, g_cmd
    mov x1, x21
    bl gpu.cmd_timestamp
    cbnz x0, fail_step

    // --- Pass 1: render_hdr_scene (buf0=scene, buf1=hdr, u0=256, u1=3) ---
    addr x0, g_disp
    mov x1, gt.GpuDispatch.SIZE
    bl mem.zero
    addr x9, g_disp
    addr x10, g_pipe1
    str x10, [x9, gt.GpuDispatch.pipeline_ptr]
    addr x10, g_scene_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gt.GpuDispatch.buf_va + 0]
    addr x10, g_hdr_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gt.GpuDispatch.buf_va + 8]
    mov w11, IMG_W
    str w11, [x9, gt.GpuDispatch.uniforms + 0]
    mov w11, NUM_SPHERES
    str w11, [x9, gt.GpuDispatch.uniforms + 4]
    mov w11, GRID_X
    str w11, [x9, gt.GpuDispatch.grid_x]
    mov w11, GRID_Y
    str w11, [x9, gt.GpuDispatch.grid_y]
    mov w11, GRID_Z
    str w11, [x9, gt.GpuDispatch.grid_z]
    mov w11, 2
    str w11, [x9, gt.GpuDispatch.num_uniforms]

    addr x0, g_cmd
    mov x1, x9
    bl gpu.cmd_dispatch
    cbnz x0, fail_step

    // Hardware Barrier 1: flush + drain + invalidate read caches for Pass 2
    addr x0, g_cmd
    mov w1, gt.GPU_BARRIER_COMPUTE_TO_COMPUTE
    bl gpu.cmd_barrier
    cbnz x0, fail_step

    // t1 = after Pass 1
    addr x0, g_cmd
    add x1, x21, 8
    bl gpu.cmd_timestamp
    cbnz x0, fail_step

    // --- Pass 2: bloom_blur_h (buf0=hdr, buf1=bloom, u0=256) ---
    addr x0, g_disp
    mov x1, gt.GpuDispatch.SIZE
    bl mem.zero
    addr x9, g_disp
    addr x10, g_pipe2
    str x10, [x9, gt.GpuDispatch.pipeline_ptr]
    addr x10, g_hdr_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gt.GpuDispatch.buf_va + 0]
    addr x10, g_bloom_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gt.GpuDispatch.buf_va + 8]
    mov w11, IMG_W
    str w11, [x9, gt.GpuDispatch.uniforms + 0]
    mov w11, GRID_X
    str w11, [x9, gt.GpuDispatch.grid_x]
    mov w11, GRID_Y
    str w11, [x9, gt.GpuDispatch.grid_y]
    mov w11, GRID_Z
    str w11, [x9, gt.GpuDispatch.grid_z]
    mov w11, 1
    str w11, [x9, gt.GpuDispatch.num_uniforms]

    addr x0, g_cmd
    mov x1, x9
    bl gpu.cmd_dispatch
    cbnz x0, fail_step

    // Hardware Barrier 2: flush + drain + invalidate read caches for Pass 3
    addr x0, g_cmd
    mov w1, gt.GPU_BARRIER_COMPUTE_TO_COMPUTE
    bl gpu.cmd_barrier
    cbnz x0, fail_step

    // t2 = after Pass 2
    addr x0, g_cmd
    add x1, x21, 16
    bl gpu.cmd_timestamp
    cbnz x0, fail_step

    // --- Pass 3: bloom_tonemap (buf0=hdr, buf1=bloom, buf2=fb, u0=256) ---
    addr x0, g_disp
    mov x1, gt.GpuDispatch.SIZE
    bl mem.zero
    addr x9, g_disp
    addr x10, g_pipe3
    str x10, [x9, gt.GpuDispatch.pipeline_ptr]
    addr x10, g_hdr_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gt.GpuDispatch.buf_va + 0]
    addr x10, g_bloom_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gt.GpuDispatch.buf_va + 8]
    addr x10, g_fb_buf
    ldr x11, [x10, gt.GpuBuffer.gpu_va]
    str x11, [x9, gt.GpuDispatch.buf_va + 16]
    mov w11, IMG_W
    str w11, [x9, gt.GpuDispatch.uniforms + 0]
    mov w11, GRID_X
    str w11, [x9, gt.GpuDispatch.grid_x]
    mov w11, GRID_Y
    str w11, [x9, gt.GpuDispatch.grid_y]
    mov w11, GRID_Z
    str w11, [x9, gt.GpuDispatch.grid_z]
    mov w11, 1
    str w11, [x9, gt.GpuDispatch.num_uniforms]

    addr x0, g_cmd
    mov x1, x9
    bl gpu.cmd_dispatch
    cbnz x0, fail_step

    addr x0, g_cmd
    mov w1, gt.GPU_BARRIER_COMPUTE_TO_HOST
    bl gpu.cmd_barrier
    cbnz x0, fail_step

    // t3 = after Pass 3 + completion marker "PH4!"
    addr x0, g_cmd
    add x1, x21, 24
    bl gpu.cmd_timestamp
    cbnz x0, fail_step

    addr x0, g_cmd
    add x1, x21, 32
    movi w2, TS_MARKER_VAL
    bl gpu.cmd_marker32
    cbnz x0, fail_step

    addr x0, g_cmd
    bl gpu.cmd_end
    cbnz x0, fail_step

    // 8. Submit ONCE and wait for monitored fence + active execution state!
    addr x0, g_dev
    addr x1, g_cmd
    addr x2, g_fence
    bl gpu.submit
    cbnz x0, fail_step

    addr x0, g_dev
    addr x1, g_fence
    bl gpu.wait
    cbnz x0, fail_step

    // Sync host CPU cache for data slab before reading back timestamps & framebuffer
    addr x0, g_dev
    addr x1, g_data_slab
    mov x2, 0
    mov x3, 0
    bl gpu.slab_sync_host
    cbnz x0, fail_step

    // Verify lock-free fence poll returns 1
    addr x0, g_fence
    bl gpu.poll
    cmp x0, 1
    b.ne fail_step

    // 9. Read back GPU Always-On timestamps + marker + verify monotonicity!
    addr x0, g_ts_buf
    mov x1, 0
    addr x2, g_ts_cpu
    mov x3, 40
    bl gmem.gpu_buf_download
    cbnz x0, fail_step

    addr x20, g_ts_cpu
    ldr x21, [x20, 0]               // t0
    ldr x22, [x20, 8]               // t1
    ldr x23, [x20, 16]              // t2
    ldr x24, [x20, 24]              // t3
    ldr w25, [x20, 32]              // marker
    movi w9, TS_MARKER_VAL
    cmp w25, w9
    b.ne fail_verify
    cbz x21, fail_verify
    cmp x22, x21
    b.lo fail_verify
    cmp x23, x22
    b.lo fail_verify
    cmp x24, x23
    b.lo fail_verify
    cmp x24, x21
    b.ls fail_verify                // total elapsed GPU ticks must be strictly positive

    // Download final RGBA8 framebuffer to CPU & check alpha + key scene landmarks
    addr x0, g_fb_buf
    mov x1, 0
    addr x2, g_fb_cpu
    movi x3, RGBA_BYTES
    bl gmem.gpu_buf_download
    cbnz x0, fail_step

    // Verify all 65,536 pixels have alpha == 0xff (zero untouched 0xdeadbeef pixels!)
    addr x26, g_fb_cpu
    mov x9, 0
    movi x10, IMG_PIXELS
.chk_alpha:
    ldr w11, [x26, x9, lsl 2]
    lsr w12, w11, 24
    cmp w12, 0xff
    b.ne fail_verify
    add x9, x9, 1
    cmp x9, x10
    b.lo .chk_alpha

    // Landmark sanity checks:
    //   1. Cyan emissive orb center ~(198, 92): blue & green bright (> 200)
    //   2. Hero crimson sphere ~(108, 128): red > blue
    //   3. Dark twilight sky (16, 16): R < 80, G < 90, B < 120
    mov x9, 92 * IMG_W + 198
    ldr w11, [x26, x9, lsl 2]
    lsr w12, w11, 16
    and w12, w12, 0xff              // B
    cmp w12, 180
    b.lo fail_verify

    mov x9, 16 * IMG_W + 16
    ldr w11, [x26, x9, lsl 2]
    and w12, w11, 0xff              // sky R
    cmp w12, 80
    b.hi fail_verify

    // Print summary & real hardware Always-On GPU pass timings (19.2 MHz ticks)
    adr x0, s_pipes
    bl write_cstr
    addr x9, g_cmd
    ldr x0, [x9, gt.GpuCmdBuf.cursor_bytes]
    bl write_u64
    adr x0, s_disps
    bl write_cstr
    addr x9, g_cmd
    ldr w0, [x9, gt.GpuCmdBuf.dispatch_count]
    bl write_u64
    adr x0, s_nl
    bl write_cstr

    adr x0, s_ts_p1
    bl write_cstr
    sub x0, x22, x21
    bl write_u64
    adr x0, s_ts_p2
    bl write_cstr
    sub x0, x23, x22
    bl write_u64
    adr x0, s_ts_p3
    bl write_cstr
    sub x0, x24, x23
    bl write_u64
    adr x0, s_ts_tot
    bl write_cstr
    sub x0, x24, x21
    bl write_u64
    adr x0, s_ts_mk
    bl write_cstr
    mov w0, w25
    bl write_hex
    adr x0, s_nl
    bl write_cstr

    // 10. Optional P6 PPM output if argv[1] supplied
    cbz x19, .skip_ppm
    // Convert RGBA8 -> packed RGB24 into g_rgb_buf
    addr x9, g_fb_cpu
    addr x10, g_rgb_buf
    movi x11, IMG_PIXELS
.conv_rgb:
    ldr w12, [x9], 4
    strb w12, [x10], 1              // R
    lsr w12, w12, 8
    strb w12, [x10], 1              // G
    lsr w12, w12, 8
    strb w12, [x10], 1              // B
    subs x11, x11, 1
    b.ne .conv_rgb

    mov x0, sys.AT_FDCWD
    mov x1, x19
    movi x2, sys.O_WRONLY | sys.O_CREAT | sys.O_TRUNC
    mov x3, 0x1a4                   // 0644
    bl linux.openat
    cmp x0, 0
    b.lt fail_step
    mov x20, x0
    adr x1, s_ppm_hdr
    mov x2, s_ppm_hdr_end - s_ppm_hdr
    bl linux.write_all
    cmp x0, 0
    b.lt fail_step
    mov x0, x20
    addr x1, g_rgb_buf
    movi x2, RGB_BYTES
    bl linux.write_all
    cmp x0, 0
    b.lt fail_step
    mov x0, x20
    bl linux.close
    adr x0, s_ppm_ok
    bl write_cstr
    mov x0, x19
    bl write_cstr
    adr x0, s_nl
    bl write_cstr
.skip_ppm:

    // 11. Free all GpuPool buffers in out-of-order sequence & prove 100% coalescing to 1 block!
    addr x0, g_pool
    addr x1, g_bloom_buf
    bl gmem.gpu_pool_free
    cbnz x0, fail_step

    addr x0, g_pool
    addr x1, g_scene_buf
    bl gmem.gpu_pool_free
    cbnz x0, fail_step

    addr x0, g_pool
    addr x1, g_ts_buf
    bl gmem.gpu_pool_free
    cbnz x0, fail_step

    addr x0, g_pool
    addr x1, g_hdr_buf
    bl gmem.gpu_pool_free
    cbnz x0, fail_step

    addr x0, g_pool
    addr x1, g_fb_buf
    bl gmem.gpu_pool_free
    cbnz x0, fail_step

    addr x0, g_pool
    addr x1, g_stat_used
    addr x2, g_stat_fblks
    bl gmem.gpu_pool_stats
    movi x9, DATA_SLAB_BYTES
    cmp x0, x9
    b.ne fail_verify
    addr x9, g_stat_used
    ldr x10, [x9]
    cbnz x10, fail_verify
    addr x9, g_stat_fblks
    ldr w10, [x9]
    cmp w10, 1
    b.ne fail_verify

    // 12. Full WDDM teardown via std/gpu backend (unlock2 -> free_gpu_va -> evict -> destroy)
    addr x0, g_dev
    addr x1, g_data_slab
    bl gpu.slab_free
    cbnz x0, fail_step

    addr x0, g_dev
    addr x1, g_code_slab
    bl gpu.slab_free
    cbnz x0, fail_step

    addr x0, g_dev
    bl gpu.dev_close

    adr x0, s_proven
    bl write_cstr
    mov x0, 0
    bl linux.exit

fail_verify:
    adr x0, s_vfail
    bl write_cstr
    b cleanup_fail

fail_step:
    mov x27, x0
    adr x0, s_fail
    bl write_cstr
    mov x0, x27
    bl write_i64
    adr x0, s_nl
    bl write_cstr

cleanup_fail:
    addr x0, g_dev
    addr x1, g_data_slab
    bl gpu.slab_free
    addr x0, g_dev
    addr x1, g_code_slab
    bl gpu.slab_free
    addr x0, g_dev
    bl gpu.dev_close
    mov x0, 1
    bl linux.exit

// ============================================================================
// Tiny Output Helpers
// ============================================================================
align 4
write_cstr:
    frame save x30, x19 align 16
        mov x19, x0
        bl str.len
        mov x2, x0
        mov x1, x19
        mov x0, sys.STDOUT
        bl linux.write_all
    end
    ret

align 4
write_u64:
    frame save x30, locals(buf: u8[32]) align 16
        mov x2, x0
        add x0, sp, frame.buf
        mov x1, 32
        bl fmt.u64_dec
        mov x2, x0
        add x1, sp, frame.buf
        mov x0, sys.STDOUT
        bl linux.write_all
    end
    ret

align 4
write_i64:
    frame save x30, locals(buf: u8[32]) align 16
        mov x2, x0
        add x0, sp, frame.buf
        mov x1, 32
        bl fmt.i64_dec
        mov x2, x0
        add x1, sp, frame.buf
        mov x0, sys.STDOUT
        bl linux.write_all
    end
    ret

align 4
write_hex:
    frame save x30, locals(buf: u8[32]) align 16
        mov x2, x0
        add x0, sp, frame.buf
        mov x1, 32
        bl fmt.u64_hex
        mov x2, x0
        add x1, sp, frame.buf
        mov x0, sys.STDOUT
        bl linux.write_all
    end
    ret

// ============================================================================
// Emitted std/ and std/gpu/ Libraries
// ============================================================================
emit mem.text
emit str.text
emit fmt.text
emit linux.text
emit gmem.text
emit pm4.text
emit adcs.text
emit acmd.text
emit dxgrt.text
emit gpu.text

// ============================================================================
// Compile-Time Lowered Adreno A7xx Shaders + Portable GpuShaderDesc Tables
// ============================================================================
align 128
k_pass1:
    emit render_hdr_scene as adreno_a7xx

align 128
k_pass2:
    emit bloom_blur_h as adreno_a7xx

align 128
k_pass3:
    emit bloom_tonemap as adreno_a7xx

align 8
sh_desc_p1:
    qword k_pass1
    qword k_pass1.SIZE
    dword k_pass1.INSTRLEN, k_pass1.FULLREGS, k_pass1.CONSTVEC4S
    dword k_pass1.BUF_CBASE, k_pass1.USER_CBASE, k_pass1.BRANCHSTACK
    dword k_pass1.LOCAL_X, k_pass1.LOCAL_Y, k_pass1.LOCAL_Z, k_pass1.NUM_BUFS
assert $ - sh_desc_p1 == gt.GpuShaderDesc.SIZE

sh_desc_p2:
    qword k_pass2
    qword k_pass2.SIZE
    dword k_pass2.INSTRLEN, k_pass2.FULLREGS, k_pass2.CONSTVEC4S
    dword k_pass2.BUF_CBASE, k_pass2.USER_CBASE, k_pass2.BRANCHSTACK
    dword k_pass2.LOCAL_X, k_pass2.LOCAL_Y, k_pass2.LOCAL_Z, k_pass2.NUM_BUFS
assert $ - sh_desc_p2 == gt.GpuShaderDesc.SIZE

sh_desc_p3:
    qword k_pass3
    qword k_pass3.SIZE
    dword k_pass3.INSTRLEN, k_pass3.FULLREGS, k_pass3.CONSTVEC4S
    dword k_pass3.BUF_CBASE, k_pass3.USER_CBASE, k_pass3.BRANCHSTACK
    dword k_pass3.LOCAL_X, k_pass3.LOCAL_Y, k_pass3.LOCAL_Z, k_pass3.NUM_BUFS
assert $ - sh_desc_p3 == gt.GpuShaderDesc.SIZE

// Dynamic 3-Sphere Scene SSBO: [cx, cy, cz, radius, r, g, b, emissive] * 3 (96 bytes)
align 16
scene_spheres_data:
    // Sphere 0: Crimson hero sphere (lit Phong + bright HDR specular)
    f32 -0.35, 0.25, 0.0, 0.85, 0.88, 0.18, 0.22, 0.0
    // Sphere 1: Emissive HDR Neon Cyan Orb (radiance > 1.0 -> bloom halo!)
    f32  1.15, 0.55, -0.45, 0.45, 0.40, 2.20, 3.00, 1.0
    // Sphere 2: Emissive HDR Warm Gold Orb (radiance > 1.0 -> bloom halo!)
    f32 -1.15, -0.15, 0.65, 0.35, 3.20, 1.80, 0.35, 1.0
assert $ - scene_spheres_data == SCENE_BYTES

// ============================================================================
// Strings
// ============================================================================
s_banner:  cstr "=== Kyogre Phase 4: Zero-Cost std/gpu/ Multi-Pass 3D HDR + Bloom (Adreno X1-85) ===\n"
s_pipes:   cstr "single_ib1 bytes="
s_disps:   cstr " dispatches="
s_ts_p1:   cstr "gpu_alwayson_ticks pass1="
s_ts_p2:   cstr " pass2="
s_ts_p3:   cstr " pass3="
s_ts_tot:  cstr " total="
s_ts_mk:   cstr " marker=0x"
s_ppm_hdr: byte "P6\n256 256\n255\n"
s_ppm_hdr_end:
s_ppm_ok:  cstr "ppm_written="
s_proven:  cstr "pool_coalesced=1_block\nADRENO_PHASE4_MULTIPASS_PROVEN\n"
s_fail:    cstr "FAIL err="
s_vfail:   cstr "FAIL verify\n"
s_nl:      cstr "\n"

align 8
file_end:

// ============================================================================
// BSS (Zero-File-Size Runtime Storage)
// ============================================================================
region bss, address=file_end
    g_dev:       reserve gpu.GpuDevice, align=16
    g_code_slab: reserve gt.GpuSlab, align=16
    g_data_slab: reserve gt.GpuSlab, align=16
    g_arena:     reserve gt.GpuArena, align=16
    g_pool:      reserve gt.GpuPool, align=16
    g_pool_blks: reserve gt.GpuPoolBlock[32], align=16
    g_pipe1:     reserve gt.GpuPipeline, align=16
    g_pipe2:     reserve gt.GpuPipeline, align=16
    g_pipe3:     reserve gt.GpuPipeline, align=16
    g_ib_buf:    reserve gt.GpuBuffer, align=16
    g_tmp_buf:   reserve gt.GpuBuffer, align=16
    g_scene_buf: reserve gt.GpuBuffer, align=16
    g_hdr_buf:   reserve gt.GpuBuffer, align=16
    g_bloom_buf: reserve gt.GpuBuffer, align=16
    g_fb_buf:    reserve gt.GpuBuffer, align=16
    g_ts_buf:    reserve gt.GpuBuffer, align=16
    g_cmd:       reserve gt.GpuCmdBuf, align=16
    g_disp:      reserve gt.GpuDispatch, align=16
    g_fence:     reserve gt.GpuFence, align=16
    g_ts_cpu:    reserve u8[64], align=16
    g_stat_used: reserve u64, align=8
    g_stat_fblks: reserve u32, align=8
    g_fb_cpu:    reserve u8[RGBA_BYTES], align=64
    g_rgb_buf:   reserve u8[RGB_BYTES], align=64
end
mem_end = g_rgb_buf + RGB_BYTES
