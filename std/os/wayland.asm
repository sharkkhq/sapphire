// std/os/wayland.asm — Layer 2: Zero-Dependency Native Wayland Wire-Protocol Client (x86-64 & AArch64)
// Dependencies: Layer 0 (abi/linux, abi/wayland), Layer 1 (mem), Layer 2 (os/linux text+ipc).
// ZERO libwayland-client, ZERO libc, ZERO hidden globals (caller owns WlWindow & optional LinuxInput).
// Speaks raw AF_UNIX Wayland binary wire protocol + memfd_create + SCM_RIGHTS triple-buffered wl_shm
// + xdg_wm_base toplevel + zxdg_decoration_v1 + wp_cursor_shape_v1 + org_kde_kwin_blur + dmabuf
// + wl_seat hot-plug + wl_keyboard/wl_pointer/keymap + 64-entry InputEvent FIFO. All routines contract-verified!

import "../abi/linux.asm" as sys
import "../abi/wayland.asm" as wl
import "../mem.asm" as mem
import "linux.asm" as linux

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
    app_id_ptr:       u64           // +168..175 optional cstr app_id (preserved across wl_open)
    buf2_id:          u32           // +176 active wl_buffer[2] object id (triple-buffered SHM)
    buf_busy:         u32[3]        // +180..191 1=compositor owns shm buf[0..2], 0=free
    cfg_flags:        u32           // +192 wl.WIN_CFG_* (preserved across wl_open / wl_open_fd)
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
// x86-64 Implementation
// ============================================================================
if_arch x86_64
bits 64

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

contract wl_push_ev
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, r8, flags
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

contract wl_pump
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 528
    stack_net 0
end

contract wl_open_fd
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 848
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

contract wl_check_resize
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 416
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

contract wl_set_config
    inputs    rdi, rsi
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract wl_fd
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract wl_next_event
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, r8, flags
    stack_max 0
    stack_net 0
end

contract wl_state
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract wl_has_blur
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract wl_take_keymap_fd
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract wl_op
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 416
    stack_net 0
end

contract wl_present_xrgb32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 320
    stack_net 0
end

contract wl_present_argb32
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

region text, align=16

// wl_env_lookup(rdi=char** envp, rsi=key_with_eq_cstr) -> rax=val_cstr or 0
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

// wl_append_str(rdi=u8* dst, rsi=cstr) -> rax=total_bytes_written (4 + padded_len)
wl_append_str:
    xor ecx, ecx
.len_lp:
    cmp byte [rsi + rcx], 0
    je .got_len
    add ecx, 1
    cmp ecx, 120
    jb .len_lp
.got_len:
    lea edx, [ecx + 1]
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

// wl_push_ev(rdi=WlWindow*, rsi=wl.InputEvent*)
wl_push_ev:
    mov eax, [rdi + WlWindow.ev_tail]
    mov ecx, [rdi + WlWindow.ev_head]
    mov edx, eax
    sub edx, ecx
    cmp edx, wl.WIN_EV_FIFO_CAP
    jb .room
    lea ecx, [eax - (wl.WIN_EV_FIFO_CAP - 1)]
    mov [rdi + WlWindow.ev_head], ecx
.room:
    mov edx, eax
    and edx, wl.WIN_EV_FIFO_MASK
    lea edx, [edx + edx * 2]        // * 3
    shl rdx, 3                      // * 24
    lea r8, [rdi + WlWindow.ev_fifo]
    add r8, rdx
    mov rcx, [rsi + 0]
    mov [r8 + 0], rcx
    mov rcx, [rsi + 8]
    mov [r8 + 8], rcx
    mov rcx, [rsi + 16]
    mov [r8 + 16], rcx
    add eax, 1
    mov [rdi + WlWindow.ev_tail], eax
    ret

// wl_send_raw(edi=sock_fd, rsi=buf, rdx=len, ecx=opt_fd_or_neg1) -> rax=0 ok / -err
wl_send_raw:
    frame save rbx, r12, r13, locals(iov: sys.Iovec, msg: sys.Msghdr, cmsg: sys.CmsghdrFd), align 16
        mov ebx, edi
        mov r12, rsi
        mov r13, rdx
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
        jmp .done
    .sent:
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
wl_dispatch_one:
    frame save rbx, r12, locals(tx: u32[8]), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r8d, [r12 + 0]          // obj_id
        mov r9d, [r12 + 4]
        and r9d, 0xffff             // opcode

        // 0. wl_display.error(object_id, code, message) [obj=1, op=0]
        cmp r8d, wl.WL_ID_DISPLAY
        jne .chk_reg
        test r9d, r9d
        jnz .ok
        cmp edx, 20
        jb .disp_err_ret
        mov eax, [r12 + 16]
        test eax, eax
        jz .disp_err_ret
        sub eax, 1
        lea ecx, [edx - 20]
        cmp eax, ecx
        jbe .disp_err_wr
        mov eax, ecx
    .disp_err_wr:
        mov edi, 2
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
        test r9d, r9d
        jnz .ok
        cmp edx, 20
        jb .ok
        mov r10d, [r12 + 8]         // name
        mov r11d, [r12 + 12]        // str_len (includes NUL)
        test r11d, r11d
        jz .ok
        lea eax, [r11d + 3]
        and eax, -4
        add eax, 16
        lea ecx, [eax + 4]
        cmp ecx, edx
        ja .ok
        mov ecx, [r12 + rax]        // version
        lea rdi, [r12 + 16]         // interface cstr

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
        cmp r11d, 7
        jne .chk_xdg
        lea rsi, [rel wl_s_shm]
        mov edx, 7
        push r10
        push rcx
        call mem.eq
        pop rcx
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + WlWindow.shm_name], r10d
        or dword [rbx + WlWindow.flags], WL_F_HAS_SHM
        jmp .ok

    .chk_xdg:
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
        cmp r11d, 8
        jne .chk_len27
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

    .chk_len27:
        // Both "zxdg_decoration_manager_v1" and "wp_cursor_shape_manager_v1" are 27 bytes!
        cmp r11d, 27
        jne .chk_blur
        lea rsi, [rel wl_s_decor]
        mov edx, 27
        push r10
        push rcx
        call mem.eq
        pop rcx
        pop r10
        test rax, rax
        jz .chk_cursor
        mov [rbx + WlWindow.decor_name], r10d
        or dword [rbx + WlWindow.flags], WL_F_HAS_DECOR
        jmp .ok

    .chk_cursor:
        lea rdi, [r12 + 16]
        lea rsi, [rel wl_s_cursor]
        mov edx, 27
        push r10
        push rcx
        call mem.eq
        pop rcx
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + WlWindow.cursor_name], r10d
        or dword [rbx + WlWindow.flags], WL_F_HAS_CURSOR
        jmp .ok

    .chk_blur:
        // "org_kde_kwin_blur_manager" (26 bytes including NUL)
        cmp r11d, 26
        jne .chk_dmabuf
        lea rsi, [rel wl_s_blur]
        mov edx, 26
        push r10
        push rcx
        call mem.eq
        pop rcx
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + WlWindow.blur_name], r10d
        or dword [rbx + WlWindow.flags], WL_F_HAS_BLUR
        jmp .ok

    .chk_dmabuf:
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
        // 3. xdg_wm_base.ping(serial) -> pong(serial)
        cmp r8d, wl.WL_ID_XDG_WM
        jne .chk_xdg_surf
        test r9d, r9d
        jnz .ok
        cmp edx, 12
        jb .ok
        mov eax, [r12 + 8]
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
        // 4. xdg_surface.configure(serial) -> immediate or deferred ack_configure
        cmp r8d, wl.WL_ID_XDG_SURF
        jne .chk_toplevel
        test r9d, r9d
        jnz .ok
        cmp edx, 12
        jb .ok
        mov eax, [r12 + 8]
        mov [rbx + WlWindow.pending_cfg_ser], eax
        or dword [rbx + WlWindow.flags], WL_F_CONFIGURED
        test dword [rbx + WlWindow.cfg_flags], wl.WIN_CFG_DEFERRED_ACK
        jz .imm_ack
        mov dword [rbx + WlWindow.pending_ack], 1
        jmp .ok
    .imm_ack:
        mov dword [rsp + frame.tx + 0], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
        mov [rsp + frame.tx + 8], eax
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 12
        mov ecx, -1
        call wl_send_raw
        jmp .done

    .chk_toplevel:
        // 5. xdg_toplevel.close() / xdg_toplevel.configure(w, h, states_array)
        cmp r8d, wl.WL_ID_TOPLEVEL
        jne .chk_seat_ev
        cmp r9d, wl.XDG_TOPLEVEL_EV_CLOSE
        jne .chk_tl_cfg
        mov r10, [rbx + WlWindow.input_ptr]
        test r10, r10
        jz .tl_close_ev
        mov dword [r10 + wl.LinuxInput.quit_req], 1
    .tl_close_ev:
        mov dword [rsp + frame.tx + wl.InputEvent.type], wl.WIN_EV_CLOSE
        mov dword [rsp + frame.tx + wl.InputEvent.code], 0
        mov dword [rsp + frame.tx + wl.InputEvent.val], 0
        mov dword [rsp + frame.tx + wl.InputEvent.aux], 0
        mov dword [rsp + frame.tx + wl.InputEvent.mods], 0
        mov dword [rsp + frame.tx + wl.InputEvent.time], 0
        mov rdi, rbx
        lea rsi, [rsp + frame.tx]
        call wl_push_ev
        jmp .ok

    .chk_tl_cfg:
        test r9d, r9d
        jnz .ok
        cmp edx, 16
        jb .ok
        // Parse states wl_array if edx >= 20
        mov eax, [rbx + WlWindow.win_state]
        and eax, ~WL_STATE_TL_MASK
        cmp edx, 20
        jb .tl_st_done
        mov r10d, [r12 + 16]        // array byte len
        lea ecx, [edx - 20]
        cmp r10d, ecx
        jbe .tl_len_ok
        mov r10d, ecx
    .tl_len_ok:
        shr r10d, 2                 // u32 count
        xor ecx, ecx
    .tl_st_lp:
        cmp ecx, r10d
        jae .tl_st_done
        mov r11d, [r12 + 20 + rcx * 4]
        cmp r11d, wl.XDG_TOPLEVEL_STATE_MAXIMIZED
        jne .ts2
        or eax, wl.WIN_STATE_MAXIMIZED
        jmp .ts_nx
    .ts2:
        cmp r11d, wl.XDG_TOPLEVEL_STATE_FULLSCREEN
        jne .ts3
        or eax, wl.WIN_STATE_FULLSCREEN
        jmp .ts_nx
    .ts3:
        cmp r11d, wl.XDG_TOPLEVEL_STATE_RESIZING
        jne .ts4
        or eax, wl.WIN_STATE_RESIZING
        jmp .ts_nx
    .ts4:
        cmp r11d, wl.XDG_TOPLEVEL_STATE_ACTIVATED
        jne .ts5
        or eax, wl.WIN_STATE_ACTIVATED
        jmp .ts_nx
    .ts5:
        cmp r11d, wl.XDG_TOPLEVEL_STATE_TILED_LEFT
        jne .ts6
        or eax, wl.WIN_STATE_TILED_L
        jmp .ts_nx
    .ts6:
        cmp r11d, wl.XDG_TOPLEVEL_STATE_TILED_RIGHT
        jne .ts7
        or eax, wl.WIN_STATE_TILED_R
        jmp .ts_nx
    .ts7:
        cmp r11d, wl.XDG_TOPLEVEL_STATE_TILED_TOP
        jne .ts8
        or eax, wl.WIN_STATE_TILED_T
        jmp .ts_nx
    .ts8:
        cmp r11d, wl.XDG_TOPLEVEL_STATE_TILED_BOTTOM
        jne .ts_nx
        or eax, wl.WIN_STATE_TILED_B
    .ts_nx:
        add ecx, 1
        jmp .tl_st_lp
    .tl_st_done:
        mov [rbx + WlWindow.win_state], eax
        mov r10d, [r12 + 8]         // suggested width
        mov r11d, [r12 + 12]        // suggested height
        test r10d, r10d
        jz .tl_push_cfg
        test r11d, r11d
        jz .tl_push_cfg
        mov [rbx + WlWindow.pending_w], r10d
        mov [rbx + WlWindow.pending_h], r11d
        mov rcx, [rbx + WlWindow.input_ptr]
        test rcx, rcx
        jz .tl_push_cfg
        mov [rcx + wl.LinuxInput.client_w], r10d
        mov [rcx + wl.LinuxInput.client_h], r11d
        mov dword [rcx + wl.LinuxInput.resized], 1
    .tl_push_cfg:
        mov dword [rsp + frame.tx + wl.InputEvent.type], wl.WIN_EV_CONFIGURE
        mov [rsp + frame.tx + wl.InputEvent.code], eax
        mov [rsp + frame.tx + wl.InputEvent.val], r10d
        mov [rsp + frame.tx + wl.InputEvent.aux], r11d
        mov ecx, [rbx + WlWindow.kbd_mods]
        mov [rsp + frame.tx + wl.InputEvent.mods], ecx
        mov dword [rsp + frame.tx + wl.InputEvent.time], 0
        mov rdi, rbx
        lea rsi, [rsp + frame.tx]
        call wl_push_ev
        jmp .ok

    .chk_seat_ev:
        // 6. wl_seat.capabilities(caps) -> hot-plug keyboard, pointer, and cursor_shape_device
        mov eax, [rbx + WlWindow.seat_id]
        test eax, eax
        jz .chk_kbd
        cmp r8d, eax
        jne .chk_kbd
        test r9d, r9d
        jnz .ok
        cmp edx, 12
        jb .ok
        mov r10d, [r12 + 8]         // caps
        // Keyboard add/remove
        test r10d, wl.WL_SEAT_CAP_KEYBOARD
        jz .seat_kbd_lost
        cmp dword [rbx + WlWindow.kbd_id], 0
        jne .seat_ptr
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
        push r10
        call wl_send_raw
        pop r10
        pop r10
        jmp .seat_ptr
    .seat_kbd_lost:
        mov eax, [rbx + WlWindow.kbd_id]
        test eax, eax
        jz .seat_ptr
        mov dword [rbx + WlWindow.kbd_id], 0
        and dword [rbx + WlWindow.flags], ~WL_F_HAS_KBD
        and dword [rbx + WlWindow.win_state], ~wl.WIN_STATE_FOCUSED
        cmp dword [rbx + WlWindow.seat_ver], 3
        jb .kbd_clr_keys
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.WL_KEYBOARD_REQ_RELEASE
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 8
        mov ecx, -1
        push r10
        push r10
        call wl_send_raw
        pop r10
        pop r10
    .kbd_clr_keys:
        mov rdi, [rbx + WlWindow.input_ptr]
        test rdi, rdi
        jz .seat_ptr
        add rdi, wl.LinuxInput.key_down
        mov esi, 256
        push r10
        push r10
        call mem.zero
        pop r10
        pop r10

    .seat_ptr:
        test r10d, wl.WL_SEAT_CAP_POINTER
        jz .seat_ptr_lost
        cmp dword [rbx + WlWindow.ptr_id], 0
        jne .ok
        or dword [rbx + WlWindow.flags], WL_F_HAS_PTR
        mov eax, [rbx + WlWindow.next_id]
        mov [rbx + WlWindow.ptr_id], eax
        add dword [rbx + WlWindow.next_id], 1
        mov ecx, [rbx + WlWindow.seat_id]
        mov [rsp + frame.tx + 0], ecx
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.WL_SEAT_REQ_GET_POINTER
        mov [rsp + frame.tx + 8], eax
        mov edx, 12
        // Also create wp_cursor_shape_device_v1 if cursor_mgr_id bound!
        mov ecx, [rbx + WlWindow.cursor_mgr_id]
        test ecx, ecx
        jz .send_ptr_get
        mov r8d, [rbx + WlWindow.next_id]
        mov [rbx + WlWindow.cursor_dev_id], r8d
        add dword [rbx + WlWindow.next_id], 1
        mov [rsp + frame.tx + 12], ecx
        mov dword [rsp + frame.tx + 16], (16 << 16) | wl.WP_CURSOR_SHAPE_MGR_REQ_GET_POINTER
        mov [rsp + frame.tx + 20], r8d
        mov [rsp + frame.tx + 24], eax
        mov edx, 28
    .send_ptr_get:
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov ecx, -1
        call wl_send_raw
        jmp .done

    .seat_ptr_lost:
        mov eax, [rbx + WlWindow.ptr_id]
        test eax, eax
        jz .ok
        mov dword [rbx + WlWindow.ptr_id], 0
        and dword [rbx + WlWindow.flags], ~WL_F_HAS_PTR
        mov rcx, [rbx + WlWindow.input_ptr]
        test rcx, rcx
        jz .ptr_rel_wire
        mov dword [rcx + wl.LinuxInput.mouse_buttons], 0
    .ptr_rel_wire:
        xor edx, edx
        mov ecx, [rbx + WlWindow.cursor_dev_id]
        test ecx, ecx
        jz .ptr_chk_ver
        mov dword [rbx + WlWindow.cursor_dev_id], 0
        mov [rsp + frame.tx + 0], ecx
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.WP_CURSOR_SHAPE_DEV_REQ_DESTROY
        mov edx, 8
    .ptr_chk_ver:
        cmp dword [rbx + WlWindow.seat_ver], 3
        jb .ptr_rel_send
        mov [rsp + frame.tx + rdx + 0], eax
        mov dword [rsp + frame.tx + rdx + 4], (8 << 16) | wl.WL_POINTER_REQ_RELEASE
        add edx, 8
    .ptr_rel_send:
        test edx, edx
        jz .ok
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov ecx, -1
        call wl_send_raw
        jmp .done

    .chk_kbd:
        // 7. wl_keyboard events: keymap(0), enter(1), leave(2), key(3), modifiers(4), repeat_info(5)
        mov eax, [rbx + WlWindow.kbd_id]
        test eax, eax
        jz .chk_ptr
        cmp r8d, eax
        jne .chk_ptr

        cmp r9d, wl.WL_KEYBOARD_EV_KEY
        jne .chk_kbd_keymap
        cmp edx, 24
        jb .ok
        mov r8d, [r12 + 12]         // time
        mov eax, [r12 + 16]         // key (evdev)
        mov ecx, [r12 + 20]         // state (0=up, 1=down)
        mov r10, [rbx + WlWindow.input_ptr]
        test r10, r10
        jz .kbd_push_key
        mov edx, eax
        and edx, 0xff
        test ecx, ecx
        jz .kbd_rel
        or byte [r10 + wl.LinuxInput.key_down + rdx], 3
        cmp edx, wl.LINUX_KEY_ESC
        jne .kbd_push_key
        test dword [rbx + WlWindow.cfg_flags], wl.WIN_CFG_NO_ESC_QUIT
        jnz .kbd_push_key
        mov dword [r10 + wl.LinuxInput.quit_req], 1
        jmp .kbd_push_key
    .kbd_rel:
        and byte [r10 + wl.LinuxInput.key_down + rdx], 2
    .kbd_push_key:
        mov dword [rsp + frame.tx + wl.InputEvent.type], wl.WIN_EV_KEY
        mov [rsp + frame.tx + wl.InputEvent.code], eax
        mov [rsp + frame.tx + wl.InputEvent.val], ecx
        mov dword [rsp + frame.tx + wl.InputEvent.aux], 0
        mov edx, [rbx + WlWindow.kbd_mods]
        mov [rsp + frame.tx + wl.InputEvent.mods], edx
        mov [rsp + frame.tx + wl.InputEvent.time], r8d
        mov rdi, rbx
        lea rsi, [rsp + frame.tx]
        call wl_push_ev
        jmp .ok

    .chk_kbd_keymap:
        test r9d, r9d               // WL_KEYBOARD_EV_KEYMAP = 0
        jnz .chk_kbd_enter
        cmp edx, 16
        jb .ok
        // Pop 1 fd from rx_fds ring
        mov r10d, -1
        mov eax, [rbx + WlWindow.rx_fd_head]
        cmp eax, [rbx + WlWindow.rx_fd_tail]
        je .km_got_fd
        mov ecx, eax
        and ecx, WL_RX_FD_CAP - 1
        mov r10d, [rbx + WlWindow.rx_fds + rcx * 4]
        add eax, 1
        mov [rbx + WlWindow.rx_fd_head], eax
    .km_got_fd:
        mov edi, [rbx + WlWindow.keymap_fd]
        cmp edi, 0
        jl .km_store
        push r10
        push r10
        call linux.close
        pop r10
        pop r10
    .km_store:
        mov [rbx + WlWindow.keymap_fd], r10d
        mov eax, [r12 + 8]          // format
        mov ecx, [r12 + 12]         // size
        mov [rbx + WlWindow.keymap_size], ecx
        mov dword [rsp + frame.tx + wl.InputEvent.type], wl.WIN_EV_KEYMAP
        mov [rsp + frame.tx + wl.InputEvent.code], eax
        mov [rsp + frame.tx + wl.InputEvent.val], ecx
        mov dword [rsp + frame.tx + wl.InputEvent.aux], 0
        mov dword [rsp + frame.tx + wl.InputEvent.mods], 0
        mov dword [rsp + frame.tx + wl.InputEvent.time], 0
        mov rdi, rbx
        lea rsi, [rsp + frame.tx]
        call wl_push_ev
        jmp .ok

    .chk_kbd_enter:
        cmp r9d, wl.WL_KEYBOARD_EV_ENTER
        jne .chk_kbd_leave
        cmp edx, 16
        jb .ok
        or dword [rbx + WlWindow.win_state], wl.WIN_STATE_FOCUSED
        mov eax, [r12 + 8]          // serial
        mov dword [rsp + frame.tx + wl.InputEvent.type], wl.WIN_EV_FOCUS
        mov dword [rsp + frame.tx + wl.InputEvent.code], 0
        mov dword [rsp + frame.tx + wl.InputEvent.val], 1
        mov dword [rsp + frame.tx + wl.InputEvent.aux], 0
        mov ecx, [rbx + WlWindow.kbd_mods]
        mov [rsp + frame.tx + wl.InputEvent.mods], ecx
        mov [rsp + frame.tx + wl.InputEvent.time], eax
        mov rdi, rbx
        lea rsi, [rsp + frame.tx]
        call wl_push_ev
        jmp .ok

    .chk_kbd_leave:
        cmp r9d, wl.WL_KEYBOARD_EV_LEAVE
        jne .chk_kbd_mods
        cmp edx, 16
        jb .ok
        and dword [rbx + WlWindow.win_state], ~wl.WIN_STATE_FOCUSED
        mov rdi, [rbx + WlWindow.input_ptr]
        test rdi, rdi
        jz .kbd_leave_ev
        add rdi, wl.LinuxInput.key_down
        mov esi, 256
        call mem.zero
    .kbd_leave_ev:
        mov eax, [r12 + 8]          // serial
        mov dword [rsp + frame.tx + wl.InputEvent.type], wl.WIN_EV_FOCUS
        mov dword [rsp + frame.tx + wl.InputEvent.code], 0
        mov dword [rsp + frame.tx + wl.InputEvent.val], 0
        mov dword [rsp + frame.tx + wl.InputEvent.aux], 0
        mov ecx, [rbx + WlWindow.kbd_mods]
        mov [rsp + frame.tx + wl.InputEvent.mods], ecx
        mov [rsp + frame.tx + wl.InputEvent.time], eax
        mov rdi, rbx
        lea rsi, [rsp + frame.tx]
        call wl_push_ev
        jmp .ok

    .chk_kbd_mods:
        cmp r9d, wl.WL_KEYBOARD_EV_MODIFIERS
        jne .chk_kbd_rep
        cmp edx, 28
        jb .ok
        mov eax, [r12 + 12]         // depressed
        mov [rbx + WlWindow.kbd_mods], eax
        mov dword [rsp + frame.tx + wl.InputEvent.type], wl.WIN_EV_MODIFIERS
        mov ecx, [r12 + 16]         // latched
        mov [rsp + frame.tx + wl.InputEvent.code], ecx
        mov ecx, [r12 + 20]         // locked
        mov [rsp + frame.tx + wl.InputEvent.val], ecx
        mov ecx, [r12 + 24]         // group
        mov [rsp + frame.tx + wl.InputEvent.aux], ecx
        mov [rsp + frame.tx + wl.InputEvent.mods], eax
        mov ecx, [r12 + 8]          // serial
        mov [rsp + frame.tx + wl.InputEvent.time], ecx
        mov rdi, rbx
        lea rsi, [rsp + frame.tx]
        call wl_push_ev
        jmp .ok

    .chk_kbd_rep:
        cmp r9d, wl.WL_KEYBOARD_EV_REPEAT_INFO
        jne .ok
        cmp edx, 16
        jb .ok
        mov dword [rsp + frame.tx + wl.InputEvent.type], wl.WIN_EV_REPEAT_INFO
        mov dword [rsp + frame.tx + wl.InputEvent.code], 0
        mov eax, [r12 + 8]          // rate
        mov [rsp + frame.tx + wl.InputEvent.val], eax
        mov eax, [r12 + 12]         // delay
        mov [rsp + frame.tx + wl.InputEvent.aux], eax
        mov dword [rsp + frame.tx + wl.InputEvent.mods], 0
        mov dword [rsp + frame.tx + wl.InputEvent.time], 0
        mov rdi, rbx
        lea rsi, [rsp + frame.tx]
        call wl_push_ev
        jmp .ok

    .chk_ptr:
        // 8. wl_pointer events: enter(0), leave(1), motion(2), button(3), axis(4)
        mov eax, [rbx + WlWindow.ptr_id]
        test eax, eax
        jz .chk_buf_rel
        cmp r8d, eax
        jne .chk_buf_rel

        cmp r9d, wl.WL_POINTER_EV_MOTION
        jne .chk_ptr_enter
        cmp edx, 20
        jb .ok
        mov eax, [r12 + 12]
        sar eax, 8
        mov ecx, [r12 + 16]
        sar ecx, 8
        mov r10, [rbx + WlWindow.input_ptr]
        test r10, r10
        jz .ptr_mot_ev
        mov [r10 + wl.LinuxInput.mouse_x], eax
        mov [r10 + wl.LinuxInput.mouse_y], ecx
    .ptr_mot_ev:
        mov dword [rsp + frame.tx + wl.InputEvent.type], wl.WIN_EV_MOTION
        mov dword [rsp + frame.tx + wl.InputEvent.code], 0
        mov [rsp + frame.tx + wl.InputEvent.val], eax
        mov [rsp + frame.tx + wl.InputEvent.aux], ecx
        mov edx, [rbx + WlWindow.kbd_mods]
        mov [rsp + frame.tx + wl.InputEvent.mods], edx
        mov edx, [r12 + 8]          // time
        mov [rsp + frame.tx + wl.InputEvent.time], edx
        mov rdi, rbx
        lea rsi, [rsp + frame.tx]
        call wl_push_ev
        jmp .ok

    .chk_ptr_enter:
        test r9d, r9d               // WL_POINTER_EV_ENTER = 0
        jnz .chk_ptr_leave
        cmp edx, 24
        jb .ok
        mov r8d, [r12 + 8]          // serial
        mov [rbx + WlWindow.ptr_enter_ser], r8d
        mov eax, [r12 + 16]
        sar eax, 8
        mov ecx, [r12 + 20]
        sar ecx, 8
        mov r10, [rbx + WlWindow.input_ptr]
        test r10, r10
        jz .ptr_ent_ev
        mov [r10 + wl.LinuxInput.mouse_x], eax
        mov [r10 + wl.LinuxInput.mouse_y], ecx
    .ptr_ent_ev:
        mov dword [rsp + frame.tx + wl.InputEvent.type], wl.WIN_EV_ENTER
        mov dword [rsp + frame.tx + wl.InputEvent.code], 0
        mov [rsp + frame.tx + wl.InputEvent.val], eax
        mov [rsp + frame.tx + wl.InputEvent.aux], ecx
        mov edx, [rbx + WlWindow.kbd_mods]
        mov [rsp + frame.tx + wl.InputEvent.mods], edx
        mov [rsp + frame.tx + wl.InputEvent.time], r8d
        mov rdi, rbx
        lea rsi, [rsp + frame.tx]
        call wl_push_ev
        jmp .ok

    .chk_ptr_leave:
        cmp r9d, wl.WL_POINTER_EV_LEAVE
        jne .chk_ptr_btn
        cmp edx, 16
        jb .ok
        mov eax, [r12 + 8]          // serial
        mov dword [rsp + frame.tx + wl.InputEvent.type], wl.WIN_EV_LEAVE
        mov dword [rsp + frame.tx + wl.InputEvent.code], 0
        mov dword [rsp + frame.tx + wl.InputEvent.val], 0
        mov dword [rsp + frame.tx + wl.InputEvent.aux], 0
        mov ecx, [rbx + WlWindow.kbd_mods]
        mov [rsp + frame.tx + wl.InputEvent.mods], ecx
        mov [rsp + frame.tx + wl.InputEvent.time], eax
        mov rdi, rbx
        lea rsi, [rsp + frame.tx]
        call wl_push_ev
        jmp .ok

    .chk_ptr_btn:
        cmp r9d, wl.WL_POINTER_EV_BUTTON
        jne .chk_ptr_axis
        cmp edx, 24
        jb .ok
        mov eax, [r12 + 8]
        mov [rbx + WlWindow.btn_serial], eax
        mov r8d, [r12 + 12]         // time
        mov eax, [r12 + 16]         // Linux BTN_*
        mov ecx, [r12 + 20]         // state
        mov edx, 1
        cmp eax, wl.LINUX_BTN_LEFT
        je .upd_btn
        mov edx, 2
        cmp eax, wl.LINUX_BTN_RIGHT
        je .upd_btn
        mov edx, 4
        cmp eax, wl.LINUX_BTN_MIDDLE
        je .upd_btn
        mov edx, eax                // unknown button -> raw code in FIFO
        jmp .push_btn_ev
    .upd_btn:
        mov r10, [rbx + WlWindow.input_ptr]
        test r10, r10
        jz .push_btn_ev
        mov r11d, edx
        test ecx, ecx
        jz .btn_up
        or [r10 + wl.LinuxInput.mouse_buttons], r11d
        shl r11d, 8
        or [r10 + wl.LinuxInput.mouse_buttons], r11d
        jmp .push_btn_ev
    .btn_up:
        not r11d
        and [r10 + wl.LinuxInput.mouse_buttons], r11d
    .push_btn_ev:
        mov dword [rsp + frame.tx + wl.InputEvent.type], wl.WIN_EV_BUTTON
        mov [rsp + frame.tx + wl.InputEvent.code], edx
        mov [rsp + frame.tx + wl.InputEvent.val], ecx
        mov dword [rsp + frame.tx + wl.InputEvent.aux], 0
        mov eax, [rbx + WlWindow.kbd_mods]
        mov [rsp + frame.tx + wl.InputEvent.mods], eax
        mov [rsp + frame.tx + wl.InputEvent.time], r8d
        mov rdi, rbx
        lea rsi, [rsp + frame.tx]
        call wl_push_ev
        jmp .ok

    .chk_ptr_axis:
        cmp r9d, wl.WL_POINTER_EV_AXIS
        jne .ok
        cmp edx, 20
        jb .ok
        mov dword [rsp + frame.tx + wl.InputEvent.type], wl.WIN_EV_SCROLL
        mov eax, [r12 + 12]         // axis
        mov [rsp + frame.tx + wl.InputEvent.code], eax
        mov eax, [r12 + 16]         // value (24.8 fixed)
        mov [rsp + frame.tx + wl.InputEvent.val], eax
        mov dword [rsp + frame.tx + wl.InputEvent.aux], 0
        mov eax, [rbx + WlWindow.kbd_mods]
        mov [rsp + frame.tx + wl.InputEvent.mods], eax
        mov eax, [r12 + 8]          // time
        mov [rsp + frame.tx + wl.InputEvent.time], eax
        mov rdi, rbx
        lea rsi, [rsp + frame.tx]
        call wl_push_ev
        jmp .ok

    .chk_buf_rel:
        // 9. wl_buffer.release() [opcode 0, size 8] -> clear SHM buf_busy[0..2] & tracked_busy[0..3]
        test r9d, r9d
        jnz .ok
        cmp edx, 8
        jb .ok
        cmp [rbx + WlWindow.buf0_id], r8d
        jne .rel_b1
        mov dword [rbx + WlWindow.buf_busy + 0], 0
        jmp .ok
    .rel_b1:
        cmp [rbx + WlWindow.buf1_id], r8d
        jne .rel_b2
        mov dword [rbx + WlWindow.buf_busy + 4], 0
        jmp .ok
    .rel_b2:
        cmp [rbx + WlWindow.buf2_id], r8d
        jne .rel_trk
        mov dword [rbx + WlWindow.buf_busy + 8], 0
        jmp .ok
    .rel_trk:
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

// wl_poll(rdi=WlWindow*, esi=timeout_ms) -> rax=0 ok / -err
wl_poll:
    frame save rbx, r12, r13, r14, locals(pfd: sys.PollFd, iov: sys.Iovec, msg: sys.Msghdr, cbuf: u8[128]), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov r12d, esi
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
        jz .parse
        test word [rsp + frame.pfd + sys.PollFd.revents], sys.POLLERR | sys.POLLHUP
        jnz .hup

    .recv_lp:
        mov r13d, [rbx + WlWindow.rx_len]
        mov eax, WL_RX_BUF_CAP
        sub eax, r13d
        jz .parse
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
        mov edx, sys.MSG_DONTWAIT | sys.MSG_CMSG_CLOEXEC
        call linux.recvmsg
        test rax, rax
        jg .got_bytes
        jz .hup
        cmp rax, -sys.EAGAIN
        je .parse
        cmp rax, -sys.EINTR
        je .recv_lp
        jmp .done

    .got_bytes:
        add [rbx + WlWindow.rx_len], eax
        // Enqueue received SCM_RIGHTS fds into rx_fds ring (closing any overflow)
        mov r14, [rsp + frame.msg + sys.Msghdr.msg_controllen]
        cmp r14, 20
        jb .parse
        xor r13d, r13d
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
        mov r9d, 16
    .fd_lp:
        lea rax, [r9 + 4]
        cmp rax, r8
        ja .cmsg_nx
        lea rcx, [rsp + frame.cbuf]
        add rcx, r13
        mov edi, [rcx + r9]
        mov eax, [rbx + WlWindow.rx_fd_tail]
        mov edx, eax
        sub edx, [rbx + WlWindow.rx_fd_head]
        cmp edx, WL_RX_FD_CAP
        jae .fd_drop
        mov ecx, eax
        and ecx, WL_RX_FD_CAP - 1
        mov [rbx + WlWindow.rx_fds + rcx * 4], edi
        add eax, 1
        mov [rbx + WlWindow.rx_fd_tail], eax
        jmp .fd_nx
    .fd_drop:
        push r8
        push r9
        call linux.close
        pop r9
        pop r8
    .fd_nx:
        add r9, 4
        jmp .fd_lp
    .cmsg_nx:
        add r8, 7
        and r8, -8
        add r13, r8
        jmp .cmsg_lp

    .parse:
        xor r13d, r13d
        mov r14d, [rbx + WlWindow.rx_len]
    .msg_lp:
        mov eax, r14d
        sub eax, r13d
        cmp eax, 8
        jb .compact
        lea rsi, [rbx + WlWindow.rx_buf]
        add rsi, r13
        mov edx, [rsi + 4]
        shr edx, 16
        cmp edx, 8
        jb .hup
        cmp edx, eax
        ja .compact
        mov rdi, rbx
        push rdx
        push rdx
        call wl_dispatch_one
        pop rdx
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
        jz .recv_lp
        lea rdi, [rbx + WlWindow.rx_buf]
        lea rsi, [rbx + WlWindow.rx_buf]
        add rsi, r13
        mov edx, eax
        call mem.copy
        jmp .recv_lp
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

// wl_pump(rdi=WlWindow*, esi=timeout_ms) -> rax=0 ok / -err
wl_pump:
    jmp wl_poll

// wl_open_fd(rdi=WlWindow*, esi=fd, edx=w, ecx=h, r8=title_cstr, r9=input_ptr) -> rax=0 ok / -err
wl_open_fd:
    frame save rbx, r12, r13, r14, r15, locals(tx: u8[256]), align 16
        test rdi, rdi
        jz .bad
        test esi, esi
        js .bad
        test edx, edx
        jz .bad
        test ecx, ecx
        jz .bad
        mov rbx, rdi
        mov r12d, esi               // fd
        mov r14d, edx               // w
        mov r15d, ecx               // h
        mov r13, r9                 // input_ptr
        mov [rsp + frame.tx + 232], r8  // title_cstr
        mov rax, [rbx + WlWindow.app_id_ptr]
        mov [rsp + frame.tx + 240], rax // preserve app_id_ptr
        mov eax, [rbx + WlWindow.cfg_flags]
        mov [rsp + frame.tx + 248], eax // preserve cfg_flags

        mov rdi, rbx
        mov esi, WlWindow.SIZE
        call mem.zero

        mov rax, [rsp + frame.tx + 240]
        mov [rbx + WlWindow.app_id_ptr], rax
        mov eax, [rsp + frame.tx + 248]
        mov [rbx + WlWindow.cfg_flags], eax
        test eax, wl.WIN_CFG_ALPHA
        jz .no_alpha_st
        or dword [rbx + WlWindow.win_state], wl.WIN_STATE_ALPHA
    .no_alpha_st:
        mov [rbx + WlWindow.fd], r12d
        mov dword [rbx + WlWindow.shm_fd], -1
        mov dword [rbx + WlWindow.keymap_fd], -1
        mov dword [rbx + WlWindow.next_id], wl.WL_ID_TOPLEVEL + 1
        mov [rbx + WlWindow.input_ptr], r13
        mov [rbx + WlWindow.width], r14d
        mov [rbx + WlWindow.height], r15d
        test r13, r13
        jz .no_inp_z
        mov rdi, r13
        mov esi, wl.LinuxInput.SIZE
        call mem.zero
        mov [r13 + wl.LinuxInput.client_w], r14d
        mov [r13 + wl.LinuxInput.client_h], r15d
    .no_inp_z:

        // 1. wl_display.get_registry(2) + wl_display.sync(3)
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

        // 2. Bind wl_compositor (4), wl_shm (5), xdg_wm_base (6)
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (40 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov eax, [rbx + WlWindow.comp_name]
        mov [rsp + frame.tx + 8], eax
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel wl_s_comp]
        call wl_append_str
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

        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (32 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov eax, [rbx + WlWindow.shm_name]
        mov [rsp + frame.tx + 8], eax
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel wl_s_shm]
        call wl_append_str
        mov dword [rsp + frame.tx + 24], 1
        mov dword [rsp + frame.tx + 28], wl.WL_ID_SHM
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 32
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (36 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov eax, [rbx + WlWindow.xdg_name]
        mov [rsp + frame.tx + 8], eax
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel wl_s_xdg]
        call wl_append_str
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

        // 3. Create surface (7) -> xdg_surface (8) -> xdg_toplevel (9)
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

        // 4. Optional zxdg_decoration_manager_v1 (SSD default, CSD if WIN_CFG_CSD)
        test dword [rbx + WlWindow.flags], WL_F_HAS_DECOR
        jz .chk_csd_nodecor
        mov r12d, [rbx + WlWindow.next_id]
        add dword [rbx + WlWindow.next_id], 1
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (52 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov eax, [rbx + WlWindow.decor_name]
        mov [rsp + frame.tx + 8], eax
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel wl_s_decor]
        call wl_append_str
        mov dword [rsp + frame.tx + 44], 1
        mov [rsp + frame.tx + 48], r12d
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 52
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

        mov eax, [rbx + WlWindow.next_id]
        add dword [rbx + WlWindow.next_id], 1
        mov [rsp + frame.tx + 0], r12d
        mov dword [rsp + frame.tx + 4], (16 << 16) | wl.ZXDG_DECOR_MGR_REQ_GET_TOPLEVEL
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], wl.WL_ID_TOPLEVEL
        mov [rsp + frame.tx + 16], eax
        mov dword [rsp + frame.tx + 20], (12 << 16) | wl.ZXDG_TOPLEVEL_DECOR_REQ_SET_MODE
        mov ecx, wl.ZXDG_TOPLEVEL_DECOR_MODE_SERVER
        test dword [rbx + WlWindow.cfg_flags], wl.WIN_CFG_CSD
        jz .decor_mode_ok
        mov ecx, wl.ZXDG_TOPLEVEL_DECOR_MODE_CLIENT
        or dword [rbx + WlWindow.win_state], wl.WIN_STATE_CSD
    .decor_mode_ok:
        mov [rsp + frame.tx + 24], ecx
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 28
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close
        jmp .bind_dmabuf

    .chk_csd_nodecor:
        test dword [rbx + WlWindow.cfg_flags], wl.WIN_CFG_CSD
        jz .bind_dmabuf
        or dword [rbx + WlWindow.win_state], wl.WIN_STATE_CSD

    .bind_dmabuf:
        test dword [rbx + WlWindow.flags], WL_F_HAS_DMABUF
        jz .bind_cursor
        mov eax, [rbx + WlWindow.next_id]
        mov [rbx + WlWindow.dmabuf_id], eax
        add dword [rbx + WlWindow.next_id], 1
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (44 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov ecx, [rbx + WlWindow.dmabuf_name]
        mov [rsp + frame.tx + 8], ecx
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel wl_s_dmabuf]
        call wl_append_str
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

    .bind_cursor:
        test dword [rbx + WlWindow.flags], WL_F_HAS_CURSOR
        jz .bind_blur
        mov eax, [rbx + WlWindow.next_id]
        mov [rbx + WlWindow.cursor_mgr_id], eax
        add dword [rbx + WlWindow.next_id], 1
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (52 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov ecx, [rbx + WlWindow.cursor_name]
        mov [rsp + frame.tx + 8], ecx
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel wl_s_cursor]
        call wl_append_str
        mov dword [rsp + frame.tx + 44], 1
        mov eax, [rbx + WlWindow.cursor_mgr_id]
        mov [rsp + frame.tx + 48], eax
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 52
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

    .bind_blur:
        test dword [rbx + WlWindow.flags], WL_F_HAS_BLUR
        jz .bind_seat
        mov eax, [rbx + WlWindow.next_id]
        mov [rbx + WlWindow.blur_mgr_id], eax
        add dword [rbx + WlWindow.next_id], 1
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (52 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov ecx, [rbx + WlWindow.blur_name]
        mov [rsp + frame.tx + 8], ecx
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel wl_s_blur]
        call wl_append_str
        mov dword [rsp + frame.tx + 44], 1
        mov eax, [rbx + WlWindow.blur_mgr_id]
        mov [rsp + frame.tx + 48], eax
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 52
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close

        test dword [rbx + WlWindow.cfg_flags], wl.WIN_CFG_BLUR
        jz .bind_seat
        mov eax, [rbx + WlWindow.next_id]
        mov [rbx + WlWindow.blur_id], eax
        add dword [rbx + WlWindow.next_id], 1
        mov ecx, [rbx + WlWindow.blur_mgr_id]
        mov [rsp + frame.tx + 0], ecx
        mov dword [rsp + frame.tx + 4], (16 << 16) | wl.KDE_BLUR_MGR_REQ_CREATE
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], wl.WL_ID_SURFACE
        mov [rsp + frame.tx + 16], eax
        mov dword [rsp + frame.tx + 20], (8 << 16) | wl.KDE_BLUR_REQ_COMMIT
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 24
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail_close
        or dword [rbx + WlWindow.win_state], wl.WIN_STATE_BLUR

    .bind_seat:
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
        call wl_append_str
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
        mov rsi, [rsp + frame.tx + 232]
        test rsi, rsi
        jz .set_appid
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        lea rdi, [rsp + frame.tx + 8]
        call wl_append_str
        lea edx, [eax + 8]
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
        lea rsi, [rel wl_s_appid]
    .got_appid:
        call wl_append_str
        lea edx, [eax + 8]
        mov ecx, edx
        shl ecx, 16
        or ecx, wl.XDG_TOPLEVEL_REQ_SET_APP_ID
        mov [rsp + frame.tx + 4], ecx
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

        // 5. Wait for initial xdg_surface.configure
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
        mov ecx, [rbx + WlWindow.pending_w]
        mov edx, [rbx + WlWindow.pending_h]
        cmp ecx, 64
        jb .clr_res
        cmp edx, 64
        jb .clr_res
        mov r14d, ecx
        mov r15d, edx
    .clr_res:
        mov rax, [rbx + WlWindow.input_ptr]
        test rax, rax
        jz .alloc_shm
        mov dword [rax + wl.LinuxInput.resized], 0

    .alloc_shm:
        mov rdi, rbx
        mov esi, r14d
        mov edx, r15d
        call wl_resize
        test rax, rax
        jnz .fail_close

        mov rdi, rbx
        call wl_backbuf_ptr
        mov rcx, [rbx + WlWindow.frame_bytes]
        shr rcx, 2
        mov edx, 0xff121622
        test dword [rbx + WlWindow.win_state], wl.WIN_STATE_ALPHA
        jz .clr_init
        xor edx, edx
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
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// wl_open(rdi=WlWindow*, rsi=LinuxInput*, rdx=envp, ecx=width, r8d=height, r9=title_cstr) -> rax=0 ok / -err
wl_open:
    frame save rbx, r12, r13, r14, r15, locals(sa: sys.SockAddrUn, title: u64), align 16
        test rdi, rdi
        jz .bad
        test rdx, rdx
        jz .bad
        test ecx, ecx
        jz .bad
        test r8d, r8d
        jz .bad
        mov rbx, rdi
        mov r12, rsi                // input_ptr
        mov r13, rdx                // envp
        mov r14d, ecx               // width
        mov r15d, r8d               // height
        mov [rsp + frame.title], r9

        // 1. Resolve Wayland socket path
        mov rdi, r13
        lea rsi, [rel wl_s_env_wl]
        call wl_env_lookup
        test rax, rax
        jz .no_env
        mov r10, rax                // WAYLAND_DISPLAY

        xor eax, eax
        cmp byte [r10], '/'
        je .have_xdg
        mov rdi, r13
        lea rsi, [rel wl_s_env_xdg]
        push r10
        push r10
        call wl_env_lookup
        pop r10
        pop r10
        test rax, rax
        jz .no_env
    .have_xdg:
        mov r13, rax                // XDG_RUNTIME_DIR or 0

        push r10
        push r10
        lea rdi, [rsp + 16 + frame.sa]
        mov esi, sys.SockAddrUn.SIZE
        call mem.zero
        pop r10
        pop r10
        mov word [rsp + frame.sa + sys.SockAddrUn.sun_family], sys.AF_UNIX
        lea r8, [rsp + frame.sa + sys.SockAddrUn.sun_path]
        xor r9d, r9d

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
        mov cl, [r10]
        test cl, cl
        jz .path_done
        cmp r9d, 107
        jae .no_env
        mov [r8 + r9], cl
        add r10, 1
        add r9d, 1
        jmp .cp_disp
    .path_done:
        mov byte [r8 + r9], 0

        // 2. socket + connect
        mov edi, sys.AF_UNIX
        mov esi, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
        xor edx, edx
        push r9
        push r9
        call linux.socket
        pop r9
        pop r9
        cmp rax, 0
        jl .done
        mov r13d, eax               // sock_fd

        mov edi, r13d
        lea rsi, [rsp + frame.sa]
        lea edx, [r9d + 3]
        call linux.connect
        cmp rax, 0
        jl .fail_sock

        // 3. Hand off to wl_open_fd(win, sock_fd, w, h, title, input_ptr)
        mov rdi, rbx
        mov esi, r13d
        mov edx, r14d
        mov ecx, r15d
        mov r8, [rsp + frame.title]
        mov r9, r12
        call wl_open_fd
        jmp .done

    .fail_sock:
        mov r12, rax
        mov edi, r13d
        call linux.close
        mov rax, r12
        jmp .done
    .no_env:
        mov rax, -sys.ENOENT
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// wl_resize(rdi=WlWindow*, esi=new_w, edx=new_h) -> rax=0 ok / -err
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
        mov r14d, esi
        mov r15d, edx

        // Destroy old triple-buffered SHM objects if active
        cmp dword [rbx + WlWindow.pool_id], 0
        je .unmap_old
        mov eax, [rbx + WlWindow.buf0_id]
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.WL_BUFFER_REQ_DESTROY
        mov eax, [rbx + WlWindow.buf1_id]
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], (8 << 16) | wl.WL_BUFFER_REQ_DESTROY
        mov eax, [rbx + WlWindow.buf2_id]
        mov [rsp + frame.tx + 16], eax
        mov dword [rsp + frame.tx + 20], (8 << 16) | wl.WL_BUFFER_REQ_DESTROY
        mov eax, [rbx + WlWindow.pool_id]
        mov [rsp + frame.tx + 24], eax
        mov dword [rsp + frame.tx + 28], (8 << 16) | wl.WL_SHM_POOL_REQ_DESTROY
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 32
        mov ecx, -1
        call wl_send_raw
        mov dword [rbx + WlWindow.pool_id], 0
        mov dword [rbx + WlWindow.buf0_id], 0
        mov dword [rbx + WlWindow.buf1_id], 0
        mov dword [rbx + WlWindow.buf2_id], 0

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
        mov dword [rbx + WlWindow.buf_busy + 0], 0
        mov dword [rbx + WlWindow.buf_busy + 4], 0
        mov dword [rbx + WlWindow.buf_busy + 8], 0
        mov rcx, [rbx + WlWindow.input_ptr]
        test rcx, rcx
        jz .calc_sz
        mov [rcx + wl.LinuxInput.client_w], r14d
        mov [rcx + wl.LinuxInput.client_h], r15d
    .calc_sz:
        mov eax, r14d
        mul r15
        shl rax, 2
        mov [rbx + WlWindow.frame_bytes], rax
        lea r12, [rax + rax * 2]    // shm_size = 3 * frame_bytes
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

        // Allocate strictly monotonic IDs: pool_id, buf0_id, buf1_id, buf2_id
        mov r13d, [rbx + WlWindow.next_id]
        mov [rbx + WlWindow.pool_id], r13d
        lea eax, [r13d + 1]
        mov [rbx + WlWindow.buf0_id], eax
        lea eax, [r13d + 2]
        mov [rbx + WlWindow.buf1_id], eax
        lea eax, [r13d + 3]
        mov [rbx + WlWindow.buf2_id], eax
        add dword [rbx + WlWindow.next_id], 4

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

        // create_buffer x 3 (96 bytes)
        mov r12d, r14d
        shl r12d, 2                 // stride = w * 4
        mov r8d, wl.WL_SHM_FORMAT_XRGB8888
        test dword [rbx + WlWindow.win_state], wl.WIN_STATE_ALPHA
        jz .fmt_ok
        mov r8d, wl.WL_SHM_FORMAT_ARGB8888
    .fmt_ok:
        mov r9, [rbx + WlWindow.frame_bytes]

        mov [rsp + frame.tx + 0],  r13d
        mov dword [rsp + frame.tx + 4],  (32 << 16) | wl.WL_SHM_POOL_REQ_CREATE_BUF
        mov eax, [rbx + WlWindow.buf0_id]
        mov [rsp + frame.tx + 8],  eax
        mov dword [rsp + frame.tx + 12], 0
        mov [rsp + frame.tx + 16], r14d
        mov [rsp + frame.tx + 20], r15d
        mov [rsp + frame.tx + 24], r12d
        mov [rsp + frame.tx + 28], r8d

        mov [rsp + frame.tx + 32], r13d
        mov dword [rsp + frame.tx + 36], (32 << 16) | wl.WL_SHM_POOL_REQ_CREATE_BUF
        mov eax, [rbx + WlWindow.buf1_id]
        mov [rsp + frame.tx + 40], eax
        mov [rsp + frame.tx + 44], r9d
        mov [rsp + frame.tx + 48], r14d
        mov [rsp + frame.tx + 52], r15d
        mov [rsp + frame.tx + 56], r12d
        mov [rsp + frame.tx + 60], r8d

        mov [rsp + frame.tx + 64], r13d
        mov dword [rsp + frame.tx + 68], (32 << 16) | wl.WL_SHM_POOL_REQ_CREATE_BUF
        mov eax, [rbx + WlWindow.buf2_id]
        mov [rsp + frame.tx + 72], eax
        lea eax, [r9d + r9d]
        mov [rsp + frame.tx + 76], eax
        mov [rsp + frame.tx + 80], r14d
        mov [rsp + frame.tx + 84], r15d
        mov [rsp + frame.tx + 88], r12d
        mov [rsp + frame.tx + 92], r8d

        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 96
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .done

        // Opaque region (null if ALPHA, full rect if opaque) + set_window_geometry + optional ack_configure
        xor edx, edx
        test dword [rbx + WlWindow.win_state], wl.WIN_STATE_ALPHA
        jz .op_rect
        mov dword [rsp + frame.tx + 0], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.WL_SURFACE_REQ_SET_OPAQUE_REGION
        mov dword [rsp + frame.tx + 8], 0
        mov edx, 12
        jmp .add_geom
    .op_rect:
        mov r12d, [rbx + WlWindow.next_id]
        add dword [rbx + WlWindow.next_id], 1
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
        mov edx, 56
    .add_geom:
        mov dword [rsp + frame.tx + rdx + 0], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + rdx + 4], (24 << 16) | wl.XDG_SURFACE_REQ_SET_WINDOW_GEOMETRY
        mov dword [rsp + frame.tx + rdx + 8], 0
        mov dword [rsp + frame.tx + rdx + 12], 0
        mov [rsp + frame.tx + rdx + 16], r14d
        mov [rsp + frame.tx + rdx + 20], r15d
        add edx, 24
        cmp dword [rbx + WlWindow.pending_ack], 0
        je .send_geom
        mov dword [rbx + WlWindow.pending_ack], 0
        mov dword [rsp + frame.tx + rdx + 0], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + rdx + 4], (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
        mov eax, [rbx + WlWindow.pending_cfg_ser]
        mov [rsp + frame.tx + rdx + 8], eax
        add edx, 12
    .send_geom:
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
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

// wl_check_resize(rdi=WlWindow*, rsi=wl.LinuxInput*, edx=max_w, ecx=max_h) -> rax
wl_check_resize:
    frame save rbx, r12, align 16
        test rdi, rdi
        jz .ret0
        test rsi, rsi
        jz .ret0
        cmp dword [rsi + wl.LinuxInput.resized], 0
        je .ret0
        mov dword [rsi + wl.LinuxInput.resized], 0
        mov eax, [rsi + wl.LinuxInput.client_w]
        mov r8d, [rsi + wl.LinuxInput.client_h]
        cmp eax, 128
        jae .w_lo
        mov eax, 128
    .w_lo:
        cmp eax, edx
        jbe .w_hi
        mov eax, edx
    .w_hi:
        cmp r8d, 128
        jae .h_lo
        mov r8d, 128
    .h_lo:
        cmp r8d, ecx
        jbe .h_hi
        mov r8d, ecx
    .h_hi:
        cmp eax, [rdi + WlWindow.width]
        jne .do_res
        cmp r8d, [rdi + WlWindow.height]
        je .ret0
    .do_res:
        mov esi, eax
        mov edx, r8d
        call wl_resize
        test rax, rax
        jnz .done
        mov eax, 1
        jmp .done
    .ret0:
        xor eax, eax
    .done:
    end
    ret

// wl_start_move(rdi=WlWindow*) -> rax=0 ok / -err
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

// wl_backbuf_ptr(rdi=WlWindow*) -> rax=u32* active non-busy SHM backbuffer (or 0)
wl_backbuf_ptr:
    test rdi, rdi
    jz .z
    mov rax, [rdi + WlWindow.shm_ptr]
    test rax, rax
    jz .z
    mov ecx, [rdi + WlWindow.buf_idx]
    cmp ecx, 3
    jb .chk_cur
    xor ecx, ecx
.chk_cur:
    cmp dword [rdi + WlWindow.buf_busy + rcx * 4], 0
    je .use_slot
    xor ecx, ecx
    cmp dword [rdi + WlWindow.buf_busy + 0], 0
    je .use_slot
    mov ecx, 1
    cmp dword [rdi + WlWindow.buf_busy + 4], 0
    je .use_slot
    mov ecx, 2
    cmp dword [rdi + WlWindow.buf_busy + 8], 0
    je .use_slot
    mov ecx, [rdi + WlWindow.buf_idx]
    cmp ecx, 3
    jb .use_slot
    xor ecx, ecx
.use_slot:
    mov [rdi + WlWindow.buf_idx], ecx
    test ecx, ecx
    jz .ret
    add rax, [rdi + WlWindow.frame_bytes]
    cmp ecx, 1
    je .ret
    add rax, [rdi + WlWindow.frame_bytes]
.ret:
    ret
.z:
    xor eax, eax
    ret

// wl_commit_backbuf(rdi=WlWindow*) -> rax=0 ok / -err
wl_commit_backbuf:
    frame save rbx, locals(tx: u32[16]), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov eax, [rbx + WlWindow.buf_idx]
        cmp eax, 3
        jb .idx_ok
        xor eax, eax
    .idx_ok:
        mov dword [rbx + WlWindow.buf_busy + rax * 4], 1
        test eax, eax
        jnz .chk_b1
        mov ecx, [rbx + WlWindow.buf0_id]
        mov dword [rbx + WlWindow.buf_idx], 1
        jmp .pack
    .chk_b1:
        cmp eax, 1
        jne .use_b2
        mov ecx, [rbx + WlWindow.buf1_id]
        mov dword [rbx + WlWindow.buf_idx], 2
        jmp .pack
    .use_b2:
        mov ecx, [rbx + WlWindow.buf2_id]
        mov dword [rbx + WlWindow.buf_idx], 0
    .pack:
        xor edx, edx
        cmp dword [rbx + WlWindow.pending_ack], 0
        je .no_ack
        mov dword [rbx + WlWindow.pending_ack], 0
        mov dword [rsp + frame.tx + 0], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
        mov eax, [rbx + WlWindow.pending_cfg_ser]
        mov [rsp + frame.tx + 8], eax
        mov edx, 12
    .no_ack:
        mov dword [rsp + frame.tx + rdx + 0],  wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + rdx + 4],  (20 << 16) | wl.WL_SURFACE_REQ_ATTACH
        mov [rsp + frame.tx + rdx + 8], ecx
        mov dword [rsp + frame.tx + rdx + 12], 0
        mov dword [rsp + frame.tx + rdx + 16], 0
        mov dword [rsp + frame.tx + rdx + 20], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + rdx + 24], (24 << 16) | wl.WL_SURFACE_REQ_DAMAGE
        mov dword [rsp + frame.tx + rdx + 28], 0
        mov dword [rsp + frame.tx + rdx + 32], 0
        mov eax, [rbx + WlWindow.width]
        mov [rsp + frame.tx + rdx + 36], eax
        mov eax, [rbx + WlWindow.height]
        mov [rsp + frame.tx + rdx + 40], eax
        mov dword [rsp + frame.tx + rdx + 44], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + rdx + 48], (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
        add edx, 52

        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov ecx, -1
        call wl_send_raw
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// wl_has_dmabuf(rdi=WlWindow*) -> eax=1 if bound, else 0
wl_has_dmabuf:
    xor eax, eax
    test rdi, rdi
    jz .ret
    cmp dword [rdi + WlWindow.dmabuf_id], 0
    setne al
.ret:
    ret

// wl_create_dmabuf_buffer(rdi=WlWindow*, esi=dmabuf_fd, edx=w, ecx=h, r8d=stride, r9d=fourcc) -> eax=wl_buf_id / 0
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
        mov r12d, esi
        mov r13d, edx
        mov r14d, ecx
        mov r15d, r8d
        mov [rsp + frame.tx + 72], r9d

        mov r8d, [rbx + WlWindow.next_id]
        lea r9d, [r8d + 1]
        add dword [rbx + WlWindow.next_id], 2
        mov [rsp + frame.tx + 68], r8d
        mov [rsp + frame.tx + 76], r9d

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

        mov eax, [rsp + frame.tx + 68]
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (28 << 16) | wl.ZWP_PARAMS_REQ_ADD
        mov dword [rsp + frame.tx + 8], 0
        mov dword [rsp + frame.tx + 12], 0
        mov [rsp + frame.tx + 16], r15d
        mov dword [rsp + frame.tx + 20], 0
        mov dword [rsp + frame.tx + 24], 0
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 28
        mov ecx, r12d
        call wl_send_raw
        test rax, rax
        jnz .fail

        mov eax, [rsp + frame.tx + 68]
        mov ecx, [rsp + frame.tx + 76]
        mov edx, [rsp + frame.tx + 72]
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (28 << 16) | wl.ZWP_PARAMS_REQ_CREATE_IMMED
        mov [rsp + frame.tx + 8], ecx
        mov [rsp + frame.tx + 12], r13d
        mov [rsp + frame.tx + 16], r14d
        mov [rsp + frame.tx + 20], edx
        mov dword [rsp + frame.tx + 24], 0
        mov [rsp + frame.tx + 28], eax
        mov dword [rsp + frame.tx + 32], (8 << 16) | wl.ZWP_PARAMS_REQ_DESTROY
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 36
        mov ecx, -1
        call wl_send_raw
        test rax, rax
        jnz .fail

        mov eax, [rsp + frame.tx + 76]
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
wl_present_buffer:
    frame save rbx, locals(tx: u32[16]), align 16
        test rdi, rdi
        jz .bad
        test esi, esi
        jz .bad
        mov rbx, rdi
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
        xor edx, edx
        cmp dword [rbx + WlWindow.pending_ack], 0
        je .no_ack
        mov dword [rbx + WlWindow.pending_ack], 0
        mov dword [rsp + frame.tx + 0], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
        mov eax, [rbx + WlWindow.pending_cfg_ser]
        mov [rsp + frame.tx + 8], eax
        mov edx, 12
    .no_ack:
        mov dword [rsp + frame.tx + rdx + 0],  wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + rdx + 4],  (20 << 16) | wl.WL_SURFACE_REQ_ATTACH
        mov [rsp + frame.tx + rdx + 8], esi
        mov dword [rsp + frame.tx + rdx + 12], 0
        mov dword [rsp + frame.tx + rdx + 16], 0
        mov dword [rsp + frame.tx + rdx + 20], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + rdx + 24], (24 << 16) | wl.WL_SURFACE_REQ_DAMAGE
        mov dword [rsp + frame.tx + rdx + 28], 0
        mov dword [rsp + frame.tx + rdx + 32], 0
        mov eax, [rbx + WlWindow.width]
        mov [rsp + frame.tx + rdx + 36], eax
        mov eax, [rbx + WlWindow.height]
        mov [rsp + frame.tx + rdx + 40], eax
        mov dword [rsp + frame.tx + rdx + 44], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + rdx + 48], (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
        add edx, 52

        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov ecx, -1
        call wl_send_raw
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// wl_track_buffer(rdi=WlWindow*, esi=slot(0..3), edx=wl_buf_id)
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

// wl_buffer_busy(rdi=WlWindow*, esi=slot(0..3)) -> eax=1 if busy, else 0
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
wl_set_app_id:
    test rdi, rdi
    jz .done
    mov [rdi + WlWindow.app_id_ptr], rsi
.done:
    ret

// wl_set_config(rdi=WlWindow*, esi=cfg_flags)
wl_set_config:
    test rdi, rdi
    jz .done
    mov [rdi + WlWindow.cfg_flags], esi
.done:
    ret

// wl_fd(rdi=WlWindow*) -> eax=fd (or -1)
wl_fd:
    test rdi, rdi
    jz .neg
    movsxd rax, dword [rdi + WlWindow.fd]
    ret
.neg:
    mov rax, -1
    ret

// wl_next_event(rdi=WlWindow*, rsi=wl.InputEvent*) -> eax=1 popped / 0 empty
wl_next_event:
    test rdi, rdi
    jz .empty
    test rsi, rsi
    jz .empty
    mov eax, [rdi + WlWindow.ev_head]
    cmp eax, [rdi + WlWindow.ev_tail]
    je .empty
    mov edx, eax
    and edx, wl.WIN_EV_FIFO_MASK
    lea edx, [edx + edx * 2]
    shl rdx, 3
    lea r8, [rdi + WlWindow.ev_fifo]
    add r8, rdx
    mov rcx, [r8 + 0]
    mov [rsi + 0], rcx
    mov rcx, [r8 + 8]
    mov [rsi + 8], rcx
    mov rcx, [r8 + 16]
    mov [rsi + 16], rcx
    add eax, 1
    mov [rdi + WlWindow.ev_head], eax
    mov eax, 1
    ret
.empty:
    xor eax, eax
    ret

// wl_state(rdi=WlWindow*) -> eax=wl.WIN_STATE_*
wl_state:
    xor eax, eax
    test rdi, rdi
    jz .ret
    mov eax, [rdi + WlWindow.win_state]
.ret:
    ret

// wl_has_blur(rdi=WlWindow*) -> eax=1 if org_kde_kwin_blur_manager bound, else 0
wl_has_blur:
    xor eax, eax
    test rdi, rdi
    jz .ret
    cmp dword [rdi + WlWindow.blur_mgr_id], 0
    setne al
.ret:
    ret

// wl_take_keymap_fd(rdi=WlWindow*, rsi=u32* out_size) -> eax=fd or -1
wl_take_keymap_fd:
    test rdi, rdi
    jz .none
    movsxd rax, dword [rdi + WlWindow.keymap_fd]
    cmp rax, 0
    jl .none
    test rsi, rsi
    jz .no_sz
    mov ecx, [rdi + WlWindow.keymap_size]
    mov [rsi], ecx
.no_sz:
    mov dword [rdi + WlWindow.keymap_fd], -1
    mov dword [rdi + WlWindow.keymap_size], 0
    ret
.none:
    mov rax, -1
    ret

// wl_op(rdi=WlWindow*, esi=op, rdx=arg0, rcx=arg1) -> rax=0 ok / -err
wl_op:
    frame save rbx, r12, r13, locals(tx: u8[160]), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov r12, rdx                // arg0
        mov r13, rcx                // arg1

        cmp esi, wl.WIN_OP_MOVE
        jne .op_res
        mov eax, [rbx + WlWindow.seat_id]
        test eax, eax
        jz .ok
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        mov dword [rsp + frame.tx + 4], (16 << 16) | wl.XDG_TOPLEVEL_REQ_MOVE
        mov [rsp + frame.tx + 8], eax
        mov eax, [rbx + WlWindow.btn_serial]
        mov [rsp + frame.tx + 12], eax
        mov edx, 16
        jmp .send

    .op_res:
        cmp esi, wl.WIN_OP_RESIZE
        jne .op_min
        mov eax, [rbx + WlWindow.seat_id]
        test eax, eax
        jz .ok
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        mov dword [rsp + frame.tx + 4], (20 << 16) | wl.XDG_TOPLEVEL_REQ_RESIZE
        mov [rsp + frame.tx + 8], eax
        mov eax, [rbx + WlWindow.btn_serial]
        mov [rsp + frame.tx + 12], eax
        mov [rsp + frame.tx + 16], r12d
        mov edx, 20
        jmp .send

    .op_min:
        cmp esi, wl.WIN_OP_MINIMIZE
        jne .op_max
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.XDG_TOPLEVEL_REQ_SET_MINIMIZED
        mov edx, 8
        jmp .send

    .op_max:
        cmp esi, wl.WIN_OP_MAXIMIZE
        jne .op_fs
        cmp r12d, 2
        jne .max_dir
        test dword [rbx + WlWindow.win_state], wl.WIN_STATE_MAXIMIZED
        jz .do_set_max
        jmp .do_unset_max
    .max_dir:
        test r12d, r12d
        jnz .do_set_max
    .do_unset_max:
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.XDG_TOPLEVEL_REQ_UNSET_MAXIMIZED
        mov edx, 8
        jmp .send
    .do_set_max:
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.XDG_TOPLEVEL_REQ_SET_MAXIMIZED
        mov edx, 8
        jmp .send

    .op_fs:
        cmp esi, wl.WIN_OP_FULLSCREEN
        jne .op_cur
        cmp r12d, 2
        jne .fs_dir
        test dword [rbx + WlWindow.win_state], wl.WIN_STATE_FULLSCREEN
        jz .do_set_fs
        jmp .do_unset_fs
    .fs_dir:
        test r12d, r12d
        jnz .do_set_fs
    .do_unset_fs:
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.XDG_TOPLEVEL_REQ_UNSET_FULLSCREEN
        mov edx, 8
        jmp .send
    .do_set_fs:
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.XDG_TOPLEVEL_REQ_SET_FULLSCREEN
        mov dword [rsp + frame.tx + 8], 0
        mov edx, 12
        jmp .send

    .op_cur:
        cmp esi, wl.WIN_OP_SET_CURSOR
        jne .op_blur
        mov eax, [rbx + WlWindow.cursor_dev_id]
        test eax, eax
        jz .ok
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (16 << 16) | wl.WP_CURSOR_SHAPE_DEV_REQ_SET_SHAPE
        mov eax, [rbx + WlWindow.ptr_enter_ser]
        mov [rsp + frame.tx + 8], eax
        mov [rsp + frame.tx + 12], r12d
        mov edx, 16
        jmp .send

    .op_blur:
        cmp esi, wl.WIN_OP_SET_BLUR
        jne .op_title
        mov ecx, [rbx + WlWindow.blur_mgr_id]
        test ecx, ecx
        jz .ok
        test r12d, r12d
        jz .blur_off
        cmp dword [rbx + WlWindow.blur_id], 0
        jne .ok
        mov eax, [rbx + WlWindow.next_id]
        mov [rbx + WlWindow.blur_id], eax
        add dword [rbx + WlWindow.next_id], 1
        mov [rsp + frame.tx + 0], ecx
        mov dword [rsp + frame.tx + 4], (16 << 16) | wl.KDE_BLUR_MGR_REQ_CREATE
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], wl.WL_ID_SURFACE
        mov [rsp + frame.tx + 16], eax
        mov dword [rsp + frame.tx + 20], (8 << 16) | wl.KDE_BLUR_REQ_COMMIT
        mov dword [rsp + frame.tx + 24], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 28], (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
        or dword [rbx + WlWindow.win_state], wl.WIN_STATE_BLUR
        mov edx, 32
        jmp .send
    .blur_off:
        mov [rsp + frame.tx + 0], ecx
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.KDE_BLUR_MGR_REQ_UNSET
        mov dword [rsp + frame.tx + 8], wl.WL_ID_SURFACE
        mov edx, 12
        mov eax, [rbx + WlWindow.blur_id]
        test eax, eax
        jz .blur_off_cm
        mov dword [rbx + WlWindow.blur_id], 0
        mov [rsp + frame.tx + 12], eax
        mov dword [rsp + frame.tx + 16], (8 << 16) | wl.KDE_BLUR_REQ_RELEASE
        mov edx, 20
    .blur_off_cm:
        mov dword [rsp + frame.tx + rdx + 0], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + rdx + 4], (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
        add edx, 8
        and dword [rbx + WlWindow.win_state], ~wl.WIN_STATE_BLUR
        jmp .send

    .op_title:
        cmp esi, wl.WIN_OP_SET_TITLE
        jne .op_minsz
        test r12, r12
        jz .bad
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        lea rdi, [rsp + frame.tx + 8]
        mov rsi, r12
        call wl_append_str
        lea edx, [eax + 8]
        mov ecx, edx
        shl ecx, 16
        or ecx, wl.XDG_TOPLEVEL_REQ_SET_TITLE
        mov [rsp + frame.tx + 4], ecx
        jmp .send

    .op_minsz:
        cmp esi, wl.WIN_OP_SET_MIN_SIZE
        jne .op_ack
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        mov dword [rsp + frame.tx + 4], (16 << 16) | wl.XDG_TOPLEVEL_REQ_SET_MIN_SIZE
        mov [rsp + frame.tx + 8], r12d
        mov [rsp + frame.tx + 12], r13d
        mov edx, 16
        jmp .send

    .op_ack:
        cmp esi, wl.WIN_OP_ACK_CONFIGURE
        jne .bad
        cmp dword [rbx + WlWindow.pending_ack], 0
        je .ok
        mov dword [rbx + WlWindow.pending_ack], 0
        mov dword [rsp + frame.tx + 0], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
        mov eax, [rbx + WlWindow.pending_cfg_ser]
        mov [rsp + frame.tx + 8], eax
        mov eax, [rbx + WlWindow.pending_w]
        mov ecx, [rbx + WlWindow.pending_h]
        test eax, eax
        jnz .ack_w_ok
        mov eax, [rbx + WlWindow.width]
    .ack_w_ok:
        test ecx, ecx
        jnz .ack_h_ok
        mov ecx, [rbx + WlWindow.height]
    .ack_h_ok:
        mov dword [rsp + frame.tx + 12], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + 16], (24 << 16) | wl.XDG_SURFACE_REQ_SET_WINDOW_GEOMETRY
        mov dword [rsp + frame.tx + 20], 0
        mov dword [rsp + frame.tx + 24], 0
        mov [rsp + frame.tx + 28], eax
        mov [rsp + frame.tx + 32], ecx
        mov edx, 36

    .send:
        mov edi, [rbx + WlWindow.fd]
        lea rsi, [rsp + frame.tx]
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

// wl_present_argb32(rdi=WlWindow*, rsi=u32* argb_pixels) -> rax=0 ok / -err
wl_present_argb32:
    jmp wl_present_xrgb32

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
        test dword [rbx + WlWindow.win_state], wl.WIN_STATE_ALPHA
        jnz .swiz_a
    .swiz:
        mov eax, [rsi + rdx * 4]
        bswap eax
        shr eax, 8
        or eax, 0xff000000
        mov [r8 + rdx * 4], eax
        add rdx, 1
        cmp rdx, rcx
        jb .swiz
        jmp .do_commit
    .swiz_a:
        mov eax, [rsi + rdx * 4]
        bswap eax
        ror eax, 8
        mov [r8 + rdx * 4], eax
        add rdx, 1
        cmp rdx, rcx
        jb .swiz_a
    .do_commit:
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
        mov edi, [rbx + WlWindow.keymap_fd]
        cmp edi, 0
        jl .drain_rx_fds
        call linux.close
        mov dword [rbx + WlWindow.keymap_fd], -1
    .drain_rx_fds:
        mov eax, [rbx + WlWindow.rx_fd_head]
        cmp eax, [rbx + WlWindow.rx_fd_tail]
        je .no_rxfds
        mov ecx, eax
        and ecx, WL_RX_FD_CAP - 1
        mov edi, [rbx + WlWindow.rx_fds + rcx * 4]
        add eax, 1
        mov [rbx + WlWindow.rx_fd_head], eax
        cmp edi, 0
        jl .drain_rx_fds
        call linux.close
        jmp .drain_rx_fds
    .no_rxfds:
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

// ============================================================================
// AArch64 Implementation
// ============================================================================
elseif_arch aarch64

contract wl_env_lookup
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x5, flags
    stack_max 0
    stack_net 0
end

contract wl_append_str
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x5, flags
    stack_max 0
    stack_net 0
end

contract wl_push_ev
    inputs    x0, x1
    outputs   none
    clobbers  x2..x6, flags
    stack_max 0
    stack_net 0
end

contract wl_send_raw
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 224
    stack_net 0
end

contract wl_dispatch_one
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 384
    stack_net 0
end

contract wl_poll
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 768
    stack_net 0
end

contract wl_pump
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 768
    stack_net 0
end

contract wl_open_fd
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 1280
    stack_net 0
end

contract wl_open
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 1600
    stack_net 0
end

contract wl_resize
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 512
    stack_net 0
end

contract wl_check_resize
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 576
    stack_net 0
end

contract wl_start_move
    inputs    x0
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 320
    stack_net 0
end

contract wl_backbuf_ptr
    inputs    x0
    outputs   x0
    clobbers  x1..x3, flags
    stack_max 0
    stack_net 0
end

contract wl_commit_backbuf
    inputs    x0
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 352
    stack_net 0
end

contract wl_has_dmabuf
    inputs    x0
    outputs   x0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract wl_create_dmabuf_buffer
    inputs    x0, x1, x2, x3, x4, x5
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 416
    stack_net 0
end

contract wl_destroy_buffer
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 320
    stack_net 0
end

contract wl_present_buffer
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 352
    stack_net 0
end

contract wl_track_buffer
    inputs    x0, x1, x2
    outputs   none
    clobbers  x3, x4, flags
    stack_max 0
    stack_net 0
end

contract wl_buffer_busy
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2, flags
    stack_max 0
    stack_net 0
end

contract wl_set_app_id
    inputs    x0, x1
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract wl_set_config
    inputs    x0, x1
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract wl_fd
    inputs    x0
    outputs   x0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract wl_next_event
    inputs    x0, x1
    outputs   x0
    clobbers  x2..x6, flags
    stack_max 0
    stack_net 0
end

contract wl_state
    inputs    x0
    outputs   x0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract wl_has_blur
    inputs    x0
    outputs   x0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract wl_take_keymap_fd
    inputs    x0, x1
    outputs   x0
    clobbers  x2, x3, flags
    stack_max 0
    stack_net 0
end

contract wl_op
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 512
    stack_net 0
end

contract wl_present_xrgb32
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 416
    stack_net 0
end

contract wl_present_argb32
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 416
    stack_net 0
end

contract wl_present_rgba32
    inputs    x0, x1
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 416
    stack_net 0
end

contract wl_close
    inputs    x0
    outputs   x0
    clobbers  x1..x17, flags
    stack_max 64
    stack_net 0
end

region text, align=4

// wl_env_lookup(x0=char** envp, x1=key_with_eq_cstr) -> x0=val_cstr or 0
wl_env_lookup:
    cbz x0, .not_found
    cbz x1, .not_found
.env_lp:
    ldr x2, [x0]
    cbz x2, .not_found
    mov x3, x1
    mov x4, x2
.cmp_lp:
    ldrb w5, [x3]
    cbz w5, .match
    ldrb w2, [x4]
    cmp w5, w2
    b.ne .next_env
    add x3, x3, 1
    add x4, x4, 1
    b .cmp_lp
.match:
    mov x0, x4
    ret
.next_env:
    add x0, x0, 8
    b .env_lp
.not_found:
    mov x0, 0
    ret

// wl_append_str(x0=u8* dst, x1=cstr) -> x0=total_bytes_written (4 + padded_len)
wl_append_str:
    mov x2, 0
.len_lp:
    ldrb w3, [x1, x2]
    cbz w3, .got_len
    add x2, x2, 1
    cmp x2, 120
    b.lo .len_lp
.got_len:
    add w3, w2, 1
    str w3, [x0]
    add x4, x0, 4
    mov x3, 0
.cp_lp:
    cmp x3, x2
    b.eq .cp_nul
    ldrb w5, [x1, x3]
    strb w5, [x4, x3]
    add x3, x3, 1
    b .cp_lp
.cp_nul:
    strb wzr, [x4, x3]
    add x3, x3, 1
.pad_lp:
    tst x3, 3
    b.eq .pad_done
    strb wzr, [x4, x3]
    add x3, x3, 1
    b .pad_lp
.pad_done:
    add x0, x3, 4
    ret

// wl_push_ev(x0=WlWindow*, x1=wl.InputEvent*)
wl_push_ev:
    ldr w2, [x0, WlWindow.ev_tail]
    ldr w3, [x0, WlWindow.ev_head]
    sub w4, w2, w3
    cmp w4, wl.WIN_EV_FIFO_CAP
    b.lo .room
    sub w3, w2, wl.WIN_EV_FIFO_CAP - 1
    str w3, [x0, WlWindow.ev_head]
.room:
    and w4, w2, wl.WIN_EV_FIFO_MASK
    mov x5, wl.InputEvent.SIZE
    mul x4, x4, x5
    add x5, x0, WlWindow.ev_fifo
    add x5, x5, x4
    ldr x6, [x1, 0]
    str x6, [x5, 0]
    ldr x6, [x1, 8]
    str x6, [x5, 8]
    ldr x6, [x1, 16]
    str x6, [x5, 16]
    add w2, w2, 1
    str w2, [x0, WlWindow.ev_tail]
    ret

// wl_send_raw(w0=sock_fd, x1=buf, x2=len, w3=opt_fd_or_neg1) -> x0=0 ok / -err
wl_send_raw:
    frame save x30, x19..x21, locals(iov: sys.Iovec, msg: sys.Msghdr, cmsg: sys.CmsghdrFd), align 16
        mov w19, w0
        mov x20, x1
        mov x21, x2
        str w3, [sp, frame.cmsg + sys.CmsghdrFd.fd]
    .lp:
        cbz x21, .ok
        str x20, [sp, frame.iov + sys.Iovec.iov_base]
        str x21, [sp, frame.iov + sys.Iovec.iov_len]
        str xzr, [sp, frame.msg + sys.Msghdr.msg_name]
        str wzr, [sp, frame.msg + sys.Msghdr.msg_namelen]
        add x9, sp, frame.iov
        str x9, [sp, frame.msg + sys.Msghdr.msg_iov]
        mov x9, 1
        str x9, [sp, frame.msg + sys.Msghdr.msg_iovlen]
        str xzr, [sp, frame.msg + sys.Msghdr.msg_control]
        str xzr, [sp, frame.msg + sys.Msghdr.msg_controllen]
        str wzr, [sp, frame.msg + sys.Msghdr.msg_flags]

        ldr w9, [sp, frame.cmsg + sys.CmsghdrFd.fd]
        cmp w9, 0
        b.lt .do_send
        mov x9, sys.CMSG_LEN_FD
        str x9, [sp, frame.cmsg + sys.CmsghdrFd.cmsg_len]
        mov w9, sys.SOL_SOCKET
        str w9, [sp, frame.cmsg + sys.CmsghdrFd.cmsg_level]
        mov w9, sys.SCM_RIGHTS
        str w9, [sp, frame.cmsg + sys.CmsghdrFd.cmsg_type]
        add x9, sp, frame.cmsg
        str x9, [sp, frame.msg + sys.Msghdr.msg_control]
        mov x9, sys.CMSG_SPACE_FD
        str x9, [sp, frame.msg + sys.Msghdr.msg_controllen]
    .do_send:
        mov w0, w19
        add x1, sp, frame.msg
        movi w2, sys.MSG_NOSIGNAL
        bl linux.sendmsg
        cmp x0, 0
        b.gt .sent
        cmn x0, sys.EINTR
        b.eq .lp
        cmn x0, sys.EAGAIN
        b.eq .lp
        b .done
    .sent:
        mov w9, -1
        str w9, [sp, frame.cmsg + sys.CmsghdrFd.fd]
        add x20, x20, x0
        sub x21, x21, x0
        b .lp
    .ok:
        mov x0, 0
    .done:
    end
    ret

// wl_dispatch_one(x0=WlWindow*, x1=u8* msg_ptr, w2=msg_size) -> x0=0 ok / -err
wl_dispatch_one:
    frame save x30, x19..x24, locals(tx: u32[8]), align 16
        mov x19, x0                 // WlWindow*
        mov x20, x1                 // msg_ptr
        mov w21, w2                 // msg_size
        ldr w22, [x20, 0]           // obj_id
        ldr w23, [x20, 4]
        and w23, w23, 0xffff        // opcode

        // 0. wl_display.error
        cmp w22, wl.WL_ID_DISPLAY
        b.ne .chk_reg
        cbnz w23, .ok
        cmp w21, 20
        b.lo .disp_err_ret
        ldr w2, [x20, 16]
        cbz w2, .disp_err_ret
        sub w2, w2, 1
        sub w9, w21, 20
        cmp w2, w9
        b.ls .disp_err_wr
        mov w2, w9
    .disp_err_wr:
        mov x0, 2
        add x1, x20, 20
        bl linux.write_all
    .disp_err_ret:
        mov x0, -sys.EPIPE
        b .done

    .chk_reg:
        // 1. wl_registry.global(name, interface_str, version)
        cmp w22, wl.WL_ID_REGISTRY
        b.ne .chk_cb
        cbnz w23, .ok
        cmp w21, 20
        b.lo .ok
        ldr w22, [x20, 8]           // global name
        ldr w23, [x20, 12]          // str_len
        cbz w23, .ok
        add w9, w23, 3
        and w9, w9, -4
        add w9, w9, 16
        add w10, w9, 4
        cmp w10, w21
        b.hi .ok
        ldr w24, [x20, x9]          // version

        cmp w23, 14
        b.ne .chk_shm
        add x0, x20, 16
        adr x1, wl_s_comp
        mov x2, 14
        bl mem.eq
        cbz x0, .ok
        str w22, [x19, WlWindow.comp_name]
        cmp w24, 4
        b.ls .cv_ok
        mov w24, 4
    .cv_ok:
        str w24, [x19, WlWindow.comp_ver]
        ldr w9, [x19, WlWindow.flags]
        orr w9, w9, WL_F_HAS_COMP
        str w9, [x19, WlWindow.flags]
        b .ok

    .chk_shm:
        cmp w23, 7
        b.ne .chk_xdg
        add x0, x20, 16
        adr x1, wl_s_shm
        mov x2, 7
        bl mem.eq
        cbz x0, .ok
        str w22, [x19, WlWindow.shm_name]
        ldr w9, [x19, WlWindow.flags]
        orr w9, w9, WL_F_HAS_SHM
        str w9, [x19, WlWindow.flags]
        b .ok

    .chk_xdg:
        cmp w23, 12
        b.ne .chk_seat
        add x0, x20, 16
        adr x1, wl_s_xdg
        mov x2, 12
        bl mem.eq
        cbz x0, .ok
        str w22, [x19, WlWindow.xdg_name]
        cmp w24, 2
        b.ls .xv_ok
        mov w24, 2
    .xv_ok:
        str w24, [x19, WlWindow.xdg_ver]
        ldr w9, [x19, WlWindow.flags]
        orr w9, w9, WL_F_HAS_XDG
        str w9, [x19, WlWindow.flags]
        b .ok

    .chk_seat:
        cmp w23, 8
        b.ne .chk_len27
        add x0, x20, 16
        adr x1, wl_s_seat
        mov x2, 8
        bl mem.eq
        cbz x0, .ok
        str w22, [x19, WlWindow.seat_name]
        cmp w24, 5
        b.ls .sv_ok
        mov w24, 5
    .sv_ok:
        str w24, [x19, WlWindow.seat_ver]
        ldr w9, [x19, WlWindow.flags]
        orr w9, w9, WL_F_HAS_SEAT
        str w9, [x19, WlWindow.flags]
        b .ok

    .chk_len27:
        cmp w23, 27
        b.ne .chk_blur
        add x0, x20, 16
        adr x1, wl_s_decor
        mov x2, 27
        bl mem.eq
        cbz x0, .chk_cursor
        str w22, [x19, WlWindow.decor_name]
        ldr w9, [x19, WlWindow.flags]
        orr w9, w9, WL_F_HAS_DECOR
        str w9, [x19, WlWindow.flags]
        b .ok

    .chk_cursor:
        add x0, x20, 16
        adr x1, wl_s_cursor
        mov x2, 27
        bl mem.eq
        cbz x0, .ok
        str w22, [x19, WlWindow.cursor_name]
        ldr w9, [x19, WlWindow.flags]
        orr w9, w9, WL_F_HAS_CURSOR
        str w9, [x19, WlWindow.flags]
        b .ok

    .chk_blur:
        cmp w23, 26
        b.ne .chk_dmabuf
        add x0, x20, 16
        adr x1, wl_s_blur
        mov x2, 26
        bl mem.eq
        cbz x0, .ok
        str w22, [x19, WlWindow.blur_name]
        ldr w9, [x19, WlWindow.flags]
        orr w9, w9, WL_F_HAS_BLUR
        str w9, [x19, WlWindow.flags]
        b .ok

    .chk_dmabuf:
        cmp w23, 20
        b.ne .ok
        cmp w24, 2
        b.lo .ok
        add x0, x20, 16
        adr x1, wl_s_dmabuf
        mov x2, 20
        bl mem.eq
        cbz x0, .ok
        str w22, [x19, WlWindow.dmabuf_name]
        cmp w24, 3
        b.ls .dv_ok
        mov w24, 3
    .dv_ok:
        str w24, [x19, WlWindow.dmabuf_ver]
        ldr w9, [x19, WlWindow.flags]
        orr w9, w9, WL_F_HAS_DMABUF
        str w9, [x19, WlWindow.flags]
        b .ok

    .chk_cb:
        cmp w22, wl.WL_ID_SYNC_CB
        b.ne .chk_xdg_wm
        ldr w9, [x19, WlWindow.flags]
        orr w9, w9, WL_F_SYNC_DONE
        str w9, [x19, WlWindow.flags]
        b .ok

    .chk_xdg_wm:
        cmp w22, wl.WL_ID_XDG_WM
        b.ne .chk_xdg_surf
        cbnz w23, .ok
        cmp w21, 12
        b.lo .ok
        ldr w9, [x20, 8]
        mov w10, wl.WL_ID_XDG_WM
        str w10, [sp, frame.tx + 0]
        movi w10, (12 << 16) | wl.XDG_WM_BASE_REQ_PONG
        str w10, [sp, frame.tx + 4]
        str w9, [sp, frame.tx + 8]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 12
        mov w3, -1
        bl wl_send_raw
        b .done

    .chk_xdg_surf:
        cmp w22, wl.WL_ID_XDG_SURF
        b.ne .chk_toplevel
        cbnz w23, .ok
        cmp w21, 12
        b.lo .ok
        ldr w9, [x20, 8]
        str w9, [x19, WlWindow.pending_cfg_ser]
        ldr w10, [x19, WlWindow.flags]
        orr w10, w10, WL_F_CONFIGURED
        str w10, [x19, WlWindow.flags]
        ldr w10, [x19, WlWindow.cfg_flags]
        tst w10, wl.WIN_CFG_DEFERRED_ACK
        b.eq .imm_ack
        mov w10, 1
        str w10, [x19, WlWindow.pending_ack]
        b .ok
    .imm_ack:
        mov w10, wl.WL_ID_XDG_SURF
        str w10, [sp, frame.tx + 0]
        movi w10, (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
        str w10, [sp, frame.tx + 4]
        str w9, [sp, frame.tx + 8]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 12
        mov w3, -1
        bl wl_send_raw
        b .done

    .chk_toplevel:
        cmp w22, wl.WL_ID_TOPLEVEL
        b.ne .chk_seat_ev
        cmp w23, wl.XDG_TOPLEVEL_EV_CLOSE
        b.ne .chk_tl_cfg
        ldr x9, [x19, WlWindow.input_ptr]
        cbz x9, .tl_close_ev
        mov w10, 1
        str w10, [x9, wl.LinuxInput.quit_req]
    .tl_close_ev:
        mov w9, wl.WIN_EV_CLOSE
        str w9, [sp, frame.tx + wl.InputEvent.type]
        str wzr, [sp, frame.tx + wl.InputEvent.code]
        str wzr, [sp, frame.tx + wl.InputEvent.val]
        str wzr, [sp, frame.tx + wl.InputEvent.aux]
        str wzr, [sp, frame.tx + wl.InputEvent.mods]
        str wzr, [sp, frame.tx + wl.InputEvent.time]
        mov x0, x19
        add x1, sp, frame.tx
        bl wl_push_ev
        b .ok

    .chk_tl_cfg:
        cbnz w23, .ok
        cmp w21, 16
        b.lo .ok
        ldr w9, [x19, WlWindow.win_state]
        movi w10, ~WL_STATE_TL_MASK
        and w9, w9, w10
        cmp w21, 20
        b.lo .tl_st_done
        ldr w10, [x20, 16]
        sub w11, w21, 20
        cmp w10, w11
        b.ls .tl_len_ok
        mov w10, w11
    .tl_len_ok:
        lsr w10, w10, 2
        mov x11, 0
        add x12, x20, 20
    .tl_st_lp:
        cmp w11, w10
        b.hs .tl_st_done
        ldr w13, [x12, x11, lsl 2]
        cmp w13, wl.XDG_TOPLEVEL_STATE_MAXIMIZED
        b.ne .ts2
        orr w9, w9, wl.WIN_STATE_MAXIMIZED
        b .ts_nx
    .ts2:
        cmp w13, wl.XDG_TOPLEVEL_STATE_FULLSCREEN
        b.ne .ts3
        orr w9, w9, wl.WIN_STATE_FULLSCREEN
        b .ts_nx
    .ts3:
        cmp w13, wl.XDG_TOPLEVEL_STATE_RESIZING
        b.ne .ts4
        orr w9, w9, wl.WIN_STATE_RESIZING
        b .ts_nx
    .ts4:
        cmp w13, wl.XDG_TOPLEVEL_STATE_ACTIVATED
        b.ne .ts5
        orr w9, w9, wl.WIN_STATE_ACTIVATED
        b .ts_nx
    .ts5:
        cmp w13, wl.XDG_TOPLEVEL_STATE_TILED_LEFT
        b.ne .ts6
        orr w9, w9, wl.WIN_STATE_TILED_L
        b .ts_nx
    .ts6:
        cmp w13, wl.XDG_TOPLEVEL_STATE_TILED_RIGHT
        b.ne .ts7
        orr w9, w9, wl.WIN_STATE_TILED_R
        b .ts_nx
    .ts7:
        cmp w13, wl.XDG_TOPLEVEL_STATE_TILED_TOP
        b.ne .ts8
        orr w9, w9, wl.WIN_STATE_TILED_T
        b .ts_nx
    .ts8:
        cmp w13, wl.XDG_TOPLEVEL_STATE_TILED_BOTTOM
        b.ne .ts_nx
        orr w9, w9, wl.WIN_STATE_TILED_B
    .ts_nx:
        add x11, x11, 1
        b .tl_st_lp
    .tl_st_done:
        str w9, [x19, WlWindow.win_state]
        ldr w10, [x20, 8]
        ldr w11, [x20, 12]
        cbz w10, .tl_push_cfg
        cbz w11, .tl_push_cfg
        str w10, [x19, WlWindow.pending_w]
        str w11, [x19, WlWindow.pending_h]
        ldr x12, [x19, WlWindow.input_ptr]
        cbz x12, .tl_push_cfg
        str w10, [x12, wl.LinuxInput.client_w]
        str w11, [x12, wl.LinuxInput.client_h]
        mov w13, 1
        str w13, [x12, wl.LinuxInput.resized]
    .tl_push_cfg:
        mov w12, wl.WIN_EV_CONFIGURE
        str w12, [sp, frame.tx + wl.InputEvent.type]
        str w9, [sp, frame.tx + wl.InputEvent.code]
        str w10, [sp, frame.tx + wl.InputEvent.val]
        str w11, [sp, frame.tx + wl.InputEvent.aux]
        ldr w12, [x19, WlWindow.kbd_mods]
        str w12, [sp, frame.tx + wl.InputEvent.mods]
        str wzr, [sp, frame.tx + wl.InputEvent.time]
        mov x0, x19
        add x1, sp, frame.tx
        bl wl_push_ev
        b .ok

    .chk_seat_ev:
        ldr w9, [x19, WlWindow.seat_id]
        cbz w9, .chk_kbd
        cmp w22, w9
        b.ne .chk_kbd
        cbnz w23, .ok
        cmp w21, 12
        b.lo .ok
        ldr w24, [x20, 8]           // caps
        tst w24, wl.WL_SEAT_CAP_KEYBOARD
        b.eq .seat_kbd_lost
        ldr w9, [x19, WlWindow.kbd_id]
        cbnz w9, .seat_ptr
        ldr w9, [x19, WlWindow.flags]
        orr w9, w9, WL_F_HAS_KBD
        str w9, [x19, WlWindow.flags]
        ldr w9, [x19, WlWindow.next_id]
        str w9, [x19, WlWindow.kbd_id]
        add w10, w9, 1
        str w10, [x19, WlWindow.next_id]
        ldr w10, [x19, WlWindow.seat_id]
        str w10, [sp, frame.tx + 0]
        movi w10, (12 << 16) | wl.WL_SEAT_REQ_GET_KEYBOARD
        str w10, [sp, frame.tx + 4]
        str w9, [sp, frame.tx + 8]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 12
        mov w3, -1
        bl wl_send_raw
        b .seat_ptr

    .seat_kbd_lost:
        ldr w9, [x19, WlWindow.kbd_id]
        cbz w9, .seat_ptr
        str wzr, [x19, WlWindow.kbd_id]
        ldr w10, [x19, WlWindow.flags]
        bic w10, w10, WL_F_HAS_KBD
        str w10, [x19, WlWindow.flags]
        ldr w10, [x19, WlWindow.win_state]
        bic w10, w10, wl.WIN_STATE_FOCUSED
        str w10, [x19, WlWindow.win_state]
        ldr w10, [x19, WlWindow.seat_ver]
        cmp w10, 3
        b.lo .kbd_clr_keys
        str w9, [sp, frame.tx + 0]
        movi w10, (8 << 16) | wl.WL_KEYBOARD_REQ_RELEASE
        str w10, [sp, frame.tx + 4]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 8
        mov w3, -1
        bl wl_send_raw
    .kbd_clr_keys:
        ldr x0, [x19, WlWindow.input_ptr]
        cbz x0, .seat_ptr
        add x0, x0, wl.LinuxInput.key_down
        mov x1, 256
        bl mem.zero

    .seat_ptr:
        tst w24, wl.WL_SEAT_CAP_POINTER
        b.eq .seat_ptr_lost
        ldr w9, [x19, WlWindow.ptr_id]
        cbnz w9, .ok
        ldr w9, [x19, WlWindow.flags]
        orr w9, w9, WL_F_HAS_PTR
        str w9, [x19, WlWindow.flags]
        ldr w9, [x19, WlWindow.next_id]
        str w9, [x19, WlWindow.ptr_id]
        add w10, w9, 1
        str w10, [x19, WlWindow.next_id]
        ldr w10, [x19, WlWindow.seat_id]
        str w10, [sp, frame.tx + 0]
        movi w10, (12 << 16) | wl.WL_SEAT_REQ_GET_POINTER
        str w10, [sp, frame.tx + 4]
        str w9, [sp, frame.tx + 8]
        mov x2, 12
        ldr w10, [x19, WlWindow.cursor_mgr_id]
        cbz w10, .send_ptr_get
        ldr w11, [x19, WlWindow.next_id]
        str w11, [x19, WlWindow.cursor_dev_id]
        add w12, w11, 1
        str w12, [x19, WlWindow.next_id]
        str w10, [sp, frame.tx + 12]
        movi w12, (16 << 16) | wl.WP_CURSOR_SHAPE_MGR_REQ_GET_POINTER
        str w12, [sp, frame.tx + 16]
        str w11, [sp, frame.tx + 20]
        str w9, [sp, frame.tx + 24]
        mov x2, 28
    .send_ptr_get:
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov w3, -1
        bl wl_send_raw
        b .done

    .seat_ptr_lost:
        ldr w9, [x19, WlWindow.ptr_id]
        cbz w9, .ok
        str wzr, [x19, WlWindow.ptr_id]
        ldr w10, [x19, WlWindow.flags]
        bic w10, w10, WL_F_HAS_PTR
        str w10, [x19, WlWindow.flags]
        ldr x10, [x19, WlWindow.input_ptr]
        cbz x10, .ptr_rel_wire
        str wzr, [x10, wl.LinuxInput.mouse_buttons]
    .ptr_rel_wire:
        mov x2, 0
        ldr w10, [x19, WlWindow.cursor_dev_id]
        cbz w10, .ptr_chk_ver
        str wzr, [x19, WlWindow.cursor_dev_id]
        str w10, [sp, frame.tx + 0]
        movi w11, (8 << 16) | wl.WP_CURSOR_SHAPE_DEV_REQ_DESTROY
        str w11, [sp, frame.tx + 4]
        mov x2, 8
    .ptr_chk_ver:
        ldr w10, [x19, WlWindow.seat_ver]
        cmp w10, 3
        b.lo .ptr_rel_send
        add x11, sp, frame.tx
        add x11, x11, x2
        str w9, [x11, 0]
        movi w10, (8 << 16) | wl.WL_POINTER_REQ_RELEASE
        str w10, [x11, 4]
        add x2, x2, 8
    .ptr_rel_send:
        cbz x2, .ok
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov w3, -1
        bl wl_send_raw
        b .done

    .chk_kbd:
        ldr w9, [x19, WlWindow.kbd_id]
        cbz w9, .chk_ptr
        cmp w22, w9
        b.ne .chk_ptr

        cmp w23, wl.WL_KEYBOARD_EV_KEY
        b.ne .chk_kbd_keymap
        cmp w21, 24
        b.lo .ok
        ldr w9, [x20, 12]           // time
        ldr w10, [x20, 16]          // key
        ldr w11, [x20, 20]          // state
        ldr x12, [x19, WlWindow.input_ptr]
        cbz x12, .kbd_push_key
        and w13, w10, 0xff
        add x14, x12, wl.LinuxInput.key_down
        ldrb w15, [x14, x13]
        cbz w11, .kbd_rel
        orr w15, w15, 3
        strb w15, [x14, x13]
        cmp w13, wl.LINUX_KEY_ESC
        b.ne .kbd_push_key
        ldr w15, [x19, WlWindow.cfg_flags]
        tst w15, wl.WIN_CFG_NO_ESC_QUIT
        b.ne .kbd_push_key
        mov w15, 1
        str w15, [x12, wl.LinuxInput.quit_req]
        b .kbd_push_key
    .kbd_rel:
        and w15, w15, 2
        strb w15, [x14, x13]
    .kbd_push_key:
        mov w12, wl.WIN_EV_KEY
        str w12, [sp, frame.tx + wl.InputEvent.type]
        str w10, [sp, frame.tx + wl.InputEvent.code]
        str w11, [sp, frame.tx + wl.InputEvent.val]
        str wzr, [sp, frame.tx + wl.InputEvent.aux]
        ldr w12, [x19, WlWindow.kbd_mods]
        str w12, [sp, frame.tx + wl.InputEvent.mods]
        str w9, [sp, frame.tx + wl.InputEvent.time]
        mov x0, x19
        add x1, sp, frame.tx
        bl wl_push_ev
        b .ok

    .chk_kbd_keymap:
        cbnz w23, .chk_kbd_enter
        cmp w21, 16
        b.lo .ok
        mov w24, -1
        ldr w9, [x19, WlWindow.rx_fd_head]
        ldr w10, [x19, WlWindow.rx_fd_tail]
        cmp w9, w10
        b.eq .km_got_fd
        and w10, w9, WL_RX_FD_CAP - 1
        add x11, x19, WlWindow.rx_fds
        ldr w24, [x11, x10, lsl 2]
        add w9, w9, 1
        str w9, [x19, WlWindow.rx_fd_head]
    .km_got_fd:
        ldr w0, [x19, WlWindow.keymap_fd]
        cmp w0, 0
        b.lt .km_store
        bl linux.close
    .km_store:
        str w24, [x19, WlWindow.keymap_fd]
        ldr w9, [x20, 8]            // format
        ldr w10, [x20, 12]          // size
        str w10, [x19, WlWindow.keymap_size]
        mov w11, wl.WIN_EV_KEYMAP
        str w11, [sp, frame.tx + wl.InputEvent.type]
        str w9, [sp, frame.tx + wl.InputEvent.code]
        str w10, [sp, frame.tx + wl.InputEvent.val]
        str wzr, [sp, frame.tx + wl.InputEvent.aux]
        str wzr, [sp, frame.tx + wl.InputEvent.mods]
        str wzr, [sp, frame.tx + wl.InputEvent.time]
        mov x0, x19
        add x1, sp, frame.tx
        bl wl_push_ev
        b .ok

    .chk_kbd_enter:
        cmp w23, wl.WL_KEYBOARD_EV_ENTER
        b.ne .chk_kbd_leave
        cmp w21, 16
        b.lo .ok
        ldr w9, [x19, WlWindow.win_state]
        orr w9, w9, wl.WIN_STATE_FOCUSED
        str w9, [x19, WlWindow.win_state]
        ldr w9, [x20, 8]
        mov w10, wl.WIN_EV_FOCUS
        str w10, [sp, frame.tx + wl.InputEvent.type]
        str wzr, [sp, frame.tx + wl.InputEvent.code]
        mov w10, 1
        str w10, [sp, frame.tx + wl.InputEvent.val]
        str wzr, [sp, frame.tx + wl.InputEvent.aux]
        ldr w10, [x19, WlWindow.kbd_mods]
        str w10, [sp, frame.tx + wl.InputEvent.mods]
        str w9, [sp, frame.tx + wl.InputEvent.time]
        mov x0, x19
        add x1, sp, frame.tx
        bl wl_push_ev
        b .ok

    .chk_kbd_leave:
        cmp w23, wl.WL_KEYBOARD_EV_LEAVE
        b.ne .chk_kbd_mods
        cmp w21, 16
        b.lo .ok
        ldr w9, [x19, WlWindow.win_state]
        bic w9, w9, wl.WIN_STATE_FOCUSED
        str w9, [x19, WlWindow.win_state]
        ldr x0, [x19, WlWindow.input_ptr]
        cbz x0, .kbd_leave_ev
        add x0, x0, wl.LinuxInput.key_down
        mov x1, 256
        bl mem.zero
    .kbd_leave_ev:
        ldr w9, [x20, 8]
        mov w10, wl.WIN_EV_FOCUS
        str w10, [sp, frame.tx + wl.InputEvent.type]
        str wzr, [sp, frame.tx + wl.InputEvent.code]
        str wzr, [sp, frame.tx + wl.InputEvent.val]
        str wzr, [sp, frame.tx + wl.InputEvent.aux]
        ldr w10, [x19, WlWindow.kbd_mods]
        str w10, [sp, frame.tx + wl.InputEvent.mods]
        str w9, [sp, frame.tx + wl.InputEvent.time]
        mov x0, x19
        add x1, sp, frame.tx
        bl wl_push_ev
        b .ok

    .chk_kbd_mods:
        cmp w23, wl.WL_KEYBOARD_EV_MODIFIERS
        b.ne .chk_kbd_rep
        cmp w21, 28
        b.lo .ok
        ldr w9, [x20, 12]           // depressed
        str w9, [x19, WlWindow.kbd_mods]
        mov w10, wl.WIN_EV_MODIFIERS
        str w10, [sp, frame.tx + wl.InputEvent.type]
        ldr w10, [x20, 16]          // latched
        str w10, [sp, frame.tx + wl.InputEvent.code]
        ldr w10, [x20, 20]          // locked
        str w10, [sp, frame.tx + wl.InputEvent.val]
        ldr w10, [x20, 24]          // group
        str w10, [sp, frame.tx + wl.InputEvent.aux]
        str w9, [sp, frame.tx + wl.InputEvent.mods]
        ldr w10, [x20, 8]           // serial
        str w10, [sp, frame.tx + wl.InputEvent.time]
        mov x0, x19
        add x1, sp, frame.tx
        bl wl_push_ev
        b .ok

    .chk_kbd_rep:
        cmp w23, wl.WL_KEYBOARD_EV_REPEAT_INFO
        b.ne .ok
        cmp w21, 16
        b.lo .ok
        mov w9, wl.WIN_EV_REPEAT_INFO
        str w9, [sp, frame.tx + wl.InputEvent.type]
        str wzr, [sp, frame.tx + wl.InputEvent.code]
        ldr w9, [x20, 8]
        str w9, [sp, frame.tx + wl.InputEvent.val]
        ldr w9, [x20, 12]
        str w9, [sp, frame.tx + wl.InputEvent.aux]
        str wzr, [sp, frame.tx + wl.InputEvent.mods]
        str wzr, [sp, frame.tx + wl.InputEvent.time]
        mov x0, x19
        add x1, sp, frame.tx
        bl wl_push_ev
        b .ok

    .chk_ptr:
        ldr w9, [x19, WlWindow.ptr_id]
        cbz w9, .chk_buf_rel
        cmp w22, w9
        b.ne .chk_buf_rel

        cmp w23, wl.WL_POINTER_EV_MOTION
        b.ne .chk_ptr_enter
        cmp w21, 20
        b.lo .ok
        ldr w9, [x20, 12]
        asr w9, w9, 8
        ldr w10, [x20, 16]
        asr w10, w10, 8
        ldr x11, [x19, WlWindow.input_ptr]
        cbz x11, .ptr_mot_ev
        str w9, [x11, wl.LinuxInput.mouse_x]
        str w10, [x11, wl.LinuxInput.mouse_y]
    .ptr_mot_ev:
        mov w11, wl.WIN_EV_MOTION
        str w11, [sp, frame.tx + wl.InputEvent.type]
        str wzr, [sp, frame.tx + wl.InputEvent.code]
        str w9, [sp, frame.tx + wl.InputEvent.val]
        str w10, [sp, frame.tx + wl.InputEvent.aux]
        ldr w11, [x19, WlWindow.kbd_mods]
        str w11, [sp, frame.tx + wl.InputEvent.mods]
        ldr w11, [x20, 8]
        str w11, [sp, frame.tx + wl.InputEvent.time]
        mov x0, x19
        add x1, sp, frame.tx
        bl wl_push_ev
        b .ok

    .chk_ptr_enter:
        cbnz w23, .chk_ptr_leave
        cmp w21, 24
        b.lo .ok
        ldr w12, [x20, 8]           // serial
        str w12, [x19, WlWindow.ptr_enter_ser]
        ldr w9, [x20, 16]
        asr w9, w9, 8
        ldr w10, [x20, 20]
        asr w10, w10, 8
        ldr x11, [x19, WlWindow.input_ptr]
        cbz x11, .ptr_ent_ev
        str w9, [x11, wl.LinuxInput.mouse_x]
        str w10, [x11, wl.LinuxInput.mouse_y]
    .ptr_ent_ev:
        mov w11, wl.WIN_EV_ENTER
        str w11, [sp, frame.tx + wl.InputEvent.type]
        str wzr, [sp, frame.tx + wl.InputEvent.code]
        str w9, [sp, frame.tx + wl.InputEvent.val]
        str w10, [sp, frame.tx + wl.InputEvent.aux]
        ldr w11, [x19, WlWindow.kbd_mods]
        str w11, [sp, frame.tx + wl.InputEvent.mods]
        str w12, [sp, frame.tx + wl.InputEvent.time]
        mov x0, x19
        add x1, sp, frame.tx
        bl wl_push_ev
        b .ok

    .chk_ptr_leave:
        cmp w23, wl.WL_POINTER_EV_LEAVE
        b.ne .chk_ptr_btn
        cmp w21, 16
        b.lo .ok
        ldr w9, [x20, 8]
        mov w10, wl.WIN_EV_LEAVE
        str w10, [sp, frame.tx + wl.InputEvent.type]
        str wzr, [sp, frame.tx + wl.InputEvent.code]
        str wzr, [sp, frame.tx + wl.InputEvent.val]
        str wzr, [sp, frame.tx + wl.InputEvent.aux]
        ldr w10, [x19, WlWindow.kbd_mods]
        str w10, [sp, frame.tx + wl.InputEvent.mods]
        str w9, [sp, frame.tx + wl.InputEvent.time]
        mov x0, x19
        add x1, sp, frame.tx
        bl wl_push_ev
        b .ok

    .chk_ptr_btn:
        cmp w23, wl.WL_POINTER_EV_BUTTON
        b.ne .chk_ptr_axis
        cmp w21, 24
        b.lo .ok
        ldr w9, [x20, 8]
        str w9, [x19, WlWindow.btn_serial]
        ldr w9, [x20, 12]           // time
        ldr w10, [x20, 16]          // Linux BTN_*
        ldr w11, [x20, 20]          // state
        mov w12, 1
        cmp w10, wl.LINUX_BTN_LEFT
        b.eq .upd_btn
        mov w12, 2
        cmp w10, wl.LINUX_BTN_RIGHT
        b.eq .upd_btn
        mov w12, 4
        cmp w10, wl.LINUX_BTN_MIDDLE
        b.eq .upd_btn
        mov w12, w10
        b .push_btn_ev
    .upd_btn:
        ldr x13, [x19, WlWindow.input_ptr]
        cbz x13, .push_btn_ev
        ldr w14, [x13, wl.LinuxInput.mouse_buttons]
        cbz w11, .btn_up
        orr w14, w14, w12
        orr w14, w14, w12, lsl 8
        str w14, [x13, wl.LinuxInput.mouse_buttons]
        b .push_btn_ev
    .btn_up:
        bic w14, w14, w12
        str w14, [x13, wl.LinuxInput.mouse_buttons]
    .push_btn_ev:
        mov w13, wl.WIN_EV_BUTTON
        str w13, [sp, frame.tx + wl.InputEvent.type]
        str w12, [sp, frame.tx + wl.InputEvent.code]
        str w11, [sp, frame.tx + wl.InputEvent.val]
        str wzr, [sp, frame.tx + wl.InputEvent.aux]
        ldr w13, [x19, WlWindow.kbd_mods]
        str w13, [sp, frame.tx + wl.InputEvent.mods]
        str w9, [sp, frame.tx + wl.InputEvent.time]
        mov x0, x19
        add x1, sp, frame.tx
        bl wl_push_ev
        b .ok

    .chk_ptr_axis:
        cmp w23, wl.WL_POINTER_EV_AXIS
        b.ne .ok
        cmp w21, 20
        b.lo .ok
        mov w9, wl.WIN_EV_SCROLL
        str w9, [sp, frame.tx + wl.InputEvent.type]
        ldr w9, [x20, 12]
        str w9, [sp, frame.tx + wl.InputEvent.code]
        ldr w9, [x20, 16]
        str w9, [sp, frame.tx + wl.InputEvent.val]
        str wzr, [sp, frame.tx + wl.InputEvent.aux]
        ldr w9, [x19, WlWindow.kbd_mods]
        str w9, [sp, frame.tx + wl.InputEvent.mods]
        ldr w9, [x20, 8]
        str w9, [sp, frame.tx + wl.InputEvent.time]
        mov x0, x19
        add x1, sp, frame.tx
        bl wl_push_ev
        b .ok

    .chk_buf_rel:
        cbnz w23, .ok
        cmp w21, 8
        b.lo .ok
        ldr w9, [x19, WlWindow.buf0_id]
        cmp w9, w22
        b.ne .rel_b1
        str wzr, [x19, WlWindow.buf_busy + 0]
        b .ok
    .rel_b1:
        ldr w9, [x19, WlWindow.buf1_id]
        cmp w9, w22
        b.ne .rel_b2
        str wzr, [x19, WlWindow.buf_busy + 4]
        b .ok
    .rel_b2:
        ldr w9, [x19, WlWindow.buf2_id]
        cmp w9, w22
        b.ne .rel_trk
        str wzr, [x19, WlWindow.buf_busy + 8]
        b .ok
    .rel_trk:
        mov x9, 0
        add x10, x19, WlWindow.tracked_id
        add x11, x19, WlWindow.tracked_busy
    .rel_lp:
        cmp x9, 4
        b.hs .ok
        ldr w12, [x10, x9, lsl 2]
        cmp w12, w22
        b.eq .rel_hit
        add x9, x9, 1
        b .rel_lp
    .rel_hit:
        str wzr, [x11, x9, lsl 2]
    .ok:
        mov x0, 0
    .done:
    end
    ret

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
align 4

// wl_poll(x0=WlWindow*, w1=timeout_ms) -> x0=0 ok / -err
wl_poll:
    frame save x30, x19..x24, locals(pfd: sys.PollFd, iov: sys.Iovec, msg: sys.Msghdr, cbuf: u8[128]), align 16
        cbz x0, .bad
        mov x19, x0
        mov w20, w1
        ldr w9, [x19, WlWindow.fd]
        cmp w9, 0
        b.lt .bad

        str w9, [sp, frame.pfd + sys.PollFd.fd]
        mov w9, sys.POLLIN
        strh w9, [sp, frame.pfd + sys.PollFd.events]
        strh wzr, [sp, frame.pfd + sys.PollFd.revents]
        add x0, sp, frame.pfd
        mov x1, 1
        mov w2, w20
        bl linux.poll
        cmp x0, 0
        b.lt .poll_err
        b.eq .parse
        ldrh w9, [sp, frame.pfd + sys.PollFd.revents]
        tst w9, sys.POLLERR | sys.POLLHUP
        b.ne .hup

    .recv_lp:
        ldr w21, [x19, WlWindow.rx_len]
        movi w9, WL_RX_BUF_CAP
        sub w9, w9, w21
        cbz w9, .parse
        add x10, x19, WlWindow.rx_buf
        add x10, x10, x21
        str x10, [sp, frame.iov + sys.Iovec.iov_base]
        str x9, [sp, frame.iov + sys.Iovec.iov_len]
        str xzr, [sp, frame.msg + sys.Msghdr.msg_name]
        str wzr, [sp, frame.msg + sys.Msghdr.msg_namelen]
        add x10, sp, frame.iov
        str x10, [sp, frame.msg + sys.Msghdr.msg_iov]
        mov x10, 1
        str x10, [sp, frame.msg + sys.Msghdr.msg_iovlen]
        add x10, sp, frame.cbuf
        str x10, [sp, frame.msg + sys.Msghdr.msg_control]
        mov x10, 128
        str x10, [sp, frame.msg + sys.Msghdr.msg_controllen]
        str wzr, [sp, frame.msg + sys.Msghdr.msg_flags]

        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.msg
        movi w2, sys.MSG_DONTWAIT | sys.MSG_CMSG_CLOEXEC
        bl linux.recvmsg
        cmp x0, 0
        b.gt .got_bytes
        b.eq .hup
        cmn x0, sys.EAGAIN
        b.eq .parse
        cmn x0, sys.EINTR
        b.eq .recv_lp
        b .done

    .got_bytes:
        ldr w9, [x19, WlWindow.rx_len]
        add w9, w9, w0
        str w9, [x19, WlWindow.rx_len]
        ldr x22, [sp, frame.msg + sys.Msghdr.msg_controllen]
        cmp x22, 20
        b.lo .parse
        mov x21, 0
    .cmsg_lp:
        add x9, x21, 16
        cmp x9, x22
        b.hi .parse
        add x10, sp, frame.cbuf
        add x10, x10, x21
        ldr x23, [x10, sys.CmsghdrFd.cmsg_len]
        cmp x23, 16
        b.lo .parse
        add x9, x21, x23
        cmp x9, x22
        b.hi .parse
        ldr w9, [x10, sys.CmsghdrFd.cmsg_level]
        cmp w9, sys.SOL_SOCKET
        b.ne .cmsg_nx
        ldr w9, [x10, sys.CmsghdrFd.cmsg_type]
        cmp w9, sys.SCM_RIGHTS
        b.ne .cmsg_nx
        mov x24, 16
    .fd_lp:
        add x9, x24, 4
        cmp x9, x23
        b.hi .cmsg_nx
        add x10, sp, frame.cbuf
        add x10, x10, x21
        ldr w0, [x10, x24]
        ldr w9, [x19, WlWindow.rx_fd_tail]
        ldr w11, [x19, WlWindow.rx_fd_head]
        sub w11, w9, w11
        cmp w11, WL_RX_FD_CAP
        b.hs .fd_drop
        and w11, w9, WL_RX_FD_CAP - 1
        add x12, x19, WlWindow.rx_fds
        str w0, [x12, x11, lsl 2]
        add w9, w9, 1
        str w9, [x19, WlWindow.rx_fd_tail]
        b .fd_nx
    .fd_drop:
        bl linux.close
    .fd_nx:
        add x24, x24, 4
        b .fd_lp
    .cmsg_nx:
        add x23, x23, 7
        and x23, x23, -8
        add x21, x21, x23
        b .cmsg_lp

    .parse:
        mov w21, 0
        ldr w22, [x19, WlWindow.rx_len]
    .msg_lp:
        sub w9, w22, w21
        cmp w9, 8
        b.lo .compact
        add x1, x19, WlWindow.rx_buf
        add x1, x1, x21
        ldr w23, [x1, 4]
        lsr w23, w23, 16
        cmp w23, 8
        b.lo .hup
        cmp w23, w9
        b.hi .compact
        mov x0, x19
        mov w2, w23
        bl wl_dispatch_one
        cbnz x0, .done
        add w21, w21, w23
        b .msg_lp

    .compact:
        sub w9, w22, w21
        str w9, [x19, WlWindow.rx_len]
        cbz w21, .ok
        cbz w9, .recv_lp
        add x0, x19, WlWindow.rx_buf
        add x1, x0, x21
        mov w2, w9
        bl mem.copy
        b .recv_lp
    .ok:
        mov x0, 0
        b .done
    .poll_err:
        cmn x0, sys.EINTR
        b.eq .ok
        b .done
    .hup:
        ldr x9, [x19, WlWindow.input_ptr]
        cbz x9, .hup_ret
        mov w10, 1
        str w10, [x9, wl.LinuxInput.quit_req]
    .hup_ret:
        mov x0, -sys.EPIPE
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// wl_pump(x0=WlWindow*, w1=timeout_ms) -> x0=0 ok / -err
wl_pump:
    b wl_poll

// wl_open_fd(x0=WlWindow*, w1=fd, w2=w, w3=h, x4=title_cstr, x5=input_ptr) -> x0=0 ok / -err
wl_open_fd:
    frame save x30, x19..x25, locals(tx: u8[256]), align 16
        cbz x0, .bad
        cmp w1, 0
        b.lt .bad
        cbz w2, .bad
        cbz w3, .bad
        mov x19, x0                 // WlWindow*
        mov w20, w1                 // fd
        mov w21, w2                 // w
        mov w22, w3                 // h
        mov x23, x4                 // title_cstr
        mov x24, x5                 // input_ptr
        ldr x25, [x19, WlWindow.app_id_ptr]
        ldr w9, [x19, WlWindow.cfg_flags]
        str w9, [sp, frame.tx + 248]

        mov x0, x19
        movi x1, WlWindow.SIZE
        bl mem.zero

        str x25, [x19, WlWindow.app_id_ptr]
        ldr w9, [sp, frame.tx + 248]
        str w9, [x19, WlWindow.cfg_flags]
        tst w9, wl.WIN_CFG_ALPHA
        b.eq .no_alpha_st
        mov w10, wl.WIN_STATE_ALPHA
        str w10, [x19, WlWindow.win_state]
    .no_alpha_st:
        str w20, [x19, WlWindow.fd]
        mov w9, -1
        str w9, [x19, WlWindow.shm_fd]
        str w9, [x19, WlWindow.keymap_fd]
        mov w9, wl.WL_ID_TOPLEVEL + 1
        str w9, [x19, WlWindow.next_id]
        str x24, [x19, WlWindow.input_ptr]
        str w21, [x19, WlWindow.width]
        str w22, [x19, WlWindow.height]
        cbz x24, .no_inp_z
        mov x0, x24
        mov x1, wl.LinuxInput.SIZE
        bl mem.zero
        str w21, [x24, wl.LinuxInput.client_w]
        str w22, [x24, wl.LinuxInput.client_h]
    .no_inp_z:

        // 1. wl_display.get_registry(2) + wl_display.sync(3)
        mov w9, wl.WL_ID_DISPLAY
        str w9, [sp, frame.tx + 0]
        movi w10, (12 << 16) | wl.WL_DISPLAY_REQ_GET_REGISTRY
        str w10, [sp, frame.tx + 4]
        mov w10, wl.WL_ID_REGISTRY
        str w10, [sp, frame.tx + 8]
        str w9, [sp, frame.tx + 12]
        movi w10, (12 << 16) | wl.WL_DISPLAY_REQ_SYNC
        str w10, [sp, frame.tx + 16]
        mov w10, wl.WL_ID_SYNC_CB
        str w10, [sp, frame.tx + 20]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 24
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close

        mov w25, 40
    .wait_reg:
        ldr w9, [x19, WlWindow.flags]
        tst w9, WL_F_SYNC_DONE
        b.ne .reg_ready
        mov x0, x19
        mov w1, 50
        bl wl_poll
        cbnz x0, .fail_close
        subs w25, w25, 1
        b.ne .wait_reg
        mov x0, -sys.EIO
        b .fail_close

    .reg_ready:
        ldr w9, [x19, WlWindow.flags]
        and w9, w9, WL_F_HAS_COMP | WL_F_HAS_SHM | WL_F_HAS_XDG
        cmp w9, WL_F_HAS_COMP | WL_F_HAS_SHM | WL_F_HAS_XDG
        b.ne .no_env_close

        // 2. Bind wl_compositor (4), wl_shm (5), xdg_wm_base (6)
        mov w9, wl.WL_ID_REGISTRY
        str w9, [sp, frame.tx + 0]
        movi w9, (40 << 16) | wl.WL_REGISTRY_REQ_BIND
        str w9, [sp, frame.tx + 4]
        ldr w9, [x19, WlWindow.comp_name]
        str w9, [sp, frame.tx + 8]
        add x0, sp, frame.tx + 12
        adr x1, wl_s_comp
        bl wl_append_str
        ldr w9, [x19, WlWindow.comp_ver]
        str w9, [sp, frame.tx + 32]
        mov w9, wl.WL_ID_COMPOSITOR
        str w9, [sp, frame.tx + 36]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 40
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close

        mov w9, wl.WL_ID_REGISTRY
        str w9, [sp, frame.tx + 0]
        movi w9, (32 << 16) | wl.WL_REGISTRY_REQ_BIND
        str w9, [sp, frame.tx + 4]
        ldr w9, [x19, WlWindow.shm_name]
        str w9, [sp, frame.tx + 8]
        add x0, sp, frame.tx + 12
        adr x1, wl_s_shm
        bl wl_append_str
        mov w9, 1
        str w9, [sp, frame.tx + 24]
        mov w9, wl.WL_ID_SHM
        str w9, [sp, frame.tx + 28]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 32
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close

        mov w9, wl.WL_ID_REGISTRY
        str w9, [sp, frame.tx + 0]
        movi w9, (36 << 16) | wl.WL_REGISTRY_REQ_BIND
        str w9, [sp, frame.tx + 4]
        ldr w9, [x19, WlWindow.xdg_name]
        str w9, [sp, frame.tx + 8]
        add x0, sp, frame.tx + 12
        adr x1, wl_s_xdg
        bl wl_append_str
        ldr w9, [x19, WlWindow.xdg_ver]
        str w9, [sp, frame.tx + 28]
        mov w9, wl.WL_ID_XDG_WM
        str w9, [sp, frame.tx + 32]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 36
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close

        // 3. Create surface (7) -> xdg_surface (8) -> xdg_toplevel (9)
        mov w9, wl.WL_ID_COMPOSITOR
        str w9, [sp, frame.tx + 0]
        movi w9, (12 << 16) | wl.WL_COMPOSITOR_REQ_CREATE_SURFACE
        str w9, [sp, frame.tx + 4]
        mov w9, wl.WL_ID_SURFACE
        str w9, [sp, frame.tx + 8]
        mov w10, wl.WL_ID_XDG_WM
        str w10, [sp, frame.tx + 12]
        movi w10, (16 << 16) | wl.XDG_WM_BASE_REQ_GET_XDG_SURFACE
        str w10, [sp, frame.tx + 16]
        mov w10, wl.WL_ID_XDG_SURF
        str w10, [sp, frame.tx + 20]
        str w9, [sp, frame.tx + 24]
        str w10, [sp, frame.tx + 28]
        movi w9, (12 << 16) | wl.XDG_SURFACE_REQ_GET_TOPLEVEL
        str w9, [sp, frame.tx + 32]
        mov w9, wl.WL_ID_TOPLEVEL
        str w9, [sp, frame.tx + 36]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 40
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close

        // 4. Optional zxdg_decoration_manager_v1
        ldr w9, [x19, WlWindow.flags]
        tst w9, WL_F_HAS_DECOR
        b.eq .chk_csd_nodecor
        ldr w25, [x19, WlWindow.next_id]
        add w9, w25, 1
        str w9, [x19, WlWindow.next_id]
        mov w9, wl.WL_ID_REGISTRY
        str w9, [sp, frame.tx + 0]
        movi w9, (52 << 16) | wl.WL_REGISTRY_REQ_BIND
        str w9, [sp, frame.tx + 4]
        ldr w9, [x19, WlWindow.decor_name]
        str w9, [sp, frame.tx + 8]
        add x0, sp, frame.tx + 12
        adr x1, wl_s_decor
        bl wl_append_str
        mov w9, 1
        str w9, [sp, frame.tx + 44]
        str w25, [sp, frame.tx + 48]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 52
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close

        ldr w9, [x19, WlWindow.next_id]
        add w10, w9, 1
        str w10, [x19, WlWindow.next_id]
        str w25, [sp, frame.tx + 0]
        movi w10, (16 << 16) | wl.ZXDG_DECOR_MGR_REQ_GET_TOPLEVEL
        str w10, [sp, frame.tx + 4]
        str w9, [sp, frame.tx + 8]
        mov w10, wl.WL_ID_TOPLEVEL
        str w10, [sp, frame.tx + 12]
        str w9, [sp, frame.tx + 16]
        movi w10, (12 << 16) | wl.ZXDG_TOPLEVEL_DECOR_REQ_SET_MODE
        str w10, [sp, frame.tx + 20]
        mov w10, wl.ZXDG_TOPLEVEL_DECOR_MODE_SERVER
        ldr w11, [x19, WlWindow.cfg_flags]
        tst w11, wl.WIN_CFG_CSD
        b.eq .decor_mode_ok
        mov w10, wl.ZXDG_TOPLEVEL_DECOR_MODE_CLIENT
        ldr w11, [x19, WlWindow.win_state]
        orr w11, w11, wl.WIN_STATE_CSD
        str w11, [x19, WlWindow.win_state]
    .decor_mode_ok:
        str w10, [sp, frame.tx + 24]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 28
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close
        b .bind_dmabuf

    .chk_csd_nodecor:
        ldr w9, [x19, WlWindow.cfg_flags]
        tst w9, wl.WIN_CFG_CSD
        b.eq .bind_dmabuf
        ldr w9, [x19, WlWindow.win_state]
        orr w9, w9, wl.WIN_STATE_CSD
        str w9, [x19, WlWindow.win_state]

    .bind_dmabuf:
        ldr w9, [x19, WlWindow.flags]
        tst w9, WL_F_HAS_DMABUF
        b.eq .bind_cursor
        ldr w9, [x19, WlWindow.next_id]
        str w9, [x19, WlWindow.dmabuf_id]
        add w10, w9, 1
        str w10, [x19, WlWindow.next_id]
        mov w10, wl.WL_ID_REGISTRY
        str w10, [sp, frame.tx + 0]
        movi w10, (44 << 16) | wl.WL_REGISTRY_REQ_BIND
        str w10, [sp, frame.tx + 4]
        ldr w10, [x19, WlWindow.dmabuf_name]
        str w10, [sp, frame.tx + 8]
        add x0, sp, frame.tx + 12
        adr x1, wl_s_dmabuf
        bl wl_append_str
        ldr w10, [x19, WlWindow.dmabuf_ver]
        str w10, [sp, frame.tx + 36]
        ldr w10, [x19, WlWindow.dmabuf_id]
        str w10, [sp, frame.tx + 40]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 44
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close

    .bind_cursor:
        ldr w9, [x19, WlWindow.flags]
        tst w9, WL_F_HAS_CURSOR
        b.eq .bind_blur
        ldr w9, [x19, WlWindow.next_id]
        str w9, [x19, WlWindow.cursor_mgr_id]
        add w10, w9, 1
        str w10, [x19, WlWindow.next_id]
        mov w10, wl.WL_ID_REGISTRY
        str w10, [sp, frame.tx + 0]
        movi w10, (52 << 16) | wl.WL_REGISTRY_REQ_BIND
        str w10, [sp, frame.tx + 4]
        ldr w10, [x19, WlWindow.cursor_name]
        str w10, [sp, frame.tx + 8]
        add x0, sp, frame.tx + 12
        adr x1, wl_s_cursor
        bl wl_append_str
        mov w10, 1
        str w10, [sp, frame.tx + 44]
        ldr w10, [x19, WlWindow.cursor_mgr_id]
        str w10, [sp, frame.tx + 48]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 52
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close

    .bind_blur:
        ldr w9, [x19, WlWindow.flags]
        tst w9, WL_F_HAS_BLUR
        b.eq .bind_seat
        ldr w9, [x19, WlWindow.next_id]
        str w9, [x19, WlWindow.blur_mgr_id]
        add w10, w9, 1
        str w10, [x19, WlWindow.next_id]
        mov w10, wl.WL_ID_REGISTRY
        str w10, [sp, frame.tx + 0]
        movi w10, (52 << 16) | wl.WL_REGISTRY_REQ_BIND
        str w10, [sp, frame.tx + 4]
        ldr w10, [x19, WlWindow.blur_name]
        str w10, [sp, frame.tx + 8]
        add x0, sp, frame.tx + 12
        adr x1, wl_s_blur
        bl wl_append_str
        mov w10, 1
        str w10, [sp, frame.tx + 44]
        ldr w10, [x19, WlWindow.blur_mgr_id]
        str w10, [sp, frame.tx + 48]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 52
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close

        ldr w9, [x19, WlWindow.cfg_flags]
        tst w9, wl.WIN_CFG_BLUR
        b.eq .bind_seat
        ldr w9, [x19, WlWindow.next_id]
        str w9, [x19, WlWindow.blur_id]
        add w10, w9, 1
        str w10, [x19, WlWindow.next_id]
        ldr w10, [x19, WlWindow.blur_mgr_id]
        str w10, [sp, frame.tx + 0]
        movi w10, (16 << 16) | wl.KDE_BLUR_MGR_REQ_CREATE
        str w10, [sp, frame.tx + 4]
        str w9, [sp, frame.tx + 8]
        mov w10, wl.WL_ID_SURFACE
        str w10, [sp, frame.tx + 12]
        str w9, [sp, frame.tx + 16]
        movi w10, (8 << 16) | wl.KDE_BLUR_REQ_COMMIT
        str w10, [sp, frame.tx + 20]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 24
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close
        ldr w9, [x19, WlWindow.win_state]
        orr w9, w9, wl.WIN_STATE_BLUR
        str w9, [x19, WlWindow.win_state]

    .bind_seat:
        ldr w9, [x19, WlWindow.flags]
        tst w9, WL_F_HAS_SEAT
        b.eq .set_title
        ldr w9, [x19, WlWindow.next_id]
        str w9, [x19, WlWindow.seat_id]
        add w10, w9, 1
        str w10, [x19, WlWindow.next_id]
        mov w10, wl.WL_ID_REGISTRY
        str w10, [sp, frame.tx + 0]
        movi w10, (32 << 16) | wl.WL_REGISTRY_REQ_BIND
        str w10, [sp, frame.tx + 4]
        ldr w10, [x19, WlWindow.seat_name]
        str w10, [sp, frame.tx + 8]
        add x0, sp, frame.tx + 12
        adr x1, wl_s_seat
        bl wl_append_str
        ldr w10, [x19, WlWindow.seat_ver]
        str w10, [sp, frame.tx + 24]
        ldr w10, [x19, WlWindow.seat_id]
        str w10, [sp, frame.tx + 28]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 32
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close

    .set_title:
        cbz x23, .set_appid
        mov w9, wl.WL_ID_TOPLEVEL
        str w9, [sp, frame.tx + 0]
        add x0, sp, frame.tx + 8
        mov x1, x23
        bl wl_append_str
        add x2, x0, 8
        lsl w9, w2, 16
        orr w9, w9, wl.XDG_TOPLEVEL_REQ_SET_TITLE
        str w9, [sp, frame.tx + 4]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close

    .set_appid:
        mov w9, wl.WL_ID_TOPLEVEL
        str w9, [sp, frame.tx + 0]
        add x0, sp, frame.tx + 8
        ldr x1, [x19, WlWindow.app_id_ptr]
        cbnz x1, .got_appid
        adr x1, wl_s_appid
    .got_appid:
        bl wl_append_str
        add x2, x0, 8
        lsl w9, w2, 16
        orr w9, w9, wl.XDG_TOPLEVEL_REQ_SET_APP_ID
        str w9, [sp, frame.tx + 4]
        add x10, sp, frame.tx
        add x10, x10, x2
        mov w9, wl.WL_ID_TOPLEVEL
        str w9, [x10, 0]
        movi w9, (16 << 16) | wl.XDG_TOPLEVEL_REQ_SET_MIN_SIZE
        str w9, [x10, 4]
        mov w9, 256
        str w9, [x10, 8]
        str w9, [x10, 12]
        mov w9, wl.WL_ID_SURFACE
        str w9, [x10, 16]
        movi w9, (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
        str w9, [x10, 20]
        add x2, x2, 24
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail_close

        // 5. Wait for initial xdg_surface.configure
        mov w25, 40
    .wait_cfg:
        ldr w9, [x19, WlWindow.flags]
        tst w9, WL_F_CONFIGURED
        b.ne .cfg_ready
        mov x0, x19
        mov w1, 50
        bl wl_poll
        cbnz x0, .fail_close
        subs w25, w25, 1
        b.ne .wait_cfg
        mov x0, -sys.EIO
        b .fail_close

    .cfg_ready:
        ldr w9, [x19, WlWindow.pending_w]
        ldr w10, [x19, WlWindow.pending_h]
        cmp w9, 64
        b.lo .clr_res
        cmp w10, 64
        b.lo .clr_res
        mov w21, w9
        mov w22, w10
    .clr_res:
        ldr x9, [x19, WlWindow.input_ptr]
        cbz x9, .alloc_shm
        str wzr, [x9, wl.LinuxInput.resized]

    .alloc_shm:
        mov x0, x19
        mov w1, w21
        mov w2, w22
        bl wl_resize
        cbnz x0, .fail_close

        mov x0, x19
        bl wl_backbuf_ptr
        ldr x9, [x19, WlWindow.frame_bytes]
        lsr x9, x9, 2
        movi w10, 0xff121622
        ldr w11, [x19, WlWindow.win_state]
        tst w11, wl.WIN_STATE_ALPHA
        b.eq .clr_init
        mov w10, 0
    .clr_init:
        str w10, [x0], 4
        subs x9, x9, 1
        b.ne .clr_init

        mov x0, x19
        bl wl_commit_backbuf
        cbnz x0, .fail_close
        mov x0, 0
        b .done

    .no_env_close:
        mov x0, -sys.ENOENT
    .fail_close:
        mov x25, x0
        mov x0, x19
        bl wl_close
        mov x0, x25
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// wl_open(x0=WlWindow*, x1=LinuxInput*, x2=envp, w3=width, w4=height, x5=title_cstr) -> x0=0 ok / -err
wl_open:
    frame save x30, x19..x26, locals(sa: sys.SockAddrUn), align 16
        cbz x0, .bad
        cbz x2, .bad
        cbz w3, .bad
        cbz w4, .bad
        mov x19, x0                 // win
        mov x20, x1                 // input_ptr
        mov x21, x2                 // envp
        mov w22, w3                 // w
        mov w23, w4                 // h
        mov x24, x5                 // title

        mov x0, x21
        adr x1, wl_s_env_wl
        bl wl_env_lookup
        cbz x0, .no_env
        mov x25, x0                 // WAYLAND_DISPLAY

        mov x26, 0                  // XDG_RUNTIME_DIR or 0
        ldrb w9, [x25]
        cmp w9, '/'
        b.eq .have_xdg
        mov x0, x21
        adr x1, wl_s_env_xdg
        bl wl_env_lookup
        cbz x0, .no_env
        mov x26, x0
    .have_xdg:
        add x0, sp, frame.sa
        mov x1, sys.SockAddrUn.SIZE
        bl mem.zero
        mov w9, sys.AF_UNIX
        strh w9, [sp, frame.sa + sys.SockAddrUn.sun_family]
        add x10, sp, frame.sa + sys.SockAddrUn.sun_path
        mov x21, 0                  // cursor

        cbz x26, .cp_disp
    .cp_xdg:
        ldrb w9, [x26]
        cbz w9, .add_slash
        cmp x21, 100
        b.hs .no_env
        strb w9, [x10, x21]
        add x26, x26, 1
        add x21, x21, 1
        b .cp_xdg
    .add_slash:
        mov w9, '/'
        strb w9, [x10, x21]
        add x21, x21, 1
    .cp_disp:
        ldrb w9, [x25]
        cbz w9, .path_done
        cmp x21, 107
        b.hs .no_env
        strb w9, [x10, x21]
        add x25, x25, 1
        add x21, x21, 1
        b .cp_disp
    .path_done:
        strb wzr, [x10, x21]

        mov x0, sys.AF_UNIX
        movi x1, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
        mov x2, 0
        bl linux.socket
        cmp x0, 0
        b.lt .done
        mov w25, w0                 // sock_fd

        mov w0, w25
        add x1, sp, frame.sa
        add x2, x21, 3
        bl linux.connect
        cmp x0, 0
        b.lt .fail_sock

        mov x0, x19
        mov w1, w25
        mov w2, w22
        mov w3, w23
        mov x4, x24
        mov x5, x20
        bl wl_open_fd
        b .done

    .fail_sock:
        mov x24, x0
        mov w0, w25
        bl linux.close
        mov x0, x24
        b .done
    .no_env:
        mov x0, -sys.ENOENT
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// wl_resize(x0=WlWindow*, w1=new_w, w2=new_h) -> x0=0 ok / -err
wl_resize:
    frame save x30, x19..x24, locals(tx: u32[32]), align 16
        cbz x0, .bad
        cmp w1, 64
        b.lo .bad
        cmp w2, 64
        b.lo .bad
        cmp w1, 4096
        b.hi .bad
        cmp w2, 4096
        b.hi .bad
        mov x19, x0
        mov w20, w1                 // new_w
        mov w21, w2                 // new_h

        ldr w9, [x19, WlWindow.pool_id]
        cbz w9, .unmap_old
        ldr w10, [x19, WlWindow.buf0_id]
        str w10, [sp, frame.tx + 0]
        movi w11, (8 << 16) | wl.WL_BUFFER_REQ_DESTROY
        str w11, [sp, frame.tx + 4]
        ldr w10, [x19, WlWindow.buf1_id]
        str w10, [sp, frame.tx + 8]
        str w11, [sp, frame.tx + 12]
        ldr w10, [x19, WlWindow.buf2_id]
        str w10, [sp, frame.tx + 16]
        str w11, [sp, frame.tx + 20]
        str w9, [sp, frame.tx + 24]
        movi w11, (8 << 16) | wl.WL_SHM_POOL_REQ_DESTROY
        str w11, [sp, frame.tx + 28]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 32
        mov w3, -1
        bl wl_send_raw
        str wzr, [x19, WlWindow.pool_id]
        str wzr, [x19, WlWindow.buf0_id]
        str wzr, [x19, WlWindow.buf1_id]
        str wzr, [x19, WlWindow.buf2_id]

    .unmap_old:
        ldr x0, [x19, WlWindow.shm_ptr]
        cbz x0, .close_old_fd
        ldr x1, [x19, WlWindow.shm_size]
        bl linux.munmap
        str xzr, [x19, WlWindow.shm_ptr]
    .close_old_fd:
        ldr w0, [x19, WlWindow.shm_fd]
        cmp w0, 0
        b.lt .alloc_new
        bl linux.close
        mov w9, -1
        str w9, [x19, WlWindow.shm_fd]

    .alloc_new:
        str w20, [x19, WlWindow.width]
        str w21, [x19, WlWindow.height]
        str wzr, [x19, WlWindow.buf_idx]
        str wzr, [x19, WlWindow.buf_busy + 0]
        str wzr, [x19, WlWindow.buf_busy + 4]
        str wzr, [x19, WlWindow.buf_busy + 8]
        ldr x9, [x19, WlWindow.input_ptr]
        cbz x9, .calc_sz
        str w20, [x9, wl.LinuxInput.client_w]
        str w21, [x9, wl.LinuxInput.client_h]
    .calc_sz:
        umull x9, w20, w21
        lsl x9, x9, 2               // frame_bytes
        str x9, [x19, WlWindow.frame_bytes]
        add x22, x9, x9, lsl 1      // shm_size = 3 * frame_bytes
        str x22, [x19, WlWindow.shm_size]

        adr x0, wl_s_memfd
        mov x1, sys.MFD_CLOEXEC
        bl linux.memfd_create
        cmp x0, 0
        b.lt .done
        str w0, [x19, WlWindow.shm_fd]

        mov x1, x22
        bl linux.ftruncate
        cmp x0, 0
        b.lt .done

        mov x0, 0
        mov x1, x22
        mov x2, sys.PROT_READ | sys.PROT_WRITE
        mov x3, sys.MAP_SHARED
        ldr w4, [x19, WlWindow.shm_fd]
        mov x5, 0
        bl linux.mmap
        cmn x0, 4095
        b.hs .nomem
        str x0, [x19, WlWindow.shm_ptr]

        ldr w23, [x19, WlWindow.next_id]
        str w23, [x19, WlWindow.pool_id]
        add w9, w23, 1
        str w9, [x19, WlWindow.buf0_id]
        add w9, w23, 2
        str w9, [x19, WlWindow.buf1_id]
        add w9, w23, 3
        str w9, [x19, WlWindow.buf2_id]
        add w9, w23, 4
        str w9, [x19, WlWindow.next_id]

        mov w9, wl.WL_ID_SHM
        str w9, [sp, frame.tx + 0]
        movi w9, (16 << 16) | wl.WL_SHM_REQ_CREATE_POOL
        str w9, [sp, frame.tx + 4]
        str w23, [sp, frame.tx + 8]
        str w22, [sp, frame.tx + 12]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 16
        ldr w3, [x19, WlWindow.shm_fd]
        bl wl_send_raw
        cbnz x0, .done

        // create_buffer x 3 (96B)
        lsl w9, w20, 2              // stride
        mov w10, wl.WL_SHM_FORMAT_XRGB8888
        ldr w11, [x19, WlWindow.win_state]
        tst w11, wl.WIN_STATE_ALPHA
        b.eq .fmt_ok
        mov w10, wl.WL_SHM_FORMAT_ARGB8888
    .fmt_ok:
        ldr x11, [x19, WlWindow.frame_bytes]
        movi w12, (32 << 16) | wl.WL_SHM_POOL_REQ_CREATE_BUF

        str w23, [sp, frame.tx + 0]
        str w12, [sp, frame.tx + 4]
        ldr w13, [x19, WlWindow.buf0_id]
        str w13, [sp, frame.tx + 8]
        str wzr, [sp, frame.tx + 12]
        str w20, [sp, frame.tx + 16]
        str w21, [sp, frame.tx + 20]
        str w9,  [sp, frame.tx + 24]
        str w10, [sp, frame.tx + 28]

        str w23, [sp, frame.tx + 32]
        str w12, [sp, frame.tx + 36]
        ldr w13, [x19, WlWindow.buf1_id]
        str w13, [sp, frame.tx + 40]
        str w11, [sp, frame.tx + 44]
        str w20, [sp, frame.tx + 48]
        str w21, [sp, frame.tx + 52]
        str w9,  [sp, frame.tx + 56]
        str w10, [sp, frame.tx + 60]

        str w23, [sp, frame.tx + 64]
        str w12, [sp, frame.tx + 68]
        ldr w13, [x19, WlWindow.buf2_id]
        str w13, [sp, frame.tx + 72]
        lsl w13, w11, 1
        str w13, [sp, frame.tx + 76]
        str w20, [sp, frame.tx + 80]
        str w21, [sp, frame.tx + 84]
        str w9,  [sp, frame.tx + 88]
        str w10, [sp, frame.tx + 92]

        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 96
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .done

        // Opaque region + set_window_geometry + optional ack_configure
        ldr w9, [x19, WlWindow.win_state]
        tst w9, wl.WIN_STATE_ALPHA
        b.eq .op_rect
        mov w9, wl.WL_ID_SURFACE
        str w9, [sp, frame.tx + 0]
        movi w9, (12 << 16) | wl.WL_SURFACE_REQ_SET_OPAQUE_REGION
        str w9, [sp, frame.tx + 4]
        str wzr, [sp, frame.tx + 8]
        mov x2, 12
        b .add_geom
    .op_rect:
        ldr w9, [x19, WlWindow.next_id]
        add w10, w9, 1
        str w10, [x19, WlWindow.next_id]
        mov w10, wl.WL_ID_COMPOSITOR
        str w10, [sp, frame.tx + 0]
        movi w10, (12 << 16) | wl.WL_COMPOSITOR_REQ_CREATE_REGION
        str w10, [sp, frame.tx + 4]
        str w9, [sp, frame.tx + 8]
        str w9, [sp, frame.tx + 12]
        movi w10, (24 << 16) | wl.WL_REGION_REQ_ADD
        str w10, [sp, frame.tx + 16]
        str wzr, [sp, frame.tx + 20]
        str wzr, [sp, frame.tx + 24]
        str w20, [sp, frame.tx + 28]
        str w21, [sp, frame.tx + 32]
        mov w10, wl.WL_ID_SURFACE
        str w10, [sp, frame.tx + 36]
        movi w10, (12 << 16) | wl.WL_SURFACE_REQ_SET_OPAQUE_REGION
        str w10, [sp, frame.tx + 40]
        str w9, [sp, frame.tx + 44]
        str w9, [sp, frame.tx + 48]
        movi w10, (8 << 16) | wl.WL_REGION_REQ_DESTROY
        str w10, [sp, frame.tx + 52]
        mov x2, 56
    .add_geom:
        add x10, sp, frame.tx
        add x10, x10, x2
        mov w9, wl.WL_ID_XDG_SURF
        str w9, [x10, 0]
        movi w9, (24 << 16) | wl.XDG_SURFACE_REQ_SET_WINDOW_GEOMETRY
        str w9, [x10, 4]
        str wzr, [x10, 8]
        str wzr, [x10, 12]
        str w20, [x10, 16]
        str w21, [x10, 20]
        add x2, x2, 24
        ldr w9, [x19, WlWindow.pending_ack]
        cbz w9, .send_geom
        str wzr, [x19, WlWindow.pending_ack]
        add x10, sp, frame.tx
        add x10, x10, x2
        mov w9, wl.WL_ID_XDG_SURF
        str w9, [x10, 0]
        movi w9, (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
        str w9, [x10, 4]
        ldr w9, [x19, WlWindow.pending_cfg_ser]
        str w9, [x10, 8]
        add x2, x2, 12
    .send_geom:
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov w3, -1
        bl wl_send_raw
        b .done

    .nomem:
        mov x0, -sys.ENOMEM
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// wl_check_resize(x0=WlWindow*, x1=wl.LinuxInput*, w2=max_w, w3=max_h) -> x0
wl_check_resize:
    frame save x30, x19, align 16
        cbz x0, .ret0
        cbz x1, .ret0
        ldr w9, [x1, wl.LinuxInput.resized]
        cbz w9, .ret0
        str wzr, [x1, wl.LinuxInput.resized]
        ldr w9, [x1, wl.LinuxInput.client_w]
        ldr w10, [x1, wl.LinuxInput.client_h]
        cmp w9, 128
        b.hs .w_lo
        mov w9, 128
    .w_lo:
        cmp w9, w2
        b.ls .w_hi
        mov w9, w2
    .w_hi:
        cmp w10, 128
        b.hs .h_lo
        mov w10, 128
    .h_lo:
        cmp w10, w3
        b.ls .h_hi
        mov w10, w3
    .h_hi:
        ldr w11, [x0, WlWindow.width]
        cmp w9, w11
        b.ne .do_res
        ldr w11, [x0, WlWindow.height]
        cmp w10, w11
        b.eq .ret0
    .do_res:
        mov w1, w9
        mov w2, w10
        bl wl_resize
        cbnz x0, .done
        mov x0, 1
        b .done
    .ret0:
        mov x0, 0
    .done:
    end
    ret

// wl_start_move(x0=WlWindow*) -> x0=0 ok / -err
wl_start_move:
    frame save x30, x19, locals(tx: u32[8]), align 16
        cbz x0, .bad
        mov x19, x0
        ldr w9, [x19, WlWindow.seat_id]
        cbz w9, .ok
        mov w10, wl.WL_ID_TOPLEVEL
        str w10, [sp, frame.tx + 0]
        movi w10, (16 << 16) | wl.XDG_TOPLEVEL_REQ_MOVE
        str w10, [sp, frame.tx + 4]
        str w9, [sp, frame.tx + 8]
        ldr w9, [x19, WlWindow.btn_serial]
        str w9, [sp, frame.tx + 12]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 16
        mov w3, -1
        bl wl_send_raw
        b .done
    .ok:
        mov x0, 0
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// wl_backbuf_ptr(x0=WlWindow*) -> x0=u32* active non-busy SHM backbuffer (or 0)
wl_backbuf_ptr:
    cbz x0, .z
    ldr x1, [x0, WlWindow.shm_ptr]
    cbz x1, .z
    ldr w2, [x0, WlWindow.buf_idx]
    cmp w2, 3
    b.lo .chk_cur
    mov w2, 0
.chk_cur:
    add x3, x0, WlWindow.buf_busy
    ldr w3, [x3, x2, lsl 2]
    cbz w3, .use_slot
    mov w2, 0
    ldr w3, [x0, WlWindow.buf_busy + 0]
    cbz w3, .use_slot
    mov w2, 1
    ldr w3, [x0, WlWindow.buf_busy + 4]
    cbz w3, .use_slot
    mov w2, 2
    ldr w3, [x0, WlWindow.buf_busy + 8]
    cbz w3, .use_slot
    ldr w2, [x0, WlWindow.buf_idx]
    cmp w2, 3
    b.lo .use_slot
    mov w2, 0
.use_slot:
    str w2, [x0, WlWindow.buf_idx]
    ldr x3, [x0, WlWindow.frame_bytes]
    madd x0, x2, x3, x1
    ret
.z:
    mov x0, 0
    ret

// wl_commit_backbuf(x0=WlWindow*) -> x0=0 ok / -err
wl_commit_backbuf:
    frame save x30, x19, locals(tx: u32[16]), align 16
        cbz x0, .bad
        mov x19, x0
        ldr w9, [x19, WlWindow.buf_idx]
        cmp w9, 3
        b.lo .idx_ok
        mov w9, 0
    .idx_ok:
        add x10, x19, WlWindow.buf_busy
        mov w11, 1
        str w11, [x10, x9, lsl 2]
        cbnz w9, .chk_b1
        ldr w10, [x19, WlWindow.buf0_id]
        mov w11, 1
        str w11, [x19, WlWindow.buf_idx]
        b .pack
    .chk_b1:
        cmp w9, 1
        b.ne .use_b2
        ldr w10, [x19, WlWindow.buf1_id]
        mov w11, 2
        str w11, [x19, WlWindow.buf_idx]
        b .pack
    .use_b2:
        ldr w10, [x19, WlWindow.buf2_id]
        str wzr, [x19, WlWindow.buf_idx]
    .pack:
        mov x2, 0
        ldr w9, [x19, WlWindow.pending_ack]
        cbz w9, .no_ack
        str wzr, [x19, WlWindow.pending_ack]
        mov w9, wl.WL_ID_XDG_SURF
        str w9, [sp, frame.tx + 0]
        movi w9, (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
        str w9, [sp, frame.tx + 4]
        ldr w9, [x19, WlWindow.pending_cfg_ser]
        str w9, [sp, frame.tx + 8]
        mov x2, 12
    .no_ack:
        add x11, sp, frame.tx
        add x11, x11, x2
        mov w9, wl.WL_ID_SURFACE
        str w9, [x11, 0]
        movi w12, (20 << 16) | wl.WL_SURFACE_REQ_ATTACH
        str w12, [x11, 4]
        str w10, [x11, 8]
        str wzr, [x11, 12]
        str wzr, [x11, 16]
        str w9, [x11, 20]
        movi w12, (24 << 16) | wl.WL_SURFACE_REQ_DAMAGE
        str w12, [x11, 24]
        str wzr, [x11, 28]
        str wzr, [x11, 32]
        ldr w12, [x19, WlWindow.width]
        str w12, [x11, 36]
        ldr w12, [x19, WlWindow.height]
        str w12, [x11, 40]
        str w9, [x11, 44]
        movi w12, (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
        str w12, [x11, 48]
        add x2, x2, 52

        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov w3, -1
        bl wl_send_raw
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// wl_has_dmabuf(x0=WlWindow*) -> x0=1 if bound, else 0
wl_has_dmabuf:
    cbz x0, .z
    ldr w0, [x0, WlWindow.dmabuf_id]
    cmp w0, 0
    cset x0, ne
    ret
.z:
    mov x0, 0
    ret

// wl_create_dmabuf_buffer(x0=WlWindow*, w1=dmabuf_fd, w2=w, w3=h, w4=stride, w5=fourcc) -> x0=wl_buf_id / 0
wl_create_dmabuf_buffer:
    frame save x30, x19..x26, locals(tx: u32[16]), align 16
        cbz x0, .fail
        cmp w1, 0
        b.lt .fail
        mov x19, x0
        ldr w9, [x19, WlWindow.dmabuf_id]
        cbz w9, .fail
        mov w20, w1                 // dmabuf_fd
        mov w21, w2                 // w
        mov w22, w3                 // h
        mov w23, w4                 // stride
        mov w24, w5                 // fourcc

        ldr w25, [x19, WlWindow.next_id] // params_id
        add w26, w25, 1                  // buf_id
        add w10, w25, 2
        str w10, [x19, WlWindow.next_id]

        str w9, [sp, frame.tx + 0]
        movi w10, (12 << 16) | wl.ZWP_DMABUF_REQ_CREATE_PARAMS
        str w10, [sp, frame.tx + 4]
        str w25, [sp, frame.tx + 8]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 12
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail

        str w25, [sp, frame.tx + 0]
        movi w10, (28 << 16) | wl.ZWP_PARAMS_REQ_ADD
        str w10, [sp, frame.tx + 4]
        str wzr, [sp, frame.tx + 8]
        str wzr, [sp, frame.tx + 12]
        str w23, [sp, frame.tx + 16]
        str wzr, [sp, frame.tx + 20]
        str wzr, [sp, frame.tx + 24]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 28
        mov w3, w20
        bl wl_send_raw
        cbnz x0, .fail

        str w25, [sp, frame.tx + 0]
        movi w10, (28 << 16) | wl.ZWP_PARAMS_REQ_CREATE_IMMED
        str w10, [sp, frame.tx + 4]
        str w26, [sp, frame.tx + 8]
        str w21, [sp, frame.tx + 12]
        str w22, [sp, frame.tx + 16]
        str w24, [sp, frame.tx + 20]
        str wzr, [sp, frame.tx + 24]
        str w25, [sp, frame.tx + 28]
        movi w10, (8 << 16) | wl.ZWP_PARAMS_REQ_DESTROY
        str w10, [sp, frame.tx + 32]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 36
        mov w3, -1
        bl wl_send_raw
        cbnz x0, .fail

        mov w0, w26
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// wl_destroy_buffer(x0=WlWindow*, w1=wl_buf_id) -> x0=0 ok / -err
wl_destroy_buffer:
    frame save x30, x19, locals(tx: u32[4]), align 16
        cbz x0, .bad
        cbz w1, .ok
        mov x19, x0
        str w1, [sp, frame.tx + 0]
        movi w9, (8 << 16) | wl.WL_BUFFER_REQ_DESTROY
        str w9, [sp, frame.tx + 4]
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov x2, 8
        mov w3, -1
        bl wl_send_raw
        b .done
    .ok:
        mov x0, 0
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// wl_present_buffer(x0=WlWindow*, w1=wl_buf_id) -> x0=0 ok / -err
wl_present_buffer:
    frame save x30, x19, locals(tx: u32[16]), align 16
        cbz x0, .bad
        cbz w1, .bad
        mov x19, x0
        mov x9, 0
        add x10, x19, WlWindow.tracked_id
        add x11, x19, WlWindow.tracked_busy
    .trk_lp:
        cmp x9, 4
        b.hs .trk_done
        ldr w12, [x10, x9, lsl 2]
        cmp w12, w1
        b.eq .trk_hit
        add x9, x9, 1
        b .trk_lp
    .trk_hit:
        mov w12, 1
        str w12, [x11, x9, lsl 2]
    .trk_done:
        mov x2, 0
        ldr w9, [x19, WlWindow.pending_ack]
        cbz w9, .no_ack
        str wzr, [x19, WlWindow.pending_ack]
        mov w9, wl.WL_ID_XDG_SURF
        str w9, [sp, frame.tx + 0]
        movi w9, (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
        str w9, [sp, frame.tx + 4]
        ldr w9, [x19, WlWindow.pending_cfg_ser]
        str w9, [sp, frame.tx + 8]
        mov x2, 12
    .no_ack:
        add x11, sp, frame.tx
        add x11, x11, x2
        mov w9, wl.WL_ID_SURFACE
        str w9, [x11, 0]
        movi w12, (20 << 16) | wl.WL_SURFACE_REQ_ATTACH
        str w12, [x11, 4]
        str w1, [x11, 8]
        str wzr, [x11, 12]
        str wzr, [x11, 16]
        str w9, [x11, 20]
        movi w12, (24 << 16) | wl.WL_SURFACE_REQ_DAMAGE
        str w12, [x11, 24]
        str wzr, [x11, 28]
        str wzr, [x11, 32]
        ldr w12, [x19, WlWindow.width]
        str w12, [x11, 36]
        ldr w12, [x19, WlWindow.height]
        str w12, [x11, 40]
        str w9, [x11, 44]
        movi w12, (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
        str w12, [x11, 48]
        add x2, x2, 52

        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov w3, -1
        bl wl_send_raw
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// wl_track_buffer(x0=WlWindow*, w1=slot(0..3), w2=wl_buf_id)
wl_track_buffer:
    cbz x0, .done
    cmp w1, 4
    b.hs .done
    add x3, x0, WlWindow.tracked_id
    mov w4, w1
    str w2, [x3, x4, lsl 2]
    add x3, x0, WlWindow.tracked_busy
    str wzr, [x3, x4, lsl 2]
.done:
    ret

// wl_buffer_busy(x0=WlWindow*, w1=slot(0..3)) -> x0=1 if busy, else 0
wl_buffer_busy:
    cbz x0, .z
    cmp w1, 4
    b.hs .z
    add x2, x0, WlWindow.tracked_busy
    mov w1, w1
    ldr w0, [x2, x1, lsl 2]
    ret
.z:
    mov x0, 0
    ret

// wl_set_app_id(x0=WlWindow*, x1=app_id_cstr)
wl_set_app_id:
    cbz x0, .done
    str x1, [x0, WlWindow.app_id_ptr]
.done:
    ret

// wl_set_config(x0=WlWindow*, w1=cfg_flags)
wl_set_config:
    cbz x0, .done
    str w1, [x0, WlWindow.cfg_flags]
.done:
    ret

// wl_fd(x0=WlWindow*) -> x0=fd (or -1)
wl_fd:
    cbz x0, .neg
    ldrsw x0, [x0, WlWindow.fd]
    ret
.neg:
    mov x0, -1
    ret

// wl_next_event(x0=WlWindow*, x1=wl.InputEvent*) -> x0=1 popped / 0 empty
wl_next_event:
    cbz x0, .empty
    cbz x1, .empty
    ldr w2, [x0, WlWindow.ev_head]
    ldr w3, [x0, WlWindow.ev_tail]
    cmp w2, w3
    b.eq .empty
    and w4, w2, wl.WIN_EV_FIFO_MASK
    mov x5, wl.InputEvent.SIZE
    mul x4, x4, x5
    add x5, x0, WlWindow.ev_fifo
    add x5, x5, x4
    ldr x6, [x5, 0]
    str x6, [x1, 0]
    ldr x6, [x5, 8]
    str x6, [x1, 8]
    ldr x6, [x5, 16]
    str x6, [x1, 16]
    add w2, w2, 1
    str w2, [x0, WlWindow.ev_head]
    mov x0, 1
    ret
.empty:
    mov x0, 0
    ret

// wl_state(x0=WlWindow*) -> x0=wl.WIN_STATE_*
wl_state:
    cbz x0, .z
    ldr w0, [x0, WlWindow.win_state]
    ret
.z:
    mov x0, 0
    ret

// wl_has_blur(x0=WlWindow*) -> x0=1 if bound, else 0
wl_has_blur:
    cbz x0, .z
    ldr w0, [x0, WlWindow.blur_mgr_id]
    cmp w0, 0
    cset x0, ne
    ret
.z:
    mov x0, 0
    ret

// wl_take_keymap_fd(x0=WlWindow*, x1=u32* out_size) -> x0=fd or -1
wl_take_keymap_fd:
    cbz x0, .none
    ldrsw x2, [x0, WlWindow.keymap_fd]
    cmp x2, 0
    b.lt .none
    cbz x1, .no_sz
    ldr w3, [x0, WlWindow.keymap_size]
    str w3, [x1]
.no_sz:
    mov w3, -1
    str w3, [x0, WlWindow.keymap_fd]
    str wzr, [x0, WlWindow.keymap_size]
    mov x0, x2
    ret
.none:
    mov x0, -1
    ret

// wl_op(x0=WlWindow*, w1=op, x2=arg0, x3=arg1) -> x0=0 ok / -err
wl_op:
    frame save x30, x19..x21, locals(tx: u8[160]), align 16
        cbz x0, .bad
        mov x19, x0
        mov x20, x2                 // arg0
        mov x21, x3                 // arg1

        cmp w1, wl.WIN_OP_MOVE
        b.ne .op_res
        ldr w9, [x19, WlWindow.seat_id]
        cbz w9, .ok
        mov w10, wl.WL_ID_TOPLEVEL
        str w10, [sp, frame.tx + 0]
        movi w10, (16 << 16) | wl.XDG_TOPLEVEL_REQ_MOVE
        str w10, [sp, frame.tx + 4]
        str w9, [sp, frame.tx + 8]
        ldr w9, [x19, WlWindow.btn_serial]
        str w9, [sp, frame.tx + 12]
        mov x2, 16
        b .send

    .op_res:
        cmp w1, wl.WIN_OP_RESIZE
        b.ne .op_min
        ldr w9, [x19, WlWindow.seat_id]
        cbz w9, .ok
        mov w10, wl.WL_ID_TOPLEVEL
        str w10, [sp, frame.tx + 0]
        movi w10, (20 << 16) | wl.XDG_TOPLEVEL_REQ_RESIZE
        str w10, [sp, frame.tx + 4]
        str w9, [sp, frame.tx + 8]
        ldr w9, [x19, WlWindow.btn_serial]
        str w9, [sp, frame.tx + 12]
        str w20, [sp, frame.tx + 16]
        mov x2, 20
        b .send

    .op_min:
        cmp w1, wl.WIN_OP_MINIMIZE
        b.ne .op_max
        mov w10, wl.WL_ID_TOPLEVEL
        str w10, [sp, frame.tx + 0]
        movi w10, (8 << 16) | wl.XDG_TOPLEVEL_REQ_SET_MINIMIZED
        str w10, [sp, frame.tx + 4]
        mov x2, 8
        b .send

    .op_max:
        cmp w1, wl.WIN_OP_MAXIMIZE
        b.ne .op_fs
        cmp w20, 2
        b.ne .max_dir
        ldr w9, [x19, WlWindow.win_state]
        tst w9, wl.WIN_STATE_MAXIMIZED
        b.eq .do_set_max
        b .do_unset_max
    .max_dir:
        cbnz w20, .do_set_max
    .do_unset_max:
        mov w10, wl.WL_ID_TOPLEVEL
        str w10, [sp, frame.tx + 0]
        movi w10, (8 << 16) | wl.XDG_TOPLEVEL_REQ_UNSET_MAXIMIZED
        str w10, [sp, frame.tx + 4]
        mov x2, 8
        b .send
    .do_set_max:
        mov w10, wl.WL_ID_TOPLEVEL
        str w10, [sp, frame.tx + 0]
        movi w10, (8 << 16) | wl.XDG_TOPLEVEL_REQ_SET_MAXIMIZED
        str w10, [sp, frame.tx + 4]
        mov x2, 8
        b .send

    .op_fs:
        cmp w1, wl.WIN_OP_FULLSCREEN
        b.ne .op_cur
        cmp w20, 2
        b.ne .fs_dir
        ldr w9, [x19, WlWindow.win_state]
        tst w9, wl.WIN_STATE_FULLSCREEN
        b.eq .do_set_fs
        b .do_unset_fs
    .fs_dir:
        cbnz w20, .do_set_fs
    .do_unset_fs:
        mov w10, wl.WL_ID_TOPLEVEL
        str w10, [sp, frame.tx + 0]
        movi w10, (8 << 16) | wl.XDG_TOPLEVEL_REQ_UNSET_FULLSCREEN
        str w10, [sp, frame.tx + 4]
        mov x2, 8
        b .send
    .do_set_fs:
        mov w10, wl.WL_ID_TOPLEVEL
        str w10, [sp, frame.tx + 0]
        movi w10, (12 << 16) | wl.XDG_TOPLEVEL_REQ_SET_FULLSCREEN
        str w10, [sp, frame.tx + 4]
        str wzr, [sp, frame.tx + 8]
        mov x2, 12
        b .send

    .op_cur:
        cmp w1, wl.WIN_OP_SET_CURSOR
        b.ne .op_blur
        ldr w9, [x19, WlWindow.cursor_dev_id]
        cbz w9, .ok
        str w9, [sp, frame.tx + 0]
        movi w10, (16 << 16) | wl.WP_CURSOR_SHAPE_DEV_REQ_SET_SHAPE
        str w10, [sp, frame.tx + 4]
        ldr w9, [x19, WlWindow.ptr_enter_ser]
        str w9, [sp, frame.tx + 8]
        str w20, [sp, frame.tx + 12]
        mov x2, 16
        b .send

    .op_blur:
        cmp w1, wl.WIN_OP_SET_BLUR
        b.ne .op_title
        ldr w9, [x19, WlWindow.blur_mgr_id]
        cbz w9, .ok
        cbz w20, .blur_off
        ldr w10, [x19, WlWindow.blur_id]
        cbnz w10, .ok
        ldr w10, [x19, WlWindow.next_id]
        str w10, [x19, WlWindow.blur_id]
        add w11, w10, 1
        str w11, [x19, WlWindow.next_id]
        str w9, [sp, frame.tx + 0]
        movi w11, (16 << 16) | wl.KDE_BLUR_MGR_REQ_CREATE
        str w11, [sp, frame.tx + 4]
        str w10, [sp, frame.tx + 8]
        mov w11, wl.WL_ID_SURFACE
        str w11, [sp, frame.tx + 12]
        str w10, [sp, frame.tx + 16]
        movi w12, (8 << 16) | wl.KDE_BLUR_REQ_COMMIT
        str w12, [sp, frame.tx + 20]
        str w11, [sp, frame.tx + 24]
        movi w12, (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
        str w12, [sp, frame.tx + 28]
        ldr w12, [x19, WlWindow.win_state]
        orr w12, w12, wl.WIN_STATE_BLUR
        str w12, [x19, WlWindow.win_state]
        mov x2, 32
        b .send
    .blur_off:
        str w9, [sp, frame.tx + 0]
        movi w10, (12 << 16) | wl.KDE_BLUR_MGR_REQ_UNSET
        str w10, [sp, frame.tx + 4]
        mov w10, wl.WL_ID_SURFACE
        str w10, [sp, frame.tx + 8]
        mov x2, 12
        ldr w10, [x19, WlWindow.blur_id]
        cbz w10, .blur_off_cm
        str wzr, [x19, WlWindow.blur_id]
        str w10, [sp, frame.tx + 12]
        movi w11, (8 << 16) | wl.KDE_BLUR_REQ_RELEASE
        str w11, [sp, frame.tx + 16]
        mov x2, 20
    .blur_off_cm:
        add x11, sp, frame.tx
        add x11, x11, x2
        mov w10, wl.WL_ID_SURFACE
        str w10, [x11, 0]
        movi w10, (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
        str w10, [x11, 4]
        add x2, x2, 8
        ldr w10, [x19, WlWindow.win_state]
        bic w10, w10, wl.WIN_STATE_BLUR
        str w10, [x19, WlWindow.win_state]
        b .send

    .op_title:
        cmp w1, wl.WIN_OP_SET_TITLE
        b.ne .op_minsz
        cbz x20, .bad
        mov w9, wl.WL_ID_TOPLEVEL
        str w9, [sp, frame.tx + 0]
        add x0, sp, frame.tx + 8
        mov x1, x20
        bl wl_append_str
        add x2, x0, 8
        lsl w9, w2, 16
        orr w9, w9, wl.XDG_TOPLEVEL_REQ_SET_TITLE
        str w9, [sp, frame.tx + 4]
        b .send

    .op_minsz:
        cmp w1, wl.WIN_OP_SET_MIN_SIZE
        b.ne .op_ack
        mov w9, wl.WL_ID_TOPLEVEL
        str w9, [sp, frame.tx + 0]
        movi w9, (16 << 16) | wl.XDG_TOPLEVEL_REQ_SET_MIN_SIZE
        str w9, [sp, frame.tx + 4]
        str w20, [sp, frame.tx + 8]
        str w21, [sp, frame.tx + 12]
        mov x2, 16
        b .send

    .op_ack:
        cmp w1, wl.WIN_OP_ACK_CONFIGURE
        b.ne .bad
        ldr w9, [x19, WlWindow.pending_ack]
        cbz w9, .ok
        str wzr, [x19, WlWindow.pending_ack]
        mov w9, wl.WL_ID_XDG_SURF
        str w9, [sp, frame.tx + 0]
        movi w10, (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
        str w10, [sp, frame.tx + 4]
        ldr w10, [x19, WlWindow.pending_cfg_ser]
        str w10, [sp, frame.tx + 8]
        ldr w10, [x19, WlWindow.pending_w]
        cbnz w10, .ack_w_ok
        ldr w10, [x19, WlWindow.width]
    .ack_w_ok:
        ldr w11, [x19, WlWindow.pending_h]
        cbnz w11, .ack_h_ok
        ldr w11, [x19, WlWindow.height]
    .ack_h_ok:
        str w9, [sp, frame.tx + 12]
        movi w9, (24 << 16) | wl.XDG_SURFACE_REQ_SET_WINDOW_GEOMETRY
        str w9, [sp, frame.tx + 16]
        str wzr, [sp, frame.tx + 20]
        str wzr, [sp, frame.tx + 24]
        str w10, [sp, frame.tx + 28]
        str w11, [sp, frame.tx + 32]
        mov x2, 36

    .send:
        ldr w0, [x19, WlWindow.fd]
        add x1, sp, frame.tx
        mov w3, -1
        bl wl_send_raw
        b .done
    .ok:
        mov x0, 0
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// wl_present_xrgb32(x0=WlWindow*, x1=u32* xrgb_pixels) -> x0=0 ok / -err
wl_present_xrgb32:
    frame save x30, x19, x20, align 16
        cbz x0, .bad
        cbz x1, .bad
        mov x19, x0
        mov x20, x1
        bl wl_backbuf_ptr
        cbz x0, .bad
        mov x1, x20
        ldr x2, [x19, WlWindow.frame_bytes]
        bl mem.copy
        mov x0, x19
        bl wl_commit_backbuf
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// wl_present_argb32(x0=WlWindow*, x1=u32* argb_pixels) -> x0=0 ok / -err
wl_present_argb32:
    b wl_present_xrgb32

// wl_present_rgba32(x0=WlWindow*, x1=u32* rgba_pixels) -> x0=0 ok / -err
wl_present_rgba32:
    frame save x30, x19, x20, align 16
        cbz x0, .bad
        cbz x1, .bad
        mov x19, x0
        mov x20, x1
        bl wl_backbuf_ptr
        cbz x0, .bad
        mov x9, x0
        ldr x10, [x19, WlWindow.frame_bytes]
        lsr x10, x10, 2
        ldr w11, [x19, WlWindow.win_state]
        tst w11, wl.WIN_STATE_ALPHA
        b.ne .swiz_a
        movi w12, 0xff000000
    .swiz:
        ldr w11, [x20], 4
        rev w11, w11
        lsr w11, w11, 8
        orr w11, w11, w12
        str w11, [x9], 4
        subs x10, x10, 1
        b.ne .swiz
        b .do_commit
    .swiz_a:
        ldr w11, [x20], 4
        rev w11, w11
        ror w11, w11, 8
        str w11, [x9], 4
        subs x10, x10, 1
        b.ne .swiz_a
    .do_commit:
        mov x0, x19
        bl wl_commit_backbuf
        b .done
    .bad:
        mov x0, -sys.EINVAL
    .done:
    end
    ret

// wl_close(x0=WlWindow*) -> x0=0
wl_close:
    frame save x30, x19, align 16
        cbz x0, .done
        mov x19, x0
        ldr x0, [x19, WlWindow.shm_ptr]
        cbz x0, .no_unmap
        ldr x1, [x19, WlWindow.shm_size]
        bl linux.munmap
        str xzr, [x19, WlWindow.shm_ptr]
    .no_unmap:
        ldr w0, [x19, WlWindow.shm_fd]
        cmp w0, 0
        b.lt .no_sfd
        bl linux.close
        mov w9, -1
        str w9, [x19, WlWindow.shm_fd]
    .no_sfd:
        ldr w0, [x19, WlWindow.keymap_fd]
        cmp w0, 0
        b.lt .drain_rx_fds
        bl linux.close
        mov w9, -1
        str w9, [x19, WlWindow.keymap_fd]
    .drain_rx_fds:
        ldr w9, [x19, WlWindow.rx_fd_head]
        ldr w10, [x19, WlWindow.rx_fd_tail]
        cmp w9, w10
        b.eq .no_rxfds
        and w10, w9, WL_RX_FD_CAP - 1
        add x11, x19, WlWindow.rx_fds
        ldr w0, [x11, x10, lsl 2]
        add w9, w9, 1
        str w9, [x19, WlWindow.rx_fd_head]
        cmp w0, 0
        b.lt .drain_rx_fds
        bl linux.close
        b .drain_rx_fds
    .no_rxfds:
        ldr w0, [x19, WlWindow.fd]
        cmp w0, 0
        b.lt .done
        bl linux.close
        mov w9, -1
        str w9, [x19, WlWindow.fd]
    .done:
        mov x0, 0
    end
    ret
end
end
