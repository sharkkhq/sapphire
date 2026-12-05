// examples/gpu/m4_aquarium_pure.asm — 100% ZERO-C Native macOS Cocoa + Apple M4 GPU Aquarium!
// Built with ONLY `./kyogre build --target darwin_a64 --gpu apple_msl` + `codesign -s -` (ZERO C, ZERO ObjC, ZERO clang!).
// Combines:
//   - `std/macho64_exe.asm` (LC_DYLD_CHAINED_FIXUPS for Metal + AppKit + CoreGraphics + libobjc)
//   - `std/gpu/apple/metal_rt.asm` (6 assembly-time `--gpu apple_msl` Aquarium exhibits)
//   - `std/os/macos_window.asm` (native NSWindow + CGImage presenter + WinEventQueue EV_KEY/EV_CLOSE)
//
// Usage:
//   ./aquarium-m4-pure            Open live 60 FPS interactive macOS window (Left/Right switches, Esc/Q quits)
//   ./aquarium-m4-pure --bench    Headless verification of all 6 exhibits @ 640x360 + hidden Cocoa present

org 0x100000000

import "std/abi/darwin.asm" as dar
import "std/abi/window.asm" as wabi
import "std/macho64_exe.asm" as mo_exe
import "std/os/macos_window.asm" as mac
import "std/gpu/apple/metal_rt.asm" as mtl

import "examples/gpu/aquarium_shaders/gs_liquids_01_impact_splash_crown.asm" as sh_splash
import "examples/gpu/aquarium_shaders/gs_fungi_marine_06_translucent_moon_jellyfish_bell.asm" as sh_jelly
import "examples/gpu/aquarium_shaders/gs_vfx_stylized_04_violet_void_blackhole_pull.asm" as sh_void
import "examples/gpu/aquarium_shaders/gs_vfx_stylized_09_jade_wind_tornado_ribbons.asm" as sh_jade
import "examples/gpu/aquarium_shaders/gs_animal_01_human_iris_fibres_responding_to_pupil_dilation.asm" as sh_iris
import "examples/gpu/aquarium_shaders/gs_minerals_02_quartz_points_lining_a_geode.asm" as sh_geode

AQ_W        = 640
AQ_H        = 360
AQ_PIXELS   = AQ_W * AQ_H
AQ_FB_BYTES = AQ_PIXELS * 4
AQ_COUNT    = 6

// ============================================================================
// Mach-O 64-bit Header via std/macho64_exe.asm (Metal + AppKit + CoreGraphics)
// ============================================================================
mach_hdr:
    emit mo_exe.hdr_metal_cocoa(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end)

align 4
_start:
    frame save x19..x27, x29, x30, locals(mctx: u8[32], buf_fb: u8[24], buf_ubo: u8[24], buf_u: u8[24], kerns: u8[96], disp: u8[88], mwin: u8[96], wcfg: u8[48], surf: u8[32]), align 16
        // Check if argv[1] starts with '-' (e.g. --bench -> headless mode)
        mov x26, 0                      // x26 = bench_mode (0=interactive, 1=bench)
        cmp x0, 2
        b.lt .no_arg
        ldr x9, [x1, 8]
        ldrb w10, [x9]
        cmp w10, '-'
        b.ne .no_arg
        mov x26, 1
    .no_arg:

        // Allocate 16 KiB RW page via Darwin mmap for WinEventQueue (2064B)
        mov x0, 0
        mov x1, 0x4000
        mov x2, dar.PROT_READ | dar.PROT_WRITE
        mov x3, dar.MAP_PRIV_ANON
        mov x4, -1
        mov x5, 0
        mov x16, dar.SYS_MMAP
        svc 0x80
        b.cs .fail
        mov x27, x0                     // x27 = WinEventQueue*
        mov w9, wabi.WIN_EVQ_MASK
        str w9, [x27, wabi.WinEventQueue.mask]

        // 1. Initialize Metal device + queue on Apple M4
        adrp x19, got_base              // x19 = MetalProcs*, x19 + 48 = DarwinProcs*
        add x0, sp, frame.mctx
        mov x1, x19
        bl mtl.metal_init
        cbnz x0, .fail

        // 2. Allocate unified-memory buffers: fb (640*360*4), ubo (256B), dims (64B)
        add x0, sp, frame.mctx
        add x1, sp, frame.buf_fb
        movz x2, AQ_FB_BYTES & 0xffff
        movk x2, (AQ_FB_BYTES >> 16) & 0xffff, lsl 16
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        add x0, sp, frame.mctx
        add x1, sp, frame.buf_ubo
        mov x2, 256
        bl mtl.metal_buf_alloc
        cbnz x0, .fail

        add x0, sp, frame.mctx
        add x1, sp, frame.buf_u
        mov x2, 64
        bl mtl.metal_buf_alloc
        cbnz x0, .fail
        ldr x9, [sp, frame.buf_u + mtl.MetalBuf.cpu_ptr]
        mov w10, AQ_W
        str w10, [x9, 0]
        mov w10, AQ_H
        str w10, [x9, 4]

        // 3. Compile all 6 assembly-time-emitted MSL Aquarium shaders on Metal 4
        adr x20, sh_rel_tbl
        mov x21, 0
    .comp_lp:
        ldr x9, [x20, x21, lsl 3]
        add x2, x20, x9                 // MSL source ptr
        add x1, sp, frame.kerns
        add x1, x1, x21, lsl 4
        add x0, sp, frame.mctx
        adr x3, s_fn_main
        bl mtl.metal_compile_msl
        cbnz x0, .fail
        add x21, x21, 1
        cmp x21, AQ_COUNT
        b.lt .comp_lp

        // Pre-populate static MetalDispatch fields (buf0=fb, buf1=ubo, unif=dims, grid=80x90x1, local=8x4x1)
        add x9, sp, frame.buf_fb
        str x9, [sp, frame.disp + mtl.MetalDispatch.buf0]
        add x9, sp, frame.buf_ubo
        str x9, [sp, frame.disp + mtl.MetalDispatch.buf1]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf2]
        str xzr, [sp, frame.disp + mtl.MetalDispatch.buf3]
        add x9, sp, frame.buf_u
        str x9, [sp, frame.disp + mtl.MetalDispatch.unif]
        mov x9, AQ_W >> 3
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_x]
        mov x9, AQ_H >> 2
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_y]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.grid_z]
        mov x9, 8
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_x]
        mov x9, 4
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_y]
        mov x9, 1
        str x9, [sp, frame.disp + mtl.MetalDispatch.local_z]

        // Initialize UBO template (640x360, yaw=0.4, pitch=0.25, dist=2.6)
        ldr x22, [sp, frame.buf_ubo + mtl.MetalBuf.cpu_ptr]
        adr x9, ubo_init_data
        ldp x10, x11, [x9, 0]
        stp x10, x11, [x22, 0]
        ldp x10, x11, [x9, 16]
        stp x10, x11, [x22, 16]
        ldp x10, x11, [x9, 32]
        stp x10, x11, [x22, 32]
        ldp x10, x11, [x9, 48]
        stp x10, x11, [x22, 48]

        // 4. Open native macOS AppKit window via std/os/macos_window.asm
        mov w9, wabi.WinConfig.SIZE
        str w9, [sp, frame.wcfg + wabi.WinConfig.size]
        mov w9, wabi.WIN_CFG_SSD
        cbz x26, .win_vis
        orr w9, w9, wabi.WIN_CFG_HIDDEN
    .win_vis:
        str w9, [sp, frame.wcfg + wabi.WinConfig.flags]
        mov w9, AQ_W
        str w9, [sp, frame.wcfg + wabi.WinConfig.width]
        mov w9, AQ_H
        str w9, [sp, frame.wcfg + wabi.WinConfig.height]
        adr x9, s_title
        str x9, [sp, frame.wcfg + wabi.WinConfig.title_utf8_z]
        str xzr, [sp, frame.wcfg + wabi.WinConfig.app_id_utf8_z]
        add x9, x19, 48                 // DarwinProcs*
        str x9, [sp, frame.wcfg + wabi.WinConfig.platform_ctx]
        str wzr, [sp, frame.wcfg + wabi.WinConfig.backdrop]
        str wzr, [sp, frame.wcfg + wabi.WinConfig.titlebar_h]

        add x0, sp, frame.mwin
        add x1, sp, frame.wcfg
        mov x2, x27
        bl mac.macos_win_open
        cbnz x0, .fail

        // Prepare Surface pointing at Metal unified-memory framebuffer (zero copy!)
        ldr x9, [sp, frame.buf_fb + mtl.MetalBuf.cpu_ptr]
        str x9, [sp, frame.surf + wabi.Surface.pixels]
        mov w9, AQ_W
        str w9, [sp, frame.surf + wabi.Surface.width]
        mov w9, AQ_H
        str w9, [sp, frame.surf + wabi.Surface.height]
        mov w9, AQ_W * 4
        str w9, [sp, frame.surf + wabi.Surface.stride_bytes]
        str wzr, [sp, frame.surf + wabi.Surface._reserved]
        movz x9, AQ_FB_BYTES & 0xffff
        movk x9, (AQ_FB_BYTES >> 16) & 0xffff, lsl 16
        str x9, [sp, frame.surf + wabi.Surface.byte_len]

        // Branch: bench mode renders & verifies all 6 exhibits + presents to Cocoa; interactive runs live loop!
        cbz x26, .interactive

        // ---- Headless --bench Mode: Render all 6 exhibits @ 640x360, verify pixels, present & close ----
        mov x23, 0
    .bench_lp:
        add x0, sp, frame.mctx
        add x1, sp, frame.kerns
        add x1, x1, x23, lsl 4
        add x2, sp, frame.disp
        bl mtl.metal_dispatch_sync
        cbnz x0, .fail

        // Count color transitions to verify rich non-blank output
        ldr x9, [sp, frame.buf_fb + mtl.MetalBuf.cpu_ptr]
        ldr w10, [x9]
        mov x11, 0                      // transitions
        mov x12, 1
        movz x13, AQ_PIXELS & 0xffff
        movk x13, (AQ_PIXELS >> 16) & 0xffff, lsl 16
    .b_cnt:
        ldr w14, [x9, x12, lsl 2]
        cmp w14, w10
        b.eq .b_same
        add x11, x11, 1
        mov w10, w14
    .b_same:
        add x12, x12, 1
        cmp x12, x13
        b.lt .b_cnt
        movz x14, 10000
        cmp x11, x14
        b.lt .fail

        // Present frame via std/os/macos_window.asm
        add x0, sp, frame.mwin
        add x1, sp, frame.surf
        mov x2, 0
        bl mac.macos_win_present
        cbnz x0, .fail

        add x23, x23, 1
        cmp x23, AQ_COUNT
        b.lt .bench_lp

        add x0, sp, frame.mwin
        mov x1, x27
        bl mac.macos_win_pump
        add x0, sp, frame.mwin
        bl mac.macos_win_close

        mov x0, 1
        adr x1, s_pass
        mov x2, s_pass_end - s_pass
        mov x16, dar.SYS_WRITE
        svc 0x80
        mov x0, 0
        mov x16, dar.SYS_EXIT
        svc 0x80

        // ---- Interactive Mode: Live M4 GPU Aquarium Window (Left/Right switches, Esc/Q/Close quits) ----
    .interactive:
        mov x23, 0                      // current exhibit 0..5
        adr x9, dt_step
        ldr s8, [x9]                    // dt = 0.016f
    .live_lp:
        // Advance ubo.time (+8)
        ldr s0, [x22, 8]
        fadd s0, s0, s8
        str s0, [x22, 8]

        // Render current exhibit on Apple M4 GPU
        add x0, sp, frame.mctx
        add x1, sp, frame.kerns
        add x1, x1, x23, lsl 4
        add x2, sp, frame.disp
        bl mtl.metal_dispatch_sync
        cbnz x0, .live_exit

        // Present to macOS window
        add x0, sp, frame.mwin
        add x1, sp, frame.surf
        mov x2, 0
        bl mac.macos_win_present

        // Pump AppKit events into WinEventQueue
        add x0, sp, frame.mwin
        mov x1, x27
        bl mac.macos_win_pump

        // Drain WinEventQueue (EV_CLOSE=7, EV_KEY=1: Esc=1, Q=16, Left=105, Right=106)
    .ev_lp:
        ldr w9, [x27, wabi.WinEventQueue.head]
        ldr w10, [x27, wabi.WinEventQueue.tail]
        cmp w9, w10
        b.eq .live_lp
        and w11, w10, wabi.WIN_EVQ_MASK
        add x12, x27, wabi.WinEventQueue.events
        add x12, x12, x11, lsl 5
        add w10, w10, 1
        str w10, [x27, wabi.WinEventQueue.tail]

        ldr w13, [x12, wabi.InputEvent.kind]
        cmp w13, wabi.EV_CLOSE
        b.eq .live_exit
        cmp w13, wabi.EV_KEY
        b.ne .ev_lp
        ldr w13, [x12, wabi.InputEvent.flags]
        tst w13, wabi.EVF_PRESS
        b.eq .ev_lp
        ldr w13, [x12, wabi.InputEvent.a]
        cmp w13, 1                      // Esc
        b.eq .live_exit
        cmp w13, 16                     // Q
        b.eq .live_exit
        cmp w13, 106                    // Right arrow -> next exhibit
        b.ne .chk_left
        add x23, x23, 1
        cmp x23, AQ_COUNT
        b.lo .ev_lp
        mov x23, 0
        b .ev_lp
    .chk_left:
        cmp w13, 105                    // Left arrow -> prev exhibit
        b.ne .ev_lp
        cbnz x23, .dec_ex
        mov x23, AQ_COUNT
    .dec_ex:
        sub x23, x23, 1
        b .ev_lp

    .live_exit:
        add x0, sp, frame.mwin
        bl mac.macos_win_close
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

align 16
// Initial 64B Aquarium UBO: res=(640,360), time=1.25, yaw=0.4, pitch=0.25, dist=2.6, cos/sin, light=0, open=0.5, cam=0
ubo_init_data:
    f32 640.0, 360.0, 1.25, 0.4
    f32 0.25, 2.6, 0.921061, 0.389418
    f32 0.968912, 0.247404
    dword 0
    f32 0.5
    dword 0, 0, 0, 0

dt_step:    f32 0.0166667
s_fn_main:  byte "kyogre_main", 0
s_title:    byte "The Aquarium - 100% Zero-C Pure Kyogre on Apple M4 GPU", 0
s_pass:     byte "PASS: 100% Zero-C Pure-Kyogre Aquarium rendered & presented all 6 exhibits @ 640x360 on Apple M4 GPU!\n"
s_pass_end:
s_fail:     byte "FAIL: Pure-Kyogre M4 Aquarium failed!\n"
s_fail_end:

align 8
sh_rel_tbl:
    qword msl_splash - sh_rel_tbl
    qword msl_jelly  - sh_rel_tbl
    qword msl_void   - sh_rel_tbl
    qword msl_jade   - sh_rel_tbl
    qword msl_iris   - sh_rel_tbl
    qword msl_geode  - sh_rel_tbl

emit mtl.text
emit mac.text

align 8
msl_splash:
    emit sh_splash.gs_liquids_01_impact_splash_crown as apple_msl
align 8
msl_jelly:
    emit sh_jelly.gs_fungi_marine_06_translucent_moon_jellyfish_bell as apple_msl
align 8
msl_void:
    emit sh_void.gs_vfx_stylized_04_violet_void_blackhole_pull as apple_msl
align 8
msl_jade:
    emit sh_jade.gs_vfx_stylized_09_jade_wind_tornado_ribbons as apple_msl
align 8
msl_iris:
    emit sh_iris.gs_animal_01_human_iris_fibres_responding_to_pupil_dilation as apple_msl
align 8
msl_geode:
    emit sh_geode.gs_minerals_02_quartz_points_lining_a_geode as apple_msl

text_end:
align 0x4000

data_seg:
got_base:
    emit mo_exe.got_metal_cocoa

linkedit_seg:
    emit mo_exe.fixups_metal_cocoa(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
