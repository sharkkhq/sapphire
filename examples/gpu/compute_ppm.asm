// examples/gpu/compute_ppm.asm — Portable Cross-GPU Compute-to-PPM Generator
// ONE freestanding source file using portable `do ... end`, strict W^X `std/elf64_exe.asm`,
// unified `import "std/gpu/backend.asm" as gpu`, and `emit xor_rgba as gpu.target`!
//
// Compiles cleanly with 0 violated / 0 unproven / 0 findings across:
//   ./kyogre build --target sysv_x64 --gpu amd_rdna2   examples/gpu/compute_ppm.asm -o /tmp/compute_ppm
//   ./kyogre build --target sysv_x64 --gpu amd_rdna3   examples/gpu/compute_ppm.asm -o /tmp/compute_ppm_rdna3
//   ./kyogre build --target aapcs64  --gpu adreno_a7xx examples/gpu/compute_ppm.asm -o /tmp/compute_ppm_adreno
//
// Dispatches 32x32x1 workgroups of 8x8x1 threads (65,536 threads total), verifies EVERY SINGLE
// RGBA pixel against the exact formula, and writes a valid 256x256 P6 PPM (`compute_ppm.ppm`).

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

IMG_W      = 256
IMG_H      = 256
IMG_PIXELS = IMG_W * IMG_H
RGBA_BYTES = IMG_PIXELS * 4
RGB_BYTES  = IMG_PIXELS * 3
SLAB_BYTES = 524288             // 512 KiB host-visible GPU slab
SLAB_FLAGS = gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_STORAGE_BUF | gt.GPU_MEM_SHADER_CODE

PPM_HDR_LEN = 15
S_OK1_LEN   = 40
S_OK2_LEN   = 14
S_OK3_LEN   = 13

// ---- Portable GPU Compute Shader (lowered via `emit xor_rgba as gpu.target`) ----
shader compute xor_rgba, local=(8, 8, 1)
    buffer  fb    @ 0
    uniform width @ 0

    let gx @ v0, gy @ v1, w @ v2, idx @ v3, off @ v4
    let b  @ v5, g8 @ v6, b16 @ v7, px @ v8

    gx  = global_id.x
    gy  = global_id.y
    w   = width
    idx = gy * w
    idx = idx + gx
    off = idx << 2

    b   = gx ^ gy
    g8  = gy << 8
    b16 = b << 16
    px  = gx | g8
    px  = px | b16
    px  = px | 0xff000000

    store32 fb[off], px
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
// Portable Helpers (`do ... end` — single source for x86-64 & AArch64)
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

