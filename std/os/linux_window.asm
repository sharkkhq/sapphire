// std/os/linux_window.asm — Layer 2: Unified Zero-Dependency Linux Windowing (Wayland + X11, x86-64 & AArch64)
// Dependencies: Layer 0 (abi/linux, abi/wayland, abi/x11), Layer 1 (mem), Layer 2 (os/linux, os/wayland, os/x11).
// Emits 0 bytes on import. Portable `do ... end` (`sysv_x64`, `aapcs64`).
// ZERO libwayland-client, ZERO libX11, ZERO libxcb, ZERO libc, ZERO hidden globals!
// Auto-selects native Wayland when WAYLAND_DISPLAY is present and falls back seamlessly to X11
// when DISPLAY is present (or select explicitly via open_backend / open_fd).
// Exposes both legacy framebuffer/DMA-BUF APIs and the unified desktop facade (config, state,
// ordered InputEvent FIFO, EWMH/xdg-shell ops, ARGB32 transparency, blur, keymap fd).
// Caller-owned LinuxWindow & wl.LinuxInput (288B, layout-compatible with WinInput).
// All routines are contract-verified by kyogre check/advise --contracts on both sysv_x64 and aapcs64.

import "../abi/linux.asm" as sys
import "../abi/wayland.asm" as wl
import "../abi/x11.asm" as x11p
import "wayland.asm" as wayland
import "x11.asm" as x11c

if_arch x86
    bits 64
end

X11_WIN_SIZE = x11c.X11Window.SIZE

LINUX_WIN_AUTO    = 0           // try Wayland first, fall back to X11
LINUX_WIN_WAYLAND = 1           // force native Wayland
LINUX_WIN_X11     = 2           // force native X11

// Caller-owned unified Linux window handle (16496 bytes; embeds Wayland/X11 union storage)
// Note: X11Window.SIZE (16480) >= WlWindow.SIZE (10032), so 16480B holds either backend cleanly!
struct LinuxWindow
    backend:   u32              // +0   LINUX_WIN_WAYLAND (1) or LINUX_WIN_X11 (2), 0 if closed
    width:     u32              // +4
    height:    u32              // +8
    cfg_flags: u32              // +12  wl.WIN_CFG_* (preserved across Wayland->X11 fallback)
    storage:   u8[X11_WIN_SIZE] // +16..16495 (holds WlWindow or X11Window)
end
assert LinuxWindow.SIZE == 16496
assert X11_WIN_SIZE >= wayland.WlWindow.SIZE

// ============================================================================
// Unified Contracts (`sysv_x64`, `aapcs64`)
// ============================================================================

if_arch aarch64
    _LWIN_OPEN_STK    = 2944
    _LWIN_OPEN_FD_STK = 1408
    _LWIN_PUMP_STK    = 768
    _LWIN_PRES_STK    = 416
    _LWIN_RESIZE_STK  = 576
    _LWIN_WL_STK      = 352
    _LWIN_DMA_STK     = 416
    _LWIN_CHROME_STK  = 384
    _LWIN_CHKRES_STK  = 608
else
    _LWIN_OPEN_STK    = 17248
    _LWIN_OPEN_FD_STK = 13248
    _LWIN_PUMP_STK    = 544
    _LWIN_PRES_STK    = 336
    _LWIN_RESIZE_STK  = 384
    _LWIN_WL_STK      = 272
    _LWIN_DMA_STK     = 304
    _LWIN_CHROME_STK  = 304
    _LWIN_CHKRES_STK  = 432
end

contract key_down
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract key_pressed
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract set_app_id
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract set_config
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract open_backend
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_OPEN_STK
    stack_net 0
end

contract open
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_OPEN_STK
    stack_net 0
end

if_arch aarch64
contract open_fd
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, x6
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_OPEN_FD_STK
    stack_net 0
end
else
contract open_fd
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_OPEN_FD_STK
    stack_net 0
end
end

contract fd
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract poll
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_PUMP_STK
    stack_net 0
end

contract pump
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_PUMP_STK
    stack_net 0
end

contract pump_events
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_PUMP_STK
    stack_net 0
end

contract next_event
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end

contract state
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract has_blur
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract op
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 576
    stack_net 0
end

contract take_keymap_fd
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end

contract present_xrgb32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_PRES_STK
    stack_net 0
end

contract present_argb32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_PRES_STK
    stack_net 0
end

contract present_rgba32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_PRES_STK
    stack_net 0
end

contract resize
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_RESIZE_STK
    stack_net 0
end

contract start_move
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_WL_STK
    stack_net 0
end

contract backbuf_ptr
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end

contract commit_backbuf
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_WL_STK
    stack_net 0
end

contract has_dmabuf
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract create_dmabuf_buffer
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_DMA_STK
    stack_net 0
end

contract destroy_buffer
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_WL_STK
    stack_net 0
end

contract present_buffer
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_WL_STK
    stack_net 0
end

contract track_buffer
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end

contract buffer_busy
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end

contract close
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end

contract handle_chrome
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_CHROME_STK
    stack_net 0
end

contract check_resize
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _LWIN_CHKRES_STK
    stack_net 0
end

// ============================================================================
// Portable Implementation (`sysv_x64`, `aapcs64`)
// ============================================================================

region text, align=16

// key_down(arg0=wl.LinuxInput*, arg1=evdev_keycode) -> ret0=1 if currently held down, else 0
align 16
key_down:
    do
        let inp @ abi.arg0, code @ abi.arg1, rv @ abi.ret0, t0 @ abi.t0
        if inp == 0 then
            rv = 0
            ret
        end
        t0:32 = code:32
        t0:32 &= 0xff
        t0 += wl.LinuxInput.key_down
        rv = mem8[inp + t0]
        rv:32 &= 1
        ret
    end

// key_pressed(arg0=wl.LinuxInput*, arg1=evdev_keycode) -> ret0=1 if pressed since last poll (consumes pulse)
align 16
key_pressed:
    do
        let inp @ abi.arg0, code @ abi.arg1, rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        if inp == 0 then
            rv = 0
            ret
        end
        t0:32 = code:32
        t0:32 &= 0xff
        t0 += wl.LinuxInput.key_down
        t1 = mem8[inp + t0]
        code:32 = t1:32
        code:32 &= 1
        mem8[inp + t0] = code:32
        rv:32 = t1:32
        rv:32 >>= 1
        rv:32 &= 1
        ret
    end

// set_app_id(arg0=LinuxWindow*, arg1=app_id_cstr)
// Sets custom Wayland xdg_toplevel app_id & X11 WM_CLASS (call before open for initialClass!).
align 16
set_app_id:
    do
        let win @ abi.arg0, app_id @ abi.arg1, t0 @ abi.t0
        if win ~= 0 then
            t0 = win
            t0 += LinuxWindow.storage + wayland.WlWindow.app_id_ptr
            mem64[t0] = app_id
            t0 = win
            t0 += LinuxWindow.storage + x11c.X11Window.app_id_ptr
            mem64[t0] = app_id
        end
        ret
    end

// set_config(arg0=LinuxWindow*, arg1=cfg_flags)
// Sets wl.WIN_CFG_* flags in LinuxWindow.cfg_flags and both backend headers.
align 16
set_config:
    do
        let win @ abi.arg0, cfg @ abi.arg1, t0 @ abi.t0
        if win ~= 0 then
            mem32[win + LinuxWindow.cfg_flags] = cfg:32
            t0 = win
            t0 += LinuxWindow.storage + wayland.WlWindow.cfg_flags
            mem32[t0] = cfg:32
            t0 = win
            t0 += LinuxWindow.storage + x11c.X11Window.cfg_flags
            mem32[t0] = cfg:32
        end
        ret
    end

// open_backend(arg0=LinuxWindow*, arg1=wl.LinuxInput*, arg2=envp, arg3=width|(backend<<24), arg4=height, arg5=title_cstr) -> ret0=0/-err
// Note: backend is packed in arg3[31:24] (0=AUTO, 1=WAYLAND, 2=X11), width in arg3[23:0].
// Preserves app_id AND cfg_flags across LINUX_WIN_AUTO Wayland->X11 fallback!
align 16
open_backend:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0
        let win @ abi.s0, inp @ abi.s1, envp @ abi.s2, w @ abi.s3, h @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(title: u64, app_id: u64, mode: u32, _p0: u32), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            inp = a1
            envp = a2
            t0:32 = a3:32
            t0:32 >>= 24
            mem32[stack + frame.mode] = t0:32
            w:32 = a3:32
            w:32 &= 0x00ffffff
            h:32 = a4:32
            mem64[stack + frame.title] = a5

            // Snapshot app_id before Wayland attempt so AUTO fallback restores it into X11Window
            t0 = win
            t0 += LinuxWindow.storage + wayland.WlWindow.app_id_ptr
            t0 = mem64[t0]
            mem64[stack + frame.app_id] = t0

            t0 = 0
            mem32[win + LinuxWindow.backend] = t0:32
            mem32[win + LinuxWindow.width] = w:32
            mem32[win + LinuxWindow.height] = h:32

            t0 = mem32[stack + frame.mode]
            if t0:32 == LINUX_WIN_X11 then
                goto .try_x11
            end

            // Propagate cfg_flags & app_id into WlWindow right before wayland.open
            a0 = win
            a0 += LinuxWindow.storage
            a1 = mem32[win + LinuxWindow.cfg_flags]
            invoke wayland.set_config
            a0 = win
            a0 += LinuxWindow.storage
            a1 = mem64[stack + frame.app_id]
            invoke wayland.set_app_id

            // Try native Wayland first (AUTO or WAYLAND)
            a0 = win
            a0 += LinuxWindow.storage
            a1 = inp
            a2 = envp
            a3:32 = w:32
            a4:32 = h:32
            a5 = mem64[stack + frame.title]
            invoke wayland.open
            if rv == 0 then
                t0 = LINUX_WIN_WAYLAND
                mem32[win + LinuxWindow.backend] = t0:32
                // Propagate compositor's initial configured dimensions back into LinuxWindow.width/height!
                t0 = mem32[win + LinuxWindow.storage + wayland.WlWindow.width]
                mem32[win + LinuxWindow.width] = t0:32
                t0 = mem32[win + LinuxWindow.storage + wayland.WlWindow.height]
                mem32[win + LinuxWindow.height] = t0:32
                rv = 0
                goto .done
            end

            t0 = mem32[stack + frame.mode]
            if t0:32 == LINUX_WIN_WAYLAND then
                goto .done
            end

        .try_x11:
            // Restore app_id and cfg_flags into X11Window before x11c.open
            a0 = win
            a0 += LinuxWindow.storage
            a1 = mem64[stack + frame.app_id]
            invoke x11c.set_app_id
            a0 = win
            a0 += LinuxWindow.storage
            a1 = mem32[win + LinuxWindow.cfg_flags]
            invoke x11c.set_config

            a0 = win
            a0 += LinuxWindow.storage
            a1 = inp
            a2 = envp
            a3:32 = w:32
            a4:32 = h:32
            a5 = mem64[stack + frame.title]
            invoke x11c.open
            if rv == 0 then
                t0 = LINUX_WIN_X11
                mem32[win + LinuxWindow.backend] = t0:32
                rv = 0
            end

        .done:
        end
        ret
    end

// open(arg0=LinuxWindow*, arg1=wl.LinuxInput*, arg2=envp, arg3=width, arg4=height, arg5=title_cstr) -> ret0=0/-err
// Auto-detects Wayland (preferred) or X11 fallback.
align 16
open:
    do
        let a3 @ abi.arg3
        a3:32 &= 0x00ffffff
        goto open_backend
    end

// open_fd(arg0=LinuxWindow*, arg1=backend, arg2=fd, arg3=w, arg4=h, arg5=title_cstr, arg6/[rsp+8]=input_ptr) -> ret0=0/-err
// Opens a pre-connected AF_UNIX Wayland (LINUX_WIN_WAYLAND) or X11 (LINUX_WIN_X11) socket fd.
align 16
open_fd:
if_arch x86_64
    mov r10, [rsp + 8]              // 7th SysV AMD64 arg: input_ptr -> abi.t0
elseif_arch aarch64
    mov x9, x6                      // 7th AAPCS64 arg: input_ptr -> abi.t0
end
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0
        let win @ abi.s0, w @ abi.s1, h @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(title: u64, inp: u64, fd: i32, backend: u32), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a2:32 <s 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a3:32 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a4:32 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            mem32[stack + frame.backend] = a1:32
            mem32[stack + frame.fd] = a2:32
            w:32 = a3:32
            h:32 = a4:32
            mem64[stack + frame.title] = a5
            mem64[stack + frame.inp] = t0

            t0 = 0
            mem32[win + LinuxWindow.backend] = t0:32
            mem32[win + LinuxWindow.width] = w:32
            mem32[win + LinuxWindow.height] = h:32

            t0 = mem32[stack + frame.backend]
            match t0
            when LINUX_WIN_WAYLAND then
                a0 = win
                a0 += LinuxWindow.storage
                a1 = mem32[win + LinuxWindow.cfg_flags]
                invoke wayland.set_config

                a0 = win
                a0 += LinuxWindow.storage
                a1 = mem32[stack + frame.fd]
                a2:32 = w:32
                a3:32 = h:32
                a4 = mem64[stack + frame.title]
                a5 = mem64[stack + frame.inp]
                invoke wayland.open_fd
                if rv == 0 then
                    t0 = LINUX_WIN_WAYLAND
                    mem32[win + LinuxWindow.backend] = t0:32
                    t0 = mem32[win + LinuxWindow.storage + wayland.WlWindow.width]
                    mem32[win + LinuxWindow.width] = t0:32
                    t0 = mem32[win + LinuxWindow.storage + wayland.WlWindow.height]
                    mem32[win + LinuxWindow.height] = t0:32
                    rv = 0
                end
            when LINUX_WIN_X11 then
                a0 = win
                a0 += LinuxWindow.storage
                a1 = mem32[win + LinuxWindow.cfg_flags]
                invoke x11c.set_config

                a0 = win
                a0 += LinuxWindow.storage
                a1 = mem32[stack + frame.fd]
                a2:32 = w:32
                a3:32 = h:32
                a4 = mem64[stack + frame.title]
                a5 = mem64[stack + frame.inp]
                invoke x11c.open_fd
                if rv == 0 then
                    t0 = LINUX_WIN_X11
                    mem32[win + LinuxWindow.backend] = t0:32
                    rv = 0
                end
            else
                rv = -sys.EINVAL
            end
        .done:
        end
        ret
    end

// fd(arg0=LinuxWindow*) -> ret0=socket fd or -1
align 16
fd:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            win += LinuxWindow.storage
            match t0
            when LINUX_WIN_WAYLAND goto wayland.fd
            when LINUX_WIN_X11 goto x11c.fd
            end
        end
        rv = -1
        ret
    end

// poll(arg0=LinuxWindow*, arg1=timeout_ms) -> ret0=0 ok / -err
align 16
poll:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            win += LinuxWindow.storage
            match t0
            when LINUX_WIN_WAYLAND goto wayland.poll
            when LINUX_WIN_X11 goto x11c.poll
            end
        end
        rv = -sys.EINVAL
        ret
    end

// pump(arg0=LinuxWindow*, arg1=timeout_ms) -> ret0=0 ok / -err
// Unified event pump for both Wayland and X11 backends.
align 16
pump:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            win += LinuxWindow.storage
            match t0
            when LINUX_WIN_WAYLAND goto wayland.pump
            when LINUX_WIN_X11 goto x11c.pump
            end
        end
        rv = -sys.EINVAL
        ret
    end

// pump_events(arg0=LinuxWindow*, arg1=timeout_ms) -> ret0=0 / -err
// Legacy helper: drains Wayland wire events (including wl_buffer.release) without clearing latched key_pressed pulses.
align 16
pump_events:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            if t0:32 == LINUX_WIN_WAYLAND then
                win += LinuxWindow.storage
                goto wayland.poll
            end
        end
        rv = 0
        ret
    end

// next_event(arg0=LinuxWindow*, arg1=wl.InputEvent*) -> ret0=1 popped / 0 empty
align 16
next_event:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            win += LinuxWindow.storage
            match t0
            when LINUX_WIN_WAYLAND goto wayland.next_event
            when LINUX_WIN_X11 goto x11c.next_event
            end
        end
        rv = 0
        ret
    end

// state(arg0=LinuxWindow*) -> ret0=wl.WIN_STATE_* bitmask
align 16
state:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            match t0
            when LINUX_WIN_WAYLAND then
                t0 = win
                t0 += LinuxWindow.storage + wayland.WlWindow.win_state
                rv = mem32[t0]
                ret
            when LINUX_WIN_X11 then
                t0 = win
                t0 += LinuxWindow.storage + x11c.X11Window.win_state
                rv = mem32[t0]
                ret
            end
        end
        rv = 0
        ret
    end

// has_blur(arg0=LinuxWindow*) -> ret0=1 if blur supported, else 0
align 16
has_blur:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            match t0
            when LINUX_WIN_WAYLAND then
                t0 = win
                t0 += LinuxWindow.storage + wayland.WlWindow.blur_mgr_id
                t0 = mem32[t0]
                rv = 0
                if t0:32 ~= 0 then
                    rv = 1
                end
                ret
            when LINUX_WIN_X11 then
                t0 = win
                t0 += LinuxWindow.storage + x11c.X11Window.atom_kde_blur
                t0 = mem32[t0]
                rv = 0
                if t0:32 ~= 0 then
                    rv = 1
                end
                ret
            end
        end
        rv = 0
        ret
    end

// op(arg0=LinuxWindow*, arg1=op, arg2=arg0, arg3=arg1) -> ret0=0 ok / -err
align 16
op:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            win += LinuxWindow.storage
            match t0
            when LINUX_WIN_WAYLAND goto wayland.op
            when LINUX_WIN_X11 goto x11c.op
            end
        end
        rv = -sys.EINVAL
        ret
    end

// take_keymap_fd(arg0=LinuxWindow*, arg1=u32* out_size) -> ret0=fd or -1
// Delegates to wayland.take_keymap_fd on Wayland; returns -1 on X11.
align 16
take_keymap_fd:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            if t0:32 == LINUX_WIN_WAYLAND then
                win += LinuxWindow.storage
                goto wayland.take_keymap_fd
            end
        end
        rv = -1
        ret
    end

// present_xrgb32(arg0=LinuxWindow*, arg1=u32* xrgb_pixels) -> ret0=0 ok / -err
align 16
present_xrgb32:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            win += LinuxWindow.storage
            match t0
            when LINUX_WIN_WAYLAND goto wayland.present_xrgb32
            when LINUX_WIN_X11 goto x11c.present_xrgb32
            end
        end
        rv = -sys.EINVAL
        ret
    end

// present_argb32(arg0=LinuxWindow*, arg1=u32* argb_pixels) -> ret0=0 ok / -err
align 16
present_argb32:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            win += LinuxWindow.storage
            match t0
            when LINUX_WIN_WAYLAND goto wayland.present_argb32
            when LINUX_WIN_X11 goto x11c.present_argb32
            end
        end
        rv = -sys.EINVAL
        ret
    end

// present_rgba32(arg0=LinuxWindow*, arg1=u32* rgba_pixels) -> ret0=0 ok / -err
align 16
present_rgba32:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            win += LinuxWindow.storage
            match t0
            when LINUX_WIN_WAYLAND goto wayland.present_rgba32
            when LINUX_WIN_X11 goto x11c.present_rgba32
            end
        end
        rv = -sys.EINVAL
        ret
    end

// resize(arg0=LinuxWindow*, arg1=new_w, arg2=new_h) -> ret0=0 ok / -err
align 16
resize:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        let win @ abi.s0, nw @ abi.s1, nh @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            nw:32 = a1:32
            nh:32 = a2:32
            t0 = mem32[win + LinuxWindow.backend]
            a0 = win
            a0 += LinuxWindow.storage
            match t0
            when LINUX_WIN_WAYLAND then
                invoke wayland.resize
            when LINUX_WIN_X11 then
                invoke x11c.resize
            else
                rv = -sys.EINVAL
                goto .done
            end
            if rv == 0 then
                mem32[win + LinuxWindow.width] = nw:32
                mem32[win + LinuxWindow.height] = nh:32
            end
        .done:
        end
        ret
    end

// start_move(arg0=LinuxWindow*) -> ret0=0 ok / -err
align 16
start_move:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win == 0 then
            rv = -sys.EINVAL
            ret
        end
        t0 = mem32[win + LinuxWindow.backend]
        if t0:32 == LINUX_WIN_WAYLAND then
            win += LinuxWindow.storage
            goto wayland.start_move
        end
        rv = 0
        ret
    end

// backbuf_ptr(arg0=LinuxWindow*) -> ret0=u32* active SHM backbuffer (Wayland) or 0 (X11)
align 16
backbuf_ptr:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            if t0:32 == LINUX_WIN_WAYLAND then
                win += LinuxWindow.storage
                goto wayland.backbuf_ptr
            end
        end
        rv = 0
        ret
    end

// commit_backbuf(arg0=LinuxWindow*) -> ret0=0 ok / -err (Wayland direct backbuffer commit)
align 16
commit_backbuf:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            if t0:32 == LINUX_WIN_WAYLAND then
                win += LinuxWindow.storage
                goto wayland.commit_backbuf
            end
        end
        rv = -sys.EINVAL
        ret
    end

// has_dmabuf(arg0=LinuxWindow*) -> ret0=1 if zero-copy Wayland DMA-BUF supported, else 0
align 16
has_dmabuf:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            if t0:32 == LINUX_WIN_WAYLAND then
                win += LinuxWindow.storage
                goto wayland.has_dmabuf
            end
        end
        rv = 0
        ret
    end

// create_dmabuf_buffer(arg0=LinuxWindow*, arg1=dmabuf_fd, arg2=w, arg3=h, arg4=stride, arg5=fourcc) -> ret0=wl_buf_id / 0
align 16
create_dmabuf_buffer:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            if t0:32 == LINUX_WIN_WAYLAND then
                win += LinuxWindow.storage
                goto wayland.create_dmabuf_buffer
            end
        end
        rv = 0
        ret
    end

// destroy_buffer(arg0=LinuxWindow*, arg1=wl_buf_id) -> ret0=0 / -err
align 16
destroy_buffer:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            if t0:32 == LINUX_WIN_WAYLAND then
                win += LinuxWindow.storage
                goto wayland.destroy_buffer
            end
        end
        rv = 0
        ret
    end

// present_buffer(arg0=LinuxWindow*, arg1=wl_buf_id) -> ret0=0 / -err
align 16
present_buffer:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            if t0:32 == LINUX_WIN_WAYLAND then
                win += LinuxWindow.storage
                goto wayland.present_buffer
            end
        end
        rv = -sys.EINVAL
        ret
    end

// track_buffer(arg0=LinuxWindow*, arg1=slot(0..3), arg2=wl_buf_id)
align 16
track_buffer:
    do
        let win @ abi.arg0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            if t0:32 == LINUX_WIN_WAYLAND then
                win += LinuxWindow.storage
                goto wayland.track_buffer
            end
        end
        ret
    end

// buffer_busy(arg0=LinuxWindow*, arg1=slot(0..3)) -> ret0=1 if compositor owns buffer, else 0
align 16
buffer_busy:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            if t0:32 == LINUX_WIN_WAYLAND then
                win += LinuxWindow.storage
                goto wayland.buffer_busy
            end
        end
        rv = 0
        ret
    end

// close(arg0=LinuxWindow*) -> ret0=0
align 16
close:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        if win ~= 0 then
            t0 = mem32[win + LinuxWindow.backend]
            t1 = 0
            mem32[win + LinuxWindow.backend] = t1:32
            win += LinuxWindow.storage
            match t0
            when LINUX_WIN_WAYLAND goto wayland.close
            when LINUX_WIN_X11 goto x11c.close
            end
        end
        rv = 0
        ret
    end

// handle_chrome(arg0=LinuxWindow*, arg1=wl.LinuxInput*, arg2=chrome_h) -> ret0
// Consistent stdlib window chrome & close-button handler across Wayland & X11:
//   returns 1 -> close requested (compositor close, Esc, OR top-right [X] button clicked!)
//   returns 2 -> titlebar drag started (start_move triggered; click pulse consumed)
//   returns 0 -> event belongs to app viewport
align 16
handle_chrome:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, inp @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            if a0 == 0 then
                rv = 0
                goto .done
            end
            if a1 == 0 then
                rv = 0
                goto .done
            end
            win = a0
            inp = a1

            // 1. Compositor close (xdg_toplevel.close / WM_DELETE_WINDOW) or Esc already latched
            t0 = mem32[inp + wl.LinuxInput.quit_req]
            if t0:32 ~= 0 then
                rv = 1
                goto .done
            end

            // 2. Check left-button click pulse (bit 8 = 0x100) in chrome region [0 .. chrome_h)
            if a2:32 == 0 then
                rv = 0
                goto .done
            end
            t0 = mem32[inp + wl.LinuxInput.mouse_buttons]
            t0:32 &= 0x100
            if t0:32 == 0 then
                rv = 0
                goto .done
            end
            t0 = mem32[inp + wl.LinuxInput.mouse_y]
            if t0:32 <s 0 then
                rv = 0
                goto .done
            end
            if t0:32 >=u a2:32 then
                rv = 0
                goto .done
            end

            // Inside titlebar chrome: consume the left-click pulse so viewport doesn't start dragging
            t1 = mem32[inp + wl.LinuxInput.mouse_buttons]
            t1:32 &= 0xfffffeff
            mem32[inp + wl.LinuxInput.mouse_buttons] = t1:32

            // Top-right close button [X] hit-test: y < 32 and x >= win.width - 36
            if t0:32 <u 32 then
                t0 = mem32[inp + wl.LinuxInput.mouse_x]
                t1 = mem32[win + LinuxWindow.width]
                t1:32 -= 36
                if t0:32 >=s t1:32 then
                    t0 = 1
                    mem32[inp + wl.LinuxInput.quit_req] = t0:32
                    rv = 1
                    goto .done
                end
            end

            a0 = win
            invoke start_move
            rv = 2
        .done:
        end
        ret
    end

// check_resize(arg0=LinuxWindow*, arg1=wl.LinuxInput*, arg2=max_w, arg3=max_h) -> ret0
// Consistent stdlib dynamic resize helper:
//   returns 1   -> window resized (resize called, win.width/height updated!)
//   returns 0   -> no resize pending (or clamped dimensions unchanged)
//   returns < 0 -> resize error
align 16
check_resize:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, align 16
            if a0 == 0 then
                rv = 0
                goto .done
            end
            if a1 == 0 then
                rv = 0
                goto .done
            end
            t0 = mem32[a1 + wl.LinuxInput.resized]
            if t0:32 == 0 then
                rv = 0
                goto .done
            end
            t0 = 0
            mem32[a1 + wl.LinuxInput.resized] = t0:32

            t0 = mem32[a1 + wl.LinuxInput.client_w]
            t1 = mem32[a1 + wl.LinuxInput.client_h]
            if t0:32 <u 128 then
                t0 = 128
            end
            if t0:32 >u a2:32 then
                t0:32 = a2:32
            end
            if t1:32 <u 128 then
                t1 = 128
            end
            if t1:32 >u a3:32 then
                t1:32 = a3:32
            end

            a2 = mem32[a0 + LinuxWindow.width]
            a3 = mem32[a0 + LinuxWindow.height]
            if t0:32 == a2:32 then
                if t1:32 == a3:32 then
                    rv = 0
                    goto .done
                end
            end

            a1:32 = t0:32
            a2:32 = t1:32
            invoke resize
            if rv == 0 then
                rv = 1
            end
        .done:
        end
        ret
    end

end
