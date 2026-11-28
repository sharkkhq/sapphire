// examples/gpu/adreno_3d_raytrace.asm — Phase 3 Live Silicon Proof: First-Class `f32` + Structured CF 3D Raytracer
// ZERO libc, ZERO libdxcore.so, ZERO Mesa, ZERO Vulkan, ZERO D3D12, ZERO LLVM, ZERO runtime shader compiler!
// 100% pure selfhosted Kyogre AArch64 assembly:
//   1. Declares a portable 3D raytracing compute shader directly in Kyogre (`shader compute raytrace_3d`)
//      using Stage 2 IEEE-754 `f32` ALU (`fadd/fsub/fmul/fma/fmin/fmax/fneg/ffloor`), SFU (`frcp/frsq/fsqrt`),
//      conversions (`u32_to_f32/f32_to_u32/f32_to_s32`), `v0..v31` registers, and nested divergent `if/else/while`
//   2. Lowers it AT ASSEMBLY TIME via `k_rt: emit raytrace_3d as adreno_a7xx` (with `k_rt.FULLREGS == 10`
//      and `k_rt.BRANCHSTACK == 8` automatically wired into `SP_CS_CNTL_0`)
//   3. Dispatches 65,536 GPU threads (32x32 workgroups of 8x8) on live Qualcomm Adreno X1-85 via /dev/dxg
//   4. Renders a 256x256 Phong-lit 3D sphere + cast-shadowed checkerboard floor + atmospheric sky gradient
//   5. Verifies all 65,536 GPU pixels + 6 geometric scene landmarks (sky, sphere highlight, diffuse, shadow,
//      lit ivory & charcoal checkerboard) and optionally writes a 196,623-byte P6 PPM via `--out <path.ppm>`
//
// Build (byte-for-byte identical under ./kyogre-selfhost and ./kyogre):
//   ./kyogre-selfhost as --arch aarch64 -I . examples/gpu/adreno_3d_raytrace.asm -o adreno_3d_raytrace
//   chmod +x adreno_3d_raytrace && ./adreno_3d_raytrace [--out /tmp/adreno_3d.ppm]

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/dxg.asm" as dxg
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
import "std/gfx/ppm.asm" as ppm
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/adreno/pm4.asm" as pm4
import "std/gpu/adreno/compute.asm" as cs
import "std/gpu/dxg/rt.asm" as dxgrt

