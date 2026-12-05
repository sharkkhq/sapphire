// examples/gpu/m4_window_standalone.asm — ZERO-C Pure-Kyogre Live AppKit + Metal M4 GPU Verification!
// Built with ONLY `./kyogre build --target darwin_a64 --gpu apple_msl` + `codesign -s -` (NO clang, NO ld, NO libc!).
// Exercises BOTH `std/gpu/apple/metal_rt.asm` AND `std/os/macos_window.asm` LIVE on macOS ARM64 silicon:
//   1. Renders 128x128 `xor_rgba` compute shader on Apple M4 10-core GPU into unified memory
//   2. Opens a real AppKit NSWindow + NSVisualEffectView + CALayer via `mac.macos_win_open` (WIN_CFG_HIDDEN)
//   3. Sets title via `mac.macos_win_set_title`
//   4. Presents the M4 GPU framebuffer via `mac.macos_win_present` (CoreGraphics CGImage -> CALayer.contents)
//   5. Pumps NSEvents via `mac.macos_win_pump` (testing default_run_loop_mode == 0 fallback)
//   6. Closes & releases cleanly via `mac.macos_win_close` (twice to verify idempotency)

org 0x100000000

import "std/abi/macho64.asm" as mo
import "std/abi/darwin.asm" as dar
import "std/abi/window.asm" as wabi
import "std/os/macos_window.asm" as mac
import "std/gpu/apple/metal_rt.asm" as mtl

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
// Mach-O 64-bit ARM64 Header (14 Load Commands, PIE, Chained Fixups)
// ============================================================================
mach_hdr:
    dword mo.MH_MAGIC_64, mo.CPU_TYPE_ARM64, mo.CPU_SUBTYPE_ARM64_ALL, mo.MH_EXECUTE
    dword 14, cmds_end - cmds_start
    dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0

cmds_start:
    // Seg 0: __PAGEZERO
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
    qword 0, mo.PAGEZERO_SIZE, 0, 0
    dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

    // Seg 1: __TEXT + __text
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR, data_seg - mach_hdr, 0, data_seg - mach_hdr
    dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
    byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (_start - mach_hdr), text_end - _start
    dword _start - mach_hdr, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

    // Seg 2: __DATA (16 KiB GOT page for MetalProcs + DarwinProcs)
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (data_seg - mach_hdr), mo.ARM64_PAGE_SIZE, data_seg - mach_hdr, mo.ARM64_PAGE_SIZE
    dword mo.VM_PROT_RW, mo.VM_PROT_RW, 0, 0

    // Seg 3: __LINKEDIT
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (linkedit_seg - mach_hdr), mo.ARM64_PAGE_SIZE, linkedit_seg - mach_hdr, linkedit_end - linkedit_seg
    dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

    // LC_DYLD_CHAINED_FIXUPS
    dword mo.LC_DYLD_CHAINED_FIXUPS, 16
    dword linkedit_seg - mach_hdr, linkedit_end - linkedit_seg

    // LC_LOAD_DYLINKER
    dword mo.LC_LOAD_DYLINKER, 32, 12
    byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

    // Ordinal 1: libSystem.B.dylib (56B = 24 + 26 + 6)
    dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
    byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0

    // Ordinal 2: libobjc.A.dylib (56B = 24 + 24 + 8)
    dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x00e40000, 0x00010000
    byte "/usr/lib/libobjc.A.dylib", 0, 0, 0, 0, 0, 0, 0, 0

    // Ordinal 3: Metal.framework (88B = 24 + 59 + 5)
    dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x017f0100, 0x00010000
    byte "/System/Library/Frameworks/Metal.framework/Versions/A/Metal", 0, 0, 0, 0, 0

    // Ordinal 4: AppKit.framework (88B = 24 + 61 + 3)
    dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x0ad71485, 0x002d0000
    byte "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit", 0, 0, 0

    // Ordinal 5: CoreGraphics.framework (104B = 24 + 73 + 7)
    dword mo.LC_LOAD_DYLIB, 104, 24, 2, 0x08020106, 0x00400000
    byte "/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics", 0, 0, 0, 0, 0, 0, 0

    // LC_BUILD_VERSION
    dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
    dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

    // LC_UUID
    dword mo.LC_UUID, mo.UUID_CMD_SIZE
    dword 0x676f796b, 0x6e69776d, 0x736f6361, 0x346d7061

    // LC_MAIN
    dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
    qword _start - mach_hdr, 0

cmds_end:
    fill 64, 0

