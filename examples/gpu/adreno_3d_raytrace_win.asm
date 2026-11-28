// examples/gpu/adreno_3d_raytrace_win.asm — Native Windows 11 ARM64 Bare-Metal Adreno X1-85 3D Raytracer (.exe)
// ZERO MSVC, ZERO clang, ZERO linker, ZERO CRT, ZERO D3D12, ZERO Vulkan, ZERO DXIL, ZERO HLSL, ZERO Mesa!
// 100% pure selfhosted Kyogre AArch64 assembly:
//   1. Declares a portable 3D raytracing compute shader (`shader compute raytrace_3d_win, local=(8, 8, 1)`)
//      with dynamic orbiting key-light uniforms (`u_lx`, `u_ly`, `u_lz`) and native top-down BGRA8 output
//   2. Lowers it AT ASSEMBLY TIME via `k_rt: emit raytrace_3d_win as adreno_a7xx` directly into PE32+ .rdata
//   3. Calls Windows `gdi32.dll!D3DKMT*` directly to submit raw Adreno A7xx PM4 IB1 to live Adreno X1-85 GPU
//   4. Displays live 65,536-thread GPU-raytraced 3D Phong sphere + cast-shadowed checkerboard + sky in a
//      resizable native Win32 window via zero-copy `StretchDIBits` (SPACE=pause light orbit, ESC=exit)
//   5. Supports `--snapshot <path.ppm>` headless mode: renders hero frame, verifies all 65,536 pixels +
//      6 scene landmarks + exec_state=1, and writes a 196,623-byte P6 PPM
//
// Build (byte-for-byte identical under ./kyogre-selfhost and ./kyogre):
//   ./kyogre-selfhost as --arch aarch64 -I . examples/gpu/adreno_3d_raytrace_win.asm -o adreno_3d_raytrace.exe
// Usage on Windows 11 ARM64:
//   adreno_3d_raytrace.exe                        (live interactive 640x640 window; SPACE=pause, ESC=exit)
//   adreno_3d_raytrace.exe --snapshot out.ppm     (headless hero-frame verify + 256x256 P6 PPM)

bits 64
org 0

import "std/abi/pe64.asm" as pe
import "std/pe64_exe.asm" as peexe
import "std/abi/win32.asm" as w32
import "std/abi/dxg.asm" as dxg
import "std/mem.asm" as mem
import "std/cli.asm" as cli
import "std/os/win32_io.asm" as wio
import "std/os/win32_window.asm" as wnd
import "std/gfx/math3d.asm" as m3d
import "std/gfx/ppm.asm" as ppm
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/adreno/pm4.asm" as pm4
import "std/gpu/adreno/compute.asm" as cs
import "std/gpu/dxg/win32.asm" as dxgw

// ============================================================================
// First-Class Portable 3D Raytracing Compute Shader (Dynamic Key Light, BGRA8)
// ============================================================================
shader compute raytrace_3d_win, local=(8, 8, 1)
    buffer fb @ 0
    uniform width @ 0
    uniform u_lx  @ 1
    uniform u_ly  @ 2
    uniform u_lz  @ 3

    let gx   @ v0
    let gy   @ v1
    let rdx  @ v2
    let rdy  @ v3
    let rdz  @ v4
    let cr   @ v5
    let cg   @ v6
    let cb   @ v7
    let t    @ v8
    let px   @ v9
    let py   @ v10
    let pz   @ v11
    let nx   @ v12
    let ny   @ v13
    let nz   @ v14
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
    tmp2 = 0.0078125
    rdx  = fmul(tmp0, tmp2)
    rdx  = fsub(rdx, one)

    tmp0 = u32_to_f32(gy)
    tmp0 = fadd(tmp0, tmp1)
    tmp0 = fmul(tmp0, tmp2)
    rdy  = fsub(one, tmp0)
    rdz  = 1.8

    // Normalize ray direction via hardware SFU rsq
    tmp0 = fmul(rdx, rdx)
    tmp0 = fma(rdy, rdy, tmp0)
    tmp0 = fma(rdz, rdz, tmp0)
    tmp1 = frsq(tmp0)
    rdx  = fmul(rdx, tmp1)
    rdy  = fmul(rdy, tmp1)
    rdz  = fmul(rdz, tmp1)

    // Dynamic unit directional key light from per-frame uniforms!
    lx = u_lx
    ly = u_ly
    lz = u_lz

    // Sphere: center = (0.0, 0.35, 0.0), R = 0.9; eye = (0.0, 0.35, -2.8)
    tmp0 = -2.8
    b    = fmul(tmp0, rdz)
    tmp1 = 7.03
    tmp2 = fmul(b, b)
    disc = fsub(tmp2, tmp1)

    if f32 disc > zero then
        tmp0 = fsqrt(disc)
        tmp1 = fneg(b)
        t    = fsub(tmp1, tmp0)

        px = fmul(t, rdx)
        py = fmul(t, rdy)
        tmp0 = -2.8
        pz = fma(t, rdz, tmp0)

        tmp0 = 1.1111111
        nx = fmul(px, tmp0)
        ny = fmul(py, tmp0)
        nz = fmul(pz, tmp0)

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

        tmp0 = 0.14
        tmp1 = 0.86
        tmp2 = fma(ndl, tmp1, tmp0)

        tmp0 = 0.16
        cr   = fmul(tmp0, tmp2)
        tmp0 = 0.48
        cg   = fmul(tmp0, tmp2)
        tmp0 = 0.94
        cb   = fmul(tmp0, tmp2)

        tmp0 = 0.85
        cr   = fma(spec, tmp0, cr)
        cg   = fma(spec, tmp0, cg)
        cb   = fma(spec, tmp0, cb)
    else
        tmp0 = -0.002
        if f32 rdy < tmp0 then
            tmp1 = -0.9
            tmp2 = frcp(rdy)
            t    = fmul(tmp1, tmp2)

            px   = fmul(t, rdx)
            tmp0 = -2.8
            pz   = fma(t, rdz, tmp0)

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

            // Cast shadow ray toward orbiting key light L
            py   = -0.9
            b    = fmul(px, lx)
            b    = fma(py, ly, b)
            b    = fma(pz, lz, b)
            tmp0 = fmul(px, px)
            tmp0 = fma(py, py, tmp0)
            tmp0 = fma(pz, pz, tmp0)
            tmp1 = 0.81
            tmp0 = fsub(tmp0, tmp1)
            tmp2 = fmul(b, b)
            disc = fsub(tmp2, tmp0)

            if f32 b < zero then
                if f32 disc > zero then
                    tmp0 = 0.25
                    cr   = fmul(cr, tmp0)
                    cg   = fmul(cg, tmp0)
                    cb   = fmul(cb, tmp0)
                end
            end

            // Distance fog toward horizon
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
            tmp0 = fmax(rdy, zero)
            tmp1 = fsub(one, tmp0)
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

    // Clamp [0, 1], scale 255, pack Windows native BGRA8: 0xff000000 | R<<16 | G<<8 | B
    c255 = 255.0
    cb = fmax(cb, zero)
    cb = fmin(cb, one)
    cb = fmul(cb, c255)
    outp = f32_to_u32(cb)

    cg = fmax(cg, zero)
    cg = fmin(cg, one)
    cg = fmul(cg, c255)
    lim = f32_to_u32(cg)
    lim = lim << 8
    outp = outp | lim

    cr = fmax(cr, zero)
    cr = fmin(cr, one)
    cr = fmul(cr, c255)
    iter = f32_to_u32(cr)
    iter = iter << 16
    outp = outp | iter
    outp = outp | 0xff000000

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
WIN_W      = 640
WIN_H      = 640
IMG_PIXELS = IMG_W * IMG_H
RGBA_BYTES = IMG_PIXELS * 4
RGB_BYTES  = IMG_PIXELS * 3

GRID_X     = IMG_W >> 3
GRID_Y     = IMG_H >> 3
GRID_Z     = 1

GPU_ALLOC_PAGES = 80
GPU_ALLOC_BYTES = GPU_ALLOC_PAGES * 4096
OFF_SHADER      = 0x1000
OFF_FB          = 0x10000
QC_ALLOC_PRIV_SIZE = 304

struct GpuApp
    adapter:     u32
    device:      u32
    context:     u32
    alloc:       u32
    cpu_va:      u64
    gpu_va:      u64
    fence_val:   u64
    snap_path:   u64
    angle_f32:   f32
    paused:      u32
    space_prev:  u32
    _pad0:       u32
end

// ============================================================================
// PE32+ ARM64 Headers (RVA == FileOffset across .text, .rdata, .data)
// ============================================================================
emit peexe.headers(machine=pe.IMAGE_FILE_MACHINE_ARM64, entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=DATA_VSIZE, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)

// ============================================================================
// .text Section
// ============================================================================
text_start:

emit mem.text
emit cli.text
emit wio.text
emit wnd.text
emit m3d.text
emit ppm.text
emit pm4.text
emit cs.text
emit dxgw.text

// render_gpu_frame(s0 = orbit_angle_rad) -> x0 = 0 on ok, negative NTSTATUS on error
align 4
render_gpu_frame:
    frame save x29, x30, x19..x22 align 16
        addr x19, g_app

        // Rotate base unit key light (0.550412, 0.720539, -0.420314) around Y axis
        bl m3d.sincos_f32           // s0 = sin, s1 = cos
        addr x9, f_light_base
        ldr s2, [x9, 0]             // lx0 = 0.550412
        ldr s3, [x9, 4]             // ly0 = 0.720539
        ldr s4, [x9, 8]             // lz0 = -0.420314
        // lx' = lx0*cos - lz0*sin
        fmul s5, s2, s1
        fmsub s5, s4, s0, s5
        // lz' = lx0*sin + lz0*cos
        fmul s6, s2, s0
        fmadd s6, s4, s1, s6

        // Update shader constant buffer (2 vec4s = c[0..7]):
        //   c0:c1 = fb_gpu_va, c2 = IMG_W, c3 = lx', c4 = ly0, c5 = lz'
        addr x9, g_consts
        ldr x10, [x19, GpuApp.gpu_va]
        add x10, x10, OFF_FB
        str w10, [x9, k_rt.BUF_CBASE * 4]
        lsr x11, x10, 32
        str w11, [x9, (k_rt.BUF_CBASE + 1) * 4]
        mov w11, IMG_W
        str w11, [x9, k_rt.USER_CBASE * 4]
        str s5,  [x9, (k_rt.USER_CBASE + 1) * 4]
        str s3,  [x9, (k_rt.USER_CBASE + 2) * 4]
        str s6,  [x9, (k_rt.USER_CBASE + 3) * 4]
        str wzr, [x9, (k_rt.USER_CBASE + 4) * 4]
        str wzr, [x9, (k_rt.USER_CBASE + 5) * 4]

        // Rebuild PM4 IB1 at GPU buffer +0
        addr x0, g_pm4
        ldr x1, [x19, GpuApp.cpu_va]
        mov x2, 1024
        bl pm4.pm4_init

        addr x9, g_desc
        ldr x10, [x19, GpuApp.gpu_va]
        add x10, x10, OFF_SHADER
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
        mov w10, 2                  // upload 2 vec4s (c0..c7: buf0 VA + width + u_lx/y/z)
        str w10, [x9, cs.CsDispatchDesc.const_upload_vec4s]
        str wzr, [x9, cs.CsDispatchDesc._pad0]

        addr x0, g_pm4
        mov x1, x9
        bl cs.cs_emit_dispatch
        cbnz x0, .rgf_cs_ok
        mov x0, -1
        b .rgf_ret
.rgf_cs_ok:
        addr x0, g_pm4
        bl pm4.pm4_len_bytes
        mov w20, w0                 // ib1_len
        dsb sy

        // Submit raw PM4 IB1 to Adreno X1-85 via gdi32.dll!D3DKMTSubmitCommand
        addr x0, g_submit
        mov x1, dxg.D3dkmtSubmitCommand.SIZE
        bl mem.zero
        addr x9, g_submit
        ldr x10, [x19, GpuApp.gpu_va]
        str x10, [x9, dxg.D3dkmtSubmitCommand.command_buffer]
        str w20, [x9, dxg.D3dkmtSubmitCommand.command_length]
        mov w10, 1
        str w10, [x9, dxg.D3dkmtSubmitCommand.broadcast_context_count]
        ldr w10, [x19, GpuApp.context]
        str w10, [x9, dxg.D3dkmtSubmitCommand.broadcast_context]

        mov x0, x9
        bl dxgw.d3dkmt_submit_command
        cmp x0, 0
        b.lt .rgf_ret

        // Increment fence value, signal on GPU, wait on CPU
        ldr x21, [x19, GpuApp.fence_val]
        add x21, x21, 1
        str x21, [x19, GpuApp.fence_val]

        ldr w0, [x19, GpuApp.context]
        addr x10, g_sync
        ldr w1, [x10, dxg.D3dkmtCreateSynchronizationObject2.sync_object]
        mov x2, x21
        bl dxgw.d3dkmt_signal_fence_gpu2
        cmp x0, 0
        b.lt .rgf_ret

        ldr w0, [x19, GpuApp.device]
        addr x10, g_sync
        ldr w1, [x10, dxg.D3dkmtCreateSynchronizationObject2.sync_object]
        mov x2, x21
        bl dxgw.d3dkmt_wait_fence_cpu
        cmp x0, 0
        b.lt .rgf_ret

        // Invalidate CPU cache across framebuffer
        ldr w0, [x19, GpuApp.device]
        ldr w1, [x19, GpuApp.alloc]
        mov x2, OFF_FB
        movi x3, RGBA_BYTES
        bl dxgw.d3dkmt_invalidate_cache
        dsb sy
        mov x0, 0
.rgf_ret:
    end
    ret

// ============================================================================
// Main Entry Point
// ============================================================================
align 4
main_entry:
    frame save x29, x30, x19..x26, locals(ppm_hdr: u8[32]) align 16
        addr x19, g_app
        addr x20, g_con

        // 1. Console I/O & CLI `--snapshot <path.ppm>` parsing
        mov x0, x20
        bl wio.con_init
        bl wio.get_cmdline
        addr x1, s_flag_snap
        addr x2, g_snap_buf
        mov x3, 256
        bl cli.find_flag_value
        str x0, [x19, GpuApp.snap_path]

        // 2. Enumerate WDDM adapters & pick Qualcomm Adreno X1-85 hardware render GPU
        mov x0, dxg.ENUMADAPTERS_INCLUDE_COMPUTE_ONLY | dxg.ENUMADAPTERS_INCLUDE_DISPLAY_ONLY
        addr x1, g_adapters
        mov w2, 16
        bl dxgw.d3dkmt_enum_adapters3
        cmp x1, 0
        b.ge .enum_ok
        mov x3, x1
        addr x2, s_st_enum
        b .fail
.enum_ok:
        mov x21, x0
        mov x22, 0
        mov w23, 0
.enum_lp:
        cmp x22, x21
        b.hs .enum_done
        addr x9, g_adapters
        mov x1, dxg.D3dkmtAdapterInfo.SIZE
        mul x2, x22, x1
        add x9, x9, x2
        ldr w24, [x9, dxg.D3dkmtAdapterInfo.adapter_handle]
        mov w0, w24
        bl dxgw.d3dkmt_query_adapter_type
        cbnz w23, .cls_adp
        tst w0, dxg.ADAPTERTYPE_RENDER_SUPPORTED
        b.eq .cls_adp
        tst w0, dxg.ADAPTERTYPE_COMPUTE_ONLY
        b.ne .cls_adp
        tst w0, dxg.ADAPTERTYPE_SOFTWARE_DEVICE
        b.ne .cls_adp
        mov w23, w24
        b .nx_adp
.cls_adp:
        mov w0, w24
        bl dxgw.d3dkmt_close_adapter
.nx_adp:
        add x22, x22, 1
        b .enum_lp
.enum_done:
        cbnz w23, .have_gpu
        mov x3, -1
        addr x2, s_st_nogpu
        b .fail
.have_gpu:
        str w23, [x19, GpuApp.adapter]

        // 3. Create Device, Paging Queue, Virtual Context (node 0), Monitored Fence
        mov w0, w23
        bl dxgw.d3dkmt_create_device
        cmp x1, 0
        b.ge .dev_ok
        mov x3, x1
        addr x2, s_st_dev
        b .fail
.dev_ok:
        str w0, [x19, GpuApp.device]

        ldr w0, [x19, GpuApp.device]
        addr x1, g_pq
        bl dxgw.d3dkmt_create_paging_queue
        cmp x0, 0
        b.ge .pq_ok
        mov x3, x0
        addr x2, s_st_pq
        b .fail
.pq_ok:
        ldr w0, [x19, GpuApp.device]
        mov w1, 0
        mov w2, 0
        bl dxgw.d3dkmt_create_context
        cmp x1, 0
        b.ge .ctx_ok
        mov x3, x1
        addr x2, s_st_ctx
        b .fail
