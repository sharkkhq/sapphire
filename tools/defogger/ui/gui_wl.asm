// tools/defogger/ui/gui_wl.asm — Layer 2: Pure-Assembly CPU-Only Wayland Client (x86-64)
// Zero libwayland, zero libc, zero /dev/dri or GPU access.
// Implements:
//   - xdg-shell toplevel windowing + server-side decoration request
//   - wl_shm triple buffering (XRGB8888) with explicit wl_buffer.release tracking & zero-leak resize/close
//   - wl_surface.frame callbacks
//   - wl_surface.damage_buffer (v4+) / wl_surface.damage damage regions
//   - HiDPI scale (wl_output.scale, wl_surface.enter, wl_surface.preferred_buffer_scale, wl_surface.set_buffer_scale)
//   - wl_keyboard (minimal US evdev layout + Shift/Ctrl/Alt modifiers; closes keymap memfd cleanly)
//   - wl_pointer (enter, motion, button, axis scroll wheel)

if_arch x86_64
else
    assert 0
end

bits 64

import "std/abi/linux.asm" as sys
import "std/abi/wayland.asm" as wl
import "std/mem.hydro" as mem
import "std/os/linux.asm" as linux
import "std/os/xkb.hydro" as xkb

// Extra Wayland opcodes beyond std/abi/wayland.asm (verified against wayland.xml, viewporter.xml, fractional-scale-v1.xml)
GWL_SURF_REQ_SET_SCALE    = 8   // wl_surface.set_buffer_scale(i32) [since v3]
GWL_SURF_REQ_DAMAGE_BUF   = 9   // wl_surface.damage_buffer(x, y, w, h) [since v4]
GWL_SURF_EV_ENTER         = 0   // wl_surface.enter(output)
GWL_SURF_EV_PREF_SCALE    = 2   // wl_surface.preferred_buffer_scale(i32) [since v6]
GWL_OUTPUT_EV_SCALE       = 3   // wl_output.scale(i32) [since v2]
GWL_KBD_EV_MODIFIERS      = 4   // wl_keyboard.modifiers(serial, dep, lat, lock, grp)
GWL_PTR_EV_AXIS           = 4   // wl_pointer.axis(time, axis, value_fixed)
GWL_VP_REQ_DESTROY        = 0   // wp_viewporter.destroy()
GWL_VP_REQ_GET_VIEWPORT   = 1   // wp_viewporter.get_viewport(id, surface)
GWL_VPORT_REQ_DESTROY     = 0   // wp_viewport.destroy()
GWL_VPORT_REQ_SET_DEST    = 2   // wp_viewport.set_destination(w, h)
GWL_FSM_REQ_DESTROY       = 0   // wp_fractional_scale_manager_v1.destroy()
GWL_FSM_REQ_GET_FRAC      = 1   // wp_fractional_scale_manager_v1.get_fractional_scale(id, surface)
GWL_FS_REQ_DESTROY        = 0   // wp_fractional_scale_v1.destroy()
GWL_FS_EV_PREF_SCALE      = 0   // wp_fractional_scale_v1.preferred_scale(scale120)

GWL_NUM_BUFS     = 3            // triple buffering
GWL_MAX_OUTPUTS  = 4
GWL_RX_CAP       = 16384
GWL_EV_CAP       = 32           // power of 2 ring buffer

// Input event types
GEV_NONE         = 0
GEV_KEY          = 1            // code=evdev_keycode, val=1(press), aux=ascii|(mods<<8)
GEV_BTN          = 2            // code=btn_mask(1/2/4), val=1(down)/0(up), aux=x|(y<<16)
GEV_MOTION       = 3            // code=mouse_buttons, val=x, aux=y
GEV_SCROLL       = 4            // code=axis(0=vert,1=horiz), val=signed_delta, aux=x|(y<<16)

// Modifier bitmask (matches xkb depressed bits)
GMOD_SHIFT       = 1
GMOD_CTRL        = 4
GMOD_ALT         = 8

// Window flags
GWL_F_HAS_COMP   = 1 << 0
GWL_F_HAS_SHM    = 1 << 1
GWL_F_HAS_XDG    = 1 << 2
GWL_F_HAS_SEAT   = 1 << 3
GWL_F_SYNC_DONE  = 1 << 4
GWL_F_CONFIGURED = 1 << 5
GWL_F_HAS_KBD    = 1 << 6
GWL_F_HAS_PTR    = 1 << 7
GWL_F_HAS_DECOR  = 1 << 8
GWL_F_HAS_VP     = 1 << 9
GWL_F_HAS_FS     = 1 << 10
GWL_F_FRAC_ACT   = 1 << 11

struct GuiInputEvent
    ev_type: u32                // +0  GEV_*
    code:    u32                // +4
    val:     i32                // +8
    aux:     u32                // +12
end
assert GuiInputEvent.SIZE == 16

struct GuiDamageRect
    x: i32
    y: i32
    w: i32
    h: i32
end
assert GuiDamageRect.SIZE == 16

struct GuiWlWindow
    fd:              i32        // +0   Wayland AF_UNIX socket fd (-1 if closed)
    shm_fd:          i32        // +4   memfd_create fd (-1 if closed)
    shm_ptr:         u64        // +8   mmap base of 3x (phys_w * phys_h * 4)
    shm_size:        u64        // +16  total mapped bytes
    frame_bytes:     u64        // +24  single buffer size = phys_w * phys_h * 4

    logical_w:       u32        // +32
    logical_h:       u32        // +36
    phys_w:          u32        // +40
    phys_h:          u32        // +44
    scale:           u32        // +48  effective integer HiDPI scale (1..4)
    scale_override:  u32        // +52  nonzero if user forced --scale N
    pending_w:       u32        // +56  suggested logical_w from xdg_toplevel.configure
    pending_h:       u32        // +60  suggested logical_h
    resized:         u32        // +64  1 if logical_w/h or scale changed
    quit_req:        u32        // +68  1 if xdg_toplevel.close received

    flags:           u32        // +72  GWL_F_*
    rx_len:          u32        // +76  unread bytes in rx_buf
    next_id:         u32        // +80  monotonic Wayland object ID allocator
    comp_name:       u32        // +84
    comp_ver:        u32        // +88
    shm_name:        u32        // +92
    xdg_name:        u32        // +96
    xdg_ver:         u32        // +100
    seat_name:       u32        // +104
    seat_ver:        u32        // +108
    decor_name:      u32        // +112
    seat_id:         u32        // +116
    kbd_id:          u32        // +120
    ptr_id:          u32        // +124
    pool_id:         u32        // +128
    frame_cb_id:     u32        // +132 active wl_surface.frame callback ID (0 if none)
    frame_pending:   u32        // +136 1 while waiting for frame callback done
    btn_serial:      u32        // +140 latest pointer button serial
    mods:            u32        // +144 current keyboard modifier mask (GMOD_*)
    mouse_x:         i32        // +148 latest pointer logical X
    mouse_y:         i32        // +152 latest pointer logical Y
    mouse_buttons:   u32        // +156 bit 0=LMB, 1=RMB, 2=MMB
    output_count:    u32        // +160 bound wl_output count (0..4)
    shm_alloc_count: u32        // +164 diagnostic: number of live shm pools (0 or 1)

    buf_id:          u32[4]     // +168..183 Wayland wl_buffer IDs (3 used)
    buf_busy:        u32[4]     // +184..199 1=compositor owns buffer, 0=released/free
    out_id:          u32[4]     // +200..215 bound wl_output object IDs
    out_scale:       u32[4]     // +216..231 reported scale per wl_output

    ev_head:         u32        // +232 ring read index
    ev_tail:         u32        // +236 ring write index
    app_id_ptr:      u64        // +240 optional cstr app_id (default "defogger-gui")
    fd_q_head:       u32        // +248 SCM_RIGHTS FIFO read index (0..7)
    fd_q_tail:       u32        // +252 SCM_RIGHTS FIFO write index (0..7)
    fd_q:            i32[8]     // +256..287 SCM_RIGHTS fd FIFO queue
    has_xkb_custom:  u32        // +288 1 if compiled XKB keymap is active
    scale120:        u32        // +292 fractional scale in 120ths (120=1.0, 150=1.25, 180=1.5, 210=1.75, 240=2.0)
    vp_name:         u32        // +296 wp_viewporter global name
    fs_name:         u32        // +300 wp_fractional_scale_manager_v1 global name
    vp_mgr_id:       u32        // +304 bound wp_viewporter id
    vp_id:           u32        // +308 wp_viewport id for WL_ID_SURFACE
    fs_mgr_id:       u32        // +312 bound wp_fractional_scale_manager_v1 id
    fs_id:           u32        // +316 wp_fractional_scale_v1 id for WL_ID_SURFACE
    mods_locked:     u32        // +320 wl_keyboard.modifiers locked mask
    kbd_group:       u32        // +324 wl_keyboard.modifiers active layout group
    events:          u8[512]    // +328..839 GuiInputEvent[32]
    xkb_km:          xkb.XkbKeymap // +840..20815 compiled XKB keymap (19976B)
    rx_buf:          u8[GWL_RX_CAP] // +20816..37199
end
assert GuiWlWindow.SIZE == 37200
assert GuiWlWindow.events == 328
assert GuiWlWindow.xkb_km == 840
assert GuiWlWindow.rx_buf == 20816

// ---- Contracts ----
contract gui_wl_env_lookup
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rdi, r8, r9, flags
    stack_max 0
    stack_net 0
end

contract gui_wl_send_raw
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

contract gui_wl_push_event
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, r9, r10, flags
    stack_max 0
    stack_net 0
end

contract gui_wl_pop_event
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, r8, flags
    stack_max 0
    stack_net 0
end

contract gui_wl_evdev_to_ascii
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract gui_wl_parse_xkb
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 896
    stack_net 0
end

contract gui_wl_destroy_shm
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract gui_wl_create_shm
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 360
    stack_net 0
end

contract gui_wl_dispatch_one
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1200
    stack_net 0
end

contract gui_wl_poll
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1472
    stack_net 0
end

contract gui_wl_open
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2208
    stack_net 0
end

contract gui_wl_resize
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 416
    stack_net 0
end

contract gui_wl_acquire_backbuf
    inputs    rdi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract gui_wl_buf_ptr
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract gui_wl_commit
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 320
    stack_net 0
end

contract gui_wl_close
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 320
    stack_net 0
end

region rodata, align=8

