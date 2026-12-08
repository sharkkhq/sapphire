// examples/gpu/raytrace_3d.asm — Portable Cross-GPU 3D Sphere Raytracer
// ONE freestanding source file using portable `do ... end`, strict W^X `std/elf64_exe.asm`,
// unified `import "std/gpu/backend.asm" as gpu`, and `emit raytrace_3d as gpu.target`!
//
// Compiles cleanly with 0 violated / 0 unproven / 0 findings across:
//   ./kyogre build --target sysv_x64 --gpu amd_rdna2   examples/gpu/raytrace_3d.asm -o /tmp/raytrace_3d
//   ./kyogre build --target sysv_x64 --gpu amd_rdna3   examples/gpu/raytrace_3d.asm -o /tmp/raytrace_3d_rdna3
//   ./kyogre build --target aapcs64  --gpu adreno_a7xx examples/gpu/raytrace_3d.asm -o /tmp/raytrace_3d_adreno
//
// Renders a 256x256 raytraced 3D cobalt-blue specular sphere over a shadowed checkerboard floor
// and sky gradient (f32 ALU, SFU fsqrt/frsq/frcp/ffloor, 4-deep nested divergent control flow),
// verifies pixel invariants, and writes `raytrace_3d.ppm` (P6 256x256).

if_arch x86
    bits 64
end
org 0x400000

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/mem.asm" as mem
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux
import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "std/gpu/backend.asm" as gpu

IMG_W       = 256
IMG_H       = 256
IMG_PIXELS  = IMG_W * IMG_H
RGBA_BYTES  = IMG_PIXELS * 4
RGB_BYTES   = IMG_PIXELS * 3
SLAB_BYTES  = 524288            // 512 KiB host-visible GPU slab
SLAB_FLAGS  = gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_SHADER_CODE

PPM_HDR_LEN = 15
S_OK1_LEN   = 37
S_OK2_LEN   = 11
S_OK3_LEN   = 13
S_OK4_LEN   = 10

// ============================================================================
// Portable 3D Raytracing Compute Shader (`emit raytrace_3d as gpu.target`)
// ============================================================================
shader compute raytrace_3d, local=(8, 8, 1)
    buffer  fb    @ 0
    uniform width @ 0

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

    tmp0 = fmul(rdx, rdx)
    tmp0 = fma(rdy, rdy, tmp0)
    tmp0 = fma(rdz, rdz, tmp0)
    tmp1 = frsq(tmp0)
    rdx  = fmul(rdx, tmp1)
    rdy  = fmul(rdy, tmp1)
    rdz  = fmul(rdz, tmp1)

    lx = 0.550412
    ly = 0.720539
    lz = -0.420314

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

    lim = width
    off = gy * lim
    off = off + gx
    off = off << 2
    store32 fb[off], outp
    end_shader
end

// Strict W^X ELF64 Header (auto-selects EM_X86_64 vs EM_AARCH64)
ehdr:
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// ============================================================================
// Portable Machine-Checkable Contracts
// ============================================================================
contract print_cstr
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 32
    stack_net 0
end

contract print_u64
    inputs    abi.arg0
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 96
    stack_net 0
end

contract print_hex
    inputs    abi.arg0
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 96
    stack_net 0
end

contract write_ppm_rgb
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end

contract _start
    outputs   none
    clobbers  abi.volatile_gp, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, flags
    noreturn
end

// ============================================================================
// Portable Helpers (`do ... end`)
// ============================================================================
align 16
print_cstr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        frame save abi.lr, align 16
            a2 = a1
            a1 = a0
            a0 = sys.STDOUT
            invoke linux.write_all
        end
        ret
    end

align 16
print_u64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
        frame save abi.lr, locals(buf: u8[32]), align 16
            a2 = a0
            addr_stack @a0, frame.buf
            a1 = 32
            invoke fmt.u64_dec
            if r1 ~= 0 then
                a2 = r0
                addr_stack @a1, frame.buf
                a0 = sys.STDOUT
                invoke linux.write_all
            end
        end
        ret
    end

align 16
print_hex:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
        frame save abi.lr, locals(buf: u8[32]), align 16
            a2 = a0
            addr_stack @a0, frame.buf
            a1 = 32
            invoke fmt.u64_hex
            if r1 ~= 0 then
                a2 = r0
                addr_stack @a1, frame.buf
                a0 = sys.STDOUT
                invoke linux.write_all
            end
        end
        ret
    end

align 16
write_ppm_rgb:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let src @ abi.s0, dst @ abi.s1, fd @ abi.s2, cnt @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            src = a0
            addr @dst, g_rgb_buf
            movi @cnt, IMG_PIXELS
            while cnt >u 0 do
                t0:32 = mem32[src]
                mem8[dst] = t0:32
                t1:32 = t0:32
                t1:32 >>= 8
                mem8[dst + 1] = t1:32
                t0:32 >>= 16
                mem8[dst + 2] = t0:32
                src += 4
                dst += 3
                cnt -= 1
            end

            a0 = sys.AT_FDCWD
            addr @a1, s_ppm_path
            a2 = sys.O_WRCREAT
            a3 = 420                // 0644
            invoke linux.openat
            fd = r0
            if fd <s 0 then
                r0 = -1
            else
                a0 = fd
                addr @a1, s_ppm_hdr
                a2 = PPM_HDR_LEN
                invoke linux.write_all
                if r0 <s 0 then
                    a0 = fd
                    invoke linux.close
                    r0 = -1
                else
                    a0 = fd
                    addr @a1, g_rgb_buf
                    movi @a2, RGB_BYTES
                    invoke linux.write_all
                    cnt = r0
                    a0 = fd
                    invoke linux.close
                    if cnt <s 0 then
                        r0 = -1
                    else
                        r0 = 0
                    end
                end
            end
        end
        ret
    end

// ============================================================================
// Portable Entry Point
// ============================================================================
align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let fb @ abi.s0, bright @ abi.s1, alpha_ok @ abi.s2, idx @ abi.s3, ec @ abi.s4

        ec = 1

        // 1. Open unified GPU device
        addr @a0, g_dev
        invoke gpu.dev_open
        if r0 ~= 0 then
            goto .exit_now
        end

        // 2. Allocate 512 KiB host-visible coherent GPU slab
        ec = 2
        addr @a0, g_dev
        movi @a1, SLAB_BYTES
        a2 = SLAB_FLAGS
        addr @a3, g_slab
        invoke gpu.slab_alloc
        if r0 ~= 0 then
            goto .fail_close
        end

        // 3. Initialize GpuArena & sub-allocate IB (4 KiB) and 256x256 RGBA framebuffer
        ec = 3
        addr @a0, g_arena
        addr @a1, g_slab
        invoke gmem.arena_init
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_arena
        a1 = 4096
        a2 = 256
        a3 = gt.GPU_MEM_CMD_BUFFER
        addr @a4, g_ib_buf
        invoke gmem.arena_alloc
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_arena
        movi @a1, RGBA_BYTES
        a2 = 256
        a3 = gt.GPU_MEM_STORAGE_BUF
        addr @a4, g_fb_buf
        invoke gmem.arena_alloc
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_fb_buf
        a1 = 0
        movi @a2, RGBA_BYTES
        invoke gmem.buf_zero
        if r0 ~= 0 then
            goto .fail_slab
        end

        // 4. Create unified compute pipeline from `emit raytrace_3d as gpu.target`
        ec = 4
        addr @a0, g_sdesc
        a1 = gt.GpuShaderDesc.SIZE
        invoke mem.zero
        addr @idx, g_sdesc
        addr @t0, sh_rt
        mem64[idx + gt.GpuShaderDesc.code_ptr] = t0
        movi @t0, sh_rt.SIZE
        mem64[idx + gt.GpuShaderDesc.code_bytes] = t0
        t0:32 = sh_rt.INSTRLEN
        mem32[idx + gt.GpuShaderDesc.instr_units] = t0:32
        t0:32 = sh_rt.FULLREGS
        mem32[idx + gt.GpuShaderDesc.full_regs] = t0:32
        t0:32 = sh_rt.CONSTVEC4S
        mem32[idx + gt.GpuShaderDesc.const_vec4s] = t0:32
        t0:32 = sh_rt.BUF_CBASE
        mem32[idx + gt.GpuShaderDesc.buf_cbase] = t0:32
        t0:32 = sh_rt.USER_CBASE
        mem32[idx + gt.GpuShaderDesc.user_cbase] = t0:32
        t0:32 = sh_rt.BRANCHSTACK
        mem32[idx + gt.GpuShaderDesc.branchstack] = t0:32
        t0:32 = sh_rt.LOCAL_X
        mem32[idx + gt.GpuShaderDesc.local_x] = t0:32
        t0:32 = sh_rt.LOCAL_Y
        mem32[idx + gt.GpuShaderDesc.local_y] = t0:32
        t0:32 = sh_rt.LOCAL_Z
        mem32[idx + gt.GpuShaderDesc.local_z] = t0:32
        t0:32 = sh_rt.NUM_BUFS
        mem32[idx + gt.GpuShaderDesc.num_bufs] = t0:32

        if_arch aarch64
            addr @a0, g_arena
            addr @a1, g_sdesc
            addr @a2, g_pipe
        elseif_arch x86
            addr @a0, g_pipe
            addr @a1, g_sdesc
            addr @a2, g_arena
        end
        invoke gpu.pipeline_create
        if r0 ~= 0 then
            goto .fail_slab
        end

        // 5. Record command buffer: begin -> dispatch 32x32x1 -> end
        ec = 5
        addr @a0, g_cb
        addr @a1, g_ib_buf
        invoke gpu.cmd_begin
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_disp
        a1 = gt.GpuDispatch.SIZE
        invoke mem.zero
        addr @idx, g_disp
        addr @t0, g_pipe
        mem64[idx + gt.GpuDispatch.pipeline_ptr] = t0
        addr @t1, g_fb_buf
        t0 = mem64[t1 + gt.GpuBuffer.gpu_va]
        mem64[idx + gt.GpuDispatch.buf_va] = t0
        t0:32 = IMG_W
        mem32[idx + gt.GpuDispatch.uniforms] = t0:32
        t0:32 = IMG_W >> 3
        mem32[idx + gt.GpuDispatch.grid_x] = t0:32
        t0:32 = IMG_H >> 3
        mem32[idx + gt.GpuDispatch.grid_y] = t0:32
        t0:32 = 1
        mem32[idx + gt.GpuDispatch.grid_z] = t0:32
        mem32[idx + gt.GpuDispatch.num_uniforms] = t0:32

        addr @a0, g_cb
        addr @a1, g_disp
        invoke gpu.cmd_dispatch
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_cb
        invoke gpu.cmd_end
        if r0 ~= 0 then
            goto .fail_slab
        end

        // 6. Submit, wait & synchronize slab for host readback
        ec = 6
        addr @a0, g_dev
        addr @a1, g_cb
        addr @a2, g_fence
        invoke gpu.submit
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_dev
        addr @a1, g_fence
        a2 = -1
        invoke gpu.wait
        if r0 ~= 0 then
            goto .fail_slab
        end

        addr @a0, g_dev
        addr @a1, g_slab
        a2 = 0
        movi @a3, SLAB_BYTES
        invoke gpu.slab_sync_host
        if r0 ~= 0 then
            goto .fail_slab
        end

        // 7. Verify rendered 3D scene invariants (alpha, specular/checkerboard brightness, cobalt sphere)
        ec = 7
        addr @idx, g_fb_buf
        fb = mem64[idx + gt.GpuBuffer.cpu_va]
        bright = 0
        alpha_ok = 0
        movi @a1, IMG_PIXELS
        idx = 0
        while idx <u a1 do
            t0:32 = mem32[fb + idx * 4]
            t1:32 = t0:32
            t1:32 >>= 24
            if t1:32 == 0xff then
                alpha_ok += 1
                t1:32 = t0:32
                t1:32 &= 0xff
                if t1:32 >=u 180 then
                    t1:32 = t0:32
                    t1:32 >>= 8
                    t1:32 &= 0xff
                    if t1:32 >=u 180 then
                        t1:32 = t0:32
                        t1:32 >>= 16
                        t1:32 &= 0xff
                        if t1:32 >=u 200 then
                            bright += 1
                        end
                    end
                end
            end
            idx += 1
        end

        movi @t0, IMG_PIXELS
        if alpha_ok ~= t0 then
            goto .fail_slab
        end
        ec = 8
        if bright <u 100 then
            goto .fail_slab
        end

        // Verify sphere center (128, 128) is cobalt blue (B > R)
        ec = 9
        movi @idx, 128 * 256 + 128
        t0:32 = mem32[fb + idx * 4]
        t1:32 = t0:32
        t1:32 &= 0xff               // R
        t0:32 >>= 16
        t0:32 &= 0xff               // B
        if t0:32 <=u t1:32 then
            goto .fail_slab
        end

        // 8. Write 256x256 P6 PPM (`raytrace_3d.ppm`)
        ec = 10
        a0 = fb
        invoke write_ppm_rgb
        if r0 ~= 0 then
            goto .fail_slab
        end

        // 9. Print verification banner
        addr @a0, s_ok1
        a1 = S_OK1_LEN
        invoke print_cstr
        movi @a0, sh_rt.SIZE
        invoke print_u64

        addr @a0, s_ok2
        a1 = S_OK2_LEN
        invoke print_cstr
        a0 = bright
        invoke print_u64

        addr @a0, s_ok3
        a1 = S_OK3_LEN
        invoke print_cstr
        movi @t0, 128 * 256 + 128
        a0:32 = mem32[fb + t0 * 4]
        invoke print_hex

        addr @a0, s_ok4
        a1 = S_OK4_LEN
        invoke print_cstr
        movi @t0, 10 * 256 + 10
        a0:32 = mem32[fb + t0 * 4]
        invoke print_hex

        addr @a0, s_nl
        a1 = 1
        invoke print_cstr

        // 10. Clean teardown & exit 0
        addr @a0, g_dev
        addr @a1, g_slab
        invoke gpu.slab_free
        addr @a0, g_dev
        invoke gpu.dev_close
        a0 = 0
        invoke linux.exit

    .fail_slab:
        addr @a0, g_dev
        addr @a1, g_slab
        invoke gpu.slab_free
    .fail_close:
        addr @a0, g_dev
        invoke gpu.dev_close
    .exit_now:
        a0 = ec
        invoke linux.exit
    end

// ============================================================================
// Emitted Libraries & Target-Lowered Shader Binary
// ============================================================================
emit mem.text
emit fmt.text
emit linux.text
emit gmem.text
emit gpu.core
emit gpu.compute
emit gpu.text

align 256
sh_rt:
    emit raytrace_3d as gpu.target

s_ok1:     byte "GPU_RAYTRACE_3D_PROVEN: shader_bytes="
s_ok1_end:
assert s_ok1_end - s_ok1 == S_OK1_LEN
s_ok2:     byte " bright_px="
s_ok2_end:
assert s_ok2_end - s_ok2 == S_OK2_LEN
s_ok3:     byte " center_px=0x"
s_ok3_end:
assert s_ok3_end - s_ok3 == S_OK3_LEN
s_ok4:     byte " sky_px=0x"
s_ok4_end:
assert s_ok4_end - s_ok4 == S_OK4_LEN
s_nl:      byte 10
s_ppm_path: byte "raytrace_3d.ppm", 0
s_ppm_hdr:  byte "P6", 10, "256 256", 10, "255", 10
s_ppm_hdr_end:
assert s_ppm_hdr_end - s_ppm_hdr == PPM_HDR_LEN

align 0x1000
text_end:

region bss, address=text_end
    g_dev:     reserve u8[gpu.GpuDevice_SIZE], align=16
    g_slab:    reserve gt.GpuSlab, align=16
    g_arena:   reserve gt.GpuArena, align=16
    g_ib_buf:  reserve gt.GpuBuffer, align=16
    g_fb_buf:  reserve gt.GpuBuffer, align=16
    g_sdesc:   reserve gt.GpuShaderDesc, align=16
    g_pipe:    reserve gt.GpuPipeline, align=16
    g_cb:      reserve gt.GpuCmdBuf, align=16
    g_disp:    reserve gt.GpuDispatch, align=16
    g_fence:   reserve gt.GpuFence, align=16
    g_rgb_buf: reserve u8[RGB_BYTES], align=16
    mem_end:
end