// write_ppm_rgb(a0 = rgba_src) -> r0 = 0 on success, -1 on error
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
        let fb @ abi.s0, y @ abi.s1, x @ abi.s2, tmp @ abi.s3, ec @ abi.s4

        ec = 1

        // 1. Open unified GPU device (AMD RDNA2/3 or Adreno A7xx)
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

        // 4. Create unified compute pipeline from `emit xor_rgba as gpu.target` metadata
        ec = 4
        addr @a0, g_sdesc
        a1 = gt.GpuShaderDesc.SIZE
        invoke mem.zero
        addr @tmp, g_sdesc
        addr @t0, sh_xor
        mem64[tmp + gt.GpuShaderDesc.code_ptr] = t0
        movi @t0, sh_xor.SIZE
        mem64[tmp + gt.GpuShaderDesc.code_bytes] = t0
        t0:32 = sh_xor.INSTRLEN
        mem32[tmp + gt.GpuShaderDesc.instr_units] = t0:32
        t0:32 = sh_xor.FULLREGS
        mem32[tmp + gt.GpuShaderDesc.full_regs] = t0:32
        t0:32 = sh_xor.CONSTVEC4S
        mem32[tmp + gt.GpuShaderDesc.const_vec4s] = t0:32
        t0:32 = sh_xor.BUF_CBASE
        mem32[tmp + gt.GpuShaderDesc.buf_cbase] = t0:32
        t0:32 = sh_xor.USER_CBASE
        mem32[tmp + gt.GpuShaderDesc.user_cbase] = t0:32
        t0:32 = sh_xor.BRANCHSTACK
        mem32[tmp + gt.GpuShaderDesc.branchstack] = t0:32
        t0:32 = sh_xor.LOCAL_X
        mem32[tmp + gt.GpuShaderDesc.local_x] = t0:32
        t0:32 = sh_xor.LOCAL_Y
        mem32[tmp + gt.GpuShaderDesc.local_y] = t0:32
        t0:32 = sh_xor.LOCAL_Z
        mem32[tmp + gt.GpuShaderDesc.local_z] = t0:32
        t0:32 = sh_xor.NUM_BUFS
        mem32[tmp + gt.GpuShaderDesc.num_bufs] = t0:32

        if_arch aarch64
            // Adreno backend: pipeline_create(arena, desc, out_pipe)
            addr @a0, g_arena
            addr @a1, g_sdesc
            addr @a2, g_pipe
        elseif_arch x86
            // AMD backend: pipeline_create(out_pipe, desc, arena)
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
        addr @tmp, g_disp
        addr @t0, g_pipe
        mem64[tmp + gt.GpuDispatch.pipeline_ptr] = t0
        addr @t1, g_fb_buf
        t0 = mem64[t1 + gt.GpuBuffer.gpu_va]
        mem64[tmp + gt.GpuDispatch.buf_va] = t0
        t0:32 = IMG_W
        mem32[tmp + gt.GpuDispatch.uniforms] = t0:32
        t0:32 = IMG_W >> 3
        mem32[tmp + gt.GpuDispatch.grid_x] = t0:32
        t0:32 = IMG_H >> 3
        mem32[tmp + gt.GpuDispatch.grid_y] = t0:32
        t0:32 = 1
        mem32[tmp + gt.GpuDispatch.grid_z] = t0:32
        mem32[tmp + gt.GpuDispatch.num_uniforms] = t0:32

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

        // 7. Verify ALL 65,536 GPU-computed pixels against exact XOR RGBA formula
        ec = 7
        addr @tmp, g_fb_buf
        fb = mem64[tmp + gt.GpuBuffer.cpu_va]
        y = 0
        while y <u IMG_H do
            x = 0
            while x <u IMG_W do
                // idx = (y << 8) | x
                t0 = y
                t0 <<= 8
                t0 |= x
                t1:32 = mem32[fb + t0 * 4]

                // expected = x | (y << 8) | ((x ^ y) << 16) | 0xff000000
                tmp = x
                tmp ~= y
                tmp <<= 16
                t0 = y
                t0 <<= 8
                tmp |= t0
                tmp |= x
                movi @t0, 0xff000000
                tmp:32 |= t0:32
                if t1:32 ~= tmp:32 then
                    goto .fail_slab
                end
                x += 1
            end
            y += 1
        end

        // 8. Write 256x256 P6 PPM (`compute_ppm.ppm`)
        ec = 8
        a0 = fb
        invoke write_ppm_rgb
        if r0 ~= 0 then
            goto .fail_slab
        end

        // 9. Print verification banner
        addr @a0, s_ok1
        a1 = S_OK1_LEN
        invoke print_cstr
        movi @a0, IMG_PIXELS
        invoke print_u64

        addr @a0, s_ok2
        a1 = S_OK2_LEN
        invoke print_cstr
        movi @a0, sh_xor.SIZE
        invoke print_u64

        addr @a0, s_ok3
        a1 = S_OK3_LEN
        invoke print_cstr
        movi @t0, 100 * 256 + 42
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
sh_xor:
    emit xor_rgba as gpu.target

s_ok1:     byte "GPU_COMPUTE_PPM_PROVEN: pixels_verified="
s_ok1_end:
assert s_ok1_end - s_ok1 == S_OK1_LEN
s_ok2:     byte " shader_bytes="
s_ok2_end:
assert s_ok2_end - s_ok2 == S_OK2_LEN
s_ok3:     byte " px_42_100=0x"
s_ok3_end:
assert s_ok3_end - s_ok3 == S_OK3_LEN
s_nl:      byte 10
s_ppm_path: byte "compute_ppm.ppm", 0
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
