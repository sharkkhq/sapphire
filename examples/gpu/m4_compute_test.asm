// examples/gpu/m4_compute_test.asm — Live Apple M4 GPU Compute Proof (Pure Kyogre Assembly)
// Target: `darwin_a64` (100% PIC flat payload invoked via examples/gpu/m4_run.c).
// Compiles portable Kyogre `shader compute ... end` blocks -> ShaderIr -> MSL -> Metal 4 ->
// executes natively on Apple M4 AGX G16G (10-core GPU) and verifies exact GPU readback!
//
// Entry: m4_run_tests(x0=const MetalProcs*, x1=u64* out_results) -> x0=0 on all checks passed, else error code.

import "std/gpu/shader_ir.asm" as shir
import "std/gpu/apple/msl.asm" as msl
import "std/gpu/apple/metal_rt.asm" as mtl

// ============================================================================
// Portable Kyogre Compute Shader 1: Canonical xor_rgba (256x256 = 65,536 threads)
// ============================================================================
shader compute xor_rgba, local=(8, 8, 1)
    buffer  fb    @ 0
    uniform width @ 0

    let gx @ v0, gy @ v1, w @ v2, idx @ v3, off @ v4
    let xr @ v5, g8 @ v6, b16 @ v7, px @ v8

    gx  = global_id.x
    gy  = global_id.y
    w   = width
    idx = gy * w
    idx = idx + gx
    off = idx << 2

    xr  = gx ^ gy
    g8  = gy << 8
    px  = gx | g8
    b16 = xr << 16
    px  = px | b16
    px  = px | 0xff000000

    store32 fb[off], px
    end_shader
end

// ============================================================================
// Portable Kyogre Compute Shader 2: M4 FP32 + Control Flow + LDS + Barrier + Atomic
// Each thread computes f32(lid.x) * 2.0 + 1.0 -> stores in LDS -> barrier ->
// thread 0 sums all 64 LDS entries in a while loop and atomic_add32s into out[0].
// Expected per workgroup: sum_{i=0..63}(2*i + 1) = 64^2 = 4096. Across 4 workgroups = 16384!
// ============================================================================
shader compute m4_lds_atomic, local=(64, 1, 1), shared=256
    buffer out @ 0

    let lid @ v0, fval @ v1, two @ v2, one @ v3, ival @ v4, off @ v5
    let acc @ v6, idx @ v7, lim @ v8, cur @ v9, z @ v10, old @ v11

    lid  = local_id.x
    fval = u32_to_f32(lid)
    two  = 2.0
    one  = 1.0
    fval = fma(fval, two, one)
    ival = f32_to_u32(fval)
    off  = lid << 2
    store_shared32 [off], ival
    barrier

    z = 0
    if u32 lid == z then
        acc = 0
        idx = 0
        lim = 64
        while u32 idx < lim do
            off = idx << 2
            cur = load_shared32 [off]
            acc = acc + cur
            idx = idx + 1
        end
        old = atomic_add32 out[z], acc
    end
    end_shader
end

contract m4_run_tests
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 4200
    stack_net 0
end