gwl_s_comp:     byte "wl_compositor", 0
gwl_s_shm:      byte "wl_shm", 0
gwl_s_xdg:      byte "xdg_wm_base", 0
gwl_s_seat:     byte "wl_seat", 0
gwl_s_out:      byte "wl_output", 0
gwl_s_decor:    byte "zxdg_decoration_manager_v1", 0
gwl_s_vp:       byte "wp_viewporter", 0
gwl_s_fs:       byte "wp_fractional_scale_manager_v1", 0
gwl_s_memfd:    byte "defogger-gui-shm", 0
gwl_s_env_disp: byte "WAYLAND_DISPLAY=", 0
gwl_s_env_xdg:  byte "XDG_RUNTIME_DIR=", 0
gwl_s_def_disp: byte "wayland-0", 0
gwl_s_def_app:  byte "defogger-gui", 0

// Minimal US QWERTY evdev scancode (0..57) -> unshifted / shifted ASCII tables.
// Limitation: assumes US QWERTY layout (does not parse compositor xkb_keymap file).
gwl_us_normal:
    byte 0,   27,  '1', '2', '3', '4', '5', '6'     // 0..7   (1=ESC)
    byte '7', '8', '9', '0', '-', '=', 8,   9       // 8..15  (14=BS, 15=TAB)
    byte 'q', 'w', 'e', 'r', 't', 'y', 'u', 'i'     // 16..23
    byte 'o', 'p', '[', ']', 13,  0,   'a', 's'     // 24..31 (28=ENTER)
    byte 'd', 'f', 'g', 'h', 'j', 'k', 'l', ';'     // 32..39
    byte 39,  '`', 0,   92,  'z', 'x', 'c', 'v'     // 40..47 (39=', 92=\)
    byte 'b', 'n', 'm', ',', '.', '/', 0,   '*'     // 48..55
    byte 0,   ' '                                   // 56..57 (57=SPACE)

gwl_us_shift:
    byte 0,   27,  '!', '@', '#', '$', '%', '^'     // 0..7
    byte '&', '*', '(', ')', '_', '+', 8,   9       // 8..15
    byte 'Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I'     // 16..23
    byte 'O', 'P', '{', '}', 13,  0,   'A', 'S'     // 24..31
    byte 'D', 'F', 'G', 'H', 'J', 'K', 'L', ':'     // 32..39
    byte '"', '~', 0,   '|', 'Z', 'X', 'C', 'V'     // 40..47
    byte 'B', 'N', 'M', '<', '>', '?', 0,   '*'     // 48..55
    byte 0,   ' '                                   // 56..57
end

region text, align=16

// gui_wl_env_lookup(rdi=char** envp, rsi=key_with_eq_cstr) -> rax=val_cstr or 0
gui_wl_env_lookup:
    test rdi, rdi
    jz .nf
    test rsi, rsi
    jz .nf
.lp:
    mov r8, [rdi]
    test r8, r8
    jz .nf
    mov r9, rsi
    mov rdx, r8
.cmp:
    mov al, [r9]
    test al, al
    jz .hit
    mov cl, [rdx]
    cmp al, cl
    jne .nxt
    add r9, 1
    add rdx, 1
    jmp .cmp
.hit:
    mov rax, rdx
    ret
.nxt:
    add rdi, 8
    jmp .lp
.nf:
    xor eax, eax
    ret

// gui_wl_push_event(rdi=GuiWlWindow*, esi=ev_type, edx=code, ecx=val, r8d=aux)
gui_wl_push_event:
    mov eax, [rdi + GuiWlWindow.ev_tail]
    lea r9d, [eax + 1]
    and r9d, GWL_EV_CAP - 1
    cmp r9d, [rdi + GuiWlWindow.ev_head]
    je .full                    // drop newest if ring full
    mov r10d, eax
    shl r10d, 4                 // * 16
    mov [rdi + GuiWlWindow.events + r10 + GuiInputEvent.ev_type], esi
    mov [rdi + GuiWlWindow.events + r10 + GuiInputEvent.code], edx
    mov [rdi + GuiWlWindow.events + r10 + GuiInputEvent.val], ecx
    mov [rdi + GuiWlWindow.events + r10 + GuiInputEvent.aux], r8d
    mov [rdi + GuiWlWindow.ev_tail], r9d
.full:
    ret

// gui_wl_pop_event(rdi=GuiWlWindow*, rsi=GuiInputEvent* out) -> rax=1 if popped, 0 if empty
gui_wl_pop_event:
    mov eax, [rdi + GuiWlWindow.ev_head]
    cmp eax, [rdi + GuiWlWindow.ev_tail]
    je .empty
    mov ecx, eax
    shl ecx, 4
    mov r8, [rdi + GuiWlWindow.events + rcx + 0]
    mov rdx, [rdi + GuiWlWindow.events + rcx + 8]
    mov [rsi + 0], r8
    mov [rsi + 8], rdx
    add eax, 1
    and eax, GWL_EV_CAP - 1
    mov [rdi + GuiWlWindow.ev_head], eax
    mov eax, 1
    ret
.empty:
    xor eax, eax
    ret

// gui_wl_evdev_to_ascii(edi=evdev_code, esi=mods) -> rax=ascii byte or 0
gui_wl_evdev_to_ascii:
    cmp edi, 57
    ja .none
    lea rcx, [rel gwl_us_normal]
    test esi, GMOD_SHIFT
    jz .lookup
    lea rcx, [rel gwl_us_shift]
.lookup:
    movzx eax, byte [rcx + rdi]
    ret
.none:
    xor eax, eax
    ret

// gui_wl_parse_xkb(rdi=GuiWlWindow*, esi=size)
// Pops keymap fd from SCM_RIGHTS FIFO, mmaps it, compiles the full XKB keymap text
// (xkb_keycodes, xkb_types, xkb_symbols, modifier_map) via xkb.xkb_compile, then unmaps and closes fd.
gui_wl_parse_xkb:
    frame save rbx, r12, locals(map_ptr: u64, map_sz: u64), align 16
        mov rbx, rdi
        mov r12d, esi
        mov dword [rbx + GuiWlWindow.has_xkb_custom], 0

        // Pop 1 fd from SCM_RIGHTS FIFO queue
        mov eax, [rbx + GuiWlWindow.fd_q_head]
        cmp eax, [rbx + GuiWlWindow.fd_q_tail]
        je .done
        mov r8d, [rbx + GuiWlWindow.fd_q + rax * 4]
        mov dword [rbx + GuiWlWindow.fd_q + rax * 4], -1
        add eax, 1
        and eax, 7
        mov [rbx + GuiWlWindow.fd_q_head], eax

        test r8d, r8d
        js .done
        push r8                     // save fd for close at end
        test r12d, r12d
        jz .close_fd
        cmp r12d, 262144            // up to 256 KiB compiled XKB keymap
        ja .close_fd

        mov [rsp + frame.map_sz + 8], r12
        // mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0)
        xor edi, edi
        mov rsi, r12
        mov edx, sys.PROT_READ
        mov ecx, sys.MAP_PRIVATE
        xor r9d, r9d
        call linux.mmap
        cmp rax, -4095
        jae .close_fd
        mov [rsp + frame.map_ptr + 8], rax

        // Compile full XKB keymap text into win->xkb_km
        lea rdi, [rbx + GuiWlWindow.xkb_km]
        mov rsi, rax
        mov rdx, r12
        call xkb.compile
        mov [rbx + GuiWlWindow.has_xkb_custom], eax

        mov rdi, [rsp + frame.map_ptr + 8]
        mov rsi, [rsp + frame.map_sz + 8]
        call linux.munmap
    .close_fd:
        pop rdi
        test edi, edi
        js .done
        call linux.close
    .done:
    end
    ret

// gui_wl_send_raw(edi=sock_fd, rsi=buf, rdx=len, ecx=opt_fd_or_neg1) -> rax=0 ok / -err
gui_wl_send_raw:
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

// gui_wl_destroy_shm(rdi=GuiWlWindow*)
// Cleanly destroys all 3 wl_buffers, wl_shm_pool, unmaps SHM, and closes memfd. Zero leaks!
gui_wl_destroy_shm:
    frame save rbx, r12, locals(tx: u32[8]), align 16
        mov rbx, rdi
        cmp dword [rbx + GuiWlWindow.fd], 0
        jl .unmap_only

        // Destroy all 3 wl_buffers
        xor r12d, r12d
    .db_lp:
        cmp r12d, GWL_NUM_BUFS
        jae .destroy_pool
        mov eax, [rbx + GuiWlWindow.buf_id + r12 * 4]
        test eax, eax
        jz .db_nxt
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.WL_BUFFER_REQ_DESTROY
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 8
        mov ecx, -1
        call gui_wl_send_raw
        mov dword [rbx + GuiWlWindow.buf_id + r12 * 4], 0
        mov dword [rbx + GuiWlWindow.buf_busy + r12 * 4], 0
    .db_nxt:
        add r12d, 1
        jmp .db_lp

    .destroy_pool:
        mov eax, [rbx + GuiWlWindow.pool_id]
        test eax, eax
        jz .unmap_only
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.WL_SHM_POOL_REQ_DESTROY
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 8
        mov ecx, -1
        call gui_wl_send_raw
        mov dword [rbx + GuiWlWindow.pool_id], 0

    .unmap_only:
        mov rdi, [rbx + GuiWlWindow.shm_ptr]
        test rdi, rdi
        jz .close_fd
        mov rsi, [rbx + GuiWlWindow.shm_size]
        call linux.munmap
        mov qword [rbx + GuiWlWindow.shm_ptr], 0
        mov qword [rbx + GuiWlWindow.shm_size], 0
        mov qword [rbx + GuiWlWindow.frame_bytes], 0
    .close_fd:
        mov edi, [rbx + GuiWlWindow.shm_fd]
        cmp edi, 0
        jl .done
        call linux.close
        mov dword [rbx + GuiWlWindow.shm_fd], -1
        mov dword [rbx + GuiWlWindow.shm_alloc_count], 0
    .done:
    end
    ret

// gui_wl_create_shm(rdi=GuiWlWindow*) -> rax=0 ok / -err
// Allocates triple-buffered memfd SHM pool for (logical_w*scale) x (logical_h*scale) XRGB8888.
gui_wl_create_shm:
    frame save rbx, r12, r13, locals(tx: u32[16]), align 16
        mov rbx, rdi
        // Destroy any existing SHM pool first (no leaks)
        call gui_wl_destroy_shm

        // Compute physical dims from scale120: (logical * scale120 + 60) / 120
        mov r8d, [rbx + GuiWlWindow.scale120]
        mov r9d, 120
        mov eax, [rbx + GuiWlWindow.logical_w]
        imul eax, r8d
        add eax, 60
        xor edx, edx
        div r9d
        mov [rbx + GuiWlWindow.phys_w], eax
        mov r12d, eax
        mov eax, [rbx + GuiWlWindow.logical_h]
        imul eax, r8d
        add eax, 60
        xor edx, edx
        div r9d
        mov [rbx + GuiWlWindow.phys_h], eax
        mov ecx, eax

        // frame_bytes = phys_w * phys_h * 4
        imul r12, rcx
        shl r12, 2
        test r12, r12
        jz .bad
        mov [rbx + GuiWlWindow.frame_bytes], r12
        lea r13, [r12 + r12 * 2]    // 3 * frame_bytes
        mov [rbx + GuiWlWindow.shm_size], r13

        // memfd_create("defogger-gui-shm", MFD_CLOEXEC)
        lea rdi, [rel gwl_s_memfd]
        mov esi, sys.MFD_CLOEXEC
        call linux.memfd_create
        test rax, rax
        js .done
        mov [rbx + GuiWlWindow.shm_fd], eax

        // ftruncate(shm_fd, shm_size)
        mov edi, eax
        mov rsi, r13
        call linux.ftruncate
        test rax, rax
        js .fail

        // mmap(NULL, shm_size, PROT_READ|PROT_WRITE, MAP_SHARED, shm_fd, 0)
        xor edi, edi
        mov rsi, r13
        mov edx, sys.PROT_READ | sys.PROT_WRITE
        mov ecx, sys.MAP_SHARED
        mov r8d, [rbx + GuiWlWindow.shm_fd]
        xor r9d, r9d
        call linux.mmap
        cmp rax, -4095
        jae .fail
        mov [rbx + GuiWlWindow.shm_ptr], rax
        mov dword [rbx + GuiWlWindow.shm_alloc_count], 1

        // wl_shm.create_pool(new_id=pool_id, fd=shm_fd, size=shm_size)
        mov eax, [rbx + GuiWlWindow.next_id]
        mov [rbx + GuiWlWindow.pool_id], eax
        add dword [rbx + GuiWlWindow.next_id], 1

        mov dword [rsp + frame.tx + 0], wl.WL_ID_SHM
        mov dword [rsp + frame.tx + 4], (16 << 16) | wl.WL_SHM_REQ_CREATE_POOL
        mov [rsp + frame.tx + 8], eax
        mov [rsp + frame.tx + 12], r13d
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 16
        mov ecx, [rbx + GuiWlWindow.shm_fd]
        call gui_wl_send_raw
        test rax, rax
        js .fail

        // Create 3 wl_buffers in the pool
        xor r12d, r12d              // slot 0..2
    .mk_buf:
        cmp r12d, GWL_NUM_BUFS
        jae .set_scale
        mov eax, [rbx + GuiWlWindow.next_id]
        mov [rbx + GuiWlWindow.buf_id + r12 * 4], eax
        mov dword [rbx + GuiWlWindow.buf_busy + r12 * 4], 0
        add dword [rbx + GuiWlWindow.next_id], 1

        mov ecx, [rbx + GuiWlWindow.pool_id]
        mov [rsp + frame.tx + 0], ecx
        mov dword [rsp + frame.tx + 4], (32 << 16) | wl.WL_SHM_POOL_REQ_CREATE_BUF
        mov [rsp + frame.tx + 8], eax
        mov rax, [rbx + GuiWlWindow.frame_bytes]
        imul rax, r12
        mov [rsp + frame.tx + 12], eax          // offset
        mov eax, [rbx + GuiWlWindow.phys_w]
        mov [rsp + frame.tx + 16], eax          // width
        mov ecx, [rbx + GuiWlWindow.phys_h]
        mov [rsp + frame.tx + 20], ecx          // height
        shl eax, 2
        mov [rsp + frame.tx + 24], eax          // stride = phys_w * 4
        mov dword [rsp + frame.tx + 28], wl.WL_SHM_FORMAT_XRGB8888

        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 32
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail
        add r12d, 1
        jmp .mk_buf

    .set_scale:
        // If wp_viewport is active: use buffer_scale=1 + wp_viewport.set_destination(logical_w, logical_h)
        // so fractional scales (1.25/1.5/1.75) and integer scales both map 1:1 to physical pixels!
        mov eax, [rbx + GuiWlWindow.vp_id]
        test eax, eax
        jz .set_int_scale

        cmp dword [rbx + GuiWlWindow.comp_ver], 3
        jb .set_vp_dest
        mov dword [rsp + frame.tx + 0], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 4], (12 << 16) | GWL_SURF_REQ_SET_SCALE
        mov dword [rsp + frame.tx + 8], 1
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 12
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

    .set_vp_dest:
        mov eax, [rbx + GuiWlWindow.vp_id]
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (16 << 16) | GWL_VPORT_REQ_SET_DEST
        mov eax, [rbx + GuiWlWindow.logical_w]
        mov [rsp + frame.tx + 8], eax
        mov eax, [rbx + GuiWlWindow.logical_h]
        mov [rsp + frame.tx + 12], eax
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 16
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail
        jmp .ok

    .set_int_scale:
        // Fallback without wp_viewporter: wl_surface.set_buffer_scale(scale) if compositor v3+
        cmp dword [rbx + GuiWlWindow.comp_ver], 3
        jb .ok
        mov dword [rsp + frame.tx + 0], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 4], (12 << 16) | GWL_SURF_REQ_SET_SCALE
        mov eax, [rbx + GuiWlWindow.scale]
        mov [rsp + frame.tx + 8], eax
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 12
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail
    .ok:
        xor eax, eax
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
        jmp .done
    .fail:
        push rax
        mov rdi, rbx
        call gui_wl_destroy_shm
        pop rax
    .done:
    end
    ret

// gui_wl_dispatch_one(rdi=GuiWlWindow*, rsi=u8* msg, edx=msg_size) -> rax=0 ok / -err
gui_wl_dispatch_one:
    frame save rbx, r12, r13, locals(tx: u32[16]), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13d, edx
        mov r8d, [r12 + 0]          // obj_id
        mov r9d, [r12 + 4]
        and r9d, 0xffff             // opcode

        // 0. wl_display.error
        cmp r8d, wl.WL_ID_DISPLAY
        jne .chk_reg
        test r9d, r9d
        jnz .ok
        cmp r13d, 20
        jb .disp_err
        mov eax, [r12 + 16]
        test eax, eax
        jz .disp_err
        sub eax, 1
        lea ecx, [r13d - 20]
        cmp eax, ecx
        jbe .disp_wr
        mov eax, ecx
    .disp_wr:
        mov edi, 2
        lea rsi, [r12 + 20]
        mov edx, eax
        call linux.write_all
    .disp_err:
        mov rax, -sys.EPIPE
        jmp .done

    .chk_reg:
        // 1. wl_registry.global(name, interface_str, version)
        cmp r8d, wl.WL_ID_REGISTRY
        jne .chk_sync_cb
        test r9d, r9d
        jnz .ok
        cmp r13d, 20
        jb .ok
        mov r10d, [r12 + 8]         // name
        mov r11d, [r12 + 12]        // str_len
        test r11d, r11d
        jz .ok
        lea eax, [r11d + 3]
        and eax, -4
        add eax, 16
        lea ecx, [eax + 4]
        cmp ecx, r13d
        ja .ok
        mov ecx, [r12 + rax]        // version
        lea rdi, [r12 + 16]

        // wl_compositor (14 bytes) / wp_viewporter (14 bytes)
        cmp r11d, 14
        jne .chk_shm
        lea rsi, [rel gwl_s_comp]
        mov edx, 14
        push r10
        push rcx
        call mem.eq
        pop rcx
        pop r10
        test rax, rax
        jz .chk_vp14
        mov [rbx + GuiWlWindow.comp_name], r10d
        cmp ecx, 6
        jbe .cv_ok
        mov ecx, 6
    .cv_ok:
        mov [rbx + GuiWlWindow.comp_ver], ecx
        or dword [rbx + GuiWlWindow.flags], GWL_F_HAS_COMP
        jmp .ok
    .chk_vp14:
        lea rdi, [r12 + 16]
        lea rsi, [rel gwl_s_vp]
        mov edx, 14
        push r10
        call mem.eq
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + GuiWlWindow.vp_name], r10d
        or dword [rbx + GuiWlWindow.flags], GWL_F_HAS_VP
        jmp .ok

    .chk_shm:
        cmp r11d, 7
        jne .chk_xdg
        lea rsi, [rel gwl_s_shm]
        mov edx, 7
        push r10
        call mem.eq
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + GuiWlWindow.shm_name], r10d
        or dword [rbx + GuiWlWindow.flags], GWL_F_HAS_SHM
        jmp .ok

    .chk_xdg:
        cmp r11d, 12
        jne .chk_seat
        lea rsi, [rel gwl_s_xdg]
        mov edx, 12
        push r10
        push rcx
        call mem.eq
        pop rcx
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + GuiWlWindow.xdg_name], r10d
        cmp ecx, 2
        jbe .xv_ok
        mov ecx, 2
    .xv_ok:
        mov [rbx + GuiWlWindow.xdg_ver], ecx
        or dword [rbx + GuiWlWindow.flags], GWL_F_HAS_XDG
        jmp .ok

    .chk_seat:
        cmp r11d, 8
        jne .chk_out
        lea rsi, [rel gwl_s_seat]
        mov edx, 8
        push r10
        push rcx
        call mem.eq
        pop rcx
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + GuiWlWindow.seat_name], r10d
        cmp ecx, 5
        jbe .sv_ok
        mov ecx, 5
    .sv_ok:
        mov [rbx + GuiWlWindow.seat_ver], ecx
        or dword [rbx + GuiWlWindow.flags], GWL_F_HAS_SEAT
        jmp .ok

    .chk_out:
        // wl_output (10 bytes) -> record global name (bind after static IDs 4..9 so IDs are strictly sequential!)
        cmp r11d, 10
        jne .chk_decor
        lea rsi, [rel gwl_s_out]
        mov edx, 10
        push r10
        push rcx
        call mem.eq
        pop rcx
        pop r10
        test rax, rax
        jz .ok
        mov eax, [rbx + GuiWlWindow.output_count]
        cmp eax, GWL_MAX_OUTPUTS
        jae .ok
        // Temporarily store global name in out_id[eax] and scale=1 until gui_wl_open binds it
        mov [rbx + GuiWlWindow.out_id + rax * 4], r10d
        mov dword [rbx + GuiWlWindow.out_scale + rax * 4], 1
        add dword [rbx + GuiWlWindow.output_count], 1
        jmp .ok

    .chk_decor:
        cmp r11d, 27
        jne .chk_fs
        lea rsi, [rel gwl_s_decor]
        mov edx, 27
        push r10
        call mem.eq
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + GuiWlWindow.decor_name], r10d
        or dword [rbx + GuiWlWindow.flags], GWL_F_HAS_DECOR
        jmp .ok

    .chk_fs:
        // wp_fractional_scale_manager_v1 (31 bytes incl NUL)
        cmp r11d, 31
        jne .ok
        lea rsi, [rel gwl_s_fs]
        mov edx, 31
        push r10
        call mem.eq
        pop r10
        test rax, rax
        jz .ok
        mov [rbx + GuiWlWindow.fs_name], r10d
        or dword [rbx + GuiWlWindow.flags], GWL_F_HAS_FS
        jmp .ok

    .chk_sync_cb:
        // 2. wl_callback.done (initial sync OR frame callback)
        cmp r8d, wl.WL_ID_SYNC_CB
        jne .chk_frame_cb
        or dword [rbx + GuiWlWindow.flags], GWL_F_SYNC_DONE
        jmp .ok

    .chk_frame_cb:
        mov eax, [rbx + GuiWlWindow.frame_cb_id]
        test eax, eax
        jz .chk_surface
        cmp r8d, eax
        jne .chk_surface
        mov dword [rbx + GuiWlWindow.frame_pending], 0
        mov dword [rbx + GuiWlWindow.frame_cb_id], 0
        jmp .ok

    .chk_surface:
        // 2b. wp_fractional_scale_v1.preferred_scale(scale120) [op 0]
        mov eax, [rbx + GuiWlWindow.fs_id]
        test eax, eax
        jz .chk_surf_ev
        cmp r8d, eax
        jne .chk_surf_ev
        test r9d, r9d
        jnz .ok
        cmp r13d, 12
        jb .ok
        cmp dword [rbx + GuiWlWindow.scale_override], 0
        jne .ok
        mov eax, [r12 + 8]          // scale120 (120=1.0, 150=1.25, 180=1.5, 210=1.75, 240=2.0)
        cmp eax, 60
        jb .ok
        cmp eax, 480
        jbe .fs_rng
        mov eax, 480
    .fs_rng:
        or dword [rbx + GuiWlWindow.flags], GWL_F_FRAC_ACT
        cmp eax, [rbx + GuiWlWindow.scale120]
        je .ok
        mov [rbx + GuiWlWindow.scale120], eax
        lea eax, [eax + 60]
        xor edx, edx
        mov ecx, 120
        div ecx
        mov [rbx + GuiWlWindow.scale], eax
        mov dword [rbx + GuiWlWindow.resized], 1
        jmp .ok

    .chk_surf_ev:
        // 3. wl_surface events: enter(output) [op 0], preferred_buffer_scale(factor) [op 2]
        cmp r8d, wl.WL_ID_SURFACE
        jne .chk_xdg_wm
        cmp dword [rbx + GuiWlWindow.scale_override], 0
        jne .ok
        test dword [rbx + GuiWlWindow.flags], GWL_F_FRAC_ACT
        jnz .ok                     // wp_fractional_scale_v1 takes precedence
        cmp r9d, GWL_SURF_EV_PREF_SCALE
        jne .chk_surf_enter
        cmp r13d, 12
        jb .ok
        mov eax, [r12 + 8]
        jmp .apply_scale
    .chk_surf_enter:
        test r9d, r9d
        jnz .ok
        cmp r13d, 12
        jb .ok
        mov eax, [r12 + 8]          // output obj_id
        xor ecx, ecx
    .se_lp:
        cmp ecx, [rbx + GuiWlWindow.output_count]
        jae .ok
        cmp [rbx + GuiWlWindow.out_id + rcx * 4], eax
        je .se_hit
        add ecx, 1
        jmp .se_lp
    .se_hit:
        mov eax, [rbx + GuiWlWindow.out_scale + rcx * 4]
    .apply_scale:
        cmp eax, 1
        jl .ok
        cmp eax, 4
        jle .sc_rng
        mov eax, 4
    .sc_rng:
        imul ecx, eax, 120
        cmp ecx, [rbx + GuiWlWindow.scale120]
        je .ok
        mov [rbx + GuiWlWindow.scale], eax
        mov [rbx + GuiWlWindow.scale120], ecx
        mov dword [rbx + GuiWlWindow.resized], 1
        jmp .ok

    .chk_xdg_wm:
        // 4. xdg_wm_base.ping(serial) -> pong
        cmp r8d, wl.WL_ID_XDG_WM
        jne .chk_xdg_surf
        test r9d, r9d
        jnz .ok
        cmp r13d, 12
        jb .ok
        mov eax, [r12 + 8]
        mov dword [rsp + frame.tx + 0], wl.WL_ID_XDG_WM
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.XDG_WM_BASE_REQ_PONG
        mov [rsp + frame.tx + 8], eax
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 12
        mov ecx, -1
        call gui_wl_send_raw
        jmp .done

    .chk_xdg_surf:
        // 5. xdg_surface.configure(serial) -> ack_configure
        cmp r8d, wl.WL_ID_XDG_SURF
        jne .chk_toplevel
        test r9d, r9d
        jnz .ok
        cmp r13d, 12
        jb .ok
        mov eax, [r12 + 8]
        mov dword [rsp + frame.tx + 0], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.XDG_SURFACE_REQ_ACK_CONFIGURE
        mov [rsp + frame.tx + 8], eax
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 12
        mov ecx, -1
        call gui_wl_send_raw
        or dword [rbx + GuiWlWindow.flags], GWL_F_CONFIGURED
        jmp .done

    .chk_toplevel:
        // 6. xdg_toplevel.configure(w, h, states) / close
        cmp r8d, wl.WL_ID_TOPLEVEL
        jne .chk_seat_ev
        cmp r9d, wl.XDG_TOPLEVEL_EV_CLOSE
        jne .chk_tl_cfg
        mov dword [rbx + GuiWlWindow.quit_req], 1
        jmp .ok
    .chk_tl_cfg:
        test r9d, r9d
        jnz .ok
        cmp r13d, 16
        jb .ok
        mov eax, [r12 + 8]          // width
        mov ecx, [r12 + 12]         // height
        test eax, eax
        jz .ok
        test ecx, ecx
        jz .ok
        mov [rbx + GuiWlWindow.pending_w], eax
        mov [rbx + GuiWlWindow.pending_h], ecx
        cmp eax, [rbx + GuiWlWindow.logical_w]
        jne .mark_resz
        cmp ecx, [rbx + GuiWlWindow.logical_h]
        je .ok
    .mark_resz:
        mov dword [rbx + GuiWlWindow.resized], 1
        jmp .ok

    .chk_seat_ev:
        // 7. wl_seat.capabilities
        mov eax, [rbx + GuiWlWindow.seat_id]
        test eax, eax
        jz .chk_kbd
        cmp r8d, eax
        jne .chk_kbd
        test r9d, r9d
        jnz .ok
        cmp r13d, 12
        jb .ok
        mov r10d, [r12 + 8]
        test r10d, wl.WL_SEAT_CAP_KEYBOARD
        jnz .seat_has_kbd
        // Keyboard capability removed (e.g. virtual keyboard disconnected): release old wl_keyboard cleanly!
        test dword [rbx + GuiWlWindow.flags], GWL_F_HAS_KBD
        jz .seat_ptr
        and dword [rbx + GuiWlWindow.flags], ~GWL_F_HAS_KBD
        mov eax, [rbx + GuiWlWindow.kbd_id]
        mov dword [rbx + GuiWlWindow.kbd_id], 0
        test eax, eax
        jz .seat_ptr
        cmp dword [rbx + GuiWlWindow.seat_ver], 3
        jb .seat_ptr
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (8 << 16) | 0   // wl_keyboard.release (opcode 0)
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 8
        mov ecx, -1
        push r10
        call gui_wl_send_raw
        pop r10
        jmp .seat_ptr
    .seat_has_kbd:
        test dword [rbx + GuiWlWindow.flags], GWL_F_HAS_KBD
        jnz .seat_ptr
        or dword [rbx + GuiWlWindow.flags], GWL_F_HAS_KBD
        mov eax, [rbx + GuiWlWindow.next_id]
        mov [rbx + GuiWlWindow.kbd_id], eax
        add dword [rbx + GuiWlWindow.next_id], 1
        mov ecx, [rbx + GuiWlWindow.seat_id]
        mov [rsp + frame.tx + 0], ecx
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.WL_SEAT_REQ_GET_KEYBOARD
        mov [rsp + frame.tx + 8], eax
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 12
        mov ecx, -1
        push r10
        call gui_wl_send_raw
        pop r10
    .seat_ptr:
        test r10d, wl.WL_SEAT_CAP_POINTER
        jz .ok
        test dword [rbx + GuiWlWindow.flags], GWL_F_HAS_PTR
        jnz .ok
        or dword [rbx + GuiWlWindow.flags], GWL_F_HAS_PTR
        mov eax, [rbx + GuiWlWindow.next_id]
        mov [rbx + GuiWlWindow.ptr_id], eax
        add dword [rbx + GuiWlWindow.next_id], 1
        mov ecx, [rbx + GuiWlWindow.seat_id]
        mov [rsp + frame.tx + 0], ecx
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.WL_SEAT_REQ_GET_POINTER
        mov [rsp + frame.tx + 8], eax
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 12
        mov ecx, -1
        call gui_wl_send_raw
        jmp .done

    .chk_kbd:
        // 8. wl_keyboard: keymap(0), key(3), and modifiers(4)
        mov eax, [rbx + GuiWlWindow.kbd_id]
        test eax, eax
        jz .chk_ptr
        cmp r8d, eax
        jne .chk_ptr
        test r9d, r9d               // WL_KEYBOARD_EV_KEYMAP = 0
        jnz .chk_kbd_mods
        cmp r13d, 16
        jb .ok
        mov rdi, rbx
        mov esi, [r12 + 12]         // keymap size
        call gui_wl_parse_xkb
        jmp .ok
    .chk_kbd_mods:
        cmp r9d, GWL_KBD_EV_MODIFIERS
        jne .chk_kbd_key
        cmp r13d, 28
        jb .ok
        mov eax, [r12 + 12]         // mods_depressed
        or eax, [r12 + 16]          // mods_latched
        mov [rbx + GuiWlWindow.mods], eax
        mov eax, [r12 + 20]         // mods_locked
        mov [rbx + GuiWlWindow.mods_locked], eax
        mov eax, [r12 + 24]         // group
        mov [rbx + GuiWlWindow.kbd_group], eax
        jmp .ok
    .chk_kbd_key:
        cmp r9d, wl.WL_KEYBOARD_EV_KEY
        jne .ok
        cmp r13d, 24
        jb .ok
        mov edx, [r12 + 16]         // evdev keycode
        mov ecx, [r12 + 20]         // state (1=press, 0=release)
        cmp ecx, 1
        jne .ok                     // only queue presses
        // Resolve via compiled XKB keymap first (full multi-layout + modifiers + wtype)
        cmp dword [rbx + GuiWlWindow.has_xkb_custom], 0
        je .kbd_us
        lea rdi, [rbx + GuiWlWindow.xkb_km]
        mov esi, edx
        mov r8d, [rbx + GuiWlWindow.mods]
        or r8d, [rbx + GuiWlWindow.mods_locked]
        mov ecx, [rbx + GuiWlWindow.kbd_group]
        push rdx
        mov edx, r8d
        call xkb.lookup_group
        pop rdx
        test eax, eax
        jz .kbd_us
        push rdx
        push rax                    // save raw X11 keysym across call
        mov edi, eax
        call xkb.keysym_to_unicode
        pop r9                      // restore raw X11 keysym into r9d
        pop rdx
        test eax, eax
        jnz .kbd_xkb_ch
        // Special / navigation / control keysym -> (edx=evdev, eax=ascii)
        cmp r9d, xkb.XKB_KEY_Return
        je .kbd_sp_ret
        cmp r9d, 0xFF8D             // KP_Enter
        je .kbd_sp_ret
        cmp r9d, xkb.XKB_KEY_Escape
        je .kbd_sp_esc
        cmp r9d, xkb.XKB_KEY_Tab
        je .kbd_sp_tab
        cmp r9d, xkb.XKB_KEY_ISO_Left_Tab
        je .kbd_sp_tab
        cmp r9d, xkb.XKB_KEY_BackSpace
        je .kbd_sp_bs
        push rdx
        mov edi, r9d
        call xkb.sym_to_evdev
        pop rdx
        test eax, eax
        jz .kbd_us
        mov edx, eax
        xor eax, eax
        jmp .kbd_emit
    .kbd_sp_ret:
        mov edx, 28
        mov eax, 13
        jmp .kbd_emit
    .kbd_sp_esc:
        mov edx, 1
        mov eax, 27
        jmp .kbd_emit
    .kbd_sp_tab:
        mov edx, 15
        mov eax, 9
        jmp .kbd_emit
    .kbd_sp_bs:
        mov edx, 14
        mov eax, 8
        jmp .kbd_emit
    .kbd_xkb_ch:
        // Character codepoint from XKB: clear evdev so handle_event uses mapped char
        xor edx, edx
        cmp eax, 0xFF
        jbe .kbd_emit
        xor eax, eax
        jmp .kbd_emit
    .kbd_us:
        mov edi, edx
        mov esi, [rbx + GuiWlWindow.mods]
        push rdx
        call gui_wl_evdev_to_ascii
        pop rdx
    .kbd_emit:
        mov r8d, [rbx + GuiWlWindow.mods]
        shl r8d, 8
        or r8d, eax                 // aux = ascii | (mods << 8)
        mov rdi, rbx
        mov esi, GEV_KEY
        mov ecx, 1
        call gui_wl_push_event
        jmp .ok

    .chk_ptr:
        // 9. wl_pointer: enter(0), motion(2), button(3), axis(4)
        mov eax, [rbx + GuiWlWindow.ptr_id]
        test eax, eax
        jz .chk_out_ev
        cmp r8d, eax
        jne .chk_out_ev
        test r9d, r9d
        jnz .chk_ptr_mot
        cmp r13d, 24
        jb .ok
        mov eax, [r12 + 16]
        sar eax, 8
        mov ecx, [r12 + 20]
        sar ecx, 8
        mov [rbx + GuiWlWindow.mouse_x], eax
        mov [rbx + GuiWlWindow.mouse_y], ecx
        jmp .ok
    .chk_ptr_mot:
        cmp r9d, wl.WL_POINTER_EV_MOTION
        jne .chk_ptr_btn
        cmp r13d, 20
        jb .ok
        mov eax, [r12 + 12]
        sar eax, 8
        mov ecx, [r12 + 16]
        sar ecx, 8
        mov [rbx + GuiWlWindow.mouse_x], eax
        mov [rbx + GuiWlWindow.mouse_y], ecx
        mov edx, [rbx + GuiWlWindow.mouse_buttons]
        test edx, edx
        jz .ok                      // only emit motion events while dragging
        mov rdi, rbx
        mov esi, GEV_MOTION
        mov r8d, ecx                // y
        mov ecx, eax                // x
        call gui_wl_push_event
        jmp .ok
    .chk_ptr_btn:
        cmp r9d, wl.WL_POINTER_EV_BUTTON
        jne .chk_ptr_axis
        cmp r13d, 24
        jb .ok
        mov eax, [r12 + 8]
        mov [rbx + GuiWlWindow.btn_serial], eax
        mov eax, [r12 + 16]         // BTN_*
        mov ecx, [r12 + 20]         // state
        mov edx, 1
        cmp eax, wl.LINUX_BTN_LEFT
        je .btn_upd
        mov edx, 2
        cmp eax, wl.LINUX_BTN_RIGHT
        je .btn_upd
        mov edx, 4
        cmp eax, wl.LINUX_BTN_MIDDLE
        jne .ok
    .btn_upd:
        test ecx, ecx
        jz .btn_up
        or [rbx + GuiWlWindow.mouse_buttons], edx
        jmp .btn_emit
    .btn_up:
        mov eax, edx
        not eax
        and [rbx + GuiWlWindow.mouse_buttons], eax
    .btn_emit:
        mov r8d, [rbx + GuiWlWindow.mouse_y]
        shl r8d, 16
        mov eax, [rbx + GuiWlWindow.mouse_x]
        and eax, 0xffff
        or r8d, eax
        mov rdi, rbx
        mov esi, GEV_BTN
        call gui_wl_push_event
        jmp .ok
    .chk_ptr_axis:
        cmp r9d, GWL_PTR_EV_AXIS
        jne .ok
        cmp r13d, 20
        jb .ok
        mov edx, [r12 + 12]         // axis (0=vertical, 1=horizontal)
        mov ecx, [r12 + 16]         // wl_fixed_t delta
        sar ecx, 8
        test ecx, ecx
        jnz .ax_nz
        mov eax, [r12 + 16]
        test eax, eax
        jz .ok
        mov ecx, 1
        jns .ax_nz
        mov ecx, -1
    .ax_nz:
        mov r8d, [rbx + GuiWlWindow.mouse_y]
        shl r8d, 16
        mov eax, [rbx + GuiWlWindow.mouse_x]
        and eax, 0xffff
        or r8d, eax
        mov rdi, rbx
        mov esi, GEV_SCROLL
        call gui_wl_push_event
        jmp .ok

    .chk_out_ev:
        // 10. wl_output.scale(factor) [opcode 3]
        cmp r9d, GWL_OUTPUT_EV_SCALE
        jne .chk_buf_rel
        cmp r13d, 12
        jb .chk_buf_rel
        xor ecx, ecx
    .out_lp:
        cmp ecx, [rbx + GuiWlWindow.output_count]
        jae .chk_buf_rel
        cmp [rbx + GuiWlWindow.out_id + rcx * 4], r8d
        je .out_hit
        add ecx, 1
        jmp .out_lp
    .out_hit:
        mov eax, [r12 + 8]
        cmp eax, 1
        jl .ok
        cmp eax, 4
        jle .os_ok
        mov eax, 4
    .os_ok:
        mov [rbx + GuiWlWindow.out_scale + rcx * 4], eax
        cmp dword [rbx + GuiWlWindow.scale_override], 0
        jne .ok
        test dword [rbx + GuiWlWindow.flags], GWL_F_FRAC_ACT
        jnz .ok
        imul ecx, eax, 120
        cmp ecx, [rbx + GuiWlWindow.scale120]
        je .ok
        mov [rbx + GuiWlWindow.scale], eax
        mov [rbx + GuiWlWindow.scale120], ecx
        mov dword [rbx + GuiWlWindow.resized], 1
        jmp .ok

    .chk_buf_rel:
        // 11. wl_buffer.release() [opcode 0]
        test r9d, r9d
        jnz .ok
        xor ecx, ecx
    .rel_lp:
        cmp ecx, GWL_NUM_BUFS
        jae .ok
        cmp [rbx + GuiWlWindow.buf_id + rcx * 4], r8d
        je .rel_hit
        add ecx, 1
        jmp .rel_lp
    .rel_hit:
        mov dword [rbx + GuiWlWindow.buf_busy + rcx * 4], 0
    .ok:
        xor eax, eax
    .done:
    end
    ret

// gui_wl_poll(rdi=GuiWlWindow*, esi=timeout_ms) -> rax=0 ok / -err
// Polls Wayland socket, drains wire bytes, closes any received SCM_RIGHTS fds (e.g. keymap!), dispatches.
gui_wl_poll:
    frame save rbx, r12, r13, r14, locals(pfd: sys.PollFd, iov: sys.Iovec, msg: sys.Msghdr, cbuf: u8[128]), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov r12d, esi
        cmp dword [rbx + GuiWlWindow.fd], 0
        jl .bad

    .poll_lp:
        mov eax, [rbx + GuiWlWindow.fd]
        mov [rsp + frame.pfd + sys.PollFd.fd], eax
        mov word [rsp + frame.pfd + sys.PollFd.events], sys.POLLIN
        mov word [rsp + frame.pfd + sys.PollFd.revents], 0
        lea rdi, [rsp + frame.pfd]
        mov esi, 1
        mov edx, r12d
        call linux.poll
        cmp rax, -sys.EINTR
        je .poll_lp
        test rax, rax
        js .done
        jz .ok
        xor r12d, r12d              // subsequent drains non-blocking

        movzx eax, word [rsp + frame.pfd + sys.PollFd.revents]
        test eax, sys.POLLERR | sys.POLLHUP
        jnz .hup
        test eax, sys.POLLIN
        jz .ok

        mov ecx, [rbx + GuiWlWindow.rx_len]
        mov edx, GWL_RX_CAP
        sub edx, ecx
        jz .parse
        lea rax, [rbx + GuiWlWindow.rx_buf]
        add rax, rcx
        mov [rsp + frame.iov + sys.Iovec.iov_base], rax
        mov [rsp + frame.iov + sys.Iovec.iov_len], rdx
        mov qword [rsp + frame.msg + sys.Msghdr.msg_name], 0
        mov dword [rsp + frame.msg + sys.Msghdr.msg_namelen], 0
        lea rax, [rsp + frame.iov]
        mov [rsp + frame.msg + sys.Msghdr.msg_iov], rax
        mov qword [rsp + frame.msg + sys.Msghdr.msg_iovlen], 1
        lea rax, [rsp + frame.cbuf]
        mov [rsp + frame.msg + sys.Msghdr.msg_control], rax
        mov qword [rsp + frame.msg + sys.Msghdr.msg_controllen], 128
        mov dword [rsp + frame.msg + sys.Msghdr.msg_flags], 0

        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.msg]
        mov edx, sys.MSG_DONTWAIT | 0x40000000  // MSG_CMSG_CLOEXEC
        call linux.recvmsg
        cmp rax, -sys.EAGAIN
        je .ok
        cmp rax, -sys.EINTR
        je .poll_lp
        test rax, rax
        js .done
        jz .hup
        add [rbx + GuiWlWindow.rx_len], eax

        // Close any received SCM_RIGHTS fds (such as wl_keyboard.keymap memfd) to prevent fd leaks
        mov r13, [rsp + frame.msg + sys.Msghdr.msg_controllen]
        lea r14, [rsp + frame.cbuf]
        xor ecx, ecx
    .cmsg_lp:
        lea rax, [rcx + 16]
        cmp rax, r13
        ja .parse
        mov r8, [r14 + rcx + 0]     // cmsg_len
        cmp r8, 16
        jb .parse
        mov eax, [r14 + rcx + 8]    // cmsg_level
        cmp eax, sys.SOL_SOCKET
        jne .cmsg_nxt
        mov eax, [r14 + rcx + 12]   // cmsg_type
        cmp eax, sys.SCM_RIGHTS
        jne .cmsg_nxt
        mov r9d, 16
    .fd_lp:
        lea rax, [r9 + 4]
        cmp rax, r8
        ja .cmsg_nxt
        lea rax, [rcx + r9]
        mov edi, [r14 + rax]
        // Push onto 8-slot FIFO fd_q (if full, close immediately so never leaked)
        mov eax, [rbx + GuiWlWindow.fd_q_tail]
        lea edx, [eax + 1]
        and edx, 7
        cmp edx, [rbx + GuiWlWindow.fd_q_head]
        je .fd_full
        mov [rbx + GuiWlWindow.fd_q + rax * 4], edi
        mov [rbx + GuiWlWindow.fd_q_tail], edx
        jmp .fd_nxt
    .fd_full:
        push rcx
        push r8
        push r9
        call linux.close
        pop r9
        pop r8
        pop rcx
    .fd_nxt:
        add r9, 4
        jmp .fd_lp
    .cmsg_nxt:
        add r8, 7
        and r8, -8
        add rcx, r8
        jmp .cmsg_lp

    .parse:
        xor r13d, r13d              // offset in rx_buf
        mov r14d, [rbx + GuiWlWindow.rx_len]
    .msg_lp:
        lea eax, [r13d + 8]
        cmp eax, r14d
        ja .compact
        lea rsi, [rbx + GuiWlWindow.rx_buf + r13]
        mov edx, [rsi + 4]
        shr edx, 16                 // msg_size
        cmp edx, 8
        jb .bad
        lea eax, [r13d + edx]
        cmp eax, r14d
        ja .compact
        mov rdi, rbx
        push rdx
        call gui_wl_dispatch_one
        pop rdx
        test rax, rax
        js .done
        add r13d, edx
        jmp .msg_lp

    .compact:
        test r13d, r13d
        jz .poll_lp
        sub r14d, r13d
        mov [rbx + GuiWlWindow.rx_len], r14d
        test r14d, r14d
        jz .poll_lp
        lea rdi, [rbx + GuiWlWindow.rx_buf]
        lea rsi, [rbx + GuiWlWindow.rx_buf + r13]
        mov ecx, r14d
        rep movsb
        jmp .poll_lp

    .hup:
        mov dword [rbx + GuiWlWindow.quit_req], 1
        xor eax, eax
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
        jmp .done
    .ok:
        xor eax, eax
    .done:
    end
    ret

// gui_wl_open(rdi=GuiWlWindow*, rsi=char** envp, edx=width, ecx=height, r8=title_cstr, r9d=scale_override) -> rax=0 ok / -err
gui_wl_open:
    frame save rbx, r12, r13, r14, r15, locals(sa: sys.SockAddrUn, tx: u8[256], title: u64), align 16
        mov rbx, rdi
        mov r12, rsi                // envp
        mov r13d, edx               // width
        mov r14d, ecx               // height
        mov [rsp + frame.title], r8
        mov r15d, r9d               // scale_override

        // Save app_id_ptr if caller set it before open
        mov r8, [rbx + GuiWlWindow.app_id_ptr]
        // Zero entire GuiWlWindow
        mov rdi, rbx
        xor eax, eax
        mov ecx, GuiWlWindow.SIZE >> 3
        rep stosq
        mov [rbx + GuiWlWindow.app_id_ptr], r8
        mov dword [rbx + GuiWlWindow.fd], -1
        mov dword [rbx + GuiWlWindow.shm_fd], -1
        mov dword [rbx + GuiWlWindow.fd_q_head], 0
        mov dword [rbx + GuiWlWindow.fd_q_tail], 0
        mov [rbx + GuiWlWindow.logical_w], r13d
        mov [rbx + GuiWlWindow.logical_h], r14d
        mov [rbx + GuiWlWindow.pending_w], r13d
        mov [rbx + GuiWlWindow.pending_h], r14d
        mov dword [rbx + GuiWlWindow.scale], 1
        mov dword [rbx + GuiWlWindow.scale120], 120
        test r15d, r15d
        jz .no_sc_ov
        cmp r15d, 60
        jae .sc_ov_frac
        cmp r15d, 4
        jbe .sc_ov_ok
        mov r15d, 4
    .sc_ov_ok:
        mov [rbx + GuiWlWindow.scale], r15d
        imul eax, r15d, 120
        mov [rbx + GuiWlWindow.scale120], eax
        mov [rbx + GuiWlWindow.scale_override], r15d
        jmp .no_sc_ov
    .sc_ov_frac:
        cmp r15d, 120
        jae .sc_ov_fhi
        mov r15d, 120
    .sc_ov_fhi:
        cmp r15d, 480
        jbe .sc_ov_fok
        mov r15d, 480
    .sc_ov_fok:
        mov [rbx + GuiWlWindow.scale120], r15d
        mov [rbx + GuiWlWindow.scale_override], r15d
        lea eax, [r15d + 60]
        xor edx, edx
        mov ecx, 120
        div ecx
        mov [rbx + GuiWlWindow.scale], eax
    .no_sc_ov:
        mov dword [rbx + GuiWlWindow.next_id], 10   // strictly sequential after static IDs 1..9

        // Resolve Wayland socket path: $XDG_RUNTIME_DIR/$WAYLAND_DISPLAY
        mov rdi, r12
        lea rsi, [rel gwl_s_env_disp]
        call gui_wl_env_lookup
        mov r13, rax                // display_name
        test r13, r13
        jnz .has_disp
        lea r13, [rel gwl_s_def_disp]
    .has_disp:
        // Zero sockaddr_un
        lea rdi, [rsp + frame.sa]
        xor eax, eax
        mov ecx, sys.SockAddrUn.SIZE
        rep stosb
        mov word [rsp + frame.sa + sys.SockAddrUn.sun_family], sys.AF_UNIX
        lea r14, [rsp + frame.sa + sys.SockAddrUn.sun_path]

        cmp byte [r13], '/'
        je .copy_disp
        mov rdi, r12
        lea rsi, [rel gwl_s_env_xdg]
        call gui_wl_env_lookup
        test rax, rax
        jz .no_env
        // Copy XDG_RUNTIME_DIR
    .cp_xdg:
        mov cl, [rax]
        test cl, cl
        jz .add_slash
        mov [r14], cl
        add rax, 1
        add r14, 1
        jmp .cp_xdg
    .add_slash:
        mov byte [r14], '/'
        add r14, 1
    .copy_disp:
        mov cl, [r13]
        mov [r14], cl
        test cl, cl
        jz .path_done
        add r13, 1
        add r14, 1
        jmp .copy_disp
    .path_done:
        // socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0)
        mov edi, sys.AF_UNIX
        mov esi, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
        xor edx, edx
        call linux.socket
        test rax, rax
        js .done
        mov [rbx + GuiWlWindow.fd], eax

        // connect
        mov edi, eax
        lea rsi, [rsp + frame.sa]
        mov edx, sys.SockAddrUn.SIZE
        call linux.connect
        test rax, rax
        js .fail

        // wl_display.get_registry(id=2) + wl_display.sync(id=3)
        mov dword [rsp + frame.tx + 0], wl.WL_ID_DISPLAY
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.WL_DISPLAY_REQ_GET_REGISTRY
        mov dword [rsp + frame.tx + 8], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 12], wl.WL_ID_DISPLAY
        mov dword [rsp + frame.tx + 16], (12 << 16) | wl.WL_DISPLAY_REQ_SYNC
        mov dword [rsp + frame.tx + 20], wl.WL_ID_SYNC_CB
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 24
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

        // Wait for initial registry sync
        mov r12d, 200
    .wait_sync:
        test dword [rbx + GuiWlWindow.flags], GWL_F_SYNC_DONE
        jnz .sync_ok
        mov rdi, rbx
        mov esi, 50
        call gui_wl_poll
        test rax, rax
        js .fail
        sub r12d, 1
        jnz .wait_sync
        mov rax, -110               // -ETIMEDOUT
        jmp .fail

    .sync_ok:
        mov eax, [rbx + GuiWlWindow.flags]
        and eax, GWL_F_HAS_COMP | GWL_F_HAS_SHM | GWL_F_HAS_XDG
        cmp eax, GWL_F_HAS_COMP | GWL_F_HAS_SHM | GWL_F_HAS_XDG
        jne .no_env

        // Bind wl_compositor (id=4), wl_shm (id=5), xdg_wm_base (id=6)
        // 1. wl_compositor
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (40 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov eax, [rbx + GuiWlWindow.comp_name]
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], 14
        lea rdi, [rsp + frame.tx + 16]
        lea rsi, [rel gwl_s_comp]
        mov ecx, 14
        rep movsb
        mov word [rsp + frame.tx + 30], 0
        mov eax, [rbx + GuiWlWindow.comp_ver]
        mov [rsp + frame.tx + 32], eax
        mov dword [rsp + frame.tx + 36], wl.WL_ID_COMPOSITOR
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 40
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

        // 2. wl_shm
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (32 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov eax, [rbx + GuiWlWindow.shm_name]
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], 7
        lea rdi, [rsp + frame.tx + 16]
        lea rsi, [rel gwl_s_shm]
        mov ecx, 7
        rep movsb
        mov byte [rsp + frame.tx + 23], 0
        mov dword [rsp + frame.tx + 24], 1
        mov dword [rsp + frame.tx + 28], wl.WL_ID_SHM
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 32
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

        // 3. xdg_wm_base
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (36 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov eax, [rbx + GuiWlWindow.xdg_name]
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], 12
        lea rdi, [rsp + frame.tx + 16]
        lea rsi, [rel gwl_s_xdg]
        mov ecx, 12
        rep movsb
        mov eax, [rbx + GuiWlWindow.xdg_ver]
        mov [rsp + frame.tx + 28], eax
        mov dword [rsp + frame.tx + 32], wl.WL_ID_XDG_WM
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 36
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

        // 4. Create wl_surface (id=7), xdg_surface (id=8), xdg_toplevel (id=9) FIRST (strict sequential IDs!)
        mov dword [rsp + frame.tx + 0], wl.WL_ID_COMPOSITOR
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.WL_COMPOSITOR_REQ_CREATE_SURFACE
        mov dword [rsp + frame.tx + 8], wl.WL_ID_SURFACE

        mov dword [rsp + frame.tx + 12], wl.WL_ID_XDG_WM
        mov dword [rsp + frame.tx + 16], (16 << 16) | wl.XDG_WM_BASE_REQ_GET_XDG_SURFACE
        mov dword [rsp + frame.tx + 20], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + 24], wl.WL_ID_SURFACE

        mov dword [rsp + frame.tx + 28], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + 32], (12 << 16) | wl.XDG_SURFACE_REQ_GET_TOPLEVEL
        mov dword [rsp + frame.tx + 36], wl.WL_ID_TOPLEVEL

        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 40
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

        // 5. Optional wl_seat (id = next_id, starting at 10)
        test dword [rbx + GuiWlWindow.flags], GWL_F_HAS_SEAT
        jz .bind_outs
        mov eax, [rbx + GuiWlWindow.next_id]
        mov [rbx + GuiWlWindow.seat_id], eax
        add dword [rbx + GuiWlWindow.next_id], 1
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (32 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov ecx, [rbx + GuiWlWindow.seat_name]
        mov [rsp + frame.tx + 8], ecx
        mov dword [rsp + frame.tx + 12], 8
        lea rdi, [rsp + frame.tx + 16]
        lea rsi, [rel gwl_s_seat]
        mov ecx, 8
        rep movsb
        mov ecx, [rbx + GuiWlWindow.seat_ver]
        mov [rsp + frame.tx + 24], ecx
        mov [rsp + frame.tx + 28], eax
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 32
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

    .bind_outs:
        // 6. Bind discovered wl_outputs (v2) for HiDPI scale events
        xor r12d, r12d
    .bo_lp:
        cmp r12d, [rbx + GuiWlWindow.output_count]
        jae .mk_surf
        mov r10d, [rbx + GuiWlWindow.out_id + r12 * 4]  // saved global name
        mov r8d, [rbx + GuiWlWindow.next_id]
        add dword [rbx + GuiWlWindow.next_id], 1
        mov [rbx + GuiWlWindow.out_id + r12 * 4], r8d   // replace with bound object id
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (36 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov [rsp + frame.tx + 8], r10d
        mov dword [rsp + frame.tx + 12], 10
        mov dword [rsp + frame.tx + 16], 0x6F5F6C77 // "wl_o"
        mov dword [rsp + frame.tx + 20], 0x75707475 // "utpu"
        mov dword [rsp + frame.tx + 24], 0x00000074 // "t\0\0\0"
        mov dword [rsp + frame.tx + 28], 2          // wl_output v2
        mov [rsp + frame.tx + 32], r8d
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 36
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail
        add r12d, 1
        jmp .bo_lp

    .mk_surf:
        // 7. Bind wp_viewporter (v1) + get_viewport(WL_ID_SURFACE) for crisp fractional scaling
        test dword [rbx + GuiWlWindow.flags], GWL_F_HAS_VP
        jz .bind_fs
        mov r8d, [rbx + GuiWlWindow.next_id]
        add dword [rbx + GuiWlWindow.next_id], 1
        mov [rbx + GuiWlWindow.vp_mgr_id], r8d
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (40 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov eax, [rbx + GuiWlWindow.vp_name]
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], 14         // "wp_viewporter\0"
        mov dword [rsp + frame.tx + 16], 0x765F7077 // "wp_v"
        mov dword [rsp + frame.tx + 20], 0x70776569 // "iewp"
        mov dword [rsp + frame.tx + 24], 0x6574726F // "orte"
        mov dword [rsp + frame.tx + 28], 0x00000072 // "r\0\0\0"
        mov dword [rsp + frame.tx + 32], 1          // v1
        mov [rsp + frame.tx + 36], r8d
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 40
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

        mov r9d, [rbx + GuiWlWindow.next_id]
        add dword [rbx + GuiWlWindow.next_id], 1
        mov [rbx + GuiWlWindow.vp_id], r9d
        mov eax, [rbx + GuiWlWindow.vp_mgr_id]
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (16 << 16) | GWL_VP_REQ_GET_VIEWPORT
        mov [rsp + frame.tx + 8], r9d
        mov dword [rsp + frame.tx + 12], wl.WL_ID_SURFACE
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 16
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

    .bind_fs:
        // 8. Bind wp_fractional_scale_manager_v1 (v1) + get_fractional_scale(WL_ID_SURFACE)
        test dword [rbx + GuiWlWindow.flags], GWL_F_HAS_FS
        jz .set_title
        mov r8d, [rbx + GuiWlWindow.next_id]
        add dword [rbx + GuiWlWindow.next_id], 1
        mov [rbx + GuiWlWindow.fs_mgr_id], r8d
        mov dword [rsp + frame.tx + 0], wl.WL_ID_REGISTRY
        mov dword [rsp + frame.tx + 4], (56 << 16) | wl.WL_REGISTRY_REQ_BIND
        mov eax, [rbx + GuiWlWindow.fs_name]
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], 31         // "wp_fractional_scale_manager_v1\0"
        mov dword [rsp + frame.tx + 16], 0x665F7077 // "wp_f"
        mov dword [rsp + frame.tx + 20], 0x74636172 // "ract"
        mov dword [rsp + frame.tx + 24], 0x616E6F69 // "iona"
        mov dword [rsp + frame.tx + 28], 0x63735F6C // "l_sc"
        mov dword [rsp + frame.tx + 32], 0x5F656C61 // "ale_"
        mov dword [rsp + frame.tx + 36], 0x616E616D // "mana"
        mov dword [rsp + frame.tx + 40], 0x5F726567 // "ger_"
        mov dword [rsp + frame.tx + 44], 0x00003176 // "v1\0\0"
        mov dword [rsp + frame.tx + 48], 1          // v1
        mov [rsp + frame.tx + 52], r8d
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 56
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

        mov r9d, [rbx + GuiWlWindow.next_id]
        add dword [rbx + GuiWlWindow.next_id], 1
        mov [rbx + GuiWlWindow.fs_id], r9d
        mov eax, [rbx + GuiWlWindow.fs_mgr_id]
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (16 << 16) | GWL_FSM_REQ_GET_FRAC
        mov [rsp + frame.tx + 8], r9d
        mov dword [rsp + frame.tx + 12], wl.WL_ID_SURFACE
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 16
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

    .set_title:

        // Set xdg_toplevel.title
        mov r12, [rsp + frame.title]
        test r12, r12
        jz .set_appid
        xor ecx, ecx
    .tlen:
        cmp byte [r12 + rcx], 0
        je .tlen_ok
        add ecx, 1
        cmp ecx, 120
        jb .tlen
    .tlen_ok:
        add ecx, 1                  // include NUL
        lea r13d, [ecx + 3]
        and r13d, -4                // padded len
        lea r14d, [r13d + 12]       // total msg bytes
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        mov eax, r14d
        shl eax, 16
        or eax, wl.XDG_TOPLEVEL_REQ_SET_TITLE
        mov [rsp + frame.tx + 4], eax
        mov [rsp + frame.tx + 8], ecx
        lea rdi, [rsp + frame.tx + 12]
        xor eax, eax
        push rcx
        mov ecx, r13d
        rep stosb
        pop rcx
        lea rdi, [rsp + frame.tx + 12]
        mov rsi, r12
        sub ecx, 1
        rep movsb
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, r14d
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

    .set_appid:
        mov r12, [rbx + GuiWlWindow.app_id_ptr]
        test r12, r12
        jnz .has_aid
        lea r12, [rel gwl_s_def_app]
    .has_aid:
        xor ecx, ecx
    .alen:
        cmp byte [r12 + rcx], 0
        je .alen_ok
        add ecx, 1
        cmp ecx, 120
        jb .alen
    .alen_ok:
        add ecx, 1
        lea r13d, [ecx + 3]
        and r13d, -4
        lea r14d, [r13d + 12]
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        mov eax, r14d
        shl eax, 16
        or eax, wl.XDG_TOPLEVEL_REQ_SET_APP_ID
        mov [rsp + frame.tx + 4], eax
        mov [rsp + frame.tx + 8], ecx
        lea rdi, [rsp + frame.tx + 12]
        xor eax, eax
        push rcx
        mov ecx, r13d
        rep stosb
        pop rcx
        lea rdi, [rsp + frame.tx + 12]
        mov rsi, r12
        sub ecx, 1
        rep movsb
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, r14d
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

        // Initial empty wl_surface.commit to trigger xdg_surface.configure
        mov dword [rsp + frame.tx + 0], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 8
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .fail

        // Wait for xdg_surface.configure (and initial wl_output.scale)
        mov r12d, 200
    .wait_cfg:
        test dword [rbx + GuiWlWindow.flags], GWL_F_CONFIGURED
        jnz .cfg_ok
        mov rdi, rbx
        mov esi, 50
        call gui_wl_poll
        test rax, rax
        js .fail
        sub r12d, 1
        jnz .wait_cfg
        mov rax, -110               // -ETIMEDOUT
        jmp .fail

    .cfg_ok:
        // Apply any suggested size from initial configure
        mov eax, [rbx + GuiWlWindow.pending_w]
        mov ecx, [rbx + GuiWlWindow.pending_h]
        test eax, eax
        jz .mk_shm
        test ecx, ecx
        jz .mk_shm
        mov [rbx + GuiWlWindow.logical_w], eax
        mov [rbx + GuiWlWindow.logical_h], ecx

    .mk_shm:
        mov dword [rbx + GuiWlWindow.resized], 0
        mov rdi, rbx
        call gui_wl_create_shm
        test rax, rax
        js .fail
        xor eax, eax
        jmp .done

    .no_env:
        mov rax, -sys.ENOENT
        jmp .done
    .fail:
        push rax
        mov rdi, rbx
        call gui_wl_close
        pop rax
    .done:
    end
    ret

// gui_wl_resize(rdi=GuiWlWindow*, esi=new_logical_w, edx=new_logical_h) -> rax=0 ok / -err
gui_wl_resize:
    frame save rbx, align 16
        mov rbx, rdi
        cmp esi, 64
        jae .w_ok
        mov esi, 64
    .w_ok:
        cmp edx, 64
        jae .h_ok
        mov edx, 64
    .h_ok:
        mov [rbx + GuiWlWindow.logical_w], esi
        mov [rbx + GuiWlWindow.logical_h], edx
        mov dword [rbx + GuiWlWindow.resized], 0
        mov rdi, rbx
        call gui_wl_create_shm
    end
    ret

// gui_wl_acquire_backbuf(rdi=GuiWlWindow*) -> rax=slot (0..2) or -1 if all busy
gui_wl_acquire_backbuf:
    xor ecx, ecx
.lp:
    cmp ecx, GWL_NUM_BUFS
    jae .none
    cmp dword [rdi + GuiWlWindow.buf_busy + rcx * 4], 0
    je .hit
    add ecx, 1
    jmp .lp
.hit:
    mov eax, ecx
    ret
.none:
    mov rax, -1
    ret

// gui_wl_buf_ptr(rdi=GuiWlWindow*, esi=slot) -> rax=u32* pixel pointer
gui_wl_buf_ptr:
    mov rax, [rdi + GuiWlWindow.frame_bytes]
    mov ecx, esi
    imul rax, rcx
    add rax, [rdi + GuiWlWindow.shm_ptr]
    ret

// gui_wl_commit(rdi=GuiWlWindow*, esi=buf_slot, rdx=GuiDamageRect*, ecx=rect_count) -> rax=0 ok / -err
// Attaches buffer, sends per-rect damage_buffer (or damage), requests frame callback, commits.
gui_wl_commit:
    frame save rbx, r12, r13, r14, r15, locals(tx: u32[16]), align 16
        mov rbx, rdi
        mov r12d, esi               // slot 0..2
        mov r13, rdx                // GuiDamageRect*
        mov r14d, ecx               // rect_count

        // 1. wl_surface.attach(buf_id[slot], 0, 0)
        mov eax, [rbx + GuiWlWindow.buf_id + r12 * 4]
        mov dword [rsp + frame.tx + 0], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 4], (20 << 16) | wl.WL_SURFACE_REQ_ATTACH
        mov [rsp + frame.tx + 8], eax
        mov dword [rsp + frame.tx + 12], 0
        mov dword [rsp + frame.tx + 16], 0
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 20
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .done
        mov dword [rbx + GuiWlWindow.buf_busy + r12 * 4], 1

        // 2. Damage rects (if rect_count == 0, damage full surface)
        test r14d, r14d
        jnz .dmg_lp_init
        mov dword [rsp + frame.tx + 0], wl.WL_ID_SURFACE
        cmp dword [rbx + GuiWlWindow.comp_ver], 4
        jb .full_dmg_log
        mov dword [rsp + frame.tx + 4], (24 << 16) | GWL_SURF_REQ_DAMAGE_BUF
        mov dword [rsp + frame.tx + 8], 0
        mov dword [rsp + frame.tx + 12], 0
        mov eax, [rbx + GuiWlWindow.phys_w]
        mov [rsp + frame.tx + 16], eax
        mov eax, [rbx + GuiWlWindow.phys_h]
        mov [rsp + frame.tx + 20], eax
        jmp .send_full_dmg
    .full_dmg_log:
        mov dword [rsp + frame.tx + 4], (24 << 16) | wl.WL_SURFACE_REQ_DAMAGE
        mov dword [rsp + frame.tx + 8], 0
        mov dword [rsp + frame.tx + 12], 0
        mov eax, [rbx + GuiWlWindow.logical_w]
        mov [rsp + frame.tx + 16], eax
        mov eax, [rbx + GuiWlWindow.logical_h]
        mov [rsp + frame.tx + 20], eax
    .send_full_dmg:
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 24
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .done
        jmp .req_frame

    .dmg_lp_init:
        xor r15d, r15d
    .dmg_lp:
        cmp r15d, r14d
        jae .req_frame
        mov eax, r15d
        shl eax, 4                  // * 16
        mov r8d, [r13 + rax + GuiDamageRect.x]
        mov r9d, [r13 + rax + GuiDamageRect.y]
        mov r10d, [r13 + rax + GuiDamageRect.w]
        mov r11d, [r13 + rax + GuiDamageRect.h]
        test r10d, r10d
        jle .dmg_nxt
        test r11d, r11d
        jle .dmg_nxt

        mov dword [rsp + frame.tx + 0], wl.WL_ID_SURFACE
        cmp dword [rbx + GuiWlWindow.comp_ver], 4
        jb .dmg_log
        // Scale damage rect by scale120/120 (rounded outward to cover all physical pixels)
        mov ecx, [rbx + GuiWlWindow.scale120]
        mov eax, r8d
        add r10d, r8d               // x1
        imul eax, ecx
        xor edx, edx
        mov edi, 120
        div edi
        mov r8d, eax                // px_x0
        mov eax, r10d
        imul eax, ecx
        add eax, 119
        xor edx, edx
        div edi
        sub eax, r8d
        mov r10d, eax               // px_w
        mov eax, r9d
        add r11d, r9d               // y1
        imul eax, ecx
        xor edx, edx
        div edi
        mov r9d, eax                // px_y0
        mov eax, r11d
        imul eax, ecx
        add eax, 119
        xor edx, edx
        div edi
        sub eax, r9d
        mov r11d, eax               // px_h
        mov dword [rsp + frame.tx + 4], (24 << 16) | GWL_SURF_REQ_DAMAGE_BUF
        jmp .dmg_wr
    .dmg_log:
        mov dword [rsp + frame.tx + 4], (24 << 16) | wl.WL_SURFACE_REQ_DAMAGE
    .dmg_wr:
        mov [rsp + frame.tx + 8], r8d
        mov [rsp + frame.tx + 12], r9d
        mov [rsp + frame.tx + 16], r10d
        mov [rsp + frame.tx + 20], r11d
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 24
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .done
    .dmg_nxt:
        add r15d, 1
        jmp .dmg_lp

    .req_frame:
        // 3. wl_surface.frame(new_id) if not already pending
        cmp dword [rbx + GuiWlWindow.frame_pending], 0
        jne .do_commit
        mov eax, [rbx + GuiWlWindow.next_id]
        mov [rbx + GuiWlWindow.frame_cb_id], eax
        add dword [rbx + GuiWlWindow.next_id], 1
        mov dword [rbx + GuiWlWindow.frame_pending], 1
        mov dword [rsp + frame.tx + 0], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 4], (12 << 16) | wl.WL_SURFACE_REQ_FRAME
        mov [rsp + frame.tx + 8], eax
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 12
        mov ecx, -1
        call gui_wl_send_raw
        test rax, rax
        js .done

    .do_commit:
        // 4. wl_surface.commit()
        mov dword [rsp + frame.tx + 0], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.WL_SURFACE_REQ_COMMIT
        mov edi, [rbx + GuiWlWindow.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 8
        mov ecx, -1
        call gui_wl_send_raw
    .done:
    end
    ret

// gui_wl_close(rdi=GuiWlWindow*) -> rax=0
gui_wl_close:
    frame save rbx, locals(tx: u32[8]), align 16
        mov rbx, rdi
        // Drain and close any queued SCM_RIGHTS fds
    .drain_fds:
        mov eax, [rbx + GuiWlWindow.fd_q_head]
        cmp eax, [rbx + GuiWlWindow.fd_q_tail]
        je .fds_done
        mov edi, [rbx + GuiWlWindow.fd_q + rax * 4]
        add eax, 1
        and eax, 7
        mov [rbx + GuiWlWindow.fd_q_head], eax
        test edi, edi
        js .drain_fds
        call linux.close
        jmp .drain_fds
    .fds_done:
        mov rdi, rbx
        call gui_wl_destroy_shm
        mov edi, [rbx + GuiWlWindow.fd]
        test edi, edi
        js .ok
        // Destroy fractional_scale and viewport objects if bound
        mov eax, [rbx + GuiWlWindow.fs_id]
        test eax, eax
        jz .cl_vp
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (8 << 16) | GWL_FS_REQ_DESTROY
        lea rsi, [rsp + frame.tx]
        mov edx, 8
        mov ecx, -1
        call gui_wl_send_raw
        mov dword [rbx + GuiWlWindow.fs_id], 0
    .cl_vp:
        mov eax, [rbx + GuiWlWindow.vp_id]
        test eax, eax
        jz .cl_surf
        mov edi, [rbx + GuiWlWindow.fd]
        mov [rsp + frame.tx + 0], eax
        mov dword [rsp + frame.tx + 4], (8 << 16) | GWL_VPORT_REQ_DESTROY
        lea rsi, [rsp + frame.tx]
        mov edx, 8
        mov ecx, -1
        call gui_wl_send_raw
        mov dword [rbx + GuiWlWindow.vp_id], 0
    .cl_surf:
        mov edi, [rbx + GuiWlWindow.fd]
        // Destroy toplevel, xdg_surface, surface cleanly
        mov dword [rsp + frame.tx + 0], wl.WL_ID_TOPLEVEL
        mov dword [rsp + frame.tx + 4], (8 << 16) | wl.XDG_TOPLEVEL_REQ_DESTROY
        mov dword [rsp + frame.tx + 8], wl.WL_ID_XDG_SURF
        mov dword [rsp + frame.tx + 12], (8 << 16) | wl.XDG_SURFACE_REQ_DESTROY
        mov dword [rsp + frame.tx + 16], wl.WL_ID_SURFACE
        mov dword [rsp + frame.tx + 20], (8 << 16) | wl.WL_SURFACE_REQ_DESTROY
        lea rsi, [rsp + frame.tx]
        mov edx, 24
        mov ecx, -1
        call gui_wl_send_raw
        mov edi, [rbx + GuiWlWindow.fd]
        call linux.close
        mov dword [rbx + GuiWlWindow.fd], -1
    .ok:
        xor eax, eax
    end
    ret
end
