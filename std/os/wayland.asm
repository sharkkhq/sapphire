// std/os/wayland.asm — Layer 2: Zero-Dependency Native Wayland Wire-Protocol Client (x86-64 & AArch64)
// Dependencies: Layer 0 (abi/linux, abi/wayland), Layer 1 (mem), Layer 2 (os/linux text+ipc).
// Emits 0 bytes on import. Portable `do ... end` (`sysv_x64`, `aapcs64`).
// ZERO libwayland-client, ZERO libc, ZERO hidden globals (caller owns WlWindow & optional LinuxInput).
// Speaks raw AF_UNIX Wayland binary wire protocol + memfd_create + SCM_RIGHTS triple-buffered wl_shm
// + xdg_wm_base toplevel + zxdg_decoration_v1 + wp_cursor_shape_v1 + org_kde_kwin_blur + dmabuf
// + wl_seat hot-plug + wl_keyboard/wl_pointer/keymap + 64-entry InputEvent FIFO. All routines contract-verified!

import "../abi/linux.asm" as sys
import "../abi/wayland.asm" as wl
import "../mem.asm" as mem
import "linux.asm" as linux

if_arch x86
    bits 64
end

WL_RX_BUF_CAP = 8192
WL_RX_FD_CAP  = 8

// Caller-owned Wayland window state (10032 bytes <= 16480B LinuxWindow union budget)
struct WlWindow
    fd:               i32           // +0   Wayland AF_UNIX socket fd (-1 if closed)
    shm_fd:           i32           // +4   memfd_create fd (-1 if closed)
    shm_ptr:          u64           // +8   mmap base of 3x (width*height*4) SHM pool
    shm_size:         u64           // +16  total mapped SHM bytes
    frame_bytes:      u64           // +24  single framebuffer size = width * height * 4
    input_ptr:        u64           // +32  pointer to caller-owned wl.LinuxInput (may be 0)
    width:            u32           // +40
    height:           u32           // +44
    buf_idx:          u32           // +48  active backbuffer index (0..2)
    flags:            u32           // +52  WL_F_* bitmask
    rx_len:           u32           // +56  buffered unread bytes in rx_buf
    decor_name:       u32           // +60  zxdg_decoration_manager_v1 global name
    comp_name:        u32           // +64  global registry names
    shm_name:         u32           // +68
    xdg_name:         u32           // +72
    seat_name:        u32           // +76
    comp_ver:         u32           // +80
    xdg_ver:          u32           // +84
    seat_ver:         u32           // +88
    next_id:          u32           // +92  strictly monotonic Wayland new_id allocator
    seat_id:          u32           // +96  bound wl_seat object id (0 if none)
    kbd_id:           u32           // +100 bound wl_keyboard object id (0 if none)
    ptr_id:           u32           // +104 bound wl_pointer object id (0 if none)
    pool_id:          u32           // +108 active wl_shm_pool object id (0 if none)
    buf0_id:          u32           // +112 active wl_buffer[0] object id
    buf1_id:          u32           // +116 active wl_buffer[1] object id
    btn_serial:       u32           // +120 latest wl_pointer.button serial (for move/resize)
    dmabuf_name:      u32           // +124 zwp_linux_dmabuf_v1 global name
    dmabuf_ver:       u32           // +128 zwp_linux_dmabuf_v1 version (clamped to 3)
    dmabuf_id:        u32           // +132 bound zwp_linux_dmabuf_v1 object id (0 if unavailable)
    tracked_id:       u32[4]        // +136..151 swapchain wl_buffer IDs tracked for wl_buffer.release
    tracked_busy:     u32[4]        // +152..167 1=compositor owns buffer, 0=released/free
    app_id_ptr:       u64           // +168..175 optional cstr app_id (preserved across open)
    buf2_id:          u32           // +176 active wl_buffer[2] object id (triple-buffered SHM)
    buf_busy:         u32[3]        // +180..191 1=compositor owns shm buf[0..2], 0=free
    cfg_flags:        u32           // +192 wl.WIN_CFG_* (preserved across open / open_fd)
    win_state:        u32           // +196 live wl.WIN_STATE_* bitmask
    pending_cfg_ser:  u32           // +200 latest xdg_surface.configure serial
    pending_ack:      u32           // +204 1 if deferred ack_configure pending
    pending_w:        u32           // +208 latest xdg_toplevel.configure width
    pending_h:        u32           // +212 latest xdg_toplevel.configure height
    cursor_name:      u32           // +216 wp_cursor_shape_manager_v1 global name
    cursor_mgr_id:    u32           // +220 bound wp_cursor_shape_manager_v1 id (0 if none)
    cursor_dev_id:    u32           // +224 wp_cursor_shape_device_v1 id (0 if none)
    blur_name:        u32           // +228 org_kde_kwin_blur_manager global name
    blur_mgr_id:      u32           // +232 bound org_kde_kwin_blur_manager id (0 if none)
    blur_id:          u32           // +236 active org_kde_kwin_blur object id (0 if none)
    ptr_enter_ser:    u32           // +240 latest wl_pointer.enter serial
    kbd_mods:         u32           // +244 latest depressed modifier mask
    keymap_fd:        i32           // +248 latest wl_keyboard.keymap memfd (-1 if none)
    keymap_size:      u32           // +252 latest wl_keyboard.keymap byte size
    ev_head:          u32           // +256 InputEvent FIFO read index
    ev_tail:          u32           // +260 InputEvent FIFO write index
    rx_fd_head:       u32           // +264 SCM_RIGHTS fd ring read index
    rx_fd_tail:       u32           // +268 SCM_RIGHTS fd ring write index
    rx_fds:           i32[WL_RX_FD_CAP] // +272..303 received SCM_RIGHTS fds ring
    ev_fifo:          u8[wl.WIN_EV_FIFO_CAP * wl.InputEvent.SIZE] // +304..1839 (1536B)
    rx_buf:           u8[WL_RX_BUF_CAP] // +1840..10031 (8192B)
end
assert WlWindow.SIZE <= 16480
assert WlWindow.app_id_ptr == 168

WL_F_HAS_COMP   = 1 << 0
WL_F_HAS_SHM    = 1 << 1
WL_F_HAS_XDG    = 1 << 2
WL_F_HAS_SEAT   = 1 << 3
WL_F_SYNC_DONE  = 1 << 4
WL_F_CONFIGURED = 1 << 5
WL_F_HAS_KBD    = 1 << 6
WL_F_HAS_PTR    = 1 << 7
WL_F_HAS_DECOR  = 1 << 8
WL_F_HAS_DMABUF = 1 << 9
WL_F_HAS_CURSOR = 1 << 10
WL_F_HAS_BLUR   = 1 << 11

WL_STATE_TL_MASK = wl.WIN_STATE_ACTIVATED | wl.WIN_STATE_MAXIMIZED | wl.WIN_STATE_FULLSCREEN | wl.WIN_STATE_RESIZING | wl.WIN_STATE_TILED_L | wl.WIN_STATE_TILED_R | wl.WIN_STATE_TILED_T | wl.WIN_STATE_TILED_B

// ============================================================================
// Unified Contracts (`sysv_x64`, `aapcs64`)
// ============================================================================

if_arch aarch64
    _WL_SEND_STK    = 224
    _WL_DISP_STK    = 384
    _WL_POLL_STK    = 768
    _WL_OPEN_FD_STK = 1280
    _WL_OPEN_STK    = 1600
    _WL_RESIZE_STK  = 512
    _WL_CHKRES_STK  = 576
    _WL_MOVE_STK    = 320
    _WL_COMMIT_STK  = 352
    _WL_DMA_STK     = 416
    _WL_OP_STK      = 512
    _WL_PRES_STK    = 416
else
    _WL_SEND_STK    = 160
    _WL_DISP_STK    = 256
    _WL_POLL_STK    = 528
    _WL_OPEN_FD_STK = 848
    _WL_OPEN_STK    = 1120
    _WL_RESIZE_STK  = 352
    _WL_CHKRES_STK  = 416
    _WL_MOVE_STK    = 256
    _WL_COMMIT_STK  = 256
    _WL_DMA_STK     = 288
    _WL_OP_STK      = 416
    _WL_PRES_STK    = 320
end

contract env_lookup
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract append_str
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract push_ev
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.ret0, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract send_raw
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_SEND_STK
    stack_net 0
end

contract dispatch_one
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_DISP_STK
    stack_net 0
end

contract poll
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_POLL_STK
    stack_net 0
end

contract pump
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_POLL_STK
    stack_net 0
end

contract open_fd
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_OPEN_FD_STK
    stack_net 0
end

contract open
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_OPEN_STK
    stack_net 0
end

contract resize
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_RESIZE_STK
    stack_net 0
end

contract check_resize
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_CHKRES_STK
    stack_net 0
end

contract start_move
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_MOVE_STK
    stack_net 0
end

contract backbuf_ptr
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract commit_backbuf
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_COMMIT_STK
    stack_net 0
end

contract has_dmabuf
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract create_dmabuf_buffer
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_DMA_STK
    stack_net 0
end

contract destroy_buffer
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_MOVE_STK
    stack_net 0
end

contract present_buffer
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_COMMIT_STK
    stack_net 0
end

contract track_buffer
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract buffer_busy
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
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

contract next_event
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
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

contract take_keymap_fd
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract op
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_OP_STK
    stack_net 0
end

contract present_xrgb32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_PRES_STK
    stack_net 0
end

contract present_argb32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_PRES_STK
    stack_net 0
end

contract present_rgba32
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max _WL_PRES_STK
    stack_net 0
end

contract close
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 64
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
        let envp @ abi.arg0, key @ abi.arg1, rv @ abi.ret0
        let entry @ abi.arg2, kp @ abi.arg3, ep @ abi.arg4
        let c0 @ abi.t0, c1 @ abi.t1
        if envp == 0 then
            rv = 0
            ret
        end
        if key == 0 then
            rv = 0
            ret
        end
        while envp == envp do
            entry = mem64[envp]
            if entry == 0 then
                rv = 0
                ret
            end
            kp = key
            ep = entry
            while envp == envp do
                c0 = mem8[kp]
                if c0:32 == 0 then
                    rv = ep
                    ret
                end
                c1 = mem8[ep]
                if c0:32 ~= c1:32 then
                    break
                end
                kp += 1
                ep += 1
            end
            envp += 8
        end
    end

// append_str(arg0=u8* dst, arg1=cstr) -> ret0=total_bytes_written (4 + padded_len)
align 16
append_str:
    do
        let dst @ abi.arg0, src @ abi.arg1, rv @ abi.ret0
        let len @ abi.arg2, idx @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
        len = 0
        while len:32 <u 120 do
            t0 = mem8[src + len]
            if t0:32 == 0 then
                break
            end
            len:32 += 1
        end
        t0:32 = len:32
        t0:32 += 1
        mem32[dst] = t0:32
        idx = 0
        while idx:32 <u len:32 do
            t0 = mem8[src + idx]
            t1 = dst
            t1 += 4
            mem8[t1 + idx] = t0:32
            idx:32 += 1
        end
        len = 0
        t1 = dst
        t1 += 4
        mem8[t1 + idx] = len:32
        idx:32 += 1
        t0:32 = idx:32
        t0:32 &= 3
        while t0:32 ~= 0 do
            mem8[t1 + idx] = len:32
            idx:32 += 1
            t0:32 = idx:32
            t0:32 &= 3
        end
        rv:32 = idx:32
        rv:32 += 4
        ret
    end

// push_ev(arg0=WlWindow*, arg1=wl.InputEvent*)
align 16
push_ev:
    do
        let win @ abi.arg0, ev @ abi.arg1
        let tail @ abi.arg2, head @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
        tail = mem32[win + WlWindow.ev_tail]
        head = mem32[win + WlWindow.ev_head]
        t0:32 = tail:32
        t0:32 -= head:32
        if t0:32 >=u wl.WIN_EV_FIFO_CAP then
            head:32 = tail:32
            head:32 -= wl.WIN_EV_FIFO_CAP - 1
            mem32[win + WlWindow.ev_head] = head:32
        end
        t0:32 = tail:32
        t0:32 &= wl.WIN_EV_FIFO_MASK
        t1:32 = t0:32
        t1:32 <<= 1
        t0:32 += t1:32
        t0 <<= 3
        t0 += win
        t0 += WlWindow.ev_fifo
        t1 = mem64[ev + 0]
        mem64[t0 + 0] = t1
        t1 = mem64[ev + 8]
        mem64[t0 + 8] = t1
        t1 = mem64[ev + 16]
        mem64[t0 + 16] = t1
        tail:32 += 1
        mem32[win + WlWindow.ev_tail] = tail:32
        ret
    end

// send_raw(arg0=sock_fd, arg1=buf, arg2=len, arg3=opt_fd_or_neg1) -> ret0=0 ok / -err
align 16
send_raw:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0
        let sfd @ abi.s0, ptr @ abi.s1, rem @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(iov: sys.Iovec, msg: sys.Msghdr, cmsg: sys.CmsghdrFd), align 16
            sfd:32 = a0:32
            ptr = a1
            rem = a2
            mem32[stack + frame.cmsg + sys.CmsghdrFd.fd] = a3:32
            rv = 0
            while rem ~= 0 do
                mem64[stack + frame.iov + sys.Iovec.iov_base] = ptr
                mem64[stack + frame.iov + sys.Iovec.iov_len] = rem
                t0 = 0
                mem64[stack + frame.msg + sys.Msghdr.msg_name] = t0
                mem32[stack + frame.msg + sys.Msghdr.msg_namelen] = t0:32
                addr_stack @t0, frame.iov
                mem64[stack + frame.msg + sys.Msghdr.msg_iov] = t0
                t0 = 1
                mem64[stack + frame.msg + sys.Msghdr.msg_iovlen] = t0
                t0 = 0
                mem64[stack + frame.msg + sys.Msghdr.msg_control] = t0
                mem64[stack + frame.msg + sys.Msghdr.msg_controllen] = t0
                mem32[stack + frame.msg + sys.Msghdr.msg_flags] = t0:32

                t0 = mem32[stack + frame.cmsg + sys.CmsghdrFd.fd]
                if t0:32 >=s 0 then
                    t0 = sys.CMSG_LEN_FD
                    mem64[stack + frame.cmsg + sys.CmsghdrFd.cmsg_len] = t0
                    t0 = sys.SOL_SOCKET
                    mem32[stack + frame.cmsg + sys.CmsghdrFd.cmsg_level] = t0:32
                    t0 = sys.SCM_RIGHTS
                    mem32[stack + frame.cmsg + sys.CmsghdrFd.cmsg_type] = t0:32
                    addr_stack @t0, frame.cmsg
                    mem64[stack + frame.msg + sys.Msghdr.msg_control] = t0
                    t0 = sys.CMSG_SPACE_FD
                    mem64[stack + frame.msg + sys.Msghdr.msg_controllen] = t0
                end

                a0:32 = sfd:32
                addr_stack @a1, frame.msg
                a2 = sys.MSG_NOSIGNAL
                invoke linux.sendmsg
                if rv >s 0 then
                    t0 = -1
                    mem32[stack + frame.cmsg + sys.CmsghdrFd.fd] = t0:32
                    ptr += rv
                    rem -= rv
                    rv = 0
                else
                    t0 = -sys.EINTR
                    if rv == t0 then
                        continue
                    end
                    t0 = -sys.EAGAIN
                    if rv == t0 then
                        continue
                    end
                    break
                end
            end
        end
        ret
    end

// dispatch_one(arg0=WlWindow*, arg1=u8* msg_ptr, arg2=msg_size) -> ret0=0 ok / -err
align 16
dispatch_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, msg @ abi.s1, u2 @ abi.s2, u3 @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(tx: u32[8]), align 16
            win = a0
            msg = a1
            t0 = mem32[msg + 0]            // obj_id
            t1 = mem32[msg + 4]
            t1:32 &= 0xffff                // opcode
            rv = 0

            match t0
            when wl.WL_ID_DISPLAY then
                // 0. wl_display.error(object_id, code, message) [obj=1, op=0]
                if t1:32 == 0 then
                    if a2:32 >=u 20 then
                        t0 = mem32[msg + 16]
                        if t0:32 ~= 0 then
                            t0:32 -= 1
                            a3:32 = a2:32
                            a3:32 -= 20
                            if t0:32 >u a3:32 then
                                t0:32 = a3:32
                            end
                            a0 = 2
                            a1 = msg
                            a1 += 20
                            a2:32 = t0:32
                            invoke linux.write_all
                        end
                    end
                    rv = -sys.EPIPE
                end

            when wl.WL_ID_REGISTRY then
                // 1. wl_registry.global(name, interface_str, version)
                if t1:32 == 0 then
                    if a2:32 >=u 20 then
                        u2 = mem32[msg + 8]        // name
                        t1 = mem32[msg + 12]       // str_len (includes NUL)
                        if t1:32 ~= 0 then
                            t0:32 = t1:32
                            t0:32 += 3
                            t0:32 &= -4
                            t0:32 += 16
                            a3:32 = t0:32
                            a3:32 += 4
                            if a3:32 <=u a2:32 then
                                u3 = mem32[msg + t0]   // version
                                match t1
                                when 14 then
                                    a0 = msg
                                    a0 += 16
                                    addr.near @a1, wl_s_comp
                                    a2 = 14
                                    invoke mem.eq
                                    if rv ~= 0 then
                                        mem32[win + WlWindow.comp_name] = u2:32
                                        if u3:32 >u 4 then
                                            u3 = 4
                                        end
                                        mem32[win + WlWindow.comp_ver] = u3:32
                                        t0 = mem32[win + WlWindow.flags]
                                        t0:32 |= WL_F_HAS_COMP
                                        mem32[win + WlWindow.flags] = t0:32
                                    end
                                when 7 then
                                    a0 = msg
                                    a0 += 16
                                    addr.near @a1, wl_s_shm
                                    a2 = 7
                                    invoke mem.eq
                                    if rv ~= 0 then
                                        mem32[win + WlWindow.shm_name] = u2:32
                                        t0 = mem32[win + WlWindow.flags]
                                        t0:32 |= WL_F_HAS_SHM
                                        mem32[win + WlWindow.flags] = t0:32
                                    end
                                when 12 then
                                    a0 = msg
                                    a0 += 16
                                    addr.near @a1, wl_s_xdg
                                    a2 = 12
                                    invoke mem.eq
                                    if rv ~= 0 then
                                        mem32[win + WlWindow.xdg_name] = u2:32
                                        if u3:32 >u 2 then
                                            u3 = 2
                                        end
                                        mem32[win + WlWindow.xdg_ver] = u3:32
                                        t0 = mem32[win + WlWindow.flags]
                                        t0:32 |= WL_F_HAS_XDG
                                        mem32[win + WlWindow.flags] = t0:32
                                    end
                                when 8 then
                                    a0 = msg
                                    a0 += 16
                                    addr.near @a1, wl_s_seat
                                    a2 = 8
                                    invoke mem.eq
                                    if rv ~= 0 then
                                        mem32[win + WlWindow.seat_name] = u2:32
                                        if u3:32 >u 5 then
                                            u3 = 5
                                        end
                                        mem32[win + WlWindow.seat_ver] = u3:32
                                        t0 = mem32[win + WlWindow.flags]
                                        t0:32 |= WL_F_HAS_SEAT
                                        mem32[win + WlWindow.flags] = t0:32
                                    end
                                when 27 then
                                    // Both "zxdg_decoration_manager_v1" and "wp_cursor_shape_manager_v1" are 27 bytes
                                    a0 = msg
                                    a0 += 16
                                    addr.near @a1, wl_s_decor
                                    a2 = 27
                                    invoke mem.eq
                                    if rv ~= 0 then
                                        mem32[win + WlWindow.decor_name] = u2:32
                                        t0 = mem32[win + WlWindow.flags]
                                        t0:32 |= WL_F_HAS_DECOR
                                        mem32[win + WlWindow.flags] = t0:32
                                    else
                                        a0 = msg
                                        a0 += 16
                                        addr.near @a1, wl_s_cursor
                                        a2 = 27
                                        invoke mem.eq
                                        if rv ~= 0 then
                                            mem32[win + WlWindow.cursor_name] = u2:32
                                            t0 = mem32[win + WlWindow.flags]
                                            t0:32 |= WL_F_HAS_CURSOR
                                            mem32[win + WlWindow.flags] = t0:32
                                        end
                                    end
                                when 26 then
                                    // "org_kde_kwin_blur_manager" (26 bytes including NUL)
                                    a0 = msg
                                    a0 += 16
                                    addr.near @a1, wl_s_blur
                                    a2 = 26
                                    invoke mem.eq
                                    if rv ~= 0 then
                                        mem32[win + WlWindow.blur_name] = u2:32
                                        t0 = mem32[win + WlWindow.flags]
                                        t0:32 |= WL_F_HAS_BLUR
                                        mem32[win + WlWindow.flags] = t0:32
                                    end
                                when 20 then
                                    if u3:32 >=u 2 then
                                        a0 = msg
                                        a0 += 16
                                        addr.near @a1, wl_s_dmabuf
                                        a2 = 20
                                        invoke mem.eq
                                        if rv ~= 0 then
                                            mem32[win + WlWindow.dmabuf_name] = u2:32
                                            if u3:32 >u 3 then
                                                u3 = 3
                                            end
                                            mem32[win + WlWindow.dmabuf_ver] = u3:32
                                            t0 = mem32[win + WlWindow.flags]
                                            t0:32 |= WL_F_HAS_DMABUF
                                            mem32[win + WlWindow.flags] = t0:32
                                        end
                                    end
                                end
                                rv = 0
                            end
                        end
                    end
                end

            when wl.WL_ID_SYNC_CB then
                // 2. wl_callback.done (id 3)
                t0 = mem32[win + WlWindow.flags]
                t0:32 |= WL_F_SYNC_DONE
                mem32[win + WlWindow.flags] = t0:32

            when wl.WL_ID_XDG_WM then
                // 3. xdg_wm_base.ping(serial) -> pong(serial)
                if t1:32 == 0 then
                    if a2:32 >=u 12 then
                        t0 = wl.WL_ID_XDG_WM
                        mem32[stack + frame.tx + 0] = t0:32
                        movi @t0, (12 << 16) | wl.XDG_WM_BASE_REQ_PONG
                        mem32[stack + frame.tx + 4] = t0:32
                        t0 = mem32[msg + 8]
                        mem32[stack + frame.tx + 8] = t0:32
                        a0 = mem32[win + WlWindow.fd]
                        addr_stack @a1, frame.tx
                        a2 = 12
                        a3 = -1
                        invoke send_raw
                    end
                end

            when wl.WL_ID_XDG_SURF then
                // 4. xdg_surface.configure(serial) -> immediate or deferred ack_configure
                if t1:32 == 0 then
                    if a2:32 >=u 12 then
                        t0 = mem32[msg + 8]
                        mem32[win + WlWindow.pending_cfg_ser] = t0:32
                        t1 = mem32[win + WlWindow.flags]
                        t1:32 |= WL_F_CONFIGURED
                        mem32[win + WlWindow.flags] = t1:32
                        t1 = mem32[win + WlWindow.cfg_flags]
                        t1:32 &= wl.WIN_CFG_DEFERRED_ACK
                        if t1:32 ~= 0 then
                            t1 = 1
                            mem32[win + WlWindow.pending_ack] = t1:32
                        else
                            mem32[stack + frame.tx + 8] = t0:32
                            t0 = wl.WL_ID_XDG_SURF
                            mem32[stack + frame.tx + 0] = t0:32
                            movi @t0, (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
                            mem32[stack + frame.tx + 4] = t0:32
                            a0 = mem32[win + WlWindow.fd]
                            addr_stack @a1, frame.tx
                            a2 = 12
                            a3 = -1
                            invoke send_raw
                        end
                    end
                end

            when wl.WL_ID_TOPLEVEL then
                // 5. xdg_toplevel.close() / xdg_toplevel.configure(w, h, states_array)
                match t1
                when wl.XDG_TOPLEVEL_EV_CLOSE then
                    t0 = mem64[win + WlWindow.input_ptr]
                    if t0 ~= 0 then
                        t1 = 1
                        mem32[t0 + wl.LinuxInput.quit_req] = t1:32
                    end
                    t0 = wl.WIN_EV_CLOSE
                    mem32[stack + frame.tx + wl.InputEvent.type] = t0:32
                    t0 = 0
                    mem32[stack + frame.tx + wl.InputEvent.code] = t0:32
                    mem32[stack + frame.tx + wl.InputEvent.val] = t0:32
                    mem32[stack + frame.tx + wl.InputEvent.aux] = t0:32
                    mem32[stack + frame.tx + wl.InputEvent.mods] = t0:32
                    mem32[stack + frame.tx + wl.InputEvent.time] = t0:32
                    a0 = win
                    addr_stack @a1, frame.tx
                    invoke push_ev
                    rv = 0

                when 0 then
                    if a2:32 >=u 16 then
                        u2 = mem32[win + WlWindow.win_state]
                        movi @t0, 0xffffffff ^ WL_STATE_TL_MASK
                        u2:32 &= t0:32
                        if a2:32 >=u 20 then
                            t0 = mem32[msg + 16]        // array byte len
                            a3:32 = a2:32
                            a3:32 -= 20
                            if t0:32 >u a3:32 then
                                t0:32 = a3:32
                            end
                            t0:32 >>= 2                 // u32 count
                            a3 = 0
                            while a3:32 <u t0:32 do
                                t1 = a3
                                t1 <<= 2
                                t1 += msg
                                t1 = mem32[t1 + 20]
                                match t1
                                when wl.XDG_TOPLEVEL_STATE_MAXIMIZED then
                                    u2:32 |= wl.WIN_STATE_MAXIMIZED
                                when wl.XDG_TOPLEVEL_STATE_FULLSCREEN then
                                    u2:32 |= wl.WIN_STATE_FULLSCREEN
                                when wl.XDG_TOPLEVEL_STATE_RESIZING then
                                    u2:32 |= wl.WIN_STATE_RESIZING
                                when wl.XDG_TOPLEVEL_STATE_ACTIVATED then
                                    u2:32 |= wl.WIN_STATE_ACTIVATED
                                when wl.XDG_TOPLEVEL_STATE_TILED_LEFT then
                                    u2:32 |= wl.WIN_STATE_TILED_L
                                when wl.XDG_TOPLEVEL_STATE_TILED_RIGHT then
                                    u2:32 |= wl.WIN_STATE_TILED_R
                                when wl.XDG_TOPLEVEL_STATE_TILED_TOP then
                                    u2:32 |= wl.WIN_STATE_TILED_T
                                when wl.XDG_TOPLEVEL_STATE_TILED_BOTTOM then
                                    u2:32 |= wl.WIN_STATE_TILED_B
                                end
                                a3:32 += 1
                            end
                        end
                        mem32[win + WlWindow.win_state] = u2:32
                        t0 = mem32[msg + 8]             // suggested width
                        t1 = mem32[msg + 12]            // suggested height
                        if t0:32 ~= 0 then
                            if t1:32 ~= 0 then
                                mem32[win + WlWindow.pending_w] = t0:32
                                mem32[win + WlWindow.pending_h] = t1:32
                                a3 = mem64[win + WlWindow.input_ptr]
                                if a3 ~= 0 then
                                    mem32[a3 + wl.LinuxInput.client_w] = t0:32
                                    mem32[a3 + wl.LinuxInput.client_h] = t1:32
                                    a0 = 1
                                    mem32[a3 + wl.LinuxInput.resized] = a0:32
                                end
                            end
                        end
                        a0 = wl.WIN_EV_CONFIGURE
                        mem32[stack + frame.tx + wl.InputEvent.type] = a0:32
                        mem32[stack + frame.tx + wl.InputEvent.code] = u2:32
                        mem32[stack + frame.tx + wl.InputEvent.val] = t0:32
                        mem32[stack + frame.tx + wl.InputEvent.aux] = t1:32
                        a0 = mem32[win + WlWindow.kbd_mods]
                        mem32[stack + frame.tx + wl.InputEvent.mods] = a0:32
                        a0 = 0
                        mem32[stack + frame.tx + wl.InputEvent.time] = a0:32
                        a0 = win
                        addr_stack @a1, frame.tx
                        invoke push_ev
                        rv = 0
                    end
                end

            else
                // Dynamic object IDs: seat_id, kbd_id, ptr_id, or wl_buffer.release
                a3 = mem32[win + WlWindow.seat_id]
                if a3:32 ~= 0 then
                    if t0:32 == a3:32 then
                        // 6. wl_seat.capabilities(caps) -> hot-plug keyboard, pointer, cursor_shape_device
                        if t1:32 == 0 then
                            if a2:32 >=u 12 then
                                u2 = mem32[msg + 8]     // caps
                                // Keyboard add/remove
                                t0:32 = u2:32
                                t0:32 &= wl.WL_SEAT_CAP_KEYBOARD
                                if t0:32 ~= 0 then
                                    t0 = mem32[win + WlWindow.kbd_id]
                                    if t0:32 == 0 then
                                        t0 = mem32[win + WlWindow.flags]
                                        t0:32 |= WL_F_HAS_KBD
                                        mem32[win + WlWindow.flags] = t0:32
                                        t0 = mem32[win + WlWindow.next_id]
                                        mem32[win + WlWindow.kbd_id] = t0:32
                                        t1:32 = t0:32
                                        t1:32 += 1
                                        mem32[win + WlWindow.next_id] = t1:32
                                        t1 = mem32[win + WlWindow.seat_id]
                                        mem32[stack + frame.tx + 0] = t1:32
                                        movi @t1, (12 << 16) | wl.WL_SEAT_REQ_GET_KEYBOARD
                                        mem32[stack + frame.tx + 4] = t1:32
                                        mem32[stack + frame.tx + 8] = t0:32
                                        a0 = mem32[win + WlWindow.fd]
                                        addr_stack @a1, frame.tx
                                        a2 = 12
                                        a3 = -1
                                        invoke send_raw
                                    end
                                else
                                    u3 = mem32[win + WlWindow.kbd_id]
                                    if u3:32 ~= 0 then
                                        t0 = 0
                                        mem32[win + WlWindow.kbd_id] = t0:32
                                        t0 = mem32[win + WlWindow.flags]
                                        t0:32 &= ~WL_F_HAS_KBD
                                        mem32[win + WlWindow.flags] = t0:32
                                        t0 = mem32[win + WlWindow.win_state]
                                        t0:32 &= ~wl.WIN_STATE_FOCUSED
                                        mem32[win + WlWindow.win_state] = t0:32
                                        t0 = mem32[win + WlWindow.seat_ver]
                                        if t0:32 >=u 3 then
                                            mem32[stack + frame.tx + 0] = u3:32
                                            movi @t0, (8 << 16) | wl.WL_KEYBOARD_REQ_RELEASE
                                            mem32[stack + frame.tx + 4] = t0:32
                                            a0 = mem32[win + WlWindow.fd]
                                            addr_stack @a1, frame.tx
                                            a2 = 8
                                            a3 = -1
                                            invoke send_raw
                                        end
                                        a0 = mem64[win + WlWindow.input_ptr]
                                        if a0 ~= 0 then
                                            a0 += wl.LinuxInput.key_down
                                            a1 = 256
                                            invoke mem.zero
                                        end
                                    end
                                end

                                // Pointer add/remove
                                t0:32 = u2:32
                                t0:32 &= wl.WL_SEAT_CAP_POINTER
                                if t0:32 ~= 0 then
                                    t0 = mem32[win + WlWindow.ptr_id]
                                    if t0:32 == 0 then
                                        t0 = mem32[win + WlWindow.flags]
                                        t0:32 |= WL_F_HAS_PTR
                                        mem32[win + WlWindow.flags] = t0:32
                                        t0 = mem32[win + WlWindow.next_id]
                                        mem32[win + WlWindow.ptr_id] = t0:32
                                        t1:32 = t0:32
                                        t1:32 += 1
                                        mem32[win + WlWindow.next_id] = t1:32
                                        t1 = mem32[win + WlWindow.seat_id]
                                        mem32[stack + frame.tx + 0] = t1:32
                                        movi @t1, (12 << 16) | wl.WL_SEAT_REQ_GET_POINTER
                                        mem32[stack + frame.tx + 4] = t1:32
                                        mem32[stack + frame.tx + 8] = t0:32
                                        a2 = 12
                                        // Also create wp_cursor_shape_device_v1 if cursor_mgr_id bound
                                        t1 = mem32[win + WlWindow.cursor_mgr_id]
                                        if t1:32 ~= 0 then
                                            u3 = mem32[win + WlWindow.next_id]
                                            mem32[win + WlWindow.cursor_dev_id] = u3:32
                                            a3:32 = u3:32
                                            a3:32 += 1
                                            mem32[win + WlWindow.next_id] = a3:32
                                            mem32[stack + frame.tx + 12] = t1:32
                                            movi @a3, (16 << 16) | wl.WP_CURSOR_SHAPE_MGR_REQ_GET_POINTER
                                            mem32[stack + frame.tx + 16] = a3:32
                                            mem32[stack + frame.tx + 20] = u3:32
                                            mem32[stack + frame.tx + 24] = t0:32
                                            a2 = 28
                                        end
                                        a0 = mem32[win + WlWindow.fd]
                                        addr_stack @a1, frame.tx
                                        a3 = -1
                                        invoke send_raw
                                        goto .done
                                    end
                                    rv = 0
                                    goto .done
                                else
                                    u3 = mem32[win + WlWindow.ptr_id]
                                    if u3:32 ~= 0 then
                                        t0 = 0
                                        mem32[win + WlWindow.ptr_id] = t0:32
                                        t0 = mem32[win + WlWindow.flags]
                                        t0:32 &= ~WL_F_HAS_PTR
                                        mem32[win + WlWindow.flags] = t0:32
                                        t0 = mem64[win + WlWindow.input_ptr]
                                        if t0 ~= 0 then
                                            t1 = 0
                                            mem32[t0 + wl.LinuxInput.mouse_buttons] = t1:32
                                        end
                                        a2 = 0
                                        t0 = mem32[win + WlWindow.cursor_dev_id]
                                        if t0:32 ~= 0 then
                                            t1 = 0
                                            mem32[win + WlWindow.cursor_dev_id] = t1:32
                                            mem32[stack + frame.tx + 0] = t0:32
                                            movi @t1, (8 << 16) | wl.WP_CURSOR_SHAPE_DEV_REQ_DESTROY
                                            mem32[stack + frame.tx + 4] = t1:32
                                            a2 = 8
                                        end
                                        t0 = mem32[win + WlWindow.seat_ver]
                                        if t0:32 >=u 3 then
                                            addr_stack @t1, frame.tx
                                            t1 += a2
                                            mem32[t1 + 0] = u3:32
                                            movi @t0, (8 << 16) | wl.WL_POINTER_REQ_RELEASE
                                            mem32[t1 + 4] = t0:32
                                            a2:32 += 8
                                        end
                                        if a2:32 ~= 0 then
                                            a0 = mem32[win + WlWindow.fd]
                                            addr_stack @a1, frame.tx
                                            a3 = -1
                                            invoke send_raw
                                            goto .done
                                        end
                                    end
                                    rv = 0
                                    goto .done
                                end
                            end
                        end
                        goto .done
                    end
                end

                // 7. wl_keyboard events: keymap(0), enter(1), leave(2), key(3), modifiers(4), repeat_info(5)
                a3 = mem32[win + WlWindow.kbd_id]
                if a3:32 ~= 0 then
                    if t0:32 == a3:32 then
                        match t1
                        when wl.WL_KEYBOARD_EV_KEY then
                            if a2:32 >=u 24 then
                                u2 = mem32[msg + 12]        // time
                                t0 = mem32[msg + 16]        // key (evdev)
                                t1 = mem32[msg + 20]        // state (0=up, 1=down)
                                a3 = mem64[win + WlWindow.input_ptr]
                                if a3 ~= 0 then
                                    a0:32 = t0:32
                                    a0:32 &= 0xff
                                    a1 = a3
                                    a1 += wl.LinuxInput.key_down
                                    u3 = mem8[a1 + a0]
                                    if t1:32 ~= 0 then
                                        u3:32 |= 3
                                        mem8[a1 + a0] = u3:32
                                        if a0:32 == wl.LINUX_KEY_ESC then
                                            u3 = mem32[win + WlWindow.cfg_flags]
                                            u3:32 &= wl.WIN_CFG_NO_ESC_QUIT
                                            if u3:32 == 0 then
                                                u3 = 1
                                                mem32[a3 + wl.LinuxInput.quit_req] = u3:32
                                            end
                                        end
                                    else
                                        u3:32 &= 2
                                        mem8[a1 + a0] = u3:32
                                    end
                                end
                                a0 = wl.WIN_EV_KEY
                                mem32[stack + frame.tx + wl.InputEvent.type] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.code] = t0:32
                                mem32[stack + frame.tx + wl.InputEvent.val] = t1:32
                                a0 = 0
                                mem32[stack + frame.tx + wl.InputEvent.aux] = a0:32
                                a0 = mem32[win + WlWindow.kbd_mods]
                                mem32[stack + frame.tx + wl.InputEvent.mods] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.time] = u2:32
                                a0 = win
                                addr_stack @a1, frame.tx
                                invoke push_ev
                            end

                        when 0 then
                            // WL_KEYBOARD_EV_KEYMAP = 0
                            if a2:32 >=u 16 then
                                u2 = -1
                                t0 = mem32[win + WlWindow.rx_fd_head]
                                t1 = mem32[win + WlWindow.rx_fd_tail]
                                if t0:32 ~= t1:32 then
                                    a3:32 = t0:32
                                    a3:32 &= WL_RX_FD_CAP - 1
                                    a3 <<= 2
                                    a3 += win
                                    u2 = mem32[a3 + WlWindow.rx_fds]
                                    t0:32 += 1
                                    mem32[win + WlWindow.rx_fd_head] = t0:32
                                end
                                a0 = mem32[win + WlWindow.keymap_fd]
                                if a0:32 >=s 0 then
                                    invoke linux.close
                                end
                                mem32[win + WlWindow.keymap_fd] = u2:32
                                t0 = mem32[msg + 8]         // format
                                t1 = mem32[msg + 12]        // size
                                mem32[win + WlWindow.keymap_size] = t1:32
                                a0 = wl.WIN_EV_KEYMAP
                                mem32[stack + frame.tx + wl.InputEvent.type] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.code] = t0:32
                                mem32[stack + frame.tx + wl.InputEvent.val] = t1:32
                                a0 = 0
                                mem32[stack + frame.tx + wl.InputEvent.aux] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.mods] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.time] = a0:32
                                a0 = win
                                addr_stack @a1, frame.tx
                                invoke push_ev
                            end

                        when wl.WL_KEYBOARD_EV_ENTER then
                            if a2:32 >=u 16 then
                                t0 = mem32[win + WlWindow.win_state]
                                t0:32 |= wl.WIN_STATE_FOCUSED
                                mem32[win + WlWindow.win_state] = t0:32
                                t0 = mem32[msg + 8]         // serial
                                a0 = wl.WIN_EV_FOCUS
                                mem32[stack + frame.tx + wl.InputEvent.type] = a0:32
                                a0 = 0
                                mem32[stack + frame.tx + wl.InputEvent.code] = a0:32
                                a1 = 1
                                mem32[stack + frame.tx + wl.InputEvent.val] = a1:32
                                mem32[stack + frame.tx + wl.InputEvent.aux] = a0:32
                                a0 = mem32[win + WlWindow.kbd_mods]
                                mem32[stack + frame.tx + wl.InputEvent.mods] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.time] = t0:32
                                a0 = win
                                addr_stack @a1, frame.tx
                                invoke push_ev
                            end

                        when wl.WL_KEYBOARD_EV_LEAVE then
                            if a2:32 >=u 16 then
                                t0 = mem32[win + WlWindow.win_state]
                                t0:32 &= ~wl.WIN_STATE_FOCUSED
                                mem32[win + WlWindow.win_state] = t0:32
                                a0 = mem64[win + WlWindow.input_ptr]
                                if a0 ~= 0 then
                                    a0 += wl.LinuxInput.key_down
                                    a1 = 256
                                    invoke mem.zero
                                end
                                t0 = mem32[msg + 8]         // serial
                                a0 = wl.WIN_EV_FOCUS
                                mem32[stack + frame.tx + wl.InputEvent.type] = a0:32
                                a0 = 0
                                mem32[stack + frame.tx + wl.InputEvent.code] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.val] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.aux] = a0:32
                                a0 = mem32[win + WlWindow.kbd_mods]
                                mem32[stack + frame.tx + wl.InputEvent.mods] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.time] = t0:32
                                a0 = win
                                addr_stack @a1, frame.tx
                                invoke push_ev
                            end

                        when wl.WL_KEYBOARD_EV_MODIFIERS then
                            if a2:32 >=u 28 then
                                t0 = mem32[msg + 12]        // depressed
                                mem32[win + WlWindow.kbd_mods] = t0:32
                                a0 = wl.WIN_EV_MODIFIERS
                                mem32[stack + frame.tx + wl.InputEvent.type] = a0:32
                                a0 = mem32[msg + 16]        // latched
                                mem32[stack + frame.tx + wl.InputEvent.code] = a0:32
                                a0 = mem32[msg + 20]        // locked
                                mem32[stack + frame.tx + wl.InputEvent.val] = a0:32
                                a0 = mem32[msg + 24]        // group
                                mem32[stack + frame.tx + wl.InputEvent.aux] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.mods] = t0:32
                                a0 = mem32[msg + 8]         // serial
                                mem32[stack + frame.tx + wl.InputEvent.time] = a0:32
                                a0 = win
                                addr_stack @a1, frame.tx
                                invoke push_ev
                            end

                        when wl.WL_KEYBOARD_EV_REPEAT_INFO then
                            if a2:32 >=u 16 then
                                a0 = wl.WIN_EV_REPEAT_INFO
                                mem32[stack + frame.tx + wl.InputEvent.type] = a0:32
                                a0 = 0
                                mem32[stack + frame.tx + wl.InputEvent.code] = a0:32
                                t0 = mem32[msg + 8]         // rate
                                mem32[stack + frame.tx + wl.InputEvent.val] = t0:32
                                t0 = mem32[msg + 12]        // delay
                                mem32[stack + frame.tx + wl.InputEvent.aux] = t0:32
                                mem32[stack + frame.tx + wl.InputEvent.mods] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.time] = a0:32
                                a0 = win
                                addr_stack @a1, frame.tx
                                invoke push_ev
                            end
                        end
                        rv = 0
                        goto .done
                    end
                end

                // 8. wl_pointer events: enter(0), leave(1), motion(2), button(3), axis(4)
                a3 = mem32[win + WlWindow.ptr_id]
                if a3:32 ~= 0 then
                    if t0:32 == a3:32 then
                        match t1
                        when wl.WL_POINTER_EV_MOTION then
                            if a2:32 >=u 20 then
                                t0 = mem32[msg + 12]
                                t0:32 >>>= 8
                                t1 = mem32[msg + 16]
                                t1:32 >>>= 8
                                a3 = mem64[win + WlWindow.input_ptr]
                                if a3 ~= 0 then
                                    mem32[a3 + wl.LinuxInput.mouse_x] = t0:32
                                    mem32[a3 + wl.LinuxInput.mouse_y] = t1:32
                                end
                                a0 = wl.WIN_EV_MOTION
                                mem32[stack + frame.tx + wl.InputEvent.type] = a0:32
                                a0 = 0
                                mem32[stack + frame.tx + wl.InputEvent.code] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.val] = t0:32
                                mem32[stack + frame.tx + wl.InputEvent.aux] = t1:32
                                a0 = mem32[win + WlWindow.kbd_mods]
                                mem32[stack + frame.tx + wl.InputEvent.mods] = a0:32
                                a0 = mem32[msg + 8]         // time
                                mem32[stack + frame.tx + wl.InputEvent.time] = a0:32
                                a0 = win
                                addr_stack @a1, frame.tx
                                invoke push_ev
                            end

                        when 0 then
                            // WL_POINTER_EV_ENTER = 0
                            if a2:32 >=u 24 then
                                u2 = mem32[msg + 8]         // serial
                                mem32[win + WlWindow.ptr_enter_ser] = u2:32
                                t0 = mem32[msg + 16]
                                t0:32 >>>= 8
                                t1 = mem32[msg + 20]
                                t1:32 >>>= 8
                                a3 = mem64[win + WlWindow.input_ptr]
                                if a3 ~= 0 then
                                    mem32[a3 + wl.LinuxInput.mouse_x] = t0:32
                                    mem32[a3 + wl.LinuxInput.mouse_y] = t1:32
                                end
                                a0 = wl.WIN_EV_ENTER
                                mem32[stack + frame.tx + wl.InputEvent.type] = a0:32
                                a0 = 0
                                mem32[stack + frame.tx + wl.InputEvent.code] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.val] = t0:32
                                mem32[stack + frame.tx + wl.InputEvent.aux] = t1:32
                                a0 = mem32[win + WlWindow.kbd_mods]
                                mem32[stack + frame.tx + wl.InputEvent.mods] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.time] = u2:32
                                a0 = win
                                addr_stack @a1, frame.tx
                                invoke push_ev
                            end

                        when wl.WL_POINTER_EV_LEAVE then
                            if a2:32 >=u 16 then
                                t0 = mem32[msg + 8]         // serial
                                a0 = wl.WIN_EV_LEAVE
                                mem32[stack + frame.tx + wl.InputEvent.type] = a0:32
                                a0 = 0
                                mem32[stack + frame.tx + wl.InputEvent.code] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.val] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.aux] = a0:32
                                a0 = mem32[win + WlWindow.kbd_mods]
                                mem32[stack + frame.tx + wl.InputEvent.mods] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.time] = t0:32
                                a0 = win
                                addr_stack @a1, frame.tx
                                invoke push_ev
                            end

                        when wl.WL_POINTER_EV_BUTTON then
                            if a2:32 >=u 24 then
                                t0 = mem32[msg + 8]
                                mem32[win + WlWindow.btn_serial] = t0:32
                                u2 = mem32[msg + 12]        // time
                                t0 = mem32[msg + 16]        // Linux BTN_*
                                t1 = mem32[msg + 20]        // state
                                a0 = 0                      // mapped bit (0 = unknown)
                                match t0
                                when wl.LINUX_BTN_LEFT then
                                    a0 = 1
                                when wl.LINUX_BTN_RIGHT then
                                    a0 = 2
                                when wl.LINUX_BTN_MIDDLE then
                                    a0 = 4
                                end
                                if a0:32 ~= 0 then
                                    a3 = mem64[win + WlWindow.input_ptr]
                                    if a3 ~= 0 then
                                        u3 = mem32[a3 + wl.LinuxInput.mouse_buttons]
                                        if t1:32 ~= 0 then
                                            u3:32 |= a0:32
                                            a1:32 = a0:32
                                            a1:32 <<= 8
                                            u3:32 |= a1:32
                                        else
                                            a1:32 = a0:32
                                            movi @t0, 0xffffffff
                                            a1:32 ^= t0:32
                                            u3:32 &= a1:32
                                        end
                                        mem32[a3 + wl.LinuxInput.mouse_buttons] = u3:32
                                    end
                                    t0:32 = a0:32
                                end
                                a0 = wl.WIN_EV_BUTTON
                                mem32[stack + frame.tx + wl.InputEvent.type] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.code] = t0:32
                                mem32[stack + frame.tx + wl.InputEvent.val] = t1:32
                                a0 = 0
                                mem32[stack + frame.tx + wl.InputEvent.aux] = a0:32
                                a0 = mem32[win + WlWindow.kbd_mods]
                                mem32[stack + frame.tx + wl.InputEvent.mods] = a0:32
                                mem32[stack + frame.tx + wl.InputEvent.time] = u2:32
                                a0 = win
                                addr_stack @a1, frame.tx
                                invoke push_ev
                            end

                        when wl.WL_POINTER_EV_AXIS then
                            if a2:32 >=u 20 then
                                a0 = wl.WIN_EV_SCROLL
                                mem32[stack + frame.tx + wl.InputEvent.type] = a0:32
                                t0 = mem32[msg + 12]        // axis
                                mem32[stack + frame.tx + wl.InputEvent.code] = t0:32
                                t0 = mem32[msg + 16]        // value (24.8 fixed)
                                mem32[stack + frame.tx + wl.InputEvent.val] = t0:32
                                a0 = 0
                                mem32[stack + frame.tx + wl.InputEvent.aux] = a0:32
                                a0 = mem32[win + WlWindow.kbd_mods]
                                mem32[stack + frame.tx + wl.InputEvent.mods] = a0:32
                                a0 = mem32[msg + 8]         // time
                                mem32[stack + frame.tx + wl.InputEvent.time] = a0:32
                                a0 = win
                                addr_stack @a1, frame.tx
                                invoke push_ev
                            end
                        end
                        rv = 0
                        goto .done
                    end
                end

                // 9. wl_buffer.release() [opcode 0, size 8] -> clear SHM buf_busy[0..2] & tracked_busy[0..3]
                if t1:32 == 0 then
                    if a2:32 >=u 8 then
                        t1 = 0
                        a3 = mem32[win + WlWindow.buf0_id]
                        if t0:32 == a3:32 then
                            mem32[win + WlWindow.buf_busy + 0] = t1:32
                            goto .done
                        end
                        a3 = mem32[win + WlWindow.buf1_id]
                        if t0:32 == a3:32 then
                            mem32[win + WlWindow.buf_busy + 4] = t1:32
                            goto .done
                        end
                        a3 = mem32[win + WlWindow.buf2_id]
                        if t0:32 == a3:32 then
                            mem32[win + WlWindow.buf_busy + 8] = t1:32
                            goto .done
                        end
                        a0 = 0
                        while a0:32 <u 4 do
                            a1 = a0
                            a1 <<= 2
                            a1 += win
                            a3 = mem32[a1 + WlWindow.tracked_id]
                            if a3:32 == t0:32 then
                                mem32[a1 + WlWindow.tracked_busy] = t1:32
                                break
                            end
                            a0:32 += 1
                        end
                    end
                end
            end

        .done:
        end
        ret
    end