// Entry point at offset 0 of flat PIC binary
m4_run_tests:
    frame save x19..x25, x29, x30, locals(ctx: u8[32], buf_fb: u8[24], buf_u: u8[24], buf_at: u8[24], k_xor: u8[16], k_at: u8[16], ir: u8[40], disp: u8[88], msl_buf: u8[3072]), align 16
        mov x19, x0                     // MetalProcs*
        mov x20, x1                     // u64* out_results (optional, 4 qwords)

        // 1. Initialize Metal device + command queue on Apple M4
        add x0, sp, frame.ctx
        mov x1, x19
        bl mtl.metal_init
        cbnz x0, .err_init

        // 2. Allocate shared unified-memory buffers: fb (256*256*4 = 256 KiB), uniform (64B), atomic (64B)
        add x0, sp, frame.ctx
        add x1, sp, frame.buf_fb
        mov x2, 0x40000
        bl mtl.metal_buf_alloc
        cbnz x0, .err_buf

        add x0, sp, frame.ctx
        add x1, sp, frame.buf_u
        mov x2, 64
        bl mtl.metal_buf_alloc
        cbnz x0, .err_buf

        add x0, sp, frame.ctx
        add x1, sp, frame.buf_at
        mov x2, 64
        bl mtl.metal_buf_alloc
        cbnz x0, .err_buf

        // Write uniform width = 256 into buf_u, zero atomic counter in buf_at
        ldr x9, [sp, frame.buf_u + mtl.MetalBuf.cpu_ptr]
        mov w10, 256
        str w10, [x9]
        ldr x9, [sp, frame.buf_at + mtl.MetalBuf.cpu_ptr]
        str wzr, [x9]

        // 3. Lower & compile Shader 1 (xor_rgba) via std/gpu/apple/msl.asm -> Metal 4
        adr x9, sh_xor_ir
        str x9, [sp, frame.ir + shir.ShaderIr.ops]
        mov x9, sh_xor_ir.OP_COUNT
        str x9, [sp, frame.ir + shir.ShaderIr.count]
        str x9, [sp, frame.ir + shir.ShaderIr.cap]
        mov w9, sh_xor_ir.LOCAL_X
        str w9, [sp, frame.ir + shir.ShaderIr.local_x]
        mov w9, sh_xor_ir.LOCAL_Y
        str w9, [sp, frame.ir + shir.ShaderIr.local_y]
        mov w9, sh_xor_ir.LOCAL_Z
        str w9, [sp, frame.ir + shir.ShaderIr.local_z]
        mov w9, sh_xor_ir.NUM_BUFS
        str w9, [sp, frame.ir + shir.ShaderIr.num_bufs]

        add x0, sp, frame.ctx
        add x1, sp, frame.k_xor
        add x2, sp, frame.ir
        add x3, sp, frame.msl_buf
        mov x4, 3072
        bl mtl.metal_lower_and_compile
        cbnz x0, .err_comp1

        // 4. Dispatch xor_rgba: grid=(32,32,1) * local=(8,8,1) = 256x256 threads on M4 GPU!
        add x9, sp, frame.buf_fb
        str x9, [sp, frame.disp + mtl.MetalDispatch.buf0]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf1]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf2]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf3]
        add x9, sp, frame.buf_u
        str x9, [sp, frame.disp + mtl.MetalDispatch.unif]
        mov x9, 32
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_x]
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_y]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_z]
        mov x9, 8
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_x]
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_y]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_z]

        add x0, sp, frame.ctx
        add x1, sp, frame.k_xor
        add x2, sp, frame.disp
        bl mtl.metal_dispatch_sync
        cbnz x0, .err_disp1

        // Verify xor_rgba GPU readback:
        //   fb[0]           = (0,0)     -> 0xff000000
        //   fb[13*256 + 42] = (42,13)   -> 42 | (13<<8) | ((42^13)<<16) | 0xff000000 = 0xff270d2a
        //   fb[65535]       = (255,255) -> 0xff00ffff
        ldr x21, [sp, frame.buf_fb + mtl.MetalBuf.cpu_ptr]
        ldr w22, [x21]
        mov x9, 13 * 256 + 42
        ldr w23, [x21, x9, lsl 2]
        mov x9, 65535
        ldr w24, [x21, x9, lsl 2]

        cbz x20, .skip_store1
        str x22, [x20, 0]
        str x23, [x20, 8]
        str x24, [x20, 16]
    .skip_store1:

        mov w10, 0xff000000
        cmp w22, w10
        b.ne .err_chk1

        movz w10, 0x0d2a
        movk w10, 0xff27, lsl 16
        cmp w23, w10
        b.ne .err_chk2

        mov w10, 0xff00ffff
        cmp w24, w10
        b.ne .err_chk3

        // 5. Lower & compile Shader 2 (m4_lds_atomic: FP32 FMA + LDS + barrier + while + atomic_add32)
        adr x9, sh_at_ir
        str x9, [sp, frame.ir + shir.ShaderIr.ops]
        mov x9, sh_at_ir.OP_COUNT
        str x9, [sp, frame.ir + shir.ShaderIr.count]
        str x9, [sp, frame.ir + shir.ShaderIr.cap]
        mov w9, sh_at_ir.LOCAL_X
        str w9, [sp, frame.ir + shir.ShaderIr.local_x]
        mov w9, sh_at_ir.LOCAL_Y
        str w9, [sp, frame.ir + shir.ShaderIr.local_y]
        mov w9, sh_at_ir.LOCAL_Z
        str w9, [sp, frame.ir + shir.ShaderIr.local_z]
        mov w9, sh_at_ir.NUM_BUFS
        str w9, [sp, frame.ir + shir.ShaderIr.num_bufs]

        add x0, sp, frame.ctx
        add x1, sp, frame.k_at
        add x2, sp, frame.ir
        add x3, sp, frame.msl_buf
        mov x4, 3072
        bl mtl.metal_lower_and_compile
        cbnz x0, .err_comp2

        // Dispatch m4_lds_atomic: grid=(4,1,1) * local=(64,1,1) = 256 threads -> expected sum 16384!
        add x9, sp, frame.buf_at
        str x9, [sp, frame.disp + mtl.MetalDispatch.buf0]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf1]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf2]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf3]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.unif]
        mov x9, 4
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_x]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_y]
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_z]
        mov x9, 64
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_x]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_y]
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_z]

        add x0, sp, frame.ctx
        add x1, sp, frame.k_at
        add x2, sp, frame.disp
        bl mtl.metal_dispatch_sync
        cbnz x0, .err_disp2

        ldr x21, [sp, frame.buf_at + mtl.MetalBuf.cpu_ptr]
        ldr w25, [x21]
        cbz x20, .skip_store2
        str x25, [x20, 24]
    .skip_store2:

        cmp w25, 16384
        b.ne .err_chk4

        mov x0, 0
        b .done

    .err_init:  mov x0, -1
                b .done
    .err_buf:   mov x0, -2
                b .done
    .err_comp1: mov x0, -3
                b .done
    .err_disp1: mov x0, -4
                b .done
    .err_chk1:  mov x0, -5
                b .done
    .err_chk2:  mov x0, -6
                b .done
    .err_chk3:  mov x0, -7
                b .done
    .err_comp2: mov x0, -8
                b .done
    .err_disp2: mov x0, -9
                b .done
    .err_chk4:  mov x0, -10
    .done:
    end
    ret

// Emit embedded portable ShaderIr tables (8 bytes per IR op)
align 8
sh_xor_ir:
    emit xor_rgba as shader_ir

align 8
sh_at_ir:
    emit m4_lds_atomic as shader_ir

// Emit freestanding MSL lowerer & Metal runtime code
emit msl.text
emit mtl.text
emit mtl.lower_text
