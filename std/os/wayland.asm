// std/os/wayland.asm — Layer 2: Zero-Dependency Native Wayland Wire-Protocol Client (x86-64)
// Dependencies: Layer 0 (abi/linux, abi/wayland), Layer 1 (mem), Layer 2 (os/linux text+ipc).
// ZERO libwayland-client, ZERO libc, ZERO hidden globals (caller owns WlWindow & LinuxInput).
// Speaks raw AF_UNIX Wayland binary wire protocol + memfd_create + SCM_RIGHTS wl_shm double-buffering
// + xdg_wm_base toplevel + wl_keyboard/wl_pointer input. All routines contract-verified!

if_arch x86_64
bits 64

import "../abi/linux.asm" as sys
import "../abi/wayland.asm" as wl
import "../mem.asm" as mem
import "linux.asm" as linux

WL_RX_BUF_CAP = 8192

// Caller-owned Wayland window state (8336 bytes: 144B header + 8192B wire RX ring buffer)
struct WlWindow
    fd:          i32            // +0   Wayland AF_UNIX socket fd (-1 if closed)
    shm_fd:      i32            // +4   memfd_create fd (-1 if closed)
    shm_ptr:     u64            // +8   mmap base of 2x (width*height*4) SHM pool
    shm_size:    u64            // +16  total mapped SHM bytes
    frame_bytes: u64            // +24  single framebuffer size = width * height * 4
    input_ptr:   u64            // +32  pointer to caller-owned wl.LinuxInput
    width:       u32            // +40
    height:      u32            // +44
    buf_idx:     u32            // +48  active backbuffer index (0 or 1)
    flags:       u32            // +52  WL_F_* bitmask
    rx_len:      u32            // +56  buffered unread bytes in rx_buf
    decor_name:  u32            // +60  zxdg_decoration_manager_v1 global name
    comp_name:   u32            // +64  global registry names
    shm_name:    u32            // +68
    xdg_name:    u32            // +72
    seat_name:   u32            // +76
    comp_ver:    u32            // +80
    xdg_ver:     u32            // +84
    seat_ver:    u32            // +88
    next_id:     u32            // +92  strictly monotonic Wayland new_id allocator
    seat_id:     u32            // +96  bound wl_seat object id (0 if none)
    kbd_id:      u32            // +100 bound wl_keyboard object id (0 if none)
    ptr_id:      u32            // +104 bound wl_pointer object id (0 if none)
    pool_id:     u32            // +108 active wl_shm_pool object id (0 if none)
    buf0_id:     u32            // +112 active wl_buffer[0] object id
    buf1_id:     u32            // +116 active wl_buffer[1] object id
    btn_serial:  u32            // +120 latest wl_pointer.button serial (for xdg_toplevel.move)
    dmabuf_name:  u32           // +124 zwp_linux_dmabuf_v1 global name
    dmabuf_ver:   u32           // +128 zwp_linux_dmabuf_v1 version (clamped to 3)
    dmabuf_id:    u32           // +132 bound zwp_linux_dmabuf_v1 object id (0 if unavailable)
    tracked_id:   u32[4]        // +136..151 swapchain wl_buffer IDs tracked for wl_buffer.release
    tracked_busy: u32[4]        // +152..167 1=compositor owns buffer, 0=released/free
    app_id_ptr:   u64           // +168..175 optional cstr app_id (set via wl_set_app_id before wl_open; default "kyogre")
    rx_buf:       u8[WL_RX_BUF_CAP] // +176..8367
end
assert WlWindow.SIZE == 8368
assert WlWindow.rx_buf == 176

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

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract wl_env_lookup
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rdi, r8, r9, flags
    stack_max 0
    stack_net 0
end

contract wl_append_str
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, r8, flags
    stack_max 0
    stack_net 0
end

contract wl_send_raw
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

contract wl_dispatch_one
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract wl_poll
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 528
    stack_net 0
end

contract wl_open
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1120
    stack_net 0
end

contract wl_resize
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 352
    stack_net 0
end

contract wl_start_move
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract wl_backbuf_ptr
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract wl_commit_backbuf
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract wl_has_dmabuf
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract wl_create_dmabuf_buffer
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 288
    stack_net 0
end

contract wl_destroy_buffer
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract wl_present_buffer
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract wl_track_buffer
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, flags
    stack_max 0
    stack_net 0
end

contract wl_buffer_busy
    inputs    rdi, rsi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract wl_set_app_id
    inputs    rdi, rsi
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract wl_present_xrgb32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 320
    stack_net 0
end

contract wl_present_rgba32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 320
    stack_net 0
end

contract wl_close
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// wl_env_lookup(rdi=char** envp, rsi=key_with_eq_cstr e.g. "WAYLAND_DISPLAY=") -> rax=val_cstr or 0
wl_env_lookup:
    test rdi, rdi
    jz .not_found
    test rsi, rsi
    jz .not_found
.env_lp:
    mov r8, [rdi]
    test r8, r8
    jz .not_found
    mov r9, rsi
    mov rdx, r8
.cmp_lp:
    mov al, [r9]
    test al, al
    jz .match
    mov cl, [rdx]
    cmp al, cl
    jne .next_env
    add r9, 1
    add rdx, 1
    jmp .cmp_lp
.match:
    mov rax, rdx
    ret
.next_env:
    add rdi, 8
    jmp .env_lp
.not_found:
    xor eax, eax
    ret

// wl_send_raw(edi=sock_fd, rsi=buf, rdx=len, ecx=opt_fd_or_neg1) -> rax=0 ok / -err
// Sends len bytes via sendmsg(MSG_NOSIGNAL), attaching opt_fd via SCM_RIGHTS when ecx >= 0.
wl_send_raw:
    frame save rbx, r12, r13, locals(iov: sys.Iovec, msg: sys.Msghdr, cmsg: sys.CmsghdrFd), align 16
        mov ebx, edi                // sock_fd
        mov r12, rsi                // cur_buf
        mov r13, rdx                // rem_len
        mov [rsp + frame.cmsg + sys.CmsghdrFd.fd], ecx
    .lp:
        test r13, r13
        jz .ok
        mov [rsp + frame.iov + sys.Iovec.iov_base], r12
        mov [rsp + frame.iov + sys.Iovec.iov_len], r13
        mov qword [rsp + frame.msg + sys.Msghdr.msg_name], 0
        mov dword [rsp + frame.msg + sys.Msghdr.msg_namelen], 0
        lea rax, [rsp + frame.iov]
        mov [rsp + frame.msg + sys.Msghdr.msg_iov], rax
        mov qword [rsp + frame.msg + sys.Msghdr.msg_iovlen], 1
        mov qword [rsp + frame.msg + sys.Msghdr.msg_control], 0
        mov qword [rsp + frame.msg + sys.Msghdr.msg_controllen], 0
        mov dword [rsp + frame.msg + sys.Msghdr.msg_flags], 0

        mov eax, [rsp + frame.cmsg + sys.CmsghdrFd.fd]
        cmp eax, 0
        jl .do_send
        mov qword [rsp + frame.cmsg + sys.CmsghdrFd.cmsg_len], sys.CMSG_LEN_FD
        mov dword [rsp + frame.cmsg + sys.CmsghdrFd.cmsg_level], sys.SOL_SOCKET
        mov dword [rsp + frame.cmsg + sys.CmsghdrFd.cmsg_type], sys.SCM_RIGHTS
        lea rax, [rsp + frame.cmsg]
        mov [rsp + frame.msg + sys.Msghdr.msg_control], rax
        mov qword [rsp + frame.msg + sys.Msghdr.msg_controllen], sys.CMSG_SPACE_FD
    .do_send:
        mov edi, ebx
        lea rsi, [rsp + frame.msg]
        mov edx, sys.MSG_NOSIGNAL
        call linux.sendmsg
        test rax, rax
        jg .sent
        cmp rax, -sys.EINTR
        je .lp
        cmp rax, -sys.EAGAIN
        je .lp
        jmp .done                   // negative -errno
    .sent:
        // Only attach SCM_RIGHTS fd once (on first chunk)
        mov dword [rsp + frame.cmsg + sys.CmsghdrFd.fd], -1
        add r12, rax
        sub r13, rax
        jmp .lp
    .ok:
        xor eax, eax
    .done:
    end
    ret

// wl_dispatch_one(rdi=WlWindow*, rsi=u8* msg_ptr, edx=msg_size) -> rax=0 ok / -err
// Handles a single complete Wayland server event (msg_size >= 8).
wl_dispatch_one:
    frame save rbx, r12, locals(tx: u32[8]), align 16
        mov rbx, rdi                // WlWindow*
        mov r12, rsi                // msg_ptr
        mov r8d, [r12 + 0]          // obj_id
        mov r9d, [r12 + 4]
        and r9d, 0xffff             // opcode

        // 0. wl_display.error(object_id, code, message) [obj=1, op=0] -> log error & return -EPROTO
        cmp r8d, wl.WL_ID_DISPLAY
        jne .chk_reg
        test r9d, r9d
        jnz .ok
        cmp edx, 20
        jb .disp_err_ret
        mov eax, [r12 + 16]         // msg_len (includes NUL)
        test eax, eax
        jz .disp_err_ret
        sub eax, 1                  // strip NUL
        lea ecx, [edx - 20]
        cmp eax, ecx
        jbe .disp_err_wr
        mov eax, ecx
    .disp_err_wr:
        mov edi, 2                  // stderr
        lea rsi, [r12 + 20]
        mov edx, eax
        call linux.write_all
    .disp_err_ret:
        mov rax, -sys.EPIPE
        jmp .done

    .chk_reg:
        // 1. wl_registry.global(name, interface_str, version)
        cmp r8d, wl.WL_ID_REGISTRY
        jne .chk_cb
        test r9d, r9d               // WL_REGISTRY_EV_GLOBAL = 0
        jnz .ok
        cmp edx, 20
        jb .ok
        mov r10d, [r12 + 8]         // global name
        mov r11d, [r12 + 12]        // str_len (includes NUL)
        test r11d, r11d
        jz .ok
        // Compute padded string end -> version offset = 16 + ((str_len + 3) & ~3)
        lea eax, [r11d + 3]
        and eax, -4
        add eax, 16
        lea ecx, [eax + 4]
        cmp ecx, edx
        ja .ok
        mov ecx, [r12 + rax]        // global version
        lea rdi, [r12 + 16]         // interface string

        // Match "wl_compositor" (14 bytes including NUL)
        cmp r11d, 14
        jne .chk_shm
        lea rsi, [rel wl_s_comp]
        mov edx, 14
        push r10
        push rcx
        call mem.eq
        pop rcx
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + WlWindow.comp_name], r10d
        cmp ecx, 4
        jbe .cv_ok
        mov ecx, 4
    .cv_ok:
        mov [rbx + WlWindow.comp_ver], ecx
        or dword [rbx + WlWindow.flags], WL_F_HAS_COMP
        jmp .ok

    .chk_shm:
        // Match "wl_shm" (7 bytes including NUL)
        cmp r11d, 7
        jne .chk_xdg
        lea rsi, [rel wl_s_shm]
        mov edx, 7
        push r10
        call mem.eq
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + WlWindow.shm_name], r10d
        or dword [rbx + WlWindow.flags], WL_F_HAS_SHM
        jmp .ok

    .chk_xdg:
        // Match "xdg_wm_base" (12 bytes including NUL)
        cmp r11d, 12
        jne .chk_seat
        lea rsi, [rel wl_s_xdg]
        mov edx, 12
        push r10
        push rcx
        call mem.eq
        pop rcx
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + WlWindow.xdg_name], r10d
        cmp ecx, 2
        jbe .xv_ok
        mov ecx, 2
    .xv_ok:
        mov [rbx + WlWindow.xdg_ver], ecx
        or dword [rbx + WlWindow.flags], WL_F_HAS_XDG
        jmp .ok

    .chk_seat:
        // Match "wl_seat" (8 bytes including NUL)
        cmp r11d, 8
        jne .chk_decor
        lea rsi, [rel wl_s_seat]
        mov edx, 8
        push r10
        push rcx
        call mem.eq
        pop rcx
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + WlWindow.seat_name], r10d
        cmp ecx, 5
        jbe .sv_ok
        mov ecx, 5
    .sv_ok:
        mov [rbx + WlWindow.seat_ver], ecx
        or dword [rbx + WlWindow.flags], WL_F_HAS_SEAT
        jmp .ok

    .chk_decor:
        // Match "zxdg_decoration_manager_v1" (27 bytes including NUL)
        cmp r11d, 27
        jne .chk_dmabuf
        lea rsi, [rel wl_s_decor]
        mov edx, 27
        push r10
        call mem.eq
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + WlWindow.decor_name], r10d
        or dword [rbx + WlWindow.flags], WL_F_HAS_DECOR
        jmp .ok

    .chk_dmabuf:
        // Match "zwp_linux_dmabuf_v1" (20 bytes including NUL, requires v2+ for create_immed)
        cmp r11d, 20
        jne .ok
        cmp ecx, 2
        jb .ok
        lea rsi, [rel wl_s_dmabuf]
        mov edx, 20
        push r10
        push rcx
        call mem.eq
        pop rcx
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + WlWindow.dmabuf_name], r10d
        cmp ecx, 3
        jbe .dv_ok
        mov ecx, 3
    .dv_ok:
        mov [rbx + WlWindow.dmabuf_ver], ecx
        or dword [rbx + WlWindow.flags], WL_F_HAS_DMABUF
        jmp .ok

    .chk_cb:
        // 2. wl_callback.done (id 3)
        cmp r8d, wl.WL_ID_SYNC_CB
        jne .chk_xdg_wm
        or dword [rbx + WlWindow.flags], WL_F_SYNC_DONE
        jmp .ok

    .chk_xdg_wm:
        // 3. xdg_wm_base.ping(serial) -> reply xdg_wm_base.pong(serial)
        cmp r8d, wl.WL_ID_XDG_WM
        jne .chk_xdg_surf
        test r9d, r9d               // XDG_WM_BASE_EV_PING = 0
        jnz .ok
        cmp edx, 12
        jb .ok
        mov eax, [r12 + 8]          // serial
        mov dword [rsp + frame.tx + 0], wl.WL_ID_XDG_WM
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.XDG_WM_BASE_REQ_PONG
        mov [rsp + frame.tx + 8], eax
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 12
        mov ecx, -1
        call wl_send_raw
        jmp .done

    .chk_xdg_surf:
        // 4. xdg_surface.configure(serial) -> reply xdg_surface.ack_configure(serial)
        cmp r8d, wl.WL_ID_XDG_SURF
        jne .chk_toplevel
        test r9d, r9d               // XDG_SURFACE_EV_CONFIGURE = 0
        jnz .ok
        cmp edx, 12
        jb .ok
        mov eax, [r12 + 8]          // serial
        mov dword [rsp + frame.tx + 0], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
        mov [rsp + frame.tx + 8], eax
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 12
        mov ecx, -1
        call wl_send_raw
        or dword [rbx + WlWindow.flags], WL_F_CONFIGURED
        jmp .done

    .chk_toplevel:
        // 5. xdg_toplevel.close() -> input.quit_req = 1; configure(w, h, ...) -> update input
        cmp r8d, wl.WL_ID_TOPLEVEL
        jne .chk_seat_ev
        mov r10, [rbx + WlWindow.input_ptr]
        test r10, r10
        jz .ok
        cmp r9d, wl.XDG_TOPLEVEL_EV_CLOSE
        jne .chk_tl_cfg
        mov dword [r10 + wl.LinuxInput.quit_req], 1
        jmp .ok
    .chk_tl_cfg:
        test r9d, r9d               // XDG_TOPLEVEL_EV_CONFIGURE = 0
        jnz .ok
        cmp edx, 16
        jb .ok
        mov eax, [r12 + 8]          // suggested width (0 = client chooses)
        mov ecx, [r12 + 12]         // suggested height
        test eax, eax
        jz .ok
        test ecx, ecx
        jz .ok
        mov [r10 + wl.LinuxInput.client_w], eax
        mov [r10 + wl.LinuxInput.client_h], ecx
        mov dword [r10 + wl.LinuxInput.resized], 1
        jmp .ok

    .chk_seat_ev:
        // 6. wl_seat.capabilities(caps) -> bind keyboard and pointer with strictly monotonic IDs
        mov eax, [rbx + WlWindow.seat_id]
        test eax, eax
        jz .chk_kbd
        cmp r8d, eax
        jne .chk_kbd
        test r9d, r9d               // WL_SEAT_EV_CAPABILITIES = 0
        jnz .ok
        cmp edx, 12
        jb .ok
        mov r10d, [r12 + 8]         // caps
        test r10d, wl.WL_SEAT_CAP_KEYBOARD
        jz .seat_ptr
        test dword [rbx + WlWindow.flags], WL_F_HAS_KBD
        jnz .seat_ptr
        or dword [rbx + WlWindow.flags], WL_F_HAS_KBD
        mov eax, [rbx + WlWindow.next_id]
        mov [rbx + WlWindow.kbd_id], eax
        add dword [rbx + WlWindow.next_id], 1
        mov ecx, [rbx + WlWindow.seat_id]
        mov [rsp + frame.tx + 0], ecx
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.WL_SEAT_REQ_GET_KEYBOARD
        mov [rsp + frame.tx + 8], eax
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 12
        mov ecx, -1
        push r10
        call wl_send_raw
        pop r10
    .seat_ptr:
        test r10d, wl.WL_SEAT_CAP_POINTER
        jz .ok
        test dword [rbx + WlWindow.flags], WL_F_HAS_PTR
        jnz .ok
        or dword [rbx + WlWindow.flags], WL_F_HAS_PTR
        mov eax, [rbx + WlWindow.next_id]
        mov [rbx + WlWindow.ptr_id], eax
        add dword [rbx + WlWindow.next_id], 1
        mov ecx, [rbx + WlWindow.seat_id]
        mov [rsp + frame.tx + 0], ecx
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.WL_SEAT_REQ_GET_POINTER
        mov [rsp + frame.tx + 8], eax
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 12
        mov ecx, -1
        call wl_send_raw
        jmp .done

    .chk_kbd:
        // 7. wl_keyboard.key(serial, time, key, state)
        mov eax, [rbx + WlWindow.kbd_id]
        test eax, eax
        jz .chk_ptr
        cmp r8d, eax
        jne .chk_ptr
        cmp r9d, wl.WL_KEYBOARD_EV_KEY
        jne .ok
        cmp edx, 24
        jb .ok
        mov r10, [rbx + WlWindow.input_ptr]
        test r10, r10
        jz .ok
        mov eax, [r12 + 16]         // key (evdev scancode)
        mov ecx, [r12 + 20]         // state (0=up, 1=down)
        and eax, 0xff
        test ecx, ecx
        jz .kbd_rel
        or byte [r10 + wl.LinuxInput.key_down + rax], 3  // bit0=held, bit1=latched press pulse
        cmp eax, wl.LINUX_KEY_ESC
        jne .ok
        mov dword [r10 + wl.LinuxInput.quit_req], 1
        jmp .ok
    .kbd_rel:
        and byte [r10 + wl.LinuxInput.key_down + rax], 2 // clear held, preserve latched pulse
        jmp .ok

    .chk_ptr:
        // 8. wl_pointer.enter(0)/motion(2)/button(3)
        mov eax, [rbx + WlWindow.ptr_id]
        test eax, eax
        jz .chk_buf_rel
        cmp r8d, eax
        jne .chk_buf_rel
        mov r10, [rbx + WlWindow.input_ptr]
        test r10, r10
        jz .ok
        cmp r9d, wl.WL_POINTER_EV_MOTION
        jne .chk_ptr_enter
        cmp edx, 20
        jb .ok
        mov eax, [r12 + 12]         // wl_fixed_t x (24.8)
        sar eax, 8
        mov ecx, [r12 + 16]         // wl_fixed_t y (24.8)
        sar ecx, 8
        mov [r10 + wl.LinuxInput.mouse_x], eax
        mov [r10 + wl.LinuxInput.mouse_y], ecx
        jmp .ok
    .chk_ptr_enter:
        test r9d, r9d               // WL_POINTER_EV_ENTER = 0
        jnz .chk_ptr_btn
        cmp edx, 24
        jb .ok
        mov eax, [r12 + 16]
        sar eax, 8
        mov ecx, [r12 + 20]
        sar ecx, 8
        mov [r10 + wl.LinuxInput.mouse_x], eax
        mov [r10 + wl.LinuxInput.mouse_y], ecx
        jmp .ok
    .chk_ptr_btn:
        cmp r9d, wl.WL_POINTER_EV_BUTTON
        jne .ok
        cmp edx, 24
        jb .ok
        mov eax, [r12 + 8]          // button event serial (for xdg_toplevel.move)
        mov [rbx + WlWindow.btn_serial], eax
        mov eax, [r12 + 16]         // Linux BTN_*
        mov ecx, [r12 + 20]         // state (0=up, 1=down)
        mov edx, 1
        cmp eax, wl.LINUX_BTN_LEFT
        je .upd_btn
        mov edx, 2
        cmp eax, wl.LINUX_BTN_RIGHT
        je .upd_btn
        mov edx, 4
        cmp eax, wl.LINUX_BTN_MIDDLE
        jne .ok
    .upd_btn:
        test ecx, ecx
        jz .btn_up
        or [r10 + wl.LinuxInput.mouse_buttons], edx
        shl edx, 8                  // latch click pulse in bits [10:8] so fast taps never drop!
        or [r10 + wl.LinuxInput.mouse_buttons], edx
        jmp .ok
    .btn_up:
        not edx
        and [r10 + wl.LinuxInput.mouse_buttons], edx
        jmp .ok
    .chk_buf_rel:
        // 9. wl_buffer.release() [opcode 0, size 8] -> mark swapchain slot free for zero-wait reuse!
        test r9d, r9d
        jnz .ok
        cmp edx, 8
        jb .ok
        xor ecx, ecx
    .rel_lp:
        cmp ecx, 4
        jae .ok
        cmp [rbx + WlWindow.tracked_id + rcx * 4], r8d
        je .rel_hit
        add ecx, 1
        jmp .rel_lp
    .rel_hit:
        mov dword [rbx + WlWindow.tracked_busy + rcx * 4], 0
    .ok:
        xor eax, eax
    .done:
    end
    ret

wl_s_comp:  byte "wl_compositor", 0
wl_s_shm:   byte "wl_shm", 0
wl_s_xdg:   byte "xdg_wm_base", 0
wl_s_seat:  byte "wl_seat", 0
wl_s_decor:  byte "zxdg_decoration_manager_v1", 0
wl_s_dmabuf: byte "zwp_linux_dmabuf_v1", 0
wl_s_memfd:  byte "kyogre-wl", 0

// wl_poll(rdi=WlWindow*, esi=timeout_ms) -> rax=0 ok / -err
// Polls Wayland fd, drains available wire bytes (closing any SCM_RIGHTS fds), and dispatches events.
wl_poll:
    frame save rbx, r12, r13, r14, locals(pfd: sys.PollFd, iov: sys.Iovec, msg: sys.Msghdr, cbuf: u8[128]), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov r12d, esi               // timeout_ms
        mov eax, [rbx + WlWindow.fd]
        cmp eax, 0
        jl .bad

        mov [rsp + frame.pfd + sys.PollFd.fd], eax
        mov word [rsp + frame.pfd + sys.PollFd.events], sys.POLLIN
        mov word [rsp + frame.pfd + sys.PollFd.revents], 0
        lea rdi, [rsp + frame.pfd]
        mov esi, 1
        mov edx, r12d
        call linux.poll
        test rax, rax
        jl .poll_err
        jz .parse                   // timeout: still parse any buffered bytes
        test word [rsp + frame.pfd + sys.PollFd.revents], sys.POLLERR | sys.POLLHUP
        jnz .hup

    .recv_lp:
        mov r13d, [rbx + WlWindow.rx_len]
        mov eax, WL_RX_BUF_CAP
        sub eax, r13d
        jz .parse                   // rx_buf full: drain before reading more
        lea rcx, [rbx + WlWindow.rx_buf]
        add rcx, r13
        mov [rsp + frame.iov + sys.Iovec.iov_base], rcx
        mov [rsp + frame.iov + sys.Iovec.iov_len], rax
        mov qword [rsp + frame.msg + sys.Msghdr.msg_name], 0
        mov dword [rsp + frame.msg + sys.Msghdr.msg_namelen], 0
        lea rax, [rsp + frame.iov]
        mov [rsp + frame.msg + sys.Msghdr.msg_iov], rax
        mov qword [rsp + frame.msg + sys.Msghdr.msg_iovlen], 1
        lea rax, [rsp + frame.cbuf]
        mov [rsp + frame.msg + sys.Msghdr.msg_control], rax
        mov qword [rsp + frame.msg + sys.Msghdr.msg_controllen], 128
        mov dword [rsp + frame.msg + sys.Msghdr.msg_flags], 0

        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.msg]
        mov edx, sys.MSG_DONTWAIT
        call linux.recvmsg
        test rax, rax
        jg .got_bytes
        jz .hup                     // EOF: compositor closed connection
        cmp rax, -sys.EAGAIN
        je .parse
        cmp rax, -sys.EINTR
        je .recv_lp
        jmp .done

    .got_bytes:
        add [rbx + WlWindow.rx_len], eax
        // Close any ancillary SCM_RIGHTS fds (e.g. wl_keyboard.keymap) to prevent fd leaks!
        mov r14, [rsp + frame.msg + sys.Msghdr.msg_controllen]
        cmp r14, 20
        jb .parse
        xor r13d, r13d              // cmsg offset
    .cmsg_lp:
        lea rax, [r13 + 16]
        cmp rax, r14
        ja .parse
        lea rcx, [rsp + frame.cbuf]
        add rcx, r13
        mov r8, [rcx + sys.CmsghdrFd.cmsg_len]
        cmp r8, 16
        jb .parse
        lea rax, [r13 + r8]
        cmp rax, r14
        ja .parse
        cmp dword [rcx + sys.CmsghdrFd.cmsg_level], sys.SOL_SOCKET
        jne .cmsg_nx
        cmp dword [rcx + sys.CmsghdrFd.cmsg_type], sys.SCM_RIGHTS
        jne .cmsg_nx
        // Close each 4-byte int fd in [16 .. cmsg_len)
        mov r9d, 16
    .fd_lp:
        lea rax, [r9 + 4]
        cmp rax, r8
        ja .cmsg_nx
        lea rcx, [rsp + frame.cbuf]
        add rcx, r13
        mov edi, [rcx + r9]
        push r8
        push r9
        call linux.close
        pop r9
        pop r8
        add r9, 4
        jmp .fd_lp
    .cmsg_nx:
        add r8, 7
        and r8, -8
        add r13, r8
        jmp .cmsg_lp

    .parse:
        xor r13d, r13d              // cursor inside rx_buf
        mov r14d, [rbx + WlWindow.rx_len]
    .msg_lp:
        mov eax, r14d
        sub eax, r13d
        cmp eax, 8
        jb .compact
        lea rsi, [rbx + WlWindow.rx_buf]
        add rsi, r13
        mov edx, [rsi + 4]
        shr edx, 16                 // msg_size
        cmp edx, 8
        jb .hup                     // corrupt wire framing
        cmp edx, eax
        ja .compact                 // partial message; wait for next recv
        mov rdi, rbx
        push rdx
        call wl_dispatch_one
        pop rdx
        test rax, rax
        jnz .done
        add r13d, edx
        jmp .msg_lp

    .compact:
        mov eax, r14d
        sub eax, r13d
        mov [rbx + WlWindow.rx_len], eax
        test r13d, r13d
        jz .ok
        test eax, eax
        jz .recv_lp                 // drained full buffer; non-blockingly check for more queued events
        lea rdi, [rbx + WlWindow.rx_buf]
        lea rsi, [rbx + WlWindow.rx_buf]
        add rsi, r13
        mov edx, eax
        call mem.copy
        jmp .recv_lp                // non-blockingly drain any remaining queued events
    .ok:
        xor eax, eax
        jmp .done
    .poll_err:
        cmp rax, -sys.EINTR
        je .ok
        jmp .done
    .hup:
        mov rcx, [rbx + WlWindow.input_ptr]
        test rcx, rcx
        jz .hup_ret
        mov dword [rcx + wl.LinuxInput.quit_req], 1
    .hup_ret:
        mov rax, -sys.EPIPE
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// Internal helper: append_str_pad(rdi=u8* dst, rsi=cstr) -> rax=total_bytes_written (4 + padded_len)
// Writes Wayland wire string: u32 (len+1) + bytes + NUL + 0..3 zero pad bytes.
wl_append_str:
    xor ecx, ecx
.len_lp:
    cmp byte [rsi + rcx], 0
    je .got_len
    add ecx, 1
    cmp ecx, 120
    jb .len_lp
.got_len:
    lea edx, [ecx + 1]              // len including NUL
    mov [rdi], edx
    xor eax, eax
.cp_lp:
    cmp eax, ecx
    je .cp_nul
    mov r8b, [rsi + rax]
    mov [rdi + 4 + rax], r8b
    add eax, 1
    jmp .cp_lp
.cp_nul:
    mov byte [rdi + 4 + rax], 0
    add eax, 1
.pad_lp:
    test eax, 3
    jz .pad_done
    mov byte [rdi + 4 + rax], 0
    add eax, 1
    jmp .pad_lp
.pad_done:
    lea eax, [eax + 4]
    ret

// wl_open(rdi=WlWindow*, rsi=LinuxInput*, rdx=envp, ecx=width, r8d=height, r9=title_cstr) -> rax=0 ok / -err
wl_open:
    frame save rbx, r12, r13, r14, r15, locals(sa: sys.SockAddrUn, tx: u8[256]), align 16
        test rdi, rdi
        jz .bad
        test rdx, rdx
        jz .bad
        test ecx, ecx
        jz .bad
        test r8d, r8d
        jz .bad
        mov rbx, rdi                // WlWindow*
        mov r12, rsi                // LinuxInput*
        mov r13, rdx                // envp
        mov r14d, ecx               // width
        mov r15d, r8d               // height
        mov [rsp + frame.tx + 240], r9 // stash title_cstr safely at top of tx scratch
        mov rax, [rbx + WlWindow.app_id_ptr]
        mov [rsp + frame.tx + 248], rax // preserve optional pre-open app_id_ptr across mem.zero

        // Zero WlWindow & optional LinuxInput
        mov rdi, rbx
        mov esi, WlWindow.SIZE
        call mem.zero
        mov rax, [rsp + frame.tx + 248]
        mov [rbx + WlWindow.app_id_ptr], rax
        mov dword [rbx + WlWindow.fd], -1
        mov dword [rbx + WlWindow.shm_fd], -1
        mov dword [rbx + WlWindow.next_id], wl.WL_ID_TOPLEVEL + 1 // 10: strictly monotonic dynamic IDs!
        mov [rbx + WlWindow.input_ptr], r12
        mov [rbx + WlWindow.width], r14d
        mov [rbx + WlWindow.height], r15d
        test r12, r12
        jz .no_inp_z
        mov rdi, r12
        mov esi, wl.LinuxInput.SIZE
        call mem.zero
        mov [r12 + wl.LinuxInput.client_w], r14d
        mov [r12 + wl.LinuxInput.client_h], r15d
    .no_inp_z:

        // 1. Resolve Wayland socket path: WAYLAND_DISPLAY (+ XDG_RUNTIME_DIR if relative)
        mov rdi, r13
        lea rsi, [rel .s_env_wl]
        call wl_env_lookup
        test rax, rax
        jz .no_env
        mov r12, rax                // WAYLAND_DISPLAY value

        xor eax, eax
        cmp byte [r12], '/'
        je .have_xdg
        mov rdi, r13
        lea rsi, [rel .s_env_xdg]
        call wl_env_lookup
        test rax, rax
        jz .no_env
    .have_xdg:
        mov r13, rax                // XDG_RUNTIME_DIR (or 0 if WAYLAND_DISPLAY is absolute)

        lea rdi, [rsp + frame.sa]
        mov esi, sys.SockAddrUn.SIZE
        call mem.zero
        mov word [rsp + frame.sa + sys.SockAddrUn.sun_family], sys.AF_UNIX
        lea r8, [rsp + frame.sa + sys.SockAddrUn.sun_path]
        xor r9d, r9d                // path cursor (max 107)

        test r13, r13
        jz .cp_disp
    .cp_xdg:
        mov cl, [r13]
        test cl, cl
        jz .add_slash
        cmp r9d, 100
        jae .no_env
        mov [r8 + r9], cl
        add r13, 1
        add r9d, 1
        jmp .cp_xdg
    .add_slash:
        mov byte [r8 + r9], '/'
        add r9d, 1
    .cp_disp:
        mov cl, [r12]
        test cl, cl
        jz .path_done
        cmp r9d, 107
        jae .no_env
        mov [r8 + r9], cl
        add r12, 1
        add r9d, 1
        jmp .cp_disp
    .path_done:
        mov byte [r8 + r9], 0

        // 2. socket(AF_UNIX, SOCK_STREAM|SOCK_CLOEXEC, 0) + connect()
        mov edi, sys.AF_UNIX
        mov esi, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
        xor edx, edx
        call linux.socket
        cmp rax, 0
        jl .fail_raw
        mov [rbx + WlWindow.fd], eax

        mov edi, eax
        lea rsi, [rsp + frame.sa]
        lea edx, [r9d + 3]          // offsetof(sun_path)=2 + len + NUL
        call linux.connect
        cmp rax, 0
        jl .fail_close

        // 3. wl_display.get_registry(2) + wl_display.sync(3)
        mov dword [rsp + frame.tx + 0],  wl.WL_ID_DISPLAY
        mov dword [rsp + frame.tx + 4],  (12 << 16) | wl.WL_DISPLAY_REQ_GET_REGISTRY
        mov dword [rsp + frame.tx + 8],  wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 12], wl.WL_ID_DISPLAY
        mov dword [rsp + frame.tx + 16], (12 << 16) | wl.WL_DISPLAY_REQ_SYNC
        mov dword [rsp + frame.tx + 20], wl.WL_ID_SYNC_CB
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 24
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

        // Wait for initial registry roundtrip (WL_F_SYNC_DONE)
        mov r12d, 40
    .wait_reg:
        test dword [rbx + WlWindow.flags], WL_F_SYNC_DONE
        jnz .reg_ready
        mov rdi, rbx
        mov esi, 50
        call wl_poll
        test rax, rax
        jnz .fail_close
        sub r12d, 1
        jnz .wait_reg
        mov rax, -sys.EIO
        jmp .fail_close

    .reg_ready:
        mov eax, [rbx + WlWindow.flags]
        and eax, WL_F_HAS_COMP | WL_F_HAS_SHM | WL_F_HAS_XDG
        cmp eax, WL_F_HAS_COMP | WL_F_HAS_SHM | WL_F_HAS_XDG
        jne .no_env_close

        // 4. Bind wl_compositor (id 4), wl_shm (id 5), xdg_wm_base (id 6), optional wl_seat (id 7)
        // bind(name, iface_str, version, new_id)
        // wl_compositor ("wl_compositor\0" = 14B -> padded 16B -> total 8+4+4+16+4+4 = 40B)
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (40 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov eax, [rbx + WlWindow.comp_name]
        mov [rsp + frame.tx + 8], eax
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel wl_s_comp]
        call wl_append_str          // 20B (12..31)
        mov eax, [rbx + WlWindow.comp_ver]
        mov [rsp + frame.tx + 32], eax
        mov dword [rsp + frame.tx + 36], wl.WL_ID_COMPOSITOR
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 40
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

        // wl_shm ("wl_shm\0" = 7B -> padded 8B -> total 8+4+4+8+4+4 = 32B)
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (32 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov eax, [rbx + WlWindow.shm_name]
        mov [rsp + frame.tx + 8], eax
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel wl_s_shm]
        call wl_append_str          // 12B (12..23)
        mov dword [rsp + frame.tx + 24], 1
        mov dword [rsp + frame.tx + 28], wl.WL_ID_SHM
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 32
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

        // xdg_wm_base ("xdg_wm_base\0" = 12B -> padded 12B -> total 36B, id = 6)
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (36 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov eax, [rbx + WlWindow.xdg_name]
        mov [rsp + frame.tx + 8], eax
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel wl_s_xdg]
        call wl_append_str          // 16B (12..27)
        mov eax, [rbx + WlWindow.xdg_ver]
        mov [rsp + frame.tx + 28], eax
        mov dword [rsp + frame.tx + 32], wl.WL_ID_XDG_WM
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 36
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

        // 5. Create surface (7) -> xdg_surface (8) -> xdg_toplevel (9) in STRICT monotonic ID order!
        mov dword [rsp + frame.tx + 0],  wl.WL_ID_COMPOSITOR
        mov dword [rsp + frame.tx + 4],  (12 << 16) | wl.WL_COMPOSITOR_REQ_CREATE_SURFACE
        mov dword [rsp + frame.tx + 8],  wl.WL_ID_SURFACE

        mov dword [rsp + frame.tx + 12], wl.WL_ID_XDG_WM
        mov dword [rsp + frame.tx + 16], (16 << 16) | wl.XDG_WM_BASE_REQ_GET_XDG_SURFACE
        mov dword [rsp + frame.tx + 20], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + 24], wl.WL_ID_SURFACE

        mov dword [rsp + frame.tx + 28], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + 32], (12 << 16) | wl.XDG_SURFACE_REQ_GET_TOPLEVEL
        mov dword [rsp + frame.tx + 36], wl.WL_ID_TOPLEVEL

        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 40
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

        // 6. Optional zxdg_decoration_manager_v1 -> request SERVER_SIDE border/shadow decoration!
        test dword [rbx + WlWindow.flags], WL_F_HAS_DECOR
        jz .bind_seat
        mov r12d, [rbx + WlWindow.next_id]     // decor_mgr_id
        add dword [rbx + WlWindow.next_id], 1
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (52 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov eax, [rbx + WlWindow.decor_name]
        mov [rsp + frame.tx + 8], eax
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel wl_s_decor]
        call wl_append_str          // 32B (27B -> padded 28B + 4B len = 32B: bytes 12..43)
        mov dword [rsp + frame.tx + 44], 1
        mov [rsp + frame.tx + 48], r12d
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 52
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

        // get_toplevel_decoration(decor_id, toplevel) + set_mode(SERVER_SIDE=2)
        mov eax, [rbx + WlWindow.next_id]      // decor_id
        add dword [rbx + WlWindow.next_id], 1
        mov [rsp + frame.tx + 0], r12d
        mov dword [rsp + frame.tx + 4], (16 << 16) | wl.ZXDG_DECOR_MGR_REQ_GET_TOPLEVEL
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], wl.WL_ID_TOPLEVEL
        mov [rsp + frame.tx + 16], eax
        mov dword [rsp + frame.tx + 20], (12 << 16) | wl.ZXDG_TOPLEVEL_DECOR_REQ_SET_MODE
        mov dword [rsp + frame.tx + 24], wl.ZXDG_TOPLEVEL_DECOR_MODE_SERVER
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 28
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

    .bind_seat:
        // 6b. Optionally bind zwp_linux_dmabuf_v1 for zero-copy GPU DMA-BUF scanout!
        test dword [rbx + WlWindow.flags], WL_F_HAS_DMABUF
        jz .bind_seat2
        mov eax, [rbx + WlWindow.next_id]
        mov [rbx + WlWindow.dmabuf_id], eax
        add dword [rbx + WlWindow.next_id], 1
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (44 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov ecx, [rbx + WlWindow.dmabuf_name]
        mov [rsp + frame.tx + 8], ecx
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel wl_s_dmabuf]
        call wl_append_str          // 24B (12..35)
        mov ecx, [rbx + WlWindow.dmabuf_ver]
        mov [rsp + frame.tx + 36], ecx
        mov eax, [rbx + WlWindow.dmabuf_id]
        mov [rsp + frame.tx + 40], eax
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 44
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

    .bind_seat2:
        // 7. Optionally bind wl_seat with strictly monotonic next_id
        test dword [rbx + WlWindow.flags], WL_F_HAS_SEAT
        jz .set_title
        mov eax, [rbx + WlWindow.next_id]
        mov [rbx + WlWindow.seat_id], eax
        add dword [rbx + WlWindow.next_id], 1
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (32 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov ecx, [rbx + WlWindow.seat_name]
        mov [rsp + frame.tx + 8], ecx
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel wl_s_seat]
        call wl_append_str          // 12B (12..23)
        mov ecx, [rbx + WlWindow.seat_ver]
        mov [rsp + frame.tx + 24], ecx
        mov eax, [rbx + WlWindow.seat_id]
        mov [rsp + frame.tx + 28], eax
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 32
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

    .set_title:
        // Set title (if provided), app_id ("kyogre"), and min_size (256x256)
        mov rsi, [rsp + frame.tx + 240]
        test rsi, rsi
        jz .set_appid
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        lea rdi, [rsp + frame.tx + 8]
        call wl_append_str          // returns str wire bytes in eax
        lea edx, [eax + 8]          // total msg size
        mov ecx, edx
        shl ecx, 16
        or ecx, wl.XDG_TOPLEVEL_REQ_SET_TITLE
        mov [rsp + frame.tx + 4], ecx
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

    .set_appid:
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        lea rdi, [rsp + frame.tx + 8]
        mov rsi, [rbx + WlWindow.app_id_ptr]
        test rsi, rsi
        jnz .got_appid
        lea rsi, [rel .s_appid]
    .got_appid:
        call wl_append_str          // wire string bytes in eax
        lea edx, [eax + 8]          // header + string
        mov ecx, edx
        shl ecx, 16
        or ecx, wl.XDG_TOPLEVEL_REQ_SET_APP_ID
        mov [rsp + frame.tx + 4], ecx
        // xdg_toplevel.set_min_size(256, 256) (16B) + initial empty wl_surface.commit() (8B)
        mov dword [rsp + frame.tx + rdx + 0], wl.WL_ID_TOPLEVEL
        mov dword [rsp + frame.tx + rdx + 4], (16 << 16) | wl.XDG_TOPLEVEL_REQ_SET_MIN_SIZE
        mov dword [rsp + frame.tx + rdx + 8], 256
        mov dword [rsp + frame.tx + rdx + 12], 256
        mov dword [rsp + frame.tx + rdx + 16], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + rdx + 20], (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
        add edx, 24
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

        // 8. Wait for initial xdg_surface.configure (adopts compositor's tiled size if nonzero!)
        mov r12d, 40
    .wait_cfg:
        test dword [rbx + WlWindow.flags], WL_F_CONFIGURED
        jnz .cfg_ready
        mov rdi, rbx
        mov esi, 50
        call wl_poll
        test rax, rax
        jnz .fail_close
        sub r12d, 1
        jnz .wait_cfg
        mov rax, -sys.EIO
        jmp .fail_close

    .cfg_ready:
        // Adopt compositor's initial configured dimensions (e.g. Hyprland tiled geometry!) if > 0
        mov rax, [rbx + WlWindow.input_ptr]
        test rax, rax
        jz .alloc_shm
        cmp dword [rax + wl.LinuxInput.resized], 0
        je .alloc_shm
        mov ecx, [rax + wl.LinuxInput.client_w]
        mov edx, [rax + wl.LinuxInput.client_h]
        cmp ecx, 64
        jb .clr_res
        cmp edx, 64
        jb .clr_res
        mov r14d, ecx
        mov r15d, edx
    .clr_res:
        mov dword [rax + wl.LinuxInput.resized], 0

    .alloc_shm:
        // 9. Create double-buffered SHM pool at exact configured (r14d, r15d), set opaque region & geometry, and commit!
        mov rdi, rbx
        mov esi, r14d
        mov edx, r15d
        call wl_resize
        test rax, rax
        jnz .fail_close

        // Fill initial buffer 0 with opaque midnight slate (0xff121622) & commit so window maps solid immediately!
        mov rdi, rbx
        call wl_backbuf_ptr
        mov rcx, [rbx + WlWindow.frame_bytes]
        shr rcx, 2
        mov edx, 0xff121622
    .clr_init:
        mov [rax + rcx * 4 - 4], edx
        sub rcx, 1
        jnz .clr_init

        mov rdi, rbx
        call wl_commit_backbuf
        test rax, rax
        jnz .fail_close
        xor eax, eax
        jmp .done

    .no_env_close:
        mov rax, -sys.ENOENT
    .fail_close:
        mov r12, rax
        mov rdi, rbx
        call wl_close
        mov rax, r12
        jmp .done
    .no_env:
        mov rax, -sys.ENOENT
        jmp .done
    .fail_raw:
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

.s_env_wl:  byte "WAYLAND_DISPLAY=", 0
.s_env_xdg: byte "XDG_RUNTIME_DIR=", 0
.s_appid:   byte "kyogre", 0

// wl_resize(rdi=WlWindow*, esi=new_w, edx=new_h) -> rax=0 ok / -err
// Recreates double-buffered memfd wl_shm_pool + wl_buffer0/1 + opaque region + xdg_surface geometry.
wl_resize:
    frame save rbx, r12, r13, r14, r15, locals(tx: u32[32]), align 16
        test rdi, rdi
        jz .bad
        cmp esi, 64
        jb .bad
        cmp edx, 64
        jb .bad
        cmp esi, 4096
        ja .bad
        cmp edx, 4096
        ja .bad
        mov rbx, rdi
        mov r14d, esi               // new_w
        mov r15d, edx               // new_h

        // Destroy old Wayland buffer/pool objects & unmap old SHM if active
        cmp dword [rbx + WlWindow.pool_id], 0
        je .unmap_old
        mov eax, [rbx + WlWindow.buf0_id]
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.WL_BUFFER_REQ_DESTROY
        mov eax, [rbx + WlWindow.buf1_id]
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], (8 << 16) | wl.WL_BUFFER_REQ_DESTROY
        mov eax, [rbx + WlWindow.pool_id]
        mov [rsp + frame.tx + 16], eax
        mov dword [rsp + frame.tx + 20], (8 << 16) | wl.WL_SHM_POOL_REQ_DESTROY
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 24
        mov ecx, -1
        call wl_send_raw
        mov dword [rbx + WlWindow.pool_id], 0
        mov dword [rbx + WlWindow.buf0_id], 0
        mov dword [rbx + WlWindow.buf1_id], 0

    .unmap_old:
        mov rdi, [rbx + WlWindow.shm_ptr]
        test rdi, rdi
        jz .close_old_fd
        mov rsi, [rbx + WlWindow.shm_size]
        call linux.munmap
        mov qword [rbx + WlWindow.shm_ptr], 0
    .close_old_fd:
        mov edi, [rbx + WlWindow.shm_fd]
        cmp edi, 0
        jl .alloc_new
        call linux.close
        mov dword [rbx + WlWindow.shm_fd], -1

    .alloc_new:
        mov [rbx + WlWindow.width], r14d
        mov [rbx + WlWindow.height], r15d
        mov dword [rbx + WlWindow.buf_idx], 0
        mov rcx, [rbx + WlWindow.input_ptr]
        test rcx, rcx
        jz .calc_sz
        mov [rcx + wl.LinuxInput.client_w], r14d
        mov [rcx + wl.LinuxInput.client_h], r15d
    .calc_sz:
        mov eax, r14d
        mul r15                     // rdx:rax = w * h
        shl rax, 2                  // frame_bytes
        mov [rbx + WlWindow.frame_bytes], rax
        lea r12, [rax + rax]        // shm_size = 2 * frame_bytes
        mov [rbx + WlWindow.shm_size], r12

        lea rdi, [rel wl_s_memfd]
        mov esi, sys.MFD_CLOEXEC
        call linux.memfd_create
        test rax, rax
        jl .done
        mov [rbx + WlWindow.shm_fd], eax

        mov edi, eax
        mov rsi, r12
        call linux.ftruncate
        test rax, rax
        jl .done

        xor edi, edi
        mov rsi, r12
        mov edx, sys.PROT_READ | sys.PROT_WRITE
        mov ecx, sys.MAP_SHARED
        mov r8d, [rbx + WlWindow.shm_fd]
        xor r9d, r9d
        call linux.mmap
        cmp rax, -4095
        jae .nomem
        mov [rbx + WlWindow.shm_ptr], rax

        // Allocate strictly monotonic IDs: pool_id, buf0_id, buf1_id, region_id
        mov r13d, [rbx + WlWindow.next_id]
        mov [rbx + WlWindow.pool_id], r13d
        lea eax, [r13d + 1]
        mov [rbx + WlWindow.buf0_id], eax
        lea eax, [r13d + 2]
        mov [rbx + WlWindow.buf1_id], eax
        add dword [rbx + WlWindow.next_id], 4  // +3 is temp wl_region id!

        // wl_shm.create_pool(pool_id, shm_fd via SCM_RIGHTS, shm_size)
        mov dword [rsp + frame.tx + 0], wl.WL_ID_SHM
        mov dword [rsp + frame.tx + 4], (16 << 16) | wl.WL_SHM_REQ_CREATE_POOL
        mov [rsp + frame.tx + 8], r13d
        mov [rsp + frame.tx + 12], r12d
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 16
        mov ecx, [rbx + WlWindow.shm_fd]
        call wl_send_raw
        test rax, rax
        jnz .done

        // create_buffer(buf0_id, 0) + create_buffer(buf1_id, frame_bytes)
        // + wl_compositor.create_region(reg_id) + wl_region.add(0,0,w,h)
        // + wl_surface.set_opaque_region(reg_id) + wl_region.destroy(reg_id)
        // + xdg_surface.set_window_geometry(0,0,w,h)  (total 64 + 12 + 24 + 12 + 8 + 24 = 144? Split cleanly in 2 sends!)
        mov r12d, r14d
        shl r12d, 2                 // stride = w * 4
        mov [rsp + frame.tx + 0],  r13d
        mov dword [rsp + frame.tx + 4],  (32 << 16) | wl.WL_SHM_POOL_REQ_CREATE_BUF
        mov eax, [rbx + WlWindow.buf0_id]
        mov [rsp + frame.tx + 8],  eax
        mov dword [rsp + frame.tx + 12], 0
        mov [rsp + frame.tx + 16], r14d
        mov [rsp + frame.tx + 20], r15d
        mov [rsp + frame.tx + 24], r12d
        mov dword [rsp + frame.tx + 28], wl.WL_SHM_FORMAT_XRGB8888

        mov [rsp + frame.tx + 32], r13d
        mov dword [rsp + frame.tx + 36], (32 << 16) | wl.WL_SHM_POOL_REQ_CREATE_BUF
        mov eax, [rbx + WlWindow.buf1_id]
        mov [rsp + frame.tx + 40], eax
        mov rax, [rbx + WlWindow.frame_bytes]
        mov [rsp + frame.tx + 44], eax
        mov [rsp + frame.tx + 48], r14d
        mov [rsp + frame.tx + 52], r15d
        mov [rsp + frame.tx + 56], r12d
        mov dword [rsp + frame.tx + 60], wl.WL_SHM_FORMAT_XRGB8888

        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 64
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .done

        // Opaque region + xdg_surface.set_window_geometry (80 bytes)
        lea r12d, [r13d + 3]        // temp wl_region id
        mov dword [rsp + frame.tx + 0],  wl.WL_ID_COMPOSITOR
        mov dword [rsp + frame.tx + 4],  (12 << 16) | wl.WL_COMPOSITOR_REQ_CREATE_REGION
        mov [rsp + frame.tx + 8],  r12d

        mov [rsp + frame.tx + 12], r12d
        mov dword [rsp + frame.tx + 16], (24 << 16) | wl.WL_REGION_REQ_ADD
        mov dword [rsp + frame.tx + 20], 0
        mov dword [rsp + frame.tx + 24], 0
        mov [rsp + frame.tx + 28], r14d
        mov [rsp + frame.tx + 32], r15d

        mov dword [rsp + frame.tx + 36], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 40], (12 << 16) | wl.WL_SURFACE_REQ_SET_OPAQUE_REGION
        mov [rsp + frame.tx + 44], r12d

        mov [rsp + frame.tx + 48], r12d
        mov dword [rsp + frame.tx + 52], (8 << 16) | wl.WL_REGION_REQ_DESTROY

        mov dword [rsp + frame.tx + 56], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + 60], (24 << 16) | wl.XDG_SURFACE_REQ_SET_WINDOW_GEOMETRY
        mov dword [rsp + frame.tx + 64], 0
        mov dword [rsp + frame.tx + 68], 0
        mov [rsp + frame.tx + 72], r14d
        mov [rsp + frame.tx + 76], r15d

        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 80
        mov ecx, -1
        call wl_send_raw
        jmp .done

    .nomem:
        mov rax, -sys.ENOMEM
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// wl_start_move(rdi=WlWindow*) -> rax=0 ok / -err
// Initiates interactive compositor window drag using latest wl_pointer.button serial.
wl_start_move:
    frame save rbx, locals(tx: u32[8]), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov eax, [rbx + WlWindow.seat_id]
        test eax, eax
        jz .ok
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        mov dword [rsp + frame.tx + 4], (16 << 16) | wl.XDG_TOPLEVEL_REQ_MOVE
        mov [rsp + frame.tx + 8], eax
        mov eax, [rbx + WlWindow.btn_serial]
        mov [rsp + frame.tx + 12], eax
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 16
        mov ecx, -1
        call wl_send_raw
        jmp .done
    .ok:
        xor eax, eax
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// wl_backbuf_ptr(rdi=WlWindow*) -> rax=u32* active XRGB8888 backbuffer (or 0)
wl_backbuf_ptr:
    test rdi, rdi
    jz .z
    mov rax, [rdi + WlWindow.shm_ptr]
    test rax, rax
    jz .z
    mov ecx, [rdi + WlWindow.buf_idx]
    test ecx, ecx
    jz .ret
    add rax, [rdi + WlWindow.frame_bytes]
.ret:
    ret
.z:
    xor eax, eax
    ret

// wl_commit_backbuf(rdi=WlWindow*) -> rax=0 ok / -err
// Attaches active backbuffer, damages entire window, flips buf_idx, and commits surface.
wl_commit_backbuf:
    frame save rbx, locals(tx: u32[16]), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov eax, [rbx + WlWindow.buf_idx]
        test eax, eax
        jnz .use_b1
        mov ecx, [rbx + WlWindow.buf0_id]
        jmp .flip
    .use_b1:
        mov ecx, [rbx + WlWindow.buf1_id]
    .flip:
        xor eax, 1
        mov [rbx + WlWindow.buf_idx], eax

        mov dword [rsp + frame.tx + 0],  wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 4],  (20 << 16) | wl.WL_SURFACE_REQ_ATTACH
        mov [rsp + frame.tx + 8], ecx
        mov dword [rsp + frame.tx + 12], 0
        mov dword [rsp + frame.tx + 16], 0
        mov dword [rsp + frame.tx + 20], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 24], (24 << 16) | wl.WL_SURFACE_REQ_DAMAGE
        mov dword [rsp + frame.tx + 28], 0
        mov dword [rsp + frame.tx + 32], 0
        mov eax, [rbx + WlWindow.width]
        mov [rsp + frame.tx + 36], eax
        mov eax, [rbx + WlWindow.height]
        mov [rsp + frame.tx + 40], eax
        mov dword [rsp + frame.tx + 44], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 48], (8 << 16) | wl.WL_SURFACE_REQ_COMMIT

        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 52
        mov ecx, -1
        call wl_send_raw
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// wl_has_dmabuf(rdi=WlWindow*) -> eax=1 if zwp_linux_dmabuf_v1 bound, else 0
wl_has_dmabuf:
    xor eax, eax
    test rdi, rdi
    jz .ret
    cmp dword [rdi + WlWindow.dmabuf_id], 0
    setne al
.ret:
    ret

// wl_create_dmabuf_buffer(rdi=WlWindow*, esi=dmabuf_fd, edx=width, ecx=height, r8d=stride_bytes, r9d=fourcc) -> eax=wl_buf_id (0 on fail)
// Creates a zero-copy Wayland wl_buffer backed directly by a linear (DRM_FORMAT_MOD_LINEAR=0) GPU DMA-BUF fd!
wl_create_dmabuf_buffer:
    frame save rbx, r12, r13, r14, r15, locals(tx: u32[20]), align 16
        test rdi, rdi
        jz .fail
        test esi, esi
        js .fail
        mov rbx, rdi
        mov eax, [rbx + WlWindow.dmabuf_id]
        test eax, eax
        jz .fail
        mov r12d, esi               // dmabuf_fd
        mov r13d, edx               // width
        mov r14d, ecx               // height
        mov r15d, r8d               // stride_bytes
        mov [rsp + frame.tx + 72], r9d // stash fourcc

        // Allocate params_id and buf_id strictly monotonically
        mov r8d, [rbx + WlWindow.next_id]     // params_id
        lea r9d, [r8d + 1]                    // buf_id
        add dword [rbx + WlWindow.next_id], 2
        mov [rsp + frame.tx + 68], r8d        // save params_id
        mov [rsp + frame.tx + 76], r9d        // save buf_id

        // 1. zwp_linux_dmabuf_v1.create_params(params_id) (12B)
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.ZWP_DMABUF_REQ_CREATE_PARAMS
        mov [rsp + frame.tx + 8], r8d
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 12
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail

        // 2. zwp_linux_buffer_params_v1.add(fd via SCM_RIGHTS, plane=0, offset=0, stride, mod_hi=0, mod_lo=0) (28B)
        mov eax, [rsp + frame.tx + 68]
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (28 << 16) | wl.ZWP_PARAMS_REQ_ADD
        mov dword [rsp + frame.tx + 8], 0     // plane_idx = 0
        mov dword [rsp + frame.tx + 12], 0    // offset = 0
        mov [rsp + frame.tx + 16], r15d       // stride
        mov dword [rsp + frame.tx + 20], 0    // modifier_hi = 0 (DRM_FORMAT_MOD_LINEAR)
        mov dword [rsp + frame.tx + 24], 0    // modifier_lo = 0
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 28
        mov ecx, r12d               // dmabuf_fd via SCM_RIGHTS!
        call wl_send_raw
        test rax, rax
        jnz .fail

        // 3. zwp_linux_buffer_params_v1.create_immed(buf_id, w, h, fourcc, flags=0) (28B) + destroy() (8B) = 36B
        mov eax, [rsp + frame.tx + 68]        // params_id
        mov ecx, [rsp + frame.tx + 76]        // buf_id
        mov edx, [rsp + frame.tx + 72]        // fourcc
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (28 << 16) | wl.ZWP_PARAMS_REQ_CREATE_IMMED
        mov [rsp + frame.tx + 8], ecx
        mov [rsp + frame.tx + 12], r13d       // width
        mov [rsp + frame.tx + 16], r14d       // height
        mov [rsp + frame.tx + 20], edx        // DRM_FORMAT_XRGB8888
        mov dword [rsp + frame.tx + 24], 0    // flags = 0
        mov [rsp + frame.tx + 28], eax
        mov dword [rsp + frame.tx + 32], (8 << 16) | wl.ZWP_PARAMS_REQ_DESTROY
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 36
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail

        mov eax, [rsp + frame.tx + 76]        // return wl_buf_id!
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// wl_destroy_buffer(rdi=WlWindow*, esi=wl_buf_id) -> rax=0 ok / -err
wl_destroy_buffer:
    frame save rbx, locals(tx: u32[4]), align 16
        test rdi, rdi
        jz .bad
        test esi, esi
        jz .ok
        mov rbx, rdi
        mov [rsp + frame.tx + 0], esi
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.WL_BUFFER_REQ_DESTROY
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 8
        mov ecx, -1
        call wl_send_raw
        jmp .done
    .ok:
        xor eax, eax
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// wl_present_buffer(rdi=WlWindow*, esi=wl_buf_id) -> rax=0 ok / -err
// Attaches any wl_buffer (e.g. zero-copy DMA-BUF wl_buffer!), damages full window, and commits!
wl_present_buffer:
    frame save rbx, locals(tx: u32[16]), align 16
        test rdi, rdi
        jz .bad
        test esi, esi
        jz .bad
        mov rbx, rdi
        // Mark tracked swapchain slot busy until compositor sends wl_buffer.release
        xor ecx, ecx
    .trk_lp:
        cmp ecx, 4
        jae .trk_done
        cmp [rbx + WlWindow.tracked_id + rcx * 4], esi
        je .trk_hit
        add ecx, 1
        jmp .trk_lp
    .trk_hit:
        mov dword [rbx + WlWindow.tracked_busy + rcx * 4], 1
    .trk_done:
        mov dword [rsp + frame.tx + 0],  wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 4],  (20 << 16) | wl.WL_SURFACE_REQ_ATTACH
        mov [rsp + frame.tx + 8], esi
        mov dword [rsp + frame.tx + 12], 0
        mov dword [rsp + frame.tx + 16], 0
        mov dword [rsp + frame.tx + 20], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 24], (24 << 16) | wl.WL_SURFACE_REQ_DAMAGE
        mov dword [rsp + frame.tx + 28], 0
        mov dword [rsp + frame.tx + 32], 0
        mov eax, [rbx + WlWindow.width]
        mov [rsp + frame.tx + 36], eax
        mov eax, [rbx + WlWindow.height]
        mov [rsp + frame.tx + 40], eax
        mov dword [rsp + frame.tx + 44], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 48], (8 << 16) | wl.WL_SURFACE_REQ_COMMIT

        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 52
        mov ecx, -1
        call wl_send_raw
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// wl_track_buffer(rdi=WlWindow*, esi=slot(0..3), edx=wl_buf_id)
// Registers a swapchain wl_buffer ID for automatic wl_buffer.release busy tracking.
wl_track_buffer:
    test rdi, rdi
    jz .done
    cmp esi, 4
    jae .done
    mov eax, esi
    mov [rdi + WlWindow.tracked_id + rax * 4], edx
    mov dword [rdi + WlWindow.tracked_busy + rax * 4], 0
.done:
    ret

// wl_buffer_busy(rdi=WlWindow*, esi=slot(0..3)) -> eax=1 if compositor owns buffer, else 0
wl_buffer_busy:
    xor eax, eax
    test rdi, rdi
    jz .done
    cmp esi, 4
    jae .done
    mov eax, esi
    mov eax, [rdi + WlWindow.tracked_busy + rax * 4]
.done:
    ret

// wl_set_app_id(rdi=WlWindow*, rsi=app_id_cstr)
// Sets custom Wayland xdg_toplevel app_id (call before wl_open so initialClass matches on frame 0).
wl_set_app_id:
    test rdi, rdi
    jz .done
    mov [rdi + WlWindow.app_id_ptr], rsi
.done:
    ret

// wl_present_xrgb32(rdi=WlWindow*, rsi=u32* xrgb_pixels) -> rax=0 ok / -err
wl_present_xrgb32:
    frame save rbx, align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        mov rbx, rdi
        call wl_backbuf_ptr
        test rax, rax
        jz .bad
        mov rdi, rax
        mov rdx, [rbx + WlWindow.frame_bytes]
        call mem.copy
        mov rdi, rbx
        call wl_commit_backbuf
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// wl_present_rgba32(rdi=WlWindow*, rsi=u32* rgba_pixels) -> rax=0 ok / -err
wl_present_rgba32:
    frame save rbx, align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        mov rbx, rdi
        call wl_backbuf_ptr
        test rax, rax
        jz .bad
        mov r8, rax
        mov rcx, [rbx + WlWindow.frame_bytes]
        shr rcx, 2
        xor edx, edx
    .swiz:
        mov eax, [rsi + rdx * 4]
        bswap eax
        shr eax, 8
        or eax, 0xff000000
        mov [r8 + rdx * 4], eax
        add rdx, 1
        cmp rdx, rcx
        jb .swiz
        mov rdi, rbx
        call wl_commit_backbuf
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// wl_close(rdi=WlWindow*) -> rax=0
wl_close:
    frame save rbx, align 16
        test rdi, rdi
        jz .done
        mov rbx, rdi
        mov rdi, [rbx + WlWindow.shm_ptr]
        test rdi, rdi
        jz .no_unmap
        mov rsi, [rbx + WlWindow.shm_size]
        call linux.munmap
        mov qword [rbx + WlWindow.shm_ptr], 0
    .no_unmap:
        mov edi, [rbx + WlWindow.shm_fd]
        cmp edi, 0
        jl .no_sfd
        call linux.close
        mov dword [rbx + WlWindow.shm_fd], -1
    .no_sfd:
        mov edi, [rbx + WlWindow.fd]
        cmp edi, 0
        jl .done
        call linux.close
        mov dword [rbx + WlWindow.fd], -1
    .done:
        xor eax, eax
    end
    ret

end
end
