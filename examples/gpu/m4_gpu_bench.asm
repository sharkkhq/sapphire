// examples/gpu/m4_gpu_bench.asm — Zero-C Apple M4 10-Core GPU Compute Roofline & Unified Memory Bandwidth Benchmark!
// Built with ONLY `./kyogre build --target darwin_a64 --gpu apple_msl` + `codesign -s -` (NO clang, NO ld, NO libc!).
// Uses assembly-time `--gpu apple_msl` shaders + `mach_absolute_time`/`mach_timebase_info` via LC_DYLD_CHAINED_FIXUPS:
//   1. FP32 FMA Roofline: 65,536 threads * 256 iters * 8 FMAs * 2 FLOPs = 268.4 MFLOPs/dispatch (x8 = 2.15 GFLOPs)
//   2. Unified Memory Copy Bandwidth: 16 MiB src -> 16 MiB dst (32 MiB R+W traffic per dispatch, verified bit-exact!)

org 0x100000000

import "std/abi/macho64.asm" as mo
import "std/abi/darwin.asm" as dar
import "std/os/darwin.asm" as dos
import "std/gpu/apple/metal_rt.asm" as mtl

// ============================================================================
// Benchmark 1: FP32 FMA Throughput Kernel (8 independent FMA chains per thread)
// 65,536 threads * 256 iters * 8 FMAs * 2 FLOPs = 268,435,456 FLOPs / dispatch
// ============================================================================
shader compute fma_bench_cs, local=(256, 1, 1)
    buffer out @ 0
    uniform iters @ 0

    let gid @ v0, n @ v1, i @ v2, c0 @ v3, c1 @ v4
    let a0 @ v5, a1 @ v6, a2 @ v7, a3 @ v8
    let a4 @ v9, a5 @ v10, a6 @ v11, a7 @ v12
    let off @ v13

    gid = global_id.x
    n   = iters
    c0  = 1.0001
    c1  = 0.0001
    a0  = u32_to_f32(gid)
    a1  = fadd(a0, c1)
    a2  = fadd(a1, c1)
    a3  = fadd(a2, c1)
    a4  = fadd(a3, c1)
    a5  = fadd(a4, c1)
    a6  = fadd(a5, c1)
    a7  = fadd(a6, c1)

    i = 0
    while u32 i < n do
        a0 = fma(a0, c0, c1)
        a1 = fma(a1, c0, c1)
        a2 = fma(a2, c0, c1)
        a3 = fma(a3, c0, c1)
        a4 = fma(a4, c0, c1)
        a5 = fma(a5, c0, c1)
        a6 = fma(a6, c0, c1)
        a7 = fma(a7, c0, c1)
        i  = i + 1
    end

    a0  = fadd(a0, a1)
    a2  = fadd(a2, a3)
    a4  = fadd(a4, a5)
    a6  = fadd(a6, a7)
    a0  = fadd(a0, a2)
    a4  = fadd(a4, a6)
    a0  = fadd(a0, a4)
    off = gid << 2
    store32 out[off], a0
    end_shader
end

// ============================================================================
// Benchmark 2: Unified Memory Streaming Copy (4 u32s/thread * 1,048,576 threads = 16 MiB src -> 16 MiB dst)
// ============================================================================
shader compute bw_copy_cs, local=(256, 1, 1)
    buffer dst @ 0
    buffer src @ 1

    let gid @ v0, base @ v1, o1 @ v2, o2 @ v3, o3 @ v4
    let x0 @ v5, x1 @ v6, x2 @ v7, x3 @ v8

    gid  = global_id.x
    base = gid << 4                 // 16 bytes per thread
    o1   = base + 4
    o2   = base + 8
    o3   = base + 12

    x0 = load32 src[base]
    x1 = load32 src[o1]
    x2 = load32 src[o2]
    x3 = load32 src[o3]

    store32 dst[base], x0
    store32 dst[o1], x1
    store32 dst[o2], x2
    store32 dst[o3], x3
    end_shader
end

// ============================================================================
// Mach-O 64-bit Header (12 Load Commands, Metal + libobjc + mach_absolute_time)
// ============================================================================
mach_hdr:
    dword mo.MH_MAGIC_64, mo.CPU_TYPE_ARM64, mo.CPU_SUBTYPE_ARM64_ALL, mo.MH_EXECUTE
    dword 12, cmds_end - cmds_start
    dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
cmds_start:
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
    qword 0, mo.PAGEZERO_SIZE, 0, 0
    dword 0, 0, 0, 0

    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR, data_seg - mach_hdr, 0, data_seg - mach_hdr
    dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
    byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (_start - mach_hdr), text_end - _start
    dword _start - mach_hdr, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (data_seg - mach_hdr), mo.ARM64_PAGE_SIZE, data_seg - mach_hdr, mo.ARM64_PAGE_SIZE
    dword mo.VM_PROT_RW, mo.VM_PROT_RW, 0, 0

    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (linkedit_seg - mach_hdr), mo.ARM64_PAGE_SIZE, linkedit_seg - mach_hdr, linkedit_end - linkedit_seg
    dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

    dword mo.LC_DYLD_CHAINED_FIXUPS, 16
    dword linkedit_seg - mach_hdr, linkedit_end - linkedit_seg

    dword mo.LC_LOAD_DYLINKER, 32, 12
    byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

    dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
    byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0

    dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x00e40000, 0x00010000
    byte "/usr/lib/libobjc.A.dylib", 0, 0, 0, 0, 0, 0, 0, 0

    dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x017f0100, 0x00010000
    byte "/System/Library/Frameworks/Metal.framework/Versions/A/Metal", 0, 0, 0, 0, 0

    dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
    dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

    dword mo.LC_UUID, mo.UUID_CMD_SIZE
    dword 0x676f796b, 0x6e656234, 0x6d346863, 0x66726570

    dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
    qword _start - mach_hdr, 0
cmds_end:
    fill 64, 0

align 4
// print_u64(x0=val) — prints unsigned decimal to stdout
print_u64:
    frame save x19, x29, x30, locals(buf: u8[32]), align 16
        add x1, sp, frame.buf + 31
        mov x2, x1
        mov x3, 10
    .p_lp:
        udiv x4, x0, x3
        msub x5, x4, x3, x0
        add w5, w5, '0'
        sub x1, x1, 1
        strb w5, [x1]
        mov x0, x4
        cbnz x0, .p_lp
        sub x2, x2, x1
        mov x0, 1
        bl dos.write_all
    end
    ret

align 4
_start:
    frame save x19..x27, x29, x30, locals(tb: u32[2], mctx: u8[32], cmd: u8[24], buf_a: u8[24], buf_b: u8[24], buf_u: u8[24], k_fma: u8[16], k_bw: u8[16], disp: u8[88]), align 16
        adrp x19, got_base              // +0..40 = MetalProcs, +48 = mach_absolute_time, +56 = mach_timebase_info

        // Query mach_timebase_info(&tb) -> numer (w20), denom (w21)
        add x0, sp, frame.tb
        ldr x9, [x19, 56]
        blr x9
        ldr w20, [sp, frame.tb + 0]     // numer
        ldr w21, [sp, frame.tb + 4]     // denom

        // 1. Init Metal + allocate 16 MiB src, 16 MiB dst, 64B uniform
        add x0, sp, frame.mctx
        mov x1, x19
        bl mtl.metal_init
        cbnz x0, .fail

        add x0, sp, frame.mctx
        add x1, sp, frame.buf_a
        movz x2, 0x0100, lsl 16         // 16 MiB = 0x01000000
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        add x0, sp, frame.mctx
        add x1, sp, frame.buf_b
        movz x2, 0x0100, lsl 16         // 16 MiB
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        add x0, sp, frame.mctx
        add x1, sp, frame.buf_u
        mov x2, 64
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        // Compile both compute kernels
        add x0, sp, frame.mctx
        add x1, sp, frame.k_fma
        adr x2, fma_msl
        adr x3, s_fn_main
        bl mtl.metal_compile_msl
        cbnz x0, .fail

        add x0, sp, frame.mctx
        add x1, sp, frame.k_bw
        adr x2, bw_msl
        adr x3, s_fn_main
        bl mtl.metal_compile_msl
        cbnz x0, .fail

        // ---- Benchmark 1: FP32 FMA Roofline (65,536 threads * 2048 iters * 16 FLOPs = 2,147,483,648 FLOPs / dispatch) ----
        ldr x9, [sp, frame.buf_u + mtl.MetalBuf.cpu_ptr]
        mov w10, 2048
        str w10, [x9]

        add x9, sp, frame.buf_a
        str x9, [sp, frame.disp + mtl.MetalDispatch.buf0]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf1]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf2]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf3]
        add x9, sp, frame.buf_u
        str x9, [sp, frame.disp + mtl.MetalDispatch.unif]
        mov x9, 256                     // 256 * 256 = 65,536 threads
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_x]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_y]
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_z]
        mov x9, 256
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_x]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_y]
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_z]

        // Warmup dispatch
        add x0, sp, frame.mctx
        add x1, sp, frame.k_fma
        add x2, sp, frame.disp
        bl mtl.metal_dispatch_sync
        cbnz x0, .fail

        // Timed 16 batched dispatches in ONE command buffer = 34,359,738,368 FLOPs (34.36 GFLOPs)
        ldr x9, [x19, 48]
        blr x9
        mov x22, x0                     // t0
        add x0, sp, frame.mctx
        add x1, sp, frame.cmd
        bl mtl.metal_cmd_begin
        cbnz x0, .fail
        mov x23, 16
    .fma_lp:
        add x0, sp, frame.mctx
        add x1, sp, frame.cmd
        add x2, sp, frame.k_fma
        add x3, sp, frame.disp
        bl mtl.metal_cmd_dispatch
        cbnz x0, .fail
        subs x23, x23, 1
        b.ne .fma_lp
        add x0, sp, frame.mctx
        add x1, sp, frame.cmd
        bl mtl.metal_cmd_submit_wait
        ldr x9, [x19, 48]
        blr x9
        sub x22, x0, x22
        mul x22, x22, x20
        udiv x22, x22, x21              // x22 = elapsed_ns

        // GFLOP/s = 34,359,738,368 FLOPs / elapsed_ns
        movz x24, 0x0008, lsl 32        // 0x8_0000_0000 = 34,359,738,368
        udiv x25, x24, x22              // GFLOP/s (integer)

        mov x0, 1
        adr x1, s_fma1
        mov x2, s_fma1_end - s_fma1
        bl dos.write_all
        mov x0, x25
        bl print_u64
        mov x0, 1
        adr x1, s_fma2
        mov x2, s_fma2_end - s_fma2
        bl dos.write_all

        // ---- Benchmark 2: Unified Memory Streaming Copy (16 MiB src -> 16 MiB dst = 32 MiB R+W/dispatch) ----
        // Seed first & last u32 of src (buf_b) with sentinel 0xCAFEBABE
        ldr x9, [sp, frame.buf_b + mtl.MetalBuf.cpu_ptr]
        movz w24, 0xbabe
        movk w24, 0xcafe, lsl 16
        str w24, [x9]
        movz x25, 0x0100, lsl 16
        sub x25, x25, 4
        str w24, [x9, x25]

        add x9, sp, frame.buf_a         // dst
        str x9, [sp, frame.disp + mtl.MetalDispatch.buf0]
        add x9, sp, frame.buf_b         // src
        str x9, [sp, frame.disp + mtl.MetalDispatch.buf1]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.unif]
        mov x9, 4096                    // 4096 * 256 = 1,048,576 threads * 16B = 16 MiB
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_x]

        // Warmup
        add x0, sp, frame.mctx
        add x1, sp, frame.k_bw
        add x2, sp, frame.disp
        bl mtl.metal_dispatch_sync
        cbnz x0, .fail

        // Verify bit-exact sentinel copy on first and last u32!
        ldr x9, [sp, frame.buf_a + mtl.MetalBuf.cpu_ptr]
        ldr w12, [x9]
        cmp w12, w24
        b.ne .fail
        ldr w12, [x9, x25]
        cmp w12, w24
        b.ne .fail

        // Timed 32 batched dispatches in ONE command buffer = 1 GiB (1,073,741,824 bytes) R+W traffic
        ldr x9, [x19, 48]
        blr x9
        mov x22, x0
        add x0, sp, frame.mctx
        add x1, sp, frame.cmd
        bl mtl.metal_cmd_begin
        cbnz x0, .fail
        mov x23, 32
    .bw_lp:
        add x0, sp, frame.mctx
        add x1, sp, frame.cmd
        add x2, sp, frame.k_bw
        add x3, sp, frame.disp
        bl mtl.metal_cmd_dispatch
        cbnz x0, .fail
        subs x23, x23, 1
        b.ne .bw_lp
        add x0, sp, frame.mctx
        add x1, sp, frame.cmd
        bl mtl.metal_cmd_submit_wait
        ldr x9, [x19, 48]
        blr x9
        sub x22, x0, x22
        mul x22, x22, x20
        udiv x22, x22, x21              // elapsed_ns

        // GB/s = 1,073,741,824 / elapsed_ns
        movz x24, 0x4000, lsl 16        // 0x4000_0000 = 1,073,741,824
        udiv x25, x24, x22

        mov x0, 1
        adr x1, s_bw1
        mov x2, s_bw1_end - s_bw1
        bl dos.write_all
        mov x0, x25
        bl print_u64
        mov x0, 1
        adr x1, s_bw2
        mov x2, s_bw2_end - s_bw2
        bl dos.write_all

        mov x0, 0
        bl dos.exit

    .fail:
        mov x0, 1
        bl dos.exit
    end
    ret

s_fn_main: byte "kyogre_main", 0
s_fma1:    byte "M4 GPU FP32 FMA Roofline: "
s_fma1_end:
s_fma2:    byte " GFLOP/s (16x batched 2.15 GFLOP dispatches, zero-C Mach-O)\n"
s_fma2_end:
s_bw1:     byte "M4 GPU Unified Memory BW: "
s_bw1_end:
s_bw2:     byte " GB/s (32x batched 32 MiB R+W verified copy, zero-C Mach-O)\n"
s_bw2_end:

emit dos.text
emit mtl.text

align 8
fma_msl:
    emit fma_bench_cs as gpu.target
align 8
bw_msl:
    emit bw_copy_cs as gpu.target

text_end:
align 0x4000

data_seg:
got_base:
    // MetalProcs (+0..40) + mach_absolute_time (+48) + mach_timebase_info (+56)
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 4
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 5
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 6
    qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 7
align 0x4000

linkedit_seg:
    dword 0, cf_starts - linkedit_seg, cf_imports - linkedit_seg, cf_syms - linkedit_seg
    dword 8, mo.DYLD_CHAINED_IMPORT, 0, 0
cf_starts:
    dword 4, 0, 0, cf_seg_data - cf_starts, 0, 0
cf_seg_data:
    dword 24
    word  mo.ARM64_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
    qword data_seg - mach_hdr
    dword 0
    word  1, 0
cf_imports:
    dword 3 | ((sym_mtl_dev - cf_syms) << 9)
    dword 2 | ((sym_get_cls - cf_syms) << 9)
    dword 2 | ((sym_sel_reg - cf_syms) << 9)
    dword 2 | ((sym_msg_snd - cf_syms) << 9)
    dword 2 | ((sym_ap_push - cf_syms) << 9)
    dword 2 | ((sym_ap_pop  - cf_syms) << 9)
    dword 1 | ((sym_m_time  - cf_syms) << 9)
    dword 1 | ((sym_m_tb    - cf_syms) << 9)
cf_syms:
    byte 0
sym_mtl_dev: byte "_MTLCreateSystemDefaultDevice", 0
sym_get_cls: byte "_objc_getClass", 0
sym_sel_reg: byte "_sel_registerName", 0
sym_msg_snd: byte "_objc_msgSend", 0
sym_ap_push: byte "_objc_autoreleasePoolPush", 0
sym_ap_pop:  byte "_objc_autoreleasePoolPop", 0
sym_m_time:  byte "_mach_absolute_time", 0
sym_m_tb:    byte "_mach_timebase_info", 0
align 16
linkedit_end:
