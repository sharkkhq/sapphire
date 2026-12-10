// examples/gpu/m4_window_standalone.asm — ZERO-C Pure-Sapphire Live AppKit + Metal M4 GPU Verification!
// Built with ONLY `./sapphire build --target darwin_a64 --gpu apple_msl` + `codesign -s -` (NO clang, NO ld, NO libc!).
// Exercises BOTH `std/gpu/apple/metal_rt.asm` AND `std/os/macos_window.asm` LIVE on macOS ARM64 silicon:
//   1. Renders 128x128 `xor_rgba` compute shader on Apple M4 10-core GPU into unified memory
//   2. Opens a real AppKit NSWindow + NSVisualEffectView + CALayer via `mac.open` (WIN_CFG_HIDDEN)
//   3. Sets title via `mac.set_title`
//   4. Presents the M4 GPU framebuffer via `mac.present` (CoreGraphics CGImage -> CALayer.contents)
//   5. Pumps NSEvents via `mac.pump` (testing default_run_loop_mode == 0 fallback)
//   6. Closes & releases cleanly via `mac.close` (twice to verify idempotency)

org 0x100000000

import "std/macho64_exe.asm" as mo_exe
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
    emit mo_exe.hdr_metal_cocoa(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, uuid0=0x676f796b, uuid1=0x6e69776d, uuid2=0x736f6361, uuid3=0x346d7061)

// ============================================================================
// Entry Point — Live M4 GPU + std/os/macos_window.asm Proof!
// ============================================================================
align 4
_start:
    frame save x19..x22, x29, x30, locals(mctx: u8[32], buf_fb: u8[24], buf_u: u8[24], kern: u8[16], disp: u8[88], mwin: u8[96], wcfg: u8[48], surf: u8[32]), align 16
        // 1. Render 128x128 xor_rgba frame on Apple M4 10-core GPU
        add x0, sp, frame.mctx
        adrp x1, got_metal_procs
        bl mtl.init
        cbnz x0, .fail

        add x0, sp, frame.mctx
        add x1, sp, frame.buf_fb
        mov x2, 128 * 128 * 4
        bl mtl.buf_alloc
        cbnz x0, .fail

        add x0, sp, frame.mctx
        add x1, sp, frame.buf_u
        mov x2, 64
        bl mtl.buf_alloc
        cbnz x0, .fail
        ldr x9, [sp, frame.buf_u + mtl.MetalBuf.cpu_ptr]
        mov w10, 128
        str w10, [x9]

        add x0, sp, frame.mctx
        add x1, sp, frame.kern
        adr x2, sh_xor_msl
        adr x3, s_fn_main
        bl mtl.compile_msl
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
        bl mtl.dispatch_sync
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
        add x9, x9, mtl.MetalProcs.SIZE
        str x9, [sp, frame.wcfg + wabi.WinConfig.platform_ctx]
        mov w9, wabi.WIN_BLUR_ACRYLIC
        str w9, [sp, frame.wcfg + wabi.WinConfig.backdrop]
        str wzr, [sp, frame.wcfg + wabi.WinConfig.titlebar_h]

        add x0, sp, frame.mwin
        add x1, sp, frame.wcfg
        mov x2, 0
        bl mac.open
        cbnz x0, .fail

        // 3. Set window title via macos_win_set_title
        add x0, sp, frame.mwin
        adr x1, s_win_title2
        bl mac.set_title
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
        bl mac.present
        cbnz x0, .fail

        // 5. Pump AppKit event loop via macos_win_pump (tests default_run_loop_mode == 0 fallback!)
        add x0, sp, frame.mwin
        mov x1, 0
        bl mac.pump
        cbnz x0, .fail

        // 6. Close window TWICE via macos_win_close (verifies clean release + idempotency!)
        add x0, sp, frame.mwin
        bl mac.close
        cbnz x0, .fail
        add x0, sp, frame.mwin
        bl mac.close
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

s_fn_main:    byte "sapphire_main", 0
s_win_title:  byte "Sapphire M4 Live AppKit Window", 0
s_win_title2: byte "Sapphire M4 GPU + Cocoa Presenter", 0
s_pass:       byte "PASS: Zero-C pure-Sapphire Mach-O ran M4 Metal GPU + std/os/macos_window.asm live on macOS!\n"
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
    emit mo_exe.got_metal_cocoa

// ============================================================================
// Segment 3: __LINKEDIT — LC_DYLD_CHAINED_FIXUPS (12 unique symbols!)
// ============================================================================
linkedit_seg:
    emit mo_exe.fixups_metal_cocoa(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