.ctx_ok:
        str w0, [x19, GpuApp.context]

        ldr w0, [x19, GpuApp.device]
        mov x1, 0
        addr x2, g_sync
        bl dxgw.d3dkmt_create_monitored_fence
        cmp x0, 0
        b.ge .sync_ok
        mov x3, x0
        addr x2, s_st_sync
        b .fail
.sync_ok:

        // 4. Create 320 KiB GPU Allocation (Qualcomm 304B priv_drv_data)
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
        ldr w1, [x19, GpuApp.device]
        str w1, [x9, dxg.D3dkmtCreateAllocation.device]
        mov w1, 1
        str w1, [x9, dxg.D3dkmtCreateAllocation.alloc_count]
        addr x1, g_ainfo
        str x1, [x9, dxg.D3dkmtCreateAllocation.allocation_info]

        mov x0, x9
        bl dxgw.d3dkmt_create_alloc2
        cmp x0, 0
        b.ge .alloc_ok
        mov x3, x0
        addr x2, s_st_alloc
        b .fail
.alloc_ok:
        addr x9, g_ainfo
        ldr w25, [x9, dxg.D3dddiAllocationInfo2.allocation]
        str w25, [x19, GpuApp.alloc]

        // 5. Lock2, MakeResident, MapGpuVirtualAddress, wait max paging fence
        ldr w0, [x19, GpuApp.device]
        mov w1, w25
        add x2, x19, GpuApp.cpu_va
        bl dxgw.d3dkmt_lock2
        cmp x0, 0
        b.ge .lock_ok
        mov x3, x0
        addr x2, s_st_lock
        b .fail
.lock_ok:
        addr x9, g_alloc_arr
        str w25, [x9]
        addr x10, g_pq
        ldr w0, [x10, dxg.D3dkmtCreatePagingQueue.paging_queue]
        mov x1, x9
        mov w2, 1
        addr x3, g_pfence
        bl dxgw.d3dkmt_make_resident
        cmp x0, 0
        b.ge .res_ok
        mov x3, x0
        addr x2, s_st_res
        b .fail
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

        mov x0, x9
        bl dxgw.d3dkmt_map_gpu_va
        cmp x0, 0
        b.ge .map_ok
        mov x3, x0
        addr x2, s_st_map
        b .fail
.map_ok:
        addr x9, g_mapva
        ldr x10, [x9, dxg.D3dddiMapGpuVirtualAddress.virtual_address]
        str x10, [x19, GpuApp.gpu_va]
        ldr x2,  [x9, dxg.D3dddiMapGpuVirtualAddress.paging_fence_value]
        addr x10, g_pfence
        ldr x4, [x10]
        cmp x2, x4
        csel x2, x2, x4, hi
        cbz x2, .pg_done
        ldr w0, [x19, GpuApp.device]
        addr x10, g_pq
        ldr w1, [x10, dxg.D3dkmtCreatePagingQueue.sync_object]
        bl dxgw.d3dkmt_wait_fence_cpu
        cmp x0, 0
        b.ge .pg_done
        mov x3, x0
        addr x2, s_st_pwait
        b .fail
.pg_done:

        // 6. Zero GPU memory, copy pre-lowered native Adreno A7xx `ir3` shader (`k_rt`) into GPU VA +OFF_SHADER
        ldr x0, [x19, GpuApp.cpu_va]
        mov x1, OFF_FB
        bl mem.zero
        ldr x0, [x19, GpuApp.cpu_va]
        add x0, x0, OFF_FB
        mov x1, 0x55
        movi x2, RGBA_BYTES
        bl mem.set

        ldr x0, [x19, GpuApp.cpu_va]
        add x0, x0, OFF_SHADER
        addr x1, k_rt
        mov x2, k_rt.SIZE
        bl mem.copy

        // Populate ShaderArtifact from compile-time `k_rt.*` metadata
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

        // Branch on `--snapshot <path.ppm>` vs Live Win32 Window Mode
        ldr x9, [x19, GpuApp.snap_path]
        cbz x9, .live_mode

        // ---- Headless Snapshot & Verification Mode ----
        fmov s0, wzr                // angle = 0.0 (hero lighting)
        bl render_gpu_frame
        cmp x0, 0
        b.ge .snap_ren_ok
        mov x3, x0
        addr x2, s_st_sub
        b .fail
.snap_ren_ok:
        ldr w0, [x19, GpuApp.device]
        mov w1, dxg.D3DKMT_DEVICESTATE_EXECUTION
        addr x2, g_dstate
        bl dxgw.d3dkmt_get_device_state

        // Verify ALL 65,536 BGRA8 pixels (alpha == 0xff) + 6 geometric landmarks!
        ldr x9, [x19, GpuApp.cpu_va]
        add x9, x9, OFF_FB
        mov x21, 0                  // errors = 0
        mov x11, 0
        movi x12, IMG_PIXELS
.v_lp:
        cmp x11, x12
        b.hs .v_done
        ldr w0, [x9, x11, lsl 2]
        lsr w1, w0, 24
        cmp w1, 0xff
        b.eq .v_ok
        add x21, x21, 1
.v_ok:
        add x11, x11, 1
        b .v_lp
.v_done:
        // BGRA8 layout: B=[7:0], G=[15:8], R=[23:16], A=[31:24]
        // Landmark 1: Sky (16, 16) -> B > G > R, B >= 130
        movi x11, (16 * IMG_W + 16) * 4
        ldr w0, [x9, x11]
        and w3, w0, 0xff            // B
        ubfx w2, w0, 8, 8           // G
        ubfx w1, w0, 16, 8          // R
        cmp w3, w2
        b.le .lm_fail
        cmp w2, w1
        b.le .lm_fail
        cmp w3, 130
        b.lo .lm_fail

        // Landmark 2: Sphere center (128, 128) -> B > R + 60, B >= 120
        movi x11, (128 * IMG_W + 128) * 4
        ldr w0, [x9, x11]
        and w3, w0, 0xff            // B
        ubfx w1, w0, 16, 8          // R
        add w1, w1, 60
        cmp w3, w1
        b.le .lm_fail
        cmp w3, 120
        b.lo .lm_fail

        // Landmark 3: Sphere specular highlight (152, 84) -> R >= 200
        movi x11, (84 * IMG_W + 152) * 4
        ldr w4, [x9, x11]
        ubfx w1, w4, 16, 8          // R
        cmp w1, 200
        b.lo .lm_fail

        // Landmark 4: Dark shadow side of sphere (92, 164) -> B < center B
        movi x11, (164 * IMG_W + 92) * 4
        ldr w5, [x9, x11]
        and w2, w5, 0xff            // shadow B
        cmp w2, w3
        b.hs .lm_fail

        // Landmark 5: Ivory floor tile inside cast shadow (40, 180) -> R < 100
        movi x11, (180 * IMG_W + 40) * 4
        ldr w6, [x9, x11]
        ubfx w1, w6, 16, 8
        cmp w1, 100
        b.hs .lm_fail

        // Landmark 6: Lit ivory floor tile (200, 232) -> R >= 200
        movi x11, (232 * IMG_W + 200) * 4
        ldr w7, [x9, x11]
        ubfx w1, w7, 16, 8
        cmp w1, 200
        b.lo .lm_fail
        b .lm_done
.lm_fail:
        add x21, x21, 1
.lm_done:
        cbnz x21, .snap_verify_fail
        addr x9, g_dstate
        ldr w0, [x9, dxg.D3dkmtGetDeviceState.state_data]
        cmp w0, dxg.D3DKMT_DEVICEEXECUTION_ACTIVE
        b.ne .snap_verify_fail

        // Pack BGRA8 -> P6 PPM and write to `--snapshot` path!
        movi x0, RGB_BYTES
        bl wio.vmem_alloc
        mov x22, x0

        mov x0, x22
        ldr x1, [x19, GpuApp.cpu_va]
        add x1, x1, OFF_FB
        mov w2, IMG_W
        mov w3, IMG_H
        mov w4, IMG_W * 4
        mov w5, 1                   // is_bgra = 1!
        mov w6, 0
        bl ppm.pack_rgba8

        add x0, sp, frame.ppm_hdr
        mov w1, IMG_W
        mov w2, IMG_H
        bl ppm.write_header
        mov x2, x0
        ldr x0, [x19, GpuApp.snap_path]
        add x1, sp, frame.ppm_hdr
        mov x3, x22
        movi x4, RGB_BYTES
        bl wio.file_write_two
        mov x23, x0

        mov x0, x22
        bl wio.vmem_free

        cbnz x23, .snap_ok_msg
        mov x3, -1
        addr x2, s_st_ppm
        b .fail
.snap_verify_fail:
        mov x3, x21
        addr x2, s_st_ver
        b .fail
.snap_ok_msg:
        mov x0, x20
        addr x1, s_snap_ok
        bl wio.con_puts
        b .teardown_ok

        // ---- Live Interactive Win32 Window Mode ----
.live_mode:
        bl wio.get_module_handle
        mov x1, x0
        addr x0, g_win
        addr x2, s_win_cls
        addr x3, s_win_title
        mov w4, WIN_W
        mov w5, WIN_H
        mov w6, 1                   // show = 1
        addr x7, g_input
        bl wnd.win_create
        cbnz x0, .have_win
        mov x3, 0
        addr x2, s_st_win
        b .fail
.have_win:
        mov x22, x0                 // hwnd

        mov x0, x20
        addr x1, s_live_msg
        bl wio.con_puts
        addr x0, g_clk
        bl wio.clock_init

.live_loop:
        addr x0, g_win
        bl wnd.win_poll_events
        cbz w0, .teardown_ok

        // Toggle pause on SPACE edge (or hold SPACE? Edge toggle is super ergonomic!)
        addr x0, g_input
        mov w1, w32.VK_SPACE
        bl wnd.win_key_down
        ldr w9, [x19, GpuApp.space_prev]
        str w0, [x19, GpuApp.space_prev]
        cbz w0, .no_toggle
        cbnz w9, .no_toggle
        ldr w10, [x19, GpuApp.paused]
        eor w10, w10, 1
        str w10, [x19, GpuApp.paused]
.no_toggle:
        ldr w10, [x19, GpuApp.paused]
        cbnz w10, .do_frame
        addr x0, g_clk
        bl wio.clock_elapsed_f32
        addr x9, f_orbit_speed
        ldr s1, [x9]
        fmul s0, s0, s1
        str s0, [x19, GpuApp.angle_f32]
.do_frame:
        ldr s0, [x19, GpuApp.angle_f32]
        bl render_gpu_frame
        cmp x0, 0
        b.lt .teardown_err

        // Zero-copy blit GPU framebuffer -> Win32 HWND (handles window resize cleanly!)
        addr x9, g_input
        ldr w23, [x9, wnd.WinInput.client_w]
        ldr w24, [x9, wnd.WinInput.client_h]
        cbz w23, .live_loop
        cbz w24, .live_loop
        mov x0, x22
        bl wnd.win_get_dc
        cbz x0, .live_loop
        mov x25, x0
        ldr x1, [x19, GpuApp.cpu_va]
        add x1, x1, OFF_FB
        mov w2, IMG_W
        mov w3, IMG_H
        mov w4, w23
        mov w5, w24
        bl dxgw.gdi_blit_bgra
        mov x0, x22
        mov x1, x25
        bl wnd.win_release_dc
        b .live_loop

.teardown_err:
        mov x26, x0
        b .do_teardown
.teardown_ok:
        mov x26, 0
.do_teardown:
        ldr w0, [x19, GpuApp.device]
        ldr w1, [x19, GpuApp.alloc]
        bl dxgw.d3dkmt_unlock2

        addr x9, g_alloc_arr
        ldr w1, [x19, GpuApp.alloc]
        str w1, [x9]
        ldr w0, [x19, GpuApp.device]
        mov x1, x9
        mov w2, 1
        bl dxgw.d3dkmt_destroy_alloc2

        ldr w0, [x19, GpuApp.context]
        bl dxgw.d3dkmt_destroy_context

        addr x10, g_sync
        ldr w0, [x10, dxg.D3dkmtCreateSynchronizationObject2.sync_object]
        bl dxgw.d3dkmt_destroy_syncobj

        addr x10, g_pq
        ldr w0, [x10, dxg.D3dkmtCreatePagingQueue.paging_queue]
        bl dxgw.d3dkmt_destroy_paging_queue

        ldr w0, [x19, GpuApp.device]
        bl dxgw.d3dkmt_destroy_device

        ldr w0, [x19, GpuApp.adapter]
        bl dxgw.d3dkmt_close_adapter

        cbz x26, .exit_zero
        mov x3, x26
        addr x2, s_st_sub
        b .fail
.exit_zero:
        mov w0, 0
        bl wio.exit_process

.fail:
        mov x0, x20
        addr x1, s_err_pfx
        bl wio.con_fail
    end

align 0x1000
text_end:

// ============================================================================
// .rdata Section (Composed PE32+ Imports, Native Adreno A7xx `ir3` Shader, Strings)
// ============================================================================
rdata_start:
iat_start:
emit wio.iat
emit wnd.iat
emit dxgw.iat
iat_end:

idt_start:
emit wio.idt
emit wnd.idt
emit dxgw.idt
fill 20, 0
idt_end:

emit wio.rdata
emit wnd.rdata
emit dxgw.rdata

// Assembly-time lowered native Adreno A7xx `ir3` 3D raytracer binary!
align 128
k_rt:
    emit raytrace_3d_win as adreno_a7xx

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

align 16
f_light_base:  f32 0.550412, 0.720539, -0.420314, 0.0
f_orbit_speed: f32 0.9

s_win_cls:   cstr "KyogreAdrenoRTWnd"
s_win_title: cstr "Kyogre Bare-Metal Adreno X1-85 3D Raytracer (Pure ir3 — SPACE=pause, ESC=exit)"
s_flag_snap: cstr "--snapshot"
s_live_msg:  cstr "Kyogre Adreno X1-85 3D Raytracer live (SPACE=pause light orbit, ESC=exit)...\n"
s_snap_ok:   cstr "ADRENO_WIN32_3D_RAYTRACE_PROVEN\n"
s_err_pfx:   cstr "ADRENO_WIN32_FAIL: "
s_st_win:    cstr "CreateWindow"
s_st_enum:   cstr "D3DKMTEnumAdapters3"
s_st_nogpu:  cstr "NoAdrenoRenderGPU"
s_st_dev:    cstr "D3DKMTCreateDevice"
s_st_pq:     cstr "D3DKMTCreatePagingQueue"
s_st_ctx:    cstr "D3DKMTCreateContextVirtual"
s_st_sync:   cstr "D3DKMTCreateSynchronizationObject2"
s_st_alloc:  cstr "D3DKMTCreateAllocation2"
s_st_lock:   cstr "D3DKMTLock2"
s_st_res:    cstr "D3DKMTMakeResident"
s_st_map:    cstr "D3DKMTMapGpuVirtualAddress"
s_st_pwait:  cstr "WaitPagingFence"
s_st_sub:    cstr "D3DKMTSubmitCommand"
s_st_ver:    cstr "Verify65536Pixels"
s_st_ppm:    cstr "WritePPM"

align 0x1000
rdata_end:

// ============================================================================
// .data Section (16 KiB Zero-Filled RAM, 512 Bytes on Disk)
// ============================================================================
data_start:
DATA_VSIZE = 0x4000

fill 0x200, 0

region demo_data, address=data_start
    g_app:       reserve GpuApp, align=16
    g_con:       reserve wio.WinConsole, align=8
    g_clk:       reserve wio.WinClock, align=8
    g_win:       reserve wnd.WinWindow, align=8
    g_input:     reserve u8[wnd.WIN_INPUT_SIZE], align=16
    g_snap_buf:  reserve u8[256], align=8
    g_adapters:  reserve u8[16 * dxg.D3dkmtAdapterInfo.SIZE], align=8
    g_pq:        reserve u8[dxg.D3dkmtCreatePagingQueue.SIZE], align=8
    g_sync:      reserve u8[dxg.D3dkmtCreateSynchronizationObject2.SIZE], align=8
    g_qc_priv:   reserve u8[QC_ALLOC_PRIV_SIZE], align=8
    g_ainfo:     reserve u8[dxg.D3dddiAllocationInfo2.SIZE], align=8
    g_calloc:    reserve u8[dxg.D3dkmtCreateAllocation.SIZE], align=8
    g_alloc_arr: reserve u32[4], align=8
    g_pfence:    reserve u64, align=8
    g_mapva:     reserve u8[dxg.D3dddiMapGpuVirtualAddress.SIZE], align=8
    g_artifact:  reserve shir.ShaderArtifact, align=8
    g_consts:    reserve u32[16], align=16
    g_pm4:       reserve pm4.Pm4Stream, align=8
    g_desc:      reserve cs.CsDispatchDesc, align=8
    g_submit:    reserve u8[dxg.D3dkmtSubmitCommand.SIZE], align=8
    g_dstate:    reserve u8[dxg.D3dkmtGetDeviceState.SIZE], align=8
end