// ============================================================================
// First-Class Portable 3D Raytracing Compute Shader (0 bytes at declaration!)
// ============================================================================
shader compute raytrace_3d, local=(8, 8, 1)
    buffer fb @ 0
    uniform width @ 0

    // Coordinates & ray direction
    let gx   @ v0
    let gy   @ v1
    let rdx  @ v2
    let rdy  @ v3
    let rdz  @ v4
    // Output RGB linear color [0..1]
    let cr   @ v5
    let cg   @ v6
    let cb   @ v7
    // Hit geometry & normals
    let t    @ v8
    let px   @ v9
    let py   @ v10
    let pz   @ v11
    let nx   @ v12
    let ny   @ v13
    let nz   @ v14
    // Lighting / intersection / loop state
    let b    @ v15
    let disc @ v16
    let ndl  @ v17
    let spec @ v18
    let tmp0 @ v19
    let tmp1 @ v20
    let tmp2 @ v21
    let zero @ v22
    let one  @ v23
    let lx   @ v24
    let ly   @ v25
    let lz   @ v26
    let iter @ v27
    let lim  @ v28
    let c255 @ v29
    let outp @ v30
    let off  @ v31

    gx = global_id.x
    gy = global_id.y

    zero = 0.0
    one  = 1.0

    // Normalized screen coords: u = (gx + 0.5) / 128 - 1, v = 1 - (gy + 0.5) / 128
    tmp0 = u32_to_f32(gx)
    tmp1 = 0.5
    tmp0 = fadd(tmp0, tmp1)
    tmp2 = 0.0078125                // 1.0 / 128.0
    rdx  = fmul(tmp0, tmp2)
    rdx  = fsub(rdx, one)

    tmp0 = u32_to_f32(gy)
    tmp0 = fadd(tmp0, tmp1)
    tmp0 = fmul(tmp0, tmp2)
    rdy  = fsub(one, tmp0)
    rdz  = 1.8

    // Normalize ray direction using hardware SFU rsq: inv_len = frsq(dot(rd, rd))
    tmp0 = fmul(rdx, rdx)
    tmp0 = fma(rdy, rdy, tmp0)
    tmp0 = fma(rdz, rdz, tmp0)
    tmp1 = frsq(tmp0)
    rdx  = fmul(rdx, tmp1)
    rdy  = fmul(rdy, tmp1)
    rdz  = fmul(rdz, tmp1)

    // Unit directional key light from upper-right-front: normalize(0.55, 0.72, -0.42)
    lx = 0.550412
    ly = 0.720539
    lz = -0.420314

    // Sphere: center = (0.0, 0.35, 0.0), radius = 0.9 (R^2 = 0.81)
    // Camera eye = (0.0, 0.35, -2.8) -> oc = (0, 0, -2.8)
    // b = dot(oc, rd) = -2.8 * rdz; c = 2.8^2 - 0.81 = 7.03; disc = b*b - c
    tmp0 = -2.8
    b    = fmul(tmp0, rdz)
    tmp1 = 7.03
    tmp2 = fmul(b, b)
    disc = fsub(tmp2, tmp1)

    if f32 disc > zero then
        // ---- Hit 3D Sphere ----
        tmp0 = fsqrt(disc)
        tmp1 = fneg(b)
        t    = fsub(tmp1, tmp0)

        // Hit point relative to sphere center: (t*rdx, t*rdy, -2.8 + t*rdz)
        px = fmul(t, rdx)
        py = fmul(t, rdy)
        tmp0 = -2.8
        pz = fma(t, rdz, tmp0)

        // Unit normal n = rel_p / 0.9
        tmp0 = 1.1111111
        nx = fmul(px, tmp0)
        ny = fmul(py, tmp0)
        nz = fmul(pz, tmp0)

        // Diffuse term: ndl = max(0, dot(n, L))
        tmp0 = fmul(nx, lx)
        tmp0 = fma(ny, ly, tmp0)
        tmp0 = fma(nz, lz, tmp0)
        ndl  = fmax(tmp0, zero)

        // Blinn-Phong half-vector H = normalize(L - rd)
        tmp0 = fsub(lx, rdx)
        tmp1 = fsub(ly, rdy)
        tmp2 = fsub(lz, rdz)
        spec = fmul(tmp0, tmp0)
        spec = fma(tmp1, tmp1, spec)
        spec = fma(tmp2, tmp2, spec)
        c255 = frsq(spec)
        tmp0 = fmul(tmp0, c255)
        tmp1 = fmul(tmp1, c255)
        tmp2 = fmul(tmp2, c255)

        // ndh = max(0, dot(n, H)); raise to 16th power via 4 iterations of divergent `while u32`!
        spec = fmul(nx, tmp0)
        spec = fma(ny, tmp1, spec)
        spec = fma(nz, tmp2, spec)
        spec = fmax(spec, zero)

        iter = 0
        lim  = 4
        while u32 iter < lim do
            spec = fmul(spec, spec)
            iter = iter + 1
        end

        // Ambient hemisphere bounce + diffuse cobalt albedo + warm white specular highlight
        tmp0 = 0.14
        tmp1 = 0.86
        tmp2 = fma(ndl, tmp1, tmp0)     // total diffuse+ambient intensity

        tmp0 = 0.16
        cr   = fmul(tmp0, tmp2)
        tmp0 = 0.48
        cg   = fmul(tmp0, tmp2)
        tmp0 = 0.94
        cb   = fmul(tmp0, tmp2)

        // Add specular (0.85 * spec)
        tmp0 = 0.85
        cr   = fma(spec, tmp0, cr)
        cg   = fma(spec, tmp0, cg)
        cb   = fma(spec, tmp0, cb)
    else
        // ---- Miss Sphere: Check Ground Plane y = -0.55 (rel y = -0.90) ----
        tmp0 = -0.002
        if f32 rdy < tmp0 then
            // t = -0.90 / rdy
            tmp1 = -0.9
            tmp2 = frcp(rdy)
            t    = fmul(tmp1, tmp2)

            // Floor hit point: (hx, -0.55, hz)
            px   = fmul(t, rdx)
            tmp0 = -2.8
            pz   = fma(t, rdz, tmp0)

            // Procedural checkerboard: (floor(px*1.5) ^ floor(pz*1.5)) & 1
            tmp0 = 1.5
            tmp1 = fmul(px, tmp0)
            tmp2 = fmul(pz, tmp0)
            tmp1 = ffloor(tmp1)
            tmp2 = ffloor(tmp2)
            iter = f32_to_s32(tmp1)
            lim  = f32_to_s32(tmp2)
            iter = iter ^ lim
            iter = iter & 1
            lim  = 0
            if u32 iter == lim then
                cr = 0.88
                cg = 0.85
                cb = 0.78
            else
                cr = 0.16
                cg = 0.19
                cb = 0.24
            end

            // Hard cast-shadow ray from floor point toward key light L against sphere (0, 0.35, 0)
            // oc_s = (px, -0.90, pz)
            py   = -0.9
            b    = fmul(px, lx)
            b    = fma(py, ly, b)
            b    = fma(pz, lz, b)
            tmp0 = fmul(px, px)
            tmp0 = fma(py, py, tmp0)
            tmp0 = fma(pz, pz, tmp0)
            tmp1 = 0.81
            tmp0 = fsub(tmp0, tmp1)     // c_s = dot(oc_s, oc_s) - R^2
            tmp2 = fmul(b, b)
            disc = fsub(tmp2, tmp0)     // disc_s = b_s^2 - c_s

            if f32 b < zero then
                if f32 disc > zero then
                    tmp0 = 0.25         // inside cast shadow!
                    cr   = fmul(cr, tmp0)
                    cg   = fmul(cg, tmp0)
                    cb   = fmul(cb, tmp0)
                end
            end

            // Distance fog toward horizon sky color (0.58, 0.74, 0.92): fog = min(1, t * 0.045)
            tmp0 = 0.045
            tmp1 = fmul(t, tmp0)
            tmp1 = fmin(tmp1, one)
            tmp2 = fsub(one, tmp1)
            cr   = fmul(cr, tmp2)
            cg   = fmul(cg, tmp2)
            cb   = fmul(cb, tmp2)
            tmp0 = 0.58
            cr   = fma(tmp1, tmp0, cr)
            tmp0 = 0.74
            cg   = fma(tmp1, tmp0, cg)
            tmp0 = 0.92
            cb   = fma(tmp1, tmp0, cb)
        else
            // ---- Atmospheric Sky Gradient ----
            tmp0 = fmax(rdy, zero)
            tmp1 = fsub(one, tmp0)
            // Horizon (0.58, 0.74, 0.92) -> Zenith (0.08, 0.20, 0.52)
            tmp2 = 0.58
            cr   = fmul(tmp1, tmp2)
            tmp2 = 0.08
            cr   = fma(tmp0, tmp2, cr)

            tmp2 = 0.74
            cg   = fmul(tmp1, tmp2)
            tmp2 = 0.20
            cg   = fma(tmp0, tmp2, cg)

            tmp2 = 0.92
            cb   = fmul(tmp1, tmp2)
            tmp2 = 0.52
            cb   = fma(tmp0, tmp2, cb)
        end
    end

    // Clamp RGB to [0, 1], scale by 255.0, convert to u8, pack RGBA8 (0xff000000 | B<<16 | G<<8 | R)
    c255 = 255.0
    cr = fmax(cr, zero)
    cr = fmin(cr, one)
    cr = fmul(cr, c255)
    iter = f32_to_u32(cr)

    cg = fmax(cg, zero)
    cg = fmin(cg, one)
    cg = fmul(cg, c255)
    lim = f32_to_u32(cg)
    lim = lim << 8
    outp = iter | lim

    cb = fmax(cb, zero)
    cb = fmin(cb, one)
    cb = fmul(cb, c255)
    iter = f32_to_u32(cb)
    iter = iter << 16
    outp = outp | iter
    outp = outp | 0xff000000

    // Compute pixel byte offset (gy * width + gx) << 2 and store RGBA8
    lim = width
    off = gy * lim
    off = off + gx
    off = off << 2
    store32 fb[off], outp
    end_shader
end

// ============================================================================
// Constants
// ============================================================================
IMG_W      = 256
IMG_H      = 256
IMG_PIXELS = IMG_W * IMG_H          // 65,536 pixels
RGBA_BYTES = IMG_PIXELS * 4         // 262,144 bytes (64 pages)
RGB_BYTES  = IMG_PIXELS * 3         // 196,608 bytes

GRID_X     = IMG_W >> 3             // 32
GRID_Y     = IMG_H >> 3             // 32
GRID_Z     = 1

// Single 320 KiB (80-page) GPU allocation layout:
//   +0x00000 : PM4 IB1 command stream (4 KiB)
//   +0x01000 : Native Adreno A7xx ir3 shader binary copied from k_rt (up to 60 KiB)
//   +0x10000 : 256x256 RGBA8 output framebuffer (256 KiB, 64 KiB aligned)
GPU_ALLOC_PAGES = 80
GPU_ALLOC_BYTES = GPU_ALLOC_PAGES * 4096
OFF_SHADER      = 0x1000
OFF_FB          = 0x10000

QC_ALLOC_PRIV_SIZE = 304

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
// Print Helpers
// ============================================================================
align 4

print_cstr:
    frame save x30, x19 align 16
        mov x19, x0
        bl str.len
        mov x2, x0
        mov x1, x19
        mov x0, sys.STDOUT
        bl linux.write_all
    end
    ret

print_u64:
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

print_hex:
    frame save x30, x19, locals(buf: u8[32]) align 16
        mov x19, x0
        adr x0, s_0x
        bl print_cstr
        add x0, sp, frame.buf
        mov x1, 32
        mov x2, x19
        bl fmt.u64_hex
        mov x2, x0
        add x1, sp, frame.buf
        mov x0, sys.STDOUT
        bl linux.write_all
    end
    ret

print_i64:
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

fail_code:
    mov x27, x1
    mov x28, x2
    bl print_cstr
    mov x0, x27
    bl print_i64
    adr x0, s_nl
    bl print_cstr
    mov x0, x28
    b linux.exit

// ============================================================================
// Entry Point
// ============================================================================
align 4
_start:
    // Parse optional `--out <path>`
    ldr x9, [sp]
    add x10, sp, 8
    addr x11, g_out_path
    str xzr, [x11]
    cmp x9, 1
    b.le .arg_done
    cmp x9, 3
    b.ne .bad_args
    ldr x0, [x10, 8]
    adr x1, s_flag_out
    stp x10, x11, [sp, -16]!
    bl str.eq
    ldp x10, x11, [sp], 16
    cbz x0, .bad_args
    ldr x14, [x10, 16]
    str x14, [x11]
    b .arg_done
.bad_args:
    adr x0, s_err_args
    mov x1, 0
    mov x2, 2
    b fail_code
.arg_done:

    adr x0, s_banner
    bl print_cstr

    // 1. Open /dev/dxg & select Adreno X1-85 render GPU
    adr x0, s_dev_dxg
    bl dxgrt.dxg_open
    cmp x0, 0
    b.ge .open_ok
    mov x1, x0
    adr x0, s_err_open
    mov x2, 1
    b fail_code
.open_ok:
    mov x19, x0

    mov x0, x19
    mov x1, dxg.ENUMADAPTERS_INCLUDE_COMPUTE_ONLY | dxg.ENUMADAPTERS_INCLUDE_DISPLAY_ONLY
    addr x2, g_adapters
    mov w3, 16
    bl dxgrt.dxg_enum_adapters3
    cmp x1, 0
    b.ge .enum_ok
    adr x0, s_err_enum
    mov x2, 2
    b fail_code
.enum_ok:
    mov x20, x0
    mov x21, 0
    mov w22, 0
.enum_lp:
    cmp x21, x20
    b.hs .enum_done
    addr x9, g_adapters
    mov x1, dxg.D3dkmtAdapterInfo.SIZE
    mul x2, x21, x1
    add x9, x9, x2
    ldr w23, [x9, dxg.D3dkmtAdapterInfo.adapter_handle]
    mov x0, x19
    mov w1, w23
    bl dxgrt.dxg_query_adapter_type
    cbnz w22, .close_adp
    tst w0, dxg.ADAPTERTYPE_RENDER_SUPPORTED
    b.eq .close_adp
    tst w0, dxg.ADAPTERTYPE_COMPUTE_ONLY
    b.ne .close_adp
    tst w0, dxg.ADAPTERTYPE_SOFTWARE_DEVICE
    b.ne .close_adp
    mov w22, w23
    b .next_adp
.close_adp:
    mov x0, x19
    mov w1, w23
    bl dxgrt.dxg_close_adapter
.next_adp:
    add x21, x21, 1
    b .enum_lp
.enum_done:
    cbnz w22, .have_gpu
    adr x0, s_err_nogpu
    mov x1, 0
    mov x2, 3
    b fail_code

.have_gpu:
    // 2. Create Device, Paging Queue, Virtual Context, Monitored Fence
    mov x0, x19
    mov w1, w22
    bl dxgrt.dxg_create_device
    cmp x1, 0
    b.ge .dev_ok
    adr x0, s_err_dev
    mov x2, 4
    b fail_code
.dev_ok:
    mov w23, w0

    mov x0, x19
    mov w1, w23
    addr x2, g_pq
    bl dxgrt.dxg_create_paging_queue
    cmp x0, 0
    b.ge .pq_ok
    mov x1, x0
    adr x0, s_err_pq
    mov x2, 5
    b fail_code
.pq_ok:

    mov x0, x19
    mov w1, w23
    mov w2, 0
    mov w3, 0
    mov w4, 0
    mov w5, 0
    bl dxgrt.dxg_create_context
    cmp x1, 0
    b.ge .ctx_ok
    adr x0, s_err_ctx
    mov x2, 6
    b fail_code
.ctx_ok:
    mov w24, w0

    mov x0, x19
    mov w1, w23
    mov x2, 0
    addr x3, g_sync
    bl dxgrt.dxg_create_monitored_fence
    cmp x0, 0
    b.ge .sync_ok
    mov x1, x0
    adr x0, s_err_sync
    mov x2, 7
    b fail_code
.sync_ok:

    // 3. Allocate 320 KiB GPU buffer
    addr x0, g_qc_priv
    mov x1, QC_ALLOC_PRIV_SIZE
    bl mem.zero
    addr x9, g_qc_priv
    mov w1, 0x130
    str w1, [x9, 0]
    mov w1, 0x1
    str w1, [x9, 8]
    movi w1, GPU_ALLOC_BYTES
    str w1, [x9, 16]
    mov w1, 0x4
    str w1, [x9, 24]
    mov w1, 0x1
    str w1, [x9, 56]
    mov w1, 0x3d
    str w1, [x9, 68]

    addr x0, g_ainfo
    mov x1, dxg.D3dddiAllocationInfo2.SIZE
    bl mem.zero
    addr x9, g_ainfo
    addr x1, g_qc_priv
    str x1, [x9, dxg.D3dddiAllocationInfo2.priv_drv_data]
    mov w1, QC_ALLOC_PRIV_SIZE
    str w1, [x9, dxg.D3dddiAllocationInfo2.priv_drv_data_size]

    addr x0, g_calloc
    mov x1, dxg.D3dkmtCreateAllocation.SIZE
    bl mem.zero
    addr x9, g_calloc
    str w23, [x9, dxg.D3dkmtCreateAllocation.device]
    mov w1, 1
    str w1, [x9, dxg.D3dkmtCreateAllocation.alloc_count]
    addr x1, g_ainfo
    str x1, [x9, dxg.D3dkmtCreateAllocation.allocation_info]

    mov x0, x19
    mov x1, x9
    bl dxgrt.dxg_create_alloc
    cmp x0, 0
    b.ge .alloc_ok
    mov x1, x0
    adr x0, s_err_alloc
    mov x2, 8
    b fail_code
.alloc_ok:
    addr x9, g_ainfo
    ldr w25, [x9, dxg.D3dddiAllocationInfo2.allocation]

    // 4. Lock2, MakeResident, MapGpuVirtualAddress, wait max paging fence
    mov x0, x19
    mov w1, w23
    mov w2, w25
    addr x3, g_cpu_va
    bl dxgrt.dxg_lock2
    cmp x0, 0
    b.ge .lock_ok
    mov x1, x0
    adr x0, s_err_lock
    mov x2, 9
    b fail_code
.lock_ok:
    addr x9, g_cpu_va
    ldr x26, [x9]

    addr x9, g_alloc_arr
    str w25, [x9]
    mov x0, x19
    addr x10, g_pq
    ldr w1, [x10, dxg.D3dkmtCreatePagingQueue.paging_queue]
    mov x2, x9
    mov w3, 1
    addr x4, g_pfence
    bl dxgrt.dxg_make_resident
    cmp x0, 0
    b.ge .res_ok
    mov x1, x0
    adr x0, s_err_res
    mov x2, 10
    b fail_code
.res_ok:

    addr x0, g_mapva
    mov x1, dxg.D3dddiMapGpuVirtualAddress.SIZE
    bl mem.zero
    addr x9, g_mapva
    addr x10, g_pq
    ldr w1, [x10, dxg.D3dkmtCreatePagingQueue.paging_queue]
    str w1, [x9, dxg.D3dddiMapGpuVirtualAddress.paging_queue]
    str w25, [x9, dxg.D3dddiMapGpuVirtualAddress.allocation]
    mov x1, GPU_ALLOC_PAGES
    str x1, [x9, dxg.D3dddiMapGpuVirtualAddress.size_in_pages]
    mov x1, dxg.D3DDDI_GPUVA_PROT_WRITE | dxg.D3DDDI_GPUVA_PROT_EXECUTE
    str x1, [x9, dxg.D3dddiMapGpuVirtualAddress.protection]

    mov x0, x19
    mov x1, x9
    bl dxgrt.dxg_map_gpu_va
    cmp x0, 0
    b.ge .map_ok
    mov x1, x0
    adr x0, s_err_map
    mov x2, 11
    b fail_code
.map_ok:
    addr x9, g_mapva
    ldr x27, [x9, dxg.D3dddiMapGpuVirtualAddress.virtual_address]
    ldr x3,  [x9, dxg.D3dddiMapGpuVirtualAddress.paging_fence_value]
    addr x10, g_pfence
    ldr x4, [x10]
    cmp x3, x4
    csel x3, x3, x4, hi
    cbz x3, .paging_done
    mov x0, x19
    mov w1, w23
    addr x10, g_pq
    ldr w2, [x10, dxg.D3dkmtCreatePagingQueue.sync_object]
    bl dxgrt.dxg_wait_fence_cpu
    cmp x0, 0
    b.ge .paging_done
    mov x1, x0
    adr x0, s_err_pwait
    mov x2, 12
    b fail_code
.paging_done:

    // Zero command + shader area, fill framebuffer with sentinel 0x55
    mov x0, x26
    mov x1, OFF_FB
    bl mem.zero
    add x0, x26, OFF_FB
    mov x1, 0x55
    movi x2, RGBA_BYTES
    bl mem.set

    // 5. Copy pre-lowered native Adreno A7xx ir3 3D raytracer (`k_rt`) into GPU memory!
    add x0, x26, OFF_SHADER
    addr x1, k_rt
    mov x2, k_rt.SIZE
    bl mem.copy

    // Populate ShaderArtifact purely from compile-time `k_rt.*` metadata (including BRANCHSTACK!)
    addr x9, g_artifact
    mov x10, k_rt.SIZE
    str x10, [x9, shir.ShaderArtifact.code_bytes]
    mov w10, k_rt.INSTRLEN
    str w10, [x9, shir.ShaderArtifact.instr_units]
    mov w10, k_rt.FULLREGS
    str w10, [x9, shir.ShaderArtifact.full_regs]
    mov w10, k_rt.CONSTVEC4S
    str w10, [x9, shir.ShaderArtifact.const_vec4s]
    mov w10, k_rt.BUF_CBASE
    str w10, [x9, shir.ShaderArtifact.buf_cbase]
    mov w10, k_rt.USER_CBASE
    str w10, [x9, shir.ShaderArtifact.user_cbase]
    mov w10, k_rt.BRANCHSTACK
    str w10, [x9, shir.ShaderArtifact.flags]

    // 6. Populate shader constants
    addr x9, g_consts
    add x10, x27, OFF_FB
    str w10, [x9, k_rt.BUF_CBASE * 4]
    lsr x11, x10, 32
    str w11, [x9, (k_rt.BUF_CBASE + 1) * 4]
    mov w11, IMG_W
    str w11, [x9, k_rt.USER_CBASE * 4]
    str wzr, [x9, (k_rt.USER_CBASE + 1) * 4]

    // 7. Build A7xx compute dispatch PM4 IB1
    addr x0, g_pm4
    mov x1, x26
    mov x2, 1024
    bl pm4.pm4_init

    addr x9, g_desc
    add x10, x27, OFF_SHADER
    str x10, [x9, cs.CsDispatchDesc.shader_gpu_va]
    addr x10, g_consts
    str x10, [x9, cs.CsDispatchDesc.consts_ptr]
    addr x10, g_artifact
    str x10, [x9, cs.CsDispatchDesc.artifact_ptr]
    mov w10, k_rt.LOCAL_X
    str w10, [x9, cs.CsDispatchDesc.local_x]
    mov w10, k_rt.LOCAL_Y
    str w10, [x9, cs.CsDispatchDesc.local_y]
    mov w10, k_rt.LOCAL_Z
    str w10, [x9, cs.CsDispatchDesc.local_z]
    mov w10, GRID_X
    str w10, [x9, cs.CsDispatchDesc.grid_x]
    mov w10, GRID_Y
    str w10, [x9, cs.CsDispatchDesc.grid_y]
    mov w10, GRID_Z
    str w10, [x9, cs.CsDispatchDesc.grid_z]
    mov w10, 1
    str w10, [x9, cs.CsDispatchDesc.const_upload_vec4s]
    str wzr, [x9, cs.CsDispatchDesc._pad0]

    addr x0, g_pm4
    mov x1, x9
    bl cs.cs_emit_dispatch
    cbnz x0, .cs_ok
    adr x0, s_err_cs
    mov x1, 0
    mov x2, 15
    b fail_code
.cs_ok:

    addr x0, g_pm4
    bl pm4.pm4_len_bytes
    mov w28, w0
    dsb sy

    adr x0, s_info_ops
    bl print_cstr
    mov x0, k_rt.OP_COUNT
    bl print_u64
    adr x0, s_info_ir3
    bl print_cstr
    mov x0, k_rt.SIZE
    bl print_u64
    adr x0, s_info_regs
    bl print_cstr
    mov x0, k_rt.FULLREGS
    bl print_u64
    adr x0, s_info_bs
    bl print_cstr
    mov x0, k_rt.BRANCHSTACK
    bl print_u64
    adr x0, s_nl
    bl print_cstr

    // 8. Submit IB1 to Adreno X1-85, signal monitored fence, wait on CPU
    addr x0, g_submit
    mov x1, dxg.D3dkmtSubmitCommand.SIZE
    bl mem.zero
    addr x9, g_submit
    str x27, [x9, dxg.D3dkmtSubmitCommand.command_buffer]
    str w28, [x9, dxg.D3dkmtSubmitCommand.command_length]
    mov w1, 1
    str w1,  [x9, dxg.D3dkmtSubmitCommand.broadcast_context_count]
    str w24, [x9, dxg.D3dkmtSubmitCommand.broadcast_context]

    mov x0, x19
    mov x1, x9
    bl dxgrt.dxg_submit_command
    cmp x0, 0
    b.ge .sub_ok
    mov x1, x0
    adr x0, s_err_sub
    mov x2, 16
    b fail_code
.sub_ok:

    mov x0, x19
    mov w1, w24
    addr x10, g_sync
    ldr w2, [x10, dxg.D3dkmtCreateSynchronizationObject2.sync_object]
    mov x3, 1
    bl dxgrt.dxg_signal_fence_gpu2
    cmp x0, 0
    b.ge .sig_ok
    mov x1, x0
    adr x0, s_err_sig
    mov x2, 17
    b fail_code
.sig_ok:

    mov x0, x19
    mov w1, w23
    addr x10, g_sync
    ldr w2, [x10, dxg.D3dkmtCreateSynchronizationObject2.sync_object]
    mov x3, 1
    bl dxgrt.dxg_wait_fence_cpu
    cmp x0, 0
    b.ge .wait_ok
    mov x1, x0
    adr x0, s_err_wait
    mov x2, 18
    b fail_code
.wait_ok:

    // 9. Invalidate CPU cache & check device execution state
    mov x0, x19
    mov w1, w23
    mov w2, w25
    mov x3, 0
    movi x4, GPU_ALLOC_BYTES
    bl dxgrt.dxg_invalidate_cache
    cmp x0, 0
    b.ge .inv_ok
    mov x1, x0
    adr x0, s_err_inv
    mov x2, 19
    b fail_code
.inv_ok:
    dsb sy

    mov x0, x19
    mov w1, w23
    mov w2, dxg.D3DKMT_DEVICESTATE_EXECUTION
    addr x3, g_dstate
    bl dxgrt.dxg_get_device_state
    cmp x0, 0
    b.ge .state_ok
    mov x1, x0
    adr x0, s_err_state
    mov x2, 20
    b fail_code
.state_ok:

    // 10. Verify ALL 65,536 pixels (alpha == 0xff, no sentinel 0x55555555) + scene landmarks!
    add x9, x26, OFF_FB
    mov x10, 0                      // bad_pixels = 0
    mov x11, 0                      // idx = 0
    movi x12, IMG_PIXELS
.v_lp:
    cmp x11, x12
    b.hs .v_done
    ldr w0, [x9, x11, lsl 2]
    lsr w1, w0, 24
    cmp w1, 0xff
    b.eq .v_ok
    add x10, x10, 1
.v_ok:
    add x11, x11, 1
    b .v_lp
.v_done:
    // Landmark 1: Sky (16, 16) -> blue dominant (B > G > R, B >= 130)
    movi x11, (16 * IMG_W + 16) * 4
    ldr w0, [x9, x11]
    and w1, w0, 0xff                // R
    ubfx w2, w0, 8, 8               // G
    ubfx w3, w0, 16, 8              // B
    cmp w3, w2
    b.le .lm_fail
    cmp w2, w1
    b.le .lm_fail
    cmp w3, 130
    b.lo .lm_fail

    // Landmark 2: Sphere center (128, 128) -> lit cobalt blue (B > R + 60, B >= 120)
    movi x11, (128 * IMG_W + 128) * 4
    ldr w0, [x9, x11]
    and w1, w0, 0xff
    ubfx w3, w0, 16, 8
    add w1, w1, 60
    cmp w3, w1
    b.le .lm_fail
    cmp w3, 120
    b.lo .lm_fail

    // Landmark 3: Sphere specular highlight (152, 84) -> bright highlight (R >= 200)
    movi x11, (84 * IMG_W + 152) * 4
    ldr w4, [x9, x11]
    and w1, w4, 0xff
    cmp w1, 200
    b.lo .lm_fail

    // Landmark 4: Dark shadow side of sphere (92, 164) -> darker blue than center (128, 128)
    movi x11, (164 * IMG_W + 92) * 4
    ldr w5, [x9, x11]
    ubfx w2, w5, 16, 8
    cmp w2, w3
    b.hs .lm_fail

    // Landmark 5: Ivory floor tile inside sphere cast shadow (40, 180) -> dark (R < 100)
    movi x11, (180 * IMG_W + 40) * 4
    ldr w6, [x9, x11]
    and w1, w6, 0xff
    cmp w1, 100
    b.hs .lm_fail

    // Landmark 6: Lit ivory floor tile (200, 232) -> bright (R >= 200)
    movi x11, (232 * IMG_W + 200) * 4
    ldr w7, [x9, x11]
    and w1, w7, 0xff
    cmp w1, 200
    b.lo .lm_fail
    b .lm_done
.lm_fail:
    add x10, x10, 1
.lm_done:
    mov x28, x10                    // x28 = total error count

    adr x0, s_verify_pre
    bl print_cstr
    mov x0, x28
    bl print_u64
    adr x0, s_verify_st
    bl print_cstr
    addr x9, g_dstate
    ldr w0, [x9, dxg.D3dkmtGetDeviceState.state_data]
    bl print_u64
    adr x0, s_verify_sky
    bl print_cstr
    add x9, x26, OFF_FB
    movi x10, (16 * IMG_W + 16) * 4
    ldr w0, [x9, x10]
    bl print_hex
    adr x0, s_verify_sph
    bl print_cstr
    add x9, x26, OFF_FB
    movi x10, (84 * IMG_W + 152) * 4
    ldr w0, [x9, x10]
    bl print_hex
    adr x0, s_verify_shd
    bl print_cstr
    add x9, x26, OFF_FB
    movi x10, (180 * IMG_W + 40) * 4
    ldr w0, [x9, x10]
    bl print_hex
    adr x0, s_nl
    bl print_cstr

    // 11. Optional `--out <path.ppm>`
    addr x9, g_out_path
    ldr x10, [x9]
    cbz x10, .skip_ppm
    cbnz x28, .skip_ppm

    addr x0, g_ppm_hdr
    mov w1, IMG_W
    mov w2, IMG_H
    bl ppm.write_header
    mov x20, x0

    addr x0, g_rgb_buf
    add x1, x26, OFF_FB
    mov w2, IMG_W
    mov w3, IMG_H
    mov w4, IMG_W * 4
    mov w5, 0
    mov w6, 0
    bl ppm.pack_rgba8

    mov x0, sys.AT_FDCWD
    addr x9, g_out_path
    ldr x1, [x9]
    mov x2, sys.O_WRCREAT
    mov x3, 0x1a4
    bl linux.openat
    cmp x0, 0
    b.lt .ppm_err
    mov x21, x0

    mov x0, x21
    addr x1, g_ppm_hdr
    mov x2, x20
    bl linux.write_all
    cmp x0, x20
    b.ne .ppm_err_close

    mov x0, x21
    addr x1, g_rgb_buf
    movi x2, RGB_BYTES
    bl linux.write_all
    movi x1, RGB_BYTES
    cmp x0, x1
    b.ne .ppm_err_close

    mov x0, x21
    bl linux.close

    adr x0, s_ppm_ok
    bl print_cstr
    addr x9, g_out_path
    ldr x0, [x9]
    bl print_cstr
    adr x0, s_nl
    bl print_cstr
    b .skip_ppm

.ppm_err_close:
    mov x0, x21
    bl linux.close
.ppm_err:
    addr x9, g_ppm_fail
    mov w1, 1
    str w1, [x9]

.skip_ppm:
    // 12. Clean teardown of all WDDM handles
    mov x0, x19
    mov w1, w23
    mov w2, w25
    bl dxgrt.dxg_unlock2

    addr x9, g_alloc_arr
    str w25, [x9]
    mov x0, x19
    mov w1, w23
    mov w2, 0
    mov x3, x9
    mov w4, 1
    bl dxgrt.dxg_destroy_alloc

    mov x0, x19
    mov w1, w24
    bl dxgrt.dxg_destroy_context

    mov x0, x19
    addr x10, g_sync
    ldr w1, [x10, dxg.D3dkmtCreateSynchronizationObject2.sync_object]
    bl dxgrt.dxg_destroy_syncobj

    mov x0, x19
    addr x10, g_pq
    ldr w1, [x10, dxg.D3dkmtCreatePagingQueue.paging_queue]
    bl dxgrt.dxg_destroy_paging_queue

    mov x0, x19
    mov w1, w23
    bl dxgrt.dxg_destroy_device

    mov x0, x19
    mov w1, w22
    bl dxgrt.dxg_close_adapter

    mov x0, x19
    bl linux.close

    cbnz x28, .verify_fail
    addr x9, g_dstate
    ldr w0, [x9, dxg.D3dkmtGetDeviceState.state_data]
    cmp w0, dxg.D3DKMT_DEVICEEXECUTION_ACTIVE
    b.ne .verify_fail
    addr x9, g_ppm_fail
    ldr w0, [x9]
    cbnz w0, .ppm_io_fail

    adr x0, s_ok
    bl print_cstr
    mov x0, 0
    b linux.exit

.ppm_io_fail:
    adr x0, s_fail_ppm
    bl print_cstr
    mov x0, 30
    b linux.exit

.verify_fail:
    adr x0, s_fail
    bl print_cstr
    mov x0, 21
    b linux.exit

// ============================================================================
// Emitted Standard Library Regions
// ============================================================================
emit mem.text
emit str.text
emit fmt.text
emit linux.text
emit ppm.text
emit pm4.text
emit cs.text
emit dxgrt.text

// ============================================================================
// Assembly-Time Lowered Native Adreno A7xx `ir3` 3D Raytracer Kernel
// ============================================================================
align 128
k_rt:
    emit raytrace_3d as adreno_a7xx

assert k_rt.SIZE > 0
assert k_rt.SIZE <= (OFF_FB - OFF_SHADER)
assert (k_rt.SIZE & 127) == 0
assert k_rt.INSTRLEN == (k_rt.SIZE >> 7)
assert k_rt.FULLREGS == 10
assert k_rt.CONSTVEC4S == 4
assert k_rt.BUF_CBASE == 0
assert k_rt.USER_CBASE == 2
assert k_rt.LOCAL_X == 8
assert k_rt.LOCAL_Y == 8
assert k_rt.LOCAL_Z == 1
assert k_rt.NUM_BUFS == 1
assert k_rt.BRANCHSTACK == 8

// ============================================================================
// Read-Only Strings
// ============================================================================
s_banner:     cstr "=== Kyogre Phase 3: First-Class f32 + CF 3D Raytracer -> Live Adreno X1-85 ===\n"
s_flag_out:   cstr "--out"
s_dev_dxg:    cstr "/dev/dxg"
s_0x:         cstr "0x"
s_nl:         cstr "\n"
s_info_ops:   cstr "raytrace_3d ops="
s_info_ir3:   cstr " -> embedded_ir3="
s_info_regs:  cstr " bytes, full_regs="
s_info_bs:    cstr " branchstack="
s_verify_pre: cstr "verify 65536 pixels + 6 landmarks: errors="
s_verify_st:  cstr " exec_state="
s_verify_sky: cstr " sky="
s_verify_sph: cstr " spec="
s_verify_shd: cstr " shadow="
s_ppm_ok:     cstr "ppm_written="
s_ok:         cstr "ADRENO_PHASE3_3D_RAYTRACE_PROVEN\n"
s_fail:       cstr "ERR 3D raytrace verification failed\n"
s_fail_ppm:   cstr "ERR ppm file write failed\n"
s_err_args:   cstr "Usage: adreno_3d_raytrace [--out <path.ppm>] err="
s_err_open:   cstr "ERR open /dev/dxg: "
s_err_enum:   cstr "ERR enum_adapters3: "
s_err_nogpu:  cstr "ERR no render GPU: "
s_err_dev:    cstr "ERR create_device: "
s_err_pq:     cstr "ERR create_paging_queue: "
s_err_ctx:    cstr "ERR create_context: "
s_err_sync:   cstr "ERR create_monitored_fence: "
s_err_alloc:  cstr "ERR create_alloc: "
s_err_lock:   cstr "ERR lock2: "
s_err_res:    cstr "ERR make_resident: "
s_err_map:    cstr "ERR map_gpu_va: "
s_err_pwait:  cstr "ERR wait_paging_fence: "
s_err_cs:     cstr "ERR cs_emit_dispatch: "
s_err_sub:    cstr "ERR submit_command: "
s_err_sig:    cstr "ERR signal_fence_gpu2: "
s_err_wait:   cstr "ERR wait_fence_cpu: "
s_err_inv:    cstr "ERR invalidate_cache: "
s_err_state:  cstr "ERR get_device_state: "

align 8
file_end:

// ============================================================================
// BSS (Zero-Initialized Buffers — 0 bytes on disk)
// ============================================================================
region bss, address=file_end
    g_out_path:  reserve u64, align=8
    g_ppm_fail:  reserve u32, align=4
    g_adapters:  reserve u8[16 * dxg.D3dkmtAdapterInfo.SIZE], align=8
    g_pq:        reserve u8[dxg.D3dkmtCreatePagingQueue.SIZE], align=8
    g_sync:      reserve u8[dxg.D3dkmtCreateSynchronizationObject2.SIZE], align=8
    g_qc_priv:   reserve u8[QC_ALLOC_PRIV_SIZE], align=8
    g_ainfo:     reserve u8[dxg.D3dddiAllocationInfo2.SIZE], align=8
    g_calloc:    reserve u8[dxg.D3dkmtCreateAllocation.SIZE], align=8
    g_alloc_arr: reserve u32[4], align=8
    g_cpu_va:    reserve u64, align=8
    g_pfence:    reserve u64, align=8
    g_mapva:     reserve u8[dxg.D3dddiMapGpuVirtualAddress.SIZE], align=8
    g_artifact:  reserve shir.ShaderArtifact, align=8
    g_consts:    reserve u32[16], align=16
    g_pm4:       reserve pm4.Pm4Stream, align=8
    g_desc:      reserve cs.CsDispatchDesc, align=8
    g_submit:    reserve u8[dxg.D3dkmtSubmitCommand.SIZE], align=8
    g_dstate:    reserve u8[dxg.D3dkmtGetDeviceState.SIZE], align=8
    g_ppm_hdr:   reserve u8[32], align=8
    g_rgb_buf:   reserve u8[RGB_BYTES], align=16
    mem_end:
end