// ============================================================================
// Entry Point — Live M4 GPU + std/os/macos_window.asm Proof!
// ============================================================================
align 4
_start:
    frame save x19..x22, x29, x30, locals(mctx: u8[32], buf_fb: u8[24], buf_u: u8[24], kern: u8[16], disp: u8[88], mwin: u8[96], wcfg: u8[48], surf: u8[32]), align 16
        // 1. Render 128x128 xor_rgba frame on Apple M4 10-core GPU
        add x0, sp, frame.mctx
        adrp x1, got_metal_procs
        bl mtl.metal_init
        cbnz x0, .fail

        add x0, sp, frame.mctx
        add x1, sp, frame.buf_fb
        mov x2, 128 * 128 * 4
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        add x0, sp, frame.mctx
        add x1, sp, frame.buf_u
        mov x2, 64
        bl mtl.metal_buf_alloc
        cbnz x0, .fail
        ldr x9, [sp, frame.buf_u + mtl.MetalBuf.cpu_ptr]
        mov w10, 128
        str w10, [x9]

        add x0, sp, frame.mctx
        add x1, sp, frame.kern
        adr x2, sh_xor_msl
        adr x3, s_fn_main
        bl mtl.metal_compile_msl
        cbnz x0, .fail

        add x9, sp, frame.buf_fb
        str x9, [sp, frame.disp + mtl.MetalDispatch.buf0]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf1]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf2]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf3]
        add x9, sp, frame.buf_u
        str x9, [sp, frame.disp + mtl.MetalDispatch.unif]
        mov x9, 16
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_x]
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_y]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_z]
        mov x9, 8
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_x]
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_y]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_z]

        add x0, sp, frame.mctx
        add x1, sp, frame.kern
        add x2, sp, frame.disp
        bl mtl.metal_dispatch_sync
        cbnz x0, .fail

        // 2. Open native macOS AppKit window via std/os/macos_window.asm (hidden for clean CI run!)
        mov w9, wabi.WinConfig.SIZE
        str w9, [sp, frame.wcfg + wabi.WinConfig.size]
        mov w9, wabi.WIN_CFG_HIDDEN
        str w9, [sp, frame.wcfg + wabi.WinConfig.flags]
        mov w9, 128
        str w9, [sp, frame.wcfg + wabi.WinConfig.width]
        str w9, [sp, frame.wcfg + wabi.WinConfig.height]
        adr x9, s_win_title
        str x9, [sp, frame.wcfg + wabi.WinConfig.title_utf8_z]
        str xzr, [sp, frame.wcfg + wabi.WinConfig.app_id_utf8_z]
        adrp x9, got_metal_procs
        add x9, x9, got_darwin_procs - got_metal_procs
        str x9, [sp, frame.wcfg + wabi.WinConfig.platform_ctx]
        mov w9, wabi.WIN_BLUR_ACRYLIC
        str w9, [sp, frame.wcfg + wabi.WinConfig.backdrop]
        str wzr, [sp, frame.wcfg + wabi.WinConfig.titlebar_h]

        add x0, sp, frame.mwin
        add x1, sp, frame.wcfg
        mov x2, 0
        bl mac.macos_win_open
        cbnz x0, .fail

        // 3. Set window title via macos_win_set_title
        add x0, sp, frame.mwin
        adr x1, s_win_title2
        bl mac.macos_win_set_title
        cbnz x0, .fail

        // 4. Present the M4 Metal-rendered BGRA8 surface via macos_win_present (CGImage -> CALayer)!
        ldr x9, [sp, frame.buf_fb + mtl.MetalBuf.cpu_ptr]
        str x9, [sp, frame.surf + wabi.Surface.pixels]
        mov w9, 128
        str w9, [sp, frame.surf + wabi.Surface.width]
        str w9, [sp, frame.surf + wabi.Surface.height]
        mov w9, 128 * 4
        str w9, [sp, frame.surf + wabi.Surface.stride_bytes]
        str wzr, [sp, frame.surf + wabi.Surface._reserved]
        mov x9, 128 * 128 * 4
        str x9, [sp, frame.surf + wabi.Surface.byte_len]

        add x0, sp, frame.mwin
        add x1, sp, frame.surf
        mov x2, 0
        bl mac.macos_win_present
        cbnz x0, .fail

        // 5. Pump AppKit event loop via macos_win_pump (tests default_run_loop_mode == 0 fallback!)
        add x0, sp, frame.mwin
        mov x1, 0
        bl mac.macos_win_pump
        cbnz x0, .fail

        // 6. Close window TWICE via macos_win_close (verifies clean release + idempotency!)
        add x0, sp, frame.mwin
        bl mac.macos_win_close
        cbnz x0, .fail
        add x0, sp, frame.mwin
        bl mac.macos_win_close
        cbnz x0, .fail

        mov x0, 1
        adr x1, s_pass
        mov x2, s_pass_end - s_pass
        mov x16, dar.SYS_WRITE
        svc 0x80
        mov x0, 0
        mov x16, dar.SYS_EXIT
        svc 0x80

    .fail:
        mov x0, 2
        adr x1, s_fail
        mov x2, s_fail_end - s_fail
        mov x16, dar.SYS_WRITE
        svc 0x80
        mov x0, 1
        mov x16, dar.SYS_EXIT
        svc 0x80
    end
    ret

s_fn_main:    byte "kyogre_main", 0
s_win_title:  byte "Kyogre M4 Live AppKit Window", 0
s_win_title2: byte "Kyogre M4 GPU + Cocoa Presenter", 0
s_pass:       byte "PASS: Zero-C pure-Kyogre Mach-O ran M4 Metal GPU + std/os/macos_window.asm live on macOS!\n"
s_pass_end:
s_fail:       byte "FAIL: M4 macos_window live test failed!\n"
s_fail_end:

emit mtl.text
emit mac.text

align 8
sh_xor_msl:
    emit xor_rgba as gpu.target

text_end:
align 0x4000

// ============================================================================
// Segment 2: __DATA — Single Chained-Fixup GOT Page Holding MetalProcs + DarwinProcs!
// ============================================================================
data_seg:
got_metal_procs:
    // MetalProcs (48 bytes = 6 qwords, offsets 0x00..0x28)
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0   // +0x00 _MTLCreateSystemDefaultDevice
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1   // +0x08 _objc_getClass
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2   // +0x10 _sel_registerName
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3   // +0x18 _objc_msgSend
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 4   // +0x20 _objc_autoreleasePoolPush
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 5   // +0x28 _objc_autoreleasePoolPop

got_darwin_procs:
    // DarwinProcs (112 bytes = 14 qwords, offsets 0x30..0x98)
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1   // +0   _objc_getClass
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2   // +8   _sel_registerName
    qword mo.DYLD_CHAINED_BIND64 | (4 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3   // +16  _objc_msgSend (next=4 skips +24!)
    qword 0                                                                // +24  objc_msg_send_stret (0 on arm64)
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 4   // +32  _objc_autoreleasePoolPush
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 5   // +40  _objc_autoreleasePoolPop
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 6   // +48  _CGColorSpaceCreateDeviceRGB
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 7   // +56  _CGColorSpaceRelease
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 8   // +64  _CGDataProviderCreateWithData
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 9   // +72  _CGDataProviderRelease
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 10  // +80  _CGImageCreate
    qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 11  // +88  _CGImageRelease (chain end!)
    qword 0                                                                // +96  ns_string_from_utf8 (optional)
    qword 0                                                                // +104 default_run_loop_mode (optional -> fallback!)
align 0x4000

// ============================================================================
// Segment 3: __LINKEDIT — LC_DYLD_CHAINED_FIXUPS (12 unique symbols!)
// ============================================================================
linkedit_seg:
    dword 0, cf_starts - linkedit_seg, cf_imports - linkedit_seg, cf_syms - linkedit_seg
    dword 12, mo.DYLD_CHAINED_IMPORT, 0, 0
cf_starts:
    dword 4, 0, 0, cf_seg_data - cf_starts, 0, 0
cf_seg_data:
    dword 24
    word  mo.ARM64_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
    qword data_seg - mach_hdr
    dword 0
    word  1, 0
cf_imports:
    dword 3 | ((sym_mtl_dev - cf_syms) << 9)    // 0: Metal
    dword 2 | ((sym_get_cls - cf_syms) << 9)    // 1: libobjc
    dword 2 | ((sym_sel_reg - cf_syms) << 9)    // 2: libobjc
    dword 2 | ((sym_msg_snd - cf_syms) << 9)    // 3: libobjc
    dword 2 | ((sym_ap_push - cf_syms) << 9)    // 4: libobjc
    dword 2 | ((sym_ap_pop  - cf_syms) << 9)    // 5: libobjc
    dword 5 | ((sym_cs_rgb  - cf_syms) << 9)    // 6: CoreGraphics
    dword 5 | ((sym_cs_rel  - cf_syms) << 9)    // 7: CoreGraphics
    dword 5 | ((sym_dp_new  - cf_syms) << 9)    // 8: CoreGraphics
    dword 5 | ((sym_dp_rel  - cf_syms) << 9)    // 9: CoreGraphics
    dword 5 | ((sym_img_new - cf_syms) << 9)    // 10: CoreGraphics
    dword 5 | ((sym_img_rel - cf_syms) << 9)    // 11: CoreGraphics
cf_syms:
    byte 0
sym_mtl_dev: byte "_MTLCreateSystemDefaultDevice", 0
sym_get_cls: byte "_objc_getClass", 0
sym_sel_reg: byte "_sel_registerName", 0
sym_msg_snd: byte "_objc_msgSend", 0
sym_ap_push: byte "_objc_autoreleasePoolPush", 0
sym_ap_pop:  byte "_objc_autoreleasePoolPop", 0
sym_cs_rgb:  byte "_CGColorSpaceCreateDeviceRGB", 0
sym_cs_rel:  byte "_CGColorSpaceRelease", 0
sym_dp_new:  byte "_CGDataProviderCreateWithData", 0
sym_dp_rel:  byte "_CGDataProviderRelease", 0
sym_img_new: byte "_CGImageCreate", 0
sym_img_rel: byte "_CGImageRelease", 0
align 16
linkedit_end:
