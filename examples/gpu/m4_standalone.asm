// examples/gpu/m4_standalone.asm — ZERO-C, Pure-Kyogre Standalone macOS ARM64 Mach-O M4 GPU Binary!
// Built with ONLY `./kyogre build --target darwin_a64 --gpu apple_msl` + `codesign -s -` (NO clang, NO ld, NO libc!).
// Directly binds Metal.framework and libobjc.A.dylib via LC_DYLD_CHAINED_FIXUPS into a __DATA GOT page
// laid out directly as std/gpu/apple/metal_rt.asm's MetalProcs struct, compiles an assembly-time-emitted
// MSL compute shader, dispatches 65,536 threads on Apple M4 10-core GPU, verifies exact readback, and exits.

org 0x100000000

import "std/abi/macho64.asm" as mo
import "std/abi/darwin.asm" as dsys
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
// Mach-O 64-bit ARM64 Header (12 Load Commands, PIE, Chained Fixups)
// ============================================================================
mach_hdr:
    dword mo.MH_MAGIC_64
    dword mo.CPU_TYPE_ARM64
    dword mo.CPU_SUBTYPE_ARM64_ALL
    dword mo.MH_EXECUTE
    dword 12                    // ncmds
    dword cmds_end - cmds_start
    dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE
    dword 0

cmds_start:
    // Seg 0: __PAGEZERO (72 bytes)
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
    qword 0, mo.PAGEZERO_SIZE, 0, 0
    dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

    // Seg 1: __TEXT + __text (152 bytes)
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR, data_seg - mach_hdr, 0, data_seg - mach_hdr
    dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
    byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (_start - mach_hdr), text_end - _start
    dword _start - mach_hdr, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

    // Seg 2: __DATA (72 bytes — holds 16 KiB GOT page bound by dyld)
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (data_seg - mach_hdr), mo.ARM64_PAGE_SIZE, data_seg - mach_hdr, mo.ARM64_PAGE_SIZE
    dword mo.VM_PROT_RW, mo.VM_PROT_RW, 0, 0

    // Seg 3: __LINKEDIT (72 bytes — holds LC_DYLD_CHAINED_FIXUPS; codesign appends LC_CODE_SIGNATURE)
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (linkedit_seg - mach_hdr), mo.ARM64_PAGE_SIZE, linkedit_seg - mach_hdr, linkedit_end - linkedit_seg
    dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

    // LC_DYLD_CHAINED_FIXUPS (16 bytes)
    dword mo.LC_DYLD_CHAINED_FIXUPS, 16
    dword linkedit_seg - mach_hdr, linkedit_end - linkedit_seg

    // LC_LOAD_DYLINKER (32 bytes)
    dword mo.LC_LOAD_DYLINKER, 32, 12
    byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

    // Dylib ordinal 1: /usr/lib/libSystem.B.dylib (56 bytes)
    dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
    byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0

    // Dylib ordinal 2: /usr/lib/libobjc.A.dylib (56 bytes = 24 + 24 + 8)
    dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x00e40000, 0x00010000
    byte "/usr/lib/libobjc.A.dylib", 0, 0, 0, 0, 0, 0, 0, 0

    // Dylib ordinal 3: Metal.framework (88 bytes = 24 + 59 + 5)
    dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x017f0100, 0x00010000
    byte "/System/Library/Frameworks/Metal.framework/Versions/A/Metal", 0, 0, 0, 0, 0

    // LC_BUILD_VERSION (24 bytes, macOS 14.0)
    dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
    dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

    // LC_UUID (24 bytes, deterministic)
    dword mo.LC_UUID, mo.UUID_CMD_SIZE
    dword 0x676f796b, 0x346d6572, 0x6174656d, 0x6e69626c

    // LC_MAIN (24 bytes)
    dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
    qword _start - mach_hdr, 0

cmds_end:
    fill 64, 0                  // headerpad for codesign LC_CODE_SIGNATURE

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
// Segment 2: __DATA — 16 KiB GOT page (bound by dyld as MetalProcs!)
// ============================================================================
data_seg:
got_metal_procs:
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0   // _MTLCreateSystemDefaultDevice
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1   // _objc_getClass
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2   // _sel_registerName
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3   // _objc_msgSend
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 4   // _objc_autoreleasePoolPush
    qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 5   // _objc_autoreleasePoolPop (end)
align 0x4000

// ============================================================================
// Segment 3: __LINKEDIT — LC_DYLD_CHAINED_FIXUPS Payload (DYLD_CHAINED_PTR_64)
// ============================================================================
linkedit_seg:
    // dyld_chained_fixups_header (28 bytes + 4B pad = 32B)
    dword 0                             // fixups_version = 0
    dword cf_starts  - linkedit_seg     // starts_offset = 0x20
    dword cf_imports - linkedit_seg     // imports_offset = 0x50
    dword cf_syms    - linkedit_seg     // symbols_offset = 0x68
    dword 6                             // imports_count = 6
    dword mo.DYLD_CHAINED_IMPORT        // imports_format = 1
    dword 0                             // symbols_format = 0
    dword 0                             // align pad

cf_starts:
    // dyld_chained_starts_in_image (4 segments: __PAGEZERO, __TEXT, __DATA, __LINKEDIT)
    dword 4
    dword 0                             // seg 0 (__PAGEZERO): none
    dword 0                             // seg 1 (__TEXT): none
    dword cf_seg_data - cf_starts       // seg 2 (__DATA): offset from cf_starts
    dword 0                             // seg 3 (__LINKEDIT): none
    dword 0                             // align pad

cf_seg_data:
    // dyld_chained_starts_in_segment (24 bytes)
    dword 24                            // size
    word  mo.ARM64_PAGE_SIZE            // page_size = 0x4000
    word  mo.DYLD_CHAINED_PTR_64        // pointer_format = 2
    qword data_seg - mach_hdr           // segment_offset (VM offset from __TEXT)
    dword 0                             // max_valid_pointer = 0
    word  1                             // page_count = 1
    word  0                             // page_start[0] = 0

cf_imports:
    // dyld_chained_import: lib_ordinal(8) | (weak<<8) | (name_offset<<9)
    dword 3 | ((sym_mtl_dev - cf_syms) << 9)
    dword 2 | ((sym_get_cls - cf_syms) << 9)
    dword 2 | ((sym_sel_reg - cf_syms) << 9)
    dword 2 | ((sym_msg_snd - cf_syms) << 9)
    dword 2 | ((sym_ap_push - cf_syms) << 9)
    dword 2 | ((sym_ap_pop  - cf_syms) << 9)

cf_syms:
    byte 0
sym_mtl_dev: byte "_MTLCreateSystemDefaultDevice", 0
sym_get_cls: byte "_objc_getClass", 0
sym_sel_reg: byte "_sel_registerName", 0
sym_msg_snd: byte "_objc_msgSend", 0
sym_ap_push: byte "_objc_autoreleasePoolPush", 0
sym_ap_pop:  byte "_objc_autoreleasePoolPop", 0
align 16
linkedit_end:
