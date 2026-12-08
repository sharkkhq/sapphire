// std/os/x11.asm — Layer 2: Zero-Dependency Native X11 Wire-Protocol Client (x86-64 & AArch64)
// Dependencies: Layer 0 (abi/linux, abi/wayland, abi/x11), Layer 1 (mem), Layer 2 (os/linux text+ipc).
// Emits 0 bytes on import. Portable `do ... end` (`sysv_x64`, `aapcs64`).
// ZERO libX11, ZERO libxcb, ZERO libc, ZERO hidden globals (caller owns X11Window & LinuxInput).
// Speaks raw AF_UNIX X11 binary wire protocol (/tmp/.X11-unix/X<N> + streaming MIT-MAGIC-COOKIE-1 .Xauthority),
// 32-bit TrueColor ARGB visual discovery + CreateColormap, CreateWindow, CreateGC, WM_NAME/WM_CLASS/WM_DELETE_WINDOW,
// EWMH/Motif/KDE desktop ops (CSD, blur, move/resize/minimize/maximize/fullscreen), GetKeyboardMapping,
// tiled PutImage ZPixmap (XRGB32/ARGB32/RGBA32 at any width), and ordered 64-entry InputEvent FIFO.
// All routines are contract-verified by kyogre check/advise --contracts on both sysv_x64 and aapcs64.

import "../abi/linux.asm" as sys
import "../abi/wayland.asm" as wl
import "../abi/x11.asm" as x11p
import "../mem.asm" as mem
import "linux.asm" as linux

if_arch x86
    bits 64
end

X11_STRIP_BUF_BYTES  = 14688     // 14688 B (3672 pixels) strip/tile buffer for PutImage
X11_STRIP_BUF_PIXELS = 3672      // X11_STRIP_BUF_BYTES >> 2

// Caller-owned X11 window state (16480 bytes: 256B header + 1536B InputEvent FIFO + 14688B PutImage buffer)
struct X11Window
    fd:                      i32            // +0   X11 AF_UNIX socket fd (-1 if closed)
    root_depth:              u32            // +4   root screen depth (24 or 32)
    root_win:                u32            // +8   root window XID
    root_visual:             u32            // +12  root visual ID
    wid:                     u32            // +16  our window XID
    gc:                      u32            // +20  our GC XID
    wm_proto:                u32            // +24  WM_PROTOCOLS atom
    wm_delete:               u32            // +28  WM_DELETE_WINDOW atom
    input_ptr:               u64            // +32  pointer to caller-owned wl.LinuxInput (nullable)
    width:                   u32            // +40
    height:                  u32            // +44
    seq:                     u32            // +48  request sequence counter
    rx_len:                  u32            // +52  buffered unread event bytes (0..31)
    app_id_ptr:              u64            // +56  optional cstr WM_CLASS (set via set_app_id before open; default "kyogre")
    rx_ev:                   u8[32]         // +64..95 partial 32B event accumulator
    cfg_flags:               u32            // +96  wl.WIN_CFG_* flags (preserved across open)
    win_state:               u32            // +100 live wl.WIN_STATE_* bitmask
    depth:                   u32            // +104 active window depth (32 if ALPHA else root_depth)
    visual:                  u32            // +108 active window visual ID
    colormap:                u32            // +112 created Colormap XID (0 if root visual)
    last_root_x:             i32            // +116 latest root_x from ButtonPress/MotionNotify
    last_root_y:             i32            // +120 latest root_y from ButtonPress/MotionNotify
    last_btn:                u32            // +124 latest X11 button (1..3, default 1)
    atom_net_wm_moveresize:  u32            // +128 _NET_WM_MOVERESIZE
    atom_net_wm_state:       u32            // +132 _NET_WM_STATE
    atom_net_wm_state_max_v: u32            // +136 _NET_WM_STATE_MAXIMIZED_VERT
    atom_net_wm_state_max_h: u32            // +140 _NET_WM_STATE_MAXIMIZED_HORZ
    atom_net_wm_state_fs:    u32            // +144 _NET_WM_STATE_FULLSCREEN
    atom_wm_change_state:    u32            // +148 WM_CHANGE_STATE
    atom_motif_wm_hints:     u32            // +152 _MOTIF_WM_HINTS
    atom_kde_blur:           u32            // +156 _KDE_NET_WM_BLUR_BEHIND_REGION
    ev_head:                 u32            // +160 FIFO read index (0..63)
    ev_tail:                 u32            // +164 FIFO write index (0..63)
    ev_count:                u32            // +168 FIFO entry count (0..64)
    last_mods:               u32            // +172 latest X11 modifier mask
    _pad_hdr:                u8[80]         // +176..255 reserved header padding
    ev_fifo:                 u8[1536]       // +256..1791 64-entry wl.InputEvent FIFO (64 * 24B)
    strip_buf:               u8[X11_STRIP_BUF_BYTES] // +1792..16479
end
assert X11Window.SIZE == 16480
assert X11Window.ev_fifo == 256
assert X11Window.strip_buf == 1792

// ============================================================================
// Unified Contracts (`sysv_x64`, `aapcs64`)
// ============================================================================

contract env_lookup
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract set_app_id
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract set_config
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract fd
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract state
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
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

contract next_event
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _x11_push_ev
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _x11_dispatch_ev
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 32
    stack_net 0
end

contract read_exact
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 48
    stack_net 0
end

contract intern_atom
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end

contract load_xauth
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 2432
    stack_net 0
end

contract _x11_handshake
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 640
    stack_net 0
end

contract open_fd
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 768
    stack_net 0
end

contract open
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 2688
    stack_net 0
end

contract poll
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end

contract pump
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end

contract op
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 224
    stack_net 0
end

contract present_xrgb32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end

contract present_argb32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end

contract present_rgba32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end

contract resize
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract close
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 32
    stack_net 0
end

contract get_keyboard_mapping
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 480
    stack_net 0
end

// ============================================================================
// Portable Implementation (`sysv_x64`, `aapcs64`)
// ============================================================================

region text, align=16

// env_lookup(arg0=char** envp, arg1=key_with_eq_cstr) -> ret0=val_cstr or 0
align 16
env_lookup:
    do
        let envp @ abi.arg0, key @ abi.arg1, p @ abi.arg2, q @ abi.arg3, ent @ abi.arg4
        let rv @ abi.ret0, c0 @ abi.t0, c1 @ abi.t1
        if envp == 0 then
            rv = 0
            ret
        end
        if key == 0 then
            rv = 0
            ret
        end
        ent = mem64[envp]
        while ent ~= 0 do
            q = key
            p = ent
            c0 = mem8[q]
            while c0:32 ~= 0 do
                c1 = mem8[p]
                if c0:32 ~= c1:32 then
                    break
                end
                q += 1
                p += 1
                c0 = mem8[q]
            end
            if c0:32 == 0 then
                rv = p
                ret
            end
            envp += 8
            ent = mem64[envp]
        end
        rv = 0
        ret
    end

// set_app_id(arg0=X11Window*, arg1=app_id_cstr)
align 16
set_app_id:
    do
        let win @ abi.arg0, app_id @ abi.arg1
        if win ~= 0 then
            mem64[win + X11Window.app_id_ptr] = app_id
        end
        ret
    end

// set_config(arg0=X11Window*, arg1=cfg_flags)
align 16
set_config:
    do
        let win @ abi.arg0, cfg @ abi.arg1
        if win ~= 0 then
            mem32[win + X11Window.cfg_flags] = cfg:32
        end
        ret
    end

// fd(arg0=X11Window*) -> ret0=fd or -1
align 16
fd:
    do
        let win @ abi.arg0, rv @ abi.ret0
        if win == 0 then
            rv = -1
            ret
        end
        rv = mem32[win + X11Window.fd]
        ret
    end

// state(arg0=X11Window*) -> ret0=wl.WIN_STATE_* bitmask
align 16
state:
    do
        let win @ abi.arg0, rv @ abi.ret0
        if win == 0 then
            rv = 0
            ret
        end
        rv = mem32[win + X11Window.win_state]
        ret
    end

// has_blur(arg0=X11Window*) -> ret0=1 if _KDE_NET_WM_BLUR_BEHIND_REGION atom interned, else 0
align 16
has_blur:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win ~= 0 then
            t0 = mem32[win + X11Window.atom_kde_blur]
            if t0:32 ~= 0 then
                rv = 1
                ret
            end
        end
        rv = 0
        ret
    end

// next_event(arg0=X11Window*, arg1=wl.InputEvent*) -> ret0=1 popped / 0 empty
align 16
next_event:
    do
        let win @ abi.arg0, out_ev @ abi.arg1, cnt @ abi.arg2, head @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        if win == 0 then
            rv = 0
            ret
        end
        if out_ev == 0 then
            rv = 0
            ret
        end
        cnt = mem32[win + X11Window.ev_count]
        if cnt:32 == 0 then
            rv = 0
            ret
        end
        head = mem32[win + X11Window.ev_head]
        t0 = head
        t0 <<= 1
        t0 += head
        t0 <<= 3                    // ev_head * 24
        t0 += win
        t0 += X11Window.ev_fifo
        t1 = mem64[t0 + 0]
        mem64[out_ev + 0] = t1
        t1 = mem64[t0 + 8]
        mem64[out_ev + 8] = t1
        t1 = mem64[t0 + 16]
        mem64[out_ev + 16] = t1
        head:32 += 1
        head:32 &= wl.WIN_EV_FIFO_MASK
        mem32[win + X11Window.ev_head] = head:32
        cnt:32 -= 1
        mem32[win + X11Window.ev_count] = cnt:32
        rv = 1
        ret
    end

// _x11_push_ev(arg0=X11Window*, arg1=type, arg2=code, arg3=val, arg4=aux, arg5=(time<<32)|mods)
align 16
_x11_push_ev:
    do
        let win @ abi.arg0, ev_type @ abi.arg1, ev_code @ abi.arg2, ev_val @ abi.arg3, ev_aux @ abi.arg4, ev_tm @ abi.arg5
        let cnt @ abi.t0, t1 @ abi.t1, rv @ abi.ret0
        cnt = mem32[win + X11Window.ev_count]
        if cnt:32 >=u wl.WIN_EV_FIFO_CAP then
            // Ring full: drop oldest
            t1 = mem32[win + X11Window.ev_head]
            t1:32 += 1
            t1:32 &= wl.WIN_EV_FIFO_MASK
            mem32[win + X11Window.ev_head] = t1:32
            cnt = wl.WIN_EV_FIFO_CAP - 1
        end
        t1 = mem32[win + X11Window.ev_tail]
        // Compute slot ptr = win + X11Window.ev_fifo + tail * 24
        // Careful: avoid clobbering win (x0) on aapcs64! Save tail in ev_tail+1 after writing.
        // Use t1 as slot_ptr and reload tail, or save cnt in stack? No, write tail first!
        cnt:32 += 1
        mem32[win + X11Window.ev_count] = cnt:32
        cnt:32 = t1:32
        cnt:32 += 1
        cnt:32 &= wl.WIN_EV_FIFO_MASK
        mem32[win + X11Window.ev_tail] = cnt:32

        cnt = t1
        cnt <<= 1
        cnt += t1
        cnt <<= 3                   // tail * 24
        cnt += win
        cnt += X11Window.ev_fifo
        mem32[cnt + 0] = ev_type:32
        mem32[cnt + 4] = ev_code:32
        mem32[cnt + 8] = ev_val:32
        mem32[cnt + 12] = ev_aux:32
        mem64[cnt + 16] = ev_tm
        ret
    end

// _x11_dispatch_ev(arg0=X11Window*, arg1=u8* ev32)
// Updates LinuxInput (if non-NULL), win_state, last_root_x/y/btn, and pushes InputEvent into FIFO.
align 16
_x11_dispatch_ev:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, ev @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            win = a0
            ev = a1
            t0 = mem8[ev + 0]
            t0:32 &= 0x7f
            match t0
            when x11p.X11_EVENT_KEY_PRESS then
                a2 = mem8[ev + 1]
                a2:32 -= x11p.X11_EVDEV_KEYCODE_OFFSET
                a2:32 &= 0xff
                t0 = mem16[ev + 28]         // state (mods)
                mem32[win + X11Window.last_mods] = t0:32
                t1 = mem64[win + X11Window.input_ptr]
                if t1 ~= 0 then
                    a3 = t1
                    a3 += wl.LinuxInput.key_down
                    a4 = mem8[a3 + a2]
                    a4:32 |= 3
                    mem8[a3 + a2] = a4:32
                    if a2:32 == wl.LINUX_KEY_ESC then
                        a4 = mem32[win + X11Window.cfg_flags]
                        a4:32 &= wl.WIN_CFG_NO_ESC_QUIT
                        if a4:32 == 0 then
                            a4 = 1
                            mem32[t1 + wl.LinuxInput.quit_req] = a4:32
                        end
                    end
                end
                a5 = mem32[ev + 4]          // time
                a5 <<= 32
                a5 |= t0                    // (time<<32)|mods
                a0 = win
                a1 = wl.WIN_EV_KEY
                a3 = 1                      // press
                a4 = 0
                invoke _x11_push_ev

            when x11p.X11_EVENT_KEY_RELEASE then
                a2 = mem8[ev + 1]
                a2:32 -= x11p.X11_EVDEV_KEYCODE_OFFSET
                a2:32 &= 0xff
                t0 = mem16[ev + 28]
                mem32[win + X11Window.last_mods] = t0:32
                t1 = mem64[win + X11Window.input_ptr]
                if t1 ~= 0 then
                    a3 = t1
                    a3 += wl.LinuxInput.key_down
                    a4 = mem8[a3 + a2]
                    a4:32 &= 2
                    mem8[a3 + a2] = a4:32
                end
                a5 = mem32[ev + 4]
                a5 <<= 32
                a5 |= t0
                a0 = win
                a1 = wl.WIN_EV_KEY
                a3 = 0                      // release
                a4 = 0
                invoke _x11_push_ev

            when x11p.X11_EVENT_BUTTON_PRESS then
                a3 = mem8[ev + 1]           // X11 button 1..7
                t0 = mem16[ev + 28]         // mods
                a5 = mem32[ev + 4]          // time
                a5 <<= 32
                a5 |= t0
                // Wheel buttons 4/5/6/7 -> WIN_EV_SCROLL on press ONLY
                match a3
                when 4 then
                    a0 = win
                    a1 = wl.WIN_EV_SCROLL
                    a2 = 0
                    a3 = -256
                    a4 = 0
                    invoke _x11_push_ev
                when 5 then
                    a0 = win
                    a1 = wl.WIN_EV_SCROLL
                    a2 = 0
                    a3 = 256
                    a4 = 0
                    invoke _x11_push_ev
                when 6 then
                    a0 = win
                    a1 = wl.WIN_EV_SCROLL
                    a2 = wl.WL_POINTER_AXIS_HORIZONTAL
                    a3 = -256
                    a4 = 0
                    invoke _x11_push_ev
                when 7 then
                    a0 = win
                    a1 = wl.WIN_EV_SCROLL
                    a2 = wl.WL_POINTER_AXIS_HORIZONTAL
                    a3 = 256
                    a4 = 0
                    invoke _x11_push_ev
                else
                    // Save root_x, root_y, button for _NET_WM_MOVERESIZE
                    t0 = mem16[ev + 20]
                    t0:32 <<= 16
                    t0:32 >>>= 16
                    mem32[win + X11Window.last_root_x] = t0:32
                    t0 = mem16[ev + 22]
                    t0:32 <<= 16
                    t0:32 >>>= 16
                    mem32[win + X11Window.last_root_y] = t0:32
                    mem32[win + X11Window.last_btn] = a3:32
                    // Map X11 button 1->1, 2->4, 3->2, else raw
                    t1 = 1
                    match a3
                    when 1 then
                        a2 = 1
                    when 2 then
                        a2 = 4
                    when 3 then
                        a2 = 2
                    else
                        a2:32 = a3:32
                        t1 = 0
                    end
                    if t1:32 ~= 0 then
                        t0 = mem64[win + X11Window.input_ptr]
                        if t0 ~= 0 then
                            t1 = mem32[t0 + wl.LinuxInput.mouse_buttons]
                            t1:32 |= a2:32
                            a4:32 = a2:32
                            a4:32 <<= 8
                            t1:32 |= a4:32
                            mem32[t0 + wl.LinuxInput.mouse_buttons] = t1:32
                        end
                    end
                    a0 = win
                    a1 = wl.WIN_EV_BUTTON
                    a3 = 1
                    a4 = 0
                    invoke _x11_push_ev
                end

            when x11p.X11_EVENT_BUTTON_RELEASE then
                a3 = mem8[ev + 1]
                // Ignore wheel button releases (4..7)
                t0:32 = a3:32
                t0:32 -= 4
                if t0:32 >=u 4 then
                    t0 = mem16[ev + 28]
                    a5 = mem32[ev + 4]
                    a5 <<= 32
                    a5 |= t0
                    t1 = 1
                    match a3
                    when 1 then
                        a2 = 1
                    when 2 then
                        a2 = 4
                    when 3 then
                        a2 = 2
                    else
                        a2:32 = a3:32
                        t1 = 0
                    end
                    if t1:32 ~= 0 then
                        t0 = mem64[win + X11Window.input_ptr]
                        if t0 ~= 0 then
                            t1 = mem32[t0 + wl.LinuxInput.mouse_buttons]
                            movi @a4, 0xffffffff
                            a4:32 ^= a2:32
                            t1:32 &= a4:32
                            mem32[t0 + wl.LinuxInput.mouse_buttons] = t1:32
                        end
                    end
                    a0 = win
                    a1 = wl.WIN_EV_BUTTON
                    a3 = 0
                    a4 = 0
                    invoke _x11_push_ev
                end

            when x11p.X11_EVENT_MOTION_NOTIFY then
                t0 = mem16[ev + 20]
                t0:32 <<= 16
                t0:32 >>>= 16
                mem32[win + X11Window.last_root_x] = t0:32
                t0 = mem16[ev + 22]
                t0:32 <<= 16
                t0:32 >>>= 16
                mem32[win + X11Window.last_root_y] = t0:32
                a3 = mem16[ev + 24]         // event_x
                a3:32 <<= 16
                a3:32 >>>= 16
                a4 = mem16[ev + 26]         // event_y
                a4:32 <<= 16
                a4:32 >>>= 16
                t0 = mem64[win + X11Window.input_ptr]
                if t0 ~= 0 then
                    mem32[t0 + wl.LinuxInput.mouse_x] = a3:32
                    mem32[t0 + wl.LinuxInput.mouse_y] = a4:32
                end
                t0 = mem16[ev + 28]
                a5 = mem32[ev + 4]
                a5 <<= 32
                a5 |= t0
                a0 = win
                a1 = wl.WIN_EV_MOTION
                a2 = 0
                invoke _x11_push_ev

            when x11p.X11_EVENT_ENTER_NOTIFY then
                a3 = mem16[ev + 24]
                a3:32 <<= 16
                a3:32 >>>= 16
                a4 = mem16[ev + 26]
                a4:32 <<= 16
                a4:32 >>>= 16
                t0 = mem16[ev + 28]
                a5 = mem32[ev + 4]
                a5 <<= 32
                a5 |= t0
                a0 = win
                a1 = wl.WIN_EV_ENTER
                a2 = 0
                invoke _x11_push_ev

            when x11p.X11_EVENT_LEAVE_NOTIFY then
                t0 = mem16[ev + 28]
                a5 = mem32[ev + 4]
                a5 <<= 32
                a5 |= t0
                a0 = win
                a1 = wl.WIN_EV_LEAVE
                a2 = 0
                a3 = 0
                a4 = 0
                invoke _x11_push_ev

            when x11p.X11_EVENT_FOCUS_IN then
                t0 = mem32[win + X11Window.win_state]
                movi @t1, wl.WIN_STATE_FOCUSED | wl.WIN_STATE_ACTIVATED
                t0:32 |= t1:32
                mem32[win + X11Window.win_state] = t0:32
                a0 = win
                a1 = wl.WIN_EV_FOCUS
                a2 = 0
                a3 = 1
                a4 = 0
                a5 = 0
                invoke _x11_push_ev

            when x11p.X11_EVENT_FOCUS_OUT then
                t0 = mem32[win + X11Window.win_state]
                movi @t1, 0xffffffff ^ (wl.WIN_STATE_FOCUSED | wl.WIN_STATE_ACTIVATED)
                t0:32 &= t1:32
                mem32[win + X11Window.win_state] = t0:32
                a0 = win
                a1 = wl.WIN_EV_FOCUS
                a2 = 0
                a3 = 0
                a4 = 0
                a5 = 0
                invoke _x11_push_ev

            when x11p.X11_EVENT_EXPOSE then
                a3 = mem16[ev + 12]
                a4 = mem16[ev + 14]
                a0 = win
                a1 = wl.WIN_EV_EXPOSE
                a2 = 0
                a5 = 0
                invoke _x11_push_ev

            when x11p.X11_EVENT_CONFIGURE then
                a3 = mem16[ev + 20]
                a4 = mem16[ev + 22]
                if a3:32 ~= 0 then
                    if a4:32 ~= 0 then
                        t0 = mem64[win + X11Window.input_ptr]
                        if t0 ~= 0 then
                            mem32[t0 + wl.LinuxInput.client_w] = a3:32
                            mem32[t0 + wl.LinuxInput.client_h] = a4:32
                            t1 = 1
                            mem32[t0 + wl.LinuxInput.resized] = t1:32
                        end
                        a0 = win
                        a1 = wl.WIN_EV_CONFIGURE
                        a2 = mem32[win + X11Window.win_state]
                        a5 = 0
                        invoke _x11_push_ev
                    end
                end

            when x11p.X11_EVENT_CLIENT_MESSAGE then
                t0 = mem32[win + X11Window.wm_delete]
                if t0:32 ~= 0 then
                    t1 = mem32[ev + 12]
                    if t1:32 == t0:32 then
                        t0 = mem64[win + X11Window.input_ptr]
                        if t0 ~= 0 then
                            t1 = 1
                            mem32[t0 + wl.LinuxInput.quit_req] = t1:32
                        end
                        a0 = win
                        a1 = wl.WIN_EV_CLOSE
                        a2 = 0
                        a3 = 0
                        a4 = 0
                        a5 = 0
                        invoke _x11_push_ev
                    end
                end

            when x11p.X11_EVENT_MAPPING_NOTIFY then
                a2 = mem8[ev + 4]           // request
                a3 = mem8[ev + 5]           // first_keycode
                a4 = mem8[ev + 6]           // count
                a0 = win
                a1 = wl.WIN_EV_KEYMAP
                a5 = 0
                invoke _x11_push_ev
            end
        end
        ret
    end

// read_exact(arg0=fd, arg1=buf, arg2=len) -> ret0=0 ok / -err
align 16
read_exact:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        let fd_s @ abi.s0, buf @ abi.s1, rem @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            fd_s:32 = a0:32
            buf = a1
            rem = a2
            while rem ~= 0 do
                a0:32 = fd_s:32
                a1 = buf
                a2 = rem
                invoke linux.read
                if rv >s 0 then
                    buf += rv
                    rem -= rv
                else
                    if rv == 0 then
                        rv = -sys.EPIPE
                        goto .done
                    end
                    t0 = -sys.EINTR
                    if rv ~= t0 then
                        goto .done
                    end
                end
            end
            rv = 0
        .done:
        end
        ret
    end

// intern_atom(arg0=fd, arg1=name_cstr, arg2=name_len) -> ret0=atom_id (0 on error)
align 16
intern_atom:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let fd_s @ abi.s0, nlen @ abi.s1, pad @ abi.s2, req_b @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(tx: u8[80], rx: u8[32]), align 16
            fd_s:32 = a0:32
            nlen:32 = a2:32
            if nlen:32 >u 64 then
                rv = 0
                goto .done
            end

            pad:32 = nlen:32
            pad:32 += 3
            pad:32 &= -4
            req_b:32 = pad:32
            req_b:32 += 8
            t0:32 = req_b:32
            t0:32 >>= 2

            t1 = x11p.X11_REQ_INTERN_ATOM
            mem8[stack + frame.tx + 0] = t1:32
            t1 = 0
            mem8[stack + frame.tx + 1] = t1:32
            mem16[stack + frame.tx + 2] = t0:32
            mem16[stack + frame.tx + 4] = nlen:32
            mem16[stack + frame.tx + 6] = t1:32

            addr_stack @t0, frame.tx
            t0 += 8
            a0 = 0
            while a0:32 <u nlen:32 do
                t1 = mem8[a1 + a0]
                mem8[t0 + a0] = t1:32
                a0:32 += 1
            end
            t1 = 0
            while a0:32 <u pad:32 do
                mem8[t0 + a0] = t1:32
                a0:32 += 1
            end

            a0:32 = fd_s:32
            addr_stack @a1, frame.tx
            a2:32 = req_b:32
            invoke linux.write_all
            if rv <s 0 then
                rv = 0
                goto .done
            end

            while fd_s == fd_s do
                a0:32 = fd_s:32
                addr_stack @a1, frame.rx
                a2 = 32
                invoke read_exact
                if rv ~= 0 then
                    rv = 0
                    goto .done
                end
                t0 = mem8[stack + frame.rx + 0]
                match t0
                when 1 then
                    rv = mem32[stack + frame.rx + 8]
                    goto .done
                when 0 then
                    rv = 0
                    goto .done
                end
            end
        .done:
        end
        ret
    end

// load_xauth(arg0=envp, arg1=disp_num_cstr, arg2=disp_num_len, arg3=out_cookie16) -> ret0=16 if found / 0 if none
// Streams through arbitrary-size .Xauthority files (> 4 KiB!) via a 4 KiB sliding window.
align 16
load_xauth:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let pos @ abi.s0, avail @ abi.s1, out_c @ abi.s2, buf @ abi.s3, skip_rem @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(disp_ptr: u64, disp_len: u32, fd: i32, num_ok: u32, name_ok: u32, need: u32, skip: u32, stage: u32, _p0: u32, path: u8[256], buf: u8[2048]), align 16
            pos = a0                // temporarily hold envp
            mem64[stack + frame.disp_ptr] = a1
            mem32[stack + frame.disp_len] = a2:32
            out_c = a3              // out_cookie16
            t0 = -1
            mem32[stack + frame.fd] = t0:32

            // Try $XAUTHORITY first, else $HOME/.Xauthority
            a0 = pos
            addr.near @a1, _x11_s_env_xauth
            invoke env_lookup
            if rv ~= 0 then
                a1 = rv
                goto .open_path
            end

            a0 = pos
            addr.near @a1, _x11_s_env_home
            invoke env_lookup
            if rv == 0 then
                rv = 0
                goto .done
            end
            a2 = rv                 // home_cstr
            addr_stack @a1, frame.path
            t0 = 0
            t1 = mem8[a2 + t0]
            while t1:32 ~= 0 do
                if t0:32 >=u 230 then
                    rv = 0
                    goto .done
                end
                mem8[a1 + t0] = t1:32
                t0:32 += 1
                t1 = mem8[a2 + t0]
            end
            addr.near @a2, _x11_s_dot_xauth
            a3 = 0
            repeat
                t1 = mem8[a2 + a3]
                mem8[a1 + t0] = t1:32
                t0:32 += 1
                a3:32 += 1
            until t1:32 == 0

        .open_path:
            a0 = sys.AT_FDCWD
            // a1 already holds path ptr
            movi @a2, sys.O_RDONLY | sys.O_CLOEXEC
            a3 = 0
            invoke linux.openat
            if rv <s 0 then
                rv = 0
                goto .done
            end
            mem32[stack + frame.fd] = rv:32

            // Streaming state: pos = 0, avail = 0 (0 <= pos <= avail <= 4096), buf = &frame.buf[0]
            pos = 0
            avail = 0
            addr_stack @buf, frame.buf

            // State machine stages for streaming each record:
            // stage 0: need 4B (family + alen) -> skip alen -> stage 1
            // stage 1: need 2B (nlen) -> check/skip num -> stage 2
            // stage 2: need 2B (mlen) -> check/skip name -> stage 3
            // stage 3: need 2B (dlen) -> check/skip data -> stage 0
            // stage 4: check num (need = disp_len)
            // stage 5: check name (need = 18)
            // stage 6: copy cookie (need = 16)
        .st0:
            t0 = 0
            mem32[stack + frame.stage] = t0:32
            t0 = 4
            mem32[stack + frame.need] = t0:32
            goto .ensure

        .do_st0:
            t0 = buf
            t0 += pos
            a0 = mem8[t0 + 2]
            a0:32 <<= 8
            t1 = mem8[t0 + 3]
            a0:32 |= t1:32          // alen
            pos:32 += 4
            mem32[stack + frame.skip] = a0:32
            t0 = 1
            mem32[stack + frame.stage] = t0:32
            goto .do_skip

        .st1:
            t0 = 1
            mem32[stack + frame.stage] = t0:32
            t0 = 2
            mem32[stack + frame.need] = t0:32
            goto .ensure

        .do_st1:
            t0 = buf
            t0 += pos
            a0 = mem8[t0 + 0]
            a0:32 <<= 8
            t1 = mem8[t0 + 1]
            a0:32 |= t1:32          // nlen
            pos:32 += 2
            if a0:32 == 0 then
                t0 = 1
                mem32[stack + frame.num_ok] = t0:32
                goto .st2
            end
            t0 = mem32[stack + frame.disp_len]
            if a0:32 == t0:32 then
                if a0:32 <=u 16 then
                    mem32[stack + frame.need] = a0:32
                    t0 = 4
                    mem32[stack + frame.stage] = t0:32
                    goto .ensure
                end
            end
            t0 = 0
            mem32[stack + frame.num_ok] = t0:32
            mem32[stack + frame.skip] = a0:32
            t0 = 2
            mem32[stack + frame.stage] = t0:32
            goto .do_skip

        .do_st4:
            a0 = buf
            a0 += pos
            a1 = mem64[stack + frame.disp_ptr]
            a2 = mem32[stack + frame.need]
            invoke mem.eq
            mem32[stack + frame.num_ok] = rv:32
            t0 = mem32[stack + frame.need]
            pos:32 += t0:32

        .st2:
            t0 = 2
            mem32[stack + frame.stage] = t0:32
            t0 = 2
            mem32[stack + frame.need] = t0:32
            goto .ensure

        .do_st2:
            t0 = buf
            t0 += pos
            a0 = mem8[t0 + 0]
            a0:32 <<= 8
            t1 = mem8[t0 + 1]
            a0:32 |= t1:32          // mlen
            pos:32 += 2
            t0 = mem32[stack + frame.num_ok]
            if t0:32 ~= 0 then
                if a0:32 == 18 then
                    t0 = 18
                    mem32[stack + frame.need] = t0:32
                    t0 = 5
                    mem32[stack + frame.stage] = t0:32
                    goto .ensure
                end
            end
            t0 = 0
            mem32[stack + frame.name_ok] = t0:32
            mem32[stack + frame.skip] = a0:32
            t0 = 3
            mem32[stack + frame.stage] = t0:32
            goto .do_skip

        .do_st5:
            a0 = buf
            a0 += pos
            addr.near @a1, x11_s_mit
            a2 = 18
            invoke mem.eq
            mem32[stack + frame.name_ok] = rv:32
            pos:32 += 18

        .st3:
            t0 = 3
            mem32[stack + frame.stage] = t0:32
            t0 = 2
            mem32[stack + frame.need] = t0:32
            goto .ensure

        .do_st3:
            t0 = buf
            t0 += pos
            a0 = mem8[t0 + 0]
            a0:32 <<= 8
            t1 = mem8[t0 + 1]
            a0:32 |= t1:32          // dlen
            pos:32 += 2
            t0 = mem32[stack + frame.name_ok]
            if t0:32 ~= 0 then
                if a0:32 == 16 then
                    t0 = 16
                    mem32[stack + frame.need] = t0:32
                    t0 = 6
                    mem32[stack + frame.stage] = t0:32
                    goto .ensure
                end
            end
            mem32[stack + frame.skip] = a0:32
            t0 = 0
            mem32[stack + frame.stage] = t0:32
            goto .do_skip

        .do_st6:
            t0 = buf
            t0 += pos
            t1 = mem64[t0 + 0]
            mem64[out_c + 0] = t1
            t1 = mem64[t0 + 8]
            mem64[out_c + 8] = t1
            a0 = mem32[stack + frame.fd]
            invoke linux.close
            rv = 16
            goto .done

        // Ensure [stack + frame.need] bytes are available at buf + pos
        .ensure:
            t0:32 = avail:32
            t0:32 -= pos:32
            t1 = mem32[stack + frame.need]
            if t0:32 >=u t1:32 then
                goto .dispatch_stage
            end
            // Compact remaining bytes to buf[0]
            a0 = 0
            a1 = buf
            a1 += pos
            while a0:32 <u t0:32 do
                t1 = mem8[a1 + a0]
                mem8[buf + a0] = t1:32
                a0:32 += 1
            end
            pos = 0
            avail:32 = t0:32
            t1 = mem32[stack + frame.need]
            while avail:32 <u t1:32 do
                a0 = mem32[stack + frame.fd]
                a1 = buf
                a1 += avail
                a2 = 2048
                a2:32 -= avail:32
                invoke linux.read
                if rv >s 0 then
                    avail:32 += rv:32
                else
                    t0 = -sys.EINTR
                    if rv ~= t0 then
                        goto .close_none
                    end
                end
                t1 = mem32[stack + frame.need]
            end
            goto .dispatch_stage

        // Skip [stack + frame.skip] bytes across buffer boundaries
        .do_skip:
            skip_rem = mem32[stack + frame.skip]
            while skip_rem:32 ~= 0 do
                t0:32 = avail:32
                t0:32 -= pos:32
                if t0:32 == 0 then
                    pos = 0
                    avail = 0
                    while avail:32 == 0 do
                        a0 = mem32[stack + frame.fd]
                        a1 = buf
                        a2 = 2048
                        invoke linux.read
                        if rv >s 0 then
                            avail:32 = rv:32
                        else
                            t0 = -sys.EINTR
                            if rv ~= t0 then
                                goto .close_none
                            end
                        end
                    end
                else
                    if t0:32 >u skip_rem:32 then
                        t0:32 = skip_rem:32
                    end
                    pos:32 += t0:32
                    skip_rem:32 -= t0:32
                end
            end
            t0 = mem32[stack + frame.stage]
            match t0
            when 0 goto .st0
            when 1 goto .st1
            when 2 goto .st2
            end
            goto .st3

        .dispatch_stage:
            t0 = mem32[stack + frame.stage]
            match t0
            when 0 goto .do_st0
            when 1 goto .do_st1
            when 2 goto .do_st2
            when 3 goto .do_st3
            when 4 goto .do_st4
            when 5 goto .do_st5
            end
            goto .do_st6

        .close_none:
            a0 = mem32[stack + frame.fd]
            if a0:32 >=s 0 then
                invoke linux.close
            end
            rv = 0
        .done:
        end
        ret
    end

// _x11_handshake(arg0=X11Window*, arg1=title_cstr, arg2=cookie_ptr, arg3=cookie_len) -> ret0=0 ok / -err
// Runs full X11 setup handshake, 32-bit visual scan, CreateColormap/CreateWindow/CreateGC,
// WM_CLASS/WM_NAME, EWMH/Motif/KDE atoms, CSD/Blur properties, WM_PROTOCOLS, and MapWindow.
align 16
_x11_handshake:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, tx @ abi.s1, setup @ abi.s2, w @ abi.s3, h @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(title: u64, cookie_ptr: u64, cookie_len: u32, setup_end: u32, cmap_xid: u32, tmp_u32: u32, tx: u8[256]), align 16
            win = a0
            mem64[stack + frame.title] = a1
            mem64[stack + frame.cookie_ptr] = a2
            mem32[stack + frame.cookie_len] = a3:32
            w = mem32[win + X11Window.width]
            h = mem32[win + X11Window.height]
            addr_stack @tx, frame.tx
            setup = win
            setup += X11Window.strip_buf

            // 1. Send X11 Connection Setup
            a0 = tx
            a1 = 64
            invoke mem.zero
            t0 = 'l'
            mem8[tx + 0] = t0:32
            t0 = 11
            mem16[tx + 2] = t0:32
            t0 = 0
            mem16[tx + 4] = t0:32
            a2 = 12
            t0 = mem32[stack + frame.cookie_len]
            if t0:32 == 16 then
                a1 = mem64[stack + frame.cookie_ptr]
                if a1 ~= 0 then
                    t0 = 18
                    mem16[tx + 6] = t0:32
                    t0 = 16
                    mem16[tx + 8] = t0:32
                    a0 = tx
                    a0 += 12
                    addr.near @a1, x11_s_mit
                    a2 = 18
                    invoke mem.copy
                    a1 = mem64[stack + frame.cookie_ptr]
                    t0 = mem64[a1 + 0]
                    mem64[tx + 32] = t0
                    t0 = mem64[a1 + 8]
                    mem64[tx + 40] = t0
                    a2 = 48
                end
            end
            a0 = mem32[win + X11Window.fd]
            a1 = tx
            invoke linux.write_all
            if rv <s 0 then
                goto .fail_close
            end

            // 2. Read 8-byte Setup Reply header + payload
            a0 = mem32[win + X11Window.fd]
            a1 = setup
            a2 = 8
            invoke read_exact
            if rv ~= 0 then
                goto .fail_close
            end
            t0 = mem8[setup + 0]
            if t0:32 ~= 1 then
                goto .fail_io
            end
            a2 = mem16[setup + 6]
            a2:32 <<= 2
            movi @t0, 12280
            if a2:32 >u t0:32 then
                goto .fail_io
            end
            t0:32 = a2:32
            t0:32 += 8
            mem32[stack + frame.setup_end] = t0:32
            a0 = mem32[win + X11Window.fd]
            a1 = setup
            a1 += 8
            invoke read_exact
            if rv ~= 0 then
                goto .fail_close
            end

            // 3. Parse resource_id_base (+12), vendor_len (+24), num_formats (+29)
            t0 = mem32[setup + 12]
            t1:32 = t0:32
            t1:32 += 1
            mem32[win + X11Window.wid] = t1:32
            t1:32 = t0:32
            t1:32 += 2
            mem32[win + X11Window.gc] = t1:32
            t1:32 = t0:32
            t1:32 += 3
            mem32[stack + frame.cmap_xid] = t1:32

            t0 = mem16[setup + 24]
            t0:32 += 3
            t0:32 &= -4
            t1 = mem8[setup + 29]
            t1:32 <<= 3
            a0:32 = t0:32
            a0:32 += t1:32
            a0:32 += 40                 // offset of first SCREEN inside setup[]
            t0:32 = a0:32
            t0:32 += 40
            t1 = mem32[stack + frame.setup_end]
            if t0:32 >u t1:32 then
                goto .fail_io
            end
            a1 = setup
            a1 += a0                    // &setup[screen_off]
            t0 = mem32[a1 + 0]
            mem32[win + X11Window.root_win] = t0:32
            t0 = mem32[a1 + 32]
            mem32[win + X11Window.root_visual] = t0:32
            mem32[win + X11Window.visual] = t0:32
            t0 = mem8[a1 + 38]
            mem32[win + X11Window.root_depth] = t0:32
            mem32[win + X11Window.depth] = t0:32

            // 3b. Optional 32-bit TrueColor ARGB visual scan when WIN_CFG_ALPHA is requested
            t0 = mem32[win + X11Window.cfg_flags]
            t0:32 &= wl.WIN_CFG_ALPHA
            if t0:32 ~= 0 then
                a2 = mem8[a1 + 39]      // allowed_depths_len
                a0:32 += 40             // cur offset in setup[]
                a3 = mem32[stack + frame.setup_end]
                while a2:32 ~= 0 do
                    t0:32 = a0:32
                    t0:32 += 8
                    if t0:32 >u a3:32 then
                        break
                    end
                    a1 = setup
                    a1 += a0
                    t0 = mem8[a1 + 0]   // depth
                    a4 = mem16[a1 + 2]  // visuals_len
                    a0:32 += 8
                    // next_off = a0 + visuals_len * 24
                    t1:32 = a4:32
                    t1:32 <<= 1
                    t1:32 += a4:32
                    t1:32 <<= 3
                    a5:32 = a0:32
                    a5:32 += t1:32
                    if a5:32 >u a3:32 then
                        break
                    end
                    if t0:32 == 32 then
                        // Scan visuals at depth 32
                        a1 = setup
                        a1 += a0
                        t0 = 0
                        while t0:32 <u a4:32 do
                            t1 = mem8[a1 + 4]
                            if t1:32 == x11p.X11_VISUAL_TRUE_COLOR then
                                t1 = mem32[a1 + 8]
                                movi @rv, 0x00ff0000
                                if t1:32 == rv:32 then
                                    t1 = mem32[a1 + 12]
                                    movi @rv, 0x0000ff00
                                    if t1:32 == rv:32 then
                                        t1 = mem32[a1 + 16]
                                        if t1:32 == 0x000000ff then
                                            // Found 32-bit TrueColor ARGB visual!
                                            t1 = mem32[a1 + 0]
                                            mem32[win + X11Window.visual] = t1:32
                                            t1 = 32
                                            mem32[win + X11Window.depth] = t1:32
                                            t1 = mem32[stack + frame.cmap_xid]
                                            mem32[win + X11Window.colormap] = t1:32
                                            t1 = mem32[win + X11Window.win_state]
                                            t1:32 |= wl.WIN_STATE_ALPHA
                                            mem32[win + X11Window.win_state] = t1:32
                                            goto .create_win
                                        end
                                    end
                                end
                            end
                            a1 += 24
                            t0:32 += 1
                        end
                    end
                    a0:32 = a5:32
                    a2:32 -= 1
                end
            end

        .create_win:
            // 4. CreateColormap (if alpha) + CreateWindow + CreateGC
            t0 = mem32[win + X11Window.win_state]
            t0:32 &= wl.WIN_STATE_ALPHA
            if t0:32 ~= 0 then
                // CreateColormap (16B at tx+0)
                t0 = x11p.X11_REQ_CREATE_COLORMAP
                mem8[tx + 0] = t0:32
                t0 = x11p.X11_COLORMAP_ALLOC_NONE
                mem8[tx + 1] = t0:32
                t0 = 4
                mem16[tx + 2] = t0:32
                t0 = mem32[win + X11Window.colormap]
                mem32[tx + 4] = t0:32
                t0 = mem32[win + X11Window.root_win]
                mem32[tx + 8] = t0:32
                t0 = mem32[win + X11Window.visual]
                mem32[tx + 12] = t0:32

                // CreateWindow (48B = 12 dwords at tx+16)
                t0 = x11p.X11_REQ_CREATE_WINDOW
                mem8[tx + 16 + 0] = t0:32
                t0 = 32
                mem8[tx + 16 + 1] = t0:32
                t0 = 12
                mem16[tx + 16 + 2] = t0:32
                t0 = mem32[win + X11Window.wid]
                mem32[tx + 16 + 4] = t0:32
                t0 = mem32[win + X11Window.root_win]
                mem32[tx + 16 + 8] = t0:32
                t0 = 0
                mem16[tx + 16 + 12] = t0:32
                mem16[tx + 16 + 14] = t0:32
                mem16[tx + 16 + 16] = w:32
                mem16[tx + 16 + 18] = h:32
                mem16[tx + 16 + 20] = t0:32
                t0 = x11p.X11_CLASS_INPUT_OUTPUT
                mem16[tx + 16 + 22] = t0:32
                t0 = mem32[win + X11Window.visual]
                mem32[tx + 16 + 24] = t0:32
                movi @t0, x11p.X11_CW_BACK_PIXEL | x11p.X11_CW_BORDER_PIXEL | x11p.X11_CW_EVENT_MASK | x11p.X11_CW_COLORMAP
                mem32[tx + 16 + 28] = t0:32
                t0 = 0
                mem32[tx + 16 + 32] = t0:32
                mem32[tx + 16 + 36] = t0:32
                movi @t0, x11p.X11_DEFAULT_EVENT_MASK
                mem32[tx + 16 + 40] = t0:32
                t0 = mem32[win + X11Window.colormap]
                mem32[tx + 16 + 44] = t0:32

                // CreateGC (16B at tx+64)
                t0 = x11p.X11_REQ_CREATE_GC
                mem8[tx + 64 + 0] = t0:32
                t0 = 0
                mem8[tx + 64 + 1] = t0:32
                t0 = 4
                mem16[tx + 64 + 2] = t0:32
                t0 = mem32[win + X11Window.gc]
                mem32[tx + 64 + 4] = t0:32
                t0 = mem32[win + X11Window.wid]
                mem32[tx + 64 + 8] = t0:32
                t0 = 0
                mem32[tx + 64 + 12] = t0:32
                a2 = 80
            else
                // CreateWindow (40B at tx+0)
                t0 = x11p.X11_REQ_CREATE_WINDOW
                mem8[tx + 0] = t0:32
                t0 = mem8[win + X11Window.depth]
                mem8[tx + 1] = t0:32
                t0 = 10
                mem16[tx + 2] = t0:32
                t0 = mem32[win + X11Window.wid]
                mem32[tx + 4] = t0:32
                t0 = mem32[win + X11Window.root_win]
                mem32[tx + 8] = t0:32
                t0 = 0
                mem16[tx + 12] = t0:32
                mem16[tx + 14] = t0:32
                mem16[tx + 16] = w:32
                mem16[tx + 18] = h:32
                mem16[tx + 20] = t0:32
                t0 = x11p.X11_CLASS_INPUT_OUTPUT
                mem16[tx + 22] = t0:32
                t0 = mem32[win + X11Window.visual]
                mem32[tx + 24] = t0:32
                movi @t0, x11p.X11_CW_BACK_PIXEL | x11p.X11_CW_EVENT_MASK
                mem32[tx + 28] = t0:32
                movi @t0, 0x0010141e
                mem32[tx + 32] = t0:32
                movi @t0, x11p.X11_DEFAULT_EVENT_MASK
                mem32[tx + 36] = t0:32

                // CreateGC (16B at tx+40)
                t0 = x11p.X11_REQ_CREATE_GC
                mem8[tx + 40] = t0:32
                t0 = 0
                mem8[tx + 41] = t0:32
                t0 = 4
                mem16[tx + 42] = t0:32
                t0 = mem32[win + X11Window.gc]
                mem32[tx + 44] = t0:32
                t0 = mem32[win + X11Window.wid]
                mem32[tx + 48] = t0:32
                t0 = 0
                mem32[tx + 52] = t0:32
                a2 = 56
            end

            a0 = mem32[win + X11Window.fd]
            a1 = tx
            invoke linux.write_all
            if rv <s 0 then
                goto .fail_close
            end

            // 5. ChangeProperty WM_CLASS = "<app_id>\0<app_id>\0"
            a1 = mem64[win + X11Window.app_id_ptr]
            if a1 == 0 then
                addr.near @a1, _x11_s_wm_class
            end
            a0 = 0
            while a0:32 <u 56 do
                t0 = mem8[a1 + a0]
                if t0:32 == 0 then
                    break
                end
                a0:32 += 1
            end
            a3:32 = a0:32
            a3:32 += 1                  // single_len = clen + 1
            a4:32 = a3:32
            a4:32 <<= 1                 // total_str = 2 * (clen + 1)
            a5:32 = a4:32
            a5:32 += 3
            a5:32 &= -4                 // padded_len
            a2:32 = a5:32
            a2:32 += 24                 // req_bytes
            t0:32 = a2:32
            t0:32 >>= 2                 // req_dwords

            t1 = x11p.X11_REQ_CHANGE_PROPERTY
            mem8[tx + 0] = t1:32
            t1 = x11p.X11_PROP_MODE_REPLACE
            mem8[tx + 1] = t1:32
            mem16[tx + 2] = t0:32
            t1 = mem32[win + X11Window.wid]
            mem32[tx + 4] = t1:32
            t1 = x11p.X11_ATOM_WM_CLASS
            mem32[tx + 8] = t1:32
            t1 = x11p.X11_ATOM_STRING
            mem32[tx + 12] = t1:32
            t1 = 8
            mem8[tx + 16] = t1:32
            t1 = 0
            mem8[tx + 17] = t1:32
            mem16[tx + 18] = t1:32
            mem32[tx + 20] = a4:32
            mem32[stack + frame.tmp_u32] = a2:32

            t0 = tx
            t0 += 24
            // Copy first and second instance
            a2 = 0
            while a2:32 <u a0:32 do
                t1 = mem8[a1 + a2]
                mem8[t0 + a2] = t1:32
                a4:32 = a2:32
                a4:32 += a3:32
                mem8[t0 + a4] = t1:32
                a2:32 += 1
            end
            t1 = 0
            mem8[t0 + a0] = t1:32
            a4:32 = a0:32
            a4:32 += a3:32
            mem8[t0 + a4] = t1:32
            a4:32 += 1                  // now a4 == 2 * (clen + 1)
            while a4:32 <u a5:32 do
                mem8[t0 + a4] = t1:32
                a4:32 += 1
            end

            a0 = mem32[win + X11Window.fd]
            a1 = tx
            a2 = mem32[stack + frame.tmp_u32]
            invoke linux.write_all
            if rv <s 0 then
                goto .fail_close
            end

            // 6. Optional ChangeProperty WM_NAME = title_cstr
            a1 = mem64[stack + frame.title]
            if a1 ~= 0 then
                a0 = 0
                while a0:32 <u 120 do
                    t0 = mem8[a1 + a0]
                    if t0:32 == 0 then
                        break
                    end
                    a0:32 += 1
                end
                if a0:32 ~= 0 then
                    a5:32 = a0:32
                    a5:32 += 3
                    a5:32 &= -4
                    a2:32 = a5:32
                    a2:32 += 24
                    t0:32 = a2:32
                    t0:32 >>= 2
                    t1 = x11p.X11_REQ_CHANGE_PROPERTY
                    mem8[tx + 0] = t1:32
                    t1 = x11p.X11_PROP_MODE_REPLACE
                    mem8[tx + 1] = t1:32
                    mem16[tx + 2] = t0:32
                    t1 = mem32[win + X11Window.wid]
                    mem32[tx + 4] = t1:32
                    t1 = x11p.X11_ATOM_WM_NAME
                    mem32[tx + 8] = t1:32
                    t1 = x11p.X11_ATOM_STRING
                    mem32[tx + 12] = t1:32
                    t1 = 8
                    mem8[tx + 16] = t1:32
                    t1 = 0
                    mem8[tx + 17] = t1:32
                    mem16[tx + 18] = t1:32
                    mem32[tx + 20] = a0:32

                    t0 = tx
                    t0 += 24
                    a3 = 0
                    while a3:32 <u a0:32 do
                        t1 = mem8[a1 + a3]
                        mem8[t0 + a3] = t1:32
                        a3:32 += 1
                    end
                    t1 = 0
                    while a3:32 <u a5:32 do
                        mem8[t0 + a3] = t1:32
                        a3:32 += 1
                    end

                    a0 = mem32[win + X11Window.fd]
                    a1 = tx
                    invoke linux.write_all
                    if rv <s 0 then
                        goto .fail_close
                    end
                end
            end

            // 7. Intern WM_PROTOCOLS, WM_DELETE_WINDOW, EWMH/Motif/KDE atoms
            a0 = mem32[win + X11Window.fd]
            addr.near @a1, _x11_s_wm_proto
            a2 = 12
            invoke intern_atom
            mem32[win + X11Window.wm_proto] = rv:32

            a0 = mem32[win + X11Window.fd]
            addr.near @a1, _x11_s_wm_del
            a2 = 16
            invoke intern_atom
            mem32[win + X11Window.wm_delete] = rv:32

            a0 = mem32[win + X11Window.fd]
            addr.near @a1, _x11_s_net_wtype
            a2 = 19
            invoke intern_atom
            mem32[stack + frame.tmp_u32] = rv:32

            a0 = mem32[win + X11Window.fd]
            addr.near @a1, _x11_s_net_wnorm
            a2 = 26
            invoke intern_atom
            t0 = mem32[stack + frame.tmp_u32]
            if t0:32 ~= 0 then
                if rv:32 ~= 0 then
                    t1 = x11p.X11_REQ_CHANGE_PROPERTY
                    mem8[tx + 0] = t1:32
                    t1 = x11p.X11_PROP_MODE_REPLACE
                    mem8[tx + 1] = t1:32
                    t1 = 7
                    mem16[tx + 2] = t1:32
                    t1 = mem32[win + X11Window.wid]
                    mem32[tx + 4] = t1:32
                    mem32[tx + 8] = t0:32
                    t1 = x11p.X11_ATOM_ATOM
                    mem32[tx + 12] = t1:32
                    t1 = 32
                    mem8[tx + 16] = t1:32
                    t1 = 0
                    mem8[tx + 17] = t1:32
                    mem16[tx + 18] = t1:32
                    t1 = 1
                    mem32[tx + 20] = t1:32
                    mem32[tx + 24] = rv:32
                    a0 = mem32[win + X11Window.fd]
                    a1 = tx
                    a2 = 28
                    invoke linux.write_all
                    if rv <s 0 then
                        goto .fail_close
                    end
                end
            end

            a0 = mem32[win + X11Window.fd]
            addr.near @a1, _x11_s_net_mr
            a2 = 18
            invoke intern_atom
            mem32[win + X11Window.atom_net_wm_moveresize] = rv:32

            a0 = mem32[win + X11Window.fd]
            addr.near @a1, _x11_s_net_state
            a2 = 13
            invoke intern_atom
            mem32[win + X11Window.atom_net_wm_state] = rv:32

            a0 = mem32[win + X11Window.fd]
            addr.near @a1, _x11_s_net_max_v
            a2 = 28
            invoke intern_atom
            mem32[win + X11Window.atom_net_wm_state_max_v] = rv:32

            a0 = mem32[win + X11Window.fd]
            addr.near @a1, _x11_s_net_max_h
            a2 = 28
            invoke intern_atom
            mem32[win + X11Window.atom_net_wm_state_max_h] = rv:32

            a0 = mem32[win + X11Window.fd]
            addr.near @a1, _x11_s_net_fs
            a2 = 24
            invoke intern_atom
            mem32[win + X11Window.atom_net_wm_state_fs] = rv:32

            a0 = mem32[win + X11Window.fd]
            addr.near @a1, _x11_s_wm_chg
            a2 = 15
            invoke intern_atom
            mem32[win + X11Window.atom_wm_change_state] = rv:32

            a0 = mem32[win + X11Window.fd]
            addr.near @a1, _x11_s_motif
            a2 = 15
            invoke intern_atom
            mem32[win + X11Window.atom_motif_wm_hints] = rv:32

            a0 = mem32[win + X11Window.fd]
            addr.near @a1, _x11_s_kde_blur
            a2 = 30
            invoke intern_atom
            mem32[win + X11Window.atom_kde_blur] = rv:32

            // 7b. CSD: _MOTIF_WM_HINTS = {2, 0, 0, 0, 0} if WIN_CFG_CSD
            t0 = mem32[win + X11Window.cfg_flags]
            t0:32 &= wl.WIN_CFG_CSD
            if t0:32 ~= 0 then
                t0 = mem32[win + X11Window.atom_motif_wm_hints]
                if t0:32 ~= 0 then
                    t1 = x11p.X11_REQ_CHANGE_PROPERTY
                    mem8[tx + 0] = t1:32
                    t1 = x11p.X11_PROP_MODE_REPLACE
                    mem8[tx + 1] = t1:32
                    t1 = 11
                    mem16[tx + 2] = t1:32
                    t1 = mem32[win + X11Window.wid]
                    mem32[tx + 4] = t1:32
                    mem32[tx + 8] = t0:32
                    mem32[tx + 12] = t0:32
                    t1 = 32
                    mem8[tx + 16] = t1:32
                    t1 = 0
                    mem8[tx + 17] = t1:32
                    mem16[tx + 18] = t1:32
                    t1 = 5
                    mem32[tx + 20] = t1:32
                    t1 = x11p.X11_MWM_HINTS_DECORATIONS
                    mem32[tx + 24] = t1:32
                    t1 = 0
                    mem32[tx + 28] = t1:32
                    mem32[tx + 32] = t1:32
                    mem32[tx + 36] = t1:32
                    mem32[tx + 40] = t1:32
                    a0 = mem32[win + X11Window.fd]
                    a1 = tx
                    a2 = 44
                    invoke linux.write_all
                    if rv <s 0 then
                        goto .fail_close
                    end
                    t0 = mem32[win + X11Window.win_state]
                    t0:32 |= wl.WIN_STATE_CSD
                    mem32[win + X11Window.win_state] = t0:32
                end
            end

            // 7c. Blur: _KDE_NET_WM_BLUR_BEHIND_REGION (CARDINAL 32-bit, 0 items = whole window)
            t0 = mem32[win + X11Window.cfg_flags]
            t0:32 &= wl.WIN_CFG_BLUR
            if t0:32 ~= 0 then
                t0 = mem32[win + X11Window.atom_kde_blur]
                if t0:32 ~= 0 then
                    t1 = x11p.X11_REQ_CHANGE_PROPERTY
                    mem8[tx + 0] = t1:32
                    t1 = x11p.X11_PROP_MODE_REPLACE
                    mem8[tx + 1] = t1:32
                    t1 = 6
                    mem16[tx + 2] = t1:32
                    t1 = mem32[win + X11Window.wid]
                    mem32[tx + 4] = t1:32
                    mem32[tx + 8] = t0:32
                    t1 = x11p.X11_ATOM_CARDINAL
                    mem32[tx + 12] = t1:32
                    t1 = 32
                    mem8[tx + 16] = t1:32
                    t1 = 0
                    mem8[tx + 17] = t1:32
                    mem16[tx + 18] = t1:32
                    mem32[tx + 20] = t1:32
                    a0 = mem32[win + X11Window.fd]
                    a1 = tx
                    a2 = 24
                    invoke linux.write_all
                    if rv <s 0 then
                        goto .fail_close
                    end
                    t0 = mem32[win + X11Window.win_state]
                    t0:32 |= wl.WIN_STATE_BLUR
                    mem32[win + X11Window.win_state] = t0:32
                end
            end

            // 8. WM_PROTOCOLS (if interned) + MapWindow
            a2 = 0
            t0 = mem32[win + X11Window.wm_proto]
            if t0:32 ~= 0 then
                t1 = mem32[win + X11Window.wm_delete]
                if t1:32 ~= 0 then
                    a0 = x11p.X11_REQ_CHANGE_PROPERTY
                    mem8[tx + 0] = a0:32
                    a0 = x11p.X11_PROP_MODE_REPLACE
                    mem8[tx + 1] = a0:32
                    a0 = 7
                    mem16[tx + 2] = a0:32
                    a0 = mem32[win + X11Window.wid]
                    mem32[tx + 4] = a0:32
                    mem32[tx + 8] = t0:32
                    a0 = x11p.X11_ATOM_ATOM
                    mem32[tx + 12] = a0:32
                    a0 = 32
                    mem8[tx + 16] = a0:32
                    a0 = 0
                    mem8[tx + 17] = a0:32
                    mem16[tx + 18] = a0:32
                    a0 = 1
                    mem32[tx + 20] = a0:32
                    mem32[tx + 24] = t1:32
                    a2 = 28
                end
            end
            t0 = tx
            t0 += a2
            t1 = x11p.X11_REQ_MAP_WINDOW
            mem8[t0 + 0] = t1:32
            t1 = 0
            mem8[t0 + 1] = t1:32
            t1 = 2
            mem16[t0 + 2] = t1:32
            t1 = mem32[win + X11Window.wid]
            mem32[t0 + 4] = t1:32
            a2:32 += 8
            a0 = mem32[win + X11Window.fd]
            a1 = tx
            invoke linux.write_all
            if rv <s 0 then
                goto .fail_close
            end

            rv = 0
            goto .done

        .fail_io:
            rv = -sys.EIO
        .fail_close:
            tx = rv
            a0 = win
            invoke close
            rv = tx
        .done:
        end
        ret
    end

// open_fd(arg0=X11Window*, arg1=fd, arg2=w, arg3=h, arg4=title_cstr, arg5=input_ptr) -> ret0=0 ok / -err
align 16
open_fd:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0
        let win @ abi.s0, inp @ abi.s1, w @ abi.s2, h @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(app_id: u64, title: u64, cfg: u32, fd: i32), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a1:32 <s 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a2:32 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a3:32 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            mem32[stack + frame.fd] = a1:32
            w:32 = a2:32
            h:32 = a3:32
            mem64[stack + frame.title] = a4
            inp = a5
            t0 = mem64[win + X11Window.app_id_ptr]
            mem64[stack + frame.app_id] = t0
            t0 = mem32[win + X11Window.cfg_flags]
            mem32[stack + frame.cfg] = t0:32

            a0 = win
            a1 = X11Window.SIZE
            invoke mem.zero
            t0 = mem64[stack + frame.app_id]
            mem64[win + X11Window.app_id_ptr] = t0
            t0 = mem32[stack + frame.cfg]
            mem32[win + X11Window.cfg_flags] = t0:32
            t0 = mem32[stack + frame.fd]
            mem32[win + X11Window.fd] = t0:32
            mem64[win + X11Window.input_ptr] = inp
            mem32[win + X11Window.width] = w:32
            mem32[win + X11Window.height] = h:32
            t0 = 1
            mem32[win + X11Window.last_btn] = t0:32
            if inp ~= 0 then
                a0 = inp
                a1 = wl.LinuxInput.SIZE
                invoke mem.zero
                mem32[inp + wl.LinuxInput.client_w] = w:32
                mem32[inp + wl.LinuxInput.client_h] = h:32
            end

            a0 = win
            a1 = mem64[stack + frame.title]
            a2 = 0
            a3 = 0
            invoke _x11_handshake
        .done:
        end
        ret
    end

// open(arg0=X11Window*, arg1=LinuxInput*, arg2=envp, arg3=width, arg4=height, arg5=title_cstr) -> ret0=0 ok / -err
align 16
open:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, inp @ abi.s1, envp @ abi.s2, w @ abi.s3, h @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(title: u64, app_id: u64, cfg: u32, dlen: u32, cookie: u8[16], disp_num: u8[16], sa: sys.SockAddrUn), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a2 == 0 then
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
            inp = a1
            envp = a2
            w:32 = a3:32
            h:32 = a4:32
            mem64[stack + frame.title] = a5
            t0 = mem64[win + X11Window.app_id_ptr]
            mem64[stack + frame.app_id] = t0
            t0 = mem32[win + X11Window.cfg_flags]
            mem32[stack + frame.cfg] = t0:32

            a0 = win
            a1 = X11Window.SIZE
            invoke mem.zero
            t0 = mem64[stack + frame.app_id]
            mem64[win + X11Window.app_id_ptr] = t0
            t0 = mem32[stack + frame.cfg]
            mem32[win + X11Window.cfg_flags] = t0:32
            t0 = -1
            mem32[win + X11Window.fd] = t0:32
            mem64[win + X11Window.input_ptr] = inp
            mem32[win + X11Window.width] = w:32
            mem32[win + X11Window.height] = h:32
            t0 = 1
            mem32[win + X11Window.last_btn] = t0:32
            if inp ~= 0 then
                a0 = inp
                a1 = wl.LinuxInput.SIZE
                invoke mem.zero
                mem32[inp + wl.LinuxInput.client_w] = w:32
                mem32[inp + wl.LinuxInput.client_h] = h:32
            end

            // 1. Parse DISPLAY from envp
            a0 = envp
            addr.near @a1, _x11_s_env_disp
            invoke env_lookup
            if rv == 0 then
                rv = -sys.ENOENT
                goto .done
            end
            a0 := rv
            t0 = mem8[a0]
            while t0:32 ~= ':' do
                if t0:32 == 0 then
                    rv = -sys.ENOENT
                    goto .done
                end
                a0 += 1
                t0 = mem8[a0]
            end
            a0 += 1
            addr_stack @a1, frame.disp_num
            a2 = 0
            while a2:32 <u 10 do
                t0 = mem8[a0 + a2]
                if t0:32 <u '0' then
                    break
                end
                if t0:32 >u '9' then
                    break
                end
                mem8[a1 + a2] = t0:32
                a2:32 += 1
            end
            if a2:32 == 0 then
                rv = -sys.ENOENT
                goto .done
            end
            t0 = 0
            mem8[a1 + a2] = t0:32
            mem32[stack + frame.dlen] = a2:32

            // 2. Connect AF_UNIX /tmp/.X11-unix/X<disp_num>
            addr_stack @a0, frame.sa
            a1 = sys.SockAddrUn.SIZE
            invoke mem.zero
            t0 = sys.AF_UNIX
            mem16[stack + frame.sa + sys.SockAddrUn.sun_family] = t0:32
            addr_stack @a0, frame.sa
            a0 += sys.SockAddrUn.sun_path
            addr.near @a1, _x11_s_x11_pfx
            a2 = 16
            invoke mem.copy
            addr_stack @a0, frame.sa
            a0 += sys.SockAddrUn.sun_path + 16
            addr_stack @a1, frame.disp_num
            a2 = mem32[stack + frame.dlen]
            invoke mem.copy
            addr_stack @t0, frame.sa
            t0 += sys.SockAddrUn.sun_path + 16
            t1 = mem32[stack + frame.dlen]
            a0 = 0
            mem8[t0 + t1] = a0:32

            a0 = sys.AF_UNIX
            movi @a1, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
            a2 = 0
            invoke linux.socket
            if rv <s 0 then
                goto .done
            end
            mem32[win + X11Window.fd] = rv:32

            a0:32 = rv:32
            addr_stack @a1, frame.sa
            a2 = mem32[stack + frame.dlen]
            a2:32 += 19
            invoke linux.connect
            if rv <s 0 then
                inp = rv
                a0 = win
                invoke close
                rv = inp
                goto .done
            end

            // 3. Load optional MIT-MAGIC-COOKIE-1 and run shared handshake
            a0 = envp
            addr_stack @a1, frame.disp_num
            a2 = mem32[stack + frame.dlen]
            addr_stack @a3, frame.cookie
            invoke load_xauth

            a3:32 = rv:32
            a0 = win
            a1 = mem64[stack + frame.title]
            addr_stack @a2, frame.cookie
            invoke _x11_handshake
        .done:
        end
        ret
    end

// poll(arg0=X11Window*, arg1=timeout_ms) -> ret0=0 ok / -err
align 16
poll:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, timeout @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(pfd: sys.PollFd), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            timeout:32 = a1:32
            t0 = mem32[win + X11Window.fd]
            if t0:32 <s 0 then
                rv = -sys.EINVAL
                goto .done
            end

            while win == win do
                t0 = mem32[win + X11Window.fd]
                mem32[stack + frame.pfd + sys.PollFd.fd] = t0:32
                t0 = sys.POLLIN
                mem16[stack + frame.pfd + sys.PollFd.events] = t0:32
                t0 = 0
                mem16[stack + frame.pfd + sys.PollFd.revents] = t0:32
                addr_stack @a0, frame.pfd
                a1 = 1
                a2:32 = timeout:32
                invoke linux.poll
                if rv <s 0 then
                    t0 = -sys.EINTR
                    if rv == t0 then
                        rv = 0
                    end
                    goto .done
                end
                if rv == 0 then
                    rv = 0
                    goto .done
                end
                t0 = mem16[stack + frame.pfd + sys.PollFd.revents]
                t0:32 &= sys.POLLERR | sys.POLLHUP
                if t0:32 ~= 0 then
                    goto .hup
                end

                t0 = mem32[win + X11Window.rx_len]
                a2 = 32
                a2:32 -= t0:32
                a1 = win
                a1 += X11Window.rx_ev
                a1 += t0
                a0 = mem32[win + X11Window.fd]
                invoke linux.read
                if rv <s 0 then
                    t0 = -sys.EINTR
                    if rv == t0 then
                        timeout = 0
                        continue
                    end
                    t0 = -sys.EAGAIN
                    if rv == t0 then
                        rv = 0
                    end
                    goto .done
                end
                if rv == 0 then
                    goto .hup
                end
                t0 = mem32[win + X11Window.rx_len]
                t0:32 += rv:32
                if t0:32 <u 32 then
                    mem32[win + X11Window.rx_len] = t0:32
                    rv = 0
                    goto .done
                end
                t0 = 0
                mem32[win + X11Window.rx_len] = t0:32
                a0 = win
                a1 = win
                a1 += X11Window.rx_ev
                invoke _x11_dispatch_ev
                timeout = 0
            end

        .hup:
            t0 = mem64[win + X11Window.input_ptr]
            if t0 ~= 0 then
                t1 = 1
                mem32[t0 + wl.LinuxInput.quit_req] = t1:32
            end
            rv = -sys.EPIPE
        .done:
        end
        ret
    end

// pump(arg0=X11Window*, arg1=timeout_ms) -> ret0=0 ok / -err
align 16
pump:
    do
        goto poll
    end

// op(arg0=X11Window*, arg1=op, arg2=arg0, arg3=arg1) -> ret0=0 ok / -err
align 16
op:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, op_arg0 @ abi.s1, tx @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(tx: u8[160]), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            t0 = mem32[win + X11Window.fd]
            if t0:32 <s 0 then
                rv = -sys.EINVAL
                goto .done
            end
            op_arg0 = a2
            addr_stack @tx, frame.tx

            match a1
            when wl.WIN_OP_MOVE then
                t0 = mem32[win + X11Window.atom_net_wm_moveresize]
                if t0:32 == 0 then
                    rv = 0
                    goto .done
                end
                a3 = x11p.X11_NET_WM_MOVERESIZE_MOVE
                goto .do_moveresize

            when wl.WIN_OP_RESIZE then
                t0 = mem32[win + X11Window.atom_net_wm_moveresize]
                if t0:32 == 0 then
                    rv = 0
                    goto .done
                end
                // Map XDG_TOPLEVEL_RESIZE_EDGE_* (1..10) -> EWMH direction (0..7)
                match op_arg0
                when wl.XDG_TOPLEVEL_RESIZE_EDGE_TOP_LEFT then
                    a3 = 0
                when wl.XDG_TOPLEVEL_RESIZE_EDGE_TOP then
                    a3 = 1
                when wl.XDG_TOPLEVEL_RESIZE_EDGE_TOP_RIGHT then
                    a3 = 2
                when wl.XDG_TOPLEVEL_RESIZE_EDGE_RIGHT then
                    a3 = 3
                when wl.XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM_RIGHT then
                    a3 = 4
                when wl.XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM then
                    a3 = 5
                when wl.XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM_LEFT then
                    a3 = 6
                when wl.XDG_TOPLEVEL_RESIZE_EDGE_LEFT then
                    a3 = 7
                else
                    rv = 0
                    goto .done
                end
            .do_moveresize:
                // UngrabPointer (8B at tx+0) + SendEvent (44B at tx+8) = 52B
                t1 = x11p.X11_REQ_UNGRAB_POINTER
                mem8[tx + 0] = t1:32
                t1 = 0
                mem8[tx + 1] = t1:32
                t1 = 2
                mem16[tx + 2] = t1:32
                t1 = x11p.X11_CURRENT_TIME
                mem32[tx + 4] = t1:32

                t1 = x11p.X11_REQ_SEND_EVENT
                mem8[tx + 8 + 0] = t1:32
                t1 = 0
                mem8[tx + 8 + 1] = t1:32
                t1 = 11
                mem16[tx + 8 + 2] = t1:32
                t1 = mem32[win + X11Window.root_win]
                mem32[tx + 8 + 4] = t1:32
                movi @t1, x11p.X11_EV_SUBSTRUCTURE_REDIRECT_MASK | x11p.X11_EV_SUBSTRUCTURE_NOTIFY_MASK
                mem32[tx + 8 + 8] = t1:32
                t1 = x11p.X11_EVENT_CLIENT_MESSAGE
                mem8[tx + 8 + 12] = t1:32
                t1 = 32
                mem8[tx + 8 + 13] = t1:32
                t1 = 0
                mem16[tx + 8 + 14] = t1:32
                t1 = mem32[win + X11Window.wid]
                mem32[tx + 8 + 16] = t1:32
                mem32[tx + 8 + 20] = t0:32
                t1 = mem32[win + X11Window.last_root_x]
                mem32[tx + 8 + 24] = t1:32
                t1 = mem32[win + X11Window.last_root_y]
                mem32[tx + 8 + 28] = t1:32
                mem32[tx + 8 + 32] = a3:32
                t1 = mem32[win + X11Window.last_btn]
                mem32[tx + 8 + 36] = t1:32
                t1 = 1
                mem32[tx + 8 + 40] = t1:32
                a2 = 52
                goto .send_tx

            when wl.WIN_OP_MINIMIZE then
                t0 = mem32[win + X11Window.atom_wm_change_state]
                if t0:32 == 0 then
                    rv = 0
                    goto .done
                end
                t1 = x11p.X11_ICONIC_STATE
                mem32[tx + 24] = t1:32
                t1 = 0
                mem32[tx + 28] = t1:32
                mem32[tx + 32] = t1:32
                mem32[tx + 36] = t1:32
                mem32[tx + 40] = t1:32
                goto .build_send_ev

            when wl.WIN_OP_MAXIMIZE then
                t0 = mem32[win + X11Window.atom_net_wm_state]
                if t0:32 == 0 then
                    rv = 0
                    goto .done
                end
                t1 = mem32[win + X11Window.win_state]
                match op_arg0
                when 0 then
                    t1:32 &= 0xffffffff ^ wl.WIN_STATE_MAXIMIZED
                when 1 then
                    t1:32 |= wl.WIN_STATE_MAXIMIZED
                else
                    t1:32 ^= wl.WIN_STATE_MAXIMIZED
                end
                mem32[win + X11Window.win_state] = t1:32
                mem32[tx + 24] = op_arg0:32
                t1 = mem32[win + X11Window.atom_net_wm_state_max_v]
                mem32[tx + 28] = t1:32
                t1 = mem32[win + X11Window.atom_net_wm_state_max_h]
                mem32[tx + 32] = t1:32
                t1 = 1
                mem32[tx + 36] = t1:32
                t1 = 0
                mem32[tx + 40] = t1:32
                goto .build_send_ev

            when wl.WIN_OP_FULLSCREEN then
                t0 = mem32[win + X11Window.atom_net_wm_state]
                if t0:32 == 0 then
                    rv = 0
                    goto .done
                end
                t1 = mem32[win + X11Window.win_state]
                match op_arg0
                when 0 then
                    t1:32 &= 0xffffffff ^ wl.WIN_STATE_FULLSCREEN
                when 1 then
                    t1:32 |= wl.WIN_STATE_FULLSCREEN
                else
                    t1:32 ^= wl.WIN_STATE_FULLSCREEN
                end
                mem32[win + X11Window.win_state] = t1:32
                mem32[tx + 24] = op_arg0:32
                t1 = mem32[win + X11Window.atom_net_wm_state_fs]
                mem32[tx + 28] = t1:32
                t1 = 0
                mem32[tx + 32] = t1:32
                t1 = 1
                mem32[tx + 36] = t1:32
                t1 = 0
                mem32[tx + 40] = t1:32
                goto .build_send_ev

            when wl.WIN_OP_SET_BLUR then
                t0 = mem32[win + X11Window.atom_kde_blur]
                if t0:32 == 0 then
                    rv = 0
                    goto .done
                end
                if op_arg0 ~= 0 then
                    t1 = x11p.X11_REQ_CHANGE_PROPERTY
                    mem8[tx + 0] = t1:32
                    t1 = x11p.X11_PROP_MODE_REPLACE
                    mem8[tx + 1] = t1:32
                    t1 = 6
                    mem16[tx + 2] = t1:32
                    t1 = mem32[win + X11Window.wid]
                    mem32[tx + 4] = t1:32
                    mem32[tx + 8] = t0:32
                    t1 = x11p.X11_ATOM_CARDINAL
                    mem32[tx + 12] = t1:32
                    t1 = 32
                    mem8[tx + 16] = t1:32
                    t1 = 0
                    mem8[tx + 17] = t1:32
                    mem16[tx + 18] = t1:32
                    mem32[tx + 20] = t1:32
                    t1 = mem32[win + X11Window.win_state]
                    t1:32 |= wl.WIN_STATE_BLUR
                    mem32[win + X11Window.win_state] = t1:32
                    a2 = 24
                else
                    t1 = x11p.X11_REQ_DELETE_PROPERTY
                    mem8[tx + 0] = t1:32
                    t1 = 0
                    mem8[tx + 1] = t1:32
                    t1 = 3
                    mem16[tx + 2] = t1:32
                    t1 = mem32[win + X11Window.wid]
                    mem32[tx + 4] = t1:32
                    mem32[tx + 8] = t0:32
                    t1 = mem32[win + X11Window.win_state]
                    t1:32 &= 0xffffffff ^ wl.WIN_STATE_BLUR
                    mem32[win + X11Window.win_state] = t1:32
                    a2 = 12
                end
                goto .send_tx

            when wl.WIN_OP_SET_TITLE then
                if op_arg0 == 0 then
                    rv = 0
                    goto .done
                end
                a3 = 0
                while a3:32 <u 120 do
                    t0 = mem8[op_arg0 + a3]
                    if t0:32 == 0 then
                        break
                    end
                    a3:32 += 1
                end
                t0:32 = a3:32
                t0:32 += 3
                t0:32 &= -4             // padded_len
                a2:32 = t0:32
                a2:32 += 24             // req_bytes
                t1:32 = a2:32
                t1:32 >>= 2             // req_dwords
                a0 = x11p.X11_REQ_CHANGE_PROPERTY
                mem8[tx + 0] = a0:32
                a0 = x11p.X11_PROP_MODE_REPLACE
                mem8[tx + 1] = a0:32
                mem16[tx + 2] = t1:32
                t1 = mem32[win + X11Window.wid]
                mem32[tx + 4] = t1:32
                t1 = x11p.X11_ATOM_WM_NAME
                mem32[tx + 8] = t1:32
                t1 = x11p.X11_ATOM_STRING
                mem32[tx + 12] = t1:32
                t1 = 8
                mem8[tx + 16] = t1:32
                t1 = 0
                mem8[tx + 17] = t1:32
                mem16[tx + 18] = t1:32
                mem32[tx + 20] = a3:32

                a0 = tx
                a0 += 24
                a1 = 0
                while a1:32 <u a3:32 do
                    t1 = mem8[op_arg0 + a1]
                    mem8[a0 + a1] = t1:32
                    a1:32 += 1
                end
                t1 = 0
                while a1:32 <u t0:32 do
                    mem8[a0 + a1] = t1:32
                    a1:32 += 1
                end
                goto .send_tx
            else
                // SET_CURSOR, SET_MIN_SIZE, ACK_CONFIGURE -> 0
                rv = 0
                goto .done
            end

        .build_send_ev:
            t1 = x11p.X11_REQ_SEND_EVENT
            mem8[tx + 0] = t1:32
            t1 = 0
            mem8[tx + 1] = t1:32
            t1 = 11
            mem16[tx + 2] = t1:32
            t1 = mem32[win + X11Window.root_win]
            mem32[tx + 4] = t1:32
            movi @t1, x11p.X11_EV_SUBSTRUCTURE_REDIRECT_MASK | x11p.X11_EV_SUBSTRUCTURE_NOTIFY_MASK
            mem32[tx + 8] = t1:32
            t1 = x11p.X11_EVENT_CLIENT_MESSAGE
            mem8[tx + 12] = t1:32
            t1 = 32
            mem8[tx + 13] = t1:32
            t1 = 0
            mem16[tx + 14] = t1:32
            t1 = mem32[win + X11Window.wid]
            mem32[tx + 16] = t1:32
            mem32[tx + 20] = t0:32
            a2 = 44

        .send_tx:
            a0 = mem32[win + X11Window.fd]
            a1 = tx
            invoke linux.write_all
            if rv >=s 0 then
                rv = 0
            end
        .done:
        end
        ret
    end

// present_xrgb32(arg0=X11Window*, arg1=u32* xrgb_pixels) -> ret0=0 ok / -err
// Sends width*height XRGB8888/ARGB8888 pixels via PutImage strips or horizontal tiles (<= 14688 B/req).
align 16
present_xrgb32:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, pix @ abi.s1, w @ abi.s2, h @ abi.s3, cur_y @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rows_per: u32, rows: u32, sbytes: u32, cur_x: u32, tile_w: u32, _p0: u32, hdr: u8[24]), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a1 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            pix = a1
            w = mem32[win + X11Window.width]
            h = mem32[win + X11Window.height]
            if w:32 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if h:32 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            cur_y = 0

            if w:32 <=u X11_STRIP_BUF_PIXELS then
                // Full row fits in X11_STRIP_BUF_BYTES: send multi-row strips
                if_arch x86
                    mov eax, X11_STRIP_BUF_PIXELS
                    xor edx, edx
                    div @w:32
                    mov @t0:32, eax
                elseif_arch aarch64
                    mov @t1:32, X11_STRIP_BUF_PIXELS
                    udiv @t0:32, @t1:32, @w:32
                end
                mem32[stack + frame.rows_per] = t0:32
                while cur_y:32 <u h:32 do
                    t0 = mem32[stack + frame.rows_per]
                    t1:32 = h:32
                    t1:32 -= cur_y:32
                    if t0:32 >u t1:32 then
                        t0:32 = t1:32
                    end
                    mem32[stack + frame.rows] = t0:32
                    t1:32 = t0:32
                    t1:32 *= w:32
                    t1:32 <<= 2
                    mem32[stack + frame.sbytes] = t1:32
                    t1:32 += 24
                    t1:32 >>= 2

                    a0 = x11p.X11_REQ_PUT_IMAGE
                    mem8[stack + frame.hdr + 0] = a0:32
                    a0 = x11p.X11_IMAGE_ZPIXMAP
                    mem8[stack + frame.hdr + 1] = a0:32
                    mem16[stack + frame.hdr + 2] = t1:32
                    a0 = mem32[win + X11Window.wid]
                    mem32[stack + frame.hdr + 4] = a0:32
                    a0 = mem32[win + X11Window.gc]
                    mem32[stack + frame.hdr + 8] = a0:32
                    mem16[stack + frame.hdr + 12] = w:32
                    mem16[stack + frame.hdr + 14] = t0:32
                    a0 = 0
                    mem16[stack + frame.hdr + 16] = a0:32
                    mem16[stack + frame.hdr + 18] = cur_y:32
                    mem8[stack + frame.hdr + 20] = a0:32
                    a1 = mem8[win + X11Window.depth]
                    mem8[stack + frame.hdr + 21] = a1:32
                    mem16[stack + frame.hdr + 22] = a0:32

                    a0 = mem32[win + X11Window.fd]
                    addr_stack @a1, frame.hdr
                    a2 = 24
                    invoke linux.write_all
                    if rv <s 0 then
                        goto .done
                    end

                    a0 = mem32[win + X11Window.fd]
                    a1 = pix
                    a2 = mem32[stack + frame.sbytes]
                    invoke linux.write_all
                    if rv <s 0 then
                        goto .done
                    end

                    t0 = mem32[stack + frame.sbytes]
                    pix += t0
                    t0 = mem32[stack + frame.rows]
                    cur_y:32 += t0:32
                end
            else
                // Wide row (> 3672 px): chunk horizontally across sub-row tiles
                while cur_y:32 <u h:32 do
                    t0 = 0
                    mem32[stack + frame.cur_x] = t0:32
                    while t0:32 <u w:32 do
                        t1:32 = w:32
                        t1:32 -= t0:32
                        if t1:32 >u X11_STRIP_BUF_PIXELS then
                            t1 = X11_STRIP_BUF_PIXELS
                        end
                        mem32[stack + frame.tile_w] = t1:32
                        a2:32 = t1:32
                        a2:32 <<= 2
                        mem32[stack + frame.sbytes] = a2:32
                        a2:32 += 24
                        a2:32 >>= 2

                        a0 = x11p.X11_REQ_PUT_IMAGE
                        mem8[stack + frame.hdr + 0] = a0:32
                        a0 = x11p.X11_IMAGE_ZPIXMAP
                        mem8[stack + frame.hdr + 1] = a0:32
                        mem16[stack + frame.hdr + 2] = a2:32
                        a0 = mem32[win + X11Window.wid]
                        mem32[stack + frame.hdr + 4] = a0:32
                        a0 = mem32[win + X11Window.gc]
                        mem32[stack + frame.hdr + 8] = a0:32
                        mem16[stack + frame.hdr + 12] = t1:32
                        a0 = 1
                        mem16[stack + frame.hdr + 14] = a0:32
                        mem16[stack + frame.hdr + 16] = t0:32
                        mem16[stack + frame.hdr + 18] = cur_y:32
                        a0 = 0
                        mem8[stack + frame.hdr + 20] = a0:32
                        a1 = mem8[win + X11Window.depth]
                        mem8[stack + frame.hdr + 21] = a1:32
                        mem16[stack + frame.hdr + 22] = a0:32

                        a0 = mem32[win + X11Window.fd]
                        addr_stack @a1, frame.hdr
                        a2 = 24
                        invoke linux.write_all
                        if rv <s 0 then
                            goto .done
                        end

                        a0 = mem32[win + X11Window.fd]
                        a1 = pix
                        a2 = mem32[stack + frame.sbytes]
                        invoke linux.write_all
                        if rv <s 0 then
                            goto .done
                        end

                        t0 = mem32[stack + frame.sbytes]
                        pix += t0
                        t0 = mem32[stack + frame.cur_x]
                        t1 = mem32[stack + frame.tile_w]
                        t0:32 += t1:32
                        mem32[stack + frame.cur_x] = t0:32
                    end
                    cur_y:32 += 1
                end
            end
            rv = 0
        .done:
        end
        ret
    end

// present_argb32(arg0=X11Window*, arg1=u32* argb_pixels) -> ret0=0 ok / -err
// Sends premultiplied 0xAARRGGBB using win.depth (32 if ALPHA, else root_depth).
align 16
present_argb32:
    do
        goto present_xrgb32
    end

// present_rgba32(arg0=X11Window*, arg1=u32* rgba_pixels) -> ret0=0 ok / -err
// Swizzles RGBA8 (0xAABBGGRR) -> ARGB8888 (if ALPHA) or XRGB8888 (opaque) into strip_buf,
// chunking horizontally for wide rows so strip_buf can NEVER overrun.
align 16
present_rgba32:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, pix @ abi.s1, w @ abi.s2, h @ abi.s3, cur_y @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rows_per: u32, rows: u32, sbytes: u32, cur_x: u32, tile_w: u32, alpha_or: u32, hdr: u8[24]), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a1 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            pix = a1
            w = mem32[win + X11Window.width]
            h = mem32[win + X11Window.height]
            if w:32 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if h:32 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            cur_y = 0

            // alpha_or = 0 if WIN_STATE_ALPHA else 0xff000000
            movi @t0, 0xff000000
            t1 = mem32[win + X11Window.win_state]
            t1:32 &= wl.WIN_STATE_ALPHA
            if t1:32 ~= 0 then
                t0 = 0
            end
            mem32[stack + frame.alpha_or] = t0:32

            if w:32 <=u X11_STRIP_BUF_PIXELS then
                if_arch x86
                    mov eax, X11_STRIP_BUF_PIXELS
                    xor edx, edx
                    div @w:32
                    mov @t0:32, eax
                elseif_arch aarch64
                    mov @t1:32, X11_STRIP_BUF_PIXELS
                    udiv @t0:32, @t1:32, @w:32
                end
                mem32[stack + frame.rows_per] = t0:32
                while cur_y:32 <u h:32 do
                    t0 = mem32[stack + frame.rows_per]
                    t1:32 = h:32
                    t1:32 -= cur_y:32
                    if t0:32 >u t1:32 then
                        t0:32 = t1:32
                    end
                    mem32[stack + frame.rows] = t0:32
                    t1:32 = t0:32
                    t1:32 *= w:32
                    a2:32 = t1:32
                    a2:32 <<= 2
                    mem32[stack + frame.sbytes] = a2:32

                    // Swizzle sbytes bytes from pix -> win.strip_buf
                    a0 = win
                    a0 += X11Window.strip_buf
                    a3 = mem32[stack + frame.alpha_or]
                    a4 = 0
                    while a4:32 <u a2:32 do
                        t1 = mem32[pix + a4]
                        if_arch aarch64
                            rev @t1:32, @t1:32
                            ror @t1:32, @t1:32, 8
                        else
                            bswap @t1:32
                            ror @t1:32, 8
                        end
                        t1:32 |= a3:32
                        mem32[a0 + a4] = t1:32
                        a4:32 += 4
                    end

                    t1:32 = a2:32
                    t1:32 += 24
                    t1:32 >>= 2
                    a0 = x11p.X11_REQ_PUT_IMAGE
                    mem8[stack + frame.hdr + 0] = a0:32
                    a0 = x11p.X11_IMAGE_ZPIXMAP
                    mem8[stack + frame.hdr + 1] = a0:32
                    mem16[stack + frame.hdr + 2] = t1:32
                    a0 = mem32[win + X11Window.wid]
                    mem32[stack + frame.hdr + 4] = a0:32
                    a0 = mem32[win + X11Window.gc]
                    mem32[stack + frame.hdr + 8] = a0:32
                    mem16[stack + frame.hdr + 12] = w:32
                    mem16[stack + frame.hdr + 14] = t0:32
                    a0 = 0
                    mem16[stack + frame.hdr + 16] = a0:32
                    mem16[stack + frame.hdr + 18] = cur_y:32
                    mem8[stack + frame.hdr + 20] = a0:32
                    a1 = mem8[win + X11Window.depth]
                    mem8[stack + frame.hdr + 21] = a1:32
                    mem16[stack + frame.hdr + 22] = a0:32

                    a0 = mem32[win + X11Window.fd]
                    addr_stack @a1, frame.hdr
                    a2 = 24
                    invoke linux.write_all
                    if rv <s 0 then
                        goto .done
                    end

                    a0 = mem32[win + X11Window.fd]
                    a1 = win
                    a1 += X11Window.strip_buf
                    a2 = mem32[stack + frame.sbytes]
                    invoke linux.write_all
                    if rv <s 0 then
                        goto .done
                    end

                    t0 = mem32[stack + frame.sbytes]
                    pix += t0
                    t0 = mem32[stack + frame.rows]
                    cur_y:32 += t0:32
                end
            else
                // Wide row (> 3672 px): tile horizontally into strip_buf
                while cur_y:32 <u h:32 do
                    t0 = 0
                    mem32[stack + frame.cur_x] = t0:32
                    while t0:32 <u w:32 do
                        t1:32 = w:32
                        t1:32 -= t0:32
                        if t1:32 >u X11_STRIP_BUF_PIXELS then
                            t1 = X11_STRIP_BUF_PIXELS
                        end
                        mem32[stack + frame.tile_w] = t1:32
                        a2:32 = t1:32
                        a2:32 <<= 2
                        mem32[stack + frame.sbytes] = a2:32

                        a0 = win
                        a0 += X11Window.strip_buf
                        a3 = mem32[stack + frame.alpha_or]
                        a4 = 0
                        while a4:32 <u a2:32 do
                            t1 = mem32[pix + a4]
                            if_arch aarch64
                                rev @t1:32, @t1:32
                                ror @t1:32, @t1:32, 8
                            else
                                bswap @t1:32
                                ror @t1:32, 8
                            end
                            t1:32 |= a3:32
                            mem32[a0 + a4] = t1:32
                            a4:32 += 4
                        end

                        a2:32 += 24
                        a2:32 >>= 2
                        a0 = x11p.X11_REQ_PUT_IMAGE
                        mem8[stack + frame.hdr + 0] = a0:32
                        a0 = x11p.X11_IMAGE_ZPIXMAP
                        mem8[stack + frame.hdr + 1] = a0:32
                        mem16[stack + frame.hdr + 2] = a2:32
                        a0 = mem32[win + X11Window.wid]
                        mem32[stack + frame.hdr + 4] = a0:32
                        a0 = mem32[win + X11Window.gc]
                        mem32[stack + frame.hdr + 8] = a0:32
                        t1 = mem32[stack + frame.tile_w]
                        mem16[stack + frame.hdr + 12] = t1:32
                        a0 = 1
                        mem16[stack + frame.hdr + 14] = a0:32
                        mem16[stack + frame.hdr + 16] = t0:32
                        mem16[stack + frame.hdr + 18] = cur_y:32
                        a0 = 0
                        mem8[stack + frame.hdr + 20] = a0:32
                        a1 = mem8[win + X11Window.depth]
                        mem8[stack + frame.hdr + 21] = a1:32
                        mem16[stack + frame.hdr + 22] = a0:32

                        a0 = mem32[win + X11Window.fd]
                        addr_stack @a1, frame.hdr
                        a2 = 24
                        invoke linux.write_all
                        if rv <s 0 then
                            goto .done
                        end

                        a0 = mem32[win + X11Window.fd]
                        a1 = win
                        a1 += X11Window.strip_buf
                        a2 = mem32[stack + frame.sbytes]
                        invoke linux.write_all
                        if rv <s 0 then
                            goto .done
                        end

                        t0 = mem32[stack + frame.sbytes]
                        pix += t0
                        t0 = mem32[stack + frame.cur_x]
                        t1 = mem32[stack + frame.tile_w]
                        t0:32 += t1:32
                        mem32[stack + frame.cur_x] = t0:32
                    end
                    cur_y:32 += 1
                end
            end
            rv = 0
        .done:
        end
        ret
    end

// resize(arg0=X11Window*, arg1=new_w, arg2=new_h) -> ret0=0 ok / -err
align 16
resize:
    do
        let win @ abi.arg0, nw @ abi.arg1, nh @ abi.arg2, rv @ abi.ret0, t0 @ abi.t0
        if win == 0 then
            rv = -sys.EINVAL
            ret
        end
        if nw:32 == 0 then
            rv = -sys.EINVAL
            ret
        end
        if nh:32 == 0 then
            rv = -sys.EINVAL
            ret
        end
        movi @t0, 16384
        if nw:32 >u t0:32 then
            rv = -sys.EINVAL
            ret
        end
        if nh:32 >u t0:32 then
            rv = -sys.EINVAL
            ret
        end
        mem32[win + X11Window.width] = nw:32
        mem32[win + X11Window.height] = nh:32
        rv = 0
        ret
    end

// close(arg0=X11Window*) -> ret0=0
align 16
close:
    do
        let a0 @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        let win @ abi.s0
        frame save abi.lr, abi.s0, align 16
            if a0 ~= 0 then
                win = a0
                a0 = mem32[win + X11Window.fd]
                if a0:32 >=s 0 then
                    invoke linux.close
                    t0 = -1
                    mem32[win + X11Window.fd] = t0:32
                end
            end
            rv = 0
        end
        ret
    end

// get_keyboard_mapping(arg0=X11Window*, arg1=first_keycode, arg2=count, arg3=u32* out_syms, arg4=out_cap) -> ret0=syms_per_keycode or -err
align 16
get_keyboard_mapping:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let rv @ abi.ret0, t0 @ abi.t0
        let win @ abi.s0, out_syms @ abi.s1, out_cap @ abi.s2, syms_per @ abi.s3, rem_dw @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(req: u8[8], rx: u8[32], drain: u8[256]), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a3 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a2:32 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a2:32 >u 255 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            t0 = mem32[win + X11Window.fd]
            if t0:32 <s 0 then
                rv = -sys.EINVAL
                goto .done
            end
            out_syms = a3
            out_cap:32 = a4:32

            t0 = x11p.X11_REQ_GET_KEYBOARD_MAPPING
            mem8[stack + frame.req + 0] = t0:32
            t0 = 0
            mem8[stack + frame.req + 1] = t0:32
            t0 = 2
            mem16[stack + frame.req + 2] = t0:32
            mem8[stack + frame.req + 4] = a1:32
            mem8[stack + frame.req + 5] = a2:32
            t0 = 0
            mem16[stack + frame.req + 6] = t0:32

            // If a partial event was buffered in rx_ev, finish and dispatch it first
            t0 = mem32[win + X11Window.rx_len]
            if t0:32 ~= 0 then
                a2 = 32
                a2:32 -= t0:32
                a1 = win
                a1 += X11Window.rx_ev
                a1 += t0
                a0 = mem32[win + X11Window.fd]
                invoke read_exact
                if rv ~= 0 then
                    goto .done
                end
                t0 = 0
                mem32[win + X11Window.rx_len] = t0:32
                a0 = win
                a1 = win
                a1 += X11Window.rx_ev
                invoke _x11_dispatch_ev
            end

            a0 = mem32[win + X11Window.fd]
            addr_stack @a1, frame.req
            a2 = 8
            invoke linux.write_all
            if rv <s 0 then
                goto .done
            end

            while win == win do
                a0 = mem32[win + X11Window.fd]
                addr_stack @a1, frame.rx
                a2 = 32
                invoke read_exact
                if rv ~= 0 then
                    goto .done
                end
                t0 = mem8[stack + frame.rx + 0]
                match t0
                when 1 then
                    break
                when 0 then
                    rv = -sys.EIO
                    goto .done
                else
                    // Queue intervening 32B event into FIFO instead of dropping it
                    a0 = win
                    addr_stack @a1, frame.rx
                    invoke _x11_dispatch_ev
                end
            end

            syms_per = mem8[stack + frame.rx + 1]
            rem_dw = mem32[stack + frame.rx + 4]
            t0:32 = rem_dw:32
            if t0:32 >u out_cap:32 then
                t0:32 = out_cap:32
            end
            rem_dw:32 -= t0:32
            a2:32 = t0:32
            a2:32 <<= 2
            if a2:32 ~= 0 then
                a0 = mem32[win + X11Window.fd]
                a1 = out_syms
                invoke read_exact
                if rv ~= 0 then
                    goto .done
                end
            end

            while rem_dw:32 ~= 0 do
                t0:32 = rem_dw:32
                if t0:32 >u 64 then
                    t0 = 64
                end
                rem_dw:32 -= t0:32
                a2:32 = t0:32
                a2:32 <<= 2
                a0 = mem32[win + X11Window.fd]
                addr_stack @a1, frame.drain
                invoke read_exact
                if rv ~= 0 then
                    goto .done
                end
            end
            rv:32 = syms_per:32
        .done:
        end
        ret
    end

// ============================================================================
// Read-Only Protocol Strings
// ============================================================================

_x11_s_env_xauth: byte "XAUTHORITY=", 0
_x11_s_env_home:  byte "HOME=", 0
_x11_s_dot_xauth: byte "/.Xauthority", 0
x11_s_mit:        byte "MIT-MAGIC-COOKIE-1", 0
_x11_s_wm_class:  byte "kyogre", 0
_x11_s_wm_proto:  byte "WM_PROTOCOLS", 0
_x11_s_wm_del:    byte "WM_DELETE_WINDOW", 0
_x11_s_net_wtype: byte "_NET_WM_WINDOW_TYPE", 0
_x11_s_net_wnorm: byte "_NET_WM_WINDOW_TYPE_NORMAL", 0
_x11_s_net_mr:    byte "_NET_WM_MOVERESIZE", 0
_x11_s_net_state: byte "_NET_WM_STATE", 0
_x11_s_net_max_v: byte "_NET_WM_STATE_MAXIMIZED_VERT", 0
_x11_s_net_max_h: byte "_NET_WM_STATE_MAXIMIZED_HORZ", 0
_x11_s_net_fs:    byte "_NET_WM_STATE_FULLSCREEN", 0
_x11_s_wm_chg:    byte "WM_CHANGE_STATE", 0
_x11_s_motif:     byte "_MOTIF_WM_HINTS", 0
_x11_s_kde_blur:  byte "_KDE_NET_WM_BLUR_BEHIND_REGION", 0
_x11_s_env_disp:  byte "DISPLAY=", 0
_x11_s_x11_pfx:   byte "/tmp/.X11-unix/X"

end
