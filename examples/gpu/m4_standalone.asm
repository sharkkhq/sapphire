// examples/gpu/m4_standalone.asm — ZERO-C, Pure-Kyogre Standalone macOS ARM64 Mach-O M4 GPU Binary!
// Built with ONLY `./kyogre build --target darwin_a64 --gpu apple_msl` + `codesign -s -` (NO clang, NO ld, NO libc!).
// Directly binds Metal.framework and libobjc.A.dylib via LC_DYLD_CHAINED_FIXUPS into a __DATA GOT page
// laid out directly as std/gpu/apple/metal_rt.asm's MetalProcs struct, compiles an assembly-time-emitted
// MSL compute shader, dispatches 65,536 threads on Apple M4 10-core GPU, verifies exact readback, and exits.

org 0x100000000

import "std/abi/darwin.asm" as dsys
import "std/macho64_exe.asm" as mo_exe
import "std/gpu/apple/metal_rt.asm" as mtl

// ============================================================================
// Portable Kyogre Compute Shader (lowered to MSL at assembly time!)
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
// Mach-O 64-bit ARM64 Header via std/macho64_exe.asm (12 Load Commands, PIE, Chained Fixups)
// ============================================================================
mach_hdr:
    emit mo_exe.hdr_metal(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end)

// ============================================================================
// Entry Point (_start via LC_MAIN) — Zero C, Direct Metal 4 on Apple M4 GPU!
// ============================================================================
align 4
_start:
    frame save x19..x24, x29, x30, locals(ctx: u8[32], buf_fb: u8[24], buf_u: u8[24], kern: u8[16], disp: u8[88]), align 16
        // 1. Initialize Metal device + queue using dyld-bound GOT (exact MetalProcs layout!)
        add x0, sp, frame.ctx
        adrp x1, got_metal_procs
        bl mtl.metal_init
        cbnz x0, .fail

        // 2. Allocate 256x256x4 BGRA8 framebuffer + 64B uniform buffer in unified memory
        add x0, sp, frame.ctx
        add x1, sp, frame.buf_fb
        mov x2, 0x40000
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        add x0, sp, frame.ctx
        add x1, sp, frame.buf_u
        mov x2, 64
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        // Write uniform width = 256
        ldr x9, [sp, frame.buf_u + mtl.MetalBuf.cpu_ptr]
        mov w10, 256
        str w10, [x9]

        // 3. Compile assembly-time-emitted MSL shader directly on Apple M4 Metal 4
        add x0, sp, frame.ctx
        add x1, sp, frame.kern
        adr x2, sh_xor_msl
        adr x3, s_fn_main
        bl mtl.metal_compile_msl
        cbnz x0, .fail

        // 4. Dispatch 32x32 threadgroups * 8x8 threads = 65,536 threads on M4 GPU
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
        add x1, sp, frame.kern
        add x2, sp, frame.disp
        bl mtl.metal_dispatch_sync
        cbnz x0, .fail

        // 5. Verify exact M4 GPU unified-memory readback!
        ldr x19, [sp, frame.buf_fb + mtl.MetalBuf.cpu_ptr]
        ldr w20, [x19]
        mov w10, 0xff000000
        cmp w20, w10
        b.ne .fail

        mov x9, 13 * 256 + 42
        ldr w21, [x19, x9, lsl 2]
        movz w10, 0x0d2a
        movk w10, 0xff27, lsl 16
        cmp w21, w10
        b.ne .fail

        mov x9, 65535
        ldr w22, [x19, x9, lsl 2]
        mov w10, 0xff00ffff
        cmp w22, w10
        b.ne .fail

        // 6. Print success via raw Darwin BSD syscall (zero libc!) and exit(0)
        mov x0, 1
        adr x1, s_pass
        mov x2, s_pass_end - s_pass
        mov x16, dsys.SYS_WRITE
        svc 0x80
        mov x0, 0
        mov x16, dsys.SYS_EXIT
        svc 0x80

    .fail:
        mov x0, 2
        adr x1, s_fail
        mov x2, s_fail_end - s_fail
        mov x16, dsys.SYS_WRITE
        svc 0x80
        mov x0, 1
        mov x16, dsys.SYS_EXIT
        svc 0x80
    end
    ret

s_fn_main: byte "kyogre_main", 0
s_pass:    byte "PASS: Zero-C pure-Kyogre Mach-O ran xor_rgba (65536 threads) on Apple M4 GPU!\n"
s_pass_end:
s_fail:    byte "FAIL: M4 standalone GPU execution failed!\n"
s_fail_end:

// Emit freestanding Metal runtime
emit mtl.text

// Emit xor_rgba shader as NUL-terminated MSL at assembly time!
align 8
sh_xor_msl:
    emit xor_rgba as gpu.target

text_end:
align 0x4000

// ============================================================================
// Segment 2 (__DATA GOT) & Segment 3 (__LINKEDIT Chained Fixups) via std/macho64_exe.asm
// ============================================================================
data_seg:
got_metal_procs:
    emit mo_exe.got_metal

linkedit_seg:
    emit mo_exe.fixups_metal(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