// poll(arg0=WlWindow*, arg1=timeout_ms) -> ret0=0 ok / -err
align 16
poll:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, u1 @ abi.s1, u2 @ abi.s2, u3 @ abi.s3, u4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pfd: sys.PollFd, iov: sys.Iovec, msg: sys.Msghdr, cbuf: u8[128]), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            u1:32 = a1:32               // timeout_ms
            t0 = mem32[win + WlWindow.fd]
            if t0:32 <s 0 then
                rv = -sys.EINVAL
                goto .done
            end

            mem32[stack + frame.pfd + sys.PollFd.fd] = t0:32
            t0 = sys.POLLIN
            mem16[stack + frame.pfd + sys.PollFd.events] = t0:32
            t0 = 0
            mem16[stack + frame.pfd + sys.PollFd.revents] = t0:32
            addr_stack @a0, frame.pfd
            a1 = 1
            a2:32 = u1:32
            invoke linux.poll
            if rv <s 0 then
                t0 = -sys.EINTR
                if rv == t0 then
                    rv = 0
                end
                goto .done
            end
            if rv == 0 then
                goto .parse
            end
            t0 = mem16[stack + frame.pfd + sys.PollFd.revents]
            t0:32 &= (sys.POLLERR | sys.POLLHUP)
            if t0:32 ~= 0 then
                goto .hup
            end

        .recv_lp:
            u2 = mem32[win + WlWindow.rx_len]
            t0 = WL_RX_BUF_CAP
            t0:32 -= u2:32
            if t0:32 == 0 then
                goto .parse
            end
            t1 = win
            t1 += WlWindow.rx_buf
            t1 += u2
            mem64[stack + frame.iov + sys.Iovec.iov_base] = t1
            mem64[stack + frame.iov + sys.Iovec.iov_len] = t0
            t0 = 0
            mem64[stack + frame.msg + sys.Msghdr.msg_name] = t0
            mem32[stack + frame.msg + sys.Msghdr.msg_namelen] = t0:32
            addr_stack @t0, frame.iov
            mem64[stack + frame.msg + sys.Msghdr.msg_iov] = t0
            t0 = 1
            mem64[stack + frame.msg + sys.Msghdr.msg_iovlen] = t0
            addr_stack @t0, frame.cbuf
            mem64[stack + frame.msg + sys.Msghdr.msg_control] = t0
            t0 = 128
            mem64[stack + frame.msg + sys.Msghdr.msg_controllen] = t0
            t0 = 0
            mem32[stack + frame.msg + sys.Msghdr.msg_flags] = t0:32

            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.msg
            movi @a2, sys.MSG_DONTWAIT | sys.MSG_CMSG_CLOEXEC
            invoke linux.recvmsg
            if rv == 0 then
                goto .hup
            end
            if rv <s 0 then
                t0 = -sys.EAGAIN
                if rv == t0 then
                    goto .parse
                end
                t0 = -sys.EINTR
                if rv == t0 then
                    goto .recv_lp
                end
                goto .done
            end

            t0 = mem32[win + WlWindow.rx_len]
            t0:32 += rv:32
            mem32[win + WlWindow.rx_len] = t0:32

            // Enqueue received SCM_RIGHTS fds into rx_fds ring (closing any overflow)
            u3 = mem64[stack + frame.msg + sys.Msghdr.msg_controllen]
            if u3 >=u 20 then
                u2 = 0                  // cmsg offset
                while win == win do
                    t0 = u2
                    t0 += 16
                    if t0 >u u3 then
                        break
                    end
                    addr_stack @t1, frame.cbuf
                    t1 += u2
                    u1 = mem64[t1 + sys.CmsghdrFd.cmsg_len]
                    if u1 <u 16 then
                        break
                    end
                    t0 = u2
                    t0 += u1
                    if t0 >u u3 then
                        break
                    end
                    t0 = mem32[t1 + sys.CmsghdrFd.cmsg_level]
                    if t0:32 == sys.SOL_SOCKET then
                        t0 = mem32[t1 + sys.CmsghdrFd.cmsg_type]
                        if t0:32 == sys.SCM_RIGHTS then
                            u4 = 16     // fd offset inside cmsg
                            while win == win do
                                t0 = u4
                                t0 += 4
                                if t0 >u u1 then
                                    break
                                end
                                addr_stack @t1, frame.cbuf
                                t1 += u2
                                a0 = mem32[t1 + u4]
                                t0 = mem32[win + WlWindow.rx_fd_tail]
                                t1 = mem32[win + WlWindow.rx_fd_head]
                                a1:32 = t0:32
                                a1:32 -= t1:32
                                if a1:32 >=u WL_RX_FD_CAP then
                                    invoke linux.close
                                else
                                    a1:32 = t0:32
                                    a1:32 &= WL_RX_FD_CAP - 1
                                    a1 <<= 2
                                    a1 += win
                                    mem32[a1 + WlWindow.rx_fds] = a0:32
                                    t0:32 += 1
                                    mem32[win + WlWindow.rx_fd_tail] = t0:32
                                end
                                u4 += 4
                            end
                        end
                    end
                    t0 = u1
                    t0 += 7
                    t0 &= -8
                    u2 += t0
                end
            end

        .parse:
            u2 = 0                      // consumed offset
            u3 = mem32[win + WlWindow.rx_len]
            while win == win do
                t0:32 = u3:32
                t0:32 -= u2:32
                if t0:32 <u 8 then
                    break
                end
                a1 = win
                a1 += WlWindow.rx_buf
                a1 += u2
                u4 = mem32[a1 + 4]
                u4:32 >>= 16            // msg_size
                if u4:32 <u 8 then
                    goto .hup
                end
                if u4:32 >u t0:32 then
                    break
                end
                a0 = win
                a2:32 = u4:32
                invoke dispatch_one
                if rv ~= 0 then
                    goto .done
                end
                u2:32 += u4:32
            end

            // Compact remaining unread bytes
            t0:32 = u3:32
            t0:32 -= u2:32
            mem32[win + WlWindow.rx_len] = t0:32
            if u2:32 == 0 then
                rv = 0
                goto .done
            end
            if t0:32 ~= 0 then
                a0 = win
                a0 += WlWindow.rx_buf
                a1 = a0
                a1 += u2
                a2:32 = t0:32
                invoke mem.copy
            end
            goto .recv_lp

        .hup:
            t0 = mem64[win + WlWindow.input_ptr]
            if t0 ~= 0 then
                t1 = 1
                mem32[t0 + wl.LinuxInput.quit_req] = t1:32
            end
            rv = -sys.EPIPE
        .done:
        end
        ret
    end

// pump(arg0=WlWindow*, arg1=timeout_ms) -> ret0=0 ok / -err
align 16
pump:
    do
        goto poll
    end

// open_fd(arg0=WlWindow*, arg1=fd, arg2=w, arg3=h, arg4=title_cstr, arg5=input_ptr) -> ret0=0 ok / -err
align 16
open_fd:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, u1 @ abi.s1, inp @ abi.s2, w @ abi.s3, h @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tx: u8[224], title: u64, app_id: u64, cfg: u32), align 16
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
            u1:32 = a1:32               // fd
            w:32 = a2:32
            h:32 = a3:32
            inp = a5
            mem64[stack + frame.title] = a4
            t0 = mem64[win + WlWindow.app_id_ptr]
            mem64[stack + frame.app_id] = t0
            t0 = mem32[win + WlWindow.cfg_flags]
            mem32[stack + frame.cfg] = t0:32

            a0 = win
            a1 = WlWindow.SIZE
            invoke mem.zero

            t0 = mem64[stack + frame.app_id]
            mem64[win + WlWindow.app_id_ptr] = t0
            t0 = mem32[stack + frame.cfg]
            mem32[win + WlWindow.cfg_flags] = t0:32
            t0:32 &= wl.WIN_CFG_ALPHA
            if t0:32 ~= 0 then
                t1 = mem32[win + WlWindow.win_state]
                t1:32 |= wl.WIN_STATE_ALPHA
                mem32[win + WlWindow.win_state] = t1:32
            end
            mem32[win + WlWindow.fd] = u1:32
            t0 = -1
            mem32[win + WlWindow.shm_fd] = t0:32
            mem32[win + WlWindow.keymap_fd] = t0:32
            t0 = wl.WL_ID_TOPLEVEL + 1
            mem32[win + WlWindow.next_id] = t0:32
            mem64[win + WlWindow.input_ptr] = inp
            mem32[win + WlWindow.width] = w:32
            mem32[win + WlWindow.height] = h:32
            if inp ~= 0 then
                a0 = inp
                a1 = wl.LinuxInput.SIZE
                invoke mem.zero
                mem32[inp + wl.LinuxInput.client_w] = w:32
                mem32[inp + wl.LinuxInput.client_h] = h:32
            end

            // 1. wl_display.get_registry(2) + wl_display.sync(3)
            t0 = wl.WL_ID_DISPLAY
            mem32[stack + frame.tx + 0] = t0:32
            movi @t0, (12 << 16) | wl.WL_DISPLAY_REQ_GET_REGISTRY
            mem32[stack + frame.tx + 4] = t0:32
            t0 = wl.WL_ID_REGISTRY
            mem32[stack + frame.tx + 8] = t0:32
            t0 = wl.WL_ID_DISPLAY
            mem32[stack + frame.tx + 12] = t0:32
            movi @t0, (12 << 16) | wl.WL_DISPLAY_REQ_SYNC
            mem32[stack + frame.tx + 16] = t0:32
            t0 = wl.WL_ID_SYNC_CB
            mem32[stack + frame.tx + 20] = t0:32
            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a2 = 24
            a3 = -1
            invoke send_raw
            if rv ~= 0 then
                goto .fail_close
            end

            u1 = 40
            while win == win do
                t0 = mem32[win + WlWindow.flags]
                t0:32 &= WL_F_SYNC_DONE
                if t0:32 ~= 0 then
                    break
                end
                a0 = win
                a1 = 50
                invoke poll
                if rv ~= 0 then
                    goto .fail_close
                end
                u1:32 -= 1
                if u1:32 == 0 then
                    rv = -sys.EIO
                    goto .fail_close
                end
            end

            t0 = mem32[win + WlWindow.flags]
            t0:32 &= WL_F_HAS_COMP | WL_F_HAS_SHM | WL_F_HAS_XDG
            if t0:32 ~= (WL_F_HAS_COMP | WL_F_HAS_SHM | WL_F_HAS_XDG) then
                rv = -sys.ENOENT
                goto .fail_close
            end

            // 2. Bind wl_compositor (4), wl_shm (5), xdg_wm_base (6)
            t0 = wl.WL_ID_REGISTRY
            mem32[stack + frame.tx + 0] = t0:32
            movi @t0, (40 << 16) | wl.WL_REGISTRY_REQ_BIND
            mem32[stack + frame.tx + 4] = t0:32
            t0 = mem32[win + WlWindow.comp_name]
            mem32[stack + frame.tx + 8] = t0:32
            addr_stack @a0, frame.tx
            a0 += 12
            addr.near @a1, wl_s_comp
            invoke append_str
            t0 = mem32[win + WlWindow.comp_ver]
            mem32[stack + frame.tx + 32] = t0:32
            t0 = wl.WL_ID_COMPOSITOR
            mem32[stack + frame.tx + 36] = t0:32
            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a2 = 40
            a3 = -1
            invoke send_raw
            if rv ~= 0 then
                goto .fail_close
            end

            t0 = wl.WL_ID_REGISTRY
            mem32[stack + frame.tx + 0] = t0:32
            movi @t0, (32 << 16) | wl.WL_REGISTRY_REQ_BIND
            mem32[stack + frame.tx + 4] = t0:32
            t0 = mem32[win + WlWindow.shm_name]
            mem32[stack + frame.tx + 8] = t0:32
            addr_stack @a0, frame.tx
            a0 += 12
            addr.near @a1, wl_s_shm
            invoke append_str
            t0 = 1
            mem32[stack + frame.tx + 24] = t0:32
            t0 = wl.WL_ID_SHM
            mem32[stack + frame.tx + 28] = t0:32
            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a2 = 32
            a3 = -1
            invoke send_raw
            if rv ~= 0 then
                goto .fail_close
            end

            t0 = wl.WL_ID_REGISTRY
            mem32[stack + frame.tx + 0] = t0:32
            movi @t0, (36 << 16) | wl.WL_REGISTRY_REQ_BIND
            mem32[stack + frame.tx + 4] = t0:32
            t0 = mem32[win + WlWindow.xdg_name]
            mem32[stack + frame.tx + 8] = t0:32
            addr_stack @a0, frame.tx
            a0 += 12
            addr.near @a1, wl_s_xdg
            invoke append_str
            t0 = mem32[win + WlWindow.xdg_ver]
            mem32[stack + frame.tx + 28] = t0:32
            t0 = wl.WL_ID_XDG_WM
            mem32[stack + frame.tx + 32] = t0:32
            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a2 = 36
            a3 = -1
            invoke send_raw
            if rv ~= 0 then
                goto .fail_close
            end

            // 3. Create surface (7) -> xdg_surface (8) -> xdg_toplevel (9)
            t0 = wl.WL_ID_COMPOSITOR
            mem32[stack + frame.tx + 0] = t0:32
            movi @t0, (12 << 16) | wl.WL_COMPOSITOR_REQ_CREATE_SURFACE
            mem32[stack + frame.tx + 4] = t0:32
            t0 = wl.WL_ID_SURFACE
            mem32[stack + frame.tx + 8] = t0:32
            t0 = wl.WL_ID_XDG_WM
            mem32[stack + frame.tx + 12] = t0:32
            movi @t0, (16 << 16) | wl.XDG_WM_BASE_REQ_GET_XDG_SURFACE
            mem32[stack + frame.tx + 16] = t0:32
            t0 = wl.WL_ID_XDG_SURF
            mem32[stack + frame.tx + 20] = t0:32
            t0 = wl.WL_ID_SURFACE
            mem32[stack + frame.tx + 24] = t0:32
            t0 = wl.WL_ID_XDG_SURF
            mem32[stack + frame.tx + 28] = t0:32
            movi @t0, (12 << 16) | wl.XDG_SURFACE_REQ_GET_TOPLEVEL
            mem32[stack + frame.tx + 32] = t0:32
            t0 = wl.WL_ID_TOPLEVEL
            mem32[stack + frame.tx + 36] = t0:32
            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a2 = 40
            a3 = -1
            invoke send_raw
            if rv ~= 0 then
                goto .fail_close
            end

            // 4. Optional zxdg_decoration_manager_v1 (SSD default, CSD if WIN_CFG_CSD)
            t0 = mem32[win + WlWindow.flags]
            t0:32 &= WL_F_HAS_DECOR
            if t0:32 ~= 0 then
                u1 = mem32[win + WlWindow.next_id]
                t0:32 = u1:32
                t0:32 += 1
                mem32[win + WlWindow.next_id] = t0:32
                t0 = wl.WL_ID_REGISTRY
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (52 << 16) | wl.WL_REGISTRY_REQ_BIND
                mem32[stack + frame.tx + 4] = t0:32
                t0 = mem32[win + WlWindow.decor_name]
                mem32[stack + frame.tx + 8] = t0:32
                addr_stack @a0, frame.tx
                a0 += 12
                addr.near @a1, wl_s_decor
                invoke append_str
                t0 = 1
                mem32[stack + frame.tx + 44] = t0:32
                mem32[stack + frame.tx + 48] = u1:32
                a0 = mem32[win + WlWindow.fd]
                addr_stack @a1, frame.tx
                a2 = 52
                a3 = -1
                invoke send_raw
                if rv ~= 0 then
                    goto .fail_close
                end

                t0 = mem32[win + WlWindow.next_id]
                t1:32 = t0:32
                t1:32 += 1
                mem32[win + WlWindow.next_id] = t1:32
                mem32[stack + frame.tx + 0] = u1:32
                movi @t1, (16 << 16) | wl.ZXDG_DECOR_MGR_REQ_GET_TOPLEVEL
                mem32[stack + frame.tx + 4] = t1:32
                mem32[stack + frame.tx + 8] = t0:32
                t1 = wl.WL_ID_TOPLEVEL
                mem32[stack + frame.tx + 12] = t1:32
                mem32[stack + frame.tx + 16] = t0:32
                movi @t1, (12 << 16) | wl.ZXDG_TOPLEVEL_DECOR_REQ_SET_MODE
                mem32[stack + frame.tx + 20] = t1:32
                t0 = wl.ZXDG_TOPLEVEL_DECOR_MODE_SERVER
                t1 = mem32[win + WlWindow.cfg_flags]
                t1:32 &= wl.WIN_CFG_CSD
                if t1:32 ~= 0 then
                    t0 = wl.ZXDG_TOPLEVEL_DECOR_MODE_CLIENT
                    t1 = mem32[win + WlWindow.win_state]
                    t1:32 |= wl.WIN_STATE_CSD
                    mem32[win + WlWindow.win_state] = t1:32
                end
                mem32[stack + frame.tx + 24] = t0:32
                a0 = mem32[win + WlWindow.fd]
                addr_stack @a1, frame.tx
                a2 = 28
                a3 = -1
                invoke send_raw
                if rv ~= 0 then
                    goto .fail_close
                end
            else
                t0 = mem32[win + WlWindow.cfg_flags]
                t0:32 &= wl.WIN_CFG_CSD
                if t0:32 ~= 0 then
                    t1 = mem32[win + WlWindow.win_state]
                    t1:32 |= wl.WIN_STATE_CSD
                    mem32[win + WlWindow.win_state] = t1:32
                end
            end

            // Optional zwp_linux_dmabuf_v1
            t0 = mem32[win + WlWindow.flags]
            t0:32 &= WL_F_HAS_DMABUF
            if t0:32 ~= 0 then
                t0 = mem32[win + WlWindow.next_id]
                mem32[win + WlWindow.dmabuf_id] = t0:32
                t1:32 = t0:32
                t1:32 += 1
                mem32[win + WlWindow.next_id] = t1:32
                t0 = wl.WL_ID_REGISTRY
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (44 << 16) | wl.WL_REGISTRY_REQ_BIND
                mem32[stack + frame.tx + 4] = t0:32
                t0 = mem32[win + WlWindow.dmabuf_name]
                mem32[stack + frame.tx + 8] = t0:32
                addr_stack @a0, frame.tx
                a0 += 12
                addr.near @a1, wl_s_dmabuf
                invoke append_str
                t0 = mem32[win + WlWindow.dmabuf_ver]
                mem32[stack + frame.tx + 36] = t0:32
                t0 = mem32[win + WlWindow.dmabuf_id]
                mem32[stack + frame.tx + 40] = t0:32
                a0 = mem32[win + WlWindow.fd]
                addr_stack @a1, frame.tx
                a2 = 44
                a3 = -1
                invoke send_raw
                if rv ~= 0 then
                    goto .fail_close
                end
            end

            // Optional wp_cursor_shape_manager_v1
            t0 = mem32[win + WlWindow.flags]
            t0:32 &= WL_F_HAS_CURSOR
            if t0:32 ~= 0 then
                t0 = mem32[win + WlWindow.next_id]
                mem32[win + WlWindow.cursor_mgr_id] = t0:32
                t1:32 = t0:32
                t1:32 += 1
                mem32[win + WlWindow.next_id] = t1:32
                t0 = wl.WL_ID_REGISTRY
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (52 << 16) | wl.WL_REGISTRY_REQ_BIND
                mem32[stack + frame.tx + 4] = t0:32
                t0 = mem32[win + WlWindow.cursor_name]
                mem32[stack + frame.tx + 8] = t0:32
                addr_stack @a0, frame.tx
                a0 += 12
                addr.near @a1, wl_s_cursor
                invoke append_str
                t0 = 1
                mem32[stack + frame.tx + 44] = t0:32
                t0 = mem32[win + WlWindow.cursor_mgr_id]
                mem32[stack + frame.tx + 48] = t0:32
                a0 = mem32[win + WlWindow.fd]
                addr_stack @a1, frame.tx
                a2 = 52
                a3 = -1
                invoke send_raw
                if rv ~= 0 then
                    goto .fail_close
                end
            end

            // Optional org_kde_kwin_blur_manager
            t0 = mem32[win + WlWindow.flags]
            t0:32 &= WL_F_HAS_BLUR
            if t0:32 ~= 0 then
                t0 = mem32[win + WlWindow.next_id]
                mem32[win + WlWindow.blur_mgr_id] = t0:32
                t1:32 = t0:32
                t1:32 += 1
                mem32[win + WlWindow.next_id] = t1:32
                t0 = wl.WL_ID_REGISTRY
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (52 << 16) | wl.WL_REGISTRY_REQ_BIND
                mem32[stack + frame.tx + 4] = t0:32
                t0 = mem32[win + WlWindow.blur_name]
                mem32[stack + frame.tx + 8] = t0:32
                addr_stack @a0, frame.tx
                a0 += 12
                addr.near @a1, wl_s_blur
                invoke append_str
                t0 = 1
                mem32[stack + frame.tx + 44] = t0:32
                t0 = mem32[win + WlWindow.blur_mgr_id]
                mem32[stack + frame.tx + 48] = t0:32
                a0 = mem32[win + WlWindow.fd]
                addr_stack @a1, frame.tx
                a2 = 52
                a3 = -1
                invoke send_raw
                if rv ~= 0 then
                    goto .fail_close
                end

                t0 = mem32[win + WlWindow.cfg_flags]
                t0:32 &= wl.WIN_CFG_BLUR
                if t0:32 ~= 0 then
                    t0 = mem32[win + WlWindow.next_id]
                    mem32[win + WlWindow.blur_id] = t0:32
                    t1:32 = t0:32
                    t1:32 += 1
                    mem32[win + WlWindow.next_id] = t1:32
                    t1 = mem32[win + WlWindow.blur_mgr_id]
                    mem32[stack + frame.tx + 0] = t1:32
                    movi @t1, (16 << 16) | wl.KDE_BLUR_MGR_REQ_CREATE
                    mem32[stack + frame.tx + 4] = t1:32
                    mem32[stack + frame.tx + 8] = t0:32
                    t1 = wl.WL_ID_SURFACE
                    mem32[stack + frame.tx + 12] = t1:32
                    mem32[stack + frame.tx + 16] = t0:32
                    movi @t1, (8 << 16) | wl.KDE_BLUR_REQ_COMMIT
                    mem32[stack + frame.tx + 20] = t1:32
                    a0 = mem32[win + WlWindow.fd]
                    addr_stack @a1, frame.tx
                    a2 = 24
                    a3 = -1
                    invoke send_raw
                    if rv ~= 0 then
                        goto .fail_close
                    end
                    t0 = mem32[win + WlWindow.win_state]
                    t0:32 |= wl.WIN_STATE_BLUR
                    mem32[win + WlWindow.win_state] = t0:32
                end
            end

            // Optional wl_seat
            t0 = mem32[win + WlWindow.flags]
            t0:32 &= WL_F_HAS_SEAT
            if t0:32 ~= 0 then
                t0 = mem32[win + WlWindow.next_id]
                mem32[win + WlWindow.seat_id] = t0:32
                t1:32 = t0:32
                t1:32 += 1
                mem32[win + WlWindow.next_id] = t1:32
                t0 = wl.WL_ID_REGISTRY
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (32 << 16) | wl.WL_REGISTRY_REQ_BIND
                mem32[stack + frame.tx + 4] = t0:32
                t0 = mem32[win + WlWindow.seat_name]
                mem32[stack + frame.tx + 8] = t0:32
                addr_stack @a0, frame.tx
                a0 += 12
                addr.near @a1, wl_s_seat
                invoke append_str
                t0 = mem32[win + WlWindow.seat_ver]
                mem32[stack + frame.tx + 24] = t0:32
                t0 = mem32[win + WlWindow.seat_id]
                mem32[stack + frame.tx + 28] = t0:32
                a0 = mem32[win + WlWindow.fd]
                addr_stack @a1, frame.tx
                a2 = 32
                a3 = -1
                invoke send_raw
                if rv ~= 0 then
                    goto .fail_close
                end
            end

            // Set title
            a1 = mem64[stack + frame.title]
            if a1 ~= 0 then
                t0 = wl.WL_ID_TOPLEVEL
                mem32[stack + frame.tx + 0] = t0:32
                addr_stack @a0, frame.tx
                a0 += 8
                invoke append_str
                a2:32 = rv:32
                a2:32 += 8
                t0:32 = a2:32
                t0:32 <<= 16
                t0:32 |= wl.XDG_TOPLEVEL_REQ_SET_TITLE
                mem32[stack + frame.tx + 4] = t0:32
                a0 = mem32[win + WlWindow.fd]
                addr_stack @a1, frame.tx
                a3 = -1
                invoke send_raw
                if rv ~= 0 then
                    goto .fail_close
                end
            end

            // Set app_id + min_size + initial wl_surface.commit
            t0 = wl.WL_ID_TOPLEVEL
            mem32[stack + frame.tx + 0] = t0:32
            addr_stack @a0, frame.tx
            a0 += 8
            a1 = mem64[win + WlWindow.app_id_ptr]
            if a1 == 0 then
                addr.near @a1, wl_s_appid
            end
            invoke append_str
            a2:32 = rv:32
            a2:32 += 8
            t0:32 = a2:32
            t0:32 <<= 16
            t0:32 |= wl.XDG_TOPLEVEL_REQ_SET_APP_ID
            mem32[stack + frame.tx + 4] = t0:32
            addr_stack @t1, frame.tx
            t1 += a2
            t0 = wl.WL_ID_TOPLEVEL
            mem32[t1 + 0] = t0:32
            movi @t0, (16 << 16) | wl.XDG_TOPLEVEL_REQ_SET_MIN_SIZE
            mem32[t1 + 4] = t0:32
            t0 = 256
            mem32[t1 + 8] = t0:32
            mem32[t1 + 12] = t0:32
            t0 = wl.WL_ID_SURFACE
            mem32[t1 + 16] = t0:32
            movi @t0, (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
            mem32[t1 + 20] = t0:32
            a2:32 += 24
            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a3 = -1
            invoke send_raw
            if rv ~= 0 then
                goto .fail_close
            end

            // 5. Wait for initial xdg_surface.configure
            u1 = 40
            while win == win do
                t0 = mem32[win + WlWindow.flags]
                t0:32 &= WL_F_CONFIGURED
                if t0:32 ~= 0 then
                    break
                end
                a0 = win
                a1 = 50
                invoke poll
                if rv ~= 0 then
                    goto .fail_close
                end
                u1:32 -= 1
                if u1:32 == 0 then
                    rv = -sys.EIO
                    goto .fail_close
                end
            end

            t0 = mem32[win + WlWindow.pending_w]
            t1 = mem32[win + WlWindow.pending_h]
            if t0:32 >=u 64 then
                if t1:32 >=u 64 then
                    w:32 = t0:32
                    h:32 = t1:32
                end
            end
            t0 = mem64[win + WlWindow.input_ptr]
            if t0 ~= 0 then
                t1 = 0
                mem32[t0 + wl.LinuxInput.resized] = t1:32
            end

            a0 = win
            a1:32 = w:32
            a2:32 = h:32
            invoke resize
            if rv ~= 0 then
                goto .fail_close
            end

            a0 = win
            invoke backbuf_ptr
            a1 = mem64[win + WlWindow.frame_bytes]
            a1 >>= 2
            movi @t0, 0xff121622
            t1 = mem32[win + WlWindow.win_state]
            t1:32 &= wl.WIN_STATE_ALPHA
            if t1:32 ~= 0 then
                t0 = 0
            end
            a2 = 0
            while a2 <u a1 do
                t1 = a2
                t1 <<= 2
                mem32[rv + t1] = t0:32
                a2 += 1
            end

            a0 = win
            invoke commit_backbuf
            if rv ~= 0 then
                goto .fail_close
            end
            rv = 0
            goto .done

        .fail_close:
            u1 = rv
            a0 = win
            invoke close
            rv = u1
        .done:
        end
        ret
    end

// open(arg0=WlWindow*, arg1=LinuxInput*, arg2=envp, arg3=width, arg4=height, arg5=title_cstr) -> ret0=0 ok / -err
align 16
open:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, inp @ abi.s1, envp @ abi.s2, w @ abi.s3, h @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sa: sys.SockAddrUn, title: u64, disp: u64, plen: u32), align 16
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

            // 1. Resolve Wayland socket path
            a0 = envp
            addr.near @a1, wl_s_env_wl
            invoke env_lookup
            if rv == 0 then
                rv = -sys.ENOENT
                goto .done
            end
            mem64[stack + frame.disp] = rv

            t0 = mem8[rv]
            if t0:32 == '/' then
                envp = 0
            else
                a0 = envp
                addr.near @a1, wl_s_env_xdg
                invoke env_lookup
                if rv == 0 then
                    rv = -sys.ENOENT
                    goto .done
                end
                envp = rv               // XDG_RUNTIME_DIR
            end

            addr_stack @a0, frame.sa
            a1 = sys.SockAddrUn.SIZE
            invoke mem.zero

            t0 = sys.AF_UNIX
            mem16[stack + frame.sa + sys.SockAddrUn.sun_family] = t0:32
            addr_stack @a0, frame.sa
            a0 += sys.SockAddrUn.sun_path
            a1 = 0                      // path len

            if envp ~= 0 then
                while win == win do
                    t0 = mem8[envp]
                    if t0:32 == 0 then
                        break
                    end
                    if a1:32 >=u 100 then
                        rv = -sys.ENOENT
                        goto .done
                    end
                    mem8[a0 + a1] = t0:32
                    envp += 1
                    a1:32 += 1
                end
                t0 = '/'
                mem8[a0 + a1] = t0:32
                a1:32 += 1
            end

            t1 = mem64[stack + frame.disp]
            while win == win do
                t0 = mem8[t1]
                if t0:32 == 0 then
                    break
                end
                if a1:32 >=u 107 then
                    rv = -sys.ENOENT
                    goto .done
                end
                mem8[a0 + a1] = t0:32
                t1 += 1
                a1:32 += 1
            end
            t0 = 0
            mem8[a0 + a1] = t0:32
            mem32[stack + frame.plen] = a1:32

            // 2. socket + connect
            a0 = sys.AF_UNIX
            movi @a1, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
            a2 = 0
            invoke linux.socket
            if rv <s 0 then
                goto .done
            end
            envp:32 = rv:32             // sock_fd

            a0:32 = envp:32
            addr_stack @a1, frame.sa
            a2 = mem32[stack + frame.plen]
            a2:32 += 3
            invoke linux.connect
            if rv <s 0 then
                inp = rv
                a0:32 = envp:32
                invoke linux.close
                rv = inp
                goto .done
            end

            // 3. Hand off to open_fd(win, sock_fd, w, h, title, input_ptr)
            a0 = win
            a1:32 = envp:32
            a2:32 = w:32
            a3:32 = h:32
            a4 = mem64[stack + frame.title]
            a5 = inp
            invoke open_fd
        .done:
        end
        ret
    end

// resize(arg0=WlWindow*, arg1=new_w, arg2=new_h) -> ret0=0 ok / -err
align 16
resize:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, u1 @ abi.s1, pool @ abi.s2, w @ abi.s3, h @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tx: u32[32]), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a1:32 <u 64 then
                rv = -sys.EINVAL
                goto .done
            end
            if a2:32 <u 64 then
                rv = -sys.EINVAL
                goto .done
            end
            t0 = 4096
            if a1:32 >u t0:32 then
                rv = -sys.EINVAL
                goto .done
            end
            if a2:32 >u t0:32 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            w:32 = a1:32
            h:32 = a2:32

            // Destroy old triple-buffered SHM objects if active
            t0 = mem32[win + WlWindow.pool_id]
            if t0:32 ~= 0 then
                t1 = mem32[win + WlWindow.buf0_id]
                mem32[stack + frame.tx + 0] = t1:32
                movi @t1, (8 << 16) | wl.WL_BUFFER_REQ_DESTROY
                mem32[stack + frame.tx + 4] = t1:32
                t1 = mem32[win + WlWindow.buf1_id]
                mem32[stack + frame.tx + 8] = t1:32
                movi @t1, (8 << 16) | wl.WL_BUFFER_REQ_DESTROY
                mem32[stack + frame.tx + 12] = t1:32
                t1 = mem32[win + WlWindow.buf2_id]
                mem32[stack + frame.tx + 16] = t1:32
                movi @t1, (8 << 16) | wl.WL_BUFFER_REQ_DESTROY
                mem32[stack + frame.tx + 20] = t1:32
                mem32[stack + frame.tx + 24] = t0:32
                movi @t1, (8 << 16) | wl.WL_SHM_POOL_REQ_DESTROY
                mem32[stack + frame.tx + 28] = t1:32
                a0 = mem32[win + WlWindow.fd]
                addr_stack @a1, frame.tx
                a2 = 32
                a3 = -1
                invoke send_raw
                t0 = 0
                mem32[win + WlWindow.pool_id] = t0:32
                mem32[win + WlWindow.buf0_id] = t0:32
                mem32[win + WlWindow.buf1_id] = t0:32
                mem32[win + WlWindow.buf2_id] = t0:32
            end

            a0 = mem64[win + WlWindow.shm_ptr]
            if a0 ~= 0 then
                a1 = mem64[win + WlWindow.shm_size]
                invoke linux.munmap
                t0 = 0
                mem64[win + WlWindow.shm_ptr] = t0
            end

            a0 = mem32[win + WlWindow.shm_fd]
            if a0:32 >=s 0 then
                invoke linux.close
                t0 = -1
                mem32[win + WlWindow.shm_fd] = t0:32
            end

            mem32[win + WlWindow.width] = w:32
            mem32[win + WlWindow.height] = h:32
            t0 = 0
            mem32[win + WlWindow.buf_idx] = t0:32
            mem32[win + WlWindow.buf_busy + 0] = t0:32
            mem32[win + WlWindow.buf_busy + 4] = t0:32
            mem32[win + WlWindow.buf_busy + 8] = t0:32
            t0 = mem64[win + WlWindow.input_ptr]
            if t0 ~= 0 then
                mem32[t0 + wl.LinuxInput.client_w] = w:32
                mem32[t0 + wl.LinuxInput.client_h] = h:32
            end

            t0:32 = w:32
            t0 *= h
            t0 <<= 2
            mem64[win + WlWindow.frame_bytes] = t0
            u1 = t0
            u1 <<= 1
            u1 += t0                    // shm_size = 3 * frame_bytes
            mem64[win + WlWindow.shm_size] = u1

            addr.near @a0, wl_s_memfd
            a1 = sys.MFD_CLOEXEC
            invoke linux.memfd_create
            if rv <s 0 then
                goto .done
            end
            mem32[win + WlWindow.shm_fd] = rv:32

            a0:32 = rv:32
            a1 = u1
            invoke linux.ftruncate
            if rv <s 0 then
                goto .done
            end

            a0 = 0
            a1 = u1
            a2 = sys.PROT_READ | sys.PROT_WRITE
            a3 = sys.MAP_SHARED
            a4 = mem32[win + WlWindow.shm_fd]
            a5 = 0
            invoke linux.mmap
            t0 = -4095
            if rv >=u t0 then
                rv = -sys.ENOMEM
                goto .done
            end
            mem64[win + WlWindow.shm_ptr] = rv

            // Allocate strictly monotonic IDs: pool_id, buf0_id, buf1_id, buf2_id
            pool = mem32[win + WlWindow.next_id]
            mem32[win + WlWindow.pool_id] = pool:32
            t0:32 = pool:32
            t0:32 += 1
            mem32[win + WlWindow.buf0_id] = t0:32
            t0:32 += 1
            mem32[win + WlWindow.buf1_id] = t0:32
            t0:32 += 1
            mem32[win + WlWindow.buf2_id] = t0:32
            t0:32 += 1
            mem32[win + WlWindow.next_id] = t0:32

            // wl_shm.create_pool(pool_id, shm_fd via SCM_RIGHTS, shm_size)
            t0 = wl.WL_ID_SHM
            mem32[stack + frame.tx + 0] = t0:32
            movi @t0, (16 << 16) | wl.WL_SHM_REQ_CREATE_POOL
            mem32[stack + frame.tx + 4] = t0:32
            mem32[stack + frame.tx + 8] = pool:32
            mem32[stack + frame.tx + 12] = u1:32
            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a2 = 16
            a3 = mem32[win + WlWindow.shm_fd]
            invoke send_raw
            if rv ~= 0 then
                goto .done
            end

            // create_buffer x 3 (96 bytes)
            u1:32 = w:32
            u1:32 <<= 2                 // stride = w * 4
            movi @a4, wl.WL_SHM_FORMAT_XRGB8888
            t0 = mem32[win + WlWindow.win_state]
            t0:32 &= wl.WIN_STATE_ALPHA
            if t0:32 ~= 0 then
                movi @a4, wl.WL_SHM_FORMAT_ARGB8888
            end
            a5 = mem64[win + WlWindow.frame_bytes]

            movi @t1, (32 << 16) | wl.WL_SHM_POOL_REQ_CREATE_BUF
            mem32[stack + frame.tx + 0] = pool:32
            mem32[stack + frame.tx + 4] = t1:32
            t0 = mem32[win + WlWindow.buf0_id]
            mem32[stack + frame.tx + 8] = t0:32
            t0 = 0
            mem32[stack + frame.tx + 12] = t0:32
            mem32[stack + frame.tx + 16] = w:32
            mem32[stack + frame.tx + 20] = h:32
            mem32[stack + frame.tx + 24] = u1:32
            mem32[stack + frame.tx + 28] = a4:32

            mem32[stack + frame.tx + 32] = pool:32
            mem32[stack + frame.tx + 36] = t1:32
            t0 = mem32[win + WlWindow.buf1_id]
            mem32[stack + frame.tx + 40] = t0:32
            mem32[stack + frame.tx + 44] = a5:32
            mem32[stack + frame.tx + 48] = w:32
            mem32[stack + frame.tx + 52] = h:32
            mem32[stack + frame.tx + 56] = u1:32
            mem32[stack + frame.tx + 60] = a4:32

            mem32[stack + frame.tx + 64] = pool:32
            mem32[stack + frame.tx + 68] = t1:32
            t0 = mem32[win + WlWindow.buf2_id]
            mem32[stack + frame.tx + 72] = t0:32
            t0:32 = a5:32
            t0:32 <<= 1
            mem32[stack + frame.tx + 76] = t0:32
            mem32[stack + frame.tx + 80] = w:32
            mem32[stack + frame.tx + 84] = h:32
            mem32[stack + frame.tx + 88] = u1:32
            mem32[stack + frame.tx + 92] = a4:32

            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a2 = 96
            a3 = -1
            invoke send_raw
            if rv ~= 0 then
                goto .done
            end

            // Opaque region (null if ALPHA, full rect if opaque) + set_window_geometry + optional ack_configure
            t0 = mem32[win + WlWindow.win_state]
            t0:32 &= wl.WIN_STATE_ALPHA
            if t0:32 ~= 0 then
                t0 = wl.WL_ID_SURFACE
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (12 << 16) | wl.WL_SURFACE_REQ_SET_OPAQUE_REGION
                mem32[stack + frame.tx + 4] = t0:32
                t0 = 0
                mem32[stack + frame.tx + 8] = t0:32
                a2 = 12
            else
                u1 = mem32[win + WlWindow.next_id]
                t0:32 = u1:32
                t0:32 += 1
                mem32[win + WlWindow.next_id] = t0:32
                t0 = wl.WL_ID_COMPOSITOR
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (12 << 16) | wl.WL_COMPOSITOR_REQ_CREATE_REGION
                mem32[stack + frame.tx + 4] = t0:32
                mem32[stack + frame.tx + 8] = u1:32
                mem32[stack + frame.tx + 12] = u1:32
                movi @t0, (24 << 16) | wl.WL_REGION_REQ_ADD
                mem32[stack + frame.tx + 16] = t0:32
                t0 = 0
                mem32[stack + frame.tx + 20] = t0:32
                mem32[stack + frame.tx + 24] = t0:32
                mem32[stack + frame.tx + 28] = w:32
                mem32[stack + frame.tx + 32] = h:32
                t0 = wl.WL_ID_SURFACE
                mem32[stack + frame.tx + 36] = t0:32
                movi @t0, (12 << 16) | wl.WL_SURFACE_REQ_SET_OPAQUE_REGION
                mem32[stack + frame.tx + 40] = t0:32
                mem32[stack + frame.tx + 44] = u1:32
                mem32[stack + frame.tx + 48] = u1:32
                movi @t0, (8 << 16) | wl.WL_REGION_REQ_DESTROY
                mem32[stack + frame.tx + 52] = t0:32
                a2 = 56
            end

            addr_stack @t1, frame.tx
            t1 += a2
            t0 = wl.WL_ID_XDG_SURF
            mem32[t1 + 0] = t0:32
            movi @t0, (24 << 16) | wl.XDG_SURFACE_REQ_SET_WINDOW_GEOMETRY
            mem32[t1 + 4] = t0:32
            t0 = 0
            mem32[t1 + 8] = t0:32
            mem32[t1 + 12] = t0:32
            mem32[t1 + 16] = w:32
            mem32[t1 + 20] = h:32
            a2:32 += 24
            t0 = mem32[win + WlWindow.pending_ack]
            if t0:32 ~= 0 then
                t0 = 0
                mem32[win + WlWindow.pending_ack] = t0:32
                addr_stack @t1, frame.tx
                t1 += a2
                t0 = wl.WL_ID_XDG_SURF
                mem32[t1 + 0] = t0:32
                movi @t0, (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
                mem32[t1 + 4] = t0:32
                t0 = mem32[win + WlWindow.pending_cfg_ser]
                mem32[t1 + 8] = t0:32
                a2:32 += 12
            end
            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a3 = -1
            invoke send_raw
        .done:
        end
        ret
    end

// check_resize(arg0=WlWindow*, arg1=wl.LinuxInput*, arg2=max_w, arg3=max_h) -> ret0=1 resized / 0 unchanged / -err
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
            a2 = mem32[a0 + WlWindow.width]
            a3 = mem32[a0 + WlWindow.height]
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

// start_move(arg0=WlWindow*) -> ret0=0 ok / -err
align 16
start_move:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, win @ abi.s0
        frame save abi.lr, abi.s0, locals(tx: u32[4]), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            t0 = mem32[win + WlWindow.seat_id]
            if t0:32 == 0 then
                rv = 0
                goto .done
            end
            mem32[stack + frame.tx + 8] = t0:32
            t0 = wl.WL_ID_TOPLEVEL
            mem32[stack + frame.tx + 0] = t0:32
            movi @t0, (16 << 16) | wl.XDG_TOPLEVEL_REQ_MOVE
            mem32[stack + frame.tx + 4] = t0:32
            t0 = mem32[win + WlWindow.btn_serial]
            mem32[stack + frame.tx + 12] = t0:32
            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a2 = 16
            a3 = -1
            invoke send_raw
        .done:
        end
        ret
    end

// backbuf_ptr(arg0=WlWindow*) -> ret0=u32* active non-busy SHM backbuffer (or 0)
align 16
backbuf_ptr:
    do
        let win @ abi.arg0, idx @ abi.arg1, rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        if win == 0 then
            rv = 0
            ret
        end
        t0 = mem64[win + WlWindow.shm_ptr]
        if t0 == 0 then
            rv = 0
            ret
        end
        idx = mem32[win + WlWindow.buf_idx]
        if idx:32 >=u 3 then
            idx = 0
        end
        t1 = idx
        t1 <<= 2
        t1 += win
        t1 = mem32[t1 + WlWindow.buf_busy]
        if t1:32 ~= 0 then
            t1 = mem32[win + WlWindow.buf_busy + 0]
            if t1:32 == 0 then
                idx = 0
            else
                t1 = mem32[win + WlWindow.buf_busy + 4]
                if t1:32 == 0 then
                    idx = 1
                else
                    t1 = mem32[win + WlWindow.buf_busy + 8]
                    if t1:32 == 0 then
                        idx = 2
                    end
                end
            end
        end
        mem32[win + WlWindow.buf_idx] = idx:32
        t1 = mem64[win + WlWindow.frame_bytes]
        if idx:32 ~= 0 then
            t0 += t1
            if idx:32 ~= 1 then
                t0 += t1
            end
        end
        rv = t0
        ret
    end

// commit_backbuf(arg0=WlWindow*) -> ret0=0 ok / -err
align 16
commit_backbuf:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, win @ abi.s0
        frame save abi.lr, abi.s0, locals(tx: u32[16]), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            t0 = mem32[win + WlWindow.buf_idx]
            if t0:32 >=u 3 then
                t0 = 0
            end
            t1 = t0
            t1 <<= 2
            t1 += win
            a0 = 1
            mem32[t1 + WlWindow.buf_busy] = a0:32
            match t0
            when 0 then
                a1 = mem32[win + WlWindow.buf0_id]
                a0 = 1
                mem32[win + WlWindow.buf_idx] = a0:32
            when 1 then
                a1 = mem32[win + WlWindow.buf1_id]
                a0 = 2
                mem32[win + WlWindow.buf_idx] = a0:32
            else
                a1 = mem32[win + WlWindow.buf2_id]
                a0 = 0
                mem32[win + WlWindow.buf_idx] = a0:32
            end

            a2 = 0
            t0 = mem32[win + WlWindow.pending_ack]
            if t0:32 ~= 0 then
                t0 = 0
                mem32[win + WlWindow.pending_ack] = t0:32
                t0 = wl.WL_ID_XDG_SURF
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
                mem32[stack + frame.tx + 4] = t0:32
                t0 = mem32[win + WlWindow.pending_cfg_ser]
                mem32[stack + frame.tx + 8] = t0:32
                a2 = 12
            end
            addr_stack @t1, frame.tx
            t1 += a2
            t0 = wl.WL_ID_SURFACE
            mem32[t1 + 0] = t0:32
            movi @t0, (20 << 16) | wl.WL_SURFACE_REQ_ATTACH
            mem32[t1 + 4] = t0:32
            mem32[t1 + 8] = a1:32
            t0 = 0
            mem32[t1 + 12] = t0:32
            mem32[t1 + 16] = t0:32
            t0 = wl.WL_ID_SURFACE
            mem32[t1 + 20] = t0:32
            movi @t0, (24 << 16) | wl.WL_SURFACE_REQ_DAMAGE
            mem32[t1 + 24] = t0:32
            t0 = 0
            mem32[t1 + 28] = t0:32
            mem32[t1 + 32] = t0:32
            t0 = mem32[win + WlWindow.width]
            mem32[t1 + 36] = t0:32
            t0 = mem32[win + WlWindow.height]
            mem32[t1 + 40] = t0:32
            t0 = wl.WL_ID_SURFACE
            mem32[t1 + 44] = t0:32
            movi @t0, (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
            mem32[t1 + 48] = t0:32
            a2:32 += 52

            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a3 = -1
            invoke send_raw
        .done:
        end
        ret
    end

// has_dmabuf(arg0=WlWindow*) -> ret0=1 if bound, else 0
align 16
has_dmabuf:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win == 0 then
            rv = 0
            ret
        end
        t0 = mem32[win + WlWindow.dmabuf_id]
        if t0:32 ~= 0 then
            rv = 1
        else
            rv = 0
        end
        ret
    end

// create_dmabuf_buffer(arg0=WlWindow*, arg1=dmabuf_fd, arg2=w, arg3=h, arg4=stride, arg5=fourcc) -> ret0=wl_buf_id / 0
align 16
create_dmabuf_buffer:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, dmfd @ abi.s1, w @ abi.s2, h @ abi.s3, stride @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tx: u32[10], fourcc: u32, params_id: u32, buf_id: u32), align 16
            if a0 == 0 then
                rv = 0
                goto .done
            end
            if a1:32 <s 0 then
                rv = 0
                goto .done
            end
            win = a0
            t0 = mem32[win + WlWindow.dmabuf_id]
            if t0:32 == 0 then
                rv = 0
                goto .done
            end
            dmfd:32 = a1:32
            w:32 = a2:32
            h:32 = a3:32
            stride:32 = a4:32
            mem32[stack + frame.fourcc] = a5:32

            t1 = mem32[win + WlWindow.next_id]
            mem32[stack + frame.params_id] = t1:32
            a0:32 = t1:32
            a0:32 += 1
            mem32[stack + frame.buf_id] = a0:32
            a0:32 += 1
            mem32[win + WlWindow.next_id] = a0:32

            mem32[stack + frame.tx + 0] = t0:32
            movi @t0, (12 << 16) | wl.ZWP_DMABUF_REQ_CREATE_PARAMS
            mem32[stack + frame.tx + 4] = t0:32
            mem32[stack + frame.tx + 8] = t1:32
            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a2 = 12
            a3 = -1
            invoke send_raw
            if rv ~= 0 then
                rv = 0
                goto .done
            end

            t0 = mem32[stack + frame.params_id]
            mem32[stack + frame.tx + 0] = t0:32
            movi @t0, (28 << 16) | wl.ZWP_PARAMS_REQ_ADD
            mem32[stack + frame.tx + 4] = t0:32
            t0 = 0
            mem32[stack + frame.tx + 8] = t0:32
            mem32[stack + frame.tx + 12] = t0:32
            mem32[stack + frame.tx + 16] = stride:32
            mem32[stack + frame.tx + 20] = t0:32
            mem32[stack + frame.tx + 24] = t0:32
            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a2 = 28
            a3:32 = dmfd:32
            invoke send_raw
            if rv ~= 0 then
                rv = 0
                goto .done
            end

            t0 = mem32[stack + frame.params_id]
            mem32[stack + frame.tx + 0] = t0:32
            movi @t1, (28 << 16) | wl.ZWP_PARAMS_REQ_CREATE_IMMED
            mem32[stack + frame.tx + 4] = t1:32
            t1 = mem32[stack + frame.buf_id]
            mem32[stack + frame.tx + 8] = t1:32
            mem32[stack + frame.tx + 12] = w:32
            mem32[stack + frame.tx + 16] = h:32
            t1 = mem32[stack + frame.fourcc]
            mem32[stack + frame.tx + 20] = t1:32
            t1 = 0
            mem32[stack + frame.tx + 24] = t1:32
            mem32[stack + frame.tx + 28] = t0:32
            movi @t1, (8 << 16) | wl.ZWP_PARAMS_REQ_DESTROY
            mem32[stack + frame.tx + 32] = t1:32
            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a2 = 36
            a3 = -1
            invoke send_raw
            if rv ~= 0 then
                rv = 0
                goto .done
            end
            rv = mem32[stack + frame.buf_id]
        .done:
        end
        ret
    end

// destroy_buffer(arg0=WlWindow*, arg1=wl_buf_id) -> ret0=0 ok / -err
align 16
destroy_buffer:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, win @ abi.s0
        frame save abi.lr, abi.s0, locals(tx: u32[4]), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a1:32 == 0 then
                rv = 0
                goto .done
            end
            win = a0
            mem32[stack + frame.tx + 0] = a1:32
            movi @t0, (8 << 16) | wl.WL_BUFFER_REQ_DESTROY
            mem32[stack + frame.tx + 4] = t0:32
            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a2 = 8
            a3 = -1
            invoke send_raw
        .done:
        end
        ret
    end

// present_buffer(arg0=WlWindow*, arg1=wl_buf_id) -> ret0=0 ok / -err
align 16
present_buffer:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, win @ abi.s0
        frame save abi.lr, abi.s0, locals(tx: u32[16]), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a1:32 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            t0 = 0
            while t0:32 <u 4 do
                t1 = t0
                t1 <<= 2
                t1 += win
                a2 = mem32[t1 + WlWindow.tracked_id]
                if a2:32 == a1:32 then
                    a2 = 1
                    mem32[t1 + WlWindow.tracked_busy] = a2:32
                    break
                end
                t0:32 += 1
            end

            a2 = 0
            t0 = mem32[win + WlWindow.pending_ack]
            if t0:32 ~= 0 then
                t0 = 0
                mem32[win + WlWindow.pending_ack] = t0:32
                t0 = wl.WL_ID_XDG_SURF
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
                mem32[stack + frame.tx + 4] = t0:32
                t0 = mem32[win + WlWindow.pending_cfg_ser]
                mem32[stack + frame.tx + 8] = t0:32
                a2 = 12
            end
            addr_stack @t1, frame.tx
            t1 += a2
            t0 = wl.WL_ID_SURFACE
            mem32[t1 + 0] = t0:32
            movi @t0, (20 << 16) | wl.WL_SURFACE_REQ_ATTACH
            mem32[t1 + 4] = t0:32
            mem32[t1 + 8] = a1:32
            t0 = 0
            mem32[t1 + 12] = t0:32
            mem32[t1 + 16] = t0:32
            t0 = wl.WL_ID_SURFACE
            mem32[t1 + 20] = t0:32
            movi @t0, (24 << 16) | wl.WL_SURFACE_REQ_DAMAGE
            mem32[t1 + 24] = t0:32
            t0 = 0
            mem32[t1 + 28] = t0:32
            mem32[t1 + 32] = t0:32
            t0 = mem32[win + WlWindow.width]
            mem32[t1 + 36] = t0:32
            t0 = mem32[win + WlWindow.height]
            mem32[t1 + 40] = t0:32
            t0 = wl.WL_ID_SURFACE
            mem32[t1 + 44] = t0:32
            movi @t0, (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
            mem32[t1 + 48] = t0:32
            a2:32 += 52

            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a3 = -1
            invoke send_raw
        .done:
        end
        ret
    end

// track_buffer(arg0=WlWindow*, arg1=slot(0..3), arg2=wl_buf_id)
align 16
track_buffer:
    do
        let win @ abi.arg0, slot @ abi.arg1, bid @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
        if win ~= 0 then
            if slot:32 <u 4 then
                t0:32 = slot:32
                t0 <<= 2
                t0 += win
                mem32[t0 + WlWindow.tracked_id] = bid:32
                t1 = 0
                mem32[t0 + WlWindow.tracked_busy] = t1:32
            end
        end
        ret
    end

// buffer_busy(arg0=WlWindow*, arg1=slot(0..3)) -> ret0=1 if busy, else 0
align 16
buffer_busy:
    do
        let win @ abi.arg0, slot @ abi.arg1, rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        if win == 0 then
            rv = 0
            ret
        end
        if slot:32 >=u 4 then
            rv = 0
            ret
        end
        t0:32 = slot:32
        t0 <<= 2
        t0 += win
        t1 = mem32[t0 + WlWindow.tracked_busy]
        rv:32 = t1:32
        ret
    end

// set_app_id(arg0=WlWindow*, arg1=app_id_cstr)
align 16
set_app_id:
    do
        let win @ abi.arg0, app_id @ abi.arg1
        if win ~= 0 then
            mem64[win + WlWindow.app_id_ptr] = app_id
        end
        ret
    end

// set_config(arg0=WlWindow*, arg1=cfg_flags)
align 16
set_config:
    do
        let win @ abi.arg0, cfg @ abi.arg1
        if win ~= 0 then
            mem32[win + WlWindow.cfg_flags] = cfg:32
        end
        ret
    end

// fd(arg0=WlWindow*) -> ret0=fd (or -1)
align 16
fd:
    do
        let win @ abi.arg0, rv @ abi.ret0
        if win == 0 then
            rv = -1
            ret
        end
        rv = mem32[win + WlWindow.fd]
        if rv:32 <s 0 then
            rv = -1
        end
        ret
    end

// next_event(arg0=WlWindow*, arg1=wl.InputEvent*) -> ret0=1 popped / 0 empty
align 16
next_event:
    do
        let win @ abi.arg0, out @ abi.arg1, rv @ abi.ret0
        let head @ abi.arg2, tail @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
        if win == 0 then
            rv = 0
            ret
        end
        if out == 0 then
            rv = 0
            ret
        end
        head = mem32[win + WlWindow.ev_head]
        tail = mem32[win + WlWindow.ev_tail]
        if head:32 == tail:32 then
            rv = 0
            ret
        end
        t0:32 = head:32
        t0:32 &= wl.WIN_EV_FIFO_MASK
        t1:32 = t0:32
        t1:32 <<= 1
        t0:32 += t1:32
        t0 <<= 3
        t0 += win
        t0 += WlWindow.ev_fifo
        t1 = mem64[t0 + 0]
        mem64[out + 0] = t1
        t1 = mem64[t0 + 8]
        mem64[out + 8] = t1
        t1 = mem64[t0 + 16]
        mem64[out + 16] = t1
        head:32 += 1
        mem32[win + WlWindow.ev_head] = head:32
        rv = 1
        ret
    end

// state(arg0=WlWindow*) -> ret0=wl.WIN_STATE_*
align 16
state:
    do
        let win @ abi.arg0, rv @ abi.ret0
        if win == 0 then
            rv = 0
            ret
        end
        rv = mem32[win + WlWindow.win_state]
        ret
    end

// has_blur(arg0=WlWindow*) -> ret0=1 if org_kde_kwin_blur_manager bound, else 0
align 16
has_blur:
    do
        let win @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0
        if win == 0 then
            rv = 0
            ret
        end
        t0 = mem32[win + WlWindow.blur_mgr_id]
        if t0:32 ~= 0 then
            rv = 1
        else
            rv = 0
        end
        ret
    end

// take_keymap_fd(arg0=WlWindow*, arg1=u32* out_size) -> ret0=fd or -1
align 16
take_keymap_fd:
    do
        let win @ abi.arg0, out_sz @ abi.arg1, rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        if win == 0 then
            rv = -1
            ret
        end
        t0 = mem32[win + WlWindow.keymap_fd]
        if t0:32 <s 0 then
            rv = -1
            ret
        end
        if out_sz ~= 0 then
            t1 = mem32[win + WlWindow.keymap_size]
            mem32[out_sz] = t1:32
        end
        t1 = -1
        mem32[win + WlWindow.keymap_fd] = t1:32
        t1 = 0
        mem32[win + WlWindow.keymap_size] = t1:32
        rv:32 = t0:32
        ret
    end

// op(arg0=WlWindow*, arg1=op, arg2=arg0, arg3=arg1) -> ret0=0 ok / -err
align 16
op:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let win @ abi.s0, p0 @ abi.s1, p1 @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(tx: u8[160]), align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            p0 = a2                     // arg0
            p1 = a3                     // arg1
            t0:32 = a1:32               // op

            match t0
            when wl.WIN_OP_MOVE then
                t0 = mem32[win + WlWindow.seat_id]
                if t0:32 == 0 then
                    rv = 0
                    goto .done
                end
                mem32[stack + frame.tx + 8] = t0:32
                t0 = wl.WL_ID_TOPLEVEL
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (16 << 16) | wl.XDG_TOPLEVEL_REQ_MOVE
                mem32[stack + frame.tx + 4] = t0:32
                t0 = mem32[win + WlWindow.btn_serial]
                mem32[stack + frame.tx + 12] = t0:32
                a2 = 16

            when wl.WIN_OP_RESIZE then
                t0 = mem32[win + WlWindow.seat_id]
                if t0:32 == 0 then
                    rv = 0
                    goto .done
                end
                mem32[stack + frame.tx + 8] = t0:32
                t0 = wl.WL_ID_TOPLEVEL
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (20 << 16) | wl.XDG_TOPLEVEL_REQ_RESIZE
                mem32[stack + frame.tx + 4] = t0:32
                t0 = mem32[win + WlWindow.btn_serial]
                mem32[stack + frame.tx + 12] = t0:32
                mem32[stack + frame.tx + 16] = p0:32
                a2 = 20

            when wl.WIN_OP_MINIMIZE then
                t0 = wl.WL_ID_TOPLEVEL
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (8 << 16) | wl.XDG_TOPLEVEL_REQ_SET_MINIMIZED
                mem32[stack + frame.tx + 4] = t0:32
                a2 = 8

            when wl.WIN_OP_MAXIMIZE then
                t1 = 0
                if p0:32 == 2 then
                    t0 = mem32[win + WlWindow.win_state]
                    t0:32 &= wl.WIN_STATE_MAXIMIZED
                    if t0:32 == 0 then
                        t1 = 1
                    end
                else
                    if p0:32 ~= 0 then
                        t1 = 1
                    end
                end
                t0 = wl.WL_ID_TOPLEVEL
                mem32[stack + frame.tx + 0] = t0:32
                if t1:32 ~= 0 then
                    movi @t0, (8 << 16) | wl.XDG_TOPLEVEL_REQ_SET_MAXIMIZED
                else
                    movi @t0, (8 << 16) | wl.XDG_TOPLEVEL_REQ_UNSET_MAXIMIZED
                end
                mem32[stack + frame.tx + 4] = t0:32
                a2 = 8

            when wl.WIN_OP_FULLSCREEN then
                t1 = 0
                if p0:32 == 2 then
                    t0 = mem32[win + WlWindow.win_state]
                    t0:32 &= wl.WIN_STATE_FULLSCREEN
                    if t0:32 == 0 then
                        t1 = 1
                    end
                else
                    if p0:32 ~= 0 then
                        t1 = 1
                    end
                end
                t0 = wl.WL_ID_TOPLEVEL
                mem32[stack + frame.tx + 0] = t0:32
                if t1:32 ~= 0 then
                    movi @t0, (12 << 16) | wl.XDG_TOPLEVEL_REQ_SET_FULLSCREEN
                    mem32[stack + frame.tx + 4] = t0:32
                    t0 = 0
                    mem32[stack + frame.tx + 8] = t0:32
                    a2 = 12
                else
                    movi @t0, (8 << 16) | wl.XDG_TOPLEVEL_REQ_UNSET_FULLSCREEN
                    mem32[stack + frame.tx + 4] = t0:32
                    a2 = 8
                end

            when wl.WIN_OP_SET_CURSOR then
                t0 = mem32[win + WlWindow.cursor_dev_id]
                if t0:32 == 0 then
                    rv = 0
                    goto .done
                end
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (16 << 16) | wl.WP_CURSOR_SHAPE_DEV_REQ_SET_SHAPE
                mem32[stack + frame.tx + 4] = t0:32
                t0 = mem32[win + WlWindow.ptr_enter_ser]
                mem32[stack + frame.tx + 8] = t0:32
                mem32[stack + frame.tx + 12] = p0:32
                a2 = 16

            when wl.WIN_OP_SET_BLUR then
                t1 = mem32[win + WlWindow.blur_mgr_id]
                if t1:32 == 0 then
                    rv = 0
                    goto .done
                end
                if p0:32 ~= 0 then
                    t0 = mem32[win + WlWindow.blur_id]
                    if t0:32 ~= 0 then
                        rv = 0
                        goto .done
                    end
                    t0 = mem32[win + WlWindow.next_id]
                    mem32[win + WlWindow.blur_id] = t0:32
                    a0:32 = t0:32
                    a0:32 += 1
                    mem32[win + WlWindow.next_id] = a0:32
                    mem32[stack + frame.tx + 0] = t1:32
                    movi @a0, (16 << 16) | wl.KDE_BLUR_MGR_REQ_CREATE
                    mem32[stack + frame.tx + 4] = a0:32
                    mem32[stack + frame.tx + 8] = t0:32
                    a0 = wl.WL_ID_SURFACE
                    mem32[stack + frame.tx + 12] = a0:32
                    mem32[stack + frame.tx + 16] = t0:32
                    movi @a0, (8 << 16) | wl.KDE_BLUR_REQ_COMMIT
                    mem32[stack + frame.tx + 20] = a0:32
                    a0 = wl.WL_ID_SURFACE
                    mem32[stack + frame.tx + 24] = a0:32
                    movi @a0, (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
                    mem32[stack + frame.tx + 28] = a0:32
                    t0 = mem32[win + WlWindow.win_state]
                    t0:32 |= wl.WIN_STATE_BLUR
                    mem32[win + WlWindow.win_state] = t0:32
                    a2 = 32
                else
                    mem32[stack + frame.tx + 0] = t1:32
                    movi @t0, (12 << 16) | wl.KDE_BLUR_MGR_REQ_UNSET
                    mem32[stack + frame.tx + 4] = t0:32
                    t0 = wl.WL_ID_SURFACE
                    mem32[stack + frame.tx + 8] = t0:32
                    a2 = 12
                    t0 = mem32[win + WlWindow.blur_id]
                    if t0:32 ~= 0 then
                        t1 = 0
                        mem32[win + WlWindow.blur_id] = t1:32
                        mem32[stack + frame.tx + 12] = t0:32
                        movi @t1, (8 << 16) | wl.KDE_BLUR_REQ_RELEASE
                        mem32[stack + frame.tx + 16] = t1:32
                        a2 = 20
                    end
                    addr_stack @t1, frame.tx
                    t1 += a2
                    t0 = wl.WL_ID_SURFACE
                    mem32[t1 + 0] = t0:32
                    movi @t0, (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
                    mem32[t1 + 4] = t0:32
                    a2:32 += 8
                    t0 = mem32[win + WlWindow.win_state]
                    t0:32 &= ~wl.WIN_STATE_BLUR
                    mem32[win + WlWindow.win_state] = t0:32
                end

            when wl.WIN_OP_SET_TITLE then
                if p0 == 0 then
                    rv = -sys.EINVAL
                    goto .done
                end
                t0 = wl.WL_ID_TOPLEVEL
                mem32[stack + frame.tx + 0] = t0:32
                addr_stack @a0, frame.tx
                a0 += 8
                a1 = p0
                invoke append_str
                a2:32 = rv:32
                a2:32 += 8
                t0:32 = a2:32
                t0:32 <<= 16
                t0:32 |= wl.XDG_TOPLEVEL_REQ_SET_TITLE
                mem32[stack + frame.tx + 4] = t0:32

            when wl.WIN_OP_SET_MIN_SIZE then
                t0 = wl.WL_ID_TOPLEVEL
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (16 << 16) | wl.XDG_TOPLEVEL_REQ_SET_MIN_SIZE
                mem32[stack + frame.tx + 4] = t0:32
                mem32[stack + frame.tx + 8] = p0:32
                mem32[stack + frame.tx + 12] = p1:32
                a2 = 16

            when wl.WIN_OP_ACK_CONFIGURE then
                t0 = mem32[win + WlWindow.pending_ack]
                if t0:32 == 0 then
                    rv = 0
                    goto .done
                end
                t0 = 0
                mem32[win + WlWindow.pending_ack] = t0:32
                t0 = wl.WL_ID_XDG_SURF
                mem32[stack + frame.tx + 0] = t0:32
                movi @t0, (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
                mem32[stack + frame.tx + 4] = t0:32
                t0 = mem32[win + WlWindow.pending_cfg_ser]
                mem32[stack + frame.tx + 8] = t0:32
                t0 = mem32[win + WlWindow.pending_w]
                t1 = mem32[win + WlWindow.pending_h]
                if t0:32 == 0 then
                    t0 = mem32[win + WlWindow.width]
                end
                if t1:32 == 0 then
                    t1 = mem32[win + WlWindow.height]
                end
                a0 = wl.WL_ID_XDG_SURF
                mem32[stack + frame.tx + 12] = a0:32
                movi @a0, (24 << 16) | wl.XDG_SURFACE_REQ_SET_WINDOW_GEOMETRY
                mem32[stack + frame.tx + 16] = a0:32
                a0 = 0
                mem32[stack + frame.tx + 20] = a0:32
                mem32[stack + frame.tx + 24] = a0:32
                mem32[stack + frame.tx + 28] = t0:32
                mem32[stack + frame.tx + 32] = t1:32
                a2 = 36

            else
                rv = -sys.EINVAL
                goto .done
            end

            a0 = mem32[win + WlWindow.fd]
            addr_stack @a1, frame.tx
            a3 = -1
            invoke send_raw
        .done:
        end
        ret
    end

// present_xrgb32(arg0=WlWindow*, arg1=u32* xrgb_pixels) -> ret0=0 ok / -err
align 16
present_xrgb32:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, win @ abi.s0, src @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a1 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            src = a1
            invoke backbuf_ptr
            if rv == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            a0 := rv
            a1 = src
            a2 = mem64[win + WlWindow.frame_bytes]
            invoke mem.copy
            a0 = win
            invoke commit_backbuf
        .done:
        end
        ret
    end

// present_argb32(arg0=WlWindow*, arg1=u32* argb_pixels) -> ret0=0 ok / -err
align 16
present_argb32:
    do
        goto present_xrgb32
    end

// present_rgba32(arg0=WlWindow*, arg1=u32* rgba_pixels) -> ret0=0 ok / -err
align 16
present_rgba32:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, win @ abi.s0, src @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            if a0 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            if a1 == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            win = a0
            src = a1
            invoke backbuf_ptr
            if rv == 0 then
                rv = -sys.EINVAL
                goto .done
            end
            a0 := rv
            a2 = mem64[win + WlWindow.frame_bytes]
            movi @a3, 0xff000000
            t0 = mem32[win + WlWindow.win_state]
            t0:32 &= wl.WIN_STATE_ALPHA
            if t0:32 ~= 0 then
                a3 = 0
            end
            t0 = 0
            while t0 <u a2 do
                t1 = mem32[src + t0]
                if_arch aarch64
                    rev @t1:32, @t1:32
                    ror @t1:32, @t1:32, 8
                else
                    bswap @t1:32
                    ror @t1:32, 8
                end
                t1:32 |= a3:32
                mem32[a0 + t0] = t1:32
                t0 += 4
            end
            a0 = win
            invoke commit_backbuf
        .done:
        end
        ret
    end

// close(arg0=WlWindow*) -> ret0=0
align 16
close:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, win @ abi.s0
        frame save abi.lr, abi.s0, align 16
            if a0 == 0 then
                rv = 0
                goto .done
            end
            win = a0
            a0 = mem64[win + WlWindow.shm_ptr]
            if a0 ~= 0 then
                a1 = mem64[win + WlWindow.shm_size]
                invoke linux.munmap
                t0 = 0
                mem64[win + WlWindow.shm_ptr] = t0
            end
            a0 = mem32[win + WlWindow.shm_fd]
            if a0:32 >=s 0 then
                invoke linux.close
                t0 = -1
                mem32[win + WlWindow.shm_fd] = t0:32
            end
            a0 = mem32[win + WlWindow.keymap_fd]
            if a0:32 >=s 0 then
                invoke linux.close
                t0 = -1
                mem32[win + WlWindow.keymap_fd] = t0:32
            end
            while win == win do
                t0 = mem32[win + WlWindow.rx_fd_head]
                t1 = mem32[win + WlWindow.rx_fd_tail]
                if t0:32 == t1:32 then
                    break
                end
                t1:32 = t0:32
                t1:32 &= WL_RX_FD_CAP - 1
                t1 <<= 2
                t1 += win
                a0 = mem32[t1 + WlWindow.rx_fds]
                t0:32 += 1
                mem32[win + WlWindow.rx_fd_head] = t0:32
                if a0:32 >=s 0 then
                    invoke linux.close
                end
            end
            a0 = mem32[win + WlWindow.fd]
            if a0:32 >=s 0 then
                invoke linux.close
                t0 = -1
                mem32[win + WlWindow.fd] = t0:32
            end
            rv = 0
        .done:
        end
        ret
    end

// Wayland protocol interface names and static strings
wl_s_comp:    byte "wl_compositor", 0
wl_s_shm:     byte "wl_shm", 0
wl_s_xdg:     byte "xdg_wm_base", 0
wl_s_seat:    byte "wl_seat", 0
wl_s_decor:   byte "zxdg_decoration_manager_v1", 0
wl_s_cursor:  byte "wp_cursor_shape_manager_v1", 0
wl_s_blur:    byte "org_kde_kwin_blur_manager", 0
wl_s_dmabuf:  byte "zwp_linux_dmabuf_v1", 0
wl_s_memfd:   byte "kyogre-wl", 0
wl_s_env_wl:  byte "WAYLAND_DISPLAY=", 0
wl_s_env_xdg: byte "XDG_RUNTIME_DIR=", 0
wl_s_appid:   byte "kyogre", 0
end
